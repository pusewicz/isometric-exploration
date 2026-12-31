import math
import random

import bpy
from mathutils import Euler, Vector, noise
from mathutils.bvhtree import BVHTree

import pixel
from parts import box, crust, cylinder, finish, ground, group, lathe, loft, mats, ring, rivets, soften, tube
from world import (BUNKER, BUNKER_DOOR, BUNKER_PANEL, BUNKER_SCALE, BUNKER_SIZE, BUNKER_TURN, EAST_WAY, RANGE_EAST, RANGE_NORTH, RANGE_SOUTH, ROAD_HALF, TALL, block_box, block_circle, blocked, bunker_place,
                   bunker_side, curved, is_free, path_distance, range_depth, road_away, yard_out)

CELL = 0.6
PART = 12.0
LEDGES = ((0.0, 2.1), (1.7, 2.5), (3.6, 2.3), (5.8, 3.4), (8.4, 3.2), (11.4, 4.0), (14.6, 3.4))
TILT = 0.13
FLOOR = -0.25
SPUR, SPUR_LOWER = (28.0, -19.0), 0.68
RECESS = 0.16
LETTERS = {
    "D": [[(0, 0), (0, 1)], [(0, 1), (0.45, 0.98), (0.82, 0.76), (0.86, 0.45), (0.70, 0.14), (0.40, 0.01), (0, 0)]],
    "O": [[(0.45, 1), (0.14, 0.86), (0.0, 0.52), (0.10, 0.16), (0.42, 0.0), (0.76, 0.14), (0.88, 0.50), (0.76, 0.86), (0.40, 1.02)]],
    "N": [[(0, -0.02), (0.03, 1)], [(0.03, 1), (0.80, 0.02)], [(0.80, 0.02), (0.84, 1.05)]],
    "T": [[(-0.04, 0.96), (0.90, 1.02)], [(0.43, 1.0), (0.40, -0.04)]],
    "E": [[(0.02, 1.02), (0, 0)], [(0, 1), (0.78, 0.97)], [(0, 0.52), (0.62, 0.55)], [(0, 0.02), (0.80, 0.0)]],
    "C": [[(0.80, 0.84), (0.46, 1.0), (0.10, 0.80), (0.0, 0.46), (0.14, 0.12), (0.46, 0.0), (0.82, 0.14)]],
    "M": [[(0, 0), (0.06, 1)], [(0.06, 1), (0.44, 0.34)], [(0.44, 0.34), (0.82, 1.02)], [(0.82, 1.02), (0.90, -0.02)]],
    "Y": [[(0, 1.02), (0.42, 0.48)], [(0.86, 1.0), (0.42, 0.48)], [(0.42, 0.48), (0.38, -0.03)]],
    "R": [[(0, 0), (0.02, 1)], [(0.02, 1), (0.50, 1.0), (0.78, 0.80), (0.70, 0.56), (0.02, 0.46)], [(0.30, 0.48), (0.84, -0.04)]],
}
SIGN = (("DO NOT", 2.70, 1.44, -0.02, 0.0), ("ENTER", 0.46, 1.44, 0.01, 0.0))
SIGN_CELL = 0.035
BRUSH = 0.150
BRUSH_SHAPE = Vector((1.55, 1.0))
LETTER_GAP, WORD_GAP = 0.36, 0.42
BEACON_GLASS = ((0.23, 0.12), (0.23, 0.38), (0.21, 0.49), (0.15, 0.57), (0.07, 0.61), (0.0, 0.62))
WHEEL = (RECESS - 0.10, 2.25)
PANEL_FACE = -0.43


def put(name, parts, at, turn=0, lift=0, tilt=(0, 0), size=BUNKER_SCALE):
    made = group(name, parts, bunker_place(*at), turn + BUNKER_TURN, lift * size, tilt)
    made.scale = (size, size, size)
    return made


def close_box(x, z, wide, deep, turn=0.0, room=0.3, low=False):
    block_box(*bunker_place(x, z), wide, deep, turn + BUNKER_TURN, room, low)


def worn(made, amount=0.03, scale=1.6):
    offset = Vector((random.uniform(0, 50), random.uniform(0, 50), 0))
    for vertex in made.data.vertices:
        at = vertex.co * scale + offset
        vertex.co += Vector((noise.noise(at), noise.noise(at + Vector((9, 0, 0))), 0.5 * noise.noise(at + Vector((0, 9, 0))))) * amount
    return made


def peak(x, z):
    return min(max(0.86 + 0.75 * noise.noise(Vector((x * 0.055, z * 0.085, 2.0))) + 0.35 * noise.noise(Vector((x * 0.16, z * 0.16, 8.0))), 0.45), 1.5)


def steep_part(x, z, room, soft):
    u, v = bunker_side(x, z)
    part = min(max(1 - max(abs(u) - 6.5, v - 4.0, -v - 4.0) / soft, 0), 1)
    return part * part * (3 - 2 * part) if room else part


def rock_height(tier, depth, x, z):
    if tier < 0:
        return FLOOR
    start = LEDGES[tier][0]
    after = LEDGES[tier + 1][0] if tier + 1 < len(LEDGES) else start + 4.0
    along = max(depth - start, 0)
    foot = min(along / (after - start), 1)
    height = sum(rise for _, rise in LEDGES[:tier + 1]) + 0.16 * along + 0.55 * foot ** 3
    if tier + 1 == len(LEDGES):
        height += max(along - 2, 0) * (0.25 + 0.7 * max(noise.noise(Vector((x * 0.3, z * 0.3, 6.0))), 0))
    near = steep_part(x, z, False, 4.0)
    size = peak(x, z)
    size += (1.12 - size) * near
    size *= 1 - SPUR_LOWER * min(max(1.6 - math.hypot((x - SPUR[0]) / 11, (z - SPUR[1]) / 9), 0), 1)
    size *= 1 - 0.72 * min(max((z - 44) / 18, 0), 1)
    return height * size + 0.16 * noise.noise(Vector((x * 0.55, z * 0.55, 5.0 + tier))) + 0.06 * noise.noise(Vector((x * 1.6, z * 1.6, 5.0)))


