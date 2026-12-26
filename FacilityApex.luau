--[[
    FACILITY APEX  -  strongest-form combat suite for the Facility (SCP) game
    Reverse-engineered against placeId 74839905851803, universe 10769201300.

    What is real here (verified live through ScriptBlox):
      * ESP / 3D boxes / health bars / team + ability readout for every player
      * Camera aimbot (lock onto the closest enemy to the crosshair)
      * Silent aim: rewrites the aim vector of this game's own NewGear / ability
        remotes (Fire, Throw, CryoStart, BeamPower, Nuke, Overheat, ...) to the
        target's head. Server still validates ownership, range and cooldowns.
      * Triggerbot (needs an executor that exposes mouse1click)
      * Auto-Rampager: when the account legitimately owns Size Manipulation and
        has RampagerUnlocked, transforms on cooldown and drives Stomp/Bash.
      * Auto-Nuke: when the account owns Nuke, launches a blast at the nearest
        enemy as soon as the server cooldown is ready (opt-in, default OFF).
      * F8 "Apex Strike" manual strongest-available-ability trigger.
      * F9 one-click redeem of all four built-in codes (self only).

    What is NOT possible (tested, server rejects it):
      forging MyAbility / Rampager / Nuke / DevMenu / StaffShop purchases /
      Inject on self / ProfileEvent attribute injection. Those checks run on
      the server, so this script only automates what the account already owns.

    v2.0: draggable four-tab UI, animated switches, sliders, persistent
          keybind editor, server-state dashboard and local data overrides
          (fullbright, WalkSpeed, JumpPower - client side only).
    v2.1: clean compact ESP (enemy-only by default, 120-stud range, max 6
          nearest tags, each info field individually toggleable); full input
          rebinding for every keyboard key including Esc plus mouse left /
          right / middle buttons, stored as canonical Key:/Mouse: tokens.
    v2.2: persistent parameter settings - automatic save on every change,
          explicit Save Now, three save slots (save / overwrite / load) and
          Restore Defaults. Presets include every toggle, slider and key bind
          and live inside FacilityApexConfig.json -> presets.
    v2.3: added client-side Noclip, Fly (PlatformStand + BodyVelocity),
          Door Bypass and Fridge Bypass; five tabs became bilingual Chinese +
          English labels.
    v2.4: removed Noclip and Fridge Bypass (ineffective / server-rejected).
          Kept Fly and Door Bypass. Door Bypass now has default hotkey B and
          stays fully rebindable to any keyboard key or mouse button.
    v2.5: faction-aware combat filter (Security Officer + Scientist +
          Administrative Department are allies), wall check (no aiming through
          walls), unified crosshair-nearest target for Aimbot + Silent Aim,
          extended silent-aim rules for superpowers, and Infinite Energy
          (local heat/stamina lock - best effort against server authority).
    v2.5.1: tag all UI objects with Overlay=true so CameraLockClient.checkMenus()
            no longer treats our control panel as an open menu, restoring the
            game's automatic mouse-lock / crosshair aiming state when equipping
            a weapon or activating an ability.
    v2.5.2: silent-aim fix for SecurityGear weapons (M16A4 / Glock 19 /
            Breacher / Taser): GearAction.Fire sends a table of pellet direction
            vectors (arg3, sometimes arg4) instead of a Vector3 endpoint.
            Added GearAction Fire (dirList) and Tase rules with muzzle origin.
    v2.5.3: Fly Rotate - character yaw follows camera while flying; extra
            namecall hook counters (silentSeen/silentCalls/silentHits) for
            diagnosing silent-aim interception.
    v2.5.4: separate Silent FOV slider (default 420px) so silent aim acquires
            targets outside the tighter camera-lock FOV (190px).
    v2.5.5: visual, freely adjustable Silent Aim range circle (cyan ring with
            draggable edge handle, [ / ] hotkeys, Shift+Wheel, slider).
    v2.5.6: silent-aim hit judgement: rewrite GearAction.Pitch to match the
            silent target and align replicated HumanoidRootPart yaw to the
            target after FacilityCameraLock (camera untouched), so server-side
            look-direction checks agree with the rewritten fire vector.
    v2.5.7: removed ineffective God Mode. Staff Alliance is now enforced
            independently of Team Filter so silent aim can never lock
            Scientist / Security Officer / Administrative Department allies.

    Default hotkeys (all rebindable in the Keys tab):
      F1 menu | F2 ESP | RightShift aimbot | RightAlt silent aim
      RightCtrl triggerbot | F5/F6 FOV | F8 Apex Strike | F9 codes | B Door Bypass
]]

-- Stop a previous instance if the script is re-executed.
do
    local ok, env = pcall(function()
        return (typeof(getgenv) == "function" and getgenv()) or _G
    end)
    local old = ok and env and env.FacilityApex
    if old and type(old.stop) == "function" then
        pcall(old.stop)
    end
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = workspace
local LP = Players.LocalPlayer

local Facility = ReplicatedStorage:FindFirstChild("Facility")
local Remotes = Facility and Facility:FindFirstChild("Remotes")
if not Remotes then
    warn("[FacilityApex] This game does not expose ReplicatedStorage.Facility.Remotes")
    return
end
local FacilityConfig = nil
pcall(function()
    local cfg = Facility:FindFirstChild("Config")
    if cfg then
        FacilityConfig = require(cfg)
    end
end)

local ACCENT = Color3.fromRGB(255, 152, 64)
local GREEN = Color3.fromRGB(96, 232, 150)
local GREY = Color3.fromRGB(150, 156, 172)
local WHITE = Color3.fromRGB(236, 238, 244)
local PANEL = Color3.fromRGB(15, 17, 24)
local ROW = Color3.fromRGB(25, 29, 40)
local ROW_ON = Color3.fromRGB(42, 35, 28)
local DEEP = Color3.fromRGB(10, 12, 18)
local LINE = Color3.fromRGB(48, 54, 70)
local RED = Color3.fromRGB(255, 100, 100)
local CYAN = Color3.fromRGB(92, 200, 255)

local ACTION_DEFS = {
    { key = "menu", label = "显示 / 隐藏菜单", desc = "切换整个控制面板", default = "Key:F1" },
    { key = "esp", label = "ESP 透视", desc = "玩家高亮、血量与能力标签", default = "Key:F2" },
    { key = "aimbot", label = "Aimbot 锁头", desc = "相机自动锁定准星最近敌人", default = "Key:RightShift" },
    { key = "silent", label = "Silent Aim 静默弹道", desc = "改写枪械/技能的瞄准坐标", default = "Key:RightAlt" },
    { key = "trigger", label = "Triggerbot 自动开火", desc = "目标进入视野圈后自动点击左键", default = "Key:RightControl" },
    { key = "teamCheck", label = "Team Filter 队伍过滤", desc = "忽略同队玩家", default = nil },
    { key = "staffAlliance", label = "Staff Alliance 警科管同盟", desc = "警察/科学家/管理员视为同一阵营", default = nil },
    { key = "wallCheck", label = "Wall Check 隔墙不瞄", desc = "只锁定与你之间无墙遮挡的目标", default = nil },
    { key = "energyLock", label = "Infinite Energy 无限能量", desc = "锁定本地热量与耐力不消耗", default = nil },
    { key = "autoRampage", label = "Auto Rampager 自动狂暴", desc = "真实解锁后自动变身/踩踏/冲撞", default = nil },
    { key = "autoNuke", label = "Auto Nuke 自动核爆", desc = "真实持有 Nuke 时自动轰炸", default = nil },
    { key = "fullbright", label = "Fullbright 本地夜视", desc = "本地提高亮度并关闭雾气", default = nil },
    { key = "fly", label = "Fly 飞行", desc = "PlatformStand 悬停飞行", default = nil },
    { key = "flyRotate", label = "Fly Rotate 飞行跟随视角", desc = "飞行时角色朝向随视角转动", default = nil },
    { key = "doorBypass", label = "Door Bypass 无卡开门", desc = "默认 B；可自定义任意键/鼠标键", default = "Key:B" },
    { key = "apex", label = "Apex Strike 天启处决", desc = "释放当前最强已拥有能力", default = "Key:F8" },
    { key = "redeem", label = "兑换全部礼包码", desc = "依次兑换四个内置礼包码", default = "Key:F9" },
    { key = "fovDown", label = "瞄准视野 -10", desc = "缩小 Aimbot FOV", default = "Key:F5" },
    { key = "fovUp", label = "瞄准视野 +10", desc = "放大 Aimbot FOV", default = "Key:F6" },
    { key = "silentFovDown", label = "静默视野 -20", desc = "缩小 Silent Aim 范围圈", default = "Key:LeftBracket" },
    { key = "silentFovUp", label = "静默视野 +20", desc = "放大 Silent Aim 范围圈", default = "Key:RightBracket" },
    { key = "showSilentRing", label = "Silent Ring 静默范围圈", desc = "显示可自由调节的静默范围圈", default = nil },
}

local DEFAULT_KEYS = {}
local ACTION_KEYS = {}
for _, def in ipairs(ACTION_DEFS) do
    ACTION_KEYS[def.key] = true
    if def.default then
        DEFAULT_KEYS[def.key] = def.default
    end
end

local state = {
    running = true,
    esp = true,
    espTeammates = false,
    espRange = 120,
    espLimit = 6,
    showName = true,
    showTeam = false,
    showDistance = true,
    showHealthBar = true,
    showHPText = false,
    showAbility = false,
    showHighlight = true,
    aimbot = false,
    silent = true,
    trigger = false,
    teamCheck = true,
    staffAlliance = true,
    wallCheck = true,
    energyLock = false,
    autoRampage = true,
    autoNuke = false,
    fov = 190,
    silentFov = 420,
    showSilentRing = true,
    smooth = 0.6,
    fullbright = false,
    speedEnabled = false,
    speedValue = 16,
    jumpEnabled = false,
    jumpValue = 80,
    fly = false,
    flyRotate = true,
    flySpeed = 24,
    doorBypass = false,
    keys = table.clone(DEFAULT_KEYS),
    activeTab = "Combat",
    keyCapture = nil,
    currentTarget = nil,
    lastError = nil,
    notice = nil,
    espCount = 0,
    espCandidates = 0,
    stats = { Strength = nil, Speed = nil, Resistance = nil, Version = nil },
    statsUpdated = 0,
}

local BOOLEAN_FIELDS = {
    "esp", "espTeammates", "showName", "showTeam", "showDistance", "showHealthBar",
    "showHPText", "showAbility", "showHighlight",
    "aimbot", "silent", "trigger", "teamCheck", "staffAlliance", "wallCheck", "energyLock", "flyRotate", "showSilentRing",
    "autoRampage", "autoNuke",
    "fullbright", "speedEnabled", "jumpEnabled",
    "fly", "doorBypass",
}
local NUMBER_FIELDS = {
    "fov", "smooth", "speedValue", "jumpValue", "espRange", "espLimit", "flySpeed",
    "silentFov",
}

-- Snapshot of factory defaults before loadConfig() mutates state.
local DEFAULT_SETTINGS = {}
for _, k in ipairs(BOOLEAN_FIELDS) do
    DEFAULT_SETTINGS[k] = state[k]
end
for _, k in ipairs(NUMBER_FIELDS) do
    DEFAULT_SETTINGS[k] = state[k]
end

local api
local connections = {}
local espCache = {}
local rows = {}
local sliders = {}
local keyRows = {}
local pages = {}
local tabButtons = {}
local oldNamecall = nil
local rewriteAimCallDebug = nil
local BIND = "FacilityApexAimCam"
local CONFIG_FILE = "FacilityApexConfig.json"

local function make(class, props, children)
    local obj = Instance.new(class)
    for k, v in pairs(props or {}) do
        if k ~= "Parent" then
            obj[k] = v
        end
    end
    for _, c in ipairs(children or {}) do
        c.Parent = obj
    end
    -- The game's UITheme script restyles every new PlayerGui descendant unless it
    -- carries this marker. Tag our objects before parenting so the panel keeps its
    -- own dark theme, contrast and font choices.
    obj:SetAttribute("_Themed", true)
    -- CameraLockClient.checkMenus() treats any large opaque visible Frame in an
    -- enabled ScreenGui without an "Overlay" attribute as an open menu and
    -- disables mouse-lock / crosshair / aiming state while a weapon or ability
    -- is active. The game's own HUD overlays all set "Overlay" = true; tagging
    -- every object we create keeps our panel from blocking the game's aim mode.
    obj:SetAttribute("Overlay", true)
    if props and props.Parent then
        obj.Parent = props.Parent
    end
    return obj
end

local function corner(obj, radius)
    return make("UICorner", { CornerRadius = UDim.new(0, radius or 8), Parent = obj })
end

local function connect(signal, fn)
    local c = signal:Connect(fn)
    table.insert(connections, c)
    return c
end

local function notify(text, duration)
    state.notice = { text = tostring(text), untilTime = os.clock() + (duration or 4) }
end

local KEY_LABELS = {
    [Enum.KeyCode.RightShift] = "RShift",
    [Enum.KeyCode.LeftShift] = "LShift",
    [Enum.KeyCode.RightAlt] = "RAlt",
    [Enum.KeyCode.LeftAlt] = "LAlt",
    [Enum.KeyCode.RightControl] = "RCtrl",
    [Enum.KeyCode.LeftControl] = "LCtrl",
    [Enum.KeyCode.Escape] = "Esc",
    [Enum.KeyCode.Backspace] = "Backspace",
    [Enum.KeyCode.PageUp] = "PageUp",
    [Enum.KeyCode.PageDown] = "PageDown",
}

local MOUSE_LABELS = {
    ["Mouse:MouseButton1"] = "鼠标左键",
    ["Mouse:MouseButton2"] = "鼠标右键",
    ["Mouse:MouseButton3"] = "鼠标中键",
    ["Mouse:MouseButton4"] = "鼠标侧键4",
    ["Mouse:MouseButton5"] = "鼠标侧键5",
    ["Key:MouseBackButton"] = "鼠标侧键",
    ["Key:MouseLeftButton"] = "鼠标左键",
    ["Key:MouseRightButton"] = "鼠标右键",
    ["Key:MouseMiddleButton"] = "鼠标中键",
}

-- Canonical binding tokens:
--   "Key:<Enum.KeyCode name>"   for keyboard (and gamepad) buttons
--   "Mouse:<UserInputType name>" for MouseButton1/2/3 (left/right/middle)
local function validateBinding(binding)
    if type(binding) ~= "string" then
        return false
    end
    local prefix, name = binding:match("^(%a+):(.+)$")
    if prefix == "Key" then
        if name == "Unknown" then
            return false
        end
        local ok, item = pcall(function()
            return Enum.KeyCode[name]
        end)
        return ok and typeof(item) == "EnumItem" and item.Name == name
    elseif prefix == "Mouse" then
        if not name:match("^MouseButton%d+$") then
            return false
        end
        local ok, item = pcall(function()
            return Enum.UserInputType[name]
        end)
        return ok and typeof(item) == "EnumItem" and item.Name == name
    end
    return false
end

local KEYCODE_TO_MOUSE = {
    MouseLeftButton = "Mouse:MouseButton1",
    MouseRightButton = "Mouse:MouseButton2",
    MouseMiddleButton = "Mouse:MouseButton3",
}

