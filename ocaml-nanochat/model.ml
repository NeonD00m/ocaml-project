open Tensor

type config = { layers : int; width : int; heads : int; context : int; vocab : int; window_pattern : string }
type group = Embedding | Head | Residual | Blend | Scalar | Matrix
type parameter = { name : string; value : Tensor.t; group : group }
type values = { weight : Tensor.t; gate : Tensor.t }
type block = { query : t; key : t; value : t; output : t; expand : t; contract : t; values : values option }
type model = {
  config : config; runtime : runtime; parameters : parameter list;
  embedding : t; head : t; residual : t; blend : t;
  smear_gate : t; smear : t; backout : t;
  blocks : block array; cos : t; sin : t;
}

let has_values layers i = i mod 2 = (layers - 1) mod 2

let rotary runtime config =
  let channels = config.width / config.heads in
  let arange stop step = arange runtime ~integral:false ~start:0 ~stop ~step in
  let exponent = div_scalar (arange channels 2) (float channels) in
  let inv_frequency = reciprocal (power 100000. exponent) in
  let angles = unsqueeze (arange config.context 1) 1 *: inv_frequency in
  let shaped = reshape angles [|1; config.context; 1; channels / 2|] in
  cast (cosine shaped) runtime.dtype, cast (sine shaped) runtime.dtype

let create runtime config =
  if config.layers < 1 || config.heads < 1 || config.width < 24 ||
     config.width mod config.heads <> 0 || (config.width / config.heads) mod 2 <> 0 ||
     config.context < 2 || config.vocab < 1 then invalid_arg "invalid transformer dimensions";
  if config.window_pattern = "" ||
     not (String.for_all (fun c -> c = 'L' || c = 'S') config.window_pattern)
  then invalid_arg "window pattern must contain L and/or S";
  let parameters = ref [] in
  let register ?(embedding = false) name group value =
    let value = enable_grad (if embedding then cast value runtime.dtype else value) in
    parameters := { name; group; value } :: !parameters;
    value
  in
  let vector name group values = register name group (floats runtime values) in
  let width = config.width in
  let padded_vocab = (config.vocab + 63) / 64 * 64 in
  let bound = Float.sqrt 3. /. Float.sqrt (float width) in
  let normal_weight ?(embedding = false) name group std =
    let value = empty runtime [|padded_vocab; width|] in
    normal value ~std;
    register ~embedding name group value
  in
  let uniform_weight group name rows cols lower upper =
    let value = empty runtime [|rows; cols|] in
    uniform value ~lower ~upper;
    register name group value
  in
  let embedding = normal_weight ~embedding:true "transformer.wte.weight" Embedding 0.8 in
  let head = normal_weight "lm_head.weight" Head 0.001 in
  let blocks = Array.init config.layers (fun i ->
      let prefix = Printf.sprintf "transformer.h.%d." i in
      let matrix name rows cols lower upper =
        uniform_weight Matrix (prefix ^ name ^ ".weight") rows cols lower upper
      in
      let zero name rows cols =
        register (prefix ^ name ^ ".weight") Matrix (zeros runtime [|rows; cols|]) in
      let query = matrix "attn.c_q" width width (-.bound) bound in
      let key = matrix "attn.c_k" width width (-.bound) bound in
      let value = matrix "attn.c_v" width width (-.bound) bound in
      let output = zero "attn.c_proj" width width in
      let expand = matrix "mlp.c_fc" (4 * width) width (-.bound *. 0.4) (bound *. 0.4) in
      let contract = zero "mlp.c_proj" width (4 * width) in
      { query; key; value; output; expand; contract; values = None })
  in
  let slope start change =
    Array.init config.layers (fun i -> start -. change *. float i /. float (max 1 (config.layers - 1)))
  in
  let residual = vector "resid_lambdas" Residual (slope 1.15 0.10) in
  let blend = vector "x0_lambdas" Blend (slope 0.20 0.15) in
  let smear = vector "smear_lambda" Scalar [|0.|] in
  let backout = vector "backout_lambda" Scalar [|0.2|] in
  let smear_gate = uniform_weight Scalar "smear_gate.weight" 1 24 0. 0.02 in
  let value_weights = Array.init config.layers (fun i ->
      if not (has_values config.layers i) then None else
      let value = empty runtime [|padded_vocab; width|] in
      uniform value ~lower:(-.bound) ~upper:bound;
      Some (register ~embedding:true (Printf.sprintf "value_embeds.%d.weight" i) Embedding value))
  in
  let blocks = Array.mapi (fun i block ->
      let values = Option.map (fun weight ->
          let name = Printf.sprintf "transformer.h.%d.attn.ve_gate.weight" i in
          let gate = uniform_weight Matrix name config.heads 12 0. 0.02 in
          { weight; gate }) value_weights.(i) in
      { block with values }) blocks
  in
  let cos, sin = rotary runtime config in
  { config; runtime; parameters = List.rev !parameters; embedding; head; residual;
    blend; smear_gate; smear; backout; blocks; cos; sin }

