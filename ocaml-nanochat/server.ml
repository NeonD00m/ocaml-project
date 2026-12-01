(* A small HTTP/1.1 server with JSON support, built only on the Unix library.
   It handles one connection at a time, which suits a single CPU model. *)

type json =
  | Null
  | Bool of bool
  | Number of float
  | String of string
  | Array of json list
  | Object of (string * json) list

exception Bad_request of string
exception Too_many_requests of int (* seconds until the client may retry *)

let parse_json text =
  let n = String.length text and i = ref 0 in
  let fail what = raise (Bad_request ("invalid JSON: " ^ what)) in
  let peek () = if !i < n then text.[!i] else '\000' in
  let rec skip () =
    match peek () with ' ' | '\t' | '\n' | '\r' -> incr i; skip () | _ -> ()
  in
  let expect c =
    skip ();
    if peek () <> c then fail (Printf.sprintf "expected '%c'" c);
    incr i
  in
  let literal word value =
    let m = String.length word in
    if !i + m <= n && String.sub text !i m = word then (i := !i + m; value)
    else fail "unknown literal"
  in
  let hex4 () =
    if !i + 4 > n then fail "short \\u escape";
    let v = int_of_string_opt ("0x" ^ String.sub text !i 4) in
    i := !i + 4;
    match v with Some v -> v | None -> fail "bad \\u escape"
  in
  let string () =
    expect '"';
    let b = Buffer.create 64 in
    let rec go () =
      if !i >= n then fail "unterminated string";
      let c = text.[!i] in
      incr i;
      match c with
      | '"' -> Buffer.contents b
      | '\\' ->
          if !i >= n then fail "unterminated escape";
          let e = text.[!i] in
          incr i;
          (match e with
           | '"' | '\\' | '/' -> Buffer.add_char b e
           | 'b' -> Buffer.add_char b '\b'
           | 'f' -> Buffer.add_char b '\012'
           | 'n' -> Buffer.add_char b '\n'
           | 'r' -> Buffer.add_char b '\r'
           | 't' -> Buffer.add_char b '\t'
           | 'u' ->
               let high = hex4 () in
               let code =
                 if high >= 0xD800 && high <= 0xDBFF && !i + 6 <= n
                    && text.[!i] = '\\' && text.[!i + 1] = 'u' then begin
                   i := !i + 2;
                   let low = hex4 () in
                   if low < 0xDC00 || low > 0xDFFF then fail "bad surrogate pair";
                   0x10000 + ((high - 0xD800) lsl 10) + (low - 0xDC00)
                 end else high
               in
               if not (Uchar.is_valid code) then fail "bad code point";
               Buffer.add_utf_8_uchar b (Uchar.of_int code)
           | _ -> fail "bad escape");
          go ()
      | c when Char.code c < 0x20 -> fail "control character in string"
      | c -> Buffer.add_char b c; go ()
    in
    go ()
  in
  let number () =
    let start = !i in
    while !i < n && (match text.[!i] with
        | '0' .. '9' | '-' | '+' | '.' | 'e' | 'E' -> true
        | _ -> false) do incr i done;
    match float_of_string_opt (String.sub text start (!i - start)) with
    | Some f -> Number f
    | None -> fail "bad number"
  in
  let rec value depth =
    if depth > 32 then fail "nested too deeply";
    skip ();
    match peek () with
    | '{' ->
        incr i; skip ();
        if peek () = '}' then (incr i; Object []) else
        let rec fields acc =
          let key = string () in
          expect ':';
          let v = value (depth + 1) in
          skip ();
          match peek () with
          | ',' -> incr i; fields ((key, v) :: acc)
          | '}' -> incr i; Object (List.rev ((key, v) :: acc))
          | _ -> fail "expected ',' or '}'"
        in
        fields []
    | '[' ->
        incr i; skip ();
        if peek () = ']' then (incr i; Array []) else
        let rec items acc =
          let v = value (depth + 1) in
          skip ();
          match peek () with
          | ',' -> incr i; items (v :: acc)
          | ']' -> incr i; Array (List.rev (v :: acc))
          | _ -> fail "expected ',' or ']'"
        in
        items []
    | '"' -> String (string ())
    | 't' -> literal "true" (Bool true)
    | 'f' -> literal "false" (Bool false)
    | 'n' -> literal "null" Null
    | '-' | '0' .. '9' -> number ()
    | _ -> fail "unexpected character"
  in
  let v = value 0 in
  skip ();
  if !i <> n then fail "trailing data";
  v

