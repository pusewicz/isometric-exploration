import math
import random

import bpy
from mathutils import Matrix, Vector, noise

import pixel
from parts import box, crust, cylinder, finish, ground, group, jar, lathe, loft, mats, outward, ring, rivets, soften, tube
from world import HAND, HAND_ROOM, SOCKET, block_box, block_circle, is_free

RING = (7.2, 7.0)
STONES = ((62, 7.3, 2.1), (118, 6.7, 2.0), (28, 6.0, 1.9), (152, 5.6, 1.8), (186, 4.7, 1.7))
STUMP, FALLEN = -38, 222
AVENUE = ((-14.6, 0.7), (-17.4, 1.1), (-20.4, 1.6))
AVENUE_ROOM = 2.5
FAR = ((-9.5, -45.5, 11.0, 3.4), (-17.5, -52.0, 13.0, 3.8), (3.0, -54.0, 15.0, 4.4))
LEAN = 3.5
SIGN = 0.30
VOXEL = 0.085


def ring_place(angle):
    a = math.radians(angle)
    return HAND[0] + math.cos(a) * RING[0], HAND[1] - math.sin(a) * RING[1]


def turn_to_hand(x, z):
    return math.degrees(math.atan2(HAND[0] - x, HAND[1] - z))


def slab(height, wide, thick, seed, broken=False):
    sections = []
    count = max(round(height / 0.45), 4)
    for k in range(count + 1):
        t = k / count
        narrow = 1 - 0.16 * t
        w, d, edge = wide / 2 * narrow, thick / 2 * narrow, 0.09
        points = []
        for px, py in ((-w + edge, -d), (w - edge, -d), (w, -d + edge), (w, d - edge), (w - edge, d), (-w + edge, d), (-w, d - edge), (-w, -d + edge)):
            chip = noise.noise(Vector((px * 1.7 + seed * 5.1, py * 1.7, t * height * 1.3)))
            back = 0.5 if py < 0 else 1.0
            z = -0.5 + (height + 0.5) * t
            if k == count:
                z += (0.75 * noise.noise(Vector((px * 2.3, py * 2.3, seed))) if broken else 0.0) + px * 0.22
            points.append(Vector((px + 0.07 * chip * back, py + 0.05 * chip * back, z)))
        sections.append(points)
    return loft("slab", sections, "slab")


def face_at(height, wide, thick, z):
    return -thick / 2 * (1 - 0.16 * (z + 0.5) / (height + 0.5)) - 0.035


def circle(radius, thick, mat, at):
    turns = [math.tau * k / 6 - math.pi / 2 for k in range(7)]
    kept = random.getstate()
    made = outward(lathe("circle", [(radius + math.cos(a) * thick, math.sin(a) * thick) for a in turns], mat, 32, tuple(at), (90, 0, 0), sharp=180))
    random.setstate(kept)
    made.data.color_attributes.remove(made.data.color_attributes["Paint"])
    return pixel.paint(made, lambda co, normal: 1.0)


def sign(height, wide, thick, level, mat="vein"):
    middle = 0.9 + (height - 2.0) * level
    at = lambda z: Vector((0, face_at(height, wide, thick, z), z))
    parts = [tube("line", [at(z) for z in (0.12, middle - SIGN)], 0.035, mat, 4), tube("line", [at(z) for z in (middle + SIGN, height - 0.45)], 0.035, mat, 4)]
    return parts + [circle(SIGN, 0.04, mat, at(middle))]


def make_stones():
    for index, (angle, height, wide) in enumerate(STONES):
        x, z = ring_place(angle)
        turn = turn_to_hand(x, z)
        thick = wide * 0.42
        group(f"tall_monolith_{index}", [slab(height, wide, thick, index)], (x, z), turn, 0, (LEAN, 0))
        group(f"whisper_{index}", sign(height, wide, thick, (index + 1) / (len(STONES) + 1)), (x, z), turn, 0, (LEAN, 0))
        block_box(x, z, wide, thick, turn)
    x, z = ring_place(STUMP)
    group("prop_monolith_stump", [slab(1.25, 1.8, 0.8, 11, True)], (x, z), turn_to_hand(x, z), 0, (-4, 3))
    block_box(x, z, 1.8, 0.8, turn_to_hand(x, z), low=True)
    for k in range(7):
        piece = pixel.box(f"prop_monolith_chip_{k}", [random.uniform(0.2, 0.55) for _ in range(3)], mats["slab"][0], ground(x + random.gauss(0.5, 0.8), z + random.gauss(0.9, 0.5), -0.08), [random.uniform(-35, 35) for _ in range(3)], 0.04)
        finish(piece, "slab")
    x, z = ring_place(FALLEN)
    turn = turn_to_hand(x, z) + 40
    fallen = pixel.join("prop_monolith_fallen", [slab(4.6, 1.8, 0.8, 7), *sign(4.6, 1.8, 0.8, 0.5, "dark")])
    fallen.location = ground(x + 0.9, z - 0.3, 0.30)
    fallen.rotation_euler = (math.radians(-86), math.radians(5), math.radians(turn + 180))
    a = math.radians(turn + 180)
    middle = (x + 0.9 - math.sin(a) * 2.2, z - 0.3 - math.cos(a) * 2.2)
    block_box(*middle, 1.8, 4.8, turn, low=True)


