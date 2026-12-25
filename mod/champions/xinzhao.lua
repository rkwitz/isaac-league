-- Xin Zhao. Numbers from ../reference/league/xinzhao (scripts/champ_info.py xinzhao), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local XZ = {}
-- Challenged: the last champion his attacks, Audacious Charge or the thrust hit, for MarkDuration s
function XZ.challenge(e)
    if not T.isChampion(e) then return end
    local p = T.state().p
    if p.chal and p.chal.e ~= e then T.vfxStop(p.chal.fx) end
    if not (p.chal and p.chal.e == e) then
        p.chal = { e = e, fx = T.vfx("XinZhao_W_tar_TargetMarker", { follow = e, height = T.midHeight(e) + 40, track = 3 }) }
        T.play("sfx_XinZhao_XinZhaoRLastTargetAttacked_passivemark_buffactivate", 0.6)
    end
    p.chal.untilF = T.frame() + T.frames(D.R.dv.MarkDuration)
end
function XZ.challenged(e) local c = T.state().p.chal; return c ~= nil and c.e == e end

-- Determination: every third attack or W strike adds TotalDamage physical and heals TotalHealing
function XZ.stack(player, e)
    local p = T.state().p
    p.stacks = p.stacks + 1
    if p.stacks < 3 then return false end
    p.stacks = 0
    T.damage(player, e, T.calc(D.passive, "TotalDamage", 1), "physical")
    T.heal(player, T.calc(D.passive, "TotalHealing", 1))
    T.vfx("XinZhao_P_Heal", { model = true })
    T.play("sfx_XinZhao_XinZhaoPassive_heal_buffactivate", 0.7)
    return true
end

