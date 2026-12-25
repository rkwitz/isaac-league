-- Ivern. Numbers from ../reference/league/ivern (scripts/champ_info.py ivern), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local IV = {}
IV.Q_RANGE, IV.Q_SPEED, IV.Q_WIDTH = 1150, 1300, 80   -- IvernQ's vine
IV.W_SPEED = 3500                    -- IvernWMissile
IV.W_CHARGES, IV.W_RECHARGE = 3, 20  -- the wiki: Brushmaker holds 3 charges, one back every 20 s
IV.E_RADIUS = 285                    -- IvernE's burst
IV.R_SPEED, IV.R_WIDTH, IV.R_RANGE = 1400, 100, 800   -- IvernRMissile: Daisy's shockwave
IV.DAISY_MS, IV.DAISY_RANGE = 430, 175   -- the wiki: Daisy's move speed and attack range
IV.DAISY_AS = 0.75                   -- her base attack speed (the wiki's 0.975 / 1.088 / 1.2 at +30 / +45 / +60%)
IV.DAISY_LENS = { ivernminion_attack1 = 2.07, ivernminion_attack2 = 2.07, ivernminion_attack3 = 2.2, ivernminion_death = 5,
    ivernminion_despawn = 0.5, ivernminion_idle2 = 2.7, ivernminion_run = 1.33, ivernminion_spawn = 1.37 }

function IV.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- Rootcaller: a vine roots the first enemy hit for RootDuration; the recast dashes him into attack range of it
-- (Daisy, if out, goes for it too)
function IV.vine(T, ctx)
    local player = ctx.player
    T.vo("vo_Ivern_IvernQ_cast3D", 0.4)
    T.play("sfx_Ivern_IvernQ_OnMissileLaunch", 0.6)
    T.launch(ctx, { from = player.Position, dir = ctx.dir, range = IV.Q_RANGE, speed = IV.Q_SPEED, width = IV.Q_WIDTH, height = 60, vfx = "Ivern_Q_Mis",
        onArrive = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            local p = IV.p(T)
            local sec = T.val(D.Q.dv.RootDuration, ctx.rank)
            T.damage(player, e, T.calc(D.Q, "TotalDamage", ctx.rank), "magic", true)
            T.root(e, sec)
            T.vfx("Ivern_Q_Tar", { follow = e, height = T.midHeight(e) })
            T.vfx("Ivern_Q_Tar_roots", { follow = e, track = sec })
            T.play("sfx_Ivern_IvernQ_OnHitLocation", 0.6)
            p.rooted = e
            T.state().s.Q.recast = { left = T.frames(sec), text = "Q", onExpire = function(T) IV.p(T).rooted = nil end }
            local d = p.daisy
            if d and not d.gone and not d.dying then T.petOrder(d, e, nil) end
        end })
end
function IV.jump(T, player)
    local p = IV.p(T)
    local e = p.rooted
    T.state().s.Q.recast, p.rooted = nil, nil
    if not alive(e) then return true end
    local d = e.Position - player.Position
    local stop = T.lu(D.base.range) * 0.5   -- he stops in attack range
    if d:Length() <= stop then return true end
    local to = e.Position - d:Normalized() * stop
    local ctx = { key = "Q", sp = D.Q, rank = T.rank("Q"), player = player, dir = d:Normalized() }
    T.playAction("ivern_spell1_dash_loop", 1, ctx.dir, false)
    T.vo("vo_Ivern_IvernQAllyJump_OnBuffCast", 0.4)
    T.play("sfx_Ivern_IvernQ_Speedup_cast", 0.6)
    T.dash(ctx, to, D.Q.dv.DashSpeed, { onEnd = function(T) T.playAction("ivern_spell1_dash_hit", 1, ctx.dir, true) end })
    return true
end

-- Brushmaker: a patch of brush (BrushRadius) grows where the seed lands, for MaxBrushDuration. In it (and
-- BuffDuration after) his attacks deal TotalDamage more, and enemies outside it lose him (Isaac's confusion)
function IV.brush(T, ctx)
    local p, player = IV.p(T), ctx.player
    local to = T.room():GetClampedPosition(ctx.point or (player.Position + ctx.dir * T.lu(D.W.range)), 10)
    T.vo("vo_Ivern_IvernW_cast3D", 0.4)
    local sec = math.max(1, math.floor(to:Distance(player.Position) / (T.lu(IV.W_SPEED) / T.FPS)))
    p.seeds[#p.seeds + 1] = { from = player.Position, to = to, t = 0, n = sec, fx = T.vfx("Ivern_W_Missile", { pos = player.Position, track = 2 }) }
end
function IV.brushTick(T, player)
    local p = IV.p(T)
    for i = #p.seeds, 1, -1 do
        local s = p.seeds[i]
        s.t = s.t + 1
        T.moveVfx(s.fx, s.from + (s.to - s.from) * (s.t / s.n))
        if s.t >= s.n then
            table.remove(p.seeds, i)
            T.vfxStop(s.fx)
            local sec = D.W.dv.MaxBrushDuration
            p.brushes[#p.brushes + 1] = { pos = s.to, left = T.frames(sec), fx = T.vfx("Ivern_W_Brush", { pos = s.to, track = sec }) }
            T.vfx("Ivern_W_cas_tar", { pos = s.to })
            T.play("sfx_Ivern_IvernW_hit", 0.6)
        end
    end
    local inside = false
    for i = #p.brushes, 1, -1 do
        local b = p.brushes[i]
        b.left = b.left - 1
        if b.left <= 0 then T.vfxStop(b.fx); table.remove(p.brushes, i)
        elseif player.Position:Distance(b.pos) <= T.lu(D.W.dv.BrushRadius) then inside = b end
    end
    if inside then
        if p.inBrush <= 0 then
            T.play("sfx_Ivern_IvernWPassive_OnBuffActivate", 0.4)
            T.vfxStop(p.wFx)
            p.wFx = T.vfx("Ivern_W_LH", { model = true, track = 1e6 })
        end
        p.inBrush = T.frames(D.W.dv.BuffDuration)
        p.hide = (p.hide or 0) - 1
        if p.hide <= 0 then   -- in the brush, enemies outside it can't see him
            p.hide = 10
            for _, e in ipairs(T.enemiesNear(player.Position, 4000)) do
                if not e.isGrid and e.Position:Distance(inside.pos) > T.lu(D.W.dv.BrushRadius) then e:AddConfusion(EntityRef(player), 15, false) end
            end
        end
    elseif p.inBrush > 0 then
        p.inBrush = p.inBrush - 1
        if p.inBrush == 0 then T.vfxStop(p.wFx); p.wFx = nil end
    end
end

-- Triggerseed: a shield (TotalShield, 2 s) on himself, or Daisy's seed if the cursor is on her; then it bursts
-- for TotalDamage and a slow around its holder. If the burst hits nothing, he is shielded again.
function IV.seed(T, ctx)
    local p, player = IV.p(T), ctx.player
    local d = p.daisy
    local aim = ctx.aim or player.Position
    local onDaisy = d and not d.gone and not d.dying and aim:Distance(d.pos) <= T.lu(150)
    local sec = D.E.dv.ShieldDuration
    T.vo(onDaisy and "vo_Ivern_IvernE_OnCast_Switch_Ally" or "vo_Ivern_IvernE_OnCast_Switch_Self", 0.4)
    if not onDaisy then
        T.shield(T.calc(D.E, "TotalShield", ctx.rank), sec)
    end
    local fx = onDaisy and T.petVfx(d, "Ivern_E_DamageShield", sec) or T.vfx("Ivern_E_DamageShield", { model = true, track = sec })
    p.seed = { left = T.frames(sec), daisy = onDaisy and d or nil, rank = ctx.rank, fx = fx, again = true,
        ring = onDaisy and T.petVfx(d, "Ivern_E_Indicator_Green", sec) or T.vfx("Ivern_E_Indicator_Green", { model = true, track = sec }) }   -- where it bursts
end
function IV.seedTick(T, player)
    local p = IV.p(T)
    local s = p.seed
    if not s then return end
    s.left = s.left - 1
    if s.left > 0 then return end
    p.seed = nil
    T.vfxStop(s.fx); T.vfxStop(s.ring)
    local at = s.daisy and s.daisy.pos or player.Position
    T.vfx("Ivern_E_damageShield_nova", { pos = at })
    T.play("sfx_Ivern_IvernE_OnBuffDeactivate", 0.7)
    local hit = false
    for _, e in ipairs(T.enemiesNear(at, T.lu(IV.E_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(D.E, "TotalDamage", s.rank), "magic", true)
            T.slow(e, T.val(D.E.dv.SlowAmount, s.rank), D.E.dv.SlowDuration)
            T.vfx("Ivern_E_Slow_hit_tar", { follow = e, height = T.midHeight(e) })
            hit = true
        end
    end
    if hit then T.play("sfx_Ivern_IvernE_hit", 0.6)
    elseif not s.daisy then
        T.shield(T.calc(D.E, "TotalShield", s.rank), D.E.dv.ShieldDuration)
        T.vfx("Ivern_E_Shield_Refreshed", { model = true, track = D.E.dv.ShieldDuration })
    end
end

-- Daisy!: she lands by the cursor for DaisyDuration and fights (TotalDaisyAD, attack speed by rank); her 3rd
-- attack in a row on one enemy sends a shockwave (800 x 100) for TotalShockwaveDamage and a 1 s knock-up,
-- once every ShockwaveCD. The recast sends her at the enemy by the cursor (or to the spot)
function IV.daisy(T, ctx)
    local p, player = IV.p(T), ctx.player
    local r = ctx.rank
    if p.daisy and not p.daisy.gone and not p.daisy.dying then T.petEnd(p.daisy) end
    local at = T.room():GetClampedPosition(ctx.point or player.Position, 20)
    local sec = D.R.dv.DaisyDuration
    T.vo("vo_Ivern_IvernR_cast3D", 0.6)
    T.vfx("IvernMinion_R_Spawn", { pos = at })
    T.vfx("IvernMinion_Spawn_GroundSlam", { pos = at })
    T.play("sfx_Ivern_IvernR_DaisySpawn_cast", 0.8)
    local d
    d = T.pet({ model = "ivern_daisy", pos = at, seconds = sec, ms = IV.DAISY_MS * (1 + D.R.dv.MSOnSpawn / 100), range = IV.DAISY_RANGE,
        impact = 18 / 30, runSpeed = 434, leash = 900,
        anims = { spawn = "ivernminion_spawn", idle = "ivernminion_idle2", run = "ivernminion_run",
                  attacks = { "ivernminion_attack1", "ivernminion_attack2", "ivernminion_attack3" }, death = "ivernminion_despawn" },
        lens = IV.DAISY_LENS,
        as = function(T, pet) return IV.DAISY_AS * (1 + T.val(D.R.dv.DaisyAS, r) / 100) end,
        snd = function(T, pet) return "sfx_Ivern_IvernR_Daisy_attack_into" end,
        onHit = function(T, pet, e) IV.daisyHit(T, player, pet, e) end,
        onEnd = function(T, pet)
            T.vfx("IvernMinion_Z_Blue_Death_GroundPoof", { pos = pet.pos })
            T.play("sfx_Ivern_IvernR_Daisy_Vox_Bye", 0.6)
            local q = IV.p(T)
            if q.daisy == pet then q.daisy = nil; T.state().s.R.recast = nil end
        end })
    d.rank, d.haste = r, T.frames(D.R.dv.SpawnBuffDuration)
    T.petVfx(d, "Ivern_R_Daisy_Overlay", sec)
    p.daisy = d
    T.state().s.R.recast = { left = T.frames(sec), text = "R" }
end
function IV.daisyHit(T, player, pet, e)
    local p = IV.p(T)
    T.damage(player, e, T.calc(D.R, "TotalDaisyAD", pet.rank), "physical", true)
    T.vfx("IvernMinion_BA", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Ivern_IvernR_Daisy_hit", 0.5)
    local h = GetPtrHash(e)
    if pet.last ~= h then pet.last, pet.stacks = h, 0 end
    if (pet.slamCd or 0) > 0 then return end
    pet.stacks = pet.stacks + 1
    T.vfxStop(pet.stackFx)
    if pet.stacks < 3 then
        pet.stackFx = T.vfx("Ivern_R_stack_" .. pet.stacks, { follow = e, height = T.midHeight(e), track = 3 })
        if pet.stacks == 2 then T.play("sfx_Ivern_IvernR_Daisy_slam_ready", 0.5) end
        return
    end
    pet.stacks, pet.slamCd = 0, T.frames(D.R.dv.ShockwaveCD)
    local d = e.Position - pet.pos
    local dir = d:Length() > 1 and d:Normalized() or Vector(1, 0)
    T.vfx("IvernMinion_FistSlam", { pos = pet.pos, dir = dir })
    T.play("sfx_Ivern_IvernR_Daisy_slam_into", 0.7)
    T.vo("vo_Ivern_IvernRMinionHit_OnBuffCast", 0.4)
    local ctx = { key = "R", sp = D.R, rank = pet.rank, player = player, dir = dir, hits = {} }
    T.launch(ctx, { from = pet.pos, dir = dir, range = IV.R_RANGE, speed = IV.R_SPEED, width = IV.R_WIDTH, pierce = true, height = 10,
        vfx = "Ivern_R_Small_mis",
        spec = { onHit = function(T, c, t)
            if t.isGrid or not T.validTarget(t) then return end
            T.damage(player, t, T.calc(D.R, "TotalShockwaveDamage", pet.rank), "magic", true)
            T.knockUp(t, D.R.dv.ShockwaveCCDuration)
            T.vfx("Ivern_R_Tar_Impact", { follow = t, height = T.midHeight(t) })
            T.play("sfx_Ivern_IvernR_Daisy_slam_hit", 0.6)
        end } })
end
function IV.daisyTick(T, player)
    local d = IV.p(T).daisy
    if not d or d.gone or d.dying then return end
    if (d.slamCd or 0) > 0 then d.slamCd = d.slamCd - 1 end
    if d.haste > 0 then
        d.haste = d.haste - 1
        if d.haste == 0 then d.o.ms = IV.DAISY_MS end
    end
end
function IV.order(T, player, aim)
    local d = IV.p(T).daisy
    if not d or d.gone or d.dying then return false end
    local best, bd = nil, T.lu(150)
    for _, e in ipairs(T.enemiesNear(aim, T.lu(150))) do
        local dd = e.Position:Distance(aim)
        if not e.isGrid and T.validTarget(e) and dd < bd then best, bd = e, dd end
    end
    if not best and aim:Distance(player.Position) <= T.lu(150) then T.petOrder(d, nil, nil)   -- on himself: follow him
    else T.petOrder(d, best, not best and aim or nil) end
    T.vfx("Ivern_R_Recast_Tar_Impact", { pos = best and best.Position or aim })
    T.play("sfx_Ivern_IvernR_Daisy_Vox_Rage", 0.4)
    return true
end

local kit = T.define("ivern", {
    base = { hp = 630, hpLvl = 99, regen = 7, regenLvl = 0.85, ad = 50, adLvl = 3, armor = 27, armorLvl = 4.7, mr = 30, mrLvl = 1.3, ms = 330, range = 475, as = 0.644, asLvl = 0.034, windupOffset = -0.1 },
    mana = { 450, 60, 1.2, 0.15 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "ivern_idle1", run = "ivern_run_fast", death = "ivern_death", runSpeed = 351.7,   -- the run clip's own speed (feet) x skin scale
        spawn = "ivern_respawn",   -- played in the recall arrival beam
        len = {
            ivern_attack01 = 3.33, ivern_attack02 = 3.33, ivern_attack03 = 3.33, ivern_channel = 1.03,
            ivern_channel_windup = 1.33, ivern_dance = 1.27, ivern_dance_loop = 11.9, ivern_death = 4.97,
            ivern_idle1 = 9.37, ivern_idle1_a = 4.03, ivern_idle2 = 10, ivern_idle_torun = 0.57,
            ivern_idlein = 1.33, ivern_joke = 12.23, ivern_laugh = 3.97, ivern_passive_channel = 2.57,
            ivern_passive_channel2 = 2.57, ivern_passive_channel2_toidle = 1.83, ivern_passive_channel_toidle = 1.83, ivern_passive_harvest = 0.57,
            ivern_passive_harvest_toidle = 1.23, ivern_ranged_attack01 = 3.6, ivern_ranged_attack02 = 3.6, ivern_recall = 9.03,
            ivern_respawn = 1.97, ivern_run_base = 1.7, ivern_run_fast = 1.77, ivern_run_haste = 1.57,
            ivern_run_slow = 1.7, ivern_spell1 = 0.37, ivern_spell1_dash_hit = 2, ivern_spell1_dash_hit_torun = 0.9,
            ivern_spell1_dash_in = 0.23, ivern_spell1_dash_loop = 0.33, ivern_spell1_dash_toidle = 1.23, ivern_spell1_toidle = 1.67,
            ivern_spell1_torun = 1.07, ivern_spell2 = 0.37, ivern_spell2_toidle = 1.8, ivern_spell2_torun = 1.07,
            ivern_spell3_idle_bk_lft = 1.5, ivern_spell3_idle_bk_rgt = 1.5, ivern_spell3_idle_fwd = 1.5, ivern_spell3_idle_lft = 1.5,
            ivern_spell3_idle_rgt = 1.5, ivern_spell3_idle_self = 1.5, ivern_spell3_run_bk_lft = 1.23, ivern_spell3_run_bk_rgt = 1.23,
            ivern_spell3_run_fwd = 1.23, ivern_spell3_run_lft = 1.23, ivern_spell3_run_rgt = 1.23, ivern_spell3_run_self = 1.23,
            ivern_spell4 = 2.57, ivern_taunt = 8.27,
        },
        impact = { ivern_ranged_attack01 = 7.75, ivern_ranged_attack02 = 7.75 },   -- castFrame (IvernBasicAttackRanged)
    },
    attack = {
        anims = { "ivern_ranged_attack01", "ivern_ranged_attack02" },
        snd = { "sfx_Ivern_IvernBasicAttackRanged", "sfx_Ivern_IvernBasicAttackRanged" },
        missile = { vfx = "Ivern_BA_Mis", speed = 2000 },
        hit = "Ivern_BA_Tar",
    },
    greet = "vo_Ivern_Move2DFirst",
    killVo = "vo_Ivern_Kill3DGeneral",
    -- Friend of the Forest: League's groves grow on jungle camps, and Isaac has none; he hurts every enemy
    passive = {
        name = "Friend of the Forest",
        tip = "In League, Ivern spares jungle monsters and grows Groves on their camps instead. Isaac has no jungle, so Ivern fights every enemy.",
    },
    -- Rootcaller: IV.vine, the recast IV.jump
    Q = {
        name = "Rootcaller", spell = "IvernQ",
        kind = "line",
        cd = { 15, 14, 13, 12, 11, 10, 9 }, cost = 60, cast = 0.25, anim = "ivern_spell1", range = IV.Q_RANGE, width = IV.Q_WIDTH,
        snd = { hit = false },
        dv = { DashSpeed = 1500, BaseDamage = { 35, 80, 125, 170, 215, 260, 305 }, RootDuration = { 1.5, 1.6, 1.7, 1.8, 1.9, 2, 2.1 }, APRatio = 0.7 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx) IV.vine(T, ctx) end,
        recast = function(T, rc, player, aim) return IV.jump(T, player) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Brushmaker: IV.brush / IV.brushTick (3 charges; the bonus damage is hooks.onAutoHit)
    W = {
        name = "Brushmaker", spell = "IvernW",
        kind = "circle",
        cd = 0.5, cost = 30, cast = 0.25, anim = "ivern_spell2", range = 1000, radius = 190,
        charges = IV.W_CHARGES, chargeCd = "BrushRecharge",
        snd = { hit = false },
        dv = { BuffDuration = 3, AllyBuffDuration = 1.5, BaseDamage = { 12.5, 20, 27.5, 35, 42.5, 50, 57.5 }, AllyBaseDamage = { 5, 10, 15, 20, 25, 30, 35 }, RevealDuration = 8, MaxBrushDuration = 45, BrushRadius = 190, BrushSpacing = 90, AmmoRechargeTime = 20 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.2 * T.ap() end,
            BrushRecharge = function(T, v, c) return IV.W_RECHARGE end,
        },
        fire = function(T, ctx) IV.brush(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Triggerseed: IV.seed / IV.seedTick (himself, or Daisy under the cursor)
    E = {
        name = "Triggerseed", spell = "IvernE",
        kind = "self",
        cd = { 12, 11, 10, 9, 8, 7, 6 }, cost = 70, cast = 0.25, anim = "ivern_spell3_idle_self", radius = IV.E_RADIUS,
        snd = { hit = false },
        dv = { BaseShield = { 35, 75, 115, 155, 195, 235, 275 }, ShieldAPRatio = 0.5, BaseDamage = { 50, 70, 90, 110, 130, 150, 170 }, DamageAPRatio = 0.8, SlowAmount = { 0.35, 0.4, 0.45, 0.5, 0.55, 0.6, 0.65 }, SlowDuration = 2, ShieldDuration = 2 },
        calc = {
            TotalShield = function(T, v, c) return v("BaseShield") + v("ShieldAPRatio") * T.ap() end,
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("DamageAPRatio") * T.ap() end,
        },
        fire = function(T, ctx) IV.seed(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Daisy!: IV.daisy (a pet), her slam IV.daisyHit, the recast IV.order
    R = {
        name = "Daisy!", spell = "IvernR",
        kind = "circle",
        cd = { 150, 140, 130, 120, 110, 100, 90 }, cost = 100, cast = 0.5, anim = "ivern_spell4", range = 600, radius = 100,
        snd = { hit = false },
        dv = { SpawnBuffDuration = 5, MSOnSpawn = 40, DROnSpawn = 25, DaisyAS = { 15, 30, 45, 60, 75, 90, 105 }, DaisyAD = { 40, 70, 100, 130, 160, 190, 220 }, DaisyAoeDR = 25, DaisyDuration = 45, ShockwaveBaseDamage = { 40, 90, 140, 190, 240, 290, 340 }, ShockwaveCCDuration = 1, ShockwaveCD = 3 },
        calc = {
            TotalDaisyAD = function(T, v, c) return v("DaisyAD") + 0.15 * T.ap() end,
            TotalShockwaveDamage = function(T, v, c) return v("ShockwaveBaseDamage") + 0.5 * T.ap() end,
        },
        fire = function(T, ctx) IV.daisy(T, ctx) end,
        recast = function(T, rc, player, aim) return IV.order(T, player, aim) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { seeds = {}, brushes = {}, inBrush = 0 } end,
        onAutoHit = function(T, player, t)
            if IV.p(T).inBrush > 0 and T.rank("W") > 0 and not t.isGrid then
                T.damage(player, t, T.calc(D.W, "TotalDamage", T.rank("W")), "magic", true)
            end
        end,
        tick = function(T, player)
            IV.brushTick(T, player)
            IV.seedTick(T, player)
            IV.daisyTick(T, player)
        end,
        newRoom = function(T, player)   -- Daisy (a pet) comes along; brushes stay behind
            local p = IV.p(T)
            for _, s in ipairs(p.seeds) do T.vfxStop(s.fx) end
            for _, b in ipairs(p.brushes) do T.vfxStop(b.fx) end
            p.seeds, p.brushes, p.rooted = {}, {}, nil
            T.state().s.Q.recast = nil
            if p.daisy and not p.daisy.gone then p.daisy.pos = player.Position; T.petOrder(p.daisy, nil, nil) end
        end,
    },
}) D = kit.def
