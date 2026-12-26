local _, ns = ...
local MacTweaks = ns.addon
local Benchmark, Catalogue, CVars, Solver, Tweaks, W =
    ns.Benchmark, ns.Catalogue, ns.CVars, ns.Solver, ns.Tweaks, ns.Widgets

local ACCENT = W.ACCENT
local STATUS_H = 66

local function DB() return MacTweaks.db.global end

-- Runs change unless a check is using the settings, then shows the result.
local function Change(change)
    if MacTweaks:IsBusy() then
        MacTweaks:Print("Wait for the check to finish.")
    else
        local refused = change()
        if refused then MacTweaks:PrintRefused(refused) end
    end
    MacTweaks:RefreshPanel()
end

-- Collects rows as they're added, and refreshes them together.
local function NewRows()
    local rows = {}
    function rows:Add(builder, parent, y, opts)
        local row, height = builder(parent, y, opts)
        self[#self + 1] = row
        return y - height
    end
    function rows:Refresh()
        for _, row in ipairs(self) do row.Refresh() end
    end
    return rows
end

local function Setting(key, opts, apply)
    opts.get = function() return DB()[key] end
    opts.set = function(value)
        Change(function()
            DB()[key] = value
            if apply then apply() end
        end)
    end
    return opts
end

-- Check: target

local function BuildTarget(rows, card)
    local y = rows:Add(W.Slider, card, 0, {
        label = "Frame rate cap", suffix = " fps", min = MacTweaks.CAP_MIN, max = MacTweaks.CAP_MAX, step = 1,
        tip = "What the game is held to. Drag, or type a number.",
        get = function() return DB().cap end,
        set = function(value) MacTweaks:SetCap(value) end,
    })
    y = rows:Add(W.Slider, card, y, {
        label = "Headroom", unit = 100, suffix = "%", step = 0.05,
        min = MacTweaks.HEADROOM_MIN, max = MacTweaks.HEADROOM_MAX,
        tip = "The uncapped frame rate to aim for, as a share of the cap. More leaves the GPU idle for longer, "
            .. "so it runs cooler and quieter.",
        get = function() return DB().headroom end,
        set = function(value) MacTweaks:SetHeadroom(value) end,
    })
    local aim, height = W.Paragraph(card, y, "", 40)
    return y - height, function()
        aim:SetText(("Looks for settings that could make %d fps uncapped, then holds the game at %d."):format(
            DB().cap * DB().headroom + 0.5, DB().cap))
    end
end

-- Check: result

local function StatusText(report, solution)
    if Benchmark.IsRunning() then
        return "Checking. Stand still."
    elseif not report then
        return "Stand still somewhere typical and start a check. It takes a couple of minutes, "
            .. "and your settings go back when it ends."
    end
    local target = DB().cap * DB().headroom
    local own = ("Your settings ran at %d fps uncapped.\n"):format(report.ownFps + 0.5)
    if not solution.reachable then
        return own .. ("%d isn't reachable here: with everything ticked at its lowest it made %d. "
            .. "Lower the cap or the headroom."):format(target + 0.5, 1 / report.floorTime)
    end
    local validated = report.validated
    if validated and math.abs(validated.target - target) < 0.5 then
        return own .. ("The result measured %d, aiming for %d."):format(validated.fps + 0.5, target + 0.5)
    end
    return own .. ("The result should make about %d, aiming for %d. Not measured at this target."):format(
        solution.fps + 0.5, target + 0.5)
end

local function CreateActions(card, y)
    local start = W.Button(card, "Start check", 110, function()
        if Benchmark.IsRunning() then Benchmark.Stop() else MacTweaks:StartCheck() end
    end, true)
    start:SetPoint("TOPLEFT", W.PAD, y)
    local apply = W.Button(card, "Apply", 80, function() MacTweaks:Apply() end)
    apply:SetPoint("LEFT", start, "RIGHT", 8, 0)
    local undo = W.Button(card, "Undo", 80, function() MacTweaks:Undo() end)
    undo:SetPoint("LEFT", apply, "RIGHT", 8, 0)
    return function()
        start:SetLabel(Benchmark.IsRunning() and "Stop" or "Start check")
        apply:SetUsable(DB().report ~= nil and not MacTweaks:IsBusy())
        undo:SetUsable(DB().undo ~= nil and not MacTweaks:IsBusy())
    end
end

local function BuildResult(card)
    local status = W.Paragraph(card, 0, "", STATUS_H)
    local refreshActions = CreateActions(card, -STATUS_H - 8)
    return -STATUS_H - 38, function(report, solution)
        status:SetText(StatusText(report, solution))
        refreshActions()
    end
end

-- Check: settings table

local COLUMNS = { now = 250, result = 360, cost = 470 }
local COLUMN_W = 105

local function Cell(row, x, alpha)
    local cell = W.Text(row, nil, alpha)
    cell:SetPoint("LEFT", x, 0)
    cell:SetWidth(COLUMN_W)
    return cell
end

local function AddTableHeader(card)
    local row = CreateFrame("Frame", nil, card)
    row:SetSize(card:GetWidth(), 20)
    row:SetPoint("TOPLEFT")
    Cell(row, W.PAD, 0.4):SetText("Setting")
    Cell(row, COLUMNS.now, 0.4):SetText("Now")
    Cell(row, COLUMNS.result, 0.4):SetText("Result")
    Cell(row, COLUMNS.cost, 0.4):SetText("Cost at highest")
    local tune = W.Text(row, nil, 0.4, "RIGHT")
    tune:SetPoint("RIGHT", -W.PAD, 0)
    tune:SetText("Tune")
    return -20
end

local function FormatCost(report, dim)
    local costs = Solver.Costs(dim, report.noise, report.costScale)
    local cost = costs[#costs]
    return cost == 0 and "free" or ("%.2f ms"):format(cost * 1000)
end

local function AddSettingRow(card, y, entry)
    local row = W.Row(card, y)
    W.Label(row, entry.label, card:GetWidth() - COLUMNS.now + 8)
    W.Tooltip(row, entry.label, entry.warning)
    local now, result, cost = Cell(row, COLUMNS.now, 0.6), Cell(row, COLUMNS.result), Cell(row, COLUMNS.cost, 0.6)
    result:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    local switch = W.Switch(row, function()
        Change(function() MacTweaks:SetTuned(entry.key, not DB().tune[entry.key]) end)
    end)
    switch:SetPoint("RIGHT", -W.PAD, 0)
    return function(report, solution, dim)
        switch:ShowState(DB().tune[entry.key])
        now:SetText(Catalogue.Format(entry, CVars.Read(entry.cvar)))
        result:SetText(dim and Catalogue.Format(entry, dim.levels[solution.picks[dim.key]]) or "")
        cost:SetText(dim and FormatCost(report, dim) or "")
    end
end

local function BuildTable(card)
    local y, refreshers = AddTableHeader(card), {}
    for _, entry in ipairs(Catalogue.entries) do
        if Catalogue.IsAvailable(entry) then
            refreshers[entry.key] = AddSettingRow(card, y, entry)
            y = y - W.ROW_H
        end
    end
    return y, function(report, solution)
        local dims = {}
        for _, dim in ipairs(report and report.dims or {}) do dims[dim.key] = dim end
        for key, refresh in pairs(refreshers) do refresh(report, solution, dims[key]) end
    end
end

local function BuildCheckPage(layout)
    local rows = NewRows()
    local refreshAim, refreshResult, refreshTable
    local function Keep(assign, build)
        return function(card)
            local y, refresh = build(card)
            assign(refresh)
            return y
        end
    end
    layout:Card("Target", Keep(function(f) refreshAim = f end, function(card) return BuildTarget(rows, card) end))
    layout:Card("Result", Keep(function(f) refreshResult = f end, BuildResult))
    layout:Card("Settings", Keep(function(f) refreshTable = f end, BuildTable), true)
    return function()
        local report, solution = DB().report, MacTweaks:Solve()
        rows:Refresh()
        refreshAim()
        refreshResult(report, solution)
        refreshTable(report, solution)
    end
end

-- Hidden settings and picture

local function AddTweak(rows, card, y, item)
    local isToggle = item.isToggle
    return rows:Add(isToggle and W.Toggle or W.Slider, card, y, {
        label = item.label, tip = item.tip, min = item.min, max = item.max, step = item.step, live = item.live,
        get = function()
            local value = tonumber(CVars.Read(item.name)) or item.min
            if isToggle then return value ~= 0 end
            return value
        end,
        set = function(value)
            if isToggle then value = value and 1 or 0 end
            Change(function() return Tweaks.Set(DB().tweaks, item, value) end)
        end,
        isChanged = function() return DB().tweaks[item.name] ~= nil end,
        reset = function() Change(function() Tweaks.Reset(DB().tweaks, item) end) end,
    })
end

local function AddTweaks(rows, card, y, items)
    for _, item in ipairs(items) do
        if Tweaks.IsAvailable(item) then y = AddTweak(rows, card, y, item) end
    end
    return y
end

local function BuildHiddenPage(layout)
    local rows = NewRows()
    layout:Card("About these", function(card)
        local _, height = W.Paragraph(card, 0,
            "Settings the game's own menu doesn't show. A check doesn't touch them, and they're put back after its "
            .. "result is applied. They cover raids too. The x next to a setting undoes your change.")
        return -height
    end, true)
    for _, group in ipairs(Tweaks.hidden) do
        layout:Card(group.title, function(card) return AddTweaks(rows, card, 0, group.items) end)
    end
    return function() rows:Refresh() end
end

local function BuildPicturePage(layout)
    local rows = NewRows()
    layout:Card("Looks", function(card)
        local x = W.PAD
        for _, look in ipairs(Tweaks.looks) do
            local button = W.Button(card, look.name, 120, function()
                Change(function() Tweaks.ApplyLook(DB().tweaks, look) end)
            end)
            button:SetPoint("TOPLEFT", x, -4)
            x = x + 128
        end
        local _, height = W.Paragraph(card, -34, "Starting points. Adjust them below to suit your screen and room.")
        return -34 - height
    end, true)
    layout:Card("Adjust", function(card) return AddTweaks(rows, card, 0, Tweaks.picture) end, true)
    return function() rows:Refresh() end
end

-- Options

local function BuildOptionsPage(layout)
    local rows = NewRows()
    layout:Card("Render scale", function(card)
        local y = rows:Add(W.Slider, card, 0, Setting("scaleMin", {
            label = "Lowest allowed", unit = 100, suffix = "%", min = 0.5, max = 0.95, step = 0.05,
        }, function() MacTweaks:ForgetReport() end))
        local _, height = W.Paragraph(card, y, "Only used when Render Scale is ticked for tuning. Otherwise it's never "
            .. "touched. Changing this needs a new check.")
        return y - height
    end)
    layout:Card("Raids and battlegrounds", function(card)
        local y = rows:Add(W.Toggle, card, 0, Setting("raid", { label = "Set raid graphics too" }))
        y = rows:Add(W.Slider, card, y, Setting("raidHeadroom", {
            label = "Raid headroom", unit = 100, suffix = "%", min = MacTweaks.HEADROOM_MIN, max = 4, step = 0.05,
        }))
        local _, height = W.Paragraph(card, y, "Apply also fills in the game's separate raid settings and switches them "
            .. "on. They're estimated from the same check, not measured in a raid.")
        return y - height
    end)
    layout:Card("Start over", function(card)
        local _, height = W.Paragraph(card, 0, "Puts every setting back to how it was before MacTweaks first ran, "
            .. "hidden settings and picture included.")
        W.Button(card, "Restore originals", 150, function() MacTweaks:RestoreOriginal() end)
            :SetPoint("TOPLEFT", W.PAD, -height)
        return -height - 30
    end)
    layout:Card("Commands", function(card)
        local _, height = W.Paragraph(card, 0, table.concat(MacTweaks.HELP, "\n"))
        return -height
    end)
    return function() rows:Refresh() end
end

for _, page in ipairs({
    { label = "Check", build = BuildCheckPage },
    { label = "Hidden settings", build = BuildHiddenPage },
    { label = "Picture", build = BuildPicturePage },
    { label = "Options", build = BuildOptionsPage },
}) do ns.pages[#ns.pages + 1] = page end
