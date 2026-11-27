#!/usr/bin/env python3
"""Render all 15 cursor SVGs of ANY skin (driven by skins/<skin-id>/skin.json) into a 5x3 verification sheet."""
import argparse, json, os, re, subprocess, sys, tempfile
import xml.etree.ElementTree as ET
from xml.sax.saxutils import escape as xml_escape
from tool_utils import ensure_helper, list_skin_ids

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SVG2PNG = os.path.join(ROOT, "tools", "svg2png")

ET.register_namespace("", "http://www.w3.org/2000/svg")
ET.register_namespace("xlink", "http://www.w3.org/1999/xlink")


def extract_inner_svg(svg_path, prefix):
    root = ET.parse(svg_path).getroot()
    chunks = []
    for child in list(root):
        s = ET.tostring(child, encoding="unicode")
        # Strip redundant default namespace declarations injected on child fragments
        s = re.sub(r'\s+xmlns(?::ns\d+)?="http://www\.w3\.org/2000/svg"', "", s)
        s = re.sub(r'\s+xmlns:xlink="http://www\.w3\.org/1999/xlink"', "", s)
        s = s.replace('id="', f'id="{prefix}')
        s = s.replace('href="#', f'href="#{prefix}')
        s = s.replace('url(#', f'url(#{prefix}')
        chunks.append(s)
    return "".join(chunks)


def build_sheet(skin_id="fang-black-cat"):
    ensure_helper("svg2png")
    skin_dir = os.path.join(ROOT, "skins", skin_id)
    with open(os.path.join(skin_dir, "skin.json"), "r", encoding="utf-8") as f:
        skin = json.load(f)

    svg_dir = os.path.join(skin_dir, "svg")
    out_dir = os.path.join(ROOT, "dist", "verification")
    os.makedirs(out_dir, exist_ok=True)

    pal = skin.get("palette", {})
    bg = xml_escape(str(pal.get("canvasBg", "#FEFAF1")))
    ink = xml_escape(str(pal.get("ink", "#252221")))
    accent = xml_escape(str(pal.get("accent", "#C97967")))
    name = xml_escape(str(skin.get("name", skin_id)))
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
        inner = extract_inner_svg(svg_path, f"c{idx}_")
        icon_size = 186
        ix = cx - icon_size / 2
        iy = cy + 2
        label = xml_escape(str(c.get("label", c.get("id", ""))))
        caption = xml_escape(str(c.get("caption", "")))
        parts.append(f'<g transform="translate({ix:.1f} {iy:.1f}) scale({icon_size/256:.5f})">{inner}</g>')
        parts.append(f'<text x="{cx:.1f}" y="{cy + 206:.1f}" text-anchor="middle" font-family="PingFang SC, Hiragino Sans GB, sans-serif" font-size="22" font-weight="600" fill="{ink}">{label}</text>')
        parts.append(f'<text x="{cx:.1f}" y="{cy + 232:.1f}" text-anchor="middle" font-family="PingFang SC, Hiragino Sans GB, sans-serif" font-size="16" fill="{accent}">{caption}</text>')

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
