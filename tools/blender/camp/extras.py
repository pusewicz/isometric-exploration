import math
import random

import bpy
import numpy as np
from mathutils import Vector, noise

import pixel
from parts import material, mats
from people import bend_joint, smooth, turn, unit, vec
from tiles import LAYER
from world import LAMP_KIND, PAINT_KIND

SEED = 41
X, Y, Z = vec(1, 0, 0), vec(0, 1, 0), vec(0, 0, 1)

INK = "#14141d"
CORAL, CORAL_DARK = "#c4603f", "#7d3427"
OCHRE, OCHRE_DARK, OCHRE_PALE = "#cf9a45", "#805a2b", "#ecca86"
SALT, SALT_PALE = "#d6cab4", "#f4ecdc"


def tint(value):
    return np.array(pixel.color(value)) if isinstance(value, str) else np.asarray(value, float)


def mix(a, b, part):
    part = min(max(part, 0.0), 1.0)
    return tint(a) * (1 - part) + tint(b) * part


def step(low, high, value):
    return smooth((value - low) / (high - low))


def rough(point, scale=1.0, seed=0.0):
    return noise.noise(Vector((point[0] * scale + seed * 7.3, point[1] * scale + seed * 3.1, point[2] * scale + seed)))


def spline(keys, at):
    last = len(keys) - 1
    for index in range(last):
        if at <= keys[index + 1][0] or index == last - 1:
            break
    places = [keys[k][0] for k in range(last + 1)]
    values = [np.asarray(keys[k][1:], float) for k in range(last + 1)]

    def slope(k):
        low, high = max(k - 1, 0), min(k + 1, last)
        return (values[high] - values[low]) / (places[high] - places[low])

    wide = places[index + 1] - places[index]
    t = min(max((at - places[index]) / wide, 0.0), 1.0)
    return ((2 * t ** 3 - 3 * t * t + 1) * values[index] + (t ** 3 - 2 * t * t + t) * wide * slope(index)
            + (3 * t * t - 2 * t ** 3) * values[index + 1] + (t ** 3 - t * t) * wide * slope(index + 1))


def curve(points, count):
    keys = [(k / (len(points) - 1), *point) for k, point in enumerate(points)]
    return [spline(keys, k / (count - 1)) for k in range(count)]


def oval(center, wide, up, down, sides, across=X, above=Z, angles=None):
    angles = angles or [math.tau * k / sides for k in range(sides)]
    return [center + across * math.sin(a) * wide + above * math.cos(a) * (up if math.cos(a) > 0 else down) for a in angles]


