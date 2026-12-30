# To do

## Questions for the owner

- **Lantern shadows in the morning:** they are off, because with them the GPU time was about 6.0 ms, which is the limit. Without them it is 5.7 ms or less.
  The difference is hard to see. Can they stay off?
- **Look of the mist:** are the thickness, the height and the speed of the drift correct? F1 has sliders for amount and height.
  The speed is `WIND` in `src/view/mist.odin`.
- **Depth of the mist:** the drawing is a volume, but the simulation is a flat grid seen from above, and the shader makes the height.
  Is this sufficient, or must the mist also move up and down?

## Interface on a phone

- Tests on real phones are necessary, mainly for the edges near the camera and the full screen from the Home Screen. Known points:
  - A phone held upright gives half of its width to the console. There the console needs a place at the bottom.
  - The page tells only in English how to add the game to the Home Screen.
  - A touch has no hover, so the cost of a walk does not show before the tap.
  - The camera follows only the drifter. In a small picture, the raider or the drifter is often outside or at the edge in a fight.
    The camera could show the middle between them.

## Balance of the fight

- The bot loses about as many fights as it wins. This is sufficient for a demo. The numbers are at the top of `src/game/fight.odin`, and `rake fights` measures them.

## Gamepad

- A gamepad cannot walk or shoot, because these orders need a pointer. It can only reload, end the turn, move the camera and use the menus.
  It needs a cursor that moves from hexagon to hexagon.

## Linux pictures (on hold, with all work for Linux and Windows)

- `rake smoke:linux` stops at `reference:check`: all five pictures are different from the macOS pictures (10 to 18 % of the pixels). In `play` and `storm`, the mean color difference is below 0.4 %. States and sound are equal.
  Commit 8c32144, before the mist, has the same fault.
- The possible cause is the palette, which can make small differences between drivers larger. This is not proven.
- **Question:** can I test reference pictures with `PALETTE=off`? I recommend this. The alternative is pictures for each system.
- The crash reports on Linux were not tested after the mist, because the task stops before them.

## Shaders

- `FLAME_FIRST` and `FLAME_SHADES` in `scene_camp.slang` repeat values of `src/view/palette.odin` and `src/shared/stage.odin`. Send them with the frame.

## Tools

- Add a Rake task that compares the pictures of all times of day before and after a change.

## Size

- `models.pack` has 49 MB, and about 20 MB after compression. The browser must load it. The 350 poses of the people use about 37 MB of this.
  Each pose stores all values of its vertices. If a clip stores the color, the layer and the texture coordinates once, and a pose stores only a 16-bit position
  and the normal, the file has about 27 MB, and about 12 MB after compression. This is an estimate.
  It needs a second vertex buffer and new references: the texture coordinates of some vertices now change with the pose.

## Speed

- A storm adds about 0.2 ms: rain map 0.11 ms, rain 0.07 ms. Wet surfaces add about 0.25 ms to `Light`.
  The limit is 6.0 ms. A storm takes 5.6 ms by day, 6.3 ms at dusk and at night, when the lamps have shadows, and 7.0 ms in the morning.
- Weather, measured at 2560x1440: the clouds add about 0.1 ms to `Light`, and about 0.1 ms to `Finish` in the morning mist.
  The `Shadow` pass sometimes shows 2.6 ms and not 0.4 ms while other programs use the computer. Measure again before you look for a cause.
- Start with F2 in the game, or `rake speed:gpu`. In the morning, `Finish` takes 1.7 ms, `Occlusion` 1.5 ms and `Light` 1.2 ms of 5.6 ms.
- The building of the frame in the morning takes about 330 us, and the limit is 300 us (`rake speed`). The fire is the cause: about 42 us for each step.
  Pressure takes about 18 us of this, movement 14 us and the push 8 us. Four cells at a time with `#simd` was slower than the checkerboard order.
  `rake speed` puts five steps of the fire in one frame. A game with 60 frames a second has at most two.
