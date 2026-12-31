import math

import bpy
from mathutils import Matrix, Vector

import pixel

FRAMES = 16
TALL = 3.0
AROUND = 20
HEAD = 1.3
CLIPS = ("float", "tell", "laugh")


def turned(angle, axis):
    return Matrix.Rotation(math.radians(angle), 3, axis)


def smooth(t):
    t = min(max(t, 0.0), 1.0)
    return t * t * (3 - 2 * t)


class Shroud:
    def __init__(self):
        self.points, self.faces, self.tones = [], [], []

    def loft(self, rings, tone=1.0, caps=(True, True)):
        start, count = len(self.points), len(rings[0])
        for ring in rings:
            self.points += [Vector(p) for p in ring]
            self.tones += [tone] * count
        for i in range(len(rings) - 1):
            for k in range(count):
                n = (k + 1) % count
                a, b = start + i * count, start + (i + 1) * count
                self.faces.append((a + k, a + n, b + n, b + k))
        if caps[0]:
            self.faces.append(tuple(reversed(range(start, start + count))))
        if caps[1]:
            self.faces.append(tuple(range(len(self.points) - count, len(self.points))))

    def tube(self, way, sizes, tone=1.0, sides=7):
        rings = []
        way = [Vector(p) for p in way]
        side = None
        for index, at in enumerate(way):
            ahead = (way[min(index + 1, len(way) - 1)] - way[max(index - 1, 0)]).normalized()
            side = (ahead.orthogonal() if side is None else side - ahead * side.dot(ahead)).normalized()
            up = ahead.cross(side)
            rings.append([at + (side * math.cos(a) + up * math.sin(a)) * sizes[index] for a in (math.tau * k / sides for k in range(sides))])
        self.loft(rings, tone)

    def ball(self, at, size, turn=Matrix.Identity(3), tone=1.0, sides=12, rows=7):
        rings = []
        for row in range(rows + 1):
            b = math.pi * min(max(row / rows, 0.03), 0.97)
            rings.append([Vector(at) + turn @ Vector((math.cos(a) * math.sin(b) * size[0], math.sin(a) * math.sin(b) * size[1], -math.cos(b) * size[2])) for a in (math.tau * k / sides for k in range(sides))])
        self.loft(rings, tone)

    def mesh(self, name):
        made = pixel.mesh(name, self.points, self.faces, GHOST[0], [[(0.0, self.points[i].z / TALL) for i in face] for face in self.faces])
        layer = made.data.color_attributes.new("Paint", "FLOAT_COLOR", "POINT")
        layer.data.foreach_set("color", [value for tone in self.tones for value in (tone, tone, tone, 1.0)])
        made.data.shade_smooth()
        data = made.data
        bpy.data.objects.remove(made)
        return data


GHOST = []
PROFILE = ((0.00, 0.10, 0.09), (0.10, 0.20, 0.17), (0.22, 0.29, 0.24), (0.36, 0.33, 0.27), (0.50, 0.31, 0.25), (0.62, 0.26, 0.21), (0.74, 0.29, 0.21), (0.86, 0.33, 0.21), (0.94, 0.27, 0.18), (1.00, 0.12, 0.12))
HEM, NECK = 0.30, 1.86


def coat(shroud, phase, lean, trail, shake):
    rings, middles = [], []
    for u, wide, deep in PROFILE:
        z = HEM + (NECK - HEM) * u
        loose = (1 - u) ** 2
        above = max(u - 0.45, 0.0)
        middle = Vector((0.12 * loose * math.sin(phase - 4 * u) + shake * u * 0.02, trail * loose - math.sin(math.radians(lean)) * above * 1.5, z - (1 - math.cos(math.radians(lean))) * above * 1.5))
        ring = []
        for k in range(AROUND):
            a = math.tau * k / AROUND
            fold = 1 + loose * (0.20 * math.cos(5 * a + phase) + 0.10 * math.cos(7 * a - phase))
            ragged = loose * 0.22 * math.sin(4 * a + 1.3)
            ring.append(middle + Vector((math.cos(a) * wide * fold, math.sin(a) * deep * fold, ragged)))
        rings.append(ring)
        middles.append(middle)
    shroud.loft(rings)
    for side in (-1, 1):
        tail = []
        for k in range(5):
            t = k / 4
            tail.append(middles[4] + Vector((side * (0.20 + 0.06 * t), 0.20 + trail * t * 0.9 + 0.05 * math.sin(phase + 3 * t), -0.75 * t)))
        shroud.tube(tail, [0.11, 0.12, 0.10, 0.07, 0.012], 0.85, 6)
    return middles


