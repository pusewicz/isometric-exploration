import math

import bpy

import people
import pixel
from people import ANKLE, Pose, keys, turn, vec

FRAMES = 16
TALL = 2.3
DARK = 0.0


def loop(t, times=1, late=0.0):
    return math.sin(math.tau * (times * t + late))


def hat(b, at, frame):
    rings, tones = [], []
    for radius, z, tone in ((0.080, -0.010, 0.6), (0.150, -0.008, 0.8), (0.156, 0.002, 1.15), (0.092, 0.012, 0.35), (0.090, 0.045, 0.35), (0.090, 0.050, 0.85),
                            (0.090, 0.110, 0.95), (0.100, 0.180, 1.1), (0.094, 0.188, 1.3), (0.020, 0.180, 1.0)):
        curl = 0.018 if radius > 0.12 else 0.0
        rings.append([at + frame @ vec(math.cos(a) * radius, math.sin(a) * radius * 1.1, z + curl * math.cos(2 * a)) for a in (math.tau * k / 16 for k in range(16))])
        tones.append(tone)
    b.loft(rings, "ghost", tones=tones)


def dress(b, look, p):
    skull, head, chest, breast, neck = p["skull"], p["head"], p["chest"], p["breast"], p["neck"]
    pose, k = p["pose"], p["slim"] * p["wide"]
    b.limb([(p["waist"] + vec(0, 0, -0.02), 0.164 * k, 0.126), (p["waist"] * 0.4 + breast * 0.6, 0.182 * k, 0.138), (breast + chest @ vec(0, 0, 0.07), 0.204 * k, 0.143),
            (breast + chest @ vec(0, 0.012, 0.165), 0.190 * k, 0.120), (neck + chest @ vec(0, 0.005, -0.02), 0.092, 0.084)], "ghost", sides=14, side=chest[:, 0],
           caps=(False, False), tones=[0.85, 0.95, 1.0, 1.1, 1.2])
    for sign in (-1, 1):
        b.limb([(neck + chest @ vec(sign * 0.012, -0.098, -0.030), 0.010, 0.012), (neck + chest @ vec(sign * 0.070, -0.102, -0.030), 0.034, 0.014)], "ghost",
               sides=6, side=chest[:, 2], tones=[0.3, 0.3])
        b.ball(skull + head @ vec(sign * 0.030, -0.084, 0.012), vec(0.017, 0.016, 0.021 * (1 - 0.7 * pose.closed)), "ghost", head @ turn(vec(0, 1, 0), sign * 18 * pose.closed),
               sides=8, rows=5, tones=[DARK] * 6)
        b.limb([(skull + head @ vec(sign * x, y, z), size, size) for x, y, z, size in ((0.004, -0.108, -0.045, 0.011), (0.040, -0.104, -0.048, 0.012), (0.074, -0.082, -0.036, 0.008),
                                                                                    (0.088, -0.074, -0.014, 0.003))], "ghost", sides=5, tones=[1.5] * 4)
    b.ball(skull + head @ vec(0, -0.082, -0.070 - 0.012 * pose.mouth), vec(0.018 + 0.020 * pose.mouth, 0.016, 0.004 + 0.030 * pose.mouth), "ghost", head, sides=10, rows=5,
           tones=[DARK] * 6)
    hat(b, skull + head @ vec(0, 0.004, 0.088), head @ turn(vec(1, 0, 0), -5) @ turn(vec(0, 1, 0), pose.tip))
    if pose.cane:
        top, foot = pose.cane
        b.limb([(foot, 0.010, 0.010), (top, 0.012, 0.012)], "ghost", sides=6, tones=[0.7, 0.9])
        b.ball(top, vec(0.026, 0.026, 0.026), "ghost", sides=8, rows=5, tones=[1.5] * 6)


LOOK = {"top": "ghost", "sleeves": "ghost", "trousers": "ghost", "boots": "ghost", "hands": "ghost", "sleeve": 1.1,
        "skirt": {"hem": 0.50, "gap": 46, "material": "ghost", "folds": 1.5, "flare": 0.05}}
BODY = {"look": LOOK, "dress": dress}


