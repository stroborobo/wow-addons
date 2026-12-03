-- Bo's OPie rings, as data. Rings.lua turns this into OPie ring descriptions
-- at login; tools/rings-describe.lua prints it as a tree.
--
-- Each ring is one table: `key` (unique, letters and digits, starts with a
-- capital; ring and token names derive from it), `name` (what OPie shows),
-- then its entries in order. `hotkey` binds the ring (a root: every ring is
-- nested by one), `limit` (e.g. "WARLOCK") shows it only to that class; both
-- go to OPie unchanged. An entry is written the way OPie reads it, so
-- the fields go to OPie unchanged:
--   { id = "/cast {{spell:ID}}" }    a macro; OPie fills {{spell:a/b/c}} with
--                                    the highest rank the character knows and
--                                    hides the entry when it knows none
--   { id = 18960 }                   a spell; OPie hides it when unknown
--   { "item", 6948 }, { "uipanel", "spellbook" }, ...   other OPie actions
--   { "ring", "Key" }                opens the ring with that key here
--   { "ring", "RaidSymbols", opie = true }   a ring OPie has itself
--   label, icon (a file ID or a texture path), c (colour, hex), show (OPie condition, e.g. "[known:ID]",
--   "[race:worgen]", "[alliance]", "[have:item]"), embed
-- Whatever OPie can decide stays with OPie. Two rules are the addon's own,
-- decided once at login; the entry is left out when one fails:
--   addon = "Name"           that addon is loaded
--   client = { "forever" }   the game client is one of these (only
--                            "forever" exists for now)
-- A ring with `menu = true` has no entries here; the plan makes one macro
-- entry per action of the "Bo's stuff" menu (BoStuffMenu), as the game has it.
-- `u` names an entry's token by hand. Without it the token comes from the
-- entry (spell ID, macro text, kind and argument) and has to stay unique
-- within the ring; Rings.lua refuses data where it does not.
local _, ns = ...

