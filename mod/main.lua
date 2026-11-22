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
    autoDamageMult = 1.0,           -- auto-attack damage = player.Damage * this
    autoDelayPerTear = 3,           -- frames between autos = (MaxFireDelay + 1) * this (~1/s at default tears)
    arriveRadius = 6,               -- stop moving when this close to the click point
    slowRadius = 24,                -- start easing off inside this radius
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
local function validTarget(e)
    return e ~= nil and e:Exists() and not e:IsDead() and e:IsVulnerableEnemy()
end

local function enemyAt(pos)
    local best, bestDist = nil, C.clickEnemyRadius
    for _, e in ipairs(Isaac.FindInRadius(pos, C.clickEnemyRadius + 40, EntityPartition.ENEMY)) do
        if validTarget(e) then
            local d = e.Position:Distance(pos) - e.Size
            if d < bestDist then best, bestDist = e, d end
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

local autoReach   -- defined with the passive below

-- Where the player should be walking this frame (nil to stand still), and whether it's a ground click.
local function steeringGoal(player)
    if validTarget(S.attackTarget) then
        local reach = autoReach(player, S.attackTarget)
        if player.Position:Distance(S.attackTarget.Position) <= reach then return nil, false end
        return S.attackTarget.Position, false
    end
    S.attackTarget = nil
    return S.moveTarget, true
end

-- Movement direction as four 0..1 action values (left, right, up, down).
local function steering(player)
    if S.moveLocked then return 0, 0, 0, 0 end   -- Q wind-up, E dash, R cast
    local goal, isGround = steeringGoal(player)
    if goal == nil then return 0, 0, 0, 0 end
    local dx, dy = goal.X - player.Position.X, goal.Y - player.Position.Y
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist <= C.arriveRadius then
        if isGround then S.moveTarget = nil end
        return 0, 0, 0, 0
    end
    local scale = math.min(1, dist / C.slowRadius) / dist
    local x, y = dx * scale, dy * scale
    return math.max(0, -x), math.max(0, x), math.max(0, -y), math.max(0, y)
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
--   * Healing fills the Blood Well in League HP; every BLOOD_WELL_HP restores half a red heart (soul heart when full).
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
    aatrox_ult_q1 = 1.3, aatrox_ult_q2 = 1.47, aatrox_ult_q3 = 1.47, aatrox_channel = 2.0, aatrox_spell3_dash = 0.53,
    aatrox_ult_spell_dash = 0.5, aatrox_spell4 = 1.0,
}

local A = {}
local function resetKit()
    A.Q = { cd = 0, stage = 1, window = 0, windup = 0, dir = nil }
    A.W = { cd = 0, missile = nil, tethered = nil }
    A.E = { cd = 0, dash = 0, dir = nil }
    A.R = { cd = 0, active = 0, total = 0, cast = 0 }
    A.P = { cd = 0, attacks = 0 }
    A.well = 0
    A.combat = 0          -- frames since he last fought (for unsheathed idle/run)
    A.hops = {}           -- knocked-up enemies: { e, frames, total, offset }
end
resetKit()

local function charLevel()
    local stage = game:GetLevel():GetStage()
    return math.max(1, math.min(18, 1 + math.floor((stage - 1) * 17 / 10)))
end
local function rankBasic() return math.min(5, 1 + math.floor((charLevel() - 1) / 3.4)) end
local function rankR() local l = charLevel(); return l >= 16 and 3 or (l >= 11 and 2 or 1) end
local function at(t, rank) return t[rank + 1] end

local function isChampion(e)
    if e:IsBoss() then return true end
    local npc = e:ToNPC()
    return npc ~= nil and npc:IsChampion()
end

local function adMult() return A.R.active > 0 and (1 + at(K.R.adAmp, rankR())) or 1 end
local function ad(player) return player.Damage * adMult() end

local function heal(player, leagueHp)
    if A.R.active > 0 then leagueHp = leagueHp * (1 + at(K.R.healAmp, rankR())) end
    A.well = A.well + leagueHp
    while A.well >= BLOOD_WELL_HP do
        A.well = A.well - BLOOD_WELL_HP
        if player:GetHearts() < player:GetEffectiveMaxHearts() then player:AddHearts(1) else player:AddSoulHearts(1) end
    end
