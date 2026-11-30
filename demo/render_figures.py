"""Render the article figures from benchmark results in IBM Plex Mono."""

import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "docs/images"
FONTS = ROOT / "docs/assets/fonts"
RESULTS = ROOT / "ocaml-nanochat/bench/results"
INK = "#161616"
SUBTLE = "#525252"
RULE = "#c6c6c6"
SURFACE = "#f4f4f4"
BLUE = "#0f62fe"
PURPLE = "#6929c4"
PYTHON = "#525252"
WIDTH = 1360


def font(size, strong=False):
    name = "IBMPlexMono-SemiBold.ttf" if strong else "IBMPlexMono-Regular.ttf"
    return ImageFont.truetype(str(FONTS / name), size)


def canvas(title, subtitle, height):
    image = Image.new("RGB", (WIDTH, height), "white")
    draw = ImageDraw.Draw(image)
    draw.text((56, 39), title, font=font(48, True), fill=INK)
    draw.text((58, 110), subtitle, font=font(25), fill=SUBTLE)
    draw.line((56, 166, WIDTH - 56, 166), fill=INK, width=2)
    return image, draw


def packing_diagram():
    image, draw = canvas("Fill an eight-token row", "Choose the longest document that fits.", 665)
    draw.text((56, 222), "Available lengths", font=font(25), fill=SUBTLE, anchor="lm")
    for offset, length, color in ((0, 9, None), (181, 5, BLUE), (362, 3, PURPLE), (543, 2, None)):
        x = 488 + offset
        draw.rectangle((x, 192, x + 150, 248), fill=color or SURFACE, outline=color or RULE, width=2)
        draw.text((x + 75, 220), f"{length} tokens", font=font(23, True),
                  fill="white" if color else INK, anchor="mm")

    for y, label, first, second in ((307, "8 places open", 0, 0), (424, "Use 5-token document", 5, 0),
                                     (541, "Use 3-token document", 5, 3)):
        draw.text((56, y + 38), label, font=font(27, True), fill=INK, anchor="lm")
        for index in range(8):
            x = 454 + 104 * index
            color = BLUE if index < first else PURPLE if index < first + second else None
            draw.rectangle((x, y, x + 80, y + 76), fill=color or "white", outline=color or RULE, width=2)
            if color:
                letter = "A" if index < first else "B"
                draw.text((x + 40, y + 38), letter, font=font(25, True), fill="white", anchor="mm")
    image.save(OUT / "packing-a-row.png", optimize=True)


def bars(filename, title, subtitle, groups, ticks, maximum, units, decimals):
    image, draw = canvas(title, subtitle, 720)
    start, end = 348, 1165

    def scale(value):
        return round(start + (end - start) * value / maximum)

    for tick in ticks:
        x = scale(tick)
        draw.line((x, 198, x, 628), fill=RULE, width=1)
        draw.text((x, 651), str(tick), font=font(24), fill=SUBTLE, anchor="mm")
    draw.text((WIDTH - 57, 680), units, font=font(24), fill=SUBTLE, anchor="rm")
    for (label, python, ocaml), y in zip(groups, (220, 447)):
        draw.text((56, y), label, font=font(29, True), fill=INK, anchor="lm")
        for name, amount, color, row in (("Python", python, PYTHON, y + 60), ("OCaml", ocaml, BLUE, y + 123)):
            draw.rectangle((start, row - 20, scale(amount), row + 20), fill=color)
            draw.text((start - 20, row), name, font=font(25), fill=SUBTLE, anchor="rm")
            draw.text((scale(amount) + 17, row), f"{amount:.{decimals}f}",
                      font=font(27, True), fill=INK, anchor="lm")
    image.save(OUT / filename, optimize=True)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    packing_diagram()
    medians = []
    for name, slug in (("TinyStories", "tinystories"), ("FineWeb-Edu", "fineweb-edu")):
        record = json.loads((RESULTS / f"{slug}-packing.json").read_text())["median_seconds"]
        medians.append((name, record["python"], record["ocaml"]))
    bars("packing-times.png", "Time to pack 3,000 batches", "Same token lists. Median of five trials per language.",
         medians, (0, 1, 2, 3), 3.5, "Seconds", 3)
    by_schedule = json.loads((RESULTS / "fineweb-edu-training.json").read_text())["ac_window"]["step_group_mean_ms"]
    groups = [(label, by_schedule[key]["python"], by_schedule[key]["ocaml"])
              for label, key in (("Other steps", "other"), ("Every fourth step", "every_fourth"))]
    bars("training-step-times.png", "Time for a training step", "Final 14,000 FineWeb-Edu steps on wall power.",
         groups, (0, 20, 40, 60, 80), 84, "Milliseconds", 2)


if __name__ == "__main__":
    main()
