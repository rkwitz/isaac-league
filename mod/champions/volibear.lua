-- Volibear. Numbers from ../reference/league/volibear (scripts/champ_info.py volibear), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local VB = {}
VB.P_CHAIN, VB.P_JUMPS = 450, 4                     -- wiki: each jump within 450 of the last, 4 more enemies
VB.Q_LUNGE, VB.Q_SEEK = 1600, 1000                  -- lunge speed a guess; "toward an enemy" checks 1000 ahead
VB.E_DELAY = 2                                      -- wiki: the bolt falls after 2 s
VB.R_LEAP, VB.R_SWEET, VB.R_GROW = 1, 300, 0.35     -- wiki: lands after 1 s; epicenter 300; 35% bigger
VB.AURA = { "Volibear_Passive_zeroStacks_Aura_01", "Volibear_Passive_midStacks_Aura_01", "Volibear_Passive_maxStacks_Aura_01" }

-- The Relentless Storm: a stack for each attack or ability hit (6 s, up to 5)
function VB.stack(T)
    local p = T.state().p
    local before = p.stacks
    p.stacks = math.min(D.passive.dv.BounceCounterMax, p.stacks + 1)
    p.stackLeft = T.frames(D.passive.dv.BuffDuration)
    if p.stacks ~= before then
        T.recache()
        VB.aura(T)
        if p.stacks == D.passive.dv.BounceCounterMax then T.play("sfx_Volibear_VolibearPApplicator_OnBuffActivate", 0.6) end
    end
end

function VB.aura(T)
    local p = T.state().p
    local tier = p.stacks >= D.passive.dv.BounceCounterMax and 3 or (p.stacks >= 2 and 2 or 1)
    if tier == p.auraTier then return end
    T.vfxStop(p.auraFx)
    p.auraTier = tier
    p.auraFx = T.vfx(VB.AURA[tier], { model = true, track = 1e6 })
end

-- Lightning Claws: the target and up to 4 more, each the nearest within 450 of the last
function VB.chain(T, player, t)
    local dmg = T.calc(D.passive, "ChainLightningDamage", 1)
    local seen, cur = { [GetPtrHash(t)] = true }, t
    T.damage(player, t, dmg, "magic")
    T.vfx("Volibear_Passive_hitFlash_01", { follow = t, height = T.midHeight(t) })
    for _ = 1, VB.P_JUMPS do
        local best, bd
        for _, e in ipairs(T.enemiesNear(cur.Position, T.lu(VB.P_CHAIN))) do
            if not e.isGrid and not seen[GetPtrHash(e)] and T.validTarget(e) then
                local d = e.Position:Distance(cur.Position)
                if not bd or d < bd then best, bd = e, d end
            end
        end
        if not best then break end
        seen[GetPtrHash(best)] = true
        T.vfx("Volibear_Passive_chainLightning", { pos = cur.Position, dir = T.dirTo(cur.Position, best.Position) })
        T.damage(player, best, dmg, "magic")
        T.vfx("Volibear_Passive_hitFlash_01", { follow = best, height = T.midHeight(best) })
        cur = best
    end
    T.play("sfx_Volibear_VolibearPChain_hit", 0.6)
end

-- Thundering Smash's speed doubles while he heads at an enemy
function VB.chasing(T, player)
    if player.Velocity:Length() < 0.5 then return false end
    local dir = player.Velocity:Normalized()
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(VB.Q_SEEK))) do
        if not e.isGrid and T.dirTo(player.Position, e.Position):Dot(dir) > 0.7 then return true end
    end
    return false
end

