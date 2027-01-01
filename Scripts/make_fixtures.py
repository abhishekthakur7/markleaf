#!/usr/bin/env python3
"""Generates deterministic markdown fixtures and the media they reference: large sample documents to open by hand.

Usage: make_fixtures.py <output directory>
"""

import random
import shutil
import struct
import subprocess
import sys
import zlib
from pathlib import Path

WORDS = (
    "reader editor render layout viewport block inline parser cache diagram table video frame "
    "scroll latency memory budget native window document paragraph heading fence marker caret "
    "selection preview source style glyph line height width column row cell image poster stream"
).split()

DIAGRAMS = [
    "flowchart TD\n  A{n}[Open file] --> B{n}{{Parse}}\n  B{n} --> C{n}[Layout viewport]\n  C{n} --> D{n}[Draw]\n  B{n} -->|error {n}| E{n}[Show source]",
    "sequenceDiagram\n  participant U as User {n}\n  participant E as Editor\n  participant P as Parser\n  U->>E: type\n  E->>P: reparse {n}\n  P-->>E: blocks\n  E-->>U: redraw",
    "pie title Memory share {n}\n  \"Text\" : {a}\n  \"Images\" : {b}\n  \"Diagrams\" : {c}",
    "stateDiagram-v2\n  [*] --> Read{n}\n  Read{n} --> Live{n}: edit\n  Live{n} --> Read{n}: done\n  Read{n} --> Source{n}: large file\n  Source{n} --> Read{n}: done",
    "classDiagram\n  class Document{n} {{\n    +blocks\n    +parse()\n  }}\n  class Block{n} {{\n    +range\n    +kind\n  }}\n  Document{n} --> Block{n}",
    "gantt\n  title Plan {n}\n  dateFormat YYYY-MM-DD\n  section Spike\n  Layout :a{n}, 2026-01-01, {a}d\n  Embeds :after a{n}, {b}d",
]

CODE = {
    "swift": "func render(_ block: Block) -> View {\n    switch block.kind {\n    case .paragraph: return text(block)\n    default: return embed(block)\n    }\n}",
    "python": "def render(block):\n    if block.kind == 'paragraph':\n        return text(block)\n    return embed(block)",
    "json": "{\n  \"mode\": \"read\",\n  \"lines\": 50000,\n  \"embeds\": [\"mermaid\", \"video\"]\n}",
}


def sentence(rng, low=8, high=22):
    words = [rng.choice(WORDS) for _ in range(rng.randint(low, high))]
    for index in range(len(words)):
        roll = rng.random()
        if roll < 0.05:
            words[index] = f"**{words[index]}**"
        elif roll < 0.09:
            words[index] = f"*{words[index]}*"
        elif roll < 0.12:
            words[index] = f"`{words[index]}`"
        elif roll < 0.14:
            words[index] = f"[{words[index]}](https://example.com/{words[index]})"
        elif roll < 0.15:
            words[index] = f"~~{words[index]}~~"
    return " ".join(words).capitalize() + "."


def paragraph(rng):
    return "\n".join(sentence(rng) for _ in range(rng.randint(1, 4)))


def table(rng):
    columns = rng.randint(3, 5)
    rows = rng.randint(3, 8)
    lines = ["| " + " | ".join(rng.choice(WORDS).capitalize() for _ in range(columns)) + " |"]
    lines.append("|" + "|".join(rng.choice([":---", ":---:", "---:"]) for _ in range(columns)) + "|")
    for _ in range(rows):
        lines.append("| " + " | ".join(sentence(rng, 1, 4)[:-1] for _ in range(columns)) + " |")
    return "\n".join(lines)


def diagram(rng, distinct):
    template = rng.choice(DIAGRAMS)
    body = template.format(n=rng.randrange(distinct), a=rng.randint(2, 9), b=rng.randint(2, 9), c=rng.randint(2, 9))
    return f"```mermaid\n{body}\n```"


def bullet_list(rng):
    lines = []
    for _ in range(rng.randint(3, 6)):
        lines.append(f"- {sentence(rng, 4, 10)}")
        if rng.random() < 0.3:
            lines.append(f"  - {sentence(rng, 3, 8)}")
    return "\n".join(lines)


