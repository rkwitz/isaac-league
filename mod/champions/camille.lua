-- Camille. Numbers from ../reference/league/camille (scripts/champ_info.py camille), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local CA = {}
CA.HOOK_RANGE, CA.HOOK_SPEED = 1100, 1400               -- CamilleEMissile castRange / missileSpeed
CA.DIVE_LOCK = 1400                                     -- wiki: Wall Dive goes twice as far toward a champion within 1400
CA.R_LEAP = 0.5                                         -- wiki: the leap takes 0.5 s, untargetable
CA.R_LEAVE = 1                                          -- wiki: the zone ends about 1 s after she leaves it
CA.SLOW_STEP = 0.25                                     -- the decaying slow is re-applied every 0.25 s

-- a slow that fades out over its duration (Tactical Sweep)
function CA.fadingSlow(T, e, amount, secs)
    local p = T.state().p
    p.slows[GetPtrHash(e)] = { e = e, amount = amount, left = T.frames(secs), total = T.frames(secs), step = 0 }
end

-- Tactical Sweep's slash: BaseDamageTotal in a 650 cone (70 degrees); the outer half also takes OuterEdgeTooltip max
-- Health (300 cap off champions), the fading slow, and she heals what that bonus did to champions
function CA.sweep(T, player, w)
    local sp = D.W
    local r = w.rank
    local pos = player.Position
    T.vfx("Camille_W_hit_aoe", { pos = pos, dir = w.dir })
    local inner, outer, heal = false, false, 0
    for _, e in ipairs(T.inCone(pos, w.dir, sp.dv.BlastLength, sp.dv.ConeAngle * 2)) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(sp, "BaseDamageTotal", r), "physical", true)
            T.vfx("Camille_W_Tar", { follow = e, height = T.midHeight(e) })
            if e.Position:Distance(pos) > T.lu(sp.dv.BlastLength / 2) and T.validTarget(e) then
                outer = true
                local bonus = T.maxHpDamage(player, e, T.calc(sp, "OuterEdgeTooltip", r), "physical", T.calc(sp, "MonsterHealthDamageCap", r))
                if T.isChampion(e) then heal = heal + bonus * sp.dv.OuterConeHealingRatio / 100 end
                if T.validTarget(e) then CA.fadingSlow(T, e, sp.dv.SlowPercentage / 100, sp.dv.SlowDuration) end
            else
                inner = true
            end
        end
    end
    if inner then T.play("sfx_Camille_CamilleWConeSlash_inner_hit", 0.8) end
    if outer then T.play("sfx_Camille_CamilleWConeSlash_outer_hit", 0.9) end
    if heal > 0 then
        T.heal(player, heal)
        T.vfx("Camille_W_heal", { model = true })
    end
end

