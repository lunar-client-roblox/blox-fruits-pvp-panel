# Blox Fruits PvP Panel

Single-file Luau panel for Roblox executors: PvP aim tools, client-side lag reduction, and a multi-slot macro recorder with multiple floating trigger buttons.

## Files

- `blox-fruits-pvp-panel.lua` — the whole script. One file, no dependencies to download.

## Tabs

- **PVP** — camera-lock aim, silent aim (ray / mouse / remote hooks), ESP. Every feature row expands its own settings block (one open per tab).
- **FIX LAG** — low quality level, shadows/fog/env scales, flat water, strip particles/beams/trails, remove post fx, part shadows, lights, decals, optional keep-stripping, optional fps cap.
- **MACRO** — 4 macro slots, keyboard/mouse/touch recording with timestamps, replay at 0.5x–4x with loop, up to 8 floating trigger buttons, per-trigger slot and position lock, save/load.

## Aim zone and camera lock

Both aim modes use a centered screen zone:

- `zone shape`: `Circle` or `Box`
- `zone radius`: pixels from the screen center
- `aim part`: `Head`, `UpperTorso`, `Torso`, `HumanoidRootPart`
- `activation`: `Always` (default, no key needed — use this on mobile), `Hold`, `Toggle`

Camera lock runs on `RunService:BindToRenderStep` at `Enum.RenderPriority.Last` (after the default camera update), so the game camera cannot overwrite it in the same frame. It interpolates `Camera.CFrame` toward the target with a frame-rate independent alpha.

## Silent aim

`silent aim` installs hooks with `hookmetamethod` / `getrawmetatable` / `newcclosure`:

- `Camera:ScreenPointToRay` and `Camera:ViewportPointToRay`
- `Workspace:FindPartOnRay`, `FindPartOnRayWithIgnoreList`, `FindPartOnRayWithWhitelist` (`ray hooks`)
- `mouse.Hit` and `mouse.UnitRay` (`mouse.Hit / UnitRay spoof`)
- `remote aim` (experimental, off by default): rewrites every `Vector3` argument with magnitude >= 2 in `FireServer` calls while silent aim is active. Can break unrelated remotes.

The settings note shows `hook: true/false  mouse: true/false`. Enabling silent aim shows a toast with the hook result.

Silent aim only affects game code that goes through those paths. Server-authoritative checks in Blox Fruits are not touched.

## Fix lag

All options are client-side visuals only and restore stored originals when turned off:

- `low quality (Level01)` — `settings().Rendering.QualityLevel`
- `shadows off + fog 400 + env 0` — `Lighting.GlobalShadows`, `FogEnd`, `EnvironmentDiffuseScale`, `EnvironmentSpecularScale`
- `flat water (Terrain waves off)` — `WaterWaveSize`, `WaterWaveSpeed`, `WaterReflectance`, `WaterTransparency`
- `no part shadows (CastShadow off)` — workspace part sweep
- `turn off all lights` — `Light.Enabled = false`
- `hide decals + textures` — `Transparency = 1`
- `keep stripping new objects` — `Workspace.DescendantAdded` watcher (new objects are not stored for restore)
- `strip particles / beams / trails` — disables `ParticleEmitter`, `Beam`, `Trail`, `Smoke`, `Fire`, `Sparkles` in `Workspace:GetDescendants()`
- `remove post fx` — disables `BlurEffect`, `BloomEffect`, `SunRaysEffect`, `DepthOfFieldEffect`, `Clouds` and sets `Atmosphere.Density = 0`
- `fps cap` — `setfpscap(value)` when the executor provides it

`rescan effects` repeats the effect sweep. The sweeps are heavy; apply them once when needed.

## Macro slots and trigger buttons

- 4 macro slots. The `slot` row selects the active slot; `speed`, `loop`, `loop delay`, recording and playback operate on the selected slot, and the controls refresh when you change slots.
- `record / stop` captures keyboard, mouse-button and touch events with timestamps relative to start. Touches/clicks over the panel, the icon and the trigger buttons are ignored.
- `play slot` replays through executor `keypress`/`keyrelease` (falling back to `VirtualInputManager:SendKeyEvent`), `VirtualInputManager:SendTouchEvent` for touch (falling back to mouse clicks), and `VirtualInputManager:SendMouseMoveEvent` + `SendMouseButtonEvent` for mouse.
- Trigger buttons: `add trigger for selected slot` adds a floating `M<slot>` button (max 8). Each trigger has its own slot; the trigger list in the MACRO tab changes its slot or removes it.
- Drag a trigger to move it. Tap once to run the chosen `single tap action` (`Play` or `Record`) after `tap window`. Tap `tap count to lock` times quickly (2 or 3) to lock/unlock the position; a locked trigger shows `L<slot>`. While recording its slot it shows `REC`.
- Storage: `BloxFruitsPvP/macro.json` for slots; `save slots + settings` / `load slots`.

Recorded touch taps replay as `SendTouchEvent`; if the executor blocks it they fall back to mouse clicks at the recorded coordinates. Key/click/touch injection still depends on what the executor allows (`VirtualInputManager` methods are `RobloxScriptSecurity`). Recording captures discrete key/click/tap events, not drags or camera movement.

## Config

- `BloxFruitsPvP/config.json`, saved/loaded from the header buttons `save` / `load`.
- Defaults: menu key `Insert`; aim mode `Always`; silent aim mode `Always`; trigger tap count `2`, tap window `0.25 s`.

## Executor requirements

Required:

- `gethui()` or `CoreGui` write access (falls back to `PlayerGui`)

Optional (feature-specific, reported via toast when missing):

- `hookmetamethod`, `getrawmetatable`, `setreadonly`, `getnamecallmethod`, `newcclosure` — silent aim
- `readfile`, `writefile`, `isfile`, `isfolder`, `makefolder` — config and macro persistence
- `settings()` — quality level
- `setfpscap()` — fps cap
- `VirtualInputManager` injection / `keypress` / `keyrelease` / `mousemoveabs` / `mouse1press` / `mouse1release` — macro playback

## Status

- Syntax checked with `luac -p` (Lua 5.1 parser).
- Smoke-tested with a minimal LuaJIT Roblox API mock: panel boots, aim toggle runs a frame without errors, keyboard + touch macro records and replays through the expected `VirtualInputManager` calls, single/double taps lock and unlock trigger position, adding/removing triggers and changing slots work.
- Not executed inside real Roblox. Live-game behavior, silent aim coverage, detection and anti-cheat compatibility are not claimed. Use at your own risk.
