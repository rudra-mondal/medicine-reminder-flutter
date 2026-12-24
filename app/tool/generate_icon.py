"""Generate razor-sharp supersampled adaptive icon assets for Medicine Reminder."""
import math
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
    img = Image.new("RGBA", (SIZE, SIZE))
    px = img.load()
    # Calm clinical teal -> rich emerald diagonal gradient
    c_tl = (8, 92, 84, 255)      # #085C54
    c_mid = (13, 124, 114, 255)  # #0D7C72
    c_br = (14, 159, 110, 255)   # #0E9F6E
    for y in range(SIZE):
        ty = y / (SIZE - 1)
        for x in range(SIZE):
            tx = x / (SIZE - 1)
            t = 0.52 * tx + 0.48 * ty
            if t < 0.5:
                px[x, y] = lerp_color(c_tl, c_mid, t * 2.0)
            else:
                px[x, y] = lerp_color(c_mid, c_br, (t - 0.5) * 2.0)

    # Subtle radial glow behind center emblem
    glow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse([SIZE * 0.14, SIZE * 0.10, SIZE * 0.86, SIZE * 0.82], fill=(255, 255, 255, 38))
    glow = glow.filter(ImageFilter.GaussianBlur(radius=95))
    img = Image.alpha_composite(img, glow)
    return img


def make_foreground():
    # Draw at 4x then downsample with LANCZOS for silky-smooth anti-aliasing.
    canvas = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(canvas)

    cx, cy = W // 2, W // 2

    # Soft rounded-square shadow strictly matching the white card shape
    card_half = int(W * 0.228)
    card_r = int(W * 0.088)
    shadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle(
        [
            cx - card_half,
            cy - card_half + int(W * 0.018),
            cx + card_half,
            cy + card_half + int(W * 0.018),
        ],
        radius=card_r,
        fill=(4, 52, 47, 68),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=36))
    canvas = Image.alpha_composite(canvas, shadow)
    d = ImageDraw.Draw(canvas)

    # Pure crisp white soft rounded square base
    d.rounded_rectangle(
        [cx - card_half, cy - card_half, cx + card_half, cy + card_half],
        radius=card_r,
        fill=(255, 255, 255, 255),
    )

    # Draw tilted medical capsule pill slightly offset down-left for clean balance
    pill_cx = cx - int(W * 0.022)
    pill_cy = cy + int(W * 0.026)
    pill_layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    pd = ImageDraw.Draw(pill_layer)
    pw = int(W * 0.252)
    ph = int(W * 0.116)
    px0, py0 = pill_cx - pw // 2, pill_cy - ph // 2
    px1, py1 = pill_cx + pw // 2, pill_cy + ph // 2
    pr = ph // 2

    # Left half: deep teal
    pd.rounded_rectangle([px0, py0, px1, py1], radius=pr, fill=(13, 124, 114, 255))
    # Right half mask: bright emerald
    mask = Image.new("L", (W, W), 0)
    md = ImageDraw.Draw(mask)
    md.rounded_rectangle([px0, py0, px1, py1], radius=pr, fill=255)

    right_half = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    rd = ImageDraw.Draw(right_half)
    rd.rectangle([pill_cx, py0 - 20, px1 + 20, py1 + 20], fill=(22, 184, 134, 255))
    pill_with_split = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    pill_with_split.paste(pill_layer, (0, 0))
    pill_with_split.paste(right_half, (0, 0), mask=Image.composite(
        Image.new("L", (W, W), 255), Image.new("L", (W, W), 0),
        _half_mask(W, pill_cx, py0 - 20, px1 + 20, py1 + 20, mask)
    ))

    # Crisp thin white seam separating the two halves
    sd2 = ImageDraw.Draw(pill_with_split)
    sd2.rectangle([pill_cx - int(W * 0.0045), py0, pill_cx + int(W * 0.0045), py1], fill=(255, 255, 255, 225))

    # Subtle glossy highlight along upper edge of pill
    hl = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    hld = ImageDraw.Draw(hl)
    hld.rounded_rectangle(
        [px0 + int(W * 0.028), py0 + int(W * 0.015), px1 - int(W * 0.028), py0 + int(W * 0.042)],
        radius=int(W * 0.014),
        fill=(255, 255, 255, 92),
    )
    pill_with_split = Image.alpha_composite(pill_with_split, hl)

    # Rotate capsule gently (+35 degrees)
    rotated_pill = pill_with_split.rotate(35, resample=Image.Resampling.BICUBIC, center=(pill_cx, pill_cy))
    canvas = Image.alpha_composite(canvas, rotated_pill)
    d = ImageDraw.Draw(canvas)

    # Friendly crisp checkmark reminder badge (top-right inside card with clear gap)
    bx = cx + int(W * 0.148)
    by = cy - int(W * 0.148)
    br = int(W * 0.068)
    # White outer ring separator
    d.ellipse([bx - br - int(W * 0.014), by - br - int(W * 0.014),
               bx + br + int(W * 0.014), by + br + int(W * 0.014)],
              fill=(255, 255, 255, 255))
    # Emerald circle badge with crisp white check mark
    d.ellipse([bx - br, by - br, bx + br, by + br], fill=(14, 159, 110, 255))
    pts = [
        (bx - int(br * 0.42), by + int(br * 0.04)),
        (bx - int(br * 0.10), by + int(br * 0.34)),
        (bx + int(br * 0.44), by - int(br * 0.28)),
    ]
    d.line(pts, fill=(255, 255, 255, 255), width=int(br * 0.24), joint="curve")
    cap_r = int(br * 0.12)
    for px, py in (pts[0], pts[2]):
        d.ellipse([px - cap_r, py - cap_r, px + cap_r, py + cap_r], fill=(255, 255, 255, 255))

    return canvas.resize((SIZE, SIZE), Image.Resampling.LANCZOS)


def _half_mask(w, x0, y0, x1, y1, pill_mask):
    half = Image.new("L", (w, w), 0)
    hd = ImageDraw.Draw(half)
    hd.rectangle([x0, y0, x1, y1], fill=255)
    # Intersect pill_mask and half
    out = Image.new("L", (w, w), 0)
    out.paste(pill_mask, (0, 0), mask=half)
    return out


def main():
    bg = make_background()
    fg = make_foreground()
    full = Image.alpha_composite(bg, fg)

    bg.save(OUT / "icon_background.png")
    fg.save(OUT / "icon_foreground.png")
    full.save(OUT / "icon_full.png")
    print("Generated icons:", [p.name for p in sorted(OUT.glob("*.png"))])


if __name__ == "__main__":
    main()
