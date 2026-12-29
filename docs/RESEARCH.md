# Research: sprites of a late-1990s isometric RPG

Facts about the technique of the Fallout games, and what this project does with them. No asset, color table or code of those games is in this
project. Nobody opened a file of the game for this research: where only the art files have the number, the table says "uncertain".

`CE` is [fallout2-ce](https://github.com/alexbatalov/fallout2-ce), a reverse-engineered engine, read on 2026-12-29 at `main/src`. Line numbers are of that day.

## View and grid

| Fact | Source | Certain? |
| --- | --- | --- |
| A step on the hexagon grid moves (+32, 0), (±16, ±12) pixels. Rows are 12 pixels apart. | CE [`tile.cc`](https://github.com/alexbatalov/fallout2-ce/blob/main/src/tile.cc) 93 and 103 | yes |
| The hexagon outline is 32 x 16 pixels. | CE `tile.cc` 214, 389 | yes |
| Floor tiles are a second, square grid. Their axes are (48, -12) and (32, 24) pixels. The roof grid is the same, 96 pixels higher. | CE `tile.cc` 1117, 1155 | yes |
| Six directions. 0 is north-east, then clockwise: east, south-east, south-west, west, north-west. | [FRM format, fodev.net](https://fodev.net/files/fo2/frm.html), [FRM format, wiki](https://falloutmods.fandom.com/wiki/FRM_File_Format) | yes |
| The projection is "trimetric (60/30)". | Search summary of a [Tim Cain transcript](https://turbo-wiki.pages.dev/tim-cain/art/tiles-walking-and-projection). The page needs a login, so it is not read. | weak source, but see the calculation |
| The map area had 640 x 480 in mind. | CE `tile.cc` 465 | yes |

### Calculation of the camera

A regular hexagon grid has rows `32 * sqrt(3) / 2 = 27.71` pixels apart. They are 12 pixels apart in the picture. So the ground is shorter by
`12 / 27.71 = 0.433`, and an orthographic camera looks down at `asin(0.433) = 25.66` degrees. With this number the two floor axes become exactly
perpendicular (`48 * 32 - 12 * 24 / 0.433^2 = 0`) and are turned 30 and 60 degrees. This agrees with "60/30". The ground is certain. It is
**uncertain** that the art team rendered upright things with the same camera: the code does not tell the vertical scale.

## Figures

| Fact | Source | Certain? |
| --- | --- | --- |
| Each animation file has its own frames per second. If the value is 0, the engine uses 10. | CE [`art.cc`](https://github.com/alexbatalov/fallout2-ce/blob/main/src/art.cc) 719 | yes |
| Usual values in the files are 8 to 22 frames per second. | wiki above | yes, from the wiki |
| A frame stays `1000 / fps` ms. | CE [`animation.cc`](https://github.com/alexbatalov/fallout2-ce/blob/main/src/animation.cc) 3308 | yes |
| Each frame has a pixel offset from the frame before. When a figure walks, the picture and the position change together, and only then. When the sum of the offsets is as large as the step of the grid, the figure owns the next hexagon, and turns there. The rest of the sum stays. | CE `animation.cc` 2533 to 2650 | yes |
| The frames repeat until the figure is on the goal. Then the animation stops. | same | yes |
| Frame count of the walk: 8 frames for 2 hexagons, 4 for each, at 10 frames per second. | memory only | **uncertain** |
| Run: 8 frames, 2 for each hexagon. | [FOnline forum](https://fodev.net/forum/index.php/topic,28189.0.html), about a fan engine that uses the same art | likely |
| "Use" has one action frame. The effect occurs at that frame. There are versions for the ground, the middle and high. | wiki above, CE `animation.h` 33 | yes, but frame counts are **uncertain** |
| Idle: a figure stands on frame 0. One timer for the whole screen selects one random standing figure in view, which plays its idle animation one time. The wait is `random(0..3 s) + clamp(20 / figures, 1, 7) s`. | CE `animation.cc` 3019 to 3109 | yes |
| Height of a man: about 68 pixels. Woman: about 64. | Measured on the reference picture: the hexagon cursor is 115 pixels wide there and 32 in the game, so the scale is 3.6. The figures are 243 and 231 pixels high. | ± 2 pixels |
| All figures were models that were rendered from six angles. | [NMA forum](https://ns1.nma-fallout.com/threads/how-were-the-fo2-graphics-created.181046), a claim of a fan | **uncertain** |
| The talking heads were clay, scanned, then corrected in LightWave. | [80.lv](https://80.lv/articles/how-original-fallout-s-talking-heads-were-made) | yes, but not the world figures |

## Color

| Fact | Source | Certain? |
| --- | --- | --- |
| One palette of 256 colors for the world. Color 0 is transparent, so sprites have hard edges. | fodev.net above, [PAL format](https://fodev.net/files/fo2/pal.html) | yes |
| The engine changes the colors 229 to 254 all the time: slime 229-232, screens 233-237, slow fire 238-242, fast fire 243-247, shore 248-253, one red pulse 254. | CE [`cycle.cc`](https://github.com/alexbatalov/fallout2-ce/blob/main/src/cycle.cc) 217 to 318, PAL format above | yes |
| Slime, slow fire and shore move 5 times each second, fast fire 7, screens 10, the pulse 30. | CE `cycle.cc` 11 to 14 | yes |
| Night is one intensity for the map, and lamps add light to each hexagon. | CE [`light.cc`](https://github.com/alexbatalov/fallout2-ce/blob/main/src/light.cc) | yes |

## Shadows, roofs and walls

| Fact | Source | Certain? |
| --- | --- | --- |
| Shadows are part of the sprite: short, almost black, with hard edges, always from the same light. | The reference picture | seen, not read |
| When the player is below a roof, a flood fill switches off all connected roof tiles. | CE `tile.cc` 1316, [`object.cc`](https://github.com/alexbatalov/fallout2-ce/blob/main/src/object.cc) 1458 | yes |
| Walls and scenery in front of the player become transparent inside an oval mask, "the egg". It moves with the player. | CE `object.cc` 262, 2950 | yes |

## Values of the reference picture

Brightness from 0 to 255. Bare ground: average 83, standard deviation 7, color (100, 76, 64). Stony ground: 88, deviation 20. Mud wall: 102, 24.
Cloth: 95, 45. The whole picture: 1 % is below 14 and 1 % above 148. So the ground is calm and in the middle, and only things and figures use the ends.

## What this project does

| | Here |
| --- | --- |
| Camera | orthographic, 25.66 degrees, hexagon 32 x 16 pixels, rows 12 pixels apart |
| Directions | 6, and buildings stand on the axes at 30 and 60 degrees |
| Walk | 8 frames, 10 each second, 4 frames for each hexagon: 8 pixels for each frame to the east |
| Idle | the timer above |
| Fire | own colors in 10 slots that move 5 and 7 times each second |
| Roof and walls | the roof goes away as a whole, walls open in an oval |
