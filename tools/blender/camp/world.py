import math
import os
import random

import bpy
import numpy as np
from mathutils import Matrix, Vector, noise

import pixel

COLUMNS, ROWS = 48, 64
ROW_DEPTH = 0.8660254
GROUND_KIND, CUTOUT_KIND, FLAME_KIND, EMBER_KIND, LAMP_KIND = 8, 9, 10, 11, 12
ACTOR_ROOM = 0.30

SHOP = (-5.5, -5.5)
SHOP_SIZE = (10.0, 8.0)
SHOP_TURN = 30.0
WALL = 2.75
BELL = (9.0, -8.6)
BRAZIER = (1.6, 3.2)
PUMP = (9.6, 3.6)
BENCH = (-11.6, 5.0)

mats = {}
blocked = []
indoor = []


def material(name, tone, layer=None, tile=4.0, **options):
    made = pixel.material(name, tone, layer=layer, **options)
    mats[name] = (made, tile)


def ground(x, z, height=0.0):
    return (x, -z, height)


def finish(made, name, dirt=True, tone=1.0):
    tile = mats[name][1]
    data = made.data
    layer = data.uv_layers.get("UVMap") or data.uv_layers.new(name="UVMap")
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
    low = min((v.co.z for v in data.vertices), default=0)
    pixel.paint(made, (lambda co, n: shade * (0.72 + 0.28 * min((co.z - low) / 0.7, 1))) if dirt else (lambda co, n: shade))
    return made


def round_uv(made, name, sides_tile=None, tone=1.0):
    tile = mats[name][1]
    data = made.data
    layer = data.uv_layers.get("UVMap") or data.uv_layers.new(name="UVMap")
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
    shade = random.uniform(0.88, 1.08) * tone
    low = min(v.co.z for v in data.vertices)
    pixel.paint(made, lambda co, n: shade * (0.72 + 0.28 * min((co.z - low) / 0.6, 1)))
    return made


def box(name, size, mat, at=(0, 0, 0), rotate=(0, 0, 0), bevel=0.0, base=True, tone=1.0):
    return finish(pixel.box(name, size, mats[mat][0], at, rotate, bevel, base=base), mat, tone=tone)


def cylinder(name, radius, height, mat, at=(0, 0, 0), rotate=(0, 0, 0), sides=14, top=None, caps=True, base=True, tone=1.0):
    return round_uv(pixel.cylinder(name, radius, height, mats[mat][0], sides, top, at, rotate, caps, base), mat, tone=tone)


def tube(name, points, radius, mat, sides=6):
    made = pixel.tube(name, points, radius, mats[mat][0], sides)
    tile = mats[mat][1]
    layer = made.data.uv_layers.new(name="UVMap")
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


def group(name, parts, at=(0, 0), turn=0.0, height=0.0, tilt=(0, 0)):
    made = pixel.join(name, parts)
    made.location = ground(*at, height)
    made.rotation_euler = (math.radians(tilt[0]), math.radians(tilt[1]), math.radians(turn))
    return made


def block_circle(x, z, radius):
    blocked.append(lambda px, pz: math.hypot(px - x, pz - z) < radius + ACTOR_ROOM)


def block_box(x, z, wide, deep, turn=0.0, room=ACTOR_ROOM):
    a = math.radians(turn)
    u, v = (math.cos(a), -math.sin(a)), (math.sin(a), math.cos(a))

    def test(px, pz):
        dx, dz = px - x, pz - z
        return abs(dx * u[0] + dz * u[1]) < wide / 2 + room and abs(dx * v[0] + dz * v[1]) < deep / 2 + room

    blocked.append(test)


def shop_place(u, v):
    a = math.radians(SHOP_TURN)
    return (SHOP[0] + u * math.cos(a) + v * math.sin(a), SHOP[1] - u * math.sin(a) + v * math.cos(a))


def make_materials(layers):
    material("ground", "#ffffff", 0, kind=GROUND_KIND, smooth=True)
    material("plate", "#ffffff", layers["plate"], 4.0, shine=0.10)
    material("plate_teal", "#86a39b", layers["paint"], 4.0, shine=0.12)
    material("plate_ochre", "#c79a4e", layers["paint"], 4.0, shine=0.12)
    material("plate_red", "#a5543c", layers["paint"], 3.0, shine=0.12)
    material("iron", "#ffffff", layers["iron"], 4.6, shine=0.16)
    material("iron_smooth", "#ffffff", layers["iron"], 4.6, shine=0.20, smooth=True)
    material("chain", "#8a6552", layers["leather"], 1.6, shine=0.18, smooth=True)
    material("plank", "#ffffff", layers["plank"], 2.6)
    material("plank_dark", "#a48c78", layers["plank"], 2.6)
    material("plank_pale", "#dccdb6", layers["plank"], 2.2)
    material("post", "#8a7460", layers["leather"], 1.4)
    material("zinc", "#ffffff", layers["corrugated"], 3.2, shine=0.10)
    material("canvas", "#b09a72", layers["canvas"], 3.4, smooth=True)
    material("canvas_red", "#9c5a42", layers["canvas"], 3.4, smooth=True)
    material("canvas_teal", "#64807a", layers["canvas"], 3.0, smooth=True)
    material("cloth", "#a89877", layers["cloth"], 2.0, smooth=True)
    material("cloth_red", "#94452f", layers["cloth"], 2.0, smooth=True)
    material("cloth_blue", "#56737a", layers["cloth"], 2.0, smooth=True)
    material("cloth_ochre", "#b98d46", layers["cloth"], 2.0, smooth=True)
    material("rope", "#a08a66", layers["rope"], 0.6, smooth=True)
    material("stone", "#7d6c5f", layers["stone"], 2.4)
    material("bone", "#c3b296", layers["stone"], 2.0, smooth=True)
    material("dark", "#241b17", None)
    material("soot", "#4a3a32", layers["stone"], 2.0)
    material("water", "#3a4a46", layers["leather"], 3.0, shine=0.9)
    material("jar", "#6f8a7c", layers["leather"], 1.2, shine=0.5, smooth=True)
    material("glass", "#7fae9c", None, kind=LAMP_KIND, shine=0.7, smooth=True)
    material("bulb", "#ffd694", None, kind=LAMP_KIND, shine=0.4, smooth=True)
    material("net", "#ffffff", layers["net"], 1.7, kind=CUTOUT_KIND)
    material("grass", "#ffffff", layers["grass"], kind=CUTOUT_KIND)
    material("stain", "#ffffff", layers["stain"], kind=CUTOUT_KIND)
    material("ember", "#ffffff", None, kind=EMBER_KIND)
    material("flame", "#ffffff", None, kind=FLAME_KIND)
    material("cursor", "#a9d6c4", None, kind=pixel.UNLIT)
    material("cursor_use", "#f0c566", None, kind=pixel.UNLIT)
    material("cursor_no", "#b34a30", None, kind=pixel.UNLIT)
    material("sheet", "#6d5a4c", None)


PATHS = [[(-2.2, -2.6), (0.5, 1.5), (3.5, 5), (8.4, 4.8)], [(0.5, 1.5), (-5, 5.5), (-10.5, 6.6)], [(3.5, 5), (5.5, -2), (7.0, -4.6)],
         [(0, 6), (-2, 14), (-1, 30)], [(8.4, 4.8), (16, 8), (30, 11)]]


