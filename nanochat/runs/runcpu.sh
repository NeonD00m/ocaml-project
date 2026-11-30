#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "$0")/.."
uv sync --frozen --extra cpu

# Download one ClimbMix training shard and the validation shard.
uv run --no-sync python -m nanochat.dataset -n 1
uv run --no-sync python -m scripts.tok_train --max-chars=1000000 --vocab-size=2048

uv run --no-sync python -m scripts.base_train \
    --device-type=cpu \
    --depth=2 \
    --head-dim=64 \
    --window-pattern=L \
    --max-seq-len=64 \
    --device-batch-size=2 \
    --total-batch-size=128 \
    --eval-every=50 \
    --eval-tokens=2048 \
    --sample-every=50 \
    --num-iterations=100 \
    --warmup-steps=10 \
    --model-tag=cpu-demo
