-- Gwen. Numbers from ../reference/league/gwen (scripts/champ_info.py gwen), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local GW = {}
GW.Q_RANGE, GW.Q_ANGLE = 465, 40           -- wiki: a cone 465 long, 75 wide at Gwen to 360 at the end (~40 degrees)
GW.Q_CENTER = 40                           -- the "center" strip, centre to edge (the wiki gives no size)
GW.Q_FIRST, GW.Q_EXTRA = 0.13, { 0.45, 0.4, 0.35, 0.23 }   -- wiki: snip times; one more per Snippy stack
GW.Q_STACKS, GW.Q_STACK_TIME = 4, 6
GW.W_RADIUS = 480                          -- wiki (ZoneRadius 370 in the bin is the inner edge she can't leave)
GW.W_SPEED = 2000                          -- ZonePullSpeed
GW.R_SPREAD = 12                           -- degrees between needles (the wiki gives no angle)
GW.R_RANGE, GW.R_SPEED, GW.R_W = 1350, 1800, 60   -- GwenRMis
GW.R_WINDOW, GW.R_RECAST_CAST = 6, 0.5     -- the tooltip's recast window; GwenRRecast mCastTime

function GW.p(T) return T.state().p end

-- A Thousand Cuts: max-health magic damage; 67% of it against champions heals her, up to HealCap a hit
function GW.cuts(T, player, e)
    if e.isGrid or not T.validTarget(e) then return end
    local pv = D.passive
    local dealt = T.maxHpDamage(player, e, T.calc(pv, "PercentHealth1000Cuts", 1), "magic")
    if T.isChampion(e) and dealt and dealt > 0 then
        T.heal(player, math.min(T.calc(pv, "HealingPercent", 1) * dealt, T.calc(pv, "HealCap", 1)))
    end
end

-- Snippy: a stack per attack hit
function GW.addStack(T)
    local p = GW.p(T)
    local was = p.stacks
    p.stacks, p.stackLeft = math.min(GW.Q_STACKS, p.stacks + 1), T.frames(GW.Q_STACK_TIME)
    if p.stacks == GW.Q_STACKS and was < GW.Q_STACKS then T.play("sfx_Gwen_GwenQ_max_stacks_buffactivate_self", 0.6) end
end

-- Snip Snip!: the first snip at Q_FIRST, one per stack, the last at the end of the cast; the center strip takes
-- TrueDamageConversion of it as true damage and A Thousand Cuts
function GW.snip(T, player, q, kind)
    local sp = D.Q
    local dmg = T.calc(sp, kind == "last" and "FinalSwipeDamage" or "MiniSwipeDamage", q.rank)
    local tag = kind == "first" and "QFirst" or (kind == "last" and "QLast" or "QMiddle")
    if kind == "mid" then T.play("sfx_Gwen_GwenQMiddle_" .. math.min(4, q.mid) .. "stack_cast", 0.7)
    else T.play("sfx_Gwen_Gwen" .. tag .. "_cast", 0.8) end
    T.vfx(kind == "first" and "Gwen_Q_ATK_Q1" or (kind == "last" and "Gwen_Q_ATK_Q2" or "Gwen_Q_ATK_Q3_Mini"),
        { pos = player.Position, dir = q.dir })
    local center = false
    for _, e in ipairs(T.inCone(player.Position, q.dir, GW.Q_RANGE, GW.Q_ANGLE)) do
        if not e.isGrid and T.validTarget(e) then
            local rel = e.Position - player.Position
            local side = math.abs(rel.X * q.dir.Y - rel.Y * q.dir.X)
            if side <= T.lu(GW.Q_CENTER) + (e.Size or 10) then
                center = true
                local tc = sp.dv.TrueDamageConversion
                T.damage(player, e, dmg * (1 - tc), "magic", true)
                T.damage(player, e, dmg * tc, "true", true)
                GW.cuts(T, player, e)
                T.vfx("Gwen_Q_Impact02", { follow = e, height = T.midHeight(e) })
            else
                T.damage(player, e, dmg, "magic", true)
                T.vfx("Gwen_Q_Impact01", { follow = e, height = T.midHeight(e) })
            end
        end
    end
    if center then T.play("sfx_Gwen_Gwen" .. tag .. "_hit_center", 0.7) else T.play("sfx_Gwen_Gwen" .. tag .. "_hit", 0.6) end
end
function GW.qStart(T, ctx)
    local p = GW.p(T)
    local times = { { t = GW.Q_FIRST, kind = "first" } }
    for i = 1, p.stacks do times[#times + 1] = { t = GW.Q_EXTRA[i], kind = "mid" } end
    times[#times + 1] = { t = 0.5, kind = "last" }
    table.sort(times, function(a, b) return a.t < b.t end)
    p.stacks = 0
    local q = { dir = ctx.dir, rank = ctx.rank, times = times, i = 1, t = 0, mid = 0 }
    T.play("sfx_Gwen_GwenQ_OnCast", 0.8)
    T.vfx("Gwen_Q_WeaponTrail_ATK01", { model = true })
    T.channel({ seconds = 0.5, lock = true, onTick = function(T, ch)
        q.t = q.t + 1
        local nx = q.times[q.i]
        while nx and q.t >= T.frames(nx.t) do
            if nx.kind == "mid" then q.mid = q.mid + 1 end
            GW.snip(T, ctx.player, q, nx.kind)
            q.i = q.i + 1
            nx = q.times[q.i]
        end
    end, onEnd = function(T)
        while q.times[q.i] do GW.snip(T, ctx.player, q, q.times[q.i].kind); q.i = q.i + 1 end
    end })
end

-- Hallowed Mist: a 4 s zone on Gwen; inside it she ignores hits from enemies outside and gains TotalResists. One
-- recast (after RecastDelay, or automatically when she steps out) sends the mist through her
function GW.inMist(T, player)
    local m = GW.p(T).mist
    return m and player.Position:Distance(m.pos) <= T.lu(GW.W_RADIUS)
end
function GW.mistTick(T, player)
    local p = GW.p(T)
    local m = p.mist
    if not m then return end
    m.left, m.t = m.left - 1, m.t + 1
    if m.to then
        local d = m.to - m.pos
        local step = T.perFrame(GW.W_SPEED)
        if d:Length() <= step then m.pos, m.to = m.to, nil else m.pos = m.pos + d:Normalized() * step end
        T.moveVfx(m.fx, m.pos)
    end
    local inside = player.Position:Distance(m.pos) <= T.lu(GW.W_RADIUS)
    if not inside and not m.to then
        if not m.recast then GW.callMist(T, player) else inside = false end
    end
    if m.left <= 0 or (not inside and not m.to) then GW.endMist(T); return end
    if inside then
        local r = T.calc(D.W, "TotalResists", m.rank)
        T.buff("HallowedMist", { armor = r, mr = r, seconds = 0.1 })
    end
end
function GW.callMist(T, player)
    local p = GW.p(T)
    local m = p.mist
    if not m or m.recast then return false end
    m.recast = true
    local dir = player.Velocity:Length() > 0.3 and player.Velocity:Normalized() or T.dirTo(m.pos, player.Position)
    m.to = player.Position + dir * T.lu(D.W.dv.PullOffset)
    T.state().s.W.recast = nil
    T.play("sfx_Gwen_GwenWRecast_cast_Self", 0.8)
    T.vfx("Gwen_W_Mist_MovingCast", { model = true })
    return true
end
function GW.endMist(T)
    local p = GW.p(T)
    local m = p.mist
    if not m then return end
    p.mist = nil
    T.vfxStop(m.fx)
    T.vfxStop(m.self)
    T.vfx("Gwen_W_MistArea_DecayVis", { pos = m.pos })
    T.endBuff("HallowedMist")
    T.state().s.W.recast = nil
    T.play("sfx_Gwen_GwenW_buffdeactivate_Self", 0.7)
end

-- Needlework: 1, 3, then 5 needles; each recast within R_WINDOW s (LockoutTime apart) refreshes the window
function GW.needles(T, player, dir, n, rank)
    local p, sp = GW.p(T), D.R
    T.play(n == 1 and "sfx_Gwen_GwenR_missile" or "sfx_Gwen_GwenR3_missile", 0.8)
    for i = 1, n do
        local ang = (i - (n + 1) / 2) * GW.R_SPREAD
        local ctx = { player = player, rank = rank, sp = sp, key = "R", hits = {}, dir = dir:Rotated(ang) }
        T.launch(ctx, { dir = ctx.dir, range = GW.R_RANGE, speed = GW.R_SPEED, width = GW.R_W, height = 60, pierce = true,
            vfx = n == 1 and "Gwen_R_Missile" or "Gwen_R_Missile02",
            spec = { onHit = function(T, c, e)
                if e.isGrid or not T.validTarget(e) then return end
                local h = GetPtrHash(e)
                local slowed = p.rHit[h]
                p.rHit[h] = true
                T.damage(player, e, T.calc(sp, "TotalDamage", c.rank), "magic", true)
                GW.cuts(T, player, e)
                T.slow(e, -T.val(slowed and sp.dv.SubsequentSlow or sp.dv.InitialSlow, c.rank), sp.dv.DebuffDuration)
                T.vfx("Gwen_R_Impact_Target_Generic", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Gwen_GwenRMis_OnHitLocation", 0.6)
            end } })
    end
end
function GW.rTick(T, player)
    local p = GW.p(T)
    local r = p.r
    if not r then return end
    if r.lock > 0 then r.lock = r.lock - 1 end
    if r.pend then
        r.pend.left = r.pend.left - 1
        if r.pend.left <= 0 then
            GW.needles(T, player, r.pend.dir, r.pend.n, r.rank)
            r.pend = nil
            if r.casts >= 3 then GW.endR(T) end
        end
    end
end
function GW.endR(T)
    local p = GW.p(T)
    local r = p.r
    if not r or r.pend then return end
    p.r = nil
    T.vfxStop(r.fx)
    T.state().s.R.recast = nil
    T.startCd("R")
    T.play("sfx_Gwen_GwenR_buffdeactivate_self", 0.6)
end

local kit = T.define("gwen", {
    base = { hp = 620, hpLvl = 115, regen = 9, regenLvl = 0.9, ad = 63, adLvl = 3, armor = 39, armorLvl = 4.9, mr = 32, mrLvl = 2.05, ms = 340, range = 150, as = 0.69, asLvl = 0.0225, windupOffset = 0 },
    mana = { 330, 40, 1.5, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle2", run = "passive_run", death = "death", runSpeed = 204.3,   -- the run clip's own speed (feet) x skin scale
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            attack1 = 2.37, attack1_to_idle = 2.13, attack2 = 2.37, attack2_to_idle = 2,
            attack3 = 2.37, attack3_to_idle = 2.67, channel = 0.83, channel_windup = 1.37,
            critical = 2.03, dance = 10.6, death = 2.7, gwen_homeguard = 1.1,
            gwen_homeguard_passive = 1.1, idle = 1.1, idle2 = 5.37, idle3 = 6.43,
            idle_in = 3.57, idle_in2 = 2.27, into_run = 1.23, ["into_run_-90"] = 1.23,
            into_run_180 = 1.23, into_run_90 = 1.23, joke_loop = 1.5, joke_start = 2.67,
            joke_start2 = 0.77, joke_to_run = 1.63, knockup = 1.37, laugh = 4.1,
            passive_attack1 = 0.37, ["passive_attack1_-179"] = 0.37, ["passive_attack1_-90"] = 0.37, passive_attack1_179 = 0.37,
            passive_attack1_90 = 0.37, passive_idle = 1.1, passive_idlein = 2.17, passive_run = 1.23,
            passive_to_homeguard = 0.87, passive_to_run = 1.5, passiveattack_to_passiveidle = 2.8, passiveattack_to_passiverun = 0.37,
            ["passiveattack_to_passiverun_-179"] = 0.4, ["passiveattack_to_passiverun_-90"] = 0.4, passiveattack_to_passiverun_179 = 0.4, passiveattack_to_passiverun_90 = 0.4,
            passiveidle_to_baseidle = 1.1, recall = 5.4, recall2 = 1.5, recall3 = 2.47,
            recall_windup = 6.03, respawn = 6.03, run = 1.23, run2 = 3.17,
            run3 = 3.63, run_slow = 1.1, spell1 = 1.7, spell1_b = 0.2,
            spell1_b_to_idle = 1.43, ["spell1_c-179"] = 1, ["spell1_c-90"] = 1, spell1_c = 1,
            spell1_c179 = 1, spell1_c90 = 1, spell1_c_to_idle = 0.67, spell1_c_to_passiveidle = 1.93,
            spell1_c_to_run = 1.37, spell2 = 0.97, spell2_to_idle = 3.27, spell2_to_passiveidle = 1.83,
            spell2_to_passiverun = 1.47, spell2_to_run = 1.43, spell3_dash = 0.3, spell3_to_idle = 1.8,
            spell3_to_run = 1.2, spell4 = 1.37, ["spell4_-90"] = 1.37, spell4_180 = 1.37,
            spell4_90 = 1.37, spell4_to_idle = 1.73, spell4b = 1.6, ["spell4b_-90"] = 1.6,
            spell4b_180 = 1.6, spell4b_90 = 1.6, spell4b_to_idle = 2.9, spell4b_to_passiveidle = 2.2,
            spell4b_to_passiverun = 0.87, spell4b_to_run = 0.93, stun = 1.1, taunt = 6.17,
            turn_0 = 0.67, turn_l = 0.67, turn_r = 0.67,
        },
        impact = { attack1 = 10, attack2 = 10, attack3 = 10, critical = 10, passive_attack1 = 8 },   -- castFrame
    },
    attack = {
        anims = { "attack1", "attack2", "attack3" }, crit = "critical",
        snd = { "sfx_Gwen_GwenBasicAttack", "sfx_Gwen_GwenBasicAttack", "sfx_Gwen_GwenBasicAttack" },   -- her own swipe/stab sounds play from attackAnim / onAutoHit
    },
    greet = "vo_Gwen_Move2DFirst",
    killVo = "vo_Gwen_Kill3DGeneral",
    -- A Thousand Cuts: her attacks, Snip Snip!'s center and Needlework (GW.cuts)
    passive = {
        name = "A Thousand Cuts",
        dv = { ExecuteThreshold = 0.4 },
        calc = {
            HealingPercent = function(T, v, c) return 0.67 end,
            HealCap = function(T, v, c) return T.byLevel(12, 40) + 0.07 * T.ap() end,
            PercentHealth1000Cuts = function(T, v, c) return (c("{540bce84}")) * (0.01) end,
            ["{540bce84}"] = function(T, v, c) return 1 + 0.006 * T.ap() end,
        },
        pct = { HealingPercent = true, PercentHealth1000Cuts = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Snip Snip!: GW.qStart (a 0.5 s locked channel of snips)
    Q = {
        name = "Snip Snip!", spell = "GwenQ",
        kind = "custom",
        cd = { 6.5, 6.5, 5.75, 5, 4.25, 3.5, 3.5 }, cost = 40, cast = 0, anim = "spell1", range = GW.Q_RANGE,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Gwen_GwenQ_cast3D",
        dv = { InitialArcLength = 475, SwipeDamageBase = { 35, 60, 85, 110, 135, 160, 185 }, MiniDamageRatio = 0.2, APRatio = 0.35, BuffDuration = 6, MiniSwipeBaseDamage = { 6, 10, 14, 18, 22, 26, 30 }, TrueDamageConversion = 0.5, ExecuteBonus = 1000, MinionMod = 0.8, ExecuteThreshold = 0.2, MiniSwipeAPRatio = 0.05 },
        calc = {
            FinalSwipeDamage = function(T, v, c) return v("SwipeDamageBase") + v("APRatio") * T.ap() end,
            MiniSwipeDamage = function(T, v, c) return v("MiniSwipeBaseDamage") + v("MiniSwipeAPRatio") * T.ap() end,
            MaxDamage = function(T, v, c) return ((v("SwipeDamageBase") + v("APRatio") * T.ap()) + (v("MiniSwipeAPRatio") * T.ap()) * (5) + (v("MiniSwipeBaseDamage")) * (5)) end,
            Stacks = function(T, v, c) local K = T.state(); return K and K.p.stacks or 0 end,
        },
        fire = function(T, ctx) GW.qStart(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    W = {
        name = "Hallowed Mist", spell = "GwenW",
        kind = "self",
        cd = { 22, 22, 21, 20, 19, 18, 18 }, cost = 60, anim = "spell2",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Gwen_GwenW_cast3D",
        dv = { ZoneDuration = 4, ZoneRadius = 370, ZonePullSpeed = 2000, PullOffset = 75, ZoneWallOffset = -100, NewDashCooldown = 2, RecastDelay = 0.5, BaseResists = { 20, 22, 24, 26, 28, 30, 32 }, DashTargetForgiveness = 125 },
        calc = {
            TotalResists = function(T, v, c) return v("BaseResists") + 0.07 * T.ap() end,
        },
        fire = function(T, ctx)
            local p, player = GW.p(T), ctx.player
            GW.endMist(T)
            p.mist = { pos = player.Position, left = T.frames(ctx.sp.dv.ZoneDuration), t = 0, rank = ctx.rank,
                fx = T.vfx("Gwen_W_MistArea", { pos = player.Position, track = ctx.sp.dv.ZoneDuration }),
                self = T.vfx("Gwen_W_Untarget_01", { model = true, track = ctx.sp.dv.ZoneDuration }) }
            T.state().s.W.recast = { left = T.frames(ctx.sp.dv.ZoneDuration) }
            T.play("sfx_Gwen_GwenW_cast", 0.8)
            T.play("sfx_Gwen_GwenW_buffactivate_Self", 0.7)
        end,
        recast = function(T, rc, player, aim)
            local m = GW.p(T).mist
            if not m or m.t < T.frames(D.W.dv.RecastDelay) then return false end
            return GW.callMist(T, player)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    E = {
        name = "Skip 'n Slash", spell = "GwenE",
        kind = "custom",
        cd = { 13, 13, 12.5, 12, 11.5, 11, 11 }, cost = 35, cast = 0, anim = "spell3_dash", range = 350,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Gwen_GwenE_cast3D",
        dv = { DashRange = 350, DashSpeed = 800, WallCheatDistance = 100, BuffDuration = 4, BaseAttackSpeed = { 17.5, 30, 42.5, 55, 67.5, 80, 92.5 }, CDRefund = { 0.15, 0.25, 0.35, 0.45, 0.55, 0.65, 0.75 }, BonusAttackRange = 75, BaseDamage = 15 },
        calc = {
            BonusAttackSpeed = function(T, v, c) return (v("BaseAttackSpeed")) * (0.01) end,
            OnHitDamage = function(T, v, c) return v("BaseDamage") + 0.2 * T.ap() end,
        },
        pct = { BonusAttackSpeed = true },
        fire = function(T, ctx)
            local p, sp = GW.p(T), ctx.sp
            T.play("sfx_Gwen_GwenE_OnCast", 0.8)
            T.vfx("Gwen_E_DashVisual", { model = true, track = 0.5 })
            T.dash(ctx, ctx.point or ctx.player.Position, sp.dv.DashSpeed)
            T.resetAttack()
            if p.e then T.vfxStop(p.e.fx) end
            p.e = { left = T.frames(sp.dv.BuffDuration), rank = ctx.rank, refund = true,
                fx = T.vfx("Gwen_E_ATKSPD_Buff", { model = true, track = sp.dv.BuffDuration }) }
            T.play("sfx_Gwen_GwenE2_buffactivate", 0.6)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Needlework: GW.needles; recasts (GW.rTick) aim where the cursor was when R was pressed
    R = {
        name = "Needlework", spell = "GwenR",
        kind = "custom", cdAfter = true,
        cd = { 10, 120, 100, 80, 80, 80, 80 }, cost = 100, cast = 0.25, castMove = 0, anim = "spell4", range = GW.R_RANGE,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Gwen_GwenR_cast3D", voChance = 1,
        dv = { DebuffDuration = 1.5, SlowAmount = 0.15, BaseDamage = { 10, 30, 50, 70, 90, 110, 130 }, InitialSlow = { -0.3, -0.4, -0.5, -0.6, -0.7, -0.8, -0.9 }, SubsequentSlow = { -0.1, -0.15, -0.2, -0.25, -0.3, -0.35, -0.4 }, LockoutTime = 1 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.1 * T.ap() end,
            MaxDamage = function(T, v, c) return (c("TotalDamage")) * (9) end,
            TotalDamage3 = function(T, v, c) return (c("TotalDamage")) * (3) end,
            TotalDamage5 = function(T, v, c) return (c("TotalDamage")) * (5) end,
        },
        fire = function(T, ctx)
            local p = GW.p(T)
            p.rHit = {}
            p.r = { rank = ctx.rank, casts = 1, lock = T.frames(D.R.dv.LockoutTime),
                fx = T.vfx("Gwen_R_BonusNeedles_Buff01", { model = true, track = GW.R_WINDOW }) }
            T.vfx("Gwen_R_Cast01", { model = true })
            T.play("sfx_Gwen_GwenR_OnCast", 0.9)
            T.play("sfx_Gwen_GwenR1_buffactivate_self", 0.6)
            GW.needles(T, ctx.player, ctx.dir, 1, ctx.rank)
            T.state().s.R.recast = { left = T.frames(GW.R_WINDOW), onExpire = function() GW.endR(T) end }
        end,
        recast = function(T, rc, player, aim)
            local r = GW.p(T).r
            if not r or r.lock > 0 or r.pend or r.casts >= 3 then return false end
            r.casts = r.casts + 1
            r.lock = T.frames(D.R.dv.LockoutTime)
            local n = r.casts == 2 and 3 or 5
            local dir = T.dirTo(player.Position, aim)
            r.pend = { left = T.frames(GW.R_RECAST_CAST), n = n, dir = dir }
            rc.left = T.frames(GW.R_WINDOW)
            T.playAction("spell4b", 1, dir, true)
            T.vfx(r.casts == 2 and "Gwen_R_Cast02" or "Gwen_R_Cast03", { model = true })
            T.vfxStop(r.fx)
            r.fx = T.vfx(r.casts == 2 and "Gwen_R_BonusNeedles02_Buff01" or "Gwen_R_BonusNeedles02_Buff02", { model = true, track = GW.R_WINDOW })
            T.play("sfx_Gwen_GwenRRecast_OnCast", 0.9)
            T.play(r.casts == 2 and "sfx_Gwen_GwenR2_buffactivate_self" or "sfx_Gwen_GwenR3_buffactivate_self", 0.6)
            T.vo(r.casts == 2 and "vo_Gwen_GwenR2_buffactivate_lua" or "vo_Gwen_GwenR3_buffactivate_lua", 0.6)
            if r.casts >= 3 then rc.left = T.frames(GW.R_RECAST_CAST) + 2 end
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = 0, stackLeft = 0, rHit = {} } end,
        newRoom = function(T)
            local p = GW.p(T)
            GW.endMist(T)
            if p.r then p.r.pend = nil; GW.endR(T) end
            if p.e then p.e.fx = T.vfx("Gwen_E_ATKSPD_Buff", { model = true, track = p.e.left / 30 }) end
        end,
        attackAnim = function(T, n, player, t)
            T.play(n % 2 == 0 and "sfx_Gwen_GwenBasicAttack_Swipe_cast" or "sfx_Gwen_GwenBasicAttack_Stab_cast", 0.7)
            if GW.p(T).e then
                T.play("sfx_Gwen_GwenEEmpoweredAttack_Oncast", 0.6)
                return "passive_attack1", "sfx_Gwen_GwenBasicAttack"
            end
        end,
        onAutoHit = function(T, player, t)
            local p = GW.p(T)
            T.play("sfx_Gwen_GwenBasicAttack_Swipe_hit", 0.7)
            if t.isGrid or not T.validTarget(t) then return end
            GW.cuts(T, player, t)
            GW.addStack(T)
            local e = p.e
            if e then
                T.damage(player, t, T.calc(D.E, "OnHitDamage", e.rank), "magic", false)
                T.vfx("Gwen_E_Impact01", { follow = t, height = T.midHeight(t) })
                T.play("sfx_Gwen_GwenEEmpoweredAttack_OnHitLocation", 0.6)
                if e.refund then
                    e.refund = false
                    local st = T.state().s.E
                    st.cd = math.floor(st.cd * (1 - T.val(D.E.dv.CDRefund, e.rank)))
                end
            end
        end,
        asBonus = function(T) local K = T.state(); local e = K and K.p.e; return e and T.calc(D.E, "BonusAttackSpeed", e.rank) or 0 end,
        range = function(T, player, r) local K = T.state(); if K and K.p.e then return r + D.E.dv.BonusAttackRange end end,
        -- inside the Mist, hits from enemies outside it miss her
        ignoreHit = function(T, player, amount, flags, source)
            local p = GW.p(T)
            if not p.mist or not GW.inMist(T, player) then return false end
            local s = source and source.Entity
            if s and s.SpawnerEntity then s = s.SpawnerEntity end
            if s and s.Position:Distance(p.mist.pos) > T.lu(GW.W_RADIUS) then
                T.play("sfx_Gwen_GwenW_evade", 0.6)
                T.vfx("Gwen_W_PassThroughImpact", { model = true })
                return true
            end
            return false
        end,
        ghost = function(T) local K = T.state(); return K ~= nil and K.p.mist ~= nil end,
        slotText = function(T, key) if key == "Q" then local n = GW.p(T).stacks; if n > 0 then return tostring(n) end end end,
        tick = function(T, player)
            local p = GW.p(T)
            if p.stackLeft > 0 then p.stackLeft = p.stackLeft - 1; if p.stackLeft <= 0 then p.stacks = 0 end end
            if p.e then
                p.e.left = p.e.left - 1
                if p.e.left <= 0 then T.vfxStop(p.e.fx); T.vfx("Gwen_E_End_Buff_Cast", { model = true }); p.e = nil end
            end
            GW.mistTick(T, player)
            GW.rTick(T, player)
        end,
    },
}) D = kit.def