def arm(shroud, shoulder, elbow, hand, fingers, point=False):
    shroud.tube([shoulder, shoulder.lerp(elbow, 0.55), elbow, elbow.lerp(hand, 0.55), hand], [0.105, 0.10, 0.095, 0.10, 0.125], 0.95, 8)
    way = (hand - elbow).normalized()
    side = way.cross(Vector(fingers)).normalized()
    palm = hand + way * 0.09
    shroud.ball(palm, (0.075, 0.075, 0.075), tone=1.25, sides=8, rows=5)
    curl = Vector(fingers).normalized()
    for k in range(4):
        base = palm + side * (k - 1.5) * 0.042 + way * 0.03
        long = 0.26 if point and k == 1 else 0.11 if point else 0.18
        bend = 0.05 if point and k == 1 else 0.55
        shroud.tube([base, base + way * long * 0.55, base + (way * (1 - bend) + curl * bend) * long], [0.026, 0.024, 0.014], 1.25, 5)


def head(shroud, neck, turn, mouth, closed, tip):
    start = len(shroud.points)
    at = lambda x, y, z: neck + turn @ Vector((x, y, z))
    shroud.ball(at(0, 0, 0.21), (0.155, 0.165, 0.20), turn, 1.1, 14, 9)
    jaw = turn @ turned(-26 * mouth, "X")
    shroud.ball(neck + turn @ Vector((0, -0.02, 0.10)) + jaw @ Vector((0, -0.045, -0.02 - 0.05 * mouth)), (0.105, 0.105, 0.085), jaw, 1.1, 10, 5)
    shroud.ball(at(0, -0.135, 0.085 - 0.045 * mouth), (0.028 + 0.062 * mouth, 0.055, 0.010 + 0.085 * mouth), turn, 0.0, 10, 5)
    for side in (-1, 1):
        shroud.ball(at(side * 0.066, -0.138, 0.245), (0.038, 0.028, 0.050 - 0.040 * closed), turn @ turned(side * 16 * closed, "Y"), 0.0, 8, 5)
        shroud.tube([at(side * 0.022, -0.150, 0.325 + 0.02 * closed), at(side * 0.07, -0.150, 0.345 + 0.035 * closed), at(side * 0.118, -0.118, 0.320)], [0.012, 0.017, 0.008], 1.3, 5)
        shroud.tube([at(side * 0.004, -0.178, 0.160), at(side * 0.07, -0.182, 0.155), at(side * 0.15, -0.150, 0.160), at(side * 0.205, -0.125, 0.200), at(side * 0.195, -0.125, 0.235)], [0.026, 0.028, 0.019, 0.012, 0.006], 1.35, 6)
    shroud.tube([at(0, -0.140, 0.235), at(0, -0.188, 0.195), at(0, -0.180, 0.172)], [0.018, 0.031, 0.020], 1.2, 6)
    hat = turn @ turned(tip, "Y") @ turned(-6, "X")
    top = neck + turn @ Vector((0, 0.01, 0.345))
    rings = []
    for radius, z in ((0.0, 0.0), (0.285, 0.0), (0.295, 0.020), (0.175, 0.035), (0.160, 0.06), (0.158, 0.24), (0.185, 0.43), (0.172, 0.445), (0.02, 0.42)):
        rings.append([top + hat @ Vector((math.cos(a) * max(radius, 0.01), math.sin(a) * max(radius, 0.01), z + 0.03 * (radius > 0.25) * math.cos(2 * a) + 0.035 * (z > 0.4) * math.cos(a + 1))) for a in (math.tau * k / 16 for k in range(16))])
    shroud.loft(rings, 0.85)
    rings = [[top + hat @ Vector((math.cos(a) * radius, math.sin(a) * radius, z)) for a in (math.tau * k / 16 for k in range(16))] for radius, z in ((0.166, 0.045), (0.170, 0.05), (0.168, 0.10), (0.162, 0.105))]
    shroud.loft(rings, 0.35, (False, False))
    for index in range(start, len(shroud.points)):
        shroud.points[index] = neck + (shroud.points[index] - neck) * HEAD


def tie(shroud, neck, turn):
    for side in (-1, 1):
        rings = []
        for x, high in ((0.012, 0.022), (0.06, 0.055), (0.125, 0.075), (0.135, 0.060)):
            rings.append([neck + turn @ Vector((side * x, -0.155 + dy, -0.035 + dz * high)) for dy, dz in ((-0.022, -1), (0.022, -1), (0.022, 1), (-0.022, 1))])
        shroud.loft(rings, 0.25)
    shroud.ball(neck + turn @ Vector((0, -0.165, -0.035)), (0.026, 0.026, 0.028), turn, 0.45, 6, 4)


