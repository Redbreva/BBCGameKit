---
title: <Title Case Game Name>
subtitle: macOS Native Edition — Version <X.Y>
cover: ../<best_hires_hero_screenshot.png>
cover_alt: <Game Name> Hi-Res Edition
palette: <DARK_HEX> <MID_HEX> <LIGHT_HEX>
---
Introduce **<Game Name>** in two or three warm, player-friendly sentences covering its 1980s heritage (year, original author/publisher, and core hook).

Explain what makes this macOS edition special: the modern **2027 Hi-Res** presentation with enhanced lighting and audio, an instant live toggle (**F12**) to the authentic **1983 BBC Micro** look and sound, and full support for keyboard and DualSense / Xbox game controllers.

# Background

A short paragraph or two about the original 1980s release and what this native macOS edition adds (Hi-Res artwork, stereo audio, controller support, and instant classic-mode switching). Keep the tone accessible for players — no compiler flags, Swift file names, or internal memory addresses.

# Gallery

| ![Hi-Res title screen](../00_title.png) | ![Hi-Res gameplay](../02_gameplay_hires.png) |
|---|---|
| ![Second Hi-Res highlight](../03_highlight_hires.png) | ![Authentic BBC Micro mode (F12)](../11_micro.png) |

# How to Play

Explain the objective, core loop, hazards, pickups, lives, and scoring clearly for a first-time player.

- **Goal:** <What the player is trying to achieve.>
- **Scoring:** <Key point values and bonus rules.>
- **Lives & Progression:** <Starting lives, extra-life thresholds, and how levels advance.>

# The Screen & Function Keys

The game runs in a fixed **4:3 picture (1024 × 768)** above a strip of twelve red BBC function keys, inside an aspect-locked window that scales cleanly in full screen.

- **Top bar:** your **SCORE** (left), the **HIGH** score (centre), and the current **LEVEL** / **WAVE** (right).
- **Bottom bar:** spare lives (left), player or progress indicator (centre), and bonus, timer, or fuel gauge (right).
- **Function-key strip:** press a function key or click it directly. Blue keys are active; dimmed keys are unavailable right now.

## Function Keys

| Key | What It Does |
|---|---|
| F1 | **PLAY** from the title screen; **RESUME** when paused |
| F2 | **PAUSE** and resume gameplay |
| F3 | **SOUND** effects on / off |
| F4 | **MUSIC** on / off |
| F5 | **HI-SCORES:** view the high-score table (title screen) |
| F6 | **CONTROLS:** view keyboard and controller bindings and battery level (title screen) |
| F7 | **BRIEFING:** rules, scoring, and enemies (title screen) |
| F8 | **CONTROL:** switch between **KEYS** and **JOYSTICK** (or **MOUSE** where supported) |
| F9 | <Game-specific option, or Unused> |
| F10 | **FULLSCRN:** toggle full screen |
| F11 | **END GAME / TITLE:** end the current run and return to the title screen |
| F12 | **HI-RES:** switch live between **2027 Hi-Res** and **1983 BBC Micro** modes |

# Controls & Game Controllers

The keyboard always works. When a DualSense or Xbox controller is connected, press **F8** (on the title screen or while paused) to switch to **JOYSTICK** mode with haptic rumble and light-bar feedback. If a controller disconnects or its battery runs flat mid-game, the game **pauses automatically** — reconnect to resume straight back on controller, or keep playing on keyboard. A non-blocking low-battery banner also appears when controller charge drops to **20% or below**. You can also pause or end the current game from the **Game** menu in the macOS menu bar.

| Action | Keyboard | DualSense / Xbox (F8 JOYSTICK) |
|---|---|---|
| Start | Space, Return, or F1 | ✕ / A |
| Move | Arrow keys or W A S D | Left stick or D-pad |
| Fire / Action | Space, Z, J, or Ctrl | ✕ / A, R2 / RT, or R1 / RB |
| Pause / Resume | F2, Esc, or P | Options, Share, ✕ / A, or ○ / B |
| Back / Close Page | Esc or same F-key | ○ / B |
| Sound / Music | F3 · F4 | — |
| Display / Full Screen | F12 or G · F10 or ⌃⌘F | — |
| End Game | F11 | — |

# Display, Audio & Saves

- **Display Modes:** Press **F12** (or **⌘G**) at any time to switch between **2027 Hi-Res** and the authentic **1983 BBC Micro** picture. Press **F10** (or **⌃⌘F**) for full screen.
- **Audio:** Stereo sound effects (**F3**) and music (**F4**, where supported) adapt automatically to the selected display mode.
- **Saved Progress & High Scores:** Stored automatically in `~/Library/Application Support/<GameFolder>/highscores.json`.

# Credits

- **Original game:** *<Game Name>* (<Year>) by **<Author / Publisher>**.
- **Reference / Disassembly:** <Companion disassembly repo or acknowledgements, if applicable.>
- **macOS Edition:** Native Swift, AppKit, Metal / SpriteKit, AVFoundation, GameController, and CoreHaptics build with zero external runtime dependencies.

<!--
Redbreva User Guide Style Rules (enforced by Milestone 8):
1. Title Case for all H1/H2 headings and exact subtitle format: `macOS Native Edition — Version X.Y`.
2. Cover image (`cover:`) must always be a Hi-Res hero screenshot; include at least one authentic 1980s BBC Micro / Spectrum comparison shot inside `# Gallery`.
3. Canonical 7 H1 sections in order: Background, Gallery, How to Play, The Screen & Function Keys, Controls & Game Controllers, Display, Audio & Saves, Credits.
4. Player-facing only — NEVER include developer build commands, `swift test`, repo `Layout`, or git changelog history.
5. Keep tables concise (≤ 20 rows) so WordCraft never splits them across pages; never put battery % on the F8 key label.
6. Build with `python3 docs/guide/build_guide.py` (thin shim delegating to `~/Developer/BBCGameKit/Tools/build_guide.py`).
-->
