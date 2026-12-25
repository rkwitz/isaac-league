-- Udyr. Numbers from ../reference/league/udyr (scripts/champ_info.py udyr), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

-- Udyr: four stances. Casting one swaps him into it (1.5 s global cooldown on the others); casting it again within
-- 5 s while Awakened Spirit is ready Awakens it (free, 0.5 s global cooldown, Awakened Spirit back on its 50/40/30/20 s
-- cooldown). Each cast also readies Monk Training for the next two attacks.
local US = {}
US.ANIM = {   -- stance activation, idle, run (run clip speed from champ_lua.run_speed), attack clips
    Q = { cast = "spell1_activate", idle = "spell1_idle", run = "spell1_run", runSpeed = 264.3, atk = { "spell1_attack1", "spell1_attack2" } },
    W = { cast = "spell2_activation", idle = "spell2_idle", run = "spell2_run", runSpeed = 236.2, atk = { "spell2_attack", "spell2_attack" },
          emp = { "spell2_enhancedattack1", "spell2_enhancedattack2" } },
    E = { cast = "spell3", idle = "spell3_idle", run = "spell3_run", runSpeed = 281.5, atk = { "spell3_attack1", "spell3_attack2" } },
    R = { cast = "spell4", idle = "spell4_idle", run = "spell4_run", runSpeed = 305.4, atk = { "spell4_attack1", "spell4_attack2" } },
}
US.SPIRIT = { Q = "Tiger", W = "Turtle", E = "Bear", R = "Phoenix" }   -- the stances' old names in the effect files
US.N = { Q = "01", W = "02", E = "03", R = "04" }
US.IDLE = { Q = "Udyr_Idle_Q_IdleVFX01", W = "Udyr_Idle_W_IdleVFX001", E = "Udyr_Idle_E_IdleVFX01", R = "Udyr_Idle_R_IdleVFX01" }

function US.awakenCd() return T.frames(T.calc(D.passive, "UltCD", 1)) end

local function gcd(except, sec)
    local K = T.state()
    for _, k in ipairs({ "Q", "W", "E", "R" }) do
        local st = K.s[k]
        if k ~= except and st then
            st.cd = math.max(st.cd, T.frames(sec))
            st.recast = nil
        end
    end
end

-- the part every stance cast shares; `aw` for the Awakened recast
function US.enter(T, ctx, key, aw)
    local p, player = T.state().p, ctx.player
    if p.stance ~= key then US.leave(T, p.stance) end
    p.stance = key
    p.empow = { key = key, n = 2, aw = aw }
    p.monk = { n = 2, left = T.frames(D.passive.dv.AttackSpeedDuration) }
    gcd(key, aw and D.passive.dv.GlobalCDEmpowered or D.passive.dv.GlobalCD)
    T.vfxStop(p.idleFx)
    p.idleFx = T.vfx(US.IDLE[key], { model = true, track = 600 })
    T.vfx(aw and ("Udyr_Passive_Awaken_Cast" .. US.N[key]) or ("Udyr_" .. US.SPIRIT[key] .. "Stance"), { model = true })
    T.vfx("Udyr_Passive_Attack_Ready_Cast" .. US.N[key], { model = true })
    T.play("sfx_Udyr_Udyr" .. key .. "_stance_cast" .. (aw and "_awakened" or ""), 0.9)
    T.vo("vo_Udyr_Spell3D" .. key .. (aw and "2" or "1") .. "Cast", 0.6)
    if aw then
        p.awCd, p.awTotal = US.awakenCd(), US.awakenCd()
        T.play("sfx_Udyr_UdyrPassive_buffactivate", 0.7)
        T.playAction(US.ANIM[key].cast, 1, nil, true)
    elseif p.awCd <= 0 then   -- recast within 5 s to Awaken it
        T.state().s[key].recast = { left = T.frames(5), text = "!" }
    end
    T.recache()
end
function US.leave(T, key)
    local p = T.state().p
    if key == "Q" then p.qLeft = 0 end
end

