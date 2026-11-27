#!/usr/bin/env python3
"""Cross-platform master build: validate -> 5x3 verification sheet -> Windows packs -> macOS App (on macOS)."""
import argparse
import subprocess
import sys
from tool_utils import ROOT, is_macos


def main():
    parser = argparse.ArgumentParser()
    group = parser.add_mutually_exclusive_group()
    group.add_argument("skin_id", nargs="?")
    group.add_argument("--all", action="store_true")
    parser.add_argument("--skip-mac", action="store_true", help="Skip macOS CursorSkin.app packaging (auto-skipped on Windows/Linux).")
    args = parser.parse_args()
    selected = args.skin_id or "--all"
    for script in ("validate_skin.py", "verify_sheet.py", "build_pack.py"):
        print(f"==> tools/{script} {selected}", flush=True)
        subprocess.run([sys.executable, str(ROOT / "tools" / script), selected], check=True)
    if not args.skip_mac:
        if is_macos():
            print("==> tools/build_mac_app.py", flush=True)
            subprocess.run([sys.executable, str(ROOT / "tools" / "build_mac_app.py")], check=True)
        else:
            print(
                "==> Skipped tools/build_mac_app.py (non-macOS host). "
                "Windows cursor pack & 5x3 sheet are ready; skins/<id>/ can be imported directly into macOS CursorSkin.app.",
                flush=True,
            )
    print("Build complete.")


if __name__ == "__main__":
    main()
