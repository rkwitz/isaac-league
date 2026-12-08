-- Jinx. Numbers from ../reference/league/jinx (scripts/champ_info.py jinx), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...


local D

local JX = {}
JX.MINI_SPEED, JX.ROCKET_SPEED = 2750, 2000   -- JinxBasicAttack / JinxQAttack missiles
JX.ROCKET_AOE, JX.ROCKET_MANA = 250, 20          -- RocketAoERadius; JinxQ's 20 mana, paid per rocket
JX.W_RANGE, JX.W_SPEED, JX.W_WIDTH = 1500, 3300, 60    -- JinxWMissile; wiki width 120 edge to edge
JX.E_LAND, JX.E_GAP = 0.4, 200                 -- wiki: land after 0.4 s; guess: chompers 200 apart in a row
JX.E_TRIGGER, JX.E_BLAST = 115, 225            -- wiki: collision radius 115, explosion 225
JX.R_SPEED, JX.R_FAST, JX.R_RAMP = 1700, 2200, 1   -- wiki 1700 then 2200; damage grows over the first second
JX.R_RANGE = 25000

function JX.rocketMode(T, on)
    local p = T.state().p
    p.rocket = on
    local pre = on and "jinx_rlauncher_" or "jinx_minigun_"
    D.W.anim, D.E.anim, D.R.anim = pre .. "spell2", pre .. "spell3", pre .. "spell4"
    T.recache()
end

-- Rev'd up: Pow-Pow attack speed by stacks (the first stack full, the next two half as much)
function JX.revAs(T)
    local p = T.state().p
    local n = p.rev or 0
    local r = T.rank("Q")
    if n <= 0 or r < 1 then return 0 end
    local max = T.val(D.Q.dv.MinigunAttackSpeedMax, r) / 100
    return max * (0.5 + 0.25 * (n - 1))
end

-- a chomper: lands, arms, and snaps on the first enemy to touch it (or bursts after 5 s)
function JX.chomp(T, c, by)
    local p, sp = T.state().p, D.E
    if c.done then return end
    c.done = true
    T.vfxStop(c.fx)
    T.vfx("Jinx_E_Mine_Explosion", { pos = c.pos })
    T.vfx("Jinx_E_Fire", { pos = c.pos, track = 1.5 })
    T.play("sfx_Jinx_JinxEMine_buffactivate_fire", 0.8)
    if by and T.validTarget(by) then
        T.root(by, sp.dv.RootDuration)
        T.vfx("Jinx_E_Mine_Debuff", { follow = by, height = T.midHeight(by), track = sp.dv.RootDuration })
        T.play("sfx_Jinx_JinxEMineSnare_OnBuffActivate", 0.7)
    end
    c.ctx.hits = c.ctx.hits or {}
    for _, e in ipairs(T.enemiesNear(c.pos, T.lu(JX.E_BLAST))) do
        if not e.isGrid then T.hit(c.ctx, e) end
    end
end

