-- Run from the addon folder: luajit tests/run.lua
-- Drives the real files against a simulated client whose frame time depends on its CVars.

local failures, count = 0, 0
local function Check(condition, message)
    count = count + 1
    if not condition then failures = failures + 1; print("FAIL " .. message) end
end

-- Simulated client

local store, timers, frameCost, combat
local maxFpsLimit

local function ResetClient()
    timers, combat, maxFpsLimit = {}, false, nil
    store = {
        RenderScale = "1", vsync = "0", useMaxFPS = "1", maxFPS = "100", useMaxFPSBk = "1",
        useTargetFPS = "1", DynamicRenderScale = "0", RAIDsettingsEnabled = "0", ffxAntiAliasingMode = "0",
        textureFilteringMode = "5", shadowTextureSize = "1024", RAIDshadowTextureSize = "1024",
        Brightness = "50", Contrast = "50", Gamma = "1", bloomUserMult = "1",
    }
    for _, name in ipairs({ "ShadowQuality", "ViewDistance", "EnvironmentDetail", "SSAO", "ComputeEffects",
        "GroundClutter", "LiquidDetail", "ParticleDensity", "OutlineMode", "TextureResolution",
        "SpellDensity", "DepthEffects", "LightMode" }) do
        store["graphics" .. name], store["raidGraphics" .. name] = "2", "2"
    end
    frameCost = function() return 0.002 end
end

local lowered = {}
local function Key(name)
    for key in pairs(store) do if key:lower() == name:lower() then return key end end
end

