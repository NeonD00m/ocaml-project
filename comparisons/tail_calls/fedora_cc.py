"""Relocate Fedora GCC spec paths when using an unpacked OCaml RPM.

Normal OCaml installations do not need this optional build adapter.
It preserves the compiler's flags and changes only the specs directory.
"""

import os
from pathlib import Path
import sys

spec_dir = Path(os.environ["BENCH_FEDORA_SPECS"])
prefix = "-specs=/usr/lib/rpm/redhat/"
arguments = []
for argument in sys.argv[1:]:
    if argument.startswith(prefix):
        spec = spec_dir / argument[len(prefix):]
        if not spec.is_file():
            raise SystemExit(f"Missing Fedora GCC spec file: {spec}")
        argument = f"-specs={spec}"
    arguments.append(argument)
os.execvp("gcc", ["gcc", *arguments])
