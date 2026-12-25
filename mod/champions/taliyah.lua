-- Taliyah. Numbers from ../reference/league/taliyah (scripts/champ_info.py taliyah), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local TA = {}
TA.NEAR = 150                              -- how near terrain counts for Rock Surfing (the wiki gives no number)
TA.P_HOLD, TA.P_STEP, TA.P_BLOCK = 0.4, 0.25, 2   -- wiki: in range 0.4 s, then 25% of the bonus every 0.25 s; 2 s static cooldown
TA.Q_TIMES = { 0, 0.5, 1, 1.25, 1.5 }      -- wiki: 5 shards over 1.5 s, the 2nd and 3rd over 1 s, the 4th and 5th over 0.5 s
TA.Q_SPEED = 2700                          -- TaliyahQMis: 3600 slowing at 5000/s to 1800, ~2700 on average over 1000
TA.Q_W, TA.Q_BIG_SPEED = 100, 2000         -- TaliyahQMis / TaliyahQMisBig
TA.W_DELAY = 0.792                         -- wiki: the eruption comes 0.792 s after the cast starts
TA.W_AIM = 1.5                             -- most seconds W's direction can be dragged before it goes off
TA.W_THROW_TIME = 1                        -- wiki: knocked ThrowDistance over 1 s
TA.E_ROWS, TA.E_RADIUS, TA.E_ANGLE = 6, 800, 80   -- wiki: 22 stones in 6 rows (2, then 4) over an 80 degree, 800 cone
TA.DASH_SPEED = 8                          -- an Isaac monster moving faster than this (px/frame) is dashing or knocked
TA.R_BUILD, TA.R_SURF, TA.R_JUMP_SPEED = 2000, 1500, 1200   -- MissileSpeed; the wiki's surf and jump-off speeds
TA.R_JUMP_AFTER = 0.75                     -- wiki: she can jump off 0.75 s into the surf
TA.R_STEP, TA.R_HALF = 110, 60             -- a wall chunk every 110 units; mLineWidth 120
TA.R_CHANNEL = 1                           -- mChannelDuration: she can opt in to surfing meanwhile
TA.R_KNOCKUP = 0.5                         -- champions caught by the rising wall are knocked aside (the wiki gives no time)

function TA.p(T) return T.state().p end

-- terrain within reach: rocks, walls and the room's edge, or Weaver's Wall
function TA.blocked(T, pos)
    local room = Game():GetRoom()
    if not room:IsPositionInRoom(pos, 0) then return true end
    local c = room:GetGridCollisionAtPos(pos)
    if c ~= GridCollisionClass.COLLISION_NONE and c ~= GridCollisionClass.COLLISION_PIT then return true end
    return false
end
function TA.nearWall(T, player)
    local r = player.Size + T.lu(TA.NEAR)
    for i = 0, 7 do
        if TA.blocked(T, player.Position + Vector(r, 0):Rotated(i * 45)) then return true end
    end
    for _, w in ipairs(TA.p(T).walls) do
        if TA.segDist(player.Position, TA.wallA(w), TA.wallB(w)) < r then return true end
    end
    return false
end

-- Rock Surfing: near terrain for P_HOLD s ramps the bonus up a quarter at a time; 3 s away ramps it down; combat and
-- casting stop it for P_BLOCK s
function TA.combat(T)
    local p = TA.p(T)
    p.block = T.frames(TA.P_BLOCK)
    if p.ramp > 0 then TA.setRamp(T, 0) end
end
function TA.setRamp(T, v)
    local p = TA.p(T)
    local full = p.ramp >= 1
    p.ramp = v
    if v > 0 then
        T.buff("RockSurfing", { ms = T.calc(D.passive, "TotalMS", 1) * v, seconds = 1e5 })
        if not p.pFx then p.pFx = T.vfx("Taliyah_P_Buf", { model = true, track = 1e5 }) end
    else
        T.endBuff("RockSurfing")
        T.vfxStop(p.pFx); p.pFx = nil
    end
    if v >= 1 and not full then T.play("sfx_Taliyah_TaliyahPWallSpeedFullyRamped_OnBuffActivate", 0.6) end
    if full and v < 1 then T.play("sfx_Taliyah_TaliyahPWallSpeedFullyRamped_OnBuffDeactivate", 0.5) end
end
function TA.passiveTick(T, player)
    local p = TA.p(T)
    if p.block > 0 then p.block = p.block - 1; return end
    if TA.nearWall(T, player) then p.near, p.away = p.near + 1, 0 else p.near, p.away = 0, p.away + 1 end
    p.step = p.step + 1
    if p.step < T.frames(TA.P_STEP) then return end
    p.step = 0
    if p.near >= T.frames(TA.P_HOLD) and p.ramp < 1 then TA.setRamp(T, math.min(1, p.ramp + 0.25))
    elseif p.away >= T.frames(D.passive.dv.FallOffTime) and p.ramp > 0 then TA.setRamp(T, math.max(0, p.ramp - 0.25)) end
