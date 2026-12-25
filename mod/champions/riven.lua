-- Riven. Numbers from ../reference/league/riven (scripts/champ_info.py riven), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local RV = {}
RV.CHARGE_SECONDS = 6          -- wiki: a charge lasts 6 s
RV.Q_DASH, RV.Q_SPEED = 225, 900   -- wiki: 225 a cast; speed a guess (about a quarter second)
RV.Q_AHEAD = 100               -- wiki: casts 1 and 2 hit an area 100 ahead
RV.Q_RADIUS = { 150, 200 }     -- wiki infobox: 150 (casts 1-2) and 200 (cast 3); 250 and 300 in Blade of the Exile
RV.Q_RADIUS_ULT = { 250, 300 }
RV.Q_GAP, RV.Q_WINDOW = 0.3125, 4   -- wiki: 0.3125 s between casts, 4 s to recast
RV.Q_KNOCKUP = 0.75
RV.W_RADIUS, RV.W_RADIUS_ULT = 300, 360   -- wiki: 300, 360 in Blade of the Exile
RV.E_DASH, RV.E_SPEED = 250, 1450
RV.R_RANGE = 75                -- wiki: +75 attack range
RV.R_SLASH_DELAY = 0.5         -- wiki: Wind Slash after 0.5 s
RV.R_SPREAD, RV.R_SLASH_RANGE, RV.R_SLASH_SPEED, RV.R_SLASH_WIDTH = 9, 1100, 1600, 100

function RV.ult(T) return T.hasBuff("R") end

-- Runic Blade: each ability adds a charge (max 3, 6 s)
function RV.charge(T)
    local p = T.state().p
    p.charges = math.min(D.passive.dv.Charges, (p.charges or 0) + 1)
    p.chargeLeft = T.frames(RV.CHARGE_SECONDS)
    if not p.pFx then p.pFx = T.vfx("Riven_P_Buff_Wpn", { model = true, track = 1e6 }) end
end

-- one Broken Wings cast: a dash, then a strike ahead (casts 1-2) or a leap and slam that knocks up (cast 3)
function RV.wing(T, ctx, n)
    local sp, player, r = D.Q, ctx.player, ctx.rank
    local ult = RV.ult(T)
    local third = n == 3
    local radius = (ult and RV.Q_RADIUS_ULT or RV.Q_RADIUS)[third and 2 or 1]
    local suf = ult and "_Ult" or ""
    T.playAction(({ "riven_spell1a", "riven_spell1b", "riven_spell1c" })[n], 1, ctx.dir, false)
    T.vfx(("Riven_Q_0%d_Wpn_Trail"):format(n) .. suf, { model = true, dir = ctx.dir, track = 0.6 })
    T.play("sfx_Riven_RivenTriCleave_OnCast", 0.8)
    T.vo(("vo_Riven_Spell3DQ%dCast"):format(n), 0.4)
    local to = T.room():GetClampedPosition(player.Position + ctx.dir * T.lu(RV.Q_DASH), 20)
    ctx.hits = {}
    T.dash(ctx, to, RV.Q_SPEED, { onEnd = function(T, c, pos)
        local at = third and pos or pos + c.dir * T.lu(RV.Q_AHEAD)
        local det = n == 1 and "Riven_Q_detonate_01_Ult" or ("Riven_Q_0%d_Detonate_Ult"):format(n)
        T.vfx(ult and det or ("Riven_Q_0%d_Detonate"):format(n), { pos = at, dir = c.dir })
        T.play(third and "sfx_Riven_RivenTriCleave_hit_ground_lrg" or "sfx_Riven_RivenTriCleave_hit_ground_sml", 0.7)
        local any = false
        for _, e in ipairs(T.enemiesNear(at, T.lu(radius))) do
            if not e.isGrid then
                any = true
                T.hit(c, e, 1, { dmg = sp.dmg, vfx = { hit = ({ "Riven_Q_Tar_01", "Riven_Q_tar_02", "Riven_Q_tar_03" })[n] }, snd = { hit = false } })
                if third and T.validTarget(e) then T.knockUp(e, RV.Q_KNOCKUP) end
            end
        end
        if any then T.play(n == 2 and "sfx_Riven_RivenTriCleave_hit_b" or "sfx_Riven_RivenTriCleave_hit_a", 0.8) end
        T.resetAttack()
    end })
end

