import math

import bpy
import numpy as np

import pixel
from people import (ANKLE, CYCLE, FRONT, SCALE, STANCE, UP, WALK, Builder, Pose, belt, build, keys, smooth, stand_pose, strap, turn, unit, vec, walk_pose)

POSES = 24
STILTS = 0.50
WHEEL = 2.0 / math.pi
CART_POSES = 8
DOOR_WIDE, DOOR_TALL = 0.80, 1.72


def wave(index, turns=1, phase=0.0):
    return math.sin(math.tau * (turns * index / POSES + phase))


def loop(points, index):
    return keys([*points, (1.0, points[0][1])], index / POSES)


def turned_rings(center, frame, profile, sides=16, squash=1.1):
    return [[center + frame @ vec(math.cos(a) * radius, math.sin(a) * radius * squash, z) for a in (math.tau * s / sides for s in range(sides))]
            for radius, z, _ in profile]


def hat(b, center, frame, profile, name, squash=1.1):
    b.loft(turned_rings(center, frame, profile, squash=squash), name, 0.7, caps=(False, True), tones=[tone for _, _, tone in profile])


def rod(b, start, end, thick, name, sides=6, tile=0.6):
    b.limb([(start, thick, thick), (end, thick, thick)], name, sides=sides, tile=tile, side=vec(0.9, 0.3, 0.1))


def bodice(b, p, name, low=-0.02, grow=1.0):
    chest, breast, k = p["chest"], p["breast"], p["slim"] * p["wide"] * grow
    b.limb([(p["waist"] + vec(0, 0, low), 0.170 * k, 0.132 * grow), (p["waist"] * 0.4 + breast * 0.6, 0.185 * k, 0.141 * grow),
            (breast + chest @ vec(0, 0, 0.07), 0.206 * k, 0.146 * grow), (breast + chest @ vec(0, 0.012, 0.165), 0.190 * k, 0.122 * grow),
            (p["neck"] + chest @ vec(0, 0.005, -0.02), 0.096, 0.088)], name, sides=14, side=chest[:, 0], caps=(False, False),
           tones=[0.88, 0.98, 1.04, 1.12, 1.0])


def front_of(p, x, z, lift=0.0):
    k = p["slim"] * p["wide"]
    deep = (0.146 + lift) * math.sqrt(max(1 - (x / (0.206 * k + lift)) ** 2, 0.05))
    return p["breast"] + p["chest"] @ vec(x, -deep, z)


def palm_of(p, side):
    pose = p["pose"]
    return pose.hands[side]



def gesture(pose, index, rest=None):
    first, second = max(wave(index), 0) ** 0.7, max(wave(index, phase=0.5), 0) ** 0.7
    rest = rest or list(pose.hands)
    pose.hands = [rest[0] * (1 - first) + (rest[0] * vec(1, 0, 0) + vec(-0.02, -0.40, rest[0][2] + 0.36)) * first,
                  rest[1] * (1 - second) + (rest[1] * vec(1, 0, 0) + vec(0.02, -0.38, rest[1][2] + 0.32)) * second]
    pose.head_nod = 5 * wave(index, 2)
    pose.head_turn = 7 * wave(index, 1, 0.1)
    pose.chest_turn = 5 * wave(index)
    return pose


def breathe(pose, index):
    pose.chest_lean += 1.2 * wave(index)
    pose.head_turn = float(loop([(0, 0), (0.2, 24), (0.4, 24), (0.6, -20), (0.8, -20)], index))
    return pose


def peddler_walk(index, body):
    pose = walk_pose(index, body)
    bob = 0.012 * math.cos(2 * math.tau * index / WALK)
    pose.hands = [vec(-0.34, 0.05, 0.80 + bob), vec(0.34, 0.05, 0.80 + bob)]
    pose.elbows = [vec(-0.4, 1.0, 0), vec(0.4, 1.0, 0)]
    pose.chest_turn *= 0.4
    return pose


def peddler_fidget(index, body):
    return breathe(stand_pose(body), index)


def peddler_talk(index, body):
    return gesture(stand_pose(body), index)


def peddler_work(index, body):
    pose = stand_pose(body)
    up = float(loop([(0, 0), (0.2, 1), (0.8, 1)], index))
    look = float(loop([(0, 0), (0.25, 0), (0.5, 34), (0.75, -20)], index))
    frame = turn(UP, look)
    pose.hands = [pose.hands[0] * (1 - up) + frame @ vec(-0.05, -0.27, 1.60) * up, pose.hands[1] * (1 - up) + frame @ vec(0.05, -0.46, 1.62) * up]
    pose.elbows = [vec(-1, 0.1, -0.4), vec(1, 0.1, -0.4)]
    pose.head_turn, pose.chest_turn = look * 0.7, look * 0.5
    pose.glass = (up, look)
    return pose


