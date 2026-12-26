local _, ns = ...

-- Every graphics change goes through here.

local CVars = {}
ns.CVars = CVars

local TOLERANCE = 1e-4 -- the client returns floats with noise, e.g. 0.69999998807907

-- What a check changes besides the settings themselves, so frame rate isn't held back
-- while measuring.
CVars.UNCAPPED = {
    { name = "useMaxFPS", value = 0 },
    { name = "useMaxFPSBk", value = 0 },
    { name = "useTargetFPS", value = 0 },
    { name = "DynamicRenderScale", value = 0 },
}

-- The quality sliders overwrite these whenever they move. They're saved and put back too,
-- otherwise a check would flatten anything set by hand in the console.
local DERIVED = {
    "shadowMode", "shadowTextureSize", "shadowNumCascades", "shadowBlendCascades", "shadowSoft",
    "entityShadowFadeScale", "waterDetail", "reflectionMode", "refraction", "rippleDetail",
    "sunShafts", "SSAO", "particleDensity", "particleMTDensity", "weatherDensity",
    "farclip", "horizonStart", "horizonClip", "terrainLodDist", "TerrainLodDiv",
    "wmoLodDist", "wmoDoodadDist", "doodadLodScale", "entityLodDist",
    "lodObjectCullSize", "lodObjectCullDist", "lodObjectMinSize", "lodObjectFadeScale",
    "groundEffectDensity", "groundEffectDist", "groundEffectFade", "volumeFog", "volumeFogLevel",
}

local function IsSame(a, b)
    local x, y = tonumber(a), tonumber(b)
    if x and y then return math.abs(x - y) < TOLERANCE end
    return tostring(a) == tostring(b)
end

function CVars.Read(name)
    return C_CVar.GetCVar(name)
end

-- Writes { name, value } changes in order and returns those the game didn't accept,
-- each with the value it settled on.
function CVars.Write(changes)
    for _, change in ipairs(changes) do
        if not IsSame(CVars.Read(change.name), change.value) then
            -- A refusal can raise an error; it's caught by reading back below.
            pcall(C_CVar.SetCVar, change.name, tostring(change.value))
        end
    end
    local refused = {}
    for _, change in ipairs(changes) do
        local actual = CVars.Read(change.name)
        if not IsSame(actual, change.value) then
            refused[#refused + 1] = { name = change.name, value = change.value, actual = actual }
        end
    end
    return refused
end

-- Repeats are harmless: they're saved with the same value.
local function ManagedNames()
    local names = { "maxFPS", "RAIDsettingsEnabled" }
    for _, change in ipairs(CVars.UNCAPPED) do names[#names + 1] = change.name end
    for _, entry in ipairs(ns.Catalogue.entries) do
        names[#names + 1] = entry.cvar
        names[#names + 1] = ns.Catalogue.RaidCVar(entry)
    end
    -- After the sliders that derive them.
    for _, name in ipairs(DERIVED) do
        names[#names + 1] = name
        names[#names + 1] = "RAID" .. name
    end
    for _, item in ipairs(ns.Tweaks.items) do names[#names + 1] = item.name end
    return names
end

-- Everything MacTweaks might touch, as it is now, in the order to write it back.
function CVars.Snapshot()
    local snapshot = {}
    for _, name in ipairs(ManagedNames()) do
        local value = CVars.Read(name)
        if value ~= nil then snapshot[#snapshot + 1] = { name = name, value = value } end
    end
    return snapshot
end
