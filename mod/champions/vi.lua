-- Vi. Numbers from ../reference/league/vi (scripts/champ_info.py vi), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...


local D

local VI = {}
VI.Q_GROW = 1.25                          -- mCastRangeGrowthDuration: range, speed and damage build over 1.25 s
VI.Q_HOLD = 4                             -- wiki: the charge cancels after 4 s
VI.Q_SPEED_MIN, VI.Q_SPEED_MAX = 1450, 1540   -- wiki dash speed by charge
VI.Q_KNOCK = 250                          -- guess: how far a champion she stops on is knocked back
VI.E_CONE, VI.E_ANGLE = 350, 70           -- ViEArea: a 350 cone behind the target, 35 degrees to each side
VI.R_ACCEL, VI.R_MAX = 1000, 1800         -- guess: R speeds up from 800 by 1000/s up to 1800 ("increases with time")
VI.R_SIDE = 350                           -- wiki: others knocked aside 350
VI.R_GRAB, VI.R_LAND = 1.05, 0.75         -- wiki: the grab lasts 1.05 s, the damage lands 0.75 s in

-- Blast Shield: her next ability hit shields her for 10% max health
function VI.shield(T)
    local p = T.state().p
    if p.pCd > 0 then return end
    p.pCd = T.frames(T.calc(D.passive, "ShieldCooldown", 1))
    T.shield(T.calc(D.passive, "TotalShield", 1), D.passive.dv.ShieldDuration)
    T.vfxStop(p.readyFx); p.readyFx = nil
    T.vfx("Vi_Passive_Shield", { model = true, track = D.passive.dv.ShieldDuration })
    T.play("sfx_Vi_ViPassiveBuff_OnBuffActivate", 0.6)
end

-- Vault Breaker's release
function VI.release(T, player)
    local p = T.state().p
    local q = p.q
    if not q then return end
    p.q = nil
    T.vfxStop(q.fx); T.vfxStop(q.fx2)
    T.recache()
    T.startCd("Q")
    local sp = D.Q
    local f = math.min(1, q.f / T.frames(VI.Q_GROW))
    local dir = T.mouse() - player.Position
    dir = dir:Length() > 0.5 and dir:Normalized() or Vector(1, 0)
    local dist = sp.dv.MinDashRange + sp.dv.ExtraDashRangeAtMaxCharge * f
    local dmg = T.calc(sp, "TotalDamage", q.rank) * (1 + (sp.dv.MaxDamageMult - 1) * f)
    local ctx = { key = "Q", sp = sp, rank = q.rank, player = player, dir = dir, hits = {} }
    T.play("sfx_Vi_ViQMissile_OnMissileLaunch", 0.8)
    T.vo("vo_Vi_Spell3DQ2Cast", 0.6)
    T.playAction("vi_spell1_run", 1, dir, false)
    local fist = T.vfx("Vi_Q_Mis", { model = true, track = 1 })
    T.dash(ctx, player.Position + dir * T.lu(dist), VI.Q_SPEED_MIN + (VI.Q_SPEED_MAX - VI.Q_SPEED_MIN) * f, {
        hitPath = true, width = sp.width * 2,
        spec = { dmg = function() return dmg end, dmgType = "physical", vfx = { hit = "Vi_Q_Tar" },
            onHit = function(T, c, e)
                if e.isGrid then return end
                local champ = T.isChampion(e)
                T.play(champ and "sfx_Vi_ViQ_hit_champ" or "sfx_Vi_ViQ_hit_minion", 0.7)
                if not champ then T.vfx("Vi_Q_Minion_tar", { follow = e, height = T.midHeight(e) }) end
                T.knockback(e, player.Position - dir * T.lu(40), champ and VI.Q_KNOCK or VI.Q_KNOCK * 0.5)
                VI.shield(T)
                VI.dent(T, player, e)
                local ds = T.state().dash
                if champ and ds and ds.ctx == c then ds.left = 0 end
            end },
        onEnd = function(T) T.vfxStop(fist); T.vfx("Vi_Q_Fist_Shockwave_L", { pos = player.Position, dir = dir }) end })
end

