-- Diana. Numbers from ../reference/league/diana (scripts/champ_info.py diana), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local DI = {}
DI.P_RADIUS, DI.P_EMP = 175, 5                   -- wiki: cleave 175 around the target; 5 s faster after an ability
DI.Q_RANGE, DI.Q_SPEED, DI.Q_WIDTH = 900, 1900, 100   -- wiki 900 / 1900; bin width
DI.Q_BLAST = 185                                  -- blast radius (guess)
-- the crescent's curve: halfway between DianaQInnerMissile's and DianaQOuterMissile's HermiteSplineInfo { right, forward }
DI.Q_OFF, DI.Q_M0, DI.Q_M1 = { 20.89, 81.78 }, { 1.5132, 0.0056 }, { -1.1411, -0.0176 }
DI.Q_BOW = (DI.Q_M0[1] - DI.Q_M1[1]) / 8          -- so how far it swings out, x its length
DI.W_ORBIT, DI.W_TOUCH, DI.W_SPIN = 150, 60, 1.25 -- guesses: orbit radius, contact radius, turns a second
DI.E_RANGE, DI.E_SPEED, DI.E_RESET = 825, 2000, 0.25  -- wiki 825 and the 0.25 s reset; dash speed a guess
DI.R_RADIUS, DI.R_DELAY, DI.R_EXTRA = 475, 1, 4   -- wiki: 475; the beam after 1 s; up to 4 more counted

