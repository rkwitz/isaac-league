-- Sion. Numbers from ../reference/league/sion (scripts/champ_info.py sion), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local SI = {}
SI.STASIS, SI.TICK, SI.RAMP, SI.MAX_LIFE = 1.5, 0.264, 0.7, 60   -- wiki: 1.5 s stasis; health lost every 0.264 s,
SI.DECAY = { 2, 21 }                                     -- 2 to 21 a tick by level, growing 70% of that each tick; 60 s at most
SI.ZOMBIE_AS, SI.ZOMBIE_PCT, SI.ZOMBIE_CAP = 1.75, 0.1, 75   -- attack speed 1.75; 10% max health on hit (75 cap off champions)
SI.SURGE, SI.SURGE_MS, SI.SURGE_DECAY = 100, 0.67, 2.376 -- Death Surge: any key, 100 s; 67% decaying over 2.376 s
SI.Q_MIN, SI.Q_MAX, SI.Q_FULL, SI.Q_SLAM = 500, 850, 2, 1   -- wiki: 500 to 850 over a 2 s charge; 1 s for the slam
SI.Q_BACK, SI.Q_ANGLE = 800, 16                          -- the 16 degree cone starts 800 behind him
SI.Q_UP, SI.Q_SLOW = { 0.5, 1 }, 0.5                    -- knock-up 0.5 to 1 s; wiki: a short charge slows 50% (bin SlowAmount 0.8)
SI.W_RADIUS, SI.W_ARM, SI.W_CAP = 525, 3, 400            -- wiki: 525; recast after 3 s; 400 cap off champions
SI.E_RANGE, SI.E_SPEED, SI.E_W, SI.E_FLING, SI.E_STUN = 800, 1800, 80, 1350, 0.75   -- SionEMissile; wiki: flung 1350, stunned 0.75 s
SI.R_LEN, SI.R_TURN, SI.R_ACCEL, SI.R_RECAST = 8, 8.3, 400, 0.4   -- wiki: 8 s, 8.3 degrees/s, +40 every 0.1 s, recast after 0.4 s
SI.R_SLAM, SI.R_PULL, SI.R_CRASH, SI.R_SLOW = 500, 300, 0.5, 3   -- SionR castRadius; SionQMissile castRadius; crash stun; slow 3 s

-- Glory in Death: on a killing blow, 1.5 s of stasis, then back at full health that drains ever faster (dying again
-- at 0 or after 60 s); attack speed 1.75, 100% life steal, attacks take 10% max health; every key is Death Surge
function SI.zombie(T) return T.state().p.z end

function SI.surge(T, player)
    local z = SI.zombie(T)
    if not z or z.stasis > 0 or z.surge > 0 then return end
    z.surge = T.frames(SI.SURGE)
    T.buff("Surge", { ms = SI.SURGE_MS, seconds = SI.SURGE_DECAY, decay = true })
    T.vfx("Sion_Passive_Speed", { model = true, track = SI.SURGE_DECAY })
    T.play("sfx_Sion_SionPassiveSpeed_OnCast", 0.8)
end

function SI.tickZombie(T, player)
    local z = SI.zombie(T)
    if not z then return end
    if z.stasis > 0 then
        z.stasis = z.stasis - 1
        T.H.hp = 1
        T.stopMoving()
        player.Velocity = Vector(0, 0)
        if z.stasis == 0 then
            T.H.hp = T.maxHp()
            z.fx = T.vfx("Sion_Passive_Skin", { model = true, track = SI.MAX_LIFE })
            T.vfx("Sion_Passive_Cas", { model = true })
            T.play("sfx_Sion_SionPassiveZombie_OnBuffActivate", 0.9)
            T.recache()
        end
        return
    end
    if z.surge > 0 then z.surge = z.surge - 1 end
    z.life = z.life - 1
    z.tick = z.tick - 1
    if z.tick <= 0 then
        z.tick = T.frames(SI.TICK)
        local base = SI.DECAY[1] + (SI.DECAY[2] - SI.DECAY[1]) * (T.level() - 1) / 17
        T.H.hp = T.H.hp - base * (1 + SI.RAMP * z.n)
        z.n = z.n + 1
    end
    if T.H.hp <= 0 or z.life <= 0 then
        T.vfxStop(z.fx)
        T.H.hp = 0
        T.state().p.z = nil
        T.vo("vo_Sion_SionPassiveZombie_OnBuffDeactivate", 0.8, true)
        T.recache()
        T.finishDeath(player)
    end
