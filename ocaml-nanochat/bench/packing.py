"""Benchmark nanochat's CPU batch packing on identical token IDs."""

import argparse
from array import array
import json
import os
from pathlib import Path
import pickle
from shutil import copyfile, which
from statistics import median
import subprocess
import sys
from tempfile import TemporaryDirectory
from time import perf_counter

import pyarrow.parquet as pq


BATCH = 16
CONTEXT = 256
REFILL = 128
BUFFER_SIZE = 1000
PORT = Path(__file__).resolve().parents[1]
PILOT = PORT.parent / "nanochat" / "dev-ignore" / "tinystories-pilot"


def packed_batches(documents):
    buffer = []
    offset = 0
    row = [0] * (CONTEXT + 1)
    tokens = [0] * (2 * BATCH * CONTEXT)
    target_start = BATCH * CONTEXT
    while True:
        for i in range(BATCH):
            position = 0
            while position < len(row):
                while len(buffer) < BUFFER_SIZE:
                    end = min(offset + REFILL, len(documents))
                    buffer.extend(documents[offset:end])
                    offset = end % len(documents)

                remaining = len(row) - position
                best_index, best_length = -1, 0
                shortest_index, shortest_length = 0, len(buffer[0])
                for index, doc in enumerate(buffer):
                    length = len(doc)
                    if length < shortest_length:
                        shortest_index, shortest_length = index, length
                    if best_length < length <= remaining:
                        best_index, best_length = index, length

                if best_index >= 0:
                    doc = buffer.pop(best_index)
                else:
                    doc = buffer.pop(shortest_index)[:remaining]
                end = position + len(doc)
                row[position:end] = doc
                position = end

            start = i * CONTEXT
            tokens[start:start + CONTEXT] = row[:-1]
            start += target_start
            tokens[start:start + CONTEXT] = row[1:]
        yield tokens


def read_documents(data, tokenizer):
    shards = sorted(data.glob("*.parquet"))
    if len(shards) < 2:
        raise ValueError("Expected separate training and validation shards")
    batch = next(pq.ParquetFile(shards[0]).iter_batches(batch_size=8192, columns=["text"]))
    with (tokenizer / "tokenizer.pkl").open("rb") as saved:
        encoding = pickle.load(saved)
    bos = encoding.encode_single_token("<|bos|>")
    return [[bos, *tokens] for tokens in encoding.encode_ordinary_batch(batch.column(0).to_pylist())]


def verify(command, documents, batches):
    encoded_bytes = 2 * BATCH * CONTEXT * 4
    with subprocess.Popen([*command, str(batches)], stdout=subprocess.PIPE) as ocaml:
        python = packed_batches(documents)
        for index in range(batches):
            expected = array("i", next(python))
            if sys.byteorder == "little":
                expected.byteswap()
            if ocaml.stdout.read(encoded_bytes) != expected.tobytes():
                raise ValueError(f"Python and OCaml differ in batch {index + 1}")
        if ocaml.stdout.read(1) or ocaml.wait():
            raise ValueError("Unexpected end of OCaml batch output")


def time_python(documents, batches):
    warmup = packed_batches(documents)
    for _ in range(20):
        next(warmup)
    iterator = packed_batches(documents)
    started = perf_counter()
    for _ in range(batches):
        next(iterator)
    return perf_counter() - started


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=PILOT / "base_data_climbmix")
    parser.add_argument("--tokenizer", type=Path, default=PILOT / "tokenizer")
    parser.add_argument("--batches", type=int, default=300)
    parser.add_argument("--trials", type=int, default=5)
    parser.add_argument("--output", type=Path, help="write timings and metadata as JSON")
    args = parser.parse_args()
    if args.batches < 1 or args.trials < 1:
        parser.error("--batches and --trials must be positive")
    compiler = os.environ.get("OCAMLOPT") or which("ocamlopt")
    if not compiler:
        compiler = str(Path.home() / ".cache/csen171-ocaml-nanochat/ocaml-torch/opam/nanochat/bin/ocamlopt")
        if not Path(compiler).is_file():
            parser.error("Install ocamlopt or set OCAMLOPT to its path")

    documents = read_documents(args.data, args.tokenizer)
    with TemporaryDirectory() as work_dir:
        work = Path(work_dir)
        copyfile(PORT / "packing.ml", work / "packing.ml")
        copyfile(PORT / "bench" / "bench_packing.ml", work / "bench_packing.ml")
        subprocess.run(
            [compiler, "-I", "+unix", "-w", "+51", "-warn-error", "+51",
             "unix.cmxa", "packing.ml", "bench_packing.ml", "-o", "bench_packing"],
            cwd=work, check=True,
        )
        fixture = work / "documents.txt"
        with fixture.open("w") as tokens:
            for doc in documents:
                print(*doc, file=tokens)

        binary = str(work / "bench_packing")
        verify([binary, "check", str(fixture)], documents, args.batches)
        print(f"Verified every input and target token across {args.batches:,} batches.", flush=True)
        timings = {"python": [], "ocaml": []}
        for trial in range(args.trials):
            for language in (("python", "ocaml") if trial % 2 == 0 else ("ocaml", "python")):
                if language == "ocaml":
                    result = subprocess.check_output([binary, "time", str(fixture), str(args.batches)])
                    timings[language].append(float(result))
                else:
                    timings[language].append(time_python(documents, args.batches))

    medians = {language: median(times) for language, times in timings.items()}
    speedup = medians["python"] / medians["ocaml"]
    for language, seconds in medians.items():
        print(f"{language:>6} median  {seconds:7.3f} s  {args.batches / seconds:8,.0f} batches/s")
    print(f"Python time / OCaml time: {speedup:.2f}×")
    if args.output:
        args.output.write_text(json.dumps({
            "batches_per_trial": args.batches,
            "sequences_per_batch": BATCH,
            "context_tokens": CONTEXT,
            "source_documents": len(documents),
            "trials": args.trials,
            "matched_all_tokens": True,
            "python_version": sys.version.split()[0],
            "ocaml_version": subprocess.check_output([compiler, "-version"], text=True).strip(),
            "seconds": timings,
            "median_seconds": medians,
            "python_time_over_ocaml_time": speedup,
        }, indent=2) + "\n")


if __name__ == "__main__":
    main()