end

-- One blade hit. `ability` = true for Q/W (E's spell vamp, passive cooldown refund).
local function bladeHit(player, e, dmg, ability)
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

----------------------------------------------------------------------------------------------------
-- Q: The Darkin Blade
----------------------------------------------------------------------------------------------------
local function castQ(player, aim)
    local Q = A.Q
    if Q.cd > 0 or Q.windup > 0 or A.R.cast > 0 then return end
    Q.dir = dirTo(player.Position, aim)
    Q.windup = frames(K.Q.windup)
    Q.window = 0
    S.attackTarget = nil
    local ult = A.R.active > 0
    playAction((ult and "aatrox_ult_q" or "aatrox_ground_q") .. Q.stage, 1, Q.dir, false)
    log("Q" .. Q.stage, "rank", rankBasic())
end

local function qHits(player)
    local Q, shape = A.Q, K.Q.shapes[A.Q.stage]
    local rank = rankBasic()
    local dmg = at(K.Q.base, rank) * DMG_PER_LEAGUE + at(K.Q.ratio, rank) * ad(player)
    dmg = dmg * (1 + K.Q.ramp * (Q.stage - 1))
    local origin, d = player.Position, Q.dir
    local perp = Vector(-d.Y, d.X)
    local hit = 0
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
            if sweet then knockUp(e, K.Q.knockup) end
            Isaac.Spawn(EntityType.ENTITY_EFFECT, sweet and EffectVariant.BLOOD_EXPLOSION or EffectVariant.IMPACT, 0,
                e.Position, Vector(0, 0), player)
        end
    end
    -- the slash itself, so you can see where it landed
    local tip = shape.kind == "rect" and origin + d * lu(shape.len * 0.8) or origin + d * lu(shape.dist)
    Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.BLOOD_SPLAT, 0, tip, Vector(0, 0), player)
    game:ShakeScreen(Q.stage == 3 and 8 or 4)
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
                Q.stage, Q.cd = 1, frames(at(K.Q.cd, rankBasic()))
            end
        end
    elseif Q.window > 0 then
        Q.window = Q.window - 1
        if Q.window == 0 then Q.stage, Q.cd = 1, frames(at(K.Q.cd, rankBasic())) end
    elseif Q.cd > 0 then
        Q.cd = Q.cd - 1
    end
end

----------------------------------------------------------------------------------------------------
-- W: Infernal Chains
----------------------------------------------------------------------------------------------------
local function castW(player, aim)
    local W = A.W
    if W.cd > 0 or A.R.cast > 0 then return end
    local d = dirTo(player.Position, aim)
    W.cd = frames(at(K.W.cd, rankBasic()))
    W.missile = { pos = player.Position + d * 0, dir = d, travelled = 0, delay = frames(K.W.castTime) }
    playAction("aatrox_channel", 2, d, true)
    log("W rank", rankBasic())
end

local function wDamage(player)
    return at(K.W.base, rankBasic()) * DMG_PER_LEAGUE + K.W.ratio * ad(player)
end