end

-- Decimating Smash: held up to 2 s (he stands, turning to the cursor): released, a 16 degree cone (from 800 behind
-- him) out to 500..850 deals MinDamageTotal..MaxDamageTotal; under 1 s it slows 50% for 0.25 s, from 1 s it knocks up
-- 0.5..1 s and stuns BaseStunTime..+1 s
function SI.qRelease(T, player)
    local p, sp = T.state().p, D.Q
    local q = p.q
    if not q then return end
    p.q = nil
    T.vfxStop(q.fx)
    T.endChannel("release")
    T.startCd("Q")
    local held = q.f / T.FPS
    local f = math.min(1, held / SI.Q_FULL)
    local dir = T.mouse() - player.Position
    dir = dir:Length() > 0.5 and dir:Normalized() or q.dir
    local len = SI.Q_MIN + (SI.Q_MAX - SI.Q_MIN) * f
    local slam = held >= SI.Q_SLAM
    local s = held >= SI.Q_SLAM and (held - SI.Q_SLAM) / (SI.Q_FULL - SI.Q_SLAM) or 0
    s = math.min(1, s)
    local dmg = T.calc(sp, "MinDamageTotal", q.rank) + (T.calc(sp, "MaxDamageTotal", q.rank) - T.calc(sp, "MinDamageTotal", q.rank)) * f
    T.playAction(slam and "sion_spell1_hit2" or "sion_spell1_hit1", 1, dir, false)
    T.vfx(slam and "Sion_Q_Hit2" or "Sion_Q_Hit1", { pos = player.Position + dir * T.lu(len / 2), dir = dir })
    T.play(slam and "sfx_Sion_SionQSoundAfterHalfHit_OnBuffCast" or "sfx_Sion_SionQSoundBeforeHalfHit_OnBuffCast", 0.9)
    T.vo(slam and "vo_Sion_SionQSoundAfterHalf_OnBuffCast" or "vo_Sion_SionQSoundBeforeHalf_OnBuffCast", 0.5)
    local ctx = { key = "Q", sp = sp, rank = q.rank, player = player, dir = dir, hits = {} }
    local halfW = T.lu(math.tan(math.rad(SI.Q_ANGLE / 2)) * (SI.Q_BACK + len))
    for _, e in ipairs(T.inLine(player.Position, dir, T.lu(len), halfW)) do
        if not e.isGrid and T.validTarget(e) then
            T.hit(ctx, e, dmg / T.calc(sp, "MinDamageTotal", q.rank))
            T.vfx(slam and "Sion_Q2_tar" or "Sion_Q1_tar", { follow = e, height = T.midHeight(e) })
            if slam then
                T.knockUp(e, SI.Q_UP[1] + (SI.Q_UP[2] - SI.Q_UP[1]) * s)
                T.stun(e, sp.dv.BaseStunTime + s)
                T.play("sfx_Sion_SionSlowStun_buffactivate", 0.6)
            else
                T.slow(e, SI.Q_SLOW, 0.25)
            end
        end
    end
end

-- Soul Furnace: TotalShield for 6 s; from 3 s on, recast (or at 6 s) bursts it if it still holds: TotalDamage plus
-- 14% max health (400 cap off champions) within 525
function SI.burst(T, player)
    local p, sp = T.state().p, D.W
    local w = p.w
    if not w then return end
    p.w = nil
    T.state().s.W.recast = nil
    T.vfxStop(w.fx)
    T.startCd("W")
    if w.sh.amount <= 0 then return end   -- broken: nothing to burst
    w.sh.left = math.min(w.sh.left, 1)    -- the shield goes into the blast
    T.vfx("Sion_W_Nova", { model = true })
    T.play("sfx_Sion_SionWShieldStacks_OnBuffDeactivate", 0.9)
    T.vo("vo_Sion_SionWSoundExplosion_OnBuffCast", 0.5)
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(SI.W_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(sp, "TotalDamage", w.rank), "magic")
            T.maxHpDamage(player, e, sp.dv.MaxHPDamageRatio / 100, "magic", (not T.isChampion(e)) and SI.W_CAP or nil)
            T.vfx("Sion_W_Nova_Tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Sion_SionWSoundHit_OnBuffCast", 0.5)
        end
    end
