-- Smoke test for Bo_Reflex with stubbed WoW API: fishing boost and its
-- linger, combat highlight with the rule switched off, tracking restore
-- after death (not while a ghost), the move from Quartermaster, and
-- townsfolk tracking shared by all characters.
-- Usage: direnv exec . lua tools/reflex-smoke.lua   (prints ok, else fails)
local stubs=dofile("tools/stubs.lua")
local cvars={Sound_SFXVolume="0.5", findYourselfAnywhere="0"}
local dead = false
local fire, advance = stubs.frames(), stubs.clock().advance
C_CVar={GetCVar=function(c) return cvars[c] end, SetCVar=function(c,v) cvars[c]=v end}
local tracking={{name="Find Minerals",active=true},{name="Find Treasure",active=true},{name="Mailbox",active=true,subType=2}}
C_Minimap={GetNumTrackingTypes=function() return #tracking end, GetTrackingInfo=function(i) return tracking[i] end,
  SetTracking=function(i,v) tracking[i].active=v end}
local guid="Player-1"
function UnitGUID() return guid end; function UnitIsDeadOrGhost() return dead end
BoQuartermasterDB={tracking={["Player-1"]={["Find Minerals"]=true,name="Paula"}}}
local settings=stubs.settings()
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
print("ok")