ns.data = {
    -- OPie's own settings, as its slash command takes them (`/opie ...`),
    -- given again at every login. "always": a ring hides the mouse cursor
    -- the moment it opens. With OPie's default it waited for the game to
    -- hide it, and until then the mouse position picked the entry, not the
    -- stick.
    opie = {
        "set-gamepad-switch always",
    },
    rings = {
        { key = "Root", name = "Rings: Root", hotkey = "CTRL-SHIFT-PADLSHOULDER",
            { "ring", "Util" },
            { "ring", "Teleports" },
            { "ring", "TradeSkills", embed = false },
            { "ring", "Panels" },
            { "ring", "QuestItems", embed = false },
            { "ring", "Emotes", embed = false },
        },
        -- One ring per class, each embedded in the class ring and limited to
        -- its class (`limit`), so only the played class's entries show. No
        -- [mod] conditions: a gamepad cannot press modifiers inside a ring.
        -- The spell IDs are Classic IDs, unverified for this client:
        -- `/rings left` lists the ones the client does not know.
        { key = "Class", name = "Rings: Class", hotkey = "CTRL-SHIFT-PADRSHOULDER",
            { "ring", "ClassWarlock", embed = true },
            { "ring", "ClassPaladin", embed = true },
            { "ring", "ClassMage", embed = true },
            { "ring", "ClassShaman", embed = true },
            { "ring", "ClassPriest", embed = true },
        },
        { key = "ClassWarlock", name = "Rings: Class: Warlock", limit = "WARLOCK",
            { "ring", "ClassWarlockDemons", embed = false },
            { id = "/cast {{spell:6201/6202/5699/11729/11730}}" },   -- Create Healthstone
            { id = "#mute\n/cast {{spell:693}}\n"   -- Create Soulstone, then use the best one
                .. "/use [@healer1,help][@player] Master Soulstone\n"
                .. "/use [@healer1,help][@player] Major Soulstone\n"
                .. "/use [@healer1,help][@player] Greater Soulstone\n"
                .. "/use [@healer1,help][@player] Soulstone\n"
                .. "/use [@healer1,help][@player] Lesser Soulstone\n"
                .. "/use [@healer1,help][@player] Minor Soulstone\n"
                .. "#unmute", show = "[known:693]" },
            { id = 698 },    -- Ritual of Summoning
            { id = 126 },    -- Eye of Kilrogg
            { id = 5697 },   -- Unending Breath
        },
        { key = "ClassWarlockDemons", name = "Rings: Class: Warlock: Demons",
            { id = 688 },    -- Summon Imp
            { id = 697 },    -- Summon Voidwalker
            { id = 713 },    -- Summon Succubus (as the old ring had it)
            { id = 691 },    -- Summon Felhunter
        },
        { key = "ClassPaladin", name = "Rings: Class: Paladin", limit = "PALADIN",
            { id = 465 },     -- Devotion Aura
            { id = 7294 },    -- Retribution Aura
            { id = 19746 },   -- Concentration Aura
            { id = 19876 },   -- Shadow Resistance Aura
            { id = 19888 },   -- Frost Resistance Aura
            { id = 19891 },   -- Fire Resistance Aura
        },
        { key = "ClassMage", name = "Rings: Class: Mage", limit = "MAGE",
            { id = 5504 },   -- Conjure Water
            { id = 587 },    -- Conjure Food
            { id = 130 },    -- Slow Fall
            { "ring", "ClassMageTeleports", embed = false },
            { "ring", "ClassMagePortals", embed = false },
        },
        { key = "ClassMageTeleports", name = "Rings: Class: Mage: Teleports",
            { id = 3561 },   -- Teleport: Stormwind
            { id = 3562 },   -- Teleport: Ironforge
            { id = 3565 },   -- Teleport: Darnassus
            { id = 3567 },   -- Teleport: Orgrimmar
            { id = 3563 },   -- Teleport: Undercity
            { id = 3566 },   -- Teleport: Thunder Bluff
        },
        { key = "ClassMagePortals", name = "Rings: Class: Mage: Portals",
            { id = 10059 },   -- Portal: Stormwind
            { id = 11416 },   -- Portal: Ironforge
            { id = 11419 },   -- Portal: Darnassus
            { id = 11417 },   -- Portal: Orgrimmar
            { id = 11418 },   -- Portal: Undercity
            { id = 11420 },   -- Portal: Thunder Bluff
        },
        { key = "ClassShaman", name = "Rings: Class: Shaman", limit = "SHAMAN",
            { "ring", "ClassShamanImbues", embed = false },
            { "ring", "ClassShamanEarth", embed = false },
            { "ring", "ClassShamanFire", embed = false },
            { "ring", "ClassShamanWater", embed = false },
            { "ring", "ClassShamanAir", embed = false },
            { id = 546 },   -- Water Walking
        },
        -- Totems and imbues are rank-1 IDs: OPie hides unknown spells and
        -- uses the highest known rank.
        { key = "ClassShamanEarth", name = "Rings: Class: Shaman: Earth",
            { id = 8071 },   -- Stoneskin Totem
            { id = 2484 },   -- Earthbind Totem
            { id = 5730 },   -- Stoneclaw Totem
            { id = 8075 },   -- Strength of Earth Totem
            { id = 8143 },   -- Tremor Totem
        },
        { key = "ClassShamanFire", name = "Rings: Class: Shaman: Fire",
            { id = 3599 },   -- Searing Totem
            { id = 8190 },   -- Magma Totem
            { id = 8227 },   -- Flametongue Totem
            { id = 8181 },   -- Frost Resistance Totem
        },
        { key = "ClassShamanWater", name = "Rings: Class: Shaman: Water",
            { id = 5394 },    -- Healing Stream Totem
            { id = 5675 },    -- Mana Spring Totem
            { id = 8166 },    -- Poison Cleansing Totem
            { id = 8170 },    -- Disease Cleansing Totem
            { id = 8184 },    -- Fire Resistance Totem
            { id = 16190 },   -- Mana Tide Totem
        },
        { key = "ClassShamanAir", name = "Rings: Class: Shaman: Air",
            { id = 8177 },    -- Grounding Totem
            { id = 8512 },    -- Windfury Totem
            { id = 8835 },    -- Grace of Air Totem
            { id = 10595 },   -- Nature Resistance Totem
            { id = 15107 },   -- Windwall Totem
            { id = 6495 },    -- Sentry Totem
        },
        { key = "ClassShamanImbues", name = "Rings: Class: Shaman: Imbues",
            { id = 8017 },   -- Rockbiter Weapon
            { id = 8024 },   -- Flametongue Weapon
            { id = 8033 },   -- Frostbrand Weapon
            { id = 8232 },   -- Windfury Weapon
        },
        { key = "ClassPriest", name = "Rings: Class: Priest", limit = "PRIEST",
            { id = 15473 },   -- Shadowform
        },
        -- One action, the one that fits now (embedded in Quest Items):
        -- State.lua sets `bostate`. The vehicle and taxi button is Blizzard's
        -- own (hidden unless it applies).
        { key = "State", name = "Rings: State",
            { id = "/click MainMenuBarVehicleLeaveButton", label = "Leave Vehicle / Taxi",
                icon = "Interface\\Vehicles\\UI-Vehicles-Button-Exit-Up", show = "[bostate:leave]" },
            { id = "/run LFGTeleport(true)", label = "Leave Dungeon",
                icon = "Interface\\ICONS\\Spell_Shadow_Teleport", show = "[bostate:dungeonout]" },
            { id = "/run LFGTeleport(false)", label = "Enter Dungeon",
                icon = "Interface\\ICONS\\Spell_Shadow_Teleport", show = "[bostate:dungeonin]" },
            { id = "/run C_PartyInfo.LeaveParty()", label = "Leave Party",
                icon = "Interface\\ICONS\\Spell_Shadow_Teleport", show = "[bostate:party]" },
        },
        -- Forever's social window is Blizzard's SocialUI: its tabs are
        -- unnamed, so every tab but Friends (the QuickJoin button opens that
        -- one) goes through SocialUIControl.
        { key = "Social", name = "Rings: Social",
            { id = "/click QuickJoinToastButton", label = "Friends", icon = "Interface\\FriendsFrame\\Battlenet-Portrait" },
            { id = "/run SocialUIControl.OpenToTab(SocialUITabType.RecentAllies)", label = "Recent Allies", u = "allies",
                icon = "friends-icon-tab-recentallies" },
            { id = "/run SocialUIControl.OpenToTab(SocialUITabType.FriendRequests)", label = "Friend Requests", u = "requests",
                icon = "friends-icon-tab-friendRequest" },
            { id = "/run SocialUIControl.OpenToTab(SocialUITabType.RaidList)", label = "Raid", u = "raid",
                icon = "friends-icon-tab-raid" },
            -- Shown only in a guild: State.lua sets `boguild`.
            { id = "/click GuildMicroButton", label = "Guild",
                icon = "UI-HUD-MicroMenu-GuildCommunities-Up", show = "[boguild]" },
        },
        -- Achievements open as Challenges here, so there is no entry of their
        -- own. The pages are Blizzard's: 1 Rewards, 2 Challenges, 3 Trees. The
        -- micro button opens the window on the page last shown (Rewards the
        -- first time) and closes it when open, so Rewards is that click; the
        -- tabs are unnamed Frames, so the other pages run Lua with `/run`.
        { key = "Legacy", name = "Rings: Legacy",
            { id = "/click LegacyMicroButton",
                label = "Rewards", icon = "UI-HUD-MicroMenu-Legacy-Up" },
            { id = "/run ToggleLegacyChallenges()", label = "Challenges",
                icon = "Interface\\Icons\\achievement_guildperk_honorablemention" },
            { id = "/run if C_MajorFactions.GetCurrentRenownLevel(Constants.LegacyConsts.LEGACY_REWARD_TRACK_FACTION_ID)>0 then LegacySystemFrame_LoadUI() ShowUIPanel(LegacySystemFrame) EventRegistry:TriggerEvent(\"Legacy.SelectPage\",3) end",
                label = "Trees", u = "trees", icon = "Interface\\Icons\\achievement_guildperk_everybodysfriend" },
        },
        { key = "Util", name = "Rings: Util",
            { id = "/fluffy pet", label = "Fluffy: pet", addon = "Bo_Fluffy",
                icon = "Interface\\Icons\\INV_Box_PetCarrier_01" },
            { "ring", "System" },
            { "ring", "BoStuff", icon = 4644002 },   -- inv_10_jewelcrafting3_rainbowprism_color2
        },
        { key = "System", name = "Rings: System",
            { id = "/reload", label = "Reload", icon = 6383525 },
            { id = "/opie", label = "OPie Settings", icon = 134063 },
            { id = "/twirl", label = "Twirl", icon = "Interface\\Icons\\INV_Misc_Wrench_01", addon = "Bo_Twirl" },
            { id = "/twirl profile Fishing", label = "Twirl: Fishing", icon = "Interface\\Icons\\Trade_Fishing", addon = "Bo_Twirl" },
            { id = "/twirl profile Default", label = "Twirl: Default", icon = "Interface\\Icons\\INV_Misc_Gear_02", addon = "Bo_Twirl" },
        },
        { key = "Teleports", name = "Rings: Teleports",
            { "item", 6948 },
            { id = 18960 },
            { id = 556 },
        },
        { key = "TradeSkills", name = "Rings: Trade Skills",
            -- OPie registers its own `profs` panel entry only for modern clients.
            -- A secure click of the micro button, which opens the window in
            -- combat too; it toggles ProfessionsFrame in Forever. The icon is
            -- the micro button's.
            { id = "/click ProfessionMicroButton",
                label = "Professions", icon = "UI-HUD-MicroMenu-Professions-Up" },
            { id = "/cast {{spell:3908/3909/3910/12180}}", icon = "Interface\\Icons\\Trade_Tailoring" },
            { id = "/cast {{spell:2108/3104/3811/10662}}", icon = "Interface\\Icons\\Trade_LeatherWorking" },
            { id = "/cast {{spell:2018/3100/3538/9785}}", icon = 136241 },
            { id = "/cast {{spell:4036/4037/4038/12656}}", icon = "Interface\\Icons\\Trade_Engineering" },
            { id = 2656, icon = "Interface\\Icons\\Trade_Mining" },
            { id = "/cast {{spell:7411/7412/7413/13920}}", icon = "Interface\\Icons\\Trade_Engraving" },
            { id = "/zap", label = "Zap", icon = "Interface\\Icons\\INV_Enchant_Disenchant", addon = "Bo_Zap" },
            { id = "/cast {{spell:2259/3101/3464/11611}}", icon = 136240 },
            { id = "/cast {{spell:3273/3274/7924/10846}}", icon = "Interface\\Icons\\Spell_Holy_SealOfSacrifice" },
            { id = "/cast {{spell:2550/3102/3413/18260}}", icon = 4620671 },
            -- Own entry, shown only when the character knows the spell. The
            -- other clients hide it behind [mod], which a gamepad cannot press.
            { id = "/cast {{spell:818}}", icon = "Interface\\Icons\\Spell_Fire_Fire" },     -- Basic Campfire
        },
        -- Windows, which replace ConsolePort's main menu. A game window opens with a
        -- secure `/click` of its Button, as ConsolePort does (also in combat).
        -- The tabs of Social and Legacy are not named Buttons, so those
        -- entries run Blizzard's Lua with `/run`, which the game refuses in
        -- combat; the facts, with the files they come from, are in
        -- data/client-facts-read.md.
        -- Icons: a file or atlas the Forever UI code names; an entry that
        -- opens a window shows the window's icon (its micro button's atlas,
        -- the social window's portrait), not its tab's. The login check lists
        -- any this client does not know.
        -- Left out: Character (bound directly), Player Options (no ConsolePort
        -- dependency), Whisper (needs a name), Quest Log, Group Finder, Game Menu.
        -- Six slots, in this order; the count and the theme of each slot are
        -- the same on every client, so a theme lies in the same direction.
        { key = "Panels", name = "Rings: Panels",
            { id = "/click CollectionsMicroButton", label = "Collections",
                icon = "UI-HUD-MicroMenu-Collections-Up" },
            { "ring", "AllTheThings", addon = "AllTheThings" },
            -- the Adventure Guide micro button's atlas (MainMenuBarMicroButtons.lua:1671)
            { "ring", "Knowledge", icon = "UI-HUD-MicroMenu-AdventureGuide-Up" },
            { id = "/click GameTimeFrame", label = "Calendar",
                icon = "ui-hud-minimap-calendar-button" },
            { "ring", "Legacy", icon = "UI-HUD-MicroMenu-Legacy-Up" },
            { "ring", "Social", icon = "Interface\\FriendsFrame\\Battlenet-Portrait" },
        },
        -- Dropped when neither addon is loaded (Rings.lua: an entry whose
        -- ring has no entries left is left out).
        { key = "Knowledge", name = "Rings: Knowledge",
            { id = "/dj", label = "Dungeon Journal", icon = "Interface\\Icons\\INV_Misc_Book_09",
                addon = "ForeverDungeonJournal" },
            { id = "/rxp toggle", label = "RXP Guide", icon = "Interface\\AddOns\\RXPGuides\\Textures\\rxp_logo-64",
                addon = "RXPGuides" },
        },
        -- Entries come from the game, not from here: one per action in the
        -- "Bo's stuff" menu (see Rings.lua).
        { key = "BoStuff", name = "Rings: Bo's stuff", menu = true },
        { key = "AllTheThings", name = "Rings: All The Things",
            { id = "/att", label = "Main List", icon = 4549127 },
            { id = "/attmini", label = "Mini List", icon = 237052 },
            { id = "/attrwp", label = "Removed Soon", icon = 1500863 },
            { id = "/attnwp", label = "New", icon = 4217585 },
            { id = "/attra", label = "Raid Assist", icon = 4549183 },
        },
        { key = "QuestItems", name = "Rings: Quest Items",
            { "extrabutton", 1, show = "[nodupeab]" },
            { "opie.ext", "xact" },
            { "zoneability", 0 },
            { "opie.autoquest", 1 },
            { "ring", "RaidSymbols", opie = true },   -- Target Markers
            { "ring", "State", embed = true },
        },
        { key = "Emotes", name = "Rings: Emotes",
            { "ring", "EmotesRest", embed = false },
            { "ring", "EmotesMisc", embed = false },
            { "ring", "EmotesJoy", embed = false },
            { "ring", "EmotesSalut", embed = false },
            { "ring", "EmotesDirect", embed = false },
            { "ring", "EmotesYesNo", embed = false },
            { "ring", "EmotesAid", embed = false },
            { "ring", "EmotesCute", embed = false },
            { "ring", "EmotesNegative", embed = false },
            { "ring", "EmotesAggressive", embed = false },
        },
        { key = "EmotesRest", name = "Rings: Emotes: Rest",
            { id = "/sit", label = "Sit", icon = 897140, c = "3338c9" },
            { id = "/sleep", label = "Sleep", icon = 136090, c = "3338c9" },
            { id = "/talk", label = "Talk", icon = 589118, c = "3338c9" },
            { id = "/read", label = "Read", icon = 133741, c = "3338c9" },
            { id = "/feast", label = "Eat", icon = 2066013, c = "3338c9" },
            { id = "/drink", label = "Drink", icon = 132807, c = "3338c9" },
            { id = "/kneel", label = "Kneel", icon = 512827, c = "3338c9" },
            { id = "/yawn", label = "Yawn", icon = 132333, c = "3338c9" },
        },
        { key = "EmotesMisc", name = "Rings: Emotes: Misc.",
            { id = "/dance", label = "Dance", icon = 1348401, c = "3ef029" },
            { id = "/mountspecial", label = "Mount", icon = 132226, c = "3ef029" },
            { id = "/chicken", label = "Chicken", icon = 5753463, c = "3ef029" },
            { id = "/silly", label = "Joke", icon = 6642734, c = "3ef029" },
            { id = "/train", label = "Train", icon = 1002598, c = "3ef029" },
            { id = "/sniff", label = "Sniff", icon = 930453, c = "3ef029", show = "[race:worgen]" },
            { id = "/moo", label = "Moo", icon = 136072, c = "3ef029", show = "[race:tauren][race:highmountain]" },
        },
        { key = "EmotesJoy", name = "Rings: Emotes: Joy",
            { id = "/cheer", label = "Cheer", icon = 134919, c = "f0e74c" },
            { id = "/forthealliance", label = "Rally", icon = 255130, c = "f0e74c", show = "[alliance]" },
            { id = "/forthehorde", label = "Rally", icon = 255132, c = "f0e74c", show = "[horde]" },
            { id = "/applaud", label = "Clap", icon = 135944, c = "f0e74c" },
            { id = "/excited", label = "Excited", icon = 236215, c = "f0e74c" },
            { id = "/commend", label = "Commend", icon = 236376, c = "f0e74c" },
            { id = "/congrats", label = "Congrats", icon = 3750311, c = "f0e74c" },
            { id = "/laugh", label = "Laugh", icon = 132351, c = "f0e74c" },
            { id = "/whistle", label = "Whistle", icon = 132161 },
        },
        { key = "EmotesSalut", name = "Rings: Emotes: Salut",
            { id = "/wave", label = "Wave", icon = 1278391, c = "28b8f0" },
            { id = "/welcome", label = "Hello", icon = "Interface\\Icons\\Spell_Misc_EmotionHappy", c = "28b8f0" },
            { id = "/bow", label = "Bow", icon = 236252, c = "28b8f0" },
            { id = "/farewell", label = "Farewell", icon = 132171, c = "28b8f0" },
            { id = "/salute", label = "Salute", icon = 236344, c = "28b8f0" },
            { id = "/thanks", label = "Thank", icon = 135913, c = "28b8f0" },
            { id = "/yw", label = "YW", icon = 135907, c = "28b8f0" },
        },
        { key = "EmotesDirect", name = "Rings: Emotes: Direct",
            { id = "/point", label = "Point", icon = 135978, c = "7a00da" },
            { id = "/followme", label = "Follow", icon = 5554512, c = "7a00da" },
            { id = "/wait", label = "Wait", icon = 1391675, c = "7a00da" },
            { id = "/attacktarget", label = "Attack", icon = 132337, c = "7a00da" },
            { id = "/openfire", label = "Fire", icon = 461846, c = "7a00da" },
            { id = "/charge", label = "Charge", icon = 136234, c = "7a00da" },
            { id = "/incoming", label = "Incoming", icon = 464147, c = "7a00da" },
            { id = "/flee", label = "Flee", icon = 132296, c = "7a00da" },
        },
        { key = "EmotesYesNo", name = "Rings: Emotes: Yes / No",
            { id = "/no", label = "No", icon = 4200126, c = "f07d1c" },
            { id = "/nod", label = "Nod", icon = 5948033, c = "f07d1c" },
            { id = "/puzzled", label = "Confused", icon = 135860, c = "f07d1c" },
        },
        { key = "EmotesAid", name = "Rings: Emotes: Aid",
            { id = "/healme", label = "Heal", icon = 135915, c = "c7078c" },
            { id = "/helpme", label = "Help", icon = 1387612, c = "c7078c" },
            { id = "/oom", label = "Mana", icon = 135738, c = "c7078c" },
        },
        { key = "EmotesCute", name = "Rings: Emotes: Cute",
            { id = "/pet", label = "Pet", icon = 136072, c = "f077ee" },
            { id = "/love", label = "Love", icon = 135451, c = "f077ee" },
            { id = "/blush", label = "Blush", icon = 3052547, c = "f077ee" },
            { id = "/flirt", label = "Flirt", icon = 4352493, c = "f077ee" },
            { id = "/kiss", label = "Kiss", icon = 136209, c = "f077ee" },
        },
        { key = "EmotesNegative", name = "Rings: Emotes: Negative",
            { id = "/cower", label = "Cower", icon = 237552, c = "ffffff" },
            { id = "/cry", label = "Cry", icon = 132311, c = "ffffff" },
            { id = "/grovel", label = "Grovel", icon = 1450569, c = "ffffff" },
            { id = "/plead", label = "Plead", icon = 1519427, c = "ffffff" },
            { id = "/beg", label = "Beg", icon = 133785, c = "ffffff" },
        },
        { key = "EmotesAggressive", name = "Rings: Emotes: Aggressive",
            { id = "/taunt", label = "Taunt", icon = 132344, c = "f0000b" },
            { id = "/rude", label = "Rude", icon = 1320372, c = "f0000b" },
            { id = "/doom", label = "Doom", icon = 132345, c = "f0000b" },
            { id = "/flex", label = "Flex", icon = 136101, c = "f0000b" },
            { id = "/roar", label = "Roar", icon = 132117, c = "f0000b" },
        },
    },
}