local function normalizeBinding(value)
    if value == nil then
        return nil
    end
    if type(value) == "string" then
        if value:match("^%a+:") then
            if validateBinding(value) then
                return value
            end
            return nil
        end
        -- Legacy config format: plain Enum.KeyCode name such as "F1" or "RightShift".
        local mapped = KEYCODE_TO_MOUSE[value]
        if mapped then
            return mapped
        end
        local keyToken = "Key:" .. value
        if validateBinding(keyToken) then
            return keyToken
        end
        local mouseToken = "Mouse:" .. value
        if validateBinding(mouseToken) then
            return mouseToken
        end
        return nil
    end
    if typeof(value) == "EnumItem" then
        local ok1, isKey = pcall(function()
            return value.EnumType == Enum.KeyCode
        end)
        if ok1 and isKey then
            local mapped = KEYCODE_TO_MOUSE[value.Name]
            if mapped then
                return mapped
            end
            local token = "Key:" .. value.Name
            if validateBinding(token) then
                return token
            end
        end
        local ok2, isInput = pcall(function()
            return value.EnumType == Enum.UserInputType
        end)
        if ok2 and isInput then
            local token = "Mouse:" .. value.Name
            if validateBinding(token) then
                return token
            end
        end
    end
    return nil
end

local function keyLabel(binding)
    if not binding then
        return "—"
    end
    if MOUSE_LABELS[binding] then
        return MOUSE_LABELS[binding]
    end
    if type(binding) == "string" then
        local prefix, name = binding:match("^(%a+):(.+)$")
        if prefix == "Key" then
            local ok, code = pcall(function()
                return Enum.KeyCode[name]
            end)
            if ok and typeof(code) == "EnumItem" then
                return KEY_LABELS[code] or name
            end
        elseif prefix == "Mouse" then
            return name:gsub("^MouseButton", "鼠标键")
        end
        return binding
    end
    if typeof(binding) == "EnumItem" then
        return KEY_LABELS[binding] or binding.Name
    end
    return tostring(binding)
end

local function bindingOfInput(input)
    local ut = input.UserInputType
    local utName = ut and ut.Name or ""
    if utName:match("^MouseButton%d+$") then
        -- MouseButton1 = left, MouseButton2 = right, MouseButton3 = middle.
        return "Mouse:" .. utName
    end
    if utName:match("^Mouse") or utName == "Touch" or utName == "None" then
        -- MouseMovement, MouseWheel, Touch etc. are not buttons.
        return nil
    end
    local kc = input.KeyCode
    if kc and kc ~= Enum.KeyCode.Unknown then
        local name = kc.Name
        local mapped = KEYCODE_TO_MOUSE[name]
        if mapped then
            return mapped
        end
        if name:sub(1, 5) == "Mouse" then
            return nil
        end
        return "Key:" .. name
    end
    return nil
end

local HttpService = game:GetService("HttpService")
local PRESET_SLOTS = { 1, 2, 3 }
local presetStore = {}
local lastSaveAt = nil
local lastSaveOk = nil
local refreshPresetRows = nil
local presetStatusLabel = nil

-- Capture every user-tunable parameter (booleans, sliders, key bindings).
local function snapshotSettings()
    local snap = { keys = {} }
    for _, k in ipairs(BOOLEAN_FIELDS) do
        snap[k] = state[k] == true
    end
    for _, k in ipairs(NUMBER_FIELDS) do
        snap[k] = state[k]
    end
    for action, binding in pairs(state.keys) do
        local normalized = normalizeBinding(binding)
        if normalized then
            snap.keys[action] = normalized
        end
    end
    return snap
end

-- Apply a saved snapshot onto the live state, clamping every value defensively.
local function applySettings(data)
    if type(data) ~= "table" then
        return false
    end
    local applied = false
    for _, k in ipairs(BOOLEAN_FIELDS) do
        if type(data[k]) == "boolean" then
            state[k] = data[k]
        else
            state[k] = DEFAULT_SETTINGS[k] == true
        end
        applied = true
    end
    local function num(k, min, max, round)
        if type(data[k]) == "number" and data[k] == data[k] then
            local v = math.clamp(data[k], min, max)
            if round then
                v = math.floor(v + 0.5)
            end
            state[k] = v
        else
            state[k] = DEFAULT_SETTINGS[k]
        end
        applied = true
    end
    num("fov", 60, 400, true)
    num("smooth", 0.1, 1, false)
    num("speedValue", 8, 40, true)
    num("jumpValue", 50, 220, true)
    num("espRange", 30, 1500, false)
    num("espLimit", 1, 30, true)
    num("flySpeed", 8, 80, true)
    if type(data.keys) == "table" then
        local loaded = {}
        for action, name in pairs(data.keys) do
            if type(action) == "string" and ACTION_KEYS[action] and type(name) == "string" then
                local binding = normalizeBinding(name)
                if binding then
                    loaded[action] = binding
                end
            end
        end
        -- Fill in default hotkeys for actions added after an older config was saved.
        for action, binding in pairs(DEFAULT_KEYS) do
            if loaded[action] == nil then
                loaded[action] = binding
            end
        end
        state.keys = loaded
    else
        state.keys = table.clone(DEFAULT_KEYS)
    end
    applied = true
    state.keyCapture = nil
    return applied
end

local function saveConfig()
    if typeof(writefile) ~= "function" then
        lastSaveOk = false
        if presetStatusLabel then
            presetStatusLabel.Text = "当前执行器不支持 writefile，无法保存设置"
            presetStatusLabel.TextColor3 = RED
        end
        return false
    end
    local data = snapshotSettings()
    data.activeTab = state.activeTab
    data.presets = presetStore
    local ok = pcall(function()
        writefile(CONFIG_FILE, HttpService:JSONEncode(data))
    end)
    lastSaveOk = ok
    if ok then
        lastSaveAt = os.time()
    end
    if presetStatusLabel then
        if ok then
            presetStatusLabel.Text = "自动存档：已保存 · " .. os.date("%H:%M:%S", lastSaveAt) .. " · FacilityApexConfig.json"
            presetStatusLabel.TextColor3 = GREEN
        else
            presetStatusLabel.Text = "自动存档写入失败，请检查执行器 writefile 权限"
            presetStatusLabel.TextColor3 = RED
        end
    end
    return ok
end

local function loadConfig()
    if typeof(isfile) ~= "function" or typeof(readfile) ~= "function" then
        return
    end
    local ok, raw = pcall(readfile, CONFIG_FILE)
    if not ok or type(raw) ~= "string" or raw == "" then
        return
    end
    local ok2, data = pcall(function()
        return HttpService:JSONDecode(raw)
    end)
    if not ok2 or type(data) ~= "table" then
        return
    end
    applySettings(data)
    if type(data.activeTab) == "string" and (data.activeTab == "Combat" or data.activeTab == "Visuals" or data.activeTab == "Data" or data.activeTab == "Keys" or data.activeTab == "Presets") then
        state.activeTab = data.activeTab
    end
    presetStore = {}
    if type(data.presets) == "table" then
        for _, slot in ipairs(PRESET_SLOTS) do
            local entry = data.presets[tostring(slot)] or data.presets[slot]
            if type(entry) == "table" and type(entry.settings) == "table" then
                presetStore[tostring(slot)] = {
                    savedAt = tonumber(entry.savedAt) or 0,
                    settings = entry.settings,
                }
            end
        end
    end
end

loadConfig()

local function toHex(c)
    return string.format(
        "#%02x%02x%02x",
        math.floor(math.clamp(c.R, 0, 1) * 255 + 0.5),
        math.floor(math.clamp(c.G, 0, 1) * 255 + 0.5),
        math.floor(math.clamp(c.B, 0, 1) * 255 + 0.5)
    )
end

local function esc(s)
    return (tostring(s or ""):gsub("[<>&\"]", ""))
end

local function teamColor(player)
    local ok, c = pcall(function()
        if player.TeamColor then
            return player.TeamColor.Color
        end
        return player.Team and player.Team.TeamColor.Color or ACCENT
    end)
    if ok and typeof(c) == "Color3" then
        return c
    end
    return ACCENT
end

local function aliveParts(player)
    local ch = player.Character
    if not ch then
        return nil
    end
    local hum = ch:FindFirstChildOfClass("Humanoid")
    local root = ch:FindFirstChild("HumanoidRootPart")
    local head = ch:FindFirstChild("Head") or root
    if not hum or hum.Health <= 0 or not root or not head then
        return nil
    end
    return ch, hum, root, head
end

local function myRoot()
    local ch = LP.Character
    return ch and ch:FindFirstChild("HumanoidRootPart")
end

-- Facility factions: Security Officer, Scientist and Administrative Department
-- are one staff coalition; Prisoner and Raider remain separate teams.
local STAFF_TEAMS = {
    ["Scientist"] = true,
    ["Security Officer"] = true,
    ["Administrative Department"] = true,
}

local function sameTeam(a, b)
    local ta = a and a.Team and a.Team.Name
    local tb = b and b.Team and b.Team.Name
    if not ta or not tb then
        return false
    end
    if ta == tb then
        return true
    end
    if state.staffAlliance ~= false and STAFF_TEAMS[ta] and STAFF_TEAMS[tb] then
        return true
    end
    return false
end

-- Staff Alliance is enforced unconditionally: even with Team Filter off, a
-- Security Officer / Scientist / Administrative Department player never locks
-- another member of the staff coalition.
local function isEnemyTarget(p)
    if p == LP then
        return false
    end
    local myTeam = LP.Team and LP.Team.Name
    local pTeam = p.Team and p.Team.Name
    if state.staffAlliance ~= false and myTeam and pTeam and STAFF_TEAMS[myTeam] and STAFF_TEAMS[pTeam] then
        return false
    end
    if state.teamCheck and sameTeam(p, LP) then
        return false
    end
    return true
end

-- Line-of-sight from our head to the target's head. All player characters are
-- excluded so only world geometry/walls can block the shot.
local function hasLineOfSight(targetCharacter, targetPos)
    if not state.wallCheck then
        return true
    end
    local myChar = LP.Character
    if not myChar then
        return true
    end
    local originPart = myChar:FindFirstChild("Head") or myChar:FindFirstChild("HumanoidRootPart")
    if not originPart then
        return true
    end
    local origin = originPart.Position
    local delta = targetPos - origin
    local dist = delta.Magnitude
    if dist < 0.1 then
        return true
    end
    local filter = {}
    for _, pl in ipairs(Players:GetPlayers()) do
        if pl.Character then
            table.insert(filter, pl.Character)
        end
    end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = filter
    params.RespectCanCollide = true
    params.IgnoreWater = true
    local result = Workspace:Raycast(origin, delta, params)
    if result == nil then
        return true
    end
    if targetCharacter and result.Instance:IsDescendantOf(targetCharacter) then
        return true
    end
    return result.Distance >= dist - 0.25
end

-- Returns player, aimPosition, worldDistance, screenDistance.
-- maxRadius is in pixels from the centre of the camera viewport.
-- Candidates are ordered by smallest screen distance to the crosshair first;
-- occluded candidates are skipped when Wall Check is enabled.
local function getAimTarget(maxRadius)
    local cam = Workspace.CurrentCamera
    if not cam then
        return nil
    end
    local vp = cam.ViewportSize
    local centre = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    local root = myRoot()
    local limit = maxRadius or math.huge
    local candidates = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if isEnemyTarget(p) then
            local character, hum, r, head = aliveParts(p)
            if hum and r and head then
                local pos = head.Position
                local sp, onScreen = cam:WorldToScreenPoint(pos)
                if onScreen and sp.Z > 0 then
                    local d = (Vector2.new(sp.X, sp.Y) - centre).Magnitude
                    if d <= limit then
                        table.insert(candidates, {
                            player = p,
                            character = character,
                            pos = pos,
                            world = root and (pos - root.Position).Magnitude or 0,
                            screen = d,
                        })
                    end
                end
            end
        end
    end
    table.sort(candidates, function(a, b)
        if a.screen == b.screen then
            return a.player.UserId < b.player.UserId
        end
        return a.screen < b.screen
    end)
    for _, c in ipairs(candidates) do
        if hasLineOfSight(c.character, c.pos) then
            return c.player, c.pos, c.world, c.screen
        end
    end
    return nil
end

local function nearestEnemy(maxDistance)
    local root = myRoot()
    if not root then
        return nil
    end
    local best, bestDist = nil, maxDistance or math.huge
    for _, p in ipairs(Players:GetPlayers()) do
        if isEnemyTarget(p) then
            local _, hum, r = aliveParts(p)
            if hum and r then
                local d = (r.Position - root.Position).Magnitude
                if d <= bestDist then
                    best = p
                    bestDist = d
                end
            end
        end
    end
    return best, bestDist
end

-- ============================================================================
-- GUI v2.0 - draggable four-tab window with switches, sliders and rebinding
-- ============================================================================
local toggleFeature
local refreshRows
local refreshKeyRows
local startCapture
local serverInfoLabel

local ui = make("ScreenGui", {
    Name = "FacilityApexUI",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 9990,
    Parent = LP:WaitForChild("PlayerGui"),
})
ui:SetAttribute("NoGuiScale", true)
ui:SetAttribute("Overlay", true)

local panel = make("Frame", {
    Name = "Panel",
    BackgroundColor3 = PANEL,
    BackgroundTransparency = 0.02,
    BorderSizePixel = 0,
    ClipsDescendants = true,
    Position = UDim2.fromOffset(20, 62),
    Size = UDim2.fromOffset(432, 552),
    Parent = ui,
})
corner(panel, 16)
make("UIStroke", { Color = LINE, Thickness = 1.2, Transparency = 0.15, Parent = panel })
make("Frame", {
    Name = "TopAccent",
    BackgroundColor3 = ACCENT,
    BackgroundTransparency = 0.05,
    BorderSizePixel = 0,
    Position = UDim2.fromOffset(0, 0),
    Size = UDim2.new(1, 0, 0, 3),
    Parent = panel,
})

-- Title bar / drag handle
local header = make("Frame", {
    Name = "Header",
    BackgroundTransparency = 1,
    Active = true,
    Position = UDim2.fromOffset(0, 3),
    Size = UDim2.new(1, 0, 0, 56),
    Parent = panel,
})
local logo = make("Frame", {
    Name = "Logo",
    BackgroundColor3 = ACCENT,
    BackgroundTransparency = 0.06,
    BorderSizePixel = 0,
    Position = UDim2.fromOffset(14, 11),
    Size = UDim2.fromOffset(34, 34),
    Parent = header,
})
corner(logo, 9)
make("TextLabel", {
    BackgroundTransparency = 1,
    Size = UDim2.new(1, 0, 1, 0),
    Font = Enum.Font.GothamBlack,
    TextSize = 19,
    TextColor3 = PANEL,
    Text = "A",
    Parent = logo,
})
make("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(58, 8),
    Size = UDim2.new(1, -110, 0, 23),
    Font = Enum.Font.GothamBlack,
    TextSize = 19,
    TextColor3 = WHITE,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "FACILITY APEX",
    Parent = header,
})
make("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(59, 30),
    Size = UDim2.new(1, -110, 0, 15),
    Font = Enum.Font.GothamMedium,
    TextSize = 10,
    TextColor3 = GREY,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "COMBAT SUITE v2.5.7  ·  CROSSHAIR NEAREST / TEAM SAFE",
    Parent = header,
})
local hideBtn = make("TextButton", {
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -14, 0.5, 0),
    Size = UDim2.fromOffset(32, 28),
    BackgroundColor3 = ROW,
    AutoButtonColor = true,
    BorderSizePixel = 0,
    Font = Enum.Font.GothamBold,
    TextSize = 18,
    TextColor3 = GREY,
    Text = "—",
    Parent = header,
})
corner(hideBtn, 7)
connect(hideBtn.Activated, function()
    panel.Visible = false
end)

