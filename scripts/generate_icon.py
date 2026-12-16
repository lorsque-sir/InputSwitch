#!/usr/bin/env python3
"""Generate InputGuard app icon — shield with keyboard key design."""

from PIL import Image, ImageDraw, ImageFont
import math
import os

def draw_rounded_rect(draw, xy, radius, fill=None, outline=None, width=1):
    x1, y1, x2, y2 = xy
    draw.rounded_rectangle(xy, radius=radius, fill=fill, outline=outline, width=width)

def create_icon(size):
    img = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    margin = size * 0.08
    cx, cy = size / 2, size / 2

    # Shield body — rounded bottom, flat top
    shield_top = margin + size * 0.02
    shield_bottom = size - margin
    shield_left = margin + size * 0.04
    shield_right = size - margin - size * 0.04
    shield_w = shield_right - shield_left
    shield_h = shield_bottom - shield_top

    # Gradient-like shield using layered shapes
    # Outer shadow
    shadow_offset = size * 0.01
    draw.rounded_rectangle(
        [shield_left + shadow_offset, shield_top + shadow_offset,
         shield_right + shadow_offset, shield_bottom + shadow_offset],
        radius=size * 0.15,
        fill=(0, 0, 0, 40)
    )

    # Main shield background — deep blue gradient effect
    # Base layer
    draw.rounded_rectangle(
        [shield_left, shield_top, shield_right, shield_bottom],
        radius=size * 0.15,
        fill=(30, 108, 220, 255)
    )

    # Lighter top highlight
    highlight_h = shield_h * 0.45
    draw.rounded_rectangle(
        [shield_left, shield_top, shield_right, shield_top + highlight_h],
        radius=size * 0.15,
        fill=(60, 140, 255, 255)
    )

    # Even lighter top strip
    strip_h = shield_h * 0.2
    draw.rounded_rectangle(
        [shield_left, shield_top, shield_right, shield_top + strip_h],
        radius=size * 0.15,
        fill=(90, 165, 255, 255)
    )

    # Inner shield border highlight
    inner_margin = size * 0.025
    draw.rounded_rectangle(
        [shield_left + inner_margin, shield_top + inner_margin,
         shield_right - inner_margin, shield_bottom - inner_margin],
        radius=size * 0.13,
        outline=(255, 255, 255, 50),
        width=max(1, int(size * 0.008))
    )

    # Keyboard key in the center
    key_size = shield_w * 0.32
    key_left = cx - key_size / 2
    key_top = cy - key_size * 0.15
    key_right = cx + key_size / 2
    key_bottom = key_top + key_size

    # Key shadow
    draw.rounded_rectangle(
        [key_left + shadow_offset, key_top + shadow_offset,
         key_right + shadow_offset, key_bottom + shadow_offset],
        radius=size * 0.05,
        fill=(0, 0, 0, 50)
    )

    # Key background — white
    draw.rounded_rectangle(
        [key_left, key_top, key_right, key_bottom],
        radius=size * 0.05,
        fill=(255, 255, 255, 240)
    )

    # Letter "G" on the key (for Guard)
    font_size = int(key_size * 0.6)
    try:
        font = ImageFont.truetype("/System/Library/Fonts/SFCompact-Bold.otf", font_size)
    except (IOError, OSError):
        try:
            font = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", font_size)
        except (IOError, OSError):
            font = ImageFont.load_default()

    text = "G"
    bbox = draw.textbbox((0, 0), text, font=font)
    tw = bbox[2] - bbox[0]
    th = bbox[3] - bbox[1]
    tx = cx - tw / 2
    ty = key_top + (key_size - th) / 2 - bbox[1]

    draw.text((tx, ty), text, fill=(30, 108, 220, 255), font=font)

    # Small shield checkmark at top-right of key
    check_r = key_size * 0.22
    check_cx = key_right - check_r * 0.3
    check_cy = key_top - check_r * 0.3

    # Mini shield background
    draw.ellipse(
        [check_cx - check_r, check_cy - check_r,
         check_cx + check_r, check_cy + check_r],
        fill=(34, 197, 94, 255)
    )

    # Checkmark
    lw = max(2, int(size * 0.02))
    p1 = (check_cx - check_r * 0.35, check_cy)
    p2 = (check_cx - check_r * 0.05, check_cy + check_r * 0.3)
    p3 = (check_cx + check_r * 0.4, check_cy - check_r * 0.25)
    draw.line([p1, p2, p3], fill=(255, 255, 255, 255), width=lw, joint="curve")

    return img


# Generate all required sizes
output_dir = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "InputGuard", "Resources", "Assets.xcassets", "AppIcon.appiconset")

sizes = [
    (16, "icon_16x16.png", 1),
    (32, "icon_16x16@2x.png", 2),
    (32, "icon_32x32.png", 1),
    (64, "icon_32x32@2x.png", 2),
    (128, "icon_128x128.png", 1),
    (256, "icon_128x128@2x.png", 2),
    (256, "icon_256x256.png", 1),
    (512, "icon_256x256@2x.png", 2),
    (512, "icon_512x512.png", 1),
    (1024, "icon_512x512@2x.png", 2),
]

# Generate at max resolution and downscale for quality
master = create_icon(1024)

for pixel_size, filename, scale in sizes:
    icon = master.resize((pixel_size, pixel_size), Image.Resampling.LANCZOS)
    filepath = os.path.join(output_dir, filename)
    icon.save(filepath, 'PNG')
    print(f"Generated: {filename} ({pixel_size}x{pixel_size})")

print(f"\nAll icons saved to: {output_dir}")
