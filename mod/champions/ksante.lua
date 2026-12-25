-- K'Sante. Numbers from ../reference/league/ksante (scripts/champ_info.py ksante), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local KS = {}
KS.Q_STACKS = 2                      -- wiki: the third cast is the shockwave
KS.E_RANGE, KS.E_RANGE_AO = 250, 400 -- FreeTargetRangeBase / FreeTargetRangeAO
KS.R_BEHIND = 175                    -- wiki: he lands 175 behind them
KS.HP_LEFT = 0.65                    -- HealthLost 0.35: All Out takes him down to 65%

function KS.p(T) return T.state().p end
function KS.ao(T) local K = T.state(); return K ~= nil and K.p.ao ~= nil end
-- bonus armor + magic resist, 0..1 of DefenseCapforCooldown: Ntofo Strikes' cast time and cooldown
function KS.res(T) return math.min(1, (T.bonusArmor() + T.bonusMr()) / D.Q.dv.DefenseCapforCooldown) end

-- Dauntless Instinct: his abilities mark (4 s); an attack on the mark consumes it for FlatDamage + 1-2% (by level)
-- max health (20-105 cap on monsters, the wiki)
function KS.mark(T, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p = KS.p(T)
    local h = GetPtrHash(e)
    local m = p.marks[h]
    if m then T.vfxStop(m.fx) end
    p.marks[h] = { e = e, till = T.frame() + T.frames(D.passive.dv.MarkDuration),
                   fx = T.vfx("KSante_P_Tar", { follow = e, height = T.midHeight(e), track = D.passive.dv.MarkDuration }) }
end
function KS.consume(T, player, e)
    local p = KS.p(T)
    local h = GetPtrHash(e)
    local m = p.marks[h]
    if not m or T.frame() >= m.till then return end
    p.marks[h] = nil
    T.vfxStop(m.fx)
    local pd = D.passive
    T.vfx(p.ao and "KSante_P_AO_Tar" or "KSante_P_Tar_Child", { follow = e, height = T.midHeight(e) })
    T.play("sfx_KSante_KSantePAttack_OnHit", 0.7)
    T.damage(player, e, pd.dv.FlatDamage, "physical")
    T.maxHpDamage(player, e, T.calc(pd, "PercentHealthDamage", 1), "physical", T.byLevel(20, 105))
end

-- Ntofo Strikes: a 465 x 100 thrust (stacks on a hit, 6 s, 2 at most); with 2 stacks a shockwave to 700 that
-- pulls (300 toward him) and stuns
function KS.thrust(T, ctx)
    local p, sp, player, r = KS.p(T), ctx.sp, ctx.player, ctx.rank
    ctx.hits = {}
    local hit = false
    T.vfx("KSante_Q_AoE", { pos = player.Position + ctx.dir * T.lu(sp.dv.RectangleLength / 2), dir = ctx.dir })
    for _, e in ipairs(T.inLine(player.Position, ctx.dir, T.lu(sp.dv.RectangleLength), T.lu(sp.dv.RectangleWidth / 2))) do
        if not e.isGrid then
            T.hit(ctx, e, 1, { dmg = { calc = "BaseDamage", type = "physical" }, vfx = { hit = "KSante_Q_tar" } })
            if T.validTarget(e) and not p.ao then T.slow(e, sp.dv.SlowPercent, sp.dv.SlowDuration) end
            hit = true
        end
    end
    if hit then
        T.play("sfx_Ksante_KSanteQ_hit", 0.8)
        p.qStacks = math.min(KS.Q_STACKS, p.qStacks + 1)
        p.qLeft = T.frames(sp.dv.RecastWindow)
        if p.qStacks == KS.Q_STACKS then
            T.vfxStop(p.q3fx)
            p.q3fx = T.vfx("KSante_Q3_Buf", { model = true, track = sp.dv.RecastWindow })
            T.play("sfx_KSante_KSanteQ3_ready_buffactivate", 0.6)
        end
    end
end
function KS.shockwave(T, ctx)
    local p, sp, player = KS.p(T), ctx.sp, ctx.player
    p.qStacks, p.qLeft = 0, 0
    T.vfxStop(p.q3fx); p.q3fx = nil
    T.play("sfx_KSante_KSanteQ3Missile_OnMissileCast", 0.8)
    ctx.hits = {}
    T.launch(ctx, { dir = ctx.dir, range = sp.dv.Range, speed = 1800, width = sp.dv.RectangleWidth / 2, height = 30, vfx = "KSante_Q3_Mis", pierce = true,
        spec = { dmg = { calc = "BaseDamage", type = "physical" }, vfx = { hit = "KSante_Q3_Tar" },
            onHit = function(T, c, e)
                if e.isGrid or not T.validTarget(e) then return end
                T.play("sfx_Ksante_KSanteQ3_hit", 0.8)
                if not e:IsBoss() then
                    local d = player.Position - e.Position
                    local len = d:Length()
                    local pull = math.min(T.lu(sp.dv.PullDistance), math.max(0, len - player.Size - e.Size))
                    if len > 1 then e.Position = T.room():GetClampedPosition(e.Position + d * (pull / len), 10) end
                end
                T.stun(e, sp.dv.StunDuration)
                if not p.ao then T.slow(e, sp.dv.SlowPercent, sp.dv.SlowDuration) end
            end } })
end

-- Path Maker: held up to 1 s (0.4 at least), unstoppable and DamageReduction% less damage taken, then a ram the
-- way he aims (100 to 450 by charge) at 1400: BaseDamage + TotalMaxHealthDamage max health (MaxMonsterDamage cap),
-- enemies knocked along and stunned 0.5-1.75 s by charge. All Out: 70% less damage, faster, +10-75% as true
-- damage, no knock-back or stun.
function KS.wRelease(T, player)
    local p, sp = KS.p(T), D.W
    local h = p.wHold
    if not h then return end
    p.wHold = nil
    T.vfxStop(h.fx); T.vfxStop(h.fx2)
    T.endBuff("pathmaker")
    T.endChannel("release")
    local r = h.rank
    local charge = math.min(1, h.f / T.frames(sp.dv.TimeToFullCharge))
    local dist = sp.dv.MinDashBase + (sp.dv.MaxDashBase - sp.dv.MinDashBase) * charge
    local dir = T.dirTo(player.Position, T.mouse())
    local to = T.room():GetClampedPosition(player.Position + dir * T.lu(dist), 10)
    local ao = p.ao ~= nil
    local stun = sp.dv.MinKnockbackDuration + (sp.dv.MaxKnockbackDuration - sp.dv.MinKnockbackDuration) * charge
    local trueFrac = sp.dv.RDamageIncreaseMin + (sp.dv.RDamageIncreaseMax - sp.dv.RDamageIncreaseMin) * charge
    local ctx = { key = "W", sp = sp, rank = r, player = player, dir = dir, hits = {} }
    T.playAction(ao and "spell2_dash_allout" or "spell2_dash", 1, dir, false)
    T.vfx(ao and "KSante_W_AO_Cas" or "KSante_W_Cas", { model = true, dir = dir })
    T.play("sfx_KSante_KSanteW_dash_cast", 0.9)
    local carried = {}
    T.dash(ctx, to, ao and sp.dv.DashSpeedAO or sp.dv.DashSpeedBase, { hitPath = true, width = 80,
        spec = { dmg = function(T, rank) return T.val(sp.dv.BaseDamage, rank) end, dmgType = "physical",
            vfx = { hit = ao and "KSante_W_AllOut_tar" or "KSante_W_tar" },
            onHit = function(T, c, e, dealt)
                if e.isGrid then return end
                dealt = (dealt or 0) + T.maxHpDamage(player, e, T.calc(sp, "TotalMaxHealthDamage", r), "physical", T.val(sp.dv.MaxMonsterDamage, r))
                T.play("sfx_KSante_KSanteW_dash_hit", 0.8)
                if ao then
                    if dealt > 0 then T.damage(player, e, dealt * trueFrac, "true") end
                elseif T.validTarget(e) then
                    T.stun(e, stun)
                    if not e:IsBoss() then carried[#carried + 1] = e end
                end
            end },
        onEnd = function(T, c, pos)
            for _, e in ipairs(carried) do   -- knocked along with him, to just past where he stopped
                if e:Exists() then e.Position = T.room():GetClampedPosition(pos + dir * T.lu(sp.dv.KnockbackDist), 10) end
            end
        end })
    T.startCd("W")
end

-- All Out: 15 s; down to 65% health, 85% of his bonus armor and magic resist gone, AttackSpeed, 20% omnivamp,
-- free abilities, upgraded Q/W/E; extra max health damage on every hit
function KS.allOut(T, player, r)
    local p, sp = KS.p(T), D.R
    local K = T.state()
    T.H.hp = math.min(T.H.hp, T.maxHp() * KS.HP_LEFT)
    p.ao = { left = T.frames(sp.dv.AllOutDuration),
             fx = { T.vfx("KSante_R_Buf_Body", { model = true, bone = "C_Buffbone_Glb_Chest_Loc", track = sp.dv.AllOutDuration }),
                    T.vfx("KSante_R_Buf_L_Weapon", { model = true, bone = "L_Blade_1", track = sp.dv.AllOutDuration }),
                    T.vfx("KSante_R_Buf_R_Weapon", { model = true, bone = "R_Blade_1", track = sp.dv.AllOutDuration }) } }
    T.vfx("KSante_R_HealthBar_Start", { model = true })
    T.play("sfx_KSante_KSanteRTransform_OnBuffActivate", 0.8)
    T.playAction("normal_toallout", 1, nil, true)
    T.buff("allout", { as = T.val(sp.dv.AttackSpeed, r), armor = -sp.dv.DefensesLost * T.bonusArmor(),
                       mr = -sp.dv.DefensesLost * T.bonusMr(), seconds = sp.dv.AllOutDuration })
    K.s.W.cd = 0
    if p.qStacks >= KS.Q_STACKS then K.s.Q.cd = 0 end
    p.qStacks, p.qLeft = 0, 0
    T.vfxStop(p.q3fx); p.q3fx = nil
    T.recache()
end
function KS.allOutEnd(T)
    local p = KS.p(T)
    if not p.ao then return end
    for _, f in ipairs(p.ao.fx) do T.vfxStop(f) end
    p.ao = nil
    T.endBuff("allout")
    T.play("sfx_KSante_KSanteRTransform_OnBuffDeactivate", 0.7)
    T.playAction("allout_tonormal", 1, nil, true)
    T.startCd("R")
    T.recache()
end
-- All Out's tackle: the enemy goes 300 the way he aims; a wall (or rock) in the way stops them there for the
-- slam-down (stunned 0.5 s, struck again for TotalDamageSlamDown); otherwise stunned 0.25 s. He lands behind them.
function KS.tackle(T, ctx)
    local sp, player, t, r = ctx.sp, ctx.player, ctx.target, ctx.rank
    local room = T.room()
    local dir = ctx.dir
    T.vfx("KSante_R_Cas", { model = true, dir = dir })
    T.play("sfx_KSante_KSanteRKnockback_dash_cast", 0.9)
    T.vo("vo_KSante_KSanteR_cast3D", 1)
    ctx.hits = {}
    T.hit(ctx, t, 1, { dmg = function(T, rank) return T.val(sp.dv.BaseDamage, rank) end, dmgType = "physical", vfx = { hit = "KSante_R_Cas_Tar" } })
    local wall = false
    local pos = t.Position
    if not t:IsBoss() then
        local step = T.lu(25)
        for i = 1, math.floor(T.lu(sp.dv.TackleRange) / step) do
            local nxt = t.Position + dir * (step * i)
            if room:GetGridCollisionAtPos(nxt) ~= GridCollisionClass.COLLISION_NONE or not room:IsPositionInRoom(nxt, 0) then wall = true; break end
            pos = nxt
        end
        t.Position = pos
    end
    if wall then
        T.vfx("KSante_R_Tar_Wall", { pos = pos })
        T.vfx("KSante_R_WallDestruction", { pos = pos + dir * T.lu(40) })
        T.play("sfx_KSante_KSanteRKnockback_wall_explosion", 0.9)
        T.play("sfx_KSante_KSanteRKnockback_wall_exit_groundslam_hit", 0.9)
        T.vfx("KSante_R_Slam_Tar", { pos = pos })
        ctx.hits = {}
        T.hit(ctx, t, 1, { dmg = { calc = "TotalDamageSlamDown", type = "physical" } })
        if T.validTarget(t) then T.knockUp(t, sp.dv.WallStunDuration) end
        T.playAction("spell4_attack", 1, dir, true)
    else
        T.vfx("KSante_R_Tar_NoWall", { pos = pos })
        if T.validTarget(t) then T.stun(t, sp.dv.NoWallStunDuration) end
        T.playAction("spell4_attack_nowall", 1, dir, true)
    end
    player.Position = room:GetClampedPosition(pos - dir * T.lu(KS.R_BEHIND), 10)
    T.stopMoving()
    T.vfx("KSante_R_Landing_Crater", { pos = player.Position })
    T.play("sfx_KSante_KSanteR_OnHitLocation", 0.8)
    KS.allOut(T, player, r)
end

local kit = T.define("ksante", {
    name = "KSante", event = "KSante",
    base = { hp = 625, hpLvl = 120, regen = 9.5, regenLvl = 1, ad = 64, adLvl = 3.5, armor = 36, armorLvl = 5.2, mr = 30, mrLvl = 2.1, ms = 330, range = 150, as = 0.688, asLvl = 0.025, windupOffset = -0.1047 },
    mana = { 320, 60, 1.4, 0.2 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle1", run = "run1", death = "death", runSpeed = 444.7,   -- run_allout's speed (feet) x skin scale; run1 has no planted foot to measure
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            allout_tonormal = 0.9, attack1 = 1.63, attack1_allout = 3.03, attack2 = 1.63,
            attack2_allout = 3.03, attack4_allout = 2.03, attack_passive = 1.63, attack_passive_allout = 2.53,
            attack_passive_torun_allout = 2.17, attack_postspell4 = 2.2, attack_toidle = 1.47, channel = 0.77,
            channel_wndup = 1.57, crit = 1.63, crit_allout = 1.87, dance_in = 1.4,
            dance_loop = 3.57, dance_torun = 1.2, dance_torun_allout = 0.5, death = 3.03,
            idle1 = 1.7, idle1_allout = 1.7, idle_in1 = 2.23, idle_in_02_allout = 2.27,
            idle_in_allout = 2.37, idlevar_01 = 2.5, idlevar_01_allout = 3.37, idlevar_02 = 3.37,
            joke_in = 1.2, joke_loop = 7.27, knockup = 1.03, ksante_attack1_02_allout = 3.03,
            ksante_joke = 5.2, laugh = 4.53, normal_toallout = 0.87, recall = 8.7,
            respawn = 3.37, run1 = 1.1, run_allout = 1.1, run_fast = 1.1,
            run_homeguard = 1.1, run_homeguard_allout = 1.1, run_in_allout = 0.97, spell1_a = 0.87,
            spell1_a_allout = 2.33, spell1_a_toidle = 1, spell1_a_torun_allout = 2.03, spell1_a_torun_l = 1.3,
            spell1_a_torun_r = 1.3, spell1_b = 0.87, spell1_b_allout = 2.33, spell1_b_toidle = 1,
            spell1_b_torun_allout = 2.07, spell1_b_torun_l = 1.3, spell1_b_torun_r = 1.3, spell1_c = 0.87,
            spell1_c_allout = 2.33, spell1_c_toidle = 1, spell1_c_torun_allout = 2, spell1_c_torun_f = 1.3,
            spell1_c_torun_l = 1.3, spell1_c_torun_r = 1.3, spell2_dash = 0.9, spell2_dash_allout = 0.37,
            spell2_enter = 0.57, spell2_enter_allout = 0.57, spell2_loop = 1.37, spell2_loop_allout = 1.47,
            spell2_torun = 1.33, spell3 = 0.37, spell3_allout = 0.37, spell3_long = 0.7,
            spell3_long_allout = 0.7, spell3_med_allout = 0.53, spell3_short = 0.2, spell3_short_allout = 0.2,
            spell3_toidle = 0.6, spell3_toidle_allout = 0.6, spell3_torun = 1.7, spell3_torun_allout = 1.7,
            spell4_a = 1.53, spell4_attack = 1.07, spell4_attack_nowall = 1.37, spell4_attack_toidle = 0.8,
            spell4_b = 1.03, spell4_dash = 1, stun = 1.7, taunt = 4.7,
            turn_0 = 0.7, turn_l = 0.7, turn_r = 0.7,
        },
        impact = { attack1 = 9, attack2 = 9, crit = 9 },   -- castFrame
    },
    attack = {
        anims = { "attack1", "attack2", "attack1", "attack2" }, crit = "crit",
        snd = { "sfx_KSante_KSanteBasicAttack", "sfx_KSante_KSanteBasicAttack2", "sfx_KSante_KSanteBasicAttack3", "sfx_KSante_KSanteBasicAttack4" },
        hit = "KSante_BA_tar", critHit = "KSante_BA_Crit_tar",
    },
    greet = "vo_KSante_Move2DFirst",
    killVo = "vo_KSante_Kill3DGeneral",
    -- Dauntless Instinct: KS.mark / KS.consume. All Out: every hit also deals MaxHealthDamagePercent max health.
    passive = {
        name = "Dauntless Instinct",
        dv = { MarkDuration = 4, RecoveryPercent = 0.8, ArmorMRMultiplier = 0.002, PassiveStartingDamage = 0.0035, MaxHealthDamagePercentBase = 0.01, MaxHealthDamageResistRatio = 0.0001, FlatDamage = 12, MarkDamagePercentMin = 0.01, MarkDamagePercentMax = 0.02 },
        calc = {
            PercentHealthDamage = function(T, v, c) return T.byLevel(v("MarkDamagePercentMin"), v("MarkDamagePercentMax")) end,
            MaxHealthDamagePercent = function(T, v, c) return v("MaxHealthDamagePercentBase") + v("MaxHealthDamageResistRatio") * T.bonusArmor() + v("MaxHealthDamageResistRatio") * T.bonusMr() end,
        },
        pct = { PercentHealthDamage = true, MaxHealthDamagePercent = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ntofo Strikes: cast time 0.45 -> 0.35 and cooldown 3.5 -> 2 with bonus armor + magic resist (to 120); All Out
    -- a third less cooldown and no slow (KS.thrust / KS.shockwave)
    Q = {
        name = "Ntofo Strikes", spell = "KSanteQ",
        kind = "custom",
        cd = 3.5, cost = 20, cast = 0.45, anim = "spell1_a", range = 465,
        snd = { cast = false, mis = false, hit = false },
        dv = { FlatDamage = { 40, 70, 100, 130, 160, 190, 220 }, RectangleWidth = 100, RectangleLength = 465, SlowPercent = 0.8, SlowDuration = 0.5, Range = 700, RecastWindow = 6, RecastLockoutAO = 1.25, KnockupDuration = 0.65, PullSpeed = 500, PullDistance = 300, KnockGrav = 30, StunDuration = 1, MaxCastTime = 0.45, MinCastTime = 0.35, MinCastTimeQ3 = 0.35, BaseCD = 3.5, MinCD = 2, RCooldownReduction = 0.3333, DefenseCapforCooldown = 120, PullSpeedMin = 110, PullSpeedMax = 600, PullDistanceMin = 100, PullDistanceMax = 400, LifetimeMax = 0.45 },
        calc = {
            BaseDamage = function(T, v, c) return v("FlatDamage") + 0.4 * T.bonusArmor() + 0.4 * T.bonusMr() end,
        },
        dmg = { calc = "BaseDamage", type = "physical" },
        fire = function(T, ctx)
            local p = KS.p(T)
            local third = p.qStacks >= KS.Q_STACKS
            local n = third and 3 or p.qStacks + 1
            T.vfx("KSante_Q_Cas_0" .. n .. (p.ao and "_AO" or ""), { model = true, dir = ctx.dir })
            T.play("sfx_KSante_KSanteQ" .. n .. "_cast", 0.9)
            if third then
                T.vo(p.ao and "vo_KSante_Spell3DQ3RActive" or "vo_KSante_KSanteQ3_cast3D", 0.4)
                KS.shockwave(T, ctx)
            else
                T.vo(p.ao and "vo_KSante_Spell3DQ1RActive" or "vo_KSante_KSanteQ_cast3D", 0.2)
                KS.thrust(T, ctx)
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Path Maker: on press he braces (KS.wRelease on letting go, at 1 s, or when the channel ends)
    W = {
        name = "Path Maker", spell = "KSanteW",
        kind = "custom", onPress = true, cdAfter = true,
        cd = { 16, 14, 13, 12, 11, 10, 12 }, cost = { 40, 45, 50, 55, 60, 65 }, cast = 0, range = 450,
        snd = { cast = "sfx_KSante_KSanteW_OnCast", mis = false, hit = false },
        dv = { BaseDamage = { 5, 45, 85, 125, 165, 205, 245 }, MaxHealthDamage = 0.08, MaxHealthDamageResistRatio = 0.0002, MaxDuration = 1, TimeToFullCharge = 0.9, DashSpeedBase = 1400, DashSpeedAO = 1800, VictimDashMod = 1.3, MinKnockbackDuration = 0.5, MaxKnockbackDuration = 1.75, KnockbackSpeed = 800, KnockbackDist = 125, KnockbackDistOnTopOfMod = 0.6, MinDashBase = 100, MaxDashBase = 450, MinDurationTOOLTIP = 0.4, AOMinDurationTOOLTIP = 0.75, HexflashBugfixLockout = 0.35, MinChargeTime = 0.4, RDamageIncreaseMin = 0.1, RDamageIncreaseMax = 0.75, MinimumMinionDamage = { 30, 80, 130, 180, 230, 280, 330 }, DamageReduction = 0.25, RDamageReduction = 0.7, MaxMonsterDamage = { 100, 180, 260, 340, 420, 500, 580 } },
        calc = {
            TotalMaxHealthDamage = function(T, v, c) return v("MaxHealthDamage") + v("MaxHealthDamageResistRatio") * T.bonusArmor() + v("MaxHealthDamageResistRatio") * T.bonusMr() end,
        },
        pct = { TotalMaxHealthDamage = true },
        fire = function(T, ctx)
            local p, sp = KS.p(T), ctx.sp
            local ao = p.ao ~= nil
            p.wHold = { f = 0, rank = ctx.rank,
                        fx = T.vfx(ao and "KSante_W_AO_Charge" or "KSante_W_Charge", { model = true, track = sp.dv.MaxDuration }),
                        fx2 = T.vfx("KSante_W_Charge_Ground", { pos = ctx.player.Position, track = sp.dv.MaxDuration }) }
            T.vfx("KSante_W_Buf", { model = true, track = sp.dv.MaxDuration })
            T.play(ao and "sfx_KSante_KSanteW_AllOut_OnCast" or "sfx_KSante_KSanteW_charging_stun_block_buffactivate", 0.8)
            T.vo(ao and "vo_KSante_Spell3DWRActive" or "vo_KSante_Spell3DWCast", 0.3)
            T.buff("pathmaker", { dr = ao and sp.dv.RDamageReduction or sp.dv.DamageReduction, seconds = sp.dv.MaxDuration + 0.1 })
            T.stopMoving()
            T.channel{ key = "W", seconds = sp.dv.MaxDuration, lock = true, anim = ao and "spell2_loop_allout" or "spell2_loop", face = ctx.dir,
                onEnd = function(T, ch, reason) if not reason then KS.wRelease(T, T.player()) end end }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Footwork: a dash to a point within 250 (400 All Out) at 550 + his move speed (1250 + All Out), and a
    -- TotalShield shield for 2 s. All Out: half the cooldown.
    E = {
        name = "Footwork", spell = "KSanteE",
        kind = "custom",
        cd = { 10, 10, 9.5, 9, 8.5, 8, 8 }, cost = { 45, 50, 55, 60, 65, 70 }, cast = 0, anim = "spell3", range = KS.E_RANGE,
        snd = { cast = "sfx_KSante_KSanteE_cast", mis = false, hit = false },
        dv = { DashDistance = 550, TargetingForgiveness = 150, ShieldDuration = 2, FreeTargetRangeBase = 250, FreeTargetSpeedBase = 550, AllySpeedBase = 1100, FreeTargetRangeAO = 400, FreeTargetSpeedAO = 1250, AllySpeedAO = 1400, ShieldBaseAmountFast = { 27.5, 70, 112.5, 155, 197.5, 240, 282.5 }, DashArrivial = 500, ShieldHealthRatio = 0.135, CooldownModAO = 0.5 },
        calc = {
            TotalShield = function(T, v, c) return v("ShieldBaseAmountFast") + v("ShieldHealthRatio") * T.bonusHp() end,
        },
        fire = function(T, ctx)
            local p, sp, player = KS.p(T), ctx.sp, ctx.player
            local to = ctx.point
            if to:Distance(player.Position) < T.lu(50) then to = player.Position + ctx.dir * T.lu(sp.range) end
            to = T.room():GetClampedPosition(to, 10)
            T.vfx("KSante_E_Dash_Smoke", { model = true, dir = ctx.dir })
            T.vfx("KSante_E_Ground_Slide", { pos = player.Position, dir = ctx.dir })
            T.shield(T.calc(sp, "TotalShield", ctx.rank), sp.dv.ShieldDuration)
            T.vfx("KSante_E_Shield", { model = true, track = sp.dv.ShieldDuration })
            T.play("sfx_KSante_KSanteEShield_OnBuffActivate", 0.7)
            T.dash(ctx, to, (p.ao and sp.dv.FreeTargetSpeedAO or sp.dv.FreeTargetSpeedBase) + T.ms())
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- All Out: on an enemy within 350, after 0.4 s (KS.tackle, then KS.allOut for 15 s; the cooldown starts after)
    R = {
        name = "All Out", spell = "KSanteR",
        kind = "target", cdAfter = true,
        cd = { 120, 120, 100, 80, 80, 80, 80 }, cost = 100, cast = 0.4, anim = "spell4_a", range = 350,
        snd = { cast = "sfx_KSante_KSanteR_cast", mis = false, hit = false },
        dv = { AllOutDuration = 15, BaseDamage = { 45, 80, 115, 150, 185, 220, 255 }, SlamDownStrikeDamage = { 45, 80, 115, 150, 185, 220, 255 }, WallStunDuration = 0.5, NoWallStunDuration = 0.25, MaxSuppressTime = 10, TackleRange = 300, TackleSpeed = 2000, CarrySpeed = 1000, MaxWallCarry = 25000, MaxWallCarrySR = 5000, WallCheckDist = -25, KSanteLandingOffset = 250, WallBuffer = 350, HealthLost = 0.35, DefensesLost = 0.85, Omnivamp = 0.2, AttackSpeed = { 0.2, 0.4, 0.6, 0.8, 1, 1.2, 1.4 }, ArmorPenPercent = 0.5, KsanteArrivesFirstBySec = 1, AfterImageArrivesFirstBySec = 0.2, ManaRegenPercent = 5, KnockGrav = 14, TimeToLast = 0.18, TackleRangeOverstatedNoWall = 3000, CarrySpeedUnderstatedNoWall = 1600, CarrySpeedNoWall = 800, KsanteAnimLockWall = 1, DistanceTriggerFasterCarrySpeed = 1400, FasterCarrySpeed = 1500, AuraOffset = 200, LingeringPerceptionPostStun = 1.5, WallLookAhead = 100, VfxInWallPerDistance = 200, AnimationDashTime = 0.3, DistanceRatioMin = 600, DistanceRatioMax = 2000, CarrySpeedRatioMin = 900, CarrySpeedRatioMax = 1700, CameraHoldRatioMin = 0.2, CameraHoldRatioMax = 0.7, InitialAnimHoldMax = 0.27, CastTime = 0.35, WallBufferFailCase = 100, VictimCameraZoomMin = 0.5, VictimCameraZoomMax = 0.8 },
        calc = {
            TotalDamageSlamDown = function(T, v, c) return v("SlamDownStrikeDamage") + 0.05 * T.bonusHp() end,
        },
        fire = function(T, ctx) KS.tackle(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K)
            if not KS.COST then KS.COST = { Q = D.Q.cost, W = D.W.cost, E = D.E.cost } end
            K.p = { marks = {}, qStacks = 0, qLeft = 0 }
        end,
        tick = function(T, player)
            local p, sp = KS.p(T), D.Q
            local ao = p.ao ~= nil
            -- Ntofo Strikes' cast time and cooldown from his resists; free abilities while All Out
            local res = KS.res(T)
            sp.cast = sp.dv.MaxCastTime - (sp.dv.MaxCastTime - sp.dv.MinCastTime) * res
            sp.cd = (sp.dv.BaseCD - (sp.dv.BaseCD - sp.dv.MinCD) * res) * (ao and (1 - sp.dv.RCooldownReduction) or 1)
            local third = p.qStacks >= KS.Q_STACKS
            sp.anim = (third and "spell1_c" or (p.qStacks == 1 and "spell1_b" or "spell1_a")) .. (ao and "_allout" or "")
            for _, k in ipairs({ "Q", "W", "E" }) do D[k].cost = ao and 0 or KS.COST[k] end
            D.E.range = ao and KS.E_RANGE_AO or KS.E_RANGE
            D.E.anim = ao and "spell3_allout" or "spell3"
            if p.qLeft > 0 then
                p.qLeft = p.qLeft - 1
                if p.qLeft == 0 then
                    p.qStacks = 0
                    if p.q3fx then T.vfxStop(p.q3fx); p.q3fx = nil; T.play("sfx_KSante_KSanteQ3_ready_buffdeactivate", 0.5) end
                end
            end
            for h, m in pairs(p.marks) do
                if T.frame() >= m.till or not m.e:Exists() then p.marks[h] = nil end
            end
            local h = p.wHold
            if h then
                h.f = h.f + 1
                if h.f >= T.frames(D.W.dv.MinChargeTime) and not Input.IsButtonPressed(T.KEYS.W, player.ControllerIndex) then
                    KS.wRelease(T, player)
                end
            end
            if p.ao then
                p.ao.left = p.ao.left - 1
                if p.ao.left <= 0 then KS.allOutEnd(T) end
            end
        end,
        onCast = function(T, ctx)
            if ctx.key == "E" and KS.ao(T) then
                local s = T.state().s.E
                s.cd = math.floor(s.cd * D.E.dv.CooldownModAO)
            end
        end,
        onSpellHit = function(T, ctx, e) KS.mark(T, e) end,
        onAutoHit = function(T, player, t) if not t.isGrid then KS.consume(T, player, t) end end,
        -- All Out: every hit also takes MaxHealthDamagePercent of their max health; 20% omnivamp
        dealing = function(T, e, dmg, kind)
            local p = KS.p(T)
            if not p.ao or p.extra then return end
            p.extra = true
            local more = T.maxHpDamage(T.player(), e, T.calc(D.passive, "MaxHealthDamagePercent", 1), "physical")
            p.extra = nil
            T.heal(T.player(), (dmg + (more or 0)) * D.R.dv.Omnivamp)
        end,
        attackAnim = function(T, n, player, t)
            local p = KS.p(T)
            local m = not t.isGrid and p.marks[GetPtrHash(t)]
            if m then return p.ao and "attack_passive_allout" or "attack_passive", "sfx_KSante_KSantePAttack" end
            if p.ao then if n % 2 == 1 then return "attack1_allout", "sfx_KSante_KSanteBasicAttack" end; return "attack2_allout", "sfx_KSante_KSanteBasicAttack2" end
        end,
        locomotion = function(T, moving)
            if KS.ao(T) then return moving and "run_allout" or "idle1_allout", 444.7 end
        end,
        newRoom = function(T)
            local p = KS.p(T)
            p.marks = {}
            if p.wHold then KS.wRelease(T, T.player()) end
        end,
    },
}) D = kit.def
