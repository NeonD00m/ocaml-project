"""Profile input stages, forward/backward, and updates on the fresh tokenizers."""

from collections import defaultdict
import csv
import json
import os
from pathlib import Path
import shutil
from statistics import mean
import sys
from time import perf_counter

from measure import DATA, ROOT, replace, run, native_port


def python_profile():
    import torch
    from nanochat import dataloader, dataset, flash_attention

    assert torch.__version__ == "2.7.1+cu128"
    dataset.DATA_DIR = os.environ.get("BENCH_DATA", str(DATA))
    flash_attention.USE_FA3 = False
    parts = defaultdict(float)
    loader_path = Path(dataloader.__file__)
    loader = loader_path.read_text()
    loader = replace(loader, "        doc_batch, (pq_idx, rg_idx, epoch) = next(batches)\n",
                     """        started = perf_counter()
        doc_batch, (pq_idx, rg_idx, epoch) = next(batches)
        parts["read_text"] += perf_counter() - started
        started = perf_counter()
""")
    loader = replace(loader, "        for tokens in token_lists:",
                     '        parts["encode"] += perf_counter() - started\n        for tokens in token_lists:')
    loader = replace(loader, "    while True:\n        for row_idx in range(B):",
                     """    while True:
        started_packing = perf_counter()
        earlier_io = parts["read_text"] + parts["encode"]
        for row_idx in range(B):""")
    loader = replace(loader, "        # Copy to pinned CPU buffer",
                     """        parts["pack"] += perf_counter() - started_packing - (
            parts["read_text"] + parts["encode"] - earlier_io
        )
        # Copy to pinned CPU buffer""")
    dataloader.perf_counter = perf_counter
    dataloader.parts = parts
    exec(compile(loader, str(loader_path), "exec"), vars(dataloader))

    source = ROOT / "nanochat/scripts/base_train.py"
    code = source.read_text()
    code = replace(code, "    t0 = time.time()\n", """    t0 = time.time()
    parts.clear()
    profile_start = perf_counter()
""")
    markers = [
        ("        loss = loss / grad_accum_steps # each .backward() is a grad sum => normalize loss here\n",
         "        ", "forward"),
        ("            loss.backward()\n", "        ", "backward"),
        ("        x, y, dataloader_state_dict = next(train_loader) # prefetch the next batch while the GPU is busy with forward/backward\n",
         "        ", "batch"),
        ("        optimizer.step()\n", "    ", "optimizer"),
        ("    train_loss_f = train_loss.item() # .item() is a CPU-GPU sync point\n",
         "    ", "gradient_cleanup_and_loss"),
    ]
    for needle, indent, phase in markers:
        code = replace(code, needle, needle + f'{indent}profile_start = mark(step + 1, "{phase}", profile_start)\n')
    with open(os.environ["PROFILE_CSV"], "w", newline="") as file:
        writer = csv.writer(file)
        writer.writerow(("step", "phase", "seconds"))

        def mark(step, phase, started):
            torch.cuda.synchronize()
            writer.writerow((step, phase, perf_counter() - started))
            if phase == "batch":
                for name in ("read_text", "encode", "pack"):
                    writer.writerow((step, name, parts[name]))
            return perf_counter()

        exec(compile(code, str(source), "exec"), {
            "__name__": "__main__", "__file__": str(source), "mark": mark,
            "parts": parts, "perf_counter": perf_counter,
        })


