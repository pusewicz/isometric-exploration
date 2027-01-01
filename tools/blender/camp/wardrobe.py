import os
import struct
import sys

import numpy as np

sys.path[:0] = [os.path.join(os.path.dirname(os.path.realpath(__file__)), "..")]

import pack
import pixel

SOURCE = os.path.join(pixel.ROOT, "tools", "wardrobe", "people.wardrobe")
ROWS = np.dtype([("position", "<f4", 3), ("normal", "i1", 4), ("uv", "<f4", 2), ("color", "u1", 3), ("material", "u1"),
                 ("bones", "u1", 2), ("share", "u1"), ("spare", "u1")])
BONES = 20
SHARE_STEPS = 31
SHARE_WHOLE = 127


class Wardrobe:
    def __init__(self, path=SOURCE):
        with open(path, "rb") as file:
            data = file.read()
        assert data[:4] == b"SWD2", f"{path} is damaged or old"
        bones, clips, poses, slots, materials, pieces, vertices, indices = struct.unpack_from("<8I", data, 4)
        assert bones == BONES, "FIGURE_BONES in figure.slang and src/shared/pack.odin must agree with the wardrobe"
        at = 36

        def records(count, layout):
            nonlocal at
            size = struct.calcsize(layout)
            rows = [struct.unpack_from(layout, data, at + i * size) for i in range(count)]
            at += count * size
            return [(row[0].rstrip(b"\0").decode(), *row[1:]) for row in rows]

        records(bones, "<32s")
        self.clips = records(clips, "<32s2I")
        self.slots = [name for name, in records(slots, "<32s")]
        self.materials = [name for name, in records(materials, "<32s")]
        self.pieces = records(pieces, "<32s6I")
        self.poses = np.frombuffer(data, "<f4", poses * bones * 12, at).reshape(-1, 4)
        at += self.poses.nbytes
        self.vertices = np.frombuffer(data, ROWS, vertices, at)
        self.indices = np.frombuffer(data, "<u4", indices, at + self.vertices.nbytes)


def models(wardrobe, numbers):
    made = [pack.Model("figure_poses", [_pose_rows(wardrobe.poses)], np.zeros(0, np.int64), "wardrobe")]
    for name, _, _, first_index, index_count, first, count in wardrobe.pieces:
        vertices = _vertices(wardrobe, wardrobe.vertices[first:first + count], numbers)
        made.append(pack.Model(f"piece_{name}", [vertices], wardrobe.indices[first_index:first_index + index_count], "wardrobe"))
    return made


def _pose_rows(poses):
    rows = np.zeros(len(poses), pack.VERTEX)
    rows["position"] = poses[:, :3]
    rows["uv"][:, 0] = poses[:, 3]
    return rows


def _vertices(wardrobe, source, numbers):
    made = np.zeros(len(source), pack.VERTEX)
    for field in ("position", "normal", "uv"):
        made[field] = source[field]
    for index, name in enumerate(wardrobe.materials):
        mask = source["material"] == index
        made["material"][mask] = numbers[name]
        base = np.maximum(np.round(np.array(pixel.LOOKS[name]["color"]) * 255), 1)
        made["tone"][mask] = pixel.tone_bits(np.minimum(source["color"][mask] / base, pack.TONE_LIMIT))
    first, second = source["bones"].astype(np.uint32).T
    share = np.round(source["share"] / SHARE_WHOLE * SHARE_STEPS).astype(np.uint32)
    made["spare"] = first | (second & 7) << 5
    made["normal"][:, 3] = second >> 3 | share << 2
    return made


def write_data(wardrobe, root):
    def lines(rows):
        return "\n".join(f"  {row}," for row in rows)

    def table(pairs):
        width = max(len(name) for name, _ in pairs)
        return lines(f".{name.ljust(width)} = {value}" for name, value in pairs)

    slots = [slot.title() for slot in wardrobe.slots]
    pieces = [name.title() for name, *_ in wardrobe.pieces]
    hides = ["{" + ", ".join(f".{slot}" for bit, slot in enumerate(slots) if mask >> bit & 1) + "}" for _, _, mask, *_ in wardrobe.pieces]
    text = f"""package view

Slot :: enum u8 {{
{lines(slots)}
}}

Piece :: enum u8 {{
{lines(pieces)}
}}

Pose_Clip :: struct {{
  name:   string,
  first:  int,
  frames: int,
}}

@(rodata)
PIECE_MESHES := [Piece]string {{
{table([(piece, f'"piece_{name}"') for piece, (name, *_) in zip(pieces, wardrobe.pieces)])}
}}

@(rodata)
PIECE_SLOTS := [Piece]Slot {{
{table([(piece, f".{slots[slot]}") for piece, (_, slot, *_) in zip(pieces, wardrobe.pieces)])}
}}

@(rodata)
PIECE_HIDES := [Piece]bit_set[Slot] {{
{table(list(zip(pieces, hides)))}
}}

@(rodata)
POSE_CLIPS := [?]Pose_Clip {{
{lines(f'{{"{name}", {first}, {count}}}' for name, first, count in wardrobe.clips)}
}}
"""
    with open(os.path.join(root, "src", "view", "wardrobe_data.odin"), "w") as file:
        file.write(text)


def make():
    wardrobe = Wardrobe()
    pixel.add_models(models(wardrobe, {name: look["number"] for name, look in pixel.LOOKS.items()}))
    write_data(wardrobe, pixel.ROOT)


if __name__ == "__main__":
    folder = os.path.join(pixel.SCENES, "camp", "models")
    wardrobe = Wardrobe()
    pack.replace_last_part(folder, models(wardrobe, {name: index for index, name in enumerate(pack.material_names(folder))}))
    write_data(wardrobe, pixel.ROOT)
