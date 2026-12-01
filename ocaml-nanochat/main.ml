open Tensor
module P = Python

let save_path output step = Filename.concat output (Printf.sprintf "model_%06d%s" step checkpoint_extension)
let metadata_path checkpoint =
  let stem = Filename.basename checkpoint |> Filename.chop_extension in
  let name = if String.starts_with ~prefix:"model_" stem then
      "meta_" ^ String.sub stem 6 (String.length stem - 6)
    else stem in
  Filename.concat (Filename.dirname checkpoint) (name ^ ".json")

let save model output step validation =
  let checkpoint = save_path output step in
  save_weights checkpoint (Model.weights model);
  let data = P.dict () and config = model.Model.config in
  List.iter (fun (name, value) -> P.set data (P.string name) value) [
    "n_layer", P.int config.layers; "n_embd", P.int config.width;
    "n_head", P.int config.heads; "n_kv_head", P.int config.heads;
    "sequence_len", P.int config.context; "vocab_size", P.int config.vocab;
    "window_pattern", P.string config.window_pattern
  ];
  let metadata = P.dict () in
  P.set metadata (P.string "model_config") data;
  P.set metadata (P.string "step") (P.int step);
  P.set metadata (P.string "val_bpb") (P.float validation);
  P.with_file (metadata_path checkpoint) "w" (fun file ->
      ignore (P.meth ~kw:["indent", P.int 2] (P.import "json") "dump" [metadata; file]));
  Printf.printf "Saved %s\n%!" checkpoint

let load runtime checkpoint =
  let metadata_file = metadata_path checkpoint in
  let metadata = P.with_file metadata_file "r" (fun file -> P.meth (P.import "json") "load" [file]) in
  let config = P.field metadata "model_config" in
  let get name = P.as_int (P.field config name) in
  let heads = get "n_head" in
  if get "n_kv_head" <> heads then invalid_arg "this port requires equal query and key/value head counts";
  let model = Model.create runtime {
    layers = get "n_layer"; width = get "n_embd"; heads; context = get "sequence_len";
    vocab = get "vocab_size"; window_pattern = P.as_string (P.field config "window_pattern")
  } in
  without_grad (fun () -> load_weights runtime checkpoint (Model.weights model));
  model

let verify_tokenizer (model : Model.model) (tokenizer : Tokenizer.t) =
  if model.config.vocab <> tokenizer.vocab then invalid_arg "model and tokenizer vocabularies differ"

let evaluation model tokenizer ~data ~batch ~batches =
  if batch < 1 || batches < 1 then invalid_arg "validation requires at least one positive-size batch";
  verify_tokenizer model tokenizer;
  let runtime = model.Model.runtime in
  let token_bytes = tokens runtime [|tokenizer.vocab|] (Tokenizer.byte_counts tokenizer) in
  let loader = Batches.create ~runtime ~data ~split:Dataset.Validation ~tokenizer ~batch ~context:model.config.context in
  without_grad (fun () ->
      let nats = ref 0. and bytes = ref 0 in
      for batch_index = 1 to batches do
        let input, target = Batches.next loader in
        let losses = cross_entropy ~mean:false (Model.logits model input) target in
        let byte_lengths = index_vector token_bytes (reshape target [|-1|]) in
        let mask = gt_int byte_lengths 0 in
        nats := !nats +. float_item (sum (losses *: mask));
        bytes := !bytes + int_item (sum byte_lengths);
        collect_temporaries runtime batch_index
      done;
      if !bytes = 0 then failwith "validation targets contain no ordinary tokens";
      !nats /. (Float.log 2. *. float !bytes))

