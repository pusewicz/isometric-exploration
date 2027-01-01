# Dry Fathom

Real-time 3D in the look of the pre-rendered isometric games of the late 1990s, in Odin on SDL3. `README.md` tells how the look is made.

## Rules

- Test only on macOS and in the browser. Linux and Windows are on hold: do not build, test or package for them, unless the owner asks. The multiplayer server is an exception: it also runs on Linux.
  GitHub runs `rake` on Windows for each pull request, because one developer uses Windows. Do not break it.
  Keep their code and tasks. `packaging/linux/Dockerfile` also pins Odin for GitHub. A new release also needs a new `ODIN_MACOS_CHECKSUM` in `rakelib/odin.rake`, for the tests of pull requests.
- Do all work through Rake. `rake -T` lists the tasks. Add a task when a command is necessary more than once.
- Do not write comments in code. The owner writes them by hand: do not remove or change those. If a change makes one wrong, put `// TODO-UPDATE-COMMENT: <reason>` and `// ---` above it.
- Use two spaces in all files, never tabs. Write imperative, procedural Odin.
- Use SDL3, miniaudio and Box3D only. Do not add SDL_mixer, SDL_ttf or SDL_image.
- `build/` and `.tools/` are generated. Do not edit files there.
- The world is our own. Do not copy characters, costumes, props, names, texts, interface or layouts of another game, and never use its files.
- Change the state of an actor in one procedure, which also clears the timers of the old state.
- Each fact has one owner. If two numbers must fit, calculate one from the other, or test it.
- Saved enum values have fixed numbers, and saved fields have fixed sizes.
- When the owner asks for commits, make one for each working step.
- In a project thread, commit and push to the thread's own pull request branch without asking. This is the owner's explicit instruction. Never push to `main`, never force-push, and never merge.
- Only the owner approves `reference:update`. After the approval, make, commit and push the pictures without asking again.
- Use the owner's Mac or PC in one visit for a pull request, after the change is complete and has passed the checks that run elsewhere. In this visit, do all that needs that computer:
  tests, times, reference pictures, screenshots and the playtest build. Write the full list before it. Go earlier only if the result decides how the work continues, if the owner wants to try
  the change, or if the work is not possible elsewhere.
- Make new reference pictures once for a pull request: in this visit, after the merge of the newest `main` into the branch. Tell in the pull request which ones changed.
  Before that, keep the pull request a draft: `reference:results` can fail there because of the change. Make them again only if `main` or a review changes the results.

## Reporting

End every final report with: (1) the answer to the user's original request, (2) what was verified and on which commit, (3) what was not tested (e.g. Safari, real iPhone/iPad, public multiplayer), and (4) what is uncommitted, unpushed or waiting on approval. Report playtest cleanup separately and never in place of the original answer.

## Reference pictures

When a PR intentionally changes visuals, regenerate the reference pictures, inspect the differences, and run `rake reference:check`. Then ask once for approval to commit and push them to the PR branch. Never end with reference pictures only in a local commit without stating the commit hash, branch and exact push command still needed.

## Commands

- `rake setup`: install the pinned SDL, miniaudio, wgpu, Box3D and `slangc`. Do this first.
- `rake`: lint, test and build.
- `rake run`: hot reload. `rake run:release`: full speed.
- `rake shot SEED=7 AT=4`: save a picture without a window. The same seed and time give the same bytes.
- `rake record SEED=7 SECONDS=10`: save a video with sound. Without ffmpeg it fails, but `sound.wav` is complete. A shot also saves `sound.wav`, and needs no ffmpeg.
- `rake playtest SEEDS=500`: the bot must finish each seed, and `state_is_valid` must accept each state. It prints a hash of the last states.
- `rake reference:check`: compare pictures, sound and states with `references`. Only a person decides about `reference:update`.
  It uses `build:fast` and runs the scenes at the same time. `SHIPPED=1` checks the build that players get: use it before a release.
  `reference:results` leaves out the pictures and always checks the build that players get. GitHub runs it, because its virtual Macs draw most models wrong.
- `rake build:fast`: the release binary, built in many parts at once. `shot`, `record`, `look` and `flicker` use it. `build:release` is for players and for `speed:gpu`: do not measure speed with the fast one.
  A build of the game writes a hash of its flags, sources, assets and libraries next to the binary, and the next build stops there if nothing changed. A new input of the build outside of `BUILD_SOURCES` in `rakelib/build.rake` must go into it.
- `rake speed`: measure the rules and the building of the frame. It warns above the limits in `game.rb`.
- On Windows, the tasks to build, run, test and pack the game work without Docker, see `rakelib/windows.rake`. The platform is `windows-x86_64-msvc`, so its files stay apart from the Docker build.
  `src/server` waits for its sockets with `poll`, and on Windows with `WSAPoll`: see `connections_*.odin`. Ruby on Windows starts at most 256 processes, so `server:load` uses 255 bots there. `rake crash` on Windows reads the names from the `.map` file of the linker next to the release binary. `reference:check` gives equal states and sounds, but different pixels, because the references come from Metal.
- `rake smoke`: present frames with Metal validation. It needs an unlocked display. `smoke:linux` and `smoke:windows` use Docker, and are on hold.
- `rake smoke:crash`: crash in four ways and check the reports. `-crash` ends with code 86 after the report. `-crash-to-system` gives the crash to the system,
  as a real crash does, and macOS opens a window. No task uses it.
- `rake replay FILE=...`: play a session of a player again. `replay:record` does it without a window.
- `rake app`, `rake package:macos`, `package:windows`, `package:linux`: make the packages. `app:release` notarizes.
- The binary takes `-help`. `-data:<folder>` uses other files for settings, save and logs. `-paused` starts in the menu.

- `rake web:build`, `web:serve`, `web:check`, `web:publish`: the browser version. `web:publish` uploads a public page for the current branch.
  Its host blocks scripts, so the page runs only after an exception for `/dry-fathom/` in Cloudflare. `web:check` compares 19 pictures with the native ones.
- `rake server`: build and run the multiplayer server (PORT, SEED). `server:linux` builds it for Linux on ARM and x86 with Docker (ARCH).
  `server:image` builds the image for Fly.io. `server:tunnel` opens a server and the page to the internet with `cloudflared`. `server:deploy` deploys it by hand: only the owner does this, because it costs money.
  A push to `main` does the same after it published the page, see `pages.yml`. `server:upload` skips a server that already runs: the image label is a hash of the files.
- `rake server:check`: two pages in Chrome and one desktop window play on a real server. `server:load COUNT=256` fills a server with bots and measures it,
  `server:bots JOIN=host:port` sends bots to a running one, and `server:speed` measures a full camp without a network.
- `rake look`, `look:places`, `look:sheet`, `look:video`, `look:palette`, `gpu`, `speed:gpu`, `flicker`: see `rakelib/look.rake`. A pinned seed holds the choice. `pin` in `src/game/state.odin` reads the digits in the same order.

## Skills

- `verify-change`: prove a change. `add-content`: add a material, sprite, sound, action, text, shader or setting. `release`: make a release.

## Layers

- `src/shared` and `src/protocol` import no project package. `src/game` imports `protocol` and `shared`. `src/view` imports `game`, `protocol` and `shared`.
- They must not import the engine, `vendor:` or system packages. `rake lint:layers` checks this with the compiler: no `engine`
  collection, an empty `vendor` collection, `-sandbox-root`, and a list of permitted `core:` packages in `rakelib/lint.rake`.
- The check uses the target `freestanding_arm64`. Put `#+build !freestanding` in test files of these packages.
- Time, seeds, memory and the temp allocator come from the host. Do not use the default allocator in these packages.
- Do not put changing globals in `shared`, `game` or `view`. The host and the library each have a copy. Use `@(rodata)` or a state.
- The host knows only `shared.Api`. It never reads the game state.
- Random numbers of the rules come from `game.Random`, never from `core:math/rand`.
- `ODIN_MATH_PURE` is on in all builds. Without it, `sin` and `pow` come from the system, and the states can be different.
  Use `f32` for `sin`, `cos` and `tan` in the rules: the `f64` versions differ between ARM and x86 also with this define.
