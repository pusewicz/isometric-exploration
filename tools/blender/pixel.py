import math
import os
import random
import struct

import bmesh
import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector

import overlap

ROOT = os.path.realpath(os.path.join(os.path.dirname(__file__), "..", ".."))
SCENES = os.path.join(ROOT, "assets", "scenes")
NAME_SIZE = 32
MATERIAL_LIMIT = 128
TILE_SCALE = 4.0
TONE_STEPS = 1023
TONE_LIMIT = 2.0
BASIS = Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))
VERTEX = np.dtype([("position", "<f4", 3), ("normal", "i1", 4), ("uv", "<f4", 2), ("tone", "<u4"),
                   ("material", "u1"), ("glow", "u1"), ("bend", "u1"), ("spare", "u1")])
assert VERTEX.itemsize == 32

_baked = []


def color(value):
    if isinstance(value, str):
        value = value.lstrip("#")
        return tuple(int(value[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return tuple(value[:3])


def read_looks(scene):
    with open(os.path.join(SCENES, scene, "materials.txt")) as file:
        head, *rows = [line.split() for line in file if line.strip()]
    looks = {}
    for number, row in enumerate(rows):
        look = dict(zip(head, row, strict=True))
        looks[look["name"]] = {"number": number, "color": color(look["color"]), "smooth": look["smooth"] == "yes",
                               "scale": TILE_SCALE if look["scale"] == "-" else float(look["scale"])}
    assert len(looks) == len(rows) <= MATERIAL_LIMIT, "Two materials have one name, or there are too many"
    return looks


LOOKS = read_looks("camp")


def reset(seed=1):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _baked.clear()
    random.seed(seed)
    np.random.seed(seed)


def material(name):
    made = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    made.diffuse_color = (*LOOKS[name]["color"], 1)
    return made


def _finish(name, bm, mats, at, rotate, scale):
    data = bpy.data.meshes.new(name)
    bm.to_mesh(data)
    bm.free()
    mats = mats if isinstance(mats, (list, tuple)) else [mats]
    for one in mats:
        data.materials.append(one)
    if mats and LOOKS[mats[0].name]["smooth"]:
        data.shade_smooth()
    made = bpy.data.objects.new(name, data)
    made.location = at
    made.rotation_euler = Euler([math.radians(a) for a in rotate])
    made.scale = scale if isinstance(scale, (list, tuple)) else (scale, scale, scale)
    bpy.context.scene.collection.objects.link(made)
    return made


def mesh(name, vertices, faces, mat, uvs=None, at=(0, 0, 0), rotate=(0, 0, 0), scale=1):
    bm = bmesh.new()
    points = [bm.verts.new(v) for v in vertices]
    made = [bm.faces.new([points[i] for i in face]) for face in faces]
    if uvs is not None:
        layer = bm.loops.layers.uv.new("UVMap")
        for face, coordinates in zip(made, uvs):
            for loop, uv in zip(face.loops, coordinates):
                loop[layer].uv = uv
    return _finish(name, bm, mat, at, rotate, scale)


def box(name, size, mat, at=(0, 0, 0), rotate=(0, 0, 0), bevel=0.0, segments=1, base=True):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    if base:
        bmesh.ops.translate(bm, vec=(0, 0, size[2] / 2), verts=bm.verts)
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=segments, affect="EDGES", profile=0.5)
    return _finish(name, bm, mat, at, rotate, 1)


def cylinder(name, radius, height, mat, sides=10, top=None, at=(0, 0, 0), rotate=(0, 0, 0), caps=True, base=True):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=caps, segments=sides, radius1=radius,
                          radius2=radius if top is None else max(top, 0.0001), depth=height)
    if base:
        bmesh.ops.translate(bm, vec=(0, 0, height / 2), verts=bm.verts)
    return _finish(name, bm, mat, at, rotate, 1)


def ball(name, radius, mat, detail=2, at=(0, 0, 0), rotate=(0, 0, 0), scale=1, rough=0.0):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=detail, radius=radius)
    if rough > 0:
        for v in bm.verts:
            v.co *= 1 + random.uniform(-rough, rough)
    return _finish(name, bm, mat, at, rotate, scale)


def plane(name, size, mat, at=(0, 0, 0), rotate=(0, 0, 0), cells=(1, 1), tiles=(1, 1)):
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=cells[0], y_segments=cells[1], size=0.5)
    uv = bm.loops.layers.uv.new("UVMap")
    for face in bm.faces:
        for loop in face.loops:
            loop[uv].uv = ((loop.vert.co.x + 0.5) * tiles[0], (0.5 - loop.vert.co.y) * tiles[1])
    bmesh.ops.scale(bm, vec=(size[0], size[1], 1), verts=bm.verts)
    return _finish(name, bm, mat, at, rotate, 1)


