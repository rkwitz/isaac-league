-- Anivia. Numbers from ../reference/league/anivia (scripts/champ_info.py anivia), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local AN = {}
AN.Q_RANGE = 1100                    -- FlashFrostSpell castRange
AN.Q_SPEED = 950                     -- FlashFrostSpell's missile
AN.ICED = 3                          -- wiki: Iced 3 s (Flash Frost's SlowDuration)
AN.R_MAX = 400                       -- wiki: 200 growing to 400 over 1.5 s
AN.CHUNK = 100                       -- wiki: each ice chunk is 100 of terrain
AN.EGG = 6                           -- the tooltip: 6 seconds
AN.EGG_SCALE = 0.5                   -- no egg model was exported: she curls up small and icy under the egg timer

function AN.p(T) return T.state().p end
function AN.ice(T, e, sec)
    if e.isGrid then return end
    local p = AN.p(T)
    local h = GetPtrHash(e)
    local c = p.iced[h]
    local fresh = not c or T.frame() >= c.till
    if not c then c = { e = e }; p.iced[h] = c end
    c.till = math.max(fresh and 0 or c.till, T.frame() + T.frames(sec))
    if fresh then
        T.vfxStop(c.fx)
        c.fx = T.vfx("Anivia_Chilled_Freeze_Trail", { follow = e, height = T.midHeight(e), track = sec })
    end
end
function AN.isIced(T, e)
    local c = AN.p(T).iced[GetPtrHash(e)]
    return c ~= nil and T.frame() < c.till
end

-- Flash Frost: through everything (pass-through damage, slow, Iced), then the explosion at the end of its
-- range or on the recast
function AN.explode(T, ctx, pos)
    local sp, r, player = D.Q, ctx.rank, ctx.player
    local p = AN.p(T)
    p.q = nil
    T.state().s.Q.recast = nil
    T.vfx("Anivia_Q_Tar", { pos = pos })
    T.play("sfx_Anivia_FlashFrostSpell_explode", 0.9)
    local c = { key = "Q", sp = sp, rank = r, player = player, dir = ctx.dir, hits = {} }
    local stun = T.val(sp.dv.StunDuration, r)
    local slow = T.val(D.R.dv.SlowAmount, T.rank("R")) / 100
    local any = false
    for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.radius))) do
        if not e.isGrid then
            T.hit(c, e, 1, { dmg = { calc = "TotalExplosionDamage", type = "magic" }, vfx = { hit = "Anivia_Q_Tar_Hit" } })
            if T.validTarget(e) then
                T.stun(e, stun)
                T.slow(e, slow, sp.dv.SlowDuration)
                AN.ice(T, e, AN.ICED)
                any = true
            end
        end
    end
    if any then T.play("sfx_Anivia_FrashFrostSpell_hit_stun", 0.8) end
end