end

-- Roar of the Slayer: the shockwave's effects on an enemy; a non-champion struck by it is flung 1350 on, stunned
-- 0.75 s, and the enemies it flies through take the same
function SI.roar(T, ctx, e)
    local sp, player = D.E, ctx.player
    ctx.hits = ctx.hits or {}
    T.hit(ctx, e)
    if not T.validTarget(e) then return end
    T.slow(e, T.val(sp.dv.SlowAmount, ctx.rank) / 100, sp.dv.SlowDuration)
    T.vfx("Sion_E_Tar", { follow = e, height = T.midHeight(e) })
end

-- Unstoppable Onslaught: an 8 s charge from his speed up 400 a second to 950, turning 8.3 degrees a second toward
-- the cursor, through what it meets (MinDamageTotal and aside, each once a second) until a champion enemy, a wall,
-- a recast (after 0.4 s) or the end: the slam (500) deals MinDamageTotal..MaxDamageTotal by how close to top speed
-- he got, slows SlowAmount% for 3 s, and within 300 stuns MinStunDuration..MaxStunDuration
function SI.rF(T, r)
    local top = 950
    return math.min(1, (r.speed - r.speed0) / math.max(1, top - r.speed0))
end

function SI.slam(T, player, crashed)
    local p, sp = T.state().p, D.R
    local r = p.r
    if not r then return end
    p.r = nil
    local ds = T.state().dash
    if ds then ds.left = 0 end
    T.vfxStop(r.fx)
    T.startCd("R")
    local f = SI.rF(T, r)
    local dmg = T.calc(sp, "MinDamageTotal", r.rank) + (T.calc(sp, "MaxDamageTotal", r.rank) - T.calc(sp, "MinDamageTotal", r.rank)) * f
    T.playAction("sion_spell4_hit", 1, r.dir, false)
    T.vfx("Sion_R_Explosion", { pos = player.Position })
    T.play("sfx_Sion_SionR_OnBuffDeactivate", 1)
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(SI.R_SLAM))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, dmg, "physical")
            T.slow(e, T.val(sp.dv.SlowAmount, r.rank) / 100, SI.R_SLOW)
            T.vfx("Sion_R_Tar", { follow = e, height = T.midHeight(e) })
            if e.Position:Distance(player.Position) <= T.lu(SI.R_PULL) + e.Size then
                T.pull(e, player.Position, SI.R_PULL)
                T.knockUp(e, 0.5)
                T.stun(e, sp.dv.MinStunDuration + (sp.dv.MaxStunDuration - sp.dv.MinStunDuration) * f)
            end
        end
    end
    if crashed then T.channel({ key = "R", seconds = SI.R_CRASH, anim = "sion_stunned", lock = true }) end
end

function SI.tickR(T, player)
    local p, sp = T.state().p, D.R
    local r = p.r
    if not r then return end
    r.t = r.t + 1
    local down = Input.IsButtonPressed(T.KEYS.R, player.ControllerIndex)
    if down and not r.wasDown and r.t >= T.frames(SI.R_RECAST) then SI.slam(T, player); return end
    r.wasDown = down
    if r.t >= T.frames(SI.R_LEN) then SI.slam(T, player); return end
    local want = T.mouse() - player.Position
    if want:Length() > 1 then
        local a, b = math.atan(r.dir.Y, r.dir.X), math.atan(want.Y, want.X)
        local d = (b - a + math.pi) % (2 * math.pi) - math.pi
        local step = math.rad(SI.R_TURN) / T.FPS
        a = a + math.max(-step, math.min(step, d))
        r.dir = Vector(math.cos(a), math.sin(a))
    end
    r.speed = math.min(sp.dv.MoveSpeedCap, r.speed + SI.R_ACCEL / T.FPS)
    local ds = T.state().dash
    if not ds then SI.slam(T, player); return end
    ds.dir, ds.speed, ds.left = r.dir, T.perFrame(r.speed), 1e6
    local ahead = player.Position + r.dir * (player.Size + T.perFrame(r.speed) + 4)
    if Game():GetRoom():GetGridCollisionAtPos(ahead) ~= GridCollisionClass.COLLISION_NONE then SI.slam(T, player, true); return end
    for _, e in ipairs(T.enemiesNear(player.Position, player.Size + 40)) do
        if not e.isGrid and T.validTarget(e) and e.Position:Distance(player.Position) <= player.Size + e.Size then
            if T.isChampion(e) then SI.slam(T, player); return end
            local h = GetPtrHash(e)
            if (r.hit[h] or 0) <= T.frame() then
                r.hit[h] = T.frame() + T.frames(1)
                T.damage(player, e, T.calc(sp, "MinDamageTotal", r.rank), "physical")
                T.knockback(e, player.Position, 150)
                T.play("sfx_Sion_SionR_SionRSoundExplosionHitMinion_OnBuffCast", 0.5)
            end
        end
    end
    if T.frame() % 12 == 0 then T.play(T.frame() % 24 == 0 and "sfx_Sion_SionR_bigfoot" or "sfx_Sion_SionR_smallfoot", 0.5) end