def cut_shape(shape, level, above):
    kept = []
    for k, (a, da) in enumerate(shape):
        b, db = shape[(k + 1) % len(shape)]
        if (da >= level) == above:
            kept.append((a, da))
        if (da >= level) != (db >= level):
            low, high = ((a, da), (b, db)) if da < db else ((b, db), (a, da))
            t = (level - low[1]) / (high[1] - low[1])
            kept.append(((low[0][0] + (high[0][0] - low[0][0]) * t, low[0][1] + (high[0][1] - low[0][1]) * t), level))
    return kept


WALL_STEPS = (0.0, 0.34, 0.7, 1.0)


def wall_place(tier, at, out, step):
    x, z = at
    low, high = rock_height(tier - 1, LEDGES[tier][0], x, z), rock_height(tier, LEDGES[tier][0], x, z)
    if tier > 0:
        low -= 0.03
    level = low + (high - low) * step
    push = 0.0
    if 0 < step < 1:
        push = 0.13 * noise.noise(Vector((x * 0.9, z * 0.9, level * 1.9 + tier * 7))) + 0.10 * noise.noise(Vector((x * 0.25, z * 0.25, level * 3.2)))
        push -= 0.05
    return (x + out[0] * push, -(z + out[1] * push), level)


def slope_out(x, z, known={}):
    key = (round(x * 50), round(z * 50))
    if key not in known:
        dx, dz = range_depth(x + 0.2, z) - range_depth(x - 0.2, z), range_depth(x, z + 0.2) - range_depth(x, z - 0.2)
        size = max(math.hypot(dx, dz), 1e-4)
        known[key] = (-dx / size, -dz / size)
    return known[key]


def band(at):
    level = at.z + 0.16 * at.x * 0.4 + 0.35 * noise.noise(at * 0.12) + 40
    k = int(level / 0.62)
    part = level / 0.62 - k
    tones = (0.90, 1.12, 0.72, 0.98, 1.26, 0.78, 1.02)
    a, b = tones[k % 7], tones[(k + 1) % 7]
    warm = (0.0, 0.03, 0.05, -0.02, 0.0, 0.06, 0.02)[k % 7]
    tone = a + (b - a) * min(max((part - 0.8) / 0.2, 0), 1)
    return tone * (1 + warm), tone, tone * (1 - warm)


def rock_paint(co, normal):
    red, green, blue = band(co)
    low = 0.62 + 0.38 * min(max(co.z, 0) / 1.4, 1)
    flat = min(max((normal.z - 0.55) / 0.35, 0), 1)
    crack = 1 - 0.35 * max(0.0, 1 - abs(noise.noise(Vector((co.x * 0.55, co.y * 0.55, co.z * 0.10)))) / 0.05) * (1 - flat)
    return [min((value + (1.12 - value) * flat * 0.8) * low * crack, 1.3) for value in (red, green, blue)]


def make_range():
    first, last = 19.0, RANGE_EAST
    columns, rows = round((last - first) / CELL), round((RANGE_SOUTH - RANGE_NORTH) / CELL)
    depths = {}
    for r in range(rows + 1):
        for c in range(columns + 1):
            x, z = first + (c + random.uniform(-0.3, 0.3)) * CELL, RANGE_NORTH + (r + random.uniform(-0.3, 0.3)) * CELL
            depths[c, r] = ((x, z), range_depth(x, z) * (1 + 2.8 * steep_part(x, z, True, 3.0)))
    count = round((RANGE_SOUTH - RANGE_NORTH) / PART)
    deep = rows // count
    for part in range(count):
        start = part * deep
        points, faces, known, made_faces = [], [], {}, set()

        def index(at):
            key = tuple(round(value * 500) for value in at)
            if key not in known:
                known[key] = len(points)
                points.append(at)
            return known[key]

        def add(places):
            face = [index(at) for at in places]
            face = [one for k, one in enumerate(face) if one != face[k - 1]]
            if len(set(face)) == len(face) >= 3 and frozenset(face) not in made_faces:
                made_faces.add(frozenset(face))
                faces.append(face)

        for r in range(start, start + deep):
            for c in range(columns):
                a, b, d, e = depths[c, r], depths[c, r + 1], depths[c + 1, r + 1], depths[c + 1, r]
                for shape in ((a, b, d), (a, d, e)) if (r + c) % 2 else ((a, b, e), (b, d, e)):
                    if max(depth for _, depth in shape) < 0:
                        continue
                    for tier, (edge, _) in enumerate(LEDGES):
                        piece = cut_shape(list(shape), edge, True)
                        if len(piece) < 3:
                            break
                        if tier + 1 < len(LEDGES):
                            piece = cut_shape(piece, LEDGES[tier + 1][0], False)
                        if len(piece) >= 3:
                            add([(x, -z, rock_height(tier, depth, x, z)) for (x, z), depth in piece])
                        line = [at for at, depth in cut_shape(list(shape), edge, True) if depth == edge]
                        if len(line) == 2 and min(depth for _, depth in shape) < edge:
                            (ax, az), (bx, bz) = line
                            out = slope_out((ax + bx) / 2, (az + bz) / 2)
                            if (bx - ax) * out[1] - (bz - az) * out[0] > 0:
                                line.reverse()
                            for low, high in zip(WALL_STEPS, WALL_STEPS[1:]):
                                add([wall_place(tier, at, slope_out(*at), step) for at, step in ((line[0], low), (line[1], low), (line[1], high), (line[0], high))])
        middle = Vector((first + (last - first) / 2, -(RANGE_NORTH + (start + deep / 2) * CELL), 0))
        made = pixel.mesh(f"yonder_range_{part}", points, faces, mats["cliff"][0])
        kept = random.getstate()
        random.seed("cliff")
        finish(made, "cliff", False)
        random.setstate(kept)
        pixel.paint(made, rock_paint)
        soften(made, 26)
        for vertex in made.data.vertices:
            vertex.co -= middle
        made.location = middle
    blocked.append((lambda px, pz: px > 19 and range_depth(px, pz) > -0.35, TALL))


