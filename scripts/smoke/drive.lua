-- Plays a champion through a short scripted fight against mock_isaac.lua (see scripts/smoke_test.py).
local champ = DRIVE_CHAMP
local K = Keyboard
local function copy(t) local o = {}; for k, v in pairs(t) do o[k] = v end return o end

local function frame(n)
    for _ = 1, n or 1 do
        MOCK.prevKeys = copy(MOCK.keys)
        MOCK.frame = MOCK.frame + 1
        MOCK.fire(ModCallbacks.MC_POST_UPDATE)
        MOCK.fire(ModCallbacks.MC_POST_PEFFECT_UPDATE, PLAYER)
        -- movement from the mod's steering (MC_INPUT_ACTION), like Isaac's player physics
        local v = {}
        for a = 0, 3 do
            v[a] = 0
            for _, cb in ipairs(MOCK.callbacks[ModCallbacks.MC_INPUT_ACTION] or {}) do
                local r = cb.fn(cb.mod, PLAYER, InputHook.GET_ACTION_VALUE, a)
                if type(r) == "number" then v[a] = r end
            end
        end
        local dir = Vector(v[1] - v[0], v[3] - v[2])
        if dir:Length() > 0.01 then PLAYER.Velocity = dir * (PLAYER.MoveSpeed * 4.5) end
        PLAYER.Position = PLAYER.Position + PLAYER.Velocity
        PLAYER.Position = Vector(math.max(70, math.min(610, PLAYER.Position.X)), math.max(150, math.min(410, PLAYER.Position.Y)))
        for _, e in ipairs(Isaac.GetRoomEntities()) do
            if e.Velocity and not e.isPlayer then e.Position = e.Position + e.Velocity end
        end
        local deaths = MOCK.deaths
        MOCK.deaths = {}
        for _, npc in ipairs(deaths) do MOCK.fire(ModCallbacks.MC_POST_NPC_DEATH, npc); npc.removed = true end
        for _ = 1, 2 do
            MOCK.render = MOCK.render + 1
            MOCK.fire(ModCallbacks.MC_POST_PLAYER_RENDER, PLAYER, Vector(0, 0))
            MOCK.fire(ModCallbacks.MC_POST_RENDER)
        end
    end
end

local enemies = {}
local function spawnWave()
    enemies = {
        MOCK.spawnEnemy(Vector(420, 280), 60),
        MOCK.spawnEnemy(Vector(460, 240), 60),
        MOCK.spawnEnemy(Vector(380, 330), 60, false, true),
        MOCK.spawnEnemy(Vector(500, 300), 400, true),
    }
end
local function target()
    for _, e in ipairs(enemies) do if not e.dead then return e end end
    spawnWave()
    return enemies[1]
end
local function tap(key, frames)
    MOCK.keys[key] = true; frame(frames or 2); MOCK.keys[key] = false; frame(1)
end

-- start the run
MOCK.label = "start"
MOCK.fire(ModCallbacks.MC_POST_NEW_ROOM)
MOCK.fire(ModCallbacks.MC_POST_GAME_STARTED, false)
frame(30)
MOCK.fire(ModCallbacks.MC_EXECUTE_CMD, "aatroxxp", "200000")   -- level 18
frame(2)
for i, id in ipairs(DRIVE_LEAGUE or {}) do LI.state.inv[i] = { id = id, cd = 0, stacks = 1 } end   -- --league: League items
LI.changed = true
-- spend the points: Ctrl + key, basics 5 times, R 3 times
MOCK.keys[K.KEY_LEFT_CONTROL] = true
for _, k in ipairs({ "Q", "W", "E", "R" }) do
    for _ = 1, (k == "R" and 3 or 5) do tap(K["KEY_" .. k], 1) end
end
MOCK.keys[K.KEY_LEFT_CONTROL] = false
frame(2)
spawnWave()

local hold = DRIVE_HOLD or {}       -- per key: frames to hold (charged spells)
local recast = DRIVE_RECAST or {}   -- per key: extra presses after the first (multi-cast spells)
local seq = DRIVE_SEQ or { "Q", "W", "E", "R" }   -- per kit: another key order (forced tests)
for round = 1, 3 do
    for _, k in ipairs(seq) do
        local t = target()
        PLAYER.Position = t.Position + Vector(-50, 0)   -- in reach, so melee kits and self-centred spells land too
        MOCK.mousePos = t.Position
        MOCK.label = k
        tap(K["KEY_" .. k], hold[k] or 3)
        frame(20)
        for _ = 1, (recast[k] or 0) do
            MOCK.mousePos = target().Position
            tap(K["KEY_" .. k], hold[k] or 3)
            frame(20)
        end
        frame(60)
    end
    -- basic attacks: right-click the target
    MOCK.label = "auto"
    local t = target()
    MOCK.mousePos = t.Position
    MOCK.mouse[2] = true; frame(2); MOCK.mouse[2] = false
    frame(150)
    for i = 1, DRIVE_LEAGUE and 6 or 0 do MOCK.label = "item"; MOCK.mousePos = target().Position; tap(K["KEY_" .. i], 1); frame(10) end
    -- walk somewhere
    MOCK.label = "move"
    MOCK.mousePos = Vector(200, 200)
    MOCK.mouse[2] = true; frame(2); MOCK.mouse[2] = false
    frame(40)
    MOCK.fire(ModCallbacks.MC_POST_NEW_ROOM)   -- a new room mid-kit
    frame(5)
end
-- take hits until dead, then a revive
MOCK.label = "hurt"
for _ = 1, 40 do PLAYER:TakeDamage(1, 0, EntityRef(enemies[1]), 30); frame(3) end
frame(120)