local dragging = false
local dragStart = nil
local dragOrigin = nil
connect(header.InputBegan, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        dragOrigin = panel.Position
    end
end)
connect(UserInputService.InputChanged, function(input)
    if not dragging then
        return
    end
    if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
        local delta = input.Position - dragStart
        local cam = Workspace.CurrentCamera
        local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
        local x = math.clamp(dragOrigin.X.Offset + delta.X, -panel.AbsoluteSize.X + 110, vp.X - 90)
        local y = math.clamp(dragOrigin.Y.Offset + delta.Y, 0, vp.Y - 70)
        panel.Position = UDim2.fromOffset(x, y)
    end
end)
connect(UserInputService.InputEnded, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end)

-- Tabs
local tabBar = make("Frame", {
    Name = "Tabs",
    BackgroundColor3 = DEEP,
    BackgroundTransparency = 0.15,
    BorderSizePixel = 0,
    Position = UDim2.fromOffset(12, 62),
    Size = UDim2.new(1, -24, 0, 34),
    Parent = panel,
})
corner(tabBar, 10)
make("UIListLayout", {
    FillDirection = Enum.FillDirection.Horizontal,
    HorizontalAlignment = Enum.HorizontalAlignment.Center,
    VerticalAlignment = Enum.VerticalAlignment.Center,
    SortOrder = Enum.SortOrder.LayoutOrder,
    Padding = UDim.new(0, 4),
    Parent = tabBar,
})
local TAB_DEFS = {
    { key = "Combat", label = "战斗 Combat" },
    { key = "Visuals", label = "视觉 Visuals" },
    { key = "Data", label = "数据 Data" },
    { key = "Keys", label = "按键 Keys" },
    { key = "Presets", label = "预设 Presets" },
}
for i, def in ipairs(TAB_DEFS) do
    local btn = make("TextButton", {
        LayoutOrder = i,
        Size = UDim2.new(1 / #TAB_DEFS, -4, 0, 26),
        BackgroundColor3 = Color3.fromRGB(25, 29, 40),
        AutoButtonColor = true,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        TextColor3 = GREY,
        Text = def.label,
        Parent = tabBar,
    })
    corner(btn, 7)
    tabButtons[def.key] = btn
end

local pageCounters = {}
local function orderFor(page)
    pageCounters[page.Name] = (pageCounters[page.Name] or 0) + 1
    return pageCounters[page.Name]
end

for _, def in ipairs(TAB_DEFS) do
    local page = make("ScrollingFrame", {
        Name = def.key,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(12, 103),
        Size = UDim2.new(1, -24, 0, 368),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = ACCENT,
        ScrollBarImageTransparency = 0.25,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        Parent = panel,
    })
    make("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 6),
        Parent = page,
    })
    make("UIPadding", {
        PaddingRight = UDim.new(0, 4),
        PaddingBottom = UDim.new(0, 6),
        Parent = page,
    })
    pages[def.key] = page
end

local function selectTab(key)
    if not pages[key] then
        return
    end
    state.activeTab = key
    for name, page in pairs(pages) do
        page.Visible = name == key
    end
    for name, btn in pairs(tabButtons) do
        local active = name == key
        btn.BackgroundColor3 = active and ACCENT or Color3.fromRGB(25, 29, 40)
        btn.TextColor3 = active and Color3.fromRGB(20, 16, 12) or GREY
    end
end
for name, btn in pairs(tabButtons) do
    connect(btn.Activated, function()
        selectTab(name)
        saveConfig()
    end)
end

local function section(page, title, desc)
    local h = desc and 34 or 21
    local frame = make("Frame", {
        LayoutOrder = orderFor(page),
        Size = UDim2.new(1, 0, 0, h),
        BackgroundTransparency = 1,
        Parent = page,
    })
    make("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(2, 2),
        Size = UDim2.new(1, -4, 0, 15),
        Font = Enum.Font.GothamBlack,
        TextSize = 11,
        TextColor3 = ACCENT,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = title,
        Parent = frame,
    })
    if desc then
        make("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(2, 17),
            Size = UDim2.new(1, -4, 0, 14),
            Font = Enum.Font.GothamMedium,
            TextSize = 10,
            TextColor3 = GREY,
            TextXAlignment = Enum.TextXAlignment.Left,
            Text = desc,
            Parent = frame,
        })
    end
    return frame
end

local function createToggleRow(page, key, title, desc, hotkeyAction)
    local btn = make("TextButton", {
        LayoutOrder = orderFor(page),
        Size = UDim2.new(1, 0, 0, 46),
        BackgroundColor3 = ROW,
        AutoButtonColor = false,
        BorderSizePixel = 0,
        Text = "",
        Parent = page,
    })
    corner(btn, 9)
    local titleLabel = make("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, 5),
        Size = UDim2.new(1, -170, 0, 18),
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = WHITE,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = title,
        Parent = btn,
    })
    local descLabel = make("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, 23),
        Size = UDim2.new(1, -132, 0, 16),
        Font = Enum.Font.GothamMedium,
        TextSize = 10,
        TextColor3 = GREY,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = desc,
        Parent = btn,
    })
    local hotkeyLabel = make("TextLabel", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -67, 0.5, 0),
        Size = UDim2.fromOffset(72, 18),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        TextColor3 = GREY,
        TextXAlignment = Enum.TextXAlignment.Right,
        Text = "",
        Parent = btn,
    })
    local track = make("Frame", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -12, 0.5, 0),
        Size = UDim2.fromOffset(44, 24),
        BackgroundColor3 = Color3.fromRGB(55, 60, 75),
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Parent = btn,
    })
    corner(track, 12)
    local knob = make("Frame", {
        Position = UDim2.new(0, 3, 0.5, -9),
        Size = UDim2.fromOffset(18, 18),
        BackgroundColor3 = GREY,
        BorderSizePixel = 0,
        Parent = track,
    })
    corner(knob, 12)
    rows[key] = {
        button = btn,
        title = titleLabel,
        desc = descLabel,
        hotkey = hotkeyLabel,
        hotkeyAction = hotkeyAction,
        track = track,
        knob = knob,
    }
    connect(btn.Activated, function()
        toggleFeature(key)
    end)
end

local function createSlider(page, key, title, desc, min, max, step, fmt)
    local row = make("Frame", {
        LayoutOrder = orderFor(page),
        Size = UDim2.new(1, 0, 0, 58),
        BackgroundColor3 = ROW,
        BorderSizePixel = 0,
        Parent = page,
    })
    corner(row, 9)
    make("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, 5),
        Size = UDim2.new(1, -108, 0, 18),
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = WHITE,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = title,
        Parent = row,
    })
    local valueLabel = make("TextLabel", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -12, 5, 0),
        Size = UDim2.fromOffset(96, 18),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        TextColor3 = ACCENT,
        TextXAlignment = Enum.TextXAlignment.Right,
        Text = "",
        Parent = row,
    })
    make("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, 23),
        Size = UDim2.new(1, -24, 0, 13),
        Font = Enum.Font.GothamMedium,
        TextSize = 10,
        TextColor3 = GREY,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = desc or "",
        Parent = row,
    })
    local track = make("Frame", {
        BackgroundColor3 = DEEP,
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(12, 42),
        Size = UDim2.new(1, -24, 0, 5),
        Parent = row,
    })
    corner(track, 3)
    local fill = make("Frame", {
        BackgroundColor3 = ACCENT,
        BorderSizePixel = 0,
        Size = UDim2.fromScale(0, 1),
        Parent = track,
    })
    corner(fill, 3)
    local knob = make("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0, 0.5),
        Size = UDim2.fromOffset(13, 13),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        ZIndex = 3,
        Parent = track,
    })
    corner(knob, 12)
    local hit = make("TextButton", {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        Position = UDim2.fromOffset(0, 30),
        Size = UDim2.new(1, 0, 0, 25),
        Parent = row,
    })
    local s = {
        min = min,
        max = max,
        step = step,
        format = fmt,
        valueLabel = valueLabel,
        fill = fill,
        knob = knob,
    }
    sliders[key] = s
    local sliding = false
    local function setFromX(px)
        local ratio = math.clamp((px - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        local raw = min + ratio * (max - min)
        local val = math.floor((raw - min) / step + 0.5) * step + min
        if step >= 1 then
            val = math.floor(val + 0.5)
        else
            val = math.floor(val * 100 + 0.5) / 100
        end
        state[key] = math.clamp(val, min, max)
        refreshRows()
    end
    connect(hit.InputBegan, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            sliding = true
            setFromX(input.Position.X)
        end
    end)
    connect(UserInputService.InputChanged, function(input)
        if sliding and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            setFromX(input.Position.X)
        end
    end)
    connect(UserInputService.InputEnded, function(input)
        if sliding and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            sliding = false
            saveConfig()
        end
    end)
end

local function actionButton(page, label, bg, onClick)
    local btn = make("TextButton", {
        LayoutOrder = orderFor(page),
        Size = UDim2.new(1, 0, 0, 32),
        BackgroundColor3 = bg,
        AutoButtonColor = true,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = WHITE,
        Text = label,
        Parent = page,
    })
    corner(btn, 8)
    connect(btn.Activated, function()
        pcall(onClick)
    end)
    return btn
end

refreshRows = function()
    for key, row in pairs(rows) do
        local on = state[key] == true
        row.track.BackgroundColor3 = on and ACCENT or Color3.fromRGB(55, 60, 75)
        row.track.BackgroundTransparency = on and 0.05 or 0.15
        row.knob.Position = on and UDim2.new(1, -21, 0.5, -9) or UDim2.new(0, 3, 0.5, -9)
        row.knob.BackgroundColor3 = on and Color3.new(1, 1, 1) or GREY
        row.title.TextColor3 = on and WHITE or Color3.fromRGB(205, 210, 220)
        row.button.BackgroundColor3 = on and Color3.fromRGB(38, 33, 29) or ROW
        if row.hotkeyAction then
            local code = state.keys[row.hotkeyAction]
            row.hotkey.Text = code and ("[" .. keyLabel(code) .. "]") or ""
        else
            row.hotkey.Text = ""
        end
    end
    for key, s in pairs(sliders) do
        local v = tonumber(state[key]) or s.min
        local ratio = math.clamp((v - s.min) / math.max(s.max - s.min, 0.0001), 0, 1)
        s.valueLabel.Text = s.format(v)
        s.fill.Size = UDim2.fromScale(ratio, 1)
        s.knob.Position = UDim2.fromScale(ratio, 0.5)
    end
    if refreshKeyRows then
        refreshKeyRows()
    end
end

toggleFeature = function(key, value)
    local newValue = value
    if newValue == nil then
        newValue = not state[key]
    end
    state[key] = newValue and true or false
    refreshRows()
    saveConfig()
end

-- ============================================================================
-- Page: Combat
-- ============================================================================
local combat = pages.Combat
section(combat, "AIM & FIRE", "只作用于本人的输入/相机，不修改服务器属性")
createToggleRow(combat, "aimbot", "Aimbot · 自动锁头", "平滑转动相机，锁定视野圈内离准星最近的敌人", "aimbot")
createToggleRow(combat, "silent", "Silent Aim · 静默弹道", "开火时把枪械/技能瞄准坐标改写为目标头部", "silent")
createToggleRow(combat, "trigger", "Triggerbot · 自动开火", "目标进入视野圈后自动点击鼠标左键（需 mouse1click）", "trigger")
createToggleRow(combat, "teamCheck", "Team Filter · 队伍过滤", "忽略同队玩家，只瞄准/轰炸敌人", "teamCheck")
createToggleRow(combat, "staffAlliance", "Staff Alliance · 警/科/管同盟", "警察、科学家、管理员视为一伙，互相不瞄准", "staffAlliance")
createToggleRow(combat, "wallCheck", "Wall Check · 隔墙不瞄", "只锁定从你头部到目标之间无墙体遮挡的玩家", "wallCheck")
section(combat, "MOVEMENT · 飞行", "只修改本地物理；高速/长时间滞空可能被反作弊拉回或踢出")
createToggleRow(combat, "fly", "Fly · 飞行", "WASD 平移 · Space 上升 · LeftCtrl 下降", "fly")
createToggleRow(combat, "flyRotate", "Fly Rotate · 飞行跟随视角", "飞行时角色朝向随相机水平转动", "flyRotate")
createSlider(combat, "flySpeed", "Fly Speed · 飞行速度", "水平与垂直移动速度（studs/s）；越高越危险", 8, 80, 2, function(v)
    return tostring(math.floor(v + 0.5)) .. " studs/s"
end)
section(combat, "ENERGY · 无限能量", "锁定本地热量与耐力属性；只影响客户端预测，服务端仍可能限制")
createToggleRow(combat, "energyLock", "Infinite Energy · 无限能量", "本地锁定热量为 0、耐力满值，不过热/不脱力", "energyLock")
section(combat, "DOOR BYPASS · 无卡开门", "默认快捷键 B，可在「按键 Keys」页自定义任意键盘键或鼠标键")
createToggleRow(combat, "doorBypass", "Door Bypass · 无卡开门", "靠近门自动穿透，无需钥匙卡；快捷键可自定义", "doorBypass")
section(combat, "APEX ABILITIES", "服务端会校验真实能力归属，只有已拥有时才释放")
createToggleRow(combat, "autoRampage", "Auto Rampager · 自动狂暴", "解锁 Size Manipulation→Rampager 后自动变身、踩踏、冲撞", "autoRampage")
createToggleRow(combat, "autoNuke", "Auto Nuke · 自动核爆", "真实持有 Nuke 且冷却完毕时自动轰炸附近敌人（高危）", "autoNuke")
section(combat, "TUNING", "拖动滑块实时生效")
createSlider(combat, "fov", "Aimbot FOV · 视野圈半径", "准星中心到目标的屏幕像素距离", 60, 400, 10, function(v)
    return tostring(math.floor(v + 0.5)) .. " px"
end)
createSlider(combat, "silentFov", "Silent FOV · 静默范围", "静默弹道单独使用的最大屏幕像素半径（可大于锁头范围）", 100, 700, 20, function(v)
    return tostring(math.floor(v + 0.5)) .. " px"
end)
createToggleRow(combat, "showSilentRing", "Silent Ring · 静默范围圈", "显示蓝色静默圈；拖动右缘圆点或按 [ / ] 自由调节", "showSilentRing")
createSlider(combat, "smooth", "Aimbot Smooth · 跟枪平滑度", "越大跟枪越快；0.10 最柔，1.00 最硬", 0.1, 1, 0.05, function(v)
    return string.format("%.2f", v)
end)

-- ============================================================================
-- Page: Visuals
-- ============================================================================
local visuals = pages.Visuals
section(visuals, "OVERLAY", "纯客户端渲染层，不向服务器发送数据")
createToggleRow(visuals, "esp", "ESP · 全息透视", "总开关；只绘制你勾选的信息，默认精简模式", "esp")
createToggleRow(visuals, "espTeammates", "显示队友 · Show Teammates", "关：只显示敌方；开：同队也显示（默认关）", nil)
section(visuals, "ESP 显示范围", "只给最近的一小部分玩家画标签，远离遮挡")
createSlider(visuals, "espRange", "最大显示距离 · Max Distance", "只显示此距离（studs）内的玩家", 30, 1500, 10, function(v)
    return tostring(math.floor(v + 0.5)) .. " studs"
end)
createSlider(visuals, "espLimit", "最多显示人数 · Max Tags", "范围内按距离由近到远取前 N 人", 1, 30, 1, function(v)
    return tostring(math.floor(v + 0.5)) .. " 人"
end)
section(visuals, "ESP 显示内容", "自由勾选每一项；默认只留名字、距离、血条、外框高亮")
createToggleRow(visuals, "showName", "名字 · Name", "在玩家头顶显示 DisplayName", nil)
createToggleRow(visuals, "showTeam", "队伍 · Team", "名字前显示带队伍颜色的 [队伍名]", nil)
createToggleRow(visuals, "showDistance", "距离 · Distance", "名字后显示与你之间的距离（studs）", nil)
createToggleRow(visuals, "showHealthBar", "血条 · Health Bar", "标签下方显示细血条", nil)
createToggleRow(visuals, "showHPText", "血量数值 · HP Text", "第二行显示 HP 数值；会增加一行文字", nil)
createToggleRow(visuals, "showAbility", "能力/血统 · Ability", "第二行显示 MyAbility、V1、Rampager 等", nil)
createToggleRow(visuals, "showHighlight", "高亮轮廓 · Highlight", "隔墙高亮模型轮廓；关闭后仅剩文字标签", nil)
section(visuals, "LIGHTING", "本地光照覆写，只影响自己")
createToggleRow(visuals, "fullbright", "Fullbright · 本地夜视", "提高局部亮度/环境光并关雾，仅本机生效", "fullbright")
local visualCard = make("Frame", {
    LayoutOrder = orderFor(visuals),
    Size = UDim2.new(1, 0, 0, 84),
    BackgroundColor3 = ROW,
    BorderSizePixel = 0,
    Parent = visuals,
})
corner(visualCard, 9)
make("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(12, 7),
    Size = UDim2.new(1, -24, 0, 16),
    Font = Enum.Font.GothamBlack,
    TextSize = 11,
    TextColor3 = ACCENT,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "ESP TELEMETRY",
    Parent = visualCard,
})
local visualInfoLabel = make("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(12, 24),
    Size = UDim2.new(1, -24, 0, 56),
    Font = Enum.Font.GothamMedium,
    TextSize = 12,
    TextColor3 = WHITE,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    TextWrapped = true,
    Text = "ESP players: 0",
    Parent = visualCard,
})

