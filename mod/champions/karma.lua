-- Karma. Numbers from ../reference/league/karma (scripts/champ_info.py karma), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local KA = {}
KA.Q_RANGE, KA.Q_SPEED, KA.Q_W, KA.QM_W = 950, 1700, 60, 80   -- KarmaQMissile / KarmaQMissileMantra
KA.Q_RADIUS = 280                                           -- wiki: the blast and Mantra's field
KA.MANTRA_SECS = 8                                          -- Mantra's tooltip: her next ability within 8 seconds
KA.REFUND = 4                                               -- Gathering Fire (SpellMantraRefund)

-- Gathering Fire: once per cast, damaging a champion takes 4 s off Mantra
function KA.refund(T, c, e)
    if c.refunded or not T.isChampion(e) then return end
    c.refunded = true
    local st = T.state().s.R
    if st.cd > 0 then
        st.cd = math.max(0, st.cd - T.frames(KA.REFUND))
        T.vfx("Karma_P_refresh", { model = true })
    end
end
-- Mantra: the next Q, W or E is empowered (consumed here)
function KA.useMantra(T)
    local p = T.state().p
    if p.mantra <= 0 then return false end
    p.mantra = 0
    if p.mFx then T.vfxStop(p.mFx); p.mFx = nil end
    if p.mFx2 then T.vfxStop(p.mFx2); p.mFx2 = nil end
    return true
end
function KA.rRank(T) return math.max(1, T.rank("R")) end

