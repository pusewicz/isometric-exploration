# Dry Fathom

An original isometric scene in the tradition of late-1990s pre-rendered role-playing games: a salvage camp on a dry seabed. All of it is 3D and drawn live, but it looks like a pre-rendered isometric game of the late 1990s:
a fixed camera, a grid of hexagons, figures with six directions and stepped frames, and a small palette of colors.

**Play it in the browser: https://pusewicz.github.io/isometric-exploration/** It needs WebGPU, so use a current Chrome, Edge or Safari.

![The camp by day](web/preview.png)

The game starts with a choice: play alone, or play together on a server. The console on the right shows the state, the time of day and the last events, and its buttons and menus take clicks. Click the ground to walk, or hold Shift and click to run. Move the pointer to an edge of the window to pan the view: C or the next walk brings it back to your character. After some time a raider comes, and a fight in turns starts: click the ground to walk, click the raider to shoot, E reloads and T ends the turn. The row "Raider" of the panel switches this off. Hold the middle mouse button and drag to turn the camera, and use the wheel to zoom. V also starts this mode and goes back, C makes a slow turn, and C again starts a flight through the camp. Space opens the panel with the weather, the palette, the resolution and the effects. F3 moves the time by one hour, for tests: a day takes 24 minutes. The first slider of F1 selects any time. Escape opens the menu,
which also shows and changes all keys. F1, or "Debug" > "Sliders" in the menu, shows sliders for all values, and F2, or "Debug" > "Frame times", shows the time of each part of a frame, with graphs of the last 120 frames. "Debug" > "FPS counter" shows only the frames per second.

## Build

