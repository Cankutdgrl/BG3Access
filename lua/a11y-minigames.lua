-- The game's small games inside the world (docs/world-navigation.md, "Minigames"): which one
-- waits for the player or runs, how it is played, and the sounds that stand for what a sighted
-- player sees of it. A sighted player is shown the course and what moves on it; the game itself
-- explains little, and a game accepted and not begun says nothing at all.
--
-- One table, M.games, and one entry per game; nothing outside it knows a game by name:
--   level            the level it is played on
--   state(ask)       server: nil, or {phase="wait"|"run", player=uuid of who plays, ...}, read from
--                    the story's own flags. ask.flag(flag[, character]), ask.players().
--   at(state,host)   client: where it is played, or nil when that is not loaded
--   lines(state,say) client: the sentences of the explanation, in order (say: see explain)
--   short(T,F,key)   client: one sentence for a game that waits again, once it was explained
--   sounds(state,host) client, while it runs: a list of {id=,sound=,at=point,every=seconds}
-- The server half is loaded by BootstrapServer and answers with the sight snapshot
-- (a11y-world-server); the client half is M.new, driven by a11y-world and a11y-world-audio.
local M={}
local NULL="NULL_00000000-0000-0000-0000-000000000000"
local function soft(fn) local ok,value=pcall(fn); if ok then return value end end

-- The goblin camp's chicken chase (Act1_GOB_ChickenChase, GOB_ChickenChase_Ball.ann): a bird, or
-- the owlbear cub that took its place, has to be driven through the trigger between two posts
-- (S_GOB_ChickenChase_FootballGatesBox) within 60 s. Accepted, it waits until the one who
-- accepted stands beside the runner with nobody else of the party on the course. The runner flees
-- about 3 m straight away from whoever of the party comes within 3 m, and then stands.
local CUB,BIRD="c66b2865-6613-4372-b97a-e330c1d75d09","d17d3d8e-cf4a-48cd-a5ab-de0083110785"
local POSTS={-140.46,12.07,438.63}
local chase={id="chickenChase",level="WLD_Main_A"}
-- The story's flags: GOB_ChickenChase_State_PlayingChase, _BallOnField, _GameInProgress (on the one
-- who plays), _IllegalPlayer (someone else of the party is on the course), _OwlbearReplacedChicken.
local PLAYING="34de58e6-ca4a-d171-c1ac-32821bb036ed"
local ON_FIELD="afefbe32-abfc-4bd0-b0f7-d11206a2c7cc"
local CONTESTANT="ccbbaaf5-1f56-f106-42f9-d5b415e1abf9"
local SOMEONE_ELSE="10cce241-f9f4-378d-5374-565f66194b95"
local CUB_PLAYS="aabd6c48-57e4-12bb-8123-912f747f1f07"
function chase.state(ask)
    if not ask.flag(PLAYING) then return nil end
    local player
    for _,id in ipairs(ask.players()) do if ask.flag(CONTESTANT,id) then player=id; break end end
    if not player then return nil end
    return {phase=ask.flag(ON_FIELD) and "run" or "wait",player=player,
        runner=ask.flag(CUB_PLAYS) and CUB or BIRD,blocked=ask.flag(SOMEONE_ELSE) or nil}
