# Porting Karpathy's GPT lesson to OCaml

Research date: November 14, 2026. Scope: a direct educational port for three competent programmers familiar with Haskell. Libraries are allowed. The presentation is over a month away.

**Recommendation and estimate**

Use Jane Street's Torch bindings and port the final Python file from the supplied GPT lesson. Aim for a first training run within 1–3 focused days after the numerical environment works, and a checked demonstration within about one week of part-time work. Budget approximately **20–40 total person-hours**, including basic setup and a short course write-up. That is team effort, not 20–40 hours for each person. Dependencies prevent dividing elapsed time perfectly by three.

These are engineering estimates based on source inspection, not measured porting times. Confidence is moderate about code scope and lower about local dependency setup and training runtime. A smooth weekend is plausible; it should not be promised before the setup check. Severe compiler or GPU compatibility problems fall outside the range and trigger a change of environment rather than open-ended debugging.

This scope includes the lesson's character tokenizer, dataset batching, transformer, training/evaluation, and generation. A simple saved-weights demonstration is useful. Custom BPE is a separately estimated extension. A new autodiff engine, custom tensor backend, bigram comparison study, resumable optimizer checkpoints, and broad architecture experiments are not prerequisites for the port.

**Evidence that this is a small port**

The exact reference is [Karpathy's ng-video-lecture/gpt.py](https://github.com/karpathy/ng-video-lecture/blob/master/gpt.py), associated with the user's [GPT video](https://www.youtube.com/watch?v=kCc8FmEb1nY). The fetched file is approximately 225 lines including comments and blank lines. Its five model classes describe attention heads, multihead attention, a feed-forward network, a transformer block, and the complete model. Everything else is data, loss estimation, training, and generation.

Most significantly, the published Torch v0.17.0 source already contains a roughly 204-line [OCaml min-GPT example](https://github.com/janestreet/torch/blob/v0.17.0/examples/min-gpt/mingpt.ml), explicitly inspired by Karpathy. It includes causal attention, normalization, embeddings, training, sampling, and weight loading. This demonstrates source-level support for the required building blocks. It is not a local execution result.

Use that example as an OCaml API reference while translating the user's actual lesson. The example is not an exact port: it uses GELU instead of the lesson's ReLU, different bias/initialization choices, Adam instead of AdamW, a different data/training workflow, and fixed-length sampling. Its attention mask also assumes the configured sequence size. These differences must not be copied accidentally.

**Operations checked against a specific OCaml release**

The following interfaces were inspected at Torch v0.17.0, rather than inferred from the current README:

| Python requirement | Available OCaml operation or approach |
| --- | --- |
| Embeddings and linear projections | Layer.embeddings / Layer.linear; explicit Var_store parameters when matching initialization |
| Layer normalization | Layer.layer_norm |
| QK transpose and batched products | Tensor.transpose / Tensor.matmul |
| Causal mask | Tensor.tril / Tensor.masked_fill / Tensor.narrow |
| Attention probabilities | Tensor.softmax |
| ReLU and residual addition | Tensor.relu and tensor addition |
| Reshape, concatenate, slice | Tensor.view / Tensor.cat / Tensor.narrow / Tensor.select |
| Cross-entropy | Tensor.cross_entropy_for_logits |
| Dropout and evaluation mode | Tensor.dropout with an explicit is_training argument |
| Backpropagation and update | Tensor.backward and Optimizer operations |
| Sample next token | Tensor.multinomial |
| Python module parameter registration | Var_store and named sub-stores |
| AdamW | No high-level AdamW constructor found in the inspected release or current optimizer interface; adapt explicitly |

Sources: [layer interface](https://github.com/janestreet/torch/blob/v0.17.0/src/torch/layer.mli), [tensor interface](https://github.com/janestreet/torch/blob/v0.17.0/src/torch/tensor.mli), [generated tensor operations](https://github.com/janestreet/torch/blob/v0.17.0/src/wrapper/wrapper_generated_intf.ml), [optimizer interface](https://github.com/janestreet/torch/blob/v0.17.0/src/torch/optimizer.mli), [variable store](https://github.com/janestreet/torch/blob/v0.17.0/src/torch/var_store.mli).

There is no identified need to write a new attention kernel, tensor library, or gradient engine. The work is translating orchestration, parameter construction, and tensor calls.

**The actual adaptations**

1. **Parameter creation and lifetime.** Replace Python classes with OCaml records, closures, and functions. Allocate weights once during model construction, register them in Var_store, then reuse them on every forward call. Use distinct sub-store names for each layer.
2. **Initialization.** The inspected lesson initializes linear/embedding weights with standard deviation 0.02 and linear biases to zero. Torch's layer helpers use different defaults; match them explicitly. Preserve normalization's ones/zeros initialization. See [OCaml layer implementation](https://github.com/janestreet/torch/blob/v0.17.0/src/torch/layer.ml).
3. **AdamW.** For this dense, fully participating model, use Adam with its own weight decay disabled, compute gradients, then apply decoupled shrinkage to each participating parameter before the Adam update: parameter := parameter * (1 - learning_rate * weight_decay). Perform that mutation without gradient recording and compare one step with Python. Match the reference's betas, epsilon, and weight decay. Adam's ordinary weight_decay argument is not a substitute for AdamW. [PyTorch AdamW specification](https://docs.pytorch.org/docs/2.7/generated/torch.optim.AdamW.html)
4. **Mode and indexing.** Pass is_training explicitly. Crop the causal mask to the actual input length so a one-token starting prompt works; use narrow/select for Python slicing. Evaluate and generate without retaining gradient graphs. Ensure token IDs and targets have integer tensor type and share the model's device.
5. **Vocabulary mapping.** Match the lesson's sorted unique-character mapping, not the existing OCaml example's first-occurrence mapping. Check whether the selected corpus is ASCII; for non-ASCII input, decode Unicode code points for a faithful character port, or explicitly document byte tokenization as a deviation. OCaml strings index bytes. [OCaml String documentation](https://ocaml.org/manual/5.4/api/String.html)

These are bounded translation tasks. They are also the main reasons an API name replacement alone is insufficient.

**Environment decision and local observations**

A read-only check found an NVIDIA GeForce RTX 5070 Laptop GPU, with nvidia-smi reporting 12,231 MiB total memory, and a FedoraLinux-44 WSL distribution. The WSL shell found GCC/G++ and Python, but did not find opam, dune, or ocamlc on its PATH. The Windows shell also did not find those OCaml commands on its PATH. This does not establish that OCaml is absent elsewhere.

Start in an isolated Linux/WSL environment and prove a CPU forward/backward update first. The published [Torch v0.17.0 package](https://opam.ocaml.org/packages/torch/) and its [matching README](https://github.com/janestreet/torch/blob/v0.17.0/README.md) target LibTorch 2.1.x. That provides a consistent source version to investigate for CPU operation; installation is still untested on this machine.

For this laptop's GPU, investigate a newer matched binding/LibTorch build separately. RTX 50-series uses Blackwell, and [PyTorch 2.7 introduced Blackwell support with CUDA 12.8 builds](https://pytorch.org/blog/pytorch-2-7/). The [current Torch README](https://github.com/janestreet/torch) says its tip targets 2.7, but the [current manifest](https://github.com/janestreet/torch/blob/master/torch.opam) still constrains the optional opam LibTorch package to 2.3.x. The README describes using an external LibTorch directory, but this is not a verified installation recipe.

Do not assume an existing Python torch installation establishes compatible OCaml bindings. Limit the first setup attempt to a focused session of roughly 3–4 active hours, excluding unattended downloads/builds. If GPU configuration is the blocker, proceed with a reduced CPU model. If CPU setup itself remains blocked, try a reproducible Linux environment or a teammate's working installation before changing the whole model library.

OCANNL remains a possible alternative, but it changes the translation model and adds another framework's conventions. It is not the first choice for minimizing changes to this particular PyTorch lesson.

**Rebuilt objectives and effort budget**

| Objective | Definition of done | Total person-hours |
| --- | --- | --- |
| 1. Fix the reference and agree on the port | Choose the exact lesson revision; identify tensor shapes and the five model components; assign files | 2–4 |
| 2. Establish the Torch environment | Small forward/backward/update runs; preserve exact versions and commands | 3–8 |
| 3. Port character tokenizer and batching | Sorted IDs round-trip; 90/10 split and shifted targets match the lesson | 1–3 |
| 4. Port the model | Embeddings, attention, feed-forward blocks, normalization, residuals, logits; one tiny forward pass | 4–8 |
| 5. Port training and generation | Cross-entropy, AdamW adaptation, loss logging, validation, context cropping, sampling | 3–6 |
| 6. Verify and fix the integrated program | Fixed-batch loss falls, causal check passes, selected numerical behavior agrees with reference | 3–6 |
| 7. Prepare the course evidence and demo | Save/load weights plus vocabulary/config, runnable command, real sample output, short OCaml/Haskell explanation | 4–6 |
| **Total** | **Checked port with basic presentation/report material** | **20–41** |

Use **20–40 hours** as the rounded planning range. The first runnable training script can precede the full checked deliverable. Video watching and ML study beyond the short orientation are additional if the team does not yet understand the code; count shared learning per person. There is no sourced universal number of hours for a port—these estimates are judgments grounded in the inspected code and known differences.

Training is separate wall-clock time. Use a small configuration first: for example 2 layers, width 128, 4 heads, context 64, batch size 8. Keep the architecture the same and expose dimensions as configuration. After correctness, choose either that model or the lesson's larger settings based on actual throughput. Measure 100 steps after warmup, synchronizing GPU timing if applicable. Predict the next run from measured seconds per step and include evaluation overhead. No training duration was benchmarked during this research.

**A practical three-person schedule**

| Person | Owns | Immediate independent work |
| --- | --- | --- |
| A | Tokenizer and dataset module | Port the sorted character mapping, split, and shifted batches using ordinary OCaml |
| B | Model module | Translate the attention and block functions against the inspected interfaces |
| C | Setup and training executable | Establish Torch; port loss, update, evaluation, and generation; coordinate integration |

Agree on a small interface immediately: dataset yields integer input/target batches; model consumes a batch plus is_training and returns logits; trainer owns loss and updates. B can use synthetic tokens and C can use a tiny temporary model while A finishes batching. Share the environment once it works. Everyone contributes explanation and review, rather than leaving one teammate only with presentation work.

- **Session 1 / day 1:** Environment check, source walkthrough, tokenizer and initial model skeleton in parallel. End with a working numerical update.
- **Session 2 / day 2:** Integrate one complete model forward pass, training loss, and updates. End with a short training run.
- **Session 3 / day 3:** Fix the port differences, verify causality and optimizer behavior, and generate samples.
- **Session 4 / days 4–5:** Save a usable model, collect real results, write the mid-progress material, and prepare the explanation.

These are focused work sessions, not a claim that all three people need five full workdays. With classes and asynchronous availability, use one calendar week as the planning target. Keep the rest of the month available for learning and chosen extensions.

**Minimal verification worth doing**

- Encode/decode the corpus correctly; inspect one input/target pair.
- Confirm logits are batch × sequence × vocabulary and the loss is finite.
- Confirm weights change and repeated training on one batch lowers loss.
- Disable dropout; change a suffix and verify prefix logits are unchanged.
- Compare a tiny fixed-input attention calculation and one AdamW update with Python. Use the same explicit weights; matching RNG seeds alone does not establish parity across programs.
- Generate from a short prompt and then beyond the context window.
- Reload saved weights/vocabulary/config and compare evaluation logits.

These checks target likely porting errors. Exact sampled text or identical learning curves are not required to establish a correct port. Do not treat good-looking output alone as proof.

**BPE: a separate short extension**

The original GPT lesson does not require BPE. If the team also wants to port the supplied tokenizer lesson, add **approximately 4–8 person-hours** for basic byte-level BPE plus tests, assuming its algorithm is understood, and **1–3 hours** to connect it to the data path and a newly initialized model. Training that second model adds wall-clock time.

Reference [minBPE's basic implementation](https://github.com/karpathy/minbpe/blob/master/minbpe/basic.py) and [pair-counting/merge helpers](https://github.com/karpathy/minbpe/blob/master/minbpe/base.py). Implement pair counts, non-overlapping merges, merge-rank-based encoding, decoding, and a small persisted vocabulary. Match tie-breaking if testing token IDs against Python. Check empty input, repetitions, and UTF-8 round trips. Regex preprocessing, full GPT-4 token compatibility, and a fast production tokenizer need separate estimates.

A tokenizer checkpoint defines token meanings. Switching from characters to BPE requires rebuilding the model's input/output vocabulary and retraining; it cannot be substituted into trained character-model weights.

**Course deliverables**

Explain the implementation as an OCaml port of Karpathy's tutorial, with credit and applicable source notices. The team contribution is the translation, OCaml design choices, verification, and analysis.

Use three concrete PL concepts: functions/closures to replace model classes and compose layers; records/modules and signatures to organize model/configuration/data; and functional transformations alongside imperative optimizer state. Connect these to Haskell, including eager versus non-strict evaluation and ordinary mutation versus effectful interfaces. A functor is optional if it solves a real problem; it is not an implementation milestone.

For the immediate 2–3 page mid-progress report, include an actually executed character-tokenizer or tensor/gradient example, the language features demonstrated, one Haskell comparison, lessons learned, and the remaining model-port steps. No completed work should be claimed before it runs.

**Research limits**

This revision was based on the exact lesson source, a tagged Torch release's interfaces/implementations/example, current package/compatibility documentation, and read-only hardware/tool availability checks. No library was installed, no model was trained, and no implementation timing was measured. AGENTS.md and plan.md were not opened.