- Only `src/engine/audio` knows miniaudio. Game and view send requests with the types of `src/shared`.
- Only `src/engine/physics` knows Box3D. The host owns the world, and the view uses it through `View_Input.physics`, with the types of `src/shared/sway.odin` and `src/shared/spill.odin`.

## Fight

- `src/game/fight.odin` has all numbers and rules of the fight. `FULL_HEALTH` makes the fight easier or harder: all other numbers are the same for both fighters. `src/game/sight.odin` tells what a person can see.
- In `LEVEL_CELLS`, `#` is closed and tall: it stops a shot. `x` is closed and low: a shot goes over it, and it gives cover to a person next to it.
  In `world.py`, a block with `low=True` makes `x`. `~` is water: closed, but open to shots and without cover.
  A block can be thinner than the distance between two hexagons. `close_barriers` in `world.py` then closes one more hexagon, so no step goes through it.
- The fight has its own `Random`, so the errands of the camp do not change it. A pinned seed has no raider.
- The bot and the raider use `fight_decide`. The bot changes its tactic after each loss.
- After a change of its numbers, run `rake fights`: it prints the length, the losses and the hits.
- `fight_offer` tells what a click does, its cost, its chance and why it is refused. The orders, the cursor and the display all use it.
- `src/view/fight.odin` draws the labels in the world. They go through `label_draw`, which keeps them away from each other.
  `src/view/eye.odin` changes a place in the world to the canvas, and the pointer to a hexagon. It needs no scene, so tests can use it.
- `src/view/cursor.odin` draws the cursor as a sprite over the world, so nothing hides it. It has an active and a dark version.
  The goal of a walk has no mark. On a touch screen, the cursor shows only while the finger is down, because the pointer stays where the finger left.
  `order_is_possible` and `fight_offer` tell which one. `assets/draw.rb` draws them, 24 by 12 pixels: one hexagon.
- `src/view/shot.odin` draws the flash and the smoke of a shot from the tick of the shot, without a state. They use the mesh `flame`:
  `custom` selects flash (1) or smoke (2), and its fraction is the age. The flash uses the fire colors, because it is fire.
- `src/view/score.odin` mixes the camp music and the fight music from the phase of the fight. The fight music comes in half a second and goes in four, and the radio is silent while it plays.
  A new fight in these four seconds continues it. The browser loads a sound at its first use, so `SOUND_EARLY` in `web/sound.js` loads the sounds that must not be late in the first fight.
- `src/view/impact.odin` calculates from the shot where it lands, and draws the dust and the debris. A miss goes past the target, and stops at a wall or at cover. A hit gives blood instead, see "Blood".
- `src/view/talk.odin` has who says which lines and when. It is in the view, so it does not change the states. A pinned seed has no talk.
- `shared.BOT_LIMIT_SECONDS` is long, because the bot can lose a fight many times.

## Blood

- `src/view/blood.odin` has all of it. It is only in the view: the rules, the states and the replays do not know it. Each hit gives a cloud, drops and clots, and some spurts after it.
  More damage gives more drops, and the last hit gives the most. A person who falls gets a pool.
- Box3D moves the drops in a world of its own, `src/engine/physics/spill.odin`, so they never change the lamps and the cloths. Its walls are the closed hexagons near a hit, as boxes: `#` is higher than a person, and `x` is low.
  A drop goes away when it lands, and the view makes a splat from the place, the direction and the speed. A clot lands three times.
- A splat is an instance with `Spilled`, only in the pass "Blood". It comes after the light and multiplies the lit picture, so the shadows and the lamps stay correct. `FRESH_RED` and `DRY_RED` are the least red of a splat, whatever the surface: without them, blood on a dark wall is black. The pass finds the surface under each pixel, so a splat follows
  the ground and the walls. People, water and fire get none, and a splat of a wall (`Run`) skips flat surfaces such as the awning in front of it. With "Potato mode" it is a kept pass.
- The drops use the mesh `rock_0` with `LIQUID_CUSTOM`, which replaces its material by a smooth liquid.
- While blood is near, `palette_fill` puts `BLOOD_COLORS` in the place of every second dark gray, because the palette has no dark red. A test counts them, also after `look:palette`.
- Blood dries in some seconds and stays for minutes. Rain washes it away, but not indoors. The group "Blood" of F1 changes the amount.

## Multiplayer

- `src/server` runs the real rules of `src/game` and decides everything. A client sends only its name, its character, and the hexagon of a click with walk or run.
  It has no fight and no raider. Camera and look belong to each client.
- The server owns the sky: weather, wetness, lightning, forecast and time of day (`day_start`, see "Time of day").
  `Sky` in a snapshot has the values when `weather_change` cannot find them. `row_works` tells which rows of the look panel a client can change.
- `clock_follow` gives a client the tick of the server. All that the view calculates from `rules.tick` is then the same for all players:
  gusts, fire, clouds and the talk of the villagers. Do not make a shared thing from the seed or the history of a client.
- `src/game/online.odin` has both sides: `guest_*`, `roster_*` and `snapshot_*` for the server, `online_*` for the client. A client shows itself
  as `PLAYER`, and all other players as guests.
- `Actor_Id` names only the people of the camp. The guests come after them: use `actor_at` and `actor_count` when a loop must include them.
- A snapshot has only what `known_predict` does not find. Server and client run it in the same steps, so all snapshots must be applied, in order.
  A person who starts to move in a new way needs a case in it, or each step is sent.
- `src/protocol/camp.proto` is the protocol, and `protocol.odin` writes it by hand. `Actor_Bits` and `Turn_Bits` give the bits of `actors` and `turns`.
  After a change, increase `VERSION`, change the samples, and run `rake server:samples`: a test compares our bytes with those of `protoc`.
- Do not change the numbers of `Hello`, `Refusal` and `Reason`: older and newer clients must still read a refusal. A server without `Refusal.version` counts as older.
- `src/engine/websocket` is for the desktop, the server and the bots. The browser uses its own, see `web/page.js`. 
  `address_parse` and `serverAddress` in `web/page.js` have the same rules for an address. `secure.odin` adds TLS with `core:crypto/tls`: two threads copy between
  the TLS socket and a local one, so a `Connection` never waits.
- `src/visitor` is the bot: one process for each player, with the same client rules.
- Paths and occupied places are `Board`: one 64-bit number for each row. `path_search` moves whole rows at once with SIMD.
  `actor_step` gets the board of all other people, and `people_walk` keeps it correct.
- The menu page "Play together" is for the desktop. The browser uses the dialog in `web/index.html`, because a phone needs a real text field.
  `?server=host:port` opens it at the start and fills in the server. While it is open, `View_Input.asking` pauses the game.
- The game starts on `Page.Start` of the menu: play alone or play together. The host asks for it once with `View_Input.starting`. `-alone` and `?alone=1` skip it,
  and so do the bot, a replay, `-join`, `-paused` and `-frames`.
- A log must not have the name of a player or the words of a message.
- Chat: a client sends `Say`, and the server sends `Speech` to all players, also to the one who wrote it. `words_make` in `src/protocol` changes a text to letters that the font has, and
  the server refuses all other texts. `speech_take` in `src/game/online.odin` limits the messages, and the server permits one more than the client, because messages can arrive together.
  `src/view/speech.odin` draws the balloons and the line for writing. The browser writes in the form `say` of `web/index.html`. While a player is online, the button "Reload" is "Chat", and Enter opens the chat, not the panel (`Frame.enter_says`).
- `assets:portraits` draws the pictures of the dialog. In `rake look`, `CHARACTER` selects the character. A new character needs a value in `Character`,
  a dress in `people.py`, its texts, and a row in `web/index.html`.

## Strangers

