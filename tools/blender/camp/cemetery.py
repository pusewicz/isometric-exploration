import math
import random

import bpy
from mathutils import Matrix, Vector, geometry, noise

import pixel
from east import LETTERS
from parts import box, cylinder, finish, ground, group, lathe, loft, mats, rivets, soften, tube
from world import (ROAD_HALF, ROAD_LINE, YARD_SIZE, YARD_TURN, YARD_WAYS, block_box, block_circle, blocked, is_free, path_distance, range_depth, road_away, yard_out,
                   yard_place)

WEST, EAST = -YARD_SIZE[0] / 2, YARD_SIZE[0] / 2
NORTH, SOUTH = -YARD_SIZE[1] / 2, YARD_SIZE[1] / 2
GATE = (0.0, SOUTH)
GATE_ROOM = 1.5
CRYPT = (-8.6, -5.6)
STATUE = (0.4, 0.4)
TREES = ((7.0, -7.4, 5.0, 1), (-10.6, -1.2, 4.6, 2), (10.4, 6.0, 4.2, 3), (-9.6, 7.4, 3.8, 4), (-4.2, -7.4, 3.4, 5))
TOMBS = (("aside", -4.4, -2.6, 4), ("snapped", 4.6, -2.6, -6), ("breached", -5.2, 3.4, 92), ("ajar", 5.8, 2.8, 86),
         ("leaning", -9.6, 3.6, -5), ("tipped", 9.2, -2.4, 14), ("ajar", 2.6, 6.2, 95))
PITS = ((9.4, -6.2, 3), (-6.2, 7.0, 90), (3.8, -6.6, -4))
FOG = ((-6.0, -4.0, 8.0), (6.0, -4.0, 8.0), (-6.0, 4.5, 8.0), (6.0, 4.5, 8.0))
SIGN = (13.9, -13.0)
SIGN_TEXT = "CEMETERY"
SIGN_BOARD = (3.0, 0.72, 1.36)
SIGN_LETTER = 0.44
BRUSH_CELL = 0.02
TOMB = (1.45, 2.9, 1.05)
SHELL = 0.17


def put(name, parts, at, turn=0, lift=0, tilt=(0, 0)):
    return group(name, parts, yard_place(*at), turn + YARD_TURN, lift, tilt)


def stand(source, name, at, rotate, size, lift=0):
    return pixel.place(source, name, ground(*yard_place(*at), lift), (rotate[0], rotate[1], rotate[2] + YARD_TURN), size)


def close_box(x, z, wide, deep, turn=0.0, room=0.3, low=False):
    block_box(*yard_place(x, z), wide, deep, turn + YARD_TURN, room, low)


def close_circle(x, z, radius, low=False):
    block_circle(*yard_place(x, z), radius, low)


def way_distance(x, z):
    return path_distance(*yard_place(x, z), YARD_WAYS)


def worn(made, amount=0.03, scale=1.6):
    offset = Vector((random.uniform(0, 50), random.uniform(0, 50), 0))
    for vertex in made.data.vertices:
        co = vertex.co
        vertex.co = co + Vector((noise.noise(co * scale + offset), noise.noise(co * scale + offset + Vector((9, 0, 0))), 0.5 * noise.noise(co * scale + offset + Vector((0, 9, 0))))) * amount
    return made


def prism(name, outline, low, high, mat, tone=1.0):
    return loft(name, [[(x, y, z) for x, y in outline] for z in (low, high)], mat, tone)


def upright(outline, thick, mat, bevel=0.05):
    middle = (sum(x for x, _ in outline) / len(outline), sum(z for _, z in outline) / len(outline))
    inner = [(x + math.copysign(min(bevel, abs(middle[0] - x)), middle[0] - x), z + math.copysign(min(bevel, abs(middle[1] - z)), middle[1] - z)) for x, z in outline]
    half = thick / 2
    return loft("stone", [[(x, y, z) for x, z in points] for y, points in ((-half, inner), (-half + bevel, outline), (half - bevel, outline), (half, inner))], mat)


def wall_top(length, seed, deep):
    return [deep * max(0.0, noise.noise(Vector((k * 0.9, seed * 3.7, 0))) + 0.12) for k in range(length)]


def side_wall(name, length, height, thick, at, turn, seed, gap=None):
    steps = 13
    bites = wall_top(steps, seed, 0.16)
    outline = [(-length / 2, 0), (length / 2, 0)]
    for k in reversed(range(steps)):
        x = (k / (steps - 1) - 0.5) * length
        top = height - bites[k]
        if gap and gap[0] < x < gap[1]:
            top = 0.18 + 0.4 * bites[k]
        outline.append((x, top))
    half = thick / 2
    made = loft(name, [[(x, y, z) for x, z in outline] for y in (-half, half)], "grave")
    made.location = at
    made.rotation_euler = (0, 0, math.radians(turn))
    return made


