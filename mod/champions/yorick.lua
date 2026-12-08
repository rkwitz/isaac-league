-- Yorick. Numbers from ../reference/league/yorick (scripts/champ_info.py yorick), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local YK = {}
YK.NEAR = 1000                       -- the passive's effect radius: deaths that count, graves Q2 and the mark can use
YK.MAX_GRAVES = 4                    -- wiki
YK.G_MS, YK.G_RANGE, YK.G_AS = 325, 125, 0.5          -- YorickGhoulMelee's bin
YK.G_IMPACT = 15 / 30                -- castFrame 15
YK.G_LENS = { yorick_ghoul_attack1 = 67 / 30, yorick_ghoul_attack2 = 67 / 30, yorick_ghoul_attack3 = 67 / 30,
              yorick_ghoul_death = 69 / 30, yorick_ghoul_spawn = 60 / 30, yorick_ghoul_leap = 24 / 30 }
YK.G_SECONDS = 20                    -- Mist Walkers decay in League; nothing here hits them, so they last 20 s (a guess)
YK.G_LEAP_MIN, YK.G_LEAP_MAX = 250, 600   -- they leap once at a marked enemy that gets away (range not given: a guess)
YK.M_MS, YK.M_RANGE, YK.M_AS = 300, 600, 1.0          -- YorickBigGhoul's bin
YK.M_IMPACT = 10 / 30
YK.M_LENS = { yorick_wraith_attack01 = 61 / 30, yorick_wraith_death = 31 / 30, yorick_wraith_spawn = 31 / 30 }
YK.M_RAISE = 600                     -- she raises Mist Walkers from deaths near her (radius not given: her attack range)
YK.M_LEASH = 1200
YK.R_WALKER_RING = 250               -- wiki: the extra walkers appear 250 from her
YK.R_FREE_AFTER = 10                 -- wiki: recast to free her after 10 s
YK.W_SEGMENTS, YK.W_PULL = 18, 210   -- wiki: 18 segments; units within 210 are pulled inside, the rest pushed out
YK.W_BAND = 30                       -- League units either side of the ring that are wall
YK.E_RADIUS = 225                    -- YorickEMissile castRadius
YK.E_RAISE_EVERY = 1                 -- a grave near the mark raises a walker each second (rate not given: a guess)

