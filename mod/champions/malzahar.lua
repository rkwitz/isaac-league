-- Malzahar. Numbers from ../reference/league/malzahar (scripts/champ_info.py malzahar), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local MZ = {}
MZ.Q_HALF = 400              -- each portal this far either side of the point (a guess: the bins give no spacing)
MZ.Q_WIDTH = 85              -- MalzaharQMissile width
MZ.V_RANGE, MZ.V_MS = 100, 400                       -- Voidling (wiki / bin)
MZ.V_IMPACT = 22 / 60                                -- MalzaharVoidlingBasicAttack castFrame 22 (60 fps clips)
MZ.V_ATTACK_LEN = 0.9                                -- the attack clips' length (a guess for the blend)
MZ.V_DEATH_LEN = 0.6
MZ.V_RUN_SPEED = 400                                 -- the run clip isn't measurable: his move speed
MZ.V_GAP = 0.5                                       -- wiki: one Voidling every 0.5 s
MZ.E_SPREAD = 500                                    -- Malefic Visions' effect radius: spreads to the nearest enemy within it
MZ.R_TICK = 0.5                                      -- wiki: the Null Zone ticks every 0.5 s (ZoneDamageTooltip over PoolDuration)

function MZ.p(T) return T.state().p end

-- Void Shift: 90% less damage while it's up; a hit uses it (it lingers 0.25 s), then ShieldCooldown
function MZ.shieldUp(T)
    local p = MZ.p(T)
    p.shield, p.shieldCd, p.linger = true, 0, nil
    T.vfxStop(p.shieldFx)
    p.shieldFx = T.vfx("Malzahar_P_Shield", { model = true, track = 9999 })
    T.play("sfx_Malzahar_MalzaharPassiveShield_OnBuffActivate", 0.5)
end
function MZ.shieldTick(T)
    local p = MZ.p(T)
    if p.linger then
        p.linger = p.linger - 1
        if p.linger <= 0 then
            p.linger, p.shield = nil, false
            T.vfxStop(p.shieldFx); p.shieldFx = nil
            T.play("sfx_Malzahar_MalzaharPassiveShieldWindDown_OnBuffActivate", 0.5)
            p.shieldCd = T.frames(T.calc(D.passive, "ShieldCooldown", 1))
        end
    elseif not p.shield then
        p.shieldCd = p.shieldCd - 1
        if p.shieldCd <= 0 then MZ.shieldUp(T) end
    end
end

-- Zz'Rot stacks: his other casts give one (max 2); Void Swarm spends them for more Voidlings
function MZ.stack(T, key)
    local p = MZ.p(T)
    if key ~= "W" then p.wStacks = math.min(D.W.dv.StackCap, p.wStacks + 1) end
end

-- Malefic Visions on an enemy (4 s, TotalDamage over 16 ticks); refreshed by Q and R; spreads when the victim dies
function MZ.visions(T, e, rank, left)
    local p = MZ.p(T)
    local h = GetPtrHash(e)
    local v = p.vis[h]
    local sec = D.E.dv.Duration
    if not v then
        v = { e = e, rank = rank, t = 0 }
        p.vis[h] = v
        T.play("sfx_Malzahar_MalzaharE_OnBuffActivate", 0.6)
    end
    T.vfxStop(v.fx)
    v.left = left or T.frames(sec)
    v.fx = T.vfx("Malzahar_E_buf", { follow = e, height = T.midHeight(e), track = v.left / 30 })
