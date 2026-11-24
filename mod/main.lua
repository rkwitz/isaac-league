-- Isaac League: entry point. Afterbirth+ Lua API only (see tools/LuaDocs in the Isaac install).
--
-- Aatrox with League controls and his kit (Q W E R + passive).
--   Right-click ground   move there (hold to keep following the cursor)
--   Right-click enemy    walk into range and auto-attack it
--   Q / W / E (hold, release) abilities aimed at the cursor; R casts on press
--   S                    stop
--   D / F                bomb / card-pill (were E / Q)
--   hold Backspace       restart (was R)
--   Space, Ctrl          active item, drop (unchanged)
--   WASD, arrows         ignored (League keys)
-- Debug console: `aatrox` toggles Aatrox controls on whatever character you're playing.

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
    damageScale = 2.0,              -- every blade hit x this: Aatrox swings ~1/s where Isaac fires ~3 tears/s, so a
                                    -- level 1 auto (60 AD) does 7, enough to kill flies and spiders in one hit
    modelScale = 1.3,               -- draw the model this much bigger than League's proportions (ranges unchanged)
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
local AATROX = -1
local function resolveAatrox()
    local id = Isaac.GetPlayerTypeByName("Aatrox")
    AATROX = (id ~= nil and id >= PlayerType.NUM_PLAYER_TYPES) and id or -1
    return id
end
log("main.lua loaded; GetPlayerTypeByName('Aatrox') at load =", resolveAatrox())
local forceAatrox = false                              -- set by the `aatrox` console command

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
    if S.marker and S.marker:Exists() then S.marker:Remove() end
    S.marker, S.markerTimer = nil, 0
end

local function getPlayer()
    return Isaac.GetPlayer(0)
end

local function isAatrox(player)
    if player == nil then return false end
    return forceAatrox or (AATROX >= 0 and player:GetPlayerType() == AATROX)
end

----------------------------------------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------------------------------------
local function isFire(e) return e.Type == EntityType.ENTITY_FIREPLACE and e.HitPoints > 1 end

-- Breakable terrain (poop, TNT) as an attack target: a small stand-in with the entity methods the kit uses.
local BREAKABLE = { [GridEntityType.GRID_POOP] = true, [GridEntityType.GRID_TNT] = true }
local function gridTarget(index)
    local room = game:GetRoom()
    local g = room:GetGridEntity(index)
    if not g or not BREAKABLE[g:GetType()] then return nil end
    local t = { isGrid = true, index = index, Position = room:GetGridPosition(index), Size = 14, MaxHitPoints = 1,
                HitPoints = 1, Velocity = Vector(0, 0), Type = -1 }
    function t:Exists()
        local gg = game:GetRoom():GetGridEntity(self.index)
        return gg ~= nil and gg.CollisionClass ~= GridCollisionClass.COLLISION_NONE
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

local function validTarget(e)
    if e == nil then return false end
    if e.isGrid then return e:Exists() end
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
    if best then return best end
    -- poop and TNT can be attacked like in Isaac (tears break them)
    local room = game:GetRoom()
    local i = room:GetGridIndex(pos)
    if i >= 0 then return gridTarget(i) end
    return nil
end

-- Melee can't swing through walls or rocks: the line to the target must be clear (pits are fine).
local function lineOfSight(from, t)
    local room = game:GetRoom()
    local d = t.Position - from
    local len = d:Length()
    local stop = len - (t.Size or 10) - 8
    local targetCell = t.isGrid and t.index or room:GetGridIndex(t.Position)
    local n = math.ceil(len / 8)
    for k = 1, n do
        local along = len * k / n
        if along > stop then break end
        local i = room:GetGridIndex(from + d * (k / n))
        if i ~= targetCell then
            local c = room:GetGridCollision(i)
            if c == GridCollisionClass.COLLISION_SOLID or c == GridCollisionClass.COLLISION_WALL
                or c == GridCollisionClass.COLLISION_OBJECT then return false end
        end
    end
    return true
end

local function showMarker(pos)
    S.clickPos, S.clickTime = pos, Isaac.GetTime and Isaac.GetTime() or 0
    S.clickFrame = game:GetFrameCount()
    if IsaacLeagueNative then return end   -- the native overlay draws League's green arrows
    if S.marker and S.marker:Exists() then S.marker:Remove() end
    S.marker = Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.TARGET, 0, pos, Vector(0, 0), nil)
    S.markerTimer = C.markerFrames
end

local autoReach   -- defined with the passive below

----------------------------------------------------------------------------------------------------
-- Pathfinding, like League's click-to-move: A* over the room's grid around rocks, pits, poop and blocks
-- (flying only walls stop him), then the path is pulled tight so he walks straight lines between corners.
----------------------------------------------------------------------------------------------------
-- Cells that hurt: spikes (flying passes over them) and lit fireplaces (they burn flyers too). Refreshed per plan.
local hazard = {}
local function refreshHazards(room)
    hazard = {}
    for i = 0, room:GetGridSize() - 1 do
        local g = room:GetGridEntity(i)
        if g then
            local t = g:GetType()
            if t == GridEntityType.GRID_SPIKES or t == GridEntityType.GRID_SPIKES_ONOFF then hazard[i] = "spikes" end
        end
    end
    for _, e in ipairs(Isaac.FindByType(EntityType.ENTITY_FIREPLACE, -1, -1, false, false)) do
        if e.HitPoints > 1 then hazard[room:GetGridIndex(e.Position)] = "fire" end
    end
end

local function blocked(room, i, flying)
    if i < 0 or i >= room:GetGridSize() then return true end
    local hz = hazard[i]
    if hz == "fire" or (hz == "spikes" and not flying) then return true end
    local c = room:GetGridCollision(i)
    if c == GridCollisionClass.COLLISION_NONE or c == GridCollisionClass.COLLISION_WALL_EXCEPT_PLAYER then return false end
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
    for i = 0, n do
        local p = a + d * (i / n)
        if blocked(room, room:GetGridIndex(p), flying)
            or blocked(room, room:GetGridIndex(Vector(p.X + px, p.Y + py)), flying)
            or blocked(room, room:GetGridIndex(Vector(p.X - px, p.Y - py)), flying) then
            return false
        end
    end
    return true
end

