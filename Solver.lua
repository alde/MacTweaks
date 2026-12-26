local _, ns = ...

-- The maths, with no game API in it so it can be tested outside the client.
--
-- A report holds:
--   floorTime  seconds per frame with every tuned setting at its lowest level
--   noise      seconds; a measured cost at or below this counts as free
--   costScale  how much dearer settings proved together than measured one at a time
--   dims       { key, weight, levels, measured = { [level index] = seconds over floor } }

local Solver = {}
ns.Solver = Solver

local HITCH_SHARE = 0.02 -- slowest 2% of frames are loading hitches, not rendering cost

function Solver.FrameTime(samples)
    local sorted = {}
    for i, sample in ipairs(samples) do sorted[i] = sample end
    table.sort(sorted)
    local kept = math.max(1, math.floor(#sorted * (1 - HITCH_SHARE)))
    local total = 0
    for i = 1, kept do total = total + sorted[i] end
    return total / kept
end

-- The first steps up from the lowest level are the ones you notice, so each further
-- step is worth less than the last.
local function Quality(dim, index)
    local x = (index - 1) / (#dim.levels - 1)
    return dim.weight * (1 - (1 - x) ^ 2)
end

-- Render scale costs by pixel count, which goes with its square.
local function Position(dim, index)
    if dim.squared then return dim.levels[index] ^ 2 end
    return index
end

local function MeasuredPoints(dim, noise)
    local points = { { index = 1, cost = 0 } }
    for index = 2, #dim.levels do
        local cost = dim.measured[index]
        if cost then
            points[#points + 1] = {
                index = index,
                cost = math.max(cost > noise and cost or 0, points[#points].cost),
            }
        end
    end
    return points
end

-- Seconds each level costs over the floor, interpolated between the measured levels.
function Solver.Costs(dim, noise, scale)
    local points, costs = MeasuredPoints(dim, noise), { 0 }
    for i = 2, #points do
        local low, high = points[i - 1], points[i]
        local from, to = Position(dim, low.index), Position(dim, high.index)
        for index = low.index + 1, high.index do
            local share = (Position(dim, index) - from) / (to - from)
            costs[index] = (low.cost + (high.cost - low.cost) * share) * (scale or 1)
        end
    end
    return costs
end

local function IsBetter(step, best)
    if not best then return true end
    if step.cost == 0 or best.cost == 0 then
        if step.cost == best.cost then return step.gain > best.gain end
        return step.cost == 0
    end
    return step.gain / step.cost > best.gain / best.cost
end

-- The affordable upgrade that improves the picture most per millisecond, or nil.
local function BestStep(dims, costs, picks, locked, left)
    local best
    for _, dim in ipairs(dims) do
        local from = picks[dim.key]
        for index = from + 1, locked[dim.key] and from or #dim.levels do
            local step = {
                key = dim.key,
                index = index,
                cost = costs[dim.key][index] - costs[dim.key][from],
                gain = Quality(dim, index) - Quality(dim, from),
            }
            if (step.cost == 0 or step.cost <= left) and IsBetter(step, best) then best = step end
        end
    end
    return best
end

-- Picks a level for every setting so the uncapped frame rate stays at or above target.
-- locked fixes settings at a level index: { [key] = index }.
-- When even the floor misses the target, only free upgrades are taken.
function Solver.Solve(report, target, locked)
    locked = locked or {}
    local picks, costs, frameTime = {}, {}, report.floorTime
    for _, dim in ipairs(report.dims) do
        costs[dim.key] = Solver.Costs(dim, report.noise, report.costScale)
        picks[dim.key] = locked[dim.key] or 1
        frameTime = frameTime + costs[dim.key][picks[dim.key]]
    end
    local budget = 1 / target
    local reachable = frameTime <= budget
    local step = BestStep(report.dims, costs, picks, locked, budget - frameTime)
    while step do
        picks[step.key] = step.index
        frameTime = frameTime + step.cost
        step = BestStep(report.dims, costs, picks, locked, budget - frameTime)
    end
    return { picks = picks, frameTime = frameTime, fps = 1 / frameTime, reachable = reachable }
end

-- Settings can cost more together than apart. Returns the factor to scale costs by so
-- the prediction matches what was measured, or nil when there's nothing to scale.
function Solver.Correction(report, solution, measuredTime)
    local predicted = solution.frameTime - report.floorTime
    local actual = measuredTime - report.floorTime
    if predicted <= 0 or actual <= predicted then return nil end
    return actual / predicted
end