def rubble_near(reach):
    for _ in range(400):
        x, z = random.uniform(22, 46), random.uniform(-84, 56)
        depth = range_depth(x, z)
        if -reach < depth < 0.1:
            u, v = bunker_side(x, z)
            if abs(u) < 7.3 and -2 < v < 9 or yard_out(x, z) < 1.8 or road_away(x, z) < ROAD_HALF + 0.9:
                continue
            return x, z
    raise SystemExit("No place for a rock")


def boulder(k):
    rock = pixel.ball(f"boulder_{k}", 0.5, mats["cliff"][0], 3)
    cuts = []
    for _ in range(11):
        way = Vector((random.gauss(0, 1), random.gauss(0, 1), random.gauss(0, 0.8))).normalized()
        cuts.append((way, random.uniform(0.24, 0.40)))
    for vertex in rock.data.vertices:
        for way, reach in cuts:
            vertex.co -= way * max(vertex.co.dot(way) - reach, 0)
        vertex.co = Vector((vertex.co.x * 1.25, vertex.co.y, vertex.co.z * 0.9)) * (1 + 0.05 * noise.noise(vertex.co * 5))
    finish(rock, "cliff")
    return pixel.library(soften(rock, 24))


def make_scree():
    boulders = [boulder(k) for k in range(5)]
    for index in range(230):
        large = index < 56
        x, z = rubble_near(1.3 if large else 3.2)
        size = random.uniform(0.9, 2.0) if large else random.uniform(0.18, 0.75)
        if path_distance(x, z, [EAST_WAY]) < 2.2 + size / 2:
            continue
        pixel.place(random.choice(boulders), f"yonder_rock_{index}", ground(x, z, -0.08 * size), (random.uniform(-14, 14), random.uniform(-14, 14), random.uniform(0, 360)), size)
        if size > 0.6:
            block_circle(x, z, size * 0.42, low=size < 1.7)
    for index in range(110):
        x, z = random.uniform(24, 49), random.uniform(-84, 54)
        depth = range_depth(x, z)
        if depth < 0.8 or steep_part(x, z, False, 4.0) > 0:
            continue
        tier = max(k for k, (edge, _) in enumerate(LEDGES) if edge <= depth)
        size = random.uniform(0.4, 1.9)
        pixel.place(random.choice(boulders), f"yonder_crag_{index}", ground(x, z, rock_height(tier, depth, x, z) - 0.10 * size), (random.uniform(-20, 20), random.uniform(-20, 20), random.uniform(0, 360)), (size, size, size * random.uniform(0.8, 1.5)))


def smooth_way(step):
    fine = [Vector((*at, 0)) for at in curved(EAST_WAY)]
    places, passed, wanted = [], 0.0, 0.0
    for a, b in zip(fine, fine[1:]):
        length = (b - a).length
        while wanted <= passed + length:
            at = a.lerp(b, (wanted - passed) / length)
            places.append((at.x, at.y, math.degrees(math.atan2(-(b.y - a.y), b.x - a.x))))
            wanted += step
        passed += length
    return places


def road_plate(long, wide, seed, torn):
    outline = []
    corners = [(-long / 2, -wide / 2), (long / 2, -wide / 2), (long / 2, wide / 2), (-long / 2, wide / 2)]
    for (ax, ay), (bx, by) in zip(corners, corners[1:] + corners[:1]):
        for k in range(6):
            t = k / 6
            x, y = ax + (bx - ax) * t, ay + (by - ay) * t
            bite = max(noise.noise(Vector((x * 1.3 + seed * 9, y * 1.3, 0))) + 0.08, 0) * torn
            outline.append((x - x * bite, y - y * bite))
    inner = [(x * 0.975, y * 0.975) for x, y in outline]
    return loft("plate", [[(x, y, -0.10) for x, y in outline], [(x, y, 0.022) for x, y in outline], [(x, y, 0.040) for x, y in inner]], "road", random.uniform(0.92, 1.12))


