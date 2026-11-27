#!/usr/bin/env python3
"""Validate cursor skin manifests and SVG resources."""
import argparse
import json
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from tool_utils import ROOT, list_skin_ids

SLOTS = set('Arrow IBeam Hand Wait No SizeWE SizeNS SizeNWSE SizeNESW SizeAll Crosshair NWPen Help AppStarting UpArrow'.split())
STANDARD_MAC_SLOTS = {
    'Arrow': ['com.apple.coregraphics.ArrowS', 'com.apple.coregraphics.Arrow'],
    'IBeam': ['com.apple.coregraphics.IBeamS', 'com.apple.coregraphics.IBeam', 'com.apple.coregraphics.IBeamXOR', 'com.apple.cursor.26'],
    'Hand': ['com.apple.cursor.13'],
    'Wait': ['com.apple.coregraphics.Wait'],
    'No': ['com.apple.cursor.3', 'com.apple.cursor.25'],
    'SizeWE': ['com.apple.cursor.17', 'com.apple.cursor.18', 'com.apple.cursor.19', 'com.apple.cursor.27', 'com.apple.cursor.28', 'com.apple.cursor.38'],
    'SizeNS': ['com.apple.cursor.21', 'com.apple.cursor.22', 'com.apple.cursor.23', 'com.apple.cursor.31', 'com.apple.cursor.32', 'com.apple.cursor.36'],
    'SizeAll': ['com.apple.coregraphics.Move', 'com.apple.cursor.11', 'com.apple.cursor.39'],
    'SizeNWSE': ['com.apple.cursor.33', 'com.apple.cursor.34', 'com.apple.cursor.35'],
    'SizeNESW': ['com.apple.cursor.29', 'com.apple.cursor.30', 'com.apple.cursor.37'],
    'Crosshair': ['com.apple.cursor.20', 'com.apple.cursor.7'],
    'NWPen': [],
    'Help': ['com.apple.cursor.40'],
    'AppStarting': ['com.apple.cursor.4'],
    'UpArrow': ['com.apple.cursor.24', 'com.apple.coregraphics.ArrowCtx'],
}
COLORS = ('ink', 'accent', 'cream', 'stickerBg', 'canvasBg', 'cardBg')
ID = re.compile(r'^[a-z0-9]+(?:-[a-z0-9]+)*$')
UNSAFE_NAME_CHARS = re.compile(r'[<>:"/\\|?*\x00-\x1f]')

