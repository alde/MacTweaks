local ADDON_NAME, ns = ...

local MacTweaks = LibStub("AceAddon-3.0"):NewAddon(ADDON_NAME, "AceConsole-3.0", "AceEvent-3.0")
ns.addon = MacTweaks

local Benchmark, Catalogue, CVars, Solver, Tweaks =
    ns.Benchmark, ns.Catalogue, ns.CVars, ns.Solver, ns.Tweaks

MacTweaks.CAP_MIN, MacTweaks.CAP_MAX = 30, 500
MacTweaks.HEADROOM_MIN, MacTweaks.HEADROOM_MAX = 1, 2.5
local REASSERT_DELAY = 1 -- seconds; the game can re-derive hidden settings a moment late
local CONFIRM_SECONDS = 20
local CONFIRM_POPUP = "MACTWEAKS_KEEP"

local defaults = {
    global = {
        cap = 120,
        headroom = 1.25,    -- uncapped frame rate to aim for, as a multiple of the cap
        raid = false,       -- also set the raid and battleground copy
        raidHeadroom = 1.75,
        scaleMin = 0.7,     -- lowest render scale, only used once the player ticks it
        tune = Catalogue.TuneDefaults(),
        tweaks = {},
        report = nil,
        original = nil,     -- settings from before MacTweaks first ran
        undo = nil,         -- settings from before the last Apply
        pendingRestore = nil, -- settings a check still has to put back
    },
}

-- Lifecycle

function MacTweaks:OnInitialize()
    self.db = LibStub("AceDB-3.0"):New("MacTweaksDB", defaults, true)
    if not Benchmark.IsCurrent(self.db.global.report) then self.db.global.report = nil end
    self:RegisterChatCommand("mactweaks", "OnSlashCommand")
    self:RegisterChatCommand("mtw", "OnSlashCommand")
    self:RegisterConfirmPopup()
    self:RegisterOptions()
end

function MacTweaks:OnEnable()
    local db = self.db.global
    db.original = db.original or CVars.Snapshot()
    self:RestorePending()
    self:RegisterEvent("PLAYER_REGEN_DISABLED", function() Benchmark.Stop("you entered combat") end)
    self:RegisterEvent("PLAYER_REGEN_ENABLED", "RestorePending")
    self:RegisterEvent("PLAYER_STARTED_MOVING", function() Benchmark.Stop("you moved") end)
    self:RegisterEvent("PLAYER_LEAVING_WORLD", function() Benchmark.Stop("the world unloaded") end)
end

-- The check

local function IsUsingRaidSettings()
    local _, instanceType = IsInInstance()
    return (instanceType == "raid" or instanceType == "pvp") and tonumber(CVars.Read("RAIDsettingsEnabled")) == 1
end

function MacTweaks:WhyNotCheck()
    if InCombatLockdown() then return "You're in combat." end
    if tonumber(CVars.Read("vsync")) == 1 then
        return "Turn VSync off first (Options > Graphics). It holds frame rate to your screen's refresh rate, "
            .. "which hides what your settings cost."
    end
    if IsUsingRaidSettings() then return "Your raid settings are active here. Run it outside the instance." end
    if #Benchmark.Plan(self.db.global) == 0 then return "Tick at least one setting to tune." end
end

function MacTweaks:StartCheck()
    if self:IsBusy() then return end
    local problem = self:WhyNotCheck()
    if problem then return self:Print(problem) end
    local db = self.db.global
    db.pendingRestore = CVars.Snapshot()
    Benchmark.Start(db, db.cap * db.headroom, Tweaks.Overrides(db.tweaks),
        function(report, reason) self:FinishCheck(report, reason) end)
    self:ClosePanel()
    self:ShowProgress()
end

function MacTweaks:FinishCheck(report, reason)
    self:HideProgress()
    self:RestorePending()
    if report then
        self.db.global.report = report
        self:OpenPanel()
    else
        self:Print("Check stopped: " .. (reason or "cancelled") .. ". Your settings are back as they were.")
    end
    self:RefreshPanel()
end

-- Kept until it has been written twice out of combat, so a reload or a fight can't leave
-- the player on the check's test settings. Anything still refused is reported, not retried
-- for ever.
function MacTweaks:RestorePending()
    local db = self.db.global
    if not db.pendingRestore or Benchmark.IsRunning() then return end
    CVars.Write(db.pendingRestore)
    C_Timer.After(REASSERT_DELAY, function()
        if not db.pendingRestore or Benchmark.IsRunning() then return end
        local refused = CVars.Write(db.pendingRestore)
        if #refused > 0 and InCombatLockdown() then return end
        db.pendingRestore = nil
        self:PrintRefused(refused)
        self:RefreshPanel()
    end)
end

-- A check, or the restore after it, would overwrite anything changed meanwhile.
function MacTweaks:IsBusy()
    return Benchmark.IsRunning() or self.db.global.pendingRestore ~= nil
end

-- Applying

-- Settings with no raid copy are shared, so the raid solution has to live with the
-- world's choice for them.
local function SharedLevels(report, picks)
    local locked = {}
    for _, dim in ipairs(report.dims) do
        if not Catalogue.Get(dim.key).raid then locked[dim.key] = picks[dim.key] end
    end
    return locked
end

-- The world solution and, if raid settings are on, the raid one. Nil before a check.
function MacTweaks:Solve()
    local db = self.db.global
    if not db.report then return nil end
    local world = Solver.Solve(db.report, db.cap * db.headroom)
    local raid = db.raid
        and Solver.Solve(db.report, db.cap * db.raidHeadroom, SharedLevels(db.report, world.picks)) or nil
    return world, raid
