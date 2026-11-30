"""Run matched Python and native OCaml training from local text shards."""

import argparse
from collections import defaultdict
import csv
import functools
import json
import os
from pathlib import Path
import pickle
import re
import runpy
import shutil
import subprocess
import sys
from time import perf_counter


PORT = Path(__file__).resolve().parents[1]
ROOT = PORT.parent
DATA = ROOT / "nanochat/dev-ignore/tinystories-pilot/base_data_climbmix"
STEPS = 3600
LIMIT = 20_000_000
DOC_CAP = 10_000
VOCAB = 4096
STAGE = re.compile(r"^BENCH_STAGE (\w+) ([\d.]+)$", re.MULTILINE)


def measure_stage(name, fn):
    @functools.wraps(fn)
    def timed(*args, **kwargs):
        started = perf_counter()
        value = fn(*args, **kwargs)
        print(f"BENCH_STAGE {name} {perf_counter() - started:.9f}", flush=True)
        return value
    return timed


def python_command(kind):
    import torch
    from nanochat import dataset

    assert torch.__version__ == "2.7.1+cu128"
    dataset.DATA_DIR = os.environ.get("BENCH_DATA", str(DATA))
    if kind == "tokenizer":
        source = ROOT / "nanochat/scripts/tok_train.py"
        code = source.read_text()
        code = replace(code, "    nchars = 0\n", "    nchars = 0\n    prep = 0.0\n    started = time.perf_counter()\n")
        code = replace(code, "            yield doc_text\n", """            prep += time.perf_counter() - started
            yield doc_text
            started = time.perf_counter()
""")
        code = replace(code, "            if nchars > args.max_chars:\n                return\n", """            if nchars > args.max_chars:
                print(f"BENCH_STAGE corpus_preparation {prep:.9f}")
                return
    print(f"BENCH_STAGE corpus_preparation {prep:.9f}")
""")
        code = replace(code, 'print(f"Training time: {train_time:.2f}s")', """print(f"Training time: {train_time:.2f}s")
print(f"BENCH_STAGE corpus_and_bpe {train_time:.9f}")""")
        exec(compile(code, str(source), "exec"), {"__name__": "__main__", "__file__": str(source)})
    elif kind == "train":
        from nanochat import checkpoint_manager, flash_attention, loss_eval

        flash_attention.USE_FA3 = False
        loss_eval.evaluate_bpb = measure_stage("validation", loss_eval.evaluate_bpb)
        checkpoint_manager.save_checkpoint = measure_stage("checkpoint", checkpoint_manager.save_checkpoint)
        runpy.run_module("scripts.base_train", run_name="__main__")


def replace(source, original, replacement):
    if source.count(original) != 1:
        raise ValueError(f"Expected exactly one match for {original!r}")
    return source.replace(original, replacement)


def native_port(output):
    mirror = output / "instrumented-ocaml"
    mirror.mkdir()
    for path in PORT.iterdir():
        if path.suffix in {".ml", ".c"} or path.name == "run-torch.sh":
            shutil.copy2(path, mirror / path.name)
    main = (mirror / "main.ml").read_text()
    helper = """let measure_stage name action =
  let started = Unix.gettimeofday () in
  let result = action () in
  Printf.printf "BENCH_STAGE %s %.9f\\n%!" name (Unix.gettimeofday () -. started);
  result

"""
    main = helper + main
    main = replace(main, "let evaluate () = evaluation model tokenizer ~data ~batch ~batches:validation_batches in",
                   """let evaluate () =
    measure_stage "validation" (fun () -> evaluation model tokenizer ~data ~batch ~batches:validation_batches)
  in""")
    main = replace(main, "      save model output steps !validation)",
                   '      measure_stage "checkpoint" (fun () -> save model output steps !validation))')
    (mirror / "main.ml").write_text(main)
    tokenizer = (mirror / "tokenizer.ml").read_text()
    tokenizer = replace(tokenizer, "  let documents, characters = corpus data max_chars doc_cap in",
                        """  let started = Unix.gettimeofday () in
  let documents, characters = corpus data max_chars doc_cap in
  Printf.printf "BENCH_STAGE corpus_preparation %.9f\\n%!" (Unix.gettimeofday () -. started);""")
    tokenizer = replace(tokenizer, "            [documents; P.int (vocab - List.length special_names)]);",
                        """            [documents; P.int (vocab - List.length special_names)]);
  Printf.printf "BENCH_STAGE bpe_training %.9f\\n%!" (Unix.gettimeofday () -. started);""")
    (mirror / "tokenizer.ml").write_text(tokenizer)
    return ["bash", str(mirror / "run-torch.sh")]