-- Denting Blows: a stack per hit (4 s); the third on the same enemy bursts it
function VI.dent(T, player, e)
    local r = T.rank("W")
    if r < 1 or e.isGrid or not T.validTarget(e) then return end
    local p = T.state().p
    local h = GetPtrHash(e)
    local s = p.dents[h]
    if not s then s = { e = e, n = 0 }; p.dents[h] = s end
    s.left = T.frames(D.W.dv.MarkerBuffDuration)
    s.n = s.n + 1
    T.vfxStop(s.fx)
    local champ = T.isChampion(e)
    if s.n <= D.W.dv.StacksBeforeEffect then
        s.fx = T.vfx((champ and "Vi_ArmorShred_Hit_" or "Vi_ArmorShred_Hit_Minion_") .. s.n, { follow = e, height = T.midHeight(e), track = D.W.dv.MarkerBuffDuration })
        return
    end
    p.dents[h] = nil
    local frac = T.calc(D.W, "TotalDamageTooltip", r)
    T.maxHpDamage(player, e, frac, "physical", D.W.dv.MonsterDamageCap)
    T.vfx(champ and "Vi_ArmorShred" or "Vi_ArmorShred_Minion", { follow = e, height = T.midHeight(e) })
    T.play(champ and "sfx_Vi_ViWBuff_hit_champ" or "sfx_Vi_ViWBuff_hit_minion", 0.7)
    T.buff("W", { as = T.val(D.W.dv.AttackSpeed, r) / 100, seconds = D.W.dv.SharedBuffsDuration })
    T.vfxStop(p.asFx)
    p.asFx = T.vfx("Vi_Attack_Speed_Buff", { model = true, track = D.W.dv.SharedBuffsDuration })
    p.pCd = math.max(0, p.pCd - T.frames(D.passive.dv.CDReductionOn3Hit))
end

