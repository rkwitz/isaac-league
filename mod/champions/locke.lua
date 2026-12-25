-- Locke. Numbers from ../reference/league/locke (scripts/champ_info.py locke), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local LO = {}
LO.Q_SPEED, LO.Q_WIDTH = 1650, 60    -- LockeQMissile
LO.Q_GAP = 0.5                       -- wiki: 0.5 s between nails
LO.W_RECAST = 0.5                    -- wiki
LO.E_DASH_SPEED = 1500               -- the empowered attack's dash (a guess: the bins give no speed)
LO.E_PAST = 125                      -- wiki: it stops 125 past the target
LO.R_TRAVEL, LO.R_LAND = 0.5, 0.25   -- LockeR missile mTravelTime; wiki landing delay
LO.R_NAIL_SPEED = 1700               -- LockeRNailMissile
LO.R_LINGER = 10                     -- wiki: the totem lies there 10 s (or the rest of the cooldown)
LO.R_PICKUP = 80                     -- walk over it to pick it up

function LO.p(T) return T.state().p end

-- Soul Nails: stacks on an enemy (4 s, up to 3); the next attack or Ashen Pursuit hit consumes them for NailDamage
-- a stack, +20% with two and +40% with three
function LO.nail(T, e)
    local p, sp = LO.p(T), D.Q
    local h = GetPtrHash(e)
    local s = p.nails[h]
    if not s or T.frame() >= s.till then s = { e = e, n = 0 }; p.nails[h] = s end
    s.n = math.min(sp.dv.MaxStacks, s.n + 1)
    s.till = T.frame() + T.frames(sp.dv.NailDuration)
    T.vfxStop(s.fx)
    s.fx = T.vfx("Locke_Q_NailStack_" .. s.n, { follow = e, height = T.midHeight(e), track = sp.dv.NailDuration })
    T.play("sfx_Locke_LockeQ_hit_stack" .. s.n, 0.6)
    local slow = { { sp.dv.SlowAmount1, sp.dv.SlowDuration1 }, { sp.dv.SlowAmount2, sp.dv.SlowDuration2 }, { sp.dv.SlowAmount3, sp.dv.SlowDuration3 } }
    T.slow(e, slow[s.n][1], slow[s.n][2])
end
function LO.consume(T, player, e)
    local p, sp = LO.p(T), D.Q
    local h = GetPtrHash(e)
    local s = p.nails[h]
    if not s or T.frame() >= s.till then return end
    p.nails[h] = nil
    T.vfxStop(s.fx)
    if s.n >= 3 then T.vfx("Locke_Q_NailStack_3_child_End", { follow = e, height = T.midHeight(e) }) end
    local mult = s.n == 3 and (1 + sp.dv.ThreeMarkBonusPercent / 100) or (s.n == 2 and (1 + sp.dv.TwoMarkBonusPercent / 100) or 1)
    local r = math.max(1, T.rank("Q"))
    T.damage(player, e, T.calc(sp, "NailDamage", r) * s.n * mult, "magic")
    T.play(s.n == 3 and "sfx_Locke_LockeQ_detonate_large" or (s.n == 2 and "sfx_Locke_LockeQ_detonate_medium" or "sfx_Locke_LockeQ_detonate_small"), 0.8)
end

-- Ritual Nails: three nails in 4 s (the first one pays); each to 950 at 1650 into the first enemy: MissileDamage and
-- a nail. When the window closes, every nail left unthrown gives back AmmoCooldownReset of the cooldown and mana.
function LO.throw(T, player, rank, dir)
    local p, sp = LO.p(T), D.Q
    p.qAmmo = p.qAmmo - 1
    p.qGap = T.frames(LO.Q_GAP)
    p.qSide = not p.qSide
    T.playAction(p.qSide and "spell1_l" or "spell1_r", 1, dir, true)
    T.vfx("Locke_Q_Cas_R", { model = true, dir = dir })
    T.play("sfx_Locke_LockeQMissile_OnMissileLaunch", 0.8)
    local ctx = { key = "Q", sp = sp, rank = rank, player = player, dir = dir, hits = {} }
    local m = T.launch(ctx, { dir = dir, range = sp.range, speed = LO.Q_SPEED, width = LO.Q_WIDTH, height = 60, vfx = "Locke_Q_Mis",
        onArrive = function(T, c, e)
            T.play("sfx_Locke_LockeQMissile_hit", 0.8)
            T.hit(c, e, 1, { dmg = { calc = "MissileDamage", type = "magic" }, vfx = { hit = "Locke_Q_Mis_Tar" } })
            if T.validTarget(e) then LO.nail(T, e) end
        end })
    m.onEnd = function(T, c, pos)
        T.vfx("Locke_Q_Missed_Ground", { pos = pos })
        T.play("sfx_Locke_LockeQ_groundhit", 0.5)
    end
    if p.qAmmo <= 0 then LO.qClose(T) end