end

-- Worked Ground: GroundExhaustRadius around where a volley was cast, for GroundExhaustDuration s
function TA.ground(T)
    local K = T.state()
    if not K then return nil end
    local pos = T.player().Position
    for i, g in ipairs(K.p.ground) do
        if pos:Distance(g.pos) <= T.lu(D.Q.dv.GroundExhaustRadius) then return g, i end
    end
end
function TA.addGround(T, pos)
    local p, q = TA.p(T), D.Q
    p.ground[#p.ground + 1] = { pos = pos, left = T.frames(q.dv.GroundExhaustDuration),
        fx = T.vfx("Taliyah_Q_aoe", { pos = pos, track = q.dv.GroundExhaustDuration }) }
end
function TA.consume(T, g, i)
    T.vfxStop(g.fx)
    table.remove(TA.p(T).ground, i)
    T.vfx("Taliyah_Q_cas_aoe_exhausted", { pos = g.pos })
end

-- a shard shatters on the first enemy hit: RockDamage around it, less to enemies this volley already hit
function TA.shard(T, player, v, at)
    local q = D.Q
    T.vfx("Taliyah_Q_Tar_AOE", { pos = at })
    T.play("sfx_Taliyah_TaliyahQMis_OnHit", 0.7)
    for _, e in ipairs(T.enemiesNear(at, T.lu(q.dv.AoERadius))) do
        local h = GetPtrHash(e)
        local mult = v.hit[h] and (1 - q.dv.ExtraMissileReducedDamagePercent / 100) or 1
        v.hit[h] = true
        T.damage(player, e, T.calc(q, "RockDamage", v.rank) * mult, "magic", true)
        T.vfx("Taliyah_Q_Tar", { follow = e, height = T.midHeight(e) })
    end
end
function TA.volleyTick(T, player)
    local p = TA.p(T)
    local v = p.volley
    if not v then return end
    v.t = v.t + 1
    local nxt = TA.Q_TIMES[v.n + 1]
    if nxt and v.t >= T.frames(nxt) then
        v.n = v.n + 1
        T.play("sfx_Taliyah_TaliyahQMis_OnMissileLaunch", 0.6)
        T.launch(v.ctx, { from = player.Position, dir = v.dir, range = D.Q.range, speed = TA.Q_SPEED, width = TA.Q_W,
            height = 40, vfx = "Taliyah_Q_mis",
            onArrive = function(T, c, e) TA.shard(T, player, v, e.Position) end })
    end
    if v.n >= #TA.Q_TIMES then p.volley = nil end
end
-- the boulder (cast on Worked Ground): BigRockDamage to the first enemy hit, RockDamage around it, everyone Slowed
function TA.boulder(T, ctx)
    local player, q = ctx.player, D.Q
    T.play("sfx_Taliyah_TaliyahQMisBig_cast", 0.8)
    T.play("sfx_Taliyah_TaliyahQMisBig_missilecast", 0.7)
    T.vfx("Taliyah_Q_2_Cas", { model = true })
    T.launch(ctx, { dir = ctx.dir, range = q.range, speed = TA.Q_BIG_SPEED, width = TA.Q_W, height = 40, vfx = "Taliyah_Q_mis_Slow",
        onArrive = function(T, c, first)
            local at = first.Position
            T.vfx("Taliyah_Q_Tar_AOE_2", { pos = at })
            T.play("sfx_Taliyah_TaliyahQMisBig_hit", 0.8)
            for _, e in ipairs(T.enemiesNear(at, T.lu(q.dv.AoERadiusBig))) do
                local big = GetPtrHash(e) == GetPtrHash(first)
                T.damage(player, e, T.calc(q, big and "BigRockDamage" or "RockDamage", c.rank), "magic", true)
                T.slow(e, T.val(q.dv.SlowPercent, c.rank), q.dv.SlowDuration)
                T.vfx("Taliyah_Q_Tar_2", { follow = e, height = T.midHeight(e) })
            end
        end })
end

