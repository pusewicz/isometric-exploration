import math

import bpy
import numpy as np

import pixel

SCALE = 1.19
THIGH, SHIN, ANKLE = 0.45, 0.45, 0.085
UPPER, FORE = 0.29, 0.27
WALK, FIDGET, USE = 24, 24, 14
SHOOT, RELOAD, HURT, FALL = 12, 16, 6, 12
CYCLE = 2.0 / SCALE
STANCE = 0.58
RUN_CYCLE = 4.0 / SCALE
RUN_STANCE = 0.27
UP = np.array([0.0, 0.0, 1.0])
FRONT = np.array([0.0, -1.0, 0.0])


def vec(*values):
    return np.array(values, float)


def unit(v):
    return v / max(np.linalg.norm(v), 1e-9)


def turn(axis, degrees):
    a = math.radians(degrees)
    x, y, z = unit(axis)
    c, s, d = math.cos(a), math.sin(a), 1 - math.cos(a)
    return np.array([[c + x * x * d, x * y * d - z * s, x * z * d + y * s],
                     [y * x * d + z * s, c + y * y * d, y * z * d - x * s],
                     [z * x * d - y * s, z * y * d + x * s, c + z * z * d]])


def smooth(t):
    t = min(max(t, 0.0), 1.0)
    return t * t * (3 - 2 * t)


def keys(points, t):
    for (a, first), (b, second) in zip(points, points[1:]):
        if t <= b:
            part = smooth((t - a) / max(b - a, 1e-6))
            return np.asarray(first, float) * (1 - part) + np.asarray(second, float) * part
    return np.asarray(points[-1][1], float)


def bend_joint(root, target, first, second, toward):
    offset = target - root
    length = np.linalg.norm(offset)
    limit = (first + second) * 0.998
    if length > limit:
        target = root + offset / length * limit
        length = limit
    along = unit(target - root)
    side = unit(toward - along * np.dot(toward, along))
    reach = (first * first - second * second + length * length) / (2 * length)
    away = math.sqrt(max(first * first - reach * reach, 0.0))
    return root + along * reach + side * away, target


class Builder:
    def __init__(self, materials):
        self.materials = list(materials)
        self.points, self.tones, self.faces, self.uvs, self.slots = [], [], [], [], []

    def add(self, points, faces, uvs, name, tones=None):
        start = len(self.points)
        self.points += [tuple(p) for p in points]
        self.tones += [1.0] * len(points) if tones is None else list(tones)
        self.faces += [tuple(start + i for i in face) for face in faces]
        self.uvs += uvs
        self.slots += [self.materials.index(name)] * len(faces)

    def loft(self, rings, name, tile=1.3, closed=True, caps=(True, True), tones=None, shift=0.0):
        count = len(rings[0])
        points, colors, faces, uvs = [], [], [], []
        lengths = [0.0]
        for a, b in zip(rings, rings[1:]):
            lengths.append(lengths[-1] + float(np.linalg.norm(np.mean(b, 0) - np.mean(a, 0))) + 1e-4)
        around = max(sum(float(np.linalg.norm(r[(k + 1) % count] - r[k])) for k in range(count)) for r in rings)
        for index, ring in enumerate(rings):
            points += list(ring)
            tone = 1.0 if tones is None else tones[index]
            colors += list(tone) if hasattr(tone, "__len__") else [tone] * count
        last = count if closed else count - 1
        for i in range(len(rings) - 1):
            for k in range(last):
                n = (k + 1) % count
                faces.append((i * count + k, i * count + n, (i + 1) * count + n, (i + 1) * count + k))
                u0, u1 = k / count * around / tile + shift, (k + 1) / count * around / tile + shift
                v0, v1 = lengths[i] / tile + shift, lengths[i + 1] / tile + shift
                uvs.append([(u0, v0), (u1, v0), (u1, v1), (u0, v1)])
        for end, ring in ((0, rings[0]), (1, rings[-1])):
            if not caps[end] or not closed:
                continue
            center = len(points)
            points.append(np.mean(ring, 0))
            colors.append(colors[0 if end == 0 else -1])
            base = 0 if end == 0 else (len(rings) - 1) * count
            for k in range(count):
                n = (k + 1) % count
                faces.append((base + n, base + k, center) if end == 0 else (base + k, base + n, center))
                uvs.append([(0.1, 0.1), (0.2, 0.1), (0.15, 0.2)])
        self.add(points, faces, uvs, name, colors)

    def limb(self, stations, name, sides=8, tile=1.3, side=vec(1, 0, 0), **options):
        rings = []
        for index, (center, wide, deep) in enumerate(stations):
            ahead = unit(stations[min(index + 1, len(stations) - 1)][0] - stations[max(index - 1, 0)][0])
            across = unit(side - ahead * np.dot(side, ahead))
            other = np.cross(ahead, across)
            rings.append([center + across * math.cos(a) * wide + other * math.sin(a) * deep
                          for a in (math.tau * k / sides for k in range(sides))])
        self.loft(rings, name, tile, **options)

    def ball(self, center, size, name, frame=None, sides=10, rows=6, tile=1.0, tones=None):
        frame = np.eye(3) if frame is None else frame
        rings = []
        for row in range(rows + 1):
            lat = -math.pi / 2 + math.pi * (row + 0.02) / (rows + 0.04)
            rings.append([center + frame @ (vec(math.cos(lat) * math.cos(a), math.cos(lat) * math.sin(a), math.sin(lat)) * size)
                          for a in (math.tau * k / sides for k in range(sides))])
        self.loft(rings, name, tile, caps=(False, False), tones=tones)

    def box(self, center, size, name, frame=None, round_off=0.75, tile=1.0, tone=1.0):
        frame = np.eye(3) if frame is None else frame
        w, d, h = np.asarray(size) / 2
        rings = []
        for z, k in ((-h, round_off), (-h * 0.75, 1), (h * 0.75, 1), (h, round_off)):
            outline = [(-1, -0.6), (-0.6, -1), (0.6, -1), (1, -0.6), (1, 0.6), (0.6, 1), (-0.6, 1), (-1, 0.6)]
            rings.append([center + frame @ vec(x * w * k, y * d * k, z) for x, y in outline])
        self.loft(rings, name, tile, tones=[tone * 0.8, tone * 0.92, tone, tone * 1.05])

    def ring(self, center, radius, thick, name, frame, sides=14, tile=0.35, squash=1.0):
        rings = []
        for k in range(sides + 1):
            a = math.tau * k / sides
            out = frame @ vec(math.cos(a), math.sin(a) * squash, 0)
            up = frame @ vec(0, 0, 1)
            rings.append([center + out * radius + (out * math.cos(b) + up * math.sin(b)) * thick
                          for b in (math.tau * j / 5 for j in range(5))])
        self.loft(rings, name, tile, caps=(False, False))

    def data(self, name, table):
        made = bpy.data.meshes.new(name)
        made.from_pydata([tuple(c * SCALE for c in p) for p in self.points], [], self.faces)
        for one in self.materials:
            made.materials.append(table[one])
        made.polygons.foreach_set("material_index", self.slots)
        made.polygons.foreach_set("use_smooth", [True] * len(self.faces))
        layer = made.uv_layers.new(name="UVMap")
        flat = [uv for face in self.uvs for uv in face]
        layer.data.foreach_set("uv", [c for uv in flat for c in uv])
        paint = made.color_attributes.new("Paint", "FLOAT_COLOR", "POINT")
        paint.data.foreach_set("color", [c for tone in self.tones for c in (tone, tone, tone, 1.0)])
        made.update()
        return made


def creased(stations, tones, bend, amount=0.075):
    made, shades = [], []
    for index, ((center, wide, deep), tone) in enumerate(zip(stations, tones)):
        made.append((center, wide, deep))
        shades.append(tone)
        if index + 1 == len(stations):
            break
        following, next_wide, next_deep = stations[index + 1]
        near = 1.0 if index in bend or index + 1 in bend else 0.45
        for part, sign in ((0.33, 1), (0.66, -1)):
            grow = 1 + sign * amount * near
            made.append((center * (1 - part) + following * part, (wide * (1 - part) + next_wide * part) * grow,
                         (deep * (1 - part) + next_deep * part) * grow))
            shades.append((tone * (1 - part) + tones[index + 1] * part) * (1 + sign * 0.14 * near))
    return made, shades



def foot_path(phase):
    phase %= 1.0
    front, travel = 0.43, STANCE * CYCLE
    if phase < STANCE:
        t = phase / STANCE
        flat_at = front - travel * t
        pitch = 24 * (1 - smooth(t / 0.16)) - 52 * smooth((t - 0.62) / 0.38) ** 1.4
        pivot = vec(0, 0.065, 0) if pitch > 0 else vec(0, -0.135, 0)
        ankle = turn(vec(1, 0, 0), pitch * -1) @ (vec(0, 0, ANKLE) - pivot) + pivot
        return vec(0, -flat_at, 0) + ankle, pitch
    t = (phase - STANCE) / (1 - STANCE)
    start, first_pitch = foot_path(STANCE - 1e-6)
    end, last_pitch = foot_path(0.0)
    place = start * (1 - smooth(t)) + end * smooth(t)
    place[2] += math.sin(math.pi * min(t * 1.08, 1.0)) * 0.085
    pitch = float(keys([(0, first_pitch), (0.35, -28), (0.75, 12), (1, last_pitch)], t))
    return place, pitch


class Pose:
    def __init__(self):
        self.pelvis = vec(0, 0, 0.985)
        self.pelvis_turn = self.pelvis_tilt = self.pelvis_lean = 0.0
        self.chest_turn = self.chest_lean = self.chest_tilt = 0.0
        self.head_turn = self.head_nod = 0.0
        self.feet = [(vec(-0.12, 0.02, ANKLE), 0.0, -9.0), (vec(0.12, -0.03, ANKLE), 0.0, 9.0)]
        self.hands = [vec(-0.29, -0.06, 0.80), vec(0.29, -0.06, 0.80)]
        self.elbows = [vec(-0.5, 0.9, 0), vec(0.5, 0.9, 0)]
        self.swing = 0.0
        self.trail = [vec(0, 0, 0), vec(0, 0, 0)]
        self.gun = None
        self.drop = None
        self.lifts = False


