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
        enabled = false, key = "Q", mode = "Hold", part = "Head",
        zoneShape = "Circle", zone = 160, maxDistance = 260,
        smoothing = 16, prediction = false, speed = 300,
        teamCheck = true, friendCheck = false, wallCheck = false,
    },
    silent = {
        enabled = false, key = "E", mode = "Hold", part = "Head",
        zoneShape = "Circle", zone = 160, maxDistance = 300,
        teamCheck = true, wallCheck = false,
    },
    esp = {
        enabled = true, box = true, name = true, health = true,
        distance = true, tracer = false, highlight = true,
        throughWalls = true, maxDistance = 450, teamCheck = true,
    },
    lag = {
        quality = false, effects = false, postfx = false,
        shadows = false, fpsCap = 0,
    },
    macro = {
        speed = 1, loop = false, loopDelay = 0.1,
        tapCount = 2, tapWindow = 0.22, tapAction = "Play",
        triggerVisible = true, triggerLocked = false,
        triggerX = 20, triggerY = 300,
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
    btn.MouseButton1Click:Connect(function()
        local idx = table.find(options, get()) or 0
        local nxt = options[(idx % #options) + 1]
        set(nxt)
        btn.Text = tostring(nxt)
    end)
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
local macro = { events = {}, recording = false, playing = false, start = 0 }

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

local lagStores = { quality = {}, effects = {}, postfx = {}, shadows = {} }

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
                or child:IsA("DepthOfFieldEffect") then
                remember(lagStores.postfx, child, "Enabled")
                pcall(function()
                    child.Enabled = false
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
        pcall(function()
            Lighting.GlobalShadows = false
            Lighting.FogEnd = 400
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

-- macro engine ---------------------------------------------------------

local function recordStart()
    if macro.recording then
        return
    end
    macro.events = {}
    macro.recording = true
    macro.start = os.clock()
    notify("recording")
end

local function recordStop()
    if not macro.recording then
        return
    end
    macro.recording = false
    notify("recorded " .. #macro.events .. " events")
end

local function recordEvent(input, down)
    if not macro.recording then
        return
    end
    if UIS:GetFocusedTextBox() then
        return
    end
    local t = os.clock() - macro.start
    if input.UserInputType == Enum.UserInputType.Keyboard then
        table.insert(macro.events, { t = t, down = down, kind = "Key", code = input.KeyCode.Name })
    elseif input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
        table.insert(macro.events, {
            t = t, down = down, kind = "Pointer",
            x = input.Position.X, y = input.Position.Y,
        })
    end
end

local function fireEvent(e)
    if e.kind == "Key" then
        local kc = keyFromName(e.code)
        if kc then
            pcall(function()
                VIM:SendKeyEvent(e.down, kc, false, game)
            end)
        end
    else
        pcall(function()
            VIM:SendMouseButtonEvent(e.x, e.y, 0, e.down, 1, game)
        end)
    end
end

local function playMacro()
    if macro.playing or #macro.events == 0 then
        return
    end
    macro.playing = true
    task.spawn(function()
        local cfg = Config.macro
        repeat
            local t0 = os.clock()
            local i = 1
            while i <= #macro.events and macro.playing do
                local e = macro.events[i]
                local due = e.t / math.max(cfg.speed, 0.1)
                local now = os.clock() - t0
                if due > now then
                    task.wait(due - now)
                end
                if not macro.playing then
                    break
                end
                fireEvent(e)
                i = i + 1
            end
            if cfg.loop and macro.playing then
                task.wait(math.max(cfg.loopDelay, 0))
            end
        until not cfg.loop or not macro.playing
        macro.playing = false
    end)
end

local function stopMacro()
    macro.playing = false
end

local function saveMacro()
    if type(writefile) ~= "function" then
        notify("executor has no writefile")
        return
    end
    local ok = pcall(function()
        if type(makefolder) == "function" and type(isfolder) == "function" and not isfolder(DIR) then
            makefolder(DIR)
        end
        writefile(MACRO_FILE, HttpService:JSONEncode({ events = macro.events }))
    end)
    notify(ok and "macro saved" or "macro save failed")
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
    if not okDecode or type(decoded) ~= "table" or type(decoded.events) ~= "table" then
        notify("macro file malformed")
        return
    end
    macro.events = decoded.events
    notify("macro loaded: " .. #macro.events .. " events")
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
            silentState.targetPos = part and part.Position or nil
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
            if silentState.targetPos and self == Camera then
                local method = getnamecallmethod()
                if method == "ScreenPointToRay" or method == "ViewportPointToRay" then
                    local origin = Camera.CFrame.Position
                    local dir = silentState.targetPos - origin
                    if dir.Magnitude > 0.01 then
                        return Ray.new(origin, dir.Unit * 1000)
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
            if self == mouse and silentState.targetPos then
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
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = target.Position
            moved = 0
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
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

local function addTab(name, text)
    local btn = inst("TextButton", {
        Size = UDim2.new(0.333, -4, 1, 0),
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
            installMouseHook()
        else
            notify("executor has no hookmetamethod")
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
noteRow(silentBody, "hook: " .. tostring(hookReady) .. "  mouse: " .. tostring(mouseHookReady)
    .. "  (spoofs ScreenPointToRay / ViewportPointToRay / mouse.Hit)")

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
toggleRow(gfxBody, "shadows off + fog 400", function()
    return Config.lag.shadows
end, function(v)
    Config.lag.shadows = v
    setShadows(v)
end)
noteRow(gfxBody, "client-side only. server lag stays.")

local fxBody = section(lagPage, "effects", function()
    return Config.lag.effects
end)
toggleRow(fxBody, "strip particles / beams / trails", function()
    return Config.lag.effects
end, function(v)
    Config.lag.effects = v
    setEffects(v)
end)
toggleRow(fxBody, "remove post fx (blur / bloom / rays / dof)", function()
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

local recBody = section(macroPage, "record", function()
    return macro.recording
end)
buttonRow(recBody, "record / stop", function()
    if macro.recording then
        recordStop()
    else
        recordStart()
    end
end)
buttonRow(recBody, "play", function()
    playMacro()
end)
buttonRow(recBody, "stop playback", function()
    stopMacro()
end)
noteRow(recBody, "records keyboard + clicks/taps, timestamps relative to start.")

local playBody = section(macroPage, "playback", function()
    return macro.playing
end)
sliderRow(playBody, "speed", function()
    return Config.macro.speed
end, function(v)
    Config.macro.speed = v
end, 0.5, 4, 0.25, "%.2fx")
toggleRow(playBody, "loop", function()
    return Config.macro.loop
end, function(v)
    Config.macro.loop = v
end)
sliderRow(playBody, "loop delay", function()
    return Config.macro.loopDelay
end, function(v)
    Config.macro.loopDelay = v
end, 0, 2, 0.05, "%.2f s")

local trigBody = section(macroPage, "trigger button", function()
    return Config.macro.triggerVisible
end)
toggleRow(trigBody, "visible", function()
    return Config.macro.triggerVisible
end, function(v)
    Config.macro.triggerVisible = v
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
noteRow(trigBody, "drag to move. tap N times fast to lock / unlock position. single tap runs the action after the window.")

local storeBody = section(macroPage, "storage", function()
    return false
end)
buttonRow(storeBody, "save macro", saveMacro)
buttonRow(storeBody, "load macro", loadMacro)
buttonRow(storeBody, "clear macro", function()
    macro.events = {}
    notify("macro cleared")
end)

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

local trigger = inst("TextButton", {
    Name = "MacroTrigger",
    Size = UDim2.fromOffset(52, 52),
    Position = UDim2.fromOffset(Config.macro.triggerX, Config.macro.triggerY),
    BackgroundColor3 = Theme.panel,
    Text = "M",
    Font = Enum.Font.GothamBold,
    TextSize = 15,
    TextColor3 = Theme.dim,
    AutoButtonColor = false,
    Visible = Config.macro.triggerVisible,
    ZIndex = 55,
}, screen)
corner(trigger, 26)
local triggerStroke = stroke(trigger, Theme.stroke, 1.5)

local function refreshTrigger()
    trigger.Visible = Config.macro.triggerVisible
    if macro.recording then
        trigger.Text = "REC"
        trigger.TextColor3 = Theme.accent
        triggerStroke.Color = Theme.accent
    elseif Config.macro.triggerLocked then
        trigger.Text = "L"
        trigger.TextColor3 = Theme.text
        triggerStroke.Color = Theme.dim
    else
        trigger.Text = "M"
        trigger.TextColor3 = Theme.dim
        triggerStroke.Color = Theme.stroke
    end
end

local tapThread = nil
local tapCount = 0

local function toggleTriggerLock()
    Config.macro.triggerLocked = not Config.macro.triggerLocked
    refreshTrigger()
    notify(Config.macro.triggerLocked and "trigger locked" or "trigger unlocked")
end

local function onTriggerTap()
    tapCount = tapCount + 1
    if tapThread then
        task.cancel(tapThread)
        tapThread = nil
    end
    if tapCount >= Config.macro.tapCount then
        tapCount = 0
        toggleTriggerLock()
        return
    end
    tapThread = task.delay(Config.macro.tapWindow, function()
        tapThread = nil
        tapCount = 0
        if Config.macro.tapAction == "Record" then
            if macro.recording then
                recordStop()
            else
                recordStart()
            end
        else
            playMacro()
        end
        refreshTrigger()
    end)
end

do
    local dragging, dragStart, startPos, moved = false, nil, nil, 0
    trigger.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
            and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        dragging = true
        dragStart = input.Position
        startPos = trigger.Position
        moved = 0
        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then
                dragging = false
                if moved > 6 then
                    Config.macro.triggerX = trigger.Position.X.Offset
                    Config.macro.triggerY = trigger.Position.Y.Offset
                else
                    onTriggerTap()
                end
            end
        end)
    end)
    trigger.InputChanged:Connect(function(input)
        if not dragging or Config.macro.triggerLocked then
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement
            and input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        local delta = input.Position - dragStart
        moved = math.max(moved, math.abs(delta.X) + math.abs(delta.Y))
        trigger.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y
        )
    end)
end

refreshTrigger()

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
    refreshTrigger()
    notify("config loaded (reopen menu)")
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

RunService.RenderStepped:Connect(function(dt)
    if not Camera or Camera ~= Workspace.CurrentCamera then
        Camera = Workspace.CurrentCamera
    end
    if not Camera then
        return
    end
    stepAim(dt)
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
            refreshTrigger()
            for _, entry in ipairs(statusDots) do
                local on = entry.get and entry.get()
                entry.dot.BackgroundColor3 = on and Theme.accent or Theme.dim
            end
            watermark.Text = string.format(
                "bf-panel  aim:%s  silent:%s  esp:%s  macro:%d",
                Config.aim.enabled and "on" or "off",
                Config.silent.enabled and "on" or "off",
                Config.esp.enabled and "on" or "off",
                #macro.events
            )
        end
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
if Config.lag.effects then
    setEffects(true)
end
if Config.lag.fpsCap > 0 then
    applyFpsCap()
end

selectTab("pvp")
notify("panel loaded  (" .. Config.ui.key .. " toggles menu)")
