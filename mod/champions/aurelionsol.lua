-- Aurelion Sol. Numbers from ../reference/league/aurelionsol (scripts/champ_info.py aurelionsol), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local AS = {}
AS.Q_TICK = 0.125                    -- wiki: the beam hits every 0.125 s
AS.Q_SPLASH = 150                    -- the 50% to enemies around the one it hits (radius a guess)
AS.E_DELAY = 0.5                     -- wiki
AS.E_TICK = 0.25                     -- wiki
AS.R_DELAY, AS.R2_DELAY = 1.25, 2    -- wiki
AS.W_RECAST = 0.5                    -- wiki: the flight can be ended after half a second
AS.W_SPEED_BASE = 340                -- wiki: 340 + her move speed (half while breathing)

function AS.p(T) return T.state().p end
-- Stardust: kept for the run; every 75 gathered readies The Skies Descend
function AS.dust(T, n, pos)
    if n <= 0 then return end
    local p = AS.p(T)
    p.dust = p.dust + n
    p.cal = p.cal + n
    T.vfx("AurelionSol_P_StackProc", { model = true })
    T.play("sfx_AurelionSol_AurelionSolPassive_buffactivate", 0.4)
    if not p.skies and p.cal >= D.R.dv.CalamityStacks then
        p.skies = true
        T.play("sfx_AurelionSol_AurelionSolRAnnouncement_ready_buffactivate_self", 0.8)
    end
end
function AS.range(T) return 750 + 10 * (T.level() - 1) end   -- LevelBasedRangeScaling: 750 + 10 a level
function AS.radius(T, base, perStack) return math.sqrt(base * base + perStack * AS.p(T).dust / math.pi) end

-- Breath of Light: a channel; the beam turns toward the cursor at 180 degrees a second and stops at the first
-- enemy (full damage; half to those around it). Each full second on the same enemy bursts.
function AS.breathEnd(T)
    local p = AS.p(T)
    local b = p.breath
    if not b then return end
    p.breath = nil
    T.vfxStop(b.fx); T.vfxStop(b.ring)
    T.vfx("AurelionSol_Q_Beam_End", { model = true, dir = b.dir })
    T.play("sfx_AurelionSol_AurelionSolQ_buffdeactivate", 0.6)
    T.state().s.Q.recast = nil
    if not p.fly then T.startCd("Q") end
end
function AS.breathTick(T, player, ch)
    local p, sp = AS.p(T), D.Q
    local b = p.breath
    if not b then return end
    b.age = b.age + 1
    local r = b.rank
    -- turn toward the cursor
    local want = T.dirTo(player.Position, T.mouse())
    local a, w = math.atan(b.dir.Y, b.dir.X), math.atan(want.Y, want.X)
    local d = (w - a + math.pi) % (2 * math.pi) - math.pi
    local step = math.rad(sp.dv.AngularDegreesPerSec) / 30
    a = a + math.max(-step, math.min(step, d))
    b.dir = Vector(math.cos(a), math.sin(a))
    T.moveVfx(b.fx, player.Position, b.dir)
    -- mana per second
    b.pay = b.pay + 1
    if b.pay >= T.frames(0.25) then
        b.pay = 0
        if not T.spend(T.val(sp.dv.ManaCostPerSecond, r) / 4) then T.endChannel("mana"); return end
    end
    b.t = b.t + 1
    if b.t < T.frames(AS.Q_TICK) then return end
    b.t = 0
    local len = T.lu(AS.range(T))
    local first = T.firstInLine(player.Position, b.dir, len, T.lu(sp.dv.BeamWidth / 2))
    if not first or first.isGrid or not T.validTarget(first) then b.on, b.onT = nil, 0; return end
    local mult = 1 + (p.fly and T.val(D.W.dv.TrueDamageBonus, T.rank("W")) or 0)
    local per = T.calc(sp, "DamagePerSecond", r) * AS.Q_TICK * mult
    local ctx = { key = "Q", sp = sp, rank = r, player = player, dir = b.dir }
    T.damage(player, first, per, "magic")
    for _, e in ipairs(T.enemiesNear(first.Position, T.lu(AS.Q_SPLASH))) do
        if not e.isGrid and e.Index ~= first.Index then T.damage(player, e, per * sp.dv.AOEModifier, "magic") end
    end
    -- the burst: a full second on the same enemy
    if b.on ~= first then
        b.on, b.onT = first, 0
        T.vfxStop(b.ring)
        b.ring = T.vfx("AurelionSol_Q_Ring_Timer", { follow = first, height = T.midHeight(first), track = 1.2 })
    end
    b.onT = b.onT + AS.Q_TICK
    if b.onT >= sp.dv.BurstAfter - 0.001 then
        b.onT = 0
        local champ = T.isChampion(first)
        T.damage(player, first, T.calc(sp, "BurstDamage", r) * mult, "magic")
        local frac = sp.dv.QMaxHealthTrueDamagePerStack * p.dust
        T.maxHpDamage(player, first, frac, "magic", sp.dv.MonsterDamageCap)
        T.vfx(champ and "AurelionSol_Q_Burst_Tar" or "AurelionSol_Q_Burst_Tar_Minion", { follow = first, height = T.midHeight(first) })
        T.play("sfx_AurelionSol_AurelionSolQDebuff_hit", 0.8)
        if champ then AS.dust(T, sp.dv.QMassStolen) end
        p.fought[GetPtrHash(first)] = T.frame()
    end
