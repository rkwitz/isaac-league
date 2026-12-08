-- Nunu & Willump. Numbers from ../reference/league/nunu (scripts/champ_info.py nunu), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local NU = {}
NU.P_ADD, NU.P_MAX, NU.P_LOCK = 4, 44, 10     -- wiki: +4 s a trigger up to 44 s; each enemy triggers it once per 10 s
NU.P_CLEAVE, NU.P_ANGLE = 350, 60              -- the cleave cone in front of Willump (the wiki gives no size)
NU.W_TURN = 57                                 -- wiki: steering 57 to 186 degrees a second (x TurnRateMultiplier1..3)
NU.W_SLOW_T, NU.W_ACCEL, NU.W_TOP = 1, 56, 250 -- wiki: 50% slower for 1 s, then +14 every 0.25 s, to about MS + 250
NU.W_RECAST = 0.5                              -- wiki: recast after 0.5 s
NU.W_BOOM = { 130, 260, 390 }                  -- wiki: explosion radius small / medium / large
NU.W_MIN_FRAC = 0.2                            -- wiki: impact damage 20% of the maximum, up to 100% by 5 s
NU.R_RECAST = 0.5                              -- wiki: recast after 0.5 s
NU.R_RADIUS = 650

function NU.p(T) return T.state().p end

-- Call of the Freljord: damaging a champion or boss adds 4 s of attack speed, move speed and cleaving attacks
function NU.passiveTrigger(T, e)
    local p = NU.p(T)
    local h = GetPtrHash(e)
    if (p.lock[h] or 0) > T.frame() then return end
    p.lock[h] = T.frame() + T.frames(NU.P_LOCK)
    local was = p.boil > 0
    p.boil = math.min(T.frames(NU.P_MAX), p.boil + T.frames(NU.P_ADD))
    local pv = D.passive.dv
    T.buff("CallOfTheFreljord", { as = pv.ASIncrease, ms = pv.MSIncrease, seconds = p.boil / 30 })
    if not was then
        p.boilFx = T.vfx("Nunu_P_buf", { model = true })
        p.handFx = T.vfx("Nunu_P_Bloodboil_Hands", { model = true })
        T.play("sfx_Nunu_BloodBoilRoar_buffactivate", 0.7)
    else
        T.play("sfx_Nunu_BloodBoil_buffactivate", 0.5)
    end
end
function NU.passiveTick(T)
    local p = NU.p(T)
    if p.boil > 0 then
        p.boil = p.boil - 1
        if p.boil <= 0 then NU.passiveEnd(T) end
    end
end
function NU.passiveEnd(T)
    local p = NU.p(T)
    p.boil = 0
    T.vfxStop(p.boilFx); T.vfxStop(p.handFx)
    p.boilFx, p.handFx = nil, nil
    T.endBuff("CallOfTheFreljord")
end
function NU.cleave(T, player, t)
    local dir = T.dirTo(player.Position, t.Position)
    local dmg = T.calc(D.passive, "CleaveDamage", 1)
    for _, e in ipairs(T.inCone(player.Position, dir, NU.P_CLEAVE, NU.P_ANGLE)) do
        if not e.isGrid and e ~= t and T.validTarget(e) then
            T.damage(player, e, dmg, "physical", true)
            T.vfx("Nunu_BA_hit_tar", { follow = e, height = T.midHeight(e) })
        end
    end
end

-- Biggest Snowball Ever!: Willump rolls the ball in front of him, steering toward the cursor; it grows for 5 s
-- (small, medium at 2.5 s, large at 5 s), runs over small enemies (a third of the damage) and bursts on a champion,
-- a boss or a wall. A recast throws it ahead, 750 to 1750 by how long it grew
function NU.wF(T, w) return math.min(1, w.t / T.frames(D.W.dv.MaxDamageTime)) end
function NU.wSize(T, w)
    local dv = D.W.dv
    if w.t >= T.frames(dv.LargeSnowballTime) then return 3, dv.LargeSnowballMissileWidth end
    if w.t >= T.frames(dv.MediumSnowballTime) then return 2, dv.MediumSnowballMissileWidth end
    return 1, dv.SmallSnowballMissileWidth
end
function NU.wDamage(T, w) return T.calc(D.W, "MaximumSnowballDamage", w.rank) * (NU.W_MIN_FRAC + (1 - NU.W_MIN_FRAC) * NU.wF(T, w)) end
function NU.wSizeFx(T, w, pos)
    local n = NU.wSize(T, w)
    if n == w.size then return end
    w.size = n
    T.vfxStop(w.fx)
    w.fx = T.vfx(n == 1 and "Nunu_W_Snowball_mis_small" or (n == 2 and "Nunu_W_Snowball_mis_Medium" or "Nunu_W_Snowball_mis_Large"),
        { pos = pos, dir = w.dir, track = 20 })