let train runtime ~data ~tokenizer_dir ~output ~steps ~batch ~context ~layers ~width ~heads
    ~window_pattern ~warmup ~eval_every ~validation_batches ~profile =
  if steps < 1 || batch < 1 || warmup < 0 || eval_every < 1 || validation_batches < 1 then
    invalid_arg "invalid training steps, batch size, warmup, or evaluation settings";
  if Sys.file_exists output && Array.length (Sys.readdir output) > 0 then
    invalid_arg ("training output directory is not empty: " ^ output);
  Tokenizer.ensure_directory output;
  let tokenizer = Tokenizer.load tokenizer_dir in
  let model = Model.create runtime { layers; width; heads; context; vocab = tokenizer.vocab; window_pattern } in
  let evaluate () = evaluation model tokenizer ~data ~batch ~batches:validation_batches in
  let optimizer = Optimizer.create model (batch * context) in
  let loader = Batches.create ~runtime ~data ~split:Dataset.Train ~tokenizer ~batch ~context in
  let log = open_out (Filename.concat output "metrics.csv") in
  let profile_log = if profile then Some (open_out (Filename.concat output "profile.csv")) else None in
  Fun.protect ~finally:(fun () -> Option.iter close_out profile_log; close_out log) (fun () ->
      Option.iter (fun out -> output_string out "step,phase,seconds\n") profile_log;
      Printf.printf "Parameters: %d | Training tokens: %d\n%!"
        (Model.parameter_count model) (steps * batch * context);
      Printf.fprintf log "step,train_loss,validation_bpb,training_seconds\n%!";
      let validation = ref (evaluate ()) and elapsed = ref 0. in
      Printf.printf "Step 0 | Validation bpb %.6f\n%!" !validation;
      Printf.fprintf log "0,,%.8g,0\n%!" !validation;
      let pending_batch = ref (Batches.next loader) in
      for index = 0 to steps - 1 do
        sync runtime;
        let started = Unix.gettimeofday () in
        let last = ref started in
        let mark phase =
          match profile_log with
          | None -> ()
          | Some out ->
              sync runtime;
              let now = Unix.gettimeofday () in
              Printf.fprintf out "%d,%s,%.9g\n" (index + 1) phase (now -. !last);
              last := Unix.gettimeofday ()
        in
        let input, target = !pending_batch in
        let loss = cross_entropy ~mean:true (Model.logits model input) target in
        mark "forward";
        backward loss;
        mark "backward";
        (* The default CUDA stream orders the next upload after backward.
           Packing on the host can overlap the queued GPU work. *)
        if index + 1 < steps then pending_batch := Batches.next loader;
        mark "batch";
        Optimizer.step optimizer ~index ~steps ~warmup;
        mark "optimizer";
        List.iter (fun (p : Model.parameter) -> clear_grad p.value) model.parameters;
        let loss_value = float_item loss in
        mark "gradient_cleanup_and_loss";
        if not (Float.is_finite loss_value) then failwith "non-finite training loss";
        collect_temporaries runtime (index + 1);
        mark "collection";
        sync runtime;
        elapsed := !elapsed +. (Unix.gettimeofday () -. started);
        let step = index + 1 in
        if step mod eval_every = 0 || step = steps then begin
          validation := evaluate ();
          Printf.printf "Step %d/%d | Loss %.6f | Validation bpb %.6f | Training %.2fs\n%!"
            step steps loss_value !validation !elapsed;
          Printf.fprintf log "%d,%.8g,%.8g,%.8g\n%!" step loss_value !validation !elapsed
        end else Printf.fprintf log "%d,%.8g,,%.8g\n%!" step loss_value !elapsed
      done;
      Printf.printf "Training %.2fs | Average %.0f tokens/s\n%!"
        !elapsed (float (steps * batch * context) /. !elapsed);
      save model output steps !validation)

(* Returns only the continuation; [generate] prints it after the prompt. *)
let complete model tokenizer ~prompt ~maximum ~temperature ~top_k ~seed =
  verify_tokenizer model tokenizer;
  if maximum < 1 || temperature < 0. || not (Float.is_finite temperature) || top_k < 0 then
    invalid_arg "invalid sampling settings";
  let runtime = model.Model.runtime in
  let prompt_tokens = Tokenizer.encode tokenizer prompt in
  let limit = min maximum (model.config.context - List.length prompt_tokens) in
  if limit < 1 then invalid_arg "prompt leaves no room for generation";
  let sample = sampler runtime seed in
  let pick logits =
    if temperature = 0. then argmax logits else
    let logits =
      if top_k = 0 then logits else
      Tensor.top_k logits (min top_k tokenizer.vocab)
    in
    sample (softmax (div_scalar logits temperature))
  in
  let rec loop remaining reversed_context generated =
    if remaining = 0 then List.rev generated else
    let ids = List.rev_map Tokenizer.id reversed_context |> Array.of_list in
    let length = Array.length ids in
    let input = tokens runtime [|1; length|] ids in
    let logits = select (select (Model.logits model input) 0 0) 0 (length - 1) in
    let token = Tokenizer.Token_id (pick logits) in
    collect_temporaries runtime (limit - remaining + 1);
    if Tokenizer.is_special tokenizer token then List.rev generated
    else (loop [@tailcall]) (remaining - 1) (token :: reversed_context) (token :: generated)
  in
  let generated = without_grad (fun () -> loop limit (List.rev prompt_tokens) []) in
  Tokenizer.decode tokenizer generated

let generate model tokenizer ~prompt ~maximum ~temperature ~top_k ~seed =
  Printf.printf "%s%s\n%!" prompt (complete model tokenizer ~prompt ~maximum ~temperature ~top_k ~seed)

