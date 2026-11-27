#!/usr/bin/env python3
"""
Package a commercial chibi illustration (pure white background JPG/PNG) into a
CoreSVG-compatible 256x256 cursor SVG with crisp die-cut sticker halo + optional vector overlay.
"""
import argparse, base64, os, subprocess, tempfile
from tool_utils import ensure_helper

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CUTOUT = os.path.join(ROOT, "tools", "cutout_sticker")


def pack_cursor_svg(
    src_img,
    out_svg,
    box="16,16,224,224",
    white_r=9.5,
    rim_r=12.2,
    rim_hex="BDD6EE",
    thresh=236,
    blue_boost=0.0,
    seeds=None,
    overlay_before="",
    overlay_after="",
    size=512,
    save_png=None,
):
    ensure_helper("cutout_sticker")
    tmp_png = save_png
    cleanup = False
    if not tmp_png:
        tf = tempfile.NamedTemporaryFile(suffix=".png", delete=False)
        tmp_png = tf.name
        tf.close()
        cleanup = True

    cmd = [
        CUTOUT,
        src_img,
        tmp_png,
        "--size", str(size),
        "--box", box,
        "--white-r", str(white_r),
        "--rim-r", str(rim_r),
        "--rim-hex", rim_hex,
        "--thresh", str(thresh),
    ]
    if blue_boost > 0:
        cmd.extend(["--blue-boost", str(blue_boost)])
    for s in (seeds or []):
        cmd.extend(["--seed", s])

    res = subprocess.run(cmd, check=True, capture_output=True, text=True)
    print(res.stdout.strip())

    with open(tmp_png, "rb") as f:
        b64 = base64.b64encode(f.read()).decode("ascii")

    if cleanup and os.path.exists(tmp_png):
        os.unlink(tmp_png)

    svg = f"""<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 256 256" width="256" height="256">
{overlay_before}  <image x="0" y="0" width="256" height="256" xlink:href="data:image/png;base64,{b64}"/>
{overlay_after}</svg>
"""
    os.makedirs(os.path.dirname(out_svg), exist_ok=True)
    with open(out_svg, "w", encoding="utf-8") as f:
        f.write(svg)
    return res.stdout.strip()


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("src_img")
    ap.add_argument("out_svg")
    ap.add_argument("--box", default="16,16,224,224")
    ap.add_argument("--white-r", type=float, default=9.5)
    ap.add_argument("--rim-r", type=float, default=12.2)
    ap.add_argument("--rim-hex", default="BDD6EE")
    ap.add_argument("--thresh", type=int, default=236)
    ap.add_argument("--seed", action="append", default=[])
    args = ap.parse_args()
    pack_cursor_svg(
        args.src_img,
        args.out_svg,
        box=args.box,
        white_r=args.white_r,
        rim_r=args.rim_r,
        rim_hex=args.rim_hex,
        thresh=args.thresh,
        seeds=args.seed,
    )
