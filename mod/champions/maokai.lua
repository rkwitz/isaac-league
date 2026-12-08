-- Maokai. Numbers from ../reference/league/maokai (scripts/champ_info.py maokai), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local MK = {}
MK.Q_RANGE, MK.Q_WIDTH = 650, 110       -- MaokaiQMissile
MK.E_FLIGHT = 0.85                      -- MaokaiEMissile's travel time
MK.E_BLAST = 175                        -- the wiki's explosion radius (the bins don't say)
MK.E_CHASE = 2.5                        -- the wiki: a sapling chases for up to 2.5 s
MK.R_RANGE, MK.R_WIDTH = 3000, 120      -- MaokaiRMis: range and each bramble's radius
MK.R_SPEED0, MK.R_ACCEL, MK.R_MAX = 100, 300, 750   -- MaokaiRMis: initial speed, acceleration, top speed
MK.R_COUNT, MK.R_GAP = 5, 240           -- the wiki: five brambles; their spacing is a guess (the wiki's 240 width)
MK.SAPLING_LENS = { maokaisapling_aggro = 0.57, maokaisapling_idle = 2.03, maokaisapling_landing = 1.03, maokaisapling_run = 0.5 }

function MK.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- Sap Magic: on a cooldown that every ability cast (and every hit taken) shortens; then the next attack
-- below 95% health is the passive slam and heals PassiveHealingTotal
function MK.sapCut(T, sec)
    local p = MK.p(T)
    if p.sapCd > 0 then p.sapCd = math.max(0, p.sapCd - T.frames(sec)) end
end
function MK.sapTick(T, player)
    local p = MK.p(T)
    if p.sapCd > 0 then
        p.sapCd = p.sapCd - 1
        if p.sapCd == 0 then
            T.play("sfx_Maokai_MaokaiPassiveReady_OnBuffActivate", 0.5)
        end
    end
    local ready = p.sapCd == 0
    if ready and not p.sapFx then p.sapFx = T.vfx("Maokai_P_Active", { model = true, track = 1e6 })
    elseif not ready and p.sapFx then T.vfxStop(p.sapFx); p.sapFx = nil end
end
function MK.sapReady(T, player)
    return MK.p(T).sapCd == 0 and T.H.hp < D.passive.dv.PassiveHealthThreshold * T.maxHp(player)
end
function MK.sapHit(T, player, t)
    local p = MK.p(T)
    p.sapSwing = nil
    T.heal(player, T.calc(D.passive, "PassiveHealingTotal", 1))
    T.vfx("Maokai_Passive_Heal_Impact", { model = true })
    p.sapCd = T.frames(T.calc(D.passive, "PassiveCooldown", 1))
end

-- Bramble Smash: enemies within LolipopRadius are knocked out to KnockbackDistance; a shockwave rolls 650 ahead.
-- Everything hit takes TotalDamage plus a share of max health (monsters BonusMonsterDamage more) and a 99% slow
function MK.smash(T, ctx)
    local p, player, r, sp = MK.p(T), ctx.player, ctx.rank, D.Q
    local hits = {}
    local function hit(e)
        local h = GetPtrHash(e)
        if hits[h] or e.isGrid or not T.validTarget(e) then return end
        hits[h] = true
        local dmg = T.calc(sp, "TotalDamage", r) + (T.isChampion(e) and 0 or T.val(sp.dv.BonusMonsterDamage, r))
        T.damage(player, e, dmg, "magic", true)
        T.maxHpDamage(player, e, T.val(sp.dv.BasePercentHealth, r), "magic", sp.dv.NonChampMax)
        T.slow(e, sp.dv.SlowAmount, sp.dv.SlowDuration)
        T.vfx("Maokai_Q_Tar", { follow = e, height = T.midHeight(e) })
        T.play("sfx_Maokai_MaokaiQmissile_OnHit", 0.5)
    end
    T.vfx("Maokai_Q_Cas", { pos = player.Position, dir = ctx.dir })
    T.vo("vo_Maokai_MaokaiQ_cast3D", 0.4)
    local near = false
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.LolipopRadius))) do
        if not e.isGrid and T.validTarget(e) then
            local d = e.Position:Distance(player.Position) / T.lu(1)
            T.knockback(e, player.Position, math.max(50, sp.dv.KnockbackDistance - d))
            hit(e)
            near = true
        end
    end
    if near then T.play("sfx_Maokai_MaokaiQknockback_OnBuffActivate", 0.6) end
    T.play("sfx_Maokai_MaokaiQmissile_OnMissileLaunch", 0.6)
    T.launch(ctx, { from = player.Position, dir = ctx.dir, range = MK.Q_RANGE, speed = sp.speed, width = MK.Q_WIDTH, pierce = true, height = 10,
        vfx = "Maokai_Q_Mis", spec = { onHit = function(T, c, e) hit(e) end } })
