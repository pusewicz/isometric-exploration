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
    small_first, small_second, small_tone = cells(4, 21, 8)
    edge = second - first
    lumps = noise(14, (16, 8, 4), (1, 0.8, 0.5))
    open_plates = step(0.0, 1.1, noise(8, (128, 64), (1, 0.7)))
    crack = (1 - step(1.2, 5.0, edge)) * open_plates
    fine = (1 - step(0.4, 2.2, small_second - small_first)) * step(0.0, 1.0, noise(12, (64, 32), (1, 1))) * 0.3
    colors = mix(flat("#665f5e"), flat("#706967"), step(-1.2, 1.2, noise(1)))
    colors = shaded(colors, (tone - 0.5) * 0.16 * open_plates + noise(21, (8, 4, 2), (0.5, 0.7, 1)) * 0.03 + lumps * 0.025)
    colors = shaded(colors, step(5, 12, edge) * 0.05 * open_plates)
    colors = mix(colors, flat("#292735"), crack * 0.7 + fine * 0.22)
    return pack(colors, 0.62 + noise(30, (32, 8, 4), (1, 0.5, 0.4)) * 0.05 + lumps * 0.02 - crack * 0.5 - fine * 0.08)


def dust():
    colors = mix(flat("#6d6663"), flat("#78716b"), step(-1.5, 1.5, noise(41, (128, 64, 32, 16), (1, 0.8, 0.6, 0.5))))
    colors = shaded(colors, noise(42, (4, 2), (0.7, 1)) * 0.035)
    first, _, tone = cells(43, 40)
    pebbles = (1 - step(1.0, 2.6, first)) * (tone > 0.72)
    colors = mix(colors, flat("#b3aa9d"), pebbles * 0.25)
    return pack(colors, 0.55 + noise(44, (32, 16, 4), (1, 0.7, 0.4)) * 0.05 + pebbles * 0.1)


def salt():
    _, second, tone = cells(51, 14, 7)
    crust = noise(52, (64, 32, 16, 8, 4), (1, 0.9, 0.8, 0.6, 0.5))
    colors = mix(flat("#7b7572"), flat("#a5a099"), step(-0.8, 1.4, crust))
    colors = shaded(colors, noise(53, (4, 2), (1, 1)) * 0.06 + (tone - 0.5) * 0.08)
    return pack(colors, 0.5 + crust * 0.17)


def gravel():
    first, second, tone = cells(61, 34, 2)
    big_first, big_second, big_tone = cells(62, 13, 3)
    stones = step(0.6, 5.5, second - first) * (tone > 0.35)
    rocks = step(1.5, 9, big_second - big_first) * (big_tone > 0.72)
    height = np.maximum(stones * (0.4 + 0.3 * tone), rocks)
    light = even(np.roll(height, (1, 2), (0, 1)) - np.roll(height, (-1, -2), (0, 1)))
    colors = mix(flat("#45424a"), flat("#77716e"), stones * (0.35 + tone * 0.6))
    colors = mix(colors, mix(flat("#66646a"), flat("#949089"), big_tone), rocks)
    colors = shaded(colors, light * -0.09 + noise(63, (8, 4, 2), (0.5, 0.7, 1)) * 0.08)
    return pack(colors, 0.2 + height * 0.8)