-- ============================================================================
-- Page: Data
-- ============================================================================
local data = pages.Data
section(data, "SERVER STATE · 服务器只读", "由服务器下发的真实账号数据，客户端不可写入")
local serverCard = make("Frame", {
    LayoutOrder = orderFor(data),
    Size = UDim2.new(1, 0, 0, 96),
    BackgroundColor3 = ROW,
    BorderSizePixel = 0,
    Parent = data,
})
corner(serverCard, 9)
make("UIStroke", { Color = LINE, Thickness = 1, Transparency = 0.45, Parent = serverCard })
serverInfoLabel = make("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(10, 6),
    Size = UDim2.new(1, -20, 1, -12),
    Font = Enum.Font.GothamMedium,
    TextSize = 12,
    TextColor3 = WHITE,
    RichText = true,
    TextWrapped = true,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    Text = "Loading server state ...",
    Parent = serverCard,
})
actionButton(data, "刷新服务器数据  ·  Refresh", Color3.fromRGB(36, 56, 78), function()
    if api and api.refreshData then
        api.refreshData()
    end
end)
actionButton(data, "兑换全部礼包码  ·  Redeem Codes", Color3.fromRGB(48, 82, 58), function()
    if api and api.redeem then
        api.redeem()
    end
end)
section(data, "LOCAL OVERRIDE · 本地数据修改", "仅修改本客户端；移速/跳跃过高会被反作弊拉回或踢出")
createToggleRow(data, "speedEnabled", "WalkSpeed Override · 移速覆写", "强制设置本地 Humanoid.WalkSpeed，关闭后恢复原值", nil)
createSlider(data, "speedValue", "WalkSpeed · 移速数值", "默认角色 9；超过反作弊阈值可能被拉回或踢出", 8, 40, 1, function(v)
    return tostring(math.floor(v + 0.5)) .. " ws"
end)
createToggleRow(data, "jumpEnabled", "JumpPower Override · 跳跃覆写", "强制设置本地 Humanoid.JumpPower，关闭后恢复原值", nil)
createSlider(data, "jumpValue", "JumpPower · 跳跃数值", "默认约 50–80；配合空中时间可能触发 MaxAirTime", 50, 220, 5, function(v)
    return tostring(math.floor(v + 0.5)) .. " jp"
end)
local dataWarn = make("Frame", {
    LayoutOrder = orderFor(data),
    Size = UDim2.new(1, 0, 0, 48),
    BackgroundColor3 = Color3.fromRGB(42, 31, 22),
    BorderSizePixel = 0,
    Parent = data,
})
corner(dataWarn, 8)
make("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(10, 4),
    Size = UDim2.new(1, -20, 1, -8),
    Font = Enum.Font.GothamMedium,
    TextSize = 10,
    TextColor3 = Color3.fromRGB(255, 178, 104),
    TextWrapped = true,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    Text = "真·服务端数据（Credits / RankXP / Stats / MyAbility / SerumTier / RampagerUnlocked）由服务器校验，客户端改值只影响本地显示，购买与技能仍按服务器值结算。",
    Parent = dataWarn,
})

-- ============================================================================
-- Page: Keys (keyboard, Esc and mouse buttons are all bindable; click again to cancel)
-- ============================================================================
local keysPage = pages.Keys
section(keysPage, "HOTKEYS · 自定义按键", "点键位后按任意键/鼠标键；再点一次取消；鼠标键请点面板外")
for _, def in ipairs(ACTION_DEFS) do
    local row = make("Frame", {
        LayoutOrder = orderFor(keysPage),
        Size = UDim2.new(1, 0, 0, 42),
        BackgroundColor3 = ROW,
        BorderSizePixel = 0,
        Parent = keysPage,
    })
    corner(row, 9)
    local title = make("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, 4),
        Size = UDim2.new(1, -150, 0, 18),
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = WHITE,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = def.label,
        Parent = row,
    })
    local desc = make("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, 22),
        Size = UDim2.new(1, -150, 0, 15),
        Font = Enum.Font.GothamMedium,
        TextSize = 10,
        TextColor3 = GREY,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = def.desc,
        Parent = row,
    })
    local keyBtn = make("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.fromOffset(124, 27),
        BackgroundColor3 = DEEP,
        AutoButtonColor = true,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = ACCENT,
        Text = keyLabel(state.keys[def.key]),
        Parent = row,
    })
    corner(keyBtn, 7)
    make("UIStroke", { Color = LINE, Thickness = 1, Transparency = 0.35, Parent = keyBtn })
    keyRows[def.key] = { button = keyBtn, title = title, desc = desc }
    connect(keyBtn.Activated, function()
        if state.keyCapture == def.key then
            state.keyCapture = nil
            refreshKeyRows()
            notify("已取消按键捕获", 2)
        else
            startCapture(def.key)
        end
    end)
end

refreshKeyRows = function()
    for action, row in pairs(keyRows) do
        if state.keyCapture == action then
            row.button.Text = "按键 / 鼠标..."
            row.button.TextColor3 = Color3.new(1, 1, 1)
            row.button.BackgroundColor3 = Color3.fromRGB(120, 72, 32)
        else
            local code = state.keys[action]
            row.button.Text = keyLabel(code)
            row.button.TextColor3 = code and ACCENT or GREY
            row.button.BackgroundColor3 = DEEP
        end
    end
end

startCapture = function(action)
    if not keyRows[action] then
        return
    end
    state.keyCapture = action
    refreshKeyRows()
end

actionButton(keysPage, "恢复默认按键  ·  Reset Defaults", Color3.fromRGB(52, 56, 72), function()
    state.keys = table.clone(DEFAULT_KEYS)
    state.keyCapture = nil
    refreshKeyRows()
    refreshRows()
    saveConfig()
    notify("Hotkeys reset to defaults", 3)
end)

local serverNote = make("TextLabel", {
    LayoutOrder = orderFor(keysPage),
    Size = UDim2.new(1, 0, 0, 28),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamMedium,
    TextSize = 10,
    TextColor3 = GREY,
    TextWrapped = true,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "支持全部键盘键、Esc 与鼠标左/右/中键（鼠标键需在面板外按下）。配置自动保存到 FacilityApexConfig.json；重复执行脚本会自动卸载旧实例并恢复钩子。",
    Parent = keysPage,
})

-- ============================================================================
-- Page: Presets / persistent settings
-- ============================================================================
local presetsPage = pages.Presets
local presetCards = {}

local function savePreset(slot)
    local id = tostring(slot)
    if typeof(writefile) ~= "function" then
        notify("当前执行器不支持 writefile，无法保存预设", 3)
        return false
    end
    local previous = presetStore[id]
    presetStore[id] = { savedAt = os.time(), settings = snapshotSettings() }
    local ok = saveConfig()
    if not ok then
        presetStore[id] = previous
        notify("保存预设失败：无法写入 FacilityApexConfig.json", 3)
        return false
    end
    if refreshPresetRows then
        refreshPresetRows()
    end
    notify("已保存当前全部参数与键位到「预设 " .. tostring(slot) .. "」", 3)
    return true
end

local function loadPreset(slot)
    local entry = presetStore[tostring(slot)]
    if type(entry) ~= "table" or type(entry.settings) ~= "table" then
        notify("预设 " .. tostring(slot) .. " 还是空的", 2)
        return false
    end
    local ok = applySettings(entry.settings)
    if not ok then
        notify("预设 " .. tostring(slot) .. " 数据无效", 3)
        return false
    end
    refreshRows()
    refreshKeyRows()
    if refreshPresetRows then
        refreshPresetRows()
    end
    saveConfig()
    notify("已读取并应用「预设 " .. tostring(slot) .. "」的全部参数与键位", 3)
    return true
end

local function deletePreset(slot)
    local id = tostring(slot)
    local previous = presetStore[id]
    if previous == nil then
        return false
    end
    presetStore[id] = nil
    local ok = saveConfig()
    if not ok then
        presetStore[id] = previous
        return false
    end
    if refreshPresetRows then
        refreshPresetRows()
    end
    notify("已删除预设 " .. tostring(slot), 2)
    return true
end

local function resetAllSettings()
    applySettings(DEFAULT_SETTINGS)
    state.keys = table.clone(DEFAULT_KEYS)
    state.keyCapture = nil
    refreshRows()
    refreshKeyRows()
    if refreshPresetRows then
        refreshPresetRows()
    end
    saveConfig()
    notify("已恢复默认参数与键位（预设槽位保留）", 3)
    return true
end

section(presetsPage, "AUTO SAVE · 自动存档", "开关、滑块、按键的每次修改都会写入 FacilityApexConfig.json")
local statusCard = make("Frame", {
    LayoutOrder = orderFor(presetsPage),
    Size = UDim2.new(1, 0, 0, 48),
    BackgroundColor3 = ROW,
    BorderSizePixel = 0,
    Parent = presetsPage,
})
corner(statusCard, 9)
presetStatusLabel = make("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(12, 6),
    Size = UDim2.new(1, -24, 0, 16),
    Font = Enum.Font.GothamBold,
    TextSize = 12,
    TextColor3 = GREEN,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "自动存档：就绪 · 修改任意参数后自动写入 FacilityApexConfig.json",
    Parent = statusCard,
})
make("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(12, 24),
    Size = UDim2.new(1, -24, 0, 16),
    Font = Enum.Font.GothamMedium,
    TextSize = 10,
    TextColor3 = GREY,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "重新执行脚本时自动恢复上次保存的参数与全部键位。",
    Parent = statusCard,
})
if typeof(writefile) ~= "function" or typeof(readfile) ~= "function" then
    presetStatusLabel.Text = "当前执行器不支持文件读写，无法保存；仅本次运行有效"
    presetStatusLabel.TextColor3 = RED
end

orderFor(presetsPage)
actionButton(presetsPage, "立即保存当前设置  ·  Save Now", Color3.fromRGB(48, 82, 58), function()
    local ok = saveConfig()
    if refreshPresetRows then
        refreshPresetRows()
    end
    notify(ok and ("当前设置已保存 · " .. os.date("%H:%M:%S")) or "保存失败：无法写入 FacilityApexConfig.json", 3)
end)

section(presetsPage, "SAVE SLOTS · 预设槽位", "整套保存开关 / 滑块 / 全部键位；读取会立即应用并写入自动存档")

for _, slot in ipairs(PRESET_SLOTS) do
    local id = tostring(slot)
    local card = make("Frame", {
        LayoutOrder = orderFor(presetsPage),
        Size = UDim2.new(1, 0, 0, 108),
        BackgroundColor3 = ROW,
        BorderSizePixel = 0,
        Parent = presetsPage,
    })
    corner(card, 9)
    local title = make("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, 8),
        Size = UDim2.new(1, -24, 0, 17),
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = WHITE,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = "预设 " .. tostring(slot),
        Parent = card,
    })
    local summary = make("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, 26),
        Size = UDim2.new(1, -24, 0, 40),
        Font = Enum.Font.GothamMedium,
        TextSize = 10,
        TextColor3 = GREY,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        Text = "空槽位 · 点击「保存到此」将当前全部参数存入此槽位",
        Parent = card,
    })
    local saveBtn = make("TextButton", {
        Position = UDim2.fromOffset(12, 72),
        Size = UDim2.new(0.5, -18, 0, 28),
        BackgroundColor3 = Color3.fromRGB(110, 70, 34),
        AutoButtonColor = true,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        TextColor3 = WHITE,
        Text = "保存到此",
        Parent = card,
    })
    corner(saveBtn, 7)
    local loadBtn = make("TextButton", {
        Position = UDim2.new(0.5, 2, 0, 72),
        Size = UDim2.new(0.5, -18, 0, 28),
        BackgroundColor3 = Color3.fromRGB(40, 44, 56),
        AutoButtonColor = true,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        TextColor3 = GREY,
        Text = "读取（空）",
        Parent = card,
    })
    corner(loadBtn, 7)
    presetCards[id] = { title = title, summary = summary, save = saveBtn, load = loadBtn }
    connect(saveBtn.Activated, function()
        pcall(savePreset, slot)
    end)
    connect(loadBtn.Activated, function()
        pcall(loadPreset, slot)
    end)
end

