# Report screenshots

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
