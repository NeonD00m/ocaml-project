module T = Torch.Tensor
module S = Torch.Scalar
module K = Torch_core.Kind
module D = Torch.Device

type t = T.t
type dtype = K.packed
type runtime = { device : D.t; dtype : dtype }

external cuda_name_and_capability : unit -> string * int = "nanochat_cuda_info"
external cuda_synchronize : unit -> unit = "nanochat_cuda_synchronize"
external cuda_memory_is_low : unit -> bool = "nanochat_cuda_memory_is_low"

let float32 = K.T K.Float
let int64 = K.T K.Int64
let bfloat16 = K.T K.BFloat16
let shape x = Array.of_list (T.shape x)
let dim x axis =
  let dims = shape x in
  dims.(if axis < 0 then Array.length dims + axis else axis)
let size x = List.fold_left ( * ) 1 (T.shape x)
let float_item = T.float_value
let int_item = T.int_value
let cast x kind = T.to_kind x ~kind
let fp32 x = cast x float32
let dtype = T.kind
let empty rt sizes = T.empty ~size:(Array.to_list sizes) ~options:(float32, rt.device)
let zeros rt sizes = T.zeros ~device:rt.device ~kind:float32 (Array.to_list sizes)
let zeros_like x = T.zeros ~device:(T.device x) ~kind:(dtype x) (T.shape x)
let grad = T.grad
let clear_grad = T.zero_grad
let copy dst src = T.copy_ dst ~src
let enable_grad x = T.set_requires_grad x ~r:true
let without_grad = T.no_grad

let ( +: ) = T.( + )
let ( -: ) = T.( - )
let ( *: ) = T.( * )
let ( /: ) = T.( / )
let scale x factor = T.mul_scalar x (S.float factor)
let add_scalar x value = T.add_scalar x (S.float value)
let div_scalar x divisor = T.div_scalar x (S.float divisor)
let reciprocal = T.reciprocal
let power base exponent = T.pow_scalar (S.float base) ~exponent
let cosine = T.cos
let sine = T.sin
let square = T.square
let sqrt = T.sqrt
let rsqrt = T.rsqrt
let sigmoid = T.sigmoid
let relu = T.relu
let tanh = T.tanh
let sum = T.sum
let reduce name x dims =
  let dim = Some (Array.to_list dims) in
  match name with
  | "mean" -> T.mean_dim x ~dim ~keepdim:true ~dtype:(dtype x)
  | "sum" -> T.sum_dim_intlist x ~dim ~keepdim:true ~dtype:(dtype x)
  | _ -> invalid_arg "unsupported tensor reduction"
let clamp_min x minimum = T.clamp_min x ~min:(S.float minimum)
let ge_int x value = T.ge x (S.int value)
let le_int x value = T.le x (S.int value)
let gt_int x value = T.gt x (S.int value)
let logical_and = T.logical_and
let lerp x y amount = T.lerp x ~end_:y ~weight:(S.float amount)
let norm x dimensions =
  T.norm_scalaropt_dim x ~p:(S.float 2.) ~dim:(Array.to_list dimensions) ~keepdim:true
let matmul = T.matmul
let add_batched_matmul base left right ~beta ~alpha =
  T.baddbmm base ~batch1:left ~batch2:right ~beta:(S.float beta) ~alpha:(S.float alpha)
let transpose x a b = T.transpose x ~dim0:a ~dim1:b
let unsqueeze x axis = T.unsqueeze x ~dim:axis
let reshape x sizes = T.reshape x ~shape:(Array.to_list sizes)
let narrow x axis start length = T.narrow x ~dim:axis ~start ~length
let select x axis index = T.select x ~dim:axis ~index
let cat axis xs = T.cat xs ~dim:axis
let stack xs = T.stack (Array.to_list xs) ~dim:0
let embedding weight indices =
  T.embedding ~weight ~indices ~padding_idx:(-1) ~scale_grad_by_freq:false ~sparse:false
let linear weight x = T.linear x ~weight:(cast weight (dtype x)) ~bias:None
let rms x = T.rms_norm x ~normalized_shape:[dim x (-1)] ~weight:None ~eps:None
let cross_entropy ~mean logits target =
  let reduction = if mean then Torch_core.Reduction.Elementwise_mean else Torch_core.Reduction.None in
  T.cross_entropy_loss (reshape logits [|-1; dim logits (-1)|])
    ~target:(reshape target [|-1|]) ~weight:None ~reduction ~ignore_index:(-1) ~label_smoothing:0.
