# Recorded Fibonacci comparison

Recorded: 2026-11-14T22:45:15.014261+00:00.

System: Fedora Linux 44 (WSL), Linux-6.18.33.2-microsoft-standard-WSL2-x86_64-with-glibc2.43.

CPU: AMD Ryzen AI 9 465 w/ Radeon 880M.

OCaml: 5.4.0.
Haskell: The Glorious Glasgow Haskell Compilation System, version 9.10.3.
Java: openjdk version "25.0.5" 2026-10-20.

Each row summarizes fresh processes. Runs execute sequentially in a shuffled order.
Memory is peak resident set size for the whole process, measured by GNU time.
The range shows the smallest and largest memory measurements for that row.
Elapsed time includes startup and shutdown. No Java JIT warmup occurs inside a measured process.
Elapsed values below the tool's 0.01-second resolution appear as zero.
These timings do not measure only the function's execution speed.

All programs compute F(n) modulo 1,000,003. Every successful result matches an independent fast-doubling calculation.
The n=0 rows show a process baseline with no recursive steps.
Do not subtract these baselines to claim an exact stack measurement.
The Java commands use -Xss1m. Stack limits and runtime settings are not identical across languages.

| Variant | n | Outcome | Runs | Result | Median peak MiB | Peak MiB range | Median elapsed seconds |
| --- | ---: | --- | ---: | ---: | ---: | --- | ---: |
| Java loop control | 0 | ok | 5/5 | 0 | 37.69 | 37.53-38.03 | 0.03 |
| OCaml tail | 0 | ok | 5/5 | 0 | 2.90 | 2.80-2.94 | 0.00 |
| Haskell strict tail | 0 | ok | 5/5 | 0 | 3.97 | 3.88-4.04 | 0.01 |
| Java tail | 0 | ok | 5/5 | 0 | 37.66 | 37.52-37.87 | 0.03 |
| Java loop control | 1,000 | ok | 5/5 | 369829 | 37.67 | 37.46-37.97 | 0.03 |
| OCaml tail | 1,000 | ok | 5/5 | 369829 | 2.80 | 2.73-2.95 | 0.00 |
| Haskell strict tail | 1,000 | ok | 5/5 | 369829 | 3.99 | 3.95-4.03 | 0.01 |
| Java tail | 1,000 | ok | 5/5 | 369829 | 37.89 | 37.68-38.06 | 0.03 |
| Java loop control | 10,000 | ok | 5/5 | 502179 | 37.94 | 37.71-38.03 | 0.03 |
| OCaml tail | 10,000 | ok | 5/5 | 502179 | 2.91 | 2.64-2.99 | 0.00 |
| Haskell strict tail | 10,000 | ok | 5/5 | 502179 | 4.02 | 3.85-4.09 | 0.01 |
| Java tail | 10,000 | stack_overflow | 5/5 | - | 40.57 | 40.33-40.98 | 0.03 |
| Java loop control | 100,000 | ok | 5/5 | 345 | 37.71 | 37.68-38.18 | 0.03 |
| OCaml tail | 100,000 | ok | 5/5 | 345 | 2.72 | 2.62-3.03 | 0.00 |
| Haskell strict tail | 100,000 | ok | 5/5 | 345 | 4.07 | 4.02-4.08 | 0.01 |
| Java tail | 100,000 | stack_overflow | 5/5 | - | 40.43 | 39.89-40.87 | 0.03 |
| Java loop control | 1,000,000 | ok | 5/5 | 3 | 38.22 | 38.20-38.57 | 0.03 |
| OCaml tail | 1,000,000 | ok | 5/5 | 3 | 2.81 | 2.79-2.88 | 0.01 |
| Haskell strict tail | 1,000,000 | ok | 5/5 | 3 | 3.93 | 3.86-4.15 | 0.02 |
| Java tail | 1,000,000 | stack_overflow | 5/5 | - | 40.52 | 40.02-41.11 | 0.03 |
| Java loop control | 10,000,000 | ok | 5/5 | 666154 | 38.48 | 38.24-38.54 | 0.05 |
| OCaml tail | 10,000,000 | ok | 5/5 | 666154 | 2.88 | 2.80-2.90 | 0.03 |
| Haskell strict tail | 10,000,000 | ok | 5/5 | 666154 | 3.95 | 3.86-4.05 | 0.05 |
| Java tail | 10,000,000 | stack_overflow | 5/5 | - | 40.43 | 40.23-40.76 | 0.04 |

A failed run stops before completing the requested work. Its memory and time are not completion measurements.
A flat process-memory curve is consistent with bounded stack use. It does not measure stack bytes directly.
Runtime startup, shared libraries, heap management, and JIT compilation also affect these measurements.

See [raw.json](raw.json) for commands, versions, source hashes, and individual results.
See [runs.csv](runs.csv) for the measurements in spreadsheet form.
