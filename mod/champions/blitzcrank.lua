-- Blitzcrank. Numbers from ../reference/league/blitzcrank (scripts/champ_info.py blitzcrank), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...
-- TODO calculation parts not translated: AbilityResourceByCoefficientCalculationPart

local D

local BC = {}
function BC.fieldReady() return T.rank("R") > 0 and T.state().s.R.cd == 0 end
-- Overdrive's move speed: MoveSpeedMod falling linearly to MoveSpeedModMin by MoveSpeedModMinTime, held there to the end
function BC.overdriveMs()
    local w = T.state().p.w
    if not w then return 0 end
    local dv = D.W.dv
    local hi, lo = T.calc(D.W, "MoveSpeedMod", w.rank), dv.MoveSpeedModMin
    local f = math.min(1, w.t / T.frames(dv.MoveSpeedModMinTime))
    return hi + (lo - hi) * f
end

local kit = T.define("blitzcrank", {
    base = { hp = 600, hpLvl = 109, regen = 7.5, regenLvl = 0.75, ad = 62, adLvl = 3.5, armor = 37, armorLvl = 4.7, mr = 32, mrLvl = 2.05, ms = 325, range = 125, as = 0.625, asLvl = 0.0113, windupOffset = -0.03 },
    mana = { 267, 40, 1.7, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "blitzcrank_idle1", run = "blitzcrank_run", death = "blitzcrank_death", runSpeed = 325,   -- TODO runSpeed: feet not found, base MS used
        len = {
            blitzcrank_attack1 = 0.93, blitzcrank_attack2 = 0.93, blitzcrank_attack3 = 0.93, blitzcrank_channel = 1.03,
            blitzcrank_channel_windup = 1.03, blitzcrank_dance = 3.77, blitzcrank_death = 1.7, blitzcrank_idle1 = 1.03,
            blitzcrank_idle2 = 1.03, blitzcrank_idle3 = 2.03, blitzcrank_laugh = 2.53, blitzcrank_run = 1.03,
            blitzcrank_spell1 = 0.93, blitzcrank_spell2 = 1.03, blitzcrank_taunt = 2.3,
        },
        impact = { blitzcrank_attack1 = 12.96, blitzcrank_attack2 = 12.96, blitzcrank_attack3 = 12.825 },   -- castFrame
    },
    attack = {
        anims = { "blitzcrank_attack1", "blitzcrank_attack2" }, crit = "blitzcrank_attack3",
        snd = { "sfx_Blitzcrank_BlitzcrankBasicAttack", "sfx_Blitzcrank_BlitzcrankBasicAttack2" },
        hit = "Blitzcrank_BA_tar", critHit = "Blitzcrank_BA_tar",
    },
    greet = "vo_Blitzcrank_Move2DStandard",
    killVo = "vo_Blitzcrank_Laugh3DGeneral",
    -- Mana Barrier: when a hit would take him under 30% health, a shield of 35% of his max mana for 10 s; 90 s cooldown
    passive = {
        name = "Mana Barrier",
        dv = { HealthThreshold = 0.3, ManaPercent = 0.35, ShieldDuration = 10, Cooldown = 90, ManaRatio = 1 },
        calc = {
            ShieldAmount = function(T, v, c) return v("ManaPercent") * T.maxMana() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Rocket Grab: a hand (1080, 70 wide, 1800 speed) that stops on the first enemy: magic damage, a 0.65 s stun, and
    -- (unless it died) a pull to 75 in front of him. The pull's speed isn't in the data: the hand's 1800 here.
    -- Isaac's bosses are too big to haul.
    Q = {
        name = "Rocket Grab", spell = "RocketGrab",
        kind = "line",
        cd = { 21, 20, 19, 18, 17, 16, 16 }, cost = 100, cast = 0.25, anim = "blitzcrank_spell1", range = 1080, width = 70, speed = 1800,
        vfx = { cast = "Blitzcrank_Q_cas" },
        dv = { BaseDamage = { 60, 110, 160, 210, 260, 310, 360 }, LolipopLength = 70, APRatio = 1.2, Effect1Amount = { 40, 90, 140, 190, 240, 290, 340 }, Stun = 0.65, PullTo = 75 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { mis = "sfx_Blitzcrank_RocketGrabMissile_OnMissileLaunch", hit = false },
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, vfx = "Blitzcrank_Q_mis", height = 60, onArrive = function(T, c, e)
                if e.isGrid then return end
                T.hit(c, e, 1, { dmg = sp.dmg, snd = { hit = "sfx_Blitzcrank_RocketGrabMissile_OnHit" } })
                T.vfx("Blitzcrank_Q_mis_01", { follow = e, height = T.midHeight(e) })
                if e:IsDead() or e.HitPoints <= 0 then return end
                T.stun(e, sp.dv.Stun)
                if not e:IsBoss() then T.state().p.pull = { e = e, speed = T.perFrame(sp.speed), left = T.frames(1) } end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Overdrive: AttackSpeedMod attack speed and decaying move speed (BC.overdriveMs) for 5 s, then 30% slower for 1.5 s
    W = {
        name = "Overdrive", spell = "Overdrive",
        kind = "self",
        cd = 15, cost = 75, cast = 0.4043,   -- his Spell3 clip (blitzcrank_i_spell3) isn't in the files
        dv = { MoveSpeedMod = { 0.55, 0.6, 0.65, 0.7, 0.75, 0.8, 0.85 }, AttackSpeedMod = { 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8 }, Duration = 5, MoveSpeedModReduction = 0.3, SlowDuration = 1.5, MoveSpeedModMin = 0.1, MoveSpeedModMinTime = 2.5, PercentHealthDamage = 0.01 },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            T.play("sfx_Blitzcrank_Overdrive_OnBuffActivate", 0.8)
            T.endBuff("W")
            local fx = { T.vfx("Blitzcrank_W_Overdrive_01", { model = true, track = sp.dv.Duration }),
                         T.vfx("Blitzcrank_W_Overdrive_Tires_01", { model = true, track = sp.dv.Duration }),
                         T.vfx("Blitzcrank_W_buf", { model = true, track = sp.dv.Duration }) }
            p.w = { t = 0, rank = ctx.rank }
            T.buff("W", { as = T.calc(sp, "AttackSpeedMod", ctx.rank), seconds = sp.dv.Duration, onEnd = function()
                for _, f in ipairs(fx) do T.vfxStop(f) end
                T.play("sfx_Blitzcrank_Overdrive_OnBuffDeactivate", 0.7)
                local pp = T.state().p
                pp.w = nil
                pp.wSlow = T.frames(sp.dv.SlowDuration)
                T.recache()
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Power Fist: an attack reset; his next attack within 5 s deals TotalDamage in all (200% AD + 25% AP) and knocks
    -- the target up for 1 s
    E = {
        name = "Power Fist", spell = "PowerFist",
        kind = "self",
        cd = { 7, 7, 6.5, 6, 5.5, 5, 5 }, cost = 25,
        dv = { CCDuration = 1, Window = 5 },
        calc = {
            TotalDamage = function(T, v, c) return 2 * T.totalAd() + 0.25 * T.ap() end,
        },
        snd = { cast = "sfx_Blitzcrank_PowerFist_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local p = T.state().p
            T.play("sfx_Blitzcrank_PowerFist_OnBuffActivate", 0.8)
            T.vfxStop(p.eFx)
            p.eLeft = T.frames(ctx.sp.dv.Window)
            p.eFx = T.vfx("Blitzcrank_E_buf", { model = true, track = ctx.sp.dv.Window })
            T.S.attackCooldown = 0
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Static Field. Passive (while it's off cooldown): each attack marks the target; a second later the mark zaps for
    -- PassiveDamage (+2% max mana) magic. Active: ActiveDamage magic within 600 and a 0.5 s Silence (shots miss).
    R = {
        name = "Static Field", spell = "StaticField",
        kind = "self",
        cd = { 0, 60, 40, 20, 0, 0, 0 }, cost = { 100, 100, 100, 150, 150, 0 }, cast = 0.25, anim = "blitzcrank_spell2", radius = 600,
        vfx = { cast = "Blitzcrank_R_cas" },
        dv = { PassiveBaseDamage = { 0, 50, 100, 150, 200, 250, 300 }, ZapCountdown = 1, ActiveRange = 600, ActiveBaseDamage = { 150, 275, 400, 525, 650, 775, 900 }, SilenceDuration = 0.5, PassiveAPRatio = { 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8 }, ActiveAPRatio = 1, PassiveManaRatio = 0.05 },
        calc = {
            ActiveDamage = function(T, v, c) return v("ActiveBaseDamage") + v("ActiveAPRatio") * T.ap() end,
            PassiveDamage = function(T, v, c) return v("PassiveBaseDamage") + v("PassiveAPRatio") * T.ap() + 0.02 * T.maxMana() end,
        },
        dmg = { calc = "ActiveDamage", type = "magic" },
        snd = { mis = false, hit = "sfx_Blitzcrank_StaticField_hit" },
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            for _, e in ipairs(T.enemiesNear(ctx.player.Position, T.lu(sp.dv.ActiveRange))) do
                if not e.isGrid then
                    T.hit(ctx, e, 1, { dmg = sp.dmg, vfx = { hit = "Blitzcrank_R_tar" }, snd = sp.snd })
                    p.silenced[GetPtrHash(e)] = { e = e, left = T.frames(sp.dv.SilenceDuration) }
                end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { eLeft = 0, barrierCd = 0, wSlow = 0, zaps = {}, silenced = {} } end,
        mitigate = function(T, player, dmg)
            local p = T.state().p
            if p.barrierCd <= 0 and T.H.hp - dmg < D.passive.dv.HealthThreshold * T.maxHp(player) then
                p.barrierCd = T.frames(D.passive.dv.Cooldown)
                local secs = D.passive.dv.ShieldDuration
                T.shield(T.calc(D.passive, "ShieldAmount", 1), secs)
                T.vfx("Blitzcrank_P_cas_shield", { model = true })
                T.vfx("Blitzcrank_P_Shield_01", { model = true, track = secs })
                T.play("sfx_Blitzcrank_ManaBarrier_OnBuffActivate", 0.9)
            end
            return dmg
        end,
        speedMult = function(T)
            local p = T.state().p
            if p.w then return 1 + BC.overdriveMs() end
            if p.wSlow > 0 then return 1 - D.W.dv.MoveSpeedModReduction end
            return 1
        end,
        attackAnim = function(T, n, player, t)
            if T.state().p.eLeft > 0 then return "blitzcrank_attack3", "sfx_Blitzcrank_PowerFist" end   -- Spell3 isn't in the files: his crit swing
        end,
        onAutoHit = function(T, player, t, dealt)
            local p = T.state().p
            if t.isGrid then return end
            if p.eLeft > 0 then
                p.eLeft = 0
                T.vfxStop(p.eFx); p.eFx = nil
                T.damage(player, t, math.max(0, T.calc(D.E, "TotalDamage", T.rank("E")) - T.totalAd()), "physical")
                T.knockUp(t, D.E.dv.CCDuration)
                T.vfx("Blitzcrank_E_tar_1", { follow = t, height = T.midHeight(t) })
                T.vfx("Blitzcrank_E_tar_blood", { follow = t, height = T.midHeight(t) })
                T.play("sfx_Blitzcrank_PowerFist_hit", 0.9)
            end
            if BC.fieldReady() then
                p.zaps[#p.zaps + 1] = { e = t, left = T.frames(D.R.dv.ZapCountdown) }
                T.vfx("Blitzcrank_R_ZapTargetIndicator", { follow = t, height = T.midHeight(t), track = D.R.dv.ZapCountdown })
            end
        end,
        -- a Silenced monster's shots miss
        ignoreHit = function(T, player, amount, flags, source)
            local src = source and source.Entity
            local sp = src and src.SpawnerEntity
            return sp ~= nil and T.state().p.silenced[GetPtrHash(sp)] ~= nil
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.barrierCd > 0 then p.barrierCd = p.barrierCd - 1 end
            if p.eLeft > 0 then
                p.eLeft = p.eLeft - 1
                if p.eLeft <= 0 then T.vfxStop(p.eFx); p.eFx = nil end
            end
            if p.w then
                p.w.t = p.w.t + 1
                if p.w.t % 5 == 0 then T.recache() end
            end
            if p.wSlow > 0 then
                p.wSlow = p.wSlow - 1
                if p.wSlow <= 0 then T.recache() end
            end
            if p.pull then
                local pl = p.pull
                local e = pl.e
                pl.left = pl.left - 1
                local to = player.Position + (e.Position - player.Position):Resized(T.lu(D.Q.dv.PullTo) + player.Size + e.Size)
                local d = to - e.Position
                if not T.validTarget(e) or pl.left <= 0 or d:Length() <= pl.speed then
                    if T.validTarget(e) and pl.left > 0 then e.Position = to end
                    p.pull = nil
                else
                    e.Position = e.Position + d:Resized(pl.speed)
                    e.Velocity = Vector(0, 0)
                end
            end
            for i = #p.zaps, 1, -1 do
                local z = p.zaps[i]
                z.left = z.left - 1
                if z.left <= 0 then
                    table.remove(p.zaps, i)
                    if T.validTarget(z.e) then
                        T.damage(player, z.e, T.calc(D.R, "PassiveDamage", math.max(1, T.rank("R"))), "magic")
                        T.vfx("Blitzcrank_R_tar_passive", { follow = z.e, height = T.midHeight(z.e) })
                        T.play("sfx_Blitzcrank_StaticField_hit", 0.5)
                    end
                end
            end
            for h, s in pairs(p.silenced) do
                s.left = s.left - 1
                if s.left <= 0 or not T.validTarget(s.e) then p.silenced[h] = nil end
            end
            -- his chest glows while the field is ready
            local ready = BC.fieldReady()
            if ready and not p.rFx then p.rFx = T.vfx("Blitzcrank_R_idle_ChestGlow", { model = true, track = 9999 })
            elseif not ready and p.rFx then T.vfxStop(p.rFx); p.rFx = nil end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.zaps, p.silenced, p.pull, p.rFx, p.eFx = {}, {}, nil, nil, nil
        end,
    },
}) D = kit.def
