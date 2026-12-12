#!/usr/bin/env python3
"""Bake the clothing mask for the base character (run once; output is committed).

The CC0 base body has no clothes, so we paint them on: every triangle of the body
mesh is assigned to a garment by the bone that moves it most, then filled into a
mask texture in the mesh's UV layout:
  red   = top (hoodie): spine, clavicles, upper and lower arms
  green = pants: pelvis, thighs, calves
  blue  = shoes: feet and toes
  black = skin (head, neck, hands)
The character shader (assets/characters/clothed.gdshader) colours each channel.

Usage: python3 tools/bake_clothing_mask.py assets/characters/body/Superhero_Male_FullBody.gltf out.png
"""
import json, os, sys
import numpy as np
import cv2

HEM_FRAC = 0.56      # top ends at this fraction of the body height (waist)
TYPES = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
COUNTS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def accessor(g, buf, idx):
    a = g["accessors"][idx]
    v = g["bufferViews"][a["bufferView"]]
    dt = np.dtype(TYPES[a["componentType"]])
    n = COUNTS[a["type"]]
    start = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    stride = v.get("byteStride", dt.itemsize * n)
    raw = np.frombuffer(buf, dtype=np.uint8, count=stride * (a["count"] - 1) + dt.itemsize * n, offset=start)
    out = np.lib.stride_tricks.as_strided(raw, shape=(a["count"], dt.itemsize * n), strides=(stride, 1)).copy()
    return out.view(dt).reshape(a["count"], n)


def garment(bone):
    b = bone.lower()
    if b.startswith(("head", "neck")):
        return 0
    if b.startswith(("hand", "index", "middle", "ring", "pinky", "thumb")):
        return 0
    if b.startswith(("foot", "ball")):
        return 3
    if b.startswith(("thigh", "calf", "pelvis", "root")):
        return 2
    return 1          # spine, clavicle, upperarm, lowerarm


def main(path, out, size=1024):
    g = json.load(open(path))
    buf = open(os.path.join(os.path.dirname(path), g["buffers"][0]["uri"]), "rb").read()
    joints = g["skins"][0]["joints"]
    names = [g["nodes"][j]["name"] for j in joints]
    mask = np.zeros((size, size, 3), np.uint8)
    colors = {1: (0, 0, 255), 2: (0, 255, 0), 3: (255, 0, 0)}     # BGR: red top, green pants, blue shoes
    for mesh in g["meshes"]:
        for prim in mesh["primitives"]:
            mat = g["materials"][prim["material"]]["name"]
            if "Superhero" not in mat:
                continue      # hair, eyes
            at = prim["attributes"]
            uv = accessor(g, buf, at["TEXCOORD_0"]).astype(np.float32)
            jo = accessor(g, buf, at["JOINTS_0"])
            we = accessor(g, buf, at["WEIGHTS_0"]).astype(np.float32)
            if we.dtype != np.float32 or we.max() > 1.5:
                we = we / 255.0
            idx = accessor(g, buf, prim["indices"]).reshape(-1, 3)
            pos = accessor(g, buf, at["POSITION"]).astype(np.float32)
            # Per-vertex share of each garment (skin, top, pants, shoes) from bone weights.
            share = np.zeros((len(uv), 4), np.float32)
            for k in range(4):
                for v in range(len(uv)):
                    share[v, garment(names[jo[v][k]])] += we[v][k]
            px = np.stack([uv[:, 0] * size, uv[:, 1] * size], axis=1)
            hem_y = HEM_FRAC * pos[:, 1].max()
            for tri in idx:
                p = px[tri]
                x0, y0 = np.floor(p.min(axis=0)).astype(int)
                x1, y1 = np.ceil(p.max(axis=0)).astype(int)
                x0, y0 = max(x0, 0), max(y0, 0)
                x1, y1 = min(x1, size - 1), min(y1, size - 1)
                if x1 < x0 or y1 < y0:
                    continue
                xs, ys = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
                a, b, c = p
                den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
                if abs(den) < 1e-9:
                    continue
                l0 = ((b[1] - c[1]) * (xs - c[0]) + (c[0] - b[0]) * (ys - c[1])) / den
                l1 = ((c[1] - a[1]) * (xs - c[0]) + (a[0] - c[0]) * (ys - c[1])) / den
                l2 = 1 - l0 - l1
                inside = (l0 >= -0.02) & (l1 >= -0.02) & (l2 >= -0.02)
                if not inside.any():
                    continue
                sh = l0[..., None] * share[tri[0]] + l1[..., None] * share[tri[1]] + l2[..., None] * share[tri[2]]
                y = l0 * pos[tri[0], 1] + l1 * pos[tri[1], 1] + l2 * pos[tri[2], 1]
                lab = np.argmax(sh, axis=-1)
                # Straight hem: the top ends at the waist whatever the bones say.
                lab = np.where((lab == 1) & (y < hem_y), 2, lab)
                lab = np.where((lab == 2) & (y >= hem_y) & (sh[..., 2] < 0.95), 1, lab)
                region = mask[y0:y1 + 1, x0:x1 + 1]
                for k, col in colors.items():
                    sel = inside & (lab == k)
                    region[sel] = col
                region[inside & (lab == 0)] = (0, 0, 0)
    # Fill small skin holes inside a garment (the navel).
    for ch in range(3):
        layer = mask[:, :, ch]
        closed = cv2.morphologyEx(layer, cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (41, 41)))
        hole = (closed > 0) & (mask.sum(axis=2) == 0)
        n, lbl, stats, _ = cv2.connectedComponentsWithStats(hole.astype(np.uint8))
        for i in range(1, n):
            if stats[i, cv2.CC_STAT_AREA] < 2500:
                mask[lbl == i, ch] = 255
    # Grow the islands a few pixels so seams don't show skin through mip-maps.
    grown = cv2.dilate(mask, np.ones((5, 5), np.uint8))
    empty = mask.sum(axis=2) == 0
    mask[empty] = grown[empty]
    cv2.imwrite(out, mask)
    print("wrote", out)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