local kit = T.define("volibear", {
    base = { hp = 650, hpLvl = 104, regen = 9, regenLvl = 0.75, ad = 65, adLvl = 3.5, armor = 35, armorLvl = 5.2, mr = 32, mrLvl = 2.05, ms = 340, range = 150, as = 0.625, asLvl = 0.02, windupOffset = 0 },
    mana = { 350, 70, 1.25, 0.1 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "volibear_idle", run = "volibear_run", death = "volibear_death", runSpeed = 381.6,   -- the run clip's own speed (feet) x skin scale
        spawn = "volibear_respawn",   -- played in the recall arrival beam
        len = {
            idle_in_r_foot = 6.27, volibear_attack1_to_run = 1.13, volibear_attack2_to_run = 1.13, volibear_attack_1 = 1.4,
            volibear_attack_2 = 1.4, volibear_bear_spell4_spell1_idle = 2.03, volibear_bear_spell4_spell1_walk = 0.73, volibear_bear_spell4_spell1_walk_to_spell4_run = 1.07,
            volibear_biped_turn_l_90 = 0.63, volibear_biped_turn_r_90 = 0.63, volibear_biped_turns_0 = 0.7, volibear_celebrate = 4.77,
            volibear_channel = 4.03, volibear_channel_wndup = 0.43, volibear_crit_end = 0.23, volibear_crit_start = 0.4,
            volibear_crit_to_idle = 0.6, volibear_crit_to_run = 1.2, volibear_dance_intro = 11.1, volibear_dance_loop = 0.9,
            volibear_death = 5, volibear_idle = 3.03, volibear_idle_in_left = 2.3, volibear_idle_variant_1 = 9.03,
            volibear_joke_cycle = 2.43, volibear_joke_intro = 6.9, volibear_knockup = 0.97, volibear_knockup_to_idle = 0.9,
            volibear_laugh = 4.8, volibear_quad_turn_0 = 0.7, volibear_quad_turn_left = 0.63, volibear_quad_turn_left_90 = 0.57,
            volibear_quad_turn_right = 0.63, volibear_quad_turn_right_90 = 0.57, volibear_recall = 8.63, volibear_respawn = 3.03,
            volibear_run = 1.17, volibear_run_boots = 1.1, volibear_run_lookaround_1 = 3.43, volibear_run_slow = 1.17,
            volibear_spell1_attack = 0.53, volibear_spell1_attack_stationary = 0.43, volibear_spell1_attack_stationary_to_idle = 2.23, volibear_spell1_attack_to_autoattack = 1.43,
            volibear_spell1_attack_to_run = 1.1, volibear_spell1_idle_in = 0.9, volibear_spell1_idle_to_run = 0.23, volibear_spell1_idle_v2 = 2.03,
            volibear_spell1_intro = 1.03, volibear_spell1_intro_to_run = 1.07, volibear_spell1_outro = 2.37, volibear_spell1_run = 0.7,
            volibear_spell1_run_to_biped_run = 2.33, volibear_spell1_to_autoattack = 1.33, volibear_spell2 = 1.43, volibear_spell2_slash = 1.3,
            volibear_spell2_slash_to_idle = 1.27, volibear_spell2_slash_to_walk = 1.3, volibear_spell2_to_idle = 1.13, volibear_spell2_to_run = 1.43,
            volibear_spell3 = 2.9, volibear_spell3_moving = 2.9, volibear_spell3_to_idle = 0.93, volibear_spell4_ground_pound = 1.03,
            volibear_spell4_ground_pound_cast = 0.07, volibear_spell4_ground_pound_hold = 1.03, volibear_spell4_ground_pound_leadout = 0.37, volibear_spell4_ground_pound_to_autoattack = 1.5,
            volibear_spell4_ground_pound_to_idle = 3.13, volibear_spell4_ground_pound_to_run = 0.47, volibear_spell4_idle = 10.03, volibear_spell4_spell1_attack_to_run = 1.1,
            volibear_spell4_spell1_intro = 1.03, volibear_spell4_spell1_outro = 2.37, volibear_spell4_spell1_walk = 0.73, volibear_spell4_tower_attacks_1 = 1.4,
            volibear_spell4_tower_attacks_2 = 1.43, volibear_spell4_walk = 1.17, volibear_spell4_walk_intro_spell1_run = 1.13, volibear_starting_run = 0.9,
            volibear_starting_run_to_standing_idle = 2.17, volibear_taunt = 6, volibear_tower_attack = 1.27,
        },
        impact = { volibear_attack_1 = 11, volibear_attack_2 = 11 },   -- castFrame
    },
    attack = {
        anims = { "volibear_attack_1", "volibear_attack_2" },
        snd = { "sfx_Volibear_VolibearBasicAttack", "sfx_Volibear_VolibearBasicAttack" },   -- no BasicAttack2 events were extracted,
        hit = "Volibear_BasicAttack_Hit_Right", critHit = "Volibear_hitFlash_Crit",
    },
    greet = "vo_Volibear_FirstEncounter3DGeneral",
    killVo = "vo_Volibear_Kill3DGeneral",
    -- The Relentless Storm: each attack or ability hit gives a stack (6 s, max 5) of AttackSpeedCalc attack speed; at
    -- 5 his attacks also deal ChainLightningDamage magic to the target and 4 more enemies, each within 450 of the last
    passive = {
        name = "The Relentless Storm",
        dv = { PDamageRatio = 0.2, BounceCounterMax = 5, APRatio = 0.45, BuffDuration = 6, PAttackSpeed = 0.05 },
        calc = {
            ChainLightningDamage = function(T, v, c) return T.breakpoints(11, 1, { { 4, 2, 0 }, { 7, 3, 0 }, { 14, 4, 0 } }) + v("APRatio") * T.ap() + 0.2 * T.bonusAd() end,
            AttackSpeedCalc = function(T, v, c) return v("PAttackSpeed") + 0.0004 * T.ap() end,
        },
        pct = { AttackSpeedCalc = true },
        text = function(T) local n = T.state().p.stacks or 0; return n > 0 and tostring(n) or "" end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Thundering Smash: 4 s of MinSpeed move speed (MaxSpeed while heading at an enemy); his next attack (+25 range,
    -- an attack reset) carries him to the target for CalculatedDamage in all and a 1 s stun
    Q = {
        name = "Thundering Smash", spell = "VolibearQ",
        kind = "self",
        cd = { 0, 14, 13, 12, 11, 10, 10 }, cost = 50,
        dv = { BaseDamage = { 0, 10, 20, 30, 40, 50, 60 }, MinSpeed = { 0.085, 0.12, 0.155, 0.19, 0.225, 0.26, 0.295 }, MaxSpeed = { 0.17, 0.24, 0.31, 0.38, 0.45, 0.52, 0.59 }, Duration = 4, StunDuration = 1, BonusADRatio = 1.6, BonusRange = 25 },
        calc = {
            CalculatedDamage = function(T, v, c) return v("BaseDamage") + 1 * T.totalAd() + v("BonusADRatio") * T.bonusAd() end,
            ADRatioTooltip = function(T, v, c) return v("BonusADRatio") * T.bonusAd() end,
            MinSpeedCalc = function(T, v, c) return v("MinSpeed") end,
            MaxSpeedCalc = function(T, v, c) return v("MaxSpeed") end,
        },
        pct = { MinSpeedCalc = true, MaxSpeedCalc = true },
        snd = { cast = "sfx_Volibear_VolibearQ_OnCast", mis = false, hit = false },
        vo = "vo_Volibear_VolibearQ_cast3D",
        fire = function(T, ctx)
            local p = T.state().p
            p.q = { rank = ctx.rank, left = T.frames(ctx.sp.dv.Duration), fx = T.vfx("Volibear_Q_ShieldRune_L", { model = true, track = ctx.sp.dv.Duration }) }
            T.playAction("volibear_spell1_intro", 1, ctx.dir, true)
            T.play("sfx_Volibear_VolibearQ_OnBuffActivate", 0.7)
            T.resetAttack()
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Frenzied Maul: bites an enemy within 325 for TotalDamage (counts as an attack hit for his passive), marking it
    -- 8 s; on a marked target EmpoweredDamage instead, and he heals BaseHeal + HealPercent of missing health (half
    -- from non-champions)
    W = {
        name = "Frenzied Maul", spell = "VolibearW",
        kind = "target",
        cd = 5, cost = { 20, 25, 30, 35, 40, 40 }, cast = 0.25, anim = "volibear_spell2_slash", range = 325,
        vfx = { hit = "Volibear_W_hit_01" },
        dv = { BaseDamage = { -20, 5, 30, 55, 80, 105, 130 }, HealPercent = { 0.05, 0.08, 0.11, 0.14, 0.17, 0.2, 0.23 }, BonusHealthRatio = 0.06, MarkDuration = 8, W2DamageMultiplier = 1.5, BaseHeal = { 5, 20, 35, 50, 65, 80, 95 }, MinionAndMonsterMod = 0.5, W2BonusADDamageMultiplier = 0.0025 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 1.1 * T.totalAd() + v("BonusHealthRatio") * T.bonusHp() end,
            EmpoweredDamage = function(T, v, c) return (c("TotalDamage")) * ((v("W2DamageMultiplier") + v("W2BonusADDamageMultiplier") * T.bonusAd())) end,
            PercentMissingHealthHealingRatio = function(T, v, c) return v("HealPercent") end,
        },
        pct = { PercentMissingHealthHealingRatio = true },
        snd = { cast = "sfx_Volibear_VolibearW_cast", mis = false, hit = false },
        vo = "vo_Volibear_VolibearW_cast3D",
        fire = function(T, ctx)
            local sp, r, player, e = ctx.sp, ctx.rank, ctx.player, ctx.target
            if not T.validTarget(e) then return end
            local p = T.state().p
            local h = GetPtrHash(e)
            local marked = p.marks[h] ~= nil
            T.damage(player, e, T.calc(sp, marked and "EmpoweredDamage" or "TotalDamage", r), "physical")
            T.vfx(marked and "Volibear_W_Chomp" or "Volibear_W_Slash", { follow = e, height = T.midHeight(e) })
            T.play(marked and "sfx_Volibear_VolibearWEmp_hit" or "sfx_Volibear_VolibearW_hit", 0.9)
            VB.stack(T)
            if marked then
                T.vfxStop(p.marks[h].fx)
                p.marks[h] = nil
                local heal = T.val(sp.dv.BaseHeal, r) + T.val(sp.dv.HealPercent, r) * math.max(0, T.maxHp() - T.H.hp)
                if not T.isChampion(e) then heal = heal * sp.dv.MinionAndMonsterMod end
                T.heal(player, heal)
                T.vfx("Volibear_W_LifeSteal", { model = true })
            elseif T.validTarget(e) then
                p.marks[h] = { e = e, left = T.frames(sp.dv.MarkDuration), fx = T.vfx("Volibear_W_Marked", { follow = e, height = T.midHeight(e), track = sp.dv.MarkDuration }) }
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Sky Splitter: a bolt strikes a point within 1200 after 2 s: CalculatedDamage + PercentDamage max health magic
    -- within 325 (MonsterDamageCap to non-champions) and a 40% slow for 2 s; if he stands in it, a ShieldValue shield 3 s
    E = {
        name = "Sky Splitter", spell = "VolibearE",
        kind = "circle",
        cd = 16, cost = 50, cast = 0.25, anim = "volibear_spell3", range = 1200, radius = 325,
        vfx = { cast = "Volibear_E_cas" },
        dv = { SlowAmount = 0.4, BaseDamage = { 50, 80, 110, 140, 170, 200, 230 }, PercentDamage = { 0.1, 0.11, 0.12, 0.13, 0.14, 0.15, 0.16 }, ShieldAmount = 0.14, MonsterDamageCapBase = { 35, 150, 265, 380, 495, 610, 725 }, ShieldDuration = 3, APRatio = 0.7, ShieldAPRatio = 0.75, SlowDuration = 2 },
        calc = {
            ShieldValue = function(T, v, c) return (v("ShieldAmount")) * T.maxHp() + v("ShieldAPRatio") * T.ap() end,
            CalculatedDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            APRatioTooltip = function(T, v, c) return v("APRatio") * T.ap() end,
            ShieldAPRatioTooltip = function(T, v, c) return v("ShieldAPRatio") * T.ap() end,
            TotalDamageTooltip = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            MonsterDamageCap = function(T, v, c) return v("MonsterDamageCapBase") + v("APRatio") * T.ap() end,
        },
        snd = { cast = "sfx_Volibear_VolibearE_OnCast", mis = false, hit = false },
        vo = "vo_Volibear_VolibearE_cast3D",
        fire = function(T, ctx)
            local pos = ctx.point
            T.play("sfx_Volibear_VolibearE_buffactivate", 0.6)
            table.insert(T.state().p.bolts, { ctx = ctx, pos = pos, left = T.frames(VB.E_DELAY),
                fx = T.vfx("Volibear_E_AOE_Warning", { pos = pos, track = VB.E_DELAY }) })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Stormbringer: leaps to a point within 700, landing after 1 s: SweetSpotDamage physical within 300 and a 50% slow
    -- within 550 for 1 s; for 12 s he has HealthAmount more health, +50 range and is 35% bigger (towers: none here)
    R = {
        name = "Stormbringer", spell = "VolibearR",
        kind = "circle",
        cd = { 160, 160, 135, 110, 110, 110, 110 }, cost = 100, anim = "volibear_spell4_ground_pound_cast", range = 700, radius = 550,
        dv = { SweetSpotDamage = { 100, 300, 500, 700, 900, 1100, 1300 }, DashSpeed = 750, TransformDuration = 12, HealthAmount = { 0, 175, 350, 525, 700, 875, 1050 }, TowerDamage = { 0, 300, 500, 700, 900, 1100, 1300 }, SlowAmount = 0.5, SlowDuration = 1, BonusAttackRange = 50, TowerDisableDuration = { 1, 2, 3, 4, 5, 6, 7 }, APRatio = 1.25, Effect1Amount = { 0, 75, 115, 155, 0, 0, 0 }, Effect2Amount = { 0, 9, 9, 9, 0, 0, 0 }, Effect3Amount = { 12, 12, 12, 12, 0, 0, 0 }, Effect4Amount = 8, Effect5Amount = 0.08 },
        calc = {
            ADRatio = function(T, v, c) return 2.5 * T.bonusAd() end,
            APRatioTooltip = function(T, v, c) return v("APRatio") * T.ap() end,
            TowerDamageTooltip = function(T, v, c) return v("TowerDamage") + v("APRatio") * T.ap() + 2.5 * T.bonusAd() end,
            SweetSpotDamageTooltip = function(T, v, c) return v("SweetSpotDamage") + v("APRatio") * T.ap() + 2.5 * T.bonusAd() end,
        },
        dmg = { calc = "SweetSpotDamageTooltip", type = "physical" },
        vfx = { hit = "Volibear_R_Impact_Dust_A" },
        snd = { cast = "sfx_Volibear_VolibearR_cast", mis = false, hit = "sfx_Volibear_VolibearRSweetSpot_hit" },
        vo = "vo_Volibear_VolibearR_cast3D",
        fire = function(T, ctx)
            local sp, player, p = ctx.sp, ctx.player, T.state().p
            local to = ctx.point
            local warn = T.vfx("Volibear_R_AOE_Warning", { pos = to, track = VB.R_LEAP })
            local shadow = T.vfx("Volibear_R_leapGroundShadow", { pos = to, track = VB.R_LEAP })
            T.play("sfx_Volibear_VolibearR_jump", 0.9)
            T.playAction("volibear_spell4_ground_pound", 1, ctx.dir, false)
            p.leaping = true
            local secs = sp.dv.TransformDuration
            T.buff("R", { hp = T.val(sp.dv.HealthAmount, ctx.rank), seconds = secs, onEnd = function()
                local pp = T.state().p
                for _, f in ipairs(pp.rFx or {}) do T.vfxStop(f) end
                pp.rFx = nil
                T.play("sfx_Volibear_VolibearR_OnBuffDeactivate", 0.7)
            end })
            p.rFx = { T.vfx("Volibear_R_Buf_Max", { model = true, track = secs }), T.vfx("Volibear_R_attack_buf_L", { model = true, track = secs }),
                      T.vfx("Volibear_R_attack_buf_R", { model = true, track = secs }) }
            T.play("sfx_Volibear_VolibearR_buffactive_self", 0.7)
            local d = to:Distance(player.Position) / T.lu(1)
            T.dash(ctx, to, math.max(200, d / VB.R_LEAP), { onEnd = function(T, c, pos)
                p.leaping = false
                T.vfxStop(warn); T.vfxStop(shadow)
                T.playAction("volibear_spell4_ground_pound_leadout", 1, c.dir, true)
                T.vfx("Volibear_R_landingImpact_01", { pos = pos })
                T.vfx("Volibear_R_thunderFist_Bolt", { pos = pos })
                T.play("sfx_Volibear_VolibearR_hit_ground", 1)
                c.hits = {}
                for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.radius))) do
                    if not e.isGrid then
                        T.slow(e, sp.dv.SlowAmount, sp.dv.SlowDuration)
                        if e.Position:Distance(pos) <= T.lu(VB.R_SWEET) + e.Size then T.hit(c, e) end
                    end
                end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = 0, stackLeft = 0, marks = {}, bolts = {} } end,
        asBonus = function(T) return T.state().p.stacks * T.calc(D.passive, "AttackSpeedCalc", 1) end,
        speedMult = function(T)
            local q = T.state().p.q
            if not q then return 1 end
            return 1 + T.val(T.state().p.chasing and D.Q.dv.MaxSpeed or D.Q.dv.MinSpeed, q.rank)
        end,
        ghost = function(T) return T.state().p.q ~= nil or T.state().p.leaping == true end,
        modelScale = function(T) return T.hasBuff("R") and 1 + VB.R_GROW or 1 end,
        range = function(T, player, r)
            if T.hasBuff("R") then r = r + D.R.dv.BonusAttackRange end
            if T.state().p.q then r = r + D.Q.dv.BonusRange end
            return r
        end,
        locomotion = function(T, moving)
            local an = D.anims
            if T.state().p.q then return moving and "volibear_spell1_run" or "volibear_spell1_idle_v2", an.runSpeed end
            if T.hasBuff("R") then return moving and "volibear_spell4_walk" or "volibear_spell4_idle", an.runSpeed end
        end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            if p.q and not t.isGrid then
                p.lunge = { t = t }
                return "volibear_spell1_attack", "sfx_Volibear_VolibearQAttack"
            end
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            p.lunge = nil
            if t.isGrid then return end
            local q = p.q
            if q then
                p.q = nil
                T.vfxStop(q.fx)
                T.recache()
                if T.validTarget(t) then
                    T.damage(player, t, math.max(0, T.calc(D.Q, "CalculatedDamage", q.rank) - T.totalAd()), "physical")
                    T.stun(t, D.Q.dv.StunDuration)
                end
            end
            if p.stacks >= D.passive.dv.BounceCounterMax and T.validTarget(t) then VB.chain(T, player, t) end
            VB.stack(T)
        end,
        onSpellHit = function(T, ctx, e) VB.stack(T) end,
        tick = function(T, player)
            local p = T.state().p
            if p.stacks > 0 then
                p.stackLeft = p.stackLeft - 1
                if p.stackLeft <= 0 then
                    if p.stacks >= D.passive.dv.BounceCounterMax then T.play("sfx_Volibear_VolibearPApplicator_OnBuffDeactivate", 0.5) end
                    p.stacks = 0
                    T.recache()
                    VB.aura(T)
                end
            elseif not p.auraTier then VB.aura(T) end
            local q = p.q
            if q then
                q.left = q.left - 1
                local ch = VB.chasing(T, player)
                if ch ~= (p.chasing or false) then p.chasing = ch; T.recache() end
                if q.left <= 0 then
                    p.q, p.lunge = nil, nil
                    T.vfxStop(q.fx)
                    T.vfx("Volibear_Q_BuffBreak", { model = true })
                    T.play("sfx_Volibear_VolibearQ_OnBuffDeactivate", 0.6)
                    T.recache()
                end
            end
            local l = p.lunge
            if l then
                if not T.validTarget(l.t) then p.lunge = nil
                else
                    local d = l.t.Position - player.Position
                    local gap = d:Length() - l.t.Size - player.Size - 4
                    if gap > 0 then player.Position = player.Position + d:Resized(math.min(gap, T.perFrame(VB.Q_LUNGE))) end
                end
            end
            for h, m in pairs(p.marks) do
                m.left = m.left - 1
                if m.left <= 0 or not T.validTarget(m.e) then T.vfxStop(m.fx); p.marks[h] = nil end
            end
            for i = #p.bolts, 1, -1 do
                local b = p.bolts[i]
                b.left = b.left - 1
                if b.left <= 0 then
                    table.remove(p.bolts, i)
                    local sp, r = D.E, b.ctx.rank
                    T.vfx("Volibear_E_AOE", { pos = b.pos })
                    T.play("sfx_Volibear_VolibearE_explo", 1)
                    local any = false
                    for _, e in ipairs(T.enemiesNear(b.pos, T.lu(sp.radius))) do
                        if not e.isGrid then
                            local _, max = T.leagueHp(e)
                            local amt = T.calc(sp, "CalculatedDamage", r) + T.val(sp.dv.PercentDamage, r) * max
                            if not T.isChampion(e) then amt = math.min(amt, T.calc(sp, "MonsterDamageCap", r)) end
                            T.damage(player, e, amt, "magic")
                            T.slow(e, sp.dv.SlowAmount, sp.dv.SlowDuration)
                            T.vfx("Volibear_E_Hit_01", { follow = e, height = T.midHeight(e) })
                            any = true
                        end
                    end
                    if any then T.play("sfx_Volibear_VolibearE_hit", 0.8); VB.stack(T) end
                    if player.Position:Distance(b.pos) <= T.lu(sp.radius) then
                        T.shield(T.calc(sp, "ShieldValue", r), sp.dv.ShieldDuration)
                        T.vfx("Volibear_E_Shield_01", { model = true, track = sp.dv.ShieldDuration })
                        T.play("sfx_Volibear_VolibearEShield_OnBuffActivate", 0.7)
                    end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.marks, p.bolts, p.lunge, p.leaping = {}, {}, nil, false
        end,
    },
}) D = kit.def
