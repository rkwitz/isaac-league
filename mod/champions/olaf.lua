-- Olaf. Numbers from ../reference/league/olaf (scripts/champ_info.py olaf), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

-- Berserker Rage's share: 0 at full health, 1 at 30% health or less
local function Rage(T)
    local mx = T.maxHp()
    if mx <= 0 then return 0 end
    local missing = 1 - T.H.hp / mx
    return math.max(0, math.min(1, missing / (1 - D.passive.dv.MaxStatsThreshold)))
end

-- Ragnarok lasts longer each time he hits a champion
local function Extend(T)
    local b = T.hasBuff("R") and T.A.K.buffs.R
    if not b then return end
    local add = T.frames(D.R.dv.DurationExtension)
    b.left, b.total = b.left + add, b.total + add
end

local kit = T.define("olaf", {
    base = { hp = 645, hpLvl = 119, regen = 6.5, regenLvl = 0.6, ad = 68, adLvl = 4.7, armor = 35, armorLvl = 4.2, mr = 32, mrLvl = 2.05, ms = 350, range = 125, as = 0.72, asLvl = 0.027, windupOffset = -0.0656 },
    mana = { 316, 50, 1.5, 0.12 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "olaf_idle1", run = "olaf_run", death = "olaf_death", runSpeed = 387.6,   -- the run clip's own speed (feet) x skin scale
        len = {
            olaf_attack1 = 1.03, olaf_attack2 = 1.03, olaf_attack3 = 1.03, olaf_channel = 1.03,
            olaf_channel_windup = 1.03, olaf_crit = 1.03, olaf_dance = 9.2, olaf_death = 3.3,
            olaf_idle1 = 1.03, olaf_idle2 = 2.7, olaf_idle3 = 3.7, olaf_idle4 = 1.53,
            olaf_laugh = 4.03, olaf_run = 1.03, olaf_spell1 = 1.03, olaf_spell2 = 0.7,
            olaf_spell3 = 1.2, olaf_spell4 = 0.7, olaf_taunt = 5.8,
        },
        impact = { olaf_attack1 = 9, olaf_attack2 = 9, olaf_attack3 = 9, olaf_crit = 9 },   -- castFrame
    },
    attack = {
        anims = { "olaf_attack1", "olaf_attack2", "olaf_attack3" }, crit = "olaf_crit",
        snd = { "sfx_Olaf_OlafBasicAttack", "sfx_Olaf_OlafBasicAttack2", "sfx_Olaf_OlafBasicAttack3" },
        hit = "Olaf_BA_tar_01", critHit = "Olaf_BA_tar_crit_01",
    },
    greet = "vo_Olaf_Move2DStandard",
    killVo = "vo_Olaf_Laugh3DGeneral",
    -- Berserker Rage: attack speed and life steal grow with missing health, full at 30% health
    passive = {
        name = "Berserker Rage",
        dv = { AttackSpeedPerMissingHPPerc = 0.009, MaxStatsThreshold = 0.3 },
        calc = {
            MaxAttackSpeed = function(T, v, c) return T.byLevel(0.5, 1) end,
            MaxLifeSteal = function(T, v, c) return T.byLevel(0.08, 0.25) end,
        },
        pct = { MaxAttackSpeed = true, MaxLifeSteal = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Undertow: the axe flies (1600, 90 wide) to the point, 425 to 1000 away, through every enemy: damage and a slow
    -- for 1 s (thrown 400 or less) to 3 s (800 or more). It stays where it lands; walking over it brings the cooldown
    -- down to 2.5 s from the throw. The armor shred has nothing to act on: Isaac's monsters have no armor.
    Q = {
        name = "Undertow", spell = "OlafAxeThrowCast",
        kind = "line",
        cd = 9, cost = { 50, 55, 60, 65, 70, 70 }, cast = 0.25, anim = "olaf_spell1", range = 1000, minRange = 425, width = 90, speed = 1600,
        vfx = { cast = "Olaf_Q_cas", mis = "Olaf_Q_mis", hit = "Olaf_Q_tar" },
        dv = { MinimumRange = 425, SlowAmount = { 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55 }, ShredAmount = 0.2, DebuffDuration = 4, MinimumCooldown = 2.5, BaseDamage = { 20, 70, 120, 170, 220, 270, 320 }, MaxSlowDuration = 3, MinSlowDuration = 1, MaxSlowDistance = 800, MinSlowDistance = 400 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 1 * T.bonusAd() end,
            TooltipCDRefund = function(T, v, c) return v("MinimumCooldown") end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        snd = { cast = "sfx_Olaf_OlafQCast_OnCast", mis = "sfx_Olaf_OlafQ_OnMissileLaunch", hit = "sfx_Olaf_OlafQ_hit" },
        vo = "vo_Olaf_OlafAxeThrowCast_cast3D",
        fire = function(T, ctx)
            local sp, player, p = ctx.sp, ctx.player, T.state().p
            local dist = player.Position:Distance(ctx.point)
            ctx.hits = {}
            ctx.total = dist
            ctx.m = T.launch(ctx, { range = dist / T.lu(1), speed = sp.speed, width = sp.width, pierce = true })
            ctx.m.onEnd = function(T, c, pos)
                local q = T.state().p
                if q.axe then T.vfxStop(q.axe.fx) end
                q.axe = { pos = pos, fx = T.vfx("Olaf_Q_Axe_Ally", { pos = pos, track = 600 }) }
                T.vfx("Olaf_Q_Axe_Smoke", { pos = pos })
                T.play("sfx_Olaf_OlafQ_land", 0.8)
            end
            p.qCast = T.frame()
        end,
        onHit = function(T, ctx, e)
            if e.isGrid then return end
            local sp, r = ctx.sp, ctx.rank
            local traveled = ctx.m and (ctx.total - math.max(0, ctx.m.left)) / T.lu(1) or 0
            local f = math.max(0, math.min(1, (traveled - sp.dv.MinSlowDistance) / (sp.dv.MaxSlowDistance - sp.dv.MinSlowDistance)))
            local secs = sp.dv.MinSlowDuration + (sp.dv.MaxSlowDuration - sp.dv.MinSlowDuration) * f
            T.slow(e, T.calc(sp, "SlowAmount", r), secs)
            T.vfx("olaf_waterLog_Slow_BV2", { follow = e, height = 0, track = secs })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Tough It Out: attack speed for 5 s and a shield of BaseShield + 17.5% of missing health (counted up to 70%
    -- missing) for 2.5 s
    W = {
        name = "Tough It Out", spell = "OlafFrenziedStrikes",
        kind = "self",
        cd = { 16, 16, 15, 14, 13, 12, 11 }, cost = 50, cast = 0.25, anim = "olaf_spell4",
        vfx = { cast = "Olaf_W_cas" },
        dv = { Attackspeed = { 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9 }, Duration = 5, ShieldPercMissingHP = 0.175, ShieldDuration = 2.5, BaseShield = { -20, 10, 40, 70, 100, 130, 160 }, ThresholdForMax = 0.3 },
        calc = {
            ShieldCalc = function(T, v, c)
                local mx = T.maxHp()
                local missing = math.min(mx * (1 - v("ThresholdForMax")), mx - T.H.hp)
                return v("BaseShield") + v("ShieldPercMissingHP") * math.max(0, missing)
            end,
            MaxShieldCalc = function(T, v, c) return v("BaseShield") + v("ShieldPercMissingHP") * (1 - v("ThresholdForMax")) * T.maxHp() end,
        },
        snd = { cast = "sfx_Olaf_OlafW_OnCast", mis = false, hit = false },
        vo = "vo_Olaf_OlafFrenziedStrikes_cast3D",
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            local secs = T.calc(sp, "Duration", r)
            T.vfxStop(p.wFx); p.wFx = T.vfx("Olaf_W_buf_glow", { model = true, track = secs })
            T.buff("W", { as = T.calc(sp, "Attackspeed", r), seconds = secs, onEnd = function() local q = T.state().p; T.vfxStop(q.wFx); q.wFx = nil end })
            local ss = T.calc(sp, "ShieldDuration", r)
            T.shield(math.max(0, T.calc(sp, "ShieldCalc", r)), ss)
            T.vfx("Olaf_W_shield", { model = true, track = ss })
            T.play("sfx_Olaf_OlafW_OnBuffActivate", 0.8)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Reckless Swing: TotalDamage true damage to an enemy within 325 for 40% of it in health (given back on a kill);
    -- each attack takes 1 s off its cooldown
    E = {
        name = "Reckless Swing", spell = "OlafRecklessStrike",
        kind = "target",
        cd = { 12, 11, 10, 9, 8, 7, 6 }, cast = 0.25, anim = "olaf_spell3", range = 325,
        vfx = { cast = "olaf_recklessStrike_cas_BV2", hit = "Olaf_E_tar" },
        dv = { BaseDamage = { 25, 70, 115, 160, 205, 250, 295 }, HealthCostPercent = 0.4, ChampionRefresh = 1 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.5 * T.totalAd() end,
            HealthCostCalc = function(T, v, c) return c("TotalDamage") * v("HealthCostPercent") end,
        },
        dmg = { calc = "TotalDamage", type = "true" },
        snd = { cast = "sfx_Olaf_OlafE_OnCast", mis = false, hit = "sfx_Olaf_OlafE_OnHit" },
        vo = "vo_Olaf_OlafRecklessStrike_cast3D",
        fire = function(T, ctx)
            local sp, r, e = ctx.sp, ctx.rank, ctx.target
            if not T.validTarget(e) then return end
            local cost = T.calc(sp, "HealthCostCalc", r)
            T.H.hp = math.max(1, T.H.hp - cost)
            T.vfx("Olaf_E_Swipe", { model = true, dir = ctx.dir })
            T.hit(ctx, e)
            if not e:Exists() or e:IsDead() or e.HitPoints <= 0 then T.heal(ctx.player, cost)
            elseif T.isChampion(e) then Extend(T) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ragnarok: always Resists armor and magic resist. Active: AD for 3 s, 2.5 s more each time an attack or
    -- Reckless Swing hits a champion (Isaac's bosses and champion monsters), and Haste move speed for 1 s while he
    -- heads for one. Isaac never disables him, so the cleanse and immunity have nothing to do.
    R = {
        name = "Ragnarok", spell = "OlafRagnarok",
        kind = "self",
        cd = { 100, 100, 90, 80, 160, 160, 100 }, cost = 100, cast = 0.25, anim = "olaf_spell4",
        vfx = { cast = "Olaf_R_cas" },
        dv = { Resists = { 5, 10, 15, 20, 25, 30, 35 }, Duration = 3, FlatAD = { 0, 10, 20, 30, 40, 50, 60 }, PercentTotalADAmp = 0.25, HasteDuration = 1, Haste = { -0.05, 0.2, 0.45, 0.7, 0.95, 1.2, 1.45 }, DurationExtension = 2.5 },
        calc = {
            AD = function(T, v, c) return v("FlatAD") + v("PercentTotalADAmp") * T.totalAd() end,
        },
        snd = { cast = "sfx_Olaf_OlafR_OnCast", mis = false, hit = false },
        vo = "vo_Olaf_OlafRagnarok_cast3D", voChance = 1,
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            local secs = T.calc(sp, "Duration", r)
            p.rAd = 0
            p.rAd = T.calc(sp, "AD", r)
            p.rHaste = T.frames(T.calc(sp, "HasteDuration", r))
            T.vfxStop(p.rFx); p.rFx = T.vfx("Olaf_R_buf", { model = true, track = 600 })
            T.play("sfx_Olaf_OlafR_OnBuffActivate", 0.8)
            T.buff("R", { seconds = secs, onEnd = function()
                local q = T.state().p
                q.rAd, q.rHaste = nil, 0
                T.vfxStop(q.rFx); q.rFx = nil
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { rHaste = 0 } end,
        asBonus = function(T) return T.calc(D.passive, "MaxAttackSpeed", 1) * Rage(T) end,
        adBonus = function(T) return T.state().p.rAd or 0 end,
        speedMult = function(T) return T.state().p.rMs or 1 end,
        onAutoHit = function(T, player, t, dealt)
            T.heal(player, dealt * T.calc(D.passive, "MaxLifeSteal", 1) * Rage(T))
            local st = T.state().s.E
            if st.cd > 0 then st.cd = math.max(0, st.cd - T.frames(D.E.dv.ChampionRefresh)) end
            if not t.isGrid and T.isChampion(t) then Extend(T) end
        end,
        tick = function(T, player)
            local p, s = T.state().p, T.state()
            -- Ragnarok's passive resists
            local rr = T.rank("R")
            if rr > 0 and (not T.hasBuff("Rres") or T.frame() % 30 == 0) then
                local v = T.calc(D.R, "Resists", rr)
                T.buff("Rres", { armor = v, mr = v, seconds = 2 })
            end
            -- picking up Undertow's axe
            local axe = p.axe
            if axe and player.Position:Distance(axe.pos) <= player.Size + T.lu(D.Q.width) then
                T.vfxStop(axe.fx); p.axe = nil
                T.vfx("Olaf_Q_buf_pickup", { model = true })
                T.play("sfx_Olaf_OlafQ_grab", 0.9)
                local left = T.frames(D.Q.dv.MinimumCooldown) - (T.frame() - (p.qCast or 0))
                s.s.Q.cd = math.min(s.s.Q.cd, math.max(0, left))
            end
            -- Ragnarok's haste while heading for a champion
            local ms = 1
            if (p.rHaste or 0) > 0 then
                p.rHaste = p.rHaste - 1
                local best, bd = nil, math.huge
                for _, e in ipairs(T.enemiesNear(player.Position, 2000)) do
                    if not e.isGrid and T.isChampion(e) then
                        local d = e.Position:Distance(player.Position)
                        if d < bd then best, bd = e, d end
                    end
                end
                if best and player.Velocity:Length() > 0.5 and player.Velocity:Normalized():Dot((best.Position - player.Position):Normalized()) > 0.5 then
                    ms = 1 + T.calc(D.R, "Haste", rr)
                end
            end
            if math.abs(ms - (p.rMs or 1)) > 0.001 then p.rMs = ms; T.recache() end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.axe, p.wFx, p.rFx = nil, nil, nil
        end,
    },
})
D = kit.def
