-- Pantheon. Numbers from ../reference/league/pantheon (scripts/champ_info.py pantheon), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

-- Mortal Will: each landed attack or ability cast adds a stack (5 most; he starts full); at 5 the next Comet Spear,
-- Shield Vault or Aegis Assault is empowered and takes them. Grand Starfall fills them when he lands.
local PT = {}
function PT.add(n)
    local p = T.state().p
    if p.mw >= 5 then return end
    p.mw = math.min(5, p.mw + n)
    if p.mw >= 5 then PT.readyFx() end
end
function PT.readyFx()
    local p = T.state().p
    T.vfxStop(p.mwFx); T.vfxStop(p.mwFx2)
    p.mwFx = T.vfx("Pantheon_P_enraged", { model = true, track = 600 })
    p.mwFx2 = T.vfx("Pantheon_P_enraged_spear", { model = true, track = 600 })
    T.play("sfx_Pantheon_PantheonPassiveReady_OnBuffActivate", 0.7)
end
function PT.consume()
    local p = T.state().p
    p.mw = 0
    T.vfxStop(p.mwFx); T.vfxStop(p.mwFx2); p.mwFx, p.mwFx2 = nil, nil
end
-- Comet Spear on one enemy: execute below CritHealthThreshold, Mortal Will bonus, MonsterDamageMod off champions
function PT.qDamage(player, e, hurl, emp, mult)
    local sp, r = D.Q, math.max(1, T.rank("Q"))
    local hp, max = T.leagueHp(e)
    local exec = max > 0 and hp / max < sp.dv.CritHealthThreshold
    local dmg
    if exec then dmg = T.calc(sp, "ExecuteDamageCalcModified", r) + (hurl and 1.0 * T.ap() or 0)
    else dmg = T.calc(sp, hurl and "HoldDamageCalc" or "TapDamageCalc", r) end
    if emp then dmg = dmg + T.calc(sp, "EmpoweredDamageCalc", r) end
    if not T.isChampion(e) then dmg = dmg * sp.dv.MonsterDamageMod end
    T.damage(player, e, dmg * (mult or 1), "physical")