local function updateW(player)
    local W = A.W
    if W.cd > 0 then W.cd = W.cd - 1 end
    local m = W.missile
    if m then
        if m.delay > 0 then
            m.delay = m.delay - 1
            m.pos = player.Position
        else
            local step = perFrame(K.W.speed)
            for _ = 1, 3 do   -- sub-steps so the fast chain can't skip over small enemies
                m.pos = m.pos + m.dir * (step / 3)
                m.travelled = m.travelled + step / 3
                for _, e in ipairs(enemiesNear(m.pos, lu(K.W.width) / 2 + 40)) do
                    if e.Position:Distance(m.pos) <= lu(K.W.width) / 2 + e.Size then
                        bladeHit(player, e, wDamage(player), true)
                        local rank = rankBasic()
                        e:AddSlowing(EntityRef(player), frames(K.W.slowTime), 1 - at(K.W.slow, rank), Color(0.6, 0.2, 0.2, 1, 0, 0, 0))
                        W.tethered = { e = e, anchor = e.Position, left = frames(K.W.tether) }
                        W.missile = nil
                        return
                    end
                end
                if not game:GetRoom():IsPositionInRoom(m.pos, 0) then W.missile = nil; return end
            end
            Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.BLOOD_PARTICLE, 0, m.pos, Vector(0, 0), player)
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
                Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.BLOOD_EXPLOSION, 0, t.anchor, Vector(0, 0), player)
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
    if E.cd > 0 or E.dash > 0 or A.R.cast > 0 then return end
    local d = aim - player.Position
    local dist = math.max(lu(K.E.minRange), math.min(lu(K.E.range), d:Length()))
    E.dir = dirTo(player.Position, aim)
    local speed = perFrame(K.E.speed) + player.MoveSpeed * 4.5   -- League: 800 + his move speed
    E.speed = speed
    E.dash = math.max(1, math.floor(dist / speed + 0.5))
    E.cd = frames(at(K.E.cd, rankBasic()))
    S.attackTarget, S.moveTarget = S.attackTarget, nil
    if A.Q.windup == 0 then playAction(A.R.active > 0 and "aatrox_ult_spell_dash" or "aatrox_spell3_dash", 1, E.dir, false) end
    log("E")
end

local function updateE(player)
    local E = A.E
    if E.cd > 0 then E.cd = E.cd - 1 end
    if E.dash > 0 then
        E.dash = E.dash - 1
        player.Velocity = E.dir * E.speed
        if E.dash == 0 then player.Velocity = E.dir * 2 end
    end
end

----------------------------------------------------------------------------------------------------
-- R: World Ender
----------------------------------------------------------------------------------------------------
local function castR(player)
    local R = A.R
    if R.cd > 0 or R.active > 0 or R.cast > 0 then return end
    R.cast = frames(K.R.castTime)
    R.cd = frames(at(K.R.cd, rankR()))
    playAction("aatrox_spell4", 1, nil, false)
    log("R rank", rankR())
end

local function updateR(player)
    local R = A.R
    if R.cd > 0 then R.cd = R.cd - 1 end
    if R.cast > 0 then
        R.cast = R.cast - 1
        if R.cast == 0 then
            R.active, R.total = frames(K.R.duration), frames(K.R.duration)
            for _, e in ipairs(enemiesNear(player.Position, lu(K.R.fearRadius))) do
                e:AddFear(EntityRef(player), frames(isChampion(e) and K.R.champFear or K.R.minionFear))
            end
            game:ShakeScreen(10)
            player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_SPEED)
            player:EvaluateItems()
        end
    elseif R.active > 0 then
        R.active = R.active - 1
        if R.active % 10 == 0 or R.active == 0 then   -- speed decays over the first seconds
            player:AddCacheFlags(CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_SPEED)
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
    if not isAatrox(player) or A.R.active <= 0 then return end
    if flag == CacheFlag.CACHE_DAMAGE then player.Damage = player.Damage * adMult() end
    if flag == CacheFlag.CACHE_SPEED then player.MoveSpeed = player.MoveSpeed * (1 + rSpeedBonus()) end
end, "cache")

-- Takedowns on champions (bosses / champion enemies) extend R
if ModCallbacks.MC_POST_NPC_DEATH then
    addCallback(ModCallbacks.MC_POST_NPC_DEATH, function(_, npc)
        if A.R.active > 0 and isChampion(npc) then
            A.R.active = A.R.active + frames(K.R.extension)
            A.R.total = A.R.total + frames(K.R.extension)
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
    heal(player, bonus / DMG_PER_LEAGUE * (isChampion(e) and K.P.heal or K.P.minionHeal))
    A.P.cd = frames(lerpLevel(K.P.cdFrom, K.P.cdTo))
    Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.BLOOD_EXPLOSION, 0, e.Position, Vector(0, 0), player)
end

function autoReach(player, t)
    local r = C.autoRange
    if passiveReady() then r = r + lu(K.P.bonusRange) end
    return r + t.Size + player.Size
end