def walk_pose(index, body):
    phase = index / WALK
    pose = Pose()
    wave = math.cos(math.tau * phase)
    double = math.cos(2 * math.tau * (phase - 0.05))
    heavy = body.get("heavy", 1.0)
    pose.pelvis = vec(-0.028 * heavy * math.sin(math.tau * (phase - 0.02)), 0.0, 0.942 - 0.027 * double)
    pose.pelvis_turn = -8 * wave
    pose.pelvis_tilt = 3.5 * heavy * math.sin(math.tau * (phase - 0.04))
    pose.chest_turn = 9 * wave
    pose.chest_lean = body.get("lean", 5) + 1.6 * double
    pose.chest_tilt = -2.5 * heavy * math.sin(math.tau * phase)
    pose.head_nod = -body.get("lean", 5) * 0.6 + 2.0 * math.cos(2 * math.tau * (phase - 0.12))
    wide = body.get("track", 0.085)
    pose.feet, pose.trail = [], []
    for side, offset in ((-1, 0.0), (1, 0.5)):
        place, pitch = foot_path(phase + offset)
        place = place + vec(side * wide, 0, 0)
        pose.feet.append((place, pitch, side * 6.0))
        old, _ = foot_path(phase + offset - 0.09)
        pose.trail.append(old - place + vec(side * wide, 0, 0))
    reach = body.get("arms", 0.27)
    pose.hands = []
    for side, sign in ((-1, 1), (1, -1)):
        swing = sign * math.cos(math.tau * (phase - 0.03))
        pose.hands.append(vec(side * (0.27 - 0.03 * swing), swing * reach - 0.05, 0.79 + 0.07 * max(-swing, 0) + 0.02 * swing * swing))
    pose.swing = math.sin(math.tau * phase)
    return pose


def stand_pose(body):
    pose = Pose()
    pose.pelvis = vec(0.022, 0, 0.972)
    pose.pelvis_tilt = -2.5
    pose.chest_tilt = 2
    pose.chest_lean = body.get("lean", 5) * 0.5
    wide = body.get("track", 0.085) + 0.045
    pose.feet = [(vec(-wide - 0.02, -0.06, ANKLE), 0.0, -14.0), (vec(wide, 0.05, ANKLE), 0.0, 10.0)]
    pose.hands = [vec(-0.30, -0.07, 0.80), vec(0.30, -0.05, 0.80)]
    return pose


def fidget_pose(index, body):
    t = index / FIDGET
    pose = stand_pose(body)
    kind = body["fidget"]
    if kind == "guard":
        pose = ready_pose(0, body)
        look = float(keys([(0, 0), (0.2, -34), (0.42, -34), (0.62, 40), (0.82, 40), (1, 0)], t))
        pose.head_turn += look
        pose.chest_turn += look * 0.3
        pose.pelvis = pose.pelvis + vec(-0.0006 * look, 0, 0)
        return hold(pose, turn(UP, look * 0.3) @ READY_GRIP, turn(UP, look * 0.3) @ READY_AIM)
    if kind == "hat":
        up = float(keys([(0, 0), (0.22, 1), (0.62, 1), (0.88, 0), (1, 0)], t))
        tug = math.sin(max(0, min(1, (t - 0.28) / 0.3)) * math.tau) * 0.02
        pose.hands[0] = keys([(0, pose.hands[0]), (0.12, vec(-0.36, -0.30, 1.15)), (0.24, vec(-0.17, -0.24, 1.70 + tug)),
                              (0.62, vec(-0.17, -0.24, 1.70 + tug)), (0.78, vec(-0.36, -0.28, 1.12)), (0.95, pose.hands[0])], t)
        pose.elbows[0] = vec(-1, -0.1, -0.5) * up + pose.elbows[0] * (1 - up)
        pose.head_nod = 12 * up
        pose.head_turn = float(keys([(0, 0), (0.3, 0), (0.45, 26), (0.66, 26), (0.85, 0), (1, 0)], t))
        pose.chest_turn = pose.head_turn * 0.2
        pose.pelvis = pose.pelvis + vec(-0.02 * up, 0, -0.008 * up)
    elif kind == "stretch":
        up = float(keys([(0, 0), (0.25, 1), (0.6, 1), (0.9, 0), (1, 0)], t))
        pose.hands = [keys([(0, a), (0.25, vec(s * 0.19, 0.13, 1.03)), (0.6, vec(s * 0.19, 0.13, 1.03)), (0.9, a)], t)
                      for s, a in ((-1, pose.hands[0]), (1, pose.hands[1]))]
        pose.elbows = [vec(-1, 0.45, 0) * up + pose.elbows[0] * (1 - up), vec(1, 0.45, 0) * up + pose.elbows[1] * (1 - up)]
        pose.chest_lean -= 15 * up
        pose.head_nod = -14 * up
        pose.head_turn = 16 * math.sin(math.pi * smooth((t - 0.3) / 0.4)) * up
        pose.pelvis = pose.pelvis + vec(0, -0.045 * up, 0)
    else:
        look = float(keys([(0, 0), (0.18, 38), (0.42, 38), (0.6, -30), (0.8, -30), (1, 0)], t))
        shade = float(keys([(0, 0), (0.18, 1), (0.78, 1), (0.97, 0), (1, 0)], t))
        rest = pose.hands[1]
        pose.hands[1] = keys([(0, rest), (0.18, vec(0.09, -0.24, 1.66)), (0.78, vec(0.09, -0.24, 1.66)), (0.97, rest)], t)
        pose.hands[1] = turn(UP, look * 0.75 * shade) @ pose.hands[1]
        pose.elbows[1] = vec(1, -0.2, -0.5) * shade + pose.elbows[1] * (1 - shade)
        pose.head_turn = look * 0.7
        pose.chest_turn = look * 0.35
        pose.pelvis = pose.pelvis + vec(0.022 * look / 38 - 0.02, 0, 0)
    return pose


def use_pose(index, body):
    t = index / USE
    pose = stand_pose(body)
    down = float(keys([(0, 0), (0.28, 0.55), (0.5, 1), (0.66, 0.9), (1, 0)], t))
    if body["use"] == "strike":
        high = float(keys([(0, 0), (0.32, 1), (0.5, 0), (1, 0)], t))
        rest = pose.hands[0]
        pose.hands[0] = keys([(0, rest), (0.32, vec(-0.24, -0.08, 1.72)), (0.5, vec(-0.10, -0.55, 0.92)),
                              (0.66, vec(-0.11, -0.52, 0.98)), (1, rest)], t)
        pose.elbows[0] = vec(-1, 0.4, -0.2) * high + pose.elbows[0] * (1 - high)
        pose.hands[1] = pose.hands[1] * (1 - down) + vec(0.12, -0.46, 0.92) * down
        pose.chest_lean += 20 * down - 10 * high
        pose.chest_turn = -16 * high + 10 * down
        pose.head_nod = 8 * down
        pose.pelvis = pose.pelvis + vec(0, 0.03 * down, -0.05 * down)
    else:
        push = float(keys([(0, 0), (0.28, 1), (0.5, 0), (0.7, 0.5), (1, 0)], t))
        for side, sign in ((0, -1), (1, 1)):
            low = vec(sign * 0.11, -0.55, 0.80 + 0.34 * push)
            pose.hands[side] = pose.hands[side] * (1 - down) + low * down
        pose.chest_lean += 27 * down - 9 * push * down
        pose.head_nod = -6 * down
        pose.pelvis = pose.pelvis + vec(-0.01, 0.07 * down, -0.075 * down)
    return pose


def hold(pose, grip, aim, opened=0.0):
    aim = unit(aim)
    pose.gun = (grip, aim, opened)
    pose.hands = [grip + vec(-0.01, 0.045, -0.02), grip + aim * 0.22 + vec(0.02, 0.03, -0.045)]
    pose.elbows = [vec(-0.8, 0.5, -0.5), vec(0.5, 0.2, -0.9)]
    return pose


READY_GRIP, READY_AIM = vec(-0.15, -0.21, 1.02), vec(0.42, -0.80, -0.30)
AIM_GRIP, AIM_AIM = vec(-0.11, -0.27, 1.37), vec(0.02, -1.0, 0.0)


def ready_pose(index, body):
    pose = stand_pose(body)
    wide = body.get("track", 0.085) + 0.06
    pose.feet = [(vec(-wide - 0.02, 0.10, ANKLE), 0.0, -24.0), (vec(wide, -0.12, ANKLE), 0.0, 6.0)]
    pose.pelvis = vec(0.0, 0.0, 0.945)
    pose.chest_turn = -14
    pose.chest_lean += 4
    pose.head_turn = 8
    return hold(pose, READY_GRIP, READY_AIM)


def glide(points, t):
    times = [time for time, _ in points]
    values = [np.asarray(value, float) for _, value in points]
    slopes = [(values[min(i + 1, len(points) - 1)] - values[max(i - 1, 0)]) /
              (times[min(i + 1, len(points) - 1)] - times[max(i - 1, 0)]) for i in range(len(points))]
    for i in range(len(points) - 1):
        if t <= times[i + 1]:
            length = times[i + 1] - times[i]
            s = (t - times[i]) / length
            return ((2 * s ** 3 - 3 * s ** 2 + 1) * values[i] + (s ** 3 - 2 * s ** 2 + s) * length * slopes[i] +
                    (3 * s ** 2 - 2 * s ** 3) * values[i + 1] + (s ** 3 - s ** 2) * length * slopes[i + 1])
    return values[-1]