end
function NU.wBallPos(T, player, w)
    local _, r = NU.wSize(T, w)
    return player.Position + w.dir * (player.Size + T.lu(r))
end
function NU.wSolid(pos)
    local room = Game():GetRoom()
    if not room:IsPositionInRoom(pos, 0) then return true end
    local c = room:GetGridCollisionAtPos(pos)
    return c ~= GridCollisionClass.COLLISION_NONE and c ~= GridCollisionClass.COLLISION_PIT
end
function NU.wBoom(T, player, w, pos)
    local p = NU.p(T)
    local n = NU.wSize(T, w)
    local f = NU.wF(T, w)
    local dmg, dv = NU.wDamage(T, w), D.W.dv
    T.vfxStop(w.fx)
    T.vfx(n == 1 and "Nunu_W_Hit_Explode" or (n == 2 and "Nunu_W_Hit_Explode_Medium" or "Nunu_W_Hit_Explode_Large"), { pos = pos })
    T.vfx("Nunu_W_Hit_Chunk_Trails", { pos = pos })
    T.play(n == 3 and "sfx_Nunu_NunuWExplodeLarge_cast" or "sfx_Nunu_NunuWExplodeSmall_cast", 0.9)
    local hitAny = false
    for _, e in ipairs(T.enemiesNear(pos, T.lu(NU.W_BOOM[n]))) do
        if not e.isGrid and T.validTarget(e) then
            hitAny = true
            T.damage(player, e, dmg, "magic", true)
            local up = dv.BaseKnockupDuration + dv.AdditionalKnockupOverTime * f
            T.knockUp(e, up)
            T.stun(e, up + dv.AdditionalStunDurationOverTime * f)
        end
    end
    if hitAny then T.vo("vo_Nunu_Spell3DWHit", 0.5) end
end
function NU.wEnd(T, player)
    local p = NU.p(T)
    local w = p.w
    if not w then return end
    p.w = nil
    local ds = T.state().dash
    if ds then ds.left = 0 end
    T.vfxStop(w.roll)
    T.vfxStop(w.arrow)
    T.startCd("W")
end
function NU.wRelease(T, player)
    local p = NU.p(T)
    local w = p.w
    if not w then return end
    local dv = D.W.dv
    local f = NU.wF(T, w)
    NU.wEnd(T, player)
    w.pos = NU.wBallPos(T, player, w)
    w.left = T.lu(dv.MinimumSnowballRollDistance + (dv.MaximumSnowballRollDistance - dv.MinimumSnowballRollDistance) * f)
    w.speed = math.max(dv.MinimumSnowballMissileSpeed, w.speed)
    w.size = 0
    NU.wSizeFx(T, w, w.pos)
    p.ball = w
    T.playAction("nunu_spell2_release", 1, w.dir, true)
    T.play(NU.wSize(T, w) == 3 and "sfx_Nunu_NunuWSnowballMissileLarge_cast" or "sfx_Nunu_NunuWSnowballMissileSmall_cast", 0.8)
