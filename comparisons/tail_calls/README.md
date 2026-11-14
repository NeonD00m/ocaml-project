# Compare tail calls in OCaml, Haskell, and Java

This example calculates the same function in three languages: F(n) modulo 1,000,003. It uses the same recursive state updates in each language.

The modulus keeps each Fibonacci value small. This avoids integer overflow and the growing storage cost of arbitrary-precision integers. The output is a remainder, not the full Fibonacci number.

The measured programs use fixed-size integers. OCaml uses its native integer type, Haskell uses Int, and Java uses long. All intermediate sums fit these types.

**Read the three functions.**

The complete programs include argument checks and JSON output:

- [fib.ml](fib.ml) contains the OCaml function.
- [Fib.hs](Fib.hs) contains the Haskell function.
- [Fib.java](Fib.java) contains the Java function and a loop control.

The OCaml function makes its recursive call in tail position:

```ocaml
let rec fib_tail remaining a b =
  if remaining = 0 then a
  else (fib_tail [@tailcall]) (remaining - 1) b ((a + b) mod modulus)
```

The compiler checks the tail-call annotation. The build treats a failed tail-call check as an error.

The Haskell function uses the same state:

```haskell
fibTail :: Int -> Int -> Int -> Int
fibTail !remaining !a !b
  | remaining == 0 = a
  | otherwise = fibTail (remaining - 1) b ((a + b) `mod` modulus)
```

Each exclamation mark forces evaluation of an Int argument. This prevents a chain of delayed arithmetic expressions. GHC's [bang-pattern documentation](https://downloads.haskell.org/ghc/9.10.3/docs/users_guide/exts/strict.html) explains this behavior.

The Java function also returns the recursive result directly:

```java
static long fibTail(long remaining, long a, long b) {
    if (remaining == 0) {
        return a;
    }
    return fibTail(remaining - 1, b, (a + b) % MODULUS);
}
```

Call each function with the initial state `n, 0, 1`. Each step calculates the next arguments before the recursive call.

The Java loop control performs the same updates with a while loop. It helps distinguish recursive stack growth from the arithmetic work. No implementation uses memoization.

**Read the recorded result.**

The [results table](results/RESULTS.md) contains five measurements for each program and input. The [CSV file](results/runs.csv) contains individual measurements. The [raw record](results/raw.json) also stores commands, versions, source hashes, and output.

The recorded environment uses Fedora Linux 44 under WSL. The compilers are OCaml 5.4.0, GHC 9.10.3, and OpenJDK 25.0.5.

| Program | Peak memory at n=1,000 | Peak memory at n=10,000,000 | Outcome at n=10,000,000 |
| --- | ---: | ---: | --- |
| OCaml tail recursion | 2.80 MiB | 2.88 MiB | Completed |
| Haskell strict tail recursion | 3.99 MiB | 3.95 MiB | Completed |
| Java tail recursion | 37.89 MiB | No completed run | Stack overflow |
| Java loop control | 37.67 MiB | 38.48 MiB | Completed |

These values are medians of five runs. MiB means 1,048,576 bytes.

Java's recursive version failed in all five runs at n=10,000. It succeeded in all five runs at n=1,000. These observations do not identify an exact recursion limit.

The Java commands use `-Xss1m`. Changing the stack size, JVM, or compilation state can change the failure point. Java documents [StackOverflowError](https://docs.oracle.com/en/java/javase/25/docs/api/java.base/java/lang/StackOverflowError.html) as an error from excessive recursion.

Both successful functional implementations kept process memory approximately level as n increased. This behavior supports the expected stack efficiency of these compiled functions.

The JVM already used about 38 MiB at n=0. Therefore, its larger process size does not represent 38 MiB of recursive frames. The Java loop also completed the large input.

**Understand the measurement.**

[run.py](run.py) compiles each program before measurement. It executes measured programs sequentially in a shuffled order. Each measurement uses a new process.

GNU time reports the maximum resident set size, or peak RSS. This measures the whole process's resident memory. It includes code, runtime state, stacks, and resident heap pages.

The [Linux time manual](https://man7.org/linux/man-pages/man1/time.1.html) defines the measurement. The [getrusage reference](https://man7.org/linux/man-pages/man2/getrusage.2.html) specifies KiB for Linux's maximum resident set size.

The runner also records elapsed time, user CPU time, and system CPU time. Elapsed time includes startup and shutdown. GNU time rounds elapsed values to 0.01 seconds in this output.

The benchmark does not perform Java JIT warmup inside each measured process. Therefore, these timings do not establish which language executes a warmed function fastest.

The n=0 cases provide a process baseline. Differences between separate baseline and workload runs are not exact stack measurements.

Failed Java runs stop before the requested number of steps. Do not compare their elapsed time with successful completion times as a speed result.

**Run the comparison.**

On Linux, install OCaml, GHC, a JDK, Python 3, and GNU time. The numerical programs need no third-party libraries.

From the repository root, run:

```bash
bash comparisons/tail_calls/run.sh
```

On this Windows computer, use the existing Fedora WSL distribution:

```powershell
wsl -d FedoraLinux-44 -- bash comparisons/tail_calls/run.sh
```

The command rebuilds the programs, checks correctness, and writes results to `comparisons/tail_calls/results/`. Use a different output directory to preserve the recorded results:

```powershell
wsl -d FedoraLinux-44 -- bash comparisons/tail_calls/run.sh --output comparisons/tail_calls/.build/my-results
```

For a shorter run:

```bash
bash comparisons/tail_calls/run.sh --repeats 1 --sizes 0 1000 1000000 --output comparisons/tail_calls/.build/quick-results
```

The runner checks 36 known or independently calculated program results. It also checks 12 invalid inputs. Every successful measured result must match an independent fast-doubling Fibonacci calculation.

The default experiment contains 120 measured processes. It uses six input sizes, four program variants, and five repetitions.

**Understand the local compiler setup.**

Fedora's OCaml package requested unrelated GCC downgrades during setup. That installation did not proceed. This workspace instead uses extracted OCaml RPM files in the WSL user's local data directory.

The launcher first checks for a normal `ocamlopt` installation. If none exists, it checks `~/.local/share/csen171-tail-tools/`. The local files contain OCaml 5.4.0 and Fedora's compiler specification files.

The optional [compiler adapter](fedora_cc.py) changes only the paths to those specification files. It preserves the compilation flags. Standard OCaml installations do not need this adapter.

Setup installed the JDK, cpio, and zstd development files in WSL. It left the Windows compiler installations unchanged.

**Use the result in the report.**

Suggested wording:

> We implemented the same tail-recursive Fibonacci calculation in OCaml, Haskell, and Java. We used modular arithmetic to keep the stored values small. OCaml and strict Haskell completed ten million steps with approximately stable process memory. Java's recursive version overflowed its stack at the tested input of ten thousand steps. An iterative Java version completed ten million steps. The comparison demonstrates the effect of recursive stack handling under the recorded compiler and runtime settings.

Include the runtime settings beside the result. Keep the distinction between total process memory and recursive stack use.