----------------------------------------------------------------------------------------------------
-- Per-frame logic
----------------------------------------------------------------------------------------------------
local function busy() return A.Q.windup > 0 or A.E.dash > 0 or A.R.cast > 0 end

local function autoAttack(player)
    if S.attackCooldown > 0 then S.attackCooldown = S.attackCooldown - 1 end
    local t = S.attackTarget
    if not validTarget(t) or busy() then return end
    if player.Position:Distance(t.Position) > autoReach(player, t) or S.attackCooldown > 0 then return end
    local interval = math.floor((player.MaxFireDelay + 1) * C.autoDelayPerTear)
    local anim
    if A.R.active > 0 then
        anim = (A.P.attacks % 2 == 0) and "aatrox_ult_attack1" or "aatrox_ult_attack2"
    elseif passiveReady() then
        anim = "aatrox_passive_attack"
    else
        anim = (A.P.attacks % 2 == 0) and "aatrox_attack1" or "aatrox_attack3"
    end
    A.P.attacks = A.P.attacks + 1
    bladeHit(player, t, ad(player) * C.autoDamageMult, false)
    if passiveReady() then passiveHit(player, t) end
    Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.IMPACT, 0, t.Position, Vector(0, 0), player)
    S.attackCooldown = interval
    S.attackAnim = C.attackAnimFrames
    -- League speeds the attack animation up to fit the attack time
    playAction(anim, math.max(1, (ANIM_LEN[anim] or 1) * 0.6 * FPS / interval), dirTo(player.Position, t.Position), true)
end

local KEYS = { Q = Keyboard.KEY_Q, W = Keyboard.KEY_W, E = Keyboard.KEY_E, R = Keyboard.KEY_R }

local CASTS = { Q = castQ, W = castW, E = castE }

