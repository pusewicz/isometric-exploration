from collections import defaultdict
from math import floor

from mathutils import Vector

PLANE_GAP = 0.0008
TILT_GAP = 0.002
SMALLEST_AREA = 0.0004
GROWTH = 0.004
GROUND_HEIGHT = 0.02
MOST_ROUNDS = 40
CELL = 0.5
CELL_DEPTH = 0.01


def _clip(shape, triangle):
    for i in range(3):
        start, end = triangle[i], triangle[(i + 1) % 3]
        edge = (end[0] - start[0], end[1] - start[1])
        kept = []
        for k in range(len(shape)):
            a, b = shape[k], shape[(k + 1) % len(shape)]
            side_a = edge[0] * (a[1] - start[1]) - edge[1] * (a[0] - start[0])
            side_b = edge[0] * (b[1] - start[1]) - edge[1] * (b[0] - start[0])
            if side_a >= 0:
                kept.append(a)
            if (side_a >= 0) != (side_b >= 0):
                part = side_a / (side_a - side_b)
                kept.append((a[0] + (b[0] - a[0]) * part, a[1] + (b[1] - a[1]) * part))
        shape = kept
        if len(shape) < 3:
            return 0.0
    area = 0.0
    for k in range(len(shape)):
        a, b = shape[k], shape[(k + 1) % len(shape)]
        area += a[0] * b[1] - b[0] * a[1]
    return abs(area) / 2


def _planes(objects, scene):
    planes = defaultdict(list)
    for index, made in enumerate(objects):
        data = made.data
        data.calc_loop_triangles()
        matrix = made.matrix_basis
        points = [matrix @ vertex.co for vertex in data.vertices]
        for triangle in data.loop_triangles:
            a, b, c = (points[corner] for corner in triangle.vertices)
            normal = (b - a).cross(c - a)
            if normal.length < 1e-7:
                continue
            normal.normalize()
            if scene and normal.z < -0.7 and max(a.z, b.z, c.z) < GROUND_HEIGHT:
                continue
            key = tuple(round(value * 50) for value in normal)
            planes[key].append((normal.dot(a), normal, index, triangle.polygon_index, (a, b, c)))
    return planes


def find(objects, parted=False):
    found = defaultdict(float)
    for triangles in _planes(objects, parted).values():
        normal = triangles[0][1]
        across = normal.orthogonal().normalized()
        up = normal.cross(across)
        flat = []
        for distance, own, index, polygon, corners in triangles:
            shape = [(corner.dot(across), corner.dot(up)) for corner in corners]
            xs, ys = [p[0] for p in shape], [p[1] for p in shape]
            flat.append((min(xs), max(xs), min(ys), max(ys), distance, own, index, polygon, shape, corners))
        cells = defaultdict(list)
        for one in flat:
            for x in range(floor(one[0] / CELL), floor(one[1] / CELL) + 1):
                for y in range(floor(one[2] / CELL), floor(one[3] / CELL) + 1):
                    cells[x, y, round(one[4] / CELL_DEPTH)].append(one)
                    cells[x, y, round(one[4] / CELL_DEPTH) + 1].append(one)
        for (x, y, depth), members in cells.items():
            for i, a in enumerate(members):
                for b in members[i + 1:]:
                    if a[6:8] == b[6:8] or (parted and a[6] == b[6]) or abs(a[4] - b[4]) > PLANE_GAP:
                        continue
                    if b[0] >= a[1] or a[0] >= b[1] or b[2] >= a[3] or b[3] <= a[2]:
                        continue
                    home = (floor(max(a[0], b[0]) / CELL), floor(max(a[2], b[2]) / CELL), max(round(a[4] / CELL_DEPTH), round(b[4] / CELL_DEPTH)))
                    if home != (x, y, depth) or a[5].dot(b[5]) < 0.99999:
                        continue
                    if min(abs(b[5].dot(corner) - b[4]) for corner in a[9]) > PLANE_GAP + TILT_GAP:
                        continue
                    area = _clip(a[8], b[8])
                    if area > SMALLEST_AREA:
                        found[tuple(sorted((a[6], b[6])))] += area
    return found


def _grow(made):
    points = [vertex.co for vertex in made.data.vertices]
    low = Vector([min(point[axis] for point in points) for axis in range(3)])
    high = Vector([max(point[axis] for point in points) for axis in range(3)])
    middle = (low + high) / 2
    scale = []
    for axis in range(3):
        size = (high[axis] - low[axis]) * abs(made.scale[axis])
        scale.append(1 + GROWTH / size if size > GROWTH else 1)
    for vertex in made.data.vertices:
        vertex.co = middle + Vector([(vertex.co[axis] - middle[axis]) * scale[axis] for axis in range(3)])


def separate(objects, parted=False):
    for _ in range(MOST_ROUNDS):
        later = {pair[1] for pair in find(objects, parted) if pair[0] != pair[1]}
        if not later:
            return
        for index in later:
            _grow(objects[index])


def check(objects):
    separate([made for made in objects if made.data.users == 1], True)
    faults = find(objects, True)
    lines = [f"{objects[a].name} and {objects[b].name}: {area:.4f}" for (a, b), area in sorted(faults.items(), key=lambda one: -one[1])]
    if lines:
        raise SystemExit("Surfaces in the same plane:\n" + "\n".join(lines))