local function findPath(room, from, to, flying)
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
                        if g[n] == nil or ng < g[n] then
                            if g[n] == nil then open[#open + 1] = n end
                            g[n], f[n], came[n] = ng, ng + h(n), cur
                        end
                    end
                end
            end
        end
    end
    if not found then return nil end
    local cells, c = {}, goal
    while c ~= start do table.insert(cells, 1, c); c = came[c] end
    local path = {}
    for _, i in ipairs(cells) do path[#path + 1] = room:GetGridPosition(i) end
    if exact then path[#path] = to end
    if #path == 0 then path[1] = to end
    return path
end

-- next point to walk toward on the way to `goal`, re-planning when the goal moves or he gets stuck
local function followPath(player, goal)
    local room = game:GetRoom()
    local flying = player.CanFly
    local frame = game:GetFrameCount()
    local stale = S.path == nil or S.pathGoal == nil or S.pathGoal:Distance(goal) > 12 or S.pathFlying ~= flying
        or (S.stuck or 0) > 12
    if stale and frame - (S.pathFrame or -99) >= 3 then
        refreshHazards(room)
        S.path, S.pathGoal, S.pathFrame, S.pathFlying, S.stuck = findPath(room, player.Position, goal, flying), goal, frame, flying, 0
    end
    local path = S.path
    if not path or #path == 0 then return goal, true end   -- unreachable: head straight at it
    -- pull the path tight: aim at the farthest waypoint in a clear straight line
    for k = #path, 2, -1 do
        if clearLine(room, player.Position, path[k], flying, player.Size * 0.8) then
            for _ = 1, k - 1 do table.remove(path, 1) end
            break
        end
    end
    if #path > 1 and player.Position:Distance(path[1]) < 10 then table.remove(path, 1) end
    return path[1], #path == 1
end

-- Where the player should be walking this frame (nil to stand still), and whether that's the final point.
local function steeringGoal(player)
    local goal, isGround
    if validTarget(S.attackTarget) then
        local reach = autoReach(player, S.attackTarget)
        if player.Position:Distance(S.attackTarget.Position) <= reach and lineOfSight(player.Position, S.attackTarget) then
            S.path = nil; return nil, false, false
        end
        goal, isGround = S.attackTarget.Position, false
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
}

local function onInputAction(_, entity, hook, action)
    local player = getPlayer()
    if not isAatrox(player) then return nil end
    local ci = player.ControllerIndex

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
local BLOOD_WELL_HP = 650 / 6           -- Aatrox's 650 base HP over Isaac's 6 starting half hearts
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
    aatrox_attack1 = 2.33, aatrox_attack3 = 2.37, aatrox_passive_attack = 1.03, aatrox_ult_attack1 = 1.4,
    aatrox_ult_attack2 = 1.4, aatrox_ground_q1 = 0.83, aatrox_ground_q2 = 0.97, aatrox_ground_q3 = 0.8,
    aatrox_ult_q1 = 1.3, aatrox_ult_q2 = 1.47, aatrox_ult_q3 = 1.47, aatrox_channel = 1.03, aatrox_spell3_dash = 0.53,
    aatrox_ult_spell_dash = 0.5, aatrox_spell4 = 1.0, aatrox_ult_into = 1.67, aatrox_crit = 1.5,
    -- stance transitions (TRANS below)
    aatrox_idle_in_sheath = 1.17, aatrox_passive_into_idle1 = 0.97, aatrox_resheath_fullbody = 1.0,
    aatrox_unsheath_to_passive = 0.87, aatrox_unsheath = 0.9,
}
-- Frame (at 30 fps) where the blade connects in each attack/slash animation, measured from the .anm files.
-- League times its animations so this lands exactly when the damage does.
local IMPACT = {
    aatrox_ground_q1 = 21.5, aatrox_ground_q2 = 22.5, aatrox_ground_q3 = 20.5,
    aatrox_ult_q1 = 21.5, aatrox_ult_q2 = 22.5, aatrox_ult_q3 = 20.5,
    aatrox_attack1 = 10.5, aatrox_attack3 = 8.5, aatrox_crit = 10.5, aatrox_passive_attack = 10.5,
    aatrox_ult_attack1 = 12.5, aatrox_ult_attack2 = 11.5,
}

local A = {}
local FXL = {}
local function resetKit()
    A.Q = { cd = 0, stage = 1, window = 0, windup = 0, dir = nil }
    A.W = { cd = 0, missile = nil, tethered = nil }
    A.E = { cd = 0, dash = 0, dir = nil }
    A.R = { cd = 0, active = 0, total = 0, cast = 0 }
    A.P = { cd = 0, attacks = 0 }
    A.level, A.xp = 1, 0
    A.rank = { Q = 0, W = 0, E = 0, R = 0 }   -- League: 1 skill point per level, Ctrl+key spends it
    A.flashes = {}        -- Q impact flashes drawn on the ground: { stage, pos, dir, age }
    A.hitstop = 0
    A.combat = 0          -- frames since he last fought (for unsheathed idle/run)
    A.hops = {}           -- knocked-up enemies: { e, frames, total, offset }
    FXL = {}
end
resetKit()

local function charLevel() return A.level end
local function rankR() return math.max(1, A.rank.R) end
local function at(t, rank) return t[math.max(1, rank) + 1] end

-- League's experience curve: reaching level n+1 from n takes 180 + 100n XP (280 for level 2).
local function xpToNext(level) return 180 + 100 * level end
local function skillPoints()
    return A.level - (A.rank.Q + A.rank.W + A.rank.E + A.rank.R)
end
-- League's rules: basic abilities max at 5 and rank n needs level 2n-1; R unlocks at 6, 11 and 16.
local gainXp    -- defined in the Experience section
local saveRun   -- defined in the Lifecycle section

local function canRankUp(k)
    if skillPoints() <= 0 then return false end
    local r = A.rank[k]
    if k == "R" then return r < 3 and A.level >= 6 + 5 * r end
    return r < 5 and A.level >= 2 * r + 1
end

local function isChampion(e)
    if e:IsBoss() then return true end
    local npc = e:ToNPC()
    return npc ~= nil and npc:IsChampion()
end

local function adMult() return A.R.active > 0 and (1 + at(K.R.adAmp, rankR())) or 1 end
local function ad(player) return player.Damage * adMult() end

-- League health (see the Health section): H.hp / H.shield in League HP
local H = { hp = 650, shield = 0, buffer = 0, iframes = 0, dead = false }
local function maxHp(player)
    -- Aatrox: 650 base + 114 per level; Isaac heart containers past his 3 add 108 each half heart
    local bonus = player and (player:GetMaxHearts() - 6) * BLOOD_WELL_HP or 0
    return math.max(100, 650 + 114 * (A.level - 1) + bonus)
end

local function heal(player, leagueHp)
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

local function bladeHit(player, e, dmg, ability)
    damageNumber(e, dmg / DMG_PER_LEAGUE, ability)
    dmg = dmg * C.damageScale
    if e.isGrid then e:TakeDamage(dmg); return end
    e:TakeDamage(dmg, 0, EntityRef(player), 0)
    A.combat = frames(5)
    local leagueDmg = dmg / DMG_PER_LEAGUE
    if ability then
        heal(player, leagueDmg * K.E.vamp)
        if isChampion(e) then A.P.cd = math.max(0, A.P.cd - frames(K.P.chargeRate)) end
    end
end

local function knockUp(e, sec)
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

local function dirTo(from, to)
    local d = to - from
    if d:Length() < 0.01 then return Vector(0, 1) end
    return d:Normalized()
end

-- One-shot animation on the 3D model: anim name, playback rate, facing direction, whether moving cancels it.
local function playAction(anim, rate, dir, interruptible)
    S.action = { anim = anim, t = 0, len = ANIM_LEN[anim] or 1, rate = rate or 1, dir = dir,
                 interruptible = interruptible }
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
local function play(name, vol)
    local id = snd(name)
    if id then SFX:Play(id, vol or 1, 0, false, 1) end
    return id
end
-- Voice lines, one at a time like League. "2D" lines (move/attack chatter, only you hear them) never talk over
-- another line; "3D" lines (abilities, kills, death) cut off chatter but not each other. Aatrox's long move lines
-- run up to 17 s, so the check is the sound itself, not a timer.
local function vo(name, chance, force)
    if chance and math.random() > chance then return end
    local cur = S.voId
    if cur and SFX:IsPlaying(cur) then
        if not force and (S.voIs3D or not name:find("3D")) then return end
        SFX:Stop(cur)
    end
    local id = play(name, 1.0)
    if id then S.voId, S.voIs3D = id, name:find("3D") ~= nil end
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
    vo("vo_Aatrox_AatroxQ" .. (Q.stage == 1 and "" or Q.stage) .. "_cast3D", 0.6)
end

local function qHits(player)
    local Q, shape = A.Q, K.Q.shapes[A.Q.stage]
    local rank = A.rank.Q
    local dmg = at(K.Q.base, rank) * DMG_PER_LEAGUE + at(K.Q.ratio, rank) * ad(player)
    dmg = dmg * (1 + K.Q.ramp * (Q.stage - 1))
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
            -- League's hit effects on the target
            fx("q_hit_burst", e.Position, { w = 170, h = 85, add = true, col = GLOW, life = 0.3, grow = 0.4 })
            if sweet then
                fx("q_impact_glow", e.Position + Vector(0, -10), { w = 70, h = 150, add = true, life = 0.45, follow = e })
                fx("q_magma_hit", e.Position, { w = 160, add = true, life = 0.3, grow = 0.6 })
            else
                fx("aa_hit_flash", e.Position, { w = 140, add = true, col = { 1, 0.6, 0.4 }, life = 0.2 })
            end
        end
    end
    -- the slash landing: cracked ground, the blade's swipe, a magma flash at the sweet spot and dust
    if shape.kind == "rect" then
        local mid, tip = origin + d * lu(shape.len * 0.55), origin + d * lu((shape.sweetFrom + shape.len) / 2)
        fx("q_ground_crack_01", mid, { dir = d, w = shape.width * 0.8, h = shape.len * 0.95, life = 1.8, layer = 0, a = 0.95 })
        fx("q_ground_marks2", tip, { dir = d, w = shape.width, h = shape.width, life = 1.6, layer = 0, a = 0.8 })
        fx("q_impact_swipe", mid, { dir = d, w = shape.width * 0.9, h = shape.len, add = true, col = GLOW, life = 0.22, a = 0.85 })
        fx("q_cone_hit", tip, { dir = d, w = shape.width * 1.1, h = shape.width * 0.45, add = true, life = 0.5, layer = 0 })
        fx("magma_flash001", tip, { w = shape.width * 1.3, add = true, life = 0.3, grow = 0.5 })
        fx("z_glow_03", tip, { w = shape.width * 2, add = true, col = GLOW, life = 0.35, a = 0.6 })
        for _ = 1, 3 do
            local off = d * lu(math.random(-60, 60)) + Vector(-d.Y, d.X) * lu(math.random(-60, 60))
            fx("q_smoke_01", tip + off, { w = 140, add = false, col = { 0.35, 0.3, 0.28 }, a = 0.7, life = 0.9, grow = 0.8,
                sheet = { 2, 2 } })
        end
    else
        local c = origin + d * lu(shape.dist)
        fx("q_ground_crack_03", c, { w = shape.radius * 2, life = 1.8, layer = 0, a = 0.95 })
        fx("w_ground_burn", c, { w = shape.radius * 1.6, life = 1.4, layer = 0, a = 0.7 })
        fx("basic_impact_ring", c, { w = shape.radius * 1.2, add = true, col = GLOW, life = 0.35, grow = 0.8 })
        fx("magma_flash001", c, { w = shape.sweetInside * 2.6, add = true, life = 0.35, grow = 0.5 })
        fx("z_glow_03", c, { w = shape.radius * 2.2, add = true, col = GLOW, life = 0.4, a = 0.7 })
        for _ = 1, 5 do
            local a = math.random() * 6.283
            fx("q_smoke_01", c + Vector(math.cos(a), math.sin(a)) * lu(shape.radius * 0.6),
                { w = 160, col = { 0.35, 0.3, 0.28 }, a = 0.7, life = 1.0, grow = 0.8, sheet = { 2, 2 } })
        end
    end
    game:ShakeScreen(Q.stage == 3 and 14 or 8)
    local qn = "sfx_Aatrox_AatroxQ" .. Q.stage .. "_OnHit_"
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
            log("Q" .. Q.stage, "missed: nearest enemy", math.floor(bd), "px away, along", math.floor(rel:Dot(d)),
                "side", math.floor(math.abs(rel:Dot(perp))), "size", best.Size)
        else
            log("Q" .. Q.stage, "missed: no enemy within 400 px")
        end
    else
        log("Q" .. Q.stage, "hit", hit)
    end
end

local function updateQ(player)
    local Q = A.Q
    if Q.windup > 0 then
        Q.windup = Q.windup - 1
        if Q.windup == 0 then
            qHits(player)
            if Q.stage < 3 then
                Q.stage, Q.window = Q.stage + 1, frames(K.Q.window)
            else
                Q.stage, Q.cd = 1, frames(at(K.Q.cd, A.rank.Q))
            end
        end
    elseif Q.window > 0 then
        Q.window = Q.window - 1
        if Q.window == 0 then Q.stage, Q.cd = 1, frames(at(K.Q.cd, A.rank.Q)) end
    elseif Q.cd > 0 then
        Q.cd = Q.cd - 1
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
    fx("w_cast_ground", player.Position, { w = 220, life = 0.6, layer = 0, a = 0.9 })
end

local function wDamage(player)
    return at(K.W.base, A.rank.W) * DMG_PER_LEAGUE + K.W.ratio * ad(player)
end

local function updateW(player)
    local W = A.W
    if W.cd > 0 then W.cd = W.cd - 1 end
    local m = W.missile
    if m then
        if m.delay > 0 then
            m.delay = m.delay - 1
            m.pos = player.Position
            if m.delay == 0 then play("sfx_Aatrox_AatroxW_OnMissileLaunch") end
        else
            local step = perFrame(K.W.speed)
            for _ = 1, 3 do   -- sub-steps so the fast chain can't skip over small enemies
                m.pos = m.pos + m.dir * (step / 3)
                m.travelled = m.travelled + step / 3
                for _, e in ipairs(enemiesNear(m.pos, lu(K.W.width) / 2 + 40)) do
                    if e.Position:Distance(m.pos) <= lu(K.W.width) / 2 + e.Size then
                        bladeHit(player, e, wDamage(player), true)
                        local rank = A.rank.W
                        play("sfx_Aatrox_AatroxW_OnHit")
                        play("sfx_Aatrox_AatroxWChains_OnBuffActivate", 0.8)
                        fx("w_tar_flare", e.Position, { w = 200, add = true, life = 0.35, grow = 0.4 })
                        fx("w_circle_break", e.Position, { w = K.W.tetherRadius * 2, col = { 0.8, 0.12, 0.08 }, life = 0.5, layer = 0,
                            a = 0.8 })
                        e:AddSlowing(EntityRef(player), frames(K.W.slowTime), 1 - at(K.W.slow, rank), Color(0.6, 0.2, 0.2, 1, 0, 0, 0))
                        W.tethered = { e = e, anchor = e.Position, left = frames(K.W.tether) }
                        W.missile = nil
                        return
                    end
                end
                if not game:GetRoom():IsPositionInRoom(m.pos, 0) then W.missile = nil; return end
            end
            if m.travelled >= lu(K.W.range) then W.missile = nil end
        end
    end
    local t = W.tethered
    if t then
        if not validTarget(t.e) then W.tethered = nil; return end
        t.left = t.left - 1
        if t.left <= 0 then
            if t.e.Position:Distance(t.anchor) <= lu(K.W.tetherRadius) then
                if not t.e:IsBoss() then t.e.Position = t.anchor; t.e.Velocity = Vector(0, 0) end
                bladeHit(player, t.e, wDamage(player), true)
                knockUp(t.e, 0.25)
                play("sfx_Aatrox_AatroxWBump_OnBuffActivate")
                fx("w_circle_break", t.anchor, { w = K.W.tetherRadius * 2, add = true, col = GLOW, life = 0.4, grow = 0.3 })
                fx("w_ground_burn", t.anchor, { w = 260, life = 1.4, layer = 0, a = 0.8 })
                fx("magma_flash001", t.anchor, { w = 200, add = true, life = 0.3, grow = 0.5 })
                log("W pulled")
            end
            W.tethered = nil
        end
    end
end

----------------------------------------------------------------------------------------------------
-- E: Umbral Dash (usable during Q's wind-up: the slash lands from wherever he ends up)
----------------------------------------------------------------------------------------------------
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
    E.gridColl, E.entColl = player.GridCollisionClass, player.EntityCollisionClass
    play("sfx_Aatrox_AatroxE_OnCast")
    vo("vo_Aatrox_AatroxE_cast3D", 0.4)
    fx("e_dash_burst", player.Position, { dir = E.dir * -1, w = 160, h = 80, add = true, col = GLOW, life = 0.3, layer = 0 })
    if A.Q.windup == 0 then playAction(A.R.active > 0 and "aatrox_ult_spell_dash" or "aatrox_spell3_dash", 1, E.dir, false) end
    log("E")
end

local function updateE(player)
    local E = A.E
    if E.cd > 0 then E.cd = E.cd - 1 end
    if E.dash > 0 then
        E.dash = E.dash - 1
        -- over rocks, pits and enemies; only the room's outer walls stop him
        player.GridCollisionClass = EntityGridCollisionClass.GRIDCOLL_WALLS
        player.EntityCollisionClass = EntityCollisionClass.ENTCOLL_NONE
        player.Velocity = E.dir * E.speed
        fx("e_dash_glow", player.Position, { w = 90, add = true, col = GLOW, life = 0.3, sheet = { 2, 2 }, a = 0.8 })
        if E.dash == 0 then
            player.Velocity = E.dir * 2
            player.GridCollisionClass = E.gridColl or EntityGridCollisionClass.GRIDCOLL_GROUND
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
        e:AddFear(EntityRef(player), frames(isChampion(e) and K.R.champFear or K.R.minionFear))
    end
    A.rFlash = 0
    game:ShakeScreen(12)
    game:Darken(0.6, 40)
    play("sfx_Aatrox_AatroxR_OnBuffActivate_all")
    play("sfx_Aatrox_AatroxR_OnBuffActivate_player", 0.8)
    vo("vo_Aatrox_AatroxR_cast3D", nil, true)
    fx("r_fear_shock", player.Position, { w = K.R.fearRadius * 0.6, add = true, col = GLOW, life = 0.6, grow = 2.4, layer = 0 })
    fx("basic_impact_ring", player.Position, { w = K.R.fearRadius * 0.4, add = true, col = GLOW, life = 0.5, grow = 4 })
    fx("magma_flash001", player.Position, { w = 260, add = true, life = 0.4, grow = 0.6 })
    player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_SPEED | CacheFlag.CACHE_FLYING)
    player:EvaluateItems()
    playAction("aatrox_ult_into", 1, nil, true)   -- League's Spell4 clip; moving blends out of it
    log("R rank", A.rank.R)
end

local function updateR(player)
    local R = A.R
    if R.cd > 0 then R.cd = R.cd - 1 end
    if A.rFlash then A.rFlash = A.rFlash + 1; if A.rFlash > 20 then A.rFlash = nil end end
    if R.active > 0 then
        R.active = R.active - 1
        if R.active % 10 == 0 or R.active == 0 then   -- speed decays over the first seconds
            local flags = CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_SPEED
            if R.active == 0 then
                play("sfx_Aatrox_AatroxR_end")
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
    if flag == CacheFlag.CACHE_DAMAGE then
        -- League: +5 AD per level (Aatrox's AD growth), then R's AD amp
        player.Damage = (player.Damage + 5 * (A.level - 1) * DMG_PER_LEAGUE) * adMult()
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
        if npc:IsBoss() then vo("vo_Aatrox_Kill3DGeneral", 0.7) end
        if A.R.active > 0 and isChampion(npc) then
            A.R.active = A.R.active + frames(K.R.extension)
            A.R.total = A.R.total + frames(K.R.extension)
        end
        -- Experience: like League, every enemy that dies near you counts. Bigger enemies give more; bosses a lot.
        if npc:IsEnemy() and not npc:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) and npc.MaxHitPoints > 0 then
            -- tuned so a room of small enemies is worth about a League minion wave (level 2 after ~5 kills)
            local xp
            if npc:IsBoss() then xp = 300 + npc.MaxHitPoints * 0.5
            else xp = math.max(30, math.min(150, 25 + npc.MaxHitPoints * 2.5)) end
            if npc:IsChampion() then xp = xp * 2 end
            gainXp(player, xp)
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
    local bonus = lerpLevel(K.P.hpFrom, K.P.hpTo) * e.MaxHitPoints
    if not isChampion(e) then
        -- League caps it against monsters; Isaac's non-boss enemies are minions/monsters
        bonus = math.min(bonus, K.P.monsterCap * DMG_PER_LEAGUE * player.Damage / 3.5)
    end
    e:TakeDamage(bonus, 0, EntityRef(player), 0)
    damageNumber(e, bonus / DMG_PER_LEAGUE / C.damageScale, true)
    heal(player, bonus / DMG_PER_LEAGUE * (isChampion(e) and K.P.heal or K.P.minionHeal))
    A.P.cd = frames(lerpLevel(K.P.cdFrom, K.P.cdTo))
    fx("magma_flash001", e.Position, { w = 170, add = true, life = 0.3, grow = 0.5 })
    fx("passive_debuff_symbol", e.Position + Vector(0, -30), { w = 60, life = 0.8, follow = e })
end

function autoReach(player, t)
    local r = C.autoRange
    if passiveReady() then r = r + lu(K.P.bonusRange) end
    return r + t.Size + player.Size
end

----------------------------------------------------------------------------------------------------
-- League health. Aatrox has League HP instead of hearts: Isaac's hearts are kept full and hidden
-- (mod/resources/gfx/ui/ui_hearts.png is blank). A hit costs League HP (half a heart = 108 HP, more on later
-- floors), red hearts heal, soul/black hearts become a shield. Hits are soaked with a temporary soul heart so
-- Isaac still plays its hurt effects and gives its invincibility frames. At 0 HP Isaac's own death runs, so
-- extra lives still work.
----------------------------------------------------------------------------------------------------
local function damageScale() return 1 + 0.12 * (game:GetLevel():GetStage() - 1) end
local function heartValue(player) return BLOOD_WELL_HP * maxHp(player) / 650 end   -- a heart heals the same share as in Isaac

addCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, function(_, ent, amount, flags, source, countdown)
    local player = ent:ToPlayer()
    if not player or not isAatrox(player) or H.dead then return nil end
    local dmg = amount * BLOOD_WELL_HP * damageScale()
    local fromShield = math.min(H.shield, dmg)
    H.shield = H.shield - fromShield
    H.hp = H.hp - (dmg - fromShield)
    A.combat = frames(5)
    log("took", math.floor(dmg), "damage | hp", math.floor(H.hp), "/", math.floor(maxHp(player)))
    S.muteGrunt = 3   -- Isaac's own "oof": Aatrox doesn't make it
    if H.hp <= 0 then
        H.hp, H.dead = 0, true
        S.dying = Isaac.GetFrameCount()
        play("sfx_Aatrox_Death3D_cast")
        play("sfx_Death_Self", 0.8)   -- League's own "you died" sting
        vo("vo_Aatrox_Death3D", nil, true)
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

local function syncHealth(player)
    local maxh = player:GetEffectiveMaxHearts()
    if H.dead then
        -- still standing a while after the killing blow: an extra life (or a blocked hit) brought him back
        if player:IsDead() then H.deadFrames = 0 else H.deadFrames = (H.deadFrames or 0) + 1 end
        if H.deadFrames > 45 then
            H.dead, H.hp, H.shield, H.buffer, H.deadFrames = false, maxHp(player), 0, 0, 0
            S.dying, S.action = nil, nil
            play("sfx_Respawn_respawn", 0.8)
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
    -- League HP regen: Aatrox 3 HP per 5 s, +0.5 per level
    H.hp = math.min(maxHp(player), H.hp + (3 + 0.5 * (A.level - 1)) / 5 / FPS)
end

----------------------------------------------------------------------------------------------------
-- Experience: League's curve; every enemy that dies counts (see MC_POST_NPC_DEATH above)
----------------------------------------------------------------------------------------------------
function gainXp(player, xp)
    if A.level >= 18 then return end
    A.xp = A.xp + xp
    local up = false
    while A.level < 18 and A.xp >= xpToNext(A.level) do
        A.xp = A.xp - xpToNext(A.level)
        A.level = A.level + 1
        H.hp = H.hp + 114   -- levelling up grants the new HP, as in League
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

----------------------------------------------------------------------------------------------------
-- Per-frame logic
----------------------------------------------------------------------------------------------------
local function busy() return A.Q.windup > 0 or A.E.dash > 0 or A.R.cast > 0 end
local landSwing

-- League's basic attack: a wind-up (20% of the attack time: 0.3 base + Aatrox's -0.1 offset), then the damage lands
-- as the blade connects; moving or casting during the wind-up cancels it. The animation is sped up so its
-- contact frame lines up with the end of the wind-up.
function landSwing(player, sw)
    local t = sw.target
    if player.Position:Distance(t.Position) > autoReach(player, t) + 30 or not lineOfSight(player.Position, t) then return end
    bladeHit(player, t, ad(player) * C.autoDamageMult, false)
    if sw.passive then passiveHit(player, t) end
    local id = play(sw.snd .. "_OnHit")
    logOnce("aahit", "auto attack landed:", math.floor(ad(player) * C.autoDamageMult * C.damageScale * 10) / 10, "damage, sound",
        sw.snd .. "_OnHit", "id", id)
    fx("aa_hit_flash", t.Position, { w = 130, add = true, col = { 1, 0.65, 0.45 }, life = 0.2 })
    fx("aa_hit_splash", t.Position, { dir = sw.dir, w = 150, h = 75, add = true, col = GLOW, life = 0.2, sheet = { 4, 1 } })
