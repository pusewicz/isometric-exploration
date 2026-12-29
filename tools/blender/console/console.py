import math
import os
import random

import bmesh
import bpy
from mathutils import Vector

ROOT = os.path.realpath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
WIDTH, HEIGHT = 160, 360
DETAIL = 4
TOP, SEGMENT, BOTTOM = (0, 100), (110, 40), (160, 112)
LIP = 6
GLASS_TOP = 96
GLASS = (10, 150)
DIAL = (43, 45)
SWEEP = (195, -15)
LAMPS = [(x, y) for y in (26, 42) for x in (93, 110, 127, 144)]
TRAY = (86, 66, 152, 85)
POINTS_LABEL = (84, 6)
SHELLS_LABEL = (84, 55)
BUTTON = (70, 22)
WIDE_BUTTON = (144, 22)
COLUMNS = (8, 82)
ROWS = (10, 35, 60, 85)
BUTTON_AT = ((0, 274), (72, 274))
WIDE_BUTTON_AT = ((0, 298), (0, 322))
LAMP = 13
LAMP_AT = ((0, 346), (14, 346), (28, 346))
SHELL = (30, 13)
SHELL_AT = ((44, 346), (76, 346))
SHELL_PLACES = ((88, 69), (120, 69))


def rgb(code):
    values = [int(code[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    return tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in values) + (1,)


def noise(tree, scale, detail=3.0, stretch=(1, 1, 1)):
    place = tree.nodes.new("ShaderNodeNewGeometry")
    mapping = tree.nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = stretch
    made = tree.nodes.new("ShaderNodeTexNoise")
    made.inputs["Scale"].default_value = scale
    made.inputs["Detail"].default_value = detail
    tree.links.new(place.outputs["Position"], mapping.inputs["Vector"])
    tree.links.new(mapping.outputs["Vector"], made.inputs["Vector"])
    return made.outputs["Fac"]


def ramp(tree, value, low, high):
    made = tree.nodes.new("ShaderNodeMapRange")
    made.inputs["From Min"].default_value = low
    made.inputs["From Max"].default_value = high
    tree.links.new(value, made.inputs["Value"])
    return made.outputs["Result"]


def mix(tree, amount, first, second):
    made = tree.nodes.new("ShaderNodeMix")
    made.data_type = "RGBA"
    for name, value in (("Factor", amount), ("A", first), ("B", second)):
        socket = next(s for s in made.inputs if s.name == name and s.enabled)
        if isinstance(value, tuple):
            socket.default_value = value
        else:
            tree.links.new(value, socket)
    return next(s for s in made.outputs if s.enabled)


def edges(tree, radius):
    bevel = tree.nodes.new("ShaderNodeBevel")
    bevel.inputs["Radius"].default_value = radius
    place = tree.nodes.new("ShaderNodeNewGeometry")
    dot = tree.nodes.new("ShaderNodeVectorMath")
    dot.operation = "DOT_PRODUCT"
    tree.links.new(bevel.outputs["Normal"], dot.inputs[0])
    tree.links.new(place.outputs["Normal"], dot.inputs[1])
    return ramp(tree, dot.outputs["Value"], 0.985, 0.90)


def surface(name, base, worn, grime, metal=0.0, rough=0.6, wear=(0.60, 0.68), bump=0.25, glow=0.0):
    made = bpy.data.materials.new(name)
    made.use_nodes = True
    tree = made.node_tree
    shader = tree.nodes["Principled BSDF"]
    color = mix(tree, ramp(tree, noise(tree, 0.05), 0.42, 0.72), rgb(base), rgb(grime))
    color = mix(tree, ramp(tree, noise(tree, 0.16, 5), *wear), color, rgb(worn))
    color = mix(tree, edges(tree, 1.0), color, rgb(worn))
    tree.links.new(color, shader.inputs["Base Color"])
    shader.inputs["Metallic"].default_value = metal
    shader.inputs["Roughness"].default_value = rough
    if glow > 0:
        shader.inputs["Emission Color"].default_value = rgb(base)
        shader.inputs["Emission Strength"].default_value = glow
    if bump > 0:
        relief = tree.nodes.new("ShaderNodeBump")
        relief.inputs["Strength"].default_value = bump
        relief.inputs["Distance"].default_value = 1.5
        tree.links.new(noise(tree, 0.35, 4), relief.inputs["Height"])
        tree.links.new(relief.outputs["Normal"], shader.inputs["Normal"])
    return made


def finish(name, bm, mat, smooth=False):
    data = bpy.data.meshes.new(name)
    bm.to_mesh(data)
    bm.free()
    data.materials.append(mat)
    if smooth:
        data.shade_smooth()
    made = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(made)
    return made


def plate(name, box, low, high, mat, bevel=1.0, hole=None):
    left, top, right, bottom = box
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    bmesh.ops.scale(bm, vec=(right - left, bottom - top, high - low), verts=bm.verts)
    bmesh.ops.translate(bm, vec=((left + right) / 2, -(top + bottom) / 2, (low + high) / 2), verts=bm.verts)
    if bevel > 0:
        rim = [e for e in bm.edges if any(v.co.z > (low + high) / 2 for v in e.verts)]
        bmesh.ops.bevel(bm, geom=rim, offset=bevel, segments=2, affect="EDGES", profile=0.5)
    return finish(name, bm, mat)


def disk(name, at, radius, low, high, mat, top=None, sides=48):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=radius, radius2=top or radius, depth=high - low)
    bmesh.ops.translate(bm, vec=(at[0], -at[1], (low + high) / 2), verts=bm.verts)
    return finish(name, bm, mat)


def ring(name, at, radius, thick, height, mat, sides=64):
    bpy.ops.mesh.primitive_torus_add(major_radius=radius, minor_radius=thick, major_segments=sides, minor_segments=12, location=(at[0], -at[1], height))
    made = bpy.context.object
    made.name = name
    made.data.materials.append(mat)
    made.data.shade_smooth()
    return made


def dome(name, at, radius, height, mat, flat=0.6):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=radius, location=(at[0], -at[1], height), segments=24, ring_count=12)
    made = bpy.context.object
    made.scale.z = flat
    made.data.materials.append(mat)
    made.data.shade_smooth()
    return made


