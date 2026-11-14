#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

if command -v ocamlopt >/dev/null 2>&1; then
    exec python3 "$script_dir/run.py" "$@"
fi

tool_root="$HOME/.local/share/csen171-tail-tools"
compiler="$tool_root/usr/bin/ocamlopt.opt"
if [[ ! -x "$compiler" ]]; then
    printf '%s\n' 'Install OCaml, GHC, a JDK, Python 3, and GNU time before running this example.' >&2
    exit 1
fi

export OCAMLLIB="$tool_root/usr/lib64/ocaml"
export BENCH_FEDORA_SPECS="$tool_root/usr/lib/rpm/redhat"
cc_command="$(python3 -c 'import shlex, sys; print(shlex.join(["python3", sys.argv[1]]))' "$script_dir/fedora_cc.py")"
exec python3 "$script_dir/run.py" --ocamlopt "$compiler" --ocaml-cc "$cc_command" "$@"

