# Dry Fathom

A salvage camp on a dry seabed. All of it is 3D and drawn live, but it looks like a pre-rendered isometric game of the late 1990s:
a fixed camera, a grid of hexagons, figures with six directions and stepped frames, and a small palette of colors.

**Play it in the browser: https://pusewicz.github.io/isometric-exploration/** It needs WebGPU, so use a current Chrome, Edge or Safari.

![The camp by day](web/preview.png)

Click the ground to walk. Hold the middle or right mouse button and drag to turn the camera, and use the wheel to zoom. V also starts this mode and goes back, C makes a slow turn, and C again starts a flight through the camp. Space opens the panel with the time of day, the palette, the resolution and the effects. Escape opens the menu,
which also shows and changes all keys. F1 shows sliders for all values.

## Build

It needs Odin `dev-2026-12a`, Ruby with Rake, CMake, Ninja and `mold`.

- `rake setup` installs the pinned libraries and the shader compiler. Do this first.
- `rake run` starts the game, and loads changes while it runs.
- `rake web:build` and `rake web:serve` build and show the browser version. A push to `main` publishes it.
- `rake` runs lint, tests and build. `rake -T` lists all tasks.

`docs/RESEARCH.md` has the facts about the old technique. The place, the figures, the models, the textures and the sounds are original,
and scripts in `tools` make them. No file of another game is in this repository.

The license is zlib, in `LICENSE`.
