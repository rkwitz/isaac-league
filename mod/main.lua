-- Isaac League: entry point. Afterbirth+ Lua API only (see tools/LuaDocs in the Isaac install).
--
-- League champions (Aatrox, Pyke, Kog'Maw, Xerath) with League controls and their kits (Q W E R + passive).
--   Right-click ground   move there (hold to keep following the cursor)
--   Right-click enemy    walk into range and auto-attack it
--   Q / W / E (hold, release) abilities aimed at the cursor; R casts on press
--   S                    stop
--   D / F                bomb / card-pill (were E / Q)
--   hold Backspace       restart (was R)
--   Space, Ctrl          active item, drop (unchanged)
--   WASD, arrows         ignored (League keys)
-- Debug console: `aatrox` / `pyke` / `kogmaw` / `xerath` toggle that champion's controls on whatever character you're playing.

local mod = RegisterMod("Isaac League", 1)
local game = Game()
local SFX = SFXManager()

----------------------------------------------------------------------------------------------------
-- Logging. Everything goes to the game's log.txt with an [IsaacLeague] prefix; play.bat copies log.txt
-- into isaac-league/logs/ after every session. Errors inside callbacks are caught and logged once each.
----------------------------------------------------------------------------------------------------
local function log(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    Isaac.DebugString("[IsaacLeague] " .. table.concat(parts, " "))
end

local loggedErrors = {}
local function addCallback(id, fn, name, extra)
    local function wrapped(...)
        local ok, r = pcall(fn, ...)
        if ok then return r end
        local key = name .. ":" .. tostring(r)
        if not loggedErrors[key] then
            loggedErrors[key] = true
            log("ERROR in", name, r)
        end
        return nil
    end
    if extra ~= nil then mod:AddCallback(id, wrapped, extra) else mod:AddCallback(id, wrapped) end
end

local once = {}
local function logOnce(key, ...)
    if not once[key] then once[key] = true; log(...) end
end

----------------------------------------------------------------------------------------------------
-- Tuning. League numbers come from reference/league/aatrox/data_json/aatrox.json (patch 16.1).
----------------------------------------------------------------------------------------------------
local LU = 0.2                      -- Isaac pixels per League unit (200-unit auto range ~= one 40 px tile)
local C = {
    autoRange = 200 * LU,           -- AatroxBasicAttack castRange 200
    autoDamageMult = 1.0,           -- auto-attack damage = player.Damage * this (League: 100% AD)
    damageScale = 1.0,              -- every blade hit x this. 1: a level 1 auto (60 AD) does 3.5, Isaac's own tear.
                                    -- It was 2 (so autos killed flies in one hit), which with abilities, AoE and items
                                    -- had Aatrox killing Mom in ~4 s at Depths II against ~30 s for Isaac (Ryan picked
                                    -- 1 on 2026-12-20, with the XP pacing, healing and boss %HP fixes)
    -- draw the models this much bigger than the gameplay scale (ranges unchanged). Sized against Isaac, not League's
    -- screen: Isaac's sprite is 33 points tall (001.000_player.anm2, head top 31 above his feet), and at 1.375 the
    -- median champion's idle pose is drawn 33 points tall too (all 173, League's 56 degree camera, each skin's own
    -- skinScale; scripts/measure_heights.py). League's sizes between champions are kept: Aatrox
    -- ~37 (top of his head level with Isaac's), Annie ~20, Mordekaiser ~51. It was 1.7 (League's share of the
    -- screen), which drew Aatrox about 1.4x Isaac's height (Ryan, 2026-12-18).
    modelScale = 1.375,
    startLevel = 1,                 -- new runs start at this champion level, as in League
    autoDelayPerTear = 3,           -- frames between autos = (MaxFireDelay + 1) * this (~1/s at default tears)
    arriveRadius = 6,               -- stop moving when this close to the click point
    slowRadius = 10,                -- ease off only this close (League stops dead, no glide)
    clickEnemyRadius = 24,          -- right-click this close to an enemy targets it
    markerFrames = 12,              -- how long the move marker stays
    attackAnimFrames = 16,          -- how long the Attack animation plays after an auto (frames)
    spriteDensity = 4,              -- sprite pixels per screen point (render_champion.py --density)
    walkCycleSpeed = 254.2,         -- League units/s the Walk cycle covers at 1x (render_champion.py speed)
}

----------------------------------------------------------------------------------------------------
-- State
----------------------------------------------------------------------------------------------------
-- Custom characters get ids after the vanilla ones; anything else means content/players.xml didn't load.
-- Champions. Each one registers its kit in KITS (champion(key, kit), in its own section below) and the shared code asks
-- the running champion's kit, kit(), instead of checking names. A kit is a table of optional hooks (see the "Champion
-- kits" notes before the Aatrox section); Aatrox's kit is the shared code's own default path.
local KITS, ROSTER = {}, {}
local AATROX = -1
local function champion(key, k)
    k.key, k.ptype = key, -1
    k.name = k.name or (key:sub(1, 1):upper() .. key:sub(2))   -- players.xml name (Kog'Maw is "KogMaw")
    k.event = k.event or k.name                                 -- the champion's name in League's sound events
    KITS[key] = k
    ROSTER[#ROSTER + 1] = key
    return k
end
local function resolveAatrox()
    for _, key in ipairs(ROSTER) do
        local k = KITS[key]
        local id = Isaac.GetPlayerTypeByName(k.name)
        k.ptype = (id ~= nil and id >= PlayerType.NUM_PLAYER_TYPES) and id or -1
    end
    AATROX = KITS.aatrox and KITS.aatrox.ptype or -1
    return AATROX
end
local forceChamp = nil                                -- a champion key: set by the console command of its name
local CHAMP = "aatrox"                                 -- whose kit is running
local function kit() return KITS[CHAMP] or {} end

local S = {
    moveTarget = nil,     -- Vector, world position to walk to
    attackTarget = nil,   -- Entity to walk to and auto-attack
    attackCooldown = 0,   -- frames until the next auto
    rightWasDown = false,
    marker = nil,         -- EntityEffect for the move marker
    markerTimer = 0,
    attackAnim = 0,       -- frames of Attack animation left
    keyDown = {},         -- Q/W/E held last frame
    aiming = nil,         -- ability whose indicator is showing ("Q", "W", "E")
}

local function reset()
    S.moveTarget, S.attackTarget, S.attackCooldown = nil, nil, 0
    S.clickTarget, S.swing, S.dying = nil, nil, nil
    -- the click arrows belong to the room and run they were clicked in: a new run restarts the frame count, and a
    -- marker left from before then has a negative age and replays its scroll until the count catches up
    S.clickPos, S.clickFrame = nil, nil
    if S.marker and S.marker:Exists() then S.marker:Remove() end
    S.marker, S.markerTimer = nil, 0
end

local function getPlayer()
    return Isaac.GetPlayer(0)
end

-- Is this player one of our League champions? (Named for the first one.) Also picks CHAMP.
local function isAatrox(player)
    if player == nil then return false end
    local t = player:GetPlayerType()
    if forceChamp then CHAMP = forceChamp; return true end
    if t < PlayerType.NUM_PLAYER_TYPES then return false end
    for _, key in ipairs(ROSTER) do
        if KITS[key].ptype == t then CHAMP = key; return true end
    end
    return false
end
local function cname() return kit().event or "Aatrox" end   -- as in League's sound event names

----------------------------------------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------------------------------------
local function isFire(e) return e.Type == EntityType.ENTITY_FIREPLACE and e.HitPoints > 1 end

-- Breakable terrain (poop, TNT) as an attack target: a small stand-in with the entity methods the kit uses.
local BREAKABLE = { [GridEntityType.GRID_POOP] = true, [GridEntityType.GRID_TNT] = true }
-- a broken poop or blown TNT stays in the room as rubble you walk over (Isaac: poop State 1000, TNT State 4)
function S.gridBroken(g)
    if g.CollisionClass == GridCollisionClass.COLLISION_NONE then return true end
    local t = g:GetType()
    if t == GridEntityType.GRID_POOP then return g.State >= 1000 end
    if t == GridEntityType.GRID_TNT then return g.State >= 4 end
    return false
end
local function gridTarget(index)
    local room = game:GetRoom()
    local g = room:GetGridEntity(index)
    -- a broken one is no target: right-clicking its rubble is a move order (it used to swallow the click, so he
    -- never walked onto broken poop: Ryan 2026-12-18)
    if not g or not BREAKABLE[g:GetType()] or S.gridBroken(g) then return nil end
    local t = { isGrid = true, index = index, Position = room:GetGridPosition(index), Size = 14, MaxHitPoints = 1,
                HitPoints = 1, Velocity = Vector(0, 0), Type = -1 }
    function t:Exists()
        local gg = game:GetRoom():GetGridEntity(self.index)
        return gg ~= nil and BREAKABLE[gg:GetType()] and not S.gridBroken(gg)
    end
    function t:IsDead() return not self:Exists() end
    function t:IsVulnerableEnemy() return true end
    function t:IsBoss() return false end
    function t:TakeDamage(dmg)
        local gg = game:GetRoom():GetGridEntity(self.index)
        if gg then gg:Hurt(math.max(1, math.floor(dmg + 0.5))) end
    end
    return t
end

-- Abilities break poop and TNT the way attacks and Isaac's tears do: every ability hit shape (lines, cones, areas,
-- missile paths, dash paths) also hurts the breakable grid cells inside it. A cell is hurt at most every 10 frames, so
-- a lingering area breaks it a stage at a time like tears do, not all at once.
S.poopHurt = {}
function S.breakPoop(inside, x0, y0, x1, y1)
    local room = game:GetRoom()
    local W, n = room:GetGridWidth(), room:GetGridSize()
    local now = game:GetFrameCount()
    local a, b = room:GetGridIndex(Vector(math.min(x0, x1), math.min(y0, y1))), room:GetGridIndex(Vector(math.max(x0, x1), math.max(y0, y1)))
    local c0, r0 = a >= 0 and a % W or 0, a >= 0 and a // W or 0
    local c1, r1 = b >= 0 and b % W or W - 1, b >= 0 and b // W or n // W - 1
    for r = r0, r1 do
        for c = c0, c1 do
            local i = r * W + c
            local g = room:GetGridEntity(i)
            if g and BREAKABLE[g:GetType()] and not S.gridBroken(g)
                and now - (S.poopHurt[i] or -99) >= 10 and inside(room:GetGridPosition(i)) then
                S.poopHurt[i] = now
                g:Hurt(4)   -- about one tear: a stage of poop
            end
        end
    end
end
function S.poopCircle(pos, r)
    r = r + 14   -- the poop's own size, as attacks count it
    S.breakPoop(function(p) return p:Distance(pos) <= r end, pos.X - r, pos.Y - r, pos.X + r, pos.Y + r)
end
function S.poopLine(from, dir, len, width)
    if width < 1 then return end   -- a lobbed visual (width 1 League unit): it lands somewhere, it doesn't sweep
    local w, to = width + 14, from + dir * len
    S.breakPoop(function(p)
        local rel = p - from
        local along = rel:Dot(dir)
        return along >= -14 and along <= len + 14 and math.abs(rel.X * dir.Y - rel.Y * dir.X) <= w
    end, math.min(from.X, to.X) - w, math.min(from.Y, to.Y) - w, math.max(from.X, to.X) + w, math.max(from.Y, to.Y) + w)
end
function S.poopCone(from, dir, range, angleDeg)
    local r, cosHalf = range + 14, math.cos(math.rad(angleDeg / 2))
    S.breakPoop(function(p)
        local rel = p - from
        local l = rel:Length()
        return l <= r and (l < 1 or rel:Dot(dir) / l >= cosHalf)
    end, from.X - r, from.Y - r, from.X + r, from.Y + r)
end

local function validTarget(e)
    if e == nil then return false end
    if e.isGrid then return e:Exists() end
    if S.shunned and S.shunned[GetPtrHash(e)] then return false end   -- out of his reach (T.shun)
    return e:Exists() and not e:IsDead() and (e:IsVulnerableEnemy() or isFire(e))
end

local function enemyAt(pos)
    local best, bestDist = nil, C.clickEnemyRadius
    local function consider(e)
        if validTarget(e) then
            local d = e.Position:Distance(pos) - e.Size
            if d < bestDist then best, bestDist = e, d end
        end
    end
    for _, e in ipairs(Isaac.FindInRadius(pos, C.clickEnemyRadius + 40, EntityPartition.ENEMY)) do consider(e) end
    for _, e in ipairs(Isaac.FindByType(EntityType.ENTITY_FIREPLACE, -1, -1, false, false)) do consider(e) end
    -- a kit's own attackable things (Gangplank's Powder Kegs): hooks.clickTarget(_, pos) gives an isGrid-style table
    local kd = KITS[CHAMP]
    local ct = kd and kd.def and kd.def.hooks and kd.def.hooks.clickTarget
    if ct then local k = ct(nil, pos); if k then consider(k) end end
    if best then return best end
    -- poop and TNT can be attacked like in Isaac (tears break them)
    local room = game:GetRoom()
    local i = room:GetGridIndex(pos)
    if i >= 0 then return gridTarget(i) end
    return nil
end

local autoReach   -- defined with the passive below
-- The enemy nearest to pos within radius (nil: within his attack range of it), for League's attack-move and
-- auto-acquire. Only real enemies: not poop, fires or charmed friends.
local function nearestEnemy(player, pos, radius)
    local best, bestDist = nil, math.huge
    for _, e in ipairs(Isaac.FindInRadius(pos, (radius or 400) + 60, EntityPartition.ENEMY)) do
        if validTarget(e) and e:IsVulnerableEnemy() and not e:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
            local d = e.Position:Distance(pos) - e.Size
            local lim = radius or (autoReach(player, e) - e.Size)
            if d <= lim and d < bestDist then best, bestDist = e, d end
        end
    end
    return best
end

local function showMarker(pos)
    S.clickPos, S.clickTime = pos, Isaac.GetTime and Isaac.GetTime() or 0
    S.clickFrame = game:GetFrameCount()
    if IsaacLeagueNative then return end   -- the native overlay draws League's green arrows
    if S.marker and S.marker:Exists() then S.marker:Remove() end
    S.marker = Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.TARGET, 0, pos, Vector(0, 0), nil)
    S.markerTimer = C.markerFrames
end


----------------------------------------------------------------------------------------------------
-- Pathfinding, like League's click-to-move: A* over the room's grid around rocks, pits, poop and blocks
-- (flying only walls stop him), then the path is pulled tight so he walks straight lines between corners.
----------------------------------------------------------------------------------------------------
-- Cells that hurt: spikes (flying passes over them) and lit fireplaces (they burn flyers too). Refreshed per plan.
local hazard = {}
-- Spikes are down while their sprite plays or rests on "Unsummon" (grid_spikes.anm2: Unsummon/UnsummonWomb draw
-- nothing; Summon brings them back up). On/off spikes cycle, so the plan is redone when one flips (S.spikesFlipped).
function S.spikesDown(g)
    local ok, down = pcall(function()
        local spr = g.Sprite
        for _, a in ipairs({ "Unsummon", "UnsummonWomb" }) do
            if spr:IsPlaying(a) or spr:IsFinished(a) then return true end
        end
        return false
    end)
    if not ok then logOnce("spikesDown", "spike sprite check failed: " .. tostring(down)) end
    return ok and down
end
S.spikeCells = {}   -- on/off spike cell -> was it down at the last plan
function S.spikesFlipped(room)
    for i, wasDown in pairs(S.spikeCells) do
        local g = room:GetGridEntity(i)
        if g and S.spikesDown(g) ~= wasDown then return true end
    end
    return false
end
local function refreshHazards(room)
    hazard = {}
    S.spikeCells = {}
    for i = 0, room:GetGridSize() - 1 do
        local g = room:GetGridEntity(i)
        if g then
            local t = g:GetType()
            if t == GridEntityType.GRID_SPIKES or t == GridEntityType.GRID_SPIKES_ONOFF then
                -- retracted spikes are open ground (Ryan 2026-12-18): he routes straight over them
                if not S.spikesDown(g) then hazard[i] = "spikes" end
                if t == GridEntityType.GRID_SPIKES_ONOFF then
                    S.spikeCells[i] = S.spikesDown(g)
                    logOnce("spk" .. g.State .. tostring(S.spikeCells[i]), "on/off spikes: State " .. g.State
                        .. " CollisionClass " .. tostring(g.CollisionClass) .. " down " .. tostring(S.spikeCells[i]))
                end
            end
        end
    end
    for _, e in ipairs(Isaac.FindByType(EntityType.ENTITY_FIREPLACE, -1, -1, false, false)) do
        if e.HitPoints > 1 then hazard[room:GetGridIndex(e.Position)] = "fire" end
    end
end

S.overSpikes = false   -- set per plan: only a real flyer passes over spikes (Kayn's Shadow Step walks on them)
local function blocked(room, i, flying)
    if i < 0 or i >= room:GetGridSize() then return true end
    local hz = hazard[i]
    -- spikes: walkable (they hurt, as in Isaac: Ryan 2026-12-13), only costlier for A* (S.SPIKE_COST); the path
    -- tightening still treats them as walls so a straight shortcut doesn't drag him over spikes he could go round
    if hz == "fire" or (hz == "spikes" and not S.overSpikes and not S.spikesOk) then return true end
    local c = room:GetGridCollision(i)
    if c == GridCollisionClass.COLLISION_NONE or c == GridCollisionClass.COLLISION_WALL_EXCEPT_PLAYER then return false end
    local g = room:GetGridEntity(i)   -- broken poop/TNT rubble is open ground, whatever the grid says
    if g and BREAKABLE[g:GetType()] and S.gridBroken(g) then return false end
    if flying then return c == GridCollisionClass.COLLISION_WALL end
    return true
end

-- straight walk from a to b is clear for a body about `radius` wide
local function clearLine(room, a, b, flying, radius)
    local d = b - a
    local len = d:Length()
    if len < 1 then return true end
    local px, py = -d.Y / len * radius, d.X / len * radius
    local n = math.ceil(len / 10)
    local W, prev = room:GetGridWidth(), nil
    for i = 0, n do
        local p = a + d * (i / n)
        local ci = room:GetGridIndex(p)
        if blocked(room, ci, flying)
            or blocked(room, room:GetGridIndex(Vector(p.X + px, p.Y + py)), flying)
            or blocked(room, room:GetGridIndex(Vector(p.X - px, p.Y - py)), flying) then
            return false
        end
        -- crossing a cell corner: both cells beside it must be open (two rocks set corner to corner leave no gap)
        if prev and ci ~= prev and ci >= 0 and prev >= 0 then
            local dx, dy = ci % W - prev % W, math.floor(ci / W) - math.floor(prev / W)
            if dx ~= 0 and dy ~= 0 and (blocked(room, prev + dx, flying) or blocked(room, prev + dy * W, flying)) then
                return false
            end
        end
        prev = ci
    end
    return true
end

S.SPIKE_COST = 6   -- a spike cell counts like 6 open cells: he goes round when that's not much longer
local function findPath(room, from, to, flying)
    S.spikesOk = true
    local ok, path = pcall(S.findPathInner, room, from, to, flying)
    S.spikesOk = false
    if not ok then error(path) end
    return path
end
function S.findPathInner(room, from, to, flying)
    local W = room:GetGridWidth()
    local start, goal = room:GetGridIndex(from), room:GetGridIndex(to)
    if start < 0 or goal < 0 then return nil end
    local exact = not blocked(room, goal, flying)
    if not exact then   -- clicked on a rock: walk to the nearest open cell next to it
        local best, bd = nil, math.huge
        for dy = -3, 3 do
            for dx = -3, 3 do
                local i = goal + dx + dy * W
                local gx, gy = goal % W + dx, math.floor(goal / W) + dy
                if gx >= 0 and gx < W and gy >= 0 and not blocked(room, i, flying) then
                    local dd = room:GetGridPosition(i):Distance(to)
                    if dd < bd then best, bd = i, dd end
                end
            end
        end
        if not best then return nil end
        goal = best
    end
    -- A* (rooms are at most 28x16 cells, so a plain open list is fine)
    local function h(i) return room:GetGridPosition(i):Distance(room:GetGridPosition(goal)) / 40 end
    local open, came, g, closed = { start }, {}, { [start] = 0 }, {}
    local f = { [start] = h(start) }
    local found = start == goal
    local iter = 0
    while #open > 0 and not found and iter < 2000 do
        iter = iter + 1
        local bi = 1
        for k = 2, #open do if f[open[k]] < f[open[bi]] then bi = k end end
        local cur = table.remove(open, bi)
        closed[cur] = true
        if cur == goal then found = true; break end
        local cx, cy = cur % W, math.floor(cur / W)
        for dy = -1, 1 do
            for dx = -1, 1 do
                if dx ~= 0 or dy ~= 0 then
                    local nx = cx + dx
                    local n = cur + dx + dy * W
                    local diagOk = dx == 0 or dy == 0 or
                        (not blocked(room, cur + dx, flying) and not blocked(room, cur + dy * W, flying))
                    if nx >= 0 and nx < W and not closed[n] and diagOk and (n == start or not blocked(room, n, flying)) then
                        local ng = g[cur] + ((dx ~= 0 and dy ~= 0) and 1.414 or 1)
                            + ((hazard[n] == "spikes" and not S.overSpikes) and S.SPIKE_COST or 0)
                        if g[n] == nil or ng < g[n] then
                            if g[n] == nil then open[#open + 1] = n end
                            g[n], f[n], came[n] = ng, ng + h(n), cur
                        end
                    end
                end
            end
        end
    end
    if not found then
        -- no way there (a spot walled off by rocks set corner to corner, or behind poop): League walks you to the
        -- reachable point nearest it. Heading straight at it instead pinned him in the gap or against the poop.
        local best, bd = nil, math.huge
        for i in pairs(closed) do
            local d = room:GetGridPosition(i):Distance(to)
            if d < bd then best, bd = i, d end
        end
        if not best or best == start then return {} end   -- already as close as he can get
        goal, exact = best, false
    end
    local cells, c = {}, goal
    while c ~= start do table.insert(cells, 1, c); c = came[c] end
    local path = {}
    for _, i in ipairs(cells) do path[#path + 1] = room:GetGridPosition(i) end
    if exact then path[#path] = to end
    -- an open door (S.throughDoor): walk the last step into it even if its cell reads as blocked
    if not exact and S.doorGoal and S.doorGoal:Distance(to) < 1 then path[#path + 1] = to end
    if #path == 0 then path[1] = to end
    return path
end

-- next point to walk toward on the way to `goal`, re-planning when the goal moves or he gets stuck
local function followPath(player, goal)
    local room = game:GetRoom()
    -- through rocks like a flyer while a kit lets him pass terrain; before, the path still went around the rocks
    -- and he never entered them
    local gc = player.GridCollisionClass
    -- (Kayn's Shadow Step: no grid collision at all, Ryan 2026-12-13: through rocks and out past the walls)
    local flying = player.CanFly or gc == EntityGridCollisionClass.GRIDCOLL_WALLS
        or gc == EntityGridCollisionClass.GRIDCOLL_NONE
    S.overSpikes = player.CanFly
    if gc == EntityGridCollisionClass.GRIDCOLL_NONE then   -- through anything, even the room's walls: straight there
        S.path = nil
        return goal, true
    end
    local frame = game:GetFrameCount()
    local stale = S.path == nil or S.pathGoal == nil or S.pathGoal:Distance(goal) > 12 or S.pathFlying ~= flying
        or (S.stuck or 0) > 12 or (S.path ~= nil and S.spikesFlipped(room))
    if stale and frame - (S.pathFrame or -99) >= 3 then
        -- stuck on a corner: replanning alone gives the same shortcut, so follow the plain cell-by-cell path for a
        -- second instead of pulling it tight
        if (S.stuck or 0) > 12 then S.pathRawUntil = frame + 30 end
        refreshHazards(room)
        if (S.stuck or 0) > 12 then   -- pinned while trying to walk: worth a line in the log
            local a = S.attackTarget
            log(string.format("stuck at %.0f,%.0f in room %d | %s to %.0f,%.0f | cell %d of %d wide, speed %.2f, vel %.2f",
                player.Position.X, player.Position.Y, game:GetLevel():GetCurrentRoomIndex(),
                a and ("attacking type " .. tostring(a.Type)) or "walking", goal.X, goal.Y,
                room:GetGridIndex(player.Position), room:GetGridWidth(), player.MoveSpeed, player.Velocity:Length()))
        end
        if (S.stuck or 0) > 12 then S.stuck = 0 end   -- (not on every replan: chasing a moving enemy replans all the time)
        S.path, S.pathGoal, S.pathFrame, S.pathFlying = findPath(room, player.Position, goal, flying), goal, frame, flying
    end
    local path = S.path
    if not path then return goal, true end   -- off the grid: head straight at it
    if #path == 0 then return player.Position, true end   -- unreachable, and he's as close as he can get: stop
    -- pull the path tight: aim at the farthest waypoint in a clear straight line, with room for his whole body
    -- (a thinner check let shortcuts graze rock corners and pin him there)
    if frame >= (S.pathRawUntil or -1) then
        for k = #path, 2, -1 do
            if clearLine(room, player.Position, path[k], flying, player.Size + 4) then
                for _ = 1, k - 1 do table.remove(path, 1) end
                break
            end
        end
    end
    if #path > 1 and player.Position:Distance(path[1]) < 10 then table.remove(path, 1) end
    return path[1], #path == 1
end

-- Where the player should be walking this frame (nil to stand still), and whether that's the final point.
local function steeringGoal(player)
    local goal, isGround
    S.trackBody(player)
    if validTarget(S.attackTarget) then
        local reach = autoReach(player, S.attackTarget)
        if player.Position:Distance(S.attackTarget.Position) <= reach then
            S.path = nil; return nil, false, false
        end
        goal, isGround = S.attackTarget.Position, false
        goal = S.attackGoal(player, S.attackTarget) or goal
    else
        S.attackTarget = nil
        goal, isGround = S.moveTarget, true
    end
    if goal == nil then S.path = nil; return nil, false, false end
    local wp, final = followPath(player, goal)
    return wp, isGround and final, final
end

-- Movement direction as four 0..1 action values (left, right, up, down), worked out once per game frame
-- (the input hook asks for it many times a frame).
local steerCache = { frame = -1 }
local function steering(player)
    if S.moveLocked then return 0, 0, 0, 0 end   -- Q wind-up, E dash
    local frame = game:GetFrameCount()
    if steerCache.frame == frame then return table.unpack(steerCache.v) end
    steerCache.frame = frame
    steerCache.v = { 0, 0, 0, 0 }
    local goal, isGround, final = steeringGoal(player)
    if goal == nil then return 0, 0, 0, 0 end
    local dx, dy = goal.X - player.Position.X, goal.Y - player.Position.Y
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist <= C.arriveRadius and final then
        if isGround then S.moveTarget, S.path = nil, nil end
        return 0, 0, 0, 0
    end
    if dist < 0.01 then return 0, 0, 0, 0 end
    local scale = (final and math.min(1, dist / C.slowRadius) or 1) / dist
    local x, y = dx * scale, dy * scale
    steerCache.v = { math.max(0, -x), math.max(0, x), math.max(0, -y), math.max(0, y) }
    return table.unpack(steerCache.v)
end

----------------------------------------------------------------------------------------------------
-- Input: League scheme on top of Isaac's actions
----------------------------------------------------------------------------------------------------
local REMAP = {
    [ButtonAction.ACTION_BOMB] = Keyboard.KEY_D,
    [ButtonAction.ACTION_PILLCARD] = Keyboard.KEY_F,
    [ButtonAction.ACTION_RESTART] = Keyboard.KEY_BACKSPACE,
    -- Isaac's active item: Space is League's centre-camera key (hold it), so the active moves to G, next to the
    -- D / F summoner keys (Ryan, 2026-12-13)
    [ButtonAction.ACTION_ITEM] = Keyboard.KEY_G,
}

local function onInputAction(_, entity, hook, action)
    -- the League shop: Escape closes it instead of pausing, and its search box takes the keyboard while you type
    if LI and LI.eatPause then
        local eat = LI.eatPause(action, hook)
        if eat ~= nil then return eat end
        if LI.typing() and action > ButtonAction.ACTION_SHOOTDOWN and action ~= ButtonAction.ACTION_FULLSCREEN then
            if hook == InputHook.GET_ACTION_VALUE then return 0.0 end
            return false
        end
    end
    local player = getPlayer()
    if not isAatrox(player) then return nil end
    local ci = player.ControllerIndex

    -- F uses pills and cards (League's second summoner key), but Isaac's own F toggles full screen: that moves to F11.
    -- (The game asks ACTION_FULLSCREEN through this callback each frame, isaac-ng 0x273d66.)
    if action == ButtonAction.ACTION_FULLSCREEN then
        if hook == InputHook.GET_ACTION_VALUE then return 0.0 end
        if hook == InputHook.IS_ACTION_TRIGGERED then return Input.IsButtonTriggered(Keyboard.KEY_F11, 0) end
        return Input.IsButtonPressed(Keyboard.KEY_F11, 0)
    end

    -- Movement comes from right-click, never from WASD.
    if action <= ButtonAction.ACTION_DOWN then
        if entity ~= nil and entity.Index ~= player.Index then return nil end
        local values = { steering(player) }
        local v = values[action + 1]
        if hook == InputHook.GET_ACTION_VALUE then return v end
        if hook == InputHook.IS_ACTION_PRESSED then return v > 0 end
        return false
    end

    -- No tears: Aatrox only hits with his blade.
    if action <= ButtonAction.ACTION_SHOOTDOWN then
        if hook == InputHook.GET_ACTION_VALUE then return 0.0 end
        return false
    end

    logOnce("hook" .. action .. ":" .. hook, "input hook overriding action", action, "hook", hook)
    local key = REMAP[action]
    if key ~= nil then
        if hook == InputHook.IS_ACTION_TRIGGERED then return Input.IsButtonTriggered(key, ci) end
        if hook == InputHook.IS_ACTION_PRESSED then return Input.IsButtonPressed(key, ci) end
        return Input.IsButtonPressed(key, ci) and 1.0 or 0.0
    end
    return nil
end
addCallback(ModCallbacks.MC_INPUT_ACTION, onInputAction, "input")

----------------------------------------------------------------------------------------------------
-- Aatrox's kit. League numbers from reference/league/aatrox/data_json/aatrox.json (patch 16.1), indexed by rank.
-- How League maps onto Isaac:
--   * Champion level follows the floor (Basement I = 1 ... floor 11+ = 18); basic abilities rank 1-5 and R rank
--     1-3 follow the level the way a normal League skill order does (R is available from the start).
--   * AD is Isaac's Damage stat: League "x% AD" ratios multiply player.Damage, and flat League damage is scaled
--     by DMG_PER_LEAGUE (Isaac's 3.5 base Damage == Aatrox's 60 base AD).
--   * League's "champions" are Isaac's bosses and champion enemies; everything else is a minion.
--   * Aatrox has League HP instead of hearts (see the League health section); BLOOD_WELL_HP = League HP per half heart.
--   Hitbox shapes (Q lengths/widths, W tether radius) are not in the client data; those are from the League wiki and
--   marked "wiki" below.
----------------------------------------------------------------------------------------------------
local DMG_PER_LEAGUE = 3.5 / 60
-- Per-champion base stats (data_json/<champ>.json): HP, HP per level, regen per 5 s, AD per level, AD over 60
local BASE = {
    aatrox = { hp = 650, hpLvl = 114, regen = 3, regenLvl = 0.5, adLvl = 5, ad = 0, ms = 345 },
    pyke = { hp = 670, hpLvl = 110, regen = 7, regenLvl = 0.5, adLvl = 2, ad = 2, ms = 330 },
    kogmaw = { hp = 635, hpLvl = 99, regen = 3.75, regenLvl = 0.55, adLvl = 3.1, ad = 1, ms = 330 },
    xerath = { hp = 575, hpLvl = 106, regen = 5.5, regenLvl = 0.55, adLvl = 3, ad = -5, ms = 340 },
}
local BLOOD_WELL_HP = 650 / 6           -- League HP per half heart: the champion's base HP over Isaac's 6 (set in resetKit)
local FPS = 30
local function frames(sec) return math.floor(sec * FPS + 0.5) end
local function lu(v) return v * LU end   -- League units -> Isaac pixels
local function perFrame(v) return v * LU / FPS end   -- League units/s -> Isaac pixels/frame

local K = {   -- index [rank + 1], exactly as the bin arrays (entry 1 is rank 0)
    Q = { base = { -5, 10, 25, 40, 55, 70, 85 }, ratio = { 0.525, 0.6, 0.675, 0.75, 0.825, 0.9, 0.975 },
          cd = { 14, 14, 12, 10, 8, 6, 4 }, sweet = 0.7, knockup = 0.25, ramp = 0.25, window = 4.0,
          windup = 0.6,                                  -- AatroxQWrapperCast mCastTime
          shapes = {                                     -- wiki
              { kind = "rect", len = 625, width = 180, sweetFrom = 475 },
              { kind = "rect", len = 475, width = 400, sweetFrom = 325 },
              { kind = "circle", dist = 200, radius = 300, sweetInside = 150 },
          } },
    W = { base = { 20, 30, 40, 50, 60, 70, 80 }, ratio = 0.4, slow = { 0.25, 0.25, 0.275, 0.3, 0.325, 0.35, 0.35 },
          slowTime = 1.5, cd = { 20, 20, 18, 16, 14, 12, 12 }, range = 825, speed = 1800, width = 80, castTime = 0.25,
          tether = 1.5, tetherRadius = 225 },            -- tetherRadius: wiki
    E = { cd = { 9, 9, 8, 7, 6, 5, 4 }, range = 300, minRange = 75, speed = 800, vamp = 0.16 },
    R = { cd = { 120, 120, 100, 80 }, duration = 10, adAmp = { 0.1, 0.2, 0.3, 0.4 },
          ms = { 0.1, 0.15, 0.2, 0.25 }, msBurst = { 0.4, 0.6, 0.8, 1.0 }, msDecay = 3,
          healAmp = { 0.25, 0.5, 0.75, 1.0 }, extension = 5, fearRadius = 600, minionFear = 3, champFear = 1,
          castTime = 0.25, scale = 1.15 },
    P = { cdFrom = 22, cdTo = 10, hpFrom = 0.04, hpTo = 0.08, bonusRange = 50, chargeRate = 2, heal = 1.0,
          minionHeal = 0.25, monsterCap = 100 },
}

-- League animation lengths in seconds (export_model.py output; 30 fps)
local ANIM_LEN = {
    aatrox_attack1 = 2.33, aatrox_attack3 = 2.37, aatrox_sheath_to_attack = 2.33, aatrox_passive_attack = 1.03, aatrox_ult_attack1 = 1.4,
    aatrox_ult_attack2 = 1.4, aatrox_ground_q1 = 0.83, aatrox_ground_q2 = 0.97, aatrox_ground_q3 = 0.8,
    aatrox_ult_q1 = 1.3, aatrox_ult_q2 = 1.47, aatrox_ult_q3 = 1.47, aatrox_channel = 1.03, aatrox_spell3_dash = 0.53,
    aatrox_ult_spell_dash = 0.5, aatrox_spell4 = 1.0, aatrox_ult_into = 1.67, aatrox_crit = 1.5,
    -- stance transitions (TRANS below)
    aatrox_idle_in_sheath = 1.17, aatrox_passive_into_idle1 = 0.97, aatrox_resheath_fullbody = 1.0,
    aatrox_unsheath_to_passive = 0.87, aatrox_unsheath = 0.9,
    -- Pyke
    pyke_idle1 = 4.03, pyke_attack1 = 3.00, pyke_attack2 = 3.00, pyke_crit = 3.00, pyke_death = 7.60,
    pyke_idle_in = 3.67, pyke_run_in = 0.90, pyke_spell1_long_hit = 0.93, pyke_spell1_long_hit_toidle = 1.27,
    pyke_spell1_long_hook = 0.23, pyke_spell1_long_hook_move = 0.40, pyke_spell1_long_hook_toidle = 1.53,
    pyke_spell1_long_move = 3.03, pyke_spell1_long_nomove = 3.03, pyke_spell1_long_nomove_toidle = 1.40,
    pyke_spell1_short_hit = 0.40, pyke_spell1_short_hit_toidle = 1.90, pyke_spell2_enter = 0.80,
    pyke_spell2_exit2idle = 1.53, pyke_spell2_exit2move = 2.13, pyke_spell2_move2idle = 4.57, pyke_spell3 = 0.47,
    pyke_spell3_hit = 0.33, pyke_spell3_hit_toidle = 1.93, pyke_spell3_idle = 1.63, pyke_spell4 = 0.63,
    pyke_spell4_hit = 0.47, pyke_spell4_hit_move = 0.47, pyke_spell4_hit_toidle = 1.23, pyke_spell4_toidle = 1.80,
}
-- Frame (at 30 fps) where the blade connects in each attack/slash animation, measured from the .anm files.
-- League times its animations so this lands exactly when the damage does.
local IMPACT = {
    aatrox_ground_q1 = 21.5, aatrox_ground_q2 = 22.5, aatrox_ground_q3 = 20.5,
    aatrox_ult_q1 = 21.5, aatrox_ult_q2 = 22.5, aatrox_ult_q3 = 20.5,
    aatrox_attack1 = 10.5, aatrox_attack3 = 8.5, aatrox_sheath_to_attack = 12.5, aatrox_crit = 10.5, aatrox_passive_attack = 10.5,
    aatrox_ult_attack1 = 12.5, aatrox_ult_attack2 = 11.5,
    pyke_attack1 = 11.5, pyke_attack2 = 11.5,
}

local A = {}
-- an ability with no points in it does nothing in League: no aim indicator, no cast (kits with def.ranks.free can
-- cast some keys before their first rank: Aphelios ranks stats, not abilities)
function S.learned(k)
    if (A.rank and A.rank[k] or 0) > 0 then return true end
    local kd = KITS[CHAMP]
    return kd ~= nil and kd.def ~= nil and kd.def.ranks ~= nil and kd.def.ranks.free ~= nil and kd.def.ranks.free[k] == true
end
local FXL = {}
local PY = {}   -- Pyke's kit (the Pyke section below)
local KG = {}   -- Kog'Maw's kit (the Kog'Maw section below)
local XR = {}   -- Xerath's kit (the Xerath section below)
local function resetKit()
    A.Q = { cd = 0, stage = 1, window = 0, windup = 0, dir = nil }
    A.W = { cd = 0, missile = nil, tethered = nil }
    A.E = { cd = 0, dash = 0, dir = nil }
    A.R = { cd = 0, active = 0, total = 0, cast = 0 }
    A.P = { cd = 0, attacks = 0 }
    A.level, A.xp = C.startLevel or 1, 0
    A.rank = { Q = 0, W = 0, E = 0, R = 0 }   -- League: 1 skill point per level, Ctrl+key spends it
    A.flashes = {}        -- Q impact flashes drawn on the ground: { stage, pos, dir, age }
    A.hitstop = 0
    A.combat = 0          -- frames since he last fought (for unsheathed idle/run)
    A.hops = {}           -- knocked-up enemies: { e, frames, total, offset }
    A.champ = CHAMP
    BLOOD_WELL_HP = BASE[CHAMP].hp / 6
    A.PK, A.KG, A.XR, A.K = nil, nil, nil, nil   -- the champion kits' own state (A.K for kits built on the toolkit)
    local k = KITS[CHAMP]
    if k and k.def and k.def.ranks and k.def.ranks.freeR then A.rank.R = 1 end   -- Karma starts with Mantra
    if k and k.reset then k.reset() end
    FXL = {}
end
resetKit()

local function charLevel() return A.level end
local function rankR() return math.max(1, A.rank.R) end
local function at(t, rank) return t[math.max(1, rank) + 1] end

-- League's experience curve: reaching level n+1 from n takes 180 + 100n XP (280 for level 2).
local function xpToNext(level) return 180 + 100 * level end
local function skillPoints()   -- def.ranks.freeR: R's first rank comes free at level 1 (Karma's Mantra)
    local kd = KITS[CHAMP]
    local free = kd and kd.def and kd.def.ranks and kd.def.ranks.freeR and 1 or 0
    return A.level - (A.rank.Q + A.rank.W + A.rank.E + A.rank.R) + free
end
-- League's rules: basic abilities max at 5 and rank n needs level 2n-1; R unlocks at 6, 11 and 16.
local gainXp    -- defined in the Experience section
local vfx       -- League particle effects, defined with the effects below (bladeHit needs it first)
local mouseWorld   -- the mouse in world coordinates
local champMana   -- defined before drawHud: (mana, max) of the running champion, 0, 0 without a resource
local saveRun   -- defined in the Lifecycle section

-- a kit's own rules (def.ranks): Udyr's four stances each go to 6, R included, on the basic abilities' levels.
-- canRankUp(k, true) gives just the max rank (one function, not two: main.lua is at Lua's 200-local limit).
local function canRankUp(k, maxOnly)
    local kd = KITS[CHAMP]
    local rr = kd and kd.def and kd.def.ranks
    local ult = k == "R" and not (rr and rr.basicR)
    local max = ult and ((rr and rr.maxR) or 3) or ((rr and rr.max) or 5)
    if maxOnly then return max end
    if skillPoints() <= 0 then return false end
    local r = A.rank[k]
    if ult then return r < max and A.level >= 6 + 5 * (r - (rr and rr.freeR and 1 or 0)) end
    return r < max and A.level >= 2 * r + 1
end

local function isChampion(e)
    if e:IsBoss() then return true end
    local npc = e:ToNPC()
    return npc ~= nil and npc:IsChampion()
end
-- Percent-health damage against bosses counts at most this much health (League HP). Isaac's bosses are far bigger
-- than League champions in League terms (Mom ~5 500, Isaac 17 000, Hush 57 000), so uncapped %HP effects (Aatrox's
-- passive, Blade of the Ruined King, kits' % max health) did most of a boss's damage. 3 500 is a tanky League champion.
S.PCT_HP_CAP = 3500
function S.pctHp(e, isaacHp)   -- isaacHp (Isaac units) as %HP effects should see it: capped on champions/bosses
    if e.isGrid or not isChampion(e) then return isaacHp end
    return math.min(isaacHp, S.PCT_HP_CAP * DMG_PER_LEAGUE * C.damageScale)
end

local function adMult() return A.R.active > 0 and (1 + at(K.R.adAmp, rankR())) or 1 end
local function ad(player) return player.Damage * adMult() end

-- League health (see the Health section): H.hp / H.shield in League HP
local H = { hp = 650, shield = 0, buffer = 0, iframes = 0, dead = false, lostMax = 0 }
local function maxHp(player)
    -- base + per level (Aatrox 650 + 114); Isaac heart containers past the starting 3 add BLOOD_WELL_HP per half
    -- heart, except for Pyke, whose passive turns extra health into AD
    local b = BASE[CHAMP]
    local hpToAd = kit().hpToAd
    local bonus = (player and not hpToAd) and (player:GetMaxHearts() - 6) * BLOOD_WELL_HP or 0
    if not hpToAd then bonus = bonus + LI.itemHp() end   -- League items (Pyke's become AD)
    if kit().extraHp then bonus = bonus + kit().extraHp() end   -- toolkit kits: health buffs (Nasus's R)
    bonus = bonus - (H.lostMax or 0)   -- heart containers Isaac took (devil deals): see syncHealth
    return math.max(100, b.hp + b.hpLvl * (A.level - 1) + bonus)
end

-- raw: not a heal of the champion's own (life steal, potions, regen): heal power doesn't scale it
local function heal(player, leagueHp, raw)
    leagueHp = leagueHp * LI.healMult(raw)
    if not raw then LI.onSelfHeal(player, leagueHp) end
    if A.R.active > 0 then leagueHp = leagueHp * (1 + at(K.R.healAmp, rankR())) end
    H.hp = math.min(maxHp(player), H.hp + leagueHp)
end

-- One blade hit. `ability` = true for Q/W (E's spell vamp, passive cooldown refund).
-- Floating damage numbers like League's combat text (in League damage, i.e. before C.damageScale): white for
-- basic attacks, orange for physical abilities.
DMGTXT = {}
local function damageNumber(e, leagueDmg, ability)
    if leagueDmg < 1 or #DMGTXT > 40 then return end
    DMGTXT[#DMGTXT + 1] = { pos = e.Position + Vector(math.random(-6, 6), 0), amount = math.floor(leagueDmg + 0.5),
                            t0 = Isaac.GetFrameCount(), col = ability and { 1.0, 0.55, 0.18 } or { 1, 1, 1 } }
end

local function bladeHit(player, e, dmg, ability)   -- LI.kind: "magic" / "true" when the caller's damage isn't physical
    local kind, before = LI.kind or "physical", e.HitPoints
    LI.kind = nil
    dmg = dmg * LI.amp(player, e, kind, ability and "ability" or "auto")   -- League items: penetration, bonus damage
    damageNumber(e, dmg / DMG_PER_LEAGUE, ability)
    dmg = dmg * C.damageScale
    if e.isGrid then e:TakeDamage(dmg); return dmg / (DMG_PER_LEAGUE * C.damageScale) end
    e:TakeDamage(dmg, 0, EntityRef(player), 0)
    if S.II then S.II.onHit(player, e, dmg / C.damageScale, ability) end   -- Isaac's items (mod/isaac_items.lua)
    A.combat = frames(5)
    local leagueDmg = dmg / (DMG_PER_LEAGUE * C.damageScale)   -- the League damage shown (it healed off the scaled hit: twice)
    if ability and CHAMP == "aatrox" then
        heal(player, leagueDmg * K.E.vamp)
        if (A.E.healFx or 0) <= 0 and K.E.vamp > 0 then
            vfx("Aatrox_E_Heal", { model = true, bone = "C_Buffbone_Glb_Center_Loc" })
            A.E.healFx = frames(1)
        end
        if isChampion(e) then A.P.cd = math.max(0, A.P.cd - frames(K.P.chargeRate)) end
    end
    LI.onHit(player, e, leagueDmg, kind, ability and true or false, before)
    return leagueDmg
end

local function knockUp(e, sec)
    LI.onCc(e, "stun")
    e:AddFreeze(EntityRef(getPlayer()), frames(sec))
    local ok, off = pcall(function() return e.SpriteOffset end)
    if ok and off then A.hops[#A.hops + 1] = { e = e, left = frames(sec), total = frames(sec), off = Vector(off.X, off.Y) } end
end

local function updateHops()
    for i = #A.hops, 1, -1 do
        local h = A.hops[i]
        h.left = h.left - 1
        local alive = h.e:Exists()
        if alive then
            local t = 1 - h.left / h.total
            pcall(function() h.e.SpriteOffset = Vector(h.off.X, h.off.Y - 18 * math.sin(math.pi * t)) end)
        end
        if h.left <= 0 or not alive then
            if alive then pcall(function() h.e.SpriteOffset = h.off end) end
            table.remove(A.hops, i)
        end
    end
end

local function enemiesNear(pos, radius)
    local out = {}
    for _, e in ipairs(Isaac.FindInRadius(pos, radius, EntityPartition.ENEMY)) do
        if validTarget(e) then out[#out + 1] = e end
    end
    return out
end

-- Where a line skill meets an enemy. League tests the ground circle under the target (its feet), and so did this mod,
-- but Isaac's camera is close to top-down: an enemy's body is drawn up the screen from its feet (flyers higher
-- still), so a beam aimed through the body passed "behind" the feet and missed. The target counts from its feet up to
-- the top of its body: a few points up that column, the one nearest the line. Returns along, side (world px).
function S.bodyLine(e, from, dir)
    local perp = Vector(-dir.Y, dir.X)
    local lift = (e.PositionOffset and e.PositionOffset.Y or 0)   -- flyers are drawn above their shadow
    local h = (e.Size or 10) * 2   -- body height on screen, about two collision radii
    local bestAlong, bestSide = 0, math.huge
    for i = 0, 3 do
        local p = e.Position + Vector(0, math.min(0, lift) * i / 3 - h * i / 3)
        local rel = p - from
        local side = math.abs(rel:Dot(perp))
        if side < bestSide then bestAlong, bestSide = rel:Dot(dir), side end
    end
    return bestAlong, bestSide
end

local function dirTo(from, to)
    local d = to - from
    if d:Length() < 0.01 then return Vector(0, 1) end
    return d:Normalized()
end

-- One-shot animation on the 3D model: anim name, playback rate, facing direction, whether moving cancels it.
-- filler: a swing or a settle (not an ability's own clip). An ability's clip is shown for at least S.abilityShown
-- before an attack clip or a step replaces it: an instant spell (Pantheon's Q thrust) let the next auto attack start
-- the same frame, so its clip never showed (scripts/smoke_test.py reports such clips as "cut:")
local function playAction(anim, rate, dir, interruptible, filler)
    local cur = S.action
    if cur and cur.ability and cur.t < S.abilityShown(cur) and anim ~= cur.anim and anim:find("attack")
        and not cur.anim:find("attack") then return end
    -- an intro clip (Quinn's spell4_idlein, Yuumi's spell4_in, Sion's spell4_runin) that a kit follows with its loop
    -- in the same moment: the loop waits for the intro to finish instead of replacing it before it was ever shown
    if cur and cur.ability and not filler and cur.t == 0 and anim ~= cur.anim and S.isIntro(cur.anim)
        and not cur.queued then
        cur.queued = { anim, rate, dir, interruptible }
        return
    end
    S.action = { anim = anim, t = 0, len = ANIM_LEN[anim] or 1, rate = rate or 1, dir = dir,
                 interruptible = interruptible, ability = not filler }
    local th = rawget(_G, "ISAACLEAGUE_TEST")   -- scripts/smoke_test.py: checks every action is actually shown
    if th then th.action(anim, S.action.len / (rate or 1)) end
end

-- League's own sounds: scripts/extract_sounds.py turns Aatrox's Wwise events into Isaac sounds (content/sounds.xml),
-- named like the League event without "Play_". A missing sound (script not run) is skipped and logged once.
local SND = {}
local function snd(name)
    if SND[name] == nil then
        local id = Isaac.GetSoundIdByName(name)
        SND[name] = (id and id > 0) and id or false
        if not SND[name] then logOnce("snd" .. name, "League sound missing (run scripts/extract_sounds.py):", name) end
    end
    return SND[name]
end
-- Isaac keeps 5 samples per sound, so League events with more variations are split into name, name__2, ...
-- (extract_sounds.py); a play picks a random group, then Isaac picks a sample in it.
local GROUPS = {}
local function pick(name)
    local g = GROUPS[name]
    if not g then
        g = {}
        local first = snd(name)
        if first then
            g[1] = first
            for i = 2, 20 do
                local id = Isaac.GetSoundIdByName(name .. "__" .. i)
                if not id or id <= 0 then break end
                g[#g + 1] = id
            end
        end
        GROUPS[name] = g
    end
    if #g == 0 then return nil end
    return g[math.random(#g)]
end
local SNDLOG = 0   -- the first plays of each session go to the log with their sound ids (sound diagnosis)
-- Champion sounds come from the native layer (native/audio.cpp plays <champ>_sfx.pak, loaded only for the running
-- champion: Isaac's sounds.xml is loaded whole at startup and can't hold every champion). Its voice ids are returned
-- negated so sndPlaying/sndStop know which side a sound is on; Isaac's sounds.xml keeps League's shared sounds.
-- League's sounds are mastered for League's own mix, where nothing else plays: through Isaac's SFX slider they came out
-- far louder than Isaac's enemies, bosses and pickups (Ryan, 2026-12-11). S.leagueVol scales every champion sound
-- and voice line; "leaguevol <percent>" in the console changes it and it is saved with the run settings.
S.leagueVol = 0.4
local function play(name, vol)
    local N = IsaacLeagueNative
    if N and N.sound then
        local v = N.sound(name, (vol or 1) * S.leagueVol)
        if v and v > 0 then return -v end
    end
    local id = pick(name)
    if id then SFX:Play(id, vol or 1, 0, false, 1) end
    if SNDLOG < 25 then
        SNDLOG = SNDLOG + 1
        log("sound", name, "id", id, "playing", id and S.sndPlaying(id), "| vanilla sounds end at",
            SoundEffect.NUM_SOUND_EFFECTS)
    end
    return id
end
function S.sndPlaying(id)
    if not id then return false end
    if id < 0 then return IsaacLeagueNative.soundplaying(-id) end
    return SFX:IsPlaying(id)
end
function S.sndStop(id)
    if not id then return end
    if id < 0 then IsaacLeagueNative.soundstop(-id) else SFX:Stop(id) end
end
-- Voice lines, one at a time like League. "2D" lines (move/attack chatter, only you hear them) never talk over
-- another line; "3D" lines (abilities, kills, death) cut off chatter but not each other. Aatrox's long move lines
-- run up to 17 s, so the check is the sound itself, not a timer.
S.VO_VOLUME = 0.6   -- the champion's voice lines, under the effects (Ryan: a little quieter than 1.0)
local function vo(name, chance, force)
    if chance and math.random() > chance then return end
    local N = IsaacLeagueNative   -- a line this champion doesn't have (Lux has no Move2DLong): stay quiet
    if N and N.soundhas and (N.soundhas(name) or 0) == 0 then return end
    local cur = S.voId
    if cur and S.sndPlaying(cur) then
        if not force and (S.voIs3D or not name:find("3D")) then return end
        S.sndStop(cur)
    end
    local id = play(name, S.VO_VOLUME)
    if id then S.voId, S.voIs3D, S.voCount = id, name:find("3D") ~= nil, (S.voCount or 0) + 1 end
end

-- League ability effects: quads textured with Aatrox's particle textures (export_hud.py packs them as fx_*), drawn
-- by the native overlay. pos is a world position (or follow = an entity), sizes in League units.
local GLOW = { 1.0, 0.38, 0.16 }    -- Aatrox's red-orange
FXL = {}
local function fx(tex, pos, o)
    o = o or {}
    FXL[#FXL + 1] = { tex = "fx_" .. tex, pos = pos, dir = o.dir or Vector(0, -1), w = o.w or 100, h = o.h or o.w or 100,
        life = math.max(1, frames(o.life or 0.4)), age = 0, a = o.a or 1, col = o.col or { 1, 1, 1 }, add = o.add and 1 or 0,
        layer = o.layer or 1, grow = o.grow or 0, fadeIn = o.fadeIn or 0, sheet = o.sheet, follow = o.follow,
        delay = frames(o.delay or 0), hold = o.hold or 0 }
end
local function tickFx()
    for i = #FXL, 1, -1 do
        local f = FXL[i]
        if f.delay > 0 then f.delay = f.delay - 1
        else
            f.age = f.age + 1
            if f.age >= f.life then table.remove(FXL, i) end
        end
    end
end

-- Aatrox's own League particle systems (native/vfx.cpp simulates and draws them; scripts/export_vfx.py exports
-- them from your League files). key is the champion's effect name (its ResourceResolver key, or a spell's hashed
-- hit-effect key). Two placements:
--   model = true: rides the champion model (and o.bone, a joint name whose turn it takes, or a list for one on each) at the model's draw scale, like League's
--                 effects bound to the champion;
--   otherwise:    stays on o.pos / o.follow (an entity) at gameplay scale, 1 League unit = LU world units, so
--                 ground areas line up with the hitboxes they show.
-- o.dir faces the effect; o.target / o.targetPos give a beam its far end; o.height is League units above ground.
-- Returns an id for vfxStop, or nil when the native layer can't draw them.
local VFX = {}                -- live world-placed effects Lua keeps in place: id -> { pos, follow, dir, target, left }
local VFX_MODEL = { scale = C.modelScale, more = {} }   -- the model's draw scale (set each render); more: id -> the ids started with it (a list of joints)
local function hasVfx() return IsaacLeagueNative ~= nil and IsaacLeagueNative.vfx ~= nil and KITS[CHAMP] ~= nil end
local function vfxYaw(d) return d and math.atan(d.X, d.Y) or 0 end   -- 0 faces the camera, pi/2 faces right
local function midHeight(e) return (e and e.Size or 10) * 1.3 / LU end   -- a target's middle, in League units
function vfx(key, o)
    if not hasVfx() then return nil end
    o = o or {}
    if o.model and not o.bone and MISSILEFX and MISSILEFX.joints then   -- where League puts it (mod/vfx_joints.lua)
        local j = (MISSILEFX.joints[CHAMP] or {})[key:lower()]
        if j then o = setmetatable({ bone = #j > 1 and j or j[1] }, { __index = o }) end
    end
    if type(o.bone) == "table" then   -- one on each joint; the first one's id stops them all
        local first
        for _, b in ipairs(o.bone) do
            local id = vfx(key, setmetatable({ bone = b }, { __index = o }))
            if not first then first = id elseif id then
                VFX_MODEL.more[first] = VFX_MODEL.more[first] or {}
                table.insert(VFX_MODEL.more[first], id)
            end
        end
        return first
    end
    local N = IsaacLeagueNative
    S.vfxCam()
    local pos = (o.follow and o.follow:Exists()) and o.follow.Position or o.pos or Vector(0, 0)
    local p = Isaac.WorldToScreen(pos)
    local scale = o.model and VFX_MODEL.scale or 1
    local flags = o.model and 1 or 0
    if not o.model and MISSILEFX and MISSILEFX[key] then flags = flags | 4 end   -- League's missile frame (VFX_MISSILE)
    local id
    local tpos = (o.target and o.target:Exists()) and o.target.Position or o.targetPos
    if tpos then
        local tp = Isaac.WorldToScreen(tpos)
        id = N.vfx(key, p.X, p.Y, vfxYaw(o.dir), scale, flags, o.height or 0, o.bone or "", tp.X, tp.Y, o.targetHeight or 0)
    else
        id = N.vfx(key, p.X, p.Y, vfxYaw(o.dir), scale, flags, o.height or 0, o.bone or "")
    end
    if not id or id <= 0 then return nil end
    if not o.model then
        VFX[id] = { pos = pos, follow = o.follow, dir = o.dir, target = o.target, targetPos = o.targetPos,
            left = frames(o.track or 6) }
    end
    return id
end
local function vfxStop(id)
    for _, m in ipairs(id and VFX_MODEL.more[id] or {}) do if hasVfx() then IsaacLeagueNative.vfxstop(m) end end
    if id and hasVfx() then IsaacLeagueNative.vfxstop(id) end
    -- its particles live on after the stop (trails, puddles): keep the system on its spot a while longer, or the
    -- leftovers stay at a fixed screen position and slide with the view when the room scrolls (Kog'Maw's E)
    if id and VFX[id] then VFX[id].left = frames(4) end
end
local function vfxKill(id)   -- gone at once, particles and all
    for _, m in ipairs(id and VFX_MODEL.more[id] or {}) do if hasVfx() then IsaacLeagueNative.vfxkill(m) end end
    if id then VFX_MODEL.more[id] = nil end
    if id and hasVfx() then IsaacLeagueNative.vfxkill(id) end
    if id then VFX[id] = nil end
end
local function tickVfx()
    for id, v in pairs(VFX) do
        v.left = v.left - 1
        if v.left <= 0 then VFX[id] = nil end
    end
end
-- each render: keep world-placed effects on their spot (rooms scroll) and on the entities they follow
-- the room's scroll for the effects (native vfx.cpp g_cam): they stay put in the room while the camera moves
function S.vfxCam()
    local N = IsaacLeagueNative
    if N and N.vfxcam then local o = Isaac.WorldToScreen(Vector(0, 0)); N.vfxcam(o.X, o.Y) end
end
local function placeVfx()
    if not hasVfx() then return end
    local N = IsaacLeagueNative
    S.vfxCam()
    for id, v in pairs(VFX) do
        if v.follow and v.follow:Exists() then v.pos = v.follow.Position end
        if v.height and N.vfxheight then N.vfxheight(id, v.height) end   -- set by a kit flying it on an arc
        local p = Isaac.WorldToScreen(v.pos)
        local tpos = (v.target and v.target:Exists()) and v.target.Position or v.targetPos
        if tpos then
            local tp = Isaac.WorldToScreen(tpos)
            N.vfxmove(id, p.X, p.Y, vfxYaw(v.dir), tp.X, tp.Y)
        else
            N.vfxmove(id, p.X, p.Y, vfxYaw(v.dir))
        end
    end
end
function mouseWorld() return Input.GetMousePosition(true) end

local function clearVfx()
    VFX, VFX_MODEL.more = {}, {}
    if hasVfx() then IsaacLeagueNative.vfxclear() end
    if IDLEFX then IDLEFX.ids = nil end   -- cleared with the rest: drawModel starts them again
end

----------------------------------------------------------------------------------------------------
-- Q: The Darkin Blade
----------------------------------------------------------------------------------------------------
local function castQ(player, aim)
    local Q = A.Q
    if A.rank.Q == 0 or Q.cd > 0 or Q.windup > 0 or A.R.cast > 0 then return end
    Q.dir = dirTo(player.Position, aim)
    Q.windup = frames(K.Q.windup)
    Q.window = 0
    S.attackTarget = nil
    local ult = A.R.active > 0
    local anim = (ult and "aatrox_ult_q" or "aatrox_ground_q") .. Q.stage
    -- played so the blade hits the ground exactly when the damage lands (0.6 s cast time)
    playAction(anim, IMPACT[anim] / 30 / K.Q.windup, Q.dir, false)
    log("Q" .. Q.stage, "rank", A.rank.Q)
    play("sfx_Aatrox_AatroxQ" .. Q.stage .. "_OnCast_all")
    -- League's telegraph (it rides with him: an E during the wind-up carries the slash along)
    vfxKill(Q.ind)
    Q.ind = vfx("Aatrox_Q_Indicator_0" .. Q.stage, { pos = player.Position, follow = player, dir = Q.dir,
        track = K.Q.windup + 2.5 })
    vo("vo_Aatrox_AatroxQ" .. (Q.stage == 1 and "" or Q.stage) .. "_cast3D", 0.6)
end

local function qHits(player)
    local Q, shape = A.Q, K.Q.shapes[A.Q.stage]
    local stage = Q.stage
    -- next stage first, so nothing that goes wrong while landing the hits can leave Q stuck on this one
    if stage < 3 then
        Q.stage, Q.window = stage + 1, frames(K.Q.window)
    else
        Q.stage, Q.cd = 1, frames(at(K.Q.cd, A.rank.Q))
    end
    local rank = A.rank.Q
    local dmg = at(K.Q.base, rank) * DMG_PER_LEAGUE + at(K.Q.ratio, rank) * ad(player)
    dmg = dmg * (1 + K.Q.ramp * (stage - 1))
    local origin, d = player.Position, Q.dir
    local perp = Vector(-d.Y, d.X)
    local hit, sweetHits = 0, 0
    local reach = shape.kind == "rect" and shape.len or (shape.dist + shape.radius)
    for _, e in ipairs(enemiesNear(origin, lu(reach) + 60)) do
        local rel = e.Position - origin
        local sweet, inside = false, false
        if shape.kind == "rect" then
            local along, side = rel:Dot(d), math.abs(rel:Dot(perp))
            inside = along >= -e.Size and along <= lu(shape.len) + e.Size and side <= lu(shape.width) / 2 + e.Size
            sweet = along >= lu(shape.sweetFrom)
        else
            local c = origin + d * lu(shape.dist)
            local dist = e.Position:Distance(c)
            inside = dist <= lu(shape.radius) + e.Size
            sweet = dist <= lu(shape.sweetInside) + e.Size
        end
        if inside then
            hit = hit + 1
            bladeHit(player, e, sweet and dmg * (1 + K.Q.sweet) or dmg, true)
            if sweet then
                knockUp(e, K.Q.knockup)
            elseif not e:IsBoss() then
                -- the edge of the blade shoves them back
                local away = shape.kind == "rect" and d or dirTo(origin + d * lu(shape.dist), e.Position)
                e.Velocity = e.Velocity + away * 7
                e:AddFreeze(EntityRef(player), 3)
            end
            sweetHits = sweetHits + (sweet and 1 or 0)
            -- League's hit effect on the target
            vfx(sweet and "Aatrox_Q_Sweet_hit_tar" or "Aatrox_Q_Hit_Tar", { follow = e, height = midHeight(e) })
        end
    end
    -- the slash landing: League's Q impact (cracked ground, the spike line, flash and dust), on his spot
    vfx("Aatrox_Q_cas" .. stage, { pos = origin, dir = d })
    game:ShakeScreen(stage == 3 and 14 or 8)
    local qn = "sfx_Aatrox_AatroxQ" .. stage .. "_OnHit_"
    if hit == 0 then play(qn .. "miss")
    elseif sweetHits > 0 then play(qn .. "sweetspot_all"); play(qn .. "sweetspot_player", 0.8)
    else play(qn .. "normal_all"); play(qn .. "normal_player", 0.8) end
    if hit > 0 then A.hitstop = sweetHits > 0 and 5 or 3 end   -- the model holds the impact pose for a moment
    if hit == 0 then
        local best, bd = nil, 1e9
        for _, e in ipairs(enemiesNear(origin, 400)) do
            local dd = e.Position:Distance(origin)
            if dd < bd then best, bd = e, dd end
        end
        if best then
            local rel = best.Position - origin
            log("Q" .. stage, "missed: nearest enemy", math.floor(bd), "px away, along", math.floor(rel:Dot(d)),
                "side", math.floor(math.abs(rel:Dot(perp))), "size", best.Size)
        else
            log("Q" .. stage, "missed: no enemy within 400 px")
        end
    else
        log("Q" .. stage, "hit", hit)
    end
end

local function updateQ(player)
    local Q = A.Q
    if Q.indKill then
        Q.indKill = Q.indKill - 1
        if Q.indKill <= 0 then vfxKill(Q.ind); Q.ind, Q.indKill = nil, nil end
    end
    if Q.windup > 0 then
        Q.windup = Q.windup - 1
        if Q.windup == 0 then
            -- the telegraph goes when the blade lands (its own flash at the impact still shows for a moment)
            Q.indKill = frames(0.2)
            qHits(player)
        end
    elseif Q.window > 0 then
        Q.window = Q.window - 1
        if Q.window == 0 then Q.stage, Q.cd = 1, frames(at(K.Q.cd, A.rank.Q)) end
    elseif Q.cd > 0 then
        Q.cd = math.max(0, Q.cd - LI.haste("Q"))
    end
end

----------------------------------------------------------------------------------------------------
-- W: Infernal Chains
----------------------------------------------------------------------------------------------------
local function castW(player, aim)
    local W = A.W
    if A.rank.W == 0 or W.cd > 0 or A.R.cast > 0 then return end
    local d = dirTo(player.Position, aim)
    W.cd = frames(at(K.W.cd, A.rank.W))
    W.missile = { pos = player.Position + d * 0, dir = d, travelled = 0, delay = frames(K.W.castTime) }
    -- League: W has no animation ("mAnimationName": "none"); he keeps running while the chain flies
    log("W rank", A.rank.W)
    play("sfx_Aatrox_AatroxW_OnCast")
    vo("vo_Aatrox_AatroxW_cast3D", 0.6)
    vfx("Aatrox_W_Cas", { model = true, dir = d })
    vfx("Aatrox_W_Hand_glow_cas", { model = true, bone = "R_Buffbone_Glb_Hand_Loc" })
end

local function wDamage(player)
    return at(K.W.base, A.rank.W) * DMG_PER_LEAGUE + K.W.ratio * ad(player)
end

local function updateW(player)
    local W = A.W
    if W.cd > 0 then W.cd = math.max(0, W.cd - LI.haste("W")) end
    local m = W.missile
    if m then
        if m.delay > 0 then
            m.delay = m.delay - 1
            m.pos = player.Position
            if m.delay == 0 then
                play("sfx_Aatrox_AatroxW_OnMissileLaunch")
                m.vfx = vfx("Aatrox_W_mis", { pos = m.pos, dir = m.dir, track = 10 })
            end
        else
            local step = perFrame(K.W.speed)
            for _ = 1, 3 do   -- sub-steps so the fast chain can't skip over small enemies
                m.pos = m.pos + m.dir * (step / 3)
                if m.vfx and VFX[m.vfx] then VFX[m.vfx].pos = m.pos end
                m.travelled = m.travelled + step / 3
                for _, e in ipairs(enemiesNear(m.pos, lu(K.W.width) + 40)) do
                    if e.Position:Distance(m.pos) <= lu(K.W.width) + e.Size then   -- mLineWidth is the radius (was halved)
                        bladeHit(player, e, wDamage(player), true)
                        local rank = A.rank.W
                        play("sfx_Aatrox_AatroxW_OnHit")
                        play("sfx_Aatrox_AatroxWChains_OnBuffActivate", 0.8)
                        vfxStop(m.vfx)
                        vfx("Aatrox_W_Hit_Tar", { follow = e, height = midHeight(e) })
                        LI.onCc(e, "slow")
                        e:AddSlowing(EntityRef(player), frames(K.W.slowTime), 1 - at(K.W.slow, rank), Color(0.6, 0.2, 0.2, 1, 0, 0, 0))
                        W.tethered = { e = e, anchor = e.Position, left = frames(K.W.tether) }
                        -- the tether zone where it caught them, and the chain from them back to its middle
                        W.tethered.zone = vfx("Aatrox_W_Core_Area", { pos = e.Position, dir = m.dir, track = K.W.tether + 3 })
                        W.tethered.beam = vfx("Aatrox_W_Beam_Tar", { follow = e, height = midHeight(e), targetPos = e.Position,
                            track = K.W.tether + 1 })
                        W.missile = nil
                        return
                    end
                end
                if not game:GetRoom():IsPositionInRoom(m.pos, 0) then vfxStop(m.vfx); W.missile = nil; return end
            end
            if m.travelled >= lu(K.W.range) then vfxStop(m.vfx); W.missile = nil end
        end
    end
    local pl = W.pull
    if pl then
        if not validTarget(pl.e) then
            W.pull = nil
        else
            local rest = pl.to - pl.e.Position
            pl.e.Position = pl.e.Position + rest / pl.left   -- an equal share of what's left each frame
            pl.e.Velocity = Vector(0, 0)
            pl.left = pl.left - 1
            if pl.left <= 0 then W.pull = nil end
        end
    end
    local t = W.tethered
    if t then
        if not validTarget(t.e) then
            vfxStop(t.beam)
            vfx("Aatrox_W_Core_End", { pos = t.anchor })
            W.tethered = nil
            return
        end
        t.left = t.left - 1
        if t.left <= 0 then
            if t.e.Position:Distance(t.anchor) <= lu(K.W.tetherRadius) then
                -- dragged back to the centre over a moment, bosses too (Ryan, 2026-12-13: they used to hold their
                -- ground, and the others jumped there in a single frame)
                W.pull = { e = t.e, to = t.anchor, left = 6 }
                bladeHit(player, t.e, wDamage(player), true)
                knockUp(t.e, 0.25)
                play("sfx_Aatrox_AatroxWBump_OnBuffActivate")
                vfx("Aatrox_W_Beam_Tar_Pull", { follow = t.e, height = midHeight(t.e), targetPos = t.anchor })
                log("W pulled")
            else
                vfx("Aatrox_W_Beam_Tar_Break", { follow = t.e, height = midHeight(t.e), targetPos = t.anchor })
            end
            vfxStop(t.beam)
            vfx("Aatrox_W_Core_End", { pos = t.anchor })
            W.tethered = nil
        end
    end
end

----------------------------------------------------------------------------------------------------
-- E: Umbral Dash (usable during Q's wind-up: the slash lands from wherever he ends up)
----------------------------------------------------------------------------------------------------
-- the grid collision a dash hands back when it ends. A walker found on GRIDCOLL_WALLS was left there by a dash that
-- never ended (the room changed under it): handing that back kept him walking over rocks, so give him ground instead.
function S.groundColl(player, gc)   -- gc: the collision kept since the dash began (flight may have ended meanwhile)
    gc = gc or player.GridCollisionClass
    if gc == EntityGridCollisionClass.GRIDCOLL_WALLS and not player.CanFly then return EntityGridCollisionClass.GRIDCOLL_GROUND end
    return gc
end
local function castE(player, aim)
    local E = A.E
    if A.rank.E == 0 or E.cd > 0 or E.dash > 0 or A.R.cast > 0 then return end
    local d = aim - player.Position
    local dist = math.max(lu(K.E.minRange), math.min(lu(K.E.range), d:Length()))
    E.dir = dirTo(player.Position, aim)
    local speed = perFrame(K.E.speed) + player.MoveSpeed * 4.5   -- League: 800 + his move speed
    E.speed = speed
    E.dash = math.max(1, math.floor(dist / speed + 0.5))
    E.cd = frames(at(K.E.cd, A.rank.E))
    S.attackTarget, S.moveTarget, S.path = S.attackTarget, nil, nil
    E.gridColl, E.entColl = S.groundColl(player), player.EntityCollisionClass
    play("sfx_Aatrox_AatroxE_OnCast")
    vo("vo_Aatrox_AatroxE_cast3D", 0.4)
    vfx("Aatrox_E_Dash", { model = true })                          -- the afterimages he leaves behind
    vfx("Aatrox_E_Dash2", { pos = player.Position, dir = E.dir })   -- the burst and streaks along the dash
    vfx("Aatrox_E_Active_buff", { model = true })
    if A.Q.windup == 0 then playAction(A.R.active > 0 and "aatrox_ult_spell_dash" or "aatrox_spell3_dash", 1, E.dir, false) end
    log("E")
end

local function updateE(player)
    local E = A.E
    if E.cd > 0 then E.cd = math.max(0, E.cd - LI.haste("E")) end
    if E.dash > 0 then
        E.dash = E.dash - 1
        -- over rocks, pits and enemies; only the room's outer walls stop him
        player.GridCollisionClass = EntityGridCollisionClass.GRIDCOLL_WALLS
        player.EntityCollisionClass = EntityCollisionClass.ENTCOLL_NONE
        player.Velocity = E.dir * E.speed
        if E.dash == 0 then
            player.Velocity = E.dir * 2
            player.GridCollisionClass = S.groundColl(player, E.gridColl or EntityGridCollisionClass.GRIDCOLL_GROUND)
            player.EntityCollisionClass = E.entColl or EntityCollisionClass.ENTCOLL_ALL
            local room = game:GetRoom()
            local coll = room:GetGridCollisionAtPos(player.Position)
            if coll ~= GridCollisionClass.COLLISION_NONE and not (player.CanFly and coll == GridCollisionClass.COLLISION_PIT) then
                player.Position = room:FindFreeTilePosition(player.Position, 0)   -- landed in a rock or pit
            end
        end
    end
end

----------------------------------------------------------------------------------------------------
-- R: World Ender
----------------------------------------------------------------------------------------------------
local function castR(player)
    local R = A.R
    if A.rank.R == 0 or R.cd > 0 or R.active > 0 then return end
    R.cd = frames(at(K.R.cd, rankR()))
    -- League: no cast time; he keeps moving while the transformation plays
    R.active, R.total = frames(K.R.duration), frames(K.R.duration)
    for _, e in ipairs(enemiesNear(player.Position, lu(K.R.fearRadius))) do
        LI.onCc(e, "stun")
        e:AddFear(EntityRef(player), frames(isChampion(e) and K.R.champFear or K.R.minionFear))
    end
    A.rFlash = 0
    game:ShakeScreen(12)
    game:Darken(0.6, 40)
    play("sfx_Aatrox_AatroxR_OnBuffActivate_all")
    play("sfx_Aatrox_AatroxR_OnBuffActivate_player", 0.8)
    vo("vo_Aatrox_AatroxR_cast3D", nil, true)
    vfx("Aatrox_R_Fear", { pos = player.Position })                 -- the shockwave that fears, at gameplay scale
    vfxStop(R.speedFx)
    R.speedFx = vfx("Aatrox_R_SpeedBuff", { model = true })
    player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_SPEED | CacheFlag.CACHE_FLYING)
    player:EvaluateItems()
    playAction("aatrox_ult_into", 1, nil, true)   -- League's Spell4 clip; moving blends out of it
    log("R rank", A.rank.R)
end

local function updateR(player)
    local R = A.R
    if R.cd > 0 then R.cd = math.max(0, R.cd - LI.haste("R")) end
    if A.rFlash then A.rFlash = A.rFlash + 1; if A.rFlash > 20 then A.rFlash = nil end end
    if R.active > 0 then
        if not R.speedFx and hasVfx() then R.speedFx = vfx("Aatrox_R_SpeedBuff", { model = true }) end
        R.active = R.active - 1
        if R.active % 10 == 0 or R.active == 0 then   -- speed decays over the first seconds
            local flags = CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_SPEED
            if R.active == 0 then
                play("sfx_Aatrox_AatroxR_end")
                vfxStop(R.speedFx); R.speedFx = nil
                flags = flags | CacheFlag.CACHE_FLYING
                local room = game:GetRoom()
                if room:GetGridCollisionAtPos(player.Position) ~= GridCollisionClass.COLLISION_NONE then
                    player.Position = room:FindFreeTilePosition(player.Position, 0)   -- R ended over a rock or pit
                end
            end
            player:AddCacheFlags(flags)
            player:EvaluateItems()
        end
    end
end

local function rSpeedBonus()
    local R = A.R
    if R.active <= 0 then return 0 end
    local rank = rankR()
    local elapsed = (R.total - R.active) / FPS
    local burst = at(K.R.msBurst, rank) * math.max(0, 1 - elapsed / K.R.msDecay)
    return at(K.R.ms, rank) + burst
end

addCallback(ModCallbacks.MC_EVALUATE_CACHE, function(_, player, flag)
    if not isAatrox(player) then return end
    local b = BASE[CHAMP]
    if flag == CacheFlag.CACHE_DAMAGE then
        -- League: the champion's AD growth per level (Aatrox +5, Pyke +2), then R's AD amp. Pyke's passive adds AD
        -- for his extra max health (14 HP : 1 AD).
        local k = kit()
        local extra = b.ad + b.adLvl * (A.level - 1) + LI.bonusAd() + (k.adBonus and k.adBonus(player) or 0)
        player.Damage = (player.Damage + extra * DMG_PER_LEAGUE) * (k.adMult and k.adMult(player) or adMult()) * LI.adMult(player)
    end
    -- League base move speed relative to Aatrox's 345 (= Isaac's speed 1.0): Pyke's 330 is 4% slower
    if flag == CacheFlag.CACHE_SPEED then player.MoveSpeed = player.MoveSpeed * b.ms / BASE.aatrox.ms * LI.msMult(b.ms) end
    if CHAMP ~= "aatrox" then
        local k = kit()
        if flag == CacheFlag.CACHE_SPEED and k.speedMult then player.MoveSpeed = player.MoveSpeed * k.speedMult(player) end
        if flag == CacheFlag.CACHE_FLYING and k.flying and k.flying(player) then player.CanFly = true end
        return
    end
    if A.R.active <= 0 then return end
    if flag == CacheFlag.CACHE_SPEED then player.MoveSpeed = player.MoveSpeed * (1 + rSpeedBonus()) end
    if flag == CacheFlag.CACHE_FLYING then player.CanFly = true end   -- R: wings, flies over rocks and pits
end, "cache")

-- Takedowns on champions (bosses / champion enemies) extend R
if ModCallbacks.MC_POST_NPC_DEATH then
    addCallback(ModCallbacks.MC_POST_NPC_DEATH, function(_, npc)
        local player = getPlayer()
        if not isAatrox(player) then return end
        local k = kit()
        if npc:IsBoss() then vo(k.killVo or "vo_" .. cname() .. "_Kill3DGeneral", 0.7) end
        if k.onKill and npc:IsEnemy() then k.onKill(player, npc) end   -- e.g. Xerath's Mana Surge cooldown
        if CHAMP == "aatrox" and A.R.active > 0 and isChampion(npc) then
            A.R.active = A.R.active + frames(K.R.extension)
            A.R.total = A.R.total + frames(K.R.extension)
        end
        -- Experience: every enemy that dies counts, scaled to the floor (S.killXp); a boss pays once, when its room
        -- is cleared (S.roomClearXp), so bosses made of many parts (Larry Jr., Gemini) don't pay per part
        if npc:IsEnemy() and not npc:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) and npc.MaxHitPoints > 0 then
            local xp = S.killXp(npc)
            if xp <= 0 then LI.onKill(npc); return end
            gainXp(player, xp)
            LI.onKill(npc)
            log("xp +" .. math.floor(xp), "from", tostring(npc.Type) .. "." .. tostring(npc.Variant), "| level", A.level, "xp",
                math.floor(A.xp) .. "/" .. xpToNext(A.level))
        end
    end, "npcDeath")
end

----------------------------------------------------------------------------------------------------
-- Passive: Deathbringer Stance (next auto: +range, %max HP damage, heals)
----------------------------------------------------------------------------------------------------
local function lerpLevel(a, b) return a + (b - a) * (charLevel() - 1) / 17 end

local function passiveReady() return A.P.cd <= 0 end

local function passiveHit(player, e)
    local bonus = lerpLevel(K.P.hpFrom, K.P.hpTo) * S.pctHp(e, e.MaxHitPoints)
    if not isChampion(e) then
        -- League caps it against monsters; Isaac's non-boss enemies are minions/monsters
        bonus = math.min(bonus, K.P.monsterCap * DMG_PER_LEAGUE * player.Damage / 3.5)
    end
    bonus = bonus * LI.amp(player, e, "physical", "auto")
    e:TakeDamage(bonus, 0, EntityRef(player), 0)
    damageNumber(e, bonus / DMG_PER_LEAGUE / C.damageScale, true)
    heal(player, bonus / (DMG_PER_LEAGUE * C.damageScale) * (isChampion(e) and K.P.heal or K.P.minionHeal))
    A.P.cd = frames(lerpLevel(K.P.cdFrom, K.P.cdTo))
    vfx("Aatrox_P_Debuff", { follow = e, height = midHeight(e) })
end

-- Whom he can attack from where he stands (Ryan, 2026-12-13 and 2026-12-24):
--  * an enemy he can walk to, or walk into range of: League's exact range. A melee champion also can't swing through
--    rocks, blocks or walls, so he walks round them; a ranged one shoots over anything within his range.
--  * an enemy with no such spot (across a one-tile pit or a sealed rock row): his attack reaches up to a tile and a
--    half further, over anything. Without that, melee champions stood at the edge and the room never cleared.
S.GAP_REACH = 60   -- world units: a 40-unit tile plus the margin he stops short of its edge
S.SPOT_MARGIN = 8  -- a spot counts as in range with this to spare (he stops within C.arriveRadius of it)

function S.passesRocks(player)   -- same rule as followPath
    local gc = player.GridCollisionClass
    return player.CanFly or gc == EntityGridCollisionClass.GRIDCOLL_WALLS or gc == EntityGridCollisionClass.GRIDCOLL_NONE
end

-- The cells he can walk to, cell -> length of the way there in cells (the costs findPath uses). Redone every 10
-- frames, when the room, his flying or his region changes, and with `fresh` when he has left the cell it started from.
function S.walkable(player, fresh)
    local room, frame, flying = game:GetRoom(), game:GetFrameCount(), S.passesRocks(player)
    local start, id = room:GetGridIndex(player.Position), game:GetLevel():GetCurrentRoomIndex()
    local w = S.walk
    if w and w.id == id and w.flying == flying and frame >= w.frame and frame - w.frame < 10 and w.cost[start]
        and not (fresh and w.start ~= start) then
        return w.cost
    end
    local flips = S.spikeCells   -- the current path's own record of the spikes: leave it alone
    refreshHazards(room)
    S.spikeCells = flips
    S.spikesOk = true
    local W, cost, done, queue, open = room:GetGridWidth(), { [start] = 0 }, {}, { start }, {}
    local function free(i)
        if open[i] == nil then open[i] = not blocked(room, i, flying) end
        return open[i]
    end
    while start >= 0 and #queue > 0 do
        local bi = 1
        for k = 2, #queue do if cost[queue[k]] < cost[queue[bi]] then bi = k end end
        local cur = table.remove(queue, bi)
        done[cur] = true
        for dy = -1, 1 do
            for dx = -1, 1 do
                local n, nx = cur + dx + dy * W, cur % W + dx
                if nx >= 0 and nx < W and not done[n] and free(n)
                    and (dx == 0 or dy == 0 or (free(cur + dx) and free(cur + dy * W))) then
                    local c = cost[cur] + ((dx ~= 0 and dy ~= 0) and 1.414 or 1)
                        + ((hazard[n] == "spikes" and not player.CanFly) and S.SPIKE_COST or 0)
                    if cost[n] == nil then queue[#queue + 1] = n end
                    if cost[n] == nil or c < cost[n] then cost[n] = c end
                end
            end
        end
    end
    S.spikesOk = false
    S.walk = { id = id, frame = frame, flying = flying, start = start, cost = cost }
    return cost
end

-- No rock, block or wall between `from` and the target's body (pits, spikes and fires don't stop a blade)
function S.swingClear(player, from, t)
    local room, flying = game:GetRoom(), S.passesRocks(player)
    local d = t.Position - from
    local len = d:Length()
    local own, first = room:GetGridIndex(t.Position), room:GetGridIndex(from)
    for x = 5, len - (t.Size or 0), 5 do
        local i = room:GetGridIndex(from + d * (x / len))
        if i >= 0 and i ~= own and i ~= first then   -- (a poop or TNT target is itself a blocked cell)
            local c = room:GetGridCollision(i)
            local solid = c == GridCollisionClass.COLLISION_WALL
                or (not flying and (c == GridCollisionClass.COLLISION_SOLID or c == GridCollisionClass.COLLISION_OBJECT))
            local g = solid and room:GetGridEntity(i)
            if solid and not (g and BREAKABLE[g:GetType()] and S.gridBroken(g)) then return false end
        end
    end
    return true
end

function S.meleeNow()
    local k = kit()
    if k.isMelee then return k.isMelee() end
    return not k.ranged
end

-- Can he attack t from the middle of the cell at p, at his normal range?
function S.spotWorks(player, t, range, p)
    return p:Distance(t.Position) <= range - S.SPOT_MARGIN and (not S.meleeNow() or S.swingClear(player, p, t))
end

-- The nearest cell he can walk to and attack t from at his normal range: its middle, or nil
function S.attackSpot(player, t, range, fresh)
    local room, cost = game:GetRoom(), S.walkable(player, fresh)
    local cell = room:GetGridIndex(t.Position)
    local W, n = room:GetGridWidth(), math.ceil(range / 40)
    local best, bestCost = nil, math.huge
    for dy = -n, n do
        for dx = -n, n do
            local i, x = cell + dx + dy * W, cell % W + dx
            if x >= 0 and x < W and cost[i] and cost[i] < bestCost then
                local p = room:GetGridPosition(i)
                if S.spotWorks(player, t, range, p) then best, bestCost = p, cost[i] end
            end
        end
    end
    return best
end

-- Where to walk to attack t when that isn't simply t itself, or nil. A melee champion walks to t if there is a way.
-- To shoot over what's between them, or to hit a flyer hovering over rocks or a pit, he goes to the nearest spot that
-- works, and sticks with it until it no longer does: choosing again every frame made him turn back and forth between
-- two ways round (Ryan, 2026-12-24).
function S.attackGoal(player, t)
    local room, range = game:GetRoom(), S.normalReach(player, t)
    local cost = S.walkable(player)
    local reachable = cost[room:GetGridIndex(t.Position)] ~= nil
    local key = type(t) == "userdata" and GetPtrHash(t) or t
    local spot = S.spot
    if spot and spot.key == key and spot.walkId == S.walk.id and cost[room:GetGridIndex(spot.pos)]
        and not (reachable and S.meleeNow()) and S.spotWorks(player, t, range, spot.pos) then
        return spot.pos
    end
    S.spot = nil
    if reachable and (S.meleeNow()
        or clearLine(room, player.Position, t.Position, S.passesRocks(player), player.Size + 4)) then return nil end
    local p = S.attackSpot(player, t, range, true)
    if p then S.spot = { key = key, walkId = S.walk.id, pos = p } end
    return p
end

-- His League range to t, centre to centre, whatever stands between them
function S.normalReach(player, t)
    local k = kit()
    local rm = S.II and S.II.rangeMult(player) or 1   -- Isaac's Range stat
    if k.range then return (lu(k.range(player, t)) + lu(LI.bonusRange(k.range(player, t)))) * rm + t.Size + player.Size end
    local r = C.autoRange
    if passiveReady() then r = r + lu(K.P.bonusRange) end
    r = r + lu(LI.bonusRange(r / lu(1)))
    return r * rm + t.Size + player.Size
end

-- How far he can attack t from right now: 0 while a melee champion has to walk round something first
function autoReach(player, t)
    local range = S.normalReach(player, t)
    if not t.Position then return range end   -- the range circle asks with no target
    local f = game:GetFrameCount()
    if S.reachFrame ~= f then S.reachFrame, S.reachCache = f, {} end
    local key = type(t) == "userdata" and GetPtrHash(t) or t
    local c = S.reachCache[key]   -- what the terrain does to his range: "normal", "blocked" or "gap"
    if c == nil then
        local near = player.Position:Distance(t.Position) <= range
        local room = game:GetRoom()
        if near and (not S.meleeNow() or S.swingClear(player, player.Position, t)
            -- standing on an attack spot, a little off its centre
            or S.swingClear(player, room:GetGridPosition(room:GetGridIndex(player.Position)), t)) then
            c = "normal"
        elseif S.walkable(player)[room:GetGridIndex(t.Position)] or S.attackSpot(player, t, range) then
            c = near and "blocked" or "normal"
        else
            c = "gap"
        end
        S.reachCache[key] = c
    end
    return c == "gap" and range + S.GAP_REACH or c == "blocked" and 0 or range
end

-- Enemies made of several hittable parts count as one target, like one big League monster (Ryan, 2026-12-24): he
-- attacks any part in range and walks only when none is. S.attackTarget is still a single part; S.trackBody moves it
-- to another part of the same body when it has to. Bosses that are really separate enemies (Gemini and the baby,
-- Sisters Vis, the Lamb and its body, Peep's loose eyes) aren't here: each of those is its own target.
S.CHAINED = {   -- parts joined by Parent / Child; several of these can share a room
    [19] = true,    -- Larry Jr., The Hollow
    [28] = true,    -- Chub, C.H.A.D., The Carrion Queen
    [62] = true,    -- Pin, Scolex, The Frail
    [239] = true,   -- Grub
    [35] = true,    -- Mr. Maw: body, neck, head
    [216] = true,   -- Swinger: body, neck, head
    [412] = true,   -- Delirium, should a form of his come in parts
}
S.ROOMWIDE = {   -- one creature whose parts sit around the room
    [45] = true,    -- Mom: a part at each door, and her foot
    [84] = true,    -- Satan's feet
    [266] = true,   -- Mama Gurdy and her hands
    [274] = true, [275] = true,   -- Mega Satan and his hands
}
S.PART_SWITCH = 60   -- world units another part must be nearer by before he walks to that one instead

-- Every part of e's body that can be attacked now, e included; nil for a single-body enemy.
function S.bodyParts(e)
    if e == nil or e.isGrid or not (S.CHAINED[e.Type] or S.ROOMWIDE[e.Type]) then return nil end
    local all = Isaac.FindByType(e.Type, -1, -1, false, false)
    local parts = {}
    if S.ROOMWIDE[e.Type] then
        for _, o in ipairs(all) do if validTarget(o) then parts[#parts + 1] = o end end
        return parts
    end
    local at, joined, linked = {}, {}, false
    for i, o in ipairs(all) do at[GetPtrHash(o)], joined[i] = i, {} end
    for i, o in ipairs(all) do
        for _, rel in ipairs({ o.Parent or false, o.Child or false, o.SpawnerEntity or false }) do
            local j = rel and at[GetPtrHash(rel)]
            if j and j ~= i then joined[i][j], joined[j][i], linked = true, true, true end
        end
    end
    if not linked then   -- the game gave no links: parts that touch belong together
        for i, o in ipairs(all) do
            for j = i + 1, #all do
                if o.Position:Distance(all[j].Position) <= o.Size + all[j].Size + 15 then
                    joined[i][j], joined[j][i] = true, true
                end
            end
        end
    end
    local first = at[GetPtrHash(e)]
    if not first then return nil end
    local seen, queue = { [first] = true }, { first }
    while #queue > 0 do
        local i = table.remove(queue)
        if validTarget(all[i]) then parts[#parts + 1] = all[i] end
        for j in pairs(joined[i]) do
            if not seen[j] then seen[j] = true; queue[#queue + 1] = j end
        end
    end
    if #all > 1 then
        logOnce("body" .. e.Type, "enemy in parts: type", e.Type, "|", #all, "in the room,", #parts, "in this body, joined by",
            linked and "links" or "touching")
    end
    return parts
end

function S.partInReach(player, e)
    return player.Position:Distance(e.Position) <= autoReach(player, e)
end

-- The part to go for: the nearest one in reach, else the one with the shortest walk. Returns part, in reach, walk.
function S.pickPart(player, parts)
    local best, bestD = nil, math.huge
    for _, e in ipairs(parts) do
        local d = player.Position:Distance(e.Position) - e.Size
        if d < bestD and S.partInReach(player, e) then best, bestD = e, d end
    end
    if best then return best, true, 0 end
    for _, e in ipairs(parts) do
        local d = S.partWalk(player, e)
        if d < bestD then best, bestD = e, d end
    end
    return best, false, bestD
end
function S.partWalk(player, e)
    local cells = S.walkable(player)[game:GetRoom():GetGridIndex(e.Position)]
    return cells and cells * 40 or 10000 + player.Position:Distance(e.Position)   -- no way there: last choice
end

-- Attack another part of the same body. A swing under way goes on: to him it's still the same target.
function S.toPart(player, e)
    local sw = S.swing
    if sw and sw.target == S.attackTarget then
        sw.target = e
        local d = e.Position - player.Position
        if d:Length() > 1 then sw.dir = d:Normalized() end
    end
    S.attackTarget = e
    if S.body then S.body.of = e end
end

-- A right-click on an enemy. On another part of the body he's already attacking, he keeps the part in reach.
function S.orderAttack(player, e)
    local t = S.attackTarget
    if validTarget(t) and not t.isGrid and not e.isGrid then
        for _, o in ipairs(S.bodyParts(t) or {}) do
            if GetPtrHash(o) == GetPtrHash(e) then
                if S.partInReach(player, e) or not S.partInReach(player, t) then S.toPart(player, e) end
                return
            end
        end
    end
    S.attackTarget = e
end

function S.trackBody(player)
    local t = S.attackTarget
    if t == nil or t.isGrid then S.body = nil; return end
    if validTarget(t) then
        local parts = S.bodyParts(t)
        S.body = parts and { of = t, parts = parts }
        if not parts or #parts < 2 or S.partInReach(player, t) then return end
        local e, near, walk = S.pickPart(player, parts)
        if near or walk + S.PART_SWITCH < S.partWalk(player, t) then S.toPart(player, e) end
        return
    end
    -- that part died: on to the rest of the body. If it only can't be hurt for now (Mom's door shut), only to a part
    -- already in reach, so he never sets off across the room on his own.
    local body = S.body
    S.body = nil
    if not body or body.of ~= t then return end
    local left = {}
    for _, o in ipairs(body.parts) do if validTarget(o) then left[#left + 1] = o end end
    if #left == 0 then return end
    local e, near = S.pickPart(player, left)
    if near or not t:Exists() or t:IsDead() then S.attackTarget = e end
end

----------------------------------------------------------------------------------------------------
-- League health. Aatrox has League HP instead of hearts: Isaac's hearts are kept full and hidden
-- (mod/resources/gfx/ui/ui_hearts.png is blank). A hit costs League HP (half a heart = 108 HP, more on later
-- floors), red hearts heal, soul/black hearts become a shield. Hits are soaked with a temporary soul heart so
-- Isaac still plays its hurt effects and gives its invincibility frames. At 0 HP Isaac's own death runs, so
-- extra lives still work.
----------------------------------------------------------------------------------------------------
local function damageScale() return 1 + 0.12 * (game:GetLevel():GetStage() - 1) end
local function heartValue(player) return BLOOD_WELL_HP * maxHp(player) / BASE[CHAMP].hp end   -- a heart heals the same share as in Isaac


-- The champion's own death: League's death sound for that champion (the first of its Death3D sound events the pak
-- has; most are _cast, some _buffactivate, a few have their own form names), League's "you died" sting and the
-- champion's death voice line. Isaac's own death scream is stopped while a champion is played (onRender).
S.DEATH_SFX = { "Death3D_cast", "death3d_cast", "Death3D_buffactivate", "Death3D_hit", "Death3D_Biped_cast",
    "Death3D_Mounted_cast", "Death3D_effigies" }
function S.deathSounds()
    if S.deathSndFrame and Isaac.GetFrameCount() - S.deathSndFrame < 120 then return end
    S.deathSndFrame = Isaac.GetFrameCount()
    local N = IsaacLeagueNative
    if N and N.soundhas then
        for _, suf in ipairs(S.DEATH_SFX) do
            local dn = "sfx_" .. cname() .. "_" .. suf
            if (N.soundhas(dn) or 0) > 0 then play(dn) break end
        end
    else
        play("sfx_" .. cname() .. "_Death3D_cast")
    end
    play("sfx_Death_Self", 0.8)   -- League's own "you died" sting
    vo("vo_" .. cname() .. "_Death3D", nil, true)
    log("death sounds for", cname())
end

addCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, function(_, ent, amount, flags, source, countdown)
    local player = ent:ToPlayer()
    if not player or not isAatrox(player) or H.dead then return nil end
    S.hurtFrame = Isaac.GetFrameCount()   -- onRender keeps drawing through the blink that follows a hit
    local k = kit()
    if k.ignoreHit and k.ignoreHit(player, amount, flags, source) then return false end
    if S.II and S.II.ignoreSelfHit(flags) then return false end   -- the champion's own Dr. Fetus / Ipecac blasts   -- e.g. Kog'Maw already dead
    if LI.blockHit(player, flags, source) then return false end   -- stasis, spell shields
    local dmg = LI.mitigate(player, amount * BLOOD_WELL_HP * damageScale(), flags, source, amount)   -- armor / magic resist from items
    if k.mitigate then dmg = k.mitigate(player, dmg, flags, source) end   -- the kit's damage reduction (Garen's Courage)
    dmg = LI.beforeDamage(player, dmg, flags)   -- magic shields, Lifeline items
    local fromShield = math.min(H.shield, dmg)
    H.shield = H.shield - fromShield
    LI.absorbed(fromShield)
    H.hp = H.hp - (dmg - fromShield)
    A.combat = frames(5)
    log("took", math.floor(dmg), "damage | hp", math.floor(H.hp), "/", math.floor(maxHp(player)))
    if k.onDamage then k.onDamage(player, dmg - fromShield) end
    LI.afterDamage(player, dmg)
    S.muteGrunt = 3   -- Isaac's own "oof": Aatrox doesn't make it
    if k.minHp then H.hp = math.max(H.hp, k.minHp(player) or 0) end   -- e.g. Tryndamere's Undying Rage
    if H.hp <= 0 and k.onLethal then   -- Kog'Maw runs on for 4 s and explodes before Isaac's death
        H.hp = 0
        if k.onLethal(player) then return false end
    end
    if H.hp <= 0 then
        H.hp, H.dead = 0, true
        if LI.onPlayerDeath then LI.onPlayerDeath() end
        S.dying = Isaac.GetFrameCount()
        S.deathSounds()
        player:AddSoulHearts(-player:GetSoulHearts())
        player:AddHearts(-(player:GetHearts() - 1))   -- this hit takes the last half heart
        return nil
    end
    player:AddSoulHearts(amount)
    H.buffer = H.buffer + amount
    return nil
end, "takeDamage", EntityType.ENTITY_PLAYER)

-- Red hearts heal League HP (hearts are always "full", so Isaac would refuse them)
local RED_HEAL = { [HeartSubType.HEART_FULL] = 2, [HeartSubType.HEART_HALF] = 1, [HeartSubType.HEART_DOUBLEPACK] = 4,
                   [HeartSubType.HEART_SCARED] = 2 }
addCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, function(_, pickup, collider)
    local player = collider:ToPlayer()
    if not player or not isAatrox(player) or pickup.Variant ~= PickupVariant.PICKUP_HEART then return nil end
    local halves = RED_HEAL[pickup.SubType]
    if not halves or pickup.Price ~= 0 then return nil end
    if H.hp >= maxHp(player) - 1 then return false end   -- full: leave it on the floor, like Isaac does
    heal(player, halves * heartValue(player))
    SFX:Play(SoundEffect.SOUND_VAMP_GULP, 1.0, 0, false, 1.0)
    pickup:Remove()
    return false
end, "pickup")

-- Spawning in, as at League's fountain: the recall arrival (Shared/Particles/teleportarrive: the blue rings, sky beam and
-- ground lights) with its "Recall_return" sound, at the start of a run and when an extra life brings him back. Champions
-- with their own arrival clip play it: Pyke's Respawn, Aatrox's recall wind-down. Kog'Maw and Xerath have none in
-- their base skin, so they just appear in the beam. (A field of S: main.lua's top level is near the 200-local limit.)
ANIM_LEN.aatrox_recall_winddown, ANIM_LEN.pyke_respawn = 3.1, 4.53
S.SPAWN_CLIP = { aatrox = "aatrox_recall_winddown", pyke = "pyke_respawn" }
function S.spawnIn(player)
    -- he isn't there until the beam lands: the model and its shadow stay hidden a moment (S.hidden)
    S.hideModel, S.hideUntil = nil, game:GetFrameCount() + 9
    vfx("League_TeleportArrive", { pos = player.Position, track = 4 })
    play("sfx_Recall_return", 0.9)
    local clip = S.SPAWN_CLIP[CHAMP]
    if clip then playAction(clip, 1, nil, true) end   -- moving cuts it short, as in League
    log("spawn in:", CHAMP, clip or "(no clip)")
end

local function syncHealth(player)
    -- Heart containers Isaac takes away (devil deals, Abaddon...) come off League max HP for good, BLOOD_WELL_HP a
    -- half heart, and the containers go back: Isaac's own hearts are only bookkeeping, and two deals on 3 containers
    -- killed the champion at full League HP. Before, a deal showed nowhere (Ryan, 2026-12-13).
    local mhNow = player:GetMaxHearts()
    if H.lastMaxHearts and mhNow < H.lastMaxHearts and not H.dead then
        local lost = H.lastMaxHearts - mhNow
        player:AddMaxHearts(lost, true)
        player:AddHearts(lost)
        local before = maxHp(player)
        H.lostMax = (H.lostMax or 0) + lost * BLOOD_WELL_HP
        local after = maxHp(player)
        H.hp = math.min(H.hp, after)
        DMGTXT[#DMGTXT + 1] = { pos = player.Position, amount = math.floor(before - after + 0.5),
            t0 = Isaac.GetFrameCount(), col = { 0.75, 0.08, 0.08 } }   -- the max HP it cost, in blood red
        log("lost", lost, "half-heart containers: max HP", math.floor(before), "->", math.floor(after))
    end
    H.lastMaxHearts = player:GetMaxHearts()
    local maxh = player:GetEffectiveMaxHearts()
    if H.dead then
        -- still standing a while after the killing blow: an extra life (or a blocked hit) brought him back
        if player:IsDead() then H.deadFrames = 0 else H.deadFrames = (H.deadFrames or 0) + 1 end
        if H.deadFrames > 45 then
            H.dead, H.hp, H.shield, H.buffer, H.deadFrames = false, maxHp(player), 0, 0, 0
            S.dying, S.action = nil, nil
            play("sfx_Respawn_respawn", 0.8)
            S.spawnIn(player)
            log("revived")
        end
        return
    end
    local soul = player:GetSoulHearts()
    if soul > 0 and maxh > 0 then
        local soaked = math.min(soul, H.buffer)
        local picked = soul - soaked
        if picked > 0 then H.shield = H.shield + picked * heartValue(player) end
        player:AddSoulHearts(-soul)
    end
    H.buffer = 0
    if player:GetHearts() < maxh then player:AddHearts(maxh - player:GetHearts()) end
    -- League HP regen per 5 s: Aatrox 3 (+0.5 per level), Pyke 7 (+0.5)
    local b = BASE[CHAMP]
    H.hp = math.min(maxHp(player), H.hp + (b.regen + b.regenLvl * (A.level - 1)) * (1 + LI.stat("regen")) / 5 * LI.healMult(true) / FPS)
end

----------------------------------------------------------------------------------------------------
-- Experience: League's curve (180 + 100n to go from level n to n+1, 18 360 in all to reach 18), paced to an Isaac
-- run instead of a League game. Each floor is worth more than the last (floor f: 900 x (0.76 + 0.24 f)), so a
-- run that goes to the Dark Room or the Chest (10 floors) reaches 18 around its final boss:
--   floor:  1  2  3  4  5   6   7   8   9   10
--   level:  3  5  7  8  10  12  13  15  16  18   (at the end of the floor)
-- Three quarters of a floor's XP comes from its enemies (paced for 20 kills a floor; real runs kill 31 to 87, so the
-- run levels faster than the table: level 17 by Mom on 2026-12-18. Ryan likes that pace, 2026-12-21), bigger enemies worth more, Isaac's
-- champion enemies double), a quarter from clearing its boss room. Earlier tuning paid every boss segment as a boss
-- and reached level 7 on the first floor.
----------------------------------------------------------------------------------------------------
-- Isaac's head top (31 points above his feet) against an Aatrox-sized champion's (184 League units of screen
-- height, x LU world units x 0.65 points per world unit x C.modelScale): about 0.94, so a champion barely shrinks
-- for Isaac's scenes now that it is drawn at his size. (It used to compare points with world units and halved Aatrox.)
S.ISAAC_HEIGHT = math.min(1, 31 / (184 * LU * 0.65 * C.modelScale))
S.ISAAC_SCENES = { "Pickup", "LiftItem", "HideItem", "UseItem", "Happy", "Sad" }   -- Isaac's player.anm2 names
S.XP = { killsPerFloor = 20, bossShare = 0.25, minibossShare = 0.08 }
-- AB+ stages 1-12: Basement, Caves, Depths, Womb (two each), Blue Womb, Sheol/Cathedral, Dark Room/Chest, Void
S.FLOOR_OF_STAGE = { 1, 2, 3, 4, 5, 6, 7, 8, 8.5, 9, 10, 10 }
function S.floorXp()
    local f = S.FLOOR_OF_STAGE[game:GetLevel():GetStage()] or 10
    return 900 * (0.76 + 0.24 * f)
end
function S.killXp(npc)
    local rt = game:GetRoom():GetType()
    if npc:IsBoss() and (rt == RoomType.ROOM_BOSS or rt == RoomType.ROOM_MINIBOSS) then return 0 end   -- the room pays
    local stage = game:GetLevel():GetStage()
    local typical = 10 + 4 * (math.min(stage, 11) - 1)   -- a usual enemy's HP on this floor (Isaac's stage HP scaling)
    local w = math.max(0.5, math.min(2.5, math.sqrt(npc.MaxHitPoints / typical)))
    if npc:IsBoss() then w = 5 end   -- a boss outside a boss room (a few rooms and challenges spawn one)
    if npc:IsChampion() then w = w * 2 end
    return S.floorXp() * (1 - S.XP.bossShare) / S.XP.killsPerFloor * w
end
-- the moment a boss or miniboss room goes from fighting to clear (not on coming back to it)
function S.roomClearXp(player)
    local room = game:GetRoom()
    local clear = room:IsClear()
    if S.xpWasClear == false and clear then
        local rt = room:GetType()
        local share = rt == RoomType.ROOM_BOSS and S.XP.bossShare or (rt == RoomType.ROOM_MINIBOSS and S.XP.minibossShare)
        if share then
            local xp = S.floorXp() * share
            gainXp(player, xp)
            log("xp +" .. math.floor(xp), "for clearing the", rt == RoomType.ROOM_BOSS and "boss" or "miniboss", "room | level",
                A.level, "xp", math.floor(A.xp) .. "/" .. xpToNext(A.level))
        end
    end
    S.xpWasClear = clear
end
function gainXp(player, xp)
    if A.level >= 18 then return end
    A.xp = A.xp + xp
    local up = false
    while A.level < 18 and A.xp >= xpToNext(A.level) do
        A.xp = A.xp - xpToNext(A.level)
        A.level = A.level + 1
        H.hp = H.hp + BASE[CHAMP].hpLvl   -- levelling up grants the new HP, as in League
        up = true
    end
    if up then
        A.levelFlash = 0
        play("sfx_levelup_levelup", 0.8)   -- League's champion level-up swirl
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        player:EvaluateItems()
        log("level up:", A.level, "| skill points", skillPoints())
        saveRun()
    end
end

----------------------------------------------------------------------------------------------------
-- Ability tooltips (shown when hovering the ability bar), with the current rank's numbers
----------------------------------------------------------------------------------------------------
local function fmt(v) return string.format(v >= 10 and "%.0f" or "%.1f", v) end

local function rankLine(k, max)
    local r = A.rank[k]
    local line = "Rank " .. r .. "/" .. max
    if canRankUp(k) then line = line .. "   (Ctrl+" .. k .. " or click the gold arrow to level up)" end
    if r == 0 then line = line .. "   Not learned yet" end
    return line
end

local function tooltips(player)
    local adNow = ad(player)
    local t = {}
    local k = kit()
    if k.tooltips then
        k.tooltips(player, t, fmt, rankLine)
        t[5] = { "Bomb", "Press D to place a bomb. You have " .. player:GetNumBombs() .. "." }
        t[6] = { "Card / Pill", "Press F to use your card or pill." }
        return t
    end
    t[0] = { "Deathbringer Stance", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(lerpLevel(K.P.cdFrom, K.P.cdTo)), fmt(100 * lerpLevel(K.P.hpFrom, K.P.hpTo))) }
    local rq = A.rank.Q
    local qd = at(K.Q.base, rq) * DMG_PER_LEAGUE + at(K.Q.ratio, rq) * adNow
    t[1] = { "The Darkin Blade", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(qd), rankLine("Q", 5), fmt(at(K.Q.cd, rq))) }
    local rw = A.rank.W
    t[2] = { "Infernal Chains", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(at(K.W.base, rw) * DMG_PER_LEAGUE + K.W.ratio * adNow), fmt(100 * at(K.W.slow, rw)), rankLine("W", 5),
        fmt(at(K.W.cd, rw))) }
    t[3] = { "Umbral Dash", string.format(
        "Passive: Aatrox heals for 16%% of the damage his abilities deal.\nActive: dashes toward the cursor, over rocks, pits and enemies. Can be used while winding up The Darkin Blade.\n%s   Cooldown %ss",
        rankLine("E", 5), fmt(at(K.E.cd, A.rank.E))) }
    local rr = rankR()
    t[4] = { "World Ender", string.format(
        "Aatrox unleashes his demonic form for 10s, fearing nearby enemies (3s, bosses 1s). He gains %s%% damage, %s%% movement speed decaying to %s%%, %s%% more healing, and flies over rocks and pits.\nKilling a boss or champion enemy extends it by 5s.\n%s   Cooldown %ss",
        fmt(100 * at(K.R.adAmp, rr)), fmt(100 * (at(K.R.ms, rr) + at(K.R.msBurst, rr))), fmt(100 * at(K.R.ms, rr)),
        fmt(100 * at(K.R.healAmp, rr)), rankLine("R", 3), fmt(at(K.R.cd, rr))) }
    t[5] = { "Bomb", "Press D to place a bomb. You have " .. player:GetNumBombs() .. "." }
    t[6] = { "Card / Pill", "Press F to use your card or pill." }
    return t
end

local KEYS = { Q = Keyboard.KEY_Q, W = Keyboard.KEY_W, E = Keyboard.KEY_E, R = Keyboard.KEY_R }
local native = IsaacLeagueNative
-- Only League characters on the select screen: the native layer patches AB+'s character wheel (see native/proxy.cpp).
-- Runs once when the mod loads, before the main menu.
if native and native.hideVanillaCharacters then
    local ok = native.hideVanillaCharacters()
    Isaac.DebugString("[IsaacLeague] vanilla characters " .. (ok and "hidden from the wheel" or "kept (patch refused)"))
end
-- Rooms are drawn higher, clear of the League HUD (on from the start, so a run's first room doesn't move)
if native and native.hudroom then native.hudroom(true) end

----------------------------------------------------------------------------------------------------
-- Pyke. Numbers from reference/league/pyke/data_json/pyke.json (patch 16.1), tooltip text from League's
-- lol.stringtable. Same mapping as Aatrox: League "champions" are Isaac's bosses and champion enemies, AD is
-- Isaac's Damage (3.5 = 60 AD), League HP per half heart = his base HP / 6. Pyke has no lethality in Isaac, so
-- the lethality parts of his scalings are 0. Hitbox widths not in the client data are marked "wiki".
----------------------------------------------------------------------------------------------------
local PKD = {   -- index [rank + 1], exactly as the bin arrays (entry 1 is rank 0)
    baseHp = 670, hpPerLevel = 110, baseAd = 62, adPerLevel = 2, autoRange = 150, hpPerAd = 14, windup = 0.19,
    -- PykeQ: tap stabs (PykeQMelee), holding throws the harpoon (PykeQRange)
    Q = { base = { 50, 100, 150, 200, 250, 300, 350 }, ratio = 0.75, cd = { 10, 10, 9.5, 9, 8.5, 8, 7.5 },
          slow = 0.9, slowTime = 1.0, minCharge = 0.5, maxCharge = 3.0, selfSlow = 0.2, pull = 500,
          minRange = 500, maxRange = 1100, growStart = 0.4, growTime = 0.6, stabRange = 400, stabWidth = 50,
          width = 70, speed = 2000 },
    W = { cd = { 14, 14, 13, 12, 11, 10, 10 }, ms = 0.45, decay = 5, duration = 5 },
    E = { base = { 100, 100, 150, 200, 250, 300, 350 }, ratio = 1.0, cd = { 15, 15, 14, 13, 12, 11, 11 }, stun = 1.25,
          range = 550, dashTime = 0.3, width = 110, speed = 3000, returnDelay = 1.0 },   -- dashTime, returnDelay: wiki
    R = { cd = { 115, 100, 85, 70 }, range = 750, radius = 250, armWidth = 140, delay = 0.5, recast = 20,
          reduced = 0.5 },   -- armWidth: wiki
    P = { one = 0.09, many = 0.40, nearby = 800, capBase = 80, capPerBonusAd = 8 },
    -- mana (pyke.json arBase/arPerLevel/arBaseStaticRegen/arRegenPerLevel; spell "mana" arrays start at rank 1)
    mana = { base = 415, perLevel = 50, regen = 1.6, regenPerLevel = 0.2,
             Q = { 70, 75, 80, 85, 90, 95 }, W = { 65 }, E = { 40 }, R = { 100 } },
}
PY.D = PKD

function PY.maxMana() return PKD.mana.base + PKD.mana.perLevel * (charLevel() - 1) + LI.itemMana() end
function PY.manaCost(k) local t = PKD.mana[k]; return t[math.min(#t, math.max(1, A.rank[k]))] * LI.costMult() end
-- League refuses a cast you can't pay for; the cost is taken when the cast goes off
function PY.canPay(k) return (A.PK.mana or 0) >= PY.manaCost(k) end
function PY.pay(k) A.PK.mana = math.max(0, (A.PK.mana or 0) - PY.manaCost(k)) end

function PY.reset()
    A.PK = { Q = { cd = 0 }, W = { cd = 0, camo = 0, ms = 0 }, E = { cd = 0, dash = 0 }, R = { cd = 0, recast = 0 },
             grey = 0, regen = false, mana = PY.maxMana() }
end

function PY.baseAd() return PKD.baseAd + PKD.adPerLevel * (charLevel() - 1) end
function PY.bonusAd(player) return math.max(0, ad(player) / DMG_PER_LEAGUE - PY.baseAd()) end
-- his passive: extra max health (Isaac heart containers past the starting 3) becomes AD, 14 HP : 1 AD
function PY.heartAd(player) return math.max(0, player:GetMaxHearts() - 6) * BLOOD_WELL_HP / PKD.hpPerAd end
function PY.camo() return A.PK and A.PK.W.camo > 0 end
function PY.busy() local P = A.PK; return P.E.dash > 0 or P.R.strike ~= nil or P.Q.charge ~= nil end
function PY.locked() local P = A.PK; return P.E.dash > 0 or P.R.strike ~= nil end

local function pdmg(base, ratio, player)   -- League physical damage in Isaac units (before C.damageScale)
    return (base + ratio * PY.bonusAd(player)) * DMG_PER_LEAGUE
end

local function pykeVo(name, chance)
    if PY.camo() and (name == "vo_Pyke_PykeQMelee_cast3D" or name == "vo_Pyke_PykeQRange_cast3D") then
        name = "vo_Pyke_PykeQ_stealthExit3D"
    end
    vo(name, chance)
end

function PY.breakCamo(player)
    local W = A.PK.W
    if W.camo > 0 then
        W.camo = 0
        play("sfx_Pyke_PykeW_buffdeactivate_selfonly", 0.7)
        PY.camoFx(false)
    end
end
-- camouflage look: League's ring around him and the glowing eyes, on while camouflaged
function PY.camoFx(on)
    local W = A.PK.W
    for _, id in ipairs(W.fx or {}) do vfxStop(id) end
    W.fx = nil
    if on then
        W.fx = { vfx("Pyke_Camo_Ring", { model = true }),
                 vfx("Pyke_W_EyeGlow", { model = true, bone = "C_Buffbone_Glb_Head_Loc" }) }
    end
end

-- League's R threshold: 250 at level 6, +40 per level 7-9, +30 10-11, +20 12-16, +10 17-18; plus 80% bonus AD
function PY.rThreshold(player)
    local v = 250
    for l = 7, charLevel() do v = v + (l <= 9 and 40 or (l <= 11 and 30 or (l <= 16 and 20 or 10))) end
    return v + 0.8 * PY.bonusAd(player)
end

function PY.maxStore(player) return PKD.P.capBase + PKD.P.capPerBonusAd * PY.bonusAd(player) end

-- Q range while charging: the stab's 400 until 0.4 s, then the harpoon's 500 growing to 1100 by 1 s
function PY.qRange(charge)
    local t = charge / FPS
    if t < PKD.Q.minCharge then return PKD.Q.stabRange end
    local g = math.max(0, math.min(1, (t - PKD.Q.growStart) / PKD.Q.growTime))
    return PKD.Q.minRange + (PKD.Q.maxRange - PKD.Q.minRange) * g
end

-- width is League's mLineWidth: the distance from the line's centre to its edge (half the wiki's width)
local function firstInLine(from, dir, len, width)
    local best, bestD
    for _, e in ipairs(enemiesNear(from, len + 40)) do
        if not e.isGrid then
            local rel = e.Position - from
            local along = rel:Dot(dir)
            local side = math.abs(rel.X * dir.Y - rel.Y * dir.X)
            if along > -e.Size and along <= len + e.Size and side <= width + e.Size then
                if isChampion(e) then along = along - 1000 end   -- "preferring champions"
                if not bestD or along < bestD then best, bestD = e, along end
            end
        end
    end
    return best
end

local function slowE(player, e, sec, amount)
    LI.onCc(e, "slow")
    e:AddSlowing(EntityRef(player), frames(sec), 1 - amount, Color(0.3, 0.45, 0.5, 1, 0, 0, 0))
end

local function speedCache(player)
    player:AddCacheFlags(CacheFlag.CACHE_SPEED)
    player:EvaluateItems()
end

----------------------------------------------------------------------------------------------------
-- Pyke Q: Bone Skewer. Hold Q to charge (he slows 20%), release: under 0.5 s stabs, longer throws the harpoon.
----------------------------------------------------------------------------------------------------
function PY.qStart(player)
    local Q = A.PK.Q
    if A.rank.Q == 0 or Q.cd > 0 or Q.charge or PY.locked() or not PY.canPay("Q") then return end
    PY.pay("Q")
    Q.charge = 0
    S.swing = nil
    if S.action and S.action.interruptible then S.action = nil end   -- straight into the charge pose
    Q.snd = play("sfx_Pyke_PykeQ_OnCast", 0.8)   -- stops when the charge ends (qRelease)
    -- League's charge glow on Pyke (the _Avatar one is what Pyke's own player sees)
    Q.fx = { vfx("Pyke_Q_Channel", { model = true }), vfx("Pyke_Q_Channel_Avatar", { model = true }) }
    speedCache(player)
end

local function qRelease(player, aim, cancelled)
    local Q = A.PK.Q
    local charge = Q.charge or 0
    Q.charge = nil
    for _, id in ipairs(Q.fx or {}) do vfxStop(id) end
    Q.fx = nil
    if Q.snd then S.sndStop(Q.snd); Q.snd = nil end
    speedCache(player)
    Q.cd = frames(at(PKD.Q.cd, A.rank.Q))
    play("sfx_Pyke_PykeQ_buffdeactivate", 0.6)
    if cancelled then log("Pyke Q channel ran out"); return end
    local dir = dirTo(player.Position, aim)
    PY.breakCamo(player)
    if charge / FPS < PKD.Q.minCharge then
        Q.stab = { left = 4, dir = dir }
        vfx("Pyke_Passive_QMelee_ThrustImpact", { pos = player.Position + dir * lu(PKD.Q.stabRange * 0.6), dir = dir })
        playAction("pyke_spell1_short_hit", 1, dir, false)
        play("sfx_Pyke_PykeQMelee_OnCast")
        pykeVo("vo_Pyke_PykeQMelee_cast3D", 0.5)
    else
        local range = lu(PY.qRange(charge))
        Q.hook = { pos = player.Position, dir = dir, left = range, back = false, speed = perFrame(PKD.Q.speed) }
        -- PykeQRange's missile (mMissileEffectKey Pyke_Q_ranged_mis) and the rope back to Pyke (Pyke_Hook_Beam)
        Q.hook.mis = vfx("Pyke_Q_ranged_mis", { pos = player.Position, dir = dir, height = 100, track = 600 })
        Q.hook.rope = vfx("Pyke_Hook_Beam", { follow = player, height = 100, targetPos = player.Position,
            targetHeight = 100, track = 600 })
        playAction("pyke_spell1_long_hook", 1, dir, false)
        play("sfx_Pyke_PykeQRange_OnMissileCast")
        pykeVo("vo_Pyke_PykeQRange_cast3D", 0.5)
    end
    log("Pyke Q", charge / FPS < PKD.Q.minCharge and "stab" or "hook", "charge", string.format("%.2f", charge / FPS))
end

local function qHit(player, e, ranged)
    bladeHit(player, e, pdmg(at(PKD.Q.base, A.rank.Q), PKD.Q.ratio, player), true)
    if not e.isGrid and e:Exists() then slowE(player, e, PKD.Q.slowTime, PKD.Q.slow) end
    if not e.isGrid then
        vfx(ranged and "Pyke_Q_Hit_Ranged_tar" or "Pyke_Q_Hit_tar", { follow = e, height = midHeight(e), track = 30 })
        if not e:IsBoss() or not ranged then
            vfx("Pyke_Q_Root_tar", { follow = e, track = frames(PKD.Q.slowTime) })   -- the slow on the target
        end
    end
end
-- keep the harpoon's missile and rope on the hook as it flies (world effects only track what Lua tells them)
local function placeHook(player, hk)
    local m = hk.mis and VFX[hk.mis]
    if m then m.pos, m.dir, m.left = hk.pos, hk.back and (player.Position - hk.pos):Normalized() or hk.dir, 2 end
    local r = hk.rope and VFX[hk.rope]
    if r then r.targetPos, r.left = hk.pos, 2 end
end

local function updatePykeQ(player)
    local Q = A.PK.Q
    if Q.cd > 0 then Q.cd = math.max(0, Q.cd - LI.haste("Q")) end
    if Q.charge then
        Q.charge = Q.charge + 1
        if Q.charge > frames(PKD.Q.maxCharge) then qRelease(player, player.Position, true) end
    end
    if Q.stab then
        Q.stab.left = Q.stab.left - 1
        if Q.stab.left <= 0 then
            local e = firstInLine(player.Position, Q.stab.dir, lu(PKD.Q.stabRange), lu(PKD.Q.stabWidth))
            if e then qHit(player, e, false); play("sfx_Pyke_PykeQMelee_hit") end
            Q.stab = nil
        end
    end
    local H_ = Q.hook
    if H_ then
        if not H_.back then
            local step = math.min(H_.speed, H_.left)
            local e = firstInLine(H_.pos, H_.dir, step, lu(PKD.Q.width))
            H_.pos = H_.pos + H_.dir * step
            H_.left = H_.left - step
            if e then
                qHit(player, e, true)
                H_.hit = true
                play(isChampion(e) and "sfx_Pyke_PykeQRange_hit_champion" or "sfx_Pyke_PykeQRange_hit_nonchampion")
                if not e:IsBoss() then   -- pulled 500 units toward him (bosses hold their ground, as with Aatrox's W)
                    local d = dirTo(e.Position, player.Position)
                    local dist = math.min(lu(PKD.Q.pull), math.max(0, e.Position:Distance(player.Position) - player.Size - e.Size - 4))
                    Q.pull = { e = e, dir = d, left = 8, step = dist / 8 }
                end
                H_.back, H_.pos = true, e.Position
            elseif H_.left <= 0 then
                H_.back = true
            end
        else
            local d = player.Position - H_.pos
            if d:Length() <= H_.speed then
                Q.hook = nil
                vfxStop(H_.mis); vfxStop(H_.rope)
                if H_.hit then vfx("Pyke_Q_Ranged_Resolve", { model = true }) end
            else H_.pos = H_.pos + d:Normalized() * H_.speed end
        end
        if Q.hook then placeHook(player, H_) end
    end
    local pl = Q.pull
    if pl then
        if pl.e:Exists() and not pl.e:IsDead() then
            pl.e.Position = pl.e.Position + pl.dir * pl.step
            pl.e.Velocity = Vector(0, 0)
            if Q.hook then Q.hook.pos = pl.e.Position end
        end
        pl.left = pl.left - 1
        if pl.left <= 0 then Q.pull = nil end
    end
end

----------------------------------------------------------------------------------------------------
-- Pyke W: Ghostwater Dive. Camouflage and 45% move speed decaying over 5 s. Isaac's enemies can't lose sight
-- of you, so camouflaged Pyke confuses the ones that aren't bosses (they wander instead of chasing).
----------------------------------------------------------------------------------------------------
function PY.castW(player)
    local W = A.PK.W
    if A.rank.W == 0 or W.cd > 0 or PY.locked() or not PY.canPay("W") then return end
    PY.pay("W")
    W.cd = frames(at(PKD.W.cd, A.rank.W))
    W.camo, W.ms = frames(PKD.W.duration), frames(PKD.W.decay)
    play("sfx_Pyke_PykeW_buffactivate")
    play("sfx_Pyke_PykeW_buffactivate_selfonly", 0.6)
    vo("vo_Pyke_PykeW_cast2D", 0.5)
    vfx("Pyke_W_Enter_Enemy", { pos = player.Position })   -- the dive splash (what the room sees)
    PY.camoFx(true)
    if not S.action then playAction("pyke_spell2_enter", 1, nil, true) end
    speedCache(player)
    log("Pyke W rank", A.rank.W)
end

local function updatePykeW(player)
    local W = A.PK.W
    if W.cd > 0 then W.cd = math.max(0, W.cd - LI.haste("W")) end
    if W.ms > 0 then
        W.ms = W.ms - 1
        if W.ms % 6 == 0 then speedCache(player) end
    end
    if W.camo > 0 then
        W.camo = W.camo - 1
        if W.camo % 10 == 0 then
            for _, e in ipairs(enemiesNear(player.Position, 2000)) do
                local npc = e.ToNPC and e:ToNPC()
                if npc and not npc:IsBoss() then npc:AddConfusion(EntityRef(player), 14, false) end
            end
        end
        if W.camo == 0 then play("sfx_Pyke_PykeW_buffdeactivate_selfonly", 0.7); PY.camoFx(false) end
    end
end
function PY.wSpeed()
    local W = A.PK.W
    if not W or W.ms <= 0 then return 0 end
    return PKD.W.ms * W.ms / frames(PKD.W.decay)
end

----------------------------------------------------------------------------------------------------
-- Pyke E: Phantom Undertow. Dashes 550 units; the phantom he leaves behind returns to him after a moment,
-- stunning and damaging every enemy it passes through (League hits champions only; widened so it works on
-- Isaac's monsters).
----------------------------------------------------------------------------------------------------
function PY.castE(player, aim)
    local E = A.PK.E
    if A.rank.E == 0 or E.cd > 0 or PY.locked() or not PY.canPay("E") then return end
    PY.pay("E")
    E.dir = dirTo(player.Position, aim)
    E.dash = math.max(1, frames(PKD.E.dashTime))
    E.speed = lu(PKD.E.range) / E.dash
    E.cd = frames(at(PKD.E.cd, A.rank.E))
    E.phantom = { pos = player.Position, wait = frames(PKD.E.returnDelay), hit = {} }
    E.gridColl, E.entColl = S.groundColl(player), player.EntityCollisionClass
    S.moveTarget, S.path, S.swing = nil, nil, nil
    if A.PK.Q.charge then A.PK.Q.charge = nil; speedCache(player) end
    local wasCamo = PY.camo()
    PY.breakCamo(player)
    play("sfx_Pyke_PykeE_OnCast")
    play("sfx_Pyke_PykeE_clone_charge", 0.6)
    if wasCamo then vo("vo_Pyke_PykeE_stealthExit3D", 0.6) end
    -- where the phantom waits, and the line it will race back along
    E.phantom.fx = vfx("Pyke_E_Start", { pos = player.Position, dir = E.dir, track = 600 })
    E.phantom.beam = vfx("Pyke_E_beam", { pos = player.Position, height = 50, target = player, targetHeight = 50, track = 600 })
    vfx("Pyke_E_Cas", { model = true })
    playAction("pyke_spell3", 1, E.dir, false)
    log("Pyke E rank", A.rank.E)
end

local function updatePykeE(player)
    local E = A.PK.E
    if E.cd > 0 then E.cd = math.max(0, E.cd - LI.haste("E")) end
    if E.dash > 0 then
        E.dash = E.dash - 1
        player.GridCollisionClass = EntityGridCollisionClass.GRIDCOLL_WALLS
        player.EntityCollisionClass = EntityCollisionClass.ENTCOLL_NONE
        player.Velocity = E.dir * E.speed
        if E.dash == 0 then
            player.Velocity = Vector(0, 0)
            player.GridCollisionClass = S.groundColl(player, E.gridColl or EntityGridCollisionClass.GRIDCOLL_GROUND)
            player.EntityCollisionClass = E.entColl or EntityCollisionClass.ENTCOLL_ALL
            local room = game:GetRoom()
            local coll = room:GetGridCollisionAtPos(player.Position)
            if coll ~= GridCollisionClass.COLLISION_NONE and not (player.CanFly and coll == GridCollisionClass.COLLISION_PIT) then
                player.Position = room:FindFreeTilePosition(player.Position, 0)
            end
            vfx("Pyke_E_land", { pos = player.Position })
        end
    end
    local ph = E.phantom
    if ph then
        if ph.wait > 0 then
            ph.wait = ph.wait - 1
            local b = ph.beam and VFX[ph.beam]
            if b then b.left = 2 end
            local m = ph.fx and VFX[ph.fx]
            if m then m.left = 2 end
            if ph.wait == 0 then
                play("sfx_Pyke_PykeEMissile_missilelaunch")
                vfxStop(ph.fx)
                ph.fx = vfx("Pyke_E_Mis", { pos = ph.pos, dir = (player.Position - ph.pos):Normalized(), height = 50, track = 600 })
            end
        else
            local d = player.Position - ph.pos
            local step = perFrame(PKD.E.speed)
            local len = d:Length()
            local dir = len > 0.01 and d * (1 / len) or Vector(0, 1)
            local seg = math.min(step, len)
            for _, e in ipairs(enemiesNear(ph.pos, seg + lu(PKD.E.width))) do
                local h = GetPtrHash(e)
                if not e.isGrid and not ph.hit[h] then   -- Ryan: E stuns every enemy (League: champions only)
                    local rel = e.Position - ph.pos
                    local along = rel:Dot(dir)
                    if along >= -e.Size and along <= seg + e.Size
                            and math.abs(rel.X * dir.Y - rel.Y * dir.X) <= lu(PKD.E.width) + e.Size then   -- mLineWidth: centre to edge
                        ph.hit[h] = true
                        bladeHit(player, e, pdmg(at(PKD.E.base, A.rank.E), PKD.E.ratio, player), true)
                        if e:Exists() then LI.onCc(e, "stun"); e:AddFreeze(EntityRef(player), frames(PKD.E.stun)) end
                        play("sfx_Pyke_PykeEMissile_hit")
                        vfx("Pyke_E_Tar", { follow = e, height = midHeight(e), track = frames(PKD.E.stun) })
                    end
                end
            end
            ph.dir = dir
            ph.pos = ph.pos + dir * seg
            local m = ph.fx and VFX[ph.fx]
            if m then m.pos, m.dir, m.left = ph.pos, dir, 2 end
            local b = ph.beam and VFX[ph.beam]
            if b then b.pos, b.left = ph.pos, 2 end
            if len <= step then
                E.phantom = nil
                vfxStop(ph.fx); vfxStop(ph.beam)
                vfx("Pyke_E_land_tar", { model = true })
                play("sfx_Pyke_PykeEMissile_return", 0.7)
                if not S.action then playAction("pyke_spell3_hit", 1, nil, true) end
            end
        end
    end
end

----------------------------------------------------------------------------------------------------
-- Pyke R: Death From Below. After a moment, strikes in an X: champions under the threshold are executed and he
-- blinks to them; everyone else takes half the threshold as damage. A champion dying in the X lets him recast
-- it for free within 20 s.
----------------------------------------------------------------------------------------------------
function PY.rTarget(player, aim)
    local d = aim - player.Position
    local r = lu(PKD.R.range)
    if d:Length() > r then d = d:Normalized() * r end
    return player.Position + d
end

function PY.castR(player, aim)
    local R = A.PK.R
    if A.rank.R == 0 or PY.locked() or (R.cd > 0 and R.recast <= 0) then return end
    if R.recast <= 0 then   -- the free recast after a kill costs nothing
        if not PY.canPay("R") then return end
        PY.pay("R")
    end
    if A.PK.Q.charge then A.PK.Q.charge = nil; speedCache(player) end
    local pos = PY.rTarget(player, aim)
    R.strike = { pos = pos, left = frames(PKD.R.delay), recast = R.recast > 0 }
    R.recast = 0
    PY.breakCamo(player)
    S.moveTarget, S.path, S.swing = nil, nil, nil
    play("sfx_Pyke_PykeR_cast")
    play("sfx_Pyke_PykeR_cast_selfonly", 0.6)
    if hasVfx() then R.strike.fx = vfx("Pyke_R_GroundIndicator", { pos = pos, track = frames(PKD.R.delay) + 2 })
    else fx("r_indicator_ground", pos, { w = PKD.R.radius * 2.2, life = PKD.R.delay + 0.15, layer = 0, col = { 1, 0.35, 0.3 } }) end
    playAction("pyke_spell4", 1, dirTo(player.Position, pos), false)
    log("Pyke R", R.strike.recast and "(recast)" or "", "threshold", math.floor(PY.rThreshold(player)))
end

local function inX(center, e)
    local rel = e.Position - center
    if rel:Length() > lu(PKD.R.radius) + e.Size then return false end
    local s2 = 0.70710678
    for _, a in ipairs({ Vector(s2, s2), Vector(s2, -s2) }) do
        if math.abs(rel.X * a.Y - rel.Y * a.X) <= lu(PKD.R.armWidth) / 2 + e.Size then return true end
    end
    return false
end

local function rStrike(player, st)
    local R = A.PK.R
    local T = PY.rThreshold(player)
    local hpUnit = DMG_PER_LEAGUE * C.damageScale   -- Isaac HP per League HP
    local executed, champDied, hitAny = nil, false, false
    for _, e in ipairs(enemiesNear(st.pos, lu(PKD.R.radius) + 60)) do
        if not e.isGrid and inX(st.pos, e) then
            hitAny = true
            if isChampion(e) and e.HitPoints / hpUnit <= T then
                damageNumber(e, e.HitPoints / hpUnit, true)
                e:TakeDamage(e.HitPoints + 10, 0, EntityRef(player), 0)
                executed, champDied = executed or e, true
                play("sfx_Pyke_PykeR_execute_enemy_target")
                vfx("Pyke_R_execute_Hit_tar", { pos = e.Position, height = midHeight(e) })
                vfx("Pyke_R_Gold", { pos = e.Position })
            else
                bladeHit(player, e, T * PKD.R.reduced * DMG_PER_LEAGUE, true)
                vfx("Pyke_R_Hit_tar", { follow = e, height = midHeight(e), track = 20 })
                if isChampion(e) and (e:IsDead() or e.HitPoints <= 0) then champDied = true end
            end
        end
    end
    play(hitAny and "sfx_Pyke_PykeR_hitlocation_enemy" or "sfx_Pyke_PykeR_hitlocation_noenemy")
    vfxStop(st.fx)
    vfx("Pyke_R_TarBig", { pos = st.pos })
    game:ShakeScreen(6)
    if executed then
        vfx("Pyke_R_Teleport", { pos = player.Position })
        player.Position = executed.Position   -- "teleporting to" the executed target
        vfx("Pyke_R_TarBig_teleport", { pos = player.Position })
        vo("vo_Pyke_RExecuteEnemy2D", 0.8)
        playAction("pyke_spell4_hit", 1, nil, false)
    end
    if champDied then
        R.recast = frames(PKD.R.recast)
        play("sfx_Pyke_PykeR_kill_reset_selfonly", 0.8)
    else
        R.cd = frames(at(PKD.R.cd, math.max(1, A.rank.R)))
    end
end

local function updatePykeR(player)
    local R = A.PK.R
    if R.cd > 0 then R.cd = math.max(0, R.cd - LI.haste("R")) end
    if R.recast > 0 then
        R.recast = R.recast - 1
        if R.recast == 0 then R.cd = frames(at(PKD.R.cd, math.max(1, A.rank.R))) end
    end
    local st = R.strike
    if st then
        st.left = st.left - 1
        if st.left <= 0 then R.strike = nil; rStrike(player, st) end
    end
end

----------------------------------------------------------------------------------------------------
-- Pyke passive: Gift of the Drowned Ones. Stores 9% of damage taken (40% with more than one enemy nearby), up
-- to 80 + 8 per bonus AD; while unseen (camouflaged, or nothing left alive in the room) he regenerates it.
----------------------------------------------------------------------------------------------------
function PY.onDamage(player, leagueDmg)
    local near = #enemiesNear(player.Position, lu(PKD.P.nearby))
    local P = A.PK
    P.grey = math.min(PY.maxStore(player), P.grey + leagueDmg * (near > 1 and PKD.P.many or PKD.P.one))
end

local function roomHasEnemies()
    for _, e in ipairs(Isaac.GetRoomEntities()) do
        if e:IsActiveEnemy(false) and e:IsVulnerableEnemy() and not e:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then return true end
    end
    return false
end

local function updatePykePassive(player)
    local P = A.PK
    if P.grey <= 0 then P.regen = false; return end
    local unseen = PY.camo() or (game:GetFrameCount() % 15 == 0 and not roomHasEnemies()) or (P.regen and not roomHasEnemies())
    if PY.camo() then unseen = true end
    if unseen then
        if not P.regen then
            P.regen = true
            play("sfx_Pyke_PykePassive_heal_start", 0.7)
            vfx("Pyke_Passive_Heal", { model = true })
        end
        local amt = math.min(P.grey, math.max(25, P.grey * 0.6) / FPS)
        P.grey = P.grey - amt
        heal(player, amt)
    else
        P.regen = false
    end
end

function PY.newRoom(player)   -- nothing in flight carries over to the next room
    local P = A.PK
    if P.E.dash > 0 and player then
        player.GridCollisionClass = S.groundColl(player, P.E.gridColl or EntityGridCollisionClass.GRIDCOLL_GROUND)
        player.EntityCollisionClass = P.E.entColl or EntityCollisionClass.ENTCOLL_ALL
    end
    P.E.dash, P.E.phantom, P.Q.hook, P.Q.pull, P.Q.stab, P.R.strike = 0, nil, nil, nil, nil, nil
    P.Q.fx, P.W.fx = nil, nil   -- the new room clears every effect
    if P.W.camo > 0 then PY.camoFx(true) end
    if P.Q.charge then P.Q.charge = nil; if player then speedCache(player) end end
end

function PY.tick(player)
    local mx = PY.maxMana()
    if A.PK.mana == nil then A.PK.mana = mx end
    if A.PK.manaMax and mx > A.PK.manaMax then A.PK.mana = A.PK.mana + (mx - A.PK.manaMax) end   -- level up adds the gain
    A.PK.manaMax = mx
    A.PK.mana = math.min(mx, A.PK.mana + (PKD.mana.regen + PKD.mana.regenPerLevel * (charLevel() - 1)) * LI.manaRegenMult() / FPS)
    updatePykeQ(player)
    updatePykeW(player)
    updatePykeE(player)
    updatePykeR(player)
    updatePykePassive(player)
end

----------------------------------------------------------------------------------------------------
-- Pyke input: Q is held to charge and released to throw; E and R show their indicator while held and cast on
-- release (League quick cast with indicator); W casts on press.
----------------------------------------------------------------------------------------------------
function PY.keys(player, ci, aim)
    local Q = A.PK.Q
    local qDown = Input.IsButtonPressed(KEYS.Q, ci)
    if qDown and not S.keyDown.Q then PY.qStart(player) end
    if not qDown and S.keyDown.Q and Q.charge then qRelease(player, aim, false) end
    S.keyDown.Q = qDown
    local wDown = Input.IsButtonPressed(KEYS.W, ci)
    if wDown and not S.keyDown.W then PY.castW(player) end
    S.keyDown.W = wDown
    for _, k in ipairs({ "E", "R" }) do
        local down = Input.IsButtonPressed(KEYS[k], ci)
        if down and not S.keyDown[k] and S.learned(k) then S.aiming = k end
        if not down and S.keyDown[k] and S.aiming == k then
            S.aiming = nil
            if k == "E" then PY.castE(player, aim) else PY.castR(player, aim) end
        end
        S.keyDown[k] = down
    end
    if S.aiming and Input.IsMouseBtnPressed(Mouse.MOUSE_BUTTON_RIGHT) then S.aiming = nil end
end

----------------------------------------------------------------------------------------------------
-- Pyke look, HUD and indicators
----------------------------------------------------------------------------------------------------
function PY.locomotion(moving, speed)
    if PY.camo() then return moving and "pyke_spell2_move" or "pyke_spell2_idle", 339.1 end
    if moving then return (speed > 505 and "pyke_run_haste" or "pyke_run_base"), (speed > 505 and 297.7 or 339.1) end
    return "pyke_idle1", 339.1
end

function PY.slots(player, slot, cdSec, flags)
    local P = A.PK
    slot(0, "icon_passive", 0, 1, P.regen and 1 or 0, P.grey >= 1 and tostring(math.floor(P.grey)) or "", 0, 0)
    slot(1, "icon_q", cdSec(P.Q.cd, "Q"), at(PKD.Q.cd, A.rank.Q), flags("Q", P.Q.charge and 1 or 0), "", A.rank.Q, 5)
    slot(2, "icon_w", cdSec(P.W.cd, "W"), at(PKD.W.cd, A.rank.W), flags("W", P.W.camo > 0 and 1 or 0), "", A.rank.W, 5)
    slot(3, "icon_e", cdSec(P.E.cd, "E"), at(PKD.E.cd, A.rank.E), flags("E"), "", A.rank.E, 5)
    local recast = P.R.recast > 0
    slot(4, "icon_r", recast and 0 or cdSec(P.R.cd, "R"), at(PKD.R.cd, math.max(1, A.rank.R)), flags("R", recast and 1 or 0),
        recast and string.format("%.0f", P.R.recast / FPS) or "", A.rank.R, 3)
end

function PY.tooltips(player, t, fmt, rankLine)
    local bonus = PY.bonusAd(player)
    t[0] = { "Gift of the Drowned Ones", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(PY.maxStore(player)), fmt(PY.heartAd(player))) }
    local rq = A.rank.Q
    local qd = at(PKD.Q.base, rq) + PKD.Q.ratio * bonus
    t[1] = { "Bone Skewer", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(qd), fmt(qd), rankLine("Q", 5), fmt(at(PKD.Q.cd, rq))) }
    local rw = A.rank.W
    t[2] = { "Ghostwater Dive", string.format(
        "Pyke gains Camouflage and 45%% Move Speed decaying over 5 seconds. Enemies that aren't bosses lose track of him.\n%s   Cooldown %ss",
        rankLine("W", 5), fmt(at(PKD.W.cd, rw))) }
    local re = A.rank.E
    t[3] = { "Phantom Undertow", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(at(PKD.E.base, re) + PKD.E.ratio * bonus), rankLine("E", 5), fmt(at(PKD.E.cd, re))) }
    local T = PY.rThreshold(player)
    t[4] = { "Death From Below", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(T), fmt(T * PKD.R.reduced), rankLine("R", 3), fmt(at(PKD.R.cd, math.max(1, A.rank.R)))) }
end

function PY.indicators(player, pos, aim, dir, p, k, col, castCol)
    local P = A.PK
    -- League's own indicators (mod/targeters.lua) first; the flat shapes below stay as the fallback
    if P.Q.charge and TGT.draw("pyke", "PykeQ", pos, aim, { rank = A.rank.Q,
            charge = (P.Q.charge / FPS - PKD.Q.growStart) / PKD.Q.growTime }) then
    elseif S.aiming == "E" and P.E.cd == 0 and TGT.draw("pyke", "PykeE", pos, aim, { rank = A.rank.E, range = PKD.E.range }) then
    elseif S.aiming == "R" and (P.R.cd == 0 or P.R.recast > 0) and TGT.draw("pyke", "PykeR", pos, aim, { rank = A.rank.R,
            center = PY.rTarget(player, aim) }) then
    elseif P.Q.charge then
        local len = lu(PY.qRange(P.Q.charge))
        local w = P.Q.charge / FPS < PKD.Q.minCharge and PKD.Q.stabWidth or PKD.Q.width
        native.ground("line", p.X, p.Y, dir.X, dir.Y, len * k, 2 * lu(w) * k, col[1], col[2], col[3], col[4])
    elseif S.aiming == "E" and P.E.cd == 0 then
        native.ground("arrow", p.X, p.Y, dir.X, dir.Y, lu(PKD.E.range) * k, 4 * k, col[1], col[2], col[3], col[4])
    elseif S.aiming == "R" and (P.R.cd == 0 or P.R.recast > 0) then
        native.ground("circle", p.X, p.Y, 0, 1, lu(PKD.R.range) * k, 2, col[1], col[2], col[3], col[4])
        local c = Isaac.WorldToScreen(PY.rTarget(player, aim))
        local sz = lu(PKD.R.radius * 2) * k
        native.fx("r_indicator", c.X, c.Y, 0, -1, sz, sz, 0.8, 1, 1, 1, 0, 0)
    end
    if hasVfx() then return end   -- League's own effects show the X, the harpoon and the phantom
    if P.R.strike then
        local c = Isaac.WorldToScreen(P.R.strike.pos)
        local sz = lu(PKD.R.radius * 2) * k
        native.fx("r_indicator", c.X, c.Y, 0, -1, sz, sz, 0.9, 1, 0.3, 0.25, 0, 0)
    end
    -- the harpoon and its rope
    local hk = P.Q.hook
    if hk then
        local from = pos
        local d = hk.pos - from
        local len = d:Length()
        if len > 2 then
            local mid = Isaac.WorldToScreen(from + d * 0.5)
            native.fx("fx_q_rope_trail", mid.X, mid.Y, d.X, d.Y, lu(24) * k, len * k, 1, 0.62, 0.78, 0.74, 0, 1, 0, 0, 1, len / lu(160))
        end
        local h = Isaac.WorldToScreen(hk.pos)
        native.fx("fx_q_ranged_mis_glow", h.X, h.Y, hk.dir.X, hk.dir.Y, lu(90) * k, lu(90) * k, 1, 1, 1, 1, 1, 1)
    end
    -- the phantom: a dark water trail racing back to him
    local ph = P.E.phantom
    if ph and ph.wait <= 0 and ph.dir then
        local c = Isaac.WorldToScreen(ph.pos)
        native.fx("fx_e_clone_trail", c.X, c.Y, ph.dir.X, ph.dir.Y, lu(PKD.E.width) * k, lu(260) * k, 0.9, 0.7, 0.9, 1, 1, 1)
        native.fx("fx_z_splash_circular", c.X, c.Y, 0, -1, lu(140) * k, lu(140) * k, 0.8, 0.7, 0.9, 1, 1, 1)
    end
end

----------------------------------------------------------------------------------------------------
-- Kog'Maw. Numbers from reference/league/kogmaw/data_json/kogmaw.json (patch 16.23), tooltip text from League's
-- lol.stringtable. Same mapping as the others: League "champions" are Isaac's bosses and champion enemies, AD is
-- Isaac's Damage (3.5 = 60 AD), League HP per half heart = his base HP / 6. Isaac has no ability power, so his AP
-- ratios use his bonus AD (Isaac damage ups make his spells stronger), and no armor or magic resist, so Caustic
-- Spittle's shred makes the target take that much more damage from him instead. He is ranged: his attacks are
-- missiles that fly to the target. He has League mana (325 + 40 per level, 1.75 + 0.14 per level per second).
----------------------------------------------------------------------------------------------------
do   -- Kog'Maw's helpers stay local to this block: main.lua's top level is close to Lua's 200-local limit
local KGD = {   -- index [rank + 1], exactly as the bin arrays (entry 1 is rank 0); mana costs are [rank]
    baseAd = 61, autoRange = 500, missileSpeed = 1800, windup = 0.166,   -- 0.3 + mAttackDelayCastOffsetPercent -0.134
    asPerLevel = 0.0265,
    mana = 325, manaLvl = 40, manaRegen = 1.75, manaRegenLvl = 0.14,
    -- KogMawQ: passive attack speed; active spit that shreds
    Q = { as = { 0, 0.05, 0.10, 0.15, 0.20, 0.25, 0.30 }, base = { 35, 80, 125, 170, 215, 260, 305 }, ap = 0.9,
          shred = { 12, 16, 20, 24, 28, 32, 36 }, shredTime = 4, cd = { 7, 7, 7, 7, 7, 7, 7 }, cost = 40,
          range = 1175, width = 70, speed = 1650, castTime = 0.25 },
    -- KogMawBioArcaneBarrage: 8 s of extra range and % max health on-hit (1.5% per 100 AP)
    W = { hp = { 2.25, 3.0, 3.75, 4.5, 5.25, 6.0, 6.75 }, ap = 1.5, range = { 110, 130, 150, 170, 190, 210, 230 },
          duration = 8, monsterCap = 100, cd = { 17, 17, 17, 17, 17, 17, 17 }, cost = 40 },
    -- KogMawVoidOoze (+ KogMawVoidOozeMissile): damages everything it passes, leaves a slowing trail for 3 s
    E = { base = { 30, 70, 110, 150, 190, 230, 270 }, ap = 0.65, slow = { 35, 40, 45, 50, 55, 60, 65 },
          trail = 3, slowTime = 0.25, cd = { 12, 12, 12, 12, 12, 12, 12 }, cost = { 40, 55, 70, 85, 100, 110 },
          range = 1360, width = 120, speed = 1400, castTime = 0.25 },
    -- KogMawLivingArtillery: base damage, +0.833% per 1% missing health (x1.5 at 40% health), x2 below 40%.
    -- Each shot within 8 s costs 40 more mana, up to 400. delay is not in the client data.
    R = { base = { 60, 100, 140, 180 }, ap = { 0.35, 0.35, 0.4, 0.45 }, bonusAd = 0.75,
          range = { 1300, 1300, 1550, 1800 }, radius = 240, cd = { 2, 2, 1.5, 1 }, delay = 1.1, castTime = 0.25,
          missingAmp = 0.8333, lowHp = 0.4, lowMult = 2, cost = 40, stackTime = 8, costCap = 400 },
    -- KogMawIcathianSurprise: 4 s after dying, 10% -> 40% move speed, then explodes for 140-650 true damage
    -- (KogMawIcathianDisplay, by level). The radius is not in the client data (our pick).
    P = { duration = 4, msFrom = 0.10, msTo = 0.40, dmgFrom = 140, dmgTo = 650, radius = 275 },
}
KG.D = KGD
ANIM_LEN.kogmaw_idle1, ANIM_LEN.kogmaw_attack1, ANIM_LEN.kogmaw_attack2 = 1.63, 1.87, 1.87
ANIM_LEN.kogmaw_spell1, ANIM_LEN.kogmaw_spell2, ANIM_LEN.kogmaw_spell3, ANIM_LEN.kogmaw_spell4 = 1.0, 1.03, 1.53, 1.0
ANIM_LEN.kogmaw_death_for_mordekaiser, ANIM_LEN.kogmaw_laugh = 2.03, 5.37
IMPACT.kogmaw_attack1, IMPACT.kogmaw_attack2, IMPACT.kogmaw_spell2 = 7.5, 7.5, 7.5   -- castFrame: the spit leaves
local MAGIC = { 0.47, 0.62, 1.0 }   -- League's magic damage numbers
local TRUE_DMG = { 1, 1, 1 }

function KG.reset()
    A.KG = { Q = { cd = 0 }, W = { cd = 0, left = 0 }, E = { cd = 0, trail = {} }, R = { cd = 0, stacks = 0, stackLeft = 0, shells = {} },
             P = { zombie = 0, used = false }, missiles = {}, shred = {}, cast = nil, mana = nil, maxMana = nil }
end

function KG.maxMana() return KGD.mana + KGD.manaLvl * (charLevel() - 1) + LI.itemMana() end
function KG.bonusAd(player) return math.max(0, ad(player) / DMG_PER_LEAGUE - (KGD.baseAd + BASE.kogmaw.adLvl * (charLevel() - 1))) end
function KG.ap(player) return LI.ap(KG.bonusAd(player), 0) end
function KG.zombie() return A.KG ~= nil and A.KG.P.zombie > 0 end
function KG.locked() return A.KG ~= nil and A.KG.cast ~= nil end
function KG.busy() return KG.locked() or KG.zombie() end
function KG.wActive() return A.KG ~= nil and A.KG.W.left > 0 end
function KG.range() return KGD.autoRange + (KG.wActive() and at(KGD.W.range, A.rank.W) or 0) end
function KG.rCost() return math.min(KGD.R.costCap, KGD.R.cost * (1 + A.KG.R.stacks)) end

-- attack speed: his level growth and Caustic Spittle's passive shorten the time between attacks
function KG.attackInterval(interval)
    local q = A.rank.Q > 0 and at(KGD.Q.as, A.rank.Q) or 0
    return math.max(4, math.floor(interval / (1 + KGD.asPerLevel * (charLevel() - 1) + q) + 0.5))
end

function KG.attackAnim(n)
    if KG.wActive() then return "kogmaw_spell2", "sfx_KogMaw_KogMawBioArcaneBarrageAttack" end
    return (n == 0 and "kogmaw_attack1" or "kogmaw_attack2"), (n == 0 and "sfx_KogMaw_KogMawBasicAttack" or "sfx_KogMaw_KogMawBasicAttack2")
end

local function spend(cost)
    cost = cost * LI.costMult()
    local K_ = A.KG
    if (K_.mana or 0) < cost then
        logOnce("kgmana" .. cost .. "@" .. Isaac.GetFrameCount() // 300, "Kog'Maw: not enough mana for a", cost, "mana ability")
        return false
    end
    K_.mana = K_.mana - cost
    return true
end

-- All his damage goes through here: shred, then the shared hit (damage numbers, Isaac damage scale), recoloured
-- magic blue or true-damage white like League's combat text.
local function kgHit(player, e, isaacDmg, ability, col)
    if not e.isGrid then
        local s = A.KG.shred[GetPtrHash(e)]
        if s and s.left > 0 then isaacDmg = isaacDmg * (1 + s.amount / 100) end
    end
    local n = #DMGTXT
    LI.kind = col and "magic" or nil
    bladeHit(player, e, isaacDmg, ability)
    if col and #DMGTXT > n then DMGTXT[n + 1].col = col end
end

local function moveVfx(id, pos)
    if id and VFX[id] then VFX[id].pos, VFX[id].left = pos, frames(1) end
end

----------------------------------------------------------------------------------------------------
-- Kog'Maw attacks: the wind-up (shared with the others) ends in a spit that flies to the target at 1800 units/s.
-- During Bio-Arcane Barrage it reaches further and adds % max health magic damage.
----------------------------------------------------------------------------------------------------
function KG.launch(player, sw)
    local w = KG.wActive()
    play(sw.snd .. "_OnMissileLaunch", 0.8)
    local m = { target = sw.target, pos = player.Position, speed = perFrame(KGD.missileSpeed), w = w, snd = sw.snd }
    m.vfx = vfx(w and "KogMaw_W_mis" or "KogMaw_BA_mis", { pos = m.pos, dir = sw.dir, height = 60, track = 1 })
    if not m.vfx then fx(w and "w_void_mis_ball" or "w_mis_ball", m.pos, { w = 60, life = 0.08, add = true }) end
    A.KG.missiles[#A.KG.missiles + 1] = m
    if math.random() < 0.08 then vo("vo_KogMaw_KogMawBasicAttack2_cast3D") end
end

local function autoLands(player, m)
    local t = m.target
    local dealt = LI.autoDamage(player, t, ad(player) * C.autoDamageMult)   -- crits
    kgHit(player, t, dealt, false)
    LI.onAutoHit(player, t, dealt / DMG_PER_LEAGUE)
    play(m.w and "sfx_KogMaw_KogMawBioArcaneBarrageAttack_OnHit" or "sfx_KogMaw_KogMawBasicAttack_OnHit", 0.9)
    if m.w and not t.isGrid and not isFire(t) and t:Exists() then
        local pct = (at(KGD.W.hp, A.rank.W) + KGD.W.ap * KG.ap(player) / 100) / 100
        local hpUnit = DMG_PER_LEAGUE * C.damageScale   -- Isaac HP per League HP
        local amt = pct * t.MaxHitPoints
        if not isChampion(t) then amt = math.min(amt, KGD.W.monsterCap * hpUnit) end
        -- straight to TakeDamage: a share of max health is already in Isaac HP (shred still applies)
        local s = A.KG.shred[GetPtrHash(t)]
        if s and s.left > 0 then amt = amt * (1 + s.amount / 100) end
        amt = amt * LI.amp(player, t, "magic", "ability")
        t:TakeDamage(amt, 0, EntityRef(player), 0)
        damageNumber(t, amt / hpUnit, true)
        if #DMGTXT > 0 then DMGTXT[#DMGTXT].col = MAGIC end
    end
    vfx(m.w and "KogMaw_W_tar" or "KogMaw_BA_tar", { follow = (not t.isGrid) and t or nil, pos = t.Position, height = midHeight(t) })
    if not hasVfx() then fx("z_hiteffect", t.Position, { w = 90, add = true, life = 0.2 }) end
end

local function updateMissiles(player)
    local list = A.KG.missiles
    for i = #list, 1, -1 do
        local m = list[i]
        local t = m.target
        if not validTarget(t) then
            vfxStop(m.vfx); table.remove(list, i)
        else
            local d = t.Position - m.pos
            local len = d:Length()
            if len <= m.speed + (t.Size or 10) then
                vfxStop(m.vfx); table.remove(list, i)
                autoLands(player, m)
            else
                m.pos = m.pos + d * (m.speed / len)
                moveVfx(m.vfx, m.pos)
                if not m.vfx then fx(m.w and "w_void_mis_ball" or "w_mis_ball", m.pos, { w = 60, life = 0.07, add = true }) end
            end
        end
    end
end

----------------------------------------------------------------------------------------------------
-- Kog'Maw Q: Caustic Spittle. Passive attack speed; the spit hits the first enemy for magic damage and shreds it.
----------------------------------------------------------------------------------------------------
local function startCast(kind, aim, anim, castTime, rate)
    A.KG.cast = { kind = kind, aim = aim, left = math.max(1, frames(castTime)) }
    S.swing = nil
    S.moveTarget, S.path = S.moveTarget, nil
    playAction(anim, rate or 1, dirTo(getPlayer().Position, aim), true)   -- movement is locked only for the cast time
end

function KG.castQ(player, aim)
    local Q = A.KG.Q
    if A.rank.Q == 0 or Q.cd > 0 or KG.busy() or not spend(KGD.Q.cost) then return end
    Q.cd = frames(at(KGD.Q.cd, A.rank.Q))
    startCast("Q", aim, "kogmaw_spell1", KGD.Q.castTime)
    play("sfx_KogMaw_KogMawQ_OnCast")
    vo("vo_KogMaw_KogMawQ_cast3D", 0.5)
    log("Kog'Maw Q rank", A.rank.Q)
end

local function fireQ(player, aim)
    local d = dirTo(player.Position, aim)
    play("sfx_KogMaw_KogMawQ_OnMissileLaunch")
    local q = { pos = player.Position, dir = d, left = lu(KGD.Q.range), speed = perFrame(KGD.Q.speed) }
    q.vfx = vfx("KogMaw_Q_mis", { pos = q.pos, dir = d, height = 60, track = 1 })
    A.KG.Q.mis = q
end

local function updateQ_(player)
    local Q = A.KG.Q
    if Q.cd > 0 then Q.cd = math.max(0, Q.cd - LI.haste("Q")) end
    local q = Q.mis
    if not q then return end
    local step = math.min(q.speed, q.left)
    local e = firstInLine(q.pos, q.dir, step, lu(KGD.Q.width))
    q.pos = q.pos + q.dir * step
    q.left = q.left - step
    moveVfx(q.vfx, q.pos)
    if not q.vfx then fx("q_missile_head_half", q.pos, { dir = q.dir, w = 60, h = 120, life = 0.07, add = true }) end
    if e then
        local rank = A.rank.Q
        kgHit(player, e, (at(KGD.Q.base, rank) + KGD.Q.ap * KG.ap(player)) * DMG_PER_LEAGUE, true, MAGIC)
        A.KG.shred[GetPtrHash(e)] = { e = e, amount = at(KGD.Q.shred, rank), left = frames(KGD.Q.shredTime) }
        play("sfx_KogMaw_KogMawQ_hit")
        vfx("KogMaw_Q_tar", { follow = e, height = midHeight(e) })
        if not hasVfx() then fx("q_armor_mr_shred", e.Position, { w = 80, life = KGD.Q.shredTime, follow = e, a = 0.8 }) end
        vfxStop(q.vfx); Q.mis = nil
    elseif q.left <= 0 or not game:GetRoom():IsPositionInRoom(q.pos, 0) then
        vfxStop(q.vfx); Q.mis = nil
    end
end

----------------------------------------------------------------------------------------------------
-- Kog'Maw W: Bio-Arcane Barrage. 8 s of extra attack range and % max health damage on his attacks.
----------------------------------------------------------------------------------------------------
function KG.castW(player)
    local W = A.KG.W
    if A.rank.W == 0 or W.cd > 0 or KG.busy() or not spend(KGD.W.cost) then return end
    W.cd = frames(at(KGD.W.cd, A.rank.W))
    W.left = frames(KGD.W.duration)
    play("sfx_KogMaw_KogMawBioArcaneBarrage_OnCast")
    play("sfx_KogMaw_KogMawBioArcaneBarrage_OnBuffActivate", 0.8)
    vo("vo_KogMaw_KogMawBioArcaneBarrageAttack_cast3D", 0.5)
    vfxStop(W.buf); vfxStop(W.mouth)
    W.buf = vfx("KogMaw_W_buf", { model = true })
    W.mouth = vfx("KogMaw_W_buff_mouth", { model = true, bone = "C_Mouth_d" })
    vfx("KogMaw_W_Activate_Child", { model = true })
    if not S.action then playAction("kogmaw_spell2", 1, nil, true) end
    log("Kog'Maw W rank", A.rank.W)
end

local function updateW_(player)
    local W = A.KG.W
    if W.cd > 0 then W.cd = math.max(0, W.cd - LI.haste("W")) end
    if W.left > 0 then
        W.left = W.left - 1
        if not W.buf and hasVfx() then W.buf = vfx("KogMaw_W_buf", { model = true }) end   -- remade after a new room
        if W.left == 0 then vfxStop(W.buf); vfxStop(W.mouth); W.buf, W.mouth = nil, nil end
    end
end

----------------------------------------------------------------------------------------------------
-- Kog'Maw E: Void Ooze. A wave of bile that hits everything it passes and leaves a trail that slows for 3 s.
----------------------------------------------------------------------------------------------------
function KG.castE(player, aim)
    local E = A.KG.E
    if A.rank.E == 0 or E.cd > 0 or KG.busy() or not spend(KGD.E.cost[A.rank.E] or KGD.E.cost[#KGD.E.cost]) then return end
    E.cd = frames(at(KGD.E.cd, A.rank.E))
    startCast("E", aim, "kogmaw_spell3", KGD.E.castTime)
    play("sfx_KogMaw_KogMawVoidOoze_OnCast")
    vo("vo_KogMaw_KogMawVoidOoze_cast3D", 0.5)
    log("Kog'Maw E rank", A.rank.E)
end

local function fireE(player, aim)
    local d = dirTo(player.Position, aim)
    play("sfx_KogMaw_KogMawVoidOozeMissile_OnMissileLaunch")
    local m = { pos = player.Position, dir = d, left = lu(KGD.E.range), speed = perFrame(KGD.E.speed), hit = {},
                lastPuddle = player.Position }
    m.vfx = vfx("KogMaw_E_mis", { pos = m.pos, dir = d, track = 1 })
    A.KG.E.mis = m
end

local function addPuddle(pos, dir)
    local E = A.KG.E
    local p = { pos = pos, left = frames(KGD.E.trail) }
    p.vfx = vfx("KogMaw_E_zone_green", { pos = pos, dir = dir, track = KGD.E.trail + 4 })
    if not p.vfx then fx("e_waterwave", pos, { w = KGD.E.width * 1.4, life = KGD.E.trail, layer = 0, a = 0.7, col = { 0.6, 1, 0.5 } }) end
    E.trail[#E.trail + 1] = p
end

local function updateE_(player)
    local E = A.KG.E
    if E.cd > 0 then E.cd = math.max(0, E.cd - LI.haste("E")) end
    local m = E.mis
    if m then
        local step = math.min(m.speed, m.left)
        local rank = A.rank.E
        for _, e in ipairs(enemiesNear(m.pos, step + lu(KGD.E.width))) do
            local h = GetPtrHash(e)
            if not e.isGrid and not m.hit[h] then
                local rel = e.Position - m.pos
                local along = rel:Dot(m.dir)
                if along >= -e.Size and along <= step + e.Size
                        and math.abs(rel.X * m.dir.Y - rel.Y * m.dir.X) <= lu(KGD.E.width) + e.Size then   -- mLineWidth: centre to edge
                    m.hit[h] = true
                    kgHit(player, e, (at(KGD.E.base, rank) + KGD.E.ap * KG.ap(player)) * DMG_PER_LEAGUE, true, MAGIC)
                    play("sfx_KogMaw_KogMawVoidOozeMissile_hit", 0.8)
                    vfx("KogMaw_E_tar", { follow = e, height = midHeight(e) })
                end
            end
        end
        m.pos = m.pos + m.dir * step
        m.left = m.left - step
        moveVfx(m.vfx, m.pos)
        if m.pos:Distance(m.lastPuddle) >= lu(KGD.E.width) then addPuddle(m.pos, m.dir); m.lastPuddle = m.pos end
        if m.left <= 0 or not game:GetRoom():IsPositionInRoom(m.pos, 0) then vfxStop(m.vfx); E.mis = nil end
    end
    -- the trail: enemies standing in it stay slowed
    local slow = at(KGD.E.slow, math.max(1, A.rank.E)) / 100
    for i = #E.trail, 1, -1 do
        local p = E.trail[i]
        p.left = p.left - 1
        if p.left <= 0 then
            table.remove(E.trail, i)
        elseif p.left % 6 == 0 then
            for _, e in ipairs(enemiesNear(p.pos, lu(KGD.E.width) * 0.75 + 20)) do
                if not e.isGrid and e.Position:Distance(p.pos) <= lu(KGD.E.width) * 0.75 + e.Size then
                    LI.onCc(e, "slow")
                    e:AddSlowing(EntityRef(player), frames(KGD.E.slowTime) + 6, 1 - slow, Color(0.6, 0.85, 0.4, 1, 0, 0, 0))
                end
            end
        end
    end
end

----------------------------------------------------------------------------------------------------
-- Kog'Maw R: Living Artillery. After a moment the acid lands in an area; it hurts more the less health they
-- have left. Every shot within 8 s costs 40 more mana (up to 400).
----------------------------------------------------------------------------------------------------
function KG.rTarget(player, aim)
    local d = aim - player.Position
    local r = lu(at(KGD.R.range, rankR()))
    if d:Length() > r then d = d:Normalized() * r end
    return player.Position + d
end

function KG.castR(player, aim)
    local R = A.KG.R
    if A.rank.R == 0 or R.cd > 0 or KG.busy() or not spend(KG.rCost()) then return end
    R.cd = frames(at(KGD.R.cd, rankR()))
    R.stacks, R.stackLeft = R.stacks + 1, frames(KGD.R.stackTime)
    startCast("R", KG.rTarget(player, aim), "kogmaw_spell4", KGD.R.castTime)
    play("sfx_KogMaw_KogMawLivingArtillery_OnCast")
    vo("vo_KogMaw_KogMawLivingArtillery_cast3D", 0.35)
    log("Kog'Maw R rank", A.rank.R, "next cost", KG.rCost())
end

local function fireR(player, pos)
    local sh = { pos = pos, left = frames(KGD.R.delay) }
    sh.vfx = vfx("KogMaw_R_cas_green", { pos = pos, track = KGD.R.delay + 0.3 })
    A.KG.R.shells[#A.KG.R.shells + 1] = sh
end

local function rLands(player, sh)
    local hpUnit = DMG_PER_LEAGUE * C.damageScale
    local rr = rankR()
    local base = at(KGD.R.base, rr) + at(KGD.R.ap, rr) * KG.ap(player) + KGD.R.bonusAd * KG.bonusAd(player)
    local hit = 0
    for _, e in ipairs(enemiesNear(sh.pos, lu(KGD.R.radius) + 40)) do
        if e.Position:Distance(sh.pos) <= lu(KGD.R.radius) + (e.Size or 10) then
            local frac = e.isGrid and 1 or math.max(0, math.min(1, e.HitPoints / math.max(1, e.MaxHitPoints)))
            local mult = frac < KGD.R.lowHp and KGD.R.lowMult or (1 + KGD.R.missingAmp * (1 - frac))
            kgHit(player, e, base * mult * DMG_PER_LEAGUE, true, MAGIC)
            if not e.isGrid then vfx("KogMaw_R_tar", { follow = e, height = midHeight(e) }) end
            hit = hit + 1
        end
    end
    vfx("KogMaw_R_aoe_explosion", { pos = sh.pos })
    if not hasVfx() then
        fx("r_floor_puddle", sh.pos, { w = KGD.R.radius * 2.2, life = 0.8, layer = 0, col = { 0.6, 1, 0.4 } })
        fx("r_hit_aoering", sh.pos, { w = KGD.R.radius * 2.4, life = 0.4, add = true, grow = 0.3 })
    end
    play("sfx_KogMaw_KogMawLivingArtillery_hit")
    game:ShakeScreen(4)
    if hit > 0 then log("Kog'Maw R hit", hit) end
end

local function updateR_(player)
    local R = A.KG.R
    if R.cd > 0 then R.cd = math.max(0, R.cd - LI.haste("R")) end
    if R.stackLeft > 0 then
        R.stackLeft = R.stackLeft - 1
        if R.stackLeft == 0 then R.stacks = 0 end
    end
    for i = #R.shells, 1, -1 do
        local sh = R.shells[i]
        sh.left = sh.left - 1
        if sh.left == frames(0.45) then play("sfx_KogMaw_KogMawLivingArtillery_fall", 0.8) end
        if sh.left <= 0 then table.remove(R.shells, i); rLands(player, sh) end
    end
end

----------------------------------------------------------------------------------------------------
-- Kog'Maw passive: Icathian Surprise. When he dies he keeps going for 4 s (ghosted, 10% -> 40% move speed, no
-- attacks or spells), then explodes for true damage around him; only then does Isaac's own death run (so extra
-- lives still work). The League health section calls KG.startZombie at 0 HP and blocks hits while it runs.
----------------------------------------------------------------------------------------------------
function KG.startZombie(player)
    local P = A.KG and A.KG.P
    if not P or P.used then return false end
    P.used, P.zombie, P.total = true, frames(KGD.P.duration), frames(KGD.P.duration)
    P.entColl = player.EntityCollisionClass
    player.EntityCollisionClass = EntityCollisionClass.ENTCOLL_NONE
    S.swing, S.attackTarget, A.KG.cast = nil, nil, nil
    S.action = nil
    play("sfx_KogMaw_KogMawIcathianSurprise_OnBuffActivate")
    P.fx = vfx("KogMaw_P_proc", { model = true })
    vfx("KogMaw_P_idle", { model = true })
    speedCache(player)
    log("Kog'Maw: Icathian Surprise")
    return true
end

function KG.speedBonus()
    local P = A.KG and A.KG.P
    if not P or P.zombie <= 0 then return 0 end
    local t = 1 - P.zombie / P.total
    return KGD.P.msFrom + (KGD.P.msTo - KGD.P.msFrom) * t
end

local function explode(player)
    local P = A.KG.P
    local dmg = (KGD.P.dmgFrom + (KGD.P.dmgTo - KGD.P.dmgFrom) * (charLevel() - 1) / 17) * DMG_PER_LEAGUE
    for _, e in ipairs(enemiesNear(player.Position, lu(KGD.P.radius) + 40)) do
        if e.Position:Distance(player.Position) <= lu(KGD.P.radius) + (e.Size or 10) then
            -- true damage ignores shred, so straight to the shared hit
            local n = #DMGTXT
            bladeHit(player, e, dmg, true)
            if #DMGTXT > n then DMGTXT[#DMGTXT].col = TRUE_DMG end
        end
    end
    vfxStop(P.fx); P.fx = nil
    vfx("KogMaw_P_aoe_explosion", { pos = player.Position })
    vfx("KogMaw_P_splats", { pos = player.Position })
    if not hasVfx() then fx("p_aoe_explosion", player.Position, { w = KGD.P.radius * 2.4, life = 0.5, add = true, grow = 0.4 }) end
    play("sfx_KogMaw_KogMawIcathianSurprise_buffdeactivate")
    game:ShakeScreen(10)
    player.EntityCollisionClass = P.entColl or EntityCollisionClass.ENTCOLL_ALL
    speedCache(player)
    -- now Isaac's death: the last half heart goes with an unblockable hit (the health section lets it through)
    player:AddSoulHearts(-player:GetSoulHearts())
    player:AddHearts(-(player:GetHearts() - 1))
    player:TakeDamage(1, DamageFlag.DAMAGE_INVINCIBLE, EntityRef(player), 0)
end

local function updatePassive(player)
    local P = A.KG.P
    if P.zombie > 0 then
        P.zombie = P.zombie - 1
        if P.zombie % 6 == 0 then speedCache(player) end
        if P.zombie == 0 then explode(player) end
    elseif P.used and H.hp > 0 and not H.dead then
        P.used = false   -- revived (extra life): the passive is ready for the next death
    end
end

----------------------------------------------------------------------------------------------------
-- Kog'Maw per frame, input, look, HUD
----------------------------------------------------------------------------------------------------
function KG.tick(player)
    local K_ = A.KG
    local mx = KG.maxMana()
    if not K_.mana then K_.mana, K_.maxMana = mx, mx end
    if mx > K_.maxMana then K_.mana = K_.mana + (mx - K_.maxMana) end   -- level ups add the new mana, as in League
    K_.maxMana = mx
    if KG.zombie() then H.hp = 0 else   -- dead while the surprise runs: no regen or healing
        K_.mana = math.min(mx, K_.mana + (KGD.manaRegen + KGD.manaRegenLvl * (charLevel() - 1)) * LI.manaRegenMult() / FPS)
    end
    local c = K_.cast
    if c then
        c.left = c.left - 1
        if c.left <= 0 then
            K_.cast = nil
            if c.kind == "Q" then fireQ(player, c.aim)
            elseif c.kind == "E" then fireE(player, c.aim)
            elseif c.kind == "R" then fireR(player, c.aim) end
        end
    end
    updateMissiles(player)
    updateQ_(player)
    updateW_(player)
    updateE_(player)
    updateR_(player)
    updatePassive(player)
    for h, s in pairs(K_.shred) do
        s.left = s.left - 1
        if s.left <= 0 or not s.e:Exists() then K_.shred[h] = nil end
    end
end

-- Q, E and R: hold to aim, release to cast (League quick cast with indicator); W casts on press
function KG.keys(player, ci, aim)
    if KG.zombie() then
        for _, k in ipairs({ "Q", "W", "E", "R" }) do S.keyDown[k] = Input.IsButtonPressed(KEYS[k], ci) end
        S.aiming = nil
        return
    end
    local wDown = Input.IsButtonPressed(KEYS.W, ci)
    if wDown and not S.keyDown.W then KG.castW(player) end
    S.keyDown.W = wDown
    for _, k in ipairs({ "Q", "E", "R" }) do
        local down = Input.IsButtonPressed(KEYS[k], ci)
        if down and not S.keyDown[k] and S.learned(k) then S.aiming = k end
        if not down and S.keyDown[k] and S.aiming == k then
            S.aiming = nil
            if k == "Q" then KG.castQ(player, aim) elseif k == "E" then KG.castE(player, aim) else KG.castR(player, aim) end
        end
        S.keyDown[k] = down
    end
    if S.aiming and Input.IsMouseBtnPressed(Mouse.MOUSE_BUTTON_RIGHT) then S.aiming = nil end
end

function KG.newRoom(player)   -- nothing in flight carries over to the next room
    local K_ = A.KG
    K_.missiles, K_.Q.mis, K_.E.mis, K_.E.trail, K_.R.shells, K_.cast, K_.shred = {}, nil, nil, {}, {}, nil, {}
    K_.W.buf, K_.W.mouth, K_.P.fx = nil, nil, nil   -- cleared with the room's effects; the kit remakes them
end

function KG.locomotion(moving, speed)
    if KG.zombie() then return "kogmaw_deathrun", 727.4 end   -- 1039.1 x skinScale 0.7
    if moving then return "kogmaw_run", 347.4 end              -- 496.3 x skinScale 0.7 (render_champion.py speed)
    return "kogmaw_idle1", 347.4
end

function KG.slots(player, slot, cdSec, flags)
    local K_ = A.KG
    local P = K_.P
    slot(0, "icon_passive", 0, 1, P.zombie > 0 and 1 or 0, P.zombie > 0 and string.format("%.1f", P.zombie / FPS) or "", 0, 0)
    slot(1, "icon_q", cdSec(K_.Q.cd, "Q"), at(KGD.Q.cd, A.rank.Q), flags("Q"), "", A.rank.Q, 5)
    slot(2, "icon_w", K_.W.left > 0 and 0 or cdSec(K_.W.cd, "W"), at(KGD.W.cd, A.rank.W), flags("W", K_.W.left > 0 and 1 or 0),
        K_.W.left > 0 and string.format("%.1f", K_.W.left / FPS) or "", A.rank.W, 5)
    slot(3, "icon_e", cdSec(K_.E.cd, "E"), at(KGD.E.cd, A.rank.E), flags("E"), "", A.rank.E, 5)
    slot(4, "icon_r", cdSec(K_.R.cd, "R"), at(KGD.R.cd, rankR()), flags("R", K_.R.stacks > 0 and 1 or 0),
        K_.R.stacks > 0 and tostring(math.floor(KG.rCost())) or "", A.rank.R, 3)
end

function KG.tooltips(player, t, fmt, rankLine)
    local bonus = KG.ap(player)   -- his ratios here are ability power
    t[0] = { "Icathian Surprise", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(KGD.P.dmgFrom + (KGD.P.dmgTo - KGD.P.dmgFrom) * (charLevel() - 1) / 17)) }
    local rq = A.rank.Q
    t[1] = { "Caustic Spittle", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(100 * (rq > 0 and at(KGD.Q.as, rq) or 0)), fmt(at(KGD.Q.base, rq) + KGD.Q.ap * bonus), fmt(at(KGD.Q.shred, rq)),
        rankLine("Q", 5), fmt(at(KGD.Q.cd, rq)), fmt(KGD.Q.cost)) }
    local rw = A.rank.W
    t[2] = { "Bio-Arcane Barrage", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(at(KGD.W.range, rw)), fmt(at(KGD.W.hp, rw) + KGD.W.ap * bonus / 100), rankLine("W", 5), fmt(at(KGD.W.cd, rw)),
        fmt(KGD.W.cost)) }
    local re = A.rank.E
    t[3] = { "Void Ooze", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(at(KGD.E.base, re) + KGD.E.ap * bonus), fmt(at(KGD.E.slow, re)), rankLine("E", 5), fmt(at(KGD.E.cd, re)),
        fmt(KGD.E.cost[math.max(1, re)])) }
    local rr = rankR()
    local base = at(KGD.R.base, rr) + (at(KGD.R.ap, rr) + KGD.R.bonusAd) * bonus
    t[4] = { "Living Artillery", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(base), fmt(base * KGD.R.lowMult), fmt(KG.rCost()), rankLine("R", 3), fmt(at(KGD.R.cd, rr))) }
end

function KG.indicators(player, pos, aim, dir, p, k, col, castCol)
    local K_ = A.KG
    -- League's own indicators (mod/targeters.lua) first; the flat shapes below stay as the fallback
    if S.aiming == "Q" and K_.Q.cd == 0 and TGT.draw("kogmaw", "KogMawQ", pos, aim, { rank = A.rank.Q, range = KGD.Q.range }) then
    elseif S.aiming == "E" and K_.E.cd == 0 and TGT.draw("kogmaw", "KogMawVoidOoze", pos, aim, { rank = A.rank.E, range = KGD.E.range }) then
    elseif S.aiming == "R" and K_.R.cd == 0 and TGT.draw("kogmaw", "KogMawLivingArtillery", pos, aim, { rank = A.rank.R,
            range = at(KGD.R.range, rankR()), radius = KGD.R.radius, center = KG.rTarget(player, aim) }) then
    elseif S.aiming == "Q" and K_.Q.cd == 0 then
        native.ground("line", p.X, p.Y, dir.X, dir.Y, lu(KGD.Q.range) * k, 2 * lu(KGD.Q.width) * k, col[1], col[2], col[3], col[4])
    elseif S.aiming == "E" and K_.E.cd == 0 then
        native.ground("line", p.X, p.Y, dir.X, dir.Y, lu(KGD.E.range) * k, 2 * lu(KGD.E.width) * k, col[1], col[2], col[3], col[4])
    elseif S.aiming == "R" and K_.R.cd == 0 then
        native.ground("circle", p.X, p.Y, 0, 1, lu(at(KGD.R.range, rankR())) * k, 2, col[1], col[2], col[3], col[4])
        local c = Isaac.WorldToScreen(KG.rTarget(player, aim))
        native.ground("circle", c.X, c.Y, 0, 1, lu(KGD.R.radius) * k, 3, col[1], col[2], col[3], col[4])
    end
    -- the shells in the air: League's landing zone is a particle; without the particles, a red ring
    if not hasVfx() then
        for _, sh in ipairs(K_.R.shells) do
            local c = Isaac.WorldToScreen(sh.pos)
            native.ground("circle", c.X, c.Y, 0, 1, lu(KGD.R.radius) * k, 3, castCol[1], castCol[2], castCol[3], castCol[4])
        end
    end
    if KG.zombie() then   -- where the explosion will reach
        native.ground("circle", p.X, p.Y, 0, 1, lu(KGD.P.radius) * k, 2, castCol[1], castCol[2], castCol[3], 0.5)
    end
end
end   -- Kog'Maw

----------------------------------------------------------------------------------------------------
-- Xerath. Numbers from reference/league/xerath/data_json/xerath.json (patch 16.23), tooltip text from League's
-- lol.stringtable (16.23). Same mapping as Kog'Maw: League "champions" are Isaac's bosses and champion enemies, AD is
-- Isaac's Damage (3.5 = 60 AD), League HP per half heart = his base HP / 6, and with no ability power in Isaac his AP
-- ratios use his bonus AD. He is ranged (525) with missile attacks and League mana (400 + 22 per level, 1.37 + 0.16
-- per level per second). The Arena values in the bin ({497ae878} mode overrides) are not used.
----------------------------------------------------------------------------------------------------
do   -- Xerath's helpers stay local to this block: main.lua's top level is close to Lua's 200-local limit
local XRD = {   -- index [rank + 1], exactly as the bin arrays (entry 1 is rank 0); mana costs are [rank]
    baseAd = 55, autoRange = 525, missileSpeed = 2000, asPerLevel = 0.0136, windup = 0.2,   -- 0.3 base - 0.1 offset
    mana = 400, manaLvl = 22, manaRegen = 1.37, manaRegenLvl = 0.16,
    -- XerathAscended2 (Mana Surge): every 16 s (tooltip) the next attack restores 30 + by-level breakpoints mana,
    -- twice that against champions; kills take 3.5 s off the cooldown
    P = { cd = 16, killRefund = 3.5, level1 = 30, champMult = 2,
          perLevel = { { 16, 15 }, { 11, 12 }, { 7, 9 }, { 4, 6 }, { 2, 3 } } },   -- { from level, mana per level }
    -- XerathArcanopulseChargeUp + XerathArcanopulse2: charge (castRange 750 growing to castRadius 1500 over 1.5 s, up
    -- to the 3 s channel), slowing himself 20% (StartingSelfSlow) +10% (RampingSlow) every 0.5 s up to 50%; on
    -- release a 0.5 s cast (Arcanopulse2 mCastTime), then a 145-wide beam hits everything in the line. Not releasing
    -- refunds half the mana (ManaRefundFail).
    Q = { base = { 30, 70, 110, 150, 190, 230, 270 }, ap = 0.9, cd = { 10, 9, 8, 7, 6, 5, 5 }, cost = { 80, 90, 100, 110, 120 },
          minRange = 750, maxRange = 1500, growTime = 1.5, hold = 3, width = 72.5, slowFrom = 0.2, slowStep = 0.1,
          slowEvery = 0.5, slowMax = 0.5, refund = 0.5, castTime = 0.5 },
    -- XerathArcaneBarrage2: 0.25 s cast, the blast lands 0.5 s after (DamageDelay); 250 radius (castRadiusSecondary),
    -- the 100 centre (castRadius) deals 1.667x and slows 55-85% decaying to the 25% over 2.5 s
    W = { base = { 15, 50, 85, 120, 155, 190, 225 }, ap = 0.65, sweet = 1.667, slow = 0.25,
          sweetSlow = { 0.55, 0.6, 0.65, 0.7, 0.75, 0.8, 0.85 }, slowTime = 2.5, delay = 0.5, castTime = 0.25, range = 1000,
          radius = 250, center = 100, cd = { 15, 14, 13, 12, 11, 10, 9 }, cost = { 80, 90, 100, 110, 120 } },
    -- XerathMageSpear (+ XerathMageSpearMissile): 1400 speed, 60 wide, 1125 range; stuns the first enemy hit for
    -- 0.5 + 0.17 s per 100 units between him and it, 0.75 to 2.25 s
    E = { base = { 40, 70, 100, 130, 160, 190, 220 }, ap = 0.45, stunMin = 0.75, stunMax = 2.25, stunBase = 0.5,
          stunPer100 = 0.17, range = 1125, width = 60, aimWidth = 70, speed = 1400, castTime = 0.25,
          cd = { 13.5, 13, 12.5, 12, 11.5, 11, 11 }, cost = { 60, 65, 70, 75, 80 } },
    -- XerathLocusOfPower2 (+ XerathLocusPulse): a 10 s channel with 4/5/6 recasts, 0.6 s apart (CDPerShot); each
    -- shell takes 0.6 s to fall (mTravelTime) on a 200 radius (AoESize). Each champion hit adds RampBaseDamage + 5% to
    -- the later shells. No recast at all: half the cooldown back (FailCastRefund).
    R = { base = { 120, 170, 220, 270 }, ap = 0.45, ramp = { 15, 20, 25, 30 }, rampAp = 0.05, shots = { 3, 4, 5, 6 },
          duration = 10, radius = 200, perShot = 0.6, delay = 0.6, cd = { 130, 130, 115, 100 }, cost = 100,
          failRefund = 0.5, range = 5000, firstShot = 0.5 },
}
XR.D = XRD
ANIM_LEN.xerath_attack1, ANIM_LEN.xerath_attack2, ANIM_LEN.xerath_attack3, ANIM_LEN.xerath_crit = 1.0, 1.0, 1.0, 1.0
ANIM_LEN.xerath_spell1, ANIM_LEN.xerath_spell3, ANIM_LEN.xerath_spell4 = 1.43, 1.0, 1.0
ANIM_LEN.xerath_channel_windup, ANIM_LEN.xerath_channel = 1.0, 1.0
ANIM_LEN.spell5start, ANIM_LEN.spell5loop, ANIM_LEN.spell5end = 0.77, 2.37, 0.87
IMPACT.xerath_attack3, IMPACT.xerath_attack2, IMPACT.xerath_crit = 10, 10, 10.5   -- castFrame: the bolt leaves
local MAGIC = { 0.47, 0.62, 1.0 }   -- League's magic damage numbers
-- (his arcane bonds between the floating stones are his skin's idleParticlesEffects: IDLEFX plays them, mod/idle_fx.lua)
local CHANNEL_BONE = "BUFFBONE_GLB_CHANNEL_LOC"   -- the joint in front of his chest that his channels gather at

function XR.reset()
    A.XR = { Q = { cd = 0 }, W = { cd = 0, zones = {}, slows = {} }, E = { cd = 0 }, R = { cd = 0, active = 0, shells = {} },
             P = { cd = 0 }, missiles = {}, cast = nil, mana = nil, maxMana = nil }
end

function XR.maxMana() return XRD.mana + XRD.manaLvl * (charLevel() - 1) + LI.itemMana() end
function XR.bonusAd(player) return math.max(0, ad(player) / DMG_PER_LEAGUE - (XRD.baseAd + BASE.xerath.adLvl * (charLevel() - 1))) end
function XR.ap(player) return LI.ap(XR.bonusAd(player), 0) end
function XR.charging() return A.XR ~= nil and A.XR.Q.charge ~= nil end
function XR.channeling() return A.XR ~= nil and A.XR.R.active > 0 end
function XR.locked() local X = A.XR; return X ~= nil and (X.cast ~= nil or X.Q.fire ~= nil or X.R.active > 0) end
function XR.busy() return XR.locked() or XR.charging() end
function XR.range() return XRD.autoRange end
local function cost(t, rank) return t[math.min(#t, math.max(1, rank))] end

-- Mana Surge's mana: 30 at level 1, then +3 a level (2-3), +6 (4-6), +9 (7-10), +12 (11-15), +15 (16-18)
function XR.manaRestore(champ)
    local v = XRD.P.level1
    for l = 2, charLevel() do
        for _, s in ipairs(XRD.P.perLevel) do if l >= s[1] then v = v + s[2]; break end end
    end
    return champ and v * XRD.P.champMult or v
end

-- Arcanopulse range and self slow after `charge` frames of charging
function XR.qRange(charge)
    local g = math.min(1, charge / FPS / XRD.Q.growTime)
    return XRD.Q.minRange + (XRD.Q.maxRange - XRD.Q.minRange) * g
end
function XR.selfSlow()
    local Q = A.XR and A.XR.Q
    if not Q or not Q.charge then return 0 end
    return math.min(XRD.Q.slowMax, XRD.Q.slowFrom + XRD.Q.slowStep * math.floor(Q.charge / FPS / XRD.Q.slowEvery))
end

function XR.attackInterval(interval)
    return math.max(4, math.floor(interval / (1 + XRD.asPerLevel * (charLevel() - 1)) + 0.5))
end

-- League's attack clips: "Attack1" is xerath_attack3.anm (XerathBasicAttack, from the right arm), "Attack2" is
-- xerath_attack2.anm (XerathBasicAttack2, the left). A Mana Surge attack plays XerathManaAttack's sounds.
function XR.attackAnim(n)
    local snd = n == 0 and "sfx_Xerath_XerathBasicAttack" or "sfx_Xerath_XerathBasicAttack2"
    if A.XR.P.cd <= 0 then snd = "sfx_Xerath_XerathManaAttack" end
    return (n == 0 and "xerath_attack3" or "xerath_attack2"), snd
end

local function spend(amount)
    amount = amount * LI.costMult()
    local X = A.XR
    if (X.mana or 0) < amount then
        logOnce("xrmana" .. amount .. "@" .. Isaac.GetFrameCount() // 300, "Xerath: not enough mana for a", amount, "mana ability")
        return false
    end
    X.mana = X.mana - amount
    return true
end

local function xrHit(player, e, isaacDmg, col)
    local n = #DMGTXT
    LI.kind = col and "magic" or nil
    bladeHit(player, e, isaacDmg, true)
    if col and #DMGTXT > n then DMGTXT[n + 1].col = col end
end

local function moveVfx(id, pos)
    if id and VFX[id] then VFX[id].pos, VFX[id].left = pos, frames(1) end
end

local function startCast(kind, aim, anim, castTime)
    A.XR.cast = { kind = kind, aim = aim, left = math.max(1, frames(castTime)) }
    S.swing, S.path = nil, nil
    playAction(anim, 1, dirTo(getPlayer().Position, aim), true)
end

----------------------------------------------------------------------------------------------------
-- Xerath attacks and Mana Surge: an arcane bolt that flies to the target at 2000 units/s. While Mana Surge is
-- up, the attack that lands restores mana (double on bosses and champion enemies) and starts its 16 s cooldown.
----------------------------------------------------------------------------------------------------
function XR.launch(player, sw)
    local surge = sw.snd == "sfx_Xerath_XerathManaAttack"
    play(sw.snd .. "_OnMissileLaunch", 0.8)
    local m = { target = sw.target, pos = player.Position, speed = perFrame(XRD.missileSpeed), surge = surge }
    m.vfx = vfx("Xerath_BA_mis", { pos = m.pos, dir = sw.dir, height = 100, track = 1 })
    if not m.vfx then fx("z_mote", m.pos, { w = 70, life = 0.08, add = true }) end
    A.XR.missiles[#A.XR.missiles + 1] = m
    if math.random() < 0.08 then vo(sw.anim == "xerath_attack2" and "vo_Xerath_XerathBasicAttack2_cast3D" or "vo_Xerath_XerathBasicAttack_cast3D") end
end

local function autoLands(player, m)
    local t = m.target
    local base = ad(player) * C.autoDamageMult
    local dealt = LI.autoDamage(player, t, base)   -- crits
    local crit = dealt > base * 1.01
    xrHit(player, t, dealt, nil)
    LI.onAutoHit(player, t, dealt / DMG_PER_LEAGUE)
    local P = A.XR.P
    if P.cd <= 0 then   -- Mana Surge
        local champ = not t.isGrid and not isFire(t) and isChampion(t)
        local X = A.XR
        X.mana = math.min(XR.maxMana(), (X.mana or 0) + XR.manaRestore(champ))
        P.cd = frames(XRD.P.cd)
        play("sfx_Xerath_XerathManaAttack_OnHit", 0.9)
        vfx("Xerath_P_ManaRestore", { model = true, bone = CHANNEL_BONE })
    else
        play(crit and "sfx_Xerath_XerathCritAttack_OnHit" or "sfx_Xerath_XerathBasicAttack_OnHit", 0.9)
    end
    vfx(crit and "Xerath_BA_tar_crit" or "Xerath_BA_tar", { follow = (not t.isGrid) and t or nil, pos = t.Position, height = midHeight(t) })
    if not hasVfx() then fx("z_nova", t.Position, { w = 90, add = true, life = 0.2 }) end
end

local function updateMissiles(player)
    local list = A.XR.missiles
    for i = #list, 1, -1 do
        local m = list[i]
        local t = m.target
        if not validTarget(t) then
            vfxStop(m.vfx); table.remove(list, i)
        else
            local d = t.Position - m.pos
            local len = d:Length()
            if len <= m.speed + (t.Size or 10) then
                vfxStop(m.vfx); table.remove(list, i)
                autoLands(player, m)
            else
                m.pos = m.pos + d * (m.speed / len)
                moveVfx(m.vfx, m.pos)
                if not m.vfx then fx("z_mote", m.pos, { w = 70, life = 0.07, add = true }) end
            end
        end
    end
end

local function surgeReady()   -- Mana Surge is back: League's buff sound (the HUD slot lights up as its buff icon)
    play("sfx_Xerath_XerathManaAttack_buffactivate", 0.8)
end

local function updatePassive(player)
    local P = A.XR.P
    if P.cd > 0 then
        P.cd = P.cd - 1
        if P.cd == 0 then surgeReady() end
    end
end

function XR.onKill()   -- Mana Surge: every kill takes 3.5 s off its cooldown
    local P = A.XR and A.XR.P
    if P and P.cd > 0 then
        P.cd = math.max(0, P.cd - frames(XRD.P.killRefund))
        if P.cd == 0 then surgeReady() end
    end
end

----------------------------------------------------------------------------------------------------
-- Xerath Q: Arcanopulse. Hold Q to charge (range grows, he slows himself), release to fire the beam.
----------------------------------------------------------------------------------------------------
function XR.qStart(player)
    local Q = A.XR.Q
    if A.rank.Q == 0 or Q.cd > 0 or XR.busy() or not spend(cost(XRD.Q.cost, A.rank.Q)) then return end
    Q.charge, Q.paid = 0, cost(XRD.Q.cost, A.rank.Q)
    S.swing = nil
    if S.action and S.action.interruptible then S.action = nil end   -- straight into the charge pose
    -- the charge-up sounds last the whole 3 s charge in League's files: they belong to the charge and stop on release
    Q.snds = { play("sfx_Xerath_XerathArcanopulseChargeUp_OnCast"),
               play("sfx_Xerath_XerathArcanopulseChargeUp_OnBuffActivate", 0.8) }
    Q.hum = play("sfx_Xerath_XerathQSoundBuff_OnBuffCast", 0.7)
    Q.fx = { vfx("Xerath_Q_cas_charge", { model = true, bone = CHANNEL_BONE }),
             vfx("Xerath_Q_EnrageWep_buf_02", { model = true, bone = "bb_rhand" }),
             vfx("Xerath_Q_EnrageWep_buf_02", { model = true, bone = "bb_lhand" }) }
    speedCache(player)
    log("Xerath Q charge, rank", A.rank.Q)
end

local function qStopCharge(player)
    local Q = A.XR.Q
    Q.charge = nil
    for _, id in pairs(Q.fx or {}) do vfxStop(id) end
    Q.fx = nil
    if Q.hum then S.sndStop(Q.hum); Q.hum = nil end
    for _, id in pairs(Q.snds or {}) do S.sndStop(id) end
    Q.snds = nil
    if player then speedCache(player) end
end

function XR.qRelease(player, aim, failed)
    local Q = A.XR.Q
    local charge = Q.charge or 0
    qStopCharge(player)
    Q.cd = frames(at(XRD.Q.cd, A.rank.Q))
    if failed then   -- held past the channel: half the mana back
        local X = A.XR
        X.mana = math.min(XR.maxMana(), (X.mana or 0) + (Q.paid or 0) * XRD.Q.refund)
        log("Xerath Q not released: refund", (Q.paid or 0) * XRD.Q.refund)
        return
    end
    local d = dirTo(player.Position, aim)
    local range = XR.qRange(charge)
    local from = player.Position
    Q.fire = { from = from, dir = d, len = lu(range), left = frames(XRD.Q.castTime), full = range >= XRD.Q.maxRange - 1 }
    Q.fire.ret = vfx("Xerath_Q_aoe_reticle_green", { pos = from, dir = d, targetPos = from + d * lu(range), height = 10,
        targetHeight = 10, track = XRD.Q.castTime + 0.2 })
    vfx("Xerath_Q_cas", { model = true, bone = CHANNEL_BONE })
    S.swing, S.path = nil, nil
    playAction("xerath_spell1", 1, d, false)
    vo("vo_Xerath_XerathArcanopulse2_cast3D", 0.5)
    log("Xerath Q release, range", math.floor(range), "charge", string.format("%.2f", charge / FPS))
end

local function qFires(player)
    local Q = A.XR.Q
    local f = Q.fire
    Q.fire = nil
    vfxStop(f.ret)
    play(f.full and "sfx_Xerath_XerathArcanoPulse2_missilelaunchextended" or "sfx_Xerath_XerathArcanoPulse2_missilelaunch")
    local to = f.from + f.dir * f.len
    vfx("Xerath_Q_beam", { pos = f.from, dir = f.dir, height = 100, targetPos = to, targetHeight = 60, track = 1 })
    if not hasVfx() then
        local mid = f.from + f.dir * (f.len / 2)
        fx("q_beam", mid, { dir = f.dir, w = XRD.Q.width, h = f.len / LU, life = 0.35, add = true })
    end
    S.poopLine(f.from, f.dir, f.len, lu(XRD.Q.width))
    local rank, perp = A.rank.Q, Vector(-f.dir.Y, f.dir.X)
    local dmg = (at(XRD.Q.base, rank) + XRD.Q.ap * XR.ap(player)) * DMG_PER_LEAGUE
    local hit = 0
    for _, e in ipairs(enemiesNear(f.from, f.len + 60)) do
        local along, side = S.bodyLine(e, f.from, f.dir)   -- feet to head, not just the feet
        if along >= -e.Size and along <= f.len + e.Size and side <= lu(XRD.Q.width) + e.Size then   -- 72.5 is centre to edge (League: 145 wide); it was halved
            xrHit(player, e, dmg, MAGIC)
            if not e.isGrid then vfx("Xerath_Q_tar", { follow = e, height = midHeight(e) }) end
            hit = hit + 1
        end
    end
    if hit > 0 then play("sfx_Xerath_XerathArcanopulse2_hit") end
    log("Xerath Q hit", hit)
end

local function updateQ_(player)
    local Q = A.XR.Q
    if Q.cd > 0 and not Q.charge then Q.cd = math.max(0, Q.cd - LI.haste("Q")) end
    if Q.charge then
        local before = XR.selfSlow()
        Q.charge = Q.charge + 1
        if XR.selfSlow() ~= before then speedCache(player) end
        if Q.charge > frames(XRD.Q.hold) then XR.qRelease(player, player.Position, true) end
    end
    if Q.fire then
        Q.fire.left = Q.fire.left - 1
        if Q.fire.left <= 0 then qFires(player) end
    end
end

----------------------------------------------------------------------------------------------------
-- Xerath W: Eye of Destruction. After a moment the blast lands; the centre hits harder and slows more.
----------------------------------------------------------------------------------------------------
function XR.wTarget(player, aim)
    local d = aim - player.Position
    local r = lu(XRD.W.range)
    if d:Length() > r then d = d:Normalized() * r end
    return player.Position + d
end

function XR.castW(player, aim)
    local W = A.XR.W
    if A.rank.W == 0 or W.cd > 0 or XR.busy() or not spend(cost(XRD.W.cost, A.rank.W)) then return end
    W.cd = frames(at(XRD.W.cd, A.rank.W))
    local pos = XR.wTarget(player, aim)
    startCast("W", pos, "xerath_spell4", XRD.W.castTime)
    play("sfx_Xerath_XerathArcaneBarrage2_OnCast")
    play("sfx_Xerath_XerathArcaneBarrage2_buffactivate", 0.8)
    vo("vo_Xerath_XerathArcaneBarrage2_cast3D", 0.5)
    vfx("Xerath_W_cas", { model = true, bone = CHANNEL_BONE })
    local z = { pos = pos, left = frames(XRD.W.delay) }
    z.vfx = vfx("Xerath_W_aoe_green", { pos = pos, track = XRD.W.delay + 0.3 })
    W.zones[#W.zones + 1] = z
    log("Xerath W rank", A.rank.W)
end

local function wLands(player, z)
    vfxStop(z.vfx)
    vfx("Xerath_W_aoe_explosion", { pos = z.pos })
    if not hasVfx() then
        fx("w_blastdome", z.pos, { w = XRD.W.radius * 2.2, life = 0.5, add = true, grow = 0.2 })
        fx("w_scorch", z.pos, { w = XRD.W.radius * 2, life = 1.2, layer = 0, a = 0.8 })
    end
    play("sfx_Xerath_XerathArcaneBarrage2_explosion")
    local rank = A.rank.W
    local dmg = (at(XRD.W.base, rank) + XRD.W.ap * XR.ap(player)) * DMG_PER_LEAGUE
    local direct = false
    S.poopCircle(z.pos, lu(XRD.W.radius))
    for _, e in ipairs(enemiesNear(z.pos, lu(XRD.W.radius) + 40)) do
        local dist = e.Position:Distance(z.pos)
        if dist <= lu(XRD.W.radius) + (e.Size or 10) then
            local center = dist <= lu(XRD.W.center) + (e.Size or 10)
            xrHit(player, e, center and dmg * XRD.W.sweet or dmg, MAGIC)
            if not e.isGrid then
                vfx("Xerath_W_tar", { follow = e, height = midHeight(e) })
                if center then vfx("Xerath_w_tar_directhit", { follow = e, height = midHeight(e) }); direct = true end
                local W = A.XR.W
                W.slows[#W.slows + 1] = { e = e, from = center and at(XRD.W.sweetSlow, rank) or XRD.W.slow,
                                          left = frames(XRD.W.slowTime), total = frames(XRD.W.slowTime) }
            end
        end
    end
    if direct then play("sfx_Xerath_XerathArcaneBarrage2_hitdirect") end
end

local function updateW_(player)
    local W = A.XR.W
    if W.cd > 0 then W.cd = math.max(0, W.cd - LI.haste("W")) end
    for i = #W.zones, 1, -1 do
        local z = W.zones[i]
        z.left = z.left - 1
        if z.left <= 0 then table.remove(W.zones, i); wLands(player, z) end
    end
    -- the slows: the centre's strong slow decays to the normal 25% over its 2.5 s
    for i = #W.slows, 1, -1 do
        local s = W.slows[i]
        s.left = s.left - 1
        if s.left <= 0 or not s.e:Exists() then
            table.remove(W.slows, i)
        elseif s.left % 3 == 0 or s.left == s.total - 1 then
            local cur = XRD.W.slow + (s.from - XRD.W.slow) * (s.left / s.total)
            LI.onCc(s.e, "slow")
            s.e:AddSlowing(EntityRef(player), 4, 1 - cur, Color(0.55, 0.7, 1.0, 1, 0, 0, 0))
        end
    end
end

----------------------------------------------------------------------------------------------------
-- Xerath E: Shocking Orb. Hits the first enemy; the farther it was from him, the longer the stun.
----------------------------------------------------------------------------------------------------
function XR.castE(player, aim)
    local E = A.XR.E
    if A.rank.E == 0 or E.cd > 0 or XR.busy() or not spend(cost(XRD.E.cost, A.rank.E)) then return end
    E.cd = frames(at(XRD.E.cd, A.rank.E))
    startCast("E", aim, "xerath_spell3", XRD.E.castTime)
    play("sfx_Xerath_XerathMageSpear_OnCast")
    vo("vo_Xerath_XerathMageSpear_cast3D", 0.5)
    log("Xerath E rank", A.rank.E)
end

local function fireE(player, aim)
    local d = dirTo(player.Position, aim)
    play("sfx_Xerath_XerathMageSpearMissile_OnMissileLaunch")
    local m = { pos = player.Position, dir = d, left = lu(XRD.E.range), speed = perFrame(XRD.E.speed) }
    m.vfx = vfx("Xerath_E_mis", { pos = m.pos, dir = d, height = 100, track = 1 })
    A.XR.E.mis = m
end

function XR.stun(dist)   -- League units between him and the target when the orb hits
    return math.max(XRD.E.stunMin, math.min(XRD.E.stunMax, XRD.E.stunBase + XRD.E.stunPer100 * dist / 100))
end

local function updateE_(player)
    local E = A.XR.E
    if E.cd > 0 then E.cd = math.max(0, E.cd - LI.haste("E")) end
    local m = E.mis
    if not m then return end
    local step = math.min(m.speed, m.left)
    local e = firstInLine(m.pos, m.dir, step, lu(XRD.E.width))
    m.pos = m.pos + m.dir * step
    m.left = m.left - step
    moveVfx(m.vfx, m.pos)
    if not m.vfx then fx("z_mote", m.pos, { w = 90, life = 0.07, add = true }) end
    if e then
        local rank = A.rank.E
        xrHit(player, e, (at(XRD.E.base, rank) + XRD.E.ap * XR.ap(player)) * DMG_PER_LEAGUE, MAGIC)
        local stun = XR.stun(player.Position:Distance(e.Position) / LU)
        LI.onCc(e, "stun")
        e:AddFreeze(EntityRef(player), frames(stun))
        play("sfx_Xerath_XerathMageSpearMissile_hitchamp")
        vfx("Xerath_E_Explosion", { pos = e.Position, height = midHeight(e) })
        vfx("Xerath_E_tar", { follow = e, height = midHeight(e), track = stun })
        log("Xerath E stun", string.format("%.2f", stun))
        vfxStop(m.vfx); E.mis = nil
    elseif m.left <= 0 or not game:GetRoom():IsPositionInRoom(m.pos, 0) then
        vfxStop(m.vfx); E.mis = nil
    end
end

----------------------------------------------------------------------------------------------------
-- Xerath R: Rite of the Arcane. He roots himself for up to 10 s; each R press drops an arcane shell at the cursor.
-- A move order ends it early, as in League.
----------------------------------------------------------------------------------------------------
function XR.rTarget(player, aim)
    local d = aim - player.Position
    local r = lu(XRD.R.range)
    if d:Length() > r then d = d:Normalized() * r end
    return player.Position + d
end

function XR.rStart(player)
    local R = A.XR.R
    if A.rank.R == 0 or R.cd > 0 or XR.busy() or not spend(XRD.R.cost) then return end
    local rr = rankR()
    R.active, R.shots, R.fired, R.ramp, R.next, R.loopT = frames(XRD.R.duration), at(XRD.R.shots, rr), 0, 0, frames(XRD.R.firstShot), 0
    R.face = dirTo(player.Position, mouseWorld())
    S.swing, S.attackTarget, S.moveTarget, S.path, S.aiming = nil, nil, nil, nil, nil
    play("sfx_Xerath_XerathLocusOfPower2_OnCast")
    play("sfx_Xerath_XerathLocusOfPower2_OnBuffActivate", 0.8)
    vo("vo_Xerath_XerathLocusOfPower2_cast3D", nil, true)
    R.buf = vfx("Xerath_R_buf", { model = true })
    R.ring = vfx("Xerath_R_buf_range1_green", { follow = player, pos = player.Position, track = XRD.R.duration + 1 })
    playAction("spell5start", 1, R.face, false)
    log("Xerath R rank", A.rank.R, "shots", R.shots)
end

function XR.rEnd(player, why)
    local R = A.XR.R
    if R.active <= 0 then return end
    R.active = 0
    local cd = at(XRD.R.cd, rankR())
    if R.fired == 0 then cd = cd * (1 - XRD.R.failRefund) end   -- never recast: half the cooldown back
    R.cd = frames(cd)
    vfxStop(R.buf); vfxStop(R.ring); R.buf, R.ring = nil, nil
    play("sfx_Xerath_XerathLocusOfPower2_OnBuffDeactivate")
    playAction("spell5end", 1, R.face, true)
    log("Xerath R ended (" .. why .. "), shots fired", R.fired)
end

local function rShot(player, aim)
    local R = A.XR.R
    if R.next > 0 or R.fired >= R.shots then return end
    local pos = XR.rTarget(player, aim)
    R.fired, R.next = R.fired + 1, frames(XRD.R.perShot)
    local sh = { pos = pos, from = player.Position, left = frames(XRD.R.delay), total = frames(XRD.R.delay) }
    -- League's shell climbs out of his hands and drops onto the spot from high up: an arc, higher the further it goes
    sh.apex = 160 + 0.45 * (pos - player.Position):Length() / LU
    sh.ret = vfx("Xerath_R_aoe_reticle_green", { pos = pos, track = XRD.R.delay + 0.2 })
    sh.mis = vfx("Xerath_R_mis", { pos = player.Position, height = 160, track = 1 })
    R.shells[#R.shells + 1] = sh
    play("sfx_Xerath_XerathLocusPulse_OnMissileLaunch")
    R.face = dirTo(player.Position, pos)
    if R.fired >= R.shots then XR.rEnd(player, "out of shots") end
end

local function rLands(player, sh)
    local R = A.XR.R
    vfxStop(sh.ret); vfxStop(sh.mis)
    local rr = rankR()
    local bonus = XR.ap(player)
    local dmg = (at(XRD.R.base, rr) + XRD.R.ap * bonus + R.ramp) * DMG_PER_LEAGUE
    local champs, hit = 0, 0
    S.poopCircle(sh.pos, lu(XRD.R.radius))
    for _, e in ipairs(enemiesNear(sh.pos, lu(XRD.R.radius) + 40)) do
        if e.Position:Distance(sh.pos) <= lu(XRD.R.radius) + (e.Size or 10) then
            xrHit(player, e, dmg, MAGIC)
            hit = hit + 1
            if not e.isGrid and isChampion(e) then champs = champs + 1 end
        end
    end
    -- each champion hit adds the ramp damage to the shells still to come
    R.ramp = R.ramp + champs * (at(XRD.R.ramp, rr) + XRD.R.rampAp * bonus)
    vfx("Xerath_R_aoe_miss", { pos = sh.pos })
    if not hasVfx() then fx("z_mortar", sh.pos, { w = XRD.R.radius * 2.4, life = 0.6, add = true, grow = 0.3 }) end
    play("sfx_Xerath_XerathLocusOfPower2_hit")
    game:ShakeScreen(5)
    if hit > 0 then log("Xerath R shell hit", hit, "ramp now", R.ramp) end
end

local function updateR_(player)
    local R = A.XR.R
    if R.cd > 0 and R.active <= 0 then R.cd = math.max(0, R.cd - LI.haste("R")) end
    if R.active > 0 then
        R.active = R.active - 1
        if R.next > 0 then R.next = R.next - 1 end
        if not R.buf and hasVfx() then R.buf = vfx("Xerath_R_buf", { model = true }) end   -- remade after a new room
        if R.active == 0 then R.active = 1; XR.rEnd(player, "time") end
    end
    for i = #R.shells, 1, -1 do
        local sh = R.shells[i]
        sh.left = sh.left - 1
        local t = 1 - sh.left / sh.total
        moveVfx(sh.mis, sh.from + (sh.pos - sh.from) * t)   -- the bolt flies onto the spot, on its arc
        if sh.mis and VFX[sh.mis] then
            VFX[sh.mis].dir = sh.pos - sh.from
            VFX[sh.mis].height = 160 * (1 - t) + sh.apex * 4 * t * (1 - t)
        end
        if sh.left <= 0 then table.remove(R.shells, i); rLands(player, sh) end
    end
end

----------------------------------------------------------------------------------------------------
-- Xerath per frame, input, look, HUD
----------------------------------------------------------------------------------------------------
function XR.tick(player)
    local X = A.XR
    local mx = XR.maxMana()
    if not X.mana then X.mana, X.maxMana = mx, mx end
    if mx > X.maxMana then X.mana = X.mana + (mx - X.maxMana) end   -- level ups add the new mana, as in League
    X.maxMana = mx
    X.mana = math.min(mx, X.mana + (XRD.manaRegen + XRD.manaRegenLvl * (charLevel() - 1)) * LI.manaRegenMult() / FPS)
    local c = X.cast
    if c then
        c.left = c.left - 1
        if c.left <= 0 then
            X.cast = nil
            if c.kind == "E" then fireE(player, c.aim) end
        end
    end
    updateMissiles(player)
    updatePassive(player)
    updateQ_(player)
    updateW_(player)
    updateE_(player)
    updateR_(player)
end

-- Q: hold to charge, release to fire. W and E: hold to aim, release to cast. R: press to start the rite, then
-- each press fires a shell at the cursor; a right-click move order ends it.
function XR.keys(player, ci, aim)
    local X = A.XR
    local qDown = Input.IsButtonPressed(KEYS.Q, ci)
    if qDown and not S.keyDown.Q then XR.qStart(player) end
    if not qDown and S.keyDown.Q and X.Q.charge then XR.qRelease(player, aim, false) end
    S.keyDown.Q = qDown
    for _, k in ipairs({ "W", "E" }) do
        local down = Input.IsButtonPressed(KEYS[k], ci)
        if down and not S.keyDown[k] and S.learned(k) then S.aiming = k end
        if not down and S.keyDown[k] and S.aiming == k then
            S.aiming = nil
            if k == "W" then XR.castW(player, aim) else XR.castE(player, aim) end
        end
        S.keyDown[k] = down
    end
    local rDown = Input.IsButtonPressed(KEYS.R, ci)
    if rDown and not S.keyDown.R then
        if X.R.active > 0 then rShot(player, aim) else XR.rStart(player) end
    end
    S.keyDown.R = rDown
    local right = Input.IsMouseBtnPressed(Mouse.MOUSE_BUTTON_RIGHT)
    if right and not X.rightWas and X.R.active > 0 and not LI.overHud() then XR.rEnd(player, "move order") end
    X.rightWas = right
    if S.aiming and right then S.aiming = nil end
end

function XR.newRoom(player)   -- nothing in flight carries over to the next room
    local X = A.XR
    if X.Q.charge then XR.qRelease(player, player and player.Position or Vector(0, 0), true) end
    if X.R.active > 0 and player then XR.rEnd(player, "new room") end
    X.missiles, X.Q.fire, X.E.mis, X.W.zones, X.W.slows, X.R.shells, X.cast = {}, nil, nil, {}, {}, {}, nil
    X.R.buf, X.R.ring = nil, nil   -- cleared with the room's effects; the kit remakes them
end

-- The charge and the rite hold their own poses: Channel_WNDUP into the Channel loop while Q charges, Spell5Loop
-- while the rite runs (after Spell5Start). Returns anim, time, flags (2: play once, 0: loop), facing; or nil.
function XR.pose(player, dt)
    local X = A.XR
    if not X then return nil end
    if X.R.active > 0 then
        X.R.loopT = (X.R.loopT or 0) + dt
        return "spell5loop", X.R.loopT, 0, X.R.face
    end
    if X.Q.charge then
        local t = X.Q.charge / FPS
        local w = ANIM_LEN.xerath_channel_windup
        local face = dirTo(player.Position, mouseWorld())
        if t < w then return "xerath_channel_windup", t, 2, face end
        return "xerath_channel", t - w, 0, face
    end
    return nil
end

function XR.locomotion(moving, speed)
    -- he floats: no footfalls to measure, so the run cycle plays at 1x at his base 340 move speed
    if moving then return "xerath_run", BASE.xerath.ms end
    return "xerath_idle1", BASE.xerath.ms
end

function XR.slots(player, slot, cdSec, flags)
    local X = A.XR
    slot(0, "icon_passive", cdSec(X.P.cd), XRD.P.cd, X.P.cd <= 0 and 1 or 0, "", 0, 0)
    slot(1, "icon_q", cdSec(X.Q.cd, "Q"), at(XRD.Q.cd, A.rank.Q), flags("Q", X.Q.charge and 1 or 0), "", A.rank.Q, 5)
    slot(2, "icon_w", cdSec(X.W.cd, "W"), at(XRD.W.cd, A.rank.W), flags("W"), "", A.rank.W, 5)
    slot(3, "icon_e", cdSec(X.E.cd, "E"), at(XRD.E.cd, A.rank.E), flags("E"), "", A.rank.E, 5)
    local on = X.R.active > 0
    slot(4, "icon_r", on and 0 or cdSec(X.R.cd, "R"), at(XRD.R.cd, rankR()), flags("R", on and 1 or 0),
        on and tostring(X.R.shots - X.R.fired) or "", A.rank.R, 3)
end

function XR.tooltips(player, t, fmt, rankLine)
    local bonus = XR.ap(player)
    t[0] = { "Mana Surge", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(XR.manaRestore(true)), fmt(XR.manaRestore(false))) }
    local rq = A.rank.Q
    t[1] = { "Arcanopulse", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(at(XRD.Q.base, rq) + XRD.Q.ap * bonus), fmt(XRD.Q.minRange), fmt(XRD.Q.maxRange), rankLine("Q", 5),
        fmt(at(XRD.Q.cd, rq)), fmt(cost(XRD.Q.cost, rq))) }
    local rw = A.rank.W
    local wd = at(XRD.W.base, rw) + XRD.W.ap * bonus
    t[2] = { "Eye of Destruction", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(wd), fmt(wd * XRD.W.sweet), fmt(100 * at(XRD.W.sweetSlow, rw)), rankLine("W", 5), fmt(at(XRD.W.cd, rw)),
        fmt(cost(XRD.W.cost, rw))) }
    local re = A.rank.E
    t[3] = { "Shocking Orb", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(at(XRD.E.base, re) + XRD.E.ap * bonus), rankLine("E", 5), fmt(at(XRD.E.cd, re)), fmt(cost(XRD.E.cost, re))) }
    local rr = rankR()
    t[4] = { "Rite of the Arcane", string.format(
        "League's tooltip text (taken out of the history)",
        fmt(at(XRD.R.shots, rr)), fmt(at(XRD.R.base, rr) + XRD.R.ap * bonus), fmt(at(XRD.R.ramp, rr) + XRD.R.rampAp * bonus),
        rankLine("R", 3), fmt(at(XRD.R.cd, rr))) }
end

function XR.indicators(player, pos, aim, dir, p, k, col, castCol)
    local X = A.XR
    -- League's own indicators (mod/targeters.lua): Q's arrow and range ring grow as it charges, over the dim ghost
    -- of the fully charged arrow and ring; W's two blast circles; E's arrow; R's shell circle
    if X.Q.charge and TGT.draw("xerath", "XerathArcanopulseChargeUp", pos, aim, { rank = A.rank.Q, range = XRD.Q.minRange,
            charge = X.Q.charge / FPS / XRD.Q.growTime }) then
    elseif S.aiming == "W" and X.W.cd == 0 and TGT.draw("xerath", "XerathArcaneBarrage2", pos, aim, { rank = A.rank.W,
            range = XRD.W.range, radius = XRD.W.center, center = XR.wTarget(player, aim) }) then
    elseif S.aiming == "E" and X.E.cd == 0 and TGT.draw("xerath", "XerathMageSpear", pos, aim, { rank = A.rank.E,
            range = XRD.E.range, width = XRD.E.aimWidth }) then
    elseif X.Q.charge then
        native.ground("line", p.X, p.Y, dir.X, dir.Y, lu(XR.qRange(X.Q.charge)) * k, 2 * lu(XRD.Q.width) * k, col[1], col[2], col[3], col[4])
    elseif S.aiming == "W" and X.W.cd == 0 then
        native.ground("circle", p.X, p.Y, 0, 1, lu(XRD.W.range) * k, 2, col[1], col[2], col[3], col[4])
        local c = Isaac.WorldToScreen(XR.wTarget(player, aim))
        native.ground("circle", c.X, c.Y, 0, 1, lu(XRD.W.radius) * k, 3, col[1], col[2], col[3], col[4])
        native.ground("circle", c.X, c.Y, 0, 1, lu(XRD.W.center) * k, 2, col[1], col[2], col[3], col[4])
    elseif S.aiming == "E" and X.E.cd == 0 then
        native.ground("line", p.X, p.Y, dir.X, dir.Y, lu(XRD.E.range) * k, 2 * lu(XRD.E.aimWidth) * k, col[1], col[2], col[3], col[4])
    end
    if X.R.active > 0 and TGT.draw("xerath", "XerathLocusPulse", pos, aim, { rank = A.rank.R, radius = XRD.R.radius,
            center = XR.rTarget(player, aim), noRange = true }) then
    elseif X.R.active > 0 then   -- where the next shell will land
        local c = Isaac.WorldToScreen(XR.rTarget(player, aim))
        native.ground("circle", c.X, c.Y, 0, 1, lu(XRD.R.radius) * k, 3, col[1], col[2], col[3], col[4])
    end
    if hasVfx() then return end   -- League's own reticles show the beam, the blast zones and the shells
    if X.Q.fire then
        local f = X.Q.fire
        local s = Isaac.WorldToScreen(f.from)
        native.ground("line", s.X, s.Y, f.dir.X, f.dir.Y, f.len * k, 2 * lu(XRD.Q.width) * k, castCol[1], castCol[2], castCol[3], castCol[4])
    end
    for _, z in ipairs(X.W.zones) do
        local c = Isaac.WorldToScreen(z.pos)
        native.ground("circle", c.X, c.Y, 0, 1, lu(XRD.W.radius) * k, 3, castCol[1], castCol[2], castCol[3], castCol[4])
    end
    for _, sh in ipairs(X.R.shells) do
        local c = Isaac.WorldToScreen(sh.pos)
        native.ground("circle", c.X, c.Y, 0, 1, lu(XRD.R.radius) * k, 3, castCol[1], castCol[2], castCol[3], castCol[4])
    end
end
end   -- Xerath

----------------------------------------------------------------------------------------------------
-- The first four champions' kits in the registry (their sections above predate it)
----------------------------------------------------------------------------------------------------
champion("aatrox", { greet = "vo_Aatrox_FirstEncounter3DGeneral" })   -- the shared code's default path is his kit
champion("pyke", {
    greet = "vo_Pyke_Move2DFirst", hpToAd = true, windup = PY.D.windup, noTickVfx = true, newRoomLate = true,
    reset = PY.reset, busy = PY.busy, locked = PY.locked, tick = PY.tick, keys = PY.keys, locomotion = PY.locomotion,
    slots = PY.slots, tooltips = PY.tooltips, indicators = PY.indicators, newRoom = PY.newRoom, onDamage = PY.onDamage,
    ghost = PY.camo, noAutoAcquire = PY.camo,
    range = function() return PY.D.autoRange end,
    dashing = function() return A.PK ~= nil and A.PK.E.dash > 0 end,
    -- his passive: extra max health (hearts and League items) becomes AD, 14 HP : 1 AD
    adBonus = function(player) return PY.heartAd(player) + LI.itemHp() / PY.D.hpPerAd end,
    speedMult = function()   -- W's decaying burst; charging Q slows him 20%
        if not A.PK then return 1 end
        local m = 1 + PY.wSpeed()
        if A.PK.Q.charge then m = m * (1 - PY.D.Q.selfSlow) end
        return m
    end,
    attackAnim = function(n, player)
        PY.breakCamo(player)   -- attacking reveals him
        if n == 0 then return "pyke_attack1", "sfx_Pyke_PykeBasicAttack" end
        return "pyke_attack2", "sfx_Pyke_PykeBasicAttack2"
    end,
    meleeHit = function(player, t) vfx("Pyke_BA_Hit_Tar", { follow = t, height = midHeight(t) }) end,
    pose = function(player, dt, moving)   -- winding up Bone Skewer: his charge pose, facing the cursor
        local charge = A.PK and A.PK.Q.charge
        if not charge then return nil end
        return moving and "pyke_spell1_long_move" or "pyke_spell1_long_nomove", math.min(3.0, charge / FPS), 2,
            mouseWorld() - player.Position
    end,
    mana = function() if A.PK then return A.PK.mana or 0, PY.maxMana() end return 0, 0 end,
    cost = function(k) return PY.D.mana[k] and PY.manaCost(k) or 0 end,
    refill = function(f) if A.PK and A.PK.mana then local mx = PY.maxMana(); A.PK.mana = math.min(mx, A.PK.mana + mx * f) end end,
    grey = function() return A.PK and A.PK.grey or 0 end,
    cds = function() if A.PK then return A.PK.Q.cd, A.PK.W.cd, A.PK.E.cd, A.PK.R.cd end return 0, 0, 0, 0 end,
})
champion("kogmaw", {
    name = "KogMaw", greet = "vo_KogMaw_Laugh3DGeneral", killVo = "vo_KogMaw_Laugh3DGeneral", ranged = true, windup = KG.D.windup,
    reset = KG.reset, busy = KG.busy, locked = KG.locked, tick = KG.tick, keys = KG.keys, launch = KG.launch,
    attackInterval = KG.attackInterval, attackAnim = KG.attackAnim, range = KG.range, locomotion = KG.locomotion,
    slots = KG.slots, tooltips = KG.tooltips, indicators = KG.indicators, newRoom = KG.newRoom,
    ghost = function() return A.KG ~= nil and KG.zombie() end,
    ignoreHit = function() return A.KG ~= nil and KG.zombie() end,   -- already dead: Icathian Surprise
    onLethal = KG.startZombie,
    speedMult = function() return A.KG and 1 + KG.speedBonus() or 1 end,   -- 10% -> 40% while he runs on after death
    mana = function() if A.KG then return A.KG.mana or KG.maxMana(), KG.maxMana() end return 0, 0 end,
    cost = function(k)
        if k == "Q" then return KG.D.Q.cost elseif k == "W" then return KG.D.W.cost
        elseif k == "E" then return KG.D.E.cost[math.max(1, A.rank.E)] or KG.D.E.cost[#KG.D.E.cost] end
        return KG.rCost()
    end,
    refill = function(f) if A.KG and A.KG.mana then local mx = KG.maxMana(); A.KG.mana = math.min(mx, A.KG.mana + mx * f) end end,
    cds = function()
        local G = A.KG
        if not G then return 0, 0, 0, 0 end
        return G.Q and G.Q.cd or 0, G.W and G.W.cd or 0, G.E and G.E.cd or 0, G.R and G.R.cd or 0
    end,
})
champion("xerath", {
    greet = "vo_Xerath_Move2DStandard", killVo = "vo_Xerath_Kill3DAscended", ranged = true, windup = XR.D.windup,
    reset = XR.reset, busy = XR.busy, locked = XR.locked, tick = XR.tick, keys = XR.keys, launch = XR.launch,
    attackInterval = XR.attackInterval, attackAnim = XR.attackAnim, range = XR.range, locomotion = XR.locomotion,
    slots = XR.slots, tooltips = XR.tooltips, indicators = XR.indicators, newRoom = XR.newRoom, pose = XR.pose,
    onKill = function() XR.onKill() end,   -- Mana Surge: kills cut its cooldown
    speedMult = function() return A.XR and 1 - XR.selfSlow() or 1 end,   -- Arcanopulse's charging self slow
    mana = function() if A.XR then return A.XR.mana or XR.maxMana(), XR.maxMana() end return 0, 0 end,
    cost = function(k)
        local t = ({ Q = XR.D.Q.cost, W = XR.D.W.cost, E = XR.D.E.cost })[k]
        if t then return t[math.min(#t, math.max(1, A.rank[k]))] end
        return k == "R" and XR.D.R.cost or 0
    end,
    refill = function(f) if A.XR and A.XR.mana then local mx = XR.maxMana(); A.XR.mana = math.min(mx, A.XR.mana + mx * f) end end,
    cds = function() if A.XR then return A.XR.Q.cd, A.XR.W.cd, A.XR.E.cd, A.XR.R.cd end return 0, 0, 0, 0 end,
})
----------------------------------------------------------------------------------------------------
-- Champion toolkit. Champions after the first four are written as data in mod/champions/<champ>.lua (loaded below
-- through the native layer: Afterbirth+ has no include, and its require doesn't look in the mod's folder). Each file
-- gets this table T and calls T.define(key, def); the toolkit turns def into the kit hooks the shared code asks for.
-- Same mapping as Kog'Maw and Xerath: League "champions" are Isaac's bosses and champion enemies, League HP per half
-- heart = the champion's base HP / 6, AD is Isaac's Damage (3.5 = 60 AD), and with no ability power in Isaac AP
-- ratios use bonus AD.
--
-- def (numbers straight from `python scripts/champ_info.py <champ>`; arrays are the bin's, indexed [rank + 1], except
-- mana costs, which the bin indexes [rank]):
--   name, event          players.xml name and the name in League's sound events (default: key capitalised)
--   base                 { hp, hpLvl, regen, regenLvl, ad, adLvl, armor, armorLvl, mr, mrLvl, ms, range, as, asLvl,
--                          windupOffset }  (champ_info stats)
--   mana                 { base, perLevel, regen/s, regen/s per level } or nil for no resource
--   anims                { idle, run, runSpeed (League units/s the run clip covers at 1x), death, spawn (arrival clip),
--                          len = { [anm] = seconds }, impact = { [anm] = castFrame } }
--   attack               { anims = { anm, ... } (alternating), crit = anm, snd = { event, ... } (per anim),
--                          missile = { vfx, speed, height }, hit = vfx, critHit = vfx }
--   greet, killVo        voice lines
--   passive              { name, tip = function(T) -> text, cd(T) / cdTotal(T) / ready(T) / text(T) / icon(T) for its slot }
--   Q W E R              spells (below)
--   hooks                optional functions(T, ...): tick(player), onAutoHit(player, target, dealt) -> extra League
--                        damage, onSpellHit(ctx, e), onCast(ctx), onKill(player, npc), dealing(e, dmg, kind) -> dmg,
--                        speedMult(), asBonus(), adBonus(player), ap() -> extra AP, maxMana(base), haste(key) -> extra AH, critBonus() -> crit chance,
--                        resource() -> cur, max (a bar other than mana), minHp(player) -> League HP floor, freeCast() -> no costs,
--                        onLethal(player) -> true holds off death (then T.finishDeath), ignoreHit(player, ...),
--                        mitigate(player, dmg, flags, source) -> dmg, range(player, r, target), reset(), newRoom(player),
--                        attackAnim(n, player, t) -> anim, snd, slotText(key) -> text, active(key) -> bool,
--                        keepSwing(sw) -> true: a move order doesn't cancel the wind-up
--                        ranged() -> attacks fly as attack.missile now (else melee), noAttack() -> can't start attacks,
--                        autoMissile(sw) -> the auto's missile effect, launchAuto(player, sw) -> fires the attack itself
--                        rankKey(key) -> true when the kit spent a Ctrl+key itself (Kha'Zix's evolutions)
--                        skin() -> a form's model name, drawn in the champion's pose (Kayn's forms)
-- spell:
--   name, tip            League name; tip(T, rank, ctx) -> text without the rank/cooldown/cost line
--   kind                 "line" (skillshot), "target" (an enemy near the cursor), "circle" (ground area at the
--                        cursor), "cone", "self", "dash", "blink" or "custom" (fire = function(T, ctx))
--   cd, cost             seconds / mana (numbers or bin arrays)
--   cast                 cast time in seconds (the spell fires at its end; the champion can't move meanwhile)
--   anim, animRate       the clip the cast plays
--   range, width (centre to edge: League's mLineWidth, half the wiki's width), radius, angle (cone, degrees),
--   speed (missiles, 0 = instant), delay (circle: seconds to land)
--   pierce               line missiles go through everything (true) or that many enemies (a number); else the first
--   dmg                  { base, ap, ad (total AD ratio), bonusAd, maxHp (fraction of the target's max health),
--                          type = "magic" | "physical" | "true" }   (or function(T, rank, ctx, e) -> League damage,
--                        typed by dmgType)
--   cc                   { stun, root, knockup, fear, charm, slow = { amount, seconds }, knockback = units,
--                          pull = units }
--   self                 { shield = { base, ap, seconds }, heal = { base, ap }, buff = { ms, as, ad, seconds, decay } }
--   empower              the next basic attack: { dmg, cc, seconds, range, onHit(T, ctx, e) }
--   zone                 a lasting area: { seconds, every (s), dmg, slow = { amount }, vfx }
--   vfx                  { cast (on the model), tell (on the ground from his feet, as the cast starts: the area it
--                          will hit), mis, hit, area, start }   League effect keys
--   snd                  { cast, mis, hit }   sound events (default from the spell's League name in sp.spell)
--   vo                   voice line on cast (with sp.voChance)
--   onHit(T, ctx, e, dealt), onFire(T, ctx), canCast(T, ctx) -> bool
----------------------------------------------------------------------------------------------------
do   -- the toolkit's locals stay in this block (main.lua's top level is at Lua's 200-local limit)
local T = {}
S.T = T   -- for code after the block (drawModel, the HUD); T itself is local to it
local MAGIC_COL, PHYS_COL, TRUE_COL = { 0.47, 0.62, 1.0 }, { 1.0, 0.55, 0.18 }, { 1, 1, 1 }
local KEYS4 = { "Q", "W", "E", "R" }
local SLOT = { Q = 1, W = 2, E = 3, R = 4 }
local AATROX_AS = 0.651   -- the attack speed Isaac's tears are tuned to (C.autoDelayPerTear)

T.LU, T.FPS, T.DMG_PER_LEAGUE, T.C = LU, FPS, DMG_PER_LEAGUE, C
T.frames, T.lu, T.perFrame, T.at, T.dirTo = frames, lu, perFrame, at, dirTo
T.log, T.logOnce, T.fx, T.vfxStop, T.vfxKill, T.vo = log, logOnce, fx, vfxStop, vfxKill, vo
T.enemiesNear, T.validTarget, T.isChampion, T.midHeight, T.isFire = enemiesNear, validTarget, isChampion, midHeight, isFire
T.firstInLine, T.knockUp, T.heal, T.playAction, T.speedCache = firstInLine, knockUp, heal, playAction, speedCache
T.H, T.S, T.A = H, S, A
T.mod = mod   -- for a kit that needs one of Isaac's own callbacks (Zoe: active items count as summoner spells)
function T.champ() return CHAMP end
function T.kitDef(key) local k = KITS[key]; return k and k.def end   -- another champion's kit (Sylas casts their ultimates)
function T.airborne(e)   -- the knock-up an enemy is in (Yasuo's Last Breath), or nil
    local h0 = GetPtrHash(e)
    for _, h in ipairs(A.hops) do if h.left > 0 and h.e:Exists() and GetPtrHash(h.e) == h0 then return h end end
end
function T.addGold(n, pos) if LI and LI.addGold then LI.addGold(n, pos) end end
T.playAction = playAction   -- (anim, rate, dir, interruptible): a one-off clip outside a cast (Jax's Counter Strike)
function S.abilityShown(act) return math.min(act.len, 0.3) end
function S.isIntro(a)
    return (a:match("_in$") or a:match("into$") or a:match("intro") or a:match("runin$") or a:match("idlein$")
        or a:match("startup$") or a:match("_start$")) ~= nil
end
function T.vfx(key, o) return vfx(key, o) end
-- League's events that a champion's bank doesn't have (e.g. no _OnHit for an empowered attack) stay silent
local function playKnown(name, vol)
    local N = IsaacLeagueNative
    if N and N.soundhas and (N.soundhas(name) or 0) == 0 then return nil end
    return play(name, vol)
end
T.playKnown = playKnown
-- League ties charge-up, channel, loop and buff sounds to the ability's buff: they stop when it ends, and a new
-- cast restarts them instead of stacking another full copy. Sounds like that played while a key is being cast
-- (S.sndKey) or while a channel runs are remembered, and stopped by T.stopKeySounds (the next cast of that key,
-- T.startCd when a charge or toggle ends) or when the channel ends.
local HELD_SND = { "[Cc]harge", "[Cc]hannel", "[Ll]oop", "[Bb]uff[Aa]ctivate", "[Bb]uffactivate" }
local function heldSound(name)
    for _, pat in ipairs(HELD_SND) do if name:find(pat) then return true end end
    return false
end
function T.play(name, vol)
    local id = play(name, vol)
    S.trackSnd(name, id)
    return id
end
function S.trackSnd(name, id)
    if id and heldSound(name) then
        local ch = A.K and A.K.channel
        if ch then ch.snds = ch.snds or {}; ch.snds[#ch.snds + 1] = id end
        local key = S.sndKey
        if key then
            S.keySnd = S.keySnd or {}
            S.keySnd[key] = S.keySnd[key] or {}
            table.insert(S.keySnd[key], { id = id, frame = game:GetFrameCount() })
        end
    end
end
function T.stopKeySounds(key, minAge)
    local l = S.keySnd and S.keySnd[key]
    if not l then return end
    local now, keep = game:GetFrameCount(), {}
    for _, e in ipairs(l) do
        if now - e.frame >= (minAge or 0) then S.sndStop(e.id) else keep[#keep + 1] = e end
    end
    S.keySnd[key] = #keep > 0 and keep or nil
end
function T.mouse() return mouseWorld() end
function T.player() return getPlayer() end
function T.level() return charLevel() end
function T.rank(k) return A.rank[k] end
function T.room() return game:GetRoom() end
function T.frame() return game:GetFrameCount() end
function T.hasVfx() return hasVfx() end
function T.state() return A.K end
-- Isaac's own death, after a kit held it off (onLethal): the last half heart goes with an unblockable hit. The kit's
-- onLethal and ignoreHit must let this one through.
function T.finishDeath(player)
    player:AddSoulHearts(-player:GetSoulHearts())
    player:AddHearts(-(player:GetHearts() - 1))
    player:TakeDamage(1, DamageFlag.DAMAGE_INVINCIBLE, EntityRef(player), 0)
end
function T.stopMoving() S.moveTarget, S.path = nil, nil end   -- drop the right-click destination (after a teleport)
function T.moveVfx(id, pos, dir)
    local v = id and VFX[id]
    if v then v.pos, v.left = pos, frames(1); if dir then v.dir = dir end end
end
function T.aimVfx(id, pos)   -- moves a beam's far end (a hook's rope following its head); keep calling each frame
    local v = id and VFX[id]
    if v then v.targetPos, v.left = pos, frames(1) end
end
function T.keepVfx(id, sec)   -- a world effect Lua keeps on its spot this much longer
    local v = id and VFX[id]
    if v then v.left = math.max(v.left, frames(sec)) end
end

local function D() local k = KITS[CHAMP]; return k and k.def or {} end
local buffSum
local function buffSumLate(f) return buffSum(f) end
local function val(x, rank)
    if type(x) == "table" then return x[math.max(1, rank) + 1] or x[#x] end
    return x or 0
end
T.val = val
local function costOf(sp, rank)
    local c = sp.cost
    local m = LI.costMult()   -- Actualizer
    if type(c) == "function" then return (c(T, rank) or 0) * m end   -- a cost that changes (Kassadin's Riftwalk stacks)
    if type(c) == "table" then return (c[math.max(1, rank)] or c[#c] or 0) * m end
    return (c or 0) * m
end
T.costOf = costOf

-- League stats -------------------------------------------------------------------------------------
function T.baseAd() local b = D().base; return b.ad + b.adLvl * (charLevel() - 1) end
function T.totalAd(player) return ad(player or getPlayer()) / DMG_PER_LEAGUE end
function T.bonusAd(player) return math.max(0, T.totalAd(player) - T.baseAd()) end
-- Ability power: League items' AP, plus the bonus AD that comes from Isaac (his Damage ups; items' AD stays AD, as in
-- League), AP buffs and the kit's own (hooks.ap)
function T.ap(player)
    local hooks = D().hooks or {}
    return LI.ap(T.bonusAd(player), buffSumLate("ap") + (hooks.ap and hooks.ap(T) or 0))
end
function T.maxHp(player) return maxHp(player or getPlayer()) end
-- armor and magic resist: the champion's own by level (Isaac's balance is tuned to it) plus items and buffs
function T.bonusArmor() return LI.stat("armor") + buffSumLate("armor") end
function T.bonusMr() return LI.stat("mr") + buffSumLate("mr") end
function T.armor() local b = D().base; return (b.armor or 30) + (b.armorLvl or 4) * (charLevel() - 1) + T.bonusArmor() end
function T.mr() local b = D().base; return (b.mr or 30) + (b.mrLvl or 1.3) * (charLevel() - 1) + T.bonusMr() end
function T.crit()
    local hooks = D().hooks or {}
    return math.min(1, LI.stat("crit") + (hooks.critBonus and hooks.critBonus(T) or 0))
end
function T.critDamage() return 0.75 + LI.stat("critDmg") end
function T.itemCrit() return LI.stat("crit") end   -- crit chance from items alone (before the kit's critBonus)
function T.bonusAs() return LI.stat("as") + buffSumLate("as") end
function T.ms() return D().base.ms * (1 + T.bonusMs()) end
function T.bonusMs() return buffSumLate("ms") end
function T.byLevel(from, to) return from + (to - from) * (charLevel() - 1) / 17 end
function T.baseMaxMana()
    local m = D().mana
    if not m then return 0 end
    return m[1] + m[2] * (charLevel() - 1)
end
function T.maxMana()   -- hooks.maxMana(T, base) -> max, for kits that grow it (Ryze)
    local hooks = D().hooks or {}
    local base = T.baseMaxMana() + LI.itemMana()
    return hooks.maxMana and hooks.maxMana(T, base) or base
end
function T.bonusMana() return T.maxMana() - T.baseMaxMana() end
function T.mana() return A.K and A.K.mana or 0 end
function T.spend(amount)
    local K_ = A.K
    if not D().mana or amount <= 0 then return true end
    local hooks = D().hooks or {}
    if hooks.freeCast and hooks.freeCast(T) then return true end   -- e.g. Karthus's Death Defied
    if (K_.mana or 0) < amount then
        logOnce(CHAMP .. "mana" .. amount .. "@" .. Isaac.GetFrameCount() // 300, CHAMP, "not enough mana for a", amount, "mana ability")
        return false
    end
    K_.mana = K_.mana - amount
    return true
end
function T.restoreMana(amount)
    if A.K and A.K.mana then A.K.mana = math.min(T.maxMana(), A.K.mana + amount) end
end

function T.bonusHp(player)
    local b = D().base
    return math.max(0, T.maxHp(player) - (b.hp + b.hpLvl * (charLevel() - 1)))
end
-- League's ByCharLevelBreakpoints: a level-1 value, then a bonus every level that changes at the breakpoints
-- ({ level, bonus per level from there, one-off bonus at that level })
function T.breakpoints(l1, initial, bps)
    local v, per = l1, initial
    for L = 2, charLevel() do
        for _, b in ipairs(bps) do
            if b[1] == L then
                if b[2] ~= 0 then per = b[2] end
                v = v + b[3]
            end
        end
        v = v + per
    end
    return v
end
function T.levelTable(vals) return vals[math.min(#vals, charLevel())] or 0 end

-- A spell's data value or calculation (champ_lua.py writes the bin's mSpellCalculations as Lua: v(name) is a data
-- value at this rank, c(name) another calculation)
-- a data value by name; League's bins sometimes differ in case between a calculation and its value (Morgana's
-- BaseApRatio / BaseAPRatio)
local function dvOf(sp, n)
    local dv = sp.dv
    if not dv then return nil end
    if dv[n] ~= nil then return dv[n] end
    local low = n:lower()
    for k, x in pairs(dv) do if k:lower() == low then return x end end
    return nil
end
function T.calc(sp, name, rank)
    local f = sp.calc and sp.calc[name]
    if not f then return val(dvOf(sp, name), rank) end
    local function v(n) return val(dvOf(sp, n), rank) end
    local function c(n) return T.calc(sp, n, rank) end
    return f(T, v, c) or 0
end
-- A tooltip template: {Name} -> that value at this rank, {Name*100} scaled; percentages as League shows them
function T.tipText(sp, rank, fmtF)
    return (sp.tip:gsub("{([%w_%.]+)(%*?%-?[%d%.]*)}", function(name, mul)
        local v = T.calc(sp, name, rank)
        if mul ~= "" then v = v * (tonumber(mul:sub(2)) or 1) end
        if sp.pct and sp.pct[name] then return fmtF(v * 100) .. "%" end
        return fmtF(v)
    end))
end

-- The amount a damage spec deals in League damage (before Isaac's damage scale)
function T.amount(spec, rank, ctx, e)
    if type(spec) == "function" then return spec(T, rank, ctx, e) end
    local player = ctx and ctx.player or getPlayer()
    local v = val(spec.base, rank) + val(spec.ap, rank) * T.ap(player) + val(spec.ad, rank) * T.totalAd(player)
        + val(spec.bonusAd, rank) * T.bonusAd(player)
    if spec.calc then v = v + T.calc(spec.from or (ctx and ctx.sp) or {}, spec.calc, rank) end
    return v * (spec.mult or 1)
end

-- League damage on an enemy: the kit's own modifiers, the shared hit (damage numbers, Isaac damage scale), and
-- League's colours for the combat text (magic blue, physical orange, true white)
function T.damage(player, e, leagueDmg, kind, ability)
    if not leagueDmg or leagueDmg <= 0 or not validTarget(e) then return 0 end
    local hooks = D().hooks or {}
    if hooks.dealing then leagueDmg = hooks.dealing(T, e, leagueDmg, kind, ability == false) or leagueDmg end
    local n = #DMGTXT
    LI.kind = kind
    leagueDmg = bladeHit(player, e, leagueDmg * DMG_PER_LEAGUE, ability ~= false)
    if #DMGTXT > n then
        DMGTXT[n + 1].col = kind == "magic" and MAGIC_COL or (kind == "true" and TRUE_COL)
            or (ability == false and TRUE_COL or PHYS_COL)
    end
    return leagueDmg
end
-- A share of the target's max health (Isaac HP), capped in League damage for enemies that aren't champions
T.pctHp = function(e, v) return S.pctHp(e, v) end   -- kits' own %HP sums: capped on bosses (S.PCT_HP_CAP)
function T.maxHpDamage(player, e, frac, kind, cap)
    if e.isGrid or not e:Exists() then return 0 end
    local hpUnit = DMG_PER_LEAGUE * C.damageScale   -- Isaac HP per League HP
    local amt = frac * S.pctHp(e, e.MaxHitPoints)
    if cap and not isChampion(e) then amt = math.min(amt, cap * hpUnit) end
    return T.damage(player, e, amt / hpUnit, kind)
end

-- Crowd control on Isaac's enemies (bosses shrug off what Isaac's own effects can't do to them)
local function ref() return EntityRef(getPlayer()) end
function T.shun(set) S.shunned = set end   -- enemies out of his reach, hash -> true (Mordekaiser's realm); nil clears it
function T.stun(e, sec) if not e.isGrid and e:Exists() then LI.onCc(e, "stun"); e:AddFreeze(ref(), frames(sec)) end end
T.root = T.stun   -- Isaac's monsters can't be held in place and still act: a freeze is the nearest
-- a monster's current and max health in League HP (Fiddlesticks' Q takes % current health)
function T.leagueHp(e)
    local hpUnit = DMG_PER_LEAGUE * C.damageScale
    return e.HitPoints / hpUnit, e.MaxHitPoints / hpUnit
end
-- frac of the target's missing health (Kayle's E); cap in League damage against everything but champions
function T.missingHpDamage(player, e, frac, kind, cap)
    if e.isGrid or not e:Exists() then return 0 end
    local hpUnit = DMG_PER_LEAGUE * C.damageScale
    local amt = frac * S.pctHp(e, math.max(0, e.MaxHitPoints - e.HitPoints))
    if cap and not isChampion(e) then amt = math.min(amt, cap * hpUnit) end
    return T.damage(player, e, amt / hpUnit, kind)
end
function T.slow(e, amount, sec, col)
    if e.isGrid or not e:Exists() then return end
    LI.onCc(e, "slow")
    local c = col or { 0.55, 0.6, 0.8 }
    e:AddSlowing(ref(), frames(sec), 1 - amount, Color(c[1], c[2], c[3], 1, 0, 0, 0))
end
function T.fear(e, sec) if not e.isGrid and e:Exists() then LI.onCc(e, "stun"); e:AddFear(ref(), frames(sec)) end end
function T.charm(e, sec) if not e.isGrid and e:Exists() then LI.onCc(e, "stun"); e:AddCharmed(frames(sec)) end end
function T.knockback(e, from, units)
    if e.isGrid or not e:Exists() or e:IsBoss() then return end
    local d = dirTo(from, e.Position)
    e:AddVelocity(d * (lu(units) / 6))
end
function T.pull(e, to, units)
    if e.isGrid or not e:Exists() or e:IsBoss() then return end
    local d = to - e.Position
    local len = d:Length()
    if len < 1 then return end
    e:AddVelocity(d * (math.min(len, lu(units)) / len / 6))
end
function T.applyCc(e, cc, rank, from)
    if not cc or e.isGrid then return end
    if cc.stun then T.stun(e, val(cc.stun, rank)) end
    if cc.root then T.root(e, val(cc.root, rank)) end
    if cc.knockup then knockUp(e, val(cc.knockup, rank)) end
    if cc.fear then T.fear(e, val(cc.fear, rank)) end
    if cc.charm then T.charm(e, val(cc.charm, rank)) end
    if cc.slow then T.slow(e, val(cc.slow[1], rank), val(cc.slow[2], rank)) end
    if cc.knockback then T.knockback(e, from or getPlayer().Position, val(cc.knockback, rank)) end
    if cc.pull then T.pull(e, from or getPlayer().Position, val(cc.pull, rank)) end
end

-- Buffs on the champion: move speed, attack speed, AD; `decay` fades them to nothing over their time
local function recache()
    local player = getPlayer()
    player:AddCacheFlags(CacheFlag.CACHE_SPEED | CacheFlag.CACHE_DAMAGE)
    player:EvaluateItems()
end
T.recache = recache
function T.buff(name, b)   -- b: { ms, as, ad, dr, armor, mr, hp, ap (flat), seconds, decay, onEnd }
    local K_ = A.K
    b.total = frames(b.seconds or 1)
    b.left = b.total
    K_.buffs[name] = b
    recache()
end
function T.hasBuff(name) return A.K and A.K.buffs[name] ~= nil end
function T.endBuff(name)   -- ends it now, with its onEnd
    local b = A.K and A.K.buffs[name]
    if not b then return end
    A.K.buffs[name] = nil
    recache()
    if b.onEnd then b.onEnd(T, b) end
end
function buffSum(field)
    local s = 0
    for _, b in pairs(A.K and A.K.buffs or {}) do
        local v = b[field]
        if v then s = s + v * (b.decay and b.left / math.max(1, b.total) or 1) end
    end
    return s
end
T.buffSum = buffSum

-- Shields: League HP on top of health for a while (the shared health bar shows it)
function T.shield(amount, sec)
    amount = amount * LI.shieldMult()
    LI.onSelfShield()
    H.shield = H.shield + amount
    local sh = { amount = amount, left = frames(sec) }
    A.K.shields[#A.K.shields + 1] = sh
    return sh   -- amount drops as it soaks hits (Janna's E: its AD lasts while the shield holds)
end

-- Enemy picking ----------------------------------------------------------------------------------------
-- the enemy a unit-targeted spell goes to: the one nearest the cursor within cast range (+ League's generosity)
function T.targetAt(player, aim, range)
    local reach = lu(range) + player.Size
    local best, bestD = nil, math.huge
    for _, e in ipairs(enemiesNear(aim, lu(150))) do
        if not e.isGrid and e.Position:Distance(player.Position) - e.Size <= reach then
            local d = e.Position:Distance(aim)
            if d < bestD then best, bestD = e, d end
        end
    end
    if best then return best end
    -- nothing under the cursor: the nearest enemy in range, if the cursor points its way
    for _, e in ipairs(enemiesNear(player.Position, reach + 40)) do
        if not e.isGrid then
            local d = e.Position:Distance(player.Position)
            if d - e.Size <= reach and d < bestD and (aim - player.Position):Dot(e.Position - player.Position) > 0 then
                best, bestD = e, d
            end
        end
    end
    return best
end
function T.clamp(from, to, range)
    local d = to - from
    local r = lu(range)
    if d:Length() > r then return from + d:Normalized() * r end
    return to
end
-- a League missile's curve (its HermiteSplineInfo) from `from` to `to` as n + 1 points, evenly spaced along it: it starts
-- off = { right, forward } League units from `from`, leaves along m0 and arrives along m1 ({ right, forward } x the distance)
function T.spline(from, to, off, m0, m1, n)
    local d = to - from
    local dist = d:Length()
    if dist < 0.01 then d, dist = Vector(0, 1), 0.01 else d = d / dist end
    local side = Vector(-d.Y, d.X)
    local a = from + side * lu(off[1]) + d * lu(off[2])
    local v0, v1 = (side * m0[1] + d * m0[2]) * dist, (side * m1[1] + d * m1[2]) * dist
    local fine, len = { a }, { 0 }
    for i = 1, 40 do
        local t = i / 40
        local t2, t3 = t * t, t * t * t
        fine[i + 1] = a * (2 * t3 - 3 * t2 + 1) + v0 * (t3 - 2 * t2 + t) + to * (3 * t2 - 2 * t3) + v1 * (t3 - t2)
        len[i + 1] = len[i] + fine[i + 1]:Distance(fine[i])
    end
    local out, j = {}, 1
    for i = 0, n do
        local want = len[41] * i / n
        while j < 40 and len[j + 1] < want do j = j + 1 end
        local seg = len[j + 1] - len[j]
        out[i + 1] = fine[j] + (fine[j + 1] - fine[j]) * (seg > 0 and math.min(1, (want - len[j]) / seg) or 0)
    end
    return out, len[41]
end
function T.inCone(from, dir, range, angleDeg)
    local out = {}
    S.poopCone(from, dir, lu(range), angleDeg)
    local cosHalf = math.cos(math.rad(angleDeg / 2))
    for _, e in ipairs(enemiesNear(from, lu(range) + 40)) do
        local rel = e.Position - from
        local len = rel:Length()
        if len - (e.Size or 10) <= lu(range) and (len < 1 or rel:Dot(dir) / len >= cosHalf) then out[#out + 1] = e end
    end
    return out
end
function T.inLine(from, dir, len, width)   -- width: centre to edge, as League's mLineWidth
    local out = {}
    S.poopLine(from, dir, len, width)
    for _, e in ipairs(enemiesNear(from + dir * (len / 2), len / 2 + width + 40)) do
        local along, side = S.bodyLine(e, from, dir)   -- feet to head, not just the feet
        if along > -e.Size and along <= len + e.Size and side <= width + e.Size then
            out[#out + 1] = e
        end
    end
    return out
end

-- Spells ---------------------------------------------------------------------------------------------
local function sndName(sp, what)
    if sp.snd and sp.snd[what] ~= nil then return sp.snd[what] end
    if not sp.spell then return nil end
    local suffix = ({ cast = "_OnCast", mis = "_OnMissileLaunch", hit = "_OnHit" })[what]
    return "sfx_" .. (KITS[CHAMP].event or CHAMP) .. "_" .. sp.spell .. suffix
end
function T.sound(sp, what, vol)
    local n = sndName(sp, what)
    if n then
        local id = playKnown(n, vol or 0.9)
        S.trackSnd(n, id)
        return id
    end
end

-- What a spell does to one enemy it reaches: damage, crowd control, its hit effect and the kit's extras
function T.hit(ctx, e, mult, spec)
    local sp = spec or ctx.sp
    if ctx.hits then
        local h = GetPtrHash(e)
        if ctx.hits[h] then return 0 end
        ctx.hits[h] = true
    end
    local dealt = 0
    if sp.dmg then
        LI.key = ctx.key   -- Malignance: which hits are the ultimate's
        dealt = T.damage(ctx.player, e, T.amount(sp.dmg, ctx.rank, ctx, e) * (mult or 1), type(sp.dmg) == "table" and sp.dmg.type or sp.dmgType or "magic")
        if type(sp.dmg) == "table" and sp.dmg.maxHp then
            dealt = dealt + T.maxHpDamage(ctx.player, e, val(sp.dmg.maxHp, ctx.rank), sp.dmg.type or "magic", sp.dmg.maxHpCap)
        end
        LI.key = nil
    end
    if validTarget(e) then T.applyCc(e, sp.cc, ctx.rank, ctx.ccFrom or ctx.player.Position) end
    local hv = sp.vfx and sp.vfx.hit
    if hv and not e.isGrid then vfx(hv, { follow = e, pos = e.Position, height = midHeight(e), dir = ctx.dir }) end
    if not ctx.hitSnd then ctx.hitSnd = true; T.sound(sp, "hit") end
    if sp.onHit then sp.onHit(T, ctx, e, dealt) end
    local hooks = D().hooks or {}
    if hooks.onSpellHit then hooks.onSpellHit(T, ctx, e, dealt) end
    return dealt
end

local function selfEffects(ctx)
    local s = ctx.sp.self
    if not s then return end
    local player, rank = ctx.player, ctx.rank
    if s.shield then T.shield(T.amount(s.shield, rank, ctx), val(s.shield.seconds, rank)) end
    if s.heal then heal(player, T.amount(s.heal, rank, ctx)) end
    if s.buff then
        local b = s.buff
        T.buff(ctx.key, { ms = b.ms and val(b.ms, rank), as = b.as and val(b.as, rank), ad = b.ad and val(b.ad, rank),
            dr = b.dr and val(b.dr, rank), seconds = val(b.seconds, rank), decay = b.decay })
    end
end

-- missiles: line skillshots (first enemy, or through everything) and missiles that home on a target
local function launch(ctx, o)
    local II_ = S.II   -- Isaac's Range and Shot Speed stats
    local m = { ctx = ctx, pos = o.from or ctx.player.Position, dir = o.dir or ctx.dir, target = o.target,
                left = o.range and lu(o.range) * (II_ and II_.rangeMult(ctx.player) or 1) or nil,
                speed = perFrame(o.speed) * (II_ and II_.shotSpeed(ctx.player) or 1), width = lu(o.width or 30),
                pierce = o.pierce, onArrive = o.onArrive, spec = o.spec }
    local key = o.vfx or (ctx.sp.vfx and ctx.sp.vfx.mis)
    if key then m.vfx = vfx(key, { pos = m.pos, dir = m.dir, height = o.height or 60, track = 1 }) end
    A.K.missiles[#A.K.missiles + 1] = m
    return m
end
T.launch = launch
T.KEYS = KEYS   -- for kits that read a held key (Pantheon's Comet Spear)

local function updateMissiles(player)
    local list = A.K.missiles
    for i = #list, 1, -1 do
        local m = list[i]
        local done = false
        if m.target then   -- homing
            local t = m.target
            if not validTarget(t) then done = true
            else
                local d = t.Position - m.pos
                local len = d:Length()
                if len <= m.speed + (t.Size or 10) then
                    done = true
                    if m.onArrive then m.onArrive(T, m.ctx, t) else T.hit(m.ctx, t, 1, m.spec) end
                else
                    m.dir = d * (1 / len)
                    m.pos = m.pos + m.dir * m.speed
                end
            end
        else               -- line
            local step = math.min(m.speed, m.left)
            if m.pierce then   -- true: through everything; a number: stops after that many enemies
                for _, e in ipairs(T.inLine(m.pos, m.dir, step, m.width)) do
                    if not e.isGrid and not done then
                        local fresh = not (m.ctx.hits and m.ctx.hits[GetPtrHash(e)])
                        T.hit(m.ctx, e, 1, m.spec)
                        if fresh and type(m.pierce) == "number" then
                            m.hitN = (m.hitN or 0) + 1
                            if m.hitN >= m.pierce then done = true end
                        end
                    end
                end
            else
                S.poopLine(m.pos, m.dir, step, m.width)
                local e = firstInLine(m.pos, m.dir, step, m.width)
                if e then
                    m.pos = m.pos + m.dir * math.max(0, (e.Position - m.pos):Dot(m.dir))
                    if m.onArrive then m.onArrive(T, m.ctx, e) else T.hit(m.ctx, e, 1, m.spec) end
                    done = true
                end
            end
            if not done then
                m.pos = m.pos + m.dir * step
                m.left = m.left - step
                if m.left <= 0 or not game:GetRoom():IsPositionInRoom(m.pos, 0) then
                    done = true
                    if m.onEnd then m.onEnd(T, m.ctx, m.pos) end
                end
            end
        end
        T.moveVfx(m.vfx, m.pos, m.dir)
        if done then vfxStop(m.vfx); table.remove(list, i) end
    end
end

-- areas: land after a delay, then hit once, or stay and hit every `every` seconds
function T.zone(ctx, pos, o)
    local z = { ctx = ctx, pos = pos, radius = lu(o.radius), delay = frames(o.delay or 0), left = frames(o.seconds or 0),
                every = o.every and math.max(1, frames(o.every)) or nil, tickT = 0, spec = o.spec, follow = o.follow,
                onLand = o.onLand, onTick = o.onTick, landed = false, mult = o.mult }
    if o.vfx then z.vfx = vfx(o.vfx, { pos = pos, follow = o.follow, track = (o.delay or 0) + (o.seconds or 0) + 0.2 }) end
    A.K.zones[#A.K.zones + 1] = z
    return z
end
local function updateZones()
    local list = A.K.zones
    for i = #list, 1, -1 do
        local z = list[i]
        if z.follow then
            if z.follow.Exists and not z.follow:Exists() then z.left, z.delay = 0, 0 else z.pos = z.follow.Position end
        end
        if z.delay > 0 then
            z.delay = z.delay - 1
        elseif not z.landed then
            z.landed = true
            if z.onLand then z.onLand(T, z.ctx, z) end
            if not z.every and z.spec ~= false then
                z.ctx.hits = {}
                S.poopCircle(z.pos, z.radius)
                for _, e in ipairs(enemiesNear(z.pos, z.radius)) do T.hit(z.ctx, e, z.mult, z.spec) end
            end
        end
        if z.landed and z.every then
            z.tickT = z.tickT + 1
            if z.tickT >= z.every then
                z.tickT = 0
                z.ctx.hits = {}
                if z.onTick then z.onTick(T, z.ctx, z) end
                if z.spec ~= false then
                    S.poopCircle(z.pos, z.radius)
                    for _, e in ipairs(enemiesNear(z.pos, z.radius)) do T.hit(z.ctx, e, z.mult, z.spec) end
                end
            end
        end
        if z.landed then
            z.left = z.left - 1
            if z.left <= 0 then vfxStop(z.vfx); table.remove(list, i) end
        end
    end
end

-- dashes: moves the champion toward a point over rocks and through enemies, hitting what it passes
function T.dash(ctx, to, speed, o)
    o = o or {}
    local player = ctx.player
    local d = to - player.Position
    local len = d:Length()
    local K_ = A.K
    K_.dash = { ctx = ctx, dir = len > 0.01 and d * (1 / len) or ctx.dir, left = len, speed = perFrame(speed),
                hitPath = o.hitPath, onEnd = o.onEnd, spec = o.spec, width = lu(o.width or 50), target = o.target,
                grid = S.groundColl(player), ent = player.EntityCollisionClass, gridDuring = o.gridDuring }
    S.moveTarget, S.path, S.swing = nil, nil, nil
end
local function endDash(player)
    local ds = A.K.dash
    A.K.dash = nil
    player.Velocity = Vector(0, 0)
    player.GridCollisionClass = S.groundColl(player, ds.grid or EntityGridCollisionClass.GRIDCOLL_GROUND)
    player.EntityCollisionClass = ds.ent or EntityCollisionClass.ENTCOLL_ALL
    local room = game:GetRoom()
    local coll = room:GetGridCollisionAtPos(player.Position)
    if coll ~= GridCollisionClass.COLLISION_NONE and not (player.CanFly and coll == GridCollisionClass.COLLISION_PIT) then
        player.Position = room:FindFreeTilePosition(player.Position, 0)
    end
    if ds.onEnd then ds.onEnd(T, ds.ctx, player.Position) end
end
-- Pets (Annie's Tibbers and the like): another League model that walks, fights and animates on its own. It has no
-- Isaac entity: Isaac's monsters chase the player, so a pet here is never hit and lasts its time. The kit makes one
-- with T.pet(o), and the DLL draws it next to the champion every frame (drawExtra: <o.model>.l3d).
--   o.model, o.pos, o.seconds (life), o.ms (League units/s), o.range (attack range), o.as (attacks/s),
--   o.anims = { idle, run, attacks = { anm, ... }, death, spawn }, o.runSpeed (the run clip's own speed), o.impact
--   (seconds into an attack when it lands), o.lens = { [anm] = seconds }, o.scale, o.leash (how far it strays),
--   o.onHit(T, pet, e) (an attack landing), o.tick(T, pet) (every frame), o.onEnd(T, pet), o.snd (attack sound base),
--   o.fixed (a structure: Heimerdinger's turrets never move, only shoot what's in range, and are gone on a new room),
--   pet.dormant (set by the kit: it stands idle and doesn't attack)
local PET_ID = 0
function T.pet(o)
    local K_ = A.K
    K_.pets = K_.pets or {}
    PET_ID = PET_ID + 1
    local pet = { o = o, id = PET_ID, model = o.model, pos = o.pos, yaw = 0, anim = o.anims.spawn or o.anims.idle,
                  time = 0, flags = o.anims.spawn and 2 or 0, left = frames(o.seconds or 30), cool = 0, n = 0, fx = {} }
    pet.busy = o.anims.spawn and frames((o.lens or {})[o.anims.spawn] or 0.5) or 0
    K_.pets[#K_.pets + 1] = pet
    return pet
end
function T.pets() return (A.K and A.K.pets) or {} end
-- an order (Annie's recast): attack this enemy, or walk to this point
function T.petOrder(pet, target, point) pet.order, pet.goTo = target, point end
-- an effect riding the pet (moved with it every frame)
function T.petVfx(pet, key, sec)
    local id = T.vfx(key, { pos = pet.pos, track = sec })
    pet.fx[#pet.fx + 1] = id
    return id
end
function T.petEnd(pet)
    if pet.dying or pet.gone then return end
    local o = pet.o
    pet.dying = frames((o.lens or {})[o.anims.death] or 1)
    pet.anim, pet.time, pet.flags, pet.swing = o.anims.death, 0, 2, nil
    if o.onEnd then o.onEnd(T, pet) end
end
local function petPlay(pet, anm, loop)
    if type(anm) == "table" then anm = anm[1] end   -- a run played as a sequence of clips: pets loop its first
    if pet.anim ~= anm then pet.anim, pet.time = anm, 0 end
    pet.flags = loop and 0 or 2
end
local function petStep(pet, to, speed)
    local d = to - pet.pos
    local len = d:Length()
    if len < 0.5 then return false end
    local step = math.min(len, speed)
    local dir = d * (1 / len)
    local room = game:GetRoom()
    local new = pet.pos + dir * step
    local free = function(p) return room:GetGridCollisionAtPos(p) == GridCollisionClass.COLLISION_NONE and room:IsPositionInRoom(p, 0) end
    if not free(new) then   -- slide along the wall
        local a, b = pet.pos + Vector(dir.X * step, 0), pet.pos + Vector(0, dir.Y * step)
        new = free(a) and a or (free(b) and b or nil)
    end
    if not new then return false end
    pet.pos = new
    pet.yaw = math.atan(dir.X, dir.Y)
    return true
end
local function updatePets(player)
    local list = A.K.pets
    if not list then return end
    for i = #list, 1, -1 do
        local pet = list[i]
        local o = pet.o
        for j = #pet.fx, 1, -1 do T.moveVfx(pet.fx[j], pet.pos) end
        if pet.dying then
            pet.time = pet.time + 1 / FPS
            pet.dying = pet.dying - 1
            if pet.dying <= 0 then
                pet.gone = true
                for _, id in ipairs(pet.fx) do vfxStop(id) end
                table.remove(list, i)
            end
        else
            pet.left = pet.left - 1
            if pet.left <= 0 then T.petEnd(pet) end
            if o.tick then o.tick(T, pet) end
            pet.time = pet.time + 1 / FPS
            if pet.cool > 0 then pet.cool = pet.cool - 1 end
            if pet.busy > 0 then
                pet.busy = pet.busy - 1
            elseif pet.swing then   -- mid-attack
                pet.swing = pet.swing - 1
                if pet.swing <= 0 then
                    local t = pet.swingAt
                    pet.swing = nil
                    if validTarget(t) and o.onHit then o.onHit(T, pet, t) end
                end
            elseif pet.dormant then
                if not (pet.flags == 2 and pet.time < ((o.lens or {})[pet.anim] or 0.6)) then petPlay(pet, o.anims.dormant or o.anims.idle, true) end
            elseif not pet.dying then
                -- the target: an order, else the nearest enemy within its leash, else back to Annie
                local t = validTarget(pet.order) and pet.order or nil
                if t and o.fixed and t.Position:Distance(pet.pos) > lu(o.range or 150) + (t.Size or 10) + 15 then t = nil end
                if not t and not pet.goTo then
                    local leash = o.fixed and lu(o.range or 150) + 40 or lu(o.leash or 700)
                    local best, bd = nil, leash
                    for _, e in ipairs(enemiesNear(pet.pos, leash)) do
                        local d = e.Position:Distance(pet.pos)
                        if not e.isGrid and validTarget(e) and d < bd then best, bd = e, d end
                    end
                    t = best
                end
                local speed = perFrame(o.ms or 350)
                if t then
                    local reach = lu(o.range or 150) + (t.Size or 10) + 15
                    if t.Position:Distance(pet.pos) <= reach then
                        pet.yaw = math.atan(t.Position.X - pet.pos.X, t.Position.Y - pet.pos.Y)
                        if pet.cool <= 0 then
                            pet.n = pet.n + 1
                            local atk = o.anims.attacks[(pet.n - 1) % #o.anims.attacks + 1]
                            petPlay(pet, atk, false)
                            pet.time = 0
                            pet.swing, pet.swingAt = frames(o.impact or 0.3), t
                            pet.cool = frames(1 / (o.as and o.as(T, pet) or 1))
                            if o.snd then playKnown(o.snd(T, pet), 0.7) end
                        elseif not (pet.anim and pet.flags == 2 and pet.time < ((o.lens or {})[pet.anim] or 0.6)) then
                            petPlay(pet, o.anims.idle, true)
                        end
                    elseif not o.fixed then
                        petStep(pet, t.Position, speed)
                        petPlay(pet, o.anims.run, true)
                        pet.time = pet.time + (speed * FPS / LU / (o.runSpeed or 350) - 1) / FPS
                    elseif not (pet.flags == 2 and pet.time < ((o.lens or {})[pet.anim] or 0.6)) then
                        petPlay(pet, o.anims.idle, true)
                    end
                else
                    local goal = pet.goTo or player.Position
                    local near = pet.goTo and 2 or lu(200)
                    if not o.fixed and goal:Distance(pet.pos) > near and petStep(pet, goal, speed) then
                        petPlay(pet, o.anims.run, true)
                        pet.time = pet.time + (speed * FPS / LU / (o.runSpeed or 350) - 1) / FPS
                    else
                        pet.goTo = nil
                        if not (pet.flags == 2 and pet.time < ((o.lens or {})[pet.anim] or 0.6)) then petPlay(pet, o.anims.idle, true) end
                    end
                end
            end
        end
    end
end
-- the room changed: pets come along, next to the champion
local function petsNewRoom(player)
    local list = T.pets()
    for i = #list, 1, -1 do   -- structures stay behind
        local pet = list[i]
        if pet.o.fixed then
            pet.gone = true
            for _, id in ipairs(pet.fx) do vfxStop(id) end
            table.remove(list, i)
        end
    end
    for _, pet in ipairs(list) do
        pet.pos = game:GetRoom():FindFreeTilePosition(player.Position + Vector(30, 0), 0)
        pet.order, pet.goTo, pet.swing = nil, nil, nil
    end
end
function T.drawPets(scale)
    if not native or not native.drawExtra then return end
    for _, pet in ipairs(T.pets()) do
        local s = Isaac.WorldToScreen(pet.pos)
        native.drawExtra(pet.model, pet.id, s.X, s.Y, pet.yaw, pet.anim and pet.anim:sub(1, 31), pet.time, scale * (pet.o.scale or 1), pet.flags)
    end
end

local function updateDash(player)
    local ds = A.K.dash
    if not ds then return end
    if ds.target and validTarget(ds.target) then   -- dashing to a unit: keep heading for it
        local d = ds.target.Position - player.Position
        ds.left = math.max(0, d:Length() - ds.target.Size - player.Size)
        if d:Length() > 0.01 then ds.dir = d:Normalized() end
    end
    local step = math.min(ds.speed, ds.left)
    player.GridCollisionClass = ds.gridDuring or EntityGridCollisionClass.GRIDCOLL_WALLS   -- o.gridDuring: through walls too
    player.EntityCollisionClass = EntityCollisionClass.ENTCOLL_NONE
    player.Velocity = ds.dir * step
    if ds.hitPath then
        for _, e in ipairs(T.inLine(player.Position, ds.dir, step + player.Size, ds.width)) do
            if not e.isGrid then T.hit(ds.ctx, e, 1, ds.spec) end
        end
    end
    ds.left = ds.left - step
    if ds.left <= 0.5 then endDash(player) end
end
function T.dashing() return A.K ~= nil and A.K.dash ~= nil end

local fire   -- what a spell does when its cast time ends
local function kindFire(ctx)
    local sp, player = ctx.sp, ctx.player
    local kind = sp.kind
    ctx.hits = ctx.hits or {}
    if kind == "line" then
        if (sp.speed or 0) > 0 then
            launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, pierce = sp.pierce })
        else
            local list = sp.pierce and T.inLine(player.Position, ctx.dir, lu(sp.range), lu(sp.width or 30))
                or { firstInLine(player.Position, ctx.dir, lu(sp.range), lu(sp.width or 30)) }
            for _, e in ipairs(list) do T.hit(ctx, e) end
        end
    elseif kind == "target" then
        if not validTarget(ctx.target) then return end
        if (sp.speed or 0) > 0 then launch(ctx, { target = ctx.target, speed = sp.speed })
        else T.hit(ctx, ctx.target) end
    elseif kind == "circle" then
        T.zone(ctx, ctx.point, { radius = sp.radius, delay = sp.delay, vfx = sp.vfx and sp.vfx.area })
    elseif kind == "cone" then
        for _, e in ipairs(T.inCone(player.Position, ctx.dir, sp.range, sp.angle or 50)) do T.hit(ctx, e) end
    elseif kind == "self" then
        if sp.radius and sp.dmg then
            S.poopCircle(player.Position, lu(sp.radius))
            for _, e in ipairs(enemiesNear(player.Position, lu(sp.radius))) do T.hit(ctx, e) end
        end
    elseif kind == "dash" then
        T.dash(ctx, ctx.target and ctx.target.Position or ctx.point, sp.speed or 1200,
            { hitPath = sp.dmg ~= nil and not sp.dmgAtEnd, target = ctx.target, width = sp.width,
              onEnd = function(_, c, pos)
                  if sp.dmgAtEnd and sp.radius then
                      S.poopCircle(pos, lu(sp.radius))
                      for _, e in ipairs(enemiesNear(pos, lu(sp.radius))) do T.hit(c, e) end
                  elseif sp.dmgAtEnd and c.target then T.hit(c, c.target) end
                  if sp.onArrive then sp.onArrive(T, c, pos) end
              end })
    elseif kind == "blink" then
        local room = game:GetRoom()
        player.Position = room:FindFreeTilePosition(ctx.point, 0)
    end
    if sp.zone then
        local zz = sp.zone
        T.zone(ctx, (kind == "self" or zz.onSelf) and player.Position or ctx.point or player.Position,
            { radius = zz.radius or sp.radius, seconds = val(zz.seconds, ctx.rank), every = zz.every, vfx = zz.vfx,
              spec = zz.spec or (zz.dmg and { dmg = zz.dmg, cc = zz.cc }) or false, follow = zz.onSelf and player or nil,
              onTick = zz.onTick })
    end
end
fire = function(ctx)
    local sp = ctx.sp
    T.sound(sp, "mis")
    selfEffects(ctx)
    if sp.empower then
        local em = sp.empower
        A.K.empower = { ctx = ctx, spec = em, left = frames(val(em.seconds or 5, ctx.rank)) }
        S.attackCooldown = 0   -- League's auto resets
    end
    if sp.fire then sp.fire(T, ctx) else kindFire(ctx) end
    if sp.onFire then sp.onFire(T, ctx) end
end
T.fire = fire

function T.locked()
    local K_ = A.K
    return K_ ~= nil and (K_.cast ~= nil or K_.dash ~= nil or (K_.channel ~= nil and K_.channel.lock))
end
-- Held in place: like T.locked, except in a cast League lets him walk through (the spell's mCanMoveWhileChanneling:
-- sp.castMove, T.windup's move, a locked channel's move = true). castMove is the seconds he stands still first.
function T.rooted()
    local K_ = A.K
    if not K_ then return false end
    local c, ch = K_.cast, K_.channel
    return K_.dash ~= nil or (c ~= nil and (c.move == nil or c.t < c.move)) or (ch ~= nil and (ch.hold or (ch.lock and not ch.move)))
end
-- The cast time of a spell that isn't started by T.cast: letting go of a charge, a recast (their own spells in League,
-- with their own spellCastTime). o: key, seconds, move (as castMove), fn (what it does when the time is up). Cooldowns
-- and costs belong before it: a room change drops the cast.
function T.windup(o)
    A.K.cast = { key = o.key, left = math.max(1, frames(o.seconds)), t = 0, move = o.move and frames(o.move), fn = o.fn }
    S.swing = nil
    if not o.move then S.moveTarget, S.path = nil, nil end
end

-- Casting: rank, cooldown, mana, target; then the cast time (locked in place, the clip playing), then fire
function T.cast(key, player, aim)
    local def = D()
    local sp = def[key]
    local K_ = A.K
    local st = K_.s[key]
    local rank = A.rank[key]
    -- def.ranks.free: keys castable before their first rank (Aphelios ranks stats, not abilities)
    if not sp or (rank == 0 and not (def.ranks and def.ranks.free and def.ranks.free[key])) or T.locked() then return false end
    if def.hooks and def.hooks.noCast and def.hooks.noCast(T, key) then return false end   -- mid-charge (Comet Spear)
    if sp.recast and st.recast then return sp.recast(T, st.recast, player, aim) end
    if st.cd > 0 then return false end
    if sp.charges and (st.charges or 0) <= 0 then return false end
    local ctx = { key = key, sp = sp, rank = rank, player = player, aim = aim, from = player.Position,
                  dir = dirTo(player.Position, aim) }
    if sp.kind == "target" or (sp.kind == "dash" and sp.toTarget) then
        ctx.target = T.targetAt(player, aim, sp.range or 600)
        if not ctx.target then return false end
        ctx.dir = dirTo(player.Position, ctx.target.Position)
    elseif sp.range then
        ctx.point = T.clamp(player.Position, aim, sp.range)
        if sp.minRange and ctx.point:Distance(player.Position) < lu(sp.minRange) then
            ctx.point = player.Position + ctx.dir * lu(sp.minRange)
        end
    end
    if sp.canCast and not sp.canCast(T, ctx) then return false end
    if not T.spend(costOf(sp, rank)) then return false end
    if K_.channel and K_.channel.hold then T.endChannel("cast") end   -- another cast ends a channel
    T.stopKeySounds(key)   -- a new cast restarts the ability's sounds
    S.sndKey = key
    st.cd = frames(val(sp.cd, rank))
    if sp.cdAfter then st.cd = 0 end
    if sp.charges then   -- League's ammo: each cast uses a charge; they come back one at a time
        st.charges = st.charges - 1
        if not st.recharge then st.recharge = frames(T.calc(sp, sp.chargeCd, rank)) end
    end   -- toggles and buffs: the cooldown starts when they end (T.startCd)
    S.swing = nil
    if S.action and S.action.interruptible then S.action = nil end
    if sp.anim then playAction(sp.anim, sp.animRate or 1, ctx.dir, (sp.cast or 0) <= 0) end
    if sp.vfx and sp.vfx.cast then vfx(sp.vfx.cast, { model = true, bone = sp.vfx.castBone }) end
    if sp.vfx and sp.vfx.tell then vfx(sp.vfx.tell, { pos = player.Position, dir = ctx.dir }) end
    T.sound(sp, "cast")
    if sp.vo then vo(sp.vo, sp.voChance or 0.5) end
    local hooks = def.hooks or {}
    if hooks.onCast then hooks.onCast(T, ctx) end
    if (sp.cast or 0) > 0 then
        K_.cast = { key = key, ctx = ctx, left = math.max(1, frames(sp.cast)), t = 0, move = sp.castMove and frames(sp.castMove) }
        if not sp.castMove then S.moveTarget, S.path = nil, nil end
    else
        fire(ctx)
    end
    S.sndKey = nil
    log(CHAMP, key, "rank", rank)
    return true
end
-- seconds between autos right now (tears, items, level, buffs, the kit's attackInterval): Zeri's Burst Fire cooldown
function T.attackSeconds(player)
    local interval = math.max(6, math.floor((player.MaxFireDelay + 1) * C.autoDelayPerTear / (1 + LI.stat("as"))))
    local k = kit()
    if k.attackInterval then interval = k.attackInterval(interval) end
    return interval / FPS
end
-- the wind-up of an attack right now, seconds (spells League times like an attack: Zeri's Burst Fire)
function T.attackWindup(player) return T.attackSeconds(player) * (kit().windup or 0.3) end
function T.resetAttack() S.attackCooldown = 0 end   -- League's attack reset from a recast (Riven's Broken Wings)
function T.startCd(key)
    T.stopKeySounds(key, 3)   -- the charge or toggle is over: so are its sounds (not ones its own end just played)
    local sp, st = D()[key], A.K.s[key]
    st.cd = frames(val(sp.cd, A.rank[key]))
end

-- Basic attacks ---------------------------------------------------------------------------------------
local function autoHitExtras(player, t, dealt, crit)
    local K_, hooks = A.K, D().hooks or {}
    if hooks.onAutoHit then hooks.onAutoHit(T, player, t, dealt, crit) end
    local em = K_.empower
    if em then
        K_.empower = nil
        local ctx = em.ctx
        ctx.hits, ctx.target = {}, t
        if em.spec.dmg or em.spec.cc then T.hit(ctx, t, 1, em.spec) end
        if em.spec.onHit then em.spec.onHit(T, ctx, t) end
        if em.spec.after then em.spec.after(T, ctx) end
    end
end
local function autoLands(player, t, crit, sw)
    local at_ = D().attack or {}
    local base = ad(player) * C.autoDamageMult
    local dealt = LI.autoDamage(player, t, base)   -- crits
    local c = dealt > base * 1.01
    A.K.autoCrit, A.K.critMult = c, dealt / base
    dealt = T.damage(player, t, dealt / DMG_PER_LEAGUE, "physical", false) * DMG_PER_LEAGUE
    LI.onAutoHit(player, t, dealt / DMG_PER_LEAGUE)
    autoHitExtras(player, t, dealt / DMG_PER_LEAGUE, c)
    local hooks = D().hooks or {}
    local key = (hooks.autoHitVfx and hooks.autoHitVfx(T, c)) or (c and at_.critHit) or at_.hit
    if key and not t.isGrid then vfx(key, { follow = t, pos = t.Position, height = midHeight(t), dir = sw and sw.dir }) end
end
T.autoLands = autoLands   -- autoLands(player, target, crit, swing): one attack landing, with on-hit and its effect
local function launchAuto(player, sw)
    local at_ = D().attack
    local ms = at_.missile
    local hooks = D().hooks or {}
    playKnown(sw.snd .. "_OnMissileLaunch", 0.8)
    playKnown(sw.snd .. "_OnMissileCast", 0.8)
    local ctx = { player = player, rank = 0, sp = {}, key = "A" }
    local key = hooks.autoMissile and hooks.autoMissile(T, sw) or ms.vfx
    launch(ctx, { target = sw.target, speed = ms.speed or 1500, vfx = key, height = ms.height or 70,
        onArrive = function(_, _, t)
            playKnown(sw.snd .. "_OnHit", 0.9)
            autoLands(player, t, false, sw)
        end })
end

-- Per-frame --------------------------------------------------------------------------------------------
local function tick(player)
    local K_, def = A.K, D()
    if def.mana then
        local mx = T.maxMana()
        if not K_.mana then K_.mana, K_.maxMana = mx, mx end
        if mx > K_.maxMana then K_.mana = K_.mana + (mx - K_.maxMana) end   -- level ups add the new mana
        K_.maxMana = mx
        K_.mana = math.min(mx, K_.mana + (def.mana[3] + def.mana[4] * (charLevel() - 1)) * LI.manaRegenMult() / FPS)
    end
    local hooks0 = def.hooks or {}
    for _, k in ipairs(KEYS4) do
        local st = K_.s[k]
        local haste0 = LI.haste(k)
        local haste = hooks0.haste and haste0 + (hooks0.haste(T, k) or 0) / 100 or haste0   -- kit ability haste (Sona)
        if st.cd > 0 then st.cd = math.max(0, st.cd - haste) end
        local sp = def[k]
        if sp and sp.charges then
            st.charges = st.charges or val(sp.charges, A.rank[k])
            if st.recharge then
                st.recharge = st.recharge - haste
                if st.recharge <= 0 then
                    st.charges = math.min(val(sp.charges, A.rank[k]), st.charges + 1)
                    st.recharge = st.charges < val(sp.charges, A.rank[k]) and frames(T.calc(sp, sp.chargeCd, A.rank[k])) or nil
                end
            end
        end
        if st.recast then
            st.recast.left = st.recast.left - 1
            if st.recast.left <= 0 then
                local r = st.recast
                st.recast = nil
                if r.onExpire then r.onExpire(T, r) end
            end
        end
    end
    local c = K_.cast
    if c then
        c.left, c.t = c.left - 1, c.t + 1
        if c.left <= 0 then
            K_.cast = nil
            S.sndKey = c.key
            if c.fn then c.fn(T) else fire(c.ctx) end
            S.sndKey = nil
        end
    end
    for name, b in pairs(K_.buffs) do
        b.left = b.left - 1
        if b.decay and (b.ms or b.ad) and b.left % 3 == 0 then recache() end
        if b.left <= 0 then
            K_.buffs[name] = nil
            recache()
            if b.onEnd then b.onEnd(T, b) end
        end
    end
    -- shields: hits take the shared H.shield down; take it out of the oldest shields first, then drop what's left of
    -- each one when its time runs out
    local sum = 0
    for _, s in ipairs(K_.shields) do sum = sum + s.amount end
    local over = sum - H.shield
    for _, s in ipairs(K_.shields) do
        if over <= 0 then break end
        local d = math.min(over, s.amount)
        s.amount, over = s.amount - d, over - d
    end
    for i = #K_.shields, 1, -1 do
        local s = K_.shields[i]
        s.left = s.left - 1
        if s.left <= 0 then
            H.shield = math.max(0, H.shield - s.amount)
            table.remove(K_.shields, i)
        end
    end
    if K_.empower then
        K_.empower.left = K_.empower.left - 1
        if K_.empower.left <= 0 then K_.empower = nil end
    end
    local ch = K_.channel
    if ch and ch.hold then   -- stasis, a dash or a teleport takes him out of it; being pushed about by enemies doesn't
        local jumped = ch.pos ~= nil and player.Position:Distance(ch.pos) > 40
        ch.pos = Vector(player.Position.X, player.Position.Y)
        if LI.frozen() then T.endChannel("stasis") elseif LI.dashing() or jumped then T.endChannel("moved") end
        ch = K_.channel
    end
    if ch then
        ch.left = ch.left - 1
        if ch.onTick then ch.onTick(T, ch) end
        if ch.left <= 0 then
            K_.channel = nil
            if ch.onEnd then ch.onEnd(T, ch) end
            for _, id in ipairs(ch.snds or {}) do S.sndStop(id) end
        end
    end
    updateDash(player)
    updateMissiles(player)
    updatePets(player)
    updateZones()
    if def.hooks and def.hooks.tick then def.hooks.tick(T, player) end
    updateHops()
end

-- channels: held in place (lock) or moving, ticking every frame until done or cancelled.
-- hold: League's ordinary channel. He stands still and neither attacks nor picks targets by himself; it ends early only
-- by the player's own doing (a new move or attack order, another cast) or stasis, never from damage or a push. With
-- lock too (the spell's mCantCancelWhileChanneling: Caitlyn's and Shen's R) orders and casts are ignored instead.
-- orderEnds: a locked channel with casts of its own that a move order still ends (Jhin's R).
function T.channel(o)
    o.left = frames(o.seconds)
    o.total = o.left
    A.K.channel = o
    -- the target he was attacking goes too: he walked after it when it left his range, which ended the channel
    if o.hold then S.moveTarget, S.path, S.attackTarget, S.attackMove, S.swing = nil, nil, nil, nil, nil end
    return o
end
-- A new order from the player (a fresh click, not a button still held from before the cast)
function S.order()
    local ch = A.K and A.K.channel
    if ch and ((ch.hold and not ch.lock) or ch.orderEnds) then T.endChannel("moved") end
end
function T.endChannel(reason)
    local ch = A.K and A.K.channel
    if not ch then return end
    A.K.channel = nil
    if ch.onEnd then ch.onEnd(T, ch, reason) end
    for _, id in ipairs(ch.snds or {}) do S.sndStop(id) end
end

-- Input: the casts named in def.quick (or "self"/toggle spells) go off on press; the rest show their indicator
-- while the key is held and cast on release (League's quick cast with indicator). Right-click cancels the aim.
local function keys(player, ci, aim)
    local def = D()
    for _, k in ipairs(KEYS4) do
        local sp = def[k]
        local down = Input.IsButtonPressed(KEYS[k], ci)
        local st = A.K.s[k]
        local onPress = sp and (sp.kind == "self" or sp.onPress or st.recast ~= nil)
        if down and not S.keyDown[k] then
            if onPress then T.cast(k, player, aim) elseif S.learned(k) then S.aiming = k end
        end
        if not down and S.keyDown[k] and S.aiming == k then
            S.aiming = nil
            T.cast(k, player, aim)
        end
        S.keyDown[k] = down
    end
    if S.aiming and Input.IsMouseBtnPressed(Mouse.MOUSE_BUTTON_RIGHT) then S.aiming = nil end
    if def.hooks and def.hooks.keys then def.hooks.keys(T, player, ci, aim) end
end

local function indicators(player, pos, aim, dir, p, k, col, castCol)
    local def = D()
    local key = S.aiming
    local sp = key and def[key]
    -- what the cast would go to, for the parts League hangs on the target: the same pick as T.cast. sp.indicatorAt
    -- gives the spot for kits that pick their own target. false: nothing to target, nil: not a targeted spell
    local on
    if sp and sp.indicatorAt then on = sp.indicatorAt(T, player, aim) or false
    elseif sp and (sp.kind == "target" or (sp.kind == "dash" and sp.toTarget)) then
        local e = T.targetAt(player, aim, sp.range or 600)
        on = e and e.Position or false
    end
    if sp and A.K.s[key].cd == 0 and TGT.draw(CHAMP, sp.targeter or sp.spell, pos, aim, { rank = A.rank[key], range = sp.range,
            radius = sp.radius, width = sp.width, angle = sp.angle, target = on, bow = sp.bow,
            center = sp.indicatorCenter and sp.indicatorCenter(T, player, aim),
            from = sp.indicatorFrom and sp.indicatorFrom(T, player, aim), wall = sp.indicatorWall and (sp.indicatorWall(T, player, aim) or false) }) then
        -- League's own indicator for this spell (mod/targeters.lua)
    elseif sp and A.K.s[key].cd == 0 then
        local kind = sp.kind
        if kind == "line" or (kind == "dash" and not sp.toTarget) then
            local len = kind == "dash" and math.min(lu(sp.range), (aim - pos):Length()) or lu(sp.range)
            native.ground("line", p.X, p.Y, dir.X, dir.Y, len * k, 2 * lu(sp.width or 40) * k, col[1], col[2], col[3], col[4])
        elseif kind == "circle" or kind == "blink" then
            native.ground("circle", p.X, p.Y, 0, 1, lu(sp.range) * k, 2, col[1], col[2], col[3], col[4])
            local c = Isaac.WorldToScreen(T.clamp(pos, aim, sp.range))
            native.ground("circle", c.X, c.Y, 0, 1, lu(sp.radius or 100) * k, 3, col[1], col[2], col[3], col[4])
        elseif kind == "cone" then
            native.ground("line", p.X, p.Y, dir.X, dir.Y, lu(sp.range) * k,
                2 * lu(sp.range) * math.tan(math.rad((sp.angle or 50) / 2)) * k, col[1], col[2], col[3], col[4])
        elseif kind == "target" or kind == "dash" then
            native.ground("circle", p.X, p.Y, 0, 1, lu(sp.range or 600) * k, 2, col[1], col[2], col[3], col[4])
        end
    end
    if def.hooks and def.hooks.indicators then def.hooks.indicators(T, player, pos, aim, dir, p, k, col, castCol) end
    if hasVfx() then return end   -- League's own effects show areas in flight
    for _, z in ipairs(A.K.zones) do
        local c = Isaac.WorldToScreen(z.pos)
        native.ground("circle", c.X, c.Y, 0, 1, z.radius * k, 3, castCol[1], castCol[2], castCol[3], castCol[4])
    end
end

local function slots(player, slot, cdSec, flags)
    local def, K_ = D(), A.K
    local hooks = def.hooks or {}
    local pas = def.passive or {}
    local pcd = pas.cd and pas.cd(T) or 0
    slot(0, pas.icon and pas.icon(T) or "icon_passive", cdSec(pcd), pas.cdTotal and pas.cdTotal(T) or 1, (pas.ready and pas.ready(T)) and 1 or 0,
        pas.text and pas.text(T) or "", 0, 0)
    for _, k in ipairs(KEYS4) do
        local sp, st = def[k], K_.s[k]
        local rank = A.rank[k]
        local active = (st.recast ~= nil) or (hooks.active and hooks.active(T, k)) or false
        local text = hooks.slotText and hooks.slotText(T, k) or (st.recast and st.recast.text)
            or (sp and sp.charges and rank > 0 and tostring(st.charges or 0)) or ""
        local cdLeft = st.cd
        if sp and sp.charges and (st.charges or 0) <= 0 and st.recharge then cdLeft = math.max(cdLeft, st.recharge) end
        local maxRank = canRankUp(k, true)
        local icon = (hooks.icon and hooks.icon(T, k)) or ("icon_" .. k:lower())
        slot(SLOT[k], icon, (active and st.recast) and 0 or cdSec(cdLeft, k), sp and val(sp.cd, math.max(1, rank)) or 1,
            flags(k, active and 1 or 0), text, rank, maxRank)
    end
end

local function tooltips(player, t, fmtF, rankLine)
    local def = D()
    local pas = def.passive or {}
    local ptip = pas.tip
    if type(ptip) == "string" then ptip = T.tipText(pas, 1, fmtF) elseif ptip then ptip = ptip(T, fmtF) end
    t[0] = { pas.name or "Passive", ptip or "" }
    for i, k in ipairs(KEYS4) do
        local sp = def[k]
        if sp then
            local rank = math.max(1, A.rank[k])
            local body = sp.tip
            if type(body) == "string" then body = T.tipText(sp, rank, fmtF) elseif body then body = body(T, rank, fmtF) end
            body = body or ""
            local cost = costOf(sp, rank)
            local line = rankLine(k, k == "R" and 3 or 5) .. "   Cooldown " .. fmtF(val(sp.cd, rank)) .. "s"
            if cost > 0 and def.mana then line = line .. "   " .. fmtF(cost) .. " Mana" end
            t[i] = { sp.name or k, body .. "\n" .. line }
        end
    end
end
T.fmt = fmt

-- Registration ----------------------------------------------------------------------------------------
function T.define(key, def)
    local b = def.base
    BASE[key] = { hp = b.hp, hpLvl = b.hpLvl, regen = b.regen, regenLvl = b.regenLvl, adLvl = b.adLvl, ad = b.ad - 60,
                  ms = b.ms }
    local ranged = def.attack and def.attack.missile ~= nil
    for anm, sec in pairs(def.anims and def.anims.len or {}) do ANIM_LEN[anm] = ANIM_LEN[anm] or sec end
    if def.anims and def.anims.spawn then S.SPAWN_CLIP[key] = def.anims.spawn end
    for anm, f in pairs(def.anims and def.anims.impact or {}) do IMPACT[anm] = IMPACT[anm] or f end
    local hooks = def.hooks or {}
    local k = {
        def = def, name = def.name, event = def.event, greet = def.greet, killVo = def.killVo, ranged = ranged,
        windup = 0.3 + (b.windupOffset or 0),
        res = { b.armor or 30, b.armorLvl or 4, b.mr or 30, b.mrLvl or 1.3 },
        reset = function()
            A.K = { s = {}, missiles = {}, zones = {}, buffs = {}, shields = {}, mana = nil, maxMana = nil, cast = nil,
                    dash = nil, channel = nil, empower = nil, attacks = 0, p = {} }
            for _, kk in ipairs(KEYS4) do A.K.s[kk] = { cd = 0 } end
            if hooks.reset then hooks.reset(T, A.K) end
        end,
        busy = function() return T.locked() or (A.K ~= nil and A.K.channel ~= nil and A.K.channel.hold == true) end,
        locked = function() return T.rooted() end,
        dashing = function() return T.dashing() end,
        tick = tick, keys = keys, slots = slots, tooltips = tooltips, indicators = indicators,
        -- hooks.ranged: a kit whose attacks turn ranged and back (Kayle from level 6); it still gives attack.missile
        launch = ranged and function(player, sw)
            if hooks.launchAuto then return hooks.launchAuto(T, player, sw) end   -- an attack of its own (Graves's shotgun)
            if hooks.ranged and not hooks.ranged(T) then
                playKnown(sw.snd .. "_OnHit")
                autoLands(player, sw.target, false, sw)
            else launchAuto(player, sw) end
        end or nil,
        isMelee = function() if hooks.ranged then return not hooks.ranged(T) end return not ranged end,
        autoHit = (not ranged) and function(player, t, sw)
            playKnown(sw.snd .. "_OnHit")
            autoLands(player, t, false, sw)
        end or nil,
        attackInterval = function(interval)
            local as = b.asLvl * (charLevel() - 1) + buffSum("as") + (hooks.asBonus and hooks.asBonus(T) or 0)
            return math.max(4, math.floor(interval * AATROX_AS / (b.as or AATROX_AS) / (1 + as) + 0.5))
        end,
        keepSwing = hooks.keepSwing and function(sw) return hooks.keepSwing(T, sw) end,
        attackAnim = function(n, player, t)
            if hooks.attackAnim then
                local a, s = hooks.attackAnim(T, n, player, t)
                if a then return a, s end
            end
            local at_ = def.attack or {}
            local list = at_.anims or {}
            local i = (n % math.max(1, #list)) + 1
            local em = A.K.empower and A.K.empower.spec
            if em and em.anim then return em.anim, em.snd or (at_.snd or {})[1] end
            return list[i] or (def.anims and def.anims.idle), (at_.snd or {})[i] or ("sfx_" .. (def.event or key) .. "_BasicAttack")
        end,
        range = function(player, t)
            local r = b.range
            if A.K and A.K.empower and A.K.empower.spec.range then r = r + val(A.K.empower.spec.range, A.K.empower.ctx.rank) end
            if hooks.range then r = hooks.range(T, player, r, t) or r end
            return r
        end,
        locomotion = function(moving)
            local an = def.anims or {}
            if hooks.locomotion then
                local a, s = hooks.locomotion(T, moving)
                if a then return a, s end
            end
            if moving then return an.run, an.runSpeed or b.ms end
            return an.idle, an.runSpeed or b.ms
        end,
        pose = function(player, dt, moving)
            if hooks.pose then
                local a, tm, fl, face = hooks.pose(T, player, dt, moving)
                if a then return a, tm, fl, face end
            end
            local ch = A.K and A.K.channel
            if ch and ch.anim then   -- a channel holds its clip, looping
                ch.t = (ch.t or 0) + dt
                return ch.anim, ch.t, ch.once and 2 or 0, ch.face
            end
            return nil
        end,
        speedMult = function(player)
            local m = 1 + buffSum("ms")
            if hooks.speedMult then m = m * hooks.speedMult(T) end
            return m
        end,
        adBonus = function(player) return buffSum("ad") + (hooks.adBonus and hooks.adBonus(T, player) or 0) end,
        extraHp = function() return A.K and A.K.buffs and buffSum("hp") or 0 end,
        onKill = function(player, npc) if hooks.onKill then hooks.onKill(T, player, npc) end end,
        onDamage = function(player, dmg) if hooks.onDamage then hooks.onDamage(T, player, dmg) end end,
        mitigate = function(player, dmg, flags, source)   -- damage reduction buffs (dr: a fraction), then the kit's own
            local dr = math.min(0.9, buffSum("dr"))
            dmg = dmg * (1 - dr)
            -- armor / magic resist from buffs, like the items' (League's 100 / (100 + resist), relative to his own)
            local magicFlags = (DamageFlag.DAMAGE_LASER or 0) | (DamageFlag.DAMAGE_EXPLOSION or 0) | (DamageFlag.DAMAGE_FIRE or 0)
            local stat = ((flags or 0) & magicFlags ~= 0) and "mr" or "armor"
            local extra = buffSum(stat)
            if extra > 0 then
                local total = stat == "mr" and T.mr() or T.armor()
                dmg = dmg * (100 + total - extra) / (100 + total)
            end
            if hooks.mitigate then dmg = hooks.mitigate(T, player, dmg, flags, source) or dmg end
            return dmg
        end,
        mana = function()
            if hooks.resource then return hooks.resource(T) end   -- a bar of its own (Tryndamere's Fury)
            if not def.mana then return 0, 0 end
            return A.K and A.K.mana or T.maxMana(), T.maxMana()
        end,
        refill = function(f) if A.K and A.K.mana then T.restoreMana(T.maxMana() * f) end end,
        cds = function()
            if not A.K then return 0, 0, 0, 0 end
            return A.K.s.Q.cd, A.K.s.W.cd, A.K.s.E.cd, A.K.s.R.cd
        end,
        newRoomLate = true,   -- after the room change clears every effect: the kits start theirs again (Strut, Despair...)
        newRoom = function(player)
            local K_ = A.K
            if not K_ then return end
            if K_.dash and player then endDash(player) end
            K_.missiles, K_.zones, K_.cast, K_.channel = {}, {}, nil, nil
            if player then petsNewRoom(player) end
            if hooks.newRoom then hooks.newRoom(T, player) end
        end,
    }
    for _, h in ipairs({ "ghost", "ignoreHit", "onLethal", "minHp", "critBonus", "flying", "modelFlags", "modelScale", "skin", "grey", "noAttack", "noAutoAcquire", "rankKey" }) do
        if hooks[h] then local f = hooks[h]; k[h] = function(...) return f(T, ...) end end
    end
    return champion(key, k)
end

-- The champions' own files: everything in mod/champions/ (listed by the native layer)
local N = IsaacLeagueNative
if N and N.listdir and N.include then
    for _, file in ipairs(N.listdir("champions", ".lua") or {}) do
        local chunk, err = N.include("champions/" .. file)
        if chunk then
            local ok, e = pcall(chunk, T)
            if not ok then log("ERROR loading champions/" .. file, e) end
        else
            log("ERROR loading champions/" .. file, err)
        end
    end
else
    log("native layer missing: only the built-in champions are available")
end
end   -- toolkit

do   -- Isaac's own items on the League kit (mod/isaac_items.lua, loaded like the champions' files)
    local N = IsaacLeagueNative
    if N and N.include then
        local chunk, err = N.include("isaac_items.lua")
        if chunk then
            local ok, r = pcall(chunk, { T = S.T, S = S, log = log, frames = frames, getPlayer = getPlayer,
                                         DMG_PER_LEAGUE = DMG_PER_LEAGUE, addCallback = addCallback,
                                         isChampion = isAatrox })
            if ok then S.II = r else log("ERROR loading isaac_items.lua", r) end
        else
            log("ERROR loading isaac_items.lua", err)
        end
    end
end

log("main.lua loaded; champion ids:", resolveAatrox())

----------------------------------------------------------------------------------------------------
-- Per-frame logic
----------------------------------------------------------------------------------------------------
local function busy()
    local k = kit()
    if k.busy then return k.busy() end
    return A.Q.windup > 0 or A.E.dash > 0 or A.R.cast > 0
end
-- each attack clip's spell and its hit effect: BasicAttack / BasicAttack3 / RAttack2 -> AA_Hit_Tar01,
-- BasicAttack2 / RAttack1 -> AA_Hit_Tar02, PassiveAttack -> P_Hit_Tar, CritAttack -> AA_Crit_Hit_Tar
local AA_HIT = {
    aatrox_sheath_to_attack = "{57532b4b}", aatrox_attack1 = "{58532cde}", aatrox_attack3 = "{57532b4b}",
    aatrox_ult_attack1 = "{58532cde}", aatrox_ult_attack2 = "{57532b4b}", aatrox_passive_attack = "Aatrox_P_Hit_Tar",
    aatrox_crit = "Aatrox_AA_Crit_Hit_Tar",
}
local function dashing()
    local k = kit()
    if k.dashing then return k.dashing() end
    return A.E.dash > 0
end
local landSwing

-- League's basic attack: a wind-up (20% of the attack time: 0.3 base + Aatrox's -0.1 offset), then the damage lands
-- as the blade connects; moving or casting during the wind-up cancels it. The animation is sped up so its
-- contact frame lines up with the end of the wind-up.
function landSwing(player, sw)
    local t = sw.target
    -- a swing that has started still lands if the target slips behind a rock meanwhile
    if player.Position:Distance(t.Position) > math.max(autoReach(player, t), S.normalReach(player, t)) + 30 then return end
    local k = kit()
    if k.launch then k.launch(player, sw); return end   -- ranged: the missile flies, damage on arrival
    if k.autoHit then k.autoHit(player, t, sw); return end   -- toolkit kits: their own on-hit effects
    local dealt = LI.autoDamage(player, t, ad(player) * C.autoDamageMult)   -- crits
    bladeHit(player, t, dealt, false)
    LI.onAutoHit(player, t, dealt / DMG_PER_LEAGUE)   -- League items' on-hit effects
    if sw.passive then passiveHit(player, t) end
    local id = play(sw.snd .. "_OnHit")
    logOnce("aahit", "auto attack landed:", math.floor(ad(player) * C.autoDamageMult * C.damageScale * 10) / 10, "damage, sound",
        sw.snd .. "_OnHit", "id", id)
    if k.meleeHit then k.meleeHit(player, t, sw, dealt); return end
    -- the hit effect League's attack spell names (aatrox.bin mHitEffectKey)
    vfx(AA_HIT[sw.anim] or "{57532b4b}", { follow = (not t.isGrid) and t or nil, pos = t.Position, height = midHeight(t), dir = sw.dir })
end

local function autoAttack(player)
    if S.attackCooldown > 0 then S.attackCooldown = S.attackCooldown - 1 end
    local sw = S.swing
    if sw then
        local k = kit()
        if not validTarget(sw.target) or busy()
            or (S.attackTarget ~= sw.target and not (k.keepSwing and k.keepSwing(sw))) then   -- Kalista's can't be cancelled
            S.swing = nil   -- cancelled (League: moving or casting during the wind-up stops the attack)
            if S.action and S.action.anim == sw.anim then S.action = nil end
            S.attackCooldown = 0
            return
        end
        sw.left = sw.left - 1
        if sw.left <= 0 then S.swing = nil; landSwing(player, sw) end
        return
    end
    local t = S.attackTarget
    if not validTarget(t) or busy() then return end
    if S.action and S.action.ability and S.action.t < S.abilityShown(S.action) then return end   -- the spell's clip first
    if kit().noAttack and kit().noAttack() then return end   -- a kit that can't attack right now (Kayle's R)
    if player.Position:Distance(t.Position) > autoReach(player, t) or S.attackCooldown > 0 then return end
    local interval = math.max(6, math.floor((player.MaxFireDelay + 1) * C.autoDelayPerTear / (1 + LI.stat("as"))))
    local k = kit()
    if k.attackInterval then interval = k.attackInterval(interval) end   -- level and kit attack speed
    local windup = math.max(2, math.floor(interval * (k.windup or 0.2) + 0.5))
    local anim, sndName
    local n = A.P.attacks % 2
    if k.attackAnim then
        anim, sndName = k.attackAnim(n, player, t)
    elseif A.R.active > 0 then
        anim = n == 0 and "aatrox_ult_attack1" or "aatrox_ult_attack2"
        sndName = n == 0 and "sfx_Aatrox_AatroxRAttack1" or "sfx_Aatrox_AatroxRAttack2"
    elseif passiveReady() and not (t.isGrid or isFire(t)) then
        anim, sndName = "aatrox_passive_attack", "sfx_Aatrox_AatroxBasicAttack2"
        play("sfx_Aatrox_AatroxPassiveAttack_OnCast")
    elseif A.combat <= 0 and ANIM_LEN.aatrox_sheath_to_attack then
        -- League's "Attack1" clip: out of combat his sword is sheathed, so the first swing draws it
        -- (Aatrox_Sheath_to_Attack). In combat he alternates Attack2 / Attack3 (Aatrox_Attack1 / Aatrox_Attack3),
        -- the order of skin0.bin's attack sequence.
        anim, sndName = "aatrox_sheath_to_attack", "sfx_Aatrox_AatroxBasicAttack"
        A.P.attacks = -1   -- the next swing is Attack2
    else
        anim = n == 0 and "aatrox_attack1" or "aatrox_attack3"
        sndName = n == 0 and "sfx_Aatrox_AatroxBasicAttack2" or "sfx_Aatrox_AatroxBasicAttack3"
    end
    A.P.attacks = A.P.attacks + 1
    local dir = dirTo(player.Position, t.Position)
    local special = t.isGrid or isFire(t)
    S.swing = { target = t, left = windup, anim = anim, snd = sndName, passive = CHAMP == "aatrox" and passiveReady() and not special, dir = dir }
    do   -- some swings (Twisted Fate's cards) have no cast sound
        local N = IsaacLeagueNative
        if not (N and N.soundhas and (N.soundhas(sndName .. "_OnCast") or 0) == 0) then play(sndName .. "_OnCast") end
    end
    S.attackCooldown = interval
    S.attackAnim = C.attackAnimFrames
    playAction(anim, (IMPACT[anim] or 10) / 30 / (windup / FPS), dir, true, true)
end

local function rankUp(k)
    local kk = kit()
    if kk.rankKey and kk.rankKey(k) then saveRun(); return end   -- the kit spent Ctrl+key itself (Kha'Zix evolving)
    if not canRankUp(k) then
        log("can't level", k, "| level", A.level, "| rank", A.rank[k], "| points", skillPoints())
        return
    end
    A.rank[k] = A.rank[k] + 1
    -- League's skill level-up: hud_global Play_sfx_hud_base_spell_levelup (LevelUp_click belongs to the
    -- SpellPickChoice screens in UI.wad, not to the ability "+" buttons)
    play("sfx_hud_base_spell_levelup", 1.0)
    log("ranked up", k, "to", A.rank[k], "| level", A.level)
    saveRun()
end

local CASTS = { Q = castQ, W = castW, E = castE }

local function updateKit(player)
    local ci = player.ControllerIndex
    local aim = mouseWorld()
    -- Q/W/E: holding the key shows the indicator, releasing casts (League's quick cast with indicator).
    -- Right-click while aiming cancels, as in League.
    -- Level up: Ctrl+Q/W/E/R or a left-click on the gold button above the ability, as in League.
    -- Edges are found from IsButtonPressed ourselves so a short tap is never missed.
    local ctrl = Input.IsButtonPressed(Keyboard.KEY_LEFT_CONTROL, ci) or Input.IsButtonPressed(Keyboard.KEY_RIGHT_CONTROL, ci)
    S.rankDown = S.rankDown or {}
    if IsaacLeagueNative and IsaacLeagueNative.clicked then   -- left-click on a gold arrow (read from Windows)
        local k = ({ [1] = "Q", [2] = "W", [3] = "E", [4] = "R" })[IsaacLeagueNative.clicked()]
        if k then rankUp(k) end
    end
    if ctrl then
        for _, k in ipairs({ "Q", "W", "E", "R" }) do
            local down = Input.IsButtonPressed(KEYS[k], ci)
            if down and not S.rankDown[k] then rankUp(k) end
            S.rankDown[k] = down
        end
        -- remember held keys so letting go of Ctrl first doesn't also cast
        for _, k in ipairs({ "Q", "W", "E", "R" }) do S.keyDown[k] = Input.IsButtonPressed(KEYS[k], ci) end
        S.rWasDown = Input.IsButtonPressed(KEYS.R, ci)
        S.aiming = nil
        return true
    end
    S.rankDown = {}
    local k = kit()
    if k.keys then k.keys(player, ci, aim); return false end
    for _, k in ipairs({ "Q", "W", "E" }) do
        local down = Input.IsButtonPressed(KEYS[k], ci)
        if down and not S.keyDown[k] and S.learned(k) then S.aiming = k end
        if not down and S.keyDown[k] and S.aiming == k then
            S.aiming = nil
            CASTS[k](player, aim)
        end
        S.keyDown[k] = down
    end
    if S.aiming and Input.IsMouseBtnPressed(Mouse.MOUSE_BUTTON_RIGHT) then S.aiming = nil end
    local rDown = Input.IsButtonPressed(KEYS.R, ci)
    if rDown and not S.rWasDown then castR(player) end
    S.rWasDown = rDown
    return false
end

local function tickKit(player)
    local k = kit()
    if k.tick then
        k.tick(player)
        tickFx()
        if not k.noTickVfx then tickVfx() end
        if A.combat > 0 then A.combat = A.combat - 1 end
        S.moveLocked = k.locked and k.locked() or false
        return
    end
    updateQ(player)
    updateW(player)
    updateE(player)
    updateR(player)
    if A.P.cd > 0 then
        A.P.cd = A.P.cd - 1
        if A.P.cd == 0 then play("sfx_Aatrox_AatroxPassiveReady_OnBuffActivate") end
    end
    -- Deathbringer Stance: League's glow on the blade while the empowered attack is ready
    if A.P.cd <= 0 and not A.P.readyFx and hasVfx() then
        A.P.readyFx = vfx("Aatrox_P_Ready", { model = true, bone = "Buffbone_Glb_Weapon_1" })
        A.P.activateFx = vfx("Aatrox_P_Activate", { model = true, bone = "Buffbone_Glb_Weapon_1" })
    elseif A.P.cd > 0 and A.P.readyFx then
        vfxStop(A.P.readyFx); vfxStop(A.P.activateFx)
        A.P.readyFx, A.P.activateFx = nil, nil
    end
    if (A.E.healFx or 0) > 0 then A.E.healFx = A.E.healFx - 1 end
    tickFx()
    tickVfx()
    if A.combat > 0 then A.combat = A.combat - 1 end
    updateHops()
    S.moveLocked = A.Q.windup > 0 or A.E.dash > 0 or A.R.cast > 0
    for i = #A.flashes, 1, -1 do
        A.flashes[i].age = A.flashes[i].age + 1
        if A.flashes[i].age > 9 then table.remove(A.flashes, i) end
    end
    if A.hitstop > 0 then A.hitstop = A.hitstop - 1 end
end

----------------------------------------------------------------------------------------------------
-- Look: Aatrox's sprite, rendered from his League model by scripts/render_champion.py into
-- resources/gfx/generated/aatrox.anm2 (git-ignored, built from your own League files).
----------------------------------------------------------------------------------------------------
local look = { sprite = nil, anim = nil, facing = "Down", ok = false, acc = 0 }

-- 3D look: when our native layer is installed (native/, Lua5.3.3r.dll proxy) the real model is drawn with
-- OpenGL after Isaac's frame, and the sprite above stays as the fallback.
local model = { anim = "aatrox_idle1", time = 0, yaw = 0, goalYaw = 0, flags = 0, scale = 1 }
S.model = model   -- isaac_items.lua aims Tractor Beam along model.yaw
if native then log("native layer:", native.version()) else log("native layer not installed: using sprites") end

-- yaw for the native renderer: 0 = facing the camera (down), pi/2 = facing right
local function yawOf(dx, dy) return math.atan(dx, dy) end

local function turnToward(cur, goal, step)
    local d = (goal - cur + math.pi) % (2 * math.pi) - math.pi
    if math.abs(d) <= step then return goal end
    return cur + (d > 0 and step or -step)
end

-- Standing/running animation for his current state, and the League units/s its run cycle covers at 1x.
local function locomotion(moving, speed)
    local k = kit()
    if k.locomotion then return k.locomotion(moving, speed) end
    if A.R.active > 0 then return moving and "aatrox_ult_run" or "aatrox_ult_idle", 300 end
    if passiveReady() then return moving and "aatrox_passive_run" or "aatrox_passive_idle", 259.7 end
    if A.combat > 0 then return moving and "aatrox_unsheath_run01" or "aatrox_unsheath_idle1", 419.8 end
    return moving and "aatrox_sheath_run01" or "aatrox_idle1", C.walkCycleSpeed
end

-- League's transition clips between stances (skin0.bin mBlendDataTable, TransitionClipBlendData): stopping after
-- a sheathed run sheathes the sword into idle, leaving the passive stance re-sheathes, and so on. Every other
-- change cross-fades over 0.1 s in the renderer (TimeBlendData). Moving cancels a transition, as in League.
local TRANS = {
    ["aatrox_sheath_run01>aatrox_idle1"] = "aatrox_idle_in_sheath",
    ["aatrox_unsheath_idle1>aatrox_idle1"] = "aatrox_idle_in_sheath",
    ["aatrox_passive_run>aatrox_passive_idle"] = "aatrox_passive_into_idle1",
    ["aatrox_passive_idle>aatrox_idle1"] = "aatrox_resheath_fullbody",
    ["aatrox_passive_run>aatrox_idle1"] = "aatrox_resheath_fullbody",
    ["aatrox_unsheath_idle1>aatrox_passive_idle"] = "aatrox_unsheath_to_passive",
    ["aatrox_unsheath_run01>aatrox_passive_idle"] = "aatrox_unsheath_to_passive",
    ["aatrox_idle1>aatrox_unsheath_idle1"] = "aatrox_unsheath",
    -- Pyke
    ["pyke_run_base>pyke_idle1"] = "pyke_idle_in",
    ["pyke_run_haste>pyke_idle1"] = "pyke_idle_in",
    ["pyke_spell2_idle>pyke_idle1"] = "pyke_spell2_exit2idle",
    ["pyke_spell2_move>pyke_idle1"] = "pyke_spell2_exit2idle",
    ["pyke_spell2_move>pyke_spell2_idle"] = "pyke_spell2_move2idle",
}
-- Pyke's spells end in their own settle clip when he's standing still (Spell1_toidle and the like)
local FOLLOW = {
    pyke_spell1_short_hit = "pyke_spell1_short_hit_toidle", pyke_spell1_long_hook = "pyke_spell1_long_hook_toidle",
    pyke_spell1_long_hit = "pyke_spell1_long_hit_toidle", pyke_spell3_hit = "pyke_spell3_hit_toidle",
    pyke_spell4 = "pyke_spell4_toidle", pyke_spell4_hit = "pyke_spell4_hit_toidle",
}

local function updateModel(player, moving)
    local speed = player.Velocity:Length() * FPS / LU
    local act = S.action
    if act and act.interruptible and moving and not dashing() and not (act.ability and act.t < S.abilityShown(act)) then
        S.action, act = nil, nil
    end
    local k = kit()
    local xAnim, xTime, xFlags, xFace
    if k.pose and not act then xAnim, xTime, xFlags, xFace = k.pose(player, 1 / FPS, moving) end
    if xAnim then   -- a kit's own held pose: Xerath's channels, Pyke charging Bone Skewer
        model.anim, model.time, model.flags = xAnim, xTime or 0, xFlags or 0   -- a hook may leave out time and flags
        if xFace and xFace:Length() > 0.01 then model.goalYaw = yawOf(xFace.X, xFace.Y) end
    elseif act then
        model.anim, model.time, model.flags = act.anim, act.t, 2
        if act.dir then model.goalYaw = yawOf(act.dir.X, act.dir.Y) end
        if A.hitstop == 0 then act.t = act.t + act.rate / FPS end
        if act.t >= act.len then
            S.action = nil
            if act.queued then playAction(table.unpack(act.queued)) end
            if not act.queued and FOLLOW[act.anim] and not moving then playAction(FOLLOW[act.anim], 1, act.dir, true, true) end
        end
    else
        local anim, cycle = locomotion(moving, speed)
        -- a run League plays as a sequence of clips (skin0.bin SequencerClipData: Aurelion Sol's Run_Base is four
        -- clips, B C D A): play them in turn, carrying the leftover time into the next one
        local seq = type(anim) == "table" and anim or nil
        if seq then
            if model.seq ~= seq or seq[model.seqI or 0] ~= model.anim then model.seq, model.seqI = seq, 1 end
            anim = seq[model.seqI]
        else
            model.seq = nil
        end
        local tr = not moving and TRANS[model.anim .. ">" .. anim]
        if tr and ANIM_LEN[tr] then
            playAction(tr, 1, nil, true, true)
            model.anim, model.time, model.flags = tr, 0, 2
            return
        end
        if anim ~= model.anim then model.anim, model.time = anim, 0 end
        model.time = model.time + (moving and speed / cycle or 1) / FPS
        local len = seq and ANIM_LEN[model.anim]
        if len and len > 0 and model.time >= len then
            model.seqI = model.seqI % #seq + 1
            model.anim, model.time = seq[model.seqI], model.time - len
        end
        model.flags = 0
        if moving then model.goalYaw = yawOf(player.Velocity.X, player.Velocity.Y) end
    end
    if A.R.active > 0 or A.R.cast > 0 then model.flags = model.flags | 1 end   -- wings out
    if k.ghost and k.ghost() then model.flags = model.flags | 8 end   -- Pyke camouflaged, Kog'Maw after death: ghostly
    if k.modelFlags then model.flags = model.flags | k.modelFlags() end
    local goalScale = k.modelScale and k.modelScale() or (A.R.active > 0 and K.R.scale or 1)
    goalScale = goalScale * LI.sizeMult(player)   -- Heartsteel
    -- Isaac's own short scenes (holding up a new item, pill or card; happy / sad; the thought bubbles over his head)
    -- place things at his head, about 30 px up: the champion shrinks to Isaac's height while one plays
    if not player:IsExtraAnimationFinished() and not S.hidIsaac then
        local sp = player:GetSprite()
        for _, a in ipairs(S.ISAAC_SCENES) do
            if sp:IsPlaying(a) then goalScale = goalScale * S.ISAAC_HEIGHT; break end
        end
    end
    model.scale = model.scale + (goalScale - model.scale) * 0.15
    model.yaw = turnToward(model.yaw, model.goalYaw, 0.5)   -- League turns fast; ~6 updates for a half turn
    -- spawn check (Ryan: the model "moves around" after spawning, before the first move): the first 4 s of a room
    -- after a spawn-in, every 15 updates, what the model plays and where Isaac's body is
    if S.hideUntil and game:GetFrameCount() - S.hideUntil < 120 and game:GetFrameCount() % 15 == 0 then
        local sp = player:GetSprite()
        log(string.format("spawn look: f%d anim %s t %.2f flags %d yaw %.2f scale %.2f | pos %.1f,%.1f vel %.2f | isaac walking %s %s",
            game:GetFrameCount() - S.hideUntil, tostring(model.anim), model.time or 0, model.flags or 0, model.yaw,
            model.scale, player.Position.X, player.Position.Y, player.Velocity:Length(), tostring(sp:IsPlaying("WalkDown")),
            tostring(player:IsExtraAnimationFinished())))
    end
end

local function loadLook()
    if look.sprite then return end
    look.sprite = Sprite()
    look.sprite:Load("gfx/generated/aatrox.anm2", true)
    look.sprite:Play("IdleDown", true)
    look.sprite.Scale = Vector(1 / C.spriteDensity, 1 / C.spriteDensity)
    look.ok = true
    log("loaded gfx/generated/aatrox.anm2")
end

local function dirName(dx, dy)
    if math.abs(dx) > math.abs(dy) then return dx > 0 and "Right" or "Left" end
    return dy > 0 and "Down" or "Up"
end

local function updateLook(player)
    loadLook()
    -- moving/standing with hysteresis, so bumping into something doesn't flicker between run and idle
    local v = player.Velocity:Length()
    if v > 1.0 then S.moving, S.stillFrames = true, 0
    elseif v < 0.5 then
        S.stillFrames = (S.stillFrames or 0) + 1
        if S.stillFrames >= 3 then S.moving = false end
    end
    -- pinned: he has a way to go and isn't moving. Standing in range attacking (no path) used to count too, and then he
    -- followed the raw cell-by-cell path, zigzagging, for a second whenever the enemy moved off
    if (S.moveTarget or validTarget(S.attackTarget)) and v < 0.3 and not S.moveLocked and S.path and #S.path > 0 then
        S.stuck = (S.stuck or 0) + 1
    else S.stuck = 0 end
    local base = "Idle"
    local t = S.attackTarget
    if S.attackAnim > 0 or (S.action and not S.action.interruptible) then
        S.attackAnim = math.max(0, S.attackAnim - 1)
        base = "Attack"
        if validTarget(t) then
            local dx, dy = t.Position.X - player.Position.X, t.Position.Y - player.Position.Y
            look.facing = dirName(dx, dy)
        end
    elseif S.moving then
        base = "Walk"
        look.facing = dirName(player.Velocity.X, player.Velocity.Y)
    end
    local name = base .. look.facing
    if name ~= look.anim then
        look.anim = name
        look.sprite:Play(name, base == "Attack")
    end
    -- Walk plays as fast as he moves (feet stay planted); everything else at normal speed.
    local rate = 1
    if base == "Walk" then
        rate = (player.Velocity:Length() * 30 / LU) / C.walkCycleSpeed
    end
    -- the 3D model runs whenever he moves, even inside the 2D sprite's attack window (S.attackAnim): moving after the
    -- shot cancels the attack's follow-through into the run, as in League. Keyed on the sprite's "Walk" alone, a move
    -- order right after an attack played the attack clip while he moved, so he slid (Miss Fortune; Ryan 2026-12-13).
    -- Not during the wind-up (S.swing): that shot still lands, so its clip stays.
    updateModel(player, base == "Walk" or (S.moving and not S.swing and not S.moveLocked))
    look.acc = look.acc + rate
    while look.acc >= 1 do
        look.sprite:Update()
        look.acc = look.acc - 1
    end
    -- hide Isaac's own body/head; our sprite is drawn in MC_POST_PLAYER_RENDER
    player:GetSprite().Color = Color(1, 1, 1, 0, 0, 0, 0)
end

-- each champion's death clip, when it isn't <champ>_death (Kog'Maw ships only his Mordekaiser-ult one)
C.deathAnim = { kogmaw = "kogmaw_death_for_mordekaiser" }
-- the death clip: the kit's own, <champ>_death, or whatever death clip the model has (Ahri's is just "death"; 57
-- champions' <champ>_death didn't exist, so they died in their idle pose)
function S.deathAnim()
    local want = C.deathAnim[CHAMP] or CHAMP .. "_death"
    local kd = kit()
    local own = kd.def and kd.def.anims and kd.def.anims.len   -- this model's clips (ANIM_LEN holds every kit's)
    if not own or own[want] then return want end
    if own.death then return "death" end
    local best
    for a in pairs(own) do
        if a:match("death") and not a:match("to") and (not best or #a < #best) then best = a end
    end
    return best or want
end
-- The 3D model, sent every frame from MC_POST_RENDER: MC_POST_PLAYER_RENDER skips frames while Isaac blinks
-- through its invincibility after a hit, which made the model and HUD flicker (League shows no such blink)
local function drawModel(player)
    if not look.ok then return end
    do
        local p = Isaac.WorldToScreen(player.Position)
        local m = Isaac.WorldToScreen(Input.GetMousePosition(true))   -- lets the DLL measure points -> pixels
        local anim, time, flags = model.anim, model.time, model.flags
        if S.dying then   -- League's death animation, held on its last frame
            anim, time, flags = S.deathAnim(), (Isaac.GetFrameCount() - S.dying) / 60, 2 | 16   -- 16: League hides the death clip's submeshes
        end
        if native.model then native.model(CHAMP) end   -- which champion's model and HUD the DLL draws
        VFX_MODEL.scale = model.scale * C.modelScale
        -- a form drawn as another model in the champion's pose (Kayn's Rhaast / Shadow Assassin): flag 16 hides the
        -- champion's own submeshes the form replaces (export_model: FORM_SUBMESHES), its skeleton still carries effects
        local skin = kit().skin and kit().skin()
        -- a champion with forms keeps the submeshes its forms replace under the death-hide bit (export_model), so
        -- dying in his own form hid his whole body: Kayn vanished instead of dying (Ryan, 2026-12-13)
        if S.dying and kit().skin and not skin then flags = flags & ~16 end
        if S.hidden() then flags = flags | 32 end   -- 32: not drawn yet (spawning in); effects still follow him
        anim = anim and anim:sub(1, 31)   -- the .l3d keeps 31 characters of a clip's name (Volibear's long ones)
        native.draw(p.X, p.Y, model.yaw, anim, time, model.scale * C.modelScale, skin and (flags | 16) or flags, m.X, m.Y)
        IDLEFX.tick(not S.dying and not H.dead and not S.hidden())   -- the champion's always-on League effects
        if skin and native.drawExtra then native.drawExtra(skin, 0, p.X, p.Y, model.yaw, anim, time, model.scale * C.modelScale, flags & ~16) end
        if A.K and S.T.drawPets then S.T.drawPets(C.modelScale) end
    end
end

local function onPlayerRender(_, player, offset)
    if player.Index == getPlayer().Index then S.playerRendered, S.playerRenderSeen = true, true end   -- see onRender
    if not isAatrox(player) or not look.ok or native then return end
    look.sprite:Render(Isaac.WorldToScreen(player.Position), Vector(0, 0), Vector(0, 0))
end
addCallback(ModCallbacks.MC_POST_PLAYER_RENDER, onPlayerRender, "playerRender")

-- A move order just in front of an open door goes through it, as walking into it does in Isaac: the click is moved
-- onto the door itself (its cell is walkable), so he keeps going until he touches it. Stored on S, not as a new local
-- (main.lua's top level is near Lua's 200-local limit).
function S.throughDoor(pos)
    local room = game:GetRoom()
    for slot = 0, DoorSlot.NUM_DOOR_SLOTS - 1 do
        local door = room:GetDoor(slot)
        if door and door:IsOpen() and pos:Distance(door.Position) <= 60 then
            S.doorGoal = door.Position
            return door.Position
        end
    end
    S.doorGoal = nil
    return pos
end

-- Minimap travel: click a room on the minimap and he walks there, room by room, through the doors on the way. In a
-- room with enemies the trip waits (its doors are shut anyway) and goes on once it's clear. Any move, attack, stop or
-- hold order of the player's own ends it, during a fight too.
-- The route is a breadth-first search over the rooms you know about (the ones the minimap shows), neighbours being
-- rooms whose cells touch; in each room he heads for the door into the next room of the route.
function S.roomCells()
    local level = game:GetLevel()
    local cellOf, rooms = {}, level:GetRooms()
    local curIdx = level:GetCurrentRoomDesc().SafeGridIndex
    for i = 0, rooms.Size - 1 do
        local d = rooms:Get(i)
        if d and d.GridIndex >= 0 and (d.VisitedCount > 0 or d.DisplayFlags ~= 0 or d.SafeGridIndex == curIdx) then
            local shape = 1
            pcall(function() shape = d.Data.Shape end)
            local cw = (shape == 6 or shape == 7 or shape >= 8) and 2 or 1
            local ch = (shape == 4 or shape == 5 or shape >= 8) and 2 or 1
            for dy = 0, ch - 1 do
                for dx = 0, cw - 1 do
                    local missing = (shape == 9 and dx == 0 and dy == 0) or (shape == 10 and dx == 1 and dy == 0)
                        or (shape == 11 and dx == 0 and dy == 1) or (shape == 12 and dx == 1 and dy == 1)
                    if not missing then cellOf[d.GridIndex + dx + dy * 13] = d.SafeGridIndex end
                end
            end
        end
    end
    return cellOf
end
-- the room after the current one on the way to goal (a SafeGridIndex), or nil when there's no known way.
-- blocked["from>to"]: rooms that touch but turned out to have no open door between them
function S.nextRoomToward(goal, blocked)
    local cellOf = S.roomCells()
    local start = game:GetLevel():GetCurrentRoomDesc().SafeGridIndex
    local prev, queue, qi = { [start] = start }, { start }, 1
    local cellsOf = {}
    for c, r in pairs(cellOf) do cellsOf[r] = cellsOf[r] or {}; table.insert(cellsOf[r], c) end
    while qi <= #queue do
        local r = queue[qi]; qi = qi + 1
        if r == goal then break end
        for _, c in ipairs(cellsOf[r] or {}) do
            local col = c % 13
            for _, n in ipairs({ col > 0 and c - 1 or -1, col < 12 and c + 1 or -1, c - 13, c + 13 }) do
                local nr = n >= 0 and cellOf[n]
                if nr and prev[nr] == nil and not blocked[r .. ">" .. nr] then prev[nr] = r; queue[#queue + 1] = nr end
            end
        end
    end
    if prev[goal] == nil or goal == start then return nil end
    local r = goal
    while prev[r] ~= start do r = prev[r] end
    return r
end
function S.mapGoto(col, row)
    if not col or col < 0 or col > 12 or row < 0 or row > 12 then return end
    local goal = S.roomCells()[math.floor(row) * 13 + math.floor(col)]
    if not goal then return end
    if goal == game:GetLevel():GetCurrentRoomDesc().SafeGridIndex then S.travel = nil; return end
    S.travel = { goal = goal, blocked = {} }
    S.attackTarget, S.attackMove, S.hold = nil, nil, nil
    log("map travel to room", goal)
end
function S.tickTravel(player)
    local t = S.travel
    if not t then return end
    local level, room = game:GetLevel(), game:GetRoom()
    local here = level:GetCurrentRoomDesc().SafeGridIndex
    if here == t.goal then   -- arrived
        S.travel = nil
        if t.room ~= nil then S.moveTarget = nil end
        return
    end
    if not room:IsClear() then   -- a fight: stand here, and go on when it's won
        if t.room == here then S.moveTarget = nil end
        t.room, t.since = nil, nil
        return
    end
    if t.room == here and S.moveTarget then return end   -- already heading for this room's door
    local now = game:GetFrameCount()
    if t.sinceRoom ~= here or not t.since then t.sinceRoom, t.since = here, now end
    while true do
        local nextR = S.nextRoomToward(t.goal, t.blocked)
        for slot = 0, DoorSlot.NUM_DOOR_SLOTS - 1 do
            local d = room:GetDoor(slot)
            if d and d:IsOpen() and nextR then
                local td = level:GetRoomByIdx(d.TargetRoomIndex)
                if d.TargetRoomIndex == nextR or (td and td.SafeGridIndex == nextR) then
                    t.room = here
                    S.attackTarget, S.moveTarget, S.doorGoal = nil, d.Position, d.Position
                    return
                end
            end
        end
        -- doors aren't open yet in a room's first frames, or right after its last enemy dies: giving up there ended
        -- the trip at every door (Ryan 2026-12-25). Still none after two seconds: locked or no door, so another way round
        if now - t.since < 60 then return end
        if not nextR then log("map travel: no way to", t.goal); S.travel = nil; return end
        t.blocked[here .. ">" .. nextR] = true
    end
end

local function onPlayerUpdate(_, player)
    if player.Index ~= getPlayer().Index or not isAatrox(player) then return end
    local ci = player.ControllerIndex
    if A.champ ~= CHAMP then   -- switched champion (console command): fresh kit
        resetKit()
        H.hp = maxHp(player)
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_SPEED)
        player:EvaluateItems()
        log("champion:", CHAMP)
    end
    local mh = player:GetMaxHearts()
    if kit().hpToAd and mh ~= S.maxHearts then   -- Pyke's passive: max health becomes AD
        player:AddCacheFlags(CacheFlag.CACHE_DAMAGE)
        player:EvaluateItems()
    end
    S.maxHearts = mh

    local rightDown = Input.IsMouseBtnPressed(Mouse.MOUSE_BUTTON_RIGHT)
    -- a right-click on the HUD (selling an item) is not a move order, for as long as it's held
    if rightDown and (S.hudHold or (not S.rightWasDown and LI.hudClick())) then S.hudHold, rightDown = true, false end
    if not Input.IsMouseBtnPressed(Mouse.MOUSE_BUTTON_RIGHT) then S.hudHold = nil end
    if rightDown then
        if not S.rightWasDown then S.order() end
        S.travel = nil   -- a move or attack order of his own ends minimap travel
        local pos = mouseWorld()
        local enemy = enemyAt(pos)
        -- League: a voice line now and then on move/attack orders, but never back to back: after one, orders stay
        -- quiet for a while (players click several times a second, so a per-click chance alone chatters)
        local now = Isaac.GetFrameCount()
        if not S.rightWasDown and now >= (S.orderVoAt or 0) then
            local N = cname()
            local before = S.voCount
            if enemy then vo("vo_" .. N .. "_Attack2DGeneral", 0.2)
            elseif CHAMP == "aatrox" and A.R.active > 0 then vo("vo_Aatrox_Move2DRReady", 0.15)
            else vo(math.random() < 0.85 and "vo_" .. N .. "_Move2DStandard" or "vo_" .. N .. "_Move2DLong", 0.12) end
            if S.voCount ~= before then S.orderVoAt = now + 60 * (15 + math.random() * 10) end   -- 15-25 s
        end
        if enemy then
            if S.attackTarget ~= enemy or not S.rightWasDown then
                S.clickTarget, S.clickFrame, S.clickPos = enemy, game:GetFrameCount(), nil   -- red arrows on it
            end
            -- keep the same stand-in for a grid target so a held click doesn't restart the swing
            if not (enemy.isGrid and S.attackTarget and S.attackTarget.isGrid and S.attackTarget.index == enemy.index) then
                S.orderAttack(player, enemy)
            end
            S.moveTarget = nil
        else
            S.clickTarget = nil
            S.attackTarget, S.moveTarget = nil, S.throughDoor(pos)
            if not S.rightWasDown then showMarker(pos) end
        end
    end
    S.rightWasDown = rightDown
    S.tickTravel(player)

    if Input.IsButtonTriggered(Keyboard.KEY_S, ci) then
        S.moveTarget, S.attackTarget, S.hold, S.attackMove, S.attackMoveArmed, S.travel = nil, nil, nil, nil, nil, nil
    end
    -- League's other orders. A then left-click: attack-move (the enemy nearest the cursor, or walk there and
    -- attack whatever comes into range on the way). H: hold position (stop, still attack in range, never chase).
    -- Idle, he attacks enemies that walk into range (League's auto-acquire).
    if Input.IsButtonTriggered(Keyboard.KEY_A, ci) then S.attackMoveArmed = true end
    if rightDown or S.aiming then S.attackMoveArmed = nil end
    if rightDown then S.hold, S.attackMove = nil, nil end
    local leftDown = Input.IsMouseBtnPressed(Mouse.MOUSE_BUTTON_LEFT)
    if leftDown and not S.leftWasDown and LI.overHud() then   -- a click on the shop or HUD (the minimap: travel)
        local idx, _, col, row = native.hit()
        if idx == 22 then S.mapGoto(col, row)
        -- one of your items on the item bar, shop closed: use it (League's click-to-use; the shop picks it for Sell)
        elseif idx and idx >= 7 and idx <= 12 and not LI.state.shopOpen then LI.useActive(player, idx - 6) end
        leftDown = false
    end
    local leftHeld = Input.IsMouseBtnPressed(Mouse.MOUSE_BUTTON_LEFT)
    if S.attackMoveArmed and leftDown and not S.leftWasDown then
        S.order()
        S.attackMoveArmed, S.hold, S.travel = nil, nil, nil
        local pos = mouseWorld()
        local e = nearestEnemy(player, pos, lu(400))
        if e then
            S.attackTarget, S.moveTarget, S.attackMove = e, nil, nil
            S.clickTarget, S.clickFrame, S.clickPos = e, game:GetFrameCount(), nil
        else
            S.attackTarget, S.moveTarget, S.attackMove = nil, S.throughDoor(pos), true
            showMarker(pos)
        end
    end
    -- the button itself, not leftDown: a click on the HUD clears leftDown, and remembering that made the next frame of
    -- the same click a new one, so one click on a potion stack drank every potion in it
    S.leftWasDown = leftHeld
    if Input.IsButtonTriggered(Keyboard.KEY_H, ci) then
        S.moveTarget, S.attackTarget, S.path, S.attackMove, S.hold, S.travel = nil, nil, nil, nil, true, nil
    end
    if S.moveTarget == nil then S.attackMove = nil end
    S.trackBody(player)
    if S.hold and validTarget(S.attackTarget) and player.Position:Distance(S.attackTarget.Position) > autoReach(player, S.attackTarget) then
        S.attackTarget = nil   -- holding: no chasing
    end
    if not validTarget(S.attackTarget) and (S.moveTarget == nil or S.attackMove) and not S.aiming and not S.dying
        and not busy() and not (kit().noAutoAcquire and kit().noAutoAcquire()) then
        local e = nearestEnemy(player, player.Position)
        if e then S.attackTarget, S.moveTarget, S.attackMove = e, nil, nil end
    end

    if (S.muteGrunt or 0) > 0 then
        S.muteGrunt = S.muteGrunt - 1
        SFX:Stop(SoundEffect.SOUND_ISAAC_HURT_GRUNT)
    end
    syncHealth(player)
    local frozen = LI.frozen()   -- Zhonya's Hourglass: no casts or attacks, cooldowns keep ticking
    if not frozen then updateKit(player) end
    tickKit(player)
    if not frozen then autoAttack(player) end
    LI.update(player)   -- League items: actives, buffs, gold, shop stands
    -- League has no momentum: with no move order he stops dead instead of sliding on Isaac's friction
    local l, r, u, d = steering(player)
    if l + r + u + d == 0 and not dashing() and not LI.dashing() then player.Velocity = Vector(0, 0) end
    updateLook(player)

    if S.markerTimer > 0 then
        S.markerTimer = S.markerTimer - 1
        if S.markerTimer == 0 and S.marker and S.marker:Exists() then S.marker:Remove() end
    end
end
addCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPlayerUpdate, "playerUpdate")


----------------------------------------------------------------------------------------------------
-- League overlay (native layer): ability indicators on the ground, move-click arrows, HUD, cursor.
-- Positions go to the DLL in Isaac screen points; it measures how points map to window pixels.
----------------------------------------------------------------------------------------------------
local AIM_COLOR = { 0.85, 0.92, 1.0, 0.55 }     -- League's own-ability indicator: pale blue-white
local CAST_COLOR = { 1.0, 0.22, 0.16, 0.85 }    -- Aatrox's Q telegraph while it winds up: red

local function screenScale(pos)   -- screen points per world unit around pos
    local a, b = Isaac.WorldToScreen(pos), Isaac.WorldToScreen(pos + Vector(100, 0))
    return (b.X - a.X) / 100
end

----------------------------------------------------------------------------------------------------
-- League's own ability indicators ("targeters"). mod/targeters.lua (scripts/export_targeting.py) lists each spell's
-- mTargeterDefinitions from the champion bin; the textures are League's (league_targeting.pak, tg_<name>), drawn
-- additively on the ground through native.fx. Defaults when a targeter names no texture are League's own:
-- the skillshot arrow is locallinemissilebase stretched along the line plus the locallinemissiletarget arrowhead,
-- range rings are circularrangeindicatorul (one quarter, mirrored four ways), ground circles aoe, cones
-- conicrangeindicator. A charged spell (growMax/growTime) also draws its *MaxGrow textures at full length: the dim
-- ghost of the fully charged arrow and ring (Xerath Q, Varus Q).
----------------------------------------------------------------------------------------------------
-- Every champion's always-on League effects: the skin's idleParticlesEffects (mod/idle_fx.lua, written by
-- scripts/export_idle_fx.py), which League plays on the champion whatever he is doing: Brand's burning hands and hair,
-- Thresh's head flame and lantern, Kalista's ghostly glow, Xerath's arcane bonds between his floating stones (a
-- second joint makes it a beam from one joint to the other). Only Xerath's were played before (Ryan, 2026-12-24).
-- Started from drawModel once the model is up, stopped while he dies or is hidden, remade after a room's clear.
----------------------------------------------------------------------------------------------------
-- The effect keys League plays as missiles (mod/missile_fx.lua, scripts/export_missiles.py): their systems are
-- turned so local +Y runs along the flight. Drawn in the ordinary frame, Xerath's auto-attack bolt stood upright and
-- vanished when fired sideways (Ryan, 2026-12-24).
MISSILEFX = {}
do
    local N = IsaacLeagueNative
    if N and N.include then
        local ok, t = pcall(N.include("missile_fx.lua") or error)
        if ok and type(t) == "table" then MISSILEFX = t else log("missile_fx.lua not loaded:", t) end
        ok, t = pcall(N.include("vfx_joints.lua") or error)   -- scripts/export_joints.py: { champion = { key = joints } }
        if ok and type(t) == "table" then MISSILEFX.joints = t else log("vfx_joints.lua not loaded:", t) end
    end
end

IDLEFX = { data = {} }
do
    local N = IsaacLeagueNative
    if N and N.include then
        local chunk = N.include("idle_fx.lua")
        local ok, t = pcall(chunk or error)
        if ok and type(t) == "table" then IDLEFX.data = t else log("idle_fx.lua not loaded:", t) end
    end
    function IDLEFX.stop()
        if IDLEFX.ids then for _, id in ipairs(IDLEFX.ids) do vfxStop(id) end end
        IDLEFX.ids, IDLEFX.champ = nil, nil
    end
    function IDLEFX.tick(on)
        if IDLEFX.ids and IDLEFX.champ ~= CHAMP then IDLEFX.stop() end
        if not on then if IDLEFX.ids then IDLEFX.stop() end; return end
        if IDLEFX.ids or not hasVfx() then return end
        IDLEFX.ids, IDLEFX.champ = {}, CHAMP
        for _, e in ipairs(IDLEFX.data[CHAMP] or {}) do
            local id
            if e[3] and IsaacLeagueNative.vfxlink then
                id = IsaacLeagueNative.vfxlink(e[1], VFX_MODEL.scale, e[2], e[3])
                if id and id <= 0 then id = nil end
            else
                id = vfx(e[1], { model = true, bone = e[2] })
            end
            if id then IDLEFX.ids[#IDLEFX.ids + 1] = id end
        end
    end
end

TGT = { data = {} }
do
    local N = IsaacLeagueNative
    if N and N.include then
        local chunk = N.include("targeters.lua")
        local ok, t = pcall(chunk or error)
        if ok and type(t) == "table" then TGT.data = t else log("targeters.lua not loaded:", t) end
    end
    local QUARTER = { circularrangeindicatorul = true, quartercircle = true, quartercircle_dark = true }
    local function rk(v, rank)   -- a per-rank list (index 1 = rank 1; 0: no override at that rank) or one number
        if type(v) ~= "table" then return v end
        local x = v[math.max(1, math.min(#v, rank or 1))]
        return x ~= 0 and x or nil
    end
    local function quad(tex, x, y, dx, dy, w, h, a, u0, v0, u1, v1)
        IsaacLeagueNative.fx("tg_" .. tex, x, y, dx, dy, w, h, a, 1, 1, 1, 1, 0, u0 or 0, v0 or 0, u1 or 1, v1 or 1)
    end
    -- a ring or disc texture centred on c (screen points), r its radius in points, its top turned to face (or up)
    local function ring(tex, c, r, a, face)
        if QUARTER[tex] then   -- one quarter of the ring, its centre at the image's top-left corner: mirrored four ways
            local h = r / 2
            quad(tex, c.X + h, c.Y + h, 0, -1, r, r, a, 0, 0, 1, 1)
            quad(tex, c.X - h, c.Y + h, 0, -1, r, r, a, 1, 0, 0, 1)
            quad(tex, c.X + h, c.Y - h, 0, -1, r, r, a, 0, 1, 1, 0)
            quad(tex, c.X - h, c.Y - h, 0, -1, r, r, a, 1, 1, 0, 0)
        else
            quad(tex, c.X, c.Y, face and face.X or 0, face and face.Y or -1, 2 * r, 2 * r, a)
        end
    end
    -- the skillshot arrow from s (screen points) along d: base stretched to the arrowhead, arrowhead a square at the end
    local function arrow(base, tip, s, d, len, w, a)
        local head = math.min(w, len)
        local body = len - head
        if body > 0 then quad(base, s.X + d.X * body / 2, s.Y + d.Y * body / 2, d.X, d.Y, w, body, a) end
        quad(tip, s.X + d.X * (body + head / 2), s.Y + d.Y * (body + head / 2), d.X, d.Y, w, head, a)
    end

    function TGT.has(champ, spell)
        local c = spell and TGT.data[champ]
        return c ~= nil and c[spell] ~= nil
    end

    -- Draw spell's targeters for an aim from pos to aim (world). o: rank, range / radius / width (the kit's League
    -- numbers, used where the targeter gives none), charge (0..1 of a charged spell's growth), alpha, center (world,
    -- overrides where a ground circle goes), noRange (skip range rings), target (world: the targeted unit, false when
    -- there is none). Parts League hangs on the target (center / start 2: Miss Fortune Q's bounce cone, Vayne E's push
    -- line, Brand R's bounce circle) are drawn there, and not at all without one. from: a list of places (world) for the
    -- parts League starts on the champion's ball, shadows or soldiers or at a drag's start, one copy each (a kit's
    -- sp.indicatorFrom). wall: { near, far } (world) for the parts on a wall in the way, false when there is none (a
    -- kit's sp.indicatorWall). bow: how far an arc swings out (x its length). Returns true when something was drawn.
    function TGT.draw(champ, spell, pos, aim, o)
        local list = TGT.has(champ, spell) and TGT.data[champ][spell]
        local N = IsaacLeagueNative
        if not list or not (N and N.fx) then return false end
        o = o or {}
        local rank, a = o.rank or 1, o.alpha or 0.9
        local p, k = Isaac.WorldToScreen(pos), screenScale(pos)
        local d = aim - pos
        local dist = d:Length()
        d = dist > 0.01 and d / dist or Vector(0, 1)
        local sd = Vector(d.X, d.Y)   -- Isaac's screen keeps world directions
        local function grown(t, base)
            local gm = rk(t.growMax, rank)
            if not gm or not o.charge then return base, gm end
            return base + (gm - base) * math.max(0, math.min(1, o.charge)), gm
        end
        local onT = o.target
        local toT = d   -- caster -> target
        if onT and (onT - pos):Length() > 0.01 then toT = (onT - pos):Normalized() end
        local function clamped(lim) return lim and lim < 5000 and pos + d * math.min(dist, lu(lim)) or aim end
        -- a League locator as a world position: its base (see mod/targeters.lua), moved off along the aim turned by ang.
        -- src: the ball, shadow or drag start this copy is for
        local function spot(bp, off, ang, src, lim)
            local b = pos
            if bp == 1 then b = src or pos
            elseif bp == 2 then b = onT or aim
            elseif bp == 3 or bp == 7 then b = lim and clamped(lim) or aim
            elseif bp == 5 then b = src or clamped(o.range)
            elseif bp == 4 then b = o.wall and o.wall[2] or aim end
            if off then b = b + (ang and toT:Rotated(math.deg(ang)) or toT) * lu(off) end
            return b
        end
        -- a line's or cone's start (world), direction and the distance to its end point
        local function ends(t, src)
            local lim = t.start == 3 and o.range or nil   -- starting at the cursor: no further than the spell reaches
            local from = spot(t.start or 0, t.startOff, t.startAng, src, lim)
            if t.start == 3 and t.endAt == 4 and o.wall then from = o.wall[1] end
            local v = spot(t.endAt or 3, t.endOff, t.endAng, src, lim) - from
            local len = v:Length()
            return from, len > 0.01 and v / len or toT, len
        end
        local hasLine, drawn = false, false
        for _, t in ipairs(list) do if t.t == "line" or t.t == "cone" then hasLine = true end end
        local function part(t, src)
            if onT == false and (t.center == 2 or t.start == 2) then   -- waits for a target
            elseif o.wall == false and t.endAt == 4 then   -- waits for a wall
            elseif t.t == "line" then
                local w = rk(t.w, rank) or o.width or 60
                local base = rk(t.range, rank) or o.range
                local from, dir, far = ends(t, src)
                local s = Isaac.WorldToScreen(from)
                if t.base == "blank" and t.arrow and t.start == 3 then
                    -- only the tip shows (Fiddlesticks E's scythe): on its end point, where the cast lands
                    local e = Isaac.WorldToScreen(from + dir * far)
                    quad(t.tip, e.X, e.Y, dir.X, dir.Y, lu(2 * w) * k, lu(t.arrow) * k, a)
                    drawn = true
                elseif base and base < 5000 then
                    local len, gm = grown(t, base)
                    if t.stops then len = math.min(len, math.max(rk(t.minRange, rank) or 0, far / LU)) end
                    local W = lu(2 * w) * k
                    if gm and t.baseMax then arrow(t.baseMax, t.tipMax or t.baseMax, s, dir, lu(gm) * k, W, a) end
                    arrow(t.base or "locallinemissilebase", t.tip or "locallinemissiletarget", s, dir, lu(len) * k, W, a)
                    drawn = true
                end
            elseif t.t == "range" and not o.noRange and not (t.hideWithLine and hasLine) then
                local base = rk(t.range, rank) or o.range
                if base and base < 5000 then
                    local r, gm = grown(t, base)
                    if gm and t.texMax then ring(t.texMax, p, lu(gm) * k, a) end
                    local c = Isaac.WorldToScreen(spot(t.center, t.centerOff, t.centerAng, src, o.range))
                    ring(t.tex or "circularrangeindicatorul", c, lu(r) * k, a * 0.8, t.face and sd)
                    drawn = true
                end
            elseif t.t == "aoe" then
                local r = rk(t.r, rank) or o.radius
                if r then
                    local c = o.center
                    if not c then
                        local lim = rk(t.maxRange, rank)
                        if t.con and lim then   -- held within lim of another spot (Aurora R: from the landing's middle)
                            local mid = spot(t.con, t.conOff, t.conAng, src)
                            local v = spot(t.center, t.centerOff, t.centerAng, src, o.range) - mid
                            c = v:Length() > lu(lim) and mid + v:Normalized() * lu(lim) or mid + v
                        elseif t.con == 3 then c = clamped(o.range)   -- held to the cursor (Rammus R's landing)
                        else
                            c = spot(t.center or 3, t.centerOff, t.centerAng, src, lim or o.range)
                            -- pushed past the cursor (Anivia Q's far end): still within the range
                            if t.centerOff and t.center == 3 and lim and (c - pos):Length() > lu(lim) then c = pos + d * lu(lim) end
                        end
                    end
                    ring(t.tex or "aoe", Isaac.WorldToScreen(c), lu(r) * k, a, t.face and sd)
                    drawn = true
                end
            elseif t.t == "cone" then
                local range = rk(t.range, rank) or o.range
                -- League's coneAngleDegrees is from the middle to an edge (Cassiopeia R: 40 for an 80 degree cone); the
                -- kits' sp.angle is the whole cone
                local half = rk(t.angle, rank) or (o.angle or 50) / 2
                if range then
                    local L = lu(range) * k
                    local W = 2 * L * math.sin(math.rad(math.min(half, 89.5)))
                    local from, dir = ends(t, src)
                    local s = Isaac.WorldToScreen(from)
                    quad(t.tex or "conicrangeindicator", s.X + dir.X * L / 2, s.Y + dir.Y * L / 2, dir.X, dir.Y, math.max(W, L * 0.2), L, a)
                    drawn = true
                end
            elseif t.t == "arc" and t.tex and o.bow then
                -- the picture is half a ring bulging right, from the bottom (him) to the top (the cursor), its path
                -- `thick` of the width in from that side; its width follows the blades' real bow
                local e = clamped(o.range)
                local L = (e - pos):Length() * k
                local inset = 1 - (t.thick or 0)
                local W = L * o.bow / inset
                local m = Isaac.WorldToScreen((pos + e) * 0.5)
                quad(t.tex, m.X - sd.Y * W / 2, m.Y + sd.X * W / 2, sd.X, sd.Y, W, L / inset, a)
                drawn = true
            elseif t.t == "spline" then
                local n = 14
                local pts = S.T.spline(pos, clamped(o.range), t.off, t.m0, t.m1, n)
                for i = 1, n do
                    local p0, p1 = Isaac.WorldToScreen(pts[i]), Isaac.WorldToScreen(pts[i + 1])
                    local v = p1 - p0
                    local len = v:Length()
                    if len > 0.01 then
                        quad(t.tex, (p0.X + p1.X) / 2, (p0.Y + p1.Y) / 2, v.X / len, v.Y / len, lu(rk(t.w, rank)) * k, len, a, 0, 1 - i / n, 1, 1 - (i - 1) / n)
                    end
                end
                drawn = true
            elseif t.t == "multi" then
                local r = rk(t.r, rank) or o.radius
                local arm = clamped(rk(t.maxRange, rank) or o.range) - pos
                for i = 1, r and t.n or 0 do
                    local turn = math.deg((i - (t.n + 1) / 2) * t.step)
                    ring(i == 1 and t.left or i == t.n and t.right or t.tex, Isaac.WorldToScreen(pos + arm:Rotated(turn)), lu(r) * k, a, sd:Rotated(turn))
                    drawn = true
                end
            elseif t.t == "wall" then
                local len, thick = rk(t.len, rank), rk(t.thick, rank)
                if len and thick then
                    local c = o.center or spot(t.center or 3, t.centerOff, t.centerAng, src, o.range)
                    local s = Isaac.WorldToScreen(c)
                    quad(t.tex or "locallinemissilebase", s.X, s.Y, sd.X, sd.Y, lu(len) * k, lu(thick) * k, a)
                    drawn = true
                end
            end
        end
        for _, t in ipairs(list) do
            if o.from and (t.start == 1 or t.start == 5 or t.center == 1 or t.center == 5) then
                for _, src in ipairs(o.from) do part(t, src) end
            else part(t) end
        end
        return drawn
    end
end


local function groundQ(stage, pos, dir, col)
    local p, k = Isaac.WorldToScreen(pos), screenScale(pos)
    local sh = K.Q.shapes[stage]
    if sh.kind == "rect" then
        -- the texture is a little wider than the hitbox: q1 is a 1:2 image, q2 a square one
        local w = stage == 1 and sh.len / 2 or sh.len
        native.ground("q" .. stage, p.X, p.Y, dir.X, dir.Y, lu(sh.len) * k, lu(w) * k, col[1], col[2], col[3], col[4])
    else
        local c = Isaac.WorldToScreen(pos + dir * lu(sh.dist))
        native.ground("q3", c.X, c.Y, 0, 1, lu(sh.radius) * k * 1.05, 0, col[1], col[2], col[3], col[4])
    end
end

local function drawMarkers()
    -- move click: League's green arrows (Cursor_Moveto, 0.4 s), sized in League units at the champion's scale so
    -- they keep League's size next to him. League has no marker for an attack click (Global.wad has only this one):
    -- clicking an enemy shows nothing extra.
    if S.clickPos and S.clickFrame then
        local age = (game:GetFrameCount() - S.clickFrame) / FPS
        if age >= 0 and age < 0.4 then
            local c = Isaac.WorldToScreen(S.clickPos)
            native.marker(c.X, c.Y, age, 1, 1, 1, lu(1) * C.modelScale * screenScale(S.clickPos))
        end
    end
end

local function drawIndicators(player)
    local pos, aim = player.Position, mouseWorld()
    local p, k = Isaac.WorldToScreen(pos), screenScale(pos)
    local dir = dirTo(pos, aim)
    local col = AIM_COLOR
    if kit().indicators then
        kit().indicators(player, pos, aim, dir, p, k, col, CAST_COLOR)
    elseif S.aiming == "Q" and A.Q.cd == 0 then
        groundQ(A.Q.stage, pos, dir, col)
    elseif S.aiming == "W" and A.W.cd == 0 and TGT.draw("aatrox", "AatroxW", pos, aim, { rank = A.rank.W, range = K.W.range }) then
    elseif S.aiming == "E" and A.E.cd == 0 and TGT.draw("aatrox", "AatroxE", pos, aim, { rank = A.rank.E, range = K.E.range }) then
    elseif S.aiming == "W" and A.W.cd == 0 then
        native.ground("line", p.X, p.Y, dir.X, dir.Y, lu(K.W.range) * k, 2 * lu(K.W.width) * k, col[1], col[2], col[3], col[4])
    elseif S.aiming == "E" and A.E.cd == 0 then
        local dist = math.max(lu(K.E.minRange), math.min(lu(K.E.range), (aim - pos):Length()))
        native.ground("arrow", p.X, p.Y, dir.X, dir.Y, dist * k, 4 * k, col[1], col[2], col[3], col[4])
    end
    -- League: holding C (and arming an attack-move) shows the attack range
    if Input.IsButtonPressed(Keyboard.KEY_C, player.ControllerIndex) or S.attackMoveArmed then
        local r = autoReach(player, { Size = 0 })
        native.ground("circle", p.X, p.Y, 0, 1, r * k, 2, 0.55, 0.85, 1.0, 0.7)
    end
    placeVfx()
    if hasVfx() then   -- League's own effects draw the rest (Q telegraph, W chain and zone, R shockwave)
        drawMarkers()
        return
    end
    if A.Q.windup > 0 and A.Q.dir then groundQ(A.Q.stage, pos, A.Q.dir, CAST_COLOR) end
    -- W: League's chain from his hand to the flying blade, then the tether zone and chain to whoever it caught
    local W = A.W
    local function chain(from, to, width)
        local d = to - from
        local len = d:Length()
        if len < 2 then return end
        local mid = Isaac.WorldToScreen(from + d * 0.5)
        native.fx("fx_w_chain_beam", mid.X, mid.Y, d.X, d.Y, lu(width) * k, len * k, 1, 1, 1, 1, 0, 1, 0, 0, 1, len / lu(180))
    end
    if W.missile and W.missile.delay == 0 then
        chain(pos, W.missile.pos, 70)
        local m = Isaac.WorldToScreen(W.missile.pos)
        native.fx("fx_w_mis_core", m.X, m.Y, 0, -1, lu(150) * k, lu(150) * k, 1, 1, 1, 1, 1, 1)
    end
    if W.tethered and validTarget(W.tethered.e) then
        local a = Isaac.WorldToScreen(W.tethered.anchor)
        local left = W.tethered.left / frames(K.W.tether)
        native.fx("fx_w_circle_break", a.X, a.Y, 0, -1, lu(K.W.tetherRadius * 2) * k, lu(K.W.tetherRadius * 2) * k,
            0.55 + 0.3 * (1 - left), 0.75, 0.1, 0.06, 0, 0)
        chain(W.tethered.anchor, W.tethered.e.Position, 60)
    end
    -- ability effects
    for _, f in ipairs(FXL) do
        if f.delay <= 0 then
            local t = f.age / f.life
            local at_ = (f.follow and f.follow:Exists()) and f.follow.Position or f.pos
            local sp, kk = Isaac.WorldToScreen(at_), screenScale(at_)
            local grow = 1 + f.grow * t
            local a = f.a * (1 - t) ^ 1.4
            if f.fadeIn > 0 and t < f.fadeIn then a = f.a * t / f.fadeIn end
            local u0, v0, u1, v1 = 0, 0, 1, 1
            if f.sheet then
                local n = f.sheet[1] * f.sheet[2]
                local i = math.min(n - 1, math.floor(t * n))
                u0, v0 = (i % f.sheet[1]) / f.sheet[1], math.floor(i / f.sheet[1]) / f.sheet[2]
                u1, v1 = u0 + 1 / f.sheet[1], v0 + 1 / f.sheet[2]
            end
            native.fx(f.tex, sp.X, sp.Y, f.dir.X, f.dir.Y, lu(f.w) * kk * grow, lu(f.h) * kk * grow, a,
                f.col[1], f.col[2], f.col[3], f.add, f.layer, u0, v0, u1, v1)
        end
    end
    -- R: the fear radius while it's being cast
    if A.R.cast > 0 then
        native.ground("circle", p.X, p.Y, 0, 1, lu(K.R.fearRadius) * k, 2, 1.0, 0.2, 0.15, 0.7)
    end
    drawMarkers()
end

local function cdSec(frames, k) return frames / FPS / LI.haste(k) end   -- ability haste: cooldowns tick faster

-- minimap: the floor's rooms you know about, sent as grid cells (13 wide), refreshed twice a second
local mini = { frame = -99, rooms = {} }
local function collectRooms()
    local level = game:GetLevel()
    local cur = level:GetCurrentRoomDesc()
    local curIdx = cur and cur.SafeGridIndex or -1
    local out = {}
    local rooms = level:GetRooms()
    for i = 0, rooms.Size - 1 do
        local d = rooms:Get(i)
        if d and d.GridIndex >= 0 then
            local ok, shape, rtype = pcall(function() return d.Data.Shape, d.Data.Type end)
            if not ok then shape, rtype = 1, 1 end
            local visited, seen = d.VisitedCount > 0, d.DisplayFlags ~= 0
            if visited or seen or d.SafeGridIndex == curIdx then
                local flags = (visited and 1 or 0) | (d.SafeGridIndex == curIdx and 2 or 0) | (d.Clear and 8 or 0)
                out[#out + 1] = { d.GridIndex % 13, math.floor(d.GridIndex / 13), shape, flags, rtype }
            end
        end
    end
    return out
end

-- the mana a key's cast costs now (0: free or no resource), for the HUD's not-enough-mana tint
function S.abilityCost(k)
    local kd = kit()
    if kd.cost then return kd.cost(k) or 0 end
    local sp = kd.def and kd.def[k]
    if sp and kd.def.mana and A.K then return S.T.costOf(sp, math.max(1, A.rank[k])) or 0 end
    return 0
end

-- the champion's resource (mana, max), or 0, 0 for one without a resource (Aatrox). Drives the HUD's resource bar
-- (native.hud args 8-9) and the strip under the overhead health bar (native.unitbar arg 10).
champMana = function()
    local k = kit()
    if k.mana then return k.mana() end
    return 0, 0
end

-- Isaac has no base to recall to, so a cleared room stands in for it (Ryan's rule): while the room is clear, mana
-- fills back up at the fountain's pace, 2.1% of max mana every 0.25 s (about 12 s from empty). League's own regen
-- still runs during fights.
do
    local FOUNTAIN = 0.021 * 4 / 30   -- fraction of max mana per update (30 per second)
    addCallback(ModCallbacks.MC_POST_UPDATE, function()
        if not game:GetRoom():IsClear() then return end
        local k = kit()
        if k.refill then k.refill(FOUNTAIN) end
    end, "fountainMana")
end

local function drawHud(player)
    local xpFrac = A.level >= 18 and 1 or A.xp / xpToNext(A.level)
    native.hud(A.level, H.hp, maxHp(player), H.shield + LI.magicShield(), xpFrac, skillPoints(), kit().grey and kit().grey() or 0,
        champMana())
    local function flags(k, extra)
        local f = extra or 0
        if A.rank[k] == 0 and not (KITS[CHAMP] and KITS[CHAMP].def and KITS[CHAMP].def.ranks and (KITS[CHAMP].def.ranks.free or {})[k]) then f = f | 2 end
        if canRankUp(k) then f = f | 4 end
        if A.rank[k] > 0 and S.abilityCost(k) > champMana() then f = f | 8 end   -- 8: not enough mana (League's blue icon)
        return f
    end
    if kit().slots then kit().slots(player, native.slot, cdSec, flags) else
    native.slot(0, "icon_passive", cdSec(A.P.cd), lerpLevel(K.P.cdFrom, K.P.cdTo), passiveReady() and 1 or 0, "", 0, 0)
    local qIcon = A.Q.stage == 1 and "icon_q" or ("icon_q" .. A.Q.stage)
    native.slot(1, qIcon, cdSec(A.Q.cd, "Q"), at(K.Q.cd, A.rank.Q), flags("Q", A.Q.window > 0 and 1 or 0), "", A.rank.Q, 5)
    native.slot(2, "icon_w", cdSec(A.W.cd, "W"), at(K.W.cd, A.rank.W), flags("W"), "", A.rank.W, 5)
    native.slot(3, "icon_e", cdSec(A.E.cd, "E"), at(K.E.cd, A.rank.E), flags("E"), "", A.rank.E, 5)
    native.slot(4, "icon_r", A.R.active > 0 and 0 or cdSec(A.R.cd, "R"), at(K.R.cd, rankR()),
        flags("R", A.R.active > 0 and 1 or 0), A.R.active > 0 and string.format("%.1f", A.R.active / FPS) or "", A.rank.R, 3)
    end
    native.slot(5, "isaac_bomb", 0, 1, 0, tostring(player:GetNumBombs()), 0, 0)
    local card, pill = player:GetCard(0), player:GetPill(0)
    local icon = (card and card > 0) and "isaac_card" or ((pill and pill > 0) and "isaac_pill" or "")
    native.slot(6, icon, 0, 1, 0, "", 0, 0)
    for i, tt in pairs(tooltips(player)) do native.tooltip(i, tt[1], tt[2]) end
    local frame = game:GetFrameCount()
    if frame - mini.frame >= 15 or frame < mini.frame then mini.frame, mini.rooms = frame, collectRooms() end
    for _, r in ipairs(mini.rooms) do native.room(r[1], r[2], r[3], r[4], r[5]) end
    native.cursor(enemyAt(mouseWorld()) and 1 or 0)
end

----------------------------------------------------------------------------------------------------
-- Render: cursor and debug text (placeholder until the HUD milestone)
----------------------------------------------------------------------------------------------------
local lastAatroxState = nil
----------------------------------------------------------------------------------------------------
-- League health bars over enemies, with the chunk just lost shown light and draining (League's damage
-- indicator), and floating damage numbers. Bosses and champion enemies get the big bar with level and ticks.
----------------------------------------------------------------------------------------------------
local BARS = {}   -- GetPtrHash -> { trail = shown lost fraction, last = last hp fraction, hold = frame it starts draining }
-- League puts the bar at the champion's C_Buffbone_Glb_Overhead_Loc: 283 units up x skinScale 1.09, seen from
-- the 56 degree camera (x cos 56) = ~175 units of screen height at gameplay scale before the model's own scale
local K_HEAD_HEIGHT = 175
local SELF_BAR = { trail = 1, last = 1, hold = 0 }
local function drainTrail(b, frac, now)   -- League's lost chunk: holds ~0.25 s, then drains toward the health
    if frac < b.last then b.hold = now + 15 end
    if frac > b.trail then b.trail = frac end
    if now >= b.hold then b.trail = math.max(frac, b.trail - 0.025) end
    b.last = frac
end
-- Isaac's boss bar (gfx/league_bossbar.anm2: the full bar over the empty one, cut at the boss's health)
local drawIsaacBossBar   -- (one local: main.lua is at Lua's 200-local limit)
do
local BOSS_SPRITE = nil
function drawIsaacBossBar()
    local hp, maxhp = 0, 0
    for _, e in ipairs(Isaac.GetRoomEntities()) do
        if e:IsBoss() and e:IsEnemy() and not e:IsDead() and e.MaxHitPoints > 0
                and not e:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
            hp, maxhp = hp + math.max(0, e.HitPoints), maxhp + e.MaxHitPoints
        end
    end
    if maxhp <= 0 then return end
    if not BOSS_SPRITE then
        BOSS_SPRITE = { full = Sprite(), empty = Sprite() }
        BOSS_SPRITE.full:Load("gfx/league_bossbar.anm2", true); BOSS_SPRITE.full:Play("Full", true)
        BOSS_SPRITE.empty:Load("gfx/league_bossbar.anm2", true); BOSS_SPRITE.empty:Play("Empty", true)
    end
    -- screen width in points (Afterbirth+ has no call for it): the room's top-left corner on screen, mirrored
    local ok, sw = pcall(function()
        local room = game:GetRoom()
        local o = room:WorldToScreenPosition(Vector(0, 0)) - room:GetRenderScrollOffset() - game.ScreenShakeOffset
        return (o.X + 60 * 26 / 40) * 2 + 13 * 26
    end)
    if not ok then sw = 480 end
    local pos = Vector(sw / 2, 18)
    -- the red fill runs from x 20 to x 130 of the 150-point picture; cut the full bar's right side at the health
    local frac = math.max(0, math.min(1, hp / maxhp))
    local cut = math.floor((130 - 20) * (1 - frac) + 0.5) + (150 - 130)
    BOSS_SPRITE.empty:Render(pos, Vector(0, 0), Vector(0, 0))
    BOSS_SPRITE.full:Render(pos, Vector(0, 0), Vector(cut, 0))
end
end
local function drawUnitBars(player)
    if not native.unitbar then return end
    local now = Isaac.GetFrameCount()   -- 60 per second
    local seen = {}
    -- your own champion's bar over his head, green with the level, like League (where a hit shows as the light
    -- chunk draining off it rather than as a blink)
    if player and not H.dead then
        local mx = maxHp(player)
        local total = math.max(mx, H.hp + H.shield)
        local frac = total > 0 and H.hp / total or 0
        drainTrail(SELF_BAR, (H.hp + H.shield) / math.max(1, total), now)
        local k = screenScale(player.Position)
        local p = Isaac.WorldToScreen(player.Position)
        local above = (lu(K_HEAD_HEIGHT) * VFX_MODEL.scale + 20) * k   -- League floats the bar clear of the head
        native.unitbar(p.X, p.Y - above, 34, frac, SELF_BAR.trail, 2, charLevel(), total, (H.shield + LI.magicShield()) / math.max(1, total),
            (function() local m, mx = champMana(); return mx > 0 and m / mx or -1 end)())
    end
    -- Bosses get Isaac's own boss bar (Ryan, 2026-12-18), moved to the top of the screen because Isaac draws it at
    -- the bottom, under the League HUD; the League bar over their heads stays. Every boss counts, vulnerable or not:
    -- Monstro's leap and other bosses' jumps and burrows make them briefly invulnerable, and the bar used to vanish
    -- then and come back full, draining down to his health.
    drawIsaacBossBar()
    local hpUnit = DMG_PER_LEAGUE * C.damageScale   -- Isaac HP per League HP, so the ticks match the numbers
    for _, e in ipairs(Isaac.GetRoomEntities()) do
        if e:IsVulnerableEnemy() and e:IsActiveEnemy(false) and not e:IsDead() and e.MaxHitPoints > 0
                and e.Visible and not e:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
            local h = GetPtrHash(e)
            seen[h] = true
            local frac = math.max(0, math.min(1, e.HitPoints / e.MaxHitPoints))
            local b = BARS[h]
            if not b then b = { trail = frac, last = frac, hold = now }; BARS[h] = b end
            drainTrail(b, frac, now)
            local big = e:IsBoss() or (e:ToNPC() and e:ToNPC():IsChampion())
            local p = Isaac.WorldToScreen(e.Position + e.PositionOffset)
            local k = screenScale(e.Position)
            local width = big and 34 or math.max(14, math.min(26, e.Size * 1.3))
            local above = (e.Size * 1.6 + 16) * k
            native.unitbar(p.X, p.Y - above, width, frac, b.trail, big and 1 or 0,
                big and math.max(1, math.min(18, charLevel() + (e:IsBoss() and 1 or 0))) or 0, e.MaxHitPoints / hpUnit)
        end
    end
    for h in pairs(BARS) do if not seen[h] then BARS[h] = nil end end
    -- damage numbers: pop, rise and fade over ~0.9 s
    for i = #DMGTXT, 1, -1 do
        local d = DMGTXT[i]
        local age = (now - d.t0) / 60
        if age > 0.9 then table.remove(DMGTXT, i)
        else
            local p = Isaac.WorldToScreen(d.pos)
            local pop = 1.35 - 0.35 * math.min(1, age / 0.12)
            local a = age < 0.5 and 1 or 1 - (age - 0.5) / 0.4
            native.text(p.X, p.Y - 26 - age * 22, tostring(d.amount), 9 * pop, d.col[1], d.col[2], d.col[3], a)
        end
    end
end

----------------------------------------------------------------------------------------------------
-- League items. Numbers from Global.wad.client's items bin (CommunityDragon's items.cdtb.bin) and the
-- Summoner's Rift lists in map11.bin; icons and the inventory frame from scripts/export_items.py.
--   * Gold: League's 500 starting gold (map11 ai_StartingGold), kill gold from the minion bins (melee 20, caster 14,
--     siege 49 for Isaac's champion enemies) and League's champion kill (300) for bosses. While a room's fight lasts
--     you earn League's passive income (10.2 gold per 5 s, ai_AmbientGoldAmount/Interval), paid out when it's clear.
--   * League's shop window: click the gold counter (or press P). Left-click an item for its details and recipe,
--     right-click it or press Buy to buy. Like League's fountain rule, buying works only while the room is clear.
--     Components you own are used up toward a recipe and its price drops by their cost, as in League.
--   * Six slots, keys 1-6 use actives (potion, Tiamat/Ravenous Hydra, Youmuu's), right-click a slot to sell it
--     (League's 70%; potions 40%).
-- Mapping to Isaac: League armor reduces contact and tear damage, magic resist reduces lasers, fire and explosions.
-- What the items' passives and actives do: mod/league_effects.lua, loaded at the end of this block.
----------------------------------------------------------------------------------------------------
LI = {}
do
    local L = { gold = 0, inv = {}, rooms = {}, texts = {}, fightGold = 0, levelKey = nil }
    LI.state = L
    -- stats: ad, hp, as (bonus attack speed), crit, critDmg, ah (ability haste), ms (flat), msPct, ls (life steal),
    -- armor, mr, leth, regen (base health regen %). tier: basic / epic / boots / legendary / consumable
    local ITEMS = {
        [1036] = { name = "Long Sword", cost = 350, tier = "basic", stats = { ad = 10 } },
        [1037] = { name = "Pickaxe", cost = 875, tier = "basic", stats = { ad = 25 } },
        [1038] = { name = "B. F. Sword", cost = 1300, tier = "basic", stats = { ad = 40 } },
        [1042] = { name = "Dagger", cost = 250, tier = "basic", stats = { as = 0.10 } },
        [1018] = { name = "Cloak of Agility", cost = 600, tier = "basic", stats = { crit = 0.15 } },
        [1028] = { name = "Ruby Crystal", cost = 400, tier = "basic", stats = { hp = 150 } },
        [1029] = { name = "Cloth Armor", cost = 300, tier = "basic", stats = { armor = 15 } },
        [1033] = { name = "Null-Magic Mantle", cost = 400, tier = "basic", stats = { mr = 20 } },
        [1006] = { name = "Rejuvenation Bead", cost = 300, tier = "basic", stats = { regen = 1.0 } },
        [2022] = { name = "Glowing Mote", cost = 250, tier = "basic", stats = { ah = 5 } },
        [1001] = { name = "Boots", cost = 300, tier = "basic", stats = { ms = 25 } },
        [2003] = { name = "Health Potion", cost = 50, tier = "consumable", stats = {}, stack = 5, sell = 0.4, cd = 1,
                   active = "potion", text = "Active - Consume (1 s): restores 4 health every 0.5 seconds for 15 seconds, 120 in all. Another potion waits for the first to finish. Can't be drunk at full health." },
        [1043] = { name = "Recurve Bow", cost = 700, tier = "epic", from = { 1042 }, stats = { as = 0.15 },
                   text = "League's tooltip text (taken out of the history)" },
        [1011] = { name = "Giant's Belt", cost = 900, tier = "epic", from = { 1028 }, stats = { hp = 350 } },
        [1031] = { name = "Chain Vest", cost = 800, tier = "epic", from = { 1029 }, stats = { armor = 40 } },
        [1057] = { name = "Negatron Cloak", cost = 850, tier = "epic", from = { 1033 }, stats = { mr = 45 } },
        [1053] = { name = "Vampiric Scepter", cost = 900, tier = "epic", from = { 1036 }, stats = { ad = 15, ls = 0.07 } },
        [3133] = { name = "Caulfield's Warhammer", cost = 1050, tier = "epic", from = { 1036, 2022, 1036 }, stats = { ad = 20, ah = 10 } },
        [3134] = { name = "Serrated Dirk", cost = 1000, tier = "epic", from = { 1036, 1036 }, stats = { ad = 20, leth = 10 } },
        [3044] = { name = "Phage", cost = 1100, tier = "epic", from = { 1028, 1036 }, stats = { ad = 15, hp = 200 },
                   text = "League's tooltip text (taken out of the history)" },
        [3057] = { name = "Sheen", cost = 900, tier = "epic", from = { 2022 }, stats = { ah = 10 },
                   text = "League's tooltip text (taken out of the history)" },
        [3067] = { name = "Kindlegem", cost = 800, tier = "epic", from = { 1028, 2022 }, stats = { hp = 200, ah = 10 } },
        [3086] = { name = "Zeal", cost = 1200, tier = "epic", from = { 1018, 1042 }, stats = { as = 0.15, crit = 0.15, msPct = 0.04 } },
        [3051] = { name = "Hearthbound Axe", cost = 1200, tier = "epic", from = { 1036, 1042, 1036 }, stats = { ad = 20, as = 0.20 } },
        [3077] = { name = "Tiamat", cost = 1200, tier = "epic", from = { 1036, 1036 }, stats = { ad = 25 }, active = "crescent",
                   crescent = 0.75, cd = 10,
                   text = "League's tooltip text (taken out of the history)" },
        [6690] = { name = "Rectrix", cost = 775, tier = "epic", from = { 1036 }, stats = { ad = 15, msPct = 0.04 } },
        [3066] = { name = "Winged Moonplate", cost = 800, tier = "epic", from = { 1028 }, stats = { hp = 200, msPct = 0.04 } },
        [3801] = { name = "Crystalline Bracer", cost = 800, tier = "epic", from = { 1028, 1006 }, stats = { hp = 200, regen = 1.0 } },
        [2021] = { name = "Tunneler", cost = 1150, tier = "epic", from = { 1036, 1028 }, stats = { ad = 15, hp = 250 } },
        [2019] = { name = "Steel Sigil", cost = 1100, tier = "epic", from = { 1029, 1036, 1029 }, stats = { ad = 15, armor = 30 } },
        [3006] = { name = "Berserker's Greaves", cost = 1100, tier = "boots", from = { 1001, 1042, 1042 }, stats = { as = 0.30, ms = 45 } },
        [3047] = { name = "Plated Steelcaps", cost = 1200, tier = "boots", from = { 1001, 1029 }, stats = { armor = 25, ms = 45 },
                   text = "Plating: reduces damage from attacks by 10%." },
        [3111] = { name = "Mercury's Treads", cost = 1250, tier = "boots", from = { 1001, 1033 }, stats = { mr = 20, ms = 45 },
                   text = "30% tenacity (nothing in Isaac stuns you)." },
        [3158] = { name = "Ionian Boots of Lucidity", cost = 900, tier = "boots", from = { 1001, 2022 }, stats = { ah = 10, ms = 45 } },
        [3031] = { name = "Infinity Edge", cost = 3500, tier = "legendary", from = { 1038, 1037, 1018 },
                   stats = { ad = 75, crit = 0.25, critDmg = 0.30 } },
        [3072] = { name = "Bloodthirster", cost = 3400, tier = "legendary", from = { 1038, 1037, 1053 }, stats = { ad = 80, ls = 0.15 },
                   text = "Ichorshield: healing from life steal past full health becomes a shield (up to 165, +15 per level from 9)." },
        [3074] = { name = "Ravenous Hydra", cost = 3300, tier = "legendary", from = { 3077, 1053, 3133 },
                   stats = { ad = 65, ah = 15, ls = 0.12 }, active = "crescent", crescent = 0.80, cd = 10, vamp = true,
                   text = "League's tooltip text (taken out of the history)" },
        [3071] = { name = "Black Cleaver", cost = 3000, tier = "legendary", from = { 3044, 3067, 1037 }, stats = { ad = 45, hp = 400, ah = 20 },
                   text = "League's tooltip text (taken out of the history)" },
        [3078] = { name = "Trinity Force", cost = 3333, tier = "legendary", from = { 3057, 3044, 3051 },
                   stats = { ad = 36, hp = 333, as = 0.30, ah = 15 },
                   text = "League's tooltip text (taken out of the history)" },
        [3153] = { name = "Blade of the Ruined King", cost = 3200, tier = "legendary", from = { 1053, 1043, 1037 },
                   stats = { ad = 40, as = 0.25, ls = 0.10 },
                   text = "League's tooltip text (taken out of the history)" },
        [6672] = { name = "Kraken Slayer", cost = 3000, tier = "legendary", from = { 6690, 3051, 1043 },
                   stats = { ad = 45, as = 0.40, msPct = 0.04 },
                   text = "League's tooltip text (taken out of the history)" },
        [3142] = { name = "Youmuu's Ghostblade", cost = 2800, tier = "legendary", from = { 3134, 6690, 1036 },
                   stats = { ad = 55, leth = 18, msPct = 0.04 }, active = "wraith", cd = 45,
                   text = "Haunt: 20 move speed out of combat.\nActive - Wraith Step (45 s): 20% move speed (ranged 15%) for 6 seconds." },
        [3053] = { name = "Sterak's Gage", cost = 3200, tier = "legendary", from = { 1037, 2021, 1028 }, stats = { hp = 400 },
                   text = "The Claws that Catch: gain 50% base AD as bonus AD.\nLifeline (90 s): taking damage that drops you below 30% health grants a shield of 60% bonus health that decays over 4.5 seconds." },
        [6333] = { name = "Death's Dance", cost = 3300, tier = "legendary", from = { 2019, 1037, 3133 }, stats = { ad = 60, armor = 50, ah = 15 },
                   text = "League's tooltip text (taken out of the history)" },
        [3046] = { name = "Phantom Dancer", cost = 2650, tier = "legendary", from = { 1042, 3086, 1042 },
                   stats = { as = 0.65, crit = 0.25, msPct = 0.10 } },
        [3091] = { name = "Wit's End", cost = 2800, tier = "legendary", from = { 1043, 1057, 1043 }, stats = { as = 0.50, mr = 45 },
                   text = "Fray: attacks deal 45 bonus magic damage on-hit." },
        [3742] = { name = "Dead Man's Plate", cost = 2900, tier = "legendary", from = { 3066, 1028, 1031 },
                   stats = { hp = 350, armor = 55, msPct = 0.04 },
                   text = "Shipwrecker: moving builds up to 20 move speed over 4 seconds; your next attack spends it for up to 100% base AD + 40 bonus physical damage." },
        [3083] = { name = "Warmog's Armor", cost = 3100, tier = "legendary", from = { 1011, 1011, 3801 }, stats = { hp = 1000, regen = 1.0 },
                   text = "Warmog's Vitality: +12% of your item health.\nWarmog's Heart: with 2000 bonus health and no damage taken for 8 seconds, restore 3% max health per second." },
    }
    -- Every other item in League's Summoner's Rift shop (map11.bin lists: the main store, Doran's items, Cull, Dark Seal,
    -- Mejai's, World Atlas), generated by scripts/gen_shop_items.py from Global.wad.client's items bin. Their stats work;
    -- their passives, actives and texts are in mod/league_effects.lua.
    L.EXTRA = {
        [1001] = { name = "Boots", cost = 300, tier = "boots", stats = { ms = 25 } },
        [1004] = { name = "Faerie Charm", cost = 200, tier = "basic", stats = { manaRegen = 0.5 } },
        [1006] = { name = "Rejuvenation Bead", cost = 300, tier = "basic", stats = { regen = 1 }, sell = 0.4 },
        [1011] = { name = "Giant's Belt", cost = 900, tier = "epic", stats = { hp = 350 }, from = { 1028 } },
        [1018] = { name = "Cloak of Agility", cost = 600, tier = "basic", stats = { crit = 0.15 } },
        [1026] = { name = "Blasting Wand", cost = 850, tier = "basic", stats = { ap = 45 } },
        [1027] = { name = "Sapphire Crystal", cost = 300, tier = "basic", stats = { mana = 300 } },
        [1028] = { name = "Ruby Crystal", cost = 400, tier = "basic", stats = { hp = 150 } },
        [1029] = { name = "Cloth Armor", cost = 300, tier = "basic", stats = { armor = 15 } },
        [1031] = { name = "Chain Vest", cost = 800, tier = "epic", stats = { armor = 40 }, from = { 1029 } },
        [1033] = { name = "Null-Magic Mantle", cost = 400, tier = "basic", stats = { mr = 20 } },
        [1036] = { name = "Long Sword", cost = 350, tier = "basic", stats = { ad = 10 } },
        [1037] = { name = "Pickaxe", cost = 875, tier = "basic", stats = { ad = 25 } },
        [1038] = { name = "B. F. Sword", cost = 1300, tier = "basic", stats = { ad = 40 } },
        [1042] = { name = "Dagger", cost = 250, tier = "basic", stats = { as = 0.1 } },
        [1043] = { name = "Recurve Bow", cost = 700, tier = "epic", stats = { as = 0.15 }, from = { 1042 }, text = "League's tooltip text (taken out of the history)" },
        [1052] = { name = "Amplifying Tome", cost = 400, tier = "basic", stats = { ap = 20 } },
        [1053] = { name = "Vampiric Scepter", cost = 900, tier = "epic", stats = { ad = 15, ls = 0.07 }, from = { 1036 } },
        [1054] = { name = "Doran's Shield", cost = 450, tier = "starter", stats = { hp = 110, hpRegenFlat = 0.8 }, text = "League's tooltip text (taken out of the history)", sell = 0.4 },
        [1055] = { name = "Doran's Blade", cost = 450, tier = "starter", stats = { ad = 10, hp = 80, ls = 0.025 }, sell = 0.4 },
        [1056] = { name = "Doran's Ring", cost = 400, tier = "starter", stats = { ap = 18, hp = 90 }, text = "League's tooltip text (taken out of the history)", sell = 0.4 },
        [1057] = { name = "Negatron Cloak", cost = 850, tier = "epic", stats = { mr = 45 }, from = { 1033 } },
        [1058] = { name = "Needlessly Large Rod", cost = 1200, tier = "basic", stats = { ap = 65 } },
        [1082] = { name = "Dark Seal", cost = 350, tier = "starter", stats = { ap = 15, hp = 50 }, text = "League's tooltip text (taken out of the history)", sell = 0.4 },
        [1083] = { name = "Cull", cost = 450, tier = "starter", stats = { ad = 7 }, text = "League's tooltip text (taken out of the history)", sell = 0.4 },
        [1086] = { name = "Doran's Bow", cost = 400, tier = "starter", stats = { ad = 7, as = 0.15, ls = 0.015 }, sell = 0.4 },
        [1120] = { name = "Doran's Helm", cost = 450, tier = "starter", stats = { armor = 8, hp = 150, mr = 8 }, text = "League's tooltip text (taken out of the history)", sell = 0.4 },
        [2003] = { name = "Health Potion", cost = 50, tier = "consumable", stats = {  }, text = "League's tooltip text (taken out of the history)", sell = 0.4 },
        [2019] = { name = "Steel Sigil", cost = 1100, tier = "epic", stats = { ad = 15, armor = 30 }, from = { 1029, 1036, 1029 } },
        [2020] = { name = "The Brutalizer", cost = 1337, tier = "epic", stats = { ad = 25, ah = 10, leth = 5 }, from = { 2022, 1037 } },
        [2021] = { name = "Tunneler", cost = 1150, tier = "epic", stats = { ad = 15, hp = 250 }, from = { 1036, 1028 } },
        [2022] = { name = "Glowing Mote", cost = 250, tier = "basic", stats = { ah = 5 } },
        [2065] = { name = "Shurelya's Battlesong", cost = 2200, tier = "legendary", stats = { ah = 15, ap = 50, manaRegen = 1.25, msPct = 0.04 }, from = { 3113, 4642 }, text = "League's tooltip text (taken out of the history)" },
        [2420] = { name = "Seeker's Armguard", cost = 1600, tier = "epic", stats = { ap = 40, armor = 25 }, from = { 1052, 1029, 1052 }, text = "League's tooltip text (taken out of the history)", sell = 0.4 },
        [2421] = { name = "Shattered Armguard", cost = 1600, tier = "basic", stats = { ap = 40, armor = 25 }, from = { 1052, 1029, 1052 }, text = "League's tooltip text (taken out of the history)", sell = 0.4 },
        [2501] = { name = "Overlord's Bloodmail", cost = 3300, tier = "legendary", stats = { ad = 40, hp = 550 }, from = { 2021, 2021 }, text = "League's tooltip text (taken out of the history)" },
        [2502] = { name = "Unending Despair", cost = 2800, tier = "legendary", stats = { ah = 15, armor = 50, hp = 400 }, from = { 1031, 3067, 1028 }, text = "League's tooltip text (taken out of the history)" },
        [2503] = { name = "Blackfire Torch", cost = 2800, tier = "legendary", stats = { ah = 20, ap = 80, mana = 600 }, from = { 3802, 2508 }, text = "League's tooltip text (taken out of the history)" },
        [2504] = { name = "Kaenic Rookern", cost = 2900, tier = "legendary", stats = { hp = 400, mr = 80, regen = 1 }, from = { 3211, 1057 }, text = "League's tooltip text (taken out of the history)" },
        [2508] = { name = "Fated Ashes", cost = 900, tier = "epic", stats = { ap = 30 }, from = { 1052 }, text = "League's tooltip text (taken out of the history)" },
        [2510] = { name = "Dusk and Dawn", cost = 3100, tier = "legendary", stats = { ah = 20, ap = 60, as = 0.2, hp = 300 }, from = { 3057, 1026, 3067, 1042 }, text = "League's tooltip text (taken out of the history)" },
        [2512] = { name = "Fiendhunter Bolts", cost = 2650, tier = "legendary", stats = { as = 0.45, crit = 0.25, msPct = 0.04 }, from = { 3086, 3144 }, text = "League's tooltip text (taken out of the history)" },
        [2517] = { name = "Endless Hunger", cost = 3100, tier = "legendary", stats = { ad = 65, ls = 0.05, tenacity = 0.2 }, from = { 3133, 1037, 1036 }, text = "League's tooltip text (taken out of the history)" },
        [2522] = { name = "Actualizer", cost = 2800, tier = "legendary", stats = { ah = 10, ap = 90, mana = 300 }, from = { 3802, 1026 }, text = "League's tooltip text (taken out of the history)" },
        [2523] = { name = "Hexoptics C44", cost = 2800, tier = "legendary", stats = { ad = 55, crit = 0.25 }, from = { 1037, 6670, 1036 }, text = "League's tooltip text (taken out of the history)" },
        [2524] = { name = "Bandlepipes", cost = 2300, tier = "legendary", stats = { ah = 15, armor = 20, hp = 200, mr = 20 }, from = { 3067, 1029, 1033 }, text = "League's tooltip text (taken out of the history)" },
        [2525] = { name = "Protoplasm Harness", cost = 2600, tier = "legendary", stats = { ah = 20, hp = 600 }, from = { 3067, 1011 }, text = "League's tooltip text (taken out of the history)" },
        [2526] = { name = "Whispering Circlet", cost = 2250, tier = "legendary", stats = { heal = 0.08, hp = 200, mana = 300, manaRegen = 0.75 }, from = { 3114, 1028, 3070 }, text = "League's tooltip text (taken out of the history)" },
        [3003] = { name = "Archangel's Staff", cost = 2900, tier = "legendary", stats = { ah = 25, ap = 70, mana = 600 }, from = { 3070, 3802, 3108 }, text = "League's tooltip text (taken out of the history)" },
        [3004] = { name = "Manamune", cost = 2900, tier = "legendary", stats = { ad = 35, ah = 15, mana = 500 }, from = { 3070, 3133, 1036 }, text = "League's tooltip text (taken out of the history)" },
        [3006] = { name = "Berserker's Greaves", cost = 1100, tier = "boots", stats = { as = 0.3, ms = 45 }, from = { 1001, 1042, 1042 } },
        [3008] = { name = "Gluttonous Greaves", cost = 1100, tier = "boots", stats = { ls = 0.04, ms = 45 }, from = { 1001 }, text = "League's tooltip text (taken out of the history)" },
        [3009] = { name = "Boots of Swiftness", cost = 1000, tier = "boots", stats = { ms = 55 }, from = { 1001 }, text = "League's tooltip text (taken out of the history)" },
        [3020] = { name = "Sorcerer's Shoes", cost = 1100, tier = "boots", stats = { magicPen = 12, ms = 45 }, from = { 1001 } },
        [3024] = { name = "Glacial Buckler", cost = 900, tier = "epic", stats = { ah = 10, armor = 25, mana = 300 }, from = { 1029, 1027, 2022 } },
        [3031] = { name = "Infinity Edge", cost = 3500, tier = "legendary", stats = { ad = 75, crit = 0.25, critDmg = 0.3 }, from = { 1038, 1037, 1018 } },
        [3032] = { name = "Yun Tal Wildarrows", cost = 3000, tier = "legendary", stats = { ad = 50, as = 0.45 }, from = { 1038, 3144, 1036 }, text = "League's tooltip text (taken out of the history)" },
        [3033] = { name = "Mortal Reminder", cost = 3000, tier = "legendary", stats = { ad = 35, armorPen = 0.3, crit = 0.25 }, from = { 3123, 3035, 1018 }, text = "League's tooltip text (taken out of the history)" },
        [3035] = { name = "Last Whisper", cost = 1450, tier = "epic", stats = { ad = 20, armorPen = 0.18 }, from = { 1036, 1036 } },
        [3036] = { name = "Lord Dominik's Regards", cost = 3300, tier = "legendary", stats = { ad = 35, armorPen = 0.35, crit = 0.25 }, from = { 3035, 6670 }, text = "League's tooltip text (taken out of the history)" },
        [3041] = { name = "Mejai's Soulstealer", cost = 1500, tier = "legendary", stats = { ap = 20, hp = 100 }, from = { 1082 }, text = "League's tooltip text (taken out of the history)" },
        [3044] = { name = "Phage", cost = 1100, tier = "epic", stats = { ad = 15, hp = 200 }, from = { 1028, 1036 }, text = "Rage: Attacking grants 20 (ranged 50%) Move Speed for 2 seconds." },
        [3046] = { name = "Phantom Dancer", cost = 2650, tier = "legendary", stats = { as = 0.65, crit = 0.25, msPct = 0.1 }, from = { 1042, 3086, 1042 }, text = "Spectral Waltz: Become Ghosted." },
        [3047] = { name = "Plated Steelcaps", cost = 1200, tier = "boots", stats = { armor = 25, ms = 45 }, from = { 1001, 1029 }, text = "League's tooltip text (taken out of the history)" },
        [3050] = { name = "Zeke's Convergence", cost = 2200, tier = "legendary", stats = { ah = 10, armor = 25, hp = 300, mr = 25 }, from = { 3067, 1029, 1033 }, text = "League's tooltip text (taken out of the history)" },
        [3051] = { name = "Hearthbound Axe", cost = 1200, tier = "epic", stats = { ad = 20, as = 0.2 }, from = { 1036, 1042, 1036 } },
        [3053] = { name = "Sterak's Gage", cost = 3200, tier = "legendary", stats = { hp = 400, tenacity = 0.2 }, from = { 1037, 2021, 1028 }, text = "League's tooltip text (taken out of the history)" },
        [3057] = { name = "Sheen", cost = 900, tier = "epic", stats = { ah = 10 }, from = { 2022 }, text = "League's tooltip text (taken out of the history)" },
        [3065] = { name = "Spirit Visage", cost = 2700, tier = "legendary", stats = { ah = 10, hp = 400, mr = 50, regen = 1 }, from = { 3211, 3067 }, text = "League's tooltip text (taken out of the history)" },
        [3066] = { name = "Winged Moonplate", cost = 800, tier = "epic", stats = { hp = 200, msPct = 0.04 }, from = { 1028 } },
        [3067] = { name = "Kindlegem", cost = 800, tier = "epic", stats = { ah = 10, hp = 200 }, from = { 1028, 2022 } },
        [3068] = { name = "Sunfire Aegis", cost = 2800, tier = "legendary", stats = { ah = 10, armor = 50, hp = 350 }, from = { 6660, 1031, 1028 }, text = "League's tooltip text (taken out of the history)" },
        [3070] = { name = "Tear of the Goddess", cost = 400, tier = "basic", stats = { mana = 240 }, text = "League's tooltip text (taken out of the history)" },
        [3071] = { name = "Black Cleaver", cost = 3000, tier = "legendary", stats = { ad = 45, ah = 20, hp = 400 }, from = { 3044, 3067, 1037 }, text = "League's tooltip text (taken out of the history)" },
        [3072] = { name = "Bloodthirster", cost = 3400, tier = "legendary", stats = { ad = 80, ls = 0.15 }, from = { 1038, 1037, 1053 }, text = "League's tooltip text (taken out of the history)" },
        [3073] = { name = "Experimental Hexplate", cost = 3000, tier = "legendary", stats = { ad = 40, as = 0.2, hp = 450 }, from = { 2021, 1042, 3044 }, text = "League's tooltip text (taken out of the history)" },
        [3074] = { name = "Ravenous Hydra", cost = 3300, tier = "legendary", stats = { ad = 65, ah = 15, ls = 0.12 }, from = { 3077, 1053, 3133 }, text = "League's tooltip text (taken out of the history)" },
        [3075] = { name = "Thornmail", cost = 2450, tier = "legendary", stats = { armor = 75, hp = 150 }, from = { 3076, 1031, 1028 }, text = "League's tooltip text (taken out of the history)" },
        [3076] = { name = "Bramble Vest", cost = 800, tier = "epic", stats = { armor = 30 }, from = { 1029, 1029 }, text = "League's tooltip text (taken out of the history)" },
        [3077] = { name = "Tiamat", cost = 1200, tier = "epic", stats = { ad = 25 }, from = { 1036, 1036 }, text = "League's tooltip text (taken out of the history)" },
        [3078] = { name = "Trinity Force", cost = 3333, tier = "legendary", stats = { ad = 36, ah = 15, as = 0.3, hp = 333 }, from = { 3057, 3044, 3051 }, text = "League's tooltip text (taken out of the history)" },
        [3082] = { name = "Warden's Mail", cost = 1000, tier = "epic", stats = { armor = 40 }, from = { 1029, 1029 }, text = "League's tooltip text (taken out of the history)" },
        [3083] = { name = "Warmog's Armor", cost = 3100, tier = "legendary", stats = { hp = 1000, regen = 1 }, from = { 1011, 1011, 3801 }, text = "League's tooltip text (taken out of the history)" },
        [3084] = { name = "Heartsteel", cost = 3000, tier = "legendary", stats = { hp = 900, regen = 1 }, from = { 1011, 3801, 1011 }, text = "League's tooltip text (taken out of the history)" },
        [3085] = { name = "Runaan's Hurricane", cost = 2650, tier = "legendary", stats = { as = 0.4, crit = 0.25, msPct = 0.05 }, from = { 3086, 3144 }, text = "League's tooltip text (taken out of the history)" },
        [3086] = { name = "Zeal", cost = 1200, tier = "epic", stats = { as = 0.15, crit = 0.15, msPct = 0.04 }, from = { 1018, 1042 } },
        [3087] = { name = "Statikk Shiv", cost = 3000, tier = "legendary", stats = { ad = 45, ap = 45, as = 0.3, msPct = 0.04 }, from = { 3144, 3113, 1037 } },
        [3089] = { name = "Rabadon's Deathcap", cost = 3500, tier = "legendary", stats = { ap = 130 }, from = { 1058, 1058 }, text = "League's tooltip text (taken out of the history)" },
        [3091] = { name = "Wit's End", cost = 2800, tier = "legendary", stats = { as = 0.5, mr = 45, tenacity = 0.2 }, from = { 1043, 1057, 1043 }, text = "Fray: Attacks deal 45 bonus magic damage on-hit." },
        [3094] = { name = "Rapid Firecannon", cost = 2650, tier = "legendary", stats = { as = 0.35, crit = 0.25, msPct = 0.04 }, from = { 3086, 3144 }, text = "League's tooltip text (taken out of the history)" },
        [3095] = { name = "Stormrazor", cost = 3200, tier = "legendary", stats = { ad = 50, as = 0.25, crit = 0.25 }, from = { 1038, 1018, 3144 }, text = "League's tooltip text (taken out of the history)" },
        [3100] = { name = "Lich Bane", cost = 2900, tier = "legendary", stats = { ah = 10, ap = 100, msPct = 0.06 }, from = { 3057, 3113, 1026 }, text = "League's tooltip text (taken out of the history)" },
        [3102] = { name = "Banshee's Veil", cost = 3000, tier = "legendary", stats = { ap = 105, mr = 40 }, from = { 1058, 4632 }, text = "League's tooltip text (taken out of the history)" },
        [3107] = { name = "Redemption", cost = 2300, tier = "legendary", stats = { ah = 15, ap = 30, heal = 0.1, manaRegen = 1 }, from = { 3108, 3114 }, text = "League's tooltip text (taken out of the history)" },
        [3108] = { name = "Fiendish Codex", cost = 850, tier = "epic", stats = { ah = 10, ap = 25 }, from = { 1052, 2022 } },
        [3109] = { name = "Knight's Vow", cost = 2300, tier = "legendary", stats = { ah = 10, armor = 40, hp = 200, regen = 1 }, from = { 3067, 1031, 1006 } },
        [3110] = { name = "Frozen Heart", cost = 2500, tier = "legendary", stats = { ah = 20, armor = 75, mana = 400 }, from = { 3082, 3024 }, text = "League's tooltip text (taken out of the history)" },
        [3111] = { name = "Mercury's Treads", cost = 1250, tier = "boots", stats = { mr = 20, ms = 45, tenacity = 0.3 }, from = { 1001, 1033 } },
        [3113] = { name = "Aether Wisp", cost = 900, tier = "epic", stats = { ap = 30, msPct = 0.04 }, from = { 1052 } },
        [3114] = { name = "Forbidden Idol", cost = 600, tier = "epic", stats = { heal = 0.08, manaRegen = 0.5 }, from = { 1004 } },
        [3115] = { name = "Nashor's Tooth", cost = 2900, tier = "legendary", stats = { ah = 15, ap = 80, as = 0.5 }, from = { 1043, 1026, 3108 }, text = "Icathian Bite: Attacks deal 15 + 15% AP bonus magic damage on-hit." },
        [3116] = { name = "Rylai's Crystal Scepter", cost = 2600, tier = "legendary", stats = { ap = 65, hp = 400 }, from = { 1026, 1011, 1052 }, text = "League's tooltip text (taken out of the history)" },
        [3118] = { name = "Malignance", cost = 2700, tier = "legendary", stats = { ah = 15, ap = 90, mana = 600 }, from = { 3802, 1026 }, text = "League's tooltip text (taken out of the history)" },
        [3119] = { name = "Winter's Approach", cost = 2400, tier = "legendary", stats = { ah = 15, hp = 550, mana = 500 }, from = { 3070, 1011, 3067 }, text = "League's tooltip text (taken out of the history)" },
        [3123] = { name = "Executioner's Calling", cost = 800, tier = "epic", stats = { ad = 15 }, from = { 1036 }, text = "League's tooltip text (taken out of the history)" },
        [3124] = { name = "Guinsoo's Rageblade", cost = 3000, tier = "legendary", stats = { ad = 30, ap = 30, as = 0.25 }, from = { 1052, 1043, 1037 }, text = "League's tooltip text (taken out of the history)" },
        [3133] = { name = "Caulfield's Warhammer", cost = 1050, tier = "epic", stats = { ad = 20, ah = 10 }, from = { 1036, 2022, 1036 } },
        [3134] = { name = "Serrated Dirk", cost = 1000, tier = "epic", stats = { ad = 20, leth = 10 }, from = { 1036, 1036 } },
        [3135] = { name = "Void Staff", cost = 3000, tier = "legendary", stats = { ap = 95, magicPenPct = 0.4 }, from = { 4630, 1026 } },
        [3137] = { name = "Cryptbloom", cost = 3000, tier = "legendary", stats = { ah = 20, ap = 75, magicPenPct = 0.3 }, from = { 4630, 3108, 3108 }, text = "League's tooltip text (taken out of the history)" },
        [3139] = { name = "Mercurial Scimitar", cost = 3200, tier = "legendary", stats = { ad = 50, ls = 0.1, mr = 35 }, from = { 3140, 1037, 1053 }, text = "League's tooltip text (taken out of the history)" },
        [3140] = { name = "Quicksilver Sash", cost = 1300, tier = "epic", stats = { mr = 30 }, from = { 1033 }, text = "League's tooltip text (taken out of the history)" },
        [3142] = { name = "Youmuu's Ghostblade", cost = 2800, tier = "legendary", stats = { ad = 55, leth = 18, msPct = 0.04 }, from = { 3134, 6690, 1036 }, text = "League's tooltip text (taken out of the history)" },
        [3143] = { name = "Randuin's Omen", cost = 2700, tier = "legendary", stats = { armor = 75, hp = 350 }, from = { 3082, 1011 }, text = "League's tooltip text (taken out of the history)" },
        [3144] = { name = "Scout's Slingshot", cost = 600, tier = "epic", stats = { as = 0.2 }, from = { 1042, 1042 }, text = "League's tooltip text (taken out of the history)" },
        [3145] = { name = "Hextech Alternator", cost = 1100, tier = "epic", stats = { ap = 45 }, from = { 1052, 1052 }, text = "Revved: Damaging a champion deals 65 bonus magic damage." },
        [3146] = { name = "Hextech Gunblade", cost = 3000, tier = "legendary", stats = { ad = 40, ap = 80, ls = 0.1 }, from = { 1053, 3145, 1052 }, text = "League's tooltip text (taken out of the history)" },
        [3147] = { name = "Haunting Guise", cost = 1300, tier = "epic", stats = { ap = 30, hp = 200 }, from = { 1052, 1028 }, text = "League's tooltip text (taken out of the history)" },
        [3152] = { name = "Hextech Rocketbelt", cost = 2650, tier = "legendary", stats = { ah = 10, ap = 60, hp = 350 }, from = { 3145, 3067, 1028 }, text = "League's tooltip text (taken out of the history)" },
        [3153] = { name = "Blade of The Ruined King", cost = 3200, tier = "legendary", stats = { ad = 40, as = 0.25, ls = 0.1 }, from = { 1053, 1043, 1037 }, text = "League's tooltip text (taken out of the history)" },
        [3155] = { name = "Hexdrinker", cost = 1300, tier = "epic", stats = { ad = 25, mr = 25 }, from = { 1036, 1033, 1036 }, text = "League's tooltip text (taken out of the history)" },
        [3156] = { name = "Maw of Malmortius", cost = 3100, tier = "legendary", stats = { ad = 60, ah = 15, mr = 40 }, from = { 3155, 3133 }, text = "League's tooltip text (taken out of the history)" },
        [3157] = { name = "Zhonya's Hourglass", cost = 3250, tier = "legendary", stats = { ap = 105, armor = 50 }, from = { 1058, 2420 }, text = "League's tooltip text (taken out of the history)" },
        [3158] = { name = "Ionian Boots of Lucidity", cost = 900, tier = "boots", stats = { ah = 10, ms = 45 }, from = { 1001, 2022 }, text = "League's tooltip text (taken out of the history)" },
        [3161] = { name = "Spear of Shojin", cost = 3100, tier = "legendary", stats = { ad = 45, hp = 450 }, from = { 1037, 2021, 1028 }, text = "League's tooltip text (taken out of the history)" },
        [3165] = { name = "Morellonomicon", cost = 2850, tier = "legendary", stats = { ah = 15, ap = 75, hp = 350 }, from = { 3916, 1026, 3067 }, text = "League's tooltip text (taken out of the history)" },
        [3179] = { name = "Umbral Glaive", cost = 2800, tier = "legendary", stats = { ad = 60, ah = 15, leth = 18 }, from = { 3134, 3133 }, text = "League's tooltip text (taken out of the history)" },
        [3181] = { name = "Hullbreaker", cost = 3000, tier = "legendary", stats = { ad = 40, hp = 500, msPct = 0.04 }, from = { 2021, 3066, 1037 }, text = "League's tooltip text (taken out of the history)" },
        [3190] = { name = "Locket of the Iron Solari", cost = 2200, tier = "legendary", stats = { ah = 10, armor = 30, hp = 200, mr = 30 }, from = { 3067, 1029, 1033 }, text = "League's tooltip text (taken out of the history)" },
        [3211] = { name = "Spectre's Cowl", cost = 1250, tier = "epic", stats = { hp = 200, mr = 35, regen = 1 }, from = { 1028, 1033, 1006 } },
        [3222] = { name = "Mikael's Blessing", cost = 2300, tier = "legendary", stats = { ah = 15, heal = 0.12, hp = 250, manaRegen = 1 }, from = { 3067, 3114 }, text = "League's tooltip text (taken out of the history)" },
        [3302] = { name = "Terminus", cost = 3000, tier = "legendary", stats = { ad = 30, as = 0.35 }, from = { 3051, 1043 }, text = "League's tooltip text (taken out of the history)" },
        [3504] = { name = "Ardent Censer", cost = 2200, tier = "legendary", stats = { ap = 45, heal = 0.1, manaRegen = 1.25, msPct = 0.04 }, from = { 3113, 3114 }, text = "League's tooltip text (taken out of the history)" },
        [3508] = { name = "Essence Reaver", cost = 3050, tier = "legendary", stats = { ad = 50, ah = 20, crit = 0.25 }, from = { 3057, 3133, 1018 }, text = "League's tooltip text (taken out of the history)" },
        [3742] = { name = "Dead Man's Plate", cost = 2900, tier = "legendary", stats = { armor = 55, hp = 350, msPct = 0.04 }, from = { 3066, 1028, 1031 }, text = "League's tooltip text (taken out of the history)" },
        [3748] = { name = "Titanic Hydra", cost = 3300, tier = "legendary", stats = { ad = 40, hp = 600 }, from = { 3077, 2021, 1011 }, text = "League's tooltip text (taken out of the history)" },
        [3801] = { name = "Crystalline Bracer", cost = 800, tier = "epic", stats = { hp = 200, regen = 1 }, from = { 1028, 1006 } },
        [3802] = { name = "Lost Chapter", cost = 1200, tier = "epic", stats = { ah = 10, ap = 40, mana = 300 }, from = { 1052, 1027, 2022 }, text = "League's tooltip text (taken out of the history)" },
        [3803] = { name = "Catalyst of Aeons", cost = 1300, tier = "epic", stats = { hp = 300, mana = 375 }, from = { 1028, 1028, 1027 }, text = "League's tooltip text (taken out of the history)" },
        [3814] = { name = "Edge of Night", cost = 3000, tier = "legendary", stats = { ad = 50, hp = 250, leth = 15 }, from = { 3134, 2021 }, text = "League's tooltip text (taken out of the history)" },
        [3865] = { name = "World Atlas", cost = 400, tier = "starter", stats = { manaRegen = 0.25, regen = 0.5 }, text = "League's tooltip text (taken out of the history)", sell = 0.4 },
        [3916] = { name = "Oblivion Orb", cost = 800, tier = "epic", stats = { ap = 25 }, from = { 1052 }, text = "League's tooltip text (taken out of the history)" },
        [4005] = { name = "Imperial Mandate", cost = 2400, tier = "legendary", stats = { ah = 15, ap = 60, manaRegen = 1.5 }, from = { 1052, 4642, 1052 }, text = "League's tooltip text (taken out of the history)" },
        [4401] = { name = "Force of Nature", cost = 2800, tier = "legendary", stats = { hp = 400, mr = 55, msPct = 0.04 }, from = { 1057, 1028, 3066 }, text = "League's tooltip text (taken out of the history)" },
        [4628] = { name = "Horizon Focus", cost = 2700, tier = "legendary", stats = { ah = 25, ap = 75 }, from = { 3108, 3108, 1052 }, text = "League's tooltip text (taken out of the history)" },
        [4629] = { name = "Cosmic Drive", cost = 3000, tier = "legendary", stats = { ah = 25, ap = 70, hp = 350, msPct = 0.04 }, from = { 3067, 3113, 3108 }, text = "League's tooltip text (taken out of the history)" },
        [4630] = { name = "Blighting Jewel", cost = 1100, tier = "epic", stats = { ap = 25, magicPenPct = 0.13 }, from = { 1052 } },
        [4632] = { name = "Verdant Barrier", cost = 1600, tier = "epic", stats = { ap = 40, mr = 25 }, from = { 1052, 1033, 1052 }, text = "League's tooltip text (taken out of the history)" },
        [4633] = { name = "Riftmaker", cost = 3100, tier = "legendary", stats = { ah = 15, ap = 70, hp = 350 }, from = { 3147, 3108 }, text = "League's tooltip text (taken out of the history)" },
        [4642] = { name = "Bandleglass Mirror", cost = 900, tier = "epic", stats = { ah = 10, ap = 20, manaRegen = 1 }, from = { 1004, 1052, 2022 } },
        [4645] = { name = "Shadowflame", cost = 3200, tier = "legendary", stats = { ap = 110, magicPen = 15 }, from = { 3145, 1058 } },
        [4646] = { name = "Stormsurge", cost = 2800, tier = "legendary", stats = { ap = 90, magicPen = 15, msPct = 0.06 }, from = { 3145, 3113 }, text = "League's tooltip text (taken out of the history)" },
        [6333] = { name = "Death's Dance", cost = 3300, tier = "legendary", stats = { ad = 60, ah = 15, armor = 50 }, from = { 2019, 1037, 3133 }, text = "League's tooltip text (taken out of the history)" },
        [6609] = { name = "Chempunk Chainsword", cost = 3000, tier = "legendary", stats = { ad = 45, ah = 15, hp = 450 }, from = { 3123, 1011, 3133 }, text = "League's tooltip text (taken out of the history)" },
        [6610] = { name = "Sundered Sky", cost = 3100, tier = "legendary", stats = { ad = 40, ah = 10, hp = 400 }, from = { 2021, 3133 } },
        [6616] = { name = "Staff of Flowing Water", cost = 2250, tier = "legendary", stats = { ah = 10, ap = 35, heal = 0.1, manaRegen = 1.25 }, from = { 3108, 3114 } },
        [6617] = { name = "Moonstone Renewer", cost = 2200, tier = "legendary", stats = { ah = 20, ap = 25, hp = 200, manaRegen = 1.25 }, from = { 3067, 4642 }, text = "League's tooltip text (taken out of the history)" },
        [6620] = { name = "Echoes of Helia", cost = 2200, tier = "legendary", stats = { ah = 20, ap = 35, hp = 200, manaRegen = 1.25 }, from = { 3067, 4642 }, text = "League's tooltip text (taken out of the history)" },
        [6621] = { name = "Dawncore", cost = 2500, tier = "legendary", stats = { ap = 45, heal = 0.16, manaRegen = 1 }, from = { 1026, 3114, 3114 }, text = "League's tooltip text (taken out of the history)" },
        [6631] = { name = "Stridebreaker", cost = 3300, tier = "legendary", stats = { ad = 40, as = 0.25, hp = 450 }, from = { 3077, 3044, 1042 }, text = "League's tooltip text (taken out of the history)" },
        [6653] = { name = "Liandry's Torment", cost = 3000, tier = "legendary", stats = { ap = 60, hp = 300 }, from = { 3147, 2508 }, text = "League's tooltip text (taken out of the history)" },
        [6655] = { name = "Luden's Echo", cost = 2750, tier = "legendary", stats = { ah = 10, ap = 100, mana = 600 }, from = { 3802, 3145 }, text = "League's tooltip text (taken out of the history)" },
        [6657] = { name = "Rod of Ages", cost = 2600, tier = "legendary", stats = { ap = 45, hp = 350, mana = 500 }, from = { 1026, 3803 }, text = "League's tooltip text (taken out of the history)" },
        [6660] = { name = "Bami's Cinder", cost = 900, tier = "epic", stats = { ah = 5, hp = 150 }, from = { 1028, 2022 }, text = "League's tooltip text (taken out of the history)" },
        [6662] = { name = "Iceborn Gauntlet", cost = 2900, tier = "legendary", stats = { ah = 15, armor = 50, hp = 300 }, from = { 3057, 1028, 1031 }, text = "League's tooltip text (taken out of the history)" },
        [6664] = { name = "Hollow Radiance", cost = 2800, tier = "legendary", stats = { ah = 10, hp = 400, mr = 40, regen = 1 }, from = { 6660, 3211 }, text = "League's tooltip text (taken out of the history)" },
        [6665] = { name = "Jak'Sho, The Protean", cost = 3200, tier = "legendary", stats = { armor = 45, hp = 350, mr = 45 }, from = { 1011, 1031, 1057 }, text = "League's tooltip text (taken out of the history)" },
        [6670] = { name = "Noonquiver", cost = 1300, tier = "epic", stats = { ad = 15, crit = 0.2 }, from = { 1036, 1018 } },
        [6672] = { name = "Kraken Slayer", cost = 3000, tier = "legendary", stats = { ad = 45, as = 0.4, msPct = 0.04 }, from = { 6690, 3051, 1043 }, text = "League's tooltip text (taken out of the history)" },
        [6673] = { name = "Immortal Shieldbow", cost = 3000, tier = "legendary", stats = { ad = 55, crit = 0.25 }, from = { 1037, 6670 }, text = "League's tooltip text (taken out of the history)" },
        [6675] = { name = "Navori Flickerblade", cost = 2650, tier = "legendary", stats = { as = 0.4, crit = 0.25, msPct = 0.04 }, from = { 1042, 3086, 1042 } },
        [6676] = { name = "The Collector", cost = 3000, tier = "legendary", stats = { ad = 50, crit = 0.25, leth = 10 }, from = { 1037, 3134, 1018 }, text = "League's tooltip text (taken out of the history)" },
        [6690] = { name = "Rectrix", cost = 775, tier = "epic", stats = { ad = 15, msPct = 0.04 }, from = { 1036 } },
        [6692] = { name = "Eclipse", cost = 2900, tier = "legendary", stats = { ad = 60, ah = 15 }, from = { 3133, 1037, 1036 }, text = "League's tooltip text (taken out of the history)" },
        [6694] = { name = "Serylda's Grudge", cost = 3000, tier = "legendary", stats = { ad = 45, ah = 15, armorPen = 0.35 }, from = { 3133, 3035 }, text = "League's tooltip text (taken out of the history)" },
        [6695] = { name = "Serpent's Fang", cost = 2500, tier = "legendary", stats = { ad = 55, leth = 15 }, from = { 3134, 1037 }, text = "League's tooltip text (taken out of the history)" },
        [6696] = { name = "Axiom Arc", cost = 2750, tier = "legendary", stats = { ad = 55, ah = 20, leth = 18 }, from = { 2020, 3133 }, text = "League's tooltip text (taken out of the history)" },
        [6698] = { name = "Profane Hydra", cost = 2850, tier = "legendary", stats = { ad = 55, ah = 10, leth = 18 }, from = { 3077, 2020 }, text = "Cleave: Attacks deal 40% AD (ranged 100%) physical damage to nearby enemies.\nActive - Heretical Cleave: Deal 80% AD physical damage around you." },
        [6699] = { name = "Voltaic Cyclosword", cost = 3000, tier = "legendary", stats = { ad = 55, ah = 10, leth = 10 }, from = { 2020, 1036, 1036 }, text = "League's tooltip text (taken out of the history)" },
        [8010] = { name = "Bloodletter's Curse", cost = 2900, tier = "legendary", stats = { ah = 15, ap = 65, hp = 400 }, from = { 3147, 3108 }, text = "League's tooltip text (taken out of the history)" },
        [8020] = { name = "Abyssal Mask", cost = 2650, tier = "legendary", stats = { ah = 15, hp = 350, mr = 45 }, from = { 3067, 1057 }, text = "League's tooltip text (taken out of the history)" },
    }
    for id, it in pairs(L.EXTRA) do
        if not ITEMS[id] then ITEMS[id] = it end
    end
    L.EXTRA = nil
    LI.ITEMS = ITEMS
    -- the base armor / magic resist each champion has (data_json/<champ>.json; Kog'Maw's bin leaves magic resist at
    -- the default, taken as Aatrox's 32 + 2.05)
    L.RES = { aatrox = { 38, 4.8, 32, 2.05 }, pyke = { 43, 4.7, 32, 2.05 }, kogmaw = { 24, 4.45, 32, 2.05 }, xerath = { 22, 4.7, 30, 1.3 } }
    L.STAT_NAMES = { { "ad", "Attack Damage" }, { "hp", "Health" }, { "as", "% Attack Speed", 100 }, { "crit", "% Critical Strike Chance", 100 },
        { "critDmg", "% Critical Strike Damage", 100 }, { "ah", "Ability Haste" }, { "leth", "Lethality" }, { "armor", "Armor" },
        { "mr", "Magic Resist" }, { "ls", "% Life Steal", 100 }, { "ms", "Move Speed" }, { "msPct", "% Move Speed", 100 },
        { "regen", "% Base Health Regen", 100 }, { "ap", "Ability Power" }, { "mana", "Mana" },
        { "manaRegen", "% Base Mana Regen", 100 }, { "heal", "% Heal and Shield Power", 100 }, { "tenacity", "% Tenacity", 100 },
        { "armorPen", "% Armor Penetration", 100 }, { "magicPen", "Magic Penetration" }, { "magicPenPct", "% Magic Penetration", 100 },
        { "hpRegenFlat", "Health Regen per second" } }

    function L.icon(id) return "item_" .. (ITEMS[id].icon or id) end   -- items that turned into another keep the picture
    function L.has(id)
        for _, s in ipairs(L.inv) do if s.id == id then return true end end
        return false
    end
    function LI.stat(k)
        local v = 0
        for _, s in ipairs(L.inv) do local st = ITEMS[s.id].stats[k]; if st then v = v + st end end
        return v + (L.stackStat and L.stackStat(k) or 0)
    end
    function LI.itemHp() return LI.stat("hp") * (L.has(3083) and 1.12 or 1) end   -- Warmog's Vitality
    function L.baseAd() return 60 + BASE[CHAMP].ad + BASE[CHAMP].adLvl * (A.level - 1) end
    function L.melee() local k = kit(); if k.isMelee then return k.isMelee() end return not k.ranged end
    -- bonus AD in League units
    function L.bonusAdNow(player) return math.max(0, ad(player) / DMG_PER_LEAGUE - L.baseAd()) end

    -- move speed: League adds flat bonuses, then multiplies by the percent ones
    function LI.msMult(base)
        local flat, pct = LI.stat("ms") + (L.tempMs or 0), LI.stat("msPct") + (L.tempPct or 0)
        return (base + flat) * (1 + pct) / base
    end

    ------------------------------------------------------------------------------------------------
    -- Gold
    ------------------------------------------------------------------------------------------------
    function L.addGold(n, pos)
        L.gold = L.gold + n
        if pos and n >= 1 then L.texts[#L.texts + 1] = { pos = pos, s = "+" .. math.floor(n + 0.5), t0 = Isaac.GetFrameCount() } end
    end
    LI.addGold = L.addGold   -- kits' own gold (T.addGold: Twisted Fate's Loaded Dice)
    -- Takedowns (League: killing or helping kill a champion). Isaac has no champions; what counts is what the kits
    -- already treat as one (isChampion: bosses and minibosses, and Isaac's coloured champion enemies), plus enemies
    -- three times the floor's usual HP or more (S.killXp's scale). A boss made of parts counts once per room.
    function LI.isTakedown(npc)
        if npc:IsBoss() then
            local key = game:GetLevel():GetCurrentRoomIndex() .. ":" .. game:GetFrameCount() // 900
            if L.bossTakedown == key then return false end
            L.bossTakedown = key
            return true
        end
        if isChampion(npc) then return true end
        local typical = 10 + 4 * (math.min(game:GetLevel():GetStage(), 11) - 1)
        return npc.MaxHitPoints >= 3 * typical
    end
    function LI.onKill(npc)
        if L.kill then L.kill(npc) end   -- kill and takedown effects (mod/league_effects.lua)
        if npc:IsBoss() then return   -- the boss pays League's 300 once, when its room is clear (LI.stands)
        elseif npc:IsChampion() then L.addGold(49, npc.Position)
        elseif npc.MaxHitPoints >= 10 then L.addGold(20, npc.Position)
        else L.addGold(14, npc.Position) end
    end

    ------------------------------------------------------------------------------------------------
    -- Buying: League's recipe discount. Owned components (searched down the recipe tree) are used up and their full
    -- cost comes off the price.
    ------------------------------------------------------------------------------------------------
    function L.plan(id)
        local used, cost = {}, ITEMS[id].cost
        local function take(cid)
            for i, s in ipairs(L.inv) do
                if (s.id == cid or ITEMS[s.id].alias == cid) and not used[i] then used[i] = true; cost = cost - ITEMS[cid].cost; return end
            end
            for _, sub in ipairs(ITEMS[cid].from or {}) do take(sub) end
        end
        for _, c in ipairs(ITEMS[id].from or {}) do take(c) end
        local n = 0
        for _ in pairs(used) do n = n + 1 end
        return cost, used, n
    end
    -- 0 bought, or why not: "gold", "full"
    function L.buy(id, free)
        local it = ITEMS[id]
        if it.stack then   -- potions stack in one slot
            for _, s in ipairs(L.inv) do
                if s.id == id and s.stacks < it.stack then
                    if not free and L.gold < it.cost then return "gold" end
                    if not free then L.gold = L.gold - it.cost end
                    s.stacks = s.stacks + 1
                    return 0
                end
            end
        end
        local cost, used, n = L.plan(id)
        if free then cost, used, n = 0, {}, 0 end
        if L.gold < cost then return "gold" end
        if #L.inv - n >= 6 then return "full" end
        local hpBefore, hadTear = LI.itemHp(), L.hasTear and L.hasTear()
        local keep = {}
        for i, s in ipairs(L.inv) do if not used[i] then keep[#keep + 1] = s end end
        L.inv = keep
        L.inv[#L.inv + 1] = { id = id, cd = 0, stacks = it.stack and 1 or 0, paid = it.cost }
        L.gold = L.gold - cost
        if L.freshStacks then L.freshStacks(id, hadTear) end
        LI.changed = true
        -- League: new max health comes with the same current health (Pyke's turns into AD instead)
        if not kit().hpToAd and LI.itemHp() > hpBefore then H.hp = H.hp + LI.itemHp() - hpBefore end
        log("bought", it.name, "for", cost, "| gold", math.floor(L.gold))
        return 0
    end
    function L.sell(i)
        local s = L.inv[i]
        if not s then return end
        local it = ITEMS[s.id]
        local back = math.floor(it.cost * (it.sell or 0.7))
        if it.stack and s.stacks > 1 then s.stacks = s.stacks - 1 else table.remove(L.inv, i) end
        L.addGold(back, getPlayer().Position)
        LI.changed = true
        SFX:Play(SoundEffect.SOUND_CASH_REGISTER or SoundEffect.SOUND_PENNYPICKUP, 0.8, 0, false, 1.0)
        log("sold", it.name, "for", back)
    end

    function LI.overHud()
        if not (native and native.hit) then return false end
        local idx = native.hit()
        return idx ~= nil and idx >= 0
    end
    -- right-click on an inventory slot sells it; true when the click was on the HUD's items
    function LI.hudClick()
        if not (native and native.hit) then return false end
        local idx, _, col, row = native.hit()
        if idx and idx >= 7 and idx <= 12 then if not L.shopOpen then L.sell(idx - 6) end; return true end   -- shop open: the overlay sends it (event 14)
        if idx == 22 then S.mapGoto(col, row); return true end
        return idx ~= nil and idx >= 0
    end

    -- ability casts: any of the champion's cooldowns starting counts (Spellblade)
    function L.abilityCds()
        local k = kit()
        if k.cds then return k.cds() end
        return A.Q.cd, A.W.cd, A.E.cd, A.R.cd
    end

    ------------------------------------------------------------------------------------------------
    -- Per frame
    ------------------------------------------------------------------------------------------------
    L.NUMKEYS = { Keyboard.KEY_1, Keyboard.KEY_2, Keyboard.KEY_3, Keyboard.KEY_4, Keyboard.KEY_5, Keyboard.KEY_6 }
    function LI.update(player)
        local ci = player.ControllerIndex
        -- Pressed-this-update rather than IsButtonTriggered: "triggered" lasts one render frame (60 a second) and this
        -- runs 30 times a second, so about half the presses of 1-6 never reached the potion
        L.numHeld = L.numHeld or {}
        for i, k in ipairs(L.NUMKEYS) do
            local down = Input.IsButtonPressed(k, ci)
            if down and not L.numHeld[i] then LI.useActive(player, i) end
            L.numHeld[i] = down
        end
        local flat, pct = 0, 0
        if L.tick then flat, pct = L.tick(player) end   -- every item effect
        flat = math.floor(flat + 0.5)
        if flat ~= (L.tempMs or 0) or pct ~= (L.tempPct or 0) or LI.changed then
            L.tempMs, L.tempPct = flat, pct
            player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_SPEED)
            player:EvaluateItems()
            LI.changed = false
        end
        -- passive income while fighting, paid when the room is clear
        local room = game:GetRoom()
        if not room:IsClear() then L.fightGold = L.fightGold + 10.2 / 5 / FPS
        elseif L.fightGold >= 1 then L.addGold(L.fightGold, player.Position); L.fightGold = 0 end
        LI.stands(player)
        LI.shopInput(player)
    end

    ------------------------------------------------------------------------------------------------
    -- Rooms: boss gold. Shop: League's item shop window, opened by clicking the gold counter (or P)
    ------------------------------------------------------------------------------------------------
    function LI.newRoom()
        local level = game:GetLevel()
        local key = level:GetStage() .. ":" .. (level:GetStageType() or 0) .. ":" .. game:GetSeeds():GetStartSeed()
        if key ~= L.levelKey then L.levelKey, L.rooms = key, {} end
        L.fightGold = 0
        if L.newRoomEffects then L.newRoomEffects() end
        local idx = level:GetCurrentRoomIndex()
        if not L.rooms[idx] then L.rooms[idx] = { boss = game:GetRoom():GetType() == RoomType.ROOM_BOSS } end
    end
    function LI.stands(player)
        local r = L.rooms[game:GetLevel():GetCurrentRoomIndex()]
        if r and r.boss and not r.bossPaid and game:GetRoom():IsClear() then   -- League's champion kill gold for the boss
            r.bossPaid = true
            L.addGold(300, player.Position)
        end
    end
    -- League's shop, laid out as League's All Items page: class buttons on top, stat filters down the left, items grouped
    -- by tier (League's AllItemGroupDefinitions: epicness 1 Starter, 2 Basic, 4 Epic, 5 Legendary), cheapest first.
    -- L.TAGS: each item's class bits and stat-filter categories, from items.bin (scripts/gen_shop_tags.py):
    -- mItemAttributes 1 Fighter, 2 Marksman, 4 Assassin, 8 Tank, 16 Mage, 32 Support; mCategories as League's stat
    -- filter buttons group them (StatFilterButtonDefinitions in gameplay/itemshop.bin).
    L.TAGS = {
        [1001] = { 32, "ms" },
        [1004] = { 32, "mana" },
        [1006] = { 8, "hp" },
        [1011] = { 56, "hp" },
        [1018] = { 2, "crit" },
        [1026] = { 16, "ap" },
        [1027] = { 24, "mana" },
        [1028] = { 63, "hp" },
        [1029] = { 63, "armor" },
        [1031] = { 9, "armor" },
        [1033] = { 63, "mr" },
        [1036] = { 7, "ad" },
        [1037] = { 7, "ad" },
        [1038] = { 7, "ad" },
        [1042] = { 7, "as" },
        [1043] = { 3, "as onhit" },
        [1052] = { 48, "ap" },
        [1053] = { 3, "ad vamp" },
        [1054] = { 31, "hp" },
        [1055] = { 7, "hp ad vamp" },
        [1056] = { 16, "hp mana ap" },
        [1057] = { 41, "mr" },
        [1058] = { 16, "ap" },
        [1082] = { 16, "hp ap" },
        [1083] = { 7, "ad onhit" },
        [1086] = { 2, "ad as vamp" },
        [1120] = { 8, "hp mr armor" },
        [2003] = { 1, "hp" },
        [2019] = { 7, "armor ad" },
        [2020] = { 4, "ad ah apen" },
        [2021] = { 13, "hp ad" },
        [2022] = { 63, "ah" },
        [2065] = { 32, "ap mana ah ms" },
        [2420] = { 16, "armor ap" },
        [2421] = { 1, "" },
        [2501] = { 9, "hp ad" },
        [2502] = { 8, "hp armor ah" },
        [2503] = { 16, "ap mana ah" },
        [2504] = { 8, "hp mr" },
        [2508] = { 16, "ap" },
        [2510] = { 16, "hp as ap onhit ah" },
        [2512] = { 2, "crit as ms ah" },
        [2517] = { 1, "ad vamp ah" },
        [2522] = { 16, "ap mana ah" },
        [2523] = { 2, "ad crit" },
        [2524] = { 40, "hp mr armor as ms ah" },
        [2525] = { 8, "hp ms ah" },
        [2526] = { 32, "hp mana" },
        [3003] = { 16, "ap mana ah" },
        [3004] = { 7, "ad mana ah onhit" },
        [3006] = { 3, "as ms" },
        [3008] = { 0, "vamp ms" },
        [3009] = { 35, "ms" },
        [3020] = { 16, "ms mpen" },
        [3024] = { 40, "armor mana ah" },
        [3031] = { 2, "crit ad" },
        [3032] = { 2, "ad crit as" },
        [3033] = { 2, "ad crit apen" },
        [3035] = { 6, "apen ad" },
        [3036] = { 2, "ad crit apen" },
        [3041] = { 16, "hp ap ms" },
        [3044] = { 1, "hp ad ms" },
        [3046] = { 2, "crit as ms" },
        [3047] = { 13, "armor ms" },
        [3050] = { 40, "hp mr armor ah" },
        [3051] = { 3, "ad as" },
        [3053] = { 1, "hp ad" },
        [3057] = { 27, "onhit ah" },
        [3065] = { 8, "hp mr ah" },
        [3066] = { 41, "hp ms" },
        [3067] = { 57, "hp ah" },
        [3068] = { 8, "hp armor ah" },
        [3070] = { 63, "mana" },
        [3071] = { 1, "hp ad ah onhit ms apen" },
        [3072] = { 3, "ad vamp" },
        [3073] = { 1, "hp ad as ah ms" },
        [3074] = { 1, "ad vamp ah onhit" },
        [3075] = { 40, "hp armor" },
        [3076] = { 40, "armor" },
        [3077] = { 13, "ad onhit" },
        [3078] = { 1, "hp ad as ah onhit ms" },
        [3082] = { 40, "armor" },
        [3083] = { 8, "hp" },
        [3084] = { 8, "hp" },
        [3085] = { 2, "crit as onhit ms" },
        [3086] = { 2, "crit as ms" },
        [3087] = { 2, "ad as ap onhit ms" },
        [3089] = { 16, "ap" },
        [3091] = { 3, "mr as onhit" },
        [3094] = { 2, "crit as ms" },
        [3095] = { 2, "ad crit as ms" },
        [3100] = { 16, "ap onhit ms ah" },
        [3102] = { 16, "mr ap" },
        [3107] = { 32, "ap mana ah" },
        [3108] = { 48, "ap ah" },
        [3109] = { 40, "hp armor ah" },
        [3110] = { 40, "armor mana ah" },
        [3111] = { 13, "ms mr" },
        [3113] = { 48, "ms ap" },
        [3114] = { 32, "mana" },
        [3115] = { 18, "as ap onhit ah" },
        [3116] = { 16, "hp ap" },
        [3118] = { 16, "ap mana ah" },
        [3119] = { 8, "hp mana ah" },
        [3123] = { 7, "ad" },
        [3124] = { 2, "ad as ap onhit" },
        [3133] = { 7, "ad ah" },
        [3134] = { 6, "ad apen" },
        [3135] = { 16, "mpen ap" },
        [3137] = { 16, "ap mpen ah" },
        [3139] = { 3, "mr ad vamp ms" },
        [3140] = { 2, "mr" },
        [3142] = { 4, "ad ms apen" },
        [3143] = { 8, "hp armor" },
        [3144] = { 2, "as" },
        [3145] = { 16, "ap" },
        [3146] = { 20, "ad vamp ap" },
        [3147] = { 16, "hp ap" },
        [3152] = { 16, "hp ap ah ms" },
        [3153] = { 3, "ad as vamp onhit" },
        [3155] = { 7, "ad mr" },
        [3156] = { 7, "mr ad vamp ah" },
        [3157] = { 16, "armor ap" },
        [3158] = { 52, "ms ah" },
        [3161] = { 1, "hp ad ah" },
        [3165] = { 48, "hp ap ah" },
        [3179] = { 4, "ad ah apen" },
        [3181] = { 1, "hp ad ms" },
        [3190] = { 40, "hp mr armor ah" },
        [3211] = { 8, "hp mr" },
        [3222] = { 32, "hp mana ah" },
        [3302] = { 3, "ad as onhit mpen apen" },
        [3504] = { 32, "as ap mana ms" },
        [3508] = { 2, "ad crit mana ah onhit" },
        [3742] = { 9, "hp armor ms" },
        [3748] = { 9, "hp ad onhit" },
        [3801] = { 8, "hp" },
        [3802] = { 16, "ap mana ah" },
        [3803] = { 24, "hp mana" },
        [3814] = { 4, "hp ad apen" },
        [3865] = { 40, "hp mana" },
        [3916] = { 48, "ap" },
        [4005] = { 48, "ap mana ah" },
        [4401] = { 8, "hp mr ms" },
        [4628] = { 16, "ap ah" },
        [4629] = { 16, "hp ap ms ah" },
        [4630] = { 16, "mpen ap" },
        [4632] = { 16, "mr ap" },
        [4633] = { 16, "hp ap ah vamp" },
        [4642] = { 32, "ap mana ah" },
        [4645] = { 16, "ap mpen" },
        [4646] = { 16, "ap ms mpen" },
        [6333] = { 1, "armor ad ah" },
        [6609] = { 5, "hp ad ah" },
        [6610] = { 1, "hp ad ah" },
        [6616] = { 32, "ap mana ah" },
        [6617] = { 32, "hp ap mana ah" },
        [6620] = { 32, "hp ap mana ah" },
        [6621] = { 32, "ap mana" },
        [6631] = { 1, "hp ad as" },
        [6653] = { 16, "hp ap" },
        [6655] = { 16, "ap mana ah" },
        [6657] = { 16, "hp ap mana" },
        [6660] = { 8, "hp ah" },
        [6662] = { 9, "hp armor ah onhit" },
        [6664] = { 8, "hp mr ah" },
        [6665] = { 8, "hp mr armor" },
        [6670] = { 2, "ad crit" },
        [6672] = { 2, "ad as onhit ms" },
        [6673] = { 2, "ad crit" },
        [6675] = { 2, "crit as ms" },
        [6676] = { 6, "ad crit apen" },
        [6690] = { 7, "ad ms" },
        [6692] = { 1, "ad ah" },
        [6694] = { 4, "ad ah apen" },
        [6695] = { 4, "ad apen" },
        [6696] = { 4, "ad apen ah" },
        [6698] = { 4, "ad ah apen" },
        [6699] = { 4, "ad ah apen" },
        [8010] = { 16, "hp ap ah mpen" },
        [8020] = { 40, "hp mr ah" },
    }
    L.GROUPS = { { "STARTER", { starter = true, consumable = true } }, { "BASIC", { basic = true } }, { "EPIC", { epic = true, boots = true } },
                 { "LEGENDARY", { legendary = true } } }
    -- League's class buttons, left to right (ItemShop_AllButton, _AttackButton ... _UtilityButton); bit 0 = all items
    L.CLASSES = { { "all", 0, "All Items" }, { "fighter", 1, "Fighter" }, { "marksman", 2, "Marksman" }, { "assassin", 4, "Assassin" },
                  { "mage", 16, "Mage" }, { "tank", 8, "Tank" }, { "support", 32, "Support" } }
    -- League's stat filters, top to bottom
    L.STATF = { { "ad", "Attack Damage" }, { "crit", "Critical Strike" }, { "as", "Attack Speed" }, { "onhit", "On-Hit Effects" },
                { "apen", "Armor Penetration" }, { "ap", "Ability Power" }, { "mana", "Mana & Regeneration" },
                { "mpen", "Magic Penetration" }, { "hp", "Health & Regeneration" }, { "armor", "Armor" }, { "mr", "Magic Resist" },
                { "ah", "Ability Haste" }, { "ms", "Movement" }, { "vamp", "Life Steal & Omnivamp" } }
    -- League's quick-buy panels (map11.bin ItemShopGameModeData, CLASSIC): boots, and consumables
    L.QUICK_BOOTS = { 1001, 3020, 3158, 3006, 3111, 3047, 3009, 3008 }
    L.QUICK_CONS = { 2003, 3340, 2139, 2055, 2031, 3364, 2140, 3363, 2138 }
    function L.tier(id)
        local it = ITEMS[id]
        if id == 1001 then return "basic" end
        return it.tier
    end
    L.cls, L.statOn, L.invert, L.search, L.typing = 1, {}, false, "", false
    -- does item id pass the class button, the stat filters (any picked one matches, League's OR) and the search text?
    function L.shows(id)
        local tag = L.TAGS[id] or { 0, "" }
        local bit = L.CLASSES[L.cls][2]
        if bit ~= 0 and (tag[1] & bit) == 0 then return false end
        local any, hit = false, false
        for k in pairs(L.statOn) do
            any = true
            if (" " .. tag[2] .. " "):find(" " .. k .. " ", 1, true) then hit = true end
        end
        if any and not hit then return false end
        if L.search ~= "" and not ITEMS[id].name:lower():find(L.search, 1, true) then return false end
        return true
    end
    -- what each item builds into (League's "Builds into" row)
    L.INTO = {}
    for id, it in pairs(ITEMS) do
        for _, c in ipairs(it.from or {}) do
            L.INTO[c] = L.INTO[c] or {}
            local dup = false
            for _, x in ipairs(L.INTO[c]) do if x == id then dup = true end end
            if not dup then table.insert(L.INTO[c], id) end
        end
    end
    for _, list in pairs(L.INTO) do table.sort(list, function(x, y) return ITEMS[x].cost < ITEMS[y].cost or (ITEMS[x].cost == ITEMS[y].cost and x < y) end) end
    L.shopIdx = {}
    -- League buys only at the fountain; the nearest thing in Isaac is a room with no fight going on
    function L.canShop() return game:GetRoom():IsClear() end
    function L.shopSay(msg) L.shopMsg, L.shopMsgT = msg, Isaac.GetFrameCount() end
    -- League's Undo: every buy and sell since you came to the shop can be taken back, newest first
    L.undo = {}
    function L.snapshot()
        local inv = {}
        for i, s in ipairs(L.inv) do inv[i] = { id = s.id, cd = s.cd, stacks = s.stacks, paid = s.paid } end
        table.insert(L.undo, { inv = inv, gold = L.gold, hpItems = LI.itemHp() })
        if #L.undo > 20 then table.remove(L.undo, 1) end
    end
    function L.shopUndo()
        local u = table.remove(L.undo)
        if not u then return end
        local before = LI.itemHp()
        L.inv, L.gold = u.inv, u.gold
        LI.changed = true
        if not kit().hpToAd and LI.itemHp() < before then H.hp = math.max(1, H.hp - (before - LI.itemHp())) end
        SFX:Play(SoundEffect.SOUND_PAPER_OUT or SoundEffect.SOUND_MENU_FLIP_LIGHT or SoundEffect.SOUND_PENNYPICKUP, 0.6, 0, false, 1.0)
        log("shop: undo | gold", math.floor(L.gold))
    end
    function L.shopBuy(id)
        if not id or not ITEMS[id] then return end
        if not L.canShop() then
            log("shop: can't buy", ITEMS[id].name, "while the room has enemies")
            L.shopSay("You can only buy between fights: clear the room first"); return
        end
        L.snapshot()
        local res = L.buy(id)
        if res ~= 0 then table.remove(L.undo); log("shop: can't buy", ITEMS[id].name, res, "| gold", math.floor(L.gold)) end
        if res == 0 then
            SFX:Play(SoundEffect.SOUND_PURCHASE or SoundEffect.SOUND_COIN_SLOT, 0.8, 0, false, 1.0)
            L.shopSay(nil)
        elseif res == "full" then L.shopSay("Inventory full: sell one of your items first")
        elseif res == "gold" then L.shopSay("Not enough gold") end
    end
    function L.shopSell(i)
        if not (i and L.inv[i]) then return end
        L.snapshot()
        L.sell(i)
        if not L.inv[i] then L.invSel = nil end
    end
    function L.toggleShop()
        L.shopOpen = not L.shopOpen
        L.shopSay(nil)
        L.typing, L.invSel = false, nil
        if L.shopOpen then L.undo = {} end
        SFX:Play(SoundEffect.SOUND_PAPER_IN or SoundEffect.SOUND_MENU_FLIP_LIGHT or SoundEffect.SOUND_PENNYPICKUP, 0.5, 0, false, 1.0)
    end
    function L.closeShop() if L.shopOpen then L.toggleShop() end end
    -- Escape closes the shop instead of pausing (onInputAction asks this for Isaac's pause / menu-back actions).
    -- The press that closed it keeps the pause menu shut until Escape is let go.
    function LI.eatPause(action, hook)
        if action ~= ButtonAction.ACTION_PAUSE and action ~= ButtonAction.ACTION_MENUBACK then return nil end
        if L.shopOpen or L.escHeld then
            if L.shopOpen and Input.IsButtonPressed(Keyboard.KEY_ESCAPE, 0) then L.closeShop(); L.escHeld = true end
            if hook == InputHook.GET_ACTION_VALUE then return 0.0 end
            return false
        end
        return nil
    end
    -- while you type in the shop's search box, keys spell the search instead of casting (onInputAction)
    function LI.typing() return L.shopOpen and L.typing end
    -- Shop clicks. The window sends back the index of what was clicked; L.shopIdx says what that was:
    -- { "grid", id } an item in the list or a quick-buy panel, { "cls", n } class button, { "stat", key } stat filter,
    -- { "tree", id, key } a node of the build tree, { "into", id } builds-into row, { "inv", slot } your inventory.
    -- Click selects (an item becomes the build tree's root), double-click or right-click buys (sells your own items).
    function L.shopPick(e, buy)
        if not e then return end
        if e[1] == "cls" then L.cls = e[2]; return end
        if e[1] == "stat" then L.statOn[e[2]] = (not L.statOn[e[2]]) or nil; return end
        if e[1] == "inv" then
            if buy then L.shopSell(e[2]) else L.invSel = e[2]; local s = L.inv[e[2]]; if s then L.root, L.selKey = s.id, "" end end
            return
        end
        if e[1] == "tree" then L.selKey = e[3]
        else L.root, L.selKey = e[2], "" end
        if buy then L.shopBuy(e[2]) end
    end
    -- Raw keyboard reads for the search box. Everything else in the mod reads keys through Input, which is gated while
    -- you type so Q W E R, D, F and the item keys don't fire (Afterbirth+ lets mods replace Input's functions; if it
    -- refuses, typing still works and the log says so).
    L.rawTriggered, L.rawPressed = Input.IsButtonTriggered, Input.IsButtonPressed
    local okGate, errGate = pcall(function()
        Input.IsButtonPressed = function(b, ci) if L.typing and L.shopOpen and b >= 32 and b < 300 then return false end return L.rawPressed(b, ci) end
        Input.IsButtonTriggered = function(b, ci) if L.typing and L.shopOpen and b >= 32 and b < 300 then return false end return L.rawTriggered(b, ci) end
    end)
    if not okGate then log("shop: can't gate keys while typing:", tostring(errGate)) end
    local TYPE_KEYS = {}
    for c = 65, 90 do TYPE_KEYS[#TYPE_KEYS + 1] = { c, string.char(c + 32) } end
    for c = 48, 57 do TYPE_KEYS[#TYPE_KEYS + 1] = { c, string.char(c) } end
    TYPE_KEYS[#TYPE_KEYS + 1] = { 32, " " }
    TYPE_KEYS[#TYPE_KEYS + 1] = { 39, "'" }
    function LI.shopInput(player)
        if L.escHeld and not Input.IsButtonPressed(Keyboard.KEY_ESCAPE, 0) then L.escHeld = false end
        if L.shopOpen and not L.escHeld and Input.IsButtonTriggered(Keyboard.KEY_ESCAPE, 0) then L.closeShop(); L.escHeld = true end
        if L.shopOpen and L.typing then
            for _, k in ipairs(TYPE_KEYS) do
                if L.rawTriggered(k[1], 0) and #L.search < 24 then L.search = L.search .. k[2] end
            end
            if L.rawTriggered(Keyboard.KEY_BACKSPACE, 0) then L.search = L.search:sub(1, -2) end
            if L.rawTriggered(Keyboard.KEY_ENTER, 0) then L.typing = false end
        elseif not L.typing and Input.IsButtonTriggered(Keyboard.KEY_P, player.ControllerIndex) then L.toggleShop() end
        if not (native and native.shopevents) then return end
        local ev = { native.shopevents() }
        for i = 1, #ev - 1, 2 do
            local kind, idx = ev[i], ev[i + 1]
            if kind ~= 10 and kind ~= 2 and kind ~= 3 then L.typing = false end
            if kind == 1 then L.toggleShop()
            elseif kind == 5 then L.closeShop()
            elseif L.shopOpen and (kind == 2 or kind == 3) then L.typing = false; L.shopPick(L.shopIdx[idx], kind == 3)
            elseif L.shopOpen and kind == 4 and L.selId then L.shopBuy(L.selId)
            elseif L.shopOpen and kind == 6 then L.shopSell(L.invSel)
            elseif L.shopOpen and kind == 13 then L.shopPick({ "inv", idx + 1 }, false)
            elseif L.shopOpen and kind == 14 then log("shop: right-click sell, slot", idx + 1); L.shopSell(idx + 1)
            elseif L.shopOpen and kind == 7 then L.shopUndo()
            elseif L.shopOpen and kind == 8 then L.invert = not L.invert
            elseif L.shopOpen and kind == 9 then L.statOn = {}
            elseif L.shopOpen and kind == 10 then L.typing = true
            elseif L.shopOpen and kind == 11 then L.search, L.typing = "", false end
        end
    end
    -- the build tree of L.root, League's layout: the item on top, its recipe underneath, down to the basic items.
    -- Items you own are marked where League's recipe discount would use them (the same top-down search as L.plan).
    function L.drawTree()
        local avail = {}
        for _, s in ipairs(L.inv) do avail[s.id] = (avail[s.id] or 0) + 1 end
        L.selId = nil
        local function node(id, depth, parent, key, covered)
            local it = ITEMS[id]
            local owned = false
            if not covered and depth > 0 and (avail[id] or 0) > 0 then avail[id] = avail[id] - 1; owned = true end
            local cost = L.plan(id)
            local sel = key == (L.selKey or "")
            if sel then L.selId = id end
            local flags = (cost <= L.gold and 1 or 0) + (sel and 2 or 0) + (owned and 4 or 0) + (covered and 8 or 0)
            local i = native.shoptree(L.icon(id), cost, flags, depth, parent, it.name, L.tipBody(id, ">Cost: " .. cost))
            L.shopIdx[i] = { "tree", id, key }
            if depth < 3 then
                for n, c in ipairs(it.from or {}) do node(c, depth + 1, i, key .. "." .. n, covered or owned) end
            end
        end
        node(L.root, 0, -1, "", false)
        if not L.selId then L.selKey, L.selId = "", L.root end
    end
    function L.gridItem(id, panel)
        local it, cost = ITEMS[id], L.plan(id)
        local flags = (cost <= L.gold and 1 or 0) + (L.root == id and 2 or 0) + (L.has(id) and 4 or 0)
        local line = ">Cost: " .. cost .. (cost ~= it.cost and (" (" .. it.cost .. ", your components count)") or "")
        L.shopIdx[native.shopitem(L.icon(id), cost, flags, it.name, L.tipBody(id, line), panel or 0)] = { "grid", id }
    end
    function L.drawShop()
        if not (L.shopOpen and native.shop) then return end
        local msg = L.shopMsg
        if msg and Isaac.GetFrameCount() - (L.shopMsgT or 0) > 150 then msg, L.shopMsg = nil, nil end
        if not msg and not L.canShop() then msg = "Fight going on: you can buy once the room is clear" end
        native.shop(msg or "", L.search, L.typing and 1 or 0, (L.invert and 1 or 0) + (#L.undo > 0 and 2 or 0) + (L.invSel and L.inv[L.invSel] and 4 or 0))
        L.shopIdx = {}
        for n, c in ipairs(L.CLASSES) do L.shopIdx[native.shopfilter(0, n - 1, n == L.cls and 1 or 0, c[3])] = { "cls", n } end
        for n, f in ipairs(L.STATF) do L.shopIdx[native.shopfilter(1, n - 1, L.statOn[f[1]] and 1 or 0, f[2])] = { "stat", f[1] } end
        local first, last, step = 1, #L.GROUPS, 1
        if L.invert then first, last, step = #L.GROUPS, 1, -1 end
        for g = first, last, step do
            local grp = L.GROUPS[g]
            local ids = {}
            for id, it in pairs(ITEMS) do if grp[2][L.tier(id)] and L.shows(id) then ids[#ids + 1] = id end end
            table.sort(ids, function(x, y) return ITEMS[x].cost < ITEMS[y].cost or (ITEMS[x].cost == ITEMS[y].cost and x < y) end)
            if #ids > 0 then
                native.shopsection(grp[1])
                for _, id in ipairs(ids) do L.gridItem(id) end
            end
        end
        -- quick-buy panels on the left (only the ones this mod sells)
        for _, id in ipairs(L.QUICK_CONS) do if ITEMS[id] then L.gridItem(id, 1) end end
        for _, id in ipairs(L.QUICK_BOOTS) do if ITEMS[id] then L.gridItem(id, 2) end end
        -- your inventory (League's inventory panel); right-click sells, Sell sells the picked one
        for i = 1, 6 do
            local s = L.inv[i]
            if s then
                local it = ITEMS[s.id]
                local back = math.floor(it.cost * (it.sell or 0.7))
                L.shopIdx[native.shopinv(i - 1, L.icon(s.id), (L.invSel == i) and 2 or 0, it.stack and s.stacks or 0, it.name,
                    L.tipBody(s.id, ">Sells for " .. back .. " (right-click)"))] = { "inv", i }
            end
        end
        if not (L.root and ITEMS[L.root]) then return end
        for _, id in ipairs(L.INTO[L.root] or {}) do
            local cost = L.plan(id)
            local i = native.shopinto(L.icon(id), (cost <= L.gold and 1 or 0) + (L.has(id) and 4 or 0), ITEMS[id].name,
                L.tipBody(id, ">Cost: " .. cost))
            L.shopIdx[i] = { "into", id }
        end
        L.drawTree()
        local it, cost = ITEMS[L.selId], L.plan(L.selId)
        local body = L.tipBody(L.selId, cost ~= it.cost and (">Full price " .. it.cost .. ", your components count") or nil)
        native.shopsel(L.icon(L.selId), it.name, body, cost, (cost <= L.gold and L.canShop()) and 1 or 0, "")
    end

    ------------------------------------------------------------------------------------------------
    -- Drawing: the inventory, the shop, gold numbers, tooltips
    ------------------------------------------------------------------------------------------------
    function L.statLines(it)
        local out = {}
        for _, sn in ipairs(L.STAT_NAMES) do
            local v = it.stats[sn[1]]
            if v then
                local shown = sn[3] and math.floor(v * sn[3] + 0.5) or v
                out[#out + 1] = ">" .. shown .. (sn[3] and "" or " ") .. sn[2]
            end
        end
        return out
    end
    function L.tipBody(id, priceLine)
        local it = ITEMS[id]
        local lines = L.statLines(it)
        if it.text then lines[#lines + 1] = it.text end
        if priceLine then lines[#lines + 1] = priceLine end
        return table.concat(lines, "\n")
    end
    function LI.draw(player)
        if not native or not native.item then return end
        -- inventory
        native.gold(math.floor(L.gold))
        for i = 1, 6 do
            local s = L.inv[i]
            if s then
                local it = ITEMS[s.id]
                local flags = (it.active and (s.cd or 0) <= 0) and 1 or 0
                local cd, cdMax = (s.cd or 0) / FPS, it.cd or 1
                local count = it.stack and s.stacks or 0
                if L.slotCd then cd, cdMax = L.slotCd(s); count = L.counter(s) end   -- passives' cooldowns and stacks
                native.item(i - 1, L.icon(s.id), cd, cdMax, count, flags, it.active and tostring(i) or "")
                native.itemtip(i - 1, it.name, L.tipBody(s.id, ">Sells for " .. math.floor(it.cost * (it.sell or 0.7)) .. " (right-click)"))
            else
                native.item(i - 1, "", 0, 1, 0, 0, "")
            end
        end
        L.drawShop()
        -- gold popping up from kills and clears, League's yellow "+20"
        local now = Isaac.GetFrameCount()
        for i = #L.texts, 1, -1 do
            local t = L.texts[i]
            local age = (now - t.t0) / 60
            if age > 1.2 then table.remove(L.texts, i)
            else
                local p = Isaac.WorldToScreen(t.pos)
                local a = math.min(1, 2 * (1.2 - age))
                if t.white then native.text(p.X, p.Y - 30 - age * 12, t.s, 8, 1, 1, 1, a)
                else native.text(p.X, p.Y - 20 - age * 14, t.s, 8, 1, 0.84, 0.25, a) end
            end
        end
        if L.drawRings and native.ground then L.drawRings(native, player, screenScale) end   -- auras and areas
    end

    ------------------------------------------------------------------------------------------------
    -- Run start / save
    ------------------------------------------------------------------------------------------------
    function LI.start(continued, t)
        L.inv, L.rooms, L.levelKey, L.texts, L.fightGold = {}, {}, nil, {}, 0
        if L.resetEffects then L.resetEffects() end
        L.gold, L.glory, L.slay = 500, 0, 0
        if continued and t and t.gold then
            L.gold, L.glory, L.slay = t.gold, t.glory or 0, t.slay or 0
            for k in pairs(L.P or {}) do L.P[k] = t["p" .. k] or 0 end   -- Heartsteel's health, Rod of Ages' stacks...
            for i = 1, 6 do
                local id = t["i" .. i]
                if id and ITEMS[id] then L.inv[#L.inv + 1] = { id = id, cd = 0, stacks = t["n" .. i] or 0 } end
            end
        end
        LI.changed = true
    end
    function LI.save(t)
        t.gold, t.glory, t.slay = math.floor(L.gold), L.glory or 0, L.slay or 0
        for k, v in pairs(L.P or {}) do t["p" .. k] = string.format("%.2f", v) end
        for i, s in ipairs(L.inv) do t["i" .. i] = s.id; t["n" .. i] = s.stacks or 0 end
    end
    -- Without mod/league_effects.lua (no native layer to load it) the kits still ask these: items are then only stats
    ;(function()
        local function same(v) return function() return v end end
        for v, names in pairs({ [1] = "healMult amp adMult manaRegenMult costMult shieldMult sizeMult", [0] = "itemMana bonusRange magicShield",
                [false] = "blockHit frozen dashing onSelfHeal onHit onCc absorbed afterDamage onAutoHit onSelfShield onPlayerDeath useActive" }) do
            for n in names:gmatch("%a+") do LI[n] = same(v) end
        end
        function LI.autoDamage(_, _, dmg) return dmg end
        function LI.mitigate(_, dmg) return dmg end
        function LI.beforeDamage(_, dmg) return dmg end
        function LI.bonusAd() return LI.stat("ad") end
        function LI.ap(bonusAd, extra) return bonusAd + extra end
        function LI.haste() return math.max(0.7, 1 + (LI.stat("ah") + (S.II and S.II.haste() or 0)) / 100) end   -- cd * 100 / (100 + AH)
        local N = IsaacLeagueNative
        if not (N and N.include) then return end
        local chunk, err = N.include("league_effects.lua")
        local ok = false
        if chunk then
            ok, err = pcall(chunk, { L = L, LI = LI, ITEMS = ITEMS, T = S.T, S = S, A = A, H = H, BASE = BASE, C = C, FPS = FPS,
                DMG_PER_LEAGUE = DMG_PER_LEAGUE, frames = frames, lu = lu, log = log, kit = kit, ad = ad, maxHp = maxHp, heal = heal,
                validTarget = validTarget, enemiesNear = enemiesNear, isChampion = isChampion, getPlayer = getPlayer,
                damageNumber = damageNumber, addCallback = addCallback, gainXp = gainXp, xpToNext = xpToNext })
        end
        if not ok then log("ERROR loading league_effects.lua", err) end
    end)()
    LI.plan, LI.buy, LI.sell, LI.addGold = L.plan, L.buy, L.sell, L.addGold
    if L.useActive then LI.useActive = L.useActive end
end

local function onRender()
    local player = getPlayer()
    if player == nil then return end
    local on = isAatrox(player)
    if on ~= lastAatroxState then
        lastAatroxState = on
        log("League controls", on and "ON" or "OFF", "| champion =", CHAMP, "| player type =", player:GetPlayerType(),
            "| Aatrox id =", AATROX, "| forced =", forceChamp)
    end
    if on and SFX:IsPlaying(SoundEffect.SOUND_ISAACDIES) then
        -- Isaac's death scream: a champion dies with League's sounds instead. A death that didn't come through the
        -- damage callback (no S.dying yet) still gets them here.
        SFX:Stop(SoundEffect.SOUND_ISAACDIES)
        if not S.dying then S.deathSounds(); S.dying = Isaac.GetFrameCount() end
    end
    if native and native.hudroom then native.hudroom(on) end   -- rooms are drawn higher, clear of the League HUD
    if native and on then
        if game:IsPaused() then return end
        -- a continued run renders its room under the loading screen before MC_POST_GAME_STARTED (and MC_POST_NEW_LEVEL
        -- doesn't fire for it): the HUD and champion flashed over the loading screen. Nothing until the run has started.
        if not runStarted then return end
        local gf = game:GetFrameCount()
        if gf ~= S.renderGameFrame then S.renderGameFrame, S.stalledRenders = gf, 0
        else S.stalledRenders = (S.stalledRenders or 0) + 1 end
        -- Isaac updates at 30 per second and renders at 60, so one render without a new game frame is normal; three
        -- in a row means the game stopped (loading screen or boss intro). Waiting longer drew him over the screen.
        if S.stalledRenders > 2 then return end
        -- a new floor fades in from the loading screen while the room already updates: stay hidden for that
        if S.levelFade then
            if game:GetRoom():GetFrameCount() < 20 then return end
            S.levelFade = nil
        end
        -- Isaac's loading screens (the floor-to-floor nightmare and the run's start) don't draw the room, so Isaac's
        -- own player isn't rendered: no MC_POST_PLAYER_RENDER this frame means the champion and HUD stay hidden too.
        -- Except while he blinks after a hit: Isaac skips the player's render on alternate frames then, and hiding on
        -- those frames made the champion and the whole HUD flicker. S.hurtFrame is set by the damage callback.
        local rendered = S.playerRendered
        S.playerRendered = false
        local blinking = Isaac.GetFrameCount() - (S.hurtFrame or -1e9) < 150   -- 2.5 s, longer than Isaac's i-frames
        -- (while he spawns in, Isaac's player is made invisible on purpose: its round shadow would show alone)
        -- (never while dying: Isaac's death plays as an extra animation with the controls off, and these checks
        -- hid the champion for it, so he vanished instead of playing League's death clip: Ryan, 2026-12-13)
        local dying = S.dying ~= nil
        if S.playerRenderSeen and not rendered and not blinking and not S.hidIsaac and not dying then return end
        if not player.Visible and not S.hidIsaac and not dying then return end
        -- Floor transitions: the game keeps updating for about a second while the loading screen fades in, with Isaac's
        -- own sprite playing its trapdoor / beam animation. Hide the champion and HUD for that whole stretch.
        local spr = player:GetSprite()
        for _, a in ipairs({"Trapdoor", "LightTravel", "TeleportUp", "TeleportDown"}) do
            if spr:IsPlaying(a) then S.inTransition = true end
        end
        -- the champion's anm2 may not name those animations: Isaac also takes control away while it falls or rises
        -- (only while it lasts: the run's first room can also start with controls off for a moment)
        if not player.ControlsEnabled and not player:IsExtraAnimationFinished() and not dying then return end
        if S.inTransition then return end   -- stays hidden until the next room starts (newRoom clears it)
        if native.screen then   -- Isaac's screen size in points: lets the model start in the right place
            local ok, w, h = pcall(function()
                local room = game:GetRoom()
                local o = room:WorldToScreenPosition(Vector(0, 0)) - room:GetRenderScrollOffset() - game.ScreenShakeOffset
                return (o.X + 60 * 26 / 40) * 2 + 13 * 26, (o.Y + 140 * 26 / 40) * 2 + 7 * 26
            end)
            if ok then native.screen(w, h) end
        end
        S.camera(player)
        drawModel(player)
        drawIndicators(player)
        drawUnitBars(player)
        drawHud(player)
        LI.draw(player)   -- item stands, inventory, gold
        return
    end
    Isaac.RenderText("IsaacLeague: Aatrox id " .. AATROX .. ", you are type " .. player:GetPlayerType()
        .. (on and " [Aatrox controls]" or ""), 50, 30, 1, 1, 1, 0.6)
    Isaac.RenderText(native and native.status() or "native layer not installed (sprites)", 50, 42, 1, 1, 1, 0.6)
    if not on then return end
    local m = Isaac.WorldToRenderPosition(Input.GetMousePosition(true))
    Isaac.RenderText("+", m.X - 3, m.Y - 6, 1, 0.3, 0.3, 1)
    local function cdText(key, cd, extra)
        if cd > 0 then return key .. " " .. string.format("%.1f", cd / FPS) end
        return key .. (extra or "") .. " ready"
    end
    local q = A.Q.window > 0 and ("Q" .. A.Q.stage .. " " .. string.format("%.1f", A.Q.window / FPS) .. "s left")
        or cdText("Q", A.Q.cd, A.Q.stage > 1 and A.Q.stage or "")
    local r = A.R.active > 0 and ("R " .. string.format("%.1f", A.R.active / FPS) .. "s on") or cdText("R", A.R.cd)
    local p = passiveReady() and "Passive ready" or ("Passive " .. string.format("%.1f", A.P.cd / FPS))
    Isaac.RenderText(q .. "   " .. cdText("W", A.W.cd) .. "   " .. cdText("E", A.E.cd) .. "   " .. r, 120, 236, 1, 0.85, 0.75, 1)
    Isaac.RenderText(p .. "   HP " .. math.floor(H.hp) .. "   level " .. charLevel(),
        120, 248, 1, 0.5, 0.5, 0.9)
end
addCallback(ModCallbacks.MC_POST_RENDER, onRender, "render")

----------------------------------------------------------------------------------------------------
-- Lifecycle and debug command
----------------------------------------------------------------------------------------------------
-- Only League champions: Afterbirth+ can't take the vanilla characters off the select wheel (the list is built into
-- the game), so a NEW run started with one of them is restarted as Aatrox. Toggle with the `autoaatrox` console
-- command (saved). Continued runs are left alone.
local autoAatrox = true
local pendingRestart = false

-- Save data: "key=value;..." with the auto-start setting and this run's level, XP, ranks and HP
local function readSave()
    local t = {}
    if Isaac.HasModData and not Isaac.HasModData(mod) then return t end
    for k, v in string.gmatch(Isaac.LoadModData(mod) or "", "(%w+)=([%-%d%.]+)") do t[k] = tonumber(v) end
    return t
end

local function loadSettings()
    local t = readSave()
    autoAatrox = t.novanilla ~= 0
    if t.lvol then S.leagueVol = math.max(0, math.min(2, t.lvol / 100)) end
end

runStarted = false   -- true between MC_POST_GAME_STARTED and leaving the run (global: used above too)
local function saveSettings() saveRun() end

-- What a kit gathers for the whole run (Nasus's stacks, Kha'Zix's evolutions): hooks.keep names those fields of its
-- state K.p, hooks.keeping(T, p) runs before a save and hooks.kept(T, p) after a continue put them back (lasting
-- buffs, spell ranges). Saved as "kit:<champion>:<path>~<type><value>,..." (no "=", so readSave skips it).
function S.packKit()
    local hooks = KITS[CHAMP] and KITS[CHAMP].def and KITS[CHAMP].def.hooks
    if not (hooks and hooks.keep and A.K) then return "kit:" end
    local out = {}
    local function put(path, v)
        local ty = type(v)
        if ty == "table" then
            for k, x in pairs(v) do put(path .. "/" .. (type(k) == "number" and "#" or "") .. k, x) end
        elseif ty == "number" or ty == "boolean" or ty == "string" then
            out[#out + 1] = path .. "~" .. ty:sub(1, 1) .. tostring(v)
        end
    end
    if hooks.keeping then hooks.keeping(S.T, A.K.p) end
    for _, f in ipairs(hooks.keep) do put(f, A.K.p[f]) end
    return "kit:" .. CHAMP .. ":" .. table.concat(out, ",")
end
function S.unpackKit()
    local hooks = KITS[CHAMP] and KITS[CHAMP].def and KITS[CHAMP].def.hooks
    local champ, body = (Isaac.LoadModData(mod) or ""):match("kit:(%w+):([^;]*)")
    if not (hooks and hooks.keep and A.K) or champ ~= CHAMP then return end
    local p, fresh = A.K.p, {}
    for path, ty, v in body:gmatch("([^,~]+)~(%a)([^,]*)") do
        if ty == "n" then v = tonumber(v) elseif ty == "b" then v = v == "true" end
        local at_, key = p, nil
        for part in path:gmatch("[^/]+") do
            if key ~= nil then
                local sub = at_[key]
                if type(sub) ~= "table" or not fresh[sub] then   -- the saved table replaces the kit's starting one
                    sub = {}
                    at_[key], fresh[sub] = sub, true
                end
                at_ = at_[key]
            end
            key = part:sub(1, 1) == "#" and tonumber(part:sub(2)) or part
        end
        at_[key] = v
    end
    if hooks.kept then
        local ok, err = pcall(hooks.kept, S.T, p)
        if not ok then log("ERROR in hooks.kept", CHAMP, err) end
    end
    log("continued kit:", body)
end

function saveRun()
    local t = { novanilla = autoAatrox and 1 or 0, lvol = math.floor(S.leagueVol * 100 + 0.5), level = A.level, xp = math.floor(A.xp), rq = A.rank.Q,
                rw = A.rank.W, re = A.rank.E, rr = A.rank.R, hp = math.floor(H.hp), shield = math.floor(H.shield),
                lostmax = math.floor(H.lostMax or 0) }
    LI.save(t)   -- gold and League items
    local parts = { S.packKit() }
    for k, v in pairs(t) do parts[#parts + 1] = k .. "=" .. v end
    Isaac.SaveModData(mod, table.concat(parts, ";"))
end

local function loadRun()
    local t = readSave()
    if not t.level then return end
    A.level, A.xp = t.level, t.xp or 0
    A.rank = { Q = t.rq or 0, W = t.rw or 0, E = t.re or 0, R = t.rr or 0 }
    H.lostMax = t.lostmax or 0
    S.unpackKit()   -- before the health: some stacks raise the maximum
    H.hp, H.shield = t.hp or maxHp(nil), t.shield or 0
    log("continued run: level", A.level, "ranks", A.rank.Q, A.rank.W, A.rank.E, A.rank.R, "hp", H.hp)
end

addCallback(ModCallbacks.MC_POST_NEW_ROOM, function()
    reset()
    S.path, mini.frame, S.xpWasClear = nil, -99, nil   -- xpWasClear: a room already clear on entry pays no clear XP
    S.cam.look = nil   -- Isaac's camera until the champion is drawn in this room (S.camera then starts it on him)
    if IsaacLeagueNative and IsaacLeagueNative.camlook then IsaacLeagueNative.camlook() end
    -- Isaac enters the first room before MC_POST_GAME_STARTED, so on a continue this would overwrite the save with a
    -- fresh level 1 kit before loadRun reads it: only save once the run has started.
    if runStarted and isAatrox(getPlayer()) then saveRun() end
    -- an E still dashing when the room changed (dashed through a door) must hand back his grid collision: zeroing
    -- the dash alone left him on GRIDCOLL_WALLS, walking over rocks for the rest of the run (Ryan 2026-12-18)
    local pl = getPlayer()
    if CHAMP == "aatrox" and A.E.dash > 0 and pl then
        pl.GridCollisionClass = S.groundColl(pl, A.E.gridColl or EntityGridCollisionClass.GRIDCOLL_GROUND)
        pl.EntityCollisionClass = A.E.entColl or EntityCollisionClass.ENTCOLL_ALL
    end
    A.W.missile, A.W.tethered, A.W.pull, A.hops, A.E.dash, A.Q.windup = nil, nil, nil, {}, 0, 0
    local k = KITS[CHAMP]
    if k and k.newRoom and not k.newRoomLate then k.newRoom(getPlayer()) end
    S.inTransition = false
    LI.newRoom()   -- League gold on boss clears
    S.action, S.swing = nil, nil
    FXL = {}
    clearVfx()
    if S.II then S.II.newRoom() end
    if k and k.newRoom and k.newRoomLate then k.newRoom(getPlayer()) end   -- after the clear: Pyke remakes camouflage's look
    A.P.readyFx, A.P.activateFx, A.R.speedFx = nil, nil, nil   -- cleared with the room's effects; the kit remakes them
end, "newRoom")
addCallback(ModCallbacks.MC_POST_NEW_LEVEL, function() S.levelFade, S.travel = true, nil end, "newLevel")   -- see onRender
addCallback(ModCallbacks.MC_POST_GAME_STARTED, function(_, continued)
    local raw = resolveAatrox()
    local player = getPlayer()
    isAatrox(player)   -- picks CHAMP from the character
    reset()
    resetKit()
    S.action, S.travel = nil, nil
    H.lostMax, H.lastMaxHearts = 0, nil
    H.hp, H.shield, H.buffer, H.dead = maxHp(nil), 0, 0, false
    loadSettings()
    if continued then loadRun(); S.levelFade = true else S.greet, S.spawnWait, S.hideModel = 20, 1, true end   -- levelFade: see onRender
    -- Isaac's round ground shadow would show from the first drawn frame (before MC_POST_UPDATE hides him): hide it now
    if not continued and isAatrox(player) then player.Visible, S.hidIsaac = false, true end
    LI.start(continued, continued and readSave() or nil)
    runStarted = true
    if not continued and isAatrox(player) then saveRun() end   -- the last run's progress is gone from the save at once
    log("game started: continued =", continued, "| GetPlayerTypeByName('Aatrox') =", raw,
        "| Aatrox id used =", AATROX, "| champions =", #ROSTER, "| champion =", CHAMP, "| player type =", player:GetPlayerType(),
        "| autoaatrox =", autoAatrox)
    if AATROX < 0 then
        log("Aatrox character not registered: content/players.xml was not loaded or was rejected")
    end
    if autoAatrox and not continued and AATROX >= 0 and player:GetPlayerType() < PlayerType.NUM_PLAYER_TYPES then
        pendingRestart = true   -- run the command next frame, not from inside the start callback
    end
end, "gameStarted")

addCallback(ModCallbacks.MC_PRE_GAME_EXIT, function()
    if runStarted and isAatrox(getPlayer()) then saveRun() end
    runStarted = false
end, "gameExit")

-- League's camera (native camlook): unlocked by default, it stays where it is while he walks; pushing the mouse
-- against the window's edge pans it (to look and aim far: Xerath's R), Space held centres it on him (Space still uses
-- Isaac's active item), Y locks it to him. Isaac only scrolls in big rooms, so in a one-screen room it does nothing.
S.cam = { locked = false, pan = 12 }   -- pan: world px per render frame (~720 px/s, about League's edge-pan speed)
function S.camera(player)
    local N = IsaacLeagueNative
    if not (N and N.camlook) then return end
    local C_ = S.cam
    local room = game:GetRoom()
    local roomId = game:GetLevel():GetCurrentRoomIndex() .. ":" .. room:GetDecorationSeed()
    if C_.room ~= roomId or not C_.look then C_.room, C_.look = roomId, player.Position end   -- a new room starts on him
    if Input.IsButtonTriggered(Keyboard.KEY_Y, player.ControllerIndex) then
        C_.locked = not C_.locked
        log("camera", C_.locked and "locked to the champion" or "unlocked")
    end
    if C_.locked or Input.IsButtonPressed(Keyboard.KEY_SPACE, player.ControllerIndex) then
        C_.look = player.Position
    elseif N.mouseedge and not game:IsPaused() then
        local dx, dy = N.mouseedge()
        if dx ~= 0 or dy ~= 0 then
            local tl, br = room:GetTopLeftPos(), room:GetBottomRightPos()
            local p = C_.look + Vector(dx, dy) * C_.pan
            C_.look = Vector(math.max(tl.X, math.min(br.X, p.X)), math.max(tl.Y, math.min(br.Y, p.Y)))
        end
    end
    N.camlook(C_.look.X, C_.look.Y)
end

function S.hidden() return S.hideModel or (S.hideUntil ~= nil and game:GetFrameCount() < S.hideUntil) end

addCallback(ModCallbacks.MC_POST_UPDATE, function()
    do
        local player = getPlayer()
        if player and isAatrox(player) then S.roomClearXp(player) end
    end
    do   -- camera notes for a League-style free camera later: in big rooms (the only ones Isaac's camera moves in),
        -- log where Isaac's camera is next to where the champion is, a few times a room
        local room = game:GetRoom()
        local player = getPlayer()
        if player and room:GetRoomShape() >= 4 and room:GetFrameCount() % 30 == 0 and room:GetFrameCount() <= 150 then
            local o, sp = room:GetRenderScrollOffset(), Isaac.WorldToScreen(player.Position)
            local tl, br = room:GetTopLeftPos(), room:GetBottomRightPos()
            log(string.format("camera: shape %d scroll %.1f,%.1f player %.1f,%.1f on screen %.1f,%.1f room %.0f,%.0f-%.0f,%.0f",
                room:GetRoomShape(), o.X, o.Y, player.Position.X, player.Position.Y, sp.X, sp.Y, tl.X, tl.Y, br.X, br.Y))
        end
    end
    do   -- sound check: log each of Isaac's own sounds (enemies, bosses, pickups, doors) the first time it plays this
        -- session, so the log shows whether they play at all next to the League ones (sounds "too quiet to hear")
        if Isaac.GetFrameCount() % 3 == 0 and (S.isaacSndLogged or 0) < 80 then
            if not S.isaacSndNames then
                S.isaacSndNames, S.isaacSndSeen = {}, {}
                for k, v in pairs(SoundEffect) do if type(v) == "number" then S.isaacSndNames[v] = k end end
            end
            for id = 1, SoundEffect.NUM_SOUND_EFFECTS - 1 do
                if not S.isaacSndSeen[id] and SFX:IsPlaying(id) then
                    S.isaacSndSeen[id], S.isaacSndLogged = true, (S.isaacSndLogged or 0) + 1
                    log("isaac sound", id, S.isaacSndNames[id] or "?", "| League volume", S.leagueVol)
                end
            end
        end
    end
    if S.II then   -- Isaac's items: Epic Fetus strikes, shooting familiars
        local player = getPlayer()
        if player and isAatrox(player) then S.II.tick(player) end
    end
    do   -- spawning in: Isaac's own body and round shadow stay hidden with the model
        local player = getPlayer()
        -- (also while a fresh run's floor fades in: the model waits for that, so the shadow must too, or it showed,
        -- vanished, came back for a moment and only then did the champion appear)
        if player and isAatrox(player) and (S.hidden() or (S.spawnWait and S.levelFade)) then player.Visible, S.hidIsaac = false, true
        elseif S.hidIsaac then S.hidIsaac = nil; if player then player.Visible = true end end
    end
    if S.spawnWait then   -- a fresh run: spawn in on its first update (the kit and the model are set up by then)
        S.spawnWait = S.spawnWait - 1
        -- the DLL loads the model and its effects on the first frame it draws: wait for them (at most 2 s), or the
        -- arrival beam has nothing to play from
        local nat = IsaacLeagueNative
        -- and for the floor's fade-in (S.levelFade, see onRender): the model stays hidden through it, so a beam landing
        -- earlier left him invisible for a moment after it
        local waiting = ((nat and nat.ready and not nat.ready()) or S.levelFade) and S.spawnWait > -60
        if S.spawnWait <= 0 and not waiting then
            S.spawnWait = nil
            local player = getPlayer()
            if isAatrox(player) then S.spawnIn(player) end
        end
    end
    if S.greet then
        S.greet = S.greet - 1
        if S.greet <= 0 then
            S.greet = nil
            if isAatrox(getPlayer()) then vo(kit().greet or ("vo_" .. cname() .. "_FirstEncounter3DGeneral")) end
        end
    end
    if pendingRestart then
        pendingRestart = false
        log("restarting as Aatrox: restart", AATROX)
        log("restart returned:", Isaac.ExecuteCommand("restart " .. AATROX))
    end
end, "postUpdate")

addCallback(ModCallbacks.MC_EXECUTE_CMD, function(_, cmd, params)
    -- Never return the reply: Afterbirth+ converts a string returned from MC_EXECUTE_CMD with lua_tolstring on the
    -- wrong stack slot and crashes (isaac-ng.exe RVA 0x1dc73d). print() shows it in the console instead.
    local function say(msg) print(msg); log(msg) end
    log("console command:", cmd, params)
    if KITS[cmd] then
        forceChamp = forceChamp ~= cmd and cmd or nil
        reset()
        say(cmd .. " controls " .. (forceChamp and "on" or "off"))
    elseif cmd == "sndtest" then   -- sndtest <League sound name>: play it and report its id
        local name = params ~= "" and params or "sfx_Aatrox_AatroxQ1_OnCast_all"
        local id = play(name)
        say(name .. " -> id " .. tostring(id) .. ", playing " .. tostring(id and S.sndPlaying(id)))
    elseif cmd == "leaguevol" then   -- leaguevol 40: League sounds and voice at 40% (Isaac's own sounds unchanged)
        local v = tonumber(params)
        if v then S.leagueVol = math.max(0, math.min(2, v / 100)); saveSettings() end
        say("League sound volume " .. math.floor(S.leagueVol * 100 + 0.5) .. "%")
    elseif cmd == "campitch" then   -- tune the model camera's elevation live: campitch 56 (no number: back to default)
        if native and native.camera then native.camera(tonumber(params)) end
        say("model camera pitch " .. (tonumber(params) and params or "default"))
    elseif cmd == "aatroxxp" then
        gainXp(getPlayer(), tonumber(params) or 280)
        say("Aatrox level " .. A.level)
    elseif cmd == "autoaatrox" then
        autoAatrox = not autoAatrox
        saveSettings()
        say("Auto-start as Aatrox " .. (autoAatrox and "on" or "off"))
    end
end, "command")
