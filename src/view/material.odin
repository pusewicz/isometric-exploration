package view

import "core:fmt"

import "../../build/materials"
import "../shared"

@(private = "file")
Part :: struct {
  name: string,
  high: f32,
}

@(private = "file", rodata)
PARTS := [?]Part {
  {"Red", 255},
  {"Green", 255},
  {"Blue", 255},
  {"Shine", 1},
  {"Glow", 1},
  {"Texture", materials.TEXTURES},
}

@(private)
materials_prepare :: proc(c: ^Context, looks: []shared.Material) {
  shown := int(knob(c, "Materials", "Number", 0, 0, f32(len(looks))) + 0.5) - 1
  for &name, index in c.pack.materials {
    text := shared.pack_text(&name)
    found, ok := shared.material_named(looks, text, index)
    fmt.assertf(ok, "materials.txt has no material %s, but the models use it", text)
    look := looks[found]
    if found == shown || is_tweaked(c, look.name) {
      look = material_tweaked(c, look)
    }
    c.stage.materials[index] = shared.material_bits(look)
  }
}

@(private = "file")
is_tweaked :: proc(c: ^Context, name: string) -> bool {
  if c.tweaks == nil || len(c.tweaks.entries) == 0 {
    return false
  }
  for part in PARTS {
    if _, ok := shared.tweaks_find(c.tweaks, shared.knob_key(name, part.name)); ok {
      return true
    }
  }
  return false
}

@(private = "file")
material_tweaked :: proc(c: ^Context, source: shared.Material) -> shared.Material {
  look := source
  texture := f32(look.layer) + 1 if look.layer != shared.NO_LAYER else 0
  initial := [len(PARTS)]f32 {
    f32(look.color.r),
    f32(look.color.g),
    f32(look.color.b),
    f32(look.shine) / 255,
    f32(look.glow) / 255,
    texture,
  }
  values: [len(PARTS)]f32
  for part, index in PARTS {
    values[index] = knob(c, look.name, part.name, initial[index], 0, part.high)
  }
  look.color = {u8(values[0] + 0.5), u8(values[1] + 0.5), u8(values[2] + 0.5)}
  look.shine = u8(values[3] * 255 + 0.5)
  look.glow = u8(values[4] * 255 + 0.5)
  layer := int(values[5] + 0.5) - 1
  look.layer = u8(layer) if layer >= 0 else shared.NO_LAYER
  return look
}