C_CVar = {
    GetCVar = function(name) local key = Key(name); return key and store[key] end,
    SetCVar = function(name, value)
        local key = assert(Key(name), "unknown CVar " .. name)
        if key == "maxFPS" and maxFpsLimit then value = tostring(math.min(maxFpsLimit, tonumber(value))) end
        store[key] = value
        lowered[key] = true
        -- As the client does, moving a slider overwrites the hidden setting under it.
        if key == "graphicsShadowQuality" then store.shadowTextureSize = "1024" end
    end,
}
C_VideoOptions = {
    IsSecondaryLightingSupported = function() return true end,
    IsOutlineModeSupported = function() return true end,
    IsSpellVisualDensitySystemSupported = function() return true end,
    IsLinearEnabledOnStart = function() return true end,
}
C_Timer = { After = function(_, callback) timers[#timers + 1] = callback end }
function IsGraphicsSettingValueSupported() return 0 end
function IsGraphicsCVarValueSupported() return 0 end
function AntiAliasingSupported() return true, true, true end
function GetMinRenderScale() return 1 / 3 end
function InCombatLockdown() return combat end
function IsInInstance() return false, "none" end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function CopyTable(t)
    local copy = {}
    for k, v in pairs(t) do copy[k] = type(v) == "table" and CopyTable(v) or v end
    return copy
end
StaticPopupDialogs = {}
function StaticPopup_Show() end

local addon = { printed = {}, events = {} }
function addon:Print(text) self.printed[#self.printed + 1] = text end
function addon:RegisterChatCommand() end
function addon:RegisterEvent(event, handler) self.events[event] = handler end
function addon:GetArgs(input) return input:match("(%S*)%s*(%S*)") end
function LibStub(name)
    if name == "AceAddon-3.0" then return { NewAddon = function() return addon end } end
    return { New = function(_, _, defaults) return { global = CopyTable(defaults.global), defaults = defaults } end }
end

local ns = {}
for _, file in ipairs({ "Solver", "Catalogue", "CVars", "Tweaks", "Benchmark", "MacTweaks" }) do
    assert(loadfile(file .. ".lua"))("MacTweaks", ns)
end
function addon:RegisterOptions() end
function addon:RefreshPanel() end
function addon:ShowProgress() end
function addon:HideProgress() end
function addon:OpenPanel() end
function addon:ClosePanel() end

local function RunTimers()
    local due = timers
    timers = {}
    for _, callback in ipairs(due) do callback() end
end

local function Login()
    ResetClient()
    addon.printed = {}
    addon:OnInitialize()
    addon:OnEnable()
    return addon.db.global
end

local function FrameTime()
    local time = frameCost()
    if store.useMaxFPS == "1" then time = math.max(time, 1 / tonumber(store.maxFPS)) end
    return time
end

local function RunCheck(maxFrames)
    addon:StartCheck()
    local frames = 0
    while ns.Benchmark.IsRunning() and frames < (maxFrames or 1e6) do
        ns.Benchmark.Tick(FrameTime())
        frames = frames + 1
    end
end

local function Copy(t) return CopyTable(t) end
local function Same(a, b)
    for k, v in pairs(a) do if tonumber(v) ~= tonumber(b[k]) then return false, k end end
    return true
end

-- Shadows cost up to 3 ms, SSAO up to 1 ms, render scale 2 ms at 100%; the rest is free.
local function TypicalCost()
    return 0.002 + tonumber(store.graphicsShadowQuality) / 5 * 0.003
        + tonumber(store.graphicsSSAO) / 4 * 0.001 + tonumber(store.RenderScale) ^ 2 * 0.002
end

-- Solver

do
    local Solver = ns.Solver
    local report = { floorTime = 0.005, noise = 0.0001, costScale = 1, dims = {
        { key = "a", weight = 5, levels = { 0, 1, 2 }, measured = { [3] = 0.004 } },
        { key = "b", weight = 5, levels = { 0, 1, 2 }, measured = { [3] = 0.00005 } },
    } }
    local solution = Solver.Solve(report, 1 / 0.0071)
    Check(solution.picks.b == 3, "a cost inside the noise is free, so it goes to the top")
    Check(solution.picks.a == 2, "an expensive setting stops where the budget does")
    Check(solution.reachable, "the target is reachable")
    solution = Solver.Solve(report, 1000)
    Check(not solution.reachable and solution.picks.a == 1 and solution.picks.b == 3,
        "an unreachable target only keeps free upgrades")
    Check(Solver.Solve(report, 60, { a = 1 }).picks.a == 1, "a locked setting doesn't move")
    local samples = {}
    for i = 1, 100 do samples[i] = 0.01 end
    samples[50] = 1
    Check(math.abs(Solver.FrameTime(samples) - 0.01) < 1e-9, "a hitch doesn't count")
end

-- A whole check

do
    local db = Login()
    frameCost = TypicalCost
    db.cap, db.headroom = 120, 1.25
    local before = Copy(store)
    RunCheck()
    RunTimers()
    local same, which = Same(before, store)
    Check(same, "a check puts every setting back: " .. tostring(which))
    Check(db.report ~= nil, "a check leaves a report")
    Check(db.pendingRestore == nil, "nothing is left to restore")
    Check(db.report.validated.fps >= 150 * 0.97, "the result holds cap x headroom")

    addon:Apply()
    Check(store.maxFPS == "120" and store.useMaxFPS == "1", "applying sets the cap")
    Check(store.graphicsViewDistance == "9", "free settings are raised to the top")
    Check(store.RenderScale == "1", "render scale is left alone by default")
    Check(store.graphicsDepthEffects == "2" and store.graphicsLightMode == "2", "unticked settings are left alone")
    Check(1 / TypicalCost() >= 150 * 0.97, "the applied settings hold the target")
    addon:Undo()
    RunTimers()
    Check(Same(before, store), "undo puts everything back")
end

do -- render scale never moves during a check unless ticked
    local db = Login()
    frameCost = TypicalCost
    lowered = {}
    RunCheck()
    Check(not lowered.RenderScale, "an unticked render scale isn't written at all")
    Login()
    frameCost = TypicalCost
    db = addon.db.global
    db.tune.renderscale, db.cap, db.headroom = true, 240, 1.25
    RunCheck(); RunTimers(); addon:Apply()
    Check(tonumber(store.RenderScale) < 1 and tonumber(store.RenderScale) >= 0.7 - 1e-6,
        "a ticked render scale goes down, but not below its minimum")
end

do -- progress, on a check that needs extra steps to correct itself
    local db = Login()
    frameCost = function()
        local shadows, ssao = tonumber(store.graphicsShadowQuality) / 5, tonumber(store.graphicsSSAO) / 4
        return 0.004 + shadows * 0.002 + ssao * 0.002 + shadows * ssao * 0.003
    end
    db.cap, db.headroom = 120, 1.2
    addon:StartCheck()
    local last, backwards, biggest, left = 0, false, 0, nil
    local _, _, first = ns.Benchmark.Progress()
    while ns.Benchmark.IsRunning() do
        local _, fraction, seconds = ns.Benchmark.Progress()
        backwards = backwards or fraction < last or fraction > 1 or seconds < 0
        biggest = math.max(biggest, fraction - last)
        last, left = fraction, seconds
        ns.Benchmark.Tick(FrameTime())
    end
    Check(not backwards, "progress never goes backwards or past the end")
    Check(biggest < 0.01, "progress moves smoothly")
    Check(last > 0.99 and left < 0.1, "progress ends at the end")
    Check(first > 60 and first < 180, "the time left starts out believable")
end

do -- 240 Hz
    local db = Login()
    frameCost = function() return 0.001 + tonumber(store.graphicsShadowQuality) * 0.0005 end
    addon:OnSlashCommand("cap 240")
    Check(db.cap == 240, "the cap can be set to 240")
    RunCheck(); RunTimers(); addon:Apply()
    Check(store.maxFPS == "240", "240 reaches the game")
    maxFpsLimit, store.maxFPS = 200, "100"
    addon.printed = {}
    addon:Apply()
    Check(#addon.printed == 1 and addon.printed[1]:find("200"), "a cap the game refuses is reported")
end

do -- settings that cost more together than apart
    local db = Login()
    frameCost = function()
        local shadows, ssao = tonumber(store.graphicsShadowQuality) / 5, tonumber(store.graphicsSSAO) / 4
        return 0.004 + shadows * 0.002 + ssao * 0.002 + shadows * ssao * 0.003
    end
    db.cap, db.headroom = 120, 1.2
    RunCheck()
    Check(db.report.costScale > 1 and db.report.validated.fps >= 144 * 0.97, "a missed target is corrected")
end

-- Interruptions

do
    local db = Login()
    frameCost = TypicalCost
    local before = Copy(store)
    RunCheck(3000)
    addon.events.PLAYER_REGEN_DISABLED()
    RunTimers()
    Check(not ns.Benchmark.IsRunning() and Same(before, store), "combat stops a check and restores")
    Check(db.report == nil, "an interrupted check leaves no report")

    RunCheck(3000)
    Check(db.pendingRestore ~= nil, "a running check has saved what to put back")
    ns.Benchmark.Stop("reload")
    RunTimers()

    store.vsync = "1"
    addon:StartCheck()
    Check(not ns.Benchmark.IsRunning(), "a check won't start with VSync on")
end

do -- an error in the check still restores
    Login()
    frameCost = TypicalCost
    local before, real = Copy(store), ns.Solver.Solve
    ns.Solver.Solve = function() error("boom") end
    RunCheck(); RunTimers()
    ns.Solver.Solve = real
    Check(Same(before, store) and addon.printed[1]:find("boom"), "an error restores and is reported")
end

-- Hidden settings and picture

do
    local db = Login()
    frameCost = TypicalCost
    local item
    for _, candidate in ipairs(ns.Tweaks.items) do if candidate.name == "shadowTextureSize" then item = candidate end end
    ns.Tweaks.Set(db.tweaks, item, 2048)
    Check(store.shadowTextureSize == "2048" and store.RAIDshadowTextureSize == "2048", "a hidden setting covers raids too")
    RunCheck(); RunTimers()
    Check(store.shadowTextureSize == "2048", "a hidden setting survives a check")
    addon:Apply(); RunTimers()
    Check(store.shadowTextureSize == "2048", "and applying the result")
    ns.Tweaks.Reset(db.tweaks, item)
    Check(store.shadowTextureSize == "1024" and store.RAIDshadowTextureSize == "1024", "reset puts it back")
    ns.Tweaks.ApplyLook(db.tweaks, ns.Tweaks.looks[2])
    Check(store.Contrast == "60", "a look sets the picture")
    addon:Undo(); RunTimers()
    Check(store.Contrast == "60", "undoing a result keeps a look chosen since")
    addon:RestoreOriginal(); RunTimers()
    Check(store.Contrast == "50" and store.maxFPS == "100", "original goes all the way back")
end

do -- raid settings
    local db = Login()
    frameCost = TypicalCost
    db.cap, db.headroom, db.raid, db.raidHeadroom = 120, 1.25, true, 1.75
    RunCheck(); RunTimers(); addon:Apply()
    Check(store.RAIDsettingsEnabled == "1", "raid settings are switched on")
    Check(tonumber(store.raidGraphicsShadowQuality) < tonumber(store.graphicsShadowQuality),
        "raid settings leave more headroom")
end

-- The window: every widget is a stand-in, so this only proves the code runs, not that it
-- looks right. A method missing from the list is an error, which catches typos.

do
    local scripts, texts, editText, cursor = {}, {}, "", 0
    local values = { GetWidth = 340, GetStringHeight = 24, GetLeft = 0, GetEffectiveScale = 1 }
    local ignored = {}
    for name in ([[SetPoint SetAllPoints ClearAllPoints SetSize SetWidth SetHeight SetColorTexture SetTextColor
        SetFont SetJustifyH SetJustifyV SetWordWrap SetSpacing SetFrameStrata SetMovable SetClampedToScreen
        EnableMouse RegisterForDrag SetAutoFocus SetEnabled SetAlpha SetShown SetScrollChild SetVerticalScroll
        ClearFocus HighlightText StartMoving StopMovingOrSizing SetOwner AddLine]]):gmatch("%S+") do
        ignored[name] = function() end
    end
    local function Widget()
        local widget, shown = {}, true
        local methods = {
            CreateTexture = Widget, CreateFontString = Widget,
            HasFocus = function() return false end,
            IsShown = function() return shown end,
            Show = function() shown = true end,
            Hide = function() shown = false end,
            GetText = function() return editText end,
            SetText = function(_, text) assert(type(text) == "string", "SetText needs text"); texts[text] = true end,
            SetScript = function(_, event, run) scripts[#scripts + 1] = { event = event, run = run, widget = widget } end,
        }
        return setmetatable(widget, { __index = function(_, name)
            return methods[name] or ignored[name] or values[name] and function() return values[name] end
        end })
    end
    CreateFrame, GameTooltip, UIParent, UISpecialFrames = Widget, Widget(), Widget(), {}
    GameTooltip_Hide, HideUIPanel, SettingsPanel = function() end, function() end, {}
    GetCursorPosition = function() return cursor end
    UnitClass = function() return "Mage", "MAGE" end
    C_ClassColor = { GetClassColor = function() return { r = 1, g = 1, b = 1 } end }
    C_AddOns = { GetAddOnMetadata = function() return "1" end }
    Settings = { RegisterCanvasLayoutCategory = Widget, RegisterAddOnCategory = function() end }
    for _, file in ipairs({ "Widgets", "Panel", "Pages", "Progress" }) do assert(loadfile(file .. ".lua"))("MacTweaks", ns) end

    local db = Login()
    frameCost = TypicalCost
    addon:TogglePanel()
    -- Driven only by the addon's own OnUpdate handlers, as the game would.
    addon:StartCheck()
    for _ = 1, 100000 do
        if not ns.Benchmark.IsRunning() then break end
        local elapsed = FrameTime()
        for _, script in ipairs(scripts) do
            if script.event == "OnUpdate" and script.run then script.run(script.widget, elapsed) end
        end
    end
    Check(db.report ~= nil, "the addon drives a check to the end by itself")
    RunTimers()
    -- Clicking a page builds it, which adds scripts, so this walks a growing list.
    local index = 1
    while scripts[index] do
        local script = scripts[index]
        if script.run then script.run(script.widget, 0) end
        RunTimers()
        index = index + 1
    end
    ns.Benchmark.Stop(); RunTimers()
    for _, text in ipairs({ "TARGET", "Frame rate cap", "Shadow resolution", "Contrast", "Raid headroom",
        "Your settings", "Stand still. Moving stops the check." }) do
        Check(texts[text], "every page is built: " .. text)
    end

    -- A slider on its own: typing, dragging and units.
    local set = {}
    local first = #scripts + 1
    ns.Widgets.Slider(Widget(), 0, { label = "x", min = 1, max = 2.5, step = 0.05, unit = 100, suffix = "%",
        get = function() return 1.25 end, set = function(value) set[#set + 1] = value end }).Refresh()
    Check(texts["125%"], "a percentage is shown as one")
    local run = {}
    for i = first, #scripts do run[scripts[i].event] = scripts[i].run end
    editText = "150%"
    run.OnEditFocusLost()
    Check(math.abs(set[1] - 1.5) < 1e-9, "a typed percentage is understood")
    editText = "9999"
    run.OnEditFocusLost()
    Check(set[2] == 2.5, "a typed value stays in range")
    cursor = 340
    run.OnMouseDown()
    Check(#set == 2, "dragging doesn't set anything yet")
    run.OnMouseUp()
    Check(#set == 3 and set[3] == 2.5, "letting go does")
end

print(("%d checks, %d failed"):format(count, failures))
os.exit(failures == 0 and 0 or 1)