local function updateKit(player)
    local ci = player.ControllerIndex
    local aim = Input.GetMousePosition(true)
    -- Q/W/E: holding the key shows the indicator, releasing casts (League's quick cast with indicator).
    -- Right-click while aiming cancels, as in League.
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
    if Input.IsButtonTriggered(KEYS.R, ci) then castR(player) end
    updateQ(player)
    updateW(player)
    updateE(player)
    updateR(player)
    if A.P.cd > 0 then A.P.cd = A.P.cd - 1 end
    if A.combat > 0 then A.combat = A.combat - 1 end
    updateHops()
    S.moveLocked = A.Q.windup > 0 or A.E.dash > 0 or A.R.cast > 0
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

local function updateModel(player, moving)
    local speed = player.Velocity:Length() * FPS / LU
    local act = S.action
    if act and act.interruptible and moving and A.E.dash == 0 then S.action, act = nil, nil end
    if act then
        model.anim, model.time, model.flags = act.anim, act.t, 2
        if act.dir then model.goalYaw = yawOf(act.dir.X, act.dir.Y) end
        act.t = act.t + act.rate / FPS
        if act.t >= act.len then S.action = nil end
    else
        local anim, cycle = locomotion(moving)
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
    local base = "Idle"
    local t = S.attackTarget
    if S.attackAnim > 0 or (S.action and not S.action.interruptible) then
        S.attackAnim = math.max(0, S.attackAnim - 1)
        base = "Attack"
        if validTarget(t) then
            local dx, dy = t.Position.X - player.Position.X, t.Position.Y - player.Position.Y
            look.facing = dirName(dx, dy)
        end
    elseif player.Velocity:Length() > 0.6 then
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
        native.draw(p.X, p.Y, model.yaw, model.anim, model.time, model.scale, model.flags, m.X, m.Y)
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
        if enemy then
            S.attackTarget, S.moveTarget = enemy, nil
        else
            S.attackTarget, S.moveTarget = nil, pos
            if not S.rightWasDown then showMarker(pos) end
        end
    end
    S.rightWasDown = rightDown

    if Input.IsButtonTriggered(Keyboard.KEY_S, ci) then
        S.moveTarget, S.attackTarget = nil, nil
    end

    updateKit(player)
    autoAttack(player)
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
    -- W: the chain in flight, then the tether area around where it hit
    local W = A.W
    if W.missile and W.missile.delay == 0 then
        local m = Isaac.WorldToScreen(W.missile.pos)
        local d = W.missile.pos - pos
        native.ground("line", p.X, p.Y, d.X, d.Y, d:Length() * k, lu(K.W.width) * 0.5 * k, 0.9, 0.15, 0.1, 0.9)
    end
    if W.tethered and validTarget(W.tethered.e) then
        local a = Isaac.WorldToScreen(W.tethered.anchor)
        native.ground("ring", a.X, a.Y, 0, 1, lu(K.W.tetherRadius) * k, 2, 0.9, 0.15, 0.1, 0.8)
        local d = W.tethered.e.Position - W.tethered.anchor
        native.ground("line", a.X, a.Y, d.X, d.Y, d:Length() * k, 3, 0.9, 0.15, 0.1, 0.9)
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
end

local function cdSec(frames) return frames / FPS end

local function drawHud(player)
    local level = charLevel()
    local hp = player:GetHearts() * BLOOD_WELL_HP
    local maxhp = player:GetEffectiveMaxHearts() * BLOOD_WELL_HP
    local shield = player:GetSoulHearts() * BLOOD_WELL_HP
    native.hud(level, hp, maxhp, shield, A.well, BLOOD_WELL_HP)
    local rank = rankBasic()
    native.slot(0, "icon_passive", cdSec(A.P.cd), lerpLevel(K.P.cdFrom, K.P.cdTo), passiveReady() and 1 or 0, "")
    local qIcon = A.Q.stage == 1 and "icon_q" or ("icon_q" .. A.Q.stage)
    native.slot(1, qIcon, cdSec(A.Q.cd), at(K.Q.cd, rank), A.Q.window > 0 and 1 or 0, "")
    native.slot(2, "icon_w", cdSec(A.W.cd), at(K.W.cd, rank), 0, "")
    native.slot(3, "icon_e", cdSec(A.E.cd), at(K.E.cd, rank), 0, "")
    native.slot(4, "icon_r", A.R.active > 0 and 0 or cdSec(A.R.cd), at(K.R.cd, rankR()), A.R.active > 0 and 1 or 0,
        A.R.active > 0 and string.format("%.1f", A.R.active / FPS) or "")
    native.slot(5, "", 0, 1, 0, "x" .. player:GetNumBombs())
    local card, pill = player:GetCard(0), player:GetPill(0)
    native.slot(6, "", 0, 1, 0, (card and card > 0) and "Card" or ((pill and pill > 0) and "Pill" or ""))
    native.cursor(enemyAt(Input.GetMousePosition(true)) and 1 or 0)
end

----------------------------------------------------------------------------------------------------
-- Render: cursor and debug text (placeholder until the HUD milestone)
----------------------------------------------------------------------------------------------------
local lastAatroxState = nil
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
        drawIndicators(player)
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
    Isaac.RenderText(p .. "   Blood Well " .. math.floor(100 * A.well / BLOOD_WELL_HP) .. "%   level " .. charLevel(),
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

local function loadSettings()
    if Isaac.HasModData and not Isaac.HasModData(mod) then return end
    local data = Isaac.LoadModData(mod)
    if data == "autoaatrox=0" then autoAatrox = false end
end

local function saveSettings()
    Isaac.SaveModData(mod, autoAatrox and "autoaatrox=1" or "autoaatrox=0")
end

addCallback(ModCallbacks.MC_POST_NEW_ROOM, function()
    reset()
    A.W.missile, A.W.tethered, A.hops, A.E.dash, A.Q.windup = nil, nil, {}, 0, 0
    S.action = nil
end, "newRoom")
addCallback(ModCallbacks.MC_POST_GAME_STARTED, function(_, continued)
    reset()
    resetKit()
    S.action = nil
    loadSettings()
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

addCallback(ModCallbacks.MC_POST_UPDATE, function()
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
    elseif cmd == "autoaatrox" then
        autoAatrox = not autoAatrox
        saveSettings()
        return "Auto-start as Aatrox " .. (autoAatrox and "on" or "off")
    end
end, "command")