def cane(shroud, top, foot):
    way = (top - foot).normalized()
    shroud.tube([foot, foot.lerp(top, 0.5), top], [0.018, 0.020, 0.024], 0.6, 6)
    shroud.ball(top + way * 0.03, (0.05, 0.05, 0.05), tone=1.4, sides=8, rows=5)


def pose(clip, t):
    shroud = Shroud()
    phase = math.tau * t
    a, b = math.sin(phase), math.cos(phase)
    if clip == "float":
        lean, trail, shake, nod, roll, mouth, closed, tip = 9 + 2 * a, 0.42, 0, 4, 3 * b, 0.05, 0, 6
    elif clip == "tell":
        lean, trail, shake, nod, roll, mouth, closed, tip = 5 + 4 * a, 0.10, 0, 5 * math.sin(2 * phase), 7 * a, 0.10 + 0.40 * abs(math.sin(3 * phase)), 0, 7
    else:
        beat = math.sin(4 * phase)
        lean, trail, shake, nod, roll, mouth, closed, tip = -10 - 13 * a + 3 * beat, 0.10, beat, -16 - 8 * a + 5 * beat, 5 * beat, 0.86 + 0.14 * beat, 1, 10 + 8 * beat
    middles = coat(shroud, phase, lean, trail, shake)
    neck = middles[-1] + Vector((0, 0, 0.02 * (shake if clip == "laugh" else b)))
    chest = middles[7]
    turn = turned(roll, "Y") @ turned(lean * 0.7 + nod, "X")
    shroud.ball(neck, (0.09, 0.09, 0.10), turn, 1.0, 8, 5)
    head(shroud, neck, turn, mouth, closed, tip)
    tie(shroud, neck, turn)
    left, right = chest + Vector((-0.30, 0, 0.05)), chest + Vector((0.30, 0, 0.05))
    if clip == "float":
        arm(shroud, left, left + Vector((-0.16, 0.10, -0.34)), left + Vector((-0.14, -0.22, -0.52 + 0.03 * a)), (0, -1, -0.4))
        elbow, hand = right + Vector((0.20, 0.05, -0.32)), right + Vector((0.22, -0.30, -0.36 + 0.03 * b))
        arm(shroud, right, elbow, hand, (0, 0, -1))
        cane(shroud, hand + Vector((0.0, -0.16, 0.12)), hand + Vector((0.03, 0.12, -0.85)))
    elif clip == "tell":
        lift = 0.10 * a
        arm(shroud, left, left + Vector((-0.26, -0.08, -0.22 + lift * 0.4)), left + Vector((-0.34 - 0.05 * b, -0.30, 0.18 + lift)), (0.3, -1, 0), True)
        elbow, hand = right + Vector((0.20, -0.02, -0.33)), right + Vector((0.20, -0.32, -0.40))
        arm(shroud, right, elbow, hand, (0, 0, -1))
        cane(shroud, hand + Vector((0.0, -0.14, 0.12)), hand + Vector((0.05, -0.10, -0.95)))
    else:
        belly = middles[5]
        arm(shroud, left, left + Vector((-0.30, -0.12, -0.30)), belly + Vector((-0.12, -0.27, 0.02 + 0.02 * shake)), (1, 0, 0))
        swing = smooth(0.5 + 0.5 * math.sin(4 * phase))
        arm(shroud, right, right + Vector((0.34, -0.06, 0.02 + 0.10 * swing)), right + Vector((0.42 + 0.06 * swing, -0.14, 0.36 + 0.10 * swing)), (-0.4, -1, 0))
    return shroud


def make():
    GHOST[:] = [pixel.material("ghost", "#b4b4b4", smooth=True)]
    for clip in CLIPS:
        made = bpy.data.objects.new(f"ghost_{clip}", bpy.data.meshes.new("empty"))
        bpy.context.scene.collection.objects.link(made)

        def step(index, total, made=made, clip=clip):
            old = made.data
            made.data = pose(clip, index / total).mesh(f"ghost_{clip}")
            bpy.data.meshes.remove(old)

        pixel.frames(f"ghost_{clip}", made, FRAMES, step)
        print(f"NOTE ghost_{clip}: {len(made.data.polygons)} faces, {max(v.co.z for v in made.data.vertices):.2f} units high")