def tomb_shell(seed, gap=None):
    wide, deep, high = TOMB
    floor = 0.16
    parts = [worn(box("step", (wide + 0.55, deep + 0.55, 0.14), "grave_dark", (0, 0, -0.03), bevel=0.04)),
             box("plinth", (wide + 0.22, deep + 0.22, 0.16), "grave", (0, 0, 0.10), bevel=0.05),
             box("floor", (wide - 0.1, deep - 0.1, 0.05), "dark", (0, 0, floor + 0.07))]
    walls = high - 0.25
    for side in (-1, 1):
        parts.append(side_wall("long", deep, walls, SHELL, (side * (wide - SHELL) / 2, 0, 0.25), 90, seed + side, gap if side == 1 else None))
        parts.append(side_wall("short", wide - SHELL * 2, walls, SHELL, (0, side * (deep - SHELL) / 2, 0.25), 0, seed + 5 + side))
        for end in (-1, 1):
            parts.append(box("pillar", (0.24, 0.24, walls), "grave_pale", (side * (wide / 2 - 0.06), end * (deep / 2 - 0.06), 0.25), bevel=0.04))
        for k in (-1, 0, 1):
            if gap and side == 1 and k == 0:
                continue
            parts.append(box("panel", (0.05, 0.56, 0.42), "grave_dark", (side * (wide / 2 + 0.005), k * 0.82, 0.42), bevel=0.02))
    parts.append(box("inside", (wide - 0.36, deep - 0.36, 0.02), "dark", (0, 0, 0.32)))
    return parts


def lid(length=None, seed=0, start=0.0, ragged=(False, False)):
    wide, deep = TOMB[0] + 0.22, TOMB[1] + 0.22
    length = length or deep
    rim, ridge = 0.13, 0.36
    outline = [(-wide / 2, 0), (wide / 2, 0), (wide / 2, rim), (0.24, ridge), (-0.24, ridge), (-wide / 2, rim)]
    sections = []
    for k, y in enumerate((-length / 2, -length / 2 + 0.16, length / 2 - 0.16, length / 2)):
        end = k in (0, 3)
        torn = ragged[0] if k < 2 else ragged[1]
        points = []
        for x, z in outline:
            shift = 0.30 * noise.noise(Vector((x * 2.3, z * 5, seed + k * 0.1))) if torn else 0.0
            points.append((x, y + shift, z if not end or torn else min(z, rim + 0.03)))
        sections.append(points)
    parts = [loft("lid", sections, "grave_pale")]
    if length > 2:
        parts.append(box("band", (0.12, length * 0.62, 0.06), "grave", (0, 0, ridge - 0.02), bevel=0.02))
        parts.append(box("band", (0.42, 0.12, 0.06), "grave", (0, length * 0.16, ridge - 0.02), bevel=0.02))
    return parts


def moved(parts, at, rotate):
    made = pixel.join("moved", parts)
    made.location = at
    made.rotation_euler = [math.radians(a) for a in rotate]
    return made


def skull(at, turn=0, tilt=0):
    parts = [pixel.ball("skull", 0.15, mats["grave_bone"][0], 2, (0, 0.03, 0.16), scale=(0.88, 1.05, 0.95)), box("jaw", (0.15, 0.12, 0.10), "grave_bone", (0, -0.09, 0.02), bevel=0.03)]
    parts += [pixel.ball("eye", 0.042, mats["dark"][0], 1, (side * 0.056, -0.105, 0.155)) for side in (-1, 1)]
    parts.append(box("teeth", (0.09, 0.02, 0.018), "dark", (0, -0.152, 0.055)))
    return moved(parts, at, (tilt, 0, turn))


def bone(a, b, thick=0.032):
    a, b = Vector(a), Vector(b)
    return tube("bone", [a, a.lerp(b, 0.12), a.lerp(b, 0.5), a.lerp(b, 0.88), b], [thick * 1.5, thick * 1.2, thick * 0.8, thick * 1.2, thick * 1.5], "grave_bone", 6)


def resident():
    parts = [skull((0, -0.95, 0.42), 8, -50), bone((0, -0.75, 0.42), (0, 0.15, 0.42), 0.045)]
    for k in range(5):
        y = -0.66 + k * 0.13
        wide = 0.27 - 0.025 * abs(k - 1)
        parts.append(tube("rib", [(math.cos(a) * wide, y + 0.04 * math.sin(a), 0.40 + math.sin(a) * 0.15) for a in (math.pi * j / 6 for j in range(7))], 0.024, "grave_bone", 5))
    for side in (-1, 1):
        parts += [bone((side * 0.12, 0.2, 0.42), (side * 0.15, 0.68, 0.44)), bone((side * 0.15, 0.7, 0.44), (side * 0.13, 1.16, 0.40)), bone((side * 0.32, -0.68, 0.42), (side * 0.36, -0.25, 0.40))]
    return parts


def reaching_hand(x, y, z, turn=0):
    parts = [tube("arm", [(0, 0.35, -0.55), (0, 0.12, -0.05), (0, 0.0, 0.07)], [0.035, 0.03, 0.045], "grave_bone", 6)]
    for k in range(4):
        side = (k - 1.5) * 0.055
        parts.append(tube("finger", [(side * 0.6, 0.0, 0.07), (side, -0.10, 0.12), (side * 1.25, -0.20, 0.06), (side * 1.3, -0.23, -0.05)], [0.02, 0.02, 0.017, 0.012], "grave_bone", 5))
    return moved(parts, (x, y, z), (0, 0, turn))


def rubble(count, spread, seed_mat="grave"):
    parts = []
    for _ in range(count):
        size = random.uniform(0.12, 0.34)
        piece = pixel.box("rubble", (size, size * random.uniform(0.6, 1.1), size * random.uniform(0.4, 0.8)), mats[seed_mat][0],
                          (random.gauss(spread[0], spread[2]), random.gauss(spread[1], spread[3]), -0.02), [random.uniform(-25, 25), random.uniform(-25, 25), random.uniform(0, 360)], 0.03)
        parts.append(finish(piece, seed_mat))
    return parts