class Shape:
    def __init__(self):
        self.points, self.tones, self.bends = [], [], []
        self.faces, self.uvs, self.looks, self.smooth = [], [], [], []

    def add(self, points, faces, look, tone, uvs=None, flat=False, bend=None):
        start = len(self.points)
        points = [np.asarray(p, float) for p in points]
        self.points += points
        if callable(tone):
            self.tones += [tint(tone(p)) for p in points]
        elif isinstance(tone, list):
            self.tones += [tint(one) for one in tone]
        else:
            self.tones += [tint(tone)] * len(points)
        self.bends += [bend(p) for p in points] if bend else [0.0] * len(points)
        tile = mats[look][1]
        for index, face in enumerate(faces):
            for corners in ((0, 1, 2), (0, 2, 3)) if len(face) == 4 else ((0, 1, 2),):
                ids = [face[c] for c in corners]
                self.faces.append([start + i for i in ids])
                self.looks.append(look)
                self.smooth.append(not flat)
                if uvs:
                    self.uvs.append([uvs[index][c] for c in corners])
                else:
                    normal = np.abs(np.cross(points[ids[1]] - points[ids[0]], points[ids[2]] - points[ids[0]]))
                    u, v = ((1, 2), (0, 2), (0, 1))[int(np.argmax(normal))]
                    self.uvs.append([(points[i][u] / tile, -points[i][v] / tile) for i in ids])
        return start

    def loft(self, rings, look, tone, caps=True, flat=False, bend=None, closed=True):
        count = len(rings[0])
        tile = mats[look][1]
        points = [p for ring in rings for p in ring]
        tones = [tone(row, k, p) for row, ring in enumerate(rings) for k, p in enumerate(ring)] if callable(tone) else tone
        faces, uvs, lengths = [], [], [0.0]
        for a, b in zip(rings, rings[1:]):
            lengths.append(lengths[-1] + float(np.linalg.norm(np.mean(b, 0) - np.mean(a, 0))))
        around = max(sum(float(np.linalg.norm(ring[(k + 1) % count] - ring[k])) for k in range(count)) for ring in rings)
        repeats = max(round(around / tile), 1) if closed else around / tile
        for row in range(len(rings) - 1):
            for k in range(count if closed else count - 1):
                n = (k + 1) % count
                faces.append((row * count + k, row * count + n, (row + 1) * count + n, (row + 1) * count + k))
                left, right = k / count * repeats, (k + 1) / count * repeats
                low, high = lengths[row] / tile, lengths[row + 1] / tile
                uvs.append([(left, low), (right, low), (right, high), (left, high)])
        if caps and closed:
            for row in (0, len(rings) - 1):
                center = len(points)
                points.append(np.mean(rings[row], 0))
                if isinstance(tones, list):
                    tones.append(np.mean([tint(one) for one in tones[row * count:(row + 1) * count]], 0))
                for k in range(count):
                    n = (k + 1) % count
                    faces.append((row * count + n, row * count + k, center) if row == 0 else (row * count + k, row * count + n, center))
                    uvs.append([(0.1, 0.1), (0.15, 0.1), (0.12, 0.15)])
        return self.add(points, faces, look, tones, uvs, flat, bend)

    def sheet(self, rows, look, tone, bend=None):
        return self.loft(rows, look, tone, False, False, bend, False)

    def limb(self, points, sizes, look, tone, sides=6, across=X, caps=True, bend=None, flat=False):
        rings = []
        side = np.asarray(across, float)
        if np.linalg.norm(np.cross(unit(points[1] - points[0]), side)) < 0.2:
            side = Z if abs(side[2]) < 0.9 else Y
        for index, point in enumerate(points):
            ahead = unit(points[min(index + 1, len(points) - 1)] - points[max(index - 1, 0)])
            side = unit(side - ahead * np.dot(side, ahead))
            above = np.cross(ahead, side)
            size = sizes[index] if isinstance(sizes, (list, tuple)) else sizes
            wide, deep = size if isinstance(size, (list, tuple)) else (size, size)
            rings.append(oval(point, wide, deep, deep, sides, side, above))
        return self.loft(rings, look, tone, caps, flat, bend)

    def ball(self, center, size, look, tone, sides=8, rows=5, frame=None, bend=None):
        frame = np.eye(3) if frame is None else frame
        size = np.ones(3) * size
        points, faces = [center - frame @ (Z * size)], []
        for row in range(1, rows):
            lat = -math.pi / 2 + math.pi * row / rows
            points += [center + frame @ (vec(math.cos(lat) * math.cos(a), math.cos(lat) * math.sin(a), math.sin(lat)) * size)
                       for a in (math.tau * k / sides for k in range(sides))]
        points.append(center + frame @ (Z * size))
        last = len(points) - 1
        for k in range(sides):
            n = (k + 1) % sides
            faces.append((0, 1 + n, 1 + k))
            for row in range(rows - 2):
                base = 1 + row * sides
                faces.append((base + k, base + n, base + sides + n, base + sides + k))
            faces.append((last - sides + k, last - sides + n, last))
        return self.add(points, faces, look, tone, bend=bend)

    def block(self, center, size, look, tone, frame=None, cut=0.02, shade=0.0):
        frame = np.eye(3) if frame is None else frame
        w, d, h = np.asarray(size) / 2
        rings = []
        for z, inset in ((-h, cut), (-h + cut, 0), (h - cut, 0), (h, cut)):
            a, b = w - inset, d - inset
            rings.append([center + frame @ vec(x, y, z) for x, y in ((-a, -b + cut), (-a + cut, -b), (a - cut, -b), (a, -b + cut),
                                                                    (a, b - cut), (a - cut, b), (-a + cut, b), (-a, b - cut))])
        colors = [mix(tone, INK, shade * (1 - row / 3)) for row in range(4) for _ in range(8)]
        return self.loft(rings, look, colors, flat=True)

    def move(self, start, change):
        for index in range(start, len(self.points)):
            self.points[index] = change(self.points[index])

    def data(self, name):
        made = bpy.data.meshes.new(name)
        made.from_pydata([tuple(p) for p in self.points], [], self.faces)
        looks = list(dict.fromkeys(self.looks))
        for one in looks:
            made.materials.append(mats[one][0])
        made.polygons.foreach_set("material_index", [looks.index(one) for one in self.looks])
        made.polygons.foreach_set("use_smooth", self.smooth)
        made.uv_layers.new(name="UVMap").data.foreach_set("uv", [c for face in self.uvs for uv in face for c in uv])
        paint = made.color_attributes.new("Paint", "FLOAT_COLOR", "POINT")
        paint.data.foreach_set("color", [c for one in self.tones for c in (*one, 1.0)])
        if any(self.bends):
            made.attributes.new("Bend", "FLOAT", "POINT").data.foreach_set("value", [min(max(one, 0.0), 1.0) for one in self.bends])
        made.update()
        assert len(made.polygons) == len(self.faces), f"{name} has broken faces"
        return made


