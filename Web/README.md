# The games in a web browser

What the web versions of the games share. A game's own Swift source is compiled to WebAssembly and drawn with WebGL 2, or
on a 2D canvas if the Mac game paints its picture with Core Graphics (see "Painted games" below). The rules, screens, effects, input
and sound are the Mac game's, with only the imports of Apple's frameworks changed. Nothing here is part of the `BBCGameKit` Swift package, and the Mac games do not use it.

## Building a game

In the game's own `Web` folder:

```zsh
./web.sh build                      # puts the site in ~/Developer/Builds/<Game>-Web/site (WEB_BUILD_DIR to change it)
./web.sh serve                      # plays it on this Mac only, at the address it gives
./web.sh test <pictures folder>     # plays it in a hidden, silent copy of Chrome, saving pictures as it goes
```

It needs a Mac with Xcode, the [swift.org](https://www.swift.org/install/macos/) 6.4.4 toolchain installed for the current user, that
release's WebAssembly SDK (Xcode's own Swift can't build for the web), Node and Python. The test needs Google Chrome. The first
build downloads binaryen from npm, to shrink the program. The game's `web.sh` looks for this repository in
`~/Developer/BBCGameKit`; set `BBCGAMEKIT` if it is somewhere else.

## Putting it on a web server

Copy everything in `site`, including `.htaccess`. That file is for Apache: it allows WebAssembly to run and lets browsers keep the
files. Any other server that can send plain files will do, if its security policy allows `'wasm-unsafe-eval'`. The build gzips the
program and artwork and the page unpacks them, so the server need not compress anything. Each build marks its files with `?v=` and
a code made from their contents, so browsers fetch new ones after a change.

## What is here

| Path | What |
|---|---|
| `web.sh` | Copies the game's source and the `BBCGameKit` release it uses, and builds, serves or tests the site |
| `Sources/AppleShims` | Small stand-ins for the parts of Apple's frameworks the games use |
| `Sources/Game` | Joins a game to the page |
| `Sources/Exporter` | A Mac tool that saves the artwork, drawn by the game's own code |
| `Sources/Painted`, `painted` | The same three things, and the drawing, for painted games, including those with a 3D scene |
| `page` | The page: WebGL drawing, keys, mouse, controllers, sound, saved settings |
| `test.mjs` | The browser test |

## Adding a game

This works for the games made on the Galaxian pattern: `GameScene`, `Effects`, `Batch`, `Input`, `Audio`, `Renderer`, `Atlas` and
`Art` in `Sources/<Game>App`, and the rules in `Sources/<Game>Core`. It also works for those on the later pattern that Meteors,
Fortress and Snapper share, with more in `Join.swift` (see "The later pattern" below). The game's `Web` folder needs:

| File | What |
|---|---|
| `game.sh` | The game's name, the files that draw its artwork, and its port for `serve`. `NOTICES` lists any licences in the repository that must be copied to the site. `USES` lists any of those files the game itself reads. A space in the name is left out of the module names (`RocketRaidApp`) and is a hyphen in the build folder (`Rocket-Raid-Web`) |
| `look.js` | The shaders that are the game's own: the backdrop, the final picture and the strength of the glow. `smooth = true` if its BBC picture uses the smooth sampler; `room` is how many seconds its reverb takes to fade, if it is not a medium hall (0 for none, when the game makes its own echo). `rate` is the game's samples a second, if not 48,000, and `volume` how loud it plays, for a game with no reverb |
| `Join.swift` | `isTyping`, `testState` and `testSet`, as `Sources/Game/WebMain.swift` describes, and `numberKeysInPlay` if the game uses number keys itself |
| `test.mjs` | What the test needs to know about the game |
| `web.sh` | The same few lines in every game, which call the `web.sh` here |

Points to watch:

- `Int` is 32 bits on the web. The build stops if it finds a shift that needs 64, but not a sum that grows too big as the game goes on, which
  stops the game: use `&*` and `&+` for those. The test's forty minutes are there to find them.
- WebGL does not define `smoothstep` with its edges reversed, which Metal allows. Use `mstep` for those.
- A game whose `FrameData` has a `soft` flag gets its title backdrop blurred, by the amount set in BBCFrame's `TitleBackdrop`.
- A backdrop drawn from the shape of the ground gets it from `setField`, which the game's `Join.swift` calls; its shader reads `field`.
  Planetoid is the example.
- A game whose backdrop is given different numbers from the others (`TerrainUniforms`) says how many in `look.js`, as `numbers`, and
  names them there. One whose glow starts differently has a `prefilter` there too. Frak! is the example of both.
- A game that draws its world only inside part of the picture says where with `playField` on `FrameData`, in `Join.swift`, and
  `twist` there is four more numbers for the final picture's shader. Frak! again.
- A game that draws its BBC picture itself, a pixel at a time, hands it over as `screen` on `FrameData`. Thrust is the example.
- A game whose artwork is lit has a second layer, of which way each surface faces. `Export.swift`, beside its `Join.swift`, hands both
  layers to the exporter, and its `look.js` has the lighting, as `lit`. A glow that also spreads differently has `down` and `up` there;
  `sharp` leaves the lettering unsmoothed in the BBC picture, and `softened` leaves squashed artwork unsharpened. Imogen is the example.
- A game that uses keys that repeat while held, or `Cmd` or `Ctrl` with a letter, has `keyRepeated` and `command` in `Join.swift`. Imogen again.
- A game with no score to make has a `play` of its own in `test.mjs`, tried instead of firing and typing initials. Imogen again.
- A game that doesn't use `Shift` or `Ctrl` needs an empty `flagsChanged` on `InputManager`, in `Join.swift`. Monsters is the example.
  One that never uses the mouse may need an empty `mouseMoved` or `mouseButton`. Thrust is the example.
- A game that turns with `Caps Lock` is told when it is on, in `flagsChanged`. Meteors is the example.
- If the game calls something of Apple's that is not in `AppleShims`, the build says so. `String(format:)` there knows only the
  forms its comment lists.

### The later pattern

Meteors is the example of a game whose renderer was written later. Its `Join.swift` gives the shared code the names it expects
(`TerrainUniforms` for its `BackdropUniforms`, `Glyph` for `GlyphEntry`, `a` and `twist` for its `CompositeUniforms`), adds the light
to the end of the world's sprites, and moves the origin of its positions from a corner of the picture to the middle. Its
`Export.swift` does the same for the exporter, which can read the atlas's private parts. In `look.js`:

- `onTop = true` draws the lettering on the finished picture, after the glow and the title page's blur, with `hudSprites` over it.
- `plain = true` smooths the artwork from its full size only, as a Metal sampler with no mipmaps does.
- `bloom.levels` is how many times the glow is halved, if not 6, and `bloom.widest` keeps only the widest of those instead of adding
  them together.
- `place` says where a corner of a sprite goes, for a game that also slants sprites or draws them as parallelograms.
- A `backdrop` with a picture in it, such as Snapper's maze, can use the artwork itself as `art`: add the picture in `Export.swift` and
  send where it is with the backdrop's own numbers.

JCB Digger is the example of a game with more pictures than the atlas holds. Its `Export.swift` puts them underneath, with smaller copies,
and adds the tables the Mac game reads from files, as names; its `look.js` repeats the grass and chooses between its sizes. Its title page
is drawn on the finished picture, by going first in `overlay`, and its BBC picture fills only part of the screen, so it goes to the backdrop as `field`.

Fortress is the example of `place` and `bloom.widest`, and Snapper of the maze. Some of Fortress's pages have no backdrop, and its `Join.swift` has those drawn plainly even in Hi-Res.

### Painted games

Manic Miner is the example of a game with no Metal renderer, which paints each frame with Core Graphics. Its painting code is compiled
as it is: a stand-in for Core Graphics makes a list of what it draws, and `painted/render.js` draws that on a 2D canvas. There is no
`GameScene`, `Atlas` or shader, and `look.js` has only the sound. Its `game.sh` has:

- `KIND=painted`.
- `APP_FILES`: the files in `Sources/<Game>App` to use whole.
- `take()`, if it needs parts of another file, such as `main.swift`: it copies them out with `sed`. The build stops if they no longer fit.
- `FILES`: the files and folders the game reads, which are packed as they are.
- `FONTS`: the fonts it writes with, each with `:` and any characters it needs beyond the usual ones. Their letters are drawn large on
  this Mac and packed, so the web needs no fonts. Small letters are thickened as macOS does it, by amounts measured with Menlo, and large ones by moving their edges out.

`Join.swift` has a class that conforms to `PaintedGame` (see `Sources/Painted/Game/WebMain.swift`) and does what the Mac game's window does.

The other painted games show the rest:

- **Crazy Painter** draws with SpriteKit, and `Shims/SpriteKit.swift` stands in for the part it uses. Its artwork is made by its own code when it
  starts, so `Export.swift` does that on this Mac instead and saves the pictures; `ART` in `game.sh` lists the files that takes, and
  `take_art()` copies parts of others.
- **Starship Command** has `PICTURES`, a folder of artwork to pack for the web: a picture is kept as a JPEG and a mask where that is much
  smaller. Its sounds go through the stand-in for `AVAudioPlayer`.
- **Repton** and **Repton Two** are two games from one repository, each with a folder of its own. `MODULE`, `APP` and `JOIN` in `game.sh` say
  where the rules, the app and `Join.swift` are, when they are not where the game's name suggests. They fill their Hi-Res picture themselves, a
  dot at a time, so they have `SIMD=yes`, which needs Safari 16.4 or another browser from about 2021 or later.

- **Elite** saves text files, and lists the ones it has saved: the stand-in for `FileManager` keeps a list for each folder. Its `Join.swift` has
  `command`, for `Cmd` or `Ctrl` with a letter, and its `look.js` listens for two kinds of key that the page doesn't have.
- **Sentinel** paints its picture round a 3D scene drawn with Metal. Its renderer is compiled as it is too: `Sources/Painted/Metal` stands in for Metal
  and lists what it is asked to do, and `painted/metal.js` does that with WebGL 2, off the screen, for the 2D canvas to use as a picture. The game's
  shaders have to be written again by hand, in `shaders.js` in its `Web` folder, under the same names. A game with that file gets the stand-in, and
  the others don't. It covers what these games use: one kind of drawing buffer, smoothed edges, depth, shadows, textures and blending.
- **Aviator** does the same for its bridge, town, hills and trees. Its two large textures go straight from the page to WebGL. Its `shaders.js` has
  `depth`, as things a long way off need the finest depth there is. Its `Export.swift` lays out the models to pack smaller, and `game.sh` names
  the sums that need more than 32 bits.
- **Revs** has a loop on a thread of its own, which sleeps between frames. A page has one thread, which must not sleep, so `THREAD=yes` has binaryen's
  asyncify change the program: when the loop sleeps, everything it is in the middle of is lifted off the stack, and put back when it is time to wake.
  `Sources/Painted/Threads` stands in for `Thread`, and `Join.swift` calls `Thread.webRun()` in each of the page's frames. `AWAKE` can name functions that never
  sleep, to leave them as they are if that makes the game too slow; Revs doesn't need it. `FETCHES` is an address that the page may fetch from, which goes in the
  site's security policy: its `look.js` fetches the original game's files the first time, with the player's say-so, checks them and keeps them in the browser.
  It is also the example of lettering whose letters have their own widths (Arial, Helvetica Neue): `FONTS` packs those with the pairs that sit closer together.
- **Exploding Fist** draws everything with Metal, and only paints its scoreboard, on a picture that Metal then uses. It shows the rest of what the stand-in
  covers: pictures that the game fills again as it goes, a buffer it rewrites for every frame, things drawn many at a time from one (`instanced` in
  `shaders.js`), and drawing in part of the picture. Its system font has other shapes at each size, so `FONTS` has each size: `MonospacedDigitSystem-Bold@15`.
  It is also the example of a second controller: a game whose `Join.swift` has `pad2_connect` and `pad2_update` is told of one.

The stand-in covers what these games draw: lines, paths, rectangles, ellipses, gradients, clipping, turned and blurred pictures, and lettering.
Shuffling an array gives the same order as on the Mac. In `test.mjs` a game can say that it has no title pages, rumble or `F8` for the
controller, that a controller can't start it (`padStarts`), that it uses the number keys itself (`numberKeys`), which button pauses it
(`padPause`, or `false` if none does), what pauses it from the keyboard (`pause`), which key carries on (`resume`), and which makes a noise (`noise`).
A game that waits for each picture to be shown, as Revs does, needs `drawAll`, or the forty minutes stand nearly still.
One whose engine is always felt says how to start and stop it (`hums`), so that the test can check that it stays on, and stops with the game.
`hiRes` says how to choose the Hi-Res picture, `begin` starts a game where `Space` alone doesn't, and `storage` is what the page is to find in its storage the first time.

## Differences from the Mac

- The number keys `1` to `9`, `0`, `-` and `=` do the same as `F1` to `F12`, as browsers and Windows use some of those. A game that has
  its own use for some keeps them in play: `1`, `2` and `3` fire Missile Command's batteries, `1` and `2` dig
  and fill in Monsters, `1` to `6` and `0` choose the planet and its gravity in Thrust,
  and `1` to `4` are Imogen's forms. In Manic Miner all ten are for walking, jumping and the cheat,
  in Starship Command they are for its dampers and options, and in Elite all ten choose its pages and views, as on the Mac.
  In Sentinel `-` and `=` set the aiming speed, and the digits type secret codes and choose objects in the lab. In Aviator `=` is right rudder.
  In Revs all ten are for the menus, the wings and the BBC's `Shift` and a digit, as on the Mac.
- On Windows and Linux `Ctrl+W` closes the tab, and no page can stop it. In games that use `Ctrl`, don't steer with `W` as well there.
  In those games other letters go to the game while it is being played, even with `Ctrl` held. Everywhere else `Ctrl` with a letter
  is the browser's, except Imogen's `Ctrl+S` and `Ctrl+L`, and the `Ctrl+P` and `Ctrl+F` of Elite, Sentinel and Aviator, and the `Ctrl+F` of Revs and Exploding Fist.
- The reverb is a close imitation of the Mac's.
- A controller has no battery warning, light bar colours or trigger resistance.