end
function LO.qClose(T)
    local p, sp = LO.p(T), D.Q
    if not p.qWin then return end
    local unused = math.max(0, p.qAmmo)
    p.qWin, p.qAmmo = nil, 0
    T.vfxStop(p.qReady); p.qReady = nil
    local s = T.state().s.Q
    s.recast = nil
    T.startCd("Q")
    if unused > 0 then
        local back = T.calc(sp, "AmmoCooldownReset", 1) * unused
        s.cd = math.floor(s.cd * (1 - back))
        T.restoreMana(sp.cost * back)
    end
end

-- Soul Ignition: 5 s of AttackSpeed and MoveSpeed (decaying to 20% after 1 s), ghosted, burning 2% of his current
-- health a second; ending (recast or time) heals what he took (up to DamageRestoreAmount, plus what he burned)
-- and AdditionalHeal by how hurt he is (full at MaxHealingThreshold health or less) and how long it ran
function LO.wEnd(T)
    local p, sp = LO.p(T), D.W
    local w = p.w
    if not w then return end
    p.w = nil
    T.endBuff("ignite")
    T.vfxStop(w.fx)
    T.vfx("Locke_W_End", { model = true })
    T.play("sfx_Locke_LockeW_OnBuffDeactivate", 0.8)
    T.vo("vo_Locke_Spell3DWEnd", 0.3)
    T.state().s.W.recast = nil
    local maxHp = T.maxHp()
    local thr = T.calc(sp, "MaxHealingThreshold", w.rank)
    local hurt = math.max(0, math.min(1, (maxHp - T.H.hp) / math.max(1, maxHp - thr)))
    local time = math.min(1, w.age / T.frames(T.calc(sp, "Duration", w.rank)))
    local heal = math.min(w.taken, T.calc(sp, "DamageRestoreAmount", w.rank)) + w.burned + T.calc(sp, "AdditionalHeal", w.rank) * hurt * time
    T.heal(T.player(), heal)
    T.startCd("W")
end
function LO.wTick(T, player)
    local p, sp = LO.p(T), D.W
    local w = p.w
    if not w then return end
    w.age = w.age + 1
    local dur = T.frames(T.calc(sp, "Duration", w.rank))
    if w.age >= dur then LO.wEnd(T); return end
    -- the move speed: full for TimeMaxPower, then down to MinMoveSpeed over DecayTime
    local full = T.calc(sp, "MoveSpeed", w.rank)
    local t = (w.age - T.frames(sp.dv.TimeMaxPower)) / T.frames(sp.dv.DecayTime)
    local ms = t <= 0 and full or (full + (sp.dv.MinMoveSpeed - full) * math.min(1, t))
    local b = T.state().buffs and T.state().buffs.ignite
    if b then b.ms = ms; if w.age % 6 == 0 then T.recache() end end
    if w.age % 15 == 0 then
        local burn = T.H.hp * sp.dv.HealthCost * 0.5
        if T.H.hp - burn > 1 then T.H.hp = T.H.hp - burn; w.burned = w.burned + burn end
    end
end

