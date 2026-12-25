-- Enemies made of several hittable parts are one target (scripts/bodies_test.py; S.trackBody in mod/main.lua).
local RIGHT = 2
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
        local dir = Vector(v[1] - v[0], v[3] - v[2])
        PLAYER.Velocity = dir * (PLAYER.MoveSpeed * 4.5)
        PLAYER.Position = PLAYER.Position + PLAYER.Velocity
        for _, npc in ipairs(MOCK.deaths) do npc.removed = true end
        MOCK.deaths = {}
        if each then each() end
    end
end
local function clear()
    for _, e in ipairs(Isaac.GetRoomEntities()) do if e.enemy then e.dead = true; e.removed = true end end
    MOCK.fire(ModCallbacks.MC_POST_NEW_ROOM)
    frame(3)
end
local function click(e)
    MOCK.mousePos = e.Position
    MOCK.mouse[RIGHT] = true; frame(1); MOCK.mouse[RIGHT] = false
end
local function part(type, x, y, hp)
    local e = MOCK.spawnEnemy(Vector(x, y), hp or 1e6, true)
    e.Type, e.Size = type, 13
    return e
end
local function chain(type, pts, hp)
    local out = {}
    for i, p in ipairs(pts) do
        out[i] = part(type, p[1], p[2], hp)
        if i > 1 then out[i].Parent, out[i - 1].Child = out[i - 1], out[i] end
    end
    return out
end
local function hurt(list) for _, e in ipairs(list) do if e.HitPoints < e.MaxHitPoints or e.dead then return true end end return false end
local out = {}
local function check(name, ok, note) out[#out + 1] = { name = name, ok = ok and true or false, note = note or "" } end
local function at(x, y) PLAYER.Position = Vector(x, y); PLAYER.Velocity = Vector(0, 0) end

MOCK.fire(ModCallbacks.MC_POST_NEW_ROOM)
MOCK.fire(ModCallbacks.MC_POST_GAME_STARTED, false)
frame(30)
local MELEE = BODIES_MELEE
local near = MELEE and 45 or 120   -- a spot in reach

for _, ty in ipairs({ 19, 28, 62, 239, 35, 216, 45, 84, 266, 274, 275 }) do
    clear()
    -- one part beside him, the clicked one far across the room; room-wide bodies have no links
    at(100, 280)
    local e
    if ty == 45 or ty == 84 or ty >= 266 then e = { part(ty, 100 + near, 280), part(ty, 560, 280) }
    else e = chain(ty, { { 100 + near, 280 }, { 100 + near + 110, 280 }, { 560, 280 } }) end
    click(e[#e]); frame(60)
    local moved = PLAYER.Position:Distance(Vector(100, 280))
    check("type " .. ty .. ": attacks the part in reach, stands still", moved < 1 and hurt({ e[1] }), string.format("moved %.0f", moved))
end

clear(); at(100, 280)
local one = part(20, 560, 280)
part(20, 100 + near, 280)
click(one); frame(20)
check("separate enemies of one type: walks to the one clicked", PLAYER.Position.X > 130)

clear(); at(100, 280)
local a = chain(19, { { 560, 200 }, { 560, 230 } })
local b = chain(19, { { 100 + near, 280 }, { 100 + near, 310 } })
click(a[1]); frame(20)
check("two worms: walks to the clicked one", PLAYER.Position.X > 130 and not hurt(b))

clear(); at(100, 280)
a = chain(19, { { 520, 200 }, { 540, 230 }, { 560, 260 } })
click(a[3]); frame(200)
local p = Vector(PLAYER.Position.X, PLAYER.Position.Y); frame(30)
check("no part in reach: walks into range, then stops", hurt(a) and p.X > 110 and p:Distance(PLAYER.Position) < 1)

clear(); at(100, 280)
a = chain(19, { { 100 + near, 280 }, { 100 + near, 306 }, { 520, 280 } })
a[1].HitPoints = 1   -- dies to the first hit
click(a[1]); frame(120)
check("a part dies: goes on with the rest", a[1].dead and hurt({ a[2] }) and PLAYER.Position:Distance(Vector(100, 280)) < 1)

clear(); at(100, 280)
a = { part(19, 100 + near, 280), part(19, 100 + near + 30, 280), part(19, 100 + near + 60, 280),
    part(19, 100 + near + 90, 280), part(19, 100 + near + 120, 280) }
click(a[5]); frame(60)
check("parts without links that touch: one body", hurt(a) and PLAYER.Position:Distance(Vector(100, 280)) < 1)

clear(); at(100, 280)
a = { part(45, 100 + near, 280), part(45, 560, 280) }
click(a[1]); frame(4)
a[1].enemy = false   -- her door shuts: it can't be hurt
frame(40)
check("a part that can't be hurt for now: no walk across the room", PLAYER.Position:Distance(Vector(100, 280)) < 1)

clear(); at(100, 280)
a = chain(19, { { 100 + near, 280 }, { 100 + near, 300 } })
click(a[1]); 
local n = 0
frame(120, function() n = n + 1; local f, g = a[1 + n // 3 % 2], a[2 - n // 3 % 2]
    f.Position, g.Position = Vector(100 + near, 280), Vector(560, 280) end)   -- the part in reach changes every 3 frames
check("the part in reach keeps changing: attacks still land", hurt(a) and PLAYER.Position:Distance(Vector(100, 280)) < 1)

if MELEE then   -- 0e2ad90: melee autos don't go through rocks
    clear()
    local room, col = Game():GetRoom(), nil
    col = room.GetGridCollision
    local rock = {}
    for r = 2, 5 do rock[r * 15 + 3] = true end   -- a rock column at x = 180, y 220-340
    local mt = getmetatable(room) and getmetatable(room).__index or room
    local old = mt.GetGridCollision
    mt.GetGridCollision = function(s, i) return rock[i] and GridCollisionClass.COLLISION_SOLID or old(s, i) end
    at(150, 280)
    a = chain(19, { { 210, 280 }, { 210, 306 } })
    click(a[1])
    local through, went = false, false
    frame(260, function()
        if PLAYER.Position:Distance(Vector(150, 280)) > 30 then went = true
        elseif hurt(a) then through = true end
    end)
    check("melee: walks round the rock instead of hitting a part through it", went and hurt(a) and not through)
    mt.GetGridCollision = old
end
BODIES_OUT = out