local kit = T.define("vi", {
    base = { hp = 655, hpLvl = 105, regen = 10, regenLvl = 1, ad = 61, adLvl = 3.9, armor = 30, armorLvl = 4.7, mr = 32, mrLvl = 2.05, ms = 340, range = 125, as = 0.644, asLvl = 0.02, windupOffset = 0 },
    mana = { 295, 65, 1.6, 0.13 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "vi_idle1", run = "vi_run1", death = "vi_death", runSpeed = 330.8,   -- the run clip's own speed (feet) x skin scale
        len = {
            vi_attack1 = 1.67, vi_attack2 = 1.17, vi_attack3 = 1.67, vi_attack_afterult = 1.17,
            vi_channel = 2, vi_channel_windup = 1, vi_crit = 1.67, vi_dance = 7.77,
            vi_dance_in = 1.37, vi_death = 3.2, vi_idle1 = 1.37, vi_idle1_in_b = 4.53,
            vi_idle1_in_c = 4.37, vi_idle2 = 4.5, vi_idle_in = 3.03, vi_joke = 11.97,
            vi_joke2 = 6.47, vi_laugh = 3.8, vi_recall = 9.7, vi_run1 = 0.9,
            vi_run1_in = 0.9, vi_run2 = 1.23, vi_run2_in = 1.23, vi_spell1 = 1.67,
            vi_spell1_idle = 0.93, vi_spell1_idleintro = 2, vi_spell1_run = 1.23, vi_spell2 = 1.7,
            vi_spell2_a = 1.7, vi_spell3 = 1.7, vi_spell4 = 0.67, vi_spell4_hit = 0.97,
            vi_spell4_run = 1.03, vi_stunned = 2, vi_taunt = 7.43,
        },
        impact = { vi_attack1 = 8, vi_attack2 = 8, vi_attack3 = 8, vi_crit = 8, vi_spell2 = 8 },   -- castFrame (attack1's; the rest assumed alike)
    },
    attack = {
        anims = { "vi_attack1", "vi_attack2", "vi_attack3" }, crit = "vi_crit",
        snd = { "sfx_Vi_ViBasicAttack", "sfx_Vi_ViBasicAttack2", "sfx_Vi_ViBasicAttack3" },
        hit = "Vi_BA_Tar",
    },
    greet = "vo_Vi_Move2DStandard",
    killVo = "vo_Vi_Laugh3DGeneral",
    -- Blast Shield: her next ability hit shields her for TotalShield (10% max health) for 3 s; ShieldCooldown 16 to 12 s
    -- by level, 4 s less each time Denting Blows bursts
    passive = {
        name = "Blast Shield",
        dv = { ShieldDuration = 3, CDReductionOn3Hit = 4 },
        calc = {
            TotalShield = function(T, v, c) return 0.1 * T.maxHp() end,
            ShieldCooldown = function(T, v, c) return T.breakpoints(16, -0.5, { { 10, 0, 0 }, { 19, 0, -6 } }) end,
        },
        cd = function(T) return T.state().p.pCd or 0 end,
        cdTotal = function(T) return T.frames(T.calc(D.passive, "ShieldCooldown", 1)) end,
        ready = function(T) return (T.state().p.pCd or 0) <= 0 end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Vault Breaker: hold Q to charge (15% slower, up to 4 s, then it cancels for half the mana); release to dash 250 to
    -- 725 (over the first 1.25 s) for TotalDamage up to x2.5 physical to all in the way. She stops on a champion and
    -- knocks it back. A held key; quick-cast releases at once.
    Q = {
        name = "Vault Breaker", spell = "ViQ",
        kind = "self", cdAfter = true,
        cd = { 12, 12, 10.5, 9, 7.5, 6, 6 }, cost = { 50, 60, 70, 80, 90, 80 }, anim = "vi_spell1", range = 725, width = 55,
        dv = { KnockbackDuration = 0.75, MinDamage = { 20, 40, 60, 80, 100, 120, 140 }, MaxDamageMult = 2.5, MinionDamageMult = 1, MinDashRange = 250, ExtraDashRangeAtMaxCharge = 475, DashWallCheating = 50, ADRatio = 0.6, CanceledRefundTime = 3, ManaRefundPercent = 0.5, SelfSlow = 15, ChargeDuration = 6, VFXChargeDuration = 5, Effect4Amount = 15, Effect5Amount = 6, Effect6Amount = 5 },
        calc = {
            TotalDamage = function(T, v, c) return v("MinDamage") + v("ADRatio") * T.bonusAd() end,
            MaxDamageTooltip = function(T, v, c) return (c("TotalDamage")) * (v("MaxDamageMult")) end,
        },
        snd = { cast = "sfx_Vi_ViQ_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local p = T.state().p
            p.q = { rank = ctx.rank, f = 0, cost = T.val(ctx.sp.cost, ctx.rank),
                    fx = T.vfx("Vi_Q_Channel_01", { model = true, track = VI.Q_HOLD }),
                    fx2 = T.vfx("Vi_Q_Channel_L", { model = true, track = VI.Q_HOLD }) }
            T.play("sfx_Vi_ViQVFX_OnBuffActivate", 0.6)
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Denting Blows: every third attack or Vault Breaker hit on the same enemy (stacks last 4 s) deals TotalDamageTooltip
    -- of its max health physical (300 cap on non-champions) and gives AttackSpeed% attack speed for 4 s. Armor
    -- shred skipped. Passive only: W does nothing when pressed.
    W = {
        name = "Denting Blows", spell = "ViW",
        kind = "self",
        cd = 0, cost = 0,
        dv = { ADCoefficient = 0.035, MaxHealthDamage = { 3, 4, 5, 6, 7, 8, 9 }, SharedBuffsDuration = 4, AttackSpeed = { 25, 30, 35, 40, 45, 50, 55 }, ShredAmount = 20, MonsterDamageCap = 300, MarkerBuffDuration = 4, StacksBeforeEffect = 2 },
        calc = {
            TotalDamageTooltip = function(T, v, c) return (v("MaxHealthDamage") + v("ADCoefficient") * T.bonusAd()) * (0.01) end,
        },
        pct = { TotalDamageTooltip = true },
        canCast = function() return false end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Relentless Force: two charges (recharge AmmoRechargeTime, 1 s between). Her next attack within 6 s (+50 range)
    -- deals TotalDamageTooltip physical to the target (in place of the attack's own) and to enemies in a cone behind it.
    E = {
        name = "Relentless Force", spell = "ViE",
        kind = "self",
        cd = 1, cost = { 26, 32, 38, 44, 50, 50 }, cast = 0, charges = 2, chargeCd = "AmmoRechargeTime",
        dv = { ADRatio = 1.1, BaseDamage = { -15, 10, 35, 60, 85, 110, 135 }, BonusRange = 50, AttackBuffDuration = 6, StaticCooldown = 1, Effect3Amount = 50, Effect4Amount = 1.5, Effect5Amount = 6, Effect6Amount = 1, AmmoRechargeTime = { 12, 12, 11, 10, 9, 8, 8 } },
        calc = {
            TotalDamageTooltip = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.totalAd() + 1 * T.ap() end,
            AmmoRechargeTime = function(T, v, c) return ({ 12, 12, 11, 10, 9, 8 })[T.rank("E") + 1] or 8 end,   -- wiki
        },
        snd = { cast = "sfx_Vi_ViE_OnCast", mis = false, hit = false },
        empower = {
            seconds = 6, range = 50, anim = "vi_spell2", snd = "sfx_Vi_ViEAttack",
            dmg = function(T, rank, ctx, e) return math.max(0, T.calc(D.E, "TotalDamageTooltip", rank) - T.totalAd()) end, dmgType = "physical",
            vfx = { hit = "Vi_E_Tar" },
            onHit = function(T, ctx, t)
                local player = ctx.player
                local dir = T.dirTo(player.Position, t.Position)
                T.vfx("Vi_E_Shockwave_tar", { pos = t.Position, dir = dir })
                T.play("sfx_Vi_ViEAttack_missilelaunch", 0.6)
                local full = T.calc(D.E, "TotalDamageTooltip", ctx.rank)
                for _, e in ipairs(T.inCone(t.Position, dir, VI.E_CONE, VI.E_ANGLE)) do
                    if not e.isGrid and e.Index ~= t.Index then
                        T.damage(player, e, full, "physical")
                        T.vfx(T.isChampion(e) and "Vi_E_Tar" or "Vi_E_Minion_tar", { follow = e, height = T.midHeight(e) })
                    end
                end
                VI.shield(T)
                local p = T.state().p
                T.vfxStop(p.eFx); T.vfxStop(p.eFx2); p.eFx, p.eFx2 = nil, nil
            end,
        },
        fire = function(T, ctx)
            local p = T.state().p
            T.vfx("Vi_E_Cas", { model = true })
            T.vfxStop(p.eFx); T.vfxStop(p.eFx2)
            p.eFx = T.vfx("Vi_E_activate_hands_L", { model = true, track = 6 })
            p.eFx2 = T.vfx("Vi_E_activate_hands_R", { model = true, track = 6 })
            T.play("sfx_Vi_ViE_OnBuffActivate", 0.6)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Cease and Desist: she runs down an enemy within 800 (from 800 speed, faster as she goes), unstoppable; others in
    -- the way take Damage, are knocked aside 350 and stunned 0.75 s. At the target: a 1.3 s knock-up, Damage 0.75 s in.
    R = {
        name = "Cease and Desist", spell = "ViR",
        kind = "target",
        cd = { 140, 140, 115, 90, 90, 90, 90 }, cost = 100, cast = 0.25, anim = "vi_spell4", range = 800, width = 50,
        vfx = { cast = "Vi_R_Cas_start", hit = "Vi_R_DunkTarget_tar" },
        dv = { RBaseSpeed = 800, RStunDuration = 1.3, RBaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, SecondaryTargetDamageMultiplier = 1, SecondaryTargetKnockbackDistance = 350, SecondaryTargetStunDuration = 0.75, SecondaryTargetKnockbackDuration = 0.25, RBonusADRatio = 0.9 },
        calc = {
            Damage = function(T, v, c) return v("RBaseDamage") + v("RBonusADRatio") * T.bonusAd() end,
            SecondaryTargetDamage = function(T, v, c) return (c("Damage")) * (v("SecondaryTargetDamageMultiplier")) end,
        },
        dmg = { calc = "Damage", type = "physical" },
        snd = { cast = "sfx_Vi_ViR_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local e, sp, player = ctx.target, ctx.sp, ctx.player
            if not T.validTarget(e) then return end
            local p = T.state().p
            local mark = T.vfx("Vi_R_target_Indicator", { follow = e, height = T.midHeight(e), track = 3 })
            local run = T.vfx("Vi_R_Run", { model = true, track = 3 })
            T.play("sfx_Vi_ViRTarget_buffactivate", 0.6)
            T.play("sfx_Vi_ViR_buffactivate_loop", 0.5)
            p.rSpeed = sp.dv.RBaseSpeed
            T.playAction("vi_spell4_run", 1, ctx.dir, false)
            local side = { key = "R", sp = sp, rank = ctx.rank, player = player, dir = ctx.dir, hits = {} }
            p.rSide = side
            T.dash(ctx, e.Position, sp.dv.RBaseSpeed, { target = e, hitPath = true, width = 80,
                spec = { dmg = { calc = "SecondaryTargetDamage", type = "physical" }, vfx = { hit = "Vi_R_Knockback_tar" },
                    snd = { hit = "sfx_Vi_ViRKnockback_OnBuffActivate" },
                    onHit = function(T, c, x)
                        if x.isGrid or x.Index == e.Index then return end
                        local d = T.state().dash
                        local fwd = d and d.dir or c.dir
                        local perp = Vector(-fwd.Y, fwd.X)
                        if (x.Position - player.Position):Dot(perp) < 0 then perp = perp * -1 end
                        T.knockback(x, x.Position - perp * T.lu(40), sp.dv.SecondaryTargetKnockbackDistance)
                        if T.validTarget(x) then T.stun(x, sp.dv.SecondaryTargetStunDuration) end
                    end },
                onEnd = function(T, c)
                    T.vfxStop(mark); T.vfxStop(run)
                    p.rSpeed = nil
                    if not T.validTarget(e) then return end
                    T.vfx("Vi_R_Jump", { model = true })
                    T.play("sfx_Vi_ViRDunkTarget_buffactivate", 0.7)
                    T.play("sfx_Vi_ViRDunkTarget_spin", 0.6)
                    T.knockUp(e, sp.dv.RStunDuration)
                    p.grab = { ctx = c, e = e, t = 0 }
                    T.channel({ key = "R", seconds = VI.R_GRAB, anim = "vi_spell4_hit", once = true, lock = true,
                        onEnd = function(T) p.grab = nil end })
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { pCd = 0, dents = {} } end,
        speedMult = function(T) return T.state().p.q and (1 - D.Q.dv.SelfSlow / 100) or 1 end,
        noCast = function(T) return T.state().p.q ~= nil end,
        noAttack = function(T) return T.state().p.q ~= nil end,
        onAutoHit = function(T, player, t) VI.dent(T, player, t) end,
        onSpellHit = function(T, ctx, e)
            if e.isGrid or ctx.key == "R" then return end
            VI.shield(T)
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.pCd > 0 then p.pCd = p.pCd - 1 end
            if p.pCd <= 0 and not p.readyFx then
                p.readyFx = T.vfx("Vi_Passive_Ready", { model = true, track = 3600 })
                T.play("sfx_Vi_ViPassiveReady_buffactivate", 0.4)
            end
            local q = p.q
            if q then
                q.f = q.f + 1
                if q.f == T.frames(VI.Q_GROW) then T.vfx("Vi_Q_Channel_02", { model = true, track = VI.Q_HOLD - VI.Q_GROW }) end
                if not Input.IsButtonPressed(T.KEYS.Q, player.ControllerIndex) then VI.release(T, player)
                elseif q.f >= T.frames(VI.Q_HOLD) then   -- held too long: cancelled, half the mana back
                    p.q = nil
                    T.vfxStop(q.fx); T.vfxStop(q.fx2)
                    T.vfx("Vi_Q_Expire", { model = true })
                    T.play("sfx_Vi_ViQ_OnBuffDeactivate", 0.7)
                    T.startCd("Q")
                    T.restoreMana(q.cost * D.Q.dv.ManaRefundPercent)
                    T.recache()
                end
            end
            if p.rSpeed then   -- Cease and Desist speeds up as she runs
                local ds = T.state().dash
                p.rSpeed = math.min(VI.R_MAX, p.rSpeed + VI.R_ACCEL / T.FPS)
                if ds then ds.speed = T.perFrame(p.rSpeed) end
            end
            local g = p.grab
            if g then
                g.t = g.t + 1
                if g.t == T.frames(VI.R_LAND) and T.validTarget(g.e) then
                    g.ctx.hits = {}
                    T.hit(g.ctx, g.e)
                    T.vfx("Vi_R_Land", { pos = g.e.Position })
                    T.play("sfx_Vi_ViRDunkTarget_land", 0.9)
                end
            end
            for h, s in pairs(p.dents) do
                s.left = s.left - 1
                if s.left <= 0 or not T.validTarget(s.e) then T.vfxStop(s.fx); p.dents[h] = nil end
            end
            if p.asFx and not T.hasBuff("W") then T.vfxStop(p.asFx); p.asFx = nil end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, s in pairs(p.dents) do T.vfxStop(s.fx) end
            p.dents, p.grab, p.rSpeed = {}, nil, nil
            T.vfxStop(p.readyFx); p.readyFx = nil
        end,
    },
}) D = kit.def