def path_distance(x, z):
    best = 99.0
    for path in PATHS:
        for (ax, az), (bx, bz) in zip(path, path[1:]):
            dx, dz = bx - ax, bz - az
            t = min(max(((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz), 0), 1)
            best = min(best, math.hypot(x - ax - dx * t, z - az - dz * t))
    return best


def make_ground():
    wide, deep, cell = 72, 92, 0.5
    columns, rows = int(wide / cell), int(deep / cell)
    points, tones = [], []
    for r in range(rows + 1):
        for c in range(columns + 1):
            x, z = c * cell - wide / 2, r * cell - deep / 2
            rough = noise.noise(Vector((x * 0.13, z * 0.13, 3.0)))
            far = max(abs(x) / 24, abs(z) / 28)
            mound = max(0.0, 1.5 - math.hypot(x - BELL[0], z - BELL[1]) / 3.7) * 0.45
            points.append(ground(x, z, mound if mound > 0 else 0.0))
            way = max(0.0, 1 - path_distance(x, z) / 2.3)
            dust = min(max(0.34 + rough * 0.8 + way * 0.8, 0), 1)
            salt = noise.noise(Vector((x * 0.10 + 7, z * 0.10, 9.0))) * 1.1 + 0.18 + 0.4 * max(far - 0.6, 0) - way * 0.6
            near = max(0, 1 - max(math.hypot(x - BELL[0], z - BELL[1]) - 3.4, 0) / 2.6)
            gravel = 0.30 + noise.noise(Vector((x * 0.17, z * 0.17 + 5, 1.0))) * 0.85 + near * 0.6 - way * 0.3
            tones.append((dust, min(max(salt, 0), 1), min(max(gravel, 0), 1), 1.0))
    faces = [(r * (columns + 1) + c, (r + 1) * (columns + 1) + c, (r + 1) * (columns + 1) + c + 1, r * (columns + 1) + c + 1)
             for r in range(rows) for c in range(columns)]
    data = bpy.data.meshes.new("ground")
    data.from_pydata(points, [], faces)
    data.materials.append(mats["ground"][0])
    data.shade_smooth()
    layer = data.color_attributes.new("Paint", "FLOAT_COLOR", "POINT")
    layer.data.foreach_set("color", [v for tone in tones for v in tone])
    made = bpy.data.objects.new("ground", data)
    bpy.context.scene.collection.objects.link(made)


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
        front.append(cylinder("jar", 0.09 + 0.02 * (i % 2), 0.22 + 0.05 * (i % 3), "jar", (u, -d / 2 - 0.28, 1.09), sides=8))
    place_shop("wall_front", front)
    left = [wall_panel(d, WALL, -w / 2, 0, 90, "plate_teal", [(-1.2, 0.4, 1.2, 2.0)])]
    for v in (-1.35, 0.55, 2.4):
        left.append(box("post", (0.24, 0.17, WALL + 0.05), "post", (-w / 2 - 0.04, v, 0)))
    for i in range(3):
        left.append(box("slat", (0.06, 2.1, 0.17), "plank", (-w / 2 - 0.11, 0.4, 1.28 + i * 0.27), (random.uniform(-6, 6), 0, 0)))
    left.append(box("brace", (0.10, 3.1, 0.14), "post", (-w / 2 - 0.13, -2.45, 1.3), (38, 0, 0)))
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
            roof.append(box("sheet", ((w + 0.7) / sheets + 0.12, d / 2 + 0.55, 0.05), mat, (u, -v, WALL + 0.60 + random.uniform(-0.03, 0.03) + 0.02 * (i % 2)),
                            (-10 if j == 0 else 10, random.uniform(-1, 1), random.uniform(-1.6, 1.6)), base=False))
    roof.append(box("ridge", (w + 0.9, 0.5, 0.07), "plate", (0, 0, WALL + 1.02)))
    for u, v, size in ((-3.4, 2.3, 0.4), (-0.9, 2.9, 0.3), (2.6, 1.6, 0.36), (4.2, 3.0, 0.3), (-2.2, -1.9, 0.3)):
        roof.append(box("weight", (size, size * 0.8, 0.22), "stone", (u, -v, WALL + 1.0 - abs(v) * 0.176), (0, 0, random.uniform(0, 90)), 0.05))
    roof.append(cylinder("flue", 0.17, 1.35, "plate", (-3.0, 1.5, WALL + 0.6), sides=10))
    roof.append(cylinder("flue_cap", 0.30, 0.18, "zinc", (-3.0, 1.5, WALL + 2.02), sides=10, top=0.04))
    hatch = pixel.ball("skylight", 0.62, mats["plate_teal"][0], 2, (1.6, -0.3, WALL + 0.92), scale=(1, 1, 0.55))
    roof.append(round_uv(hatch, "plate_teal"))
    roof.append(cylinder("skylight_rim", 0.72, 0.16, "iron", (1.6, -0.3, WALL + 0.84), sides=16))
    place_shop("roof_main", roof)

    awning = []
    cloth_points, faces = [], []
    for r in range(6):
        for c in range(9):
            u, out = -4.3 + c * 0.45, r / 5 * 1.75
            sag = -0.16 * math.sin(math.pi * r / 5) - 0.07 * abs(math.sin(math.pi * c / 4))
            cloth_points.append((u, -d / 2 - 0.1 - out, 2.62 - out * 0.36 + sag))
    for r in range(5):
        for c in range(8):
            a = r * 9 + c
            faces.append((a, a + 9, a + 10, a + 1))
    awning.append(finish(pixel.mesh("awning", cloth_points, faces, mats["canvas_red"][0]), "canvas_red", False))
    for u in (-4.25, -0.75):
        awning.append(box("awning_post", (0.10, 0.10, 2.0), "post", (u, -d / 2 - 1.8, 0)))
    place_shop("wall_awning", awning)
    for u in (-4.25, -0.75):
        block_circle(*shop_place(u, d / 2 + 1.8), 0.02)

    floor = finish(pixel.box("floor", (w - 0.1, d - 0.1, 0.035), mats["plank_dark"][0]), "plank_dark", False)
    place_shop("prop_floor", [floor])
    inside = [box("counter", (3.1, 0.7, 0.95), "plank", (-2.6, -2.3, 0)), box("counter_top", (3.3, 0.85, 0.08), "plank_pale", (-2.6, -2.3, 0.95))]
    for i in range(6):
        inside.append(cylinder("tin", 0.07 + 0.03 * (i % 2), 0.16 + 0.05 * (i % 3), ("jar", "plate_ochre", "plate_red")[i % 3], (-3.9 + i * 0.5, -2.3 + 0.1 * (i % 2), 1.03), sides=8))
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
                        shelves.append(cylinder("good", size * 0.8, random.uniform(0.18, 0.36), kind, (x, 3.5, 0.41 + level * 0.55), sides=8))
                    else:
                        shelves.append(box("good", (size * 2, 0.26, random.uniform(0.16, 0.34)), kind, (x, 3.5, 0.41 + level * 0.55)))
        for side in (-1.25, 1.25):
            shelves.append(box("side", (0.07, 0.52, 2.2), "plank_dark", (u + side, 3.55, 0)))
    place_shop("tall_shelves", shelves)
    stove = [cylinder("stove", 0.42, 0.9, "iron", (0, 0, 0.12), sides=12), cylinder("pipe", 0.12, 1.9, "plate", (0, 0, 1.0), sides=8),
             box("stove_door", (0.3, 0.06, 0.26), "dark", (0, -0.41, 0.35))]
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
    block_circle(x, z, 0.62)
    crates = [crate(0.8, 0, 0, 0, 8), crate(0.7, 0.9, 0.1, 0, -10), crate(0.6, 0.2, 0.05, 0.8, 22)]
    group("tall_shop_crates", crates, shop_place(3.7, 2.7), SHOP_TURN)
    block_box(*shop_place(4.1, 2.75), 1.7, 0.9, SHOP_TURN, 0.3)
    rug = pixel.box("rug", (2.3, 1.5, 0.03), mats["cloth_red"][0], (0, 0, 0.04))
    group("prop_rug", [finish(rug, "cloth_red", False)], shop_place(0.6, 0.2), SHOP_TURN + 6)
    block_box(*shop_place(-2.6, 2.3), 3.3, 0.8, SHOP_TURN, 0.35)
    block_box(*shop_place(0, -3.55), 9.6, 0.5, SHOP_TURN, 0.35)
    for u, v, wide, deep in ((-w / 4 + door[0] / 2, d / 2, w / 2 + door[0], 0.16), ((w / 2 + door[1]) / 2, d / 2, w / 2 - door[1], 0.16),
                             (0, -d / 2, w, 0.16), (-w / 2, 0, 0.16, d), (w / 2, 0, 0.16, d)):
        block_box(*shop_place(u, v), wide, deep, SHOP_TURN)
    a = math.radians(SHOP_TURN)

    def inside_shop(px, pz):
        dx, dz = px - SHOP[0], pz - SHOP[1]
        return abs(dx * math.cos(a) - dz * math.sin(a)) < w / 2 and abs(dx * math.sin(a) + dz * math.cos(a)) < d / 2

    indoor.append(inside_shop)


def place_shop(name, parts):
    group(name, parts, SHOP, SHOP_TURN)


def make_bell():
    profile = [(3.35, -0.6), (3.42, 0.0), (3.34, 0.25), (3.22, 0.35), (3.16, 1.5), (3.08, 2.6), (2.86, 3.5), (2.42, 4.25), (1.75, 4.8), (1.0, 5.1), (0.9, 5.15), (0.86, 5.5), (0.55, 5.62), (0.0, 5.64)]
    sides = 36
    points, faces, uvs = [], [], []
    for radius, height in profile:
        for k in range(sides):
            a = math.tau * k / sides
            points.append((math.cos(a) * max(radius, 0.001), math.sin(a) * max(radius, 0.001), height))
    length = 0.0
    for i in range(len(profile) - 1):
        step = math.hypot(profile[i + 1][0] - profile[i][0], profile[i + 1][1] - profile[i][1])
        for k in range(sides):
            n = (k + 1) % sides
            faces.append((i * sides + k, i * sides + n, (i + 1) * sides + n, (i + 1) * sides + k))
            u0, u1 = k * 5 / sides, (k + 1) * 5 / sides
            uvs.append([(u0, -length / 4.6), (u1, -length / 4.6), (u1, -(length + step) / 4.6), (u0, -(length + step) / 4.6)])
        length += step
    shell = pixel.mesh("shell", points, faces, mats["iron_smooth"][0], uvs)
    pixel.paint(shell, lambda co, n: 0.62 + 0.38 * min(max(co.z, 0) / 1.6, 1) + 0.10 * noise.noise(co * 0.9))
    parts = [shell]
    for height, radius, wide in ((0.32, 3.27, 0.10), (2.55, 3.10, 0.08), (4.28, 2.42, 0.07)):
        for k in range(30):
            a0, a1 = math.tau * k / 30, math.tau * (k + 1) / 30
            middle = (a0 + a1) / 2
            parts.append(box("band", (radius * math.tau / 30 * 1.03, 0.16, wide * 2), "plate", (math.cos(middle) * radius, math.sin(middle) * radius, height), (0, 0, math.degrees(middle) + 90)))
    for angle in (-150, -100, -35, 20, 80, 140):
        a = math.radians(angle)
        out = Vector((math.cos(a), math.sin(a), 0))
        rim = cylinder("rim", 0.50, 0.24, "plate_ochre", tuple(out * 3.02 + Vector((0, 0, 1.75))), (0, 90, angle), sides=16)
        glass = cylinder("pane", 0.36, 0.27, "water", tuple(out * 3.02 + Vector((0, 0, 1.75))), (0, 90, angle), sides=14)
        parts += [rim, glass]
        for k in range(8):
            b = math.tau * k / 8
            side = Vector((-math.sin(a), math.cos(a), 0))
            bolt = out * 3.26 + Vector((0, 0, 1.75)) + side * math.cos(b) * 0.43 + Vector((0, 0, math.sin(b) * 0.43))
            parts.append(box("bolt", (0.07, 0.07, 0.07), "iron", tuple(bolt), base=False))
    a = math.radians(-68)
    out = Vector((math.cos(a), math.sin(a), 0))
    parts.append(box("frame", (1.55, 0.34, 2.45), "plate", tuple(out * 3.04), (0, 0, math.degrees(a) + 90), 0.05))
    parts.append(box("dark", (1.15, 0.38, 2.10), "dark", tuple(out * 3.05), (0, 0, math.degrees(a) + 90)))
    parts.append(tube("ring", [(math.cos(t) * 0.62, 0, 6.15 + math.sin(t) * 0.62) for t in (math.tau * k / 14 for k in range(15))], 0.15, "chain", 8))
    for angle in (-128, -122):
        b = math.radians(angle)
        parts.append(tube("rail", [(math.cos(b) * r, math.sin(b) * r, h) for r, h in ((3.36, 0), (3.30, 2.6), (3.05, 3.55), (2.55, 4.35))], 0.05, "chain", 5))
    for k in range(9):
        b = math.radians(-125)
        r = 3.36 if k < 6 else 3.36 - (k - 5) * 0.2
        parts.append(box("rung", (0.42, 0.06, 0.06), "chain", (math.cos(b) * r, math.sin(b) * r, 0.4 + k * 0.45), (0, 0, -35), base=False))
    group("tall_bell", parts, BELL, 14, -0.35, (6, 9))
    block_circle(*BELL, 3.45)
    door = pixel.join("door", [box("leaf", (1.2, 0.14, 2.15), "plate_ochre", bevel=0.05), cylinder("wheel", 0.30, 0.10, "iron", (0, -0.10, 1.1), (90, 0, 0), sides=12),
                               box("hinge", (0.2, 0.2, 0.3), "iron", (-0.6, 0, 0.4)), box("hinge", (0.2, 0.2, 0.3), "iron", (-0.6, 0, 1.6))])
    door.name = "prop_bell_door"
    door.location = ground(BELL[0] + 2.1, BELL[1] + 3.55, 0)
    door.rotation_euler = (math.radians(-14), 0, math.radians(-32))
    block_box(BELL[0] + 2.1, BELL[1] + 3.55, 1.3, 0.3, -32, 0.35)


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
        for k in range(21):
            a = math.tau * k / 20
            x = math.cos(a) * 0.36 + (0.38 if math.cos(a) > 0 else -0.38)
            y = math.sin(a) * 0.42
            shape.append((x, y, 0.10) if flat else (x, 0, y + 0.16))
        link = tube("link", shape, 0.135, "chain", 8)
        parts = [link]
        if flat:
            parts.append(box("stud", (0.16, 0.7, 0.16), "chain", (0, 0, 0.02)))
        group(f"prop_link_{index}", parts, point, turn + random.uniform(-9, 9), random.uniform(-0.10, 0.02), (random.uniform(-7, 7), 0))
        block_circle(*point, 0.42)


def make_brazier():
    x, z = BRAZIER
    drum = [cylinder("drum", 0.46, 0.92, "plate", (0, 0, 0.14), sides=16, caps=False), cylinder("inner", 0.43, 0.80, "soot", (0, 0, 0.2), sides=16),
            cylinder("coals", 0.42, 0.06, "ember", (0, 0, 0.94), sides=12)]
    for height in (0.18, 0.55, 0.98):
        drum.append(cylinder("hoop", 0.495, 0.07, "plate", (0, 0, height), sides=16, caps=False, tone=0.8))
    for k in range(5):
        a = math.tau * k / 5 + 0.3
        drum.append(box("slot", (0.10, 0.04, 0.26), "ember", (math.cos(a) * 0.462, math.sin(a) * 0.462, 0.30), (0, 0, math.degrees(a) + 90)))
    for k in range(4):
        a = math.tau * k / 4 + 0.5
        drum.append(box("brick", (0.26, 0.2, 0.16), "stone", (math.cos(a) * 0.36, math.sin(a) * 0.36, 0), (0, 0, random.uniform(0, 90))))
    for k in range(5):
        a = random.uniform(0, math.tau)
        drum.append(cylinder("log", 0.055, 0.85, "soot", (math.cos(a) * 0.12, math.sin(a) * 0.12, 0.82), (random.uniform(18, 34), 0, math.degrees(a)), sides=6))
    group("prop_brazier", drum, BRAZIER)
    pixel.marker("mark_fire", ground(x, z, 0.98))
    block_circle(x, z, 0.40)
    benches = (((x - 1.9, z + 0.9), 62, 1.9), ((x + 0.7, z - 2.0), -8, 2.1))
    for index, (at, turn, length) in enumerate(benches):
        parts = [box("seat", (length, 0.42, 0.10), "plank_pale", (0, 0, 0.46))]
        for side in (-1, 1):
            parts.append(box("foot", (0.42, 0.36, 0.46), ("stone", "plank_dark")[index % 2], (side * length * 0.36, 0, 0), (0, 0, side * 6)))
        if index == 0:
            parts.append(finish(pixel.box("blanket", (0.7, 0.5, 0.06), mats["cloth_blue"][0], (0.3, 0, 0.55), (0, 0, 7)), "cloth_blue"))
        group(f"prop_bench_{index}", parts, at, turn)
        block_box(*at, length, 0.45, turn, 0.32)
    keg = [cylinder("seat_drum", 0.34, 0.5, "plate_red", sides=12)]
    group("prop_seat_drum", keg, (x + 2.2, z + 0.7), 20)
    block_circle(x + 2.2, z + 0.7, 0.3)
    pile = []
    for k in range(9):
        pile.append(cylinder("wood", 0.075, 0.95, "post", ((k % 4) * 0.17 - 0.3 + 0.08 * (k // 4), 0.45, 0.08 + (k // 4) * 0.14), (90, 0, random.uniform(-6, 6)), sides=6))
    group("prop_wood", pile, (x + 1.6, z - 0.6), 40)
    block_circle(x + 1.6, z - 0.6, 0.45)


def crate(size, x=0.0, y=0.0, z=0.0, turn=0.0, mat="plank"):
    parts = [box("body", (size, size, size), mat, (0, 0, 0))]
    edge = size * 0.12
    for sx in (-1, 1):
        for sy in (-1, 1):
            parts.append(box("corner", (edge, edge, size * 1.01), "plank_pale", (sx * (size - edge) / 2 * 1.04, sy * (size - edge) / 2 * 1.04, 0)))
    for level in (0, size - edge):
        parts.append(box("rail", (size * 1.03, size * 1.03, edge), "plank_pale", (0, 0, level)))
    made = pixel.join("crate", parts)
    made.location = (x, y, z)
    made.rotation_euler = (0, 0, math.radians(turn))
    return made


def barrel(mat="plank", x=0.0, y=0.0, z=0.0, size=1.0, lid=None):
    parts = [cylinder("low", 0.34 * size, 0.5 * size, mat, sides=14, top=0.41 * size), cylinder("high", 0.41 * size, 0.5 * size, mat, (0, 0, 0.5 * size), sides=14, top=0.34 * size)]
    for height, radius in ((0.10, 0.36), (0.36, 0.40), (0.60, 0.405), (0.86, 0.365)):
        parts.append(cylinder("hoop", radius * size + 0.012, 0.07 * size, "iron", (0, 0, height * size), sides=14))
    if lid:
        parts.append(cylinder("lid", 0.31 * size, 0.02, lid, (0, 0, 1.0 * size), sides=14))
    made = pixel.join("barrel", parts)
    made.location = (x, y, z)
    return made


def drum(mat, x=0.0, y=0.0, z=0.0, lying=False, turn=0.0):
    parts = [cylinder("drum", 0.40, 1.15, mat, sides=16)]
    for height in (0.0, 0.36, 0.74, 1.09):
        parts.append(cylinder("hoop", 0.425, 0.06, mat, (0, 0, height), sides=16, tone=0.85))
    parts.append(cylinder("bung", 0.06, 0.03, "iron", (0.2, 0.1, 1.15), sides=8))
    made = pixel.join("drum", parts)
    made.location = (x, y, z + (0.40 if lying else 0))
    made.rotation_euler = (math.radians(90 if lying else 0), 0, math.radians(turn))
    return made


def sack(x, y, z=0.0, turn=0.0, mat="cloth"):
    made = pixel.ball("sack", 0.36, mats[mat][0], 2, (x, y, z + 0.17), (0, 0, turn), (1.15, 0.8, 0.55), 0.05)
    return finish(made, mat)


def coil(radius=0.34, turns=4):
    points = []
    for k in range(turns * 12 + 1):
        a = math.tau * k / 12
        level = k // 12
        points.append((math.cos(a) * (radius - 0.02 * (level % 2)), math.sin(a) * (radius - 0.02 * (level % 2)), 0.05 + 0.075 * k / 12))
    return tube("coil", points, 0.045, "rope", 5)


def make_pump():
    x, z = PUMP
    pump = [box("pad", (1.5, 1.2, 0.12), "stone", bevel=0.04), cylinder("base", 0.24, 0.2, "iron", (0, 0, 0.12), sides=10), cylinder("body", 0.14, 1.2, "plate_red", (0, 0, 0.2), sides=10),
            cylinder("top", 0.19, 0.24, "plate_red", (0, 0, 1.38), sides=10, top=0.10),
            tube("spout", [(0, 0, 1.08), (-0.28, -0.12, 1.10), (-0.42, -0.18, 1.0), (-0.44, -0.19, 0.86)], 0.06, "plate_red", 7),
            tube("handle", [(0, 0, 1.52), (0.12, 0.3, 1.60), (0.24, 0.62, 1.36), (0.28, 0.72, 1.12)], 0.035, "iron", 6)]
    group("prop_pump", pump, PUMP, 0)
    trough = [box("low", (1.7, 0.7, 0.12), "plank_dark"), box("a", (1.7, 0.09, 0.42), "plank", (0, 0.32, 0)), box("b", (1.7, 0.09, 0.42), "plank", (0, -0.32, 0)),
              box("c", (0.09, 0.62, 0.42), "plank", (0.8, 0, 0)), box("d", (0.09, 0.62, 0.42), "plank", (-0.8, 0, 0)), box("water", (1.55, 0.58, 0.04), "water", (0, 0, 0.29))]
    group("prop_trough", trough, (x - 1.35, z - 0.35), 78)
    tank = [cylinder("tank", 1.05, 1.9, "plate_teal", (0, 0, 1.35), sides=20), cylinder("lid", 1.12, 0.35, "zinc", (0, 0, 3.25), sides=20, top=0.12)]
    for height in (1.42, 2.2, 3.05):
        tank.append(cylinder("hoop", 1.08, 0.08, "iron", (0, 0, height), sides=20, caps=False))
    for sx in (-1, 1):
        for sy in (-1, 1):
            tank.append(box("leg", (0.17, 0.17, 1.35), "post", (sx * 0.68, sy * 0.68, 0)))
    for turn in (0, 90):
        for side in (-1, 1):
            offset = (0, side * 0.68, 0.62) if turn == 0 else (side * 0.68, 0, 0.62)
            tank.append(box("cross", (1.75, 0.07, 0.12), "post", offset, (0, 28 if turn == 0 else 0, 0) if turn == 0 else (0, 28, 90), base=False))
    tank.append(box("deck", (1.75, 1.75, 0.10), "plank_dark", (0, 0, 1.26)))
    tank.append(tube("pipe", [(-0.6, -0.4, 1.35), (-0.9, -0.7, 1.0), (-1.0, -0.9, 0.12), (-1.3, -1.2, 0.08)], 0.06, "plate", 7))
    group("tall_tank", tank, (x + 1.5, z - 1.9), 24)
    block_box(x + 1.5, z - 1.9, 1.8, 1.8, 24, 0.3)
    block_box(x, z, 1.0, 0.8, 0, 0.3)
    block_box(x - 1.35, z - 0.35, 1.7, 0.7, 78, 0.3)
    for i, (dx, dz) in enumerate(((-0.55, 0.95), (0.95, 0.75))):
        bucket(f"prop_bucket_{i}", x + dx, z + dz)


def bucket(name, x, z, mat="zinc"):
    parts = [cylinder("side", 0.14, 0.32, mat, sides=10, top=0.19, caps=False), cylinder("inside", 0.13, 0.22, "water", sides=10, top=0.165),
             tube("bail", [(-0.19, 0, 0.32), (-0.12, 0.06, 0.46), (0.12, 0.06, 0.46), (0.19, 0, 0.32)], 0.012, "chain", 4)]
    group(name, parts, (x, z), random.uniform(0, 180))


def make_bench():
    x, z = BENCH
    turn = -60.0 + 90.0
    table = [box("top", (3.0, 1.0, 0.12), "plank_pale", (0, 0, 0.90))]
    for sx in (-1.3, 1.3):
        for sy in (-0.38, 0.38):
            table.append(box("leg", (0.14, 0.14, 0.9), "post", (sx, sy, 0)))
    table += [box("shelf", (2.7, 0.8, 0.06), "plank_dark", (0, 0, 0.3)), box("vise", (0.3, 0.26, 0.24), "iron", (-1.1, -0.34, 1.02)),
              cylinder("gear", 0.27, 0.09, "plate", (0.2, 0.05, 1.02), sides=12), cylinder("gear2", 0.17, 0.08, "plate_ochre", (0.62, -0.18, 1.02), sides=10),
              box("anvil", (0.42, 0.18, 0.2), "iron", (-0.35, -0.1, 1.02)), cylinder("pot", 0.12, 0.25, "jar", (1.15, 0.2, 1.02), sides=8),
              cylinder("helmet", 0.26, 0.22, "plate_ochre", (0.95, 0.12, 0.36), sides=12, top=0.18), box("part", (0.5, 0.35, 0.28), "plate_teal", (-0.6, 0, 0.36)),
              box("saw", (0.6, 0.12, 0.02), "zinc", (0.6, 0.28, 1.03), (0, 0, 14))]
    group("prop_workbench", table, BENCH, turn)
    block_box(x, z, 3.0, 1.0, turn, 0.32)
    posts = []
    corners = ((-2.2, 1.2, 2.55), (2.2, 1.2, 2.65), (-2.2, -1.5, 2.15), (2.2, -1.5, 2.1))
    a = math.radians(turn)
    for px, py, height in corners:
        posts.append(box("pole", (0.13, 0.13, height), "post", (px, py, 0), (random.uniform(-2, 2), random.uniform(-2, 2), 0)))
        block_circle(x + px * math.cos(a) - py * math.sin(a), z - (px * math.sin(a) + py * math.cos(a)), 0.02)
    group("tall_awning_posts", posts, BENCH, turn)
    points, faces = [], []
    for r in range(9):
        for c in range(13):
            u, v = c / 12, r / 8
            top = (corners[0][2] * (1 - u) + corners[1][2] * u) * (1 - v) + (corners[2][2] * (1 - u) + corners[3][2] * u) * v
            sag = 0.42 * math.sin(math.pi * u) * math.sin(math.pi * v) + 0.05 * math.sin(u * 19) * v
            points.append((-2.4 + 4.8 * u, 1.35 - 3.0 * v, top - sag + 0.04))
    for r in range(8):
        for c in range(12):
            i = r * 13 + c
            faces.append((i, i + 13, i + 14, i + 1))
    canvas = finish(pixel.mesh("canvas", points, faces, mats["canvas"][0]), "canvas", False)
    group("wall_canvas", [canvas], BENCH, turn)
    wheel = [cylinder("hub", 0.22, 0.5, "plate", sides=10)]
    for k in range(4):
        blade = pixel.box("blade", (0.72, 1.15, 0.09), mats["plate_ochre"][0], (0, 0.78, 0.2), (0, 32, 0), 0.03)
        blade = finish(blade, "plate_ochre")
        bpy.context.view_layer.update()
        blade.matrix_world = Matrix.Rotation(math.tau * k / 4, 4, "Z") @ blade.matrix_world
        wheel.append(blade)
    prop = pixel.join("prop_propeller", wheel)
    prop.location = ground(x - 2.4, z + 2.2, 0.55)
    prop.rotation_euler = (math.radians(62), 0, math.radians(24))
    block_circle(x - 2.4, z + 2.2, 1.0)


def make_ribs():
    for i in range(7):
        x, z = -18.5 + i * 2.55, -14.2 - i * 0.95
        height = 5.8 - abs(i - 2.6) * 0.75
        for side in (-1, 1):
            if (i, side) in ((1, 1), (5, 1), (6, -1)):
                continue
            curve = []
            for k in range(9):
                t = k / 8
                curve.append((0, side * (0.4 + 2.5 * math.sin(t * math.pi * 0.62)), height * t - 0.3))
            group(f"prop_rib_{i}_{side + 1}", [tube("rib", curve, [0.25 - 0.012 * k for k in range(9)], "plank_dark", 6)], (x, z), -20, 0, (0, random.uniform(-5, 5)))
            a = math.radians(-20)
            block_circle(x + side * 0.4 * -math.sin(a) * -1, z - side * 0.4 * math.cos(a), 0.5)
    keel = [box("keel", (0.62, 0.55, 17.5), "plank_dark", (-8.75, 0, 0.1), (0, 90, 0))]
    group("prop_keel", keel, (-10.8, -17.1), -20.4)
    block_box(-10.8, -17.1, 17.5, 0.6, -20.4)


def make_skiff(at, turn):
    points, faces = [], []
    stations = 11
    for i in range(stations):
        t = i / (stations - 1) * 2 - 1
        half = 0.95 * (1 - abs(t) ** 2.6) + 0.02
        high = 0.85 - 0.12 * t * t
        for k in range(9):
            a = math.pi * k / 8
            points.append((t * 2.5, -math.cos(a) * half, math.sin(a) ** 0.7 * high * (0.55 + 0.45 * (1 - abs(t) ** 3))))
    for i in range(stations - 1):
        for k in range(8):
            n = i * 9 + k
            faces.append((n, n + 1, n + 10, n + 9))
    hull = finish(pixel.mesh("hull", points, faces, mats["plate_teal"][0]), "plate_teal")
    bpy.context.view_layer.objects.active = hull
    parts = [hull, box("keel", (4.6, 0.10, 0.14), "post", (0, 0, 0.80))]
    group("prop_skiff", parts, at, turn, 0, (0, 0))
    block_box(*at, 4.6, 1.5, turn, 0.35)


def make_rack(name, at, turn, length=3.4):
    parts = []
    for side in (-1, 1):
        for lean in (-1, 1):
            parts.append(box("leg", (0.09, 0.09, 2.3), "post", (side * length / 2, lean * 0.42, 0), (lean * 11, 0, 0)))
    parts.append(tube("bar", [(-length / 2 - 0.3, 0, 2.18), (0, 0, 2.12), (length / 2 + 0.3, 0, 2.2)], 0.05, "post", 6))
    points, faces, uvs = [], [], []
    for r in range(7):
        for c in range(11):
            u, v = c / 10, r / 6
            points.append((-length / 2 + 0.1 + (length - 0.2) * u, 0.16 * math.sin(u * 9 + v * 2) * v - 0.12 * v, 2.12 - 1.75 * v + 0.16 * math.sin(math.pi * u) * v))
    for r in range(6):
        for c in range(10):
            i = r * 11 + c
            faces.append((i, i + 11, i + 12, i + 1))
            uvs.append([(c / 10 * 2.0, r / 6), (c / 10 * 2.0, (r + 1) / 6), ((c + 1) / 10 * 2.0, (r + 1) / 6), ((c + 1) / 10 * 2.0, r / 6)])
    parts.append(pixel.mesh("net", points, faces, mats["net"][0], uvs))
    for k in range(5):
        u = random.uniform(-0.42, 0.42) * length
        parts.append(finish(pixel.ball("float", 0.11, mats["plate_red"][0], 1, (u, -0.1, random.uniform(0.5, 1.7))), "plate_red"))
    group(name, parts, at, turn)
    block_box(*at, length, 0.7, turn, 0.15)


def make_lamp(index, at):
    parts = [box("pole", (0.13, 0.13, 3.1), "post", rotate=(0, 2, 0)), box("arm", (0.75, 0.08, 0.10), "post", (-0.30, 0, 2.86)), box("foot", (0.5, 0.5, 0.2), "stone", bevel=0.05),
             tube("rope", [(-0.58, 0, 2.86), (-0.58, 0, 2.58)], 0.015, "rope", 4)]
    group(f"prop_pole_{index}", parts, at, 0)
    glass = pixel.ball("glass", 0.21, mats["glass"][0], 2)
    bands = [glass]
    for turn in (0, 60, 120):
        ring = [(math.cos(a) * 0.218, math.sin(a) * 0.218, 0) for a in (math.tau * k / 14 for k in range(15))]
        made = tube("band", ring, 0.013, "rope", 4)
        made.rotation_euler = (math.radians(90), 0, math.radians(turn))
        bands.append(made)
    group(f"lantern_{index}", bands, (at[0] - 0.58, at[1]), 0, 2.38)
    pixel.marker(f"mark_lamp_{index}", ground(at[0] - 0.58, at[1] + 0.05, 2.3))
    block_circle(*at, 0.08)


def make_flags():
    ends = [((-1.2, -3.6), 3.2, (6.6, -5.3), 4.1), ((-8.0, 1.0), 2.8, (-9.4, 4.0), 2.6)]
    colors = ["cloth_red", "cloth", "cloth_ochre", "cloth_blue", "cloth", "canvas"]
    for line, (start, low, end, high) in enumerate(ends):
        rope = []
        for k in range(13):
            t = k / 12
            rope.append(ground(start[0] + (end[0] - start[0]) * t, start[1] + (end[1] - start[1]) * t, low + (high - low) * t - math.sin(math.pi * t) * 0.65))
        parts = [tube("line", rope, 0.016, "rope", 4)]
        count = 11 if line == 0 else 4
        for k in range(count):
            t = (k + 0.5) / count
            i = min(int(t * 12), 11)
            a, b = Vector(rope[i]), Vector(rope[i + 1])
            p = a.lerp(b, t * 12 - i)
            along = (b - a).normalized() * 0.21
            tall = random.uniform(0.42, 0.62)
            sway = random.uniform(-0.12, 0.12)
            cut = random.uniform(-0.1, 0.1)
            shape = [p - along, p + along, p + along * 0.8 + Vector((0, sway, -tall)), p + Vector((cut, sway, -tall * 0.72)), p - along * 0.8 + Vector((0, sway, -tall))]
            mat = colors[k % len(colors)]
            rag = finish(pixel.mesh("rag", [tuple(v) for v in shape], [(0, 1, 2, 3, 4)], mats[mat][0]), mat, False)
            back = finish(pixel.mesh("rag", [tuple(v + Vector((0, 0.012, 0))) for v in shape], [(4, 3, 2, 1, 0)], mats[mat][0]), mat, False)
            top = p.z
            for one in (rag, back):
                pixel.bend(one, lambda co: max(top - co.z - 0.05, 0) * 0.6)
            parts += [rag, back]
        pixel.join(f"prop_flags_{line}", parts)


def make_fence(name, at, turn, count):
    parts = []
    for k in range(count):
        parts.append(box("stake", (0.12, 0.10, random.uniform(0.9, 1.45)), random.choice(["post", "plank", "plank_dark"]), (k * 0.42 - count * 0.21, random.uniform(-0.05, 0.05), 0), (random.uniform(-6, 6), random.uniform(-7, 7), 0)))
    for height in (0.35, 0.8):
        parts.append(box("rail", (count * 0.42, 0.05, 0.10), "plank_dark", (-0.2, -0.08, height), (0, random.uniform(-1.5, 1.5), 0)))
    group(name, parts, at, turn)
    block_box(*at, count * 0.42, 0.2, turn, 0.25)


def make_piles():
    x, z = shop_place(4.0, 5.0)
    group("prop_pile_a", [crate(0.95, 0, 0, 0, 5), crate(0.8, 1.05, 0.15, 0, -14, "plank_dark"), crate(0.7, 0.1, 0.05, 0.97, 30, "plate_teal")], (x, z), 34)
    block_box(x + 0.4, z - 0.25, 2.0, 1.0, 34, 0.3)
    x, z = shop_place(-6.0, 2.6)
    group("prop_pile_b", [barrel(lid="water"), barrel("plank_dark", 0.1, 0.95), drum("plate_ochre", -0.85, 0.35)], (x, z), 30)
    block_circle(x - 0.2, z - 0.35, 0.85)
    x, z = shop_place(-6.0, -1.8)
    group("prop_pile_c", [drum("plate_red"), drum("plate", 0.3, 0.9), drum("plate_teal", -0.2, 2.2, 0, True, 70)], (x, z), 30)
    block_box(x + 0.4, z - 1.1, 1.1, 3.4, 30, 0.2)
    group("prop_pile_d", [sack(0, 0), sack(0.75, 0.1, 0, 20), sack(0.35, 0.06, 0.34, 80), crate(0.8, -0.95, 0.1, 0, 12)], (5.9, 0.0), -12)
    block_box(5.7, -0.05, 2.3, 0.8, -12, 0.25)
    group("prop_pile_e", [drum("plate_ochre"), drum("plate_teal", 0.95, 0.1), drum("plate", 0.5, 0.8), drum("plate_red", -0.3, -1.3, 0, True, 64)], (12.8, 7.4), 10)
    block_circle(13.2, 7.6, 1.2)
    group("prop_pile_f", [crate(1.0, 0, 0, 0, -8, "plank_dark"), crate(0.9, 1.1, 0.2, 0, 16), crate(0.75, 0.4, 0.2, 1.0, 4, "plank_pale"), barrel("plank", -1.0, 0.1)], (-4.4, 9.4), -24)
    block_box(-4.3, 9.3, 3.1, 1.0, -24, 0.25)
    group("prop_coil_0", [coil(), coil(0.24, 2)], (-2.6, 8.3))
    block_circle(-2.6, 8.3, 0.25)
    group("prop_coil_1", [coil(0.42, 5)], (4.6, 1.2))
    block_circle(4.6, 1.2, 0.3)
    for i, (at, mat, turn) in enumerate((((16.6, -3.0), "plate_red", 20), ((18.3, -1.4), "plate_ochre", 80), ((-15.6, 0.5), "plate_red", 140))):
        body = [cylinder("cone", 0.95, 1.5, mat, (0, 0, 0.9), sides=16, top=0.25), cylinder("keel", 0.5, 0.9, mat, sides=16, top=0.95),
                cylinder("belt", 0.99, 0.16, "iron", (0, 0, 0.82), sides=16), tube("eye", [(math.cos(a) * 0.2, 0, 2.5 + math.sin(a) * 0.2) for a in (math.tau * k / 10 for k in range(11))], 0.06, "chain", 6)]
        group(f"prop_buoy_{i}", body, at, turn, 0.55, (74, 0))
        a = math.radians(turn)
        block_circle(at[0] + math.sin(a) * 1.1, at[1] + math.cos(a) * 1.1, 1.3)
    group("prop_spine", [bone_spine()], (-14.5, 13.5), 18)
    block_box(-14.5, 13.5, 6.5, 1.2, 18, 0.2)


def bone_spine():
    parts = []
    for k in range(13):
        size = 0.30 * (1 - abs(k - 5) / 13)
        x = k * 0.5 - 3.0
        parts.append(finish(pixel.ball("knuckle", size, mats["bone"][0], 1, (x, 0.2 * math.sin(k * 0.5), 0.12), rough=0.12), "bone"))
        if 1 <= k <= 9:
            for side in (-1, 1):
                reach = 1.25 * (1 - abs(k - 4.5) / 9)
                parts.append(tube("rib", [(x, 0.2 * math.sin(k * 0.5), 0.15), (x + 0.1, side * reach * 0.6, 0.75 * reach), (x + 0.2, side * reach, 0.35 * reach), (x + 0.24, side * reach * 1.02, -0.05)],
                                  [0.07, 0.07, 0.05, 0.03], "bone", 5))
    return pixel.join("spine", parts)


def is_free(x, z, room=0.2):
    return not any(test(x, z) for test in blocked) and not any(test(x, z) for test in indoor) and path_distance(x, z) > room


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
        rock = finish(pixel.ball(f"rock_{k}", 0.3, mats["stone"][0], 2, scale=(1, 0.8, 0.62), rough=0.10), "stone")
        rocks.append(pixel.library(rock))
    shell = []
    for k in range(9):
        a = math.radians(-60 + k * 15)
        shell.append(pixel.box("rib", (0.028, 0.18, 0.03), mats["bone"][0], (math.sin(a) * 0.09, math.cos(a) * 0.09, 0.0), (0, 0, -math.degrees(a))))
    shell = pixel.library(pixel.join("shell_fan", shell))
    plank = pixel.library(box("scrap_plank", (1.1, 0.16, 0.05), "plank"))
    sheet = pixel.library(box("scrap_sheet", (0.9, 0.6, 0.03), "zinc"))
    ring = pixel.library(cylinder("scrap_ring", 0.3, 0.10, "plate", sides=12, caps=False))
    bone = pixel.library(tube("scrap_bone", [(-0.25, 0, 0.05), (0, 0.03, 0.06), (0.25, 0, 0.05)], [0.055, 0.03, 0.06], "bone", 5))
    kinds = [(rocks, 120, (0.3, 1.0), 0.6), (rocks, 260, (0.10, 0.28), 0.0), ([grass], 150, (0.35, 0.95), 0.9), ([shell], 60, (0.8, 1.4), 0.2),
             ([plank], 30, (0.7, 1.2), 0.5), ([sheet], 16, (0.7, 1.2), 0.8), ([ring], 12, (0.8, 1.1), 0.7), ([bone], 26, (0.7, 1.2), 0.3)]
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
            size = random.uniform(low, high)
            name = f"prop_litter_{index}"
            pixel.place(random.choice(sources), name, ground(x, z, -0.05 * size if sources is rocks else 0.0), (0, 0, random.uniform(0, 360)), size)
            index += 1
    stain = pixel.library(pixel.plane("stain_flat", (1, 1), mats["stain"][0]))
    for i, (x, z, size) in enumerate(((PUMP[0] - 1.1, PUMP[1] + 0.4, 3.4), (BRAZIER[0], BRAZIER[1], 2.6), (BENCH[0] + 1.2, BENCH[1] + 0.8, 2.5), (-1.7, -1.9, 1.6))):
        pixel.place(stain, f"prop_stain_{i}", ground(x, z, 0.015), (0, 0, i * 77), (size, size * 0.9, 1))


def hexagon(name, mat, radius, thick, pieces, height=0.0):
    points, faces = [], []
    for side in range(6):
        a, b = (math.radians(30 + 60 * side), math.radians(90 + 60 * side))
        first, second = Vector((math.cos(a), math.sin(a), 0)), Vector((math.cos(b), math.sin(b), 0))
        for low, high in pieces:
            p, q = first.lerp(second, low), first.lerp(second, high)
            start = len(points)
            points += [tuple(p * radius), tuple(q * radius), tuple(q * (radius - thick)), tuple(p * (radius - thick))]
            faces.append((start, start + 1, start + 2, start + 3))
    return pixel.mesh(name, points, faces, mats[mat][0])


def make_library():
    side = 1 / math.sqrt(3)
    corners = [(0, 0.24), (0.76, 1)]
    pixel.library(hexagon("cursor_walk", "cursor", side * 0.98, 0.10, corners))
    dot = pixel.mesh("dot", [(0.09, 0, 0), (0, 0.09, 0), (-0.09, 0, 0), (0, -0.09, 0)], [(0, 1, 2, 3)], mats["cursor_use"][0])
    pixel.join("cursor_use", [hexagon("use", "cursor_use", side * 0.98, 0.10, corners), dot], True)
    bars = []
    for turn in (35, 145):
        bars.append(pixel.box("bar", (0.62, 0.10, 0.002), mats["cursor_no"][0], (0, 0, 0), (0, 0, turn)))
    pixel.join("cursor_no", [hexagon("no", "cursor_no", side * 0.98, 0.08, [(0, 0.14), (0.86, 1)])] + bars, True)
    pixel.library(pixel.card("flame", 0.95, 1.0, mats["flame"][0]))
    pixel.library(pixel.plane("sheet_floor", (60, 80), mats["sheet"][0], (0, 0, -0.01)))


def hex_place(column, row):
    return column + 0.5 * (row & 1) - COLUMNS / 2, (row - ROWS / 2) * ROW_DEPTH


def neighbours(column, row):
    odd = row & 1
    return [(column + odd, row - 1), (column + 1, row), (column + odd, row + 1), (column + odd - 1, row + 1), (column - 1, row), (column + odd - 1, row - 1)]


def write_level(root):
    names = ["North_East", "East", "South_East", "South_West", "West", "North_West"]
    cells = {}
    for row in range(ROWS):
        for column in range(COLUMNS):
            x, z = hex_place(column, row)
            border = min(column, row, COLUMNS - 1 - column, ROWS - 1 - row) < 2
            shut = border or any(test(x, z) for test in blocked)
            cells[column, row] = "#" if shut else ("o" if any(test(x, z) for test in indoor) else ".")

    def nearest(x, z, wanted):
        return min((h for h in cells if wanted(h)), key=lambda h: math.hypot(hex_place(*h)[0] - x, hex_place(*h)[1] - z))

    start = nearest(0.6, 7.2, lambda h: cells[h] != "#")
    reached, edge = {start}, [start]
    while edge:
        for other in neighbours(*edge.pop()):
            if cells.get(other, "#") != "#" and other not in reached:
                reached.add(other)
                edge.append(other)
    for key, value in cells.items():
        if value != "#" and key not in reached:
            cells[key] = "#"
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
             "Bench": (BENCH, (BENCH[0] + 0.9, BENCH[1] + 1.1), 1), "Lamp": (lamp, shop_place(1.8, 0.3), 1), "Bell": (bell_edge, (BELL[0] - 1.6, BELL[1] + 4.3), 2)}
    lines = ["package game", "", "@(rodata)", "LEVEL_CELLS := [?]string {"]
    lines += [f"  \"{''.join(cells[c, r] for c in range(COLUMNS))}\"," for r in range(ROWS)]
    lines += ["}", "", "@(rodata)", "LEVEL_SPOTS := [Spot_Kind]Spot {"]
    used = {}
    for name, (at, stand, reach) in spots.items():
        stand_hex = nearest(*stand, lambda h: h in reached and h not in used.values())
        used[name] = stand_hex
        at_hex = nearest(*at, lambda h: cells[h] == "#")
        print(f"NOTE {name}: stands {math.hypot(hex_place(*stand_hex)[0] - at[0], hex_place(*stand_hex)[1] - at[1]):.2f} units away")
        lines.append(f"  .{name} = {{hex = {code(stand_hex)}, facing = .{facing(stand_hex, at)}, at = {code(at_hex)}, reach = {reach}}},")
    lines += ["}", "", "@(rodata)", "LEVEL_STARTS := [Actor_Id]Start {"]
    for name, place, way in (("Drifter", (0.4, 6.6), "South_West"), ("Tinker", (-8.9, 7.0), "South_East"), ("Keeper", (6.6, 5.6), "West")):
        lines.append(f"  .{name} = {{hex = {code(nearest(*place, lambda h: h in reached and h not in used.values()))}, facing = .{way}}},")
    behind = nearest(*shop_place(-0.5, -5.6), lambda h: h in reached and cells[h] == ".")
    views = [(-3.5, 0.0), (8.0, -4.0), (-10.5, 4.0), (9.5, 4.0), (-9.0, -11.0), (4.0, 11.0), (1.0, 1.0)]
    lines += ["}", "", f"LEVEL_BEHIND :: Hex{code(behind)}", "", "@(rodata)", "LEVEL_VIEWS := [?]Hex {"]
    lines += [f"  {code(nearest(x, z, lambda h: True))}," for x, z in views]
    lines += ["}", ""]
    with open(os.path.join(root, "src", "game", "level_data.odin"), "w") as file:
        file.write("\n".join(lines))
    print(f"NOTE level: {len(reached)} of {COLUMNS * ROWS} cells are open")


def make(layers):
    random.seed(11)
    make_materials(layers)
    make_ground()
    make_shop()
    make_bell()
    make_chain()
    make_brazier()
    make_pump()
    make_bench()
    make_ribs()
    make_skiff((-14.6, 9.6), 38)
    make_rack("prop_rack_0", (4.6, 11.4), 14)
    make_rack("prop_rack_1", (8.8, 12.2), -22, 2.8)
    for index, at in enumerate(((-1.0, 2.2), (7.9, 8.7), (-6.6, 11.4), (3.2, -3.8), (13.6, -1.6), (0.6, 14.4))):
        make_lamp(index, at)
    make_flags()
    make_fence("prop_fence_0", (-9.5, 13.2), 8, 11)
    make_fence("prop_fence_1", (17.6, 11.2), 62, 10)
    make_fence("prop_fence_2", (-16.8, -4.6), 74, 9)
    make_piles()
    make_litter()
    make_library()