-- Seismic Shove is a vector cast: W marks the spot, the cursor on release gives the direction (no drag: toward
-- Taliyah)
function TA.wTick(T, player)
    local p = TA.p(T)
    local w = p.w
    if not w then return end
    w.t = w.t + 1
    if not w.go then
        local held = Input.IsButtonPressed(T.KEYS.W, player.ControllerIndex)
        local d = T.mouse() - w.point
        w.dir = d:Length() > T.lu(50) and d:Normalized() or T.dirTo(w.point, player.Position)
        T.moveVfx(w.arrow, w.point, w.dir)
        if held and w.t < T.frames(TA.W_AIM) then return end
        w.go, w.t = true, 0
        T.vfxStop(w.arrow)
        T.playAction("taliyah_spell2", 1, T.dirTo(player.Position, w.point), true)
        T.play("sfx_Taliyah_TaliyahWVC_OnCast", 0.8)
        T.play("sfx_Taliyah_TaliyahWDirection_buffactivate", 0.6)
        T.vo("vo_Taliyah_TaliyahWVC_cast3D", 0.5)
        T.vfx("Taliyah_W_aoe_direction", { pos = w.point, dir = w.dir, track = TA.W_DELAY })
        TA.combat(T)
        return
    end
    if w.t < T.frames(TA.W_DELAY) then return end
    p.w = nil
    T.vfxStop(w.ring)
    T.vfx("Taliyah_W_aoe", { pos = w.point })
    T.play("sfx_Taliyah_TaliyahWKnockUp_cast", 0.9)
    T.play("sfx_Taliyah_TaliyahWSound_cast", 0.7)
    local any = false
    for _, e in ipairs(T.enemiesNear(w.point, T.lu(D.W.radius))) do
        T.applyCc(e, { knockup = TA.W_THROW_TIME })
        if not e:IsBoss() then
            p.thrown[#p.thrown + 1] = { e = e, dir = w.dir, left = T.frames(TA.W_THROW_TIME),
                step = T.lu(D.W.dv.ThrowDistance) / T.frames(TA.W_THROW_TIME) }
        end
        any = true
    end
    if any then T.play("sfx_Taliyah_TaliyahWKnockUp_OnBuffCast", 0.7) end
end
function TA.thrownTick(T)
    local p = TA.p(T)
    for i = #p.thrown, 1, -1 do
        local t = p.thrown[i]
        t.left = t.left - 1
        if t.left <= 0 or not t.e:Exists() then table.remove(p.thrown, i)
        else
            local to = t.e.Position + t.dir * t.step
            if TA.blocked(T, to) or TA.inWall(T, to, t.e.Size) then t.left = 0
            else t.e.Position, t.e.Velocity = to, Vector(0, 0) end
        end
    end
end
-- dashing or knocked: thrown by Seismic Shove, knocked up, or moving faster than any walk
function TA.displaced(T, e)
    for _, t in ipairs(TA.p(T).thrown) do if t.left > 0 and GetPtrHash(t.e) == GetPtrHash(e) then return t.left end end
    if T.airborne(e) then return 0 end
    if e.Velocity:Length() > TA.DASH_SPEED then return 0 end
    return nil
end

-- Unraveled Earth: rows of stones every DelayBetweenRows s; the wave deals ScatterDamage and the stones Slow; a
-- displaced enemy sets off up to 4 stones (MineDamageFalloff less each) once per cast, then is Stunned
function TA.eCast(T, ctx)
    local p = TA.p(T)
    p.fields[#p.fields + 1] = { origin = ctx.player.Position, dir = ctx.dir, rank = ctx.rank, t = 0, rows = 0, mines = {},
        hit = {}, det = {}, done = {}, slowT = 0 }
