### What You Are Actually Programming

Instead of running two separate processes talking over local network sockets, `pyml` links the Python C-runtime directly into your compiled OCaml binary. OCaml is the master process; it boots Python into its own memory space, passes raw data directly across memory, and calls Python functions as if they were native libraries.

The loop executes five explicit stages:

```
[Synthetic Generator] 
        │ (Raw Byte / Struct Stream)
        ▼
[OCaml Ingestion & Parser] ──(Validates Packet Integrity)──► [Drop / Safe Mode if Corrupted]
        │ (Clean Float History)
        ▼
[pyml C-Bridge] 
        │ (Direct Memory Transfer)
        ▼
[Python AI Forecast] ──(Pretrained Model Infers Next Step)
        │
        ▼
[OCaml Safety Supervisor] ──(Pattern Matches Predictions Against Hard Physical Invariants)
        │
        ▼
[ANSI Terminal Display] ──(Visualizes Sensor Line, Forecast, and Interlock State)

```

---

### Step 1: The Python Service (`forecast_service.py`)

Keep the Python script completely stateless and under 30 lines. It will load a pretrained time-series model on startup and expose a single inference function.

* **Recommended Pretrained Model:** Use Amazon's **Chronos-Bolt** (`amazon/chronos-bolt-tiny` from Hugging Face). It is an open-weights time-series foundation model (~9M parameters) that runs zero-shot inference on CPU in under 10 milliseconds with no training required. If you want zero external model downloads, use a 3-parameter exponential smoothing model from `statsmodels`.
* **The Code Structure:**

```python
import numpy as np
import torch
from chronos import ChronosBoltPipeline

# Load tiny pretrained time-series transformer (cached locally)
pipeline = ChronosBoltPipeline.from_pretrained(
    "amazon/chronos-bolt-tiny",
    device_map="cpu",
    torch_dtype=torch.float32,
)

def predict_next(history_list: list[float]) -> float:
    """Takes a list of floats from OCaml, returns the 1-step-ahead forecast."""
    context = torch.tensor([history_list])
    # Forecast 1 step into the future
    forecast = pipeline.predict(context, prediction_length=1)
    # Return the median prediction
    return float(np.median(forecast[0].numpy()))

```

---

### Step 2: The Data & Anomaly Stream

To align with smart grid telemetry (or medical vitals) and satisfy quant safety concerns, simulate an event stream representing a physical invariant (e.g., **Grid Voltage / Frequency** around 60.0 Hz with nominal boundaries of 59.5 Hz to 60.5 Hz, or **Patient Glucose** in mg/dL).

Your OCaml synthetic generator produces 100 timesteps of normal sinusoidal wave data, but intentionally injects anomalies:

1. **Corrupted Packets:** Malformed bytes, negative timestamps, or checksum mismatches.
2. **Sensor Spikes:** Sudden single-tick leaps to 120.0 Hz (impossible hardware glitch).
3. **Model Hallucinations:** Even if the input is normal, mock the model outputting a negative number or `NaN` to test how OCaml reacts.

---

### Step 3: The OCaml Orchestrator (`main.ml`)

This is where you showcase OCaml's strengths: Algebraic Data Types (ADTs) and exhaustive pattern matching.

```ocaml
open Pyops

(* Explicit Domain Types *)
type telemetry = {
  timestamp : int;
  value : float;
}

type safety_decision =
  | AcceptForecast of float
  | ClampToSafeLimit of float
  | TripEmergencyInterlock of string

(* 1. Initialize embedded Python *)
let () = Py.initialize ()

(* 2. Load the python module *)
let py_module = Py.Import.import_module "forecast_service"
let py_predict_fn = Py.Module.get py_module "predict_next"

(* 3. Function to call Python via pyml *)
let query_ai_model (history : float list) : (float, string) result =
  try
    let py_list = Py.List.of_list_map Py.Float.of_float history in
    let py_res = Py.Callable.to_function py_predict_fn [| py_list |] in
    Ok (Py.Float.to_float py_res)
  with Py.E (err_type, err_val) ->
    Error (Printf.sprintf "Python runtime exception: %s" 
             (Py.Object.to_string err_val))

(* 4. OCaml Invariant Checking (The Supervisor) *)
let verify_prediction ~current ~predicted =
  if Float.is_nan predicted then
    TripEmergencyInterlock "AI returned NaN payload"
  else if predicted < 0.0 || predicted > 100.0 then
    TripEmergencyInterlock (Printf.sprintf "Predicted value %.2f out of physical bounds" predicted)
  else if Float.abs (predicted -. current) > 15.0 then
    ClampToSafeLimit (if predicted > current then current +. 5.0 else current -. 5.0)
  else
    AcceptForecast predicted

```