let quote s =
  let b = Buffer.create (String.length s + 2) in
  Buffer.add_char b '"';
  String.iter (function
      | '"' -> Buffer.add_string b "\\\""
      | '\\' -> Buffer.add_string b "\\\\"
      | '\n' -> Buffer.add_string b "\\n"
      | '\r' -> Buffer.add_string b "\\r"
      | '\t' -> Buffer.add_string b "\\t"
      | c when Char.code c < 0x20 -> Buffer.add_string b (Printf.sprintf "\\u%04x" (Char.code c))
      | c -> Buffer.add_char b c) s;
  Buffer.add_char b '"';
  Buffer.contents b

let rec to_string = function
  | Null -> "null"
  | Bool b -> string_of_bool b
  | Number f when Float.is_integer f && Float.abs f < 1e15 -> Printf.sprintf "%.0f" f
  | Number f -> Printf.sprintf "%.17g" f
  | String s -> quote s
  | Array items -> "[" ^ String.concat "," (List.map to_string items) ^ "]"
  | Object fields ->
      "{" ^ String.concat "," (List.map (fun (k, v) -> quote k ^ ":" ^ to_string v) fields) ^ "}"

let error_body message = to_string (Object ["error", String message])

type request = {
  meth : string;
  path : string;
  headers : (string * string) list;
  body : string;
  client : string; (* caller's IP address, used for rate limiting and logs *)
}

(* Behind Tailscale Funnel every connection comes from the local proxy, which appends the
   real caller to X-Forwarded-For. Trust that header only when the peer is this machine,
   and take the last entry, the one the proxy added. *)
let client_address ~peer headers =
  let local = peer = "127.0.0.1" || peer = "::1" in
  match List.assoc_opt "x-forwarded-for" headers with
  | Some forwarded when local ->
      (match List.rev (String.split_on_char ',' forwarded) with
       | last :: _ when String.trim last <> "" -> String.trim last
       | _ -> peer)
  | _ -> peer

(* Token bucket per client: up to [burst] requests at once, refilled at [per_minute].
   A [per_minute] of 0 turns limiting off. *)
type limiter = { rate : float; burst : float; buckets : (string, float * float) Hashtbl.t }

let limiter ~per_minute ~burst =
  { rate = float per_minute /. 60.; burst = float (max 1 burst); buckets = Hashtbl.create 256 }

let check limiter client =
  if limiter.rate > 0. then begin
    let now = Unix.gettimeofday () in
    let refill (tokens, last) = Float.min limiter.burst (tokens +. (now -. last) *. limiter.rate) in
    if Hashtbl.length limiter.buckets > 10_000 then
      Hashtbl.filter_map_inplace (fun _ bucket ->
          if refill bucket >= limiter.burst then None else Some bucket) limiter.buckets;
    let tokens =
      match Hashtbl.find_opt limiter.buckets client with
      | Some bucket -> refill bucket
      | None -> limiter.burst
    in
    if tokens < 1. then
      raise (Too_many_requests (int_of_float (Float.ceil ((1. -. tokens) /. limiter.rate))));
    Hashtbl.replace limiter.buckets client (tokens -. 1., now)
  end

let max_header = 16_384
let max_body = 65_536

let find_sub s sub =
  let n = String.length s and m = String.length sub in
  let rec go i = if i + m > n then None else if String.sub s i m = sub then Some i else go (i + 1) in
  go 0

let read_request ~peer fd =
  let buf = Buffer.create 1024 and chunk = Bytes.create 4096 in
  let read_more () =
    let k = Unix.read fd chunk 0 (Bytes.length chunk) in
    if k = 0 then raise (Bad_request "connection closed early");
    Buffer.add_subbytes buf chunk 0 k
  in
  let rec header_end () =
    match find_sub (Buffer.contents buf) "\r\n\r\n" with
    | Some i -> i
    | None ->
        if Buffer.length buf > max_header then raise (Bad_request "headers too large");
        read_more ();
        header_end ()
  in
  let head_length = header_end () in
  let head = Buffer.sub buf 0 head_length in
  match List.map String.trim (String.split_on_char '\n' head) with
  | [] -> raise (Bad_request "empty request")
  | first :: rest ->
      let meth, target =
        match String.split_on_char ' ' first with
        | m :: t :: _ -> m, t
        | _ -> raise (Bad_request "bad request line")
      in
      let path =
        match String.index_opt target '?' with Some k -> String.sub target 0 k | None -> target
      in
      let headers =
        List.filter_map (fun line ->
            match String.index_opt line ':' with
            | None -> None
            | Some k ->
                Some (String.lowercase_ascii (String.trim (String.sub line 0 k)),
                      String.trim (String.sub line (k + 1) (String.length line - k - 1))))
          rest
      in
      if List.mem_assoc "transfer-encoding" headers then
        raise (Bad_request "chunked bodies are not supported");
      let length =
        match List.assoc_opt "content-length" headers with
        | None -> 0
        | Some v ->
            match int_of_string_opt v with
            | Some n when n >= 0 && n <= max_body -> n
            | _ -> raise (Bad_request "bad or too large Content-Length")
      in
      let start = head_length + 4 in
      while Buffer.length buf - start < length do read_more () done;
      { meth; path; headers; body = Buffer.sub buf start length;
        client = client_address ~peer headers }

let status_text = function
  | 200 -> "OK"
  | 204 -> "No Content"
  | 400 -> "Bad Request"
  | 404 -> "Not Found"
  | 405 -> "Method Not Allowed"
  | 429 -> "Too Many Requests"
  | _ -> "Internal Server Error"

let respond ?(extra = []) fd ~origin status body =
  let headers = [
    "Content-Type", "application/json; charset=utf-8";
    "Content-Length", string_of_int (String.length body);
    "Connection", "close";
    "Access-Control-Allow-Origin", origin;
    "Access-Control-Allow-Methods", "GET, POST, OPTIONS";
    "Access-Control-Allow-Headers", "Content-Type";
    "Access-Control-Max-Age", "600";
  ] @ extra in
  let head =
    Printf.sprintf "HTTP/1.1 %d %s\r\n%s\r\n" status (status_text status)
      (String.concat "" (List.map (fun (k, v) -> k ^ ": " ^ v ^ "\r\n") headers))
  in
  let data = Bytes.of_string (head ^ body) in
  ignore (Unix.write fd data 0 (Bytes.length data))

(* [handle] returns a status code and a JSON body. Raising [Bad_request] gives a 400 and
   [Too_many_requests] a 429; any other exception gives a 500 without stopping the server. *)
let serve ~host ~port ~origin handle =
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  let socket = Unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
  Unix.setsockopt socket Unix.SO_REUSEADDR true;
  Unix.bind socket (Unix.ADDR_INET (Unix.inet_addr_of_string host, port));
  Unix.listen socket 16;
  Printf.printf "Listening on http://%s:%d\n%!" host port;
  while true do
    let fd, address = Unix.accept socket in
    let peer =
      match address with
      | Unix.ADDR_INET (ip, _) -> Unix.string_of_inet_addr ip
      | Unix.ADDR_UNIX _ -> "local"
    in
    (try
       Unix.setsockopt_float fd Unix.SO_RCVTIMEO 10.;
       Unix.setsockopt_float fd Unix.SO_SNDTIMEO 10.;
       let started = Unix.gettimeofday () in
       let label, (status, body), extra =
         match read_request ~peer fd with
         | exception Bad_request message -> peer ^ " ?", (400, error_body message), []
         | request ->
             let label = request.client ^ " " ^ request.meth ^ " " ^ request.path in
             (try label, handle request, [] with
              | Bad_request message -> label, (400, error_body message), []
              | Too_many_requests wait ->
                  label, (429, error_body "too many requests, slow down"),
                  ["Retry-After", string_of_int wait]
              | e ->
                  Printf.eprintf "handler error: %s\n%!" (Printexc.to_string e);
                  label, (500, error_body "internal error"), [])
       in
       respond ~extra fd ~origin status body;
       Printf.printf "%s -> %d (%.2fs)\n%!" label status (Unix.gettimeofday () -. started)
     with e -> Printf.eprintf "connection error: %s\n%!" (Printexc.to_string e));
    (try Unix.close fd with Unix.Unix_error _ -> ())
  done