end
function PT.qRelease(player)
    local p = T.state().p
    local q = p.qHold
    if not q then return end
    p.qHold = nil
    T.vfxStop(q.fx)
    q.emp = p.mw >= 5   -- Mortal Will is taken (or gains its stack) on the release, not on the press
    if q.emp then PT.consume() else PT.add(1) end
    local sp = D.Q
    local dir = (T.mouse() - player.Position):Normalized()
    if dir:Length() < 0.5 then dir = Vector(0, 1) end
    if q.f < T.frames(sp.dv.MinTimeHoldCast) then   -- tap: a thrust through everything in front
        T.playAction("pantheon_spell1_hit", 1, dir, true)
        T.play(q.emp and "sfx_Pantheon_PantheonQTap_cast_empowered_lua" or "sfx_Pantheon_PantheonQTap_cast_lua", 0.9)
        T.vo("vo_Pantheon_PantheonQTap_cast3D", 0.4)
        T.startCd("Q")
        local st = T.state().s.Q
        st.cd = math.floor(st.cd * (1 - sp.dv.TapCooldownRefund))
        T.windup({ key = "Q", seconds = sp.dv.TapCastTime, fn = function(T)
            T.vfx(q.emp and "Pantheon_Q_Melee_Strike_Empowered" or "Pantheon_Q_Melee_Strike", { model = true, dir = dir })
            local any
            local back = T.lu(sp.dv.TapBehind)
            for _, e in ipairs(T.inLine(player.Position - dir * back, dir, T.lu(sp.dv.TapRange) + back, T.lu(sp.dv.TapWidth) / 2)) do
                if not e.isGrid then
                    any = true
                    PT.qDamage(player, e, false, q.emp)
                    T.vfx(q.emp and "Pantheon_Q_Tap_Hit_Empowered" or "Pantheon_Q_Tap_Hit", { follow = e, height = T.midHeight(e), dir = dir })
                end
            end
            if any then T.play(q.emp and "sfx_Pantheon_PantheonQTap_hit_empowered_vfx" or "sfx_Pantheon_PantheonQTap_hit_vfx", 0.9) end
        end })
    else                                             -- hold: hurl it, full damage to the first, DamageFalloff less after
        T.playAction("pantheon_spell1_longhit", 1, dir, true)
        T.play("sfx_Pantheon_PantheonQMissile_OnCast", 0.9)
        T.vo("vo_Pantheon_PantheonQMissile_cast3D", 0.4)
        T.startCd("Q")
        T.windup({ key = "Q", seconds = sp.dv.HurlCastTime, fn = function(T)
            T.play(q.emp and "sfx_Pantheon_PantheonQ_missilecast_empowered_lua" or "sfx_Pantheon_PantheonQMissile_missilecast_lua", 0.9)
            local ctx = { key = "Q", sp = sp, rank = math.max(1, T.rank("Q")), player = player, from = player.Position, dir = dir, hits = {} }
            local n = 0
            T.launch(ctx, { range = sp.dv.HoldRange, speed = sp.dv.HurlSpeed, width = sp.dv.HurlWidth, pierce = true, height = 80,
                vfx = q.emp and "Pantheon_Q_update_missile_empowered" or "Pantheon_Q_update_missile",
                spec = { onHit = function(T, c, e)
                    n = n + 1
                    PT.qDamage(player, e, true, q.emp, n == 1 and 1 or (1 - sp.dv.DamageFalloff))
                    local key = q.emp and (n == 1 and "Pantheon_Q_Throw_Empowered_First_tar" or "Pantheon_Q_Throw_Empowered_tar")
                        or (n == 1 and "Pantheon_Q_Throw_Unempowered_First_tar" or "Pantheon_Q_tar")
                    T.vfx(key, { follow = e, height = T.midHeight(e), dir = dir })
                    T.play(q.emp and "sfx_Pantheon_PantheonQMissile_hit_empowered_vfx" or "sfx_Pantheon_PantheonQMissile_hit_vfx", 0.9)
                end } })
            T.windup({ key = "Q", seconds = sp.dv.HurlLockout, fn = function() end })   -- mPostCastLockoutDeltaTime
        end })
    end
end
-- Aegis Assault's slam: ShieldDamageCalc to the front; Mortal Will adds ResistsCalc armor/MR and SpeedAmount speed
function PT.slam(player)
    local p = T.state().p
    local e_ = p.eCh
    if not e_ or e_.slam then return end
    e_.slam = true   -- he walks and still blocks through the slam's cast time
    T.state().s.E.recast = nil
    T.startCd("E")
    T.playAction("pantheon_spell3_hit", 1, e_.dir, true)
    T.play("sfx_Pantheon_PantheonEShieldSlam_OnCast", 0.9)
    T.windup({ key = "E", seconds = D.E.dv.SlamCastTime, move = 0, fn = function() PT.slamHit(player, e_) end })
end
function PT.slamHit(player, e_)
    T.state().p.eCh = nil
    local sp = D.E
    T.vfxStop(e_.fx)
    T.vfx("Pantheon_E_Shield_Bash_High_Light", { model = true, dir = e_.dir })
    local any
    for _, e in ipairs(T.inCone(player.Position, e_.dir, sp.dv.ShieldSwipeRadius, sp.dv.SlamAngle)) do
        if not e.isGrid then
            any = true
            T.damage(player, e, T.calc(sp, "ShieldDamageCalc", e_.rank), "physical")
            T.vfx("Pantheon_E_Bash_Tar", { follow = e, height = T.midHeight(e), dir = e_.dir })
        end
    end
    if any then T.play("sfx_Pantheon_PantheonEShieldSlam_hit_lua", 0.9) end
    if e_.emp then
        local res = T.calc(sp, "ResistsCalc", e_.rank)
        T.buff("EResists", { armor = res, mr = res, seconds = sp.dv.ResistsDuration })
        T.buff("ESpeed", { ms = sp.dv.SpeedAmount, seconds = sp.dv.SpeedDuration })
        T.vfx("Pantheon_E_Resists", { model = true, track = sp.dv.ResistsDuration })
    end
    T.recache()
