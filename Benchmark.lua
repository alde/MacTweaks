local _, ns = ...

-- Measures what each setting costs on this machine, in this spot.
--
--   1. The player's own settings, uncapped, for comparison.
--   2. Every tuned setting at its lowest.
--   3. Each setting raised on its own, which gives its cost.
--   4. The lowest again: how far that moved is the noise, heat included.
--   5. The solved combination, corrected and retried if it misses the target.
--
-- It runs as a coroutine fed by Tick, so a simulated clock can drive it in tests.

local Benchmark = {}
ns.Benchmark = Benchmark

local Solver, Catalogue, CVars = ns.Solver, ns.Catalogue, ns.CVars

local REPORT_VERSION = 1
local SETTLE_SECONDS = 2    -- shaders and scenery catch up after a change
local REASSERT_SECONDS = 0.5 -- the game has re-derived hidden settings by then
local MEASURE_SECONDS = 3
local STEP_SECONDS = SETTLE_SECONDS + MEASURE_SECONDS
local MEASURE_MIN_FRAMES = 60
local MIN_NOISE = 0.00005   -- 0.05 ms; two floor readings can agree by luck
local MAX_ATTEMPTS = 4
local MISS_TOLERANCE = 1.02 -- a reading 2% slow is a wobble, not a miss
local FIXED_STEPS = 4       -- own settings, floor, floor again, first validation

local run

function Benchmark.IsRunning()
    return run ~= nil
end

function Benchmark.IsCurrent(report)
    return report ~= nil and report.version == REPORT_VERSION
end

function Benchmark.Plan(options)
    local dims = {}
    for _, entry in ipairs(Catalogue.entries) do
        if options.tune[entry.key] and Catalogue.IsAvailable(entry) then
            local levels = Catalogue.Levels(entry, options)
            if #levels > 1 then
                dims[#dims + 1] = {
                    key = entry.key,
                    weight = entry.weight,
                    squared = entry.squared,
                    levels = levels,
                    measured = {},
                }
            end
        end
    end
    return dims
end

local function Wait(seconds, onFrame)
    local waited = 0
    while waited < seconds do
        local elapsed = coroutine.yield()
        waited = waited + elapsed
        if onFrame then onFrame(elapsed) end
    end
end

local function Measure(label)
    run.step, run.stepElapsed, run.label = run.step + 1, 0, label
    run.steps = math.max(run.steps, run.step) -- a missed target adds steps
    Wait(REASSERT_SECONDS)
    CVars.Write(run.overrides)
    Wait(SETTLE_SECONDS - REASSERT_SECONDS)
    local samples = {}
    local function Collect(elapsed) samples[#samples + 1] = elapsed end
    Wait(MEASURE_SECONDS, Collect)
    while #samples < MEASURE_MIN_FRAMES do Collect(coroutine.yield()) end
    return Solver.FrameTime(samples)
end

local function SetLevel(dim, index)
    CVars.Write({ { name = Catalogue.Get(dim.key).cvar, value = dim.levels[index] } })
end

local function SetPicks(dims, picks)
    for _, dim in ipairs(dims) do SetLevel(dim, picks and picks[dim.key] or 1) end
end

local function LevelsToMeasure(dim)
    if not Catalogue.Get(dim.key).measureEach then return { #dim.levels } end
    local indexes = {}
    for index = 2, #dim.levels do indexes[#indexes + 1] = index end
    return indexes
end

local function CountSteps(dims)
    local steps = FIXED_STEPS
    for _, dim in ipairs(dims) do steps = steps + #LevelsToMeasure(dim) end
    return steps
end

local function MeasureCosts(dims, floorTime)
    for _, dim in ipairs(dims) do
        for _, index in ipairs(LevelsToMeasure(dim)) do
            SetLevel(dim, index)
            dim.measured[index] = Measure(Catalogue.Get(dim.key).label) - floorTime
        end
        SetLevel(dim, 1)
    end
end

-- Tries the solution for real. Keeps the correction in the report, so solving again for
-- another cap later benefits from it.
local function Validate(report, target)
    for _ = 1, MAX_ATTEMPTS do
        local solution = Solver.Solve(report, target)
        SetPicks(report.dims, solution.picks)
        local measured = Measure("Trying the result")
        report.validated = { target = target, fps = 1 / measured }
        local correction = Solver.Correction(report, solution, measured)
        if not solution.reachable or not correction or measured <= MISS_TOLERANCE / target then return end
        report.costScale = report.costScale * correction
    end
end

local function RunCheck(dims, target)
    CVars.Write(CVars.UNCAPPED)
    local ownTime = Measure("Your settings")
    SetPicks(dims)
    local first = Measure("Everything at its lowest")
    MeasureCosts(dims, first)
    local second = Measure("Everything at its lowest, again")
    local report = {
        version = REPORT_VERSION,
        ownFps = 1 / ownTime,
        floorTime = (first + second) / 2,
        noise = math.max(MIN_NOISE, math.abs(first - second)),
        costScale = 1,
        dims = dims,
    }
    Validate(report, target)
    return report
end

local function Finish(report, reason)
    local finished = run
    run = nil
    finished.onDone(report, reason)
end

-- overrides are the player's own hidden settings, held in place while measuring.
-- onDone(report or nil, reason) is called once, however the check ends.
function Benchmark.Start(options, target, overrides, onDone)
    local dims = Benchmark.Plan(options)
    run = {
        step = 0,
        stepElapsed = 0,
        fraction = 0,
        steps = CountSteps(dims),
        overrides = overrides,
        onDone = onDone,
        thread = coroutine.create(function() return RunCheck(dims, target) end),
    }
    Benchmark.Tick(0)
end

function Benchmark.Stop(reason)
    if run then Finish(nil, reason) end
end

-- What's being measured, how far along the check is (0 to 1) and roughly how many seconds
-- are left. Extra steps slow the fraction down but never send it backwards.
function Benchmark.Progress()
    local done = run.step - 1 + math.min(1, run.stepElapsed / STEP_SECONDS)
    run.fraction = math.max(run.fraction, done / run.steps)
    return run.label, run.fraction, (run.steps - done) * STEP_SECONDS
end

function Benchmark.Tick(elapsed)
    if not run then return end
    run.stepElapsed = run.stepElapsed + elapsed
    local ok, result = coroutine.resume(run.thread, elapsed)
    if not ok then
        Finish(nil, "error: " .. tostring(result))
    elseif run and coroutine.status(run.thread) == "dead" then
        Finish(result)
    end
end