- The peddler, the beggar, the sounder and the doorman are the `STRANGERS` of `src/game/strangers.odin`. They have their own `Random`, and walk between their `POSTS`. A pinned seed has none of them.
- The cart is an actor of its own, `Cart`, always on the hexagon that the peddler left. It never walks by itself: `cart_follow` moves it. The peddler leaves by the east road at night, but only while no player can see it.
- They meet each other by the tick, see `meeting_at`, so all players hear the same lines without a message. A new meeting needs a value in `Meeting`, a pair in `MEETINGS` and three lines in `MEETING_TEXTS`.
- `src/game/dialog.odin` has the talk with a player: a `Topic` is what a stranger says, and a `Reply` leads to the next topic. `Topic_Rule.gives` and `takes` change the `Facts` of the save, and `needs` and `lacks` hide a reply.
  Each topic needs a reply without `needs` that leads to the end: a test follows all of them. `Fact` has fixed places in the save, so add new ones at the end.
- The dialog and the facts belong to each client. The server knows only who talks with whom, from the walk to that person, and holds the stranger for at most two minutes. A client that says goodbye sends a walk to its own hexagon.
- `src/view/dialog.odin` draws the words over the head and the replies in the glass of the console. `src/view/strangers_text.odin` has all words in all languages. A speech has at most 7 lines of 25 letters.
- When the door opens, only the player who opened it sees the sea: `door_is_open` replaces the clip `doorman_talk` by `doorman_open`, and turns it to the camera.
- `tools/blender/camp/strangers.py` makes the models, with `build` of `people.py`. The wheels have 4 spokes and a radius of `WHEEL`, so a step ends with the same picture as standing.

## Cat and radio

- `src/game/cat.odin` owns the cat. It has its own `Random`, sleeps by the fire, and goes to the shop when it rains. A click on it sends the player to pet it, and then it follows for 45 seconds.
- A pinned seed has no cat. The clips of the cat have their own lengths, see `cat_pose` in `src/view/scene.odin`.
- The radio is a place like the pump. Each use selects the next `Station`. The station "Voice" tells the next weather with `weather_forecast`.
- `tools/blender/camp/extras.py` makes both models, and `tools/sounds_camp.rb` their sounds.

## Weather

- `src/game/weather.odin` owns the weather: clouds, rain, wind and wetness, each from 0 to 1. It has its own `Random`, so it does not change the errands or the fight.
- Rain waits for the clouds, and the clouds wait for the end of the rain. A pinned seed is clear, or has its weather complete at the start.
- `src/view/clouds.odin` changes the light. `cloud_light` in `frame.slang` gives the part of the sun at a place.
- The rain has no state: `rain.vert.slang` calculates each drop, splash and drip from the time. The pass "Rain" blends them over the lit picture.
  Do not divide the time by a value that changes, such as the wetness: the drips then move backwards. Change how many fall, not their period.
- The rain map is the scene from the direction of the rain, as the shadow map is from the sun. `rain_hit` gives the surface that the rain meets.
  Instances with `Only_Rain` are only in this map, with a negative depth: the open roof of the shop.
  `Stage.room` is the box between the walls of the open shop. Drops do not show in front of surfaces in it, but they do on the outer walls.
- `wet.slang` makes surfaces wet in the light pass: darker, shiny, and a mirror for lamps. The scene pass keeps the height of the ground pattern
  in the fourth value of the normals. `wet_at` compares it with the wetness, so low parts get wet first and dry last. Puddles can use the same height.
- A vertex shader can read a texture if its slot is in `vertex` of `gpu.Slots`.
- Only the rules decide when lightning strikes (`Sky.strike`). `src/view/lightning.odin` draws it from the tick of the strike: for a moment
  it replaces the sun, so the shadow map gives its shadows. A flash has at most two pulses, and strikes have at least 6 seconds between them:
  more than three flashes in a second can cause seizures. In a pinned storm, the first strike comes after 2 seconds. The thunder comes later when the strike is far, and always before the next strike.
- The fire has no state: `src/view/fire.odin` takes the frame, the size and the lean from the rules. `rake assets:fire` writes `assets/fire.png`,
  `src/shared/fire_data.odin` and `src/passes/shaders/fire_data.slang`. Do not edit these files.
- The wind and the rain change the fire, the smoke, the mist, the flags and the grass.
- `rake flicker` counts falling rain as flicker. Measure with `WEATHER=overcast`.
- `src/view/wind.odin` owns the direction of the wind and the gusts. A gust is a sum of waves that travel with the wind. `gust_at` is there and in `frame.slang`:
  both read the same waves, so keep the two formulas equal. The flags, the grass, the dust, the fire and the smoke of a shot use it. The mist has its own gusts.
- The dust has no state: `dust.vert.slang` calculates each grain and wisp from the time. It shows only in a gust, on dry ground, and more in overcast weather.
  It moves in each tick, so it uses `gust_now`. The grass and the flags move only in each beat, and use `gust_at`. With `gust_at`, all the dust pulses ten times a second.
  A wisp is up to six hexagons long, so `dust.frag.slang` finds the sun for each pixel. With one value for all of it, the whole wisp jumps when its middle meets a shadow.
  The number of grains and wisps changes with the weather: `dust_share` fades the last ones, so none appears or goes in one frame. `rake flicker:sand` measures the shadows, but not the other two.
- `src/view/footsteps.odin` keeps the last steps of the people, and draws a puff of dust for each one outdoors on dry ground. The sound of a step uses the same `foot_landed`.
- An instance with `Blended` is not in the scene pass. The pass "Puffs" blends it over the lit picture with `puff.frag.slang`, so it fades without a pattern of dots.
  `puff_draw` sets it for the dust of the steps, and for the smoke and the dust of a shot. The flash stays in the scene pass, because it uses the fire colors.
  The light pass writes 0 in the fourth value of the lit picture for fire, and the puffs add how much they cover. `finish` then shows the smoke in front of a flame.
- Fireflies have no state: `src/view/fireflies.odin` calculates each one from `rules.tick`, so all players see the same ones. They live at every tenth node with the mesh `grass_tuft`
  and around the pond, but not next to a wall. `Daylight.fireflies` gives the hours, and rain and wind send them away. All their cycles fit in `TIME_WRAP`, so none jumps when the time wraps.
  An instance with `Glowing` is only in the pass "Fireflies": `firefly.frag.slang` adds the bloom and the light on the surfaces near it. They are not in `Stage.lights`, so they cost no shadows.
  While they glow, `palette_fill` puts `FIREFLY_COLORS` in the place of the palest gray colors, because the palette has almost no green. A test counts them, also after `look:palette`.
- `src/view/tracks.odin` keeps the last four prints of each hexagon, and wears one row of hexagons in each tick. `tracks.slang` finds the hexagon of a place and draws the
  prints into the height of the ground, so light and water use them. Its `track_hex` and `hex_from_place` must agree. Prints are in the view: a client has only those since it joined.
- `rake look:weathers PLACE=1` shows all weathers in all times of day. `WEATHER` works in all tasks that take `MOOD`.

## Lamps and cloths in the wind

- Box3D moves the hanging lamps, the tent and the awning. They are only in the view: the rules, the states and the replays do not know them. Each client calculates its own.
- `src/view/sway.odin` has the scene, and gives each body the push of `wind_at` and `gust_at`. `src/engine/physics` makes the bodies. One tick is one step, so the same seed and time give the same picture.
- At the start, `WARM_TICKS` run before the first frame, so a shot does not begin with still lamps. After them, two starts at different times differ by less than 0.05 degrees.
  If the tick jumps, for example when a player joins a server, the bodies continue from where they are.
- Box3D has no cloth. A cloth is a net of 7 by 5 bodies with springs. `cloth.slang` bends the mesh between them, for the picture, the shadows and the mirror.
  `CLOTH_SHAPES` names the nodes. The names `lantern_<n>` select the lamps, and `hang` turns the lamp and its light around the hook.
- The mass of a lamp and its linear damping are important. Angular damping almost does not slow a small ball on a hook.
- Box3D keeps its worlds in one global list without a lock, and tests run at the same time. `worlds_lock` guards the two calls that change this list.

## Time of day

- `src/game/clock.odin` owns the clock. One tick is one second in the game, so an hour takes one minute and a day 24 minutes. `day_start` is the moment at tick 0:
  the seconds since the start of 5 August 1998. `moment_now` adds the ticks, and `time_of_day` and `day_now` come from it. A client has the tick of the server, so the same `day_start` gives the same sky.
