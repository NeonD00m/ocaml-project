# OCaml and Python batch packing

This CSEN 171 project compares a small language model trainer in Python with a port of it to OCaml, on TinyStories and FineWeb-Edu.

Start with [the article](article.md) or [the model demo](https://neond00m.github.io/ocaml-project/).

| Part of the project | Where to start |
| --- | --- |
| OCaml trainer | [`ocaml-nanochat/`](ocaml-nanochat/README.md) |
| Python reference trainer | [`nanochat/`](nanochat/README.md) |
| Benchmark scripts | [`ocaml-nanochat/bench/`](ocaml-nanochat/bench/README.md) |
| Recorded results | [Batch packing and training stage comparison](ocaml-nanochat/bench/results/README.md) |
| Tail recursion example | [Fibonacci in OCaml, Haskell, and Java](comparisons/tail_calls/README.md) |
| Trained models and tokenizer | [`fineweb-edu-models/`](fineweb-edu-models/README.md) |

## Reproducing the results

| Result in the report | Needs | macOS | Linux or Windows (WSL) |
| --- | --- | :---: | :---: |
| Packing 3,000 batches: OCaml about 17–20× faster than Python | Any CPU | Yes | Yes |
| Saved model outputs on the demo page (Python model) | Any CPU | Yes, Apple Silicon | Yes |
| Saved model outputs on the demo page (OCaml model) | Any CPU | No | Yes |
| Training throughput and per-stage timings | NVIDIA GPU with CUDA 12.8 | No | Yes |
| Tail-call memory comparison | Linux with GNU time | With Docker | Yes |

Timings depend on the machine. The recorded numbers come from a laptop with an RTX 5070 Laptop GPU, so expect similar ratios rather than identical seconds. Generated text is fixed by the seed and should match exactly.

The OCaml trainer only runs on Linux. Its launcher uses Linux-only tools, and the OCaml Torch bindings need the Linux build of LibTorch. On a Mac, use a Linux machine or a Linux VM for those parts.

All commands below run from the repository root.

## 1. Set up

### Windows: install WSL first

1. Open **PowerShell as Administrator** (not PowerShell ISE, which cannot show Ubuntu's setup prompts) and run:
   ```powershell
   wsl --install -d Ubuntu
   ```
2. Restart if asked, then open **Ubuntu** from the Start menu and create a Linux username and password.
3. If `wsl` opens a different distribution (for example `docker-desktop`), run `wsl --set-default Ubuntu` in PowerShell.

Do everything else inside the Ubuntu terminal. Clone the repository into your Linux home folder (`~`), not under `/mnt/c`. Builds are much faster there.

### Linux or WSL

Ubuntu 22.04 or newer:

```bash
git clone https://github.com/NeonD00m/ocaml-project.git
cd ocaml-project
bash setup/setup-linux.sh
source setup/env.sh
```

[`setup/setup-linux.sh`](setup/setup-linux.sh) installs:

- **System packages:** a C/C++ compiler, opam, GHC, a JDK and GNU time.
- **Python 3.12** in `nanochat/.venv-bench`, with Torch 2.7.1 (CUDA 12.8 build, which also runs on CPU), PyArrow and tiktoken.
- **OCaml 5.3.0** in an opam switch called `nanochat`.
- **Jane Street's OCaml Torch bindings** at commit `c3d29df`, patched with [`ocaml-torch-build.patch`](ocaml-nanochat/ocaml-torch-build.patch) and linked against the LibTorch inside the Python Torch package.

It asks for your password once, and the bindings build takes 10–20 minutes. Run `source setup/env.sh` in every new terminal before using the commands below.

### macOS

Install the Xcode command line tools (`xcode-select --install`) and [Homebrew](https://brew.sh), then:

```bash
git clone https://github.com/NeonD00m/ocaml-project.git
cd ocaml-project
bash setup/setup-macos.sh
source setup/env.sh
```

[`setup/setup-macos.sh`](setup/setup-macos.sh) installs OCaml and uv with Homebrew, then creates the same Python 3.12 environment, with the CPU build of Torch 2.7.1 on Apple Silicon.

### Download the data

```bash
bash setup/get-data.sh
```

[`setup/get-data.sh`](setup/get-data.sh) downloads the data into `data/`, which git ignores:

- **FineWeb-Edu** (about 6.5 GB): shards `000`, `012` and `013` of the [pinned 10B-token sample](https://huggingface.co/datasets/HuggingFaceFW/fineweb-edu/tree/87f0914/sample/10BT). [`prepare_fineweb.py`](ocaml-nanochat/bench/prepare_fineweb.py) builds the training and held-out files from them.
- **TinyStories** (about 260 MB): the train and validation splits of [roneneldan/TinyStories](https://huggingface.co/datasets/roneneldan/TinyStories).

To fetch only one dataset, use `bash setup/get-data.sh fineweb` or `bash setup/get-data.sh tinystories`.

## 2. Packing benchmark (macOS, Linux, WSL)

This is the article's main result. The script compiles the OCaml packer with `ocamlopt`, checks that both languages put the same tokens in every position of all 3,000 batches, then times five runs of each.

```bash
mkdir -p ocaml-nanochat/runs
"$python" ocaml-nanochat/bench/packing.py --data data/fineweb-edu/text \
  --tokenizer fineweb-edu-models/tokenizer --batches 3000 \
  --output ocaml-nanochat/runs/fineweb-edu-packing.json

"$python" ocaml-nanochat/bench/packing.py --data data/tinystories/text \
  --tokenizer fineweb-edu-models/tokenizer --batches 3000 \
  --output ocaml-nanochat/runs/tinystories-packing.json
```

Each run prints `Verified every input and target token across 3,000 batches.`, then the median times and the ratio. The recorded results:

| Dataset | Python | OCaml | Python ÷ OCaml |
| --- | ---: | ---: | ---: |
| FineWeb-Edu | 1.971 s | 0.116 s | 16.94× |
| TinyStories | 3.253 s | 0.164 s | 19.82× |

Full records: [FineWeb-Edu](ocaml-nanochat/bench/results/fineweb-edu-packing.json) and [TinyStories](ocaml-nanochat/bench/results/tinystories-packing.json). The recorded TinyStories run used a tokenizer trained on TinyStories; these commands use the FineWeb-Edu tokenizer for both datasets, so the TinyStories numbers can differ slightly.

## 3. Generate text with the trained models

Both models are in [`fineweb-edu-models/`](fineweb-edu-models/README.md). With seed 42, each command should print exactly the "Solar eclipse" text on the demo page.

**Python model (macOS on Apple Silicon, Linux, WSL):**

```bash
"$python" demo/generate.py --base-dir fineweb-edu-models --prompt "A solar eclipse occurs when"
```

Expected: `A solar eclipse occurs when a person does not have a solar eclipse. For example, a solar eclipse is 534% of the time, and a wind eclipse is 534%.` followed by one more line.

**OCaml model (Linux, WSL).** The first run compiles the OCaml program (about a minute):

```bash
bash ocaml-nanochat/run-torch.sh generate --device cpu --precision float32 \
  --tokenizer fineweb-edu-models/tokenizer --checkpoint fineweb-edu-models/ocaml/model_050000.ot \
  --prompt "A solar eclipse occurs when" --max-tokens 64 --temperature 0.7 --top-k 40 --seed 42
```

Expected: `A solar eclipse occurs when the sun does not move from one or two to a other node to a point where the sun’s surface is stable.` followed by two more sentences.

## 4. Training and stage timings (Linux or WSL with an NVIDIA GPU)

These need an NVIDIA GPU with a driver that supports CUDA 12.8. On WSL, the normal Windows NVIDIA driver provides this. Each command writes to a new folder under `ocaml-nanochat/runs/`.

```bash
# FineWeb-Edu: 600-step training of both trainers, stage profile, packing check
run=ocaml-nanochat/runs/fineweb-600
"$python" ocaml-nanochat/bench/measure.py --data data/fineweb-edu/text --output "$run" \
  --steps 600 --eval-every 600 --model-tag fineweb-edu
"$python" ocaml-nanochat/bench/profile_stages.py "$run"

# TinyStories: same comparison
run=ocaml-nanochat/runs/tinystories-600
"$python" ocaml-nanochat/bench/measure.py --data data/tinystories/text --output "$run" \
  --steps 600 --eval-every 600 --model-tag tinystories-4l
"$python" ocaml-nanochat/bench/profile_stages.py "$run"
```

- The [results README](ocaml-nanochat/bench/results/README.md) has the numbers to compare against.
- Add `--first ocaml` to run OCaml first. The recorded results ran each pair in both orders.
- The long FineWeb-Edu run in the article uses `--steps 50000 --eval-every 2000` and takes several hours.

## 5. Tail-call comparison

**Linux or WSL** (the setup script already installed GHC, the JDK and GNU time):

```bash
bash comparisons/tail_calls/run.sh --output comparisons/tail_calls/.build/my-results
```

**macOS:** the script needs Linux, so run it in an Ubuntu container with [Docker Desktop](https://www.docker.com/products/docker-desktop/):

```bash
docker run --rm -v "$PWD":/work -w /work ubuntu:24.04 bash -c \
  "apt-get update && apt-get install -y python3 ocaml-nox ghc default-jdk-headless time \
   && bash comparisons/tail_calls/run.sh --output comparisons/tail_calls/.build/my-results"
```

Results go to `my-results/RESULTS.md`. Compare them with the [recorded results](comparisons/tail_calls/results/RESULTS.md): OCaml and Haskell keep about the same memory up to n = 10,000,000, while recursive Java overflows its stack at n = 10,000. Add `--repeats 1 --sizes 0 1000 10000 1000000` for a quick run.

## Optional: serve the OCaml model over HTTP (Linux or WSL)

```bash
bash ocaml-nanochat/run-torch.sh serve --device cpu --precision float32 \
  --tokenizer fineweb-edu-models/tokenizer --checkpoint fineweb-edu-models/ocaml/model_050000.ot
curl -s -X POST localhost:8080/generate -d '{"prompt":"A solar eclipse occurs when"}'
```

The server is written in OCaml ([`server.ml`](ocaml-nanochat/server.ml)). It answers `GET /health` and `POST /generate` and limits each caller to 30 generations a minute. The demo page uses it when it is online.
