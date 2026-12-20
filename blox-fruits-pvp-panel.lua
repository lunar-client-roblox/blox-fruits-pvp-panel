--[[
    Blox Fruits - lean PvP / lag / macro panel
    Tabs: PVP | FIX LAG | MACRO
    Every feature row expands its own settings block (one open per tab).

    Executor needs: gethui() or CoreGui write access.
    Optional: hookmetamethod / getrawmetatable / newcclosure  -> silent aim ray spoof
              writefile / readfile / isfile / makefolder / isfolder -> config + macro storage
              setfpscap -> fps cap
    Optional services: VirtualInputManager for macro playback (always present in Roblox).

    Target: standard Roblox characters (Humanoid, HumanoidRootPart, Head).
    No offsets; everything reads live instances.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")
local VIM = game:GetService("VirtualInputManager")

local LP = Players.LocalPlayer
local Camera = Workspace.CurrentCamera

local DIR = "BloxFruitsPvP"
local CONFIG_FILE = DIR .. "/config.json"
local MACRO_FILE = DIR .. "/macro.json"

local DEFAULTS = {
    ui = { open = true, key = "Insert" },
    aim = {
        enabled = false, key = "Q", mode = "Always", part = "Head",
        zoneShape = "Circle", zone = 160, maxDistance = 260,
        smoothing = 16, prediction = false, speed = 300,
        teamCheck = true, friendCheck = false, wallCheck = false,
    },
    silent = {
        enabled = false, key = "E", mode = "Always", part = "Head",
        zoneShape = "Circle", zone = 160, maxDistance = 300,
        teamCheck = true, wallCheck = false,
        prediction = true, predictStrength = 0.12,
        remoteHook = false, rayHook = true, mouseHook = true,
    },
    esp = {
        enabled = true, box = true, name = true, health = true,
        distance = true, tracer = false, highlight = true,
        throughWalls = true, maxDistance = 450, teamCheck = true,
    },
    lag = {
        quality = false, effects = false, postfx = false,
        shadows = false, fpsCap = 0,
        terrain = false, partShadows = false, lights = false,
        decals = false, keepStrip = false,
    },
    macro = {
        slot = 1,
        tapCount = 2, tapWindow = 0.25, tapAction = "Play",
        triggers = {
            { x = 20, y = 300, slot = 1, visible = true, locked = false },
        },
    },
    bug = {
        enabled = true,
        triggerVisible = true,
        triggerLocked = false,
        triggerX = 84, triggerY = 300,
        tapCount = 2, tapWindow = 0.25,
        inputMode = "Auto",
        skillKey = "Z",
        switchKey = "Two",
        holdMs = 140,
        switchTiming = "End",
        switchHoldMs = 70,
        swipeX = 140,
        swipeY = -140,
        swipeMs = 260,
        lookup = true,
        lookupPx = 180,
        cooldownMs = 600,
        autoShiftlock = false,
        shiftKey = "LeftShift",
        zBtnX = 0, zBtnY = 0,
        switchBtnX = 0, switchBtnY = 0,
        swipeStartX = 0.72, swipeStartY = 0.62,
    },
}

local function deepCopy(t)
    local o = {}
    for k, v in pairs(t) do
        o[k] = type(v) == "table" and deepCopy(v) or v
    end
    return o
end

local function mergeDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then
                dst[k] = {}
            end
            mergeDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

local Config = deepCopy(DEFAULTS)

local Theme = {
    bg = Color3.fromRGB(13, 14, 18),
    panel = Color3.fromRGB(21, 23, 29),
    panelAlt = Color3.fromRGB(29, 32, 40),
    stroke = Color3.fromRGB(45, 49, 60),
    text = Color3.fromRGB(232, 235, 242),
    dim = Color3.fromRGB(136, 142, 156),
    accent = Color3.fromRGB(198, 40, 60),
    good = Color3.fromRGB(70, 200, 130),
}

local function inst(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props or {}) do
        o[k] = v
    end
    if parent then
        o.Parent = parent
    end
    return o
end

local function corner(o, r)
    return inst("UICorner", { CornerRadius = UDim.new(0, r or 6) }, o)
end

local function stroke(o, color, thickness)
    return inst("UIStroke", {
        Color = color or Theme.stroke,
        Thickness = thickness or 1,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, o)
end

local function keyFromName(name)
    if type(name) ~= "string" then
        return nil
    end
    local ok, k = pcall(function()
        return Enum.KeyCode[name]
    end)
    return ok and k or nil
end

-- control builders -----------------------------------------------------

local orderCounters = setmetatable({}, { __mode = "k" })

local function nextOrder(container)
    orderCounters[container] = (orderCounters[container] or 0) + 1
    return orderCounters[container]
end

local uiRefreshers = {}

local function refreshUi()
    for _, fn in ipairs(uiRefreshers) do
        pcall(fn)
    end
end

local function label(parentObj, text, props)
    local base = {
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        TextSize = 13,
        TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = text,
    }
    for k, v in pairs(props or {}) do
        base[k] = v
    end
    return inst("TextLabel", base, parentObj)
end

local function mkRow(parentObj, h)
    return inst("Frame", {
        Size = UDim2.new(1, 0, 0, h or 28),
        BackgroundTransparency = 1,
        LayoutOrder = nextOrder(parentObj),
    }, parentObj)
end

local function toggleRow(parentObj, text, get, set)
    local r = mkRow(parentObj, 28)
    label(r, text, { Size = UDim2.new(1, -52, 1, 0), TextSize = 12 })
    local sw = inst("Frame", {
        Size = UDim2.fromOffset(36, 18),
        Position = UDim2.new(1, -36, 0.5, -9),
        BackgroundColor3 = Theme.panelAlt,
        BorderSizePixel = 0,
    }, r)
    corner(sw, 9)
    local knob = inst("Frame", {
        Size = UDim2.fromOffset(12, 12),
        Position = UDim2.new(0, 3, 0.5, -6),
        BackgroundColor3 = Theme.text,
        BorderSizePixel = 0,
    }, sw)
    corner(knob, 6)
    local btn = inst("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "" }, sw)
    local function render()
        local on = get() and true or false
        sw.BackgroundColor3 = on and Theme.accent or Theme.panelAlt
        knob.Position = on and UDim2.new(1, -15, 0.5, -6) or UDim2.new(0, 3, 0.5, -6)
    end
    btn.MouseButton1Click:Connect(function()
        set(not get())
        render()
    end)
    table.insert(uiRefreshers, render)
    render()
    return r
end

local function cycleRow(parentObj, text, get, set, options)
    local r = mkRow(parentObj, 28)
    label(r, text, { Size = UDim2.new(1, -112, 1, 0), TextSize = 12 })
    local btn = inst("TextButton", {
        Size = UDim2.fromOffset(104, 22),
        Position = UDim2.new(1, -104, 0.5, -11),
        BackgroundColor3 = Theme.panelAlt,
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextColor3 = Theme.text,
        Text = tostring(get()),
        AutoButtonColor = false,
    }, r)
    corner(btn, 5)
    local function render()
        btn.Text = tostring(get())
    end
    btn.MouseButton1Click:Connect(function()
        local idx = table.find(options, get()) or 0
        local nxt = options[(idx % #options) + 1]
        set(nxt)
        render()
    end)
    table.insert(uiRefreshers, render)
    return r
end

local pendingKeybind = nil

local function keybindRow(parentObj, text, get, set)
    local r = mkRow(parentObj, 28)
    label(r, text, { Size = UDim2.new(1, -112, 1, 0), TextSize = 12 })
    local btn = inst("TextButton", {
        Size = UDim2.fromOffset(104, 22),
        Position = UDim2.new(1, -104, 0.5, -11),
        BackgroundColor3 = Theme.panelAlt,
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextColor3 = Theme.text,
        Text = tostring(get()),
        AutoButtonColor = false,
    }, r)
    corner(btn, 5)
    btn.MouseButton1Click:Connect(function()
        if pendingKeybind and pendingKeybind.btn then
            pendingKeybind.btn.Text = tostring(pendingKeybind.get())
        end
        pendingKeybind = { btn = btn, get = get, set = set }
        btn.Text = "press key"
    end)
    table.insert(uiRefreshers, function()
        if not (pendingKeybind and pendingKeybind.btn == btn) then
            btn.Text = tostring(get())
        end
    end)
    return r
end

local function sliderRow(parentObj, text, get, set, min, max, step, fmt)
    local r = mkRow(parentObj, 38)
    label(r, text, { Size = UDim2.new(1, -72, 0, 17), TextSize = 11 })
    local valueLabel = inst("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.fromOffset(66, 17),
        Position = UDim2.new(1, -66, 0, 0),
        Font = Enum.Font.Code,
        TextSize = 11,
        TextColor3 = Theme.dim,
        TextXAlignment = Enum.TextXAlignment.Right,
        Text = "",
    }, r)
    local track = inst("Frame", {
        Size = UDim2.new(1, -8, 0, 4),
        Position = UDim2.new(0, 4, 0, 28),
        BackgroundColor3 = Theme.panelAlt,
        BorderSizePixel = 0,
    }, r)
    corner(track, 2)
    local fill = inst("Frame", {
        Size = UDim2.fromScale(0, 1), BackgroundColor3 = Theme.accent, BorderSizePixel = 0,
    }, track)
    corner(fill, 2)
    local knob = inst("Frame", {
        Size = UDim2.fromOffset(10, 10), AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0), BackgroundColor3 = Theme.text, BorderSizePixel = 0,
    }, track)
    corner(knob, 5)
    local hit = inst("TextButton", {
        Size = UDim2.new(1, 0, 0, 18), Position = UDim2.new(0, 0, 0.5, -9),
        BackgroundTransparency = 1, Text = "",
    }, track)

    local function render(v)
        local frac = (v - min) / math.max(max - min, 1e-6)
        fill.Size = UDim2.fromScale(frac, 1)
        knob.Position = UDim2.new(frac, 0, 0.5, 0)
        valueLabel.Text = string.format(fmt or "%d", v)
    end
    local function applyFromX(x)
        local width = math.max(track.AbsoluteSize.X, 1)
        local frac = math.clamp((x - track.AbsolutePosition.X) / width, 0, 1)
        local raw = min + (max - min) * frac
        local snapped = min + math.floor((raw - min) / step + 0.5) * step
        snapped = math.clamp(snapped, min, max)
        set(snapped)
        render(snapped)
    end
    local dragging = false
    hit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            applyFromX(input.Position.X)
        end
    end)
    UIS.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch) then
            applyFromX(input.Position.X)
        end
    end)
    UIS.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)
    table.insert(uiRefreshers, function()
        render(get())
    end)
    render(get())
    return r
end

local function buttonRow(parentObj, text, fn)
    local r = mkRow(parentObj, 28)
    local b = inst("TextButton", {
        Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = Theme.panelAlt,
        Font = Enum.Font.Gotham,
        TextSize = 12,
        TextColor3 = Theme.text,
        Text = text,
        AutoButtonColor = false,
    }, r)
    corner(b, 6)
    b.MouseButton1Click:Connect(fn)
    return r
end

local function noteRow(parentObj, text)
    local r = mkRow(parentObj, 16)
    label(r, text, { Size = UDim2.fromScale(1, 1), TextSize = 10, TextColor3 = Theme.dim, TextWrapped = true })
    return r
end

local aimState = { hold = false, toggled = false, current = nil, warned = false, lastAttack = 0 }
local silentState = { hold = false, toggled = false, targetPos = nil, target = nil }
local espEntries = {}
local SLOT_COUNT = 4
local macro = {
    slots = {},
    recording = nil,
    recStart = 0,
    newEvents = {},
    playing = {},
}
for i = 1, SLOT_COUNT do
    macro.slots[i] = { events = {}, speed = 1, loop = false, loopDelay = 0.1 }
end
local isOverOwnGui = function()
    return false
end
local rebuildTriggers
local refreshTriggers
local refreshTriggerRows
local addTrigger

