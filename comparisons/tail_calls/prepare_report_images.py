"""Prepare report screenshot pages from actual source and recorded results."""

from datetime import datetime, timezone
from html import escape
import json
from pathlib import Path
import statistics
import subprocess
import textwrap
import zipfile

from pygments import highlight
from pygments.formatters import HtmlFormatter
from pygments.lexers import get_lexer_by_name

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "report_images"
PAGES = OUT / ".pages"
PAGES.mkdir(parents=True, exist_ok=True)

STYLE = """
* { box-sizing: border-box; }
html, body { margin: 0; padding: 0; background: white; color: #111; }
body { width: 1100px; font-family: Arial, sans-serif; }
main { padding: 22px; width: 1100px; }
.filename { color: #666; font: 15px Consolas, monospace; margin-bottom: 16px; }
pre { margin: 0; font: 22px/1.45 Consolas, monospace; tab-size: 4; font-variant-ligatures: none; }
.syntax { background: white !important; }
.note { font-size: 16px; color: #444; margin: 18px 0 0; }
table { border-collapse: collapse; width: 100%; font-size: 22px; font-variant-numeric: tabular-nums; }
th { text-align: left; font-weight: 600; padding: 12px 10px; border-bottom: 1px solid #777; }
td { padding: 12px 10px; }
th.num, td.num { text-align: right; }
"""
FORMATTER = HtmlFormatter(nowrap=True, style="default")
STYLE += FORMATTER.get_style_defs(".syntax")


def page(name, title, body, filename="", note=""):
    label = f'<div class="filename">{escape(filename)}</div>' if filename else ""
    annotation = f'<p class="note">{note}</p>' if note else ""
    html = (
        '<!doctype html><html lang="en"><meta charset="utf-8">'
        f"<title>{escape(title)}</title><style>{STYLE}</style>"
        f"<body><main>{label}{body}{annotation}</main></body></html>"
    )
    (PAGES / f"{name}.html").write_text(html, encoding="utf-8")


ocaml = (ROOT / "fib.ml").read_text().split("\nlet () =", 1)[0].strip()
haskell_lines = (ROOT / "Fib.hs").read_text().splitlines()
haskell = haskell_lines[0] + "\n\n" + "\n".join(haskell_lines[9:17]).strip()
java_lines = (ROOT / "Fib.java").read_text().splitlines()
java = textwrap.dedent("\n".join(java_lines[1:11])).strip()

for name, language, code, source in [
    ("01_ocaml_fibonacci", "ocaml", ocaml, "fib.ml"),
    ("02_haskell_fibonacci", "haskell", haskell, "Fib.hs"),
    ("03_java_fibonacci", "java", java, "Fib.java"),
]:
    code = "\n".join(line for line in code.splitlines()
                     if not line.lstrip().startswith(("(*", "--", "//"))).strip()
    rendered = highlight(code, get_lexer_by_name(language), FORMATTER)
    page(name, source, f'<pre class="syntax">{rendered}</pre>', filename=source)


recorded = json.loads((ROOT / "results/raw.json").read_text())
rows = recorded["runs"]
variants = ["OCaml tail", "Haskell strict tail", "Java tail", "Java loop control"]
labels = ["OCaml", "Haskell (strict)", "Java (recursive)", "Java (loop)"]


def median_memory(variant, n):
    runs = [r for r in rows if r["variant"] == variant and r["n"] == n]
    assert len(runs) == 5
    if any(r["status"] != "ok" for r in runs):
        assert all(r["status"] == "stack_overflow" for r in runs)
        return "Stack overflow"
    return f'{statistics.median(r["peak_rss_kib"] for r in runs) / 1024:.2f}'


table = '<table><thead><tr><th>Peak memory (MiB)</th><th class="num">n = 1,000</th><th class="num">n = 10,000,000</th></tr></thead><tbody>'
for variant, label in zip(variants, labels):
    table += f'<tr><td>{label}</td>' + "".join(
        f'<td class="num">{median_memory(variant, n)}</td>' for n in [1000, 10000000]
    ) + "</tr>"
table += "</tbody></table>"
page("05_memory_comparison", "Memory comparison", table,
     note="Median of 5 runs. Whole-process memory, including runtime overhead. Java: -Xss1m.")