- `src/game/calendar.odin` owns the date, the moon and the sky: `sun_way` and `moon_way` give the direction of both for a moment, at latitude 38 and with noon at 13:00.
  The phases fit the real ones of these dates to some hours. A moon cycle takes 12 hours of play. Tests compare the full moons, the noon heights and the calendar.
- The hour and the date are apart, see `Sky_Time`. Alone, the date goes on with each game day. Online, the date is the real one (UTC) from the clock of the server:
  the hour keeps its speed of 24 minutes for a day, but the date, the phase of the moon and the season go on with the real time, so the game midnight does not change them.
  `date_start` is the date in seconds at tick 0. `date_follow` corrects it when the server was late or slept. Only the server program knows the real clock.
- A pinned seed stops the clock. `MOOD_HOURS` gives the hour that shows each `Mood`, `HOUR` in `rake look` selects another one, and `DAY` the days since the start:
  the moon is full on day 3 and new on day 17. Day 138 is the shortest and day 320 the longest.
- `src/view/daylight.odin` mixes the light of the moods from the height of the sun, not from the hour, so it follows the seasons. `mood_at` does the same for the names.
  There is one directional light: the sun, or the moon after the sun is gone. Each one fades to zero before the other starts, and a test permits only small steps.
  A shadow also darkens the ambient light, so `shadow` must fade together with the light that casts it.
- Under a cloud the edge of a shadow gets wide: `sun_part` in `light.slang` takes `cloud_shade` of the place. Where the shade is above `CLOUDED`, a whole pixel uses two patterns, not four:
  the shadow is weak there, and four cost 0.2 ms in a storm on a GTX 1080 Ti. The clouds also dim the light, see `clouds.odin`.
- F3 moves the time by one hour, and the slider "Hour of the day" of F1 selects any time. Both are for tests. F3 does nothing while a player is online, and the slider is not there.
  The slider sends an `Order`, see `order_of_time`, so the clock, the save and a replay follow it. `rake server HOUR=18` starts a server at another hour.
- "Days since the start" in F1 selects the date, for the phases of the moon and the seasons. It sends `order_of_day`.
- The save has the moment, and each new hour writes it. A new day keeps the time.
- The clock of the console is in the place of a button, but takes no click. It shows the moon with its phase, and the glass shows the date.

## Console

- The interface is one console on the right, 160 of 640 canvas pixels. With 16:9, the world keeps a 4:3 picture. `src/view/console.odin` draws it, and also the text
  in its glass: hints, events, the look panel and the menu. Only labels of persons stay over the world.
- One canvas pixel is one Classic pixel. The buttons keep their size, and the glass takes the rest of the height.
- `rake assets:console` renders `tools/blender/console/console.py`, writes the places of the dial, lamps and buttons to `src/view/console_data.odin`, and cuts the
  picture into `console_*`, `button_*`, `lamp_*` and `shell_*` in `assets/sprites`. Do not edit these files.
- Each sprite of the interface is one PNG file in `assets/sprites`. `rake assets:draw` draws the font, the cursors, the arrows and `solid` there. You can add other files by hand.
  `tools/atlas.rb` packs them before each build into `build/atlas`: the picture, and a constant with the place and size of each file. `lamp_lit.png` is `atlas.LAMP_LIT`,
  so a missing sprite is a compile error. Never write a place in the atlas into the code. The same files give the same bytes.
- A pinned seed has no console, so the pictures of `rake look` show only the world.
- A button sends its action in `Frame.pressed`, as a key does. A click on a row of the look panel is an `Order`, see `order_of_row`.
- On a touch screen, `picture_layout` gets the density and makes one canvas pixel at least `TOUCH_PIXEL_POINTS` high, if `CANVAS_SMALLEST_TOUCH` still fits.
  This does not change the size of the world. `View_Input.touch` hides the key names and selects texts with "Tap".
- Below 360 canvas lines the console is compact: the menu and the look panel cover the gauges and the first two rows of buttons. A fight closes that view
  of the look panel. `console_arrange` owns the glass, and `button_box` is empty for a hidden button.
- The button for full screen changes the setting and is not an `Action`. Safari on the iPhone has no full screen for a page, so `web/page.js` shows how to add the
  game to the Home Screen. `View_Input.screen_fixed` turns the button off when the game started from there.
- A phone held upright shows `#turn` of `web/index.html` over the game. `upright` in `web/page.js` owns the rule. The time, the sound and the drawing then stop, but the
  scenes load, and the menu does not open. Android can lock the orientation in full screen. The iPhone cannot, so the player must turn it.
- `edge_pan` in `src/host/update.odin` moves the view while the pointer is at an edge of the window, not at the left edge of the console. It fills `Input.pan`, because
  `Input.move` also turns the free camera and selects rows of the look panel. A held button, touch, a menu and a pointer outside the window stop it.
  `arrow_draw` in `src/view/cursor.odin` then draws an arrow in place of the pointer of the system, dark where the camera is at its limit. `assets/draw.rb` draws the eight arrows.
- The page "Debug" of the menu has one row for each overlay: "Sliders" and "Frame times" open and close the windows of F1 and F2, also on a touch screen, which has no such keys. "FPS counter" shows the frames of the last half second and has no key. A new overlay needs a value in `Overlay`. The view asks with `Frame.overlays`, and `View_Input.overlays` tells it the state.
  A finger gives no motion before its press, so `tweak_update` moves the pointer there first, and `tweak_aim` finds the window under it before the game gets the press.
  On a touch screen `tweak_scale` makes both windows larger, as far as they fit next to the console.
- A drag keeps the ground under the finger or the pointer. `Input.drag` is a distance in units, not a speed: `drag_update` calculates it from the positions of the pointer,
  `step_camera` moves both `value` and `previous` by it, and `Clock.drag` holds what no tick took yet. `View_Input.drag` shows that part at once. So the number of ticks in a frame does not change the way.
  In the browser, `on_pointer` ignores the second finger and never reads `mouse.movement`: `odin.js` stores a movement between -1 and 0 as -4294967296.
- `src/view/events.odin` keeps the last events for the glass. They are in the view, not in the rules or the save.

## Look

- One unit is one hexagon. The height of the picture is `VIEW_UNITS`, in each window: a unit has 24 pixels in the Classic mode, and 48 in the picture with 720 lines. `src/shared/grid.odin` owns this. A figure has 2.2 units, about 48 Classic pixels.
  A change of `VIEW_UNITS` also needs another size of the cursor in `assets/draw.rb`, and other places to cut in `look.rake` and `assets.rake`.
- A run is a walk with `RUN_PACE` times the distance in each step, and the same time for each pose, so its clips (`run`, and `charge` with the shotgun) have a cycle of four hexagons. `Activity.Walk` and `Activity.Run` are `MOVING`: a change between them keeps the step.
  Shift and a click give an order with `RUN_ORDER`. In a fight a run costs the points of a walk. Only the four characters have the clips: another person that runs needs one in `CLIPS` of `people.py`.
- Time in the rules has two clocks: 60 ticks a second for input and camera, and 5, 10, 15 or 30 steps a second for people. Never move a person between two steps.
- `tools/blender/camp` makes models, textures, people and `src/game/level_data.odin`. Do not edit the level file. Names of nodes select the drawing:
  `ground`, `prop`, `tall` and `wall` (open around the player), `roof`, `lantern`, `shoplamp`, `mark_`, `zone_`.
- What is higher than a person opens around the player: `wall`, `roof`, and each `tall` whose top is above `FIGURE_HEIGHT`. All other things stay solid.
  The scene pass leaves out the open part. The pass "Opening" lights it with `opening_camp.frag.slang` and blends it over the lit picture, so the edge fades without a pattern of dots.
  Both use `opening_at`, so a part is in one of the two passes, never in both.
- The pass "Outline" draws a line around the parts of the player that a solid thing hides. It is only for the player of this client: a line around others would show where they hide.
  `ITEM_REACH` in `outline.frag.slang` is the size of a thing that is too small for a line, such as a net or a flag. "Opening" and "Outline" use the mirror target after the light pass has read it.
