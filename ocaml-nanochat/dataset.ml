module P = Python

type split = Train | Validation
type shard = { file : P.t; groups : int }
type cursor = {
  shards : shard array;
  mutable file_index : int;
  mutable row_group : int;
  mutable rows : P.t;
  mutable row_count : int;
  mutable offset : int;
}

let shard_paths directory =
  let paths = Sys.readdir directory |> Array.to_list
              |> List.filter (fun name -> Filename.check_suffix name ".parquet")
              |> List.sort String.compare |> List.map (Filename.concat directory)
              |> Array.of_list in
  if Array.length paths < 2 then
    invalid_arg "expected at least one training Parquet shard and one validation shard";
  paths

let create directory split =
  let paths = shard_paths directory in
  let last = Array.length paths - 1 in
  let paths = match split with
    | Train -> Array.sub paths 0 last
    | Validation -> [|paths.(last)|]
  in
  let parquet_file = P.attr (P.import "pyarrow.parquet") "ParquetFile" in
  let shards = Array.map (fun path ->
      let file = P.call parquet_file [P.string path] in
      let groups = P.as_int (P.attr file "num_row_groups") in
      let rows = P.as_int (P.attr (P.attr file "metadata") "num_rows") in
      if rows = 0 then invalid_arg ("empty Parquet shard: " ^ path);
      { file; groups }) paths
  in
  { shards; file_index = 0; row_group = 0; rows = P.tuple [||]; row_count = 0; offset = 0 }

let rec next reader maximum =
  if reader.offset < reader.row_count then begin
    let stop = min reader.row_count (reader.offset + maximum) in
    let result = P.slice reader.rows reader.offset stop in
    reader.offset <- stop;
    result
  end else begin
    let shard = reader.shards.(reader.file_index) in
    if reader.row_group = shard.groups then begin
      reader.file_index <- (reader.file_index + 1) mod Array.length reader.shards;
      reader.row_group <- 0
    end else begin
      let table = P.meth ~kw:["columns", P.tuple [|P.string "text"|]]
          shard.file "read_row_group" [P.int reader.row_group] in
      let column = P.meth table "column" [P.int 0] in
      reader.rows <- P.meth column "to_pylist" [];
      reader.row_count <- P.length reader.rows;
      reader.offset <- 0;
      reader.row_group <- reader.row_group + 1
    end;
    next reader maximum
  end
