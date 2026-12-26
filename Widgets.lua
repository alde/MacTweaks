local _, ns = ...

-- Flat settings widgets, in OffBeat's style. Every builder takes (parent, y, opts) and
-- returns (frame, height), so pages are laid out top-down with y = y - h. Frames that
-- show a value have a Refresh method.

local W = {}
ns.Widgets = W

local FONT = STANDARD_TEXT_FONT
local FONT_SIZE = 11
local ROW_H = 32
local PAD = 16
local VALUE_W = 56
local TRACK_H, THUMB_SIZE = 4, 12
local SWITCH_W, SWITCH_H, KNOB_PAD = 34, 18, 2
local RESET_W = 18

W.ACCENT = { 0.35, 0.70, 1.0 }
W.ROW_H, W.PAD = ROW_H, PAD
local ACCENT = W.ACCENT
local FIELD_COLOR = { 0.08, 0.10, 0.14, 0.9 }

local rowCounters = {}

-- Building blocks

function W.Fill(frame, layer, r, g, b, a)
    local texture = frame:CreateTexture(nil, layer)
    texture:SetAllPoints()
    texture:SetColorTexture(r, g, b, a)
    return texture
end

function W.Border(frame, r, g, b, a)
    local edges = {
        { "TOPLEFT", "TOPRIGHT", "SetHeight" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "SetHeight" },
        { "TOPLEFT", "BOTTOMLEFT", "SetWidth" }, { "TOPRIGHT", "BOTTOMRIGHT", "SetWidth" },
    }
    for _, edge in ipairs(edges) do
        local texture = frame:CreateTexture(nil, "BORDER")
        texture:SetPoint(edge[1])
        texture:SetPoint(edge[2])
        texture[edge[3]](texture, 1)
        texture:SetColorTexture(r, g, b, a)
    end
end

function W.Text(parent, size, alpha, justify)
    local text = parent:CreateFontString(nil, "OVERLAY")
    text:SetFont(FONT, size or FONT_SIZE, "")
    text:SetTextColor(1, 1, 1, alpha or 0.9)
    text:SetJustifyH(justify or "LEFT")
    text:SetWordWrap(false)
    return text
end

function W.Tooltip(frame, title, body)
    if not body then return end
    frame:EnableMouse(true)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title)
        GameTooltip:AddLine(body, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", GameTooltip_Hide)
end

function W.Row(parent, y)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(parent:GetWidth(), ROW_H)
    row:SetPoint("TOPLEFT", 0, y)
    rowCounters[parent] = (rowCounters[parent] or 0) + 1
    if rowCounters[parent] % 2 == 0 then W.Fill(row, "BACKGROUND", 0, 0, 0, 0.15) end
    return row
end

-- reserve: room kept for the row's control, so a long label is cut short instead of
-- running underneath it.
function W.Label(row, text, reserve)
    local label = W.Text(row)
    label:SetPoint("LEFT", PAD, 0)
    label:SetPoint("RIGHT", -reserve, 0)
    label:SetText(text)
    return label
end

-- A small x left of the control, shown while opts.isChanged() is true.
local function AddReset(row, opts, control)
    if not opts.reset then return function() end end
    local button = CreateFrame("Button", nil, row)
    button:SetSize(RESET_W, RESET_W)
    button:SetPoint("RIGHT", control, "LEFT", -4, 0)
    local text = W.Text(button, FONT_SIZE, 0.5, "CENTER")
    text:SetPoint("CENTER")
    text:SetText("x")
    W.Tooltip(button, "Reset", "Back to what it was before you changed it here.")
    button:SetScript("OnClick", opts.reset)
    return function() button:SetShown(opts.isChanged()) end
end

-- Switch. opts: label, tip, get, set, reset, isChanged

function W.Switch(parent, onClick)
    local track = CreateFrame("Button", nil, parent)
    track:SetSize(SWITCH_W, SWITCH_H)
    local background = W.Fill(track, "BACKGROUND", 0.25, 0.25, 0.25, 0.65)
    local knob = track:CreateTexture(nil, "OVERLAY")
    local size = SWITCH_H - KNOB_PAD * 2
    knob:SetSize(size, size)
    track:SetScript("OnClick", onClick)
    function track:ShowState(on)
        knob:ClearAllPoints()
        knob:SetPoint("LEFT", on and SWITCH_W - size - KNOB_PAD or KNOB_PAD, 0)
        knob:SetColorTexture(1, 1, 1, on and 1 or 0.5)
        if on then
            background:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.75)
        else
            background:SetColorTexture(0.25, 0.25, 0.25, 0.65)
        end
    end
    return track
end

function W.Toggle(parent, y, opts)
    local row = W.Row(parent, y)
    W.Label(row, opts.label, SWITCH_W + PAD + 8 + (opts.reset and RESET_W + 4 or 0))
    W.Tooltip(row, opts.label, opts.tip)
    local switch = W.Switch(row, function() opts.set(not opts.get()) end)
    switch:SetPoint("RIGHT", -PAD, 0)
    local refreshReset = AddReset(row, opts, switch)
    function row.Refresh()
        switch:ShowState(opts.get())
        refreshReset()
    end
    return row, ROW_H
end

-- Slider with a value you can type.
-- opts: label, tip, min, max, step, get, set, reset, isChanged
--   unit, suffix  how the value is shown: 1.25 with unit 100 and suffix "%" is "125%"
--   live          set while dragging; otherwise once, on release

local function Format(opts, value)
    local unit = opts.unit or 1
    local step = opts.step * unit
    local pattern = step >= 1 and "%.0f" or step >= 0.1 and "%.1f" or "%.2f"
    return pattern:format(value * unit) .. (opts.suffix or "")