end

-- Singularity: AS.eTick drags, burns and executes; deaths inside give Stardust (onKill)
function AS.hole(T, ctx)
    local p, sp = AS.p(T), D.E
    local pos = ctx.point
    local outer = AS.radius(T, sp.dv.StartingRadius, sp.dv.OuterRadiusAreaPerStack)
    local inner = AS.radius(T, sp.dv.StartingInnerRadius, sp.dv.InnerRadiusAreaPerStack)
    T.play("sfx_AurelionSol_AurelionSolE_cast_projectile", 0.8)
    T.vfx("AurelionSol_E_AoE_Tell", { pos = pos, track = AS.E_DELAY })
    p.holes[#p.holes + 1] = { pos = pos, rank = ctx.rank, outer = outer, inner = inner, delay = T.frames(AS.E_DELAY),
                              left = T.frames(sp.dv.Duration), t = 0, champT = {}, ctx = ctx }
end
function AS.eTick(T, player)
    local p, sp = AS.p(T), D.E
    for i = #p.holes, 1, -1 do
        local h = p.holes[i]
        if h.delay > 0 then
            h.delay = h.delay - 1
            if h.delay == 0 then
                h.fx = T.vfx("AurelionSol_E_AoE", { pos = h.pos, track = sp.dv.Duration })
                h.fx2 = T.vfx("AurelionSol_E_AoE_ExecuteZone", { pos = h.pos, track = sp.dv.Duration })
                T.play("sfx_AurelionSol_AurelionSolE_buffactivate_aoe_self", 0.6)
            end
        else
            h.left = h.left - 1
            local thr = (sp.dv.BaseExecutionThreshold + sp.dv.ExecutionGrowthPerBreakpoint * p.dust) / 100
            for _, e in ipairs(T.enemiesNear(h.pos, T.lu(h.outer))) do
                if not e.isGrid and T.validTarget(e) then
                    -- dragged to the middle (bosses stay put)
                    local champ = T.isChampion(e)
                    if not e:IsBoss() then
                        local g = (champ and sp.dv.StartingGravity or sp.dv.NonChampGravity) / 30
                        local d = h.pos - e.Position
                        if d:Length() > 2 then e.Position = e.Position + d:Normalized() * math.min(d:Length(), T.lu(g)) end
                    end
                    -- execute in the middle (not bosses)
                    if not e:IsBoss() and e.Position:Distance(h.pos) <= T.lu(h.inner) and e.HitPoints <= e.MaxHitPoints * thr then
                        T.vfx("AurelionSol_E_Execute_Minion", { pos = e.Position })
                        e:Kill()
                    elseif champ then
                        local k = GetPtrHash(e)
                        h.champT[k] = (h.champT[k] or 0) + 1
                        if h.champT[k] % 30 == 0 then AS.dust(T, sp.dv.ChampionMassPerSecond) end
                    end
                end
            end
            h.t = h.t + 1
            if h.t >= T.frames(AS.E_TICK) then
                h.t = 0
                local amt = T.calc(sp, "DamagePerSecond", h.rank) * AS.E_TICK
                for _, e in ipairs(T.enemiesNear(h.pos, T.lu(h.outer))) do
                    if not e.isGrid then T.damage(player, e, amt, "magic") end
                end
            end
            if h.left <= 0 then
                T.vfxStop(h.fx); T.vfxStop(h.fx2)
                T.play("sfx_AurelionSol_AurelionSolE_buffdeactivate", 0.6)
                table.remove(p.holes, i)
            end
        end
    end
