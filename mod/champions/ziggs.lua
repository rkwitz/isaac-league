-- Ziggs. Numbers from ../reference/league/ziggs (scripts/champ_info.py ziggs), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local ZG = {}
ZG.FUSE_CD = 12                                          -- ZiggsPassiveBuff cooldownTime
ZG.Q_SPEED, ZG.Q_HOP = 1700, 0.48                        -- ZiggsQSpell; ZiggsQSpell2/3 mTravelTime: each bounce
ZG.W_SELF, ZG.W_SPEED = 825, 1750                         -- wiki: Ziggs is flung up to 825 from the blast; ZiggsW missile
ZG.E_INNER, ZG.E_INNER_R, ZG.E_OUTER, ZG.E_OUTER_R, ZG.E_ARM = 3, 100, 8, 200, 0.5   -- wiki: 3 + 8 mines, outer ring 200, arm 0.5 s
ZG.E_SPEED = 1550                                        -- ZiggsE2
ZG.R_FLY = 1.2                                           -- ZiggsRBoom mTravelTime (any spot within 2700)

-- Short Fuse: every 12 s his next attack carries TotalDamage more magic damage; each ability cast takes SpellCdr off
function ZG.fuseReady(T)
    local p = T.state().p
    if p.fuse <= 0 and not p.fx then
        p.fx = T.vfx("Ziggs_P_buf", { model = true, track = 600 })
        T.play("sfx_Ziggs_ZiggsShortFuse_OnBuffActivate", 0.6)
    end
end

-- Bouncing Bomb: lands, and bursts (240) if an enemy is within 180, else hops on (325 then 225, scaled by the
-- throw against 850, 0.48 s a hop); the third landing always bursts
function ZG.qLand(T, ctx, pos, hop, dir, scale)
    local sp = D.Q
    local near = false
    for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.dv.BombTriggerRange))) do
        if not e.isGrid and T.validTarget(e) then near = true; break end
    end
    if near or hop >= 3 then
        T.vfx("Ziggs_Q_explosion", { pos = pos })
        T.play("sfx_Ziggs_ZiggsQ_hit", 0.9)
        ctx.hits = {}
        for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.dv.ExplosionRadius))) do
            if not e.isGrid then T.hit(ctx, e) end
        end
        return
    end
    T.vfx("Ziggs_Q_bounce_01", { pos = pos })
    T.play("sfx_Ziggs_ZiggsQ_hit_bounce", 0.6)
    local len = (hop == 1 and sp.dv.MaxRangeFirstBounce or sp.dv.MaxRangeSecondBounce) * scale
    T.play(hop == 1 and "sfx_Ziggs_ZiggsQSpell2_OnMissileLaunch" or "sfx_Ziggs_ZiggsQSpell3_OnMissileLaunch", 0.5)
    local m = T.launch(ctx, { from = pos, dir = dir, range = math.max(1, len), speed = math.max(1, len) / ZG.Q_HOP, width = 1,
                              vfx = hop == 1 and "Ziggs_Q_mis_02" or "Ziggs_Q_mis_03", height = 40, pierce = true, spec = {} })
    m.onEnd = function(T, c, at) ZG.qLand(T, c, at, hop + 1, dir, scale) end
end

-- Satchel Charge: bursts (325) after 4 s or on recast: TotalDamage, enemies knocked out to 500 from it, and
-- Ziggs, if caught, flung out to 825 unhurt
function ZG.boom(T, player)
    local p, sp = T.state().p, D.W
    local s = p.satchel
    p.satchel = nil
    T.state().s.W.recast = nil
    T.vfxStop(s.fx)
    T.vfx("Ziggs_W_hit", { pos = s.pos })
    T.play("sfx_Ziggs_ZiggsW_detonate", 0.9)
    local ctx = { key = "W", sp = sp, rank = s.rank, player = player, dir = Vector(1, 0), hits = {} }
    local r = T.lu(sp.dv.ExplosionRadius)
    for _, e in ipairs(T.enemiesNear(s.pos, r)) do
        if not e.isGrid then
            T.hit(ctx, e)
            if T.validTarget(e) then
                T.knockback(e, s.pos, math.max(0, sp.dv.KnockbackDistance - e.Position:Distance(s.pos) / T.lu(1)))
                T.vfx("Ziggs_W_tar", { follow = e, height = T.midHeight(e) })
            end
        end
    end
    local d = player.Position:Distance(s.pos)
    if d <= r and not T.locked() then
        local dir = d > 1 and (player.Position - s.pos):Normalized() or Vector(0, 1)
        ctx.dir = dir
        T.vo("vo_Ziggs_Spell3DWHitSelf", 0.6)
        T.dash(ctx, s.pos + dir * T.lu(ZG.W_SELF), sp.dv.KnockbackSpeed * 2)
    end
