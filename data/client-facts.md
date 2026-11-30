# Client facts (measured)

Written by `tools/client-facts.lua` from what Bo_Probe measured in the game
(`src/Bo_Probe/ClientFacts.lua`); do not edit by hand. Facts that are read or
remembered, not measured, are in [client-facts-read.md](client-facts-read.md).
Look here before claiming how the client behaves.

## icon-file-4644002

Does the client have icon file 4644002 (C_Texture.GetFilenameFromFileDataID answers with a name)?

- Stage: login
- Source: measured
- Answer: `filename=FileData ID 4644002; has=true`
- Measured: 2026-11-30, client 1.60.1 (71139) 16001
- Blocked events: none

## freelook-api

Do SetGamePadFreeLook, IsGamePadFreelookEnabled and IsGamePadCursorControlEnabled exist, and what do the getters say now?

- Stage: login
- Source: measured
- Answer: `IsGamePadCursorControlEnabled=true; IsGamePadFreelookEnabled=true; SetGamePadFreeLook=true; cursorControlNow=false; freelookNow=false`
- Measured: 2026-11-30, client 1.60.1 (71139) 16001
- Blocked events: none

## cvar-gamepad-cursor

What are GamePadCursorAutoDisableSticks, GamePadCursorAutoEnable and GamePadCursorCentering set to?

- Stage: login
- Source: measured
- Answer: `GamePadCursorAutoDisableSticks=2; GamePadCursorAutoEnable=0; GamePadCursorCentering=0`
- Measured: 2026-11-30, client 1.60.1 (71139) 16001
- Blocked events: none

## blizzard-navigation

Which parts of Blizzard's gamepad navigation (SmartNavigation, GamepadMode) exist in this client?

- Stage: login
- Source: measured
- Answer: `FrameControlsManager functions=AddToFrameGroup ClearAllJumpHints ClearFromAllFrameGroups DisableCustomNavigation DisableDismissOnUnfocus DisableFrameFocusPagingWhenFocused DisableReturnToPlayerControl DismissOnUnfocus FocusFirstFrameShown FocusFrame FocusNextFrame FocusPreviousFrame FrameHidden FrameShown GetActiveFrame GetShownFrameCount GetSuspendedButton GetSuspendedFrame HandlePopupHide HandlePopupShown HideActiveFrames Init IsFrameSuspended IsSuspendedFrame OnGlobalRegionMouseDown ReenableFrameDeactivation ReenableFrameFocusPagingWhenFocused ReenableGamepadAutoFocus RefreshFocus RefreshGamepadCursorHovering RefreshJumpHints RegisterForTransitions ResetVars ReturnToPlayerControl SetFallThroughCatcherActive SetUIFocusState SkipFrameDeactivation SkipGamepadAutoFocus SuspendFrame SuspendFrameWithFooter ToggleFrameControls ToggleUIFocus UninitializeGamepad UnsuspendAllFrames UnsuspendFrame UseCustomNavigation; GamepadMode.FrameControlsManager=table; GamepadMode=true; SmartNavigation.GetPanelInfo=true; SmartNavigation.SetTargetButtonForFrame=true; SmartNavigation=true`
- Measured: 2026-11-30, client 1.60.1 (71139) 16001
- Blocked events: none

## own-frame-in-combat

Does a plain, unprotected frame of the addon accept Show, Hide, SetPoint and SetSize in combat?

- Stage: combat
- Source: measured
- Answer: `Hide.IsShown=false; Hide.blocked=0; Hide.lockdown=false; Hide=ok; SetPoint.blocked=0; SetPoint.lockdown=false; SetPoint=ok; SetSize.blocked=0; SetSize.lockdown=false; SetSize=ok; Show.IsShown=true; Show.blocked=0; Show.lockdown=false; Show=ok; inCombat=false`
- Measured: 2026-11-30, client 1.60.1 (71139) 16001
- Blocked events: none

## secure-button-in-combat

What happens to a hidden SecureActionButtonTemplate button on Show, Hide, SetPoint and SetAttribute in combat, and when a second one is created?

- Stage: combat
- Source: measured
- Answer: `CreateSecondButton.blocked=0; CreateSecondButton.lockdown=false; CreateSecondButton=ok; Hide.IsShown=false; Hide.blocked=0; Hide.lockdown=false; Hide=ok; SetAttribute.blocked=0; SetAttribute.lockdown=false; SetAttribute=ok; SetPoint.blocked=0; SetPoint.lockdown=false; SetPoint=ok; Show.IsShown=true; Show.blocked=0; Show.lockdown=false; Show=ok; inCombat=false`
- Measured: 2026-11-30, client 1.60.1 (71139) 16001
- Blocked events: none

## gamepad-press-seen

Which button name does the first gamepad press bring, and is the listener still propagating?

- Stage: press
- Source: measured
- Answer (out-of-combat): `button=PADDUP; inCombat=false; propagate=true`
- Measured (out-of-combat): 2026-11-30, client 1.60.1 (71139) 16001
- Blocked events (out-of-combat): none
- Source: measured
- Answer (in-combat): `button=PADRSHOULDER; inCombat=true; propagate=true`
- Measured (in-combat): 2026-11-30, client 1.60.1 (71139) 16001
- Blocked events (in-combat): none

## freelook-on-press

What do IsGamePadFreelookEnabled answer before, right after and 0.2 s after SetGamePadFreeLook(true), out of combat?

- Stage: press
- Source: measured
- Answer (out-of-combat): `before=true; skipped=freelook was already on (mouse cursor not shown)`
- Measured (out-of-combat): 2026-11-30, client 1.60.1 (71139) 16001
- Blocked events (out-of-combat): none