def dress_peddler(b, look, p):
    pose, chest, breast, head, skull = p["pose"], p["chest"], p["breast"], p["head"], p["skull"]
    bodice(b, p, "jacket")
    belt(b, p, "belt", 0.0, 0.024, 0.055)
    b.box(front_of(p, 0, 0) * vec(1, 1, 0) + vec(0, -0.030, p["waist"][2]), (0.07, 0.02, 0.06), "brass")
    for x in (-0.062, 0.062):
        for row, z in enumerate((-0.12, -0.05, 0.02, 0.09)):
            if (x > 0) and row == 2:
                continue
            b.ball(front_of(p, x, z, 0.006), vec(0.017, 0.012, 0.017), "brass", chest, sides=7, rows=4)
    b.ring(p["neck"] + chest @ vec(0, -0.010, 0.005), 0.082, 0.032, "knit", chest @ turn(vec(1, 0, 0), 12), tile=0.5)
    for sign in (-1, 1):
        b.box(breast + chest @ vec(sign * 0.225 * p["wide"], 0.012, 0.165), (0.12, 0.13, 0.030), "brass", chest @ turn(vec(0, 1, 0), sign * 20))
    b.ball(skull + head @ vec(0, -0.050, -0.090), vec(0.074, 0.056, 0.062), "hair", head, sides=9, rows=5)
    for sign in (-1, 1):
        b.limb([(skull + head @ vec(0, -0.104, -0.050), 0.020, 0.016), (skull + head @ vec(sign * 0.060, -0.098, -0.052), 0.020, 0.014),
                (skull + head @ vec(sign * 0.115, -0.080, -0.022), 0.006, 0.006)], "hair", sides=6, tile=0.4)
    crown = skull + head @ vec(0, 0.004, 0.040)
    hat(b, crown, head @ turn(vec(1, 0, 0), -4), ((0.088, -0.010, 0.8), (0.090, 0.040, 1.0), (0.132, 0.072, 1.05), (0.128, 0.090, 1.12), (0.040, 0.104, 1.1)), "glove")
    b.ring(crown + head @ vec(0, 0, 0.014), 0.092, 0.018, "tailcoat", head, squash=1.1)
    b.limb([(crown + head @ vec(0, -0.088, 0.002), 0.078, 0.008), (crown + head @ vec(0, -0.160, -0.022), 0.052, 0.006)], "tailcoat", sides=8, tile=0.4)
    b.ball(crown + head @ vec(0, -0.112, 0.050), vec(0.020, 0.012, 0.022), "brass", head, sides=7, rows=4)
    pack = breast + chest @ vec(0, 0.20, 0.02)
    b.ring(pack, 0.150, 0.045, "hull_band", chest @ turn(vec(1, 0, 0), 90), sides=16, tile=0.6)
    b.ring(pack + chest @ vec(0, 0.030, 0), 0.075, 0.026, "rope", chest @ turn(vec(1, 0, 0), 90))
    up, turned = getattr(pose, "glass", (0.0, 0.0))
    ahead = turn(UP, turned) @ FRONT if up > 0.5 else chest @ vec(0.15, -0.2, -1)
    start = skull + head @ vec(-0.034, -0.105, 0.012) if up > 0.5 else p["waist"] + p["hips"] @ vec(-0.215, -0.02, 0.02)
    b.limb([(start, 0.020, 0.020), (start + ahead * 0.13, 0.020, 0.020), (start + ahead * 0.135, 0.028, 0.028), (start + ahead * 0.30, 0.031, 0.031)], "brass",
           sides=8, tile=0.4, tones=[0.9, 1, 1.1, 1.1])


def sit(pose, height=0.15):
    pose.pelvis = vec(0, 0.10, height)
    pose.pelvis_lean = -6
    pose.feet = [(vec(-0.17, -0.50, ANKLE), 0.0, -16.0), (vec(0.15, -0.42, ANKLE), 0.0, 14.0)]
    pose.knees = [vec(-0.30, -0.2, 1.0), vec(0.34, -0.2, 1.0)]
    pose.chest_lean = 8
    pose.hands = [vec(-0.24, -0.26, 0.50), vec(0.22, -0.24, 0.48)]
    pose.elbows = [vec(-0.7, 0.8, -0.2), vec(0.7, 0.8, -0.2)]
    return pose


def beggar_walk(index, body):
    pose = walk_pose(index, body)
    pose.hands[1] = vec(0.06, -0.24, 1.10)
    pose.elbows[1] = vec(0.7, 0.5, -0.5)
    pose.chest_turn *= 0.6
    return pose


def beggar_fidget(index, body):
    return breathe(sit(Pose()), index)


def beggar_work(index, body):
    pose = sit(Pose())
    out = float(loop([(0, 0), (0.25, 1), (0.75, 1)], index))
    pose.hands[1] = pose.hands[1] * (1 - out) + (vec(0.20, -0.62, 0.66) + vec(0, 0, 0.02 * wave(index, 4))) * out
    pose.head_nod = -14 * out
    pose.head_turn = 14 * wave(index)
    return pose


def beggar_talk(index, body):
    pose = sit(Pose())
    high = max(wave(index), 0)
    pose.hands[0] = vec(-0.24, -0.30, 0.52) + vec(-0.02, -0.12, 0.46) * high
    pose.hands[1] = pose.hands[1] + vec(0.02, -0.16, 0.22) * max(wave(index, 1, 0.5), 0)
    pose.head_nod = -10 + 5 * wave(index, 2)
    pose.chest_turn = 8 * wave(index)
    return pose


def beggar_sleep(index, body):
    pose = sit(Pose())
    pose.chest_lean = 20 + 2.0 * wave(index)
    pose.head_nod = 26 + 2.5 * wave(index, 1, -0.1)
    pose.head_turn = 12
    pose.hands = [vec(-0.14, -0.28, 0.40), vec(0.12, -0.27, 0.38)]
    return pose


