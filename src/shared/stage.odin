package shared

MAX_INSTANCES :: 4096
MAX_LIGHTS :: 24
MAX_PALETTE :: 256
FIRE_COLORS :: 5
FLAME_SHADES :: 10
LOOK_VALUES :: 16
GUST_WAVES :: 4
MAX_SAMPLES :: 4

Light :: struct {
  position: [3]f32,
  radius:   f32,
  color:    [3]f32,
  shadow:   f32,
}

Instance_Flag :: enum u32 {
  Billboard,
  No_Shadow,
  Only_Shadow,
  Cut,
  Only_Rain,
  Blended,
  Glowing,
  Outlined,
  Ghostly,
  Spilled,
}

Instance_Flags :: bit_set[Instance_Flag;u32]

Instance :: struct {
  rows:   [3][4]f32,
  tint:   [4]f32,
  id:     f32,
  phase:  f32,
  custom: f32,
  tween:  f32,
  flags:  Instance_Flags,
  mesh:   u32,
}

Cut :: struct {
  on:     bool,
  at:     [3]f32,
  radius: [2]f32,
}

Room :: struct {
  open:   bool,
  center: [2]f32,
  along:  [2]f32,
  half:   [2]f32,
  height: f32,
}

Clouds :: struct {
  cover: f32,
  light: f32,
  drift: [2]f32,
}

Rain :: struct {
  amount:   f32,
  drips:    f32,
  slant:    [2]f32,
  wetness:  f32,
  darkness: f32,
  shine:    f32,
  mirror:   f32,
}

Gust_Wave :: struct {
  along: [2]f32,
  phase: f32,
  power: f32,
}

Wind :: struct {
  way:       [2]f32,
  strength:  f32,
  travelled: f32,
  edges:     [2]f32,
  waves:     [GUST_WAVES]Gust_Wave,
}

Water :: struct {
  on:   bool,
  low:  [3]f32,
  high: [3]f32,
  sky:  [3]f32,
}

Sweep :: struct {
  power:  f32,
  lamps:  f32,
  sky:    f32,
  bounce: f32,
  reach:  f32,
}

Rays :: struct {
  power:    f32,
  softness: f32,
}

Ghost_Box :: struct {
  low:  [3]f32,
  high: [3]f32,
}

Turn :: struct {
  yaw:  f32,
  tilt: f32,
  zoom: f32,
}

Stage :: struct {
  waiting:          bool,
  needed:           Model_Parts,
  wanted:           Model_Parts,
  scene:            Scene_Id,
  resolution:       Resolution,
  samples:          int,
  center:           [2]f32,
  turned:           bool,
  potato:           bool,
  turn:             Turn,
  focus:            [3]f32,
  distance:         f32,
  perspective:      f32,
  haze:             f32,
  time:             f32,
  beat:             f32,
  fade:             f32,
  sun:              [3]f32,
  sun_color:        [3]f32,
  ambient_up:       [3]f32,
  ambient_down:     [3]f32,
  outside:          [3]f32,
  shadow_radius:    f32,
  occlusion_radius: f32,
  occlusion:        f32,
  cut:              Cut,
  room:             Room,
  clouds:           Clouds,
  rain:             Rain,
  wind:             Wind,
  dust:             f32,
  mist:             Mist,
  tracks:           Tracks,
  water:            Water,
  sweep:            Sweep,
  rays:             Rays,
  ghost:            Ghost_Box,
  gas:              Gas,
  cloths:           [CLOTHS]Cloth,
  features:         Features,
  look:             [LOOK_VALUES]f32,
  materials:        [MAX_MATERIALS][2]u32,
  palette_fixed:    int,
  palette_ghost:    int,
  palette:          [dynamic; MAX_PALETTE][3]u8,
  lights:           [dynamic; MAX_LIGHTS]Light,
  instances:        [dynamic; MAX_INSTANCES]Instance,
}

stage_clear :: proc(stage: ^Stage) {
  clear(&stage.palette)
  clear(&stage.lights)
  clear(&stage.instances)
  stage.waiting = false
  stage.needed = {}
  stage.wanted = {}
  stage.scene = .Camp
  stage.resolution = .Normal
  stage.samples = 1
  stage.center = {}
  stage.turned = false
  stage.potato = false
  stage.turn = {}
  stage.focus = {}
  stage.distance = 0
  stage.perspective = 0
  stage.haze = 0
  stage.time = 0
  stage.beat = 0
  stage.fade = 1
  stage.sun = {-0.4, 0.8, 0.4}
  stage.sun_color = {1, 1, 1}
  stage.ambient_up = {0.5, 0.5, 0.5}
  stage.ambient_down = {0.3, 0.3, 0.3}
  stage.outside = {}
  stage.shadow_radius = 30
  stage.occlusion_radius = 0.6
  stage.occlusion = 0.8
  stage.cut = {}
  stage.room = {}
  stage.clouds = {}
  stage.rain = {}
  stage.wind = {}
  stage.dust = 0
  stage.mist.amount = 0
  stage.tracks.power = 0
  stage.water = {}
  stage.sweep = {}
  stage.rays = {}
  stage.ghost = {}
  stage.gas.power = 0
  stage.cloths = {}
  stage.features = {}
  stage.look = {}
  stage.materials = {}
  stage.palette_fixed = 0
  stage.palette_ghost = 0
}