end

-- Twisted Advance: untargetable, he dashes to the enemy and roots it RootDuration for TotalDamage
function MK.advance(T, ctx)
    local p, player, t = MK.p(T), ctx.player, ctx.target
    if not t then return end
    p.roots = true
    T.vfx("Maokai_W_Mis", { model = true, track = 0.6 })
    T.dash(ctx, t.Position, D.W.dv.DashSpeed, { target = t, onEnd = function(T, c, at)
        p.roots = false
        T.playAction("maokai_spell2_up", 1, ctx.dir, true)
        if not alive(t) or not T.validTarget(t) then return end
        local sec = T.val(D.W.dv.RootDuration, ctx.rank)
        T.damage(player, t, T.calc(D.W, "TotalDamage", ctx.rank), "magic", true)
        T.root(t, sec)
        T.vfx("Maokai_W_Tar", { follow = t, height = T.midHeight(t), track = sec })
        T.play("sfx_Maokai_MaokaiWroot_OnBuffCast", 0.7)
    end })
end

-- Sapling Toss: a sapling lands at the spot (0.85 s), takes GrowthDuration to wake, then stands watch for
-- SaplingDuration; an enemy within SaplingDetectionRadius sends it running (SaplingMoveSpeed, up to 2.5 s),
-- and it bursts on arrival: TotalDamage and a 45% slow for 2 s to everything within 175
function MK.toss(T, ctx)
    local p, player = MK.p(T), ctx.player
    local to = T.room():GetClampedPosition(ctx.point or (player.Position + ctx.dir * T.lu(D.E.range)), 15)
    T.vo("vo_Maokai_MaokaiE_cast3D", 0.4)
    T.play("sfx_Maokai_MaokaiEmissile_OnMissileLaunch", 0.6)
    local fx = T.vfx("Maokai_E_mis", { pos = player.Position, track = MK.E_FLIGHT })
    p.flying[#p.flying + 1] = { from = player.Position, to = to, t = 0, n = T.frames(MK.E_FLIGHT), fx = fx, rank = ctx.rank }
end
function MK.land(T, f)
    local p = MK.p(T)
    T.vfxStop(f.fx)
    T.vfx("Maokai_E_Landing_Dirt", { pos = f.to })
    T.play("sfx_Maokai_MaokaiEmissile_landing_dirt", 0.6)
    local s = T.pet({ model = "maokai_sapling", pos = f.to, seconds = 1e7, ms = 0, range = 0,
        anims = { spawn = "maokaisapling_landing", idle = "maokaisapling_idle", run = "maokaisapling_run", attacks = { "maokaisapling_idle" },
                  death = "maokaisapling_idle", dormant = "maokaisapling_idle" },
        lens = MK.SAPLING_LENS })
    s.dormant = true
    p.saplings[#p.saplings + 1] = { pet = s, rank = f.rank, wake = T.frames(D.E.dv.GrowthDuration), left = T.frames(D.E.dv.SaplingDuration),
        eye = T.petVfx(s, "Maokai_E_Sapling_Idle", D.E.dv.SaplingDuration) }
end
function MK.saplingTick(T, player)
    local p = MK.p(T)
    for i = #p.flying, 1, -1 do
        local f = p.flying[i]
        f.t = f.t + 1
        local k = f.t / f.n
        T.moveVfx(f.fx, f.from + (f.to - f.from) * k)
        if f.t >= f.n then table.remove(p.flying, i); MK.land(T, f) end
    end
    for i = #p.saplings, 1, -1 do
        local s = p.saplings[i]
        local pet = s.pet
        s.left = s.left - 1
        pet.left, pet.dormant = 1e7, true
        if s.wake > 0 then s.wake = s.wake - 1
        elseif s.chase then
            s.chase.left = s.chase.left - 1
            local e = s.chase.e
            if not alive(e) or s.chase.left <= 0 then
                MK.burst(T, player, s, pet.pos)
                table.remove(p.saplings, i)
            else
                local d = e.Position - pet.pos
                local reach = (e.Size or 10) + 8
                if d:Length() <= reach then
                    MK.burst(T, player, s, pet.pos)
                    table.remove(p.saplings, i)
                else
                    local step = T.lu(T.calc(D.E, "SaplingMoveSpeed", 1)) / T.FPS
                    pet.pos = T.room():GetClampedPosition(pet.pos + d:Normalized() * math.min(step, d:Length()), 10)
                    pet.yaw = math.atan(d.X, d.Y)
                    if pet.anim ~= "maokaisapling_run" then pet.o.anims.dormant = "maokaisapling_run" end
                end
            end
        else
            local best, bd = nil, T.lu(D.E.dv.SaplingDetectionRadius)
            for _, e in ipairs(T.enemiesNear(pet.pos, bd)) do
                local d = e.Position:Distance(pet.pos)
                if not e.isGrid and T.validTarget(e) and d < bd then best, bd = e, d end
            end
            if best then
                s.chase = { e = best, left = T.frames(MK.E_CHASE) }
                pet.anim, pet.time, pet.flags = "maokaisapling_aggro", 0, 2
                T.petVfx(pet, "Maokai_E_eyeglow", MK.E_CHASE)
                T.play("sfx_Maokai_E_AggroSound_buffcast", 0.5)
            elseif s.left <= 0 then
                MK.unroot(T, s)
                table.remove(p.saplings, i)
            end
        end
    end
end
function MK.burst(T, player, s, at)
    local champ = false
    T.vfx("Maokai_E_Explo", { pos = at })
    T.play("sfx_Maokai_E_Explosion", 0.7)
    for _, e in ipairs(T.enemiesNear(at, T.lu(MK.E_BLAST))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(D.E, "TotalDamage", s.rank), "magic", true)
            T.slow(e, D.E.dv.SlowAmount, D.E.dv.SlowDuration)
            champ = champ or T.isChampion(e)
        end
    end
    if champ then MK.sapCut(T, D.passive.dv.PassiveCooldownReduction) end
    MK.unroot(T, s)
end
function MK.unroot(T, s)
    local pet = s.pet
    pet.gone = true
    for _, id in ipairs(pet.fx) do T.vfxStop(id) end
    local l = T.pets()
    for i = #l, 1, -1 do if l[i] == pet then table.remove(l, i) end end
end

-- Nature's Grasp: five brambles roll out side by side, speeding up (100 -> 750); each enemy is hit once for
-- TotalDamage and rooted MinRootDuration to MaxRootDuration by how far the wave had come; hitting a monster
-- of champion rank speeds him up MoveHaste, decaying over 2 s
function MK.grasp(T, ctx)
    local p, player = MK.p(T), ctx.player
    local dir = ctx.dir
    local side = Vector(-dir.Y, dir.X)
    local w = { dir = dir, speed = MK.R_SPEED0, gone = 0, rank = ctx.rank, hits = {}, bits = {} }
    for i = 1, MK.R_COUNT do
        local off = (i - (MK.R_COUNT + 1) / 2) * MK.R_GAP
        local pos = player.Position + side * T.lu(off)
        w.bits[i] = { pos = pos, fx = T.vfx("Maokai_R_Mis", { pos = pos, dir = dir, track = 6 }) }
    end
    T.vo("vo_Maokai_MaokaiRMis_cast3D", 0.6)
    T.play("sfx_Maokai_Maokairsoundmis_OnMissileLaunch", 0.6)
    p.waves[#p.waves + 1] = w
end
function MK.waveTick(T, player)
    local p = MK.p(T)
    for i = #p.waves, 1, -1 do
        local w = p.waves[i]
        w.speed = math.min(MK.R_MAX, w.speed + MK.R_ACCEL / T.FPS)
        local step = w.speed / T.FPS
        w.gone = w.gone + step
        local live = 0
        for _, b in ipairs(w.bits) do
            if not b.done then
                b.pos = b.pos + w.dir * T.lu(step)
                T.moveVfx(b.fx, b.pos, w.dir)
                if not T.room():IsPositionInRoom(b.pos, 0) then b.done = true; T.vfxStop(b.fx) else live = live + 1 end
                for _, e in ipairs(T.enemiesNear(b.pos, T.lu(MK.R_WIDTH))) do
                    local h = GetPtrHash(e)
                    if not e.isGrid and not w.hits[h] and T.validTarget(e) then
                        w.hits[h] = true
                        local dv = D.R.dv
                        local sec = dv.MinRootDuration + (dv.MaxRootDuration - dv.MinRootDuration) * math.min(1, w.gone / MK.R_RANGE)
                        T.damage(player, e, T.calc(D.R, "TotalDamage", w.rank), "magic", true)
                        T.root(e, sec)
                        T.vfx("Maokai_R_Root", { follow = e, height = T.midHeight(e), track = sec })
                        T.play("sfx_Maokai_Maokairmis_OnHit", 0.6)
                        T.vo("vo_Maokai_MaokaiRmis_OnHit", 0.2)
                        if T.isChampion(e) and not w.hasted then
                            w.hasted = true
                            local hs = D.R.dv.HasteDuration
                            T.buff("grasp", { ms = T.val(D.R.dv.MoveHaste, w.rank), seconds = hs, decay = true })
                            T.vfx("Maokai_R_Speed_Buf", { model = true, track = hs })
                        end
                    end
                end
            end
        end
        if live == 0 or w.gone >= MK.R_RANGE then
            for _, b in ipairs(w.bits) do T.vfxStop(b.fx) end
            table.remove(p.waves, i)
        end
    end
end

local kit = T.define("maokai", {
    base = { hp = 665, hpLvl = 109, regen = 0, regenLvl = 0.75, ad = 64, adLvl = 3.3, armor = 35, armorLvl = 5.2, mr = 32, mrLvl = 2.05, ms = 335, range = 125, as = 0.8, asLvl = 0.0213, windupOffset = 0 },
    mana = { 375, 43, 1.2, 0.12 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "maokai_idle1", run = "maokai_run", death = "maokai_death", runSpeed = 386.1,   -- the run clip's own speed (feet) x skin scale
        len = {
            maokai_attack1_60fps = 1.23, maokai_attack2_60fps = 1.23, maokai_buffbones = 0.03, maokai_channel = 1.03,
            maokai_channel_windup = 1.03, maokai_crit = 1.23, maokai_dance = 11.2, maokai_death = 8.3,
            maokai_idle1 = 4.03, maokai_idle2 = 8.27, maokai_idle3 = 7.93, maokai_idle_in = 1.03,
            maokai_joke = 10.83, maokai_laugh = 7.3, maokai_passive = 2.03, maokai_run = 4.03,
            maokai_spell1 = 1.57, maokai_spell2_down = 0.17, maokai_spell2_down_idle = 0.43, maokai_spell2_up = 0.73,
            maokai_spell3 = 1.27, maokai_spell4 = 1.7, maokai_taunt = 10.03,
        },
        impact = { maokai_attack1_60fps = 14, maokai_attack2_60fps = 14, maokai_crit = 14, maokai_passive = 25 },   -- castFrame (maokai_passive: MaokaiPassiveAttack)
    },
    attack = {
        anims = { "maokai_attack1_60fps", "maokai_attack2_60fps" }, crit = "maokai_crit",
        snd = { "sfx_Maokai_MaokaiBasicAttack", "sfx_Maokai_MaokaiBasicAttack2" },
        hit = "Maokai_BA1_Tar", critHit = "Maokai_BA3_Crit",
    },
    greet = "vo_Maokai_Move2DFirst",
    killVo = "vo_Maokai_Kill3DGeneral",
    -- Sap Magic: MK.sapTick (the cooldown), hooks.attackAnim / onAutoHit (the healing slam)
    passive = {
        name = "Sap Magic",
        dv = { PassiveCooldownReduction = 4, PassiveHealthThreshold = 0.95, JungPassCooldownReduction = 1.5 },
        calc = {
            PassiveCooldown = function(T, v, c) return T.byLevel(30, 20) end,
            PassiveHealingTotal = function(T, v, c) return (T.breakpoints(0.04, 0.002, { { 7, 0.0065, 0 } })) * T.maxHp() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bramble Smash: MK.smash (a knockback around him and a shockwave ahead)
    Q = {
        name = "Bramble Smash", spell = "MaokaiQ",
        kind = "line",
        cd = { 7, 7, 6.5, 6, 5.5, 5, 5 }, cost = 40, cast = 0.375, anim = "maokai_spell1", range = MK.Q_RANGE, width = MK.Q_WIDTH, speed = 1600,
        snd = { hit = false },
        dv = { BaseDamage = { 30, 75, 120, 165, 210, 255, 300 }, SlowAmount = 0.99, SlowDuration = 0.25, LolipopRadius = 325, KnockbackSpeed = 950, KnockbackDistance = 400, BasePercentHealth = { 0.02, 0.025, 0.03, 0.035, 0.04, 0.045, 0.05 }, NonChampMax = 9999, BonusMonsterDamage = { 140, 150, 160, 170, 180, 190, 200 }, APRatio = 0.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx) MK.smash(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Twisted Advance: MK.advance (untargetable while he travels: hooks.ignoreHit)
    W = {
        name = "Twisted Advance", spell = "MaokaiW",
        kind = "target",
        cd = { 14, 14, 13, 12, 11, 10, 10 }, cost = 60, cast = 0.25, anim = "maokai_spell2_down", range = 525,
        snd = { hit = false },
        dv = { BaseDamage = { 35, 60, 85, 110, 135, 160, 185 }, RootDuration = { 0.9, 1, 1.1, 1.2, 1.3, 1.4, 1.5 }, DashSpeed = 1300, Effect1Amount = { 45, 60, 85, 110, 135, 160, 185 }, Effect2Amount = { 0.9, 1, 1.1, 1.2, 1.3, 1.4, 1.5 }, Effect5Amount = 1300 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.4 * T.ap() end,
        },
        fire = function(T, ctx) MK.advance(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Sapling Toss: MK.toss / MK.saplingTick (Isaac has no brush, so never the empowered sapling)
    E = {
        name = "Sapling Toss", spell = "MaokaiE",
        kind = "circle",
        cd = { 18, 18, 17, 16, 15, 14, 14 }, cost = { 60, 65, 70, 75, 80, 80 }, cast = 0.25, anim = "maokai_spell3", range = 1100, radius = MK.E_BLAST,
        snd = { hit = false },
        dv = { SaplingDuration = 30, BaseDamage = { 25, 50, 75, 100, 125, 150, 175 }, GrowthDuration = 0.5, SlowAmount = 0.45, SlowDuration = 2, EmpoweredDoTDuration = 2, EmpoweredBaseDamage = { 50, 100, 150, 200, 250, 300, 350 }, SaplingDetectionRadius = 550, BaseEmpoweredSlowAmount = 0.45, MaxTraps = 25000, BaseAPRatio = 0.25, EmpoweredAPRatio = 0.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("BaseAPRatio") * T.ap() + 0.05 * T.bonusHp() end,
            SaplingMoveSpeed = function(T, v, c) return T.breakpoints(400, 5, { { 14, 0, 0 } }) end,
        },
        fire = function(T, ctx) MK.toss(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Nature's Grasp: MK.grasp / MK.waveTick
    R = {
        name = "Nature's Grasp", spell = "MaokaiR",
        kind = "line",
        cd = { 130, 130, 110, 90, 90, 90, 90 }, cost = 100, cast = 0.5, anim = "maokai_spell4", range = MK.R_RANGE, width = MK.R_GAP * 2.5,
        vfx = { cast = "Maokai_R_Cast_Arm" },
        snd = { hit = false },
        dv = { MinRootDuration = 0.75, MaxRootDuration = 2.25, BaseDamage = { 75, 150, 225, 300, 375, 450, 525 }, MoveHaste = { 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9 }, HasteDuration = 2, RootDuration = 0.6, Effect2Amount = 0.6 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.75 * T.ap() end,
        },
        fire = function(T, ctx) MK.grasp(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { sapCd = 0, flying = {}, saplings = {}, waves = {} } end,
        onCast = function(T, ctx) MK.sapCut(T, D.passive.dv.PassiveCooldownReduction) end,
        onDamage = function(T, player, dmg) MK.sapCut(T, D.passive.dv.JungPassCooldownReduction) end,
        ignoreHit = function(T) return MK.p(T).roots == true end,
        attackAnim = function(T, n, player, t)
            if t and not t.isGrid and MK.sapReady(T, player) then
                MK.p(T).sapSwing = true
                T.vfx("Maokai_P_cas", { model = true })
                return "maokai_passive", "sfx_Maokai_MaokaiPassiveAttack"
            end
            MK.p(T).sapSwing = nil
        end,
        onAutoHit = function(T, player, t) if MK.p(T).sapSwing then MK.sapHit(T, player, t) end end,
        tick = function(T, player)
            MK.sapTick(T, player)
            MK.saplingTick(T, player)
            MK.waveTick(T, player)
        end,
        newRoom = function(T)
            local p = MK.p(T)
            for _, f in ipairs(p.flying) do T.vfxStop(f.fx) end
            for _, s in ipairs(p.saplings) do MK.unroot(T, s) end
            for _, w in ipairs(p.waves) do for _, b in ipairs(w.bits) do T.vfxStop(b.fx) end end
            p.flying, p.saplings, p.waves, p.roots = {}, {}, {}, false
        end,
    },
}) D = kit.def