end
function chase.at(state,host) return host.positionOf(state.runner) end
function chase.lines(state,say)
    local T,F,key=say.T,say.F,say.key
    local out={}
    local function add(text) if text then out[#out+1]=text end end
    local waits=state.phase=="wait"
    if waits then add(T("MinigameChaseWaits","A game is waiting for you to begin it: the chicken chase")) end
    add(state.runner==CUB and T("MinigameChaseGoalCub","Drive the owlbear cub between the two posts within 60 seconds")
        or T("MinigameChaseGoalBird","Drive the chicken between the two posts within 60 seconds"))
    if waits then
        if say.other then add(F("MinigameOnlyPlayer","Only %s can play it",say.other)) end
        if state.blocked then add(T("MinigameChaseBlocked","It cannot begin now: someone else of your party is on the course")) end
        add(say.pad and T("MinigameChaseAlonePad","You have to play alone. Split your character off: left trigger for the party line, then Y on the character. Leave the others well away from the course")
            or T("MinigameChaseAlone","You have to play alone. Ungroup your character with the game's group key, G unless you changed it, and leave the others well away from the course"))
        add(state.runner==CUB and T("MinigameChaseBeginCub","Then walk up to the owlbear cub, on its northeast side. The game begins there")
            or T("MinigameChaseBeginBird","Then walk to the south of the goblin who runs the game. The game begins there"))
    end
    add(T("MinigameChaseSounds","While it runs, the animal ticks quickly and the gap between the posts sounds slowly"))
    add(T("MinigameChasePush","Come close and the animal runs a few steps straight away from you, then stops. Come from the side away from the posts, and follow at once"))
    if say.pad then
        add(T("MinigameChaseTipPad","Tip: steer with the left stick so that the animal stays between you and the posts"))
    else
        local home=key("reviewToCursor")
        add(state.runner==CUB and F("MinigameChaseTipCub","Tip: %s puts the cursor on the owlbear cub. Then move your character to its side away from the posts",home)
            or F("MinigameChaseTipBird","Tip: %s puts the cursor on the chicken. Then move your character to its side away from the posts",home))
    end
    return out
end
function chase.short(T,F,key)
    return F("MinigameChaseWaitsAgain","The chicken chase is waiting for you to begin it. %s explains it",key("minigameHelp"))
end
function chase.sounds(state,host)
    return {{id="runner",sound="units-neutral",at=host.positionOf(state.runner),every=0.4},
        {id="goal",sound="buff-zone",at=POSTS,every=1.6}}
end

M.games={chase}
local function gameOf(id) for _,game in ipairs(M.games) do if game.id==id then return game end end end

-- Server: the game on this level that waits or runs, for the party; nil when there is none.
function M.serverState(level)
    local ask={}
    function ask.flag(flag,character)
        return soft(function() return Osi.GetFlag(flag,character or NULL)==1 end)==true
    end
    function ask.players()
        local out={}
        for _,row in ipairs(soft(function() return Osi.DB_Players:Get(nil) end) or {}) do
            if type(row[1])=="string" then out[#out+1]=#row[1]>36 and row[1]:sub(-36) or row[1] end
        end
        return out
    end
    for _,game in ipairs(M.games) do
        local state=game.level==level and soft(function() return game.state(ask) end)
        if state then state.id=game.id; return state end
    end
end

-- How near the course a waiting game is told by itself; the key tells it anywhere on the level.
local NEAR=60
-- host: minigame() gives the server's state, false when there is none and nil while unknown;
-- positionOf(uuid), nameOf(uuid), translate, format, speak.
function M.new(host)
    local g={current=nil,explained={},told=nil}
    local function T(key,fallback) return host.translate(key,fallback) end
    local function F(key,fallback,...) return host.format(key,fallback,...) end
    -- actor: the character the player controls. key(id, ...): the keys or buttons bound to actions.
    local function text(state,actor,key)
        local say={T=T,F=F,key=key,pad=actor.keyboard==false,
            other=state.player~=actor.id and host.nameOf(state.player) or nil}
        return table.concat(gameOf(state.id).lines(state,say),". ")
    end
    -- Each tick with a character in the world. A game that waits is explained once by itself:
    -- when it was just accepted, and after a save is loaded in which it still waits. Later ones
    -- of the same game, a new try, get one sentence.
    function g.tick(actor,key)
        local state=host.minigame()
        -- Not known (a load, a level change): nothing sounds on, but what was told stays told.
        if state==nil then g.current=nil; return end
        if not state or not gameOf(state.id) then g.current,g.told=nil,nil; return end
        g.current=state
        if state.phase~="wait" then g.told=nil; return end
        if g.told==state.id or actor.combat then return end
        local at=gameOf(state.id).at(state,host)
        if not at or math.sqrt((at[1]-actor.position[1])^2+(at[3]-actor.position[3])^2)>NEAR then return end
        g.told=state.id
        if g.explained[state.id] then host.speak(gameOf(state.id).short(T,F,key),false); return end
        g.explained[state.id]=true
        host.speak(text(state,actor,key)..". "..F("MinigameAgain","%s says this again",key("minigameHelp")),false)
    end
    -- The key: how the game that waits or runs is played, said again.
    function g.explain(actor,key)
        if not g.current then host.speak(T("MinigameNone","No minigame is waiting or running here"),true); return end
        g.explained[g.current.id]=true
        host.speak(text(g.current,actor,key),true)
    end
    -- What sounds now, nil unless a game runs.
    function g.sounds()
        local state=g.current
        if not state or state.phase~="run" then return nil end
        return gameOf(state.id).sounds(state,host)
    end
    function g.stop() g.current,g.told=nil,nil end
    return g
end
return M