end

-- Hexplosive Minefield: 11 mines (3 inside, 8 on a 200 ring) armed after 0.5 s for 10 s; an enemy within 135 sets
-- one off: TotalDamage around it (each later mine of the field 40% on the same enemy) and the slow
function ZG.tickMines(T, player)
    local p, sp = T.state().p, D.E
    for i = #p.mines, 1, -1 do
        local m = p.mines[i]
        m.left, m.arm = m.left - 1, m.arm - 1
        local hit = false
        if m.arm <= 0 then
            for _, e in ipairs(T.enemiesNear(m.pos, T.lu(sp.dv.TriggerRange))) do
                if not e.isGrid and T.validTarget(e) then hit = true; break end
            end
        end
        if hit then
            T.vfxStop(m.fx)
            table.remove(p.mines, i)
            T.vfx("Ziggs_E_tar", { pos = m.pos })
            T.play("sfx_Ziggs_ZiggsE_detonate", 0.6)
            local f = m.field
            local slow = -T.val(sp.dv.Slow, f.rank)
            for _, e in ipairs(T.enemiesNear(m.pos, T.lu(sp.dv.TriggerRange))) do
                if not e.isGrid and T.validTarget(e) then
                    local h = GetPtrHash(e)
                    local mult = f.hit[h] and sp.dv.SubsequentMineDamageMod or 1
                    f.hit[h] = true
                    T.damage(player, e, T.calc(sp, "TotalDamage", f.rank) * mult, "magic")
                    T.slow(e, slow, sp.dv.SlowDuration)
                end
            end
        elseif m.left <= 0 then T.vfxStop(m.fx); table.remove(p.mines, i) end
    end
end