end

local function autoAttack(player)
    if S.attackCooldown > 0 then S.attackCooldown = S.attackCooldown - 1 end
    local sw = S.swing
    if sw then
        if not validTarget(sw.target) or S.attackTarget ~= sw.target or busy() then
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
    if player.Position:Distance(t.Position) > autoReach(player, t) or S.attackCooldown > 0 then return end
    if not lineOfSight(player.Position, t) then return end
    local interval = math.max(6, math.floor((player.MaxFireDelay + 1) * C.autoDelayPerTear))
    local windup = math.max(2, math.floor(interval * 0.2 + 0.5))
    local anim, sndName
    local n = A.P.attacks % 2
    if A.R.active > 0 then
        anim = n == 0 and "aatrox_ult_attack1" or "aatrox_ult_attack2"
        sndName = n == 0 and "sfx_Aatrox_AatroxRAttack1" or "sfx_Aatrox_AatroxRAttack2"
    elseif passiveReady() and not (t.isGrid or isFire(t)) then
        anim, sndName = "aatrox_passive_attack", "sfx_Aatrox_AatroxBasicAttack2"
        play("sfx_Aatrox_AatroxPassiveAttack_OnCast")
    else
        anim = n == 0 and "aatrox_attack1" or "aatrox_attack3"
        sndName = n == 0 and "sfx_Aatrox_AatroxBasicAttack2" or "sfx_Aatrox_AatroxBasicAttack3"
    end
    A.P.attacks = A.P.attacks + 1
    local dir = dirTo(player.Position, t.Position)
    local special = t.isGrid or isFire(t)
    S.swing = { target = t, left = windup, anim = anim, snd = sndName, passive = passiveReady() and not special, dir = dir }
    play(sndName .. "_OnCast")
    S.attackCooldown = interval
    S.attackAnim = C.attackAnimFrames
    playAction(anim, (IMPACT[anim] or 10) / 30 / (windup / FPS), dir, true)