def dress_beggar(b, look, p):
    pose, chest, breast, head, skull = p["pose"], p["chest"], p["breast"], p["head"], p["skull"]
    rings, tones = [], []
    for t, wide, deep, z in ((0.0, 0.090, 0.088, 0.255), (0.25, 0.180, 0.128, 0.205), (0.5, 0.262, 0.168, 0.110), (0.8, 0.282, 0.190, -0.06), (1.0, 0.292, 0.205, -0.235)):
        ring, tone = [], []
        for s in range(22):
            a = -math.pi / 2 + 0.24 * t + (math.tau - 0.48 * t) * s / 21
            fold = math.cos(a * 6 + 0.4)
            torn = 0.040 * math.sin(a * 9 + 1.0) * math.sin(a * 4) if t == 1.0 else 0.0
            ring.append(breast + chest @ vec(math.cos(a) * wide * (1 + 0.06 * fold * t), 0.012 + math.sin(a) * deep * (1 + 0.06 * fold * t), z + torn))
            tone.append((1.12 - 0.28 * t) * (1 + 0.15 * fold * t))
        rings.append(ring)
        tones.append(tone)
    b.loft(rings, "blanket", 0.8, closed=False, tones=tones)
    b.loft([[q * 0.97 + breast * 0.03 for q in reversed(ring)] for ring in rings], "blanket", 0.8, closed=False, tones=[[v * 0.5 for v in reversed(t)] for t in tones])
    b.ring(p["neck"] + chest @ vec(0, -0.005, 0.0), 0.090, 0.034, "canvas", chest, tile=0.4)
    for turned, z in ((30, 0.10), (-40, 0.02), (160, 0.05), (210, -0.05)):
        a = math.radians(turned - 90)
        b.box(breast + chest @ vec(math.cos(a) * 0.275, 0.012 + math.sin(a) * 0.180, z), (0.11, 0.012, 0.10), "scarf" if turned > 100 else "poncho_edge", chest @ turn(UP, turned), 0.95)
    beard = skull + head @ vec(0, -0.075, -0.075)
    b.limb([(beard, 0.066, 0.046), (beard + head @ vec(0, -0.035, -0.10), 0.062, 0.042), (beard + head @ vec(0.012, -0.035, -0.21), 0.034, 0.024),
            (beard + head @ vec(0.02, -0.020, -0.28), 0.008, 0.008)], "canvas", sides=8, tile=0.4, tones=[1.2, 1.15, 1.05, 0.95])
    rings, tones = [], []
    for z, w, front, back, tone in ((-0.090, 0.082, -0.020, 0.112, 0.85), (0.0, 0.086, 0.005, 0.116, 1.0), (0.055, 0.084, 0.086, 0.112, 1.1), (0.105, 0.064, 0.070, 0.090, 1.2), (0.132, 0.026, 0.030, 0.040, 1.2)):
        rings.append([skull + head @ vec(math.cos(a) * w, math.sin(a) * (back if math.sin(a) > 0 else front), z) for a in (math.tau * s / 14 for s in range(14))])
        tones.append(tone)
    b.loft(rings, "canvas", 0.5, caps=(False, True), tones=tones)
    band = skull + head @ vec(0, 0.006, 0.070)
    b.ring(band, 0.094, 0.014, "rope", head, squash=1.16)
    for s in range(9):
        a = math.tau * s / 9 + math.pi / 2
        root = band + head @ vec(math.cos(a) * 0.094, math.sin(a) * 0.110, 0.008)
        b.limb([(root, 0.024, 0.012), (root + head @ vec(math.cos(a) * 0.012, math.sin(a) * 0.012, 0.050), 0.028, 0.012),
                (root + head @ vec(math.cos(a) * 0.022, math.sin(a) * 0.022, 0.098), 0.006, 0.006)], "glass" if s % 2 else "glove", sides=6, side=head @ vec(-math.sin(a), math.cos(a), 0), tile=0.3)
    hand = palm_of(p, 0)
    b.limb([(hand + vec(-0.10, -0.035, 0.025), 0.026, 0.026), (hand + vec(0.11, -0.055, 0.055), 0.026, 0.026)], "paper", sides=8, tile=0.4, tones=[1.0, 1.1])
    b.box(hand + vec(0.0, -0.066, 0.018), (0.034, 0.018, 0.034), "knit")


def on_stilts(pose, tips):
    pose.tips = tips
    pose.feet = []
    for sign, tip in zip((-1, 1), tips):
        hip = pose.pelvis + vec(sign * 0.09, 0, -0.03)
        pose.feet.append((tip + unit(hip - tip) * (STILTS + ANKLE), 0.0, sign * 5.0))
    return pose


def tip_path(phase):
    phase %= 1.0
    travel = STANCE * CYCLE
    if phase < STANCE:
        return vec(0, travel * (phase / STANCE - 0.5), 0)
    t = (phase - STANCE) / (1 - STANCE)
    return vec(0, travel * (0.5 - smooth(t)), 0.13 * math.sin(math.pi * t))


def sounder_walk(index, body):
    pose = walk_pose(index, body)
    phase = index / WALK
    pose.pelvis = vec(-0.045 * math.sin(math.tau * phase), 0, 0.885 + STILTS - 0.012 * math.cos(2 * math.tau * phase))
    pose.hands = [hand + vec(0, 0, STILTS - 0.02) for hand in pose.hands]
    pose.hands[0] = vec(-0.36, -0.20, 1.10 + STILTS)
    pose.hands[1] = pose.hands[1] + vec(0.10, 0, 0.12)
    pose.elbows = [vec(-0.8, 0.6, 0), vec(0.8, 0.6, 0)]
    return on_stilts(pose, [tip_path(phase + offset) + vec(sign * 0.13, 0, 0) for sign, offset in ((-1, 0.0), (1, 0.5))])