---

### Presentation Display: Terminal vs. UI

For a CS class, **a styled ANSI Terminal dashboard is significantly better than a web browser UI**. A web frontend distracts the audience with HTML/CSS questions, whereas a dynamic terminal demonstrates native compiled systems execution.

Use a terminal refresh loop (clearing the screen every 200ms using ANSI escape codes `\027[2J`) showing three structured panels:

```text
======================= OCAML SAFETY SUPERVISOR =======================
Engine: OCaml 5.x Native Binary  |  Inference Bridge: pyml -> Chronos-Bolt (CPU)
Current Mode: SUPERVISED REAL-TIME CONTROL
-----------------------------------------------------------------------
Telemetry Stream (Last 10 Ticks):
  59.98Hz ── 60.01Hz ── 59.95Hz ── 60.04Hz ── [CORRUPTED BYTE REJECTED] ── 60.02Hz

AI Prediction from Python:
  Predicted Next:  74.30 Hz  [!! ANOMALOUS TRANSIENT DETECTED !!]

OCaml Invariant Verifier:
  [X] Range Check:            FAILED (Max allowable: 61.00 Hz)
  [X] Rate of Change Check:   FAILED (Exceeds 2.0 Hz/tick threshold)
  --> ACTION: TRIP_EMERGENCY_INTERLOCK
  --> SYSTEM FALLBACK: Clamping to 60.00 Hz nominal grid reference.
-----------------------------------------------------------------------
Packets Ingested: 1,420 | Interlocks Fired: 3 | Zero Process Crashes
=======================================================================

```

---

### Tooling Stack

| Layer | Recommended Tool | Why It Fits |
| --- | --- | --- |
| **OCaml Build System** | `dune` | Standard build tool across industry and Jane Street. |
| **OCaml Ecosystem** | `opam` + `pyml` + `base` | `pyml` links CPython without socket friction; `base` provides standard Jane Street data structures. |
| **Python Environment** | `uv` (or `venv`) + `Python 3.11/3.12` | `pyml` binds to whatever local Python dynamic library `libpython3` is installed. |
| **AI Inference** | `chronos` (Hugging Face) or `statsmodels` | `chronos-bolt-tiny` provides a real transformer model out-of-the-box. |
| **Terminal Rendering** | Native ANSI escape codes (`Printf.printf`) | Zero extra library bloat; predictable cross-platform behavior. |

---

### Immediate Implementation Checklist

1. **Set Up the Python Virtual Environment:**
```bash
python3 -m venv .venv
source .venv/bin/activate
pip install git+https://github.com/amazon-science/chronos-forecasting.git torch

```


2. **Verify Python Standalone Inference:**
Create `forecast_service.py` with the 20-line Chronos snippet above. Run `python3 -c "import forecast_service; print(forecast_service.predict_next([59.9, 60.1, 60.0]))"` to verify weights cache locally and return a float.
3. **Install OCaml Dependencies:**
```bash
opam update
opam install dune pyml base

```


4. **Create the `dune` Configuration:**
Inside your project directory, configure the executable build rule:
```lisp
(executable
 (name main)
 (libraries pyml base))

```


5. **Run the Minimal `pyml` Test:**
```ocaml
(* main.ml *)
let () =
  Py.initialize ();
  let py_sys = Py.import "sys" in
  let version = Py.Object.to_string (Py.Object.find_attr_string py_sys "version") in
  Printf.printf "Embedded Python Initialized: %s\n" version

```


Build and execute via `dune exec ./main.exe`.
6. **Implement the Verification & Loop:**
Combine the synthetic float stream, Python function call, and the pattern-matching verification logic into a continuous terminal loop.
