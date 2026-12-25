-- Lissandra. Numbers from ../reference/league/lissandra (scripts/champ_info.py lissandra), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...


local D

local LI = {}
LI.Q_MIS, LI.Q_SHARD, LI.Q_SPEED = 700, 950, 2200      -- LissandraQMissile 700 at 2200; the shards fly on to 950 (wiki)
LI.Q_W, LI.Q_SHARD_W = 75, 90                          -- LissandraQMissile / LissandraQShards line widths
LI.Q_MISS_R, LI.Q_MISS_AHEAD = 100, 25                 -- a miss still checks 100 around a point 25 ahead (wiki)
LI.E_RANGE, LI.E_W = 1025, 125                         -- LissandraEMissile
LI.E_SPEED, LI.E_MIN, LI.E_SLOW = 1200, 640, 1.25      -- 1200 slowing to 640 over 1.25 s (wiki)
LI.E_ARM, LI.E_LINGER = 0.5, 0.25                      -- recast from 0.5 s; still open 0.2-0.3 s after the claw sinks
LI.R_RANGE, LI.R_GROW, LI.R_STAY = 550, 1.5, 3         -- the dark ice spreads for 1.5 s and lies 3 s more (wiki)
LI.R_RADIUS = 550                                      -- wiki: effect radius 550; it starts at StartingAoESize
LI.R_TICK, LI.R_SLOW_FOR = 0.25, 0.5                   -- slows 0.5 s, refreshed every 0.25 s inside
LI.R_HEAL_TICKS = 10                                   -- the stasis heal lands every 0.25 s over 2.5 s
LI.P_LIFE, LI.P_V0, LI.P_V1 = 4, 33.48, 325            -- a thrall lives 4 s, speeding up from 33.48 to 325 (wiki)
LI.P_TICK, LI.P_SLOW_FOR = 0.25, 0.5                   -- guess: its slow aura refreshes like Frozen Tomb's
LI.P_MAX = 6                                           -- ours: at most 6 thralls at once (Isaac's rooms are crowded)

-- nearest living enemy to a point, champions (bosses, champion monsters) first
function LI.nearest(T, pos, range)
    local best, bestD, bestC = nil, math.huge, false
    for _, e in ipairs(T.enemiesNear(pos, T.lu(range))) do
        if not e.isGrid and T.validTarget(e) then
            local c, d = T.isChampion(e), e.Position:Distance(pos)
            if (c and not bestC) or (c == bestC and d < bestD) then best, bestD, bestC = e, d, c end
        end
    end
    return best
end

-- Ice Shard breaks on the first enemy: shards fly on from there through everyone behind it
function LI.shatter(T, ctx, pos)
    local left = LI.Q_SHARD - (pos - ctx.from):Length() / T.lu(1)
    if left <= 0 then return end
    T.play("sfx_Lissandra_LissandraQMissile_hit2", 0.6)
    T.launch(ctx, { from = pos, dir = ctx.dir, range = left, speed = LI.Q_SPEED, width = LI.Q_SHARD_W, pierce = true,
                    vfx = "Lissandra_Q_Shards", spec = LI.qShard })
end

-- Glacial Path: the claw slows as it goes; she can blink to it
function LI.blink(T, player)
    local p = T.state().p
    local e = p.e
    if not e then return end
    T.vfx("Lissandra_E_Departure", { pos = player.Position })
    player.Position = T.room():FindFreeTilePosition(T.room():GetClampedPosition(e.pos, 10), 0)
    player.Velocity = Vector(0, 0)
    T.vfx("Lissandra_E_Arrival", { model = true })
    T.play("sfx_Lissandra_LissandraEMissile_OnMissileCast", 0.8)
    if e.m and not e.ended then e.m.left = 0 end
    p.e = nil
end

-- Frozen Tomb's dark ice: spreads from the target, damaging once and slowing while inside
function LI.field(T, ctx, pos)
    local p = T.state().p
    p.fields[#p.fields + 1] = { ctx = ctx, pos = pos, t = 0, tickT = 0,
        fx = T.vfx("Lissandra_R_expand", { pos = pos, track = LI.R_GROW + LI.R_STAY }),
        ring = T.vfx("Lissandra_R_ring_green", { pos = pos, track = LI.R_GROW + LI.R_STAY }) }
    T.play("sfx_Lissandra_LissandraRExpand_buffactivate", 0.7)
end

function LI.tickFields(T, player)
    local p, fps = T.state().p, T.FPS
    for i = #p.fields, 1, -1 do
        local f = p.fields[i]
        f.t = f.t + 1 / fps
        f.tickT = f.tickT - 1
        if f.tickT <= 0 then
            f.tickT = T.frames(LI.R_TICK)
            local sp, r = D.R, f.ctx.rank
            local grow = math.min(1, f.t / LI.R_GROW)
            local radius = sp.dv.StartingAoESize + (LI.R_RADIUS - sp.dv.StartingAoESize) * grow
            for _, e in ipairs(T.enemiesNear(f.pos, T.lu(radius))) do
                if not e.isGrid then
                    T.hit(f.ctx, e)   -- once each: League's 4 s lockout outlasts the field
                    if T.validTarget(e) then
                        T.slow(e, -T.val(sp.dv.SlowAmount, r), LI.R_SLOW_FOR, { 0.45, 0.35, 0.75 })
                        if not f.ctx.slowed[GetPtrHash(e)] then
                            f.ctx.slowed[GetPtrHash(e)] = true
                            T.vfx("Lissandra_R_slow", { follow = e, height = T.midHeight(e), track = LI.R_GROW + LI.R_STAY - f.t })
                        end
                    end
                end
            end
        end
        if f.t >= LI.R_GROW + LI.R_STAY then T.vfxStop(f.fx); T.vfxStop(f.ring); table.remove(p.fields, i) end
    end
end

-- Iceborn Subjugation: a thrall rises where an enemy died, chases the living, slows them, then shatters
function LI.thrall(T, pos)
    local p = T.state().p
    if #p.thralls >= LI.P_MAX then return end
    T.vfx("Lissandra_Passive_Start", { pos = pos })
    T.play("sfx_Lissandra_LissandraPassiveVictim_OnBuffActivate", 0.6)
    p.thralls[#p.thralls + 1] = { pos = pos, t = 0, tickT = 0,
        fx = T.vfx("Lissandra_Passive_Freeze_Stasis", { pos = pos, track = LI.P_LIFE + 0.2 }),
        fx2 = T.vfx("Lissandra_Passive_Freeze", { pos = pos, track = LI.P_LIFE + 0.2 }) }
end

function LI.tickThralls(T, player)
    local p, fps, sp = T.state().p, T.FPS, D.passive
    for i = #p.thralls, 1, -1 do
        local th = p.thralls[i]
        th.t = th.t + 1 / fps
        local e = LI.nearest(T, th.pos, sp.dv.Range)
        if e then
            local speed = LI.P_V0 + (LI.P_V1 - LI.P_V0) * math.min(1, th.t / LI.P_LIFE)
            local d = e.Position - th.pos
            local step = T.lu(speed) / fps
            if d:Length() > step + e.Size then th.pos = th.pos + d:Normalized() * step end
            T.moveVfx(th.fx, th.pos, d:Normalized())
            T.moveVfx(th.fx2, th.pos)
        end
        th.tickT = th.tickT - 1
        if th.tickT <= 0 then
            th.tickT = T.frames(LI.P_TICK)
            for _, n in ipairs(T.enemiesNear(th.pos, T.lu(sp.dv.Radius))) do
                if not n.isGrid and T.validTarget(n) then T.slow(n, -sp.dv.MoveSpeedMod, LI.P_SLOW_FOR) end
            end
        end
        if th.t >= sp.dv.ExplosionDelay then
            table.remove(p.thralls, i)
            T.vfxStop(th.fx); T.vfxStop(th.fx2)
            T.vfx("Lissandra_Passive_Freeze_Nova", { pos = th.pos })
            T.vfx("Lissandra_Passive_Death_AOE", { pos = th.pos })
            T.play("sfx_Lissandra_LissandraPassiveVictim_deactivate", 0.8)
            local dmg = T.calc(sp, "TotalDamage", 1)
            for _, n in ipairs(T.enemiesNear(th.pos, T.lu(sp.dv.Radius))) do
                if not n.isGrid then
                    T.damage(player, n, dmg, "magic")
                    T.vfx("Lissandra_Passive_Freeze_AOE_Tar", { follow = n, height = T.midHeight(n) })
                end
            end
        end
    end
end

function LI.clear(T)
    local p = T.state().p
    for _, th in ipairs(p.thralls) do T.vfxStop(th.fx); T.vfxStop(th.fx2) end
    for _, f in ipairs(p.fields) do T.vfxStop(f.fx); T.vfxStop(f.ring) end
    p.thralls, p.fields, p.e, p.rHeal = {}, {}, nil, nil
end

local kit = T.define("lissandra", {
    base = { hp = 620, hpLvl = 110, regen = 7, regenLvl = 0.55, ad = 55, adLvl = 2.7, armor = 22, armorLvl = 4.2, mr = 30, mrLvl = 1.3, ms = 325, range = 550, as = 0.656, asLvl = 0.015, windupOffset = -0.1125 },
    mana = { 475, 30, 1.6, 0.08 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "lissandra_idle1", run = "lissandra_run", death = "lissandra_death", runSpeed = 325,   -- feet not found: base MS
        spawn = "lissandra_recall_winddown",   -- played in the recall arrival beam
        len = {
            lissandra_attack1 = 1.97, lissandra_attack2 = 1.97, lissandra_channel = 1.03, lissandra_channel_windup = 1.03,
            lissandra_crit = 1.63, lissandra_dance = 11, lissandra_dance_loop = 11, lissandra_death = 5.03,
            lissandra_idle1 = 3.03, lissandra_idle2 = 6.03, lissandra_idle3 = 3.7, lissandra_idle_in = 3.7,
            lissandra_joke = 4.17, lissandra_laugh = 3.33, lissandra_recall_loop = 4.03, lissandra_recall_winddown = 2.97,
            lissandra_recall_windup = 4.67, lissandra_run = 2.03, lissandra_run2 = 2.03, lissandra_run2_in = 2.53,
            lissandra_run2_var = 6.03, lissandra_run3 = 2.03, lissandra_run3_in = 2.37, lissandra_run_ice = 5.2,
            lissandra_run_in = 3.03, lissandra_run_in2 = 2.77, lissandra_run_var = 6.03, lissandra_spell1 = 1.47,
            lissandra_spell2 = 0.8, lissandra_spell3 = 1.63, lissandra_spell3_port = 1.03, lissandra_spell4 = 1.63,
            lissandra_spell4_self = 2.53, lissandra_taunt = 3.63, lissandra_turn_0 = 0.63, lissandra_turn_l = 0.63,
            lissandra_turn_l180 = 0.63, lissandra_turn_r = 0.63, lissandra_turn_r180 = 0.63,
        },
        impact = { lissandra_attack1 = 10, lissandra_attack2 = 10, lissandra_crit = 9 },   -- castFrame
    },
    attack = {
        anims = { "lissandra_attack1", "lissandra_attack2" }, crit = "lissandra_crit",
        snd = { "sfx_Lissandra_LissandraBasicAttack", "sfx_Lissandra_LissandraBasicAttack2" },
        missile = { vfx = "Lissandra_BasicAttack_mis", speed = 2200 },
        hit = "Lissandra_BasicAttack_tar", critHit = "Lissandra_BasicAttack_crit_hit",
    },
    greet = "vo_Lissandra_Move2DStandard",
    killVo = "vo_Lissandra_Laugh3DGeneral",
    -- Iceborn Subjugation: an enemy that dies within Range rises as a frozen thrall (any enemy here: League's champions
    -- only, but a room holds few). For 4 s it chases the living, speeding up, slowing everyone within Radius by 25%,
    -- then shatters for TotalDamage magic in Radius.
    passive = {
        name = "Iceborn Subjugation",
        dv = { MoveSpeedMod = -0.25, ExplosionDelay = 4, Range = 1350, Radius = 450 },
        calc = {
            TotalDamage = function(T, v, c) return T.breakpoints(120, 20, { { 13, 30, 0 } }) + 0.5 * T.ap() end,
        },
        text = function(T) local n = #T.state().p.thralls; return n > 0 and tostring(n) or "" end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ice Shard: a spear (2200) out to 700 that breaks on the first enemy; the shards fly on to 950 through everyone
    -- behind. TotalDamage magic and a SlowPercentage slow for SlowDuration to each enemy hit.
    Q = {
        name = "Ice Shard", spell = "LissandraQ",
        kind = "line",
        cd = { 8, 7, 6, 5, 4, 3, 3 }, cost = { 55, 60, 65, 70, 75, 80 }, cast = 0.25, anim = "lissandra_spell1", range = LI.Q_SHARD, width = LI.Q_W, speed = LI.Q_SPEED,
        vfx = { mis = "Lissandra_Q_mis", hit = "Lissandra_Q_tar" },
        dv = { damage = { 45, 80, 115, 150, 185, 220, 255 }, SlowDuration = 1.5, SlowPercentage = { -0.16, -0.2, -0.24, -0.28, -0.32, -0.36, -0.4 } },
        calc = {
            TotalDamage = function(T, v, c) return v("damage") + 0.75 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Lissandra_LissandraQ_OnCast", mis = "sfx_Lissandra_LissandraQMissile_OnMissileLaunch", hit = "sfx_Lissandra_LissandraQMissile_hit" },
        vo = "vo_Lissandra_LissandraQ_cast3D",
        fire = function(T, ctx)
            local m = T.launch(ctx, { range = LI.Q_MIS, speed = LI.Q_SPEED, width = LI.Q_W,
                onArrive = function(T, c, e) T.hit(c, e); LI.shatter(T, c, e.Position) end })
            m.onEnd = function(T, c, pos)
                local e = LI.nearest(T, pos + c.dir * T.lu(LI.Q_MISS_AHEAD), LI.Q_MISS_R)
                if e then T.hit(c, e); LI.shatter(T, c, e.Position) end
            end
        end,
        onHit = function(T, ctx, e)
            if e.isGrid or not T.validTarget(e) then return end
            local sp = D.Q
            T.slow(e, -T.val(sp.dv.SlowPercentage, ctx.rank), sp.dv.SlowDuration, { 0.6, 0.75, 0.95 })
            T.vfx("Lissandra_Q_slow", { follow = e, height = T.midHeight(e), track = sp.dv.SlowDuration })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ring of Frost: instant (League has no cast time on it), TotalDamage magic and a SnareDuration root around her
    W = {
        name = "Ring of Frost", spell = "LissandraW",
        kind = "self",
        cd = { 10, 10, 9.5, 9, 8.5, 8, 8 }, cost = 40, cast = 0, anim = "lissandra_spell2", radius = 275,
        vfx = { cast = "Lissandra_W_nova" },
        dv = { BaseDamage = { 30, 70, 105, 140, 175, 210, 245 }, SnareDuration = { 1.25, 1.25, 1.35, 1.45, 1.55, 1.65, 1.65 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.7 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Lissandra_LissandraW_OnCast", mis = false, hit = "sfx_Lissandra_LissandraWFrozen_OnBuffActivate" },
        vo = "vo_Lissandra_LissandraW_cast3D",
        fire = function(T, ctx)
            for _, e in ipairs(T.enemiesNear(ctx.player.Position, T.lu(ctx.sp.radius))) do
                if not e.isGrid then T.hit(ctx, e) end
            end
        end,
        onHit = function(T, ctx, e)
            if e.isGrid or not T.validTarget(e) then return end
            local dur = T.val(ctx.sp.dv.SnareDuration, ctx.rank)
            T.root(e, dur)
            local champ = T.isChampion(e)
            T.vfx(champ and "Lissandra_W_root_champion" or "Lissandra_W_root_minion", { follow = e, track = dur })
            T.play(champ and "sfx_Lissandra_LissandraWFrozen_root_champ" or "sfx_Lissandra_LissandraWFrozen_root_minion", 0.5)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Glacial Path: a claw (1200 slowing to 640) out to 1025 through everyone, TotalDamage magic. From 0.5 s in, until
    -- just after it sinks, press E again to blink to it.
    E = {
        name = "Glacial Path", spell = "LissandraE",
        kind = "line",
        cd = { 27, 24, 21, 18, 15, 12, 12 }, cost = { 80, 85, 90, 95, 100, 105 }, cast = 0.25, anim = "lissandra_spell3", range = LI.E_RANGE, width = LI.E_W, speed = LI.E_SPEED,
        vfx = { cast = "Lissandra_E_Cast", mis = "Lissandra_E_Missile", hit = "Lissandra_E_tar" },
        dv = { BaseDamage = { 25, 70, 105, 140, 175, 210, 245 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.6 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Lissandra_LissandraE_OnCast", mis = "sfx_Lissandra_LissandraEMissile_OnMissileLaunch", hit = "sfx_Lissandra_LissandraEMissile_hit" },
        vo = "vo_Lissandra_LissandraE_cast3D",
        fire = function(T, ctx)
            local p = T.state().p
            T.vfx("Lissandra_E_Hand_Cas", { model = true })
            local e = { t = 0, pos = ctx.player.Position }
            e.m = T.launch(ctx, { range = LI.E_RANGE, speed = LI.E_SPEED, width = LI.E_W, pierce = true })
            e.m.onEnd = function(T, c, pos)
                e.pos, e.ended = pos, true
                if p.e == e then
                    T.vfx("Lissandra_E_End", { pos = pos })
                    local rc = T.state().s.E.recast
                    if rc then rc.left = T.frames(LI.E_LINGER) end
                end
            end
            p.e = e
            T.state().s.E.recast = { left = T.frames(LI.E_SLOW + 1), text = "E", onExpire = function(T, rc) p.e = nil end }
        end,
        recast = function(T, rc, player, aim)
            local e = T.state().p.e
            if not e or e.t < LI.E_ARM then return false end
            T.state().s.E.recast = nil
            T.playAction("lissandra_spell3_port", 1, T.dirTo(player.Position, e.pos), true)
            LI.blink(T, player)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Frozen Tomb: aim at an enemy within 550 to stun it for EnemyCastDuration, or at herself for SelfCastDuration of
    -- stasis healing HealAmount, up to double at 100% missing Health. Either way dark ice spreads from the target
    -- (292 to 550 over 1.5 s, then 3 s more): CalculatedDamage magic once and a SlowAmount slow while inside.
    R = {
        name = "Frozen Tomb", spell = "LissandraR",
        kind = "circle",
        cd = { 10, 120, 100, 80, 10, 10, 10 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.375, anim = "lissandra_spell4", range = LI.R_RANGE, radius = LI.R_RADIUS,
        vfx = { hit = "Lissandra_R_tar" },
        dv = { APRatio = 0.75, BaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, SlowAmount = { -0.3, -0.45, -0.6, -0.75, -0.9, -1.05, -1.2 }, SlowDuration = 3, EnemyCastDuration = 1.5, SelfCastDuration = 2.5, SelfCastFlatHeal = { 50, 100, 150, 200, 250, 300, 350 }, SelfCastMissingHPRatio = 1, SelfCastMissingHPPerAbove = 1, StartingAoESize = 292, PercentMissingHPRatio = 0.55 },
        calc = {
            CalculatedDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            HealAmount = function(T, v, c) return v("SelfCastFlatHeal") + v("PercentMissingHPRatio") * T.ap() end,
        },
        dmg = { calc = "CalculatedDamage", type = "magic" },
        snd = { cast = "sfx_Lissandra_LissandraRHandCas_buffactivate", mis = false, hit = false },
        -- the cursor on an enemy (nearer it than her) is an enemy cast; on herself, a self cast; anywhere else, nothing
        pick = function(T, player, aim)   -- the enemy, or nil; then whether there is a cast at all
            local e = LI.nearest(T, aim, 150)
            if e and e.Position:Distance(player.Position) - e.Size > T.lu(D.R.range) + player.Size then e = nil end
            if e and e.Position:Distance(aim) >= player.Position:Distance(aim) then e = nil end
            return e, e ~= nil or aim:Distance(player.Position) <= T.lu(100)
        end,
        indicatorAt = function(T, player, aim)
            local e, ok = D.R.pick(T, player, aim)
            return ok and (e or player).Position
        end,
        canCast = function(T, ctx)
            local player, aim, sp = ctx.player, ctx.aim, D.R
            local e, ok = sp.pick(T, player, aim)
            ctx.target = e
            if not ok then return false end
            sp.anim, sp.cast = e and "lissandra_spell4" or "lissandra_spell4_self", e and 0.375 or 0.25
            if e then ctx.dir = T.dirTo(player.Position, e.Position) end
            return true
        end,
        fire = function(T, ctx)
            local sp, r, player, p = ctx.sp, ctx.rank, ctx.player, T.state().p
            ctx.hits, ctx.slowed = {}, {}
            T.vfx("Lissandra_R_Hand_Cas", { model = true })
            local e = ctx.target
            if e then
                if not T.validTarget(e) then return end   -- it died or vanished in the cast: no refund
                local dur = sp.dv.EnemyCastDuration
                T.stun(e, dur)
                T.vfx("Lissandra_R_iceblock", { follow = e, track = dur })
                T.vfx("Lissandra_R_stun", { follow = e, height = T.midHeight(e), track = dur })
                T.play("sfx_Lissandra_LissandraREnemy_hit", 0.9)
                T.play("sfx_Lissandra_LissandraRStun_hit", 0.7)
                T.vo("vo_Lissandra_LissandraR_hit3DEnemy", 1)
                LI.field(T, ctx, e.Position)
                return
            end
            local dur = sp.dv.SelfCastDuration
            local missing = 1 - math.min(1, T.H.hp / T.maxHp())
            local total = T.calc(sp, "HealAmount", r) * (1 + missing * sp.dv.SelfCastMissingHPRatio)
            p.rHeal = { per = total / LI.R_HEAL_TICKS, n = LI.R_HEAL_TICKS, wait = 0 }
            p.rFx = T.vfx("Lissandra_R_iceblock", { model = true, track = dur })
            T.vfx("Lissandra_R_skin", { model = true, track = dur })
            T.play("sfx_Lissandra_LissandraRSelf_OnBuffActivate", 0.9)
            T.vo("vo_Lissandra_LissandraR_hit3DSelf", 1)
            T.channel({ key = "R", seconds = dur, anim = "lissandra_spell4_self", once = true, lock = true,
                onEnd = function(T, ch, reason) local q = T.state().p; T.vfxStop(q.rFx); q.rFx, q.rHeal = nil, nil end })
            LI.field(T, ctx, player.Position)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { thralls = {}, fields = {} } end,
        onKill = function(T, player, npc)
            if npc.Position:Distance(player.Position) <= T.lu(D.passive.dv.Range) then LI.thrall(T, npc.Position) end
        end,
        ignoreHit = function(T) local K = T.state(); return K ~= nil and K.p.rHeal ~= nil end,   -- stasis
        tick = function(T, player)
            local p = T.state().p
            if p.e then p.e.t = p.e.t + 1 / T.FPS; if p.e.m and not p.e.ended then p.e.pos = p.e.m.pos end
                if p.e.m and not p.e.ended then
                    p.e.m.speed = T.perFrame(math.max(LI.E_MIN, LI.E_SPEED - (LI.E_SPEED - LI.E_MIN) * p.e.t / LI.E_SLOW))
                end
            end
            local h = p.rHeal
            if h then
                h.wait = h.wait - 1
                if h.wait <= 0 and h.n > 0 then
                    h.wait, h.n = T.frames(LI.R_TICK), h.n - 1
                    T.heal(player, h.per)
                end
            end
            LI.tickFields(T, player)
            LI.tickThralls(T, player)
        end,
        newRoom = function(T) LI.clear(T) end,
    },
}) D = kit.def
