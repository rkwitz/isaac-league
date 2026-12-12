-- Gnar. Numbers from ../reference/league/gnar (scripts/champ_info.py gnar), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local GN = {}
GN.RAGE_GEN = { 4, 7, 11 }           -- the wiki: Rage over 2 s per instance of damage dealt or taken (levels 1 / 6 / 11: the tiers' levels are a guess)
GN.RAGE_AUTO = { 2, 3.5, 5.5 }       -- the wiki: and on each attack hit on a champion (half on anything else)
GN.RAGE_Q = { 1, 1.75, 2.75 }        -- the wiki: and on Boomerang Throw's first hit on a champion (12.5% on anything else)
GN.RAGE_IDLE = 13                    -- the wiki: Rage decays after 13 s out of combat
GN.RAGE_DECAY = 5                    -- per second once it does (not given: a guess)
GN.MEGA_TIME = 15                    -- the wiki: Mega Gnar lasts 15 s, the bar draining
GN.PENDING = 4                       -- the wiki: at full Rage his next ability, or 4 s, makes him Mega
GN.MINI_AS = 0.055                   -- the wiki: Mini Gnar's 5.5% attack speed
GN.Q_RANGE, GN.Q_SPEED, GN.Q_DECEL = 1125, 2500, 3000       -- GnarQMissile: castRange, mInitialSpeed, -mAcceleration
GN.Q_BACK_SPEED, GN.Q_BACK_MAX, GN.Q_BACK_ACCEL = 60, 2600, 800   -- GnarQMissileReturn
GN.Q_WIDTH, GN.Q_BACK_WIDTH = 55, 75                       -- their mLineWidth
GN.Q_CATCH = 100                     -- he catches it within this of himself (not given: a guess)
GN.BQ_RANGE, GN.BQ_SPEED, GN.BQ_WIDTH = 1150, 2100, 90     -- GnarBigQMissile
GN.BQ_PICKUP_DELAY = 0.3             -- the wiki: the boulder can be picked up 0.3 s after it lands
GN.W_CAST = 0.6                      -- GnarBigW's mCastTime
GN.E_SPEED = 1100                    -- Hop's leap (TravelTime 0.6 over a typical hop: a guess)
GN.MEGA_RUN = 322.8                  -- the gnarbig run clip's own speed (feet) x skin scale
GN.BIG_LENS = { gnarbig_attack1 = 2.2, gnarbig_attack2 = 2.2, gnarbig_crit = 2.23, gnarbig_idle1_base = 1.37, gnarbig_run = 1.03,
    gnarbig_spell1 = 1.03, gnarbig_spell2 = 1.23, gnarbig_spell3 = 1.2, gnarbig_spell4 = 0.9, gnarbig_rage_stop = 1.53,
    gnarbig_death = 0.3, gnarbig_idle1_in = 1.23 }

function GN.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end
function GN.mega(T) return GN.p(T).mega == true end           -- the body: Mega Gnar
function GN.megaSpells(T) return GN.p(T).spells == "mega" end   -- the spells (Mega from full Rage, before the body)
local function tier(t) local l = T.level and T.level() or 1; return l >= 11 and t[3] or (l >= 6 and t[2] or t[1]) end

-- the Mini spells' own settings, kept while the Mega ones are up; the Mega ones from GnarBigQ / GnarBigW / GnarBigE
local MINI = {}
local MEGA = {
    Q = { name = "Boulder Toss", spell = "GnarBigQ", cast = 0.5, kind = "line", range = GN.BQ_RANGE, width = GN.BQ_WIDTH,
          tip = "League's tooltip text (taken out of the history)" },
    W = { name = "Wallop", spell = "GnarBigW", cast = GN.W_CAST, kind = "line", range = 550, width = 80,   -- GnarBigW mLineWidth
          tip = "League's tooltip text (taken out of the history)" },
    E = { name = "Crunch", spell = "GnarBigE", cast = 0.25, kind = "circle", range = 675, radius = 375,
          tip = "League's tooltip text (taken out of the history)" },
}
local FIELDS = { "name", "spell", "cast", "kind", "range", "width", "radius", "tip", "anim" }
function GN.setSpells(T, mega)
    for _, k in ipairs({ "Q", "W", "E" }) do
        local sp = D[k]
        if not MINI[k] then MINI[k] = {}; for _, f in ipairs(FIELDS) do MINI[k][f] = sp[f] end end
        local src = mega and MEGA[k] or MINI[k]
        for _, f in ipairs(FIELDS) do sp[f] = src[f] end
    end
    GN.p(T).spells = mega and "mega" or "mini"
end
function GN.restoreMini()
    for k, src in pairs(MINI) do for _, f in ipairs(FIELDS) do D[k][f] = src[f] end end
end

-- Rage Gene: Mini Gnar's Rage from damage dealt and taken; full Rage readies Mega Gnar, who drains it over 15 s;
-- after that he's tired (no Rage) for TiredDuration
function GN.addRage(T, n)
    local p = GN.p(T)
    if p.spells == "mega" or (p.tired or 0) > 0 then return end
    p.rage = math.min(100, p.rage + n)
    if p.rage >= 100 then GN.ready(T) end
end
function GN.combat(T)
    local p = GN.p(T)
    p.idle = 0
    if p.spells == "mega" or (p.tired or 0) > 0 then return end
    p.gen = { ticks = 4, next = T.frames(0.5), per = tier(GN.RAGE_GEN) / 4 }   -- refreshes, doesn't stack
end
function GN.ready(T)
    local p = GN.p(T)
    GN.setSpells(T, true)
    p.pending = T.frames(GN.PENDING)
    p.warnFx = T.vfx("Gnar_Transform_Warning_Yellow", { model = true, track = GN.PENDING })
    T.play("sfx_Gnar_GnarTransformSoon_OnBuffActivate", 0.6)
end
function GN.toMega(T)
    local p, player = GN.p(T), T.player()
    p.pending = nil
    T.vfxStop(p.warnFx)
    p.mega, p.megaLeft = true, T.frames(GN.MEGA_TIME)
    local pv = D.passive.calc
    local hp = 100 + 43 * ((T.level and T.level() or 1) - 1)   -- Mega's base health minus Mini's: 100 -> 831
    T.buff("mega", { hp = hp, armor = pv.TotalMegaGnarArmor(T), mr = pv.TotalMegaGnarMR(T), ad = pv.TotalMegaGnarAD(T), seconds = GN.MEGA_TIME + 1 })
    T.heal(player, hp)
    T.vfx("Gnar_P_Transform_Large", { pos = player.Position })
    T.vfx("Gnar_P_Transform_Twister", { pos = player.Position })
    T.play("sfx_Gnar_GnarTransform_OnBuffActivate", 0.8)
    GN.body(T)
    GN.bodyPlay(T, "gnarbig_idle1_in")
    T.recache()
end
function GN.toMini(T)
    local p, player = GN.p(T), T.player()
    p.mega, p.megaLeft, p.rage, p.tired = false, nil, 0, T.frames(D.passive.dv.TiredDuration)
    T.endBuff("mega")
    GN.setSpells(T, false)
    GN.body(T)
    T.vfx("Gnar_P_Transform_Small", { pos = player.Position })
    T.play("sfx_Gnar_GnarTransformBack_buffactivate", 0.8)
    GN.haste(T)
    T.recache()
end
function GN.rageTick(T, player)
    local p = GN.p(T)
    p.idle = (p.idle or 0) + 1
    if p.tired and p.tired > 0 then p.tired = p.tired - 1 end
    if p.mega then
        p.megaLeft = p.megaLeft - 1
        p.rage = 100 * p.megaLeft / T.frames(GN.MEGA_TIME)
        if p.megaLeft <= 0 then GN.toMini(T) end
        return
    end
    if p.pending then
        p.pending = p.pending - 1
        if p.pending <= 0 then GN.toMega(T) end
        return
    end
    local g = p.gen
    if g then
        g.next = g.next - 1
        if g.next <= 0 then
            g.next, g.ticks = T.frames(0.5), g.ticks - 1
            GN.addRage(T, g.per)
            if g.ticks <= 0 then p.gen = nil end
        end
    end
    if p.idle > T.frames(GN.RAGE_IDLE) and p.rage > 0 then p.rage = math.max(0, p.rage - GN.RAGE_DECAY / T.FPS) end
end
-- every ability: at full Rage it makes him Mega now
function GN.cast(T)
    if GN.p(T).pending then GN.toMega(T) end
end

-- Mega Gnar's body: a pet that stands where he does and plays what he does
function GN.body(T)
    local p, player = GN.p(T), T.player()
    if not p.mega then
        if p.big then p.big.gone = true; local l = T.pets(); for i = #l, 1, -1 do if l[i] == p.big then table.remove(l, i) end end end
        p.big = nil
        return
    end
    if p.big and not p.big.gone then return end
    p.big = T.pet({ model = "gnar_big", pos = player.Position, seconds = 1e7, ms = 0, range = 0,
        anims = { idle = "gnarbig_idle1_base", run = "gnarbig_run", attacks = { "gnarbig_attack1" }, death = "gnarbig_idle1_base",
                  dormant = "gnarbig_idle1_base" },
        lens = GN.BIG_LENS })
    p.big.dormant = true
end
function GN.bodyPlay(T, anim)
    local c = GN.p(T).big
    if c then c.anim, c.time, c.flags = anim, 0, 2 end
end
function GN.bodyTick(T, player)
    local c = GN.p(T).big
    if not c then return end
    c.pos, c.dormant, c.left = player.Position, true, 1e7
    local v = player.Velocity
    local moving = v:Length() > 0.6
    c.o.anims.dormant = moving and "gnarbig_run" or "gnarbig_idle1_base"
    local face = T.S.attackTarget and alive(T.S.attackTarget) and (T.S.attackTarget.Position - player.Position) or (moving and v or nil)
    if face and face:Length() > 0.1 then c.yaw = math.atan(face.X, face.Y) end
    if moving and c.flags ~= 2 then c.time = c.time + (v:Length() * T.FPS / T.LU / GN.MEGA_RUN - 1) / T.FPS end
end

-- Hyper (Mini): every third attack or ability hit on one enemy adds MiniTotalDamage plus a share of its max health
-- (MiniMonsterCap on monsters) and gives a burst of move speed (more with GNAR!'s rank)
function GN.haste(T)
    local pct = D.R.dv.RHyperMovementSpeedPercent[T.rank("R") + 1] / 100
    T.buff("hyper", { ms = pct, seconds = D.W.dv.MiniHasteDuration, decay = true })
    T.vfx("Gnar_W_Buff", { model = true, track = D.W.dv.MiniHasteDuration })
    T.play("sfx_Gnar_GnarWBuff_OnBuffActivate", 0.5)
end
function GN.hyper(T, e)
    local p, player = GN.p(T), T.player()
    if p.mega or e.isGrid or T.rank("W") < 1 or not alive(e) then return end
    local h = GetPtrHash(e)
    local m = p.marks[h]
    if not m or m.left <= 0 then m = { n = 0 }; p.marks[h] = m end
    T.vfxStop(m.fx)
    m.n, m.left, m.e = m.n + 1, T.frames(D.W.dv.MiniMarkDuration), e
    if m.n > D.W.dv.MiniMaxStacks then
        p.marks[h] = nil
        local r = T.rank("W")
        T.damage(player, e, T.calc(D.W, "MiniTotalDamage", r), "magic")
        T.maxHpDamage(player, e, T.val(D.W.dv.MiniPercentHPDamage, r), "magic", D.W.dv.MiniMonsterCap)
        T.vfx("Gnar_P_counter_pop", { follow = e, height = T.midHeight(e) })
        T.play("sfx_Gnar_GnarWHit_hit", 0.6)
        GN.haste(T)
    else
        m.fx = T.vfx(m.n == 1 and "Gnar_P_Counter1" or "Gnar_P_Counter2", { follow = e, height = T.midHeight(e) + 20, track = D.W.dv.MiniMarkDuration })
    end
end
function GN.markTick(T)
    local p = GN.p(T)
    for h, m in pairs(p.marks) do
        m.left = m.left - 1
        if m.left <= 0 or not alive(m.e) then T.vfxStop(m.fx); p.marks[h] = nil end
    end
end

-- Boomerang Throw: out 1125, slowing as it goes; the first enemy it hits turns it back early. Coming back it
-- speeds up toward where he was at its turn and flies up to 3000; enemies are hit once each (after the first at
-- half damage); catching it takes 40% off the cooldown
function GN.boomerang(T, ctx)
    local p, player = GN.p(T), ctx.player
    ctx.hits = {}
    T.play("sfx_Gnar_GnarQMissile_OnMissileLaunch", 0.6)
    T.vo("vo_Gnar_GnarQ_cast3D", 0.3)
    local b = { ctx = ctx, pos = player.Position, dir = ctx.dir, speed = GN.Q_SPEED, travelled = 0, back = false, n = 0,
                fx = T.vfx("Gnar_Q_mis", { pos = player.Position, dir = ctx.dir, height = 60, track = 10 }) }
    p.booms[#p.booms + 1] = b
end
function GN.boomHit(T, b, e)
    local ctx, sp = b.ctx, D.Q
    local h = GetPtrHash(e)
    if ctx.hits[h] then return end
    ctx.hits[h] = true
    local dmg = T.calc(sp, "MiniTotalDamage", ctx.rank) * (b.n > 0 and sp.dv.MiniSubsequentMult or 1)
    T.damage(ctx.player, e, dmg, "physical")
    T.slow(e, T.val(sp.dv.SlowAmount, ctx.rank), sp.dv.SlowDuration)
    T.vfx("Gnar_Q_hit", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Gnar_GnarQ_hit", 0.6)
    if b.n == 0 then GN.addRage(T, tier(GN.RAGE_Q) * (T.isChampion(e) and 1 or 0.125)) end
    b.n = b.n + 1
    GN.hyper(T, e)
end
function GN.turn(T, b, player)
    b.back, b.speed, b.travelled = true, GN.Q_BACK_SPEED, 0
    local d = player.Position - b.pos
    b.dir = d:Length() > 1 and d:Normalized() or b.dir * -1
    T.play("sfx_Gnar_GnarQMissileReturn_OnMissileLaunch", 0.5)
end
function GN.boomTick(T, player)
    local p = GN.p(T)
    for i = #p.booms, 1, -1 do
        local b = p.booms[i]
        local step = T.perFrame(b.speed)
        local done = false
        for _, e in ipairs(T.inLine(b.pos, b.dir, step, T.lu(b.back and GN.Q_BACK_WIDTH or GN.Q_WIDTH))) do
            if not e.isGrid and T.validTarget(e) then
                local first = b.n == 0 and not b.back
                GN.boomHit(T, b, e)
                if first then GN.turn(T, b, player); break end
            end
        end
        b.pos = b.pos + b.dir * step
        b.travelled = b.travelled + step
        if b.back then
            b.speed = math.min(GN.Q_BACK_MAX, b.speed + GN.Q_BACK_ACCEL / T.FPS)
            if b.pos:Distance(player.Position) <= T.lu(GN.Q_CATCH) + player.Size then
                done = true
                local st = T.state().s.Q
                st.cd = math.max(0, st.cd - T.frames(T.val(D.Q.cd, b.ctx.rank)) * D.Q.dv.MiniCDRefund)
                T.vfx("Gnar_Q_Catch_Spindown", { model = true })
                T.play("sfx_Gnar_GnarQCatch_hit", 0.6)
                if not p.mega then T.playAction("gnar_spell1_catch", 1, nil, true) end
            elseif b.travelled >= T.lu(D.Q.dv.MiniReturnRange) or not T.room():IsPositionInRoom(b.pos, 0) then
                done = true
                T.vfx("Gnar_Q_Boomerang_end_point_BV2", { pos = b.pos })
            end
        else
            b.speed = math.max(200, b.speed - GN.Q_DECEL / T.FPS)
            if b.travelled >= T.lu(GN.Q_RANGE) or not T.room():IsPositionInRoom(b.pos, 0) then GN.turn(T, b, player) end
        end
        T.moveVfx(b.fx, b.pos, b.dir)
        if done then T.vfxStop(b.fx); table.remove(p.booms, i) end
    end
end

-- Boulder Toss: bursts on the first enemy or at its end (MegaAoERadius), and the boulder stays there for 6 s;
-- picking it up takes 70% off the cooldown
function GN.boulder(T, ctx)
    local p, player = GN.p(T), ctx.player
    GN.bodyPlay(T, "gnarbig_spell1")
    T.vfx("GnarBig_Q_Rock_Cas", { model = true })
    local function land(at)
        T.vfx("GnarBig_Q_Rock_Explosion", { pos = at })
        T.play("sfx_Gnar_GnarBigQMissile_hit", 0.7)
        local dv = D.Q.dv
        for _, e in ipairs(T.enemiesNear(at, T.lu(dv.MegaAoERadius))) do
            if not e.isGrid and T.validTarget(e) then
                T.damage(player, e, T.calc(D.Q, "MegaTotalDamage", ctx.rank), "physical")
                T.slow(e, T.val(dv.MegaSlowAmount, ctx.rank), dv.MegaSlowDuration)
                T.vfx("GnarBig_Q_Rock_Hit", { follow = e, height = T.midHeight(e) })
            end
        end
        local pos = T.room():GetClampedPosition(at, 10)
        p.rocks[#p.rocks + 1] = { pos = pos, left = T.frames(dv.MegaBoulderLifetime), age = 0, rank = ctx.rank,
                                  fx = T.vfx("GnarBig_Q_Rock_Ground", { pos = pos, track = dv.MegaBoulderLifetime }) }
    end
    local m = T.launch(ctx, { dir = ctx.dir, range = GN.BQ_RANGE, speed = GN.BQ_SPEED, width = GN.BQ_WIDTH, height = 90,
        vfx = "GnarBig_Q_Rock", onArrive = function(T, c, e) land(e.Position) end })
    m.onEnd = function(T, c, at) land(at) end
    T.play("sfx_Gnar_GnarBigQMissile_OnMissileLaunch", 0.6)
end
function GN.rockTick(T, player)
    local p = GN.p(T)
    for i = #p.rocks, 1, -1 do
        local r = p.rocks[i]
        r.left, r.age = r.left - 1, r.age + 1
        if r.age >= T.frames(GN.BQ_PICKUP_DELAY) and r.pos:Distance(player.Position) <= T.lu(D.Q.dv.MegaPickupAndLolipopRadius) then
            local st = T.state().s.Q
            st.cd = math.max(0, st.cd - T.frames(T.val(D.Q.cd, r.rank)) * D.Q.dv.MegaCDRefund)
            T.vfx("GnarBig_Q_GotRock", { model = true })
            T.vfx("Gnar_Q_Rock_Pickup_01", { pos = r.pos })
            T.play("sfx_Gnar_GnarBigQ_pickup", 0.6)
            r.left = 0
        end
        if r.left <= 0 then T.vfxStop(r.fx); table.remove(p.rocks, i) end
    end
end

-- Wallop: a 550 x 200 slam ahead of him: MegaTotalDamage and a stun
function GN.wallop(T, ctx)
    local player = ctx.player
    T.vfx("GnarBig_W_Swoosh", { pos = player.Position, dir = ctx.dir })
    T.vfx("Gnar_W_Big_Beam", { pos = player.Position + ctx.dir * T.lu(275), dir = ctx.dir })
    T.play("sfx_Gnar_GnarBigW_hit2", 0.7)
    local dv = D.W.dv
    for _, e in ipairs(T.inLine(player.Position, ctx.dir, T.lu(dv.MegaLength), T.lu(dv.MegaWidth / 2))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(D.W, "MegaTotalDamage", ctx.rank), "physical")
            T.stun(e, dv.MegaStunDuration)
            T.vfx("GnarBig_W_hit", { follow = e, height = T.midHeight(e) })
        end
    end
end

-- Hop (Mini): a leap that bounces off whatever he lands on (525 more the same way; an enemy takes MiniTotalDamage
-- and is slowed 80%), with MinibAS attack speed for 6 s. Crunch (Mega): a leap that lands with MegaTotalDamage
-- around him, slowing those right under him
function GN.leap(T, ctx)
    local player, sp = ctx.player, D.E
    local dv = sp.dv
    local mega = GN.mega(T)
    local to = T.room():GetClampedPosition(T.clamp(player.Position, ctx.point or ctx.aim or player.Position, mega and dv.MegaRange or dv.MiniRange), 10)
    local dir = (to - player.Position):Length() > 1 and (to - player.Position):Normalized() or ctx.dir
    if mega then
        GN.bodyPlay(T, "gnarbig_spell3")
        T.dash(ctx, to, GN.E_SPEED, { onEnd = function()
            local at = player.Position
            T.vfx("Gnar_E_Big_AoE", { pos = at })
            T.play("sfx_Gnar_GnarBigE_hit", 0.7)
            for _, e in ipairs(T.enemiesNear(at, T.lu(dv.MegaDamageAoE))) do
                if not e.isGrid and T.validTarget(e) then
                    T.damage(player, e, T.calc(sp, "MegaTotalDamage", ctx.rank), "physical")
                    T.vfx("GnarBig_E_Land_Hit", { follow = e, height = T.midHeight(e) })
                    if e.Position:Distance(at) <= T.lu(dv.MegaSlowAoE) then T.slow(e, -dv.MoveSpeedMod, dv.SlowDuration) end
                end
            end
        end })
        return
    end
    T.vo("vo_Gnar_GnarE_cast3D", 0.3)
    T.buff("hop", { as = T.val(dv.MinibAS, ctx.rank), seconds = dv.MiniASDuration })
    T.vfx("Gnar_E_Attack_Speed", { model = true, track = dv.MiniASDuration })
    T.vfx("Gnar_E_Trail", { model = true, track = 1 })
    T.dash(ctx, to, GN.E_SPEED, { onEnd = function()
        local at = player.Position
        local on
        for _, e in ipairs(T.enemiesNear(at, T.lu(T.val(sp.radius, 1) or 150))) do
            if not e.isGrid and T.validTarget(e) then on = e; break end
        end
        if not on then return end
        T.damage(player, on, T.calc(sp, "MiniTotalDamage", ctx.rank), "physical")
        T.slow(on, -dv.MoveSpeedMod, dv.SlowDuration)
        T.vfx("Gnar_E_Bounce_Enemy", { follow = on, height = T.midHeight(on) })
        T.play("sfx_Gnar_GnarEBounceEnemy_hit", 0.7)
        GN.hyper(T, on)
        T.playAction("gnar_spell3_bounce", 1, dir, false)
        local to2 = T.room():GetClampedPosition(at + dir * T.lu(dv.MiniBounceRange), 10)
        T.dash(ctx, to2, GN.E_SPEED)
    end })
end

-- GNAR!: everything within 475 is thrown 500 the way he aims: Damage and a slow, or WallDamage and a stun for
-- those that meet a wall (the room's edge or a rock)
function GN.wallAt(pos)
    local room = T.room()
    return not room:IsPositionInRoom(pos, 0) or room:GetGridCollisionAtPos(pos) >= GridCollisionClass.COLLISION_OBJECT
end
function GN.gnar(T, ctx)
    local player, sp = ctx.player, D.R
    local dv = sp.dv
    GN.bodyPlay(T, "gnarbig_spell4")
    T.vfx("Gnar_R_Cas_Red", { pos = player.Position, dir = ctx.dir })
    T.vfx("GnarBig_R_Cracks", { pos = player.Position, dir = ctx.dir })
    local cc = T.val(dv.RCCDuration, ctx.rank)
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(dv.RAoESize))) do
        if not e.isGrid and T.validTarget(e) then
            local wall = false
            for s = 1, 10 do
                if GN.wallAt(e.Position + ctx.dir * T.lu(dv.RKnockbackDistance * s / 10)) then wall = true; break end
            end
            T.vfx("Gnar_R_Tar", { follow = e, height = T.midHeight(e) })
            if wall then
                T.damage(player, e, T.calc(sp, "WallDamage", ctx.rank), "physical")
                T.stun(e, cc)
                T.vfx("Gnar_R_Land_Wall", { follow = e, height = T.midHeight(e) })
                T.vfx("Gnar_R_Stun", { follow = e, height = T.midHeight(e) + 30, track = cc })
            else
                T.damage(player, e, T.calc(sp, "Damage", ctx.rank), "physical")
                T.slow(e, dv.RSlowPercent / 100, cc)
                T.vfx("Gnar_R_Land", { follow = e, height = T.midHeight(e) })
            end
            T.knockback(e, e.Position - ctx.dir * 10, dv.RKnockbackDistance)
        end
    end
    T.play("sfx_Gnar_GnarR_hit", 0.8)
end

local kit = T.define("gnar", {
    base = { hp = 540, hpLvl = 79, regen = 4.5, regenLvl = 1.25, ad = 60, adLvl = 3.2, armor = 32, armorLvl = 3.7, mr = 30, mrLvl = 1.3, ms = 335, range = 175, as = 0.625, asLvl = 0.06, windupOffset = -0.154 },
    -- Rage (hooks.resource), no mana
    anims = {
        idle = "gnar_idle1", run = "gnar_run1", death = "gnar_death", runSpeed = 335,   -- no feet in the bins: base move speed
        spawn = "gnar_recall_return",   -- played in the recall arrival beam
        len = {
            gnar_attack1 = 2.03, gnar_attack1_fast = 2.03, gnar_attack2 = 2.03, gnar_attack2_fast = 2.03,
            gnar_channel_loop = 1.03, gnar_channel_wndup = 1.37, gnar_crit1 = 2.03, gnar_crit2 = 2.03,
            gnar_dance_in = 2.77, gnar_dance_loop = 16.23, gnar_dance_start = 16.83, gnar_death = 1.37,
            gnar_idle1 = 4.03, gnar_idle1_alt_a = 4.03, gnar_idle1_alt_b = 5.53, gnar_idle1_alt_c = 4.7,
            gnar_idle1_alt_d = 4.87, gnar_idle1_in = 0.87, gnar_idle1_in2 = 0.7, gnar_idle2_in = 0.9,
            gnar_idle_tantrum = 2.03, gnar_idlerage = 2.03, gnar_idlerage_2 = 2.03, gnar_joke = 6.17,
            gnar_knockup_in = 0.43, gnar_knockup_loop = 1.13, gnar_laugh = 7.37, gnar_rage1_move = 1.03,
            gnar_rage1_run = 0.83, gnar_rage1_stop = 1.03, gnar_recall = 8.7, gnar_recall_return = 2.03,
            gnar_revert = 1.37, gnar_revert_scale = 1.33, gnar_run1 = 1.63, gnar_run1_in = 0.83,
            gnar_run2 = 1.63, gnar_scale_base = 0.03, gnar_spell1 = 1.7, ["gnar_spell1_-180"] = 1.27,
            ["gnar_spell1_-90"] = 1.27, gnar_spell1_0 = 1.27, gnar_spell1_180 = 1.27, gnar_spell1_90 = 1.27,
            gnar_spell1_catch = 1.1, gnar_spell3_bounce = 1.03, gnar_spell3_jump = 1.1, gnar_stunned = 1.37,
            gnar_tailhair_in = 1.03, gnar_tailhair_out = 1.03, gnar_taunt = 4.37,
        },
        impact = { gnar_attack1 = 8, gnar_attack2 = 8, gnar_crit1 = 8 },   -- castFrame
    },
    attack = {
        anims = { "gnar_attack1", "gnar_attack2" }, crit = "gnar_crit1",
        snd = { "sfx_Gnar_GnarBasicAttack", "sfx_Gnar_GnarBasicAttack2" },
        missile = { vfx = "Gnar_BA_mis", speed = 1500 },
        hit = "Gnar_BA_Tar", critHit = "Gnar_BA_Tar",
    },
    greet = "vo_Gnar_Move2DStandard",
    killVo = "vo_Gnar_Laugh3DGeneral",
    passive = {
        name = "Rage Gene",
        dv = { MegaHealthStartingValue = 100, MegaHealthEndingValue = 831, TiredDuration = 15 },
        calc = {
            TotalAttackRange = function(T, v, c) return T.byLevel(225, 325) end,   -- the wiki: Mini's range 400 -> 500
            TotalMS = function(T, v, c) return T.byLevel(0, 20) end,               -- the wiki: 0 -> 20
            TotalAS = function(T, v, c) return GN.MINI_AS end,                     -- the wiki: a flat 5.5%
            TotalMegaGnarHealth = function(T, v, c) return T.byLevel(v("MegaHealthStartingValue"), v("MegaHealthEndingValue")) end,
            TotalMegaGnarArmor = function(T, v, c) return T.byLevel(3.5, 54.5) end,
            TotalMegaGnarMR = function(T, v, c) return T.byLevel(3.5, 63) end,
            TotalMegaGnarAD = function(T, v, c) return T.byLevel(6, 48.5) end,
        },
        pct = { TotalAS = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Boomerang Throw (Mini) / Boulder Toss (Mega): GN.boomerang, GN.boulder
    Q = {
        name = "Boomerang Throw", spell = "GnarQ",
        kind = "line",
        cd = { 17.5, 16, 14.5, 13, 11.5, 10, 10 }, cast = 0.25, anim = "gnar_spell1_0", range = GN.Q_RANGE, width = GN.Q_WIDTH,
        snd = { hit = false },   -- the cast sounds come from the spell names
        dv = { MiniBaseDamage = { 5, 5, 45, 85, 125, 165, 205 }, SlowAmount = { 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.4 }, MiniSubsequentMult = 0.5, MiniCDRefund = 0.4, SlowDuration = 2, MiniReturnRange = 3000, MegaBaseDamage = { 45, 45, 90, 135, 180, 225, 270 }, MegaPickupAndLolipopRadius = 200, MegaBoulderLifetime = 6, MegaCDRefund = 0.7, MegaAoERadius = 280, MegaSlowAmount = { 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55 }, MegaSlowDuration = 2 },
        calc = {
            MiniTotalDamage = function(T, v, c) return v("MiniBaseDamage") + 1.35 * T.totalAd() end,
            MegaTotalDamage = function(T, v, c) return v("MegaBaseDamage") + 1.5 * T.totalAd() end,
        },
        fire = function(T, ctx)
            GN.cast(T)
            if GN.megaSpells(T) then GN.boulder(T, ctx) else GN.boomerang(T, ctx) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hyper (Mini, passive: GN.hyper) / Wallop (Mega): GN.wallop
    W = {
        name = "Hyper", spell = "GnarW",
        kind = "self",
        cd = 7, cast = 0,
        snd = { hit = false },
        dv = { MiniBaseDamage = { 0, 0, 10, 20, 30, 40, 50 }, MiniPercentHPDamage = { 0.04, 0.06, 0.08, 0.1, 0.12, 0.14, 0.16 }, MiniHasteDuration = 3, MiniMarkDuration = 3.5, MiniMonsterCap = 300, MegaBaseDamage = { 15, 45, 75, 105, 135, 165, 195 }, MegaStunDuration = 1.25, MegaLength = 550, MegaWidth = 200, MiniMaxStacks = 2 },
        calc = {
            MiniTotalDamage = function(T, v, c) return v("MiniBaseDamage") + 1 * T.ap() end,
            MegaTotalDamage = function(T, v, c) return v("MegaBaseDamage") + 1 * T.totalAd() end,
            HyperMS = function(T, v, c) return D.R.dv.RHyperMovementSpeedPercent[T.rank("R") + 1] end,
        },
        canCast = function(T) return GN.megaSpells(T) end,   -- Hyper is passive
        fire = function(T, ctx) GN.cast(T); GN.wallop(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hop (Mini) / Crunch (Mega): GN.leap
    E = {
        name = "Hop", spell = "GnarE",
        kind = "circle",
        cd = { 24.5, 22, 19.5, 17, 14.5, 12, 12 }, cast = 0, anim = "gnar_spell3_jump", range = 475, radius = 150,
        snd = { hit = false },
        dv = { MinibAS = { 0.35, 0.4, 0.45, 0.5, 0.55, 0.6, 0.65 }, MiniASDuration = 6, MiniDamage = { 15, 50, 85, 120, 155, 190, 225 }, MiniRange = 475, MiniBounceRange = 525, MoveSpeedMod = -0.8, SlowDuration = 0.5, MegaDamage = { 45, 80, 115, 150, 185, 220, 255 }, MegaRange = 675, MegaSlowAoE = 200, MegaDamageAoE = 375, TravelTime = 0.6, MiniTotalDamageHPRatio = 0.06, MegaTotalDamageHPRatio = 0.06 },
        calc = {
            MiniTotalDamage = function(T, v, c) return v("MiniDamage") + v("MiniTotalDamageHPRatio") * T.maxHp() end,
            MegaTotalDamage = function(T, v, c) return v("MegaDamage") + v("MegaTotalDamageHPRatio") * T.maxHp() end,
        },
        fire = function(T, ctx) GN.cast(T); GN.leap(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- GNAR! (Mega only; Mini's rank raises Hyper's speed): GN.gnar
    R = {
        name = "GNAR!", spell = "GnarR",
        kind = "line",
        cd = { 0, 90, 60, 30, 0, 0, 0 }, cast = 0.25, range = 500, width = 475,
        snd = { hit = false },
        dv = { RBaseDamage = { 100, 200, 300, 400, 500, 600, 700 }, RHyperMovementSpeedPercent = { 20, 40, 60, 80, 100, 120, 140 }, RCCDuration = { 1, 1.25, 1.5, 1.75, 2, 2.25, 2.5 }, RAoESize = 475, RKnockbackDistance = 500, RSlowPercent = 45, RWallHitDamageMultiplier = 150 },
        calc = {
            Damage = function(T, v, c) return v("RBaseDamage") + 1 * T.ap() + 0.5 * T.bonusAd() end,
            WallDamage = function(T, v, c) return (c("Damage")) * ((v("RWallHitDamageMultiplier")) * (0.01)) end,
        },
        canCast = function(T) return GN.megaSpells(T) end,
        fire = function(T, ctx) GN.cast(T); GN.gnar(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K)
            K.p = { rage = 0, idle = 0, mega = false, spells = "mini", marks = {}, booms = {}, rocks = {} }
            GN.restoreMini()   -- a new run starts as Mini Gnar
        end,
        resource = function(T) return GN.p(T).rage or 0, 100 end,
        ranged = function(T) return not GN.mega(T) end,
        range = function(T, player, r) if not GN.mega(T) then return r + D.passive.calc.TotalAttackRange(T) end end,
        asBonus = function(T) return GN.mega(T) and 0 or GN.MINI_AS end,
        speedMult = function(T) if GN.mega(T) then return 1 end return 1 + D.passive.calc.TotalMS(T) / D.base.ms end,
        modelScale = function(T) if GN.mega(T) then return 0.02 end end,   -- the Mega Gnar pet is his body
        icon = function(T, k) if GN.megaSpells(T) then return "icon_c" .. k:lower() end end,
        attackAnim = function(T, n, player, t)
            if not GN.mega(T) then return end
            local a = n % 2 == 0 and "gnarbig_attack1" or "gnarbig_attack2"
            GN.bodyPlay(T, a)
            return a, n % 2 == 0 and "sfx_Gnar_GnarBigBasicAttack" or "sfx_Gnar_GnarBigBasicAttack2"
        end,
        autoHitVfx = function(T, crit) if GN.mega(T) then return crit and "GnarBig_BA_Crit_Tar" or "GnarBig_BA_tar" end end,
        onAutoHit = function(T, player, t)
            if t.isGrid then return end
            GN.addRage(T, tier(GN.RAGE_AUTO) * (T.isChampion(t) and 1 or 0.5))
            GN.hyper(T, t)
        end,
        dealing = function(T, e, dmg) if not e.isGrid then GN.combat(T) end end,
        onDamage = function(T, player, dmg) GN.combat(T) end,
        tick = function(T, player)
            GN.rageTick(T, player)
            GN.bodyTick(T, player)
            GN.markTick(T)
            GN.boomTick(T, player)
            GN.rockTick(T, player)
        end,
        newRoom = function(T, player)   -- the Mega body (a pet) comes along on its own
            local p = GN.p(T)
            for _, b in ipairs(p.booms) do T.vfxStop(b.fx) end
            for _, r in ipairs(p.rocks) do T.vfxStop(r.fx) end
            for _, m in pairs(p.marks) do T.vfxStop(m.fx) end
            p.booms, p.rocks, p.marks = {}, {}, {}
        end,
    },
}) D = kit.def