# Capture a new, real run. The screenshot displays this transcript unchanged.
linux_root = subprocess.run(
    ["wsl", "-d", "FedoraLinux-44", "--", "wslpath", "-u", ROOT.as_posix()],
    check=True, capture_output=True, text=True,
).stdout.strip()
commands = [
    (["./.build/fib_ocaml", "10000000"], "OCaml"),
    (["./.build/fib_haskell", "10000000"], "Haskell"),
    (["java", "-Xss1m", "-cp", ".build", "Fib", "tail", "10000000"], "Java tail recursion"),
    (["java", "-Xss1m", "-cp", ".build", "Fib", "loop", "10000000"], "Java loop control"),
]
transcript = []
run_records = []
for command, language in commands:
    result = subprocess.run(["wsl", "-d", "FedoraLinux-44", "--cd", linux_root, "--", *command],
                            capture_output=True, text=True, timeout=30)
    decoded = json.loads(result.stdout)
    if language == "Java tail recursion":
        assert decoded == {"status": "stack_overflow", "result": None} and result.returncode == 2
    else:
        assert decoded == {"status": "ok", "result": 666154} and result.returncode == 0
    assert not result.stderr, result.stderr
    transcript.append("$ " + " ".join(command) + "\n" + result.stdout.strip())
    run_records.append({"language": language, "command": command, "stdout": result.stdout,
                        "stderr": result.stderr, "exit_code": result.returncode})
transcript_text = "\n\n".join(transcript)
(OUT / "program-output.txt").write_text(transcript_text + "\n", encoding="utf-8")
(OUT / "program-output.json").write_text(json.dumps({
    "captured_utc": datetime.now(timezone.utc).isoformat(), "working_directory": linux_root,
    "runs": run_records,
}, indent=2) + "\n", encoding="utf-8")
page("04_program_output", "Program output", f'<pre>{escape(transcript_text)}</pre>')
print("Prepared five screenshot pages and saved real program output.")

# Capture the actual local pages at double resolution. No image editing occurs.
from playwright.sync_api import sync_playwright

with sync_playwright() as playwright:
    installed_chrome = Path("C:/Program Files/Google/Chrome/Application/chrome.exe")
    browser = playwright.chromium.launch(
        executable_path=str(installed_chrome) if installed_chrome.exists() else None,
        headless=True,
    )
    context = browser.new_context(viewport={"width": 1100, "height": 100}, device_scale_factor=2)
    tab = context.new_page()
    for source in sorted(PAGES.glob("*.html")):
        tab.goto(source.as_uri(), wait_until="load")
        tab.evaluate("document.fonts.ready")
        layout = tab.evaluate("""() => ({
            width: document.documentElement.scrollWidth,
            overflow: [...document.querySelectorAll('pre')].some(e => e.scrollWidth > e.clientWidth)
        })""")
        if layout["width"] > 1100 or layout["overflow"]:
            raise RuntimeError(f"Content would be clipped in {source.name}: {layout}")
        target = OUT / f"{source.stem}.png"
        tab.screenshot(path=str(target), full_page=True)
        print(f"Saved {target.name}")
    browser.close()

captions = """# Report screenshots

Each PNG is a browser screenshot at double resolution, with a white background.
The source excerpts come from the actual comparison programs.

- 01_ocaml_fibonacci.png: OCaml's tail-recursive function and modulus.
- 02_haskell_fibonacci.png: Haskell's strict tail-recursive function and modulus.
- 03_java_fibonacci.png: Java's tail-recursive function and modulus.
- 04_program_output.png: Actual output from a new execution at n = 10,000,000.
- 05_memory_comparison.png: Median peak process memory from the recorded benchmark.

The program calculates F(n) modulo 1,000,003. It does not calculate the full large Fibonacci integer.
The output screenshot preserves the command text and stdout in program-output.txt.
The memory screenshot uses five recorded runs per case from ../results/raw.json.
Memory includes runtime overhead. It does not measure stack bytes alone.
Java uses -Xss1m. The failed recursive runs did not complete the requested work.

For a compact report, use the function screenshots and the memory comparison.
Add the program-output screenshot if space permits.

Regenerate on this Windows computer with:

    python comparisons/tail_calls/prepare_report_images.py

The script needs Pygments, Playwright, Chrome, and the existing compiled programs in WSL.
It captures browser pages directly and does not edit the resulting images.
"""
(OUT / "CAPTIONS.md").write_text(captions, encoding="utf-8")
with zipfile.ZipFile(OUT / "fibonacci_report_screenshots.zip", "w", zipfile.ZIP_DEFLATED) as bundle:
    for artifact in sorted(OUT.glob("*.png")):
        bundle.write(artifact, artifact.name)
    for name in ["CAPTIONS.md", "program-output.txt"]:
        bundle.write(OUT / name, name)
print("Saved fibonacci_report_screenshots.zip")

