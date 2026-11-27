-- Glam against fake profession frames: each bar's text gets bigger, outlined
-- and shadowed, once, also when the window is loaded later.
-- Usage: direnv exec . lua tools/glam-smoke.lua   (exit 0 ok, 1 failed)

local function text(size)
    local t = { font = { "Fonts\\ARIALN.TTF", size, "" } }
    function t:GetFont() return unpack(self.font) end
    function t:SetFont(f, s, o) self.font = { f, s, o } end
    function t:SetShadowColor(...) self.shadow = { ... } end
    function t:SetShadowOffset(...) end
    function t:SetHeight(h) self.height = h end
    return t
end
local function frame(fields)
    fields.scripts = {}
    function fields:HookScript(name, fn) self.scripts[name] = fn end
    return fields
end

local loaded, onEvent = { Blizzard_ProfessionsBook = true }, nil
_G.C_AddOns = { IsAddOnLoaded = function(a) return loaded[a] end }
_G.CreateFrame = function()
    return { RegisterEvent = function() end, SetScript = function(_, _, fn) onEvent = fn end }
end
local bookText = text(10)
local campText = text(12)
local children = { { StatusBar = { rankText = bookText } }, { StatusBar = { Rank = { Text = campText } } }, {} }
_G.ProfessionsBookFrame = frame({ ProfessionsContentFrame = { GetChildren = function() return unpack(children) end } })

assert(loadfile("src/Bo_Glam/Glam.lua"))("Bo_Glam")

local failed = false
local function check(what, got, want)
    io.write((got == want and "ok   " or "FAIL ") .. what .. "\n")
    if got ~= want then io.write("  got:  " .. tostring(got) .. "\n  want: " .. tostring(want) .. "\n") end
    failed = failed or got ~= want
end

check("book bar styled at load", table.concat(bookText.font, ","), "Fonts\\FRIZQT__.TTF,12,THICKOUTLINE")
ProfessionsBookFrame.scripts.OnShow()
check("not grown twice", bookText.font[2], 12)
check("book bar as rank bar styled", campText.font[2], 14)

local craftText, orderText, pageText = text(12), text(12), text(12)
local pageChildren = { { StatusBar = { Rank = { Text = pageText } } } }
_G.ProfessionsFrame = frame({
    BookPage = { ProfessionsContentFrame = { GetChildren = function() return unpack(pageChildren) end } },
    CraftingPage = { RankBar = { Rank = { Text = craftText } } },
    OrdersPage = { OrderView = { RankBar = { Rank = { Text = orderText } } } },
})
onEvent(nil, "ADDON_LOADED", "Blizzard_Professions")
check("crafting bar styled when loaded later", table.concat(craftText.font, ","), "Fonts\\FRIZQT__.TTF,14,THICKOUTLINE")
check("crafting bar text may grow", craftText.height, 0)
check("order bar styled", orderText.font[2], 14)
check("Forever overview page in the profession window styled", pageText.font[2], 14)
check("shadow black", table.concat(craftText.shadow, ","), "0,0,0,1")

if failed then os.exit(1) end
io.write("ok\n")