def run(stage, lang, argv, directory, env):
    log = directory / f"{stage}.log"
    rss = directory / f"{stage}-rss.txt"
    started = perf_counter()
    print(f"{lang} {stage} started", flush=True)
    with log.open("w") as output:
        result = subprocess.run(["/usr/bin/time", "-f", "%M", "-o", str(rss), *argv],
                                cwd=ROOT, env=env, stdout=output, stderr=subprocess.STDOUT)
    elapsed = perf_counter() - started
    content = log.read_text()
    if result.returncode:
        raise RuntimeError(f"{lang} {stage} exited {result.returncode}\n" + "\n".join(content.splitlines()[-25:]))
    result = {"wall_seconds": elapsed, "peak_rss_mib": int(rss.read_text()) / 1024}
    internal = defaultdict(list)
    for name, seconds in STAGE.findall(content):
        internal[name].append(float(seconds))
    result["stage_seconds"] = {name: sum(times) for name, times in internal.items()}
    result["stage_counts"] = {name: len(times) for name, times in internal.items()}
    print(f"{lang} {stage} finished in {elapsed:.2f} s", flush=True)
    return result


def check_tokenizers(output):
    with (output / "python/tokenizer/tokenizer.pkl").open("rb") as file:
        python = pickle.load(file)
    with (output / "ocaml/tokenizer/tokenizer.pkl").open("rb") as file:
        native = pickle.load(file)
    return {
        "vocabulary_size": [python.n_vocab, native.n_vocab],
        "matching_merge_ranks": python._mergeable_ranks == native._mergeable_ranks,
        "matching_special_ids": python._special_tokens == native._special_tokens,
        "matching_split_pattern": python._pat_str == native._pat_str,
    }


