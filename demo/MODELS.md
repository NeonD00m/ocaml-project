# FineWeb-Edu demo models

These are the two 50,000-step checkpoints from the CSEN 171 Python and OCaml comparison. Each model has about 7.34 million parameters. Both use the same 4,096-token vocabulary and a 256-token context.

The models continue text. The demo uses the same prompt and sampling settings for each pair of saved outputs. The models can produce errors or unfinished text.

Training used one shard from the [FineWeb-Edu 10B-token sample](https://huggingface.co/datasets/HuggingFaceFW/fineweb-edu/tree/87f0914/sample/10BT). Evaluation used samples from two held-out shards in that same release. See the [FineWeb-Edu dataset card](https://huggingface.co/datasets/HuggingFaceFW/fineweb-edu) for the source and attribution terms.

## Bundle layout

| Path | Contents |
| --- | --- |
| `tokenizer/` | Shared vocabulary and token byte counts |
| `base_checkpoints/fineweb-edu-4l/` | Python model weights and metadata |
| `ocaml/` | OCaml Torch model weights and metadata |

## Try a prompt

Use the Python and OCaml Torch environments described in the project repository. Set `base` to the extracted bundle directory. Run from the repository root.

```bash
base=/path/to/extracted/model-bundle
prompt="A solar eclipse occurs when"

python demo/generate.py --base-dir "$base" --prompt "$prompt"

bash ocaml-nanochat/run-torch.sh generate --device cpu --precision float32 \
  --tokenizer "$base/tokenizer" --checkpoint "$base/ocaml/model_050000.ot" \
  --prompt "$prompt" --max-tokens 64 --temperature 0.7 --top-k 40 --seed 42
```

The bundle contains the files for text generation and evaluation. The original training results and benchmark scripts are in the [project source](https://github.com/NeonD00m/ocaml-project).