end

function MacTweaks:ResultChanges()
    local db = self.db.global
    local world, raid = self:Solve()
    local changes = {}
    local function Add(name, value) changes[#changes + 1] = { name = name, value = value } end
    for _, dim in ipairs(db.report.dims) do
        local entry = Catalogue.Get(dim.key)
        Add(entry.cvar, dim.levels[world.picks[dim.key]])
        if raid and entry.raid then Add(Catalogue.RaidCVar(entry), dim.levels[raid.picks[dim.key]]) end
    end
    if raid then Add("RAIDsettingsEnabled", 1) end
    Add("maxFPS", db.cap)
    Add("useMaxFPS", 1)
    return changes
end

function MacTweaks:Apply()
    local db = self.db.global
    if InCombatLockdown() then return self:Print("Not in combat.") end
    if self:IsBusy() then return self:Print("Wait for the check to finish.") end
    if not db.report then return self:Print("Run a check first.") end
    db.undo = CVars.Snapshot()
    local refused = CVars.Write(self:ResultChanges())
    CVars.Write(Tweaks.Overrides(db.tweaks))
    C_Timer.After(REASSERT_DELAY, function() CVars.Write(Tweaks.Overrides(db.tweaks)) end)
    self:PrintRefused(refused)
    StaticPopup_Show(CONFIRM_POPUP)
    self:RefreshPanel()
end

-- Hidden and picture changes made since the snapshot stay: undo is for the check's result.
local function WithOverrides(snapshot, overrides)
    local values = {}
    for _, change in ipairs(overrides) do values[change.name] = change.value end
    for _, saved in ipairs(snapshot) do
        if values[saved.name] ~= nil then saved.value = values[saved.name] end
    end
    return snapshot
end

function MacTweaks:Undo()
    local db = self.db.global
    if not db.undo then return self:Print("Nothing to undo.") end
    db.pendingRestore, db.undo = WithOverrides(db.undo, Tweaks.Overrides(db.tweaks)), nil
    self:RestorePending()
    self:Print("Settings put back.")
    self:RefreshPanel()
end

function MacTweaks:RestoreOriginal()
    local db = self.db.global
    Benchmark.Stop("restoring your original settings")
    wipe(db.tweaks)
    db.pendingRestore, db.undo = CopyTable(db.original), nil
    self:RestorePending()
    self:Print("Settings are back to how they were before MacTweaks first ran.")
    self:RefreshPanel()
end

function MacTweaks:RegisterConfirmPopup()
    StaticPopupDialogs[CONFIRM_POPUP] = {
        text = "Keep these graphics settings?",
        button1 = "Keep",
        button2 = "Put back",
        timeout = CONFIRM_SECONDS, -- no answer counts as no, in case the screen is unreadable
        whileDead = true,
        hideOnEscape = true,
        OnCancel = function() MacTweaks:Undo() end,
    }
end

function MacTweaks:PrintRefused(refused)
    for _, change in ipairs(refused) do
        self:Print(("%s: asked for %s, the game settled on %s."):format(
            change.name, tostring(change.value), tostring(change.actual)))
    end
end

-- Preferences

local function Clamp(value, low, high)
    return math.min(high, math.max(low, value))
end

function MacTweaks:SetCap(cap)
    self.db.global.cap = Clamp(math.floor(cap + 0.5), self.CAP_MIN, self.CAP_MAX)
    self:RefreshPanel()
end

function MacTweaks:SetHeadroom(headroom)
    self.db.global.headroom = Clamp(headroom, self.HEADROOM_MIN, self.HEADROOM_MAX)
    self:RefreshPanel()
end

-- What gets tuned changes what the floor means, so the old measurements no longer fit.
function MacTweaks:SetTuned(key, tuned)
    self.db.global.tune[key] = tuned
    self:ForgetReport()
end

function MacTweaks:ForgetReport()
    self.db.global.report = nil
    self:RefreshPanel()
end

-- Slash commands

MacTweaks.HELP = {
    "/mtw - open the window",
    "/mtw check - run a check where you're standing",
    "/mtw stop - stop it",
    "/mtw cap 240 - set the frame rate cap",
    "/mtw headroom 125 - uncapped frame rate to aim for, as a percentage of the cap",
    "/mtw apply - apply the result",
    "/mtw undo - undo the last apply",
    "/mtw original - back to how things were before MacTweaks",
}

local COMMANDS = {
    [""] = function(self) self:TogglePanel() end,
    check = function(self) self:StartCheck() end,
    stop = function() Benchmark.Stop() end,
    apply = function(self) self:Apply() end,
    undo = function(self) self:Undo() end,
    original = function(self) self:RestoreOriginal() end,
    cap = function(self, value)
        if value then self:SetCap(value) end
        self:Print(("Cap: %d fps."):format(self.db.global.cap))
    end,
    headroom = function(self, value)
        if value then self:SetHeadroom(value / 100) end
        self:Print(("Headroom: %d%%."):format(self.db.global.headroom * 100 + 0.5))
    end,
}

function MacTweaks:OnSlashCommand(input)
    local name, argument = self:GetArgs(input, 2)
    local command = COMMANDS[(name or ""):lower()]
    if command then return command(self, tonumber(argument)) end
    for _, line in ipairs(self.HELP) do self:Print(line) end
end
