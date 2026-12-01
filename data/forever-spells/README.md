# Forever class spells

Data for class macros on WoW Forever (client 1.60.1, build 70888): which
spells get a macro, and which of them need `/startattack`. Collected on
2026-11-12. Quartermaster (`src/Bo_Quartermaster`) uses it: `make-macros.py`
turns `macros.tsv` into the generated `src/Bo_Quartermaster/Data.lua`, and
the addon manages only the macros listed there.

## Plan it serves

- One macro per class spell, named `<CL> <Spell>`, `#showtooltip` and
  `/cast <Spell>`:
  - for attacks, with `/startattack` unless a rule below leaves it out
    (spells that start auto attack themselves, among others);
  - for spells with ranks, so the highest rank sits on the bar. No automatic
    rank upgrade: lower ranks on purpose stay where they are.
- No macro for spells cast on others (ConsolePort's raid cursor doesn't
  target through macros), for self-replacing spells (Paladin auras, stances)
  or for rage/energy abilities that aren't attacks (their ranks replace
  each other).
- Rage/energy attacks get a macro only when it adds `/startattack`: in
  `macros.tsv` every one of them has `startattack yes`, and the ones
  `auto-attack.tsv` decides as `no` (most Warrior, Rogue and Feral attacks,
  which start auto attack themselves, plus Gouge and Cheap Shot) have no
  macro. Mana spells decided `no` (Holy Strike, the ground AoE, Entangling
  Roots) keep their macro, without `/startattack`.
- `macros.tsv` is the decided set. Quartermaster reads it through the
  generated `Data.lua` and asks the spellbook only which of those spells
  the character knows.

## `/startattack` rules (decided 2026-11-12)

- With `/startattack`: every attack that doesn't start auto attack itself,
  casters included (Mage, Warlock, Priest, Shaman, Druid spells): when a
  mob reaches a caster, melee is already on instead of being switched on
  by hand. Paladin seals too, on purpose (Paladin playstyle).
- Without:
  - spells that start auto attack themselves (the flags below);
  - crowd control that breaks on damage (Gouge, Sap, Blind, Polymorph,
    Hibernate, Repentance, Shackle Undead, Seduction, Scatter Shot,
    Distract, Confounding Flash; Fear, Psychic Scream, Howl of Terror,
    Scare Beast, Entangling Roots break at a damage threshold instead);
  - ground AoE that doesn't hit the target (Blizzard, Flamestrike, Rain of
    Fire, Hurricane, Volley).
- Hunter: left out for now. Melee `/startattack` on shots probably stops
  Auto Shot (unverified).

## Files

- `class-spells.tsv`: candidate spells per class from Wowhead's Forever
  lists (`wowhead.com/forever/spells/abilities/<class>`, read as
  `g_listviews.spells.data` in a browser). Columns: `class spell type note
  ranks first_level attack macro`.
  - `type`: `ability` (rage/energy) or `spell` (mana), from the tooltip cost.
  - `note`: `friendly`, `self-replacing`, `self-replacing?` (unchecked:
    Hunter aspects, Mage armors and wards), `stance`.
  - `macro`: `startattack`, `rank` or empty. The first pass only: it marks
    every attack `startattack`, also the ones `auto-attack.tsv` decides as
    `no`. What counts is `auto-attack.tsv` and `macros.tsv`.
  - Not authoritative: Wowhead's Forever lists include Season of Discovery
    rune spells and book ranks (one more rank than the trainer, e.g. Holy
    Light 9). Runes, passives and pet skills were removed by hand.
- `auto-attack.tsv`: for each attack spell of `class-spells.tsv`, how many
  of its spell IDs carry each auto attack flag (`spell_ids`,
  `initiates_combat`, `post_cast`, `next_swing`), then three columns decided
  by hand: the verdict from the flags alone (`startattack_needed`: `yes`,
  `no`, `check` where a next-swing flag is also set), the `decision` after
  the rules above (`yes`, `no`, `skip` for Hunter), and `why`.
- `fetch-flags.js`: prints the count columns of `auto-attack.tsv` for a
  hand-typed list of spells (`WANT`); run in a browser console on wago.tools
  (see the file). The last three columns stay hand-made.
