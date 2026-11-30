# OCaml and Python batch packing

This CSEN 171 project compares a small language model trainer in Python and OCaml on TinyStories and FineWeb-Edu.

Start with [the article](article.md) or open [the model demo](docs/index.html) in a browser. The demo compares saved text from the final FineWeb-Edu checkpoints and links to the full article.

| Part of the project | Where to start |
| --- | --- |
| OCaml trainer and build steps | [`ocaml-nanochat/`](ocaml-nanochat/README.md) |
| Python reference trainer | [`nanochat/`](nanochat/README.md) |
| Benchmark commands and data setup | [`ocaml-nanochat/bench/`](ocaml-nanochat/bench/README.md) |
| Recorded results | [Batch packing and training stage comparison](ocaml-nanochat/bench/results/README.md) |
| Course example on tail recursion | [Fibonacci in OCaml, Haskell, and Java](comparisons/tail_calls/README.md) |
| Short presentation examples | [OCaml](comparisons/presentation_fib/ocaml.ml) and [Haskell](comparisons/presentation_fib/haskell.hs) |

Both trainers take local Parquet shards with a `text` column. The benchmark guide describes how to prepare the data and run both implementations with the same settings.

## Demo and model files

The demo runs from `docs/index.html` with no server. To publish it, configure GitHub Pages to use the `docs/` folder on the `main` branch.

The [model bundle guide](demo/MODELS.md) explains how to load both checkpoints and try your own prompts. The weights and tokenizer can be shared as a ZIP attachment on a GitHub release.

After changing the article, run `pwsh -File demo/render_article.ps1` to update its web page. Run `python demo/render_figures.py` with Pillow installed to redraw the figures.
