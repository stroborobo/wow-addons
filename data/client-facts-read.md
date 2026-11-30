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
