---
name: add-content
description: Lists the files that change together for a new material, texture, sprite, sound, loop, text, language, action, button, shader or setting in this game. Use before you add or rename one of them, and before you change the color, shine or texture of a material.
---

# Add content

`rake` finds each missing part marked "found by". Prove the result with the skill `verify-change`.

## Prop or person

1. Make it in `tools/blender/camp/world.py` or `people.py`, with the shapes of `parts.py`. Close its hexagons with `block_circle` or `block_box`.
2. Run `rake assets:models look:palette`. The script fails if the shop has no way in, and a test fails if a place cannot be reached.
3. A place to use is a value in `SpotKind` in `src/game/level.blood`, a line in `spots` of `write_level`, and a sound in `src/view/sounds.blood`.
4. Look at `rake look:places`.

## Material or texture

1. Material: `rake materials:add NAME=moss LIKE=stone COLOR=#5a6b4c`. It adds a line to `assets/scenes/camp/materials.txt`. A wrong value is found by each build.
2. Use its name in `tools/blender/camp`, as `"stone"` in the other props, and run `rake assets:models`.
3. To choose the values, run `rake run`, press F1 and select it in "Materials". Then write them with `rake materials:change`, because the panel does not change the file.
4. Texture: add its name at the end of `textures.txt` and a procedure with the same name in `tiles.py`. A missing procedure stops `rake assets:models`.
5. Another look for a material that exists: only `rake materials:change NAME=stone COLOR=#5a6b4c`. No export, except for `SCALE` and `SMOOTH`. It changes all things that use the name: search for it in
   `tools/blender/camp` first. If only one of them must change, add a material.
6. After a change, look at it with `rake look`. If the pictures of `rake reference:check` change as you intended, update them on a Mac with `rake reference:update`, and tell it in the pull request with a notice.
   The owner sees the notice and decides when they merge.

## Sprite

1. Add a PNG file in `assets/sprites`, with 8 bits for each of red, green, blue and alpha. Use small letters, digits and `_` in the name. Rake packs it into the atlas.
2. Draw it with `shared.frame_sprite`. `atlas.<NAME>` from `build/atlas` has its place and size. A missing file is found by the compiler. No check finds a sprite that is never drawn.

## Sound or loop

1. Add a WAV file in `assets/sounds`.
2. Add a value in `Sound` and its file in `sound_file` in `src/view/sounds.blood`. A missing one is found by the compiler. A missing file is found by `rake reference:check`.
3. Call `shared.frame_sound` at the event, or `shared.frame_loop` in each frame. A loop fades out when the call stops. The argument `group` selects
   effects, music or interface. No check finds a sound that is never played.

## Text or language

- Text: add a value in `Text` and a line at the same place for each language in `src/view/text.blood`, and increase `TEXTS`. `@` shows the key or button of an action. A missing language is found by the
  compiler. A letter that the font lacks, a wrong number of `%` or `@`, and a text that is too wide are found by a test.
- Language: add it in `Language` in `src/shared/settings.blood`, and a table in `src/view/text.blood`. Draw new letters with `GLYPHS` in `assets/draw.rb` and `rake assets:draw`, and add them in `FONT_EXTRA`
  in `src/view/font.blood`.

## Action, key or button

1. `src/shared/input.blood`: add it in `Action`.
2. `src/engine/platform/bindings.blood`: a default key and a default button. A missing one is found by the compiler, and one that is used two
   times by a test.
3. `src/view/menu.blood`: the item in `Item`, in the same order as `Action`, its text, and the two `case` lines with all actions. A missing item is found by the compiler.
   A wrong order is not found: look at the page Controls.
4. `src/view/text.blood`: its name.
5. `src/game`: use it in the rules.

6. For a button in the console: a place in `COLUMNS` and `ROWS` of `tools/blender/console/console.py`, then `rake assets:console`, and a line in `BUTTON_ACTIONS`
   and `BUTTON_TEXTS` of `src/view/console.blood`. A wrong number of places is found by the compiler.

The type `Input` changes, so stop `rake run` and start it again. It refuses the new library and says so.

## Setting

1. `src/shared/settings.blood`: the field and its default.
2. `src/host/settings.blood`: a line in `settings_format` and in `settings_read`, with the limit. A missing line is found by a test.
3. `src/view/menu.blood`: the item, its text, what a press does, and how the value looks. No check finds a setting that is not in the menu.
4. `src/host/app.blood`: apply it, if the engine needs it.

## Shader or pass

1. Add `<name>.vert.slang` or `<name>.frag.slang` in `src/passes/shaders`. Rake compiles it. A mistake is found by the shader compiler.
2. `src/engine/gpu` has fixed binding sets: vertex uniforms 1, fragment textures 2, fragment uniforms 3. Write them with `vk::binding(slot, set)`, and
   use `TEXTURE_SLOT(n)` for the slot of a texture.
3. Write the pass in its own file in `src/passes`, with the same procedures as `sprite.blood`: create, load, draw, destroy. Give the resource
   counts of the shaders in `gpu.PipelineInfo`. Wrong counts are found only by `rake smoke` and `rake web:check`.
4. Call it in `src/passes/passes.blood`. Only the first pass that draws in a texture uses `.CLEAR`, the next ones `.LOAD`. A depth target
   with `cycle` needs `.CLEAR` or `.DONT_CARE` for depth and for stencil.
5. Put its data in `Picture` in `src/shared/picture.blood`, and fill it in `src/view`.

Do not change `src/engine/renderer` for one pass. If a resource helper is useful for all games, add it in the template.

## Marks

A comment that starts with `GAME:` marks an example part. When you replace the part, tell the person that the mark can go. Do not add marks.