-- Crystallize: WallChunks blocks of ice spread over WallWidth across her aim; terrain for 5 s
function AN.wall(T, ctx)
    local sp, r, p = D.W, ctx.rank, AN.p(T)
    local n = T.val(sp.dv.WallChunks, r)
    local width = T.val(sp.dv.WallWidth, r)
    local across = Vector(-ctx.dir.Y, ctx.dir.X)
    local w = { chunks = {}, left = T.frames(sp.dv.WallDuration) }
    for i = 0, n - 1 do
        local off = (n > 1) and (-width / 2 + width * i / (n - 1)) or 0
        local pos = T.room():GetClampedPosition(ctx.point + across * T.lu(off), 10)
        w.chunks[#w.chunks + 1] = { pos = pos, fx = T.vfx("Anivia_W_Tar", { pos = pos, track = sp.dv.WallDuration }) }
        -- enemies where the ice comes up are pushed off it, to either side
        for _, e in ipairs(T.enemiesNear(pos, T.lu(AN.CHUNK))) do
            if not e.isGrid and T.validTarget(e) then
                local side = (e.Position - ctx.point):Dot(ctx.dir) >= 0 and ctx.dir or -ctx.dir
                local push = T.isChampion(e) and sp.dv.ChampPushDistance or sp.dv.NonChampPushDistance
                if not e:IsBoss() then e.Position = T.room():GetClampedPosition(e.Position + side * T.lu(push), 10) end
            end
        end
    end
    p.walls[#p.walls + 1] = w
end
-- the ice is terrain: nothing walks through a chunk (bosses aren't held)
function AN.hold(T, e, pos)
    local d = e.Position - pos
    local len = d:Length()
    local rr = T.lu(AN.CHUNK) + (e.Size or 10)
    if len < rr then
        e.Position = pos + (len > 0.01 and d * (1 / len) or Vector(1, 0)) * rr
        if e.Velocity:Dot(d) < 0 then e.Velocity = Vector(0, 0) end
    end
end
function AN.wallTick(T, player)
    local p = AN.p(T)
    for i = #p.walls, 1, -1 do
        local w = p.walls[i]
        w.left = w.left - 1
        if w.left <= 0 then table.remove(p.walls, i)
        else
            for _, ch in ipairs(w.chunks) do
                for _, e in ipairs(T.enemiesNear(ch.pos, T.lu(AN.CHUNK) + 40)) do
                    if not e.isGrid and T.validTarget(e) and not e:IsBoss() then AN.hold(T, e, ch.pos) end
                end
                if not T.dashing() then AN.hold(T, player, ch.pos) end
            end
        end
    end
end

-- Glacial Storm: a toggle; the storm grows 200 -> 400 over GrowthTime with half-strength ticks, then hits for
-- BonusMultiplier% per tick, Ices, and slows harder and longer (refreshed every quarter second)
function AN.stormOff(T)
    local p = AN.p(T)
    local st = p.storm
    if not st then return end
    AN.stormTick(T, T.player(), true)   -- the last tick
    p.storm = nil
    T.vfxStop(st.fx); T.vfxStop(st.ring); T.vfxStop(st.full)
    T.play("sfx_Anivia_GlacialStorm_OnBuffDeactivate", 0.8)
    local s = T.state().s.R
    s.recast = nil
    T.startCd("R")
end
function AN.stormTick(T, player, final)
    local p, sp = AN.p(T), D.R
    local st = p.storm
    local r = st.rank
    local full = st.age >= T.frames(sp.dv.GrowthTime)
    local radius = full and AN.R_MAX or (200 + (AN.R_MAX - 200) * st.age / T.frames(sp.dv.GrowthTime))
    local slowEvery = full and T.frames(0.25) or T.frames(sp.dv.TickRate)
    if final or st.age % slowEvery == 0 then
        local slow = T.val(sp.dv.SlowAmount, r) / 100
        if full then slow = slow * (1 + sp.dv.AdditionalSlowPercentAtMax) end
        local sec = sp.dv.ChillDuration * (full and sp.dv.SlowDurationAtMaxMultiplier or 1)
        for _, e in ipairs(T.enemiesNear(st.pos, T.lu(radius))) do
            if not e.isGrid and T.validTarget(e) then
                T.slow(e, slow, sec)
                if full then AN.ice(T, e, sp.dv.ChillDuration) end
            end
        end
    end
    if final or st.age % T.frames(sp.dv.TickRate) == 0 then
        local amt = T.calc(sp, "TotalDamagePerSecond", r) * sp.dv.TickRate * (full and sp.dv.BonusMultiplier / 100 or 0.5)
        local c = { key = "R", sp = sp, rank = r, player = player, dir = Vector(1, 0), hits = {} }
        for _, e in ipairs(T.enemiesNear(st.pos, T.lu(radius))) do
            if not e.isGrid then T.hit(c, e, 1, { dmg = function() return amt end, dmgType = "magic" }) end
        end
    end
end

local kit = T.define("anivia", {
    base = { hp = 550, hpLvl = 92, regen = 5.5, regenLvl = 0.55, ad = 51, adLvl = 3.2, armor = 19, armorLvl = 4.1, mr = 30, mrLvl = 1.3, ms = 325, range = 600, as = 0.658, asLvl = 0.0168, windupOffset = -0.1 },
    mana = { 495, 45, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "anivia_idle1", run = "anivia_run", death = "anivia_death", runSpeed = 133.9,   -- the run clip's own speed (feet) x skin scale
        len = {
            anivia_attack1 = 1.17, anivia_attack2 = 1.17, anivia_channel = 1.03, anivia_channel_windup = 1.03,
            anivia_crit = 1.03, anivia_dance = 6.2, anivia_dance_transition = 1.13, anivia_death = 2.43,
            anivia_idle1 = 2.43, anivia_idle2 = 3, anivia_idle3 = 4.37, anivia_joke = 4.87,
            anivia_laugh = 4.37, anivia_run = 2.93, anivia_spell1 = 1.43, anivia_spell2 = 1.03,
            anivia_spell3 = 1.07, anivia_spell4 = 1.2, anivia_taunt = 5.77,
        },
        impact = { anivia_attack1 = 14, anivia_attack2 = 14, anivia_crit = 14.22 },   -- castFrame
    },
    attack = {
        anims = { "anivia_attack1", "anivia_attack2" }, crit = "anivia_crit",
        snd = { "sfx_Anivia_AniviaBasicAttack", "sfx_Anivia_AniviaBasicAttack2" },
        missile = { vfx = "Anivia_BA_Mis", speed = 1600 },
        hit = "Anivia_BA_Tar", critHit = "Anivia_BA_Crit_Tar",
    },
    greet = "vo_Anivia_Move2DStandard",
    killVo = "vo_Anivia_Laugh3DGeneral",
    -- Rebirth: fatal damage turns her into an egg for 6 s at full health with BonusResists armor and magic resist
    -- (negative early); she can't move, attack or cast. Survive it and she's reborn; die in it and she's dead.
    -- 240 s cooldown.
    passive = {
        name = "Rebirth",
        dv = { Cooldown = 240 },
        calc = {
            BonusResists = function(T, v, c) return T.breakpoints(-40, 0, { { 5, 0, 15 }, { 8, 0, 15 }, { 12, 0, 15 }, { 15, 0, 15 } }) end,
            BonusResistsTooltip = function(T, v, c) return (c("BonusResists")) * (-1) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Flash Frost: an ice chunk to 1100 at 950 (110 either side) through everything: TotalPassthroughDamage, slowed
    -- (Glacial Storm's SlowAmount) and Iced for 3 s. At the end of its range, or on the recast, it explodes (210):
    -- TotalExplosionDamage, stunned StunDuration.
    Q = {
        name = "Flash Frost", spell = "FlashFrost",
        kind = "custom",
        cd = { 11, 11, 10, 9, 8, 7, 7 }, cost = { 80, 85, 90, 95, 100, 100 }, cast = 0.25, anim = "anivia_spell4", range = AN.Q_RANGE, radius = 210, width = 110,
        snd = { cast = false, mis = false, hit = false },
        dv = { PassthroughBaseDamage = { 30, 50, 70, 90, 110, 130, 150 }, ExplosionBaseDamage = { 25, 60, 95, 130, 165, 200, 235 }, StunDuration = { 1, 1.1, 1.2, 1.3, 1.4, 1.5, 1.6 }, SlowDuration = 3 },
        calc = {
            TotalPassthroughDamage = function(T, v, c) return v("PassthroughBaseDamage") + 0.25 * T.ap() end,
            TotalExplosionDamage = function(T, v, c) return v("ExplosionBaseDamage") + 0.45 * T.ap() end,
        },
        dmg = { calc = "TotalPassthroughDamage", type = "magic" },
        fire = function(T, ctx)
            local p, sp = AN.p(T), ctx.sp
            local slow = T.val(D.R.dv.SlowAmount, T.rank("R")) / 100
            T.play("sfx_Anivia_FlashFrostSpell_OnMissileLaunch", 0.9)
            ctx.hits = {}
            local m = T.launch(ctx, { dir = ctx.dir, range = AN.Q_RANGE, speed = AN.Q_SPEED, width = sp.width, height = 80, vfx = "Anivia_Q_Mis", pierce = true,
                spec = { dmg = { calc = "TotalPassthroughDamage", type = "magic" }, vfx = { hit = "Anivia_BA_Tar" },
                    onHit = function(T, c, e)
                        T.play("sfx_Anivia_FlashFrostSpell_OnHit", 0.7)
                        if T.validTarget(e) then T.slow(e, slow, sp.dv.SlowDuration); AN.ice(T, e, AN.ICED) end
                    end } })
            m.onEnd = function(T, c, pos) AN.explode(T, c, pos) end
            p.q = m
            T.state().s.Q.recast = { left = T.frames(AN.Q_RANGE / AN.Q_SPEED + 0.5), text = "Q" }
        end,
        recast = function(T, rc)
            local m = AN.p(T).q
            T.state().s.Q.recast = nil
            if m then m.left = 0 end   -- it explodes where it is on its next step
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Crystallize: WallChunks blocks of ice (100 each) spread WallWidth across her aim at a point within 1000, for
    -- WallDuration; enemies where it rises are pushed off (120 champions, 250 the rest). Bosses walk through.
    W = {
        name = "Crystallize", spell = "Crystallize",
        kind = "custom",
        cd = 17, cost = 70, cast = 0.25, anim = "anivia_spell2", range = 1000,
        snd = { cast = "sfx_Anivia_Crystallize_OnCast", mis = false, hit = false },
        dv = { WallDuration = 5, WallWidth = { 300, 400, 500, 600, 700, 800, 900 }, WallChunks = { 3, 4, 5, 6, 7, 8, 9 }, ChampPushDistance = 120, NonChampPushDistance = 250, Effect1Amount = 5, Effect2Amount = { 400, 400, 500, 600, 700, 800, 900 } },
        fire = function(T, ctx) AN.wall(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Frostbite: a homing bolt at an enemy within 600 (1600): TotalDamage, doubled if it's Iced when it lands
    E = {
        name = "Frostbite", spell = "Frostbite",
        kind = "target",
        cd = 4, cost = 50, cast = 0.25, anim = "anivia_spell3", range = 600, speed = 1600,
        snd = { cast = "sfx_Anivia_Frostbite_OnCast", mis = false, hit = false },
        vo = "vo_Anivia_Frostbite_cast3D", voChance = 0.4,
        dv = { BaseDamage = { 30, 55, 80, 105, 130, 155, 180 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.55 * T.ap() end,
            EmpoweredDamage = function(T, v, c) return (c("TotalDamage")) * (2) end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        fire = function(T, ctx)
            T.play("sfx_Anivia_Frostbite_OnMissileLaunch", 0.8)
            ctx.hits = {}
            T.launch(ctx, { target = ctx.target, speed = ctx.sp.speed, height = 80, vfx = "Anivia_E_Mis",
                onArrive = function(T, c, t)
                    if t.isGrid then return end
                    local iced = AN.isIced(T, t)
                    T.hit(c, t, 1, { dmg = { calc = iced and "EmpoweredDamage" or "TotalDamage", type = "magic" },
                        vfx = { hit = iced and "Anivia_FrostBite_chilled_tar" or "Anivia_E_Tar" } })
                    T.play(iced and "sfx_Anivia_Frostbite_hit_emp" or "sfx_Anivia_Frostbite_OnHit", 0.9)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Glacial Storm: toggle at a point within 750 (AN.stormTick); ManaCostPerSecond while it lasts; it ends 1000
    -- from her, out of mana, or on the recast (not in its first MinCooldown second), with a last tick, and the
    -- cooldown starts then
    R = {
        name = "Glacial Storm", spell = "GlacialStorm",
        kind = "custom",
        cd = { 4, 4, 3, 2, 2, 2, 2 }, cost = 60, cast = 0.25, anim = "anivia_spell4", range = 750,
        snd = { cast = false, mis = false, hit = false },
        dv = { DamagePerSecond = { 15, 30, 45, 60, 75, 90, 105 }, BonusMultiplier = 300, ManaCostPerSecond = { 25, 35, 45, 55, 65, 75, 85 }, TickRate = 0.5, SlowAmount = { 20, 20, 30, 40, 50, 60, 70 }, ChillDuration = 1, GrowthTime = 1.5, AdditionalSlowPercentAtMax = 0.5, SlowDurationAtMaxMultiplier = 1.5, LeashWarning = 1000, LeashBreak = 1000, SlowPercentEmpoweredTT = { 15, 30, 45, 60, 75, 90, 105 }, MinCooldown = { 0, 1, 1, 1, 1, 1, 1 } },
        calc = {
            TotalDamagePerSecond = function(T, v, c) return v("DamagePerSecond") + 0.125 * T.ap() end,
            EnhancedSlow = function(T, v, c) return (v("SlowAmount")) * (((v("AdditionalSlowPercentAtMax") + 1))) end,
            EmpoweredDamagePerSecondTooltipOnly = function(T, v, c) return (c("TotalDamagePerSecond")) * (3) end,
        },
        dmg = { calc = "TotalDamagePerSecond", type = "magic" },
        fire = function(T, ctx)
            local p, K = AN.p(T), T.state()
            local pos = ctx.point
            T.play("sfx_Anivia_GlacialStorm_buffactivate", 0.9)
            p.storm = { pos = pos, rank = ctx.rank, age = 0, pay = 0,
                        fx = T.vfx("Anivia_R_cryostorm_01", { pos = pos, track = 1e6 }),
                        ring = T.vfx("Anivia_R_AOE_Green", { pos = pos, track = 1e6 }) }
            K.s.R.recast = { left = 1e9, text = "R" }
            K.s.R.cd = 0
        end,
        recast = function(T, rc)
            local st = AN.p(T).storm
            if st and st.age < T.frames(T.val(D.R.dv.MinCooldown, T.rank("R"))) then return false end
            AN.stormOff(T)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "eggCd" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { iced = {}, walls = {}, eggCd = 0 } end,
        onLethal = function(T, player)
            local p = AN.p(T)
            if p.egg then
                T.vfxStop(p.egg)
                p.egg = nil
                T.endChannel("dead")
                return false
            end
            if p.eggCd > 0 then return false end
            p.eggCd = T.frames(D.passive.dv.Cooldown)
            local res = T.calc(D.passive, "BonusResists", 1)
            T.endChannel("egg")
            p.egg = T.vfx("Anivia_EggTimer", { model = true, track = AN.EGG })
            T.play("sfx_Anivia_Rebirth_OnBuffActivate", 1)
            T.buff("egg", { armor = res, mr = res, seconds = AN.EGG })
            T.H.hp = T.maxHp()
            T.stopMoving()
            T.channel{ key = "egg", seconds = AN.EGG, lock = true, anim = "anivia_channel",
                onEnd = function(T, ch, reason)
                    if reason then return end
                    local q = AN.p(T)
                    T.vfxStop(q.egg); q.egg = nil
                    T.endBuff("egg")
                    T.vfx("Anivia_Rebirth", { model = true })
                    T.play("sfx_Anivia_Rebirth_cast", 1)
                end }
            return true
        end,
        noAttack = function(T) local K = T.state(); return K ~= nil and K.p.egg ~= nil end,
        ghost = function(T) local K = T.state(); return K ~= nil and K.p.egg ~= nil end,
        modelScale = function(T) local K = T.state(); if K and K.p.egg then return AN.EGG_SCALE end end,
        tick = function(T, player)
            local p = AN.p(T)
            if p.eggCd > 0 then p.eggCd = p.eggCd - 1 end
            if p.egg then T.stopMoving(); player.Velocity = Vector(0, 0) end
            for h, c in pairs(p.iced) do
                if T.frame() >= c.till or not c.e:Exists() then T.vfxStop(c.fx); p.iced[h] = nil end
            end
            AN.wallTick(T, player)
            local st = p.storm
            if st then
                if player.Position:Distance(st.pos) > T.lu(D.R.dv.LeashBreak) then AN.stormOff(T); return end
                if st.age % T.frames(1) == 0 and st.age > 0 then
                    if not T.spend(T.val(D.R.dv.ManaCostPerSecond, st.rank)) then AN.stormOff(T); return end
                end
                AN.stormTick(T, player, false)
                if st.age == T.frames(D.R.dv.GrowthTime) then
                    st.full = T.vfx("Anivia_R_Full", { pos = st.pos, track = 1e6 })
                    T.play("sfx_Anivia_GlacialStorm_max", 0.8)
                end
                st.age = st.age + 1
            end
        end,
        newRoom = function(T)
            local p = AN.p(T)
            p.iced, p.walls, p.q = {}, {}, nil
            if p.storm then p.storm = nil; T.state().s.R.recast = nil; T.startCd("R") end
        end,
    },
}) D = kit.def
