import math
import os
import random

import bpy
from mathutils import Euler, Matrix, Vector, noise

import pixel
from parts import (barrel, box, bucket, circle, cloth_edge, coil, corrugated, cover, crate, crust, cylinder, dented, drum, even, finish, gear, ground, group,
                   jar, lashing, lathe, loft, material, mats, ring, rivets, round_uv, sack, soften, tube, twisted)

EAST_COLUMNS, NORTH_ROWS, SOUTH_ROWS = 15, 16, 24
COLUMNS = 48 + EAST_COLUMNS
MIDDLE_COLUMN = 24
ROWS = NORTH_ROWS + 64 + SOUTH_ROWS
MIDDLE_ROW = NORTH_ROWS + 32
ROW_DEPTH = 0.8660254
GROUND_KIND, CUTOUT_KIND, FLAME_KIND, EMBER_KIND, LAMP_KIND, PAINT_KIND, METAL_KIND = 8, 9, 10, 11, 12, 13, 14
ACTOR_ROOM = 0.30

SHOP = (-5.5, -5.5)
SHOP_SIZE = (10.0, 8.0)
SHOP_TURN = 30.0
WALL = 2.75
BELL = (9.0, -8.6)
BRAZIER = (1.6, 3.2)
PUMP = (9.6, 3.6)
BENCH = (-11.6, 5.0)
POND = (8.3, -1.6)
POND_SIZE = (2.3, 1.8)
POND_FLOOR = -0.6
POND_BANK = 0.45
POND_SLOPE = 1.75
POND_ROOM = 0.30
MIST = ((-9.0, -15.5, 8.0), (13.5, 5.5, 5.0), (6.0, 16.0, 6.5), (-15.5, 9.0, 5.5), (16.0, -11.0, 6.0), (2.0, -34.0, 9.0), (13.0, -40.0, 8.0), (-10.0, -40.0, 8.0))

HAND = (3.0, -29.5)
HAND_ROOM = 1.7
SOCKET = (10.2, -28.6)
NORTH_WAY = [(4.6, -13.0), (2.2, -18.0), (3.0, -27.0)]
DRAG_WAY = [SOCKET, (15.0, -27.4), (24.0, -29.0), (36.0, -28.0)]

YARD = (-3.0, 31.0)
YARD_SIZE = (24.0, 18.0)
YARD_TURN = SHOP_TURN
YARD_HAUNTS = ((-1.8, -1.6), (2.6, -1.2), (-6.4, 0.8), (7.4, 0.2), (-2.2, 4.4), (3.6, 3.8), (-7.6, 5.4), (6.8, -5.4), (-0.4, -5.6), (8.2, 5.2))

BUNKER = (34.0, -8.0)
BUNKER_TURN = SHOP_TURN - 90
BUNKER_SCALE = 1.3
BUNKER_SIZE = (12.4, 6.6)
RANGE_EAST, RANGE_NORTH, RANGE_SOUTH = 50.2, -60.0, 66.0
BUTTRESS = 7.4
RANGE_CORNERS = ((-8.1, 4.2), (-7.0, 3.4), (-6.0, -0.9), (6.0, -0.9), (7.0, -0.7))
RANGE_NORTH_FOOT = ((28.0, -80.0), (26.5, -58.0), (28.5, -48.0), (25.8, -38.0), (28.2, -28.0), (25.6, -20.0))
RANGE_SOUTH_FOOT = ((40.0, 3.5), (40.2, 9.0), (39.0, 15.5), (37.0, 23.0), (34.4, 31.0), (35.4, 40.0), (33.4, 50.0), (34.0, 80.0))

ENTRIES = ((-21.0, 6.0), (21.0, -10.0), (-20.0, -14.0), (19.0, 21.0), (-21.0, 24.0))
TALL, LOW, WATER, INDOOR, OPEN = "#x~o."
CLOSED = TALL + LOW + WATER
blocked = []
barriers = []
indoor = []


def block_circle(x, z, radius, low=False):
    blocked.append((lambda px, pz: math.hypot(px - x, pz - z) < radius + ACTOR_ROOM, LOW if low else TALL))


def block_box(x, z, wide, deep, turn=0.0, room=ACTOR_ROOM, low=False):
    a = math.radians(turn)
    u, v = (math.cos(a), -math.sin(a)), (math.sin(a), math.cos(a))

    def test(px, pz):
        dx, dz = px - x, pz - z
        return abs(dx * u[0] + dz * u[1]) < wide / 2 + room and abs(dx * v[0] + dz * v[1]) < deep / 2 + room

    kind = LOW if low else TALL
    blocked.append((test, kind))
    along, across = (u, v) if wide >= deep else (v, u)
    barriers.append(((x, z), along, across, max(wide, deep) / 2, kind))


def turned_place(at, turn, u, v):
    a = math.radians(turn)
    return (at[0] + u * math.cos(a) + v * math.sin(a), at[1] - u * math.sin(a) + v * math.cos(a))


def shop_place(u, v):
    return turned_place(SHOP, SHOP_TURN, u, v)


def yard_place(u, v):
    return turned_place(YARD, YARD_TURN, u, v)


def yard_out(x, z):
    u, v = turned_place((0, 0), -YARD_TURN, x - YARD[0], z - YARD[1])
    return max(abs(u) - YARD_SIZE[0] / 2, abs(v) - YARD_SIZE[1] / 2)


def yard_corner(side):
    corners = [yard_place(u * YARD_SIZE[0] / 2, v * YARD_SIZE[1] / 2) for u in (-1, 1) for v in (-1, 1)]
    return [side(corner[axis] for corner in corners) for axis in (0, 1)]


def bunker_place(u, v):
    return turned_place(BUNKER, BUNKER_TURN, u * BUNKER_SCALE, v * BUNKER_SCALE)


def bunker_side(x, z):
    return turned_place((0, 0), -BUNKER_TURN, (x - BUNKER[0]) / BUNKER_SCALE, (z - BUNKER[1]) / BUNKER_SCALE)


RANGE_FOOT = [*RANGE_NORTH_FOOT, *[bunker_place(*at) for at in RANGE_CORNERS], *RANGE_SOUTH_FOOT]


def buttress(x, z):
    across = turned_place((0, 0), -SHOP_TURN, x, z)[1] + 2.4 * noise.noise(Vector((x * 0.11, z * 0.11, 14.0))) + 1.1 * noise.noise(Vector((x * 0.3, z * 0.3, 15.0)))
    part = across / BUTTRESS % 1
    return part / 0.86 if part < 0.86 else (1 - part) / 0.14


