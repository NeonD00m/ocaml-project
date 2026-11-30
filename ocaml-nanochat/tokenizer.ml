module P = Python

type token_id = Token_id of int
type t = { encoding : P.t; bos : token_id; vocab : int; specials : int list }

let special_names = [
  "<|bos|>"; "<|user_start|>"; "<|user_end|>"; "<|assistant_start|>";
  "<|assistant_end|>"; "<|python_start|>"; "<|python_end|>";
  "<|output_start|>"; "<|output_end|>"
]

let split_pattern =
  {|'(?i:[sdmt]|ll|ve|re)|[^\r\n\p{L}\p{N}]?+\p{L}+|\p{N}{1,2}| ?[^\s\p{L}\p{N}]++[\r\n]*|\s*[\r\n]|\s+(?!\S)|\s+|}

let of_encoding encoding =
  let special name =
    P.as_int (P.meth encoding "encode_single_token" [P.string name]) in
  let specials = List.map special special_names in
  { encoding; bos = Token_id (special "<|bos|>");
    vocab = P.as_int (P.attr encoding "n_vocab"); specials }

let id (Token_id number) = number
let is_special tokenizer (Token_id number) = List.mem number tokenizer.specials
let byte_counts tokenizer =
  Array.init tokenizer.vocab (fun index ->
      if is_special tokenizer (Token_id index) then 0 else
      P.length (P.meth tokenizer.encoding "decode_single_token_bytes" [P.int index]))
let encode tokenizer text =
  let ordinary = P.as_ints (P.meth tokenizer.encoding "encode_ordinary" [P.string text]) in
  tokenizer.bos :: (Array.to_list ordinary |> List.map (fun n -> Token_id n))

let encode_batch tokenizer docs =
  let encoded = P.meth ~kw:["num_threads", P.int 4]
      tokenizer.encoding "encode_ordinary_batch" [docs] in
  P.map (fun row -> Array.append [|id tokenizer.bos|] (P.as_ints row)) encoded

let decode tokenizer tokens =
  let ids = tokens |> List.map id |> Array.of_list |> P.ints in
  P.as_string (P.meth tokenizer.encoding "decode" [ids])

let load directory =
  let path = Filename.concat directory "tokenizer.pkl" in
  P.with_file path "rb" (fun file ->
      of_encoding (P.meth (P.import "pickle") "load" [file]))

let rec ensure_directory directory =
  if Sys.file_exists directory then begin
    if not (Sys.is_directory directory) then invalid_arg (directory ^ " is not a directory")
  end else begin
    ensure_directory (Filename.dirname directory);
    Unix.mkdir directory 0o755
  end

let cap_text cap text =
  let rec advance offset chars =
    if offset = String.length text || chars = cap then offset, chars
    else
      let decoded = String.get_utf_8_uchar text offset in
      advance (offset + Uchar.utf_decode_length decoded) (chars + 1)
  in
  let bytes, chars = advance 0 0 in
  String.sub text 0 bytes, chars

let corpus directory limit doc_cap =
  let paths = Dataset.shard_paths directory in
  let parquet_file = P.attr (P.import "pyarrow.parquet") "ParquetFile" in
  let documents = ref [] and chars = ref 0 in
  let add row =
    if !chars <= limit then begin
      let text, count = cap_text doc_cap (P.as_string row) in
      documents := P.string text :: !documents;
      chars := !chars + count
    end
  in
  for i = 0 to Array.length paths - 2 do
    if !chars <= limit then begin
      let file = P.call parquet_file [P.string paths.(i)] in
      let groups = P.as_int (P.attr file "num_row_groups") in
      let group = ref 0 in
      while !group < groups && !chars <= limit do
        let table = P.meth ~kw:["columns", P.tuple [|P.string "text"|]]
            file "read_row_group" [P.int !group] in
        let rows = P.meth (P.meth table "column" [P.int 0]) "to_pylist" [] in
        let row = ref 0 in
        while !row < P.length rows && !chars <= limit do
          add (P.at rows !row);
          incr row
        done;
        incr group
      done
    end
  done;
  if !chars = 0 then invalid_arg "training shards contain no text";
  P.tuple (Array.of_list (List.rev !documents)), !chars

let train ~data ~output ~vocab ~max_chars ~doc_cap =
  if vocab < 256 + List.length special_names || max_chars < 1 || doc_cap < 1 then
    invalid_arg "invalid tokenizer vocabulary or input limits";
  let documents, characters = corpus data max_chars doc_cap in
  let started = Unix.gettimeofday () in
  let bpe = P.call (P.attr (P.import "rustbpe") "Tokenizer") [] in
  ignore (P.meth ~kw:["pattern", P.string split_pattern] bpe "train_from_iterator"
            [documents; P.int (vocab - List.length special_names)]);
  let ranks = P.dict () in
  let merges = P.meth bpe "get_mergeable_ranks" [] in
  let bytes = P.attr (P.import "builtins") "bytes" in
  for i = 0 to P.length merges - 1 do
    let entry = P.at merges i in
    P.set ranks (P.call bytes [P.at entry 0]) (P.at entry 1)
  done;
  let special_tokens = P.dict () in
  List.iteri (fun i name -> P.set special_tokens (P.string name) (P.int (P.length ranks + i)))
    special_names;
  let encoding =
    P.meth ~kw:["name", P.string "rustbpe"; "pat_str", P.meth bpe "get_pattern" [];
                "mergeable_ranks", ranks; "special_tokens", special_tokens]
      (P.import "tiktoken") "Encoding" []
  in
  let tokenizer = of_encoding encoding in
  let probe = "BPE round trip: naïve café, 你好, 🌍" in
  let ordinary = List.tl (encode tokenizer probe) in
  if decode tokenizer ordinary <> probe then failwith "BPE round-trip failed";
  ensure_directory output;
  P.with_file (Filename.concat output "tokenizer.pkl") "wb" (fun file ->
      ignore (P.meth (P.import "pickle") "dump" [encoding; file]));
  Tensor.save_token_bytes output (byte_counts tokenizer);
  Printf.printf "Trained %d BPE tokens on %d characters in %.3fs\n%!"
    tokenizer.vocab characters (Unix.gettimeofday () -. started)
