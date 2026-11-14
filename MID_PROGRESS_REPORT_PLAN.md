# Mid-progress report plan: OCaml evaluation, types, and tail calls

Prepare a 2–3 page report for CSEN 171. Use this longer document as a teaching guide. Select the examples that best explain your team's progress.

The implementation plan is in [OCAML_GPT_RESEARCH.md](OCAML_GPT_RESEARCH.md). The project remains a port of Karpathy's small GPT tutorial to OCaml.

**Use the team's selected outline.**

Your team selected three language features. Explain evaluation strategy, nominal and structural typing, and tail-call elimination. Use Fibonacci for the main code demonstration.

The tokenizer and GPT model belong in remaining work until the team implements them. The assignment requires one small working example. That example can demonstrate a language feature before the model works.

The [Fibonacci comparison](comparisons/tail_calls/README.md) now includes working OCaml, Haskell, and Java programs. The [recorded results](comparisons/tail_calls/results/RESULTS.md) contain actual runs and memory measurements. The other examples in this guide remain proposed demonstrations.

The comparison passed 36 correctness checks and 12 invalid-input checks. Its 120 measured runs include Java stack-overflow outcomes. Every successful measured result matches an independent calculation. Review these programs before describing what the team learned from them.

| Assignment requirement | Planned content | Evidence to prepare |
| --- | --- | --- |
| Language overview | OCaml and its main programming paradigms | A short introduction |
| PL concepts and features | Evaluation, typing, and tail-call elimination | Definitions and small examples |
| Connection to class | OCaml evaluation compared with Haskell | A pair of expressions with explained behavior |
| Code progress | Fibonacci and recursive stack use | Source code, commands, and actual output |
| Lessons learned | What the team understands from this work | Observations from implementation and study |
| Remaining work | Character tokenizer and small GPT port | Tasks with clear completion conditions |

**First, describe the language and project.**

OCaml supports functional, imperative, and object-oriented programming. Functional programming builds computations from functions and values. Imperative programming uses operations that change state. Object-oriented programming groups behavior into objects.

OCaml checks types before execution. It can infer many types from the code. A programmer does not need to write every type annotation.

Our project uses OCaml to implement a small language model. A language model predicts the next token from earlier tokens. A token is one unit of text. The first version can use one character per token.

