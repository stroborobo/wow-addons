# Client facts (read, not measured)

Facts about the client (Forever, interface 16001) that an agent read in
Blizzard's sources or the generated lists, or remembers, and nobody measured
in the game. Written by hand; `tools/client-facts.lua` leaves this file alone.
Measured facts are in [client-facts.md](client-facts.md). Look in both before
claiming how the client behaves or asking the player to test it. A new
assumption worth keeping becomes an entry: the claim, where it was read, and
(for a claim from memory) that it is unverified.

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