- The order of the names gives the sway of flags and grass. A new name before `prop`, `tall` or `wall` changes all pictures, so the mist areas are `zone_mist_*`.
- The mist is in the view, not in the rules: `src/view/mist.odin` steps it by `rules.tick`. It must be complete in the first frame, because a shot can start there.
- The number of samples must be even. With an odd number, the pairs of the shader derivatives change when the camera moves one pixel, and the ground flickers.
- Colors: pale salt for the ground, verdigris, coral rust, and indigo in cracks and shadows. The plain ground stays in a narrow range of middle values. Figures and
  landmarks have the darkest and lightest values.
- After a change of the look, run `rake flicker`. It fails above 0.6 %.
- Surfaces look like clean, weathered models: large calm areas, clear seams and few marks. Detail comes from shapes and light, not from noise in a texture.
  `tiles.py` has the paint, and `material.slang` adds patches, dust on top and worn edges in the light pass. Do not paint these into a texture.
- The kind of a material selects its light: `PAINT` is painted metal, `METAL` is bare metal that mirrors the sky, and `SOLID` is all other. `shine` makes it smooth.
  A `SOLID` with a shine of 0.8 or more is a liquid and gets no dust. On people, a shine above 0.4 is metal. People get no dust and no patches, because these stay at a place in the world.
- `dirt_of` in `material.slang` adds grime in corners, streaks down the sides, mud near the ground and stains. The slider "Dirt" changes all of it.
  Dirt also makes metal dull. People get only grime in folds and mud at the hem.
- The edge of a sun shadow gets softer with the distance to the thing that casts it. `sun_visibility` in `light.frag.slang` does this.
- `finish` smooths the outlines with all samples of a pixel. It leaves out samples of fire, so no other surface gets their palette numbers as a color.
  The slider "Smooth edges" at 0 gives the hard edge of a sprite.
- `palette.frag.slang` draws a table with the nearest palette color for 64 x 64 x 64 colors, only when the palette changes. `finish` reads this table.
- Patterns in a shader must move with the ground: use `pattern_at` or `grid`, never the bare position on the screen.
- After a change of light, textures or models, run `rake look:palette`. The first 20 colors are for the fire, and no other surface gets them.
- An actor in the way of an order leaves its place. See `ask_to_leave`.
- The pond is one flat surface, the node `water_pond`. `POND` in `world.py` owns its place and shape. `frame_data_mirrored` makes the mirrored camera, and
  the passes "Mirror" and "Mirror light" draw into the targets of the scene before the scene does. A second pond at another height needs its own mirror passes.
- Light is calculated once for a pixel of the picture if all its samples show one surface: `light_whole.frag.slang` decides this, and `light_spread.frag.slang` copies the
  result to the samples. The pass "Light edges" lights each sample of all other pixels, because the depth test skips the copied ones. Fire and water are always lit for each sample.
  A whole pixel traces a shadow with two patterns of its samples, and with all four when the two differ or the lamp is not weak. With fewer, soft shadows get grainy, and thin things near a lamp cast lines. A lamp below `FAINT_LAMP` traces none.
  The texture of the occlusion has one value and its depth for each pixel. Its pattern repeats after two pixels, so the blur over three pixels removes it. A wider blur takes the ridges from corrugated metal. The mirror passes light each sample.
- In the mirror passes, `is_mirror()` is true: all below the water, the water and the cursors are discarded, and flames get their palette color.

## Model files

- `assets/scenes/camp/models` has one file for each `Model_Part`, and `index.pack` with all meshes, boxes, nodes and names. `tools/blender/pack.py` writes them, and `src/shared/pack.odin` reads them.
  Each has its own copy of the format: after a change, increase the number in both magics. `PARTS` and `Model_Part` need the same order, and a test compares them.
- `_part` in `pack.py` selects the part: a clip by the name of the person, the clips with a gun to `fight`, a mesh that only `yonder_*` nodes use to `east`, and any other mesh by its places. A mesh with a place in the camp stays in `camp`.
- A clip stores texture places, tone, material, glow and bend once. Each pose stores only the change of position (14 bits in the box of the clip) and normal since the pose before it.
  Texture places that move, as on a coat that stretches, are stored for each pose. `part_open` makes full vertices of all this for the graphics card.
- A mesh has at most 65536 vertices. No file may come near 100 MB, because GitHub refuses it.
- The desktop has all parts in the program. The browser loads them while the game runs, at most three at a time: first `Stage.needed`, then `Stage.wanted`, then the rest in the order of `Model_Part`.
  `parts_select` in `src/view/parts.odin` fills both. The game waits only for `needed`: the camp, the own character, the fight while there is a raider, and an area in the picture. All others appear when they are there.
- The view must never read vertices: it has only the index. The host frees a part after the upload. A new area needs its own part, and a line in `SCENE_ASSETS` and in `_part`.
- `Plan` in `src/passes/plan.odin` keeps its cells, so a part that comes later adds its walls to the map of the swept light.

## Wardrobe

- The part `wardrobe` has clothes as separate pieces: one mesh for each piece, and `figure_poses` with all poses. `figure_draw` in `src/view/wardrobe.odin` draws one instance with the flag `Posed` for each piece that shows.
  Only the own character can wear them: `Outfit` in `src/game/state.odin` with `rake look OUTFIT=guard`, or "Wardrobe" > "Outfit" in F1. `None` is the normal figure, which also stands in until the part is there.
- `tools/wardrobe/people.rb` has the shapes, for the gem Scrapwright. It makes `people.wardrobe`, and `tools/blender/camp/wardrobe.py` writes that into the model files and `src/view/wardrobe_data.odin`.
  `rake assets:wardrobe` does only the second step and leaves all other parts as they are. With `SCRAPWRIGHT=<folder of the gem>` it does both. `rake assets:models` includes the second step.
- The poses come from `people.py`, so the pieces move as the drifter does. After a change of his clips, run `rake assets:wardrobe` with `SCRAPWRIGHT`. A test compares only the lengths of the clips.
- A vertex follows at most two bones. `spare` and the fourth value of the normal have both numbers and the share of the second bone, see `figure.slang`. At most 32 bones fit.
- `figure_poses` has no triangles. Each vertex is one row of a matrix: 3 rows for each bone, `FIGURE_BONES` bones for each pose. The pipelines read them from a texture, and `rays_bend.ray.slang` reads them from the vertices.
  A change of this layout needs both shaders, `pack_poses` and `wardrobe.py`.
- Both shaders keep the pieces above the ground of the figure, because the hem of a coat and the soles go below it in some poses.
- `PIECE_HIDES` tells which slots a piece covers, as a coat covers the arms. A new outfit is a value of `Outfit` and a line in `OUTFITS`.

## Swept light

- `src/passes/sweep.odin` calculates the light that comes from the side: lamps, fire, sunlit ground, light from walls, and sky light under a roof. The method is radiance sweeping,
  see https://jason.today/radiance-sweeping-post. It is 2D, so it works on a map of the camp from above, and only for surfaces below about 3 units.
- `src/passes/plan.odin` cuts the models of the camp at four heights when they load, and makes this map: color, how much light a cell stops, and if a roof is over it.
  People, doors and all other things that move are not in it. A new prefix for solid nodes needs a line in `SOLID_NODES`.
- The map around the camera has `SWEEP_CELLS` cells of `PLAN_CELL` units, and moves only by whole cells. Without this, the light flickers when the camera moves.
- One workgroup of `sweep.comp.slang` does one direction for all columns: `SIDES` times `WAYS` groups run at the same time, and each waits once for each column.
  Do not put more directions in one group: two save no time, and six leave most of the graphics card without work. `CELLS` is also the size of a group, and WebGPU promises only 256.
- The light goes through two sweeps: the first has the lamps and the sun, and the second also has what the ground and the walls give back.
  A first sweep with cells of twice the size saves no time on a GTX 1080 Ti.
- `swept_at` in `swept.slang` reads it. It replaces `bounce_light`, and the lamps without a shadow. The sun, and the lamps with a shadow, stay as they are.
  The map has no height. So a low thing such as a crate stops the light of lamps but not the light of the sky, and a surface above about 1.5 units reads the map `SWEPT_STEP_ABOVE` in front of it.
  Without both, the wall above a pile of crates is black.
