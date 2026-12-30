import math

import numpy as np

import pixel

SIZE = 512
NAMES = ["clay", "dust", "salt", "gravel", "plate", "plank", "cloth", "canvas", "leather", "corrugated", "iron", "net",
         "grass", "stone", "paint", "rope", "stain", "timber", "rust"]
LAYER = {name: index for index, name in enumerate(NAMES)}

_axis = np.arange(SIZE)
X, Y = np.meshgrid(_axis, _axis)


def even(values):
    return (values - values.mean()) / max(values.std(), 1e-6)


def noise(seed, cells=(64, 32, 16, 8, 4), weights=(1.0, 0.8, 0.6, 0.5, 0.4)):
    return even(sum(pixel.grain(SIZE, cell, seed + i * 17) * w for i, (cell, w) in enumerate(zip(cells, weights))))


def stretched(seed, across, along):
    source = np.random.default_rng(seed).random((SIZE // along, SIZE // across))
    rows = (Y / along) % source.shape[0]
    columns = (X / across) % source.shape[1]
    r0, c0 = np.floor(rows).astype(int), np.floor(columns).astype(int)
    r, c = rows - r0, columns - c0
    r, c = r * r * (3 - 2 * r), c * c * (3 - 2 * c)
    r1, c1 = (r0 + 1) % source.shape[0], (c0 + 1) % source.shape[1]
    top = source[r0, c0] * (1 - c) + source[r0, c1] * c
    low = source[r1, c0] * (1 - c) + source[r1, c1] * c
    return even(top * (1 - r) + low * r)


def cells(seed, count, warp=0.0):
    random = np.random.default_rng(seed)
    side = SIZE / count
    grid = np.stack(np.meshgrid(np.arange(count), np.arange(count)), -1).reshape(-1, 2)
    points = (grid + 0.5 + (random.random(grid.shape) - 0.5) * 0.9) * side
    tones = random.random(len(points))
    x = X + noise(seed + 5, (32, 16, 8), (1, 0.6, 0.4)) * warp
    y = Y + noise(seed + 9, (32, 16, 8), (1, 0.6, 0.4)) * warp
    first = np.full((SIZE, SIZE), 1e9)
    second = np.full((SIZE, SIZE), 1e9)
    tone = np.zeros((SIZE, SIZE))
    for (px, py), value in zip(points, tones):
        dx = np.abs((x - px + SIZE / 2) % SIZE - SIZE / 2)
        dy = np.abs((y - py + SIZE / 2) % SIZE - SIZE / 2)
        distance = np.hypot(dx, dy)
        closer = distance < first
        second = np.where(closer, first, np.minimum(second, distance))
        tone = np.where(closer, value, tone)
        first = np.where(closer, distance, first)
    return first, second, tone


def mix(a, b, amount):
    amount = np.clip(amount, 0, 1)[..., None]
    return np.asarray(a) * (1 - amount) + np.asarray(b) * amount


def step(low, high, values):
    t = np.clip((values - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def flat(color):
    return np.ones((SIZE, SIZE, 3)) * np.array(pixel.color(color))


def pack(colors, height):
    return np.clip(np.concatenate([colors, np.clip(height, 0, 1)[..., None]], axis=2), 0, 1)


def shaded(colors, amount):
    return colors * np.clip(1 + amount, 0.05, 3)[..., None]


def clay():
    first, second, tone = cells(3, 9, 5)
    edge = second - first
    open_plates = step(0.2, 1.3, noise(8, (128, 64), (1, 0.7)))
    crack = (1 - step(0.8, 4.2, edge)) * open_plates
    lip = (step(3.0, 5.5, edge) - step(6.0, 13.0, edge)) * open_plates
    colors = mix(flat("#635650"), flat("#6c5e57"), step(-1.4, 1.4, noise(1, (128, 64, 32), (1, 0.7, 0.4))))
    colors = shaded(colors, (tone - 0.5) * 0.10 * open_plates + lip * 0.06)
    colors = mix(colors, flat("#352d33"), crack * 0.66)
    return pack(colors, 0.62 + noise(30, (64, 32), (1, 0.5)) * 0.03 + lip * 0.05 - crack * 0.42)


def dust():
    colors = mix(flat("#695a53"), flat("#72635a"), step(-1.6, 1.6, noise(41, (128, 64, 32), (1, 0.7, 0.4))))
    first, _, tone = cells(43, 26)
    pebbles = (1 - step(1.4, 3.0, first)) * (tone > 0.86)
    colors = mix(colors, flat("#978879"), pebbles * 0.35)
    return pack(colors, 0.55 + noise(44, (64, 32), (1, 0.6)) * 0.03 + pebbles * 0.12)


def salt():
    first, second, tone = cells(51, 14, 7)
    crust = noise(52, (128, 64, 32), (0.7, 0.8, 0.45))
    plates = step(0.5, 5.0, second - first)
    colors = mix(flat("#74665f"), flat("#8f8379"), step(-1.0, 1.6, crust))
    colors = mix(flat("#6d605b"), colors, plates)
    colors = shaded(colors, (tone - 0.5) * 0.05)
    return pack(colors, 0.42 + plates * 0.12 + crust * 0.05)


def gravel():
    first, second, tone = cells(61, 26, 2)
    big_first, big_second, big_tone = cells(62, 12, 3)
    stones = step(0.8, 6.0, second - first) * (tone > 0.45)
    rocks = step(1.5, 9, big_second - big_first) * (big_tone > 0.70)
    height = np.maximum(stones * (0.4 + 0.3 * tone), rocks)
    colors = mix(flat("#4c4244"), flat("#73665f"), stones * (0.45 + tone * 0.5))
    colors = mix(colors, mix(flat("#695e5a"), flat("#877a70"), big_tone), rocks)
    return pack(colors, 0.2 + height * 0.8)


def seam_plate(seed, base, dark, bright, streak, wide=256, tall=170, dots=26):
    tarnish = noise(seed, (128, 64, 32), (1, 0.7, 0.35))
    colors = mix(flat(dark), flat(base), step(-2.6, -0.5, tarnish))
    colors = mix(colors, flat(bright), step(0.9, 2.2, tarnish) * 0.55)
    run = stretched(seed + 4, 16, 256) * 0.7 + stretched(seed + 5, 8, 128) * 0.3
    colors = shaded(colors, run * streak * 0.45)
    row = (Y // tall).astype(int)
    shift = (row % 2) * (wide // 2)
    u, v = (X + shift) % wide, Y % tall
    v = np.where(row >= SIZE // tall, 60, v)
    tone = np.random.default_rng(seed + 7).random((8, 8))[row % 8, ((X + shift) // wide).astype(int) % 2]
    colors = shaded(colors, (tone - 0.5) * 0.16)
    near_u, near_v = np.minimum(u, wide - u), np.minimum(v, tall - v)
    near = np.minimum(near_u, near_v)
    seam = 1 - step(1.2, 3.4, near)
    lip = step(3.0, 5.0, near) - step(5.5, 9.0, near)
    dot_a = np.hypot(near_u - 13, (Y % dots) - dots / 2)
    dot_b = np.hypot(near_v - 13, (X % dots) - dots / 2)
    dot = 1 - step(2.8, 4.6, np.minimum(dot_a, dot_b))
    colors = mix(colors, flat(dark) * 0.42, seam * 0.9)
    colors = shaded(colors, lip * 0.14)
    colors = mix(colors, flat(bright) * 1.08, dot * 0.55)
    return colors, 0.5 + tarnish * 0.02 - seam * 0.35 + lip * 0.06 + dot * 0.4


def plate():
    return pack(*seam_plate(71, "#744c41", "#4c3434", "#92634f", 0.14))


def iron():
    colors, height = seam_plate(81, "#5c5a5b", "#3a3840", "#86796f", 0.16, 256, 256, 32)
    green = step(0.6, 1.9, noise(89, (128, 64, 32), (1, 0.8, 0.3)))
    colors = mix(colors, flat("#5a7268"), green * 0.5)
    red = step(1.0, 2.1, noise(88, (128, 64, 32), (1, 0.7, 0.4)))
    colors = mix(colors, flat("#704a3e"), red * 0.6)
    return pack(colors, height)


def plank():
    width = 64
    board = (X // width).astype(int)
    random = np.random.default_rng(91)
    tones, offsets = random.random(8), random.integers(0, SIZE, 8)
    wood = stretched(92, 8, 256) * 0.7 + stretched(93, 16, 128) * 0.5
    wood = wood[(Y + offsets[board]) % SIZE, X]
    colors = mix(flat("#6a5a4e"), flat("#94826d"), step(-2.0, 2.0, wood * 0.7 + (tones[board] - 0.5) * 2.2))
    colors = shaded(colors, (tones[board] - 0.5) * 0.18)
    u = X % width
    ends = random.integers(0, SIZE, 8)[board]
    near = np.minimum(u, width - u)
    gap = np.maximum(1 - step(1.2, 3.8, near), 1 - step(1.0, 2.8, np.abs(Y - ends)))
    lip = step(3.5, 5.5, near) - step(6.0, 10.0, near)
    nail = 1 - step(2.0, 3.6, np.hypot(near - 14, np.abs(Y - ends) - 14))
    colors = shaded(colors, lip * 0.10)
    colors = mix(colors, flat("#2b2326"), gap * 0.88 + nail * 0.6)
    return pack(colors, 0.6 + wood * 0.03 - gap * 0.5 + lip * 0.05)


def cloth():
    folds = stretched(105, 64, 128) * 0.7 + stretched(106, 32, 128) * 0.4
    dirt = noise(103, (128, 64, 32), (1, 0.7, 0.4))
    values = 0.82 + folds * 0.045 + dirt * 0.022
    return pack(flat("#ffffff") * values[..., None], 0.5 + folds * 0.14)


def canvas():
    dirt = noise(111, (128, 64, 32), (1, 0.8, 0.4))
    row, column = (Y // 128).astype(int), (X // 171).astype(int)
    tones = np.random.default_rng(114).random((4, 3))[row % 4, column % 3]
    u, v = X % 171, Y % 128
    near = np.minimum(np.minimum(u, 171 - u), np.minimum(v, 128 - v))
    stitch = (np.abs(near - 8) < 2.0) & (((X + Y) // 6) % 2 == 0)
    seam = 1 - step(0.8, 3.2, near)
    colors = mix(flat("#c0b6a8"), flat("#dfd6c8"), step(-1.8, 1.8, dirt))
    colors = shaded(colors, (tones - 0.5) * 0.16 - seam * 0.38 - stitch * 0.18)
    return pack(colors, 0.5 - seam * 0.25 + dirt * 0.03)


def leather():
    wear = noise(122, (128, 64, 32), (1, 0.8, 0.5))
    values = 0.78 + wear * 0.04
    return pack(flat("#ffffff") * values[..., None], 0.55 + wear * 0.03)


def corrugated():
    wave = np.cos(X * math.tau / 32)
    rust = noise(131, (128, 64, 32), (1, 0.8, 0.4)) + stretched(132, 32, 256) * 0.7
    colors = mix(flat("#a09d97"), flat("#8b8a8a"), step(-1.2, 1.2, noise(133, (128, 64), (1, 0.6))))
    colors = mix(colors, flat("#875f4e"), step(0.9, 1.9, rust) * 0.7)
    colors = mix(colors, flat("#694239"), step(2.0, 3.0, rust) * 0.7)
    v = Y % 256
    lap = 1 - step(1, 5, np.minimum(v, 256 - v))
    colors = shaded(colors, wave * 0.10 - lap * 0.45)
    return pack(colors, 0.5 + wave * 0.3 - lap * 0.2)


def net():
    a, b = (X + Y) % 128, (X - Y) % 128
    near = np.minimum(np.minimum(a, 128 - a), np.minimum(b, 128 - b))
    knot = np.hypot(np.minimum(a, 128 - a), np.minimum(b, 128 - b))
    colors = shaded(flat("#8d7d66"), noise(141, (32, 8, 4), (1, 1, 1)) * 0.16)
    return pack(colors, ((near < 7.5) | (knot < 17)).astype(float))


def grass():
    colors = shaded(flat("#8f7a4c"), noise(151, (16, 8, 4), (1, 1, 1)) * 0.14)
    alpha = np.zeros((SIZE, SIZE))
    random = np.random.default_rng(152)
    height = (SIZE - 1 - Y) / SIZE
    for _ in range(46):
        root, lean, tall = random.uniform(150, 362), random.normal(0, 150), random.uniform(0.45, 0.98)
        t = np.clip(height / tall, 0, 1)
        center = root + lean * t ** 1.7
        width = 9 * (1 - t) ** 0.6 + 1.5
        blade = (np.abs(X - center) < width) & (height < tall)
        tone = random.uniform(0.6, 1.25)
        colors = np.where(blade[..., None], pixel.color("#83714c") * np.array([1]) * tone * (0.65 + 0.45 * t[..., None]), colors)
        alpha = np.maximum(alpha, blade)
    return pack(colors, alpha)


def stone():
    first, second, tone = cells(161, 7, 9)
    lumps = noise(162, (128, 64, 32), (1, 0.8, 0.5))
    values = 0.80 + lumps * 0.05 + (tone - 0.5) * 0.10 - (1 - step(0.8, 4, second - first)) * 0.14
    return pack(flat("#ffffff") * values[..., None], 0.5 + noise(163, (64, 32), (1, 0.7)) * 0.10)


def paint():
    colors, height = seam_plate(171, "#75503f", "#4a3432", "#96664f", 0.12, 256, 256, 32)
    near = np.minimum(np.minimum(X % 256, 256 - X % 256), np.minimum(Y % 256, 256 - Y % 256))
    flake = noise(172, (128, 64, 32, 16), (1, 0.7, 0.5, 0.25)) + step(4, 60, near) * 1.1
    kept = step(-0.62, -0.44, flake)
    coat = shaded(flat("#bab5a8"), noise(174, (128, 64), (1, 0.6)) * 0.04 + stretched(175, 16, 256) * 0.03)
    seam = 1 - step(1.2, 3.4, near)
    coat = shaded(coat, -seam * 0.62 + (step(3.0, 5.0, near) - step(5.5, 9.0, near)) * 0.07)
    return pack(mix(colors, coat, kept), height + kept * 0.10)


def rope():
    twist = np.sin((X * 2 + Y) * math.tau / 64)
    values = 0.76 + twist * 0.15
    return pack(flat("#fff4e0") * values[..., None], 0.5 + twist * 0.35)


def stain():
    radius = np.hypot(X - 256, Y - 256) / 256
    edge = radius + noise(191, (128, 64, 32), (1, 0.8, 0.4)) * 0.10
    alpha = edge < 0.74
    colors = mix(flat("#4a4044"), flat("#62564f"), step(0.40, 0.74, edge))
    return pack(colors, alpha.astype(float))


def timber():
    wood = stretched(201, 16, 256) * 0.7 + stretched(202, 8, 256) * 0.4
    split = step(1.7, 2.3, stretched(203, 16, 256))
    colors = mix(flat("#66584d"), flat("#8b7b69"), step(-2.0, 2.0, wood + noise(204, (128, 64), (1, 1)) * 0.4))
    colors = mix(colors, flat("#382e30"), split * 0.6)
    return pack(colors, 0.55 + wood * 0.03 - split * 0.25)


def rust():
    patches = noise(211, (128, 64), (1, 0.6))
    colors = mix(flat("#483f3f"), flat("#6a4c40"), step(-1.4, 1.4, patches))
    return pack(colors, 0.55 + patches * 0.04)


def make():
    return [globals()[name]() for name in NAMES]
