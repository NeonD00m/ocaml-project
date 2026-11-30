# Reproduce the benchmarks

The [recorded results](results/README.md) use an RTX 5070 Laptop GPU with Torch 2.7.1, CUDA 12.8, and bfloat16. Both trainers use the same four-layer model, a 256-token context, 16 sequences per batch, and a 4,096-token vocabulary.

## Set up the benchmark environment

From the repository root in Linux or WSL, create the Python environment with `uv`:

```bash
uv venv --python 3.12 nanochat/.venv-bench
python="$PWD/nanochat/.venv-bench/bin/python"
uv pip install --python "$python" --index-url https://download.pytorch.org/whl/cu128 'torch==2.7.1'
uv pip install --python "$python" filelock kernels==0.11.7 numpy==1.26.4 \
  pyarrow==21.0.0 requests rustbpe==0.1.0 tiktoken==0.11.0 wandb==0.21.3
```

Follow the [OCaml Torch build instructions](../README.md) to set up LibTorch and the OCaml bindings. Keep `LIBTORCH` and `OPAMROOT` set for the benchmark command. The Python reference also has its own [CPU demo](../../nanochat/README.md) with a separate dependency lock.

## Prepare the same input for both trainers

Use at least two Parquet files with a string column called `text`. Put the held-out data in the file that sorts last. Both trainers use the other files to fit their tokenizers and train their models.

For FineWeb-Edu, download three shards from the [pinned 10B-token sample](https://huggingface.co/datasets/HuggingFaceFW/fineweb-edu/tree/87f0914/sample/10BT). The script uses shard `000` for training and shards `012` and `013` for held-out text.

```bash
base=https://huggingface.co/datasets/HuggingFaceFW/fineweb-edu/resolve/87f0914/sample/10BT
mkdir -p data/fineweb-edu/source
for shard in 000 012 013; do
  curl --fail --location "$base/${shard}_00000.parquet" \
    --output "data/fineweb-edu/source/${shard}_00000.parquet"
done
"$python" ocaml-nanochat/bench/prepare_fineweb.py \
  --source data/fineweb-edu/source --output data/fineweb-edu/text
```

The preparation script interleaves samples from both held-out shards. It removes exact matches to the validation texts from the training file. See the [recorded dataset manifest](results/fineweb-edu-data.json) for the counts and selection rule.

## Run the comparison

```bash
run=ocaml-nanochat/runs/fineweb-600
"$python" ocaml-nanochat/bench/measure.py \
  --data data/fineweb-edu/text --output "$run" \
  --steps 600 --eval-every 600 --model-tag fineweb-edu

"$python" ocaml-nanochat/bench/profile_stages.py "$run"

"$python" ocaml-nanochat/bench/packing.py \
  --data data/fineweb-edu/text --tokenizer "$run/python/tokenizer" \
  --batches 3000 --output "$run/packing.json"
```

Use a fresh output directory for each pair. Use `--first ocaml` to reverse the order. For the longer FineWeb-Edu run, use `--steps 50000 --eval-every 2000`. The packing experiment uses the compiled OCaml packer and checks all output tokens for equality. Set `OCAMLOPT` if the OCaml compiler is in a custom location.

Data, checkpoints, and new logs go in the local ignored directories. The recorded results use small summaries so the repository stays easy to clone.