function YK.p(T) return T.state().p end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- graves: up to 4; the oldest goes
function YK.grave(T, pos)
    local p = YK.p(T)
    if #p.graves >= YK.MAX_GRAVES then
        local g = table.remove(p.graves, 1)
        T.vfxStop(g.fx)
    end
    p.graves[#p.graves + 1] = { pos = pos, fx = T.vfx("Yorick_P_marker", { pos = pos, track = 9999 }) }
    T.play("sfx_Yorick_PSpawn_buffactivate", 0.5)
end
function YK.walkers(T)
    local n = 0
    for _, w in ipairs(YK.p(T).walkers) do if not w.dying then n = n + 1 end end
    return n
end

-- a Mist Walker climbs out after YorickGhoulSpawnDelay
function YK.raise(T, pos, force)
    local p = YK.p(T)
    if not force and YK.walkers(T) + p.pending >= D.passive.dv.YorickPassiveGhoulMax then return false end
    p.pending = p.pending + 1
    T.vfx("Yorick_P_GhoulActivate", { pos = pos })
    p.later[#p.later + 1] = { left = T.frames(D.passive.dv.YorickGhoulSpawnDelay), fn = function()
        p.pending = math.max(0, p.pending - 1)
        YK.walker(T, pos)
    end }
    return true
end
function YK.walker(T, pos)
    local p, player = YK.p(T), T.player()
    pos = T.room():FindFreeTilePosition(pos, 0)
    T.play("sfx_Yorick_YorickQ_summon", 0.5)
    local pet = T.pet({ model = "yorick_ghoul", pos = pos, seconds = YK.G_SECONDS, ms = YK.G_MS, range = YK.G_RANGE,
        runSpeed = YK.G_MS, impact = YK.G_IMPACT, leash = D.passive.dv.YorickGhoulLeashRange, lens = YK.G_LENS,
        anims = { idle = "yorick_ghoul_idle", run = "yorick_ghoul_run", death = "yorick_ghoul_death", spawn = "yorick_ghoul_spawn",
                  attacks = { "yorick_ghoul_attack1", "yorick_ghoul_attack2", "yorick_ghoul_attack3" } },
        as = function(T) return YK.G_AS * (1 + T.calc(D.passive, "BonusAttackSpeed", 1)) end,
        snd = function() return "sfx_Yorick_YorickQ_GhoulAttack_cast" end,
        onHit = function(T, pet, e)
            T.damage(player, e, T.calc(D.passive, "YorickPassiveGhoulDamage", 1), "physical")
            T.vfx("Yorick_P_Ghoul_tar_01", { follow = e, height = T.midHeight(e) })
        end,
        tick = function(T, pet) YK.walkerTick(T, pet) end,
        onEnd = function(T, pet) T.play("sfx_Yorick_YorickQ_ghoul_death", 0.4) end })
    p.walkers[#p.walkers + 1] = pet
    return pet
end
-- marked enemies first, with Mourning Mist's haste toward them and one leap
function YK.walkerTick(T, pet)
    local p = YK.p(T)
    if pet.leap then
        local l = pet.leap
        l.t = l.t + 1
        local f = math.min(1, l.t / l.n)
        pet.pos = l.from + (l.to - l.from) * f
        if f >= 1 then pet.leap = nil end
        return
    end
    local m = YK.mark(T, pet.pos)
    pet.order = m
    pet.o.ms = YK.G_MS * (m and 1 + T.val(D.E.dv.HasteAmount, T.rank("E")) or 1)
    if m and not pet.leapt then
        local d = m.Position:Distance(pet.pos)
        if d > T.lu(YK.G_LEAP_MIN) and d < T.lu(YK.G_LEAP_MAX) then
            pet.leapt = true
            local n = T.frames(YK.G_LENS.yorick_ghoul_leap)
            pet.leap = { from = pet.pos, to = m.Position, t = 0, n = n }
            pet.anim, pet.time, pet.flags, pet.busy = "yorick_ghoul_leap", 0, 2, n
            pet.yaw = math.atan(m.Position.X - pet.pos.X, m.Position.Y - pet.pos.Y)
            T.play("sfx_Yorick_YorickQ_GhoulAttack_jump", 0.5)
        end
    end
end
-- the nearest live Mourning Mist mark
function YK.mark(T, pos)
    local best, bd = nil, math.huge
    for _, m in pairs(YK.p(T).marks) do
        if T.validTarget(m.e) then
            local d = m.e.Position:Distance(pos)
            if d < bd then best, bd = m.e, d end
        end
    end
    return best
end

-- Awakening: a walker from every grave within 1000 (not capped)
function YK.awaken(T, player)
    local p = YK.p(T)
    local n = 0
    for i = #p.graves, 1, -1 do
        local g = p.graves[i]
        if g.pos:Distance(player.Position) <= T.lu(YK.NEAR) then
            T.vfxStop(g.fx)
            table.remove(p.graves, i)
            YK.raise(T, g.pos, true)
            n = n + 1
        end
    end
    return n
end
function YK.gravesNear(T, pos)
    local n = 0
    for _, g in ipairs(YK.p(T).graves) do if g.pos:Distance(pos) <= T.lu(YK.NEAR) then n = n + 1 end end
    return n
end

-- Dark Procession: a ring of 18 spirits; enemies can't cross it
function YK.ring(T, ctx)
    local p, sp = YK.p(T), ctx.sp
    local c, rad = ctx.point, T.lu(sp.radius)
    local warn = T.vfx("Yorick_W_Warning2_Enemy", { pos = c, track = sp.dv.Delay })
    p.later[#p.later + 1] = { left = T.frames(sp.dv.Delay), fn = function()
        T.vfxStop(warn)
        T.play("sfx_Yorick_YorickW_OnHitLocation", 0.8)
        local ring = { c = c, r = rad, left = T.frames(sp.dv.CircleDuration), side = {}, pets = {} }
        for _, e in ipairs(T.enemiesNear(c, rad + T.lu(300))) do
            if not e.isGrid then ring.side[GetPtrHash(e)] = e.Position:Distance(c) <= T.lu(YK.W_PULL) end
        end
        for i = 1, YK.W_SEGMENTS do
            local a = (i - 1) / YK.W_SEGMENTS * 2 * math.pi
            local pos = c + Vector(math.cos(a), math.sin(a)) * rad
            local pet = T.pet({ model = "yorick_wall", pos = pos, seconds = sp.dv.CircleDuration, ms = 0, fixed = true, range = 0,
                lens = { yorick_w_spawn = 51 / 30, yorick_w_death = 21 / 30 },
                anims = { idle = "yorick_w_idle1", run = "yorick_w_idle1", attacks = { "yorick_w_idle1" }, death = "yorick_w_death",
                          spawn = "yorick_w_spawn", dormant = "yorick_w_idle1" } })
            pet.dormant = true
            pet.yaw = math.atan(c.X - pos.X, c.Y - pos.Y)
            ring.pets[#ring.pets + 1] = pet
        end
        T.vfx("Yorick_W_Ground_Child", { pos = c, track = sp.dv.CircleDuration })
        p.rings[#p.rings + 1] = ring
    end }
end
function YK.ringTick(T)
    local p = YK.p(T)
    for i = #p.rings, 1, -1 do
        local ring = p.rings[i]
        ring.left = ring.left - 1
        local band = T.lu(YK.W_BAND)
        for _, e in ipairs(T.enemiesNear(ring.c, ring.r + T.lu(300))) do
            if not e.isGrid and T.validTarget(e) then
                local h = GetPtrHash(e)
                local d = e.Position - ring.c
                local len = d:Length()
                if ring.side[h] == nil then ring.side[h] = len <= ring.r end
                local dir = len > 0.1 and d * (1 / len) or Vector(1, 0)
                local inside = ring.side[h]
                if inside and len > ring.r - band - e.Size then
                    e.Position = ring.c + dir * math.max(0, ring.r - band - e.Size)
                    e.Velocity = e.Velocity - dir * math.max(0, e.Velocity:Dot(dir))
                elseif not inside and len < ring.r + band + e.Size then
                    e.Position = ring.c + dir * (ring.r + band + e.Size)
                    e.Velocity = e.Velocity - dir * math.min(0, e.Velocity:Dot(dir))
                end
            end
        end
        if ring.left <= 0 then
            T.play("sfx_Yorick_YorickW_death", 0.5)
            table.remove(p.rings, i)
        end
    end
end

-- Mourning Mist: max-health damage in an area (a floor against non-champions), slow, and the mark
function YK.mist(T, ctx, pos)
    local p, sp, r, player = YK.p(T), ctx.sp, ctx.rank, ctx.player
    T.play("sfx_Yorick_YorickEMissile_OnHitLocation", 0.8)
    T.vfx("DummyPrefix_Yorick_E_Tar", { pos = pos })
    local marked = false
    for _, e in ipairs(T.enemiesNear(pos, T.lu(YK.E_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            local _, mx = T.leagueHp(e)
            local dmg = T.calc(sp, "Calc_HealthDamage", r) * mx
            if not T.isChampion(e) then dmg = math.max(dmg, T.calc(sp, "Calc_MinimumDamage", r)) end
            T.damage(player, e, dmg, "magic")
            T.slow(e, T.calc(sp, "Calc_Slow", r), sp.dv.SlowDuration)
            local h = GetPtrHash(e)
            local old = p.marks[h]
            if old then T.vfxStop(old.fx) end
            p.marks[h] = { e = e, left = T.frames(sp.dv.MarkDuration), t = 0,
                fx = T.vfx("Yorick_E_Mark", { follow = e, height = T.midHeight(e), track = sp.dv.MarkDuration }) }
            marked = true
        end
    end
    if marked then T.play("sfx_Yorick_YorickEMark_OnBuffActivate", 0.6); T.vo("vo_Yorick_Spell3DEHit", 0.3) end
end
function YK.markTick(T, player)
    local p = YK.p(T)
    local any = nil
    for h, m in pairs(p.marks) do
        m.left, m.t = m.left - 1, m.t + 1
        if m.left <= 0 or not alive(m.e) then
            T.vfxStop(m.fx); p.marks[h] = nil
        else
            any = m.e
            -- nearby graves raise a walker, up to the max
            if m.t % T.frames(YK.E_RAISE_EVERY) == 0 then
                for i, g in ipairs(p.graves) do
                    if g.pos:Distance(m.e.Position) <= T.lu(YK.NEAR) and YK.raise(T, g.pos) then
                        T.vfxStop(g.fx); table.remove(p.graves, i)
                        break
                    end
                end
            end
        end
    end
    -- Yorick: HasteAmount moving toward the mark
    if any and player.Velocity:Length() > 0.5 and player.Velocity:Dot(any.Position - player.Position) > 0 then
        T.buff("yorickehaste", { ms = T.val(D.E.dv.HasteAmount, T.rank("E")), seconds = 0.1 })
    end
end

-- Eulogy of the Isles: the Maiden and RGhoulNumbers walkers; her target takes RMarkDamagePercent more from Yorick
function YK.maiden(T, ctx)
    local p, sp, r, player = YK.p(T), ctx.sp, ctx.rank, ctx.player
    local pos = T.room():FindFreeTilePosition(ctx.point, 0)
    T.vfx("Yorick_R_Wraith_Spawn_Appear", { pos = pos })
    T.vfx("Yorick_R_Ghoul_SPAWN_01", { pos = pos })
    p.later[#p.later + 1] = { left = T.frames(sp.dv.RSummonDelay), fn = function()
        if p.maiden then T.petEnd(p.maiden) end
        T.play("sfx_Yorick_YorickR_spawn", 0.9)
        local m = T.pet({ model = "yorick_maiden", pos = pos, seconds = 99999, ms = YK.M_MS, range = YK.M_RANGE, runSpeed = YK.M_MS,
            impact = YK.M_IMPACT, leash = YK.M_LEASH, lens = YK.M_LENS,
            anims = { idle = "yorick_wraith_idle01", run = "yorick_wraith_run", death = "yorick_wraith_death", spawn = "yorick_wraith_spawn",
                      attacks = { "yorick_wraith_attack01" } },
            as = function() return YK.M_AS end,
            snd = function() return "sfx_Yorick_YorickR_beam" end,
            onHit = function(T, pet, e)
                T.vfx("Yorick_Attack_BigGhoul_beam", { pos = pet.pos, height = 120, target = e, targetHeight = T.midHeight(e), track = 0.3 })
                T.vfx("Yorick_Attack_BigGhoul_tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Yorick_YorickR_hit", 0.5)
                T.damage(player, e, T.calc(sp, "YorickBigGhoulDamage", r), "magic")
                local q = YK.p(T)
                if q.mmark ~= e then
                    T.vfxStop(q.mmarkFx)
                    q.mmark = e
                    q.mmarkFx = T.vfx("Yorick_R_Wraith_Tar", { follow = e, height = T.midHeight(e), track = 9999 })
                end
            end,
            tick = function(T, pet)
                if pet.free then pet.order = nil; return end
                local q = YK.p(T)
                local mk = YK.mark(T, pet.pos)
                pet.order = mk or nil
            end,
            onEnd = function(T, pet)
                T.vfx("Yorick_R_Wraith_Death", { pos = pet.pos })
                T.play("sfx_Yorick_YorickRBigGhoul_death_buffdeactivate", 0.7)
                local q = YK.p(T)
                if q.maiden == pet then
                    q.maiden = nil
                    T.vfxStop(q.mmarkFx); q.mmark, q.mmarkFx = nil, nil
                end
            end })
        m.rank = r
        p.maiden = m
        T.petVfx(m, "Yorick_Wraith_Head_Idle", 9999)
        for i = 1, T.val(sp.dv.RGhoulNumbers, r) do
            local a = (i - 1) / T.val(sp.dv.RGhoulNumbers, r) * 2 * math.pi
            YK.walker(T, pos + Vector(math.cos(a), math.sin(a)) * T.lu(YK.R_WALKER_RING))
        end
        p.maidenAt = T.frame()
        T.state().s.R.recast = { left = T.frames(9999), text = "R" }
    end }
end

local kit = T.define("yorick", {
    base = { hp = 650, hpLvl = 114, regen = 8, regenLvl = 0.8, ad = 62, adLvl = 5, armor = 36, armorLvl = 4.5, mr = 32, mrLvl = 2.05, ms = 340, range = 175, as = 0.625, asLvl = 0.02, windupOffset = 0 },
    mana = { 300, 60, 1.5, 0.15 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "yorick_idle1", run = "yorick_run_hg", death = "yorick_death", runSpeed = 347.8,   -- the run clip's own speed (feet) x skin scale
        len = {
            yorick_attack1 = 1.87, yorick_attack2 = 1.87, yorick_attack3 = 1.87, yorick_channel = 1.03,
            yorick_channelwndup = 1.53, yorick_crit = 1.87, yorick_dancein = 3.17, yorick_danceloop = 1.5,
            yorick_death = 5.7, yorick_idle1 = 4.03, yorick_idlein = 6.03, yorick_joke = 10.03,
            yorick_laugh = 5.37, yorick_recall = 8.87, yorick_run = 1.23, yorick_run_hg = 1.37,
            yorick_spell1 = 1.87, yorick_spell1_cast = 1.23, yorick_spell1_cast_run = 1.23, yorick_spell2 = 1.23,
            yorick_spell2_run = 1.23, yorick_spell3 = 1.37, yorick_spell4 = 1.37, yorick_taunt = 5.03,
        },
        impact = { yorick_attack1 = 10, yorick_attack2 = 10, yorick_crit = 10 },   -- castFrame
    },
    attack = {
        anims = { "yorick_attack1", "yorick_attack2" }, crit = "yorick_crit",
        snd = { "sfx_Yorick_YorickBasicAttack", "sfx_Yorick_YorickBasicAttack2" },
        hit = "Yorick_BA_Tar", critHit = "Yorick_BA_Tar_Crit",
    },
    greet = "vo_Yorick_Move2DFirst",
    killVo = "vo_Yorick_Kill3DGeneral",
    -- Shepherd of Souls: every YorickPassiveSpawnThreshold deaths within 1000 leave a grave (bosses and champion
    -- monsters always do); graves raise Mist Walkers (YK.grave / YK.raise / YK.walker), up to 4
    passive = {
        name = "Shepherd of Souls",
        dv = { YorickPassiveGhoulMax = 4, YorickGhoulDamageReductionVsTowers = 0.5, YorickGhoulLeashRange = 1600, YorickGhoulSpawnDelay = 1, CherryGhoulHPMod = 0.8, GhoulADRatio = 0.2, GraveDuration = 300, MinionMoveBonus = 40, MeleeAttackDamageModifier = 2, MinionDamageTakenMod = 0.6, ProcDamageModifier = 0.5, ARAMPassiveSpawnThreshold = 5, GhoulMonsterDamageMod = 0.6, GhoulHealthRatio = 0.15, MonsterDamageTakenMod = 1 },
        calc = {
            YorickPassiveGhoulHealth = function(T, v, c) return T.byLevel(100, 300) + v("GhoulHealthRatio") * T.bonusHp() end,
            YorickPassiveGhoulDamage = function(T, v, c) return T.byLevel(15, 100) + v("GhoulADRatio") * T.bonusAd() end,
            YorickPassiveSpawnThreshold = function(T, v, c) return T.breakpoints(8, 0, { { 3, 0, -1 }, { 5, 0, -1 }, { 7, 0, -1 }, { 9, 0, -1 }, { 11, 0, -1 }, { 13, 0, -1 } }) end,
            AOEDamageModifier = function(T, v, c) return T.breakpoints(0.66, -0.02, { { 15, 0, 0 } }) end,
            BonusAttackSpeed = function(T, v, c) return T.byLevel(0.08, 0.8) end,
        },
        pct = { AOEDamageModifier = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Last Rites: the next attack (5 s, 50 more range) hits harder and heals; a boss hit or a kill leaves a grave.
    -- Recast (Awakening) with 3+ graves within 1000 while it's up or cooling down: a walker from each.
    Q = {
        name = "Last Rites", spell = "YorickQ",
        kind = "self",
        cd = { 6, 6, 5.5, 5, 4.5, 4, 3.5 }, cost = 20,
        snd = { cast = "sfx_Yorick_YorickQ_OnCast", mis = false, hit = false },
        dv = { CherryGhoulPassiveSpawnRate = 8, BaseDamage = { 10, 30, 50, 70, 90, 110, 130 }, MissingHealthRatio = { 5, 6, 7, 8, 9, 10, 11 }, BuffDuration = 5, HealReduction = 50, BonusDamageAD = 0.5 },
        calc = {
            QHeal = function(T, v, c) return T.breakpoints(10, 2, { { 7, 3, 0 }, { 13, 5, 0 } }) end,
            BonusDamage = function(T, v, c) return v("BaseDamage") + v("BonusDamageAD") * T.totalAd() end,
        },
        empower = {
            seconds = 5, range = 50, anim = "yorick_spell1", snd = "sfx_Yorick_YorickQAttack", dmgType = "physical",
            dmg = function(T, rank, ctx) return T.calc(ctx.sp, "BonusDamage", rank) end,
            onHit = function(T, ctx, e)
                local p, sp, r, player = YK.p(T), ctx.sp, ctx.rank, ctx.player
                T.vfxStop(p.qFx); p.qFx = nil
                T.vfx("Yorick_Q_Tar", { follow = e, height = T.midHeight(e) })
                local champ = T.isChampion(e)
                local dead = not e:Exists() or e:IsDead() or e.HitPoints <= 0
                T.playKnown(dead and "sfx_Yorick_YorickQAttack_lasthit" or "sfx_Yorick_YorickQAttack_hit", 0.9)
                T.vo("vo_Yorick_YorickQAttack_hit3D", 0.3)
                local f = champ and 1 or 1 - sp.dv.HealReduction / 100
                local missing = math.max(0, T.maxHp(player) - T.H.hp)
                T.heal(player, (T.calc(sp, "QHeal", r) + T.val(sp.dv.MissingHealthRatio, r) / 100 * missing) * f)
                if champ or dead then YK.grave(T, e.Position) end
            end,
        },
        fire = function(T, ctx)
            local p = YK.p(T)
            T.vfxStop(p.qFx)
            p.qFx = T.vfx("Yorick_Q_Buf", { model = true, track = 5 })
            T.play("sfx_Yorick_YorickQBuff_OnBuffActivate", 0.6)
            T.resetAttack()
        end,
        recast = function(T, rc, player, aim)
            if YK.gravesNear(T, player.Position) < 3 then return false end
            local p = YK.p(T)
            YK.awaken(T, player)
            T.play("sfx_Yorick_YorickQ2_OnCast", 0.8)
            T.vo("vo_Yorick_YorickQ2_cast3D", 0.5)
            T.playAction("yorick_spell1")
            p.q2cd = T.frames(5)   -- YorickQ2's own cooldown
            T.state().s.Q.recast = nil
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Dark Procession: after 0.75 s a ring of 18 spirits for 4 s that enemies can't cross (YK.ring / YK.ringTick)
    W = {
        name = "Dark Procession", spell = "YorickW",
        kind = "custom",
        cd = { 22, 20, 18, 16, 14, 12, 12 }, cost = 70, cast = 0.25, anim = "yorick_spell2", range = 600, radius = 225,
        snd = { hit = false },
        vo = "vo_Yorick_YorickW_cast3D", voChance = 0.3,
        dv = { CircleDuration = 4, GhoulNumber = 18, Delay = 0.75, HPBonus = { 0, 0, 0, 1, 1, 2, 2 }, WallHealthTooltip = { 2, 2, 2, 3, 3, 4, 4 } },
        fire = function(T, ctx) YK.ring(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Mourning Mist: a globule to the point; max-health damage, slow, the mark (YK.mist / YK.markTick)
    E = {
        name = "Mourning Mist", spell = "YorickE",
        kind = "custom",
        cd = { 13, 12, 11, 10, 9, 8, 8 }, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, anim = "yorick_spell3", range = 700, radius = 225,
        snd = { hit = false },
        vo = "vo_Yorick_YorickE_cast3D", voChance = 0.3,
        dv = { SlowAmount = 0.3, SlowDuration = 1.5, MarkDuration = 4, MarkRange = 1500, HealthDamage = { 5.5, 6, 6.5, 7, 7.5, 8, 8.5 }, HealthAPRatio = 0.03, MinimumMinionDamage = { 35, 70, 105, 140, 175, 210, 245 }, MonsterMaxDamage = { 25, 50, 75, 100, 125, 150, 175 }, ArmorShred = { 0.1, 0.13, 0.16, 0.19, 0.22, 0.25, 0.28 }, HasteAmount = { 0.15, 0.18, 0.21, 0.24, 0.27, 0.3, 0.33 } },
        calc = {
            Calc_MinimumDamage = function(T, v, c) return v("MinimumMinionDamage") + 1 * T.ap() end,
            Calc_HealthDamage = function(T, v, c) return (v("HealthDamage") + v("HealthAPRatio") * T.ap()) * (0.01) end,
            Calc_Slow = function(T, v, c) return v("SlowAmount") end,
            Calc_MonsterCapDamage = function(T, v, c) return v("MonsterMaxDamage") + 1 * T.ap() end,
        },
        pct = { Calc_HealthDamage = true, Calc_Slow = true },
        fire = function(T, ctx)
            local d = ctx.point - ctx.player.Position
            local m = T.launch(ctx, { dir = d:Length() > 1 and d:Normalized() or ctx.dir, range = d:Length() / T.lu(1), speed = 1800,
                pierce = true, height = 80, vfx = "Yorick_E_mis", spec = {} })
            m.onEnd = function(T, c, pos) YK.mist(T, ctx, pos) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Eulogy of the Isles: the Maiden of the Mist and RGhoulNumbers Mist Walkers (YK.maiden); after 10 s, recast frees her
    R = {
        name = "Eulogy of the Isles", spell = "YorickR",
        kind = "custom",
        cd = { 160, 160, 130, 100, 100, 100, 100 }, cost = 100, cast = 0.5, anim = "yorick_spell4", range = 600, radius = 175,
        snd = { cast = "sfx_Yorick_YorickR_OnCast", hit = false },
        vo = "vo_Yorick_YorickR_cast3D", voChance = 1,
        dv = { RGhoulNumbers = { 1, 2, 3, 4, 5, 6, 7 }, RBigGhoulBonusAD = { 25, 50, 75, 100, 125, 150, 175 }, RMarkDamagePercent = { 1.5, 2, 2.5, 3, 3.5, 4, 4.5 }, RMarkMaxDamage = 30, RRadius = 700, RSummonDelay = 1, RControlTime = 25000, MinionDamageTakenModifier = 0.3, MaidenHealthRatio = 0.6, MaidenADRatio = 0.3 },
        calc = {
            YorickBigGhoulHealth = function(T, v, c) return T.breakpoints(1050, 0, { { 7, 100, 0 }, { 11, 200, 0 }, { 16, 250, 0 } }) + v("MaidenHealthRatio") * T.bonusHp() end,
            YorickBigGhoulDamage = function(T, v, c) return v("RBigGhoulBonusAD") + v("MaidenADRatio") * T.bonusAd() end,
            YorickMaidenResists = function(T, v, c) return T.breakpoints(30, 0, { { 7, 5, 0 } }) end,
        },
        fire = function(T, ctx) YK.maiden(T, ctx) end,
        recast = function(T, rc, player, aim)
            local p = YK.p(T)
            if not p.maiden then T.state().s.R.recast = nil; return false end
            if T.frame() - (p.maidenAt or 0) < T.frames(YK.R_FREE_AFTER) then return false end
            p.maiden.free = true
            p.maiden.o.leash = 99999
            T.vfx("Yorick_R_Markpop", { pos = p.maiden.pos })
            T.state().s.R.recast = nil
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { graves = {}, walkers = {}, pending = 0, later = {}, rings = {}, marks = {}, deaths = 0, q2cd = 0 } end,
        onKill = function(T, player, npc)
            local p = YK.p(T)
            local pos = npc.Position
            if p.maiden and not p.maiden.dying and pos:Distance(p.maiden.pos) <= T.lu(YK.M_RAISE) then YK.raise(T, pos) end
            if pos:Distance(player.Position) > T.lu(YK.NEAR) then return end
            if T.isChampion(npc) then YK.grave(T, pos); return end
            p.deaths = p.deaths + 1
            if p.deaths >= T.calc(D.passive, "YorickPassiveSpawnThreshold", 1) then
                p.deaths = 0
                YK.grave(T, pos)
            end
        end,
        -- Touch of the Maiden: her target takes RMarkDamagePercent of its max health more from him (capped off champions)
        dealing = function(T, e, dmg, kind, isAuto)
            local p = YK.p(T)
            if p.maiden and p.mmark and e.Index == p.mmark.Index and not e.isGrid and dmg > 0 then
                local _, mx = T.leagueHp(e)
                local extra = T.val(D.R.dv.RMarkDamagePercent, p.maiden.rank) / 100 * mx
                if not T.isChampion(e) then extra = math.min(extra, D.R.dv.RMarkMaxDamage) end
                dmg = dmg + extra
            end
            return dmg
        end,
        tick = function(T, player)
            local p = YK.p(T)
            for i = #p.later, 1, -1 do
                local l = p.later[i]
                l.left = l.left - 1
                if l.left <= 0 then table.remove(p.later, i); l.fn() end
            end
            for i = #p.walkers, 1, -1 do if p.walkers[i].gone then table.remove(p.walkers, i) end end
            YK.ringTick(T)
            YK.markTick(T, player)
            if p.q2cd > 0 then p.q2cd = p.q2cd - 1 end
            -- Awakening: with 3 graves near while Last Rites is up or cooling down
            local st = T.state().s.Q
            local ready = T.rank("Q") > 0 and p.q2cd <= 0 and (st.cd > 0 or T.state().empower ~= nil) and YK.gravesNear(T, player.Position) >= 3
            if ready and not st.recast then
                st.recast = { left = T.frames(9999), text = "Q2" }
                T.vfx("Yorick_Q2_Ready", { model = true })
            elseif not ready and st.recast then
                st.recast = nil
            end
            if p.maiden and p.maiden.dying then p.maiden = nil end
            if not p.maiden and T.state().s.R.recast then T.state().s.R.recast = nil end
        end,
        slotText = function(T, key) if key == "Q" and not T.state().s.Q.recast and #YK.p(T).graves > 0 then return tostring(#YK.p(T).graves) end end,
        newRoom = function(T)
            local p = YK.p(T)
            for _, g in ipairs(p.graves) do T.vfxStop(g.fx) end
            for _, m in pairs(p.marks) do T.vfxStop(m.fx) end
            p.graves, p.later, p.rings, p.marks, p.pending, p.deaths = {}, {}, {}, {}, 0, 0
            p.mmark, p.mmarkFx = nil, nil
        end,
    },
}) D = kit.def
