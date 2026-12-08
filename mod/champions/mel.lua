-- Mel. Numbers from ../reference/league/mel (scripts/champ_info.py mel), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local ME = {}
ME.Q_SPEED = 3200                  -- MelQMissile1..10
ME.Q_SPREAD = 50                   -- the bolts land within Radius + 50 of the point (wiki)
ME.W_SPEED = 3000                  -- MelWRetaliationMis
ME.P_SPEED = 1600                  -- the bonus missiles (a guess: the bins give the basic attack's 1600)
ME.E_LINGER = 1.5                  -- the snare's area stays this long where the orb stops (a guess)

function ME.p(T) return T.state().p end
function ME.after(T, sec, fn) local p = ME.p(T); p.jobs[#p.jobs + 1] = { left = T.frames(sec), fn = fn } end

-- Overwhelm: what an enemy's stacks would deal, by Golden Eclipse's rank (rank 0 is its own column in the bins)
function ME.stored(T, n)
    local dv, r = D.R.dv, T.rank("R")
    local flat = (dv.BasePassiveFlatDamage[r + 1] or dv.BasePassiveFlatDamage[1]) + 0.1 * T.ap()
    local per = (dv.BasePassiveStackDamage[r + 1] or dv.BasePassiveStackDamage[1]) + 0.0075 * T.ap()
    return flat + per * n
end
-- every instance of her damage adds a stack (5 s, refreshed); the execute check runs once the hit has landed
function ME.stack(T, e)
    local p = ME.p(T)
    local h = GetPtrHash(e)
    local s = p.ow[h]
    if not s then
        s = { e = e, n = 0 }
        p.ow[h] = s
        T.play("sfx_Mel_MelMark_buffactivate", 0.4)
    end
    s.n = s.n + 1
    s.left = T.frames(D.passive.dv.OverwhelmDuration)
    s.check = true
    local hp = T.leagueHp(e)
    local stage = ME.stored(T, s.n) >= hp * 0.6 and 2 or 1
    if stage ~= s.stage then
        s.stage = stage
        T.vfxStop(s.fx)
        s.fx = T.vfx(stage == 2 and "Mel_P_Stack_Threatening" or "Mel_P_Stacks", { follow = e, height = T.midHeight(e) + 40, track = 60 })
        if stage == 2 then T.play("sfx_Mel_MelMark_execute_ready_buffactivate", 0.5) end
    end
end
function ME.drop(T, h)
    local p = ME.p(T)
    local s = p.ow[h]
    if s then T.vfxStop(s.fx); p.ow[h] = nil end
end
function ME.owTick(T)
    local p = ME.p(T)
    for h, s in pairs(p.ow) do
        local e = s.e
        s.left = s.left - 1
        if s.left <= 0 or not e:Exists() or e:IsDead() then ME.drop(T, h)
        elseif s.check then
            s.check = nil
            if ME.stored(T, s.n) >= T.leagueHp(e) then
                ME.drop(T, h)
                local big = T.isChampion(e)
                T.vfx(big and "Mel_P_Detonate" or "Mel_P_Detonate_Minion", { pos = e.Position, height = T.midHeight(e) })
                T.play(big and "sfx_Mel_MelExecute_champion" or "sfx_Mel_MelExecute_minion", big and 1 or 0.6)
                e:Kill()
            end
        end
    end
end

-- Searing Brilliance's bonus missiles: three more for each ability cast (up to nine, 5 s), fired with her next attack
function ME.bonusAdd(T)
    local p, dv = ME.p(T), D.passive.dv
    p.bonus = math.min(dv.MaxPassiveBonusMissiles, p.bonus + dv.PassiveBonusMissiles)
    p.bonusLeft = T.frames(dv.BonusAttackDuration)
    T.vfxStop(p.handFx)
    p.handFx = T.vfx("Mel_P_Hand", { model = true, track = dv.BonusAttackDuration })
end
function ME.bonusFire(T, player, t)
    local p = ME.p(T)
    local n = p.bonus
    p.bonus, p.bonusLeft = 0, 0
    T.vfxStop(p.handFx); p.handFx = nil
    local ctx = { key = "passive", sp = D.passive, rank = 1, player = player, dir = T.dirTo(player.Position, t.Position) }
    for i = 1, n do
        ME.after(T, (i - 1) * 0.05, function()
            if not T.validTarget(t) then return end
            local side = Vector(-ctx.dir.Y, ctx.dir.X) * ((i % 2 == 0) and 20 or -20)
            T.launch(ctx, { from = player.Position + side, target = t, speed = ME.P_SPEED, height = 60, vfx = "Mel_P_mis",
                onArrive = function(T, c, e)
                    T.vfx("Mel_P_mis_tar", { follow = e, height = T.midHeight(e) })
                    T.play(i % 2 == 0 and "sfx_Mel_MelPassiveBonusMissileRight_OnHit" or "sfx_Mel_MelPassiveBonusMissileLeft_OnHit", 0.4)
                    T.damage(player, e, T.calc(D.passive, "PassiveBonusMissileDamage", 1), "magic")
                end })
        end)
    end
end

-- Radiant Barrage: Count bolts over half a second, each landing somewhere within Radius + 50 of the point and
-- blowing up in 140: InitialDamage to an enemy the first time, SubsequentDamage after; a champion hit takes
-- CDRefundChampHit off the cooldown (once a cast)
function ME.barrage(T, ctx)
    local sp, player = ctx.sp, ctx.player
    local n = T.val(sp.dv.Count, ctx.rank)
    local struck, refunded = {}, false
    for i = 1, n do
        ME.after(T, (i - 1) * sp.dv.PostCastTime / n, function()
            local a, r = math.random() * 2 * math.pi, math.sqrt(math.random()) * T.lu(sp.dv.Radius + ME.Q_SPREAD)
            local to = ctx.point + Vector(math.cos(a), math.sin(a)) * r
            local from = player.Position
            local d = to - from
            local len = math.max(1, d:Length())
            T.play("sfx_Mel_MelQ_missilecast", 0.3)
            local m = T.launch({ key = "Q", sp = sp, rank = ctx.rank, player = player, dir = d * (1 / len), hits = {} },
                { from = from, dir = d * (1 / len), range = len / T.lu(1), speed = ME.Q_SPEED, pierce = true, spec = {}, height = 60, vfx = "Mel_Q_mis" })
            m.onEnd = function(T, c, pos)
                T.vfx("Mel_Q_AoE", { pos = pos })
                T.play("sfx_Mel_MelQ_hitlocation", 0.4)
                for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.radius))) do
                    if not e.isGrid and T.validTarget(e) then
                        local h = GetPtrHash(e)
                        local dmg = struck[h] and T.calc(sp, "SubsequentDamage", ctx.rank) or T.calc(sp, "InitialDamage", ctx.rank)
                        struck[h] = (struck[h] or 0) + 1
                        T.damage(player, e, dmg, "magic")
                        T.vfx("Mel_Q_tar_hit", { follow = e, height = T.midHeight(e) })
                        T.play(struck[h] == n and "sfx_Mel_MelQ_hit_fullcombo" or "sfx_Mel_MelQ_hit", 0.5)
                        if not refunded and T.isChampion(e) then
                            refunded = true
                            local st = T.state().s.Q
                            st.cd = math.max(0, st.cd - T.frames(T.calc(sp, "CDRefundChampHit", ctx.rank)))
                        end
                    end
                end
            end
        end)
    end