def rod(name, start, end, radius, mat, top=None, sides=24):
    a, b = (Vector((p[0], -p[1], p[2])) for p in (start, end))
    bpy.ops.mesh.primitive_cone_add(radius1=radius, radius2=top or radius, depth=(b - a).length, vertices=sides, location=(a + b) / 2,
                                    rotation=(b - a).to_track_quat("Z", "Y").to_euler())
    made = bpy.context.object
    made.name = name
    made.data.materials.append(mat)
    made.data.shade_smooth()
    return made


def make_materials():
    return {
        "body": surface("body", "#46645f", "#8d4a35", "#2f4450", rough=0.55),
        "well": surface("well", "#1f2738", "#4a3436", "#171c2b", rough=0.8),
        "brass": surface("brass", "#b08a4c", "#dcc084", "#5f7f70", metal=0.55, rough=0.42, wear=(0.62, 0.75)),
        "iron": surface("iron", "#4d5262", "#8f8a86", "#343a4d", metal=0.4, rough=0.5),
        "glass": surface("glass", "#121829", "#151c30", "#10141f", rough=0.35, bump=0.0),
        "face": surface("face", "#cfc6ae", "#b7a686", "#bdb193", rough=0.8, bump=0.05),
        "ink": surface("ink", "#262b3d", "#262b3d", "#262b3d", bump=0.0),
        "danger": surface("danger", "#b4513a", "#b4513a", "#a0442f", bump=0.0),
        "button": surface("button", "#4c5c69", "#a59a8a", "#3b4a5c", rough=0.5, wear=(0.66, 0.74), bump=0.12),
        "shell": surface("shell", "#a83f2c", "#c9644a", "#8a3226", rough=0.45, bump=0.05),
        "lit": surface("lit", "#ffc65a", "#ffe2a0", "#ffb03c", bump=0.0, glow=0.9),
        "spend": surface("spend", "#ff6b45", "#ffa07c", "#f2522f", bump=0.0, glow=0.8),
        "dark": surface("dark", "#3a3d4b", "#4f5360", "#2d3040", rough=0.25, bump=0.0),
    }


def rivets(places, m, height=3.0, radius=1.9):
    for place in places:
        disk("washer", place, radius + 0.7, height - 0.6, height + 0.1, m["iron"], sides=20)
        dome("rivet", place, radius, height, m["brass"])


def make_back(m):
    plate("back", (0, 0, WIDTH, sum(BOTTOM)), -3, -1, m["well"], bevel=0)
    rod("pipe", (3, 0, 3), (3, sum(BOTTOM), 3), 2.9, m["brass"])


