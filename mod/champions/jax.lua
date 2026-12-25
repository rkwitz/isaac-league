-- Jax. Numbers from ../reference/league/jax (scripts/champ_info.py jax), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...
-- TODO calculation parts not translated: BuffCounterByCoefficientCalculationPart

local D

local JAX = {}
-- Counter Strike's strike: everything within 375 takes damage (+20% per dodge, up to 5) and a 1 s stun
function JAX.strike(player)
    local p = T.state().p
    local c = p.counter
    if not c then return end
    p.counter = nil
    T.state().s.E.recast = nil
    T.startCd("E")
    T.vfxStop(c.fx)
    local sp, r = D.E, c.ctx.rank
    local mult = 1 + sp.dv.PercentIncreasedPerDodge * math.min(sp.dv.MaxDodgesForDamageIncrease, c.dodges)
    c.ctx.hits = {}
    T.playAction("spell3_attack3", 1, nil, true)
    T.vfx("Jax_E_cas_ground", { model = true })
    T.play("sfx_Jax_JaxE_OnBuffDeactivate", 0.9)
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.radius))) do
        T.hit(c.ctx, e, mult, { dmg = { calc = "TotalDamage", type = "magic" } })
        if not e.isGrid then
            T.maxHpDamage(player, e, sp.dv.PercentHealthDamage / 100 * mult, "magic", T.calc(sp, "MonsterDamageCap", r))
            T.stun(e, sp.dv.StunDuration)
            T.vfx("Jax_E_tar", { follow = e, height = T.midHeight(e) })
        end
    end
    T.play("sfx_Jax_JaxE_hit", 0.9)
end

