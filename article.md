# How OCaml packed training batches faster than Python

In a test with educational web pages, Python took 1.97 seconds to pack 3,000 batches. OCaml took 0.12 seconds. We checked every position in the finished batches. The two programs put the same numbers in the same places.

We measured this during a programming languages project. We trained a small language model in Python, then ported the training code to OCaml. We timed the job in pieces so we could see which parts changed when we switched languages.

## Why text needs packing

A language model practices predicting what comes next in a piece of text. Before training, we turn each document into a list of numbers. Each number stands for a *token*, such as a word, part of a word, or a punctuation mark. For example, a model can read “The dog” and predict “ran.”

The training program works with rows of equal length. In our project, a batch holds 16 rows. Each row supplies 256 tokens for the model to read and 256 answers for it to check. The answers come from the same row, shifted one position forward. That is why the packer fills 257 places in each row.

Documents have different lengths. Suppose a row has eight places left. The packer looks through about 1,000 documents and picks the longest one that fits. In the example below, it picks a five-token document first. The three-token document fills the rest.

![A row has eight open places. A five-token document fills the first five places. A three-token document fills the remaining three.](docs/images/packing-a-row.png)

*The numbers are example document lengths. Each square holds one token.*

If none of the documents fits, the packer uses the beginning of the shortest available document. It cuts that document at the end of the row. This fills each row without empty places, though the cut can leave part of a document unused.

## The work inside the packing loop

Every time the packer chooses a document, it checks the lengths in its list. It compares each length with the space left in the row. Even a short row can require several searches, and the training program needs a new batch for each step.

Our OCaml version stores the document tokens in arrays. An array holds items in numbered positions. The program checks the lengths in one pass and remembers the best fit and the shortest document. It copies the chosen tokens into a row that it uses again for the next example. The OCaml compiler turns that loop into instructions the processor can run.

The Python training loader checks document lengths in a Python loop. If no document fits, it scans the list again to find the shortest one. It also turns each chosen piece into a small Torch array before writing it into the row. In the separate packing test, we gave Python an equivalent loop with the same one-pass selection rule. That version also used the same token lists as OCaml.

We tested short stories from TinyStories and a selection of educational web pages from FineWeb-Edu. For each set, we used the middle time from five runs. We timed the packing work on the computer's main processor after we turned the documents into tokens. We checked all 3,000 batches from each set, including the model inputs and the shifted answers. [TinyStories paper](https://arxiv.org/abs/2305.07759) · [FineWeb-Edu dataset](https://huggingface.co/datasets/HuggingFaceFW/fineweb-edu)

![For 3,000 TinyStories batches, Python took 3.253 seconds and OCaml took 0.164 seconds. For FineWeb-Edu, Python took 1.971 seconds and OCaml took 0.116 seconds.](docs/images/packing-times.png)

*Packing the same token lists took about 20 times as long in Python on TinyStories and 17 times as long on FineWeb-Edu.*

## What happened during training

The training program also has to read the text, turn it into tokens, and send the batch to the graphics processor, or GPU. On FineWeb-Edu, turning text into tokens took about 2.9 milliseconds per step in both programs. They use the same library for that work. The whole batch preparation and transfer took 4.75 milliseconds in Python and 3.45 milliseconds in OCaml.

Both trainers use Torch to do the model's math on the GPU. While the GPU works on one batch, the computer can prepare the next one. Faster packing helps most when the GPU has to wait for a batch.

We compared the final 14,000 training steps after the laptop returned to wall power. Python processed about 151,000 tokens a second. OCaml processed about 102,000.

One difference showed up every fourth step. Our OCaml program schedules a memory cleanup on those steps so its Torch library can release references to temporary GPU data. Python's Torch library can reuse that memory when the program drops its last reference.

![In the last 14,000 FineWeb-Edu steps on wall power, Python took about 27 milliseconds per step in both groups. OCaml averaged 29 milliseconds on other steps and 73 milliseconds on every fourth step.](docs/images/training-step-times.png)

*These are whole-step times. The fourth-step group includes the scheduled OCaml memory cleanup.*

## Where we would use the faster packer

If a project prepares large amounts of text before training, the packer can do that work as a separate program. It can write finished rows to a file that a Python trainer reads later. The programs need to agree on the token numbers, row length, and packing rules. Keep the training and validation data in separate files so the model learns from one set and gets checked on the other.

Saving rows can help when a team runs several experiments on the same data. For example, you might train the same model twice with two settings. If both runs need the same rows in the same order, prepare them once and reuse the file. Time the file writes and reads too. They are part of the cost.

For a project that prepares batches during training, start by timing how long the GPU waits for its next batch. Then test the faster packer with the same documents and check the token positions. Keep the change if it saves time from reading the documents through the last training step.

## Code and measurements

- [OCaml packing loop](ocaml-nanochat/packing.ml) and [Python training loader](nanochat/nanochat/dataloader.py)
- [Isolated TinyStories packing results](ocaml-nanochat/bench/results/tinystories-packing.json) and [isolated FineWeb-Edu packing results](ocaml-nanochat/bench/results/fineweb-edu-packing.json)
- [Stage timings, repeated training runs, and power conditions](ocaml-nanochat/bench/results/README.md)