def seam_plate(seed, base, dark, bright, streak, wide=256, tall=170, dots=26):
    rust = noise(seed, (128, 64, 32, 16, 8), (1, 0.9, 0.8, 0.6, 0.5))
    colors = mix(flat(dark), flat(base), step(-1.6, 0.3, rust))
    colors = mix(colors, flat(bright), step(0.5, 1.8, rust + noise(seed + 3, (16, 8, 4), (1, 1, 1)) * 0.6) * 0.85)
    run = stretched(seed + 4, 8, 128) * 0.6 + stretched(seed + 5, 4, 64) * 0.5
    colors = shaded(colors, run * streak + noise(seed + 6, (4, 2), (1, 1)) * 0.07)
    row = (Y // tall).astype(int)
    shift = (row % 2) * (wide // 2)
    u, v = (X + shift) % wide, Y % tall
    v = np.where(row >= SIZE // tall, 60, v)
    tone = np.random.default_rng(seed + 7).random((8, 8))[row % 8, ((X + shift) // wide).astype(int) % 2]
    colors = shaded(colors, (tone - 0.5) * 0.26)
    seam = np.maximum(1 - step(0.8, 3.0, np.minimum(u, wide - u)), 1 - step(0.8, 3.0, np.minimum(v, tall - v)))
    near_u, near_v = np.minimum(u, wide - u), np.minimum(v, tall - v)
    dot_a = np.hypot(near_u - 11, (Y % dots) - dots / 2)
    dot_b = np.hypot(near_v - 11, (X % dots) - dots / 2)
    dot = 1 - step(2.4, 4.4, np.minimum(dot_a, dot_b))
    ring = 1 - step(4.0, 7.0, np.minimum(np.hypot(near_u - 11, (Y % dots) - dots / 2 - 3), np.hypot(near_v - 11, (X % dots) - dots / 2 - 3)))
    colors = mix(colors, flat(dark) * 0.45, seam * 0.9)
    colors = mix(colors, flat(dark) * 0.6, ring * 0.5)
    colors = mix(colors, flat(bright) * 1.15, dot * 0.7)
    return colors, 0.5 + rust * 0.05 - seam * 0.35 + dot * 0.4


def plate():
    return pack(*seam_plate(71, "#8a4f3d", "#4b2f32", "#bd6d50", 0.14))


def iron():
    colors, height = seam_plate(81, "#5f5550", "#33303a", "#a85c43", 0.16, 256, 256, 32)
    growth = step(0.9, 1.7, noise(88, (64, 32, 16, 8, 4), (1, 1, 0.9, 0.8, 0.6)))
    colors = mix(colors, flat("#b1aa9c"), growth * 0.75)
    green = step(0.7, 2.0, noise(89, (128, 64, 16), (1, 1, 0.6)))
    colors = mix(colors, flat("#5d8a7c"), green * 0.75)
    return pack(colors, height + growth * 0.25)


def plank():
    width = 64
    board = (X // width).astype(int)
    random = np.random.default_rng(91)
    tones, offsets = random.random(8), random.integers(0, SIZE, 8)
    wood = stretched(92, 4, 128) * 0.7 + stretched(93, 8, 64) * 0.5
    wood = wood[(Y + offsets[board]) % SIZE, X]
    colors = mix(flat("#584d49"), flat("#9c9080"), step(-1.8, 2.0, wood + (tones[board] - 0.5) * 2.2))
    colors = shaded(colors, noise(94, (4, 2), (1, 1)) * 0.06 + (tones[board] - 0.5) * 0.2)
    u = X % width
    ends = random.integers(0, SIZE, 8)[board]
    gap = np.maximum(1 - step(1.0, 3.4, np.minimum(u, width - u)), 1 - step(1.0, 2.5, np.abs(Y - ends)))
    nail = 1 - step(1.6, 3.2, np.minimum(np.hypot(np.minimum(u, width - u) - 13, (np.abs(Y - ends) - 13)), 99))
    knots = 1 - step(3, 9, cells(95, 7)[0] * np.where(cells(95, 7)[2] > 0.6, 1, 9))
    colors = mix(colors, flat("#211d28"), gap * 0.92 + nail * 0.7 + knots * 0.5)
    return pack(colors, 0.6 + wood * 0.07 - gap * 0.5 - knots * 0.1)


def cloth():
    weave = np.sin(X * math.tau / 16) * np.sin(Y * math.tau / 16)
    thread = stretched(101, 8, 64) * 0.5 + stretched(102, 64, 8) * 0.5
    dirt = noise(103, (128, 64, 32, 16), (1, 0.8, 0.8, 0.6))
    folds = stretched(105, 64, 128) * 0.7 + stretched(106, 32, 128) * 0.4
    values = 0.80 + weave * 0.012 + thread * 0.03 + folds * 0.045 + dirt * 0.035 + noise(104, (16, 8), (1, 1)) * 0.015
    return pack(flat("#ffffff") * values[..., None], 0.5 + weave * 0.02 + thread * 0.02 + folds * 0.14)


def canvas():
    dirt = noise(111, (128, 64, 32, 16, 8), (1, 0.9, 0.7, 0.6, 0.4))
    thread = stretched(112, 4, 32) * 0.5 + stretched(113, 32, 4) * 0.5
    row, column = (Y // 128).astype(int), (X // 171).astype(int)
    tones = np.random.default_rng(114).random((4, 3))[row % 4, column % 3]
    u, v = X % 171, Y % 128
    near = np.minimum(np.minimum(u, 171 - u), np.minimum(v, 128 - v))
    stitch = (np.abs(near - 7) < 1.6) & (((X + Y) // 5) % 2 == 0)
    seam = 1 - step(0.5, 2.5, near)
    colors = mix(flat("#b3aa9e"), flat("#e8e0d2"), step(-1.6, 1.6, dirt))
    colors = mix(colors, flat("#8d6f58"), step(0.6, 2.2, noise(115, (64, 32, 16), (1, 1, 0.7))) * 0.6)
    colors = shaded(colors, thread * 0.06 + (tones - 0.5) * 0.3 - seam * 0.45 - stitch * 0.3)
    return pack(colors, 0.5 + thread * 0.08 - seam * 0.25 + dirt * 0.04)


def leather():
    first, second, tone = cells(121, 40, 3)
    wear = noise(122, (64, 32, 16, 8), (1, 1, 0.8, 0.6))
    values = 0.76 + wear * 0.055 + (tone - 0.5) * 0.08 - (1 - step(0.5, 2.5, second - first)) * 0.12
    return pack(flat("#ffffff") * values[..., None], 0.5 + step(0.5, 5, second - first) * 0.2)


def corrugated():
    wave = np.cos(X * math.tau / 32)
    rust = noise(131, (128, 64, 32, 16, 8), (1, 1, 0.8, 0.6, 0.5)) + stretched(132, 16, 256) * 0.7
    colors = mix(flat("#b3b0a8"), flat("#8f8d8b"), step(-1, 1, noise(133)))
    colors = mix(colors, flat("#ad5b42"), step(0.1, 1.0, rust))
    colors = mix(colors, flat("#5a3030"), step(1.2, 2.3, rust))
    v = Y % 256
    lap = 1 - step(1, 4, np.minimum(v, 256 - v))
    colors = shaded(colors, wave * 0.17 + noise(134, (4, 2), (1, 1)) * 0.06 + stretched(135, 4, 128) * 0.06 - lap * 0.5)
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
    first, second, tone = cells(161, 9, 9)
    values = 0.76 + noise(162, (64, 32, 16, 8, 4, 2), (1, 1, 0.8, 0.7, 0.6, 0.6)) * 0.13
    values -= (1 - step(0.5, 3, second - first)) * 0.25
    return pack(flat("#ffffff") * values[..., None], 0.5 + noise(163, (32, 16, 8), (1, 1, 0.8)) * 0.14)


def paint():
    colors, height = seam_plate(171, "#7c4637", "#37272c", "#b2624a", 0.12, 256, 256, 32)
    flake = noise(172, (128, 64, 32, 16, 8, 4), (1, 0.8, 0.7, 0.6, 0.5, 0.4)) + stretched(173, 8, 64) * 0.35
    kept = step(-0.35, -0.15, flake)
    coat = shaded(flat("#b9b5a8"), noise(174, (32, 8, 4), (1, 0.6, 0.6)) * 0.08 + stretched(175, 4, 128) * 0.07)
    return pack(mix(colors, coat, kept), height + kept * 0.12)


def rope():
    twist = np.sin((X * 2 + Y) * math.tau / 64)
    values = 0.72 + twist * 0.2 + noise(181, (16, 4), (1, 1)) * 0.07
    return pack(flat("#fff4e0") * values[..., None], 0.5 + twist * 0.35)


def stain():
    radius = np.hypot(X - 256, Y - 256) / 256
    edge = radius + noise(191, (128, 64, 32, 16), (1, 0.8, 0.5, 0.3)) * 0.10
    alpha = (edge < 0.70) | ((edge < 0.88) & (noise(192, (8, 4), (1, 1)) > 0.55 + (edge - 0.7) * 6))
    colors = shaded(flat("#35323c"), noise(193, (32, 8, 4, 2), (1, 0.7, 0.7, 0.7)) * 0.10)
    colors = mix(colors, flat("#56504f"), step(0.45, 0.8, edge))
    return pack(colors, alpha.astype(float))


def timber():
    wood = stretched(201, 8, 256) * 0.7 + stretched(202, 4, 128) * 0.4
    split = step(1.5, 2.1, stretched(203, 8, 128))
    colors = mix(flat("#5d534e"), flat("#8f8375"), step(-1.8, 2.0, wood + noise(204, (128, 64), (1, 1)) * 0.5))
    colors = mix(colors, flat("#2a2530"), split * 0.7)
    return pack(colors, 0.55 + wood * 0.05 - split * 0.25)


def rust():
    patches = noise(211, (128, 64, 32), (1, 0.8, 0.4))
    colors = mix(flat("#5a3a37"), flat("#8f5140"), step(-1.2, 1.2, patches))
    colors = mix(colors, flat("#b5694f"), step(1.0, 2.2, patches) * 0.7)
    colors = shaded(colors, noise(212, (16, 8), (1, 0.6)) * 0.05)
    return pack(colors, 0.55 + patches * 0.05)



def make():
    return [globals()[name]() for name in NAMES]