end

-- Rebuttal: for 0.75 s a nova of 400 around her destroys enemy projectiles; each one sends a bolt back at whoever
-- fired it (InitialDamage the first time, SubsequentDamage after, at most MaxRetaliation an enemy)
function ME.wTick(T, player)
    local p = ME.p(T)
    local w = p.w
    if not w then return end
    w.left = w.left - 1
    for _, ent in ipairs(Isaac.FindInRadius(player.Position, T.lu(D.W.dv.Radius), EntityPartition.BULLET)) do
        local pr = ent:ToProjectile()
        if pr and not pr:IsDead() then
            T.vfx("Mel_W_reflect_tar", { pos = pr.Position })
            local src = pr.SpawnerEntity
            local from = pr.Position
            pr:Remove()
            if src and T.validTarget(src) then
                local h = GetPtrHash(src)
                local k = w.n[h] or 0
                if k < D.W.dv.MaxRetaliation then
                    w.n[h] = k + 1
                    if not w.said then w.said = true; T.vo("vo_Mel_Spell3DWReflect", 0.5) end
                    T.launch(w.ctx, { from = from, target = src, speed = ME.W_SPEED, height = 60, vfx = "Mel_W_RetaliationMis",
                        onArrive = function(T, c, e)
                            T.vfx("Mel_W_RetaliationMis_Tar", { follow = e, height = T.midHeight(e) })
                            T.damage(player, e, T.calc(D.W, k == 0 and "InitialDamage" or "SubsequentDamage", w.ctx.rank), "magic")
                        end })
                end
            end
        end
    end
    if w.left <= 0 then p.w = nil end
