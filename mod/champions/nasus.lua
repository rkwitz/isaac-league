-- Nasus. Numbers from ../reference/league/nasus (scripts/champ_info.py nasus), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...
-- TODO calculation parts not translated: BuffCounterByCoefficientCalculationPart

local D
local kit = T.define("nasus", {
    base = { hp = 650, hpLvl = 104, regen = 9, regenLvl = 0.9, ad = 67, adLvl = 4, armor = 34, armorLvl = 4.7, mr = 32, mrLvl = 2.05, ms = 350, range = 125, as = 0.638, asLvl = 0.0348, windupOffset = -0.0986 },
    mana = { 326, 62, 1.49, 0.1 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "nasus_base_idle1", run = "nasus_base_run_intro", death = "nasus_base_death", runSpeed = 362.6,   -- the run clip's own speed (feet) x skin scale
        spawn = "nasus_base_recall_winddown",   -- played in the recall arrival beam
        len = {
            nasus_attack1 = 2.23, nasus_attack2 = 2.23, nasus_base_dance = 1.17, nasus_base_death = 2.37,
            nasus_base_idle1 = 2.17, nasus_base_idle2 = 10.7, nasus_base_joke = 6.7, nasus_base_laugh = 3.7,
            nasus_base_leadin = 1.3, nasus_base_recall_leadin = 1.03, nasus_base_recall_loop = 2.17, nasus_base_recall_winddown = 1.53,
            nasus_base_run1 = 1.1, nasus_base_run_fast = 1.5, nasus_base_run_haste = 2.43, nasus_base_run_intro = 1.37,
            nasus_base_spell2_full = 0.83, nasus_base_spell3_full = 1.37, nasus_base_spell4_full = 1.17, nasus_base_taunt = 5.37,
            nasus_channel = 1.03, nasus_channelin = 1.03, nasus_crit = 2.23, nasus_spell1 = 2.23,
        },
        impact = { nasus_attack1 = 10, nasus_attack2 = 10, nasus_crit = 10 },   -- castFrame
    },
    attack = {
        anims = { "nasus_attack1", "nasus_attack2" }, crit = "nasus_crit",
        snd = { "sfx_Nasus_NasusBasicAttack", "sfx_Nasus_NasusBasicAttack2" },
        hit = "Nasus_AA_Tar", critHit = "Nasus_Crit_Tar",
    },
    greet = "vo_Nasus_Move2DStandard",
    killVo = "vo_Nasus_Laugh3DGeneral",
    -- Soul Eater: life steal on his attacks, 10% / 15% / 20% at levels 1 / 7 / 13
    passive = {
        name = "Soul Eater",
        calc = {
            LifestealTooltip = function(T, v, c) return T.breakpoints(10, 0, { { 7, 0, 5 }, { 13, 0, 5 } }) end,
        },
        tip = "Nasus has an additional {LifestealTooltip}% Life Steal.",
        text = function(T) local s = T.state().p.stacks or 0; return s > 0 and tostring(s) or nil end,
    },
    -- Siphoning Strike: the next attack (within 10 s, 50 more range) deals BonusDamage plus every stack; a kill with it
    -- adds 4 stacks for good, 10 on Isaac's bosses and champion monsters. The stacks last the run.
    Q = {
        name = "Siphoning Strike", spell = "NasusQ",
        kind = "self",
        cd = { 8.5, 7.5, 6.5, 5.5, 4.5, 3.5, 2.5 }, cost = 20,
        dv = { BonusRange = 50, BonusDamage = { 10, 30, 50, 70, 90, 110, 130 }, BasicStacks = 4, BigStacks = 10, BuffDuration = 10 },
        calc = {
            TotalDamage = function(T, v, c) return v("BonusDamage") + 1 * T.totalAd() + (T.state().p.stacks or 0) end,
        },
        snd = { cast = "sfx_Nasus_NasusQ_OnCast", mis = false, hit = false },
        empower = {
            seconds = 10, range = 50, anim = "nasus_spell1", snd = "sfx_Nasus_NasusQAttack", dmgType = "physical",
            -- the attack already deals his AD
            dmg = function(T, rank, ctx) return T.calc(ctx.sp, "TotalDamage", rank) - T.totalAd() end,
            onHit = function(T, ctx, e)
                local K = T.state()
                T.vfx("Nasus_Q_Tar", { follow = e, height = T.midHeight(e) })
                T.playKnown("sfx_Nasus_NasusQAttack_hit", 0.9)
                T.vo("vo_Nasus_NasusQAttack_cast3D", 0.3)
                T.vfxStop(K.p.qFx); T.vfxStop(K.p.qTrail); K.p.qFx, K.p.qTrail = nil, nil
                K.p.qMark = { e = GetPtrHash(e), frame = T.frame() }
            end,
        },
        fire = function(T, ctx)
            local K = T.state()
            T.play("sfx_Nasus_NasusQ_OnBuffActivate", 0.8)
            T.vfxStop(K.p.qFx); T.vfxStop(K.p.qTrail)
            K.p.qFx = T.vfx("Nasus_Q_Buf", { model = true })
            K.p.qTrail = T.vfx("Nasus_Q_Wpn_trail", { model = true, bone = "Buffbone_Glb_Weapon_1" })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Wither: an enemy within 700 is slowed 35%, 3% more each second up to MaxSlow over 5 s. (Its attack-speed part has
    -- nothing to act on in Isaac.)
    W = {
        name = "Wither", spell = "NasusW",
        kind = "target",
        cd = { 16, 15, 14, 13, 12, 11, 11 }, cost = 80, cast = 0.25, anim = "nasus_base_spell2_full", range = 700,
        vfx = { hit = "Nasus_W_tar" },
        dv = { SlowBase = 35, SlowPerTick = { 0, 3, 6, 9, 12, 15, 18 }, MaxSlowTooltipOnly = { 35, 47, 59, 71, 83, 95, 107 }, AttackSpeedSlowMult = 0.75, Duration = 5 },
        snd = { cast = "sfx_Nasus_NasusW_OnCast", mis = false, hit = false },
        vo = "vo_Nasus_NasusW_cast3D",
        onHit = function(T, ctx, e)
            local sp, r, K = ctx.sp, ctx.rank, T.state()
            K.p.wither = { e = e, left = T.frames(T.calc(sp, "Duration", r)), sec = 0,
                           base = T.calc(sp, "SlowBase", r) / 100, per = T.calc(sp, "SlowPerTick", r) / 100 }
            T.slow(e, K.p.wither.base, 1.05)
            K.p.wFx = T.vfx("Nasus_W_Runes", { follow = e, height = 0 })
            K.p.wSnd = T.play("sfx_Nasus_NasusW_loop", 0.5)
        end,
        onFire = function(T, ctx) T.vfx("Nasus_W_Hand_Glow", { model = true }) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Spirit Fire: a burst of InitialDamage at a point within 650, then 5 s of burning ground (radius 380) dealing
    -- TotalDotDamage over its length. (Its armor shred: Isaac's monsters have no armor.)
    E = {
        name = "Spirit Fire", spell = "NasusE",
        kind = "circle",
        cd = 12, cost = { 60, 70, 80, 90, 100, 100 }, cast = 0.25, anim = "nasus_base_spell3_full", range = 650, radius = 380,
        vfx = { hit = "Nasus_E_Cas_Tar" },
        dv = { DamagePerTick = { 10, 10, 16, 22, 28, 34, 34 }, ArmorShredPercent = { -0.3, -0.3, -0.35, -0.4, -0.45, -0.5, -0.5 }, Duration = 5, InitialHitDamage = { 50, 50, 80, 110, 140, 170, 170 }, Effect1Amount = { 10, 10, 16, 22, 28, 34, 34 }, Effect2Amount = { -0.3, -0.3, -0.35, -0.4, -0.45, -0.5, -0.5 }, Effect3Amount = 5, Effect4Amount = { 50, 50, 80, 110, 140, 170, 170 } },
        calc = {
            TotalDotDamage = function(T, v, c) return (v("DamagePerTick") + 0.12 * T.ap()) * (v("Duration")) end,
            InitialDamage = function(T, v, c) return v("InitialHitDamage") + 0.6 * T.ap() end,
            TickDamage = function(T, v, c) return v("DamagePerTick") + 0.12 * T.ap() end,
        },
        dmg = { calc = "InitialDamage", type = "magic" },
        snd = { cast = "sfx_Nasus_NasusE_cast", mis = false, hit = "sfx_Nasus_NasusE_hit" },
        vo = "vo_Nasus_NasusE_cast3D",
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local pos = ctx.point
            T.vfx("Nasus_E_Staff_Swirl", { model = true })
            T.vfx("Nasus_E_Green_Ring", { pos = pos })
            ctx.hits = {}
            for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.radius))) do T.hit(ctx, e) end
            local tick = { dmg = { calc = "TickDamage", type = "magic" }, calc = sp.calc, dv = sp.dv, vfx = { hit = "Nasus_E_Tick_Tar" }, snd = { hit = false } }
            T.zone(ctx, pos, { radius = sp.radius, seconds = T.calc(sp, "Duration", r), every = 1, spec = tick,
                vfx = "Nasus_E_SpiritFire" })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Fury of the Sands: 15 s larger, with BonusHealth, InitialResistGain armor and magic resist, 50 more attack range;
    -- enemies within 400 take AOEDamagePercent of their max health each second (at most 240 to non-champions), and
    -- Siphoning Strike's cooldown is halved.
    R = {
        name = "Fury of the Sands", spell = "NasusR",
        kind = "self",
        cd = { 120, 120, 100, 80, 80, 80, 80 }, cost = { 100, 100, 100, 100, 100, 0 }, cast = 0.25, anim = "nasus_base_spell4_full",
        dv = { BonusHealth = { 150, 300, 450, 600, 750, 900, 1050 }, AttackRangeIncrease = 50, AOEDamagePercent = { 0.02, 0.03, 0.04, 0.05, 0.06, 0.07, 0.08 }, TickRate = 0.5, InitialResistGain = { 25, 40, 55, 70, 85, 100, 115 }, MaxDamageCap = 240, Duration = 15, QCDR = 0.5, SizeIncreasePercent = { 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55 }, BaseAoERadius = 376, MinAoERadius = 400 },
        calc = {
            DamageCalc = function(T, v, c) return v("AOEDamagePercent") + 0.0001 * T.ap() end,
        },
        pct = { DamageCalc = true },
        snd = { cast = "sfx_Nasus_NasusR_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, K, player = ctx.sp, ctx.rank, T.state(), ctx.player
            local hp = T.calc(sp, "BonusHealth", r)
            local res = T.calc(sp, "InitialResistGain", r)
            T.vfx("Nasus_R_Transform", { model = true })
            T.play("sfx_Nasus_NasusR_OnBuffActivate", 0.9)
            T.vfxStop(K.p.rAura); T.vfxStop(K.p.rAvatar)
            K.p.rAura = T.vfx("Nasus_R_Aura", { model = true })
            K.p.rAvatar = T.vfx("Nasus_R_Avatar", { model = true })
            K.p.rLoop = T.play("sfx_Nasus_NasusR_loop", 0.5)
            K.p.rTick = 0
            T.buff("R", { hp = hp, armor = res, mr = res, seconds = T.calc(sp, "Duration", r), onEnd = function()
                T.vfxStop(K.p.rAura); T.vfxStop(K.p.rAvatar); K.p.rAura, K.p.rAvatar = nil, nil
                T.vfx("Nasus_R_Transform_End", { model = true })
                T.play("sfx_Nasus_NasusR_OnBuffDeactivate", 0.9)
            end })
            T.heal(player, hp)   -- the new health comes full
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "stacks" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { stacks = 0 } end,
        onAutoHit = function(T, player, t, dealt)
            T.heal(player, dealt * T.calc(D.passive, "LifestealTooltip", 1) / 100)
            T.vfx("Nasus_P_Lifesteal", { model = true })
        end,
        onKill = function(T, player, npc)
            local m = T.state().p.qMark
            if m and m.e == GetPtrHash(npc) and T.frame() - m.frame <= 15 then
                local r = T.rank("Q")
                local p = T.state().p
                p.stacks = p.stacks + T.calc(D.Q, T.isChampion(npc) and "BigStacks" or "BasicStacks", r)
                p.qMark = nil
            end
        end,
        range = function(T, player, r) return T.hasBuff("R") and r + D.R.dv.AttackRangeIncrease or r end,
        modelScale = function(T)
            if not T.hasBuff("R") then return nil end
            return 1 + T.calc(D.R, "SizeIncreasePercent", T.rank("R"))
        end,
        tick = function(T, player)
            local K = T.state()
            local p = K.p
            -- Fury of the Sands halves Siphoning Strike's cooldown: it counts down twice as fast
            if T.hasBuff("R") then
                local q = K.s.Q
                if q.cd > 0 and T.frame() % 2 == 0 then q.cd = q.cd - 1 end
                p.rTick = (p.rTick or 0) + 1
                local r = T.rank("R")
                if p.rTick >= T.frames(T.calc(D.R, "TickRate", r)) then
                    p.rTick = 0
                    local share = T.calc(D.R, "DamageCalc", r) * T.calc(D.R, "TickRate", r)
                    local hpUnit = T.DMG_PER_LEAGUE * T.C.damageScale   -- Isaac HP per League HP
                    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(T.calc(D.R, "MinAoERadius", r)))) do
                        if not e.isGrid then
                            local dmg = share * T.pctHp(e, e.MaxHitPoints) / hpUnit
                            if not T.isChampion(e) then dmg = math.min(dmg, T.calc(D.R, "MaxDamageCap", r) * T.calc(D.R, "TickRate", r)) end
                            T.damage(player, e, dmg, "magic")
                        end
                    end
                end
            end
            -- Wither deepens every second
            local w = p.wither
            if w then
                w.left = w.left - 1
                if w.left <= 0 or not T.validTarget(w.e) then
                    T.vfxStop(p.wFx); p.wither, p.wFx = nil, nil
                    T.play("sfx_Nasus_NasusW_OnBuffDeactivate", 0.6)
                elseif w.left % T.frames(1) == 0 then
                    w.sec = w.sec + 1
                    T.slow(w.e, math.min(0.95, w.base + w.per * w.sec), 1.05)
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.qFx, p.qTrail, p.rAura, p.rAvatar, p.wFx, p.wither = nil, nil, nil, nil, nil, nil
        end,
    },
})
D = kit.def
