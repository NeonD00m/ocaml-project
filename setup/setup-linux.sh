#!/usr/bin/env bash
# One-time setup on Ubuntu 22.04+ (native Linux or WSL on Windows).
# Installs the system packages, the Python environment, OCaml 5.3 and the OCaml Torch bindings.
# Safe to run again: finished steps are skipped.
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo"
step() { printf '\n== %s ==\n' "$*"; }

step "1/5 System packages (enter your password if sudo asks)"
sudo apt-get update
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
  build-essential git curl unzip pkg-config libffi-dev m4 bubblewrap opam \
  python3 ghc default-jdk-headless time

step "2/5 uv (Python installer)"
if ! command -v uv >/dev/null && [[ ! -x "$HOME/.local/bin/uv" ]]; then
  curl -LsSf https://astral.sh/uv/install.sh | sh
fi
export PATH="$HOME/.local/bin:$PATH"

step "3/5 Python 3.12 environment in nanochat/.venv-bench"
py="$repo/nanochat/.venv-bench/bin/python"
[[ -x "$py" ]] || uv venv --managed-python --python 3.12 nanochat/.venv-bench
# The CUDA build of Torch also runs on CPU. Its headers are needed to compile the OCaml bindings.
uv pip install --python "$py" --index-url https://download.pytorch.org/whl/cu128 'torch==2.7.1+cu128'
uv pip install --python "$py" 'nvidia-cuda-runtime-cu12==12.8.*' 'nvidia-cuda-nvrtc-cu12==12.8.*' 'nvidia-cuda-nvcc-cu12==12.8.*'
uv pip install --python "$py" filelock kernels==0.11.7 numpy==1.26.4 pyarrow==21.0.0 \
  requests rustbpe==0.1.0 tiktoken==0.11.0 wandb==0.21.3

step "4/5 OCaml 5.3 (opam switch 'nanochat')"
export OPAMROOT="${OPAMROOT:-$HOME/.opam}" OPAMYES=1 OPAMCONFIRMLEVEL=unsafe-yes
[[ -f "$OPAMROOT/config" ]] || opam init -y --disable-sandboxing --bare --no-setup
opam switch list -s | grep -qx nanochat || opam switch create nanochat ocaml-base-compiler.5.3.0

step "5/5 OCaml Torch bindings (slow, about 10-20 minutes)"
# shellcheck source=env.sh
source "$repo/setup/env.sh"
if [[ ! -d ocaml-torch-source ]]; then
  git clone https://github.com/janestreet/torch.git ocaml-torch-source
  git -C ocaml-torch-source checkout c3d29df19dd00f683dc830751aea271d2fdbba4b
  git -C ocaml-torch-source apply "$repo/ocaml-nanochat/ocaml-torch-build.patch"
fi
opam list --switch=nanochat --installed --short torch 2>/dev/null | grep -qx torch \
  || opam pin add -y --switch=nanochat --kind=path torch ./ocaml-torch-source

step "Done"
"$py" -c 'import torch; print("Python torch", torch.__version__)'
ocamlopt -version | sed 's/^/ocamlopt /'
echo "Before running commands in a new terminal: source setup/env.sh"
