-- Isaac League: entry point. Afterbirth+ Lua API only (see tools/LuaDocs in the Isaac install).
--
-- M1: Aatrox as a character with League controls.
--   Right-click ground   move there (hold to keep following the cursor)
--   Right-click enemy    walk into range and auto-attack it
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
    if S.marker and S.marker:Exists() then S.marker:Remove() end
    S.marker = Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.TARGET, 0, pos, Vector(0, 0), nil)
    S.markerTimer = C.markerFrames
end

-- Where the player should be walking this frame (nil to stand still), and whether it's a ground click.
local function steeringGoal(player)
    if validTarget(S.attackTarget) then
        local reach = C.autoRange + S.attackTarget.Size + player.Size
        if player.Position:Distance(S.attackTarget.Position) <= reach then return nil, false end
        return S.attackTarget.Position, false
    end
    S.attackTarget = nil
    return S.moveTarget, true
end

-- Movement direction as four 0..1 action values (left, right, up, down).
local function steering(player)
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
-- Per-frame logic
----------------------------------------------------------------------------------------------------
local function autoAttack(player)
    if S.attackCooldown > 0 then S.attackCooldown = S.attackCooldown - 1 end
    local t = S.attackTarget
    if not validTarget(t) then return end
    local reach = C.autoRange + t.Size + player.Size
    if player.Position:Distance(t.Position) > reach or S.attackCooldown > 0 then return end
    t:TakeDamage(player.Damage * C.autoDamageMult, 0, EntityRef(player), 0)
    Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.IMPACT, 0, t.Position, Vector(0, 0), player)
    S.attackCooldown = math.floor((player.MaxFireDelay + 1) * C.autoDelayPerTear)
    S.attackAnim = C.attackAnimFrames
end

----------------------------------------------------------------------------------------------------
-- Look: Aatrox's sprite, rendered from his League model by scripts/render_champion.py into
-- resources/gfx/generated/aatrox.anm2 (git-ignored, built from your own League files).
----------------------------------------------------------------------------------------------------
local look = { sprite = nil, anim = nil, facing = "Down", ok = false, acc = 0 }

-- 3D look: when our native layer is installed (native/, Lua5.3.3r.dll proxy) the real model is drawn with
-- OpenGL after Isaac's frame, and the sprite above stays as the fallback.
local native = IsaacLeagueNative
local NATIVE_ANIM = { Idle = "aatrox_idle1", Walk = "aatrox_sheath_run01", Attack = "aatrox_attack1" }
local model = { base = "Idle", time = 0, yaw = 0, goalYaw = 0 }
if native then log("native layer:", native.version()) else log("native layer not installed: using sprites") end

-- yaw for the native renderer: 0 = facing the camera (down), pi/2 = facing right
local function yawOf(dx, dy) return math.atan(dx, dy) end

local function turnToward(cur, goal, step)
    local d = (goal - cur + math.pi) % (2 * math.pi) - math.pi
    if math.abs(d) <= step then return goal end
    return cur + (d > 0 and step or -step)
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
    if S.attackAnim > 0 then
        S.attackAnim = S.attackAnim - 1
        base = "Attack"
        if validTarget(t) then
            local dx, dy = t.Position.X - player.Position.X, t.Position.Y - player.Position.Y
            look.facing = dirName(dx, dy)
            model.goalYaw = yawOf(dx, dy)
        end
    elseif player.Velocity:Length() > 0.6 then
        base = "Walk"
        look.facing = dirName(player.Velocity.X, player.Velocity.Y)
        model.goalYaw = yawOf(player.Velocity.X, player.Velocity.Y)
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
    if base ~= model.base or (base == "Attack" and S.attackAnim == C.attackAnimFrames - 1) then
        model.base, model.time = base, 0
    end
    model.time = model.time + rate / 30
    model.yaw = turnToward(model.yaw, model.goalYaw, 0.5)   -- League turns fast; ~6 updates for a half turn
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
    if native then
        local p = Isaac.WorldToScreen(player.Position)
        native.draw(p.X, p.Y, model.yaw, NATIVE_ANIM[model.base], model.time, 1)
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

    autoAttack(player)
    updateLook(player)

    if S.markerTimer > 0 then
        S.markerTimer = S.markerTimer - 1
        if S.markerTimer == 0 and S.marker and S.marker:Exists() then S.marker:Remove() end
    end
end
addCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPlayerUpdate, "playerUpdate")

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
    Isaac.RenderText("IsaacLeague: Aatrox id " .. AATROX .. ", you are type " .. player:GetPlayerType()
        .. (on and " [Aatrox controls]" or ""), 50, 30, 1, 1, 1, 0.6)
    Isaac.RenderText(native and native.status() or "native layer not installed (sprites)", 50, 42, 1, 1, 1, 0.6)
    if not on then return end
    local m = Isaac.WorldToRenderPosition(Input.GetMousePosition(true))
    Isaac.RenderText("+", m.X - 3, m.Y - 6, 1, 0.3, 0.3, 1)
    local t = validTarget(S.attackTarget) and "attacking" or (S.moveTarget and "moving" or "idle")
    Isaac.RenderText("Aatrox (M1): " .. t, 50, 250, 1, 0.4, 0.4, 0.8)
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

addCallback(ModCallbacks.MC_POST_NEW_ROOM, reset, "newRoom")
addCallback(ModCallbacks.MC_POST_GAME_STARTED, function(_, continued)
    reset()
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