end

local KEYS = { Q = Keyboard.KEY_Q, W = Keyboard.KEY_W, E = Keyboard.KEY_E, R = Keyboard.KEY_R }

local function rankUp(k)
    if not canRankUp(k) then
        log("can't level", k, "| level", A.level, "| rank", A.rank[k], "| points", skillPoints())
        return
    end
    A.rank[k] = A.rank[k] + 1
    play("sfx_hud_base_LevelUp_click", 0.8)   -- League's skill level-up button
    log("ranked up", k, "to", A.rank[k], "| level", A.level)
    saveRun()
end

local CASTS = { Q = castQ, W = castW, E = castE }

local function updateKit(player)
    local ci = player.ControllerIndex
    local aim = Input.GetMousePosition(true)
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
        for _, k in ipairs({ "Q", "W", "E" }) do S.keyDown[k] = Input.IsButtonPressed(KEYS[k], ci) end
        S.rWasDown = Input.IsButtonPressed(KEYS.R, ci)
        S.aiming = nil
        return true
    end
    S.rankDown = {}
    for _, k in ipairs({ "Q", "W", "E" }) do
        local down = Input.IsButtonPressed(KEYS[k], ci)
        if down and not S.keyDown[k] then S.aiming = k end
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
    updateQ(player)
    updateW(player)
    updateE(player)
    updateR(player)
    if A.P.cd > 0 then
        A.P.cd = A.P.cd - 1
        if A.P.cd == 0 then play("sfx_Aatrox_AatroxPassiveReady_OnBuffActivate") end
    end
    tickFx()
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
local native = IsaacLeagueNative
local model = { anim = "aatrox_idle1", time = 0, yaw = 0, goalYaw = 0, flags = 0, scale = 1 }
if native then log("native layer:", native.version()) else log("native layer not installed: using sprites") end

