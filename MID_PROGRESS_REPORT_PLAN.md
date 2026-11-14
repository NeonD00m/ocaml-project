# Mid-progress report plan: a small GPT in OCaml

Deliverable: a 2–3 page report for CSEN 171. This document is the preparation plan, not the report to submit. The implementation roadmap is in [OCAML_GPT_RESEARCH.md](OCAML_GPT_RESEARCH.md).

**Purpose and project framing**

Explain what the team has learned about OCaml through preparing to port Karpathy's small GPT tutorial. Give the reader one working OCaml example, connect it to programming-language concepts, and distinguish completed work from remaining implementation.

Suggested report title: **Exploring OCaml Through a Small GPT Language Model: Mid-Progress Report**. Add the three team members' names, course, and submission date.

Describe the project as a small decoder-only language model implemented in OCaml following Karpathy's tutorial, with a tensor/autodiff library providing numerical operations and gradients. The architecture, data pipeline, and training workflow are the team's port. Cite the tutorial and any adapted source code.

**Current evidence and the next task**

Research completed during planning identified the tutorial's model components, relevant OCaml Torch APIs, an existing OCaml min-GPT example, and dependency/version risks. No tokenizer execution, successful Torch installation, or trained model was established during that research. Update the report's progress claims using the team's actual code and runs at submission time.

The next task is to implement and execute a small character tokenizer. This gives the report a relevant working example without depending on the numerical library setup. The full transformer does not need to be complete for this assignment.

**Working example to prepare**

Implement a tokenizer for a short ASCII string, such as "hello world":

1. Collect and sort the distinct characters.
2. Assign each character a stable integer ID.
3. Encode text into a sequence of IDs.
4. Decode those IDs into the original text.
5. Verify that decoding the encoded input reproduces the input exactly.

Keep the example small and readable. Prefer a real excerpt of approximately 15–25 lines over a screenshot of an entire source file. Capture the actual command and terminal output after running it. The output should show the original text, encoded IDs, decoded text, and successful round-trip check. Include the filename and command in a caption or short explanation.

For this demonstration, state that the input is ASCII. OCaml string indexing operates on bytes; general Unicode character handling would require an explicit decoding policy. Unknown characters should either produce an explicit error or be documented as outside the example's fixed vocabulary.

Useful evidence to collect:

- The source file and exact build/run command.
- Actual output from the round trip.
- A short explanation of the encode/decode types, whether annotated or shown by the tooling.
- One sentence connecting token IDs to the eventual model's embedding lookup.

Do not invent sample output and label it as an executed result. If the tokenizer is not ready, finish this small example before finalizing the code-progress section.

**Report outline mapped to the assignment**

Aim for approximately 700–900 words of prose plus a compact code excerpt, output, and references. This is a layout estimate, not an additional course requirement; inspect the final document to keep it within 2–3 pages.

| Required section | Suggested space | Content to write |
| --- | --- | --- |
| Language overview and project | 90–120 words | Introduce OCaml, its functional-first approach, static typing and inference, and support for imperative and object-oriented programming. Explain the small-GPT port in one or two sentences. |
| PL concepts/features | 180–230 words | Explain the three selected concepts below with specific examples from the tokenizer or planned model structure. Label planned uses accordingly. |
| Connection to CSEN 171 | 90–120 words | Compare a concrete OCaml feature or code pattern with Haskell. Explain one meaningful similarity and one difference. |
| Code progress | 100–140 words plus code/output | Explain what the tokenizer does, show a short executed example, and state its limits. Mention backend investigation separately from verified installation. |
| What we learned | 90–120 words | Describe the team's actual observations from learning and running OCaml. Connect the observations to implementation choices. |
| Remaining work | 100–140 words | Summarize the next implementation milestones, team responsibilities, and the main setup uncertainty. |

**Three PL concepts to discuss**

1. **Higher-order functions and functional transformations.** Use the tokenizer's actual mapping or folding code to explain functions as values. Relate this to composing model layers later. For example, explain what a map transforms and what remains unchanged, rather than only naming List.map.
2. **Static typing and type inference.** Show the real types of the encode/decode functions. Explain how OCaml checks the distinction between strings, character values, integer IDs, and collections. Type correctness alone does not establish that a tokenizer round-trips or that a neural model learns; those require execution checks.
3. **Modules and signatures.** Explain how a Tokenizer module can expose encoding and decoding while hiding its vocabulary representation. Describe Dataset and Model as planned boundaries if they have not been implemented. An actual module interface excerpt is optional; a functor is not required for this report.

