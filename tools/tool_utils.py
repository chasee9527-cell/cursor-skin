"""Shared skin discovery, cross-platform SVG rendering, and optional native macOS helpers."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def is_macos():
    return sys.platform == "darwin"


def list_skin_ids():
    return sorted(
        p.name
        for p in (ROOT / "skins").iterdir()
        if p.is_dir() and not p.name.startswith("_") and (p / "skin.json").is_file()
    )


def ensure_helper(name):
    """Compile a native macOS Objective-C helper binary if missing or stale."""
    if not is_macos():
        raise RuntimeError(f"Native helper '{name}' is macOS-only; use the cross-platform backend on {sys.platform}.")
    source = ROOT / "tools" / (name + ".m")
    binary = ROOT / "tools" / name
    if not binary.exists() or binary.stat().st_mtime < source.stat().st_mtime:
        print(f"Compiling {binary.relative_to(ROOT)}", flush=True)
        subprocess.run(
            ["clang", "-O2", "-fobjc-arc", "-framework", "Cocoa", str(source), "-o", str(binary)],
            check=True,
        )
    return str(binary)


def render_svg_jobs(jobs):
    """Render a batch of SVG -> PNG jobs on macOS, Windows, or Linux.

    Each job dict accepts: {"svg": path, "out": path, "size": int} or {"width": int, "height": int}, optional "bg": "#RRGGBB".
    Backend selection (override via CURSORSKIN_RENDERER=coresvg|browser):
      - macOS: prefers native CoreSVG (tools/svg2png) when clang or binary is available, falls back to headless browser.
      - Windows / Linux: uses zero-dependency headless Edge/Chrome (tools/browser_worker.py).
    """
    if not jobs:
        return
    mode = os.environ.get("CURSORSKIN_RENDERER", "auto").strip().lower()
    use_coresvg = False
    if mode == "coresvg":
        use_coresvg = True
    elif mode == "auto" and is_macos() and ((ROOT / "tools" / "svg2png").exists() or shutil.which("clang")):
        use_coresvg = True

    if use_coresvg:
        svg2png = ensure_helper("svg2png")
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8") as tf:
            json.dump(jobs, tf)
            jpath = tf.name
        try:
            subprocess.run([svg2png, jpath], check=True)
        finally:
            os.unlink(jpath)
        return

    from browser_worker import render_svg_jobs_via_browser
    render_svg_jobs_via_browser(jobs)