We plan to adapt [Karpathy's GPT tutorial](https://github.com/karpathy/ng-video-lecture/blob/master/gpt.py). Numerical libraries can provide tensor operations and automatic differentiation. A tensor is an array with one or more dimensions. Automatic differentiation computes gradients that training uses to change model weights.

The mid-progress report should focus on OCaml. Explain how the project gives your team opportunities to study the language. Credit the tutorial and any adapted code.

Suggested length: 80–110 words.

**Feature 1: explain when a function evaluates its arguments.**

OCaml ordinarily uses call-by-value. It evaluates argument expressions before the function uses their values. This behavior is also called strict evaluation.

Consider this example:

```ocaml
let first x y = x

(* Evaluating this expression raises Division_by_zero. *)
let example = first 7 (1 / 0)
```

The function returns its first argument. Its body does not need the second argument. However, OCaml evaluates the division while preparing the call.

Strict evaluation does not specify the order between arguments. OCaml does not guarantee that argument evaluation proceeds from left to right. The [OCaml language manual](https://ocaml.org/manual/5.4/expr.html) specifies this distinction.

Haskell has non-strict semantics. Its usual evaluation method is call-by-need, also called lazy evaluation. It delays a computation until the program needs its value.

```haskell
first x y = x

-- Evaluating this expression produces 7.
example = first 7 (1 `div` 0)
```

The Haskell function does not need its second argument. Therefore, this example can return 7 without evaluating the division. Cite the [Haskell language report](https://www.haskell.org/onlinereport/haskell2010/haskellch3.html) for non-strict semantics.

Use "call-by-need" in the report. "Call by read" is not the intended term.

Evaluation strategy and purity describe different properties. Evaluation strategy concerns when computations occur. Purity concerns whether a function depends on, or changes, observable state.

OCaml allows mutation, but many OCaml functions are pure. A pure function gives the same result for the same input. OCaml's support for mutation does not make every function unpredictable.

Use this feature for the required connection to Haskell. You can explain the comparison without building a second large program.

**Feature 2: explain nominal and structural typing.**

A type describes the values that an expression can produce or accept. A type checker rejects incompatible uses before the program runs.

Nominal typing uses the identity of a declared type. For example, these two variant declarations create distinct types:

```ocaml
type token_id = Token_id of int
type position = Position of int

let token_number (Token_id n) = n
```

Both types contain an integer. Their meanings differ. A token ID identifies a token. A position identifies a location in a sequence.

The expression `token_number (Token_id 3)` is valid. The expression `token_number (Position 3)` causes a type error. This distinction can prevent accidental exchanges between different kinds of integers.

Not every new type name creates a distinct type. A type alias gives another name to an existing type:

```ocaml
type token_alias = token_id
```

Here, `token_alias` and `token_id` refer to the same type. The [OCaml type definition reference](https://ocaml.org/manual/5.4/typedecl.html) distinguishes type declarations from type abbreviations.

Structural typing uses the structure that a value provides. OCaml object types describe available methods and their types.

```ocaml
let read_value x = x#value

let first_object = object
  method value = 3
end

let second_object = object
  method value = 4
  method label = "position"
end
```

The function can accept either object. Each object provides the required `value` method. They do not need a shared class declaration.

OCaml still checks these object types statically. Structural typing does not mean that type errors always wait until execution. See [Real World OCaml's object chapter](https://dev.realworldocaml.org/objects.html).

Prefer this precise report wording:

> OCaml combines nominal typing for ordinary variant and record declarations with structural typing for objects. Separate variant types can prevent accidental exchanges between values. Object types describe the methods that a function requires.

These examples explain a language feature. They do not require the GPT implementation to use objects.

**Feature 3: understand a stack frame before tail-call elimination.**

A function call can leave work unfinished. The runtime keeps information that lets the function continue after another call returns.

A stack frame holds information for one active call. The call stack holds these frames. Recursive calls can increase the number of active frames.

This example adds the integers from 1 through `n`. Assume that `n` is nonnegative.

```ocaml
let rec sum n =
  if n = 0 then 0
  else n + sum (n - 1)
```

For `sum 3`, the pending calculations have this shape:

```text
3 + sum 2
3 + (2 + sum 1)
3 + (2 + (1 + sum 0))
```

Each caller still needs to add a number. The recursive call is not the final operation. The program must return through the callers to finish those additions.

A tail call leaves no computation for the caller after the called function returns. Tail recursion means that recursive calls occur in this position.

```ocaml
let sum_tail n =
  let rec loop remaining total =
    if remaining = 0 then total
    else loop (remaining - 1) (total + remaining)
  in
  loop n 0
```

The parameter `total` is an accumulator. It holds the sum calculated so far. Each call calculates the next total before it calls `loop`.

```text
loop 3 0
loop 2 3
loop 1 5
loop 0 6
result: 6
```

The caller has no pending addition after the recursive call. OCaml can reuse the frame instead of adding another frame.

This compiler optimization is tail-call elimination, also called tail-call optimization. This loop uses constant call-stack space as `n` increases. Both sum versions still perform a number of additions proportional to `n`.

You write the suitable recursive structure. The compiler handles the stack optimization. It does not generally redesign every recursive algorithm for you.

See [OCaml's recursion guide](https://ocaml.org/docs/loops-recursion) and [Cornell's explanation of tail recursion](https://cs3110.github.io/textbook/chapters/basics/functions.html).

**Keep tail-call elimination separate from memoization.**

Memoization stores a completed result for reuse. A cache is the data structure that stores these results.

For example, a Fibonacci cache can contain the entry `10 -> 55`. A later request for `fib 10` can reuse 55. The program does not need to repeat that calculation.

Tail-call elimination stores no such answer table. Calling `sum_tail 100` twice still runs the loop twice. The optimization removes unnecessary stack frames within each execution.

| Technique | What changes | Main benefit | Main cost or limit |
| --- | --- | --- | --- |
| Tail-call elimination | A suitable call reuses or replaces the caller's frame | Less call-stack space | The call must have no pending work in its caller |
| Memoization | A cache stores results by input | Less repeated computation | The cache needs memory and lookup operations |

The two techniques can coexist. Neither technique replaces the other.

Memoization helps when a program repeats expensive computations with the same inputs. It can add overhead when inputs rarely repeat. A persistent cache also needs a policy for its size and lifetime.

Caching a result must preserve the intended behavior. For example, caching a function that reads a changing sensor can return an outdated value. A cache also skips side effects that a repeated call would otherwise perform.

OCaml can memoize suitable computations. [Cornell's memoization chapter](https://cs3110.github.io/textbook/chapters/ds/memoization.html) shows implementations with arrays and hash tables.

Haskell's laziness does not create a result cache for every function. Call-by-need shares the result of a particular delayed computation. Separately written calls with equal arguments do not automatically share a universal cache.

A delayed computation is often called a thunk. Reusing one thunk differs from storing answers for all inputs to a function. Haskell programs can build explicit memoization structures, as the [Haskell memoization guide](https://www.haskell.org/haskellwiki/Memoization) explains.

Do not connect tail-call elimination to OCaml's ability to mutate state. The optimization depends on the call's position. It does not require a proof that the function always returns the same answer.

**Understand the tradeoffs of tail recursion.**

Tail recursion can keep deep recursive loops from exhausting the call stack. It does not guarantee constant total memory. The function can still allocate lists, arrays, or other objects.

An accumulator can make the code harder to explain. Some algorithms need more extensive changes to become tail recursive. Those changes can introduce separate memory costs.

For example, a tree traversal may need an explicit list of unfinished branches. Removing recursive frames does not remove the need to remember those branches.

Tail-call elimination also removes some call history. A debugger cannot always show the full sequence of eliminated calls in a stack trace.

The benefit therefore concerns stack use and call overhead. It does not guarantee fewer arithmetic operations or faster execution for every program.

**Use Fibonacci to connect these ideas to the demonstration.**

Define `F(0) = 0` and `F(1) = 1`. Each later value is the sum of the previous two values.

A direct recursive implementation follows that definition:

```ocaml
(* Precondition: n >= 0. *)
let rec fib_naive n =
  if n < 2 then n
  else fib_naive (n - 1) + fib_naive (n - 2)
```

This implementation repeats work. For example, `fib_naive 5` requests both `fib_naive 4` and `fib_naive 3`. The calculation of `fib_naive 4` also requests `fib_naive 3`.

It also keeps unfinished additions on the stack. Neither recursive call is in tail position because the addition still needs the returned values.

Memoization addresses repeated work by saving answers. A basic memoized recursive version can still retain a growing chain of active calls.

A different Fibonacci algorithm carries only two consecutive values:

```ocaml
let fib_tail n =
  if n < 0 then invalid_arg "n must be nonnegative";
  let rec loop remaining a b =
    if remaining = 0 then a
    else loop (remaining - 1) b (a + b)
  in
  loop n 0 1
```

The parameters `a` and `b` hold consecutive Fibonacci values. The parameter `remaining` counts the steps left. Each step shifts `b` into `a` and calculates the next value.

```text
loop 5 0 1
loop 4 1 1
loop 3 1 2
loop 2 2 3
loop 1 3 5
loop 0 5 8
result: 5
```

This algorithm calculates each next value once. Tail-call elimination lets the loop reuse its call frame. These are two separate reasons for its efficiency.

The change in algorithm removes repeated Fibonacci calculations. The compiler optimization controls stack growth. Do not credit the entire speed improvement to tail-call elimination.

| Fibonacci implementation | Arithmetic operations for one new input | Call-stack growth | Stored results |
| --- | --- | --- | --- |
| Direct recursion | Exponential in `n` | Proportional to `n` | No result cache |
| Basic recursive memoization | Proportional to `n` | Can remain proportional to `n` | Up to a number of entries proportional to `n` |
| Two-value tail recursion | Proportional to `n` | Constant with tail-call elimination | Two current Fibonacci values |

These counts treat an arithmetic operation as one step. OCaml's built-in integers have a fixed size and can overflow. Exact large Fibonacci values need arbitrary-precision integers.

Arbitrary-precision integers need more storage as their values increase. Therefore, a fixed number of accumulators does not imply constant total memory for exact large values.

**Prepare a fair comparison with another language.**

Use two experiments. Each experiment should answer one clear question.

First, compare the direct and tail-recursive versions in OCaml. Use small inputs to check correctness. Explain that the two versions use different algorithms.

Second, compare the same accumulator algorithm in OCaml, Haskell, and Java. The implemented comparison uses strict Haskell accumulators. This prevents delayed arithmetic from becoming a separate source of memory growth.

The Java recursive version retains active calls and can exhaust its stack. The comparison includes an iterative Java version as a control. That version can also use constant call-stack space.

This comparison shows an implementation difference for recursive code. It does not establish that every OCaml program uses less memory than every Haskell or Java program.

For correctness, use inputs such as 0, 1, 2, 10, and 20. The expected results include `F(10) = 55` and `F(20) = 6765`. Record the actual results after execution.

For a large recursion-depth experiment, keep integer behavior comparable. One option is to compute Fibonacci values modulo 1,000,003 in both languages. Replace `a + b` with `(a + b) mod 1_000_003` in OCaml.

The corresponding Java expression is `(a + b) % 1_000_003L`. This change bounds the stored numbers. State clearly that this experiment computes a remainder, not the full Fibonacci value.

Do not run the direct recursive version with a huge input. Its repeated calculations can dominate the experiment.

Collect the following evidence:

1. Record each compiler or interpreter version.
2. Save the exact source code.
3. Record the command and input.
4. Capture the actual result or failure.
5. Explain which operation retains or removes a frame.
6. Record the measurement method if you report memory usage.

A recursion error alone does not measure a memory ratio. Elapsed time also does not measure memory use. Only claim a measured percentage when your evidence supports it.

The report can combine a screenshot with an analysis of stack growth. It does not need an invented memory benchmark.

**Write the code-progress section from actual evidence.**

Include a compact source excerpt from the Fibonacci demonstration. Include the command and actual output. Explain how the recursive call demonstrates tail position.

State any limits, such as nonnegative inputs and fixed-size integers. Explain whether the experiment uses exact small values or modular arithmetic.

Possible wording after a successful run:

> We implemented the same tail-recursive Fibonacci calculation in OCaml, Haskell, and Java. We used modular arithmetic to keep the stored values small. OCaml and strict Haskell completed ten million steps with approximately stable process memory. Java's recursive version overflowed its stack under the recorded settings. A Java loop completed the same large input.

This wording describes the recorded comparison. Include the Java stack setting and compiler versions beside the result. Attribute adapted code appropriately. Review the code as a team before claiming a shared understanding.

Suggested length: 100–150 words, plus compact code and output.

**Write lessons learned after the examples.**

Draft this section last, as the team proposed. Use the results to identify what the team actually understands.

Possible lessons include these distinctions:

- Strict evaluation determines when argument computations occur.
- Separate variant types can prevent exchanges between values with different meanings.
- Object types can express required methods without a shared class.
- Tail-call elimination reduces stack use.
- Memoization reduces repeated computation through stored results.
- Changing an algorithm can matter more than changing a language.

Select two or three lessons. Explain how your examples established them. Avoid presenting untested performance claims as lessons from execution.

Suggested length: 70–100 words.

**Describe the remaining tokenizer and GPT work.**

The report does not need a completed model. It does need a clear account of what remains.

| Task | What the team must do | Completion condition |
| --- | --- | --- |
| Character tokenizer | Map each character to an integer ID | Encoding and decoding reproduce a sample |
| Library setup | Install and exercise the numerical library | A small tensor computation and gradient calculation run |
| Training data | Create input sequences and next-character targets | A small batch contains the expected inputs and targets |
| Model port | Translate the tutorial's transformer computations | The model produces scores for possible next characters |
| Training | Use prediction errors to update model weights | Recorded training loss shows improvement |
| Validation | Measure prediction error on separate text | Recorded validation loss helps assess behavior beyond the training examples |
| Generation | Repeatedly sample a predicted next character | The program generates and decodes a sequence |
| Presentation and report | Explain the OCaml design and demonstrate the program | A repeatable demonstration and accurate final materials |

The tokenizer supplies the model's input representation. It does not learn grammar or generate text. The model learns relationships between the tokens during training.

For the text "hello", an input can be "hell" and its target can be "ello". Each target character follows the corresponding input character.

The transformer must prevent a position from using future target characters. Causal masking enforces this restriction. Keep the tutorial's computation structure during the first port.

Byte-pair encoding is an optional tokenizer extension. The character tokenizer is enough for the first model. The existing project estimate assumes that the numerical library setup succeeds.

Suggested length: 90–130 words. Describe only the tasks that remain at submission time.

**Divide the report preparation among three people.**

| Person | Responsibility | Deliverable |
| --- | --- | --- |
| A | Implement and run the Fibonacci examples | Source, commands, versions, and actual output |
| B | Explain evaluation and typing | Checked explanations, small examples, and the Haskell comparison |
| C | Assemble the report | Overview, progress status, remaining work, citations, and page layout |

Each member should review the tail-call explanation. Write the lessons together after discussing the results.

Aim for approximately 700–900 words of prose, plus compact code and references. The assignment's 2–3 page limit controls the final layout. This teaching guide is longer than the submission.

Use a short title, team names, course, and date. Keep code and screenshots readable. Inspect the exported report before submission.

**Check the report before submission.**

- [ ] Address all six assignment requirements.
- [ ] Explain the three selected PL features.
- [ ] Use "call-by-need" for the Haskell comparison.
- [ ] Separate evaluation strategy from purity.
- [ ] Distinguish nominal declarations from type aliases.
- [ ] Explain the pending work that prevents a tail call.
- [ ] Distinguish memoization from tail-call elimination.
- [ ] Distinguish an algorithm improvement from a compiler optimization.
- [ ] Include a working OCaml example and actual output.
- [ ] State the experiment's input and integer limits.
- [ ] Support any performance claims with measurements or explicit complexity analysis.
- [ ] Keep planned tokenizer and model work separate from completed work.
- [ ] Credit tutorials, documentation, and adapted code.
- [ ] Check that the final document has 2–3 readable pages.

This guide follows the [requested STE writing skill](https://github.com/danyuchn/asd-ste100-skill/blob/master/SKILL.md). It uses short sentences and defined technical terms. It does not claim certified ASD-STE100 dictionary compliance.
