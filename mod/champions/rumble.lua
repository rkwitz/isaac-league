-- Rumble. Numbers from ../reference/league/rumble (scripts/champ_info.py rumble), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local RU = {}
RU.HEAT_PER_CAST = 20                       -- InitialHeatCost / HeatCost / FirstCastHeatCost
RU.Q_RANGE, RU.Q_ANGLE = 600, 64            -- castConeDistance ~600, castConeAngle 32 each side
RU.E_RANGE, RU.E_SPEED, RU.E_W = 950, 2000, 60   -- RumbleGrenadeMissile
RU.R_LEN, RU.R_W, RU.R_SPEED = 1000, 200, 1600   -- wiki: a 1000 trail; RumbleCarpetBombMissile 200 wide at 1600
RU.DECAY_DELAY = 1                          -- seconds after a cast before Heat cools (the bins give only the rate)

function RU.p(T) return T.state().p end
function RU.dangerZone(T) local p = RU.p(T); return p.heat >= D.passive.dv.DangerZoneHeat and p.over <= 0 end
function RU.canCast(T) local K = T.state(); return K ~= nil and K.p.over <= 0 end

-- Junkyard Titan: casts add Heat; at OverheatingHeat he overheats (silenced, attack speed, on-hit damage) for
-- OverheatDuration s, then cools to 0
function RU.heat(T, amt)
    local p, pv = RU.p(T), D.passive
    local was = p.heat >= pv.dv.DangerZoneHeat
    p.heat = math.min(pv.dv.OverheatingHeat, p.heat + amt)
    p.cool = T.frames(RU.DECAY_DELAY)
    if p.heat >= pv.dv.OverheatingHeat then
        p.over = T.frames(pv.dv.OverheatDuration)
        T.buff("Overheat", { as = T.calc(pv, "OverheatAS", 1), seconds = pv.dv.OverheatDuration })
        T.play("sfx_Rumble_RumbleP_OnBuffActivate", 0.9)
        T.vo("vo_Rumble_Spell3DPCast", 0.7)
        if p.dzFx then T.vfxStop(p.dzFx); p.dzFx = nil end
        p.overFx = T.vfx("Rumble_P_buf", { model = true, track = pv.dv.OverheatDuration })
        p.overFx2 = T.vfx("Rumble_P_booster", { model = true, track = pv.dv.OverheatDuration })
    elseif not was and p.heat >= pv.dv.DangerZoneHeat and not p.dzFx then
        p.dzFx = T.vfx("Rumble_P_buf_light_01", { model = true, track = 60 })
    end
end

-- Flamespitter: a tick every TickRate s for FlamespitterDuration s to everything in the cone toward the cursor
function RU.qTick(T, player, q)
    local sp = D.Q
    q.left = q.left - 1
    local dir = T.dirTo(player.Position, T.mouse())
    T.moveVfx(q.fx, player.Position, dir)
    q.wait = q.wait - 1
    if q.wait <= 0 then
        q.wait = T.frames(sp.dv.TickRate)
        local mult = q.dz and sp.dv.OverheatMulti or 1
        local flat = T.calc(sp, "FlatDamage", q.rank) * mult / sp.dv.TotalTicks
        local frac = T.val(sp.dv.HealthDamage, q.rank) * mult / sp.dv.TotalTicks
        local cap = T.calc(sp, "MonsterCap", q.rank) / sp.dv.TotalTicks
        for _, e in ipairs(T.inCone(player.Position, dir, RU.Q_RANGE, RU.Q_ANGLE)) do
            if not e.isGrid and T.validTarget(e) then
                T.damage(player, e, flat, "magic", true)
                T.maxHpDamage(player, e, frac, "magic", cap)
                if T.frame() % 2 == 0 then T.vfx("Rumble_Q_hit", { follow = e, height = T.midHeight(e) }) end
            end
        end
    end
    return q.left <= 0
end

