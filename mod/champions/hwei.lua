-- Hwei. Numbers from ../reference/league/hwei (scripts/champ_info.py hwei), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local HW = {}
HW.SIGN_DELAY = 0.85                 -- wiki: the signature goes off 0.85 s after
HW.SIGN_RADIUS = 225                 -- HweiSignature castRadius
HW.QE_COUNT, HW.QE_GAP, HW.QE_DELAY = 7, 0.2, 0.6   -- wiki: 7 eruptions 0.2 s apart, 0.6 s after the cast
HW.QE_RADIUS = 125                   -- each eruption and its lava (the bins give 225 across)
HW.LAVA_TICK = 0.25                  -- wiki
HW.WQ_LEN = 1200                     -- HweiWQ castRange
HW.WE_LIGHTS = 3                     -- wiki: three lights
HW.EE_RADIUS = 170                   -- Width 320 x Depth 340: a circle of about that
HW.R_RADIUS0, HW.R_RADIUS1 = 150, 400   -- HweiR castRadius growing to castRadiusSecondary
HW.R_TICK, HW.R_MAX_STACKS = 0.25, 12   -- wiki
HW.MOODS = { Q = "q", W = "w", E = "e" }

function HW.p(T) return T.state().p end

-- Moods: Q/W/E put him in a subject (nothing spent); then Q/W/E paint that subject's three spells, each costing the
-- subject's mana and starting its cooldown, and R washes the brush (out of the mood for free)
function HW.setMood(T, m)
    local p, K = HW.p(T), T.state()
    local old = p.mood
    p.mood = m
    T.vfxStop(p.moodFx)
    p.moodFx = nil
    if m then
        local r = T.rank(m)
        for _, k in ipairs({ "Q", "W", "E" }) do
            local sp = HW.SUB[m .. k]
            sp.cost, sp.cd = T.val(sp.costT, r), T.val(sp.cdT, r)
            D[k] = sp
            K.s[k].cd = 0
        end
        D.R = HW.WASH
        K.s.R.cd = 0
        D.ranks = { free = { Q = true, W = true, E = true, R = true } }
        p.moodFx = T.vfx("Hwei_" .. m .. "_Ink_Primed", { model = true, track = 1e6 })
    else
        D.Q, D.W, D.E, D.R = HW.BASE.Q, HW.BASE.W, HW.BASE.E, HW.BASE.R
        D.ranks = nil
        for _, k in ipairs({ "Q", "W", "E", "R" }) do K.s[k].cd = p.cd[k] end
        if old then T.vfx("Hwei_" .. old .. "_Ink_Trail", { model = true }) end
    end
end

