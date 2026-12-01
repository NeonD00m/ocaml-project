#!/usr/bin/env bash
set -euo pipefail

source_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
runtime="${OCAML_NANOCHAT_RUNTIME:-$HOME/.cache/csen171-ocaml-nanochat}"
torch_runtime="${OCAML_NANOCHAT_TORCH_RUNTIME:-$runtime/ocaml-torch}"
python="${OCAML_NANOCHAT_PYTHON:-$runtime/venv/bin/python}"
opam="$torch_runtime/bin/opam"
export OPAMROOT="${OPAMROOT:-$torch_runtime/opam}"
export LIBTORCH="${LIBTORCH:-$torch_runtime/libtorch}"
if [[ ! -x "$opam" ]]; then
    opam="$(command -v opam || true)"
fi
if [[ ! -x "$python" || -z "$opam" || ! -d "$LIBTORCH/lib" ]]; then
    echo "See README.md for the OCaml Torch, LibTorch, and dataset-library setup." >&2
    exit 1
fi

mapfile -t py < <("$python" -c '
import sys
import sysconfig
print(sys.base_prefix)
print(sysconfig.get_path("include"))
print(sysconfig.get_config_var("LIBDIR"))
print(sysconfig.get_config_var("LDLIBRARY"))
print(sysconfig.get_path("purelib"))
')
if (( ${#py[@]} != 5 )) || [[ ! -f "${py[1]}/Python.h" || ! -f "${py[2]}/${py[3]}" ]]; then
    echo "The Python environment needs development headers and a shared libpython." >&2
    exit 1
fi

export NANOCHAT_PYTHON_INCLUDE="${py[1]}"
export NANOCHAT_LIBPYTHON="${py[2]}/${py[3]}"
export LD_LIBRARY_PATH="$LIBTORCH/lib:${py[2]}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
if [[ -d /usr/lib/wsl/lib ]]; then
    export LD_LIBRARY_PATH="/usr/lib/wsl/lib:$LD_LIBRARY_PATH"
fi

build_key="$(printf '%s' "$source_dir" | sha256sum | cut -c1-16)"
build="$torch_runtime/build/$build_key"
mkdir -p -- "$build"
(
    flock 9
    for file in python_stubs.c native_cuda.c python.ml server.ml model.ml optimizer.ml dataset.ml tokenizer.ml packing.ml batches.ml main.ml; do
        if ! cmp -s -- "$source_dir/$file" "$build/$file"; then cp -- "$source_dir/$file" "$build/$file"; fi
    done
    if ! cmp -s -- "$source_dir/tensor_torch.ml" "$build/tensor.ml"; then
        cp -- "$source_dir/tensor_torch.ml" "$build/tensor.ml"
    fi
    cd -- "$build"
    printf '(lang dune 3.17)\n' > dune-project
    cat > dune <<'DUNE'
(executable
 (name main)
 (libraries torch torch.core unix)
 (flags (:standard -w +51 -warn-error +51))
 (foreign_stubs
  (language c)
  (names python_stubs native_cuda)
  (flags (:standard -I %{env:NANOCHAT_PYTHON_INCLUDE=})))
 (link_flags (:standard -cclib %{env:NANOCHAT_LIBPYTHON=} -cclib -ldl)))
DUNE
    "$opam" exec --switch "${OCAML_NANOCHAT_TORCH_SWITCH:-nanochat}" -- dune build --root . --profile release main.exe
) 9>"$build/build.lock"

export PYTHONHOME="${py[0]}" PYTHONPATH="${py[4]}" PYTHONDONTWRITEBYTECODE=1
exec "$build/_build/default/main.exe" "$@"