def make_tombs():
    wide, deep, high = TOMB
    for index, (kind, x, z, turn) in enumerate(TOMBS):
        gap = (-0.55, 0.65) if kind == "breached" else None
        parts = tomb_shell(index * 11 + 2, gap) + resident()
        tilt = (0, 0)
        if kind == "aside":
            parts += [moved(lid(seed=index), (-0.72, 0.18, high + 0.01), (0, -9, 7)), reaching_hand(wide / 2 - 0.10, -0.35, high + 0.02, 90)]
        elif kind == "ajar":
            parts += [moved(lid(seed=index), (-0.10, 0.62, high + 0.01), (0, 0, 19)), reaching_hand(0.18, -deep / 2 + 0.12, high + 0.02)]
        elif kind == "snapped":
            parts += [moved(lid(1.45, index, ragged=(True, False)), (0, 0.86, high + 0.01), (0, 0, -3)), moved(lid(1.55, index + 3, ragged=(False, True)), (0.98, -0.75, 0.62), (4, 62, 6))]
            parts += rubble(6, (0.9, 0.2, 0.3, 0.5))
        elif kind == "breached":
            parts += [moved(lid(1.7, index, ragged=(True, False)), (0, 0.72, high + 0.01), (0, 0, 4)), moved(lid(1.3, index + 5, ragged=(False, True)), (0.02, -0.62, 0.66), (24, 0, -5))]
            parts += rubble(9, (1.15, 0.05, 0.25, 0.35))
        elif kind == "leaning":
            parts.append(moved(lid(seed=index), (1.10, -0.05, 0.66), (0, 66, 3)))
        elif kind == "tipped":
            tilt = (5, -9)
            parts.append(moved(lid(seed=index), (1.55, 0.3, 0.06), (0, 4, -24)))
            parts += rubble(5, (0.9, -0.9, 0.3, 0.3))
        put(f"yard_tomb_{index}", parts, (x, z), turn, 0, tilt)
        close_box(x, z, wide + 0.3, deep + 0.3, turn, 0.2, low=True)
        a = math.radians(turn)
        if kind in ("leaning", "snapped", "tipped"):
            side = 1.45 if kind == "tipped" else 1.0
            close_box(x + math.cos(a) * side, z - math.sin(a) * side, 0.9, 1.6 if kind == "snapped" else deep, turn, 0.1, low=True)


def headstone(kind, seed):
    if kind == "round":
        w, h = 0.42, 1.15
        outline = [(-w, -0.3), (w, -0.3), (w, h - w)] + [(math.cos(a) * w, h - w + math.sin(a) * w) for a in (math.pi * k / 10 for k in range(1, 10))] + [(-w, h - w)]
    elif kind == "gothic":
        w, h = 0.40, 1.45
        outline = [(-w, -0.3), (w, -0.3), (w, h - 0.6), (w * 0.78, h - 0.32), (w * 0.42, h - 0.12), (0, h), (-w * 0.42, h - 0.12), (-w * 0.78, h - 0.32), (-w, h - 0.6)]
    elif kind == "shoulder":
        w, h = 0.50, 1.05
        outline = [(-w, -0.3), (w, -0.3), (w, h - 0.28), (w * 0.72, h - 0.28), (w * 0.60, h - 0.08), (w * 0.30, h), (-w * 0.30, h), (-w * 0.60, h - 0.08), (-w * 0.72, h - 0.28), (-w, h - 0.28)]
    elif kind == "broken":
        w, h = 0.46, 0.62
        outline = [(-w, -0.3), (w, -0.3), (w, h * 0.62), (w * 0.5, h * 0.80), (w * 0.2, h * 0.58), (-w * 0.3, h * 0.95), (-w * 0.6, h * 1.18), (-w, h * 1.05)]
    else:
        w, h = 0.36, 1.25
        outline = [(-w, -0.3), (w, -0.3), (w * 0.86, h - 0.05), (w * 0.5, h), (-w * 0.6, h - 0.10), (-w * 0.9, h - 0.12)]
    parts = [worn(upright(outline, 0.20, ("grave", "grave_pale", "grave_dark")[seed % 3]), 0.03)]
    if kind != "broken":
        level = h * 0.52
        for k in range(3):
            parts.append(box("line", (w * (1.15 - 0.25 * k), 0.02, 0.035), "dark", (0, -0.105, level - k * 0.12)))
        parts.append(pixel.ball("mark", 0.075, mats["grave_dark"][0], 1, (0, -0.10, h - 0.36), scale=(1, 0.35, 1)))
    parts.append(worn(box("foot", (w * 2 + 0.2, 0.40, 0.14), "grave_dark", (0, 0, -0.03), bevel=0.03)))
    return pixel.join(f"grave_{kind}", parts, True)