def run_foot_path(phase, kick):
    phase %= 1.0
    front, travel = 0.36, RUN_STANCE * RUN_CYCLE
    if phase < RUN_STANCE:
        t = phase / RUN_STANCE
        pitch = 10 * (1 - smooth(t / 0.25)) - 58 * smooth((t - 0.42) / 0.58) ** 1.3
        pivot = vec(0, 0.065, 0) if pitch > 0 else vec(0, -0.135, 0)
        ankle = turn(vec(1, 0, 0), pitch * -1) @ (vec(0, 0, ANKLE) - pivot) + pivot
        return vec(0, travel * t - front, 0) + ankle, pitch
    t = (phase - RUN_STANCE) / (1 - RUN_STANCE)
    start, first_pitch = run_foot_path(RUN_STANCE - 1e-6, kick)
    end, last_pitch = run_foot_path(0.0, kick)
    place = glide([(0, start), (0.24, vec(0, 0.52 - 0.04 * (1 - kick), 0.28 + 0.18 * kick)), (0.46, vec(0, 0.14, 0.27 + 0.17 * kick)), (0.70, vec(0, -0.34, 0.24 + 0.09 * kick)),
                   (0.88, vec(0, -0.46, 0.18)), (1, end)], t)
    pitch = float(glide([(0, first_pitch), (0.24, -62 - 20 * kick), (0.46, -40 - 12 * kick), (0.70, -6), (0.88, 14), (1, last_pitch)], t))
    return place, pitch


def run_pose(index, body):
    phase = index / WALK
    pose = Pose()
    wave = math.cos(math.tau * (phase - 0.03))
    bounce = -math.cos(2 * math.tau * (phase - 0.13))
    heavy = body.get("heavy", 1.0)
    lean = body.get("lean", 5) + 11
    pose.pelvis = vec(-0.018 * heavy * math.sin(math.tau * (phase + 0.06)), 0.0, 0.905 + 0.042 * bounce)
    pose.pelvis_turn = -13 * wave
    pose.pelvis_tilt = 3.0 * heavy * math.sin(math.tau * (phase + 0.05))
    pose.pelvis_lean = 6
    pose.chest_turn = 15 * wave
    pose.chest_lean = lean - 2.0 * bounce
    pose.chest_tilt = -2.0 * heavy * math.sin(math.tau * phase)
    pose.head_nod = -lean * 0.7 + 2.0 * bounce
    wide = body.get("track", 0.085) * 0.8
    kick = 0.0 if "skirt" in body["look"] else 1.0
    pose.feet, pose.trail = [], []
    for side, offset in ((-1, 0.0), (1, 0.5)):
        place, pitch = run_foot_path(phase + offset, kick)
        place = place + vec(side * wide, 0, 0)
        pose.feet.append((place, pitch, side * 4.0))
        old, _ = run_foot_path(phase + offset - 0.07, kick)
        pose.trail.append(old - place + vec(side * wide, 0, 0))
    reach = body.get("arms", 0.27) / 0.27
    pose.hands = []
    for side, sign in ((-1, 1), (1, -1)):
        back = sign * math.cos(math.tau * (phase - 0.05))
        pose.hands.append(vec(side * (0.23 + 0.06 * back), (0.22 * back - 0.15) * reach, 1.12 - 0.17 * back))
    pose.elbows = [vec(-0.45, 0.9, -0.2), vec(0.45, 0.9, -0.2)]
    pose.lifts = True
    pose.swing = math.sin(math.tau * phase)
    return pose


def charge_pose(index, body):
    pose = run_pose(index, body)
    bounce = -math.cos(2 * math.tau * (index / WALK - 0.18))
    pose.chest_turn = -12 + pose.chest_turn * 0.3
    pose.head_turn = 8
    return hold(pose, READY_GRIP + vec(pose.pelvis[0] * 0.6, -0.08, -0.03 + 0.020 * bounce), READY_AIM)


def stalk_pose(index, body):
    pose = walk_pose(index, body)
    double = math.cos(2 * math.tau * (index / WALK - 0.1))
    pose.pelvis = pose.pelvis - vec(0, 0, 0.02)
    pose.chest_turn = -10 + pose.chest_turn * 0.35
    pose.chest_lean += 4
    pose.head_turn = 6
    return hold(pose, READY_GRIP + vec(pose.pelvis[0] * 0.6, -0.02, 0.012 * double), READY_AIM)


def raise_gun(pose, up, kick=0.0):
    grip = READY_GRIP * (1 - up) + AIM_GRIP * up
    aim = READY_AIM * (1 - up) + AIM_AIM * up
    pose.chest_turn = -14 - 20 * up - 5 * kick
    pose.chest_lean += 3 * up - 13 * kick
    pose.head_turn = 8 + 12 * up
    pose.head_nod = 5 * up - 5 * kick
    pose.pelvis = pose.pelvis + vec(0, -0.02 * up + 0.05 * kick, 0)
    return hold(pose, grip + vec(0, 0.10, 0.045) * kick, aim + vec(0, 0, 0.36) * kick)


def shoot_pose(index, body):
    up = float(keys([(0, 0.25), (3, 1), (8, 1), (11, 0.1), (12, 0)], index))
    kick = float(keys([(0, 0), (5, 0), (6, 1), (7, 0.7), (9, 0), (12, 0)], index))
    return raise_gun(ready_pose(0, body), up, kick)


def reload_pose(index, body):
    pose = ready_pose(0, body)
    level = float(keys([(0, 0.3), (2, 1), (13, 1), (15, 0.1)], index))
    opened = float(keys([(0, 0), (1, 0), (3, 1), (12, 1), (13, 0), (15, 0)], index))
    grip = READY_GRIP * (1 - level) + vec(-0.13, -0.25, 1.12) * level
    aim = unit(READY_AIM * (1 - level) + vec(0.25, -1.0, 0.10) * level)
    hold(pose, grip, aim, 46 * opened)
    fore = grip + aim * 0.20 + vec(0.02, 0.03, -0.07 - 0.07 * opened)
    pouch, breech = vec(0.20, -0.14, 1.03), grip + aim * 0.06 + vec(0.03, 0.03, 0.07)
    pose.hands[1] = keys([(0, fore), (3, fore), (5, pouch), (7, breech), (8, breech), (9.5, pouch), (11, breech), (12, fore), (15, fore)], index)
    pose.head_nod = 15 * level
    pose.chest_lean += 5 * level
    return pose


def hurt_pose(index, body):
    pose = ready_pose(0, body)
    hit = float(keys([(0, 0.7), (1, 1), (5, 0.1), (6, 0)], index))
    pose.chest_lean -= 20 * hit
    pose.chest_turn += 26 * hit
    pose.head_nod = -12 * hit
    pose.head_turn -= 14 * hit
    pose.pelvis = pose.pelvis + vec(0.01, 0.075, -0.045) * hit
    hold(pose, READY_GRIP + vec(-0.05, 0.05, 0.10) * hit, READY_AIM + vec(0.1, 0, 0.45) * hit)
    pose.hands[1] = pose.hands[1] * (1 - hit) + vec(0.36, -0.16, 1.22) * hit
    return pose


def fall_pose(index, body):
    t = index / (FALL - 1)
    way = body["falls"]
    pose = ready_pose(0, body)
    hit = float(keys([(0, 0.5), (0.1, 1), (0.4, 0), (1, 0)], t))
    down = float(keys([(0, 0), (0.2, 0.05), (0.8, 1), (0.9, 0.975), (1, 1)], t))
    sink = float(keys([(0, 0), (0.4, 1), (0.8, 0.0), (1, 0.0)], t))
    loose = float(keys([(0, 0), (0.15, 0), (0.7, 1), (1, 1)], t))
    pose.chest_lean = pose.chest_lean * (1 - down) - 20 * hit + (6 * sink if way > 0 else 12 * sink)
    pose.chest_turn = pose.chest_turn * (1 - down) + 6 * down
    pose.head_nod = -10 * hit + (-28 * down if way > 0 else 4 * down)
    pose.head_turn = 8 * (1 - down) + (34 * down if way > 0 else 24 * down)
    pose.pelvis = pose.pelvis + vec(0.0, 0.05 * hit, -0.20 * sink)
    toes = -72 * down if way > 0 else 22 * down
    pose.feet = [(place * (1 - 0.7 * down * vec(0, 1, 0)) + vec(0, 0.03 * down if way < 0 else 0, 0), toes, yaw - 14 * down * (1 if yaw > 0 else -1) * way) for place, _, yaw in pose.feet]
    flat = 0.13 if way < 0 else -0.10
    hold(pose, READY_GRIP * (1 - loose) + vec(-0.50, flat, 1.12) * loose, READY_AIM * (1 - loose) + vec(-0.22, 0, 1.0) * loose)
    ends = [vec(-0.36, -0.08, 1.62), vec(0.42, -0.08, 1.38)] if way > 0 else [vec(-0.50, 0.08, 1.12), vec(0.52, 0.08, 1.34)]
    pose.hands = [hand * (1 - loose) + end * loose for hand, end in zip(pose.hands, ends)]
    pose.elbows = [elbow * (1 - loose) + out * loose for elbow, out in zip(pose.elbows, (vec(-1, 0.1 * way, 0), vec(1, 0.1 * way, 0)))]
    pose.drop = (84 * way * down, vec(0, 0.60 * way * down, body["lies"] * down))
    return pose


def shotgun(b, grip, aim, opened=0.0):
    side = unit(np.cross(aim, UP)) if abs(aim[2]) < 0.97 else vec(-1, 0, 0)
    up = np.cross(side, aim)
    hinge = grip + aim * 0.075 + up * 0.012
    ahead = turn(side, -opened) @ aim
    above = np.cross(side, ahead)
    b.limb([(grip - aim * 0.015, 0.017, 0.026), (grip - aim * 0.09 - up * 0.022, 0.017, 0.028), (grip - aim * 0.21 - up * 0.045, 0.021, 0.052),
            (grip - aim * 0.225 - up * 0.047, 0.018, 0.046)], "stock", sides=6, side=side, tile=0.5, tones=[0.9, 1, 1.1, 0.8])
    b.limb([(grip - aim * 0.03, 0.024, 0.030), (grip + aim * 0.02 + up * 0.008, 0.034, 0.036), (hinge, 0.034, 0.034)], "gun_plate", sides=6, side=side, tile=0.4)
    for sign in (-1, 1):
        start = hinge + side * sign * 0.024 + above * 0.012
        b.limb([(start, 0.025, 0.025), (start + ahead * 0.33, 0.023, 0.023), (start + ahead * 0.335, 0.030, 0.030), (start + ahead * 0.37, 0.030, 0.030)],
               "gun", sides=6, side=side, tile=0.5, tones=[0.8, 1.1, 1.25, 1.25])
    b.limb([(hinge + ahead * 0.05 - above * 0.022, 0.030, 0.020), (hinge + ahead * 0.22 - above * 0.022, 0.026, 0.018)], "stock", sides=6, side=side, tile=0.5)
    b.limb([(hinge + ahead * 0.235 + above * 0.006, 0.056, 0.034), (hinge + ahead * 0.275 + above * 0.006, 0.056, 0.034)], "rope", sides=8, side=side, tile=0.3)