-- yaw for the native renderer: 0 = facing the camera (down), pi/2 = facing right
local function yawOf(dx, dy) return math.atan(dx, dy) end

local function turnToward(cur, goal, step)
    local d = (goal - cur + math.pi) % (2 * math.pi) - math.pi
    if math.abs(d) <= step then return goal end
    return cur + (d > 0 and step or -step)
end

-- Standing/running animation for his current state, and the League units/s its run cycle covers at 1x.
local function locomotion(moving)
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
}

local function updateModel(player, moving)
    local speed = player.Velocity:Length() * FPS / LU
    local act = S.action
    if act and act.interruptible and moving and A.E.dash == 0 then S.action, act = nil, nil end
    if act then
        model.anim, model.time, model.flags = act.anim, act.t, 2
        if act.dir then model.goalYaw = yawOf(act.dir.X, act.dir.Y) end
        if A.hitstop == 0 then act.t = act.t + act.rate / FPS end
        if act.t >= act.len then S.action = nil end
    else
        local anim, cycle = locomotion(moving)
        local tr = not moving and TRANS[model.anim .. ">" .. anim]
        if tr and ANIM_LEN[tr] then
            playAction(tr, 1, nil, true)
            model.anim, model.time, model.flags = tr, 0, 2
            return
        end
        if anim ~= model.anim then model.anim, model.time = anim, 0 end
        model.time = model.time + (moving and speed / cycle or 1) / FPS
        model.flags = 0
        if moving then model.goalYaw = yawOf(player.Velocity.X, player.Velocity.Y) end
    end
    if A.R.active > 0 or A.R.cast > 0 then model.flags = model.flags | 1 end   -- wings out
    local goalScale = A.R.active > 0 and K.R.scale or 1
    model.scale = model.scale + (goalScale - model.scale) * 0.15
    model.yaw = turnToward(model.yaw, model.goalYaw, 0.5)   -- League turns fast; ~6 updates for a half turn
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
    if (S.moveTarget or validTarget(S.attackTarget)) and v < 0.3 and not S.moveLocked then S.stuck = (S.stuck or 0) + 1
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
    updateModel(player, base == "Walk")
    look.acc = look.acc + rate
    while look.acc >= 1 do
        look.sprite:Update()
        look.acc = look.acc - 1
    end
    -- hide Isaac's own body/head; our sprite is drawn in MC_POST_PLAYER_RENDER
    player:GetSprite().Color = Color(1, 1, 1, 0, 0, 0, 0)
