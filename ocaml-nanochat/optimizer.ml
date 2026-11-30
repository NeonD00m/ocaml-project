open Tensor

type adam = {
  parameter : t;
  first : t;
  second : t;
  rate : float;
  beta1 : float;
  beta2 : float;
  decay : float;
}

type muon = { matrices : t array; momentum : t; variance : t; rows : int; columns : int }
type state = { adam : adam list; muon : muon list; dtype : Tensor.dtype; matrix_rate : float; decay : float }

let create (model : Model.model) batch_tokens =
  let matrix_groups = Hashtbl.create 8 in
  let scale_lr = Float.sqrt (float batch_tokens /. 524288.) in
  let width_scale = Float.sqrt (768. /. float model.config.width) in
  let adam = List.filter_map (fun (p : Model.parameter) ->
      match p.group with
      | Matrix ->
          let dims = shape p.value in
          let key = dims.(0), dims.(1) in
          let values = Option.value ~default:[] (Hashtbl.find_opt matrix_groups key) in
          Hashtbl.replace matrix_groups key (p.value :: values);
          None
      | group ->
          let rate, beta1, beta2, decay = match group with
            | Head -> 0.008 *. scale_lr *. width_scale, 0.8, 0.96, 0.01
            | Embedding when p.name = "transformer.wte.weight" ->
                0.3 *. scale_lr *. width_scale, 0.8, 0.995, 0.001
            | Embedding -> 0.15 *. scale_lr *. width_scale, 0.8, 0.995, 0.01
            | Residual -> 0.005 *. scale_lr, 0.8, 0.95, 0.05
            | Blend -> 0.5 *. scale_lr, 0.96, 0.95, 0.
            | Scalar -> 0.2, 0.8, 0.95, 0.
            | Matrix -> assert false
          in
          Some { parameter = p.value; first = zeros_like p.value; second = zeros_like p.value;
                 rate; beta1; beta2; decay }) model.parameters
  in
  let muon =
    Hashtbl.to_seq matrix_groups |> List.of_seq |> List.sort (fun (a, _) (b, _) -> compare a b)
    |> List.map (fun ((rows, columns), values) ->
        let matrices = Array.of_list (List.rev values) in
        let count = Array.length matrices in
        let momentum = zeros model.runtime [|count; rows; columns|] in
        let variance = zeros model.runtime
            (if rows >= columns then [|count; rows; 1|] else [|count; 1; columns|]) in
        { matrices; momentum; variance; rows; columns })
  in
  let scaling_parameters layers width =
    let vocab = (model.config.vocab + 63) / 64 * 64 in
    let head_width = model.config.width / model.config.heads in
    (vocab * width) + (12 * layers * width * width) +
    (((layers + 1) / 2) * (width / head_width) * 12)
  in
  let ref_width = 12 * (model.config.width / model.config.layers) in
  let head_width = model.config.width / model.config.heads in
  let ref_width = (ref_width + head_width - 1) / head_width * head_width in
  let decay = 0.28 *. scale_lr *. float (scaling_parameters 12 ref_width) /.
              float (scaling_parameters model.config.layers model.config.width) in
  { adam; muon; dtype = model.runtime.dtype; matrix_rate = 0.02 *. scale_lr; decay }

let step_adam step multiplier (state : adam) =
  let lr = state.rate *. multiplier in
  let gradient = fp32 (grad state.parameter) in
  let first = lerp (fp32 state.first) gradient (1. -. state.beta1) in
  let second = lerp (fp32 state.second) (square gradient) (1. -. state.beta2) in
  let correction1 = 1. -. (state.beta1 ** float step) in
  let correction2 = 1. -. (state.beta2 ** float step) in
  let denominator = add_scalar (sqrt (div_scalar second correction2)) 1e-10 in
  let updated = scale (fp32 state.parameter) (1. -. lr *. state.decay)
                -: scale (first /: denominator) (lr /. correction1) in
  copy state.parameter updated;
  copy state.first first;
  copy state.second second

let polar_coefficients = [
  8.156554524902461, -22.48329292557795, 15.878769915207462;
  4.042929935166739, -2.808917465908714, 0.5000178451051316;
  3.8916678022926607, -2.772484153217685, 0.5060648178503393;
  3.285753657755655, -2.3681294933425376, 0.46449024233003106;
  2.3465413258596377, -1.7097828382687081, 0.42323551169305323
]

let orthogonalize dtype rows columns gradient =
  let x = cast gradient dtype in
  let target = div_scalar (norm (fp32 x) [|-2; -1|]) (Float.sqrt (float rows)) in
  let row_norm = clamp_min (norm (fp32 x) [|-1|]) 1e-6 in
  let x = x *: cast (target /: row_norm) dtype in
  let x = x /: add_scalar (scale (norm x [|-2; -1|]) 1.01) 1e-6 in
  let x = List.fold_left (fun x (a, b, c) ->
      let xt = transpose x (-2) (-1) in
      let gram = if rows > columns then matmul xt x else matmul x xt in
      let polynomial = add_batched_matmul gram gram gram ~beta:b ~alpha:c in
      let left, right = if rows > columns then x, polynomial else polynomial, x in
      add_batched_matmul x left right ~beta:a ~alpha:1.)
      x polar_coefficients in
  let x = fp32 x in
  let desired = Float.sqrt (float (min rows columns)) in
  x *: scale (reciprocal (clamp_min (norm x [|-2; -1|]) 1e-6)) desired

let step_muon dtype lr decay momentum group =
  let gradient = stack (Array.map grad group.matrices) in
  let parameters = stack group.matrices in
  copy group.momentum (lerp group.momentum gradient (1. -. momentum));
  let update = orthogonalize dtype group.rows group.columns (lerp gradient group.momentum momentum) in
  let axis, count = if group.rows >= group.columns then -1, group.columns else -2, group.rows in
  let mean_sq = reduce "mean" (square update) [|axis|] in
  let magnitude energy = sqrt (reduce "sum" energy [|-2; -1|]) in
  let energy = scale mean_sq (float count) in
  copy group.variance (lerp group.variance mean_sq 0.1);
  let adaptive = rsqrt (clamp_min group.variance 1e-10) in
  let after = magnitude (energy *: square adaptive) in
  let update = update *: adaptive *: (magnitude energy /: clamp_min after 1e-10) in
  let lr = lr *. Float.sqrt (max 1. (float group.rows /. float group.columns)) in
  let mask = ge_int (update *: parameters) 0 in
  let next = parameters -: (scale update lr +: scale parameters (lr *. decay) *: mask) in
  Array.iteri (fun i parameter -> copy parameter (select next 0 i)) group.matrices

let step state ~index ~steps ~warmup =
  let warmdown = int_of_float (Float.round (0.65 *. float steps)) in
  let start = steps - warmdown in
  let multiplier =
    if index < warmup then float (index + 1) /. float warmup
    else if index <= start then 1.
    else 0.05 +. 0.95 *. float (steps - index) /. float warmdown
  in
  let momentum =
    if index < 400 then 0.85 +. 0.12 *. float index /. 400.
    else if index >= start then 0.97 -. 0.07 *. float (index - start) /. float warmdown
    else 0.97
  in
  let decay = state.decay *. 0.5 *. (1. +. cos (Float.pi *. float index /. float steps)) in
  without_grad (fun () ->
      List.iter (step_adam (index + 1) multiplier) state.adam;
      List.iter (step_muon state.dtype (state.matrix_rate *. multiplier) decay momentum) state.muon)