def sounder_stand(index, body):
    pose = stand_pose(body)
    sway = wave(index)
    pose.pelvis = vec(0.014 * sway, 0, 0.90 + STILTS)
    pose.hands = [vec(-0.30, -0.30, 1.18 + STILTS), vec(0.33, -0.06, 0.86 + STILTS)]
    pose.elbows = [vec(-0.8, 0.5, -0.4), vec(0.6, 0.9, 0)]
    return on_stilts(pose, [vec(-0.17, 0.10, 0), vec(0.17, -0.10, 0)])


def sounder_fidget(index, body):
    return breathe(sounder_stand(index, body), index)


def sounder_talk(index, body):
    pose = sounder_stand(index, body)
    rise = max(wave(index), 0)
    pose.hands[1] = pose.hands[1] + vec(0.04, -0.34, 0.34) * rise
    pose.head_nod = 16 + 5 * wave(index, 2)
    pose.head_turn = 8 * wave(index)
    return pose


def sounder_work(index, body):
    pose = sounder_stand(index, body)
    draw = float(loop([(0, 0), (0.3, 0), (0.7, 1)], index))
    pose.hands[0] = vec(-0.12, -0.44, 1.02 + STILTS + 0.30 * draw)
    pose.hands[1] = vec(0.06, -0.42, 0.98 + STILTS + 0.26 * max(wave(index, 3), 0))
    pose.chest_lean += 12
    pose.head_nod = 26 - 14 * draw
    pose.line = 0.55 * draw
    return pose


def dress_sounder(b, look, p):
    pose, chest, breast, head, skull = p["pose"], p["chest"], p["breast"], p["head"], p["skull"]
    for side, (knee, ankle, _) in enumerate(p["legs"]):
        sign = -1 if side == 0 else 1
        tip = pose.tips[side]
        along = unit(ankle - tip)
        out = vec(sign * 0.066, 0.0, 0)
        b.limb([(tip, 0.036, 0.036), (tip + along * 0.07, 0.030, 0.030), (tip + along * 0.09, 0.023, 0.023), (ankle + out + along * 0.34, 0.021, 0.021)], "deck", sides=7, tile=0.8,
               tones=[0.55, 0.6, 1.0, 1.1])
        b.box(ankle - along * 0.105 + vec(0, -0.04, 0), (0.115, 0.21, 0.035), "deck", tone=0.85)
        for z in (0.12, 0.27):
            place = ankle + (knee - ankle) * z / 0.45
            b.ring(place + out * 0.4, 0.072, 0.012, "belt", np.eye(3), sides=9)
        b.ring(tip + along * 0.24, 0.026, 0.010, "knit", np.eye(3), sides=8)
        b.ring(tip + along * 0.36, 0.026, 0.010, "glove", np.eye(3), sides=8)
    rings, tones = [], []
    for t, wide, deep, z in ((0.0, 0.092, 0.092, 0.250), (0.5, 0.200, 0.140, 0.190), (1.0, 0.232, 0.166, 0.085)):
        rings.append([breast + chest @ vec(math.cos(a) * wide * p["slim"], 0.012 + math.sin(a) * deep, z) for a in (math.tau * s / 16 for s in range(16))])
        tones.append(1.1 - 0.2 * t)
    b.loft(rings, "hull", 0.8, caps=(False, False), tones=tones)
    b.loft([[q * 0.97 + breast * 0.03 for q in reversed(ring)] for ring in rings], "hull", 0.8, caps=(False, False), tones=[0.6] * 3)
    belt(b, p, "belt", 0.0, 0.020)
    b.box(p["waist"] + p["hips"] @ vec(0.180, 0.0, -0.05), (0.06, 0.15, 0.19), "paper", p["hips"], 0.95)
    b.box(p["waist"] + p["hips"] @ vec(0.215, 0.0, -0.05), (0.012, 0.16, 0.20), "belt", p["hips"], 0.95)
    crown = skull + head @ vec(0, 0.008, 0.030)
    hat(b, crown, head @ turn(vec(1, 0, 0), -10), ((0.092, 0.000, 0.75), (0.098, 0.032, 1.0), (0.088, 0.062, 1.0), (0.074, 0.120, 1.1), (0.030, 0.165, 1.15)), "knit")
    b.ball(crown + head @ vec(0, 0.030, 0.180), vec(0.032, 0.032, 0.030), "glove", head, sides=8, rows=5)
    b.ball(skull + head @ vec(0, -0.055, -0.100), vec(0.046, 0.038, 0.040), "hair", head, sides=8, rows=4)
    hand = pose.hands[0] + vec(0, -0.045, -0.02)
    lift = getattr(pose, "line", 0.0)
    end = vec(hand[0], hand[1], 0.10 + lift)
    rod(b, hand + vec(0, 0, 0.05), end, 0.008, "rope", sides=5, tile=0.3)
    b.limb([(end + vec(0, 0, 0.05), 0.012, 0.012), (end, 0.030, 0.030), (end - vec(0, 0, 0.09), 0.036, 0.036)], "metal", sides=8, tile=0.3)
    for number in range(4):
        mark = end[2] + 0.22 + number * 0.24
        if mark < hand[2] - 0.05:
            b.box(vec(hand[0] + 0.028, hand[1], mark), (0.055, 0.010, 0.040), "knit" if number % 2 else "glove")
    b.ring(hand + vec(0, 0.01, -0.07), 0.080, 0.022, "rope", turn(vec(1, 0, 0), 90), sides=12)


