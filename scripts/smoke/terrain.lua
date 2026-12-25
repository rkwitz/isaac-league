-- Nobody walks over rocks or pits without flight, and everyone still finds the way round (scripts/terrain_test.py).
local RIGHT, K = 2, Keyboard
local G = EntityGridCollisionClass
local GROUND, WALLS, NONE = G.GRIDCOLL_GROUND, G.GRIDCOLL_WALLS, G.GRIDCOLL_NONE
PLAYER.GridCollisionClass = GROUND
local room = Game():GetRoom()
local mt = getmetatable(room) and getmetatable(room).__index or room
local W, cells = 15, {}
local oldColl = mt.GetGridCollision
mt.GetGridCollision = function(s, i) return cells[i] or oldColl(s, i) end
mt.FindFreeTilePosition = function(s, p)
    local best, bd = p, math.huge
    for i = 0, s:GetGridSize() - 1 do
        local q = s:GetGridPosition(i)
        if s:GetGridCollision(i) == 0 and q:Distance(p) < bd then best, bd = q, q:Distance(p) end
    end
    return bd < 28 and p:Distance(best) < 20 and p or best
end
mt.GetClampedPosition = function(_, p, m) m = m or 0
    return Vector(math.max(80 + m, math.min(600 - m, p.X)), math.max(160 + m, math.min(400 - m, p.Y))) end

local flight = false   -- a flight item (Lord of the Pit)
local evaluate = PLAYER.EvaluateItems
function PLAYER:EvaluateItems()
    evaluate(self)
    if flight then self.CanFly = true end
end
local function solid(p)   -- what stops the player at p, by Isaac's rules
    local c = room:GetGridCollisionAtPos(p)
    local gc = PLAYER.GridCollisionClass
    if gc == NONE then return false end
    if c == GridCollisionClass.COLLISION_WALL then return true end
    return c ~= 0 and gc ~= WALLS and not PLAYER.CanFly
end
local onTerrain = 0
local function frame(n)
    for _ = 1, n or 1 do
        MOCK.prevKeys = {}
        for k, v in pairs(MOCK.keys) do MOCK.prevKeys[k] = v end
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
        if dir:Length() > 0.01 then PLAYER.Velocity = dir * (PLAYER.MoveSpeed * 4.5)
        else PLAYER.Velocity = PLAYER.Velocity * 0.7 end
        local x = Vector(PLAYER.Position.X + PLAYER.Velocity.X, PLAYER.Position.Y)   -- slides along what blocks it
        if not solid(x) then PLAYER.Position = x end
        local y = Vector(PLAYER.Position.X, PLAYER.Position.Y + PLAYER.Velocity.Y)
        if not solid(y) then PLAYER.Position = y end
        local c = room:GetGridCollisionAtPos(PLAYER.Position)
        if c ~= 0 then onTerrain = onTerrain + 1 end
        MOCK.deaths = {}
    end
end
local function clear()
    for _, e in ipairs(Isaac.GetRoomEntities()) do if e.enemy then e.dead = true; e.removed = true end end
