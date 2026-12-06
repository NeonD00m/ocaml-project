#!/usr/bin/env bash
# One-time setup on macOS. Installs OCaml and a Python 3.12 environment.
# This covers the packing benchmark and the Python model. The OCaml Torch trainer needs Linux.
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo"
step() { printf '\n== %s ==\n' "$*"; }

if ! xcode-select -p >/dev/null 2>&1; then
  echo "Install the Xcode command line tools first: xcode-select --install" >&2; exit 1
fi
if ! command -v brew >/dev/null; then
  echo "Install Homebrew first: https://brew.sh" >&2; exit 1
fi

step "1/2 OCaml and uv from Homebrew"
brew install ocaml uv

step "2/2 Python 3.12 environment in nanochat/.venv-bench"
py="$repo/nanochat/.venv-bench/bin/python"
[[ -x "$py" ]] || uv venv --managed-python --python 3.12 nanochat/.venv-bench
uv pip install --python "$py" numpy==1.26.4 pyarrow==21.0.0 rustbpe==0.1.0 tiktoken==0.11.0 filelock requests
if [[ "$(uname -m)" == arm64 ]]; then
  uv pip install --python "$py" 'torch==2.7.1'
else
  echo "Intel Mac: Torch 2.7.1 has no Intel macOS build, so the Python model demo is skipped."
fi

step "Done"
ocamlopt -version | sed 's/^/ocamlopt /'
echo "Before running commands in a new terminal: source setup/env.sh"