end
-- while rolling: the ball rides in front of Willump
function NU.wTick(T, player)
    local p = NU.p(T)
    local w = p.w
    if not w then return end
    local dv = D.W.dv
    w.t = w.t + 1
    local down = Input.IsButtonPressed(T.KEYS.W, player.ControllerIndex)
    if down and not w.wasDown and w.t >= T.frames(NU.W_RECAST) then NU.wRelease(T, player); return end
    w.wasDown = down
    if w.t >= T.frames(dv.MaxDuration) then NU.wRelease(T, player); return end
    -- steering: holding a turn the same way turns faster (TurnRateMultiplier1..3 after 1, 2, 3 s)
    local want = T.mouse() - player.Position
    if want:Length() > 1 then
        local a, b = math.atan(w.dir.Y, w.dir.X), math.atan(want.Y, want.X)
        local d = (b - a + math.pi) % (2 * math.pi) - math.pi
        local side = math.abs(d) < 0.02 and 0 or (d > 0 and 1 or -1)
        if side ~= 0 and side == w.side then w.turnT = w.turnT + 1 else w.turnT = 0 end
        w.side = side
        local mult = 1
        if w.turnT >= T.frames(dv.TurnRateMultTime3) then mult = dv.TurnRateMultiplier3
        elseif w.turnT >= T.frames(dv.TurnRateMultTime2) then mult = dv.TurnRateMultiplier2
        elseif w.turnT >= T.frames(dv.TurnRateMultTime1) then mult = dv.TurnRateMultiplier1 end
        local step = math.rad(NU.W_TURN * mult) / T.FPS
        a = a + math.max(-step, math.min(step, d))
        w.dir = Vector(math.cos(a), math.sin(a))
    end
    if w.t < T.frames(NU.W_SLOW_T) then w.speed = T.ms() * 0.5
    else w.speed = math.min(w.top, math.max(w.speed, w.start) + NU.W_ACCEL / T.FPS) end
    local ds = T.state().dash
    if not ds then NU.wEnd(T, player); return end
    ds.dir, ds.speed, ds.left = w.dir, T.perFrame(w.speed), 1e6
    local _, r = NU.wSize(T, w)
    local ball = NU.wBallPos(T, player, w)
    local reach = T.lu(r) * dv.MonsterCollisionRadiusScalar
    T.moveVfx(w.roll, ball, w.dir)
    local n = NU.wSize(T, w)
    if n ~= w.rollSize then
        w.rollSize = n
        T.play("sfx_Nunu_NunuW_cast", 0.5)
    end
    if T.frame() % 10 == 0 then T.play("sfx_Nunu_NunuWFeet_cast", 0.4) end
    if NU.wSolid(ball + w.dir * T.lu(r)) then
        NU.wEnd(T, player)
        NU.wBoom(T, player, w, ball)
        T.playAction("nunu_spell2_release", 1, w.dir, true)
        return
    end
    for _, e in ipairs(T.enemiesNear(ball, reach + 40)) do
        if not e.isGrid and T.validTarget(e) and e.Position:Distance(ball) <= reach + e.Size then
            if T.isChampion(e) then
                NU.wEnd(T, player)
                NU.wBoom(T, player, w, ball)
                T.playAction("nunu_spell2_release", 1, w.dir, true)
                return
            end
            local h = GetPtrHash(e)
            if not w.over[h] then   -- run over: a third of the damage
                w.over[h] = true
                T.damage(player, e, NU.wDamage(T, w) * dv.NoImpactDamageScalar, "magic", true)
                T.vfx("Nunu_W_Minion_Rollover", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Nunu_NunuWMinion_cast", 0.5)
            end
        end
    end
end
-- the thrown ball: rolls on and bursts on the first enemy or wall, or crumbles at the end
function NU.ballTick(T, player)
    local p = NU.p(T)
    local b = p.ball
    if not b then return end
    local _, r = NU.wSize(T, b)
    local step = math.min(T.perFrame(b.speed), b.left)
    b.pos = b.pos + b.dir * step
    b.left = b.left - step
    T.moveVfx(b.fx, b.pos, b.dir)
    local hit = NU.wSolid(b.pos + b.dir * T.lu(r))
    if not hit then
        for _, e in ipairs(T.enemiesNear(b.pos, T.lu(r) + 40)) do
            if not e.isGrid and T.validTarget(e) and e.Position:Distance(b.pos) <= T.lu(r) + e.Size then hit = true; break end
        end
    end
    if hit then p.ball = nil; NU.wBoom(T, player, b, b.pos); return end
    if b.left <= 0 then
        p.ball = nil
        T.vfxStop(b.fx)
        local n = NU.wSize(T, b)
        T.vfx(n == 1 and "Nunu_W_Expire_Small" or (n == 2 and "Nunu_W_Expire_Medium" or "Nunu_W_Expire_Large"), { pos = b.pos })
    end
end

-- Snowball Barrage: three snowballs a cast (0.15 s apart), up to three casts in 3 s; an enemy hit by all three of
-- a cast is slowed and Snowbound (a champion or boss by any one); after 3 s the Snowbound near Willump are rooted
function NU.snowball(T, player, e, dir)
    local p, sp = NU.p(T), D.E
    local ev = p.e
    if not ev then return end
    local function hitOne(x)
        local h = GetPtrHash(x)
        T.damage(player, x, T.calc(sp, "TotalSnowballDamage", ev.rank), "magic", true)
        T.vfx("Nunu_E_Iceblast_tar", { follow = x, height = T.midHeight(x) })
        local v = ev.volley
        v[h] = (v[h] or 0) + 1
        if v[h] == 3 then
            T.slow(x, -T.val(sp.dv.SlowAmount, ev.rank), sp.dv.SlowDuration)
            ev.marked[h] = x
        elseif T.isChampion(x) then
            ev.marked[h] = x
        end
        if ev.marked[h] and not ev.markFx[h] then
            ev.markFx[h] = T.vfx("Nunu_E_Tar_Constant_Child", { follow = x, height = T.midHeight(x), track = sp.dv.TotalSpellDuration })
        end
    end
    hitOne(e)
    -- the splash: a 225 cone on through the target
    for _, x in ipairs(T.inCone(e.Position, dir, sp.dv.SplashConeLength, sp.dv.SplashConeAngle * 2)) do
        if not x.isGrid and x ~= e and T.validTarget(x) then hitOne(x) end
    end
    T.play("sfx_Nunu_NunuESnowballMissile_OnHit", 0.5)
end
function NU.volley(T, player)
    local p = NU.p(T)
    local ev = p.e
    ev.volley, ev.throws, ev.next = {}, 3, 0
    ev.casts = ev.casts + 1
    ev.anim = not ev.anim
    T.playAction(ev.anim and "nunu_spell3_l" or "nunu_spell3_r", 1, T.dirTo(player.Position, T.mouse()), true)
    T.play("sfx_Nunu_NunuESnowballBurstFire_OnCast", 0.8)
end
function NU.eTick(T, player)
    local p = NU.p(T)
    local ev = p.e
    if not ev then return end
    local sp = D.E
    ev.t = ev.t + 1
    if ev.lock > 0 then ev.lock = ev.lock - 1 end
    if ev.throws > 0 then
        ev.next = ev.next - 1
        if ev.next <= 0 then
            ev.throws = ev.throws - 1
            ev.next = T.frames(sp.dv.DelayBetweenSnowballs)
            local dir = T.dirTo(player.Position, T.mouse())
            local ctx = { player = player, rank = ev.rank, sp = sp, key = "E", hits = {}, dir = dir }
            T.launch(ctx, { dir = dir, range = 700, speed = 2000, width = 40, height = 60, vfx = "Nunu_E_Iceblast_mis_V02",
                onArrive = function(T, c, e) if not e.isGrid and T.validTarget(e) then NU.snowball(T, player, e, dir) end end })
        end
    end
    if ev.t >= T.frames(sp.dv.TotalSpellDuration) then NU.eRoot(T, player) end
end
function NU.eRoot(T, player)
    local p, sp = NU.p(T), D.E
    local ev = p.e
    if not ev then return end
    p.e = nil
    T.state().s.E.recast = nil
    T.vfxStop(ev.timer)
    T.startCd("E")
    local any = false
    for h, x in pairs(ev.marked) do
        T.vfxStop(ev.markFx[h])
        if x:Exists() and T.validTarget(x) and x.Position:Distance(player.Position) <= T.lu(sp.radius) + x.Size then
            any = true
            T.damage(player, x, T.calc(sp, "TotalRootDamage", ev.rank), "magic", true)
            T.root(x, T.calc(sp, "RootDuration", ev.rank))
            T.vfx("Nunu_E_Mark_Fall", { follow = x, height = T.midHeight(x) })
            T.vfx("Nunu_E_Explode", { follow = x })
        end
    end
    if any then T.play("sfx_Nunu_NunuERoot_OnBuffCast", 0.9) end
    T.playAction("nunu_spell3_out", 1, nil, true)
end

-- Absolute Zero: a 3 s channel; enemies inside are slowed 50% rising to 95%; a shield (refilled each second) holds
-- through it and wears away over 3 s after; the end (or a recast after 0.5 s) bursts for up to MaximumDamage
-- by the time channelled
function NU.rBurst(T, player, r)
    local p, sp = NU.p(T), D.R
    p.r = nil
    T.vfxStop(r.area)
    T.vfxStop(r.body)
    local f = math.min(1, r.t / T.frames(sp.dv.ChannelDuration))
    T.vfx("Nunu_R_full_explo", { pos = player.Position })
    T.play("sfx_Nunu_NunuR_hit", 1)
    T.vo("vo_Nunu_Spell3DREnd", 0.6)
    T.playAction("nunu_spell4", 1, nil, true)
    local slow = -(sp.dv.SlowStartAmount + (sp.dv.MaxSlowAmount - sp.dv.SlowStartAmount) * f)
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(NU.R_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            if f > 0 then T.damage(player, e, T.calc(sp, "MaximumDamage", r.rank) * f, "magic", true) end
            T.slow(e, slow, sp.dv.SlowDuration * f)
            T.vfx("Nunu_R_hit_tar", { follow = e, height = T.midHeight(e) })
        end
    end
    p.rsh = { sh = r.sh, step = r.sh.amount / math.max(1, T.frames(sp.dv.ShieldDecayDuration)) }
    r.sh.left = T.frames(sp.dv.ShieldDecayDuration) + 1
end
function NU.rTick(T, player)
    local p, sp = NU.p(T), D.R
    local r = p.r
    if r then
        r.t = r.t + 1
        local down = Input.IsButtonPressed(T.KEYS.R, player.ControllerIndex)
        if down and not r.wasDown and r.t >= T.frames(NU.R_RECAST) then T.endChannel("recast"); return end
        r.wasDown = down
        local f = math.min(1, r.t / T.frames(sp.dv.ChannelDuration))
        local slow = -(sp.dv.SlowStartAmount + (sp.dv.MaxSlowAmount - sp.dv.SlowStartAmount) * f)
        for _, e in ipairs(T.enemiesNear(player.Position, T.lu(NU.R_RADIUS))) do
            if not e.isGrid and T.validTarget(e) then
                T.slow(e, slow, 0.2)
                local h = GetPtrHash(e)
                if not r.seen[h] then r.seen[h] = true; T.vfx("Nunu_R_slow_tar", { follow = e, height = T.midHeight(e), track = sp.dv.ChannelDuration }) end
            end
        end
        if r.t % 30 == 0 and r.sh.amount < r.full then   -- the shield refills each second of the channel
            T.H.shield = T.H.shield + (r.full - r.sh.amount)
            r.sh.amount = r.full
        end
    end
    local w = p.rsh
    if w then
        if w.sh.amount <= 0 or w.sh.left <= 0 then p.rsh = nil
        else
            local d = math.min(w.step, w.sh.amount)
            w.sh.amount = w.sh.amount - d
            T.H.shield = math.max(0, T.H.shield - d)
        end
    end
end

local kit = T.define("nunu", {
    base = { hp = 610, hpLvl = 90, regen = 0, regenLvl = 0.8, ad = 61, adLvl = 3, armor = 29, armorLvl = 4.2, mr = 32, mrLvl = 2.05, ms = 345, range = 125, as = 0.625, asLvl = 0.0225, windupOffset = -0.1064 },
    mana = { 280, 42, 1.4, 0.1 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "nunu_idle01", run = { "nunu_run01", "nunu_run01", "nunu_run01", "nunu_run01_var02" }, death = "nunu_death01", runSpeed = 345,   -- League plays these clips in turn (skin0.bin SequencerClipData), 1x at base speed
        spawn = "nunu_respawn01",   -- played in the recall arrival beam
        len = {
            nunu_attack01 = 3.33, nunu_attack01_toidle = 1.03, nunu_attack02 = 3.33, nunu_attack02_toidle = 1.03,
            nunu_attack_bloodboil01 = 0.67, nunu_attack_bloodboil01_out = 2, nunu_attack_bloodboil02 = 0.7, nunu_attack_bloodboil02_out = 2.33,
            nunu_attack_towerhit01 = 0.53, nunu_attack_towerhit01_out = 2.83, nunu_channel = 1.03, nunu_channel_windup = 1.33,
            nunu_crit01 = 0.5, nunu_crit01_out = 0.73, nunu_dance_in = 0.77, nunu_dance_loop = 4.03,
            nunu_death01 = 8, nunu_idle01 = 2.67, nunu_idle01_in = 1.07, nunu_idle01_var01 = 2.67,
            nunu_idle01_var02 = 2.67, nunu_idle01_var03 = 2.67, nunu_idlebloodboil01 = 2, nunu_idlebloodboil01_in = 1,
            nunu_joke = 9.93, nunu_laugh = 5.77, nunu_recall = 8.7, nunu_respawn01 = 1.13,
            nunu_respawn01_toidle = 1.27, nunu_respawn01_torun = 0.9, nunu_run01 = 1.2, nunu_run01_var01 = 2.33,
            nunu_run01_var02 = 3.5, nunu_run_bloodboil01 = 1.53, nunu_run_fast01 = 1.2, nunu_run_homeguard01 = 0.97,
            nunu_run_homeguard01_in = 0.4, nunu_run_homeguard01_torun = 1.53, nunu_run_slow01 = 1.7, nunu_spell1 = 0.43,
            nunu_spell1_swallow = 0.47, nunu_spell1_swallow_toidle = 0.83, nunu_spell1_toidle01 = 1.33, nunu_spell1_torun01 = 1.2,
            nunu_spell2 = 10.03, nunu_spell2_in = 1.7, nunu_spell2_release = 0.77, nunu_spell2_release_torun = 1.03,
            nunu_spell3 = 1, nunu_spell3_l = 1, nunu_spell3_out = 0.57, nunu_spell3_r = 1,
            nunu_spell3_toidle = 0.77, nunu_spell3_torun = 1.1, nunu_spell4 = 3.1, nunu_spell4_toidle01 = 0.97,
            nunu_spell4_torun01 = 1.53, nunu_taunt = 6,
        },
        impact = { nunu_attack01 = 14.57, nunu_attack02 = 14.57, nunu_crit01 = 14.57, nunu_attack_bloodboil01 = 14.57, nunu_attack_bloodboil02 = 14.57 },   -- castFrame
    },
    attack = {
        anims = { "nunu_attack01", "nunu_attack02" }, crit = "nunu_crit01",
        snd = { "sfx_Nunu_NunuBasicAttack", "sfx_Nunu_NunuBasicAttack2" },
        hit = "Nunu_BA_Hit_right",
    },
    greet = "vo_Nunu_Move2DFirst",
    killVo = "vo_Nunu_Kill3DGeneral",
    -- Call of the Freljord: NU.passiveTrigger (from the dealing hook) and NU.cleave
    passive = {
        name = "Call of the Freljord",
        dv = { MonsterRadius = 700, LargeRadius = 1000, BloodBoilBaseDuration = 4, ADRatioForAOE = 0.3, ASIncrease = 0.2, MSIncrease = 0.1 },
        calc = {
            CleaveDamage = function(T, v, c) return v("ADRatioForAOE") * T.totalAd() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    Q = {
        name = "Consume", spell = "NunuQ",
        kind = "target",
        cd = { 13, 13, 12, 11, 10, 9, 8 }, cost = 60, cast = 0.3, range = 125, anim = "nunu_spell1",
        snd = { cast = "sfx_Nunu_NunuQ_OnCast", mis = false, hit = false },
        vfx = { cast = "Nunu_Q_Cas" },
        dv = { MonsterMinionDamage = { 200, 400, 600, 800, 1000, 1200, 1400 }, BaseHealing = { 35, 65, 95, 125, 155, 185, 215 }, ChampionDamage = { 20, 60, 100, 140, 180, 220, 260 }, PercentageOfBonusHP = 0.1, ChampionHealingScalar = 0.6, LowHealthThreshhold = 0.5, LowHealthHealingScalar = 0.5, BonusMaxHPDamage = 0.05, ChampDamageAPRatio = 0.65, MonsterHealingAPRatio = 0.9 },
        calc = {
            MonsterHealing = function(T, v, c) return v("BaseHealing") + v("PercentageOfBonusHP") * T.bonusHp() + v("MonsterHealingAPRatio") * T.ap() end,
            TotalChampionDamage = function(T, v, c) return v("ChampionDamage") + v("BonusMaxHPDamage") * T.bonusHp() + v("ChampDamageAPRatio") * T.ap() end,
            ChampionHealing = function(T, v, c) return (c("MonsterHealing")) * (v("ChampionHealingScalar")) end,
        },
        fire = function(T, ctx)
            local e, player, sp = ctx.target, ctx.player, ctx.sp
            if not e or not T.validTarget(e) then return end
            local champ = T.isChampion(e)
            T.vfx("Nunu_Q_Eat_Tar", { follow = e, height = T.midHeight(e) })
            T.vfx("Nunu_Q_Eat_Swipes", { model = true })
            if champ then T.damage(player, e, T.calc(sp, "TotalChampionDamage", ctx.rank), "magic")
            else T.damage(player, e, T.val(sp.dv.MonsterMinionDamage, ctx.rank), "true") end
            local heal = T.calc(sp, champ and "ChampionHealing" or "MonsterHealing", ctx.rank)
            if T.H.hp < T.maxHp(player) * sp.dv.LowHealthThreshhold then heal = heal * (1 + sp.dv.LowHealthHealingScalar) end
            T.heal(player, heal)
            T.vfx("Nunu_Q_Self_Avatar", { model = true })
            T.play("sfx_Nunu_NunuQ_OnCast_swallow", 0.8)
            T.playAction("nunu_spell1_swallow", 1, ctx.dir, true)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Biggest Snowball Ever!: NU.wTick while rolling, NU.ballTick once thrown
    W = {
        name = "Biggest Snowball Ever!", spell = "NunuW",
        kind = "self", cdAfter = true,
        cd = 14, cost = { 50, 55, 60, 65, 70, 70 }, cast = 0, anim = "nunu_spell2_in", range = 1750,
        snd = { cast = "sfx_Nunu_NunuW_OnCast", mis = false, hit = false },
        vfx = { cast = "Nunu_W_Snowball_Cast" },
        vo = "vo_Nunu_NunuW_cast3D",
        dv = { MonsterCollisionRadiusScalar = 1.25, MonsterImpactRadiusScalar = 1.75, InitialCastRadiusScalar = 2.5, WalkDistanceAfterThrow = { 0, 350, 350, 350, 350, 350, 350 }, TurnRateMultiplier1 = 1.75, TurnRateMultiplier2 = 2.5, TurnRateMultiplier3 = 3.25, TurnRateMultTime1 = 1, TurnRateMultTime2 = 2, TurnRateMultTime3 = 3, BaseDamage = { 135, 180, 225, 270, 315, 360, 405 }, MaxDamageTime = 5, MaxDamageScalar = 1, MaxDuration = 10, BaseKnockupDuration = 0.5, AdditionalKnockupOverTime = 0.25, AdditionalStunDurationOverTime = 0.75, NoImpactDamageScalar = 0.333, MaximumSnowballRollDistance = 1750, MinimumSnowballRollDistance = 750, SlowAmount = -0.5, SlowDuration = 1, MinimumSnowballRadius = 75, MaximumSnowballRadius = 200, AdditionalStartingSpeed = 75, AdditionalSpeedPerLevel = 10, AdditionalSpeedCapPerLevel = 10, MinimumSnowballMissileSpeed = 350, LargeSnowballTime = 5, MediumSnowballTime = 2.5, LargeSnowballMissileWidth = 200, MediumSnowballMissileWidth = 137.5, SmallSnowballMissileWidth = 75, MaximumAPRatio = 1.5 },
        calc = {
            MaximumSnowballDamage = function(T, v, c) return v("BaseDamage") + v("MaximumAPRatio") * T.ap() end,
            NoImpactSnowballDamage = function(T, v, c) return (c("MaximumSnowballDamage")) * (NU.W_MIN_FRAC) end,
            MaximumStunDuration = function(T, v, c) return v("BaseKnockupDuration") + v("AdditionalStunDurationOverTime") end,
        },
        fire = function(T, ctx)
            local p, player = NU.p(T), ctx.player
            local dv = ctx.sp.dv
            local start = T.ms() + dv.AdditionalStartingSpeed
            p.w = { rank = ctx.rank, t = 0, dir = ctx.dir, speed = T.ms() * 0.5, start = start, top = T.ms() + NU.W_TOP,
                    turnT = 0, side = 0, wasDown = true, over = {}, rollSize = 1, anim = 0 }
            p.w.roll = T.vfx("Nunu_W_Snowball_RollingBall", { pos = NU.wBallPos(T, player, p.w), dir = ctx.dir, track = dv.MaxDuration + 1 })
            p.w.arrow = T.vfx("Nunu_W_Steering_Arrow", { model = true })
            T.dash(ctx, player.Position + ctx.dir * T.lu(10000), T.ms() * 0.5, {})
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Snowball Barrage: NU.volley / NU.eTick / NU.eRoot
    E = {
        name = "Snowball Barrage", spell = "NunuE",
        kind = "self", cdAfter = true,
        cd = { 14, 14, 13, 12, 11, 10, 10 }, cost = { 50, 55, 60, 65, 70, 70 }, cast = 0, range = 700, radius = 450,
        snd = { cast = "sfx_Nunu_NunuE_OnCast", mis = false, hit = false },
        vfx = { cast = "Nunu_E_Cas" },
        vo = "vo_Nunu_NunuE_cast3D",
        dv = { BaseDamage = { 7.5, 15, 22.5, 30, 37.5, 45, 52.5 }, SlowAmount = { -0.25, -0.3, -0.35, -0.4, -0.45, -0.5, -0.55 }, SlowDuration = 1, RootDamage = { 10, 20, 30, 40, 50, 60, 70 }, TotalSpellDuration = 3, DelayBetweenSnowballs = 0.15, SplashConeLength = 225, SplashConeAngle = 22.5 },
        calc = {
            TotalSnowballDamage = function(T, v, c) return v("BaseDamage") + 0.12 * T.ap() end,
            TotalRootDamage = function(T, v, c) return v("RootDamage") + 0.8 * T.ap() end,
            RootDuration = function(T, v, c) return T.byLevel(0.5, 1.5) end,
        },
        fire = function(T, ctx)
            local p, player, sp = NU.p(T), ctx.player, ctx.sp
            p.e = { rank = ctx.rank, t = 0, casts = 0, lock = 0, throws = 0, next = 0, volley = {}, marked = {}, markFx = {},
                    timer = T.vfx("Nunu_E_timer", { model = true, track = sp.dv.TotalSpellDuration }) }
            T.vfx("Nunu_E_indicator_ring", { follow = player, track = sp.dv.TotalSpellDuration })
            NU.volley(T, player)
            p.e.lock = T.frames(0.9)
            T.state().s.E.recast = { left = T.frames(sp.dv.TotalSpellDuration) + 5 }
        end,
        recast = function(T, rc, player, aim)
            local ev = NU.p(T).e
            if not ev or ev.lock > 0 or ev.casts >= 3 or ev.throws > 0 then return false end
            NU.volley(T, player)
            ev.lock = T.frames(0.9)   -- NunuESnowballBurstFire's cooldown
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Absolute Zero: NU.rTick and NU.rBurst
    R = {
        name = "Absolute Zero", spell = "NunuR",
        kind = "self",
        cd = { 110, 110, 100, 90, 90, 90, 90 }, cost = 100, cast = 0, range = NU.R_RADIUS, anim = "nunu_channel_windup",
        snd = { cast = "sfx_Nunu_NunuR_OnCast", mis = false, hit = false },
        vfx = { cast = "Nunu_R_Cas" },
        vo = "vo_Nunu_NunuR_cast3D", voChance = 1,
        dv = { BaseDamage = { 400, 750, 1100, 1450, 1800, 2150, 2500 }, SlowStartAmount = -0.5, MaxSlowAmount = -0.95, ChannelDuration = 3, SlowDuration = 3, MaxShieldDuration = 6, ShieldDecayDuration = 3, BaseShieldAmount = { 55, 65, 75, 85, 95, 105, 115 }, ShieldBonusHealthPercent = { 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8 } },
        calc = {
            TotalShieldAmount = function(T, v, c) return v("BaseShieldAmount") + v("ShieldBonusHealthPercent") * T.bonusHp() + 1.5 * T.ap() end,
            MaximumDamage = function(T, v, c) return v("BaseDamage") + 3 * T.ap() end,
        },
        fire = function(T, ctx)
            local p, player, sp = NU.p(T), ctx.player, ctx.sp
            local full = T.calc(sp, "TotalShieldAmount", ctx.rank)
            local r = { rank = ctx.rank, t = 0, wasDown = true, seen = {}, full = full,
                        sh = T.shield(full, sp.dv.ChannelDuration + sp.dv.ShieldDecayDuration + 1),
                        area = T.vfx("Nunu_R_indicator_red", { pos = player.Position, track = sp.dv.ChannelDuration + 0.5 }),
                        body = T.vfx("Nunu_R_Center_Body_VFX", { model = true }) }
            p.r = r
            T.channel({ key = "R", seconds = sp.dv.ChannelDuration, lock = true, anim = "nunu_channel",
                onEnd = function(T) if NU.p(T).r == r then NU.rBurst(T, player, r) end end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { boil = 0, lock = {} } end,
        newRoom = function(T)
            local p = NU.p(T)
            if p.w then NU.wEnd(T, Isaac.GetPlayer(0)) end
            p.ball = nil
            if p.e then
                for _, fx in pairs(p.e.markFx) do T.vfxStop(fx) end
                p.e.marked, p.e.markFx = {}, {}
            end
            if p.r then T.endChannel("room") end
            if p.boil > 0 then
                p.boilFx = T.vfx("Nunu_P_buf", { model = true })
                p.handFx = T.vfx("Nunu_P_Bloodboil_Hands", { model = true })
            end
        end,
        dealing = function(T, e, dmg, kind, isAuto)
            if not e.isGrid and T.isChampion(e) then NU.passiveTrigger(T, e) end
        end,
        attackAnim = function(T, n, player, t)
            if NU.p(T).boil > 0 then
                return n % 2 == 0 and "nunu_attack_bloodboil02" or "nunu_attack_bloodboil01",
                    n % 2 == 0 and "sfx_Nunu_NunuBloodBoilAttack2" or "sfx_Nunu_NunuBloodBoilAttack1"
            end
        end,
        onAutoHit = function(T, player, t)
            if NU.p(T).boil > 0 and not t.isGrid then NU.cleave(T, player, t) end
        end,
        locomotion = function(T, moving)
            if moving and NU.p(T).boil > 0 then return "nunu_run_bloodboil01", D.anims.runSpeed end
        end,
        pose = function(T, player, dt)
            local w = NU.p(T).w
            if w then
                w.anim = w.anim + dt
                if w.anim < D.anims.len.nunu_spell2_in then return "nunu_spell2_in", w.anim, 2 end
                return "nunu_spell2", w.anim - D.anims.len.nunu_spell2_in, 0
            end
        end,
        noAttack = function(T) local K = T.state(); return K ~= nil and (K.p.w ~= nil or K.p.r ~= nil) end,
        tick = function(T, player)
            NU.passiveTick(T)
            NU.wTick(T, player)
            NU.ballTick(T, player)
            NU.eTick(T, player)
            NU.rTick(T, player)
        end,
    },
}) D = kit.def