def validate(path, check_folder=False):
    path = Path(path)
    issues = []
    def add(level, field, message, hint):
        issues.append(dict(level=level, path=str(field), message=message, hint=hint))
    manifest = path / 'skin.json'
    try:
        skin = json.loads(manifest.read_text(encoding='utf-8'))
        if not isinstance(skin, dict): raise ValueError('root must be an object')
    except (OSError, ValueError) as e:
        add('error', manifest, str(e), 'Provide a valid JSON object in skin.json.')
        return issues
    for key in ('id', 'name', 'subtitle', 'tagline', 'version', 'palette', 'defaultLogicalSize', 'cursors'):
        if key not in skin: add('error', key, 'required field missing', 'Add this field to skin.json.')
    for key in ('id', 'name', 'subtitle', 'tagline', 'version'):
        if not isinstance(skin.get(key), str) or not skin[key].strip():
            add('error', key, 'must be a nonempty string', 'Provide a nonempty string.')
    sname = skin.get('name')
    if isinstance(sname, str) and sname.strip():
        if UNSAFE_NAME_CHARS.search(sname) or sname.strip() in ('.', '..') or '..' in sname:
            add('error', 'name', 'contains unsafe path characters', 'Remove path separators, "..", or Windows-reserved filename characters.')
    sid = skin.get('id')
    if not isinstance(sid, str) or not ID.fullmatch(sid): add('error', 'id', 'invalid skin ID', 'Use lowercase letters and digits separated by single hyphens.')
    elif check_folder and sid != path.name: add('error', 'id', 'does not match folder name', f'Set id to {path.name}.')
    palette = skin.get('palette')
    for key in COLORS:
        if not isinstance(palette, dict) or not isinstance(palette.get(key), str) or not re.fullmatch(r'#[0-9a-fA-F]{6}', palette[key]):
            add('error', 'palette.' + key, 'missing or invalid color', 'Provide a #RRGGBB color.')
    size = skin.get('defaultLogicalSize')
    if isinstance(size, bool) or not isinstance(size, (int, float)) or not 28 <= size <= 64:
        add('error', 'defaultLogicalSize', 'must be in 28..64', 'Choose a logical size between 28 and 64.')
    cursors = skin.get('cursors')
    if not isinstance(cursors, list):
        add('error', 'cursors', 'must be an array', 'Provide the 15 standard cursor states.')
        return issues
    seen = {'id': set(), 'winFile': set(), 'winSlot': set(), 'macIds': set()}
    checked = set()
    for i, c in enumerate(cursors):
        prefix = f'cursors[{i}]'
        if not isinstance(c, dict):
            add('error', prefix, 'must be an object', 'Provide a cursor object.'); continue
        for field in ('id', 'winFile', 'winSlot'):
            value = c.get(field)
            if not isinstance(value, str) or not value:
                add('error', prefix+'.'+field, 'must be a nonempty string', 'Provide this field.')
            elif value in seen[field]: add('error', prefix+'.'+field, f'duplicate {value}', 'Use a unique value.')
            else: seen[field].add(value)
        for text_field in ('label', 'caption'):
            val = c.get(text_field)
            if not isinstance(val, str) or not val.strip():
                add('error', prefix+'.'+text_field, 'must be a nonempty string', f'Provide a human-readable {text_field}.')
        frames = c.get('frames')
        if frames is not None:
            if not isinstance(frames, list) or len(frames) < 2: add('error', prefix+'.frames', 'requires at least two frames', 'Provide two or more SVG frame names.')
            duration = c.get('frameDurationMs')
            if isinstance(duration, bool) or not isinstance(duration, (int, float)) or duration <= 0: add('error', prefix+'.frameDurationMs', 'must be positive', 'Set a positive frame duration in milliseconds.')
        suffix = '.ani' if frames is not None else '.cur'
        if not isinstance(c.get('winFile'), str) or not c['winFile'].lower().endswith(suffix) or Path(c['winFile']).name != c['winFile']:
            add('error', prefix+'.winFile', f'must be a filename ending in {suffix}', f'Use a safe {suffix} filename.')
        hot = c.get('hotspot')
        if not isinstance(hot, list) or len(hot) != 2 or any(isinstance(x, bool) or not isinstance(x, (int, float)) or not 0 <= x <= 255 for x in hot):
            add('error', prefix+'.hotspot', 'must contain two coordinates in 0..255', 'Set [x, y] inside the 256×256 canvas.')
        ids = c.get('macIds')
        if not isinstance(ids, list) or any(not isinstance(x, str) or not x for x in ids):
            add('error', prefix+'.macIds', 'must be a list of nonempty strings', 'Supply macOS slot names.'); ids = []
        if c.get('winSlot') != 'NWPen' and not ids: add('error', prefix+'.macIds', 'no macOS slot mapping', 'Map at least one macOS slot.')
        for mid in ids:
            if mid in seen['macIds']: add('error', prefix+'.macIds', f'duplicate {mid}', 'Map each macOS slot only once.')
            if not (mid.startswith('com.apple.coregraphics.') or mid.startswith('com.apple.cursor.')):
                add('warning', prefix+'.macIds', f'non-standard macOS slot identifier {mid!r}', 'Use standard com.apple.coregraphics.* or com.apple.cursor.* IDs.')
            seen['macIds'].add(mid)
        expected_mac = STANDARD_MAC_SLOTS.get(c.get('winSlot'))
        if expected_mac is not None:
            missing_mac = [m for m in expected_mac if m not in ids]
            if missing_mac:
                add('warning', prefix+'.macIds', f'missing recommended macOS slots: {missing_mac}', 'Include all recommended macOS aliases for complete system coverage.')
        for name in [c.get('file')] + (frames if isinstance(frames, list) else []):
            if not isinstance(name, str) or not name or Path(name).name != name or name in ('.', '..'):
                add('error', prefix+'.file/frames', f'invalid SVG name {name!r}', 'Use a filename stem under svg/.'); continue
            if name in checked: continue
            checked.add(name)
            svg = path / 'svg' / (name + '.svg')
            try:
                root = ET.parse(svg).getroot()
                if root.tag != '{http://www.w3.org/2000/svg}svg' and root.tag != 'svg': raise ValueError('root element is not svg')
                if root.get('viewBox', '').replace(',', ' ').split() != ['0', '0', '256', '256']: raise ValueError('viewBox must be 0 0 256 256')
                for group in root.iter():
                    if group.tag.split('}')[-1] == 'g' and 'silhouette' in group.get('id', '').lower() and any(e.tag.split('}')[-1] == 'use' for e in group.iter()):
                        add('warning', svg, 'silhouette group contains nested use', 'Inline referenced shapes for CoreSVG compatibility.')
            except (OSError, ET.ParseError, ValueError) as e:
                add('error', svg, str(e), 'Provide a valid SVG with viewBox="0 0 256 256".')
    missing, extra = SLOTS - seen['winSlot'], seen['winSlot'] - SLOTS
    if len(cursors) != 15 or missing or extra:
        add('error', 'cursors.winSlot', f'expected exactly 15 standard slots; missing={sorted(missing)}, extra={sorted(extra)}', 'Provide each standard Windows slot exactly once.')
    return issues

def main():
    p = argparse.ArgumentParser()
    g = p.add_mutually_exclusive_group(required=True)
    g.add_argument('skin_id', nargs='?'); g.add_argument('--all', action='store_true'); g.add_argument('--path')
    p.add_argument('--json', action='store_true')
    a = p.parse_args()
    paths = [(ROOT/'skins'/x, True) for x in list_skin_ids()] if a.all else [(Path(a.path), False)] if a.path else [(ROOT/'skins'/a.skin_id, True)]
    results = [{'skin': str(path), 'issues': validate(path, check)} for path, check in paths]
    if a.json: print(json.dumps(results, ensure_ascii=False, indent=2))
    else:
        for result in results:
            print(result['skin'])
            for issue in result['issues']: print(f"  {issue['level'].upper()} {issue['path']}: {issue['message']} Fix: {issue['hint']}")
        print(f"{sum(i['level']=='error' for r in results for i in r['issues'])} errors, {sum(i['level']=='warning' for r in results for i in r['issues'])} warnings")
    return int(any(i['level']=='error' for r in results for i in r['issues']))
if __name__ == '__main__': sys.exit(main())