- The group "Swept light" of F1 changes it. "Amount" at 0 gives the old light and skips the passes.
- `src/engine/gpu/compute.odin` has the compute passes. A shader with the name `*.comp.slang` reads textures from slot 0 on, and writes one texture in the slot after them.

## Ray tracing

- On a Mac with an M3 or newer, rays find the shadows of the fire and the lamps. All other computers and the browser search in the depth of the picture, see `lamp_visibility`.
  Pictures and videos do not use rays, so the references are the same on each Mac. `RAYS=1` turns them on in `rake look`, `look:video`, `gpu`, `speed:gpu` and `flicker`, and `-rays:off` turns them off in the window.
- The pass "Lamp rays" writes a texture with 4 bits for each of the first 8 lamps with a shadow: 0 is not traced, and 1 to 15 is how much of the lamp a pixel sees. `lamp_traced` in `light.slang` reads it.
  Where it is 0, and for surfaces that are not in the picture, such as the open part of a wall, the old search is used.
- Each pixel starts with 3 rays to fixed places on the lamp, and takes 14 where they disagree. Do not turn the places from pixel to pixel: the soft edges then show dots.
- `room` of `light` in `src/view/stage.odin` is the distance around a lamp in which nothing stops its light. Without it, the table under the shop lamp makes the floor dark.
- WebGPU has no rays, so `src/engine/gpu/rays_darwin.odin` calls Metal. wgpu-native 29 does not give its queue, and work on another queue has no order with it.
  `rays_queue_watch` therefore replaces the method of the Metal device that makes a queue, only while wgpu creates its device. The rays read the models from the buffers of wgpu: `ray_buffer_create` finds them in the same way.
  After an update of wgpu, check the log for "The rays are off".
- A mesh gets its structure when it is first drawn. People, their clothes, cloths and flags get a new one in each frame, from vertices that `rays_bend.ray.slang` bends. Grass stands still for the rays.
- `slangc` writes the Metal code of `*.ray.slang`, but forgets that a shadow ray can stop at its first hit. `rakelib/shaders.rake` adds that line, and stops if it does not find the place.
- One ray in each pixel costs about 1 ms on an M3 Max at 2560 x 1440. Rays for the sun, the occlusion and reflections were tried: they cost 2 to 5 ms and changed little.
- Rays need about 780 MB more memory on an M3 Max, and 560 MB of it belong to the driver: it takes them when a shader with a ray query runs for the first time. The size of the picture does not change this.
  About 290 MB are for any query, 220 for a scene with instances, and 50 for things that are not opaque. Our own buffers and structures are small.

## Kept picture

- "Potato mode" of the settings turns this on, for slow devices. It is off at the start: then each frame draws the whole world once, exactly as without this section, and only the view.
  `Stage.potato` has the setting. The second `Layers` and the copy of the lit picture exist only while it is on, because an iPad ends a page that uses too much memory.
  It also draws less: `resolution_seen` gives a quarter of the pixels of "Fine", and the shadow map has `POTATO_SHADOW_SIZE`. The rules keep their own resolution, so states and replays do not change.
  The pictures of `references` and `rake look` have it off. `-potato` turns it on for a run, and `POTATO=1` for `rake look`, `flicker` and `speed:frames`.
- People, grass, flags, clouds and gusts change only in each beat, 10 times a second. The fixed camera moves by whole pixels, and all patterns stay at a place in the world.
  So the lit world is drawn once for each beat, larger than the view, and "Present" moves it with the camera. `src/passes/still.odin` decides what each frame draws. It calls no graphics, so tests can use it.
- The work of one picture is in five steps (`Still_Step`), one in each frame at 60 frames a second. The world shows after the third, so people and lightning come 2 frames late. With fewer frames in a beat, a frame takes more steps.
- The passes of the kept picture draw into one of two `Layers`, while the other one shows. Occlusion, the mirror and the depth buffer have one texture, because only the drawing of the next picture uses them.
- Rain, dust, puffs, fireflies, the palette, "Finish" and "Present" run in each frame. They use the `Frame_Data` of the picture that shows, so their light and their place fit to it.
  `frame_data_follow` copies the values that must be new in each frame. If a pass of each frame gets a new value from the time, add it there.
- `KEEP_UNITS` in `src/shared/grid.odin` is the part around the view that is drawn too. The planner starts the next picture before the camera leaves it, and gives it a lead in the direction of the camera.
  If the camera jumps, or another scene or feature is selected, one frame draws all steps. This must not happen while the player moves the view: a test tries it with many speeds and frame rates.
- What the view leaves out because it is far away must be outside `VIEW_REACH` and `keep_reach`: the kept picture is larger than the view, and shows a place before the camera is there.
- The ghost moves in beats, so "Ghost" is one of the kept passes.
- A pass that must be new in each frame costs its full time in each frame. Put what moves in beats into the kept picture.
- With the mode off, "Outline" comes after the puffs and the rain. With it on, it is a kept pass and comes before them.
- `is_changed` starts a new picture before the next beat, for example for lightning. A new value of `Stage` that can jump between two beats belongs in `still_view`.
  A model file that arrives late also starts one, so it shows while the game is paused too.
- The turned camera draws all steps in each frame, without the part around the view.
- Rays are off in this mode, see "Ray tracing": the light comes one frame after the surfaces, and the devices that need the mode have no rays.
- A saved picture has all steps.

## Materials

- `assets/scenes/camp/materials.txt` has all materials, one line each. The order is free. `rake materials` shows them, `materials:add NAME=moss LIKE=stone COLOR=#5a6b4c` copies
  one, and `materials:change NAME=moss SHINE=0.2` changes one. Each build checks the file and writes `build/materials`. `rake run` reloads it when you save it.
- `scale` (hexagons for one texture) and `smooth` are in the shape: after a change, run `rake assets:models`. All other columns show without an export.
- `textures.txt` has the names of the textures in the order of the layers. `tiles.py` draws one for each name. The first four are for the ground, and `scene_camp.slang` has their numbers.
- A vertex of the models has the number of its material, and a tone: the color of the material times the tone is the color of the vertex. `index.pack` has the names for the numbers,
  so a new line in the file does not change it. A material that the models use must stay in the file: the game stops without it, and a test finds it.
- `materials_prepare` in `src/view/material.odin` writes the table into the frame in each frame, and `surface_vertex.slang` reads it. In F1, "Materials" > "Number" selects a material:
  0 is none, and 1 is the first line. The panel also keeps each one that you changed, and "Log values" writes them to the log. It does not change the file.
- The swept light takes the colors when the models load, so it does not follow the sliders.
- The tone is chosen so that the color comes out in whole steps of 255. `surface_vertex.slang` rounds it, and multiplies by `1.0 / 255.0`, as the card does for a normal color. Keep both, or some pixels change.
- A value of `Material_Kind` must agree with `frame.slang`, and `KINDS` in `tools/materials.rb` with its names.

## North

- `tools/blender/camp/north.py` makes the monoliths, the hand and what lies around them. `HAND`, `SOCKET` and the ways to them are in `world.py`, because the ground uses them.
  The game does not explain this place: do not add a text, a label or a task for it.
- The camp has 64 rows and 48 columns. The map has `NORTH_ROWS` more in the north, `SOUTH_ROWS` more in the south and `EAST_COLUMNS` more in the east, and the camp keeps its places in the world.
  Row 0 is in the north. `MIDDLE_ROW` and `MIDDLE_COLUMN` are the row and the column of the origin. 63 columns are the most that a `Board` can hold.
  `hex.odin`, `world.py`, `TRACK_MIDDLE`, `MIST_NORTH` and `MIST_WEST` must agree: `#assert` compares the numbers in Odin.
- `tall_far_*` stand behind the border `FAR_NORTH`, which goes from the west edge to `FAR_EAST`. A person sees their feet, but cannot go there. East of it, the map goes on to the cemetery.
- Nodes with the name `whisper` are the lines that glow at night, see `draw_whispers`. The name comes after `wall`, so it does not change the sway of older things.
- The hum plays near `LEVEL_HAND`, and only when a person can hear it.

