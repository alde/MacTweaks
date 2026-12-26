local ADDON_NAME, ns = ...
local MacTweaks = ns.addon
local W = ns.Widgets

-- The window: a sidebar of pages, each made of cards laid out in two columns. A card
-- goes in the shorter column; a full-width card spans both. Pages are in Pages.lua.

local WIDTH, HEIGHT = 940, 680
local SIDEBAR_W = 200
local HEADER_H = 44
local PAD, GAP = 16, 12
local SCROLLBAR_W = 22
local CARD_HEAD, CARD_PAD = 30, 8
local CONTENT_W = WIDTH - SIDEBAR_W - PAD - SCROLLBAR_W - 10
local BACKGROUND = { 0.05, 0.07, 0.09, 0.97 }
local SIDEBAR_BACKGROUND = { 0.035, 0.045, 0.06, 1 }
local ACCENT = W.ACCENT

-- Filled by Pages.lua: { key, label, build(layout) -> refresh }
local pages = {}
ns.pages = pages

local window, scrollFrame, title
local navButtons = {}
local selected

-- Cards

local function CreateCard(parent, heading, x, y, width)
    local card = CreateFrame("Frame", nil, parent)
    card:SetPoint("TOPLEFT", x, y)
    card:SetWidth(width)
    W.Fill(card, "BACKGROUND", 1, 1, 1, 0.025)
    W.Border(card, 1, 1, 1, 0.07)
    local text = W.Text(card, 10)
    text:SetPoint("TOPLEFT", PAD, -11)
    text:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.9)
    text:SetText(heading:upper())
    local inner = CreateFrame("Frame", nil, card)
    inner:SetPoint("TOPLEFT", 0, -CARD_HEAD)
    inner:SetWidth(width)
    return card, inner
end

local Layout = {}
Layout.__index = Layout

local function NewLayout(parent)
    return setmetatable({ parent = parent, columns = { 0, 0 }, columnWidth = (CONTENT_W - GAP) / 2 }, Layout)
end

-- build(inner) adds widgets from y = 0 down and returns the final y.
function Layout:Card(heading, build, full)
    local columns = self.columns
    local column = columns[1] >= columns[2] and 1 or 2
    local y = full and math.min(columns[1], columns[2]) or columns[column]
    local x = (full or column == 1) and 0 or self.columnWidth + GAP
    local card, inner = CreateCard(self.parent, heading, x, y, full and CONTENT_W or self.columnWidth)
    local bottom = build(inner)
    inner:SetHeight(-bottom)
    local height = CARD_HEAD - bottom + CARD_PAD
    card:SetHeight(height)
    if full then
        columns[1], columns[2] = y - height - GAP, y - height - GAP
    else
        columns[column] = y - height - GAP
    end
end

function Layout:Height()
    return -math.min(self.columns[1], self.columns[2])
end

-- Navigation

local function PaintNav()
    for _, button in ipairs(navButtons) do
        local on = button.page == selected
        button.label:SetTextColor(1, 1, 1, on and 1 or 0.65)
        button.indicator:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], on and 1 or 0)
        button.background:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], on and 0.10 or 0)
    end
end

-- Built on first use and kept, so switching pages doesn't leave frames behind.
local function BuildPage(page)
    page.frame = CreateFrame("Frame", nil, scrollFrame)
    page.frame:SetWidth(CONTENT_W)
    local layout = NewLayout(page.frame)
    page.refresh = page.build(layout)
    page.frame:SetHeight(layout:Height() + PAD)
end

local function Select(page)
    if selected then selected.frame:Hide() end
    selected = page
    if not page.frame then BuildPage(page) end
    scrollFrame:SetScrollChild(page.frame)
    scrollFrame:SetVerticalScroll(0)
    page.frame:Show()
    title:SetText(page.label)
    PaintNav()
    page.refresh()
end