def make_materials():
    material("extra_fur", "#ffffff", LAYER["cloth"], 0.9, kind=pixel.ACTOR, smooth=True)
    material("extra_feather", "#ffffff", None, 1.0, kind=pixel.ACTOR, smooth=True)
    material("extra_eye", "#ffffff", None, 1.0, kind=pixel.ACTOR, shine=0.9, smooth=True)
    material("extra_leaf", "#ffffff", LAYER["cloth"], 1.2, shine=0.20, smooth=True)
    material("extra_dial", "#ffffff", None, 1.0, kind=LAMP_KIND, glow=0.75, shine=0.6, smooth=True)
    material("extra_plank", "#ffffff", LAYER["plank"], 2.4)
    material("extra_metal", "#ffffff", LAYER["paint"], 1.4, kind=PAINT_KIND, shine=0.35)


CAT_LIGHT, CAT_RUST, CAT_DARK = "#e4d6bc", "#b5643c", "#74402b"
CAT_PINK = "#d9917c"


def cat_patch(s, a, seed=0.0):
    spot = rough((s * 3.1, math.sin(a) * 0.9, math.cos(a) * 0.9), 1.25, 11 + seed)
    return step(0.02, 0.12, spot + 0.16 * math.cos(a))


def cat_tone(s, a):
    stripe = step(0.35, 0.8, math.sin(s * 34 + math.sin(a) * 1.2)) * 0.55
    rust = mix(CAT_RUST, CAT_DARK, stripe)
    belly = step(-0.45, -0.8, math.cos(a))
    return mix(mix(CAT_LIGHT, rust, cat_patch(s, a)), SALT_PALE, belly)


def cat_body(shape, points, sizes, flat=False):
    rows, sides = 13, 12
    line = curve(points, rows)
    size = curve(sizes, rows)
    rings = []
    for row in range(rows):
        ahead = unit(line[min(row + 1, rows - 1)] - line[max(row - 1, 0)])
        if flat:
            side = unit(np.cross(Z, ahead))
            above = np.cross(ahead, side)
        else:
            side = X
            above = unit(np.cross(ahead, X))
        ring = oval(line[row], size[row][0], size[row][1], size[row][1], sides, side, above)
        rings.append([line[row] + (p - line[row]) * (1 + 0.055 * (((row * 5 + k * 7) % 11) / 5 - 1)) for k, p in enumerate(ring)])
    shape.loft(rings, "extra_fur", lambda row, k, p: cat_tone(row / (rows - 1), math.tau * k / sides))


def cat_limb(shape, points, sizes, tone, sides=6):
    count = len(points)
    top = points[0] - unit(points[1] - points[0]) * sizes[0] * 0.62
    shape.limb([top, *points], [sizes[0] * 0.45, *sizes], "extra_fur", lambda row, k, p: tone(max(row - 1, 0) / (count - 1)), sides)


def cat_paw(shape, at, toward=-Y, tone=SALT_PALE):
    side = unit(np.cross(toward, Z)) if abs(toward[2]) < 0.9 else X
    frame = np.stack([side, toward, np.cross(side, toward)], 1)
    shape.ball(at + toward * 0.022, vec(0.036, 0.052, 0.028), "extra_fur", tone, 6, 4, frame)


def cat_tail(shape, points):
    line = curve(points, 11)
    shape.limb(line, [0.026 + 0.012 * math.sin(math.pi * k / 10) - 0.010 * (k == 10) for k in range(11)], "extra_fur",
               lambda row, k, p: CAT_DARK if row >= 9 or row % 3 == 1 else CAT_RUST, 6)