end

-- while reanimated every key is Death Surge
function SI.notZombie(T, ctx)
    if T.state().p.z then SI.surge(T, ctx.player); return false end
    return true
end

local kit = T.define("sion", {
    base = { hp = 655, hpLvl = 95, regen = 9, regenLvl = 0.8, ad = 68, adLvl = 4, armor = 36, armorLvl = 4.2, mr = 32, mrLvl = 2.05, ms = 345, range = 175, as = 0.679, asLvl = 0.013, windupOffset = -0.0509 },
    mana = { 400, 52, 1.6, 0.12 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "sion_idle1", run = "sion_run_fast", death = "sion_death", runSpeed = 310.2,   -- the run clip's own speed (feet) x skin scale
        len = {
            sion_attack1 = 1.87, sion_attack2 = 1.87, sion_attack2_tower = 1.87, sion_attack3 = 1.87,
            sion_attack_tower = 1.87, sion_channel_in = 1.37, sion_channel_loop = 1.03, sion_crit = 1.87,
            sion_dance_in = 2.03, sion_dance_loop = 2.03, sion_dance_spin = 1.63, sion_death = 5.03,
            sion_idle1 = 1.87, sion_idle2 = 7.63, sion_idle_in = 2.4, sion_joke = 10.13,
            sion_knockedup = 0.87, sion_knockedup_in = 0.53, sion_laugh = 3.43, sion_passive_attack1 = 1.83,
            sion_passive_attack2 = 1.87, sion_passive_dash = 0.83, sion_passive_death = 2.03, sion_passive_idle1 = 1.7,
            sion_passive_run = 0.83, sion_passive_run_in = 0.83, sion_recall = 8.7, sion_run = 0.93,
            sion_run_fast = 1.2, sion_run_haste = 2.03, sion_run_slow = 1.2, sion_spell1_chrg = 2.03,
            sion_spell1_hit1 = 0.5, sion_spell1_hit2 = 0.37, sion_spell2_b = 0.47, sion_spell3 = 0.7,
            sion_spell4_hit = 0.53, sion_spell4_run = 2.03, sion_spell4_runin = 2.03, sion_spell4_stop = 1.7,
            sion_stunned = 1.87, sion_taunt = 6.53,
        },
        impact = { sion_attack1 = 10, sion_attack2 = 11, sion_attack3 = 10, sion_crit = 11 },   -- castFrame
    },
    attack = {
        anims = { "sion_attack1", "sion_attack2", "sion_attack3" }, crit = "sion_crit",
        snd = { "sfx_Sion_SionBasicAttack", "sfx_Sion_SionBasicAttack2", "sfx_Sion_SionBasicAttack3" },
        hit = "Sion_BA_Tar1", critHit = "Sion_BA_Tar_Crit",
    },
    greet = "vo_Sion_Move2DFirst",
    killVo = "vo_Sion_Laugh3DGeneral",
    -- Glory in Death (see SI.tickZombie)
    passive = {
        name = "Glory in Death",
        dv = { Lifesteal = 1, PercentMaxHP = 0.1, NonChampCap = 75, StructureMod = 0.4 },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Decimating Smash: hold Q to charge, release to swing (see SI.qRelease)
    Q = {
        name = "Decimating Smash", spell = "SionQ",
        kind = "self", cdAfter = true,
        cd = { 11, 10, 9, 8, 7, 6, 6 }, cost = 45, cast = 0, range = SI.Q_MAX,
        vfx = { cast = "Sion_Q_Cas" },
        dv = { ADRatioMin = { 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9 }, ADRatioMax = { 0.9, 1.2, 1.5, 1.8, 2.1, 2.4, 2.7 }, LowDamage = { 15, 30, 45, 60, 75, 90, 105 }, HighDamage = { 25, 90, 155, 220, 285, 350, 415 }, MinionRatio = 60, MonsterRatio = 165, BaseStunTime = 1.25, SlowAmount = -0.8, Effect5Amount = 2.5, Effect7Amount = 7.5, Effect8Amount = 60, Effect9Amount = 150, Effect10Amount = -0.8 },
        calc = {
            MinDamageTotal = function(T, v, c) return v("LowDamage") + v("ADRatioMin") * T.totalAd() end,
            MaxDamageTotal = function(T, v, c) return v("HighDamage") + v("ADRatioMax") * T.totalAd() end,
        },
        dmg = { calc = "MinDamageTotal", type = "physical" },
        snd = { cast = "sfx_Sion_SionQ_OnBuffActivate", mis = false, hit = false },
        vo = "vo_Sion_SionQ_cast3D",
        canCast = function(T, ctx) return SI.notZombie(T, ctx) and not T.state().p.r end,
        fire = function(T, ctx)
            local p = T.state().p
            p.q = { rank = ctx.rank, f = 0, dir = ctx.dir, fx = T.vfx("Sion_Q_Indicator", { follow = ctx.player, dir = ctx.dir, track = SI.Q_FULL + 0.5 }) }
            T.channel({ key = "Q", seconds = SI.Q_FULL + 1, anim = "sion_spell1_chrg", face = ctx.dir })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Soul Furnace: passive: HPPerKill max health a kill, HPPerChampKill for a champion enemy; active: see SI.burst
    W = {
        name = "Soul Furnace", spell = "SionW",
        kind = "self", cdAfter = true,
        cd = { 15, 15, 14, 13, 12, 11, 11 }, cost = { 65, 70, 75, 80, 85, 90 }, cast = 0, anim = "sion_spell2_b", range = SI.W_RADIUS,
        vfx = { cast = "Sion_W_Cas" },
        dv = { ShieldPercentHealthTooltip = { 0.06, 0.08, 0.1, 0.12, 0.14, 0.16, 0.18 }, DamagePercentHealthTooltip = { 0.09, 0.1, 0.11, 0.12, 0.13, 0.14, 0.15 }, HPPerChampKill = 15, HPPerKill = 4, HPPerLargeKill = 15, ShieldAPRatio = 0.4, DamageAPRatio = 0.4, BaseShield = { 60, 60, 75, 90, 105, 120, 120 }, BaseDamage = { 15, 40, 65, 90, 115, 140, 165 }, MaxHPDamageRatio = 14, DetonateRecastCooldown = 3, ShieldDuration = 6, Effect1Amount = { 60, 60, 75, 90, 105, 120, 120 }, Effect2Amount = { 15, 40, 65, 90, 115, 140, 165 }, Effect3Amount = { 8, 8, 10, 12, 14, 16, 16 }, Effect4Amount = 14, Effect5Amount = 4, Effect6Amount = 15, Effect7Amount = 3, Effect8Amount = 15, Effect9Amount = 6 },
        calc = {
            TotalShield = function(T, v, c) return v("BaseShield") + v("ShieldAPRatio") * T.ap() + v("ShieldPercentHealthTooltip") * T.maxHp() end,
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("DamageAPRatio") * T.ap() end,
        },
        snd = { cast = "sfx_Sion_SionWShieldStacks_OnBuffActivate", mis = false, hit = false },
        canCast = function(T, ctx) return SI.notZombie(T, ctx) end,
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            local sh = T.shield(T.calc(sp, "TotalShield", ctx.rank), sp.dv.ShieldDuration)
            p.w = { rank = ctx.rank, sh = sh, left = T.frames(sp.dv.ShieldDuration), arm = T.frames(SI.W_ARM),
                    fx = T.vfx("Sion_W_Shield", { model = true, track = sp.dv.ShieldDuration }) }
            T.vo("vo_Sion_SionWSoundShield_OnBuffCast", 0.5)
            T.state().s.W.recast = { left = T.frames(sp.dv.ShieldDuration), text = "W", onExpire = function(T) end }
        end,
        recast = function(T, rc, player, aim)
            local w = T.state().p.w
            if not w or w.arm > 0 then return false end
            SI.burst(T, player)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Roar of the Slayer: a shockwave (800, 1800) stopping at the first enemy: TotalDamage, slowed SlowAmount% for
    -- 2.5 s (the armor shred has no Isaac counterpart). A non-champion it hits is flung 1350 on, stunned 0.75 s,
    -- passing the same to every enemy it flies through
    E = {
        name = "Roar of the Slayer", spell = "SionE",
        kind = "line",
        cd = { 13, 12, 11, 10, 9, 8, 8 }, cost = { 35, 40, 45, 50, 55, 60 }, cast = 0.25, anim = "sion_spell3", range = SI.E_RANGE, width = SI.E_W,
        vfx = { cast = "Sion_E_Cas" },
        dv = { BaseDamage = { 30, 65, 100, 135, 170, 205, 240 }, SlowAmount = { 35, 40, 45, 50, 55, 60, 65 }, ArmorShred = 25, SlowDuration = 2.5, ArmorShredDuration = 4, APRatio = 0.55, Effect1Amount = { 65, 65, 100, 135, 170, 205, 205 }, Effect2Amount = { 35, 40, 45, 50, 55, 60, 65 }, Effect3Amount = 5, Effect4Amount = { 35, 40, 45, 50, 55, 60, 65 }, Effect5Amount = 25, Effect6Amount = 30, Effect7Amount = 4, Effect8Amount = 2.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Sion_SionE_OnCast", mis = false, hit = "sfx_Sion_SionEArmorShred_OnBuffCast" },
        vo = "vo_Sion_SionE_cast3D",
        canCast = function(T, ctx) return SI.notZombie(T, ctx) end,
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            T.play("sfx_Sion_SionEMissile_OnMissileCast", 0.8)
            T.launch(ctx, { range = SI.E_RANGE, speed = SI.E_SPEED, width = SI.E_W, vfx = "Sion_E_Mis", height = 60, onArrive = function(T, c, e)
                if e.isGrid then return end
                SI.roar(T, c, e)
                if T.isChampion(e) or not T.validTarget(e) then return end
                T.stun(e, SI.E_STUN)
                T.vfx("Sion_E_Minion", { follow = e, height = T.midHeight(e), track = 0.5 })
                T.play("sfx_Sion_SionEMinion_OnBuffActivate", 0.7)
                for _, x in ipairs(T.inLine(e.Position, c.dir, T.lu(SI.E_FLING), e.Size + T.lu(SI.E_W))) do
                    if not x.isGrid and x ~= e then SI.roar(T, c, x); T.play("sfx_Sion_SionESoundMinionColide_OnBuffCast", 0.5) end
                end
                T.knockback(e, e.Position - c.dir * 10, SI.E_FLING)
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Unstoppable Onslaught: see SI.tickR / SI.slam
    R = {
        name = "Unstoppable Onslaught", spell = "SionR",
        kind = "self", cdAfter = true,
        cd = { 10, 140, 100, 60, 10, 10, 10 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0, anim = "sion_spell4_runin", range = SI.R_SLAM,
        vfx = { cast = "Sion_R_Cas" },
        dv = { MinDamage = { 0, 150, 300, 450, 600, 750, 900 }, MaxDamage = { 0, 450, 900, 1350, 1800, 2250, 2700 }, SlowAmount = { 35, 40, 45, 50, 55, 60, 65 }, MinionDamagePercent = 500, MinStunDuration = 0.75, MaxStunDuration = 1.75, MoveSpeedCap = 950 },
        calc = {
            MinDamageTotal = function(T, v, c) return v("MinDamage") + 0.4 * T.bonusAd() end,
            MaxDamageTotal = function(T, v, c) return v("MaxDamage") + 1.2 * T.bonusAd() end,
        },
        snd = { cast = "sfx_Sion_SionR_OnBuffCast", mis = false, hit = false },
        vo = "vo_Sion_SionR_cast3D",
        canCast = function(T, ctx) return SI.notZombie(T, ctx) end,
        fire = function(T, ctx)
            local p, player = T.state().p, ctx.player
            local ms = T.ms()
            p.r = { rank = ctx.rank, t = 0, dir = ctx.dir, speed = ms, speed0 = ms, hit = {}, wasDown = true,
                    fx = T.vfx("Sion_R_Skin", { model = true, track = SI.R_LEN }) }
            T.play("sfx_Sion_SionRSoundGlobal_OnBuffCast", 0.7)
            T.dash(ctx, player.Position + ctx.dir * T.lu(10000), ms, {})
            T.playAction("sion_spell4_run", 1, ctx.dir, false)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "kills" },   -- saved with the run (main.lua S.packKit)
        kept = function(T, p) T.buff("Furnace", { hp = p.kills, seconds = 1e6 }) end,
        reset = function(T, K) K.p = { kills = 0 } end,
        onLethal = function(T, player)
            local p = T.state().p
            if p.z or p.used then return false end   -- once a life
            p.used = true
            if p.w then SI.burst(T, player) end
            if p.r then SI.slam(T, player) end
            p.q = nil
            p.z = { stasis = T.frames(SI.STASIS), life = T.frames(SI.MAX_LIFE), tick = T.frames(SI.TICK), n = 0, surge = 0 }
            T.vfx("Sion_Passive_Smoke", { model = true })
            T.play("sfx_Sion_SionPassiveDelay_OnBuffCast", 1)
            T.vo("vo_Sion_SionPassiveDelay_OnBuffCast", 1, true)
            return true
        end,
        ignoreHit = function(T) local z = T.state().p.z; return z ~= nil and z.stasis > 0 end,
        freeCast = function(T) return T.state().p.z ~= nil end,
        noCast = function(T, key) return T.state().p.q ~= nil and key ~= "W" end,
        noAttack = function(T) local z = T.state().p.z; return (z ~= nil and z.stasis > 0) or T.state().p.q ~= nil end,
        asBonus = function(T)
            if not T.state().p.z then return 0 end
            local b = D.base
            return SI.ZOMBIE_AS / b.as - 1 - b.asLvl * (T.level() - 1) - T.buffSum("as")
        end,
        attackAnim = function(T, n, player, t)
            if T.state().p.z then
                return n % 2 == 0 and "sion_passive_attack1" or "sion_passive_attack2", n % 2 == 0 and "sfx_Sion_SionBasicAttackPassive" or "sfx_Sion_SionBasicAttackPassive2"
            end
        end,
        locomotion = function(T, moving)
            if T.state().p.z then return moving and "sion_passive_run" or "sion_passive_run", D.anims.runSpeed end
        end,
        onAutoHit = function(T, player, t, dealt)
            if not T.state().p.z or t.isGrid or not T.validTarget(t) then return end
            local extra = T.maxHpDamage(player, t, SI.ZOMBIE_PCT, "physical", (not T.isChampion(t)) and SI.ZOMBIE_CAP or nil) or 0
            T.heal(player, (dealt or 0) + extra)
            T.vfx("Sion_Passive_Tar", { follow = t, height = T.midHeight(t) })
        end,
        onKill = function(T, player, npc)
            local p = T.state().p
            if T.rank("W") <= 0 then return end
            p.kills = p.kills + (T.isChampion(npc) and D.W.dv.HPPerChampKill or D.W.dv.HPPerKill)
            T.buff("Furnace", { hp = p.kills, seconds = 1e6 })
        end,
        tick = function(T, player)
            local p = T.state().p
            SI.tickZombie(T, player)
            local q = p.q
            if q then
                q.f = q.f + 1
                T.stopMoving()
                local ch = T.state().channel
                local d = T.mouse() - player.Position
                if ch and d:Length() > 1 then ch.face = d:Normalized() end
                if q.f == T.frames(SI.Q_SLAM) then T.vfx("Sion_Q_Cas3_weapon", { model = true, track = 1 }); T.play("sfx_Sion_SionQ_glint", 0.7) end
                if not Input.IsButtonPressed(T.KEYS.Q, player.ControllerIndex) or q.f >= T.frames(SI.Q_FULL) then SI.qRelease(T, player) end
            end
            local w = p.w
            if w then
                w.left, w.arm = w.left - 1, w.arm - 1
                if w.left <= 0 then SI.burst(T, player) end
            end
            SI.tickR(T, player)
        end,
        newRoom = function(T)
            local p = T.state().p
            if p.r then p.r = nil; T.startCd("R") end
        end,
    },
}) D = kit.def