-- Hookshot: the hook flies until terrain (a wall, rock or the room's edge); there she is pulled in and perches for
-- WallHangDuration s, when Wall Dive can be cast
function CA.hookTick(T, player, h)
    local p = T.state().p
    local room = T.room()
    local step = T.perFrame(CA.HOOK_SPEED)
    local n = math.max(1, math.ceil(step / 10))
    for i = 1, n do
        local pos = h.pos + h.dir * (step * i / n)
        local coll = room:GetGridCollisionAtPos(pos)
        if not room:IsPositionInRoom(pos, 0) or (coll ~= GridCollisionClass.COLLISION_NONE and coll ~= GridCollisionClass.COLLISION_PIT) then
            T.vfxStop(h.fx)
            CA.pull(T, player, h, pos)
            return true
        end
    end
    h.pos = h.pos + h.dir * step
    h.left = h.left - step
    T.moveVfx(h.fx, h.pos, h.dir)
    if h.left <= 0 then   -- no terrain: the cooldown starts
        T.vfxStop(h.fx)
        T.startCd("E")
        return true
    end
    return false
end
function CA.pull(T, player, h, at)
    local p = T.state().p
    local to = at - h.dir * (player.Size + 6)
    T.play("sfx_Camille_CamilleEDash1_CableLatch_buffcast", 0.8)
    T.play("sfx_Camille_CamilleEDash1_OnBuffActivate", 0.8)
    T.vfx("Camille_E_hit_wall", { pos = at, dir = h.dir })
    local line = T.vfx("Camille_E_mis_pull_side", { pos = at, dir = h.dir, track = 1.5 })
    T.playAction("camille_spell3_dash1", 1, h.dir, false)
    local ctx = { key = "E", sp = D.E, rank = h.rank, player = player, dir = h.dir }
    T.dash(ctx, to, D.E.dv.DashSpeed + T.ms(), { onEnd = function(T)
        T.vfxStop(line)
        T.play("sfx_Camille_CamilleEDash1_OnBuffDeactivate", 0.6)
        T.playAction("camille_spell3_wall", 1, h.dir, false)
        p.perch = { pos = Vector(player.Position.X, player.Position.Y), wall = h.dir }
        T.state().s.E.recast = { left = T.frames(D.E.dv.WallHangDuration), text = "E", rank = h.rank,
            onExpire = function(T) p.perch = nil; T.startCd("E") end }
    end })
end

-- Wall Dive: off the wall toward the cursor, 400 (800 at a champion within 1400), stopping on the first champion;
-- on landing TotalDamage around her, stuns champions, ASBuff for ASDuration s
function CA.land(T, player, rank, dir)
    local sp, p = D.E, T.state().p
    p.dive = nil
    T.startCd("E")
    T.playAction("camille_spell3_hit", 1, dir, true)
    T.vfx("Camille_E_hit", { pos = player.Position })
    T.play("sfx_Camille_CamilleEKnockBack2_OnBuffCast", 0.9)
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.ECollisionRange) + player.Size)) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(sp, "TotalDamage", rank), "physical", true)
            if T.isChampion(e) and T.validTarget(e) then
                T.stun(e, sp.dv.KnockupDuration)
                T.knockback(e, player.Position, 50)
            end
        end
    end
    T.buff("Hookshot", { as = T.val(sp.dv.ASBuff, rank), seconds = sp.dv.ASDuration })
    p.eFx = T.vfx("Camille_E_buf", { model = true, track = sp.dv.ASDuration })
end

-- Precision Protocol's window: the first empowered attack, then the recast within QTotalRecastTime s
function CA.endQ(T)
    local p = T.state().p
    if not p.q then return end
    T.vfxStop(p.q.fx); T.vfxStop(p.q.timer)
    p.q = nil
    T.state().s.Q.recast = nil
    T.play("sfx_Camille_CamilleQ_OnBuffDeactivate", 0.5)
    T.startCd("Q")
end

-- The Hextech Ultimatum's zone
function CA.endZone(T)
    local p = T.state().p
    if not p.zone then return end
    T.vfxStop(p.zone.fx); T.vfxStop(p.zone.tfx)
    T.play("sfx_Camille_CamilleRTether_OnBuffDeactivate", 0.6)
    p.zone = nil
end

