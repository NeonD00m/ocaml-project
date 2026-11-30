# Nanochat in OCaml

This port implements nanochat training, validation, generation, and batch packing in OCaml. The [Torch adapter](tensor_torch.ml) calls LibTorch for tensors and automatic differentiation. The [Python bridge](python_stubs.c) gives the port access to PyArrow, rustbpe, and tiktoken. See the [upstream MIT license](../nanochat/LICENSE).

| Python reference | OCaml code |
| --- | --- |
| `nanochat/gpt.py` | [model.ml](model.ml) |
| `nanochat/optim.py` | [optimizer.ml](optimizer.ml) |
| `nanochat/dataset.py` and `nanochat/dataloader.py` | [dataset.ml](dataset.ml), [packing.ml](packing.ml), and [batches.ml](batches.ml) |
| `nanochat/tokenizer.py` and `scripts/tok_train.py` | [tokenizer.ml](tokenizer.ml) |
| `scripts/base_train.py` and `nanochat/loss_eval.py` | [main.ml](main.ml) |

## Build the OCaml Torch bindings

Use Linux or WSL, a C compiler, GNU tools, opam, Python 3.12 with development headers and a shared library, and C++11 ABI LibTorch 2.7.1 with CUDA 12.8. The launcher uses the `nanochat` opam switch by default. Follow the [benchmark environment setup](bench/README.md) to install the Python packages.

From the repository root, build the [OCaml Torch revision used here](https://github.com/janestreet/torch/tree/c3d29df19dd00f683dc830751aea271d2fdbba4b). Apply the [packaging patch](ocaml-torch-build.patch) to build the standard tensor bindings.

```bash
patch_file="$PWD/ocaml-nanochat/ocaml-torch-build.patch"
export OPAMROOT="${OPAMROOT:-$HOME/.opam}"
export LIBTORCH=/path/to/libtorch
export CPLUS_INCLUDE_PATH=/path/to/cuda-12.8/include

git clone https://github.com/janestreet/torch.git ./ocaml-torch-source
git -C ./ocaml-torch-source checkout c3d29df19dd00f683dc830751aea271d2fdbba4b
git -C ./ocaml-torch-source apply "$patch_file"
opam switch create nanochat ocaml-base-compiler.5.3.0
opam pin add --switch=nanochat --kind=path torch ./ocaml-torch-source
```

For CUDA headers installed via NVIDIA wheels, include the `cuda_runtime/include`, `cuda_nvrtc/include`, and `cuda_nvcc/include` directories in `CPLUS_INCLUDE_PATH`. Set `OCAML_NANOCHAT_TORCH_SWITCH` to select a different opam switch.

## Train and generate text

Use a directory with at least two Parquet files containing a string column called `text`. The file that sorts last serves as validation. Use fresh output directories.

```bash
export OCAML_NANOCHAT_PYTHON="$PWD/nanochat/.venv-bench/bin/python"
data="$PWD/data/fineweb-edu/text"
out="$PWD/ocaml-nanochat/runs/local-training"

bash ocaml-nanochat/run-torch.sh tokenizer --data "$data" \
  --output "$out/tokenizer" --vocab-size 4096 --max-chars 20000000

bash ocaml-nanochat/run-torch.sh train --device cuda \
  --data "$data" --tokenizer "$out/tokenizer" --output "$out/model" \
  --steps 600 --eval-every 600

bash ocaml-nanochat/run-torch.sh generate --device cuda --tokenizer "$out/tokenizer" \
  --checkpoint "$out/model/model_000600.ot" --prompt "The first thing to know about"
```

Use `--device cpu` for a CPU run. Add `--profile` to training to write synchronized phase timings to `profile.csv`. Ordinary training overlaps batch preparation with GPU work.

Native checkpoints contain model weights and metadata. [convert-checkpoint.sh](convert-checkpoint.sh) converts a compatible Python `.pt` checkpoint into the native `.ot` format for evaluation or generation.
