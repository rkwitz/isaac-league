-- Renekton. Numbers from ../reference/league/renekton (scripts/champ_info.py renekton), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local RK = {}
RK.MAX = 100                 -- wiki: Fury 100
RK.DECAY_DELAY, RK.DECAY = 12, 4   -- wiki: after 12 s out of combat, 1 Fury every 0.25 s
RK.R_FURY_CAP = 75           -- wiki: Dominus's Fury per second stops at 75
RK.R_RADIUS = 375
RK.R_SCALE, RK.R_RANGE = 1.2, 25   -- wiki: 20% bigger, +25 attack range
RK.E_DIST, RK.E_SPEED, RK.E_WIDTH = 450, 760, 100   -- wiki: 450 at 760 + move speed; width a guess
RK.W_RANGE = 50              -- wiki: 175 range against his 125

-- Fury: +50% below half health; gaining it (or fighting) holds off the decay
function RK.fury(T, n)
    local p = T.state().p
    if T.H.hp < T.maxHp() * D.passive.dv.LowHealthPercentThreshold then n = n * (1 + D.passive.dv.FuryIncreasePercent) end
    p.fury = math.min(RK.MAX, p.fury + n)
    p.combat = T.frame()
end
-- an empowered basic ability spends 50 Fury
function RK.spend(T)
    local p = T.state().p
    if p.fury < D.passive.dv.FuryCost then return false end
    p.fury = p.fury - D.passive.dv.FuryCost
    return true
end

-- Slice and Dice: one dash; hitting something opens the recast (Dice)
function RK.dash(T, ctx, dice)
    local sp, player, r = D.E, ctx.player, ctx.rank
    local emp = dice and RK.spend(T)
    ctx.hits, ctx.any, ctx.fury = {}, false, 0
    local spec = { dmg = { calc = emp and "EmpDamage" or "BasicDamage", type = "physical", from = sp }, vfx = { hit = "Renekton_E_tar" },
        snd = { hit = false },
        onHit = function(T, c, e)
            c.any = true
            if not emp and c.fury < sp.dv.FuryMax then
                local g = math.min(sp.dv.FuryMax - c.fury, T.isChampion(e) and sp.dv.ChampionRageGeneration or sp.dv.MinionRageGeneration)
                c.fury = c.fury + g
                RK.fury(T, g)
            end
        end }
    T.playAction("renekton_spell3", 1, ctx.dir, false)
    T.vfx(emp and "Renekton_E_rage" or "Renekton_E_cas", { model = true, dir = ctx.dir, track = 0.6 })
    T.play(dice and "sfx_Renekton_RenektonDice_OnCast" or "sfx_Renekton_RenektonSliceAndDice_OnCast", 0.9)
    T.vo(dice and "vo_Renekton_RenektonDice_cast3D" or "vo_Renekton_RenektonSliceAndDice_cast3D", 0.5)
    local to = T.room():GetClampedPosition(player.Position + ctx.dir * T.lu(RK.E_DIST), 20)
    T.dash(ctx, to, RK.E_SPEED + T.ms(), { hitPath = true, width = RK.E_WIDTH, spec = spec, onEnd = function(T, c)
        local st = T.state().s.E
        if not dice and c.any then
            st.recast = { left = T.frames(sp.dv.DiceTimer), text = "E", onExpire = function(T) T.startCd("E") end }
        else
            st.recast = nil
            T.startCd("E")
        end
    end })
end

