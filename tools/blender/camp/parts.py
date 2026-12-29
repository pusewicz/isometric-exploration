import math
import random

import bmesh
from mathutils import Matrix, Vector, noise

import pixel

GRAINED = ("plank", "plank_dark", "plank_pale", "post")
PLANKS_PER_TILE = 8
SHARP_ANGLE = 38

mats = {}


def material(name, tone, layer=None, tile=4.0, **options):
    made = pixel.material(name, tone, layer=layer, **options)
    mats[name] = (made, tile)


def ground(x, z, height=0.0):
    return (x, -z, height)


def uv_layer(data):
    return data.uv_layers.get("UVMap") or data.uv_layers.new(name="UVMap")


def dirty(made, shade, reach):
    low = min((v.co.z for v in made.data.vertices), default=0)
    return pixel.paint(made, lambda co, n: shade * (0.72 + 0.28 * min((co.z - low) / reach, 1)))


def finish(made, name, dirt=True, tone=1.0):
    tile = mats[name][1]
    data = made.data
    layer = uv_layer(data)
    shift = (random.random(), random.random())
    size = made.scale
    for polygon in data.polygons:
        n = polygon.normal
        axis = max(range(3), key=lambda i: abs(n[i]))
        for loop in polygon.loop_indices:
            co = data.vertices[data.loops[loop].vertex_index].co
            p = (co.x * size.x, co.y * size.y, co.z * size.z)
            u, v = ((p[1], -p[2]), (p[0], -p[2]), (p[0], p[1]))[axis]
            layer.data[loop].uv = (u / tile + shift[0], v / tile + shift[1])
    shade = random.uniform(0.86, 1.08) * tone
    if dirt:
        return dirty(made, shade, 0.7)
    return pixel.paint(made, lambda co, n: shade)


def grain(made, name, tone=1.0):
    tile = mats[name][1]
    data = made.data
    layer = uv_layer(data)
    low = [min(v.co[axis] for v in data.vertices) for axis in range(3)]
    high = [max(v.co[axis] for v in data.vertices) for axis in range(3)]
    size = [high[axis] - low[axis] for axis in range(3)]
    long = max(range(3), key=lambda axis: size[axis])
    lane = (random.randrange(PLANKS_PER_TILE) + 0.5) / PLANKS_PER_TILE
    start = random.random()
    for polygon in data.polygons:
        axis = max(range(3), key=lambda i: abs(polygon.normal[i]))
        plane = [i for i in range(3) if i != axis]
        along = long if long in plane else plane[1]
        across = plane[0] if plane[1] == along else plane[1]
        middle = (low[across] + high[across]) / 2
        for loop in polygon.loop_indices:
            co = data.vertices[data.loops[loop].vertex_index].co
            layer.data[loop].uv = ((co[across] - middle) / tile + lane, co[along] / tile + start)
    return dirty(made, random.uniform(0.84, 1.10) * tone, 0.7)


def surface(made, name, tone=1.0):
    return grain(made, name, tone) if name in GRAINED else finish(made, name, tone=tone)


def round_uv(made, name, tone=1.0):
    tile = mats[name][1]
    data = made.data
    layer = uv_layer(data)
    shift = (random.random(), random.random())
    radius = max(math.hypot(v.co.x, v.co.y) for v in data.vertices)
    for polygon in data.polygons:
        flat = abs(polygon.normal.z) > 0.85
        middle = math.atan2(polygon.center.y, polygon.center.x)
        for loop in polygon.loop_indices:
            co = data.vertices[data.loops[loop].vertex_index].co
            if flat:
                uv = (co.x / tile, co.y / tile)
            else:
                a = math.atan2(co.y, co.x)
                a += math.tau * round((middle - a) / math.tau)
                uv = (a * radius / tile, -co.z / tile)
            layer.data[loop].uv = (uv[0] + shift[0], uv[1] + shift[1])
    return dirty(made, random.uniform(0.88, 1.08) * tone, 0.6)


def box(name, size, mat, at=(0, 0, 0), rotate=(0, 0, 0), bevel=0.0, base=True, tone=1.0):
    return surface(pixel.box(name, size, mats[mat][0], at, rotate, bevel, base=base), mat, tone)


