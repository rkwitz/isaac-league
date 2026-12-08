-- Corki. Numbers from ../reference/league/corki (scripts/champ_info.py corki), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local CO = {}
-- Valkyrie's burn: standing in a patch keeps an enemy burning for 1 s more; it takes a tick every 0.5 s, at most
-- MaximumTicks in all
function CO.burn(e, rank)
    local p = T.state().p
    local h = GetPtrHash(e)
    local b = p.burn[h]
    if not b then b = { e = e, n = 0, t = 0, rank = rank }; p.burn[h] = b end
    b.untilF = T.frame() + T.frames(D.W.dv.Linger)
end

local kit = T.define("corki", {
    base = { hp = 610, hpLvl = 100, regen = 5.5, regenLvl = 0.55, ad = 52, adLvl = 2.5, armor = 27, armorLvl = 4.5, mr = 33, mrLvl = 1.1, ms = 325, range = 550, as = 0.644, asLvl = 0.028, windupOffset = 0 },
    mana = { 350, 40, 1.48, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "corki_idle1", run = "corki_run", death = "corki_death", runSpeed = 325,   -- TODO runSpeed: feet not found, base MS used
        len = {
            corki_additivebomb = 0.07, corki_attack1 = 1.03, corki_attack2 = 1.03, corki_buffbones = 0.03,
            corki_channel = 1.03, corki_channel_windup = 1.03, corki_dance = 2.1, corki_death = 1.4,
            corki_idle1 = 1.03, corki_idle2 = 1.03, corki_idle3 = 1.03, corki_laugh = 1.03,
            corki_run = 1.03, corki_run_to_idle = 1.37, corki_runwithbomb = 1.03, corki_spell1 = 1.03,
            corki_spell2 = 0.83, corki_spell2_loop = 0.17, corki_spell2_to_idle = 0.43, corki_spell2_withbomb = 0.83,
            corki_spell2_withbomb_loop = 0.17, corki_spell2_withbomb_to_idle = 0.43, corki_spell3 = 1.03, corki_spell4 = 1.03,
            corki_taunt = 1.73,
        },
        impact = { corki_attack1 = 5.5, corki_attack2 = 5.5 },   -- castFrame
    },
    attack = {
        anims = { "corki_attack1", "corki_attack2" }, crit = "corki_attack2",
        snd = { "sfx_Corki_CorkiBasicAttack", "sfx_Corki_CorkiBasicAttack2" },
        missile = { vfx = "Corki_BA_mis", speed = 2000 },
        hit = "Corki_BA_tar", critHit = "Corki_BA_tar_crit",
    },
    greet = "vo_Corki_Move2DStandard",
    killVo = "vo_Corki_Laugh3DGeneral",
    -- Hextech Munitions: his attacks add 20% of his AD as true damage (crits raise it too). League no longer sends
    -- him The Package, so the bin's leftover Package values do nothing.
    passive = {
        name = "Hextech Munitions",
        dv = { AttackConversion = 0.2, InitialCD = 10, PackageDuration = 45, BonusMS = 0.4, SubsequentCD = 5 },
        calc = {
            BasicAttackTOOLTIP = function(T, v, c) return v("AttackConversion") * T.totalAd() end,
            CriticalStrikeTOOLTIP = function(T, v, c) return (c("BasicAttackTOOLTIP")) * (1 * (1 + T.critDamage())) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Phosphorus Bomb: a bomb (1100 speed) to a point within 825 bursting in 250 for TotalDamage magic
    Q = {
        name = "Phosphorus Bomb", spell = "PhosphorusBomb",
        kind = "circle",
        cd = { 8, 9, 8.5, 8, 7.5, 7, 7 }, cost = { 60, 65, 70, 75, 80, 80 }, cast = 0.25, anim = "corki_spell1", range = 825, radius = 250,
        vfx = { cast = "Corki_Q_cas" },
        dv = { BaseDamage = { 15, 60, 105, 150, 195, 240, 285 }, RevealDuration = 6, ADRatio = 1.25, APRatio = 1, Speed = 1100 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local pos = ctx.point
            local d = pos:Distance(player.Position)
            local travel = math.max(0.227, d / T.lu(sp.dv.Speed))
            T.vfx("Corki_Q_Indicator_Red", { pos = pos, track = travel })
            T.launch(ctx, { dir = ctx.dir, range = d / T.lu(1), speed = sp.dv.Speed, width = 1, vfx = "Corki_Q_Mis", height = 90, pierce = true, spec = {} })   -- a visual: the zone does the work
            T.zone(ctx, pos, { radius = sp.radius, delay = travel,
                spec = { dmg = sp.dmg, vfx = { hit = "Corki_Q_tar" }, snd = { hit = false } },
                onLand = function(T, c, z) T.vfx("Corki_Q_tar_child", { pos = pos }); T.play("sfx_Corki_PhosphorusBomb_boom", 0.9) end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Valkyrie: he flies 300-600 toward the point at 650 + his move speed, leaving up to 3 blazing patches (200) for
    -- 2.5 s; enemies in them burn (CO.burn) for a fifth of MaximumDamage every 0.5 s
    W = {
        name = "Valkyrie", spell = "CarpetBomb",
        kind = "circle",
        cd = { 20, 20, 18, 16, 14, 12, 12 }, cost = { 80, 85, 90, 95, 100, 100 }, anim = "corki_spell3", range = 600, radius = 200, minRange = 300,
        vfx = { cast = "Corki_W_cas" },
        dv = { BaseDamage = { 75, 150, 225, 300, 375, 450, 525 }, APRatio = 1.5, TrailDuration = 2.5, TicksPerSecond = 2, MaximumTicks = 5, DamageRadius = 200, DashSpeedBase = 650, DashSpeedRatio = 1, MinimumRange = 300, MaximumRange = 600, ADRatio = 2, Linger = 1, Patches = 3 },
        calc = {
            MaximumDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() + v("ADRatio") * T.bonusAd() end,
            DashSpeed = function(T, v, c) return v("DashSpeedBase") + v("DashSpeedRatio") * T.ms() end,
        },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            local from, to = player.Position, ctx.point
            local len = to:Distance(from)
            T.play("sfx_Corki_ValkyrieSound_OnBuffActivate", 0.8)
            local trail = T.vfx("Corki_W_buff_speed", { model = true, track = 2 })
            local dropped = 0
            local function drop(pos)
                dropped = dropped + 1
                T.zone(ctx, pos, { radius = sp.dv.DamageRadius, seconds = sp.dv.TrailDuration, every = 0.1, spec = false, vfx = "Corki_W_AoE_ground",
                    onTick = function(T, c, z)
                        for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.dv.DamageRadius))) do
                            if not e.isGrid then CO.burn(e, r) end
                        end
                    end })
                T.play("sfx_Corki_Valkyrie_boom", 0.6)
            end
            drop(from)
            T.state().p.valk = { from = from, step = len / sp.dv.Patches, drop = function(pos) if dropped < sp.dv.Patches then drop(pos) end end }
            T.dash(ctx, to, T.calc(sp, "DashSpeed", r), { onEnd = function(T, c, pos)
                T.vfxStop(trail)
                T.state().p.valk = nil
                T.play("sfx_Corki_ValkyrieSound_OnBuffDeactivate", 0.6)
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Gatling Gun: for 4 s, every 0.25 s a burst into a 35 degree cone (600) toward the cursor for a sixteenth of
    -- TotalDamage physical. (Its armor/MR shred is one of the enemy stat cuts we skip.)
    E = {
        name = "Gatling Gun", spell = "GGun",
        kind = "self",
        cd = 12, cost = { 50, 55, 60, 65, 70, 70 }, range = 600, angle = 35,
        dv = { BaseDamage = { 30, 80, 130, 180, 230, 280, 330 }, ADRatio = 2.4, SprayDuration = 4, TicksPerSecond = 4, ShredMax = { -10, -12, -14, -16, -18, -20, -22 }, ShredCap = 4, ShredDuration = 2 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() end,
        },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            T.play("sfx_Corki_GGun_OnBuffActivate", 0.8)
            T.vfxStop(p.gun and p.gun.fx)
            p.gun = { ctx = ctx, left = T.frames(sp.dv.SprayDuration), t = 0, fx = T.vfx("Corki_E_cas", { model = true, track = sp.dv.SprayDuration }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Missile Barrage (ammo: 4, one back every 20 s; 2 when learned): a missile (1300, 2000 speed, 80 wide) bursting on
    -- the first enemy for RSmallMissileDamage in 200; every third is the Big One: 1500 range, double damage, 300 burst.
    -- His attacks on champions take AttackRefund off the recharge.
    R = {
        name = "Missile Barrage", spell = "MissileBarrage",
        kind = "line",
        cd = 2, cost = 35, cast = 0.175, anim = "corki_spell4", range = 1300, width = 40, speed = 2000,
        charges = 4, chargeCd = "AmmoRechargeTime",
        dv = { BaseDamage = { 10, 100, 190, 280, 370, 460, 550 }, ADRatio = 0.9, RBaseMissileRadius = 200, RBigOneMissileRadius = 300, RBigOneMultiplier = 2, CDReductionOnHit = 2, MaxAmmoTOOLTIP = 4, AmmoWhenLearned = 2, AmmoRechargeTime = 20, BigRange = 1500 },
        calc = {
            RSmallMissileDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() end,
            RBigMissileDamage = function(T, v, c) return (c("RSmallMissileDamage")) * (v("RBigOneMultiplier")) end,
            AttackRefund = function(T, v, c) return (1 + 2 * T.crit()) * (v("CDReductionOnHit")) end,
        },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            p.shots = (p.shots or 0) + 1
            local big = p.shots % 3 == 0
            local radius = big and sp.dv.RBigOneMissileRadius or sp.dv.RBaseMissileRadius
            T.play(big and "sfx_Corki_MissileBarrageMissile2_OnMissileLaunch" or "sfx_Corki_MissileBarrageMissile_OnMissileLaunch", 0.8)
            T.launch(ctx, { range = big and sp.dv.BigRange or sp.range, speed = sp.speed, width = sp.width, vfx = big and "Corki_R_mis_big" or "Corki_R_mis", height = 70,
                onArrive = function(T, c, e)
                    local pos = e.Position
                    c.hits = {}
                    T.vfx(big and "Corki_R_tar_big" or "Corki_R_tar", { pos = pos, height = 30 })
                    T.play(big and "sfx_Corki_MissileBarrageMissile2_boom" or "sfx_Corki_MissileBarrageMissile_boom", 0.9)
                    for _, x in ipairs(T.enemiesNear(pos, T.lu(radius))) do
                        if not x.isGrid then
                            T.hit(c, x, 1, { dmg = { calc = big and "RBigMissileDamage" or "RSmallMissileDamage", type = "physical" }, vfx = { hit = "Corki_R_MB_tar_01" }, snd = { hit = false } })
                        end
                    end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { burn = {} } end,
        onAutoHit = function(T, player, t, dealt, crit)
            if t.isGrid then return end
            T.damage(player, t, D.passive.dv.AttackConversion * T.totalAd() * (crit and (1 + T.critDamage()) or 1), "true")
            local st = T.state().s.R
            if T.isChampion(t) and st.recharge and T.rank("R") > 0 then
                st.recharge = math.max(1, st.recharge - T.frames(T.calc(D.R, "AttackRefund", T.rank("R"))))
            end
        end,
        tick = function(T, player)
            local p, K = T.state().p, T.state()
            -- Missile Barrage starts with 2 of its 4 missiles
            if T.rank("R") > 0 and not p.rInit then
                p.rInit = true
                K.s.R.charges = D.R.dv.AmmoWhenLearned
                K.s.R.recharge = T.frames(D.R.dv.AmmoRechargeTime)
            end
            local v = p.valk
            if v and player.Position:Distance(v.from) >= T.lu(v.step) then v.from = player.Position; v.drop(player.Position) end
            local now = T.frame()
            for h, b in pairs(p.burn) do
                if not T.validTarget(b.e) or b.n >= D.W.dv.MaximumTicks or now > b.untilF then p.burn[h] = nil
                else
                    b.t = b.t - 1
                    if b.t <= 0 then
                        b.t = T.frames(1 / D.W.dv.TicksPerSecond)
                        b.n = b.n + 1
                        T.damage(player, b.e, T.calc(D.W, "MaximumDamage", b.rank) / D.W.dv.MaximumTicks, "magic")
                        T.vfx(T.isChampion(b.e) and "Corki_W_Burn_champion" or "Corki_W_Burn_minion", { follow = b.e, height = T.midHeight(b.e) })
                    end
                end
            end
            local g = p.gun
            if g then
                g.left = g.left - 1
                g.t = g.t + 1
                local sp = D.E
                if g.t >= T.frames(1 / sp.dv.TicksPerSecond) then
                    g.t = 0
                    local d = T.mouse() - player.Position
                    local dir = d:Length() > 0.01 and d:Normalized() or Vector(1, 0)
                    g.ctx.dir = dir
                    T.vfx("Corki_E_cas_child", { model = true, dir = dir })
                    local per = T.calc(sp, "TotalDamage", g.ctx.rank) / (sp.dv.SprayDuration * sp.dv.TicksPerSecond)
                    for _, e in ipairs(T.inCone(player.Position, dir, sp.range, sp.angle)) do
                        if not e.isGrid then
                            T.damage(player, e, per, "physical")
                            T.vfx("Corki_E_tar", { follow = e, height = T.midHeight(e) })
                        end
                    end
                end
                if g.left <= 0 then T.vfxStop(g.fx); p.gun = nil; T.play("sfx_Corki_GGun_OnBuffDeactivate", 0.7) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.burn, p.valk = {}, nil
            if p.gun then p.gun.fx = nil end
        end,
    },
}) D = kit.def
