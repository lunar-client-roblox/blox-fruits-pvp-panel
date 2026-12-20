# Blox Fruits PvP Panel

Single-file Luau panel for Roblox executors: PvP aim tools, client-side lag reduction and an input macro recorder.

## Files

- `blox-fruits-pvp-panel.lua` — the whole script. One file, no dependencies to download.

## Tabs

- **PVP** — camera-lock aim, silent aim (ray spoof), ESP. Every feature row expands its own settings block (one open per tab).
- **FIX LAG** — low quality level, shadows/fog, strip particles/beams/trails, remove post fx, optional fps cap.
- **MACRO** — record keyboard/clicks/taps with timestamps, replay at 0.5x–4x, loop, floating trigger button with multi-tap position lock, save/load.

## Aim zone

Both aim modes use a centered screen zone:

- `zone shape`: `Circle` or `Box`
- `zone radius`: pixels from the screen center
- `aim part`: `Head`, `UpperTorso`, `Torso`, `HumanoidRootPart`
- `activation`: `Hold`, `Toggle`, `Always` (use `Always` on mobile since there is no hotkey)

## Silent aim

`silent aim` spoofs `Camera:ScreenPointToRay`, `Camera:ViewportPointToRay`, `mouse.Hit` and `mouse.UnitRay` via `hookmetamethod` / `getrawmetatable` / `newcclosure`. The settings note shows whether the hook was installed (`hook: true/false  mouse: true/false`).

It only affects game code that goes through those paths. Server-authoritative logic in Blox Fruits is not touched.

## Fix lag

All options are client-side visuals only:

- `low quality (Level01)` — `settings().Rendering.QualityLevel`
- `shadows off + fog 400` — `Lighting.GlobalShadows`, `Lighting.FogEnd`
- `strip particles / beams / trails` — disables `ParticleEmitter`, `Beam`, `Trail`, `Smoke`, `Fire`, `Sparkles` in `Workspace:GetDescendants()`; `rescan effects` re-runs the sweep
- `remove post fx` — disables `BlurEffect`, `BloomEffect`, `SunRaysEffect`, `DepthOfFieldEffect`
- `fps cap` — `setfpscap(value)` when the executor provides it

Turning an option off restores the stored original values.

## Macro + trigger button

- `record / stop` captures keyboard, mouse-button and touch events with timestamps relative to recording start.
- `play` replays through `VirtualInputManager:SendKeyEvent` / `SendMouseButtonEvent`.
- `speed` changes playback timing; `loop` + `loop delay` repeat the macro.
- The floating trigger button (`M`) can be dragged. Single tap runs the chosen action (`Play` or `Record`) after `tap window`. Tapping `tap count to lock` times quickly (2 or 3) locks/unlocks its position (`L`).
- Storage: `BloxFruitsPvP/macro.json` in the executor workspace (`save macro` / `load macro`).

Recorded touch taps replay as mouse clicks at the recorded coordinates; games that only accept native touch may ignore them. Macro recording captures discrete key/click/tap events, not drags or camera movement.

## Config

- `BloxFruitsPvP/config.json`, saved/loaded from the header buttons `save` / `load`.
- Header defaults to `Insert` to toggle the menu; the aim and silent aim keys default to `Q` and `E`.

## Executor requirements

Required:

- `gethui()` or `CoreGui` write access (falls back to `PlayerGui`)

Optional (feature-specific, reported via toast when missing):

- `hookmetamethod`, `getrawmetatable`, `setreadonly`, `getnamecallmethod`, `newcclosure` — silent aim
- `readfile`, `writefile`, `isfile`, `isfolder`, `makefolder` — config and macro persistence
- `settings()` — quality level
- `setfpscap()` — fps cap

## Status

Syntax checked with `luac -p` (Lua 5.1 parser). Not executed inside Roblox here, so nothing is claimed about live-game behavior, detection or anti-cheat compatibility. Use at your own risk.
