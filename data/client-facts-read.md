# Client facts (read, not measured)

Facts about the client (Forever, interface 16001) that an agent read in
Blizzard's sources or the generated lists, or remembers, and nobody measured
in the game. Written by hand; `tools/client-facts.lua` leaves this file alone.
Measured facts are in [client-facts.md](client-facts.md). Look in both before
claiming how the client behaves or asking the player to test it. A new
assumption worth keeping becomes an entry: the claim, where it was read, and
(for a claim from memory) that it is unverified.

Where the Blizzard code comes from: `.wow-ui-source` is the `forever` branch
of Gethe/wow-ui-source, an outside extraction of the client's UI files, version
1.60.1.70862 (`.wow-ui-source/version.txt`, rev in `flake.lock`). The installed
client is 1.60.1.71139 (`World of Warcraft.app` Info.plist), a newer build; the
client's own Blizzard UI files are not readable on disk (only addons are), so
no claim below is compared with the installed build. Entries marked "Not
read" say what that leaves open.

## No CVar hides the mouse cursor earlier on gamepad input

- Source: read in `.wow-resources/Resources/CVars.lua`: no CVar in the list is
  described as hiding the mouse cursor on gamepad input. The nearest are
  `GamePadCursorAutoDisableSticks`, `GamePadCursorAutoDisableJump`,
  `GamePadCursorAutoEnable` (all about the gamepad cursor) and
  `GamePadOverlapMouseMs` (how long after gamepad and mouse input the client
  switches to one of the two).
- Not measured: the list says what a CVar is described to do, not what the
  game does.

## `C_PetJournal.DismissSummonedPet` requires the pet's GUID

- Source: read in
  `.wow-ui-source/Interface/AddOns/Blizzard_APIDocumentationGenerated/PetJournalInfoDocumentation.lua`:
  one argument `petID` of type `WOWGUID`, not nilable.

## The professions window is `ProfessionsFrame`; `ProfessionMicroButton` toggles it; there is no `ProfessionsBookFrame`

- Source: read in
  `.wow-ui-source/Interface/AddOns/Blizzard_MicroMenu/Camelot/MainMenuBarMicroButtonsOverrides.lua`:
  the comment "Camelot has no ProfessionsBookFrame; the button toggles
  ProfessionsFrame instead", and `ProfessionMicroButtonMixin:GetToggledFrame`
  returns `ProfessionsFrame`. The frame is defined in
  `.wow-ui-source/Interface/AddOns/Blizzard_Professions/Camelot/Blizzard_ProfessionsFrame.xml`.
- Open: `Blizzard_UIParentPanelManager/Mainline/UIPanelWindows.lua` still lists
  `ProfessionsBookFrame`; that folder has no Camelot counterpart in this
  source, so whether the frame exists in the client is not settled by the read.
- `ProfessionMicroButton` is a named Button (`Blizzard_MicroMenu/Mainline/`
  `MainMenuBarMicroButtons.xml`, `MainMenuBarMicroButtons.lua:673-687`); its
  `OnClick` calls `ToggleProfessionsBook()`, which toggles `ProfessionsFrame`
  when there is no `ProfessionsBookFrame`
  (`Blizzard_ProfessionsBook/Blizzard_ProfessionsBook_Bootstrap.lua:7-16`), so
  the entry is `/click ProfessionMicroButton`. A secure `/click` runs that
  Blizzard code secure and opens the window in combat; an insecure
  `button:Click()` from `/run` does not (see the combat refusal for panels
  below). Not measured.

## `C_Weather.GetCurrentWeather` returns `{ type, intensity }`

- Source: measured in the game by the former weather probe of Bo_Probe
  (Forever, November 2026), at login and on `WEATHER_CHANGED`: `type` was 0,
  1 and 2, `intensity` from 0 to 1. What each `type` number stands for was
  not recorded.

## Blizzard's window navigation works only in the gamepad interface style

