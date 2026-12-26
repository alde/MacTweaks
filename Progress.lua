local _, ns = ...
local MacTweaks = ns.addon
local Benchmark, W = ns.Benchmark, ns.Widgets

-- The bar on screen while a check runs. The window closes meanwhile, so the world the
-- check is measuring stays in view.

local WIDTH, HEIGHT = 380, 74
local BAR_H = 8
local TOP_OFFSET = -120
local ACCENT = W.ACCENT

local frame

local function FormatLeft(seconds)
    seconds = math.ceil(seconds)
    if seconds < 1 then return "nearly done" end
    return ("%d:%02d left"):format(math.floor(seconds / 60), seconds % 60)
end

local function CreateBar(parent, width)
    local track = CreateFrame("Frame", nil, parent)
    track:SetSize(width, BAR_H)
    W.Fill(track, "BACKGROUND", 1, 1, 1, 0.10)
    local fill = track:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("LEFT")
    fill:SetHeight(BAR_H)
    fill:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.9)
    function track:ShowFraction(fraction) fill:SetWidth(math.max(1, width * fraction)) end
    return track
end

local function CreateProgress()
    frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("TOP", 0, TOP_OFFSET)
    frame:SetFrameStrata("HIGH")
    W.Fill(frame, "BACKGROUND", 0.05, 0.07, 0.09, 0.92)
    W.Border(frame, 1, 1, 1, 0.12)
    frame.label = W.Text(frame, 12)
    frame.label:SetPoint("TOPLEFT", W.PAD, -12)
    frame.left = W.Text(frame, 11, 0.6, "RIGHT")
    frame.left:SetPoint("TOPRIGHT", -W.PAD, -12)
    frame.bar = CreateBar(frame, WIDTH - W.PAD * 2)
    frame.bar:SetPoint("TOPLEFT", W.PAD, -32)
    local hint = W.Text(frame, 10, 0.5)
    hint:SetPoint("BOTTOMLEFT", W.PAD, 11)
    hint:SetText("Stand still. Moving stops the check.")
    W.Button(frame, "Stop", 56, function() Benchmark.Stop() end):SetPoint("BOTTOMRIGHT", -W.PAD, 4)
    frame:SetScript("OnUpdate", function() MacTweaks:RefreshProgress() end)
end

function MacTweaks:RefreshProgress()
    if not Benchmark.IsRunning() then return end
    local label, fraction, left = Benchmark.Progress()
    frame.label:SetText(label)
    frame.left:SetText(FormatLeft(left))
    frame.bar:ShowFraction(fraction)
end

function MacTweaks:ShowProgress()
    if not Benchmark.IsRunning() then return end -- it failed as it started
    if not frame then CreateProgress() end
    self:RefreshProgress()
    frame:Show()
end

function MacTweaks:HideProgress()
    if frame then frame:Hide() end
end

-- Feeds every frame to the check. It has no parent, so it runs even with the interface hidden.
local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(_, elapsed) Benchmark.Tick(elapsed) end)