end

local kit = T.define("pantheon", {
    base = { hp = 650, hpLvl = 109, regen = 6, regenLvl = 0.65, ad = 64, adLvl = 3.3, armor = 40, armorLvl = 4.95, mr = 28, mrLvl = 2.05, ms = 345, range = 175, as = 0.658, asLvl = 0.0295, windupOffset = -0.1097 },
    mana = { 317, 31, 1.47, 0.09 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "pantheon_idle1", run = "pantheon_run_base", death = "pantheon_death", runSpeed = 411.9,   -- the run clip's own speed (feet) x skin scale
        spawn = "pantheon_respawn",   -- played in the recall arrival beam
        len = {
            pantheon_attack1 = 2.7, pantheon_attack1_to_passiverun = 1.4, pantheon_attack2 = 2.7, pantheon_attack2_to_passiverun = 0.9,
            pantheon_attack3 = 2.77, pantheon_attack3_to_passiverun = 0.93, pantheon_channel = 1.37, pantheon_channel_windup = 1.37,
            pantheon_crit = 2.67, pantheon_dance_intro = 1.57, pantheon_dance_loop = 1.87, pantheon_death = 5.53,
            pantheon_idle1 = 6.03, pantheon_idle2 = 5.13, pantheon_idlein = 3, pantheon_idlein_toidle = 1.1,
            pantheon_joke_intro = 8, pantheon_joke_loop = 2.03, pantheon_laugh = 4.73, pantheon_recall = 9,
            pantheon_respawn = 2.2, pantheon_respawn_end = 1.03, pantheon_respawn_into_run_base = 0.97, pantheon_respawn_into_run_passive = 0.97,
            pantheon_respawn_into_walk = 1.03, pantheon_run_base = 3.77, pantheon_run_haste = 0.83, pantheon_run_passive = 3.77,
            pantheon_run_slow = 4.03, pantheon_spell1 = 3.03, pantheon_spell1_fast = 3.03, pantheon_spell1_hit = 0.4,
            pantheon_spell1_hit_to_passiverun = 1.17, pantheon_spell1_hit_to_walk = 1.07, pantheon_spell1_hit_toidle = 3.8, pantheon_spell1_hit_torun = 1.17,
            pantheon_spell1_longhit = 0.53, pantheon_spell1_longhit_to_passiverun = 1.3, pantheon_spell1_longhit_to_run = 1.3, pantheon_spell1_longhit_to_walk = 1.37,
            pantheon_spell1_longhit_toidle = 3.83, pantheon_spell1_move_to_passiverun = 1.03, pantheon_spell1_move_torun = 1.1, pantheon_spell1_move_towalk = 1.17,
            pantheon_spell1_nomove = 3.03, pantheon_spell1_nomove_toidle = 1.1, pantheon_spell2 = 0.33, pantheon_spell2_hit = 0.7,
            pantheon_spell2_hit_toidle = 3.1, pantheon_spell2_mid = 0.27, pantheon_spell2_short = 0.2, pantheon_spell2_short_toidle = 3.37,
            pantheon_spell2_to_spell2_hit = 0.13, pantheon_spell2_toidle = 3.37, pantheon_spell3 = 0.33, pantheon_spell3_hit = 0.33,
            ["pantheon_spell3_hit_-180"] = 0.33, ["pantheon_spell3_hit_-180_towalk"] = 0.7, ["pantheon_spell3_hit_-90"] = 0.33, ["pantheon_spell3_hit_-90_towalk"] = 0.7,
            pantheon_spell3_hit_180 = 0.33, pantheon_spell3_hit_180_towalk = 0.7, pantheon_spell3_hit_90 = 0.33, pantheon_spell3_hit_90_towalk = 0.7,
            pantheon_spell3_hit_toidle = 3.7, pantheon_spell3_hit_towalk = 0.7, ["pantheon_spell3_loop_move_-180"] = 1.03, ["pantheon_spell3_loop_move_-90"] = 1.03,
            pantheon_spell3_loop_move_0 = 1.03, pantheon_spell3_loop_move_180 = 1.03, pantheon_spell3_loop_move_90 = 1.03, ["pantheon_spell3_loop_nomove_-180"] = 1.03,
            ["pantheon_spell3_loop_nomove_-90"] = 1.03, pantheon_spell3_loop_nomove_0 = 1.03, pantheon_spell3_loop_nomove_180 = 1.03, pantheon_spell3_loop_nomove_90 = 1.03,
            pantheon_spell4 = 2.2, pantheon_spell4_hit = 0.33, pantheon_spell4_hit_to_passiverun = 1.93, pantheon_spell4_hit_toidle = 1.83,
            pantheon_spell4_leap = 0.87, pantheon_taunt_in = 4, pantheon_taunt_loop = 4.03, ["pantheon_turn_-90"] = 0.53,
            pantheon_turn_0 = 0.53, pantheon_turn_90 = 0.53, pantheon_walk = 4.03,
        },
        impact = { pantheon_attack1 = 8.97, pantheon_attack2 = 7.8, pantheon_crit = 7.36, pantheon_attack3 = 7.8 },   -- castFrame
    },
    attack = {
        anims = { "pantheon_attack1", "pantheon_attack2" }, crit = "pantheon_crit",
        snd = { "sfx_Pantheon_PantheonBasicAttack", "sfx_Pantheon_PantheonBasicAttack2" },
        hit = "Pantheon_BA_1_Tar", critHit = "Pantheon_BA_tar_crit_01",
    },
    greet = "vo_Pantheon_FirstEncounter3DGeneral",
    killVo = "vo_Pantheon_Kill3DGeneral",
    passive = {
        name = "Mortal Will",
        dv = { ActionsToEmpower = 5 },
        ready = function(T) return T.state().p.mw >= 5 end,
        text = function(T) local n = T.state().p.mw; return n < 5 and tostring(n) or nil end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Comet Spear: press to start; let go within MinTimeHoldCast for a thrust (from TapBehind behind him to TapRange,
    -- every enemy, TapCooldownRefund of the cooldown back), or hold and let go to hurl it (HoldRange, the first enemy full, the rest
    -- DamageFalloff less). Below CritHealthThreshold it deals ExecuteDamageCalcModified. SelfSlow while held; held
    -- MaxHold s it goes on cooldown with half the mana back. Both releases are spells of their own (PantheonQTap,
    -- PantheonQMissile): he stands still for their 0.25 s spellCastTime, then they strike. MonsterDamageMod off champions. Mortal Will: +EmpoweredDamageCalc.
    Q = {
        name = "Comet Spear", spell = "PantheonQ",
        kind = "self", cdAfter = true,
        cd = { 11, 11, 10.25, 9.5, 8.75, 8, 8 }, cost = 25, cast = 0,
        dv = { HoldDamage = { 40, 70, 100, 130, 160, 190, 220 }, TapDamage = { 40, 70, 100, 130, 160, 190, 220 }, CritHealthThreshold = 0.2, HoldRange = 1200, DamageFalloff = 0.5, TapCooldownRefund = 0.6, HoldExecuteDamage = { 40, 85, 130, 175, 220, 265, 310 }, SelfSlow = 0.1, MinTimeHoldCast = 0.35, MonsterDamageMod = 0.8,
               TapRange = 560, TapBehind = 40, TapWidth = 120, TapCastTime = 0.25, HurlCastTime = 0.25, HurlLockout = 0.1, HurlSpeed = 2700, HurlWidth = 55, MaxHold = 4 },
        calc = {
            HoldDamageCalc = function(T, v, c) return v("HoldDamage") + 1.15 * T.bonusAd() + 0.5 * T.ap() end,
            TapDamageCalc = function(T, v, c) return v("TapDamage") + 1.15 * T.bonusAd() end,
            EmpoweredDamageCalc = function(T, v, c) return T.byLevel(20, 240) + 1.15 * T.bonusAd() end,
            ExecuteDamageCalcModified = function(T, v, c) return (v("HoldDamage") + v("HoldExecuteDamage")) + 2.3 * T.bonusAd() end,
        },
        snd = { cast = false, mis = false, hit = false },
        fire = function(T, ctx)
            local p = T.state().p
            p.qHold = { f = 0, cost = T.costOf(ctx.sp, ctx.rank) }
            local mw = p.mw >= 5
            p.qHold.fx = T.vfx(mw and "Pantheon_Q_empowered_charging" or "Pantheon_Q_charging", { model = true, track = ctx.sp.dv.MaxHold })
            T.play(mw and "sfx_Pantheon_PantheonQ_buffactivate_empowered_vfx" or "sfx_Pantheon_PantheonQ_buffactivate_vfx", 0.7)
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Shield Vault: leaps on an enemy within 600, Stuns for StunDuration and deals MaxHealthDamageCalc of its max
    -- health physical (MonsterDamageMin..MonsterDamageCap off champions). Mortal Will: his next attack within
    -- BuffDuration s strikes EmpoweredNumHits times, each 40-55% AD by level (the wiki's), one crit roll for all
    W = {
        name = "Shield Vault", spell = "PantheonW",
        kind = "target",
        cd = { 13, 13, 12, 11, 10, 9, 9 }, cost = 55, cast = 0, anim = "pantheon_spell2", range = 600,
        dv = { StunDuration = 1, BuffDuration = 4, EmpoweredNumHits = 3, MaxHealthDamage = { 0.055, 0.06, 0.065, 0.07, 0.075, 0.08, 0.085 }, MonsterDamageCap = 150, MonsterDamageMin = 60, MaxHealthPer100AP = 0.00015, LeapSpeed = 1300 },
        calc = {
            MaxHealthDamageCalc = function(T, v, c) return v("MaxHealthDamage") + 4e-05 * T.bonusHp() + v("MaxHealthPer100AP") * T.ap() end,
            PerHit = function(T, v, c) return T.byLevel(0.4, 0.55) * T.totalAd() end,
            EmpoweredDamageMultCalcModified = function(T, v, c) return c("PerHit") * v("EmpoweredNumHits") end,
        },
        snd = { cast = "sfx_Pantheon_PantheonW_OnCast", mis = false, hit = false },
        vo = "vo_Pantheon_PantheonW_cast3D",
        fire = function(T, ctx)
            local sp, player, r, e = ctx.sp, ctx.player, ctx.rank, ctx.target
            T.vfx("Pantheon_W_Cas_DirtClouds", { pos = player.Position })
            T.dash(ctx, e.Position, sp.dv.LeapSpeed, { target = e, onEnd = function(T, c, pos)
                if not T.validTarget(e) then return end
                T.playAction("pantheon_spell2_hit", 1, c.dir, true)
                local _, max = T.leagueHp(e)
                local dmg = T.calc(sp, "MaxHealthDamageCalc", r) * max
                if not T.isChampion(e) then dmg = math.max(sp.dv.MonsterDamageMin, math.min(sp.dv.MonsterDamageCap, dmg)) end
                T.damage(player, e, dmg, "physical")
                T.stun(e, sp.dv.StunDuration)
                T.vfx(ctx.mw and "Pantheon_W_Empowered_tar" or "Pantheon_W_tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Pantheon_PantheonW_hit", 0.9)
                T.S.attackTarget, T.S.attackCooldown = e, 0
                if ctx.mw then T.state().p.wEmp = { left = T.frames(sp.dv.BuffDuration), rank = r } end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Aegis Assault: braces toward the cursor for ShieldDuration s at half speed (a guess): hits from the front half
    -- (a guess for "that direction") do nothing, and every 0.125 s a strike hits the SpearStrikesRadius 60 degree cone
    -- for DamageCalc in all (MinionDamageReduction off champions). Ends (or recast after RecastLockout) with the slam.
    E = {
        name = "Aegis Assault", spell = "PantheonE",
        kind = "self", cdAfter = true,
        cd = { 22, 22, 21, 20, 19, 18, 18 }, cost = 80, cast = 0,
        dv = { ShieldDuration = 1.5, AttacksPerSecond = 8, ShieldBaseDamage = { 5, 55, 105, 155, 205, 255, 305 }, SpearStrikesRadius = 525, ShieldSwipeRadius = 375, MinionDamageReduction = 0.5, RecastLockout = 0.3, SlamCastTime = 0.25, SpeedDuration = 1.5, SpeedAmount = 0.6, ResistsDuration = 4, StrikeAngle = 60, SlamAngle = 120, BlockAngle = 180, SelfSlow = 0.5 },
        calc = {
            DamageCalc = function(T, v, c) return 1 * T.totalAd() end,
            ShieldDamageCalc = function(T, v, c) return v("ShieldBaseDamage") + 1.5 * T.bonusAd() end,
            ResistsCalc = function(T, v, c) return T.byLevel(5, 30) + 0.025 * T.bonusHp() end,
        },
        snd = { cast = "sfx_Pantheon_PantheonE_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local p, sp = T.state().p, ctx.sp
            p.eCh = { left = T.frames(sp.dv.ShieldDuration), age = 0, tick = 0, dir = ctx.dir, rank = ctx.rank, emp = ctx.mw }
            p.eCh.fx = T.vfx(ctx.mw and "Pantheon_E_Shield_Empowered" or "Pantheon_E_Shield", { model = true, dir = ctx.dir, track = sp.dv.ShieldDuration })
            T.play("sfx_Pantheon_PantheonE_OnBuffActivate", 0.8)
            T.recache()
        end,
        recast = function(T, rc, player)
            local p = T.state().p
            if p.eCh and p.eCh.age >= T.frames(D.E.dv.RecastLockout) then PT.slam(player); return true end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Grand Starfall: 2 s gathering (rooted), then he leaps out of sight (untouchable); SpearTime s later his spear
    -- lands on the spot (SweetSpotRadius) for Comet Spear's HoldDamageCalc and a SpearSlow slow; FallTime s after the
    -- leap he crashes there: DamageCalc magic within Radius, down to EdgeDamageReduction less at the edge (a circle
    -- rather than League's comet line), and Mortal Will is full. Enemy armor isn't modelled, so the armor pen does nothing.
    R = {
        name = "Grand Starfall", spell = "PantheonR",
        kind = "circle",
        cd = { 180, 180, 165, 150, 0, 0, 0 }, cost = 100, cast = 0.1, anim = "pantheon_spell4", range = 5500, radius = 450,
        dv = { BaseDamage = { 100, 300, 500, 700, 900, 1100, 1300 }, EdgeDamageReduction = 0.5, Radius = 450, SweetSpotRadius = 125, SpearSlow = 0.5, SpearSlowDuration = 2, ArmorPenetration = { 0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6 }, APRatio = 1, Gather = 2, SpearTime = 1, FallTime = 2.25 },
        calc = {
            DamageCalc = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            MinDamage = function(T, v, c) return (c("DamageCalc")) * (v("EdgeDamageReduction")) end,
            SpearDamage = function(T, v, c) return T.calc(D.Q, "HoldDamageCalc", math.max(1, T.rank("Q"))) end,
        },
        snd = { cast = "sfx_Pantheon_PantheonR_OnCast", mis = false, hit = false },
        vo = "vo_Pantheon_PantheonR_cast3D",
        fire = function(T, ctx)
            local sp, player, at = ctx.sp, ctx.player, ctx.point
            local dv = sp.dv
            local ind = T.vfx("Pantheon_R_Update_Indicator_Ally", { pos = at, track = dv.Gather + dv.FallTime })
            T.vfx("Pantheon_R_cas", { model = true })
            T.play("sfx_Pantheon_PantheonR_indicator_vfx", 0.7)
            local gather, fall, spearAt = T.frames(dv.Gather), T.frames(dv.FallTime), T.frames(dv.Gather + dv.SpearTime)
            local p = T.state().p
            T.channel({ key = "Starfall", seconds = dv.Gather + dv.FallTime, lock = true, onTick = function(T, ch)
                local age = ch.total - ch.left
                if age == gather then
                    p.rAir = true
                    T.playAction("pantheon_spell4_leap", 1, ctx.dir, false)
                    T.vfx("Pantheon_R_Cas_Jump_Shockwave", { pos = player.Position })
                    T.play("sfx_Pantheon_PantheonRMissile_OnMissileLaunch", 0.9)
                    T.play("sfx_Pantheon_PantheonR_buffactivate_vfx", 0.8)
                elseif age == spearAt then
                    T.vfx("Pantheon_R_Spear_Landing", { pos = at })
                    T.vfx("Pantheon_R_Spear_Impact", { pos = at })
                    T.play("sfx_Pantheon_PantheonRMissile3_OnMissileLaunch", 0.9)
                    for _, e in ipairs(T.enemiesNear(at, T.lu(dv.SweetSpotRadius))) do
                        T.damage(player, e, T.calc(sp, "SpearDamage", ctx.rank), "physical")
                        T.slow(e, dv.SpearSlow, dv.SpearSlowDuration)
                    end
                elseif age == gather + fall - T.frames(0.7) then
                    T.vfx("Pantheon_R_Sliding_Comet", { pos = at, dir = ctx.dir })
                    T.play("sfx_Pantheon_PantheonR_OnCast_blast_stereo_vfx", 0.9)
                end
            end, onEnd = function(T, ch, reason)
                p.rAir = false
                T.vfxStop(ind)
                if reason then return end
                player.Position = at
                T.playAction("pantheon_spell4_hit", 1, ctx.dir, true)
                T.vfx("Pantheon_R_Ending_Shockwave", { pos = at })
                T.play("sfx_Pantheon_PantheonR_impact_vfx", 1)
                T.play("sfx_Pantheon_PantheonR_shockwave_vfx", 0.9)
                local full, rad = T.calc(sp, "DamageCalc", ctx.rank), T.lu(dv.Radius)
                for _, e in ipairs(T.enemiesNear(at, rad)) do
                    local f = math.min(1, e.Position:Distance(at) / rad)
                    T.damage(player, e, full * (1 - dv.EdgeDamageReduction * f), "magic")
                    T.vfx("Pantheon_R_tar", { follow = e, height = T.midHeight(e) })
                end
                T.play("sfx_Pantheon_PantheonR_land_vfx", 0.8)
                if p.mw < 5 then p.mw = 5; PT.readyFx() end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { mw = 5 } end,
        onCast = function(T, ctx)
            local p = T.state().p
            if ctx.key == "Q" then return end   -- PT.qRelease
            if ctx.key ~= "R" and p.mw >= 5 then ctx.mw = true; PT.consume()
            else PT.add(1) end
        end,
        speedMult = function(T)
            local p = T.state().p
            if not p then return 1 end   -- Isaac's stat cache runs before the kit's reset on a new run
            if p.eCh then return 1 - D.E.dv.SelfSlow end
            if p.qHold then return 1 - D.Q.dv.SelfSlow end
            return 1
        end,
        noCast = function(T, key) local p = T.state().p; return p.qHold ~= nil or (p.eCh ~= nil and key ~= "E") end,
        noAttack = function(T) local p = T.state().p; return p.qHold ~= nil or p.eCh ~= nil end,
        modelScale = function(T) if T.state().p.rAir then return 0.02 end end,
        locomotion = function(T, moving)
            local p = T.state().p
            if p.qHold then return "pantheon_spell1", 268.9 end
            if p.eCh then return moving and "pantheon_spell3_loop_move_0" or "pantheon_spell3_loop_nomove_0", 289.7 end
            if p.mw >= 5 and moving then return "pantheon_run_passive", 447.3 end
        end,
        attackAnim = function(T, n, player, t)
            if T.state().p.wEmp then return "pantheon_attack3", "sfx_Pantheon_PantheonBasicAttack3" end
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            if t.isGrid then return end
            local p = T.state().p
            PT.add(1)
            local w = p.wEmp
            if w then
                p.wEmp = nil
                local total = T.calc(D.W, "EmpoweredDamageMultCalcModified", w.rank) * (crit and (1 + T.critDamage()) or 1)
                T.damage(player, t, math.max(0, total - (dealt or 0)), "physical")
                for i, s in ipairs({ "One", "two", "Three" }) do
                    T.vfx("Pantheon_W_Swipe_" .. s, { model = true })
                    T.vfx("Pantheon_W_Tar_" .. i, { follow = t, height = T.midHeight(t) })
                end
                T.play("sfx_Pantheon_PantheonWEmpoweredAttack_hit_vfx", 0.9)
                PT.add(D.W.dv.EmpoweredNumHits - 1)
            end
        end,
        ignoreHit = function(T, player, amount, flags, source)
            local p = T.state().p
            if p.rAir then return true end
            local e_ = p.eCh
            if not e_ then return false end
            local ent = source and source.Entity
            local s = ent and (ent.SpawnerEntity or ent)
            if not s then return false end
            local rel = s.Position - player.Position
            if rel:Length() < 1 or rel:Normalized():Dot(e_.dir) >= math.cos(math.rad(D.E.dv.BlockAngle / 2)) then
                T.vfx("Pantheon_E_BlockedAttack", { model = true, dir = e_.dir })
                T.play("sfx_Pantheon_PantheonE_block_vfx", 0.6)
                return true
            end
            return false
        end,
        tick = function(T, player)
            local p = T.state().p
            local q = p.qHold
            if q then
                q.f = q.f + 1
                if not Input.IsButtonPressed(T.KEYS.Q, player.ControllerIndex) then PT.qRelease(player)
                elseif q.f >= T.frames(D.Q.dv.MaxHold) then   -- held too long: full cooldown, half the mana back
                    p.qHold = nil
                    T.vfxStop(q.fx)
                    T.startCd("Q")
                    T.restoreMana(q.cost / 2)
                end
                if not p.qHold then T.recache() end
            end
            local e_ = p.eCh
            if e_ and not e_.slam then
                e_.age, e_.tick, e_.left = e_.age + 1, e_.tick + 1, e_.left - 1
                local st = T.state().s.E
                st.recast = e_.age >= T.frames(D.E.dv.RecastLockout) and { left = e_.left + 1, text = "!" } or nil
                local dv = D.E.dv
                if e_.tick >= T.frames(1 / dv.AttacksPerSecond) then
                    e_.tick = 0
                    local per = T.calc(D.E, "DamageCalc", e_.rank) / (dv.ShieldDuration * dv.AttacksPerSecond)
                    T.vfx("Pantheon_E_Arm_After_Images", { model = true, dir = e_.dir })
                    local any
                    for _, e in ipairs(T.inCone(player.Position, e_.dir, dv.SpearStrikesRadius, dv.StrikeAngle)) do
                        if not e.isGrid then
                            any = true
                            T.damage(player, e, per * (T.isChampion(e) and 1 or (1 - dv.MinionDamageReduction)), "physical")
                            T.vfx("Pantheon_E_tar", { follow = e, height = T.midHeight(e) })
                        end
                    end
                    if any then T.play("sfx_Pantheon_PantheonE_hit_lua", 0.5) end
                end
                if e_.left <= 0 then PT.slam(player) end
            end
            if p.wEmp then p.wEmp.left = p.wEmp.left - 1; if p.wEmp.left <= 0 then p.wEmp = nil end end
        end,
        newRoom = function(T) local p = T.state().p; p.qHold = nil; if p.eCh and p.eCh.slam then T.vfxStop(p.eCh.fx); p.eCh = nil end; T.recache() end,
    },
}) D = kit.def
