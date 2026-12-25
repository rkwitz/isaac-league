-- Minimap travel across rooms (scripts/travel_test.py; S.tickTravel in mod/main.lua). A small floor with real doors:
--   44 45 46 47      45-46-47-48 is a corridor, 59 hangs under 46, 60 under 47.
--         59 60      59 and 60 touch but have no door between them.
local out = {}
local function check(name, ok, note) out[#out + 1] = { name = name, ok = ok and true or false, note = tostring(note or "") } end
local game, S = Game()
local room, level = game:GetRoom(), game:GetLevel()
local RT, LV = getmetatable(room).__index, getmetatable(level).__index   -- Game() hands out a fresh wrapper each call
local links = { [44] = { 45 }, [45] = { 44, 46 }, [46] = { 45, 47, 59 }, [47] = { 46, 48, 60 }, [48] = { 47 }, [59] = { 46 }, [60] = { 47 } }
local descs, here, entered, clearedAt = {}, 45, 0, nil
for i in pairs(links) do
    descs[i] = { SafeGridIndex = i, GridIndex = i, Data = { Shape = 1, Type = 1, Variant = 0 }, VisitedCount = 1, DisplayFlags = 7, Clear = true }
end
local list = {}
for _, d in pairs(descs) do list[#list + 1] = d end
local locked, visits = {}, {}
local POS = { [1] = Vector(620, 300), [-1] = Vector(60, 300), [13] = Vector(340, 460), [-13] = Vector(340, 140) }
local OPEN_AFTER = 5
local function doorsOpen()
    return room:IsClear() and MOCK.frame - entered >= OPEN_AFTER and MOCK.frame - (clearedAt or -99) >= OPEN_AFTER
end
rawset(RT, "GetDoor", function(_, slot)
    local to = links[here][slot + 1]
    if not to then return nil end
    return { Position = POS[to - here], TargetRoomIndex = to,
        IsOpen = function() return doorsOpen() and not locked[here .. ">" .. to] end }
end)
rawset(LV, "GetCurrentRoomDesc", function() return descs[here] end)
rawset(LV, "GetRooms", function() return { Size = #list, Get = function(_, i) return list[i + 1] end } end)
rawset(LV, "GetRoomByIdx", function(_, i) return descs[i] end)

local seen = {}
local function look(f, depth)
    if S or seen[f] or depth > 6 then return end
    seen[f] = true
    for i = 1, 255 do
        local n, v = debug.getupvalue(f, i)
        if not n then break end
        if type(v) == "table" and rawget(v, "mapGoto") then S = v; return end
        if type(v) == "function" then look(v, depth + 1) end
    end
end
local function frame(n)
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
        for _, to in ipairs(links[here]) do   -- touching an open door changes the room
            local p = POS[to - here]
            if doorsOpen() and not locked[here .. ">" .. to] and PLAYER.Position:Distance(p) < 24 then
                local back = POS[here - to]
                here, entered = to, MOCK.frame
                visits[#visits + 1] = to
                PLAYER.Position = back + (Vector(320, 280) - back):Normalized() * 40
                if AMBUSH == to then AMBUSH = nil; FOE = MOCK.spawnEnemy(Vector(320, 180), 1e7, true) end
                MOCK.fire(ModCallbacks.MC_POST_NEW_ROOM)
                break
            end
        end
    end
end
local function win() FOE.dead = true; FOE.removed = true; clearedAt = MOCK.frame end
local function go(from, goal)
    here, entered, visits, locked = from, MOCK.frame, {}, {}
    PLAYER.Position, PLAYER.Velocity = Vector(320, 280), Vector(0, 0)
    MOCK.fire(ModCallbacks.MC_POST_NEW_ROOM)
    frame(10)
    S.mapGoto(goal % 13, math.floor(goal / 13))
end
local function way() return table.concat(visits, " ") end

MOCK.fire(ModCallbacks.MC_POST_NEW_ROOM)
MOCK.fire(ModCallbacks.MC_POST_GAME_STARTED, false)
frame(30)
for _, cb in ipairs(MOCK.callbacks[ModCallbacks.MC_POST_PEFFECT_UPDATE]) do look(cb.fn, 0) end

go(44, 48); frame(900)
check("one click crosses every room", way() == "45 46 47 48" and S.travel == nil, way())

AMBUSH = 46; go(44, 48); frame(400)
check("enemies on the way: waits there", here == 46 and S.travel ~= nil, way())
win(); frame(900)
check("  and goes on once they're dead", way() == "45 46 47 48", way())

for _, o in ipairs({ "right-click", "attack-move", "stop" }) do
    AMBUSH = 46; go(44, 48); frame(400)
    MOCK.mousePos = Vector(320, 330)
    if o == "right-click" then MOCK.mouse[2] = true; frame(1); MOCK.mouse[2] = false
    elseif o == "stop" then MOCK.keys[Keyboard.KEY_S] = true; frame(1); MOCK.keys[Keyboard.KEY_S] = false
    else
        MOCK.keys[Keyboard.KEY_A] = true; frame(1); MOCK.keys[Keyboard.KEY_A] = false
        MOCK.mouse[1] = true; frame(1); MOCK.mouse[1] = false
    end
    frame(2); win(); frame(600)
    check(o .. " replaces the trip", here == 46 and S.travel == nil, way())
end

go(59, 60); frame(900)
check("rooms that touch without a door: goes round", way() == "46 47 60", way())

go(44, 48); locked["47>48"] = true; frame(900)
check("a locked door on the only way: stops before it", here == 47 and S.travel == nil, way())

go(44, 48); frame(5); MOCK.fire(ModCallbacks.MC_POST_NEW_LEVEL)
check("a new floor ends the trip", S.travel == nil)
TRAVEL_OUT = out
