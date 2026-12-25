-- Irelia. Numbers from ../reference/league/irelia (scripts/champ_info.py irelia), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...
-- TODO calculation parts not translated: {b22609db}

local D

local IR = {}
-- Ionian Fervor: a stack (MaxStacks, BuffDuration s) per champion an ability hits, or one if it hits anything else
function IR.stack(n)
    local p = T.state().p
    local was = p.stacks
    p.stacks = math.min(D.passive.dv.MaxStacks, p.stacks + n)
    p.pLeft = T.frames(D.passive.dv.BuffDuration)
    if p.stacks ~= was then
        T.play(p.stacks >= D.passive.dv.MaxStacks and "sfx_Irelia_IreliaP_Max_OnBuffActivate" or "sfx_Irelia_IreliaP_sparkles", 0.6)
        T.recache()
    end
end
function IR.spellHits(ctx, e)   -- call for every enemy one cast hits
    ctx.pGot = ctx.pGot or {}
    if T.isChampion(e) then
        local h = GetPtrHash(e)
        if not ctx.pGot[h] then ctx.pGot[h] = true; IR.stack(1) end
    elseif not ctx.pGot.other then ctx.pGot.other = true; IR.stack(1) end
end
-- Unsteady: champions hit by Flawless Duet or Vanguard's Edge, MarkDuration s; Bladesurge on them comes back at once
function IR.mark(e)
    if not T.isChampion(e) or not T.validTarget(e) then return end
    local p = T.state().p
    local h = GetPtrHash(e)
    local m = p.unsteady[h]
    if m then T.vfxStop(m.fx) end
    local sec = T.val(D.E.dv.MarkDuration, 1)
    p.unsteady[h] = { e = e, left = T.frames(sec), fx = T.vfx("Irelia_Q_Mark", { follow = e, height = T.midHeight(e), track = sec }) }
end
function IR.consume(e)
    local p = T.state().p
    local h = GetPtrHash(e)
    local m = p.unsteady[h]
    if not m then return false end
    T.vfxStop(m.fx)
    p.unsteady[h] = nil
    return true
end
-- Defiant Dance let go (or held to MaxDuration): MinDamageCalc -> MaxDamageCalc over ChargeTimeForMax s, along a
-- 775 x 240 strip toward the cursor
function IR.wRelease(player)
    local p = T.state().p
    local h = p.wHold
    if not h then return end
    p.wHold = nil
    T.vfxStop(h.fx)
    local sp, r = D.W, h.rank
    local dir = (T.mouse() - player.Position):Normalized()
    if dir:Length() < 0.5 then dir = Vector(0, 1) end
    local f = math.min(1, h.f / T.frames(T.val(sp.dv.ChargeTimeForMax, r)))
    local dmg = T.calc(sp, "MinDamageCalc", r) + (T.calc(sp, "MaxDamageCalc", r) - T.calc(sp, "MinDamageCalc", r)) * f
    p.wKeep = T.frames(0.5)   -- the reduction lingers half a second
    T.playAction(f >= 1 and "irelia_spell2_3" or "irelia_spell2_2", 1, dir, true)
    T.play("sfx_Irelia_IreliaW2_OnCast", 1)
    T.vo("vo_Irelia_IreliaW2_cast3D", 0.4)
    if p.pPaused then p.pLeft = math.max(p.pLeft, T.frames(1)); p.pPaused = nil end
    T.startCd("W")
    T.recache()
    T.windup({ key = "W", seconds = 0.25, fn = function(T)   -- IreliaW2's spellCastTime
        T.vfx(f >= 1 and "Irelia_W_Swipe_Empowered" or "Irelia_W_Swipe", { model = true, dir = dir })
        local ctx = { key = "W", sp = sp, rank = r, player = player }
        local any
        for _, e in ipairs(T.inLine(player.Position, dir, T.lu(sp.dv.Length), T.lu(sp.dv.Width) / 2)) do
            if not e.isGrid then
                any = true
                T.damage(player, e, dmg, "physical")
                T.vfx("Irelia_W_Hit", { follow = e, height = T.midHeight(e) })
                IR.spellHits(ctx, e)
            end
        end
        if any then T.play("sfx_Irelia_IreliaW2_hit", 0.9) end
    end })
