# AGENTS.md: OCaml AI Safety Supervisor

## Project Overview
**Title:** Chronos-Interlock — Embedded Python AI Forecast with OCaml Invariant Verification  
**Target:** 5-minute presentation & technical report for Programming Languages course (Paradigms: Functional, Imperative, OOP).

---

## 1. Course & Presentation Context

### Syllabus Requirements
* **Language:** OCaml (investigation of a language not covered in depth).
* **Paradigms:** Functional-first, imperative, object-oriented (multi-paradigm).
* **Features & Design Choices:** Strong static typing, Hindley-Milner type inference, Algebraic Data Types (ADTs), exhaustive pattern matching, strict (call-by-value) evaluation, expressive module system (Functors), low-overhead C runtime / FFI.
* **Comparison:** Contrast against Haskell (pure & lazy), Python/C++ (imperative/OOP with runtime exceptions or uncontrolled mutation).
* **Deliverable:** 5-minute presentation + short technical report with code demonstrations.

### The 5-Minute Presentation Narrative
> *"AI models are probabilistic black boxes: they hallucinate, output NaNs, or predict impossible physical states. In safety-critical infrastructure (like power grids or medical systems), trusting raw Python AI output directly is dangerous.  
>  
> We built a **Real-Time Safety Supervisor** in OCaml that embeds a Python time-series model directly into its memory space via C-FFI. OCaml ingests live sensor telemetry, calls the AI forecaster, and uses compile-time proven invariants and exhaustive pattern matching to verify every prediction before it touches physical hardware."*

---

## 2. Paradigms & Language Comparison Matrix

| Feature / Dimension | OCaml | Haskell (Studied in Class) | Imperative / OOP (C++ / Python) |
| :--- | :--- | :--- | :--- |
| **Primary Paradigm** | Functional-first multi-paradigm | Pure functional | Imperative / Object-Oriented |
| **Evaluation Strategy** | **Strict (Call-by-value)** | **Lazy (Call-by-need)** | Strict (Call-by-value) |
| **Predictability** | High: No lazy thunk buildup or unexpected memory spikes; predictable latency | Latency jitter & space leaks if lazy evaluation isn't carefully controlled with `seq`/`$!` | High performance in C++, but manual memory or GC pauses; Python is slow |
| **State & Mutation** | Native imperative constructs (`ref`, `mutable`, `for`/`while`) alongside pure functions | Disallowed in pure code; isolated inside Monads (`IO`, `ST`, `State`) | Unconstrained mutation by default |
| **Type System** | Static, strong, Hindley-Milner inference, no `null` | Static, strong, Hindley-Milner inference, no `null` | Weak/Dynamic (Python) or Complex/Nominal (C++/Java) |
| **Polymorphism** | Parametric polymorphism + **Module System (Functors)** + Row polymorphism (Objects) | Parametric polymorphism + **Type Classes** | Dynamic dispatch (OOP inheritance) or C++ templates |
| **Systems & C-FFI** | Exceptional: Clean, simple runtime, zero-friction C/Python embedding | Complex FFI due to lazy evaluation and runtime thread management | Direct native (C++) or standard ctypes/C-API (Python) |

---

## 3. Interactive Lesson Plan: Haskell $\to$ OCaml

### Module 1: The Haskell-to-OCaml Rosetta Stone
* **Mental Shift:** Transitioning from Haskell's syntax and lazy evaluation to OCaml's strict, expressive syntax.
* **Key Syntax Comparisons:**
  * Haskell `f x y` vs OCaml `let f x y = ...`
  * Haskell `data TrafficLight = Red | Yellow | Green` vs OCaml `type traffic_light = Red | Yellow | Green`
  * Haskell `case x of ...` vs OCaml `match x with ...`
  * Haskell list `[1, 2, 3]` and cons `x : xs` vs OCaml `[1; 2; 3]` and cons `x :: xs` (semicolons separate elements!)
  * Haskell `let x = e in body` vs OCaml `let x = e in body`
* **Interactive Checkpoint:** Re-implement a pure recursive function and an ADT in OCaml syntax.

### Module 2: Algebraic Data Types (ADTs) & Exhaustive Verification
* Why pattern matching is OCaml's killer feature for domain modeling.
* Constructing our physical domain types:
  ```ocaml
  type telemetry = { timestamp : int; value : float }
  type safety_decision =
    | AcceptForecast of float
    | ClampToSafeLimit of float
    | TripEmergencyInterlock of string
  ```
* Compiler-enforced exhaustiveness: How OCaml prevents missing edge cases at compile time (warning/error on non-exhaustive match).

### Module 3: Modules and Signatures (OCaml's Superpower)
* Contrast OCaml's Module System (`struct` and `sig`) with Haskell's typeclasses.
* Defining clean boundaries: An `Ingestion` module, an `InvariantChecker` module, and a `Supervisor` module.
* Functors (Modules that take modules as parameters) — a unique PL concept to highlight for the presentation.

### Module 4: Pragmatic Interop — Foreign Function Interface (`pyml`)
* Why real-world systems use multi-language architectures.
* Linking CPython into OCaml without network/socket latency.
* Error handling: Converting untrusted Python exceptions into OCaml's `( 'a, 'b ) result` type (`Ok` / `Error`).

### Module 5: Imperative State & The Real-Time Dashboard
* Mixing functional core with imperative shell:
  * Using `ref` or `mutable` state for ring buffers (last 10 sensor ticks).
  * Driving an ANSI terminal dashboard with `Printf.printf` and terminal escape codes.
* Chaos Testing: Injecting corrupt bytes, out-of-bounds sensor spikes (120 Hz), and model hallucinations (`NaN`).

### Module 6: Presentation Preparation & Report
* 5-minute presentation script with time breakdowns (60s intro, 90s language features & comparison, 90s live demo, 60s conclusion).
* Drafting the short report with side-by-side code snippets highlighting OCaml's design decisions.

---

## 4. Technical Architecture

```
[Synthetic Generator]
        │ (Simulated Grid Frequency: ~60.0 Hz)
        ▼
[OCaml Ingestion & Parser] ──(Validates Packet Integrity)──► [Corrupted Packets Dropped]
        │ (Clean Float History)
        ▼
[pyml C-Bridge] 
        │ (In-Memory Interop)
        ▼
[Python AI Forecast] ──(Chronos-Bolt Time-Series Model)
        │
        ▼
[OCaml Safety Supervisor] ──(Exhaustive Pattern Match on Hard Invariants: Range, ΔRate, NaN)
        │
        ▼
[ANSI Terminal Display] ──(Real-Time Visual State: Telemetry, Prediction, Interlock Status)
```

---

## 5. Tooling & Environment Status

* **Host OS:** Windows (WinGet / PowerShell)
* **OCaml:** 5.5.1 via opam 2.6.1 (MinGW-w64 toolchain)
* **Build System:** Dune 3.24.2 (installed & operational)
* **Python Runtime:** Python 3.13.1 (PyTorch 2.13.0 installed)