def card(name, width, height, mat, at=(0, 0, 0), rotate=(0, 0, 0)):
    w = width / 2
    return mesh(name, [(-w, 0, 0), (w, 0, 0), (w, 0, height), (-w, 0, height)], [(0, 1, 2, 3)], mat,
                uvs=[[(0, 1), (1, 1), (1, 0), (0, 0)]], at=at, rotate=rotate)


def tube(name, points, radius, mat, sides=6):
    bm = bmesh.new()
    rings = []
    points = [Vector(p) for p in points]
    radii = radius if isinstance(radius, (list, tuple)) else [radius] * len(points)
    for i, point in enumerate(points):
        ahead = (points[min(i + 1, len(points) - 1)] - points[max(i - 1, 0)]).normalized()
        side = ahead.cross(Vector((0, 0, 1)) if abs(ahead.z) < 0.95 else Vector((1, 0, 0))).normalized()
        up = side.cross(ahead)
        rings.append([bm.verts.new(point + (side * math.cos(a) + up * math.sin(a)) * radii[i])
                      for a in (math.tau * k / sides for k in range(sides))])
    for first, second in zip(rings, rings[1:]):
        for k in range(sides):
            bm.faces.new((first[k], first[(k + 1) % sides], second[(k + 1) % sides], second[k]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _finish(name, bm, mat, (0, 0, 0), (0, 0, 0), 1)


def join(name, objects, library_mesh=False):
    bpy.ops.object.select_all(action="DESELECT")
    painted = any(one.data.color_attributes.get("Paint") for one in objects)
    for one in objects:
        if not one.data.uv_layers:
            one.data.uv_layers.new(name="UVMap")
        if painted and not one.data.color_attributes.get("Paint"):
            paint(one, lambda co, normal: 1.0)
    for one in objects:
        if one.data.users > 1:
            one.data = one.data.copy()
        one.select_set(True)
    overlap.separate(objects)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.object.join()
    made = bpy.context.view_layer.objects.active
    made.name = name
    made.data.name = name
    return library(made) if library_mesh else made


def library(made):
    made["library"] = True
    return made


def place(source, name=None, at=(0, 0, 0), rotate=(0, 0, 0), scale=1):
    made = bpy.data.objects.new(name or source.name, source.data)
    made.location = at
    made.rotation_euler = Euler([math.radians(a) for a in rotate])
    made.scale = scale if isinstance(scale, (list, tuple)) else (scale, scale, scale)
    bpy.context.scene.collection.objects.link(made)
    return made


def marker(name, at=(0, 0, 0), rotate=(0, 0, 0)):
    made = bpy.data.objects.new(name, None)
    made.location = at
    made.rotation_euler = Euler([math.radians(a) for a in rotate])
    bpy.context.scene.collection.objects.link(made)
    return made


def paint(made, tone):
    data = made.data
    layer = data.color_attributes.get("Paint") or data.color_attributes.new("Paint", "FLOAT_COLOR", "CORNER")
    for polygon in data.polygons:
        for loop in polygon.loop_indices:
            value = tone(data.vertices[data.loops[loop].vertex_index].co, polygon.normal)
            value = (value, value, value) if isinstance(value, (int, float)) else value
            layer.data[loop].color = (*value, 1)
    return made


def bend(made, amount):
    data = made.data
    layer = data.attributes.get("Bend") or data.attributes.new("Bend", "FLOAT", "POINT")
    for vertex in data.vertices:
        layer.data[vertex.index].value = max(0.0, min(1.0, amount(vertex.co)))
    return made


def normals(made, direction):
    data = made.data
    layer = data.attributes.get("Aim") or data.attributes.new("Aim", "FLOAT_VECTOR", "POINT")
    for vertex in data.vertices:
        layer.data[vertex.index].vector = Vector(direction(vertex.co)).normalized()
    return made


def frames(name, made, count, pose):
    parts = made if isinstance(made, (list, tuple)) else [made]
    poses = []
    for index in range(count):
        pose(index, count)
        bpy.context.view_layer.update()
        graph = bpy.context.evaluated_depsgraph_get()
        poses.append(np.concatenate([_vertices(part, graph, part.matrix_world.copy()) for part in parts]))
    assert len({len(one) for one in poses}) == 1, f"The poses of {name} have different numbers of triangles"
    _baked.append((name, poses))
    for part in parts:
        part["hidden"] = True


def _vertices(made, graph, matrix):
    evaluated = made.evaluated_get(graph)
    data = evaluated.to_mesh()
    data.calc_loop_triangles()
    count = len(data.loop_triangles) * 3
    loops = np.empty(count, np.int32)
    data.loop_triangles.foreach_get("loops", loops)
    corners = np.empty(len(data.loops), np.int32)
    data.loops.foreach_get("vertex_index", corners)
    positions = np.empty(len(data.vertices) * 3, np.float32)
    data.vertices.foreach_get("co", positions)
    normals = np.empty(len(data.loops) * 3, np.float32)
    data.corner_normals.foreach_get("vector", normals)
    slots = np.empty(len(data.loop_triangles), np.int32)
    data.loop_triangles.foreach_get("material_index", slots)
    full = np.array(BASIS @ matrix, np.float64)
    turned = np.array((BASIS @ matrix).to_3x3().inverted_safe().transposed(), np.float64)
    result = np.zeros(count, VERTEX)
    points = positions.reshape(-1, 3)[corners[loops]]
    result["position"] = points @ full[:3, :3].T + full[:3, 3]
    n = normals.reshape(-1, 3)[loops]
    aimed = data.attributes.get("Aim")
    if aimed:
        values = np.empty(len(aimed.data) * 3, np.float32)
        aimed.data.foreach_get("vector", values)
        aims = values.reshape(-1, 3)[corners[loops]]
        n = np.where(np.linalg.norm(aims, axis=1, keepdims=True) > 0.5, aims, n)
    n = n @ turned.T
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
    result["normal"][:, :3] = np.round(n * 127)
    if data.uv_layers.active:
        uv = np.empty(len(data.loops) * 2, np.float32)
        data.uv_layers.active.uv.foreach_get("vector", uv)
        result["uv"] = uv.reshape(-1, 2)[loops]
    tones = np.ones((count, 3), np.float32)
    painted = data.color_attributes.get("Paint")
    if painted:
        values = np.empty(len(painted.data) * 4, np.float32)
        painted.data.foreach_get("color", values)
        values = values.reshape(-1, 4)[:, :3]
        tones = values[loops] if painted.domain == "CORNER" else values[corners[loops]]
    bent = data.attributes.get("Bend")
    if bent:
        values = np.empty(len(bent.data), np.float32)
        bent.data.foreach_get("value", values)
        result["bend"] = np.round(values[corners[loops]] * 255)
    lit = data.attributes.get("Glow")
    if lit:
        values = np.empty(len(lit.data), np.float32)
        lit.data.foreach_get("value", values)
        glow = np.round(values[corners[loops]] * 255)
    slots = np.repeat(slots, 3)
    for index, slot in enumerate(made.material_slots):
        look = LOOKS[slot.material.name]
        mask = slots == index
        result["tone"][mask] = _tones(look["color"], tones[mask])
        result["material"][mask] = look["number"]
        if lit:
            result["glow"][mask] = glow[mask]
    evaluated.to_mesh_clear()
    return result


def _tones(base, tones):
    base = np.round(np.array(base) * 255)
    shades = np.round(np.clip(base.astype(np.float32) / 255 * tones, 0, 1) * 255)
    parts = shades / np.maximum(base, 1)
    assert parts.max(initial=0) <= TONE_LIMIT, "A tone is too bright for its material"
    steps = np.round(parts / TONE_LIMIT * TONE_STEPS).astype(np.uint32)
    return steps[:, 0] | steps[:, 1] << 10 | steps[:, 2] << 20


def _name(text):
    encoded = text.encode()
    assert len(encoded) <= NAME_SIZE, f"{text} is too long"
    return encoded.ljust(NAME_SIZE, b"\0")


def export(scene):
    markers = {made.name.split(".")[0] for made in bpy.context.scene.objects if made.type == "EMPTY"}
    renamed = [made.name for made in bpy.context.scene.objects if "." in made.name and made.name.split(".")[0] in markers]
    assert not renamed, f"A marker shares its name with another object: {renamed[:8]}"
    overlap.check([made for made in bpy.context.scene.objects if made.type == "MESH" and not made.get("library") and not made.get("hidden")])
    bpy.context.view_layer.update()
    graph = bpy.context.evaluated_depsgraph_get()
    entries, chunks, index_chunks, nodes, known = [], [], [], [], {}
    totals = {"vertices": 0, "indices": 0}

    def add(name, poses):
        made = len(entries)
        ids = np.stack([np.unique(vertices, return_inverse=True)[1].reshape(-1) for vertices in poses], axis=1)
        _, corners, inverse = np.unique(ids, axis=0, return_index=True, return_inverse=True)
        inverse = inverse.reshape(-1)
        for index, vertices in enumerate(poses):
            low = vertices["position"].min(axis=0) if len(vertices) else np.zeros(3)
            high = vertices["position"].max(axis=0) if len(vertices) else np.zeros(3)
            entries.append(struct.pack("<32s4I6f", _name(name if index == 0 else f"{name}#{index}"), totals["indices"],
                                       len(inverse), totals["vertices"], len(poses), *low, *high))
            chunks.append(vertices[corners].tobytes())
            totals["vertices"] += len(corners)
        index_chunks.append(inverse.astype("<u4").tobytes())
        totals["indices"] += len(inverse)
        return made

    inverse_basis = BASIS.inverted()
    for made in sorted(bpy.context.scene.objects, key=lambda one: one.name):
        if made.get("hidden"):
            continue
        rows = BASIS @ made.matrix_world @ inverse_basis
        flat = [rows[r][c] for r in range(3) for c in range(4)]
        if made.type == "EMPTY":
            nodes.append(struct.pack("<32si12f", _name(made.name), -1, *flat))
            continue
        if made.type != "MESH":
            continue
        key = made.name if made.modifiers else made.data.name
        if key not in known:
            local = _vertices(made, graph, Matrix())
            known[key] = add(key, [local])
        if not made.get("library"):
            nodes.append(struct.pack("<32si12f", _name(made.name), known[key], *flat))
    for name, poses in _baked:
        add(name, poses)

    folder = os.path.join(SCENES, scene)
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, "models.pack")
    with open(path, "wb") as file:
        file.write(struct.pack("<4s5I", b"PIX3", len(LOOKS), len(entries), len(nodes), totals["vertices"], totals["indices"]))
        for part in (*[_name(name) for name in LOOKS], *entries, *nodes, *chunks, *index_chunks):
            file.write(part)
    print(f"PACK {scene}: {len(entries)} meshes, {len(nodes)} nodes, {totals['vertices']} vertices, "
          f"{totals['indices'] // 3} stored triangles, {os.path.getsize(path) // 1024} KB")


def tiles(scene, layers):
    size = layers[0].shape[0]
    strip = np.concatenate([_rgba(layer, size) for layer in layers], axis=0)
    height = strip.shape[0]
    image = bpy.data.images.new("tiles", size, height, alpha=True)
    image.colorspace_settings.name = "Non-Color"
    image.alpha_mode = "CHANNEL_PACKED"
    image.pixels.foreach_set(np.flipud(strip).astype(np.float32).ravel())
    folder = os.path.join(SCENES, scene)
    os.makedirs(folder, exist_ok=True)
    image.filepath_raw = os.path.join(folder, "textures.png")
    image.file_format = "PNG"
    image.save()
    print(f"TILES {scene}: {len(layers)} layers of {size}")


def _rgba(layer, size):
    assert layer.shape[:2] == (size, size), "All tiles must be square and have one size"
    if layer.shape[2] == 4:
        return layer
    return np.concatenate([layer, np.ones((size, size, 1))], axis=2)


def tile(size, tone="#ffffff"):
    return np.ones((size, size, 4)) * np.array([*color(tone), 1.0])


def grain(size, cell, seed=0):
    source = np.random.default_rng(seed).random((max(size // cell, 1), max(size // cell, 1)))
    count = source.shape[0]
    axis = np.arange(size) / cell
    low = np.floor(axis).astype(int)
    part = axis - low
    part = part * part * (3 - 2 * part)
    low %= count
    high = (low + 1) % count
    a = source[np.ix_(low, low)] * (1 - part)[None, :] + source[np.ix_(low, high)] * part[None, :]
    b = source[np.ix_(high, low)] * (1 - part)[None, :] + source[np.ix_(high, high)] * part[None, :]
    return a * (1 - part)[:, None] + b * part[:, None]


def ramp(values, colors):
    colors = np.array([color(c) for c in colors])
    index = np.clip((values * len(colors)).astype(int), 0, len(colors) - 1)
    return np.concatenate([colors[index], np.ones((*values.shape, 1))], axis=2)
