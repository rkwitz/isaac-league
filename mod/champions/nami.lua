-- Nami. Numbers from ../reference/league/nami (scripts/champ_info.py nami), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local NA = {}
NA.Q_FLY = 0.7                                           -- NamiQMissile mTravelTime: the bubble lands
NA.W_SPEED, NA.W_BOUNCE_SPEED, NA.W_BOUNCE = 2500, 1500, 800   -- NamiWEnemy/Ally, NamiWMissile*; wiki: bounces within 800
NA.R_LEN, NA.R_SPEED, NA.R_W = 2750, 850, 250            -- NamiRMissile

-- Surging Tides: her abilities reaching her (W's heal, E, R's cast) give TotalMSBonus move speed decaying over 1.5 s
-- (double from Tidal Wave)
function NA.tides(T, mult)
    local sp = D.passive
    local flat = T.calc(sp, "TotalMSBonus", 1) * (mult or 1)
    T.buff("Tides", { ms = flat / math.max(1, T.ms()), seconds = sp.dv.BuffDuration, decay = true })
    T.vfx("Nami_P_buf", { model = true, track = sp.dv.BuffDuration })
end

-- Ebb and Flow: water to an enemy (or Nami) that bounces up to two more times within 800, enemy to Nami to enemy,
-- each bounce BounceScaling stronger or weaker: TotalDamage to enemies, TotalHeal to her
function NA.hop(T, ctx, from, to, mult, n, speed)
    local p = T.state().p
    local self = to == "self"
    local player = ctx.player
    local tpos = self and player.Position or to.Position
    local fly = math.max(1, math.floor(from:Distance(tpos) / T.lu(speed) * T.FPS))
    T.vfx(self and "Nami_W_Mis_Heal" or "Nami_W_Mis_Enemy", { pos = from, target = self and player or to, height = 60,
          targetHeight = self and 60 or T.midHeight(to), track = fly / T.FPS })
    p.hops[#p.hops + 1] = { ctx = ctx, to = to, mult = mult, n = n, left = fly }
end

function NA.land(T, h)
    local ctx, sp, player = h.ctx, D.W, h.ctx.player
    ctx.done = ctx.done or {}
    local at
    if h.to == "self" then
        at = player.Position
        ctx.done.self = true
        T.heal(player, T.calc(sp, "TotalHeal", ctx.rank) * h.mult)
        T.vfx("Nami_W_heal", { model = true })
        T.play("sfx_Nami_NamiWMissileAlly_hit", 0.8)
        NA.tides(T)
    else
        local e = h.to
        if not T.validTarget(e) then return end
        at = e.Position
        ctx.done[GetPtrHash(e)] = true
        ctx.hits = {}
        T.hit(ctx, e, h.mult)
        T.vfx("Nami_W_tar_enemy", { follow = e, height = T.midHeight(e) })
    end
    if h.n >= D.W.dv.MaxTargets then return end
    local mult = h.mult * (1 + T.calc(sp, "BounceScaling", ctx.rank))
    local r = T.lu(NA.W_BOUNCE)
    if h.to ~= "self" then
        if not ctx.done.self and player.Position:Distance(at) <= r then
            T.play("sfx_Nami_NamiWMissileAlly_missilelaunch", 0.6)
            NA.hop(T, ctx, at, "self", mult, h.n + 1, NA.W_BOUNCE_SPEED)
        end
    else
        local best, bd
        for _, e in ipairs(T.enemiesNear(at, r)) do
            if not e.isGrid and T.validTarget(e) and not ctx.done[GetPtrHash(e)] then
                local d = e.Position:Distance(at) - (T.isChampion(e) and 10000 or 0)
                if not bd or d < bd then best, bd = e, d end
            end
        end
        if best then T.play("sfx_Nami_NamiW_missilelaunch", 0.6); NA.hop(T, ctx, at, best, mult, h.n + 1, NA.W_BOUNCE_SPEED) end
    end
end

-- Tidecaller's Blessing: her next HitCount attacks or abilities within BuffDuration slow by TotalSlow for 1 s and
-- deal TotalDamage more magic damage (AoeMod of that to non-champions from her area abilities)
function NA.bless(T, player, e, area)
    local p = T.state().p
    if not p.e or e.isGrid or not T.validTarget(e) then return end
    local sp = D.E
    local dmg = T.calc(sp, "TotalDamage", p.e.rank)
    if area and not T.isChampion(e) then dmg = dmg * T.calc(sp, "AoeMod", p.e.rank) end
    T.damage(player, e, dmg, "magic")
    T.slow(e, T.calc(sp, "TotalSlow", p.e.rank), sp.dv.SlowDuration)
    T.vfx("Nami_E_tar", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Nami_NamiE_OnHit", 0.6)
end

function NA.useBless(T)
    local p = T.state().p
    if not p.e then return end
    p.e.n = p.e.n - 1
    T.vfxStop(p.e.counter)
    if p.e.n <= 0 then NA.endBless(T)
    else p.e.counter = T.vfx("Nami_E_Counter_0" .. p.e.n, { model = true, track = p.e.left / T.FPS }) end
end

function NA.endBless(T)
    local p = T.state().p
    if not p.e then return end
    T.vfxStop(p.e.fx); T.vfxStop(p.e.counter)
    p.e = nil
    T.play("sfx_Nami_NamiE_OnBuffDeactivate", 0.5)
end

local kit = T.define("nami", {
    base = { hp = 560, hpLvl = 88, regen = 5.5, regenLvl = 0.55, ad = 54, adLvl = 3.1, armor = 29, armorLvl = 5.2, mr = 30, mrLvl = 1.3, ms = 335, range = 550, as = 0.644, asLvl = 0.0261, windupOffset = -0.12 },
    mana = { 365, 43, 2.3, 0.08 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "nami_idle1", run = "nami_run", death = "nami_death", runSpeed = 335,   -- base move speed: she swims on a tail, no feet to measure
        spawn = "nami_recall_winddown",   -- played in the recall arrival beam
        len = {
            nami_attack1 = 1.63, nami_attack2 = 1.53, nami_channel = 1.03, nami_channel_windup = 0.77,
            nami_channelwindup = 1, nami_crit = 1.63, nami_dance = 9.63, nami_death = 3.7,
            nami_idle1 = 2.17, nami_idle2 = 3.03, nami_idle3 = 3.33, nami_idle4 = 6.5,
            nami_idle_leadin2 = 1.67, nami_idle_leadin3 = 1.87, nami_idle_leadin4 = 1.63, nami_joke = 4.53,
            nami_laugh = 1.7, nami_recall = 1.37, nami_recall_winddown = 1.63, nami_recall_windup = 2.03,
            nami_run = 4.27, nami_run_c = 4.2, nami_run_l = 2.03, nami_spell1 = 1.63,
            nami_spell2 = 2.13, nami_spell3 = 0.97, nami_spell4 = 1.7, nami_taunt = 6.23,
        },
        impact = { nami_attack1 = 7.5, nami_attack2 = 7.5, nami_crit = 11 },   -- castFrame
    },
    attack = {
        anims = { "nami_attack1", "nami_attack2" }, crit = "nami_crit",
        snd = { "sfx_Nami_NamiBasicAttack", "sfx_Nami_NamiBasicAttack2" },
        missile = { vfx = "Nami_BA_mis", speed = 1500 },
        hit = "Nami_BA_tar", critHit = "Nami_BA_tar",
    },
    greet = "vo_Nami_Move2DStandard",
    killVo = "vo_Nami_Laugh3DGeneral",
    -- Surging Tides: her abilities reaching her give TotalMSBonus move speed decaying over 1.5 s (double from R)
    passive = {
        name = "Surging Tides",
        dv = { FlatMS = 100, BuffDuration = 1.5, UltMult = 2 },
        calc = {
            TotalMSBonus = function(T, v, c) return v("FlatMS") + 0.25 * T.ap() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Aqua Prison: a bubble to a point within 850 landing 0.7 s later (200): TotalDamageTT and 1.5 s suspended
    Q = {
        name = "Aqua Prison", spell = "NamiQ",
        kind = "circle",
        cd = { 12, 12, 11, 10, 9, 8, 8 }, cost = 60, cast = 0.25, anim = "nami_spell1", range = 850, radius = 200,
        vfx = { cast = "Nami_Q_cas", hit = "Nami_Q_tar" },
        dv = { BaseDamage = { 35, 90, 145, 200, 255, 310, 365 }, APRatio = 0.5, StunDuration = 1.5, Effect1Amount = { 20, 75, 130, 185, 240, 295, 350 }, Effect2Amount = 1.5 },
        calc = {
            TotalDamageTT = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamageTT", type = "magic" },
        snd = { cast = "sfx_Nami_NamiQ_OnCast", mis = false, hit = "sfx_Nami_NamiQ_hit" },
        vo = "vo_Nami_NamiQ_cast3D",
        fire = function(T, ctx)
            local sp, player, to = ctx.sp, ctx.player, ctx.point
            local dist = math.max(1, to:Distance(player.Position) / T.lu(1))
            T.play("sfx_Nami_NamiQMissile_OnMissileLaunch", 0.8)
            T.launch(ctx, { dir = T.dirTo(player.Position, to), range = dist, speed = dist / NA.Q_FLY, width = 1, vfx = "Nami_Q_Mis", height = 80, pierce = true, spec = {} })
            T.vfx("Nami_Q_indicator_green", { pos = to, track = NA.Q_FLY })
            T.zone(ctx, to, { radius = sp.radius, delay = NA.Q_FLY,
                onLand = function(T) T.vfx("Nami_Q_pop", { pos = to }); T.vfx("Nami_Q_aoe_ground", { pos = to }) end,
                spec = { dmg = sp.dmg, vfx = sp.vfx, snd = sp.snd, onHit = function(T, c, e)
                    if e.isGrid or not T.validTarget(e) then return end
                    T.knockUp(e, sp.dv.StunDuration)
                    T.vfx("Nami_Q_debuff", { follow = e, height = T.midHeight(e), track = sp.dv.StunDuration })
                    T.play("sfx_Nami_NamiQDebuff_OnBuffActivate", 0.6)
                end } })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ebb and Flow: water to the enemy at the cursor within 725, or to Nami herself; it bounces enemy to Nami to
    -- enemy (800 apart, up to MaxTargets), each bounce BounceScaling stronger or weaker
    W = {
        name = "Ebb and Flow", spell = "NamiW",
        kind = "self",
        cd = 10, cost = { 70, 75, 80, 85, 90, 90 }, cast = 0.25, anim = "nami_spell2", range = 725,
        dv = { BaseDamage = { 25, 60, 95, 130, 165, 200, 235 }, BaseHeal = { 30, 55, 80, 105, 130, 155, 180 }, DamageAPRatio = 0.5, HealAPRatio = 0.4, BounceRatio = -20, BounceRatioScaling = 0.15, MaxTargets = 3 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("DamageAPRatio") * T.ap() end,
            TotalHeal = function(T, v, c) return v("BaseHeal") + v("HealAPRatio") * T.ap() end,
            BounceScaling = function(T, v, c) return (v("BounceRatio") + v("BounceRatioScaling") * T.ap()) * (0.01) end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Nami_NamiW_OnCast", mis = false, hit = "sfx_Nami_NamiW_hit" },
        fire = function(T, ctx)
            local player = ctx.player
            local e = ctx.aim and T.targetAt(player, ctx.aim, ctx.sp.range)
            ctx.done = {}
            T.play("sfx_Nami_NamiW_missilelaunch", 0.8)
            if e then NA.hop(T, ctx, player.Position, e, 1, 1, NA.W_SPEED)
            else NA.land(T, { ctx = ctx, to = "self", mult = 1, n = 1 }) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Tidecaller's Blessing (on herself): her next HitCount attacks or abilities within BuffDuration slow by
    -- TotalSlow for 1 s and deal TotalDamage more magic damage
    E = {
        name = "Tidecaller's Blessing", spell = "NamiE",
        kind = "self",
        cd = 11, cost = { 55, 60, 65, 70, 75, 80 }, cast = 0, anim = "nami_spell3",
        vfx = { cast = "Nami_E_cas" },
        dv = { BaseDamage = { 5, 20, 35, 50, 65, 80, 95 }, DamageRatio = 0.2, BaseSlow = { 10, 15, 20, 25, 30, 35, 40 }, SlowRatio = 0.05, SlowDuration = 1, HitCount = 3, BuffDuration = 6, Effect1Amount = { 20, 20, 30, 40, 50, 60, 60 }, Effect2Amount = { 10, 15, 20, 25, 30, 35, 40 }, Effect3Amount = 1, Effect4Amount = 3, Effect5Amount = 6 },
        calc = {
            AoeMod = function(T, v, c) return T.byLevel(0.33, 0.66) end,
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("DamageRatio") * T.ap() end,
            TotalSlow = function(T, v, c) return (v("BaseSlow") + v("SlowRatio") * T.ap()) * (0.01) end,
        },
        pct = { AoeMod = true, TotalSlow = true },
        snd = { cast = false, mis = false, hit = false },
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            NA.endBless(T)
            p.e = { rank = ctx.rank, n = sp.dv.HitCount, left = T.frames(sp.dv.BuffDuration),
                    fx = T.vfx("Nami_E_buf", { model = true, track = sp.dv.BuffDuration }),
                    counter = T.vfx("Nami_E_Counter_03", { model = true, track = sp.dv.BuffDuration }) }
            T.play("sfx_Nami_NamiE_OnBuffActivate", 0.8)
            NA.tides(T)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Tidal Wave: a wave (850, 250 each side) out to 2750: TotalDamage, 0.5 s up and slowed 70% for 2 s plus 0.002 s
    -- a unit it travelled (4 at most); Nami gets double Surging Tides as it leaves
    R = {
        name = "Tidal Wave", spell = "NamiR",
        kind = "line",
        cd = { 10, 120, 110, 100, 10, 10, 10 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.5, anim = "nami_spell4", range = NA.R_LEN, width = NA.R_W,
        vfx = { cast = "Nami_R_cas_02", hit = "Nami_R_tar" },
        dv = { BaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, PassiveUpdateAreaLength = 200, KnockupDuration = 0.5, MinSlowDuration = 2, MaxSlowDuration = 4, DistToSlowRatio = 0.002, SlowAmount = 70, Effect1Amount = { 150, 150, 250, 350, 0, 0, 0 }, Effect2Amount = 0.5, Effect3Amount = 2, Effect4Amount = 70, Effect5Amount = 4, Effect6Amount = 0.002 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.6 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Nami_NamiR_OnCast", mis = false, hit = "sfx_Nami_NamiRMissile_hit" },
        vo = "vo_Nami_NamiR_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local from = player.Position
            NA.tides(T, D.passive.dv.UltMult)
            T.play("sfx_Nami_NamiR_missilelaunch", 0.9)
            T.launch(ctx, { range = NA.R_LEN, speed = NA.R_SPEED, width = NA.R_W, vfx = "Nami_R_Mis", height = 20, pierce = true,
                spec = { dmg = sp.dmg, vfx = sp.vfx, snd = sp.snd, onHit = function(T, c, e)
                    if e.isGrid or not T.validTarget(e) then return end
                    local went = e.Position:Distance(from) / T.lu(1)
                    T.knockUp(e, sp.dv.KnockupDuration)
                    T.slow(e, sp.dv.SlowAmount / 100, math.min(sp.dv.MaxSlowDuration, sp.dv.MinSlowDuration + went * sp.dv.DistToSlowRatio))
                end } })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { hops = {} } end,
        onAutoHit = function(T, player, t)
            if not T.state().p.e then return end
            NA.bless(T, player, t, false)
            NA.useBless(T)
        end,
        onSpellHit = function(T, ctx, e)
            local p = T.state().p
            if not p.e or ctx.key == "E" or (ctx.blessUsed and ctx.blessUsed ~= p.e) then return end
            NA.bless(T, ctx.player, e, ctx.key ~= "W")
            if not ctx.blessUsed then ctx.blessUsed = p.e; NA.useBless(T) end
        end,
        tick = function(T, player)
            local p = T.state().p
            for i = #p.hops, 1, -1 do
                local h = p.hops[i]
                h.left = h.left - 1
                if h.left <= 0 then table.remove(p.hops, i); NA.land(T, h) end
            end
            if p.e then
                p.e.left = p.e.left - 1
                if p.e.left <= 0 then NA.endBless(T) end
            end
        end,
        newRoom = function(T) T.state().p.hops = {} end,
    },
}) D = kit.def