-- gui root -------------------------------------------------------------

local function getGuiParent()
    local ok, holder = pcall(function()
        if type(gethui) == "function" then
            return gethui()
        end
        return game:GetService("CoreGui")
    end)
    if ok and holder then
        return holder
    end
    return LP:WaitForChild("PlayerGui")
end

local parent = getGuiParent()
local existing
pcall(function()
    existing = parent:FindFirstChild("BloxFruitsPvP")
end)
if existing then
    existing:Destroy()
end

local screenProps = {
    Name = "BloxFruitsPvP",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 9999,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}

local screen
local okScreen = pcall(function()
    screen = inst("ScreenGui", screenProps, parent)
end)
if not okScreen or not screen then
    screen = inst("ScreenGui", screenProps, LP:WaitForChild("PlayerGui"))
end

-- toasts ---------------------------------------------------------------

local toasts = {}

local function notify(text)
    local t = inst("TextLabel", {
        AnchorPoint = Vector2.new(0.5, 1),
        Position = UDim2.new(0.5, 0, 0.9, 0),
        Size = UDim2.fromOffset(340, 24),
        BackgroundColor3 = Theme.panel,
        BackgroundTransparency = 1,
        TextTransparency = 1,
        TextColor3 = Theme.text,
        Font = Enum.Font.Gotham,
        TextSize = 12,
        Text = text,
        ZIndex = 90,
    }, screen)
    corner(t, 6)
    table.insert(toasts, t)
    for i, v in ipairs(toasts) do
        v.Position = UDim2.new(0.5, 0, 0.9, -(i - 1) * 30)
    end
    TweenService:Create(t, TweenInfo.new(0.15), {
        BackgroundTransparency = 0.1,
        TextTransparency = 0,
    }):Play()
    task.delay(2.2, function()
        local tw = TweenService:Create(t, TweenInfo.new(0.2), {
            BackgroundTransparency = 1,
            TextTransparency = 1,
        })
        tw:Play()
        tw.Completed:Wait()
        for i, v in ipairs(toasts) do
            if v == t then
                table.remove(toasts, i)
                break
            end
        end
        t:Destroy()
    end)
end

-- lag engine -----------------------------------------------------------

local lagStores = { quality = {}, effects = {}, postfx = {}, shadows = {}, terrain = {}, partShadows = {}, lights = {}, decals = {} }

local function remember(bucket, obj, prop)
    local ok, old = pcall(function()
        return obj[prop]
    end)
    if ok then
        table.insert(bucket, { obj = obj, prop = prop, value = old })
    end
end

local function restoreBucket(bucket)
    for i = #bucket, 1, -1 do
        local e = bucket[i]
        pcall(function()
            e.obj[e.prop] = e.value
        end)
        bucket[i] = nil
    end
end

local EFFECT_CLASSES = {
    ParticleEmitter = true,
    Beam = true,
    Trail = true,
    Smoke = true,
    Fire = true,
    Sparkles = true,
}

local function setQuality(on)
    if on then
        if type(settings) ~= "function" then
            notify("executor has no settings()")
            return false
        end
        local ok = pcall(function()
            local r = settings().Rendering
            remember(lagStores.quality, r, "QualityLevel")
            r.QualityLevel = Enum.QualityLevel.Level01
        end)
        if not ok then
            notify("quality change blocked")
        end
        return ok
    end
    restoreBucket(lagStores.quality)
    return true
end

local function setEffects(on)
    if on then
        if #lagStores.effects > 0 then
            return true
        end
        local count = 0
        for _, d in ipairs(Workspace:GetDescendants()) do
            if EFFECT_CLASSES[d.ClassName] then
                local ok, enabled = pcall(function()
                    return d.Enabled
                end)
                if ok and enabled then
                    remember(lagStores.effects, d, "Enabled")
                    pcall(function()
                        d.Enabled = false
                    end)
                    count = count + 1
                end
            end
        end
        notify("effects stripped: " .. count)
        return true
    end
    restoreBucket(lagStores.effects)
    return true
end

local function setPostFX(on)
    if on then
        for _, child in ipairs(Lighting:GetChildren()) do
            if child:IsA("BlurEffect")
                or child:IsA("BloomEffect")
                or child:IsA("SunRaysEffect")
                or child:IsA("DepthOfFieldEffect")
                or child:IsA("Clouds") then
                remember(lagStores.postfx, child, "Enabled")
                pcall(function()
                    child.Enabled = false
                end)
            elseif child:IsA("Atmosphere") then
                remember(lagStores.postfx, child, "Density")
                pcall(function()
                    child.Density = 0
                end)
            end
        end
        return true
    end
    restoreBucket(lagStores.postfx)
    return true
end

local function setShadows(on)
    if on then
        remember(lagStores.shadows, Lighting, "GlobalShadows")
        remember(lagStores.shadows, Lighting, "FogEnd")
        remember(lagStores.shadows, Lighting, "EnvironmentDiffuseScale")
        remember(lagStores.shadows, Lighting, "EnvironmentSpecularScale")
        pcall(function()
            Lighting.GlobalShadows = false
            Lighting.FogEnd = 400
            Lighting.EnvironmentDiffuseScale = 0
            Lighting.EnvironmentSpecularScale = 0
        end)
        return true
    end
    restoreBucket(lagStores.shadows)
    return true
end

local function applyFpsCap()
    if type(setfpscap) ~= "function" then
        notify("executor has no setfpscap")
        return false
    end
    local cap = Config.lag.fpsCap
    if cap <= 0 then
        pcall(setfpscap, 9999)
    else
        pcall(setfpscap, cap)
    end
    return true
end

local function setTerrain(on)
    local terrain = Workspace:FindFirstChildOfClass("Terrain")
    if not terrain then
        return false
    end
    if on then
        if #lagStores.terrain > 0 then
            return true
        end
        for _, prop in ipairs({ "WaterWaveSize", "WaterWaveSpeed", "WaterReflectance", "WaterTransparency" }) do
            remember(lagStores.terrain, terrain, prop)
        end
        pcall(function()
            terrain.WaterWaveSize = 0
            terrain.WaterWaveSpeed = 0
            terrain.WaterReflectance = 0
            terrain.WaterTransparency = 1
        end)
        return true
    end
    restoreBucket(lagStores.terrain)
    return true
end

local function setPartShadows(on)
    if on then
        if #lagStores.partShadows > 0 then
            return true
        end
        local count = 0
        for _, d in ipairs(Workspace:GetDescendants()) do
            if d:IsA("BasePart") then
                local ok, cs = pcall(function()
                    return d.CastShadow
                end)
                if ok and cs then
                    remember(lagStores.partShadows, d, "CastShadow")
                    pcall(function()
                        d.CastShadow = false
                    end)
                    count = count + 1
                end
            end
        end
        notify("part shadows off: " .. count)
        return true
    end
    restoreBucket(lagStores.partShadows)
    return true
end

local function setLights(on)
    if on then
        if #lagStores.lights > 0 then
            return true
        end
        local count = 0
        for _, d in ipairs(Workspace:GetDescendants()) do
            if d:IsA("Light") then
                local ok, en = pcall(function()
                    return d.Enabled
                end)
                if ok and en then
                    remember(lagStores.lights, d, "Enabled")
                    pcall(function()
                        d.Enabled = false
                    end)
                    count = count + 1
                end
            end
        end
        notify("lights off: " .. count)
        return true
    end
    restoreBucket(lagStores.lights)
    return true
end

local function setDecals(on)
    if on then
        if #lagStores.decals > 0 then
            return true
        end
        local count = 0
        for _, d in ipairs(Workspace:GetDescendants()) do
            if d:IsA("Decal") or d:IsA("Texture") then
                local ok, tr = pcall(function()
                    return d.Transparency
                end)
                if ok and tr < 1 then
                    remember(lagStores.decals, d, "Transparency")
                    pcall(function()
                        d.Transparency = 1
                    end)
                    count = count + 1
                end
            end
        end
        notify("decals hidden: " .. count)
        return true
    end
    restoreBucket(lagStores.decals)
    return true
end

-- macro engine ---------------------------------------------------------

local function activeSlotIndex()
    local n = math.floor(tonumber(Config.macro.slot) or 1)
    return math.clamp(n, 1, SLOT_COUNT)
end

local function activeSlot()
    return macro.slots[activeSlotIndex()]
end

local function slotEventCount()
    local n = 0
    for i = 1, SLOT_COUNT do
        n = n + #macro.slots[i].events
    end
    return n
end

local function recordStart(slotIndex)
    if macro.recording then
        return
    end
    local idx = math.clamp(math.floor(tonumber(slotIndex) or activeSlotIndex()), 1, SLOT_COUNT)
    macro.recording = idx
    macro.recStart = os.clock()
    macro.newEvents = {}
    notify("recording -> slot " .. idx)
    if refreshTriggers then
        refreshTriggers()
    end
end

