# Project guide

This CSEN 171 project compares nanochat training and batch packing in Python and OCaml. The main write-up is [article.md](article.md).

- `nanochat/` contains the adapted Python reference and its tests.
- `ocaml-nanochat/` contains the OCaml trainer and benchmark tools.
- `ocaml-nanochat/bench/results/` contains the measurements used in the article.
- `comparisons/tail_calls/` contains the separate Fibonacci coursework example.

Use [the benchmark guide](ocaml-nanochat/bench/README.md) for matched training commands. Keep datasets, checkpoints, and new run outputs in the ignored local directories. Compare throughput with matching data, model settings, and Torch versions.