def numbered_list(rng):
    return "\n".join(f"{index}. {sentence(rng, 4, 10)}" for index in range(1, rng.randint(3, 6)))


def code(rng):
    language = rng.choice(list(CODE))
    return f"```{language}\n{CODE[language]}\n```"


def quote(rng):
    return "\n".join(f"> {sentence(rng)}" for _ in range(rng.randint(1, 3)))


def document(target_lines, seed, diagrams, tables, images, videos, has_video, image_files=("sample.png",)):
    rng = random.Random(seed)
    images_placed = 0
    parts = [
        "# Fixture document",
        "This file exercises every feature: **bold**, *italic*, `code`, ~~strike~~, [links](https://example.com), "
        "emoji 🌍 and wide text 漢字.",
    ]
    line_count = 4
    sections = max(1, target_lines // 28)
    diagram_every = max(1, sections // diagrams) if diagrams else 0
    table_every = max(1, sections // tables) if tables else 0
    image_every = max(1, sections // images) if images else 0
    video_every = max(1, sections // videos) if videos and has_video else 0
    section = 0
    while line_count < target_lines:
        section += 1
        blocks = [f"{'#' * rng.choice([2, 2, 3])} Section {section}: {sentence(rng, 2, 5)[:-1]}"]
        if video_every and section % video_every == 1 % video_every:
            blocks.append("![Sample clip](assets/clip.mp4)")
        blocks.append(paragraph(rng))
        if diagram_every and section % diagram_every == 0:
            blocks.append(diagram(rng, distinct=max(4, diagrams // 2)))
        blocks.append(rng.choice([bullet_list, numbered_list, quote, paragraph])(rng))
        if table_every and section % table_every == 0:
            blocks.append(table(rng))
        if image_every and section % image_every == 0:
            blocks.append(f"![Sample image](assets/{image_files[images_placed % len(image_files)]})")
            images_placed += 1
        if rng.random() < 0.35:
            blocks.append(code(rng))
        if rng.random() < 0.15:
            blocks.append("---")
        blocks.append(paragraph(rng))
        text = "\n\n".join(blocks)
        parts.append(text)
        line_count += text.count("\n") + 2
    return "\n\n".join(parts) + "\n"


def write_png(path, width, height, tint=0):
    red = bytes(40 + 180 * x // width for x in range(width))
    blue = bytes((200 - 120 * x // width + tint) % 256 for x in range(width))
    rows = bytearray()
    for y in range(height):
        row = bytearray(3 * width)
        row[0::3] = red
        row[1::3] = bytes((70 + 120 * y // height,)) * width
        row[2::3] = blue
        rows.append(0)
        rows += row

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    path.write_bytes(
        b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(bytes(rows), 9)) + chunk(b"IEND", b"")
    )


def write_video(path):
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        return False
    subprocess.run(
        [ffmpeg, "-y", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=30:duration=6",
         "-c:v", "libx264", "-pix_fmt", "yuv420p", "-movflags", "+faststart", str(path)],
        check=True,
    )
    return True


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "Fixtures")
    assets = out / "assets"
    assets.mkdir(parents=True, exist_ok=True)
    write_png(assets / "sample.png", 2400, 1350)
    photos = [f"photo-{index:02}.png" for index in range(1, 13)]
    for index, name in enumerate(photos):
        write_png(assets / name, 3024, 2016, tint=20 * index)
    has_video = write_video(assets / "clip.mp4")
    if not has_video:
        print("ffmpeg not found: fixtures will not include video", file=sys.stderr)
    specs = {
        "small.md": dict(target_lines=800, seed=1, diagrams=4, tables=4, images=2, videos=1),
        "medium.md": dict(target_lines=4000, seed=2, diagrams=10, tables=30, images=4, videos=1),
        "large.md": dict(target_lines=50000, seed=3, diagrams=40, tables=300, images=12, videos=2),
        # Each photo appears several times, as in a document that returns to its figures.
        "images.md": dict(target_lines=3000, seed=4, diagrams=0, tables=0, images=24, videos=0, image_files=photos),
    }
    for name, spec in specs.items():
        text = document(has_video=has_video, **spec)
        (out / name).write_text(text, encoding="utf-8")
        print(f"{name}: {text.count(chr(10))} lines, {len(text.encode()) // 1024} KB")


if __name__ == "__main__":
    main()