end

-- Solar Snare: the orb flies 1000 at 1100 through enemies, rooting those its center hits for RootDurationMin to
-- RootDurationMax by how far it had gone (and Damage). Around it an area grows to 230 over half a second, 8 ticks
-- a second of AreaDamagePerSecond / 8 and a short slow, and stays a moment where the orb stops.
function ME.eTick(T, player)
    local p = ME.p(T)
    local e = p.e
    if not e then return end
    e.age = e.age + 1
    if e.landed then
        e.linger = e.linger - 1
        if e.linger <= 0 then T.vfxStop(e.fx); p.e = nil; return end
    end
    local pos = e.landed or e.m.pos
    T.moveVfx(e.fx, pos)
    if e.age % 4 == 0 then
        local sp = D.E
        local r = T.lu(sp.dv.MaxAreaRadius) * math.min(1, e.age / T.frames(sp.dv.TimeToMaxRadius))
        local dmg = T.calc(sp, "AreaDamagePerSecond", e.rank) / sp.dv.AreaTicksPerSecond
        for _, t in ipairs(T.enemiesNear(pos, r)) do
            if not t.isGrid and T.validTarget(t) then
                T.damage(player, t, T.isChampion(t) and dmg or dmg * sp.dv.MinionMod, "magic")
                T.slow(t, T.val(sp.dv.AreaSlowAmount, e.rank), sp.dv.AreaSlowDuration)
            end
        end
    end
end

