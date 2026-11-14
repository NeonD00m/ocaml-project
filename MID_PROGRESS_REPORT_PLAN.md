# Mid-progress report plan: learn the concepts, then write the report

Prepare a 2–3 page report for CSEN 171. Use this longer document as a teaching guide. Select the most useful explanations for your final report.

The implementation plan is in [OCAML_GPT_RESEARCH.md](OCAML_GPT_RESEARCH.md). This guide explains the report requirements and the work that supports them.

**Start with the purpose of the report.**

A mid-progress report explains your current understanding and your next steps. The assignment asks for one small working example. You can meet that requirement before you finish the language model.

Your reader should understand four things. Your team chose OCaml. Your team can explain several language features. Your team can show a small program that runs. Your team knows what work remains.

Separate research from execution. Reading a library's documentation establishes what the library offers. Running your own program establishes what your team can demonstrate.

Our project research examined the tutorial, OCaml library interfaces, and an existing OCaml model example. That research did not establish a successful tokenizer run or model training run. Add execution results when the team collects them.

**Understand the project before you describe it.**

A language model predicts the next token from earlier tokens. A token is one unit of text. In our first implementation, each token represents one character.

For example, the model can receive the characters in "hell". It assigns probabilities to possible next characters. After training on suitable text, it may assign a high probability to "o".

A probability describes how likely the model considers an outcome. It does not guarantee the next character. During generation, the program selects a character from the predicted probabilities. The program adds that character to the text and repeats the process.

Training changes the model's weights. Weights are numerical values that control the model's predictions. The training program compares predictions with known next characters. It then changes the weights to reduce prediction error.

We plan to port Karpathy's GPT tutorial to OCaml. A port expresses an existing program in another language. Our team will write the model structure, text preparation, and training workflow in OCaml.

A numerical library will supply tensor operations and automatic differentiation. A tensor is an array of numbers with one or more dimensions. Automatic differentiation computes gradients from the model's operations. Gradients describe how small weight changes affect the prediction error.

