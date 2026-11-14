#!/usr/bin/env python3
"""Compile and compare the same Fibonacci recurrence on Linux or WSL."""

import argparse
import csv
import hashlib
import json
import os
from pathlib import Path
import platform
import random
import resource
import shutil
import signal
import statistics
import subprocess
import sys
import tempfile
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parent
BUILD = ROOT / ".build"
MODULUS = 1_000_003


def reference_pair(n):
    """Independent fast-doubling oracle: return F(n), F(n+1), modulo MODULUS."""
    if n == 0:
        return 0, 1
    a, b = reference_pair(n // 2)
    c = a * (2 * b - a) % MODULUS
    d = (a * a + b * b) % MODULUS
    return (d, (c + d) % MODULUS) if n % 2 else (c, d)


def checked(command, **kwargs):
    result = subprocess.run(command, text=True, capture_output=True, **kwargs)
    if result.returncode != 0:
        raise RuntimeError(f"Command failed: {command}\n{result.stdout}{result.stderr}")
    return (result.stdout + result.stderr).strip()


def build(ocamlopt, ocaml_cc):
    BUILD.mkdir(exist_ok=True)
    shutil.copy2(ROOT / "fib.ml", BUILD / "fib.ml")
    cc_options = ["-cc", ocaml_cc] if ocaml_cc else []
    commands = [
        [ocamlopt, *cc_options, "-O2", "-w", "+51", "-warn-error", "+51",
         "-o", "fib_ocaml", "fib.ml"],
        ["ghc", "-O2", "-Wall", "-Werror", "-rtsopts", "-outputdir", str(BUILD),
         "-o", str(BUILD / "fib_haskell"), str(ROOT / "Fib.hs")],
        ["javac", "-Xlint:all", "-Werror", "-d", str(BUILD), str(ROOT / "Fib.java")],
    ]
    for command in commands:
        print("Building:", " ".join(command), flush=True)
        checked(command, cwd=BUILD)
    java = ["java", "-Xss1m", "-cp", str(BUILD), "Fib"]
    return {
        "OCaml tail": [str(BUILD / "fib_ocaml")],
        "Haskell strict tail": [str(BUILD / "fib_haskell")],
        "Java tail": java + ["tail"],
        "Java loop control": java + ["loop"],
    }, commands


def check_correctness(programs):
    known = {0: 0, 1: 1, 2: 1, 3: 2, 10: 55, 20: 6765}
    for n, expected in known.items():
        assert reference_pair(n)[0] == expected

    # Check the independent oracle against an iterative recurrence too.
    a, b = 0, 1
    for n in range(501):
        assert reference_pair(n)[0] == a
        a, b = b, (a + b) % MODULUS

    inputs = [0, 1, 2, 3, 10, 20, 40, 100, 500]
    for name, command in programs.items():
        for n in inputs:
            result = json.loads(checked(command + [str(n)], timeout=15))
            assert result == {"status": "ok", "result": reference_pair(n)[0]}, (name, n, result)
        for n in ["-1", "1000000001", "invalid"]:
            result = subprocess.run(command + [n], capture_output=True, text=True, timeout=15)
            assert result.returncode == 1, (name, n, result)
    print("Correctness: 36 program checks and 12 invalid-input checks passed.", flush=True)
    return {"inputs": inputs, "program_checks": 36, "invalid_input_checks": 12}


def measure(name, command, n, repetition, timeout):
    with tempfile.TemporaryDirectory(dir=BUILD) as temp:
        metrics_path = Path(temp) / "time.txt"
        full_command = ["/usr/bin/time", "-f",
                        "peak_rss_kib=%M\nelapsed_seconds=%e\nuser_seconds=%U\nsystem_seconds=%S",
                        "-o", str(metrics_path), *command, str(n)]
        proc = subprocess.Popen(full_command, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                text=True, start_new_session=True)
        timed_out = False
        try:
            stdout, stderr = proc.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            timed_out = True
            os.killpg(proc.pid, signal.SIGKILL)
            stdout, stderr = proc.communicate()
        metrics = {}
        if metrics_path.exists():
            for line in metrics_path.read_text().splitlines():
                if "=" in line:
                    key, value = line.split("=", 1)
                    metrics[key] = float(value)
        if timed_out:
            result = {"status": "timeout", "result": None}
        else:
            try:
                result = json.loads(stdout)
            except json.JSONDecodeError as error:
                raise RuntimeError(f"{name}, n={n}: invalid output: {stdout!r}; {stderr}") from error
            if result["status"] == "ok":
                if proc.returncode != 0 or result["result"] != reference_pair(n)[0]:
                    raise RuntimeError(f"{name}, n={n}: incorrect result: {result}")
            elif result["status"] == "stack_overflow":
                if proc.returncode != 2:
                    raise RuntimeError(f"{name}: stack overflow has unexpected exit code")
            else:
                raise RuntimeError(f"{name}: unexpected status: {result}")
            if metrics.get("peak_rss_kib", 0) <= 0:
                raise RuntimeError(f"{name}: missing or invalid OS memory measurement: {metrics}")
        return {
            "variant": name, "n": n, "repetition": repetition, **result, **metrics,
            "exit_code": proc.returncode, "command": full_command,
            "stdout": stdout, "stderr": stderr,
        }


def environment(ocamlopt, commands):
    cpu_line = next((line for line in Path("/proc/cpuinfo").read_text().splitlines()
                     if line.startswith("model name")), "unknown")
    relevant = ["OCAMLLIB", "BENCH_FEDORA_SPECS", "OCAMLRUNPARAM", "GHCRTS", "JAVA_TOOL_OPTIONS",
                "JDK_JAVA_OPTIONS", "_JAVA_OPTIONS"]
    return {
        "timestamp_utc": datetime.now(timezone.utc).isoformat(),
        "platform": platform.platform(),
        "distribution": platform.freedesktop_os_release().get("PRETTY_NAME", ""),
        "cpu": cpu_line.split(":", 1)[-1].strip(),
        "logical_cpus": os.cpu_count(),
        "stack_limit_bytes": resource.getrlimit(resource.RLIMIT_STACK),
        "versions": {
            "ocaml": checked([ocamlopt, "-version"]),
            "haskell": checked(["ghc", "--version"]),
            "java": checked(["java", "-version"]),
            "javac": checked(["javac", "-version"]),
            "python": platform.python_version(),
            "measurement_tool": checked(["/usr/bin/time", "--version"]).splitlines()[0],
        },
        "compiler_commands": commands,
        "runtime_environment": {key: os.environ[key] for key in relevant if key in os.environ},
        "source_sha256": {name: hashlib.sha256((ROOT / name).read_bytes()).hexdigest()
                          for name in ["fib.ml", "Fib.hs", "Fib.java", "run.py", "fedora_cc.py"]},
    }


def write_results(rows, metadata, outdir, repeats):
    outdir.mkdir(parents=True, exist_ok=True)
    (outdir / "raw.json").write_text(json.dumps(
        {"environment": metadata, "runs": rows}, indent=2) + "\n")
    fields = ["variant", "n", "repetition", "status", "result", "exit_code",
              "peak_rss_kib", "elapsed_seconds", "user_seconds", "system_seconds"]
    with (outdir / "runs.csv").open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields, extrasaction="ignore")
        writer.writeheader()
        writer.writerows(rows)

    lines = [
        "# Recorded Fibonacci comparison", "",
        f"Recorded: {metadata['timestamp_utc']}.", "",
        f"System: {metadata['distribution']}, {metadata['platform']}.", "",
        f"CPU: {metadata['cpu']}.", "",
        f"OCaml: {metadata['versions']['ocaml']}.",
        f"Haskell: {metadata['versions']['haskell']}.",
        f"Java: {metadata['versions']['java'].splitlines()[0]}.", "",
        "Each row summarizes fresh processes. Runs execute sequentially in a shuffled order.",
        "Memory is peak resident set size for the whole process, measured by GNU time.",
        "The range shows the smallest and largest memory measurements for that row.",
        "Elapsed time includes startup and shutdown. No Java JIT warmup occurs inside a measured process.",
        "Elapsed values below the tool's 0.01-second resolution appear as zero.",
        "These timings do not measure only the function's execution speed.", "",
        "All programs compute F(n) modulo 1,000,003. Every successful result matches an independent fast-doubling calculation.",
        "The n=0 rows show a process baseline with no recursive steps.",
        "Do not subtract these baselines to claim an exact stack measurement.",
        "The Java commands use -Xss1m. Stack limits and runtime settings are not identical across languages.", "",
        "| Variant | n | Outcome | Runs | Result | Median peak MiB | Peak MiB range | Median elapsed seconds |",
        "| --- | ---: | --- | ---: | ---: | ---: | --- | ---: |",
    ]
    names = list(dict.fromkeys(row["variant"] for row in rows))
    for n in sorted({row["n"] for row in rows}):
        for name in names:
            group = [row for row in rows if row["variant"] == name and row["n"] == n]
            for status in sorted({row["status"] for row in group}):
                subset = [row for row in group if row["status"] == status]
                memory = [row["peak_rss_kib"] / 1024 for row in subset if "peak_rss_kib" in row]
                elapsed = [row["elapsed_seconds"] for row in subset if "elapsed_seconds" in row]
                median = f"{statistics.median(memory):.2f}" if memory else "unavailable"
                interval = f"{min(memory):.2f}-{max(memory):.2f}" if memory else "unavailable"
                duration = f"{statistics.median(elapsed):.2f}" if elapsed else "unavailable"
                result = subset[0]["result"] if status == "ok" else "-"
                lines.append(f"| {name} | {n:,} | {status} | {len(subset)}/{repeats} | {result} | {median} | {interval} | {duration} |")
    lines.extend(["", "A failed run stops before completing the requested work. Its memory and time are not completion measurements.",
                  "A flat process-memory curve is consistent with bounded stack use. It does not measure stack bytes directly.",
                  "Runtime startup, shared libraries, heap management, and JIT compilation also affect these measurements.", "",
                  "See [raw.json](raw.json) for commands, versions, source hashes, and individual results.",
                  "See [runs.csv](runs.csv) for the measurements in spreadsheet form.", ""])
    (outdir / "RESULTS.md").write_text("\n".join(lines))
    print("\n".join(lines), flush=True)