let rotate x cos sin =
  let half = dim x (-1) / 2 in
  let left = narrow x (-1) 0 half and right = narrow x (-1) half half in
  cat (-1) [left *: cos +: right *: sin; right *: cos -: left *: sin]

let causal_attention model layer query key value length =
  let config = model.config in
  let short_window = ((config.context + 511) / 512) * 128 in
  let full = layer = config.layers - 1 ||
             config.window_pattern.[layer mod String.length config.window_pattern] = 'L' ||
             short_window >= length in
  let mask =
    if full then None
    else
      let positions = arange model.runtime ~integral:true ~start:0 ~stop:length ~step:1 in
      let relative = unsqueeze positions 1 -: unsqueeze positions 0 in
      Some (logical_and (ge_int relative 0) (le_int relative short_window))
  in
  attention ~causal:full ~mask (transpose query 1 2) (transpose key 1 2) (transpose value 1 2)

let logits model tokens =
  let batch = dim tokens 0 and length = dim tokens 1 in
  if length < 1 || length > model.config.context then invalid_arg "sequence exceeds model context";
  let head_shape = [|batch; length; model.config.heads; model.config.width / model.config.heads|] in
  let cos = narrow model.cos 1 0 length and sin = narrow model.sin 1 0 length in
  let base = rms (cast (embedding model.embedding tokens) model.runtime.dtype) in
  let base =
    if length = 1 then base else
    let current = narrow base 1 1 (length - 1) in
    let gate = cast model.smear (dtype base) *: sigmoid (linear model.smear_gate (narrow current 2 0 24)) in
    cat 1 [narrow base 1 0 1; current +: gate *: narrow base 1 0 (length - 1)]
  in
  let rec forward layer x middle =
    if layer = model.config.layers then x -: cast model.backout (dtype x) *: Option.get middle
    else
      let block = model.blocks.(layer) in
      let x = select model.residual 0 layer *: x +: select model.blend 0 layer *: base in
      let normalized = rms x in
      let project weight = reshape (linear weight normalized) head_shape in
      let qk weight = scale (rms (rotate (project weight) cos sin)) 1.2 in
      let query = qk block.query and key = qk block.key in
      let value = project block.value in
      let value = match block.values with
        | None -> value
        | Some { weight; gate } ->
            let gate = scale (sigmoid (linear gate (narrow normalized 2 0 12))) 3. in
            value +: unsqueeze gate (-1) *: reshape (embedding weight tokens) head_shape
      in
      let attended = causal_attention model layer query key value length in
      let x = x +: linear block.output (reshape (transpose attended 1 2) [|batch; length; model.config.width|]) in
      let x = x +: linear block.contract (square (relu (linear block.expand (rms x)))) in
      forward (layer + 1) x (if layer = model.config.layers / 2 then Some x else middle)
  in
  let logits = fp32 (narrow (linear model.head (rms (forward 0 base None))) (-1) 0 model.config.vocab) in
  scale (tanh (div_scalar logits 15.)) 15.

let parameter_count model =
  List.fold_left (fun count (p : parameter) -> count + size p.value) 0 model.parameters

let weights model = List.map (fun p -> p.name, p.value) model.parameters