local function recordStop()
    if not macro.recording then
        return
    end
    local idx = macro.recording
    macro.slots[idx].events = macro.newEvents
    macro.newEvents = {}
    macro.recording = nil
    notify("slot " .. idx .. ": " .. #macro.slots[idx].events .. " events")
    if refreshTriggers then
        refreshTriggers()
    end
end

local function recordEvent(input, down)
    if not macro.recording then
        return
    end
    if UIS:GetFocusedTextBox() then
        return
    end
    local t = os.clock() - macro.recStart
    local ut = input.UserInputType
    if ut == Enum.UserInputType.Keyboard then
        table.insert(macro.newEvents, { t = t, down = down, kind = "Key", code = input.KeyCode.Name })
    elseif ut == Enum.UserInputType.Touch then
        if isOverOwnGui(input.Position) then
            return
        end
        table.insert(macro.newEvents, {
            t = t, down = down, kind = "Touch", x = input.Position.X, y = input.Position.Y,
        })
    elseif ut == Enum.UserInputType.MouseButton1 then
        if isOverOwnGui(input.Position) then
            return
        end
        table.insert(macro.newEvents, {
            t = t, down = down, kind = "Mouse", x = input.Position.X, y = input.Position.Y,
        })
    end
end

local function sendKey(down, code)
    local kc = keyFromName(code)
    if not kc then
        return
    end
    if down and type(keypress) == "function" then
        if pcall(keypress, kc) then
            return
        end
    end
    if not down and type(keyrelease) == "function" then
        if pcall(keyrelease, kc) then
            return
        end
    end
    pcall(function()
        VIM:SendKeyEvent(down, kc, false, game)
    end)
end

local function sendMouse(down, x, y)
    local ix, iy = math.floor(x + 0.5), math.floor(y + 0.5)
    local moved = pcall(function()
        VIM:SendMouseMoveEvent(x, y, game)
    end)
    if not moved then
        if type(mousemoveabs) == "function" then
            pcall(mousemoveabs, x, y)
        elseif type(mousemoverel) == "function" then
            pcall(mousemoverel, 0, 0)
        end
    end
    local pressed = pcall(function()
        -- (x, y, mouseButton, isDown, layerCollector, repeatCount)
        VIM:SendMouseButtonEvent(ix, iy, 0, down, game, 1)
    end)
    if not pressed then
        if down and type(mouse1press) == "function" then
            pcall(mouse1press)
        elseif not down and type(mouse1release) == "function" then
            pcall(mouse1release)
        end
    end
end

local function sendTouch(down, x, y)
    -- SendTouchEvent(touchId, state, x, y); state 0 = Begin, 2 = End
    local state = down and 0 or 2
    local ok = pcall(function()
        VIM:SendTouchEvent(1, state, x, y)
    end)
    if not ok then
        -- executor blocks VIM touch; best effort fallback to a mouse click
        sendMouse(down, x, y)
    end
end

local function fireEvent(e)
    if e.kind == "Key" then
        sendKey(e.down, e.code)
    elseif e.kind == "Touch" then
        sendTouch(e.down, e.x, e.y)
    else
        sendMouse(e.down, e.x, e.y)
    end
end

local function playSlot(idx)
    idx = math.clamp(math.floor(tonumber(idx) or activeSlotIndex()), 1, SLOT_COUNT)
    local slot = macro.slots[idx]
    if macro.playing[idx] or #slot.events == 0 then
        return false
    end
    macro.playing[idx] = true
    task.spawn(function()
        repeat
            local t0 = os.clock()
            local i = 1
            while i <= #slot.events and macro.playing[idx] do
                local e = slot.events[i]
                local due = e.t / math.max(slot.speed, 0.1)
                local now = os.clock() - t0
                if due > now then
                    task.wait(due - now)
                end
                if not macro.playing[idx] then
                    break
                end
                fireEvent(e)
                i = i + 1
            end
            if slot.loop and macro.playing[idx] then
                task.wait(math.max(slot.loopDelay, 0))
            end
        until not slot.loop or not macro.playing[idx]
        macro.playing[idx] = false
    end)
    return true
end

local function playActive()
    return playSlot(activeSlotIndex())
end

local function stopAllMacros()
    for i = 1, SLOT_COUNT do
        macro.playing[i] = false
    end
end

local function saveMacro()
    if type(writefile) ~= "function" then
        notify("executor has no writefile")
        return
    end
    local payload = { slots = {} }
    for i = 1, SLOT_COUNT do
        local s2 = macro.slots[i]
        payload.slots[i] = {
            events = s2.events, speed = s2.speed, loop = s2.loop, loopDelay = s2.loopDelay,
        }
    end
    local ok = pcall(function()
        if type(makefolder) == "function" and type(isfolder) == "function" and not isfolder(DIR) then
            makefolder(DIR)
        end
        writefile(MACRO_FILE, HttpService:JSONEncode(payload))
    end)
    notify(ok and "macro slots saved" or "macro save failed")
end

local function loadMacro()
    if type(readfile) ~= "function" or type(isfile) ~= "function" then
        notify("executor has no readfile")
        return
    end
    if not isfile(MACRO_FILE) then
        notify("no macro file")
        return
    end
    local ok, raw = pcall(readfile, MACRO_FILE)
    if not ok or type(raw) ~= "string" then
        notify("macro read failed")
        return
    end
    local okDecode, decoded = pcall(function()
        return HttpService:JSONDecode(raw)
    end)
    if not okDecode or type(decoded) ~= "table" then
        notify("macro file malformed")
        return
    end
    if type(decoded.slots) == "table" then
        for i = 1, SLOT_COUNT do
            local src = decoded.slots[i]
            if type(src) == "table" then
                local dst = macro.slots[i]
                dst.events = type(src.events) == "table" and src.events or {}
                dst.speed = tonumber(src.speed) or 1
                dst.loop = src.loop == true
                dst.loopDelay = tonumber(src.loopDelay) or 0.1
            end
        end
    elseif type(decoded.events) == "table" then
        macro.slots[activeSlotIndex()].events = decoded.events
    end
    notify("macro slots loaded")
end

-- esp engine -----------------------------------------------------------

local function teamColor(plr)
    if plr.Team then
        return plr.Team.TeamColor.Color
    end
    return Theme.accent
end

local function espEntry(plr)
    local e = espEntries[plr]
    if e then
        return e
    end
    local box = inst("Frame", {
        BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false, ZIndex = 20,
    }, screen)
    local boxStroke = stroke(box, Theme.text, 1)
    local nameLabel = inst("TextLabel", {
        BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 14),
        Position = UDim2.new(0.5, 0, 0, -16), AnchorPoint = Vector2.new(0.5, 0),
        Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = Theme.text,
        TextStrokeTransparency = 0.5, Text = "", ZIndex = 21,
    }, box)
    local distLabel = inst("TextLabel", {
        BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 12),
        Position = UDim2.new(0.5, 0, 1, 3), AnchorPoint = Vector2.new(0.5, 0),
        Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = Theme.dim,
        TextStrokeTransparency = 0.5, Text = "", ZIndex = 21,
    }, box)
    local hbBg = inst("Frame", {
        Size = UDim2.new(0, 3, 1, 0), Position = UDim2.new(1, 5, 0, 0),
        BackgroundColor3 = Color3.fromRGB(40, 40, 46), BorderSizePixel = 0, ZIndex = 20,
    }, box)
    local hbFill = inst("Frame", {
        Size = UDim2.fromScale(1, 1), AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, 0, 1, 0), BackgroundColor3 = Theme.good,
        BorderSizePixel = 0, ZIndex = 21,
    }, hbBg)
    local tracer = inst("Frame", {
        Size = UDim2.new(0, 0, 0, 1), AnchorPoint = Vector2.new(0, 0.5),
        BackgroundColor3 = Theme.accent, BackgroundTransparency = 0.3,
        BorderSizePixel = 0, Visible = false, ZIndex = 19,
    }, screen)
    e = {
        box = box, boxStroke = boxStroke, nameLabel = nameLabel,
        distLabel = distLabel, hbBg = hbBg, hbFill = hbFill,
        tracer = tracer, highlight = nil,
    }
    espEntries[plr] = e
    return e
end

local function projectBox(char)
    local ok, cf, size = pcall(function()
        local c, s = char:GetBoundingBox()
        return c, s
    end)
    if not ok or not cf or not size then
        return nil
    end
    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    for sx = -1, 1, 2 do
        for sy = -1, 1, 2 do
            for sz = -1, 1, 2 do
                local world = cf * Vector3.new(
                    size.X * 0.5 * sx, size.Y * 0.5 * sy, size.Z * 0.5 * sz
                )
                local sp = Camera:WorldToViewportPoint(world)
                if sp.Z <= 0 then
                    return nil
                end
                minX = math.min(minX, sp.X)
                minY = math.min(minY, sp.Y)
                maxX = math.max(maxX, sp.X)
                maxY = math.max(maxY, sp.Y)
            end
        end
    end
    if maxX <= minX or maxY <= minY then
        return nil
    end
    return minX, minY, maxX, maxY
end

local function updateESP()
    local cfg = Config.esp
    local seen = {}
    if cfg.enabled then
        local camPos = Camera.CFrame.Position
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LP then
                local char = plr.Character
                local hum = char and char:FindFirstChildOfClass("Humanoid")
                local root = char and char:FindFirstChild("HumanoidRootPart")
                local show = hum ~= nil and root ~= nil and hum.Health > 0
                if show and cfg.teamCheck and plr.Team ~= nil and LP.Team ~= nil
                    and plr.Team == LP.Team then
                    show = false
                end
                local dist = 0
                if show then
                    dist = (root.Position - camPos).Magnitude
                    if dist > cfg.maxDistance then
                        show = false
                    end
                end
                if show then
                    local e = espEntry(plr)
                    seen[plr] = true
                    local minX, minY, maxX, maxY = projectBox(char)
                    if minX then
                        e.box.Position = UDim2.fromOffset(minX, minY)
                        e.box.Size = UDim2.fromOffset(maxX - minX, maxY - minY)
                        e.box.Visible = true
                        e.boxStroke.Enabled = cfg.box
                        e.boxStroke.Color = teamColor(plr)
                    else
                        e.box.Visible = false
                    end
                    e.nameLabel.Visible = cfg.name
                    e.nameLabel.Text = plr.DisplayName
                    e.distLabel.Visible = cfg.distance
                    e.distLabel.Text = string.format("%d m", math.floor(dist))
                    e.hbBg.Visible = cfg.health
                    local frac = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
                    e.hbFill.Size = UDim2.fromScale(1, frac)
                    e.hbFill.BackgroundColor3 = Theme.good:Lerp(Color3.fromRGB(205, 55, 55), 1 - frac)
                    if cfg.tracer then
                        local vp = Camera.ViewportSize
                        local origin = Vector2.new(math.max(vp.X, 1) * 0.5, math.max(vp.Y, 1))
                        local sp = Camera:WorldToViewportPoint(root.Position)
                        if sp.Z > 0 then
                            local delta = Vector2.new(sp.X, sp.Y) - origin
                            e.tracer.Position = UDim2.fromOffset(origin.X, origin.Y)
                            e.tracer.Size = UDim2.new(0, delta.Magnitude, 0, 1)
                            e.tracer.Rotation = math.deg(math.atan2(delta.Y, delta.X))
                            e.tracer.Visible = true
                        else
                            e.tracer.Visible = false
                        end
                    else
                        e.tracer.Visible = false
                    end
                    if cfg.highlight then
                        if not e.highlight or e.highlight.Parent ~= char then
                            if e.highlight then
                                e.highlight:Destroy()
                            end
                            e.highlight = inst("Highlight", {
                                FillColor = teamColor(plr), FillTransparency = 0.75,
                                OutlineColor = teamColor(plr), OutlineTransparency = 0.2,
                                DepthMode = cfg.throughWalls
                                    and Enum.HighlightDepthMode.AlwaysOnTop
                                    or Enum.HighlightDepthMode.Occluded,
                            }, char)
                        else
                            e.highlight.FillColor = teamColor(plr)
                            e.highlight.OutlineColor = teamColor(plr)
                            e.highlight.DepthMode = cfg.throughWalls
                                and Enum.HighlightDepthMode.AlwaysOnTop
                                or Enum.HighlightDepthMode.Occluded
                            e.highlight.Enabled = true
                        end
                    elseif e.highlight then
                        e.highlight.Enabled = false
                    end
                end
            end
        end
    end
    for plr, e in pairs(espEntries) do
        if not seen[plr] then
            e.box.Visible = false
            e.tracer.Visible = false
            if e.highlight then
                e.highlight.Enabled = false
            end
        end
    end
end

-- aim engine -----------------------------------------------------------

local friendCache = {}

local function isFriend(plr)
    local now = os.clock()
    local cached = friendCache[plr.UserId]
    if cached and now - cached.t < 60 then
        return cached.v
    end
    local ok, v = pcall(function()
        return LP:IsFriendsWith(plr.UserId)
    end)
    local res = ok and v or false
    friendCache[plr.UserId] = { v = res, t = now }
    return res
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

local function hasLineOfSight(targetChar, worldPos)
    local ignore = {}
    if LP.Character then
        table.insert(ignore, LP.Character)
    end
    if targetChar then
        table.insert(ignore, targetChar)
    end
    rayParams.FilterDescendantsInstances = ignore
    local origin = Camera.CFrame.Position
    local result = Workspace:Raycast(origin, worldPos - origin, rayParams)
    return result == nil
end

local function aimPart(char, partName)
    local part = char:FindFirstChild(partName)
    if part and part:IsA("BasePart") then
        return part
    end
    local root = char:FindFirstChild("HumanoidRootPart")
    if root and root:IsA("BasePart") then
        return root
    end
    return nil
end

local function inZone(shape, dx, dy, radius)
    if shape == "Box" then
        return math.abs(dx) <= radius and math.abs(dy) <= radius
    end
    return math.sqrt(dx * dx + dy * dy) <= radius
end

local function pickTarget(cfg)
    local vp = Camera.ViewportSize
    local center = Vector2.new(math.max(vp.X, 1) * 0.5, math.max(vp.Y, 1) * 0.5)
    local camPos = Camera.CFrame.Position
    local best, bestScore = nil, math.huge

    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LP then
            local char = plr.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if hum and hum.Health > 0 then
                local okTeam = true
                if cfg.teamCheck and plr.Team ~= nil and LP.Team ~= nil and plr.Team == LP.Team then
                    okTeam = false
                end
                if okTeam and cfg.friendCheck and isFriend(plr) then
                    okTeam = false
                end
                if okTeam then
                    local part = aimPart(char, cfg.part)
                    if part then
                        local pos = part.Position
                        local dist = (pos - camPos).Magnitude
                        if dist <= cfg.maxDistance then
                            local sp = Camera:WorldToViewportPoint(pos)
                            if sp.Z > 0 then
                                local dx = sp.X - center.X
                                local dy = sp.Y - center.Y
                                if inZone(cfg.zoneShape, dx, dy, cfg.zone) then
                                    local score = math.sqrt(dx * dx + dy * dy)
                                    if score < bestScore then
                                        if not cfg.wallCheck or hasLineOfSight(char, pos) then
                                            best, bestScore = plr, score
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return best
end