local kit = T.define("xinzhao", {
    name = "XinZhao", event = "XinZhao",
    base = { hp = 620, hpLvl = 106, regen = 8, regenLvl = 0.7, ad = 63, adLvl = 3, armor = 35, armorLvl = 4.4, mr = 32, mrLvl = 2.05, ms = 345, range = 175, as = 0.645, asLvl = 0.035, windupOffset = 0 },
    mana = { 274, 55, 1.45, 0.09 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idlebase", run = "runbase", death = "death", runSpeed = 395.9,   -- the run clip's own speed (feet) x skin scale
        spawn = "recallwinddown",   -- played in the recall arrival beam
        len = {
            attack_aa_01_hit = 0.27, attack_aa_01_settle = 1.6, attack_aa_01_toidle = 1.33, attack_aa_03 = 3.03,
            attack_aa_03_hit = 0.27, attack_aa_03_settle = 2.77, attack_aa_04_hit = 0.27, attack_aa_04_settle = 1.6,
            attack_aa_04_toidle = 1.33, attack_crit_01 = 2.87, attack_crit_01_hit = 0.27, attack_crit_01_settle = 1.27,
            channel = 2.17, dance_in = 1.73, dance_loop = 4.13, death = 2.6,
            homeguard = 2.03, homeguard_idlein = 1.03, idle_var_01 = 2.7, idle_var_02 = 2.7,
            idlebase = 2.03, idlebase_to_idle02 = 1.63, idlein = 1.07, joke = 4.83,
            knockup = 0.9, laugh_in = 0.3, laugh_out = 3.63, laugh_spam = 0.4,
            passive_aa_01 = 3.03, passive_aa_01_hit = 0.3, passive_aa_01_settle = 2.73, passiveaa_to_run = 0.63,
            recall = 8.67, recallwinddown = 3.03, runbase = 0.9, runbase_engaged = 0.87,
            runengaged_torunbase = 1.77, runin = 1.73, spell1_aa_01 = 1.7, spell1_aa_01_toidle = 1.37,
            spell1_aa_01_torun = 1.37, spell1_aa_02 = 1.6, spell1_aa_02_toidle = 1.03, spell1_aa_02_torun = 1.47,
            spell1_aa_03 = 2.37, spell1_aa_03_toidle = 0.7, spell1_aa_03_torun = 0.97, spell2_b = 0.63,
            spell2_toidle = 1.57, spell2_torun = 2, spell3 = 0.17, spell4_to_idle = 1.17,
            spell4_torun = 1.57, spell4_v2 = 2.37, stunned = 2.17, taunt = 5.93,
            taunt_loop = 2.7,
        },
        impact = { spell1_aa_01 = 9, spell1_aa_02 = 8, spell1_aa_03 = 11 },   -- castFrame
    },
    attack = {
        anims = { "attack_aa_01_hit", "attack_aa_03_hit", "attack_aa_04_hit" }, crit = "attack_crit_01_hit",
        snd = { "sfx_XinZhao_XinZhaoBasicAttack", "sfx_XinZhao_XinZhaoBasicAttack2", "sfx_XinZhao_XinZhaoBasicAttack" },
        hit = "XinZhao_BA_Tar", critHit = "XinZhao_BA_Crit_Tar",
    },
    greet = "vo_XinZhao_FirstEncounter3DGeneral",
    killVo = "vo_XinZhao_Kill3DGeneral",
    passive = {
        name = "Determination",
        calc = {   -- ByCharLevelBreakpoints of AD and AP (cdtb's StatBySubPart parts)
            TotalDamage = function(T, v, c) return T.breakpoints(0.15, 0, { { 6, 0, 0.15 }, { 11, 0, 0.15 }, { 16, 0, 0.15 } }) * T.totalAd()
                + T.breakpoints(0.05, 0, { { 6, 0, 0.05 }, { 11, 0, 0.05 }, { 16, 0, 0.05 } }) * T.ap() end,
            HealHPRatio = function(T, v, c) return T.breakpoints(0.02, 0, { { 6, 0, 0.015 }, { 11, 0, 0.015 } }) end,
            HealAPRatio = function(T, v, c) return T.breakpoints(0.4, 0, { { 6, 0, 0.1 }, { 11, 0, 0.2 } }) end,
            TotalHealing = function(T, v, c) return c("HealHPRatio") * T.maxHp() + c("HealAPRatio") * T.ap() end,
        },
        ready = function(T) return (T.state().p.stacks or 0) >= 2 end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Three Talon Strike: an attack reset; the next 3 attacks within 5 s (each refreshing it) add BonusDamage physical
    -- and take 1 s off his other cooldowns; the third knocks up for KnockUpDuration
    Q = {
        name = "Three Talon Strike", spell = "XinZhaoQ",
        kind = "self",
        cd = { 7, 7, 6.5, 6, 5.5, 5, 5 }, cost = 30, cast = 0,
        dv = { BADRatio = 0.45, BaseDamage = { 0, 15, 30, 45, 60, 75, 90 }, KnockUpDuration = 0.75, Window = 5 },
        calc = {
            BonusDamage = function(T, v, c) return v("BaseDamage") + v("BADRatio") * T.bonusAd() end,
        },
        snd = { cast = "sfx_XinZhao_XinZhaoQ_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local p = T.state().p
            p.q = { n = 3, i = 0, left = T.frames(ctx.sp.dv.Window), rank = ctx.rank }
            T.S.attackCooldown = 0
            T.vfxStop(p.qFx)
            p.qFx = T.vfx("XinZhao_Q_Cas", { model = true, track = ctx.sp.dv.Window })
            T.play("sfx_XinZhao_XinZhaoQ_OnBuffActivate", 0.7)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Wind Becomes Lightning: four quick slashes in a 160 degree cone (350) for SlashDamage, then a thrust (1000, 70
    -- wide) through everything for ThrustDamage and a 50% slow for TotalSlowDuration; the farthest champion it hits is
    -- Challenged. Each part that lands counts toward Determination.
    W = {
        name = "Wind Becomes Lightning", spell = "XinZhaoW",
        kind = "line",
        cd = { 12, 12, 11, 10, 9, 8, 7 }, cost = { 60, 55, 50, 45, 40, 40 }, cast = 0.15, anim = "spell2_b", range = 1000, width = 70, speed = 6250,
        dv = { SlashBaseDamage = { 20, 30, 40, 50, 60, 70, 80 }, ThrustBaseDamage = { 15, 50, 85, 120, 155, 190, 225 }, CritChanceAmp = 0.333, MarkDuration = 3, BaseSlowDuration = 1.5, SlowAmount = 0.5, SlashRange = 350, SlashAngle = 160, ThrustDelay = 0.35 },
        calc = {
            SlashDamage = function(T, v, c) return v("SlashBaseDamage") + 0.3 * T.totalAd() end,
            ThrustDamage = function(T, v, c) return (v("ThrustBaseDamage") + 0.9 * T.totalAd() + 0.65 * T.ap()) * ((1 + v("CritChanceAmp") * T.crit())) end,
            TotalSlowDuration = function(T, v, c) return v("BaseSlowDuration") + 0.005 * T.ap() end,
        },
        vfx = { tell = "XinZhao_W_IndicatorProjection" },
        snd = { cast = "sfx_XinZhao_XinZhaoW_OnCast", mis = false, hit = false },
        vo = "vo_XinZhao_XinZhaoW_cast3D",
        fire = function(T, ctx)
            local sp, player, r, p = ctx.sp, ctx.player, ctx.rank, T.state().p
            T.vfx("XinZhao_W_SlashTrail", { model = true, dir = ctx.dir })
            T.play("sfx_XinZhao_XinZhaoW_multihit", 0.8)
            local any
            for _, e in ipairs(T.inCone(player.Position, ctx.dir, sp.dv.SlashRange, sp.dv.SlashAngle)) do
                if not e.isGrid then
                    any = any or e
                    T.damage(player, e, T.calc(sp, "SlashDamage", r), "physical")
                    T.vfx("XinZhao_W_SlashImpact", { follow = e, height = T.midHeight(e) })
                end
            end
            if any then XZ.stack(player, any) end
            T.windup({ key = "W", seconds = sp.dv.ThrustDelay, fn = function()   -- he stands still up to the thrust
                local tctx = { key = "W", sp = sp, rank = r, player = player, from = player.Position, dir = ctx.dir, hits = {} }
                local hit = {}
                T.play("sfx_XinZhao_XinZhaoW_missilelaunch", 0.9)
                T.launch(tctx, { range = sp.range, speed = sp.speed, width = sp.width, pierce = true, vfx = "XinZhao_w_mis", height = 60,
                    spec = { dmg = { calc = "ThrustDamage", type = "physical" }, vfx = { hit = "XinZhao_W_Thrust_tar" }, snd = { hit = "sfx_XinZhao_XinZhaoWMissile_OnHit" },
                        onHit = function(T, c, e)
                            T.slow(e, sp.dv.SlowAmount, T.calc(sp, "TotalSlowDuration", r))
                            hit[#hit + 1] = e
                        end },
                }).onEnd = function()
                    if hit[1] then XZ.stack(player, hit[1]) end
                    local far, fd
                    for _, e in ipairs(hit) do
                        if T.validTarget(e) and T.isChampion(e) then
                            local d = e.Position:Distance(tctx.from)
                            if not fd or d > fd then far, fd = e, d end
                        end
                    end
                    if far then XZ.challenge(far) end
                end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Audacious Charge: dashes (2500) at an enemy within 650 (1100 if Challenged); ChargeDamage magic to everything
    -- within 250 of it and a 30% slow for 0.5 s; ASMod (+10% per 100 AP) attack speed for 5 s
    E = {
        name = "Audacious Charge", spell = "XinZhaoE",
        kind = "target",
        cd = 11, cost = 50, anim = "spell3", range = 1100,
        dv = { APRatio = 1.2, ASMod = { 0.38, 0.38, 0.46, 0.54, 0.62, 0.7, 0.78 }, BaseDamage = { 25, 50, 75, 100, 125, 150, 175 }, ASDuration = 5, SlowDuration = 0.5, SlowAmount = 30, APToASRatio = 0.001, AoERadius = 250, Range = 650, DashSpeed = 2500 },
        calc = {
            ChargeDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            f1 = function(T, v, c) return (v("ASMod") + v("APToASRatio") * T.ap()) * 100 end,
        },
        snd = { cast = "sfx_XinZhao_XinZhaoEDash_cast", mis = false, hit = false },
        vo = "vo_XinZhao_XinZhaoEDash_cast3D",
        canCast = function(T, ctx)
            if XZ.challenged(ctx.target) then return true end
            return ctx.target.Position:Distance(ctx.player.Position) <= T.lu(ctx.sp.dv.Range) + ctx.target.Size + ctx.player.Size
        end,
        fire = function(T, ctx)
            local sp, player, r, e = ctx.sp, ctx.player, ctx.rank, ctx.target
            T.vfx("XinZhao_E_Cas", { model = true })
            T.vfx("XinZhao_E_Primary_Target", { follow = e, height = T.midHeight(e) })
            T.buff("Charge", { as = T.calc(sp, "f1", r) / 100, seconds = sp.dv.ASDuration })
            T.dash(ctx, e.Position, sp.dv.DashSpeed, { target = e, onEnd = function(T, c, pos)
                T.play("sfx_XinZhao_XinZhaoEDash_hit", 0.9)
                T.vfx("XinZhao_E_AOE_Swirl_Tar", { pos = pos })
                c.hits = {}
                for _, x in ipairs(T.enemiesNear(pos, T.lu(sp.dv.AoERadius))) do
                    T.hit(c, x, 1, { dmg = { calc = "ChargeDamage", type = "magic" } })
                    T.slow(x, sp.dv.SlowAmount / 100, sp.dv.SlowDuration)
                end
                if T.validTarget(e) then XZ.challenge(e); T.S.attackTarget = e end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Crescent Guard: a 500 sweep for TotalDamage + 15% of current health physical (capped at 600 on non-champions),
    -- knocking back (700) all but the Challenged; then for 4 s, hits from farther than 450 do nothing
    R = {
        name = "Crescent Guard", spell = "XinZhaoR",
        kind = "self",
        cd = { 120, 120, 110, 100, 100, 100, 100 }, cost = 100, cast = 0.325, anim = "spell4_v2", radius = 500,
        dv = { BaseDamage = { -25, 75, 175, 275, 375, 475, 575 }, PercentCurrentHealthDamage = 0.15, MissileDefenseBaseDuration = 4, MissileDefenseRadius = 450, MarkDuration = 3, MonsterCap = 600, Knockback = 700 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 1 * T.bonusAd() + 1.1 * T.ap() end,
        },
        snd = { cast = "sfx_XinZhao_XinZhaoR_OnCast", mis = false, hit = false },
        vo = "vo_XinZhao_XinZhaoR_cast3D",
        fire = function(T, ctx)
            local sp, player, r, p = ctx.sp, ctx.player, ctx.rank, T.state().p
            T.vfx("XinZhao_R_Cas", { model = true })
            T.vfx("XinZhao_R_CrecentShape_Cas", { model = true })
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.radius))) do
                local hp = T.leagueHp(e)
                local dmg = T.calc(sp, "TotalDamage", r) + sp.dv.PercentCurrentHealthDamage * hp
                if not T.isChampion(e) then dmg = math.min(dmg, sp.dv.MonsterCap) end
                T.damage(player, e, dmg, "physical")
                T.vfx("XinZhao_R_Tar", { follow = e, height = T.midHeight(e) })
                if XZ.challenged(e) then
                    T.play("sfx_XinZhao_XinZhaoR_hitlocation_challenged", 0.8)
                else
                    T.knockback(e, player.Position, sp.dv.Knockback)
                    T.play("sfx_XinZhao_XinZhaoR_hitlocation_knockback", 0.6)
                end
            end
            p.guard = T.frame() + T.frames(sp.dv.MissileDefenseBaseDuration)
            T.vfxStop(p.guardFx)
            p.guardFx = T.vfx("XinZhao_R_Shield_Self", { model = true, track = sp.dv.MissileDefenseBaseDuration })
            T.vfxStop(p.guardRing)   -- the circle ranged attacks can't reach him through
            p.guardRing = T.vfx("XinZhao_R_IndicatorRing", { model = true, track = sp.dv.MissileDefenseBaseDuration })
            T.play("sfx_XinZhao_XinZhaoRRangedImmunity_OnBuffActivate", 0.8)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = 0, later = {}, guard = 0 } end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            if p.q and p.q.n > 0 then
                local i = 4 - p.q.n
                return "spell1_aa_0" .. i, "sfx_XinZhao_XinZhaoQThrust" .. i
            end
            if p.stacks >= 2 then return "passive_aa_01_hit", "sfx_XinZhao_XinZhaoPassiveCritAttack" end
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            if t.isGrid then return end
            local p = T.state().p
            XZ.challenge(t)
            local q = p.q
            if q and q.n > 0 then
                q.n = q.n - 1
                q.left = T.frames(D.Q.dv.Window)
                T.damage(player, t, T.calc(D.Q, "BonusDamage", q.rank), "physical")
                T.vfx("XinZhao_Q_Swipe_0" .. (3 - q.n) .. "_Tar", { follow = t, height = T.midHeight(t) })
                local K = T.state()
                for _, k in ipairs({ "W", "E", "R" }) do
                    local st = K.s[k]
                    if st and st.cd > 0 then st.cd = math.max(0, st.cd - T.frames(1)) end
                end
                if q.n == 0 then
                    T.knockUp(t, D.Q.dv.KnockUpDuration)
                    T.vfx("XinZhao_Base_Q_Knockup_Tar", { follow = t, height = T.midHeight(t) })
                    T.vo("vo_XinZhao_Spell3DQKnockup", 0.4)
                    T.vfxStop(p.qFx); p.q = nil
                end
            end
            XZ.stack(player, t)
        end,
        ignoreHit = function(T, player, amount, flags, source)
            local p = T.state().p
            if p.guard <= T.frame() then return false end
            local e = source and source.Entity
            local s = e and (e.SpawnerEntity or e)
            if s and s.Position:Distance(player.Position) > T.lu(D.R.dv.MissileDefenseRadius) then
                T.vfx("XinZhao_R_BlockAttack", { model = true })
                T.play("sfx_XinZhao_XinZhaoRRangedImmunity_parry", 0.6)
                return true
            end
            return false
        end,
        tick = function(T, player)
            local p = T.state().p
            local now = T.frame()
            for i = #p.later, 1, -1 do local l = p.later[i]; if now >= l.f then table.remove(p.later, i); l.fn() end end
            if p.q then p.q.left = p.q.left - 1; if p.q.left <= 0 then T.vfxStop(p.qFx); p.q = nil end end
            if p.chal and (now > p.chal.untilF or not T.validTarget(p.chal.e)) then T.vfxStop(p.chal.fx); p.chal = nil end
            if p.guard > 0 and now == p.guard then T.vfxStop(p.guardRing); T.play("sfx_XinZhao_XinZhaoRRangedImmunity_OnBuffDeactivate", 0.6) end
        end,
        newRoom = function(T) local p = T.state().p; p.later, p.chal = {}, nil end,
    },
}) D = kit.def