def doorman_walk(index, body):
    pose = walk_pose(index, body)
    pose.hands = [vec(-0.30, 0.02, 1.36), vec(0.30, 0.02, 1.36)]
    pose.elbows = [vec(-0.6, -0.8, -0.6), vec(0.6, -0.8, -0.6)]
    pose.chest_turn *= 0.35
    pose.door = None
    return pose


def doorman_stand(index, body, opened=0.0):
    pose = stand_pose(body)
    pose.chest_lean = 0
    pose.hands[1] = vec(0.34, -0.09, 0.95)
    pose.elbows[1] = vec(0.6, 0.8, -0.4)
    pose.door = opened
    pose.beat = index
    return pose


def doorman_fidget(index, body):
    pose = doorman_stand(index, body)
    pose.head_turn = float(loop([(0, 0), (0.2, -26), (0.4, -26), (0.6, 30), (0.8, 30)], index))
    pose.hands[0] = vec(-0.10, 0.16, 0.98)
    return pose


def doorman_talk(index, body):
    pose = doorman_stand(index, body)
    out = max(wave(index), 0)
    pose.hands[0] = pose.hands[0] * (1 - out) + vec(-0.30, -0.40, 1.16) * out
    pose.head_nod = 6 * wave(index, 2)
    pose.head_turn = 6 * wave(index)
    pose.chest_lean = 5 * max(wave(index, 1, 0.5), 0)
    return pose


def doorman_work(index, body):
    pose = doorman_stand(index, body)
    near = float(loop([(0, 0), (0.25, 1), (0.8, 1)], index))
    knock = max(wave(index, 4), 0) * (0.3 < index / POSES < 0.62)
    pose.chest_turn = 48 * near
    pose.head_turn = 34 * near
    pose.pelvis_turn = 22 * near
    pose.hands[0] = pose.hands[0] * (1 - near) + vec(0.40, -0.26 + 0.10 * (1 - knock), 1.34) * near
    pose.elbows[0] = vec(-0.6, -0.5, -0.6)
    return pose


def doorman_open(index, body):
    pose = doorman_stand(index, body, 104.0 + 5 * wave(index))
    pose.hands[1] = vec(0.32, -0.30, 0.98)
    pose.hands[0] = vec(-0.24, -0.16, 1.04)
    pose.chest_turn, pose.head_turn = 14, 26
    return pose


def leaf(b, corner, frame):
    middle = corner + frame @ vec(DOOR_WIDE / 2, 0, DOOR_TALL / 2)
    b.box(middle, (DOOR_WIDE, 0.045, DOOR_TALL), "door", frame, 0.985, tile=1.2)
    for face in (-1, 1):
        for low, tall in ((0.12, 0.58), (0.80, 0.80)):
            for left in (0.10, 0.44):
                b.box(corner + frame @ vec(left + 0.13, face * 0.026, low + tall / 2), (0.26, 0.016, tall), "door", frame, 0.92, tile=0.8, tone=0.72)
        b.ball(corner + frame @ vec(0.08, face * 0.060, 0.80), vec(0.032, 0.034, 0.032), "brass", frame, sides=9, rows=6)
        b.box(corner + frame @ vec(0.08, face * 0.028, 0.80), (0.055, 0.012, 0.14), "brass", frame)
    b.ring(corner + frame @ vec(DOOR_WIDE / 2, -0.045, 1.30), 0.050, 0.013, "brass", frame @ turn(vec(1, 0, 0), 78), sides=12)


def jambs(b, corner, frame):
    for x in (-0.045, DOOR_WIDE + 0.045):
        b.box(corner + frame @ vec(x, 0, DOOR_TALL / 2 + 0.02), (0.085, 0.105, DOOR_TALL + 0.05), "deck", frame, 0.96, tile=0.9)
    b.box(corner + frame @ vec(DOOR_WIDE / 2, 0, DOOR_TALL + 0.055), (DOOR_WIDE + 0.24, 0.125, 0.085), "deck", frame, 0.96, tile=0.9)
    b.box(corner + frame @ vec(DOOR_WIDE / 2, 0, -0.005), (DOOR_WIDE + 0.17, 0.125, 0.035), "deck", frame, 0.96, tile=0.9, tone=0.8)