def make_top(m):
    start, end = 0, GLASS_TOP
    plate("top", (0, start, WIDTH, end - LIP), 0, 3, m["body"])
    x, y = DIAL
    disk("flange", DIAL, 37, 3, 4.6, m["iron"], top=36)
    for index in range(8):
        turn = math.tau * (index + 0.5) / 8
        bolt = (x + 33.6 * math.cos(turn), y + 33.6 * math.sin(turn))
        disk("nut", bolt, 2.3, 4.6, 6.4, m["brass"], sides=6)
    ring("rim", DIAL, 29.2, 2.6, 5.4, m["brass"])
    disk("face", DIAL, 28.4, 4.6, 5.0, m["face"])
    first, last = (math.radians(a) for a in SWEEP)
    for index in range(17):
        turn = first + (last - first) * index / 16
        long = index % 4 == 0
        ahead = (math.cos(turn), -math.sin(turn))
        inner, outer = (18.5 if long else 21), 24.5
        rod("tick", (x + ahead[0] * inner, y + ahead[1] * inner, 5.0), (x + ahead[0] * outer, y + ahead[1] * outer, 5.0),
            0.75 if long else 0.5, m["danger"] if index <= 4 else m["ink"], sides=8)
    plate("points", (84, 17, 153, 51), 2.4, 3.8, m["iron"])
    for lamp in LAMPS:
        disk("socket", lamp, 6.8, 3.8, 4.4, m["well"])
        ring("collar", lamp, 6.6, 1.0, 4.4, m["brass"], sides=32)
    left, top, right, bottom = TRAY
    plate("tray", (left - 2, top - 2, right + 2, bottom + 2), 2.4, 4.6, m["iron"])
    plate("tray_well", (left, top, right, bottom), 4.4, 4.7, m["well"], bevel=0)
    rivets([(153, 6), (13, 7), (13, 84)], m)
    plate("lip_top", (6, end - LIP, 154, end), 0, 6, m["iron"], bevel=1.6)


def make_segment(m):
    start, end = GLASS_TOP, BOTTOM[0]
    left, right = GLASS
    plate("glass", (left, start, right, end), 0, 0.6, m["glass"], bevel=0)
    plate("frame_left", (6, start, left, end), 0, 6, m["iron"], bevel=1.2)
    plate("frame_right", (right, start, 154, end), 0, 6, m["iron"], bevel=1.2)
    plate("side", (153, start - LIP - 1, WIDTH, end + LIP + 1), 0, 3, m["body"], bevel=0)
    middle = SEGMENT[0] + SEGMENT[1] / 2
    rod("clamp", (3, middle - 2.5, 3), (3, middle + 2.5, 3), 3.4, m["iron"])
    dome("stud", (157, middle), 1.6, 3, m["brass"])


def make_bottom(m):
    start, size = BOTTOM
    end = start + size
    plate("lip_bottom", (6, start, 154, start + LIP), 0, 6, m["iron"], bevel=1.6)
    plate("bottom", (0, start + LIP, WIDTH, end), 0, 3, m["body"])
    for row in ROWS[:3]:
        for column in COLUMNS:
            box = (column - 1, start + row - 1, column + BUTTON[0] + 1, start + row + BUTTON[1] + 1)
            plate("well", box, 2.9, 3.1, m["well"], bevel=0)
    row = ROWS[3]
    plate("well", (COLUMNS[0] - 1, start + row - 1, COLUMNS[0] + WIDE_BUTTON[0] + 1, start + row + WIDE_BUTTON[1] + 1), 2.9, 3.1, m["well"], bevel=0)
    rivets([(156.5, start + 33.5), (156.5, start + 58.5), (156.5, start + 83.5)], m, radius=1.4)


def make_button(left, top, size, pressed, m):
    height = 2.0 if pressed else 7.0
    plate("button", (left, top, left + size[0], top + size[1]), 0, height, m["button"], bevel=0.7 if pressed else 2.8)


def make_parts(m):
    for index, pressed in enumerate((False, True)):
        make_button(*BUTTON_AT[index], BUTTON, pressed, m)
        make_button(*WIDE_BUTTON_AT[index], WIDE_BUTTON, pressed, m)
    for (left, top), name in zip(LAMP_AT, ("lit", "spend", "dark")):
        dome("lamp", (left + LAMP / 2, top + LAMP / 2), 5.4, 0, m[name], flat=0.7)
    for (left, top), loaded in zip(SHELL_AT, (True, False)):
        middle = top + SHELL[1] / 2
        if loaded:
            rod("hull", (left + 9, middle, 0), (left + 29, middle, 0), 5.2, m["shell"])
            rod("head", (left + 1.5, middle, 0), (left + 9.5, middle, 0), 5.5, m["brass"])
            rod("base", (left + 0.4, middle, 0), (left + 1.9, middle, 0), 6.0, m["brass"])
        else:
            plate("empty", (left + 1, top + 1, left + 29, top + 12), -1, -0.4, m["dark"], bevel=0)