end

-- Falling Star / The Skies Descend
function AS.star(T, ctx)
    local p, sp = AS.p(T), D.R
    local skies = p.skies
    if skies then p.skies, p.cal = false, 0 end
    local pos = ctx.point
    local radius = skies and AS.radius(T, sp.dv.SkiesDescendStartingRadius, sp.dv.AreaPerPassiveStack * sp.dv.CalamitySizeBonus)
        or AS.radius(T, sp.dv.StartingRadius, sp.dv.AreaPerPassiveStack)
    local delay = skies and AS.R2_DELAY or AS.R_DELAY
    T.playAction(skies and "aurelionsol_spell4_calamity" or "aurelionsol_spell4_base", 1, ctx.dir, true)
    T.vfx(skies and "AurelionSol_R_Calamity_Tell" or "AurelionSol_R_Tell", { pos = pos, track = delay })
    T.vfx("AurelionSol_R_cas", { model = true })
    T.play(skies and "sfx_AurelionSol_AurelionSolR2_OnCast" or "sfx_AurelionSol_AurelionSolR_OnCast", 0.9)
    T.play(skies and "sfx_AurelionSol_AurelionSolR2Missile_missilelaunch_super" or "sfx_AurelionSol_AurelionSolRMissile_missilelaunch", 0.8)
    T.vo(skies and "vo_AurelionSol_AurelionSolR2_cast3D" or "vo_AurelionSol_AurelionSolR_cast3D", 1)
    p.stars[#p.stars + 1] = { pos = pos, radius = radius, left = T.frames(delay), skies = skies, ctx = ctx,
                              mis = T.vfx(skies and "AurelionSol_R_Calamity_Mis" or "AurelionSol_R_Mis", { pos = pos, track = delay }) }
end
function AS.starLand(T, player, s)
    local sp = D.R
    local ctx = s.ctx
    ctx.hits = {}
    T.vfx(s.skies and "AurelionSol_R_Calamity_Impact" or "AurelionSol_R_Impact", { pos = s.pos })
    T.play(s.skies and "sfx_AurelionSol_AurelionSolR2Missile_hit_super" or "sfx_AurelionSol_AurelionSolRMissile_hit", 1)
    local hit = {}
    for _, e in ipairs(T.enemiesNear(s.pos, T.lu(s.radius))) do
        if not e.isGrid then
            T.hit(ctx, e, 1, { dmg = { calc = s.skies and "R2Damage" or "MaxDamageTooltip", type = "magic" }, vfx = { hit = "AurelionSol_R_tar" } })
            if T.validTarget(e) then
                if s.skies then T.knockUp(e, sp.dv.StunDuration) else T.stun(e, sp.dv.StunDuration) end
                if T.isChampion(e) then AS.dust(T, sp.dv.MassStolen) end
            end
            hit[GetPtrHash(e)] = true
        end
    end
    if s.skies then   -- the shockwave: the whole room
        T.vfx("AurelionSol_R_Calamity_Shockwave", { pos = s.pos, track = 3 })
        T.play("sfx_AurelionSol_AurelionSolR_hit_shockwave", 0.9)
        for _, e in ipairs(T.enemiesNear(s.pos, 4000)) do
            if not e.isGrid and not hit[GetPtrHash(e)] and T.validTarget(e) then
                if T.isChampion(e) then T.damage(player, e, T.calc(sp, "ShockwaveDamage", ctx.rank), "magic") end
                T.slow(e, sp.dv.ShockwaveSlow, 1)
                T.vfx("AurelionSol_R_Tar_Shockwave", { follow = e, height = T.midHeight(e) })
            end
        end
    end
