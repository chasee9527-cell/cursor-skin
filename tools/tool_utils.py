"""Shared skin discovery and native helper compilation."""
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parent.parent

def list_skin_ids():
    return sorted(p.name for p in (ROOT / 'skins').iterdir()
                  if p.is_dir() and not p.name.startswith('_') and (p / 'skin.json').is_file())

def ensure_helper(name):
    source = ROOT / 'tools' / (name + '.m')
    binary = ROOT / 'tools' / name
    if not binary.exists() or binary.stat().st_mtime < source.stat().st_mtime:
        print(f'Compiling {binary.relative_to(ROOT)}', flush=True)
        subprocess.run(['clang', '-O2', '-fobjc-arc', '-framework', 'Cocoa', str(source), '-o', str(binary)], check=True)
    return str(binary)
