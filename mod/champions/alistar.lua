-- Alistar. Numbers from ../reference/league/alistar (scripts/champ_info.py alistar), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local ALI = {}
-- Triumphant Roar's stacks: at 7 (and off its 3 s cooldown) he roars for 5% max health
function ALI.stack(n)
    local p = T.state().p
    p.roar = math.min(D.passive.dv.PassiveMaxStacks, p.roar + n)
end
-- a stun or displacement on a champion (boss / champion monster) gives a stack
function ALI.cc(e)
    if not e.isGrid and T.isChampion(e) then ALI.stack(1) end
end

local kit = T.define("alistar", {
    base = { hp = 685, hpLvl = 120, regen = 8.5, regenLvl = 0.85, ad = 62, adLvl = 3.75, armor = 40, armorLvl = 4.7, mr = 32, mrLvl = 2.05, ms = 335, range = 125, as = 0.625, asLvl = 0.0213, windupOffset = 0 },
    mana = { 350, 40, 1.7, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "alistar_idle1", run = "alistar_run", death = "alistar_death", runSpeed = 336.6,   -- the run clip's own speed (feet) x skin scale
        len = {
            alistar_attack1 = 1.97, alistar_attack2 = 1.97, alistar_channel = 1.03, alistar_channel_windup = 1.03,
            alistar_crit_60fps = 1.93, alistar_dance = 5.2, alistar_death = 2, alistar_idle1 = 1.53,
            alistar_idle1_angry = 1.1, alistar_idle2 = 4.53, alistar_idle3 = 4.37, alistar_idle4 = 4.03,
            alistar_idlein = 1.17, alistar_laugh = 4.03, alistar_run = 1.03, alistar_run_fast = 1.37,
            alistar_run_stompy = 0.73, alistar_spell1 = 1.07, alistar_spell2 = 1.17, alistar_spell3 = 1.1,
            alistar_taunt = 5.03,
        },
        impact = { alistar_attack1 = 10, alistar_attack2 = 10, alistar_crit_60fps = 10 },   -- castFrame
    },
    attack = {
        anims = { "alistar_attack1", "alistar_attack2" }, crit = "alistar_crit_60fps",
        snd = { "sfx_Alistar_AlistarBasicAttack", "sfx_Alistar_AlistarBasicAttack2" },
        hit = "Alistar_BA_tar_01", critHit = "Alistar_BA_tar_crit_01",
    },
    greet = "vo_Alistar_Move2DStandard",
    killVo = "vo_Alistar_Laugh3DGeneral",
    -- Triumphant Roar: a stack when he stuns or displaces a champion (boss / champion monster) or a monster dies
    -- within 1000; a champion dying gives all 7. At 7, at most every 3 s, he roars and heals 5% of his max health.
    passive = {
        name = "Triumphant Roar",
        dv = { AlistarPassiveHealRatio = 0.05, AlistarPassiveAllyHealRatio = 1.4, PassiveCooldown = 3, PassiveMaxStacks = 7, PassiveStacksChampionKill = 7, PassiveAllyNumHeal = 15, DeathRadius = 1000 },
        calc = {
            BaseHeal = function(T, v, c) return v("AlistarPassiveHealRatio") * T.maxHp() end,
            AllyHeal = function(T, v, c) return (c("BaseHeal")) * (v("AlistarPassiveAllyHealRatio")) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Pulverize: everything within 375 is knocked up (stunned) for 1 s and takes damage
    Q = {
        name = "Pulverize", spell = "Pulverize",
        kind = "self",
        cd = { 15, 14, 13, 12, 11, 10, 9 }, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, anim = "alistar_spell1", radius = 375,
        vfx = { cast = "Alistar_Q_cas" },
        dv = { BaseDamage = { 20, 60, 100, 140, 180, 220, 260 }, APRatio = 0.8, AoERadius = 375, KnockupDuration = 1 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        snd = { cast = "sfx_Alistar_Pulverize_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            ctx.hits = {}
            T.play("sfx_Alistar_Pulverize_hitlocation", 0.9)
            for _, e in ipairs(T.enemiesNear(ctx.player.Position, T.lu(sp.dv.AoERadius))) do
                T.hit(ctx, e, 1, { dmg = { calc = "TotalDamage", type = "magic" }, cc = { knockup = sp.dv.KnockupDuration } })
                ALI.cc(e)
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Headbutt: charges (1200) an enemy within 650; on reaching it, damage and a 700 knockback over 0.5 s, then a
    -- 0.75 s stun
    W = {
        name = "Headbutt", spell = "Headbutt",
        kind = "target",
        cd = { 15, 14, 13, 12, 11, 10, 10 }, cost = { 50, 55, 60, 65, 70, 75 }, anim = "alistar_spell2", range = 650,
        dv = { KnockBackDistance = 700, Damage = { 0, 55, 110, 165, 220, 275, 330 }, StunDuration = 0.75, KnockUpDuration = 0.75, APRatio = 1, DashSpeed = 1200, KnockbackTime = 0.5, ArriveRange = 400 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + v("APRatio") * T.ap() end,
        },
        snd = { cast = "sfx_Alistar_Headbutt_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, t = ctx.sp, ctx.rank, ctx.target
            T.dash(ctx, t.Position, sp.dv.DashSpeed, { target = t, onEnd = function(T, c, pos)
                if not T.validTarget(t) or t.Position:Distance(pos) > T.lu(sp.dv.ArriveRange) + t.Size then return end
                c.hits = {}
                T.hit(c, t, 1, { dmg = { calc = "TotalDamage", type = "magic" } })
                T.vfx("Alistar_W_tar", { follow = t, height = T.midHeight(t) })
                T.play("sfx_Alistar_Headbutt_hit", 0.9)
                T.knockback(t, pos, sp.dv.KnockBackDistance)
                ALI.cc(t)
                local p = T.state().p
                p.later[#p.later + 1] = { left = T.frames(sp.dv.KnockbackTime), f = function()
                    if T.validTarget(t) then T.stun(t, sp.dv.StunDuration) end
                end }
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Trample: 5 s ghosted, a pulse every 0.5 s within 350 for a tenth of the damage; each pulse that hits a champion
    -- is a stack, and at 5 his next attack on a champion within 6 s stuns 1 s and adds AttackBonusDamage
    E = {
        name = "Trample", spell = "AlistarE",
        kind = "self",
        cd = { 12.5, 12, 11.5, 11, 10.5, 10, 9.5 }, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, anim = "alistar_spell3", radius = 350,
        dv = { APRatio = 0.7, TrampleDamage = { 80, 80, 110, 140, 170, 200, 230 }, BonusAARange = 50, Duration = 5, Radius = 350, MaxStacks = 5, StunDuration = 1, ProcDamageBase = 20, ProcDamageScale = 15, FullChargeDuration = 5, Pulse = 0.5, EmpowerWindow = 6 },
        calc = {
            TotalDamage = function(T, v, c) return v("TrampleDamage") + v("APRatio") * T.ap() end,
            AttackBonusDamage = function(T, v, c) return T.breakpoints(20, 15, {  }) end,
        },
        snd = { cast = "sfx_Alistar_AlistarE_hitlocation", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            local secs = sp.dv.Duration
            p.stacks, p.ready = 0, nil
            p.trample = T.frames(secs)
            T.vfx("Alistar_E_Trample_01", { model = true, track = secs })
            T.zone(ctx, ctx.player.Position, { radius = sp.dv.Radius, seconds = secs, every = sp.dv.Pulse, follow = ctx.player,
                vfx = "Alistar_E_TrampleAOE", spec = false,
                onTick = function(T, c, z)
                    c.hits = {}
                    local champ = false
                    for _, e in ipairs(T.enemiesNear(z.pos, T.lu(sp.dv.Radius))) do
                        T.hit(c, e, 1, { dmg = function() return T.calc(sp, "TotalDamage", r) * sp.dv.Pulse / secs end, dmgType = "magic" })
                        if not e.isGrid and T.isChampion(e) then champ = true end
                    end
                    if champ and p.stacks < sp.dv.MaxStacks and not p.ready then
                        p.stacks = p.stacks + 1
                        T.vfx("Alistar_E_stack_" .. p.stacks, { model = true, track = 1 })
                        if p.stacks >= sp.dv.MaxStacks then
                            p.ready = T.frames(sp.dv.EmpowerWindow)
                            T.play("sfx_Alistar_AlistarE_stack_final", 0.9)
                            T.vfxStop(p.rFx); p.rFx = T.vfx("Alistar_E_Ready", { model = true, track = sp.dv.EmpowerWindow })
                        else
                            T.play("sfx_Alistar_AlistarE_stack_0" .. p.stacks, 0.8)
                        end
                    end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Unbreakable Will: 7 s of RDamageReduction% less damage (the cleanse has nothing to clear in Isaac)
    R = {
        name = "Unbreakable Will", spell = "FerociousHowl",
        kind = "self",
        cd = { 120, 120, 100, 80, 120, 120, 120 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.25,
        vfx = { cast = "Alistar_R_cas" },
        dv = { RDuration = 7, RDamageReduction = { 45, 55, 65, 75, 85, 95, 105 } },
        snd = { cast = "sfx_Alistar_FerociousHowl_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local secs = ctx.sp.dv.RDuration
            T.buff("R", { seconds = secs })
            T.state().p.rCut = T.calc(ctx.sp, "RDamageReduction", ctx.rank) / 100
            T.vfx("Alistar_R_Glow", { model = true, track = secs })
            T.play("sfx_Alistar_FerociousHowl_OnBuffActivate", 0.8)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { roar = 0, roarCd = 0, stacks = 0, later = {}, trample = 0 } end,
        ghost = function(T) return (T.state().p.trample or 0) > 0 end,
        mitigate = function(T, player, dmg)
            if T.hasBuff("R") then return dmg * (1 - (T.state().p.rCut or 0)) end
            return dmg
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            if p.ready and not t.isGrid and T.isChampion(t) then
                p.ready = nil
                p.stacks = 0
                T.vfxStop(p.rFx); p.rFx = nil
                T.damage(player, t, T.calc(D.E, "AttackBonusDamage", 1), "magic")
                T.stun(t, D.E.dv.StunDuration)
                T.vfx("Alistar_E_StunImpact", { follow = t, height = T.midHeight(t) })
                T.play("sfx_Alistar_AlistarE_stun_buffactivate", 0.9)
                ALI.cc(t)
            end
        end,
        onKill = function(T, player, npc)
            if T.isChampion(npc) then ALI.stack(D.passive.dv.PassiveStacksChampionKill)
            elseif npc.Position:Distance(player.Position) <= T.lu(D.passive.dv.DeathRadius) then ALI.stack(1) end
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.roarCd > 0 then p.roarCd = p.roarCd - 1 end
            if p.roar >= D.passive.dv.PassiveMaxStacks and p.roarCd <= 0 then
                p.roar, p.roarCd = 0, T.frames(D.passive.dv.PassiveCooldown)
                T.heal(player, T.calc(D.passive, "BaseHeal", 1))
                T.vfx("Alistar_P_Heal_tar", { model = true })
                T.play("sfx_Alistar_AlistarP_cast", 0.9)
            end
            if p.trample > 0 then p.trample = p.trample - 1 end
            if p.ready then
                p.ready = p.ready - 1
                if p.ready <= 0 then p.ready = nil; p.stacks = 0; T.vfxStop(p.rFx); p.rFx = nil end
            end
            for i = #p.later, 1, -1 do
                local l = p.later[i]
                l.left = l.left - 1
                if l.left <= 0 then table.remove(p.later, i); l.f() end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.later, p.rFx = {}, nil
        end,
    },
})
D = kit.def
