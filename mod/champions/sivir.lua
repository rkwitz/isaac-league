-- Sivir. Numbers from ../reference/league/sivir (scripts/champ_info.py sivir), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local SIV = {}
-- Fleet of Foot's burst (decays over HasteDuration)
function SIV.fleet()
    local p = T.state().p
    if p.haste <= 0 then
        T.vfx("Sivir_passivehaste", { model = true, track = D.passive.dv.HasteDuration })
        T.play("sfx_Sivir_SivirPassiveSpeed_OnBuffActivate", 0.6)
    end
    p.haste = T.frames(D.passive.dv.HasteDuration)
    T.recache()
end
function SIV.hunt(secs, ms)
    local p = T.state().p
    T.vfxStop(p.rFx)
    T.buff("R", { ms = ms, seconds = secs, onEnd = function()
        T.vfxStop(T.state().p.rFx); T.play("sfx_Sivir_SivirR_OnBuffDeactivate", 0.7)
    end })
    p.rFx = T.vfx("Sivir_R_buf", { model = true, track = secs })
    T.play("sfx_Sivir_SivirR_OnBuffActivate", 0.8)
end
-- Ricochet: hop from enemy to enemy
function SIV.bounce(player, from, crit)
    local r = T.rank("W")
    local dv = D.W.dv
    local count, left = { [GetPtrHash(from)] = 1 }, dv.MaxBounces
    local ctx = { player = player, rank = r, sp = D.W, key = "W" }
    local function hop(src)
        if left <= 0 then return end
        local best, bd, fresh
        for _, e in ipairs(T.enemiesNear(src.Position, T.lu(dv.BounceRadius))) do
            local n = count[GetPtrHash(e)] or 0
            if e ~= src and not e.isGrid and n < 2 then
                local d = e.Position:Distance(src.Position)
                local isNew = n == 0
                if (isNew and not fresh) or (isNew == (fresh or false) and (not bd or d < bd)) then best, bd, fresh = e, d, isNew end
            end
        end
        if not best then return end
        left = left - 1
        count[GetPtrHash(best)] = (count[GetPtrHash(best)] or 0) + 1
        T.launch(ctx, { from = src.Position, target = best, speed = dv.BounceSpeed, vfx = "Sivir_W_mis", height = 70,
            onArrive = function(T, c, e)
                local dmg = T.calc(D.W, "BounceDamage", r) * (crit and (1 + T.critDamage()) or 1)
                if not T.isChampion(e) then dmg = dmg * dv.MinionDamageMod end
                T.damage(player, e, dmg, "physical")
                T.vfx("Sivir_W_Tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Sivir_SivirWBounce_hit", 0.7)
                hop(e)
            end })
    end
    hop(from)
end
-- Boomerang Blade's flight: out, then home on Sivir
function SIV.updateBlade(player)
    local p = T.state().p
    local b = p.blade
    if not b then return end
    local sp, ctx = D.Q, b.ctx
    local step
    if not b.back then
        step = math.min(T.perFrame(sp.speed), b.left)
    else
        local d = player.Position - b.pos
        local len = d:Length()
        step = T.perFrame(sp.dv.ReturnSpeed)
        if len <= step + player.Size then T.vfxStop(b.fx); p.blade = nil; return end
        b.dir = d * (1 / len)
    end
    ctx.hits = b.hits
    local w = T.lu(b.back and sp.dv.ReturnWidth or sp.width)
    for _, e in ipairs(T.inLine(b.pos, b.dir, step, w)) do
        if not e.isGrid and not b.hits[GetPtrHash(e)] then
            local dealt = T.hit(ctx, e, b.mult, { dmg = { calc = "TotalDamage", type = "physical" } })
            T.vfx("Sivir_Q_tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Sivir_SivirQ_hit", 0.7)
            if not T.isChampion(e) then b.mult = math.max(sp.dv.FallOffMinimum, b.mult - sp.dv.FallOffRatio) end
        end
    end
    b.pos = b.pos + b.dir * step
    T.moveVfx(b.fx, b.pos, b.dir)
    if not b.back then
        b.left = b.left - step
        if b.left <= 0 then
            b.back, b.hits, b.mult = true, {}, 1
            T.vfxStop(b.fx)
            b.fx = T.vfx("Sivir_Q_mis_return", { pos = b.pos, dir = b.dir, height = 70, track = 5 })
            T.play("sfx_Sivir_SivirQMissileReturn_OnMissileLaunch", 0.7)
        end
    end
