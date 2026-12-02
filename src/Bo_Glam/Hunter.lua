-- The Hunter's missing-buff reminders: an aspect, a pet.
local _, ns = ...

local idsOf = ns.idsOf

ns.addRanks({
    ["Aspect of the Monkey"] = { 13163 },
    ["Aspect of the Hawk"] = { 13165, 14318, 14319, 14320, 14321, 14322, 25296, 25406 },
    ["Aspect of the Cheetah"] = { 5118 },
    ["Aspect of the Beast"] = { 13161, 1299445, 1299446, 1299447 },
    ["Aspect of the Pack"] = { 13159 },
    ["Aspect of the Wild"] = { 20043, 20190 },
    ["Aspect of the Viper"] = { 34074, 415423, 415424, 415718 },
    ["Aspect of the Falcon"] = { 469145 },
})

ns.classes.HUNTER = { missing = function(m)
    local aspects = {}
    for name in pairs(m.known) do
        if name:find("^Aspect of") then aspects[#aspects + 1] = name end
    end
    table.sort(aspects)
    m.buff(idsOf(m.known, unpack(aspects)))
    if m.knowsAny("Call Pet") then m.check(ns.noPet(m.texture("Call Pet"))) end
end }