def cat_head(shape, at, yaw=0.0, nod=0.0, roll=0.0, closed=False, ears=(0.0, 0.0), size=1.0):
    frame = turn(Z, yaw) @ turn(X, -nod) @ turn(Y, roll)
    start = len(shape.points)
    stations = ((0.100, 0.030, 0.035, 0.035, 0.00), (0.075, 0.082, 0.072, 0.070, 0.0), (0.030, 0.112, 0.096, 0.082, 0.0), (-0.020, 0.116, 0.094, 0.082, 0.0), (-0.060, 0.098, 0.074, 0.074, -0.004),
                (-0.090, 0.066, 0.044, 0.058, -0.014), (-0.118, 0.045, 0.026, 0.042, -0.024), (-0.132, 0.020, 0.012, 0.020, -0.026))
    sides = 12
    rings = [oval(vec(0, y, z), wide, up, down, sides) for y, wide, up, down, z in stations]

    def tone(row, k, p):
        if row >= 5 or (k in (5, 6, 7) and row > 2):
            return SALT_PALE
        if p[0] > 0.015 and p[2] > -0.03 and row < 5:
            return mix(CAT_RUST, CAT_DARK, 0.7 if k in (1, 3) else 0)
        if p[0] < -0.02 and p[2] > 0.045 and row < 3:
            return CAT_DARK
        return CAT_LIGHT

    shape.loft(rings, "extra_fur", tone)
    for side in (-1, 1):
        root = vec(side * 0.068, 0.018, 0.062)
        flick = ears[0 if side < 0 else 1]
        lean = turn(Y, side * (16 + flick)) @ turn(Z, side * -14)
        if side < 0:
            outline = ((-0.046, 0.0), (-0.034, 0.050), (-0.016, 0.092), (-0.004, 0.058), (0.012, 0.094), (0.034, 0.040), (0.044, 0.0))
        else:
            outline = ((-0.044, 0.0), (-0.032, 0.046), (-0.016, 0.086), (0.0, 0.108), (0.016, 0.086), (0.036, 0.046), (0.046, 0.0))
        front = [root + lean @ vec(x, 0.016 * (1 - abs(x) / 0.046), z) for x, z in outline]
        back = [root + lean @ vec(x * 0.96, 0.010 + 0.034 * (1 - abs(x) / 0.05), z * 0.97) for x, z in outline]
        fan = [(0, k, k + 1) for k in range(1, 6)]
        edge = CAT_RUST if side > 0 else CAT_DARK
        shape.add(front, fan, "extra_feather", [edge, edge, edge, CAT_PINK, CAT_PINK, edge, edge])
        shape.add(back, fan, "extra_fur", edge)
        shape.add([p for pair in zip(front, back) for p in pair], [(2 * k, 2 * k + 1, 2 * k + 3, 2 * k + 2) for k in range(6)], "extra_fur", edge)
        look = vec(side * 0.058, -0.072, 0.018)
        out = unit(vec(side * 0.42, -1, 0.12))
        across = unit(np.cross(Z, out))
        above = np.cross(out, across)
        if closed:
            lid = [look + out * 0.020 + across * x * 0.030 + above * (0.013 * (1 - 2 * x * x)) for x in (-1, -0.5, 0, 0.5, 1)]
            shape.sheet([lid, [p + above * 0.011 for p in lid]], "extra_eye", INK)
        else:
            view = np.stack([across, above, out], 1)
            shape.ball(look - out * 0.002, vec(0.030, 0.027, 0.018), "extra_eye", INK, 8, 4, view)
            shape.ball(look + out * 0.005, vec(0.024, 0.022, 0.015), "extra_eye", "#a59a48", 8, 4, view)
            shape.ball(look + out * 0.012, vec(0.0095, 0.019, 0.011), "extra_eye", INK, 6, 4, view)
        whisker = vec(side * 0.040, -0.112, -0.030)
        for rise in (-0.10, 0.12):
            tip = whisker + vec(side * 0.125, 0.020, 0.125 * rise)
            shape.add([whisker + Z * 0.004, whisker - Z * 0.004, tip], [(0, 1, 2)], "extra_feather", SALT_PALE)
        for low in (0.0, 1.0):
            tuft = vec(side * 0.100, 0.020 + 0.026 * low, -0.022 - 0.024 * low)
            shape.add([tuft + Z * 0.024, tuft - Z * 0.016 + Y * 0.016, tuft + vec(side * 0.040, 0.012, -0.030)], [(0, 1, 2)], "extra_fur", CAT_LIGHT)
    shape.ball(vec(0, -0.133, -0.012), vec(0.017, 0.010, 0.011), "extra_eye", "#b5533f", 6, 3)
    shape.sheet([[vec(x, -0.131 + abs(x) * 0.5, -0.040 - abs(x) * 0.45) for x in (-0.026, 0.0, 0.026)], [vec(x, -0.131 + abs(x) * 0.5, -0.034 - abs(x) * 0.45) for x in (-0.026, 0.0, 0.026)]], "extra_feather", CAT_DARK)
    shape.move(start, lambda p: at + frame @ (p * size))


def cat_ruff(shape, at, out):
    for k in range(5):
        x = (k - 2) * 0.034
        root = at + vec(x, abs(x) * 0.4, 0.015 * (k % 2))
        shape.add([root + X * 0.022, root - X * 0.022, root + out * (0.030 + 0.012 * (k % 2)) + vec(x * 0.3, 0, -0.050)], [(0, 1, 2)], "extra_fur", CAT_LIGHT)