## Cemetery

- `tools/blender/camp/cemetery.py` makes the graves, the crypt, the fence and the dead trees, and `ghost.py` the ghost. `YARD` and its paths are in `world.py`, because the ground uses them.
  The whole place has the turn of the shop, and lies in a bay of the mountains, northeast of the village. `cemetery.py` places all things from the middle of the yard, before this turn: use `put`, `stand`, `close_box` and `yard_place` there.
  Its nodes are `yard_*`: the name comes after `whisper`, so it does not change the sway of older things. They open around the player as `tall` does.
  `yard_draw` leaves out the nodes that are too far away to be seen or to cast a shadow into the view.
- `YARD_ROAD` in `world.py` is the dirt road from the village to the gate, and `ROAD_LINE` its smooth line. `ground_point` paints it and presses the wheel ruts into the ground, and `make_ground` uses smaller faces there.
  Use `road_away` to keep a new thing off the road. `make_sign` in `cemetery.py` makes the painted sign next to its start. The sign belongs to the part `camp`, because a player sees it from the village.
  Its letters use the material `sign_paint` of the kind `figure`: dirt covers a `SOLID`, and then a letter can be missing.
- The attribute `Glow` of the ground tells how gray it is. Ground does not glow, so `ground_surface` can use the value.
- The fog is the mist, see `src/view/mist.odin`. The areas `yard_fog_*` have it all day: `Mist.stays` keeps them when `Daylight.mist` is 0. Then only the rows of the cemetery move,
  `mist_area` is a turned box around the areas and skips all other pixels, and `mist_color` takes most of the color out of the sun, so the fog is gray at dusk too. It runs only while `yard_is_near`.
- The ghost has no state: `ghost_at` in `src/view/ghost.odin` calculates his place, mood and joke from `rules.tick`, so all players see and hear the same. The rules do not know him,
  and people walk through him. A new joke needs two texts next to each other, `Joke_<n>_Setup` and `Joke_<n>_End`, and a new value of `JOKES`.
- In a pinned seed he moves, but has no text and no sound. In a fight he is silent.
- `ghost.py` builds him with the body of a normal person from `people.py`, so he has the size of one. `ghost.frag.slang` fades his legs, and a tone of 0 is a dark hole: his eyes and mouth.
- An instance with `Ghostly` is only in the pass "Ghost". It draws him into the mirror target with his own depth, so only his nearest surface counts, and then blends it over the lit picture.
  `Stage.ghost` is the box around him and his mist: the pass covers only this box. It also adds how much he covers to the fourth value of the lit picture, above 1.
  `finish` then shows him in front of most of the fog. Without this, he is white in thick fog.
- The blue mist behind him is a gas simulation, `src/view/gas.odin`: ten steps a second, as he moves, on a square of cells that follows him. Each step adds gas and a swinging push where he passed,
  strengthens the whirls, removes the pressure so that the gas flows around itself, and moves and fades it. Only his way feeds it, so it goes when he stops. The first value of a cell is how much gas, the second how fresh:
  fresh gas is higher. `gas.slang` walks through it for each sample, and `haunt.frag.slang` puts him in front of it.
  When he comes near, `WARM_STEPS` run at once, so a shot has the whole trail. For two players the trail is almost the same, not exactly. The knob "Mist" of the group "Ghost" changes it.
- While he is near, `palette_fill` leaves out the warmest colors and puts `GHOST_COLORS` at the end, because the palette has almost no blue. The table of nearest colors does not have them:
  `finish` compares them only where he or his mist covers a pixel. Without this, stones and statues get blue spots. A test counts them, also after `look:palette`.

## East

- `tools/blender/camp/east.py` makes the mountains, the bunker, the road and what stands at it. `BUNKER`, `EAST_WAY` and the foot of the mountains are in `world.py`, because the ground uses them.
  The bunker stands at the east edge and has the angle of the shop, but its door faces the camp: `BUNKER_TURN`. Use `put`, `close_box` and `bunker_place` there. They multiply by `BUNKER_SCALE`. `LEVEL_BUNKER` is the hexagon in front of the door.
- `range_depth` tells how far a place is inside the mountains. `LEDGES` cuts this into steps, and `buttress` turns the cliffs to the camera, also at the angle of the shop.
  Without it, the long west side shows only its flat tops.
  In the south the mountains get lower, so that the picture never shows their end. Around `SPUR` they are also lower: this part stands between the camera and the road to the cemetery.
- The nodes are `yonder_*`: the name comes after `yard`, so it does not change the sway of older things. `yonder_draw` in `src/view/yonder.odin` leaves out the nodes that are not in the view and cast no shadow into it.
- The sun rises behind the mountains. Their shadows to the west have at most `LONGEST_SHADOW_ON_CAMP` units: a lower copy casts them, so the camp keeps its morning light, and no shadow appears in one frame.
- The letters on the door are a mesh of thin strips, see `make_sign`. The door is seen from the side, so `BRUSH_SHAPE` makes the lines thinner across than up. The lamp over it is lit when the lanterns are.
- A click on the bunker door or its panel sends the player to the panel on the right pillar, the spot `Door`, see `is_on_door` in `src/view/eye.odin`. Its use starts the alarm.
  `src/game/door.odin` owns the only state: `alarm_until`, the tick when the alarm ends. A second use during the alarm changes nothing. The door always closes again, because there is no place behind it yet.
  Online the server starts it, and `Camp.alarm_ticks` in a snapshot gives the time that is left, so a player who joins late sees the rest.
- `src/view/bunker.odin` calculates all of the sequence from the age of the alarm: the red lights, the wheel, the three jerks of the door, the jam, the fall, the dust, the stones and the sounds.
  The constants at its start are the timeline in seconds, and all must fit in `ALARM_SECONDS`: a test checks this. `bunker_pose` moves the nodes, and `bunker_draw` adds the lights and the dust.
- `bunker_quake` shakes the view when the door lands. `eye_take` adds it to the middle of the view, so the picture, the labels and the pointer move together. The rules do not know it.
  It gets weaker with the distance to the door. The siren gets quiet for a moment at the slam, and the slam can be heard as far as the siren.
- The slam must have enough between 600 and 4000 Hz, because phone speakers play nothing below. `SOUND_EARLY` in `web/sound.js` has the sounds of the door that play once: without this, the browser is silent the first time.
- Each lamp turns once in `BEACON_TURN_SECONDS` and flashes `BEACON_FLASHES` times in this time. The two lamps together must stay at three flashes in a second or less, because more can cause seizures. A test counts them.
- The nodes `yonder_beacon_<n>` are the glass, `yonder_beam_<n>` the bright strip that turns in it, `yonder_cage_<n>` the cage, and `yonder_wheel` the wheel of the door.

## South

- `tools/blender/camp/south.py` makes the highway, the car and what lies around them. `HIGHWAY`, its angle and `HIGHWAY_CAR` are in `world.py`, because the ground uses them.
  The highway has the angle of the shop. Use `put`, `close_box` and `highway_place` there: `u` goes along the road to the northeast, and `v` across it to the camera.
- The road has no edge of its own. `road_height` lowers the asphalt below the ground where sand covers it, and `road_paint` colors it by the same height. Marks and cracks are strips that follow this height. The cracks use the material `tar` of the kind `cutout`, because dust and mud cover all flat surfaces of the kinds `solid` and `figure`.
  The nearer carriageway has the lane 1 and is almost buried.
- The car is one mesh. `car_hull` joins the body and the cabin and cuts the room, the windows, the wheel arches and the seams out of them. The cut faces keep the material `dark`. The rust is in the tone of the vertices, so `fine_mesh` makes small faces outside.
- The nodes are `yonder_south_*`: `yonder_draw` draws them, and the name comes last of the `yonder` nodes, so it does not change the sway of older things. `_part` in `pack.py` puts them in the part `south`.
  `settle` moves small things of the camp and of the cemetery off the asphalt.
- `LEVEL_HIGHWAY` is the hexagon next to the car. The signs and plates have no letters.

