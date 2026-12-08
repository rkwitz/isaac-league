-- Malphite. Numbers from ../reference/league/malphite (scripts/champ_info.py malphite), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D
local kit = T.define("malphite", {
    base = { hp = 665, hpLvl = 104, regen = 7, regenLvl = 0.55, ad = 62, adLvl = 4, armor = 40, armorLvl = 4.95, mr = 28, mrLvl = 2.05, ms = 335, range = 125, as = 0.736, asLvl = 0.034, windupOffset = -0.0503 },
    mana = { 280, 60, 1.46, 0.11 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "malphite_idle1", run = "malphite_run", death = "malphite_death", runSpeed = 242.3,   -- the run clip's own speed (feet) x skin scale
        len = {
            malphite_attack1 = 0.93, malphite_attack2 = 0.9, malphite_attack3 = 0.93, malphite_channel = 1.03,
            malphite_channel_windup = 1.03, malphite_dance = 2.33, malphite_death = 1.03, malphite_idle1 = 2.03,
            malphite_idle2 = 2.03, malphite_idle3 = 2.03, malphite_laugh = 1.9, malphite_run = 0.87,
            malphite_runult = 0.7, malphite_spell1 = 0.93, malphite_spell2 = 0.67, malphite_taunt = 2.03,
        },
        impact = { malphite_attack1 = 11.745, malphite_attack2 = 11.57, malphite_attack3 = 12.15 },   -- castFrame
    },
    attack = {
        anims = { "malphite_attack1", "malphite_attack2" }, crit = "malphite_attack3",
        snd = { "sfx_Malphite_MalphiteBasicAttack", "sfx_Malphite_MalphiteBasicAttack2" },
        hit = "Malphite_BA_tar", critHit = "Malphite_BA_tar_crit_01",
    },
    greet = "vo_Malphite_Move2DStandard",
    killVo = "vo_Malphite_Laugh3DGeneral",
    -- Granite Shield: a shield of 10% max health whenever he hasn't taken damage for PassiveCooldown seconds
    passive = {
        name = "Granite Shield",
        calc = {
            PassiveCooldown = function(T, v, c) return T.breakpoints(8, 0, { { 7, 0, -1 }, { 13, 0, -1 } }) end,
            TotalShield = function(T, v, c) return 0.1 * T.maxHp() end,
        },
        tip = "League's tooltip text (taken out of the history)",
        ready = function(T) return T.state().p.granite ~= nil end,
    },
    -- Seismic Shard: a shard at an enemy within 625; magic damage, and he steals SpeedSteal% of its speed for 3 s
    Q = {
        name = "Seismic Shard", spell = "SeismicShard",
        kind = "target",
        cd = 8, cost = { 70, 75, 80, 85, 90, 95 }, cast = 0.25, anim = "malphite_glacial_spell2", range = 625, speed = 1200,
        vfx = { mis = "Malphite_Q_mis", hit = "Malphite_Q_tar" },
        dv = { SpeedSteal = { 20, 20, 25, 30, 35, 40, 45 }, SlowDuration = 3, BaseDamage = { 20, 70, 120, 170, 220, 270, 320 }, Effect1Amount = { 20, 70, 120, 170, 220, 270, 320 }, Effect2Amount = { 20, 20, 25, 30, 35, 40, 45 }, Effect3Amount = 3 },
        calc = {
            QDamageCalc = function(T, v, c) return v("BaseDamage") + 0.6 * T.ap() end,
        },
        dmg = { calc = "QDamageCalc", type = "magic" },
        onHit = function(T, ctx, e)
            local sp, r, K = ctx.sp, ctx.rank, T.state()
            local steal, secs = T.calc(sp, "SpeedSteal", r) / 100, T.calc(sp, "SlowDuration", r)
            T.slow(e, steal, secs)
            -- the stolen speed flies back to him
            T.vfx("Malphite_Q_return_mis", { pos = e.Position, height = T.midHeight(e), dir = T.dirTo(e.Position, ctx.player.Position) })
            T.vfxStop(K.p.qFx)
            K.p.qFx = T.vfx("Malphite_Q_Speed_Buff", { model = true })
            T.play("sfx_Malphite_SeismicShard_OnBuffActivate", 0.7)
            T.buff("Q", { ms = steal, seconds = secs, onEnd = function() T.vfxStop(K.p.qFx); K.p.qFx = nil end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Thunderclap: passive bonus armor (tripled under Granite Shield); the next attack deals TotalBonusDamage more,
    -- and for 5 s every attack sends an aftershock through the enemies behind its target. Resets his attack.
    W = {
        name = "Thunderclap", spell = "Obduracy",
        kind = "self",
        cd = { 10, 10, 9.5, 9, 8.5, 8, 8 }, cost = { 30, 35, 40, 45, 50, 55 }, cast = 0.25, anim = "malphite_spell1",
        dv = { ThunderclapBuffDuration = 5, ThunderclapBaseDamage = { 20, 30, 40, 50, 60, 70, 80 }, ThunderclapSlowDamage = 2, ThunderclapSplashAP = 0.3, ThunderclapSplashArmor = 0.15, ThunderclapBaseDamageAPRatio = 0.2, ThunderclapBaseDamageArmorRatio = 0.15, ThunderclapSplashDamage = { 5, 15, 25, 35, 45, 55, 65 }, BonusArmorPassive = { 0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35 }, BonusArmorPassiveMultiplier = 3, ThunderClapSplashRange = 400, MonsterDamageMod = 1.8, SplashAngle = 70 },
        calc = {
            TotalBonusDamage = function(T, v, c) return v("ThunderclapBaseDamage") + v("ThunderclapBaseDamageAPRatio") * T.ap() + v("ThunderclapBaseDamageArmorRatio") * T.armor() end,
            ThunderclapSplash = function(T, v, c) return v("ThunderclapSplashDamage") + v("ThunderclapSplashAP") * T.ap() + v("ThunderclapSplashArmor") * T.armor() end,
            f1 = function(T, v, c) return v("BonusArmorPassive") * T.armor() end,
            f2 = function(T, v, c) return v("BonusArmorPassive") * v("BonusArmorPassiveMultiplier") * T.armor() end,
        },
        snd = { cast = "sfx_Malphite_Obduracy_OnCast", mis = false, hit = false },
        empower = {
            seconds = 5, anim = "malphite_spell1", snd = "sfx_Malphite_ObduracyAttack", dmgType = "physical",
            dmg = function(T, rank, ctx) return T.calc(ctx.sp, "TotalBonusDamage", rank) end,
            onHit = function(T, ctx, e) T.vfx("Malphite_W_tar_1", { follow = e, height = T.midHeight(e) }) end,
        },
        fire = function(T, ctx)
            local K = T.state()
            T.play("sfx_Malphite_MalphiteThunderclap_OnBuffActivate", 0.8)
            T.vfxStop(K.p.wFx)
            K.p.wFx = T.vfx("Malphite_W_buf_body", { model = true })
            T.buff("W", { seconds = T.calc(ctx.sp, "ThunderclapBuffDuration", ctx.rank),
                onEnd = function() T.vfxStop(K.p.wFx); K.p.wFx = nil end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ground Slam: magic damage around him. (Its attack-speed reduction has nothing to act on: Isaac's monsters have
    -- no attack speed.)
    E = {
        name = "Ground Slam", spell = "Landslide",
        kind = "self",
        cd = 7, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.2419, anim = "malphite_spell2", radius = 400,
        vfx = { hit = "Malphite_E_tar_01", cast = "Malphite_E_cas" },
        dv = { BaseDamage = { 25, 60, 95, 130, 165, 200, 235 }, ASReduction = { 25, 30, 35, 40, 45, 50, 55 }, Duration = 3 },
        calc = {
            EDamageCalc = function(T, v, c) return v("BaseDamage") + 0.4 * T.armor() + 0.6 * T.ap() end,
        },
        dmg = { calc = "EDamageCalc", type = "magic" },
        snd = { cast = "sfx_Malphite_Landslide_OnCast", mis = false, hit = "sfx_Malphite_Landslide_hit" },
        vo = "vo_Malphite_Landslide_cast3D",
        onFire = function(T, ctx) T.vfx("Malphite_E_hit_aoe", { pos = ctx.player.Position }) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Unstoppable Force: charges to a point within 1000 (not stopped by anything), then knocks up and damages everyone
    -- within 270. Dash speed 1500 + his move speed (League's script; the bin doesn't carry it).
    R = {
        name = "Unstoppable Force", spell = "UFSlash",
        kind = "dash", dmgAtEnd = true,
        cd = { 130, 130, 115, 100, 100, 100, 100 }, cost = { 100, 100, 100, 0, 0, 0 }, anim = "malphite_runult", range = 1000, radius = 270, width = 160,
        vfx = { hit = "Malphite_R_tar" },
        dv = { BaseDamage = { 100, 200, 300, 400, 500, 600, 700 }, KnockupDuration = 1.5, Effect1Amount = { 0, 1.5, 1.75, 2, 0, 0, 0 }, Effect2Amount = { 0, 200, 300, 400, 0, 0, 0 }, Effect3Amount = { 0, 1.5, 1.5, 1.5, 0, 0, 0 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.9 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        cc = { knockup = 1.5 },
        snd = { cast = "sfx_Malphite_UFSlash_OnCast", mis = false, hit = "sfx_Malphite_UFSlash_hit" },
        fire = function(T, ctx)
            local K = T.state()
            K.p.rTrail = T.vfx("Malphite_R_cas_trail", { model = true })
            K.p.rDash = 0
            T.dash(ctx, ctx.point, 1500 + T.ms(), { onEnd = function(_, c, pos)
                K.p.rDash = nil
                T.vfxStop(K.p.rTrail); K.p.rTrail = nil
                T.play("sfx_Malphite_UFSlash_land", 1)
                T.vfx("Malphite_R_hit_aoe", { pos = pos })
                c.hits = {}
                for _, e in ipairs(T.enemiesNear(pos, T.lu(c.sp.radius))) do T.hit(c, e) end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { hurt = T.frame() } end,
        onDamage = function(T) T.state().p.hurt = T.frame() end,
        -- Thunderclap's passive armor, tripled while Granite Shield holds (physical hits only)
        mitigate = function(T, player, dmg, flags)
            local r = T.rank("W")
            if r == 0 then return dmg end
            local magicFlags = (DamageFlag.DAMAGE_LASER or 0) | (DamageFlag.DAMAGE_EXPLOSION or 0) | (DamageFlag.DAMAGE_FIRE or 0)
            if (flags or 0) & magicFlags ~= 0 then return dmg end
            local armor = T.armor()
            local extra = T.calc(D.W, T.state().p.granite and "f2" or "f1", r)
            return dmg * (100 + armor) / (100 + armor + extra)
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            if not T.hasBuff("W") then return end
            -- the aftershock: through the enemies behind the target, away from him
            local r = T.rank("W")
            local dir = T.dirTo(player.Position, t.Position)
            T.vfx("Malphite_W_Cleave_Arc", { pos = t.Position, dir = dir })
            local ctx = { player = player, rank = r, sp = D.W, key = "W" }
            local hitAny = false
            for _, e in ipairs(T.inCone(t.Position, dir, T.calc(D.W, "ThunderClapSplashRange", r), T.calc(D.W, "SplashAngle", r))) do
                if e ~= t and not e.isGrid then
                    T.damage(player, e, T.calc(D.W, "ThunderclapSplash", r), "physical")
                    T.vfx("Malphite_W_tar_2", { follow = e, height = T.midHeight(e) })
                    hitAny = true
                end
            end
            T.damage(player, t, T.calc(D.W, "ThunderclapSplash", r), "physical")
            if hitAny then T.play("sfx_Malphite_CleaveArc_hit", 0.8) end
        end,
        tick = function(T, player)
            local K = T.state()
            local p = K.p
            local g = p.granite
            if g and g.amount <= 0.01 then   -- broken
                p.granite = nil
                T.vfxStop(p.gFx); p.gFx = nil
                T.vfx("Malphite_P_shield_break", { model = true })
                T.play("sfx_Malphite_MalphiteShieldEffect_OnBuffDeactivate", 0.8)
            elseif not g and T.frame() - p.hurt >= T.frames(T.calc(D.passive, "PassiveCooldown", 1)) then
                T.shield(T.calc(D.passive, "TotalShield", 1), 100000)
                p.granite = K.shields[#K.shields]
                T.vfx("Malphite_P_Shield_Refresh", { model = true })
                p.gFx = T.vfx("Malphite_P_ShieldRegen", { model = true })
                T.play("sfx_Malphite_MalphiteShieldEffect_OnBuffActivate", 0.8)
            end
        end,
        pose = function(T, player, dt)
            local p = T.state().p
            if p.rDash then p.rDash = p.rDash + dt; return "malphite_runult", p.rDash, 0 end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.qFx, p.wFx, p.rTrail = nil, nil, nil   -- cleared with the room's effects
            if p.granite then p.gFx = T.vfx("Malphite_P_ShieldRegen", { model = true }) end
        end,
    },
})
D = kit.def