end

local function onPlayerRender(_, player, offset)
    if not isAatrox(player) or not look.ok then return end
    if native and game:IsPaused() then return end   -- don't draw over the pause menu
    if native then
        local p = Isaac.WorldToScreen(player.Position)
        local m = Isaac.WorldToScreen(Input.GetMousePosition(true))   -- lets the DLL measure points -> pixels
        local anim, time, flags = model.anim, model.time, model.flags
        if S.dying then   -- League's death animation, held on its last frame
            anim, time, flags = "aatrox_death", (Isaac.GetFrameCount() - S.dying) / 60, 2
        end
        native.draw(p.X, p.Y, model.yaw, anim, time, model.scale * C.modelScale, flags, m.X, m.Y)
        return
    end
    look.sprite:Render(Isaac.WorldToScreen(player.Position), Vector(0, 0), Vector(0, 0))
end
addCallback(ModCallbacks.MC_POST_PLAYER_RENDER, onPlayerRender, "playerRender")

local function onPlayerUpdate(_, player)
    if player.Index ~= getPlayer().Index or not isAatrox(player) then return end
    local ci = player.ControllerIndex

    local rightDown = Input.IsMouseBtnPressed(Mouse.MOUSE_BUTTON_RIGHT)
    if rightDown then
        local pos = Input.GetMousePosition(true)
        local enemy = enemyAt(pos)
        if not S.rightWasDown then   -- League: a voice line now and then on move/attack orders
            if enemy then vo("vo_Aatrox_Attack2DGeneral", 0.2)
            elseif A.R.active > 0 then vo("vo_Aatrox_Move2DRReady", 0.15)
            else vo(math.random() < 0.85 and "vo_Aatrox_Move2DStandard" or "vo_Aatrox_Move2DLong", 0.12) end
        end
        if enemy then
            if S.attackTarget ~= enemy or not S.rightWasDown then
                S.clickTarget, S.clickFrame, S.clickPos = enemy, game:GetFrameCount(), nil   -- red arrows on it
            end
            -- keep the same stand-in for a grid target so a held click doesn't restart the swing
            if not (enemy.isGrid and S.attackTarget and S.attackTarget.isGrid and S.attackTarget.index == enemy.index) then
                S.attackTarget = enemy
            end
            S.moveTarget = nil
        else
            S.clickTarget = nil
            S.attackTarget, S.moveTarget = nil, pos
            if not S.rightWasDown then showMarker(pos) end
        end
    end
    S.rightWasDown = rightDown

    if Input.IsButtonTriggered(Keyboard.KEY_S, ci) then
        S.moveTarget, S.attackTarget = nil, nil
    end

    if (S.muteGrunt or 0) > 0 then
        S.muteGrunt = S.muteGrunt - 1
        SFX:Stop(SoundEffect.SOUND_ISAAC_HURT_GRUNT)
    end
    syncHealth(player)
    updateKit(player)
    tickKit(player)
    autoAttack(player)
    -- League has no momentum: with no move order he stops dead instead of sliding on Isaac's friction
    local l, r, u, d = steering(player)
    if l + r + u + d == 0 and A.E.dash == 0 then player.Velocity = Vector(0, 0) end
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

