#!/usr/bin/env bash
set -euo pipefail

runtime="${OCAML_NANOCHAT_RUNTIME:-$HOME/.cache/csen171-ocaml-nanochat}"
python="${OCAML_NANOCHAT_PYTHON:-$runtime/venv/bin/python}"
exec "$python" - "$@" <<'PY'
import argparse
import shutil
from pathlib import Path

import torch


class Weights(torch.nn.Module):
    def forward(self, x):
        return x


def metadata(path):
    stem = path.stem
    name = "meta_" + stem[6:] if stem.startswith("model_") else stem
    return path.with_name(name + ".json")


parser = argparse.ArgumentParser(description="Convert Python Torch weights to a LibTorch archive")
parser.add_argument("checkpoint", type=Path)
parser.add_argument("output", type=Path)
args = parser.parse_args()
if args.checkpoint.suffix != ".pt" or args.output.suffix != ".ot":
    parser.error("expected a .pt input and .ot output")
source_meta = metadata(args.checkpoint)
output_meta = metadata(args.output)
if not source_meta.is_file():
    parser.error(f"missing metadata: {source_meta}")
if args.output.exists() or output_meta.exists():
    parser.error("choose an output path with no existing archive or metadata")

weights = torch.load(args.checkpoint, map_location="cpu", weights_only=True)
module = Weights()
for name, tensor in weights.items():
    module.register_parameter(name.replace(".", "|"), torch.nn.Parameter(tensor, requires_grad=False))
archive = torch.jit.trace(module, torch.zeros(()))
args.output.parent.mkdir(parents=True, exist_ok=True)
archive.save(str(args.output))
shutil.copyfile(source_meta, output_meta)
print(args.output)
PY