local kit = T.define("mel", {
    base = { hp = 590, hpLvl = 107, regen = 6, regenLvl = 0.55, ad = 52, adLvl = 3.3, armor = 21, armorLvl = 5.4, mr = 30, mrLvl = 1.3, ms = 330, range = 550, as = 0.625, asLvl = 0.0275, windupOffset = -0.144 },
    mana = { 455, 38, 1.8, 0.18 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle1", run = "run_fast", death = "death", runSpeed = 398.8,   -- the run clip's own speed (feet) x skin scale
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            attack1 = 2.23, attack1emp = 1.73, attack1emp_torun = 1.63, attack1torun = 1.77,
            attack1torunfast = 2.03, ["attack2-new"] = 2.7, attack2torun = 1.77, attack2torunfast = 2,
            attackemptorunfast = 2.03, attacktoidle = 1.13, channel = 0.5, channel_loop = 1.83,
            dance_in = 0.4, dance_loop = 5, death = 3.97, idle1 = 3.03,
            idle_torun_v1 = 2.13, idle_torun_var2 = 2.17, idle_torunfast = 2.07, idle_torunhomeguard = 2.13,
            idlein_left = 3.83, idlein_right = 2.77, joke_in = 6, joke_loop = 3.2,
            knockup = 0.93, knockup_in = 0.3, laugh = 4.9, recall = 8.7,
            recall_winddown = 3.3, respawn = 4.83, run = 1.77, run_fast = 2.03,
            run_faster = 2.03, run_fasttoslow = 2.5, run_homeguard = 2.03, runfast_toidle = 2.77,
            spell1 = 4.1, spell1_movingback = 1.3, spell1_movingfwd = 0.87, spell1_movingleft = 1.3,
            spell1_movingright = 1.3, spell1_torunfast = 2.6, spell1_torunslow = 1.67, spell1_torunslow_neg180 = 1.63,
            spell1dash = 1.23, spell1dash_back = 1.23, spell1dash_left = 1.23, spell1dash_right = 1.23,
            spell2 = 2.57, spell2_running = 2.07, spell2toidle = 2.73, spell2torunslow = 1.4,
            spell3 = 3.9, spell3_torun = 2.23, spell3_torunfast = 2.6, spell3dash = 1.23,
            spell4 = 1.13, spell4_toidle = 3.07, spell4_torunfast = 2.53, spell4_torunslow = 2.3,
            stun = 1.7, taunt = 4.93,
        },
        impact = { attack1 = 7.5 },   -- castFrame
    },
    attack = {
        anims = { "attack1" },
        snd = { "sfx_Mel_MelBasicAttack" },
        missile = { vfx = "Mel_BasicAttack_mis", speed = 1600 },
        hit = "Mel_BasicAttack_tar", critHit = "Mel_BasicAttack_tar_crit",
    },
    greet = "vo_Mel_FirstEncounter3DGeneral",
    killVo = "vo_Mel_Kill3DGeneral",
    -- Searing Brilliance: Overwhelm on every hit (ME.stack / ME.owTick, executes when the stored damage is more than
    -- the enemy's health) and the bonus missiles after an ability (ME.bonusAdd / ME.bonusFire)
    passive = {
        name = "Searing Brilliance",
        dv = { OverwhelmDuration = 5, BonusAttackDuration = 5, PassiveBonusMissiles = 3, MaxPassiveBonusMissiles = 9 },
        calc = {
            PassiveBonusMissileDamage = function(T, v, c) return T.byLevel(4, 30) + 0.04 * T.ap() end,
            PassiveFlatDamage = function(T, v, c) return ME.stored(T, 0) end,
            PassiveStackDamage = function(T, v, c) return ME.stored(T, 1) - ME.stored(T, 0) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Radiant Barrage: ME.barrage
    Q = {
        name = "Radiant Barrage", spell = "MelQ",
        kind = "custom",
        cd = { 10, 10, 9, 8, 7, 6, 6 }, cost = { 70, 75, 80, 85, 90, 90 }, cast = 0.35, anim = "spell1", range = 950, radius = 140,
        vfx = { cast = "Mel_Q_cas" },
        snd = { mis = false, hit = false },
        vo = "vo_Mel_MelQ_cast3D", voChance = 0.3,
        dv = { Count = { 5, 6, 7, 8, 9, 10, 11 }, BaseDamageInitial = 60, BaseDamageSubsequent = { 1, 6, 11, 16, 21, 26, 31 }, APRatioInitial = 0.25, APRatioSubsuquent = 0.09, Radius = 200, PostCastTime = 0.5 },
        calc = {
            InitialDamage = function(T, v, c) return v("BaseDamageInitial") + v("APRatioInitial") * T.ap() end,
            SubsequentDamage = function(T, v, c) return v("BaseDamageSubsequent") + v("APRatioSubsuquent") * T.ap() end,
            TotalDamageTT = function(T, v, c) return (v("BaseDamageInitial") + ((v("COUNT") + -1)) * (v("BaseDamageSubsequent"))) + ((v("APRatioInitial") + ((v("COUNT") + -1)) * (v("APRatioSubsuquent")))) * T.ap() end,
            CDRefundChampHit = function(T, v, c) return T.byLevel(0.5, 1) end,   -- wiki: 0.5 to 1 s (by level is a guess)
        },
        dmg = { calc = "InitialDamage", type = "magic" },
        fire = function(T, ctx)
            T.vfx("Mel_Q_warning_small_red", { pos = ctx.point, track = ctx.sp.dv.PostCastTime + 0.3 })
            ME.barrage(T, ctx)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Rebuttal: ME.wTick reflects; the shield and move speed are here
    W = {
        name = "Rebuttal", spell = "MelW",
        kind = "self",
        cd = { 38, 38, 35, 33, 29, 26, 26 }, cost = { 80, 60, 40, 20, 0, 0 }, cast = 0, anim = "spell2",
        snd = { mis = false, hit = false },
        vo = "vo_Mel_MelW_cast3D", voChance = 0.3,
        dv = { Duration = 0.75, BuffDuration = 2, Radius = 400, BaseShield = { 10, 50, 90, 130, 170, 210, 250 }, BaseDamageInitial = { 25, 35, 45, 55, 65, 75, 85 }, BaseDamageSubsequent = { 0, 5, 10, 15, 20, 25, 30 }, MaxRetaliation = 7 },
        calc = {
            TotalShield = function(T, v, c) return v("BaseShield") + 0.5 * T.ap() end,
            TotalMS = function(T, v, c) return T.byLevel(0.1, 0.3) + 0.0004 * T.ap() end,
            InitialDamage = function(T, v, c) return v("BaseDamageInitial") + 0.1 * T.ap() end,
            SubsequentDamage = function(T, v, c) return v("BaseDamageSubsequent") end,   -- the bins give no AP ratio for it
        },
        pct = { TotalMS = true },
        dmg = { calc = "InitialDamage", type = "magic" },
        fire = function(T, ctx)
            local p, sp, r = ME.p(T), ctx.sp, ctx.rank
            T.vfx("Mel_W_Shockwave", { pos = ctx.player.Position })
            T.vfx("Mel_W_BlackHole", { model = true, track = sp.dv.Duration })
            T.vfx("Mel_W_AvatarGlow", { model = true, track = sp.dv.Duration })
            T.vfx("Mel_W_Buff", { model = true, track = sp.dv.BuffDuration })
            T.shield(T.calc(sp, "TotalShield", r), sp.dv.BuffDuration)
            T.buff("melw", { ms = T.calc(sp, "TotalMS", r), seconds = sp.dv.BuffDuration,
                onEnd = function() T.play("sfx_Mel_MelWShield_buffdeactivate", 0.6) end })
            p.w = { left = T.frames(sp.dv.Duration), n = {}, ctx = { key = "W", sp = sp, rank = r, player = ctx.player, dir = ctx.dir } }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Solar Snare: ME.eTick keeps the area going
    E = {
        name = "Solar Snare", spell = "MelE",
        kind = "custom",
        cd = { 11, 11, 10.5, 10, 9.5, 9, 9 }, cost = { 50, 60, 70, 80, 90, 90 }, cast = 0.25, anim = "spell3", range = 1000, width = 150, speed = 1100,
        vfx = { cast = "Mel_E_cas" },
        snd = { mis = false, hit = false },
        vo = "vo_Mel_MelE_cast3D", voChance = 0.3,
        dv = { RootDurationMin = { 0.75, 0.8, 0.85, 0.9, 0.95, 1, 1.05 }, RootDurationMax = { 1.45, 1.6, 1.75, 1.9, 2.05, 2.2, 2.35 }, BaseDamage = { 15, 60, 105, 150, 195, 240, 285 }, BaseAreaDamage = { 4, 16, 28, 40, 52, 64, 76 }, AreaAPRatio = 0.08, AreaSlowAmount = { 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45 }, AreaSlowDuration = 0.25, MinionMod = 0.5, MaxAreaRadius = 230, TimeToMaxRadius = 0.5, AreaTicksPerSecond = 8, DoTDuration = 0.5 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 0.7 * T.ap() end,
            AreaDamagePerSecond = function(T, v, c) return v("BaseAreaDamage") + v("AreaAPRatio") * T.ap() end,
            MinionModTooltip = function(T, v, c) return (1 + (-1) * (v("MinionMod"))) end,
        },
        pct = { MinionModTooltip = true },
        dmg = { calc = "Damage", type = "magic" },
        fire = function(T, ctx)
            local p, sp, r = ME.p(T), ctx.sp, ctx.rank
            if p.e then T.vfxStop(p.e.fx) end
            T.play("sfx_Mel_MelE_OnMissileLaunch", 0.8)
            ctx.hits = {}
            local m
            m = T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = sp.speed, width = 40, pierce = true, height = 60, vfx = "Mel_E_primary_mis",
                spec = { dmg = { calc = "Damage", type = "magic" },
                    onHit = function(T, c, e)
                        if not T.validTarget(e) then return end
                        local f = math.max(0, math.min(1, 1 - m.left / T.lu(sp.range)))
                        local lo, hi = T.val(sp.dv.RootDurationMin, r), T.val(sp.dv.RootDurationMax, r)
                        T.root(e, lo + (hi - lo) * f)
                        T.vfx("Mel_E_Root", { follow = e, track = lo + (hi - lo) * f })
                        T.play("sfx_Mel_MelE_hit_root_" .. (T.isChampion(e) and "champion" or "minion") .. "_buffactivate", 0.7)
                    end } })
            m.onEnd = function(T, c, pos)
                local e = p.e
                if e and e.m == m then e.landed, e.linger = pos, T.frames(ME.E_LINGER); T.play("sfx_Mel_MelE_hit_edge", 0.6) end
            end
            p.e = { m = m, rank = r, age = 0, fx = T.vfx("Mel_E_AoE", { pos = ctx.player.Position, track = 4 }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Golden Eclipse: every enemy with Overwhelm takes UltFlatDamage plus UltStackDamage a stack
    R = {
        name = "Golden Eclipse", spell = "MelR",
        kind = "self",
        cd = { 120, 120, 100, 80, 80, 80, 60 }, cost = 100, cast = 0.75, anim = "spell4",
        vfx = { cast = "Mel_R_cas" },
        snd = { mis = false, hit = false },
        vo = "vo_Mel_MelR_cast3D", voChance = 0.7,
        dv = { BasePassiveStackDamage = { 2, 3, 4, 5, 6, 7, 8 }, BasePassiveFlatDamage = { 50, 60, 70, 80, 90, 100, 110 }, BaseUltStackDamage = { 1, 4, 7, 10, 13, 16, 19 }, BaseUltFlatDamage = { 50, 125, 200, 275, 350, 425, 500 }, DisintegrateDelay = 0.9, FlatMinionMod = 0.55 },
        calc = {
            PassiveStackDamage = function(T, v, c) return v("BasePassiveStackDamage") + 0.0075 * T.ap() end,
            PassiveFlatDamage = function(T, v, c) return v("BasePassiveFlatDamage") + 0.1 * T.ap() end,
            UltStackDamage = function(T, v, c) return v("BaseUltStackDamage") + 0.04 * T.ap() end,
            UltFlatDamage = function(T, v, c) return v("BaseUltFlatDamage") + 0.3 * T.ap() end,
        },
        dmg = { calc = "UltFlatDamage", type = "magic" },
        canCast = function(T, ctx) return next(ME.p(T).ow) ~= nil end,   -- League: an enemy champion has Overwhelm
        fire = function(T, ctx)
            local p, sp, r = ME.p(T), ctx.sp, ctx.rank
            local list = {}
            for _, s in pairs(p.ow) do list[#list + 1] = s end
            for _, s in ipairs(list) do
                local e = s.e
                if T.validTarget(e) then
                    T.vfx("Mel_R_tar", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Mel_MelR_enemy_hit", 0.6)
                    local flat = T.calc(sp, "UltFlatDamage", r)
                    if not T.isChampion(e) then flat = flat * sp.dv.FlatMinionMod end
                    T.damage(ctx.player, e, flat + T.calc(sp, "UltStackDamage", r) * s.n, "magic")
                    if not e:Exists() or e:IsDead() or e.HitPoints <= 0 then
                        T.vfx("Mel_R_kill_tar", { pos = e.Position })
                        T.play("sfx_Mel_MelR_enemy_execute", 0.7)
                    end
                end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { ow = {}, jobs = {}, bonus = 0, bonusLeft = 0 } end,
        tick = function(T, player)
            local p = ME.p(T)
            for i = #p.jobs, 1, -1 do
                local j = p.jobs[i]
                j.left = j.left - 1
                if j.left <= 0 then table.remove(p.jobs, i); j.fn() end
            end
            if p.bonusLeft > 0 then
                p.bonusLeft = p.bonusLeft - 1
                if p.bonusLeft == 0 then p.bonus = 0; T.vfxStop(p.handFx); p.handFx = nil end
            end
            ME.wTick(T, player)
            ME.eTick(T, player)
            ME.owTick(T)
        end,
        onCast = function(T, ctx) ME.bonusAdd(T) end,
        dealing = function(T, e, dmg, kind)
            if e.isGrid then return end
            ME.stack(T, e)
        end,
        attackAnim = function(T, n, player, t)
            if ME.p(T).bonus > 0 then return "attack1", "sfx_Mel_MelBasicAttackEnhanced" end
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid then return end
            if ME.p(T).bonus > 0 then ME.bonusFire(T, player, t) end
        end,
        onKill = function(T, player, npc) ME.drop(T, GetPtrHash(npc)) end,
        newRoom = function(T)
            local p = ME.p(T)
            for h in pairs(p.ow) do ME.drop(T, h) end
            p.jobs, p.w = {}, nil
            if p.e then T.vfxStop(p.e.fx); p.e = nil end
        end,
    },
}) D = kit.def