def make_socket():
    turn = turn_to_hand(*SOCKET)
    rim = [box("rim", (2.5, 0.34, 0.2), "statue", (0, side * 0.72, -0.05), (side * 3, 0, side), 0.03) for side in (-1, 1)]
    rim += [box("rim", (0.34, 1.1, 0.22), "statue", (side * 1.08, 0, -0.05), (0, side * 3, side), 0.03) for side in (-1, 1)]
    rim.append(box("pit", (1.9, 1.15, 0.06), "dark", (0, 0, -0.02)))
    group("prop_socket", rim, SOCKET, turn)
    group("whisper_socket", [tube("line", [(-0.75, 0, 0.05), (0.75, 0, 0.05)], 0.035, "vein", 4)], SOCKET, turn)
    block_box(*SOCKET, 2.5, 1.7, turn, 0.1, low=True)


def make_avenue():
    for index, (z, height) in enumerate(AVENUE):
        for side in (-1, 1):
            middle = 2.5 + 0.1 * index
            x = middle + side * AVENUE_ROOM
            wide = 0.6 + height * 0.2
            name = f"prop_way_{index}_{side + 1}"
            made = slab(height, wide, 0.42, index * 2 + side + 20)
            if (index, side) == (1, 1):
                group(name, [made], (x, z), 35, 0.16, (-84, 0))
            else:
                group(name, [made], (x, z), turn_to_hand(x, z) + random.uniform(-6, 6), 0, (random.uniform(-3, 5), random.uniform(-5, 5)))
            block_box(x, z, wide, 0.42, 0, 0.15, low=True)


def make_far():
    for index, (x, z, height, wide) in enumerate(FAR):
        block_circle(x, z, wide / 2)
        group(f"tall_far_{index}", [slab(height, wide, wide * 0.4, index + 40)], (x, z), turn_to_hand(x, z), 0, (LEAN, 0))


HAND_SCALE = 1.12
EYE = Vector((0.12, -0.62, 2.20))
EYE_DEPTH, EYE_ROOM = 0.05, 0.42
FINGERS = (("fore", -0.99, 2.75, 0.33, -8), ("long", -0.32, 3.15, 0.34, -2), ("band", 0.35, 2.90, 0.33, 4), ("small", 0.96, 2.2, 0.28, 12))


def finger_way(x, length, spread, curl=(0, 13, 17)):
    at, lean = Vector((x, -0.02, 3.55)), 4.0
    way = [at.copy()]
    a = math.radians(spread)
    for part, bend in zip((0.46, 0.30, 0.24), curl):
        lean += bend
        tilt = math.radians(lean)
        step = Vector((math.sin(a) * math.cos(tilt), -math.sin(tilt), math.cos(a) * math.cos(tilt))) * length * part
        way += [at + step * 0.5, at + step]
        at = at + step
    return way


def finger_shape(way, radius):
    swell = (1.10, 0.96, 1.02, 0.90, 0.93, 0.84, 0.66)
    return [radius * value for value in swell[:len(way)]]


