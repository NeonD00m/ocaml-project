# Python and native OCaml by stage

These measurements compare the TinyStories pilot and the FineWeb-Edu subset using the same model in each language. The synchronized profiles use the RTX 5070 Laptop GPU, Torch 2.7.1, CUDA 12.8, bfloat16, four layers, 256-token context, and 16 sequences per batch. They average steps 12–299 and synchronize CUDA between phases, which separates the phase timings from the ordinary overlapping training loop.

## Profiled time per step

| Phase | TinyStories Python | TinyStories OCaml | FineWeb-Edu Python | FineWeb-Edu OCaml |
| --- | ---: | ---: | ---: | ---: |
| Read Parquet text | 0.164 ms | 0.170 ms | 0.234 ms | 0.208 ms |
| Encode with tiktoken | 3.029 ms | 3.098 ms | 2.870 ms | 2.940 ms |
| Pack training rows | 2.011 ms | 0.115 ms | 1.505 ms | 0.089 ms |
| Staging, transfer, and batch overhead | 0.743 ms | 0.264 ms | 0.144 ms | 0.213 ms |
| Total batch preparation and transfer | 5.948 ms | 3.647 ms | 4.753 ms | 3.449 ms |
| Forward pass | 7.867 ms | 7.741 ms | 6.585 ms | 6.637 ms |
| Backward pass | 14.751 ms | 15.591 ms | 12.926 ms | 13.599 ms |
| Optimizer | 6.286 ms | 6.787 ms | 5.515 ms | 5.585 ms |
| Clear gradients and read loss | 0.279 ms | 0.412 ms | 0.229 ms | 0.355 ms |
| Explicit OCaml collection | — | 1.643 ms | — | 2.946 ms |
| Synchronized step total | 35.130 ms | 35.820 ms | 30.008 ms | 32.571 ms |

The first four rows break down the batch total. The grand total counts that work once. [TinyStories profile](tinystories-profile.json) · [FineWeb-Edu profile](fineweb-edu-profile.json)

## Why the stages differ

- **Packing favors OCaml.** The native loop scans arrays, tracks both the best fit and shortest candidate in one pass, and copies into reusable buffers with `Array.blit`. The stock Python loader scans Python objects, runs a second scan when it needs the shortest candidate, and constructs tensor objects while filling rows. Benchmarks of the equivalent packing loop on pretokenized documents verified every token across 3,000 batches per corpus. OCaml was 19.82× faster on TinyStories and 16.94× faster on FineWeb-Edu. [OCaml packing](../../packing.ml) · [Python loader](../../../nanochat/nanochat/dataloader.py) · [TinyStories packing benchmark](tinystories-packing.json) · [FineWeb-Edu packing benchmark](fineweb-edu-packing.json)
- **Reading, encoding, and forward compute are close.** Both data loaders use PyArrow and both encoders invoke the same Rust-backed `tiktoken`. Both forward passes ultimately call Torch's CUDA operations. The observed forward and transfer differences change direction across corpora.
- **Native tensor collection favors Python's binding in this comparison.** The installed OCaml Torch binding accounts for native CPU tensor storage in its GC threshold. Its CUDA tensors are reclaimed through finalization, so the trainer schedules a full major collection every fourth step and checks VRAM pressure between those steps. In these profiles, the collection phase averaged 6.08 ms on scheduled TinyStories steps and 11.37 ms on scheduled FineWeb-Edu steps. No other collection phase exceeded 1 ms. Python drops tensor references through reference counting and runs its explicit Python GC at separate points outside the timed step. [OCaml collection policy](../../tensor_torch.ml) · [Python training loop](../../../nanochat/scripts/base_train.py)
- **Gradient cleanup favors Python.** Python calls `zero_grad(set_to_none=True)` to drop the gradient references. The installed OCaml Torch `zero_grad` detaches and zeros each defined gradient tensor in place. This accounts for an implementation difference inside the measured cleanup and loss-read phase.
- **Backward favors Python in both profiles.** The difference is 0.67–0.84 ms per step in these two profiles. The optimizer is close on FineWeb-Edu and about half a millisecond faster in Python on TinyStories. The measurements locate the gap in those phases. They leave the particular Torch operators responsible unresolved.
- **Shorter startup and checkpoint writes favor this OCaml launcher.** Repeated startup probes measured 2.05 s for OCaml versus 5.99 s for Python to reach the first training step with initial validation removed. Model construction and Python package imports account for part of that difference. Python checkpoints include optimizer state for resuming training, which adds writes. [Startup measurements](startup.json) · [Python checkpoint writer](../../../nanochat/nanochat/checkpoint_manager.py)

## What drove the long FineWeb-Edu gap

The final 14,000 steps were on AC after the OCaml pause. Classifying these steps by the trainer's known four-step collection schedule gives a more representative measure of how the spike affects sustained training. The Python numbers use the same step numbers for comparison. Each every-fourth group contains 3,500 steps, and each other group contains 10,500.

| Mean time over AC-powered steps 36,001–50,000 | Python | Native OCaml Torch |
| --- | ---: | ---: |
| Every fourth step | 27.26 ms | 72.81 ms |
| Other steps | 27.04 ms | 29.36 ms |
| All steps | 27.09 ms | 40.22 ms |

The 43.45 ms difference between scheduled collection steps and other OCaml steps contributes about 10.86 ms per step when averaged over the whole window. The overall measured gap was 13.13 ms per step, so most of the difference is associated with the periodic collection schedule. These are whole-step times grouped by schedule. The separate short profiles directly measure the time inside collection. [Long-run timing summary](fineweb-edu-training.json)

TinyStories shows the same periodic pattern at a smaller scale. After the initial 11 iterations, native OCaml averaged 38.56 ms on every fourth step and 31.41 ms on the other steps. Python averaged 30.11 ms and 29.96 ms in the same groups. [TinyStories timings](tinystories-training.json)

## Short matched training checks on AC

Each dataset ran two pairs of 600 steps with the implementation order reversed between pairs. Both tokenizers were fitted independently and matched in each pair. Training throughput uses steps 12–600, while pipeline time begins at tokenizer launch and includes validation and checkpoint writing. These runs use ordinary overlapping execution.

| Dataset | Python tokens/s | OCaml tokens/s | Python throughput advantage | Python pipeline median | OCaml pipeline median |
| --- | ---: | ---: | ---: | ---: | ---: |
| TinyStories | 156,040 | 142,705 | 9.3% | 30.11 s | 24.18 s |
| FineWeb-Edu | 150,696 | 129,442 | 16.4% | 29.77 s | 27.20 s |

The median tokenizer commands took 3.08 s Python versus 1.96 s OCaml on TinyStories, and 2.61 s versus 2.12 s on FineWeb-Edu. Validation had a small difference in opposite directions on the two datasets. Python saved its model and optimizer state in about 0.35 s. OCaml saved model weights and metadata in about 0.15 s. Short pipeline totals include launch costs that matter proportionately less as training runs get longer. [Repeat summary](steady-trials.json)