def boot(b, ankle, pitch, yaw, name, size=1.0):
    frame = turn(UP, yaw) @ turn(vec(1, 0, 0), -pitch)
    rings = []
    for y, half, top in ((0.082, 0.028, 0.055), (0.062, 0.044, 0.10), (0.0, 0.049, 0.115), (-0.07, 0.050, 0.078),
                         (-0.13, 0.056, 0.055), (-0.18, 0.043, 0.040), (-0.20, 0.018, 0.026)):
        half, top = half * size, top * size
        rings.append([ankle + frame @ (vec(x, y * size, z - ANKLE)) for x, z in
                      ((-half, 0), (half, 0), (half, top * 0.6), (half * 0.6, top), (-half * 0.6, top), (-half, top * 0.6))])
    b.loft(rings, name, 0.6, tones=[0.8, 0.85, 1, 1, 1.05, 1.05, 0.9])


def build(body, table, pose):
    b = Builder(table)
    look = body["look"]
    slim, wide = body.get("slim", 1.0), body.get("wide", 1.0)
    hips = turn(UP, pose.pelvis_turn) @ turn(vec(0, 1, 0), pose.pelvis_tilt) @ turn(vec(1, 0, 0), pose.pelvis_lean)
    chest = turn(UP, pose.chest_turn) @ turn(vec(1, 0, 0), pose.chest_lean) @ turn(vec(0, 1, 0), pose.chest_tilt)
    middle = turn(UP, (pose.chest_turn + pose.pelvis_turn) / 2) @ turn(vec(1, 0, 0), (pose.chest_lean + pose.pelvis_lean) / 2)
    waist = pose.pelvis + hips @ vec(0, 0, 0.13)
    breast = waist + middle @ vec(0, 0.012, 0.20)
    neck = breast + chest @ vec(0, 0.01, 0.245)
    head_frame = turn(UP, pose.chest_turn * 0.4 + pose.head_turn) @ turn(vec(1, 0, 0), pose.chest_lean * 0.35 + pose.head_nod)
    skull = neck + chest @ vec(0, -0.01, 0.06) + head_frame @ vec(0, -0.022, 0.115)

    knees, ankles = [], []
    for side, sign in enumerate((-1, 1)):
        hip = pose.pelvis + hips @ vec(sign * 0.092 * slim, 0, -0.03)
        ankle, pitch, yaw = pose.feet[side]
        toward = turn(UP, yaw) @ FRONT + vec(sign * 0.08, 0, 0)
        knee, ankle = bend_joint(hip, ankle, THIGH, SHIN, toward)
        knees.append(knee)
        ankles.append(ankle)
        k = wide * look.get("trousers_width", 1.0)
        lower = knee + (ankle - knee) * 0.45
        cuff = knee + (ankle - knee) * 0.80
        leg, shades = creased([(hip + vec(0, 0, 0.05), 0.094 * k, 0.108 * k), (hip * 0.6 + knee * 0.4, 0.084 * k, 0.092 * k),
                (hip * 0.12 + knee * 0.88, 0.066 * k, 0.070 * k), (knee, 0.062 * k, 0.068 * k),
                (lower, 0.060 * k, 0.070 * k), (cuff, 0.055 * k, 0.062 * k)],
                              [0.75, 0.9, 1, 1.05, 0.95, 0.8], (0, 3, 5))
        b.limb(leg, look["trousers"], tones=shades, shift=0.3 * side)
        shaft = knee + (ankle - knee) * 0.62
        b.limb([(shaft, 0.066, 0.074), (ankle + (knee - ankle) * 0.1, 0.050, 0.058), (ankle - vec(0, 0, 0.02), 0.046, 0.055)],
               look["boots"], tile=0.6, tones=[1.1, 0.95, 0.85])
        boot(b, ankle, pitch, yaw, look["boots"], look.get("boot_size", 1.05))

    b.limb([(pose.pelvis + hips @ vec(0, 0, -0.07), 0.150 * slim * wide, 0.115 * wide),
            (pose.pelvis + hips @ vec(0, 0, 0.03), 0.172 * slim * wide, 0.128 * wide),
            (waist, 0.148 * slim * wide, 0.110 * wide), (waist * 0.4 + breast * 0.6, 0.168 * slim * wide, 0.124 * wide),
            (breast + chest @ vec(0, 0, 0.06), 0.190 * slim * wide, 0.130 * wide),
            (breast + chest @ vec(0, 0.01, 0.15), 0.182 * slim * wide, 0.112 * wide),
            (neck + chest @ vec(0, 0, -0.03), 0.105 * slim, 0.080), (neck + chest @ vec(0, 0, 0.0), 0.06, 0.06)],
           look["top"], sides=14, side=chest[:, 0], tones=[0.7, 0.8, 0.85, 0.95, 1, 1.05, 1.08, 1])

    for side, sign in enumerate((-1, 1)):
        shoulder = breast + chest @ vec(sign * 0.186 * slim * wide, 0.012, 0.150)
        elbow, wrist = bend_joint(shoulder, pose.hands[side], UPPER, FORE, chest @ pose.elbows[side])
        k = wide * look.get("sleeve", 1.0)
        arm, shades = creased([(shoulder + vec(0, 0, 0.012) - vec(sign * 0.03, 0, 0), 0.058 * k, 0.062 * k), (shoulder * 0.7 + elbow * 0.3, 0.064 * k, 0.064 * k),
                (shoulder * 0.12 + elbow * 0.88, 0.052 * k, 0.054 * k), (elbow, 0.051 * k, 0.054 * k),
                (elbow * 0.6 + wrist * 0.4, 0.050 * k, 0.050 * k), (elbow * 0.1 + wrist * 0.9, 0.046 * k, 0.044 * k)],
                              [1.08, 1, 0.92, 1, 0.95, 0.85], (3,))
        b.limb(arm, look["sleeves"], tones=shades, side=chest[:, 1])
        ahead = unit(wrist - elbow)
        palm = wrist + ahead * 0.045
        across = unit(np.cross(ahead, vec(sign, 0, 0.2)))
        b.limb([(wrist - ahead * 0.02, 0.028, 0.026), (wrist + ahead * 0.02, 0.042, 0.026), (palm + ahead * 0.02, 0.043, 0.028),
                (palm + ahead * 0.075, 0.026, 0.020)], look["hands"], sides=6, side=across, tile=0.5)
        thumb = palm + FRONT * 0.03
        b.limb([(thumb - ahead * 0.02, 0.013, 0.013), (thumb + FRONT * 0.012 + ahead * 0.035, 0.010, 0.010)], look["hands"], sides=5, tile=0.5)
        if side == 0 and body.get("holds") == "hammer":
            top = palm + unit(np.cross(ahead, vec(1, 0, 0))) * -0.0
            haft = unit(turn(vec(1, 0, 0), 62) @ ahead)
            b.limb([(top - haft * 0.10, 0.014, 0.014), (top + haft * 0.24, 0.014, 0.014)], "wood", sides=5, tile=0.6)
            head = top + haft * 0.24
            cross = unit(np.cross(haft, vec(1, 0, 0)))
            b.limb([(head - cross * 0.075, 0.034, 0.034), (head + cross * 0.075, 0.034, 0.034)], "metal", sides=6, tile=0.6)

    legs = [(knees[i], ankles[i], pose.trail[i]) for i in range(2)]
    if "skirt" in look:
        skirt(b, look, pose, hips, waist, legs, wide * slim)
    face(b, look, skull, head_frame, neck, chest)
    if pose.gun:
        shotgun(b, *pose.gun)
    body["dress"](b, look, dict(pose=pose, hips=hips, chest=chest, middle=middle, waist=waist, breast=breast, neck=neck, skull=skull,
                               head=head_frame, legs=legs, slim=slim, wide=wide))
    if pose.drop:
        angle, shift = pose.drop
        frame = turn(vec(1, 0, 0), angle)
        b.points = [tuple(frame @ np.asarray(point) + shift) for point in b.points]
    return b