end
function TA.fieldTick(T, player, f)
    local e_ = D.E
    local dv = e_.dv
    f.t = f.t + 1
    if f.rows < TA.E_ROWS and f.t >= T.frames(f.rows * dv.DelayBetweenRows) + 1 then
        f.rows = f.rows + 1
        local i = f.rows
        local dist0, dist = T.lu(TA.E_RADIUS * (i - 1) / TA.E_ROWS), T.lu(TA.E_RADIUS * i / TA.E_ROWS)
        local n = i == 1 and 2 or 4
        for j = 1, n do
            local ang = -TA.E_ANGLE / 2 + TA.E_ANGLE * (j - 0.5) / n
            local pos = f.origin + f.dir:Rotated(ang) * dist
            if Game():GetRoom():IsPositionInRoom(pos, 0) then
                f.mines[#f.mines + 1] = { pos = pos, left = T.frames(dv.MineLifetime),
                    fx = T.vfx(j % 2 == 0 and "Taliyah_E_Mine2" or "Taliyah_E_Mine1", { pos = pos, track = dv.MineLifetime }) }
            end
        end
        T.play("sfx_Taliyah_TaliyahESoundMis_OnMissileLaunch", 0.5)
        for _, e in ipairs(T.inCone(f.origin, f.dir, TA.E_RADIUS * i / TA.E_ROWS + 40, TA.E_ANGLE)) do
            local h = GetPtrHash(e)
            if not e.isGrid and T.validTarget(e) and not f.hit[h] and e.Position:Distance(f.origin) >= dist0 - e.Size then
                f.hit[h] = true
                T.damage(player, e, T.calc(e_, "ScatterDamage", f.rank), "magic", true)
                T.vfx("Taliyah_E_Tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Taliyah_TaliyahEMineWave_hit", 0.6)
            end
        end
        if i == TA.E_ROWS then T.play("sfx_Taliyah_TaliyahEMineRumble_buffactivate", 0.5) end
    end
    f.slowT = f.slowT - 1
    local slowNow = f.slowT <= 0
    if slowNow then f.slowT = T.frames(0.2) end
    for k = #f.mines, 1, -1 do
        local m = f.mines[k]
        m.left = m.left - 1
        local gone = m.left <= 0
        if not gone then
            for _, e in ipairs(T.enemiesNear(m.pos, T.lu(dv.MineRadius) + 10)) do
                if not gone then
                    local h = GetPtrHash(e)
                    if slowNow then T.slow(e, dv.SlowPercent, 0.25) end
                    local rest = not f.done[h] and (f.det[h] or 0) < 4 and TA.displaced(T, e)
                    if rest then
                        local n = f.det[h] or 0
                        f.det[h] = n + 1
                        f.dashing = f.dashing or {}
                        f.dashing[h] = e
                        T.damage(player, e, T.calc(e_, "DetonationDamage", f.rank) * (1 - dv.MineDamageFalloff * n), "magic", true)
                        T.vfx("Taliyah_E_Explosion", { pos = m.pos })
                        T.play("sfx_Taliyah_TaliyahEMineDash_hit", 0.8)
                        T.play("sfx_Taliyah_TaliyahESoundBlowupMis_OnMissileLaunch", 0.5)
                        gone = true
                    end
                end
            end
        end
        if gone then T.vfxStop(m.fx); table.remove(f.mines, k) end
    end
    -- the Stun lands once the displacement ends
    for h, e in pairs(f.dashing or {}) do
        if not e:Exists() then f.dashing[h] = nil
        elseif not TA.displaced(T, e) then
            f.dashing[h], f.done[h] = nil, true
            T.stun(e, dv.StunDuration)
            T.vfx("Taliyah_E_Tar_Prison", { follow = e, track = dv.StunDuration })
        end
    end
    if f.rows >= TA.E_ROWS and #f.mines == 0 and not next(f.dashing or {}) then
        T.vfx("Taliyah_E_Timeout", { pos = f.origin + f.dir * T.lu(TA.E_RADIUS / 2) })
        return true
    end
end

-- Weaver's Wall: a wall that rolls out at R_BUILD to WallLength (or the room's edge), stands WallDuration s, then
-- crumbles from where it began. It is terrain: monsters (not bosses) and Taliyah can't cross it
function TA.wallA(w) return w.from + w.dir * w.tail end
function TA.wallB(w) return w.from + w.dir * w.front end
function TA.segDist(pos, a, b)
    local ab = b - a
    local l2 = ab:Dot(ab)
    if l2 < 1 then return pos:Distance(a), a end
    local t = math.max(0, math.min(1, (pos - a):Dot(ab) / l2))
    local c = a + ab * t
    return pos:Distance(c), c
end
function TA.inWall(T, pos, size)
    for _, w in ipairs(TA.p(T).walls) do
        if w.front > w.tail and TA.segDist(pos, TA.wallA(w), TA.wallB(w)) < T.lu(TA.R_HALF) + (size or 0) then return true end
    end
    return false
end
function TA.hold(T, e, w)
    local a, b = TA.wallA(w), TA.wallB(w)
    local d, c = TA.segDist(e.Position, a, b)
    local r = T.lu(TA.R_HALF) + (e.Size or 10)
    if d >= r then return false end
    local n = Vector(-w.dir.Y, w.dir.X)
    if (e.Position - c):Dot(n) < 0 then n = -n end
    e.Position = c + n * r
    if e.Velocity:Dot(n) < 0 then e.Velocity = e.Velocity - n * e.Velocity:Dot(n) end
    return true