(* HTTP API: GET /health, POST /generate {"prompt": "...", "max_tokens": 64, "seed": 42}.
   The model is loaded once and requests are answered one at a time. *)
let serve model tokenizer ~host ~port ~origin ~default_maximum ~temperature ~top_k ~per_minute ~burst =
  verify_tokenizer model tokenizer;
  let open Server in
  let generations = limiter ~per_minute ~burst in
  let error status message = status, error_body message in
  serve ~host ~port ~origin (fun (request : request) ->
      match request.meth, request.path with
      | "OPTIONS", _ -> 204, ""
      | "GET", "/health" -> 200, to_string (Object ["ok", Bool true])
      | "POST", "/generate" ->
          check generations request.client;
          let fields =
            match parse_json request.body with
            | Object fields -> fields
            | _ -> raise (Bad_request "expected a JSON object")
          in
          let prompt =
            match List.assoc_opt "prompt" fields with
            | Some (String p) when p <> "" && String.length p <= 2000 -> p
            | _ -> raise (Bad_request "prompt must be a non-empty string of at most 2000 bytes")
          in
          let int_field name default low high =
            match List.assoc_opt name fields with
            | None | Some Null -> default
            | Some (Number f) when Float.is_integer f && f >= float low && f <= float high -> int_of_float f
            | _ -> raise (Bad_request (Printf.sprintf "%s must be an integer from %d to %d" name low high))
          in
          let maximum = int_field "max_tokens" default_maximum 1 256 in
          let seed = int_field "seed" 42 0 1_000_000_000 in
          (match complete model tokenizer ~prompt ~maximum ~temperature ~top_k ~seed with
           | completion ->
               200, to_string (Object ["prompt", String prompt; "completion", String completion;
                                       "seed", Number (float seed)])
           | exception Invalid_argument message -> error 400 message)
      | _, ("/health" | "/generate") -> error 405 "method not allowed"
      | _ -> error 404 "not found")

let required flag value = if !value = "" then invalid_arg ("missing " ^ flag) else !value