def skirt(b, look, pose, hips, waist, legs, k):
    options = look["skirt"]
    sides, rows = 26, 7
    gap = math.radians(options.get("gap", 0))
    rings, tones = [], []
    for row in range(rows + 1):
        t = row / rows
        height = waist[2] + 0.05 - (waist[2] + 0.05 - options["hem"]) * t
        ring, tone = [], []
        for s in range(sides + 1):
            a = -math.pi / 2 + gap / 2 + (math.tau - gap) * s / sides
            d = vec(math.cos(a), math.sin(a), 0)
            base = (hips @ vec(math.cos(a) * 0.166 * k, math.sin(a) * 0.128 * k, 0)) + vec(pose.pelvis[0], pose.pelvis[1], 0)
            reach = np.dot(base, d) + 0.012 + 0.035 * t
            for sign, (knee, ankle, trail) in zip((-1, 1), legs):
                hip = pose.pelvis + (hips @ vec(sign * 0.092, 0, -0.03) if pose.lifts else 0)
                for under in ((0.0, 0.05) if pose.lifts else (0.0,)):
                    level = height - under
                    if level > knee[2]:
                        part = (hip[2] - level) / max(hip[2] - knee[2], 0.01)
                        center = hip + (knee - hip) * min(max(part, 0), 1)
                        slope = np.linalg.norm(knee - hip) / max(hip[2] - knee[2], 0.01)
                    else:
                        part = (knee[2] - level) / max(knee[2] - ankle[2], 0.01)
                        center = knee + (ankle - knee) * min(part, 1)
                        slope = 1.0
                    center = center + trail * t * 0.35
                    room = 0.112 * min(slope, 1.7) if pose.lifts else 0.098
                    pushed = np.dot(center, d) + room + 0.015 * t
                    share = smooth(t / 0.30) if pose.lifts else 1.0
                    reach = max(reach, pushed * share + reach * (1 - share))
            fold = math.cos(a * 7 + math.sin(a * 3) * 1.4)
            reach += fold * 0.022 * t * options.get("folds", 1.0) + options.get("flare", 0.05) * t * t
            point = d * reach
            center = pose.pelvis * (1 - t * 0.3)
            sway = pose.swing * 0.02 * t
            ring.append(vec(point[0] + sway, point[1] + 0.02 * t, height + 0.018 * math.sin(a * 4 + 1) * t))
            tone.append((1.02 - 0.20 * t) * (1 + 0.12 * fold * t))
        rings.append(ring)
        tones.append(tone)
    b.loft(rings, options["material"], closed=False, tones=tones)
    inner = [[p * vec(0.955, 0.955, 1) for p in reversed(ring)] for ring in rings]
    b.loft(inner, options["material"], closed=False, tones=[[v * 0.55 for v in reversed(t)] for t in tones])


def face(b, look, skull, frame, neck, chest):
    b.limb([(neck + chest @ vec(0, 0.005, -0.03), 0.056, 0.058), (skull + frame @ vec(0, 0.02, -0.07), 0.052, 0.055)], "skin", tile=0.6,
           tones=[0.7, 0.75])
    rings, tones = [], []
    for z, w, front, back in ((-0.115, 0.030, 0.070, 0.0), (-0.09, 0.050, 0.088, 0.035), (-0.045, 0.066, 0.092, 0.075), (0.0, 0.072, 0.090, 0.095),
                              (0.05, 0.074, 0.092, 0.100), (0.09, 0.062, 0.074, 0.085), (0.118, 0.028, 0.035, 0.045)):
        ring, tone = [], []
        for k in range(12):
            a = math.tau * k / 12
            y = math.sin(a)
            ring.append(skull + frame @ vec(math.cos(a) * w, y * (back if y > 0 else front), z))
            eye = 0.45 if -0.01 <= z <= 0.01 and k in (8, 10) else 1.0
            tone.append(eye * (0.85 + 0.15 * (z + 0.11) / 0.2))
        rings.append(ring)
        tones.append(tone)
    b.loft(rings, "skin", 0.5, tones=tones)
    b.limb([(skull + frame @ vec(0, -0.088, 0.018), 0.010, 0.010), (skull + frame @ vec(0, -0.112, -0.022), 0.016, 0.014),
            (skull + frame @ vec(0, -0.09, -0.034), 0.012, 0.010)], "skin", sides=5, tile=0.5)


def belt(b, p, name, z=0.0, extra=0.012, tall=0.045):
    k = p["slim"] * p["wide"]
    center = p["waist"] + vec(0, 0, z)
    b.limb([(center - vec(0, 0, tall / 2), 0.160 * k + extra, 0.122 * p["wide"] + extra),
            (center + vec(0, 0, tall / 2), 0.158 * k + extra, 0.120 * p["wide"] + extra)], name, sides=14, side=p["hips"][:, 0], tile=0.6)


def strap(b, p, name, start, end, wide=0.022, lift=0.012):
    points = []
    for k in range(9):
        t = k / 8
        local = np.asarray(start) * (1 - t) + np.asarray(end) * t
        w, d = 0.19 * p["slim"] * p["wide"] + lift, 0.131 * p["wide"] + lift
        x = min(max(local[0], -w * 0.98), w * 0.98)
        y = (1 if local[1] > 0 else -1) * d * math.sqrt(max(1 - (x / w) ** 2, 0.03))
        points.append(p["breast"] + p["chest"] @ vec(x, y, local[2]))
    b.limb([(q, wide, 0.008) for q in points], name, sides=5, side=p["chest"] @ unit(vec(1, 0, 0.6)), tile=0.5)


def dress_drifter(b, look, p):
    skull, head, chest, breast, neck = p["skull"], p["head"], p["chest"], p["breast"], p["neck"]
    k = p["slim"] * p["wide"]
    b.limb([(p["waist"] + vec(0, 0, -0.02), 0.166 * k, 0.128), (p["waist"] * 0.4 + breast * 0.6, 0.182 * k, 0.138),
            (breast + chest @ vec(0, 0, 0.07), 0.204 * k, 0.143), (breast + chest @ vec(0, 0.012, 0.165), 0.190 * k, 0.120),
            (neck + chest @ vec(0, 0.005, -0.02), 0.098, 0.088)], "coat", sides=14, side=chest[:, 0], caps=(False, False),
           tones=[0.9, 1, 1.04, 1.1, 1.0])
    for sign in (-1, 1):
        b.limb([(breast + chest @ vec(sign * 0.200 * k, 0.012, 0.165), 0.050, 0.082), (breast + chest @ vec(sign * 0.252 * k, 0.012, 0.118), 0.040, 0.078)],
               "coat", sides=8, side=chest[:, 2], tones=[1.12, 0.95])
    b.ring(neck + chest @ vec(0, -0.012, 0.005), 0.082, 0.032, "scarf", chest @ turn(vec(1, 0, 0), 12), tile=0.5)
    b.limb([(neck + chest @ vec(0.045, -0.095, -0.01), 0.034, 0.014), (neck + chest @ vec(0.07, -0.150, -0.15), 0.042, 0.010)], "scarf", tile=0.5)
    belt(b, p, "belt", 0.0, 0.020)
    b.box(p["waist"] + p["hips"] @ vec(-0.175 * k, 0.04, -0.045), (0.07, 0.12, 0.11), "belt", p["hips"])
    pack = breast + chest @ vec(0, 0.235, 0.045)
    b.box(pack, (0.30, 0.17, 0.36), "canvas", chest, 0.8)
    b.box(pack + chest @ vec(0, 0.095, -0.06), (0.22, 0.07, 0.17), "canvas", chest, tone=0.85)
    b.limb([(pack + chest @ vec(-0.21, 0.0, 0.225), 0.066, 0.066), (pack + chest @ vec(0.21, 0.0, 0.225), 0.066, 0.066)], "blanket", side=chest[:, 1], tile=0.5)
    b.ring(pack + chest @ vec(-0.02, 0.135, 0.02), 0.115, 0.026, "rope", chest @ turn(vec(1, 0, 0), 90))
    b.ring(pack + chest @ vec(0.0, 0.165, 0.01), 0.095, 0.024, "rope", chest @ turn(vec(1, 0, 0), 84))
    if not p["pose"].gun:
        shotgun(b, pack + chest @ vec(-0.185, 0.03, -0.12), unit(chest @ vec(-0.10, 0.05, 1)))
    for sign in (-1, 1):
        strap(b, p, "belt", (sign * 0.115, -0.1, 0.17), (sign * 0.125, -0.1, -0.06), lift=0.026)
    tilt = head @ turn(vec(1, 0, 0), 5)
    crown = skull + head @ vec(0, 0.004, 0.062)
    rings, tones = [], []
    for radius, z, side_up, tone in ((0.080, -0.004, 0, 0.6), (0.190, -0.018, 0.045, 0.75), (0.196, -0.010, 0.048, 1.0), (0.088, 0.010, 0, 0.88),
                                     (0.086, 0.030, 0, 0.55), (0.080, 0.075, 0, 1.0), (0.062, 0.108, 0, 1.12), (0.022, 0.092, 0, 0.8)):
        ring = []
        for s in range(16):
            a = math.tau * s / 16
            lift = side_up * (math.cos(a) ** 2) - 0.02 * (radius > 0.15) * (math.sin(a) < -0.5)
            ring.append(crown + tilt @ vec(math.cos(a) * radius, math.sin(a) * radius * 1.12, z + lift))
        rings.append(ring)
        tones.append(tone)
    b.loft(rings, "hat", 0.7, caps=(False, True), tones=tones)


