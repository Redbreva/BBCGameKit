# BBCGameKit

Shared macOS Swift Package (`macOS 14+`) statically compiled into games in the Redbreva BBC Micro / arcade collection. **Zero runtime dependencies** — SwiftPM fetches a version tag at build time and bakes the library straight into each `.app` binary.

> **Standing Maintenance Rule (REQUIRED):** Whenever any public API, default behaviour, or release tag in `BBCGameKit` changes, update **both** this `README.md` **and** `~/Documents/Programming Projects/Games/Game_Building_Guide.md` in the same session.

**Current version:** `1.4.0`

---

## Products

| Product | Frameworks | Purpose |
|---|---|---|
| `BBCController` | `Foundation`, `GameController`, `CoreHaptics` | Controller discovery, stale-handle protection, battery readings, disconnect auto-pause / reconnect state machine, 90 s low-battery reminders, edge-triggered buttons, light bar, and haptic kick/rumble. Works in **every** game (Metal, SpriteKit, custom HUDs). |
| `BBCFrame` | `CoreGraphics`, `CoreText`, `simd` | Shared 1024×832 (`1024×768` + `64 pt` strip) layout, 12-key BBC function strip, `BBCTitle` 8×8 MODE 2 block title renderer, `TitlePanel` title-page panels, `StripPicture` key strip image, and `BBCOverlay` low-battery banner. |
| `BBCHighScores` | `Foundation` | Generic JSON-backed high-score table (`BBCHighScoreStore`), `BBCHighScoreEntry`, sorting, capping, and name/initials sanitization. |
| `BBCIconMask` | `CoreGraphics`, `ImageIO` | Single source of truth for the `1024×1024` macOS squircle silhouette (`inset = 100`, `cornerRadius = 185`, soft drop shadow) and border-cropping image reframer. |
| `BBCAppShell` | `AppKit`, `BBCFrame` | Shared window builder (`makeWindow`), `App` / `Game` / `View` closure-backed menu bar (`installStandardMenu`), and `--icon` / `--snapshot` CLI parser. |
| `BBCGameKit` | All 5 | Convenience umbrella product linking all five libraries. |

---

## Adding to `Package.swift`

```swift
dependencies: [
    .package(url: "https://github.com/Redbreva/BBCGameKit.git", from: "1.4.0"),
],
targets: [
    .executableTarget(
        name: "MyGameApp",
        dependencies: [
            "MyGameCore",
            .product(name: "BBCController", package: "BBCGameKit"),
            .product(name: "BBCFrame", package: "BBCGameKit"), // optional for non-BBC-frame games
        ],
        path: "Sources/MyGameApp"
    ),
]
```

> Pull future non-breaking fixes with `swift package update` (or fresh CI builds). Use semantic tags (`1.0.1`, `1.1.0`, `2.0.0`).

---

## Public API Quick Reference (No Source Reading Needed)

### `BBCController`

