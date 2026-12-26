local _, ns = ...

-- Settings adjusted by hand: the hidden ones the stock menu doesn't offer, and the
-- picture. Ranges are our choice of useful bounds; the game may settle on something else.
--
-- The quality sliders overwrite many of the hidden ones, so each change is remembered
-- in the saved table as { value, previous, raidPrevious } and written again afterwards.

local Tweaks = {}
ns.Tweaks = Tweaks

local CVars = ns.CVars

local function Toggle(name, label, tip)
    return { name = name, label = label, tip = tip, min = 0, max = 1, step = 1, isToggle = true }
end

local function Number(name, label, min, max, step, tip)
    return { name = name, label = label, tip = tip, min = min, max = max, step = step }
end

local hidden = {
    { title = "Distance", items = {
        Number("farclip", "Draw distance", 500, 10000, 500, "How far out the world is drawn."),
        Number("horizonStart", "Horizon start", 200, 5000, 200, "Where the low-detail horizon takes over."),
        Number("horizonClip", "Horizon end", 1000, 10000, 500, "Where the low-detail horizon stops."),
        Number("terrainLodDist", "Terrain detail distance", 100, 1000, 50, "How far terrain keeps its full shape."),
        Number("wmoLodDist", "Building detail distance", 100, 1000, 50, "How far buildings keep their full shape."),
        Number("wmoDoodadDist", "Building contents distance", 500, 5000, 250, "How far off furniture and clutter in buildings loads."),
        Number("doodadLodScale", "Scenery detail", 50, 300, 10, "Higher keeps detailed trees and props further out."),
        Number("entityLodDist", "Character detail distance", 5, 50, 5, "How far players and creatures keep full detail."),
        Number("lodObjectCullSize", "Small object cut-off", 5, 50, 1, "Lower keeps smaller objects in view at range."),
        Toggle("dynamicLod", "Dynamic detail", "Lets the game lower detail by itself when it's struggling."),
    } },
    { title = "Ground", items = {
        Number("groundEffectDensity", "Grass density", 16, 256, 16, "How thick grass and small plants grow."),
        Number("groundEffectDist", "Grass distance", 40, 500, 20, "How far out grass is drawn."),
        Number("groundEffectFade", "Grass fade distance", 40, 500, 20, "Where grass starts to fade."),
    } },
    { title = "Shadows", items = {
        Number("shadowMode", "Shadow mode", 0, 4, 1, "What casts shadows, from very little to everything."),
        Number("shadowTextureSize", "Shadow resolution", 1024, 2048, 1024, "Sharper shadow edges at 2048."),
        Number("shadowNumCascades", "Shadow cascades", 1, 4, 1, "More cascades keep shadows sharp further away."),
        Toggle("shadowBlendCascades", "Blend cascades", "Hides the line where shadow detail drops."),
        Toggle("shadowSoft", "Soft shadows", "Softens shadow edges."),
        Number("entityShadowFadeScale", "Character shadow distance", 0, 100, 5, "How far off characters cast shadows."),
    } },
    { title = "Light and air", items = {
        Number("sunShafts", "Sun shafts", 0, 2, 1, "Beams of light through trees and windows."),
        Toggle("volumeFog", "Volumetric fog", "Fog with depth that catches the light."),
        Number("volumeFogLevel", "Volumetric fog quality", 0, 4, 1, "Needs volumetric fog on."),
        Toggle("volumeFogInterior", "Fog indoors", "Volumetric fog inside buildings and dungeons."),
        Number("maxLightDist", "Light distance", 256, 4096, 256, "How far off torches and lamps still light things."),
        Number("weatherDensity", "Weather", 0, 3, 1, "How heavy rain and snow look."),
        Toggle("ffxGlow", "Full-screen glow", "The haze over bright areas."),
        Toggle("ffxDeath", "Death effect", "The washed-out look while you're a ghost."),
        Toggle("ffxNether", "Nether effect", "The screen distortion some phases and spells use."),
    } },
    { title = "Water", items = {
        Number("waterDetail", "Water surface", 0, 3, 1, "Detail of waves and the water's surface."),
        Number("reflectionMode", "Reflections", 0, 3, 1, "What water reflects."),
        Number("refraction", "Refraction", 0, 2, 1, "Bending of what's under the water."),
        Number("rippleDetail", "Ripples", 0, 2, 1, "Ripples from things moving through water."),
    } },
    { title = "Particles", items = {
        Number("particleDensity", "Particles", 10, 100, 10, "Share of spell and scenery particles drawn. Low values can hide combat effects."),
        Number("particleMTDensity", "Layered particles", 10, 100, 10, "The same for multi-texture particles."),
        Toggle("particulatesEnabled", "Dust and motes", "Specks floating in the air."),
        Toggle("DepthBasedOpacity", "Soft particle edges", "Stops effects cutting hard into the ground."),
    } },
    { title = "Sharpness and scale", items = {
        Number("ResampleSharpness", "FSR sharpening", 0, 2, 0.1, "0 is the strongest, 2 the weakest."),
        Toggle("ResampleAlwaysSharpen", "Sharpen at 100% scale", "Runs the FSR sharpening pass without upscaling."),
        Toggle("DynamicRenderScale", "Dynamic render scale", "Drops render scale to hold Target FPS. Blizzard calls it beta: it may hitch, and may misbehave with VSync."),
        Number("DynamicRenderScaleMin", "Dynamic scale minimum", 0.35, 1, 0.05, "The lowest dynamic render scale may go."),
    } },
    { title = "Other", items = {
        Toggle("animFrameSkipLOD", "Skip distant animation", "Animates far-off characters at a lower rate, which saves processor time."),
        Number("maxFPSLoading", "Loading screen FPS", 10, 60, 5, "Frame rate cap on loading screens."),
        Number("cameraDistanceMaxZoomFactor", "Camera distance", 1, 2.6, 0.1, "How far the camera can pull back."),
    } },
}