def dress_tinker(b, look, p):
    skull, head, chest, breast, neck = p["skull"], p["head"], p["chest"], p["breast"], p["neck"]
    k = p["slim"] * p["wide"]
    rings, tones = [], []
    for z, w, front, back in ((-0.03, 0.068, -0.055, 0.108), (0.02, 0.080, 0.068, 0.112), (0.06, 0.084, 0.100, 0.114), (0.10, 0.072, 0.086, 0.098), (0.132, 0.034, 0.040, 0.050)):
        rings.append([skull + head @ vec(math.cos(a) * w, math.sin(a) * (back if math.sin(a) > 0 else front), z)
                      for a in (math.tau * s / 14 for s in range(14))])
        tones.append(0.85 + 1.6 * max(z, 0))
    b.loft(rings, "scarf", 0.5, caps=(False, True), tones=tones)
    b.ball(skull + head @ vec(0, 0.115, 0.0), vec(0.032, 0.03, 0.028), "scarf", sides=7, rows=4)
    for sign in (-1, 1):
        b.limb([(skull + head @ vec(sign * 0.01, 0.12, -0.01), 0.022, 0.012), (skull + head @ vec(sign * 0.045, 0.155, -0.12), 0.030, 0.008)], "scarf", tile=0.5)
    b.limb([(skull + head @ vec(0, 0.085, -0.03), 0.045, 0.030), (neck + chest @ vec(0.02, 0.115, -0.06), 0.026, 0.026), (breast + chest @ vec(0.03, 0.155, 0.06), 0.012, 0.012)],
           "hair", tile=0.5)
    front = []
    for z, w in ((0.13, 0.085), (0.05, 0.115), (-0.08, 0.13)):
        front.append([breast + chest @ vec(x * w * k, -0.142 * p["wide"] * math.sqrt(1 - (x * w / 0.2) ** 2), z) for x in (-1, -0.5, 0, 0.5, 1)])
    lift = [max(0.0, -(knee[1]) - 0.02) for knee, _, _ in p["legs"]]
    for z, w, push in ((0.02, 0.165, 0.0), (-0.12, 0.185, 0.25), (-0.28, 0.20, 0.7), (-0.44, 0.195, 1.0)):
        row = []
        for x in (-1, -0.5, 0, 0.5, 1):
            forward = lift[0] * max(-x, 0) + lift[1] * max(x, 0) + 0.45 * max(lift) * (1 - abs(x))
            row.append(p["waist"] + p["hips"] @ vec(x * w * k, 0, 0) + vec(0, -0.142 - 0.02 * push + 0.075 * x * x - forward * push * 1.05, z))
        front.append(row)
    b.loft(front, "apron", 0.8, closed=False, tones=[1.05, 1.0, 0.9, 0.95, 1.0, 0.95, 0.75])
    b.loft([[q + vec(0, 0.012, 0) for q in reversed(row)] for row in front], "apron", 0.8, closed=False, tones=[0.6] * 7)
    for sign in (-1, 1):
        strap(b, p, "belt", (sign * 0.08, -0.1, 0.13), (sign * 0.10, -0.1, 0.16), 0.016)
    belt(b, p, "belt", 0.0, 0.026, 0.05)
    for a, size in ((-70, (0.06, 0.09, 0.12)), (-120, (0.07, 0.07, 0.10)), (110, (0.06, 0.10, 0.13)), (60, (0.06, 0.06, 0.09))):
        r = math.radians(a - 90)
        b.box(p["waist"] + p["hips"] @ vec(math.cos(r) * 0.19 * k, math.sin(r) * 0.155, -0.05), size, "belt", p["hips"] @ turn(UP, a))
    b.ring(neck + chest @ vec(0, -0.01, 0.0), 0.070, 0.018, "shirt_dark", chest)
    for sign in (-1, 1):
        b.ring(skull + head @ vec(sign * 0.030, -0.092, 0.068), 0.024, 0.009, "metal", head @ turn(vec(1, 0, 0), 80), sides=8)


def dress_keeper(b, look, p):
    skull, head, chest, breast, neck = p["skull"], p["head"], p["chest"], p["breast"], p["neck"]
    rings, tones = [], []
    hands = p["pose"].hands
    for t in (0.0, 0.12, 0.3, 0.55, 0.8, 1.0):
        ring, tone = [], []
        for s in range(24):
            a = math.tau * s / 24
            d = vec(math.cos(a), math.sin(a), 0)
            radius_x, radius_y = 0.085 + 0.195 * math.sin(min(t * 1.9, 1) * math.pi / 2) + 0.055 * t, 0.085 + 0.105 * min(t * 2.0, 1) + 0.075 * t
            point = vec(math.cos(a) * radius_x, math.sin(a) * radius_y, 0)
            fold = math.cos(a * 6 + 0.7)
            point = point * (1 + 0.085 * fold * t)
            point_front = 0.10 * abs(math.sin(a)) ** 3
            z = 0.262 - 0.03 * t - (0.62 + point_front) * t ** 1.25
            place = breast + chest @ (point + vec(0, 0.01, z))
            for hand in hands:
                push = np.dot((hand - place) * vec(1, 1, 0), d)
                close = max(0.0, 1 - abs(hand[2] + 0.06 - place[2]) / 0.38) * max(0.0, np.dot(unit(vec(hand[0], hand[1], 0) + 1e-6), d)) ** 4
                place = place + d * max(push + 0.03, 0) * close * 0.85
            ring.append(place)
            tone.append((1.10 - 0.26 * t) * (1 + 0.20 * fold * t) * (0.72 if abs(t - 0.55) < 0.01 else 1))
        rings.append(ring)
        tones.append(tone)
    b.loft(rings[:5], "poncho", 0.9, caps=(False, False), tones=tones[:5])
    b.loft(rings[4:], "poncho_edge", 0.9, caps=(False, False), tones=tones[4:])
    b.loft([[q - unit(vec(q[0], q[1], 0) + 1e-6) * 0.014 for q in reversed(ring)] for ring in rings], "poncho", 0.9, caps=(False, False),
           tones=[[v * 0.5 for v in reversed(t)] for t in tones])
    b.ring(neck + chest @ vec(0, -0.005, 0.0), 0.088, 0.036, "scarf", chest)
    beard = skull + head @ vec(0, -0.062, -0.095)
    b.ball(beard, vec(0.055, 0.045, 0.062), "hair", head, sides=8, rows=5)
    rings = []
    for z, w, d in ((0.045, 0.080, 0.103), (0.085, 0.077, 0.098), (0.125, 0.050, 0.062), (0.138, 0.012, 0.015)):
        rings.append([skull + head @ vec(math.cos(a) * w, 0.004 + math.sin(a) * d, z) for a in (math.tau * s / 12 for s in range(12))])
    b.loft(rings, "cap", 0.5, tones=[0.7, 0.95, 1.1, 1.1])
    b.ring(skull + head @ vec(0, 0.003, 0.050), 0.086, 0.015, "cap", head, squash=1.22)
    drum = breast + chest @ vec(0.03, 0.285, -0.02)
    axis = chest @ vec(0, 0, 1)
    b.limb([(drum - axis * 0.25, 0.105, 0.105), (drum - axis * 0.235, 0.125, 0.125), (drum + axis * 0.18, 0.125, 0.125), (drum + axis * 0.235, 0.075, 0.075),
            (drum + axis * 0.285, 0.035, 0.035)], "tank", sides=12, tile=1.4, side=chest[:, 0], tones=[0.8, 0.9, 1, 1.1, 1.1])
    for z in (-0.17, 0.10):
        b.limb([(drum + axis * z, 0.133, 0.133), (drum + axis * (z + 0.035), 0.133, 0.133)], "belt", sides=12, side=chest[:, 0], tile=0.5)


def dress_raider(b, look, p):
    skull, head, chest, breast, neck = p["skull"], p["head"], p["chest"], p["breast"], p["neck"]
    k = p["slim"] * p["wide"]
    rings, tones = [], []
    for t, wide, deep, z in ((0.0, 0.095, 0.090, 0.262), (0.25, 0.165, 0.118, 0.222), (0.5, 0.248, 0.150, 0.165), (0.8, 0.268, 0.166, 0.075), (1.0, 0.272, 0.176, -0.005)):
        ring, tone = [], []
        for s in range(22):
            a = math.tau * s / 22
            fold = math.cos(a * 5 + 0.6)
            torn = 0.045 * math.sin(a * 8 + 1.3) * math.sin(a * 3) if t == 1.0 else 0.0
            grow = 1 + 0.06 * fold * t
            ring.append(breast + chest @ vec(math.cos(a) * wide * k * grow, 0.012 + math.sin(a) * deep * grow, z + torn))
            tone.append((1.15 - 0.30 * t) * (1 + 0.16 * fold * t))
        rings.append(ring)
        tones.append(tone)
    b.loft(rings, "hood", 0.8, caps=(False, False), tones=tones)
    b.loft([[q * 0.97 + breast * 0.03 for q in reversed(ring)] for ring in rings], "hood", 0.8, caps=(False, False), tones=[[v * 0.5 for v in reversed(t)] for t in tones])
    rings, tones = [], []
    for z, w, front, back, tone in ((-0.150, 0.098, 0.060, 0.120, 0.7), (-0.095, 0.100, 0.010, 0.128, 0.85), (-0.02, 0.098, -0.010, 0.130, 0.95), (0.045, 0.098, 0.050, 0.130, 1.0),
                                    (0.085, 0.092, 0.118, 0.128, 1.15), (0.125, 0.066, 0.080, 0.112, 1.2), (0.150, 0.026, 0.020, 0.072, 1.1)):
        rings.append([skull + head @ vec(math.cos(a) * w, math.sin(a) * (back if math.sin(a) > 0 else front), z) for a in (math.tau * s / 16 for s in range(16))])
        tones.append(tone)
    b.loft(rings, "hood", 0.5, caps=(False, True), tones=tones)
    b.limb([(skull + head @ vec(0, -0.004, -0.128), 0.050, 0.080), (skull + head @ vec(0, -0.004, -0.075), 0.072, 0.098), (skull + head @ vec(0, -0.002, -0.030), 0.079, 0.101),
            (skull + head @ vec(0, 0.0, 0.004), 0.077, 0.096)], "wraps", sides=12, side=head[:, 0], tile=0.35, tones=[0.7, 0.95, 1.1, 1.0])
    b.box(skull + head @ vec(0, -0.090, 0.028), (0.128, 0.034, 0.040), "gun", head, tile=0.5, tone=0.8)
    for index, (x, z, tilt) in enumerate(((0.205, 0.245, 22), (0.262, 0.185, 48), (0.292, 0.110, 70))):
        frame = chest @ turn(vec(0, 1, 0), tilt)
        b.box(breast + chest @ vec(x * k, 0.005, z), (0.105, 0.215 - 0.02 * index, 0.024), "plate", frame, tile=0.6, tone=1.1 - 0.1 * index)
    strap(b, p, "belt", (-0.15, -0.1, 0.17), (0.13, -0.1, -0.13), 0.028, 0.050)
    w, d = (0.19 * k + 0.062), (0.131 * p["wide"] + 0.062)
    for index in range(6):
        t = 0.16 + index * 0.13
        x, z = -0.15 + 0.28 * t, 0.17 - 0.30 * t
        place = breast + chest @ vec(x, -d * math.sqrt(1 - (x / w) ** 2), z)
        along = chest @ unit(vec(0.35, 0, 1))
        b.limb([(place - along * 0.028, 0.013, 0.013), (place + along * 0.030, 0.013, 0.013)], "shell", sides=5, side=chest[:, 0], tile=0.4, tones=[1.3, 0.95])
    belt(b, p, "belt", 0.0, 0.022, 0.05)
    b.box(p["waist"] + p["hips"] @ vec(0.165 * k, -0.075, -0.055), (0.09, 0.07, 0.11), "belt", p["hips"] @ turn(UP, 35))
    for knee, ankle, _ in p["legs"]:
        for low in (0.10, 0.24, 0.38):
            place = knee + (ankle - knee) * low
            b.limb([(place, 0.072, 0.080), (place + (ankle - knee) * 0.10, 0.070, 0.078)], "wraps", sides=8, tile=0.35, tones=[1.0, 0.75])