-- Inner Flame: the blast where the missile struck
function KA.blast(T, player, c, pos, mantra)
    local sp, r = D.Q, c.rank
    T.vfx(mantra and "Karma_Q_impact_R_01" or "Karma_Q_impact", { pos = pos })
    T.play(mantra and "sfx_Karma_KarmaQMissileMantra_hit" or "sfx_Karma_KarmaQMissile_hit", 0.9)
    local dmg = T.calc(sp, "TotalDamage", r) + (mantra and T.calc(D.R, "RQImpactDamage", KA.rRank(T)) or 0)
    for _, e in ipairs(T.enemiesNear(pos, T.lu(KA.Q_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, dmg, "magic", true)
            KA.refund(T, c, e)
            T.vfx("Karma_Q_unit_tar", { follow = e, height = T.midHeight(e) })
            if T.validTarget(e) then T.slow(e, -sp.dv.SlowAmount, sp.dv.SlowDuration) end
        end
    end
end
-- Soulflare's field: Slows RQSlow while it lasts, then explodes for RQFieldDamage
function KA.field(T, player, c, pos)
    local p = T.state().p
    p.fields[#p.fields + 1] = { pos = pos, c = c, left = T.frames(D.R.dv.RQSlowDuration), rank = KA.rRank(T),
        fx = T.vfx("Karma_Q_impact_red_R_01", { pos = pos, track = D.R.dv.RQSlowDuration }) }
end
function KA.fieldTick(T, player, f)
    f.left = f.left - 1
    local rs = D.R
    if f.left % 6 == 0 then
        for _, e in ipairs(T.enemiesNear(f.pos, T.lu(KA.Q_RADIUS))) do
            if not e.isGrid and T.validTarget(e) then T.slow(e, -rs.dv.RQSlow, 0.25) end
        end
    end
    if f.left > 0 then return false end
    T.vfxStop(f.fx)
    T.vfx("Karma_Q_impact_R_02", { pos = f.pos })
    T.play("sfx_Karma_KarmaQMissileMantra_hit", 0.8)
    for _, e in ipairs(T.enemiesNear(f.pos, T.lu(KA.Q_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(rs, "RQFieldDamage", f.rank), "magic", true)
            KA.refund(T, f.c, e)
            if T.validTarget(e) then T.slow(e, -rs.dv.RQSlow, rs.dv.RQSlowDuration) end
        end
    end
    return true
end

-- Focused Resolve's heal (Mantra): RWHealAmount of her missing health
function KA.wHeal(T, player, n)
    local amt = math.max(0, T.maxHp() - T.H.hp) * T.calc(D.R, "RWHealAmount", KA.rRank(T))
    if amt > 0 then T.heal(player, amt) end
    T.vfx(n == 1 and "Karma_W_heal_01" or "Karma_W_heal_02", { model = true })
end

local kit = T.define("karma", {
    base = { hp = 630, hpLvl = 109, regen = 5.5, regenLvl = 0.55, ad = 49, adLvl = 3, armor = 28, armorLvl = 5, mr = 30, mrLvl = 1.3, ms = 335, range = 525, as = 0.625, asLvl = 0.023, windupOffset = -0.1385 },
    mana = { 374, 40, 2.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "karma_2012_idle1", run = "karma_fast_run", death = "karma_2012_death", runSpeed = 351.3,   -- the run clip's own speed (feet) x skin scale
        len = {
            karma_2012_attack1 = 1.7, karma_2012_attack2 = 1.7, karma_2012_channel = 1, karma_2012_channel_windup = 1,
            karma_2012_dance = 0.7, karma_2012_dance_loop = 12.37, karma_2012_death = 2.87, karma_2012_diskspin = 0.37,
            karma_2012_idle1 = 3, karma_2012_idle2 = 4.17, karma_2012_idle_enter = 4.7, karma_2012_joke = 5.67,
            karma_2012_laugh = 3, karma_2012_recall = 8.87, karma_2012_run = 2.03, karma_2012_spell1 = 1.03,
            karma_2012_spell2 = 1.03, karma_2012_spell3 = 1.03, karma_2012_taunt = 6.53, karma_fast_run = 0.83,
        },
        impact = { karma_2012_attack1 = 7.75, karma_2012_attack2 = 7.75 },   -- castFrame
    },
    attack = {
        anims = { "karma_2012_attack1", "karma_2012_attack2" }, crit = "karma_2012_attack1",
        snd = { "sfx_Karma_KarmaBasicAttack", "sfx_Karma_KarmaBasicAttack2" },
        missile = { vfx = "Karma_BA_mis", speed = 1500 },
        hit = "Karma_BA_Tar", critHit = "Karma_BA_Crit_Tar",
    },
    greet = "vo_Karma_Move2DStandard",
    killVo = "vo_Karma_Laugh3DGeneral",
    -- Gathering Fire: KA.refund (her abilities' champion hits take 4 s off Mantra); Mantra's first rank is free
    passive = {
        name = "Gathering Fire",
        calc = {
            SpellMantraRefund = function(T, v, c) return KA.REFUND end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Inner Flame: a missile (950 at 1700, 60 wide) that bursts on the first enemy in KA.Q_RADIUS; Mantra (Soulflare):
    -- 80 wide, RQImpactDamage more, and a field where it stops (an enemy or the end of its range)
    Q = {
        name = "Inner Flame", spell = "KarmaQ",
        kind = "custom",
        cd = { 9, 9, 8, 7, 6, 5, 5 }, cost = { 40, 50, 60, 70, 80, 80 }, cast = 0.25, anim = "karma_2012_spell1", range = KA.Q_RANGE, width = KA.Q_W,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Karma_KarmaQ_cast3D",
        dv = { BaseDamage = { 10, 60, 110, 160, 210, 260, 310 }, APRatio = 0.7, SlowAmount = -0.4, SlowDuration = 1.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            RQImpactDamage = function(T, v, c) return T.calc(D.R, "RQImpactDamage", KA.rRank(T)) end,
            RQFieldDamage = function(T, v, c) return T.calc(D.R, "RQFieldDamage", KA.rRank(T)) end,
        },
        fire = function(T, ctx)
            local player = ctx.player
            local mantra = KA.useMantra(T)
            T.play("sfx_Karma_KarmaQ_OnCast", 0.9)
            T.play(mantra and "sfx_Karma_KarmaQMissileMantra_OnMissileLaunch" or "sfx_Karma_KarmaQMissile_OnMissileLaunch", 0.8)
            local m
            m = T.launch(ctx, { dir = ctx.dir, range = KA.Q_RANGE, speed = KA.Q_SPEED, width = mantra and KA.QM_W or KA.Q_W, height = 60,
                vfx = mantra and "Karma_Q_Mis_Ult" or "Karma_Q_Mis",
                onArrive = function(T, c, e)
                    KA.blast(T, player, c, m.pos, mantra)
                    if mantra then KA.field(T, player, c, m.pos) end
                end })
            if mantra then m.onEnd = function(T, c, pos) KA.field(T, player, c, pos) end end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Focused Resolve: a tether (League: champions and jungle monsters; here any enemy) that roots after TetherDuration
    -- s unless the enemy gets LeashBreakRange away; Mantra heals her RWHealAmount missing health at both ends
    W = {
        name = "Focused Resolve", spell = "KarmaSpiritBind",
        kind = "target",
        cd = 12, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, anim = "karma_2012_spell2", range = 675,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Karma_KarmaSpiritBind_cast3D",
        dv = { BaseDamage = { 15, 40, 65, 90, 115, 140, 165 }, APRatio = 0.45, RootDuration = { 1.5, 1.6, 1.7, 1.8, 1.9, 2, 2.1 }, TetherDuration = 2, LeashBreakRange = 825 },
        calc = {
            InitialDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            RWHealAmount = function(T, v, c) return T.calc(D.R, "RWHealAmount", KA.rRank(T)) end,
            RWBonusRoot = function(T, v, c) return T.val(D.R.dv.RWBonusRoot, KA.rRank(T)) end,
        },
        pct = { RWHealAmount = true },
        fire = function(T, ctx)
            local player, sp, e = ctx.player, ctx.sp, ctx.target
            if not T.validTarget(e) then return end
            local p = T.state().p
            local mantra = KA.useMantra(T)
            T.play("sfx_Karma_KarmaSpiritBind_OnCast", 0.9)
            T.play("sfx_Karma_KarmaSpiritBind_OnBuffActivate", 0.7)
            T.vfx("Karma_W_cas", { model = true })
            if p.tether then T.vfxStop(p.tether.beam) end
            p.tether = { e = e, c = ctx, mantra = mantra, rank = ctx.rank, left = T.frames(sp.dv.TetherDuration),
                beam = T.vfx(mantra and "Karma_W_beam_R" or "Karma_W_beam", { model = true, target = e, targetHeight = T.midHeight(e), track = sp.dv.TetherDuration + 0.2 }) }
            T.damage(player, e, T.calc(sp, "InitialDamage", ctx.rank), "magic", true)
            KA.refund(T, ctx, e)
            if mantra then KA.wHeal(T, player, 1) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Inspire: her own shield and Move Speed (League: an allied champion's, Karma included); Mantra (Defiance) adds
    -- REBonusShield, and the spill-over (REBonusShieldArea, REMoveSpeed) reaches her too, having no allies
    E = {
        name = "Inspire", spell = "KarmaSolKimShield",
        kind = "self",
        cd = { 10, 10, 9.5, 9, 8.5, 8, 8 }, cost = { 60, 65, 70, 75, 80, 85 }, cast = 0.25, anim = "karma_2012_spell1",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Karma_KarmaSolKimShield_cast3D",
        dv = { BaseShield = { 30, 80, 130, 180, 230, 280, 330 }, ShieldRatio = 0.6, ShieldDuration = 2.5, MoveSpeed = 0.4, MoveSpeedDuration = 2 },
        calc = {
            TotalShield = function(T, v, c) return v("BaseShield") + v("ShieldRatio") * T.ap() end,
            REBonusShield = function(T, v, c) return T.calc(D.R, "REBonusShield", KA.rRank(T)) end,
            REBonusShieldArea = function(T, v, c) return T.calc(D.R, "REBonusShieldArea", KA.rRank(T)) end,
        },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local p = T.state().p
            local mantra = KA.useMantra(T)
            local amt = T.calc(sp, "TotalShield", r)
            local ms = sp.dv.MoveSpeed
            T.play("sfx_Karma_KarmaSolKimShield_OnCast", 0.9)
            T.play(mantra and "sfx_Karma_KarmaSolKimShield_buffactivatemantra" or "sfx_Karma_KarmaSolKimShield_OnBuffActivate", 0.8)
            if mantra then
                amt = amt + T.calc(D.R, "REBonusShield", KA.rRank(T)) + T.calc(D.R, "REBonusShieldArea", KA.rRank(T))
                ms = ms + D.R.dv.REMoveSpeed
            end
            if p.eFx then T.vfxStop(p.eFx) end
            p.eSh = T.shield(amt, sp.dv.ShieldDuration)
            p.eFx = T.vfx(mantra and "Karma_E_shield_R_01" or "Karma_E_shield_01", { model = true, track = sp.dv.ShieldDuration })
            T.vfx("Karma_E_speed_buf", { model = true, track = sp.dv.MoveSpeedDuration })
            T.vfx("Karma_E_Haste_Ground_Effect", { model = true, track = sp.dv.MoveSpeedDuration })
            T.buff("Inspire", { ms = ms, seconds = sp.dv.MoveSpeedDuration })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    R = {
        name = "Mantra", spell = "KarmaMantra",
        kind = "self",
        cd = { 40, 40, 38, 36, 34, 34, 34 }, cast = 0.25, anim = "karma_2012_spell3",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Karma_KarmaMantra_cast3D", voChance = 1,
        dv = { QBonusDamage = { -20, 40, 100, 160, 220, 280, 340 }, QBonusAPRatio = 0.3, QDetonationDamage = { -50, 40, 130, 220, 310, 400, 490 }, QDetonationAPRatio = 0.5, RQSlow = -0.5, RQSlowDuration = 1.5, RWBonusRoot = { 0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75 }, RWBaseHeal = 17, RWHealRatio = 0.01, EBonusShield = { 5, 45, 85, 125, 165, 205, 245 }, EBonusShieldRatio = 0.45, REMoveSpeed = 0.15, RESharedRatio = 1 },
        calc = {
            RQImpactDamage = function(T, v, c) return v("QBonusDamage") + v("QBonusAPRatio") * T.ap() end,
            RQFieldDamage = function(T, v, c) return v("QDetonationDamage") + v("QDetonationAPRatio") * T.ap() end,
            REBonusShield = function(T, v, c) return v("EBonusShield") + v("EBonusShieldRatio") * T.ap() end,
            RWHealAmount = function(T, v, c) return (v("RWBaseHeal") + v("RWHealRatio") * T.ap()) * (0.01) end,
            REBonusShieldArea = function(T, v, c) return (c("REBonusShield")) * (v("RESharedRatio")) end,
        },
        pct = { RWHealAmount = true },
        fire = function(T, ctx)
            local p = T.state().p
            T.play("sfx_Karma_KarmaMantra_OnCast", 0.9)
            T.play("sfx_Karma_KarmaMantra_OnBuffActivate", 0.7)
            KA.useMantra(T)
            p.mantra = T.frames(KA.MANTRA_SECS)
            p.mFx = T.vfx("Karma_R_activate", { model = true, track = KA.MANTRA_SECS })
            p.mFx2 = T.vfx("Karma_R_activate_overhead", { model = true, bone = "FishTop_Spin", track = KA.MANTRA_SECS })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    ranks = { maxR = 4, freeR = true },   -- League: Mantra starts at rank 1 and ranks up at 6, 11 and 16
    hooks = {
        reset = function(T, K) K.p = { mantra = 0, fields = {} } end,
        tick = function(T, player)
            local p = T.state().p
            if p.mantra > 0 then
                p.mantra = p.mantra - 1
                if p.mantra <= 0 then KA.useMantra(T) end
            end
            for i = #p.fields, 1, -1 do
                if KA.fieldTick(T, player, p.fields[i]) then table.remove(p.fields, i) end
            end
            if p.eFx and (not p.eSh or p.eSh.left <= 0 or p.eSh.amount <= 0) then
                T.vfxStop(p.eFx); p.eFx, p.eSh = nil, nil
                T.play("sfx_Karma_KarmaSolKimShield_OnBuffDeactivate", 0.5)
            end
            local t = p.tether
            if t then
                local e = t.e
                if not T.validTarget(e) or e.Position:Distance(player.Position) > T.lu(D.W.dv.LeashBreakRange) then
                    T.vfxStop(t.beam); p.tether = nil
                    T.play("sfx_Karma_KarmaSpiritBind_OnBuffDeactivate", 0.6)
                else
                    t.left = t.left - 1
                    if t.left <= 0 then
                        T.vfxStop(t.beam); p.tether = nil
                        local sp = D.W
                        local secs = T.val(sp.dv.RootDuration, t.rank) + (t.mantra and T.val(D.R.dv.RWBonusRoot, KA.rRank(T)) or 0)
                        T.damage(player, e, T.calc(sp, "InitialDamage", t.rank), "magic", true)
                        T.play("sfx_Karma_KarmaSpiritBindRoot_OnBuffActivate", 0.9)
                        if T.validTarget(e) then
                            T.root(e, secs)
                            T.vfx("Karma_W_tar", { follow = e, height = T.midHeight(e), track = secs })
                        end
                        if t.mantra then KA.wHeal(T, player, 2) end
                    end
                end
            end
        end,
    },
}) D = kit.def
