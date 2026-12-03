# Bo's WoW addons

My personal World of Warcraft addons, written for WoW Forever, the client
with `## Interface: 16001` in its TOC (Hush and Probe load in other clients
too). I play with a controller through the ConsolePort addon, so the
addons' own windows are built for its cursor, and the addons apply my own
defaults. Take this as code to read and borrow from, not as a package.

Each addon is its own folder, prefixed `Bo_` to avoid name clashes, grouped
under "Bo's stuff" in the addon list.

- `src/`: addons that work and get installed
- `wip/`: experiments or broken stuff, not installed
- `data/`: game data the addons and macros build on (`data/forever-spells/`:
  class spells and auto attack flags for Forever, with sources;
  `data/traces/`: event traces recorded in the game, replayed by tests)

## Read this before installing

**These are my settings, written without asking.** The addons are built for
one player (WoW Forever, controller, my macro names) and apply my defaults
as soon as they load. Nothing asks first, and most of it is not undone by
switching the addon off again. Take them as code to read and borrow from;
install one only after reading what it changes: the "Changes on its own"
line of each addon under Addons.

Where an addon has an "Enabled" checkbox, it is under Options → AddOns →
Bo's stuff, and on by default.

## Install

```sh
./link.sh                 # all clients
./link.sh _retail_        # just one
```

Symlinks `src/*` into each client's `Interface/AddOns`, so edits show up after
`/reload`. Which client loads an addon is controlled by `## Interface` in its
TOC.

## Addons

Test commands run from the repo root in the dev shell (see Setup);
`tools/test.sh` runs them all.

- **Core**: shared code for the other addons: windows as UI panels
  (`BoCore.panel`), scroll lists for the controller (`BoCore.scrollList`),
  the Bo's stuff options page, item counts that stay readable on any icon
  (`BoCore.countText`, used by Zap), tooltips that refill when a modifier
  key changes (`BoCore.showTooltip`, used by Zap), `BoCore.isSecret` (is a value a secret value). Kept small: a bug here breaks every
  addon on it.
  - Changes on its own: nothing.
  - Open: Options → AddOns → Bo's stuff → All addons: larger item counts,
    a dark plate behind them (on by default).
- **Diva**: chat by voice and controller. macOS dictation types into the
  chat box; Diva picks the channel from a keyword at the start when the
  message is sent. Keywords and "cancel" apply only to a box opened with
  Diva's key binding; a message typed by hand goes where the box points.
  The keyword `emote` (English only): `emote wave` performs the real emote
  with its animation when the text is exactly one emote word the client
  knows (the ones `/wave`, `/dance` take), aimed at your target as the slash
  command is; any other text (`emote bows deeply`) goes out as a free emote,
  like `/e`; a lone `emote` sends nothing and says so.
  - Changes on its own: the chat box's channel, which follows your group and
    comes back after login and `/reload`; it logs your last 500 sent
    messages, whispers included, in its SavedVariables (`BoDivaDB.log`).
    Every message you send is rewritten: the final period goes, joined
    words ("HelloWhat") are split, zone and quest names are corrected.
    Text with links or colour codes is left as it is.
  - Open: one key binding of your own opens or sends the chat (category
    "Diva", no default key).
  - Test: `lua tools/test-diva.lua`
  - Keywords, English and German: say, yell, party, raid, instance, guild,
    general, "whisper Dako ...", "whisper target ...", "reply ...". "cancel"
    as the last word sends nothing and prints what was said.
- **Fluffy**: brings back the character's companion pet. A pet you dismiss
  stays away until you summon one.
  - Changes on its own: summons the last companion pet again whenever the
    game took it (after login, zoning, death, taxi, stealth, mount).
  - Open: `/fluffy pet` (ring entry "Fluffy: pet") summons the remembered
    pet and makes Fluffy restore it again, or dismisses the pet that is out
    so it stays away.
  - Needs: Core.
  - Test: `lua tools/fluffy-smoke.lua`