-- Ashen Pursuit's empowered attack: he dashes to his target (stopping 125 past at most), DashDamage to everyone
-- in his path, each hit consuming Soul Nails
function LO.pursuit(T, player, t)
    local p, sp = LO.p(T), D.E
    p.eReady = 0
    T.vfxStop(p.eFx); p.eFx = nil
    local d = t.Position - player.Position
    local len = d:Length()
    local dir = len > 0.01 and d * (1 / len) or Vector(1, 0)
    local ctx = { key = "E", sp = sp, rank = math.max(1, T.rank("E")), player = player, dir = dir, hits = {} }
    local spec = { dmg = { calc = "DashDamage", type = "magic" }, vfx = { hit = "Locke_E_Tar_child" },
        onHit = function(T, c, e)
            T.play("sfx_Locke_LockeEAttackReady_dash_hit", 0.7)
            LO.consume(T, player, e)
        end }
    T.vfx("Locke_E_Dash_Trail", { model = true, dir = dir })
    T.play("sfx_Locke_LockeEAttackReady_dash_cast", 0.8)
    local gap = len - player.Size - (t.Size or 10)
    if gap < 5 then T.hit(ctx, t, 1, spec); return end   -- already on them
    local to = T.room():GetClampedPosition(player.Position + dir * gap, 10)
    T.dash(ctx, to, LO.E_DASH_SPEED, { hitPath = true, width = 60, target = t, spec = spec })
end

-- Purgatory: the totem lands after 0.75 s at a point within 1000 and nails everyone within 400: Damage, slowed 99%
-- decaying over 2 s, marked 5 s; a marked champion (a boss or champion monster) under ExecutionThreshold (+0.5% a
-- seal) is executed, refreshing the marks. With a soul sealed the totem drops, and picking it up takes 20% off the
-- cooldown per soul and adds a seal for good.
function LO.totemLand(T, player, tt)
    local p, sp = LO.p(T), D.R
    T.play("sfx_Locke_LockeR_OnHitLocation", 0.9)
    T.vfx("Locke_R_AoE_Mis_Tar", { pos = tt.pos })
    for _, e in ipairs(T.enemiesNear(tt.pos, T.lu(sp.dv.Radius))) do
        if not e.isGrid and T.validTarget(e) then
            T.play("sfx_Locke_LockeRNailMissile_OnMissileLaunch", 0.4)
            T.launch(tt.ctx, { from = tt.pos, target = e, speed = LO.R_NAIL_SPEED, height = 60, vfx = "Locke_Q_Mis",
                onArrive = function(T, c, t)
                    T.play("sfx_Locke_LockeRNailMissile_hit", 0.6)
                    c.hits[GetPtrHash(t)] = nil
                    T.hit(c, t, 1, { dmg = { calc = "Damage", type = "magic" }, vfx = { hit = "Locke_Q_Mis_Tar" } })
                    if T.validTarget(t) then
                        T.slow(t, 0.5, sp.dv.SlowDuration)   -- 99% decaying over 2 s: about half on average
                        tt.marks[GetPtrHash(t)] = { e = t, left = T.frames(sp.dv.Duration),
                            fx = T.vfx("Locke_Z_Slow_GroundTrail", { follow = t, track = sp.dv.Duration }) }
                    end
                end })
        end
    end
end
function LO.totemTick(T, player)
    local p, sp = LO.p(T), D.R
    local tt = p.totem
    if not tt then return end
    tt.age = tt.age + 1
    if tt.age == T.frames(LO.R_TRAVEL + LO.R_LAND) then LO.totemLand(T, player, tt) end
    if tt.age < T.frames(LO.R_TRAVEL + LO.R_LAND) then return end
    if tt.down then   -- lying there to be picked up
        tt.down = tt.down - 1
        if player.Position:Distance(tt.pos) <= LO.R_PICKUP then
            p.totem = nil
            T.vfxStop(tt.fx)
            T.vfx("Locke_R_Pickup_Tar", { model = true })
            T.play("sfx_Locke_LockeRPickUp_collect", 0.9)
            T.vo("vo_Locke_Spell3DRPickup", 0.5)
            p.seals = p.seals + tt.sealed
            local s = T.state().s.R
            s.cd = math.max(0, s.cd - math.floor(T.frames(T.val(sp.cd, tt.ctx.rank)) * sp.dv.CooldownReduction / 100 * tt.sealed))
        elseif tt.down <= 0 then
            p.totem = nil
            T.vfxStop(tt.fx)
        end
        return
    end
    local thr = T.val(sp.dv.ExecutionThreshold, tt.ctx.rank) + sp.dv.ExecuteThresholdPerStack * p.seals
    local any = false
    for h, m in pairs(tt.marks) do
        m.left = m.left - 1
        local e = m.e
        if m.left <= 0 or not e:Exists() or e:IsDead() then
            T.vfxStop(m.fx)
            tt.marks[h] = nil
        else
            any = true
            if T.isChampion(e) and e.HitPoints <= e.MaxHitPoints * thr then
                T.vfxStop(m.fx)
                tt.marks[h] = nil
                T.vfx("Locke_R_Execute_Tar", { pos = e.Position })
                T.play("sfx_Locke_LockeRExecuteTracker_execute_hit_target", 1)
                T.vo("vo_Locke_LockeRExecuteVO_cast3D", 0.6)
                e:Kill()
                tt.sealed = tt.sealed + 1
                for _, o in pairs(tt.marks) do o.left = T.frames(sp.dv.Duration) end
            end
        end
    end
    if any or tt.age < T.frames(LO.R_TRAVEL + LO.R_LAND + 0.6) then return end   -- nails still flying
    if tt.sealed > 0 then
        tt.down = T.frames(math.max(LO.R_LINGER, T.state().s.R.cd / 30))
        T.vfxStop(tt.fx)
        tt.fx = T.vfx("Locke_R_Pickup_Filled", { pos = tt.pos, track = tt.down / 30 })
        T.play("sfx_Locke_LockeRPickUp_buffactivate", 0.7)
    else
        p.totem = nil
        T.vfxStop(tt.fx)
    end