-- Signature of the Visionary: an ability marks (4 s); another ability on the mark sets it off under them 0.85 s
-- later (TotalDamage, 225). Not in the same cast that marked them.
-- Stirring Lights: the next 3 attacks or ability hits deal OnHitDamage more and give back OnHitManaRestore
function HW.light(T, player, e)
    local p = HW.p(T)
    if p.lights <= 0 or T.frame() >= p.lightsTill then return end
    p.lights = p.lights - 1
    local sp, r = HW.SUB.WE, p.lightsRank
    T.damage(player, e, T.calc(sp, "OnHitDamage", r), "magic")
    T.restoreMana(T.val(sp.dv.OnHitManaRestore, r))
    T.vfx("Hwei_W_E_Empowered_tar", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Hwei_HweiWE_empowered_damage_hit", 0.7)
    if p.lights == 0 then HW.lightsOff(T) end
end
function HW.lightsOff(T)
    local p = HW.p(T)
    p.lights = 0
    T.vfxStop(p.lightsFx); p.lightsFx = nil
    T.play("sfx_Hwei_HweiWEBuffCounter_OnBuffDeactivate", 0.5)
end
function HW.spellHit(T, ctx, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p, player = HW.p(T), ctx.player
    if not ctx.lit then ctx.lit = true; HW.light(T, player, e) end
    local h = GetPtrHash(e)
    ctx.marked = ctx.marked or {}
    local m = p.marks[h]
    if m and T.frame() < m.till and not ctx.marked[h] then
        p.marks[h] = nil
        T.vfxStop(m.fx)
        T.play("sfx_Hwei_HweiP_explosion_warning_buffactivate", 0.6)
        p.signs[#p.signs + 1] = { pos = e.Position, left = T.frames(HW.SIGN_DELAY),
                                  fx = T.vfx("Hwei_Passive_Detonate_Warning", { pos = e.Position, track = HW.SIGN_DELAY }) }
    elseif not m or T.frame() >= m.till then
        if m then T.vfxStop(m.fx) end
        ctx.marked[h] = true
        T.play("sfx_Hwei_HweiP_mark_buffactivate", 0.4)
        p.marks[h] = { e = e, till = T.frame() + T.frames(D.passive.dv.Duration),
                       fx = T.vfx("Hwei_Passive_Tar", { follow = e, height = T.midHeight(e), track = D.passive.dv.Duration }) }
    end
end

-- the zones and timers of the paintings, ticked every frame
function HW.tick(T, player)
    local p = HW.p(T)
    -- signatures going off
    for i = #p.signs, 1, -1 do
        local s = p.signs[i]
        s.left = s.left - 1
        if s.left <= 0 then
            table.remove(p.signs, i)
            T.vfx("Hwei_Passive_Explosion", { pos = s.pos })
            T.play("sfx_Hwei_HweiP_explosion_buffactivate", 0.8)
            local dmg = T.calc(D.passive, "TotalDamage", 1)
            for _, e in ipairs(T.enemiesNear(s.pos, T.lu(HW.SIGN_RADIUS))) do
                if not e.isGrid then T.damage(player, e, dmg, "magic") end
            end
        end
    end
    for h, m in pairs(p.marks) do
        if T.frame() >= m.till or not m.e:Exists() then p.marks[h] = nil end
    end
    if p.lights > 0 and T.frame() >= p.lightsTill then HW.lightsOff(T) end
    -- timed things (bolts, eruptions, jaws, eyes): each runs its own step until it says it's done
    for i = #p.jobs, 1, -1 do
        local j = p.jobs[i]
        j.age = j.age + 1
        if j.step(T, player, j) then table.remove(p.jobs, i) end
    end
end
function HW.job(T, step, o)
    local p = HW.p(T)
    o = o or {}
    o.age, o.step = 0, step
    p.jobs[#p.jobs + 1] = o
    return o
end

-- Molten Fissure: one eruption and its lava pool
function HW.erupt(T, player, ctx, pos)
    local sp, r = ctx.sp, ctx.rank
    T.vfx("Hwei_Q_E_Tar", { pos = pos })
    T.play("sfx_Hwei_HweiQE_lava_explode", 0.5)
    for _, e in ipairs(T.enemiesNear(pos, T.lu(HW.QE_RADIUS))) do
        if not e.isGrid then T.hit(ctx, e, 1, { dmg = { calc = "Damage", type = "magic" } }) end
    end
    local dps = T.calc(sp, "DamagePerSecond", r)
    local slow = sp.dv.SlowPercent / 100
    HW.job(T, function(T, player, j)
        if j.age % T.frames(HW.LAVA_TICK) == 0 then
            for _, e in ipairs(T.enemiesNear(pos, T.lu(HW.QE_RADIUS))) do
                if not e.isGrid then
                    T.damage(player, e, dps * HW.LAVA_TICK, "magic")
                    if T.validTarget(e) then T.slow(e, slow, HW.LAVA_TICK + 0.1) end
                end
            end
        end
        return j.age >= T.frames(sp.dv.Duration)
    end, { fx = T.vfx("Hwei_Q_E_Lava", { pos = pos, track = sp.dv.Duration }) })
end

-- Spiraling Despair: the aura on the enemy it struck
function HW.despair(T, player, ctx, t)
    local sp, r = ctx.sp, ctx.rank
    T.play("sfx_Hwei_HweiR_OnHit", 0.9)
    T.play("sfx_Hwei_HweiR_AoE_grow_buffactivate", 0.7)
    local fx = T.vfx("Hwei_R_AOE_Grow", { follow = t, track = sp.dv.Duration })
    local stacks = {}
    local last = t.Position
    HW.job(T, function(T, player, j)
        local alive = t:Exists() and not t:IsDead()
        if alive then last = t.Position end
        local frac = math.min(1, j.age / T.frames(sp.dv.Duration))
        local radius = T.lu(HW.R_RADIUS0 + (HW.R_RADIUS1 - HW.R_RADIUS0) * frac)
        if alive and j.age % T.frames(HW.R_TICK) == 0 then
            local dmg = T.calc(sp, "DamageOverTime", r) * HW.R_TICK
            for _, e in ipairs(T.enemiesNear(last, radius)) do
                if not e.isGrid and T.validTarget(e) then
                    T.damage(player, e, dmg, "magic")
                    local h = GetPtrHash(e)
                    stacks[h] = math.min(HW.R_MAX_STACKS, (stacks[h] or 0) + 1)
                    T.slow(e, math.min(0.99, stacks[h] * sp.dv.SlowPercentPerStack / 100), sp.dv.SlowDuration)
                    if stacks[h] == 1 then T.vfx("Hwei_R_Slow", { follow = e, track = sp.dv.Duration }) end
                end
            end
        end
        if alive and j.age < T.frames(sp.dv.Duration) then return false end
        T.vfxStop(fx)
        T.vfx("Hwei_R_AOE_Shatter", { pos = last })
        T.play("sfx_Hwei_HweiR_AoE_shatter_buffactivate", 1)
        ctx.hits = {}
        for _, e in ipairs(T.enemiesNear(last, radius)) do
            if not e.isGrid then T.hit(ctx, e, 1, { dmg = { calc = "Damage", type = "magic" } }) end
        end
        return true
    end)
end

-- the nine paintings and the Wash Brush (HW.setMood puts them on Q/W/E/R). Numbers: the HweiQ/W/E children.
local QCD, QCOST = { 10, 10, 9, 8, 7, 6, 6 }, { 80, 90, 100, 110, 120, 120 }
local WCD, WCOST = { 18, 18, 17.5, 17, 16.5, 16, 16 }, { 90, 95, 100, 105, 110, 110 }
local ECD, ECOST = { 13, 13, 12.5, 12, 11.5, 11, 11 }, { 50, 55, 60, 65, 70, 70 }
HW.SUB = {
    -- Devastating Fire: a fireball to 800 at 2000 that bursts on the first enemy (or at the end), 175 around:
    -- Damage + BonusDamage% max health (250 cap on monsters)
    QQ = {
        name = "Devastating Fire", spell = "HweiQQ", subject = "Q", painting = true,
        kind = "custom", cdT = QCD, costT = QCOST, cast = 0.25, anim = "spell1q", range = 800, width = 70,
        snd = { cast = "sfx_Hwei_HweiQQ_OnCast", mis = false, hit = false },
        vo = "vo_Hwei_HweiQQ_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 20, 50, 80, 110, 140, 170, 200 }, Radius = 175, BonusDamage = { 2, 3, 4, 5, 6, 7, 8 }, MaxBonusDamage = 250 },
        calc = { Damage = function(T, v, c) return v("BaseDamage") + 0.8 * T.ap() end },
        fire = function(T, ctx)
            local sp = ctx.sp
            T.vfx("Hwei_Q_Shared_Cas", { model = true })
            T.play("sfx_Hwei_HweiQQ_OnMissileLaunch", 0.8)
            ctx.hits = {}
            local function boom(T, c, pos)
                T.vfx("Hwei_Q_Q_explosion", { pos = pos })
                T.play("sfx_Hwei_HweiQQ_explosion", 0.9)
                for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.dv.Radius))) do
                    if not e.isGrid then
                        T.hit(c, e, 1, { dmg = { calc = "Damage", type = "magic", maxHp = T.val(sp.dv.BonusDamage, c.rank) / 100, maxHpCap = sp.dv.MaxBonusDamage },
                                         vfx = { hit = "Hwei_Q_Q_Tar" } })
                    end
                end
            end
            local m = T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = 2000, width = sp.width, height = 60, vfx = "Hwei_Q_Q_mis",
                onArrive = function(T, c, e) boom(T, c, e.Position) end })
            m.onEnd = boom
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Severing Bolt: lightning on a point within 1900 after 1 s, 225 around: Damage; alone or held in place, up to
    -- BonusDamageMult times as much by missing health (the extra capped at 300 on monsters)
    QW = {
        name = "Severing Bolt", spell = "HweiQW", subject = "Q", painting = true,
        kind = "custom", cdT = QCD, costT = QCOST, cast = 0.5, anim = "spell1w", range = 1900,
        snd = { cast = "sfx_Hwei_HweiQW_OnCast", mis = false, hit = false },
        dv = { BaseDamage = { 35, 60, 85, 110, 135, 160, 185 }, Delay = 1, Radius = 225, BonusDamageMult = { 1.625, 2, 2.375, 2.75, 3.125, 3.5, 3.875 } },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 0.3 * T.ap() end,
            BonusDamage = function(T, v, c) return c("Damage") * v("BonusDamageMult") end,
        },
        fire = function(T, ctx)
            local sp, pos = ctx.sp, ctx.point
            T.vfx("Hwei_Q_Shared_Cas", { model = true })
            T.vfx("Hwei_Q_W_warning", { pos = pos, track = sp.dv.Delay })
            T.play("sfx_Hwei_HweiQW_AoE_warning", 0.7)
            HW.job(T, function(T, player, j)
                if j.age < T.frames(sp.dv.Delay) then return false end
                T.vfx("Hwei_Q_W_AoE", { pos = pos })
                T.play("sfx_Hwei_HweiQW_AoE_explode", 1)
                ctx.hits = {}
                local list = {}
                for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.dv.Radius))) do if not e.isGrid then list[#list + 1] = e end end
                for _, e in ipairs(list) do
                    local held = e:HasEntityFlags(EntityFlag.FLAG_FREEZE) or e:HasEntityFlags(EntityFlag.FLAG_MIDAS_FREEZE)
                    T.hit(ctx, e, 1, { dmg = function(T, rank, c, en)
                            local base = T.calc(sp, "Damage", rank)
                            if #list > 1 and not held then return base end
                            local missing = 1 - en.HitPoints / math.max(1, en.MaxHitPoints)
                            local extra = base * (T.val(sp.dv.BonusDamageMult, rank) - 1) * missing
                            if not T.isChampion(en) then extra = math.min(extra, 300) end
                            return base + extra
                        end, dmgType = "magic", vfx = { hit = "Hwei_Q_W_Tar" } })
                end
                return true
            end)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Molten Fissure: a path to 1200; 0.6 s on, 7 eruptions 0.2 s apart along it (Damage, each enemy once), each
    -- leaving lava for Duration: DamagePerSecond, slowed SlowPercent
    QE = {
        name = "Molten Fissure", spell = "HweiQE", subject = "Q", painting = true,
        kind = "custom", cdT = QCD, costT = QCOST, cast = 0.35, anim = "spell1e", range = 1200,
        snd = { cast = "sfx_Hwei_HweiQE_OnCast", mis = false, hit = false },
        vo = "vo_Hwei_HweiQE_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 5, 20, 35, 50, 65, 80, 95 }, BaseDPS = { 5, 20, 35, 50, 65, 80, 95 }, Duration = 2.5, Radius = 225, SlowPercent = 35 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 0.3 * T.ap() end,
            DamagePerSecond = function(T, v, c) return v("BaseDPS") + 0.24 * T.ap() end,
        },
        fire = function(T, ctx)
            local from, dir = ctx.player.Position, ctx.dir
            local len = T.lu(ctx.sp.range)
            T.vfx("Hwei_Q_Shared_Cas", { model = true })
            T.vfx("Hwei_Q_E_Tell_Mis", { pos = from, dir = dir, track = HW.QE_DELAY })
            T.play("sfx_Hwei_HweiQETell_OnMissileLaunch", 0.7)
            ctx.hits = {}
            local n = 0
            HW.job(T, function(T, player, j)
                local t = j.age - T.frames(HW.QE_DELAY)
                if t < 0 or t % T.frames(HW.QE_GAP) ~= 0 then return false end
                n = n + 1
                local pos = from + dir * (len * (n - 0.5) / HW.QE_COUNT)
                if T.room():IsPositionInRoom(pos, 0) then HW.erupt(T, player, ctx, pos) end
                return n >= HW.QE_COUNT
            end)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Fleeting Current: a current 1200 long and 300 wide for AreaDuration; inside it he's MoveSpeed faster
    WQ = {
        name = "Fleeting Current", spell = "HweiWQ", subject = "W", painting = true,
        kind = "custom", cdT = WCD, costT = WCOST, cast = 0.25, castMove = 0, anim = "spell2q_torunfast", range = 1200,
        snd = { cast = "sfx_Hwei_HweiWQ_OnCast", mis = false, hit = false },
        vo = "vo_Hwei_HweiWQ_cast3D", voChance = 0.3,
        dv = { BaseMoveSpeed = { 27.5, 30, 32.5, 35, 37.5, 40, 42.5 }, AreaWidth = 300, AreaDuration = { 3.5, 4, 4.5, 5, 5.5, 6, 6.5 } },
        calc = { MoveSpeed = function(T, v, c) return (v("BaseMoveSpeed") + 0.03 * T.ap()) * 0.01 end },
        pct = { MoveSpeed = true },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local from, dir = ctx.player.Position, ctx.dir
            local sec = T.val(sp.dv.AreaDuration, r)
            T.vfx("Hwei_W_Shared_Cas", { model = true })
            T.play("sfx_Hwei_HweiWQ_OnMissileLaunch", 0.7)
            local fx = {}
            for i = 0, 3 do fx[#fx + 1] = T.vfx("Hwei_W_Q_Trail", { pos = from + dir * T.lu(HW.WQ_LEN * (i + 0.5) / 4), dir = dir, track = sec }) end
            local half = T.lu(sp.dv.AreaWidth / 2)
            HW.job(T, function(T, player, j)
                local rel = player.Position - from
                local along = rel:Dot(dir)
                local side = math.abs(rel.X * dir.Y - rel.Y * dir.X)
                if along >= 0 and along <= T.lu(HW.WQ_LEN) and side <= half then
                    if not T.hasBuff("current") then
                        T.vfx("Hwei_W_Q_Speedbuff", { model = true, track = 0.5 })
                        T.play("sfx_Hwei_HweiWQMoveSpeed_OnBuffActivate", 0.5)
                    end
                    T.buff("current", { ms = T.calc(sp, "MoveSpeed", r), seconds = 0.5 })
                end
                return j.age >= T.frames(sec)
            end)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Pool of Reflection: a pool of 350 within 650 for 3 s; inside, a shield of half ShieldAmount that grows to it
    -- over 3 s (held while he stays, then 1 s more)
    WW = {
        name = "Pool of Reflection", spell = "HweiWW", subject = "W", painting = true,
        kind = "custom", cdT = WCD, costT = WCOST, cast = 0.3, anim = "spell2w", range = 650,
        snd = { cast = "sfx_Hwei_HweiWW_OnCast", mis = false, hit = false },
        vo = "vo_Hwei_HweiWW_cast3D", voChance = 0.3,
        dv = { AreaDuration = 3, ShieldAmountBase = { 60, 100, 140, 180, 220, 260, 300 }, ShieldAPRatio = 0.6, ShieldDuration = 1, SecsToFullStack = 3, ZoneRadius = 350 },
        calc = {
            ShieldAmount = function(T, v, c) return v("ShieldAmountBase") + v("ShieldAPRatio") * T.ap() end,
            StartShieldAmount = function(T, v, c) return c("ShieldAmount") * 0.5 end,
        },
        fire = function(T, ctx)
            local sp, r, pos = ctx.sp, ctx.rank, ctx.point
            local cap, start = T.calc(sp, "ShieldAmount", r), T.calc(sp, "StartShieldAmount", r)
            T.vfx("Hwei_W_Shared_Cas", { model = true })
            T.play("sfx_Hwei_HweiWW_AoE_buffactivate", 0.7)
            local sh, given, fx
            HW.job(T, function(T, player, j)
                if player.Position:Distance(pos) <= T.lu(sp.dv.ZoneRadius) then
                    if not sh or sh.left <= 0 then
                        sh, given = T.shield(start, sp.dv.ShieldDuration), start
                        fx = T.vfx("Hwei_W_W_Shield", { model = true, track = sp.dv.AreaDuration + sp.dv.ShieldDuration })
                        T.play("sfx_Hwei_HweiWWShield_OnBuffActivate", 0.6)
                    end
                    sh.left = T.frames(sp.dv.ShieldDuration)
                    if given < cap then
                        local add = math.min(cap - given, (cap - start) / T.frames(sp.dv.SecsToFullStack))
                        given = given + add
                        sh.amount = sh.amount + add
                        T.H.shield = T.H.shield + add
                    end
                end
                return j.age >= T.frames(sp.dv.AreaDuration)
            end, { fx = T.vfx("Hwei_W_W_AoE", { pos = pos, track = sp.dv.AreaDuration }) })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Stirring Lights: his next 3 attacks or ability hits within 9 s deal OnHitDamage more and give back
    -- OnHitManaRestore (HW.light)
    WE = {
        name = "Stirring Lights", spell = "HweiWE", subject = "W", painting = true,
        kind = "self", cdT = WCD, costT = WCOST, cast = 0.25, anim = "spell2e",
        snd = { cast = "sfx_Hwei_HweiWE_OnCast", mis = false, hit = false },
        dv = { BaseOnHitDamage = { 10, 20, 30, 40, 50, 60, 70 }, Duration = 9, OnHitManaRestore = { 40, 45, 50, 55, 60, 65, 70 } },
        calc = { OnHitDamage = function(T, v, c) return v("BaseOnHitDamage") + 0.15 * T.ap() end },
        fire = function(T, ctx)
            local p, sp = HW.p(T), ctx.sp
            T.vfxStop(p.lightsFx)
            p.lights, p.lightsRank, p.lightsTill = HW.WE_LIGHTS, ctx.rank, T.frame() + T.frames(sp.dv.Duration)
            p.lightsFx = T.vfx("Hwei_W_E_Buff", { model = true, track = sp.dv.Duration })
            T.play("sfx_Hwei_HweiWEBuffCounter_OnBuffActivate", 0.6)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Grim Visage: a face to 1100 at 1300 into the first enemy: Damage, fleeing FleeDuration and slowed 70% (up to
    -- 99% the farther it flew) as long
    EQ = {
        name = "Grim Visage", spell = "HweiEQ", subject = "E", painting = true,
        kind = "custom", cdT = ECD, costT = ECOST, cast = 0.25, anim = "spell3w", range = 1100, width = 70,
        snd = { cast = "sfx_Hwei_HweiEQ_OnCast", mis = false, hit = false },
        vo = "vo_Hwei_HweiEQ_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 30, 70, 110, 150, 190, 230, 270 }, FleeDuration = { 0.875, 1, 1.125, 1.25, 1.375, 1.5, 1.625 }, MaxSlow = 99, MinSlow = 70 },
        calc = { Damage = function(T, v, c) return v("BaseDamage") + 0.65 * T.ap() end },
        fire = function(T, ctx)
            local sp, from = ctx.sp, ctx.player.Position
            T.vfx("Hwei_E_Shared_Cas", { model = true })
            T.play("sfx_Hwei_HweiEQ_OnMissileLaunch", 0.8)
            ctx.hits = {}
            local m = T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = 1300, width = sp.width, height = 60, vfx = "Hwei_E_Q_Mis",
                onArrive = function(T, c, e)
                    T.vfx("Hwei_E_Q_Mis_End", { pos = e.Position })
                    T.play("sfx_Hwei_HweiEQ_OnHit", 0.9)
                    T.hit(c, e, 1, { dmg = { calc = "Damage", type = "magic" } })
                    if T.validTarget(e) then
                        local sec = T.val(sp.dv.FleeDuration, c.rank)
                        local far = math.min(1, e.Position:Distance(from) / T.lu(sp.range))
                        T.fear(e, sec)
                        T.slow(e, (sp.dv.MinSlow + (sp.dv.MaxSlow - sp.dv.MinSlow) * far) / 100, sec)
                    end
                end })
            m.onEnd = function(T, c, pos) T.vfx("Hwei_E_Q_Mis_End", { pos = pos }) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Gaze of the Abyss: an eye on a point within 900; after 0.65 s it stares (350) for up to 3 s, locks onto the
    -- nearest enemy (champions first) and 0.3 s later fires at them: Damage, rooted RootDuration
    EW = {
        name = "Gaze of the Abyss", spell = "HweiEW", subject = "E", painting = true,
        kind = "custom", cdT = ECD, costT = ECOST, cast = 0.25, anim = "spell3w", range = 900,
        snd = { cast = "sfx_Hwei_HweiEW_OnCast", mis = false, hit = false },
        dv = { StareRadius = 350, SetupDelay = 0.65, RootDuration = { 1, 1.2, 1.4, 1.6, 1.8, 2, 2.2 }, BaseDamage = { 30, 70, 110, 150, 190, 230, 270 }, FireDelay = 0.3, StareDuration = 3 },
        calc = { Damage = function(T, v, c) return v("BaseDamage") + 0.65 * T.ap() end },
        fire = function(T, ctx)
            local sp, pos = ctx.sp, ctx.point
            T.vfx("Hwei_E_Shared_Cas", { model = true })
            T.play("sfx_Hwei_HweiEW_AoE_buffactivate", 0.6)
            local eye = T.vfx("Hwei_E_W_Ground", { pos = pos, track = sp.dv.SetupDelay + sp.dv.StareDuration })
            local ring
            local target, lockedAt
            HW.job(T, function(T, player, j)
                local setup = T.frames(sp.dv.SetupDelay)
                if j.age < setup then return false end
                if j.age == setup then ring = T.vfx("Hwei_E_W_Search_Ring", { pos = pos, track = sp.dv.StareDuration }) end
                if not target then
                    local best, bestD
                    for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.dv.StareRadius))) do
                        if not e.isGrid and T.validTarget(e) then
                            local d = e.Position:Distance(pos) - (T.isChampion(e) and 1e4 or 0)
                            if not bestD or d < bestD then best, bestD = e, d end
                        end
                    end
                    if best then
                        target, lockedAt = best, j.age
                        T.vfx("Hwei_E_W_stare", { follow = best, height = T.midHeight(best), track = sp.dv.FireDelay + 0.5 })
                        T.play("sfx_Hwei_HweiEW_target_warning", 0.7)
                    elseif j.age >= setup + T.frames(sp.dv.StareDuration) then
                        T.vfxStop(eye); T.vfxStop(ring)
                        T.vfx("Hwei_E_W_Fizzle", { pos = pos })
                        T.play("sfx_Hwei_HweiEW_AoE_buffdeactivate", 0.5)
                        return true
                    end
                    return false
                end
                if j.age < lockedAt + T.frames(sp.dv.FireDelay) then return false end
                T.vfxStop(eye); T.vfxStop(ring)
                if not T.validTarget(target) then return true end
                T.play("sfx_Hwei_HweiEW_OnMissileLaunch", 0.8)
                ctx.hits = {}
                T.launch(ctx, { from = pos, target = target, speed = 1700, height = 60, vfx = "Hwei_E_W_mis",
                    onArrive = function(T, c, e)
                        T.play("sfx_Hwei_HweiEW_hit", 0.9)
                        T.vo("vo_Hwei_Spell3DEWRoot", 0.3)
                        T.hit(c, e, 1, { dmg = { calc = "Damage", type = "magic" }, vfx = { hit = "Hwei_E_W_tar" } })
                        if T.validTarget(e) then T.root(e, T.val(sp.dv.RootDuration, c.rank)) end
                    end })
                return true
            end)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Crushing Maw: jaws on a point within 800 that snap 0.6 s later (about 170 around): Damage, dragged to the
    -- middle (bosses hold), slowed SlowAmount% decaying over 1.25 s
    EE = {
        name = "Crushing Maw", spell = "HweiEE", subject = "E", painting = true,
        kind = "custom", cdT = ECD, costT = ECOST, cast = 0.35, anim = "spell3e", range = 800,
        snd = { cast = "sfx_Hwei_HweiEE_OnCast", mis = false, hit = false },
        vo = "vo_Hwei_HweiEE_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 30, 70, 110, 150, 190, 230, 270 }, Delay = 0.6, Width = 320, Depth = 340, SlowAmount = { 32.5, 40, 47.5, 55, 62.5, 70, 77.5 } },
        calc = { Damage = function(T, v, c) return v("BaseDamage") + 0.65 * T.ap() end },
        fire = function(T, ctx)
            local sp, pos = ctx.sp, ctx.point
            T.vfx("Hwei_E_Shared_Cas", { model = true })
            T.vfx("Hwei_E_E_Hand", { pos = pos, dir = ctx.dir, track = sp.dv.Delay })
            T.play("sfx_Hwei_HweiEE_AoE_buffactivate", 0.7)
            HW.job(T, function(T, player, j)
                if j.age < T.frames(sp.dv.Delay) then return false end
                ctx.hits = {}
                local any = false
                for _, e in ipairs(T.enemiesNear(pos, T.lu(HW.EE_RADIUS))) do
                    if not e.isGrid then
                        T.hit(ctx, e, 1, { dmg = { calc = "Damage", type = "magic" }, vfx = { hit = "Hwei_E_E_tar" } })
                        if T.validTarget(e) then
                            if not e:IsBoss() then e.Position = T.room():GetClampedPosition(pos, 10) end
                            T.slow(e, T.val(sp.dv.SlowAmount, ctx.rank) / 200, 1.25)   -- decaying: about half on average
                        end
                        any = true
                    end
                end
                if any then T.play("sfx_Hwei_HweiEE_hit", 0.9) end
                return true
            end)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
}
-- Wash Brush: out of the mood, nothing spent
HW.WASH = {
    name = "Wash Brush", spell = "HweiWashBrush", kind = "self", cost = 0, cd = 0, cast = 0, anim = "washbrush",
    snd = { cast = "sfx_Hwei_HweiWashBrush_cast", mis = false, hit = false },
    fire = function(T, ctx) HW.setMood(T, nil) end,
    tip = "Hwei washes his brush, leaving his current subject without spending its cost or cooldown.",
}

local kit = T.define("hwei", {
    base = { hp = 580, hpLvl = 109, regen = 5.5, regenLvl = 0.55, ad = 54, adLvl = 3.3, armor = 21, armorLvl = 4.7, mr = 30, mrLvl = 1.3, ms = 330, range = 550, as = 0.69, asLvl = 0.025, windupOffset = -0.1 },
    mana = { 480, 30, 1.5, 0.15 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle_base", run = "runfast", death = "death", runSpeed = 491.5,   -- the run clip's own speed (feet) x skin scale
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            activationerunslow = 0.97, additivepalettebuffbone = 3.37, attack01 = 3.7, attack01_torunslow = 1.97,
            attack02 = 3.7, attack02_torunslow = 1.97, channel = 1.17, dance_intro = 0.43,
            dance_look = 2.5, dance_loop_1 = 1.03, dance_loop_2 = 1.73, death = 2.8,
            idle1_toidlevar1 = 1.6, idle1_torunfast = 1.1, idle_base = 3.03, idle_q = 3.03,
            idle_torunslow = 2.23, idle_torunslow2 = 2.1, idle_varsitting_inandout = 4.37, idle_varsitting_loop = 6.03,
            idleactivatione = 1.2, idleactivationq = 1.5, idleactivationw = 1.53, idlee = 2.2,
            idlee_torunslowe = 2.1, idlein = 2.2, idleine = 1.7, idleinq = 1.73,
            idleinw = 1.7, idleq_torunslowq = 2.1, idlevar1_loop = 2.6, idlevar1_toidle1 = 7.03,
            idlew = 3.03, idlew_torunsloww = 2.1, joke_0 = 5.03, knockup = 1.03,
            laugh = 4.37, recall = 8.67, recall_winddown = 2.37, respawn = 4.7,
            runfast = 2, runfast_e = 2.03, runfast_q = 2.03, runfast_toidlebase = 1.7,
            runfast_torunslow = 1.07, runfast_w = 2.03, runslow = 1, runslow_toidle = 3.4,
            runslowe = 1.03, runslowq = 1.03, runsloww = 1.03, spell1_act_torunslowq = 2.03,
            spell1e = 3.8, spell1e_torunslow = 2.8, spell1q = 3.7, spell1q_torunslowq = 2.97,
            spell1w = 2.37, spell1w_torun = 1.87, spell1w_torun_fast = 1.87, spell2_act_torunsloww = 2.1,
            spell2e = 1.77, spell2e_torunslow = 1.97, spell2q_torunfast = 2.63, spell2w = 2.27,
            spell3e = 2.7, spell3e_torunslow = 2, spell3w = 1.3, spell3wtorun = 1.07,
            spell4_alex = 3.37, spell4_torun = 3.37, spell4_torun_neg180 = 3.23, spell4_torun_pos180 = 3.2,
            stun = 1, taunt = 6.03, washbrush = 2.03, washbrush_torunfast = 2.03,
            washbrush_torunslow = 1.97,
        },
        impact = { attack01 = 7, attack02 = 10.5 },   -- castFrame
    },
    attack = {
        anims = { "attack01", "attack02" }, crit = "attack01",
        snd = { "sfx_Hwei_HweiBasicAttack", "sfx_Hwei_HweiBasicAttack2" },
        missile = { vfx = "Hwei_BA_mis", speed = 2800 },
        hit = "Hwei_BA_tar_1", critHit = "Hwei_BA_tar_1",
    },
    greet = "vo_Hwei_FirstEncounter3DGeneral",
    killVo = "vo_Hwei_Kill3DGeneral",
    -- Signature of the Visionary: HW.spellHit marks; a second ability on the mark sets off the signature
    passive = {
        name = "Signature of the Visionary",
        dv = { Duration = 4 },
        calc = {
            TotalDamage = function(T, v, c) return T.byLevel(40, 285) + 0.35 * T.ap() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Subject: Disaster / Serenity / Torment: on press, into the mood (nothing spent); Q/W/E then paint its
    -- spells (HW.SUB) with this subject's cost, cooldown and rank, and R washes the brush
    Q = {
        name = "Subject: Disaster", spell = "HweiQ",
        kind = "self",
        cd = 0, cost = 0, cast = 0, anim = "idleactivationq",
        snd = { cast = "sfx_Hwei_HweiQ_cast", mis = false, hit = false },
        dv = { Tooltip_QQBaseDamage = { 20, 50, 80, 110, 140, 170, 200 }, Tooltip_QQBonusDamage = { 2, 3, 4, 5, 6, 7, 8 }, Tooltip_QWBaseDamage = { 35, 60, 85, 110, 135, 160, 185 }, Tooltip_QWBonusDamageMult = { 1.625, 2, 2.375, 2.75, 3.125, 3.5, 3.875 }, Tooltip_QEBaseDamage = { 5, 20, 35, 50, 65, 80, 95 }, Tooltip_QEBaseDPS = { 5, 20, 35, 50, 65, 80, 95 } },
        calc = {
            Tooltip_QQDamage = function(T, v, c) return v("Tooltip_QQBaseDamage") + 0.8 * T.ap() end,
            Tooltip_QWDamage = function(T, v, c) return v("Tooltip_QWBaseDamage") + 0.3 * T.ap() end,
            Tooltip_QWBonusDamage = function(T, v, c) return (c("Tooltip_QWDamage")) * (v("Tooltip_QWBonusDamageMult")) end,
            Tooltip_QEDamage = function(T, v, c) return v("Tooltip_QEBaseDamage") + 0.3 * T.ap() end,
            Tooltip_QEDamagePerSecond = function(T, v, c) return v("Tooltip_QEBaseDPS") + 0.24 * T.ap() end,
        },
        fire = function(T, ctx) HW.setMood(T, "Q") end,
        tip = "League's tooltip text (taken out of the history)",
    },
    W = {
        name = "Subject: Serenity", spell = "HweiW",
        kind = "self",
        cd = 0, cost = 0, cast = 0, anim = "idleactivationw",
        snd = { cast = "sfx_Hwei_HweiW_cast", mis = false, hit = false },
        dv = { Tooltip_WQBaseMoveSpeed = { 27.5, 30, 32.5, 35, 37.5, 40, 42.5 }, Tooltip_WQAreaDuration = { 3.5, 4, 4.5, 5, 5.5, 6, 6.5 }, Tooltip_WWShieldAmountBase = { 60, 100, 140, 180, 220, 260, 300 }, Tooltip_WEBaseOnHitDamage = { 10, 20, 30, 40, 50, 60, 70 }, Tooltip_WEOnHitManaRestore = { 40, 45, 50, 55, 60, 65, 70 } },
        calc = {
            Tooltip_WQMoveSpeed = function(T, v, c) return (v("Tooltip_WQBaseMoveSpeed") + 0.03 * T.ap()) * (0.01) end,
            Tooltip_WWShieldAmount = function(T, v, c) return v("Tooltip_WWShieldAmountBase") + 0.6 * T.ap() end,
            Tooltip_WEOnHitDamage = function(T, v, c) return v("Tooltip_WEBaseOnHitDamage") + 0.15 * T.ap() end,
        },
        pct = { Tooltip_WQMoveSpeed = true },
        fire = function(T, ctx) HW.setMood(T, "W") end,
        tip = "League's tooltip text (taken out of the history)",
    },
    E = {
        name = "Subject: Torment", spell = "HweiE",
        kind = "self",
        cd = 0, cost = 0, cast = 0, anim = "idleactivatione",
        snd = { cast = "sfx_Hwei_HweiE_cast", mis = false, hit = false },
        dv = { Tooltip_EQBaseDamage = { 30, 70, 110, 150, 190, 230, 270 }, Tooltip_EWBaseDamage = { 30, 70, 110, 150, 190, 230, 270 }, Tooltip_EWRootDuration = { 1, 1.2, 1.4, 1.6, 1.8, 2, 2.2 }, Tooltip_EEBaseDamage = { 30, 70, 110, 150, 190, 230, 270 }, Tooltip_EESlowAmount = { 32.5, 40, 47.5, 55, 62.5, 70, 77.5 }, Tooltip_EQFleeDuration = { 0.875, 1, 1.125, 1.25, 1.375, 1.5, 1.625 } },
        calc = {
            Tooltip_EQDamage = function(T, v, c) return v("Tooltip_EQBaseDamage") + 0.65 * T.ap() end,
            Tooltip_EWDamage = function(T, v, c) return v("Tooltip_EWBaseDamage") + 0.65 * T.ap() end,
            Tooltip_EEDamage = function(T, v, c) return v("Tooltip_EEBaseDamage") + 0.65 * T.ap() end,
        },
        fire = function(T, ctx) HW.setMood(T, "E") end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Spiraling Despair: a globule to 1300 at 1400 into the first enemy: for 3 s an aura on them grows from 150 to
    -- 400, DamageOverTime a second and a Despair stack (10% slow each, up to 12) every 0.25 s; then (or when they
    -- die) it shatters: Damage around. Not from inside a mood.
    R = {
        name = "Spiraling Despair", spell = "HweiR",
        kind = "custom",
        cd = { 120, 120, 100, 80, 80, 80, 80 }, cost = 100, cast = 0.25, anim = "spell4_alex", range = 1300, width = 90,
        snd = { cast = "sfx_Hwei_HweiR_OnCast", mis = false, hit = false },
        vo = "vo_Hwei_HweiR_cast3D", voChance = 0.6,
        dv = { RBaseDamage = { 75, 200, 325, 450, 575, 700, 825 }, Duration = 3, BaseDamageOverTime = { 0, 10, 20, 30, 40, 50, 60 }, SlowPercentPerStack = 10, SlowDuration = 0.35, MaxDamageHelper = { 100, 230, 360, 490, 620, 750, 880 } },
        calc = {
            Damage = function(T, v, c) return v("RBaseDamage") + 0.8 * T.ap() end,
            DamageOverTime = function(T, v, c) return v("BaseDamageOverTime") + 0.05 * T.ap() end,
            TotalMaxDamage = function(T, v, c) return (v("RBaseDamage") + (v("BaseDamageOverTime")) * (v("Duration"))) + 0.95 * T.ap() end,
        },
        fire = function(T, ctx)
            local sp = ctx.sp
            T.vfx("Hwei_R_cas", { model = true })
            T.play("sfx_Hwei_HweiR_OnMissileLaunch", 0.8)
            ctx.hits = {}
            T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = 1400, width = sp.width, height = 60, vfx = "Hwei_R_Mis",
                onArrive = function(T, c, e)
                    T.vfx("Hwei_R_tar", { follow = e, height = T.midHeight(e) })
                    HW.despair(T, c.player, c, e)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K)
            if not HW.BASE then HW.BASE = { Q = D.Q, W = D.W, E = D.E, R = D.R } end
            D.Q, D.W, D.E, D.R, D.ranks = HW.BASE.Q, HW.BASE.W, HW.BASE.E, HW.BASE.R, nil
            K.p = { cd = { Q = 0, W = 0, E = 0, R = 0 }, marks = {}, signs = {}, jobs = {}, lights = 0, lightsTill = 0 }
        end,
        tick = function(T, player)
            local p, K = HW.p(T), T.state()
            if p.mood then
                for _, k in ipairs({ "Q", "W", "E", "R" }) do
                    p.cd[k] = math.max(0, p.cd[k] - 1)
                    K.s[k].cd = 0
                end
            else
                for _, k in ipairs({ "Q", "W", "E", "R" }) do p.cd[k] = K.s[k].cd end
            end
            HW.tick(T, player)
        end,
        -- a subject can't be entered on its cooldown or before its first rank
        onCast = function(T, ctx)
            local p, K = HW.p(T), T.state()
            local sp = ctx.sp
            if sp.painting and p.mood then
                ctx.rank = T.rank(sp.subject)
                p.cd[sp.subject] = K.s[ctx.key].cd
                HW.setMood(T, nil)
            end
        end,
        onAutoHit = function(T, player, t) if not t.isGrid then HW.light(T, player, t) end end,
        onSpellHit = function(T, ctx, e) HW.spellHit(T, ctx, e) end,
        icon = function(T, k)
            local K = T.state()
            local m = K and K.p.mood
            if not m then return end
            if k == "R" then return "icon_washbrush" end
            return "icon_" .. (m .. k):lower()
        end,
        locomotion = function(T, moving)
            local K = T.state()
            local m = K and K.p.mood
            if not m then return end
            if m == "Q" then return moving and "runfast_q" or "idle_q", 491.5 end
            if m == "W" then return moving and "runfast_w" or "idlew", 491.5 end
            return moving and "runfast_e" or "idlee", 491.5
        end,
        newRoom = function(T)
            local p = HW.p(T)
            p.marks, p.signs, p.jobs = {}, {}, {}
        end,
    },
}) D = kit.def