def model_metrics(language, directory, steps, model_tag):
    if language == "python":
        path = directory / f"base_checkpoints/{model_tag}/meta_{steps:06d}.json"
        meta = json.loads(path.read_text())
        log = (directory / "model.log").read_text()
        step_times = [float(ms) / 1000 for ms in re.findall(r"dt: ([\d.]+)ms", log)]
        assert len(step_times) == steps, len(step_times)
        return {"model_step_seconds": sum(step_times), "post_warmup_seconds": meta["loop_state"]["total_training_time"],
                "final_validation_bpb": meta["val_bpb"], "model_config": meta["model_config"]}
    with (directory / "model/metrics.csv").open() as file:
        rows = list(csv.DictReader(file))
    assert len(rows) == steps + 1, len(rows)
    total = float(rows[-1]["training_seconds"])
    meta = json.loads((directory / f"model/meta_{steps:06d}.json").read_text())
    return {"model_step_seconds": total, "post_warmup_seconds": total - float(rows[min(11, steps)]["training_seconds"]),
            "final_validation_bpb": meta["val_bpb"], "model_config": meta["model_config"]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--data", type=Path, default=DATA)
    parser.add_argument("--steps", type=int, default=STEPS)
    parser.add_argument("--eval-every", type=int, default=300)
    parser.add_argument("--model-tag", default="tinystories-4l")
    parser.add_argument("--first", choices=("python", "ocaml"), default="python")
    args = parser.parse_args()
    data = args.data.resolve()
    steps = args.steps
    if steps < 1 or args.eval_every < 1:
        parser.error("--steps and --eval-every must be positive")
    if not data.is_dir() or len(list(data.glob("*.parquet"))) < 2:
        parser.error("--data must contain training and validation Parquet files")
    order = ("python", "ocaml") if args.first == "python" else ("ocaml", "python")
    output = args.output.resolve()
    output.mkdir(parents=True)
    native = native_port(output)
    python = [sys.executable, str(Path(__file__).resolve()), "python"]
    common_env = dict(os.environ, OMP_NUM_THREADS="2", MKL_NUM_THREADS="2",
                      RAYON_NUM_THREADS="4", PYTHONHASHSEED="0", PYTHONUNBUFFERED="1",
                      HF_HUB_OFFLINE="1", NANOCHAT_DTYPE="bfloat16", PYTHONDONTWRITEBYTECODE="1",
                      PYTHONPATH=str(ROOT / "nanochat"), OCAML_NANOCHAT_PYTHON=sys.executable,
                      BENCH_DATA=str(data))
    common_env["LD_LIBRARY_PATH"] = "/usr/lib/wsl/lib:" + os.environ.get("LD_LIBRARY_PATH", "")
    for lang in ("python", "ocaml"):
        (output / lang).mkdir()

    # Build the instrumented copy before timing either pipeline.
    subprocess.run([*native, "train", "--help"], cwd=ROOT, env=common_env,
                   stdout=subprocess.DEVNULL, check=True)
    tokenizer_args = ["--vocab-size", str(VOCAB), "--max-chars", str(LIMIT), "--doc-cap", str(DOC_CAP)]
    results = {"config": {"steps": steps, "tokens_per_step": 4096, "vocabulary": VOCAB,
                          "max_characters": LIMIT, "document_cap": DOC_CAP, "data": str(data),
                          "validation_frequency": args.eval_every, "order": order}, "runs": {}}
    commands = {
        "python": (
            [*python, "tokenizer", *tokenizer_args],
            [*python, "train", "--device-type=cuda", "--depth=4", "--aspect-ratio=64", "--head-dim=64",
             "--window-pattern=L", "--max-seq-len=256", "--device-batch-size=16", "--total-batch-size=4096",
             f"--eval-every={args.eval_every}", "--eval-tokens=65536", "--sample-every=-1",
             f"--num-iterations={steps}", "--warmup-steps=80", f"--model-tag={args.model_tag}"],
        ),
        "ocaml": (
            [*native, "tokenizer", "--data", str(data), "--output", str(output / "ocaml/tokenizer"), *tokenizer_args],
            [*native, "train", "--device", "cuda", "--precision", "bfloat16", "--data", str(data),
             "--tokenizer", str(output / "ocaml/tokenizer"), "--output", str(output / "ocaml/model"),
             "--steps", str(steps), "--eval-every", str(args.eval_every), "--warmup", "80", "--validation-batches", "16"],
        ),
    }
    for lang in order:
        tokenizer, model = commands[lang]
        directory = output / lang
        env = dict(common_env, NANOCHAT_BASE_DIR=str(directory))
        started = perf_counter()
        stages = {"tokenizer": run("tokenizer", lang, tokenizer, directory, env),
                  "model": run("model", lang, model, directory, env)}
        stages["combined_wall_seconds"] = perf_counter() - started
        stages.update(model_metrics(lang, directory, steps, args.model_tag))
        results["runs"][lang] = stages
        (output / "results.json").write_text(json.dumps(results, indent=2) + "\n")
    results["tokenizer_equivalence"] = check_tokenizers(output)
    (output / "results.json").write_text(json.dumps(results, indent=2) + "\n")
    print(json.dumps(results, indent=2))


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "python":
        kind = sys.argv[2]
        del sys.argv[1:3]
        python_command(kind)
    else:
        main()
