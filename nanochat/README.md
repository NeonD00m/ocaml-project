# Nanochat base training

A trimmed copy of [Karpathy's nanochat at 92d63d4](https://github.com/karpathy/nanochat/tree/92d63d4e8bb4df75c3b71618f31ddde2378b2bcd)
for the CSEN 171 Python-to-OCaml comparison. See [LICENSE](LICENSE).

- [nanochat/tokenizer.py](nanochat/tokenizer.py) and [scripts/tok_train.py](scripts/tok_train.py) train and save the BPE tokenizer.
- [nanochat/dataset.py](nanochat/dataset.py) and [nanochat/dataloader.py](nanochat/dataloader.py) read text shards and build batches.
- [nanochat/gpt.py](nanochat/gpt.py) defines the transformer and autoregressive generation.
- [scripts/base_train.py](scripts/base_train.py) trains the base model, reports throughput and validation bits per byte, prints sample continuations, and saves checkpoints. The model and optimizer run in eager PyTorch.

## Run a small CPU experiment

From this directory with Bash and uv installed, run:

```bash
bash runs/runcpu.sh
```

This downloads one upstream ClimbMix training shard and one validation shard.
It trains a small tokenizer and runs a 100-step, two-layer CPU training example.
Artifacts go under the nanochat cache directory, normally `~/.cache/nanochat`.
Set `NANOCHAT_BASE_DIR` to choose another location.

To use your own corpus, put at least two Parquet files with a string column
named `text` under `$NANOCHAT_BASE_DIR/base_data_climbmix/`. The file that
sorts last by name is used for validation. Run the tokenizer and training
commands from [the CPU script](runs/runcpu.sh) with your chosen settings.