- Source: read in `.wow-ui-source/Interface/AddOns/`:
  - `Blizzard_GamepadSharedUtility/FrameControlsManager.lua:385` and `:474`:
    `FrameShown` and `FrameHidden` start with
    `if not InputUtil.IsGamepadUIEnabled() then return end`.
  - `Blizzard_SharedXML/Mainline/InputUtil.lua:11-12`: `IsGamepadUIEnabled()`
    is `C_InputInterfaceStyle.GetCurrentStyle() == Enum.InputDeviceInterfaceType.Gamepad`.
  - `Blizzard_SettingsDefinitions_Shared/Gamepad.lua:277-291`: the "Gamepad UI"
    checkbox reads `InputUtil.IsGamepadUIEnabled()` and writes the CVar
    `InputDeviceInterfaceStyle` (Gamepad or Mkb).
  - `Blizzard_Gamepad/Core.lua:72-74`: the gamepad init for that style sets the
    temporary CVars (`SetupCVarsForInputMode(true)`, defined `:1-46`) and
    activates the binding context `GamepadModeInGameCore` (`:54`); the
    uninit undoes both. `Blizzard_SharedXML/InputUtil.lua:76-80` runs such
    callbacks on the event `INPUT_DEVICE_INTERFACE_TRANSITION`. So the one
    switch turns on Blizzard's whole gamepad UI.
- Consequence (inferred from the above): in the mouse-and-keyboard style
  neither an addon frame nor a Blizzard window (Mail, Character, ...) gets
  this navigation.
- Not read: that `GetCurrentStyle()` returns the value of that CVar. It is a C
  function with no Lua source; the link is the checkbox writing the CVar.
- Not measured.

## In combat, insecure calls into Smart Navigation are refused

- Source: read in `.wow-ui-source/Interface/AddOns/`:
  - `Blizzard_GamepadSmartNavigation/SecureHelper.lua:26-28`:
    `IsSecureOrOutOfCombatRestriction()` is `issecure() or not
    IsAddOnRestrictionActive(Enum.AddOnRestrictionType.Combat)`; it is the
    default `validate` of `WrapFunction` (`:168`).
  - `SecureHelper.lua:175-190` (`InvokeFunction`): an insecure caller goes
    through the `invoke` attribute; the handler (`:79-126`) runs the function
    only if `validate` returns true, else it calls
    `DisplayInterfaceActionBlockedMessage()` (`:124`) and returns nothing.
  - Wrapped this way: `FrameShown` and `FrameHidden`
    (`Blizzard_GamepadSharedUtility/FrameControlsManager.lua:464`, `:561`),
    `HandlePopupShown` and `HandlePopupHide` (`:583`, `:589`), and in
    `Blizzard_GamepadSmartNavigation/SmartNavigation.lua`
    `SetTargetButtonForFrame` (`:1015`), `HandlePanelOpen` (`:1771`),
    `RefreshButtonGroups` (`:1797`), `SelectFirstButton` (`:966`) and others.
- Not read: what an addon sees of the refusal (an event or only the message);
  the source shows the message call, nothing else. Not measured.

## `/click` is not in `SlashCmdList`; the probe's click fact measures only `:Click()` on a plain button

- Source: read in `.wow-ui-source/Interface/AddOns/` (build 1.60.1.70862):
  `Blizzard_ChatFrameBase/Shared/SlashCommands.lua:726` registers it with
  `SlashCommandUtil.CheckAddSecureSlashCommand(SLASH_COMMAND.CLICK, ...)`,
  not through `SlashCmdList`. So the probe's `slashClick` half of
  `click-hidden-button` reports "SlashCmdList.CLICK is missing" by design.
- Measured (`data/client-facts.md`, `click-hidden-button`): `:Click()` on a
  plain, hidden, non-secure Button of our own runs its `OnClick`, in and out
  of combat; nothing is blocked.
- Not measured: a secure `/click` of Blizzard's protected micro buttons from
  an OPie macro in combat. That stays a read fact (next section) until the
  in-game check confirms it.
- Observed (Bo, in game, Forever, 2026-12-01) and read: Bo's macro
  `/run if not MovePadFrame then MovePad_LoadUI(); MovePadFrame:Hide()end`
  then `/click MovePadForward` works in combat.
  - Read (`Blizzard_MovePad/Blizzard_MovePad.xml:29-31`): `MovePadForward`
    is a `CheckButton` whose `startAction` is the global `MoveForwardStart`
    (xml KeyValue). Its `OnClick` (`:11`) runs `OnMovePadCheckboxClick`
    (`Blizzard_MovePad.lua:115-127`), which calls `self.startAction()`.
  - So a `/click` from a macro on a hidden Blizzard button, whose `OnClick`
    calls a movement function, runs in combat.
  - Not found: whether `MoveForwardStart` is protected. The client's lists
    (`.wow-resources/Resources/GlobalAPI.lua:6226` has the name) carry no
    protected flag and the UI source has no note on it; any answer here is
    remembered, not read. The observation therefore does not show that a
    `/click` runs protected code in combat.
  - This supports, but does not replace, the check of a micro button
    (`/click` of a protected window button from an OPie macro in combat).

