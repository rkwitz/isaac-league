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
}

----------------------------------------------------------------------------------------------------
-- State
----------------------------------------------------------------------------------------------------
local AATROX = Isaac.GetPlayerTypeByName("Aatrox")   -- -1 if content/players.xml didn't load
local forceAatrox = false                              -- set by the `aatrox` console command

local S = {
    moveTarget = nil,     -- Vector, world position to walk to
    attackTarget = nil,   -- Entity to walk to and auto-attack
    attackCooldown = 0,   -- frames until the next auto
    rightWasDown = false,
    marker = nil,         -- EntityEffect for the move marker
    markerTimer = 0,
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

    local key = REMAP[action]
    if key ~= nil then
        if hook == InputHook.IS_ACTION_TRIGGERED then return Input.IsButtonTriggered(key, ci) end
        if hook == InputHook.IS_ACTION_PRESSED then return Input.IsButtonPressed(key, ci) end
        return Input.IsButtonPressed(key, ci) and 1.0 or 0.0
    end
    return nil
end
mod:AddCallback(ModCallbacks.MC_INPUT_ACTION, onInputAction)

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
end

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

    if S.markerTimer > 0 then
        S.markerTimer = S.markerTimer - 1
        if S.markerTimer == 0 and S.marker and S.marker:Exists() then S.marker:Remove() end
    end
end
mod:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, onPlayerUpdate)

----------------------------------------------------------------------------------------------------
-- Render: cursor and debug text (placeholder until the HUD milestone)
----------------------------------------------------------------------------------------------------
local function onRender()
    local player = getPlayer()
    if not isAatrox(player) then return end
    local m = Isaac.WorldToRenderPosition(Input.GetMousePosition(true))
    Isaac.RenderText("+", m.X - 3, m.Y - 6, 1, 0.3, 0.3, 1)
    local t = validTarget(S.attackTarget) and "attacking" or (S.moveTarget and "moving" or "idle")
    Isaac.RenderText("Aatrox (M1): " .. t, 50, 250, 1, 0.4, 0.4, 0.8)
end
mod:AddCallback(ModCallbacks.MC_POST_RENDER, onRender)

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

mod:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, reset)
mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, function(_, continued)
    reset()
    loadSettings()
    local player = getPlayer()
    Isaac.DebugString("[IsaacLeague] loaded, Aatrox player type = " .. tostring(AATROX))
    if autoAatrox and not continued and AATROX >= 0 and player:GetPlayerType() ~= AATROX then
        pendingRestart = true   -- run the command next frame, not from inside the start callback
    end
end)

mod:AddCallback(ModCallbacks.MC_POST_UPDATE, function()
    if pendingRestart then
        pendingRestart = false
        Isaac.DebugString("[IsaacLeague] restarting as Aatrox")
        Isaac.ExecuteCommand("restart " .. AATROX)
    end
end)

mod:AddCallback(ModCallbacks.MC_EXECUTE_CMD, function(_, cmd, params)
    if cmd == "aatrox" then
        forceAatrox = not forceAatrox
        reset()
        return "Aatrox controls " .. (forceAatrox and "on" or "off")
    elseif cmd == "autoaatrox" then
        autoAatrox = not autoAatrox
        saveSettings()
        return "Auto-start as Aatrox " .. (autoAatrox and "on" or "off")
    end
end)
