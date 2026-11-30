"""Prepare the shared text-only FineWeb-Edu training and validation files."""

import argparse
from itertools import chain
import json
from pathlib import Path
from time import perf_counter

import pyarrow as pa
import pyarrow.parquet as pq


TRAIN_SHARD = "000_00000.parquet"
VALIDATION_SHARDS = ("012_00000.parquet", "013_00000.parquet")
VALIDATION_DOCS_PER_SHARD = 8192
ROW_GROUP_SIZE = 1024
SCHEMA = pa.schema([("text", pa.string())])


def text_batches(path):
    for batch in pq.ParquetFile(path).iter_batches(batch_size=ROW_GROUP_SIZE, columns=["text"]):
        yield [text for text in batch.column(0).to_pylist() if text and text.strip()]


def validation_docs(path):
    texts = []
    for batch in text_batches(path):
        texts.extend(batch[:VALIDATION_DOCS_PER_SHARD - len(texts)])
        if len(texts) == VALIDATION_DOCS_PER_SHARD:
            return texts
    raise ValueError(f"Not enough validation documents in {path}")


def write_texts(writer, texts):
    if texts:
        table = pa.Table.from_arrays([pa.array(texts, type=pa.string())], schema=SCHEMA)
        writer.write_table(table, row_group_size=ROW_GROUP_SIZE)


def prepare(source, output):
    started = perf_counter()
    output.mkdir(parents=True)
    validation = [validation_docs(source / name) for name in VALIDATION_SHARDS]
    # Alternate the two holdouts so every evaluation starts with both sources.
    validation = list(dict.fromkeys(chain.from_iterable(zip(*validation))))
    held_out_text = set(validation)
    with pq.ParquetWriter(output / "zz-validation.parquet", SCHEMA, compression="zstd") as writer:
        write_texts(writer, validation)

    read_docs = used_docs = chars = max_chars = 0
    with pq.ParquetWriter(output / "train-000.parquet", SCHEMA, compression="zstd") as writer:
        for batch in text_batches(source / TRAIN_SHARD):
            read_docs += len(batch)
            texts = [text for text in batch if text not in held_out_text]
            used_docs += len(texts)
            chars += sum(map(len, texts))
            if texts:
                max_chars = max(max_chars, max(map(len, texts)))
            write_texts(writer, texts)
    if used_docs == 0:
        raise ValueError("The input shard provided no usable training documents")

    manifest = {
        "dataset": "HuggingFaceFW/fineweb-edu",
        "revision": "87f0914",
        "subset": "sample/10BT",
        "training_source": TRAIN_SHARD,
        "validation_sources": VALIDATION_SHARDS,
        "validation_sample": "first 8192 nonblank documents per source, interleaved and exact-deduplicated",
        "training_docs": used_docs,
        "validation_docs": len(validation),
        "training_docs_removed_for_exact_validation_overlap": read_docs - used_docs,
        "training_characters": chars,
        "longest_training_document_characters": max_chars,
        "preparation_wall_seconds": perf_counter() - started,
    }
    (output / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    prepare(args.source, args.output)