-- The Equalizer: rockets fly to points along the line, each leaving burning ground for TrailDuration s
function RU.rTick(T, player, r)
    local sp = D.R
    for _, k in ipairs(r.rockets) do
        if not k.landed then
            local d = k.to - k.pos
            local step = T.perFrame(RU.R_SPEED)
            if d:Length() <= step then
                k.landed, k.pos = true, k.to
                T.vfxStop(k.fx)
                T.vfx("Rumble_R_Impact", { pos = k.to })
                k.burn = T.vfx("Rumble_R_Burn", { pos = k.to, track = sp.dv.TrailDuration })
                T.play("sfx_Rumble_RumbleREffect_hit", 0.5)
            else
                k.pos = k.pos + d:Resized(step)
                T.moveVfx(k.fx, k.pos, d:Normalized())
            end
        end
    end
    r.left = r.left - 1
    r.wait = r.wait - 1
    if r.wait <= 0 then
        r.wait = T.frames(sp.dv.TickRate)
        local amt = T.calc(sp, "DamagePerSecond", r.rank) * sp.dv.TickRate
        local seen = {}
        for _, k in ipairs(r.rockets) do
            if k.landed then
                for _, e in ipairs(T.enemiesNear(k.pos, T.lu(RU.R_W) * 0.75)) do
                    if not e.isGrid then seen[GetPtrHash(e)] = e end
                end
            end
        end
        for h, e in pairs(seen) do r.burning[h] = { e = e, left = T.frames(sp.dv.BurnLingerTime) } end
        for h, b in pairs(r.burning) do
            if not T.validTarget(b.e) then r.burning[h] = nil
            else
                T.damage(player, b.e, amt, "magic", true)
                if seen[h] then T.slow(b.e, sp.dv.SlowAmount / 100, 0.5) end
            end
        end
    end
    for h, b in pairs(r.burning) do
        b.left = b.left - 1
        if b.left <= 0 and r.left > 0 then r.burning[h] = nil end
    end
    if r.left <= 0 then   -- the trail is out; enemies still on fire burn BurnLingerTime s longer
        local any = false
        for h, b in pairs(r.burning) do if b.left > 0 then any = true end end
        return not any
    end
    return false
end

