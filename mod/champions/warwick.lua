-- Warwick. Numbers from ../reference/league/warwick (scripts/champ_info.py warwick), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D
local kit = T.define("warwick", {
    base = { hp = 620, hpLvl = 99, regen = 4, regenLvl = 0.75, ad = 65, adLvl = 2.5, armor = 33, armorLvl = 4.4, mr = 32, mrLvl = 2.05, ms = 335, range = 125, as = 0.638, asLvl = 0.02, windupOffset = -0.125 },
    mana = { 280, 35, 1.49, 0.12 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "warwick_idle", run = "warwick_run", death = "warwick_death", runSpeed = 335,   -- the run clip's own speed (feet) x skin scale
        spawn = "warwick_recall_winddown",   -- played in the recall arrival beam
        len = {
            warwick_attack1 = 2.03, warwick_attack2 = 2.03, warwick_attack3 = 2.03, warwick_attack4 = 2.03,
            warwick_attackfast1 = 2.17, warwick_attackfast2 = 2.17, warwick_attackfast3 = 2.17, warwick_attackfast4 = 2.17,
            warwick_channel = 0.37, warwick_channel_windup = 0.83, warwick_crit = 2.43, warwick_dance_loop = 4.8,
            warwick_dance_windup = 3.23, warwick_death = 3.33, warwick_idle = 4.3, warwick_idle_v1 = 8.87,
            warwick_joke = 10.93, warwick_laugh = 6.53, warwick_recall = 7.87, warwick_recall_leadout = 1.17,
            warwick_recall_notanks = 7.6, warwick_recall_winddown = 3.63, warwick_run = 3.03, warwick_run_armsback = 6.03,
            warwick_run_to_idle = 5.37, warwick_run_var1 = 3.03, warwick_run_var2 = 3.03, warwick_runarmsback_to_idle = 6.03,
            warwick_runarmsback_to_runquad = 1.03, warwick_runhunt = 2.7, warwick_runhunt_to_idle = 5.37, warwick_runstart = 2.17,
            warwick_spell1 = 1.37, warwick_spell1_release = 0.67, warwick_spell1_turn = 0.5, warwick_spell2 = 2.03,
            warwick_spell2_to_idle = 5.1, warwick_spell2_to_runhunt = 2.77, warwick_spell2miss = 1.03, warwick_spell2miss_run = 1.03,
            warwick_spell3 = 3.03, warwick_spell3_howl = 1.3, warwick_spell3_howl_run = 1.97, warwick_spell3_notanks = 3.03,
            warwick_spell3_run = 3.03, warwick_spell3_run_notanks = 3.03, warwick_spell4 = 0.2, warwick_spell4dash = 0.63,
            warwick_spell4hit = 2.3, warwick_spell4miss = 0.43, warwick_spell4miss_to_idle = 0.8, warwick_taunt = 11.3,
            ["warwick_turn_-180"] = 0.53, ["warwick_turn_-90"] = 0.53, warwick_turn_0 = 0.53, warwick_turn_180 = 0.53,
            warwick_turn_90 = 0.53, ["warwick_turnhunt_-180"] = 0.53, ["warwick_turnhunt_-90"] = 0.53, warwick_turnhunt_0 = 0.53,
            warwick_turnhunt_180 = 0.53, warwick_turnhunt_90 = 0.53,
        },
        impact = { warwick_attack2 = 9, warwick_attack3 = 9, warwick_attack4 = 9 },   -- castFrame
    },
    attack = {
        anims = { "warwick_attack1", "warwick_attack2", "warwick_attack3", "warwick_attack4" }, crit = "warwick_crit",
        snd = { "sfx_Warwick_WarwickBasicAttack", "sfx_Warwick_WarwickBasicAttack2", "sfx_Warwick_WarwickBasicAttack3", "sfx_Warwick_WarwickBasicAttack4" },
        hit = "Warwick_Basic_Attack_Hit_01", critHit = "Warwick_Basic_Attack_Hit_Passive_01",
    },
    greet = "vo_Warwick_Move2DFirst",
    killVo = "vo_Warwick_Kill3DGeneral",
    -- Eternal Hunger: OnHitDamage magic damage on every attack; below 50% health he heals that much, 2.5x below 25%
    passive = {
        name = "Eternal Hunger",
        dv = { HealingThreshold = 0.5, EmpoweredHealingThreshold = 0.25, HealingRatio = 1, EmpoweredHealingRatio = 2.5, HealthRestoreSlushTime = 1.55, ADRatio = 0.15, APRatio = 0.1 },
        calc = {
            OnHitDamage = function(T, v, c) return T.byLevel(6, 55) + v("ADRatio") * T.bonusAd() + v("APRatio") * T.ap() end,
        },
        tip = "League's tooltip text (taken out of the history)",
        ready = function(T) local pl = T.player(); return pl ~= nil and T.H.hp < 0.5 * T.maxHp(pl) end,
    },
    -- Jaws of the Beast (tap): lunges at an enemy within 365 and bites for BaseBiteDamage plus a share of its max
    -- health (capped at HPDamageCap on non-champions), healing LifestealPercent of it
    Q = {
        name = "Jaws of the Beast", spell = "WarwickQ",
        kind = "target",
        cd = { 8, 8, 7.5, 7, 6.5, 6, 6 }, cost = { 80, 85, 90, 95, 100, 100 }, anim = "warwick_spell1", range = 365,
        dv = { TargetPercentHPDamage = { 5, 6, 7, 8, 9, 10, 11 }, ADRatio = 1.2, BiteZoneLength = 450, HPDamageCap = { 135, 150, 165, 180, 195, 210, 225 }, APRatio = 1, LifestealPercent = { 12.5, 25, 37.5, 50, 62.5, 75, 87.5 }, CheatLength = 200, CheatLengthMoveBlock = 300, QCastRangeOverride = 425 },
        calc = {
            BaseBiteDamage = function(T, v, c) return v("ADRatio") * T.totalAd() + 1 * T.ap() end,
        },
        snd = { cast = "sfx_Warwick_WarwickQ_OnCast", mis = false, hit = false },
        vo = "vo_Warwick_Spell3DQCast",
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            T.dash(ctx, ctx.target.Position, 1500, { target = ctx.target, onEnd = function(_, c)
                local e = c.target
                if not T.validTarget(e) then return end
                local hpUnit = T.DMG_PER_LEAGUE * T.C.damageScale   -- Isaac HP per League HP
                local pct = T.calc(sp, "TargetPercentHPDamage", r) / 100 * T.pctHp(e, e.MaxHitPoints) / hpUnit
                if not T.isChampion(e) then pct = math.min(pct, T.calc(sp, "HPDamageCap", r)) end
                local dealt = T.damage(player, e, T.calc(sp, "BaseBiteDamage", r) + pct, "magic")
                T.heal(player, dealt * T.calc(sp, "LifestealPercent", r) / 100)
                T.vfx("Warwick_Q_Hit", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Warwick_WarwickQ_OnHit", 0.9)
                T.play("sfx_Warwick_WarwickQ_Leap_land", 0.7)
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Blood Hunt. Passive: enemies below 50% health draw him in (PassiveMSBonus move speed towards them) and hitting
    -- them gives PassiveASBonus attack speed for 1.25 s; tripled below 25%. Active: for 8 s the nearest champion (Isaac's
    -- bosses and champion monsters) counts as wounded; with none in the room, 30% of the cooldown comes back.
    W = {
        name = "Blood Hunt", spell = "WarwickW",
        kind = "self",
        cd = { 80, 80, 70, 60, 50, 40, 40 }, cost = 55, cast = 0.5, anim = "warwick_spell2",
        vfx = { cast = "Warwick_W_cas" },
        dv = { PassiveASBonus = { 60, 70, 80, 90, 100, 110, 120 }, Duration = 8, MoveSpeedBonus = { 10, 15, 20, 25, 30, 35, 40 }, PassiveMSBonus = { 27.5, 35, 42.5, 50, 57.5, 65, 72.5 }, NoTargetCDReduction = 0.7, PassiveASDuration = 1.25, FirstHPThreshold = 0.5, SecondHPThreshold = 0.25, MSBonus = { 27.5, 35, 42.5, 50, 57.5, 65, 72.5 }, ASBonus = { 60, 70, 80, 90, 100, 110, 120 } },
        snd = { cast = false, mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, K, player = ctx.sp, ctx.rank, T.state(), ctx.player
            local best, bd = nil, math.huge
            for _, e in ipairs(T.enemiesNear(player.Position, 4000)) do
                if not e.isGrid and T.isChampion(e) and e.Position:Distance(player.Position) < bd then best, bd = e, e.Position:Distance(player.Position) end
            end
            if not best then
                T.play("sfx_Warwick_WarwickWActiveMiss_OnCast", 0.8)
                T.vo("vo_Warwick_WarwickWActiveMiss_cast3D", 0.6)
                K.s.W.cd = math.floor(K.s.W.cd * T.calc(sp, "NoTargetCDReduction", r))
                return
            end
            T.play("sfx_Warwick_WarwickWActiveHit_OnCast", 0.8)
            T.vo("vo_Warwick_WarwickWActiveHit_cast3D", 0.8)
            K.p.hunt = { e = best, left = T.frames(T.calc(sp, "Duration", r)),
                         fx = T.vfx("Warwick_W_tar_overhead", { follow = best, height = T.midHeight(best) * 2.2 }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Primal Howl: DRAmount damage reduction for 2.75 s, then a howl that fears enemies within 375 for 1 s. Press E
    -- again (after 1 s) to howl early.
    E = {
        name = "Primal Howl", spell = "WarwickE",
        kind = "self", cdAfter = true,
        cd = { 16, 15, 14, 13, 12, 11, 11 }, cost = 40, range = 375,
        vfx = { cast = "Warwick_E_cas" },
        dv = { DRAmount = { 30, 35, 40, 45, 50, 55, 60 }, DRDuration = 2.75, RecastDelay = 1, FearDuration = 1, DRDurationTooltipOnly = 2.5 },
        snd = { cast = "sfx_Warwick_WarwickE_OnCast", mis = false, hit = false },
        vo = "vo_Warwick_Spell3DE1Cast",
        fire = function(T, ctx)
            local sp, r, K = ctx.sp, ctx.rank, T.state()
            K.p.eFx = T.vfx("Warwick_E_cas_self", { model = true })
            local secs = T.calc(sp, "DRDuration", r)
            T.buff("E", { dr = T.calc(sp, "DRAmount", r) / 100, seconds = secs, onEnd = function()
                T.vfxStop(K.p.eFx); K.p.eFx = nil
                K.s.E.recast = nil
                local player = T.player()
                T.vfx("Warwick_E2_Cas", { model = true })
                T.play("sfx_Warwick_WarwickE2_OnBuffActivate", 0.9)
                T.vo("vo_Warwick_Spell3DE2Cast", 0.6)
                for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.range))) do T.fear(e, T.calc(sp, "FearDuration", r)) end
                T.startCd("E")
            end })
            K.s.E.recast = { left = T.frames(secs) + 2, delay = T.frame() + T.frames(T.calc(sp, "RecastDelay", r)) }
        end,
        recast = function(T, rc)
            if T.frame() < rc.delay then return false end
            T.endBuff("E")
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Infinite Duress: leaps 2.5x his move speed in League units, suppressing the first enemy he meets for 1.5 s and
    -- striking it 3 times for DamageCumulative in total, healing all of it
    R = {
        name = "Infinite Duress", spell = "WarwickR",
        kind = "self",
        cd = { 110, 110, 90, 70, 70, 70, 70 }, cost = 100, cast = 0.1, anim = "warwick_spell4dash",
        vfx = { cast = "Warwick_R_cas" },
        dv = { RDuration = 1.5, RBaseDamage = { 0, 175, 350, 525, 700, 875, 1050 }, RangePerMs = 2.5, Strikes = 3, LeapSpeed = 1800 },
        calc = {
            DamageCumulative = function(T, v, c) return v("RBaseDamage") + 1.67 * T.bonusAd() end,
        },
        snd = { cast = "sfx_Warwick_WarwickR_OnCast", mis = false, hit = false },
        vo = "vo_Warwick_WarwickR_cast3D", voChance = 1,
        fire = function(T, ctx)
            local sp, r, K, player = ctx.sp, ctx.rank, T.state(), ctx.player
            local dist = T.lu(T.calc(sp, "RangePerMs", r) * T.ms())
            local to = player.Position + ctx.dir * dist
            K.p.rDash = { t = 0 }
            T.dash(ctx, to, T.calc(sp, "LeapSpeed", r), { width = 60, onEnd = function(_, c)
                local e = K.p.rHit
                K.p.rDash, K.p.rHit = nil, nil
                if not (e and T.validTarget(e)) then
                    T.play("sfx_Warwick_WarwickRmiss", 0.8)
                    T.vfx("Warwick_R_Missed", { pos = player.Position })
                    T.vo("vo_Warwick_Spell3DRMiss", 0.5)
                    return
                end
                local secs = T.calc(sp, "RDuration", r)
                local n = T.calc(sp, "Strikes", r)
                local per = T.calc(sp, "DamageCumulative", r) / n
                local every = T.frames(secs / n)
                T.stun(e, secs)   -- suppressed
                T.vfx("Warwick_R_tar_sequence", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Warwick_WarwickRsound_UltimateEfforts", 0.9)
                T.vo("vo_Warwick_Spell3DRHit", 0.8)
                local ch
                ch = T.channel({ seconds = secs, lock = true, anim = "warwick_spell4hit",
                    onTick = function()
                        if not T.validTarget(e) then T.endChannel("dead"); return end
                        player.Position = e.Position - T.dirTo(player.Position, e.Position) * (e.Size + player.Size)
                        local el = ch.total - ch.left
                        if el > 0 and el % every == 0 then
                            local dealt = T.damage(player, e, per, "magic")
                            T.heal(player, dealt)
                            T.vfx("Warwick_R_tar" .. tostring(math.min(3, el // every)), { follow = e, height = T.midHeight(e) })
                        end
                    end,
                })
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = {} end,
        -- the wounded (or hunted) enemy he's closing on: Blood Hunt's move speed while running towards it
        speedMult = function(T) return T.state().p.huntMs or 1 end,
        huntMs = function(T)
            local r = T.rank("W")
            local pl = T.player()
            if r == 0 or not pl or pl.Velocity:Length() < 0.5 then return 1 end
            local best = 1
            local hunt = T.state().p.hunt
            for _, e in ipairs(T.enemiesNear(pl.Position, 2000)) do
                if not e.isGrid and e.MaxHitPoints > 0 then
                    local frac = e.HitPoints / e.MaxHitPoints
                    local hunted = hunt and hunt.e and GetPtrHash(hunt.e) == GetPtrHash(e)
                    if (frac < D.W.dv.FirstHPThreshold or hunted) and pl.Velocity:Normalized():Dot(T.dirTo(pl.Position, e.Position)) > 0.7 then
                        local m = T.calc(D.W, "PassiveMSBonus", r) / 100 * (frac < D.W.dv.SecondHPThreshold and 3 or 1)
                        best = math.max(best, 1 + m)
                    end
                end
            end
            return best
        end,
        onAutoHit = function(T, player, t, dealt)
            -- Eternal Hunger
            local d = T.damage(player, t, T.calc(D.passive, "OnHitDamage", 1), "magic")
            local frac = T.H.hp / T.maxHp(player)
            local pv = D.passive.dv
            if frac < pv.HealingThreshold then
                T.heal(player, d * (frac < pv.EmpoweredHealingThreshold and pv.EmpoweredHealingRatio or pv.HealingRatio))
            end
            -- Blood Hunt's attack speed against the wounded
            local r = T.rank("W")
            if r > 0 and t.MaxHitPoints and t.MaxHitPoints > 0 then
                local tf = t.HitPoints / t.MaxHitPoints
                local hunt = T.state().p.hunt
                if tf < D.W.dv.FirstHPThreshold or (hunt and hunt.e and GetPtrHash(hunt.e) == GetPtrHash(t)) then
                    T.buff("Wp", { as = T.calc(D.W, "PassiveASBonus", r) / 100 * (tf < D.W.dv.SecondHPThreshold and 3 or 1),
                        seconds = T.calc(D.W, "PassiveASDuration", r) })
                end
            end
        end,
        tick = function(T, player)
            local K = T.state()
            local p = K.p
            -- Isaac reads move speed from the stat cache: recache when Blood Hunt's changes
            local ms = D.hooks.huntMs(T)
            if math.abs(ms - (p.huntMs or 1)) > 0.001 then p.huntMs = ms; T.recache() end
            if p.hunt then
                p.hunt.left = p.hunt.left - 1
                if p.hunt.left <= 0 or not T.validTarget(p.hunt.e) then T.vfxStop(p.hunt.fx); p.hunt = nil end
            end
            -- Infinite Duress: the first enemy in his path stops the leap
            if p.rDash and K.dash and not p.rHit then
                for _, e in ipairs(T.enemiesNear(player.Position, player.Size + 20)) do
                    if not e.isGrid then p.rHit = e; K.dash.left = 0; break end
                end
            end
        end,
        pose = function(T, player, dt)
            local p = T.state().p
            if p.rDash then p.rDash.t = p.rDash.t + dt; return "warwick_spell4dash", p.rDash.t, 0 end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.hunt, p.eFx, p.rDash, p.rHit = nil, nil, nil, nil
        end,
    },
})
D = kit.def