def cat_sitting(shape, head_at, sway, bob=0.0, up=False):
    chest = vec(0.0, -0.135, 0.335 + bob)
    cat_body(shape, [vec(0, 0.17, 0.085), vec(0, 0.155, 0.17), vec(0, 0.06, 0.29), vec(0, -0.06, 0.385 + bob), vec(0, -0.120, 0.455 + bob), head_at + vec(0, 0.035, -0.03)],
             [(0.075, 0.07), (0.135, 0.105), (0.125, 0.115), (0.098, 0.095), (0.080, 0.075), (0.070, 0.065)])
    for side in (-1, 1):
        cat_limb(shape, [vec(side * 0.085, 0.12, 0.16), vec(side * 0.115, 0.03, 0.155), vec(side * 0.118, -0.045, 0.105), vec(side * 0.112, -0.02, 0.045), vec(side * 0.108, -0.06, 0.028)],
                 [0.055, 0.082, 0.070, 0.045, 0.030], lambda u, side=side: mix(CAT_RUST if side > 0 else CAT_LIGHT, SALT_PALE, u))
        cat_paw(shape, vec(side * 0.108, -0.085, 0.028))
        cat_limb(shape, [vec(side * 0.058, -0.075, 0.345 + bob), vec(side * 0.066, -0.120, 0.24 + bob * 0.6), vec(side * 0.056, -0.140, 0.13), vec(side * 0.050, -0.150, 0.035)],
                 [0.056, 0.044, 0.031, 0.027], lambda u, side=side: mix(CAT_LIGHT if side > 0 else CAT_RUST, SALT_PALE, step(0.35, 0.7, u)))
        cat_paw(shape, vec(side * 0.050, -0.158, 0.028))
    cat_ruff(shape, chest + vec(0, -0.045, 0.03), -Y)
    if up:
        cat_tail(shape, [vec(0.0, 0.20, 0.09), vec(0.02, 0.30, 0.12), vec(0.03 + 0.3 * sway, 0.345, 0.27), vec(0.02 + 0.7 * sway, 0.33, 0.44), vec(0.0 + 1.1 * sway, 0.38, 0.56), vec(0.05 + 1.5 * sway, 0.44, 0.54)])
    else:
        cat_tail(shape, [vec(0.03, 0.20, 0.06), vec(0.14, 0.22, 0.035), vec(0.225, 0.12, 0.035), vec(0.235, -0.02, 0.035), vec(0.19 + 0.5 * sway, -0.14, 0.04 + 0.5 * abs(sway)), vec(0.10 + 1.2 * sway, -0.215, 0.045 + 1.1 * max(sway, 0))])


def cat_sit(t):
    shape = Shape()
    breath = 0.004 * math.sin(math.tau * t)
    head = vec(0, -0.165, 0.555 + breath)
    cat_sitting(shape, head, 0.05 * math.sin(math.tau * t), breath)
    twitch = 26 if abs(t - 0.5) < 0.07 else 0
    cat_head(shape, head, 7 * math.sin(math.tau * t), 0, 3 * math.sin(math.tau * t), ears=(0, twitch))
    return shape


def cat_love(t):
    shape = Shape()
    a, b = math.sin(math.tau * t), math.cos(math.tau * t)
    head = vec(0.045 * a, -0.165 - 0.015 * b, 0.575 + 0.018 * b)
    cat_sitting(shape, head, 0.05 * math.sin(math.tau * t - 0.9), 0.012 * b, True)
    cat_head(shape, head, -16 * a, 34 + 7 * b, 22 * a, closed=True, ears=(10, 10))
    return shape


CAT_STANCE, CAT_REACH = 0.62, 0.30


def cat_step(phase):
    phase %= 1.0
    if phase < CAT_STANCE:
        return -CAT_REACH / 2 + CAT_REACH * phase / CAT_STANCE, 0.0
    u = (phase - CAT_STANCE) / (1 - CAT_STANCE)
    return CAT_REACH / 2 - CAT_REACH * smooth(u), 0.062 * math.sin(math.pi * u)


def cat_walk(t):
    shape = Shape()
    double = math.sin(2 * math.tau * t)
    sway = math.sin(math.tau * t)
    head = vec(0.006 * sway, -0.360, 0.462 + 0.008 * double)
    cat_body(shape, [vec(0, 0.385, 0.330), vec(0.010 * sway, 0.30, 0.350 + 0.008 * double), vec(0, 0.15, 0.335), vec(0, -0.02, 0.320), vec(-0.008 * sway, -0.17, 0.345 - 0.008 * double), vec(0, -0.275, 0.405), head + vec(0, 0.05, -0.02)],
             [(0.040, 0.045), (0.088, 0.092), (0.080, 0.088), (0.084, 0.094), (0.090, 0.108), (0.072, 0.078), (0.064, 0.060)])
    for side, hind, fore in ((-1, 0.0, 0.25), (1, 0.5, 0.75)):
        y, lift = cat_step(t + hind)
        paw = vec(side * 0.058, 0.300 + y, 0.026 + lift)
        hock = paw + vec(0, 0.062 + 0.25 * lift, 0.105 - 0.2 * lift)
        hip = vec(side * 0.058, 0.285, 0.335)
        knee, hock = bend_joint(hip, hock, 0.155, 0.150, -Y)
        cat_limb(shape, [hip, (hip + knee) / 2, knee, (knee + hock) / 2, hock, paw], [0.066, 0.068, 0.047, 0.032, 0.024, 0.024], lambda u, side=side: mix(CAT_RUST if side > 0 else CAT_LIGHT, SALT_PALE, step(0.5, 0.8, u)))
        cat_paw(shape, paw)
        y, lift = cat_step(t + fore)
        paw = vec(side * 0.050, -0.185 + y, 0.026 + lift)
        shoulder = vec(side * 0.056, -0.165, 0.330)
        elbow, wrist = bend_joint(shoulder, paw + vec(0, 0.020, 0.045), 0.150, 0.155, Y)
        cat_limb(shape, [shoulder, (shoulder + elbow) / 2, elbow, (elbow + wrist) / 2, wrist, paw], [0.058, 0.050, 0.036, 0.029, 0.025, 0.025], lambda u, side=side: mix(CAT_LIGHT if side > 0 else CAT_RUST, SALT_PALE, step(0.5, 0.8, u)))
        cat_paw(shape, paw)
    cat_ruff(shape, vec(0, -0.285, 0.36), -Y)
    cat_head(shape, head, 3 * sway, -4 + 2 * double)
    late = math.sin(math.tau * (t - 0.2))
    cat_tail(shape, [vec(0, 0.40, 0.345), vec(0.008 * sway, 0.49, 0.36), vec(0.03 * sway, 0.575, 0.43), vec(0.05 * late, 0.60, 0.54), vec(0.06 * late, 0.585, 0.64), vec(0.07 * late, 0.62, 0.70)])
    return shape


