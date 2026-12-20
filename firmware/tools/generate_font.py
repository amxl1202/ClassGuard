"""Generate 24/32-pixel Noto Sans SC glyphs, row-major, LSB left."""
from pathlib import Path
import argparse
import re
from PIL import Image, ImageDraw, ImageFont

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("font", help="Path to OFL-licensed Noto Sans SC font file")
args = parser.parse_args()
# Include UI strings only, not prose in source comments.
source = (root / "src/display.c").read_text(encoding="utf-8")
strings = re.findall(r'"([^"\n]*)"', source)
chars = sorted(set(c for item in strings for c in item if "\u4e00" <= c <= "\u9fff"))
assert chars

lines = ["/* Generated from Noto Sans SC (OFL 1.1), see FONT-LICENSE.txt. */", "#ifndef CLASSGUARD_FONT_H", "#define CLASSGUARD_FONT_H"]
for size in (24, 32):
    count = size * size // 8
    lines.append(f"typedef struct {{ unsigned char Index[3]; unsigned char Msk[{count}]; }} typFNT_GB{size};")
    lines.append(f"static const typFNT_GB{size} tfont{size}[] = {{")
    font = ImageFont.truetype(args.font, size * 4)
    for c in chars:
        img = Image.new("L", (size * 4, size * 4))
        draw = ImageDraw.Draw(img)
        bbox = draw.textbbox((0, 0), c, font=font)
        x = (img.width - (bbox[2] - bbox[0])) // 2 - bbox[0]
        y = (img.height - (bbox[3] - bbox[1])) // 2 - bbox[1]
        draw.text((x, y), c, fill=255, font=font)
        img = img.resize((size, size), Image.Resampling.LANCZOS)
        data = []
        for y in range(size):
            for x in range(0, size, 8):
                data.append(sum((1 << bit) for bit in range(8) if img.getpixel((x + bit, y)) >= 128))
        assert len(data) == count and any(data), c
        key = c.encode("utf-8")
        assert len(key) == 3
        lines.append("  {{" + ", ".join(f"0x{x:02x}" for x in key) + "}, {" + ", ".join(f"0x{x:02x}" for x in data) + "}}, /* " + c + " */")
    lines.append("};")
lines.append("#endif")
(root / "include/classguard_font.h").write_text("\n".join(lines) + "\n", encoding="utf-8")
print(f"{len(chars)} glyphs per size; all UTF-8 keys unique")