let attention ~causal ~mask query key value =
  T.scaled_dot_product_attention ~query ~key ~value ~attn_mask:mask ~dropout_p:0.
    ~is_causal:causal ~scale:None ~enable_gqa:false

let normal x ~std = ignore (T.normal_ x ~mean:0. ~std)
let uniform x ~lower ~upper = ignore (T.uniform_ x ~from:lower ~to_:upper)
let floats rt values = T.of_float1 ~device:rt.device values
let arange rt ~integral ~start ~stop ~step =
  let kind = if integral then int64 else float32 in
  T.arange_start_step ~start:(S.int start) ~end_:(S.int stop) ~step:(S.int step)
    ~options:(kind, rt.device) ()
let backward x = T.backward x
let index_vector x index = T.index_select x ~dim:0 ~index
let argmax x = int_item (T.argmax x)
let top_k x k =
  let values, _ = T.topk x ~k ~dim:0 ~largest:true ~sorted:true in
  T.masked_fill x ~mask:(T.lt_tensor x (select values 0 (-1))) ~value:(S.float neg_infinity)
let softmax x = T.softmax x ~dim:0 ~dtype:(dtype x)
let sampler _ seed =
  Torch_core.Wrapper.manual_seed seed;
  fun probs -> int_item (T.multinomial probs ~num_samples:1 ~replacement:false)
let tokens rt sizes values = reshape (T.of_int1 ~device:rt.device values) sizes

let batch_upload rt batch context =
  if D.is_cuda rt.device then begin
    let host = T.pin_memory (T.zeros ~kind:int64 [2 * batch * context]) ~device:None in
    let device = T.to_device ~device:rt.device host in
    let view = reshape device [|2; batch; context|] in
    let input = select view 0 0 and target = select view 0 1 in
    (* The caller synchronizes the previous upload before reusing host storage. *)
    fun values ->
      copy host (T.of_int1 values);
      T.copy_nonblocking_ device ~src:host;
      input, target
  end else
    fun values ->
      let data = tokens rt [|2; batch; context|] values in
      select data 0 0, select data 0 1

let checkpoint_extension = ".ot"
let save_weights filename named_tensors =
  let named_tensors = List.map (fun (name, tensor) -> name, T.to_device ~device:D.Cpu tensor) named_tensors in
  Torch.Serialize.save_multi ~named_tensors ~filename

let load_weights _ filename parameters =
  if Filename.check_suffix filename ".pt" then
    invalid_arg "Convert Python .pt weights with convert-checkpoint.sh before loading them in OCaml Torch";
  let names = List.map fst parameters in
  let weights = Torch.Serialize.load_multi ~names ~filename in
  List.iter2 (fun (name, dst) src ->
      if shape src <> shape dst then failwith ("Checkpoint shape mismatch: " ^ name);
      copy dst src) parameters weights

let save_token_bytes directory bytes =
  Torch.Serialize.save (cast (T.of_int1 bytes) (K.T K.Int))
    ~filename:(Filename.concat directory "token_bytes.ot")

let sync runtime = if D.is_cuda runtime.device then cuda_synchronize ()

(* The bindings account for CPU storage in the GC. On CUDA, reclaim unreachable
   tensor handles together and collect earlier when device headroom shrinks. *)
let collect_temporaries runtime step =
  if not (D.is_cuda runtime.device) || step mod 4 = 0 || cuda_memory_is_low () then
    Gc.full_major ()

let initialize ~device:requested ~precision seed =
  Python.init ();
  let available = Torch.Cuda.is_available () in
  let device = match requested with
    | "auto" -> if available then D.Cuda 0 else D.Cpu
    | "cuda" when available -> D.Cuda 0
    | "cuda" -> failwith "CUDA is unavailable in this LibTorch build"
    | "cpu" -> D.Cpu
    | _ -> invalid_arg "device must be auto, cuda, or cpu"
  in
  let name, capability =
    if D.is_cuda device then cuda_name_and_capability () else "CPU", 0 in
  let dtype, dtype_name = match precision with
    | ("auto" | "bfloat16") when capability >= 8 -> bfloat16, "bfloat16"
    | "auto" | "float32" -> float32, "float32"
    | "bfloat16" -> invalid_arg "bfloat16 requires a compatible CUDA device"
    | _ -> invalid_arg "precision must be auto, float32, or bfloat16"
  in
  Torch_core.Wrapper.manual_seed seed;
  Printf.printf "OCaml Torch / LibTorch, %s, %s\n%!" name dtype_name;
  { device; dtype }
