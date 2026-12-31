package shared

MAX_MATERIALS :: 128

Material_Kind :: enum u8 {
  Solid  = 0,
  Water  = 2,
  Unlit  = 3,
  Figure = 4,
  Ground = 8,
  Cutout = 9,
  Flame  = 10,
  Ember  = 11,
  Lamp   = 12,
  Paint  = 13,
  Metal  = 14,
}

Material :: struct {
  name:  string,
  color: [3]u8,
  shine: u8,
  layer: u8,
  kind:  Material_Kind,
  glow:  u8,
}

material_named :: proc(materials: []Material, name: string, guess := 0) -> (index: int, ok: bool) {
  if guess < len(materials) && materials[guess].name == name {
    return guess, true
  }
  for &material, position in materials {
    if material.name == name {
      return position, true
    }
  }
  return 0, false
}

material_bits :: proc(material: Material) -> [2]u32 {
  color := material.color
  return {
    u32(color.r) | u32(color.g) << 8 | u32(color.b) << 16 | u32(material.shine) << 24,
    u32(material.layer) | u32(material.kind) << 8 | u32(material.glow) << 16,
  }
}