## Window tabs open without taint only through a secure `/click` on a named Button

- Source: read in `.wow-ui-source/Interface/AddOns/` (Forever uses the
  "Camelot" folders next to the Mainline ones):
  - `Blizzard_UIParentPanelManager/Shared/UIParentPanelManager.lua:853-860`:
    `CheckProtectedFunctionsAllowed` refuses to show or hide a UI panel when
    `InCombatLockdown()` and the caller is not secure ("We no longer allow
    addons to show or hide UI panels in combat"); `ShowUIPanel` calls it
    (`:~880`). So `/run ToggleCharacter(...)` and every other Lua route to a
    panel is refused in combat; a secure `/click` of a named Button is not.
  - Named Buttons that open a window (`Blizzard_MicroMenu/Mainline/`
    `MainMenuBarMicroButtons.lua`): `CharacterMicroButton`,
    `CollectionsMicroButton` (`OnClick` calls `ToggleCollectionsJournal()`,
    `:1637-1645`), `GuildMicroButton` (`OnClick` calls `ToggleGuildFrame()`,
    `:1310-1316`), `LegacyMicroButton` (`ToggleLegacySystemUI()`, `:1071`).
    `CharacterMicroButton`'s `OnClick` calls `ToggleCharacter("PaperDollFrame")`
    (`:560-579`). There is no Social or Friends micro button in Camelot
    (`Blizzard_MicroMenu/Camelot/MainMenuBarMicroMenu.xml` has only the frame;
    no file names one). `QuickJoinToastButton` (`Blizzard_QuickJoin/`
    `QuickJoinToast.xml:31`, hidden) is named; its `OnClick` calls
    `ToggleFriendsFrame(FRIEND_TAB_FRIENDS)` (`QuickJoinToast.lua:329-342`).
    `GameTimeFrame` is a named
    Button whose `OnClick` calls `ToggleCalendar()`
    (`Blizzard_Minimap/Mainline/GameTime.lua:132-150`).
  - Tabs are not named Buttons, so `/click` cannot press them:
    - Character: `CharacterFrameModeTab1..6`
      (`Blizzard_UIPanels_Game/Camelot/CharacterFrame.xml:568-604`) are Frames
      with an `OnMouseUp` handler (`CharacterFrame.lua:954-964`). The Lua route
      is `ToggleCharacter(subframe, onlyShow)` (`CharacterFrame.lua:3-30`) with
      "PaperDollFrame", "ReputationFrame", "SkillsFrame", "PVPRankFrame",
      "TokenFrame" or "StatisticsFrame".
    - Social: Forever's window is SocialUI, not the Camelot `FriendsFrame`.
      `ToggleFriendsFrame` hands over to `SocialUIControl` when
      `SocialUIControl.IsEnabled()` (`Blizzard_FriendsFrame/Camelot/`
      `FriendsFrame.lua:1262-1291`). The tabs are `SocialUITabType` Friends,
      FriendRequests, QuickJoin, RaidList, RecruitAFriend, RecentAllies
      (`Blizzard_SocialUIShared/SocialUISharedConstants.lua:1-8`), defined in
      `Blizzard_SocialUI/Mainline/SocialUI.lua:~175-290` (order: Friends,
      Recent Allies, Quick Join, Friend Requests, Recruit a Friend, Raid). Each
      tab is a Button made by a frame pool without a name (`:107`, click
      handler `:367`), so `/click` cannot press it.
      `SocialUIControl.OpenToTab(tabType)` shows the window on that tab
      (`Blizzard_SocialUIShared/SocialUIControl.lua:44-46`, handler
      `SocialUI.lua:~463-472`).
    - Legacy: the tabs are unnamed Frames (`Blizzard_LegacySystem.xml:7-31`);
      a click triggers `EventRegistry:TriggerEvent("Legacy.SelectPage", id)`
      (`Blizzard_LegacySystem.lua:654-657`); 1 Rewards, 2 Challenges, 3 Trees.
      `ToggleLegacySystemUI()` returns early unless the renown level is above
      0 (`Blizzard_LegacySystem_Bootstrap.lua`).
    - `/click LegacyMicroButton` opens the page last shown: `OnLoad` selects
      page 1, Rewards (`Blizzard_LegacySystem.lua:5-20`), `OnShow` does not
      select a page (`:22-48`), and `SelectPage` only stores `currentPage`
      (`:67-78`). So the first open shows Rewards; after another page was
      shown, that page. The button closes an open window (`ToggleFrame`).
      Below renown 1 the button is disabled with the tooltip
      `LEGACY_MICRO_BUTTON_LOCKED_TOOLTIP`
      (`MainMenuBarMicroButtons.lua:1094-1100`), so the click does nothing and
      the player sees only that tooltip on hover. In combat it opens the
      window like the other micro buttons (secure click, read). Not measured.
  - OPie's `uipanel` has no tab selection. In Forever it takes the "era" branch
    of `OPie/Libs/ActionBook/Handlers.lua` (list `:1643-1665`): no
    collections, calendar, currency or social entry, and reputation points at
    `CharacterFrameTab3`, which Camelot lacks.
  - Whether SocialUI loads in Forever: `Blizzard_FriendsFrame.toc` and
    `Blizzard_SocialUI.toc` both say `AllowLoadGameType: mainline`, and
    `Blizzard_FriendsFrame` carries Camelot files, so "mainline" there means
    the family and covers Forever. The player confirmed the window in the game
    (tabs Friends, Recent Allies, Friend Requests, Raid). An earlier entry here
    said SocialUI was mainline-only; that was wrong.
  - Guild is `ToggleGuildFrame()` (`Blizzard_Game/Mainline/Game.lua:1`).
- Not read: whether a `/run` call taints Blizzard's panel code afterwards
  (the macro runs insecure; the source shows only the combat refusal).
  Whether `Blizzard_Game/Mainline/Game.lua` is the file Forever loads for
  `ToggleGuildFrame`. Not measured.

## State actions (leave vehicle, taxi, dungeon, party) have secure or documented routes

- Source: read in `.wow-ui-source/Interface/AddOns/`, and in the installed
  ConsolePort:
  - `ConsolePort_Menu/Model/Buttons.lua` ("Scenarios"; the first matching
    predicate wins): `UnitOnTaxi('player')` runs `TaxiRequestEarlyLanding`;
    `CanExitVehicle` runs `VehicleExit`; `IsInLFGDungeon() and not
    IsLFGComplete()` runs `LFGTeleport(true)`; `IsPartyLFG() and not
    IsLFGComplete()` runs `LFGTeleport(false)`; `IsInGroup` runs
    `CPAPI.LeaveParty`. It refreshes on `UNIT_ENTERED_VEHICLE`,
    `UNIT_EXITED_VEHICLE`, `UPDATE_BONUS_ACTIONBAR`, `VEHICLE_UPDATE` and
    others.
  - `MainMenuBarVehicleLeaveButton` is a named Button, hidden unless
    `CanExitVehicle()` (`Blizzard_ActionBar/Shared/VehicleLeaveButton.xml:4`,
    `.lua:~35-63`); its click runs `TaxiRequestEarlyLanding()` on a taxi,
    else `VehicleExit()` (`.lua:54-63`). `/leavevehicle` calls `VehicleExit()`
    (`Blizzard_ChatFrameBase/Mainline/SlashCommandsOverrides.lua:185-187`).
    `VehicleExit` is also called from secure code (`SecureTemplates.lua:491`).
  - `LFGTeleport(false)` is called by Blizzard's own menu
    (`Blizzard_QueueStatusFrame/Mainline/QueueStatusFrame.lua:1210`);
    `IsInLFGDungeon`, `IsPartyLFG`, `IsLFGComplete` are used in
    `Blizzard_LFGUtil/Shared/LFGUtilShared.lua`. `LeaveParty` is documented in
    `PartyInfoDocumentation.lua` (`C_PartyInfo.LeaveParty`).
  - OPie: `OPie.ActionBook:compatible("Kindred", 1, N)` returns Kindred
    (`OPie/OPieCore.lua:22`; installed REV 36, `Kindred.lua:1`).
    `KR:SetStateConditionalValue(name, value)` (`Kindred.lua:746-751`): a
    boolean becomes "*" or ""; a string is a set of values separated by "/";
    it defers in combat. An entry reads it as `show="[name:value]"`
    (`OPie/Bundle/ExtraActions.lua`, `dupeab`).
- Not read: that `LFGTeleport` and `C_PartyInfo.LeaveParty` are allowed from
  an insecure macro in combat. Clicking a hidden Button is a client rule; the
  Probe fact `click-hidden-button` measures it. Not measured.

## Unit actions without ConsolePort: which slash commands cover what

- Source: read in `.wow-ui-source/Interface/AddOns/`:
  - `/invite` with an empty message invites the target
    (`Blizzard_ChatFrameBase/Mainline/SlashCommandsOverrides.lua:138-147`);
    `/trade` calls `InitiateTrade("target")`, `/inspect` calls
    `InspectUnit("target")`, `/follow` calls `FollowUnit(msg)`
    (`Blizzard_ChatFrameBase/Shared/SlashCommands.lua:~908-916`); `/duel` is
    registered as a secure slash command.
  - `/w` needs a name, and `C_ChatInfo.SendChatMessage` is marked
    `HasRestrictions=true` (`ChatInfoDocumentation.lua`), so a ring cannot
    whisper the target. `RunMacroText` is `HasRestrictions=true` too.
  - `InviteUnit`, `ConfirmInviteUnit`, `LeaveParty`, `InitiateTrade` and
    `FollowUnit` carry no `HasRestrictions` flag (only `SecretArguments`).
- Not read: which of these a macro may run in combat (the docs show no
  combat flag). Not measured.

## A Guild entry can follow `IsInGuild()`

- Source: read: `IsInGuild()` is documented
  (`Blizzard_APIDocumentationGenerated/PlayerScriptDocumentation.lua:1324`);
  `PLAYER_GUILD_UPDATE` is documented (`GuildInfoDocumentation.lua:652`).
  OPie's own guild panel uses `req=IsInGuild` (`Handlers.lua`).
- Not measured: that `PLAYER_GUILD_UPDATE` fires on join and leave in
  Forever.

## Icons: OPie takes a texture path or an atlas name; the client has the functions to check both

- Source: read: OPie shows a string icon as an atlas when it is not a file path
  and `C_Texture.GetAtlasInfo` knows it (`OPie/UI/RingView.lua:889`,
  `OPie/Libs/ActionBook/Rewire.lua:1317-1318`). `GetFileIDFromPath` and
  `C_Texture.GetAtlasInfo` are in Forever's function list
  (`.wow-resources/Resources/GlobalAPI.lua:5410`, `:4168`) and documented
  (`Blizzard_APIDocumentationGenerated/ClientDocumentation.lua:29`). OPie
  itself tests an unknown path with `GetFileIDFromPath(icon) == nil`.
- Not measured: what these two return for a path or atlas the client lacks
  (read from OPie's use, not from a run); a numeric file ID has no check here.

## Icons of the windows the Panels ring opens

- Source: read in `.wow-ui-source/Interface/AddOns/`:
  - Micro buttons take their art from `LoadMicroButtonTextures(self, name)`,
    which sets the atlas `UI-HUD-MicroMenu-<name>-Up`
    (`Blizzard_MicroMenu/Mainline/MainMenuBarMicroButtons.lua:32-38`): name
    `Collections` (`:1566`), `Legacy` (`:1052`), `Professions` (`:678`),
    `AdventureGuide` (`:1671`, the Knowledge ring's icon), `GuildCommunities` (`:1224`; `GuildCommunities-GuildColor` with a guild
    tabard, `:1417`). The `-Up` atlases are in `AtlasInfo.lua` in
    `.wow-resources` (`Legacy` as `-UP`).
  - The calendar button's texture is the atlas `ui-hud-minimap-calendar-button`
    (`Blizzard_Minimap/Camelot/GameTimeFrameTemplate.xml`, `GameTimeFrame.lua:6`).
  - The social window has no micro button in Forever's code; its own icon is
    `portraitIcon = Interface\FriendsFrame\Battlenet-Portrait`
    (`Blizzard_SocialUI/Mainline/SocialUI.xml:6`).
- Not measured: how each atlas looks in OPie's slice (size, the Up state is the
  button's normal art); the login icon check reports any the client lacks.

## OPie: how a gamepad uses a ring and its nested rings

- Source: read in the installed OPie (`_forever_/Interface/AddOns/OPie`, REV
  4.145; `OPieCore.lua` is not UTF-8, search it with `grep -a`):
  - `InteractionMode` 1 Quick (default), 2 Relaxed, 3 Mouse-less
    (`OPieCore.lua:25`, applied in `OR_SyncRingRE` `:940-985`). Quick: hold the
    ring key, releasing it uses the slice. Relaxed: the ring stays open after
    release; a pointer click uses or closes. Mouse-less: per-slice bindings
    (`SliceBindingString`).
  - Pressing the ring key again closes the ring (`ReOpenAction=2`, `:25`,
    `:409-412`).
  - Per-ring options live in `RingOptions["<ring>#<option>"]` (`:847-858`),
    set with `OPie:SetOption(option, value, ring)` (`:1631-1648`); the
    `SetRing` data carries only `offset`, `name`, `hotkey`, `internal`,
    `noOpportunisticCA`, `noPersistentCA`, `sortScope` (`:994-996`).
  - The stick selects a slice only with `PadSupportMode` `freelook` or
    `freelook1` (global, default `none`; `:38`, `:1042-1052`, `:1834-1868`).
    OPie does not read the D-pad itself.
  - A nested-ring slice runs the nested ring's current action; a nested ring
    is entered with `OpenNestedRingButton` (default `BUTTON3`) and rotated with
    `ScrollNestedRingUp/DownButton` (default mouse wheel), all global and any
    binding name (`:33-34`, `:345-353`, `:700-707`). With the slice property
    `rotationMode = "jump"` using the slice switches to the nested ring
    instead (`:589-602`).
- Not measured: any of this in game.

## `consolidateBuffs` does not exist in Forever, so Blizzard's "always collapsed" buff frame is unreachable

- Observed (Bo, in game, Forever 1.60.1 (71139), 2026-12-01): a menu entry
  that read the CVar printed that `consolidateBuffs` does not exist in this
  client (`C_CVar.GetCVar` returned nil).
- Read: the client's CVar list `.wow-resources/Resources/CVars.lua` has
  `collapseExpandBuffs` (`:557`) and no `consolidateBuffs`.
- Read: Forever's `Blizzard_BuffFrame/BuffFrame.lua` still reads it:
  `CVarCallbackRegistry:SetCVarCachable` (`:10`), `IsExpanded()` returning
  false while it is on (`:693`), `CollapseAndExpandButtonMixin:IsEnabled()`
  (`:1462`), `ConsolidatedBuffsMixin:IsEnabled()` (`:1609`).
- Read, so: with the CVar missing, that "always collapsed" path cannot be
  switched on; the buff frame starts expanded on every load
  (`self.isExpanded = true`, `:523`). Setting the CVar is no way to a
  collapsed buff frame in Forever.

## `/reload` loads a newly linked addon and changed textures

- Source: Bo's observation in the game, several times (December 2026): an
  addon folder linked with `./link.sh` after the client started loads on
  `/reload`, and a changed `.tga` shows after `/reload`. No client restart is
  needed.
- Not measured by a probe. Ask for a restart only with a measured reason.

## Gamepad configs per controller can be written by an addon

- Source: the gamepads probe (`src/Bo_Probe/Probes.lua`), run by Bo on
  2026-12-03, client 1.60.1.71139: `C_GamePad.SetConfig` with a
  `configID` of `vendorID`/`productID`, then `ApplyConfigs`, worked from addon
  code without a blocked action, stayed across `/reload`, and the device then
  reported the config's `name`. `DeleteConfig` plus `ApplyConfigs` restored
  the default. Raw buttons the config leaves out keep their default; sticks
  kept working with empty axis lists.
- Index conventions seen in the same run: `GetDeviceRawState().rawButtons`
  has Lua key = config `rawIndex` + 1 (`rawIndex` is 0-based);
  `GetDeviceMappedState().buttons` has Lua key = `ButtonIndexToBinding`
  index + 1 (that index is 0-based, order as in
  `Blizzard_SharedXML/SharedConstants.lua`).
- With CVar `GamePadSingleActiveID` = 0, `GetActiveDeviceID` returns the
  "Combined GamePad", which has no raw state; device IDs change between
  sessions, so a controller is identified by `vendorID`/`productID`.
