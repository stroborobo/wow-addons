-- Bo's other macros: fixed bodies, not derived from a spell like Data.lua's.
-- Quartermaster writes them like the class macros: created once the
-- character has the class and knows every spell in `needs`, rewritten
-- whenever the body in the game differs (the source here wins). Left out on
-- purpose: other addons' macros (RXPTargeting, SilverDragon), 0S Autorun,
-- ZZ Probe. Rules and the four patterns: the Quartermaster project note,
-- "Meine übrigen Makros".
--   class  nil: every character; else the class prefix ("WA")
--   needs  spells the character must know first (all of them)
--   icon   for a new macro only; one set by hand stays
local _, ns = ...

ns.fixedMacros = {
    -- Basis: every character
    { name = "0B Attack", icon = 132143, body = "#show Attack\n/startattack" },
    -- the "!" doesn't stop Shoot from toggling off (open, see the note)
    { name = "0B Shootaz", icon = 134400, body = "#show [worn:thrown] !Throw; [worn:wand][worn:gun][worn:bow] !Shoot;[noworn:wand,noworn:gun,noworn:bow] 16\n#showtooltip\n/cast [worn:thrown] !Throw; [worn:wand][worn:gun][worn:bow] !Shoot\n/startattack [noworn:wand,noworn:gun,noworn:bow]" },
    { name = "0B Trinkets", icon = 134400, body = "#show\n#showtooltip\n/use 13\n/use 14" },
    -- PetActionButton9 is whatever sits in that pet bar slot
    { name = "0B Pet Attack", icon = 132152, body = "/click PetActionButton9\n/petattack" },
    { name = "0B Pet Defend", icon = 524348, body = "/petfollow\n/click PetActionButton9" },
    { name = "0B Pet Follow", icon = 132328, body = "/petpassive\n/petfollow" },
    { name = "ZZ Reload", icon = 612099, body = "/reload" },
    { name = "2Q Chicken", icon = 132172, body = "/target Chicken\n/chicken" },

    -- Kombi: several actions on one button. Charge and stances are off the
    -- global cooldown, so Rend still runs in the same press.
    { name = "WA Charge Rend", class = "WA", needs = { "Charge", "Rend" }, icon = 132155,
      body = "#showtooltip Charge\n#showcooldown Charge\n/cast [nostance:1] Battle Stance\n/cast Charge\n/cast Rend\n/startattack" },
    { name = "SH Earth Interr", class = "SH", needs = { "Earth Shock" }, icon = 136026,
      body = "#showtooltip\n/startattack\n/cast Earth Shock(Rank 1)" },

    -- Zustand wählt: the state picks the action
    { name = "WA Stance", class = "WA", needs = { "Defensive Stance" }, icon = 134400,
      body = "#show\n#showtooltip\n/cast [stance:2][nostance] Battle Stance; [stance:1] Defensive Stance" },
    -- make-macros.py leaves Demon Skin and Demon Armor out for this one
    { name = "WL Demon Armor", class = "WL", needs = { "Demon Skin" }, icon = 134400,
      body = "#show\n#showtooltip\n/cast [known:Demon Armor] Demon Armor; Demon Skin" },
    { name = "WL Pet Heal", class = "WL", needs = { "Health Funnel" }, icon = 134400,
      body = "#show\n#showtooltip\n/cast [pet:Voidwalker,nocombat] Consume Shadows; Health Funnel" },
    { name = "WL Pet Ability", class = "WL", needs = { "Summon Imp" }, icon = 134400,
      body = "#show\n#showtooltip\n/cast [pet:Imp,@target,help][pet:Imp,@player] Fire Shield\n/cast [pet:Voidwalker] Sacrifice\n#/cast Spell Lock\n#/cast Seduction" },
    { name = "RO Stealth", class = "RO", needs = { "Stealth" }, icon = 132320,
      body = "#showtooltip\n/stopcasting\n/stopattack\n/cast !Stealth" },

    -- Hilfe: items or the target
    { name = "RO Pick Pocket", class = "RO", needs = { "Pick Pocket" }, icon = 134400,
      body = "#showtooltip\n/targetenemy [no harm][dead]\n/cast Pick Pocket\n/cleartarget" },
    { name = "RO Pick Box", class = "RO", needs = { "Pick Lock" }, icon = 132596,
      body = "/use Sturdy Junkbox\n/use Heavy Junkbox\n/use Battered Junkbox\n/use Worn Junkbox\n/cast Pick Lock\n/use Sturdy Junkbox\n/use Heavy Junkbox\n/use Battered Junkbox\n/use Worn Junkbox" },
}
