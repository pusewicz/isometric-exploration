# frozen_string_literal: true

MATERIAL_FILE = File.expand_path("../../assets/scenes/camp/materials.txt", __dir__)
CLIPS = File.expand_path("../../build/wardrobe/clips.json", __dir__)
SMALL = %w[person_metal person_gun person_gun_plate person_stock person_belt person_boots person_skin person_copper person_brass].freeze

File.readlines(MATERIAL_FILE).map(&:split).each do |name, color|
  next unless name.to_s.start_with?("person_")

  Scrapwright.material(name) { base color; game name, tile: SMALL.include?(name) ? 0.5 : 1.3 }
end

Scrapwright.wardrobe "people", clips: CLIPS, detail: 0.55, budget: 5500 do
  material :dark_skin, like: :person_skin, base: "#8a5a3e"
  material :brown_coat, like: :person_hide, base: "#5f4733"

  piece(:head_pale, slot: :head) { use :head, material: :person_skin }
  piece(:head_dark, slot: :head) { use :head, material: :dark_skin, jaw: 1.25, nose: 1.2 }
  piece(:arms_pale, slot: :arms) { mirror { use :arm, material: :person_skin } }
  piece(:arms_dark, slot: :arms) { mirror { use :arm, material: :dark_skin } }
  piece(:hands_pale, slot: :hands) { mirror { use :hand, material: :person_skin } }
  piece(:hands_dark, slot: :hands) { mirror { use :hand, material: :dark_skin } }
  piece(:gloves, slot: :hands) { mirror { use :hand, material: :person_boots, bulk: 1.12 } }

  piece(:shirt, slot: :top, hides: %i[arms]) do
    use :torso, material: :person_shirt
    mirror { use :sleeve, material: :person_shirt }
  end
  piece(:vest, slot: :top) { use :torso, material: :person_belt, bulk: 1.05 }
  piece(:trousers, slot: :legs) { mirror { use :trouser_leg, material: :person_trousers } }
  piece(:work_trousers, slot: :legs) do
    mirror do
      use :trouser_leg, material: :person_wraps, bulk: 1.08
      box :knee_l, size: [0.095, 0.022, 0.12], at: [0.116, -0.098, 0.500], material: :person_hide, bone: :shin_l, bevel: 0.010
    end
  end
  piece(:boots, slot: :feet) { mirror { use :boot, material: :person_belt } }
  piece(:tall_boots, slot: :feet) { mirror { use :boot, material: :person_boots, shaft: 0.33 } }

  { long_coat: [:brown_coat, 0.46, 1.0], oilskin_coat: [:person_oilskin, 0.34, 1.08] }.each do |name, (cloth, length, flare)|
    piece name, slot: :coat, hides: %i[arms] do
      use(:coat, material: cloth, length:, flare:)
      mirror do
        use :sleeve, material: cloth, bulk: 1.12
        loft :cuff_l, material: cloth, bone: :forearm_l, caps: false, steps: 1, shell: 0.008,
                      sections: [[[0.432, -0.020, 1.017], 0.058, 0.059], [[0.462, -0.031, 0.966], 0.060, 0.061]]
      end
    end
  end
  piece :plates, slot: :coat do
    loft :breastplate, material: :person_copper_edge, bone: :chest, sides: 14, gap: 200, shell: 0.008, boxy: 2.5, rotate: [0, 0, 180],
                       sections: [[[0, 0.004, 1.13], 0.172, 0.134], [[0, 0.004, 1.26], 0.198, 0.152], [[0, 0, 1.40], 0.178, 0.142]]
    mirror do
      use :shoulder_plate, material: :person_plate, stud: :person_metal
      sweep :harness, path: [[0.100, -0.137, 1.385], [0.105, -0.06, 1.484], [0.105, 0.05, 1.492], [0.095, 0.130, 1.38]],
                      radius: [0.020, 0.005], sides: 6, material: :person_belt, bone: :chest
    end
  end

  piece(:cap, slot: :hat) { use :cap, material: :person_cap }
  piece :straw_hat, slot: :hat do
    group bone: :head, material: :person_hat, at: [0, 0.008, 1.725], rotate: [-6, 0, 0] do
      lathe :hat, sides: 20, scale: [1, 1.12, 1],
                  profile: [[0, -0.004], [0.196, -0.020], [0.200, -0.008], [0.092, 0.012], [0.088, 0.070], [0.066, 0.105], [0, 0.092]]
    end
  end
  piece :helmet, slot: :hat do
    group bone: :head, material: :person_copper_edge do
      sphere :helmet, radius: [0.098, 0.116, 0.112], sides: 20, rings: 14, at: [0, 0.014, 1.705], dent: 0.004, dent_scale: 14 do
        cut { box size: [0.4, 0.4, 0.2], at: [0, 0, -0.095] }
      end
      sweep :crest, path: [[0, -0.092, 1.745], [0, 0.014, 1.819], [0, 0.125, 1.735]], radius: [0.010, 0.007], sides: 6
    end
  end
  piece(:goggles_up, slot: :eyes) { use :goggles, frame: :person_gun_plate, lens: :person_glass, strap: :person_boots, up: true }
  piece(:goggles, slot: :eyes) { use :goggles, frame: :person_gun_plate, lens: :person_glass, strap: :person_boots }
  piece(:coral_scarf, slot: :neck) { use :scarf, material: :person_scarf }
  piece(:wrap_scarf, slot: :neck) { use :scarf, material: :person_wraps, tail: false }
  piece(:backpack, slot: :back) { use :backpack, material: :person_canvas, trim: :person_belt, roll: :person_blanket }
  piece :belt, slot: :waist do
    use :belt, material: :person_boots, buckle: :person_gun_plate, wide: 0.176, deep: 0.128
    use :pouch, at: [0.095, -0.150, 0.965], rotate: [0, 0, 14], bone: :hips, material: :person_belt, stud: :person_gun_plate
    use :pouch, at: [-0.165, -0.085, 0.965], rotate: [0, 0, -58], bone: :hips, material: :person_belt, stud: :person_gun_plate
  end

  piece :pipe_rifle, slot: :weapon do
    group bone: :weapon do
      extrude :stock, depth: 0.042, material: :person_stock, bevel: 0.007,
                      outline: [[-0.30, -0.105], [-0.29, 0.030], [-0.05, 0.030], [0.08, 0.022], [0.08, -0.028], [0.02, -0.040],
                                [-0.01, -0.10], [-0.05, -0.10], [-0.04, -0.04], [-0.11, -0.05]]
      box size: [0.22, 0.046, 0.062], at: [0.15, 0, 0.018], material: :person_gun, bevel: 0.005
      extrude :fore, depth: 0.044, material: :person_stock, bevel: 0.007,
                     outline: [[0.25, -0.03], [0.25, 0.012], [0.47, 0.012], [0.47, -0.012], [0.44, -0.03]]
      group rotate: [0, 90, 0], material: :person_gun do
        cylinder :barrel, radius: 0.0145, height: 0.50, sides: 12, at: [-0.028, 0, 0.48], material: :person_metal
        cylinder radius: 0.021, height: 0.045, sides: 12, at: [-0.028, 0, 0.72]
        cylinder :scope, radius: 0.018, height: 0.17, sides: 12, at: [-0.086, 0, 0.16]
        cylinder radius: 0.024, height: 0.04, sides: 12, at: [-0.086, 0, 0.25]
      end
      [0.10, 0.22].each { |x| box size: [0.018, 0.022, 0.034], at: [x, 0, 0.058], material: :person_gun }
      extrude depth: 0.028, material: :person_metal, outline: [[0.17, -0.01], [0.225, -0.01], [0.25, -0.12], [0.195, -0.13]]
    end
  end

  outfit :scavenger, :head_pale, :gloves, :shirt, :trousers, :boots, :long_coat, :cap, :goggles_up, :coral_scarf, :backpack, :belt, :arms_pale
  outfit :guard, :head_dark, :arms_dark, :hands_dark, :vest, :work_trousers, :tall_boots, :plates, :helmet, :wrap_scarf, :belt, :pipe_rifle
  outfit :traveller, :head_pale, :arms_pale, :hands_pale, :shirt, :trousers, :tall_boots, :straw_hat, :coral_scarf, :backpack, :belt
  outfit :lookout, :head_dark, :arms_dark, :gloves, :vest, :trousers, :boots, :oilskin_coat, :straw_hat, :goggles, :wrap_scarf, :pipe_rifle
  outfit :worker, :head_dark, :arms_dark, :hands_dark, :vest, :work_trousers, :boots, :cap, :belt
end
