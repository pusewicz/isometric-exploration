import math
import random

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector, noise

import pixel
from parts import box, crust, cylinder, finish, ground, group, lathe, loft, mats, ring, rivets, soften, tube, twisted
from world import HIGHWAY_CAR, HIGHWAY_HALF, HIGHWAY_TURN, block_box, block_circle, highway_place, highway_side, is_free, range_depth

WEST, EAST = -47.0, 31.0
SECTION = 6.5
CELL = 0.25
SURFACE = 0.045
SLOPE = 0.16
EDGE, EDGE_DROP = 0.01, 0.03
SECOND = 12.6
MEDIAN = 6.3
CAR_TURN = 9.0
WHEELS = ((1.23, -1), (1.23, 1), (-1.08, -1), (-1.08, 1))
WHEEL = 0.335
RUST = Vector((0.98, 0.44, 0.27))
DUST = Vector((1.60, 1.46, 1.32))


def put(name, parts, at, turn=0, lift=0, tilt=(0, 0)):
    return group(f"yonder_south_{name}", parts, highway_place(*at), turn + HIGHWAY_TURN, lift, tilt)


def close_box(u, v, wide, deep, turn=0.0, room=0.3, low=False):
    block_box(*highway_place(u, v), wide, deep, turn + HIGHWAY_TURN, room, low)


def smooth_step(value):
    value = min(max(value, 0), 1)
    return value * value * (3 - 2 * value)


def road_height(u, v, lane):
    rough = noise.noise(Vector((u * 0.12, v * 0.16, 21.0 + lane)))
    fine = noise.noise(Vector((u * 0.55, v * 0.55, 23.0 + lane)))
    grain = noise.noise(Vector((u * 1.7, v * 1.7, 25.0 + lane)))
    middle = SECOND if lane else 0.0
    edge = HIGHWAY_HALF - abs(v - middle)
    buried = 0.34 if lane else -0.40
    buried += 1.05 * rough + 0.26 * fine + 0.10 * grain
    buried += 0.75 * smooth_step(1 - edge / 1.5)
    if lane == 0:
        buried -= 0.45 * smooth_step(1 - math.hypot(u - HIGHWAY_CAR[0], v - HIGHWAY_CAR[1]) / 9)
        buried = max(buried, smooth_step((u - 21) / 8) * 1.2 + 0.4 * fine - 0.4)
    height = min(SURFACE, SURFACE - SLOPE * buried)
    return height if height > EDGE else height - EDGE_DROP


def road_paint(lane):
    def paint(co, normal):
        u, v = co.x, -co.y
        middle = SECOND if lane else 0.0
        height = road_height(u, v, lane)
        cover = smooth_step(1 - (height + 0.01) / 0.052) * 0.92
        blown = 0.5 + noise.noise(Vector((u * 0.35, v * 0.9, 31.0))) + 0.5 * noise.noise(Vector((u * 1.4, v * 2.8, 33.0)))
        cover = max(cover, 0.30 * smooth_step(blown * 1.4 - 0.5))
        tone = 0.84 + 0.12 * noise.noise(Vector((u * 0.22, v * 0.4, 35.0))) + 0.05 * noise.noise(Vector((u * 2.6, v * 2.6, 37.0)))
        for lane_middle in (-2.0, 2.0):
            for wheel in (-0.85, 0.85):
                tone -= 0.13 * math.exp(-((v - middle - lane_middle - wheel) / 0.32) ** 2)
            tone -= 0.09 * math.exp(-((v - middle - lane_middle) / 0.3) ** 2)
        for k, (pu, pv, wide, deep) in enumerate(((-17.5, 1.9, 3.4, 1.7), (-3.2, 2.1, 2.2, 1.9), (6.5, -2.0, 4.2, 1.8), (-29.0, -2.1, 3.0, 1.8), (13.5, 1.6, 2.6, 2.2))):
            if lane == 0 and abs(u - pu) < wide / 2 and abs(v - pv) < deep / 2:
                tone *= 0.74 if k % 2 else 0.80
        color = Vector((tone, tone, tone))
        return [min(value, 1.95) for value in color.lerp(DUST, cover)]

    return paint


def center(made):
    middle = sum((vertex.co for vertex in made.data.vertices), Vector()) / len(made.data.vertices)
    middle.z = 0
    for vertex in made.data.vertices:
        vertex.co -= middle
    return middle


def lay(name, points, faces, mat, paint):
    made = finish(pixel.mesh(f"yonder_south_{name}", points, faces, mats[mat][0]), mat, False)
    pixel.paint(made, paint)
    made.data.shade_smooth()
    middle = center(made)
    made.location = ground(*highway_place(middle.x, -middle.y))
    made.rotation_euler = (0, 0, math.radians(HIGHWAY_TURN))
    return made


def make_road():
    for lane, middle in ((0, 0.0), (1, SECOND)):
        for part in range(round((EAST - WEST) / SECTION)):
            points, faces, known = [], [], {}

            def corner(c, r):
                if (c, r) not in known:
                    u, v = WEST + c * CELL, middle - HIGHWAY_HALF + r * CELL
                    known[c, r] = len(points)
                    points.append((u, -v, road_height(u, v, lane)))
                return known[c, r]

            first = round(part * SECTION / CELL)
            for c in range(first, first + round(SECTION / CELL)):
                for r in range(round(2 * HIGHWAY_HALF / CELL)):
                    u, v = WEST + c * CELL, middle - HIGHWAY_HALF + r * CELL
                    heights = [road_height(u + a * CELL, v + b * CELL, lane) for a in (0, 1) for b in (0, 1)]
                    x, z = highway_place(u, v)
                    if max(heights) < -0.02 or range_depth(x, z) > 1.2:
                        continue
                    faces.append((corner(c, r), corner(c, r + 1), corner(c + 1, r + 1), corner(c + 1, r)))
            if faces:
                lay(f"road_{lane}_{part}", points, faces, "road", road_paint(lane))


def strip_faces(points, faces, line, wide, lane, lift, worn):
    line = [Vector(at) for at in line]
    before = None
    for k, at in enumerate(line):
        ahead = (line[min(k + 1, len(line) - 1)] - line[max(k - 1, 0)]).normalized()
        side = Vector((-ahead.y, ahead.x)) * (wide(k / (len(line) - 1)) if callable(wide) else wide) / 2
        height = road_height(at.x, at.y, lane)
        lost = height < 0.012 or worn > 0 and noise.noise(Vector((at.x * 2.1, at.y * 5, 41.0))) + 0.6 * noise.noise(Vector((at.x * 6, at.y * 9, 43.0))) > worn
        if lost:
            before = None
            continue
        now = len(points)
        for place in (at - side, at + side):
            points.append((place.x, -place.y, road_height(place.x, place.y, lane) + lift))
        if before is not None:
            faces.append((before, now, now + 1, before + 1))
        before = now


