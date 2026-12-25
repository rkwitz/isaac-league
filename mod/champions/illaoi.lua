-- Illaoi. Numbers from ../reference/league/illaoi (scripts/champ_info.py illaoi), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local IL = {}
IL.SLAM_DELAY = 0.75                 -- a tentacle's windup before the slam lands (not in the bins: Q's own cast time)
IL.R_FASTER = 1.5                    -- Leap of Faith: tentacles slam 50% faster
IL.REPEAT_WINDOW, IL.REPEAT_CUT, IL.REPEAT_MAX = 0.66, 0.5, 0.75   -- the wiki: 50% less per recent slam, at most 75%
IL.R_MAX = 5                         -- Leap of Faith: one tentacle per enemy hit, up to the 5 champions a team has
IL.W_RANGE = 225                     -- the wiki: Harsh Lesson's bonus attack range
IL.E_RANGE, IL.E_SPEED, IL.E_WIDTH = 950, 1900, 50   -- IllaoiEMis
IL.TENTACLE_LENS = { illaoiminion_attack1 = 2.7, illaoiminion_death = 1.7, illaoiminion_idleangry = 9.03, illaoiminion_spawn = 2.6 }

function IL.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- a slam's damage: level-scaled plus 110% AD and 40% AP, raised by Tentacle Smash's rank
function IL.slamDmg(T)
    local r = T.rank("Q")
    local amp = r > 0 and T.val(D.Q.dv.TentacleDamageAmp, r) or 0
    return (T.byLevel(9, 180) + D.Q.dv.TotalADRatio * T.totalAd() + D.Q.dv.APRatio * T.ap()) * (1 + amp)
end