local kit = T.define("jinx", {
    base = { hp = 610, hpLvl = 105, regen = 3.75, regenLvl = 0.5, ad = 59, adLvl = 3, armor = 26, armorLvl = 4.2, mr = 33, mrLvl = 1.1, ms = 325, range = 525, as = 0.625, asLvl = 0.01, windupOffset = 0 },
    mana = { 260, 50, 1.34, 0.2 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "jinx_minigun_idle1", run = "jinx_minigun_run", death = "jinx_minigun_death", runSpeed = 334.9,   -- the run clip's own speed (feet) x skin scale
        spawn = "jinx_respawn",   -- played in the recall arrival beam
        len = {
            jinx_buffbone_swap = 2, jinx_channel = 0.7, jinx_channel_windup = 1.6, jinx_dance_loop = 1.9,
            jinx_dance_windup = 2.2, jinx_emote_enter_minigun = 0.8, jinx_emote_enter_rocket = 0.83, jinx_emote_exit_minigun = 1.1,
            jinx_emote_exit_rocket = 1.3, jinx_joke = 5.5, jinx_joke3 = 9.9, jinx_laugh_breath = 1.03,
            jinx_laugh_in = 1.87, jinx_laugh_loop = 3.37, jinx_minigun_attack1 = 1.6, jinx_minigun_attack2 = 1.6,
            jinx_minigun_attack3 = 1.6, jinx_minigun_attack4 = 1.6, jinx_minigun_attack5 = 1.6, jinx_minigun_attack6 = 1.6,
            jinx_minigun_death = 3.03, jinx_minigun_idle1 = 1.1, jinx_minigun_idle2 = 7.07, jinx_minigun_idle3 = 1.7,
            jinx_minigun_idlein1 = 2.13, jinx_minigun_idlein2 = 1.6, jinx_minigun_run = 0.97, jinx_minigun_run2 = 0.97,
            jinx_minigun_run_in = 0.53, jinx_minigun_runhaste = 0.97, jinx_minigun_spell2 = 1.53, jinx_minigun_spell3 = 1.37,
            jinx_minigun_spell3_run = 1.03, jinx_minigun_spell4 = 1.83, jinx_respawn = 2.6, jinx_rlauncher_attack1 = 1.63,
            jinx_rlauncher_attack2 = 1.7, jinx_rlauncher_death = 3.03, jinx_rlauncher_drecall = 0.37, jinx_rlauncher_drecall_in = 3.37,
            jinx_rlauncher_drecall_out = 1.97, jinx_rlauncher_idle1 = 1.1, jinx_rlauncher_idle2 = 5.77, jinx_rlauncher_idle3 = 6.67,
            jinx_rlauncher_idlein1 = 0.6, jinx_rlauncher_recall = 3.37, jinx_rlauncher_recall_in = 4.03, jinx_rlauncher_recall_out = 1.6,
            jinx_rlauncher_run = 0.97, jinx_rlauncher_run2 = 0.97, jinx_rlauncher_run_in = 0.53, jinx_rlauncher_runhaste = 0.97,
            jinx_rlauncher_spell2 = 1.37, jinx_rlauncher_spell3 = 1.4, jinx_rlauncher_spell4 = 1.7, jinx_stunned = 1.37,
            jinx_taunt2 = 2.6, launcher_spell1_weapon = 1.03, launcher_spell1_weapon2 = 0.4, minigun_spell1_weapon2 = 0.4,
            minigun_spell1_weapon_gunonly = 1.03,
        },
        impact = { jinx_minigun_attack1 = 8.5, jinx_minigun_attack5 = 7 },   -- castFrame
    },
    attack = {
        anims = { "jinx_minigun_attack1", "jinx_minigun_attack5" }, crit = "jinx_minigun_attack1",
        snd = { "sfx_Jinx_JinxBasicAttack", "sfx_Jinx_JinxBasicAttack2" },
        missile = { vfx = "Jinx_Q_Minigun_Mis", speed = 2750 },
        hit = "Jinx_Q_Minigun_Tar",
    },
    greet = "vo_Jinx_Move2DStandard",
    -- Get Excited!: when an enemy champion (a boss here) she damaged dies, 175% move speed decaying over 6 s and 25%
    -- attack speed for 6 s, stacking to 5
    passive = {
        name = "Get Excited!",
        dv = { BuffDuration = 6, ASBuff = 25, MSBuff = 175, MSDecayRate = 0.875, AssistMarkerDuration = 3 },
        text = function(T) local n = T.state().p.excited or 0; return n > 0 and tostring(n) or "" end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Switcheroo!: swaps Pow-Pow (each attack a Rev'd up stack for 2.5 s, up to 3: MinigunAttackSpeedMax% at three,
    -- the first stack worth half of it; they fall off one by one) and Fishbones (+RocketBonusRange range, 20 mana an
    -- attack, RocketDamage to the target and everything within 250). Fishbones' attack speed penalty is skipped.
    Q = {
        name = "Switcheroo!", spell = "JinxQ",
        kind = "self",
        cd = 0.9, cost = 0, cast = 0,
        dv = { RocketAoERadius = 250, RocketBonusRange = { 75, 100, 125, 150, 175, 200, 225 }, MinigunAttackSpeedMax = { 5, 30, 55, 80, 105, 130, 155 }, MinigunAttackSpeedDuration = 2.5, MinigunAttackSpeedStacks = 3, RocketTAD = 1.1, RocketASPDPenalty = 0.1 },
        calc = {
            RocketDamage = function(T, v, c) return v("RocketTAD") * T.totalAd() end,
        },
        snd = { cast = "sfx_Jinx_JinxQ_OnBuffActivate", mis = false, hit = false },
        fire = function(T, ctx)
            local p = T.state().p
            JX.rocketMode(T, not p.rocket)
            T.play("sfx_Jinx_JinxQIcon_OnBuffActivate", 0.5)
            T.vfx(p.rocket and "Jinx_Q_Rocket_Cas" or "Jinx_Q_Minigun_Cas_Short", { model = true })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Zap!: after 0.6 s a shock (3300, 120 wide) out to 1500 hits the first enemy for TotalDamage physical and slows it
    -- SlowPercent% for 2 s
    W = {
        name = "Zap!", spell = "JinxW",
        kind = "line",
        cd = { 9, 8, 7, 6, 5, 4, 3 }, cost = { 40, 45, 50, 55, 60, 65 }, cast = 0.6, anim = "jinx_minigun_spell2", range = JX.W_RANGE, width = JX.W_WIDTH, speed = JX.W_SPEED,
        vfx = { cast = "Jinx_W_Cas", mis = "Jinx_W_Mis", hit = "Jinx_W_Tar" },
        dv = { JinxLowEndWCastTime = 0.4, JinxWASpeedCastTimeScalarPerHundrethSecond = 0.08, Damage = { -40, 10, 60, 110, 160, 210, 260 }, SlowPercent = { 30, 40, 50, 60, 70, 80, 90 }, SlowDuration = 2, ADRatio = 1.4 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + v("ADRatio") * T.totalAd() end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        snd = { cast = "sfx_Jinx_JinxW_OnCast", mis = "sfx_Jinx_JinxWMissile_OnMissileLaunch", hit = "sfx_Jinx_JinxWMissile_hit" },
        vo = "vo_Jinx_JinxW_cast3D",
        onHit = function(T, ctx, e)
            if e.isGrid or not T.validTarget(e) then return end
            local sp = ctx.sp
            T.slow(e, T.val(sp.dv.SlowPercent, ctx.rank) / 100, sp.dv.SlowDuration)
            T.vfx("Jinx_W_Slow", { follow = e, height = T.midHeight(e), track = sp.dv.SlowDuration })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Flame Chompers!: three chompers in a row at a point within 925; they land after 0.4 s, arm after 0.5 s and last 5 s.
    -- The first enemy to step on one (League: champions only) is rooted 1.5 s; the burst deals TotalDamage magic within
    -- 225. An enemy can be caught by only one.
    E = {
        name = "Flame Chompers!", spell = "JinxE",
        kind = "circle",
        cd = { 27.5, 24, 20.5, 17, 13.5, 10, 10 }, cost = 90, cast = 0.25, anim = "jinx_minigun_spell3", range = 925, radius = JX.E_BLAST,
        vfx = { hit = "Jinx_E_Fire_Tar" },
        dv = { Damage = { 40, 90, 140, 190, 240, 290, 340 }, RootDuration = 1.5, GrenadeDuration = 5, GrenadeArmTime = 0.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + 1 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Jinx_JinxE_OnCast", mis = false, hit = false },
        vo = "vo_Jinx_JinxE_cast3D",
        fire = function(T, ctx)
            local p, sp = T.state().p, ctx.sp
            local side = Vector(-ctx.dir.Y, ctx.dir.X)
            local caught = {}
            for i = -1, 1 do
                local pos = T.room():GetClampedPosition(ctx.point + side * (i * T.lu(JX.E_GAP)), 10)
                p.chompers[#p.chompers + 1] = { pos = pos, ctx = { key = "E", sp = sp, rank = ctx.rank, player = ctx.player, dir = ctx.dir, hits = {} },
                    caught = caught, land = T.frames(JX.E_LAND), arm = T.frames(sp.dv.GrenadeArmTime), left = T.frames(sp.dv.GrenadeDuration),
                    fx = T.vfx("Jinx_E_Mis", { pos = pos, height = 40, track = JX.E_LAND }) }
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Super Mega Death Rocket!: after 0.6 s, a rocket (1700, 2200 after the first second; 140 wide) across the room that
    -- bursts on the first enemy: DamageFloor growing to DamageMax over its first second, plus PercentDamage% of missing
    -- health (1200 cap on non-champions); 80% of that within 400
    R = {
        name = "Super Mega Death Rocket!", spell = "JinxR",
        kind = "line",
        cd = { 85, 85, 65, 45, 45, 45, 45 }, cost = 100, cast = 0.6, anim = "jinx_minigun_spell4", range = JX.R_RANGE, radius = 400, width = 140,
        vfx = { cast = "Jinx_R_Cas" },
        dv = { BaseDamage = { 5, 20, 35, 50, 65, 80, 95 }, MaxDamage = { 50, 200, 350, 500, 650, 800, 950 }, PercentDamage = { 20, 25, 30, 35, 40, 45, 50 }, AoEDamageMult = 0.8, MonsterExecuteMax = 1200, AoERadius = 400 },
        calc = {
            DamageFloor = function(T, v, c) return v("BaseDamage") + 0.12 * T.bonusAd() end,
            DamageMax = function(T, v, c) return v("MaxDamage") + 1.2 * T.bonusAd() end,
        },
        snd = { cast = "sfx_Jinx_JinxR_OnCast", mis = "sfx_Jinx_JinxR_missilelaunch", hit = false },
        vo = "vo_Jinx_JinxR_cast3D",
        fire = function(T, ctx)
            local sp = ctx.sp
            local m
            local t0 = T.frame()
            local boom = function(T, c, pos, e)
                local f = math.min(1, (T.frame() - t0) / T.frames(JX.R_RAMP))
                local base = T.calc(sp, "DamageFloor", c.rank) + (T.calc(sp, "DamageMax", c.rank) - T.calc(sp, "DamageFloor", c.rank)) * f
                T.vfx("Jinx_R_Tar", { pos = pos })
                T.play("sfx_Jinx_JinxR_hit", 1)
                Game():ShakeScreen(8)
                for _, x in ipairs(T.enemiesNear(pos, T.lu(sp.radius))) do
                    if not x.isGrid and T.validTarget(x) then
                        local mult = (e and x.Index == e.Index) and 1 or sp.dv.AoEDamageMult
                        local hp, max = T.leagueHp(x)
                        local miss = math.max(0, max - hp) * T.val(sp.dv.PercentDamage, c.rank) / 100
                        if not T.isChampion(x) then miss = math.min(miss, sp.dv.MonsterExecuteMax) end
                        T.damage(c.player, x, (base + miss) * mult, "physical")
                    end
                end
            end
            m = T.launch(ctx, { range = sp.range, speed = JX.R_SPEED, width = sp.width, height = 80, vfx = "Jinx_R_Mis",
                onArrive = function(T, c, e) if not e.isGrid then boom(T, c, e.Position, e) end end })
            m.onEnd = function(T, c, pos) boom(T, c, pos, nil) end
            T.state().p.rMis = { m = m, t = 0 }
            T.play("sfx_Jinx_JinxR_OnMissileCast", 0.7)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { rocket = false, rev = 0, revLeft = 0, excited = 0, chompers = {} } end,
        asBonus = function(T) return JX.revAs(T) end,
        range = function(T, player, r) if T.state().p.rocket then return r + T.val(D.Q.dv.RocketBonusRange, math.max(1, T.rank("Q"))) end end,
        locomotion = function(T, moving)
            if T.state().p.rocket then return moving and "jinx_rlauncher_run" or "jinx_rlauncher_idle1", D.anims.runSpeed end
        end,
        attackAnim = function(T, n, player, t)
            if T.state().p.rocket then
                return n % 2 == 0 and "jinx_rlauncher_attack1" or "jinx_rlauncher_attack2", n % 2 == 0 and "sfx_Jinx_JinxQAttack" or "sfx_Jinx_JinxQAttack2"
            end
        end,
        launchAuto = function(T, player, sw)
            local p, t = T.state().p, sw.target
            if not T.validTarget(t) then return end
            local rocket = p.rocket and T.spend(JX.ROCKET_MANA)
            local ctx = { key = "A", sp = {}, rank = 0, player = player, dir = T.dirTo(player.Position, t.Position) }
            T.play(sw.snd .. "_OnMissileLaunch", 0.8)
            T.playKnown(sw.snd .. "_OnMissileCast", 0.6)
            T.launch(ctx, { target = t, speed = rocket and JX.ROCKET_SPEED or JX.MINI_SPEED, height = 70,
                vfx = rocket and "Jinx_Q_Rocket_mis" or "Jinx_Q_Minigun_Mis",
                onArrive = function(_, _, e)
                    if rocket then T.play("sfx_Jinx_JinxQAttack_hit", 0.8) else T.playKnown(sw.snd .. "_OnHit", 0.9) end
                    p.rocketHit = rocket
                    T.autoLands(player, e, false, sw)
                    p.rocketHit = false
                end })
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            if t.isGrid then return end
            local p = T.state().p
            if p.rocketHit then
                local mult = crit and (1 + T.critDamage()) or 1
                local dmg = T.calc(D.Q, "RocketDamage", math.max(1, T.rank("Q"))) * mult
                T.damage(player, t, math.max(0, dmg - T.totalAd() * mult), "physical")
                T.vfx("Jinx_Q_Rocket_GroundAOE", { pos = t.Position })
                T.vfx("Jinx_Q_Rocket_Tar_Unit", { follow = t, height = T.midHeight(t) })
                for _, e in ipairs(T.enemiesNear(t.Position, T.lu(JX.ROCKET_AOE))) do
                    if not e.isGrid and e.Index ~= t.Index then T.damage(player, e, dmg, "physical") end
                end
            elseif T.rank("Q") > 0 then
                p.rev = math.min(D.Q.dv.MinigunAttackSpeedStacks, p.rev + 1)
                p.revLeft = T.frames(D.Q.dv.MinigunAttackSpeedDuration)
                T.recache()
            end
        end,
        onKill = function(T, player, npc)
            if not T.isChampion(npc) then return end
            local p, pv = T.state().p, D.passive.dv
            p.excited = math.min(5, p.excited + 1)
            p.exLeft = T.frames(pv.BuffDuration)
            T.buff("ExcitedMs", { ms = pv.MSBuff / 100, seconds = pv.BuffDuration, decay = true })
            T.buff("ExcitedAs", { as = pv.ASBuff / 100 * p.excited, seconds = pv.BuffDuration, onEnd = function() p.excited = 0 end })
            T.vfx("Jinx_Passive_Buff_OnKill", { model = true })
            T.vfxStop(p.exFx)
            p.exFx = T.vfx("Jinx_Passive_Buff", { model = true, track = pv.BuffDuration })
            T.play("sfx_Jinx_JinxPassiveKill_OnBuffActivate", 0.8)
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.rev > 0 then
                p.revLeft = p.revLeft - 1
                if p.revLeft <= 0 then   -- one stack at a time
                    p.rev = p.rev - 1
                    p.revLeft = p.rev > 0 and T.frames(D.Q.dv.MinigunAttackSpeedDuration) or 0
                    T.recache()
                end
            end
            local rm = p.rMis
            if rm then
                rm.t = rm.t + 1
                if rm.t == T.frames(JX.R_RAMP) then
                    rm.m.speed = T.perFrame(JX.R_FAST)
                    T.play("sfx_Jinx_JinxR_boosterlaunch", 0.6)
                    T.vfx("Jinx_R_Booster", { pos = rm.m.pos, dir = rm.m.dir })
                end
                if rm.m.left <= 0 or rm.t > T.frames(10) then p.rMis = nil end
            end
            for i = #p.chompers, 1, -1 do
                local c = p.chompers[i]
                if c.land > 0 then
                    c.land = c.land - 1
                    if c.land <= 0 then
                        T.vfxStop(c.fx)
                        T.vfx("Jinx_E_Mine_Set", { pos = c.pos })
                        c.fx = T.vfx("Jinx_E_Mine_Ready_Green", { pos = c.pos, track = D.E.dv.GrenadeDuration })
                        T.play("sfx_Jinx_JinxEMine_OnBuffActivate", 0.6)
                    end
                else
                    c.left = c.left - 1
                    if c.arm > 0 then c.arm = c.arm - 1
                    else
                        for _, e in ipairs(T.enemiesNear(c.pos, T.lu(JX.E_TRIGGER))) do
                            if not e.isGrid and T.validTarget(e) and not c.caught[GetPtrHash(e)] then
                                c.caught[GetPtrHash(e)] = true
                                T.vfx("Jinx_E_Mine_Trigger", { pos = c.pos })
                                JX.chomp(T, c, e)
                                break
                            end
                        end
                    end
                    if not c.done and c.left <= 0 then
                        T.play("sfx_Jinx_JinxEMine_OnBuffDeactivate", 0.6)
                        JX.chomp(T, c, nil)
                    end
                end
                if c.done then table.remove(p.chompers, i) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, c in ipairs(p.chompers) do T.vfxStop(c.fx) end
            p.chompers, p.rMis = {}, nil
        end,
    },
}) D = kit.def