local kit = T.define("jax", {
    base = { hp = 650, hpLvl = 103, regen = 8.5, regenLvl = 0.55, ad = 68, adLvl = 4.25, armor = 36, armorLvl = 4.2, mr = 32, mrLvl = 2.05, ms = 350, range = 125, as = 0.638, asLvl = 0.034, windupOffset = -0.0919 },
    mana = { 339, 52, 1.64, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle1_v04", run = "jax_run2", death = "death1", runSpeed = 350,   -- Run_Base; its feet weren't measurable: base MS
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            attack_1 = 2.2, attack_1_fast = 2.2, attack_1_to_idle = 1.2, attack_1_to_run = 1.97,
            attack_2 = 2.2, attack_2_fast = 2.2, attack_2_to_idle = 1.2, attack_2_to_run = 1.97,
            attacktower = 2.43, attacktower2 = 2.43, channel = 0.8, channel_windup = 1.37,
            crit = 2.17, dance = 4.33, dance_in = 0.67, death1 = 5.03,
            fishing_cast = 1.2, fishing_catch = 3.03, fishing_idle = 4.03, idle1_v04 = 3.37,
            idlein = 8.3, jax_base_fishing_bobber_idle = 2, jax_base_fishing_line = 1.2, jax_base_fishing_line_idle = 4.03,
            jax_base_fishing_line_reel = 3.03, jax_run2 = 1.1, jax_run_homeguard = 0.9, joke = 5.37,
            knockup = 1.5, laugh = 4.8, recall = 8.7, respawn = 2.03,
            run_in = 2.13, spell1 = 0.93, spell1_to_idle = 1.2, spell1_to_run = 1.33,
            spell2_v03 = 0.9, spell3_attack1 = 2.37, spell3_attack2 = 2.37, spell3_attack3 = 2.37,
            spell3_b_idle = 1.63, spell3_b_run = 1.6, spell3_idle_cycle = 2.43, spell3_run_cycle = 2.43,
            spell3_run_intro = 0.43, spell4_attack_reverse = 2.2, spell4_attack_reverse_to_idle = 1.2, spell4_attack_reverse_to_run = 2.03,
            spell4_idle = 2.03, spell4_run = 0.97, spell4_test = 0.47, stunned = 1.53,
            taunt = 7.1,
        },
        impact = { attack_1 = 10.5, attack_2 = 10.5, spell2_v03 = 10.5, spell4_attack_reverse = 11.75, crit = 11.64 },   -- castFrame
    },
    attack = {
        -- Attack1/Attack2 are attack_1/attack_2 (hashed names); the tower clips are for turrets
        anims = { "attack_1", "attack_2" }, crit = "crit",
        snd = { "sfx_Jax_JaxBasicAttack", "sfx_Jax_JaxBasicAttack2" },
        hit = "Jax_BA_tar", critHit = "Jax_BA_crit",
    },
    greet = "vo_Jax_FirstEncounter3DGeneral",
    killVo = "vo_Jax_Kill3DGeneral",
    -- Relentless Assault: each attack a stack (2.5 s, refreshed; max 8) of AttackSpeedPerStack; when they run out they
    -- fall off one every 0.35 s
    passive = {
        name = "Relentless Assault",
        dv = { BuffDuration = 2.5, MaxStacks = 8, FallOffRate = 0.35, BelvethVsJaxQuestRewardStacks = 5 },
        calc = {
            AttackSpeedPerStack = function(T, v, c) return T.breakpoints(0.05, 0, { { 4, 0, 0.015 }, { 7, 0, 0.015 }, { 10, 0, 0.015 }, { 13, 0, 0.015 }, { 16, 0, 0.015 }, { 19, 0, 0.015 } }) end,
            MaxBonusAttackSpeed = function(T, v, c) return (c("AttackSpeedPerStack")) * (v("MaxStacks")) end,
        },
        pct = { AttackSpeedPerStack = true, MaxBonusAttackSpeed = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Leap Strike: leaps onto an enemy within 700, landing on the clip's impact frame (20.85 of 30 fps), for damage;
    -- Empower's charge goes into it
    Q = {
        name = "Leap Strike", spell = "JaxQ",
        kind = "target",
        cd = { 8, 8, 7.5, 7, 6.5, 6, 5.5 }, cost = 65, anim = "spell1", range = 700,
        vfx = { cast = "Jax_Q_cas" },
        dv = { Damage = { 25, 65, 105, 145, 185, 225, 265 }, LeapTime = 0.695 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + 1 * T.bonusAd() end,
        },
        snd = { cast = "sfx_Jax_JaxQ_cast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, t = ctx.sp, ctx.target
            local dist = ctx.player.Position:Distance(t.Position) / T.lu(1)
            T.vfx("Jax_Q_Avatar", { model = true, track = sp.dv.LeapTime })
            T.dash(ctx, t.Position, math.max(600, dist / sp.dv.LeapTime), { target = t, onEnd = function(T, c, pos)
                if not T.validTarget(t) then return end
                c.hits = {}
                T.hit(c, t, 1, { dmg = { calc = "TotalDamage", type = "physical" } })
                T.vfx("Jax_Q_tar", { follow = t, height = T.midHeight(t) })
                T.play("sfx_Jax_JaxQ_hit", 0.9)
                local K = T.state()
                if K.empower and K.empower.ctx.key == "W" then
                    local em = K.empower
                    K.empower = nil
                    T.damage(c.player, t, T.calc(D.W, "TotalDamage", em.ctx.rank), "magic")
                    T.vfx("Jax_W_tar", { follow = t, height = T.midHeight(t) })
                    T.play("sfx_Jax_JaxW_hit", 0.9)
                    T.vfxStop(K.p.wFx); K.p.wFx = nil
                end
                T.S.attackTarget = t
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Empower: resets his attack; the next attack (50 more range) or Leap Strike within 10 s adds TotalDamage magic
    W = {
        name = "Empower", spell = "JaxW",
        kind = "self",
        cd = { 8, 7, 6, 5, 4, 3, 3 }, cost = 30,
        dv = { Damage = { 15, 50, 85, 120, 155, 190, 225 }, StructureMod = 0.5, Window = 10 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + 0.6 * T.ap() end,
        },
        snd = { cast = "sfx_Jax_JaxW_OnCast", mis = false, hit = false },
        empower = {
            seconds = 10, range = 50, anim = "spell2_v03", snd = "sfx_Jax_JaxWAttack",
            dmg = { calc = "TotalDamage", type = "magic" },
            onHit = function(T, ctx, e)
                T.vfx("Jax_W_tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Jax_JaxW_hit", 0.9)
                local p = T.state().p
                T.vfxStop(p.wFx); p.wFx = nil
            end,
        },
        fire = function(T, ctx)
            local p = T.state().p
            T.vfxStop(p.wFx)
            p.wFx = T.vfx("Jax_W_buf", { model = true, bone = "Weapon_Head_Stretch2", track = ctx.sp.dv.Window })
            T.play("sfx_Jax_JaxW_OnBuffActivate", 0.8)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Counter Strike: 2 s stance dodging every hit (Isaac's monsters only attack); recast after 1 s or at the end, he
    -- strikes everything within 375 for damage + 4% max health (+20% per dodge, up to 5) and a 1 s stun
    E = {
        name = "Counter Strike", spell = "JaxE",
        kind = "self", cdAfter = true,
        cd = { 17, 17, 15, 13, 11, 9, 9 }, cost = { 50, 60, 70, 80, 90, 100 }, radius = 375,
        vfx = { cast = "Jax_E_cas" },
        dv = { BaseDamage = { 10, 40, 70, 100, 130, 160, 190 }, StunDuration = 1, PercentIncreasedPerDodge = 0.2, MaxDodgesForDamageIncrease = 5, PercentHealthDamage = 4, DodgeDuration = 2, AoEDamageReduction = 25, APRatio = 0.7, RecastAfter = 1 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            MaxDamage = function(T, v, c) return (c("TotalDamage")) * (2) end,
            MaxPercentHealthDamage = function(T, v, c) return (v("PercentHealthDamage")) * (2) end,
            MonsterDamageCap = function(T, v, c) return T.byLevel(9000, 9000) end,
        },
        snd = { cast = "sfx_Jax_JaxE_OnBuffActivate", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            local secs = sp.dv.DodgeDuration
            p.counter = { ctx = ctx, left = T.frames(secs), age = 0, dodges = 0,
                          fx = T.vfx("Jax_E_buf", { model = true, track = secs + 0.1 }) }
            T.state().s.E.recast = { left = T.frames(secs) + 2 }
        end,
        recast = function(T, rc, player)
            local c = T.state().p.counter
            if not c or c.age < T.frames(D.E.dv.RecastAfter) then return false end
            JAX.strike(player)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Grandmaster-at-Arms: passive, every third attack within 2.5 s adds OnHitDamage magic (every second while the
    -- active lasts); active slams 375 around him, and if it hits a champion he gains armor and MR for 8 s
    R = {
        name = "Grandmaster-at-Arms", spell = "JaxR",
        kind = "self",
        cd = { 110, 110, 100, 90, 8, 7, 7 }, cost = 100, cast = 0.25, castMove = 0, anim = "spell4_test", radius = 375,
        vfx = { cast = "Jax_R_cas" },
        dv = { Duration = 8, PassiveBaseDamage = { 20, 75, 130, 185, 240, 295, 350 }, PassiveFallOffTime = 2.5, BaseResists = { 30, 45, 60, 75, 90, 105, 120 }, ResistsPerExtraTarget = { 15, 20, 25, 30, 35, 40, 45 }, MRMult = 0.6, SwingDamageBase = { 25, 100, 175, 250, 325, 400, 475 }, AoESize = 375, StructureMod = 0.5 },
        calc = {
            OnHitDamage = function(T, v, c) return v("PassiveBaseDamage") + 0.6 * T.ap() end,
            BaseArmor = function(T, v, c) return v("BaseResists") + 0.4 * T.bonusAd() end,
            BonusArmor = function(T, v, c) return v("ResistsPerExtraTarget") + 0.1 * T.bonusAd() end,
            SwingDamageTotal = function(T, v, c) return v("SwingDamageBase") + 1 * T.ap() end,
            BaseMR = function(T, v, c) return (c("BaseArmor")) * (v("MRMult")) end,
            BonusMR = function(T, v, c) return (c("BonusArmor")) * (v("MRMult")) end,
        },
        snd = { cast = "sfx_Jax_JaxR_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            ctx.hits = {}
            local champs = 0
            T.vfx("Jax_R_AOE", { model = true })
            T.play("sfx_Jax_JaxR_hit_aoe", 0.9)
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.AoESize))) do
                T.hit(ctx, e, 1, { dmg = { calc = "SwingDamageTotal", type = "magic" } })
                if not e.isGrid then
                    T.vfx("Jax_R_AOE_tar", { follow = e, height = T.midHeight(e) })
                    if T.isChampion(e) then champs = champs + 1 end
                end
            end
            T.buff("Ract", { seconds = sp.dv.Duration })
            T.vfx("Jax_R_StaffGlow", { model = true, track = sp.dv.Duration })
            if champs > 0 then
                local extra = champs - 1
                T.buff("R", { armor = T.calc(sp, "BaseArmor", r) + extra * T.calc(sp, "BonusArmor", r),
                              mr = T.calc(sp, "BaseMR", r) + extra * T.calc(sp, "BonusMR", r), seconds = sp.dv.Duration })
                T.vfx("Jax_R_buf", { model = true, track = sp.dv.Duration })
                T.play("sfx_Jax_JaxR_buffactivate", 0.8)
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = 0, stackLeft = 0, fall = 0, rs = 0, rLeft = 0 } end,
        asBonus = function(T)
            local p = T.state().p
            return p.stacks * T.calc(D.passive, "AttackSpeedPerStack", 1)
        end,
        modelScale = function(T) if T.hasBuff("R") then return 1.1 end end,
        -- Counter Strike dodges every hit
        ignoreHit = function(T)
            local c = T.state().p.counter
            if not c then return false end
            c.dodges = c.dodges + 1
            T.vfx("Jax_E_tar_small", { model = true })
            return true
        end,
        attackAnim = function(T, n)
            local p = T.state().p
            if T.rank("R") > 0 and p.rs >= (T.hasBuff("Ract") and 1 or 2) and not (T.state().empower) then
                return "spell4_attack_reverse", "sfx_Jax_JaxRPassiveAttack"
            end
        end,
        locomotion = function(T, moving)
            if T.state().p.counter then
                return moving and "spell3_run_cycle" or "spell3_idle_cycle", 350
            end
        end,
        onAutoHit = function(T, player, t)
            local p, dv = T.state().p, D.passive.dv
            p.stacks = math.min(dv.MaxStacks, p.stacks + 1)
            p.stackLeft, p.fall = T.frames(dv.BuffDuration), 0
            local r = T.rank("R")
            if r > 0 then
                if p.rs >= (T.hasBuff("Ract") and 1 or 2) then
                    p.rs = 0
                    if not t.isGrid then
                        T.damage(player, t, T.calc(D.R, "OnHitDamage", r), "magic")
                        T.vfx("Jax_R_tar", { follow = t, height = T.midHeight(t) })
                    end
                    T.vfxStop(p.r3Fx); p.r3Fx = nil
                else
                    p.rs = p.rs + 1
                    if p.rs >= (T.hasBuff("Ract") and 1 or 2) then
                        T.vfxStop(p.r3Fx); p.r3Fx = T.vfx("Jax_R_3rd_Hit_Ready", { model = true, bone = "Weapon_Head_Stretch2", track = D.R.dv.PassiveFallOffTime })
                        T.play("sfx_Jax_JaxRPassiveAttack_buffactivate", 0.6)
                    end
                end
                p.rLeft = T.frames(D.R.dv.PassiveFallOffTime)
            end
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.stacks > 0 then
                if p.stackLeft > 0 then p.stackLeft = p.stackLeft - 1
                else
                    p.fall = p.fall + 1
                    if p.fall >= T.frames(D.passive.dv.FallOffRate) then p.fall = 0; p.stacks = p.stacks - 1 end
                end
            end
            if p.rLeft > 0 then
                p.rLeft = p.rLeft - 1
                if p.rLeft <= 0 then p.rs = 0; T.vfxStop(p.r3Fx); p.r3Fx = nil end
            end
            local c = p.counter
            if c then
                c.age = c.age + 1
                if c.age >= c.left then JAX.strike(player) end
            end
            if p.wFx and not T.state().empower then T.vfxStop(p.wFx); p.wFx = nil end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.wFx, p.r3Fx = nil, nil
            if p.counter then T.vfxStop(p.counter.fx); p.counter = nil; T.state().s.E.recast = nil; T.startCd("E") end
        end,
    },
})
D = kit.def
