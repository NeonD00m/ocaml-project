let modulo = 1_000_003

(* Tail-recursive: reuses stack *)
let rec fib n a b =
  if n = 0 then a
  else
    (* [Call-by-Value] *)
    (* (+) strictly for ints *)
    let next = (a + b) mod modulo in
    fib (n - 1) b next

let () =
  (* Runs 10,000,000 steps in O(1) memory out of the box *)
  Printf.printf "Result: %d\n" 	(fib 10_000_000 0 1)