local function drawIndicators(player)
    local pos, aim = player.Position, Input.GetMousePosition(true)
    local p, k = Isaac.WorldToScreen(pos), screenScale(pos)
    local dir = dirTo(pos, aim)
    local col = AIM_COLOR
    if S.aiming == "Q" and A.Q.cd == 0 then
        groundQ(A.Q.stage, pos, dir, col)
    elseif S.aiming == "W" and A.W.cd == 0 then
        native.ground("line", p.X, p.Y, dir.X, dir.Y, lu(K.W.range) * k, lu(K.W.width) * k, col[1], col[2], col[3], col[4])
    elseif S.aiming == "E" and A.E.cd == 0 then
        local dist = math.max(lu(K.E.minRange), math.min(lu(K.E.range), (aim - pos):Length()))
        native.ground("arrow", p.X, p.Y, dir.X, dir.Y, dist * k, 4 * k, col[1], col[2], col[3], col[4])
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
    -- move click: League's green arrows for half a second
    if S.clickPos then
        local age = (game:GetFrameCount() - S.clickFrame) / FPS
        if age < 0.5 then
            local c = Isaac.WorldToScreen(S.clickPos)
            native.marker(c.X, c.Y, age)
        end
    end
    -- attack click: League's arrows in red, closing in on the target
    if S.clickTarget and validTarget(S.clickTarget) then
        local age = (game:GetFrameCount() - S.clickFrame) / FPS
        if age < 0.5 then
            local c = Isaac.WorldToScreen(S.clickTarget.Position)
            native.marker(c.X, c.Y, age, 1, 0.25, 0.2)
        end
    end
end

local function cdSec(frames) return frames / FPS end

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

local function drawHud(player)
    local xpFrac = A.level >= 18 and 1 or A.xp / xpToNext(A.level)
    native.hud(A.level, H.hp, maxHp(player), H.shield, xpFrac, skillPoints())
    local function flags(k, extra)
        local f = extra or 0
        if A.rank[k] == 0 then f = f | 2 end
        if canRankUp(k) then f = f | 4 end
        return f
    end
    native.slot(0, "icon_passive", cdSec(A.P.cd), lerpLevel(K.P.cdFrom, K.P.cdTo), passiveReady() and 1 or 0, "", 0, 0)
    local qIcon = A.Q.stage == 1 and "icon_q" or ("icon_q" .. A.Q.stage)
    native.slot(1, qIcon, cdSec(A.Q.cd), at(K.Q.cd, A.rank.Q), flags("Q", A.Q.window > 0 and 1 or 0), "", A.rank.Q, 5)
    native.slot(2, "icon_w", cdSec(A.W.cd), at(K.W.cd, A.rank.W), flags("W"), "", A.rank.W, 5)
    native.slot(3, "icon_e", cdSec(A.E.cd), at(K.E.cd, A.rank.E), flags("E"), "", A.rank.E, 5)
    native.slot(4, "icon_r", A.R.active > 0 and 0 or cdSec(A.R.cd), at(K.R.cd, rankR()),
        flags("R", A.R.active > 0 and 1 or 0), A.R.active > 0 and string.format("%.1f", A.R.active / FPS) or "", A.rank.R, 3)
    native.slot(5, "isaac_bomb", 0, 1, 0, tostring(player:GetNumBombs()), 0, 0)
    local card, pill = player:GetCard(0), player:GetPill(0)
    local icon = (card and card > 0) and "isaac_card" or ((pill and pill > 0) and "isaac_pill" or "")
    native.slot(6, icon, 0, 1, 0, "", 0, 0)
    for i, tt in pairs(tooltips(player)) do native.tooltip(i, tt[1], tt[2]) end
    local frame = game:GetFrameCount()
    if frame - mini.frame >= 15 or frame < mini.frame then mini.frame, mini.rooms = frame, collectRooms() end
    for _, r in ipairs(mini.rooms) do native.room(r[1], r[2], r[3], r[4], r[5]) end
    native.cursor(enemyAt(Input.GetMousePosition(true)) and 1 or 0)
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
local function drawUnitBars()
    if not native.unitbar then return end
    local now = Isaac.GetFrameCount()   -- 60 per second
    local seen = {}
    local hpUnit = DMG_PER_LEAGUE * C.damageScale   -- Isaac HP per League HP, so the ticks match the numbers
    for _, e in ipairs(Isaac.GetRoomEntities()) do
        if e:IsVulnerableEnemy() and e:IsActiveEnemy(false) and not e:IsDead() and e.MaxHitPoints > 0
                and e.Visible and not e:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
            local h = GetPtrHash(e)
            seen[h] = true
            local frac = math.max(0, math.min(1, e.HitPoints / e.MaxHitPoints))
            local b = BARS[h]
            if not b then b = { trail = frac, last = frac, hold = now }; BARS[h] = b end
            if frac < b.last then b.hold = now + 15 end          -- League holds the lost chunk ~0.25 s
            if frac > b.trail then b.trail = frac end
            if now >= b.hold then b.trail = math.max(frac, b.trail - 0.025) end
            b.last = frac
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