local function modeActive(cfg, state)
    if not cfg.enabled then
        return false
    end
    if cfg.mode == "Always" then
        return true
    end
    if cfg.mode == "Toggle" then
        return state.toggled
    end
    return state.hold
end

local aimActive = function()
    return modeActive(Config.aim, aimState)
end

local silentActive = function()
    return modeActive(Config.silent, silentState)
end

local function stepAim(dt)
    if aimActive() then
        local target = pickTarget(Config.aim)
        aimState.current = target
        if target then
            local char = target.Character
            local part = char and aimPart(char, Config.aim.part)
            if part then
                local camPos = Camera.CFrame.Position
                local pos = part.Position
                if Config.aim.prediction then
                    local vel = part.AssemblyLinearVelocity
                    local travel = (pos - camPos).Magnitude / math.max(Config.aim.speed, 1)
                    pos = pos + vel * travel
                end
                local toTarget = pos - camPos
                if toTarget.Magnitude > 0.1 then
                    local alpha = 1 - math.exp(-math.max(Config.aim.smoothing, 0.5) * dt)
                    Camera.CFrame = Camera.CFrame:Lerp(CFrame.lookAt(camPos, pos), alpha)
                end
            end
        end
    else
        aimState.current = nil
    end

    if silentActive() then
        local target = pickTarget(Config.silent)
        silentState.target = target
        if target then
            local char = target.Character
            local part = char and aimPart(char, Config.silent.part)
            if part then
                local pos = part.Position
                if Config.silent.prediction then
                    local vel = part.AssemblyLinearVelocity
                    pos = pos + vel * math.clamp(tonumber(Config.silent.predictStrength) or 0.12, 0, 1)
                end
                silentState.targetPos = pos
            else
                silentState.targetPos = nil
            end
        else
            silentState.targetPos = nil
        end
    else
        silentState.target = nil
        silentState.targetPos = nil
    end
end

-- silent aim hook ------------------------------------------------------

local hookReady = false
local mouseHookReady = false

local function installSilentHook()
    if hookReady then
        return true
    end
    if type(hookmetamethod) ~= "function"
        or type(getrawmetatable) ~= "function"
        or type(getnamecallmethod) ~= "function" then
        return false
    end
    local ok = pcall(function()
        local mt = getrawmetatable(game)
        local old = mt.__namecall
        setreadonly(mt, false)
        mt.__namecall = newcclosure(function(self, ...)
            local pos = silentState.targetPos
            if pos and not (type(checkcaller) == "function" and checkcaller()) then
                local method = getnamecallmethod()
                local n = select("#", ...)
                if self == Camera and (method == "ScreenPointToRay" or method == "ViewportPointToRay") then
                    local origin = Camera.CFrame.Position
                    local dir = pos - origin
                    if dir.Magnitude > 0.01 then
                        return Ray.new(origin, dir.Unit * 1000)
                    end
                elseif Config.silent.rayHook and self == Workspace
                    and (method == "FindPartOnRayWithIgnoreList"
                        or method == "FindPartOnRay"
                        or method == "FindPartOnRayWithWhitelist") then
                    local args = { ... }
                    local ray = args[1]
                    if typeof(ray) == "Ray" then
                        local origin = ray.Origin
                        local dir = pos - origin
                        if dir.Magnitude > 0.01 then
                            args[1] = Ray.new(origin, dir.Unit * 1000)
                            return old(self, table.unpack(args, 1, n))
                        end
                    end
                elseif Config.silent.remoteHook and method == "FireServer" then
                    local args = { ... }
                    local changed = false
                    for i = 1, n do
                        local a = args[i]
                        if typeof(a) == "Vector3" and a.Magnitude >= 2 then
                            args[i] = pos
                            changed = true
                        end
                    end
                    if changed then
                        return old(self, table.unpack(args, 1, n))
                    end
                end
            end
            return old(self, ...)
        end)
        setreadonly(mt, true)
    end)
    hookReady = ok
    return ok
end

local function installMouseHook()
    if mouseHookReady then
        return true
    end
    if type(getrawmetatable) ~= "function" or type(newcclosure) ~= "function" then
        return false
    end
    local ok = pcall(function()
        local mouse = LP:GetMouse()
        local mt = getrawmetatable(mouse)
        local oldIndex = mt.__index
        setreadonly(mt, false)
        mt.__index = newcclosure(function(self, key)
            if Config.silent.mouseHook and self == mouse and silentState.targetPos then
                local origin = Camera.CFrame.Position
                local dir = silentState.targetPos - origin
                if key == "Hit" then
                    return CFrame.new(silentState.targetPos)
                elseif key == "UnitRay" and dir.Magnitude > 0.01 then
                    return Ray.new(origin, dir.Unit * 1000)
                end
            end
            return oldIndex(self, key)
        end)
        setreadonly(mt, true)
    end)
    mouseHookReady = ok
    return ok
end

-- window shell ---------------------------------------------------------

local function makeDraggable(handle, target, onTap)
    local dragging, dragStart, startPos, moved = false, nil, nil, 0
    handle.InputBegan:Connect(function(input)
        if dragging then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = target.Position
            moved = 0
            input.Changed:Connect(function()
                if dragging and input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                    if onTap and moved < 6 then
                        onTap()
                    end
                end
            end)
        end
    end)
    handle.InputChanged:Connect(function(input)
        if not dragging then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement
            and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        local delta = input.Position - dragStart
        moved = math.max(moved, math.abs(delta.X) + math.abs(delta.Y))
        target.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y
        )
    end)
end

local window = inst("Frame", {
    Name = "Window",
    Size = UDim2.fromOffset(520, 410),
    Position = UDim2.new(0.5, -260, 0.5, -205),
    BackgroundColor3 = Theme.bg,
    BorderSizePixel = 0,
    Visible = Config.ui.open,
    ZIndex = 40,
}, screen)
corner(window, 12)
stroke(window, Theme.stroke, 1)

local header = inst("Frame", {
    Size = UDim2.new(1, 0, 0, 40),
    BackgroundColor3 = Theme.panel,
    BorderSizePixel = 0,
    ZIndex = 41,
}, window)
corner(header, 12)

label(header, "blox fruits  /  pvp panel", {
    Size = UDim2.new(1, -160, 1, 0),
    Position = UDim2.fromOffset(14, 0),
    Font = Enum.Font.GothamBold,
    TextSize = 13,
    ZIndex = 42,
})

local function headerButton(text, x, fn)
    local b = inst("TextButton", {
        Size = UDim2.fromOffset(44, 24),
        Position = UDim2.new(1, x, 0.5, -12),
        BackgroundColor3 = Theme.panelAlt,
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextColor3 = Theme.dim,
        Text = text,
        AutoButtonColor = false,
        ZIndex = 42,
    }, header)
    corner(b, 5)
    stroke(b, Theme.stroke, 1)
    b.MouseButton1Click:Connect(fn)
    return b
end

local function setWindowVisible(v)
    window.Visible = v
    Config.ui.open = v
end

headerButton("x", -46, function()
    setWindowVisible(false)
end)

-- bug engine (superhuman / godhuman Z glitch trigger) -------------------

local bugTrigger = nil
local bugTriggerStroke = nil
local bugState = {
    running = false,
    lastRun = -math.huge,
    taps = 0,
    tapThread = nil,
    capture = nil,
    captureToken = nil,
}

local BUG_POINTS = {
    z = { xKey = "zBtnX", yKey = "zBtnY", label = "Z skill button" },
    switch = { xKey = "switchBtnX", yKey = "switchBtnY", label = "switch slot button" },
    swipe = { xKey = "swipeStartX", yKey = "swipeStartY", label = "swipe start point" },
}

local function refreshBugTrigger()
    if not bugTrigger then
        return
    end
    local cfg = Config.bug
    bugTrigger.Visible = cfg.triggerVisible ~= false and bugState.capture == nil
    if bugState.running then
        bugTrigger.Text = "RUN"
        bugTrigger.TextColor3 = Theme.accent
        bugTriggerStroke.Color = Theme.accent
    elseif cfg.triggerLocked then
        bugTrigger.Text = "LB"
        bugTrigger.TextColor3 = Theme.text
        bugTriggerStroke.Color = Theme.dim
    else
        bugTrigger.Text = "BUG"
        bugTrigger.TextColor3 = Theme.accent
        bugTriggerStroke.Color = Theme.accent
    end
end

local function bugViewport()
    local vp = Camera and Camera.ViewportSize or nil
    if not vp or vp.X <= 0 or vp.Y <= 0 then
        return nil
    end
    return vp
end

local function bugPoint(xKey, yKey)
    local vp = bugViewport()
    if not vp then
        return 0, 0
    end
    local x = tonumber(Config.bug[xKey]) or 0
    local y = tonumber(Config.bug[yKey]) or 0
    return x * vp.X, y * vp.Y
end

local function bugMouseDelta(dx, dy)
    if math.abs(dx) < 0.001 and math.abs(dy) < 0.001 then
        return true
    end
    if type(mousemoverel) == "function" then
        if pcall(mousemoverel, dx, dy) then
            return true
        end
    end
    return pcall(function()
        VIM:SendMouseMoveDeltaEvent(dx, dy, game)
    end)
end

local function bugTouch(id, state, x, y)
    return pcall(function()
        VIM:SendTouchEvent(id, state, x, y)
    end)
end

local function bugSwipeMouse(dx, dy, ms)
    local steps = math.max(4, math.floor(ms / 20))
    local interval = math.max(0.008, (ms / 1000) / steps)
    local moved = false
    for _ = 1, steps do
        if bugMouseDelta(dx / steps, dy / steps) then
            moved = true
        end
        task.wait(interval)
    end
    return moved
end

local function bugSwipeTouch(id, x0, y0, dx, dy, ms)
    local steps = math.max(4, math.floor(ms / 20))
    local interval = math.max(0.008, (ms / 1000) / steps)
    if not bugTouch(id, 0, x0, y0) then
        return false
    end
    for i = 1, steps do
        task.wait(interval)
        if not bugTouch(id, 1, x0 + dx * (i / steps), y0 + dy * (i / steps)) then
            bugTouch(id, 2, x0 + dx, y0 + dy)
            return false
        end
    end
    bugTouch(id, 2, x0 + dx, y0 + dy)
    return true
end

local function bugRunKeyboard(cfg)
    if not keyFromName(tostring(cfg.skillKey)) then
        notify("bug: invalid skill key")
        return false
    end
    if not keyFromName(tostring(cfg.switchKey)) then
        notify("bug: invalid switch slot key")
        return false
    end
    if cfg.autoShiftlock and keyFromName(tostring(cfg.shiftKey)) then
        sendKey(true, cfg.shiftKey)
        task.wait(0.03)
        sendKey(false, cfg.shiftKey)
        task.wait(0.04)
    end
    if cfg.lookup then
        local px = tonumber(cfg.lookupPx) or 0
        if px > 0 then
            bugSwipeMouse(0, -px, 150)
        end
        task.wait(0.04)
    end

    local zKey, swKey = cfg.skillKey, cfg.switchKey
    local hold = math.max(tonumber(cfg.holdMs) or 140, 10) / 1000
    local dx, dy = tonumber(cfg.swipeX) or 0, tonumber(cfg.swipeY) or 0
    local ms = math.max(tonumber(cfg.swipeMs) or 260, 40)
    local swHold = math.max(tonumber(cfg.switchHoldMs) or 70, 10) / 1000
    local timing = cfg.switchTiming or "End"
    local swDown = false
    local function pressSwitch()
        if not swDown then
            swDown = true
            sendKey(true, swKey)
        end
    end

    sendKey(true, zKey)
    task.wait(hold)
    if timing == "Start" then
        pressSwitch()
        bugSwipeMouse(dx, dy, ms)
    elseif timing == "During" then
        bugSwipeMouse(dx * 0.55, dy * 0.55, ms * 0.55)
        pressSwitch()
        bugSwipeMouse(dx * 0.45, dy * 0.45, ms * 0.45)
    else
        bugSwipeMouse(dx, dy, ms)
        pressSwitch()
    end
    task.wait(swHold)
    if swDown then
        sendKey(false, swKey)
    end
    sendKey(false, zKey)
    return true