-- Q's Awakened lightning: six strikes over a second around the struck enemy, jumping to others within BounceRange
function US.lightning(player, target, rank)
    local p = T.state().p
    p.bolts[#p.bolts + 1] = { pos = target.Position, last = target, n = 6, t = 0, rank = rank }
end
function US.bolt(player, b)
    local sp = D.Q
    local near = T.enemiesNear(b.last and T.validTarget(b.last) and b.last.Position or b.pos, T.lu(sp.dv.BounceRange))
    if #near == 0 then return end
    local e = near[math.random(#near)]
    if #near > 1 and e == b.last then e = near[(math.random(#near - 1) % #near) + 1] end
    local frac = T.calc(sp, "EmpoweredLightningBonus", b.rank)
    T.maxHpDamage(player, e, frac, "magic", not T.isChampion(e) and T.calc(sp, "MonsterCap", b.rank) or nil)
    T.vfx("Udyr_Q_chainLightning_01", { pos = e.Position })
    T.vfx("Udyr_Q_Lightning_hitFlash_01", { follow = e, height = T.midHeight(e) })
    T.play(#near > 2 and "sfx_Udyr_UdyrQBounceMis_hit_large" or (#near > 1 and "sfx_Udyr_UdyrQBounceMis_hit_med" or "sfx_Udyr_UdyrQBounceMis_hit_small"), 0.5)
    b.last, b.pos = e, e.Position
end

local kit = T.define("udyr", {
    ranks = { max = 6, basicR = true },   -- no ultimate: all four go to 6 on the basic abilities' levels
    base = { hp = 664, hpLvl = 92, regen = 6, regenLvl = 0.75, ad = 62, adLvl = 4, armor = 31, armorLvl = 4.7, mr = 32, mrLvl = 2.05, ms = 350, range = 125, as = 0.65, asLvl = 0.03, windupOffset = -0.102 },
    mana = { 271, 50, 1.5, 0.09 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "spell2_idle", run = "spell2_run", death = "death", runSpeed = 236.2,   -- the run clip's own speed (feet) x skin scale
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            channel = 0.9, dance_intro = 2.9, dance_loop = 2.63, death = 4.03,
            joke_cycle = 3.63, joke_intro = 8.13, knockup = 1, laugh = 3.57,
            laugh_to_bear_idle = 0.8, laugh_to_boar_idle = 0.7, laugh_to_phoenix_idle = 0.83, laugh_to_ram_idle = 0.8,
            recal_winddown_to_boar_idle = 0.53, recall = 8.7, recall_winddown = 1.2, recall_winddown_to_bear_idle = 0.67,
            recall_winddown_to_phoenix_idle = 0.6, recall_winddown_to_ram_idle = 0.6, respawn = 1.7, run_homeguard = 0.87,
            spell1_activate = 0.2, spell1_activate_to_run = 1.1, spell1_attack1 = 0.4, spell1_attack1_to_idle = 2.8,
            spell1_attack1_to_run = 1.07, spell1_attack2 = 0.4, spell1_attack2_to_idle = 2.53, spell1_attack2_to_run = 1.1,
            spell1_idle = 1.5, spell1_idlein = 3.43, spell1_run = 1.1, spell1_run_fast = 1.1,
            spell1_to_idle = 1.43, spell2_activation = 0.17, spell2_activation_to_idle = 1.67, spell2_activation_to_run = 1.07,
            spell2_attack = 0.47, spell2_attack1_to_run = 1.6, spell2_attack2_to_run = 1.6, spell2_attack_to_idle = 1.87,
            spell2_attack_to_run = 1.57, spell2_enhancedattack1 = 0.4, spell2_enhancedattack1_to_idle = 1.33, spell2_enhancedattack2 = 0.4,
            spell2_enhancedattack2_to_idle = 1.43, spell2_idle = 1.23, spell2_idlein = 0.9, spell2_run = 1.1,
            spell2_run_fast = 1.1, spell3 = 0.17, spell3_attack1 = 0.4, spell3_attack1_to_idle = 1.83,
            spell3_attack1_to_run = 1.03, spell3_attack2 = 0.4, spell3_attack2_to_idle = 1.83, spell3_attack2_to_run = 1.6,
            spell3_enhanced_attack = 0.5, spell3_enhanced_attack_to_idle = 1.43, spell3_enhanced_attack_to_run = 1.03, spell3_idle = 0.97,
            spell3_idlein = 0.7, spell3_run = 1.1, spell3_to_idle = 1.2, spell3_to_run = 2.47,
            spell4 = 0.63, spell4_attack1 = 0.4, spell4_attack1_to_idle = 1.53, spell4_attack1_to_run = 0.97,
            spell4_attack2 = 0.4, spell4_attack2_to_idle = 1.47, spell4_attack2_to_run = 1, spell4_idle = 1.1,
            spell4_idlein = 2.43, spell4_run = 1.1, spell4_run_fast = 1.1, spell4_to_idle = 0.47,
            stunned = 1.03, taunt = 2.53, taunt_to_bear_idle = 0.53, taunt_to_boar_idle = 0.47,
            taunt_to_phoenix_idle = 0.57, taunt_to_ram_idle = 0.53,
        },
        impact = { spell2_attack = 12 },   -- castFrame
    },
    attack = {
        anims = { "spell2_attack", "spell2_attack" },   -- before any stance: the base Idle1/Run1/Attack clips are Mantle's
        snd = { "sfx_Udyr_UdyrBasicAttack", "sfx_Udyr_UdyrBasicAttack2" },
    },
    greet = "vo_Udyr_FirstEncounter3DGeneral",
    killVo = "vo_Udyr_Kill3DGeneral",
    -- Bridge Between: Awakened Spirit (the recast, US.enter) on a 50/40/30/20 s cooldown by level, starting full;
    -- Monk Training: the next two attacks within 4 s of a cast get 30% attack speed and each takes 5% of Awakened
    -- Spirit's cooldown off (not under 1 s left)
    passive = {
        name = "Bridge Between",
        dv = { GlobalCD = 1.5, GlobalCDEmpowered = 0.5, UltCDReduction = 0.05, AttackSpeedDuration = 4, UltCDMultiplier = 1 },
        calc = {
            AttackSpeed = function(T, v, c) return 0.3 end,
            UltCD = function(T, v, c) return (T.breakpoints(50, 0, { { 6, 0, -10 }, { 11, 0, -10 }, { 16, 0, -10 } })) * (v("UltCDMultiplier")) end,
        },
        pct = { AttackSpeed = true },
        cd = function(T) return T.state().p.awCd or 0 end,
        cdTotal = function(T) return T.state().p.awTotal or 1 end,
        ready = function(T) return (T.state().p.awCd or 1) <= 0 end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Wilding Claw: AttackSpeedBase attack speed and OnHitDamage on every attack for 4 s; the next two attacks reach
    -- AttackRange further and add MaxHPOnHit1 of the target's max health (capped at MonsterCap on non-champions).
    -- Awakened: EmpoweredTotalAS, Q2TotalOnHitHPDamage, and each of the two attacks calls US.lightning.
    Q = {
        name = "Wilding Claw", spell = "UdyrQ",
        kind = "self",
        cd = 6, cost = 20, cast = 0.25, anim = "spell1_activate",
        dv = { AttackSpeedBase = { 0.08, 0.2, 0.32, 0.44, 0.56, 0.68, 0.8 }, AttackSpeedDurationBase = 4, AttackSpeedDurationEmpowered = 4, MaxHPOnHitBase = { 0.02, 0.03, 0.04, 0.05, 0.06, 0.07, 0.08 }, RepeatBouncePenalty = 1, LightningAPRatio = 6e-05, Bounces = 6, BounceRange = 450, BaseDamage = { 0, 6, 12, 18, 24, 30, 36 }, MaxHPADRatio = 0.00035, Q2MaxHPADRatio = 0.0005, AttackRange = 50, LightningDamageLevel1 = 0.015, LightningDamageLevel18 = 0.03, EmpoweredBonusASLevel1 = 0.2, EmpoweredBonusASLevel18 = 0.7, OnHitBonusHPRatio = { 0.008, 0.01, 0.012, 0.014, 0.016, 0.018, 0.02 } },
        calc = {
            -- {ee18a47b}: the by-level interpolations between the Level1 / Level18 values
            EmpoweredTotalAS = function(T, v, c) return v("AttackSpeedBase") + T.byLevel(v("EmpoweredBonusASLevel1"), v("EmpoweredBonusASLevel18")) end,
            MonsterCap = function(T, v, c) return 15 + 0.5 * T.ap() + 1 * T.bonusAd() end,
            MaxHPOnHit1 = function(T, v, c) return v("MaxHPOnHitBase") + v("MaxHPADRatio") * T.bonusAd() end,
            EmpoweredLightningBonus = function(T, v, c) return T.byLevel(v("LightningDamageLevel1"), v("LightningDamageLevel18")) + v("LightningAPRatio") * T.ap() end,
            EmpoweredLightningBonusMax = function(T, v, c) return c("EmpoweredLightningBonus") * (1 + (v("Bounces") - 1) * v("RepeatBouncePenalty")) end,
            OnHitDamage = function(T, v, c) return v("BaseDamage") + 0.2 * T.bonusAd() + v("OnHitBonusHPRatio") * T.bonusHp() end,
            Q2TotalOnHitHPDamage = function(T, v, c) return v("MaxHPOnHitBase") + T.byLevel(0.02, 0.04) + v("Q2MaxHPADRatio") * T.bonusAd() + 1e-05 * T.bonusHp() end,
        },
        pct = { EmpoweredTotalAS = true, MaxHPOnHit1 = true, EmpoweredLightningBonus = true, EmpoweredLightningBonusMax = true, Q2TotalOnHitHPDamage = true },
        snd = { cast = false, mis = false, hit = false },
        fire = function(T, ctx)
            local p = T.state().p
            US.enter(T, ctx, "Q", false)
            p.qLeft, p.qAw = T.frames(ctx.sp.dv.AttackSpeedDurationBase), false
            p.qRank = ctx.rank
            T.recache()
        end,
        recast = function(T, rc, player, aim)
            local p = T.state().p
            if p.awCd > 0 or T.locked() then return false end
            T.state().s.Q.recast = nil
            local r = T.rank("Q")
            US.enter(T, { player = player, rank = r }, "Q", true)
            p.qLeft, p.qAw, p.qRank = T.frames(D.Q.dv.AttackSpeedDurationEmpowered), true, r
            T.play("sfx_Udyr_UdyrQActivation_buffactivate_awakened", 0.8)
            T.recache()
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Iron Mantle: a TotalShield shield for 4 s; the next two attacks heal LifeSteal of their damage plus LifeOnHit.
    -- Awakened: RecastShield more shield, RecastHeal over 4 s (every 0.25 s), and double both on the two attacks.
    W = {
        name = "Iron Mantle", spell = "UdyrW",
        kind = "self",
        cd = 6, cost = 40, cast = 0.25, anim = "spell2_activation",
        dv = { ShieldDuration = 4, ShieldBase = { 25, 45, 65, 85, 105, 125, 145 }, LifeOnHitHPRatio = 0.012, ShieldPercentHealth = { 0.017, 0.02, 0.023, 0.026, 0.029, 0.032, 0.035 }, LifeSteal = { 0.14, 0.15, 0.16, 0.17, 0.18, 0.19, 0.2 }, HealAttackMult = 2, ShieldAPRatio = 0.4, OnHitHealAPRatio = 0.08, PercentOfShieldHealAmount = 0.5 },
        calc = {
            TotalShield = function(T, v, c) return v("ShieldBase") + v("ShieldPercentHealth") * T.maxHp() + v("ShieldAPRatio") * T.ap() + 0.5 * T.bonusAd() end,
            LifeOnHit = function(T, v, c) return v("LifeOnHitHPRatio") * T.maxHp() + v("OnHitHealAPRatio") * T.ap() end,
            RecastShield = function(T, v, c) return T.byLevel(20, 150) + v("ShieldBase") + 0.65 * T.ap() + 0.08 * T.maxHp() + 1 * T.bonusAd() end,
            RecastHeal = function(T, v, c) return (c("RecastShield")) * (v("PercentOfShieldHealAmount")) end,
            LifeOnHitAwakened = function(T, v, c) return (c("LifeOnHit")) * (v("HealAttackMult")) end,
        },
        snd = { cast = false, mis = false, hit = false },
        fire = function(T, ctx)
            local sp = ctx.sp
            US.enter(T, ctx, "W", false)
            T.shield(T.calc(sp, "TotalShield", ctx.rank), sp.dv.ShieldDuration)
            T.vfx("Udyr_TurtleStance_buf", { model = true, track = sp.dv.ShieldDuration })
        end,
        recast = function(T, rc, player, aim)
            local p = T.state().p
            if p.awCd > 0 or T.locked() then return false end
            T.state().s.W.recast = nil
            local sp, r = D.W, T.rank("W")
            US.enter(T, { player = player, rank = r }, "W", true)
            T.shield(T.calc(sp, "RecastShield", r), sp.dv.ShieldDuration)
            local ticks = sp.dv.ShieldDuration / 0.25
            p.wHeal = { left = ticks, per = T.calc(sp, "RecastHeal", r) / ticks, t = 0 }
            T.vfx("Udyr_TurtleStance_buf", { model = true, track = sp.dv.ShieldDuration })
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Blazing Stampede: MoveSpeed move speed fading over 4 s; while in the stance his attacks pounce on targets up to
    -- 600 away (+75 Awakened) and stun them StunDuration (ICD s before the same one can be stunned again). Awakened:
    -- MoveSpeedBonus more for 1.5 s (its crowd-control immunity has nothing to block: Isaac's monsters don't stun).
    E = {
        name = "Blazing Stampede", spell = "UdyrE",
        kind = "self",
        cd = 6, cost = 40, cast = 0.25, anim = "spell3",
        dv = { ICD = { 6.4, 6, 5.6, 5.2, 4.8, 4.4, 4 }, BaseMoveSpeed = { 0.19, 0.25, 0.31, 0.37, 0.43, 0.49, 0.55 }, MoveSpeedDuration = 4, StunDuration = 0.75, EmpoweredBonusRange = 75, UnstoppableDuration = 1.5, PounceRange = 600, PounceSpeed = 1200 },
        calc = {
            MoveSpeedBonus = function(T, v, c) return T.byLevel(0.3, 0.4) + 0.001 * T.bonusAd() end,
            MoveSpeed = function(T, v, c) return v("BaseMoveSpeed") + 0.0005 * T.bonusAd() end,
        },
        pct = { MoveSpeedBonus = true, MoveSpeed = true },
        snd = { cast = false, mis = false, hit = false },
        fire = function(T, ctx)
            local p, sp = T.state().p, ctx.sp
            US.enter(T, ctx, "E", false)
            p.eMs = { amt = T.calc(sp, "MoveSpeed", ctx.rank), left = T.frames(sp.dv.MoveSpeedDuration), total = T.frames(sp.dv.MoveSpeedDuration) }
            p.eAw = false
            T.play("sfx_Udyr_UdyrEActivation_OnBuffActivate", 0.8)
            T.vfx("Udyr_PrimalCharge", { model = true, track = sp.dv.MoveSpeedDuration })
        end,
        recast = function(T, rc, player, aim)
            local p = T.state().p
            if p.awCd > 0 or T.locked() then return false end
            T.state().s.E.recast = nil
            local sp, r = D.E, T.rank("E")
            US.enter(T, { player = player, rank = r }, "E", true)
            p.eMs = { amt = T.calc(sp, "MoveSpeed", r), left = T.frames(sp.dv.MoveSpeedDuration), total = T.frames(sp.dv.MoveSpeedDuration) }
            p.eAw = true
            T.buff("UdyrE2", { ms = T.calc(sp, "MoveSpeedBonus", r), seconds = sp.dv.UnstoppableDuration })
            T.vfx("Udyr_PrimalCharge", { model = true, track = sp.dv.MoveSpeedDuration })
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Wingborne Storm: a 370 storm around him for 4 s, StormDamage magic a second (every 0.5 s) and SlowPotency slow;
    -- the next two attacks pulse PulseDamage magic through it. Awakened: the storm follows the enemy he last attacked,
    -- adds PercentHPBlast of max health over the duration (MonsterCap a tick on non-champions) and EmpoweredSlow.
    R = {
        name = "Wingborne Storm", spell = "UdyrR",
        kind = "self",
        cd = 6, cost = 40, cast = 0.1, anim = "spell4", range = 370, radius = 370,
        dv = { BuffDuration = 4, SlowPotency = { 0.12, 0.15, 0.18, 0.21, 0.24, 0.27, 0.3 }, SlowDuration = 2, StormBaseDamage = { 4, 20, 36, 52, 68, 84, 100 }, StormAPRatio = 0.00035, TickSeconds = 0.5 },
        calc = {
            PercentHPBlast = function(T, v, c) return T.byLevel(0.08, 0.14) + v("StormAPRatio") * T.ap() end,
            StormDamage = function(T, v, c) return v("StormBaseDamage") + 0.35 * T.ap() end,
            EmpoweredSlow = function(T, v, c) return 0.05 end,
            PulseDamage = function(T, v, c) return T.byLevel(10, 40) + 0.35 * T.ap() end,
            MonsterCap = function(T, v, c) return T.byLevel(10, 50) end,
        },
        pct = { PercentHPBlast = true, EmpoweredSlow = true },
        snd = { cast = false, mis = false, hit = false },
        fire = function(T, ctx)
            local p = T.state().p
            US.enter(T, ctx, "R", false)
            US.storm(ctx.player, ctx.rank, false)
            T.play("sfx_Udyr_UdyrR_storm_buffactivate", 0.8)
        end,
        recast = function(T, rc, player, aim)
            local p = T.state().p
            if p.awCd > 0 or T.locked() then return false end
            T.state().s.R.recast = nil
            local r = T.rank("R")
            US.enter(T, { player = player, rank = r }, "R", true)
            US.storm(player, r, true)
            T.play("sfx_Udyr_UdyrR_storm_buffactivate_awakened", 0.8)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K)
            K.p = { awCd = 0, awTotal = 1, bolts = {}, eIcd = {}, qLeft = 0 }
            K.p.awInit = true
        end,
        asBonus = function(T)
            local p = T.state().p
            local as = 0
            if p.monk and p.monk.n > 0 and p.monk.left > 0 then as = as + T.calc(D.passive, "AttackSpeed", 1) end
            if p.qLeft > 0 and p.qRank then
                as = as + T.calc(D.Q, p.qAw and "EmpoweredTotalAS" or "AttackSpeedBase", p.qRank)
            end
            return as
        end,
        speedMult = function(T)
            local m = T.state().p.eMs
            if m and m.left > 0 then return 1 + m.amt * m.left / m.total end
            return 1
        end,
        range = function(T, player, r)
            local p = T.state().p
            if p.stance == "Q" and p.empow and p.empow.n > 0 then return r + D.Q.dv.AttackRange end
            return r
        end,
        locomotion = function(T, moving)
            local a = US.ANIM[T.state().p.stance or ""]
            if a then return moving and a.run or a.idle, a.runSpeed end
        end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            local k = p.stance
            local a = US.ANIM[k or ""]
            if not a then return nil end
            local i = (n % 2) + 1
            local emp = p.empow and p.empow.n > 0 and p.empow.key == k
            if k == "E" and p.pounced then return "spell3_enhanced_attack", "sfx_Udyr_UdyrEAttack" end
            if k == "W" and emp then return a.emp[i], "sfx_Udyr_UdyrWAttack" .. i end
            if k == "Q" and emp then return a.atk[i], "sfx_Udyr_UdyrQAttack" .. i end
            if k == "R" and emp then return a.atk[i], "sfx_Udyr_UdyrRAttack" .. i end
            return a.atk[i], i == 1 and "sfx_Udyr_UdyrBasicAttack" or "sfx_Udyr_UdyrBasicAttack2"
        end,
        autoHitVfx = function(T, crit)
            local k = T.state().p.stance
            if k then return "Udyr_BA_Tar_" .. k end
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            if t.isGrid then return end
            local p = T.state().p
            p.lastTarget = t
            local champ = T.isChampion(t)
            -- Monk Training
            if p.monk and p.monk.n > 0 and p.monk.left > 0 then
                p.monk.n = p.monk.n - 1
                if p.awCd > T.frames(1) then p.awCd = math.max(T.frames(1), p.awCd - math.floor(p.awTotal * D.passive.dv.UltCDReduction)) end
            end
            local k = p.stance
            if k == "Q" and p.qLeft > 0 then T.damage(player, t, T.calc(D.Q, "OnHitDamage", p.qRank), "physical") end
            if k == "E" and p.pounced then
                p.pounced = nil
                p.eIcd[GetPtrHash(t)] = T.frame() + T.frames(T.val(D.E.dv.ICD, T.rank("E")))
                T.stun(t, D.E.dv.StunDuration)
                T.vfx("Udyr_BA_tar_03", { follow = t, height = T.midHeight(t) })
                T.vfx("Udyr_E_Timer", { follow = t, height = T.midHeight(t) + 40, track = T.val(D.E.dv.ICD, T.rank("E")) })
            end
            local em = p.empow
            if not (em and em.n > 0 and em.key == k) then return end
            em.n = em.n - 1
            if k == "Q" then
                local r = T.rank("Q")
                local frac = T.calc(D.Q, em.aw and "Q2TotalOnHitHPDamage" or "MaxHPOnHit1", r)
                T.maxHpDamage(player, t, frac, "physical", not champ and T.calc(D.Q, "MonsterCap", r) or nil)
                T.vfx(em.n == 1 and "Udyr_Q_Tar_L" or "Udyr_Q_Tar_R", { follow = t, height = T.midHeight(t) })
                if em.aw then US.lightning(player, t, r) end
            elseif k == "W" then
                local r = T.rank("W")
                local mult = em.aw and D.W.dv.HealAttackMult or 1
                T.heal(player, (dealt or 0) * T.val(D.W.dv.LifeSteal, r) * mult + T.calc(D.W, em.aw and "LifeOnHitAwakened" or "LifeOnHit", r))
                T.vfx(em.n == 1 and "Udyr_W_Tar_L" or "Udyr_W_Tar_R", { follow = t, height = T.midHeight(t) })
            elseif k == "R" then
                local r = T.rank("R")
                local s = p.storm
                local at = s and s.pos or player.Position
                for _, e in ipairs(T.enemiesNear(at, T.lu(D.R.radius))) do
                    T.damage(player, e, T.calc(D.R, "PulseDamage", r), "magic")
                    T.vfx(em.n == 1 and "Udyr_R_Tar_L" or "Udyr_R_Tar_R", { follow = e, height = T.midHeight(e) })
                end
                T.play("sfx_Udyr_UdyrR_empoweredbasic_buffactivate", 0.6)
            end
        end,
        tick = function(T, player)
            local p, K = T.state().p, T.state()
            if p.awInit and T.rank("Q") + T.rank("W") + T.rank("E") + T.rank("R") > 0 then   -- starts on full cooldown
                p.awInit = nil
                p.awCd, p.awTotal = US.awakenCd(), US.awakenCd()
            end
            if p.awCd > 0 then p.awCd = p.awCd - 1 end
            if p.monk then p.monk.left = p.monk.left - 1; if p.monk.left <= 0 or p.monk.n <= 0 then p.monk = nil; T.recache() end end
            if p.qLeft > 0 then p.qLeft = p.qLeft - 1; if p.qLeft == 0 then T.recache(); T.play("sfx_Udyr_UdyrQActivation_OnBuffDeactivate", 0.5) end end
            if p.eMs and p.eMs.left > 0 then
                p.eMs.left = p.eMs.left - 1
                if p.eMs.left % 5 == 0 then T.recache() end
                if p.eMs.left == 0 then T.play("sfx_Udyr_UdyrEActivation_OnBuffDeactivate", 0.5) end
            end
            if p.wHeal and p.wHeal.left > 0 then
                p.wHeal.t = p.wHeal.t - 1
                if p.wHeal.t <= 0 then
                    p.wHeal.t = T.frames(0.25)
                    p.wHeal.left = p.wHeal.left - 1
                    T.heal(player, p.wHeal.per)
                end
            end
            -- Blazing Stampede's pounce: the attack target within reach and off its stun cooldown
            if p.stance == "E" and not p.pounced and not T.dashing() and not T.locked() then
                local t = T.S.attackTarget
                if t and T.validTarget(t) and not t.isGrid and (p.eIcd[GetPtrHash(t)] or 0) <= T.frame() then
                    local d = player.Position:Distance(t.Position)
                    local reach = D.E.dv.PounceRange + (p.eAw and D.E.dv.EmpoweredBonusRange or 0)
                    if d <= T.lu(reach) then
                        p.pounced = true
                        if d > T.lu(D.base.range) + t.Size + player.Size then
                            T.dash({ player = player, dir = (t.Position - player.Position):Normalized() }, t.Position, D.E.dv.PounceSpeed,
                                { target = t, onEnd = function() T.S.attackCooldown = 0 end })
                        end
                    end
                end
            end
            -- Q's lightning
            for i = #p.bolts, 1, -1 do
                local b = p.bolts[i]
                b.t = b.t - 1
                if b.t <= 0 then
                    b.t = T.frames(1 / 6)
                    b.n = b.n - 1
                    US.bolt(player, b)
                    if b.n <= 0 then table.remove(p.bolts, i) end
                end
            end
            -- the storm
            local s = p.storm
            if s then
                s.left = s.left - 1
                local f = s.aw and p.lastTarget and T.validTarget(p.lastTarget) and p.lastTarget or player
                s.pos = f.Position
                if s.fxOn ~= f then T.vfxStop(s.fx); s.fx = T.vfx("Udyr_R_AOE_EnemyVer_Overlay", { follow = f, track = s.left / T.FPS })
                    T.vfxStop(s.area); s.area = T.vfx("Udyr_R_AOE", { follow = f, track = s.left / T.FPS }); s.fxOn = f end
                s.t = s.t - 1
                if s.t <= 0 then
                    s.t = T.frames(D.R.dv.TickSeconds)
                    local sp, r = D.R, s.rank
                    local slow = T.val(sp.dv.SlowPotency, r) + (s.aw and T.calc(sp, "EmpoweredSlow", r) or 0)
                    local ticks = sp.dv.BuffDuration / sp.dv.TickSeconds
                    for _, e in ipairs(T.enemiesNear(s.pos, T.lu(sp.radius))) do
                        T.damage(player, e, T.calc(sp, "StormDamage", r) * sp.dv.TickSeconds, "magic")
                        if s.aw then
                            T.maxHpDamage(player, e, T.calc(sp, "PercentHPBlast", r) / ticks, "magic", not T.isChampion(e) and T.calc(sp, "MonsterCap", r) or nil)
                        end
                        T.slow(e, slow, sp.dv.SlowDuration)
                        T.vfx("Udyr_R_Hit_Linger", { follow = e, height = T.midHeight(e) })
                    end
                    T.play("sfx_Udyr_UdyrR_storm_hit", 0.4)
                end
                if s.left <= 0 then T.vfxStop(s.fx); T.vfxStop(s.area); p.storm = nil end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.bolts, p.eIcd, p.pounced, p.lastTarget = {}, {}, nil, nil
            if p.storm then p.storm.fx, p.storm.area, p.storm.fxOn = nil, nil, nil end
            if p.stance then p.idleFx = T.vfx(US.IDLE[p.stance], { model = true, track = 600 }) end
        end,
    },
}) D = kit.def

function US.storm(player, rank, aw)
    local p = T.state().p
    if p.storm then T.vfxStop(p.storm.fx); T.vfxStop(p.storm.area) end
    p.storm = { left = T.frames(D.R.dv.BuffDuration), t = 0, rank = rank, aw = aw, pos = player.Position }
end