def cat_sleep(t):
    shape = Shape()
    breath = 0.5 - 0.5 * math.cos(math.tau * t)

    def around(degrees, radius, z):
        a = math.radians(degrees)
        return vec(math.sin(a) * radius * 1.12, -math.cos(a) * radius, z)

    swell = 1 + 0.07 * breath
    cat_body(shape, [around(312, 0.175, 0.075), around(262, 0.185, 0.095), around(205, 0.175, 0.110), around(150, 0.175, 0.112), around(98, 0.185, 0.110), around(62, 0.190, 0.105)],
             [(0.075, 0.070), (0.120, 0.098), (0.125 * swell, 0.112 * swell), (0.120 * swell, 0.112 * swell), (0.105, 0.102), (0.075, 0.075)], True)
    head = around(24, 0.185, 0.115 + 0.006 * breath)
    cat_limb(shape, [around(290, 0.10, 0.09), around(325, 0.12, 0.065), around(350, 0.15, 0.045), around(5, 0.20, 0.03)], [0.080, 0.068, 0.040, 0.030], lambda u: mix(CAT_LIGHT, SALT_PALE, u))
    cat_limb(shape, [around(95, 0.12, 0.08), around(60, 0.09, 0.05), around(20, 0.10, 0.035), around(355, 0.17, 0.03)], [0.055, 0.045, 0.034, 0.028], lambda u: SALT_PALE)
    cat_paw(shape, around(0, 0.235, 0.03), around(300, 1.0, 0.0))
    cat_head(shape, head, 58, -12, -14, closed=True, ears=(4, 4 + 14 * (abs(t - 0.75) < 0.07)))
    cat_tail(shape, [around(305, 0.235, 0.05), around(318, 0.275, 0.036), around(338, 0.290, 0.034), around(2, 0.300, 0.034), around(26, 0.310, 0.038), around(46, 0.300 + 0.01 * breath, 0.060)])
    return shape


def cat_play(t):
    shape = Shape()
    a = math.sin(math.tau * t)
    b = math.sin(math.tau * (t + 0.5))
    lean = 0.02 * math.cos(math.tau * t)
    rise = 0.012 * math.sin(2 * math.tau * t)
    head = vec(0.018 * a, -0.105 + lean, 0.640 + rise)
    cat_body(shape, [vec(0, 0.165, 0.120), vec(0, 0.150, 0.200), vec(0, 0.095, 0.320), vec(0, 0.015 + lean * 0.4, 0.440 + rise), vec(0.008 * a, -0.035 + lean, 0.530 + rise), head + vec(0, 0.030, -0.045)],
             [(0.060, 0.055), (0.105, 0.098), (0.098, 0.100), (0.090, 0.092), (0.080, 0.078), (0.066, 0.062)])
    for side, swing in ((-1, a), (1, b)):
        paw = vec(side * 0.082, 0.020, 0.028)
        hip, hock = vec(side * 0.068, 0.130, 0.200), vec(side * 0.080, 0.125, 0.060)
        knee, hock = bend_joint(hip, hock, 0.130, 0.120, -Y)
        cat_limb(shape, [hip, (hip + knee) / 2, knee, (knee + hock) / 2, hock, paw], [0.066, 0.074, 0.055, 0.038, 0.028, 0.026], lambda u, side=side: mix(CAT_RUST if side > 0 else CAT_LIGHT, SALT_PALE, step(0.4, 0.8, u)))
        cat_paw(shape, paw)
        reach = 0.5 + 0.5 * swing
        shoulder = vec(side * 0.062, -0.060 + lean, 0.490 + rise)
        target = vec(side * (0.135 - 0.075 * reach), -0.225 - 0.055 * reach, 0.560 + 0.235 * reach)
        elbow, wrist = bend_joint(shoulder, target, 0.150, 0.165, vec(side * 0.6, -0.3, -1))
        cat_limb(shape, [shoulder, (shoulder + elbow) / 2, elbow, (elbow + wrist) / 2, wrist], [0.052, 0.043, 0.034, 0.029, 0.027], lambda u, side=side: mix(CAT_LIGHT if side > 0 else CAT_RUST, SALT_PALE, step(0.45, 0.8, u)))
        cat_paw(shape, wrist, unit(vec(0, -0.6, 0.8 - 0.7 * (1 - reach))))
    cat_ruff(shape, vec(0, -0.115 + lean, 0.47), -Y)
    cat_head(shape, head, 6 * a, 40, -6 * a)
    cat_tail(shape, [vec(0, 0.190, 0.110), vec(0, 0.290, 0.045), vec(0.07 * a, 0.400, 0.034), vec(0.12 * a, 0.500, 0.050), vec(0.11 * a, 0.580, 0.100), vec(0.07 * a, 0.620, 0.160)])
    return shape