end

local function bugRunTouch(cfg)
    local zx, zy = bugPoint("zBtnX", "zBtnY")
    local sx, sy = bugPoint("switchBtnX", "switchBtnY")
    if zx <= 0 or zy <= 0 then
        notify("bug: calibrate the Z skill button first")
        return false
    end
    if sx <= 0 or sy <= 0 then
        notify("bug: calibrate the switch slot button first")
        return false
    end
    local x0, y0 = bugPoint("swipeStartX", "swipeStartY")
    if x0 <= 0 or y0 <= 0 then
        local vp = bugViewport()
        if not vp then
            return false
        end
        x0, y0 = vp.X * 0.72, vp.Y * 0.62
    end

    if cfg.lookup then
        local px = tonumber(cfg.lookupPx) or 0
        if px > 0 then
            if not bugSwipeTouch(14, x0, y0, 0, -px, 150) then
                notify("bug: executor blocks SendTouchEvent")
                return false
            end
        end
        task.wait(0.04)
    end

    if not bugTouch(11, 0, zx, zy) then
        notify("bug: executor blocks SendTouchEvent")
        return false
    end
    task.wait(math.max(tonumber(cfg.holdMs) or 140, 10) / 1000)

    local dx, dy = tonumber(cfg.swipeX) or 0, tonumber(cfg.swipeY) or 0
    local ms = math.max(tonumber(cfg.swipeMs) or 260, 40)
    local swHold = math.max(tonumber(cfg.switchHoldMs) or 70, 10) / 1000
    local timing = cfg.switchTiming or "End"
    local swDown = false
    local function pressSwitch()
        if not swDown then
            swDown = true
            bugTouch(13, 0, sx, sy)
        end
    end

    if timing == "Start" then
        pressSwitch()
    end
    if not bugTouch(12, 0, x0, y0) then
        bugTouch(11, 2, zx, zy)
        notify("bug: executor blocks SendTouchEvent")
        return false
    end
    local steps = math.max(4, math.floor(ms / 20))
    local interval = math.max(0.008, (ms / 1000) / steps)
    local pressAt = math.max(1, math.floor(steps * 0.55))
    for i = 1, steps do
        task.wait(interval)
        bugTouch(12, 1, x0 + dx * (i / steps), y0 + dy * (i / steps))
        if timing == "During" and i == pressAt then
            pressSwitch()
        end
    end
    bugTouch(12, 2, x0 + dx, y0 + dy)
    if timing == "End" then
        pressSwitch()
    end
    task.wait(swHold)
    if swDown then
        bugTouch(13, 2, sx, sy)
    end
    bugTouch(11, 2, zx, zy)
    return true
end

local function bugResolveMode(cfg)
    local mode = cfg.inputMode
    if mode == "Keyboard" or mode == "Touch" then
        return mode
    end
    if UIS.TouchEnabled and not UIS.KeyboardEnabled then
        return "Touch"
    end
    if type(mousemoverel) == "function" then
        return "Keyboard"
    end
    if UIS.KeyboardEnabled and not UIS.TouchEnabled then
        return "Keyboard"
    end
    return "Touch"
end

local function runBug()
    local cfg = Config.bug
    if not cfg.enabled then
        notify("bug disabled")
        return false
    end
    if bugState.running then
        notify("bug already running")
        return false
    end
    if bugState.capture then
        notify("bug: finish calibration first")
        return false
    end
    local now = os.clock()
    local cd = math.max(tonumber(cfg.cooldownMs) or 0, 0) / 1000
    if now - bugState.lastRun < cd then
        notify("bug cooldown")
        return false
    end
    local mode = bugResolveMode(cfg)
    bugState.running = true
    bugState.lastRun = now
    local hid = false
    if mode == "Touch" then
        hid = true
        screen.Enabled = false
    end
    refreshBugTrigger()
    task.spawn(function()
        local co = coroutine.create(function()
            if mode == "Touch" then
                return bugRunTouch(cfg)
            end
            return bugRunKeyboard(cfg)
        end)
        local callOk, ok = true, false
        while true do
            local resumed, value = coroutine.resume(co)
            if not resumed then
                callOk, ok = false, value
                break
            end
            if coroutine.status(co) == "dead" then
                ok = value
                break
            end
            task.wait(type(value) == "number" and value or 0)
        end
        bugState.running = false
        if hid then
            screen.Enabled = true
        end
        refreshBugTrigger()
        if not callOk then
            notify("bug error: " .. tostring(ok))
        elseif ok then
            notify("bug fired (" .. mode .. ")")
        end
    end)
    return true
end

local function bugStartCapture(kind)
    local def = BUG_POINTS[kind]
    if not def then
        return
    end
    if bugState.running then
        notify("bug running; wait")
        return
    end
    if bugState.captureToken then
        pcall(task.cancel, bugState.captureToken)
        bugState.captureToken = nil
    end
    bugState.capture = kind
    screen.Enabled = false
    refreshBugTrigger()
    bugState.captureToken = task.delay(6, function()
        if bugState.capture == kind then
            bugState.capture = nil
            bugState.captureToken = nil
            screen.Enabled = true
            refreshBugTrigger()
            notify("capture cancelled")
        end
    end)
end

local function bugHandleCapture(input)
    local kind = bugState.capture
    if not kind then
        return false
    end
    local ut = input.UserInputType
    if ut ~= Enum.UserInputType.Touch and ut ~= Enum.UserInputType.MouseButton1 then
        return false
    end
    local vp = bugViewport()
    if not vp then
        return false
    end
    local def = BUG_POINTS[kind]
    local nx = math.clamp(input.Position.X / vp.X, 0, 1)
    local ny = math.clamp(input.Position.Y / vp.Y, 0, 1)
    Config.bug[def.xKey] = nx
    Config.bug[def.yKey] = ny
    bugState.capture = nil
    if bugState.captureToken then
        pcall(task.cancel, bugState.captureToken)
        bugState.captureToken = nil
    end
    screen.Enabled = true
    refreshUi()
    refreshBugTrigger()
    notify(string.format("%s saved: %.2f, %.2f", def.label, nx, ny))
    return true
end

bugTrigger = inst("TextButton", {
    Name = "BugTrigger",
    Size = UDim2.fromOffset(56, 56),
    Position = UDim2.fromOffset(Config.bug.triggerX, Config.bug.triggerY),
    BackgroundColor3 = Theme.panel,
    Text = "BUG",
    Font = Enum.Font.GothamBold,
    TextSize = 11,
    TextColor3 = Theme.accent,
    AutoButtonColor = false,
    ZIndex = 56,
}, screen)
corner(bugTrigger, 28)
bugTriggerStroke = stroke(bugTrigger, Theme.accent, 1.5)

do
    local dragging, dragStart, startPos, moved = false, nil, nil, 0
    bugTrigger.InputBegan:Connect(function(input)
        if dragging then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
            and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        dragging = true
        dragStart = input.Position
        startPos = bugTrigger.Position
        moved = 0
        input.Changed:Connect(function()
            if not dragging or input.UserInputState ~= Enum.UserInputState.End then
                return
            end
            dragging = false
            if moved > 6 then
                Config.bug.triggerX = bugTrigger.Position.X.Offset
                Config.bug.triggerY = bugTrigger.Position.Y.Offset
                return
            end
            bugState.taps = bugState.taps + 1
            if bugState.tapThread then
                pcall(task.cancel, bugState.tapThread)
                bugState.tapThread = nil
            end
            if bugState.taps >= (tonumber(Config.bug.tapCount) or 2) then
                bugState.taps = 0
                Config.bug.triggerLocked = not Config.bug.triggerLocked
                refreshBugTrigger()
                refreshUi()
                notify(Config.bug.triggerLocked and "bug trigger locked" or "bug trigger unlocked")
                return
            end
            bugState.tapThread = task.delay(tonumber(Config.bug.tapWindow) or 0.25, function()
                bugState.tapThread = nil
                bugState.taps = 0
                runBug()
            end)
        end)
    end)
    bugTrigger.InputChanged:Connect(function(input)
        if not dragging or Config.bug.triggerLocked then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement
            and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        local delta = input.Position - dragStart
        moved = math.max(moved, math.abs(delta.X) + math.abs(delta.Y))
        bugTrigger.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y
        )
    end)
end
refreshBugTrigger()

-- tabs -----------------------------------------------------------------