def light(name, turn, energy, color, angle):
    data = bpy.data.lights.new(name, "SUN")
    data.energy = energy
    data.color = color
    data.angle = math.radians(angle)
    made = bpy.data.objects.new(name, data)
    made.rotation_euler = [math.radians(a) for a in turn]
    bpy.context.scene.collection.objects.link(made)


def render():
    scene = bpy.context.scene
    light("sun", (-38, -42, 0), 3.4, (1.0, 0.93, 0.82), 12)
    light("sky", (35, 30, 0), 0.7, (0.62, 0.72, 1.0), 60)
    world = bpy.data.worlds.new("world")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.42, 0.50, 0.68, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.75
    scene.world = world
    camera = bpy.data.cameras.new("camera")
    camera.type = "ORTHO"
    camera.ortho_scale = HEIGHT
    camera.clip_end = 500
    eye = bpy.data.objects.new("camera", camera)
    eye.location = (WIDTH / 2, -HEIGHT / 2, 200)
    scene.collection.objects.link(eye)
    scene.camera = eye
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 48
    scene.cycles.seed = 7
    scene.cycles.use_denoising = False
    scene.cycles.pixel_filter_type = "BOX"
    scene.cycles.filter_width = 1.0
    scene.render.film_transparent = True
    scene.render.resolution_x = WIDTH * DETAIL
    scene.render.resolution_y = HEIGHT * DETAIL
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = "Standard"
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.filepath = os.environ["CONSOLE_RAW"]
    bpy.ops.render.render(write_still=True)


def pair(values):
    return "{" + ", ".join(str(value) for value in values) + "}"


def write_layout():
    lines = ["package view", ""]
    for name, value in (("CONSOLE_SHEET", (WIDTH, HEIGHT)), ("CONSOLE_GLASS", GLASS), ("CONSOLE_DIAL", DIAL), ("CONSOLE_BUTTON", BUTTON),
                        ("CONSOLE_WIDE_BUTTON", WIDE_BUTTON), ("CONSOLE_LAMP", (LAMP, LAMP)), ("CONSOLE_SHELL", SHELL),
                        ("CONSOLE_POINTS_LABEL", POINTS_LABEL), ("CONSOLE_SHELLS_LABEL", SHELLS_LABEL)):
        lines.append(f"{name} :: [2]f32{pair(value)}")
    for name, (start, size) in (("CONSOLE_TOP", TOP), ("CONSOLE_SEGMENT", SEGMENT), ("CONSOLE_BOTTOM", BOTTOM)):
        lines.append(f"{name} :: Box{{{{0, {start}}}, {{{WIDTH}, {size}}}}}")
    lines.append(f"CONSOLE_SWEEP :: [2]f32{pair(SWEEP)}")
    buttons = [(column, row) for row in ROWS[:3] for column in COLUMNS] + [(COLUMNS[0], ROWS[3])]
    corners = [(x - LAMP // 2, y - LAMP // 2) for x, y in LAMPS]
    for name, places in (("CONSOLE_BUTTONS", buttons), ("CONSOLE_LAMPS", corners), ("CONSOLE_SHELLS", SHELL_PLACES),
                         ("CONSOLE_BUTTON_STATES", BUTTON_AT), ("CONSOLE_WIDE_BUTTON_STATES", WIDE_BUTTON_AT),
                         ("CONSOLE_LAMP_STATES", LAMP_AT), ("CONSOLE_SHELL_STATES", SHELL_AT)):
        lines += ["", "@(rodata)", f"{name} := [?][2]f32{{{', '.join(pair(place) for place in places)}}}"]
    with open(os.path.join(ROOT, "src", "view", "console_data.odin"), "w") as file:
        file.write("\n".join(lines) + "\n")


bpy.ops.wm.read_factory_settings(use_empty=True)
random.seed(7)
materials = make_materials()
make_back(materials)
make_top(materials)
make_segment(materials)
make_bottom(materials)
make_parts(materials)
write_layout()
render()