local kit = T.define("riven", {
    base = { hp = 630, hpLvl = 100, regen = 8.5, regenLvl = 0.5, ad = 64, adLvl = 3, armor = 33, armorLvl = 4.4, mr = 32, mrLvl = 2.05, ms = 340, range = 125, as = 0.625, asLvl = 0.035, windupOffset = -0.1333 },
    anims = {
        idle = "riven_idle1", run = "riven_run", death = "riven_death", runSpeed = 333.6,   -- the run clip's own speed (feet) x skin scale
        len = {
            riven_attack1 = 1.7, riven_attack1_ult = 1.7, riven_attack2 = 1.7, riven_attack2_ult = 1.7,
            riven_attack3 = 1.7, riven_channel = 1.03, riven_channel_windup = 1.03, riven_crit = 1.7,
            riven_dance = 13.67, riven_death = 4.03, riven_idle1 = 1.9, riven_idle1_ult = 1.03,
            riven_idle2 = 8.03, riven_idle3 = 7, riven_joke = 9.23, riven_laugh = 4.63,
            riven_run = 1.03, riven_run_ult = 1.03, riven_spell1a = 0.8, riven_spell1b = 0.7,
            riven_spell1c = 0.93, riven_spell2 = 0.7, riven_spell3 = 0.37, riven_spell4a = 0.7,
            riven_spell4b = 1.63, riven_taunt = 4.37,
        },
        impact = { riven_attack1 = 10, riven_attack2 = 10, riven_attack3 = 10, riven_crit = 10 },   -- castFrame
    },
    attack = {
        anims = { "riven_attack1", "riven_attack2", "riven_attack3" }, crit = "riven_crit",
        snd = { "sfx_Riven_RivenBasicAttack", "sfx_Riven_RivenBasicAttack2", "sfx_Riven_RivenBasicAttack3" },
        hit = "Riven_BA_Tar", critHit = "Riven_BA_Crit_tar",
    },
    greet = "vo_Riven_Move2DStandard",
    killVo = "vo_Riven_Laugh3DGeneral",
    -- Runic Blade: each ability cast adds a charge (max 3, 6 s); an attack spends one for TotalDamage more
    passive = {
        name = "Runic Blade",
        dv = { Charges = 3, TowerRatio = 0.5, MonsterBonusDamage = 50 },
        calc = {
            TotalDamage = function(T, v, c) return (T.byLevel(0.3, 0.45)) * T.totalAd() end,
        },
        ready = function(T) return (T.state().p.charges or 0) > 0 end,
        text = function(T) local n = T.state().p.charges or 0; return n > 0 and tostring(n) or "" end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Broken Wings: three casts within 4 s of each other (0.3125 s apart): a 225 dash toward the cursor striking
    -- 150 around a point 100 ahead; the third leaps and slams 200 around her, knocking up 0.75 s. Each resets the
    -- attack. The cooldown starts after the third or when the window runs out.
    Q = {
        name = "Broken Wings", spell = "RivenTriCleave",
        kind = "custom",
        cd = 13, cast = 0, range = RV.Q_DASH, cdAfter = true,
        dv = { BaseDamage = { 15, 45, 75, 105, 135, 165, 195 }, ADRatio = { 0.55, 0.6, 0.65, 0.7, 0.75, 0.8, 0.85 } },
        calc = {
            FirstSlashDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() end,
        },
        dmg = { calc = "FirstSlashDamage", type = "physical" },
        snd = { cast = false, mis = false, hit = false },
        fire = function(T, ctx)
            RV.wing(T, ctx, 1)
            T.state().s.Q.recast = { left = T.frames(RV.Q_WINDOW), text = "Q", n = 2, gap = T.frames(RV.Q_GAP),
                onExpire = function(T) T.startCd("Q") end }
        end,
        recast = function(T, rc, player, aim)
            if rc.gap > 0 or T.dashing() then return false end
            local ctx = { key = "Q", sp = D.Q, rank = T.rank("Q"), player = player, aim = aim, dir = T.dirTo(player.Position, aim) }
            RV.charge(T)
            RV.wing(T, ctx, rc.n)
            if rc.n >= 3 then
                T.state().s.Q.recast = nil
                T.startCd("Q")
            else
                rc.n, rc.left, rc.gap = rc.n + 1, T.frames(RV.Q_WINDOW), T.frames(RV.Q_GAP)
            end
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ki Burst: TotalDamage and a 0.75 s stun around her (300, 360 in Blade of the Exile)
    W = {
        name = "Ki Burst", spell = "RivenMartyr",
        kind = "self",
        cd = { 12, 11, 10, 9, 8, 7, 7 }, cast = 0.267, anim = "riven_spell2",
        dv = { StunDuration = 0.75, BaseDamage = { 30, 65, 95, 125, 155, 185, 215 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 1 * T.bonusAd() end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        snd = { cast = "sfx_Riven_RivenMartyr_OnCast", mis = false, hit = "sfx_Riven_RivenMartyr_stun" },
        vo = "vo_Riven_RivenMartyr_cast3D",
        fire = function(T, ctx)
            local player = ctx.player
            local ult = RV.ult(T)
            T.vfx(ult and "Riven_W_Ult_Cas" or "Riven_W_Cast", { model = true })
            if ult then T.vfx("Riven_W_Ult_Cas_Ground", { pos = player.Position }) end
            ctx.hits = {}
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(ult and RV.W_RADIUS_ULT or RV.W_RADIUS))) do
                if not e.isGrid then T.hit(ctx, e, 1, { dmg = ctx.sp.dmg, cc = { stun = ctx.sp.dv.StunDuration }, snd = ctx.sp.snd }) end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Valor: dashes 250 toward the cursor (1450) and shields TotalShield for 1.5 s
    E = {
        name = "Valor", spell = "RivenFeint",
        kind = "custom",
        cd = { 10, 10, 9, 8, 7, 6, 6 }, cast = 0, anim = "riven_spell3", range = RV.E_DASH,
        dv = { ShieldAmount = { 45, 70, 95, 120, 145, 170, 195 }, ShieldDuration = 1.5 },
        calc = {
            TotalShield = function(T, v, c) return v("ShieldAmount") + 1.1 * T.bonusAd() end,
        },
        snd = { cast = "sfx_Riven_RivenFeint_OnCast", mis = false, hit = false },
        vo = "vo_Riven_RivenFeint_cast3D",
        fire = function(T, ctx)
            local player, sp = ctx.player, ctx.sp
            local to = T.room():GetClampedPosition(player.Position + ctx.dir * T.lu(RV.E_DASH), 20)
            local fx = T.vfx("Riven_E_Mis", { model = true, dir = ctx.dir, track = 0.5 })
            T.dash(ctx, to, RV.E_SPEED, { onEnd = function() T.vfxStop(fx) end })
            T.shield(T.calc(sp, "TotalShield", ctx.rank), sp.dv.ShieldDuration)
            T.vfx("Riven_E_Shield", { model = true, track = sp.dv.ShieldDuration })
            T.play("sfx_Riven_RivenFeint_OnBuffActivate", 0.7)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Blade of the Exile: 15 s of BonusAD (20% of her AD at cast), +75 attack range and bigger Broken Wings / Ki
    -- Burst. Recast after 0.5 s: Wind Slash, three 1100 slashes across 18 degrees (each enemy hit once) for
    -- MinDamage, rising with missing health to MaxDamage at 75% missing; it ends the buff.
    R = {
        name = "Blade of the Exile", spell = "RivenFengShuiEngine",
        kind = "self",
        cd = { 10, 120, 90, 60, 60, 10, 10 }, cast = 0.25, anim = "riven_spell4a", cdAfter = true,
        vfx = { cast = "Riven_R_Cas" },
        dv = { MinBase = { 50, 100, 150, 200, 250, 300, 350 }, MaxBase = { 150, 300, 450, 600, 750, 900, 1050 }, Duration = 15, PercentBonusAD = 0.2, TooltipAttackRange = 75 },
        calc = {
            MinDamage = function(T, v, c) return v("MinBase") + 0.55 * T.bonusAd() end,
            MaxDamage = function(T, v, c) return v("MaxBase") + 1.65 * T.bonusAd() end,
            BonusAD = function(T, v, c) return v("PercentBonusAD") * T.totalAd() end,
        },
        snd = { cast = "sfx_Riven_RivenFengShuiEngine_OnCast", mis = false, hit = false },
        vo = "vo_Riven_RivenFengShuiEngine_cast3D",
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local p = T.state().p
            local ad = T.calc(sp, "BonusAD", r)
            for _, f in ipairs(p.rFx or {}) do T.vfxStop(f) end
            p.rFx = { T.vfx("Riven_R_Buff", { model = true, track = sp.dv.Duration }), T.vfx("Riven_R_Sword", { model = true, track = sp.dv.Duration }) }
            T.play("sfx_Riven_RivenFengShuiEngine_OnBuffActivate", 0.8)
            T.buff("R", { ad = ad, seconds = sp.dv.Duration, onEnd = function(T)
                local q = T.state().p
                for _, f in ipairs(q.rFx or {}) do T.vfxStop(f) end
                q.rFx = nil
                T.state().s.R.recast = nil
                T.startCd("R")
                T.play("sfx_Riven_RivenFengShuiEngine_OnBuffDeactivate", 0.7)
            end })
            T.state().s.R.recast = { left = T.frames(sp.dv.Duration), text = "R", at = T.frame(), rank = r }
        end,
        recast = function(T, rc, player, aim)
            if T.frame() - rc.at < T.frames(RV.R_SLASH_DELAY) then return false end
            T.state().s.R.recast = nil
            local sp = D.R
            local dir = T.dirTo(player.Position, aim)
            local ctx = { key = "R", sp = sp, rank = rc.rank, player = player, aim = aim, dir = dir, hits = {} }
            RV.charge(T)
            T.playAction("riven_spell4b", 1, dir, false)
            T.play("sfx_Riven_RivenIzunaBlade_OnCast", 0.9)
            T.vo("vo_Riven_RivenIzunaBlade_cast3D", 0.6)
            local spec = {
                dmg = function(T, rank, c, e)
                    local hp, mx = T.leagueHp(e)
                    local missing = mx > 0 and math.max(0, 1 - hp / mx) or 0
                    local f = math.min(1, missing / 0.75)
                    local lo, hi = T.calc(sp, "MinDamage", rank), T.calc(sp, "MaxDamage", rank)
                    return lo + (hi - lo) * f
                end,
                dmgType = "physical", snd = { hit = false },
                onHit = function(T, c, e)
                    local champ = T.isChampion(e)
                    T.vfx(champ and "Riven_R_Tar" or "Riven_R_Tar_Minion", { follow = e, height = T.midHeight(e) })
                    T.play(champ and "sfx_Riven_RivenLightsaberMissile_hit_champ" or "sfx_Riven_RivenLightsaberMissile_hit_reg", 0.8)
                end,
            }
            T.endBuff("R")
            T.windup({ key = "R", seconds = 0.25, fn = function(T)   -- RivenIzunaBlade's mCastTime
                T.play("sfx_Riven_RivenLightsaberMissile_missilelaunch", 0.8)
                for i, a in ipairs({ -RV.R_SPREAD, 0, RV.R_SPREAD }) do
                    T.launch(ctx, { dir = dir:Rotated(a), range = RV.R_SLASH_RANGE, speed = RV.R_SLASH_SPEED, width = RV.R_SLASH_WIDTH,
                        pierce = true, vfx = ({ "Riven_R_Mis_Left", "Riven_R_Mis_Middle", "Riven_R_Mis_Right" })[i], height = 60, spec = spec })
                end
            end })
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { charges = 0, chargeLeft = 0 } end,
        onCast = function(T, ctx) RV.charge(T) end,
        range = function(T, player, r) if RV.ult(T) then return r + RV.R_RANGE end end,
        attackAnim = function(T, n, player, t)
            if RV.ult(T) then
                return n % 2 == 0 and "riven_attack1_ult" or "riven_attack2_ult", n % 2 == 0 and "sfx_Riven_RivenBasicAttack" or "sfx_Riven_RivenBasicAttack2"
            end
        end,
        locomotion = function(T, moving)
            if RV.ult(T) then return moving and "riven_run_ult" or "riven_idle1_ult", D.anims.runSpeed end
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            if (p.charges or 0) <= 0 or t.isGrid then return end
            p.charges = p.charges - 1
            p.chargeLeft = T.frames(RV.CHARGE_SECONDS)
            T.damage(player, t, T.calc(D.passive, "TotalDamage", 1), "physical")
            T.vfx("Riven_P_Buff", { follow = t, height = T.midHeight(t) })
        end,
        tick = function(T, player)
            local p = T.state().p
            local rc = T.state().s.Q.recast
            if rc and rc.gap > 0 then rc.gap = rc.gap - 1 end
            if (p.charges or 0) > 0 then
                p.chargeLeft = p.chargeLeft - 1
                if p.chargeLeft <= 0 then p.charges = 0 end
            end
            if p.charges <= 0 and p.pFx then T.vfxStop(p.pFx); p.pFx = nil end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.pFx = nil
            if p.charges > 0 then p.pFx = T.vfx("Riven_P_Buff_Wpn", { model = true, track = 1e6 }) end
        end,
    },
}) D = kit.def
