local _, ns = ...

-- The settings a check can tune. Options mirror the stock Graphics menu (retail 12.1.7).
--
--   weight      how much the setting adds to the picture; a judgement, not a measurement
--   tune        whether a check changes it unless the player says otherwise
--   raid        has a separate raid and battleground copy
--   measureEach levels are different techniques, so each one is measured
--   warning     shown to anyone thinking of ticking it

local Catalogue = {}
ns.Catalogue = Catalogue

local LOW = VIDEO_OPTIONS_LOW or "Low"
local FAIR = VIDEO_OPTIONS_FAIR or "Fair"
local GOOD = VIDEO_OPTIONS_MEDIUM or "Good"
local HIGH = VIDEO_OPTIONS_HIGH or "High"
local ULTRA = VIDEO_OPTIONS_ULTRA or "Ultra"
local ULTRA_HIGH = VIDEO_OPTIONS_ULTRA_HIGH or "Ultra High"
local OFF = VIDEO_OPTIONS_DISABLED or "Disabled"

local SCALE_STEP = 0.05
local CRASH_WARNING = "Changing this live has been reported to crash WoW: Forever on some Apple Silicon Macs. "
    .. "Untested on retail."

local function Range(first, last)
    local levels = {}
    for value = first, last do levels[#levels + 1] = value end
    return levels
end

local function Named(first, ...)
    local names = {}
    for i = 1, select("#", ...) do names[first + i - 1] = (select(i, ...)) end
    return names
end

local function HasSecondaryLighting()
    return C_VideoOptions.IsSecondaryLightingSupported()
end

-- With secondary lighting the game numbers particle density from 0 = Low; without it,
-- 0 turns off combat effects you need to see, so that level is never offered.
local function ParticleFloor()
    return HasSecondaryLighting() and 0 or 1
end

local function RenderScaleLevels(options)
    local levels = {}
    local steps = math.floor((1 - math.max(options.scaleMin, GetMinRenderScale())) / SCALE_STEP + 0.5)
    for step = steps, 0, -1 do levels[#levels + 1] = 1 - step * SCALE_STEP end
    return levels
end

-- FXAA Low is left out: it saves next to nothing over High.
local function AntiAliasingLevels()
    local _, cmaa, cmaa2 = AntiAliasingSupported()
    return { 0, 2, cmaa2 and 4 or cmaa and 3 or nil }
end

local entries = {
    { key = "renderscale", cvar = "RenderScale", label = RENDER_SCALE or "Render Scale",
        weight = 20, squared = true, tune = false, levels = RenderScaleLevels,
        format = function(value) return ("%d%%"):format(value * 100 + 0.5) end,
        warning = "Lets a check render below your screen's resolution. The lowest it may go is set in the options." },
    { key = "shadows", cvar = "graphicsShadowQuality", label = SHADOW_QUALITY or "Shadow Quality",
        weight = 8, tune = true, raid = true, levels = Range(0, 5),
        names = Named(0, LOW, FAIR, GOOD, HIGH, ULTRA, ULTRA_HIGH) },
    { key = "viewdistance", cvar = "graphicsViewDistance", label = FARCLIP or "View Distance",
        weight = 8, tune = true, raid = true, levels = Range(0, 9) },
    { key = "environment", cvar = "graphicsEnvironmentDetail", label = ENVIRONMENT_DETAIL or "Environment Detail",
        weight = 7, tune = true, raid = true, levels = Range(0, 9) },
    { key = "antialiasing", cvar = "ffxAntiAliasingMode", label = ANTIALIASING or "Anti-Aliasing",
        weight = 7, tune = true, measureEach = true, levels = AntiAliasingLevels,
        names = { [0] = "None", [1] = "FXAA Low", [2] = "FXAA High", [3] = "CMAA", [4] = "CMAA 2" } },
    { key = "ssao", cvar = "graphicsSSAO", label = SSAO_LABEL or "SSAO",
        weight = 6, tune = true, raid = true, levels = Range(0, 4), names = Named(0, OFF, LOW, GOOD, HIGH, ULTRA) },
    { key = "compute", cvar = "graphicsComputeEffects", label = COMPUTE_EFFECTS or "Compute Effects",
        weight = 5, tune = true, raid = true, levels = Range(0, 4), names = Named(0, LOW, FAIR, GOOD, HIGH, ULTRA) },
    { key = "filtering", cvar = "textureFilteringMode", label = ANISOTROPIC or "Texture Filtering",
        weight = 5, tune = true, levels = Range(0, 5),
        names = Named(0, "Bilinear", "Trilinear", "2x", "4x", "8x", "16x") },
    { key = "clutter", cvar = "graphicsGroundClutter", label = GROUND_CLUTTER or "Ground Clutter",
        weight = 4, tune = true, raid = true, levels = Range(0, 9) },
    { key = "liquid", cvar = "graphicsLiquidDetail", label = LIQUID_DETAIL or "Liquid Detail",
        weight = 4, tune = true, raid = true, levels = Range(0, 3), names = Named(0, LOW, FAIR, GOOD, HIGH) },
    { key = "particles", cvar = "graphicsParticleDensity", label = PARTICLE_DENSITY or "Particle Density",
        weight = 3, tune = true, raid = true,
        levels = function() return Range(ParticleFloor(), ParticleFloor() + 4) end,
        names = function() return Named(ParticleFloor(), LOW, FAIR, GOOD, HIGH, ULTRA) end },
    { key = "outline", cvar = "graphicsOutlineMode", label = OUTLINE_MODE or "Outline Mode",
        weight = 2, tune = true, raid = true, levels = Range(0, 2), names = Named(0, OFF, GOOD, HIGH),
        shown = function() return C_VideoOptions.IsOutlineModeSupported() end },
    { key = "textures", cvar = "graphicsTextureResolution", label = TEXTURE_DETAIL or "Texture Resolution",
        weight = 9, tune = false, raid = true, levels = Range(0, 2), names = Named(0, LOW, FAIR, HIGH),
        warning = "Limited by memory rather than frame rate, so a check tells you little about it." },
    { key = "spells", cvar = "graphicsSpellDensity", label = SPELL_DENSITY or "Spell Density",
        weight = 3, tune = false, raid = true, levels = Range(0, 2),
        names = Named(0, "Essential", "Some", "Everything"),
        shown = function() return C_VideoOptions.IsSpellVisualDensitySystemSupported() end,
        warning = "Only matters with other players casting nearby, which a check can't measure." },
    { key = "depth", cvar = "graphicsDepthEffects", label = DEPTH_EFFECTS or "Depth Effects",
        weight = 4, tune = false, raid = true, levels = Range(0, 3), names = Named(0, OFF, LOW, GOOD, HIGH),
        warning = CRASH_WARNING },
    { key = "lighting", cvar = "graphicsLightMode", label = LIGHTING_MODE or "Secondary Lighting",
        weight = 6, tune = false, raid = true, levels = Range(0, 3), names = Named(0, FAIR, GOOD, HIGH, ULTRA),
        shown = HasSecondaryLighting, warning = CRASH_WARNING },
}
Catalogue.entries = entries

local byKey = {}
for _, entry in ipairs(entries) do byKey[entry.key] = entry end

function Catalogue.Get(key)
    return byKey[key]
end

-- graphicsSSAO -> raidGraphicsSSAO
function Catalogue.RaidCVar(entry)
    return entry.raid and "raidG" .. entry.cvar:sub(2) or nil
end

function Catalogue.TuneDefaults()
    local defaults = {}
    for _, entry in ipairs(entries) do defaults[entry.key] = entry.tune end
    return defaults
end

function Catalogue.IsAvailable(entry)
    return ns.CVars.Read(entry.cvar) ~= nil and (not entry.shown or entry.shown())
end

local function IsSupported(entry, value)
    local code
    if entry.raid then
        code = IsGraphicsSettingValueSupported(entry.cvar, value, false)
    else
        code = IsGraphicsCVarValueSupported(entry.cvar, value)
    end
    return not code or code == 0
end

-- Levels this machine supports, lowest first.
function Catalogue.Levels(entry, options)
    local all = type(entry.levels) == "function" and entry.levels(options) or entry.levels
    local supported = {}
    for _, value in ipairs(all) do
        if IsSupported(entry, value) then supported[#supported + 1] = value end
    end
    return supported
end

function Catalogue.Format(entry, value)
    value = tonumber(value)
    if not value then return "?" end
    if entry.format then return entry.format(value) end
    local names = type(entry.names) == "function" and entry.names() or entry.names
    if names then return names[value] or tostring(value) end
    return tostring(value + 1) -- sliders are stored 0-9 and shown 1-10
end
