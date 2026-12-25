-- Cassiopeia. Numbers from ../reference/league/cassiopeia (scripts/champ_info.py cassiopeia), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local CA = {}
function CA.poisoned(e) local s = T.state().p.poison[GetPtrHash(e)]; return s ~= nil and s.left > 0 end
function CA.poison(e, secs)
    local p = T.state().p
    local h = GetPtrHash(e)
    local s = p.poison[h]
    if s then s.left = math.max(s.left, T.frames(secs)) else p.poison[h] = { e = e, left = T.frames(secs) } end
end
-- a slow that fades out over `secs` (three steps)
function CA.fadingSlow(e, amt, secs)
    local p, third = T.state().p, secs / 3
    T.slow(e, amt, third)
    p.later[#p.later + 1] = { left = T.frames(third), f = function() if T.validTarget(e) then T.slow(e, amt * 2 / 3, third) end end }
    p.later[#p.later + 1] = { left = T.frames(third * 2), f = function() if T.validTarget(e) then T.slow(e, amt / 3, third) end end }
end

-- Miasma's clouds: seven (wiki) round her at the cursor's distance, 0.13 rad apart (CassiopeiaW's targeter); those past
-- the room's walls are left out
CA.W_CLOUDS, CA.W_STEP = 7, 0.13
function CA.clouds(T, from, pos)
    local out, room = { pos }, T.room()
    for i = 1, (CA.W_CLOUDS - 1) / 2 do
        for _, s in ipairs({ -1, 1 }) do
            local at = from + (pos - from):Rotated(math.deg(s * i * CA.W_STEP))
            if room:IsPositionInRoom(at, 0) then out[#out + 1] = at end
        end
    end
    return out
end

local kit = T.define("cassiopeia", {
    base = { hp = 610, hpLvl = 98, regen = 5.5, regenLvl = 0.5, ad = 53, adLvl = 3, armor = 18, armorLvl = 4.7, mr = 32, mrLvl = 1.3, ms = 335, range = 550, as = 0.647, asLvl = 0.015, windupOffset = -0.108 },
    mana = { 450, 40, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "cassiopeia_idle1", run = "cassiopeia_run", death = "cassiopeia_death", runSpeed = 335,   -- TODO runSpeed: feet not found, base MS used
        len = {
            cassiopeia_attack1 = 1.03, cassiopeia_attack2 = 1.03, cassiopeia_channel = 1.03, cassiopeia_channel_windup = 1.03,
            cassiopeia_dance = 12.43, cassiopeia_death = 3.53, cassiopeia_idle1 = 2.43, cassiopeia_idle2 = 4.87,
            cassiopeia_idle3 = 7.77, cassiopeia_joke = 4.87, cassiopeia_laugh = 6.23, cassiopeia_run = 1.03,
            cassiopeia_spell1 = 1.03, cassiopeia_spell2 = 1.3, cassiopeia_spell3 = 1.2, cassiopeia_spell4 = 1.7,
            cassiopeia_taunt = 13.03,
        },
        impact = { cassiopeia_attack1 = 9, cassiopeia_attack2 = 9 },   -- castFrame
    },
    attack = {
        anims = { "cassiopeia_attack1", "cassiopeia_attack2" }, crit = "cassiopeia_attack1",
        snd = { "sfx_Cassiopeia_CassiopeiaBasicAttack", "sfx_Cassiopeia_CassiopeiaBasicAttack2" },
        missile = { vfx = "Cassiopeia_BA_mis", speed = 1500 },
        hit = "Cassiopeia_BA_tar", critHit = "Cassiopeia_Crit_tar",
    },
    greet = "vo_Cassiopeia_Move2DFirst",
    killVo = "vo_Cassiopeia_Laugh3DGeneral",
    -- Serpentine Grace: every move speed bonus she has is PercentHasteMod more effective
    passive = {
        name = "Serpentine Grace",
        calc = {
            PercentHasteMod = function(T, v, c) return T.breakpoints(0.05, 0.018, {  }) end,
        },
        pct = { PercentHasteMod = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Noxious Blast: 0.4 s after the cast a 200 blast at the point Poisons for 3 s, TooltipTotalDamage magic over 7
    -- ticks; hitting a champion gives ChampHitMSBonus speed fading over 3 s
    Q = {
        name = "Noxious Blast", spell = "CassiopeiaQ",
        kind = "circle",
        cd = 3.5, cost = { 50, 55, 60, 65, 70, 70 }, cast = 0.25, anim = "cassiopeia_spell1", range = 850, radius = 200,
        dv = { BaseDamage = { 30, 65, 100, 135, 170, 205, 240 }, PoisonDuration = 3, ChampHitMSBonus = { 25, 30, 35, 40, 45, 50, 50 }, ChampHitMSDuration = 3, NumDamageTicks = 7, Effect1Amount = { 30, 65, 100, 135, 170, 205, 240 }, Effect2Amount = 3, Effect3Amount = { 25, 30, 35, 40, 45, 50, 50 }, Effect4Amount = 3, Effect5Amount = 7, Delay = 0.4 },
        calc = {
            TooltipTotalDamage = function(T, v, c) return v("BaseDamage") + 0.75 * T.ap() end,
        },
        dmg = { calc = "TooltipTotalDamage", type = "magic" },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, player, p = ctx.sp, ctx.rank, ctx.player, T.state().p
            local pos = ctx.point
            T.vo("vo_Cassiopeia_CassiopeiaQ_cast3D")
            T.vfx("Cassiopeia_Q_Target", { pos = pos, track = sp.dv.Delay })
            T.zone(ctx, pos, { radius = sp.radius, delay = sp.dv.Delay, spec = false, onLand = function(T, c, z)
                T.vfx("Cassiopeia_Q_Hit_Green", { pos = pos })
                local champ = false
                local per = T.calc(sp, "TooltipTotalDamage", r) / sp.dv.NumDamageTicks
                for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.radius))) do
                    if not e.isGrid then
                        if T.isChampion(e) then champ = true end
                        CA.poison(e, sp.dv.PoisonDuration)
                        p.dots[#p.dots + 1] = { e = e, per = per, n = sp.dv.NumDamageTicks, every = T.frames(sp.dv.PoisonDuration / sp.dv.NumDamageTicks), t = 0 }
                        T.vfx("Cassiopeia_Q_tar", { follow = e, height = T.midHeight(e), track = sp.dv.PoisonDuration })
                    end
                end
                T.play(champ and "sfx_Cassiopeia_CassiopeiaQ_hit_champ" or "sfx_Cassiopeia_CassiopeiaQ_hit", 0.8)
                if champ then
                    p.qms = { amt = T.calc(sp, "ChampHitMSBonus", r) / 100, left = T.frames(sp.dv.ChampHitMSDuration), total = T.frames(sp.dv.ChampHitMSDuration),
                              fx = T.vfx("Cassiopeia_Q_buf_01", { model = true, track = sp.dv.ChampHitMSDuration }) }
                    T.play("sfx_Cassiopeia_CassiopeiaQ_buffactivate", 0.7)
                end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Miasma: venom (3000 speed) to a point within 700 leaves a 180 cloud for 5 s: DamagePerSecond magic (ticks of
    -- 0.263 s), Poison that lingers 1 s, and a slow fading from SlowPercent over the cloud's life. (League lays it
    -- as seven puddles in an arc; here it's one cloud. Grounding has nothing to stop in Isaac.)
    W = {
        name = "Miasma", spell = "CassiopeiaW",
        kind = "circle",
        cd = { 24, 24, 22, 20, 18, 16, 14 }, cost = { 70, 75, 80, 85, 90, 90 }, cast = 0.25, anim = "cassiopeia_spell2", range = 700, radius = 180,
        vfx = { cast = "Cassiopeia_W_cas" },
        dv = { BaseDamage = { 20, 20, 25, 30, 35, 40, 45 }, SlowPercent = { 30, 40, 50, 60, 70, 80, 90 }, PoisonDuration = 1, CloudDuration = 5, Effect1Amount = { 20, 20, 25, 30, 35, 40, 45 }, Effect2Amount = { 30, 40, 50, 60, 70, 80, 90 }, Effect3Amount = 1, Effect4Amount = 5, TickRate = 0.263, BoltSpeed = 3000 },
        calc = {
            DamagePerSecond = function(T, v, c) return v("BaseDamage") + 0.1 * T.ap() end,
        },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            local pos = ctx.point
            T.vo("vo_Cassiopeia_CassiopeiaW_cast3D")
            local travel = pos:Distance(player.Position) / T.lu(sp.dv.BoltSpeed)
            -- the venom is only a visual on its way: the cloud does the work
            local clouds = CA.clouds(T, player.Position, pos)
            for i, at in ipairs(clouds) do
                T.launch(ctx, { dir = T.dirTo(player.Position, at), range = at:Distance(player.Position) / T.lu(1), speed = sp.dv.BoltSpeed, width = 1,
                    vfx = "Cassiopeia_W_mis", height = 60, pierce = true, spec = {} })
                if i > 1 then   -- the first cloud below does the work for all of them
                    T.zone(ctx, at, { radius = sp.radius, delay = travel, seconds = sp.dv.CloudDuration, spec = false, vfx = "Cassiopeia_W_WCircle_tar_Red" })
                end
            end
            local total = T.frames(sp.dv.CloudDuration)
            T.zone(ctx, pos, { radius = sp.radius, delay = travel, seconds = sp.dv.CloudDuration, every = sp.dv.TickRate, spec = false,
                vfx = "Cassiopeia_W_WCircle_tar_Red",
                onLand = function(T, c, z) z.t0 = T.frame(); T.vfx("Cassiopeia_W_Sound", { pos = pos }) end,
                onTick = function(T, c, z)
                    local f = math.max(0, 1 - (T.frame() - z.t0) / total)
                    local slow = T.calc(sp, "SlowPercent", r) / 100 * f
                    local seen = {}   -- standing in two clouds hurts no more than one
                    for _, at in ipairs(clouds) do for _, e in ipairs(T.enemiesNear(at, T.lu(sp.radius))) do
                        if not e.isGrid and not seen[GetPtrHash(e)] then
                            seen[GetPtrHash(e)] = true
                            T.damage(player, e, T.calc(sp, "DamagePerSecond", r) * sp.dv.TickRate, "magic")
                            CA.poison(e, sp.dv.PoisonDuration)
                            if slow > 0.01 then T.slow(e, slow, sp.dv.TickRate + 0.1) end
                        end
                    end end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Twin Fang: a fang (2500 speed) at an enemy within 700: BasicDamage magic; a Poisoned target takes
    -- BonusPoisonedDamage more and she heals HealCalc. A kill gives the mana back.
    E = {
        name = "Twin Fang", spell = "CassiopeiaE",
        kind = "target",
        cd = 0.75, cost = 40, cast = 0.125, anim = "cassiopeia_spell3", range = 700, speed = 2500,
        dv = { BasicAPRatio = 0.2, BonusDamage = { -5, 20, 45, 70, 95, 120, 145 }, BonusAPRatio = 0.45, HealRatio = { 0.085, 0.1, 0.115, 0.13, 0.145, 0.16, 0.175 }, MinionReductionModifier = 0.25 },
        calc = {
            HealCalc = function(T, v, c) return v("HealRatio") * T.ap() end,
            BonusPoisonedDamage = function(T, v, c) return v("BonusDamage") + v("BonusAPRatio") * T.ap() end,
            BasicDamage = function(T, v, c) return T.breakpoints(50, 4.1176, {  }) + v("BasicAPRatio") * T.ap() end,
            HealCalcMinion = function(T, v, c) return (c("HealCalc")) * (v("MinionReductionModifier")) end,
        },
        snd = { mis = "sfx_Cassiopeia_CassiopeiaE_OnMissileLaunch", hit = false },
        fire = function(T, ctx)
            local sp, r, t, player = ctx.sp, ctx.rank, ctx.target, ctx.player
            T.launch(ctx, { target = t, speed = sp.speed, vfx = "Cassiopeia_E_mis", height = 70, onArrive = function(T, c, e)
                c.hits = {}
                local pois = CA.poisoned(e)
                local dmg = T.calc(sp, "BasicDamage", r) + (pois and T.calc(sp, "BonusPoisonedDamage", r) or 0)
                T.hit(c, e, 1, { dmg = function() return dmg end, dmgType = "magic", vfx = { hit = "Cassiopeia_E_tar" }, snd = { hit = "sfx_Cassiopeia_CassiopeiaE_OnHit" } })
                if pois then
                    T.heal(player, T.calc(sp, "HealCalc", r))
                    T.vfx("Cassiopeia_E_Audio_Passive_Hit", { follow = e })
                    T.play("sfx_Cassiopeia_CassiopeiaE_passive_hit", 0.7)
                end
                if e:IsDead() or e.HitPoints <= 0 then
                    T.restoreMana(T.val(sp.cost, r))
                    T.vfx("Cassiopeia_P_mana_01", { model = true })
                end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Petrifying Gaze: an 80 degree cone, 825: RDamage magic; those facing her (moving toward her, or standing) are
    -- Stunned 2 s, those moving away are slowed 40% fading over 2 s
    R = {
        name = "Petrifying Gaze", spell = "CassiopeiaR",
        kind = "cone",
        cd = { 120, 120, 100, 80, 10, 10, 10 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.5, anim = "cassiopeia_spell4", range = 825, angle = 80,
        dv = { RCCDuration = 2, RSlowPercent = 40, RBaseDamage = { 25, 125, 225, 325, 425, 525, 625 }, APRatio = 0.75 },
        calc = {
            RDamage = function(T, v, c) return v("RBaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "RDamage", type = "magic" },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            T.vo("vo_Cassiopeia_CassiopeiaR_cast3D")
            T.vfx("Cassiopeia_R_Cas", { model = true, dir = ctx.dir })
            T.vfx("Cassiopeia_R_AoE", { model = true, dir = ctx.dir })
            for _, e in ipairs(T.inCone(player.Position, ctx.dir, sp.range, sp.angle)) do
                if not e.isGrid then
                    T.hit(ctx, e, 1, { dmg = sp.dmg, snd = { hit = false } })
                    local v = e.Velocity
                    local facing = v:Length() < 0.5 or v:Dot(player.Position - e.Position) > 0
                    if facing then
                        T.stun(e, sp.dv.RCCDuration)
                        T.vfx("Cassiopeia_R_PetrifyHead_cas", { follow = e, height = T.midHeight(e) * 2 })
                        T.vfx("Cassiopeia_R_turnstone_01", { follow = e, height = T.midHeight(e), track = sp.dv.RCCDuration })
                        T.play("sfx_Cassiopeia_CassiopeiaRStun_OnBuffActivate", 0.8)
                    else
                        CA.fadingSlow(e, sp.dv.RSlowPercent / 100, sp.dv.RCCDuration)
                        T.vfx("Cassiopeia_R_PetrifyMiss_tar", { follow = e, height = T.midHeight(e) })
                    end
                end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { poison = {}, dots = {}, later = {} } end,
        speedMult = function(T)
            local p = T.state().p
            local b = T.bonusMs()
            local q = p.qms and p.qms.amt * p.qms.left / p.qms.total or 0
            local k = T.calc(D.passive, "PercentHasteMod", 1)
            return (1 + (b + q) * (1 + k)) / (1 + b)
        end,
        tick = function(T, player)
            local p = T.state().p
            for h, s in pairs(p.poison) do
                s.left = s.left - 1
                if s.left <= 0 or not T.validTarget(s.e) then p.poison[h] = nil end
            end
            for i = #p.dots, 1, -1 do
                local d = p.dots[i]
                d.t = d.t + 1
                if not T.validTarget(d.e) then table.remove(p.dots, i)
                elseif d.t >= d.every then
                    d.t, d.n = 0, d.n - 1
                    T.damage(player, d.e, d.per, "magic")
                    T.vfx("Cassiopeia_Q_tick", { follow = d.e, height = T.midHeight(d.e) })
                    T.play("sfx_Cassiopeia_CassiopeiaQ_tick", 0.4)
                    if d.n <= 0 then table.remove(p.dots, i) end
                end
            end
            if p.qms then
                p.qms.left = p.qms.left - 1
                if p.qms.left <= 0 then T.vfxStop(p.qms.fx); p.qms = nil end
                T.recache()
            end
            for i = #p.later, 1, -1 do
                local l = p.later[i]
                l.left = l.left - 1
                if l.left <= 0 then table.remove(p.later, i); l.f() end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.poison, p.dots, p.later = {}, {}, {}
            if p.qms then p.qms.fx = nil end
        end,
    },
}) D = kit.def