def drift(t):
    pose = Pose()
    a, b = loop(t), loop(t, 1, 0.25)
    pose.pelvis = vec(0, 0.03, 0.965)
    pose.pelvis_lean = 10 + a
    pose.chest_lean = 13 + 2 * a
    pose.chest_turn = 4 * b
    pose.head_nod = -9 - a
    pose.feet = [(vec(-0.09, 0.30 + 0.03 * a, 0.19), -44.0, -5.0), (vec(0.09, 0.52 + 0.04 * b, 0.34 + 0.02 * a), -62.0, 5.0)]
    pose.trail = [vec(0, 0.22, 0), vec(0, 0.22, 0)]
    pose.hands = [vec(-0.30, 0.10 + 0.03 * b, 0.86), vec(0.25, -0.30, 1.04 + 0.015 * b)]
    grip = pose.hands[1] + vec(0.0, -0.06, 0.0)
    pose.cane = grip + vec(0, -0.03, 0.10), grip + vec(0.02, 0.30, -0.72)
    pose.mouth, pose.closed, pose.tip, pose.swing = 0.1, 0.0, 5, a
    return pose


def stand():
    pose = Pose()
    pose.pelvis = vec(0.015, 0, 0.972)
    pose.feet = [(vec(-0.13, -0.05, ANKLE), 0.0, -14.0), (vec(0.12, 0.05, ANKLE), 0.0, 12.0)]
    pose.cane = None
    return pose


def tell(t):
    pose = stand()
    a, b = loop(t), loop(t, 1, 0.25)
    pose.chest_lean = 5 + 4 * a
    pose.chest_turn = 10 * b
    pose.head_turn = 8 * a
    pose.head_nod = 4 * loop(t, 2)
    pose.hands = [vec(-0.30 - 0.05 * b, -0.34, 1.42 + 0.07 * a), vec(0.30, -0.24, 0.94)]
    pose.elbows = [vec(-0.8, 0.3, -0.7), vec(0.5, 0.9, 0)]
    top = pose.hands[1] + vec(0.0, -0.06, 0.02)
    pose.cane = top, vec(0.33, -0.34, 0.05)
    pose.mouth, pose.closed, pose.tip, pose.swing = 0.15 + 0.6 * abs(loop(t, 3)), 0.0, 6, 0.4 * a
    return pose


def laugh(t):
    pose = stand()
    a, shake = loop(t), loop(t, 4)
    pose.pelvis = pose.pelvis + vec(0, -0.05 - 0.03 * a, -0.03 + 0.012 * shake)
    pose.chest_lean = -13 - 11 * a + 3 * shake
    pose.head_nod = -14 - 7 * a + 5 * shake
    pose.head_turn = 6 * a
    slap = 0.5 + 0.5 * loop(t, 2)
    pose.hands = [vec(-0.07, -0.21 + 0.02 * shake, 1.13), keys([(0, vec(0.27, -0.20, 0.92)), (1, vec(0.42, -0.26, 1.40))], slap)]
    pose.elbows = [vec(-1, 0.1, -0.3), vec(1, 0.4, -0.4)]
    pose.mouth, pose.closed, pose.tip, pose.swing = 0.85 + 0.15 * shake, 1.0, 7 + 6 * shake, shake
    return pose


CLIPS = {"float": drift, "tell": tell, "laugh": laugh}


def make():
    table = {"ghost": pixel.material("ghost"), "skin": pixel.material("ghost")}
    for clip, pose in CLIPS.items():
        name = f"ghost_{clip}"
        made = bpy.data.objects.new(name, bpy.data.meshes.new("empty"))
        bpy.context.scene.collection.objects.link(made)

        def step(index, total, made=made, pose=pose, name=name):
            old = made.data
            made.data = people.build(BODY, table, pose(index / total)).data(name, table)
            bpy.data.meshes.remove(old)
            for loop_uv, corner in zip(made.data.uv_layers["UVMap"].data, made.data.loops):
                loop_uv.uv = (0.0, made.data.vertices[corner.vertex_index].co.z / TALL)

        pixel.frames(name, made, FRAMES, step)
        print(f"NOTE {name}: {len(made.data.polygons)} faces, {max(v.co.z for v in made.data.vertices):.2f} units high")