def cylinder(name, radius, height, mat, at=(0, 0, 0), rotate=(0, 0, 0), sides=14, top=None, caps=True, base=True, tone=1.0):
    return round_uv(pixel.cylinder(name, radius, height, mats[mat][0], sides, top, at, rotate, caps, base), mat, tone)


def tube(name, points, radius, mat, sides=6):
    made = pixel.tube(name, points, radius, mats[mat][0], sides)
    tile = mats[mat][1]
    layer = uv_layer(made.data)
    lengths = [0.0]
    for a, b in zip(points, points[1:]):
        lengths.append(lengths[-1] + (Vector(b) - Vector(a)).length)
    size = radius if isinstance(radius, (int, float)) else max(radius)
    for polygon in made.data.polygons:
        for loop in polygon.loop_indices:
            index = made.data.loops[loop].vertex_index
            around = index % sides
            if around == 0 and any(made.data.loops[l].vertex_index % sides == sides - 1 for l in polygon.loop_indices) and len(polygon.vertices) == 4:
                around = sides
            layer.data[loop].uv = (around / sides * math.tau * size / tile, lengths[index // sides] / tile)
    shade = random.uniform(0.88, 1.08)
    return pixel.paint(made, lambda co, n: shade)


def twisted(name, points, radius, mat="rope", sides=8, strands=3, twist=0.9):
    made = tube(name, points, radius, mat, sides)
    for index, vertex in enumerate(made.data.vertices):
        ring, side = divmod(index, sides)
        middle = Vector(points[ring])
        vertex.co = middle + (vertex.co - middle) * (1 + 0.24 * math.cos(strands * (math.tau * side / sides) - twist * ring))
    return made


def even(points, step):
    points = [Vector(p) for p in points]
    result, left = [points[0]], step
    for a, b in zip(points, points[1:]):
        length = (b - a).length
        along = left
        while along < length:
            result.append(a.lerp(b, along / length))
            along += step
        left = along - length
    return result + [points[-1]]


def group(name, parts, at=(0, 0), turn=0.0, height=0.0, tilt=(0, 0)):
    made = pixel.join(name, parts)
    made.location = ground(*at, height)
    made.rotation_euler = (math.radians(tilt[0]), math.radians(tilt[1]), math.radians(turn))
    return made


def soften(made, angle=SHARP_ANGLE):
    made.data.shade_smooth()
    made.data.set_sharp_from_angle(angle=math.radians(angle))
    return made


def lathe(name, profile, mat, sides=24, at=(0, 0, 0), rotate=(0, 0, 0), shape=None, angles=None, tones=None, tone=1.0, sharp=SHARP_ANGLE):
    angles = angles or [math.tau * k / sides for k in range(sides)]
    sides = len(angles)
    tile = mats[mat][1]
    repeats = max(1, round(math.tau * max(r for r, _ in profile) / tile))
    points, rings = [], []
    for radius, height in profile:
        rings.append([len(points) + k for k in range(sides)] if radius > 0 else [len(points)] * sides)
        points += [Vector((math.cos(a) * radius, math.sin(a) * radius, height)) for a in angles] if radius > 0 else [Vector((0, 0, height))]
    faces, uvs, shades = [], [], []
    length = 0.0
    shift = (random.random(), random.random())
    for i in range(len(profile) - 1):
        (r0, h0), (r1, h1) = profile[i], profile[i + 1]
        step = math.hypot(r1 - r0, h1 - h0)
        flat = abs(r1 - r0) > 2 * abs(h1 - h0)
        for k in range(sides):
            n = (k + 1) % sides
            around = (angles[k] / math.tau, angles[n] / math.tau + (n == 0))
            corners = [(rings[i][k], around[0], length), (rings[i][n], around[1], length), (rings[i + 1][n], around[1], length + step), (rings[i + 1][k], around[0], length + step)]
            kept = [corner for j, corner in enumerate(corners) if corner[0] != corners[j - 1][0]]
            faces.append([corner[0] for corner in kept])
            if flat:
                uvs.append([(points[c[0]].x / tile + shift[0], points[c[0]].y / tile + shift[1]) for c in kept])
            else:
                uvs.append([(c[1] * repeats + shift[0], shift[1] - c[2] / tile) for c in kept])
            shades.append(tones(k, i) if tones else 1.0)
        length += step
    if shape:
        points = [Vector(shape(p)) for p in points]
    made = pixel.mesh(name, points, faces, mats[mat][0], uvs, at, rotate)
    soften(made, sharp)
    low = min(p.z for p in points)
    shade = random.uniform(0.90, 1.06) * tone
    layer = made.data.color_attributes.new("Paint", "FLOAT_COLOR", "CORNER")
    for polygon in made.data.polygons:
        for loop in polygon.loop_indices:
            co = made.data.vertices[made.data.loops[loop].vertex_index].co
            value = shade * shades[polygon.index] * (0.72 + 0.28 * min((co.z - low) / 0.6, 1))
            layer.data[loop].color = (value, value, value, 1)
    return made


def ring(name, radius, height, mat, wide=0.06, thick=0.03, sides=24, tone=1.0, top=None):
    top = radius if top is None else top
    edge = wide * 0.22
    profile = [(radius - thick, height), (radius, height), (radius + thick, height + edge), (top + thick, height + wide - edge), (top, height + wide), (top - thick, height + wide)]
    return lathe(name, profile, mat, sides, tone=tone, sharp=60)


def outward(made):
    bm = bmesh.new()
    bm.from_mesh(made.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(made.data)
    bm.free()
    return made


def loft(name, sections, mat, tone=1.0, smooth=False):
    count = len(sections[0])
    points = [tuple(p) for section in sections for p in section]
    faces = [tuple(reversed(range(count))), tuple(range(len(points) - count, len(points)))]
    for i in range(len(sections) - 1):
        for k in range(count):
            n = (k + 1) % count
            faces.append((i * count + k, i * count + n, (i + 1) * count + n, (i + 1) * count + k))
    made = outward(pixel.mesh(name, points, faces, mats[mat][0]))
    if smooth:
        soften(made)
    return surface(made, mat, tone)


def rivets(name, spots, size, mat="iron", sides=6, tone=1.0):
    points, faces = [], []
    for at, out in spots:
        at, out = Vector(at), Vector(out).normalized()
        across = out.orthogonal().normalized()
        up = out.cross(across)
        start = len(points)
        for radius, height in ((1.0, -0.1), (0.62, 0.62)):
            points += [tuple(at + (across * math.cos(math.tau * k / sides) + up * math.sin(math.tau * k / sides)) * size * radius + out * size * height) for k in range(sides)]
        faces.append(tuple(range(start + sides, start + 2 * sides)))
        faces += [(start + k, start + (k + 1) % sides, start + sides + (k + 1) % sides, start + sides + k) for k in range(sides)]
    return finish(pixel.mesh(name, points, faces, mats[mat][0]), mat, False, tone)


def circle(radius, height, count, start=0.0):
    spots = []
    for k in range(count):
        a = start + math.tau * k / count
        out = Vector((math.cos(a), math.sin(a), 0))
        spots.append((out * radius + Vector((0, 0, height)), out))
    return spots


def lashing(at, radius, turns=4, thick=0.022, rotate=None):
    points = []
    for k in range(turns * 10 + 1):
        a = math.tau * k / 10
        points.append(Vector((math.cos(a) * radius, math.sin(a) * radius, (k / 10 - turns / 2) * thick * 1.7)))
    if rotate:
        turned = Matrix.Rotation(math.radians(rotate[1]), 3, rotate[0])
        points = [turned @ p for p in points]
    return tube("lashing", [p + Vector(at) for p in points], thick, "rope", 5)


def dented(depth, scale=3.0, seed=None):
    offset = Vector((random.uniform(0, 90), random.uniform(0, 90), 0)) if seed is None else Vector((seed * 7.3, seed * 3.1, 0))

    def shape(p):
        flat = math.hypot(p.x, p.y)
        if flat < 1e-6:
            return p
        push = max(noise.noise(p * scale + offset) - 0.05, 0) * depth
        return Vector((p.x * (1 - push / flat), p.y * (1 - push / flat), p.z))

    return shape


def cover(name, rows, columns, place, mat, tone=1.0, thick=0.0):
    points = [Vector(place(c / columns, r / rows)) for r in range(rows + 1) for c in range(columns + 1)]
    faces = []
    for r in range(rows):
        for c in range(columns):
            i = r * (columns + 1) + c
            faces.append((i, i + columns + 1, i + columns + 2, i + 1))
    if thick:
        total = len(points)
        faces += [tuple(total + index for index in reversed(face)) for face in faces]
        points += [p - Vector((0, 0, thick)) for p in points]
    made = pixel.mesh(name, [tuple(p) for p in points], faces, mats[mat][0])
    return finish(made, mat, False, tone)


def crate(size, x=0.0, y=0.0, z=0.0, turn=0.0, mat="plank"):
    trim = "plank_pale" if mat != "plank_pale" else "plank"
    parts = [box("body", (size * 0.92, size * 0.92, size * 0.94), "plank_dark", (0, 0, size * 0.02), tone=0.55)]
    count = max(round(size / 0.19), 3)
    wide = size * 0.96 / count
    missing = (random.randrange(4), random.randrange(count))
    nails = []
    for side in range(4):
        a = math.tau * side / 4
        out, along = Vector((math.sin(a), -math.cos(a), 0)), Vector((math.cos(a), math.sin(a), 0))
        for k in range(count):
            if (side, k) == missing:
                continue
            offset = (k - (count - 1) / 2) * wide
            high = size * random.uniform(0.95, 0.985)
            at = along * offset + out * size * random.uniform(0.468, 0.476) + Vector((0, 0, size * random.uniform(0.004, 0.016)))
            parts.append(box("board", (wide * 0.92, 0.03, high), mat, at, (0, random.uniform(-0.7, 0.7), math.degrees(a)), tone=random.uniform(0.85, 1.05)))
        for level in (0.02, 0.86):
            at = out * (size * 0.5 + 0.004) + Vector((0, 0, size * level))
            parts.append(box("rail", (size * 1.05, 0.045, size * 0.125), trim, at, (0, random.uniform(-0.6, 0.6), math.degrees(a))))
            for k in range(count):
                offset = (k - (count - 1) / 2) * wide
                nails.append((along * offset + out * (size * 0.5 + 0.028) + Vector((0, 0, size * (level + 0.06))), out))
        if side in (0, 3):
            slope = math.degrees(math.atan2(size * 0.66, size * 0.90))
            brace = box("brace", (size * 1.08, 0.036, size * 0.11), trim, out * size * 0.499 + Vector((0, 0, size * 0.5)), (0, -slope, math.degrees(a)), base=False)
            parts.append(brace)
    for k in range(count):
        offset = (k - (count - 1) / 2) * wide
        parts.append(box("lid", (wide * 0.93, size * random.uniform(0.99, 1.03), 0.035), mat, (offset, 0, size * random.uniform(0.965, 0.975)), (0, 0, random.uniform(-0.8, 0.8)), tone=random.uniform(0.9, 1.1)))
        for end in (-1, 1):
            nails.append((Vector((offset, end * size * 0.40, size + 0.035)), (0, 0, 1)))
    for end in (-1, 1):
        parts.append(box("batten", (size * 1.0, size * 0.12, 0.035), trim, (0, end * size * 0.40, size + random.uniform(-0.002, 0.002))))
    parts.append(rivets("nails", nails, 0.016, tone=0.6))
    if size > 0.75:
        for end in (-1, 1):
            loop = [(end * (size * 0.5 + 0.03 + 0.07 * math.sin(math.pi * k / 8)), (k / 8 - 0.5) * size * 0.42, size * (0.66 - 0.12 * math.sin(math.pi * k / 8))) for k in range(9)]
            parts.append(twisted("handle", loop, 0.022, sides=6, strands=2))
    made = pixel.join("crate", parts)
    made.location = (x, y, z)
    made.rotation_euler = (0, 0, math.radians(turn))
    return made


def barrel(mat="plank", x=0.0, y=0.0, z=0.0, size=1.0, lid=None):
    staves = 15
    angles, tones = [], []
    for k in range(staves):
        angles += [math.tau * (k + part) / staves for part in (0.0, 0.10, 0.5, 0.90)]
        tones.append(random.uniform(0.80, 1.12))

    def shape(p):
        a = math.atan2(p.y, p.x) % math.tau
        part = (a / math.tau * staves + 1e-4) % 1
        narrow = 0.955 if part < 0.05 else 1.0
        return Vector((p.x * narrow, p.y * narrow, p.z))

    def bulge(t):
        return size * (0.335 + 0.085 * math.sin(math.pi * t) ** 0.8)

    profile = [(bulge(k / 10), size * k / 10) for k in range(11)] + [(bulge(1) - 0.035, size), (bulge(1) - 0.035, size * 0.90)]
    parts = [lathe("staves", profile, mat, angles=angles, tones=lambda k, i: tones[k // 4], shape=shape)]
    if lid:
        parts.append(cylinder("lid", bulge(1) - 0.03, 0.02, lid, (0, 0, size * 0.91), sides=18))
    else:
        for k in range(5):
            offset = (k - 2) * size * 0.125
            reach = math.sqrt(max((size * 0.315) ** 2 - (abs(offset) + size * 0.03) ** 2, 0.001))
            parts.append(box("head", (size * 0.118, reach * 2, 0.03), mat, (offset, 0, size * random.uniform(0.905, 0.915)), tone=random.uniform(0.8, 1.05)))
    spots = []
    for low, high in ((0.05, 0.11), (0.27, 0.33), (0.66, 0.72), (0.89, 0.95)):
        parts.append(ring("hoop", bulge(low) + 0.004, size * low, "iron", size * (high - low), 0.016, 24, top=bulge(high) + 0.004))
        a = random.uniform(0, math.tau)
        out = Vector((math.cos(a), math.sin(a), 0))
        spots.append((out * (bulge((low + high) / 2) + 0.02) + Vector((0, 0, size * (low + high) / 2)), out))
    parts.append(rivets("rivets", spots, 0.022))
    made = pixel.join("barrel", parts)
    made.location = (x, y, z)
    return made


def drum(mat, x=0.0, y=0.0, z=0.0, lying=False, turn=0.0):
    profile = [(0.0, 0.03), (0.375, 0.03), (0.385, 0.0), (0.42, 0.0), (0.42, 0.045), (0.398, 0.06), (0.398, 0.14), (0.40, 0.24), (0.40, 0.34), (0.428, 0.37), (0.428, 0.40), (0.40, 0.43),
               (0.40, 0.52), (0.40, 0.62), (0.40, 0.71), (0.428, 0.74), (0.428, 0.77), (0.40, 0.80), (0.40, 0.90), (0.40, 1.0), (0.398, 1.08), (0.42, 1.10), (0.42, 1.145), (0.385, 1.15), (0.378, 1.105), (0.0, 1.105)]
    dark = {5, 8, 11, 14, 17, 20, 23}
    parts = [lathe("drum", profile, mat, 28, shape=dented(0.11, 2.6), tones=lambda k, i: 0.72 if i in dark else 1.0)]
    for spot, size in (((0.22, 0.10), 0.06), ((-0.24, -0.06), 0.035)):
        parts.append(lathe("bung", [(size, 0), (size, 0.02), (size * 0.6, 0.028), (size * 0.5, 0.015), (0, 0.015)], "iron", 8, (*spot, 1.105)))
    made = pixel.join("drum", parts)
    made.location = (x, y, z + (0.42 if lying else 0))
    made.rotation_euler = (math.radians(90 if lying else 0), 0, math.radians(turn))
    return made


def sack(x, y, z=0.0, turn=0.0, mat="cloth"):
    made = pixel.ball("sack", 1.0, mats[mat][0], 4)
    offset = Vector((random.uniform(0, 50), random.uniform(0, 50), 0))
    for vertex in made.data.vertices:
        co = vertex.co.copy()
        neck = max(co.x, 0) ** 4
        crease = math.sin(math.atan2(co.y, co.z) * 9 + noise.noise(co * 2 + offset) * 3) * 0.10 * max(co.x + 0.1, 0) ** 1.5
        lump = noise.noise(co * 1.7 + offset) * 0.14 + noise.noise(co * 5 + offset) * 0.03
        wide = (1 - 0.62 * neck) * (1 + crease + lump)
        vertex.co = Vector((co.x * 0.43 * (1 + lump * 0.4) + 0.05 * neck, co.y * 0.30 * wide, max(co.z * 0.215 * wide, -0.155 + 0.02 * co.z)))
    parts = [finish(made, mat)]
    tuft = [[Vector((0.43 + along, math.cos(math.tau * k / 9) * r * (1 + 0.25 * (k % 2)), 0.02 + math.sin(math.tau * k / 9) * r * (1 + 0.25 * (k % 2)))) for k in range(9)] for along, r in ((0.0, 0.05), (0.05, 0.055), (0.12, 0.10))]
    parts.append(loft("tuft", tuft, mat, 0.9))
    parts.append(lashing((0.47, 0, 0.02), 0.062, 3, 0.012, ("Y", 90)))
    made = pixel.join("sack", parts)
    made.location = (x, y, z + 0.155)
    made.rotation_euler = (0, 0, math.radians(turn))
    return made


def coil(radius=0.34, turns=4):
    points = []
    steps = 26
    for k in range(turns * steps + 1):
        a = math.tau * k / steps
        level = k / steps
        wide = radius - 0.018 * (int(level) % 2) + 0.012 * math.sin(a * 2.3 + 1)
        points.append((math.cos(a) * wide, math.sin(a) * wide, 0.05 + 0.078 * level))
    last = Vector(points[-1])
    for k in range(1, 12):
        t = k / 11
        points.append((last.x + 0.05 * math.sin(t * 5) + 0.16 * t, last.y + 0.42 * t, last.z * (1 - t) ** 2 + 0.04))
    parts = [twisted("coil", points, 0.046)]
    for angle in (40, 165, 285):
        a = math.radians(angle)
        tall = 0.078 * turns
        loop = []
        for k in range(13):
            b = math.tau * k / 12
            r = radius - 0.008 + math.cos(b) * 0.075
            loop.append((math.cos(a) * r, math.sin(a) * r, 0.05 + tall / 2 + math.sin(b) * (tall / 2 + 0.05)))
        parts.append(tube("tie", loop, 0.016, "rope", 5))
    return pixel.join("coil", parts)


def jar(name, radius, height, at, mat="jar", cork=True):
    profile = [(0, 0), (radius * 0.9, 0), (radius, height * 0.08), (radius, height * 0.62), (radius * 0.62, height * 0.80), (radius * 0.62, height * 0.94), (radius * 0.72, height * 0.96), (radius * 0.72, height), (0, height)]
    parts = [lathe(name, profile, mat, 10, at)]
    if cork:
        parts.append(cylinder("cork", radius * 0.5, height * 0.10, "plank_pale", (at[0], at[1], at[2] + height), sides=7))
    return parts


def bucket(name, x, z, mat="zinc"):
    profile = [(0, 0.02), (0.135, 0.02), (0.142, 0.0), (0.15, 0.02), (0.163, 0.13), (0.172, 0.14), (0.172, 0.155), (0.166, 0.165), (0.188, 0.30), (0.202, 0.305), (0.202, 0.325), (0.186, 0.33), (0.168, 0.22), (0, 0.22)]
    parts = [lathe("side", profile, mat, 18, shape=dented(0.03, 5)), cylinder("inside", 0.165, 0.02, "water", (0, 0, 0.215), sides=16)]
    bail = [(math.cos(a) * 0.2, 0.05 * math.sin(a), 0.30 + math.sin(a) * 0.17) for a in (math.pi * k / 12 for k in range(13))]
    parts.append(tube("bail", bail, 0.011, "chain", 5))
    parts.append(tube("grip", [(-0.05, 0.05, 0.468), (0.05, 0.05, 0.468)], 0.02, "post", 6))
    parts.append(rivets("ears", [((side * 0.19, 0, 0.29), (side, 0, 0)) for side in (-1, 1)], 0.026))
    group(name, parts, (x, z), random.uniform(0, 180))


def gear(name, radius, thick, teeth, mat, at, rotate=(0, 0, 0)):
    outline = []
    for k in range(teeth):
        for part, reach in ((0.0, 0.82), (0.18, 1.0), (0.48, 1.0), (0.66, 0.82)):
            a = math.tau * (k + part) / teeth
            outline.append((math.cos(a) * radius * reach, math.sin(a) * radius * reach))
    made = loft(name, [[(x, y, h) for x, y in outline] for h in (0, thick)], mat)
    hub = lathe("hub", [(radius * 0.34, 0), (radius * 0.34, thick * 1.5), (radius * 0.16, thick * 1.5), (radius * 0.16, thick * 1.1), (0, thick * 1.1)], "iron", 12)
    rim = lathe("rim", [(radius * 0.72, thick), (radius * 0.70, thick * 1.18), (radius * 0.60, thick * 1.18), (radius * 0.58, thick)], mat, 20, tone=0.85)
    joined = pixel.join(name, [made, hub, rim])
    joined.location = at
    joined.rotation_euler = [math.radians(a) for a in rotate]
    return joined


def crust(name, spots, low=0.03, high=0.09, mat="salt"):
    points, faces = [], []
    for at, out in spots:
        at, out = Vector(at), Vector(out).normalized()
        size = random.uniform(low, high)
        across = out.orthogonal().normalized()
        up = out.cross(across)
        start = len(points)
        turn = random.uniform(0, math.tau)
        for radius, height in ((1.0, -0.2), (0.78, 0.26), (0.34, 0.50)):
            for k in range(6):
                a = turn + math.tau * k / 6
                points.append(tuple(at + (across * math.cos(a) + up * math.sin(a)) * size * radius * random.uniform(0.8, 1.2) + out * size * height))
        faces.append(tuple(range(start + 12, start + 18)))
        for level in (0, 6):
            faces += [(start + level + k, start + level + (k + 1) % 6, start + level + 6 + (k + 1) % 6, start + level + 6 + k) for k in range(6)]
    return finish(pixel.mesh(name, points, faces, mats[mat][0]), mat, False)


def corrugated(name, wide, deep, mat, at, rotate, phase=0.0, height=0.026, tone=1.0):
    tile = mats[mat][1]
    wave = 0.2
    columns, rows = max(round(wide / wave * 4), 4), 4
    start = random.random()
    points, uvs, faces = [], [], []
    bent = random.uniform(-0.05, 0.05)
    for level in (0.0, 0.016):
        for r in range(rows + 1):
            for c in range(columns + 1):
                x, y = (c / columns - 0.5) * wide, (0.5 - r / rows) * deep
                lift = bent * (2 * abs(c / columns - 0.5)) ** 6 * (2 * abs(r / rows - 0.5)) ** 4
                points.append((x, y, math.cos((x + phase) / wave * math.tau) * height + lift - level))
    total = (rows + 1) * (columns + 1)
    for r in range(rows):
        for c in range(columns):
            i = r * (columns + 1) + c
            face = (i, i + columns + 1, i + columns + 2, i + 1)
            faces += [face, tuple(total + index for index in reversed(face))]
    for c in range(columns):
        front = rows * (columns + 1) + c
        faces += [(front, total + front, total + front + 1, front + 1), (c + 1, total + c + 1, total + c, c)]
    for r in range(rows):
        left, right = r * (columns + 1), r * (columns + 1) + columns
        faces += [(left, total + left, total + left + columns + 1, left + columns + 1), (right + columns + 1, total + right + columns + 1, total + right, right)]
    for face in faces:
        uvs.append([((points[i][0] + phase) / tile, start - points[i][1] / tile) for i in face])
    made = pixel.mesh(name, points, faces, mats[mat][0], uvs, at, rotate)
    soften(made, 60)
    shade = random.uniform(0.86, 1.06) * tone
    return pixel.paint(made, lambda co, n: shade * (0.90 + 0.10 * co.z / height))


def cloth_edge(name, points, radius=0.014, mat="rope"):
    return tube(name, even(points, 0.12), radius, mat, 5)