def sea_behind(b, corner, frame, beat):
    for face in (-1, 1):
        def at(x, z, out=0.0):
            return corner + frame @ vec(x, face * (0.012 + out), z)

        def quad(points, name, tone):
            points = points if face < 0 else points[::-1]
            b.add(points, [(0, 1, 2, 3)], [[(0.1, 0.1), (0.4, 0.1), (0.4, 0.4), (0.1, 0.4)]], name, [tone] * 4)

        columns = 8
        level = [0.88 + 0.018 * math.sin(math.tau * (beat / POSES + c / columns * 1.5)) for c in range(columns + 1)]
        for c in range(columns):
            left, right = DOOR_WIDE * c / columns, DOOR_WIDE * (c + 1) / columns
            quad([at(left, 0.02), at(right, 0.02), at(right, level[c + 1]), at(left, level[c])], "sea", 1.0)
            quad([at(left, level[c]), at(right, level[c + 1]), at(right, DOOR_TALL), at(left, DOOR_TALL)], "sea", 0.42)
        for row, low in enumerate((0.16, 0.34, 0.50, 0.64, 0.76)):
            shift = 0.05 * math.sin(math.tau * (beat / POSES + row * 0.37))
            wide = 0.30 - 0.035 * row
            for middle in (0.24, 0.58):
                x = min(max(middle + shift + 0.05 * (row % 2), wide / 2 + 0.02), DOOR_WIDE - wide / 2 - 0.02)
                quad([at(x - wide / 2, low, 0.004), at(x + wide / 2, low, 0.004), at(x + wide / 3, low + 0.022, 0.004), at(x - wide / 3, low + 0.022, 0.004)], "sea", 1.9)
        blink = 1.0 if beat % 12 < 8 else 0.4
        lamp = at(0.60, 1.10, 0.010)
        b.ball(lamp, vec(0.034, 0.008, 0.034) * blink, "beacon", frame, sides=8, rows=4)
        for row in range(4):
            x = 0.60 + 0.012 * math.sin(math.tau * (beat / POSES * 2 + row * 0.3))
            wide, low = 0.024 * blink, 0.80 - row * 0.07
            quad([at(x - wide, low, 0.008), at(x + wide, low, 0.008), at(x + wide * 0.75, low + 0.016, 0.008), at(x - wide * 0.75, low + 0.016, 0.008)], "beacon", 0.8)
        swing = 0.16 * math.sin(math.tau * beat / POSES * 2)
        stations = []
        for step in range(7):
            t = step / 6
            stations.append((at(0.27 + swing * t * t, 0.70 + 0.48 * t, 0.012), 0.040 - 0.012 * t, 0.008))
        b.limb(stations, "glove", sides=6, side=frame[:, 0], tile=0.4, tones=[0.5, 0.6, 0.7, 0.8, 0.9, 0.95, 1.0])
        top = at(0.27 + swing, 1.18, 0.012)
        for finger in (-0.052, -0.018, 0.018, 0.052):
            tip = top + frame @ vec(finger * 1.6 + swing * 0.35, 0, 0.12 - abs(finger) * 0.5)
            b.limb([(top + frame @ vec(finger * 0.5, 0, 0), 0.012, 0.007), (tip, 0.008, 0.006)], "glove", sides=5, side=frame[:, 0], tile=0.3)


def dress_doorman(b, look, p):
    pose, chest, breast, head, skull = p["pose"], p["chest"], p["breast"], p["head"], p["skull"]
    bodice(b, p, "tailcoat")
    b.limb([(front_of(p, 0, 0.18, 0.004), 0.045, 0.012), (front_of(p, 0, 0.05, 0.008), 0.042, 0.012), (front_of(p, 0, -0.10, 0.008), 0.012, 0.010)], "glove", sides=6, tile=0.4)
    for sign in (-1, 1):
        knot = front_of(p, 0, 0.185, 0.020)
        b.limb([(knot, 0.012, 0.010), (knot + chest @ vec(sign * 0.055, 0, 0), 0.028, 0.010)], "knit", sides=6, side=chest[:, 2], tile=0.3)
        for z in (-0.02, -0.09):
            b.ball(front_of(p, sign * 0.07, z, 0.004), vec(0.013, 0.010, 0.013), "brass", chest, sides=6, rows=4)
        tail = p["waist"] + p["hips"] @ vec(sign * 0.075, 0.125, 0.0)
        b.limb([(tail, 0.070, 0.018), (tail + vec(0, 0.05 + 0.02 * pose.swing * sign, -0.22), 0.066, 0.012), (tail + vec(0, 0.08 + 0.04 * pose.swing * sign, -0.44), 0.026, 0.008)], "tailcoat", sides=7, tile=0.6)
    crown = skull + head @ vec(0, 0.004, 0.058)
    hat(b, crown, head, ((0.080, -0.004, 0.6), (0.135, -0.006, 0.8), (0.140, 0.006, 1.1), (0.092, 0.012, 0.9), (0.092, 0.050, 1.05), (0.078, 0.092, 1.15), (0.034, 0.115, 1.2)), "tailcoat")
    b.ring(crown + head @ vec(0, 0, 0.024), 0.092, 0.012, "knit", head, squash=1.1)
    for sign in (-1, 1):
        b.limb([(skull + head @ vec(0, -0.104, -0.048), 0.012, 0.010), (skull + head @ vec(sign * 0.055, -0.096, -0.058), 0.010, 0.008)], "hair", sides=5, tile=0.3)
    if pose.door is None:
        frame = chest @ turn(vec(1, 0, 0), 6)
        corner = breast + chest @ vec(0, 0.215, 0) - frame @ vec(DOOR_WIDE / 2, 0, DOOR_TALL * 0.60)
        jambs(b, corner, frame)
        leaf(b, corner, frame)
        for sign in (-1, 1):
            strap(b, p, "belt", (sign * 0.120, -0.1, 0.17), (sign * 0.130, -0.1, -0.06), lift=0.026)
        return
    corner, frame = vec(0.42, -0.02, 0.03), np.eye(3)
    jambs(b, corner, frame)
    if pose.door > 0:
        hinge = corner + vec(DOOR_WIDE, 0, 0)
        swung = turn(UP, pose.door)
        leaf(b, hinge - swung @ vec(DOOR_WIDE, 0, 0), swung)
        sea_behind(b, corner, frame, pose.beat)
    else:
        leaf(b, corner, frame)


CLIPS = {
    "peddler": (("walk", peddler_walk), ("fidget", peddler_fidget), ("work", peddler_work), ("talk", peddler_talk)),
    "beggar": (("walk", beggar_walk), ("fidget", beggar_fidget), ("work", beggar_work), ("talk", beggar_talk), ("sleep", beggar_sleep)),
    "sounder": (("walk", sounder_walk), ("fidget", sounder_fidget), ("work", sounder_work), ("talk", sounder_talk)),
    "doorman": (("walk", doorman_walk), ("fidget", doorman_fidget), ("work", doorman_work), ("talk", doorman_talk), ("open", doorman_open)),
}

