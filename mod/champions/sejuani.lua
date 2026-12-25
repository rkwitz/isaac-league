-- Sejuani. Numbers from ../reference/league/sejuani (scripts/champ_info.py sejuani), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...


local D

local SE = {}
SE.Q_RANGE = 625                                    -- MaxTravelDistance (wiki target range 650)
SE.W_RANGE, SE.W_ANGLE, SE.W_LASH = 600, 70, 0.75   -- wiki: 600 range, 70 degree first swing; the lash 0.75 s later
SE.W_KNOCK = 150                                    -- guess: how far the first swing knocks enemies back
SE.R_RANGE, SE.R_SPEED, SE.R_MIN = 1300, 1600, 425  -- SejuaniRMissile 1300 / 1600; wiki: empowered past 425
SE.R_STORM = 450                                    -- wiki: storm radius 450
SE.STUN_GRACE = 0.5                                 -- an Icebreaker attack still counts this long after a stun

-- Permafrost: a Frost stack on an enemy (5 s, refreshing, up to 4); champions just stunned by E are immune for 8 s
function SE.frost(T, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p = T.state().p
    local h = GetPtrHash(e)
    if (p.immune[h] or 0) > 0 then return end
    local f = p.frost[h]
    if not f then f = { e = e, n = 0 }; p.frost[h] = f end
    f.left = T.frames(D.E.dv.StackDuration)
    if f.n >= D.E.dv.MaxStacks then return end
    f.n = f.n + 1
    T.vfxStop(f.fx)
    local ht = T.midHeight(e)
    T.vfx("Sejuani_E_marker_hit_01", { follow = e, height = ht })
    if f.n < D.E.dv.MaxStacks then
        f.fx = T.vfx("Sejuani_E_stack_" .. f.n, { follow = e, height = ht, track = D.E.dv.StackDuration })
        T.play("sfx_Sejuani_SejuaniEPassiveMissile_OnHit", 0.4)
    else
        f.fx = T.vfx("Sejuani_E_Buff_Tar", { follow = e, height = ht, track = D.E.dv.StackDuration })
        T.play(T.isChampion(e) and "sfx_Sejuani_SejuaniEStack4_hit" or "sfx_Sejuani_SejuaniEStack4_Minion_hit", 0.6)
    end
end

function SE.clearFrost(T, h)
    local p = T.state().p
    local f = p.frost[h]
    if f then T.vfxStop(f.fx); p.frost[h] = nil end
end

-- a stun of hers: frozen over, and her next attack on it shatters it (Icebreaker)
function SE.stun(T, e, sec)
    T.stun(e, sec)
    T.vfx("Sejuani_freeze", { follow = e, height = T.midHeight(e), track = sec })
    T.state().p.stunned[GetPtrHash(e)] = { e = e, left = T.frames(sec + SE.STUN_GRACE) }
end

function SE.maxed(T, range)
    local p, out = T.state().p, {}
    local player = T.player()
    for _, f in pairs(p.frost) do
        if f.n >= D.E.dv.MaxStacks and T.validTarget(f.e) and f.e.Position:Distance(player.Position) <= T.lu(range) + f.e.Size then
            out[#out + 1] = f.e
        end
    end
    return out
end

-- Frost Armor on and off
function SE.armor(T, on)
    local p = T.state().p
    if on == p.armor then return end
    p.armor = on
    if on then
        local pv = D.passive
        T.buff("P", { armor = T.calc(pv, "TotalArmorTooltip", 1), mr = T.calc(pv, "TotalMRTooltip", 1), seconds = 100000 })
        T.vfx("Sejuani_P_Activated", { model = true })
        p.aFx = T.vfx("Sejuani_P_Buff", { model = true, track = 100000 })
        T.play("sfx_Sejuani_SejuaniPassiveDefense_OnBuffActivate", 0.6)
    else
        if T.hasBuff("P") then T.endBuff("P") end
        T.vfxStop(p.aFx); p.aFx = nil
        T.vfx("Sejuani_P_Buff_Break", { model = true })
        T.play("sfx_Sejuani_SejuaniPassiveDefense_OnBuffDeactivate", 0.6)
    end
end

local kit = T.define("sejuani", {
    base = { hp = 630, hpLvl = 114, regen = 8.5, regenLvl = 1, ad = 66, adLvl = 4, armor = 34, armorLvl = 5.45, mr = 32, mrLvl = 2.05, ms = 340, range = 150, as = 0.688, asLvl = 0.035, windupOffset = 0 },
    mana = { 400, 40, 1.4, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "sejuani_2013_idle1", run = "sejuani_2013_run", death = "sejuani_2013_death", runSpeed = 340,   -- runSpeed: the run clip has no feet to measure, base MS used
        len = {
            sejuani_2013_attack1 = 1.87, sejuani_2013_attack2 = 1.87, sejuani_2013_channel = 1, sejuani_2013_channel_windup = 1.53,
            sejuani_2013_dance = 0.37, sejuani_2013_dance_loop = 3.83, sejuani_2013_death = 3, sejuani_2013_flail_blank = 0.1,
            sejuani_2013_flail_in = 0.53, sejuani_2013_flail_loop = 1.03, sejuani_2013_flail_loop2 = 0.7, sejuani_2013_flail_out = 1.53,
            sejuani_2013_idle1 = 3, sejuani_2013_idle_enter = 1.47, sejuani_2013_joke = 4.93, sejuani_2013_laugh = 2.33,
            sejuani_2013_recall = 8.57, sejuani_2013_run = 2, sejuani_2013_run2 = 2, sejuani_2013_spell1 = 1.03,
            sejuani_2013_spell1_hit = 0.37, sejuani_2013_spell4 = 1.03, sejuani_2013_taunt = 3.67, ["sejuani_spell2_a_-180"] = 0.9,
            ["sejuani_spell2_a_-90"] = 0.9, sejuani_spell2_a_0 = 0.9, sejuani_spell2_a_180 = 0.9, sejuani_spell2_a_90 = 0.9,
            ["sejuani_spell2_b_-180"] = 1.43, ["sejuani_spell2_b_-90"] = 1.43, sejuani_spell2_b_0 = 1.43, sejuani_spell2_b_180 = 1.43,
            sejuani_spell2_b_90 = 1.43,
        },
        impact = { sejuani_2013_attack1 = 9, sejuani_2013_attack2 = 9 },   -- castFrame
    },
    attack = {
        anims = { "sejuani_2013_attack1", "sejuani_2013_attack2" }, crit = "sejuani_2013_attack1",
        snd = { "sfx_Sejuani_SejuaniBasicAttack", "sfx_Sejuani_SejuaniBasicAttack2" },
        hit = "Sejuani_BA_tar", critHit = "Sejuani_crit_tar_BV2",
    },
    greet = "vo_Sejuani_Move2DStandard",
    killVo = "vo_Sejuani_Laugh3DGeneral",
    -- Fury of the North: Frost Armor (TotalArmorTooltip armor, TotalMRTooltip magic resist) after FrostArmorOOC s without
    -- taking damage; once hit it holds 3 s more. Her first attack on an enemy she stunned adds 10% of its max health as
    -- magic damage (Icebreaker). Isaac has no League slows on her, so the slow immunity has nothing to do.
    passive = {
        name = "Fury of the North",
        dv = { FrostArmorDuration = 3, EpicMonsterCap = 250, BonusArmorRatio = 0.75, BonusMRRatio = 0.75, BonusArmorBase = 10, BonusMRBase = 10, PercentHPDamageBase = 0.1 },
        calc = {
            PercentHPDamage = function(T, v, c) return v("PercentHPDamageBase") end,
            TotalArmorTooltip = function(T, v, c) return v("BonusArmorBase") + v("BonusArmorRatio") * T.bonusArmor() end,
            TotalMRTooltip = function(T, v, c) return v("BonusMRBase") + v("BonusMRRatio") * T.bonusMr() end,
            FrostArmorOOC = function(T, v, c) return T.byLevel(12, 6) end,
        },
        pct = { PercentHPDamage = true },
        cd = function(T)
            local p = T.state().p
            if p.armor then return 0 end
            return math.max(0, T.frames(T.calc(D.passive, "FrostArmorOOC", 1)) - p.ooc)
        end,
        cdTotal = function(T) return T.frames(T.calc(D.passive, "FrostArmorOOC", 1)) end,
        ready = function(T) return T.state().p.armor == true end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Arctic Assault: a charge (1000) to a point up to 625 away, TotalDamageTooltip magic and a 0.5 s knock-up to
    -- everything she runs through; it stops at the first champion
    Q = {
        name = "Arctic Assault", spell = "SejuaniQ",
        kind = "dash",
        cd = { 18, 18, 16.5, 15, 13.5, 12, 12 }, cost = { 60, 65, 70, 75, 80, 80 }, cast = 0.25, anim = "sejuani_2013_spell1", range = SE.Q_RANGE, width = 75,
        vfx = { cast = "Sejuani_Q_cas", hit = "Sejuani_Q_tar" },
        dv = { BaseDamage = { 40, 90, 140, 190, 240, 290, 340 }, APRatio = 0.75, MaxTravelDistance = 625, DashSpeed = 1000, KnockupDurationTOOLTIPONLY = 0.5, Effect2Amount = 625, Effect3Amount = 1000, Effect4Amount = 0.5 },
        calc = {
            TotalDamageTooltip = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamageTooltip", type = "magic" },
        snd = { cast = "sfx_Sejuani_SejuaniQ_OnCast", mis = false, hit = false },
        vo = "vo_Sejuani_SejuaniQ_cast3D",
        onHit = function(T, ctx, e)
            if e.isGrid then return end
            T.knockUp(e, ctx.sp.dv.KnockupDurationTOOLTIPONLY)
            T.vfx("Sejuani_Q_hit", { follow = e, height = T.midHeight(e) })
            local champ = T.isChampion(e)
            T.play(champ and "sfx_Sejuani_SejuaniQ_hit" or "sfx_Sejuani_SejuaniQ_hit_minion", 0.7)
            local ds = T.state().dash
            if champ and ds and ds.ctx == ctx then ds.left = 0 end   -- the charge ends on a champion
        end,
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local trail = T.vfx("Sejuani_Q_boar_trail", { model = true, track = 1.5 })
            T.dash(ctx, ctx.point, sp.dv.DashSpeed, { hitPath = true, width = sp.width * 2, onEnd = function(T, c, pos)
                T.vfxStop(trail)
                T.playAction("sejuani_2013_spell1_hit", 1, c.dir, true)
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Winter's Wrath: a swing in a 70 degree cone (600) for FirstHitDamageTooltip physical, knocking back; 0.75 s later a
    -- lash down the same line (600 x 130) for SecondHitDamageTooltip physical and a 75% slow for 0.25 s. Each hits Frost.
    W = {
        name = "Winter's Wrath", spell = "SejuaniW",
        kind = "cone",
        cd = { 10, 9, 8, 7, 6, 5, 5 }, cost = 60, cast = 0.25, castMove = 0, anim = "sejuani_spell2_a_0", range = SE.W_RANGE, width = 130, angle = SE.W_ANGLE,
        vfx = { hit = "Sejuani_Temp_W_tar" },
        dv = { SlowAmount = 0.75, SlowDuration = 0.25, BaseDamageOne = { -5, 5, 15, 25, 35, 45, 55 }, BaseDamageTwo = { -15, 5, 25, 45, 65, 85, 105 }, APRatioOne = 0.3, APRatioTwo = 0.6, HPRatioOne = 0.04, HPRatioTwo = 0.08, Effect2Amount = 0.75 },
        calc = {
            FirstHitDamageTooltip = function(T, v, c) return v("BaseDamageOne") + v("APRatioOne") * T.ap() + v("HPRatioOne") * T.maxHp() end,
            SecondHitDamageTooltip = function(T, v, c) return v("BaseDamageTwo") + v("APRatioTwo") * T.ap() + v("HPRatioTwo") * T.maxHp() end,
        },
        dmg = { calc = "FirstHitDamageTooltip", type = "physical" },
        snd = { cast = "sfx_Sejuani_SejuaniW_OnCast", mis = false, hit = "sfx_Sejuani_SejuaniW1_hit" },
        vo = "vo_Sejuani_SejuaniW_cast3D",
        onHit = function(T, ctx, e)
            if e.isGrid then return end
            T.knockback(e, ctx.player.Position, SE.W_KNOCK)
            SE.frost(T, e)
        end,
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            T.vfx("Sejuani_W1_WeaponSwipe", { pos = player.Position, dir = ctx.dir })
            for _, e in ipairs(T.inCone(player.Position, ctx.dir, sp.range, sp.angle)) do
                if not e.isGrid then T.hit(ctx, e) end
            end
            local lash = { ctx = { key = "W", sp = sp, rank = ctx.rank, player = player, aim = ctx.aim, dir = ctx.dir, hits = {} } }
            local trail = T.vfx("Sejuani_W_trail", { model = true, track = SE.W_LASH + 0.3 })
            T.channel({ key = "W", seconds = SE.W_LASH, anim = "sejuani_spell2_b_0", once = true, lock = true, move = true, onEnd = function(T, ch, reason)
                T.vfxStop(trail)
                if reason then return end
                local c = lash.ctx
                local spec = { dmg = { calc = "SecondHitDamageTooltip", type = "physical" }, vfx = { hit = "Sejuani_Temp_W2_tar" },
                               snd = { hit = "sfx_Sejuani_SejuaniW2_hit" },
                               onHit = function(T, cc, e)
                                   if e.isGrid then return end
                                   T.slow(e, sp.dv.SlowAmount, sp.dv.SlowDuration)
                                   SE.frost(T, e)
                               end }
                for _, e in ipairs(T.inLine(c.player.Position, c.dir, T.lu(sp.range), T.lu(sp.width))) do
                    if not e.isGrid then T.hit(c, e, 1, spec) end
                end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Permafrost: her attacks and Winter's Wrath put Frost on enemies (5 s, up to 4). The active hits every enemy within
    -- 600 at 4 stacks: TotalDamage magic and a 1 s stun; champions can't take Frost again for 8 s.
    E = {
        name = "Permafrost", spell = "SejuaniE",
        kind = "self",
        cd = 1.5, cost = 20, range = 600, anim = "sejuani_2013_spell1_hit",
        vfx = { hit = "Sejuani_E_tar_BV2" },
        dv = { PerChampionCD = 8, BaseDamage = { 5, 55, 105, 155, 205, 255, 305 }, APRatio = 0.7, CCDuration = 1, MaxStacks = 4, StackDuration = 5, AuraRange = 1100, Effect1Amount = 1, Effect4Amount = 4, Effect5Amount = 5, Effect6Amount = 1100, Effect9Amount = 250 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Sejuani_SejuaniE2_OnCast", mis = "sfx_Sejuani_SejuaniE2_OnMissileLaunch", hit = "sfx_Sejuani_SejuaniE2_OnHit" },
        canCast = function(T, ctx) return #SE.maxed(T, ctx.sp.range) > 0 end,
        fire = function(T, ctx)
            local sp = ctx.sp
            T.vfx("Sejuani_E_Max_Caster", { model = true })
            for _, e in ipairs(SE.maxed(T, sp.range)) do
                local h = GetPtrHash(e)
                SE.clearFrost(T, h)
                if T.isChampion(e) then T.state().p.immune[h] = T.frames(sp.dv.PerChampionCD) end
                T.launch(ctx, { target = e, speed = 2000, vfx = "Sejuani_E_mis", onArrive = function(T, c, t)
                    T.hit(c, t)
                    if T.validTarget(t) then SE.stun(T, t, sp.dv.CCDuration) end
                end })
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Glacial Prison: a bola (1600) out to 1300 that stops on the first enemy: MinorDamageTooltip magic and a 1 s stun.
    -- Past 425 it stuns for 1.5 s and raises a 2 s storm (450) slowing 30%, which then shatters for TotalDamageTooltip
    -- magic and an 80% slow for 1 s on everything else in it. League stops it on champions only; here on any enemy.
    R = {
        name = "Glacial Prison", spell = "SejuaniR",
        kind = "line",
        cd = { 120, 120, 105, 90, 90, 90, 90 }, cost = 100, cast = 0.25, anim = "sejuani_2013_spell4", range = SE.R_RANGE, radius = SE.R_STORM, width = 120, speed = SE.R_SPEED,
        vfx = { cast = "Sejuani_R_cas", mis = "Sejuani_R_mis" },
        dv = { BaseDamage = { 0, 125, 150, 175, 0, 0, 0 }, BaseStunDuration = 1, ZoneDuration = 2, ExplosionSlowAmount = 80, ExplosionSlowDuration = 1, EmpoweredStunDuration = 1.5, EmpoweredBaseDamage = { 0, 200, 300, 400, 0, 0, 30 }, ZoneSlowAmount = 30, Effect1Amount = { 0, 125, 150, 175, 0, 0, 0 }, Effect2Amount = 1, Effect3Amount = 2, Effect4Amount = 80, Effect5Amount = 1, Effect6Amount = 1.5, Effect7Amount = { 0, 200, 300, 400, 0, 0, 30 }, Effect8Amount = 30 },
        calc = {
            TotalDamageTooltip = function(T, v, c) return v("EmpoweredBaseDamage") + 0.8 * T.ap() end,
            MinorDamageTooltip = function(T, v, c) return v("BaseDamage") + 0.4 * T.ap() end,
        },
        dmg = { calc = "MinorDamageTooltip", type = "magic" },
        snd = { cast = "sfx_Sejuani_SejuaniR_OnCast", mis = "sfx_Sejuani_SejuaniRMissile_OnMissileLaunch", hit = false },
        vo = "vo_Sejuani_SejuaniR_cast3D",
        fire = function(T, ctx)
            local sp = ctx.sp
            local from = ctx.player.Position
            local m = T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, height = 80, onArrive = function(T, c, e)
                if e.isGrid then return end
                local far = e.Position:Distance(from) >= T.lu(SE.R_MIN)
                T.hit(c, e)
                T.vfx(far and "Sejuani_R_BolaExplode_large" or "Sejuani_R_BolaExplode_small", { pos = e.Position })
                T.play(far and "sfx_Sejuani_SejuaniR_hit" or "sfx_Sejuani_SejuaniR_hit_close", 0.8)
                if T.validTarget(e) then SE.stun(T, e, far and sp.dv.EmpoweredStunDuration or sp.dv.BaseStunDuration) end
                if not far then return end
                local storm = { ctx = { key = "R", sp = sp, rank = c.rank, player = c.player, dir = c.dir, hits = {} }, pos = e.Position,
                                skip = GetPtrHash(e), left = T.frames(sp.dv.ZoneDuration),
                                fx = T.vfx("Sejuani_R_aura_large", { pos = e.Position, track = sp.dv.ZoneDuration + 0.2 }) }
                T.state().p.storms[#T.state().p.storms + 1] = storm
                T.play("sfx_Sejuani_SejuaniR_ramp", 0.7)
            end })
            m.onEnd = function(T, c, pos)
                T.vfx("Sejuani_R_BolaExplode_miss", { pos = pos })
                T.play("sfx_Sejuani_SejuaniR_miss", 0.6)
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { ooc = 100000, armor = false, linger = 0, frost = {}, immune = {}, stunned = {}, storms = {} } end,
        onAutoHit = function(T, player, t)
            if t.isGrid then return end
            local p = T.state().p
            local h = GetPtrHash(t)
            if p.stunned[h] then   -- Icebreaker
                p.stunned[h] = nil
                T.maxHpDamage(player, t, D.passive.dv.PercentHPDamageBase, "magic", D.passive.dv.EpicMonsterCap)
                T.vfx("Sejuani_Shatter", { follow = t, height = T.midHeight(t) })
                T.play("sfx_Sejuani_SejuaniP_hit", 0.8)
            end
            SE.frost(T, t)
        end,
        mitigate = function(T, player, dmg)
            local p = T.state().p
            p.ooc = 0
            if p.armor then
                if p.linger <= 0 then p.linger = T.frames(D.passive.dv.FrostArmorDuration) end
                T.vfx("Sejuani_P_Block", { model = true })
            end
            return dmg
        end,
        tick = function(T, player)
            local p = T.state().p
            p.ooc = p.ooc + 1
            if p.armor then
                if p.linger > 0 then
                    p.linger = p.linger - 1
                    if p.linger <= 0 then SE.armor(T, false) end
                end
            elseif p.ooc >= T.frames(T.calc(D.passive, "FrostArmorOOC", 1)) then
                p.linger = 0
                SE.armor(T, true)
            end
            for h, f in pairs(p.frost) do
                f.left = f.left - 1
                if f.left <= 0 or not T.validTarget(f.e) then SE.clearFrost(T, h) end
            end
            for h, n in pairs(p.immune) do p.immune[h] = n > 1 and n - 1 or nil end
            for h, s in pairs(p.stunned) do
                s.left = s.left - 1
                if s.left <= 0 or not T.validTarget(s.e) then p.stunned[h] = nil end
            end
            local sp = D.R
            for i = #p.storms, 1, -1 do
                local s = p.storms[i]
                s.left = s.left - 1
                for _, e in ipairs(T.enemiesNear(s.pos, T.lu(SE.R_STORM))) do
                    if not e.isGrid and GetPtrHash(e) ~= s.skip then T.slow(e, sp.dv.ZoneSlowAmount / 100, 0.1) end
                end
                if s.left <= 0 then   -- the storm shatters
                    table.remove(p.storms, i)
                    T.vfxStop(s.fx)
                    T.vfx("Sejuani_R_explode_large", { pos = s.pos })
                    T.play("sfx_Sejuani_SejuaniR_hit2", 0.9)
                    local spec = { dmg = { calc = "TotalDamageTooltip", type = "magic" }, snd = { hit = false } }
                    for _, e in ipairs(T.enemiesNear(s.pos, T.lu(SE.R_STORM))) do
                        if not e.isGrid and GetPtrHash(e) ~= s.skip then
                            T.hit(s.ctx, e, 1, spec)
                            if T.validTarget(e) then T.slow(e, sp.dv.ExplosionSlowAmount / 100, sp.dv.ExplosionSlowDuration) end
                        end
                    end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for h in pairs(p.frost) do SE.clearFrost(T, h) end
            for _, s in ipairs(p.storms) do T.vfxStop(s.fx) end
            p.frost, p.immune, p.stunned, p.storms = {}, {}, {}, {}
        end,
    },
}) D = kit.def