end

local function ToStep(opts, value)
    local stepped = opts.min + math.floor((value - opts.min) / opts.step + 0.5) * opts.step
    return math.max(opts.min, math.min(opts.max, stepped))
end

local function CreateValueBox(row, opts)
    local box = CreateFrame("EditBox", nil, row)
    box:SetSize(VALUE_W, 20)
    box:SetPoint("RIGHT", -PAD, 0)
    box:SetAutoFocus(false)
    box:SetFont(FONT, FONT_SIZE, "")
    box:SetTextColor(1, 1, 1, 0.9)
    box:SetJustifyH("CENTER")
    W.Fill(box, "BACKGROUND", unpack(FIELD_COLOR))
    W.Border(box, 1, 1, 1, 0.12)
    box:SetScript("OnEditFocusGained", box.HighlightText)
    box:SetScript("OnEscapePressed", function()
        box:SetText("") -- nothing typed, so nothing is set
        box:ClearFocus()
    end)
    box:SetScript("OnEnterPressed", box.ClearFocus)
    box:SetScript("OnEditFocusLost", function()
        local typed = tonumber(box:GetText():match("[%d%.]+"))
        if typed then opts.set(ToStep(opts, typed / (opts.unit or 1))) end
        row.Refresh()
    end)
    return box
end

local function CreateTrack(row, box, width)
    local track = CreateFrame("Frame", nil, row)
    track:SetSize(width, THUMB_SIZE + TRACK_H)
    track:SetPoint("RIGHT", box, "LEFT", -12, 0)
    track:EnableMouse(true)
    local line = track:CreateTexture(nil, "BACKGROUND")
    line:SetPoint("LEFT")
    line:SetSize(width, TRACK_H)
    line:SetColorTexture(1, 1, 1, 0.12)
    local fill = track:CreateTexture(nil, "BORDER")
    fill:SetPoint("LEFT")
    fill:SetHeight(TRACK_H)
    fill:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.75)
    local thumb = track:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(THUMB_SIZE, THUMB_SIZE)
    thumb:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    function track:ShowRatio(ratio)
        ratio = math.max(0, math.min(1, ratio))
        fill:SetWidth(math.max(1, width * ratio))
        thumb:ClearAllPoints()
        thumb:SetPoint("CENTER", track, "LEFT", width * ratio, 0)
    end
    return track
end

local function CursorRatio(track)
    local x = GetCursorPosition() / track:GetEffectiveScale()
    return math.max(0, math.min(1, (x - track:GetLeft()) / track:GetWidth()))
end

local function MakeDraggable(track, opts, show)
    local dragged
    local function OnDrag()
        local value = ToStep(opts, opts.min + CursorRatio(track) * (opts.max - opts.min))
        if value == dragged then return end
        dragged = value
        show(value)
        if opts.live then opts.set(value) end
    end
    track:SetScript("OnMouseDown", function()
        dragged = nil
        OnDrag()
        track:SetScript("OnUpdate", OnDrag)
    end)
    track:SetScript("OnMouseUp", function()
        track:SetScript("OnUpdate", nil)
        if dragged and not opts.live then opts.set(dragged) end
    end)
end

function W.Slider(parent, y, opts)
    local row = W.Row(parent, y)
    local trackWidth = math.max(80, math.min(180, math.floor(parent:GetWidth() * 0.24)))
    local reserve = trackWidth + VALUE_W + PAD + 20 + (opts.reset and RESET_W + 4 or 0)
    W.Label(row, opts.label, reserve)
    W.Tooltip(row, opts.label, opts.tip)
    local box = CreateValueBox(row, opts)
    local track = CreateTrack(row, box, trackWidth)
    local refreshReset = AddReset(row, opts, track)
    local function Show(value)
        track:ShowRatio((value - opts.min) / (opts.max - opts.min))
        if not box:HasFocus() then box:SetText(Format(opts, value)) end
    end
    MakeDraggable(track, opts, Show)
    function row.Refresh()
        Show(opts.get())
        refreshReset()
    end
    return row, ROW_H
end

-- Flat button. primary fills it with the accent colour.

function W.Button(parent, text, width, onClick, primary)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 26)
    local background = W.Fill(button, "BACKGROUND", 1, 1, 1, 0.08)
    if not primary then W.Border(button, 1, 1, 1, 0.12) end
    local label = W.Text(button, FONT_SIZE, 0.95, "CENTER")
    label:SetPoint("CENTER")
    label:SetText(text)
    local function Paint(hovered)
        if primary then
            background:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], hovered and 0.9 or 0.7)
        else
            background:SetColorTexture(1, 1, 1, hovered and 0.16 or 0.08)
        end
    end
    button:SetScript("OnEnter", function() Paint(true) end)
    button:SetScript("OnLeave", function() Paint(false) end)
    button:SetScript("OnClick", onClick)
    function button:SetLabel(newText) label:SetText(newText) end
    function button:SetUsable(usable)
        button:SetEnabled(usable)
        button:SetAlpha(usable and 1 or 0.35)
    end
    Paint(false)
    return button
end

-- Wrapped dim text. Fixed height if given, for text that changes later.

function W.Paragraph(parent, y, text, height)
    local width = parent:GetWidth() - PAD * 2
    local paragraph = W.Text(parent, 10, 0.55)
    paragraph:SetPoint("TOPLEFT", PAD, y - 6)
    paragraph:SetWidth(width)
    paragraph:SetWordWrap(true)
    paragraph:SetSpacing(2)
    paragraph:SetJustifyV("TOP")
    paragraph:SetText(text)
    if height then paragraph:SetHeight(height) end
    return paragraph, (height or math.ceil(paragraph:GetStringHeight())) + 12
end
