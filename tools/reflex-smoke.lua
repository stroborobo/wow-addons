-- Smoke test for Bo_Reflex with stubbed WoW API: fishing boost and its
-- linger, combat highlight with the rule switched off, tracking restore
-- after death (not while a ghost), the move from Quartermaster, and
-- townsfolk tracking shared by all characters.
-- Usage: direnv exec . lua tools/reflex-smoke.lua   (prints ok, else fails)
local stubs=dofile("tools/stubs.lua")
local cvars={Sound_SFXVolume="0.5", findYourselfAnywhere="0"}
local dead = false
local resting = false
function IsResting() return resting end
local fire, advance = stubs.frames(), stubs.clock().advance
C_CVar={GetCVar=function(c) return cvars[c] end, SetCVar=function(c,v) cvars[c]=v end}
local tracking={{name="Find Minerals",active=true},{name="Find Treasure",active=true},{name="Mailbox",active=true,subType=2}}
C_Minimap={GetNumTrackingTypes=function() return #tracking end, GetTrackingInfo=function(i) return tracking[i] end,
  SetTracking=function(i,v) tracking[i].active=v end}
local guid="Player-1"
function UnitGUID() return guid end; function UnitIsDeadOrGhost() return dead end
BoQuartermasterDB={tracking={["Player-1"]={["Find Minerals"]=true,name="Player"}}}
function UnitName() return "Player" end; function GetRealmName() return "Realm" end
local settings=stubs.settings()
for _,f in ipairs{"Core.lua","Settings.lua","Store.lua"} do assert(loadfile("src/Bo_Core/"..f))("Bo_Core",{}) end
local ns={}
for _,f in ipairs{"Situations","Actions","Tracking","Rules"} do assert(loadfile("src/Bo_Reflex/"..f..".lua"))("Bo_Reflex",ns) end
fire("ADDON_LOADED","Bo_Reflex")
fire("MINIMAP_UPDATE_TRACKING") advance(3) assert(BoQuartermasterDB.tracking["Player-1"]==nil and BoReflexDB.tracking["Player-1"]["Find Treasure"] and BoReflexDB.tracking["Player-1"].name==nil)
fire("UNIT_SPELLCAST_CHANNEL_START","player","x",7620) assert(cvars.Sound_SFXVolume=="1")
fire("UNIT_SPELLCAST_CHANNEL_STOP","player","x",7620) advance(1) fire("UNIT_SPELLCAST_CHANNEL_START","player","x",7620)
advance(5) assert(cvars.Sound_SFXVolume=="1","recast keeps boost")
fire("UNIT_SPELLCAST_CHANNEL_STOP","player","x",7620) advance(2) assert(cvars.Sound_SFXVolume=="0.5")
fire("PLAYER_REGEN_DISABLED") assert(cvars.findYourselfAnywhere=="1")
local s=settings.BoReflex_combatHighlight; s.set(false); s.cb(nil,false) assert(cvars.findYourselfAnywhere=="0")
fire("PLAYER_REGEN_ENABLED") fire("PLAYER_REGEN_DISABLED") assert(cvars.findYourselfAnywhere=="0","disabled rule")
fire("PLAYER_REGEN_ENABLED")
dead=true fire("PLAYER_DEAD") tracking[1].active=false tracking[2].active=false fire("MINIMAP_UPDATE_TRACKING")
fire("PLAYER_ALIVE") advance(10) assert(not tracking[1].active,"ghost: no restore")
dead=false fire("PLAYER_UNGHOST") advance(10) assert(tracking[1].active and tracking[2].active,"restored both")
assert(BoReflexDB.townsfolk.Mailbox==true and BoReflexDB.tracking["Player-1"].Mailbox==nil,"townsfolk kept for the account")
guid="Player-2" tracking[3].active=false fire("PLAYER_ENTERING_WORLD",true,false) assert(tracking[3].active,"townsfolk on at login of another character")
tracking[3].active=false fire("MINIMAP_UPDATE_TRACKING") advance(3) assert(BoReflexDB.townsfolk.Mailbox==false,"off follows too")
local sh=settings.BoReflex_sharedTownsfolk; sh.set(false) tracking[3].active=true fire("PLAYER_ENTERING_WORLD",false,true) assert(tracking[3].active,"sharing off: left alone")
-- a death while the restore runs stops it: nothing is switched on for the dead
sh.set(true) guid="Player-1" dead=false tracking[1].active=true tracking[2].active=true fire("MINIMAP_UPDATE_TRACKING") advance(3)
dead=true fire("PLAYER_DEAD") tracking[1].active=false tracking[2].active=false
dead=false fire("PLAYER_UNGHOST") advance(2) assert(tracking[1].active and not tracking[2].active,"first step of the restore")
dead=true fire("PLAYER_DEAD") tracking[1].active=false fire("MINIMAP_UPDATE_TRACKING") advance(30)
assert(not tracking[1].active and not tracking[2].active,"died again: restore stopped")
assert(BoReflexDB.tracking["Player-1"]["Find Minerals"] and BoReflexDB.tracking["Player-1"]["Find Treasure"],"still remembered")
-- died just after the last step: the pending end of the restore must not let remembering start
dead=false fire("PLAYER_UNGHOST") advance(5.2) assert(tracking[1].active and tracking[2].active)
dead=true fire("PLAYER_DEAD") tracking[1].active=false tracking[2].active=false advance(2)
dead=false fire("PLAYER_UNGHOST") fire("MINIMAP_UPDATE_TRACKING") advance(10)
assert(tracking[1].active and tracking[2].active,"half-restored tracking was not remembered as off")
-- a /reload as a ghost brings no PLAYER_DEAD: entering the world starts the situation
dead=true tracking[1].active=false tracking[2].active=false fire("PLAYER_ENTERING_WORLD",false,true)
dead=false fire("PLAYER_UNGHOST") advance(10) assert(tracking[1].active and tracking[2].active,"restored after a reload as a ghost")
-- pet sounds quiet while resting: muted while IsResting(), unmuted after, muted again on a
-- target change while it lasts (other addons unmute), and nothing left muted by a /reload
local muted = {}
function MuteSoundFile(id) muted[id] = true end
function UnmuteSoundFile(id) muted[id] = nil end
resting = true fire("PLAYER_UPDATE_RESTING") assert(muted[562388] and muted[564211] and muted[564217],"resting: all three muted")
muted = {} fire("PLAYER_TARGET_CHANGED") assert(muted[562388],"re-applied on a target change while resting")
resting = false fire("PLAYER_UPDATE_RESTING") assert(muted[562388]==nil and muted[564211]==nil and muted[564217]==nil,"resting over: all unmuted")
fire("PLAYER_TARGET_CHANGED") assert(muted[562388]==nil,"no re-apply once resting is over")
assert(BoReflexDB.muted.petSoundsResting==nil,"nothing kept after the end")
-- a login or /reload inside the rest area: entering the world starts the situation
resting = true fire("PLAYER_ENTERING_WORLD",false,true) assert(muted[562388],"entering the world while resting: muted")
local ps=settings.BoReflex_petSoundsResting; ps.set(false) ps.cb(nil,false) assert(muted[562388]==nil,"switched off: unmuted at once")
fire("PLAYER_UPDATE_RESTING") ps.set(true) ps.cb(nil,true) assert(muted[562388],"switched on while resting: muted at once")
-- a /reload while muted: the leftover is unmuted at the next load (a situation that still holds mutes again)
BoReflexDB.muted={petSoundsResting={562388}} muted={[562388]=true}
ns.restoreLeftovers() assert(muted[562388]==nil and next(BoReflexDB.muted)==nil,"muted leftovers given back")
resting = false
-- cvars left changed by a disconnect come back at the next load
BoReflexDB.saved={combatHighlight={findYourselfAnywhere="0"}} cvars.findYourselfAnywhere="1"
ns.restoreLeftovers() assert(cvars.findYourselfAnywhere=="0" and next(BoReflexDB.saved)==nil,"leftovers restored")
print("ok")
