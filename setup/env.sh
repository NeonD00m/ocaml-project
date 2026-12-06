# Load the project environment into the current terminal:  source setup/env.sh
_repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]:-$0}")/.." && pwd)"
export PATH="$HOME/.local/bin:$PATH"
export OCAML_NANOCHAT_PYTHON="$_repo/nanochat/.venv-bench/bin/python"
export python="$OCAML_NANOCHAT_PYTHON"
if [[ "$(uname)" == Linux ]]; then
  export OPAMROOT="${OPAMROOT:-$HOME/.opam}"
  _site="$("$python" -c 'import sysconfig; print(sysconfig.get_path("purelib"))')"
  export LIBTORCH="$_site/torch"
  export CPLUS_INCLUDE_PATH="$_site/nvidia/cuda_runtime/include:$_site/nvidia/cuda_nvrtc/include:$_site/nvidia/cuda_nvcc/include"
  if opam switch list -s 2>/dev/null | grep -qx nanochat; then
    eval "$(opam env --switch nanochat --set-switch)"
  fi
  unset _site
fi
OCAMLOPT="$(command -v ocamlopt || true)"
export OCAMLOPT
unset _repo