-- Moonlight: 3 s marks that Lunar Rush consumes
function DI.light(T, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p = T.state().p
    local h = GetPtrHash(e)
    local m = p.moon[h]
    if m then T.vfxStop(m.fx) end
    p.moon[h] = { e = e, left = T.frames(D.Q.dv.MoonlightDuration),
                  fx = T.vfx(T.isChampion(e) and "Diana_Q_Moonlight_Champ" or "Diana_Q_Moonlight", { follow = e, height = T.midHeight(e), track = D.Q.dv.MoonlightDuration }) }
end

-- the crescent's path: out to her right and in to the point, counter-clockwise; t 0..1 along it
function DI.arc(q, t)
    local x = t * (#q.path - 1)
    local i = math.min(#q.path - 1, math.floor(x) + 1)
    return q.path[i] + (q.path[i + 1] - q.path[i]) * (x - i + 1)
end

function DI.endOrbs(T)
    local p = T.state().p
    local w = p.w
    if not w then return end
    p.w = nil
    for _, o in ipairs(w.orbs) do T.vfxStop(o.fx) end
    T.vfxStop(w.fx)
    T.play("sfx_Diana_DianaShield_OnBuffDeactivate", 0.6)
end

local kit = T.define("diana", {
    base = { hp = 640, hpLvl = 109, regen = 6.5, regenLvl = 0.85, ad = 57, adLvl = 3, armor = 31, armorLvl = 4.3, mr = 32, mrLvl = 2.05, ms = 345, range = 150, as = 0.625, asLvl = 0.02, windupOffset = -0.0917 },
    mana = { 375, 25, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "diana_idle1", run = "diana_run_fast", death = "diana_death_buffbone", runSpeed = 345.5,   -- the run clip's own speed (feet) x skin scale
        spawn = "diana_recall_winddown",   -- played in the recall arrival beam
        len = {
            diana_attack1 = 1.37, diana_attack2 = 1.37, diana_attack3 = 1.37, diana_channel = 1.03,
            diana_channel_wndup = 1.03, diana_dance = 6.23, diana_death = 4.37, diana_death_buffbone = 4.37,
            diana_idle1 = 2.03, diana_idle2 = 8.03, diana_idle3 = 6.17, diana_joke = 11.43,
            diana_laugh = 2.03, diana_recall_loop = 2.4, diana_recall_winddown = 2.2, diana_recall_windup = 3.47,
            diana_run = 2.03, diana_run_fast = 2.03, diana_run_haste = 2.03, diana_run_slow = 0.83,
            diana_run_slow_back = 0.83, diana_spell1 = 1.53, diana_spell2 = 1.03, diana_spell3 = 1.03,
            diana_spell4 = 0.3, diana_taunt = 7.03,
        },
        impact = { diana_attack1 = 8, diana_attack2 = 8, diana_attack3 = 8 },   -- castFrame
    },
    attack = {
        anims = { "diana_attack1", "diana_attack2", "diana_attack3" }, crit = "diana_attack3",
        snd = { "sfx_Diana_DianaBasicAttack", "sfx_Diana_DianaBasicAttack2", "sfx_Diana_DianaBasicAttack3" },
        hit = "Diana_BA_Tar", critHit = "Diana_BA_Tar",
    },
    greet = "vo_Diana_Move2DStandard",
    killVo = "vo_Diana_Laugh3DGeneral",
    -- Moonsilver Blade: BonusAS attack speed, tripled for 5 s after an ability; every third attack cleaves
    -- CleaveDamage magic within 175 of the target (270% to non-champions: Isaac's enemies count as monsters)
    passive = {
        name = "Moonsilver Blade",
        dv = { APRatio = 0.5, BuffDuration = 5, AttackSpeedValue = 0.3, AttackCount = 3, MonsterMod = 2.7 },
        calc = {
            CleaveDamage = function(T, v, c) return T.breakpoints(20, 5, { { 7, 10, 0 }, { 12, 15, 0 }, { 17, 25, 0 } }) + v("APRatio") * T.ap() end,
            BonusAS = function(T, v, c) return T.byLevel(0.15, 0.35) end,
            EmpoweredAS = function(T, v, c) return (c("BonusAS")) * (3) end,
        },
        pct = { BonusAS = true },
        text = function(T) local n = T.state().p.hits or 0; return n > 0 and tostring(n) or "" end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Crescent Strike: a crescent bows counter-clockwise (1900) to a point within 900, hitting what it passes and
    -- bursting there: TotalDamage magic, Moonlight for 3 s
    Q = {
        name = "Crescent Strike", spell = "DianaQ",
        kind = "circle",
        cd = { 8, 8, 7.5, 7, 6.5, 6, 6 }, cost = 50, cast = 0.25, anim = "diana_spell1", range = DI.Q_RANGE, radius = DI.Q_BLAST, width = DI.Q_WIDTH, speed = DI.Q_SPEED, bow = DI.Q_BOW,
        dv = { MoonlightDuration = 3, BaseDamage = { 35, 70, 105, 140, 175, 210, 245 }, APRatio = 0.7, Effect2Amount = 1, Effect3Amount = 1.5, Effect4Amount = 3 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        vfx = { hit = "Diana_Q_Tar" },
        snd = { cast = "sfx_Diana_DianaQ_OnCast", mis = "sfx_Diana_DianaQInnerMissile_OnMissileCast", hit = "sfx_Diana_DianaQ_hit" },
        vo = "vo_Diana_DianaQ_cast3D",
        fire = function(T, ctx)
            local player = ctx.player
            local from, to = player.Position, ctx.point
            local path, len = T.spline(from, to, DI.Q_OFF, DI.Q_M0, DI.Q_M1, 24)
            ctx.hits = {}
            table.insert(T.state().p.crescents, { ctx = ctx, from = from, to = to, t = 0,
                path = path,
                dur = math.max(4, T.frames(len / T.lu(1) / DI.Q_SPEED)),
                fx = T.vfx("Diana_Q_Mis", { pos = from, dir = ctx.dir, height = 60, track = 2 }) })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Pale Cascade: a ShieldValue shield for 5 s and three orbs circling her that burst on enemies they touch
    -- (TotalDamage magic each); when the last one bursts, another ShieldValue on top and the duration refreshed
    W = {
        name = "Pale Cascade", spell = "DianaOrbs",
        kind = "self",
        cd = { 15, 15, 13.5, 12, 10.5, 9, 7.5 }, cost = { 40, 45, 50, 55, 60, 65 }, cast = 0.25, anim = "diana_spell2", radius = DI.W_ORBIT,
        vfx = { cast = "Diana_W_Cas", hit = "Diana_W_Tar" },
        dv = { ShieldBase = { 30, 45, 60, 75, 90, 105, 120 }, OrbDamage = { 8, 20, 32, 44, 56, 68, 80 }, ShieldAPRatio = 0.3, ShieldDuration = 5, OrbAPRatio = 0.18, ShieldBHPRatio = 0.14, Effect1Amount = 5, Effect4Amount = 1, Effect5Amount = 4 },
        calc = {
            ShieldValue = function(T, v, c) return v("ShieldBase") + v("ShieldAPRatio") * T.ap() + v("ShieldBHPRatio") * T.bonusHp() end,
            TotalDamage = function(T, v, c) return v("OrbDamage") + v("OrbAPRatio") * T.ap() end,
            TotalMaxDamage = function(T, v, c) return (c("TotalDamage")) * (3) end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Diana_DianaOrbs_OnCast", mis = false, hit = false },
        vo = "vo_Diana_DianaOrbs_cast3D",
        fire = function(T, ctx)
            local p, sp = T.state().p, ctx.sp
            DI.endOrbs(T)
            local secs = sp.dv.ShieldDuration
            p.w = { ctx = ctx, left = T.frames(secs), a = 0, orbs = {},
                    sh = T.shield(T.calc(sp, "ShieldValue", ctx.rank), secs),
                    fx = T.vfx("Diana_W_Shield", { model = true, track = secs }) }
            for i = 1, 3 do p.w.orbs[i] = { alive = true, fx = T.vfx("Diana_W_Orb", { pos = ctx.player.Position, height = 50, track = secs }) } end
            T.play("sfx_Diana_DianaShield_OnBuffActivate", 0.7)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Lunar Rush: dashes (2000) to an enemy within 825 for TotalDamage magic; it takes Moonlight off every enemy, and if
    -- any had it the cooldown drops to 0.25 s
    E = {
        name = "Lunar Rush", spell = "DianaTeleport",
        kind = "target",
        cd = { 22, 22, 20, 18, 16, 14, 10 }, cost = { 40, 45, 50, 55, 60, 60 }, anim = "diana_spell4", range = DI.E_RANGE,
        vfx = { cast = "Diana_E_Cas", hit = "Diana_E_Tar" },
        dv = { BaseDamage = { 30, 50, 70, 90, 110, 130, 150 }, APRatio = 0.6, CDResetTime = 0.25, Effect1Amount = { 0, 4, 4, 4, 0, 0, 0 }, Effect2Amount = { 0, 40, 60, 80, 100, 120, 0 }, Effect3Amount = { 0, 50, 75, 100, 0, 0, 0 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Diana_DianaTeleport_OnCast", mis = "sfx_Diana_DianaTeleport_missilelaunch", hit = "sfx_Diana_DianaTeleport_hit" },
        vo = "vo_Diana_DianaTeleport_cast3D",
        fire = function(T, ctx)
            local e = ctx.target
            if not T.validTarget(e) then return end
            local trail = T.vfx("Diana_E_MeshOverlay", { model = true, track = 1 })
            T.dash(ctx, e.Position, DI.E_SPEED, { target = e, onEnd = function(T, c)
                T.vfxStop(trail)
                if T.validTarget(e) then T.hit(c, e) end
                local p = T.state().p
                local any = false
                for h, m in pairs(p.moon) do
                    T.vfxStop(m.fx)
                    p.moon[h] = nil
                    any = true
                end
                if any then
                    T.state().s.E.cd = T.frames(D.E.dv.CDResetTime)
                    T.play("sfx_Diana_DianaTeleport_reset", 0.7)
                end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Moonfall: pulls enemies within 475 to her and slows them SlowTooltip% for 2 s; after 1 s the moon falls:
    -- RExplosionDamage magic within 475 plus RMultiHitAmplification for each enemy pulled beyond the first (up to 4).
    -- League needs a champion pulled for the moon; here any enemy.
    R = {
        name = "Moonfall", spell = "DianaR",
        kind = "self",
        cd = { 100, 100, 90, 80, 80, 80, 80 }, cost = 100, cast = 0.25, anim = "diana_spell3", radius = DI.R_RADIUS,
        vfx = { cast = "Diana_R_Cas", hit = "Diana_R_Tar" },
        dv = { Damage = { 100, 200, 300, 400, 500, 600, 700 }, Delay = 1, SlowPotency = { -0.3, -0.4, -0.5, -0.6, -0.7, -0.8, -0.9 }, SlowDuration = 2, SlowTooltip = { 30, 40, 50, 60, 70, 80, 90 }, MultihitAmp = { 10, 35, 60, 85, 110, 135, 160 }, Effect1Amount = { -0.35, -0.35, -0.4, -0.45, -0.5, -0.55, -0.6 }, Effect2Amount = 2, Effect3Amount = 0.5, Effect4Amount = 3, Effect5Amount = 4 },
        calc = {
            RExplosionDamage = function(T, v, c) return v("Damage") + 0.6 * T.ap() end,
            RMultiHitAmplification = function(T, v, c) return v("MultihitAmp") + 0.15 * T.ap() end,
            MaxDamage = function(T, v, c) return (c("RMultiHitAmplification")) * (5) end,
        },
        snd = { cast = "sfx_Diana_DianaR_OnCast", mis = false, hit = false },
        vo = "vo_Diana_DianaR_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            T.vfx("Diana_R_Dash_Start", { pos = player.Position })
            T.play("sfx_Diana_DianaR_buffactivate", 0.7)
            local n = 0
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.radius))) do
                if not e.isGrid and T.validTarget(e) then
                    n = n + 1
                    T.pull(e, player.Position, e.Position:Distance(player.Position) / T.lu(1) - 60)
                    T.slow(e, T.val(sp.dv.SlowTooltip, ctx.rank) / 100, sp.dv.SlowDuration)
                    T.vfx("Diana_R_Hit_" .. math.min(5, n), { follow = e, height = T.midHeight(e) })
                end
            end
            T.play("sfx_Diana_DianaR_hit", 0.7)
            if n == 0 then return end
            T.state().p.moonfall = { ctx = ctx, n = n, left = T.frames(sp.dv.Delay),
                                     fx = T.vfx("Diana_R_Meteor", { model = true, track = sp.dv.Delay + 0.3 }) }
            T.play("sfx_Diana_DianaR_emp_buffactivate", 0.7)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { hits = 0, emp = 0, moon = {}, crescents = {} } end,
        asBonus = function(T)
            local as = T.calc(D.passive, "BonusAS", 1)
            return T.state().p.emp > 0 and as * 3 or as
        end,
        onCast = function(T, ctx)
            local p = T.state().p
            if p.emp <= 0 then T.recache(); p.pFx = T.vfx("Diana_P_Buf", { model = true, track = DI.P_EMP }) end
            p.emp = T.frames(DI.P_EMP)
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            p.hits = p.hits + 1
            if p.hits == 2 then T.vfx("Diana_P_Head_Glow", { model = true, track = 2 }) end
            if p.hits < D.passive.dv.AttackCount then return end
            p.hits = 0
            local dmg = T.calc(D.passive, "CleaveDamage", 1)
            T.vfx("Diana_P", { pos = t.Position, dir = T.dirTo(player.Position, t.Position) })
            T.play("sfx_Diana_DianaPassive_hit", 0.8)
            for _, e in ipairs(T.enemiesNear(t.Position, T.lu(DI.P_RADIUS))) do
                if not e.isGrid then
                    T.damage(player, e, T.isChampion(e) and dmg or dmg * D.passive.dv.MonsterMod, "magic")
                    T.vfx("Diana_P_tar", { follow = e, height = T.midHeight(e) })
                end
            end
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.emp > 0 then
                p.emp = p.emp - 1
                if p.emp <= 0 then T.vfxStop(p.pFx); p.pFx = nil; T.recache() end
            end
            for h, m in pairs(p.moon) do
                m.left = m.left - 1
                if m.left <= 0 or not T.validTarget(m.e) then T.vfxStop(m.fx); p.moon[h] = nil end
            end
            for i = #p.crescents, 1, -1 do
                local q = p.crescents[i]
                q.t = q.t + 1
                local f = math.min(1, q.t / q.dur)
                local prev = DI.arc(q, math.max(0, (q.t - 1) / q.dur))
                local pos = DI.arc(q, f)
                local step = pos - prev
                T.moveVfx(q.fx, pos, step:Length() > 0.01 and step:Normalized() or q.ctx.dir)
                if step:Length() > 0.01 then
                    for _, e in ipairs(T.inLine(prev, step:Normalized(), step:Length(), T.lu(DI.Q_WIDTH))) do
                        if not e.isGrid and not q.ctx.hits[GetPtrHash(e)] then T.hit(q.ctx, e); DI.light(T, e) end
                    end
                end
                if f >= 1 then
                    table.remove(p.crescents, i)
                    T.vfxStop(q.fx)
                    T.vfx("Diana_Q_End", { pos = q.to })
                    local any = false
                    for _, e in ipairs(T.enemiesNear(q.to, T.lu(DI.Q_BLAST))) do
                        if not e.isGrid then
                            if not q.ctx.hits[GetPtrHash(e)] then T.hit(q.ctx, e); DI.light(T, e) end
                            any = true
                        end
                    end
                    if not any and not next(q.ctx.hits) then T.play("sfx_Diana_DianaQ_hit_miss", 0.6) end
                end
            end
            local w = p.w
            if w then
                w.left = w.left - 1
                w.a = w.a + 360 * DI.W_SPIN / T.FPS
                local alive = 0
                for i, o in ipairs(w.orbs) do
                    if o.alive then
                        local pos = player.Position + Vector(1, 0):Rotated(w.a + (i - 1) * 120) * T.lu(DI.W_ORBIT)
                        T.moveVfx(o.fx, pos)
                        for _, e in ipairs(T.enemiesNear(pos, T.lu(DI.W_TOUCH))) do
                            if not e.isGrid and o.alive then
                                o.alive = false
                                T.vfxStop(o.fx)
                                T.vfx("Diana_W_Orb_End", { pos = pos })
                                w.ctx.hits = {}
                                T.hit(w.ctx, e)
                                T.play("sfx_Diana_DianaOrbs_hit", 0.7)
                            end
                        end
                        if o.alive then alive = alive + 1 end
                    end
                end
                if alive == 0 and not w.refreshed then   -- the last orb: a second shield, duration refreshed
                    w.refreshed = true
                    local secs = D.W.dv.ShieldDuration
                    T.shield(T.calc(D.W, "ShieldValue", w.ctx.rank), secs)
                    T.vfx("Diana_W_Refreshed", { model = true })
                    T.vfxStop(w.fx)
                    w.fx = T.vfx("Diana_W_Shield", { model = true, track = secs })
                    w.left = T.frames(secs)
                end
                if w.left <= 0 then DI.endOrbs(T) end
            end
            local mf = p.moonfall
            if mf then
                mf.left = mf.left - 1
                if mf.left <= 0 then
                    p.moonfall = nil
                    local sp, r = D.R, mf.ctx.rank
                    local dmg = T.calc(sp, "RExplosionDamage", r) + T.calc(sp, "RMultiHitAmplification", r) * math.min(DI.R_EXTRA, mf.n - 1)
                    T.vfx("Diana_R_explosion", { pos = player.Position })
                    T.play("sfx_Diana_DianaR_explosion", 1)
                    mf.ctx.hits = {}
                    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.radius))) do
                        if not e.isGrid then T.hit(mf.ctx, e, 1, { dmg = function() return dmg end, dmgType = "magic", vfx = sp.vfx, snd = { hit = "sfx_Diana_DianaR_emp_hit" } }) end
                    end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            DI.endOrbs(T)
            p.moon, p.crescents, p.moonfall = {}, {}, nil
        end,
    },
}) D = kit.def
