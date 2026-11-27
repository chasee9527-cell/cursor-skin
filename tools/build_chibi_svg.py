#!/usr/bin/env python3
"""
Cross-platform white-background illustration -> 256x256 die-cut sticker cursor SVG packager.

Works on Windows 10/11 (via pre-installed Edge), macOS (native cutout_sticker or headless browser), and Linux.
Zero third-party Python dependencies.
"""
import argparse
import base64
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

from tool_utils import ROOT, ensure_helper, is_macos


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
    no_halo=False,
):
    tmp_png = save_png
    cleanup = False
    if not tmp_png:
        tf = tempfile.NamedTemporaryFile(suffix=".png", delete=False)
        tmp_png = tf.name
        tf.close()
        cleanup = True

    mode = os.environ.get("CURSORSKIN_CUTOUT", "auto").strip().lower()
    use_native = False
    if mode == "native":
        use_native = True
    elif mode == "auto" and is_macos() and ((ROOT / "tools" / "cutout_sticker").exists() or shutil.which("clang")):
        use_native = True

    summary = ""
    if use_native:
        cutout_bin = ensure_helper("cutout_sticker")
        cmd = [
            cutout_bin,
            str(src_img),
            str(tmp_png),
            "--size", str(size),
            "--box", box,
            "--white-r", str(white_r),
            "--rim-r", str(rim_r),
            "--rim-hex", rim_hex,
            "--thresh", str(thresh),
        ]
        if blue_boost > 0:
            cmd.extend(["--blue-boost", str(blue_boost)])
        if no_halo:
            cmd.append("--no-halo")
        for s in (seeds or []):
            cmd.extend(["--seed", s])
        res = subprocess.run(cmd, check=True, capture_output=True, text=True)
        summary = res.stdout.strip()
        if summary:
            print(summary)
    else:
        from browser_worker import cutout_jobs_via_browser
        box_vals = [float(x) for x in box.split(",")]
        seed_vals = [[float(p) for p in s.split(",")] for s in (seeds or [])]
        cutout_jobs_via_browser([{
            "src": str(Path(src_img).resolve()),
            "out": str(Path(tmp_png).resolve()),
            "box": box_vals,
            "white_r": white_r,
            "rim_r": rim_r,
            "rim_hex": rim_hex,
            "thresh": thresh,
            "seeds": seed_vals,
            "size": size,
            "no_halo": no_halo,
        }])
        summary = f"Cutout (browser): {src_img} -> {out_svg}"
        print(summary)

    with open(tmp_png, "rb") as f:
        b64 = base64.b64encode(f.read()).decode("ascii")

    if cleanup and os.path.exists(tmp_png):
        os.unlink(tmp_png)

    svg = (
        '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
        'viewBox="0 0 256 256" width="256" height="256">\n'
        f'{overlay_before}  <image x="0" y="0" width="256" height="256" xlink:href="data:image/png;base64,{b64}"/>\n'
        f'{overlay_after}</svg>\n'
    )
    out_path = Path(out_svg)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(svg, encoding="utf-8")
    return summary


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description="Package a white-background illustration into a 256x256 die-cut sticker cursor SVG.")
    ap.add_argument("src_img")
    ap.add_argument("out_svg")
    ap.add_argument("--box", default="16,16,224,224")
    ap.add_argument("--white-r", type=float, default=9.5)
    ap.add_argument("--rim-r", type=float, default=12.2)
    ap.add_argument("--rim-hex", default="BDD6EE")
    ap.add_argument("--thresh", type=int, default=236)
    ap.add_argument("--size", type=int, default=512)
    ap.add_argument("--no-halo", action="store_true")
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
        size=args.size,
        no_halo=args.no_halo,
    )
