-- Skarner. Numbers from ../reference/league/skarner (scripts/champ_info.py skarner), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local SK = {}
SK.P_STACK_T, SK.P_TICK = 4, 0.5
SK.Q_WINDOW, SK.Q_RECAST = 5, 0.5               -- wiki: attacks within 5 s of each other; Upheaval from 0.5 s in
SK.Q_THROW_RANGE, SK.Q_THROW_SPEED, SK.Q_THROW_W = 1050, 1600, 90
SK.Q_THROW_CAP = { 160, 220, 280, 340, 400 }    -- wiki: Upheaval's max-health cap on monsters (+ the ratios)
SK.W_RADIUS, SK.W_DELAY = 625, 0.3              -- wiki: 600 to 700 (edge); the 0.3 s cast
SK.E_STEP, SK.E_TURN = 0.25, 60                 -- speed steps every 0.25 s; turning toward the cursor (no rate given)
SK.E_RECAST = 0.25
SK.R_FROM, SK.R_TARGETS = -50, 3                -- BackwardOffset; the first 3 suppressed
SK.ROCK_RUN = 321.7                             -- run_rock's own speed (feet) x skin scale

function SK.p(T) return T.state().p end

-- Threads of Vibration: attacks, Shattered Earth, Upheaval and Impale stack Quaking (4 s); at 3 the enemy takes
-- PercentHealthDamage of its max health over 4 s (every 0.5 s), capped at DamageMonsterCap on monsters
function SK.quake(T, player, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p, pv = SK.p(T), D.passive.dv
    local h = GetPtrHash(e)
    local s = p.quake[h]
    if not s then s = { e = e, n = 0 }; p.quake[h] = s end
    if s.dot then return end
    s.n = s.n + 1
    s.left = T.frames(pv.Duration)
    T.vfxStop(s.fx)
    if s.n >= pv.StacksToTriggerPassive then
        s.n = 0
        s.dot = T.frames(pv.Duration)
        s.tick = 0
        s.fx = T.vfx("Skarner_P_DoT", { follow = e, height = T.midHeight(e) })
        T.play("sfx_Skarner_SkarnerP_loop", 0.6)
    else
        s.fx = T.vfx(s.n == 1 and "Skarner_P_Hit_Once" or "Skarner_P_Hit_Twice", { follow = e, height = T.midHeight(e) })
    end
end
function SK.quakeTick(T, player)
    local p, pv = SK.p(T), D.passive.dv
    local ticks = pv.Duration / pv.TickFrequency
    for h, s in pairs(p.quake) do
        if not s.e:Exists() or s.e:IsDead() then p.quake[h] = nil; T.vfxStop(s.fx)
        elseif s.dot then
            s.dot = s.dot - 1
            s.tick = s.tick + 1
            if s.tick >= T.frames(pv.TickFrequency) then
                s.tick = 0
                T.maxHpDamage(player, s.e, T.calc(D.passive, "PercentHealthDamage", 1) / ticks, "magic",
                    T.calc(D.passive, "DamageMonsterCap", 1) / ticks)
            end
            if s.dot <= 0 then p.quake[h] = nil; T.vfxStop(s.fx) end
        else
            s.left = s.left - 1
            if s.left <= 0 then p.quake[h] = nil; T.vfxStop(s.fx) end
        end
    end
end
function SK.stacks(T, e)
    local s = SK.p(T).quake[GetPtrHash(e)]
    return s and not s.dot and s.n or 0
end

-- Shattered Earth: three empowered attacks hit around the target for AbilityDamage; the third adds MaxHPPercent max
-- health and slows. Upheaval (the recast) throws the boulder: it bursts on the first enemy with all of it
function SK.qSplash(T, player, t, q, last)
    local sp = D.Q
    for _, e in ipairs(T.enemiesNear(t.Position, T.lu(sp.dv.AttackRadius))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(sp, "AbilityDamage", q.rank), "physical", true)
            if last then
                T.maxHpDamage(player, e, sp.dv.MaxHPPercent, "physical", T.val(sp.dv.MonsterDamageCap, q.rank))
                T.slow(e, sp.dv.SlowPercent, sp.dv.SlowDuration)
            end
            if e ~= t then SK.quake(T, player, e) end
        end
    end
    T.vfx(last and "Skarner_Q_Empowered_BA_tar_03" or (q.n == 2 and "Skarner_Q_Empowered_BA_tar_01" or "Skarner_Q_Empowered_BA_tar_02"),
        { follow = t, height = T.midHeight(t) })
    T.vfx("Skarner_Q_Empowered_BA_AOE", { pos = t.Position })
end
function SK.qEnd(T, quiet)
    local p = SK.p(T)
    local q = p.q
    if not q then return end
    p.q = nil
    T.vfxStop(q.fx)
    T.state().s.Q.recast = nil
    T.startCd("Q")
    if not quiet then
        T.vfx("Skarner_Q_Rock_Fizzle", { model = true })
        T.play("sfx_Skarner_SkarnerQ_buffdeactivate", 0.6)
    end
end
function SK.throw(T, player, dir, now)   -- now: no cast time of its own (Impale's lets it go)
    local p, sp = SK.p(T), D.Q
    local q = p.q
    if not q then return end
    SK.qEnd(T, true)
    T.playAction("spell1_toss_to_idle", 1, dir, true)
    T.play("sfx_SkarnerQRockThrow_OnCast", 0.9)
    local function go(T)
        T.play("sfx_Skarner_SkarnerQThrow_missilelaunch", 0.8)
        local ctx = { player = player, rank = q.rank, sp = sp, key = "Q", hits = {}, dir = dir }
        local cap = SK.Q_THROW_CAP[math.max(1, math.min(5, q.rank))] + 0.9 * T.bonusAd() + sp.dv.BonusHealthRatio * T.bonusHp()
        local m = T.launch(ctx, { dir = dir, range = SK.Q_THROW_RANGE, speed = SK.Q_THROW_SPEED, width = SK.Q_THROW_W, height = 60,
            vfx = "Skarner_P_Rock_2",
            onArrive = function(T, c, t)
                T.vfx("Skarner_Q_Mis_AOE", { pos = t.Position })
                T.play("sfx_Skarner_SkarnerQThrow_hit", 0.9)
                for _, e in ipairs(T.enemiesNear(t.Position, T.lu(sp.dv.AttackRadius))) do
                    if not e.isGrid and T.validTarget(e) then
                        T.damage(player, e, T.calc(sp, "AbilityDamage", c.rank), "physical", true)
                        T.maxHpDamage(player, e, sp.dv.MaxHPPercent, "physical", cap)
                        T.slow(e, sp.dv.SlowPercent, sp.dv.SlowDuration)
                        SK.quake(T, player, e)
                        T.vfx("Skarner_Q_Mis_AOE_tar_01", { follow = e, height = T.midHeight(e) })
                    end
                end
            end })
        m.onEnd = function(T, c, pos) T.vfx("Skarner_Q_Rock_Fizzle", { pos = pos }) end
    end
    if now then go(T) else T.windup({ key = "Q", seconds = 0.25, fn = go }) end   -- SkarnerQRockThrow's mCastTime
end

-- Ixtal's Impact: a charge over terrain, speeding up from InitialSpeed by Acceleration every 0.25 s, turning toward
-- the cursor; the first enemy met is carried GrabHitboxOffset+VictimOffsetIncrease ahead (bosses are too big: they
-- stop him and are pinned at once); carried into a rock or wall they are pinned (PinDamage, StunDuration)
function SK.eTick(T, player)
    local p, sp = SK.p(T), D.E
    local e = p.e
    if not e then return end
    e.t = e.t + 1
    local down = Input.IsButtonPressed(T.KEYS.E, player.ControllerIndex)
    if down and not e.wasDown and e.t >= T.frames(SK.E_RECAST) then SK.eEnd(T, player); return end
    e.wasDown = down
    if e.t % T.frames(SK.E_STEP) == 0 then e.speed = math.min(sp.dv.MaximumSpeed, e.speed + sp.dv.Acceleration) end
    local want = T.mouse() - player.Position
    if want:Length() > 1 then
        local a, b = math.atan(e.dir.Y, e.dir.X), math.atan(want.Y, want.X)
        local d = (b - a + math.pi) % (2 * math.pi) - math.pi
        local step = math.rad(SK.E_TURN) / T.FPS
        a = a + math.max(-step, math.min(step, d))
        e.dir = Vector(math.cos(a), math.sin(a))
    end
    local speed = e.speed
    if e.victim then speed = math.max(sp.dv.MinGrabbedSpeed, speed) + sp.dv.GrabbedMoveSpeedBonus end
    local ds = T.state().dash
    if not ds then SK.eEnd(T, player); return end
    ds.dir, ds.speed, ds.left = e.dir, T.perFrame(speed), 1e6
    if T.frame() % 9 == 0 then T.play("sfx_Skarner_SkarnerEMovement_footstep", 0.4) end
    local room = Game():GetRoom()
    local ahead = player.Position + e.dir * (player.Size + T.perFrame(speed) + 2)
    if e.victim then
        local v = e.victim
        if not v:Exists() or v:IsDead() then SK.eEnd(T, player); return end
        local hold = player.Position + e.dir * (player.Size + v.Size + T.lu(sp.dv.GrabHitboxOffset))
        local front = hold + e.dir * (v.Size + 2)
        local c = room:GetGridCollisionAtPos(front)
        if not room:IsPositionInRoom(front, 0) or c == GridCollisionClass.COLLISION_SOLID or c == GridCollisionClass.COLLISION_WALL then
            SK.pin(T, player, v)
            return
        end
        v.Position, v.Velocity = hold, Vector(0, 0)
        e.post = e.post - T.perFrame(speed)
        if e.post <= 0 then SK.eEnd(T, player); return end
    else
        local c = T.lu(sp.dv.GrabHitboxOffset)
        local center = player.Position + e.dir * c
        for _, x in ipairs(T.enemiesNear(center, T.lu(sp.dv.GrabHitboxRadius) + 40)) do
            if not x.isGrid and T.validTarget(x) and x.Position:Distance(center) <= T.lu(sp.dv.GrabHitboxRadius) + x.Size then
                if x:IsBoss() then SK.pin(T, player, x); return end
                e.victim = x
                e.post = T.lu(sp.dv.DistancePostGrab)
                T.stun(x, sp.dv.ChargeDuration)
                T.vfx("Skarner_E_Grab_HitFX", { follow = x, height = T.midHeight(x) })
                e.vfx2 = T.vfx("Skarner_E_State_Grabbed", { follow = x, height = T.midHeight(x) })
                T.vfxStop(e.fx)
                e.fx = T.vfx("Skarner_E_Dash_GrabbingState", { model = true })
                T.play("sfx_Skarner_SkarnerEGrab_buffactivate", 0.9)
                T.playAction("spell3_grab", 1, e.dir, true)
                break
            end
        end
    end
    if not room:IsPositionInRoom(ahead, 0) or room:GetGridCollisionAtPos(ahead) == GridCollisionClass.COLLISION_WALL then
        SK.eEnd(T, player); return
    end
    if e.t >= T.frames(sp.dv.ChargeDuration) then SK.eEnd(T, player) end
end
function SK.pin(T, player, v)
    local p, sp = SK.p(T), D.E
    local e = p.e
    T.damage(player, v, T.calc(sp, "PinDamage", e.rank), "physical", true)
    T.stun(v, sp.dv.StunDuration)
    T.vfx("Skarner_E_Interior_Wall_Booms", { pos = v.Position })
    T.vfx("Skarner_E_Cas_Crater", { pos = v.Position })
    T.play("sfx_Skarner_SkarnerE_hit", 1)
    T.vo("vo_Skarner_Spell3DEStun", 0.6)
    SK.eEnd(T, player, true)
end
function SK.eEnd(T, player, pinned)
    local p = SK.p(T)
    local e = p.e
    if not e then return end
    p.e = nil
    local ds = T.state().dash
    if ds then ds.left = 0 end
    T.vfxStop(e.fx)
    T.vfxStop(e.vfx2)
    if e.victim and not pinned and e.victim:Exists() then T.stun(e.victim, 0.01) end   -- let go
    T.startCd("E")
    if p.q then p.q.left = math.max(p.q.left, T.frames(D.E.dv.MinimumQRenew)) end
    T.play("sfx_Skarner_SkarnerEMovement_wall_exit", 0.5)
end

-- Impale: a trapezoid from 50 behind to 625 ahead (175 wide at him, 100 at the end); all hit take Damage, the first 3
-- (champions first) are suppressed and carried HoldDistance ahead for 1.5 s, then dropped DropDistance on
function SK.impale(T, ctx)
    local p, sp, player = SK.p(T), D.R, ctx.player
    if p.q then SK.throw(T, player, ctx.dir, true) end   -- Upheaval first
    local hit = {}
    local from = player.Position + ctx.dir * T.lu(SK.R_FROM)
    local len = T.lu(sp.range - SK.R_FROM)
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.range) + 60)) do
        if not e.isGrid and T.validTarget(e) then
            local rel = e.Position - from
            local along = rel:Dot(ctx.dir)
            if along >= -e.Size and along <= len + e.Size then
                local f = math.max(0, math.min(1, along / len))
                local half = T.lu(sp.dv.HitboxStartHalfWidth + (sp.dv.HitboxEndHalfWidth - sp.dv.HitboxStartHalfWidth) * f)
                if math.abs(rel.X * ctx.dir.Y - rel.Y * ctx.dir.X) <= half + e.Size then hit[#hit + 1] = e end
            end
        end
    end
    table.sort(hit, function(a, b)
        local ca, cb = T.isChampion(a), T.isChampion(b)
        if ca ~= cb then return ca end
        return a.Position:Distance(player.Position) < b.Position:Distance(player.Position)
    end)
    T.vfx("Skarner_R_AoE_Impale", { pos = player.Position, dir = ctx.dir })
    T.play("sfx_Skarner_SkarnerR_missilelaunch", 0.9)
    local held = {}
    for i, e in ipairs(hit) do
        T.damage(player, e, T.calc(sp, "Damage", ctx.rank), "magic", true)
        SK.quake(T, player, e)
        T.vfx("Skarner_R_Impale_Tar", { follow = e, height = T.midHeight(e) })
        if i <= SK.R_TARGETS then
            T.stun(e, sp.dv.Duration)
            held[#held + 1] = { e = e, fx = T.vfx("Skarner_R_State_Grabbed", { follow = e, height = T.midHeight(e) }),
                                icon = T.vfx("Skarner_R_Suppress_Icon", { follow = e, height = T.midHeight(e) + 40 }) }
        end
    end
    if #hit > 0 then T.play("sfx_Skarner_SkarnerR_hit", 1) end
    if #held > 0 then
        T.buff("Impale", { ms = sp.dv.SpeedBoostAmount, seconds = sp.dv.SpeedBoostDuration })
        p.r = { held = held, left = T.frames(sp.dv.Duration), dir = ctx.dir,
                fx = T.vfx("Skarner_R_Impale_State_Skarner", { model = true }) }
        T.play("sfx_Skarner_SkarnerR_buffactivate", 0.8)
    end
end
function SK.rTick(T, player)
    local p, sp = SK.p(T), D.R
    local r = p.r
    if not r then return end
    r.left = r.left - 1
    if player.Velocity:Length() > 0.5 then r.dir = player.Velocity:Normalized() end
    local room = Game():GetRoom()
    for i, h in ipairs(r.held) do
        local e = h.e
        if e:Exists() and not e:IsDead() and not e:IsBoss() then
            local side = (i - (#r.held + 1) / 2) * 30
            local pos = player.Position + r.dir * T.lu(sp.dv.HoldDistance) + r.dir:Rotated(90) * side
            if room:IsPositionInRoom(pos, 0) then e.Position, e.Velocity = pos, Vector(0, 0) end
        end
    end
    if r.left <= 0 then
        p.r = nil
        T.vfxStop(r.fx)
        for _, h in ipairs(r.held) do
            T.vfxStop(h.fx); T.vfxStop(h.icon)
            if h.e:Exists() and not h.e:IsBoss() then
                local drop = h.e.Position + r.dir * T.lu(sp.dv.DropDistance)
                local c = room:GetGridCollisionAtPos(drop)
                if room:IsPositionInRoom(drop, 0) and c == GridCollisionClass.COLLISION_NONE then h.e.Position = drop end
            end
        end
        T.play("sfx_Skarner_SkarnerR_buffdeactivate", 0.7)
    end
end

local kit = T.define("skarner", {
    base = { hp = 630, hpLvl = 110, regen = 7.5, regenLvl = 0.75, ad = 63, adLvl = 5, armor = 33, armorLvl = 4.5, mr = 32, mrLvl = 2.05, ms = 335, range = 150, as = 0.625, asLvl = 0.02, windupOffset = 0 },
    mana = { 320, 40, 1.44, 0.15 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idlebase", run = "runbase", death = "death", runSpeed = 268.1,   -- the run clip's own speed (feet) x skin scale
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            baseattack1 = 2.7, baseattack1_rock = 2.7, baseattack2 = 2.7, baseattack2_rock = 2.7,
            channel_loop = 1.03, channel_loop_rock = 1.03, crit = 2.7, dance = 1.9,
            dance_var02 = 3.47, death = 4.13, emote_rock_generic = 2.2, idle_homeguard = 1.7,
            idle_rock = 3.37, idlebase = 3.37, idlein = 1.37, idlein_homeguard = 2.03,
            idlein_rock = 1.37, joke = 4.2, knockup = 1.37, knockup_rock = 1.37,
            laugh = 5.03, passiveattack1_hit = 0.37, passiveattack1_settle = 2.33, passiveattack1_settle_moving = 2.33,
            passiveattack2_hit = 0.37, passiveattack2_settle = 2.33, passiveattack2_settle_moving = 2.33, passiveattack3_hit = 0.37,
            passiveattack3_settle = 2.33, passiveattack3_settle_moving = 2.33, recall = 8.7, recallwindown = 2.33,
            respawn = 2.7, rock_rotadd_0 = 0.07, rock_rotadd_180 = 0.07, rock_rotadd_90 = 0.07,
            run_homeguard = 1.7, run_homeguard_rock = 1.7, run_rock = 1.7, runbase = 1.7,
            runin_homeguard = 2.03, spell1_pickup_moving = 1.83, spell1_pickup_v2 = 2.03, spell1_rock_melee_attack1 = 2.7,
            spell1_toss_to_idle = 1.87, spell1_toss_to_run = 1.87, spell2 = 0.4, spell2_idlein = 0.63,
            spell2_r = 0.4, spell2_rock = 0.4, spell2_rock_idlein = 0.63, spell2_rock_runin = 0.97,
            spell2_runin = 0.97, spell3_grab = 3.37, spell3_run = 1.7, spell3_run_rock = 1.7,
            spell3_startup = 1.03, spell3_startup_rock = 1.03, spell4_channel = 1.03, spell4_hit1 = 0.17,
            spell4_idle = 1.7, spell4_run_b = 2.7, spell4_run_f = 2.7, spell4_run_l = 2.7,
            spell4_run_r = 2.7, spell4_ult_run_b = 2.7, spell4_ult_run_f = 2.7, spell4_ult_run_l = 2.7,
            spell4_ult_run_r = 2.7, stunned = 2.5, stunned_rock = 2.5, taunt = 5.5,
            ["turn-180"] = 0.53, ["turn-90"] = 0.53, turn0 = 0.53, turn180 = 0.53,
            turn90 = 0.53,
        },
        impact = { baseattack1 = 10, baseattack2 = 10, crit = 10, baseattack1_rock = 10, baseattack2_rock = 10, spell1_rock_melee_attack1 = 10 },   -- castFrame
    },
    attack = {
        anims = { "baseattack1", "baseattack2" }, crit = "crit",
        snd = { "sfx_SkarnerBasicAttack", "sfx_SkarnerBasicAttack2" },
        hit = "Skarner_BA_tar_01", critHit = "Skarner_BA_tar_crit_01",
    },
    greet = "vo_Skarner_Move2DFirst",
    killVo = "vo_Skarner_Kill3DGeneral",
    -- Threads of Vibration: SK.quake, SK.quakeTick
    passive = {
        name = "Threads of Vibration",
        dv = { StacksToTriggerPassive = 3, Duration = 4, TickFrequency = 0.5 },
        calc = {
            PercentHealthDamage = function(T, v, c) return (T.byLevel(5, 9)) * (0.01) end,
            DamageMonsterCap = function(T, v, c) return T.byLevel(100, 300) end,
        },
        pct = { PercentHealthDamage = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Shattered Earth / Upheaval: the empowered attacks in attackAnim/onAutoHit (SK.qSplash), the throw SK.throw
    Q = {
        name = "Shattered Earth / Upheaval", spell = "SkarnerQ",
        kind = "self", cdAfter = true,
        cd = { 8, 8, 6.75, 5.5, 4.25, 3, 3 }, cost = 30, cast = 0.35, anim = "spell1_pickup_v2",
        snd = { cast = "sfx_SkarnerQ_OnCast", mis = false, hit = false },
        vfx = { cast = "Skarner_Q_Activate_Claws" },
        dv = { RockHoldDuration = 5, AttackRadius = 300, BaseDamage = { 0, 10, 20, 30, 40, 50, 60 }, MaxHPPercent = 0.11, SlowDuration = 1, SlowPercent = 0.4, MonsterDamageCap = { 100, 150, 200, 250, 300, 350, 400 }, AttackRange = 25, AttackSpeed = { 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45 }, BonusHealthRatio = 0.03, ADRatio = 0.9, TurretDamageMod = 1 },
        calc = {
            AbilityDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() + v("BonusHealthRatio") * T.bonusHp() end,
        },
        fire = function(T, ctx)
            local p = SK.p(T)
            SK.qEnd(T, true)
            p.q = { rank = ctx.rank, n = 3, age = 0, left = T.frames(SK.Q_WINDOW),
                    fx = T.vfx("Skarner_Q_State_Claws", { model = true }) }
            T.state().s.Q.recast = { left = 1e9, text = "Q", rank = ctx.rank }
            T.resetAttack()
        end,
        recast = function(T, rc, player, aim)
            local q = SK.p(T).q
            if not q or q.age < T.frames(SK.Q_RECAST) then return false end
            SK.throw(T, player, T.dirTo(player.Position, aim))
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Seismic Bastion: the shield as the cast starts (onCast), the quake when it ends
    W = {
        name = "Seismic Bastion", spell = "SkarnerW",
        kind = "custom",
        cd = { 10, 10, 9, 8, 7, 6, 6 }, cost = { 60, 65, 70, 75, 80, 80 }, cast = 0.3, castMove = 0, anim = "spell2", range = SK.W_RADIUS,
        snd = { cast = "sfx_Skarner_SkarnerW_OnCast", mis = false, hit = false },
        dv = { BaseDamage = { 30, 50, 70, 90, 110, 130, 150 }, DamageAPRatio = 0.8, InitialShieldRatio = 0.08, ShieldDuration = 2.5, SlowEffect = -0.2, SlowDuration = 1 },
        calc = {
            InitialShield = function(T, v, c) return v("InitialShieldRatio") * T.maxHp() end,
            Damage = function(T, v, c) return v("BaseDamage") + v("DamageAPRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            T.vfx("Skarner_W_Shockwave_Resonance", { pos = player.Position })
            T.play("sfx_Skarner_SkarnerW_missilelaunch", 0.8)
            local any = false
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(SK.W_RADIUS))) do
                if not e.isGrid and T.validTarget(e) then
                    T.damage(player, e, T.calc(sp, "Damage", ctx.rank), "magic", true)
                    T.slow(e, -sp.dv.SlowEffect, sp.dv.SlowDuration)
                    T.vfx("Skarner_W_Shockwave_tar", { follow = e, height = T.midHeight(e) })
                    any = true
                end
            end
            if any then T.play("sfx_Skarner_SkarnerW_hit", 0.8) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ixtal's Impact: SK.eTick, SK.pin, SK.eEnd
    E = {
        name = "Ixtal's Impact", spell = "SkarnerE",
        kind = "custom", cdAfter = true,
        cd = { 23, 22, 21, 20, 19, 18, 18 }, cost = { 50, 55, 60, 65, 70, 70 }, anim = "spell3_startup",
        snd = { cast = "sfx_SkarnerE_OnCast", mis = false, hit = false },
        dv = { ChargeDuration = 2.75, InitialSpeed = 150, Acceleration = 100, MaximumSpeed = 950, GrabHitboxRadius = 160, GrabHitboxOffset = 90, WallRevealRadius = 650, WallWarningRadius = 1750, GrabbedMoveSpeedBonus = 200, MinGrabbedSpeed = 650, DistancePostGrab = 675, StunDuration = 1.1, PinBaseDamage = { 0, 30, 60, 90, 120, 150, 180 }, ADRatio = 1.2, PinDamageRatio = 0.06, VictimOffsetIncrease = 200, RefundPercent = 0.65, MinimumQRenew = 1.5, InitialHitboxRadius = 160, InitialHitboxOffset = 90, SecondHitboxDelay = 0.3, SecondHitboxRadius = 100, SecondHitboxOffset = 150, FinalHitboxDelay = 0.4 },
        calc = {
            PinDamage = function(T, v, c) return v("PinBaseDamage") + v("ADRatio") * T.bonusAd() + v("PinDamageRatio") * T.maxHp() end,
        },
        fire = function(T, ctx)
            local p, sp, player = SK.p(T), ctx.sp, ctx.player
            T.dash(ctx, player.Position + ctx.dir * T.lu(10000), sp.dv.InitialSpeed, {})
            p.e = { rank = ctx.rank, t = 0, dir = ctx.dir, speed = sp.dv.InitialSpeed, wasDown = true,
                    fx = T.vfx("Skarner_E_Dash_Sonic_Boom", { model = true }) }
            T.playAction("spell3_run", 1, ctx.dir, true)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Impale: SK.impale, SK.rTick
    R = {
        name = "Impale", spell = "SkarnerR",
        kind = "custom",
        cd = { 120, 120, 105, 90, 90, 90, 90 }, cost = 100, cast = 0.75, anim = "spell4_channel", range = 625,
        snd = { cast = "sfx_Skarner_SkarnerR_cast", mis = false, hit = false },
        vfx = { tell = "Skarner_R_Indicator", cast = "Skarner_R_cas_01" },
        dv = { BackwardOffset = 50, HitboxStartHalfWidth = 175, HitboxEndHalfWidth = 100, BaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, Duration = 1.5, HoldDistance = 300, SpeedBoostAmount = 0.4, SpeedBoostDuration = 1.5, DropDistance = 200 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 1 * T.ap() end,
        },
        fire = function(T, ctx)
            SK.impale(T, ctx)
            T.playAction("spell4_hit1", 1, ctx.dir, true)
            if SK.p(T).r then T.vo("vo_Skarner_Spell3DRHitMax", 0.4) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { quake = {} } end,
        newRoom = function(T)
            local p = SK.p(T)
            for _, s in pairs(p.quake) do T.vfxStop(s.fx) end
            p.quake, p.r = {}, nil
            if p.q then p.q.fx = T.vfx("Skarner_Q_State_Claws", { model = true }) end
        end,
        onCast = function(T, ctx)
            if ctx.key == "W" then
                T.shield(T.calc(D.W, "InitialShield", ctx.rank), D.W.dv.ShieldDuration)
                T.vfx("Skarner_W_Shield", { model = true, track = D.W.dv.ShieldDuration })
                if SK.p(T).q then T.playAction("spell2_rock", 1, ctx.dir, false) end
            end
        end,
        attackAnim = function(T, n, player, t)
            local q = SK.p(T).q
            if q then
                if q.n <= 1 then return "spell1_rock_melee_attack1", "sfx_SkarnerQRockAttack" end
                return q.n == 3 and "baseattack1_rock" or "baseattack2_rock", "sfx_SkarnerQClawAttack"
            end
            if T.state().autoCrit then return "crit", "sfx_SkarnerCritAttack" end
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid or not T.validTarget(t) then return end
            local p = SK.p(T)
            local q = p.q
            if q then
                local last = q.n <= 1
                SK.qSplash(T, player, t, q, last)
                q.n = q.n - 1
                q.left = T.frames(SK.Q_WINDOW)
                if last then SK.qEnd(T, true) end
            end
            SK.quake(T, player, t)
        end,
        asBonus = function(T)
            local K = T.state()
            return (K and K.p.q) and T.val(D.Q.dv.AttackSpeed, K.p.q.rank) or 0
        end,
        range = function(T, player, r)
            local K = T.state()
            if K and K.p.q then return r + D.Q.dv.AttackRange end
        end,
        locomotion = function(T, moving)
            local K = T.state()
            if not K then return end
            if K.p.r then return moving and "spell4_run_f" or "spell4_idle", D.anims.runSpeed end
            if K.p.q then return moving and "run_rock" or "idle_rock", SK.ROCK_RUN end
        end,
        tick = function(T, player)
            local p = SK.p(T)
            SK.quakeTick(T, player)
            SK.eTick(T, player)
            SK.rTick(T, player)
            local q = p.q
            if q then
                q.age = q.age + 1
                if not p.e then   -- the hold time waits while he charges
                    q.left = q.left - 1
                    if q.left <= 0 then SK.qEnd(T) end
                end
            end
        end,
    },
}) D = kit.def
