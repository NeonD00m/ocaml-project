type t = { packer : Packing.t; upload : int array -> Tensor.t * Tensor.t }

let create ~runtime ~data ~split ~tokenizer ~batch ~context =
  let documents = Dataset.create data split in
  let read_documents () = Tokenizer.encode_batch tokenizer (Dataset.next documents Packing.refill_size) in
  { packer = Packing.create ~read_documents ~batch ~context;
    upload = Tensor.batch_upload runtime batch context }

let next loader = loader.upload (Packing.next loader.packer)