def dress_diver(b, look, p):
    skull, head, chest, breast, neck = p["skull"], p["head"], p["chest"], p["breast"], p["neck"]
    k = p["slim"] * p["wide"]
    b.limb([(breast + chest @ vec(0, 0.0, 0.05), 0.225 * k, 0.168), (breast + chest @ vec(0, 0.004, 0.125), 0.232 * k, 0.165),
            (breast + chest @ vec(0, 0.008, 0.185), 0.165, 0.140), (neck + chest @ vec(0, 0.005, 0.02), 0.122, 0.118)], "copper", sides=16,
           side=chest[:, 0], tile=0.8, tones=[0.72, 0.95, 1.08, 1.15])
    for a in (-55, -20, 20, 55, 125, 160, 200, 235):
        r = math.radians(a - 90)
        b.ball(breast + chest @ vec(math.cos(r) * 0.226 * k, math.sin(r) * 0.166, 0.095), vec(0.014, 0.014, 0.014), "copper_edge", chest, sides=6, rows=4)
    b.ring(neck + chest @ vec(0, 0.005, 0.03), 0.128, 0.020, "copper_edge", chest, sides=16)
    center = skull + head @ vec(0, 0.010, 0.018)
    b.ball(center, vec(0.160, 0.168, 0.172), "copper", head, sides=18, rows=11, tile=0.8, tones=[0.75 + 0.40 * row / 11 for row in range(12)])
    for turned, size in ((0, 0.078), (82, 0.052), (-82, 0.052)):
        frame = head @ turn(UP, turned)
        window = center + frame @ vec(0, -0.150, 0.0)
        facing = frame @ turn(vec(1, 0, 0), 90)
        b.ball(window, vec(size, 0.022, size), "glass", frame, sides=14, rows=6)
        b.ring(window + frame @ vec(0, -0.006, 0), size, 0.014, "copper_edge", facing, sides=16)
    for x in (-0.026, 0.026):
        frame = head
        b.limb([(center + frame @ vec(x, -0.180, -0.072), 0.006, 0.006), (center + frame @ vec(x, -0.180, 0.072), 0.006, 0.006)], "copper_edge", sides=5, tile=0.4)
    b.limb([(center + head @ vec(0, 0.02, 0.160), 0.034, 0.034), (center + head @ vec(0, 0.02, 0.198), 0.028, 0.028)], "copper_edge", sides=9, side=head[:, 0], tile=0.4)
    drum = breast + chest @ vec(0, 0.245, 0.0)
    axis = chest @ vec(0, 0, 1)
    for x in (-0.085, 0.085):
        base = drum + chest @ vec(x, 0, 0)
        b.limb([(base - axis * 0.20, 0.066, 0.066), (base - axis * 0.185, 0.080, 0.080), (base + axis * 0.15, 0.080, 0.080), (base + axis * 0.195, 0.048, 0.048),
                (base + axis * 0.225, 0.022, 0.022)], "tank", sides=11, tile=1.2, side=chest[:, 0], tones=[0.8, 0.9, 1, 1.1, 1.1])
    b.limb([(drum + chest @ vec(0.085, 0, 0.225), 0.018, 0.018), (drum + chest @ vec(0.10, 0.02, 0.33), 0.018, 0.018), (center + head @ vec(0.07, 0.155, 0.10), 0.018, 0.018),
            (center + head @ vec(0.03, 0.150, 0.05), 0.018, 0.018)], "shirt_dark", sides=6, tile=0.3)
    belt(b, p, "belt", 0.0, 0.034, 0.06)
    for a in (-60, -25, 25, 60, 120, 180, 240):
        r = math.radians(a - 90)
        b.box(p["waist"] + p["hips"] @ vec(math.cos(r) * 0.200 * k, math.sin(r) * 0.168 * p["wide"], -0.005), (0.075, 0.050, 0.095), "metal", p["hips"] @ turn(UP, a))


def dress_lamplighter(b, look, p):
    skull, head, chest, breast, neck = p["skull"], p["head"], p["chest"], p["breast"], p["neck"]
    k = p["slim"] * p["wide"]
    b.limb([(p["waist"] + vec(0, 0, -0.02), 0.168 * k, 0.130), (p["waist"] * 0.4 + breast * 0.6, 0.184 * k, 0.140),
            (breast + chest @ vec(0, 0, 0.07), 0.206 * k, 0.145), (breast + chest @ vec(0, 0.012, 0.165), 0.190 * k, 0.122),
            (neck + chest @ vec(0, 0.005, -0.02), 0.098, 0.090)], "oilskin", sides=14, side=chest[:, 0], caps=(False, False),
           tones=[0.88, 0.98, 1.04, 1.12, 1.0])
    rings, tones = [], []
    for t, wide, deep, z in ((0.0, 0.092, 0.090, 0.250), (0.4, 0.185, 0.128, 0.205), (0.8, 0.250, 0.162, 0.110), (1.0, 0.262, 0.172, 0.050)):
        rings.append([breast + chest @ vec(math.cos(a) * wide * k, 0.010 + math.sin(a) * deep, z) for a in (math.tau * s / 18 for s in range(18))])
        tones.append(1.14 - 0.28 * t)
    b.loft(rings, "oilskin", 0.8, caps=(False, False), tones=tones)
    b.loft([[q * 0.97 + breast * 0.03 for q in reversed(ring)] for ring in rings], "oilskin_edge", 0.8, caps=(False, False), tones=[0.6] * 4)
    b.ring(neck + chest @ vec(0, -0.008, 0.005), 0.080, 0.028, "jacket", chest @ turn(vec(1, 0, 0), 12), tile=0.5)
    belt(b, p, "belt", 0.0, 0.024)
    tilt = head @ turn(vec(1, 0, 0), -7)
    crown = skull + head @ vec(0, 0.004, 0.050)
    rings, tones = [], []
    for radius, z, tone in ((0.080, 0.000, 0.55), (0.168, -0.040, 0.7), (0.174, -0.034, 1.0), (0.100, 0.018, 0.92), (0.092, 0.060, 1.05), (0.070, 0.098, 1.14), (0.024, 0.114, 1.1)):
        ring = []
        for s in range(16):
            a = math.tau * s / 16
            back = max(math.sin(a), 0) * (radius > 0.15)
            ring.append(crown + tilt @ vec(math.cos(a) * radius, math.sin(a) * radius * (1.08 + 0.38 * back), z - 0.050 * back))
        rings.append(ring)
        tones.append(tone)
    b.loft(rings, "oilskin", 0.7, caps=(False, True), tones=tones)
    root = breast + chest @ vec(-0.13, 0.170, -0.24)
    along = unit(chest @ vec(-0.05, 0.08, 1))
    b.limb([(root, 0.015, 0.015), (root + along * 0.98, 0.013, 0.013)], "wood", sides=6, tile=0.6)
    top = root + along * 0.98
    arm = top + chest @ vec(0, 0.13, 0.02)
    b.limb([(top, 0.010, 0.010), (arm, 0.009, 0.009)], "metal", sides=5, tile=0.4)
    lamp = arm + vec(0, 0, -0.105)
    b.box(lamp, (0.085, 0.085, 0.105), "copper_edge", chest, 0.8, tone=1.15)
    b.limb([(lamp + vec(0, 0, 0.050), 0.066, 0.066), (lamp + vec(0, 0, 0.092), 0.016, 0.016)], "metal", sides=8, tile=0.4)
    b.box(lamp + vec(0, 0, -0.060), (0.100, 0.100, 0.020), "metal", chest)
    b.box(p["waist"] + p["hips"] @ vec(0.175 * k, 0.03, -0.06), (0.07, 0.12, 0.13), "belt", p["hips"])