local function onRender()
    local player = getPlayer()
    if player == nil then return end
    local on = isAatrox(player)
    if on ~= lastAatroxState then
        lastAatroxState = on
        log("Aatrox controls", on and "ON" or "OFF", "| player type =", player:GetPlayerType(), "| Aatrox id =", AATROX,
            "| forced =", forceAatrox)
    end
    if native and on then
        if game:IsPaused() then return end
        if native.screen then   -- Isaac's screen size in points: lets the model start in the right place
            local ok, w, h = pcall(function()
                local room = game:GetRoom()
                local o = room:WorldToScreenPosition(Vector(0, 0)) - room:GetRenderScrollOffset() - game.ScreenShakeOffset
                return (o.X + 60 * 26 / 40) * 2 + 13 * 26, (o.Y + 140 * 26 / 40) * 2 + 7 * 26
            end)
            if ok then native.screen(w, h) end
        end
        drawIndicators(player)
        drawUnitBars()
        drawHud(player)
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
-- Auto-start: any NEW run that isn't Aatrox is restarted as Aatrox, so you can pick whoever is highlighted.
-- Toggle with the `autoaatrox` console command (saved in the mod's save data). Continued runs are left alone.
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
    if t.autoaatrox == 0 then autoAatrox = false end
end

local function saveSettings() saveRun() end

function saveRun()
    local t = { autoaatrox = autoAatrox and 1 or 0, level = A.level, xp = math.floor(A.xp), rq = A.rank.Q,
                rw = A.rank.W, re = A.rank.E, rr = A.rank.R, hp = math.floor(H.hp), shield = math.floor(H.shield) }
    local parts = {}
    for k, v in pairs(t) do parts[#parts + 1] = k .. "=" .. v end
    Isaac.SaveModData(mod, table.concat(parts, ";"))
end

local function loadRun()
    local t = readSave()
    if not t.level then return end
    A.level, A.xp = t.level, t.xp or 0
    A.rank = { Q = t.rq or 0, W = t.rw or 0, E = t.re or 0, R = t.rr or 0 }
    H.hp, H.shield = t.hp or 650, t.shield or 0
    log("continued run: level", A.level, "ranks", A.rank.Q, A.rank.W, A.rank.E, A.rank.R, "hp", H.hp)
end

addCallback(ModCallbacks.MC_POST_NEW_ROOM, function()
    reset()
    S.path, mini.frame = nil, -99
    if isAatrox(getPlayer()) then saveRun() end
    A.W.missile, A.W.tethered, A.hops, A.E.dash, A.Q.windup = nil, nil, {}, 0, 0
    S.action, S.swing = nil, nil
    FXL = {}
end, "newRoom")
addCallback(ModCallbacks.MC_POST_GAME_STARTED, function(_, continued)
    reset()
    resetKit()
    S.action = nil
    H.hp, H.shield, H.buffer, H.dead = 650, 0, 0, false
    loadSettings()
    if continued then loadRun() else S.greet = 20 end
    local raw = resolveAatrox()
    local player = getPlayer()
    log("game started: continued =", continued, "| GetPlayerTypeByName('Aatrox') =", raw,
        "| Aatrox id used =", AATROX, "| player type =", player:GetPlayerType(), "| autoaatrox =", autoAatrox)
    if AATROX < 0 then
        log("Aatrox character not registered: content/players.xml was not loaded or was rejected")
    end
    if autoAatrox and not continued and AATROX >= 0 and player:GetPlayerType() ~= AATROX then
        pendingRestart = true   -- run the command next frame, not from inside the start callback
    end
end, "gameStarted")

addCallback(ModCallbacks.MC_PRE_GAME_EXIT, function() if isAatrox(getPlayer()) then saveRun() end end, "gameExit")

addCallback(ModCallbacks.MC_POST_UPDATE, function()
    if S.greet then
        S.greet = S.greet - 1
        if S.greet <= 0 then S.greet = nil; if isAatrox(getPlayer()) then vo("vo_Aatrox_FirstEncounter3DGeneral") end end
    end
    if pendingRestart then
        pendingRestart = false
        log("restarting as Aatrox: restart", AATROX)
        log("restart returned:", Isaac.ExecuteCommand("restart " .. AATROX))
    end
end, "postUpdate")

addCallback(ModCallbacks.MC_EXECUTE_CMD, function(_, cmd, params)
    log("console command:", cmd, params)
    if cmd == "aatrox" then
        forceAatrox = not forceAatrox
        reset()
        return "Aatrox controls " .. (forceAatrox and "on" or "off")
    elseif cmd == "aatroxxp" then
        gainXp(getPlayer(), tonumber(params) or 280)
        return "Aatrox level " .. A.level
    elseif cmd == "autoaatrox" then
        autoAatrox = not autoAatrox
        saveSettings()
        return "Auto-start as Aatrox " .. (autoAatrox and "on" or "off")
    end
end, "command")