local kit = T.define("ziggs", {
    base = { hp = 606, hpLvl = 106, regen = 6.5, regenLvl = 0.6, ad = 55, adLvl = 3.1, armor = 21, armorLvl = 4.7, mr = 30, mrLvl = 1.3, ms = 325, range = 550, as = 0.656, asLvl = 0.02, windupOffset = -0.1 },
    mana = { 480, 23.5, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "ziggs_idle1", run = "ziggs_run", death = "ziggs_death", runSpeed = 384.2,   -- the run clip's own speed (feet) x skin scale
        len = {
            ziggs_attack1 = 1.03, ziggs_attack2 = 1.03, ziggs_channel = 1.23, ziggs_channel_windup = 1.23,
            ziggs_crit = 1.03, ziggs_dance = 9.4, ziggs_death = 3.03, ziggs_idle1 = 3.23,
            ziggs_idle2 = 5.2, ziggs_idle3 = 8.37, ziggs_idle4 = 5.1, ziggs_joke = 7.03,
            ziggs_laugh = 4.37, ziggs_run = 4.03, ziggs_run02 = 4.03, ziggs_spell1 = 1.03,
            ziggs_spell2 = 1.03, ziggs_spell3 = 1.03, ziggs_spell4 = 1.37, ziggs_taunt = 4.67,
        },
        impact = { ziggs_attack1 = 10, ziggs_attack2 = 10, ziggs_crit = 10 },   -- castFrame
    },
    attack = {
        anims = { "ziggs_attack1", "ziggs_attack2" }, crit = "ziggs_crit",
        snd = { "sfx_Ziggs_ZiggsBasicAttack", "sfx_Ziggs_ZiggsBasicAttack2" },
        missile = { vfx = "Ziggs_BA_mis", speed = 1500 },
        hit = "Ziggs_BA_tar", critHit = "Ziggs_BA_crit_tar",
    },
    greet = "vo_Ziggs_Move2DStandard",
    killVo = "vo_Ziggs_Laugh3DGeneral",
    -- Short Fuse: every 12 s the next attack deals TotalDamage more magic damage; abilities take SpellCdr off the wait
    passive = {
        name = "Short Fuse",
        dv = { APRatio = 0.5, StructureDamageRatio = 1.75 },
        calc = {
            TotalDamage = function(T, v, c) return T.breakpoints(20, 4, { { 7, 8, 0 }, { 13, 12, 0 } }) + v("APRatio") * T.ap() end,
            SpellCdr = function(T, v, c) return T.breakpoints(4, 0, { { 7, 0, 1 }, { 13, 0, 1 } }) end,
            StructureDamage = function(T, v, c) return (c("TotalDamage")) * (v("StructureDamageRatio")) end,
            Cooldown = function(T, v, c) return ZG.FUSE_CD end,
            SpellCDR = function(T, v, c) return c("SpellCdr") end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bouncing Bomb: thrown up to 850 (1700), bouncing twice (325 and 225 scaled to the throw); it bursts (240) for
    -- TotalDamage when it lands within 180 of an enemy, or on its last landing
    Q = {
        name = "Bouncing Bomb", spell = "ZiggsQ",
        kind = "circle",
        cd = { 6.5, 6, 5.5, 5, 4.5, 4, 4 }, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, anim = "ziggs_spell1", range = 850, radius = 240,
        dv = { BaseDamage = { 30, 80, 130, 180, 230, 280, 330 }, APRatio = { 0.55, 0.6, 0.65, 0.7, 0.75, 0.8, 0.85 }, MaxRange = 850, MaxRangeFirstBounce = 325, MaxRangeSecondBounce = 225, BombTriggerRange = 180, ExplosionRadius = 240, BoundingBoxTrigger = 70, Effect2Amount = 850, Effect3Amount = 325, Effect4Amount = 225, Effect5Amount = 180, Effect6Amount = 240, Effect7Amount = 70 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Ziggs_ZiggsQ_OnCast", mis = false, hit = false },
        vo = "vo_Ziggs_ZiggsQ_cast3D",
        fire = function(T, ctx)
            local sp, player, to = ctx.sp, ctx.player, ctx.point
            local dist = math.max(1, to:Distance(player.Position) / T.lu(1))
            local dir = T.dirTo(player.Position, to)
            T.play("sfx_Ziggs_ZiggsQSpell_OnMissileLaunch", 0.8)
            local m = T.launch(ctx, { dir = dir, range = dist, speed = ZG.Q_SPEED, width = 1, vfx = "Ziggs_Q_mis_01", height = 60, pierce = true, spec = {} })
            m.onEnd = function(T, c, at) ZG.qLand(T, c, at, 1, dir, dist / sp.dv.MaxRange) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Satchel Charge: a charge to a point within 1000 (1750), bursting after 4 s or on recast (see ZG.boom)
    W = {
        name = "Satchel Charge", spell = "ZiggsW",
        kind = "circle",
        cd = { 20, 20, 18, 16, 14, 12, 12 }, cost = 80, cast = 0.25, anim = "ziggs_spell2", range = 1000, radius = 325,
        dv = { BaseDamage = { 35, 70, 105, 140, 175, 210, 245 }, BombDuration = 4, TurretDestroyPercent = { 0.225, 0.25, 0.275, 0.3, 0.325, 0.35, 0.375 }, KnockbackSpeed = 600, KnockbackGravity = 50, KnockbackDistance = 500, ExplosionRadius = 325, KnockbackDistanceAlly = 775, PerceptionBubbleRadius = 400, PerceptionBubbleDuration = 6, CherryBonusHaste = 30, Effect1Amount = { 0, 70, 105, 140, 175, 210, 245 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.5 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Ziggs_ZiggsW_OnCast", mis = false, hit = false },
        vo = "vo_Ziggs_ZiggsW_cast3D",
        fire = function(T, ctx)
            local sp, player, to, p = ctx.sp, ctx.player, ctx.point, T.state().p
            if p.satchel then ZG.boom(T, player) end
            local dist = math.max(1, to:Distance(player.Position) / T.lu(1))
            local s = { pos = to, rank = ctx.rank, left = T.frames(sp.dv.BombDuration), landed = false }
            p.satchel = s
            T.play("sfx_Ziggs_ZiggsW_OnMissileLaunch", 0.8)
            local m = T.launch(ctx, { dir = T.dirTo(player.Position, to), range = dist, speed = ZG.W_SPEED, width = 1, vfx = "Ziggs_W_mis", height = 60, pierce = true, spec = {} })
            m.onEnd = function(T)
                if p.satchel ~= s then return end
                s.landed = true
                s.fx = T.vfx("Ziggs_W_Countdown", { pos = to, track = sp.dv.BombDuration })
                T.vfx("Ziggs_W_AOE_Green", { pos = to, track = sp.dv.BombDuration })
                T.play("sfx_Ziggs_ZiggsW_hit_stop", 0.6)
                if s.now then ZG.boom(T, player) end
            end
            T.state().s.W.recast = { left = T.frames(sp.dv.BombDuration + 2), text = "W" }
        end,
        recast = function(T, rc, player, aim)
            local s = T.state().p.satchel
            if not s then T.state().s.W.recast = nil; return false end
            if s.landed then ZG.boom(T, player) else s.now = true; T.state().s.W.recast = nil end
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hexplosive Minefield: a cluster to a point within 900 scattering 11 mines (see ZG.tickMines)
    E = {
        name = "Hexplosive Minefield", spell = "ZiggsE",
        kind = "circle",
        cd = 16, cost = { 70, 80, 90, 100, 110, 120 }, cast = 0.25, anim = "ziggs_spell3", range = 900, radius = 235,
        dv = { APRatioPerMine = { 0.2, 0.25, 0.3, 0.35, 0.4, 0.45, 0.5 }, Slow = { 0, -0.1, -0.2, -0.3, -0.4, -0.5, -0.6 }, DamagePerMine = { -10, 30, 70, 110, 150, 190, 230 }, MineDuration = 10, SlowDuration = 1.5, SubsequentMineDamageMod = 0.4, TriggerRange = 135, MinePerceptionBubbleSize = 150, Effect3Amount = 10, Effect4Amount = 1.5, Effect5Amount = 0.4, Effect7Amount = 135, Effect8Amount = 150 },
        calc = {
            TotalDamage = function(T, v, c) return v("DamagePerMine") + v("APRatioPerMine") * T.ap() end,
            ReducedDamage = function(T, v, c) return (c("TotalDamage")) * (v("SubsequentMineDamageMod")) end,
        },
        snd = { cast = "sfx_Ziggs_ZiggsE_OnCast", mis = false, hit = false },
        vo = "vo_Ziggs_ZiggsE_cast3D",
        fire = function(T, ctx)
            local sp, player, to, p = ctx.sp, ctx.player, ctx.point, T.state().p
            local dist = math.max(1, to:Distance(player.Position) / T.lu(1))
            T.play("sfx_Ziggs_ZiggsE2_OnMissileLaunch", 0.8)
            local m = T.launch(ctx, { dir = T.dirTo(player.Position, to), range = dist, speed = ZG.E_SPEED, width = 1, vfx = "Ziggs_E_Mis_Cluster", height = 60, pierce = true, spec = {} })
            m.onEnd = function(T, c, at)
                T.vfx("Ziggs_E_mineScatter", { pos = at })
                T.play("sfx_Ziggs_ZiggsE2_OnBuffActivate", 0.6)
                local field = { rank = c.rank, hit = {} }
                local off = math.random() * 2 * math.pi
                for ring = 1, 2 do
                    local n, r = ring == 1 and ZG.E_INNER or ZG.E_OUTER, ring == 1 and ZG.E_INNER_R or ZG.E_OUTER_R
                    for i = 1, n do
                        local a = off + 2 * math.pi * i / n
                        local pos = at + Vector(math.cos(a), math.sin(a)) * T.lu(r)
                        p.mines[#p.mines + 1] = { pos = pos, field = field, left = T.frames(sp.dv.MineDuration), arm = T.frames(ZG.E_ARM),
                                                  fx = T.vfx("Ziggs_E_placedMine", { pos = pos, track = sp.dv.MineDuration }) }
                    end
                end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Mega Inferno Bomb: anywhere within 5000, landing 1.2 s later: EmpoweredDamage within 250, BlastDamage out to 525
    R = {
        name = "Mega Inferno Bomb", spell = "ZiggsR",
        kind = "circle",
        cd = { 120, 120, 95, 70, 70, 70, 70 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.375, anim = "ziggs_spell4", range = 5000, radius = 525,
        dv = { BaseDamage = { 100, 300, 500, 700, 900, 1100, 1300 }, APRatio = 1, OuterRingModifier = 0.65, MaximumRadius = 525, EmpoweredRadius = 250 },
        calc = {
            EmpoweredDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            BlastDamage = function(T, v, c) return (c("EmpoweredDamage")) * (v("OuterRingModifier")) end,
        },
        dmg = { calc = "BlastDamage", type = "magic" },
        snd = { cast = "sfx_Ziggs_ZiggsR_OnCast", mis = false, hit = false },
        vo = "vo_Ziggs_ZiggsR_cast3D",
        fire = function(T, ctx)
            local sp, player, to = ctx.sp, ctx.player, ctx.point
            local dist = math.max(1, to:Distance(player.Position) / T.lu(1))
            T.play("sfx_Ziggs_ZiggsR_OnMissileLaunch", 0.8)
            T.launch(ctx, { dir = T.dirTo(player.Position, to), range = dist, speed = dist / ZG.R_FLY, width = 1, vfx = "Ziggs_R_mis", height = 80, pierce = true, spec = {} })
            T.vfx("Ziggs_R_landingZone_green", { pos = to, track = ZG.R_FLY })
            T.zone(ctx, to, { radius = sp.dv.MaximumRadius, delay = ZG.R_FLY,
                onLand = function(T)
                    T.vfx("Ziggs_R_explosion", { pos = to })
                    T.vfx("Ziggs_R_flames_green", { pos = to, track = 2 })
                    T.play("sfx_Ziggs_ZiggsR_hit", 1)
                end,
                spec = { onHit = function(T, c, e)
                    if e.isGrid or not T.validTarget(e) then return end
                    local inner = e.Position:Distance(to) <= T.lu(sp.dv.EmpoweredRadius) + e.Size
                    T.damage(player, e, T.calc(sp, inner and "EmpoweredDamage" or "BlastDamage", c.rank), "magic")
                    T.vfx("Ziggs_R_tar", { follow = e, height = T.midHeight(e) })
                end } })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { fuse = 0, mines = {} } end,
        onCast = function(T, ctx)
            local p = T.state().p
            if p.fuse > 0 then p.fuse = math.max(0, p.fuse - T.frames(T.calc(D.passive, "SpellCdr", 1))) end
        end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            if p.fuse <= 0 then p.fuseSwing = true; return (D.attack.anims)[(n % 2) + 1], "sfx_Ziggs_ZiggsPassiveAttack" end
        end,
        autoMissile = function(T, sw) if T.state().p.fuseSwing then return "Ziggs_P_mis" end end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            if not p.fuseSwing then return end
            p.fuseSwing = nil
            p.fuse = T.frames(ZG.FUSE_CD)
            T.vfxStop(p.fx); p.fx = nil
            if t.isGrid or not T.validTarget(t) then return end
            T.damage(player, t, T.calc(D.passive, "TotalDamage", 1), "magic")
            T.vfx("Ziggs_P_tar", { follow = t, height = T.midHeight(t) })
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.fuse > 0 then p.fuse = p.fuse - 1 end
            ZG.fuseReady(T)
            ZG.tickMines(T, player)
            local s = p.satchel
            if s and s.landed then
                s.left = s.left - 1
                if s.left <= 0 then ZG.boom(T, player) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, m in ipairs(p.mines) do T.vfxStop(m.fx) end
            p.mines = {}
            if p.satchel then T.vfxStop(p.satchel.fx); p.satchel = nil; T.state().s.W.recast = nil end
        end,
    },
}) D = kit.def