refreshPresetRows = function()
    for _, slot in ipairs(PRESET_SLOTS) do
        local id = tostring(slot)
        local ui = presetCards[id]
        if ui then
            local entry = presetStore[id]
            if type(entry) == "table" and type(entry.settings) == "table" then
                local st = entry.settings
                local onCount = 0
                for _, k in ipairs(BOOLEAN_FIELDS) do
                    if st[k] == true then
                        onCount += 1
                    end
                end
                local keyCount = 0
                if type(st.keys) == "table" then
                    for _ in pairs(st.keys) do
                        keyCount += 1
                    end
                end
                local savedAt = tonumber(entry.savedAt)
                local timeText = savedAt and savedAt > 0 and os.date("%m-%d %H:%M", savedAt) or "--"
                ui.title.Text = "预设 " .. tostring(slot) .. "  ·  已保存"
                ui.title.TextColor3 = WHITE
                ui.summary.Text = string.format(
                    "保存时间 %s  ·  开启 %d 项  ·  FOV %d  ·  ESP %d / %d  ·  键位 %d",
                    timeText, onCount, math.floor((tonumber(st.fov) or 0) + 0.5),
                    math.floor((tonumber(st.espRange) or 0) + 0.5), math.floor((tonumber(st.espLimit) or 0) + 0.5),
                    keyCount
                )
                ui.summary.TextColor3 = Color3.fromRGB(190, 215, 200)
                ui.save.Text = "覆盖保存"
                ui.load.Text = "读取并应用"
                ui.load.BackgroundColor3 = Color3.fromRGB(36, 56, 78)
                ui.load.TextColor3 = WHITE
            else
                ui.title.Text = "预设 " .. tostring(slot) .. "  ·  空"
                ui.title.TextColor3 = GREY
                ui.summary.Text = "空槽位 · 点击「保存到此」将当前全部参数与键位存入此槽位"
                ui.summary.TextColor3 = GREY
                ui.save.Text = "保存到此"
                ui.load.Text = "读取（空）"
                ui.load.BackgroundColor3 = Color3.fromRGB(40, 44, 56)
                ui.load.TextColor3 = GREY
            end
        end
    end
end

refreshPresetRows()

orderFor(presetsPage)
actionButton(presetsPage, "恢复默认参数与键位  ·  Reset Everything", Color3.fromRGB(82, 50, 50), function()
    resetAllSettings()
end)

make("TextLabel", {
    LayoutOrder = orderFor(presetsPage),
    Size = UDim2.new(1, 0, 0, 42),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamMedium,
    TextSize = 10,
    TextColor3 = GREY,
    TextWrapped = true,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "预设保存在 FacilityApexConfig.json 的 presets 字段，与当前自动存档分开存储；恢复默认不会清空已保存的预设槽位。",
    Parent = presetsPage,
})

-- Footer status bar
local footer = make("Frame", {
    Name = "Footer",
    BackgroundColor3 = DEEP,
    BackgroundTransparency = 0.1,
    BorderSizePixel = 0,
    Position = UDim2.new(0, 12, 1, -79),
    Size = UDim2.new(1, -24, 0, 69),
    Parent = panel,
})
corner(footer, 10)
local targetLabel = make("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(10, 5),
    Size = UDim2.new(1, -20, 0, 17),
    Font = Enum.Font.GothamBold,
    TextSize = 12,
    TextColor3 = WHITE,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "Target: none",
    Parent = footer,
})
local abilityLabel = make("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(10, 23),
    Size = UDim2.new(1, -20, 0, 16),
    Font = Enum.Font.GothamMedium,
    TextSize = 11,
    TextColor3 = GREY,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "Self: no active ability",
    Parent = footer,
})
local noteLabel = make("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(10, 41),
    Size = UDim2.new(1, -20, 0, 20),
    Font = Enum.Font.GothamMedium,
    TextSize = 10,
    TextColor3 = GREY,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "F1 menu | F8 Apex Strike | F9 redeem codes",
    Parent = footer,
})

-- ============================================================================
-- Silent-aim namecall hook (installed once, bypassed when state.silent=false)
-- ============================================================================
local function installAimHook()
    if oldNamecall then
        return true
    end
    if typeof(hookmetamethod) ~= "function" or typeof(getnamecallmethod) ~= "function" then
        return false
    end
    local abilityCfg = FacilityConfig and FacilityConfig.Abilities or {}
    local teleCfg = abilityCfg.Telekinesis or {}
    local rockCfg = abilityCfg.RockHard or {}
    local eruption = rockCfg.Eruption or {}
    local teleRule = {
        idx = 2,
        kind = "direction",
        origin = "tele",
        distanceIdx = 3,
        minDistance = tonumber(teleCfg.HoldMin) or 6,
        maxDistance = tonumber(teleCfg.HoldReach) or 30,
    }
    -- kind "position": arg is a world-space endpoint (crosshairPoint/aimPoint).
    -- kind "direction": arg is a unit vector from the ability's launch origin.
    -- kind "offset": arg is the non-normalized vector (target - hand), e.g. PyroFire.
    -- kind "rockhard": rebuild the ballistic launch vector from the target delta.
    local AIM_RULES = {
        -- SecurityGear weapons (M16A4, Glock 19, Breacher, Taser, ...) send a
        -- table of unit direction vectors (arg3, sometimes arg4) instead of a
        -- single Vector3 endpoint. Rewriting these is required for silent aim
        -- on staff weapons; NewGear only covers prisoner/gadget weapons.
        GearAction = {
            Fire = { idx = 3, extraIdx = 4, kind = "dirList", origin = "muzzle" },
            Tase = { idx = 3, kind = "direction", origin = "muzzle" },
            Pitch = { idx = 2, kind = "pitch", origin = "muzzle" },
        },
        NewGear = {
            Fire = { idx = 3, kind = "position" },
            Throw = { idx = 3, kind = "position" },
            CryoStart = { idx = 3, kind = "position" },
            CryoAim = { idx = 3, kind = "position" },
        },
        BeamPower = {
            Start = { idx = 2, kind = "position" },
            BoltRelease = { idx = 2, kind = "position" },
            Aim = { idx = 2, kind = "position" },
        },
        Nuke = {
            Start = { idx = 3, kind = "position" },
            Aim = { idx = 2, kind = "position" },
        },
        Overheat = {
            Flame = { idx = 3, kind = "position" },
            Aim = { idx = 2, kind = "position" },
        },
        SupePower = {
            FrostStart = { idx = 2, kind = "position" },
            FrostAim = { idx = 2, kind = "position" },
            ColdFront = { idx = 2, kind = "position" },
            Invert = { idx = 2, kind = "position" },
        },
        TendrilAction = {
            Swipe = { idx = 2, kind = "position" },
            GrabStart = { idx = 2, kind = "position" },
            GrabAim = { idx = 2, kind = "position" },
            GrabRelease = { idx = 2, kind = "position" },
        },
        Telekinesis = {
            Aim = teleRule,
            Push = teleRule,
            Throw = teleRule,
        },
        Ability = {
            -- Laser Vision: endpoint world position.
            Aim = { idx = 2, kind = "position" },
            -- Pyrokinesis: vector from the casting hand to the hit point.
            PyroFire = { idx = 2, kind = "offset", origin = "hand" },
            -- Omega Beams: unit launch direction from the eyes.
            OmegaFire = { idx = 2, kind = "direction", origin = "head" },
        },
        Blood = {
            Fire = { idx = 2, kind = "direction", origin = "blood", targetIdx = 3 },
        },
        Wings = {
            Swipe = { idx = 3, kind = "direction", origin = "root" },
        },
        RockHard = {
            Aim = {
                idx = 2,
                kind = "rockhard",
                origin = "upper",
                speed = tonumber(eruption.Speed) or 46,
                drop = tonumber(eruption.Drop) or 30,
            },
        },
        Shapeshift = {
            Shed = { idx = 2, kind = "direction", origin = "head" },
        },
    }
    local function getAimOrigin(rule)
        local ch = LP.Character
        if not ch then
            return nil
        end
        local root = ch:FindFirstChild("HumanoidRootPart")
        local head = ch:FindFirstChild("Head")
        local origin = rule.origin
        if origin == "blood" then
            return root and (root.Position + Vector3.new(0, 2.2, 0)) or nil
        elseif origin == "tele" then
            return root and (root.Position + Vector3.new(0, 2, 0)) or nil
        elseif origin == "hand" then
            local hand = ch:FindFirstChild("RightHand") or ch:FindFirstChild("LeftHand")
            if hand then
                return hand.Position
            end
            local upper = ch:FindFirstChild("UpperTorso")
            return upper and upper.Position or nil
        elseif origin == "muzzle" then
            local tool = ch:FindFirstChildOfClass("Tool")
            local handle = tool and tool:FindFirstChild("Handle")
            local muzzle = handle and handle:FindFirstChild("Muzzle", true)
            if muzzle then
                if muzzle:IsA("Attachment") then
                    return muzzle.WorldPosition
                elseif muzzle:IsA("BasePart") then
                    return muzzle.Position
                end
            end
            if handle then
                return handle.Position
            end
            local hand = ch:FindFirstChild("RightHand") or ch:FindFirstChild("LeftHand")
            if hand then
                return hand.Position
            end
            local root = ch:FindFirstChild("HumanoidRootPart")
            return root and (root.Position + Vector3.new(0, 2, 0)) or nil
        elseif origin == "upper" then
            local upper = ch:FindFirstChild("UpperTorso")
            if upper then
                local vent = upper:FindFirstChild("MagmaVent")
                if vent and vent:IsA("Attachment") then
                    return vent.WorldPosition
                end
                return upper.Position
            end
            return nil
        elseif origin == "head" then
            return head and head.Position or nil
        end
        return root and root.Position or (head and head.Position) or nil
    end
    local function rewriteAimCall(remoteName, args)
        local map = AIM_RULES[remoteName]
        if not map then
            return false, 0
        end
        local action = args[1]
        local rule = type(action) == "string" and map[action] or nil
        if type(rule) ~= "table" then
            return false, 0
        end
        local idx = rule.idx
        local kind = rule.kind or "position"
        if kind == "pitch" then
            local origin = getAimOrigin(rule)
            if not origin then
                return false, 0
            end
            local target, pos = getAimTarget(state.silentFov or state.fov)
            if not target or not pos then
                return false, 0
            end
            local delta = pos - origin
            if delta.Magnitude < 0.001 then
                return false, 0
            end
            args[idx] = math.asin(math.clamp(delta.Unit.Y, -1, 1))
            return true, idx
        end
        if kind == "dirList" then
            -- SecurityGearClient builds table(s) of pellet direction vectors from
            -- (aimPoint - muzzle).Unit with spread; replace every Vector3 entry
            -- with the exact direction to the target's head.
            local origin = getAimOrigin(rule)
            if not origin then
                return false, 0
            end
            local target, pos = getAimTarget(state.silentFov or state.fov)
            if not target or not pos then
                return false, 0
            end
            local delta = pos - origin
            if delta.Magnitude < 0.001 then
                return false, 0
            end
            local direction = delta.Unit
            local changed = false
            local indices = { idx }
            if rule.extraIdx then
                table.insert(indices, rule.extraIdx)
            end
            local maxIdx = idx
            for _, i in ipairs(indices) do
                local list = args[i]
                if type(list) == "table" then
                    local newList = {}
                    for k, v in pairs(list) do
                        if typeof(v) == "Vector3" then
                            newList[k] = direction
                            changed = true
                        else
                            newList[k] = v
                        end
                    end
                    if changed then
                        args[i] = newList
                        maxIdx = math.max(maxIdx, i)
                    end
                end
            end
            return changed, maxIdx
        end
        if typeof(args[idx]) ~= "Vector3" then
            return false, 0
        end
        local target, pos = getAimTarget(state.silentFov or state.fov)
        if not target or not pos then
            return false, 0
        end
        local maxIdx = idx
        if kind == "position" then
            args[idx] = pos
            return true, maxIdx
        end
        local origin = getAimOrigin(rule)
        if not origin then
            return false, 0
        end
        local delta = pos - origin
        if delta.Magnitude < 0.001 then
            return false, 0
        end
        if kind == "direction" then
            args[idx] = delta.Unit
            if rule.distanceIdx and type(args[rule.distanceIdx]) == "number" then
                args[rule.distanceIdx] = math.clamp(delta.Magnitude, rule.minDistance or 0, rule.maxDistance or 1e9)
                maxIdx = math.max(maxIdx, rule.distanceIdx)
            end
            if rule.targetIdx then
                args[rule.targetIdx] = target.Character
                maxIdx = math.max(maxIdx, rule.targetIdx)
            end
            return true, maxIdx
        elseif kind == "offset" then
            args[idx] = delta
            return true, maxIdx
        elseif kind == "rockhard" then
            local speed = rule.speed or 46
            local drop = rule.drop or 30
            local flat = Vector3.new(delta.X, 0, delta.Z)
            local mag = flat.Magnitude
            if mag < 1 then
                args[idx] = delta.Unit
                return true, maxIdx
            end
            local v5 = speed ^ 4 - drop * (drop * mag * mag + 2 * delta.Y * speed * speed)
            local ang = v5 >= 0 and math.atan2(speed * speed - math.sqrt(v5), drop * mag) or (math.pi / 4)
            args[idx] = (flat.Unit * math.cos(ang) + Vector3.new(0, math.sin(ang), 0)).Unit
            return true, maxIdx
        end
        return false, 0
    end
    local function rewriteWithState(self, ...)
        local n = select("#", ...)
        local args = { ... }
        state.silentCalls = (state.silentCalls or 0) + 1
        local changed, maxIdx = rewriteAimCall(self.Name, args)
        if changed then
            state.silentHits = (state.silentHits or 0) + 1
            state.lastSilent = self.Name .. "." .. tostring(args[1])
            return oldNamecall(self, table.unpack(args, 1, math.max(n, maxIdx)))
        end
        return oldNamecall(self, ...)
    end
    rewriteAimCallDebug = rewriteAimCall
    local ok, hook = pcall(function()
        return hookmetamethod(game, "__namecall", function(self, ...)
            local method = getnamecallmethod()
            if method == "FireServer" and state.silent and typeof(self) == "Instance" then
                if AIM_RULES[self.Name] then
                    state.silentSeen = (state.silentSeen or 0) + 1
                    return rewriteWithState(self, ...)
                end
            end
            return oldNamecall(self, ...)
        end)
    end)
    if ok and typeof(hook) == "function" then
        oldNamecall = hook
        return true
    end
    return false
end

local silentOk = installAimHook()
if not silentOk then
    rows.silent.desc.Text = "当前执行器不支持 hookmetamethod，本项不可用"
    rows.silent.desc.TextColor3 = RED
end

selectTab(state.activeTab)
refreshKeyRows()
refreshRows()


-- ============================================================================
-- ESP
-- ============================================================================
local espGui = make("ScreenGui", {
    Name = "FacilityApexESP",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 9980,
    Parent = LP:WaitForChild("PlayerGui"),
})
espGui:SetAttribute("NoGuiScale", true)
espGui:SetAttribute("Overlay", true)

local function destroyESPEntry(data)
    for _, obj in ipairs({ data.billboard, data.highlight }) do
        if obj then
            pcall(function()
                obj:Destroy()
            end)
        end
    end
end