local tabBar = inst("Frame", {
    Size = UDim2.new(1, -16, 0, 30),
    Position = UDim2.new(0, 8, 0, 46),
    BackgroundTransparency = 1,
    ZIndex = 41,
}, window)
inst("UIListLayout", {
    FillDirection = Enum.FillDirection.Horizontal,
    Padding = UDim.new(0, 6),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, tabBar)

local content = inst("Frame", {
    Size = UDim2.new(1, -16, 1, -84),
    Position = UDim2.new(0, 8, 0, 80),
    BackgroundColor3 = Theme.panel,
    BorderSizePixel = 0,
    ZIndex = 41,
}, window)
corner(content, 10)

local tabs = {}

local function selectTab(name)
    for n, t in pairs(tabs) do
        local on = n == name
        t.page.Visible = on
        t.btn.BackgroundColor3 = on and Theme.panelAlt or Theme.panel
        t.btn.TextColor3 = on and Theme.text or Theme.dim
    end
end

local TAB_COUNT = 4

local function addTab(name, text)
    local btn = inst("TextButton", {
        Size = UDim2.new(1 / TAB_COUNT, -5, 1, 0),
        BackgroundColor3 = Theme.panel,
        Font = Enum.Font.GothamMedium,
        TextSize = 12,
        TextColor3 = Theme.dim,
        Text = text,
        AutoButtonColor = false,
        LayoutOrder = nextOrder(tabBar),
    }, tabBar)
    corner(btn, 6)
    local page = inst("ScrollingFrame", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = Theme.stroke,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        Visible = false,
    }, content)
    inst("UIListLayout", {
        Padding = UDim.new(0, 6),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, page)
    inst("UIPadding", {
        PaddingTop = UDim.new(0, 8),
        PaddingBottom = UDim.new(0, 12),
        PaddingLeft = UDim.new(0, 8),
        PaddingRight = UDim.new(0, 10),
    }, page)
    tabs[name] = { btn = btn, page = page }
    btn.MouseButton1Click:Connect(function()
        selectTab(name)
    end)
    return page
end

-- sections (accordion) -------------------------------------------------

local chevrons = setmetatable({}, { __mode = "k" })
local openByPage = setmetatable({}, { __mode = "k" })
local statusDots = {}

local function section(page, text, getEnabled)
    local holder = inst("Frame", {
        Size = UDim2.new(1, 0, 0, 32),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        LayoutOrder = nextOrder(page),
    }, page)
    inst("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, holder)

    local head = inst("TextButton", {
        Size = UDim2.new(1, 0, 0, 32),
        BackgroundColor3 = Theme.panelAlt,
        AutoButtonColor = false,
        Text = "",
        LayoutOrder = 1,
    }, holder)
    corner(head, 7)
    local dot = inst("Frame", {
        Size = UDim2.fromOffset(6, 6),
        Position = UDim2.new(0, 10, 0.5, -3),
        BackgroundColor3 = Theme.dim,
        BorderSizePixel = 0,
    }, head)
    corner(dot, 3)
    label(head, text, {
        Position = UDim2.fromOffset(24, 0),
        Size = UDim2.new(1, -56, 1, 0),
        Font = Enum.Font.GothamMedium,
        TextSize = 13,
    })
    local chev = label(head, "+", {
        Position = UDim2.new(1, -22, 0.5, -8),
        Size = UDim2.fromOffset(16, 16),
        TextXAlignment = Enum.TextXAlignment.Center,
        TextColor3 = Theme.dim,
    })
    chevrons[head] = chev

    local body = inst("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Visible = false,
        LayoutOrder = 2,
    }, holder)
    chevrons[body] = chev
    inst("UIPadding", {
        PaddingTop = UDim.new(0, 6),
        PaddingBottom = UDim.new(0, 8),
        PaddingLeft = UDim.new(0, 10),
        PaddingRight = UDim.new(0, 10),
    }, body)
    inst("UIListLayout", {
        Padding = UDim.new(0, 6),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, body)

    head.MouseButton1Click:Connect(function()
        if body.Visible then
            body.Visible = false
            chev.Text = "+"
            openByPage[page] = nil
        else
            local prev = openByPage[page]
            if prev and prev ~= body then
                prev.Visible = false
                if chevrons[prev] then
                    chevrons[prev].Text = "+"
                end
            end
            body.Visible = true
            chev.Text = "-"
            openByPage[page] = body
        end
    end)

    if getEnabled then
        table.insert(statusDots, { dot = dot, get = getEnabled })
    end
    return body
end

-- pvp page -------------------------------------------------------------

local pvpPage = addTab("pvp", "PVP")

local aimBody = section(pvpPage, "aim  (camera lock)", function()
    return Config.aim.enabled
end)
toggleRow(aimBody, "enabled", function()
    return Config.aim.enabled
end, function(v)
    Config.aim.enabled = v
    if not v then
        aimState.hold = false
        aimState.toggled = false
    end
end)
cycleRow(aimBody, "activation", function()
    return Config.aim.mode
end, function(v)
    Config.aim.mode = v
    aimState.toggled = false
end, { "Hold", "Toggle", "Always" })
keybindRow(aimBody, "key", function()
    return Config.aim.key
end, function(v)
    Config.aim.key = v
end)
noteRow(aimBody, "Always needs no key (use this on mobile). Hold / Toggle need a keyboard key.")
cycleRow(aimBody, "aim part", function()
    return Config.aim.part
end, function(v)
    Config.aim.part = v
end, { "Head", "UpperTorso", "Torso", "HumanoidRootPart" })
cycleRow(aimBody, "zone shape", function()
    return Config.aim.zoneShape
end, function(v)
    Config.aim.zoneShape = v
end, { "Circle", "Box" })
sliderRow(aimBody, "zone radius", function()
    return Config.aim.zone
end, function(v)
    Config.aim.zone = v
end, 20, 600, 5, "%d px")
sliderRow(aimBody, "max distance", function()
    return Config.aim.maxDistance
end, function(v)
    Config.aim.maxDistance = v
end, 20, 600, 5, "%d m")
sliderRow(aimBody, "smoothing", function()
    return Config.aim.smoothing
end, function(v)
    Config.aim.smoothing = v
end, 1, 40, 1, "%d")
toggleRow(aimBody, "prediction", function()
    return Config.aim.prediction
end, function(v)
    Config.aim.prediction = v
end)
sliderRow(aimBody, "projectile speed", function()
    return Config.aim.speed
end, function(v)
    Config.aim.speed = v
end, 50, 1000, 10, "%d")
toggleRow(aimBody, "team check", function()
    return Config.aim.teamCheck
end, function(v)
    Config.aim.teamCheck = v
end)
toggleRow(aimBody, "friend check", function()
    return Config.aim.friendCheck
end, function(v)
    Config.aim.friendCheck = v
end)
toggleRow(aimBody, "wall check", function()
    return Config.aim.wallCheck
end, function(v)
    Config.aim.wallCheck = v
end)

local silentBody = section(pvpPage, "silent aim  (ray spoof)", function()
    return Config.silent.enabled
end)
toggleRow(silentBody, "enabled", function()
    return Config.silent.enabled
end, function(v)
    Config.silent.enabled = v
    if v then
        local ok = installSilentHook()
        if ok then
            local mok = installMouseHook()
            notify("silent hook ok" .. (mok and " + mouse hook" or " (mouse hook failed)"))
        else
            notify("executor has no hookmetamethod / getrawmetatable")
        end
    else
        silentState.hold = false
        silentState.toggled = false
    end
end)
cycleRow(silentBody, "activation", function()
    return Config.silent.mode
end, function(v)
    Config.silent.mode = v
    silentState.toggled = false
end, { "Hold", "Toggle", "Always" })
keybindRow(silentBody, "key", function()
    return Config.silent.key
end, function(v)
    Config.silent.key = v
end)
cycleRow(silentBody, "aim part", function()
    return Config.silent.part
end, function(v)
    Config.silent.part = v
end, { "Head", "UpperTorso", "Torso", "HumanoidRootPart" })
cycleRow(silentBody, "zone shape", function()
    return Config.silent.zoneShape
end, function(v)
    Config.silent.zoneShape = v
end, { "Circle", "Box" })
sliderRow(silentBody, "zone radius", function()
    return Config.silent.zone
end, function(v)
    Config.silent.zone = v
end, 20, 600, 5, "%d px")
sliderRow(silentBody, "max distance", function()
    return Config.silent.maxDistance
end, function(v)
    Config.silent.maxDistance = v
end, 20, 600, 5, "%d m")
toggleRow(silentBody, "team check", function()
    return Config.silent.teamCheck
end, function(v)
    Config.silent.teamCheck = v
end)
toggleRow(silentBody, "wall check", function()
    return Config.silent.wallCheck
end, function(v)
    Config.silent.wallCheck = v
end)
toggleRow(silentBody, "prediction", function()
    return Config.silent.prediction
end, function(v)
    Config.silent.prediction = v
end)
sliderRow(silentBody, "predict strength", function()
    return Config.silent.predictStrength
end, function(v)
    Config.silent.predictStrength = v
end, 0, 0.5, 0.01, "%.2fx")
toggleRow(silentBody, "remote aim (FireServer Vector3)", function()
    return Config.silent.remoteHook
end, function(v)
    Config.silent.remoteHook = v
end)
toggleRow(silentBody, "ray hooks (FindPartOnRay*)", function()
    return Config.silent.rayHook
end, function(v)
    Config.silent.rayHook = v
end)
toggleRow(silentBody, "mouse.Hit / UnitRay spoof", function()
    return Config.silent.mouseHook
end, function(v)
    Config.silent.mouseHook = v
end)
noteRow(silentBody, "hook: " .. tostring(hookReady) .. "  mouse: " .. tostring(mouseHookReady)
    .. "  spoofs Camera ray calls, Workspace.FindPartOnRay* and mouse.Hit/UnitRay. remote aim rewrites every Vector3 arg >= 2 in FireServer while silent is active (experimental, can break other remotes).")

local espBody = section(pvpPage, "esp", function()
    return Config.esp.enabled
end)
toggleRow(espBody, "enabled", function()
    return Config.esp.enabled
end, function(v)
    Config.esp.enabled = v
end)
toggleRow(espBody, "box", function()
    return Config.esp.box
end, function(v)
    Config.esp.box = v
end)
toggleRow(espBody, "name", function()
    return Config.esp.name
end, function(v)
    Config.esp.name = v
end)
toggleRow(espBody, "health", function()
    return Config.esp.health
end, function(v)
    Config.esp.health = v
end)
toggleRow(espBody, "distance", function()
    return Config.esp.distance
end, function(v)
    Config.esp.distance = v
end)
toggleRow(espBody, "tracer", function()
    return Config.esp.tracer
end, function(v)
    Config.esp.tracer = v
end)
toggleRow(espBody, "highlight", function()
    return Config.esp.highlight
end, function(v)
    Config.esp.highlight = v
end)
toggleRow(espBody, "through walls", function()
    return Config.esp.throughWalls
end, function(v)
    Config.esp.throughWalls = v
end)
toggleRow(espBody, "team check", function()
    return Config.esp.teamCheck
end, function(v)
    Config.esp.teamCheck = v
end)
sliderRow(espBody, "max distance", function()
    return Config.esp.maxDistance
end, function(v)
    Config.esp.maxDistance = v
end, 50, 1500, 25, "%d m")

-- lag page -------------------------------------------------------------

local lagPage = addTab("lag", "FIX LAG")

local gfxBody = section(lagPage, "graphics", function()
    return Config.lag.quality
end)
toggleRow(gfxBody, "low quality (Level01)", function()
    return Config.lag.quality
end, function(v)
    Config.lag.quality = v
    setQuality(v)
end)
toggleRow(gfxBody, "shadows off + fog 400 + env 0", function()
    return Config.lag.shadows
end, function(v)
    Config.lag.shadows = v
    setShadows(v)
end)
toggleRow(gfxBody, "flat water (Terrain waves off)", function()
    return Config.lag.terrain
end, function(v)
    Config.lag.terrain = v
    setTerrain(v)
end)

local hardBody = section(lagPage, "aggressive", function()
    return Config.lag.partShadows
end)
toggleRow(hardBody, "no part shadows (CastShadow off)", function()
    return Config.lag.partShadows
end, function(v)
    Config.lag.partShadows = v
    setPartShadows(v)
end)
toggleRow(hardBody, "turn off all lights", function()
    return Config.lag.lights
end, function(v)
    Config.lag.lights = v
    setLights(v)
end)
toggleRow(hardBody, "hide decals + textures", function()
    return Config.lag.decals
end, function(v)
    Config.lag.decals = v
    setDecals(v)
end)
toggleRow(hardBody, "keep stripping new objects", function()
    return Config.lag.keepStrip
end, function(v)
    Config.lag.keepStrip = v
end)
noteRow(hardBody, "heavy first apply (one workspace sweep). toggle off restores what was stored; objects created while keep-stripping was on are not stored.")

local fxBody = section(lagPage, "effects + post fx", function()
    return Config.lag.effects
end)
toggleRow(fxBody, "strip particles / beams / trails", function()
    return Config.lag.effects
end, function(v)
    Config.lag.effects = v
    setEffects(v)
end)
toggleRow(fxBody, "remove post fx (blur / bloom / rays / dof / fog / clouds)", function()
    return Config.lag.postfx
end, function(v)
    Config.lag.postfx = v
    setPostFX(v)
end)
buttonRow(fxBody, "rescan effects", function()
    if Config.lag.effects then
        setEffects(false)
        setEffects(true)
    else
        notify("enable stripping first")
    end
end)

local fpsBody = section(lagPage, "fps cap", function()
    return Config.lag.fpsCap > 0
end)
sliderRow(fpsBody, "cap (0 = off)", function()
    return Config.lag.fpsCap
end, function(v)
    Config.lag.fpsCap = v
    applyFpsCap()
end, 0, 240, 5, "%d")
noteRow(fpsBody, "needs executor setfpscap")

-- macro page -----------------------------------------------------------

local macroPage = addTab("macro", "MACRO")

local macroBody = section(macroPage, "macro slot + recorder", function()
    return macro.recording ~= nil
end)
cycleRow(macroBody, "slot", function()
    return Config.macro.slot
end, function(v)
    Config.macro.slot = v
    refreshUi()
end, { 1, 2, 3, 4 })
buttonRow(macroBody, "record / stop", function()
    if macro.recording then
        recordStop()
    else
        recordStart()
    end
end)
buttonRow(macroBody, "play slot", function()
    if not playActive() then
        notify("slot empty or already playing")
    end
end)
buttonRow(macroBody, "stop all", stopAllMacros)
buttonRow(macroBody, "clear slot", function()
    activeSlot().events = {}
    notify("slot " .. activeSlotIndex() .. " cleared")
end)
sliderRow(macroBody, "speed", function()
    return activeSlot().speed
end, function(v)
    activeSlot().speed = v
end, 0.5, 4, 0.25, "%.2fx")
toggleRow(macroBody, "loop", function()
    return activeSlot().loop
end, function(v)
    activeSlot().loop = v
end)
sliderRow(macroBody, "loop delay", function()
    return activeSlot().loopDelay
end, function(v)
    activeSlot().loopDelay = v
end, 0, 2, 0.05, "%.2f s")
noteRow(macroBody, "speed and loop belong to the selected slot. clicks on this panel, the icon and the triggers are not recorded.")

local trigBody = section(macroPage, "trigger buttons", function()
    return #Config.macro.triggers > 0
end)
buttonRow(trigBody, "add trigger for selected slot", function()
    if addTrigger then
        addTrigger()
    end
end)
cycleRow(trigBody, "single tap action", function()
    return Config.macro.tapAction
end, function(v)
    Config.macro.tapAction = v
end, { "Play", "Record" })
cycleRow(trigBody, "tap count to lock", function()
    return Config.macro.tapCount
end, function(v)
    Config.macro.tapCount = v
end, { 2, 3 })
sliderRow(trigBody, "tap window", function()
    return Config.macro.tapWindow
end, function(v)
    Config.macro.tapWindow = v
end, 0.1, 0.5, 0.02, "%.2f s")
noteRow(trigBody, "drag a trigger to move it. tap N times fast to lock / unlock it. single tap runs the action after the window. touch recordings replay with SendTouchEvent; keys with keypress/SendKeyEvent; mouse clicks with SendMouseButtonEvent.")

local trigList = inst("Frame", {
    Size = UDim2.new(1, 0, 0, 0),
    AutomaticSize = Enum.AutomaticSize.Y,
    BackgroundTransparency = 1,
    LayoutOrder = nextOrder(trigBody),
}, trigBody)
inst("UIListLayout", {
    Padding = UDim.new(0, 4),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, trigList)

local triggerRows = {}

refreshTriggerRows = function()
    for _, r in ipairs(triggerRows) do
        r:Destroy()
    end
    table.clear(triggerRows)
    for i, tc in ipairs(Config.macro.triggers) do
        local idx = i
        local entry = tc
        local r = mkRow(trigList, 24)
        table.insert(triggerRows, r)
        label(r, "trigger " .. idx .. "  slot " .. tostring(entry.slot) .. (entry.locked and "  locked" or ""), {
            Size = UDim2.new(1, -122, 1, 0),
            TextSize = 11,
        })
        local slotBtn = inst("TextButton", {
            Size = UDim2.fromOffset(56, 22),
            Position = UDim2.new(1, -118, 0.5, -11),
            BackgroundColor3 = Theme.panelAlt,
            Font = Enum.Font.Gotham,
            TextSize = 11,
            TextColor3 = Theme.text,
            Text = "slot " .. tostring(entry.slot),
            AutoButtonColor = false,
        }, r)
        corner(slotBtn, 5)
        local delBtn = inst("TextButton", {
            Size = UDim2.fromOffset(56, 22),
            Position = UDim2.new(1, -58, 0.5, -11),
            BackgroundColor3 = Theme.panelAlt,
            Font = Enum.Font.Gotham,
            TextSize = 11,
            TextColor3 = Theme.accent,
            Text = "remove",
            AutoButtonColor = false,
        }, r)
        corner(delBtn, 5)
        slotBtn.MouseButton1Click:Connect(function()
            entry.slot = (math.floor(tonumber(entry.slot) or 1) % SLOT_COUNT) + 1
            if refreshTriggers then
                refreshTriggers()
            end
            refreshTriggerRows()
        end)
        delBtn.MouseButton1Click:Connect(function()
            table.remove(Config.macro.triggers, idx)
            if rebuildTriggers then
                rebuildTriggers()
            end
            refreshTriggerRows()
        end)
    end
end

local storeBody = section(macroPage, "storage", function()
    return false
end)
buttonRow(storeBody, "save slots + settings", saveMacro)
buttonRow(storeBody, "load slots", loadMacro)

-- bug page -------------------------------------------------------------

local bugPage = addTab("bug", "TRIGGER BUG")

local bugMain = section(bugPage, "superhuman / godhuman bug  (Z glitch)", function()
    return Config.bug.enabled
end)
toggleRow(bugMain, "enabled", function()
    return Config.bug.enabled
end, function(v)
    Config.bug.enabled = v
end)
cycleRow(bugMain, "input mode", function()
    return Config.bug.inputMode
end, function(v)
    Config.bug.inputMode = v
end, { "Auto", "Keyboard", "Touch" })
keybindRow(bugMain, "skill key (Z)", function()
    return Config.bug.skillKey
end, function(v)
    Config.bug.skillKey = v
end)
keybindRow(bugMain, "switch slot key", function()
    return Config.bug.switchKey
end, function(v)
    Config.bug.switchKey = v
end)
cycleRow(bugMain, "switch timing", function()
    return Config.bug.switchTiming
end, function(v)
    Config.bug.switchTiming = v
end, { "End", "During", "Start" })
sliderRow(bugMain, "hold ms", function()
    return Config.bug.holdMs
end, function(v)
    Config.bug.holdMs = v
end, 20, 500, 10, "%d ms")
sliderRow(bugMain, "switch hold ms", function()
    return Config.bug.switchHoldMs
end, function(v)
    Config.bug.switchHoldMs = v
end, 20, 300, 10, "%d ms")
sliderRow(bugMain, "swipe dx", function()
    return Config.bug.swipeX
end, function(v)
    Config.bug.swipeX = v
end, -500, 500, 10, "%d px")
sliderRow(bugMain, "swipe dy", function()
    return Config.bug.swipeY
end, function(v)
    Config.bug.swipeY = v
end, -500, 500, 10, "%d px")
sliderRow(bugMain, "swipe ms", function()
    return Config.bug.swipeMs
end, function(v)
    Config.bug.swipeMs = v
end, 60, 900, 20, "%d ms")
toggleRow(bugMain, "look up first", function()
    return Config.bug.lookup
end, function(v)
    Config.bug.lookup = v
end)
sliderRow(bugMain, "look up px", function()
    return Config.bug.lookupPx
end, function(v)
    Config.bug.lookupPx = v
end, 0, 500, 10, "%d px")
sliderRow(bugMain, "cooldown ms", function()
    return Config.bug.cooldownMs
end, function(v)
    Config.bug.cooldownMs = v
end, 100, 3000, 50, "%d ms")
toggleRow(bugMain, "auto shiftlock press", function()
    return Config.bug.autoShiftlock
end, function(v)
    Config.bug.autoShiftlock = v
end)
keybindRow(bugMain, "shiftlock key", function()
    return Config.bug.shiftKey
end, function(v)
    Config.bug.shiftKey = v
end)
noteRow(bugMain, "hold Z, draw the swipe line while Z stays down, then switch to another slot to release it. End = switch after the swipe, During = switch mid-swipe, Start = switch before the swipe. Keyboard uses mouse delta (mousemoverel / SendMouseMoveDeltaEvent); Touch uses SendTouchEvent. Shiftlock is required by the glitch; auto shiftlock only toggles the key, so leave it off if shiftlock is already on.")

local bugCal = section(bugPage, "touch calibration", function()
    return (tonumber(Config.bug.zBtnX) or 0) > 0 and (tonumber(Config.bug.switchBtnX) or 0) > 0
end)
buttonRow(bugCal, "set Z skill button", function()
    bugStartCapture("z")
end)
buttonRow(bugCal, "set switch slot button", function()
    bugStartCapture("switch")
end)
buttonRow(bugCal, "set swipe start point", function()
    bugStartCapture("swipe")
end)
local calRow = mkRow(bugCal, 36)
local calLabel = label(calRow, "", {
    Size = UDim2.new(1, 0, 1, 0),
    TextSize = 10,
    TextColor3 = Theme.dim,
    TextWrapped = true,
})
local function renderBugCal()
    local cfg = Config.bug
    local function pct(v)
        return math.floor((tonumber(v) or 0) * 100 + 0.5) .. "%"
    end
    local function pt(xKey, yKey)
        local x, y = tonumber(cfg[xKey]) or 0, tonumber(cfg[yKey]) or 0
        if x <= 0 or y <= 0 then
            return "unset"
        end
        return pct(x) .. ", " .. pct(y)
    end
    calLabel.Text = "Z: " .. pt("zBtnX", "zBtnY")
        .. "   switch: " .. pt("switchBtnX", "switchBtnY")
        .. "   swipe start: " .. pt("swipeStartX", "swipeStartY")
        .. "  (touch mode needs Z + switch)"
end
table.insert(uiRefreshers, renderBugCal)
renderBugCal()
noteRow(bugCal, "tap a set button, the panel hides, then tap that game button once. coordinates are stored as a percent of the viewport.")

local bugTrigBody = section(bugPage, "trigger button", function()
    return Config.bug.triggerVisible
end)
toggleRow(bugTrigBody, "visible", function()
    return Config.bug.triggerVisible
end, function(v)
    Config.bug.triggerVisible = v
    refreshBugTrigger()
end)
cycleRow(bugTrigBody, "tap count to lock", function()
    return Config.bug.tapCount
end, function(v)
    Config.bug.tapCount = v
    bugState.taps = 0
end, { 2, 3 })
sliderRow(bugTrigBody, "tap window", function()
    return Config.bug.tapWindow
end, function(v)
    Config.bug.tapWindow = v
end, 0.1, 0.5, 0.02, "%.2f s")
noteRow(bugTrigBody, "floating BUG button: drag to move, single tap runs the glitch after tap window, tap N times fast to lock / unlock its position (shows LB).")

-- floating icon + macro trigger ---------------------------------------

local icon = inst("TextButton", {
    Name = "Icon",
    Size = UDim2.fromOffset(48, 48),
    Position = UDim2.fromOffset(16, 16),
    BackgroundColor3 = Theme.panel,
    Text = "",
    AutoButtonColor = false,
    ZIndex = 50,
}, screen)
corner(icon, 13)
stroke(icon, Theme.accent, 1.5)
label(icon, "PVP", {
    Size = UDim2.fromScale(1, 1),
    Font = Enum.Font.GothamBlack,
    TextSize = 14,
    TextColor3 = Theme.accent,
    TextXAlignment = Enum.TextXAlignment.Center,
    ZIndex = 51,
})
makeDraggable(icon, icon, function()
    setWindowVisible(not window.Visible)
end)
makeDraggable(header, window, nil)

local triggerButtons = {}

refreshTriggers = function()
    for _, tb in ipairs(triggerButtons) do
        local tc = tb.cfg
        local btn = tb.btn
        btn.Visible = tc.visible ~= false
        if macro.recording == tc.slot then
            btn.Text = "REC"
            btn.TextColor3 = Theme.accent
            tb.stroke.Color = Theme.accent
        elseif tc.locked then
            btn.Text = "L" .. tostring(tc.slot)
            btn.TextColor3 = Theme.text
            tb.stroke.Color = Theme.dim
        else
            btn.Text = "M" .. tostring(tc.slot)
            btn.TextColor3 = Theme.dim
            tb.stroke.Color = Theme.stroke
        end
    end
end

rebuildTriggers = function()
    for _, tb in ipairs(triggerButtons) do
        if tb.tapThread then
            pcall(task.cancel, tb.tapThread)
        end
        tb.btn:Destroy()
    end
    table.clear(triggerButtons)

    for _, tc in ipairs(Config.macro.triggers) do
        local x = tonumber(tc.x) or 20
        local y = tonumber(tc.y) or 300
        local btn = inst("TextButton", {
            Name = "MacroTrigger",
            Size = UDim2.fromOffset(52, 52),
            Position = UDim2.fromOffset(x, y),
            BackgroundColor3 = Theme.panel,
            Text = "M1",
            Font = Enum.Font.GothamBold,
            TextSize = 14,
            TextColor3 = Theme.dim,
            AutoButtonColor = false,
            ZIndex = 55,
        }, screen)
        corner(btn, 26)
        local btnStroke = stroke(btn, Theme.stroke, 1.5)
        local tb = { cfg = tc, btn = btn, stroke = btnStroke, taps = 0, tapThread = nil }
        table.insert(triggerButtons, tb)

        local dragging, dragStart, startPos, moved = false, nil, nil, 0
        btn.InputBegan:Connect(function(input)
            if dragging then
                return
            end
            if input.UserInputType ~= Enum.UserInputType.MouseButton1
                and input.UserInputType ~= Enum.UserInputType.Touch then
                return
            end
            dragging = true
            dragStart = input.Position
            startPos = btn.Position
            moved = 0
            input.Changed:Connect(function()
                if not dragging or input.UserInputState ~= Enum.UserInputState.End then
                    return
                end
                dragging = false
                if moved > 6 then
                    tc.x = btn.Position.X.Offset
                    tc.y = btn.Position.Y.Offset
                    return
                end
                tb.taps = tb.taps + 1
                if tb.tapThread then
                    pcall(task.cancel, tb.tapThread)
                    tb.tapThread = nil
                end
                if tb.taps >= (tonumber(Config.macro.tapCount) or 2) then
                    tb.taps = 0
                    tc.locked = not tc.locked
                    refreshTriggers()
                    if refreshTriggerRows then
                        refreshTriggerRows()
                    end
                    notify(tc.locked and ("trigger locked (slot " .. tostring(tc.slot) .. ")") or "trigger unlocked")
                    return
                end
                tb.tapThread = task.delay(tonumber(Config.macro.tapWindow) or 0.25, function()
                    tb.tapThread = nil
                    tb.taps = 0
                    if Config.macro.tapAction == "Record" then
                        if macro.recording then
                            recordStop()
                        else
                            recordStart(tc.slot)
                        end
                    elseif not playSlot(tc.slot) then
                        notify("slot " .. tostring(tc.slot) .. " empty or busy")
                    end
                    refreshTriggers()
                end)
            end)
        end)
        btn.InputChanged:Connect(function(input)
            if not dragging or tc.locked then
                return
            end
            if input.UserInputType ~= Enum.UserInputType.MouseMovement
                and input.UserInputType ~= Enum.UserInputType.Touch then
                return
            end
            local delta = input.Position - dragStart
            moved = math.max(moved, math.abs(delta.X) + math.abs(delta.Y))
            btn.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end)
    end
    refreshTriggers()
    isOverOwnGui = function(pos)
        local px, py = pos.X, pos.Y
        local function inside(obj)
            if not obj or not obj.Visible then
                return false
            end
            local ap = obj.AbsolutePosition
            local as = obj.AbsoluteSize
            return px >= ap.X and px <= ap.X + as.X and py >= ap.Y and py <= ap.Y + as.Y
        end
        if inside(window) or inside(icon) or inside(bugTrigger) then
            return true
        end
        for _, tb in ipairs(triggerButtons) do
            if inside(tb.btn) then
                return true
            end
        end
        return false
    end
end

addTrigger = function()
    if #Config.macro.triggers >= 8 then
        notify("max 8 triggers")
        return
    end
    local n = #Config.macro.triggers + 1
    table.insert(Config.macro.triggers, {
        x = 70 + (n - 1) * 6,
        y = 220 + (n - 1) * 58,
        slot = activeSlotIndex(),
        visible = true,
        locked = false,
    })
    rebuildTriggers()
    if refreshTriggerRows then
        refreshTriggerRows()
    end
    notify("trigger added -> slot " .. activeSlotIndex())
end

rebuildTriggers()

-- zone overlay ---------------------------------------------------------

local zoneCircle = inst("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Visible = false,
    ZIndex = 15,
}, screen)
inst("UICorner", { CornerRadius = UDim.new(1, 0) }, zoneCircle)
local zoneCircleStroke = inst("UIStroke", { Color = Theme.accent, Thickness = 1, Transparency = 0.45 }, zoneCircle)

local zoneBox = inst("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Visible = false,
    ZIndex = 15,
}, screen)
local zoneBoxStroke = inst("UIStroke", { Color = Theme.accent, Thickness = 1, Transparency = 0.45 }, zoneBox)

local watermark = inst("TextLabel", {
    AnchorPoint = Vector2.new(1, 1),
    Position = UDim2.new(1, -10, 1, -10),
    Size = UDim2.fromOffset(300, 16),
    BackgroundTransparency = 1,
    Font = Enum.Font.Code,
    TextSize = 11,
    TextColor3 = Theme.dim,
    TextXAlignment = Enum.TextXAlignment.Right,
    Text = "",
    ZIndex = 60,
}, screen)

local function updateZone()
    local cfg, color
    if aimActive() then
        cfg = Config.aim
        color = Theme.accent
    elseif silentActive() then
        cfg = Config.silent
        color = Theme.accent
    end
    if not cfg then
        zoneCircle.Visible = false
        zoneBox.Visible = false
        return
    end
    local radius = math.max(cfg.zone, 1)
    local circle = cfg.zoneShape == "Circle"
    zoneCircle.Visible = circle
    zoneBox.Visible = not circle
    if circle then
        zoneCircle.Size = UDim2.fromOffset(radius * 2, radius * 2)
        zoneCircleStroke.Color = color
    else
        zoneBox.Size = UDim2.fromOffset(radius * 2, radius * 2)
        zoneBoxStroke.Color = color
    end
end

-- input ----------------------------------------------------------------

local function setKeyState(cfg, state, key, down)
    if key == keyFromName(cfg.key) then
        if cfg.mode == "Hold" then
            state.hold = down
        elseif down and cfg.mode == "Toggle" then
            state.toggled = not state.toggled
        end
    end
end

local function handleKey(input, down)
    if pendingKeybind then
        if down and input.UserInputType == Enum.UserInputType.Keyboard then
            pendingKeybind.set(input.KeyCode.Name)
            pendingKeybind.btn.Text = input.KeyCode.Name
            pendingKeybind = nil
        end
        return
    end
    if not down then
        setKeyState(Config.aim, aimState, input.KeyCode, false)
        setKeyState(Config.silent, silentState, input.KeyCode, false)
        return
    end
    if UIS:GetFocusedTextBox() then
        return
    end
    if input.KeyCode == keyFromName(Config.ui.key) then
        setWindowVisible(not window.Visible)
        return
    end
    setKeyState(Config.aim, aimState, input.KeyCode, true)
    setKeyState(Config.silent, silentState, input.KeyCode, true)
end

UIS.InputBegan:Connect(function(input, gameProcessed)
    if bugHandleCapture(input) then
        return
    end
    recordEvent(input, true)
    if gameProcessed then
        return
    end
    handleKey(input, true)
end)

UIS.InputEnded:Connect(function(input)
    recordEvent(input, false)
    if input.UserInputType == Enum.UserInputType.Keyboard then
        handleKey(input, false)
    end
end)

-- persistence ----------------------------------------------------------

local function saveConfig()
    if type(writefile) ~= "function" then
        notify("executor has no writefile")
        return
    end
    local ok = pcall(function()
        if type(makefolder) == "function" and type(isfolder) == "function" and not isfolder(DIR) then
            makefolder(DIR)
        end
        writefile(CONFIG_FILE, HttpService:JSONEncode(Config))
    end)
    notify(ok and "config saved" or "config save failed")
end

local function loadConfig()
    if type(readfile) ~= "function" or type(isfile) ~= "function" then
        notify("executor has no readfile")
        return
    end
    if not isfile(CONFIG_FILE) then
        notify("no config file")
        return
    end
    local ok, raw = pcall(readfile, CONFIG_FILE)
    if not ok or type(raw) ~= "string" then
        notify("config read failed")
        return
    end
    local okDecode, decoded = pcall(function()
        return HttpService:JSONDecode(raw)
    end)
    if not okDecode or type(decoded) ~= "table" then
        notify("config malformed")
        return
    end
    mergeDefaults(decoded, DEFAULTS)
    Config = decoded
    if bugTrigger then
        bugTrigger.Position = UDim2.fromOffset(
            tonumber(Config.bug.triggerX) or 84,
            tonumber(Config.bug.triggerY) or 300
        )
    end
    bugState.taps = 0
    if bugState.tapThread then
        pcall(task.cancel, bugState.tapThread)
        bugState.tapThread = nil
    end
    if Config.silent.enabled then
        installSilentHook()
        installMouseHook()
    end
    refreshUi()
    if rebuildTriggers then
        rebuildTriggers()
    end
    if refreshTriggerRows then
        refreshTriggerRows()
    end
    refreshBugTrigger()
    notify("config loaded")
end

headerButton("save", -142, saveConfig)
headerButton("load", -94, loadConfig)

-- loops ----------------------------------------------------------------

Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    if Workspace.CurrentCamera then
        Camera = Workspace.CurrentCamera
    end
end)