- `macros.tsv`: the decided macro set: `class spell level startattack rank`
  (Hunter left out). `rank` is optional and empty so far: a row with a rank
  is a macro for exactly that rank (it casts `Name(Rank N)`). Its name is
  `<CL> <Spell> R<N>`, derived: the name scheme of `short()` with 3
  characters less for the spell (`Earth Shock` rank 1 is `SH EarthShock R1`).
  A spell dropped on an action bar gets that macro for its rank, else the
  row without a rank.
- `make-macros.py`: turns `macros.tsv` into `src/Bo_Quartermaster/Data.lua`.
  It holds what the rules derive per spell, each with its source: the name
  scheme (`<CL> <Spell>`, 13 characters for the spell, steps in `short()`),
  Warrior stances (`SpellShapeshift.ShapeshiftMask`), channels
  (`SpellMisc Attributes_1 & 0x44`, cast with `[nochanneling:]`), ground spells
  (`[@cursor]`, no `/startattack`), `/petattack` only on Shadow Bolt and
  Immolate (Affliction switches targets), and the hand-made macros it leaves
  alone (Demon Skin/Armor: `WL Demon Armor` upgrades by `[known:]`).

## Sources

- **Spell flags: wago.tools.** It publishes the client's DB2 tables for each
  build, Forever included (product `wowf`):
  `https://wago.tools/db2/<Table>/csv?build=1.60.1.70888`. Three tables:
  - `SpellMisc`: `Attributes_0` … `Attributes_16` bitfields, keyed by
    `SpellID`.
  - `SpellName`: names.
  - `SkillLineAbility`: which spells a skill line teaches; filters out
    NPC spells of the same name.
- **The bits**, as Wowhead names them under "Flags" on a spell page:
  - `Attributes_1 & 0x200`: "Initiates Combat (Enables Auto-Attack)"; auto
    attack starts when the key is pressed.
  - `Attributes_2 & 0x100000`: "Initiate Combat Post-Cast (Enables
    Auto-Attack)"; it starts after the cast.
  - `Attributes_0 & 0x4` or `0x400`: on next swing (Heroic Strike, Maul).
- **Breaks on damage:** table `SpellInterrupts`,
  `AuraInterruptFlags_0 & 0x2` (set on Polymorph, Gouge, Sap, Blind, not on
  Hammer of Justice or Frost Nova). Fear and Entangling Roots don't carry
  it; they break at a damage threshold.
- **Checked in game** with the Probe (`src/Bo_Probe`, melee log, Paladin
  level 10, spell buttons without `/startattack`): Holy Strike and Judgement
  start auto attack themselves (Holy Strike already at the send event,
  Judgement only after), Seal of Righteousness doesn't. This matches the
  flags.
- **No in-game API** gives these flags (checked against the API
  documentation in `.wow-ui-source`). The spellbook API does answer the
  other rules: `C_Spell.IsSpellHarmful`, `IsSpellHelpful`, `IsSelfBuff`,
  `C_SpellBook.IsSpellBookItemLowRank`, `C_Spell.GetSpellPowerCost`.

## Decided 2026-11-12/13 (with Bo)

- Spells that replace themselves (auras, stances) get no macro; toggles
  live in hand-made macros or OPie.
- Spells that start auto attack only after the cast (flag "Initiate Combat
  Post-Cast") get `/startattack` (2026-11-14): if the cast fails (no mana,
  out of range), nothing starts. An inference from the flag that was
  missed at first, not a new measurement. Applies to Judgement, Intercept
  and Shank; not to Cheap Shot, which must be cast from stealth.
- No pet stance commands in spell macros (`/petdefensive` does nothing in
  this client anyway).
- Holy Shield gets `/startattack`, like the seals.
- Which buffs replace each other comes from the spell descriptions in
  table `Spell` (`Description_lang`), e.g. "Only one Aspect can be active
  at a time", not from measuring. Exclusive groups among self buffs:
  Paladin auras and seals, Hunter aspects, Mage armors (Frost, Ice, Mage
  Armor), Warlock Fel Armor, tracking. It changes no macro: Mage armors and
  aspects have none in `macros.tsv` (Hunter left out).

## Open

- Hunter shots: melee `/startattack` is likely the wrong thing there; Auto
  Shot is a separate question.
- Whether a higher rank replaces its spellbook entry: the data doesn't
  say; the melee log can still measure it.