local function CreateNavButton(sidebar, index, page)
    local button = CreateFrame("Button", nil, sidebar)
    button:SetSize(SIDEBAR_W - PAD, 34)
    button:SetPoint("TOPLEFT", 8, -(HEADER_H + 10 + (index - 1) * 38))
    button.page = page
    button.background = W.Fill(button, "BACKGROUND", 1, 1, 1, 0)
    button.indicator = button:CreateTexture(nil, "OVERLAY")
    button.indicator:SetSize(3, 22)
    button.indicator:SetPoint("LEFT")
    button.label = W.Text(button, 12)
    button.label:SetPoint("LEFT", 14, 0)
    button.label:SetText(page.label)
    button:SetScript("OnClick", function() Select(page) end)
    button:SetScript("OnEnter", function()
        if page ~= selected then button.background:SetColorTexture(1, 1, 1, 0.04) end
    end)
    button:SetScript("OnLeave", PaintNav)
    return button
end

-- Window

local function CreateSidebar()
    local sidebar = CreateFrame("Frame", nil, window)
    sidebar:SetPoint("TOPLEFT", 1, -1)
    sidebar:SetPoint("BOTTOMLEFT", 1, 1)
    sidebar:SetWidth(SIDEBAR_W)
    W.Fill(sidebar, "BACKGROUND", unpack(SIDEBAR_BACKGROUND))
    local brand = W.Text(sidebar, 15, 0.95)
    brand:SetPoint("TOPLEFT", 18, -15)
    brand:SetText(ADDON_NAME)
    local version = W.Text(sidebar, 9, 0.3)
    version:SetPoint("LEFT", brand, "RIGHT", 6, -1)
    version:SetText("v" .. (C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version") or "dev"))
    for index, page in ipairs(pages) do navButtons[index] = CreateNavButton(sidebar, index, page) end
end

local function CreateCloseButton()
    local close = CreateFrame("Button", nil, window)
    close:SetSize(24, 24)
    close:SetPoint("TOPRIGHT", -8, -8)
    local text = W.Text(close, 14, 0.5, "CENTER")
    text:SetPoint("CENTER")
    text:SetText("x")
    close:SetScript("OnClick", function() window:Hide() end)
    close:SetScript("OnEnter", function() text:SetTextColor(1, 0.35, 0.35) end)
    close:SetScript("OnLeave", function() text:SetTextColor(1, 1, 1, 0.5) end)
end

local function MakeMovable()
    window:SetMovable(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
end

local function PaintWindow()
    W.Fill(window, "BACKGROUND", unpack(BACKGROUND))
    local _, class = UnitClass("player")
    local color = C_ClassColor.GetClassColor(class)
    W.Border(window, color.r, color.g, color.b, 0.8)
end

local function CreateWindow()
    window = CreateFrame("Frame", "MacTweaksWindow", UIParent)
    window:SetSize(WIDTH, HEIGHT)
    window:SetPoint("CENTER")
    window:SetFrameStrata("HIGH") -- below DIALOG, so the "keep these settings?" popup stays on top
    window:Hide()
    table.insert(UISpecialFrames, "MacTweaksWindow") -- closes on Escape
    PaintWindow()
    MakeMovable()
    CreateSidebar()
    CreateCloseButton()
    title = W.Text(window, 15, 0.95)
    title:SetPoint("TOPLEFT", SIDEBAR_W + PAD, -15)
    scrollFrame = CreateFrame("ScrollFrame", "MacTweaksScroll", window, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", SIDEBAR_W + PAD, -HEADER_H)
    scrollFrame:SetPoint("BOTTOMRIGHT", -SCROLLBAR_W - 6, 8)
    Select(pages[1])
end

function MacTweaks:OpenPanel()
    if not window then CreateWindow() end
    window:Show()
    self:RefreshPanel()
end

function MacTweaks:TogglePanel()
    if window and window:IsShown() then window:Hide() else self:OpenPanel() end
end

function MacTweaks:RefreshPanel()
    if window and window:IsShown() then selected.refresh() end
end

function MacTweaks:ClosePanel()
    if window then window:Hide() end
end

-- Options > AddOns only holds a way in; everything lives in our own window.
function MacTweaks:RegisterOptions()
    local redirect = CreateFrame("Frame")
    local button = CreateFrame("Button", nil, redirect, "UIPanelButtonTemplate")
    button:SetSize(200, 30)
    button:SetPoint("CENTER")
    button:SetText("Open MacTweaks")
    button:SetScript("OnClick", function()
        HideUIPanel(SettingsPanel)
        self:OpenPanel()
    end)
    Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(redirect, ADDON_NAME))
end