local function clearESP()
    for p, data in pairs(espCache) do
        destroyESPEntry(data)
        espCache[p] = nil
    end
    state.espCount = 0
    state.espCandidates = 0
end

local ESP_WIDTH = 250

local function createESPEntry(player, character, head)
    local color = teamColor(player)
    local billboard = make("BillboardGui", {
        Name = "FacilityApexTag_" .. player.Name,
        AlwaysOnTop = true,
        Active = false,
        StudsOffset = Vector3.new(0, 3.2, 0),
        Size = UDim2.fromOffset(ESP_WIDTH, 40),
        MaxDistance = 10000,
        Adornee = head,
        Parent = espGui,
    })
    local label = make("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, 17),
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = Color3.new(1, 1, 1),
        TextStrokeTransparency = 0.4,
        TextStrokeColor3 = Color3.new(0, 0, 0),
        RichText = true,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Text = "",
        Parent = billboard,
    })
    local info = make("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 17),
        Size = UDim2.new(1, 0, 0, 15),
        Font = Enum.Font.GothamMedium,
        TextSize = 11,
        TextColor3 = Color3.fromRGB(222, 226, 236),
        TextStrokeTransparency = 0.45,
        TextStrokeColor3 = Color3.new(0, 0, 0),
        TextTruncate = Enum.TextTruncate.AtEnd,
        Text = "",
        Parent = billboard,
    })
    local barBg = make("Frame", {
        AnchorPoint = Vector2.new(0.5, 0),
        BackgroundColor3 = Color3.fromRGB(15, 15, 18),
        BackgroundTransparency = 0.25,
        BorderSizePixel = 0,
        Position = UDim2.new(0.5, 0, 0, 18),
        Size = UDim2.fromOffset(96, 4),
        Parent = billboard,
    })
    corner(barBg, 3)
    local fill = make("Frame", {
        BackgroundColor3 = GREEN,
        BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1),
        Parent = barBg,
    })
    corner(fill, 3)
    local highlight = make("Highlight", {
        Name = "FacilityApexHL_" .. player.Name,
        Adornee = character,
        DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
        FillTransparency = 0.88,
        OutlineTransparency = 0.05,
        FillColor = color,
        OutlineColor = color,
        Parent = espGui,
    })
    return { billboard = billboard, label = label, info = info, barBg = barBg, fill = fill, highlight = highlight }
end

local function updateESP()
    if not state.esp then
        if next(espCache) ~= nil then
            clearESP()
        end
        state.espCandidates = 0
        return
    end
    local root = myRoot()
    if not root then
        clearESP()
        return
    end
    local range = math.clamp(tonumber(state.espRange) or 120, 0, 10000)
    local maxCount = math.clamp(math.floor((tonumber(state.espLimit) or 6) + 0.5), 1, 30)
    local candidates = {}
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LP and (state.espTeammates or not sameTeam(player, LP)) then
            local character, hum, r, head = aliveParts(player)
            if character and hum and r and head then
                local dist = (r.Position - root.Position).Magnitude
                if dist <= range then
                    table.insert(candidates, {
                        player = player,
                        character = character,
                        hum = hum,
                        root = r,
                        head = head,
                        dist = dist,
                    })
                end
            end
        end
    end
    table.sort(candidates, function(a, b)
        if a.dist == b.dist then
            return a.player.UserId < b.player.UserId
        end
        return a.dist < b.dist
    end)
    state.espCandidates = #candidates
    local live = {}
    for i = 1, math.min(#candidates, maxCount) do
        local c = candidates[i]
        local player, character, hum, head, dist = c.player, c.character, c.hum, c.head, c.dist
        live[player] = true
        local data = espCache[player]
        if not data then
            data = createESPEntry(player, character, head)
            espCache[player] = data
        end
        local color = teamColor(player)
        local ratio = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
        data.billboard.Adornee = head
        data.highlight.Adornee = character

        -- Line 1: optional coloured team prefix + name + distance.
        local line1 = ""
        if state.showTeam then
            line1 ..= string.format('<font color="%s">[%s]</font>', toHex(color), esc(player.Team and player.Team.Name or "?"))
        end
        if state.showName then
            if line1 ~= "" then
                line1 ..= " "
            end
            line1 ..= esc(player.DisplayName)
        end
        if state.showDistance then
            if line1 ~= "" then
                line1 ..= "  "
            end
            line1 ..= string.format('<font color="#c8ccd8">%.0f studs</font>', dist)
        end
        local hasLine1 = line1 ~= ""
        local y = 0
        data.label.Visible = hasLine1
        data.label.Text = line1
        data.label.Position = UDim2.fromOffset(0, 0)
        if hasLine1 then
            y += 17
        end

        -- Line 2 (optional): HP text and/or ability/bloodline tags.
        local infoParts = {}
        if state.showHPText then
            table.insert(infoParts, string.format("HP %d/%d", math.floor(hum.Health + 0.5), math.floor(hum.MaxHealth + 0.5)))
        end
        if state.showAbility then
            local tags = {}
            local ability = player:GetAttribute("MyAbility") or player:GetAttribute("AbilityName")
            if ability ~= nil and tostring(ability) ~= "" then
                table.insert(tags, tostring(ability))
            end
            if player:GetAttribute("SerumTier") == 4 then
                table.insert(tags, "V1")
            end
            if player:GetAttribute("RampagerUnlocked") then
                table.insert(tags, "RAMPAGER")
            end
            if player:GetAttribute("Special") then
                table.insert(tags, tostring(player:GetAttribute("Special")))
            end
            if #tags > 0 then
                table.insert(infoParts, esc(table.concat(tags, ", ")))
            end
        end
        local infoText = table.concat(infoParts, "  ·  ")
        local hasInfo = infoText ~= ""
        data.info.Visible = hasInfo
        data.info.Text = infoText
        data.info.Position = UDim2.fromOffset(0, y)
        if hasInfo then
            y += 15
        end

        -- Optional thin health bar.
        local hasBar = state.showHealthBar == true
        data.barBg.Visible = hasBar
        if hasBar then
            data.barBg.Position = UDim2.new(0.5, 0, 0, y + 1)
            data.fill.Size = UDim2.fromScale(ratio, 1)
            data.fill.BackgroundColor3 = Color3.fromRGB(255, 82, 82):Lerp(GREEN, ratio)
            y += 7
        end
        data.billboard.Enabled = hasLine1 or hasInfo or hasBar
        data.billboard.Size = UDim2.fromOffset(ESP_WIDTH, math.max(y, 14))

        -- Optional model highlight.
        data.highlight.Enabled = state.showHighlight == true
        if data.highlight.Enabled then
            data.highlight.FillColor = color
            data.highlight.OutlineColor = color
        end
    end
    for player, data in pairs(espCache) do
        if not live[player] then
            destroyESPEntry(data)
            espCache[player] = nil
        end
    end
    local n = 0
    for _ in pairs(espCache) do
        n += 1
    end
    state.espCount = n
end

-- FOV ring overlay
local fovGui = make("ScreenGui", {
    Name = "FacilityApexFOV",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 9970,
    Parent = LP:WaitForChild("PlayerGui"),
})
fovGui:SetAttribute("NoGuiScale", true)
fovGui:SetAttribute("Overlay", true)
local fovRing = make("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Size = UDim2.fromOffset(380, 380),
    Visible = false,
    Parent = fovGui,
})
corner(fovRing, 100000)
make("UIStroke", { Color = ACCENT, Thickness = 1.4, Transparency = 0.35, Parent = fovRing })

