-- Zyra. Numbers from ../reference/league/zyra (scripts/champ_info.py zyra), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local ZY = {}
ZY.MAX_SEEDS = 8                     -- the passive
ZY.P_SEED_SEC = 30                   -- Garden seeds last 30 s (W's last SeedDuration)
ZY.P_SEED_NEAR, ZY.P_SEED_FAR = 250, 550   -- where Garden seeds land around her (not given: a guess)
ZY.SEED_STEP = 1                     -- an enemy champion on a seed for 1 s destroys it (wiki)
ZY.PLANT_SEC = 8                     -- PlantDuration
ZY.ENRAGE_SEC = 10                   -- wiki: the enrage lasts 10 s
ZY.S_RANGE, ZY.L_RANGE, ZY.P_AS = 575, 400, 0.8   -- the tooltips' ranges; the plants' bins' attack speed
ZY.S_MIS_SPEED = 1200                -- ZyraQPlantMissile
ZY.S_IMPACT, ZY.L_IMPACT = 2 / 30, 7.5 / 30       -- ZyraQPlantMissile castFrame 2, ZyraEPlantAttack2 castFrame 7.5
ZY.S_LENS = { zyra_plant_blossom_up = 31 / 30, zyra_plant_blossom_attack1 = 31 / 30, zyra_plant_blossom_death = 2 }
ZY.L_LENS = { zyra_plant_thorn_up = 31 / 30, zyra_plant_thorn_attack1 = 31 / 30, zyra_plant_thorn_attack2 = 31 / 30, zyra_plant_thorn_death = 2 }
ZY.SEED_LENS = { zyra_plant_ball_death = 61 / 30 }
ZY.Q_DELAY = 0.625                   -- wiki
ZY.Q_LEN = 430                       -- ZyraQ castRadiusSecondary: the spines' length across the cast direction
ZY.Q_SEED = 140                      -- seeds within the spines' half-width plus this grow (castRadius; not given)
ZY.E_SEED = 100                      -- seeds this close to the vines grow (not given: castRadius)
ZY.R_DELAY = 2                       -- the tooltip: the vines snap up after 2 s

function ZY.p(T) return T.state().p end

-- seeds: pets that stand still; Rampant Growth's come first when the garden is full
function ZY.seed(T, pos, sec, w)
    local p = ZY.p(T)
    pos = T.room():FindFreeTilePosition(pos, 0)
    if #p.seeds >= ZY.MAX_SEEDS then
        local drop = 1
        if not w then for i, s in ipairs(p.seeds) do if not s.w then drop = i; break end end end
        ZY.killSeed(T, drop, false)
    end
    T.vfx(w and "Zyra_W_SeedSpawn_Mis" or "Zyra_P_SeedSpawn_Mis", { pos = pos })
    local pet = T.pet({ model = "zyra_seed", pos = pos, seconds = sec, ms = 0, fixed = true, range = 0, lens = ZY.SEED_LENS,
        anims = { idle = "zyra_plant_ball_idle1", run = "zyra_plant_ball_idle1", attacks = { "zyra_plant_ball_idle1" },
                  death = "zyra_plant_ball_death", dormant = "zyra_plant_ball_idle1" },
        onEnd = function(T, pet)
            local q = ZY.p(T)
            for i, s in ipairs(q.seeds) do if s.pet == pet then table.remove(q.seeds, i); break end end
        end })
    pet.dormant = true
    p.seeds[#p.seeds + 1] = { pet = pet, pos = pos, w = w, step = 0 }
    T.petVfx(pet, "Zyra_W_Seed_Indicator_Zyra", sec)
end
function ZY.killSeed(T, i, grown)
    local p = ZY.p(T)
    local s = table.remove(p.seeds, i)
    if not s then return end
    if grown then s.pet.gone = true; for _, id in ipairs(s.pet.fx) do T.vfxStop(id) end
        local list = T.pets()
        for j, x in ipairs(list) do if x == s.pet then table.remove(list, j); break end end
    else
        T.petEnd(s.pet)
        T.play("sfx_Zyra_ZyraW_OnBuffDeactivate", 0.3)
    end
    return s
end
-- seeds that pass a test grow into plants
function ZY.grow(T, test, kind)
    local p = ZY.p(T)
    for i = #p.seeds, 1, -1 do
        local s = p.seeds[i]
        if test(s.pos) then
            ZY.killSeed(T, i, true)
            ZY.plant(T, s.pos, kind)
        end
    end
end

-- plants: Thorn Spitters shoot (half damage when another plant hit the target first), Vine Lashers whip and slow
function ZY.plantDamage(T, pet, e)
    local p = ZY.p(T)
    local dmg = T.calc(D.passive, "PlantDamage", 1)
    if pet.kind == "Q" then
        local h = GetPtrHash(e)
        local first = p.firstPlant[h]
        if first and first ~= pet and first.alive then dmg = dmg * 0.5 else p.firstPlant[h] = pet end
    end
    if pet.enraged and pet.enraged > 0 then dmg = dmg * 0.75 end   -- a flurry of two shots, 75% each
    return dmg
end
function ZY.plantHit(T, pet, e)
    local player = T.player()
    local shots = (pet.enraged and pet.enraged > 0) and 2 or 1
    for k = 1, shots do
        local delay = (k - 1) * T.frames(0.15)
        local function go()
            if not T.validTarget(e) then return end
            if pet.kind == "Q" then
                T.launch({ key = "Q", sp = D.Q, rank = 1, player = player, hits = {} }, { from = pet.pos, target = e, speed = ZY.S_MIS_SPEED, height = 50,
                    vfx = "Zyra_Q_Plant_Mis",
                    onArrive = function(T, c, t)
                        T.vfx("Zyra_Q_Plant_Tar", { follow = t, height = T.midHeight(t) })
                        T.play("sfx_ZyraThornPlant_ZyraQPlantMissile_OnHit", 0.35)
                        T.damage(player, t, ZY.plantDamage(T, pet, t), "magic")
                    end })
            else
                T.vfx("Zyra_E_Plant_Tar", { follow = e, height = T.midHeight(e) })
                T.play(pet.n % 2 == 0 and "sfx_ZyraGraspingPlant_ZyraEPlantAttack2_OnHit" or "sfx_ZyraGraspingPlant_ZyraEPlantAttack_OnHit", 0.4)
                T.damage(player, e, ZY.plantDamage(T, pet, e), "magic")
                -- the slow stacks from different lashers, up to MaxSlowStacks
                local p = ZY.p(T)
                local h = GetPtrHash(e)
                local sl = p.lash[h] or { by = {}, e = e }
                p.lash[h] = sl
                sl.by[pet.id] = T.frames(D.E.dv.SlowDurationPlantAttack)
                local n = 0
                for _ in pairs(sl.by) do n = n + 1 end
                T.slow(e, D.E.dv.SlowAmountPlantAttack / 100 * math.min(D.E.dv.MaxSlowStacks, n), D.E.dv.SlowDurationPlantAttack)
            end
        end
        if delay == 0 then go() else ZY.p(T).later[#ZY.p(T).later + 1] = { left = delay, fn = go } end
    end
end
function ZY.plant(T, pos, kind)
    local p = ZY.p(T)
    local spit = kind == "Q"
    T.vfx("Zyra_P_Plant_Birth", { pos = pos })
    T.play(spit and "sfx_Zyra_ZyraQPlant_OnBuffActivate" or "sfx_Zyra_ZyraEPlant_OnBuffActivate", 0.6)
    T.vo(spit and "vo_Zyra_Spell3DQPlant" or "vo_Zyra_Spell3DEPlant", 0.15)
    local pet = T.pet({ model = spit and "zyra_thorn" or "zyra_grasp", pos = pos, seconds = ZY.PLANT_SEC, ms = 0, fixed = true,
        range = spit and ZY.S_RANGE or ZY.L_RANGE, impact = spit and ZY.S_IMPACT or ZY.L_IMPACT, lens = spit and ZY.S_LENS or ZY.L_LENS,
        anims = spit and { idle = "zyra_plant_blossom_idle1", run = "zyra_plant_blossom_idle1", attacks = { "zyra_plant_blossom_attack1" },
                           death = "zyra_plant_blossom_death", spawn = "zyra_plant_blossom_up" }
                      or { idle = "zyra_plant_thorn_idle2", run = "zyra_plant_thorn_idle2", attacks = { "zyra_plant_thorn_attack1", "zyra_plant_thorn_attack2" },
                           death = "zyra_plant_thorn_death", spawn = "zyra_plant_thorn_up" },
        as = function() return ZY.P_AS end,
        snd = function(T, pet)
            if spit then return "sfx_ZyraThornPlant_ZyraQPlantMissile_OnCast" end
            return pet.n % 2 == 0 and "sfx_ZyraGraspingPlant_ZyraEPlantAttack2_OnCast" or "sfx_ZyraGraspingPlant_ZyraEPlantAttack_OnCast"
        end,
        onHit = function(T, pet, e) ZY.plantHit(T, pet, e) end,
        tick = function(T, pet)
            if pet.enraged and pet.enraged > 0 then
                pet.enraged = pet.enraged - 1
                if pet.enraged <= 0 then pet.o.scale = 1 end
            end
        end,
        onEnd = function(T, pet)
            pet.alive = false
            T.vfx("Zyra_P_Death", { pos = pet.pos })
            T.play(spit and "sfx_Zyra_ZyraQPlant_OnBuffDeactivate" or "sfx_Zyra_ZyraEPlant_OnBuffDeactivate", 0.4)
        end })
    pet.kind, pet.alive = kind, true
    p.plants[#p.plants + 1] = pet
    -- grown inside a thicket that hasn't snapped yet: enraged too
    for _, th in ipairs(p.thickets) do
        if pos:Distance(th.pos) <= T.lu(D.R.radius) then ZY.enrage(T, pet) end
    end
    return pet
end
function ZY.enrage(T, pet)
    pet.enraged = T.frames(ZY.ENRAGE_SEC)
    pet.left = math.max(pet.left, T.frames(ZY.PLANT_SEC))   -- the duration resets
    pet.o.scale = 1.25
    T.petVfx(pet, "Zyra_P_Enrage", ZY.ENRAGE_SEC)
end

-- a strip of impacts along a line (the vines' own effect; the missile itself is the bin's invisible controller)
function ZY.trail(T, from, dir, len, speed, key)
    local p = ZY.p(T)
    local step = 100
    for k = 0, math.floor(len / step) do
        local at = from + dir * T.lu(k * step)
        p.later[#p.later + 1] = { left = math.max(1, T.frames(k * step / speed)), fn = function() T.vfx(key, { pos = at, dir = dir }) end }
    end
end

-- distance from a point to a segment, in world units
function ZY.segDist(pt, a, b)
    local ab = b - a
    local l2 = ab:LengthSquared()
    if l2 < 0.01 then return pt:Distance(a) end
    local t = math.max(0, math.min(1, (pt - a):Dot(ab) / l2))
    return pt:Distance(a + ab * t)
end

local kit = T.define("zyra", {
    base = { hp = 574, hpLvl = 93, regen = 5.5, regenLvl = 0.5, ad = 53, adLvl = 3.2, armor = 29, armorLvl = 4.2, mr = 30, mrLvl = 1.3, ms = 340, range = 575, as = 0.681, asLvl = 0.0211, windupOffset = -0.1542 },
    mana = { 418, 25, 1.4, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "zyra_idle1", run = "zyra_run", death = "zyra_death", runSpeed = 304.4,   -- the run clip's own speed (feet) x skin scale
        len = {
            zyra_attack1 = 1.03, zyra_attack2 = 1.03, zyra_channel = 0.63, zyra_channel_windup = 1.03,
            zyra_dance = 11.2, zyra_death = 4.7, zyra_idle1 = 2.7, zyra_idle2 = 7.27,
            zyra_idle3 = 3.33, zyra_idle4 = 4.57, zyra_idle5 = 0.53, zyra_joke = 5.67,
            zyra_laugh = 6, zyra_recall_loop = 6.73, zyra_recall_loop_windup = 1.63, zyra_run = 1.1,
            zyra_spell2 = 1.03, zyra_spell3 = 1.03, zyra_spell4 = 1.3, zyra_taunt = 6.93,
            zyra_walk = 0.97,
        },
        impact = { zyra_attack1 = 9, zyra_attack2 = 7 },   -- castFrame
    },
    attack = {
        anims = { "zyra_attack1", "zyra_attack2" }, crit = "zyra_attack1",
        snd = { "sfx_Zyra_ZyraBasicAttack", "sfx_Zyra_ZyraBasicAttack2" },
        missile = { vfx = "Zyra_AA_mis", speed = 1700 },
        hit = "Zyra_AA_tar", critHit = "Zyra_AA_tar_crit",
    },
    greet = "vo_Zyra_Move2DStandard",
    killVo = "vo_Zyra_Laugh3DGeneral",
    -- Garden of Thorns: one or two seeds near her every SeedCooldown (max 8, 30 s); Q and E grow them into plants
    -- (ZY.seed / ZY.grow / ZY.plant)
    passive = {
        name = "Garden of Thorns",
        dv = { PlantDuration = 8, PlantBaseDmg = 12, PlantLvlScaling = 4, APRatio = 0.2 },
        calc = {
            SeedCooldown = function(T, v, c) return T.byLevel(13.6, 9.05) end,
            PlantDamage = function(T, v, c) return T.byLevel(15, 75) + v("APRatio") * T.ap() end,
            monstermod = function(T, v, c) return T.byLevel(50, 100) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Deadly Spines: spines across the aim point after 0.625 s; seeds in them become Thorn Spitters
    Q = {
        name = "Deadly Spines", spell = "ZyraQ",
        kind = "custom",
        cd = { 7.5, 7, 6.5, 6, 5.5, 5, 5 }, cost = 55, cast = 0.25, anim = "zyra_spell2", range = 800, radius = 140,
        vfx = { cast = "Zyra_Q_cas_Hand" },
        snd = { hit = false },
        vo = "vo_Zyra_ZyraQ_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 60, 60, 100, 140, 180, 220, 260 }, Effect1Amount = { 60, 60, 100, 140, 180, 220, 260 } },
        calc = {
            InitialDamage = function(T, v, c) return v("BaseDamage") + 0.65 * T.ap() end,
        },
        fire = function(T, ctx)
            local p, sp = ZY.p(T), ctx.sp
            local side = Vector(-ctx.dir.Y, ctx.dir.X)
            local a = ctx.point - side * T.lu(ZY.Q_LEN / 2)
            local b = ctx.point + side * T.lu(ZY.Q_LEN / 2)
            T.vfx("Zyra_Q_Cas", { pos = ctx.point, dir = side })
            local area = T.vfx("Zyra_Q_Team_ID_green", { pos = ctx.point, dir = ctx.dir, track = ZY.Q_DELAY + 0.2 })
            ZY.trail(T, a, side, ZY.Q_LEN, ZY.Q_LEN / ZY.Q_DELAY, "Zyra_Z_Sequence_Impact")
            p.later[#p.later + 1] = { left = T.frames(ZY.Q_DELAY), fn = function()
                T.vfxStop(area)
                T.play("sfx_Zyra_ZyraQ_buffactivate", 0.8)
                ctx.hits = {}
                for _, e in ipairs(T.inLine(a, side, T.lu(ZY.Q_LEN), T.lu(sp.radius))) do
                    if not e.isGrid and T.validTarget(e) then
                        T.hit(ctx, e, 1, { dmg = { calc = "InitialDamage", type = "magic" }, vfx = { hit = "Zyra_Q_Tar" } })
                    end
                end
                ZY.grow(T, function(pos) return ZY.segDist(pos, a, b) <= T.lu(sp.radius / 2 + ZY.Q_SEED) end, "Q")
            end }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Rampant Growth: a seed where she aims, 2 charges; kills speed the recharge
    W = {
        name = "Rampant Growth", spell = "ZyraW",
        kind = "custom",
        cd = 0, cost = 0, anim = "zyra_attack2", range = 850, radius = 45,
        charges = 2, chargeCd = "AmmoRechargeTime",
        vfx = { cast = "Zyra_W_Cas" },
        snd = { hit = false },
        vo = "vo_Zyra_ZyraW_cast3D", voChance = 0.2,
        dv = { KillAmmoRefundMinion = 0.35, KillAmmoRefundChamp = 1, VisionGranted = 2, SeedDuration = 60, Effect1Amount = 0.35, Effect2Amount = 1, Effect3Amount = 2, Effect6Amount = 60, Effect8Amount = { 0, 10, 20, 30, 40, 50, 60 }, Effect9Amount = { 0, 0.4, 0.8, 1.2, 1.6, 2, 2.4 }, AmmoRechargeTime = { 17.5, 16, 14.5, 13, 11.5, 10, 8.5 } },
        fire = function(T, ctx)
            T.play("sfx_Zyra_ZyraW_OnBuffActivate", 0.6)
            ZY.seed(T, ctx.point, ctx.sp.dv.SeedDuration, true)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Grasping Roots: vines along the cast direction root and damage; seeds near them become Vine Lashers
    E = {
        name = "Grasping Roots", spell = "ZyraE",
        kind = "custom",
        cd = 11, cost = { 70, 75, 80, 85, 90, 95 }, cast = 0.25, anim = "zyra_spell3", range = 1150, width = 70, speed = 1150,
        vfx = { cast = "Zyra_E_Cas" },
        snd = { hit = false },
        vo = "vo_Zyra_ZyraE_cast3D", voChance = 0.3,
        dv = { MaxSlowStacks = 2, PheromoneDuration = 4, RootDuration = { 0.75, 1, 1.25, 1.5, 1.75, 2, 2.25 }, BaseDamage = { 25, 60, 95, 130, 165, 200, 235 }, SlowAmountPlantAttack = 30, SlowDurationPlantAttack = 2, Effect1Amount = { 60, 60, 95, 130, 165, 200, 235 }, Effect2Amount = 30, Effect3Amount = 2, Effect4Amount = { 4, 4, 4, 4, 0, 0, 0 }, Effect5Amount = { 1, 1, 1.25, 1.5, 1.75, 2, 2 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.6 * T.ap() end,
        },
        fire = function(T, ctx)
            local sp, r, player, dir = ctx.sp, ctx.rank, ctx.player, ctx.dir
            local from = player.Position
            T.play("sfx_Zyra_ZyraE_OnMissileLaunch", 0.7)
            ZY.trail(T, from, dir, sp.range, sp.speed, "Zyra_E_Sequence_Impact")
            T.launch(ctx, { from = from, dir = dir, range = sp.range, speed = sp.speed, width = sp.width, pierce = true, height = 10,
                vfx = "Zyra_Z_Dummy_Controller",
                spec = { dmg = { calc = "TotalDamage", type = "magic" }, vfx = { hit = "Zyra_E_tar" },
                    onHit = function(T, c, e)
                        if not T.validTarget(e) then return end
                        local sec = T.val(sp.dv.RootDuration, r)
                        T.root(e, sec)
                        T.vfx("Zyra_E_Sequence_Root", { follow = e, track = sec })
                        T.play("sfx_Zyra_ZyraEHold_OnBuffActivate", 0.6)
                    end } })
            -- seeds along the path grow as the vines reach them
            local p = ZY.p(T)
            local b = from + dir * T.lu(sp.range)
            for i = #p.seeds, 1, -1 do
                local s = p.seeds[i]
                if ZY.segDist(s.pos, from, b) <= T.lu(sp.width + ZY.E_SEED) then
                    local along = math.max(0, (s.pos - from):Dot(dir)) / T.lu(1)
                    local pos = s.pos
                    p.later[#p.later + 1] = { left = math.max(1, T.frames(along / sp.speed)), fn = function()
                        ZY.grow(T, function(q) return q:Distance(pos) < 1 end, "E")
                    end }
                end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Stranglethorns: a thicket that damages, enrages her plants in it (10 s, a two-shot flurry, duration reset), and
    -- knocks up after 2 s
    R = {
        name = "Stranglethorns", spell = "ZyraR",
        kind = "custom",
        cd = { 110, 110, 100, 90, 90, 90, 90 }, cost = 100, cast = 0.25, anim = "zyra_spell4", range = 700, radius = 500,
        vfx = { cast = "Zyra_R_cas_Hand" },
        snd = { hit = false },
        vo = "vo_Zyra_ZyraR_cast3D", voChance = 0.8,
        dv = { PlantDamageBonus = 50, KnockupDuration = 1, EnragedBonusHealthPercent = 0.5, BaseDamage = { 200, 200, 300, 400, 400, 400, 400 }, EnragePlantsBonusDamage = 150, Effect1Amount = 1, Effect2Amount = 0.5, Effect3Amount = { 200, 200, 300, 400, 400, 400, 400 }, Effect7Amount = 150 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.7 * T.ap() end,
        },
        fire = function(T, ctx)
            local p, sp, pos = ZY.p(T), ctx.sp, ctx.point
            local rad = T.lu(sp.radius)
            T.vfx("Zyra_R_Cas_Center", { pos = pos, track = ZY.R_DELAY + 0.5 })
            T.vfx("Zyra_R_Outer", { pos = pos, track = ZY.R_DELAY + 0.5 })
            ctx.hits = {}
            for _, e in ipairs(T.enemiesNear(pos, rad)) do
                if not e.isGrid and T.validTarget(e) then T.hit(ctx, e, 1, { dmg = { calc = "TotalDamage", type = "magic" }, vfx = { hit = "Zyra_R_Unit_Ground_Tar" } }) end
            end
            for _, pet in ipairs(p.plants) do
                if pet.alive and not pet.dying and pet.pos:Distance(pos) <= rad then ZY.enrage(T, pet) end
            end
            local th = { pos = pos }
            p.thickets[#p.thickets + 1] = th
            p.later[#p.later + 1] = { left = T.frames(ZY.R_DELAY), fn = function()
                for i, t in ipairs(p.thickets) do if t == th then table.remove(p.thickets, i); break end end
                T.play("sfx_Zyra_ZyraRKnockUp_hit", 0.9)
                T.vfx("Zyra_R_Unit_Impact_Spike", { pos = pos })
                for _, e in ipairs(T.enemiesNear(pos, rad)) do
                    if not e.isGrid and T.validTarget(e) then
                        T.knockUp(e, sp.dv.KnockupDuration)
                        T.vfx("Zyra_R_Unit_Impact", { follow = e })
                    end
                end
            end }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { seeds = {}, plants = {}, later = {}, thickets = {}, firstPlant = {}, lash = {}, seedT = 0, seedN = 0 } end,
        onKill = function(T, player, npc)
            -- Rampant Growth: a kill gives 35% of a charge, a boss 100%
            local st, sp = T.state().s.W, D.W
            if T.rank("W") > 0 and st.recharge then
                local full = T.frames(T.calc(sp, sp.chargeCd, T.rank("W")))
                st.recharge = st.recharge - full * (T.isChampion(npc) and sp.dv.KillAmmoRefundChamp or sp.dv.KillAmmoRefundMinion)
                if st.recharge < 1 then st.recharge = 1 end
            end
        end,
        tick = function(T, player)
            local p = ZY.p(T)
            for i = #p.later, 1, -1 do
                local l = p.later[i]
                l.left = l.left - 1
                if l.left <= 0 then table.remove(p.later, i); l.fn() end
            end
            for i = #p.plants, 1, -1 do if p.plants[i].gone or not p.plants[i].alive then table.remove(p.plants, i) end end
            for h, f in pairs(p.firstPlant) do if not f.alive then p.firstPlant[h] = nil end end
            for h, sl in pairs(p.lash) do
                local any = false
                for id, left in pairs(sl.by) do
                    if left <= 1 then sl.by[id] = nil else sl.by[id] = left - 1; any = true end
                end
                if not any then p.lash[h] = nil end
            end
            -- the garden: one seed, then two, every SeedCooldown
            p.seedT = p.seedT + 1
            if p.seedT >= T.frames(T.calc(D.passive, "SeedCooldown", 1)) then
                p.seedT = 0
                p.seedN = p.seedN + 1
                for k = 1, (p.seedN % 2 == 0) and 2 or 1 do
                    local a = math.random() * 2 * math.pi
                    local d = T.lu(ZY.P_SEED_NEAR + math.random() * (ZY.P_SEED_FAR - ZY.P_SEED_NEAR))
                    local at = player.Position + Vector(math.cos(a), math.sin(a)) * d
                    if T.room():IsPositionInRoom(at, 0) then ZY.seed(T, at, ZY.P_SEED_SEC, false) end
                end
                T.vfx("Zyra_P_cas", { model = true })
            end
            -- a boss standing on a seed for 1 s crushes it
            for i = #p.seeds, 1, -1 do
                local s = p.seeds[i]
                local on = false
                for _, e in ipairs(T.enemiesNear(s.pos, T.lu(40))) do
                    if not e.isGrid and T.isChampion(e) and T.validTarget(e) then on = true end
                end
                s.step = on and s.step + 1 or 0
                if s.step >= T.frames(ZY.SEED_STEP) then
                    T.vfx("Zyra_W_SeedTrap_Trigger", { pos = s.pos })
                    ZY.killSeed(T, i, false)
                end
            end
        end,
        newRoom = function(T)
            local p = ZY.p(T)
            p.seeds, p.plants, p.later, p.thickets, p.firstPlant, p.lash = {}, {}, {}, {}, {}, {}
        end,
    },
}) D = kit.def