Players.PlayerRemoving:Connect(function(plr)
    local e = espEntries[plr]
    if e then
        e.box:Destroy()
        e.tracer:Destroy()
        if e.highlight then
            e.highlight:Destroy()
        end
        espEntries[plr] = nil
    end
    friendCache[plr.UserId] = nil
end)

RunService:BindToRenderStep("BloxFruitsPvP_Aim", Enum.RenderPriority.Last.Value, function(dt)
    if not Camera or Camera ~= Workspace.CurrentCamera then
        Camera = Workspace.CurrentCamera
    end
    if not Camera then
        return
    end
    pcall(stepAim, dt)
    updateZone()
end)

task.spawn(function()
    local last = 0
    while true do
        task.wait(1 / 30)
        if not Camera then
            Camera = Workspace.CurrentCamera
        end
        if Camera then
            updateESP()
        end
        last = last + 1 / 30
        if last >= 0.5 then
            last = 0
            if refreshTriggers then
                refreshTriggers()
            end
            refreshBugTrigger()
            for _, entry in ipairs(statusDots) do
                local on = entry.get and entry.get()
                entry.dot.BackgroundColor3 = on and Theme.accent or Theme.dim
            end
            watermark.Text = string.format(
                "bf-panel  aim:%s  silent:%s  esp:%s  macro:%d  bug:%s",
                Config.aim.enabled and "on" or "off",
                Config.silent.enabled and "on" or "off",
                Config.esp.enabled and "on" or "off",
                slotEventCount(),
                bugState.running and "run" or (Config.bug.enabled and "on" or "off")
            )
        end
    end
end)