STRANGERS = {
    "peddler": {"lean": 11, "wide": 1.12, "track": 0.10, "heavy": 1.3, "dress": dress_peddler,
                "look": {"top": "shirt", "sleeves": "jacket", "trousers": "canvas", "boots": "boots", "hands": "skin", "sleeve": 1.12, "boot_size": 1.12,
                         "skirt": {"hem": 0.52, "gap": 40, "material": "jacket", "flare": 0.06}}},
    "beggar": {"lean": 13, "slim": 0.92, "track": 0.09, "heavy": 1.2, "arms": 0.16, "dress": dress_beggar,
               "look": {"top": "shirt_dark", "sleeves": "shirt_dark", "trousers": "suit", "boots": "wraps", "hands": "skin", "sleeve": 1.05}},
    "sounder": {"lean": 3, "slim": 0.84, "track": 0.10, "heavy": 1.0, "dress": dress_sounder,
                "look": {"top": "glove", "sleeves": "glove", "trousers": "shirt_dark", "boots": "boots", "hands": "skin", "sleeve": 0.95, "boot_size": 0.95}},
    "doorman": {"lean": 4, "slim": 0.94, "track": 0.075, "heavy": 0.8, "dress": dress_doorman,
                "look": {"top": "tailcoat", "sleeves": "tailcoat", "trousers": "tailcoat", "boots": "belt", "hands": "glove", "sleeve": 1.0, "boot_size": 0.98}},
}


def hull(b):
    stations = ((-0.86, 0.03, 0.74, 1.22), (-0.62, 0.20, 0.62, 1.10), (-0.25, 0.37, 0.54, 1.00), (0.20, 0.43, 0.52, 0.96), (0.65, 0.40, 0.55, 0.98), (1.02, 0.31, 0.62, 1.04))
    sections = []
    for y, half, low, high in stations:
        profile = ((-1.0, 1.0), (-0.97, 0.72), (-0.84, 0.44), (-0.58, 0.18), (0.0, 0.0), (0.58, 0.18), (0.84, 0.44), (0.97, 0.72), (1.0, 1.0))
        sections.append([vec(x * half, y, low + (high - low) * z) for x, z in profile])
    tones = [[1.15, 0.92, 1.0, 0.85, 0.7, 0.85, 1.0, 0.92, 1.15]] * len(sections)
    b.loft([list(reversed(ring)) for ring in sections], "hull", 0.9, closed=False, tones=tones)
    b.loft([[q * vec(0.93, 1, 1) + vec(0, 0, 0.03) for q in ring] for ring in sections], "deck", 0.9, closed=False, tones=[[0.75] * 9] * len(sections))
    stern = sections[-1]
    b.add([*stern, np.mean(stern, 0)], [(k, k + 1, 9) for k in range(8)] + [(8, 0, 9)], [[(0.1, 0.1), (0.3, 0.1), (0.2, 0.3)]] * 9, "hull_band", [1.0] * 10)
    b.add([*(q - vec(0, 0.03, 0) for q in stern), np.mean(stern, 0) - vec(0, 0.03, 0)], [(k + 1, k, 9) for k in range(8)] + [(0, 8, 9)],
          [[(0.1, 0.1), (0.3, 0.1), (0.2, 0.3)]] * 9, "deck", [0.7] * 10)
    for sign in (0, 8):
        b.limb([(ring[sign] + vec(0, 0, 0.005), 0.030, 0.022) for ring in sections], "hull_band", sides=6, tile=0.6)
    b.limb([(ring[4] - vec(0, 0, 0.02), 0.026, 0.035) for ring in sections], "hull_band", sides=6, tile=0.6, tones=[0.9] * 6)
    rod(b, vec(0, -0.87, 0.70), vec(0, -0.90, 1.32), 0.032, "hull_band")


def wheel(b, side, angle):
    center = vec(side * 0.60, 0.12, WHEEL)
    flat = turn(vec(0, 1, 0), 90)
    b.ring(center, WHEEL - 0.045, 0.045, "deck", flat, sides=24, tile=0.5)
    b.ring(center, WHEEL - 0.012, 0.016, "metal", flat, sides=24, tile=0.5)
    b.limb([(center - vec(0.075, 0, 0), 0.085, 0.085), (center + vec(0.075, 0, 0), 0.085, 0.085)], "deck", sides=10, side=vec(0, 1, 0), tile=0.4)
    b.limb([(center - vec(0.095, 0, 0), 0.045, 0.045), (center + vec(0.095, 0, 0), 0.045, 0.045)], "metal", sides=8, side=vec(0, 1, 0), tile=0.4)
    for spoke in range(4):
        a = angle + math.tau * spoke / 4
        out = vec(0, -math.sin(a), math.cos(a))
        b.limb([(center + out * 0.07, 0.036, 0.026), (center + out * (WHEEL - 0.06), 0.028, 0.022)], "hull_band", sides=6, side=vec(1, 0, 0), tile=0.5)