- **Glam**: readable text on the profession skill bars (Blizzard's standard
  font, two points bigger, thick outline and shadow) and a readable bag bar:
  a round backpack button with the free slot count in a large font, the
  other bags as small buttons next to it. The player frame's health and
  power bars are drawn by Glam itself (`PlayerBars.lua`, see Changes); the
  target frame's health and mana numbers get the standard font two points
  bigger, a normal outline and no shadow, and its bars a texture of
  our own (`media/Bar.tga`, drawn by `tools/make-bar-texture.py`), tinted:
  health green, mana light blue, other power bars in Blizzard's colour for
  their type; put back whenever Blizzard sets texture, colour or atlas on
  them; said in chat if the file does not load.
  Also home of Auren: buff displays that work in combat (prototype), my TBC
  WeakAuras for the Paladin rebuilt for Forever, and missing-buff reminders
  for the other classes. In combat Forever hides aura data from addons, so
  Auren hands its widgets to Blizzard's aura containers, which fill them.
  - Changes on its own: restyles that text in Blizzard's window and in Zap's;
    text only, no taint. Replaces Blizzard's bag bar: its buttons move into
    Glam's bar and Blizzard's bar goes invisible, so dragging a bag on a
    button, tooltips and clicks work as before, also in combat. The count
    adds up the normal bags; quivers, ammo pouches and profession bags and
    the key ring are not in it (the key ring has no button).
    Auren adds its own displays: on the player frame, a glow at the stance
    bar and a creature type badge on the target frame. The Paladin's stance
    bar (his auras) shows only while no aura is on, also in combat; it only
    changes the bar's alpha. Shows at login (no setting).
    The player frame's health and power bars are Glam's own status bars
    (`PlayerBars.lua`), exactly over Blizzard's with the same masks, taking no
    mouse so clicks reach the frame. Health is `Bar.tga` tinted green, power
    the same in light blue for mana and Blizzard's colour for the other types.
    After the end of the health fill come the incoming heals (mine, then the
    others', Blizzard's colours), then the shield while it fits into the
    health that is still missing; once it doesn't, the shield sits at the
    right end of the bar (filling leftwards), so its size shows while health
    is full. Heal absorbs lie over the end of the health fill, leftwards.
    The heal prediction calculator does the clamping and its secret
    "clamped" flag picks the shield bar that shows (`SetAlphaFromBoolean`);
    a client without it says so once and keeps the right-hand shield only.
    The shield is `media/Shield.tga` (see-through in the middle, nearly opaque
    at the top and bottom edge) tinted shield blue, with Blizzard's tiled
    pattern on top, as tall as the part of the health bar the mask leaves
    visible. On the power bar the cost of the spell being cast shows over the
    end of the fill. The numbers follow Blizzard's status text settings
    (`statusText` on, or the mouse over the bar; `statusTextDisplay`: numeric
    "current / max", percent, or percent left and value right, the percent
    on mana only), white, outlined, above the shield. The bars follow the
    vehicle while the player frame shows one. The druid's alternate mana bar
    (Blizzard's own) gets the same texture and the mana tint. Blizzard's
    animated health loss and max-health loss frames stay as they are.
    Health, absorbs and power are secret values: they only go to the bars and
    texts (percent from `UnitHealthPercent` / `UnitPowerPercent`, value
    through `AbbreviateLargeNumbers`), never into a comparison. Blizzard's
    fills with their absorb and heal prediction, its numbers and its power
    bar are made invisible with SetAlpha(0), never hidden. Portrait, name,
    frame art, clicks and menus stay Blizzard's. Anything that fails is said
    in chat and goes to the error handler, once. The target frame's bars are
    the ones `UnitBars.lua` restyles.
  - Open: the small arrow left of the backpack folds the small bags away,
    kept per account; Shift-drag on the arrow moves the bar.
  - Needs: Core; for Auren, the English client (it knows spells, zones and
    creature types by name). A spell learned later gets its display after
    `/reload`; new ranks of known spells count at once.
  - Auren: other classes get missing-buff reminders, Warlocks soul shards
    under the portrait, every class a creature type badge on the target.
    Nothing keyed to the time left.
    The missing-buff reminders are quiet, as in the TBC WeakAuras, while dead,
    mounted, on a flight path, in a capital city, or without a weapon or
    shield equipped (a fishing pole alone counts as none).
    The look is tunable: Options → AddOns → Bo's stuff → Glam, "Bars" has a
    0..1 slider (step 0.01) for the cost preview tint and opacity, the shield
    tint and an opacity multiplier, the opacity of my incoming heal, the
    others' and the heal absorb, and the health and mana tints (the latter two
    also tint the target's bars); "Reset bars" puts all back. A change applies
    to the live bars at once. The defaults are in code; `BoGlamDB.tune` (key
    to number, `costR/G/B/A`, `shieldR/G/B`, `shieldAlpha`, `healAlpha`,
    `otherHealAlpha`, `healAbsorbAlpha`, `healthR/G/B`, `manaR/G/B`) holds
    only the values that differ. Colours and alphas only, no textures.
  - Test: `lua tools/glam-smoke.lua`, `lua tools/glam-bags-smoke.lua`,
    `lua tools/auren-smoke.lua`, `lua tools/glam-auren-smoke.lua`,
    `lua tools/glam-unittext-smoke.lua`, `lua tools/glam-unitbars-smoke.lua`,
    `lua tools/glam-playerbars-smoke.lua`,
    `lua tools/test-bar-contrast.lua` (white numbers on the tinted bar texture
    reach the WCAG contrast the right-hand number needs)
  - Files (`src/Bo_Glam`): `Glam.lua` is the base (font, portrait mask,
    saved variables), `Professions.lua` and `Bags.lua` the readable bars,
    `Widgets.lua` the building blocks of the combat displays,
    `PlayerBars.lua` (the player frame's own bars), `UnitBars.lua` (the target's
    bar texture and tint), `UnitText.lua` (the target's numbers), `Tuning.lua`
    (the "Bars" sliders), `Spells.lua` and `Missing.lua` what every class shares, one file per class
    (`Paladin.lua` holds everything Paladin: timer bars, seal background,
    stance bar), `CreatureBadge.lua`, and `Auren.lua` starts them at login
    (out of combat).
- **Hush**: mutes the target change and target loss sounds.
  - Changes on its own: mutes those sound files, client-wide until logout,
    again on every target change, since other addons may unmute them.
  - Open: options only.
  - Test: `lua tools/hush-smoke.lua`
- **Magpie**: counts what comes out of what, account-wide, so drop chances
  can be looked up: disenchants (by quality, armor or weapon, item level)
  with Enchanting skill-ups, mob drops (solo only, once per corpse),
  fishing by zone, gathering nodes and money. Counts only, no raw lines.
  - Changes on its own: nothing.
  - Open: nothing to open; the counts are in `BoMagpieDB`.
  - Needs: Core.
  - Test: `lua tools/magpie-smoke.lua`
- **Nearby**: a small icon bar, like the buff bar, for the Cooking Fire,
  Anvil, Forge and other crafting stations in range. Only stations of your
  own professions show; no sound, no message.
  - Changes on its own: nothing.
  - Open: Options → AddOns → Bo's stuff → Nearby, "Unlock bar" to drag the bar.
  - Needs: Core.
  - Test: `lua tools/nearby-smoke.lua`
- **Probe**: runs the snippets in `src/Bo_Probe/Probes.lua` for an agent and
  saves what they log in its SavedVariables, which the client writes on
  `/reload` or logout.
  - Changes on its own: sets the console variable `taintLog` to 2 at every
    login; at a class trainer, shows all of its filters for a second;
    records what the probes log (action bars, spellbook, watched events);
    a listener takes gamepad button input at login and passes it on to the
    game untouched, until the first press out of combat and the first in
    combat are recorded (then it stops); on the first gamepad press of a
    session, out of combat, it hides the mouse cursor (freelook on).
    In Retail only the probes `perf` and `taintlog` run (the Forever ones
    broke Blizzard's own UI there).
  - Open: the probes run at login by themselves; `record` (the client's
    answers for the simulator shim, about 0.75 MB) runs only from the
    Bo's stuff menu entry "Probe: record"; `padcheck` (why the
    gamepad can go dead after switching apps: devices, CVars, 3 seconds of
    raw and mapped gamepad state, the frames that take gamepad buttons,
    keyboard focus) runs only from "Probe: gamepad check", asks you to press
    gamepad buttons for 3 seconds and then, out of combat, sets
    `GamePadEnable` to 0 and back to 1. `gamepads` (can the client keep a
    layout per controller?) runs only from "Probe: gamepads": a seven-step wizard window
    (760x640, closes on Escape) with the instruction in large type at the top and the
    live area below: 1 the snapshot of devices, raw and mapped state,
    `C_GamePad` configs and the gamepad CVars, 2 press every button (each new
    press is logged as `device: raw N -> BINDING`), 3 push the stick up, right, down, left
    (read only: the raw axes, mapped axes and sticks of the controller
    pressed last in big text; a move of more than 0.5 is one log line;
    min and max per raw axis are stored under the vendor/product ID in
    `axes`), 4 "Swap two buttons" on the
    controller pressed last (not the active device, which can be the
    combined one), out of combat; a config with exactly its vendor and
    product ID is kept untouched, a generic one with an empty ID does not
    count. Presses seen are kept per vendor/product ID, since device IDs
    change between sessions, 5 check the swapped
    buttons (the config is built from every raw button seen, two face
    buttons swapped, axes and sticks empty; the step shows what the client
    reads back; while it is set the seen presses are frozen and logged as
    "after swap"; every result of `SetConfig`, `ApplyConfigs` and
    `DeleteConfig` and the `ADDON_ACTION_BLOCKED`/`FORBIDDEN` events are
    logged; reopening with a remap set jumps to Undo), 6 "Undo"
    (deletes the probe's own config), 7 done. It writes no binding and no CVar.
    Probes listed with `ns.menu` get such an entry.
  - Client facts: assumptions about the client, measured once in the game
    with no work for the player (`src/Bo_Probe/ClientFacts.lua`, engine
    `Facts.lua`). A fact is measured once per client build: one whose saved
    answer (no error, a real combat answer for a combat fact) carries the
    current build does not run again, so a fight after a reload provokes no
    blocked actions; a new build, a missing record or an error makes it
    pending. A pending login fact runs at login, a combat fact at the next
    fight, a press fact on the first gamepad press out of combat and the
    first in combat. The package never injects input; it only listens to
    what you press anyway. The Bo's stuff menu entry "Probe: facts listener on/off"
    turns the listener off at once (remembered across reloads) and back on. After a `/reload`,
    `lua tools/client-facts.lua` writes the answers to `data/client-facts.md`
    and prints what changed; `data/client-facts-read.md` holds facts that
    were read or remembered, by hand.
  - Test: `lua tools/probe-smoke.lua`,
    `lua tools/probe-padcheck-smoke.lua`, `lua tools/probe-gamepads-smoke.lua`,
    `lua tools/facts-smoke.lua`, `lua tools/test-client-facts.lua`
- **Quartermaster**: class spell macros and consumable macros, kept current;
  home of the Bo's stuff minimap button (click: options, right click:
  actions of other addons).
  - Changes on its own: creates macros and rewrites existing ones whose
    names match its scheme, in the account and character macro slots, at
    login and whenever spells, bags or equipment change; adds the minimap
    button and a button on the character window. A macro you made yourself
    under one of these names (`0P Fishy`, `0C ...`, `<CL> <Spell>`) is
    rewritten too. While the macro window is open nothing is written; it
    follows when the window closes.
  - Dropped spells: a spell you drop on an action slot (out of combat)
    is replaced by one of Quartermaster's own macros that casts it: the macro
    for exactly this rank if there is one (a row of `macros.tsv` with a
    `rank`; named `<CL> <Spell> R<N>`, so far only `SH EarthShock R1`),
    else its macro for the spell, else the spell stays. Your own macros
    are never used. What was in the slot before is back on the cursor, and
    the replacement says so in chat (`Earth Shock (Rank 1) → SH EarthShock R1`).
    Only your own bars are touched (main bar, the side and bottom bars, the
    stance and form pages, the extra bars); the totem bar and the vehicle,
    shapeshift and override pages are left alone, as the client allows only
    their own spells there. In combat nothing happens. The bars already set up get the same
    treatment (a sweep over every action slot) after login, after a new
    spell and after combat, with one chat line per replacement, as for a
    drop; a sweep waits while something is on the cursor, and the next
    moment catches it. Option "Spells on the action bars become their
    macro" (on by default).
  - Mouse cursor: after an equipment change (an `/equip` macro such as
    `0B Weapons` or the fishing macros) the client can switch gamepad cursor
    control on (measured: freelook stays on, cursor control flips in about
    half of the equips), which shows the mouse cursor while you play with the
    gamepad. If it was off a moment before, Quartermaster switches it off
    again, now and 0.2 and 0.5 s later. If it was on before (you use the
    cursor, say in the bags), it stays on.
  - Open: nothing to open; the option "Update macros automatically"
    switched off stops all of it. Before the client has loaded the macros
    it retries every 2 seconds, and says so in red if they never load.
  - Needs: Core.
  - Test: `lua tools/test-consumables.lua`, `lua tools/quartermaster-smoke.lua`, `lua tools/keephidden-smoke.lua`
  - Macros: one per class spell (`<CL> <Spell>`, highest rank,
    `/startattack` by rule), created once the character knows the spell, up
    to level 10 as account macros, above as character macros; only names in
    its generated `Data.lua` are managed (see `data/forever-spells/`).
    `0C Food`, `0C Water`, `0C Health`, `0C Mana`, `0C Bandage`,
    `0C Weapon`, `0B Open`, `0P Fishy`, `0P Fishy Buff`, each rewritten with
    the best item in the bags. These are account macros, shared by all
    characters, and get the question-mark icon again once per session.
    `0C Weapon` can craft a missing stone (`/run BoQuCraft` opens
    Blacksmithing, crafts and closes it);
    `0P Fishy` equips a fishing pole, opens trunks and casts Fishing. For
    every class there is a hidden secure button `BoQuToggleRF` that class
    macros click to toggle Righteous Fury. The character window's button
    writes the equipped weapons into `0B Weapons`.
- **Rally**: the group finder by controller: list yourself with roles, play
  style and newcomers; the activities you listed last are ticked again.
  Categories that need a comment (Custom) are left out: Blizzard's comment
  box refuses addon text.
  A second tab, Group Browser, searches when it opens and on Refresh; a
  click on a result opens a menu to whisper or ask for an invite.
  - Changes on its own: nothing; its dropdowns write only Rally's own saved
    values. On first open it loads Blizzard's group finder addon
    (`Blizzard_GroupFinder_VanillaStyle`) for its row templates.
  - Open: `/rally` or the key binding "Open or close Rally" (category "Rally").
  - Needs: Core.
  - Test: `lua tools/rally-smoke.lua`, `tools/sim.sh --test Bo_Rally`
- **Reflex**: if this, then that: rules join situations to actions, each a
  checkbox. A new rule is one entry in `src/Bo_Reflex/Rules.lua`.
  - Changes on its own: console variables while a situation lasts, put back
    afterwards; some pet sounds (big cat, wolf idle) muted while resting
    (again on every target change, since other addons may unmute them); the
    minimap tracking after death; the townsfolk tracking (Mailbox, trainers,
    ...), set the same on every character at each login.
  - Open: options only.
  - Needs: Core.
  - Test: `lua tools/reflex-smoke.lua`, `tools/sim.sh --test Bo_Reflex`
  - Rules today: louder sound effects (also in the background) while
    fishing, self highlight in combat, pet sounds quiet while resting (in an
    inn or a capital city), tracking back after death, shared townsfolk
    tracking; all on by default.
- **Rings**: sets up my OPie rings from this repo instead of by hand, through
  OPie's API for rings that belong to another addon. The rings are data in
  `src/Bo_Rings/Data.lua`, written the way OPie reads an entry; OPie decides
  everything it can (conditions such as `[known:ID]` or `[race:...]`, the
  `{{spell:ID}}` placeholder that picks the highest known rank and hides
  what the character does not know). Two rules are the addon's own, decided
  once at login: an entry with `addon = "Name"` stays out when that addon is
  not loaded, one with `client = { "forever" }` when the game client is not
  listed.
  - Changes on its own: adds the ring "Rings: Root" and its sub-rings
    ("Rings: ...", names `BoRings...`) to OPie at login. A ring with a
    `hotkey` in the data is bound and is a root; "Rings: Root" is bound
    to Ctrl-Shift-Left Shoulder.
    "Rings: Class" (Ctrl-Shift-Right Shoulder) nests one ring per class
    (Warlock, Paladin, Mage, Shaman, Priest), each embedded and limited to
    its class, so only the played class's spells show; its spell IDs are
    Classic IDs, unverified for this client (the menu entry "Rings: what is
    left out" lists unknown ones).
  - "Rings: Panels" has six slots in a fixed order, so each theme lies in
    the same direction on every client: Collections, All The Things, the
    ring Knowledge (Dungeon Journal, RXP Guide), Calendar, and the rings
    Legacy and Social (one entry per tab). Guild (in Social) shows only in
    a guild. A slot whose entries are all left out is dropped and listed in
    the left-out report; "Rings: System" holds Reload and OPie Settings.
    `State.lua` keeps the two OPie conditions `bostate` and `boguild` current
    from game events, through OPie's Kindred. "Rings: State" is embedded in
    "Rings: Quest Items" and shows one action, the one that fits now (leave
    vehicle or taxi, enter or leave the dungeon, leave party). A game window
    opens by a secure `/click` of its own Button, as ConsolePort does, which
    also works in combat; the tabs of Social and Legacy are not named
    Buttons, so those entries run Blizzard's Lua with `/run`, which the game
    refuses in combat. Left out: Character (bound directly), Player Options
    (no ConsolePort dependency), Whisper, Quest Log, Group Finder, Game Menu.
    What was read, from which file, and what is unmeasured:
    `data/client-facts-read.md`. Nothing here binds Back.
  - Icons: each is a file or atlas the Forever UI code or an installed addon
    names. At login every string icon is checked with `GetFileIDFromPath` and
    `C_Texture.GetAtlasInfo`; one the client does not know gets a red chat
    line and is listed in "Rings: what is left out".
  - Open: hold the binding. "Rings: what is left out" in the Bo's stuff
    menu reports what is left out; the rings are set at login, `/reload`
    sets them again. The left-out report lists the entries the addon's own
    rules dropped, and the spell IDs in the data this client does not know
    at all.
  - "Rings: Bo's stuff" (in Util) lists the actions in `BoStuffMenu`, one
    entry each, so the controller reaches them; `/rings menu N` runs the
    N-th (the numbers follow the menu order, Probe entries first). The list
    is read when the rings are set at login: actions added
    to `BoStuffMenu` later appear after `/reload`. Each item is
    `{ text, func, icon }`; the ring entry takes the icon from the item.
  - Needs: OPie.
  - Test: `lua tools/rings-smoke.lua`, `lua tools/rings-state-smoke.lua`,
    `lua tools/test-rings-describe.lua`,
    `tools/sim.sh --test Bo_Rings`
  - `lua tools/rings-describe.lua --all-addons` prints the data as a tree in
    the layout of `opie-describe`, for a client and loaded addons (options in
    its header), and lists what the addon's own rules leave out. It exits 1
    on broken data (duplicate token, a nested ring that does not exist, a
    cycle).
- **Stay**: Blizzard windows keep their state across `/reload`, per
  character.
  - Changes on its own: puts back the recipe last selected in each
    profession (a recipe a toast or link opens wins). No group finder
    play style and no objective tracker: putting those back tainted
    Blizzard's own code.
  - Open: nothing to open.
  - Test: `lua tools/stay-smoke.lua`
- **Tea**: the chat: font, short channel names, the chat back after
  `/reload`. Replaces BasicChatMods.
  - Changes on its own: the chat's font face and outline, short channel
    names, the level before player names, an icon for newcomers, no minimize
    button on undocked windows; it saves the chat per character, whispers
    included, in its SavedVariables (`TeaChatDB`) from logout until the next
    login, and puts it back after `/reload`, before the lines the load printed
    already, leaving out talk older than 15
    minutes and the intro lines every load prints. The short channel names
    (`[T]`, `[P]`) need the English client; other languages get the
    numbered form (`[2]`).
  - Open: Options → AddOns → Bo's stuff → Tea (font and outline);
    shift-click a chat tab to copy its text.
  - Needs: Core; no BasicChatMods (Tea stays off while it is loaded).
  - Test: `lua tools/tea-smoke.lua`
- **Twirl**: a button layout per controller, in global modes. Remap each
  controller's buttons; the client keeps one config per vendor/product ID
  (`C_GamePad` `SetConfig`, `ApplyConfigs`), so a Joy-Con and an Xbox
  controller can differ. Stick rotation is open (it needs the raw axis, axis
  name and scale of the controller's default config, which no call reports).
  - Changes on its own: puts its configs back at login if the client lost
    them, writes mappings made in combat when it ends, and sets its OPie ring
    "Twirl" (see Rings below). Nothing else; no binding and no CVar.
  - Modes: a mode is global, a name like "Fishing" that every controller is
    in at once. "Default" is always there and means no mappings. Each
    controller keeps its own mappings per mode; the config written for it is
    its mappings in the active mode (none: its config is deleted). A mapping
    cannot be made on Default: "Add mapping" there asks for a mode's name
    first (an empty box; a mode of that name that exists is just switched
    to) and then goes on. `/twirl profile NAME` switches the mode (`Default`:
    the plain controllers). The red "New mode" button asks for a name. The gear
    button's menu has "Rename…" (keeps the mappings and the active state) and
    "Delete…" (it asks first; removes the mode from every controller); the
    gear is off on Default. "Reset controller" (it asks first) deletes this controller's
    mappings in every mode, and our config.
  - OPie ring: Twirl sets an external ring "Twirl" after the login (OPie
    refuses a second set of a ring that was set before it): the window
    first, then Default, then one entry per mode (`/twirl profile NAME`; the
    token of a mode's entry is its name in hex). It is set again when a mode
    is made, renamed or deleted, and in combat after the combat. Without
    OPie nothing happens. "Rings: System" nests it; Rings loads after Twirl
    (OptionalDeps) so the ring is there first.
  - Pictures: the controller's picture in the band and the generic one in the
    portrait ring are Twirl's own drawings (`tools/twirl-art/*.svg`, turned
    into `src/Bo_Twirl/media/*.tga` by `tools/make-twirl-art.py`), in the
    colours of the client's own controller icon, which does not draw in the
    game. Joy-Con (L) and (R) (Nintendo 1406, product 8198 and 8199), Xbox
    (Microsoft 1118), PlayStation (Sony 1356) and a generic one for any other.
  - Open: `/twirl`, the key binding "Open or close Twirl" (category
    "Twirl"), the Bo's stuff menu entry "Twirl: controller mappings" or the ring
    "Twirl" in "Rings: System". The window is 400 wide and looks like Rally's:
    the group finder's role band, inset and divider, with Zap's flat rows.
    The band holds the selected controller's picture and, as text, its name
    and "Connected" or "Not connected" (dimmed), or for a config another addon
    set "Set by another addon: read-only". Under the band, one row: the
    mode's stepper (Blizzard's own, as Rally's; it lists only the modes), the
    gear button, and the controller's stepper (every connected controller and
    every one with saved mappings; "(not connected)" in grey). With one
    controller known the controller stepper is gone and the mode stepper
    takes the row. Choosing a mode switches it for every controller at once,
    as the ring does, so the effect can be tried right away. At first the
    controller pressed last is selected, else the first connected one. Then
    a row with the red "New mode" and "Add mapping" (captures a button for
    a new row). Every enabled button is the red template; the grey one reads as
    disabled. The list has a row per mapped button: the input (the raw button,
    named by what the default gives for it) is a plain label with no cursor
    stop; the right zone, right-aligned after an arrow, is the binding it
    gives now (picture first, then the name, as on the left) and opens the
    output page; the X removes the mapping. The small red "Reset controller"
    sits under the list. The output page replaces the form and the list (the
    band stays): a red "Back" button, then "<button> acts as", the default as
    its own row ("Paddle 1 (default)", with its picture), then every binding in
    two columns under header bars (D-pad, Face buttons, Shoulders and
    triggers, Sticks, Paddles, Menu buttons); the current one has the gold bar
    and a check; choosing applies at once (the default removes the row). A
    binding shows the client's own picture where there is a clear one (face
    buttons, D-pad, shoulders, triggers, stick clicks, Menu, View, System);
    the others (buttons 5 and 6, paddles, Share, stick directions) get a small
    chip with short text. The capture dialog covers the inset only (the band
    stays). Its frame enables the game's gamepad button events, so the press
    does not reach the bindings; it takes the raw index from polling the
    controllers, out of combat only (10 s, Escape or combat cancels). Only
    buttons the game receives can be captured.
  - Data: `BoTwirlDB` = `{ modes = { names in the order made }, active = mode
    or nil, layouts = { ["vendor/product"] = { name, vendorID, productID,
    defaults, changes = { [mode] = { [raw] = binding } } } } }`. (The field
    is still called `changes`; the window says "mappings".) The older shapes
    (`profiles` and `active` per controller, or `buttons`) are moved into
    modes once, when the addon loads. A config that Twirl did not write (its
    name does not start with `Bo_Twirl`) is shown read-only and never changed
    or deleted; the generic config with an empty ID does not count.
  - Needs: Core; OPie is optional.
  - Test: `lua tools/twirl-smoke.lua`
- **Zap**: disenchanting by controller. Learns every item you disenchant; a
  glowing button disenchants the next bag copy (soulbound first). A tray
  shows what disenchanting gave since login and is still in the bags.
  - Changes on its own: keeps a macro named `0P Disenchant`. A macro of
    that name you made yourself gets its text rewritten; its icon stays.
    The Enabled setting switches only this off.
  - Open: `/zap`, the key binding "Open or close Zap" (category "Zap") or
    the macro `0P Disenchant`; the window edits the list.
  - Needs: the Enchanting profession (without it there is no window and no
    macro); Core.
  - Test: `lua tools/disenchant-smoke.lua`, `tools/sim.sh --test Bo_Zap`
  - Below the button, groups: Next (the listed items with a copy in the
    bags, the button's item first), Available (other weapons and armour
    from Uncommon up), Kept (in red: held by an equipment set or named by
    an `/equip` line) and Previously (listed, not in the bags).
- **Deja-vu** (`wip/`, experiment): friend and ignore lists shared by all
  characters. Works, but isn't needed in Forever: friends are Battle.net
  title friends there, so account-wide already. Kept as the home for Recent
  Allies details later.
  - Changes on its own: adds and removes friends and ignored players, and
    rewrites friend notes, on every character to match the account's lists.
  - Test: `lua tools/dejavu-smoke.lua`
- **BuffCollapse** (`wip/`, experiment): collapse the Retail buff frame.
  Broken since the 12.x secret value and taint changes; Classic has no
  collapse button.
  - Changes on its own: collapses the buff frame on every loading screen.
  - The CVar route is closed in Forever: `consolidateBuffs` does not exist
    there (`data/client-facts-read.md`, "`consolidateBuffs` does not exist").

## Setup

1. Install Nix with flakes enabled and direnv, then run `direnv allow` in
   the repo. `.envrc` loads the dev shell from `flake.nix` and then
   `.envrc.local` if it exists (not in git; a place for `WOW_DIR` and
   `DIVA_SENTENCES`). The shell is defined for macOS only.
2. The dev shell has Lua 5.1, lua-language-server, ffmpeg and Python with
   Pillow, and links three sources into the repo (see Development).
3. The WoW install is found at `/Applications/World of Warcraft` unless
   `WOW_DIR` is set; every script uses that one name.
4. `tools/sim.sh` needs macOS on Apple Silicon, a Forever install and the
   addons linked into it by `./link.sh`: it copies them from the install.
   The simulator image is the flake input `wow-ui-sim`, pinned in
   `flake.lock`.
5. `tools/gamepad.sh` needs OpenJoystickDriver (the `ojd` command, not in the
   flake) and a `/reload` macro bound to a gamepad button (North by default).
   `send` and `reload` refuse unless WoW is the frontmost app.
6. Optional, only for Claude Code users: `.claude-plugin/` is a local
   plugin marketplace with the plugin `lua-lsp-direnv`, which starts the
   language server through direnv. Register the folder as a marketplace
   named `wow-addons-local` in your Claude Code user settings;
   `.claude/settings.json` already enables the plugin.

## Development

The dev shell links three sources into the repo (not checked in):

- `.wow-ui-source`: Blizzard's UI code for Forever, the `forever` branch of
  [Gethe/wow-ui-source](https://github.com/Gethe/wow-ui-source), one commit per
  client build. Read this for how the Forever UI works.
- `.wow-resources`: lists of every global function, event and CVar in
  Forever, the `forever` branch of
  [Ketho/BlizzardInterfaceResources](https://github.com/Ketho/BlizzardInterfaceResources).
  `tools/api-check.lua` uses them.
- `.wow-api`: type annotations from
  [Ketho/vscode-wow-api](https://github.com/Ketho/vscode-wow-api), loaded by
  `.luarc.json`. They follow Retail, so completion and types are only close
  for Forever; trust the two sources above where they differ.
- `.wow-ui-source-retail`, `.wow-resources-retail`: the same two for Retail
  (the `live` branches), for the addons that also load there.

The main command runs every test that needs no game; `--sim` adds the
simulator tests:

```sh
direnv exec . tools/test.sh
direnv exec . tools/test.sh --sim
```

It runs every `tools/*-smoke.lua` and `tools/test-*.lua` and the Reflex
trace replay. `tools/stubs.lua` holds the WoW API stubs those tests share.

Two tests check the working rules of "Working with Bo" in the source:
`tools/test-slash-commands.lua` (rule 2: every slash command is a window
toggle with a key binding, or is called by a ring or menu entry) and
`tools/test-pad-word.lua` (rule 7: no "pad" for the gamepad in our own
text).

The other tools, each with usage in its header. Prefix them with
`direnv exec .` outside the dev shell.

Checks:

```sh
lua tools/api-check.lua            # calls Forever doesn't have
lua tools/api-check.lua --retail   # calls Retail doesn't have
lua-language-server --check="$PWD" --checklevel=Warning
lua tools/opie-describe.lua PATH/OPie.lua   # OPie's saved rings as a readable tree
lua tools/rings-describe.lua --all-addons   # the rings in src/Bo_Rings/Data.lua as a tree
lua tools/replay-tracking.lua data/traces/reflex-tracking-login.txt
                                   # Reflex against a trace Probe recorded
```

Probe, the loop with the running game:

```sh
lua tools/probe-results.lua _forever_ 1   # newest Probe run
tools/wtf-backup.sh _forever_             # archive WTF before a test session
```

Controller, end to end in the game:

```sh
tools/gamepad.sh start                 # virtual Xbox gamepad (stop, status)
tools/gamepad.sh send frames.jsonl     # play inputs (WoW must be in front)
tools/gamepad.sh reload                # reload macro, wait for Probe's save
```

Diva recordings, to compare speech recognizers:

```sh
tools/record-diva.sh               # the test sentences (--status, --devices)
tools/diva-live.sh record          # a play session; then review (status, devices)
```

Macros:

```sh
tools/macro-rename.py plan.json    # rename macros, keeping IDs (dry run; --write)
```

`tools/macro-plans/` holds two applied rename plans, kept as examples of
the input format for `macro-rename.py`.

Simulator:

```sh
tools/sim.sh OPie                  # load addons offline, list Lua errors
tools/sim.sh --test Bo_Reflex      # run sim/tests/Bo_Reflex in the simulator
```

Art and WeakAuras:

```sh
python3 tools/atlas-sheet.py --match footer --width 250- --tile 40 --out /tmp/a.png
                                   # pick UI art by eye (--help)
lua tools/wa-describe.lua WeakAuras.lua   # WeakAuras as they render, as Markdown
```

`tools/test-wa-describe.lua` tests `wa-describe.lua`.

After a client patch:

```sh
nix flake update wow-ui-source wow-resources
python3 tools/no-disenchant.py --build <new build>   # Zap's no-disenchant list
```

Per-character data in SavedVariables is keyed by `UnitGUID("player")`, not
by name and realm: Forever's `UnitName` gives only the first name, and early
in the login `GetRealmName` is still empty. `BoCore.characterStore`
(`src/Bo_Core/Store.lua`) is the pattern, including moving entries from old
name-realm keys. Macros are written through `BoCore.ensureMacro`
(`src/Bo_Core/Macros.lua`).

Own windows are made for the controller and look like Blizzard's:

- Build them with `BoCore.panel` (`src/Bo_Core/Panel.lua`). It holds what a
  tool can: a UI panel the panel manager places on the left beside other
  windows and closes on Escape (layout as frame attributes, never written
  into `UIPanelWindows`, which would taint it), the character window's
  sounds, ConsolePort's cursor (`ConsolePort:AddInterfaceCursorFrame`), and
  in combat a chat line instead of a toggle the game would drop; windows
  with secure buttons (`secure = true`) also close when combat starts. Add
  behaviour with `HookScript`, not `SetScript`.
- Lists scroll with `BoCore.scrollList`: rows scrolled out above hide, so
  the cursor doesn't stop on a sliver of one.
- One cursor stop per button, on a grid the d-pad can step through (shared
  column centres). A row may hold several buttons if they sit in the same
  column centres on every row.
- Never Blizzard dropdowns (`Blizzard_Menu`) for values Blizzard's code
  reads: ConsolePort clicks their items by running the script from addon
  code, which taints what they set. Its click on an ordinary button counts
  as a hardware event, so use own buttons. A dropdown is fine for a value
  only our own code reads: Rally's three dropdowns, and the two steppers
  (`BoCore.stepper`, Blizzard's own template with arrows) of Rally and Twirl,
  write only their own saved values.
- The look of the nearest Blizzard window: its templates and atlases,
  picked with `tools/atlas-sheet.py` and then judged in the game; readable
  text through Glam where Blizzard's is hard to read.
- English text, with the usual WoW words.

`tools/sim.sh` runs [wow-ui-sim](https://github.com/Osso/wow-ui-sim) natively
from its macOS release; it only reads the install and writes SavedVariables to
a temporary folder. `sim/!BoSimShim` and `sim/!BoSimShimSecure` fill client
APIs the simulator lacks and are never linked into the game. Tests in
`sim/tests/<addon>/` drive the real addon with `A_Admin.FireEvent` and the
manual clock; where the simulator has no state of its own, they stub the API
with what Probe recorded in the game.

## Working with Bo

How Bo and the agents work on this repo. Every agent reads this before it
starts; `CLAUDE.md` points here.

1. **What Bo is asked to do is in the ring.** Whenever an agent asks Bo to
   trigger something in the game (a probe, a switch, a measurement, a
   console variable to try, also a reload), an entry in the Bo's stuff menu
   (`BoStuffMenu`, shown as the ring "Rings: Bo's stuff") exists before the
   ask. Chat names the entry, never a command to type. The entry lives only
   as long as the ask: once the measurement is evaluated, the entry goes,
   and the probe behind it too.
   - The entry is `{ text = "Addon: what it does", func = ..., icon = ... }`,
     inserted into the global `BoStuffMenu`. Probe entries (`ns.menu` in
     `src/Bo_Probe/Probe.lua`) go in at the front, newest first, so Bo finds
     the probe to run at the top: append new probes at the end of
     `Probes.lua`; other addons append behind them. A new entry brings its own icon,
     distinct from the others (a file ID, a path under `Interface\Icons`, or
     an atlas the client lists): the ring shows only the icon, the label is
     cut off. An entry without one is reported at login and in "Rings: what
     is left out".
2. **A slash command needs a reason.** Two reasons count, nothing else:
   - Window: every window Bo opens and closes has one toggle action,
     available as a slash command and as a key binding (`Bindings.xml` and
     `BINDING_NAME_...`); which one Bo uses is Bo's choice, and rings call
     the slash command. A window is a frame made with `BoCore.panel`
     (`src/Bo_Core/Panel.lua`); bars, auras, HUD elements and Blizzard
     Options pages are not.
   - User: any other command form (also an argument of a window command)
     exists only if a ring entry in `src/Bo_Rings/Data.lua` or a
     `BoStuffMenu` entry calls that slash form. A menu entry that calls the
     Lua function directly is no user of the slash form.
   - Before listing something as missing or proposing to add it, ask
     whether it has to exist at all, and who needs it. A list of gaps comes
     with the agent's own judgement on each item, not as a to-do list; this
     holds for reports passed on from another agent too.
   - Everything else is deleted, not made reachable. What should run
     automatically gets no command as a way out; if it does not run, that
     is a bug, reported loudly (a chat line saying what failed).
   - `tools/test-slash-commands.lua` checks this.
3. **Look it up, don't guess.** Before using a function, console variable
   or event of the game, or claiming how the client behaves: Blizzard's UI
   source and the client's lists (`.wow-ui-source`, `.wow-resources`), then
   the client facts (`data/client-facts.md`, `data/client-facts-read.md`).
   Every claim says where it comes from: measured, read or remembered.
   - Before calling or hooking a function of the game (`C_*`, a global, a
     Blizzard frame or its script), look it up in Blizzard's UI source for
     that client: `.wow-ui-source` (Forever) and `.wow-ui-source-retail`. The
     generated documentation
     (`Interface/AddOns/Blizzard_APIDocumentationGenerated`) gives arguments
     and return values, Blizzard's own callers show the use. Clients differ,
     and what is remembered from another client was wrong more than once (a
     required argument, a window that does not exist here). The stub a test
     uses for such a function takes and refuses what the documentation
     says. Not found there: say so and treat the call as unverified.
   - Before claiming how the client behaves, or asking Bo to test it, look
     in `data/client-facts.md` (measured) and `data/client-facts-read.md`
     (read or remembered).
   - The same holds for our own code. Before proposing a rule, a check or a
     design, or claiming how one of our addons behaves, read the code
     concerned (for example `src/Bo_Core/Panel.lua` before saying anything
     about windows), and name the source: read, measured or remembered. An
     agent whose context was summarized knows the code only from the
     summary; three wrong claims about our windows came from that.
   - **Own addons first.** For behaviour seen in game, first check
     "Addons" in this README for one of Bo's addons that does it (it also
     says which third-party addon it replaces), then `src/`; only then
     third-party addons. In a client's `Interface/AddOns`, Bo's addons are
     symlinks to `src/`; a search there follows them only with `grep -R`.
4. **Measure once, then know.** An assumption about the client that is
   needed more than once becomes a client fact with a probe
   (`src/Bo_Probe/ClientFacts.lua`) instead of being tested case by case.
   - A new assumption worth keeping becomes a fact in `data/client-facts.md`
     (measured through `src/Bo_Probe/ClientFacts.lua`) or in
     `data/client-facts-read.md` (written down by hand with its source).
5. **Ask Bo to test only what is worth testing.** Not what other addons
   do, not what was already checked. A test asks Bo for no more than
   playing and a reload. Nothing injects input.
6. **Small packages.** Of something new, first a small version that shows
   whether the approach holds.
7. **One word per thing.** Gamepad, never "pad" (the d-pad keeps its
   name). Never just "cursor": the mouse cursor, the gamepad cursor (the
   mouse cursor moved by the stick), the interface cursor (ConsolePort's
   marker that jumps between elements), Blizzard's navigation
   (`Blizzard_GamepadSmartNavigation`). Freelook: the mouse cursor is
   hidden and centred, the stick turns the camera.
   - `tools/test-pad-word.lua` fails for "pad" meaning the gamepad in
     README, `CLAUDE.md`, `data/*.md`, Lua comments and player-visible
     strings and shell comments and messages; its allow list names the
     leftovers.
8. **One builder changes the code.** The builder is a session started in
   this repo. It works in its own worktree on a branch, runs
   `tools/test.sh --sim` and commits there only when that exits 0. The
   concept session (in Bo's notes) writes the task, reads the diff and
   merges the branch; the game loads `src/` of the main checkout through
   symlinks, so it sees only merged work.
9. **Nothing is pushed** unless Bo says so. The repo is public: no
   character, realm or account names and no WTF paths in committed files.
10. **Read other addons' formats as text.** Before reading a format another
   addon saves (OPie's rings, a WeakAuras export), a tool renders it into
   text made for reading, and the agent works from that text:
   `tools/opie-describe.lua`, `tools/wa-describe.lua`. Read raw, such
   formats were misread again and again.

## Patches to other addons

`patches/` holds local fixes to third-party addons, as unified diffs against
the addon folder (`patch -p1 -d <AddOns>`). An addon manager update overwrites
them, so the patched addon is taken out of it. Patches to addons whose license
forbids redistribution stay local: they are gitignored and not in this repo.

- `opie-forever-gamepad.patch` (local only; OPie is "All rights reserved"):
  OPie 8.10.2 on Forever, two fixes for rings on the gamepad camera stick:
  - The camera stick still turned the camera, because Forever ignores OPie's
    camera-speed CVar writes; OPie now also swallows the stick's events, as
    it already does for the left stick.
  - Releasing, rotating or opening a nested ring ignored the stick's choice:
    OPie's secure code uses the stick only while the cursor sits exactly at
    its centered position, and on Forever it sat at y=0.600386 instead of
    0.6; the tolerance is now about one pixel.

## License

ISC, see `LICENSE`. Exception: the data tables in
`src/Bo_Quartermaster/Connoisseur/` are MIT, by Gogo1951 (see the `LICENSE`
there).