def obelisk():
    parts = [box("base", (1.0, 1.0, 0.30), "grave_dark", (0, 0, -0.05), bevel=0.05), box("block", (0.72, 0.72, 0.55), "grave", (0, 0, 0.24), bevel=0.04)]
    sections = [[(x * w, y * w, z) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for w, z in ((0.27, 0.78), (0.18, 2.35), (0.02, 2.62))]
    parts.append(worn(loft("needle", sections, "grave_pale")))
    parts.append(box("plate", (0.46, 0.03, 0.30), "grave_dark", (0, -0.36, 0.36)))
    return pixel.join("grave_obelisk", parts, True)


def mound():
    rings = []
    for scale, height in ((1.0, -0.04), (0.86, 0.10), (0.55, 0.19), (0.12, 0.22)):
        rings.append([(math.cos(a) * 0.48 * scale * (1 + 0.12 * math.sin(3 * a)), math.sin(a) * 1.0 * scale - 1.15, height + 0.03 * math.sin(5 * a)) for a in (math.tau * k / 16 for k in range(16))])
    return pixel.library(soften(loft("grave_mound", rings, "grave_soil"), 70))


def stands_free(x, z, room):
    ways = way_distance(x, z) > 1.25
    x, z = yard_place(x, z)
    others = all(not test(x + dx, z + dz) for test, _ in blocked for dx in (-room, 0, room) for dz in (-room, 0, room))
    return ways and others


def make_graves():
    stones = [headstone(kind, index) for index, kind in enumerate(("round", "gothic", "shoulder", "broken", "crooked"))]
    needle, heap = obelisk(), mound()
    index = 0
    for row in range(9):
        for column in range(13):
            x = WEST + 1.3 + column * 1.8 + (row % 2) * 0.6 + random.gauss(0, 0.16)
            z = NORTH + 1.5 + row * 1.9 + random.gauss(0, 0.16)
            if x > EAST - 1.0 or z > SOUTH - 1.0 or not stands_free(x, z, 0.45) or random.random() < 0.10:
                continue
            tall = random.random() < 0.10
            turn = random.gauss(0, 9)
            lean = (random.gauss(-3, 7), random.gauss(0, 6))
            source = needle if tall else random.choice(stones)
            made = stand(source, f"yard_grave_{index}", (x, z), (*[v * (0.4 if tall else 1) for v in lean], turn), random.uniform(0.92, 1.15))
            close_circle(x, z, 0.22 if not tall else 0.35, low=True)
            if not tall and z < SOUTH - 2.4 and random.random() < 0.6 and stands_free(x, z + 1.35, 0.2):
                stand(heap, f"yard_mound_{index}", (x, z), (0, 0, turn), (1, 1, random.uniform(0.6, 1.2)))
            index += 1


def rail_panel(name, gaps, length=3.0):
    parts = [tube("rail", [(-length / 2, 0, h), (0, 0, h + 0.02), (length / 2, 0, h)], 0.035, "grave_iron", 5) for h in (0.22, 1.05)]
    count = 11
    for k in range(count):
        if k in gaps:
            continue
        x = (k + 0.5) / count * length - length / 2
        sway = random.gauss(0, 0.03)
        top = 1.30 + 0.05 * (k % 2)
        parts.append(tube("bar", [(x, 0, -0.05), (x + sway, 0, 0.7), (x + sway * 1.4, 0, top), (x + sway * 1.4, 0, top + 0.16)], [0.026, 0.026, 0.030, 0.003], "grave_iron", 5))
    return pixel.join(name, parts, True)


def pillar(name, height, broken=False):
    parts = [worn(box("foot", (0.70, 0.70, 0.22), "grave_dark", (0, 0, -0.05), bevel=0.04))]
    level, course = 0.15, 0
    while level < height:
        size = 0.50 + random.uniform(-0.02, 0.02)
        parts.append(worn(box("course", (size, size, 0.34), ("grave", "grave_pale")[course % 2 if not broken else 0], (random.gauss(0, 0.012), random.gauss(0, 0.012), level), (0, 0, random.gauss(0, 2)), 0.035), 0.02))
        level += 0.335
        course += 1
    if broken:
        parts.append(worn(box("shard", (0.40, 0.30, 0.22), "grave", (0.03, 0.05, level - 0.02), (12, -8, 14), 0.03)))
    else:
        parts += [box("cap", (0.68, 0.68, 0.12), "grave_pale", (0, 0, level), bevel=0.04), pixel.ball("top", 0.20, mats["grave"][0], 2, (0, 0, level + 0.26))]
    return pixel.join(name, parts, True)


def make_fence():
    panels = [rail_panel("fence_whole", ()), rail_panel("fence_gaps", (3, 7, 8)), rail_panel("fence_torn", (0, 1, 2, 5, 9))]
    posts = [pillar("fence_pillar", 1.35), pillar("fence_stump", 0.8, True)]
    step, index = 3.45, 0
    sides = [((WEST, NORTH), (EAST, NORTH)), ((EAST, NORTH), (EAST, SOUTH)), ((EAST, SOUTH), (WEST, SOUTH)), ((WEST, SOUTH), (WEST, NORTH))]
    for side, ((ax, az), (bx, bz)) in enumerate(sides):
        length = math.hypot(bx - ax, bz - az)
        count = round(length / step)
        turn = math.degrees(math.atan2(-(bz - az), bx - ax))
        for k in range(count):
            x, z = ax + (bx - ax) * k / count, az + (bz - az) * k / count
            mx, mz = ax + (bx - ax) * (k + 0.5) / count, az + (bz - az) * (k + 0.5) / count
            by_gate = math.hypot(x - GATE[0], z - GATE[1]) < GATE_ROOM + 0.6
            if not by_gate:
                stand(posts[random.random() < 0.3], f"yard_post_{index}", (x, z), (random.gauss(0, 3), random.gauss(0, 3), turn), 1)
                close_circle(x, z, 0.2, low=True)
            index += 1
            if side == 2 and abs(mx - GATE[0]) < GATE_ROOM + length / count / 2 - 0.4:
                continue
            if (side, k) in ((1, 4), (0, 5), (3, 2)):
                continue
            fallen = side == 2 and k in (1, 5) or (side, k) == (3, 4)
            size = (length / count - 0.42) / 3.0
            pick = random.choice(panels)
            if fallen:
                stand(panels[1], f"yard_rail_{index}", (mx, mz + 0.2), (82, random.gauss(0, 3), turn + random.gauss(0, 7)), (size, 1, 1), 0.06)
                continue
            stand(pick, f"yard_rail_{index}", (mx, mz), (random.gauss(0, 6), 0, turn), (size, 1, 1))
            close_box(mx, mz, length / count, 0.1, turn, 0.12, low=True)
    make_gate()


def gate_leaf(broken):
    parts = [tube("frame", [(0, 0, 0.12), (0, 0, 2.05), (0.65, 0, 2.3), (1.3, 0, 2.05), (1.3, 0, 0.12), (0, 0, 0.12)], 0.04, "grave_iron", 5)]
    parts += [tube("bar", [(x, 0, 0.12), (x, 0, 2.05 + 0.22 * math.sin(math.pi * x / 1.3))], 0.024, "grave_iron", 5) for x in [0.22 * k for k in range(1, 6)] if not (broken and x > 0.8)]
    parts.append(tube("bar", [(0, 0, 1.05), (1.3, 0, 1.05)], 0.032, "grave_iron", 5))
    curl = [(0.65 + math.cos(a) * r, 0, 1.55 + math.sin(a) * r) for a, r in ((k * 0.55, 0.30 - k * 0.017) for k in range(16))]
    parts.append(tube("curl", curl, 0.02, "grave_iron", 5))
    return parts


def make_gate():
    x, z = GATE
    for side in (-1, 1):
        at = x + side * GATE_ROOM
        parts = [worn(box("foot", (0.95, 0.95, 0.25), "grave_dark", (0, 0, -0.05), bevel=0.05))]
        for k in range(6 if side < 0 else 7):
            parts.append(worn(box("course", (0.70, 0.70, 0.38), ("grave", "grave_pale")[k % 2], (0, 0, 0.18 + k * 0.375), (0, 0, random.gauss(0, 1.6)), 0.04), 0.02))
        if side > 0:
            parts += [box("cap", (0.95, 0.95, 0.16), "grave_pale", (0, 0, 2.80), bevel=0.05), lathe("urn", [(0.0, 2.95), (0.20, 2.95), (0.10, 3.05), (0.30, 3.28), (0.27, 3.45), (0.33, 3.50), (0.12, 3.56), (0.0, 3.70)], "grave", 14)]
        put(f"yard_gate_{side + 1}", parts, (at, z), 0, 0, (0, 2.5 * side))
        close_box(at, z, 0.7, 0.7, 0, 0.1, low=False)
    put("yard_leaf_0", gate_leaf(False), (x - GATE_ROOM + 0.42, z - 0.1), 72, 0, (0, 4))
    put("yard_leaf_1", gate_leaf(True), (x + GATE_ROOM - 0.1, z - 2.0), -38, 0.05, (-84, 0))
    put("yard_urn", [lathe("urn", [(0.0, 0), (0.20, 0), (0.10, 0.10), (0.30, 0.33), (0.27, 0.5), (0.33, 0.55), (0.24, 0.55), (0.0, 0.40)], "grave", 14)], (x + GATE_ROOM + 0.95, z + 0.65), 30, 0.26, (78, 0))


def make_crypt():
    x, z = CRYPT
    wide, deep, high = 4.2, 3.4, 2.5
    parts = [worn(box("step", (wide + 1.0, deep + 1.0, 0.18), "grave_dark", (0, 0, -0.04), bevel=0.05)), worn(box("step", (wide + 0.5, deep + 0.5, 0.18), "grave", (0, 0, 0.12), bevel=0.05))]
    base = 0.28
    for side in (-1, 1):
        courses = 7 if side < 0 else 5
        for k in range(courses):
            shift = 0.4 if k % 2 else 0.0
            for j in range(4):
                if side > 0 and k == courses - 1 and j < 2:
                    continue
                parts.append(worn(box("block", (0.34, 0.80, 0.345), "grave", (side * (wide / 2 - 0.2), -deep / 2 + 0.45 + j * 0.84 + shift * 0.2, base + k * 0.35), (0, 0, random.gauss(0, 1)), 0.03, tone=random.uniform(0.85, 1.05)), 0.02))
    for k in range(7):
        for j in range(5):
            if k > 4 and j > 2:
                continue
            parts.append(worn(box("block", (0.80, 0.34, 0.345), "grave", (-wide / 2 + 0.5 + j * 0.8, deep / 2 - 0.2, base + k * 0.35), (0, 0, random.gauss(0, 1)), 0.03, tone=random.uniform(0.85, 1.05)), 0.02))
    for px, height in ((-wide / 2 + 0.3, high), (-0.75, high), (0.75, high), (wide / 2 - 0.3, 1.35)):
        parts.append(lathe("column", [(0.27, base), (0.27, base + 0.14), (0.20, base + 0.22), (0.185, base + height * 0.5), (0.17, base + height - 0.2)] + ([(0.26, base + height - 0.08), (0.26, base + height)] if height == high else []) + [(0.0, base + height)], "grave_pale", 12, (px, -deep / 2 + 0.25, 0)))
    parts.append(box("dark", (1.3, 0.05, 2.0), "dark", (0, deep / 2 - 0.40, base)))
    parts.append(box("inside", (wide - 0.7, deep - 0.8, 0.03), "dark", (0, 0.1, base + 0.02)))
    parts.append(worn(box("beam", (wide * 0.62, 0.5, 0.36), "grave_pale", (-wide * 0.17, -deep / 2 + 0.25, base + high), (0, 1.5, 0), 0.04)))
    w = wide * 0.62
    gable = [(-w / 2, 0), (w / 2, 0), (w / 2 - 0.25, 0.22), (0.35, 0.62), (0.1, 0.80), (-0.05, 0.62)]
    made = upright(gable, 0.40, "grave")
    made.location = (-wide * 0.17, -deep / 2 + 0.25, base + high + 0.34)
    parts.append(made)
    parts.append(moved([box("slab", (wide * 0.64, deep + 0.35, 0.2), "grave_dark", (0, 0, 0), bevel=0.05)], (-wide * 0.20, 0.12, base + high + 0.02), (0, 2, 0)))
    parts.append(moved([box("slab", (1.5, 2.2, 0.18), "grave_dark", (0, 0, 0), bevel=0.05)], (wide * 0.30, 0.2, 0.95), (6, 48, 10)))
    parts += rubble(12, (wide * 0.42, -deep * 0.35, 0.5, 0.6))
    put("yard_crypt", parts, (x, z))
    close_box(x, z, wide + 0.6, deep + 0.6, 0, 0.2)
    put("yard_drum_0", [lathe("drum", [(0.0, 0), (0.18, 0), (0.18, 0.9), (0.0, 0.95)], "grave_pale", 12)], (x + 3.1, z + 2.3), 50, 0.18, (88, 0))


def robe(sections, mat):
    rings = []
    for z, wide, deep, y, folds in sections:
        rings.append([(math.cos(a) * wide * (1 + folds * math.cos(9 * a)), y + math.sin(a) * deep * (1 + folds * math.cos(9 * a)), z) for a in (math.tau * k / 36 for k in range(36))])
    return soften(loft("robe", rings, mat), 50)


def make_statue():
    x, z = STATUE
    parts = [worn(box("step", (2.1, 2.1, 0.22), "grave_dark", (0, 0, -0.05), bevel=0.05)), box("block", (1.35, 1.35, 0.85), "grave", (0, 0, 0.16), bevel=0.05), box("cap", (1.55, 1.55, 0.14), "grave_pale", (0, 0, 1.0), bevel=0.04),
             box("plate", (0.85, 0.04, 0.42), "grave_dark", (0, -0.68, 0.38), bevel=0.01)]
    base = 1.12
    parts.append(robe([(base, 0.46, 0.42, 0, 0.07), (base + 0.3, 0.42, 0.38, 0, 0.07), (base + 0.9, 0.31, 0.27, 0, 0.05), (base + 1.25, 0.30, 0.24, 0, 0.03), (base + 1.55, 0.36, 0.23, 0.01, 0.015), (base + 1.70, 0.22, 0.17, 0.0, 0), (base + 1.76, 0.12, 0.11, 0.0, 0)], "grave_pale"))
    parts.append(moved([lathe("hood", [(0.13, 0.0), (0.25, 0.08), (0.29, 0.24), (0.25, 0.42), (0.13, 0.54), (0.0, 0.58)], "grave_pale", 18), pixel.ball("void", 0.19, mats["dark"][0], 2, (0, -0.13, 0.24), scale=(0.85, 0.95, 1.15))], (0, -0.03, base + 1.66), (22, 0, 0)))
    for side in (-1, 1):
        parts.append(tube("sleeve", [(side * 0.33, 0, base + 1.55), (side * 0.42, -0.12, base + 1.22), (side * 0.22, -0.36, base + 1.12), (side * 0.05, -0.42, base + 1.22)], [0.12, 0.13, 0.13, 0.07], "grave_pale", 10))
    for side in (-1, 1):
        reach = 1.15 if side < 0 else 0.55
        ahead = [(side * 0.10, 0.20, base + 1.5), (side * 0.45 * reach, 0.42, base + 2.1), (side * 0.95 * reach, 0.50, base + 2.15), (side * 1.05 * reach, 0.48, base + 1.7), (side * 0.80 * reach, 0.42, base + 1.0), (side * 0.40 * reach, 0.34, base + 0.65), (side * 0.12, 0.22, base + 0.95)]
        parts.append(loft("wing", [[(px, py - 0.05, pz) for px, py, pz in ahead], [(px, py + 0.06, pz) for px, py, pz in ahead]], "grave"))
        for k in range(4 if side < 0 else 2):
            t = k / 3
            parts.append(box("feather", (0.05, 0.03, 0.85 - 0.12 * k), "grave_dark", (side * (0.30 + 0.20 * k) * reach, 0.30 + 0.05 * k, base + 0.95 + 0.12 * t), (0, side * (6 + 5 * k), 0)))
    put("yard_statue", parts, (x, z), 0, 0, (1, 2))
    put("yard_wing", [loft("wing", [[(px, y, pz) for px, pz in ((0, 0), (0.5, 0.15), (0.62, 0.7), (0.3, 1.0), (0.05, 0.6))] for y in (-0.05, 0.06)], "grave")], (x + 1.3, z + 0.95), 40, 0.12, (76, 0))
    close_box(x, z, 2.0, 2.0, 0, 0.1, low=True)


def branches(at, way, length, thick, depth, seed, made):
    points, sizes = [at.copy()], [thick]
    steps = 4
    for k in range(steps):
        bend = Vector((noise.noise(Vector((seed, k * 0.8, depth))), noise.noise(Vector((k * 0.8, seed, depth + 3))), 0.25 * noise.noise(Vector((depth, k, seed)))))
        way = (way + bend * 0.75).normalized()
        at = at + way * length / steps
        points.append(at.copy())
        sizes.append(thick * (1 - 0.55 * (k + 1) / steps))
    if depth == 0:
        sizes[-1] = 0.008
    made.append(tube("branch", points, sizes, "grave_wood", 7 if depth > 1 else 4))
    if depth == 0:
        return
    count = 3
    for k in range(count):
        start = points[-1 if k == 0 else random.randrange(2, steps)]
        a = random.uniform(0, math.tau) if depth < 3 else math.tau * k / count + seed
        aside = Vector((math.cos(a), math.sin(a), random.uniform(0.0, 0.5)))
        branches(start, (way * 0.55 + aside * 0.8).normalized(), length * random.uniform(0.55, 0.75), sizes[-1] * 0.9 + 0.006, depth - 1, seed + 3.7 * (k + 1), made)


def make_trees():
    for index, (x, z, height, seed) in enumerate(TREES):
        made = []
        lean = Vector((random.gauss(0, 0.2), random.gauss(0, 0.1), 1)).normalized()
        branches(Vector((0, 0, -0.1)), lean, height * 0.48, 0.23, 3, seed * 5.3, made)
        for k in range(5):
            a = math.tau * k / 5 + seed
            made.append(tube("root", [(math.cos(a) * 0.08, math.sin(a) * 0.08, 0.42), (math.cos(a) * 0.25, math.sin(a) * 0.25, 0.12), (math.cos(a + 0.2) * 0.65, math.sin(a + 0.2) * 0.65, -0.06)], [0.13, 0.10, 0.03], "grave_wood", 6))
        put(f"yard_tree_{index}", made, (x, z))
        close_circle(x, z, 0.3)


def make_pits():
    for index, (x, z, turn) in enumerate(PITS):
        outline = [(-0.86, -1.45), (0.86, -1.45), (0.90, 0), (0.84, 1.45), (-0.84, 1.45), (-0.90, 0)]
        parts = [prism("pit", outline, -0.03, 0.035, "dark")]
        for k in range(26):
            a = math.tau * k / 26
            size = random.uniform(0.11, 0.20)
            at = (math.cos(a) * 0.95, math.sin(a) * 1.55, -0.03)
            parts.append(finish(pixel.ball("clod", size, mats["grave_soil"][0], 1, at, scale=(1, 1, 0.55), rough=0.15), "grave_soil"))
        for k in range(16):
            parts.append(finish(pixel.ball("heap", random.uniform(0.28, 0.5), mats["grave_soil"][0], 2, (1.62 + random.gauss(0, 0.2), random.uniform(-0.8, 0.8), -0.06), scale=(1, 1.1, 0.7), rough=0.08), "grave_soil"))
        parts.append(tube("handle", [(1.7, 0.1, 0.1), (1.82, 0.02, 1.35)], 0.032, "grave_wood", 6))
        parts.append(box("grip", (0.26, 0.05, 0.05), "grave_wood", (1.82, 0.02, 1.33)))
        if index == 1:
            parts += [skull((-0.95, -0.9, 0.12), -20), bone((-1.2, -0.3, 0.05), (-0.85, 0.2, 0.08))]
        put(f"yard_pit_{index}", parts, (x, z), turn)
        close_box(x, z, 1.9, 3.1, turn, 0.05, low=True)
        a = math.radians(turn)
        close_box(x + math.cos(a) * 1.65, z - math.sin(a) * 1.65, 0.7, 1.8, turn, 0.05, low=True)


def make_growth():
    tuft = bpy.data.objects["grass_tuft"]
    pale = tuft.copy()
    pale.data = tuft.data.copy()
    pale.name = pale.data.name = "grave_tuft"
    pale.data.materials.clear()
    pale.data.materials.append(mats["grave_grass"][0])
    bpy.context.scene.collection.objects.link(pale)
    pixel.library(pale)
    stones = []
    for k in range(3):
        stone = bpy.data.objects[f"rock_{k}"].copy()
        stone.data = stone.data.copy()
        stone.name = stone.data.name = f"grave_rock_{k}"
        stone.data.materials.clear()
        stone.data.materials.append(mats["grave"][0])
        bpy.context.scene.collection.objects.link(stone)
        stones.append(pixel.library(stone))
    head = pixel.library(pixel.join("grave_skull", [skull((0, 0, 0))]))
    for index in range(150):
        source, low, high = (pale, 0.4, 1.0) if index % 3 else (stones[index // 3 % 3], 0.12, 0.5)
        if index % 25 == 0:
            source, low, high = head, 1.0, 1.1
        for _ in range(30):
            x, z = random.uniform(WEST + 0.5, EAST - 0.5), random.uniform(NORTH + 0.5, SOUTH - 0.3)
            if is_free(*yard_place(x, z), 0) and way_distance(x, z) > 0.7:
                break
        else:
            continue
        size = random.uniform(low, high)
        height = (index % 12) * 0.0016 if source is pale else -0.03 * size
        stand(source, f"yard_scrap_{index}", (x, z), (0, 0, random.uniform(0, 360)), size, height)


def settle_litter():
    names = ("prop_litter_", "prop_north_")
    for made in sorted((one for one in bpy.data.objects if one.name.startswith(names)), key=lambda one: one.name):
        x, z = made.location.x, -made.location.y
        if yard_out(x, z) < 1 or road_away(x, z) < ROAD_HALF + 0.1:
            for _ in range(200):
                x, z = random.uniform(-26, 5), random.uniform(-74, -42)
                if yard_out(x, z) > 1 and is_free(x, z, 0):
                    break
            made.location.x, made.location.y = x, -z


def make_wilds():
    grass, stones = bpy.data.objects["grass_tuft"], [bpy.data.objects[f"rock_{k}"] for k in range(5)]
    line = [at for at in ROAD_LINE if at[1] < -4]
    for index in range(290):
        source, low, high = (grass, 0.35, 0.95) if index % 5 < 2 else (stones[index % 5], 0.10, 0.34 if index % 2 else 0.75)
        by_road = index < 90
        for _ in range(60):
            x, z = random.uniform(-28, 38), random.uniform(-80, -40)
            if by_road:
                at = random.choice(line)
                x, z = at[0] + random.gauss(0, 1.9), at[1] + random.gauss(0, 1.9)
            elif index >= 210:
                x, z = random.uniform(-28, 34), random.uniform(28, 56)
            verge = ROAD_HALF + (0.1 if high < 0.4 else 0.45)
            if is_free(x, z, 0) and yard_out(x, z) > 0.5 and road_away(x, z) > verge and range_depth(x, z) < -0.6:
                break
        else:
            continue
        size = random.uniform(low, high)
        height = (index % 12) * 0.0016 if source is grass else -0.06 * size
        pixel.place(source, f"yard_wild_{index}", ground(x, z, height), (0, 0, random.uniform(0, 360)), size)


def brush(strokes, wide, front):
    pieces = [(a, b) for stroke in strokes for a, b in zip(stroke, stroke[1:])]
    low_x, low_z = [min(at[axis] for stroke in strokes for at in stroke) - wide for axis in (0, 1)]
    high_x, high_z = [max(at[axis] for stroke in strokes for at in stroke) + wide for axis in (0, 1)]

    def covered(x, z):
        at = Vector((x, z))
        away = min((at - geometry.intersect_point_line(at, a, b)[0].to_2d()).length if 0 < geometry.intersect_point_line(at, a, b)[1] < 1 else min((at - a).length, (at - b).length) for a, b in pieces)
        return away < wide / 2 * (1 + 0.35 * noise.noise(Vector((x * 7, z * 7, 1))) + 0.25 * noise.noise(Vector((x * 26, z * 26, 5))))

    corners, faces = [], []
    for r in range(int((high_z - low_z) / BRUSH_CELL)):
        start = None
        for c in range(int((high_x - low_x) / BRUSH_CELL) + 2):
            wet = covered(low_x + (c + 0.5) * BRUSH_CELL, low_z + (r + 0.5) * BRUSH_CELL)
            if wet and start is None:
                start = c
            if not wet and start is not None:
                x0, x1, z0, z1 = low_x + start * BRUSH_CELL, low_x + c * BRUSH_CELL, low_z + r * BRUSH_CELL, low_z + (r + 1) * BRUSH_CELL
                faces.append(tuple(range(len(corners), len(corners) + 4)))
                corners += [(x0, front, z0), (x1, front, z0), (x1, front, z1), (x0, front, z1)]
                start = None
    return finish(pixel.mesh("brush", corners, faces, mats["sign_paint"][0]), "sign_paint", False, 1.1)


def make_sign():
    front, thick = -0.17, 0.06
    long, high, level = SIGN_BOARD
    parts = [worn(box("post", (0.17, 0.17, 2.35), "post", (0.05, 0, -0.1), (2, -3, 4), 0.02), 0.02)]
    for k in range(3):
        a = math.tau * k / 3 + 0.4
        parts.append(worn(box("wedge", (0.30, 0.24, 0.20), "stone", (0.05 + math.cos(a) * 0.20, math.sin(a) * 0.20, -0.04), (0, 0, math.degrees(a)), 0.05), 0.03))
    board = []
    for k in range(2):
        low = level + k * high / 2 + 0.008 * k
        top = low + high / 2 - 0.012
        inner, outer = long / 2 - 0.02, long / 2 + 0.52
        tip = level + high / 2
        ends = [(inner, low - 0.10), (outer - 0.02, tip - 0.01)] if k == 0 else [(outer - 0.02, tip + 0.01), (inner, top + 0.10)]
        ragged = [(-long / 2 + random.uniform(-0.10, 0.04), top - (top - low) * t) for t in (0.0, 0.3, 0.55, 0.8, 1.0)]
        middle = [(inner, low), *ends] if k == 0 else [*ends, (inner, top)]
        outline = [*ragged, *middle]
        board.append(loft("plank", [[(px, front, pz) for px, pz in outline], [(px, front + thick, pz) for px, pz in outline]], "plank_dark", 0.95 + 0.1 * k))
    board += [rivets("nails", [(Vector((px, front - 0.002, pz)), (0, -1, 0)) for px in (-0.02, 0.12) for pz in (level + 0.14, level + high - 0.14)], 0.022)]
    strokes = []
    step = (long - 0.30) / len(SIGN_TEXT)
    for k, letter in enumerate(SIGN_TEXT):
        turn, drop, size = random.uniform(-0.07, 0.07), random.uniform(-0.025, 0.025), random.uniform(0.92, 1.06)
        for stroke in LETTERS[letter]:
            points = []
            for px, pz in stroke:
                dx, dz = px * step * 0.74 * size, pz * SIGN_LETTER * size
                points.append(Vector((-long / 2 + 0.17 + k * step + dx - dz * turn, level + (high - SIGN_LETTER) / 2 + drop + dz + dx * turn)))
            strokes.append(points)
    board.append(brush(strokes, 0.074, front - 0.026))
    parts.append(moved(board, (0, 0, 0), (0, 2.5, 0)))
    group("yard_sign", parts, SIGN, YARD_TURN)
    block_circle(*SIGN, 0.1, low=True)


def make_marks():
    for index, (x, z, radius) in enumerate(FOG):
        pixel.marker(f"yard_fog_{index}", ground(*yard_place(x, z))).scale = (radius, radius, radius)


def make():
    for index, action in enumerate((make_crypt, make_statue, make_tombs, make_pits, make_trees, make_fence, make_graves, make_growth, make_sign, settle_litter, make_wilds, make_marks)):
        random.seed(f"{action.__name__} {index}")
        action()
