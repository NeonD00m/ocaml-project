type t

external init : unit -> unit = "bridge_init"
external import : string -> t = "bridge_import"
external attr : t -> string -> t = "bridge_attr"
external set_attr : t -> string -> t -> unit = "bridge_set_attr"
external get : t -> t -> t = "bridge_get"
external slice : t -> int -> int -> t = "bridge_slice"
external set : t -> t -> t -> unit = "bridge_set"
external invoke : t -> t array -> (string * t) array -> t = "bridge_call"
external none : unit -> t = "bridge_none"
external dict : unit -> t = "bridge_dict"
external int : int -> t = "bridge_int"
external bool : bool -> t = "bridge_bool"
external float : float -> t = "bridge_float"
external string : string -> t = "bridge_string"
external tuple : t array -> t = "bridge_tuple"
external int64_buffer : int array -> t = "bridge_int64_buffer"
external as_int : t -> int = "bridge_as_int"
external as_bool : t -> bool = "bridge_as_bool"
external as_float : t -> float = "bridge_as_float"
external as_string : t -> string = "bridge_as_string"
external length : t -> int = "bridge_length"
external as_ints : t -> int array = "bridge_as_ints"

let call ?(kw = []) fn args = invoke fn (Array.of_list args) (Array.of_list kw)
let meth ?kw obj name args = call ?kw (attr obj name) args
let field obj name = get obj (string name)
let at obj index = get obj (int index)
let ints values = tuple (Array.map int values)
let map fn seq = Array.init (length seq) (fun i -> fn (at seq i))

let with_file path mode fn =
  let file = call (attr (import "builtins") "open") [string path; string mode] in
  Fun.protect ~finally:(fun () -> ignore (meth file "close" [])) (fun () -> fn file)