end

-- Astral Flight: straight toward the point over everything but walls at 340 + her move speed (half while
-- breathing). Breath of Light has no cooldown or time limit meanwhile. Recast (after half a second) lands.
function AS.flyDist(T) return D.W.range * (1 + 0.00375 * AS.p(T).dust) end   -- Stardust: farther (0.375% each, a guess)
function AS.land(T, player)
    local p = AS.p(T)
    local f = p.fly
    if not f then return end
    p.fly = nil
    player.GridCollisionClass = T.S.groundColl(player, f.grid or EntityGridCollisionClass.GRIDCOLL_GROUND)
    player.Velocity = Vector(0, 0)
    T.vfxStop(f.fx)
    T.play("sfx_AurelionSol_AurelionSolW_OnBuffDeactivate", 0.7)
    T.state().s.W.recast = nil
    T.startCd("W")
    -- the breath keeps going, back on its own time limit
    local b = p.breath
    if b then
        local ch = T.state().channel
        local max = T.val(D.Q.dv.MaxChannelDuration, b.rank)
        if ch and ch.key == "Q" then ch.left = math.max(1, T.frames(max) - b.age) end
    end
end
function AS.flyTick(T, player)
    local p = AS.p(T)
    local f = p.fly
    if not f then return end
    f.age = f.age + 1
    T.state().s.Q.cd = 0
    T.stopMoving()
    T.S.attackTarget = nil
    local speed = (AS.W_SPEED_BASE + T.ms()) * (p.breath and 0.5 or 1)
    local step = math.min(T.lu(speed) / 30, f.left)
    player.GridCollisionClass = EntityGridCollisionClass.GRIDCOLL_WALLS
    player.Velocity = f.dir * step
    local moved = player.Position:Distance(f.last)
    f.last = player.Position
    f.left = f.left - step
    if moved < 0.5 and f.age > 3 then f.stuck = f.stuck + 1 else f.stuck = 0 end
    if f.left <= 0.5 or f.stuck > 4 then AS.land(T, player) end
end