Controlled mutation can be mentioned briefly in the language overview or remaining work: optimizer state and training loops provide a later example of OCaml's imperative facilities. Object-oriented features can be identified as supported without forcing objects into the implementation.

**Connection to Haskell**

Use the team’s existing Haskell knowledge to explain the tokenizer's functional structure: both languages support higher-order functions, type inference, algebraic data types, and pattern matching. A small side-by-side map expression is enough if it helps the explanation.

Then discuss a concrete difference: OCaml evaluates ordinary function arguments eagerly, whereas Haskell has non-strict evaluation. Alternatively, compare OCaml's directly available mutable state with Haskell's use of interfaces such as IO or ST for mutable operations. Do not claim that either language's type system proves neural-network correctness or that eager evaluation guarantees performance.

If mentioning OCaml functors later, distinguish module-parameterizing functors from Haskell's Functor type class.

**What the team has learned: writing prompts**

Choose two or three observations the team can support with its own work:

- Which functional patterns transferred easily from Haskell, and which syntax or evaluation behavior required adjustment?
- How did the inferred function types or a compiler error help while implementing the tokenizer?
- Why can a simple character tokenizer support the first GPT implementation, with BPE as a separate extension?
- How does using a tensor library divide responsibility between the team's model code and library-provided numerical operations?
- What did checking the OCaml binding APIs reveal about porting PyTorch code, such as parameter registration, initialization, or AdamW support?

Write these as observations and explanations, not unsupported claims about features the team has not used.

**Remaining-work paragraph and team split**

Use the shortened porting roadmap rather than a month-long framework-development plan:

1. Establish a compatible Torch/LibTorch environment and run a forward/backward update.
2. Finish the corpus loader, character vocabulary, train/validation split, and shifted batches.
3. Port the tutorial's embeddings, masked attention, feed-forward blocks, normalization, and output projection.
4. Integrate training, validation, and generation; handle initialization and optimizer differences explicitly.
5. Verify the port, save a usable model, and prepare the final presentation and report.

BPE is an optional subsequent milestone. The project research estimates roughly 20–40 total team hours for the checked port and basic course materials under a successful setup; it is an estimate, not measured progress or a guaranteed completion time. Keep this report's schedule brief and revise it to match the team's actual availability.

| Team member | Report preparation | Implementation ownership |
| --- | --- | --- |
| A | Working tokenizer excerpt and captured output | Tokenizer and data batches |
| B | Language features and Haskell comparison | Transformer model |
| C | Overview, progress summary, remaining work, and document assembly | Environment and training/generation |

All three review the technical explanations and verify that the progress statements match the code. Assign actual names when preparing the submission.

**Page layout**

- Page 1: Overview, language features, and Haskell comparison.
- Page 2: Working example, output, explanation, and lessons learned.
- Page 3 if needed: Remaining work and references. If these fit on page 2, submit two pages.

Use a readable font, short paragraphs, and a tightly cropped terminal screenshot if using one. Code/output should remain legible in the exported document. Avoid a large cover page consuming the page allowance.

**References to use selectively**

- [Karpathy's GPT lesson source](https://github.com/karpathy/ng-video-lecture/blob/master/gpt.py): primary model reference and attribution.
- [Jane Street Torch's OCaml min-GPT example](https://github.com/janestreet/torch/blob/v0.17.0/examples/min-gpt/mingpt.ml): evidence of available OCaml API usage, not evidence that the team's program runs.
- [OCaml modules documentation](https://ocaml.org/docs/modules): modules and interfaces.
- [OCaml String documentation](https://ocaml.org/manual/5.4/api/String.html): byte-oriented strings and the ASCII example's scope.
- [Colah's neural networks and functional programming article](https://colah.github.io/posts/2015-09-NN-Types-FP/): optional context for function composition; distinguish its conceptual perspective from formal guarantees.

Use approximately 3–5 references that directly support the submitted text. Link or cite them where the relevant idea is discussed.

**Before submitting**

- [ ] All six assignment requirements are addressed.
- [ ] The report names OCaml and identifies its main paradigms.
- [ ] At least two or three PL concepts are explained through concrete uses.
- [ ] At least one comparison connects to CSEN 171 material.
- [ ] A small OCaml example has actually been run, with readable code/output evidence.
- [ ] Completed work is clearly distinguished from planned implementation.
- [ ] Lessons learned reflect the team's real experience.
- [ ] Remaining work and responsibilities are specific.
- [ ] Tutorials and adapted code are credited.
- [ ] Team names and submission date are filled in.
- [ ] The final exported document is readable and 2–3 pages long.
