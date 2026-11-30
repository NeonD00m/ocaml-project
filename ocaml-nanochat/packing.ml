type t = {
  read_documents : unit -> int array array;
  buffer : int array array;
  mutable count : int;
  batch : int;
  context : int;
  tokens : int array;
  row : int array;
}

let refill_size = 128
let minimum_buffer_size = 1000

let create ~read_documents ~batch ~context =
  { read_documents; buffer = Array.make (minimum_buffer_size + refill_size) [||];
    count = 0; batch; context; tokens = Array.make (2 * batch * context) 0;
    row = Array.make (context + 1) 0 }

let take packer remaining =
  while packer.count < minimum_buffer_size do
    let tokens = packer.read_documents () in
    Array.blit tokens 0 packer.buffer packer.count (Array.length tokens);
    packer.count <- packer.count + Array.length tokens
  done;
  let best = ref (-1) and best_length = ref 0 and shortest = ref 0 in
  for i = 0 to packer.count - 1 do
    let length = Array.length packer.buffer.(i) in
    if length < Array.length packer.buffer.(!shortest) then shortest := i;
    if length <= remaining && length > !best_length then begin
      best := i;
      best_length := length
    end
  done;
  let index = if !best < 0 then !shortest else !best in
  let document = packer.buffer.(index) in
  packer.count <- packer.count - 1;
  Array.blit packer.buffer (index + 1) packer.buffer index (packer.count - index);
  packer.buffer.(packer.count) <- [||];
  document

(* The returned buffer holds inputs followed by targets and is reused on the next call. *)
let next packer =
  let total = packer.batch * packer.context in
  let tokens = packer.tokens and row = packer.row in
  for i = 0 to packer.batch - 1 do
    let rec pack position =
      let remaining = Array.length row - position in
      if remaining > 0 then begin
        let doc = take packer remaining in
        let used = min remaining (Array.length doc) in
        Array.blit doc 0 row position used;
        (pack [@tailcall]) (position + used)
      end
    in
    pack 0;
    let offset = i * packer.context in
    Array.blit row 0 tokens offset packer.context;
    Array.blit row 1 tokens (total + offset) packer.context
  done;
  tokens