local kit = T.define("aurelionsol", {
    name = "AurelionSol", event = "AurelionSol",
    base = { hp = 600, hpLvl = 90, regen = 5.5, regenLvl = 0.55, ad = 58, adLvl = 3.2, armor = 22, armorLvl = 4, mr = 30, mrLvl = 1.3, ms = 340, range = 550, as = 0.625, asLvl = 0.015, windupOffset = 0 },
    mana = { 530, 40, 1.6, 0.15 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "aurelionsol_idle1", run = { "aurelionsol_runb", "aurelionsol_runc", "aurelionsol_rund", "aurelionsol_runa" }, death = "aurelionsol_death", runSpeed = 340,   -- League plays these clips in turn (skin0.bin SequencerClipData), 1x at base speed
        spawn = "aurelionsol_respawn",   -- played in the recall arrival beam
        len = {
            aurelionsol_attack1 = 4, aurelionsol_attack2 = 4, aurelionsol_channel = 1.03, aurelionsol_channel_windup = 1.37,
            aurelionsol_dancein = 3.03, aurelionsol_danceloop = 4.3, aurelionsol_dashing02 = 2.63, aurelionsol_dashing_in = 0.37,
            aurelionsol_death = 3.07, aurelionsol_hasterunin = 2.17, aurelionsol_idle1 = 6.03, aurelionsol_idle2 = 12.03,
            aurelionsol_idlein = 9.03, aurelionsol_idlein2 = 9.03, aurelionsol_joke = 1.7, aurelionsol_jokein = 4.03,
            aurelionsol_laugh = 3.27, aurelionsol_passive = 1.07, aurelionsol_recall = 9.37, aurelionsol_respawn = 7.6,
            aurelionsol_run2a = 0.57, aurelionsol_run2b = 0.7, aurelionsol_run2c = 0.7, aurelionsol_run2d = 0.7,
            aurelionsol_run2e = 0.7, aurelionsol_run2f = 0.7, aurelionsol_run2g = 0.7, aurelionsol_run2h = 0.7,
            aurelionsol_run_hastea = 1.37, aurelionsol_run_hasteb = 1.37, aurelionsol_run_hastec = 1.37, aurelionsol_run_hasted = 1.3,
            aurelionsol_run_torunhaste = 0.97, aurelionsol_runa = 0.7, aurelionsol_runa_torunhasteb = 1.6, aurelionsol_runb = 0.7,
            aurelionsol_runc = 0.7, aurelionsol_rund = 0.63, aurelionsol_runin = 0.5, aurelionsol_runspin = 2.63,
            aurelionsol_runspin2 = 2.63, aurelionsol_spell1_2idle = 1.1, aurelionsol_spell1_2ruhaste = 2, aurelionsol_spell1_2run = 0.4,
            aurelionsol_spell1_loop = 6.17, aurelionsol_spell1_loopvariation = 6.17, aurelionsol_spell1_new_looptoin = 0.37, aurelionsol_spell1_newtst = 0.63,
            aurelionsol_spell1_onw_0 = 2.63, aurelionsol_spell1_onw_neg180 = 2.63, aurelionsol_spell1_onw_neg90 = 2.63, aurelionsol_spell1_onw_pos180 = 2.63,
            aurelionsol_spell1_onw_pos90 = 2.63, aurelionsol_spell2_lft90 = 6.53, aurelionsol_spell2_lft90_2idle = 4.97, aurelionsol_spell2_lft90_2run = 0.77,
            aurelionsol_spell2_lft90_2runhaste = 2.37, aurelionsol_spell2_out = 10.47, aurelionsol_spell2_rgt90 = 6.47, aurelionsol_spell2_rgt90_2idle = 4.97,
            aurelionsol_spell2_rgt90_2run = 0.77, aurelionsol_spell2_rgt90_2runhaste = 2.37, aurelionsol_spell2_takeoff = 0.73, aurelionsol_spell3_new = 2.03,
            aurelionsol_spell3_todashing = 0.63, aurelionsol_spell3_toidle = 2.57, aurelionsol_spell4_2idle = 2.17, aurelionsol_spell4_base = 1.93,
            aurelionsol_spell4_calamity = 1.97, aurelionsol_spell4_calamity2idle = 2.77, aurelionsol_spell4_todashing = 1.27, aurelionsol_spell4calamity_todashing = 1.07,
            aurelionsol_taunt = 7.47, aurelionsol_turn_0_add = 1, aurelionsol_turn_lft45_add = 1, aurelionsol_turn_lft90_add = 1,
            aurelionsol_turn_rgt45_add = 1, aurelionsol_turn_rgt90_add = 1,
        },
        impact = { aurelionsol_attack1 = 7.75 },   -- castFrame
    },
    attack = {
        anims = { "aurelionsol_attack1" },
        snd = { "sfx_AurelionSol_AurelionSolBasicAttack" },
        missile = { vfx = "AurelionSol_BA_Mis", speed = 4000 },
        hit = "AurelionSol_BA_tar", critHit = "AurelionSol_BA_Crit_Tar",
    },
    greet = "vo_AurelionSol_Move2DFirst",
    killVo = "vo_AurelionSol_Kill3DGeneral",
    -- Cosmic Creator: Stardust (kept all run) from his abilities makes them better: Breath of Light's bursts add
    -- 0.031% max health each, Singularity grows and executes higher, Falling Star grows, Astral Flight goes
    -- farther. Every 75 gathered readies The Skies Descend.
    passive = {
        name = "Cosmic Creator",
        dv = { QMaxHealthTrueDamagePerStack = 0.00031, BaseExecutionThreshold = 5, ExecutionGrowthPerBreakpoint = 0.026 },
        calc = {
            QPassiveScaling = function(T, v, c) return v("QMaxHealthTrueDamagePerStack") * T.state().p.dust end,
            EPassiveScalingExecute = function(T, v, c) return v("ExecutionGrowthPerBreakpoint") * T.state().p.dust end,
            Stardust = function(T, v, c) return T.state().p.dust end,
        },
        pct = { QPassiveScaling = true },
        text = function(T) local K = T.state(); return K and tostring(K.p.dust) or "" end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Breath of Light: a channel (move while breathing) toward the cursor, turning at 180 a second, 750 (+10 a
    -- level) long and 140 wide; DamagePerSecond to the first enemy every 0.125 s and half to those around it.
    -- Each full second on the same enemy bursts: BurstDamage plus 0.031% max health per Stardust (300 cap on
    -- monsters), +2 Stardust from champions. ManaCostPerSecond; up to MaxChannelDuration (no limit while flying).
    -- Recast ends it; the cooldown starts then.
    Q = {
        name = "Breath of Light", spell = "AurelionSolQ",
        kind = "custom", onPress = true, cdAfter = true,
        cd = 3, cost = { 35, 40, 45, 50, 55, 60 }, cast = 0, range = 750, width = 70,   -- the beam hits BeamWidth / 2 from its centre; the indicator was twice that
        snd = { cast = "sfx_AurelionSol_AurelionSolQ_OnCast", mis = false, hit = false },
        dv = { AngularDegreesPerSec = 180, BeamWidth = 140, MaxChannelDuration = { 3.25, 3.25, 3.25, 3.25, 3.25, 9999, 9999 }, BurstAfter = 1, ManaCostPerSecond = { 25, 30, 35, 40, 45, 50, 55 }, RankDamagePerSecond = { 30, 45, 60, 75, 90, 105, 120 }, APPerSecond = 0.55, RankBurstDamage = { 50, 60, 70, 80, 90, 100, 110 }, BurstAPRatio = 0.3, BeamSegments = 6, WProcCooldown = 1, QMassStolen = 2, DistancePerMass = 0.375, QMaxHealthTrueDamagePerStack = 0.00031, MonsterDamageCap = 300, AOEModifier = 0.5 },
        calc = {
            DamagePerSecond = function(T, v, c) return v("RankDamagePerSecond") + v("APPerSecond") * T.ap() end,
            BurstDamage = function(T, v, c) return v("RankBurstDamage") + v("BurstAPRatio") * T.ap() end,
            BurstBonusTrueDamageToChamps = function(T, v, c) return v("QMaxHealthTrueDamagePerStack") * T.state().p.dust end,
        },
        pct = { BurstBonusTrueDamageToChamps = true },
        dmg = { calc = "DamagePerSecond", type = "magic" },
        fire = function(T, ctx)
            local p, sp, player = AS.p(T), ctx.sp, ctx.player
            local K = T.state()
            p.breath = { rank = ctx.rank, dir = ctx.dir, t = 0, pay = 0, age = 0, onT = 0,
                         fx = T.vfx(p.fly and "AurelionSol_Q_Beam_Buffed" or "AurelionSol_Q_Beam", { pos = player.Position, dir = ctx.dir, track = 1 }) }
            T.vfx("AurelionSol_Q_Cas", { model = true, dir = ctx.dir })
            T.play("sfx_AurelionSol_AurelionSolQ_missilelaunch", 0.6)
            K.s.Q.recast = { left = 1e9, text = "Q" }
            T.channel{ key = "Q", seconds = p.fly and 1e5 or T.val(sp.dv.MaxChannelDuration, ctx.rank), anim = "aurelionsol_spell1_loop",
                onTick = function(T, ch) AS.breathTick(T, T.player(), ch) end,
                onEnd = function(T, ch, reason) AS.breathEnd(T) end }
        end,
        recast = function(T, rc)
            T.endChannel("recast")
            AS.breathEnd(T)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Astral Flight: flies toward a point within 1500 (farther with Stardust) over everything but walls
    -- (AS.flyTick); Breath of Light has no cooldown or time limit and DamageBonus% more flat damage meanwhile.
    -- Recast after half a second lands. A champion takedown within 3 s of hurting them refunds 90% of the cooldown.
    W = {
        name = "Astral Flight", spell = "AurelionSolW",
        kind = "custom", cdAfter = true,
        cd = { 23.5, 22, 20.5, 19, 17.5, 16, 14.5 }, cost = { 50, 55, 60, 65, 70, 70 }, cast = 0.375, anim = "aurelionsol_spell2_takeoff", range = 1500,
        snd = { cast = "sfx_AurelionSol_AurelionSolW_OnCast", mis = false, hit = false },
        vo = "vo_AurelionSol_AurelionSolW_cast3D", voChance = 0.4,
        dv = { TrueDamageBonus = { 0.07, 0.08, 0.09, 0.1, 0.11, 0.12, 0.13 }, BaseMS = 340, BaseCruiseMS = 340, DistancePerMass = 7.5, ResetWindow = 3, TakedownCooldownMultiplier = 0.1, TooltipTakedownCooldownMultiplier = 90, FakeCastTime = 0.375, OverrideECastRange = 1100, CD = { 22, 22, 20.5, 19, 17.5, 16, 16 } },
        fire = function(T, ctx)
            local p, player = AS.p(T), ctx.player
            local K = T.state()
            local d = ctx.point - player.Position
            local want = math.min(d:Length(), T.lu(AS.flyDist(T)))
            if d:Length() < 1 then d = ctx.dir end
            T.play("sfx_AurelionSol_AurelionSolW_missilelaunch", 0.8)
            p.fly = { dir = d:Normalized(), left = math.max(T.lu(150), want), age = 0, stuck = 0, last = player.Position,
                      grid = player.GridCollisionClass, fx = T.vfx("AurelionSol_W_Buff", { model = true, track = 1e5 }) }
            K.s.Q.cd = 0
            if p.breath and K.channel and K.channel.key == "Q" then K.channel.left = T.frames(1e5) end
            K.s.W.recast = { left = 1e9, text = "W" }
        end,
        recast = function(T, rc)
            local f = AS.p(T).fly
            if f and f.age < T.frames(AS.W_RECAST) then return false end
            AS.land(T, T.player())
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Singularity: a black hole at a point within 750 (1100 while flying), after 0.5 s, for 5 s: DamagePerSecond
    -- every 0.25 s, enemies dragged to the middle (150/s champions, 300/s the rest; bosses hold), and those in the
    -- inner circle under the threshold (5% + 0.026% a Stardust) die (not bosses). Deaths inside give Stardust
    -- (1, champions 2) and each second a champion spends inside gives 1. Both circles grow with Stardust.
    E = {
        name = "Singularity", spell = "AurelionSolE",
        kind = "custom",
        cd = 12, cost = 90, cast = 0.2, anim = "aurelionsol_spell3_new", range = 750,
        snd = { cast = "sfx_AurelionSol_AurelionSolE_OnCast", mis = false, hit = false },
        vo = "vo_AurelionSol_AurelionSolE_cast3D", voChance = 0.4,
        dv = { ChampionMassPerSecond = 1, MinionMassDeath = 1, LargeMinionCountBonus = 2, LargeMonsterCountBonus = 2, ChampionCountBonus = 2, EpicMonsterCountBonus = 2, StartingRadius = 275, StartingInnerRadius = 120, GrowthBreakPoint = 1, StartingGravity = 150, NonChampGravity = 300, Duration = 5, BaseDamagePerSecond = { 4, 10, 16, 22, 28, 34, 40 }, DamageperSecondAPRatio = { 0.11, 0.12, 0.13, 0.14, 0.15, 0.16, 0.17 }, BaseExecutionThreshold = 5, ExecutionGrowthPerBreakpoint = 0.026, OuterRadiusAreaPerStack = 900, InnerRadiusAreaPerStack = 180, PI = 3.1416, InversePI = 0.3183, DamageAPRatioTT = { 0.55, 0.6, 0.65, 0.7, 0.75, 0.8, 0.85 } },
        calc = {
            DamagePerSecond = function(T, v, c) return v("BaseDamagePerSecond") + v("DamageperSecondAPRatio") * T.ap() end,
            CurrentExecutionThreshold = function(T, v, c) return v("BaseExecutionThreshold") + v("ExecutionGrowthPerBreakpoint") * T.state().p.dust end,
        },
        dmg = { calc = "DamagePerSecond", type = "magic" },
        fire = function(T, ctx) AS.hole(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Falling Star: a star at a point within 1250 after 1.25 s (275, bigger with Stardust): MaxDamageTooltip,
    -- stunned 1 s, +5 Stardust a champion. After 75 Stardust gathered it's The Skies Descend instead: 2 s,
    -- 550 and growing twice as fast, R2Damage and knocked up 1 s, then a shockwave over the whole room: ShockwaveDamage
    -- to champions it missed and everyone slowed 50% for 1 s.
    R = {
        name = "Falling Star / The Skies Descend", spell = "AurelionSolR",
        kind = "custom",
        cd = { 120, 120, 110, 100, 100, 100, 100 }, cost = 100, cast = 0.25, range = 1250,
        snd = { cast = false, mis = false, hit = false },
        dv = { CalamityStacks = 75, StartingRadius = 275, SkiesDescendStartingRadius = 550, CalamitySizeBonus = 2, MassStolen = 5, BaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, APRatio = 0.75, StunDuration = 1, R2DamageRatio = 1.25, ShockwaveDamageRatio = 0.9, ShockwaveSlow = 0.5, AreaPerPassiveStack = 900, PI = 3.1416, InversePI = 0.3183 },
        calc = {
            MaxDamageTooltip = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            R2Damage = function(T, v, c) return (c("MaxDamageTooltip")) * (v("R2DamageRatio")) end,
            ShockwaveDamage = function(T, v, c) return (c("MaxDamageTooltip")) * (v("ShockwaveDamageRatio")) end,
        },
        dmg = { calc = "MaxDamageTooltip", type = "magic" },
        fire = function(T, ctx) AS.star(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "dust", "cal", "skies" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { dust = 0, cal = 0, skies = false, holes = {}, stars = {}, fought = {} } end,
        tick = function(T, player)
            local p = AS.p(T)
            D.E.range = p.fly and D.W.dv.OverrideECastRange or 750
            AS.flyTick(T, player)
            AS.eTick(T, player)
            for i = #p.stars, 1, -1 do
                local s = p.stars[i]
                s.left = s.left - 1
                if s.left <= 0 then table.remove(p.stars, i); AS.starLand(T, player, s) end
            end
        end,
        dealing = function(T, e, dmg) if T.isChampion(e) then AS.p(T).fought[GetPtrHash(e)] = T.frame() end end,
        onKill = function(T, player, npc)
            local p = AS.p(T)
            local h = GetPtrHash(npc)
            local champ = T.isChampion(npc)
            if champ and p.fought[h] and T.frame() - p.fought[h] <= T.frames(D.W.dv.ResetWindow) then
                local s = T.state().s.W
                if s.cd > 0 then s.cd = math.floor(s.cd * D.W.dv.TakedownCooldownMultiplier) end
            end
            p.fought[h] = nil
            for _, hole in ipairs(p.holes) do
                if hole.delay <= 0 and npc.Position:Distance(hole.pos) <= T.lu(hole.outer) then
                    AS.dust(T, champ and D.E.dv.ChampionCountBonus or D.E.dv.MinionMassDeath)
                    break
                end
            end
        end,
        noAttack = function(T) local K = T.state(); return K ~= nil and K.p.fly ~= nil end,
        locomotion = function(T, moving)
            local K = T.state()
            if K and K.p.fly then return "aurelionsol_dashing02", 208.8 end
        end,
        slotText = function(T, k)
            local K = T.state()
            if K and k == "R" and K.p.skies then return "R2" end
        end,
        newRoom = function(T)
            local p = AS.p(T)
            if p.breath then AS.breathEnd(T) end
            if p.fly then AS.land(T, T.player()) end
            p.holes, p.stars, p.fought = {}, {}, {}
        end,
    },
}) D = kit.def