Workspace.DescendantAdded:Connect(function(d)
    if not Config.lag.keepStrip then
        return
    end
    if Config.lag.effects and EFFECT_CLASSES[d.ClassName] then
        pcall(function()
            d.Enabled = false
        end)
    elseif Config.lag.lights and d:IsA("Light") then
        pcall(function()
            d.Enabled = false
        end)
    elseif Config.lag.decals and (d:IsA("Decal") or d:IsA("Texture")) then
        pcall(function()
            d.Transparency = 1
        end)
    elseif Config.lag.partShadows and d:IsA("BasePart") then
        pcall(function()
            d.CastShadow = false
        end)
    end
end)

-- boot -----------------------------------------------------------------

if Config.silent.enabled then
    installSilentHook()
    installMouseHook()
end
if Config.lag.quality then
    setQuality(true)
end
if Config.lag.shadows then
    setShadows(true)
end
if Config.lag.postfx then
    setPostFX(true)
end
if Config.lag.terrain then
    setTerrain(true)
end
if Config.lag.effects then
    setEffects(true)
end
if Config.lag.lights then
    setLights(true)
end
if Config.lag.decals then
    setDecals(true)
end
if Config.lag.partShadows then
    setPartShadows(true)
end
if Config.lag.fpsCap > 0 then
    applyFpsCap()
end
if refreshTriggerRows then
    refreshTriggerRows()
end
refreshUi()
refreshBugTrigger()

selectTab("pvp")
notify("panel loaded  (" .. Config.ui.key .. " toggles menu)")
