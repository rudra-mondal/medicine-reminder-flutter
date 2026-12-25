"""Generate minimalist, single-background adaptive icon assets for Medicine Reminder."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

OUT = Path(r"d:\Temp Projects\medicine-reminder\app\assets\icon")
OUT.mkdir(parents=True, exist_ok=True)

SIZE = 1024
SCALE = 4
W = SIZE * SCALE


def lerp_color(c1, c2, t):
    return tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(len(c1)))


def make_background():
    """Single seamless calm clinical teal -> emerald diagonal gradient (no inner card!)."""
    img = Image.new("RGBA", (SIZE, SIZE))
    px = img.load()
    c_tl = (7, 94, 86, 255)      # #075E56
    c_mid = (13, 130, 118, 255)  # #0D8276
    c_br = (18, 172, 124, 255)   # #12AC7C
    for y in range(SIZE):
        ty = y / (SIZE - 1)
        for x in range(SIZE):
            tx = x / (SIZE - 1)
            t = 0.50 * tx + 0.50 * ty
            if t < 0.5:
                px[x, y] = lerp_color(c_tl, c_mid, t * 2.0)
            else:
                px[x, y] = lerp_color(c_mid, c_br, (t - 0.5) * 2.0)

    # Very soft ambient top-left luminosity for calm depth (still one clean surface)
    glow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse(
        [-int(SIZE * 0.12), -int(SIZE * 0.16), int(SIZE * 0.78), int(SIZE * 0.74)],
        fill=(145, 245, 224, 34),
    )
    glow = glow.filter(ImageFilter.GaussianBlur(radius=140))
    img = Image.alpha_composite(img, glow)
    return img


def _intersect_half(w, x0, y0, x1, y1, pill_mask):
    half = Image.new("L", (w, w), 0)
    ImageDraw.Draw(half).rectangle([x0, y0, x1, y1], fill=255)
    out = Image.new("L", (w, w), 0)
    out.paste(pill_mask, (0, 0), mask=half)
    return out


def make_foreground():
    """Minimal tilted two-tone capsule + slightly overlapping emerald check badge."""
    canvas = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    cx, cy = W // 2, W // 2

    # Slightly centered-left capsule strictly inside Android adaptive safe zone
    pill_cx = cx - int(W * 0.018)
    pill_cy = cy + int(W * 0.012)
    pw = int(W * 0.440)
    ph = int(W * 0.205)
    px0, py0 = pill_cx - pw // 2, pill_cy - ph // 2
    px1, py1 = pill_cx + pw // 2, pill_cy + ph // 2
    pr = ph // 2

    # Build unrotated pill layer
    pill = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    pd = ImageDraw.Draw(pill)
    # Full base shape: crisp pure white
    pd.rounded_rectangle([px0, py0, px1, py1], radius=pr, fill=(255, 255, 255, 255))

    # Right half: soothing soft mint-aqua (#BDF4E3)
    pill_mask = Image.new("L", (W, W), 0)
    ImageDraw.Draw(pill_mask).rounded_rectangle([px0, py0, px1, py1], radius=pr, fill=255)
    right_layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ImageDraw.Draw(right_layer).rectangle(
        [pill_cx, py0 - 20, px1 + 20, py1 + 20], fill=(184, 242, 224, 255)
    )
    pill.paste(
        right_layer, (0, 0), mask=_intersect_half(W, pill_cx, py0 - 20, px1 + 20, py1 + 20, pill_mask)
    )

    # Crisp soft seam divider between the two halves
    seam_w = int(W * 0.0055)
    seam = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ImageDraw.Draw(seam).rectangle(
        [pill_cx - seam_w, py0, pill_cx + seam_w, py1],
        fill=(13, 128, 116, 85),
    )
    pill = Image.alpha_composite(pill, seam)

    # Delicate glossy sheen across upper curved edge
    sheen = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ImageDraw.Draw(sheen).rounded_rectangle(
        [
            px0 + int(W * 0.048),
            py0 + int(W * 0.025),
            px1 - int(W * 0.048),
            py0 + int(W * 0.068),
        ],
        radius=int(W * 0.022),
        fill=(255, 255, 255, 110),
    )
    pill = Image.alpha_composite(pill, sheen)

    # Rotate capsule gently (+38 deg -> rising left-bottom to right-top)
    rotated_pill = pill.rotate(
        38, resample=Image.Resampling.BICUBIC, center=(pill_cx, pill_cy)
    )

    # Ultra-subtle floating drop shadow under the capsule (keeps it feeling light & airy)
    alpha_mask = rotated_pill.split()[3]
    pill_shadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    pill_shadow.paste((4, 52, 46, 68), (0, int(W * 0.018)), mask=alpha_mask)
    pill_shadow = pill_shadow.filter(ImageFilter.GaussianBlur(radius=42))
    canvas = Image.alpha_composite(canvas, pill_shadow)
    canvas = Image.alpha_composite(canvas, rotated_pill)

    # Crisp checkmark badge cleanly overlapping the upper-right of the intact capsule
    bx = cx + int(W * 0.145)
    by = cy - int(W * 0.118)
    br = int(W * 0.098)
    border_w = int(W * 0.016)

    # Soft floating shadow beneath the overlapping badge
    badge_shadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    bs_r = br + border_w
    ImageDraw.Draw(badge_shadow).ellipse(
        [bx - bs_r, by - bs_r + int(W * 0.014), bx + bs_r, by + bs_r + int(W * 0.014)],
        fill=(4, 52, 46, 86),
    )
    badge_shadow = badge_shadow.filter(ImageFilter.GaussianBlur(radius=30))
    canvas = Image.alpha_composite(canvas, badge_shadow)

    # Pure white outer ring first (no cutout bite, crisp overlap over the intact mint capsule!)
    d = ImageDraw.Draw(canvas)
    d.ellipse(
        [bx - br - border_w, by - br - border_w, bx + br + border_w, by + br + border_w],
        fill=(255, 255, 255, 255),
    )
    # Clean vibrant emerald disc neatly nested inside the white ring
    d.ellipse(
        [bx - br, by - br, bx + br, by + br],
        fill=(14, 159, 110, 255),
    )

    # Clean rounded checkmark glyph
    pts = [
        (bx - int(br * 0.40), by + int(br * 0.04)),
        (bx - int(br * 0.10), by + int(br * 0.34)),
        (bx + int(br * 0.44), by - int(br * 0.28)),
    ]
    stroke_w = int(br * 0.24)
    d.line(pts, fill=(255, 255, 255, 255), width=stroke_w, joint="curve")
    cap_r = stroke_w // 2
    for px, py in (pts[0], pts[2]):
        d.ellipse([px - cap_r, py - cap_r, px + cap_r, py + cap_r], fill=(255, 255, 255, 255))

    return canvas.resize((SIZE, SIZE), Image.Resampling.LANCZOS)


def main():
    bg = make_background()
    fg = make_foreground()
    full = Image.alpha_composite(bg, fg)

    bg.save(OUT / "icon_background.png")
    fg.save(OUT / "icon_foreground.png")
    full.save(OUT / "icon_full.png")
    print("Generated minimalist single-background icons.")


if __name__ == "__main__":
    main()