local kit = T.define("camille", {
    base = { hp = 650, hpLvl = 99, regen = 8.5, regenLvl = 0.8, ad = 68, adLvl = 3.8, armor = 35, armorLvl = 4.5, mr = 32, mrLvl = 2.05, ms = 340, range = 125, as = 0.644, asLvl = 0.025, windupOffset = 0 },
    mana = { 375, 52, 1.63, 0.15 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "camille_idle_loop", run = "camille_run_base", death = "camille_death", runSpeed = 292.5,   -- the run clip's own speed (feet) x skin scale
        spawn = "camille_recall_return",   -- played in the recall arrival beam
        len = {
            camille_attack1 = 2.37, camille_attack2 = 2.37, camille_attack3 = 2.37, camille_attack4 = 2.37,
            camille_channel = 1, camille_channel_wndup = 1.33, camille_crit = 2.03, camille_dance_in = 2.43,
            camille_dance_loop = 2.97, camille_death = 3.67, camille_idle1 = 9.23, camille_idle1_in = 1.53,
            camille_idle1_in2 = 2.03, camille_idle1_in3 = 2.03, camille_idle_loop = 2.03, camille_joke = 5.13,
            camille_laugh = 3.23, camille_recall = 8.9, camille_recall_return = 2.47, camille_run_base = 1.03,
            camille_run_fast = 1.03, camille_run_haste = 1.5, camille_run_in = 2.6, camille_run_in2 = 2.6,
            camille_spell1 = 2.03, camille_spell1_2 = 0.67, camille_spell1_2_to_idle = 1.9, ["camille_spell1_to_haste_-180"] = 1.47,
            camille_spell1_to_haste_0 = 1.47, camille_spell1_to_haste_180 = 1.47, ["camille_spell2_-180"] = 1.1, ["camille_spell2_-90"] = 1.1,
            camille_spell2_0 = 1.1, camille_spell2_180 = 1.1, camille_spell2_90 = 1.1, camille_spell2_to_idle = 0.83,
            camille_spell3 = 1.03, ["camille_spell3_-180"] = 0.87, ["camille_spell3_-90"] = 0.87, camille_spell3_0 = 0.87,
            camille_spell3_180 = 0.87, camille_spell3_90 = 0.87, camille_spell3_dash1 = 1.03, ["camille_spell3_dash1_-180"] = 1.03,
            camille_spell3_dash1_180 = 1.03, camille_spell3_dash2 = 0.6, camille_spell3_dash2_short = 0.43, camille_spell3_dash2_short_to_idle = 1.43,
            camille_spell3_hit = 0.37, camille_spell3_wall = 1.97, camille_spell4 = 1.03, camille_taunt = 4.5,
        },
        impact = { camille_attack1 = 9, camille_attack2 = 8, camille_attack3 = 9, camille_attack4 = 8, camille_crit = 8, camille_spell1 = 8, camille_spell1_2 = 10 },   -- castFrame
    },
    attack = {
        anims = { "camille_attack1", "camille_attack2", "camille_attack3", "camille_attack4" }, crit = "camille_crit",   -- attackAnim picks
        snd = { "sfx_Camille_CamilleBasicAttack", "sfx_Camille_CamilleBasicAttack2", "sfx_Camille_CamilleBasicAttack3", "sfx_Camille_CamilleBasicAttack4" },
        hit = "Camille_BA_1_tar", critHit = "Camille_BA_tar_crit",
    },
    greet = "vo_Camille_Move2DFirst",
    killVo = "vo_Camille_Kill3DGeneral",
    -- Adaptive Defenses: an attack on a champion gives ShieldAmount for ShieldDuration s; PassiveCooldown s after it ends
    passive = {
        name = "Adaptive Defenses",
        dv = { ShieldDuration = 2 },
        calc = {
            PassiveCooldown = function(T, v, c) return T.breakpoints(14, 0, { { 7, 0, -3 }, { 13, 0, -3 } }) end,
            ShieldAmount = function(T, v, c) return (T.breakpoints(0.1, 0, { { 7, 0, 0.05 }, { 13, 0, 0.05 }, { 19, 0, 0.05 } })) * T.maxHp() end,
        },
        ready = function(T) local K = T.state(); return K ~= nil and K.p.pCd <= 0 and K.p.pSh == nil end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Precision Protocol: her next attack (+50 range) deals BonusDamage and gives MSBonus; then a recast within
    -- QTotalRecastTime s does the same, doubled with DamageConversionPercentage true once QRampUpTime s have passed
    Q = {
        name = "Precision Protocol", spell = "CamilleQ",
        kind = "self", cdAfter = true,
        cd = { 9, 9, 8, 7, 6, 5, 5 }, cost = 25, cast = 0,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Camille_CamilleQ_cast3D",
        dv = { QRampUpTime = 1.5, BonusAARange = 50, TADRatio = { 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45 }, MSBonus = { 0.2, 0.25, 0.3, 0.35, 0.4, 0.45, 0.5 }, MSDuration = 1, QEmpoweredAmp = 2, Q2Duration = 2, QTotalRecastTime = 3.5 },
        calc = {
            DamageConversionPercentage = function(T, v, c) return T.breakpoints(0.4, 0.04, { { 17, 0, 0 } }) end,
            BonusDamage = function(T, v, c) return v("TADRatio") * T.totalAd() end,
            EmpoweredBonusDamage = function(T, v, c) return (c("BonusDamage")) * (v("QEmpoweredAmp")) end,
        },
        pct = { DamageConversionPercentage = true },
        fire = function(T, ctx)
            local p = T.state().p
            CA.endQ(T)
            T.state().s.Q.cd = 0
            T.play("sfx_Camille_CamilleQ_OnCast", 0.9)
            T.play("sfx_Camille_CamilleQ_OnBuffActivate", 0.7)
            p.q = { stage = 1, armed = true, rank = ctx.rank, left = T.frames(ctx.sp.dv.QTotalRecastTime),
                fx = T.vfx("Camille_Q_buf", { model = true, track = ctx.sp.dv.QTotalRecastTime }) }
            T.resetAttack()
        end,
        recast = function(T, rc, player)
            local p = T.state().p
            T.state().s.Q.recast = nil
            if not p.q then return false end
            p.q.armed = true
            T.play("sfx_Camille_CamilleQ_OnCast", 0.9)
            T.vfx("Camille_Q_2_cas", { model = true })
            T.vo("vo_Camille_CamilleQ_cast3D", 0.5)
            T.resetAttack()
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Tactical Sweep: she winds up ChargeDuration s (free to move, no attacks) and slashes the way she aimed (CA.sweep)
    W = {
        name = "Tactical Sweep", spell = "CamilleW",
        kind = "custom",
        cd = { 15, 15, 14, 13, 12, 11, 11 }, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0, range = 650, angle = 70,
        snd = { cast = false, mis = false, hit = false },
        dv = { BaseDamage = { 35, 60, 85, 110, 135, 160, 185 }, BADRatio = 0.6, SlowDuration = 2, ChargeDuration = 0.75, SlowPercentage = 80, OuterConeMaxHPDamage = { 0.065, 0.07, 0.075, 0.08, 0.085, 0.09, 0.095 }, ADRequiredFor1PercentDamage = 40, ADRequiredTooltipOnly = 0.00025, MonsterDamageReduction = 50, OuterConeHealingRatio = 100, BlastLength = 650, ConeAngle = 35 },
        calc = {
            OuterEdgeTooltip = function(T, v, c) return v("OuterConeMaxHPDamage") + v("ADRequiredTooltipOnly") * T.bonusAd() end,
            BaseDamageTotal = function(T, v, c) return v("BaseDamage") + v("BADRatio") * T.bonusAd() end,
            MonsterHealthDamageCap = function(T, v, c) return 300 end,
        },
        pct = { OuterEdgeTooltip = true },
        fire = function(T, ctx)
            local p = T.state().p
            local secs = ctx.sp.dv.ChargeDuration
            T.play("sfx_Camille_CamilleW_OnCast", 0.9)
            T.play("sfx_Camille_CamilleWConeSlashCharge_OnBuffActivate", 0.8)
            T.playAction("camille_spell2_0", 1, ctx.dir, true)
            p.w = { left = T.frames(secs), dir = ctx.dir, rank = ctx.rank,
                fx = T.vfx("Camille_W_cas_shin", { model = true, track = secs + 0.2 }),
                ind = T.vfx("Camille_W_Indicator_enemy", { follow = ctx.player, dir = ctx.dir, track = secs }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hookshot: a hook to terrain (1100 at 1400) pulls her in (CA.hookTick / CA.pull); Wall Dive is the recast
    E = {
        name = "Hookshot", spell = "CamilleE",
        kind = "custom", cdAfter = true,
        cd = { 16, 16, 15, 14, 13, 12, 12 }, cost = 70, cast = 0.25, anim = "camille_spell3", range = CA.HOOK_RANGE, width = 50,
        snd = { cast = false, mis = false, hit = false },
        dv = { EMinionMonsterGhostDuration = 3, KnockupDuration = 0.75, ASBuff = { 0.35, 0.4, 0.45, 0.5, 0.55, 0.6, 0.65 }, BaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, DashSpeed = 1050, ASDuration = 5, WallHangDuration = 1, E2LongDashRange = 800, E2ShortDashRange = 400, ECollisionRange = 130, BADRatio = 0.75 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("BADRatio") * T.bonusAd() end,
        },
        fire = function(T, ctx)
            local p, player = T.state().p, ctx.player
            T.play("sfx_Camille_CamilleE_OnCast", 0.9)
            T.play("sfx_Camille_CamilleEMissile_OnMissileLaunch", 0.8)
            p.hook = { pos = player.Position, dir = ctx.dir, left = T.lu(CA.HOOK_RANGE), rank = ctx.rank,
                fx = T.vfx("Camille_E_mis_shoot_center", { pos = player.Position, dir = ctx.dir, height = 50, track = 2 }) }
        end,
        recast = function(T, rc, player, aim)
            local p, sp = T.state().p, D.E
            T.state().s.E.recast = nil
            p.perch = nil
            local to = aim
            local range = sp.dv.E2ShortDashRange
            local t = T.targetAt(player, aim, CA.DIVE_LOCK)
            if t and T.isChampion(t) then to, range = t.Position, sp.dv.E2LongDashRange end
            local dir = T.dirTo(player.Position, to)
            to = T.clamp(player.Position, to, range)
            local ctx = { key = "E", sp = sp, rank = rc.rank, player = player, aim = aim, dir = dir }
            T.play("sfx_Camille_CamilleEDash2_OnBuffCast", 0.9)
            T.play("sfx_Camille_CamilleEDash2_OnBuffActivate", 0.8)
            T.playAction("camille_spell3_dash2", 1, dir, false)
            p.dive = { rank = rc.rank }
            T.dash(ctx, to, sp.dv.DashSpeed + T.ms(), { onEnd = function(T) CA.land(T, player, rc.rank, dir) end })
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- The Hextech Ultimatum: she leaps (0.5 s, untargetable) onto an enemy within 475 and locks it in a 425 zone for
    -- RDuration s; others there are knocked out. Her attacks on it deal RPercentCurrentHPDamage% current Health
    R = {
        name = "The Hextech Ultimatum", spell = "CamilleR",
        kind = "target",
        cd = { 140, 140, 115, 90, 0, 0, 70 }, cost = 100, cast = 0, anim = "camille_spell4", range = 475,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Camille_CamilleR_cast3D", voChance = 1,
        dv = { RPercentCurrentHPDamage = { 2, 4, 6, 8, 10, 12, 14 }, RDuration = { 1.75, 2.5, 3.25, 4, 4.75, 5.5, 6.25 }, RCircleRadius = 425 },
        fire = function(T, ctx)
            local player, sp, r, p = ctx.player, ctx.sp, ctx.rank, T.state().p
            local t = ctx.target
            if not T.validTarget(t) then return end
            CA.endZone(T)
            T.play("sfx_Camille_CamilleR_cast", 0.9)
            T.vfx("Camille_R_cas", { model = true })
            p.rLeap = true
            local d = math.max(1, t.Position:Distance(player.Position) / T.lu(1))
            T.dash(ctx, t.Position, d / CA.R_LEAP, { target = t, onEnd = function(T)
                p.rLeap = nil
                if not T.validTarget(t) then return end
                local c = Vector(t.Position.X, t.Position.Y)
                local rad = T.lu(sp.dv.RCircleRadius)
                T.play("sfx_Camille_CamilleRTether_OnBuffActivate", 0.9)
                T.play("sfx_Camille_CamilleRMoveAway_OnBuffActivate", 0.7)
                T.vfx("Camille_R_tar", { follow = t, height = T.midHeight(t) })
                for _, e in ipairs(T.enemiesNear(c, rad)) do
                    if not e.isGrid and e.Index ~= t.Index and T.validTarget(e) then
                        T.knockback(e, c, math.max(50, sp.dv.RCircleRadius - e.Position:Distance(c) / T.lu(1)))
                    end
                end
                local secs = T.val(sp.dv.RDuration, r)
                p.zone = { c = c, e = t, rank = r, left = T.frames(secs), out = 0,
                    fx = T.vfx("Camille_R_Indicator_Edge_enemy", { pos = c, track = secs }),
                    tfx = T.vfx("Camille_R_tar_tether", { follow = t, track = secs }) }
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { pCd = 0, slows = {}, swingN = 1 } end,
        range = function(T, player, r) local q = T.state().p.q; if q and q.armed then return r + D.Q.dv.BonusAARange end end,
        noAttack = function() local K = T.state(); return K ~= nil and K.p.w ~= nil end,
        ignoreHit = function(T) local K = T.state(); return K ~= nil and K.p.rLeap == true end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            local q = p.q
            p.qSwing = q and q.armed or false
            if p.qSwing then
                local primed = q.stage == 2 and T.frame() - q.hit1 >= T.frames(D.Q.dv.QRampUpTime)
                if primed then T.vo("vo_Camille_CamilleQAttackEmpowered_cast3D", 0.6); return "camille_spell1_2", "sfx_Camille_CamilleQAttackEmpowered" end
                return "camille_spell1", "sfx_Camille_CamilleQAttack"
            end
            local i = n % 4 + 1
            p.swingN = i
            T.vo(i == 1 and "vo_Camille_CamilleBasicAttack_cast3D" or ("vo_Camille_CamilleBasicAttack" .. i .. "_cast3D"), 0.1)
            return "camille_attack" .. i, i == 1 and "sfx_Camille_CamilleBasicAttack" or ("sfx_Camille_CamilleBasicAttack" .. i)
        end,
        autoHitVfx = function(T, crit)
            if crit then return "Camille_BA_tar_crit" end
            return "Camille_BA_" .. (T.state().p.swingN or 1) .. "_tar"
        end,
        onAutoHit = function(T, player, t, dealt)
            local p = T.state().p
            if t.isGrid or not T.validTarget(t) then return end
            local q = p.q
            if p.qSwing and q then
                p.qSwing = false
                local sp = D.Q
                q.armed = false
                T.buff("PrecisionProtocol", { ms = T.val(sp.dv.MSBonus, q.rank), seconds = sp.dv.MSDuration })
                if q.stage == 1 then
                    T.damage(player, t, T.calc(sp, "BonusDamage", q.rank), "physical")
                    T.vfx("Camille_Q_tar", { follow = t, height = T.midHeight(t) })
                    T.vfxStop(q.fx)
                    q.stage, q.hit1 = 2, T.frame()
                    q.fx = T.vfx("Camille_Q_2_buf_hip", { model = true, track = sp.dv.QTotalRecastTime })
                    q.timer = T.vfx("Camille_Q_Timer_hip", { model = true, track = sp.dv.QRampUpTime })
                    q.left = T.frames(sp.dv.QTotalRecastTime)
                    T.play("sfx_Camille_CamilleQPrimingStart_OnBuffActivate", 0.6)
                    T.state().s.Q.recast = { left = q.left, text = "Q" }
                else
                    local primed = T.frame() - q.hit1 >= T.frames(sp.dv.QRampUpTime)
                    local bonus = T.calc(sp, primed and "EmpoweredBonusDamage" or "BonusDamage", q.rank)
                    if primed then
                        local conv = T.calc(sp, "DamageConversionPercentage", q.rank)
                        T.damage(player, t, bonus * (1 - conv), "physical")
                        if T.validTarget(t) then T.damage(player, t, bonus * conv, "true") end
                        T.vfx("Camille_Q_2_tar", { follow = t, height = T.midHeight(t) })
                    else
                        T.damage(player, t, bonus, "physical")
                        T.vfx("Camille_Q_tar", { follow = t, height = T.midHeight(t) })
                    end
                    CA.endQ(T)
                end
            end
            -- The Hextech Ultimatum: attacks on the locked enemy take a share of its current Health
            local z = p.zone
            if z and z.e.Index == t.Index and T.validTarget(t) then
                local hp = T.leagueHp(t)
                T.damage(player, t, hp * T.val(D.R.dv.RPercentCurrentHPDamage, z.rank) / 100, "magic")
                T.vfx("Camille_R_BA_tar", { follow = t, height = T.midHeight(t) })
                T.play("sfx_Camille_CamilleR_OnHit", 0.8)
            end
            -- Adaptive Defenses
            if T.isChampion(t) and p.pCd <= 0 and not p.pSh then
                local secs = D.passive.dv.ShieldDuration
                p.pSh = { sh = T.shield(T.calc(D.passive, "ShieldAmount", 1), secs), fx = T.vfx("Camille_P_buf_physical", { model = true, track = secs }) }
                T.vfx("Camille_P_Hit", { follow = t, height = T.midHeight(t) })
                T.play("sfx_Camille_CamillePassiveShieldPhysical_OnBuffActivate", 0.8)
            end
        end,
        tick = function(T, player)
            local p = T.state().p
            -- Adaptive Defenses' cooldown starts when the shield is gone
            if p.pSh and p.pSh.sh.left <= 0 then
                T.vfxStop(p.pSh.fx); p.pSh = nil
                T.play("sfx_Camille_CamillePassiveShieldPhysical_OnBuffDeactivate", 0.5)
                p.pCd = T.frames(T.calc(D.passive, "PassiveCooldown", 1))
            elseif p.pCd > 0 then
                p.pCd = p.pCd - 1
                if p.pCd == 0 then
                    T.play("sfx_Camille_CamillePassiveReady_OnBuffCast", 0.5)
                    T.vfx("Camille_P_buf_ready", { model = true })
                end
            end
            if p.q then
                p.q.left = p.q.left - 1
                if p.q.left <= 0 then CA.endQ(T)
                elseif p.q.stage == 2 and not p.q.primed and T.frame() - p.q.hit1 >= T.frames(D.Q.dv.QRampUpTime) then
                    p.q.primed = true
                    T.play("sfx_Camille_CamilleQPrimingComplete_OnBuffActivate", 0.7)
                    T.vfx("Camille_Q_2_cas_shin", { model = true })
                end
            end
            local w = p.w
            if w then
                w.left = w.left - 1
                if w.left <= 0 then
                    p.w = nil
                    T.vfxStop(w.fx); T.vfxStop(w.ind)
                    CA.sweep(T, player, w)
                end
            end
            for h, s in pairs(p.slows) do
                s.left = s.left - 1
                if s.left <= 0 or not T.validTarget(s.e) then p.slows[h] = nil
                else
                    s.step = s.step - 1
                    if s.step <= 0 then
                        s.step = T.frames(CA.SLOW_STEP)
                        T.slow(s.e, s.amount * s.left / s.total, CA.SLOW_STEP + 0.05)
                    end
                end
            end
            if p.hook and CA.hookTick(T, player, p.hook) then p.hook = nil end
            if p.perch then   -- hanging on the wall
                player.Position = p.perch.pos
                player.Velocity = Vector(0, 0)
            end
            if p.dive and T.dashing() then   -- Wall Dive stops on the first champion
                for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.E.dv.ECollisionRange) + player.Size)) do
                    if not e.isGrid and T.isChampion(e) and T.validTarget(e) then T.A.K.dash.left = 0; break end
                end
            end
            local z = p.zone
            if z then
                z.left = z.left - 1
                local rad = T.lu(D.R.dv.RCircleRadius)
                if not T.validTarget(z.e) or z.left <= 0 then CA.endZone(T)
                else
                    local d = z.e.Position - z.c
                    local lim = rad - z.e.Size
                    if d:Length() > lim then   -- it can't leave
                        z.e.Position = z.c + d:Resized(lim)
                        z.e.Velocity = Vector(0, 0)
                    end
                    if player.Position:Distance(z.c) > rad then
                        z.out = z.out + 1
                        if z.out >= T.frames(CA.R_LEAVE) then CA.endZone(T) end
                    else
                        z.out = 0
                    end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            CA.endZone(T)
            if p.hook then T.vfxStop(p.hook.fx) end
            if p.w then T.vfxStop(p.w.fx); T.vfxStop(p.w.ind) end
            p.hook, p.perch, p.dive, p.w, p.rLeap, p.slows = nil, nil, nil, nil, nil, {}
            T.state().s.E.recast = nil
        end,
    },
}) D = kit.def