def make_road():
    places = smooth_way(2.3)
    plates, count = [], len(places)
    for index, (x, z, turn) in enumerate(places):
        u, v = bunker_side(x, z)
        if v < 5.2 and abs(u) < 5:
            continue
        for side in (-1, 1):
            if random.random() < max(0.3 - index * 0.05, 0.03):
                continue
            plate = road_plate(2.22, 1.62, index * 2 + side, 0.75 if index < 3 else 0.34)
            plate.location = (0, side * 0.84, 0)
            a = math.radians(turn)
            plate.location = (x + math.sin(a) * side * -0.84, -z + math.cos(a) * side * 0.84, 0)
            plate.rotation_euler = [math.radians(angle) for angle in (random.gauss(0, 0.5), random.gauss(0, 0.4), turn + random.gauss(0, 1.2))]
            plates.append(plate)
            if index > 2 and side == 1 and index % 2 == 0:
                mark = box("mark", (1.1, 0.10, 0.012), "bone", (x, -z, 0.0425), (0, 0, turn + random.gauss(0, 1.0)), tone=0.9)
                plates.append(mark)
    made = pixel.join("yonder_road", plates)
    middle = Vector((places[count // 2][0], -places[count // 2][1], 0))
    for vertex in made.data.vertices:
        vertex.co = made.matrix_world @ vertex.co - middle
    made.matrix_world.identity()
    made.rotation_euler, made.scale = (0, 0, 0), (1, 1, 1)
    made.location = middle
    posts = smooth_way(4.1)
    for index, (x, z, turn) in enumerate(posts[:-3]):
        a = math.radians(turn)
        for side in (-1, 1):
            if random.random() < 0.22:
                continue
            px, pz = x - math.sin(a) * side * 2.35, z - math.cos(a) * side * 2.35
            if not is_free(px, pz, 0) or range_depth(px, pz) > -0.8:
                continue
            fallen = random.random() < 0.2
            parts = [cylinder("post", 0.085, 0.95, "concrete", sides=8, top=0.075), cylinder("stripe", 0.092, 0.17, "plate_red", (0, 0, 0.66), sides=8), cylinder("foot", 0.14, 0.08, "concrete_dark", sides=8)]
            group(f"yonder_post_{index}_{side + 1}", parts, (px, pz), random.uniform(0, 360), 0.09 if fallen else -0.02, (86, 0) if fallen else (random.gauss(0, 5), random.gauss(0, 5)))
            if not fallen:
                block_circle(px, pz, 0.05, low=True)


def make_poles():
    tops = []
    for index, (x, z, lean) in enumerate(((16.8, 3.6, 3), (20.9, 0.4, -4), (24.6, -4.9, 5))):
        turn = (8, 28, 52)[index]
        parts = [cylinder("pole", 0.15, 5.6, "post", sides=10, top=0.10), box("arm", (1.5, 0.12, 0.14), "plank_dark", (0, -0.12, 4.95), bevel=0.02), box("arm", (1.0, 0.11, 0.12), "plank_dark", (0, -0.12, 4.45), bevel=0.02)]
        parts.append(tube("brace", [(-0.55, -0.12, 4.98), (0, -0.14, 4.55), (0.55, -0.12, 4.98)], 0.022, "chain", 5))
        places = []
        for side in (-0.66, 0.66):
            parts.append(lathe("cup", [(0.0, 0), (0.05, 0), (0.05, 0.05), (0.075, 0.07), (0.075, 0.12), (0.04, 0.17), (0.0, 0.18)], "jar", 10, (side, -0.12, 5.08)))
            places.append(Vector((side, -0.12, 5.2)))
        made = group(f"yonder_pole_{index}", parts, (x, z), turn + 90, 0, (lean, 1.5))
        bpy.context.view_layer.update()
        tops.append([made.matrix_world @ at for at in places])
        block_circle(x, z, 0.1)
    wall = [Vector((*bunker_place(-4.7 + 0.5 * k, 0.0), 6.2 * BUNKER_SCALE)) for k in range(2)]
    wall = [Vector((at.x, -at.y, at.z)) for at in wall]
    for index, (first, second) in enumerate(zip(tops, [*tops[1:], wall])):
        wires = []
        for k in range(2):
            a, b = first[k], second[k]
            if index == 0 and k == 1:
                end = Vector((a.x + 0.7, a.y - 0.4, 0.05))
                points = [a, a + Vector((0.12, -0.05, -0.9)), a + Vector((0.2, -0.12, -3.0)), Vector((a.x + 0.3, a.y - 0.2, 0.25)), end, end + Vector((0.9, 0.3, -0.01)), end + Vector((1.5, -0.2, 0))]
            else:
                sag = 0.9 + 0.25 * k
                points = [a.lerp(b, t) - Vector((0, 0, sag * 4 * t * (1 - t))) for t in (j / 14 for j in range(15))]
            wires.append(tube("wire", points, 0.022, "dark", 4))
        made = pixel.join(f"yonder_wire_{index}", wires)
        middle = Vector((first[0].x, first[0].y, 0))
        for vertex in made.data.vertices:
            vertex.co -= middle
        made.location = middle


def upright(outline, front, back, mat, bevel=0.05, tone=1.0):
    middle = (sum(x for x, _ in outline) / len(outline), sum(z for _, z in outline) / len(outline))
    inner = [(x + math.copysign(min(bevel, abs(middle[0] - x)), middle[0] - x), z + math.copysign(min(bevel, abs(middle[1] - z)), middle[1] - z)) for x, z in outline]
    return loft("slab", [[(x, y, z) for x, z in points] for y, points in ((front, inner), (front + bevel, outline), (back, outline))], mat, tone)


def door_slab():
    wide, high, face = BUNKER_DOOR[0] - 0.02, BUNKER_DOOR[1], RECESS
    parts = [box("slab", (wide, 0.40, high), "door", (0, face + 0.2, 0.04), bevel=0.03)]
    for z, tall in ((0.05, 0.30), (2.08, 0.34), (4.26, 0.40)):
        parts.append(box("rib", (wide - 0.04, 0.12, tall), "door_dark", (0, face - 0.04, z), bevel=0.03))
    parts += [box("edge", (0.20, 0.10, high - 0.1), "door_dark", (side * (wide / 2 - 0.12), face - 0.03, 0.09), bevel=0.03) for side in (-1, 1)]
    bolts = [(Vector((wide * ((k + 0.5) / 18 - 0.5), face - 0.105, z)), (0, -1, 0)) for k in range(18) for z in (0.20, 2.17, 2.34, 4.46) if z < 1 or z > 3 or abs(k - 8.5) > 2]
    parts.append(rivets("bolts", bolts, 0.038))
    return parts


def lock_wheel():
    face, z = 0.0, 0.0
    parts = [lathe("hub", [(0.36, 0), (0.36, 0.07), (0.32, 0.10), (0.25, 0.10), (0.23, 0.05), (0.13, 0.05), (0.12, 0.15), (0.08, 0.17), (0.0, 0.17)], "iron_smooth", 28, (0, face, z), (90, 0, 0))]
    parts += [box("spoke", (0.055, 0.05, 0.64), "chain", (0, face - 0.09, z), (0, a, 0), 0.012, base=False) for a in (20, 80, 140)]
    parts.append(rivets("bolts", [(Vector((math.cos(a) * 0.285, face - 0.10, z + math.sin(a) * 0.285)), (0, -1, 0)) for a in (math.tau * k / 12 for k in range(12))], 0.022))
    return parts


def sign_strokes():
    lines = []
    for text, low, high, lean, shift in SIGN:
        spaces = text.count(" ")
        total = BUNKER_DOOR[0] - 0.75
        step = (total + LETTER_GAP - spaces * WORD_GAP) / (len(text) - spaces)
        wide = (step - LETTER_GAP) / 0.86
        x = shift - total / 2
        for letter in text:
            if letter == " ":
                x += WORD_GAP
                continue
            drop, turn, size = random.uniform(-0.05, 0.05), random.uniform(-0.05, 0.05), random.uniform(0.96, 1.05)
            for stroke in LETTERS[letter]:
                points = []
                for px, pz in stroke:
                    dx, dz = px * wide * size, pz * high * size
                    points.append(Vector((x + dx - dz * turn, low + drop + dz + dx * turn + (x + dx) * lean)))
                lines.append(points)
            x += step
    return lines


def away_from(point, a, b):
    side, way = (b - a) * BRUSH_SHAPE, (point - a) * BRUSH_SHAPE
    t = min(max(way.dot(side) / max(side.length_squared, 1e-6), 0), 1)
    return (way - side * t).length


def make_sign(parts):
    trees = []
    for one in parts:
        data = one.data
        matrix = one.matrix_basis
        trees.append(BVHTree.FromPolygons([matrix @ vertex.co for vertex in data.vertices], [list(polygon.vertices) for polygon in data.polygons]))
    strokes = sign_strokes()
    pieces = [(a, b) for stroke in strokes for a, b in zip(stroke, stroke[1:])]
    drips = []
    for stroke in strokes:
        for at in random.sample(stroke, min(2, len(stroke))):
            if random.random() < 0.34:
                drips.append((at + Vector((random.uniform(-0.05, 0.05), 0)), random.uniform(0.18, 0.75), random.uniform(0.014, 0.026)))
    specks = [(at + Vector((random.gauss(0, 0.20), random.gauss(0, 0.20))), random.uniform(0.012, 0.030)) for stroke in strokes for at in stroke for _ in range(5)]
    low_x, high_x, low_z, high_z = -BUNKER_DOOR[0] / 2 + 0.05, BUNKER_DOOR[0] / 2 - 0.05, 0.06, BUNKER_DOOR[1] - 0.05
    columns, rows = int((high_x - low_x) / SIGN_CELL), int((high_z - low_z) / SIGN_CELL)

    def covered(at):
        away = min(away_from(at, a, b) for a, b in pieces)
        rough = 0.022 * noise.noise(Vector((at.x * 9, at.y * 9, 1))) + 0.018 * noise.noise(Vector((at.x * 24, at.y * 24, 5)))
        thin = noise.noise(Vector((at.x * 2.2, at.y * 2.2, 9)))
        if away < BRUSH + rough and not (thin > 0.66 and noise.noise(Vector((at.x * 31, at.y * 31, 2))) > 0.05):
            return True
        for start, length, wide in drips:
            if abs(at.x - start.x) < wide and 0 < start.y - at.y < length + 0.1:
                return True
        return any((at - spot).length < size for spot, size in specks)

    def front(at):
        best = None
        for tree in trees:
            hit = tree.ray_cast(Vector((at.x, -3, at.y)), Vector((0, 1, 0)), 5)
            if hit[0] and (best is None or hit[0].y < best):
                best = hit[0].y
        return best

    points, faces = [], []
    for r in range(rows):
        run = None
        for c in range(columns + 1):
            at = Vector((low_x + (c + 0.5) * SIGN_CELL, low_z + (r + 0.5) * SIGN_CELL))
            level = front(at) if c < columns and covered(at) else None
            if level is not None and level > RECESS + 0.05:
                level = None
            if run and (level is None or abs(level - run[1]) > 0.004):
                x0, x1, z0, z1 = low_x + run[0] * SIGN_CELL, low_x + c * SIGN_CELL, low_z + r * SIGN_CELL, low_z + (r + 1) * SIGN_CELL
                y = run[1] - 0.012
                faces.append(tuple(range(len(points), len(points) + 4)))
                points += [(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)]
                run = None
            if level is not None and run is None:
                run = (c, level)
    made = finish(pixel.mesh("sign", points, faces, mats["spray"][0]), "spray", False)
    return pixel.paint(made, lambda co, normal: 0.94 + 0.10 * noise.noise(Vector((co.x * 1.4, co.z * 1.4, 3))))


def beacon_cage():
    parts = [cylinder("base", 0.31, 0.13, "iron", sides=20, top=0.28), ring("band", 0.245, 0.33, "chain", 0.035, 0.02, 20)]
    for k in range(4):
        a = math.tau * (k + 0.5) / 4
        parts.append(tube("guard", [(math.cos(a) * reach, math.sin(a) * reach, z) for reach, z in ((0.27, 0.10), (0.27, 0.42), (0.20, 0.58), (0.06, 0.67))], 0.014, "chain", 5))
    parts.append(cylinder("knob", 0.07, 0.04, "chain", (0, 0, 0.65), sides=8))
    parts.append(cylinder("flange", 0.38, 0.035, "iron", sides=20, top=0.37))
    parts.append(rivets("bolts", [(Vector((math.cos(a) * 0.345, math.sin(a) * 0.345, 0.034)), (0, 0, 1)) for a in (math.tau * k / 6 for k in range(6))], 0.024, "chain"))
    return parts


def beacon_beam():
    points, faces = [], []
    for reach, z in BEACON_GLASS[:-1]:
        for k in range(9):
            a = math.radians((k / 8 - 0.5) * 100)
            points.append((math.cos(a) * (reach + 0.006), math.sin(a) * (reach + 0.006), z + 0.004))
    for r in range(len(BEACON_GLASS) - 2):
        faces += [(r * 9 + k, r * 9 + k + 1, r * 9 + k + 10, r * 9 + k + 9) for k in range(8)]
    return finish(pixel.mesh("beam", points, faces, mats["beacon"][0]), "beacon")


def make_bunker():
    wide, high = BUNKER_SIZE
    half, door, top = wide / 2, BUNKER_DOOR[0] / 2, BUNKER_DOOR[1]
    parts = []
    for side in (-1, 1):
        outline = [(side * (door + 0.10), -0.3), (side * half, -0.3), (side * (half - 0.35), high - 0.5), (side * (half - 0.9), high), (side * (door + 0.10), high)]
        parts.append(worn(upright(outline, 0.0, 1.4, "concrete", 0.08), 0.02))
        jamb = [(side * (door - 0.02), -0.3), (side * (door + 0.62), -0.3), (side * (door + 0.62), top + 0.7), (side * (door + 0.28), top + 0.7), (side * (door - 0.02), top + 0.30)]
        parts.append(upright(jamb, -0.03, 1.3, "concrete_dark", 0.06))
        for k in range(5):
            z = 0.12 + k * 0.40
            parts.append(upright([(side * (door + 0.03), z), (side * (door + 0.57), z + 0.22), (side * (door + 0.57), z + 0.42), (side * (door + 0.03), z + 0.20)], -0.045, 0.0, "plate_ochre", 0.008))
        parts.append(worn(box("rib", (0.55, 0.50, high - 1.0), "concrete", (side * (half - 1.05), -0.18, -0.2), bevel=0.07), 0.02))
        parts.append(worn(box("rib_cap", (0.70, 0.66, 0.22), "concrete_dark", (side * (half - 1.05), -0.18, high - 1.22), bevel=0.05), 0.015))
    parts.append(worn(upright([(-door - 0.12, top + 0.1), (door + 0.12, top + 0.1), (door + 0.12, high), (-door - 0.12, high)], 0.0, 1.4, "concrete", 0.05), 0.012))
    parts.append(upright([(-door - 0.30, top + 0.02), (door + 0.30, top + 0.02), (door + 0.30, top + 0.55), (door + 0.02, top + 0.80), (-door - 0.02, top + 0.80), (-door - 0.30, top + 0.55)], -0.05, 1.2, "concrete_dark", 0.07))
    parts.append(worn(box("crown", (wide - 1.4, 2.2, 0.34), "concrete_dark", (0, 0.95, high - 0.06), bevel=0.08), 0.03))
    parts.append(box("hollow", (BUNKER_DOOR[0] + 0.3, 0.1, top + 0.2), "dark", (0, 1.15, -0.1)))
    parts.append(box("sill", (BUNKER_DOOR[0] + 0.1, 1.1, 0.10), "iron", (0, 0.35, -0.045), bevel=0.02))
    for x in (-2.4, 2.4):
        parts.append(box("vent", (1.5, 0.10, 0.62), "iron", (x, -0.02, high - 0.98), bevel=0.02))
        parts += [box("slat", (1.36, 0.05, 0.05), "dark", (x, -0.075, high - 0.90 + 0.12 * k)) for k in range(4)]
    joints = [box("joint", (0.03, 0.02, high - 0.8), "dark", (side * (door + 1.02), -0.005, 0.0)) for side in (-1, 1)]
    parts += joints
    for side in (-1, 1):
        for k in range(3):
            z = 1.1 + k * 1.7
            parts.append(rivets("ties", [(Vector((side * (door + x), -0.002, z)), (0, -1, 0)) for x in (0.82, 1.25)], 0.045, "dark"))
    x, y = BUNKER_PANEL, PANEL_FACE
    parts += [box("panel", (0.46, 0.14, 0.66), "door_dark", (x, y - 0.07, 1.05), bevel=0.02), box("screen", (0.30, 0.03, 0.18), "dark", (x, y - 0.145, 1.45)), box("hood", (0.52, 0.24, 0.04), "iron", (x, y - 0.12, 1.73), (8, 0, 0), 0.01)]
    parts.append(rivets("keys", [(Vector((x - 0.09 + 0.09 * i, y - 0.142, 1.15 + 0.08 * j)), (0, -1, 0)) for i in range(3) for j in range(3)], 0.026, "bone"))
    parts.append(tube("cable", [(x, y - 0.03, 1.05), (x + 0.02, y - 0.04, 0.5), (x + 0.10, y - 0.05, 0.12), (x + 0.5, y - 0.12, 0.03)], 0.03, "dark", 6))
    parts += [tube("bar", [(1.35, 0.6, high + 0.2), (1.35, 0.6, high + 2.4)], 0.035, "chain", 6), tube("bar", [(1.0, 0.6, high + 1.9), (1.7, 0.6, high + 1.9)], 0.022, "chain", 5), tube("bar", [(1.12, 0.6, high + 1.45), (1.58, 0.6, high + 1.45)], 0.022, "chain", 5)]
    for vent in (-3.0, -1.9):
        parts += [cylinder("stack", 0.27, 0.9, "iron", (vent, 0.75, high + 0.2), sides=16), cylinder("stack_cap", 0.42, 0.20, "zinc", (vent, 0.75, high + 1.18), sides=16, top=0.10)]
    put("yonder_bunker", parts, (0, 0))
    slab = door_slab()
    sign = make_sign(slab)
    put("yonder_door", slab, (0, 0))
    put("yonder_wheel", lock_wheel(), (0, -WHEEL[0]), 0, WHEEL[1])
    put("yonder_sign", [sign], (0, 0))
    lamp = [tube("arm", [(0, 0.0, 0.0), (0, -0.40, 0.10), (0, -0.62, 0.02)], 0.028, "chain", 6), lathe("shade", [(0.05, 0.05), (0.09, 0.04), (0.22, -0.10), (0.20, -0.10), (0.06, 0.02), (0.0, 0.02)], "iron", 16, (0, -0.62, 0.02))]
    put("yonder_lamp_arm", lamp, (0, 0.16), 0, top + 0.56)
    put("yonder_lamp", [pixel.ball("bulb", 0.09, mats["bulb"][0], 2, (0, -0.62, -0.05))], (0, 0.16), 0, top + 0.56)
    for index, side in enumerate((-1, 1)):
        for name, parts in (("beacon", [lathe("glass", BEACON_GLASS, "beacon", 20)]), ("beam", [beacon_beam()]), ("cage", beacon_cage())):
            put(f"yonder_{name}_{index}", parts, (side * 3.70, 0), 0, high - 0.67, (90, 0))
    x, z = bunker_place(0, 0.92)
    pixel.marker("yonder_light", ground(x, z, (top + 0.25) * BUNKER_SCALE))
    close_box(0, -0.4, (wide + 0.4) * BUNKER_SCALE, 1.6 * BUNKER_SCALE, 0, 0.35)
    for side in (-1, 1):
        steps = [(-0.4, 4.6), (1.0, 3.7), (2.3, 2.7), (3.6, 1.6), (4.6, 0.9)] if side < 0 else [(-0.4, 1.5), (0.7, 1.1), (1.9, 0.8), (3.2, 0.6), (4.6, 0.45)]
        outline = [(v, tall) for v, tall in steps]
        shape = [(steps[0][0], -0.3), (steps[-1][0], -0.3), *reversed(outline)]
        thick = 0.42
        sections = [[(side * 0.0 + x, -v, tall) for v, tall in shape] for x in (-thick / 2, thick / 2)]
        wall = worn(loft("wing", sections, "concrete"), 0.03)
        cap = [box("coping", (thick + 0.16, math.hypot(b[0] - a[0], b[1] - a[1]) + 0.04, 0.12), "concrete_dark", (0, -(a[0] + b[0]) / 2, (a[1] + b[1]) / 2 - 0.02), (math.degrees(math.atan2(b[1] - a[1], -(b[0] - a[0]))) - 180, 0, 0), 0.03) for a, b in zip(steps, steps[1:])]
        at = (side * (half - 0.25), 0.2)
        put(f"yonder_wing_{side + 1}", [wall, *cap], at, side * 14)
        a = math.radians(side * 14)
        close_box(at[0] + math.sin(a) * 2.2, at[1] + math.cos(a) * 2.2, thick * BUNKER_SCALE, 4.8 * BUNKER_SCALE, side * 14, 0.2, low=side > 0)


def make_apron():
    parts = []
    for i in range(5):
        for j in range(3):
            u, v = (i - 2) * 1.86, 1.55 + j * 1.62
            if (i, j) in ((0, 2), (4, 2)):
                continue
            made = box("slab", (1.82, 1.58, 0.14), "concrete" if (i + j) % 3 else "concrete_dark", (u + random.gauss(0, 0.012), -v, -0.10), (random.gauss(0, 0.45), random.gauss(0, 0.45), random.gauss(0, 0.5)), 0.03, tone=random.uniform(0.9, 1.04))
            parts.append(made)
    put("yonder_apron", parts, (0, 0))


def barrier():
    profile = [(-0.36, -0.04), (0.36, -0.04), (0.36, 0.10), (0.17, 0.36), (0.11, 0.92), (-0.11, 0.92), (-0.17, 0.36), (-0.36, 0.10)]
    parts = [worn(loft("block", [[(x, y, z) for y, z in profile] for x in (-0.95, -0.4, 0.4, 0.95)], "concrete"), 0.03)]
    for k in (-1, 0, 1):
        parts.append(box("stripe", (0.26, 0.245, 0.17), "plate_red", (k * 0.60, 0, 0.70), (0, 0, 0), 0.005))
    parts += [tube("loop", [(side * 0.95, 0, 0.55), (side * 1.05, 0, 0.60), (side * 1.05, 0, 0.72), (side * 0.95, 0, 0.77)], 0.022, "chain", 5) for side in (-1, 1)]
    return pixel.join("barrier", parts, True)


def hedgehog():
    parts = []
    for turn, tilt in ((0, (38, 0)), (118, (38, 0)), (236, (38, 0))):
        beam = [box("flange", (0.05, 0.22, 2.1), "iron", (side * 0.10, 0, 0), base=False) for side in (-1, 1)] + [box("web", (0.17, 0.05, 2.1), "iron", (0, 0, 0), base=False)]
        made = pixel.join("beam", beam)
        made.rotation_euler = Euler((math.radians(tilt[0] + 14), 0, math.radians(turn)))
        parts.append(made)
    made = pixel.join("hedgehog", parts, True)
    for vertex in made.data.vertices:
        vertex.co.z += 0.62
    return made


def make_defence():
    block, cross = barrier(), hedgehog()
    for index, (u, v, turn, tilt) in enumerate(((-3.1, 7.1, 6, 0), (-1.2, 7.7, -8, 0), (4.3, 6.9, -16, 0), (4.5, 9.4, 64, 0), (-4.9, 5.6, 48, 0), (3.2, 11.9, 30, 84))):
        at = bunker_place(u, v)
        pixel.place(block, f"yonder_block_{index}", ground(*at, 0.33 if tilt else 0), (tilt, 0, turn + BUNKER_TURN), 1)
        close_box(u, v, 2.0, 0.6, turn, 0.15, low=True)
    for index, (u, v) in enumerate(((-6.1, 7.6), (-4.4, 9.4), (6.4, 6.2))):
        x, z = bunker_place(u, v)
        pixel.place(cross, f"yonder_cross_{index}", ground(x, z), (0, 0, index * 47), 1)
        block_circle(x, z, 0.55, low=True)
    x, z = 23.4, 7.4
    parts = [tube("leg", [(side * 0.45, 0, -0.1), (side * 0.45, 0, 1.75)], 0.045, "chain", 6) for side in (-1, 1)]
    parts += [box("board", (1.35, 0.05, 0.86), "plate_ochre", (0, -0.06, 0.92), bevel=0.01), box("face", (1.24, 0.02, 0.76), "bone", (0, -0.09, 0.97))]
    parts.append(loft("sign", [[(px, y, pz) for px, pz in ((-0.46, 1.02), (0.46, 1.02), (0, 1.70))] for y in (-0.112, -0.10)], "spray"))
    parts += [box("bar", (0.10, 0.02, 0.28), "bone", (0, -0.118, 1.24)), box("dot", (0.10, 0.02, 0.09), "bone", (0, -0.118, 1.08))]
    group("yonder_board", parts, (x, z), 12, 0, (-6, 3))
    block_box(x, z, 1.1, 0.1, 12, 0.2, low=True)
    for index, (u, v, kind) in enumerate(((-4.3, 2.0, "plate_red"), (-3.75, 2.7, "plate_ochre"))):
        parts = [cylinder("drum", 0.34, 0.95, kind, sides=20), ring("hoop", 0.345, 0.30, "chain", 0.05, 0.015, 20), ring("hoop", 0.345, 0.62, "chain", 0.05, 0.015, 20), cylinder("lid", 0.30, 0.02, "iron", (0, 0, 0.945), sides=20)]
        put(f"yonder_drum_{index}", parts, (u, v), index * 70, 0.36 if index else 0.04, (88, 0) if index else (0, 0), 1)
        close_box(u, v, 0.7, 0.9 if index else 0.7, index * 70, 0.12, low=True)


def make_growth():
    grass = bpy.data.objects["grass_tuft"]
    rocks = [bpy.data.objects[f"rock_{k}"] for k in range(5)]
    for index in range(170):
        source, low, high = (grass, 0.35, 0.95) if index % 2 else (rocks[index // 2 % 5], 0.12, 0.6)
        for _ in range(40):
            x, z = random.uniform(24, 41), random.uniform(-80, 52)
            if index % 3 == 0:
                x, z = random.uniform(17, 37), random.uniform(-8, 16)
            u, v = bunker_side(x, z)
            on_slabs = abs(u) < 4.8 and 0 < v < 6
            if range_depth(x, z) < -0.5 and is_free(x, z, 0) and path_distance(x, z, [EAST_WAY]) > 1.9 and not on_slabs and yard_out(x, z) > 0.6 and road_away(x, z) > ROAD_HALF:
                break
        else:
            continue
        size = random.uniform(low, high)
        pixel.place(source, f"yonder_scrap_{index}", ground(x, z, (index % 12) * 0.0016 if source is grass else -0.05 * size), (0, 0, random.uniform(0, 360)), size)


def settle():
    names = ("prop_litter_", "prop_north_")
    for made in sorted((one for one in bpy.data.objects if one.name.startswith(names)), key=lambda one: one.name):
        x, z = made.location.x, -made.location.y
        if x < 16 or (range_depth(x, z) < -0.2 and path_distance(x, z, [EAST_WAY]) > 1.8):
            continue
        for _ in range(300):
            x, z = random.uniform(19, 36), random.uniform(z - 8, z + 8)
            if range_depth(x, z) < -0.6 and is_free(x, z, 0) and path_distance(x, z, [EAST_WAY]) > 1.9 and yard_out(x, z) > 0.6 and road_away(x, z) > ROAD_HALF:
                break
        made.location.x, made.location.y = x, -z


def make():
    for index, action in enumerate((make_range, make_bunker, make_apron, make_road, make_poles, make_defence, make_scree, make_growth, settle)):
        random.seed(f"{action.__name__} {index}")
        action()