local kit = T.define("rumble", {
    base = { hp = 640, hpLvl = 105, regen = 7, regenLvl = 0.6, ad = 64, adLvl = 3.2, armor = 36, armorLvl = 4.7, mr = 28, mrLvl = 1.55, ms = 345, range = 125, as = 0.644, asLvl = 0.0185, windupOffset = -0.1 },
    -- resource type 7: Heat (hooks.resource), no mana
    anims = {
        idle = "rumble_idle1", run = "rumble_run_60fps", death = "rumble_death", runSpeed = 345,   -- the run clip's feet aren't found: his base MS
        len = {
            rumble_attack1 = 1.03, rumble_attack2 = 1.03, rumble_attack3 = 1.03, rumble_channel = 1.03,
            rumble_channel_windup = 1.03, rumble_crit = 1.03, rumble_dance = 4.87, rumble_death = 6.03,
            rumble_idle1 = 4.3, rumble_idle2 = 5.37, rumble_idle3 = 5.6, rumble_joke = 10.03,
            rumble_laugh = 9.87, rumble_run_60fps = 1.03, rumble_spell1_60fps = 3.03, rumble_spell2 = 1.53,
            rumble_spell3 = 1.03, rumble_spell4_60fps = 1.03, rumble_taunt = 6,
        },
        impact = { rumble_attack1 = 11, rumble_attack2 = 11, rumble_crit = 11 },   -- castFrame
    },
    attack = {
        anims = { "rumble_attack1", "rumble_attack2" }, crit = "rumble_crit",
        snd = { "sfx_Rumble_RumbleBasicAttack", "sfx_Rumble_RumbleBasicAttack2" },
        hit = "Rumble_BA_tar_01",
    },
    greet = "vo_Rumble_Move2DStandard",
    killVo = "vo_Rumble_Laugh3DGeneral",
    -- Junkyard Titan: RU.heat; Heat is his bar (hooks.resource) and cools at HeatDecayPerS after RU.DECAY_DELAY s
    passive = {
        name = "Junkyard Titan",
        dv = { OverheatDuration = 4, DangerZoneHeat = 50, OverheatingHeat = 150, OverheatPercBonusDamage = 0.04, MonsterCap = 80, HeatDecayPerS = -10 },
        calc = {
            TotalBaseDamage = function(T, v, c) return T.byLevel(5, 40) + 0.25 * T.ap() end,
            OverheatAS = function(T, v, c) return T.byLevel(0.3, 1) end,
            MonsterCapScaling = function(T, v, c) return T.byLevel(90, 175) end,
        },
        pct = { OverheatAS = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    Q = {
        name = "Flamespitter", spell = "RumbleFlameThrower",
        kind = "custom", canCast = RU.canCast,
        cd = { 10, 10, 9, 8, 7, 6, 6 }, cast = 0, range = RU.Q_RANGE, angle = RU.Q_ANGLE,
        snd = { cast = false, mis = false, hit = false },
        dv = { BaseDamage = { 25, 50, 75, 100, 125, 150, 175 }, MinionMod = 0.7, HealthDamage = { 0.055, 0.06, 0.065, 0.07, 0.075, 0.08, 0.085 }, APRatio = 1.05, OverheatMulti = 1.5, FlamespitterDuration = 3, DebuffTicks = 3, TickRate = 0.25, TotalTicks = 12, InitialHeatCost = 20, BurnDuration = 0.6 },
        calc = {
            FlatDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            MinionDamage = function(T, v, c) return (c("FlatDamage")) * (v("MinionMod")) end,
            EmpoweredDamage = function(T, v, c) return (c("FlatDamage")) * (v("OverheatMulti")) end,
            EmpoweredHealth = function(T, v, c) return (v("HealthDamage")) * (v("OverheatMulti")) end,
            MonsterCap = function(T, v, c) return T.byLevel(65, 300) end,
        },
        pct = { EmpoweredHealth = true },
        fire = function(T, ctx)
            local p, sp = RU.p(T), ctx.sp
            local dz = RU.dangerZone(T)
            T.play("sfx_Rumble_RumbleQ_OnCast", 0.9)
            T.play("sfx_Rumble_RumbleQ_OnBuffActivate", 0.7)
            T.vo(dz and "vo_Rumble_RumbleFlameThrowerVODangerZone_cast3D" or "vo_Rumble_RumbleFlameThrowerVO_cast3D", 0.5)
            if p.q then T.vfxStop(p.q.fx) end
            p.q = { left = T.frames(sp.dv.FlamespitterDuration), wait = 1, rank = ctx.rank, dz = dz,
                fx = T.vfx(dz and "Rumble_Q_cas_02" or "Rumble_Q_cas_01", { pos = ctx.player.Position, dir = ctx.dir, height = 40, track = sp.dv.FlamespitterDuration }) }
            RU.heat(T, sp.dv.InitialHeatCost)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    W = {
        name = "Scrap Shield", spell = "RumbleShield",
        kind = "self", canCast = RU.canCast,
        cd = 6, cast = 0, anim = "rumble_spell2",
        snd = { cast = false, mis = false, hit = false },
        dv = { HeatCost = 20, BaseShield = { -5, 25, 55, 85, 115, 145, 175 }, HealthShield = 0.04, MoveSpeed = { 0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35 }, APRatio = 0.3, ShieldDuration = 1.5, MoveSpeedDuration = 1, Effect1Amount = { 60, 60, 90, 120, 150, 180, 210 }, Effect2Amount = { 10, 10, 15, 20, 25, 30, 30 }, Effect3Amount = 20, Effect5Amount = 1.5, Effect6Amount = 1 },
        calc = {
            TotalShield = function(T, v, c) return v("BaseShield") + v("APRatio") * T.ap() + v("HealthShield") * T.maxHp() end,
            EmpoweredShield = function(T, v, c) return (c("TotalShield")) * (1.5) end,
            EmpoweredMS = function(T, v, c) return (v("MoveSpeed")) * (1.5) end,
        },
        pct = { EmpoweredMS = true },
        fire = function(T, ctx)
            local p, sp, r = RU.p(T), ctx.sp, ctx.rank
            local dz = RU.dangerZone(T)
            local mult = dz and 1.5 or 1
            T.play("sfx_Rumble_RumbleW_OnCast", 0.9)
            T.play("sfx_Rumble_RumbleW_OnBuffActivate", 0.7)
            p.wSh = T.shield(T.calc(sp, "TotalShield", r) * mult, sp.dv.ShieldDuration)
            if p.wFx then T.vfxStop(p.wFx) end
            p.wFx = T.vfx("Rumble_W_shield_01", { model = true, track = sp.dv.ShieldDuration })
            T.vfx("Rumble_W_Speed_buf", { model = true, track = sp.dv.MoveSpeedDuration })
            T.vfx("Rumble_W_Speed_buf_booster", { model = true, track = sp.dv.MoveSpeedDuration })
            T.buff("ScrapShield", { ms = T.val(sp.dv.MoveSpeed, r) * mult, seconds = sp.dv.MoveSpeedDuration })
            RU.heat(T, sp.dv.HeatCost)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Electro Harpoon: 950 at 2000, the first enemy; an enemy still slowed by it takes the empowered Slow. Its
    -- Magic Resist shred does nothing (Isaac's enemies have none)
    E = {
        name = "Electro Harpoon", spell = "RumbleGrenade",
        kind = "custom", canCast = RU.canCast,
        cd = 0.5, cast = 0.25, anim = "rumble_spell3", range = RU.E_RANGE, width = RU.E_W,
        charges = 2, chargeCd = "AmmoRechargeTime",
        snd = { cast = false, mis = false, hit = false },
        dv = { BaseDamage = { 30, 55, 80, 105, 130, 155, 180 }, FirstCastHeatCost = 20, PercMagicPen = { 0.08, 0.1, 0.12, 0.14, 0.16, 0.18, 0.2 }, EnhancedMagicPen = { 0.16, 0.2, 0.24, 0.28, 0.32, 0.36, 0.4 }, ShredDuration = 4, SlowDuration = 2, BaseSlowAmount = { 10, 15, 20, 25, 30, 35, 40 }, EmpoweredSlowAmount = { 20, 30, 40, 50, 60, 70, 80 }, AmmoRechargeTime = 6 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.5 * T.ap() end,
            EmpDamage = function(T, v, c) return (c("TotalDamage")) * (1.5) end,
        },
        fire = function(T, ctx)
            local player, sp, r = ctx.player, ctx.sp, ctx.rank
            local p = RU.p(T)
            local dz = RU.dangerZone(T)
            T.play("sfx_Rumble_RumbleE_OnCast", 0.9)
            T.play(dz and "sfx_Rumble_RumbleEMissileDangerZone_OnMissileLaunch" or "sfx_Rumble_RumbleEMissile_OnMissileLaunch", 0.8)
            T.vfx("Rumble_E_cas", { model = true })
            T.vfx("Rumble_E_cas_spike", { model = true })
            T.launch(ctx, { dir = ctx.dir, range = RU.E_RANGE, speed = RU.E_SPEED, width = RU.E_W, height = 50,
                vfx = dz and "Rumble_E_mis_02" or "Rumble_E_mis",
                onArrive = function(T, c, e)
                    if e.isGrid or not T.validTarget(e) then return end
                    local mult = dz and 1.5 or 1
                    T.damage(player, e, T.calc(sp, "TotalDamage", r) * mult, "magic", true)
                    T.vfx("Rumble_E_tar", { follow = e, height = T.midHeight(e) })
                    if dz then T.vfx("rumble_taze_tar_dangerZone_BV2", { follow = e, height = T.midHeight(e) }) end
                    T.play("sfx_Rumble_RumbleEMissile_hit", 0.8)
                    if not T.validTarget(e) then return end
                    local h = GetPtrHash(e)
                    local again = (p.eSlowed[h] or 0) > T.frame()
                    local slow = T.val(again and sp.dv.EmpoweredSlowAmount or sp.dv.BaseSlowAmount, r) / 100 * mult
                    T.slow(e, math.min(0.9, slow), sp.dv.SlowDuration)
                    p.eSlowed[h] = T.frame() + T.frames(sp.dv.SlowDuration)
                end })
            RU.heat(T, sp.dv.FirstCastHeatCost)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- The Equalizer: NumMissiles rockets to a RU.R_LEN line from the cursor point, away from Rumble (League's
    -- click-and-drag reads as the cast direction); the trail burns RU.rTick
    R = {
        name = "The Equalizer", spell = "RumbleCarpetBomb",
        kind = "custom", canCast = RU.canCast,
        cd = { 130, 130, 105, 80, 80, 80, 80 }, cast = 0.25, anim = "rumble_spell4_60fps", range = 1700, width = RU.R_W,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Rumble_RumbleCarpetBomb_cast3D", voChance = 1,
        dv = { NumMissiles = 6, TrailDuration = 4.5, TickRate = 0.25, SlowAmount = 35, BaseDamagePerSecond = { 40, 120, 200, 280, 360, 440, 520 }, MaxBurnSeconds = 5, BurnLingerTime = 1, Effect6Amount = 6 },
        calc = {
            DamagePerSecond = function(T, v, c) return v("BaseDamagePerSecond") + 0.4 * T.ap() end,
            TotalDamage = function(T, v, c) return (c("DamagePerSecond")) * (v("TrailDuration")) end,
        },
        fire = function(T, ctx)
            local player, sp = ctx.player, ctx.sp
            local p = RU.p(T)
            T.play("sfx_Rumble_RumbleR_OnCast", 0.9)
            T.play("sfx_Rumble_RumbleREffect_missilelaunch", 0.8)
            T.play("sfx_Rumble_RumbleREffect_buffactivate", 0.6)
            T.vfx("Rumble_R_cas", { model = true })
            T.vfx("Rumble_R_cas_rocket", { model = true })
            local n = sp.dv.NumMissiles
            local r = { left = T.frames(sp.dv.TrailDuration + 0.4), wait = T.frames(0.4), rank = ctx.rank, rockets = {}, burning = {} }
            for i = 0, n - 1 do
                local to = ctx.point + ctx.dir * T.lu(RU.R_LEN * i / (n - 1))
                to = Game():GetRoom():GetClampedPosition(to, 10)
                local from = player.Position
                r.rockets[#r.rockets + 1] = { pos = from, to = to,
                    fx = T.vfx("Rumble_R_mis_01", { pos = from, dir = T.dirTo(from, to), height = 60, track = 3 }) }
            end
            p.r[#p.r + 1] = r
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { heat = 0, over = 0, cool = 0, eSlowed = {}, r = {} } end,
        resource = function(T) local K = T.state(); return K and K.p.heat or 0, D.passive.dv.OverheatingHeat end,
        locomotion = function(T, moving) local K = T.state(); if moving and K and K.p.q then return "rumble_spell1_60fps", 345 end end,
        attackAnim = function(T, n, player, t)
            local p = RU.p(T)
            local i = n % 2 + 1
            if p.over > 0 then return i == 1 and "rumble_attack1" or "rumble_attack2", "sfx_Rumble_RumblePAttack" end
            T.vo(i == 1 and "vo_Rumble_RumbleBasicAttack_cast3D" or "vo_Rumble_RumbleBasicAttack2_cast3D", 0.1)
            return i == 1 and "rumble_attack1" or "rumble_attack2", i == 1 and "sfx_Rumble_RumbleBasicAttack" or "sfx_Rumble_RumbleBasicAttack2"
        end,
        -- overheated attacks: TotalBaseDamage + OverheatPercBonusDamage max health (MonsterCapScaling off champions)
        onAutoHit = function(T, player, t)
            local p, pv = RU.p(T), D.passive
            if p.over <= 0 or t.isGrid or not T.validTarget(t) then return end
            T.damage(player, t, T.calc(pv, "TotalBaseDamage", 1), "magic", true)
            T.maxHpDamage(player, t, pv.dv.OverheatPercBonusDamage, "magic", T.calc(pv, "MonsterCapScaling", 1))
            T.vfx("Rumble_P_Overheat_attack_01", { follow = t, height = T.midHeight(t) })
        end,
        tick = function(T, player)
            local p, pv = RU.p(T), D.passive
            if p.over > 0 then
                p.over = p.over - 1
                p.heat = pv.dv.OverheatingHeat * p.over / T.frames(pv.dv.OverheatDuration)   -- drains to 0
                if p.over <= 0 then
                    p.heat = 0
                    T.play("sfx_Rumble_RumbleP_OnBuffDeactivate", 0.7)
                    T.vo("vo_Rumble_Spell3DPEnd", 0.5)
                    if p.overFx then T.vfxStop(p.overFx); p.overFx = nil end
                    if p.overFx2 then T.vfxStop(p.overFx2); p.overFx2 = nil end
                end
            elseif p.cool > 0 then p.cool = p.cool - 1
            elseif p.heat > 0 and not p.q then
                p.heat = math.max(0, p.heat + pv.dv.HeatDecayPerS / T.FPS)
            end
            if p.dzFx and (p.heat < pv.dv.DangerZoneHeat or p.over > 0) then T.vfxStop(p.dzFx); p.dzFx = nil end
            if p.q and RU.qTick(T, player, p.q) then T.vfxStop(p.q.fx); p.q = nil end
            for i = #p.r, 1, -1 do
                local r = p.r[i]
                if RU.rTick(T, player, r) then
                    for _, k in ipairs(r.rockets) do T.vfxStop(k.fx); if k.burn then T.vfxStop(k.burn) end end
                    table.remove(p.r, i)
                end
            end
            if p.wFx and (not p.wSh or p.wSh.left <= 0 or p.wSh.amount <= 0) then
                T.vfxStop(p.wFx); p.wFx, p.wSh = nil, nil
                T.play("sfx_Rumble_RumbleW_OnBuffDeactivate", 0.5)
            end
        end,
    },
}) D = kit.def