end
function TA.rCast(T, ctx)
    local p, player, r = TA.p(T), ctx.player, D.R
    local room = Game():GetRoom()
    local full = T.lu(T.val(r.dv.WallLength, ctx.rank))
    local len, stepL = 0, T.lu(20)
    while len < full and room:IsPositionInRoom(player.Position + ctx.dir * (len + stepL), 0) do len = len + stepL end
    local w = { from = player.Position, dir = ctx.dir, len = len, front = 0, tail = 0, speed = T.perFrame(TA.R_BUILD),
        chunks = {}, stand = -1, knocked = {}, rank = ctx.rank }
    w.head = T.vfx("Taliyah_R_Pre_Mis", { pos = w.from, dir = w.dir, track = 1 })
    p.walls[#p.walls + 1] = w
    T.vfx("Taliyah_R_cas_intro", { model = true })
    T.play("sfx_Taliyah_TaliyahR_OnCast", 0.9)
    T.play("sfx_Taliyah_TaliyahRMis_OnMissileLaunch", 0.7)
    T.play("sfx_Taliyah_TaliyahRDistantSound_OnBuffCast", 0.5)
    local st = T.state().s.R
    st.recast = { wall = w, ctx = ctx, left = T.frames(TA.R_CHANNEL) + 1 }
    T.channel({ seconds = TA.R_CHANNEL, lock = true, onEnd = function(T, ch)
        st.recast = nil
        if w.surf then TA.surf(T, ctx, w) end
    end })
end
function TA.surf(T, ctx, w)
    local p, player = TA.p(T), ctx.player
    local to = w.from + w.dir * w.len
    if to:Distance(player.Position) < T.lu(50) then return end
    p.surf = { t = 0, ctx = ctx, anim = 0, fx = T.vfx("Taliyah_R_Buf", { model = true, track = 1e5 }) }
    T.play("sfx_Taliyah_TaliyahRSurfing_OnBuffActivate", 0.8)
    T.dash(ctx, to, TA.R_SURF, { onEnd = function() TA.endSurf(T) end })
end
function TA.endSurf(T)
    local p = TA.p(T)
    if not p.surf then return end
    T.vfxStop(p.surf.fx)
    p.surf = nil
    T.play("sfx_Taliyah_TaliyahRSurfing_OnBuffDeactivate", 0.7)
end
function TA.surfTick(T, player)
    local p = TA.p(T)
    local right = Input.IsMouseBtnPressed(Mouse.MOUSE_BUTTON_RIGHT)
    local s = p.surf
    if s then
        s.t = s.t + 1
        if right and not p.rightWas and s.t >= T.frames(TA.R_JUMP_AFTER) then   -- a move order jumps her off
            local ctx = s.ctx
            TA.endSurf(T)
            p.jump = 0
            T.dash(ctx, T.clamp(player.Position, T.mouse(), D.R.dv.MaxJumpRange), TA.R_JUMP_SPEED,
                { onEnd = function() TA.p(T).jump = nil end })
        end
    end
    p.rightWas = right
end
function TA.wallTick(T, player, w)
    local r = D.R
    if w.front < w.len then
        local was = w.front
        w.front = math.min(w.len, w.front + w.speed)
        local at = w.from + w.dir * w.front
        T.moveVfx(w.head, at, w.dir)
        local stepL = T.lu(TA.R_STEP)
        while #w.chunks * stepL < w.front do
            local d = #w.chunks * stepL
            w.chunks[#w.chunks + 1] = { d = d, fx = T.vfx(#w.chunks % 2 == 0 and "Taliyah_R_wallchunk" or "Taliyah_R_wallchunk_alt",
                { pos = w.from + w.dir * d, dir = w.dir, track = 1e5 }) }
        end
        -- champions where the wall rises are knocked aside
        for _, e in ipairs(T.inLine(w.from + w.dir * was, w.dir, w.front - was, T.lu(TA.R_HALF))) do
            local h = GetPtrHash(e)
            if not e.isGrid and T.isChampion(e) and not w.knocked[h] then
                w.knocked[h] = true
                T.applyCc(e, { knockup = TA.R_KNOCKUP })
                T.play("sfx_Taliyah_TaliyahRMis_OnHit", 0.7)
            end
        end
        if w.front >= w.len then
            T.vfxStop(w.head)
            w.stand = T.frames(r.dv.WallDuration)
        end
    elseif w.stand > 0 then
        w.stand = w.stand - 1
        if w.stand == 0 then T.play("sfx_Taliyah_TaliyahRWallBlowUp_buffactivate", 0.8) end
    else
        w.tail = math.min(w.len, w.tail + w.speed)
        local c = w.chunks[1]
        while c and c.d <= w.tail do
            T.vfxStop(c.fx)
            T.vfx("Taliyah_R_wallchunk_death", { pos = w.from + w.dir * c.d })
            table.remove(w.chunks, 1)
            c = w.chunks[1]
        end
        if w.tail >= w.len then return true end
    end
    for _, e in ipairs(Isaac.FindInRadius(w.from + w.dir * ((w.tail + w.front) / 2), (w.front - w.tail) / 2 + 60, EntityPartition.ENEMY)) do
        if e:ToNPC() and not e:IsBoss() and T.validTarget(e) then TA.hold(T, e, w) end
    end
    if not T.dashing() then TA.hold(T, player, w) end
end

