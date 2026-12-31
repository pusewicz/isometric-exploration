import os
import struct

import numpy as np

NAME_SIZE = 32
TONE_LIMIT = 2.0
TONE_STEPS = 1023
POSE_STEPS = (1 << 14) - 1
STILL_UV = 1 / 2048
MOST_VERTICES = 1 << 16
VERTEX = np.dtype([("position", "<f4", 3), ("normal", "i1", 4), ("uv", "<f4", 2), ("tone", "<u4"),
                   ("material", "u1"), ("glow", "u1"), ("bend", "u1"), ("spare", "u1")])
LOOK = np.dtype([("uv", "<f4", 2), ("tone", "<u4"), ("material", "u1"), ("glow", "u1"), ("bend", "u1"), ("spare", "u1")])
assert VERTEX.itemsize == 32 and LOOK.itemsize == 16

PARTS = ("camp", "tinker", "keeper", "fight", "cat", "north", "east", "south", "cemetery", "ghost", "drifter", "diver", "lamplighter", "courier",
         "peddler", "beggar", "sounder", "doorman")
FIGHT_CLIPS = {"ready", "stalk", "shoot", "reload", "hurt", "fall", "charge"}
NORTH_END = -18.0


class Model:
    def __init__(self, name, poses, triangles):
        self.name, self.poses, self.triangles = name, poses, triangles


def _part(model, places):
    person, _, clip = model.name.partition("_")
    if person == "raider" or person == "drifter" and clip in FIGHT_CLIPS:
        return "fight"
    if person in PARTS[1:] and len(model.poses) > 1:
        return person
    if not places:
        return "camp"
    if all(name.startswith("yonder_south") for name, _ in places):
        return "south"
    if all(name.startswith("yonder") for name, _ in places):
        return "east"
    if all(z < NORTH_END for _, z in places):
        return "cemetery" if all(name.startswith("yard") for name, _ in places) else "north"
    return "camp"


def encode_name(text):
    encoded = text.encode()
    assert len(encoded) <= NAME_SIZE, f"{text} is too long"
    return encoded.ljust(NAME_SIZE, b"\0")


def _columns(rows):
    return rows.view("<u4").reshape(len(rows), -1).T.tobytes()


def _planes(values, low, high):
    span = np.where(high > low, high.astype(np.float64) - low, 1.0)
    steps = np.round((values.astype(np.float64) - low) / span * POSE_STEPS).astype(np.int32)
    moves = np.diff(steps, axis=0, prepend=0)
    moves[0] = np.diff(steps[0], axis=0, prepend=0)
    folded = (moves << 1 ^ moves >> 31).astype("<u2").transpose(2, 0, 1)
    return b"".join(part.astype("u1").tobytes() for axis in folded for part in (axis & 255, axis >> 8))


def _clip(poses):
    first = poses[0]
    looks = np.zeros(len(first), LOOK)
    for field in LOOK.names:
        looks[field] = first[field]
    for field in ("material", "glow", "bend"):
        assert (poses[field] == first[field]).all(), f"The poses change {field}"
    assert np.abs(_tones(poses["tone"]) - _tones(first["tone"])).max() < 0.05, "The poses change the tone"
    moving = np.flatnonzero((np.abs(poses["uv"] - first["uv"]) > STILL_UV).any(axis=(0, 2)))
    uvs = poses["uv"][:, moving]
    low, high = (uvs.min(axis=(0, 1)), uvs.max(axis=(0, 1))) if len(moving) else (np.zeros(2, "<f4"), np.zeros(2, "<f4"))
    places = poses["position"]
    normals = np.diff(poses["normal"][..., :3].astype(np.int16), axis=0, prepend=0).astype("i1").transpose(2, 0, 1)
    return b"".join((_columns(looks), struct.pack("<I4f", len(moving), *low, *high), moving.astype("<u2").tobytes(),
                     _planes(uvs, low, high), _planes(places, places.min(axis=(0, 1)), places.max(axis=(0, 1))), normals.tobytes()))


def _tones(bits):
    return np.stack([bits >> shift & TONE_STEPS for shift in (0, 10, 20)], axis=-1) * (TONE_LIMIT / TONE_STEPS)


def write(folder, looks, models, nodes):
    os.makedirs(folder, exist_ok=True)
    places = {}
    for name, mesh, rows in nodes:
        places.setdefault(mesh, []).append((name, rows[11]))
    homes = [PARTS.index(_part(model, places.get(index))) for index, model in enumerate(models)]
    files = [[b"PRT4"] for _ in PARTS]
    entries = [b""] * len(models)
    vertices, triangles = 0, 0
    for home in range(len(PARTS)):
        for index, model in enumerate(models):
            if homes[index] != home:
                continue
            count = len(model.poses[0])
            assert count <= MOST_VERTICES, f"{model.name} has too many vertices. Split it"
            for number, pose in enumerate(model.poses):
                low = pose["position"].min(axis=0) if count else np.zeros(3)
                high = pose["position"].max(axis=0) if count else np.zeros(3)
                entries[index] += struct.pack("<32s6I6f", encode_name(f"{model.name}#{number}" if number else model.name), triangles, len(model.triangles),
                                              vertices, count, len(model.poses) if number == 0 else 0, home, *low, *high)
                vertices += count
            files[home].append(model.triangles.astype("<u2").tobytes())
            files[home].append(_clip(np.stack(model.poses)) if len(model.poses) > 1 else _columns(model.poses[0]))
            triangles += len(model.triangles)
    head = struct.pack("<4s6I", b"PIX4", len(looks), len(PARTS), sum(len(model.poses) for model in models), len(nodes), vertices, triangles)
    first, numbers = 0, []
    for model in models:
        numbers.append(first)
        first += len(model.poses)
    rows = [struct.pack("<32si12f", encode_name(name), -1 if mesh < 0 else numbers[mesh], *rows) for name, mesh, rows in nodes]
    _write(folder, "index", [head, *map(encode_name, looks), *map(encode_name, PARTS), *entries, *rows])
    for part, chunks in zip(PARTS, files):
        _write(folder, part, chunks)
    sizes = {part: sum(map(len, chunks)) // 1024 for part, chunks in zip(PARTS, files)}
    print(f"PACK {folder}: {len(models)} models, {len(nodes)} nodes, {vertices} vertices, {sum(sizes.values())} KB: {sizes}")


def _write(folder, name, chunks):
    with open(os.path.join(folder, f"{name}.pack"), "wb") as file:
        file.writelines(chunks)