end

local kit = T.define("sivir", {
    base = { hp = 600, hpLvl = 104, regen = 3.25, regenLvl = 0.55, ad = 60, adLvl = 2.5, armor = 30, armorLvl = 4, mr = 33, mrLvl = 1.1, ms = 335, range = 500, as = 0.625, asLvl = 0.016, windupOffset = -0.18 },
    mana = { 340, 45, 1.2, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "sivir_base_idle", run = "sivir_base_run_fast", death = "sivir_base_death", runSpeed = 301.6,   -- the run clip's own speed (feet) x skin scale
        spawn = "sivir_base_respawn",   -- played in the recall arrival beam
        len = {
            sivir_base_attack_01 = 3.7, sivir_base_attack_02 = 3.7, sivir_base_channel = 1.03, sivir_base_channelin = 1.03,
            sivir_base_dance_loop = 2.47, sivir_base_death = 3.77, sivir_base_idle = 2.03, sivir_base_idle2 = 4.03,
            sivir_base_idlein_attack = 0.97, sivir_base_idlein_run = 1, sivir_base_idlein_run2 = 1.07, sivir_base_joke = 4.53,
            sivir_base_laugh = 3.2, sivir_base_recall = 8.7, sivir_base_respawn = 1.37, sivir_base_run = 1.03,
            sivir_base_run_fast = 1.3, sivir_base_run_haste = 2.5, sivir_base_spell1 = 1.03, sivir_base_spell1_catch = 0.7,
            sivir_base_spell4 = 0.53, sivir_base_taunt = 4.53, sivir_idle1 = 1.5,
        },
        impact = { sivir_base_attack_01 = 15, sivir_base_attack_02 = 15 },   -- castFrame
    },
    attack = {
        anims = { "sivir_base_attack_01", "sivir_base_attack_02" }, crit = "sivir_base_attack_02",
        snd = { "sfx_Sivir_SivirBasicAttack", "sfx_Sivir_SivirBasicAttack2" },
        missile = { vfx = "Sivir_BasicAttack_mis", speed = 1750 },
        hit = "Sivir_BA_tar_01", critHit = "Sivir_BA_tar_crit_01",
    },
    greet = "vo_Sivir_Move2DStandard",
    killVo = "vo_Sivir_Kill3DGeneral",
    -- Fleet of Foot: attacks and abilities that damage a champion (Isaac: a boss or champion monster) give FlatMS
    -- move speed decaying over 1.5 s
    passive = {
        name = "Fleet of Foot",
        dv = { HasteDuration = 1.5 },
        calc = {
            FlatMS = function(T, v, c) return T.breakpoints(55, 0, { { 6, 0, 5 }, { 11, 0, 5 }, { 16, 0, 5 }, { 18, 0, 5 }, { 24, 0, 5 }, { 30, 0, 5 } }) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Boomerang Blade: out 1250 at 1450 (90 wide), then back to her at 1200 (100 wide); each pass hits an enemy once.
    -- Each non-champion hit takes FallOffRatio off later targets' damage (down to FallOffMinimum); that resets on the way back.
    Q = {
        name = "Boomerang Blade", spell = "SivirQ",
        kind = "line",
        cd = { 10, 10, 9.5, 9, 8.5, 8, 8 }, cost = { 55, 60, 65, 70, 75, 70 }, cast = 0.25, anim = "sivir_base_spell1", range = 1250, width = 90, speed = 1450,
        dv = { BaseDamage = { 35, 60, 85, 110, 135, 160, 185 }, ADRatio = 0.7, FallOffRatio = 0.15, FallOffMinimum = 0.4, QAttackSpeedCastReductionPercent = 0.5, QBaseCastTime = 0.25, QAttackSpeedCastReductionMax = 0.6, CritRatio = 0.4, APRatio = 0.6, ReturnSpeed = 1200, ReturnWidth = 100 },
        calc = {
            TotalDamage = function(T, v, c) return (v("BaseDamage") + v("ADRatio") * T.bonusAd() + v("APRatio") * T.ap()) * ((1 + (v("CritRatio") * T.crit()) * ((1 * (1 + T.critDamage()) + -1)))) end,
            PreCritDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() + 0.6 * T.ap() end,
            CritScaling = function(T, v, c) return v("CritRatio") * T.crit() end,
        },
        pct = { CritScaling = true },
        snd = { cast = "sfx_Sivir_SivirQ_OnCast", mis = "sfx_Sivir_SivirQMissile_OnMissileLaunch", hit = false },
        fire = function(T, ctx)
            local sp = ctx.sp
            local p = T.state().p
            if p.blade then T.vfxStop(p.blade.fx) end
            p.blade = { ctx = ctx, pos = ctx.player.Position, dir = ctx.dir, left = T.lu(sp.range), back = false, hits = {}, mult = 1,
                        fx = T.vfx("Sivir_Q_mis", { pos = ctx.player.Position, dir = ctx.dir, height = 70, track = 5 }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ricochet: 4 s of attack speed, and her attacks bounce (1000 speed) to the nearest enemy within 500 up to 8 times,
    -- each enemy at most twice, for BounceDamage (65% on non-champions; crits if the attack did). Resets her attack.
    W = {
        name = "Ricochet", spell = "SivirW",
        kind = "self",
        cd = 12, cost = 60,
        dv = { BounceADRatio = { 0.375, 0.4, 0.425, 0.45, 0.475, 0.5, 0.525 }, BounceAttacks = 3, BuffDuration = 4, MaxBounces = 8, RicochetAttackSpeed = { 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45 }, MinionDamageMod = 0.65, BounceRadius = 500, BounceSpeed = 1000 },
        calc = {
            BounceDamage = function(T, v, c) return v("BounceADRatio") * T.totalAd() end,
            FirstTargetDamage = function(T, v, c) return 1 * T.totalAd() end,
            TotalMaxDamage = function(T, v, c) return (1 * T.totalAd() + (v("MaxBounces")) * (v("BounceADRatio") * T.totalAd())) end,
        },
        snd = { cast = "sfx_Sivir_SivirW_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local secs = sp.dv.BuffDuration
            T.buff("W", { as = T.calc(sp, "RicochetAttackSpeed", r), seconds = secs,
                onEnd = function() T.play("sfx_Sivir_Jade_SivirW_OnBuffDeactivate", 0.6) end })
            T.vfx("Sivir_W_Buff", { model = true, track = secs })
            T.S.attackCooldown = 0
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Spell Shield: for 1.5 s the next hit on her is blocked; 0.25 s later she heals TotalHeal and Fleet of Foot fires
    E = {
        name = "Spell Shield", spell = "SivirE",
        kind = "self",
        cd = { 25, 24, 22.5, 21, 19.5, 18, 10 },
        dv = { HealRatio = { 0.55, 0.6, 0.65, 0.7, 0.75, 0.8, 0.85 }, SpellShieldDuration = 1.5, HealAPRatio = 0.5, HealDelay = 0.25 },
        calc = {
            TotalHeal = function(T, v, c) return v("HealRatio") * T.totalAd() + v("HealAPRatio") * T.ap() end,
        },
        snd = { cast = "sfx_Sivir_SivirE_OnBuffActivate", mis = false, hit = false },
        fire = function(T, ctx)
            local p = T.state().p
            local secs = ctx.sp.dv.SpellShieldDuration
            T.vfxStop(p.eFx)
            p.shield = { left = T.frames(secs), rank = ctx.rank }
            p.eFx = T.vfx("Sivir_E_shield", { model = true, track = secs })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- On The Hunt: MaxMS for UltDuration; meanwhile each attack takes 0.5 s off her basic abilities' cooldowns, and
    -- killing a champion she hurt refreshes it
    R = {
        name = "On The Hunt", spell = "SivirR",
        kind = "self",
        cd = { 10, 120, 100, 80, 90, 90, 10 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.25, anim = "sivir_base_attack_01",
        dv = { HuntAttackSpeed = { 0.04, 0.05, 0.06, 0.07, 0.08, 0.09, 0.1 }, MaxMS = { 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45 }, MinMS = { 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55 }, MaxMSDuration = { 1, 2, 3, 4, 5, 6, 7 }, UltDuration = { 6, 8, 10, 12, 14, 16, 18 }, AuraRange = 1000, BuffExtension = { 6, 8, 10, 12, 14, 16, 18 }, DamagedMarkerDuration = 3, AttackCooldownRefund = 0.5 },
        snd = { cast = "sfx_Sivir_SivirR_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local secs = T.calc(sp, "UltDuration", r)
            SIV.hunt(secs, T.calc(sp, "MaxMS", r))
            T.vfx("Sivir_R_Boost", { model = true })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { haste = 0, hurt = {} } end,
        dealing = function(T, e, dmg)
            if not e.isGrid and T.isChampion(e) then
                SIV.fleet()
                T.state().p.hurt[GetPtrHash(e)] = T.frame()
            end
            return dmg
        end,
        speedMult = function(T)
            local p = T.state().p
            if p.haste <= 0 then return 1 end
            return 1 + T.calc(D.passive, "FlatMS", 1) * p.haste / T.frames(D.passive.dv.HasteDuration) / D.base.ms
        end,
        ignoreHit = function(T)
            local p = T.state().p
            if not p.shield then return false end
            p.shield = nil
            T.vfxStop(p.eFx); p.eFx = nil
            T.vfx("Sivir_E_proc", { model = true })
            T.play("sfx_Sivir_SivirE_OnBuffDeactivate", 0.9)
            p.healIn = T.frames(D.E.dv.HealDelay)
            return true
        end,
        attackAnim = function(T, n)
            if T.hasBuff("W") then
                return n == 0 and "sivir_base_attack_01" or "sivir_base_attack_02", "sfx_Sivir_SivirWAttack"
            end
        end,
        autoMissile = function(T) if T.hasBuff("W") then return "Sivir_W_mis" end end,
        autoHitVfx = function(T, crit)
            if T.hasBuff("W") then return "Sivir_W_Tar" end
            if crit then return "Sivir_BA_tar_crit_01" end
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            if T.hasBuff("W") and not t.isGrid then SIV.bounce(player, t, crit) end
            if T.hasBuff("R") then
                local s, f = T.state().s, T.frames(D.R.dv.AttackCooldownRefund)
                for _, k in ipairs({ "Q", "W", "E" }) do s[k].cd = math.max(0, s[k].cd - f) end
            end
        end,
        onKill = function(T, player, npc)
            local p = T.state().p
            local h = GetPtrHash(npc)
            if T.hasBuff("R") and p.hurt[h] and T.frame() - p.hurt[h] <= T.frames(D.R.dv.DamagedMarkerDuration) then
                local r = T.rank("R")
                SIV.hunt(T.calc(D.R, "BuffExtension", r), T.calc(D.R, "MaxMS", r))
            end
            p.hurt[h] = nil
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.haste > 0 then
                p.haste = p.haste - 1
                if p.haste % 5 == 0 then T.recache() end
            end
            if p.shield then
                p.shield.left = p.shield.left - 1
                if p.shield.left <= 0 then
                    p.shield = nil; T.vfxStop(p.eFx); p.eFx = nil
                    T.play("sfx_Sivir_SivirE_OnBuffDeactivate", 0.6)
                end
            end
            if p.healIn then
                p.healIn = p.healIn - 1
                if p.healIn <= 0 then
                    p.healIn = nil
                    T.heal(player, T.calc(D.E, "TotalHeal", math.max(1, T.rank("E"))))
                    T.vfx("Sivir_E_SivirHeal", { model = true })
                    SIV.fleet()
                end
            end
            SIV.updateBlade(player)
        end,
        newRoom = function(T)
            local p = T.state().p
            p.blade, p.eFx, p.hurt = nil, nil, {}
        end,
    },
})
D = kit.def
