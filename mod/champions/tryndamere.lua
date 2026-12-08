-- Tryndamere. Numbers from ../reference/league/tryndamere (scripts/champ_info.py tryndamere), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...
-- TODO calculation parts not translated: AbilityResourceByCoefficientCalculationPart

local D

-- Fury, 0 to 100; gaining it counts as combat
local function Fury(T, n)
    local p = T.state().p
    p.fury = math.min(D.passive.dv.MaxFury, p.fury + n)
    p.combat = T.frame()
end

local kit = T.define("tryndamere", {
    base = { hp = 696, hpLvl = 108, regen = 8.5, regenLvl = 0.9, ad = 66, adLvl = 4.5, armor = 33, armorLvl = 4.8, mr = 32, mrLvl = 2.05, ms = 345, range = 175, as = 0.67, asLvl = 0.034, windupOffset = -0.11 },
    -- no mana: Fury (Battle Fury) is his resource
    anims = {
        idle = "tryndamere_idle1", run = "tryndamere_run_rage", death = "tryndamere_death", runSpeed = 353.5,   -- the run clip's own speed (feet) x skin scale
        len = {
            tryndamere_attack1 = 1.1, tryndamere_attack2 = 1.1, tryndamere_channel = 1.03, tryndamere_channel_windup = 1.03,
            tryndamere_crit = 1.1, tryndamere_dance = 13.8, tryndamere_death = 4.17, tryndamere_idle1 = 3.33,
            tryndamere_idle3 = 4.03, tryndamere_idle4 = 9.03, tryndamere_joke = 6.53, tryndamere_laugh = 4.03,
            tryndamere_run = 1.03, tryndamere_run_rage = 1.03, tryndamere_spell1 = 1.03, tryndamere_spell2 = 1.03,
            tryndamere_spell3 = 0.83, tryndamere_spell4 = 1.03, tryndamere_taunt = 5.07,
        },
        impact = { tryndamere_attack1 = 11.5, tryndamere_attack2 = 11.5, tryndamere_crit = 13 },   -- castFrame
    },
    attack = {
        anims = { "tryndamere_attack1", "tryndamere_attack2" }, crit = "tryndamere_crit",
        snd = { "sfx_Tryndamere_TryndamereBasicAttack", "sfx_Tryndamere_TryndamereBasicAttack2" },
        hit = "Tryndamere_BA_tar_01", critHit = "Tryndamere_BA_Crit_tar_01",
    },
    greet = "vo_Tryndamere_Move2DStandard",
    killVo = "vo_Tryndamere_Laugh3DGeneral",
    -- Battle Fury: 5 Fury an attack, 10 a crit, 10 a kill; each Fury is 0.5% crit chance. After 8 s without dealing
    -- or taking damage he loses 5 a second.
    passive = {
        name = "Battle Fury",
        dv = { PassiveCritConversionTooltip = 0.5, MaxFury = 100, AttackFury = 5, CritFury = 10, KillFury = 10, DecayDelay = 8, DecayPerSecond = 5 },
        calc = {
            PassiveCritConversionTooltip = function(T, v, c) return 0.5 end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bloodlust: AD up to MaximumBonusAD with missing health; spends all Fury to heal BaseHeal + HealPerFury each
    Q = {
        name = "Bloodlust", spell = "TryndamereQ",
        kind = "self",
        cd = 12, anim = "tryndamere_spell1",
        dv = { BaseHealing = { 20, 30, 40, 50, 60, 70, 80 }, BonusHealPerFury = { 0.05, 0.5, 0.95, 1.4, 1.85, 2.3, 2.75 }, APRatio = 0.3, APRatioPerFury = 0.012, MaximumBonusAD = { 5, 20, 35, 50, 65, 80, 95 } },
        calc = {
            BaseHeal = function(T, v, c) return v("BaseHealing") + v("APRatio") * T.ap() end,
            HealPerFury = function(T, v, c) return v("BonusHealPerFury") + v("APRatioPerFury") * T.ap() end,
            MaximumHeal = function(T, v, c) return c("BaseHeal") + D.passive.dv.MaxFury * c("HealPerFury") end,
        },
        snd = { cast = "sfx_Tryndamere_TryndamereQ_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            T.heal(ctx.player, T.calc(sp, "BaseHeal", r) + p.fury * T.calc(sp, "HealPerFury", r))
            p.fury = 0
            T.vfx("Tryndamere_Q_Heal_01", { model = true })
            T.play("sfx_Tryndamere_BloodlustParticle_OnBuffActivate", 0.8)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Mocking Shout: champions (Isaac's bosses and champion monsters) within 830 are slowed while they move away
    -- from him, for 3.25 s. Isaac's monsters have no attack damage to lower.
    W = {
        name = "Mocking Shout", spell = "TryndamereW",
        kind = "self",
        cd = 14, cast = 0.25, anim = "tryndamere_spell2", radius = 830,
        vfx = { cast = "Tryndamere_W_Cas" },
        dv = { ADReduction = { -5, -20, -35, -50, -65, -80, -95 }, SlowPotency = { -0.25, -0.3, -0.35, -0.4, -0.45, -0.5, -0.55 }, ReductionDuration = 4, SlowDuration = 3.25 },
        snd = { cast = false, mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, p, player = ctx.sp, ctx.rank, T.state().p, ctx.player
            local secs = T.calc(sp, "SlowDuration", r)
            local until_ = T.frame() + T.frames(secs)
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.radius))) do
                if not e.isGrid and T.isChampion(e) then
                    p.shout[GetPtrHash(e)] = { e = e, untilF = until_, slow = -T.calc(sp, "SlowPotency", r) }
                    T.vfx("Tryndamere_W_Tar_01", { follow = e, height = T.midHeight(e), track = secs })
                    T.play("sfx_Tryndamere_TryndamereW_OnHit", 0.8)
                end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Spinning Slash: spins toward the point (up to 660, at the bin's 700) hitting everything within 225 of his path;
    -- 2 Fury per enemy, 5 per champion. Crits take 0.75 s off its cooldown, 1.5 s on a champion.
    E = {
        name = "Spinning Slash", spell = "TryndamereE",
        kind = "dash",
        cd = { 12, 12, 11, 10, 9, 8, 7 }, anim = "tryndamere_spell3", range = 660, speed = 700,
        dv = { Damage = { 40, 80, 120, 160, 200, 240, 280 }, ADRatio = 1, APRatio = 0.8, NonChampCDRefund = 0.75, ChampCDRefund = 1.5, NonChampFuryGain = 2, ChampFuryGain = 5, DamageAoE = 225 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + v("ADRatio") * T.bonusAd() + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        snd = { cast = "sfx_Tryndamere_TryndamereE_OnCast", mis = false, hit = "sfx_Tryndamere_TryndamereE_hit" },
        fire = function(T, ctx)
            local sp = ctx.sp
            ctx.hits = {}
            local fx = T.vfx("Tryndamere_E_Slash", { model = true, track = 2 })
            T.dash(ctx, ctx.point, sp.speed, { hitPath = true, width = 2 * sp.dv.DamageAoE,
                onEnd = function() T.vfxStop(fx) end })
        end,
        onHit = function(T, ctx, e)
            if e.isGrid then return end
            local dv = ctx.sp.dv
            Fury(T, T.isChampion(e) and dv.ChampFuryGain or dv.NonChampFuryGain)
            T.vfx("Tryndamere_E_BloodSlash_01", { follow = e, height = T.midHeight(e) })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Undying Rage: for 5 s his health can't fall below TryndRMinHealth, and he gains TryndRFuryGain Fury
    R = {
        name = "Undying Rage", spell = "UndyingRage",
        kind = "self",
        cd = { 120, 120, 100, 80, 80, 80, 80 }, anim = "tryndamere_spell4",
        dv = { TryndRFuryGain = { 50, 50, 75, 100, 125, 150, 175 }, TryndRMinHealth = { 30, 30, 50, 70, 90, 110, 130 }, TryndRDuration = 5 },
        snd = { cast = "sfx_Tryndamere_UndyingRage_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            local secs = T.calc(sp, "TryndRDuration", r)
            Fury(T, T.calc(sp, "TryndRFuryGain", r))
            p.rMin = T.calc(sp, "TryndRMinHealth", r)
            T.vfxStop(p.rFx); p.rFx = T.vfx("Tryndamere_R_buf_01", { model = true, track = secs })
            T.play("sfx_Tryndamere_UndyingRage_OnBuffActivate", 0.9)
            T.buff("R", { seconds = secs, onEnd = function()
                local q = T.state().p
                q.rMin = nil
                T.vfxStop(q.rFx); q.rFx = nil
                T.play("sfx_Tryndamere_UndyingRage_OnBuffDeactivate", 0.8)
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { fury = 0, shout = {}, combat = 0 } end,
        resource = function(T) return T.state().p.fury or 0, D.passive.dv.MaxFury end,
        critBonus = function(T) return (T.state().p.fury or 0) * D.passive.dv.PassiveCritConversionTooltip / 100 end,
        minHp = function(T) return T.state().p.rMin end,
        adBonus = function(T)
            local r = T.rank("Q")
            if r <= 0 then return 0 end
            local mx = T.maxHp()
            local missing = mx > 0 and math.max(0, 1 - T.H.hp / mx) or 0
            return T.calc(D.Q, "MaximumBonusAD", r) * missing
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            local pv = D.passive.dv
            Fury(T, crit and pv.CritFury or pv.AttackFury)
            if crit then
                local st = T.state().s.E
                local champ = not t.isGrid and T.isChampion(t)
                st.cd = math.max(0, st.cd - T.frames(champ and D.E.dv.ChampCDRefund or D.E.dv.NonChampCDRefund))
            end
        end,
        onSpellHit = function(T) T.state().p.combat = T.frame() end,
        onDamage = function(T) T.state().p.combat = T.frame() end,
        onKill = function(T) Fury(T, D.passive.dv.KillFury) end,
        tick = function(T, player)
            local p, pv = T.state().p, D.passive.dv
            if p.fury > 0 and T.frame() - p.combat > T.frames(pv.DecayDelay) then
                p.fury = math.max(0, p.fury - pv.DecayPerSecond / 30)
            end
            local fl = p.fury >= pv.MaxFury * 0.5
            if fl and not p.furyFx then p.furyFx = T.vfx("Tryndamere_P_Flame_01", { model = true, track = 600 })
            elseif not fl and p.furyFx then T.vfxStop(p.furyFx); p.furyFx = nil end
            -- Mocking Shout: slowed while moving away from him
            for h, s in pairs(p.shout) do
                if T.frame() >= s.untilF or not T.validTarget(s.e) then p.shout[h] = nil
                elseif s.e.Velocity:Length() > 0.1 and s.e.Velocity:Dot(s.e.Position - player.Position) > 0 then
                    T.slow(s.e, s.slow, 0.1)
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.shout, p.furyFx, p.rFx = {}, nil, nil
        end,
    },
})
D = kit.def