This division of work lets the team study OCaml while using existing numerical tools. Credit [Karpathy's tutorial](https://github.com/karpathy/ng-video-lecture/blob/master/gpt.py) and any source code you adapt.

Possible project wording:

> We study OCaml through a port of Karpathy's small GPT tutorial. Our first milestone is a character tokenizer. We plan to use Torch bindings for numerical operations and automatic differentiation.

Use this wording only while it matches your progress. Replace the milestone sentence after the tokenizer runs.

**Prepare a small working example first.**

Build a character tokenizer. A tokenizer converts text into token IDs. A token ID is an integer that identifies a token. The model uses these integers to select numerical representations of characters.

The tokenizer does not learn grammar or predict text. It establishes a consistent mapping between characters and integers. The language model learns relationships between those tokens later.

Use "hello" for the first example. This short input makes every step easy to inspect.

**Step 1: Build the vocabulary.**

A vocabulary contains the distinct tokens that the tokenizer recognizes. The input "hello" contains four distinct characters: "h", "e", "l", and "o". The character "l" occurs twice, but it needs only one ID.

Sort the distinct characters. Assign IDs from zero.

| Character | Token ID |
| --- | --- |
| e | 0 |
| h | 1 |
| l | 2 |
| o | 3 |

Sorting makes the assignment repeatable for the same vocabulary. Keep this mapping unchanged while you use the tokenizer. An ID identifies a character, not its importance or meaning.

**Step 2: Encode the text.**

Encoding replaces each character with its token ID. Preserve the original character order.

| Position | Input character | Token ID |
| --- | --- | --- |
| 1 | h | 1 |
| 2 | e | 0 |
| 3 | l | 2 |
| 4 | l | 2 |
| 5 | o | 3 |

For this mapping, the expected encoding of "hello" is `[1; 0; 2; 2; 3]`. This is a worked example, not a recorded program result.

OCaml uses semicolons between list elements. The semicolons belong to the code syntax.

**Step 3: Decode the IDs.**

Decoding replaces each ID with its character. For example, ID 1 becomes "h", and ID 0 becomes "e". Join the resulting characters in order. The decoded text should be "hello".

**Step 4: Check the round trip.**

A round trip encodes text and then decodes the result. The result should equal the original text:

```ocaml
decode (encode "hello") = "hello"
```

This expression states the property to check. It does not establish that the functions already exist or that the check passed.

Also check an empty input and repeated characters. For this vocabulary, "llll" should encode as four copies of ID 2.

**Step 5: Define what happens with unknown input.**

The vocabulary above does not contain "p". Encoding "help" therefore needs an explicit response.

For this small example, report an error for an unknown character. Explain that behavior in the report. Do not silently assign a different character's ID.

Use ASCII text for the first demonstration. ASCII includes basic English letters, digits, and punctuation. Each ASCII character occupies one byte in an OCaml string.

A byte stores eight bits. OCaml indexes strings by byte position. Some Unicode characters, including many emoji, occupy several bytes. State the ASCII limit so the example does not imply general Unicode character support. See the [OCaml String documentation](https://ocaml.org/manual/5.4/api/String.html).

**Step 6: Run the program and collect evidence.**

1. Save the tokenizer source file.
2. Build the program with the team's OCaml tools.
3. Run the program.
4. Record the exact build and run commands.
5. Capture the actual terminal output.
6. Check the original text against the decoded text.

Include the input, token IDs, decoded text, and round-trip result in the output. Preserve the real output for the report.

Use approximately 15–25 lines of relevant code in the report. Include a short explanation of the code. Add a readable output excerpt or a tightly cropped screenshot.

The tokenizer example is complete when it runs and passes its stated checks. A code listing alone does not demonstrate execution.

**Use the example to teach three OCaml features.**

A feature section should explain an idea, illustrate it, and connect it to the project. Naming a feature does not explain what the reader gains from it.

The snippets below explain possible designs. They do not represent recorded runs of the team's tokenizer. Use your actual implementation and output in the submitted report.

**Feature 1: Higher-order functions.**

A function accepts inputs and produces a result. A higher-order function accepts another function or returns a function.

OCaml's `List.map` accepts a function and a list. It applies that function to each list element. It returns a new list in the same order.

Consider this small example:

```ocaml
let add_one x = x + 1
let result = List.map add_one [1; 2; 3]
```

The function `add_one` receives one integer. It returns that integer plus one. The expected value of `result` is `[2; 3; 4]`.

The same pattern can encode characters. First define a function that maps one character to one token ID:

```ocaml
let id_of_char = function
  | 'e' -> 0
  | 'h' -> 1
  | 'l' -> 2
  | 'o' -> 3
  | _ -> invalid_arg "Unknown character"
```

Single quotes mark a character, such as `'h'`. Double quotes mark a string, such as `"hello"`. Each branch specifies the result for one character. The final branch raises an error for other characters.

This syntax uses pattern matching. Pattern matching selects a branch from the input's value or structure. You can mention it as a supporting feature.

Next, apply the function to a list of characters:

```ocaml
List.map id_of_char ['h'; 'e'; 'l'; 'l'; 'o']
```

The expected result is `[1; 0; 2; 2; 3]`. The mapping function describes one conversion. `List.map` applies that conversion throughout the list.

For the report, explain how your actual encoder performs this transformation. Later, the model can also combine smaller functions into a larger computation. See [OCaml's higher-order function guide](https://ocaml.org/docs/higher-order-functions).

**Feature 2: Static typing and type inference.**

A type describes the kind of value an expression represents. Examples include `int`, `char`, and `string`.

Static typing checks whether program operations use compatible types before execution. Type inference means the compiler determines many types without explicit annotations. The compiler translates and checks the source program.

In the earlier example, integer addition requires an integer input. OCaml can therefore infer this type:

```ocaml
val add_one : int -> int
```

Read the arrow as "takes an input and returns a result". This function takes an integer and returns an integer.

The proposed character conversion has this type:

```ocaml
val id_of_char : char -> int
```

It takes a character and returns an integer. For a tokenizer with a fixed vocabulary, the complete functions could have these types:

```ocaml
val encode : string -> int list
val decode : int list -> string
```

The first function converts text into a list of integers. The second function converts a list of integers into text.

An expression such as `add_one "hello"` uses incompatible types. The compiler rejects that expression. However, an encoder could return the wrong integer IDs and still satisfy its declared type.

The type check establishes compatible kinds of values. The round-trip check tests the tokenizer's behavior. Explain both kinds of checks in the report. See [OCaml's values and functions guide](https://ocaml.org/docs/values-and-functions).

**Feature 3: Modules and signatures.**

A module groups related definitions. Those definitions can include types and functions. A signature describes the definitions that other code can access.

For example, a Tokenizer module can contain the vocabulary and conversion functions. Other parts of the program need encoding and decoding. They do not need to manage every internal table.

The earlier teaching example fixes the vocabulary inside its functions. A more general design passes a vocabulary value explicitly. This proposed signature describes that design:

```ocaml
module type TOKENIZER = sig
  type t
  val create : string -> t
  val encode : t -> string -> int list
  val decode : t -> int list -> string
end
```

The name `t` represents the tokenizer's type. The signature does not reveal its internal representation. That makes `t` an abstract type at this interface.

The `create` function builds a tokenizer from source text. For `encode`, provide the tokenizer and then the input string. The result is a list of token IDs.

The signature describes an interface. It does not implement those functions. The team must still write the implementation.

This boundary gives each teammate a defined responsibility. Dataset code can request token IDs through the interface. Model code can consume those IDs.

For the report, explain one module boundary and why it helps. Mark Dataset and Model as planned modules if they do not exist yet. See [OCaml's module guide](https://ocaml.org/docs/modules).

**Connect these ideas to Haskell.**

Choose a comparison that your reader can follow through a small example. Explain both the shared idea and the syntax.

These expressions apply the same transformation:

| Language | Expression | Expected result |
| --- | --- | --- |
| Haskell | `map (+1) [1, 2, 3]` | `[2, 3, 4]` |
| OCaml | `List.map (fun x -> x + 1) [1; 2; 3]` | `[2; 3; 4]` |

The OCaml expression `fun x -> x + 1` defines an unnamed function. Both examples pass a function to a mapping operation. This explains higher-order functions through familiar code.

Then explain a difference in evaluation. Evaluation is the process of computing an expression's value. OCaml evaluates ordinary function arguments before the function body uses them. Haskell uses non-strict evaluation, so a function can ignore an argument without evaluating it.

For example, consider a function that returns its first argument and ignores its second. Give it 7 and a division-by-zero expression. OCaml evaluates the division and raises an exception. Haskell can return 7 without evaluating the ignored expression.

Present this as an explanation of evaluation behavior. Capture actual results if you include it as an executed demonstration. Eager evaluation does not guarantee faster execution or predictable training time.

You can instead compare mutable state if that fits your code better. Mutable state is data that a program can change. OCaml permits direct mutation through references and mutable fields. Haskell commonly uses interfaces such as IO or ST for mutable operations.

Choose one main difference for the short report. Keep the explanation connected to code the reader can understand.

**Now assemble the six required report sections.**

Start each section with the idea the reader needs. Then provide an example or evidence. Explain how that evidence relates to your project.

| Assignment requirement | What the reader should understand |
| --- | --- |
| Language overview | What OCaml is and which programming styles it supports |
| PL concepts or features | How at least two or three features work |
| Connection to class | How an OCaml feature relates to a language or concept from CSEN 171 |
| Code progress | What the team implemented and actually ran |
| Lessons learned | What the team understood through its work |
| Remaining work | Which tasks remain and what each task will accomplish |

**Write the language overview.**

A programming paradigm is a way to organize programs and computation. OCaml supports several paradigms.

| Paradigm | Meaning | Possible project use |
| --- | --- | --- |
| Functional | Express computations through functions and values | Convert characters to IDs and compose model operations |
| Imperative | Describe steps that can change program state | Update model weights and maintain training counters |
| Object-oriented | Organize behavior and state through objects | A supported language feature that this project may not use |

Describe OCaml as functional-first. Explain that it also supports imperative and object-oriented programming. Mention static typing and type inference. Then state how the project uses OCaml.

Suggested length: 90–120 words. Keep the detailed feature explanations for the next section.

**Write the feature section.**

Select the three explanations above. For each feature, include its meaning, one example, and its role in the project.

Use the tokenizer's actual functions when possible. Describe an unimplemented module design as planned work. Keep type guarantees separate from behavioral checks.

Suggested length: 180–230 words. You can place the main code excerpt in the code-progress section and refer to it here.

**Write the class connection.**

Use the mapping example or another small Haskell comparison. Explain what stays conceptually similar. Then explain the evaluation or mutation difference.

Suggested length: 90–120 words. Avoid a long language comparison table that leaves no space for your code.

**Write the code-progress section.**

State what the program currently does. Give its input and output types. Include the actual code excerpt and recorded output.

Then explain the result. A successful round trip demonstrates that encoding and decoding preserve the tested text. It does not demonstrate model training.

State the example's limits, including its ASCII input and unknown-character behavior. Report library research separately from a successful library installation.

Suggested length: 100–140 words, plus code and output. Add the source filename and run command in a short caption.

**Write the lessons-learned section.**

A lesson explains a change in your understanding. A task list only records actions. Connect an action to what it taught you.

For example, after a successful tokenizer run, you could write:

> We represented text as integer token IDs. The round-trip check showed that our encoder and decoder preserved the test input. This clarified the tokenizer's role before model training.

Use that example only if the team actually completed the described check. Add a specific observation about functions, types, modules, or Haskell.

Other useful observations include a compiler error you understood or a library difference you identified. Explain why each observation affects the implementation.

Suggested length: 90–120 words.

**Write the remaining-work section.**

Explain each next task through its purpose. Avoid an unexplained list of model component names.

| Next task | What the task means | Evidence that it is complete |
| --- | --- | --- |
| Establish Torch | Connect OCaml code to the numerical library | A small calculation produces gradients and updates weights |
| Prepare text batches | Group token sequences into training examples | Inputs and expected next tokens align |
| Port the transformer | Translate the tutorial's model computations | The model returns scores for possible next tokens |
| Add training and generation | Update weights, then produce text from predictions | Training loss decreases and generation produces output |
| Check and present the result | Inspect behavior and prepare a repeatable demonstration | Recorded checks, saved weights, and a clear explanation |

A batch is a group of examples that the program processes together. Each input position needs the character that follows it as its target.

For "hello", the input characters can be `['h'; 'e'; 'l'; 'l']`. The target characters are `['e'; 'l'; 'l'; 'o']`. The model learns to predict each target from the input prefix available at that position.

Loss is a numerical measure of prediction error. Training tries to reduce this value. Validation measures loss on separate text that does not supply training updates. This helps the team assess performance beyond the training examples.

BPE, or byte-pair encoding, is an optional tokenizer extension. It combines frequent adjacent byte sequences into larger tokens. The first character model can work without it.

The project plan estimates about 20–40 total team hours for the checked port and basic course materials. That estimate assumes successful library setup. It is not a measured completion time.

Suggested length: 100–140 words. Select the milestones that remain at submission time.

**Divide the preparation work among three people.**

| Person | Report responsibility | Evidence to collect |
| --- | --- | --- |
| A | Implement and explain the tokenizer | Source excerpt, run command, and actual output |
| B | Explain the language features and Haskell comparison | Short examples with accurate type and behavior explanations |
| C | Assemble the overview, progress, and remaining work | Current task status, references, and the final page layout |

Replace these labels with team members' names. Ask every member to read the complete report. Check that every progress claim matches the team's work.

**Fit the report into 2–3 pages.**

Aim for approximately 700–900 words of prose, plus compact code, output, and references. This is a planning estimate. The assignment's page limit controls the final layout.

- Page 1 can contain the overview, features, and Haskell comparison.
- Page 2 can contain the working example and lessons learned.
- Page 3 can contain remaining work and references, if needed.

The report can use two pages if all content remains readable. Avoid a separate cover page. Add the title, names, course, and date above the report text.

Suggested title: **Exploring OCaml Through a Small GPT Language Model: Mid-Progress Report**.

Use readable code and screenshots. Inspect the exported document before submission. Reduce repetition before reducing the font size.

**Use references that support the explanation.**

Use about three to five relevant references in the submitted report. Place each citation near the claim it supports.

- Cite [Karpathy's GPT source](https://github.com/karpathy/ng-video-lecture/blob/master/gpt.py) for the model tutorial and adapted code.
- Cite [OCaml's function guide](https://ocaml.org/docs/higher-order-functions) for higher-order functions.
- Cite [OCaml's module guide](https://ocaml.org/docs/modules) for modules and signatures.
- Cite [OCaml's String reference](https://ocaml.org/manual/5.4/api/String.html) for byte-oriented string behavior.
- Cite the [Haskell report](https://www.haskell.org/onlinereport/haskell2010/haskellch3.html) for non-strict evaluation.
- Cite the [OCaml min-GPT example](https://github.com/janestreet/torch/blob/v0.17.0/examples/min-gpt/mingpt.ml) when discussing existing library examples.

The existing OCaml example shows possible API use. It does not establish that your team's program runs.

**Check the report before submission.**

- [ ] Explain all six assignment requirements.
- [ ] Identify OCaml and its main paradigms.
- [ ] Explain at least two or three PL features through examples.
- [ ] Include a clear connection to CSEN 171.
- [ ] Run the small OCaml example.
- [ ] Include real code and output evidence.
- [ ] State the example's input limits.
- [ ] Separate completed work from planned work.
- [ ] Describe lessons from the team's actual experience.
- [ ] Explain the purpose of each remaining task.
- [ ] Credit tutorials and adapted code.
- [ ] Add the team names and submission date.
- [ ] Check that the exported document contains 2–3 readable pages.

This guide follows the plain-language approach in the [requested STE writing skill](https://github.com/danyuchn/asd-ste100-skill/blob/master/SKILL.md). It uses short sentences and defined technical terms. It does not claim certified ASD-STE100 dictionary compliance.