def dress_courier(b, look, p):
    skull, head, chest, breast, neck = p["skull"], p["head"], p["chest"], p["breast"], p["neck"]
    k = p["slim"] * p["wide"]
    b.limb([(p["waist"] + vec(0, 0, 0.035), 0.166 * k, 0.128), (p["waist"] * 0.4 + breast * 0.6, 0.184 * k, 0.138),
            (breast + chest @ vec(0, 0, 0.07), 0.204 * k, 0.142), (breast + chest @ vec(0, 0.012, 0.165), 0.186 * k, 0.118),
            (neck + chest @ vec(0, 0.005, -0.02), 0.092, 0.084)], "jacket", sides=14, side=chest[:, 0], caps=(False, False), tones=[0.82, 1, 1.05, 1.14, 1.0])
    b.ring(neck + chest @ vec(0, -0.010, 0.0), 0.076, 0.030, "sash", chest @ turn(vec(1, 0, 0), 14), tile=0.5)
    b.limb([(neck + chest @ vec(-0.05, 0.080, 0.0), 0.034, 0.014), (neck + chest @ vec(-0.09, 0.170, -0.10), 0.040, 0.010), (neck + chest @ vec(-0.10, 0.215, -0.25), 0.032, 0.008)],
           "sash", tile=0.5)
    belt(b, p, "sash", 0.015, 0.018, 0.075)
    rings, tones = [], []
    for z, w, front, back, tone in ((-0.050, 0.070, -0.035, 0.105, 0.7), (0.0, 0.082, 0.010, 0.112, 0.9), (0.045, 0.086, 0.082, 0.116, 1.0), (0.090, 0.077, 0.090, 0.104, 1.1),
                                    (0.128, 0.040, 0.046, 0.058, 1.2)):
        rings.append([skull + head @ vec(math.cos(a) * w, math.sin(a) * (back if math.sin(a) > 0 else front), z) for a in (math.tau * s / 14 for s in range(14))])
        tones.append(tone)
    b.loft(rings, "hair", 0.5, caps=(False, True), tones=tones)
    root = skull + head @ vec(0, 0.105, 0.055)
    swing = p["pose"].swing * 0.03
    b.limb([(root, 0.024, 0.024), (root + head @ vec(swing * 0.5, 0.060, 0.015), 0.036, 0.034), (root + head @ vec(swing, 0.090, -0.090), 0.032, 0.030),
            (root + head @ vec(swing * 1.6, 0.085, -0.200), 0.012, 0.012)], "hair", sides=7, tile=0.5)
    b.ring(skull + head @ vec(0, 0.006, 0.052), 0.090, 0.012, "belt", head, squash=1.18)
    for sign in (-1, 1):
        lens = skull + head @ vec(sign * 0.036, -0.100, 0.060)
        b.ball(lens, vec(0.026, 0.012, 0.024), "glass", head, sides=8, rows=5)
        b.ring(lens, 0.027, 0.009, "copper", head @ turn(vec(1, 0, 0), 84), sides=10)
    strap(b, p, "belt", (-0.13, -0.1, 0.17), (0.15, -0.1, -0.14), 0.024, 0.016)
    strap(b, p, "belt", (-0.13, 0.1, 0.17), (0.15, 0.1, -0.14), 0.024, 0.016)
    bag = p["waist"] + p["hips"] @ vec(0.215 * k, 0.055, -0.065)
    b.box(bag, (0.11, 0.25, 0.21), "canvas", p["hips"], 0.85)
    b.box(bag + p["hips"] @ vec(0.050, 0, 0.035), (0.035, 0.235, 0.135), "suit", p["hips"], 0.9)
    b.box(bag + p["hips"] @ vec(0.070, 0, -0.030), (0.015, 0.035, 0.040), "copper", p["hips"])
    tube = breast + chest @ vec(0.02, 0.170, 0.03)
    along = unit(chest @ vec(0.55, 0, 1))
    b.limb([(tube - along * 0.24, 0.042, 0.042), (tube + along * 0.24, 0.042, 0.042)], "hide", sides=9, side=chest[:, 1], tile=0.6)
    for end in (-0.24, 0.22):
        b.limb([(tube + along * end, 0.047, 0.047), (tube + along * (end + 0.025), 0.047, 0.047)], "copper", sides=9, side=chest[:, 1], tile=0.4)


MATERIALS = {
    "skin": ("#d09a76", "leather", 0.05),
    "coat": ("#5e5058", "cloth", 0.0),
    "trousers": ("#5d5663", "cloth", 0.0),
    "boots": ("#4a3226", "leather", 0.15),
    "belt": ("#5b3a26", "leather", 0.15),
    "canvas": ("#a9a48f", "canvas", 0.0),
    "blanket": ("#4f6660", "cloth", 0.0),
    "rope": ("#a58c62", "rope", 0.0),
    "hat": ("#b08d5c", "leather", 0.0),
    "scarf": ("#b04a34", "cloth", 0.0),
    "shirt": ("#8d8069", "cloth", 0.0),
    "shirt_dark": ("#54564f", "cloth", 0.0),
    "apron": ("#8e4f38", "leather", 0.08),
    "hair": ("#33241c", "leather", 0.0),
    "metal": ("#8b8279", "stone", 0.5),
    "wood": ("#9a7a55", "leather", 0.0),
    "poncho": ("#d2c08e", "cloth", 0.0),
    "poncho_edge": ("#2f6f6c", "cloth", 0.0),
    "cap": ("#5c6b52", "cloth", 0.0),
    "tank": ("#8a9a90", "paint", 0.2),
    "stock": ("#8a5a38", "leather", 0.10),
    "gun": ("#5a5d62", "stone", 0.55),
    "gun_plate": ("#a88a52", "stone", 0.45),
    "hood": ("#454358", "cloth", 0.0),
    "hide": ("#6e5138", "leather", 0.05),
    "plate": ("#a5543c", "paint", 0.2),
    "wraps": ("#a39276", "cloth", 0.0),
    "shell": ("#c04a34", "leather", 0.2),
    "suit": ("#8f7f5c", "canvas", 0.0),
    "copper": ("#a8653f", "stone", 0.6),
    "copper_edge": ("#5f8f80", "stone", 0.35),
    "glass": ("#2b3140", "paint", 0.6),
    "oilskin": ("#b98f3e", "leather", 0.25),
    "oilskin_edge": ("#7d5f2f", "leather", 0.15),
    "jacket": ("#2f6f6c", "cloth", 0.0),
    "sash": ("#b5523c", "cloth", 0.0),
}

ARMED = ("ready", 1, ready_pose), ("stalk", WALK, stalk_pose), ("shoot", SHOOT, shoot_pose), ("reload", RELOAD, reload_pose), ("hurt", HURT, hurt_pose), ("fall", FALL, fall_pose)
CLIPS = {
    "drifter": (("walk", WALK, walk_pose), ("fidget", FIDGET, fidget_pose), ("use", USE, use_pose), *ARMED,
                ("run", WALK, run_pose), ("charge", WALK, charge_pose)),
    "tinker": (("walk", WALK, walk_pose), ("fidget", FIDGET, fidget_pose), ("use", USE, use_pose)),
    "keeper": (("walk", WALK, walk_pose), ("fidget", FIDGET, fidget_pose), ("use", USE, use_pose)),
    "raider": (("fidget", FIDGET, fidget_pose), *ARMED),
    "diver": (("walk", WALK, walk_pose), ("fidget", FIDGET, fidget_pose), ("use", USE, use_pose), ("run", WALK, run_pose)),
    "lamplighter": (("walk", WALK, walk_pose), ("fidget", FIDGET, fidget_pose), ("use", USE, use_pose), ("run", WALK, run_pose)),
    "courier": (("walk", WALK, walk_pose), ("fidget", FIDGET, fidget_pose), ("use", USE, use_pose), ("run", WALK, run_pose)),
}

PEOPLE = {
    "drifter": {"fidget": "hat", "use": "reach", "lean": 5, "falls": 1, "lies": 0.19, "dress": dress_drifter,
                "look": {"top": "shirt", "sleeves": "coat", "trousers": "trousers", "boots": "boots", "hands": "skin", "sleeve": 1.12,
                         "skirt": {"hem": 0.36, "gap": 34, "material": "coat"}}},
    "tinker": {"fidget": "stretch", "use": "strike", "lean": 3, "slim": 0.88, "track": 0.07, "heavy": 0.85, "holds": "hammer",
               "dress": dress_tinker,
               "look": {"top": "shirt", "sleeves": "shirt", "trousers": "shirt_dark", "boots": "boots", "hands": "skin", "sleeve": 0.92,
                        "boot_size": 0.98}},
    "keeper": {"fidget": "watch", "use": "reach", "lean": 7, "wide": 1.10, "track": 0.10, "heavy": 1.35, "arms": 0.22, "dress": dress_keeper,
               "look": {"top": "shirt_dark", "sleeves": "poncho", "trousers": "trousers", "boots": "boots", "hands": "skin",
                        "trousers_width": 1.1, "boot_size": 1.15}},
    "raider": {"fidget": "guard", "lean": 9, "wide": 1.05, "track": 0.10, "heavy": 1.2, "falls": -1, "lies": 0.15, "dress": dress_raider,
               "look": {"top": "shirt_dark", "sleeves": "hide", "trousers": "shirt_dark", "boots": "boots", "hands": "wraps", "sleeve": 1.08,
                        "trousers_width": 1.12, "boot_size": 1.12, "skirt": {"hem": 0.66, "gap": 70, "material": "hide", "folds": 1.3, "flare": 0.03}}},
    "diver": {"fidget": "watch", "use": "reach", "lean": 6, "wide": 1.14, "track": 0.11, "heavy": 1.5, "arms": 0.20, "dress": dress_diver,
              "look": {"top": "suit", "sleeves": "suit", "trousers": "suit", "boots": "boots", "hands": "belt", "sleeve": 1.18,
                       "trousers_width": 1.2, "boot_size": 1.28}},
    "lamplighter": {"fidget": "hat", "use": "reach", "lean": 5, "slim": 0.95, "track": 0.075, "heavy": 0.95, "dress": dress_lamplighter,
                    "look": {"top": "oilskin", "sleeves": "oilskin", "trousers": "shirt_dark", "boots": "boots", "hands": "skin", "sleeve": 1.10,
                             "skirt": {"hem": 0.28, "gap": 14, "material": "oilskin", "folds": 0.8, "flare": 0.07}}},
    "courier": {"fidget": "stretch", "use": "reach", "lean": 7, "slim": 0.90, "track": 0.07, "heavy": 0.8, "arms": 0.32, "dress": dress_courier,
                "look": {"top": "jacket", "sleeves": "jacket", "trousers": "canvas", "boots": "boots", "hands": "wraps", "sleeve": 0.98,
                         "boot_size": 1.02}},
}


def bake(layers):
    table = {}
    for name, (tone, layer, shine) in MATERIALS.items():
        table[name] = pixel.material(f"person_{name}", tone, kind=pixel.ACTOR, layer=layers[layer], shine=shine, smooth=True)
    for name, body in PEOPLE.items():
        for clip, count, make in CLIPS[name]:
            made = bpy.data.objects.new(f"{name}_{clip}", bpy.data.meshes.new("empty"))
            bpy.context.scene.collection.objects.link(made)

            def pose(index, total, made=made, make=make, body=body):
                made.data = build(body, table, make(index, body)).data(made.name, table)

            pixel.frames(f"{name}_{clip}", made, count, pose)
            if clip == "fall":
                print(f"NOTE {name} lies between {min(v.co.z for v in made.data.vertices):.2f} and {max(v.co.z for v in made.data.vertices):.2f}")
            if clip == "fidget":
                print(f"NOTE {name}: {len(made.data.polygons)} faces, {max(v.co.z for v in made.data.vertices):.2f} units high")