def remeshed(parts):
    made = pixel.join("hand", parts)
    for kind, values in (("REMESH", {"mode": "VOXEL", "voxel_size": VOXEL, "use_smooth_shade": True}), ("SMOOTH", {"factor": 0.5, "iterations": 5})):
        modifier = made.modifiers.new(kind, kind)
        for name, value in values.items():
            setattr(modifier, name, value)
    bpy.context.view_layer.update()
    data = bpy.data.meshes.new_from_object(made.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    made.modifiers.clear()
    made.data = data
    data.materials.clear()
    data.materials.append(mats["statue"][0])
    return made


def segment_away(p, a, b):
    side = b - a
    t = min(max((p - a).dot(side) / side.length_squared, 0), 1)
    return (p - a - side * t).length


def make_hand():
    sections = []
    for z, wide, deep, shift in ((-0.8, 0.86, 0.70, 0.05), (0.3, 0.84, 0.66, 0.05), (0.9, 0.92, 0.62, 0.03), (1.4, 1.14, 0.62, 0), (2.1, 1.28, 0.58, 0), (2.9, 1.32, 0.52, 0), (3.5, 1.28, 0.44, 0), (3.75, 1.12, 0.32, 0)):
        around = []
        for k in range(24):
            a = math.tau * k / 24
            c, s = math.cos(a), math.sin(a)
            around.append(Vector((math.copysign(abs(c) ** 0.7, c) * wide + shift, math.copysign(abs(s) ** 0.8, s) * deep, z)))
        sections.append(around)
    parts = [loft("palm", sections, "statue")]
    ways = {name: finger_way(x, length, spread) for name, x, length, _, spread in FINGERS}
    for name, _, _, radius, _ in FINGERS:
        way = ways[name][:4] if name == "small" else ways[name]
        parts.append(tube("finger", way, finger_shape(way, radius), "statue", 16))
        if name != "small":
            parts.append(pixel.ball("tip", radius * 0.74, mats["statue"][0], 3, way[-1]))
    thumb = [Vector(p) for p in ((-0.75, -0.18, 1.35), (-1.35, -0.42, 2.0), (-1.86, -0.62, 2.70), (-2.16, -0.76, 3.30), (-2.28, -0.92, 3.85))]
    parts += [tube("thumb", thumb, [0.55, 0.47, 0.36, 0.36, 0.26], "statue", 16), pixel.ball("tip", 0.28, mats["statue"][0], 3, thumb[-1])]
    parts.append(pixel.ball("mount", 0.72, mats["statue"][0], 3, (-0.72, -0.28, 1.75), scale=(0.9, 0.62, 1.25)))
    parts.append(pixel.ball("heel", 0.66, mats["statue"][0], 3, (0.68, -0.26, 1.85), scale=(0.8, 0.55, 1.35)))
    made = remeshed(parts)

    creases = [[(-0.25, 1.15), (-0.18, 1.9), (-0.55, 2.55), (-1.20, 2.85)], [(-1.15, 3.05), (-0.45, 2.85), (0.35, 2.45), (0.95, 1.95)], [(1.25, 2.75), (0.55, 2.95), (-0.10, 3.25)]]
    lines = [(Vector((*a, 0)), Vector((*b, 0))) for crease in creases for a, b in zip(crease, crease[1:])]
    joints = [(way[k], (way[min(k + 1, len(way) - 1)] - way[k - 1]).normalized()) for name, way in ways.items() for k in ((2, 4) if name != "small" else (2,))]
    cuts = []
    for vertex in made.data.vertices:
        co = vertex.co
        cut = 0.0
        if vertex.normal.y < -0.35 and co.z < 3.5:
            flat = Vector((co.x, co.z, 0))
            cut = max(0.0, 1 - min(segment_away(flat, a, b) for a, b in lines) / 0.12)
        for at, way in joints:
            offset = co - at
            if offset.length < 0.6 and vertex.normal.y < 0.2:
                cut = max(cut, 0.4 - abs(offset.dot(way)) / 0.20)
        wear = noise.noise(co * 0.8 + Vector((3, 1, 7)))
        crack = abs(noise.noise(co * 0.9 + Vector((20, 5, 1))))
        split = max(0.0, 1 - crack / 0.022) * (wear > 0.02)
        cuts.append((cut, split, wear))
    moved = [vertex.co - vertex.normal * (0.075 * cut + 0.05 * split - 0.03 * wear) for vertex, (cut, split, wear) in zip(made.data.vertices, cuts)]
    for vertex, place in zip(made.data.vertices, moved):
        vertex.co = place
    for vertex in made.data.vertices:
        if vertex.co.y < EYE.y + EYE_DEPTH and math.hypot(vertex.co.x - EYE.x, vertex.co.z - EYE.z) < EYE_ROOM:
            vertex.co.y = EYE.y + EYE_DEPTH
    finish(made, "statue", False)
    layer = made.data.color_attributes.get("Paint")
    for polygon in made.data.polygons:
        for loop in polygon.loop_indices:
            index = made.data.loops[loop].vertex_index
            cut, split, wear = cuts[index]
            height = made.data.vertices[index].co.z
            tide = min(max((height - 1.15 - 0.35 * wear) / 0.25, 0), 1)
            value = (0.98 + 0.18 * wear) * (1 - 0.45 * max(cut, split)) * (0.62 + 0.38 * tide)
            layer.data[loop].color = (value, value * (1.0 - 0.02 * (1 - tide)), value * (1 - 0.05 * (1 - tide)), 1)
    way = ways["band"]
    around = (way[1] - way[0]).to_track_quat("Z", "Y")
    band = ring("ring", 0.375, -0.10, "plate_ochre", 0.20, 0.05, 28)
    stone = box("ring_stone", (0.30, 0.16, 0.24), "slab", (0, -0.42, -0.12), bevel=0.04)
    for one in (band, stone):
        one.matrix_world = Matrix.LocRotScale(way[1], around, None) @ one.matrix_world
    rim = lathe("eye_rim", [(0.30, -0.10), (0.44, -0.10), (0.46, 0.02), (0.42, 0.06), (0.36, 0.05), (0.34, -0.02), (0.0, -0.02)], "slab", 32, tuple(EYE), (90, 0, 0))
    spots = []
    for k in range(260):
        a, z = random.uniform(0, math.tau), 1.25 * random.random() ** 1.8
        out = Vector((math.cos(a), math.sin(a), 0))
        if noise.noise(Vector((out.x * 2, out.y * 2, z * 1.5))) > -0.15:
            spots.append((Vector((out.x * 0.90 + 0.04, out.y * 0.67, z)), out + Vector((0, 0, 0.3))))
    turn, tilt = 14, -9
    group("tall_hand", [made, band, stone, rim, crust("crust", spots, 0.03, 0.09)], HAND, turn, 0, (tilt, 0))
    group("whisper_palm", [circle(0.24, 0.045, "vein", EYE + Vector((0, -0.03, 0)))], HAND, turn, 0, (tilt, 0))
    pixel.marker("mark_hand", ground(HAND[0] + 0.1, HAND[1] + 1.5, 2.3))
    for name in ("tall_hand", "whisper_palm"):
        bpy.data.objects[name].scale = (HAND_SCALE, HAND_SCALE, HAND_SCALE)
    block_circle(*HAND, HAND_ROOM - 0.3)
    tip = [tube("tip", [(0, -0.55, 0), (0, -0.1, 0.02), (0, 0.45, 0)], [0.29, 0.29, 0.22], "statue", 14), pixel.ball("end", 0.235, mats["statue"][0], 3, (0, 0.45, 0))]
    group("prop_hand_tip", [soften(finish(remeshed(tip), "statue"))], (HAND[0] + 2.1, HAND[1] + 1.5), 58, 0.16)
    block_circle(HAND[0] + 2.1, HAND[1] + 1.5, 0.35, low=True)
    for k, (dx, dz) in enumerate(((-0.75, 1.75), (-0.35, 2.05), (0.15, 1.9), (0.75, 2.1))):
        made = jar("gift", 0.10 + 0.02 * (k % 2), 0.20 + 0.06 * (k % 3), (0, 0, 0), ("jar", "plate_ochre", "bone", "plate_red")[k], k % 2 == 0)
        group(f"prop_gift_{k}", made, (HAND[0] + dx, HAND[1] + dz), k * 40)


def clear_circle():
    for made in list(bpy.data.objects):
        away = math.hypot(made.location.x - HAND[0], made.location.y + HAND[1])
        if made.name.startswith("prop_litter_") and away < RING[1] - 1:
            bpy.data.objects.remove(made)


def make_growth():
    grass, rocks = bpy.data.objects["grass_tuft"], [bpy.data.objects[f"rock_{k}"] for k in range(5)]
    feet = [ring_place(angle) for angle, _, _ in STONES] + [ring_place(STUMP), ring_place(FALLEN)]
    for index in range(150):
        source, low, high = (grass, 0.35, 0.9) if index % 3 == 0 else (rocks[index % 5], 0.12, 0.7)
        for _ in range(30):
            x, z = random.uniform(-27, 27), random.uniform(-54, -24)
            if index % 5 == 0:
                foot = random.choice(feet)
                x, z = foot[0] + random.gauss(0, 1.0), foot[1] + random.gauss(0, 0.7)
            swept = math.hypot(x - HAND[0], z - HAND[1]) < RING[1] - 1
            if not swept and is_free(x, z, 0) and abs(x - 2.5) > 1.2:
                break
        else:
            continue
        size = random.uniform(low, high)
        height = (index % 12) * 0.0016 if source is grass else -0.05 * size
        pixel.place(source, f"prop_north_{index}", ground(x, z, height), (0, 0, random.uniform(0, 360)), size)


def make():
    for index, action in enumerate((clear_circle, make_stones, make_socket, make_avenue, make_far, make_hand, make_growth)):
        random.seed(f"{action.__name__} {index}")
        action()