def main():
    if sys.platform != "linux":
        raise SystemExit("Run this script on Linux or inside WSL, with GNU /usr/bin/time installed.")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ocamlopt", default=os.environ.get("OCAMLOPT", "ocamlopt"))
    parser.add_argument("--ocaml-cc", help="Optional C compiler command for the OCaml linker")
    parser.add_argument("--repeats", type=int, default=5)
    parser.add_argument("--sizes", type=int, nargs="+", default=[0, 1000, 10000, 100000, 1000000, 10000000])
    parser.add_argument("--timeout", type=float, default=30)
    parser.add_argument("--output", type=Path, default=ROOT / "results")
    args = parser.parse_args()
    if args.repeats < 1 or args.timeout <= 0 or any(n < 0 or n > 1_000_000_000 for n in args.sizes):
        parser.error("Use positive repeats and timeout, and sizes from 0 through 1000000000.")
    for tool in [args.ocamlopt, "ghc", "java", "javac", "/usr/bin/time"]:
        if shutil.which(tool) is None:
            parser.error(f"Required tool is missing: {tool}")
    programs, commands = build(args.ocamlopt, args.ocaml_cc)
    correctness = check_correctness(programs)
    metadata = environment(args.ocamlopt, commands)
    metadata["correctness_checks"] = correctness
    metadata["repetitions"] = args.repeats
    metadata["modulus"] = MODULUS
    jobs = [(name, n, repetition) for n in args.sizes for name in programs
            for repetition in range(1, args.repeats + 1)]
    random.Random(171).shuffle(jobs)
    rows = []
    for index, (name, n, repetition) in enumerate(jobs, 1):
        row = measure(name, programs[name], n, repetition, args.timeout)
        rows.append(row)
        print(f"[{index}/{len(jobs)}] {name}, n={n}: {row['status']}", flush=True)
    write_results(rows, metadata, args.output.resolve(), args.repeats)


if __name__ == "__main__":
    main()