-- Tentacles: pets that stand by the walls and slam when her abilities tell them to
function IL.tentacles(T)
    local out = {}
    for _, t in ipairs(IL.p(T).tents) do if not t.gone and not t.dying then out[#out + 1] = t end end
    IL.p(T).tents = out
    return out
end
-- a spot against a wall within reach of `from`, at least `gap` from every other tentacle (nil: none)
function IL.wallSpot(T, from, reach, gap, near)
    local room = T.room()
    local spots = {}
    for i = 0, 23 do
        local a = i * math.pi / 12
        local dir = Vector(math.cos(a), math.sin(a))
        for d = 10, reach, 8 do
            local q = from + dir * d
            if room:GetGridCollisionAtPos(q) ~= GridCollisionClass.COLLISION_NONE or not room:IsPositionInRoom(q, 0) then
                if d > 24 then spots[#spots + 1] = from + dir * (d - 16) end
                break
            end
        end
    end
    local best, bd = nil, nil
    for _, s in ipairs(spots) do
        local ok = true
        for _, t in ipairs(IL.tentacles(T)) do if t.pos:Distance(s) < gap then ok = false; break end end
        if ok then
            local d = near and s:Distance(near) or math.random()
            if not bd or d < bd then best, bd = s, d end
        end
    end
    return best
end
function IL.spawn(T, pos)
    local p = IL.p(T)
    local t = T.pet({ model = "illaoi_tentacle", pos = pos, seconds = D.passive.dv.TentacleDisabledLifetime, fixed = true, ms = 0, range = 0,
        anims = { spawn = "illaoiminion_spawn", idle = "illaoiminion_idleangry", run = "illaoiminion_idleangry",
                  attacks = { "illaoiminion_attack1" }, death = "illaoiminion_death", dormant = "illaoiminion_idleangry" },
        lens = IL.TENTACLE_LENS,
        onEnd = function(T, pet) T.vfx("Illaoi_P_TentacleRemove", { pos = pet.pos }) end })
    t.dormant = true
    local d = T.player().Position - pos
    t.yaw = math.atan(d.X, d.Y)
    T.vfx("Illaoi_P_TentacleSpawn", { pos = pos })
    T.petVfx(t, "Illaoi_P_TentacleBase", D.passive.dv.TentacleDisabledLifetime)
    T.play("sfx_Illaoi_IllaoiTentacleSpawn_buffactivate", 0.5)
    p.tents[#p.tents + 1] = t
    return t
end

-- a slam toward a point: after the windup, PassiveTentacleLength x 200 of damage; enemies hit by several slams
-- in a moment take less; a slam that hits heals her MissingHPPercentHeal of her missing health
function IL.slam(T, t, at)
    if t.slam or t.busy > 0 then return end
    local d = at - t.pos
    if d:Length() < 1 then return end
    local dir = d:Normalized()
    t.yaw = math.atan(dir.X, dir.Y)
    t.anim, t.time, t.flags = "illaoiminion_attack1", 0, 2
    local faster = IL.p(T).rLeft > 0 and IL.R_FASTER or 1
    t.slam = { dir = dir, left = math.max(1, math.floor(T.frames(IL.SLAM_DELAY) / faster)) }
    T.vfx("Illaoi_P_TentacleCas", { pos = t.pos, dir = dir })
    T.play("sfx_Illaoi_IllaoiTentacleAttack_OnBuffCast", 0.4)
end
function IL.slamLand(T, player, t)
    local p, dir = IL.p(T), t.slam.dir
    t.slam = nil
    local len, half = T.lu(D.passive.dv.PassiveTentacleLength), T.lu(D.passive.dv.PassiveTentacleWidth / 2)
    T.vfx("Illaoi_P_impact", { pos = t.pos + dir * (len / 2), dir = dir })
    T.play("sfx_Illaoi_IllaoiTentacleAttack_Ground_Hit", 0.5)
    IL.strike(T, player, T.inLine(t.pos, dir, len, half), IL.slamDmg(T), "Illaoi_P_tar", t.pos, dir, len, half)
end
-- the hits of one slam (a tentacle's or Tentacle Smash's), and its heal
function IL.strike(T, player, list, dmg, fx, from, dir, len, half)
    local p = IL.p(T)
    local now = Isaac.GetFrameCount()
    local any, spiritHit = false, false
    for _, e in ipairs(list) do
        if not e.isGrid and T.validTarget(e) then
            local h = GetPtrHash(e)
            local rec = p.slammed[h]
            if rec and now - rec.at > T.frames(IL.REPEAT_WINDOW) then rec = nil end
            local cut = rec and math.min(IL.REPEAT_MAX, IL.REPEAT_CUT * rec.n) or 0
            if p.spirit and GetPtrHash(p.spirit.e) == h then spiritHit = true end
            T.damage(player, e, dmg * (1 - cut), "physical", true)
            p.slammed[h] = { at = now, n = (rec and rec.n or 0) + 1 }
            T.vfx(fx, { follow = e, height = T.midHeight(e) })
            any = true
        end
    end
    -- the spirit (a point of its own) is struck when the slam crosses it
    local s = p.spirit
    if s and not spiritHit then
        local rel = s.pos - from
        local along = rel:Dot(dir)
        if along >= 0 and along <= len and math.abs(rel.X * dir.Y - rel.Y * dir.X) <= half + 10 then
            IL.hitSpirit(T, player, dmg)
            any = true
        end
    end
    if any then
        T.play("sfx_Illaoi_IllaoiTentacleAttack_champ_hit", 0.5)
        local missing = T.maxHp(player) - T.H.hp
        if missing > 0 then
            T.heal(player, missing * D.passive.dv.MissingHPPercentHeal)
            T.vfx("Illaoi_P_Heal", { model = true })
        end
    end
end
-- every tentacle that reaches `at` slams at it
function IL.command(T, at)
    for _, t in ipairs(IL.tentacles(T)) do
        if t.pos:Distance(at) <= T.lu(D.passive.dv.PassiveTentacleLength) then IL.slam(T, t, at) end
    end
end
function IL.tentTick(T, player)
    local p = IL.p(T)
    for _, t in ipairs(IL.tentacles(T)) do
        t.dormant = true
        if t.slam then
            t.slam.left = t.slam.left - 1
            if t.slam.left <= 0 then IL.slamLand(T, player, t) end
        end
    end
    -- Prophet of an Elder God: a new one by the nearest walls when none is near (SpawnCD)
    if p.spawnCd > 0 then p.spawnCd = p.spawnCd - 1; return end
    local s = IL.wallSpot(T, player.Position, T.lu(D.passive.dv.SpawnRadius), T.lu(D.passive.dv.SpawnDensity))
    if s then
        IL.spawn(T, s)
        p.spawnCd = T.frames(T.calc(D.passive, "SpawnCD", 1))
    end
end

-- Tentacle Smash: a tentacle rises behind her and slams forward (800 x 200) for the slam's damage
function IL.smash(T, ctx)
    local player = ctx.player
    local dir = ctx.dir
    local len, half = T.lu(D.Q.dv.TentacleLength), T.lu(D.Q.dv.TentacleWidth / 2)
    T.vfx("Illaoi_Q_tentacle", { pos = player.Position, dir = dir })
    T.vo("vo_Illaoi_IllaoiQ_cast3D", 0.4)
    IL.strike(T, player, T.inLine(player.Position, dir, len, half), IL.slamDmg(T), "Illaoi_Q_tar", player.Position, dir, len, half)
end

-- Harsh Lesson: the next attack reaches 225 further, leaps to the target from beyond her own reach, deals a share
-- of its max health (at least WMinDamage; at most 300 against monsters) and makes the tentacles near it slam
function IL.lesson(T, ctx, e)
    local player = ctx.player
    local cur, max = T.leagueHp(e)
    local dmg = math.max(T.val(D.W.dv.WMinDamage, ctx.rank), T.calc(D.W, "HealthPercentTotal", ctx.rank) * max)
    if not T.isChampion(e) then dmg = math.min(dmg, D.W.dv.MonsterDamageCap) end
    T.damage(player, e, dmg, "physical", true)
    T.vfx("Illaoi_W_tar", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Illaoi_IllaoiWAttack_buffactivate", 0.6)
    IL.command(T, e.Position)
    T.vfxStop(IL.p(T).wFx)
end
function IL.leapStart(T, player, t)
    local p = IL.p(T)
    local reach = T.lu(D.base.range) + player.Size + (t.Size or 10) + 10
    local d = t.Position - player.Position
    if d:Length() <= reach then return end
    p.leap = { t = t, speed = T.lu(T.calc(D.W, "DashSpeed", 1) + T.ms()) / T.FPS, reach = reach }
    T.vfx("Illaoi_W_LeapSwipe", { model = true })
end
function IL.leapTick(T, player)
    local l = IL.p(T).leap
    if not l then return end
    if not alive(l.t) then IL.p(T).leap = nil; return end
    local d = l.t.Position - player.Position
    if d:Length() <= l.reach then IL.p(T).leap = nil; return end
    player.Position = T.room():GetClampedPosition(player.Position + d:Normalized() * math.min(l.speed, d:Length() - l.reach), player.Size)
    player.Velocity = Vector(0, 0)
end

-- Test of Spirit: a chain pulls the spirit out of the first enemy hit for 7 s; it stays where it was torn out.
-- Hits on that enemy strike its spirit instead (the spirit has the enemy's health, EchoPercent echoes to the
-- body), and tentacles slam at it every TimeBetweenVesselTentacleSlams. If the spirit dies or the body gets
-- 1500 away, the body is a Vessel for 4 s: slowed 80% for 1.5 s, tentacles rise by it and keep slamming it.
function IL.test(T, ctx)
    local player = ctx.player
    T.play("sfx_Illaoi_IllaoiEMis_OnMissileLaunch", 0.6)
    T.vo("vo_Illaoi_IllaoiE_cast3D", 0.4)
    T.launch(ctx, { from = player.Position, dir = ctx.dir, range = IL.E_RANGE, speed = IL.E_SPEED, width = IL.E_WIDTH, height = 70,
        vfx = "Illaoi_E_Miss",
        onArrive = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            IL.endSpirit(T, false)
            local p = IL.p(T)
            T.vfx("Illaoi_E_misImpact", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Illaoi_IllaoiEMis_OnHit", 0.7)
            T.vo("vo_Illaoi_IllaoiEMis_hit3D", 0.5)
            local hp = T.leagueHp(e)
            local sec = D.E.dv.SpiritDuration
            p.spirit = { e = e, pos = e.Position, hp = hp, rank = ctx.rank, left = T.frames(sec), next = T.frames(D.E.dv.GraceBeforeDormantAfterELand),
                fx = T.vfx("Illaoi_E_Spirit", { pos = e.Position, track = sec }),
                ring = T.vfx("Illaoi_E_SpiritRing", { pos = e.Position, track = sec }),
                beam = T.vfx("Illaoi_E_LinkBeam", { pos = e.Position, target = e, targetHeight = T.midHeight(e), track = sec }) }
            T.play("sfx_Illaoi_IllaoiESpirit_OnBuffActivate", 0.6)
        end })
end
function IL.hitSpirit(T, player, dmg)
    local p = IL.p(T)
    local s = p.spirit
    if not s then return end
    s.hp = s.hp - dmg
    T.vfx("Illaoi_E_linkdamage", { pos = s.pos })
    T.play("sfx_Illaoi_IllaoiE_spirit_hit", 0.4)
    if alive(s.e) then
        p.echo = true
        T.damage(player, s.e, dmg * T.calc(D.E, "EchoPercent", s.rank), "true", true)   -- already mitigated by the hit
        p.echo = false
    end
    if s.hp <= 0 then
        T.vfx("Illaoi_E_SpiritDeath", { pos = s.pos })
        T.vfx("Illaoi_E_SpiritDeathDust", { pos = s.pos })
        IL.endSpirit(T, true)
    end
end
function IL.endSpirit(T, vessel)
    local p = IL.p(T)
    local s = p.spirit
    if not s then return end
    p.spirit = nil
    T.vfxStop(s.fx); T.vfxStop(s.ring); T.vfxStop(s.beam)
    if not vessel or not alive(s.e) then
        T.vfx("Illaoi_E_SpiritReturn", { pos = s.pos })
        T.play("sfx_Illaoi_IllaoiESpiritExpire_buffdeactivate", 0.5)
        return
    end
    local e = s.e
    local sec = D.E.dv.VesselDuration
    if p.vessel then T.vfxStop(p.vessel.fx) end
    p.vessel = { e = e, rank = s.rank, left = T.frames(sec), next = 0, spawn = 0,
        fx = T.vfx("Illaoi_E_Vessel", { follow = e, height = T.midHeight(e), track = sec }) }
    T.vfx("Illaoi_E_LinkBeamShatter", { follow = e, height = T.midHeight(e) })
    T.slow(e, D.E.dv.SlowAmount, D.E.dv.SlowDuration)
    T.play("sfx_Illaoi_IllaoiEVessel_buffactivate", 0.7)
end
function IL.spiritTick(T, player)
    local p = IL.p(T)
    local every = T.frames(T.calc(D.E, "TimeBetweenVesselTentacleSlams", 1) / (p.rLeft > 0 and IL.R_FASTER or 1))
    local s = p.spirit
    if s then
        s.left = s.left - 1
        if not alive(s.e) then IL.endSpirit(T, false)
        elseif s.e.Position:Distance(s.pos) > T.lu(D.E.dv.SpiritLeashRange) then IL.endSpirit(T, true)
        elseif s.left <= 0 then IL.endSpirit(T, false)
        else
            s.next = s.next - 1
            if s.next <= 0 then s.next = every; IL.command(T, s.pos) end
        end
    end
    local v = p.vessel
    if v then
        v.left = v.left - 1
        if v.left <= 0 or not alive(v.e) then
            T.vfxStop(v.fx); p.vessel = nil
            if alive(v.e) then T.vfx("Illaoi_E_Vessel_Cleared", { follow = v.e, height = T.midHeight(v.e) }) end
        else
            v.spawn = v.spawn - 1
            if v.spawn <= 0 then   -- tentacles rise by the vessel when they can (Density apart)
                v.spawn = 10
                local spot = IL.wallSpot(T, v.e.Position, T.lu(D.passive.dv.PassiveTentacleLength), T.lu(D.E.dv.Density), v.e.Position)
                if spot then IL.spawn(T, spot) end
            end
            v.next = v.next - 1
            if v.next <= 0 then v.next = every; IL.command(T, v.e.Position) end
        end
    end
end

-- Leap of Faith: she slams her idol down, DamageCalc to everything within 500 and a tentacle for each enemy hit
-- (up to 5); for 8 s tentacles slam 50% faster and Harsh Lesson's cooldown is 2 s
function IL.leap(T, ctx)
    local p, player = IL.p(T), ctx.player
    local sec = D.R.dv.Duration
    T.vfx("Illaoi_R_impact", { pos = player.Position })
    T.vfx("Illaoi_R_JumpDust", { pos = player.Position })
    T.vfx("Illaoi_R_TentacleBurst", { pos = player.Position })
    T.vo("vo_Illaoi_IllaoiR_cast3D", 0.6)
    local n = 0
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.R.dv.BuffRadius))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(D.R, "DamageCalc", ctx.rank), "physical", true)
            T.vfx("Illaoi_R_tar", { follow = e, height = T.midHeight(e) })
            if n < IL.R_MAX then
                n = n + 1
                local spot = IL.wallSpot(T, e.Position, T.lu(D.passive.dv.PassiveTentacleLength), 20, e.Position)
                IL.spawn(T, spot or T.room():GetClampedPosition(e.Position + (e.Position - player.Position):Resized(T.lu(150)), 20))
            end
        end
    end
    if n > 0 then T.play("sfx_Illaoi_IllaoiR_hit", 0.7) end
    p.rLeft = T.frames(sec)
    T.vfxStop(p.rFx)
    p.rFx = T.vfx("Illaoi_R_IllaoiBuff", { model = true, track = sec })
    T.play("sfx_Illaoi_IllaoiR_OnBuffActivate", 0.6)
end

local kit = T.define("illaoi", {
    base = { hp = 656, hpLvl = 115, regen = 9.5, regenLvl = 0.8, ad = 65, adLvl = 5, armor = 35, armorLvl = 5, mr = 32, mrLvl = 2.05, ms = 350, range = 125, as = 0.625, asLvl = 0.025, windupOffset = 0 },
    mana = { 350, 50, 1.5, 0.15 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "illaoi_idle1", run = "illaoi_run1", death = "illaoi_death", runSpeed = 278,   -- the run clip's own speed (feet) x skin scale
        spawn = "illaoi_recall_winddown",   -- played in the recall arrival beam
        len = {
            illaoi_attack1 = 2.2, illaoi_attack2 = 2.17, illaoi_attack3 = 2.17, illaoi_attack_tower = 2.17,
            illaoi_channel = 1.03, illaoi_channel_windup = 1.37, illaoi_crit = 2.03, illaoi_dance = 1.83,
            illaoi_dance_in = 1.37, illaoi_death = 2.63, illaoi_hastetest_01 = 1.7, illaoi_idle1 = 1.37,
            illaoi_idle1_in1 = 4.7, illaoi_idle2 = 3.8, illaoi_idletransition = 2.93, illaoi_joke = 5.7,
            illaoi_laugh = 2.6, illaoi_passive = 0.37, illaoi_recall = 8.7, illaoi_recall_winddown = 2.83,
            illaoi_run1 = 1.03, illaoi_runslow = 1.03, illaoi_spell1 = 3.13, illaoi_spell1_to_run = 0.43,
            illaoi_spell2 = 1.03, illaoi_spell2_long = 1.03, illaoi_spell2_long_a = 1.03, illaoi_spell2_long_b = 0.83,
            illaoi_spell2_long_to_run = 0.43, illaoi_spell2_to_idle = 1.17, illaoi_spell2_to_run = 0.43, illaoi_spell3_a = 1.37,
            illaoi_spell3_a_scale = 1.37, illaoi_spell3_b_long = 1.83, illaoi_spell3_b_medium = 1.83, illaoi_spell3_b_medium_further = 1.83,
            illaoi_spell3_b_short = 1.83, illaoi_spell4 = 1.33, illaoi_spell4_a_toidle = 1.2, illaoi_taunt = 5.23,
        },
        impact = { illaoi_attack1 = 12, illaoi_attack2 = 12, illaoi_attack3 = 12, illaoi_crit = 12, illaoi_spell2 = 7.5 },   -- castFrame (illaoi_spell2: Harsh Lesson's IllaoiWAttack)
    },
    attack = {
        anims = { "illaoi_attack1", "illaoi_attack2", "illaoi_attack3" }, crit = "illaoi_crit",
        snd = { "sfx_Illaoi_IllaoiBasicAttack", "sfx_Illaoi_IllaoiBasicAttack2", "sfx_Illaoi_IllaoiBasicAttack3" },
    },
    greet = "vo_Illaoi_Move2DFirst",
    killVo = "vo_Illaoi_Laugh3DGeneral",
    -- Prophet of an Elder God: IL.tentTick raises tentacles by the walls; IL.slam / IL.strike are their slams
    passive = {
        name = "Prophet of an Elder God",
        dv = { MissingHPPercentHeal = 0.05, TentacleDisabledLifetime = 30, SpawnRadius = 1200, SpawnDensity = 1000, PassiveTentacleLength = 925, PassiveTentacleWidth = 200 },
        calc = {
            SpawnCD = function(T, v, c) return T.byLevel(18, 7) end,
            SlamDamage = function(T, v, c) return IL.slamDmg(T) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Tentacle Smash: IL.smash, a slam forward from her (its rank also raises every slam: IL.slamDmg)
    Q = {
        name = "Tentacle Smash", spell = "IllaoiQ",
        kind = "line",
        cd = { 11, 10, 9, 8, 7, 6, 6 }, cost = { 40, 45, 50, 55, 60, 65 }, cast = 0.75, anim = "illaoi_spell1", range = 800, width = 105,   -- IllaoiQ targeter lineWidth
        vfx = { tell = "Illaoi_Q_IndicatorBLU", cast = "Illaoi_Q_cas" },
        snd = { hit = false },
        dv = { TentacleDamageAmp = { 0, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35 }, TotalADRatio = 1.1, APRatio = 0.4, TentacleLength = 800, TentacleWidth = 200 },
        calc = {
            TentacleDamageTotal = function(T, v, c) return IL.slamDmg(T) end,
        },
        fire = function(T, ctx) IL.smash(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Harsh Lesson: the next attack (IL.lesson) leaps (IL.leapStart) and calls the tentacles
    W = {
        name = "Harsh Lesson", spell = "IllaoiW",
        kind = "self",
        cd = 4, cost = 30, radius = 350,
        snd = { hit = false },
        dv = { WMinDamage = { 10, 20, 30, 40, 50, 60, 70 }, HealthPercentDamage = { 2.5, 3, 3.5, 4, 4.5, 5, 5.5 }, HealthDamageADRatio = 0.035, CooldownDuringR = 2, MonsterDamageCap = 300, BuffDuration = 6, DashSpeedBonus = 600, Effect2Amount = 2 },
        calc = {
            HealthPercentTotal = function(T, v, c) return (v("HealthPercentDamage") + v("HealthDamageADRatio") * T.totalAd()) * (0.01) end,
            DashSpeed = function(T, v, c) return v("DashSpeedBonus") end,
        },
        pct = { HealthPercentTotal = true },
        empower = { seconds = 6, range = IL.W_RANGE, anim = "illaoi_spell2", snd = "sfx_Illaoi_IllaoiWAttack",
            onHit = function(T, ctx, e) IL.lesson(T, ctx, e) end },
        onFire = function(T, ctx)
            local p = IL.p(T)
            T.vfxStop(p.wFx)
            p.wFx = T.vfx("Illaoi_W_glow", { model = true, track = 6 })
            T.vfx("Illaoi_W_Relic", { model = true })
            T.play("sfx_Illaoi_IllaoiW_OnBuffActivate", 0.5)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Test of Spirit: IL.test, a chain that tears out a spirit (IL.hitSpirit, IL.spiritTick)
    E = {
        name = "Test of Spirit", spell = "IllaoiE",
        kind = "line",
        cd = { 16, 16, 15, 14, 13, 12, 11 }, cost = { 35, 40, 45, 50, 55, 60 }, cast = 0.25, anim = "illaoi_spell3_a", range = IL.E_RANGE, width = IL.E_WIDTH,
        vfx = { cast = "Illaoi_E_CastRelic" },
        snd = { hit = false },
        dv = { BaseDamageTransferPercent = { 0.2, 0.25, 0.3, 0.35, 0.4, 0.45, 0.5 }, VesselDuration = 4, SpiritDuration = 7, SlowDuration = 1.5, SlowAmount = 0.8, EchoTADScalar = 0.0008, GraceBeforeDormantAfterELand = 1.5, Density = 700, SpiritLeashRange = 1500 },
        calc = {
            TimeBetweenVesselTentacleSlams = function(T, v, c) return T.breakpoints(4, 0, { { 7, 0, -0.5 }, { 13, 0, -0.5 } }) end,
            EchoPercent = function(T, v, c) return v("BaseDamageTransferPercent") + v("EchoTADScalar") * T.totalAd() end,
        },
        pct = { EchoPercent = true },
        fire = function(T, ctx) IL.test(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Leap of Faith: IL.leap (around herself)
    R = {
        name = "Leap of Faith", spell = "IllaoiR",
        kind = "self",
        cd = { 120, 120, 95, 70, 70, 70, 70 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.5, anim = "illaoi_spell4", radius = 500,
        snd = { hit = false },
        dv = { BaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, BuffRadius = 500, Duration = 8 },
        calc = {
            DamageCalc = function(T, v, c) return v("BaseDamage") + 0.5 * T.bonusAd() end,
        },
        fire = function(T, ctx) IL.leap(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { tents = {}, slammed = {}, spawnCd = 0, rLeft = 0 } end,
        onCast = function(T, ctx)
            if ctx.key == "W" and IL.p(T).rLeft > 0 then T.state().s.W.cd = T.frames(D.W.dv.CooldownDuringR) end
        end,
        attackAnim = function(T, n, player, t)
            local em = T.state().empower
            if em and em.spec == D.W.empower and t and not t.isGrid then IL.leapStart(T, player, t) end
        end,
        -- hits on the enemy whose spirit is out strike the spirit
        dealing = function(T, e, dmg, kind, isAuto)
            local p = IL.p(T)
            local s = p.spirit
            if p.echo or not s or e.isGrid or GetPtrHash(e) ~= GetPtrHash(s.e) then return end
            IL.hitSpirit(T, T.player(), dmg)
            return 0
        end,
        tick = function(T, player)
            local p = IL.p(T)
            if p.rLeft > 0 then p.rLeft = p.rLeft - 1 end
            IL.leapTick(T, player)
            IL.tentTick(T, player)
            IL.spiritTick(T, player)
        end,
        newRoom = function(T)
            local p = IL.p(T)
            IL.endSpirit(T, false)
            if p.vessel then T.vfxStop(p.vessel.fx) end
            for _, t in ipairs(p.tents) do t.gone = true; for _, id in ipairs(t.fx) do T.vfxStop(id) end end
            local l = T.pets()
            for i = #l, 1, -1 do if l[i].model == "illaoi_tentacle" then table.remove(l, i) end end
            p.tents, p.slammed, p.vessel, p.leap, p.spawnCd = {}, {}, nil, nil, T.frames(1)
        end,
    },
}) D = kit.def
