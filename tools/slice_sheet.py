#!/usr/bin/env python3
"""
Cross-platform grid slicer + white-background die-cut sticker packager (Windows / macOS / Linux).

Turns an AI-generated white-background sprite sheet (e.g. 2x2 or 3x3 grid from Doubao / ChatGPT / Gemini)
into crisp 256x256 die-cut sticker SVGs ready for CursorSkin validation and dual-platform packaging.

Usage examples:
  python3 tools/slice_sheet.py raw/batch1.png --grid 2x2 --out-dir skins/my-skin/svg --names 01_arrow,02_ibeam,03_hand,04_wait
  python3 tools/slice_sheet.py raw/sheet16.png --grid 4x4 --out-dir skins/my-skin/svg --names 01_arrow,02_ibeam,...
"""
import argparse
import base64
import os
import tempfile
from pathlib import Path

from browser_worker import cutout_jobs_via_browser


def parse_grid(spec):
    parts = spec.lower().replace("*", "x").split("x")
    if len(parts) != 2:
        raise ValueError(f"Invalid --grid value {spec!r}; expected COLSxROWS such as 2x2 or 3x3.")
    cols, rows = int(parts[0]), int(parts[1])
    if cols < 1 or rows < 1:
        raise ValueError("Grid columns and rows must be >= 1.")
    return cols, rows


def wrap_png_as_svg(png_path, out_svg):
    b64 = base64.b64encode(Path(png_path).read_bytes()).decode("ascii")
    svg = (
        '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
        'viewBox="0 0 256 256" width="256" height="256">\n'
        f'  <image x="0" y="0" width="256" height="256" xlink:href="data:image/png;base64,{b64}"/>\n'
        '</svg>\n'
    )
    out_path = Path(out_svg)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(svg, encoding="utf-8")


def slice_and_pack(
    src_img,
    grid,
    out_dir,
    names,
    box="16,16,224,224",
    white_r=9.5,
    rim_r=12.2,
    rim_hex="BDD6EE",
    thresh=236,
    size=512,
    inset=0.02,
    no_halo=False,
):
    cols, rows = parse_grid(grid)
    total_cells = cols * rows
    if len(names) > total_cells:
        raise ValueError(f"Got {len(names)} names, but grid {cols}x{rows} only has {total_cells} cells.")
    box_vals = [float(x) for x in box.split(",")]
    if len(box_vals) != 4:
        raise ValueError("--box must be x,y,w,h in 256-coord space.")

    tmpdir = Path(tempfile.mkdtemp(prefix="cursorskin_slice_"))
    jobs = []
    out_svgs = []
    try:
        for idx, stem in enumerate(names):
            stem = stem.strip()
            if not stem or stem == "_":
                continue
            r, c = divmod(idx, cols)
            cw = 1.0 / cols
            ch = 1.0 / rows
            pad_x = cw * inset
            pad_y = ch * inset
            crop = [c * cw + pad_x, r * ch + pad_y, cw - 2 * pad_x, ch - 2 * pad_y]
            tmp_png = tmpdir / f"{stem}.png"
            jobs.append({
                "src": str(Path(src_img).resolve()),
                "out": str(tmp_png),
                "crop": crop,
                "box": box_vals,
                "white_r": white_r,
                "rim_r": rim_r,
                "rim_hex": rim_hex,
                "thresh": thresh,
                "size": size,
                "no_halo": no_halo,
            })
            out_svgs.append((tmp_png, Path(out_dir) / f"{stem}.svg"))

        cutout_jobs_via_browser(jobs)
        for tmp_png, out_svg in out_svgs:
            wrap_png_as_svg(tmp_png, out_svg)
            print(f"Packed: {out_svg}")
    finally:
        for f in tmpdir.glob("*"):
            f.unlink(missing_ok=True)
        if tmpdir.exists():
            tmpdir.rmdir()


def main():
    ap = argparse.ArgumentParser(description="Slice a white-background AI sprite grid into die-cut 256x256 cursor SVGs.")
    ap.add_argument("src_img", help="Input grid image (PNG/JPG/WebP) with pure #FFFFFF background.")
    ap.add_argument("--grid", required=True, help="Grid layout COLSxROWS, e.g. 2x2, 3x3, 4x4.")
    ap.add_argument("--out-dir", required=True, help="Target svg directory, e.g. skins/my-skin/svg.")
    ap.add_argument("--names", required=True, help="Comma-separated output SVG stems in row-major order (use '_' to skip a cell).")
    ap.add_argument("--box", default="16,16,224,224", help="Target placement box x,y,w,h in 256x256 space.")
    ap.add_argument("--white-r", type=float, default=9.5)
    ap.add_argument("--rim-r", type=float, default=12.2)
    ap.add_argument("--rim-hex", default="BDD6EE")
    ap.add_argument("--thresh", type=int, default=236)
    ap.add_argument("--size", type=int, default=512)
    ap.add_argument("--inset", type=float, default=0.02, help="Per-cell edge trim fraction (default 0.02) to remove grid borders.")
    ap.add_argument("--no-halo", action="store_true")
    args = ap.parse_args()
    slice_and_pack(
        args.src_img,
        args.grid,
        args.out_dir,
        [n.strip() for n in args.names.split(",")],
        box=args.box,
        white_r=args.white_r,
        rim_r=args.rim_r,
        rim_hex=args.rim_hex,
        thresh=args.thresh,
        size=args.size,
        inset=args.inset,
        no_halo=args.no_halo,
    )


if __name__ == "__main__":
    main()