end
-- Flawless Duet's second blade lands: the two fly together over CONVERGE s; everyone on the line between them
-- (140 wide) is Stunned, takes TotalDamage magic and (champions) turns Unsteady
function IR.converge(player, a, b, rank)
    local sp = D.E
    local d = b - a
    local len = d:Length()
    local dir = len > 1 and d * (1 / len) or Vector(1, 0)
    T.vfx("Irelia_E_Beam", { pos = a, targetPos = b, track = 0.35 })
    T.play("sfx_Irelia_IreliaE_missile_stop", 0.8)
    local ctx = { key = "E", sp = sp, rank = rank, player = player }
    local champ, other
    for _, e in ipairs(T.inLine(a, dir, math.max(1, len), T.lu(sp.dv.LineWidth) / 2)) do
        if not e.isGrid then
            T.stun(e, sp.dv.StunDuration)
            T.damage(player, e, T.calc(sp, "TotalDamage", rank), "magic")
            if T.isChampion(e) then champ = true; T.vfx("Irelia_E_hit_Avatar", { follow = e, height = T.midHeight(e) })
            else other = true; T.vfx("Irelia_E_Hit_minion", { follow = e, height = T.midHeight(e) }) end
            IR.mark(e)
            IR.spellHits(ctx, e)
        end
    end
    if champ then T.play("sfx_Irelia_IreliaESecondary_hit", 1) elseif other then T.play("sfx_Irelia_IreliaESecondary_hit_minion", 0.9) end
end

