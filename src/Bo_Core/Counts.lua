-- Stack counts on item icons, one look for all of Bo's addons, readable on
-- any icon: a white 5 on a bright icon is hard to make out. Two settings
-- under Bo's stuff → All addons, saved in BoCoreDB:
--   countsLarger   counts a quarter bigger (off by default)
--   countsBacking  a dark plate behind each number (on by default)
local counts = {} -- every count made, restyled when a setting changes
local DEFAULTS = { countsLarger = false, countsBacking = true }

local function on(key)
    local v = BoCoreDB and BoCoreDB[key]
    if v == nil then return DEFAULTS[key] end
    return v
end

local Count = {}
Count.__index = Count

local function hasText(c)
    local text = c.text:GetText()
    return text ~= nil and text ~= ""
end

local function style(c)
    local font = NumberFontNormal and NumberFontNormal:GetFont() or STANDARD_TEXT_FONT
    local size = c.size * (on("countsLarger") and 1.25 or 1)
    c.text:SetFont(font, math.floor(size + 0.5), "OUTLINE")
    c.plate:SetShown(on("countsBacking") and hasText(c))
end

function Count:SetText(text)
    self.text:SetText(text)
    self.plate:SetShown(on("countsBacking") and hasText(self))
end

function Count:GetText()
    return self.text:GetText()
end

function Count:SetPoint(...)
    self.text:SetPoint(...)
end

-- A count on parent, size in points before the Larger setting (14 matches
-- the bags' NumberFontNormal). Use it like a font string: SetPoint, SetText.
function BoCore.countText(parent, size)
    local c = setmetatable({ size = size or 14 }, Count)
    c.plate = parent:CreateTexture(nil, "OVERLAY", nil, 6)
    c.plate:SetColorTexture(0, 0, 0, 0.7)
    c.text = parent:CreateFontString(nil, "OVERLAY")
    c.text:SetDrawLayer("OVERLAY", 7)
    c.plate:SetPoint("TOPLEFT", c.text, "TOPLEFT", -2, 1)
    c.plate:SetPoint("BOTTOMRIGHT", c.text, "BOTTOMRIGHT", 2, -1)
    style(c)
    counts[#counts + 1] = c
    return c
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, _, name)
    if name ~= "Bo_Core" then return end
    self:UnregisterEvent("ADDON_LOADED")
    BoCoreDB = type(BoCoreDB) == "table" and BoCoreDB or {}
    local category = BoCore.settingsSection("All addons")
    local function restyle() for _, c in ipairs(counts) do style(c) end end
    local larger = BoCore.booleanSetting(category, "BoCore_countsLarger", "countsLarger", BoCoreDB,
        "Larger item counts", DEFAULTS.countsLarger)
    larger:SetValueChangedCallback(restyle)
    Settings.CreateCheckbox(category, larger, "Stack counts on item icons a quarter bigger.")
    local backing = BoCore.booleanSetting(category, "BoCore_countsBacking", "countsBacking", BoCoreDB,
        "Dark plate behind item counts", DEFAULTS.countsBacking)
    backing:SetValueChangedCallback(restyle)
    Settings.CreateCheckbox(category, backing, "Stack counts sit on a dark plate, readable on bright icons.")
    restyle()
end)