def cart(index):
    b = Builder(TABLE)
    hull(b)
    angle = math.tau / 2 * index / CART_POSES
    for side in (-1, 1):
        wheel(b, side, angle)
        rod(b, vec(side * 0.30, 0.12, WHEEL), vec(side * 0.60, 0.12, WHEEL), 0.040, "metal")
        b.box(vec(side * 0.33, 0.12, 0.60), (0.09, 0.34, 0.10), "deck", tone=0.8)
        b.limb([(vec(side * 0.34, 0.35, 0.86), 0.028, 0.034), (vec(side * 0.42, -0.55, 0.90), 0.026, 0.030), (vec(side * 0.405, -1.02, 0.945), 0.022, 0.022)], "deck", sides=6, tile=0.8)
    rod(b, vec(-0.42, -0.50, 0.88), vec(-0.42, -0.52, 0.16), 0.024, "deck")
    crates = ((vec(-0.14, 0.72, 0.98), (0.34, 0.40, 0.34), 8), (vec(0.17, 0.66, 0.92), (0.24, 0.36, 0.26), -6), (vec(-0.02, 0.74, 1.24), (0.32, 0.30, 0.20), -14))
    for place, size, turned in crates:
        frame = turn(UP, turned)
        b.box(place, size, "deck", frame, 0.97, tile=0.7)
        for z in (-0.32, 0.32):
            b.box(place + vec(0, 0, z * size[2]), (size[0] + 0.02, size[1] + 0.02, 0.035), "wood", frame, 0.97, tone=0.8)
    b.ball(vec(0.04, 0.22, 0.98), vec(0.30, 0.26, 0.20), "canvas", sides=12, rows=6)
    b.ball(vec(-0.17, -0.06, 0.99), vec(0.16, 0.18, 0.14), "blanket", sides=10, rows=6)
    for x, y, lean in ((-0.27, 0.36, -7), (0.27, 0.42, 6), (0.20, 0.50, 11)):
        along = turn(vec(0, 1, 0), lean) @ turn(vec(1, 0, 0), -9) @ UP
        root = vec(x, y, 0.72)
        rod(b, root, root + along * 1.20, 0.022, "deck", tile=0.8)
        b.limb([(root + along * 1.18, 0.024, 0.016), (root + along * 1.32, 0.070, 0.014), (root + along * 1.62, 0.076, 0.012), (root + along * 1.70, 0.050, 0.010)], "hull_band" if x < 0 else "glove", sides=6, side=vec(1, 0, 0), tile=0.6)
    anchor = vec(0.445, 0.62, 0.90)
    rod(b, anchor + vec(0, 0, 0.20), anchor - vec(0, 0, 0.26), 0.022, "gun")
    b.limb([(anchor + vec(0, -0.19, -0.11), 0.010, 0.010), (anchor + vec(0, -0.12, -0.24), 0.024, 0.024), (anchor + vec(0, 0, -0.29), 0.028, 0.028), (anchor + vec(0, 0.12, -0.24), 0.024, 0.024), (anchor + vec(0, 0.19, -0.11), 0.010, 0.010)], "gun", sides=6, side=vec(1, 0, 0), tile=0.5)
    b.ring(anchor + vec(0, 0, 0.24), 0.045, 0.012, "gun", turn(vec(0, 1, 0), 90), sides=10)
    rod(b, anchor + vec(0, -0.11, 0.14), anchor + vec(0, 0.11, 0.14), 0.016, "gun")
    b.ring(vec(-0.44, 0.60, 0.86), 0.155, 0.045, "knit", turn(vec(0, 1, 0), 90), sides=16)
    mast = vec(0.0, -0.44, 0.62)
    rod(b, mast, mast + vec(0, 0, 1.22), 0.024, "deck")
    rod(b, mast + vec(0, 0, 1.18), mast + vec(0, -0.26, 1.24), 0.014, "metal")
    lamp = mast + vec(0, -0.25, 1.09)
    b.box(lamp, (0.10, 0.10, 0.13), "beacon", None, 0.85)
    b.limb([(lamp + vec(0, 0, 0.06), 0.078, 0.078), (lamp + vec(0, 0, 0.12), 0.018, 0.018)], "brass", sides=8, tile=0.4)
    b.box(lamp - vec(0, 0, 0.075), (0.12, 0.12, 0.025), "brass")
    line = [mast + vec(0, 0.02, 1.10), vec(0.02, -0.02, 1.50), vec(-0.24, 0.34, 1.62)]
    for start, end in zip(line, line[1:]):
        rod(b, start, end, 0.007, "rope", sides=4)
    for t, name in ((0.25, "knit"), (0.5, "glove"), (0.75, "poncho_edge")):
        place = line[0] * (1 - t) + line[1] * t
        b.limb([(place, 0.045, 0.004), (place - vec(0, 0, 0.13), 0.006, 0.004)], name, sides=4, side=vec(0, 1, 0), tile=0.3)
    b.points = [tuple(np.asarray(point) / SCALE) for point in b.points]
    return b


TABLE = {}


def bake(name, count, make):
    made = bpy.data.objects.new(name, bpy.data.meshes.new("empty"))
    bpy.context.scene.collection.objects.link(made)

    def pose(index, total):
        old = made.data
        made.data = make(index).data(name, TABLE)
        bpy.data.meshes.remove(old)

    pixel.frames(name, made, count, pose)
    print(f"NOTE {name}: {len(made.data.polygons)} faces, {max(v.co.z for v in made.data.vertices):.2f} units high")


def make():
    TABLE.update({name.removeprefix("person_"): pixel.material(name) for name in pixel.LOOKS if name.startswith("person_")})
    for name, body in STRANGERS.items():
        for clip, pose in CLIPS[name]:
            bake(f"{name}_{clip}", POSES, lambda index, body=body, pose=pose: build(body, TABLE, pose(index, body)))
    bake("peddler_cart", CART_POSES, cart)