end
function MZ.refresh(T, e) local v = MZ.p(T).vis[GetPtrHash(e)]; if v then MZ.visions(T, e, v.rank) end end
function MZ.visTick(T, player)
    local p, sp = MZ.p(T), D.E
    local spread = {}   -- applied after the loop: adding to p.vis inside pairs() breaks it
    for h, v in pairs(p.vis) do
        local e = v.e
        v.left, v.t = v.left - 1, v.t + 1
        local alive = e:Exists() and not e:IsDead() and e.HitPoints > 0
        if alive and v.t % T.frames(sp.dv.SecondsPerTick) == 0 then
            T.damage(player, e, T.calc(sp, "TotalDamage", v.rank) / (sp.dv.Duration / sp.dv.SecondsPerTick), "magic")
            T.vfx("Malzahar_E_Damage", { follow = e, height = T.midHeight(e) })
            local hp = T.leagueHp(e)
            if not T.isChampion(e) and hp > 0 and hp < T.calc(sp, "MinionExecuteThreshold", v.rank) then e:Kill() end
        end
        alive = e:Exists() and not e:IsDead() and e.HitPoints > 0
        if not alive then
            p.vis[h] = nil
            T.vfxStop(v.fx)
            T.restoreMana(T.calc(D.E, "ManaRestore", v.rank))
            T.vfx("Malzahar_E_ManaRestore", { model = true })
            local best, bd = nil, T.lu(MZ.E_SPREAD)
            for _, o in ipairs(T.enemiesNear(e.Position, T.lu(MZ.E_SPREAD))) do
                local d = o.Position:Distance(e.Position)
                if not o.isGrid and o.Index ~= e.Index and T.validTarget(o) and not p.vis[GetPtrHash(o)] and d < bd then best, bd = o, d end
            end
            if best then
                T.vfx("Malzahar_E_Spread_Beam", { pos = e.Position, target = best, height = T.midHeight(e), targetHeight = T.midHeight(best), track = 0.4 })
                spread[#spread + 1] = { best, v.rank, v.left > 0 and v.left or nil }
            end
        elseif v.left <= 0 then
            p.vis[h] = nil
            T.vfxStop(v.fx)
        end
    end
    for _, x in ipairs(spread) do if not p.vis[GetPtrHash(x[1])] then MZ.visions(T, x[1], x[2], x[3]) end end
end

-- Call of the Void: two portals across the cast direction, 0.4 s later a sweep between them: damage and silence
function MZ.portals(T, ctx)
    local p, sp, player = MZ.p(T), ctx.sp, ctx.player
    local side = Vector(-ctx.dir.Y, ctx.dir.X)
    local a = ctx.point + side * T.lu(MZ.Q_HALF)
    local b = ctx.point - side * T.lu(MZ.Q_HALF)
    T.vfx("Malzahar_Q_portal_green", { pos = a, dir = side * -1, track = sp.dv.DelayPostCast + 0.3 })
    T.vfx("Malzahar_Q_portal_green", { pos = b, dir = side, track = sp.dv.DelayPostCast + 0.3 })
    p.later[#p.later + 1] = { left = T.frames(sp.dv.DelayPostCast), fn = function()
        T.play("sfx_Malzahar_MalzaharQ_missilelaunch", 0.8)
        for _, pr in ipairs({ { a, side * -1 }, { b, side } }) do
            local m = T.launch({ key = "Q", sp = sp, rank = ctx.rank, player = player, dir = pr[2], hits = {} },
                { from = pr[1], dir = pr[2], range = MZ.Q_HALF * 2, speed = sp.speed, pierce = true, spec = {}, vfx = "Malzahar_Q_mis" })
        end
        ctx.hits = {}
        for _, e in ipairs(T.inLine(a, side * -1, T.lu(MZ.Q_HALF * 2), T.lu(MZ.Q_WIDTH))) do
            if not e.isGrid and T.validTarget(e) then
                T.hit(ctx, e, 1, { dmg = { calc = "TotalDamageTooltip", type = "magic" }, vfx = { hit = "Malzahar_Q_Tar" } })
                p.silenced[GetPtrHash(e)] = { e = e, left = T.frames(T.val(sp.dv.SilenceDuration, ctx.rank)) }
                MZ.refresh(T, e)
            end
        end
        if next(ctx.hits) then T.play("sfx_Malzahar_MalzaharQ_buffactivate", 0.7) end
    end }
end

-- Void Swarm: the Voidlings (pets): the Nether Grasp target first, then enemies with Malefic Visions, else the nearest
function MZ.voidling(T, ctx)
    local p, sp, player = MZ.p(T), ctx.sp, ctx.player
    local r = ctx.rank
    local pos = T.room():FindFreeTilePosition(player.Position + Vector(math.random(-30, 30), math.random(-30, 30)), 0)
    T.vfx("Malzahar_W_VoidlingSpawn", { pos = pos })
    T.play("sfx_Malzahar_MalzaharVoidling_buffactivate", 0.6)
    local pet = T.pet({ model = "malzahar_voidling", pos = pos, seconds = T.val(sp.dv.VoidlingDuration, r), ms = MZ.V_MS,
        range = MZ.V_RANGE, runSpeed = MZ.V_RUN_SPEED, impact = MZ.V_IMPACT, leash = 800,
        anims = { idle = "malzahar_voidling_idle1", run = "malzahar_voidling_run", death = "malzahar_voidling_death",
                  attacks = { "malzahar_voidling_attack1_60fps", "malzahar_voidling_attack2_60fps", "malzahar_voidling_attack3_60fps" } },
        lens = { malzahar_voidling_attack1_60fps = MZ.V_ATTACK_LEN, malzahar_voidling_attack2_60fps = MZ.V_ATTACK_LEN,
                 malzahar_voidling_attack3_60fps = MZ.V_ATTACK_LEN, malzahar_voidling_death = MZ.V_DEATH_LEN },
        as = function(T) return T.byLevel(0.665, 0.891) end,
        snd = function(T, pet)
            local k = (pet.n - 1) % 3
            return k == 0 and "sfx_MalZaharVoidling_MalZaharVoidlingBasicAttack_OnCast" or ("sfx_MalZaharVoidling_MalZaharVoidlingBasicAttack" .. (k + 1) .. "_OnCast")
        end,
        onHit = function(T, pet, e)
            local dmg = T.calc(sp, "VoidlingBonusDamageTooltip", r)
            if not T.isChampion(e) and MZ.p(T).vis[GetPtrHash(e)] then dmg = dmg * 2 end
            T.damage(player, e, dmg, "magic")
            T.vfx("Malzahar_W_Voidling_BA_tar_01", { follow = e, height = T.midHeight(e) })
            local k = (pet.n - 1) % 3
            T.play(k == 0 and "sfx_MalzaharVoidling_MalzaharVoidlingBasicAttack_OnHit" or ("sfx_MalzaharVoidling_MalzaharVoidlingBasicAttack" .. (k + 1) .. "_OnHit"), 0.4)
        end,
        tick = function(T, pet)
            local q = MZ.p(T)
            local want = nil
            if q.rTarget and T.validTarget(q.rTarget) then want = q.rTarget
            else
                local bd = T.lu(800)
                for _, v in pairs(q.vis) do
                    local d = v.e.Position:Distance(pet.pos)
                    if T.validTarget(v.e) and d < bd then want, bd = v.e, d end
                end
            end
            pet.order = want
        end,
        onEnd = function(T, pet)
            T.vfx("Malzahar_W_Voidling_Death", { pos = pet.pos })
            T.play("sfx_Malzahar_MalzaharVoidling_buffdeactivate", 0.4)
        end })
    T.petVfx(pet, "Malzahar_W_Voidling_buff_01", T.val(sp.dv.VoidlingDuration, r))
end

-- Nether Grasp: suppresses (a stun) and channels up to 2.5 s, TotalDamageTooltip over 10 ticks; a Null Zone
-- under the target for 5 s, 1/1.5/2% max health every 0.5 s
function MZ.zoneTick(T, player)
    local p = MZ.p(T)
    for i = #p.zones, 1, -1 do
        local z = p.zones[i]
        z.left, z.t = z.left - 1, z.t + 1
        if z.t % T.frames(MZ.R_TICK) == 0 then
            local frac = T.calc(D.R, "ZoneDamageTooltip", z.rank) * MZ.R_TICK / D.R.dv.PoolDuration
            for _, e in ipairs(T.enemiesNear(z.pos, T.lu(D.R.radius))) do
                if not e.isGrid and T.validTarget(e) then
                    T.maxHpDamage(player, e, frac, "magic", D.R.dv.NeutralMonsterDamageCap)   -- the cap is per tick (wiki)
                end
            end
        end
        if z.left <= 0 then T.vfxStop(z.fx); table.remove(p.zones, i) end
    end
end

local kit = T.define("malzahar", {
    base = { hp = 580, hpLvl = 101, regen = 6, regenLvl = 0.6, ad = 55, adLvl = 3, armor = 18, armorLvl = 4.7, mr = 30, mrLvl = 1.3, ms = 335, range = 500, as = 0.625, asLvl = 0.015, windupOffset = -0.11 },
    mana = { 375, 28, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "malzahar_idle1", run = "malzahar_run", death = "malzahar_death", runSpeed = 335,   -- he floats: no feet to measure, his move speed
        len = {
            malzahar_attack1 = 2.03, malzahar_attack2 = 2.03, malzahar_buffbones_additive = 0.03, malzahar_channel = 2.03,
            malzahar_channel_windup = 2.03, malzahar_dance = 14.03, malzahar_death = 5.37, malzahar_idle1 = 2.03,
            malzahar_idle2 = 3.37, malzahar_idle3 = 6.37, malzahar_laugh = 4.43, malzahar_run = 4.03,
            malzahar_spell1 = 2.23, malzahar_spell2 = 2.03, malzahar_spell3 = 1.03, malzahar_spell4 = 7.7,
            malzahar_taunt = 5.7,
        },
        impact = { malzahar_attack1 = 18, malzahar_attack2 = 16 },   -- castFrame
    },
    attack = {
        anims = { "malzahar_attack1", "malzahar_attack2" }, crit = "malzahar_attack2",
        snd = { "sfx_Malzahar_MalZaharBasicAttack", "sfx_Malzahar_MalZaharBasicAttack2" },
        missile = { vfx = "Malzahar_BA_mis", speed = 2000 },
        hit = "Malzahar_BA_Tar", critHit = "Malzahar_BA_Crit_Tar",
    },
    greet = "vo_Malzahar_Move2DStandard",
    killVo = "vo_Malzahar_Laugh3DGeneral",
    -- Void Shift: 90% damage reduction while it's up; a hit uses it (0.25 s linger), then ShieldCooldown
    -- (MZ.shieldUp / MZ.shieldTick, the mitigate hook)
    passive = {
        name = "Void Shift",
        dv = { DRPercent = 90, LingerDuration = 0.25 },
        calc = {
            ShieldCooldown = function(T, v, c) return T.breakpoints(30, 0, { { 6, 0, -6 }, { 11, 0, -6 }, { 16, 0, -6 } }) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Call of the Void: two portals across the aim point; 0.4 s later they fire at each other (MZ.portals)
    Q = {
        name = "Call of the Void", spell = "MalzaharQ",
        kind = "custom",
        cd = 6, cost = { 60, 65, 70, 75, 80, 80 }, cast = 0.25, anim = "malzahar_spell1", range = 900, radius = 100, speed = 1600,
        vfx = { cast = "Malzahar_Q_cas" },
        snd = { hit = false },
        vo = "vo_Malzahar_MalzaharQ_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 70, 70, 105, 140, 175, 210, 245 }, SilenceDuration = { 1, 1, 1.25, 1.5, 1.75, 2, 2.25 }, DelayPostCast = 0.4, Effect1Amount = { 70, 70, 105, 140, 175, 210, 245 }, Effect2Amount = { 1, 1, 1.25, 1.5, 1.75, 2, 2.25 }, Effect3Amount = 0.4 },
        calc = {
            TotalDamageTooltip = function(T, v, c) return v("BaseDamage") + 0.55 * T.ap() end,
        },
        fire = function(T, ctx) MZ.portals(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Void Swarm: a Voidling plus one per stack (his other casts give stacks), 0.5 s apart (MZ.voidling)
    W = {
        name = "Void Swarm", spell = "MalzaharW",
        kind = "self",
        cd = 8, cost = { 40, 45, 50, 55, 60, 60 }, cast = 0.25, anim = "malzahar_spell2",
        vfx = { cast = "Malzahar_W_cas" },
        dv = { VoidlingDuration = { 8, 8, 8, 9, 9, 10, 8 }, VoidlingBaseDamage = { 10, 12, 14, 16, 18, 20, 22 }, LaneMinionMod = 3, EpicMonsterMod = 0.5, StackCap = 2, ADRatio = 0.4, SummonDelay = 0.5, APRatio = 0.2, StackDuration = 25000, MaxStacks = 2, Effect5Amount = 25000, Effect6Amount = 2 },
        calc = {
            VoidlingBonusDamageTooltip = function(T, v, c) return v("VoidlingBaseDamage") + T.byLevel(5, 64.5) + v("ADRatio") * T.bonusAd() + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local p = MZ.p(T)
            local n = 1 + p.wStacks
            p.wStacks = 0
            T.vfx("Malzahar_W_Portal_Start", { pos = ctx.player.Position, track = n * MZ.V_GAP + 0.3 })
            for i = 1, n do
                p.later[#p.later + 1] = { left = (i - 1) * T.frames(ctx.sp.dv.SummonDelay) + 1, fn = function() MZ.voidling(T, ctx) end }
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Malefic Visions: 4 s of damage; Q and R refresh it; spreads when the victim dies (MZ.visions / MZ.visTick)
    E = {
        name = "Malefic Visions", spell = "MalzaharE",
        kind = "target",
        cd = { 11, 11, 10, 9, 8, 7, 7 }, cost = { 60, 70, 80, 90, 100, 110 }, cast = 0.25, anim = "malzahar_spell3", range = 650,
        vfx = { cast = "Malzahar_E_cas" },
        snd = { cast = "sfx_Malzahar_MalzaharE_OnCast", hit = false },
        vo = "vo_Malzahar_MalzaharE_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 45, 80, 115, 150, 185, 220, 255 }, SecondsPerTick = 0.25, Duration = 4, Effect4Amount = 8, Effect5Amount = 2 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.8 * T.ap() end,
            ManaRestore = function(T, v, c) return T.maxMana() * 0.02 end,   -- wiki: 2% max mana
            MinionExecuteThreshold = function(T, v, c) return T.breakpoints(10, 2, { { 12, 0, 0 } }) end,
        },
        fire = function(T, ctx)
            local t = ctx.target
            if not T.validTarget(t) then return end
            T.vfx("Malzahar_E_Cast_Beam", { pos = ctx.player.Position, target = t, height = 100, targetHeight = T.midHeight(t), track = 0.3 })
            MZ.visions(T, t, ctx.rank)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Nether Grasp: suppress (a stun) one enemy and channel up to 2.5 s, TotalDamageTooltip in 10 ticks; a Null Zone
    -- under it for PoolDuration (MZ.zoneTick)
    R = {
        name = "Nether Grasp", spell = "MalzaharR",
        kind = "target",
        cd = { 140, 140, 110, 80, 80, 80, 80 }, cost = 100, cast = 0.005, anim = "malzahar_spell4", range = 700, radius = 280,
        snd = { hit = false },
        vo = "vo_Malzahar_MalzaharR_hit3D", voChance = 1,
        dv = { BeamDamage = { 50, 125, 200, 275, 350, 425, 500 }, BeamAPRatio = 0.8, BeamDamageTicks = 10, SuppressDuration = 2.5, NeutralMonsterDamageCap = 120, ZoneDuration = 5, MaxHealthDamage = { 1, 2, 3, 4, 5, 6, 7 }, MaxHealthRatio = 0.005, BeamTetherRange = 1250, PoolDuration = 5, CCDuration = 2.5, Effect3Amount = 5, Effect4Amount = 2.5 },
        calc = {
            ZoneDamageTooltip = function(T, v, c) return (v("MaxHealthDamage") + v("MaxHealthRatio") * T.ap()) * (0.05) end,
            TotalDamageTooltip = function(T, v, c) return v("BeamDamage") + v("BeamAPRatio") * T.ap() end,
        },
        pct = { ZoneDamageTooltip = true },
        fire = function(T, ctx)
            local p, sp, r, t, player = MZ.p(T), ctx.sp, ctx.rank, ctx.target, ctx.player
            if not T.validTarget(t) then return end
            local sec = sp.dv.SuppressDuration
            T.stun(t, sec)
            MZ.refresh(T, t)
            T.play("sfx_Malzahar_MalzaharR_OnBuffActivate", 0.9)
            T.play("sfx_Malzahar_MalzaharRZone_buffactivate", 0.7)
            local tar = T.vfx("Malzahar_R_tar", { follow = t, height = T.midHeight(t), track = sec })
            local beam = T.vfx("Malzahar_R_beam", { pos = player.Position, height = 100, target = t, targetHeight = T.midHeight(t), track = sec })
            p.zones[#p.zones + 1] = { pos = t.Position, rank = r, t = 0, left = T.frames(sp.dv.PoolDuration),
                fx = T.vfx("Malzahar_R_Zone", { pos = t.Position, track = sp.dv.PoolDuration }) }
            p.rTarget = t
            local every = T.frames(sec / sp.dv.BeamDamageTicks)
            local n, start = 0, player.Position
            T.channel({ seconds = sec, lock = true, anim = "malzahar_spell4", key = "R",
                onTick = function(T, c)
                    if not T.validTarget(t) or t.Position:Distance(player.Position) > T.lu(sp.dv.BeamTetherRange) then T.endChannel("broken"); return end
                    n = n + 1
                    if n % every == 0 then T.damage(player, t, T.calc(sp, "TotalDamageTooltip", r) / sp.dv.BeamDamageTicks, "magic") end
                end,
                onEnd = function(T, c, reason)
                    T.vfxStop(beam); T.vfxStop(tar)
                    p.rTarget = nil
                    if t:Exists() then t:ClearEntityFlags(EntityFlag.FLAG_FREEZE) end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { wStacks = 0, vis = {}, zones = {}, later = {}, silenced = {}, shieldCd = 0 }; MZ.shieldUp(T) end,
        onCast = function(T, ctx) MZ.stack(T, ctx.key) end,
        mitigate = function(T, player, dmg)
            local p = MZ.p(T)
            if not p.shield then return end
            if not p.linger then
                p.linger = T.frames(D.passive.dv.LingerDuration)
                T.play("sfx_Malzahar_MalzaharPassiveShield_hit", 0.6)
                T.vfx("Malzahar_P_Shield_Hit_Sound", { model = true })
            end
            return dmg * (1 - D.passive.dv.DRPercent / 100)
        end,
        -- a Silenced monster's shots miss
        ignoreHit = function(T, player, amount, flags, source)
            local src = source and source.Entity
            local sp = src and src.SpawnerEntity
            return sp ~= nil and MZ.p(T).silenced[GetPtrHash(sp)] ~= nil
        end,
        tick = function(T, player)
            local p = MZ.p(T)
            MZ.shieldTick(T)
            MZ.visTick(T, player)
            MZ.zoneTick(T, player)
            for h, s in pairs(p.silenced) do
                s.left = s.left - 1
                if s.left <= 0 or not T.validTarget(s.e) then p.silenced[h] = nil end
            end
            for i = #p.later, 1, -1 do
                local l = p.later[i]
                l.left = l.left - 1
                if l.left <= 0 then table.remove(p.later, i); l.fn() end
            end
        end,
        slotText = function(T, key) if key == "W" and MZ.p(T).wStacks > 0 then return tostring(MZ.p(T).wStacks) end end,
        newRoom = function(T)
            local p = MZ.p(T)
            for _, v in pairs(p.vis) do T.vfxStop(v.fx) end
            for _, z in ipairs(p.zones) do T.vfxStop(z.fx) end
            p.vis, p.zones, p.later, p.silenced, p.rTarget = {}, {}, {}, {}, nil
            if p.shield then p.shieldFx = nil; MZ.shieldUp(T) end
        end,
    },
}) D = kit.def