| Symbol | Notes |
|---|---|
| `BBCControlMode` | `.keys`, `.mouse`, `.joystick` (`RawValue: String`, `title`: `"KEYS"` / `"MOUSE"` / `"JOYSTICK"`). |
| `BBCControllerBattery` | `percent: Int` (0–100), `isCharging: Bool`, `isLow: Bool` (`!isCharging && percent <= 20`). |
| `BBCControllerPauseBanner` | `.none`, `.disconnected`, `.reconnected`. |
| `BBCControllerTickResult` | `modeChanged: Bool`, `shouldAutoPause: Bool`, `didReconnect: Bool`, `afterDropOut: Bool` (with `didReconnect`: false when the usual controller first connects after launch, so don't say "reconnected"). |
| `BBCControllerMonitor(startDiscovery: Bool = true)` | Live hardware monitor; mock init `init(controllerPresenceProvider:batteryProvider:)` exists for unit tests. |
| `monitor.controller` | Read-only active `GCController?` (escape hatch for game-specific features like DualSense adaptive triggers). |
| `monitor.extendedGamepad` | Freshness-verified `GCExtendedGamepad?`. |
| `monitor.hasController` | `Bool` — verifies cached handle is still in `GCController.controllers()`. |
| `monitor.battery` | `BBCControllerBattery?` (`nil` when disconnected, unsupported, or `.unknown`). |
| `monitor.edge(_ key: String, _ isPressed: Bool) -> Bool` | Edge trigger helper. |
| `monitor.syncStandardEdges()` | Snapshots `A`, `B`, `menu`, `options` so held buttons don't re-fire after state changes. |
| `monitor.consumeStartEdge() / consumeBackEdge() / consumePauseEdge()` | Standard menu/pause edge checks. |
| `monitor.setLightColor(_ rgb: SIMD3<Float>, threshold: Float = 0.05)` | Cached DualSense/controller light bar update (auto-resets on reconnect). |
| `monitor.playKick(intensity: 0.25, sharpness: 0.8)` | Short transient haptic kick. |
| `monitor.playRumble(impactIntensity:impactSharpness:continuousIntensity:continuousSharpness:duration:decayTail:)` | Impact transient + continuous buzz (optional 4-point fade-out curve when `decayTail: true`). |
| `BBCControllerSession(monitor:allowedModes:defaults:defaultsKey:repeatInterval:toastDuration:selectsControllerOnConnect:)` | Defaults: `allowedModes: [.keys, .joystick]`, `defaults: .standard`, `defaultsKey: "controlMode"`, `repeatInterval: 90.0`, `toastDuration: 4.5`, `selectsControllerOnConnect: false`. Set that to `true` in games with no F8 choice: `tick` then changes to `.joystick` whenever a controller connects, so the game needs no check of its own. |
| `session.mode` / `preferredJoystick` / `pauseBanner` | Live mode, persisted joystick intent, and pause overlay banner state. |
| `session.isMouseActive` / `isJoystickActive` | Convenience booleans for enabling devices. |
| `session.canToggleF8` / `f8IsHighlighted` | `canToggleF8` is `true` if `.mouse` is allowed or a controller is connected; `f8IsHighlighted` is `mode == .joystick`. |
| `session.showLowBatteryBanner` / `lowBatteryToastPercent` | Non-blocking toast state (auto-expires after `toastDuration`, clears immediately on charge). |
| `session.cycleMode()` | Cycles `allowedModes`, skipping `.joystick` when disconnected; saves to `UserDefaults`; checks battery on entering `.joystick`. |
| `session.selectMode(_:)` | Explicit switch guarded by `allowedModes` and `hasController`. |
| `session.tick(dt:isPlaying:isPaused:allowBatteryPopup:) -> BBCControllerTickResult` | Call once per frame. Auto-pauses on disconnect (without wiping `UserDefaults`), auto-restores `.joystick` on reconnect, and triggers 90 s low-battery reminders. |
| `session.clearPauseBanner()` | Call on every explicit Start, Resume, or End Game transition. |
| `session.statusText(showNoController: Bool) -> String` | For roomy status lines (`F6` Controls / `PAUSED`): `"JOYSTICK (80%)"`, `"JOYSTICK (CHARGING 80%)"`, or `"KEYS (NO CONTROLLER)"`. **Never put battery % on the `F8` key itself** — always use `session.mode.title` on `F8`. |

### `BBCFrame`

| Symbol | Notes |
|---|---|
| `BBCRGBA` / `bbcLinearColor(_:_:_:_:intensity:)` | Premultiplied linear RGBA helper matching Metal `SpriteBatch`. |
| `protocol BBCFrameDrawer` | Implement `bbcRect(x:y:w:h:color:)` and `bbcCenteredText(_:x:y:size:color:)` once on `SpriteBatch`. |
| `FrameLayout` | `logical` (`1024×832`), `pictureSize` (`1024×768`), `stripHeight` (`64`), `fit(_:)`, `picturePixels(viewSize:targetWidth:targetHeight:)`. |
| `StripKey` | `label`, `title`, `status`, `state` (`.normal` / `.on` / `.dim`), `unused(_:)`, `endGame(isActiveGame:state:)`. |
| `KeyStrip` | `fKeyCodes`, `buttonRect(_:_:)`, `hit(_:_:)` (**0-based**, for hover), `fKeyNumber(at:in:)` (**1-based**, for `pressKey(_:)`), `draw(_:into:strip:hover:)`. |
| `BBCTitle` | 8×8 BBC MODE 2 `glyphs` (A–Z, 0–9, `-`, `+`), colours, `draw(_:into:cx:cy:width:maxPixel:rows:)`. |
| `TitlePanel` | Panels that keep title-page text readable over a moving scene. Styles: `.translucent` (Hi-Res), `.solid` (BBC display), `.standard(bbc:)` (picks between those two), `.bordered(_:fill:lineWidth:)`, `.ruled(top:bottom:fill:lineWidth:)`. Shapes: `line(into:cx:y:width:size:scale:style:)` behind one centred line of text, `rows(into:cx:first:last:width:scale:style:)` behind a short table, `bbcTitle(_:into:cx:cy:width:maxPixel:scale:style:)` behind a `BBCTitle` drawn with the same numbers, `box(into:x:y:w:h:scale:style:)` for the rest. Draw the panel first, then the text. |
| `StripPicture` / `StripLook` | The key strip as a `CGImage`, for games that do not draw with a `SpriteBatch` (Revs, Repton): `StripPicture().image(StripLook(keys:hover:), width:)`. Kept until the keys, hover or width change. |
| `TitlePage` / `InfoPage` / `PagePainter` | The standard title page and the pages behind the F keys, as words. For games drawn with Core Graphics: `PagePainter.draw(in:picture:flipped:hires:phosphor:) { p in p.draw(titlePage, logo:, bright:) }`, or `p.draw(infoPage)`. Metal games set out the same page with `TitlePanel`. |
| `TitleLogo` | The shaded Hi-Res lettering: `TitleLogo.image(_:width:height:style:)`, or `pixels(…)` for a texture atlas. `BBCTitle` is the Classic one. |
| `TitleBackdrop` / `TitleBlur` | The Hi-Res picture behind a title page, a little faded and a little out of focus. Core Graphics: `TitleBackdrop.picture { ctx in … }` or `soften(_:)`, then `fade`. Metal: keep one `TitleBlur(device:)`, call `encode(_:in:)` on the finished world before the lettering is drawn, then lay `linearFade` black over it. Already dark pictures take 0.7 of the fade. |
| `BBCOverlay` | `drawLowBatteryBanner(percent:time:picW:y:into:)` (1024×768) and `drawLowBatteryBanner(percent:time:viewWidth:viewHeight:into:)` (viewport-scaled HUD coordinates) — non-blocking banner below top score bar. |

### `BBCHighScores`

| Symbol | Notes |
|---|---|
| `BBCHighScoreRecord` | Protocol requiring `Codable`, `Equatable`, `Sendable`, and `var score: Int { get }`. |
| `BBCHighScoreEntry` | Default record (`name: String`, `score: Int`, `level: Int? = nil`). |
| `BBCHighScoreStore<Entry>` | `defaultURL(appFolder:filename:)`, `init(fileURL:maxEntries:defaultHighest:seed:prettyPrint:sort:)` (`fileURL: nil` for in-memory only), `highest`, `qualifies(_:)`, `insert(_:)`, `reload()`, `save()`, `sanitizeName(_:maxLength:fallback:uppercase:padToLength:)`. Atomic JSON persistence. |

### `BBCIconMask`

| Symbol | Notes |
|---|---|
| `canvasSize` / `standardInset` / `standardCornerRadius` / `standardRect` | `1024`, `100`, `185`, `(100, 100, 824, 824)` — unified macOS Dock silhouette across all Redbreva games. |
| `render(to:backgroundColor:rimColor:rimWidth:draw:)` | Draws shadowed squircle, clips to `standardRect`, invokes `draw(ctx, rect)`, optionally strokes subtle rim, writes `1024×1024` PNG. |
| `renderImage(_:to:cropInsetFraction:backgroundColor:rimColor:rimWidth:)` | Optional edge crop to strip legacy borders, aspect-fills into `standardRect`. |
| `loadImage(from:)` / `loadImage(at:)` | Convenience `CGImage` loaders. |

> **AppIcon Rule:** Rebuild `AppIcon.png` from **Hi-Res artwork** whenever available, and make it **fill the `BBCIconMask` squircle edge-to-edge (full-bleed)** — never float a small image or box inside a flat square (like the `v0.5` *Crazy Painter* placeholder). Keep icons free of text, logos, and thick outer border rings.

### `BBCAppShell`

| Symbol | Notes |
|---|---|
| `BBCWindowConfig` / `BBCAppShell.makeWindow(_:delegate:)` | Centered screen-fitted, aspect-locked `1024×832` window with `acceptsMouseMovedEvents = true`. |
| `BBCMenuConfig` / `BBCMenuItemSpec` / `BBCAppShell.installStandardMenu(_:)` | Installs standard `App`, `Game`, and `View` menus using closure handlers. |
| `BBCAppShell.handleStandardCLI(arguments:onIcon:onSnapshot:)` | Parses `--icon <png>` and `--snapshot <dir>`; returns `true` when handled. |

### Shared Tools (`Tools/`)

| Tool | Usage |
|---|---|
| `Tools/build_guide.py` | `python3 ~/Developer/BBCGameKit/Tools/build_guide.py docs/guide/` — unified WordCraft A4 PDF User Guide builder (accepts a directory or `*_UserGuide.md` file; renders nested `**bold `code`**` cleanly as bold monospace). |
| `Tools/UserGuide_Template.md` | Canonical 7-section Redbreva User Guide Markdown template (Hi-Res cover, Title Case headings, classic 8-bit comparison shot, player-facing only). |
| `Tools/reframe_icon.swift` | `swift ~/Developer/BBCGameKit/Tools/reframe_icon.swift <in.png> <out.png> [cropInsetFraction]` — reframes static PNG icons onto the standard shadowed macOS squircle. |

### Web Versions (`Web/`)

`Web/` holds what the browser versions of the games share: the page, the stand-ins for Apple's frameworks, the build script and the
test. It is not part of the Swift package. See [Web/README.md](Web/README.md).

### The Guide Shim

Per-game repositories keep a thin 11-line forwarding shim at `docs/guide/build_guide.py` so both `python3 docs/guide/build_guide.py` and `package_release.sh` delegate directly to `~/Developer/BBCGameKit/Tools/build_guide.py`:

```python
#!/usr/bin/env python3
"""Thin wrapper delegating User Guide PDF builds to ~/Developer/BBCGameKit/Tools/build_guide.py."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SHARED = os.path.expanduser("~/Developer/BBCGameKit/Tools/build_guide.py")
if not os.path.exists(SHARED):
    sys.exit(f"Missing shared guide builder at {SHARED} (clone Redbreva/BBCGameKit to ~/Developer/BBCGameKit).")
os.execv(sys.executable, [sys.executable, SHARED, HERE, *sys.argv[1:]])
```

---

## Copy-Paste Integration Recipes

### 1. Conform Metal `SpriteBatch` to `BBCFrameDrawer`

Inside `Batch.swift`:
```swift
import BBCFrame

extension SpriteBatch: BBCFrameDrawer {
    mutating func bbcRect(x: Float, y: Float, w: Float, h: Float, color: BBCRGBA) {
        rect(x: x, y: y, w: w, h: h, color: color)
    }

    mutating func bbcCenteredText(_ text: String, x: Float, y: Float, size: Float, color: BBCRGBA) {
        self.text(text, x: x, y: y, size: size, style: .mono, align: .center, color: color)
    }
}
```

### 2. Two-Mode Metal Game (`KEYS` / `JOYSTICK`)

```swift
import BBCController
import BBCFrame

// In GameScene:
let controllerSession = BBCControllerSession(
    monitor: input.controllerMonitor,
    allowedModes: [.keys, .joystick]
)

// In stripKeys():
let f8State: StripKey.State = (isTitle || isPaused) && controllerSession.canToggleF8
    ? (controllerSession.f8IsHighlighted ? .on : .normal)
    : .dim
// F8 always uses controllerSession.mode.title (never abbreviated battery %)
StripKey(label: "F8", title: "CONTROL", status: controllerSession.mode.title, state: f8State)
StripKey.endGame(isActiveGame: isPlaying || isPaused, state: f11State)

// In pressKey(8):
if game.phase == .title || game.phase == .paused {
    controllerSession.cycleMode()
}

// In update(dt:):
let ctrlTick = controllerSession.tick(
    dt: dt,
    isPlaying: game.phase == .playing,
    isPaused: game.phase == .paused,
    allowBatteryPopup: (game.phase == .playing || game.phase == .title)
)
if ctrlTick.shouldAutoPause {
    game.togglePause()
    input.clearFramePresses()
}

// In buildFrame(into:):
if controllerSession.showLowBatteryBanner {
    BBCOverlay.drawLowBatteryBanner(
        percent: controllerSession.lowBatteryToastPercent,
        time: animTime,
        into: &hud
    )
}
```

### 3. Three-Mode Metal Game (`KEYS` / `MOUSE` / `JOYSTICK`) + DualSense Triggers

Same as above, except:
- `allowedModes: [.keys, .mouse, .joystick]` (when no controller is attached, `cycleMode()` cleanly toggles `KEYS` ↔ `MOUSE`).
- Sync mouse/controller flags from `controllerSession.isMouseActive` and `controllerSession.isJoystickActive`.
- Access `input.controllerMonitor.controller?.extendedGamepad as? GCDualSenseGamepad` for adaptive triggers, and call `input.controllerMonitor.playRumble(..., duration: 0.70, decayTail: true)` for heavy crash rumbles.

### 4. SpriteKit / Non-Metal Games (`BBCController` Only)

Add only `.product(name: "BBCController", package: "BBCGameKit")` — no Metal or `BBCFrame` dependency required. Poll `controllerSession.tick(...)` inside `SKScene.update(_:)` and render `controllerSession.pauseBanner` / `controllerSession.showLowBatteryBanner` with `SKLabelNode` / `SKShapeNode`.

### 5. Clickable Strip Handler (`main.swift`)

```swift
override func mouseMoved(with event: NSEvent) {
    scene.stripHover = KeyStrip.hit(layout.strip, convert(event.locationInWindow, from: nil)) // 0-based
}

override func mouseDown(with event: NSEvent) {
    if let fKey = KeyStrip.fKeyNumber(at: convert(event.locationInWindow, from: nil), in: layout.strip) {
        scene.pressKey(fKey) // 1-based (1...12)
    }
}
```
Always set `window.acceptsMouseMovedEvents = true`.
