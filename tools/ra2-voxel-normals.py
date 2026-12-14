#!/usr/bin/env python3
"""Which normals table each original Red Alert 2 voxel (.vxl) was lit with, as facts for the original-art generator.

  python tools/ra2-voxel-normals.py --dir <folder of the original .vxl files> [--out tools/data/ra2-voxel-normals.json]

Every limb of a .vxl names its normals table in its last header byte: 2 = Tiberian Sun's 36 normals, 4 = Red Alert 2's
244. Westwood kept some Tiberian Sun models in RA2 (the Black Eagle, the Harrier, the Apocalypse, the Tank Destroyer,
the Osprey, the Grand Cannon, the Flak Track's barrel). OpenRA lights a model with ONE table per actor (RenderVoxels
NormalsPalette: normals or ts-normals), so a model read with the wrong table is lit from random directions: the Black
Eagle came out almost flat black (owner, 14 Dec 2026). The generator sets each original actor's table from these facts.
Names and numbers only: no art leaves the folder.
"""
import argparse
import json
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TABLES = {2: 'ts-normals', 4: 'normals'}


def limb_tables(data: bytes):
    if data[:16] != b'Voxel Animation\0':
        raise ValueError('not a voxel file')
    limbs, tailers, body = struct.unpack_from('<III', data, 20)
    tail = 802 + 28 * limbs + body
    return [data[tail + 92 * i + 91] for i in range(tailers)]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--dir', required=True)
    ap.add_argument('--out', default=str(ROOT / 'tools/data/ra2-voxel-normals.json'))
    a = ap.parse_args()
    facts = {}
    for f in sorted(Path(a.dir).glob('*.vxl')):
        name = f.stem.lower()
        if name.startswith('ea-'):
            name = name[3:]
        kinds = sorted(set(limb_tables(f.read_bytes())))
        if len(kinds) != 1 or kinds[0] not in TABLES:
            raise SystemExit(f'{f.name}: limbs on normals tables {kinds}')
        facts[name] = TABLES[kinds[0]]
    out = {'schema': 1, 'source': 'Each original .vxl limb header\'s normals byte (2 Tiberian Sun, 4 Red Alert 2), read by '
           'tools/ra2-voxel-normals.py from the original art extracted for the web build.', 'voxels': facts}
    Path(a.out).write_text(json.dumps(out, indent=1, sort_keys=True) + '\n', encoding='utf-8', newline='\n')
    print(f'{len(facts)} voxels, {sum(v == "ts-normals" for v in facts.values())} on the Tiberian Sun table -> {a.out}')


if __name__ == '__main__':
    main()