-- Silent-aim ring (cyan) with a draggable edge handle for direct resizing.
local silentRing = make("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Size = UDim2.fromOffset(840, 840),
    Visible = false,
    Parent = fovGui,
})
corner(silentRing, 100000)
make("UIStroke", { Color = CYAN, Thickness = 1.4, Transparency = 0.3, Parent = silentRing })
local silentHandle = make("TextButton", {
    Name = "SilentRingHandle",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(1, 0.5),
    Size = UDim2.fromOffset(18, 18),
    BackgroundColor3 = CYAN,
    BackgroundTransparency = 0.1,
    BorderSizePixel = 0,
    Text = "",
    AutoButtonColor = false,
    Active = true,
    Visible = false,
    Parent = silentRing,
})
corner(silentHandle, 100000)
make("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 1, Transparency = 0.35, Parent = silentHandle })
local silentDrag = false
connect(silentHandle.InputBegan, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        silentDrag = true
    end
end)
connect(UserInputService.InputChanged, function(input)
    if silentDrag and input.UserInputType == Enum.UserInputType.MouseMovement then
        local cam = Workspace.CurrentCamera
        if cam then
            local radius = input.Position.X - cam.ViewportSize.X * 0.5
            local nextFov = math.clamp(math.floor(radius / 20 + 0.5) * 20, 100, 700)
            if nextFov ~= state.silentFov then
                state.silentFov = nextFov
                refreshRows()
            end
        end
    end
end)
connect(UserInputService.InputEnded, function(input)
    if silentDrag and input.UserInputType == Enum.UserInputType.MouseButton1 then
        silentDrag = false
        saveConfig()
    end
end)

-- ============================================================================
-- Combat automation
-- ============================================================================
local nextTrigger = 0
local nextRampageTry = 0
local nextStomp = 0
local nextBash = 0
local nextNuke = 0

local function updateTrigger()
    if not state.trigger then
        return
    end
    if os.clock() < nextTrigger then
        return
    end
    local target = getAimTarget(state.fov)
    if target and typeof(mouse1click) == "function" then
        nextTrigger = os.clock() + 0.085
        pcall(mouse1click)
    end
end

local function updateAutoAbilities()
    local now = Workspace:GetServerTimeNow()
    local ch = LP.Character
    local my = LP:GetAttribute("MyAbility")
    if state.autoRampage and ch and my == "Size Manipulation" and LP:GetAttribute("RampagerUnlocked") then
        if not ch:GetAttribute("Rampager") and not ch:GetAttribute("RampagerMorph") then
            if now >= (LP:GetAttribute("RampageReadyAt") or 0) and now >= nextRampageTry then
                nextRampageTry = now + 1.2
                pcall(function()
                    Remotes.Rampager:FireServer("Transform")
                end)
            end
        elseif ch:GetAttribute("Rampager") then
            local target, dist = nearestEnemy(28)
            if target then
                if dist <= 27 and now >= (LP:GetAttribute("RampageStompReadyAt") or 0) and now >= nextStomp then
                    nextStomp = now + 0.25
                    pcall(function()
                        Remotes.Rampager:FireServer("Stomp")
                    end)
                end
                if dist <= 15 and now >= (LP:GetAttribute("RampageBashReadyAt") or 0) and now >= nextBash then
                    nextBash = now + 1.5
                    pcall(function()
                        Remotes.Rampager:FireServer("BashStart")
                    end)
                    task.delay(0.45, function()
                        if state.running then
                            pcall(function()
                                Remotes.Rampager:FireServer("BashEnd")
                            end)
                        end
                    end)
                end
            end
        end
    end
    if state.autoNuke and ch and my == "Nuke" and now >= nextNuke then
        if now >= (LP:GetAttribute("NukeCooldownUntil") or 0) then
            local target, dist = nearestEnemy(140)
            local root = target and target.Character and target.Character:FindFirstChild("HumanoidRootPart")
            if target and root and dist <= 140 then
                nextNuke = now + 2.5
                pcall(function()
                    Remotes.Nuke:FireServer("Start", "Blast", root.Position)
                end)
                notify("Auto-Nuke: blast launched at " .. target.DisplayName, 3)
            end
        end
    end
end

-- Manual "strongest available ability" strike.
local function apexStrike()
    local ch = LP.Character
    local root = myRoot()
    if not ch or not root then
        notify("Apex: no character", 2)
        return
    end
    local now = Workspace:GetServerTimeNow()
    local my = LP:GetAttribute("MyAbility")
    if my == "Nuke" then
        if now < (LP:GetAttribute("NukeCooldownUntil") or 0) then
            notify("Nuke recharging", 2)
            return
        end
        local target, pos = getAimTarget(state.fov)
        local point = pos or (root.CFrame * CFrame.new(0, 0, -120)).Position
        Remotes.Nuke:FireServer("Start", "Blast", point)
        notify(target and ("NUCLEAR DETONATION -> " .. target.DisplayName) or "NUCLEAR DETONATION armed", 4)
        return
    end
    if my == "Size Manipulation" and LP:GetAttribute("RampagerUnlocked") then
        if ch:GetAttribute("Rampager") then
            Remotes.Rampager:FireServer("Stomp")
            task.delay(0.12, function()
                if state.running then
                    pcall(function()
                        Remotes.Rampager:FireServer("BashStart")
                    end)
                    task.wait(0.4)
                    pcall(function()
                        Remotes.Rampager:FireServer("BashEnd")
                    end)
                end
            end)
            notify("RAMPAGER: STOMP + BASH", 3)
        elseif now >= (LP:GetAttribute("RampageReadyAt") or 0) then
            Remotes.Rampager:FireServer("Transform")
            notify("RAMPAGER: TRANSFORM", 3)
        else
            notify("Rampage cooldown", 2)
        end
        return
    end
    if my == nil or my == "" then
        notify("No active ability (MyAbility=nil) - server rejects forged abilities", 5)
    else
        notify("Current ability: " .. tostring(my) .. " - no Apex trigger mapped", 4)
    end
end

-- Built-in codes found in Config.Codes.List (self only, server rate-limits).
local redeeming = false
local function redeemCodes()
    if redeeming then
        notify("Codes already redeeming...", 2)
        return
    end
    if not Remotes:FindFirstChild("Codes") then
        notify("Codes remote not found", 2)
        return
    end
    redeeming = true
    task.spawn(function()
        for _, code in ipairs({ "TELEKINESIS", "XMAS", "2K6K", "3K" }) do
            local ok, res = pcall(function()
                return Remotes.Codes:InvokeServer(code)
            end)
            if ok and typeof(res) == "table" then
                notify(code .. ": " .. tostring(res.message or ("ok=" .. tostring(res.ok))), 3)
            else
                notify(code .. ": " .. tostring(res), 3)
            end
            task.wait(2.7)
        end
        redeeming = false
    end)
end

-- ============================================================================
-- Server data dashboard + LOCAL-ONLY data overrides
-- ============================================================================
local statsRefreshing = false
local function refreshServerData(silent)
    if statsRefreshing then
        return
    end
    statsRefreshing = true
    task.spawn(function()
        local ok, res = pcall(function()
            return Remotes.GetMyStats:InvokeServer()
        end)
        if ok and type(res) == "table" then
            state.stats = res
            state.statsUpdated = os.time()
            if not silent then
                notify("Server stats refreshed", 2)
            end
        elseif not silent then
            notify("Refresh failed: " .. tostring(res), 3)
        end
        statsRefreshing = false
    end)
end

-- Fullbright: real client-side Lighting mutation, restored exactly on OFF/unload.
local Lighting = game:GetService("Lighting")
local LIGHT_PROPS = {
    "Brightness", "Ambient", "OutdoorAmbient", "EnvironmentDiffuseScale",
    "EnvironmentSpecularScale", "ClockTime", "GeographicLatitude", "FogEnd",
    "FogStart", "FogColor", "ExposureCompensation", "GlobalShadows",
}
local FULLBRIGHT = {
    Brightness = 5.5,
    Ambient = Color3.fromRGB(170, 175, 190),
    OutdoorAmbient = Color3.fromRGB(180, 185, 200),
    EnvironmentDiffuseScale = 1,
    EnvironmentSpecularScale = 1,
    ClockTime = 14,
    GeographicLatitude = 45,
    FogEnd = 1000000,
    FogStart = 0,
    FogColor = Color3.fromRGB(190, 200, 210),
    ExposureCompensation = 0.25,
    GlobalShadows = false,
}
local lightingSaved = nil
local function restoreLighting()
    if not lightingSaved then
        return
    end
    for prop, value in pairs(lightingSaved) do
        pcall(function()
            Lighting[prop] = value
        end)
    end
    lightingSaved = nil
end
local function applyLightingOverride()
    if state.fullbright then
        if not lightingSaved then
            lightingSaved = {}
            for _, prop in ipairs(LIGHT_PROPS) do
                local ok, value = pcall(function()
                    return Lighting[prop]
                end)
                if ok then
                    lightingSaved[prop] = value
                end
            end
        end
        for prop, value in pairs(FULLBRIGHT) do
            local ok, current = pcall(function()
                return Lighting[prop]
            end)
            if ok and current ~= value then
                pcall(function()
                    Lighting[prop] = value
                end)
            end
        end
    else
        restoreLighting()
    end
end

-- WalkSpeed / JumpPower: real local Humanoid mutation; server anti-cheat still watches it.
local humSaved = { hum = nil, walk = nil, jump = nil, jumpHeight = nil, useJumpPower = nil, appliedWalk = false, appliedJump = false }
local function captureHumanoid(hum)
    if humSaved.hum == hum then
        return
    end
    humSaved.hum = hum
    local ok, w = pcall(function()
        return hum.WalkSpeed
    end)
    humSaved.walk = ok and w or nil
    local ok2, j = pcall(function()
        return hum.JumpPower
    end)
    humSaved.jump = ok2 and j or nil
    local ok3, u = pcall(function()
        return hum.UseJumpPower
    end)
    -- Boolean-safe: `false and u or nil` would turn the legitimate false into nil.
    if ok3 then
        humSaved.useJumpPower = u
    else
        humSaved.useJumpPower = nil
    end
    local ok4, jh = pcall(function()
        return hum.JumpHeight
    end)
    humSaved.jumpHeight = ok4 and jh or nil
    humSaved.appliedWalk = false
    humSaved.appliedJump = false
end
local function restoreWalk(hum)
    if humSaved.appliedWalk and humSaved.walk ~= nil and hum == humSaved.hum then
        pcall(function()
            hum.WalkSpeed = humSaved.walk
        end)
    end
    humSaved.appliedWalk = false
end
local function restoreJump(hum)
    if not (humSaved.appliedJump and humSaved.jump ~= nil and hum == humSaved.hum) then
        humSaved.appliedJump = false
        return
    end
    humSaved.appliedJump = false
    local humRef = hum
    local origJump = humSaved.jump
    local origUse = humSaved.useJumpPower
    local origJumpHeight = humSaved.jumpHeight
    local function reassert()
        if not humRef.Parent then
            return
        end
        if origUse == false then
            -- Original character used JumpHeight. Restore that mode directly so the
            -- engine never has to flip UseJumpPower back to true.
            pcall(function()
                if origJumpHeight ~= nil then
                    humRef.JumpHeight = origJumpHeight
                else
                    humRef.JumpPower = origJump
                end
                humRef.UseJumpPower = false
            end)
        else
            pcall(function()
                humRef.JumpPower = origJump
                if origUse ~= nil then
                    humRef.UseJumpPower = origUse
                end
            end)
        end
    end
    reassert()
    -- Re-assert around Roblox's own deferred JumpPower/UseJumpPower synchronisation.
    for _, waitTime in ipairs({ 0.05, 0.15, 0.35, 0.7 }) do
        task.delay(waitTime, reassert)
    end
end
local function applyLocalData()
    applyLightingOverride()
    local ch = LP.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    if state.speedEnabled or state.jumpEnabled then
        if not hum then
            return
        end
        captureHumanoid(hum)
        if state.speedEnabled then
            pcall(function()
                hum.WalkSpeed = state.speedValue
            end)
            humSaved.appliedWalk = true
        else
            restoreWalk(hum)
        end
        if state.jumpEnabled then
            if humSaved.useJumpPower == false and humSaved.jumpHeight then
                -- Keep the original JumpHeight mode and scale it, so OFF restores seamlessly.
                local scale = state.jumpValue / math.max(humSaved.jump or 50, 1)
                pcall(function()
                    hum.UseJumpPower = false
                    hum.JumpHeight = humSaved.jumpHeight * scale
                end)
            else
                pcall(function()
                    hum.JumpPower = state.jumpValue
                    hum.UseJumpPower = true
                end)
            end
            humSaved.appliedJump = true
        else
            restoreJump(hum)
        end
    elseif hum and humSaved.hum == hum then
        restoreWalk(hum)
        restoreJump(hum)
    end
end

local function restoreLocalData()
    restoreLighting()
    if humSaved.hum then
        restoreWalk(humSaved.hum)
        restoreJump(humSaved.hum)
    end
end


-- ============================================================================
-- v2.3 Movement hacks and interaction bypasses (client side)
-- ============================================================================
local CollectionService = game:GetService("CollectionService")

-- ---------------------------------------------------------------- Fly --------
local flySaved = { hum = nil, root = nil, platformStand = nil, mover = nil }
local function restoreFlight()
    local hum = flySaved.hum
    local root = flySaved.root
    if flySaved.mover then
        pcall(function()
            flySaved.mover:Destroy()
        end)
    end
    if hum and hum.Parent then
        local original = flySaved.platformStand == true
        pcall(function()
            hum.PlatformStand = original
        end)
    end
    if root and root.Parent then
        pcall(function()
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
        end)
    end
    flySaved.hum = nil
    flySaved.root = nil
    flySaved.platformStand = nil
    flySaved.mover = nil
end
local function updateFlight()
    if not state.fly then
        if flySaved.hum then
            restoreFlight()
        end
        return
    end
    local ch = LP.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    local root = ch and ch:FindFirstChild("HumanoidRootPart")
    if not hum or not root or hum.Health <= 0 then
        if flySaved.hum then
            restoreFlight()
        end
        return
    end
    if flySaved.hum ~= hum then
        if flySaved.hum then
            restoreFlight()
        end
        flySaved.hum = hum
        flySaved.root = root
        flySaved.platformStand = hum.PlatformStand
        local mover = Instance.new("BodyVelocity")
        mover.Name = "FacilityApexFly"
        mover.MaxForce = Vector3.new(100000, 100000, 100000)
        mover.Velocity = Vector3.zero
        mover.P = 12500
        mover.Parent = root
        flySaved.mover = mover
    end
    if not hum.PlatformStand then
        local ok = pcall(function()
            hum.PlatformStand = true
        end)
        if not ok then
            return
        end
    end
    local direction = Vector3.zero
    local cam = Workspace.CurrentCamera
    if cam and not UserInputService:GetFocusedTextBox() then
        local look = cam.CFrame.LookVector
        local right = cam.CFrame.RightVector
        if UserInputService:IsKeyDown(Enum.KeyCode.W) then
            direction += look
        end
        if UserInputService:IsKeyDown(Enum.KeyCode.S) then
            direction -= look
        end
        if UserInputService:IsKeyDown(Enum.KeyCode.D) then
            direction += right
        end
        if UserInputService:IsKeyDown(Enum.KeyCode.A) then
            direction -= right
        end
        if UserInputService:IsKeyDown(Enum.KeyCode.Space) then
            direction += Vector3.new(0, 1, 0)
        end
        if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
            direction -= Vector3.new(0, 1, 0)
        end
    end
    if direction.Magnitude > 1 then
        direction = direction.Unit
    elseif direction.Magnitude > 0 then
        direction = direction * math.min(direction.Magnitude, 1)
    end
    local speed = math.clamp(tonumber(state.flySpeed) or 24, 8, 80)
    local velocity = direction * speed
    pcall(function()
        if flySaved.mover and flySaved.mover.Parent == root then
            flySaved.mover.Velocity = velocity
        end
        root.AssemblyAngularVelocity = Vector3.zero
        if state.flyRotate and cam then
            local look = cam.CFrame.LookVector
            local flat = Vector3.new(look.X, 0, look.Z)
            if flat.Magnitude > 0.01 then
                local desired = CFrame.lookAt(root.Position, root.Position + flat.Unit)
                root.CFrame = desired
            end
        end
    end)
end

-- ------------------------------------------------------- Infinite energy ----
-- Resource attributes are replicated by the server. While Infinite Energy is
-- on we keep the local copies at full/zero each Heartbeat so the game's own
-- client-side input gates (overheat / exhausted) never block firing or flight.
local function pinEnergyAttribute(ch, name, value)
    if ch:GetAttribute(name) ~= value then
        pcall(function()
            ch:SetAttribute(name, value)
        end)
    end
end
local function applyEnergyLock()
    if not state.energyLock then
        return
    end
    local ch = LP.Character
    if not ch then
        return
    end
    local my = LP:GetAttribute("MyAbility")
    if my == "Laser Vision" or ch:GetAttribute("LaserVision") == true or ch:GetAttribute("LaserHeat") ~= nil then
        pinEnergyAttribute(ch, "LaserHeat", 0)
        pinEnergyAttribute(ch, "LaserOverheat", false)
    end
    if my == "Stormfront" or my == "Light" or ch:GetAttribute("Stormfront") == true or ch:GetAttribute("LightPower") == true or ch:GetAttribute("PowerHeat") ~= nil then
        pinEnergyAttribute(ch, "PowerHeat", 0)
        pinEnergyAttribute(ch, "PowerOverheat", false)
    end
    if my == "Overheat" or ch:GetAttribute("Overheat") == true or ch:GetAttribute("OverheatHeat") ~= nil then
        pinEnergyAttribute(ch, "OverheatHeat", 0)
        pinEnergyAttribute(ch, "OverheatSpent", false)
    end
    if my == "Warp Speed" or my == "WarpSpeed" or ch:GetAttribute("WarpSpeed") == true or ch:GetAttribute("WarpStamina") ~= nil then
        pinEnergyAttribute(ch, "WarpStamina", 1)
        pinEnergyAttribute(ch, "WarpExhausted", false)
    end
    if my == "Flight" or LP:GetAttribute("MySecondary") == "Flight" or ch:GetAttribute("Flying") == true or ch:GetAttribute("FlightStamina") ~= nil then
        pinEnergyAttribute(ch, "FlightStamina", 1)
        pinEnergyAttribute(ch, "FlightExhausted", false)
    end
    if ch:GetAttribute("Rampager") == true or ch:GetAttribute("SprintExhausted") ~= nil then
        pinEnergyAttribute(ch, "SprintExhausted", false)
    end
end

local function updateMovement(dt)
    local ok, err = pcall(updateFlight)
    if not ok then
        state.lastError = "Fly: " .. tostring(err)
    end
    ok, err = pcall(applyEnergyLock)
    if not ok then
        state.lastError = "Energy: " .. tostring(err)
    end
end

-- --------------------------------------------------------- Door bypass ------
local doorBypassState = { model = nil, saved = {}, lastAttempt = 0, retryAfter = 0, lastMessage = "" }
local function restoreDoorBypass()
    for part in pairs(doorBypassState.saved) do
        if part.Parent then
            pcall(function()
                part.CanCollide = true
            end)
        end
    end
    doorBypassState.model = nil
    doorBypassState.saved = {}
end
local function findNearestAccessModel()
    local root = myRoot()
    if not root then
        return nil, math.huge
    end
    local best, bestDist = nil, math.huge
    for _, model in ipairs(CollectionService:GetTagged("AccessPoint")) do
        if model:IsA("Model") then
            local pos = model:GetPivot().Position
            local dist = (pos - root.Position).Magnitude
            if dist < bestDist then
                best = model
                bestDist = dist
            end
        end
    end
    return best, bestDist
end
local function findNearestPromptOfModel(model)
    local root = myRoot()
    if not root then
        return nil, math.huge
    end
    local best, bestDist = nil, math.huge
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Name == "AccessPrompt" and d.Enabled then
            local parent = d.Parent
            local pos = nil
            if parent and parent:IsA("Attachment") then
                pos = parent.WorldPosition
            elseif parent and parent:IsA("BasePart") then
                pos = parent.Position
            end
            if pos then
                local dist = (pos - root.Position).Magnitude
                if dist < bestDist then
                    best = d
                    bestDist = dist
                end
            end
        end
    end
    return best, bestDist
end
local function updateDoorBypass(now)
    if not state.doorBypass then
        if doorBypassState.model then
            restoreDoorBypass()
            doorBypassState.lastMessage = ""
            notify("Door Bypass: OFF，门的本地碰撞已恢复", 2)
        end
        return
    end
    local accessCfg = FacilityConfig and FacilityConfig.Access or {}
    local promptRange = tonumber(accessCfg.PromptDistance) or 13
    local localRange = promptRange + 4
    local model, dist = findNearestAccessModel()
    if model and dist <= localRange then
        if doorBypassState.model ~= model then
            restoreDoorBypass()
            doorBypassState.model = model
            for _, part in ipairs(model:GetDescendants()) do
                if part:IsA("BasePart") and part.CanCollide then
                    doorBypassState.saved[part] = true
                    pcall(function()
                        part.CanCollide = false
                    end)
                end
            end
            local displayName = tostring(model:GetAttribute("DisplayName") or model.Name)
            local clearance = model:GetAttribute("ClearanceLevel")
            notify(string.format("Door Bypass: %s（Clearance %s）本地穿透已启用", displayName, tostring(clearance)), 3)
            doorBypassState.lastMessage = ""
        else
            for part in pairs(doorBypassState.saved) do
                if part.Parent and part.CanCollide then
                    pcall(function()
                        part.CanCollide = false
                    end)
                end
            end
        end
        local prompt, promptDist = findNearestPromptOfModel(model)
        local modelState = model:GetAttribute("State")
        local canTryServer = modelState == nil or modelState == "Closed"
        if prompt and promptDist <= promptRange + 1 and canTryServer and now >= doorBypassState.retryAfter and now - doorBypassState.lastAttempt >= 0.65 then
            doorBypassState.lastAttempt = now
            pcall(function()
                Remotes.AccessUse:FireServer(prompt)
            end)
        end
    elseif doorBypassState.model then
        restoreDoorBypass()
        doorBypassState.lastMessage = ""
        notify("Door Bypass: 已离开门禁范围，本地碰撞已恢复", 2)
    end
end

if Remotes:FindFirstChild("AccessFeedback") then
    connect(Remotes.AccessFeedback.OnClientEvent, function(instance, granted)
        if state.doorBypass and typeof(instance) == "Instance" then
            local displayName = tostring(instance:GetAttribute("DisplayName") or instance.Name)
            local key = displayName .. "|" .. tostring(granted)
            if doorBypassState.lastMessage ~= key then
                doorBypassState.lastMessage = key
                if granted then
                    doorBypassState.retryAfter = os.clock() + 0.3
                    notify("Door Bypass: 服务器已授权开门 · " .. displayName, 2.5)
                else
                    doorBypassState.retryAfter = os.clock() + 2.2
                    notify("Door Bypass: 服务器拒绝 · " .. displayName .. "（本地穿透仍生效）", 3)
                end
            end
        end
    end)
end

local function restoreBypasses()
    restoreDoorBypass()
    restoreFlight()
end


-- ============================================================================
-- Render-step camera aimbot
-- ============================================================================
local function onAimRender(dt)
    if not state.running then
        return
    end
    local ok, err = pcall(function()
        local ringOn = state.aimbot or state.trigger
        fovRing.Visible = ringOn
        if ringOn then
            local d = state.fov * 2
            fovRing.Size = UDim2.fromOffset(d, d)
        end
        local silentRingOn = state.silent and state.showSilentRing ~= false
        silentRing.Visible = silentRingOn
        silentHandle.Visible = silentRingOn
        if silentRingOn then
            local d = (state.silentFov or 420) * 2
            silentRing.Size = UDim2.fromOffset(d, d)
        end
        if not state.aimbot then
            return
        end
        local cam = Workspace.CurrentCamera
        if not cam then
            return
        end
        local target, pos = getAimTarget(state.fov)
        if target and pos then
            local desired = CFrame.lookAt(cam.CFrame.Position, pos)
            local alpha = 1 - math.exp(-dt * 20 * state.smooth)
            cam.CFrame = cam.CFrame:Lerp(desired, math.clamp(alpha, 0, 1))
        end
    end)
    if not ok then
        state.lastError = tostring(err)
    end
end
RunService:BindToRenderStep(BIND, Enum.RenderPriority.Camera.Value + 1, onAimRender)

-- Silent aim body alignment: the server sees our replicated HumanoidRootPart
-- orientation (CameraLockClient.faceCamera normally points it at the camera).
-- Rotating the body toward the silent target after FacilityCameraLock runs
-- keeps the camera untouched while making the server's look-direction checks
-- agree with the rewritten fire direction.
local SILENT_FACE_BIND = BIND .. "SilentFace"
local function onSilentFaceRender()
    if not state.running or not state.silent or state.aimbot or state.fly then
        return
    end
    local ch = LP.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    local root = ch and ch:FindFirstChild("HumanoidRootPart")
    if not hum or not root or hum.Health <= 0 or hum.PlatformStand then
        return
    end
    local _, pos = getAimTarget(state.silentFov or state.fov)
    if not pos then
        return
    end
    local delta = pos - root.Position
    local flat = Vector3.new(delta.X, 0, delta.Z)
    if flat.Magnitude < 0.01 then
        return
    end
    pcall(function()
        root.CFrame = CFrame.lookAt(root.Position, root.Position + flat.Unit)
    end)
end
RunService:BindToRenderStep(SILENT_FACE_BIND, Enum.RenderPriority.Camera.Value + 2, onSilentFaceRender)

-- ============================================================================
-- Status line + main loop
-- ============================================================================
local function commas(value)
    local n = tonumber(value)
    if not n then
        return "—"
    end
    local s = tostring(math.floor(n))
    while true do
        local nextS, count = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
        s = nextS
        if count == 0 then
            break
        end
    end
    return s
end

local function updateHud()
    local hudFov = (state.silent and not state.aimbot and (state.silentFov or state.fov)) or state.fov
    local target, _, dist = getAimTarget(hudFov)
    state.currentTarget = target
    if target then
        targetLabel.Text = string.format("Target: %s  |  %s  |  %.0f studs", esc(target.DisplayName), esc(target.Team and target.Team.Name or "?"), dist or 0)
        targetLabel.TextColor3 = GREEN
    else
        targetLabel.Text = "Target: none"
        targetLabel.TextColor3 = WHITE
    end
    local my = LP:GetAttribute("MyAbility")
    local tags = {}
    if my ~= nil and tostring(my) ~= "" then
        table.insert(tags, tostring(my))
    end
    if LP:GetAttribute("RampagerUnlocked") then
        table.insert(tags, "Rampager unlocked")
    end
    local tier = LP:GetAttribute("SerumTier")
    if tier ~= nil then
        table.insert(tags, "SerumTier " .. tostring(tier))
    end
    abilityLabel.Text = "Self: " .. (#tags > 0 and table.concat(tags, " | ") or "no active ability")
    if state.notice and os.clock() < state.notice.untilTime then
        noteLabel.Text = state.notice.text
        noteLabel.TextColor3 = ACCENT
    else
        noteLabel.Text = string.format("%s menu  |  %s Apex Strike  |  %s redeem codes", keyLabel(state.keys.menu), keyLabel(state.keys.apex), keyLabel(state.keys.redeem))
        noteLabel.TextColor3 = GREY
    end
    if state.lastError then
        noteLabel.Text = "err: " .. tostring(state.lastError):sub(1, 100)
        noteLabel.TextColor3 = RED
    end
    -- Visuals telemetry
    local infoTarget = target and (target.DisplayName .. " · " .. string.format("%.0f", dist or 0) .. " studs") or "none"
    local filterText = state.espTeammates and "含队友" or "仅敌方"
    visualInfoLabel.Text = string.format(
        "ESP 绘制 %d 人（符合 %d 人 · 上限 %d · 范围 %.0f · %s）\nCurrent target: %s\nFOV: %d px · Smooth: %.2f",
        state.espCount, state.espCandidates, math.floor(state.espLimit + 0.5), state.espRange, filterText, infoTarget, math.floor(state.fov + 0.5), state.smooth
    )
    -- Server data dashboard (read-only truth from the server)
    local st = state.stats or {}
    local function val(v)
        if v == nil then
            return "—"
        end
        return esc(tostring(v))
    end
    local accentHex = toHex(ACCENT)
    local greyHex = toHex(GREY)
    local teamName = LP.Team and LP.Team.Name or "—"
    local rampageText = LP:GetAttribute("RampagerUnlocked") and "UNLOCKED" or "locked"
    local timestamp = state.statsUpdated ~= 0 and os.date("%H:%M:%S", state.statsUpdated) or "not synced"
    serverInfoLabel.Text = table.concat({
        string.format('<font color="%s">CREDITS</font>  <b>%s</b>    <font color="%s">TEAM</font>  %s    <font color="%s">SERVER DATA</font>  %s', accentHex, commas(LP:GetAttribute("Credits")), greyHex, esc(teamName), greyHex, timestamp),
        string.format('<font color="%s">RANK</font>  %s    %s XP    <font color="%s">SERUM TIER</font>  %s    <font color="%s">SPECIAL</font>  %s', greyHex, val(LP:GetAttribute("Rank")), val(LP:GetAttribute("RankXP")), greyHex, val(tier), greyHex, val(LP:GetAttribute("Special"))),
        string.format('<font color="%s">ABILITY</font>  %s    <font color="%s">RAMPAGER</font>  %s', greyHex, val(my or "nil"), greyHex, rampageText),
        string.format('<font color="%s">STRENGTH</font> %s    <font color="%s">SPEED</font> %s    <font color="%s">RESISTANCE</font> %s', accentHex, val(st.Strength), accentHex, val(st.Speed), accentHex, val(st.Resistance)),
    }, "\n")
end

local acc = 0
connect(RunService.Heartbeat, function(dt)
    if not state.running then
        return
    end
    updateMovement(dt)
    acc += dt
    if acc < 0.07 then
        return
    end
    acc = 0
    local ok, err = pcall(updateESP)
    if not ok then
        state.lastError = "ESP: " .. tostring(err)
    end
    ok, err = pcall(updateTrigger)
    if not ok then
        state.lastError = "Trigger: " .. tostring(err)
    end
    ok, err = pcall(updateAutoAbilities)
    if not ok then
        state.lastError = "Auto: " .. tostring(err)
    end
    ok, err = pcall(applyLocalData)
    if not ok then
        state.lastError = "Data: " .. tostring(err)
    end
    ok, err = pcall(updateDoorBypass, os.clock())
    if not ok then
        state.lastError = "DoorBypass: " .. tostring(err)
    end
    ok, err = pcall(updateHud)
    if not ok then
        state.lastError = "HUD: " .. tostring(err)
    end
end)

local function actionFor(binding)
    if not binding then
        return nil
    end
    for _, def in ipairs(ACTION_DEFS) do
        if state.keys[def.key] == binding then
            return def.key
        end
    end
    return nil
end

local function actionName(action)
    for _, def in ipairs(ACTION_DEFS) do
        if def.key == action then
            return def.label
        end
    end
    return tostring(action)
end

local function handleAction(action)
    if action == "menu" then
        panel.Visible = not panel.Visible
    elseif action == "apex" then
        pcall(apexStrike)
    elseif action == "redeem" then
        pcall(redeemCodes)
    elseif action == "fovDown" then
        state.fov = math.max(60, state.fov - 10)
        refreshRows()
        saveConfig()
    elseif action == "fovUp" then
        state.fov = math.min(400, state.fov + 10)
        refreshRows()
        saveConfig()
    elseif action == "silentFovDown" then
        state.silentFov = math.max(100, (state.silentFov or 420) - 20)
        refreshRows()
        saveConfig()
    elseif action == "silentFovUp" then
        state.silentFov = math.min(700, (state.silentFov or 420) + 20)
        refreshRows()
        saveConfig()
    elseif action ~= nil then
        toggleFeature(action)
    end
end

connect(UserInputService.InputBegan, function(input, gameProcessed)
    if not state.running then
        return
    end
    if input.UserInputType == Enum.UserInputType.MouseWheel
        and not gameProcessed
        and (UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift))
    then
        local delta = input.Position.Z > 0 and 20 or -20
        state.silentFov = math.clamp((state.silentFov or 420) + delta, 100, 700)
        refreshRows()
        saveConfig()
        return
    end
    local binding = bindingOfInput(input)
    if not binding then
        return
    end
    -- Key capture accepts every keyboard key (including Esc), gamepad buttons and
    -- mouse buttons. Only mouse clicks that the GUI consumed are skipped so the
    -- active key box can be clicked again to cancel or another box to retarget.
    if state.keyCapture then
        if gameProcessed and binding:sub(1, 6) == "Mouse:" then
            return
        end
        local action = state.keyCapture
        local conflict = nil
        for _, def in ipairs(ACTION_DEFS) do
            if def.key ~= action and state.keys[def.key] == binding then
                conflict = def.label
                break
            end
        end
        if conflict then
            notify("按键冲突：已被「" .. conflict .. "」占用，请换一个键或再点当前键位取消", 4)
            return
        end
        state.keys[action] = binding
        state.keyCapture = nil
        refreshKeyRows()
        refreshRows()
        saveConfig()
        notify("已绑定 " .. actionName(action) .. " → " .. keyLabel(binding), 2.5)
        return
    end
    if gameProcessed then
        return
    end
    handleAction(actionFor(binding))
end)

-- ============================================================================
-- Public API + cleanup
-- ============================================================================
local function cleanup()
    if not state.running then
        return
    end
    state.running = false
    for _, c in ipairs(connections) do
        pcall(function()
            c:Disconnect()
        end)
    end
    table.clear(connections)
    pcall(function()
        RunService:UnbindFromRenderStep(BIND)
        RunService:UnbindFromRenderStep(SILENT_FACE_BIND)
    end)
    if oldNamecall then
        pcall(function()
            hookmetamethod(game, "__namecall", oldNamecall)
        end)
        oldNamecall = nil
    end
    pcall(restoreLocalData)
    pcall(restoreBypasses)
    clearESP()
    for _, g in ipairs({ ui, espGui, fovGui }) do
        pcall(function()
            g:Destroy()
        end)
    end
    local ok, env = pcall(function()
        return (typeof(getgenv) == "function" and getgenv()) or _G
    end)
    if ok and env and env.FacilityApex == api then
        env.FacilityApex = nil
    end
end

api = {
    state = state,
    toggle = toggleFeature,
    apex = apexStrike,
    redeem = redeemCodes,
    refreshData = function()
        refreshServerData(false)
    end,
    selectTab = selectTab,
    captureKey = startCapture,
    setKey = function(action, value)
        if not keyRows[action] then
            return false
        end
        local binding = normalizeBinding(value)
        if value ~= nil and not binding then
            return false
        end
        state.keys[action] = binding
        state.keyCapture = nil
        refreshKeyRows()
        refreshRows()
        saveConfig()
        return true
    end,
    saveConfig = saveConfig,
    saveSettings = function()
        local ok = saveConfig()
        if refreshPresetRows then
            refreshPresetRows()
        end
        return ok
    end,
    savePreset = savePreset,
    loadPreset = loadPreset,
    deletePreset = deletePreset,
    resetSettings = resetAllSettings,
    presets = presetStore,
    slider = sliders,
    bindingOfInput = bindingOfInput,
    isAlly = sameTeam,
    debugAimTarget = function(radius)
        local p, pos, world, screen = getAimTarget(radius or state.fov)
        return p and p.Name or nil, pos, world, screen
    end,
    debugSilent = function(remoteName, ...)
        if not rewriteAimCallDebug then
            return false, {}
        end
        local args = { ... }
        local changed, maxIdx = rewriteAimCallDebug(remoteName, args)
        return changed, args, maxIdx
    end,
    localData = function()
        local ch = LP.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        return {
            savedWalk = humSaved.walk,
            savedJump = humSaved.jump,
            savedJumpHeight = humSaved.jumpHeight,
            savedUseJumpPower = humSaved.useJumpPower,
            appliedWalk = humSaved.appliedWalk,
            appliedJump = humSaved.appliedJump,
            liveWalk = hum and hum.WalkSpeed or nil,
            liveJumpPower = hum and hum.JumpPower or nil,
            liveJumpHeight = hum and hum.JumpHeight or nil,
            liveUseJumpPower = hum and hum.UseJumpPower or nil,
            lightingSaved = lightingSaved ~= nil,
        }
    end,
    stop = cleanup,
    status = function()
        return {
            espCount = state.espCount,
            espCandidates = state.espCandidates,
            target = state.currentTarget and state.currentTarget.Name or nil,
            silentHook = oldNamecall ~= nil,
            silentSeen = state.silentSeen or 0,
            silentCalls = state.silentCalls or 0,
            silentHits = state.silentHits or 0,
            lastSilent = state.lastSilent,
            lastError = state.lastError,
            activeTab = state.activeTab,
            keyCapture = state.keyCapture,
            fov = state.fov,
            silentFov = state.silentFov,
            showSilentRing = state.showSilentRing,
            smooth = state.smooth,
            stats = state.stats,
            keys = state.keys,
            presets = presetStore,
            fly = state.fly,
            flyRotate = state.flyRotate,
            flySpeed = state.flySpeed,
            doorBypass = state.doorBypass,
            staffAlliance = state.staffAlliance,
            wallCheck = state.wallCheck,
            energyLock = state.energyLock,
        }
    end,
}

local ok, env = pcall(function()
    return (typeof(getgenv) == "function" and getgenv()) or _G
end)
if ok and env then
    env.FacilityApex = api
end
task.spawn(function()
    task.wait(0.25)
    refreshServerData(true)
end)
notify("Facility Apex v2.5.7 loaded - 静默准心最近 / 队友保护", 6)

-- Keep the script thread alive for normal executors.
while state.running do
    task.wait(0.5)
end
