#!/usr/bin/env python3
"""Render all 15 cursor SVGs of ANY skin (driven by skins/<skin-id>/skin.json) into a 5x3 verification sheet."""
import argparse, json, os, subprocess, sys, tempfile
from tool_utils import ensure_helper, list_skin_ids

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SVG2PNG = os.path.join(ROOT, "tools", "svg2png")


def build_sheet(skin_id="fang-black-cat"):
    ensure_helper("svg2png")
    skin_dir = os.path.join(ROOT, "skins", skin_id)
    with open(os.path.join(skin_dir, "skin.json"), "r", encoding="utf-8") as f:
        skin = json.load(f)

    svg_dir = os.path.join(skin_dir, "svg")
    out_dir = os.path.join(ROOT, "dist", "verification")
    os.makedirs(out_dir, exist_ok=True)

    pal = skin.get("palette", {})
    bg = pal.get("canvasBg", "#FEFAF1")
    ink = pal.get("ink", "#252221")
    accent = pal.get("accent", "#C97967")
    name = skin.get("name", skin_id)
    cursors = skin["cursors"]

    cols, rows = 3, 5
    W, H = 1080, 1440
    margin_x, margin_top = 60, 140
    cell_w = (W - 2 * margin_x) / cols
    cell_h = (H - margin_top - 40) / rows

    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 {W} {H}" width="{W}" height="{H}">',
        f'<rect width="{W}" height="{H}" fill="{bg}"/>',
        f'<text x="{W/2}" y="86" text-anchor="middle" font-family="PingFang SC, Hiragino Sans GB, sans-serif" font-size="38" font-weight="500" fill="{ink}">{name} {len(cursors)} 个动作 → {len(cursors)} 种鼠标形态（视觉验收）</text>',
    ]

    for idx, c in enumerate(cursors[:15]):
        r, col = divmod(idx, cols)
        cx = margin_x + (col + 0.5) * cell_w
        cy = margin_top + r * cell_h
        svg_path = os.path.join(svg_dir, f"{c['file']}.svg")
        with open(svg_path, "r", encoding="utf-8") as f:
            content = f.read()
        inner = content.split(">", 1)[1].rsplit("</svg>", 1)[0]
        prefix = f"c{idx}_"
        inner = inner.replace('id="', f'id="{prefix}').replace('href="#', f'href="#{prefix}').replace('url(#', f'url(#{prefix}')
        icon_size = 186
        ix = cx - icon_size / 2
        iy = cy + 2
        parts.append(f'<g transform="translate({ix:.1f} {iy:.1f}) scale({icon_size/256:.5f})">{inner}</g>')
        parts.append(f'<text x="{cx:.1f}" y="{cy + 206:.1f}" text-anchor="middle" font-family="PingFang SC, Hiragino Sans GB, sans-serif" font-size="22" font-weight="600" fill="{ink}">{c["label"]}</text>')
        parts.append(f'<text x="{cx:.1f}" y="{cy + 232:.1f}" text-anchor="middle" font-family="PingFang SC, Hiragino Sans GB, sans-serif" font-size="16" fill="{accent}">{c["caption"]}</text>')

    parts.append("</svg>")
    sheet_svg = os.path.join(out_dir, f"{skin_id}_sheet15.svg")
    sheet_png = os.path.join(out_dir, f"{skin_id}_sheet15.png")
    with open(sheet_svg, "w", encoding="utf-8") as f:
        f.write("\n".join(parts))

    job = [{"svg": sheet_svg, "out": sheet_png, "width": W, "height": H}]
    with tempfile.NamedTemporaryFile("w", dir="/tmp", suffix=".json", delete=False) as tf:
        json.dump(job, tf)
        jpath = tf.name
    try:
        subprocess.run([SVG2PNG, jpath], check=True)
    finally:
        os.unlink(jpath)
    print("Generated:", sheet_png)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    group = ap.add_mutually_exclusive_group(required=True)
    group.add_argument("skin_id", nargs="?")
    group.add_argument("--all", action="store_true")
    args = ap.parse_args()
    for skin_id in list_skin_ids() if args.all else [args.skin_id]:
        build_sheet(skin_id)