def range_depth(x, z):
    best, inside = 99.0, False
    outline = [*RANGE_FOOT, (90.0, 80.0), (90.0, -80.0)]
    for (ax, az), (bx, bz) in zip(outline, outline[1:] + outline[:1]):
        dx, dz = bx - ax, bz - az
        t = min(max(((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz), 0), 1)
        best = min(best, math.hypot(x - ax - dx * t, z - az - dz * t))
        if (az > z) != (bz > z) and x < ax + (z - az) / (bz - az) * dx:
            inside = not inside
    u, v = bunker_side(x, z)
    free = min(max(max(abs(u) - 6.7, v - 3.8, -v - 1.4) / 2.2, 0), 1)
    at = Vector((x, z, 0))
    rough = 1.7 * noise.noise(at * 0.13 + Vector((3, 7, 1))) + 1.3 * abs(noise.noise(at * 0.36 + Vector((9, 2, 4)))) - 0.4 + 0.30 * noise.noise(at * 0.7)
    return (best if inside else -best) + (rough + 4.0 * (buttress(x, z) - 0.55)) * free


def pond_reach(angle):
    ripple = noise.noise(Vector((math.cos(angle) * 1.2, math.sin(angle) * 1.2, 4.0))) * 0.45 + noise.noise(Vector((math.cos(angle) * 2.9, math.sin(angle) * 2.9, 8.0))) * 0.16
    return 1 + ripple


def pond_shore(x, z):
    dx, dz = (x - POND[0]) / POND_SIZE[0], (z - POND[1]) / POND_SIZE[1]
    return (1 - math.hypot(dx, dz) / pond_reach(math.atan2(dz, dx))) * min(POND_SIZE)


def pond_floor(shore):
    t = min(max((shore + POND_BANK) / POND_SLOPE, 0), 1)
    return POND_FLOOR * t * t * (3 - 2 * t)


def out_of_pond(x, z):
    away = -pond_shore(x, z)
    if away >= POND_BANK:
        return x, z
    dx, dz = x - POND[0], z - POND[1]
    grow = (1 + POND_BANK / min(POND_SIZE)) / max(1 + away / min(POND_SIZE), 0.01)
    return POND[0] + dx * grow, POND[1] + dz * grow


RADIO = shop_place(4.56, -1.99)
EAST_WAY = [(16.8, 6.6), (18.8, 6.5), (20.6, 5.3), (22.0, 3.3), (23.4, 0.9), (25.2, -1.4), bunker_place(0.2, 6.6), bunker_place(0.1, 5.0), bunker_place(0.0, 1.0)]
YARD_WAYS = [[(-1.9, 15.5), (-5.6, 18.4), *[yard_place(*at) for at in ((0.0, -9.5), (0.4, -5.0), (0.4, 0.4), (-1.6, 3.0), (-1.8, 8.0))]], [yard_place(*at) for at in ((-10.5, 1.2), (0.4, 0.4), (9.8, 0.4))]]


def make_materials(layers):
    material("ground", "#ffffff", 0, kind=GROUND_KIND, smooth=True)
    material("plate", "#ffffff", layers["plate"], 4.0, kind=PAINT_KIND, shine=0.35)
    material("plate_teal", "#8a9c8c", layers["paint"], 4.0, kind=PAINT_KIND, shine=0.35)
    material("plate_ochre", "#c79a4e", layers["paint"], 4.0, kind=PAINT_KIND, shine=0.35)
    material("plate_red", "#984f3a", layers["paint"], 3.0, kind=PAINT_KIND, shine=0.35)
    material("iron", "#ffffff", layers["iron"], 4.6, kind=METAL_KIND, shine=0.55)
    material("iron_smooth", "#ffffff", layers["iron"], 4.6, kind=METAL_KIND, shine=0.62, smooth=True)
    material("chain", "#ffffff", layers["rust"], 1.6, kind=METAL_KIND, shine=0.45, smooth=True)
    material("plank", "#ffffff", layers["plank"], 2.6)
    material("plank_dark", "#a48c78", layers["plank"], 2.6)
    material("plank_pale", "#dccdb6", layers["plank"], 2.2)
    material("post", "#ffffff", layers["timber"], 1.8)
    material("zinc", "#ffffff", layers["corrugated"], 3.2, kind=METAL_KIND, shine=0.50)
    material("canvas", "#a18e68", layers["canvas"], 3.4, smooth=True)
    material("canvas_red", "#8c4f38", layers["canvas"], 3.4, smooth=True)
    material("canvas_teal", "#64807a", layers["canvas"], 3.0, smooth=True)
    material("cloth", "#a89877", layers["cloth"], 2.0, smooth=True)
    material("cloth_red", "#94452f", layers["cloth"], 2.0, smooth=True)
    material("cloth_blue", "#56737a", layers["cloth"], 2.0, smooth=True)
    material("cloth_ochre", "#b98d46", layers["cloth"], 2.0, smooth=True)
    material("rope", "#a08a66", layers["rope"], 0.6, smooth=True)
    material("stone", "#7d6c5f", layers["stone"], 2.4)
    material("bone", "#c3b296", layers["stone"], 2.0, smooth=True)
    material("salt", "#a89f93", layers["stone"], 1.4, smooth=True)
    material("dark", "#241b17", None)
    material("soot", "#4a3a32", layers["stone"], 2.0)
    material("water", "#3a4a46", layers["leather"], 3.0, shine=0.9)
    material("pond", "#ffffff", None, kind=pixel.WATER, shine=0.9, smooth=True)
    material("jar", "#6f8a7c", layers["leather"], 1.2, shine=0.5, smooth=True)
    material("glass", "#7fae9c", None, kind=LAMP_KIND, shine=0.7, smooth=True)
    material("bulb", "#ffd694", None, kind=LAMP_KIND, shine=0.4, smooth=True)
    material("net", "#ffffff", layers["net"], 1.7, kind=CUTOUT_KIND)
    material("grass", "#ffffff", layers["grass"], kind=CUTOUT_KIND)
    material("stain", "#ffffff", layers["stain"], kind=CUTOUT_KIND)
    material("ember", "#ffffff", None, kind=EMBER_KIND)
    material("flame", "#ffffff", None, kind=FLAME_KIND)
    material("sheet", "#6d5a4c", None)
    material("slab", "#4b4754", layers["stone"], 3.6, shine=0.38)
    material("statue", "#f6ead6", layers["stone"], 3.0, smooth=True)
    material("grave", "#97a5ae", layers["stone"], 2.6)
    material("grave_pale", "#b9c5ca", layers["stone"], 2.2)
    material("grave_dark", "#606b76", layers["stone"], 2.6)
    material("grave_soil", "#50555c", layers["stone"], 1.8)
    material("grave_iron", "#7b8690", layers["iron"], 4.6, kind=METAL_KIND, shine=0.40)
    material("grave_bone", "#d8d8cc", layers["stone"], 2.0, smooth=True)
    material("grave_wood", "#7c848c", layers["timber"], 1.8)
    material("grave_grass", "#8c9fae", layers["grass"], kind=CUTOUT_KIND)
    material("cliff", "#86706a", layers["stone"], 5.0)
    material("concrete", "#a29c8e", layers["stone"], 6.0)
    material("concrete_dark", "#6d6862", layers["stone"], 4.0)
    material("road", "#4b474b", layers["stone"], 4.4)
    material("door", "#c3c9b6", layers["paint"], 4.0, kind=PAINT_KIND, shine=0.35)
    material("door_dark", "#848f80", layers["paint"], 4.0, kind=PAINT_KIND, shine=0.35)
    material("spray", "#d8341c", None)
    material("beacon", "#9c1410", None, shine=0.7, smooth=True)
    material("vein", "#7fb8a4", None, kind=LAMP_KIND, shine=0.5, smooth=True)


PATHS = [[(-2.2, -2.6), (0.5, 1.5), (3.5, 5), (8.4, 4.8)], [(0.5, 1.5), (-5, 5.5), (-10.5, 6.6)], [(3.5, 5), (5.5, -2), (7.0, -4.6)],
         [(0, 6), (-2, 14), (-1, 30)], [(8.4, 4.8), (16, 8), (30, 11)]]


def path_distance(x, z, paths=PATHS):
    best = 99.0
    for path in paths:
        for (ax, az), (bx, bz) in zip(path, path[1:]):
            dx, dz = bx - ax, bz - az
            t = min(max(((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz), 0), 1)
            best = min(best, math.hypot(x - ax - dx * t, z - az - dz * t))
    return best


def yard_share(x, z):
    out = yard_out(x, z)
    ragged = noise.noise(Vector((x * 0.35, z * 0.35, 11.0))) * 1.6
    t = min(max((1.2 - out + ragged * 1.5) / 4.0, 0), 1)
    return t * t * (3 - 2 * t)


def ground_point(x, z):
    rough = noise.noise(Vector((x * 0.13, z * 0.13, 3.0)))
    far = max(abs(x) / 24, abs(z) / 28)
    mound = max(0.0, 1.5 - math.hypot(x - BELL[0], z - BELL[1]) / 3.7) * 0.45
    shore = pond_shore(x, z)
    way = max(0.0, 1 - path_distance(x, z) / 2.3, 1 - path_distance(x, z, [NORTH_WAY]) / 2.0)
    dust = min(max(0.34 + rough * 0.8 + way * 0.8, 0), 1)
    salt = noise.noise(Vector((x * 0.10 + 7, z * 0.10, 9.0))) * 1.1 + 0.18 + 0.4 * max(far - 0.6, 0) - way * 0.6
    near = max(0, 1 - max(math.hypot(x - BELL[0], z - BELL[1]) - 3.4, 0) / 2.6)
    gravel = 0.30 + noise.noise(Vector((x * 0.17, z * 0.17 + 5, 1.0))) * 0.85 + near * 0.6 - way * 0.3
    salt += 0.9 * max(0, 1 - abs(shore + 0.5) / 0.7)
    away = math.hypot(x - HAND[0], z - HAND[1])
    calm = min(max((9.0 - away) / 2.0, 0), 1)
    if calm > 0:
        wave = 0.5 + 0.5 * math.cos(away * math.tau / 1.9)
        dust += (0.15 - dust) * calm
        gravel += (0.62 * (1 - wave) - gravel) * calm
        salt += (1.05 * wave - 0.1 - salt) * calm
    drag = max(0.0, 1 - path_distance(x, z, [DRAG_WAY]) / 1.2)
    gravel += 0.8 * drag
    salt -= 0.7 * drag
    road = min(max(1.6 - path_distance(x, z, [EAST_WAY]) / 1.9, 0), 1)
    gravel += (0.62 + rough * 0.5 - gravel) * road * 0.8
    salt -= 0.8 * road
    dust += (0.45 - dust) * road
    if x > 20:
        scree = min(max((range_depth(x, z) + 1.8) / 2.0, 0), 1)
        gravel += (0.9 - gravel) * scree
        salt -= 0.5 * scree
    yard = yard_share(x, z)
    if yard > 0:
        path = max(0.0, 1 - path_distance(x, z, YARD_WAYS) / 1.5)
        dust += (min(0.25 + rough * 0.6, 1) - dust) * yard
        salt += (0.9 * path - 0.1 - salt) * yard
        gravel += (0.35 + rough * 1.1 - 0.6 * path - gravel) * yard
    dust, salt, gravel = [min(max(value, 0), 1) for value in (dust, salt, gravel)]
    return ground(x, z, mound + pond_floor(shore)), (dust, salt, gravel, 1.0), yard


def make_ground():
    west, wide, deep, north, cell, parts = 36, 36 + 52, 120, 60, 0.5, 4
    columns, rows = int(wide / cell), int(deep / cell)
    points, tones, shares, known = [], [], [], {}

    def corner(column, row):
        if (column, row) not in known:
            known[column, row] = len(points)
            point, tone, share = ground_point(column * cell / parts - west, row * cell / parts - north)
            points.append(point)
            tones.append(tone)
            shares.append(share)
        return known[column, row]

    def is_fine(c, r):
        return pond_shore((c + 0.5) * cell - west, (r + 0.5) * cell - north) > -POND_BANK - cell

    for r in range(rows + 1):
        for c in range(columns + 1):
            corner(c * parts, r * parts)
    faces = []
    for r in range(rows):
        for c in range(columns):
            left, top = c * parts, r * parts
            if is_fine(c, r):
                faces += [(corner(x, y), corner(x, y + 1), corner(x + 1, y + 1), corner(x + 1, y)) for y in range(top, top + parts) for x in range(left, left + parts)]
                continue
            sides = ((left, top, 0, 1, is_fine(c - 1, r)), (left, top + parts, 1, 0, is_fine(c, r + 1)),
                     (left + parts, top + parts, 0, -1, is_fine(c + 1, r)), (left + parts, top, -1, 0, is_fine(c, r - 1)))
            faces.append([corner(x + dx * k, y + dy * k) for x, y, dx, dy, fine in sides for k in range(parts if fine else 1)])
    data = bpy.data.meshes.new("ground")
    data.from_pydata(points, [], faces)
    data.materials.append(mats["ground"][0])
    data.shade_smooth()
    layer = data.color_attributes.new("Paint", "FLOAT_COLOR", "POINT")
    layer.data.foreach_set("color", [v for tone in tones for v in tone])
    grey = data.attributes.new("Glow", "FLOAT", "POINT")
    grey.data.foreach_set("value", shares)
    made = bpy.data.objects.new("ground", data)
    bpy.context.scene.collection.objects.link(made)


def make_pond():
    rings, sides = 12, 64
    level = pond_floor(0)
    edge = 1 + POND_BANK / min(POND_SIZE)
    points, faces = [(0, 0, 0)], []
    for ring_index in range(1, rings + 1):
        for k in range(sides):
            angle = math.tau * k / sides
            reach = edge * ring_index / rings * pond_reach(angle)
            points.append((math.cos(angle) * POND_SIZE[0] * reach, -math.sin(angle) * POND_SIZE[1] * reach, 0))
    for k in range(sides):
        after = (k + 1) % sides
        faces.append((0, 1 + after, 1 + k))
        for first in range(1, 1 + (rings - 1) * sides, sides):
            faces.append((first + k, first + after, first + sides + after, first + sides + k))
    water = pixel.mesh("water_pond", points, faces, mats["pond"][0], at=ground(*POND, level))
    pixel.paint(water, lambda co, n: (level - pond_floor(pond_shore(POND[0] + co.x, POND[1] - co.y))) / (level - POND_FLOOR))
    blocked.append((lambda px, pz: pond_shore(px, pz) > -POND_ROOM, WATER))


def wall_panel(length, height, at_u, at_v, turn, mat, holes=(), thick=0.16):
    parts = []
    edges = sorted({-length / 2, length / 2, *[e for h in holes for e in h[:2]]})
    for a, b in zip(edges, edges[1:]):
        hole = next((h for h in holes if h[0] <= a and b <= h[1]), None)
        spans = [(0, height)] if hole is None else [(0, hole[2]), (hole[3], height)]
        for low, high in spans:
            if high - low > 0.01:
                parts.append(pixel.box("panel", (b - a, thick, high - low), mats[mat][0], ((a + b) / 2, 0, low)))
    made = pixel.join("panel", parts)
    finish(made, mat)
    made.rotation_euler = (0, 0, math.radians(turn))
    made.location = (at_u, -at_v, 0)
    return made


def make_shop():
    w, d = SHOP_SIZE
    door = (0.7, 2.7)
    window = (-3.9, -1.0)
    front = [wall_panel(w, WALL, 0, d / 2, 0, "plate", [(door[0], door[1], 0, 2.42), (window[0], window[1], 1.05, 2.15)])]
    for u in (-w / 2, -0.35, door[0] - 0.08, door[1] + 0.08, w / 2):
        front.append(box("post", (0.2, 0.26, WALL + 0.12), "post", (u, -d / 2, 0)))
    front.append(box("lintel", (door[1] - door[0] + 0.5, 0.30, 0.2), "plank_dark", (sum(door) / 2, -d / 2, 2.40)))
    front.append(box("sill", (window[1] - window[0] + 0.3, 0.62, 0.09), "plank_pale", (sum(window) / 2, -d / 2 - 0.18, 1.0)))
    front.append(box("head", (window[1] - window[0] + 0.3, 0.26, 0.12), "plank_dark", (sum(window) / 2, -d / 2, 2.12)))
    front.append(box("patch", (1.5, 0.05, 1.15), "plate_teal", (3.85, -d / 2 - 0.10, 0.3), (0, 4, 0)))
    front.append(box("patch", (0.9, 0.05, 0.8), "zinc", (-4.35, -d / 2 - 0.10, 0.2), (0, -3, 0)))
    for i, u in enumerate((-3.4, -2.8, -2.1, -1.5)):
        front += jar("jar", 0.09 + 0.02 * (i % 2), 0.22 + 0.05 * (i % 3), (u, -d / 2 - 0.28, 1.09))
    for u in (-w / 2, -0.35, w / 2):
        for level in (0.35, 2.2):
            front.append(box("strap", (0.24, 0.02, 0.09), "chain", (u, -d / 2 - 0.135, level)))
            front.append(rivets("bolts", [(Vector((u + step, -d / 2 - 0.145, level + 0.045)), (0, -1, 0)) for step in (-0.07, 0.07)], 0.022))
    for u, low, wide, high in ((3.85, 0.3, 1.5, 1.15), (-4.35, 0.2, 0.9, 0.8)):
        spots = [(u + (k / 6 - 0.5) * (wide - 0.12), level) for k in range(7) for level in (low + 0.08, low + high - 0.08)]
        front.append(rivets("bolts", [(Vector((px, -d / 2 - 0.125, level)), (0, -1, 0)) for px, level in spots], 0.026))
    for k in range(5):
        u = window[0] + (window[1] - window[0]) * (k + 0.5) / 5
        front.append(tube("bar", [(u, -d / 2 - 0.02, 1.05), (u, -d / 2 - 0.02, 2.15)], 0.022, "chain", 6))
    place_shop("wall_front", front)
    left = [wall_panel(d, WALL, -w / 2, 0, 90, "plate_teal", [(-1.2, 0.4, 1.2, 2.0)])]
    for v in (-1.35, 0.55, 2.4):
        left.append(box("post", (0.24, 0.17, WALL + 0.05), "post", (-w / 2 - 0.04, v, 0)))
    for i in range(3):
        left.append(box("slat", (0.06, 2.1, 0.17), "plank", (-w / 2 - 0.11, 0.4, 1.28 + i * 0.27), (random.uniform(-6, 6), 0, 0)))
    left.append(box("brace", (0.10, 3.1, 0.14), "post", (-w / 2 - 0.13, -2.45, 1.3), (38, 0, 0)))
    left.append(rivets("nails", [(Vector((-w / 2 - 0.142, v, 1.365 + i * 0.27)), (-1, 0, 0)) for i in range(3) for v in (-0.5, 0.4, 1.3)], 0.022))
    place_shop("wall_left", left)
    back = [wall_panel(w, WALL, 0, -d / 2, 0, "plank_dark")]
    for u in (-w / 2, -1.6, 1.7, w / 2):
        back.append(box("post", (0.2, 0.24, WALL + 0.1), "post", (u, d / 2, 0)))
    place_shop("wall_back", back)
    place_shop("wall_right", [wall_panel(d, WALL, w / 2, 0, 90, "plate")])

    roof = []
    sheets = 9
    for i in range(sheets):
        for j in range(2):
            u = -w / 2 - 0.35 + (i + 0.5) * (w + 0.7) / sheets
            v = (-1 if j == 0 else 1) * (d / 4 + 0.12)
            mat = "zinc" if (i * 5 + j * 3) % 7 not in (2, 5) else ("plate_ochre" if (i + j) % 2 else "plate_teal")
            lift = WALL + 0.60 + random.uniform(-0.03, 0.03) + 0.02 * (i % 2)
            tilt = (-10 if j == 0 else 10, random.uniform(-1, 1), random.uniform(-1.6, 1.6))
            wide, deep = (w + 0.7) / sheets + 0.12, d / 2 + 0.55 + random.uniform(-0.07, 0.07)
            roof.append(corrugated("sheet", wide, deep, mat, (u, -v, lift), tilt, u))
            turned = Euler([math.radians(angle) for angle in tilt]).to_matrix()
            nails = []
            for k in range(math.ceil((u - wide / 2) / 0.4), math.floor((u + wide / 2) / 0.4) + 1):
                nails += [(turned @ Vector((k * 0.4 - u, y, 0.026)) + Vector((u, -v, lift)), turned @ Vector((0, 0, 1))) for y in (-deep * 0.44, 0, deep * 0.44)]
            roof.append(rivets("nails", nails, 0.026, "chain", 6))
    roof.append(box("ridge", (w + 0.9, 0.5, 0.07), "plate", (0, 0, WALL + 1.02)))
    for u, v, size in ((-3.4, 2.3, 0.4), (-0.9, 2.9, 0.3), (2.6, 1.6, 0.36), (4.2, 3.0, 0.3), (-2.2, -1.9, 0.3)):
        roof.append(box("weight", (size, size * 0.8, 0.22), "stone", (u, -v, WALL + 1.0 - abs(v) * 0.176), (0, 0, random.uniform(0, 90)), 0.05))
    roof.append(cylinder("flue", 0.17, 1.35, "plate", (-3.0, 1.5, WALL + 0.6), sides=10))
    roof.append(cylinder("flue_cap", 0.30, 0.18, "zinc", (-3.0, 1.5, WALL + 2.02), sides=10, top=0.04))
    hatch = pixel.ball("skylight", 0.62, mats["plate_teal"][0], 2, (1.6, -0.3, WALL + 0.92), scale=(1, 1, 0.55))
    roof.append(round_uv(hatch, "plate_teal"))
    roof.append(cylinder("skylight_rim", 0.72, 0.16, "iron", (1.6, -0.3, WALL + 0.84), sides=16))
    place_shop("roof_main", roof)

    def shade(u, v):
        out = v * 1.75
        sag = -0.16 * math.sin(math.pi * v) - 0.07 * abs(math.sin(math.pi * u * 2)) + 0.02 * math.sin(u * 40) * v * v
        return (-4.3 + 3.6 * u, -d / 2 - 0.1 - out - 0.05 * math.sin(math.pi * u * 2) ** 2 * v, 2.62 - out * 0.36 + sag)

    awning = [cover("awning", 14, 30, shade, "canvas_red")]
    patch = lambda u, v: Vector(shade(0.62 + 0.15 * u + 0.02 * v, 0.40 + 0.30 * v)) + Vector((0, 0, 0.014))
    awning.append(cover("patch", 6, 6, patch, "canvas"))
    awning.append(rivets("stitch", [(patch(k / 6, v), (0, 0, 1)) for k in range(7) for v in (0.06, 0.94)] + [(patch(u, k / 5), (0, 0, 1)) for k in range(1, 5) for u in (0.06, 0.94)], 0.016, "rope", 4))
    for hem in ([shade(k / 30, 1) for k in range(31)], [shade(0, k / 14) for k in range(15)], [shade(1, k / 14) for k in range(15)]):
        awning.append(cloth_edge("hem", hem, 0.018))
    for k in range(15):
        end = Vector(shade((k + 0.5) / 15, 1))
        awning.append(tube("thread", [end, end + Vector((random.uniform(-0.02, 0.02), 0, -random.uniform(0.04, 0.13)))], 0.008, "rope", 4))
    awning.append(tube("rod", [(-4.45, -d / 2 - 1.80, 1.93), (-2.5, -d / 2 - 1.80, 1.90), (-0.55, -d / 2 - 1.80, 1.93)], 0.032, "post", 7))
    for u in (-4.25, -0.75):
        awning.append(box("awning_post", (0.10, 0.10, 2.06), "post", (u, -d / 2 - 1.8, 0), bevel=0.012))
        awning.append(lashing((u, -d / 2 - 1.8, 1.92), 0.078, 4, 0.016))
        awning += [box("wedge", (0.16, 0.12, 0.11), "stone", (u + math.cos(b) * 0.11, -d / 2 - 1.8 + math.sin(b) * 0.11, 0), (0, 0, math.degrees(b) + 80), 0.02) for b in (0.4, 2.5, 4.6)]
    place_shop("wall_awning", awning)
    for u in (-4.25, -0.75):
        block_circle(*shop_place(u, d / 2 + 1.8), 0.02, low=True)

    floor = finish(pixel.box("floor", (w - 0.1, d - 0.1, 0.035), mats["plank_dark"][0]), "plank_dark", False)
    place_shop("prop_floor", [floor])
    inside = [box("counter", (3.1, 0.7, 0.95), "plank", (-2.6, -2.3, 0)), box("counter_top", (3.3, 0.85, 0.08), "plank_pale", (-2.6, -2.3, 0.95))]
    for i in range(6):
        inside += jar("tin", 0.07 + 0.03 * (i % 2), 0.16 + 0.05 * (i % 3), (-3.9 + i * 0.5, -2.3 + 0.1 * (i % 2), 1.03), ("jar", "plate_ochre", "plate_red")[i % 3], i % 3 == 0)
    place_shop("tall_counter", inside)
    shelves = []
    for u in (-3.3, 0.1, 3.3):
        for level in range(4):
            shelves.append(box("shelf", (2.5, 0.5, 0.06), "plank", (u, 3.55, 0.35 + level * 0.55)))
            for k in range(6):
                if random.random() < 0.82:
                    kind = random.choice(["jar", "plate_ochre", "plate_red", "canvas", "plank_pale", "plate_teal"])
                    size = random.uniform(0.09, 0.17)
                    x = u - 1.05 + k * 0.42
                    if random.random() < 0.6:
                        shelves += jar("good", size * 0.8, random.uniform(0.18, 0.36), (x, 3.5, 0.41 + level * 0.55), kind, kind == "jar")
                    else:
                        shelves.append(box("good", (size * 2, 0.26, random.uniform(0.16, 0.34)), kind, (x, 3.5, 0.41 + level * 0.55)))
        for side in (-1.25, 1.25):
            shelves.append(box("side", (0.07, 0.52, 2.2), "plank_dark", (u + side, 3.55, 0)))
    place_shop("tall_shelves", shelves)
    belly = [(0.30, 0.14), (0.40, 0.16), (0.42, 0.24), (0.36, 0.28), (0.40, 0.42), (0.42, 0.62), (0.36, 0.84), (0.42, 0.90), (0.42, 0.95), (0.20, 1.00), (0.15, 1.02), (0, 1.02)]
    stove = [lathe("stove", belly, "iron", 20), cylinder("pipe", 0.12, 1.9, "plate", (0, 0, 1.0), sides=12), ring("collar", 0.12, 1.06, "iron", 0.08, 0.03, 12), ring("collar", 0.12, 1.9, "iron", 0.07, 0.02, 12),
             box("stove_door", (0.30, 0.06, 0.26), "iron", (0, -0.41, 0.38), bevel=0.015), tube("latch", [(0.10, -0.45, 0.50), (0.10, -0.50, 0.50), (0.10, -0.50, 0.42)], 0.014, "chain", 5)]
    stove += [box("grate", (0.035, 0.03, 0.12), "ember", (step, -0.432, 0.42)) for step in (-0.09, -0.03, 0.03)]
    stove += [tube("foot", [(math.cos(b) * 0.30, math.sin(b) * 0.30, 0.18), (math.cos(b) * 0.40, math.sin(b) * 0.40, 0.03)], [0.05, 0.035], "iron", 6) for b in (0.7, 2.3, 3.9, 5.5)]
    group("tall_stove", stove, shop_place(-3.0, -1.5), SHOP_TURN)
    block_circle(*shop_place(-3.0, -1.5), 0.42)
    table = [cylinder("table", 0.72, 0.07, "plank_pale", (0, 0, 0.86), sides=14), cylinder("leg", 0.12, 0.86, "post", sides=8),
             cylinder("lampfoot", 0.14, 0.10, "plate_ochre", (0.05, 0, 0.93), sides=8), box("book", (0.3, 0.2, 0.06), "plate_red", (-0.35, 0.1, 0.93), (0, 0, 20)),
             cylinder("cup", 0.05, 0.1, "jar", (0.3, -0.35, 0.93), sides=7)]
    group("tall_table", table, shop_place(2.9, -0.3), SHOP_TURN)
    bulb = pixel.ball("bulb", 0.14, mats["bulb"][0], 2)
    group("shoplamp", [bulb], shop_place(2.95, -0.3), 0, 1.17)
    x, z = shop_place(2.95, -0.3)
    pixel.marker("mark_shop_lamp", ground(x, z, 1.55))
    block_circle(x, z, 0.62, low=True)
    crates = [crate(0.8, 0, 0, 0, 8), crate(0.7, 0.9, 0.1, 0, -10), crate(0.6, 0.2, 0.05, 0.8, 22)]
    group("tall_shop_crates", crates, shop_place(3.7, 2.7), SHOP_TURN)
    block_box(*shop_place(4.1, 2.75), 1.7, 0.9, SHOP_TURN, 0.3, low=True)
    rug = pixel.box("rug", (2.3, 1.5, 0.03), mats["cloth_red"][0], (0, 0, 0.04))
    group("prop_rug", [finish(rug, "cloth_red", False)], shop_place(0.6, 0.2), SHOP_TURN + 6)
    block_box(*shop_place(-2.6, 2.3), 3.3, 0.8, SHOP_TURN, 0.35, low=True)
    block_box(*shop_place(0, -3.55), 9.6, 0.5, SHOP_TURN, 0.35)
    for u, v, wide, deep in ((-w / 4 + door[0] / 2, d / 2, w / 2 + door[0], 0.16), ((w / 2 + door[1]) / 2, d / 2, w / 2 - door[1], 0.16),
                             (0, -d / 2, w, 0.16), (-w / 2, 0, 0.16, d), (w / 2, 0, 0.16, d)):
        block_box(*shop_place(u, v), wide, deep, SHOP_TURN)
    block_box(*RADIO, 0.66, 0.66, SHOP_TURN, 0.35, low=True)
    a = math.radians(SHOP_TURN)

    def inside_shop(px, pz):
        dx, dz = px - SHOP[0], pz - SHOP[1]
        return abs(dx * math.cos(a) - dz * math.sin(a)) < w / 2 and abs(dx * math.sin(a) + dz * math.cos(a)) < d / 2

    indoor.append(inside_shop)


def place_shop(name, parts):
    group(name, parts, SHOP, SHOP_TURN)


BELL_PROFILE = [(3.35, -0.6), (3.42, 0.0), (3.34, 0.25), (3.22, 0.35), (3.16, 1.5), (3.08, 2.6), (2.86, 3.5), (2.42, 4.25), (1.75, 4.8), (1.0, 5.1), (0.9, 5.15), (0.86, 5.5), (0.55, 5.62), (0.0, 5.64)]


def bell_radius(height):
    for (r0, h0), (r1, h1) in zip(BELL_PROFILE, BELL_PROFILE[1:]):
        if h0 <= height <= h1:
            return r0 + (r1 - r0) * (height - h0) / (h1 - h0)
    return 0.0


def bell_spot(angle, height, out=0.0):
    a = math.radians(angle)
    radius = bell_radius(height) + out
    return Vector((math.cos(a) * radius, math.sin(a) * radius, height))


def make_bell():
    sides = 48
    points, faces, uvs = [], [], []
    for radius, height in BELL_PROFILE:
        for k in range(sides):
            a = math.tau * k / sides
            points.append((math.cos(a) * max(radius, 0.001), math.sin(a) * max(radius, 0.001), height))
    length = 0.0
    for i in range(len(BELL_PROFILE) - 1):
        step = math.hypot(BELL_PROFILE[i + 1][0] - BELL_PROFILE[i][0], BELL_PROFILE[i + 1][1] - BELL_PROFILE[i][1])
        for k in range(sides):
            n = (k + 1) % sides
            faces.append((i * sides + k, i * sides + n, (i + 1) * sides + n, (i + 1) * sides + k))
            u0, u1 = k * 5 / sides, (k + 1) * 5 / sides
            uvs.append([(u0, -length / 4.6), (u1, -length / 4.6), (u1, -(length + step) / 4.6), (u0, -(length + step) / 4.6)])
        length += step
    shell = pixel.mesh("shell", points, faces, mats["iron_smooth"][0], uvs)
    pixel.paint(shell, lambda co, n: 0.62 + 0.38 * min(max(co.z, 0) / 1.6, 1) + 0.10 * noise.noise(co * 0.9))
    parts = [shell]
    for low, wide in ((0.40, 0.20), (2.46, 0.18), (4.18, 0.15)):
        parts.append(ring("band", bell_radius(low), low, "plate", wide, 0.075, sides, top=bell_radius(low + wide)))
        middle = low + wide / 2
        parts.append(rivets("rivets", circle((bell_radius(low) + bell_radius(low + wide)) / 2 + 0.072, middle, 52 if low < 4 else 40), 0.038))
    for angle in (-176, -12, 50, 110):
        for low, high in ((0.58, 2.48), (2.62, 4.20)):
            sections = []
            for k in range(8):
                height = low + (high - low) * k / 7
                a = math.radians(angle)
                side = Vector((-math.sin(a), math.cos(a), 0)) * 0.085
                inner, outer = bell_spot(angle, height, -0.03), bell_spot(angle, height, 0.035)
                sections.append([inner - side, outer - side, outer + side, inner + side])
            parts.append(loft("strap", sections, "plate", 0.92))
            spots = [bell_spot(angle, low + (high - low) * (k + 0.5) / 11, 0.034) for k in range(11)]
            parts.append(rivets("rivets", [(p, (p.x, p.y, 0.6)) for p in spots], 0.030))
    for angle, wide, low, high, mat in ((-28, 19, 0.75, 1.42, "plate_teal"), (-97, 14, 2.80, 3.45, "plate_ochre"), (-52, 17, 3.05, 3.85, "zinc")):

        def patch(u, v):
            return bell_spot(angle + (u - 0.5) * wide + 2.0 * (v - 0.5), high + (low - high) * v, 0.03 + 0.012 * math.sin(u * 9 + v * 4))

        parts.append(cover("patch", 6, 10, patch, mat))
        edge = [(k / 8, v) for k in range(9) for v in (0.07, 0.93)] + [(u, k / 5) for k in range(1, 5) for u in (0.05, 0.95)]
        parts.append(rivets("rivets", [(patch(u, v), (patch(u, v).x, patch(u, v).y, 0.4)) for u, v in edge], 0.028))
    for angle in (-150, -100, -35, 20, 80, 140):
        a = math.radians(angle)
        out = Vector((math.cos(a), math.sin(a), 0))
        middle = out * 3.02 + Vector((0, 0, 1.75))
        rim = [(0.56, 0), (0.56, 0.17), (0.54, 0.20), (0.50, 0.20), (0.47, 0.25), (0.40, 0.25), (0.36, 0.19), (0.355, 0.12)]
        parts += [lathe("rim", rim, "plate_ochre", 28, tuple(middle), (0, 90, angle)), cylinder("pane", 0.37, 0.15, "water", tuple(middle), (0, 90, angle), sides=20)]
        side = Vector((-math.sin(a), math.cos(a), 0))
        bolts = [(middle + out * 0.20 + side * math.cos(b) * 0.525 + Vector((0, 0, math.sin(b) * 0.525)), out) for b in (math.tau * k / 10 for k in range(10))]
        parts.append(rivets("bolts", bolts, 0.036))
        guard = [middle + out * (0.24 + 0.07 * math.sin(math.pi * t)) + Vector((0, 0, (t - 0.5) * 0.88)) for t in (k / 8 for k in range(9))]
        parts += [tube("guard", [p + side * step for p in guard], 0.017, "chain", 6) for step in (-0.12, 0.12)]
    a = math.radians(-68)
    out = Vector((math.cos(a), math.sin(a), 0))
    side = Vector((-math.sin(a), math.cos(a), 0))
    turn = math.degrees(a) + 90
    parts += [box("jamb", (0.20, 0.36, 2.45), "plate", tuple(out * 3.05 + side * step), (0, 0, turn), 0.03) for step in (-0.68, 0.68)]
    parts += [box("head", (1.60, 0.42, 0.24), "plate", tuple(out * 3.04 + Vector((0, 0, 2.26))), (0, 0, turn), 0.04), box("sill", (1.60, 0.60, 0.16), "plate", tuple(out * 3.10 + Vector((0, 0, 0.02))), (0, 0, turn), 0.03),
              box("dark", (1.20, 0.30, 2.22), "dark", tuple(out * 3.02 + Vector((0, 0, 0.06))), (0, 0, turn))]
    front = out * 3.235
    parts.append(rivets("bolts", [(front + side * step + Vector((0, 0, 0.35 + 0.23 * k)), out) for step in (-0.68, 0.68) for k in range(8)] + [(out * 3.25 + side * (k - 3) * 0.2 + Vector((0, 0, 2.38)), out) for k in range(7)], 0.034))
    parts.append(tube("ring", [(math.cos(t) * 0.62, 0, 6.15 + math.sin(t) * 0.62) for t in (math.tau * k / 24 for k in range(25))], 0.14, "chain", 12))
    parts.append(tube("shackle", [(0, -0.34, 5.55), (0, -0.33, 5.78), (0, -0.20, 5.92), (0, 0.20, 5.92), (0, 0.33, 5.78), (0, 0.34, 5.55)], 0.10, "chain", 10))
    parts.append(rivets("bolts", circle(0.93, 5.30, 14), 0.045))
    for angle in (-128, -122):
        parts.append(tube("rail", [bell_spot(angle, h, 0.17) for h in (0.0, 0.7, 1.4, 2.0, 2.6, 3.1, 3.55, 3.95, 4.35)], 0.042, "chain", 7))
        for h in (0.7, 2.0, 3.1):
            parts.append(tube("stay", [bell_spot(angle, h, 0.17), bell_spot(angle, h, 0.0)], 0.03, "chain", 6))
    for k in range(9):
        height = 0.4 + k * 0.45
        parts.append(tube("rung", [bell_spot(-128.8, height, 0.17), bell_spot(-121.2, height, 0.17)], 0.03, "chain", 7))
    spots = []
    for k in range(420):
        angle, height = random.uniform(-180, 180), 0.02 + 1.15 * random.random() ** 2.6
        if noise.noise(Vector((math.cos(math.radians(angle)) * 2.4, math.sin(math.radians(angle)) * 2.4, height * 2))) < -0.12:
            continue
        if abs(angle + 68) < 13:
            continue
        p = bell_spot(angle, height)
        spots.append((p, (p.x, p.y, 1.0)))
    parts.append(crust("crust", spots, 0.025, 0.08))
    group("tall_bell", parts, BELL, 14, -0.35, (6, 9))
    block_circle(*BELL, 3.45)
    leaf = [box("leaf", (1.2, 0.10, 2.15), "plate_ochre", bevel=0.03)]
    for step in (-0.53, 0.53):
        leaf.append(box("edge", (0.10, 0.16, 2.12), "plate_ochre", (step, 0, 0.015), bevel=0.015, tone=0.85))
    for level in (0.02, 0.98, 2.03):
        leaf.append(box("edge", (1.0, 0.15, 0.10), "plate_ochre", (0, 0, level), bevel=0.015, tone=0.85))
    leaf.append(rivets("rivets", [(Vector((step, -0.08, 0.15 + 0.2 * k)), (0, -1, 0)) for step in (-0.53, 0.53) for k in range(10)], 0.024))
    leaf.append(lathe("wheel", [(0.25, -0.022), (0.29, -0.022), (0.30, 0), (0.29, 0.022), (0.25, 0.022), (0.24, 0), (0.25, -0.022)], "iron", 20, (0, -0.21, 1.1), (90, 0, 0)))
    leaf += [tube("spoke", [(0, -0.20, 1.1), (math.cos(b) * 0.26, -0.21, 1.1 + math.sin(b) * 0.26)], 0.022, "iron", 6) for b in (math.tau * k / 5 + 0.3 for k in range(5))]
    leaf += [tube("stem", [(0, -0.05, 1.1), (0, -0.25, 1.1)], 0.045, "iron", 8)]
    leaf += [tube("dog", [(0.10 * way, -0.09, level), (0.63 * way, -0.09, level)], 0.028, "chain", 6) for way in (-1, 1) for level in (0.45, 1.75)]
    leaf += [cylinder("hinge", 0.06, 0.30, "iron", (-0.64, 0, level), sides=10) for level in (0.4, 1.6)]
    door = pixel.join("door", leaf)
    door.name = "prop_bell_door"
    door.location = ground(BELL[0] + 2.1, BELL[1] + 3.55, 0)
    door.rotation_euler = (math.radians(-14), 0, math.radians(-32))
    block_box(BELL[0] + 2.1, BELL[1] + 3.55, 1.3, 0.3, -32, 0.35, low=True)


def make_chain():
    way = [(10.6, -3.4), (12.6, -0.9), (14.8, 0.6), (15.6, 3.4), (14.6, 7.0), (12.4, 10.4), (12.6, 14.2), (15.0, 18.0)]
    points = []
    for (ax, az), (bx, bz) in zip(way, way[1:]):
        count = max(int(math.hypot(bx - ax, bz - az) / 0.05), 1)
        points += [(ax + (bx - ax) * k / count, az + (bz - az) * k / count) for k in range(count)]
    along, last, index = 0.0, points[0], 0
    for point, after in zip(points, points[1:]):
        along += math.hypot(point[0] - last[0], point[1] - last[1])
        last = point
        if along < 1.02:
            continue
        along = 0.0
        index += 1
        if index in (7, 8, 15):
            continue
        turn = math.degrees(math.atan2(-(after[1] - point[1]), after[0] - point[0]))
        flat = index % 2 == 0
        shape = []
        for k in range(29):
            a = math.tau * k / 28
            x = math.cos(a) * 0.36 + (0.38 if math.cos(a) > 0 else -0.38)
            y = math.sin(a) * 0.42
            shape.append((x, y, 0.10) if flat else (x, 0, y + 0.16))
        wear = random.uniform(0, 9)
        link = tube("link", shape, [0.132 + 0.012 * noise.noise(Vector((k * 0.5, wear, 0))) for k in range(29)], "chain", 12)
        weld = shape[7]
        parts = [link, tube("weld", [Vector(weld) + Vector((step, 0, 0)) for step in (-0.05, -0.02, 0.02, 0.05)], [0.138, 0.152, 0.150, 0.138], "chain", 12)]
        if flat:
            parts.append(box("stud", (0.16, 0.7, 0.16), "chain", (0, 0, 0.02)))
        group(f"prop_link_{index}", parts, point, turn + random.uniform(-9, 9), random.uniform(-0.10, 0.02), (random.uniform(-7, 7), 0))
        block_circle(*point, 0.42, low=True)


def make_brazier():
    x, z = BRAZIER
    profile = [(0.42, 0.14), (0.44, 0.10), (0.47, 0.10), (0.47, 0.15), (0.455, 0.18), (0.455, 0.34), (0.46, 0.46), (0.49, 0.49), (0.49, 0.53), (0.46, 0.56), (0.455, 0.70), (0.465, 0.84), (0.49, 0.87), (0.49, 0.90), (0.46, 0.93), (0.465, 1.06), (0.435, 1.05), (0.43, 0.88)]
    dent = dented(0.10, 3.0, 4)

    def torn(p):
        p = dent(p)
        if p.z > 1.0:
            p.z += noise.noise(Vector((math.atan2(p.y, p.x) * 3.0, 0, 5))) * 0.11
        return p

    parts = [lathe("drum", profile, "plate", 30, shape=torn, tones=lambda k, i: 0.55 if i > 14 else (0.7 if i in (5, 8, 11, 14) else 1.0)),
             cylinder("inner", 0.42, 0.80, "soot", (0, 0, 0.12), sides=16), cylinder("coals", 0.415, 0.05, "ember", (0, 0, 0.90), sides=14)]
    lumps = []
    for k in range(16):
        a, r = random.uniform(0, math.tau), random.uniform(0.08, 0.36)
        lumps.append((Vector((math.cos(a) * r, math.sin(a) * r, 0.945)), Vector((random.uniform(-0.4, 0.4), random.uniform(-0.4, 0.4), 1))))
    parts.append(crust("coal", lumps, 0.04, 0.075, "soot"))
    for k in range(5):
        a = math.tau * k / 5 + 0.3
        turn = math.degrees(a) + 90
        out = Vector((math.cos(a), math.sin(a), 0))
        parts.append(box("slot", (0.10, 0.04, 0.24), "ember", tuple(out * 0.450 + Vector((0, 0, 0.21))), (0, 0, turn)))
        for side in (-1, 1):
            parts.append(box("lip", (0.022, 0.05, 0.27), "plate", tuple(out * 0.462 + Vector((-math.sin(a), math.cos(a), 0)) * side * 0.062 + Vector((0, 0, 0.195))), (0, 0, turn), tone=0.8))
        parts.append(box("lid", (0.12, 0.018, 0.13), "plate", tuple(out * 0.50 + Vector((0, 0, 0.45))), (random.uniform(28, 46), 0, turn), tone=0.75))
    for k in range(4):
        a = math.tau * k / 4 + 0.5
        parts.append(box("brick", (0.27, 0.17, 0.12), "stone", (math.cos(a) * 0.38, math.sin(a) * 0.38, 0), (0, 0, random.uniform(0, 90)), 0.018))
    for k in range(6):
        a = random.uniform(0, math.tau)
        slope = math.radians(random.uniform(18, 36))
        low = Vector((math.cos(a) * 0.10, math.sin(a) * 0.10, 0.80))
        way = Vector((math.sin(a) * math.sin(slope), -math.cos(a) * math.sin(slope), math.cos(slope)))
        length = random.uniform(0.55, 0.85)
        points = [low + way * length * t + Vector((0.02 * math.sin(t * 7 + k), 0.02 * math.cos(t * 5 + k), 0)) for t in (0, 0.25, 0.5, 0.75, 1)]
        parts.append(tube("log", points, [0.055, 0.058, 0.05, 0.052, 0.034], "soot", 7))
    parts.append(tube("poker", [(0.30, -0.18, 0.86), (0.44, -0.27, 1.10), (0.66, -0.41, 1.42), (0.70, -0.44, 1.43), (0.71, -0.45, 1.38)], 0.014, "iron", 5))
    group("prop_brazier", parts, BRAZIER)
    pixel.marker("mark_fire", ground(x, z, 0.98))
    block_circle(x, z, 0.40, low=True)
    benches = (((x - 1.9, z + 0.9), 62, 1.9), ((x + 0.7, z - 2.0), -8, 2.1))
    for index, (at, turn, length) in enumerate(benches):
        parts, nails = [], []
        for board, offset in enumerate((-0.145, 0.0, 0.145)):
            shift = random.uniform(-0.03, 0.03)
            parts.append(box("seat", (length * random.uniform(0.95, 1.03), 0.135, 0.065), "plank_pale", (shift, offset, 0.485 + random.uniform(-0.004, 0.004)), (0, random.uniform(-0.4, 0.4), random.uniform(-0.6, 0.6)), 0.008))
            for side in (-1, 1):
                nails += [(Vector((side * length * 0.36 + step, offset, 0.552)), (0, 0, 1)) for step in (-0.05, 0.05)]
        for side in (-1, 1):
            spot = side * length * 0.36
            parts.append(box("batten", (0.12, 0.42, 0.05), "plank_dark", (spot, 0, 0.436)))
            if index == 0:
                for level, wide in ((0.0, 0.44), (0.15, 0.40), (0.295, 0.36)):
                    parts.append(box("stone", (wide, 0.36, 0.142), "stone", (spot + random.uniform(-0.02, 0.02), random.uniform(-0.02, 0.02), level), (0, 0, random.uniform(-9, 9)), 0.022, tone=random.uniform(0.9, 1.1)))
            else:
                for lean in (-1, 1):
                    parts.append(box("leg", (0.09, 0.07, 0.50), "plank_dark", (spot + lean * 0.022, -lean * 0.20, 0.0), (lean * 24, 0, 0)))
        if index == 1:
            parts.append(box("stretcher", (length * 0.74, 0.05, 0.07), "plank_dark", (0, 0, 0.21)))
        parts.append(rivets("nails", nails, 0.016, tone=0.7))
        if index == 0:

            def draped(u, v):
                across = (v - 0.5) * 0.92
                flat = min(abs(across), 0.235)
                drop = abs(across) - flat
                fold = 0.018 * math.sin(u * 21 + v * 3) * (0.35 + drop * 6)
                side = math.copysign(1, across)
                return (0.02 + u * 0.62 + 0.03 * math.sin(v * 5), -side * (flat + drop * 0.12 + fold * (drop > 0)), 0.566 + fold * 0.5 - drop - 0.02 * u * (drop > 0))

            parts.append(cover("blanket", 14, 16, draped, "cloth_blue", thick=0.012))
            for k in range(13):
                for v in (0.0, 1.0):
                    end = Vector(draped((k + 0.5) / 13, v))
                    parts.append(tube("fringe", [end, end - Vector((random.uniform(-0.012, 0.012), 0, 0.05))], 0.008, "cloth", 4))
        group(f"prop_bench_{index}", parts, at, turn)
        block_box(*at, length, 0.45, turn, 0.32, low=True)
    cut = [(0.30, 0.44), (0.33, 0.45), (0.345, 0.42), (0.345, 0.39), (0.33, 0.37), (0.33, 0.24), (0.355, 0.22), (0.355, 0.19), (0.33, 0.17), (0.33, 0.05), (0.35, 0.04), (0.35, 0.0), (0.0, 0.0)]
    keg = [lathe("seat_drum", list(reversed(cut)), "plate_red", 24, shape=dented(0.10, 3)), cylinder("pad", 0.31, 0.05, "plank_dark", (0, 0, 0.43), sides=16)]
    keg.append(rivets("rivets", [(at, (0, 0, 1)) for at, _ in circle(0.25, 0.48, 7)], 0.018))
    group("prop_seat_drum", keg, (x + 2.2, z + 0.7), 20)
    block_circle(x + 2.2, z + 0.7, 0.3, low=True)
    pile = []
    for k in range(9):
        radius = random.uniform(0.066, 0.084)
        length = random.uniform(0.84, 1.0)
        row = k // 4
        sx, sz = (k % 4) * 0.17 - 0.3 + 0.08 * row, 0.08 + row * 0.14
        bow = random.uniform(-0.03, 0.03)
        way = [Vector((sx + bow * math.sin(math.pi * t), (0.5 - t) * length, sz + 0.012 * math.sin(k + t * 6))) for t in (0, 0.2, 0.4, 0.6, 0.8, 1)]
        pile.append(tube("wood", way, [radius * random.uniform(0.92, 1.08) for _ in way], "post", 9))
        for end, side in ((way[0], 1), (way[-1], -1)):
            pile.append(cylinder("cut", radius * 0.80, 0.012, "plank_pale", tuple(end), (-90 * side, 0, 0), sides=9, tone=1.05))
    pile.append(tube("haft", [(-0.02, -0.08, 0.31), (0.05, -0.18, 0.52), (0.11, -0.30, 0.72)], [0.018, 0.02, 0.024], "plank_pale", 6))
    head = [[(-0.05, y, h) for y, h in ((-0.025, 0.33), (0.025, 0.36), (0.02, 0.27), (-0.02, 0.25))], [(0.03, y, h) for y, h in ((-0.022, 0.33), (0.022, 0.36), (0.018, 0.27), (-0.018, 0.25))],
            [(0.13, y, h) for y, h in ((-0.004, 0.35), (0.004, 0.38), (0.004, 0.22), (-0.004, 0.20))]]
    pile.append(loft("axe", head, "iron"))
    group("prop_wood", pile, (x + 1.6, z - 0.6), 40)
    block_circle(x + 1.6, z - 0.6, 0.45, low=True)


def make_pump():
    x, z = PUMP
    column = [(0, 0.12), (0.27, 0.12), (0.27, 0.17), (0.17, 0.19), (0.145, 0.26), (0.14, 0.62), (0.165, 0.64), (0.165, 0.69), (0.14, 0.71), (0.135, 1.24), (0.20, 1.26), (0.20, 1.31), (0.175, 1.33), (0.18, 1.48), (0.21, 1.50), (0.21, 1.54), (0.15, 1.62), (0.06, 1.67), (0.05, 1.72), (0, 1.73)]
    pump = [box("pad", (1.5, 1.2, 0.10), "stone", bevel=0.03), box("step", (1.18, 0.9, 0.035), "stone", (0.03, 0.02, 0.095), (0, 0, 2), 0.015, tone=1.1),
            lathe("body", column, "plate_red", 20), rivets("bolts", [(at, (0, 0, 1)) for at, _ in circle(0.225, 0.172, 6)], 0.028), rivets("cap_bolts", circle(0.20, 1.52, 8), 0.018),
            tube("spout", [(0, 0, 1.02), (-0.16, -0.07, 1.10), (-0.30, -0.13, 1.09), (-0.40, -0.17, 1.02), (-0.44, -0.19, 0.93), (-0.445, -0.192, 0.86)], [0.075, 0.066, 0.06, 0.058, 0.058, 0.070], "plate_red", 10),
            tube("lip", [(-0.445, -0.192, 0.885), (-0.446, -0.193, 0.845)], 0.082, "plate_red", 10), tube("hook", [(-0.36, -0.15, 1.10), (-0.38, -0.16, 1.16), (-0.42, -0.18, 1.13)], 0.012, "iron", 5)]
    for side in (-1, 1):
        pump.append(box("bracket", (0.022, 0.20, 0.10), "iron", (0.045 + side * 0.035, 0.22, 1.50), (18, 0, -22)))
    pump += [tube("handle", [(-0.02, -0.05, 1.70), (0.045, 0.13, 1.68), (0.09, 0.25, 1.62), (0.17, 0.44, 1.52), (0.24, 0.62, 1.34), (0.28, 0.72, 1.10)], [0.02, 0.03, 0.034, 0.03, 0.026, 0.024], "iron", 7),
             tube("grip", [(0.262, 0.675, 1.22), (0.292, 0.745, 1.04)], 0.036, "post", 8), rivets("pin", [(Vector((0.16, 0.24, 1.60)), (1, 0.1, 0)), (Vector((0.02, 0.24, 1.60)), (-1, -0.1, 0))], 0.03)]
    group("prop_pump", pump, PUMP, 0)
    trough = [box("low", (1.66, 0.66, 0.08), "plank_dark", (0, 0, 0.03))]
    for side in (-1, 1):
        for level in range(3):
            trough.append(box("side", (1.72 + random.uniform(-0.03, 0.03), 0.06, 0.128), "plank", (0, side * 0.33, 0.02 + level * 0.137), (0, random.uniform(-0.5, 0.5), random.uniform(-0.4, 0.4)), 0.008))
            trough.append(box("end", (0.06, 0.60, 0.128), "plank_dark", (side * 0.80, 0, 0.02 + level * 0.137)))
    for spot in (-0.52, 0.0, 0.52):
        for side in (-1, 1):
            trough.append(box("strap", (0.06, 0.02, 0.44), "iron", (spot, side * 0.37, 0.0)))
            trough.append(rivets("bolts", [(Vector((spot, side * 0.38, height)), (0, side, 0)) for height in (0.08, 0.22, 0.36)], 0.018))
        trough.append(box("strap", (0.06, 0.76, 0.02), "iron", (spot, 0, 0.0)))
    trough += [box("skid", (0.12, 0.8, 0.05), "post", (side * 0.6, 0, -0.01)) for side in (-1, 1)]
    trough.append(box("water", (1.56, 0.60, 0.04), "water", (0, 0, 0.29)))
    group("prop_trough", trough, (x - 1.35, z - 0.35), 78)
    wall = [(0, 1.36), (1.04, 1.36), (1.06, 1.39)]
    for low, high in ((1.42, 2.02), (2.06, 2.66), (2.70, 3.22)):
        wall += [(1.062, low), (1.05, low + 0.03), (1.05, (low + high) / 2), (1.05, high - 0.03), (1.062, high)]
    wall += [(1.09, 3.26), (1.09, 3.30), (1.02, 3.30)]
    tank = [lathe("tank", wall, "plate_teal", 36, shape=dented(0.10, 1.4, 3), tones=lambda k, i: 0.72 if i in (7, 12) else 1.0)]
    lid = [(1.16, 3.29), (1.17, 3.31), (0.60, 3.47), (0.24, 3.58), (0.24, 3.66), (0.27, 3.67), (0.27, 3.70), (0.10, 3.74), (0, 3.74)]

    def pressed(p):
        a = math.atan2(p.y, p.x)
        r = math.hypot(p.x, p.y)
        return Vector((p.x, p.y, p.z + (0.022 * math.cos(a * 18) if r > 0.3 else 0)))

    tank.append(lathe("lid", lid, "zinc", 72, shape=pressed))
    for height in (1.48, 2.36, 3.08):
        tank.append(ring("hoop", 1.055, height, "iron", 0.09, 0.022, 36))
        a = math.radians(-70)
        out = Vector((math.cos(a), math.sin(a), 0))
        tank.append(box("clasp", (0.16, 0.07, 0.12), "iron", tuple(out * 1.10 + Vector((0, 0, height - 0.015))), (0, 0, -70 + 90)))
    seams = []
    for angle in (-140, -50, 40, 130):
        a = math.radians(angle)
        out = Vector((math.cos(a), math.sin(a), 0))
        seams += [(out * 1.05 + Vector((0, 0, 1.62 + 0.13 * k)), out) for k in range(12) if k not in (6,)]
    tank.append(rivets("rivets", seams, 0.026, "plate_teal", tone=0.9))
    for sx in (-1, 1):
        for sy in (-1, 1):
            tank.append(box("leg", (0.17, 0.17, 1.24), "post", (sx * 0.68, sy * 0.68, 0.06), (sy * -2, sx * 2, 0), 0.012))
            tank.append(box("foot", (0.36, 0.34, 0.09), "stone", (sx * 0.70, sy * 0.70, 0), (0, 0, random.uniform(-12, 12)), 0.02))
    for turn in (0, 90):
        for side in (-1, 1):
            for slope in (28, -28):
                depth = side * (0.79 if slope > 0 else 0.755)
                offset = (0, depth, 0.68) if turn == 0 else (depth, 0, 0.68)
                tank.append(box("cross", (1.62, 0.035, 0.11), "post", offset, (0, slope, turn), base=False))
            out = Vector((0, side, 0)) if turn == 0 else Vector((side, 0, 0))
            tank.append(rivets("bolt", [(out * 0.812 + Vector((0, 0, 0.68)), out)], 0.035))
            tank.append(box("beam", (1.85, 0.12, 0.13), "post", tuple(out * 0.72 + Vector((0, 0, 1.14 + (0.0 if turn == 0 else 0.004)))), (0, 0, turn)))
    for k in range(9):
        tank.append(box("deck", (0.205, 1.95 + random.uniform(-0.08, 0.08), 0.06), "plank_dark", ((k - 4) * 0.215, random.uniform(-0.03, 0.03), 1.28), (0, 0, random.uniform(-0.6, 0.6)), 0.008))
    tank += [tube("pipe", [(-0.6, -0.4, 1.37), (-0.62, -0.42, 1.12), (-0.78, -0.58, 0.98), (-0.94, -0.76, 0.80), (-0.98, -0.84, 0.30), (-1.04, -0.92, 0.12), (-1.3, -1.2, 0.08)], 0.06, "plate", 9)]
    for a, b in (((-0.90, -0.715, 0.85), (-0.95, -0.775, 0.76)), ((-0.975, -0.83, 0.40), (-0.98, -0.84, 0.32))):
        tank.append(tube("collar", [a, b], 0.082, "iron", 9))
    tank.append(tube("valve_stem", [(-0.955, -0.79, 0.62), (-1.06, -0.90, 0.64)], 0.02, "iron", 6))
    wheel = lathe("valve", [(0.075, -0.012), (0.10, -0.012), (0.10, 0.012), (0.075, 0.012), (0.075, -0.012)], "plate_ochre", 14, (-1.07, -0.91, 0.64), (90, 0, -45))
    tank += [wheel, box("gauge", (0.16, 0.03, 1.35), "plank_pale", (math.cos(-1.9) * 1.09, math.sin(-1.9) * 1.09, 1.72), (0, 0, math.degrees(-1.9) + 90))]
    for k in range(9):
        r = 1.112
        tank.append(box("tick", (0.13 if k % 4 == 0 else 0.08, 0.012, 0.018), "dark", (math.cos(-1.9) * r, math.sin(-1.9) * r, 1.80 + k * 0.145), (0, 0, math.degrees(-1.9) + 90)))
    group("tall_tank", tank, (x + 1.5, z - 1.9), 24)
    block_box(x + 1.5, z - 1.9, 1.8, 1.8, 24, 0.3)
    block_box(x, z, 1.0, 0.8, 0, 0.3, low=True)
    block_box(x - 1.35, z - 0.35, 1.7, 0.7, 78, 0.3, low=True)
    for i, (dx, dz) in enumerate(((-0.55, 0.95), (0.95, 0.75))):
        bucket(f"prop_bucket_{i}", x + dx, z + dz)


def propeller_blade(turn):
    sections = []
    for k in range(9):
        t = k / 8
        wide = 0.20 + 0.23 * math.sin(math.pi * min(t * 0.92 + 0.10, 1)) ** 0.8 * (1 if t < 0.98 else 0.7)
        pitch = math.radians(44 - 24 * t)
        thick = 0.055 * (1 - 0.72 * t)
        y = 0.16 + 1.20 * t
        ring_points = []
        for along, up in ((-1, 0), (-0.55, 0.8), (0.15, 1.0), (1, 0), (0.15, -0.5), (-0.55, -0.4)):
            px, pz = along * wide + 0.10 * t * t, up * thick
            ring_points.append((px * math.cos(pitch) + pz * math.sin(pitch), y, 0.25 - px * math.sin(pitch) + pz * math.cos(pitch)))
        sections.append(ring_points)
    blade = loft("blade", sections, "plate_ochre", smooth=True)
    bpy.context.view_layer.update()
    blade.matrix_world = Matrix.Rotation(turn, 4, "Z") @ blade.matrix_world
    return blade


def make_bench():
    x, z = BENCH
    turn = -60.0 + 90.0
    table, nails = [], []
    for k in range(6):
        y = (k - 2.5) * 0.17
        table.append(box("top", (3.0 + random.uniform(-0.05, 0.05), 0.16, 0.08), "plank_pale", (random.uniform(-0.02, 0.02), y, 0.94), (0, random.uniform(-0.15, 0.15), random.uniform(-0.2, 0.2)), 0.008, tone=random.uniform(0.85, 1.1)))
        nails += [(Vector((sx, y, 1.021)), (0, 0, 1)) for sx in (-1.3, 1.3)]
    table.append(rivets("nails", nails, 0.02, tone=0.7))
    for sx in (-1.3, 1.3):
        for sy in (-0.38, 0.38):
            table.append(box("leg", (0.14, 0.14, 0.94), "post", (sx, sy, 0), bevel=0.012))
        table.append(box("tie", (0.07, 0.94, 0.12), "post", (sx, 0, 0.80)))
        table.append(box("tie", (0.07, 0.80, 0.10), "post", (sx, 0, 0.20)))
    for k in range(4):
        table.append(box("shelf", (2.7, 0.19, 0.045), "plank_dark", (0, (k - 1.5) * 0.205, 0.30), (0, 0, random.uniform(-0.5, 0.5)), tone=random.uniform(0.85, 1.05)))
    table.append(box("apron", (2.7, 0.04, 0.13), "plank", (0, -0.45, 0.80)))
    table += [box("vise_foot", (0.26, 0.24, 0.07), "iron", (-1.1, -0.30, 1.02), bevel=0.01), box("vise_jaw", (0.26, 0.08, 0.20), "iron", (-1.1, -0.24, 1.06), bevel=0.012), box("vise_front", (0.26, 0.07, 0.22), "iron", (-1.1, -0.43, 1.04), bevel=0.012),
              tube("screw", [(-1.1, -0.24, 1.12), (-1.1, -0.60, 1.12)], 0.024, "chain", 8), tube("bar", [(-1.26, -0.585, 1.06), (-0.94, -0.585, 1.18)], 0.012, "iron", 6), rivets("knobs", [(Vector((-1.26, -0.585, 1.06)), (-1, 0, -0.4)), (Vector((-0.94, -0.585, 1.18)), (1, 0, 0.4))], 0.024),
              gear("gear", 0.29, 0.07, 16, "plate", (0.2, 0.05, 1.02), (0, 0, 7)), gear("gear2", 0.18, 0.06, 11, "plate_ochre", (0.63, -0.18, 1.02), (0, 3, 0)), gear("gear3", 0.13, 0.05, 9, "iron", (0.44, 0.33, 1.06), (24, 0, 0)),
              loft("anvil", [[(-0.35 + sx, -0.1 + sy, h) for sx, sy in ((-wide, -deep), (wide, -deep), (wide, deep), (-wide, deep))] for h, wide, deep in ((1.02, 0.14, 0.10), (1.05, 0.14, 0.10), (1.08, 0.07, 0.055), (1.14, 0.07, 0.055), (1.17, 0.17, 0.08), (1.24, 0.17, 0.08))], "iron"),
              tube("horn", [(-0.20, -0.1, 1.205), (-0.10, -0.1, 1.21), (0.02, -0.1, 1.225)], [0.045, 0.034, 0.008], "iron", 8)]
    table += jar("pot", 0.12, 0.25, (1.15, 0.2, 1.02), cork=False)
    table += [tube("brush", [(1.15 + dx * 0.4, 0.2, 1.12), (1.15 + dx, 0.2 + dy, 1.44)], 0.013, "plank_pale", 5) for dx, dy in ((0.08, 0.03), (-0.05, 0.07), (0.02, -0.08))]
    helmet = [(0.27, 0.36), (0.28, 0.38), (0.21, 0.42), (0.205, 0.46), (0.225, 0.52), (0.215, 0.60), (0.16, 0.67), (0.06, 0.705), (0, 0.71)]
    table += [lathe("helmet", helmet, "plate_ochre", 20, (0.95, 0.12, 0)), lathe("window", [(0.085, 0), (0.095, 0.02), (0.07, 0.035), (0.068, 0.01), (0, 0.01)], "iron", 12, (0.95, -0.085, 0.545), (90, 0, 0)),
              crate(0.27, -0.62, 0.05, 0.36, 9, "plate_teal"), lathe("spool", [(0.13, 0.36), (0.13, 0.385), (0.06, 0.39), (0.06, 0.50), (0.13, 0.505), (0.13, 0.53), (0, 0.53)], "plank", 14, (-0.12, -0.12, 0)), ring("wire", 0.075, 0.395, "chain", 0.10, 0.03, 14)]
    table[-1].location = (-0.12, -0.12, 0)
    blade = [(0, 0.05), (0.52, 0.02)] + [(0.52 - 0.04 * k, -0.045 - 0.018 * (k % 2) - 0.0012 * k) for k in range(13)]
    saw = loft("saw", [[(px, py, h) for px, py in blade] for h in (0, 0.008)], "zinc")
    grip = tube("saw_grip", [(0.0, 0.05, 0.012), (-0.09, 0.07, 0.012), (-0.13, 0.0, 0.012), (-0.08, -0.06, 0.012), (0.0, -0.05, 0.012)], 0.02, "plank", 6)
    saw = pixel.join("saw", [saw, grip])
    saw.location = (0.72, 0.28, 1.026)
    saw.rotation_euler = (0, 0, math.radians(14))
    table += [saw, tube("hammer", [(-0.05, 0.36, 1.045), (-0.36, 0.30, 1.04)], 0.017, "plank_pale", 6), box("hammer_head", (0.055, 0.17, 0.055), "iron", (-0.05, 0.36, 1.02), (0, 0, 11), 0.01)]
    for k in range(5):
        px = 0.62 + 0.10 * k
        table.append(tube("tool", [(px, -0.475, 0.78), (px, -0.485, 0.66)], 0.016, "plank_pale", 5))
        table.append(tube("tip", [(px, -0.485, 0.66), (px, -0.488, 0.54 - 0.02 * (k % 3))], [0.009, 0.006 + 0.006 * (k % 2)], "chain", 5))
    group("prop_workbench", table, BENCH, turn)
    block_box(x, z, 3.0, 1.0, turn, 0.32, low=True)
    posts = []
    corners = ((-2.2, 1.2, 2.55), (2.2, 1.2, 2.65), (-2.2, -1.5, 2.15), (2.2, -1.5, 2.1))
    a = math.radians(turn)
    for px, py, height in corners:
        posts.append(box("pole", (0.12, 0.12, height + 0.10), "post", (px, py, 0), (random.uniform(-1.5, 1.5), random.uniform(-1.5, 1.5), random.uniform(-8, 8)), 0.014))
        posts.append(lashing((px, py, height - 0.10), 0.092, 4, 0.018))
        for k in range(3):
            b = math.tau * k / 3 + px
            posts.append(box("wedge", (0.17, 0.13, 0.12), "stone", (px + math.cos(b) * 0.13, py + math.sin(b) * 0.13, 0), (0, 0, random.uniform(0, 90)), 0.02))
        block_circle(x + px * math.cos(a) - py * math.sin(a), z - (px * math.sin(a) + py * math.cos(a)), 0.02, low=True)
    group("tall_awning_posts", posts, BENCH, turn)

    def roof(u, v):
        top = (corners[0][2] * (1 - u) + corners[1][2] * u) * (1 - v) + (corners[2][2] * (1 - u) + corners[3][2] * u) * v
        sag = 0.40 * math.sin(math.pi * u) * math.sin(math.pi * v) + 0.05 * math.sin(u * 19) * v
        pull = 0.022 * math.sin((u + v) * 34) * (abs(u - 0.5) + abs(v - 0.5)) ** 3 * 2 + 0.018 * noise.noise(Vector((u * 9, v * 7, 1)))
        wave = 0.07 * math.sin(math.pi * u) ** 2
        return (-2.4 + 4.8 * u + (0.5 - u) * 0.10 * math.sin(math.pi * v), 1.35 - 3.0 * v + wave * (1 - 2 * v) * -1, top - sag + pull + 0.04)

    canvas = [cover("canvas", 24, 38, roof, "canvas")]
    for (low_u, low_v), (size_u, size_v), mat in (((0.60, 0.18), (0.13, 0.17), "canvas_red"), ((0.20, 0.58), (0.10, 0.20), "cloth")):
        lifted = lambda u, v: Vector(roof(low_u + size_u * (u + 0.05 * v), low_v + size_v * v)) + Vector((0, 0, 0.014))
        canvas.append(cover("patch", 6, 8, lifted, mat))
        stitches = [lifted(u, v) for u, v in [(k / 7, edge) for k in range(8) for edge in (0.05, 0.95)] + [(edge, k / 6) for k in range(1, 6) for edge in (0.05, 0.95)]]
        canvas.append(rivets("stitch", [(point, (0, 0, 1)) for point in stitches], 0.016, "rope", 4))
    count = 30
    for hem in ([roof(k / count, 0) for k in range(count + 1)], [roof(k / count, 1) for k in range(count + 1)], [roof(0, k / count) for k in range(count + 1)], [roof(1, k / count) for k in range(count + 1)]):
        canvas.append(cloth_edge("hem", hem, 0.018))
    for k in range(17):
        end = Vector(roof((k + 0.5) / 17, 1))
        canvas.append(tube("thread", [end, end + Vector((random.uniform(-0.03, 0.03), -0.01, -random.uniform(0.05, 0.15)))], 0.008, "rope", 4))
    group("wall_canvas", canvas, BENCH, turn)
    wheel = [lathe("hub", [(0, 0), (0.23, 0), (0.23, 0.06), (0.20, 0.09), (0.20, 0.42), (0.17, 0.52), (0.09, 0.60), (0.05, 0.62), (0, 0.62)], "plate", 18), rivets("bolts", [(at, (0, 0, 1)) for at, _ in circle(0.115, 0.575, 5)], 0.03)]
    wheel += [propeller_blade(math.tau * k / 4) for k in range(4)]
    prop = pixel.join("prop_propeller", wheel)
    prop.location = ground(x - 2.4, z + 2.2, 0.55)
    prop.rotation_euler = (math.radians(62), 0, math.radians(24))
    block_circle(x - 2.4, z + 2.2, 1.0, low=True)


def make_ribs():
    for i in range(7):
        x, z = -18.5 + i * 2.55, -14.2 - i * 0.95
        height = 5.6 - abs(i - 2.6) * 0.75
        for side in (-1, 1):
            if (i, side) in ((1, 1), (5, 1), (6, -1)):
                continue
            sections, bolts = [], []
            count = 18
            for k in range(count + 1):
                t = k / count
                middle = Vector((0, side * (0.4 + 2.5 * math.sin(t * math.pi * 0.62)), height * t - 0.3))
                ahead = Vector((0, side * 2.5 * 0.62 * math.pi * math.cos(t * math.pi * 0.62), height)).normalized()
                out = Vector((0, ahead.z, -ahead.y))
                wear = noise.noise(Vector((i * 4.1 + side, 0, t * 9)))
                deep, wide = 0.24 - 0.09 * t + 0.03 * wear, 0.19 - 0.05 * t + 0.025 * wear
                if k == count:
                    deep, wide = deep * 0.45, wide * 0.5
                points = []
                for px, py in ((-1, -0.6), (-0.6, -1), (0.6, -1), (1, -0.6), (1, 0.6), (0.6, 1), (-0.6, 1), (-1, 0.6)):
                    rough = 1 + 0.10 * noise.noise(Vector((px * 3 + i, py * 3, t * 14)))
                    points.append(middle + Vector((px * wide * rough, 0, 0)) + out * py * deep * rough)
                sections.append(points)
                if 2 < k < count - 2 and k % 3 == 0:
                    bolts += [(middle + Vector((face * (wide + 0.005), 0, 0)) + out * 0.05, (face, 0, 0)) for face in (-1, 1)]
            rib = [loft("rib", sections, "plank_dark"), rivets("bolts", bolts, 0.05, "chain")]
            splinter = sections[-1][0].lerp(sections[-1][4], 0.5)
            for k in range(4):
                start = splinter + Vector((random.uniform(-0.07, 0.07), random.uniform(-0.07, 0.07), -0.08))
                rib.append(tube("splinter", [start, start + Vector((random.uniform(-0.03, 0.03), side * 0.05, random.uniform(0.18, 0.42)))], [0.045, 0.008], "plank_dark", 4))
            group(f"prop_rib_{i}_{side + 1}", rib, (x, z), -20, 0, (0, random.uniform(-5, 5)))
            a = math.radians(-20)
            block_circle(x + side * 0.4 * -math.sin(a) * -1, z - side * 0.4 * math.cos(a), 0.5)
    keel, bolts = [], []
    start = -8.75
    for index, length in enumerate((4.6, 4.2, 4.5, 4.2)):
        keel.append(box("keel", (length + 0.02, 0.50 + 0.03 * (index % 2), 0.60 - 0.02 * (index % 2)), "plank_dark", (start + length / 2, random.uniform(-0.02, 0.02), -0.21), (0, 0, random.uniform(-0.3, 0.3)), 0.03, tone=random.uniform(0.9, 1.1)))
        start += length
        if index < 3:
            keel.append(box("scarf", (0.9, 0.62, 0.05), "chain", (start, 0, 0.385)))
            for side in (-1, 1):
                keel.append(box("scarf", (0.9, 0.04, 0.34), "chain", (start, side * 0.285, 0.03)))
            bolts += [(Vector((start + sx, sy, 0.437)), (0, 0, 1)) for sx in (-0.32, -0.11, 0.11, 0.32) for sy in (-0.16, 0.16)]
    keel.append(rivets("bolts", bolts, 0.045, "chain"))
    group("prop_keel", keel, (-10.8, -17.1), -20.4)
    block_box(-10.8, -17.1, 17.5, 0.6, -20.4, low=True)


def make_skiff(at, turn):
    stations, strakes = 20, 6

    def skin(t, a, out=0.0):
        half = 0.95 * (1 - abs(t) ** 2.6) + 0.02 + out
        high = (0.85 - 0.12 * t * t) * (0.55 + 0.45 * (1 - abs(t) ** 3)) + out
        return Vector((t * 2.5, -math.cos(a) * half, max(math.sin(a), 0) ** 0.7 * high))

    parts = []
    for side in (0, 1):
        for k in range(strakes):
            low, high = math.pi / 2 * k / strakes, math.pi / 2 * (k + 1) / strakes
            points, faces = [], []
            for i in range(stations + 1):
                t = i / stations * 2 - 1
                row = [skin(t, low, 0.0), skin(t, low, 0.034), skin(t, (low + high) / 2, 0.018), skin(t, high, 0.004)]
                points += [Vector((p.x, -p.y, p.z)) if side else p for p in row]
            for i in range(stations):
                for j in range(3):
                    n = i * 4 + j
                    face = (n, n + 1, n + 5, n + 4)
                    faces.append(tuple(reversed(face)) if side else face)
            strake = finish(pixel.mesh("strake", [tuple(p) for p in points], faces, mats["plate_teal"][0]), "plate_teal", tone=random.uniform(0.88, 1.06))
            parts.append(soften(strake, 50))
        rail = [skin(i / 24 * 2 - 1, 0.0, 0.02) for i in range(25)]
        parts.append(tube("gunwale", [Vector((p.x, -p.y if side else p.y, 0.045)) for p in rail], 0.05, "post", 7))
        nails = []
        for k in range(1, strakes):
            for i in range(1, 14):
                t = i / 7 - 1
                p = skin(t, math.pi / 2 * (k + 0.16) / strakes, 0.030)
                out = Vector((0, -math.cos(math.pi / 2 * k / strakes), math.sin(math.pi / 2 * k / strakes)))
                nails.append((Vector((p.x, -p.y, p.z)) if side else p, Vector((0, -out.y, out.z)) if side else out))
        parts.append(rivets("nails", nails, 0.017))
    sections = []
    for i in range(25):
        t = (i / 24 * 2 - 1) * 1.01
        top = skin(max(min(t, 1), -1), math.pi / 2).z
        low = max(top - 0.03, 0)
        sections.append([(t * 2.5, -0.045, low), (t * 2.5, 0.045, low), (t * 2.5, 0.038, top + 0.085), (t * 2.5, -0.038, top + 0.085)])
    parts.append(loft("keel", sections, "post"))
    for t in (-0.55, 0.55):
        for side in (-1, 1):
            parts.append(tube("grab", [Vector((t * 2.5 + 0.35 * step, side * (0.30 + 0.05 * math.sin(math.pi * (step + 0.5))), skin(t, 1.24).z + 0.03 + 0.03 * math.sin(math.pi * (step + 0.5)))) for step in (-0.5, -0.3, 0.0, 0.3, 0.5)], 0.016, "rope", 5))
    group("prop_skiff", parts, at, turn, 0, (0, 0))
    block_box(*at, 4.6, 1.5, turn, 0.35, low=True)


def make_rack(name, at, turn, length=3.4):
    parts = []
    for side in (-1, 1):
        for lean in (-1, 1):
            foot, head = Vector((side * length / 2, lean * 0.44, 0)), Vector((side * length / 2 + lean * 0.035, -lean * 0.05, 2.34))
            bow = [foot.lerp(head, t) + Vector((0.012 * math.sin(t * 5 + lean), 0, 0)) for t in (0, 0.25, 0.5, 0.75, 1)]
            parts.append(tube("leg", bow, [0.056, 0.054, 0.05, 0.047, 0.042], "post", 8))
        parts.append(lashing((side * length / 2, 0, 2.18), 0.085, 4, 0.017, ("Y", 90)))
        parts.append(tube("tie", [(side * length / 2, -0.30, 0.72), (side * length / 2 + 0.02, 0.30, 0.76)], 0.03, "post", 6))
    bar = [(-length / 2 - 0.3, 0, 2.18), (-length / 4, 0, 2.15), (0, 0, 2.12), (length / 4, 0.01, 2.15), (length / 2 + 0.3, 0, 2.2)]
    parts.append(tube("bar", bar, [0.05, 0.054, 0.052, 0.05, 0.044], "post", 8))

    def hung(u, v):
        return (-length / 2 + 0.1 + (length - 0.2) * u, 0.16 * math.sin(u * 9 + v * 2) * v - 0.12 * v, 2.12 - 1.75 * v + 0.16 * math.sin(math.pi * u) * v)

    rows, columns = 10, 20
    points = [hung(c / columns, r / rows) for r in range(rows + 1) for c in range(columns + 1)]
    faces, uvs = [], []
    for r in range(rows):
        for c in range(columns):
            i = r * (columns + 1) + c
            faces.append((i, i + columns + 1, i + columns + 2, i + 1))
            uvs.append([(c / columns * 2.0, r / rows), (c / columns * 2.0, (r + 1) / rows), ((c + 1) / columns * 2.0, (r + 1) / rows), ((c + 1) / columns * 2.0, r / rows)])
    parts.append(pixel.mesh("net", points, faces, mats["net"][0], uvs))
    parts.append(twisted("foot_rope", even([hung(k / 24, 1.0) for k in range(25)], 0.03), 0.022, sides=6, strands=2, twist=0.7))
    for k in range(9):
        u = (k + 0.5) / 9
        top = Vector(hung(u, 0))
        parts.append(tube("loop", [top + Vector((0.01, math.cos(a) * 0.065, 0.03 + math.sin(a) * 0.065)) for a in (math.tau * j / 8 for j in range(9))], 0.011, "rope", 4))
    for k in range(7):
        u, v = random.uniform(0.08, 0.92), random.uniform(0.25, 0.95)
        p = Vector(hung(u, v))
        parts.append(lathe("float", [(0, -0.10), (0.05, -0.095), (0.09, -0.05), (0.10, 0), (0.09, 0.05), (0.05, 0.095), (0, 0.10)], "plate_red" if k % 3 else "plate_ochre", 10, tuple(p + Vector((0, -0.08, 0))), (random.uniform(-20, 20), random.uniform(50, 130), 0)))
        parts.append(tube("float_cord", [p + Vector((-0.12, 0, 0.02)), p + Vector((0, -0.18, 0.0)), p + Vector((0.12, 0, -0.02))], 0.010, "rope", 4))
    group(name, parts, at, turn)
    block_box(*at, length, 0.7, turn, 0.15, low=True)


def make_lamp(index, at):
    pole = [Vector((0.105 * t + 0.012 * math.sin(t * 6 + index), 0.01 * math.sin(t * 4), 3.12 * t)) for t in (k / 8 for k in range(9))]
    parts = [tube("pole", pole, [0.082 - 0.026 * k / 8 for k in range(9)], "post", 9), box("arm", (0.80, 0.075, 0.09), "post", (-0.27, 0, 2.87), (0, 2, 0), 0.01),
             tube("brace", [(0.09, 0, 2.42), (-0.32, 0, 2.86)], 0.03, "post", 7), lashing((0.10, 0, 2.89), 0.082, 4, 0.016), lashing((0.088, 0, 2.42), 0.078, 3, 0.014)]
    for k in range(5):
        a = math.tau * k / 5 + index
        parts.append(box("foot", (0.24, 0.17, random.uniform(0.13, 0.20)), "stone", (math.cos(a) * 0.17, math.sin(a) * 0.17, 0), (0, 0, math.degrees(a) + 90 + random.uniform(-15, 15)), 0.03, tone=random.uniform(0.9, 1.15)))
    parts += [tube("hook", [(-0.58, 0, 2.88), (-0.58, 0, 2.78), (-0.545, 0, 2.74), (-0.58, 0, 2.70), (-0.60, 0, 2.73)], 0.012, "chain", 6), twisted("rope", even([(-0.58, 0, 2.73), (-0.58, 0, 2.60)], 0.02), 0.016, sides=6, strands=2)]
    group(f"prop_pole_{index}", parts, at, 0)
    glass = pixel.ball("glass", 0.21, mats["glass"][0], 3)
    bands = [glass]
    for turn in (0, 60, 120):
        ring_points = [(math.cos(a) * 0.216, math.sin(a) * 0.216, 0) for a in (math.tau * k / 18 for k in range(19))]
        made = tube("band", ring_points, 0.011, "rope", 5)
        made.rotation_euler = (math.radians(90), 0, math.radians(turn))
        bands.append(made)
    bands.append(tube("belt", [(math.cos(a) * 0.218, math.sin(a) * 0.218, 0) for a in (math.tau * k / 18 for k in range(19))], 0.011, "rope", 5))
    bands.append(lathe("cap", [(0.10, 0.185), (0.105, 0.20), (0.05, 0.225), (0.035, 0.25), (0, 0.25)], "iron", 12))
    bands.append(lathe("base", [(0, -0.235), (0.05, -0.23), (0.075, -0.205), (0.07, -0.19)], "iron", 12))
    group(f"lantern_{index}", bands, (at[0] - 0.58, at[1]), 0, 2.38)
    pixel.marker(f"mark_lamp_{index}", ground(at[0] - 0.58, at[1] + 0.05, 2.3))
    block_circle(*at, 0.08, low=True)


def make_flags():
    ends = [((-1.2, -3.6), 3.2, (6.6, -5.3), 4.1), ((-8.0, 1.0), 2.8, (-9.4, 4.0), 2.6)]
    colors = ["cloth_red", "cloth", "cloth_ochre", "cloth_blue", "cloth", "canvas"]
    for line, (start, low, end, high) in enumerate(ends):
        line_points = []
        for k in range(25):
            t = k / 24
            line_points.append(ground(start[0] + (end[0] - start[0]) * t, start[1] + (end[1] - start[1]) * t, low + (high - low) * t - math.sin(math.pi * t) * 0.65))
        parts = [tube("line", line_points, 0.016, "rope", 5)]
        count = 11 if line == 0 else 4
        for k in range(count):
            t = (k + 0.5) / count
            i = min(int(t * 24), 23)
            a, b = Vector(line_points[i]), Vector(line_points[i + 1])
            p = a.lerp(b, t * 24 - i)
            along = (b - a).normalized()
            across = Vector((-along.y, along.x, 0)).normalized()
            tall = random.uniform(0.42, 0.62)
            sway, cut, phase = random.uniform(-0.12, 0.12), random.uniform(0.35, 0.65), random.uniform(0, 6)
            fray = [random.uniform(-0.05, 0.03) for _ in range(9)]

            def rag_at(u, v):
                notch = 0.30 * max(0, 1 - abs(u - cut) / 0.5)
                drop = v * (tall * (1 - notch) + fray[round(u * 8)])
                fold = 0.035 * math.sin(u * 8 + phase) * v
                return p + along * (u - 0.5) * 0.42 * (1 - 0.18 * v) + across * (sway * v * v + fold) - Vector((0, 0, drop))

            mat = colors[k % len(colors)]
            rag = cover("rag", 5, 8, rag_at, mat)
            back = cover("rag", 5, 8, lambda u, v: rag_at(1 - u, v) - across * 0.012, mat)
            top = p.z
            for one in (rag, back):
                pixel.bend(one, lambda co: max(top - co.z - 0.05, 0) * 0.6)
            parts += [rag, back, rivets("pegs", [(p + along * step + Vector((0, 0, 0.01)), (0, 0, 1)) for step in (-0.19, 0.19)], 0.026, "plank_pale", 5)]
        pixel.join(f"prop_flags_{line}", parts)


def make_fence(name, at, turn, count):
    parts, ties = [], []
    for k in range(count):
        tall = random.uniform(0.9, 1.45)
        x, wide = k * 0.42 - count * 0.21, random.uniform(0.045, 0.068)
        peak = random.uniform(-0.6, 0.6) * wide
        outline = [(-wide, 0), (wide, 0), (wide * 0.94, tall * 0.5), (wide * 0.90, tall - random.uniform(0.05, 0.14)), (peak, tall), (-wide * 0.95, tall - random.uniform(0.04, 0.12)), (-wide * 1.04, tall * 0.4)]
        stake = loft("stake", [[(px, depth, pz) for px, pz in outline] for depth in (0.035, -0.035)], random.choice(["post", "plank", "plank_dark"]))
        stake.location = (x, random.uniform(-0.03, 0.03), 0)
        stake.rotation_euler = (math.radians(random.uniform(-5, 5)), math.radians(random.uniform(-7, 7)), 0)
        parts.append(stake)
        if tall > 1.0 and k % 3 == 1:
            ties.append(lashing((x, -0.05, 0.86), 0.082, 3, 0.012, ("X", 90)))
    for height in (0.35, 0.8):
        rail = [Vector((-0.2 + (t - 0.5) * count * 0.42, -0.085 + 0.012 * math.sin(t * 7), height + 0.05 + 0.03 * math.sin(t * 4 + height * 9))) for t in (k / 6 for k in range(7))]
        parts.append(tube("rail", rail, [0.044, 0.047, 0.043, 0.045, 0.042, 0.044, 0.036], "plank_dark", 7))
        parts.append(rivets("nails", [(Vector((k * 0.42 - count * 0.21, -0.13, height + 0.05)), (0, -1, 0)) for k in range(count)], 0.02, "chain"))
    group(name, parts + ties, at, turn)
    block_box(*at, count * 0.42, 0.2, turn, 0.25, low=True)


def make_piles():
    x, z = shop_place(4.0, 5.0)
    group("prop_pile_a", [crate(0.95, 0, 0, 0, 5), crate(0.8, 1.05, 0.15, 0, -14, "plank_dark"), crate(0.7, 0.1, 0.05, 0.97, 30, "plate_teal")], (x, z), 34)
    block_box(x + 0.4, z - 0.25, 2.0, 1.0, 34, 0.3)
    x, z = shop_place(-6.0, 2.6)
    group("prop_pile_b", [barrel(lid="water"), barrel("plank_dark", 0.1, 0.95), drum("plate_ochre", -0.85, 0.35)], (x, z), 30)
    block_circle(x - 0.2, z - 0.35, 0.85, low=True)
    x, z = shop_place(-6.0, -1.8)
    group("prop_pile_c", [drum("plate_red"), drum("plate", 0.3, 0.9), drum("plate_teal", -0.2, 2.2, 0, True, 70)], (x, z), 30)
    block_box(x + 0.4, z - 1.1, 1.1, 3.4, 30, 0.2, low=True)
    group("prop_pile_d", [sack(0, 0), sack(0.75, 0.1, 0, 20), sack(0.35, 0.06, 0.34, 80), crate(0.8, -0.95, 0.1, 0, 12)], (5.9, 0.0), -12)
    block_box(5.7, -0.05, 2.3, 0.8, -12, 0.25, low=True)
    group("prop_pile_e", [drum("plate_ochre"), drum("plate_teal", 0.95, 0.1), drum("plate", 0.5, 0.8), drum("plate_red", -0.3, -1.3, 0, True, 64)], (12.8, 7.4), 10)
    block_circle(13.2, 7.6, 1.2, low=True)
    group("prop_pile_f", [crate(1.0, 0, 0, 0, -8, "plank_dark"), crate(0.9, 1.1, 0.2, 0, 16), crate(0.75, 0.4, 0.2, 1.0, 4, "plank_pale"), barrel("plank", -1.0, 0.1)], (-4.4, 9.4), -24)
    block_box(-4.3, 9.3, 3.1, 1.0, -24, 0.25)
    group("prop_coil_0", [coil(), coil(0.24, 2)], (-2.6, 8.3))
    block_circle(-2.6, 8.3, 0.25, low=True)
    group("prop_coil_1", [coil(0.42, 5)], (4.6, 1.2))
    block_circle(4.6, 1.2, 0.3, low=True)
    for i, (at, mat, turn) in enumerate((((16.6, -3.0), "plate_red", 20), ((18.3, -1.4), "plate_ochre", 80), ((-15.6, 0.5), "plate_red", 140))):
        group(f"prop_buoy_{i}", buoy(mat), at, turn, 0.55, (74, 0))
        a = math.radians(turn)
        block_circle(at[0] + math.sin(a) * 1.1, at[1] + math.cos(a) * 1.1, 1.3)
    group("prop_spine", [bone_spine()], (-14.5, 13.5), 18)
    block_box(-14.5, 13.5, 6.5, 1.2, 18, 0.2, low=True)


def buoy(mat):
    profile = [(0, 0), (0.46, 0), (0.50, 0.04), (0.72, 0.42), (0.92, 0.80), (0.95, 0.86), (0.95, 0.96), (0.93, 0.99), (0.71, 1.46), (0.69, 1.47), (0.67, 1.53), (0.46, 1.96), (0.27, 2.34), (0.26, 2.40), (0.14, 2.43), (0, 2.43)]
    parts = [lathe("cone", profile, mat, 32, shape=dented(0.20, 1.6), tones=lambda k, i: 0.72 if i in (8, 9) else 1.0), ring("belt", 0.945, 0.82, "iron", 0.18, 0.035, 32), rivets("rivets", circle(0.98, 0.91, 20), 0.036)]
    seams = []
    for angle in (20, 110, 200, 290):
        a = math.radians(angle)
        out = Vector((math.cos(a), math.sin(a), 0.42)).normalized()
        for k in range(10):
            t = k / 9
            radius = 0.90 - 0.58 * t
            seams.append((Vector((math.cos(a) * radius, math.sin(a) * radius, 1.06 + 1.18 * t)), out))
    parts.append(rivets("seams", seams, 0.024, mat, tone=0.85))
    for turn in (0, 90):
        a = math.radians(turn + 45)
        parts.append(tube("lug", [(math.cos(a) * 0.99, math.sin(a) * 0.99, 0.80), (math.cos(a) * 1.10, math.sin(a) * 1.10, 0.84), (math.cos(a) * 1.10, math.sin(a) * 1.10, 0.98), (math.cos(a) * 0.99, math.sin(a) * 0.99, 1.02)], 0.028, "chain", 7))
    parts.append(tube("eye", [(math.cos(a) * 0.2, 0, 2.55 + math.sin(a) * 0.2) for a in (math.tau * k / 16 for k in range(17))], 0.055, "chain", 9))
    spots = []
    for k in range(260):
        a, t = random.uniform(0, math.tau), random.random() ** 1.6
        if noise.noise(Vector((math.cos(a) * 1.8, math.sin(a) * 1.8, t * 2.5))) < 0.12:
            continue
        radius = 0.50 + 0.42 * t
        spots.append((Vector((math.cos(a) * radius, math.sin(a) * radius, 0.05 + 0.74 * t)), Vector((math.cos(a), math.sin(a), -0.5))))
    parts.append(crust("crust", spots, 0.02, 0.055))
    return parts


def bone_spine():
    parts = []
    for k in range(13):
        size = 0.30 * (1 - abs(k - 5) / 13)
        x = k * 0.5 - 3.0
        y = 0.2 * math.sin(k * 0.5)
        body = [(0, -0.80), (0.80, -0.78), (0.86, -0.62), (0.58, 0), (0.86, 0.62), (0.80, 0.78), (0, 0.80)]
        parts.append(lathe("knuckle", [(r * size, h * size) for r, h in body], "bone", 14, (x, y, 0.16), (0, 90, random.uniform(-8, 8)), shape=dented(0.05, 6)))
        sections = []
        for step, wide, thick in ((0, 0.62, 0.20), (0.45, 0.36, 0.13), (0.8, 0.26, 0.10), (1.0, 0.30, 0.07)):
            lift = 0.20 + size * 0.5 + step * size * 2.0
            back = x + step * size * 0.9
            sections.append([(back - wide * size, y - thick * size, lift), (back + wide * size, y - thick * size, lift), (back + wide * size, y + thick * size, lift), (back - wide * size, y + thick * size, lift)])
        parts.append(loft("spine", sections, "bone", smooth=True))
        if 1 <= k <= 9:
            for side in (-1, 1):
                reach = 1.25 * (1 - abs(k - 4.5) / 9)
                length = 0.55 if (k, side) in ((3, 1), (7, -1)) else 1.0
                points, radii = [], []
                for step in range(9):
                    t = step / 8 * length
                    points.append((x + 0.26 * t, y + side * reach * math.sin(t * 1.9) * 1.05, 0.18 + reach * (0.80 * math.sin(t * math.pi * 0.86)) - 0.22 * t))
                    radii.append(0.030 + 0.042 * (1 - t) + 0.010 * math.sin(t * 9))
                parts.append(tube("rib", points, radii, "bone", 7))
    return pixel.join("spine", parts)


def is_free(x, z, room=0.2):
    return not any(test(x, z) for test, low in blocked) and not any(test(x, z) for test in indoor) and path_distance(x, z) > room


def make_litter():
    grass = pixel.mesh("grass_tuft", [p for turn in (0, 60, 120) for p in (
        (-0.5 * math.cos(math.radians(turn)), -0.5 * math.sin(math.radians(turn)), 0), (0.5 * math.cos(math.radians(turn)), 0.5 * math.sin(math.radians(turn)), 0),
        (0.5 * math.cos(math.radians(turn)), 0.5 * math.sin(math.radians(turn)), 1), (-0.5 * math.cos(math.radians(turn)), -0.5 * math.sin(math.radians(turn)), 1))],
        [(0, 1, 2, 3), (4, 5, 6, 7), (8, 9, 10, 11)], mats["grass"][0], [[(0, 1), (1, 1), (1, 0), (0, 0)]] * 3)
    pixel.normals(grass, lambda co: (co.x * 0.4, co.y * 0.4 - 0.2, 1))
    pixel.bend(grass, lambda co: co.z * 0.22)
    pixel.library(grass)
    rocks = []
    for k in range(5):
        rock = pixel.ball(f"rock_{k}", 0.3, mats["stone"][0], 3, scale=(1, 0.8, 0.62))
        for vertex in rock.data.vertices:
            co = vertex.co * 3.4
            offset = Vector((k * 9.1, 0, 0))
            facet = round((1 + 0.5 * noise.noise(co * 0.7 + offset)) * 5) / 5
            vertex.co *= 0.55 * facet + 0.45 * (1 + 0.30 * noise.noise(co * 1.4 + offset)) + 0.03 * noise.noise(co * 5)
        finish(rock, "stone")
        rocks.append(pixel.library(rock))
    shell = []
    for k in range(9):
        a = math.radians(-60 + k * 15)
        shell.append(pixel.box("rib", (0.028, 0.18, 0.03), mats["bone"][0], (math.sin(a) * 0.09, math.cos(a) * 0.09, 0.0), (0, 0, -math.degrees(a))))
    shell = pixel.library(pixel.join("shell_fan", shell))
    torn = [(-0.55, -0.075), (0.42, -0.08), (0.56, -0.05), (0.47, -0.015), (0.60, 0.02), (0.50, 0.045), (0.53, 0.08), (-0.52, 0.08), (-0.57, 0.02)]
    plank = loft("scrap_plank", [[(px, py, h) for px, py in torn] for h in (0, 0.045)], "plank")
    plank = pixel.join("scrap_plank", [plank, rivets("nails", [(Vector((px, py, 0.045)), (0, 0, 1)) for px, py in ((-0.45, -0.035), (-0.45, 0.04), (0.30, 0.0))], 0.018, "chain")], True)
    sheet = pixel.join("scrap_sheet", [corrugated("scrap_sheet", 0.9, 0.6, "zinc", (0, 0, 0.075), (3, 2, 0), height=0.018)], True)
    hoop = pixel.library(ring("scrap_ring", 0.3, 0.0, "plate", 0.09, 0.016, 20))
    bone = pixel.library(tube("scrap_bone", [(-0.25, 0, 0.05), (0, 0.03, 0.06), (0.25, 0, 0.05)], [0.055, 0.03, 0.06], "bone", 5))
    kinds = [(rocks, 120, (0.3, 1.0), 0.6), (rocks, 260, (0.10, 0.28), 0.0), ([grass], 150, (0.35, 0.95), 0.9), ([shell], 60, (0.8, 1.4), 0.2),
             ([plank], 30, (0.7, 1.2), 0.5), ([sheet], 16, (0.7, 1.2), 0.8), ([hoop], 12, (0.8, 1.1), 0.7), ([bone], 26, (0.7, 1.2), 0.3)]
    index = 0
    for sources, count, (low, high), room in kinds:
        for _ in range(count):
            for _ in range(30):
                x, z = random.uniform(-27, 27), random.uniform(-32, 32)
                if random.random() < 0.45:
                    corner = random.choice([(BELL[0], BELL[1] + 2), SHOP, BENCH, PUMP, (-10, -16), (13, 8)])
                    x, z = corner[0] + random.gauss(0, 4.5), corner[1] + random.gauss(0, 4.5)
                if is_free(x, z, room):
                    break
            else:
                continue
            x, z = out_of_pond(x, z)
            size = random.uniform(low, high)
            name = f"prop_litter_{index}"
            pixel.place(random.choice(sources), name, ground(x, z, -0.05 * size if sources is rocks else (index % 12) * 0.0016), (0, 0, random.uniform(0, 360)), size)
            index += 1
    stain = pixel.library(pixel.plane("stain_flat", (1, 1), mats["stain"][0]))
    for i, (x, z, size) in enumerate(((PUMP[0] - 1.1, PUMP[1] + 0.4, 3.4), (BRAZIER[0], BRAZIER[1], 2.6), (BENCH[0] + 1.2, BENCH[1] + 0.8, 2.5), (-1.7, -1.9, 1.6))):
        pixel.place(stain, f"prop_stain_{i}", ground(x, z, 0.015), (0, 0, i * 77), (size, size * 0.9, 1))


def make_mist():
    for index, (x, z, radius) in enumerate(MIST):
        pixel.marker(f"zone_mist_{index}", ground(x, z)).scale = (radius, radius, radius)


def make_library():
    pixel.library(pixel.card("flame", 0.95, 1.0, mats["flame"][0]))
    pixel.library(pixel.plane("sheet_floor", (60, 80), mats["sheet"][0], (0, 0, -0.01)))


def hex_place(column, row):
    return column + 0.5 * (row & 1) - MIDDLE_COLUMN, (row - MIDDLE_ROW) * ROW_DEPTH


def neighbours(column, row):
    odd = row & 1
    return [(column + odd, row - 1), (column + 1, row), (column + odd, row + 1), (column + odd - 1, row + 1), (column - 1, row), (column + odd - 1, row - 1)]


def barrier_sides(barrier, a, b):
    (x, z), along, across, half, _ = barrier
    (au, av), (bu, bv) = [((px - x) * along[0] + (pz - z) * along[1], (px - x) * across[0] + (pz - z) * across[1]) for px, pz in (a, b)]
    if av * bv >= 0 or abs(au + (bu - au) * av / (av - bv)) > half:
        return None
    return abs(av), abs(bv)


def close_barriers(cells):
    count = 0
    for barrier in barriers:
        stops = TALL if barrier[-1] == TALL else CLOSED
        for cell in cells:
            for other in neighbours(*cell):
                if cells[cell] in stops or cells.get(other, TALL) in stops:
                    continue
                sides = barrier_sides(barrier, hex_place(*cell), hex_place(*other))
                if sides:
                    cells[cell if sides[0] <= sides[1] else other] = barrier[-1]
                    count += 1
    return count


def write_level(root):
    names = ["North_East", "East", "South_East", "South_West", "West", "North_West"]
    cells = {}
    for row in range(ROWS):
        for column in range(COLUMNS):
            x, z = hex_place(column, row)
            border = min(column, row, COLUMNS - 1 - column, ROWS - 1 - row) < 2
            hits = {kind for test, kind in blocked if test(x, z)} | ({TALL} if border else set())
            inside = INDOOR if any(test(x, z) for test in indoor) else OPEN
            cells[column, row] = min(hits, key=CLOSED.index) if hits else inside
    print(f"NOTE barriers: closed {close_barriers(cells)} more cells")

    def nearest(x, z, wanted):
        return min((h for h in cells if wanted(h)), key=lambda h: math.hypot(hex_place(*h)[0] - x, hex_place(*h)[1] - z))

    start = nearest(0.6, 7.2, lambda h: cells[h] not in CLOSED)
    reached, edge = {start}, [start]
    while edge:
        for other in neighbours(*edge.pop()):
            if cells.get(other, TALL) not in CLOSED and other not in reached:
                reached.add(other)
                edge.append(other)
    for key, value in cells.items():
        if value not in CLOSED and key not in reached:
            cells[key] = TALL
    assert any(cells[h] == "o" for h in reached), "The shop has no way in"

    def facing(a, b):
        ax, az = hex_place(*a)
        bx, bz = b
        steps = [(0.5, -ROW_DEPTH), (1, 0), (0.5, ROW_DEPTH), (-0.5, ROW_DEPTH), (-1, 0), (-0.5, -ROW_DEPTH)]
        return names[max(range(6), key=lambda i: steps[i][0] * (bx - ax) + steps[i][1] * (bz - az))]

    def code(h):
        return f"{{{h[0]}, {h[1]}}}"

    lamp = shop_place(2.95, -0.3)
    bell_edge = (BELL[0] - 1.2, BELL[1] + 3.0)
    spots = {"Brazier": (BRAZIER, (BRAZIER[0] - 0.7, BRAZIER[1] + 1.0), 1), "Pump": (PUMP, (PUMP[0] + 0.3, PUMP[1] + 1.1), 1),
             "Bench": (BENCH, (BENCH[0] + 0.9, BENCH[1] + 1.1), 1), "Lamp": (lamp, shop_place(1.8, 0.3), 1), "Bell": (bell_edge, (BELL[0] - 1.6, BELL[1] + 4.3), 2),
             "Radio": (RADIO, shop_place(3.75, -2.49), 1)}
    lines = ["package game", "", "@(rodata)", "LEVEL_CELLS := [?]string {"]
    lines += [f"  \"{''.join(cells[c, r] for c in range(COLUMNS))}\"," for r in range(ROWS)]
    lines += ["}", "", "@(rodata)", "LEVEL_SPOTS := [Spot_Kind]Spot {"]
    used = {}
    for name, (at, stand, reach) in spots.items():
        stand_hex = nearest(*stand, lambda h: h in reached and h not in used.values())
        used[name] = stand_hex
        at_hex = nearest(*at, lambda h: cells[h] in TALL + LOW)
        print(f"NOTE {name}: stands {math.hypot(hex_place(*stand_hex)[0] - at[0], hex_place(*stand_hex)[1] - at[1]):.2f} units away")
        lines.append(f"  .{name} = {{hex = {code(stand_hex)}, facing = .{facing(stand_hex, at)}, at = {code(at_hex)}, reach = {reach}}},")
    lines += ["}", "", "@(rodata)", "LEVEL_STARTS := #partial [Actor_Id]Start {"]
    for name, place, way in (("Drifter", (0.4, 6.6), "South_West"), ("Tinker", (-8.9, 7.0), "South_East"), ("Keeper", (6.6, 5.6), "West"), ("Raider", ENTRIES[0], "East"), ("Cat", (-0.6, 3.6), "South_East")):
        lines.append(f"  .{name} = {{hex = {code(nearest(*place, lambda h: h in reached and h not in used.values()))}, facing = .{way}}},")
    entries = [nearest(x, z, lambda h: h in reached) for x, z in ENTRIES]
    behind = nearest(*shop_place(-0.5, -5.6), lambda h: h in reached and cells[h] == ".")
    views = [(-3.5, 0.0), (8.0, -4.0), (-10.5, 4.0), (9.5, 4.0), (-9.0, -11.0), (4.0, 11.0), (1.0, 1.0), (3.0, -34.0), YARD, (32.5, -13.0)]
    lines += ["}", "", f"LEVEL_HAND :: Hex{code(nearest(*HAND, lambda h: True))}", *[f"LEVEL_YARD_{name} :: Hex{code(nearest(*yard_corner(side), lambda h: True))}" for name, side in (("LOW", min), ("HIGH", max))], f"LEVEL_BUNKER :: Hex{code(nearest(*bunker_place(0.0, 1.2), lambda h: h in reached))}", f"LEVEL_BEHIND :: Hex{code(behind)}", f"LEVEL_CAT_SHELTER :: Hex{code(nearest(*shop_place(-1.7, -0.2), lambda h: h in reached and h not in used.values()))}", "", "@(rodata)", "LEVEL_VIEWS := [?]Hex {"]
    lines += [f"  {code(nearest(x, z, lambda h: True))}," for x, z in views]
    lines += ["}", "", "@(rodata)", "LEVEL_HAUNTS := [?]Hex {"]
    lines += [f"  {code(nearest(x, z, lambda h: h in reached))}," for x, z in (yard_place(*at) for at in YARD_HAUNTS)]
    lines += ["}", "", "@(rodata)", "LEVEL_ENTRIES := [?]Hex {"]
    lines += [f"  {code(h)}," for h in entries]
    lines += ["}", ""]
    with open(os.path.join(root, "src", "game", "level_data.odin"), "w") as file:
        file.write("\n".join(lines))
    print(f"NOTE level: {len(reached)} of {COLUMNS * ROWS} cells are open")


def make_radio():
    x, z = RADIO
    pixel.marker("mark_radio", ground(x, z, 0.035), (0, 0, SHOP_TURN - 90))


def make(layers):
    make_materials(layers)
    lamps = ((-1.0, 2.2), (7.9, 8.7), (-6.6, 11.4), (3.2, -3.8), (13.6, -1.6), (0.6, 14.4))
    steps = [make_ground, make_shop, make_bell, make_chain, make_brazier, make_pump, make_bench, make_ribs, (make_skiff, (-14.6, 9.6), 38),
             (make_rack, "prop_rack_0", (4.6, 11.4), 14), (make_rack, "prop_rack_1", (8.8, 12.2), -22, 2.8), *[(make_lamp, index, at) for index, at in enumerate(lamps)],
             make_flags, (make_fence, "prop_fence_0", (-9.5, 13.2), 8, 11), (make_fence, "prop_fence_1", (17.6, 11.2), 62, 10), (make_fence, "prop_fence_2", (-16.8, -4.6), 74, 9),
             make_piles, make_litter, make_library, make_mist, make_pond, make_radio]
    for index, step in enumerate(steps):
        action, *values = step if isinstance(step, tuple) else (step,)
        random.seed(f"{action.__name__} {index}")
        action(*values)
