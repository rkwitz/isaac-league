-- What ends a League channel and what doesn't (scripts/channel_test.py; T.channel's hold in mod/main.lua).
local RIGHT, key = 2, CHANNEL_KEY
local out = {}
local function check(name, ok, note) out[#out + 1] = { name = name, ok = ok and true or false, note = note or "" } end
-- the mod's own state table, found through the callbacks' upvalues
local A
do
    local seen = {}
    local function look(f, depth)
        if A or seen[f] or depth > 6 then return end
        seen[f] = true
        for i = 1, 255 do
            local n, v = debug.getupvalue(f, i)
            if not n then break end
            if type(v) == "table" and rawget(v, "rank") and rawget(v, "K") then A = v; return end
            if type(v) == "function" then look(v, depth + 1) end
        end
    end
    FIND = function() for _, cb in ipairs(MOCK.callbacks[ModCallbacks.MC_POST_PEFFECT_UPDATE]) do look(cb.fn, 0) end end
end
local function frame(n, each)
    for _ = 1, n or 1 do
        MOCK.prevKeys = {}
        MOCK.frame = MOCK.frame + 1
        MOCK.fire(ModCallbacks.MC_POST_UPDATE)
        MOCK.fire(ModCallbacks.MC_POST_PEFFECT_UPDATE, PLAYER)
        local v = {}
        for a = 0, 3 do
            v[a] = 0
            for _, cb in ipairs(MOCK.callbacks[ModCallbacks.MC_INPUT_ACTION] or {}) do
                local r = cb.fn(cb.mod, PLAYER, InputHook.GET_ACTION_VALUE, a)
                if type(r) == "number" then v[a] = r end
            end
        end
        PLAYER.Velocity = Vector(v[1] - v[0], v[3] - v[2]) * (PLAYER.MoveSpeed * 4.5)
        PLAYER.Position = PLAYER.Position + PLAYER.Velocity
        if each then each() end
    end
end
local function tap(k, n) MOCK.keys[k] = true; frame(n or 2); MOCK.keys[k] = false; frame(1) end
local function channel() return A.K.channel end

MOCK.fire(ModCallbacks.MC_POST_NEW_ROOM)
MOCK.fire(ModCallbacks.MC_POST_GAME_STARTED, false)
frame(30)
MOCK.fire(ModCallbacks.MC_EXECUTE_CMD, "aatroxxp", "200000")
frame(2)
MOCK.keys[Keyboard.KEY_LEFT_CONTROL] = true
for _, k in ipairs({ "Q", "W", "E", "R" }) do for _ = 1, (k == "R" and 3 or 5) do tap(Keyboard["KEY_" .. k], 1) end end
MOCK.keys[Keyboard.KEY_LEFT_CONTROL] = false
frame(2)
FIND()

local foe
-- a fresh room, one tough enemy in reach that he is already attacking by himself, then the channel
local function start(heldRight)
    for _, e in ipairs(Isaac.GetRoomEntities()) do if e.enemy then e.dead = true; e.removed = true end end
    MOCK.fire(ModCallbacks.MC_POST_NEW_ROOM)
    A.K.channel, A.K.cast = nil, nil
    PLAYER.Position, PLAYER.Velocity = Vector(200, 280), Vector(0, 0)
    foe = MOCK.spawnEnemy(Vector(235, 280), 1e7, true)
    MOCK.mousePos = foe.Position
    frame(10)
    for _, s in pairs(A.K.s) do s.cd = 0; s.recast = nil end
    A.K.mana = A.K.maxMana or A.K.mana
    if heldRight then MOCK.mousePos = Vector(500, 280); MOCK.mouse[RIGHT] = true; frame(2); MOCK.mousePos = foe.Position end
    tap(Keyboard["KEY_" .. key], 3)
    local n = 0
    while not channel() and n < 60 do frame(1); n = n + 1 end
    return channel()
end
-- frames the channel lasts while each() goes on
local function last(ch, each)
    local n = 0
    while channel() == ch and n < 400 do frame(1, each); n = n + 1 end
    return n
end
local function whole(ch, n) return ch and ch.left <= 0, ch and string.format("%d of %d frames left", math.max(0, ch.left), ch.total) or "no channel" end

local ch = start()
last(ch); check("left alone: runs its length", whole(ch))

ch = start(); local n = 0
last(ch, function() n = n + 1; if n == 5 then foe.Position = Vector(600, 280) end end)
-- (Fiddlesticks' drain is on that enemy: leaving its leash does end it)
if CHANNEL_CHAMP ~= "fiddlesticks" then check("the enemy he was attacking steps out of reach", whole(ch)) end

ch = start(); n = 0
last(ch, function() n = n + 1; if n % 8 == 0 then PLAYER:TakeDamage(0.01, 0, EntityRef(foe), 0) end
    if n % 4 == 0 then PLAYER.Position = PLAYER.Position + Vector(-3, 0) end end)
check("hit and pushed about by enemies", whole(ch))

ch = start(true)
last(ch, nil); MOCK.mouse[RIGHT] = false
-- (a spell aimed with the key held can't be cast that way: the right button cancels the aim)
if ch then check("right button still held from before the cast", whole(ch)) end
frame(2)

for _, o in ipairs({ { "a right-click on the ground", Vector(300, 380) }, { "a right-click on an enemy" } }) do
    ch = start(); frame(5)
    local before = channel()
    MOCK.mousePos = o[2] or foe.Position
    MOCK.mouse[RIGHT] = true; frame(1); MOCK.mouse[RIGHT] = false; frame(1)
    local ended = before ~= nil and channel() ~= ch
    check(o[1] .. (CHANNEL_LOCK and ": ignored" or ": ends it"), before ~= nil and ended == not CHANNEL_LOCK)
end
CHANNEL_OUT = out