let run command =
  let argument = ref 1 in
  let parse options =
    Arg.parse_argv ~current:argument Sys.argv options
      (fun value -> raise (Arg.Bad ("unexpected argument " ^ value)))
      ("Usage: " ^ Sys.argv.(0) ^ " " ^ command ^ " [options]")
  in
  let data = ref "" and tokenizer = ref "" and output = ref "" and checkpoint = ref "" in
  let device = ref "auto" and precision = ref "auto" and seed = ref 42 in
  let runtime_options = [
    "--device", Arg.Set_string device, "auto, cpu, or cuda";
    "--precision", Arg.Set_string precision, "auto, float32, or bfloat16";
    "--seed", Arg.Set_int seed, "random seed (default 42)"
  ] in
  let runtime () = Tensor.initialize ~device:!device ~precision:!precision !seed in
  let data_option = "--data", Arg.Set_string data, "directory of sorted Parquet train/validation shards" in
  let tokenizer_option = "--tokenizer", Arg.Set_string tokenizer, "directory containing tokenizer.pkl" in
  let output_option = "--output", Arg.Set_string output, "output directory" in
  let checkpoint_option = "--checkpoint", Arg.Set_string checkpoint, "model weight archive" in
  let batch = ref 16 and validation_batches = ref 16 in
  let evaluation_options = [
    "--batch-size", Arg.Set_int batch, "sequences per batch (default 16)";
    "--validation-batches", Arg.Set_int validation_batches, "held-out batches per evaluation (default 16)"
  ] in
  match command with
  | "tokenizer" ->
      let vocab = ref 4096 and max_chars = ref 20_000_000 and doc_cap = ref 10_000 in
      parse [data_option; output_option;
             "--vocab-size", Arg.Set_int vocab, "requested vocabulary size (default 4096)";
             "--max-chars", Arg.Set_int max_chars, "training corpus character budget";
             "--doc-cap", Arg.Set_int doc_cap, "maximum characters per document"];
      let data = required "--data" data and output = required "--output" output in
      P.init ();
      Tokenizer.train ~data ~output ~vocab:!vocab ~max_chars:!max_chars ~doc_cap:!doc_cap
  | "train" ->
      let steps = ref 100 and context = ref 256 and layers = ref 4 and width = ref 256 and heads = ref 4 in
      let window_pattern = ref "L" and warmup = ref 80 and eval_every = ref 100 in
      let profile = ref false in
      parse ([data_option; tokenizer_option; output_option;
              "--steps", Arg.Set_int steps, "optimizer steps (default 100)";
              "--context", Arg.Set_int context, "context length (default 256)";
              "--layers", Arg.Set_int layers, "number of layers (default 4)";
              "--width", Arg.Set_int width, "embedding width (default 256)";
              "--heads", Arg.Set_int heads, "attention heads (default 4)";
              "--window-pattern", Arg.Set_string window_pattern, "L/S attention pattern (default L)";
              "--warmup", Arg.Set_int warmup, "learning-rate warmup steps (default 80)";
              "--eval-every", Arg.Set_int eval_every, "validation interval (default 100)";
              "--profile", Arg.Set profile, "write synchronized step-phase timings to profile.csv"]
             @ runtime_options @ evaluation_options);
      let data = required "--data" data and tokenizer_dir = required "--tokenizer" tokenizer in
      let output = required "--output" output in
      train (runtime ()) ~data ~tokenizer_dir ~output ~steps:!steps ~batch:!batch ~context:!context
        ~layers:!layers ~width:!width ~heads:!heads ~window_pattern:!window_pattern
        ~warmup:!warmup ~eval_every:!eval_every ~validation_batches:!validation_batches ~profile:!profile
  | "evaluate" ->
      parse ([data_option; tokenizer_option; checkpoint_option] @ runtime_options @ evaluation_options);
      let data = required "--data" data and tokenizer_dir = required "--tokenizer" tokenizer in
      let checkpoint = required "--checkpoint" checkpoint in
      let model = load (runtime ()) checkpoint in
      let tokenizer = Tokenizer.load tokenizer_dir in
      let bpb = evaluation model tokenizer ~data ~batch:!batch ~batches:!validation_batches in
      Printf.printf "Validation bpb %.8f\n%!" bpb
  | "generate" ->
      let prompt = ref "" and maximum = ref 112 and temperature = ref 0.7 and top_k = ref 40 in
      parse ([tokenizer_option; checkpoint_option;
              "--prompt", Arg.Set_string prompt, "starting text";
              "--max-tokens", Arg.Set_int maximum, "maximum continuation tokens (default 112)";
              "--temperature", Arg.Set_float temperature, "sampling temperature (0 is greedy)";
              "--top-k", Arg.Set_int top_k, "retain top k tokens (0 disables filtering)"]
             @ runtime_options);
      let tokenizer_dir = required "--tokenizer" tokenizer and checkpoint = required "--checkpoint" checkpoint in
      let model = load (runtime ()) checkpoint in
      generate model (Tokenizer.load tokenizer_dir) ~prompt:!prompt ~maximum:!maximum
        ~temperature:!temperature ~top_k:!top_k ~seed:!seed
  | "serve" ->
      let host = ref "127.0.0.1" and port = ref 8080 and origin = ref "*" in
      let maximum = ref 64 and temperature = ref 0.7 and top_k = ref 40 in
      let per_minute = ref 30 and burst = ref 10 in
      parse ([tokenizer_option; checkpoint_option;
              "--rate-limit", Arg.Set_int per_minute, "generations per minute per caller (default 30, 0 disables)";
              "--burst", Arg.Set_int burst, "generations a caller may send at once (default 10)";
              "--host", Arg.Set_string host, "address to listen on (default 127.0.0.1)";
              "--port", Arg.Set_int port, "port to listen on (default 8080)";
              "--allow-origin", Arg.Set_string origin, "CORS origin allowed to call the API (default *)";
              "--max-tokens", Arg.Set_int maximum, "default continuation tokens per request (default 64)";
              "--temperature", Arg.Set_float temperature, "sampling temperature (0 is greedy)";
              "--top-k", Arg.Set_int top_k, "retain top k tokens (0 disables filtering)"]
             @ runtime_options);
      let tokenizer_dir = required "--tokenizer" tokenizer and checkpoint = required "--checkpoint" checkpoint in
      let model = load (runtime ()) checkpoint in
      serve model (Tokenizer.load tokenizer_dir) ~host:!host ~port:!port ~origin:!origin
        ~default_maximum:!maximum ~temperature:!temperature ~top_k:!top_k ~per_minute:!per_minute ~burst:!burst
  | _ -> invalid_arg "choose tokenizer, train, evaluate, generate, or serve"

let () =
  try
    if Array.length Sys.argv < 2 then invalid_arg "choose tokenizer, train, evaluate, generate, or serve";
    run Sys.argv.(1)
  with
  | Arg.Help message -> print_string message
  | Arg.Bad message | Invalid_argument message | Failure message | Sys_error message ->
      prerr_endline message;
      exit 1
  | Unix.Unix_error (error, operation, path) ->
      Printf.eprintf "%s: %s (%s)\n" operation (Unix.error_message error) path;
      exit 1