def native_profile(output):
    native = native_port(output)
    port = Path(native[1]).parent
    batches = (port / "batches.ml").read_text()
    counters = """let read_time = ref 0. and encode_time = ref 0. and pack_time = ref 0.

let timed counter fn =
  let started = Unix.gettimeofday () in
  let result = fn () in
  counter := !counter +. (Unix.gettimeofday () -. started);
  result

"""
    batches = counters + batches
    batches = replace(batches, "  let read_documents () = Tokenizer.encode_batch tokenizer (Dataset.next documents Packing.refill_size) in",
                      """  let read_documents () =
    let texts = timed read_time (fun () -> Dataset.next documents Packing.refill_size) in
    timed encode_time (fun () -> Tokenizer.encode_batch tokenizer texts)
  in""")
    batches = replace(batches, "let next loader = loader.upload (Packing.next loader.packer)",
                      """let next loader =
  read_time := 0.;
  encode_time := 0.;
  pack_time := 0.;
  let tokens = timed pack_time (fun () -> Packing.next loader.packer) in
  pack_time := !pack_time -. !read_time -. !encode_time;
  loader.upload tokens

let batch_profile () = ["read_text", !read_time; "encode", !encode_time; "pack", !pack_time]""")
    (port / "batches.ml").write_text(batches)
    main = (port / "main.ml").read_text()
    main = replace(main, '              Printf.fprintf out "%d,%s,%.9g\\n" (index + 1) phase (now -. !last);',
                   """              Printf.fprintf out "%d,%s,%.9g\\n" (index + 1) phase (now -. !last);
              if phase = "batch" && index + 1 < steps then
                List.iter (fun (name, seconds) ->
                    Printf.fprintf out "%d,%s,%.9g\\n" (index + 1) name seconds) (Batches.batch_profile ());""")
    (port / "main.ml").write_text(main)
    return native


def aggregate(csv_path):
    phases = defaultdict(list)
    with csv_path.open() as file:
        for row in csv.DictReader(file):
            if 11 < int(row["step"]) < 300:
                phases[row["phase"]].append(float(row["seconds"]) * 1000)
    assert all(len(values) == 288 for values in phases.values())
    ms = {phase: mean(values) for phase, values in phases.items()}
    ms["staging_transfer_and_overhead"] = ms["batch"] - sum(ms[phase] for phase in ("read_text", "encode", "pack"))
    return ms


def main():
    full = Path(sys.argv[1]).resolve()
    data = json.loads((full / "results.json").read_text())["config"]["data"]
    output = full / "step-profile"
    output.mkdir()
    native = native_profile(output)
    env = dict(os.environ, PYTHONPATH=str(ROOT / "nanochat"), NANOCHAT_DTYPE="bfloat16", BENCH_DATA=data,
               OCAML_NANOCHAT_PYTHON=sys.executable, HF_HUB_OFFLINE="1", RAYON_NUM_THREADS="4",
               OMP_NUM_THREADS="2", MKL_NUM_THREADS="2", PYTHONHASHSEED="0", PYTHONUNBUFFERED="1",
               PYTHONDONTWRITEBYTECODE="1")
    env["LD_LIBRARY_PATH"] = "/usr/lib/wsl/lib:" + os.environ.get("LD_LIBRARY_PATH", "")
    py_dir = output / "python"
    py_dir.mkdir()
    shutil.copytree(full / "python/tokenizer", py_dir / "tokenizer")
    py_csv = py_dir / "steps.csv"
    run("profile", "python", [
        sys.executable, __file__, "python", "--device-type=cuda", "--depth=4", "--aspect-ratio=64",
        "--head-dim=64", "--window-pattern=L", "--max-seq-len=256", "--device-batch-size=16",
        "--total-batch-size=4096", "--eval-every=300", "--eval-tokens=65536", "--sample-every=-1",
        "--num-iterations=300", "--warmup-steps=80", "--model-tag=tinystories-4l",
    ], py_dir, dict(env, NANOCHAT_BASE_DIR=str(py_dir), PROFILE_CSV=str(py_csv)))
    ml_dir = output / "ocaml"
    ml_dir.mkdir()
    run("profile", "ocaml", [
        *native, "train", "--device", "cuda", "--precision", "bfloat16", "--data", data,
        "--tokenizer", str(full / "ocaml/tokenizer"), "--output", str(ml_dir / "model"),
        "--steps", "300", "--eval-every", "300", "--warmup", "80", "--profile",
    ], ml_dir, env)
    result = {"python": aggregate(py_csv), "ocaml": aggregate(ml_dir / "model/profile.csv")}
    (output / "mean-ms-per-step.json").write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    if sys.argv[1] == "python":
        del sys.argv[1]
        python_profile()
    else:
        main()
