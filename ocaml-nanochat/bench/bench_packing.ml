let read_documents path =
  In_channel.with_open_text path (fun input ->
      In_channel.fold_lines (fun docs line ->
          let tokens = String.split_on_char ' ' line |> List.map int_of_string in
          Array.of_list tokens :: docs) [] input
      |> List.rev |> Array.of_list)

let packer documents =
  let offset = ref 0 in
  let read_documents () =
    let length = min Packing.refill_size (Array.length documents - !offset) in
    let batch = Array.sub documents !offset length in
    offset := (!offset + length) mod Array.length documents;
    batch
  in
  Packing.create ~read_documents ~batch:16 ~context:256

let () =
  let mode = Sys.argv.(1) in
  let documents = read_documents Sys.argv.(2) in
  let batches = int_of_string Sys.argv.(3) in
  match mode with
  | "check" ->
      let packer = packer documents in
      set_binary_mode_out stdout true;
      for _ = 1 to batches do
        Array.iter (output_binary_int stdout) (Packing.next packer)
      done
  | "time" ->
      let warmup = packer documents in
      for _ = 1 to 20 do ignore (Packing.next warmup) done;
      let packer = packer documents in
      let started = Unix.gettimeofday () in
      for _ = 1 to batches do ignore (Packing.next packer) done;
      Printf.printf "%.9f\n" (Unix.gettimeofday () -. started)
  | _ -> invalid_arg "expected check or time"