end
local function tap(k, n) MOCK.keys[k] = true; frame(n or 2); MOCK.keys[k] = false; frame(1) end
local function place(x, y) PLAYER.Position = Vector(x, y); PLAYER.Velocity = Vector(0, 0) end
local out = {}
local function check(name, ok, note) out[#out + 1] = { name = name, ok = ok and true or false, note = note or "" } end
local function wall(kind)   -- a column at x = 340 with the only way through at the bottom row
    cells = {}
    if kind then for r = 1, 6 do cells[r * W + 7] = kind end end
end
local function walk(x, y, n)
    onTerrain = 0
    MOCK.mousePos = Vector(x, y)
    MOCK.mouse[RIGHT] = true; frame(1); MOCK.mouse[RIGHT] = false
    frame(n)
    return PLAYER.Position:Distance(Vector(x, y)), onTerrain
end
local function classes()
    local gc = PLAYER.GridCollisionClass
    return gc == GROUND and "ground" or gc == WALLS and "WALLS" or gc == NONE and "NONE" or tostring(gc)
end
local function walks(label)
    for name, kind in pairs({ rocks = GridCollisionClass.COLLISION_SOLID, pits = GridCollisionClass.COLLISION_PIT }) do
        wall(kind); place(220, 200)
        local far, over = walk(460, 200, 260)
        check(label .. ": walks round " .. name, far < 25 and over == 0, string.format("%.0f from the goal, %d frames on it, %s", far, over, classes()))
    end
end

MOCK.fire(ModCallbacks.MC_POST_NEW_ROOM)
MOCK.fire(ModCallbacks.MC_POST_GAME_STARTED, false)
frame(90)
walks("fresh run")

MOCK.fire(ModCallbacks.MC_EXECUTE_CMD, "aatroxxp", "200000")
frame(2)
MOCK.keys[K.KEY_LEFT_CONTROL] = true
for _, k in ipairs({ "Q", "W", "E", "R" }) do for _ = 1, (k == "R" and 3 or 5) do tap(K["KEY_" .. k], 1) end end
MOCK.keys[K.KEY_LEFT_CONTROL] = false
frame(2)
local hold, recast = TERRAIN_HOLD or {}, TERRAIN_RECAST or {}
-- each ability with a room change this many frames in (a dash cut off by a door), then no change
for _, k in ipairs({ "Q", "W", "E", "R" }) do
    local bad
    for _, cut in ipairs({ 1, 3, 6, 12, 25, false }) do
        clear(); wall(nil); place(220, 280)
        MOCK.fire(ModCallbacks.MC_EXECUTE_CMD, "aatroxcd", "")
        local e = MOCK.spawnEnemy(Vector(330, 280), 1e6, true)
        frame(3)
        MOCK.mousePos = Vector(330, 280)
        tap(K["KEY_" .. k], hold[k] or 1)
        frame(cut or 25)
        if cut then clear(); MOCK.fire(ModCallbacks.MC_POST_NEW_ROOM) end
        for _ = 1, cut and 0 or (recast[k] or 0) do tap(K["KEY_" .. k], hold[k] or 3); frame(20) end
        clear(); frame(450)
        if PLAYER.GridCollisionClass ~= GROUND or PLAYER.CanFly then
            bad = (bad or "") .. " " .. tostring(cut) .. ":" .. classes() .. (PLAYER.CanFly and "+fly" or "")
            PLAYER.GridCollisionClass = GROUND
        end
    end
    check(k .. ": back on the ground afterwards", not bad, bad)
end
-- a dash that starts with flight and ends without it
for _, k in ipairs({ "Q", "W", "E", "R" }) do
    clear(); wall(nil); frame(200)
    flight = true; PLAYER:AddCacheFlags(CacheFlag.CACHE_FLYING); PLAYER:EvaluateItems()
    PLAYER.GridCollisionClass = WALLS; place(220, 280)
    MOCK.spawnEnemy(Vector(330, 280), 1e6, true); frame(3)
    MOCK.mousePos = Vector(330, 280); tap(K["KEY_" .. k], 1)
    flight = false; PLAYER:AddCacheFlags(CacheFlag.CACHE_FLYING); PLAYER:EvaluateItems()
    local dashed = PLAYER.GridCollisionClass ~= GROUND
    if not (T_DASHING and T_DASHING()) then PLAYER.GridCollisionClass = GROUND end
    clear(); frame(450)
    check(k .. ": flight lost mid-dash", PLAYER.GridCollisionClass == GROUND or PLAYER.CanFly, classes())
    PLAYER.GridCollisionClass = GROUND
end
clear(); frame(300)
walks("after a fight")
flight = true; PLAYER:AddCacheFlags(CacheFlag.CACHE_FLYING); PLAYER:EvaluateItems()
wall(GridCollisionClass.COLLISION_SOLID); place(220, 200)
local far, over = walk(460, 200, 100)
check("with Lord of the Pit: flies straight over", far < 25 and over > 0, string.format("%.0f from the goal, %d frames over", far, over))
flight = false; PLAYER:AddCacheFlags(CacheFlag.CACHE_FLYING); PLAYER:EvaluateItems()
TERRAIN_OUT = out