local picture = {
    Number("Brightness", "Brightness", 0, 100, 1),
    Number("Contrast", "Contrast", 0, 100, 1),
    Number("Gamma", "Gamma", 0.3, 2.8, 0.1, "Higher lifts dark areas."),
    Number("bloomUserMult", "Bloom", 0, 1, 0.2, "Glare around bright light."),
}

-- Starting points to adjust from; screens and rooms differ too much for more than that.
Tweaks.looks = {
    { name = "Game default", Brightness = 50, Contrast = 50, Gamma = 1.0, bloomUserMult = 1.0 },
    { name = "Crisp", Brightness = 50, Contrast = 60, Gamma = 1.0, bloomUserMult = 0.4 },
    { name = "Rich", Brightness = 50, Contrast = 70, Gamma = 0.9, bloomUserMult = 0.6 },
    { name = "Soft", Brightness = 52, Contrast = 42, Gamma = 1.0, bloomUserMult = 0.8 },
    { name = "Dark places", Brightness = 56, Contrast = 46, Gamma = 1.3, bloomUserMult = 0.4 },
}

for _, item in ipairs(picture) do item.live = true end -- you judge these by eye, so show them while dragging

Tweaks.hidden, Tweaks.picture, Tweaks.items = hidden, picture, {}
for _, group in ipairs(hidden) do
    for _, item in ipairs(group.items) do Tweaks.items[#Tweaks.items + 1] = item end
end
for _, item in ipairs(picture) do Tweaks.items[#Tweaks.items + 1] = item end

function Tweaks.IsAvailable(item)
    if item.name == "bloomUserMult" and not C_VideoOptions.IsLinearEnabledOnStart() then return false end
    return CVars.Read(item.name) ~= nil
end

-- The raid and battleground copy, where the game has one.
local function RaidName(item)
    local name = "RAID" .. item.name
    return CVars.Read(name) ~= nil and name or nil
end

local function Changes(item, value, raidValue)
    local changes = { { name = item.name, value = value } }
    local raidName = RaidName(item)
    if raidName and raidValue ~= nil then changes[2] = { name = raidName, value = raidValue } end
    return changes
end

-- Returns what the game refused, as CVars.Write does.
function Tweaks.Set(saved, item, value)
    local raidName = RaidName(item)
    local known = saved[item.name]
    saved[item.name] = {
        value = value,
        previous = known and known.previous or CVars.Read(item.name),
        raidPrevious = known and known.raidPrevious or raidName and CVars.Read(raidName) or nil,
    }
    return CVars.Write(Changes(item, value, value))
end

function Tweaks.Reset(saved, item)
    local known = saved[item.name]
    if not known then return end
    saved[item.name] = nil
    CVars.Write(Changes(item, known.previous, known.raidPrevious))
end

function Tweaks.ApplyLook(saved, look)
    for _, item in ipairs(picture) do
        if Tweaks.IsAvailable(item) then Tweaks.Set(saved, item, look[item.name]) end
    end
end

-- Every remembered change, to write after anything that moves a quality slider.
function Tweaks.Overrides(saved)
    local overrides = {}
    for _, item in ipairs(Tweaks.items) do
        local known = saved[item.name]
        if known then
            for _, change in ipairs(Changes(item, known.value, known.value)) do overrides[#overrides + 1] = change end
        end
    end
    return overrides
end