end

local kit = T.define("locke", {
    base = { hp = 620, hpLvl = 109, regen = 9, regenLvl = 0.9, ad = 58, adLvl = 3, armor = 32, armorLvl = 4.2, mr = 32, mrLvl = 2.05, ms = 340, range = 125, as = 0.688, asLvl = 0.033, windupOffset = 0 },
    mana = { 280, 60, 1.4, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle_base", run = "run_variation", death = "death", runSpeed = 314,   -- the run clip's own speed (feet) x skin scale
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            attack1_to_idle = 2.63, attack2_to_idle = 2.67, attack_01_r = 0.37, attack_01_r_to_run = 1.9,
            attack_02_l = 0.37, attack_02_l_to_run = 1.9, attack_03_s = 3.03, attack_emp_to_run = 3.5,
            attack_empowered = 0.4, attack_empowered_pose01 = 0.07, attack_empowered_pose02 = 0.07, attack_empowered_pose03 = 0.07,
            attack_empowered_to_idle = 2.83, channel = 0.9, crit_to_run = 1.2, dance = 2.37,
            dance_loop = 8.17, death = 7.53, homeguard = 1.43, idle2 = 5.03,
            idle_base = 5.23, idlein = 3.97, joke_fail = 4.4, joke_intro = 10,
            knockup = 1.03, knockup_start = 0.23, laugh = 5.37, recall = 8.7,
            recall_winddown = 3.23, respawn = 3.2, run = 4.83, run_fast = 1.3,
            run_fast_variation = 2.43, run_variation = 4.83, runin = 1.7, spell1_l = 1.2,
            spell1_l_to_idle = 2.6, spell1_l_to_run = 1.23, spell1_r = 1.2, spell1_r_to_idle = 1.8,
            spell1_r_to_run = 1.87, spell2 = 0.57, spell2_end_move = 1.2, spell2_end_move_torun = 3.63,
            spell2_end_nomove = 1.23, spell2_end_nomove_toidle = 0.57, spell2_run = 1.3, spell2_to_idle = 4,
            spell3_blink = 1.03, spell3_blink_to_run = 1.87, spell3_cast = 0.7, spell3_dash = 0.6,
            spell3_idle = 1.93, spell3_idle_to_idlebase = 3.03, spell3_run1 = 1.3, spell3_run_to_idle = 1.03,
            spell4 = 0.37, spell4_pickup = 0.7, spell4_pickup_to_run = 1.23, spell4_to_idle = 2.27,
            spell4_to_run = 2.7, stun = 2.03, taunt_intro = 1.1, taunt_outro = 2.37,
            taunt_spam = 1.03,
        },
        impact = { attack_02_l = 8, attack_01_r = 8, attack_03_s = 8 },   -- castFrame
    },
    attack = {
        anims = { "attack_02_l", "attack_01_r" }, crit = "attack_03_s",
        snd = { "sfx_Locke_LockeBasicAttack", "sfx_Locke_LockeBasicAttack2" },
        hit = "Locke_BA_Tar_01", critHit = "Locke_BA_Tar_02",
    },
    greet = "vo_Locke_FirstEncounter3DGeneral",
    killVo = "vo_Locke_Kill3DGeneral",
    -- Silver Stake: his attacks deal MinOnHitDamage more magic damage, up to MaxOnHitDamage by missing health
    passive = {
        name = "Silver Stake",
        dv = { MinOnHitStartValue = 5, MinOnHitEndValue = 40, MaxOnHitStartValue = 10, MaxOnHitEndValue = 80 },
        calc = {
            MinOnHitDamage = function(T, v, c) return T.byLevel(v("MinOnHitStartValue"), v("MinOnHitEndValue")) + 0.1 * T.ap() end,
            MaxOnHitDamage = function(T, v, c) return T.byLevel(v("MaxOnHitStartValue"), v("MaxOnHitEndValue")) + 0.2 * T.ap() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ritual Nails: LO.throw (three nails in 4 s, recast for the next; the cooldown starts when the window closes)
    Q = {
        name = "Ritual Nails", spell = "LockeQ",
        kind = "custom", cdAfter = true,
        cd = { 10, 10, 9, 8, 7, 6, 6 }, cost = 70, cast = 0.25, castMove = 0, range = 950,
        snd = { cast = "sfx_Locke_LockeQMissile_OnCast", mis = false, hit = false },
        vo = "vo_Locke_LockeQ_cast3D", voChance = 0.3,
        dv = { BaseMissileDamage = { 32, 40, 48, 56, 64, 72, 80 }, Duration = 4, Ammo = 3, MaxStacks = 3, NailDuration = 4, SlowAmount1 = 0.25, SlowAmount2 = 0.25, SlowAmount3 = 0.6, SlowDuration1 = 1, SlowDuration2 = 1, SlowDuration3 = 2, MarkDamage = { 8, 15, 22, 29, 36, 43, 50 }, MarkRatio = { 0.225, 0.25, 0.275, 0.3, 0.325, 0.35, 0.375 }, TwoMarkBonusPercent = 20, ThreeMarkBonusPercent = 40, QMissileMinionMod = 1, QMarkMinionMod = 1 },
        calc = {
            MissileDamage = function(T, v, c) return v("BaseMissileDamage") + 0.2 * T.ap() end,
            NailDamage = function(T, v, c) return v("MarkRatio") * T.ap() + v("MarkDamage") end,
            AmmoCooldownReset = function(T, v, c) return T.byLevel(0.1, 0.4) end,
        },
        pct = { AmmoCooldownReset = true },
        dmg = { calc = "MissileDamage", type = "magic" },
        fire = function(T, ctx)
            local p, sp = LO.p(T), ctx.sp
            p.qWin, p.qAmmo = T.frames(sp.dv.Duration), sp.dv.Ammo
            T.vfxStop(p.qReady)
            p.qReady = T.vfx("Locke_Q_ready", { model = true, track = sp.dv.Duration })
            T.state().s.Q.recast = { left = T.frames(sp.dv.Duration), text = "Q" }
            LO.throw(T, ctx.player, ctx.rank, ctx.dir)
        end,
        recast = function(T, rc, player, aim)
            local p = LO.p(T)
            if not p.qWin or p.qGap > 0 or p.qAmmo <= 0 then return false end
            LO.throw(T, player, T.rank("Q"), T.dirTo(player.Position, aim))
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Soul Ignition: LO.wTick / LO.wEnd; recast after half a second ends it early
    W = {
        name = "Soul Ignition", spell = "LockeW",
        kind = "self", cdAfter = true,
        cd = { 20, 20, 18, 16, 14, 12, 12 }, cost = 50, cast = 0, anim = "spell2",
        snd = { cast = "sfx_Locke_LockeW_cast", mis = false, hit = false },
        vo = "vo_Locke_LockeW_cast3D", voChance = 0.4,
        dv = { BaseMoveSpeed = 0.4, BaseDuration = 5, Radius = 250, BaseDamageRestoreAmount = { 20, 40, 60, 80, 100, 120, 140 }, HealthCost = 0.02, DecayTime = 1, MinMoveSpeed = 0.2, TimeMaxPower = 1, HealCapAPRatio = 0.6, HealCapLevel1Value = 100, HealCapLevel18Value = 500 },
        calc = {
            MoveSpeed = function(T, v, c) return v("BaseMoveSpeed") + 0.0002 * T.ap() end,
            DamageRestoreAmount = function(T, v, c) return v("BaseDamageRestoreAmount") + 1 * T.ap() end,
            Duration = function(T, v, c) return v("BaseDuration") end,
            AttackSpeed = function(T, v, c) return T.byLevel(0.4, 0.7) end,
            MaxHealingThreshold = function(T, v, c) return T.byLevel(v("HealCapLevel1Value"), v("HealCapLevel18Value")) + v("HealCapAPRatio") * T.ap() end,
            AdditionalHeal = function(T, v, c) return T.byLevel(20, 200) + 0.2 * T.ap() end,
            DecayTimeHelper = function(T, v, c) return v("DecayTime") + v("TimeMaxPower") end,
        },
        pct = { MoveSpeed = true, AttackSpeed = true },
        fire = function(T, ctx)
            local p, sp, r = LO.p(T), ctx.sp, ctx.rank
            local sec = T.calc(sp, "Duration", r)
            p.w = { rank = r, age = 0, taken = 0, burned = 0, fx = T.vfx("Locke_W_Cas", { model = true, track = sec }) }
            T.play("sfx_Locke_LockeW_OnBuffActivate", 0.8)
            T.buff("ignite", { as = T.calc(sp, "AttackSpeed", r), ms = T.calc(sp, "MoveSpeed", r), seconds = sec + 0.1 })
            T.state().s.W.recast = { left = T.frames(sec), text = "W" }
        end,
        recast = function(T, rc)
            local w = LO.p(T).w
            if not w or w.age < T.frames(LO.W_RECAST) then return false end
            LO.wEnd(T)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ashen Pursuit: a blink to a point 150-425 away, OnHitDamage within 100 of where he lands; his next attack in
    -- 4 s reaches 275 farther and becomes LO.pursuit. A champion takedown resets the cooldown.
    E = {
        name = "Ashen Pursuit", spell = "LockeE",
        kind = "custom",
        cd = 10, cost = { 30, 40, 50, 60, 70, 80 }, cast = 0.175, anim = "spell3_blink", range = 425, minRange = 150,
        snd = { cast = "sfx_Locke_LockeE_cast_warning", mis = false, hit = false },
        vo = "vo_Locke_LockeE_cast3D", voChance = 0.3,
        dv = { BaseOnHitDamage = { 25, 40, 55, 70, 85, 100, 115 }, MinCastRange = 150, Radius = 100, BaseDashDamage = { 20, 40, 60, 80, 100, 120, 140 }, BonusRange = 275, E2AttackDelay = 0.1, APRatio = 0.4 },
        calc = {
            OnHitDamage = function(T, v, c) return v("BaseOnHitDamage") + 0.5 * T.ap() end,
            DashDamage = function(T, v, c) return v("BaseDashDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "OnHitDamage", type = "magic" },
        fire = function(T, ctx)
            local p, sp, player = LO.p(T), ctx.sp, ctx.player
            T.vfx("Locke_E_Blink_Start", { pos = player.Position })
            T.play("sfx_Locke_LockeE_cast_poof", 0.8)
            player.Position = T.room():FindFreeTilePosition(ctx.point, 0)
            T.stopMoving()
            T.vfx("Locke_E_Blink_End", { pos = player.Position })
            T.vfx("Locke_E_AoE", { pos = player.Position })
            T.play("sfx_Locke_LockeE_hitlocation", 0.8)
            ctx.hits = {}
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.Radius) + player.Size)) do
                if not e.isGrid then T.hit(ctx, e, 1, { dmg = { calc = "OnHitDamage", type = "magic" }, vfx = { hit = "Locke_E_Tar_child" } }) end
            end
            p.eReady = T.frames(4)
            T.vfxStop(p.eFx)
            p.eFx = T.vfx("Locke_E_Range_Indicator", { model = true, track = 4 })
            T.play("sfx_Locke_LockeEAttackReady_OnBuffActivate", 0.6)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Purgatory: LO.totemLand / LO.totemTick
    R = {
        name = "Purgatory", spell = "LockeR",
        kind = "custom",
        cd = { 120, 120, 100, 80, 80, 80, 80 }, cost = 100, cast = 0.25, anim = "spell4", range = 1000,
        snd = { cast = "sfx_Locke_LockeR_OnCast", mis = false, hit = false },
        vo = "vo_Locke_LockeR_cast3D", voChance = 0.6,
        dv = { BaseDamage = { 75, 150, 225, 300, 375, 450, 525 }, SlowDuration = 2, Radius = 400, SlowAmount = 0.99, ExecutionThreshold = { 0.09, 0.1, 0.11, 0.12, 0.13, 0.14, 0.15 }, Duration = 5, CooldownReduction = 20, AbilityHastePerStack = 6, Anim_BiteTime = 0.39, ExecuteThresholdPerStack = 0.005 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 0.6 * T.ap() end,
            ExecuteTooltipCalc = function(T, v, c) return v("ExecutionThreshold") + v("ExecuteThresholdPerStack") * T.state().p.seals end,
        },
        pct = { ExecuteTooltipCalc = true },
        dmg = { calc = "Damage", type = "magic" },
        fire = function(T, ctx)
            local p = LO.p(T)
            if p.totem then T.vfxStop(p.totem.fx) end
            local pos = ctx.point
            T.vfx("Locke_R_Cas", { model = true })
            T.play("sfx_Locke_LockeR_OnMissileLaunch", 0.8)
            T.vfx("Locke_R_Mis", { pos = pos, track = LO.R_TRAVEL })
            ctx.hits = {}
            p.totem = { pos = pos, ctx = ctx, age = 0, marks = {}, sealed = 0,
                        fx = T.vfx("Locke_R_Tell", { pos = pos, track = 8 }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "seals" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { nails = {}, qAmmo = 0, qGap = 0, eReady = 0, seals = 0 } end,
        tick = function(T, player)
            local p = LO.p(T)
            if p.qGap > 0 then p.qGap = p.qGap - 1 end
            if p.qWin then
                p.qWin = p.qWin - 1
                if p.qWin <= 0 then LO.qClose(T) end
            end
            for h, s in pairs(p.nails) do
                if T.frame() >= s.till or not s.e:Exists() then T.vfxStop(s.fx); p.nails[h] = nil end
            end
            if p.eReady > 0 then
                p.eReady = p.eReady - 1
                if p.eReady == 0 then
                    T.vfxStop(p.eFx); p.eFx = nil
                    T.play("sfx_Locke_LockeEAttackReady_OnBuffDeactivate", 0.5)
                end
            end
            LO.wTick(T, player)
            LO.totemTick(T, player)
        end,
        range = function(T, player, r) if LO.p(T).eReady > 0 then return r + D.E.dv.BonusRange end end,
        attackAnim = function(T, n, player, t)
            if LO.p(T).eReady > 0 then return "attack_empowered", "sfx_Locke_LockeConsumeAttack" end
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid then return end
            local pd = D.passive
            local lo, hi = T.calc(pd, "MinOnHitDamage", 1), T.calc(pd, "MaxOnHitDamage", 1)
            local missing = 1 - t.HitPoints / math.max(1, t.MaxHitPoints)
            T.damage(player, t, lo + (hi - lo) * missing, "magic")
            LO.consume(T, player, t)
            if LO.p(T).eReady > 0 then LO.pursuit(T, player, t) end
        end,
        onDamage = function(T, player, dmg) local w = LO.p(T).w; if w then w.taken = w.taken + dmg end end,
        onKill = function(T, player, npc)
            if T.isChampion(npc) then T.state().s.E.cd = 0 end
            LO.p(T).nails[GetPtrHash(npc)] = nil
        end,
        ghost = function(T) local K = T.state(); return K ~= nil and K.p.w ~= nil end,
        newRoom = function(T)
            local p = LO.p(T)
            p.nails = {}
            if p.totem then T.vfxStop(p.totem.fx); p.totem = nil end
            LO.qClose(T)
        end,
    },
}) D = kit.def
