"""Export matched completions and optionally bundle the FineWeb-Edu checkpoints."""

import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess
import sys
from zipfile import ZIP_DEFLATED, ZipFile

from generate import ROOT, MAX_TOKENS, TEMPERATURE, TOP_K, load_python, python_completion


PROMPTS = (
    ("Solar eclipse", "A solar eclipse occurs when", 42),
    ("Fractions", "To add two fractions with different denominators,", 43),
    ("Planting seeds", "The first step in growing tomatoes from seed is", 44),
    ("Water cycle", "Water evaporates from the ocean and then", 45),
    ("Baking bread", "When a loaf of bread rises, the yeast", 46),
    ("Short story", "One morning, a fox found a key under a tree.", 47),
    ("The Moon", "We see different phases of the Moon because", 48),
)
TAG = "fineweb-edu-4l"
STEP = "050000"


def native_completion(checkpoint, tokenizer, prompt, seed):
    result = subprocess.run(
        ["bash", str(ROOT / "ocaml-nanochat/run-torch.sh"), "generate",
         "--device", "cpu", "--precision", "float32", "--checkpoint", str(checkpoint),
         "--tokenizer", str(tokenizer), "--prompt", prompt, "--seed", str(seed),
         "--max-tokens", str(MAX_TOKENS), "--temperature", str(TEMPERATURE), "--top-k", str(TOP_K)],
        cwd=ROOT, env=dict(os.environ, OCAML_NANOCHAT_PYTHON=sys.executable, OMP_NUM_THREADS="2",
                           MKL_NUM_THREADS="2"), stdout=subprocess.PIPE, check=True, encoding="utf-8",
    )
    _, _, output = result.stdout.partition("\n")
    output = output.removesuffix("\n")
    if not output.startswith(prompt):
        raise ValueError("The OCaml runner did not return the prompt")
    return output[len(prompt):]


def write_bundle(destination, checkpoint_dirs, meta, tokenizer):
    destination.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(destination, "x", compression=ZIP_DEFLATED, compresslevel=3) as archive:
        archive.write(ROOT / "demo/MODELS.md", "README.md")
        for filename in ("tokenizer.pkl", "token_bytes.pt"):
            archive.write(tokenizer / filename, f"tokenizer/{filename}")
        for name, extension, folder in (("python", "pt", f"base_checkpoints/{TAG}"),
                                        ("ocaml", "ot", "ocaml")):
            filename = f"model_{STEP}.{extension}"
            archive.write(checkpoint_dirs[name] / filename, f"{folder}/{filename}")
            cleaned = {key: meta[name][key] for key in ("step", "val_bpb", "model_config")}
            archive.writestr(f"{folder}/meta_{STEP}.json", json.dumps(cleaned, indent=2) + "\n")
    with ZipFile(destination) as archive:
        if archive.testzip() is not None:
            raise ValueError("The model bundle failed its integrity check")
    with destination.open("rb") as file:
        from hashlib import file_digest
        digest = file_digest(file, "sha256").hexdigest()
    destination.with_suffix(".zip.sha256").write_text(f"{digest}  {destination.name}\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run", required=True, type=Path)
    parser.add_argument("--samples", type=Path, default=ROOT / "docs/assets/samples.js")
    parser.add_argument("--bundle", type=Path, help="also create a ZIP of both checkpoints")
    args = parser.parse_args()
    run = args.run.resolve()
    tokenizer = run / "python/tokenizer"
    if (tokenizer / "tokenizer.pkl").read_bytes() != (run / "ocaml/tokenizer/tokenizer.pkl").read_bytes():
        raise ValueError("The two checkpoints must use the same tokenizer")
    dirs = {"python": run / f"python/base_checkpoints/{TAG}", "ocaml": run / "ocaml/model"}
    meta = {name: json.loads((folder / f"meta_{STEP}.json").read_text()) for name, folder in dirs.items()}
    if any(item["step"] != int(STEP) for item in meta.values()) or meta["python"]["model_config"] != meta["ocaml"]["model_config"]:
        raise ValueError("The two checkpoints must have the same step and model configuration")

    model, encoding = load_python(run / "python")
    rows = []
    for label, prompt, seed in PROMPTS:
        outputs = {
            "python": python_completion(model, encoding, prompt, seed),
            "ocaml": native_completion(dirs["ocaml"] / f"model_{STEP}.ot", tokenizer, prompt, seed),
        }
        if any(not text.strip() for text in outputs.values()):
            raise ValueError(f"Empty continuation for {label}")
        rows.append({"label": label, "prompt": prompt, "seed": seed, "outputs": outputs})
        print(f"Generated Python and OCaml output for {label}", flush=True)

    result = {
        "dataset": "FineWeb-Edu",
        "step": int(STEP),
        "settings": {"device": "CPU", "precision": "float32", "max_tokens": MAX_TOKENS,
                     "temperature": TEMPERATURE, "top_k": TOP_K},
        "weights_sha256": {name: sha256((dirs[name] / f"model_{STEP}.{ext}").read_bytes()).hexdigest()
                           for name, ext in (("python", "pt"), ("ocaml", "ot"))},
        "examples": rows,
    }
    if args.bundle is not None:
        write_bundle(args.bundle, dirs, meta, tokenizer)
    args.samples.parent.mkdir(parents=True, exist_ok=True)
    args.samples.write_text("window.modelExamples = " + json.dumps(result, indent=2) + ";\n", encoding="utf-8")
    print(f"Saved {len(rows)} matched examples to {args.samples}.", flush=True)


if __name__ == "__main__":
    main()
