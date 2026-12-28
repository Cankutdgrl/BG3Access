local root=assert(arg[1]); local function module(name) return assert(loadfile(root.."/lua/"..name..".lua"))() end
local M=module("a11y-minigames")
local checks=0
local function check(ok,message) checks=checks+1; assert(ok,message) end
local ME,GALE="2032b5e9-0aca-d250-8487-f913a2a4b524","ad9af97d-75da-406a-ae13-7071c563f604"
local PLAYING,FIELD,CUB_PLAYS,CONTESTANT,ILLEGAL="34de58e6-ca4a-d171-c1ac-32821bb036ed","afefbe32-abfc-4bd0-b0f7-d11206a2c7cc",
    "aabd6c48-57e4-12bb-8123-912f747f1f07","ccbbaaf5-1f56-f106-42f9-d5b415e1abf9","10cce241-f9f4-378d-5374-565f66194b95"
-- The server half: Osi answers 1 or 0, DB_Players gives names with the uuid at the end, both as
-- read in the running game (2026-12-27).
local flags={}
Osi={GetFlag=function(flag,who) return flags[flag..(who:sub(1,4)=="NULL" and "" or who)] and 1 or 0 end,
    DB_Players={Get=function() return {{"S_Player_Gale_"..GALE},{"Elves_Female_Drow_Seldarine_Player_"..ME}} end}}
check(M.serverState("WLD_Main_A")==nil,"no game accepted, none told")
flags[PLAYING]=true; flags[CONTESTANT..ME]=true; flags[CUB_PLAYS]=true
local wait=M.serverState("WLD_Main_A")
check(wait.id=="chickenChase" and wait.phase=="wait" and wait.player==ME and not wait.blocked,"accepted and not begun: it waits for the one who accepted")
check(M.serverState("CTY_Main_A")==nil,"on another level it is not told")
check(M.serverState(nil)==nil,"nor while the level is unknown")
flags[ILLEGAL]=true; check(M.serverState("WLD_Main_A").blocked,"someone else on the course holds it up"); flags[ILLEGAL]=nil
local cub=wait.runner
flags[CUB_PLAYS]=nil; check(M.serverState("WLD_Main_A").runner~=cub,"before the cub came, the bird runs"); flags[CUB_PLAYS]=true
flags[FIELD]=true; local run=M.serverState("WLD_Main_A"); check(run.phase=="run","the animal on the field: it runs")
Osi.GetFlag=function() error("no story") end
check(M.serverState("WLD_Main_A")==nil,"a story that cannot be asked tells no game")

-- The client half.
local state,spoken,cubAt=nil,{},{-125,11.5,441.8}
local host={minigame=function() return state end,positionOf=function(id) if id==cub then return cubAt end end,
    nameOf=function(id) return id==ME and "Lenar" or "Gale" end,
    translate=function(_,fallback) return fallback end,format=function(_,fallback,...) return string.format(fallback,...) end,
    speak=function(text) spoken[#spoken+1]=text end}
local function key(...) return table.concat({...},"/") end
local function last() return spoken[#spoken] or "" end
local function has(text) return last():find(text,1,true)~=nil end
local me={id=ME,position={-120,10,435},keyboard=true}
local g=M.new(host)
g.tick(me,key); check(#spoken==0,"nothing is said while the server has not answered")
g.explain(me,key); check(has("No minigame"),"the key says when there is none: "..last())
spoken={}; state=false; g.tick(me,key); check(#spoken==0,"no game, nothing said")
state=wait
g.tick({id=ME,position={100,10,100},keyboard=true},key); check(#spoken==0,"far from the course a waiting game is not told by itself")
g.explain({id=ME,position={100,10,100},keyboard=true},key); check(has("waiting for you"),"but the key tells it there")
spoken={}; g=M.new(host)
for _=1,5 do g.tick(me,key) end
check(#spoken==1 and has("Ungroup") and has("owlbear cub") and has("reviewToCursor") and has("minigameHelp"),"a waiting game is explained once, with its keys: "..last())
check(has("cursor on the owlbear cub") and not has("stepForward"),"the tip names the key to the cub and no step keys")
check(not has("Only ") and not has("cannot begin"),"nothing about others while nothing is wrong")
state=nil; g.tick(me,key); state=wait; g.tick(me,key)
check(#spoken==1,"a gap in the server's answers tells nothing again")
g.tick({id=ME,position=me.position,keyboard=true,combat=true},key); check(#spoken==1,"nor a fight")
check(g.sounds()==nil,"a waiting game has no sounds")
state=run; g.tick(me,key)
local sounds=g.sounds()
check(#sounds==2 and sounds[1].at==cubAt and sounds[1].every<sounds[2].every,"running: the animal, faster than the posts")
check(#spoken==1,"the start itself says nothing over the game")
g.explain(me,key); check(has("Come close") and not has("Ungroup") and not has("walk up"),"explained while it runs: only what matters now")
state=nil; g.tick(me,key); check(g.sounds()==nil,"the server's answers stop: so do the sounds"); state=run; g.tick(me,key)
cubAt=nil; check(g.sounds()[1].at==nil and g.sounds()[2].at~=nil,"an animal not loaded leaves the posts"); cubAt={-125,11.5,441.8}
state=false; g.tick(me,key); check(g.sounds()==nil and g.current==nil,"the end ends the sounds")
spoken={}; state=wait; g.tick(me,key); g.tick(me,key)
check(#spoken==1 and #last()<120 and has("minigameHelp"),"a new try gets one sentence: "..last())
g.explain({id=GALE,position=me.position,keyboard=true},key); check(has("Only Lenar"),"another character in hand: who can play")
state={id="chickenChase",phase="wait",player=ME,runner=cub,blocked=true}; g.tick(me,key)
g.explain(me,key); check(has("cannot begin now"),"what holds up the start is said")
g.explain({id=ME,position=me.position,keyboard=false},key)
check(has("left trigger") and has("left stick") and not has("Ungroup"),"on the pad the pad's buttons are named")
state={id="unknown",phase="wait",player=ME}; g.tick(me,key); check(g.current==nil,"a game this side does not know is left alone")
g.stop(); check(g.sounds()==nil,"stopping ends it")
print("Minigames: "..checks.." checks passed")
