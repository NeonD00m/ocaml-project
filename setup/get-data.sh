#!/usr/bin/env bash
# Download the datasets into data/ (ignored by git).
#   bash setup/get-data.sh             both datasets
#   bash setup/get-data.sh fineweb     FineWeb-Edu only (about 6.5 GB download)
#   bash setup/get-data.sh tinystories TinyStories only (about 260 MB download)
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo"
python="$repo/nanochat/.venv-bench/bin/python"
fetch() {
  if [[ ! -s "$2" ]]; then
    mkdir -p "$(dirname "$2")"
    curl --fail --location --retry 3 "$1" --output "$2.part"
    mv "$2.part" "$2"
  fi
}

if [[ $# -eq 0 || "$1" == fineweb ]]; then
  echo "== FineWeb-Edu: training shard 000, held-out shards 012 and 013 =="
  base=https://huggingface.co/datasets/HuggingFaceFW/fineweb-edu/resolve/87f0914/sample/10BT
  for shard in 000 012 013; do
    fetch "$base/${shard}_00000.parquet" "data/fineweb-edu/source/${shard}_00000.parquet"
  done
  if [[ ! -d data/fineweb-edu/text ]]; then
    "$python" ocaml-nanochat/bench/prepare_fineweb.py \
      --source data/fineweb-edu/source --output data/fineweb-edu/text
  fi
fi

if [[ $# -eq 0 || "$1" == tinystories ]]; then
  echo "== TinyStories: train split, then validation (the file that sorts last is held out) =="
  base='https://huggingface.co/datasets/roneneldan/TinyStories/resolve/refs%2Fconvert%2Fparquet/default'
  fetch "$base/train/0000.parquet" data/tinystories/text/00_train.parquet
  fetch "$base/validation/0000.parquet" data/tinystories/text/01_validation.parquet
fi
echo "Data is ready under data/."