def lay_in_sections(name, points, faces, mat, paint):
    sections = {}
    for face in faces:
        corners = [Vector(points[corner]) for corner in face]
        if (corners[1] - corners[0]).cross(corners[2] - corners[0]).z < 0:
            face = face[::-1]
        sections.setdefault(int((corners[0].x - WEST) // SECTION), []).append(face)
    for part, own in sorted(sections.items()):
        kept = sorted({corner for face in own for corner in face})
        numbers = {corner: index for index, corner in enumerate(kept)}
        lay(f"{name}_{part}", [points[corner] for corner in kept], [[numbers[corner] for corner in face] for face in own], mat, paint)


def make_marks():
    for lane, middle in ((0, 0.0), (1, SECOND)):
        points, faces = [], []
        steps = round((EAST - WEST) / 0.2)
        for v in (middle - 4.0, middle + 4.0):
            strip_faces(points, faces, [(WEST + k * 0.2, v) for k in range(steps)], 0.17, lane, 0.011, 0.34)
        u = WEST + 1.0
        while u < EAST - 4:
            strip_faces(points, faces, [(u + k * 0.2, middle) for k in range(19)], 0.17, lane, 0.011, 0.36)
            u += 9.0
        lay_in_sections(f"marks_{lane}", points, faces, "bone", lambda co, normal: 1.02 + 0.22 * noise.noise(Vector((co.x * 1.1, co.y * 1.1, 45.0))))


def crack(start, way, length, wide):
    points, at, angle = [Vector(start)], Vector(start), way
    for _ in range(round(length / 0.16)):
        angle += random.gauss(0, 0.34)
        angle += (way - angle) * 0.25
        at = at + Vector((math.cos(angle), math.sin(angle))) * 0.16
        points.append(at)
    return points, lambda t: wide * (0.35 + 0.65 * math.sin(math.pi * min(t + 0.12, 1)))


def make_cracks():
    points, faces = [], []

    def add(start, way, length, wide):
        line, size = crack(start, way, length, wide)
        line = [at for at in line if abs(at.y) < HIGHWAY_HALF - 0.1]
        if len(line) > 3:
            strip_faces(points, faces, line, size, 0, 0.008, 0)
        return line

    u = WEST + 3
    while u < EAST - 5:
        side = random.choice((-1, 1))
        line = add((u, side * 4.8), -side * math.pi / 2 + random.gauss(0, 0.12), random.uniform(4.5, 9.6), random.uniform(0.09, 0.17))
        for at in random.sample(line, min(3, len(line))):
            add(at, random.choice((0, math.pi)) + random.gauss(0, 0.6), random.uniform(0.8, 3.4), random.uniform(0.05, 0.10))
        u += random.uniform(2.6, 5.2)
    for v in (-0.12, 0.1):
        u = WEST + random.uniform(0, 5)
        while u < EAST - 8:
            length = random.uniform(3, 9)
            add((u, v), random.gauss(0, 0.03), length, 0.08)
            u += length + random.uniform(1, 7)
    for spot in ((-14.0, 2.2), (-1.0, -1.4), (9.0, 2.0), (-24.0, 0.6)):
        for k in range(9):
            a = math.tau * k / 9 + random.gauss(0, 0.2)
            reach = random.uniform(0.2, 0.9)
            add((spot[0] + math.cos(a) * reach, spot[1] + math.sin(a) * reach), a + random.gauss(0, 1.0), random.uniform(0.6, 1.7), 0.075)
    lay_in_sections("cracks", points, faces, "tar", lambda co, normal: 1.0)


BEAM = ((0.0, -0.155), (0.055, -0.125), (0.055, -0.055), (0.0, -0.02), (0.0, 0.02), (0.055, 0.055), (0.055, 0.125), (0.0, 0.155))


def beam(places, side):
    sections = []
    for k, at in enumerate(places):
        ahead = (places[min(k + 1, len(places) - 1)] - places[max(k - 1, 0)]).normalized()
        out = Vector((ahead.y, -ahead.x, 0)).normalized() * side
        up = ahead.cross(out)
        up = up if up.z > 0 else -up
        front = [at + out * push + up * high for push, high in BEAM]
        back = [at + out * (push - 0.022) + up * high for push, high in reversed(BEAM)]
        sections.append(front + back)
    made = loft("beam", sections, "iron", random.uniform(0.9, 1.05))

    def rust(co, normal):
        amount = smooth_step(0.5 + 1.5 * noise.noise(Vector((co.x * 0.8, co.y * 2, co.z * 3 + 51))) + 0.7 * noise.noise(Vector((co.x * 3.1, co.y * 3, co.z * 7 + 53))))
        return list(Vector((1.0, 0.99, 0.95)).lerp(Vector((0.86, 0.56, 0.40)), amount * 0.85))

    return soften(pixel.paint(made, rust), 50)


def make_rail():
    pieces = ((-46.0, 7, 0), (-28.2, 6, 0), (-12.8, 5, 1), (1.8, 7, 0), (19.0, 3, 2))
    step = 2.4
    for index, (start, count, kind) in enumerate(pieces):
        parts = []
        long = count * step
        for side in (-1, 1):
            places = []
            for k in range(count * 6 + 1):
                x = k / 6 * step
                dip, push = 0.012 * math.sin(x * 1.3 + side), 0.02 * math.sin(x * 0.7)
                if kind == 1:
                    hit = math.exp(-((x - long * 0.55) / 1.7) ** 2)
                    push += 0.85 * hit * (1 if side < 0 else 0.75)
                    dip -= 0.20 * hit
                if kind == 2 and side > 0:
                    dip -= 0.52 * smooth_step((x - 2.4) / 4.4)
                if kind == 0 and k > count * 6 - 5 and side < 0:
                    dip -= 0.05 * (k - count * 6 + 5)
                places.append(Vector((x - long / 2, -(side * 0.17 + push), 0.68 + dip)))
            parts.append(beam(places, side))
        for k in range(count + 1):
            x = k * step
            hit = math.exp(-((x - long * 0.55) / 1.7) ** 2) if kind == 1 else 0
            lean = (-38 * hit + random.gauss(0, 2.5), random.gauss(0, 2.5), 0)
            at = (x - long / 2, -0.55 * hit, -0.1)
            post = [box("web", (0.03, 0.15, 0.95), "chain", (0, 0, 0))] + [box("flange", (0.10, 0.02, 0.95), "chain", (0, s * 0.08, 0)) for s in (-1, 1)]
            post.append(rivets("bolts", [(Vector((0, s * 0.225, 0.78)), (0, s, 0)) for s in (-1, 1)], 0.03, "chain"))
            made = pixel.join("post", post)
            made.location, made.rotation_euler = at, Euler([math.radians(a) for a in lean])
            parts.append(made)
        middle = start + long / 2
        put(f"rail_{index}", parts, (middle, MEDIAN))
        close_box(middle, MEDIAN + (0.3 if kind == 1 else 0), long, 0.5 if kind != 1 else 1.0, 0, 0.2, low=True)


def make_posts():
    index = 0
    u = WEST + 4.0
    while u < EAST - 6:
        for v in (-5.6, SECOND + 5.6):
            x, z = highway_place(u, v)
            if random.random() < 0.28 or range_depth(x, z) > -0.8:
                continue
            index += 1
            fallen = random.random() < 0.22
            outline = [(-0.09, -0.05), (0.09, -0.05), (0.06, 0.06), (-0.06, 0.06)]
            made = loft("post", [[(px * size, py * size, h) for px, py in outline] for h, size in ((-0.1, 1.05), (0.35, 1.02), (0.98, 0.95), (1.05, 0.72))], "bone")
            parts = [soften(pixel.paint(made, lambda co, normal: 1.0 + 0.2 * min(max(co.z, 0), 1)))]
            parts.append(loft("band", [[(px * 1.04, py * 1.10, h + (0.05 if px > 0 else 0)) for px, py in outline] for h in (0.70, 0.87)], "dark"))
            parts.append(box("eye", (0.07, 0.012, 0.11), "plate_red", (0, -0.058, 0.75)))
            put(f"post_{index}", parts, (u, v), 90 + random.gauss(0, 8), 0.06 if fallen else 0, (86, 0) if fallen else (random.gauss(0, 5), random.gauss(0, 5)))
            if not fallen:
                block_circle(x, z, 0.03, low=True)
        u += 6.5


def make_sign():
    wide, high, low = 4.3, 2.35, 1.75
    parts = []
    for side in (-1, 1):
        parts.append(tube("leg", [(side * 1.35, 0.10, -0.2), (side * 1.35, 0.10, low + high - 0.1)], 0.075, "chain", 8))
        parts.append(tube("stay", [(side * 1.35, 1.15, -0.1), (side * 1.35, 0.14, low + 1.1)], 0.045, "chain", 6))
        parts.append(box("foot", (0.55, 0.55, 0.16), "concrete_dark", (side * 1.35, 0.10, -0.05), (0, 0, side * 7), 0.03))
    for k in range(3):
        parts.append(box("rung", (wide - 0.3, 0.05, 0.07), "chain", (0, 0.03, low + 0.35 + k * 0.8)))
    columns, rows = 44, 26

    def bent(x, z):
        curl = max(x - 1.1, 0) ** 2 * 0.20 * smooth_step((z - low - 0.9) / 1.2)
        return -0.045 - curl + 0.012 * noise.noise(Vector((x * 1.2, z * 1.2, 61.0)))

    def sheet(name, x0, z0, x1, z1, mat, lift, paint, shape=None):
        points, faces, known = [], [], {}
        across, up = max(round((x1 - x0) / wide * columns), 1), max(round((z1 - z0) / high * rows), 1)

        def corner(c, r):
            if (c, r) not in known:
                x, z = x0 + (x1 - x0) * c / across, z0 + (z1 - z0) * r / up
                known[c, r] = len(points)
                points.append((x, bent(x, z) - lift, z))
            return known[c, r]

        for c in range(across):
            for r in range(up):
                x, z = x0 + (x1 - x0) * (c + 0.5) / across, z0 + (z1 - z0) * (r + 0.5) / up
                if (shape is None or shape(x, z)) and not torn(x, z):
                    faces.append((corner(c, r), corner(c + 1, r), corner(c + 1, r + 1), corner(c, r + 1)))
        return pixel.paint(finish(pixel.mesh(name, points, faces, mats[mat][0]), mat, False), paint)

    def torn(x, z):
        return any(math.hypot(x - px, z - pz) < size for px, pz, size in ((-1.0, 3.3, 0.055), (0.25, 2.4, 0.06), (0.75, 3.55, 0.05))) or x < -1.75 and z < low + 0.42 + 0.3 * noise.noise(Vector((x * 5, z * 5, 1)))

    def face(co, normal):
        rust = smooth_step(1.7 * noise.noise(Vector((co.x * 0.9, co.z * 0.55, 63.0))) + 0.8 * noise.noise(Vector((co.x * 3.5, co.z * 1.4, 65.0))) + 0.1 + 0.6 * smooth_step(1 - (co.z - low) / 0.5))
        return list(Vector((0.62, 0.98, 1.02)).lerp(Vector((0.95, 0.50, 0.34)), rust * 0.9))

    parts.append(sheet("board", -wide / 2, low, wide / 2, low + high, "car_paint", 0, face))
    back = sheet("back", -wide / 2, low, wide / 2, low + high, "iron", -0.02, lambda co, normal: 0.75)
    for polygon in back.data.polygons:
        polygon.flip()
    parts.append(back)

    def worn(x, z):
        return noise.noise(Vector((x * 3.2, z * 3.2, 67.0))) + 0.5 * noise.noise(Vector((x * 9, z * 9, 69.0))) < 0.26

    def arrow(x, z):
        x, z = x + 1.35, z - low
        shaft = abs(x) < 0.12 and 0.35 < z < 1.45
        head = 1.35 < z < 2.0 and abs(x) < (2.0 - z) * 0.62
        turn = abs(z - 0.95 - (x - 0.1) * 0.8) < 0.13 and 0.0 < x < 0.62
        return (shaft or head or turn) and worn(x, z)

    white = lambda co, normal: 1.05 + 0.2 * noise.noise(Vector((co.x * 2, co.z * 2, 71.0)))
    columns, rows = 130, 72
    parts.append(sheet("arrow", -2.1, low + 0.3, -0.6, low + 2.1, "bone", 0.008, white, arrow))
    border = lambda x, z: worn(x + 9, z) and min(wide / 2 - abs(x), z - low, low + high - z) > 0.05 and min(wide / 2 - abs(x), z - low, low + high - z) < 0.12
    parts.append(sheet("border", -wide / 2, low, wide / 2, low + high, "bone", 0.008, white, border))
    lines = ((1.62, 0.28, ((-0.35, 1.7),)), (1.05, 0.22, ((-0.35, 0.45), (0.62, 1.45))), (0.55, 0.22, ((-0.35, 0.95),)))

    def bars(x, z):
        z -= low
        for level, tall, spans in lines:
            for start, end in spans:
                part = (x - start) / 0.24
                if start < x < end and abs(z - level) < tall / 2 and part % 1 < 0.72:
                    return worn(x + 4, z) and noise.noise(Vector((x * 1.1, z, 73.0))) < 0.22 and (abs(z - level) > tall * 0.22 or part % 1 < 0.25 or int(part) % 3 == 0)
        return False

    parts.append(sheet("lines", -0.5, low + 0.3, 1.9, low + 2.0, "bone", 0.008, white, bars))
    at, turn = (0.4, MEDIAN + 1.0), -52
    put("sign", parts, at, turn, 0, (-7, 4))
    a = math.radians(turn)
    for side in (-1, 1):
        x, z = highway_place(at[0] + math.cos(a) * side * 1.35, at[1] - math.sin(a) * side * 1.35)
        block_circle(x, z, 0.12, low=True)


def grid_loft(sections, mat):
    count = len(sections[0])
    points = [tuple(p) for section in sections for p in section]
    faces = [tuple(reversed(range(count))), tuple(range(len(points) - count, len(points)))]
    for i in range(len(sections) - 1):
        for k in range(count):
            n = (k + 1) % count
            faces.append((i * count + k, i * count + n, (i + 1) * count + n, (i + 1) * count + k))
    made = pixel.mesh("hull", points, faces, mats[mat][0])
    bm = bmesh.new()
    bm.from_mesh(made.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(made.data)
    bm.free()
    return made


def between(x, table):
    for (x0, *a), (x1, *b) in zip(table, table[1:]):
        if x <= x1:
            t = min(max((x - x0) / (x1 - x0), 0), 1)
            return [p + (q - p) * t for p, q in zip(a, b)]
    return list(table[-1][1:])


BODY = ((-1.92, 0.34, 0.70, 0.74), (-1.90, 0.28, 0.87, 0.79), (-1.82, 0.25, 0.965, 0.825), (-1.58, 0.25, 1.06, 0.855), (-1.25, 0.25, 1.10, 0.865), (-0.8, 0.25, 1.095, 0.865), (0.5, 0.25, 1.06, 0.865),
        (0.95, 0.25, 1.03, 0.86), (1.4, 0.25, 0.975, 0.85), (1.72, 0.25, 0.925, 0.825), (1.85, 0.27, 0.875, 0.80), (1.905, 0.32, 0.78, 0.765), (1.92, 0.36, 0.66, 0.74))


def body_section(x):
    low, high, half = between(x, BODY)
    points = []
    crown = 0.035
    shape = [(0.0, low), (0.80, low), (0.93, low + 0.07), (0.985, low + 0.20), (1.0, 0.62), (0.995, high - 0.17), (0.975, high - 0.09), (0.93, high - 0.032), (0.86, high), (0.55, high + crown * 0.7), (0.0, high + crown)]
    for part, z in shape:
        points.append(Vector((x, part * half, z)))
    points += [Vector((p.x, -p.y, p.z)) for p in reversed(points[1:-1])]
    return points


CABIN = ((1.00, 1.00, -1.62, 0.825), (1.12, 0.86, -1.48, 0.80), (1.30, 0.66, -1.265, 0.755), (1.48, 0.465, -1.05, 0.705), (1.555, 0.375, -0.95, 0.675), (1.605, 0.28, -0.84, 0.63), (1.635, 0.14, -0.70, 0.54), (1.65, -0.08, -0.46, 0.36))


def cabin_slice(front, rear, half, z, inside=0.0):
    front, rear, half = front - inside, rear + inside, half - inside
    middle, long = (front + rear) / 2, (front - rear) / 2
    round_x, round_y = min(0.20, long * 0.6), min(0.17, half * 0.6)
    points = []
    for sx, sy, start in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
        for k in range(5):
            a = math.radians(start + 90 * k / 4)
            points.append(Vector((middle + sx * (long - round_x) + math.cos(a) * round_x, sy * (half - round_y) + math.sin(a) * round_y, z)))
    bow = 0.07 * max(1 - inside * 4, 0)
    return [Vector((p.x + (bow * (1 - (p.y / half) ** 2) if p.x > middle else 0), p.y, p.z)) for p in points]


def cut(made, tools, operation="DIFFERENCE"):
    for tool in tools:
        change = made.modifiers.new("cut", "BOOLEAN")
        change.operation, change.object, change.solver = operation, tool, "EXACT"
        change.material_mode = "TRANSFER"
        bpy.context.view_layer.objects.active = made
        bpy.ops.object.modifier_apply(modifier=change.name)
    for tool in tools:
        bpy.data.objects.remove(tool)
    return made


def prism(outline, axis, low, high):
    order = {"x": lambda a, b, c: (c, a, b), "y": lambda a, b, c: (a, c, b), "z": lambda a, b, c: (a, b, c)}[axis]
    return grid_loft([[Vector(order(a, b, c)) for a, b in outline] for c in (low, high)], "dark")


def rounded(outline, size, steps=3):
    result = []
    for k, at in enumerate(outline):
        before, at, after = Vector(outline[k - 1]), Vector(at), Vector(outline[(k + 1) % len(outline)])
        a, b = at + (before - at).normalized() * size, at + (after - at).normalized() * size
        for j in range(steps + 1):
            t = j / steps
            result.append(tuple(a * (1 - t) ** 2 + at * 2 * t * (1 - t) + b * t * t))
    return result


DOOR_GLASS = ((-0.33, 1.13), (-0.33, 1.52), (0.36, 1.52), (0.79, 1.13))
SIDE_GLASS = ((-1.27, 1.15), (-0.95, 1.50), (-0.45, 1.52), (-0.45, 1.13))
FRONT_GLASS = ((-0.66, 0.10), (0.66, 0.10), (0.575, 0.61), (-0.575, 0.61))
REAR_GLASS = ((-0.60, 0.20), (0.60, 0.20), (0.53, 0.70), (-0.53, 0.70))
FRONT_FOOT, FRONT_LEAN = Vector((1.00, 0, 1.00)), math.atan2(0.555, 0.625)
REAR_FOOT, REAR_LEAN = Vector((-1.62, 0, 1.00)), math.atan2(0.555, -0.67)


def slanted(outline, foot, lean, low, high):
    way = Vector((-math.cos(lean), 0, math.sin(lean)))
    out = Vector((math.sin(lean), 0, math.cos(lean)))
    if foot.x < 0:
        way, out = Vector((abs(math.cos(lean)), 0, math.sin(lean))), Vector((-math.sin(lean), 0, abs(math.cos(lean))))
    return [[foot + way * b + out * push + Vector((0, a, 0)) for a, b in outline] for push in (low, high)]


def seam(points, wide=0.022, deep=0.05):
    tools = []
    for a, b in zip(points, points[1:]):
        a, b = Vector(a), Vector(b)
        way = b - a
        tool = pixel.box("seam", (way.length + wide, wide, deep), mats["dark"][0], (a + b) / 2, base=False)
        tool.rotation_mode = "QUATERNION"
        tool.rotation_quaternion = way.to_track_quat("X", "Z")
        tools.append(tool)
    return tools


def side_seams():
    tools = []
    for side in (-1, 1):
        door = [(-0.40, 1.16), (-0.40, 0.42), (0.62, 0.42), (0.84, 0.62), (0.84, 1.10)]
        for (ax, az), (bx, bz) in zip(door, door[1:]):
            way = Vector((bx - ax, bz - az))
            wide = Vector((-way.y, way.x)).normalized() * 0.013
            outline = [(ax - wide.x, az - wide.y), (bx - wide.x, bz - wide.y), (bx + wide.x, bz + wide.y), (ax + wide.x, az + wide.y)]
            tools.append(prism(outline, "y", *sorted((side * 0.825, side * 1.0))))
        for x in (-1.60,):
            tools += [prism([(x + k * 0.075, 0.98), (x + k * 0.075 + 0.028, 0.98), (x + k * 0.075 + 0.028, 1.06), (x + k * 0.075, 1.06)], "y", *sorted((side * 0.80, side * 1.0))) for k in range(5)]
    return tools


def fine_mesh(made, size=0.105):
    bm = bmesh.new()
    bm.from_mesh(made.data)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    for _ in range(6):
        long = [edge for edge in bm.edges if edge.calc_length() > size and any(face.material_index == 0 for face in edge.link_faces)]
        if not long:
            break
        bmesh.ops.subdivide_edges(bm, edges=long, cuts=1)
        bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.to_mesh(made.data)
    bm.free()
    return made


def dents(made):
    hits = (((-1.7, 0.86, 0.75), 0.34, 0.09), ((0.3, -0.9, 0.7), 0.42, 0.055), ((1.3, 0.35, 1.0), 0.45, 0.05), ((1.9, -0.55, 0.62), 0.32, 0.10), ((0.35, 0.9, 0.66), 0.5, 0.035))
    for vertex in made.data.vertices:
        for at, reach, deep in hits:
            away = (vertex.co - Vector(at)).length / reach
            if away < 1:
                vertex.co += (Vector((0, 0, 0.7)) - vertex.co).normalized() * deep * (1 - away * away) ** 2
    return made


def car_paint(co, normal):
    broad = noise.noise(co * 1.25 + Vector((3, 71, 9)))
    fine = noise.noise(co * 4.2 + Vector((5, 13, 2)))
    small = noise.noise(co * 11 + Vector((1, 3, 27)))
    amount = 1.5 * broad + 1.0 * fine + 0.45 * small - 0.26
    amount += 1.35 * smooth_step(1 - (co.z - 0.24) / 0.36)
    for x, _ in WHEELS[::2]:
        amount += 0.95 * smooth_step(1 - abs(math.hypot(co.x - x, co.z - WHEEL) - 0.43) / 0.13) * (abs(co.y) > 0.6)
    if 0.94 < co.z < 1.18 and normal.z < 0.8:
        amount += 0.30
    if normal.z > 0.75:
        amount += 0.34 * smooth_step(0.5 + 2 * noise.noise(co * 2.1 + Vector((8, 8, 1))))
    rust = smooth_step(amount / 0.55)
    deep = smooth_step((amount - 0.55) / 0.9)
    fade = 1.03 + 0.10 * noise.noise(co * 0.9 + Vector((2, 4, 80))) + (0.07 if normal.z > 0.6 else 0)
    paint = Vector((fade * 1.02, fade, fade * 0.98))
    return list(paint.lerp(RUST * (0.95 + 0.4 * fine), rust).lerp(Vector((0.56, 0.27, 0.19)), deep * 0.8))


def car_hull():
    stations = sorted({x for x, *_ in BODY} | {-1.3, -0.5, 0.0, 1.2, 1.6})
    body = grid_loft([body_section(x) for x in stations], "car_paint")
    cabin = grid_loft([cabin_slice(front, rear, half, z) for z, front, rear, half in CABIN], "car_paint")
    cut(body, [cabin], "UNION")
    room = [cabin_slice(min(front, 0.86), rear, half, z, 0.055) for z, front, rear, half in ((0.42, 0.95, -1.30, 0.82), (1.00, 1.00, -1.50, 0.82), *CABIN[1:5], (1.60, 0.28, -0.84, 0.62))]
    tools = [grid_loft(room, "dark")]
    tools += [prism(rounded(outline, 0.07), "y", *sorted((side * 0.45, side * 1.1))) for side in (-1, 1) for outline in (DOOR_GLASS, SIDE_GLASS)]
    tools.append(grid_loft(slanted(rounded(FRONT_GLASS, 0.09), FRONT_FOOT, FRONT_LEAN, -0.22, 0.3), "dark"))
    tools.append(grid_loft(slanted(rounded(REAR_GLASS, 0.08), REAR_FOOT, REAR_LEAN, -0.16, 0.3), "dark"))
    for x, side in WHEELS:
        arch = pixel.cylinder("arch", 0.415, 0.42, mats["dark"][0], 24, None, (x, side * 0.72, WHEEL + 0.015), (90, 0, 0), base=False)
        tools.append(arch)
    tools += side_seams()
    lid = [(0.97, -0.60), (1.70, -0.60), (1.78, -0.52), (1.78, 0.52), (1.70, 0.60), (0.97, 0.60)]
    for a, b in zip(lid, lid[1:]):
        tools += seam([(*a, between(a[0], BODY)[1] + 0.02), (*b, between(b[0], BODY)[1] + 0.02)])
    for k in range(7):
        tools.append(pixel.box("louvre", (0.05, 0.11, 0.022), mats["dark"][0], (-1.90, -0.42 + 0.14 * k, 0.80), base=False))
        tools.append(pixel.box("louvre", (0.05, 0.11, 0.022), mats["dark"][0], (-1.90, -0.42 + 0.14 * k, 0.74), base=False))
    cut(body, tools)
    fine_mesh(body)
    dents(body)
    finish(body, "car_paint", False)
    pixel.paint(body, car_paint)
    layer = body.data.color_attributes["Paint"]
    for polygon in body.data.polygons:
        if body.material_slots[polygon.material_index].name == "dark":
            for loop in polygon.loop_indices:
                layer.data[loop].color = (1.25, 1.2, 1.15, 1)
    return soften(body, 32)


def pane(outline, place, holes=(), step=0.05):
    points, faces, known = [], [], {}
    xs, ys = [p[0] for p in outline], [p[1] for p in outline]

    def inside(x, y):
        hit = False
        for (ax, ay), (bx, by) in zip(outline, outline[1:] + outline[:1]):
            if (ay > y) != (by > y) and x < ax + (y - ay) / (by - ay) * (bx - ax):
                hit = not hit
        return hit

    def corner(c, r):
        if (c, r) not in known:
            known[c, r] = len(points)
            points.append(tuple(place(min(xs) - 0.03 + c * step, min(ys) - 0.03 + r * step)))
        return known[c, r]

    for c in range(int((max(xs) - min(xs)) / step) + 2):
        for r in range(int((max(ys) - min(ys)) / step) + 2):
            x, y = min(xs) - 0.03 + (c + 0.5) * step, min(ys) - 0.03 + (r + 0.5) * step
            gone = False
            for hx, hy, reach, spikes in holes:
                a = math.atan2(y - hy, x - hx)
                gone = gone or math.hypot(x - hx, y - hy) < reach * (1 + 0.38 * math.sin(a * spikes) + 0.22 * math.sin(a * (spikes + 4) + 1))
            if inside(x, y) and not gone:
                faces.append((corner(c, r), corner(c + 1, r), corner(c + 1, r + 1), corner(c, r + 1)))
    made = finish(pixel.mesh("pane", points, faces, mats["pane"][0]), "pane", False)

    def dusty(co, normal):
        dust = smooth_step(0.62 - (co.z - 1.1) / 0.5 + 0.9 * noise.noise(co * 3 + Vector((0, 0, 77))))
        return list(Vector((0.9, 0.95, 1.0)).lerp(Vector((1.9, 1.6, 1.45)), dust * 0.75))

    return pixel.paint(made, dusty)


def two_sided(made):
    other = pixel.place(made, "pane_back")
    other.data = made.data.copy()
    for polygon in other.data.polygons:
        polygon.flip()
    for vertex, source in zip(other.data.vertices, made.data.vertices):
        vertex.co = source.co - source.normal * 0.004
    return [made, other]


def car_glass():
    parts = []

    def slant(foot, lean, push):
        rows = slanted([(0, 0), (1, 0), (0, 1)], foot, lean, push, push)[0]
        return lambda a, b: rows[0] + (rows[1] - rows[0]) * a + (rows[2] - rows[0]) * b + Vector(((0.07 if foot.x > 0 else 0) * (1 - (a / 0.7) ** 2), 0, 0))

    parts.append(pane(FRONT_GLASS, slant(FRONT_FOOT, FRONT_LEAN, -0.03), ((-0.22, 0.36, 0.23, 7), (0.10, 0.44, 0.10, 5)), 0.02))
    parts.append(pane(REAR_GLASS, slant(REAR_FOOT, REAR_LEAN, -0.03)))
    side_place = lambda side: lambda x, z: Vector((x, side * (0.80 - (z - 1.12) * 0.262 - 0.03), z))
    parts.append(pane(list(DOOR_GLASS), side_place(1)))
    parts.append(pane(list(SIDE_GLASS), side_place(1)))
    parts.append(pane(list(SIDE_GLASS), side_place(-1), ((-0.85, 1.36, 0.12, 6),), 0.02))
    parts.append(pane([(-0.33, 1.13), (-0.33, 1.20), (0.10, 1.17), (0.40, 1.23), (0.79, 1.13)], side_place(-1)))
    made = []
    for one in parts:
        out = Vector((0, 0, 1.0))
        for polygon in one.data.polygons:
            if polygon.normal.dot(polygon.center - Vector((-0.3, 0, 1.2))) < 0:
                polygon.flip()
        one.data.update()
        made += two_sided(one)
    return made


def trim_line(points, radius=0.013, mat="rubber"):
    return tube("trim", points, radius, mat, 5)


def car_inside():
    parts = [box("floor", (2.1, 1.5, 0.03), "soot", (-0.3, 0, 0.44))]
    for side in (-1, 1):
        for part, size, at, tilt in (("seat", (0.52, 0.52, 0.17), (0.02, side * 0.36, 0.56), (0, -6, 0)), ("back", (0.15, 0.50, 0.66), (-0.25, side * 0.36, 0.66), (0, -14, 0))):
            parts.append(box(part, size, "suitcase_dark", at, tilt, 0.05, tone=1.15))
        parts.append(box("tear", (0.02, 0.16, 0.22), "cloth", (-0.21, side * 0.36 + 0.06, 0.98), (0, -14, 8)))
    parts.append(box("bench", (0.5, 1.25, 0.16), "suitcase_dark", (-0.95, 0, 0.62), (0, -5, 0), 0.05))
    parts.append(box("bench_back", (0.14, 1.25, 0.55), "suitcase_dark", (-1.12, 0, 0.68), (0, -22, 0), 0.05))
    parts.append(box("dash", (0.22, 1.40, 0.16), "dark", (0.76, 0, 0.90), (0, 12, 0), 0.03, tone=1.5))
    wheel = [Vector((math.sin(a) * 0.17, math.cos(a) * 0.17, 0)) for a in (math.tau * k / 18 for k in range(19))]
    turned = Euler((0, math.radians(-62), 0)).to_matrix()
    middle = Vector((0.50, 0.36, 1.02))
    parts.append(tube("wheel", [middle + turned @ p for p in wheel], 0.016, "rubber", 6))
    parts.append(tube("column", [middle, Vector((0.76, 0.36, 0.88))], 0.025, "rubber", 6))
    parts += [tube("spoke", [middle + turned @ Vector((0, s * 0.16, 0)), middle], 0.012, "chain", 4) for s in (-1, 1)]
    return parts


def car_wheel(x, side, flat, bare=False):
    out = side
    tyre = [(0.20, -0.075), (0.27, -0.092), (0.318, -0.080), (WHEEL, -0.052), (WHEEL, 0.052), (0.318, 0.080), (0.27, 0.092), (0.20, 0.075)]
    rim = [(0.215, -0.07), (0.215, 0.055), (0.200, 0.070), (0.185, 0.066), (0.165, 0.030), (0.120, 0.022), (0.105, 0.040), (0.070, 0.050), (0.0, 0.052)]
    parts = [] if bare else [lathe("tyre", tyre, "rubber", 30, tone=1.1)]
    parts.append(lathe("rim", rim, "chain", 24))
    parts.append(rivets("nuts", [(Vector((math.cos(a) * 0.078, math.sin(a) * 0.078, 0.048)), (0, 0, 1)) for a in (math.tau * k / 4 for k in range(4))], 0.017, "iron"))
    holes = [cylinder("hole", 0.017, 0.006, "dark", (math.cos(a) * 0.142, math.sin(a) * 0.142, 0.024), sides=8) for a in (math.tau * k / 8 for k in range(8))]
    made = pixel.join("wheel", parts + holes)
    turn = Euler((math.radians(-90 * out), 0, random.uniform(0, 3))).to_matrix()
    low = -0.13 if bare else flat
    for vertex in made.data.vertices:
        at = turn @ vertex.co
        if at.z < -WHEEL - low and not bare:
            sunk = -WHEEL - low - at.z
            at.z = -WHEEL - low
            at.y += math.copysign(sunk * 0.55, at.y)
        elif not bare and at.z < -0.2 and abs(at.y) > 0.05:
            at.y *= 1 + 0.35 * -low * 3 * smooth_step((-0.2 - at.z) / 0.12)
        vertex.co = at + Vector((x, side * 0.755, WHEEL + low))
    return made


def car_trim():
    parts = []
    for sign, mat in ((1, "rubber"), (-1, "rubber")):
        rows = []
        for y in (-0.86, -0.82, -0.72, -0.4, 0, 0.4, 0.72, 0.82, 0.86):
            x = 1.985 - 0.045 * (abs(y) / 0.72) ** 2 - (0.10 if abs(y) > 0.80 else 0) - (0.13 if abs(y) > 0.85 else 0)
            drop = -0.07 * smooth_step((y + 0.1) / 0.9) if sign > 0 else 0
            rows.append([(sign * (x + push), y, z + drop) for push, z in ((-0.07, 0.42), (0.0, 0.415), (0.022, 0.45), (0.022, 0.54), (0.0, 0.575), (-0.07, 0.57))])
        parts.append(loft("bumper", rows, mat, 1.25))
    for side in (-1, 1):
        y = side * 0.545
        frame = rounded([(y - 0.155, 0.605), (y + 0.155, 0.605), (y + 0.155, 0.845), (y - 0.155, 0.845)], 0.05)
        parts.append(loft("frame", [[(x, a * 1.0, b) for a, b in frame] for x in (1.80, 1.935)], "rubber", 1.2))
        if side > 0:
            parts.append(lathe("lamp", [(0.118, 0.0), (0.118, 0.012), (0.105, 0.030), (0.06, 0.046), (0.0, 0.050)], "jar", 20, (1.93, y, 0.725), (0, 90, 0), tone=1.7))
        else:
            parts.append(lathe("socket", [(0.112, 0.0), (0.112, 0.012), (0.092, 0.010), (0.05, -0.05), (0.0, -0.06)], "chain", 20, (1.94, y, 0.725), (0, 90, 0), tone=0.7))
        parts.append(ring_at("rim", 0.118, (1.937, y, 0.725)))
        parts.append(box("signal", (0.03, 0.17, 0.055), "plate_ochre", (1.90, side * 0.60, 0.60), (0, 0, -side * 6), 0.008))
        parts.append(box("tail", (0.045, 0.26, 0.15), "plate_red", (-1.905, side * 0.60, 0.68), (0, 0, -side * 5), 0.012, tone=0.95))
        parts.append(box("tail_part", (0.05, 0.08, 0.13), "plate_ochre", (-1.908, side * 0.69, 0.69), (0, 0, -side * 5), 0.01))
        gutter = [Vector((front - 0.02, side * (half + 0.008), z)) for z, front, rear, half in CABIN[1:5]] + [Vector((rear + 0.03, side * (half + 0.008), z)) for z, front, rear, half in reversed(CABIN[1:5])]
        parts.append(trim_line(gutter, 0.014, "chain"))
        parts.append(box("handle", (0.15, 0.03, 0.028), "iron_smooth", (-0.27, side * 0.868, 1.00), bevel=0.006))
        sill = [Vector((x, side * 0.874, 0.665)) for x in (-0.62, 0.0, 0.76)]
        parts.append(trim_line(sill, 0.012))
    parts.append(box("plate", (0.02, 0.44, 0.10), "bone", (2.004, -0.04, 0.455), (5, 0, 0), 0.004, tone=0.9))
    parts.append(box("plate_back", (0.02, 0.44, 0.10), "bone", (-1.925, 0, 0.60), (0, 0, 0), 0.004, tone=0.8))
    parts.append(box("badge", (0.018, 0.15, 0.05), "iron_smooth", (1.918, 0, 0.745), (0, 0, 0), 0.006))
    parts.append(tube("mirror_arm", [(0.74, 0.86, 1.10), (0.76, 0.94, 1.16)], 0.012, "chain", 5))
    parts.append(box("mirror", (0.035, 0.14, 0.10), "rubber", (0.76, 0.98, 1.15), (0, 0, 12), 0.012, tone=1.3))
    foot = lambda a, b: slanted([(a, b)], FRONT_FOOT, FRONT_LEAN, 0.035, 0.035)[0][0] + Vector((0.07 * (1 - (a / 0.7) ** 2), 0, 0))
    for start, end in (((0.06, 0.05), (0.48, 0.17)), ((-0.50, 0.05), (-0.36, 0.44))):
        parts.append(tube("wiper", [foot(*start), foot((start[0] + end[0]) / 2, (start[1] + end[1]) / 2) + Vector((0.02, 0, 0.01)), foot(*end)], 0.011, "rubber", 5))
    parts.append(tube("exhaust", [(-1.5, -0.35, 0.27), (-1.96, -0.36, 0.25)], 0.028, "chain", 7))
    return parts


def ring_at(name, radius, at):
    points = [Vector((at[0], at[1] + math.cos(a) * radius, at[2] + math.sin(a) * radius)) for a in (math.tau * k / 24 for k in range(25))]
    return tube(name, points, 0.012, "iron_smooth", 5)


RACK = 1.80


def roof_rack():
    parts = []
    front, rear, half = 0.28, -0.98, 0.62
    rail = rounded([(front, -half), (front, half), (rear, half), (rear, -half)], 0.12, 4)
    for z in (RACK, RACK + 0.13):
        parts.append(tube("rail", [Vector((x, y, z)) for x, y in [*rail, rail[0]]], 0.018, "chain", 7))
    for k in range(8):
        x = rear + 0.06 + (front - rear - 0.12) * k / 7
        parts.append(tube("bar", [(x, -half, RACK), (x, half, RACK)], 0.015, "chain", 6))
    for x in (front - 0.18, (front + rear) / 2, rear + 0.18):
        for side in (-1, 1):
            parts.append(tube("stay", [(x, side * half, RACK), (x, side * half, RACK + 0.13)], 0.013, "chain", 5))
            parts.append(tube("leg", [(x, side * half, RACK), (x, side * (half + 0.045), RACK - 0.11), (x, side * 0.700, 1.50)], 0.017, "chain", 6))
            parts.append(box("clamp", (0.09, 0.03, 0.08), "iron", (x, side * 0.706, 1.455), (side * 14, 0, 0), 0.006))
    return parts


def suitcase(long, deep, high, mat="suitcase", trim="suitcase_dark", straps=True, opened=0.0):
    parts = []
    base = high * (0.62 if opened else 0.60)

    def shell(low, top, name):
        outline = rounded([(-long / 2, -deep / 2), (long / 2, -deep / 2), (long / 2, deep / 2), (-long / 2, deep / 2)], 0.07, 4)
        inner = [(x * (1 - 0.035 / long), y * (1 - 0.035 / deep)) for x, y in outline]
        return [[(x, y, z) for x, y in shape] for z, shape in ((low, inner), (low + 0.018, outline), (top - 0.018, outline), (top, inner))]

    def scuffed(made):
        return pixel.paint(made, lambda co, normal: (0.96 + 0.34 * noise.noise(co * 3.1 + Vector((long * 9, 1, 2))) + 0.35 * smooth_step(4 * noise.noise(co * 8 + Vector((3, long * 5, 7))) - 1.1)) * (0.80 + 0.2 * smooth_step(co.z / high)))

    def corners(low, top):
        made = []
        for sx in (-1, 1):
            for sy in (-1, 1):
                made.append(box("corner", (0.13, 0.13, 0.055), trim, (sx * (long / 2 - 0.052), sy * (deep / 2 - 0.052), low), bevel=0.022, tone=1.1))
                made.append(rivets("studs", [(Vector((sx * (long / 2 + 0.014), sy * (deep / 2 - 0.07), low + 0.028)), (sx, 0, 0)), (Vector((sx * (long / 2 - 0.07), sy * (deep / 2 + 0.014), low + 0.028)), (0, sy, 0))], 0.012, "iron_smooth"))
        return made

    if opened:
        tray = scuffed(finish(fine_mesh(grid_loft(shell(0, base, "tray"), mat), 0.12), mat, False))
        cut(tray, [pixel.box("hollow", (long - 0.06, deep - 0.06, base), mats[mat][0], (0, 0, 0.03))])
        tray.data.materials.clear()
        tray.data.materials.append(mats[mat][0])
        for polygon in tray.data.polygons:
            polygon.material_index = 0
        parts += [soften(tray, 40), box("lining", (long - 0.07, deep - 0.07, 0.02), "cloth_ochre", (0, 0, 0.035))]
        lid = scuffed(finish(fine_mesh(grid_loft(shell(0, high - base, "lid"), mat), 0.12), mat, False))
        cut(lid, [pixel.box("hollow", (long - 0.06, deep - 0.06, high), mats[mat][0], (0, 0, -high + high - base - 0.03 - 0.0))])
        lid.data.materials.clear()
        lid.data.materials.append(mats[mat][0])
        for polygon in lid.data.polygons:
            polygon.material_index = 0
        inside = box("lining", (long - 0.08, deep - 0.08, 0.012), "cloth_ochre", (0, 0, high - base - 0.045))
        cover = pixel.join("lid", [soften(lid, 40), inside, *corners(high - base - 0.05, 0)])
        turn = Matrix.Translation((0, deep / 2, base)) @ Matrix.Rotation(math.radians(-opened), 4, "X") @ Matrix.Translation((0, -deep / 2, 0))
        for vertex in cover.data.vertices:
            vertex.co = turn @ vertex.co
        cover.data.update()
        parts.append(cover)
        parts += corners(-0.004, 0)
    else:
        for low, top in ((0, base - 0.006), (base + 0.006, high)):
            parts.append(soften(scuffed(finish(fine_mesh(grid_loft(shell(low, top, "half"), mat), 0.12), mat, False)), 40))
        parts.append(box("gap", (long - 0.03, deep - 0.03, 0.03), "dark", (0, 0, base - 0.015)))
        parts += corners(-0.004, 0) + corners(high - 0.051, 0)
    for side in (-1, 1):
        parts.append(box("latch", (0.09, 0.022, 0.085), "iron_smooth", (side * long * 0.27, -deep / 2 - 0.008, base - 0.055), bevel=0.006))
    grip = [Vector((x, -deep / 2 - out, base - 0.09)) for x, out in ((-0.12, 0.0), (-0.11, 0.05), (-0.06, 0.075), (0.06, 0.075), (0.11, 0.05), (0.12, 0.0))]
    parts.append(tube("grip", grip, 0.018, trim, 7))
    if straps and not opened:
        for x in (-long * 0.36, long * 0.36):
            loop = [(x, -deep / 2 - 0.012, -0.01), (x, -deep / 2 - 0.012, high + 0.012), (x, deep / 2 + 0.012, high + 0.012), (x, deep / 2 + 0.012, -0.01)]
            for (_, ay, az), (_, by, bz) in zip(loop, loop[1:]):
                size = (0.055, abs(by - ay) + 0.014, 0.012) if az == bz else (0.055, 0.012, abs(bz - az))
                parts.append(box("strap", size, trim, (x, (ay + by) / 2, min(az, bz)), tone=1.2))
            parts.append(box("buckle", (0.085, 0.022, 0.07), "iron_smooth", (x, -deep / 2 - 0.022, high * 0.62), bevel=0.005))
    return parts


def bedroll(long, radius):
    profile = [(0.0, 0.0), (radius * 0.35, 0.0), (radius * 0.35, 0.02), (radius * 0.6, 0.02), (radius * 0.62, 0.0), (radius * 0.94, 0.0), (radius, 0.03), (radius * 1.02, long * 0.2), (radius * 0.90, long * 0.24), (radius * 1.03, long * 0.30), (radius * 1.03, long * 0.70),
               (radius * 0.90, long * 0.76), (radius * 1.02, long * 0.8), (radius, long - 0.03), (radius * 0.94, long), (0.0, long)]
    shape = lambda p: Vector((p.x * (1 + 0.05 * noise.noise(p * 5)), p.y * (1 + 0.05 * noise.noise(p * 5 + Vector((4, 0, 0)))), p.z))
    parts = [lathe("roll", profile, "cloth_red", 20, shape=shape)]
    for part in (0.24, 0.76):
        parts.append(tube("tie", [(math.cos(a) * radius * 0.96, math.sin(a) * radius * 0.96, long * part) for a in (math.tau * k / 16 for k in range(17))], 0.017, "suitcase_dark", 5))
    return parts


def set_down(name, parts, at, rotate):
    made = pixel.join(name, parts)
    made.location, made.rotation_euler = at, Euler([math.radians(a) for a in rotate])
    return made


def luggage():
    floor = RACK + 0.018
    parts = [set_down("large", suitcase(1.12, 0.72, 0.36), (-0.36, -0.20, floor), (0, 0, 3))]
    parts.append(set_down("small", suitcase(0.74, 0.46, 0.25, "plate_teal", "suitcase_dark", False), (-0.42, -0.16, floor + 0.378), (0, 0, -11)))
    parts.append(set_down("roll", bedroll(1.10, 0.155), (0.20, 0.42, floor + 0.158), (0, -90, 2)))
    rope = [Vector(p) for p in ((-0.02, -0.63, floor), (-0.02, -0.58, floor + 0.36), (-0.06, -0.41, floor + 0.62), (-0.10, 0.06, floor + 0.645), (-0.10, 0.17, floor + 0.40), (-0.10, 0.40, floor + 0.335), (-0.09, 0.56, floor + 0.24), (-0.08, 0.63, floor))]
    parts.append(twisted("rope", spread(rope, 0.03), 0.015, sides=6, strands=2, twist=0.7))
    rope = [Vector(p) for p in ((-0.76, -0.63, floor), (-0.75, -0.585, floor + 0.36), (-0.72, -0.40, floor + 0.63), (-0.68, 0.10, floor + 0.645), (-0.66, 0.20, floor + 0.38), (-0.66, 0.40, floor + 0.335), (-0.67, 0.56, floor + 0.24), (-0.68, 0.63, floor))]
    parts.append(twisted("rope", spread(rope, 0.03), 0.015, sides=6, strands=2, twist=0.7))
    parts.append(twisted("end", spread([Vector(p) for p in ((-0.68, 0.63, floor), (-0.67, 0.70, floor - 0.16), (-0.70, 0.79, floor - 0.44), (-0.68, 0.84, floor - 0.72))], 0.03), 0.013, sides=6, strands=2, twist=0.7))
    return parts


def spread(points, step):
    result = [points[0]]
    for a, b in zip(points, points[1:]):
        count = max(round((b - a).length / step), 1)
        result += [a.lerp(b, k / count) for k in range(1, count + 1)]
    return result


def make_car():
    parts = [car_hull(), *car_glass(), *car_inside(), *car_trim(), *roof_rack(), *luggage()]
    for (x, side), flat in zip(WHEELS, (-0.05, -0.085, -0.06, -0.03)):
        parts.append(car_wheel(x, side, flat))
    put("car", parts, HIGHWAY_CAR, 180 + CAR_TURN, -0.02, (1.4, 0.8))
    close_box(*HIGHWAY_CAR, 3.9, 1.8, CAR_TURN, 0.2)
    sand = []
    for x, y, long, wide, high in ((-1.1, 0.95, 1.5, 0.55, 0.20), (1.25, 0.98, 1.1, 0.5, 0.15), (0.1, 0.98, 1.6, 0.42, 0.10), (-1.95, 0.2, 0.7, 1.2, 0.13), (1.2, -0.95, 1.0, 0.42, 0.10), (-1.1, -0.95, 1.1, 0.42, 0.12)):
        sand.append(drift(x, y, long, wide, high))
    put("drift", sand, HIGHWAY_CAR, 180 + CAR_TURN, SURFACE + 0.01)


def drift(x, y, long, wide, high):
    high *= 1.25
    points, faces, around, rings = [(0, 0, high)], [], 20, 6
    for r in range(1, rings + 1):
        for k in range(around):
            a, t = math.tau * k / around, r / rings
            reach = t * (1 + 0.22 * noise.noise(Vector((math.cos(a) * 1.3 + x, math.sin(a) * 1.3 + y, 81.0))))
            points.append((math.cos(a) * long / 2 * reach, math.sin(a) * wide / 2 * reach, high * (1 - t) ** 1.5 * (1 + 0.3 * noise.noise(Vector((a, t * 3, x)))) - 0.03 * t))
    faces += [(0, 1 + k, 1 + (k + 1) % around) for k in range(around)]
    for r in range(rings - 1):
        first = 1 + r * around
        faces += [(first + k, first + around + k, first + around + (k + 1) % around, first + (k + 1) % around) for k in range(around)]
    made = finish(pixel.mesh("drift", points, faces, mats["salt"][0], at=(x, y, 0)), "salt", False)
    made.data.shade_smooth()
    return pixel.paint(made, lambda co, normal: (0.98 + 0.10 * noise.noise(co * 4), 0.90 + 0.10 * noise.noise(co * 4), 0.82 + 0.10 * noise.noise(co * 4)))


def rag(wide, deep, mat, seed):
    columns, rows = 14, 10

    def place(u, v):
        x, y = (u - 0.5) * wide, (v - 0.5) * deep
        lift = 0.035 + 0.09 * max(noise.noise(Vector((x * 4 + seed, y * 4, 91.0))) + 0.15, 0)
        return Vector((x + 0.08 * noise.noise(Vector((x * 3, y * 3, seed))), y + 0.08 * noise.noise(Vector((x * 3, y * 3, seed + 5))), lift))

    points = [place(c / columns, r / rows) for r in range(rows + 1) for c in range(columns + 1)]
    faces = [(i, i + 1, i + columns + 2, i + columns + 1) for r in range(rows) for i in range(r * (columns + 1), r * (columns + 1) + columns)]
    made = finish(pixel.mesh("rag", [tuple(p) for p in points], faces, mats[mat][0]), mat, False)
    made.data.shade_smooth()
    return made


def make_spill():
    u, v = HIGHWAY_CAR[0] - 1.4, HIGHWAY_CAR[1] + 2.4
    parts = suitcase(0.92, 0.60, 0.28, "suitcase", "suitcase_dark", False, 118)
    shirt = rag(0.62, 0.42, "cloth_blue", 3)
    shirt.location = (-0.10, 0.02, 0.06)
    parts.append(shirt)
    put("case", parts, (u, v), 24, SURFACE, (0, 0))
    close_box(u, v, 0.9, 0.7, 24, 0.05, low=True)
    for index, (du, dv, mat, wide, deep, turn) in enumerate(((-0.95, 0.55, "cloth_red", 0.60, 0.34, 40), (0.75, 0.62, "cloth", 0.52, 0.40, -25), (-1.7, 0.1, "cloth_ochre", 0.38, 0.24, 80))):
        put(f"rag_{index}", [rag(wide, deep, mat, index * 7 + 1)], (u + du, v + dv), turn, SURFACE - 0.012)
    u, v = HIGHWAY_CAR[0] - 3.1, HIGHWAY_CAR[1] - 1.7
    tyre = lathe("tyre", [(0.20, 0.01), (0.27, 0.0), (0.318, 0.012), (WHEEL, 0.04), (WHEEL, 0.144), (0.318, 0.172), (0.27, 0.184), (0.20, 0.17), (0.215, 0.14), (0.215, 0.04), (0.20, 0.01)], "rubber", 30, tone=1.1)
    put("tyre", [tyre], (u, v), 0, SURFACE - 0.02, (3, -2))
    block_circle(*highway_place(u, v), 0.1, low=True)


def make_growth():
    grass = bpy.data.objects["grass_tuft"]
    rocks = [bpy.data.objects[f"rock_{k}"] for k in range(5)]
    for index in range(150):
        source, low, high = (grass, 0.30, 0.80) if index % 3 else (rocks[index // 3 % 5], 0.12, 0.50)
        for _ in range(60):
            u = random.uniform(WEST + 2, EAST - 3)
            v = random.choice((random.gauss(-5.2, 0.6), random.gauss(MEDIAN, 0.7), random.gauss(SECOND, 3.6), random.gauss(0, 0.25)))
            x, z = highway_place(u, v)
            near_car = math.hypot(u - HIGHWAY_CAR[0], v - HIGHWAY_CAR[1]) < 3
            if is_free(x, z, 0) and range_depth(x, z) < -0.6 and not near_car:
                break
        else:
            continue
        size = random.uniform(low, high)
        lane = 1 if v > MEDIAN else 0
        lift = max(road_height(u, v, lane), 0) if abs(v - lane * SECOND) < HIGHWAY_HALF else 0
        pixel.place(source, f"yonder_south_scrap_{index}", ground(x, z, lift + ((index % 12) * 0.0016 if source is grass else -0.05 * size)), (0, 0, random.uniform(0, 360)), size)


def on_road(u, v, room):
    return any(abs(v - middle) < HIGHWAY_HALF + room and road_height(u, v, lane) > -0.03 for lane, middle in ((0, 0.0), (1, SECOND)))


def settle():
    for made in sorted((one for one in bpy.data.objects if one.name.startswith(("prop_litter_", "yard_wild_"))), key=lambda one: one.name):
        x, z = made.location.x, -made.location.y
        if abs(highway_side(x, z)[1] - MEDIAN) > 13 or not on_road(*highway_side(x, z), 0.4):
            continue
        for _ in range(300):
            x, z = random.uniform(-26, 26), random.uniform(22, 46)
            if is_free(x, z, 0) and range_depth(x, z) < -0.6 and not on_road(*highway_side(x, z), 0.6):
                break
        made.location.x, made.location.y = x, -z


def make():
    for index, action in enumerate((make_road, make_marks, make_cracks, make_rail, make_posts, make_sign, make_car, make_spill, make_growth, settle)):
        random.seed(f"{action.__name__} {index}")
        action()