The game, its server and its bots are written in [Blood](https://github.com/anomalyco/blood). It needs Ruby with Rake, CMake, Ninja and a C compiler.

- `rake setup` installs the pinned Blood, the libraries and the shader compiler. Do this first.
- `rake run` starts the game, and loads changes while it runs.
- `rake web:build` and `rake web:serve` build and show the browser version. A push to `main` publishes it.
- `rake build:release` builds the game. It reads its pictures, sounds and shaders from the folder `assets` next to it.
- `rake` runs lint, tests and build. `rake -T` lists all tasks.
- GitHub runs `rake test` and `rake reference:results` on macOS, `rake` on Windows, and builds the server for Linux, for each pull request. See `.github/workflows/tests.yml`. It also runs on `main`, because all pull requests can use the cached tools of `main`.

Pictures and videos need `ffmpeg` and ImageMagick. `rake assets:models` needs Blender 5. The Linux build of the desktop game needs Docker. The browser build needs a clang for `wasm32` and `wasm-ld`: on macOS, `brew install llvm lld`.

On Windows, install Ruby and the Visual Studio Build Tools with the workload "Desktop development with C++", which also has CMake and Ninja, and LLVM 16 or newer. After you install Ruby, open the terminal or VS Code again, or it does not find `rake`. Then the same tasks work: `rake run`, which does not reload changes there, `rake build:release` and `rake package:windows`. `rake server` also works there.

## Play together

Up to 256 people walk in one camp. The server runs the rules, and there is no fight.
All players have the same weather, lightning and time of day. The server changes them, so the panel cannot.

- `rake server` starts a server on port 8020. `PORT` and `SEED` change it.
- Browser: `rake web:serve`, select "Play together", then write a name, select a character and give the address of the server.
- Desktop: "Play together" on the start page or in the menu, or `--join localhost:8020 --name Ada --person Diver`.
- `rake server:bots JOIN=localhost:8020 COUNT=20` sends bots, one process for each.
- `rake server:linux` builds the server for 64-bit Linux: `arm64` for a Raspberry Pi or an ODROID, `amd64` for a PC. `ARCH` selects one. It is one file without dependencies, and needs no Docker.

Enter, Y or the button "Chat" writes a message to all people in the camp. It shows over the head of the player and in the glass of the console. A message has at most 80 letters, and
after three quick messages a player must wait. The server keeps no messages. It has no word filter, and a player cannot block another one.

On Fly.io, `fly apps create <name>` makes an app, and `rake server:deploy APP=<name>` puts the server there. Fly.io has the certificate, so the browser and the
desktop game join with `<name>.fly.dev`. `REGION` and `SIZE` select the place and the machine. The machine stops when nobody plays.
There is only one machine, because the camp is in its memory: a stop or a deploy starts a new camp. Without `APP`, the task uses the server of the page.

A push to `main` publishes the page, and then deploys the server. If the server did not change, it keeps running and nobody is disconnected. If the page fails, the old server stays.
If only the server fails, run the failed job again on GitHub. The secret `FLY_API_TOKEN` of the repository has a deploy token of Fly.io, which can change only this app:

    fly tokens create deploy --app dry-fathom --name github | gh secret set FLY_API_TOKEN --repo pusewicz/isometric-exploration

A player with another version than the server cannot join, and the game tells which side is old. The page offers a button that loads the new version, and the desktop game asks
for an update. If only the page is new, it says that the server still has the older version. The version is `VERSION` in `src/protocol/protocol.blood`.

`PUBLIC_SERVER` in `web/page.js` is the server that the public page suggests. A player can write another one, and the page keeps it.

To play with others over the internet from this computer, run `rake server:tunnel`. It needs `cloudflared` and no account. It prints one link: open it in a browser, or paste it
as the server in the desktop game. Anyone with the link can join. The link works until Ctrl-C, and is new each time.

The address can be `host:port`, or start with `https://`, `wss://`, `http://` or `ws://`. An address without a port uses TLS. A page from `https` can only connect with TLS. The server has
no TLS, so put a proxy with a certificate in front of it. `rake web:serve` sends game connections on to a server on port 8020.

## How the look is made

1. The camera is orthographic with a pitch of 25.66 degrees. The view is 15 hexagons high, and 20 wide beside the console in a 16:9 window. A character then has
   about 13 % of the height. In the Classic mode one hexagon is 24 x 12 pixels, and rows are 9 pixels apart.
2. The picture has 720 lines with 2 x 2 samples for each pixel, or 360 lines with 4 x 4 samples in the Classic mode. Both show the same area, and grow in
   whole steps. A screen with 1080 lines uses 540, because 720 does not fit in whole steps.
3. `finish` makes one pixel from all its samples, so figures and outlines are smooth. Only fire keeps hard edges, because it has its own
   palette colors. Then it selects the nearest of 256 colors, from a table that is drawn when the palette changes. Only slow
   gradients get a weak dither pattern.
4. Paint, bare metal and other surfaces each have their own light. Bare metal mirrors the sky. The light pass adds dust on top, worn edges and
   patches, and the edge of a shadow is softer when the thing that casts it is far away.
5. Ten colors of the palette move for the embers: five at 5 Hz and five at 7 Hz. The flames are a loop of 48 baked frames, drawn 15 times a second
   in ten more colors.
6. The people are real meshes. The rules give them one of six directions and one of the baked poses, ten times a second. Position and
   pose change in the same step.
7. In the morning, mist lies in some areas. A grid of cells simulates it ten times a second: areas feed it, wind and its own weight move it, walls stop
   it, the fire dries it, and people open it when they walk. `finish` draws it as a volume with the shadows of the sun.
8. Gusts of wind cross the camp. They bend the grass, the flags and the fire, and take dust with them when the ground is dry.
   The hanging lamps swing with their light and shadows, and the cloth of the tent and of the awning moves. Box3D calculates them.
   When a shot hits, Box3D also moves the drops of blood. They leave splats on the ground and the walls, which dry, stay for minutes and go in the rain.
9. Each step leaves a print in the ground, and the cat leaves paws. Each hexagon keeps its last four prints. Time and gusts wear them away in about four minutes, and rain in about half a minute.
10. In a dry night, a few fireflies glow over the grass and the pond. Each one has a bloom, lights the ground near it, and shows in the reflection of the pond.
   As the games of that time did, the night then exchanges 16 pale colors of the palette for greens.
11. Northeast of the camp, at the end of a dirt road, is an old cemetery. Its fog stays all day, and a ghost floats through it, tells bad jokes and laughs at them. He is drawn after the light,
   so the graves show through him.
12. East of the camp, a broken road goes to a long chain of mountains, and to the closed door of a bunker. The rock is cut into ledges, and their cliffs face the camera.
    A click on the door starts an alarm: two red lights turn, the door lifts a little, jams in a cloud of dust and falls back.
13. South of the camp lies a piece of an old highway. A small rusted car stands on it, with suitcases on its roof rack, and one of them lies open on the road.
14. Four strangers walk through the camp and talk with each other: a peddler who pulls a boat on wheels, a beggar who owns the sea, a sounder on stilts and a doorman without a house.
   Click one to talk. They want things from each other, and only you can carry them.
15. The roof goes when the drifter is in the shop. Walls and other high things fade away around the drifter.
   Behind a lower thing, such as crates, a line shows the hidden part of the drifter.
16. The pond shows a real reflection: the scene is drawn a second time through a camera mirrored at the water, only for the part of the picture with the pond.
   Ripples move the reflection by whole pixels.

## Change the world

| File | Content |
|---|---|
| `tools/blender/camp/world.py` | the camp, and which hexagons are closed. It writes `src/game/level_data.blood` |
| `tools/blender/camp/parts.py` | the shapes (turned, woven, riveted) and the props that occur more than once |
| `tools/blender/camp/people.py` | the three people and their walk, use and idle clips |
| `tools/blender/camp/tiles.py` | the textures |
| `assets/scenes/camp/materials.txt` | color, texture and shine of each material |
| `tools/sounds.rb` | the sounds |
| `tools/music.rb` | the notes and the guitar of the music. `rake assets:music` makes it again |
| `tools/battle.rb` | the drums and the guitar of the fight music, and the hit at its start |
| `tools/strings.rb` | the guitar, the echo and the reverb of both |
| `tools/blender/camp/cemetery.py` | the graves, the fence, the crypt and the areas of the fog |
| `tools/blender/camp/east.py` | the mountains, the bunker and the road |
| `tools/blender/camp/south.py` | the highway, the car and its luggage |
| `tools/blender/camp/ghost.py` | the ghost and his three clips |
| `tools/blender/camp/strangers.py` | the four strangers, the boat cart and the door |
| `src/game/strangers.blood`, `src/game/dialog.blood` | where the strangers go, whom they meet, and what they answer. Their words are in `src/view/strangers_text.blood` |
| `src/view/ghost.blood` | where the ghost is, and when he tells a joke. The jokes are in `src/view/text.blood` |
| `src/view/mist.blood` | the simulation of the morning mist and the fog of the cemetery. `MIST` in `world.py` has the areas of the mist |
| `src/view/fire.blood` | size, wind and light of the flames |
| `src/view/wind.blood` | direction of the wind, gusts and dust |
| `tools/fire.rb` | the frames of the flames. `rake assets:fire` makes them |
| `src/view/fireflies.blood` | where fireflies are, and when they glow |
| `src/view/tracks.blood` | footprints, and how fast they go |
| `src/view/talk.blood` | who says which lines and when. The texts are in `src/view/text.blood` |
| `src/game/clock.blood` | the time of day, and how fast it passes |
| `src/view/daylight.blood` | light of the sun and the moon at each moment |
| `src/game/calendar.blood` | date, phase of the moon, places of the sun and the moon |
| `src/view/look.blood` | all look values |
| `src/game/weather.blood` | kinds of weather, and how they change |
| `src/view/clouds.blood` | light under clouds |
| `src/view/lightning.blood` | lightning, and the delay of the thunder |
| `src/passes/shaders/rain.vert.slang` | drops, splashes and drips |
| `src/passes/shaders/material.slang` | paint, metal, dust, dirt and worn edges |
| `src/passes/shaders/wet.slang` | wet surfaces, mud, and the light of lamps on them |
| `src/passes/shaders` | the shaders |

After a change of the world or the light, run `rake assets:models look:palette`. The second task makes the 256 colors again from pictures of the camp.

## Pictures

- `rake look MOOD=dusk PLACE=2`, `rake look:places`, `rake look:video SECONDS=60`.
- `rake look:sheet PERSON=drifter CLIP=walk`: the frames in columns, the six directions in rows.
- `rake gpu`: all moods with GPU validation. `rake speed:gpu`: the time of a picture.

## Files of the player

The folder is `~/Library/Application Support/<id>` on macOS, `~/.local/share/<id>` on Linux and `%APPDATA%\<id>` on Windows.

- `settings.txt`: a wrong value gets its default.
- `save.dat`: `save.dat.backup` is the last good file before it.
- `log.txt` and three older logs.
- `crash.txt`: the last crash. The next start renames it to `crash.1.txt`. `rake crash REPORT=crash.txt` adds the names of the procedures.
  Keep the folder `build` of each release for this.

- `replay-*.dat`: the last five sessions, with the seed, the save and the actions, but no typed text. `crash.txt` names its file.
  `rake replay FILE=<file>` plays one again.

Only "Play together" uses the network. It sends your name, your character, your clicks and your chat messages to the server that you select, and it sends the messages to all players there. The logs do not have the name or the messages.

## Release

- macOS: `rake app` makes a local signature. macOS blocks such a download. `rake app:release` signs, notarizes and packs the app. Set
  `SIGN_IDENTITY` to your Developer ID certificate, and `NOTARY_PROFILE` to a profile of `xcrun notarytool store-credentials`.
- Windows: `rake package:windows`, only on Windows. Without a code certificate, Windows shows a warning for a download.
- Linux: `rake package:linux` builds in the Steam Runtime 4 SDK, and the binary needs glibc 2.38 or later. In Steamworks, select
  "Steam Linux Runtime 4.0" under Installation, Linux Runtime. The default for native games is an older runtime. The runtime
  does not help a download outside Steam.

## Limits

- Only macOS and the browser are tested regularly. GitHub runs lint, tests and build on Windows, but shows no picture. The Windows version was tested on Windows 11 with an NVIDIA GPU. Linux is on hold, except for the server.
- `rake crash` needs the `build` folder that made the game. Windows builds keep no names, so it does not work for them.
- Blood is an early version, and its versions are not compatible with each other. `workspace.blood` pins one. Its TLS package, which the desktop game uses for servers with encryption, is not audited.
- The game needs Metal on macOS, and Vulkan on Linux and Windows. The browser needs WebGPU.

## Sources and license

`docs/RESEARCH.md` has the facts about the old technique. The place, the figures, the models, the textures, the sounds and the music are original,
and scripts in `tools` make them. Only the flames in `assets/fire.png` come from another source: `SmallFlame01-smaller` of the
[free image sequences of Unity](https://unity.com/blog/engine-platform/free-vfx-image-sequences-flipbooks), with the CC0 license. No file of another game is in this repository.

The license is zlib, in `LICENSE`. The wind moves the lamps and the cloths with [Box3D](https://github.com/erincatto/box3d) by Erin Catto, with the MIT license: each package has it as `box3d-license.txt`.