local kit = T.define("irelia", {
    base = { hp = 630, hpLvl = 115, regen = 3.5, regenLvl = 0.85, ad = 65, adLvl = 3.5, armor = 36, armorLvl = 4.7, mr = 30, mrLvl = 2.05, ms = 335, range = 200, as = 0.656, asLvl = 0.025, windupOffset = 0 },
    mana = { 350, 50, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "irelia_idle_01", run = "irelia_run_base", death = "irelia_death", runSpeed = 338.2,   -- the run clip's own speed (feet) x skin scale
        spawn = "irelia_respawn",   -- played in the recall arrival beam
        len = {
            irelia_attack_01 = 2.23, irelia_attack_01_avar = 2.23, irelia_attack_01_avar_to_idle = 1.67, irelia_attack_01_close = 2.03,
            irelia_attack_01_kick = 2.27, irelia_attack_01_kick_to_idle = 1.33, irelia_attack_01_to_idle = 2.33, irelia_attack_02 = 1.93,
            irelia_attack_02_close = 2.03, irelia_attack_02_kick = 2.7, irelia_attack_02_to_runbase1 = 2.03, irelia_attack_02_to_runhaste1 = 2.43,
            irelia_attack_02_windmillkick = 1.8, irelia_attack_03 = 2.37, irelia_channel = 0.7, irelia_channelwndup = 1.37,
            irelia_dance = 12.4, irelia_dance_in = 0.13, irelia_death = 5.57, irelia_homeguard = 6.7,
            irelia_homeguard_into_baserun = 1.43, irelia_homeguard_into_hasterun1 = 3.97, irelia_idle_01 = 4, irelia_idle_02 = 4,
            irelia_idle_in_subtle = 5.27, irelia_into_homeguard = 3.2, irelia_joke = 5.83, irelia_knockup = 0.7,
            irelia_laugh = 2.2, irelia_recall = 8.67, irelia_respawn = 4.87, irelia_run_base = 2.03,
            irelia_run_haste1 = 2.43, irelia_run_hurt = 2.03, irelia_runstart1 = 1.8, irelia_runstart_haste1 = 2.2,
            irelia_spell1 = 0.57, irelia_spell1_into_runbase = 2.07, irelia_spell1_into_runhaste = 2.4, irelia_spell1_into_spell1 = 0.13,
            irelia_spell1_to_idle = 0.37, irelia_spell2 = 2.83, irelia_spell2_2 = 0.7, irelia_spell2_3 = 0.9,
            irelia_spell2_3_to_run = 1.37, irelia_spell2_3_to_runhaste = 1.53, irelia_spell2_to_run = 1.4, irelia_spell2_to_runhaste = 1.53,
            irelia_spell3 = 0.63, irelia_spell3_b = 0.63, irelia_spell3_b_run = 1.07, irelia_spell3_b_runhaste = 1.03,
            irelia_spell3_b_to_idle = 1.57, irelia_spell3_run = 1.1, irelia_spell3_runhaste = 1.07, irelia_spell3_to_idle = 2.1,
            irelia_spell4 = 0.23, irelia_spell4_idle = 1.23, irelia_spell4_to_idle = 2, irelia_spell4_to_run = 1.27,
            irelia_spell4_to_runhaste = 1.4, irelia_taunt_01 = 4.47, irelia_turn_0 = 2.03, irelia_turn_0_360 = 2.03,
            irelia_turn_l_360 = 2.03, irelia_turn_r_360 = 2.03, irelia_windmillkick_to_run = 1.57, irelia_windmillkick_to_run_2 = 1.93,
        },
        impact = { irelia_attack_01 = 10, irelia_attack_02 = 10, irelia_attack_03 = 9 },   -- castFrame
    },
    attack = {
        anims = { "irelia_attack_01", "irelia_attack_02" }, crit = "irelia_attack_03",
        snd = { "sfx_Irelia_IreliaBasicAttack", "sfx_Irelia_IreliaBasicAttack2" },
        hit = "Irelia_BA_Hit", critHit = "Irelia_BA_Hit_Crit",
    },
    greet = "vo_Irelia_Move2DFirst",
    killVo = "vo_Irelia_Kill3DGeneral",
    passive = {
        name = "Ionian Fervor",
        dv = { BuffDuration = 6, MaxStacks = 4 },
        calc = {
            SingleStackAS = function(T, v, c) return T.byLevel(10, 25) end,
            OnHitBonus = function(T, v, c) return T.byLevel(10, 61) + 0.2 * T.bonusAd() end,   -- the wiki's 10-61 by level
        },
        ready = function(T) return T.state().p.stacks >= D.passive.dv.MaxStacks end,
        text = function(T) local n = T.state().p.stacks; return n > 0 and tostring(n) or nil end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bladesurge: dashes (1400 + her move speed) through an enemy within 600 for ChampionDamage (MinionDamage off
    -- champions) and heals HealAmount. If it dies, the cooldown is over; if it was Unsteady, it's 0.2 s.
    Q = {
        name = "Bladesurge", spell = "IreliaQ",
        kind = "target",
        cd = { 10, 10, 9, 8, 7, 6, 5 }, cost = 15, cast = 0, anim = "irelia_spell1", range = 600,
        snd = { cast = "sfx_Irelia_IreliaQ_OnCast", mis = false, hit = false },
        vo = "vo_Irelia_IreliaQ_cast3D",
        dv = { BaseDamage = { -15, 5, 25, 45, 65, 85, 105 }, DashSpeedBonus = { 0, 1400, 1400, 1400, 1400, 1400, 1400 }, HealTADCoefficient = { 0.08, 0.09, 0.1, 0.11, 0.12, 0.13, 0.14 }, Through = 100, UnsteadyCd = 0.2 },
        calc = {
            ChampionDamage = function(T, v, c) return v("BaseDamage") + 0.8 * T.totalAd() end,
            MinionDamage = function(T, v, c) return v("BaseDamage") + T.byLevel(50, 237) + 0.8 * T.totalAd() end,
            HealAmount = function(T, v, c) return v("HealTADCoefficient") * T.totalAd() end,
        },
        fire = function(T, ctx)
            local sp, player, r, e = ctx.sp, ctx.player, ctx.rank, ctx.target
            T.vfx("Irelia_Q_Dash", { follow = player, track = 0.4 })
            T.play("sfx_Irelia_IreliaQ_missilelaunch", 0.8)
            local speed = T.val(sp.dv.DashSpeedBonus, r) + T.ms()
            T.dash(ctx, e.Position, speed, { target = e, onEnd = function(T, c, pos)
                if not T.validTarget(e) then return end
                T.damage(player, e, T.calc(sp, T.isChampion(e) and "ChampionDamage" or "MinionDamage", r), "physical")
                T.vfx("Irelia_Q_tar", { follow = e, height = T.midHeight(e) })
                T.vfx("Irelia_Q_heal", { model = true })
                T.heal(player, T.calc(sp, "HealAmount", r))
                T.play("sfx_Irelia_IreliaQ_hit", 0.9)
                IR.spellHits(ctx, e)
                local st = T.state().s.Q
                local dead = not T.validTarget(e) or e:IsDead() or e.HitPoints <= 0
                if dead or IR.consume(e) then
                    st.cd = dead and 0 or T.frames(sp.dv.UnsteadyCd)
                    T.vfx("Irelia_Q_Proc", { model = true })
                end
                if not dead then   -- carries on Through past it
                    local d = (e.Position - ctx.from)
                    if d:Length() > 1 then player.Position = T.room():GetClampedPosition(player.Position + d:Normalized() * T.lu(sp.dv.Through), 10) end
                end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Defiant Dance: press to brace (up to MaxDuration s, rooted, no attacks): FinalPhysicalDR% less physical damage and
    -- FinalMagicDR% less magic; let go to strike (IR.wRelease). Fervor's timer waits meanwhile.
    W = {
        name = "Defiant Dance", spell = "IreliaW",
        kind = "self", cdAfter = true,
        cd = { 20, 20, 18, 16, 14, 12, 10 }, cost = { 70, 75, 80, 85, 90, 90 }, cast = 0, anim = "irelia_spell2",
        snd = { cast = "sfx_Irelia_IreliaW_OnCast", mis = false, hit = false },
        vo = "vo_Irelia_IreliaW_cast3D",
        dv = { MaxDuration = { 0, 1.5, 1.5, 1.5, 1.5, 1.5, 1.5 }, MinDamage = { 0, 10, 20, 30, 40, 50, 60 }, MaxDamage = { 0, 30, 60, 90, 120, 150, 180 }, ChargeTimeForMax = { 0, 0.75, 0.75, 0.75, 0.75, 0.75, 0.75 }, MRReductionAmount = 0.5, Length = 775, Width = 240 },
        calc = {
            FinalPhysicalDR = function(T, v, c) return T.byLevel(40, 70) + 0.08 * T.ap() end,
            MinDamageCalc = function(T, v, c) return v("MinDamage") + 0.4 * T.totalAd() + 0.5 * T.ap() end,
            MaxDamageCalc = function(T, v, c) return v("MaxDamage") + 1.2 * T.totalAd() + 1.5 * T.ap() end,
            FinalMagicDR = function(T, v, c) return (c("FinalPhysicalDR")) * (v("MRReductionAmount")) end,
        },
        fire = function(T, ctx)
            local p = T.state().p
            p.wHold = { f = 0, rank = ctx.rank, fx = T.vfx("Irelia_W_DR", { model = true, track = 1.6 }) }
            p.pPaused = true
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Flawless Duet: a blade (0.264 s) to a spot within 775; within BuffDuration s she throws the second (the recast,
    -- or on its own to her feet at the end) and they meet (IR.converge). The cooldown starts then.
    E = {
        name = "Flawless Duet", spell = "IreliaE",
        kind = "circle", cdAfter = true,
        cd = { 16, 16, 14.5, 13, 11.5, 10, 10 }, cost = 50, cast = 0, anim = "irelia_spell3", range = 775, radius = 70,
        snd = { cast = "sfx_Irelia_IreliaEMissile_OnMissileLaunch", mis = false, hit = false },
        vo = "vo_Irelia_IreliaE_cast3D",
        dv = { BaseDamage = { 30, 70, 110, 150, 190, 230, 270 }, StunDuration = 0.75, BuffDuration = { 0, 3.5, 3.5, 3.5, 3.5, 3.5, 3.5 }, MaxRange = { 0, 775, 775, 775, 775, 775, 775 }, MarkDuration = { 0, 5, 5, 5, 5, 5, 5 }, APRatio = 1, Flight = 0.264, LineWidth = 140, Converge = 0.25 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local sp, player, p = ctx.sp, ctx.player, T.state().p
            local at = ctx.point
            T.vfx("Irelia_E_cas", { model = true })
            T.vfx("Irelia_E_Mis_01", { pos = player.Position, targetPos = at, height = 60, track = sp.dv.Flight })
            p.e = { a = at, rank = ctx.rank, flight = T.frames(sp.dv.Flight), left = T.frames(T.val(sp.dv.BuffDuration, ctx.rank)) }
            T.state().s.E.recast = { left = p.e.left + p.e.flight + 2, text = "2" }
        end,
        recast = function(T, rc, player, aim)
            local p = T.state().p
            local e = p.e
            if not e or e.flight > 0 or e.b then return true end
            IR.second(player, T.clamp(player.Position, aim, D.E.range))
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Vanguard's Edge: a barrage (1000, 160 wide, 2000/s) through everything for MissileDamage (champions turn
    -- Unsteady); on the first champion it stops and leaves a cage (CAGE, a guess) for ZoneDuration s: crossing its
    -- edge the first time costs ZoneDamage and a SlowAmount% slow for CCDuration s
    R = {
        name = "Vanguard's Edge", spell = "IreliaR",
        kind = "line",
        cd = { 125, 125, 105, 85, 0, 0, 0 }, cost = 100, cast = 0.4, anim = "irelia_spell4", range = 1000, width = 160, speed = 2000,
        vfx = { cast = "Irelia_R_cas" },
        snd = { cast = "sfx_Irelia_IreliaR_OnCast", mis = false, hit = false },
        vo = "vo_Irelia_IreliaR_cast3D",
        dv = { BaseMissileDamage = { 50, 125, 200, 275, 350, 425, 500 }, BaseZoneDamage = { 50, 125, 200, 275, 350, 425, 500 }, CCDuration = { 0, 1.5, 1.5, 1.5, 1.5, 1.5, 1.5 }, SlowAmount = { 0, 90, 90, 90, 90, 90, 90 }, MarkDuration = { 0, 5, 5, 5, 5, 5, 5 }, ZoneDuration = 2.5, APRatio = 1, Cage = 375 },
        calc = {
            MissileDamage = function(T, v, c) return v("BaseMissileDamage") + v("APRatio") * T.ap() end,
            ZoneDamage = function(T, v, c) return v("BaseZoneDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local sp, player, r, p = ctx.sp, ctx.player, ctx.rank, T.state().p
            ctx.hits = {}
            T.play("sfx_Irelia_IreliaR_onmissilelaunch", 1)
            local m
            m = T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, pierce = true, vfx = "Irelia_R_Mis", height = 70,
                spec = { dmg = { calc = "MissileDamage", type = "magic" }, onHit = function(T, c, e)
                    IR.mark(e)
                    IR.spellHits(c, e)
                    T.play(T.isChampion(e) and "sfx_Irelia_IreliaR_OnHit_champ" or "sfx_Irelia_IreliaR_OnHit_minion", 0.9)
                    if T.isChampion(e) and not p.cage then
                        m.left = 0
                        T.vfx("Irelia_R_Hit_Aoe", { pos = e.Position })
                        T.vfx("Irelia_R_Mis_End_child", { pos = e.Position })
                        p.cage = { pos = e.Position, left = T.frames(sp.dv.ZoneDuration), rank = r, inside = {}, hit = {},
                            fx = T.vfx("Irelia_R_groundlines", { pos = e.Position, track = sp.dv.ZoneDuration }) }
                        for _, x in ipairs(T.enemiesNear(e.Position, T.lu(sp.dv.Cage))) do p.cage.inside[GetPtrHash(x)] = true end
                        T.play("sfx_Irelia_IreliaR2_OnBuffActivate", 0.9)
                    end
                end } })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = 0, pLeft = 0, unsteady = {} } end,
        asBonus = function(T) local p = T.state().p; return p.stacks * T.calc(D.passive, "SingleStackAS", 1) / 100 end,
        noCast = function(T) return T.state().p.wHold ~= nil end,
        noAttack = function(T) return T.state().p.wHold ~= nil end,
        speedMult = function(T) if T.state().p.wHold then return 0 end return 1 end,
        locomotion = function(T, moving) if T.state().p.wHold then return "irelia_spell2", 324.7 end end,
        mitigate = function(T, player, dmg, flags, source)
            local p = T.state().p
            if not p.wHold and not (p.wKeep and p.wKeep > 0) then return dmg end
            local r = math.max(1, T.rank("W"))
            local magic = (flags or 0) & (DamageFlag.DAMAGE_LASER | DamageFlag.DAMAGE_EXPLOSION | DamageFlag.DAMAGE_FIRE) ~= 0
            local dr = T.calc(D.W, magic and "FinalMagicDR" or "FinalPhysicalDR", r) / 100
            T.vfx("Irelia_W_Block", { model = true })
            T.play("sfx_Irelia_IreliaWDefence_block_self", 0.6)
            return dmg * (1 - math.min(0.9, dr))
        end,
        autoHitVfx = function(T, crit)
            if T.state().p.stacks >= D.passive.dv.MaxStacks then return crit and "Irelia_BA_Hit_Crit" or "Irelia_P_Hit_02" end
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            if t.isGrid then return end
            local p = T.state().p
            if p.stacks > 0 and T.isChampion(t) then p.pLeft = T.frames(D.passive.dv.BuffDuration) end
            if p.stacks >= D.passive.dv.MaxStacks then T.damage(player, t, T.calc(D.passive, "OnHitBonus", 1), "magic") end
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.stacks > 0 and not p.wHold then
                p.pLeft = p.pLeft - 1
                if p.pLeft <= 0 then p.stacks = 0; T.recache() end
            end
            for h, m in pairs(p.unsteady) do
                m.left = m.left - 1
                if m.left <= 0 or not T.validTarget(m.e) then T.vfxStop(m.fx); p.unsteady[h] = nil end
            end
            if p.wKeep and p.wKeep > 0 then p.wKeep = p.wKeep - 1 end
            local h = p.wHold
            if h then
                h.f = h.f + 1
                local r = h.rank
                if h.f == T.frames(T.val(D.W.dv.ChargeTimeForMax, r)) then
                    T.vfx("Irelia_W_FullPower", { model = true })
                    T.play("sfx_Irelia_IreliaWCharged_cast", 0.8)
                end
                if not Input.IsButtonPressed(T.KEYS.W, player.ControllerIndex) or h.f >= T.frames(T.val(D.W.dv.MaxDuration, r)) then
                    IR.wRelease(player)
                end
            end
            local e = p.e
            if e then
                if e.flight > 0 then
                    e.flight = e.flight - 1
                    if e.flight == 0 then
                        e.fx = T.vfx("Irelia_E_Blades", { pos = e.a, track = 4 })
                        T.play("sfx_Irelia_IreliaE2_buffactivate", 0.7)
                    end
                elseif e.b then
                    e.bFlight = e.bFlight - 1
                    if e.bFlight == 0 then
                        e.conv = T.frames(D.E.dv.Converge)
                        T.vfx("Irelia_E_Mis_02", { pos = e.b, targetPos = e.a, height = 40, track = D.E.dv.Converge })
                    end
                    if e.conv then
                        e.conv = e.conv - 1
                        if e.conv <= 0 then
                            p.e = nil
                            T.vfxStop(e.fx); T.vfxStop(e.bfx)
                            IR.converge(player, e.a, e.b, e.rank)
                            T.startCd("E")
                        end
                    end
                else
                    e.left = e.left - 1
                    if e.left <= 0 then IR.second(player, player.Position) end
                end
            end
            local c = p.cage
            if c then
                c.left = c.left - 1
                local rad = T.lu(D.R.dv.Cage)
                for _, x in ipairs(T.enemiesNear(c.pos, rad + 80)) do
                    local hh = GetPtrHash(x)
                    local inside = x.Position:Distance(c.pos) <= rad
                    if (c.inside[hh] or false) ~= inside and not c.hit[hh] then
                        c.hit[hh] = true
                        T.damage(player, x, T.calc(D.R, "ZoneDamage", c.rank), "magic")
                        T.slow(x, T.val(D.R.dv.SlowAmount, c.rank) / 100, T.val(D.R.dv.CCDuration, c.rank))
                        T.vfx("Irelia_R_Wall_Hit", { follow = x, height = T.midHeight(x) })
                        T.play("sfx_Irelia_IreliaR2_hit", 0.8)
                    end
                    c.inside[hh] = inside
                end
                if c.left <= 0 then T.vfxStop(c.fx); p.cage = nil end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.unsteady, p.cage, p.wHold = {}, nil, nil
            if p.e then T.state().s.E.recast = nil; p.e = nil; T.startCd("E") end
        end,
    },
}) D = kit.def

-- the second blade: thrown at `to`, then the two meet
function IR.second(player, to)
    local p = T.state().p
    local e = p.e
    T.state().s.E.recast = nil
    e.b = to
    e.bFlight = T.frames(D.E.dv.Flight)
    T.playAction("irelia_spell3_b", 1, (to - player.Position):Normalized(), true)
    T.vfx("Irelia_E_cas_02", { model = true })
    T.vfx("Irelia_E_Mis_01", { pos = player.Position, targetPos = to, height = 60, track = D.E.dv.Flight })
    T.play("sfx_Irelia_IreliaESecondary_OnMissileCast", 0.9)
    T.vo("vo_Irelia_IreliaE2_cast3D", 0.4)
end