def disc(shape, center, out, radius, deep, look, tone, sides=14, inner=0.0, edge=None):
    out = unit(out)
    side = unit(np.cross(Z if abs(out[2]) < 0.9 else Y, out))
    above = np.cross(out, side)
    around = [side * math.cos(math.tau * k / sides) + above * math.sin(math.tau * k / sides) for k in range(sides)]
    rings = [[center + a * radius for a in around], [center + a * radius + out * deep * 0.7 for a in around], [center + a * radius * 0.86 + out * deep for a in around]]
    if inner:
        rings += [[center + a * inner + out * deep for a in around], [center + a * inner * 0.97 + out * deep * 0.2 for a in around]]
    colors = [mix(tone, INK, 0.45), tone, edge or tone, tone, mix(tone, INK, 0.4)]
    shape.loft(rings, look, lambda row, k, p: colors[row])


def radio(t):
    grow = random.Random(SEED + 20)
    shape = Shape()
    crate, low = 0.60, 0.61
    shape.block(vec(0, 0, 0.29), (crate - 0.05, crate - 0.05, 0.56), "extra_plank", "#5a4a40", cut=0.01)
    for side in range(4):
        frame = turn(Z, 90 * side)
        for k in range(3):
            shape.block(frame @ vec(0, -crate / 2 + 0.012, 0.105 + 0.195 * k), (crate - 0.02, 0.030, 0.175), "extra_plank", mix("#c9b89c", "#8f7a64", grow.random()), frame @ turn(Y, grow.uniform(-1, 1)), 0.008, 0.3)
        for x in (-1, 1):
            shape.block(frame @ vec(x * (crate / 2 - 0.045), -crate / 2 - 0.008, 0.30), (0.075, 0.024, 0.60), "extra_plank", "#e0d2b8", frame, 0.006, 0.3)
    for k in range(4):
        shape.block(vec((k - 1.5) * 0.155, 0, 0.595), (0.146, 0.65, 0.030), "extra_plank", mix("#e6d8bf", "#a8937a", grow.random()), turn(Z, grow.uniform(-1.2, 1.2)), 0.007)
    middle = vec(0, 0.02, low + 0.30)
    wide, deep, high = 0.74, 0.36, 0.56
    front = middle[1] - deep / 2
    for x in (-1, 1):
        shape.block(vec(x * 0.27, 0.02, low + 0.012), (0.09, 0.30, 0.026), "extra_metal", INK, cut=0.005)
    shape.block(middle, (wide, deep, high), "extra_metal", "#86bdae", cut=0.035, shade=0.35)
    shape.block(vec(0, front - 0.004, middle[2]), (wide - 0.07, 0.020, high - 0.07), "extra_metal", "#e8dcc0", cut=0.008, shade=0.15)
    for x in (-1, 1):
        for z in (-1, 1):
            shape.block(middle + vec(x * (wide / 2 - 0.035), 0, z * (high / 2 - 0.035)), (0.085, deep + 0.016, 0.085), "extra_metal", mix(CORAL, CORAL_DARK, grow.uniform(0.2, 0.9)), cut=0.018)
            shape.ball(vec(x * (wide / 2 - 0.035), front - 0.012, middle[2] + z * (high / 2 - 0.035)), 0.011, "extra_metal", SALT, 5, 3)
    horn = vec(-0.165, front - 0.012, middle[2] + 0.015)
    disc(shape, horn, -Y, 0.150, 0.026, "extra_metal", OCHRE, 18, 0.122, OCHRE_PALE)
    shape.add([horn + vec(math.cos(a) * 0.123, -0.008, math.sin(a) * 0.123) for a in (math.tau * k / 18 for k in range(18))] + [horn - Y * 0.008], [(k, (k + 1) % 18, 18) for k in range(18)], "extra_metal", INK)
    for k in range(5):
        z = (k - 2) * 0.044
        reach = math.sqrt(0.120 ** 2 - z * z)
        shape.limb([horn + vec(-reach, -0.018, z), horn + vec(reach, -0.018, z)], 0.0085, "extra_metal", OCHRE_PALE, 4)
    window = vec(0.150, front - 0.016, middle[2] + 0.075)
    arc = [math.pi * k / 12 for k in range(13)]
    shape.sheet([[window + vec(math.cos(a) * r, y, math.sin(a) * r) for a in arc] for r, y in ((0.150, 0.0), (0.150, -0.022), (0.125, -0.024), (0.122, -0.008))], "extra_metal", lambda row, k, p: (OCHRE_DARK, OCHRE, OCHRE_PALE, OCHRE_DARK)[row])
    shape.block(window + vec(0, -0.011, -0.010), (0.300, 0.026, 0.022), "extra_metal", OCHRE, cut=0.004)
    shape.add([window - Y * 0.009] + [window + vec(math.cos(a) * 0.123, -0.009, math.sin(a) * 0.123) for a in arc], [(0, k, k + 1) for k in range(1, 13)], "extra_dial", ["#ffd694"] + ["#ffe9bd" if k % 3 else "#f0a95c" for k in range(13)])
    for k in range(1, 12, 2):
        a = math.pi * k / 12
        way = vec(math.cos(a), 0, math.sin(a))
        across = vec(-math.sin(a), 0, math.cos(a)) * 0.0035
        shape.add([window + way * 0.088 - Y * 0.012 - across, window + way * 0.110 - Y * 0.012 - across, window + way * 0.110 - Y * 0.012 + across, window + way * 0.088 - Y * 0.012 + across], [(0, 1, 2, 3)], "extra_dial", "#5a3a24")
    way = vec(math.cos(1.05), 0, math.sin(1.05))
    across = vec(-way[2], 0, way[0]) * 0.007
    shape.add([window - Y * 0.015 - across, window - Y * 0.015 + across, window - Y * 0.015 + way * 0.108], [(0, 1, 2)], "extra_metal", "#a8341f")
    for x, size, spin in ((0.085, 0.043, 0.7), (0.215, 0.055, 2.2)):
        knob = vec(x, front - 0.012, middle[2] - 0.115)
        disc(shape, knob, -Y, size, 0.040, "extra_metal", "#4a3a3a", 12, edge="#8a7466")
        mark = vec(math.cos(spin), 0, math.sin(spin))
        shape.limb([knob + mark * size * 0.15 - Y * 0.043, knob + mark * size * 0.80 - Y * 0.043], 0.007, "extra_metal", SALT_PALE, 4)
    top = middle[2] + high / 2
    shape.limb(curve([vec(-0.15, 0.02, top - 0.01), vec(-0.14, 0.02, top + 0.055), vec(0, 0.02, top + 0.068), vec(0.14, 0.02, top + 0.055), vec(0.15, 0.02, top - 0.01)], 9), 0.014, "extra_metal", "#6b4a35", 6, Y)
    root = vec(0.29, 0.09, top)
    shape.limb([root - Z * 0.02, root + Z * 0.05], [0.028, 0.020], "extra_metal", SALT, 8)
    wire = curve([root, root + vec(0.015, 0, 0.30), root + vec(-0.03, 0.01, 0.56), root + vec(0.075, 0.0, 0.70), root + vec(0.055, 0.0, 0.94), root + vec(0.12, -0.02, 1.20)], 18)
    shape.limb(wire, [0.011 - 0.004 * k / 17 for k in range(18)], "extra_metal", "#d8c9ac", 5)
    shape.ball(wire[-1], 0.022, "extra_metal", CORAL, 7, 4)
    rag = root + vec(0.0, 0, 0.60)
    shape.sheet([[rag, rag - Z * 0.075], [rag + vec(0.10, 0.02, -0.015), rag + vec(0.09, 0.02, -0.085)], [rag + vec(0.19, -0.01, -0.050), rag + vec(0.15, -0.01, -0.105)]], "extra_leaf", CORAL, lambda p: max(p[0] - root[0], 0) * 0.35)
    return shape


CLIPS = [
    ("cat_sit", 8, cat_sit, 1500),
    ("cat_walk", 8, cat_walk, 1500),
    ("cat_sleep", 8, cat_sleep, 1500),
    ("cat_play", 8, cat_play, 1500),
    ("cat_love", 8, cat_love, 1500),
    ("radio", 1, radio, 3400),
]


def make():
    make_materials()
    for name, count, build, most in CLIPS:
        made = bpy.data.objects.new(f"extra_{name}", bpy.data.meshes.new("empty"))
        bpy.context.scene.collection.objects.link(made)

        def pose(index, total, made=made, build=build, name=name, most=most):
            old = made.data
            made.data = build(index / total).data(f"extra_{name}")
            bpy.data.meshes.remove(old)
            assert len(made.data.polygons) <= most, f"{name} has more than {most} triangles"

        pixel.frames(name, made, count, pose)