local kit = T.define("taliyah", {
    base = { hp = 550, hpLvl = 104, regen = 6.5, regenLvl = 0.65, ad = 58, adLvl = 3.3, armor = 18, armorLvl = 4.7, mr = 28, mrLvl = 1.3, ms = 330, range = 525, as = 0.658, asLvl = 0.0136, windupOffset = -0.1385 },
    mana = { 470, 30, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "taliyah_idle1", run = "taliyah_run_injured", death = "taliyah_death", runSpeed = 289.1,   -- the run clip's own speed (feet) x skin scale
        spawn = "taliyah_recall_winddown",   -- played in the recall arrival beam
        len = {
            spell1_b = 1.17, ["spell1_b_-180"] = 1.17, ["spell1_b_-90"] = 1.17, spell1_b_180 = 1.17,
            spell1_b_90 = 1.17, spell1_b_toidle = 1.67, spell1_b_torun = 0.97, taliyah_attack1 = 1.7,
            taliyah_attack2 = 1.7, taliyah_channel = 0.57, taliyah_channel_windup = 1.33, taliyah_crit = 2.03,
            taliyah_dance_loop = 5.87, taliyah_dance_start = 1.47, taliyah_death = 4.03, taliyah_idle1 = 2.03,
            taliyah_idle1_in = 3.03, taliyah_idle1_var1 = 3.2, taliyah_idle_passive = 2.03, taliyah_joke = 7.17,
            taliyah_laugh = 7.37, taliyah_passrun_to_passidle = 1.27, taliyah_recall = 8.63, taliyah_recall_winddown = 1.87,
            taliyah_run1 = 2.03, taliyah_run_haste = 4.03, taliyah_run_injured = 1.83, taliyah_run_passive = 2.03,
            taliyah_run_passive_alt1 = 2, taliyah_run_passive_break1 = 0.07, taliyah_run_passive_buildup = 2.7, taliyah_run_passive_transition = 1.07,
            ["taliyah_run_turn-90"] = 1.03, taliyah_run_turn90 = 1.03, ["taliyah_spell1_-180"] = 2.03, ["taliyah_spell1_-90"] = 2.03,
            taliyah_spell1_0 = 2.03, taliyah_spell1_180 = 2.03, taliyah_spell1_90 = 2.03, taliyah_spell2 = 2.1,
            ["taliyah_spell2_-180"] = 1.33, ["taliyah_spell2_-90"] = 1.33, taliyah_spell2_0 = 1.33, taliyah_spell2_180 = 1.37,
            taliyah_spell2_90 = 1.33, ["taliyah_spell2_moving_-180"] = 0.9, ["taliyah_spell2_moving_-90"] = 0.9, taliyah_spell2_moving_0 = 0.9,
            taliyah_spell2_moving_180 = 0.9, taliyah_spell2_moving_90 = 0.9, taliyah_spell3 = 3.2, taliyah_spell3_upper = 1.03,
            taliyah_spell4 = 2.07, taliyah_spell4_groundrun = 0.5, taliyah_spell4_groundrun_r = 0.5, taliyah_spell4_jumpoff_run = 0.7,
            taliyah_spell4_knockoff = 0.77, taliyah_spell4_run = 0.57, taliyah_spell4_to_idle = 0.73, taliyah_spell4_to_run = 0.6,
            taliyah_taunt = 5.37, taliyah_transition_to_idle = 1.23,
        },
        impact = { taliyah_attack1 = 7, taliyah_attack2 = 7, taliyah_crit = 7.75 },   -- castFrame
    },
    attack = {
        anims = { "taliyah_attack1", "taliyah_attack2" }, crit = "taliyah_crit",
        snd = { "sfx_Taliyah_TaliyahBasicAttack", "sfx_Taliyah_TaliyahBasicAttack" },
        missile = { vfx = "Taliyah_BA_mis", speed = 2100 },
        hit = "Taliyah_BA_tar",
    },
    greet = "vo_Taliyah_Move2DFirst",
    killVo = "vo_Taliyah_Kill3DGeneral",
    -- Rock Surfing: near terrain (rocks, walls, the room's edge, Weaver's Wall) out of combat; TA.passiveTick
    passive = {
        name = "Rock Surfing",
        dv = { FallOffTime = 3 },
        calc = {
            TotalMS = function(T, v, c) return T.breakpoints(0.1, 0, { { 9, 0, 0.05 }, { 12, 0, 0.1 }, { 15, 0, 0.15 }, { 27, 0, 0.25 }, { 30, 0, 0.3 } }) end,
        },
        pct = { TotalMS = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Threaded Volley: 5 shards over 1.5 s that she can walk with (TA.volleyTick); on Worked Ground, one boulder
    Q = {
        name = "Threaded Volley", spell = "TaliyahQ", targeter = "TaliyahQMis",
        kind = "custom",
        cd = { 7, 7, 6, 5, 4, 3, 2 }, cast = 0.25, anim = "taliyah_spell1_0", range = 1000, width = TA.Q_W, speed = TA.Q_SPEED,
        cost = function(T, rank)
            if TA.ground(T) then return D.Q.dv.BigRockManaCost end
            return ({ 55, 60, 65, 70, 75, 75 })[math.max(1, rank)] or 75
        end,
        snd = { cast = false, mis = false, hit = false },
        vfx = { cast = "Taliyah_Q_cas" },
        vo = "vo_Taliyah_TaliyahQ_cast3D",
        dv = { WorkedGroundCDR = 0.5, MinimumWorkedGroundCD = 0.75, BigRockDamageMult = { 0, 1.8, 1.8, 1.8, 1.8, 1.8, 1.8 }, BaseDamage = { 37.5, 55, 72.5, 90, 107.5, 125, 142.5 }, ExtraMissileReducedDamagePercent = 60, MonsterBonusFlatDamage = { 15, 20, 25, 30, 35, 40, 45 }, SlowPercent = { 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45 }, SlowDuration = 1.5, MonsterStunDuration = 3, AoERadius = 175, AoERadiusBig = 225, APRatio = 0.5, GroundExhaustDuration = 30, BigRockManaCost = 10, GroundExhaustRadius = 400, Effect6Amount = 30, Effect7Amount = 10, Effect8Amount = 400 },
        calc = {
            RockDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            BigRockDamage = function(T, v, c) return (c("RockDamage")) * (v("BigRockDamageMult")) end,
            MaxDamageTooltip = function(T, v, c) return (c("RockDamage")) * (2.6) end,
        },
        fire = function(T, ctx)
            if ctx.big then TA.boulder(T, ctx); return end
            local p = TA.p(T)
            T.play("sfx_Taliyah_TaliyahQ_cast", 0.8)
            T.play("sfx_Taliyah_TaliyahQ_rockswirl_cast", 0.6)
            TA.addGround(T, ctx.from)
            p.volley = { ctx = ctx, dir = ctx.dir, rank = ctx.rank, t = -1, n = 0, hit = {} }
            TA.volleyTick(T, ctx.player)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Seismic Shove: W marks the area, the cursor on release picks the direction (TA.wTick)
    W = {
        name = "Seismic Shove", spell = "TaliyahWVC",
        kind = "custom", onPress = true,
        cd = { 14, 14, 12.5, 11, 9.5, 8, 8 }, cost = { 40, 30, 20, 10, 0, 0 }, cast = 0, range = 900, radius = 225,
        snd = { cast = false, mis = false, hit = false },
        dv = { KnockupDelay = 0.5, ThrowDistance = 400, Effect2Amount = 0.5, Effect3Amount = 400 },
        fire = function(T, ctx)
            local p = TA.p(T)
            p.w = { point = ctx.point or ctx.player.Position, rank = ctx.rank, t = 0,
                ring = T.vfx("Taliyah_W_indicator_ally", { pos = ctx.point or ctx.player.Position, track = TA.W_AIM + TA.W_DELAY + 0.2 }),
                arrow = T.vfx("Taliyah_W_indicator_arrow", { pos = ctx.point or ctx.player.Position, dir = ctx.dir, track = 1 }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    E = {
        name = "Unraveled Earth", spell = "TaliyahE",
        kind = "custom",
        cd = 14, cost = 90, cast = 0.25, anim = "taliyah_spell3", range = 950,
        snd = { cast = false, mis = false, hit = false },
        vfx = { cast = "Taliyah_E_GroundCas" },
        vo = "vo_Taliyah_TaliyahE_cast3D",
        dv = { BaseDamage = { 25, 70, 115, 160, 205, 250, 295 }, BaseDetonationDamage = { 15, 30, 45, 60, 75, 90, 105 }, MonsterModPercent = 2.25, StunDuration = 0.75, MaxStunDuration = 2, MineDamageFalloff = 0.25, DelayBetweenRows = 0.17, SlowPercent = 0.2, MineLifetime = 4, MineRadius = 85, Effect3Amount = 4, Effect4Amount = 85, Effect6Amount = 4 },
        calc = {
            ScatterDamage = function(T, v, c) return v("BaseDamage") + 0.7 * T.ap() end,
            DetonationDamage = function(T, v, c) return v("BaseDetonationDamage") + 0.3 * T.ap() end,
            MaxDetonationDamageTooltip = function(T, v, c) return (c("DetonationDamage")) * (2.5) end,
        },
        fire = function(T, ctx)
            T.play("sfx_Taliyah_TaliyahE_cast", 0.9)
            TA.eCast(T, ctx)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Weaver's Wall: TA.rCast / TA.wallTick; recast during the 1 s channel to ride it (TA.surf)
    R = {
        name = "Weaver's Wall", spell = "TaliyahR",
        kind = "custom",
        cd = { 180, 180, 150, 120, 120, 120, 120 }, cost = 100, cast = 0, anim = "taliyah_spell4", width = TA.R_HALF * 2, speed = TA.R_BUILD,
        snd = { cast = false, mis = false, hit = false },
        vfx = { cast = "Taliyah_R_cas" },
        vo = "vo_Taliyah_TaliyahR_cast3D", voChance = 1,
        dv = { DamageLockoutTime = 3, MaxJumpRange = 700, MinJumpRange = 150, MaxJumpRangeOverWalls = 1000, WallDuration = 4, WallLength = { 2500, 2500, 4500, 6500, 0, 0, 0 }, DCapPassive = 0.1, MissileSpeed = 2000, ManaCost = 100, Effect1Amount = 4, Effect2Amount = { 2500, 2500, 4500, 6500, 0, 0, 0 }, Effect3Amount = 0.1, Effect4Amount = 2500 },
        canCast = function(T, ctx) return TA.p(T).hurt <= 0 end,
        fire = function(T, ctx) TA.rCast(T, ctx) end,
        recast = function(T, rc, player, aim)
            if rc.wall.surf then return false end
            rc.wall.surf = true
            T.play("sfx_Taliyah_TaliyahRSurfing_OnBuffCast", 0.7)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K)
            K.p = { ramp = 0, near = 0, away = 0, step = 0, block = 0, ground = {}, volley = nil, w = nil, thrown = {},
                fields = {}, walls = {}, surf = nil, jump = nil, hurt = 0, rightWas = false }
        end,
        newRoom = function(T)
            local p = TA.p(T)
            p.ground, p.volley, p.w, p.thrown, p.fields, p.walls, p.surf, p.jump = {}, nil, nil, {}, {}, {}, nil, nil
            p.pFx = nil
            if p.ramp > 0 then TA.setRamp(T, p.ramp) end
            T.state().s.R.recast = nil
        end,
        -- a cast on Worked Ground consumes it: the boulder, WorkedGroundCDR off the cooldown (MinimumWorkedGroundCD)
        onCast = function(T, ctx)
            TA.combat(T)
            if ctx.key ~= "Q" then return end
            local g, i = TA.ground(T)
            if not g then return end
            ctx.big = true
            TA.consume(T, g, i)
            local st, q = T.state().s.Q, D.Q
            st.cd = math.max(T.frames(q.dv.MinimumWorkedGroundCD), math.floor(st.cd * (1 - q.dv.WorkedGroundCDR)))
            T.playAction("spell1_b", 1, ctx.dir, false)
        end,
        active = function(T, key) return key == "Q" and TA.ground(T) ~= nil end,
        noAttack = function() local K = T.state(); return K ~= nil and K.p.volley ~= nil and K.p.volley.n < 3 end,
        dealing = function(T, e, dmg) TA.combat(T); return dmg end,
        onDamage = function(T) TA.combat(T) end,
        -- champion damage locks Weaver's Wall for DamageLockoutTime s
        ignoreHit = function(T, player, amount, flags, source)
            local s = source and source.Entity
            if s and s.SpawnerEntity then s = s.SpawnerEntity end
            if s and s:ToNPC() and T.isChampion(s) then TA.p(T).hurt = T.frames(D.R.dv.DamageLockoutTime) end
            return false
        end,
        locomotion = function(T, moving)
            local K = T.state()
            if moving and K and K.p.ramp >= 1 then return "taliyah_run_passive", T.ms() end   -- she rides a rock
        end,
        pose = function(T, player, dt)
            local p = TA.p(T)
            if p.surf then p.surf.anim = p.surf.anim + dt; return "taliyah_spell4_run", p.surf.anim, 0 end
            if p.jump then p.jump = p.jump + dt; return "taliyah_spell4_jumpoff_run", p.jump, 2 end
        end,
        tick = function(T, player)
            local p = TA.p(T)
            if p.hurt > 0 then p.hurt = p.hurt - 1 end
            TA.passiveTick(T, player)
            for i = #p.ground, 1, -1 do
                local g = p.ground[i]
                g.left = g.left - 1
                if g.left <= 0 then T.vfxStop(g.fx); table.remove(p.ground, i) end
            end
            TA.volleyTick(T, player)
            TA.wTick(T, player)
            TA.thrownTick(T)
            for i = #p.fields, 1, -1 do if TA.fieldTick(T, player, p.fields[i]) then table.remove(p.fields, i) end end
            for i = #p.walls, 1, -1 do if TA.wallTick(T, player, p.walls[i]) then table.remove(p.walls, i) end end
            TA.surfTick(T, player)
        end,
    },
}) D = kit.def