local kit = T.define("renekton", {
    base = { hp = 660, hpLvl = 111, regen = 8, regenLvl = 0.75, ad = 69, adLvl = 4.15, armor = 35, armorLvl = 5.2, mr = 28, mrLvl = 2.05, ms = 345, range = 125, as = 0.665, asLvl = 0.0275, windupOffset = -0.1227 },
    -- no mana: Fury (Reign of Anger) is his resource
    anims = {
        idle = "renekton_idle1", run = "renekton_run", death = "renekton_death", runSpeed = 364,   -- the run clip's own speed (feet) x skin scale
        len = {
            renekton_attack1_60fps = 2.23, renekton_attack2_60fps = 2.37, renekton_channel = 1.03, renekton_channel_windup = 1.03,
            renekton_crit_60fps = 1.03, renekton_dance = 8.03, renekton_death = 3.1, renekton_idle1 = 3.2,
            renekton_idle2 = 2.53, renekton_idle3 = 5.47, renekton_joke = 5.37, renekton_laugh = 4.17,
            renekton_run = 0.83, renekton_spell1 = 0.9, renekton_spell2 = 1.13, renekton_spell2_raged = 1.4,
            renekton_spell3 = 0.8, renekton_spell4 = 1.03, renekton_taunt = 7.37,
        },
        impact = { renekton_attack1_60fps = 16, renekton_attack2_60fps = 16.1, renekton_crit_60fps = 16 },   -- castFrame
    },
    attack = {
        anims = { "renekton_attack1_60fps", "renekton_attack2_60fps" }, crit = "renekton_crit_60fps",
        snd = { "sfx_Renekton_RenektonBasicAttack", "sfx_Renekton_RenektonBasicAttack2" },
        hit = "Renekton_BA_tar_01", critHit = "Renekton_BA_tar_crit_01",
    },
    greet = "vo_Renekton_Move2DFirst",
    killVo = "vo_Renekton_Kill3DGeneral",
    -- Reign of Anger: Fury (0-100) is his resource: 5 per attack, more from abilities, +50% below half health; it
    -- drains 4/s after 12 s out of combat. At 50+ his next Cull the Meek, Ruthless Predator or Dice spends 50 to
    -- be empowered (empowered casts make no Fury).
    passive = {
        name = "Reign of Anger",
        dv = { FuryPerAttack = 5, FuryIncreasePercent = 0.5, LowHealthPercentThreshold = 0.5, InCombatDuration = 12, FuryCost = 50 },
        ready = function(T) return (T.state().p.fury or 0) >= D.passive.dv.FuryCost end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Cull the Meek: a swing around him (400, 480 in Dominus): damage, healing per enemy (capped), Fury per enemy
    Q = {
        name = "Cull the Meek", spell = "RenektonCleave",
        kind = "self",
        cd = 7, cast = 0, anim = "renekton_spell1", radius = 400,
        dv = { BaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, BaseADRatio = 1, BaseMinionHeal = { 1, 2, 3, 4, 5, 6, 7 }, MinionHealADRatio = 0.02, ChampHeal = { 4, 12, 20, 28, 36, 44, 52 }, ChampionHealADRatio = 0.17, BasicHealCap = { 25, 50, 75, 100, 125, 150, 175 }, EmpoweredBaseDamage = { 45, 90, 135, 180, 225, 270, 315 }, EmpoweredADRatio = 1.4, EmpoweredHealCap = { 100, 200, 300, 400, 500, 600, 700 }, EmpoweredHealMultiplier = 3, Range = 400, UltimateRangeMod = 1.2, MinionFuryGain = 2.5, ChampionFuryGain = 10, FuryGainCap = 30 },
        calc = {
            BasicDamage = function(T, v, c) return v("BaseDamage") + v("BaseADRatio") * T.bonusAd() end,
            EmpDamage = function(T, v, c) return v("EmpoweredBaseDamage") + v("EmpoweredADRatio") * T.bonusAd() end,
            NonChampHealing = function(T, v, c) return v("BaseMinionHeal") + v("MinionHealADRatio") * T.bonusAd() end,
            ChampHealing = function(T, v, c) return v("ChampHeal") + v("ChampionHealADRatio") * T.bonusAd() end,
            EmpNonChampHealing = function(T, v, c) return (c("NonChampHealing")) * (v("EmpoweredHealMultiplier")) end,
            EmpChampHealing = function(T, v, c) return (c("ChampHealing")) * (v("EmpoweredHealMultiplier")) end,
        },
        dmg = { calc = "BasicDamage", type = "physical" },
        vo = "vo_Renekton_RenektonCleave_cast3D",
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            local emp = ctx.emp
            local ult = T.hasBuff("R")
            local radius = sp.dv.Range * (ult and sp.dv.UltimateRangeMod or 1)
            T.vfx(emp and "Renekton_Q_cas_rage" or "Renekton_Q_cas", { model = true, dir = ctx.dir })
            T.vfx("Renekton_Q_Floor_AoE" .. (emp and "_rage" or "") .. (ult and "_big" or ""), { pos = player.Position })
            ctx.hits = {}
            local healed, fury = 0, 0
            local cap = T.val(emp and sp.dv.EmpoweredHealCap or sp.dv.BasicHealCap, r)
            local spec = { dmg = { calc = emp and "EmpDamage" or "BasicDamage", type = "physical" }, vfx = { hit = "Renekton_Q_tar" } }
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(radius))) do
                if not e.isGrid then
                    T.hit(ctx, e, 1, spec)
                    local champ = T.isChampion(e)
                    local h = T.calc(sp, (emp and "Emp" or "") .. (champ and "ChampHealing" or "NonChampHealing"), r)
                    h = math.min(h, cap - healed)
                    if h > 0 then healed = healed + h; T.heal(player, h) end
                    if not emp and fury < sp.dv.FuryGainCap then
                        local g = math.min(sp.dv.FuryGainCap - fury, champ and sp.dv.ChampionFuryGain or sp.dv.MinionFuryGain)
                        fury = fury + g
                        RK.fury(T, g)
                    end
                end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ruthless Predator: his next attack within 6 s (+50 range, attack reset) strikes twice (empowered: three times)
    -- for HitDamage each with the Spell2 clip, stunning 0.75 s (1.5 s). Normal: Fury per strike, +10 on a champion.
    W = {
        name = "Ruthless Predator", spell = "RenektonPreExecute",
        kind = "self",
        cd = { 0, 16, 14, 12, 10, 8, 0 }, cast = 0,
        dv = { BaseDamagePerHit = { -10, 5, 20, 35, 50, 65, 80 }, TotalADPerHit = 0.75, StunDuration = 0.75, EnragedStunDuration = 1.5, BonusFuryVsChamps = 10, BuffDuration = 6 },
        calc = {
            BasicTotalDamage = function(T, v, c) return (c("HitDamage")) * (2) end,
            EmpTotalDamage = function(T, v, c) return (c("HitDamage")) * (3) end,
            HitDamage = function(T, v, c) return v("BaseDamagePerHit") + v("TotalADPerHit") * T.totalAd() end,
        },
        snd = { cast = "sfx_Renekton_RenektonPreExecute_OnCast", mis = false, hit = false },
        empower = {
            seconds = 6, range = RK.W_RANGE,
            onHit = function(T, ctx, e)
                local sp, r, player = D.W, ctx.rank, ctx.player
                local p = T.state().p
                T.vfxStop(p.wFx); p.wFx = nil
                T.play("sfx_Renekton_RenektonPreExecute_buffdeactivate", 0.5)
                if e.isGrid then return end
                local n = ctx.emp and 3 or 2
                for i = 1, n do
                    T.damage(player, e, T.calc(sp, "HitDamage", r), "physical")
                    if not ctx.emp and i > 1 then RK.fury(T, D.passive.dv.FuryPerAttack) end
                end
                if not ctx.emp and T.isChampion(e) then RK.fury(T, sp.dv.BonusFuryVsChamps) end
                if T.validTarget(e) then T.stun(e, ctx.emp and sp.dv.EnragedStunDuration or sp.dv.StunDuration) end
                T.vfx(ctx.emp and "Renekton_W_Swipe_Rage" or "Renekton_BA_tar_01", { follow = e, height = T.midHeight(e) })
            end,
        },
        fire = function(T, ctx)
            local p = T.state().p
            T.vfxStop(p.wFx)
            p.wFx = T.vfx(ctx.emp and "Renekton_W_Weapon_Hot_01" or "Renekton_W_Weapon_White_01", { model = true, track = D.W.empower.seconds })
            T.play("sfx_Renekton_RenektonPreExecute_OnBuffActivate", 0.7)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Slice and Dice: a dash (450) through enemies (BasicDamage, Fury); a hit opens the recast for 4 s: Dice, which
    -- with 50 Fury deals EmpDamage instead (the armor shred has no Isaac stat). The cooldown starts after.
    E = {
        name = "Slice and Dice", spell = "RenektonSliceAndDice",
        kind = "custom",
        cd = { 16, 16, 14.5, 13, 11.5, 10, 10 }, cast = 0, range = 450, width = 100, cdAfter = true,
        dv = { BaseDamage = { 10, 40, 70, 100, 130, 160, 190 }, BaseADRatio = 0.9, EnragedBaseDamage = { 25, 70, 115, 160, 205, 250, 295 }, EnragedADRatio = 1.35, EnragedArmorShred = { 22.5, 25, 27.5, 30, 32.5, 35, 37.5 }, ShredTimer = 4, MinionRageGeneration = 2, ChampionRageGeneration = 10, FuryMax = 30, DiceTimer = 4, BaseDashSpeed = 750 },
        calc = {
            BasicDamage = function(T, v, c) return v("BaseDamage") + v("BaseADRatio") * T.bonusAd() end,
            EmpDamage = function(T, v, c) return v("EnragedBaseDamage") + v("EnragedADRatio") * T.bonusAd() end,
        },
        snd = { cast = false, mis = false, hit = false },
        fire = function(T, ctx) RK.dash(T, ctx, false) end,
        recast = function(T, rc, player, aim)
            if T.dashing() then return false end
            T.state().s.E.recast = nil
            local ctx = { key = "E", sp = D.E, rank = T.rank("E"), player = player, aim = aim, dir = T.dirTo(player.Position, aim) }
            RK.dash(T, ctx, true)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Dominus: 15 s of HealthGain max health (healed too), 20% bigger, +25 range, a 375 aura dealing
    -- TotalDamagePerSecond magic in half-second ticks, 20 Fury at once and 5/s up to 75
    R = {
        name = "Dominus", spell = "RenektonReignOfTheTyrant",
        kind = "self",
        cd = { 120, 120, 100, 80, 80, 80, 80 }, cast = 0.25, anim = "renekton_spell4",
        vfx = { cast = "Renekton_R_cas" },
        dv = { HealthGain = { 100, 300, 500, 700, 900, 1100, 1300 }, AuraDamagePerSecond = { -30, 60, 150, 240, 330, 420, 510 }, FuryPerSecond = 5, FuryOnCast = 20, BuffDuration = 15, TickRate = 0.5 },
        calc = {
            TotalDamagePerSecond = function(T, v, c) return v("AuraDamagePerSecond") + 0.1 * T.ap() + 0.1 * T.bonusAd() end,
        },
        vo = "vo_Renekton_RenektonReignOfTheTyrant_cast3D",
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            local p = T.state().p
            local sec = sp.dv.BuffDuration
            local hp = T.val(sp.dv.HealthGain, r)
            T.vfxStop(p.rFx1); T.vfxStop(p.rFx2)
            p.rFx1 = T.vfx("Renekton_R_buf", { model = true, track = sec })
            p.rFx2 = T.vfx("Renekton_R_weapon", { model = true, track = sec })
            T.play("sfx_Renekton_RenektonReignOfTheTyrant_OnBuffActivate", 0.8)
            T.buff("R", { hp = hp, seconds = sec, onEnd = function(T)
                local q = T.state().p
                T.vfxStop(q.rFx1); T.vfxStop(q.rFx2); q.rFx1, q.rFx2 = nil, nil
                T.vfx("Renekton_R_end", { model = true })
                T.play("sfx_Renekton_RenektonReignOfTheTyrant_OnBuffDeactivate", 0.7)
                T.recache()
            end })
            T.heal(player, hp)
            RK.fury(T, sp.dv.FuryOnCast)
            ctx.hits = {}
            T.zone(ctx, player.Position, { radius = RK.R_RADIUS, seconds = sec, every = sp.dv.TickRate, follow = player,
                spec = { dmg = function(T, rank) return T.calc(D.R, "TotalDamagePerSecond", rank) * D.R.dv.TickRate end, dmgType = "magic", snd = { hit = false } } })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { fury = 0, combat = -9999 } end,
        resource = function(T) return T.state().p.fury or 0, RK.MAX end,
        -- an empowered basic ability spends the Fury as it's cast
        onCast = function(T, ctx)
            if ctx.key == "Q" or ctx.key == "W" then ctx.emp = RK.spend(T) end
        end,
        range = function(T, player, r) if T.hasBuff("R") then return r + RK.R_RANGE end end,
        modelScale = function(T) if T.hasBuff("R") then return RK.R_SCALE end end,
        attackAnim = function(T, n, player, t)
            local em = T.state().empower
            if em and em.ctx.key == "W" then
                return em.ctx.emp and "renekton_spell2_raged" or "renekton_spell2",
                    em.ctx.emp and "sfx_Renekton_RenektonSuperExecute" or "sfx_Renekton_RenektonExecute"
            end
        end,
        -- Ruthless Predator's strikes replace the attack's own damage
        dealing = function(T, e, dmg, kind, isAuto)
            local em = T.state().empower
            if isAuto and em and em.ctx.key == "W" then return 0 end
            return dmg
        end,
        onAutoHit = function(T, player, t)
            RK.fury(T, D.passive.dv.FuryPerAttack)
        end,
        onSpellHit = function(T) T.state().p.combat = T.frame() end,
        onDamage = function(T) T.state().p.combat = T.frame() end,
        tick = function(T, player)
            local p = T.state().p
            local ready = p.fury >= D.passive.dv.FuryCost
            if ready and not p.glow then
                p.glow = T.vfx("Renekton_P_Eye_Glow", { model = true, track = 1e6 })
                T.play("sfx_Renekton_RenektonRageReady_OnBuffActivate", 0.6)
                T.vo("vo_Renekton_Spell3DPReady", 0.3)
            elseif not ready and p.glow then T.vfxStop(p.glow); p.glow = nil end
            if T.hasBuff("R") then
                p.combat = T.frame()
                if p.fury < RK.R_FURY_CAP then p.fury = math.min(RK.R_FURY_CAP, p.fury + D.R.dv.FuryPerSecond / T.FPS) end
            elseif p.fury > 0 and T.frame() - p.combat > T.frames(RK.DECAY_DELAY) then
                p.fury = math.max(0, p.fury - RK.DECAY / T.FPS)
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.glow, p.wFx = nil, nil
        end,
    },
}) D = kit.def