## Hot reload

- Debug builds load `build/<platform>/debug/module`. Release builds import `src/module` directly.
- The states of game and view are separate memory blocks of the host. A changed layout resets only its own state. The log
  tells which state was kept.
- A change in `src/shared` can change the API. Then the host refuses the library: build and start again.
- Old libraries stay loaded, because a state can point to their constants.
- The view embeds the files in `assets`, so they reload too.
- The view finds events when it compares the rules with its last copy. Zero or many ticks in a frame are correct.

## Renderer

- `src/engine/renderer` is the base: device, window, frame, capture, textures, buffers and pipelines. It imports no project package.
- `src/passes` belongs to the game: `passes_draw` is the list of passes. The host calls it, the view only fills `Picture`.
- `picture_layout` in `src/shared/picture.odin` gives the size of the picture. The rules use `CANVAS_SMALLEST`, never the size of the window.
  `layout.world` is the part of the picture for the world, on the left of the console.
- `layout_test.odin` checks scenes, menu pages and a bot game in all languages: no text over a text, all in the picture and in the atlas.

- `src/engine/gpu` draws with WebGPU everywhere: wgpu-native on the desktop, the browser on the web. It keeps the names and types of SDL_GPU, but does not call it.
  Only `device_*.odin` and `surface_*.odin` differ between the systems.
- wgpu-native uses Metal on macOS, and Vulkan on Linux and Windows. It checks all calls in all builds. A fault goes to the log, and shots, `rake gpu` and
  `-frames` then fail.
- F2 or `-timings` shows the time of each pass, and `rake speed:gpu` prints it for one frame. `rake speed:frames` measures frames in a row, see "Kept picture". Call `gpu.TimePass` before each new pass. A pass counts only the time
  after the end of the previous pass, because the card starts passes early. The browser version has no timestamps.
- If a pass samples with a linear sampler or reads a texture array, put the slot in `slots` of `renderer.Shader`.
- Give each texture in a shader `TEXTURE_SLOT(n)`. In WGSL a texture and its sampler need two numbers.
- Give a shader function the values of a `Light`, not the `Light`. Slang makes a pointer of it, and wgpu-native refuses that. Rake checks it.
- The tests of `src/view` are built with `-o:speed`, because they play whole games. Asserts and bounds checks stay on. Give each language its own test for such a game, so they run at the same time.
- Test files need `#+build !js`: `core:testing` of this Odin release does not compile for the browser.

## HiDPI

- SDL window sizes are pixels on Windows and X11, and points on macOS and Wayland. `src/engine/platform/display.odin` converts them. Do not give SDL a size without it.
- The picture, the swapchain and the layout use real pixels, and read the size in each frame. Do not store it.
- SDL gives a mouse position in window units. `shared.window_to_canvas` changes it to the canvas.
- `-display` writes sizes and scales to the log, and exits. A crash report has the last values.
- Windows reads the DPI awareness from `packaging/windows/game.manifest`, before SDL sets the same one. `build:windows` checks it in the exe.

## Replay

- A session writes `replay-*.dat` in the folder of the player: seed, loaded save, inputs and a state hash each second. The last five stay.
- All that the rules use must come from the seed, the save and `Input`. If the rules need more at the start, add it to `Session_Header` and increase `SESSION_FORMAT`.
- After a hot reload the file ends. Make a commit before a test session: a replay without a commit, or from a changed tree, cannot name its rules.

## Private paths

- `rake package:*`, `rake app` and `app:release` stop if a binary or package has the home folder, the project folder or the user name of this computer.
  A user name with less than 5 characters counts only in a folder path of a user.
- On macOS, the release link has `-Wl,-S`. Without it, the debug map keeps the full path of `libwgpu_native.a`. The names for `rake crash` stay.

## Save and settings

- Before the first release, change `Save` in `src/game/save.odin` as you like. Before each release, `rake save:sample` keeps a sample in `src/game/saves`.
- To change `Save` after a release: copy the old type to `Save_<n>`, increase `SAVE_VERSION`, and add its size and an upgrade procedure to `SAVE_STEPS`.
  Keep all old steps. `src/shared/shared_test.odin` has an example with three versions.
- A test loads all samples. It fails if `Save` changed after its sample, or if an old version has no sample.
- The host writes when `Status.save_revision` changes. The old good file becomes the backup. A save from a newer version is never replaced.
- The view changes the settings, and the host applies and stores them.
- Without a stored language, `platform.preferred_language` takes the first known one from the system or the browser. Pictures and videos stay English.

## Pause

- Lost focus, a minimized window, a removed gamepad and a sleep of the computer set `View_Input.interrupted`. The view opens the menu.
- While `Frame.paused` is true, the game gets no ticks, and effects and music stop. The interface group continues.

## Audio

- SDL is the device. miniaudio has no device and no threads: the SDL callback and the recorder both call `audio_render`.
- The audio callback holds the lock of the SDL stream. Use the `audio_*` procedures, not miniaudio, in the host.
- Do not allocate in the callback. A test counts the allocations.
- miniaudio also has a node graph for effects. Its repository has a reverb node in `extras/nodes/ma_reverb_node`. The game
  does not use them. Add a node only in `src/engine/audio`.
- `MA_NO_DEVICE_IO` and similar options change the structures. The Odin bindings then read wrong fields. The game compares them at the start.

## Crash reports

- `rake crash` shows the nearest symbol before the address. A name can be wrong for a procedure without a symbol.
- One hook writes the report for assertions and bounds errors, and a signal handler for the rest.
- `core:debug/trace` is not used: on macOS it links a private framework, and it stops in a signal handler.
- Release binaries on Linux and Windows have no names. The report has offsets, and `rake crash` finds the names.
- `rake smoke:windows` tests only assertions and bounds. Wine on Rosetta stops at a real memory fault. All four crashes were tested
  by hand on Windows 11.
  Also about 1 of 8 starts stops with "rosetta error" when SDL starts its gamepad system. A program with only SDL does the same, and never without
  gamepads. The task then tries again, at most three times.
- Only the main thread has a stack for the signal handler. An overflow on another thread gives no report.
- Do not put a path or the name of the player in a report or a log.

## Traps

- Odin on Windows links `SDL3.lib` from its `vendor` folder, which needs a DLL. `copy_windows_vendor` makes a `vendor` collection with our static SDL.
  If SDL bindings import a new `vendor` package, add it to `WINDOWS_VENDOR_PACKAGES`.
- Give `engine_link_arguments` to each target that uses the engine. Without them, Odin links the Homebrew SDL without a message.
- Odin always links macOS programs with `-L/opt/homebrew/lib -lSDL3`, before our flags. If Homebrew has SDL, the linker prints a warning about
  its `libSDL3.0.dylib`. `-force_load` and `-dead_strip_dylibs` keep it out of the binary. Each build of the game checks this with `otool -L`.
- `packaging/linux/Dockerfile` also gives the Odin release for Windows. After a change there, change `WINDOWS_ODIN_CHECKSUM` too.
- The host and `packaging/linux/Dockerfile` must have the same Odin release. Homebrew has `dev-2026-12a` but prints `dev-2026-12`. The real
  `dev-2026-12` stops with "ODIN_MATH_PURE is unused".
- wgpu on macOS draws nothing while other windows cover the game. `-frames` therefore keeps the window on top.
- Homebrew has Odin without the libraries of Box3D, only with its source. `rakelib/box3d.rake` then compiles it. For the browser this needs a clang with `wasm32`, from `brew install llvm`.
- The bindings of Odin and the pinned wgpu must have the same version. `rake wgpu:install` checks it. The browser needs only the bindings.
- `rake build:linux` uses the Steam Runtime 4 SDK, pinned by digest in `packaging/linux/Dockerfile`. On ARM computers it is emulated and slow.
- Do not read a C variable with `foreign _`. On Windows, Odin reads it as a DLL import, and a static link leaves it empty. Use a C function.
- The colors are not linear. Blending is done on the values of the picture files.
- Odin evaluates the upper bound of `for _ in 0 ..< f()` before each iteration. If `f` changes state, put the result in a
  variable first.
