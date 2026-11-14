(* F(n) modulo 1,000,003. The accumulator values stay small. *)
let modulus = 1_000_003

let rec fib_tail remaining a b =
  if remaining = 0 then a
  else (fib_tail [@tailcall]) (remaining - 1) b ((a + b) mod modulus)

let () =
  let n =
    try
      if Array.length Sys.argv <> 2 then raise Exit;
      let n = int_of_string Sys.argv.(1) in
      if n < 0 || n > 1_000_000_000 then raise Exit;
      n
    with _ ->
      prerr_endline "Usage: fib_ocaml N (0 <= N <= 1000000000)";
      exit 1
  in
  try
    let result = fib_tail n 0 1 in
    Printf.printf "{\"status\":\"ok\",\"result\":%d}\n" result
  with Stack_overflow ->
    print_endline "{\"status\":\"stack_overflow\",\"result\":null}";
    exit 2

