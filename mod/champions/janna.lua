-- Janna. Numbers from ../reference/league/janna (scripts/champ_info.py janna), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local JAN = {}
-- Tailwind's on-hit: 30% of her bonus move speed (League units) as magic damage
function JAN.tailwind() return D.passive.dv.MSBonusMagicDamage * D.base.ms * T.bonusMs() end
-- Eye of the Storm's refund: 20% of its cooldown when an ability slows or knocks up a champion, once per cast
function JAN.impaired(ctx, e)
    if ctx.refunded or e.isGrid or not T.isChampion(e) then return end
    ctx.refunded = true
    local st = T.state().s.E
    st.cd = math.floor(st.cd * (1 - D.E.dv.ECDRefundforCC))
end
-- Howling Gale's release: from where it was summoned, 1100 + 20% per second charged, over 1.25 s
function JAN.release()
    local p = T.state().p
    local g = p.gale
    if not g then return end
    p.gale = nil
    T.state().s.Q.recast = nil
    T.startCd("Q")
    T.vfxStop(g.fx)
    local sp, r, ctx = D.Q, g.ctx.rank, g.ctx
    local secs = math.min(sp.dv.MaxDuration, g.t / T.FPS)
    local range = sp.dv.BaseRange * (1 + sp.dv.ChargeDistancePercent / 100 * secs)
    local dmg = T.calc(sp, "MinimumDamage", r) + secs * T.calc(sp, "ExtraDamagePerSecondCharged", r)
    local up = sp.dv.BaseKnockup + secs * sp.dv.ChargeKnockup
    ctx.hits = {}
    T.play("sfx_Janna_HowlingGale_launch", 0.9)
    T.launch(ctx, { from = g.pos, dir = g.dir, range = range, speed = range / sp.dv.MissileTravelTime, width = sp.width,
        pierce = true, vfx = "Janna_Q_Mis", height = 40,
        spec = { dmg = function() return dmg end, dmgType = "magic", cc = { knockup = up }, vfx = { hit = "Janna_Q_Tar" },
                 onHit = function(T, c, e) JAN.impaired(c, e) end } })
end

local kit = T.define("janna", {
    base = { hp = 570, hpLvl = 90, regen = 5.5, regenLvl = 0.55, ad = 47, adLvl = 2.5, armor = 28, armorLvl = 4.5, mr = 30, mrLvl = 1.3, ms = 325, range = 550, as = 0.625, asLvl = 0.03, windupOffset = -0.1 },
    mana = { 360, 50, 2.3, 0.08 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "janna_idle1", run = "janna_run", death = "janna_death", runSpeed = 325,   -- TODO runSpeed: feet not found, base MS used
        len = {
            janna_attack1 = 1.03, janna_attack2 = 1.03, janna_channel = 1.03, janna_channel_windup = 1.03,
            janna_crit = 1.03, janna_dance = 18.7, janna_death = 2.03, janna_idle1 = 3.03,
            janna_idle2 = 2.03, janna_idle3 = 4.03, janna_joke = 8.23, janna_laugh = 4.87,
            janna_run = 2.03, janna_spell1 = 1.03, janna_spell2 = 1.03, janna_spell3 = 1.03,
            janna_spell4_loop = 0.7, janna_spell4_winddown = 0.7, janna_spell4_windup = 1.2, janna_taunt = 5.7,
        },
        impact = { janna_attack1 = 7, janna_attack2 = 9, janna_crit = 14 },   -- castFrame
    },
    attack = {
        anims = { "janna_attack1", "janna_attack2" }, crit = "janna_crit",
        snd = { "sfx_Janna_JannaBasicAttack", "sfx_Janna_JannaBasicAttack2" },
        missile = { vfx = "Janna_BA_Mis", speed = 1600 },
        hit = "Janna_BA_Tar", critHit = "Janna_BA_Tar",
    },
    greet = "vo_Janna_Move2DStandard",
    killVo = "vo_Janna_Laugh3DGeneral",
    -- Tailwind: allied champions' speed toward her has no one to apply to; her attacks and Zephyr add 30% of her bonus
    -- move speed as magic damage
    passive = {
        name = "Tailwind",
        dv = { MSPercentAlly = 0.06, MSBonusMagicDamage = 0.3 },
        calc = {
            MSToOnHitConversionRate = function(T, v, c) return v("MSBonusMagicDamage") end,
            BonusDamage = function(T, v, c) return JAN.tailwind() end,
        },
        pct = { MSToOnHitConversionRate = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Howling Gale: summons a whirlwind where she stands, aimed now; it charges up to 3 s (recast sends it early) and
    -- blows 1100 (+20% a second charged) over 1.25 s, 240 wide (the wiki's), damaging and knocking up for longer
    -- the more it grew. The cooldown starts when it's sent.
    Q = {
        name = "Howling Gale", spell = "HowlingGale",
        kind = "custom", cdAfter = true,
        cd = 14, cost = { 90, 95, 100, 105, 110, 110 }, anim = "janna_spell1", width = 120,
        dv = { MissileTravelTime = 1.25, MinionMod = 1, BaseRange = 1100, MinDamage = { 20, 55, 90, 125, 160, 195, 230 }, MinimumRatio = 0.5, BonusDamage = { 5, 10, 15, 20, 25, 30, 35 }, BonusRatio = 0.1, ChargeDistancePercent = 20, BaseKnockup = 0.5, ChargeKnockup = 0.25, MaxDuration = 3 },
        calc = {
            MinimumDamage = function(T, v, c) return v("MinDamage") + v("MinimumRatio") * T.ap() end,
            ExtraDamagePerSecondCharged = function(T, v, c) return v("BonusDamage") + v("BonusRatio") * T.ap() end,
            MaxDamage = function(T, v, c) return v("MinDamage") + v("MinimumRatio") * T.ap() + (v("MaxDuration")) * ((v("BonusDamage") + v("BonusRatio") * T.ap())) end,
            MaxKnockup = function(T, v, c) return v("BaseKnockup") + (v("MaxDuration")) * (v("ChargeKnockup")) end,
        },
        snd = { cast = "sfx_Janna_HowlingGale_charge", mis = false, hit = false },
        fire = function(T, ctx)
            local p = T.state().p
            p.gale = { ctx = ctx, pos = ctx.player.Position, dir = ctx.dir, t = 0,
                       fx = T.vfx("Janna_HowlingGale_cas", { pos = ctx.player.Position, dir = ctx.dir, track = ctx.sp.dv.MaxDuration + 0.2 }) }
            T.vfx("Janna_Q_Direction", { pos = ctx.player.Position, dir = ctx.dir, track = ctx.sp.dv.MaxDuration })
            T.state().s.Q.recast = { left = T.frames(ctx.sp.dv.MaxDuration) + 2 }
        end,
        recast = function(T, rc, player, aim) JAN.release(); return true end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Zephyr: passive move speed and ghosting; active sends an elemental (1600) at an enemy within 550 for damage
    -- (plus Tailwind) and a 2 s slow
    W = {
        name = "Zephyr", spell = "SowTheWind",
        kind = "target",
        cd = { 8, 8, 7.5, 7, 6.5, 6, 6 }, cost = { 50, 55, 60, 65, 70, 70 }, cast = 0.245, anim = "janna_spell2", range = 550, speed = 1600,
        vfx = { cast = "Janna_SowtheWind_cas" },
        dv = { MSPercent = { 0.05, 0.06, 0.07, 0.08, 0.09, 0.1, 0.11 }, BaseDamage = { 25, 55, 85, 115, 145, 175, 205 }, APRatio = 0.5, SlowDuration = 2, SlowPercent = { 16, 20, 24, 28, 32, 36, 40 }, MSAPRatio = 0.0002, SlowAPRatio = 0.06 },
        calc = {
            TotalMS = function(T, v, c) return v("MSPercent") + v("MSAPRatio") * T.ap() end,
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            TotalSlow = function(T, v, c) return (v("SlowPercent") + v("SlowAPRatio") * T.ap()) * (0.01) end,
        },
        pct = { TotalMS = true, TotalSlow = true },
        snd = { cast = "sfx_Janna_SowTheWindCastMarker_cast", mis = "sfx_Janna_SowTheWind_OnMissileLaunch", hit = false },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            ctx.hits = {}
            T.launch(ctx, { target = ctx.target, speed = sp.speed, vfx = "Janna_W_Mis", height = 80,
                onArrive = function(T, c, e)
                    if e.isGrid then return end
                    T.damage(c.player, e, T.calc(sp, "TotalDamage", r) + JAN.tailwind(), "magic")
                    T.slow(e, T.calc(sp, "TotalSlow", r), sp.dv.SlowDuration)
                    T.vfx("Janna_W_Tar", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Janna_SowTheWind_OnHit", 0.9)
                    JAN.impaired(c, e)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Eye of the Storm on herself: a 4 s shield and bonus AD while it holds
    E = {
        name = "Eye Of The Storm", spell = "EyeOfTheStorm",
        kind = "self",
        cd = { 16, 16, 15, 14, 13, 12, 12 }, cost = { 70, 75, 80, 85, 90, 90 }, anim = "janna_spell3",
        dv = { ECDRefundforCC = 0.2, EmpowerDuration = 5, DecayGracePeriod = 4, BaseShield = { 40, 80, 120, 160, 200, 240, 280 }, ShieldAPRatio = 0.55, BonusAD = { 5, 10, 15, 20, 25, 30, 35 }, ADAPRatio = 0.1, ShieldDuration = 4 },
        calc = {
            TotalShield = function(T, v, c) return v("BaseShield") + v("ShieldAPRatio") * T.ap() end,
            TotalAD = function(T, v, c) return v("BonusAD") + v("ADAPRatio") * T.ap() end,
        },
        snd = { cast = "sfx_Janna_EyeOfTheStorm_OnBuffActivate", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            local secs = sp.dv.ShieldDuration
            p.eShield = T.shield(T.calc(sp, "TotalShield", r), secs)
            T.buff("E", { ad = T.calc(sp, "TotalAD", r), seconds = secs })
            T.vfxStop(p.eFx)
            p.eFx = T.vfx("Janna_E_Buf", { model = true, track = secs })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Monsoon: knocks everything within 700 away (up to 875), then she channels 3 s healing every 0.25 s; moving or
    -- casting ends it
    R = {
        name = "Monsoon", spell = "ReapTheWhirlwind",
        kind = "self",
        cd = { 130, 130, 115, 100, 100, 100, 100 }, cost = { 100, 100, 100, 0, 0, 0 }, anim = "janna_spell4_windup",
        dv = { HealBasePerSecond = { 50, 100, 150, 200, 250, 300, 350 }, Duration = { 0, 3, 3, 3, 0, 0, 0 }, Range = 700, MaxKnockback = 875, KnockbackBaseRange = 875, KnockbackSpeed = 1200, KnockbackGravity = 10, KnockbackDuration = 0.5, TickSeconds = 0.25 },
        calc = {
            HealPerSecond = function(T, v, c) return v("HealBasePerSecond") + 0.5 * T.ap() end,
            TotalHeal = function(T, v, c) return (c("HealPerSecond")) * (v("Duration")) end,
        },
        snd = { cast = "sfx_Janna_ReapTheWhirlwind_OnBuffActivate", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            local rad = T.lu(sp.dv.Range)
            for _, e in ipairs(T.enemiesNear(player.Position, rad)) do
                if not e.isGrid then
                    local near = 1 - math.min(1, e.Position:Distance(player.Position) / rad)
                    T.knockback(e, player.Position, sp.dv.MaxKnockback * math.max(0.3, near))
                    JAN.impaired(ctx, e)
                end
            end
            local secs = T.calc(sp, "Duration", r)
            local start, n, every = player.Position, 0, T.frames(sp.dv.TickSeconds)
            local fx = { T.vfx("Janna_R_cas_Green", { model = true, track = secs }), T.vfx("Janna_Base_R_Staff_Glow", { model = true, track = secs }) }
            T.channel({ seconds = secs, anim = "janna_spell4_loop", key = "R",
                onTick = function(T, c)
                    if player.Position:Distance(start) > 6 then T.endChannel("moved"); return end
                    n = n + 1
                    if n % every == 0 then
                        T.heal(player, T.calc(sp, "HealPerSecond", r) * sp.dv.TickSeconds)
                        T.vfx("Janna_R_Heal_Tar", { model = true })
                    end
                end,
                onEnd = function() for _, f in ipairs(fx) do T.vfxStop(f) end end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = {} end,
        ghost = function(T) return T.rank("W") > 0 end,
        onCast = function(T, ctx)
            local ch = T.state().channel
            if ch and ch.key == "R" and ctx.key ~= "R" then T.endChannel("cast") end
        end,
        onAutoHit = function(T, player, t)
            local b = JAN.tailwind()
            if b > 0 and not t.isGrid then T.damage(player, t, b, "magic") end
        end,
        tick = function(T, player)
            local p = T.state().p
            -- Zephyr's passive speed
            local wr = T.rank("W")
            if wr > 0 and (not T.hasBuff("Wms") or T.frame() % 30 == 0) then
                T.buff("Wms", { ms = T.calc(D.W, "TotalMS", wr), seconds = 2 })
            end
            -- Howling Gale charging, then sent on its own
            if p.gale then
                p.gale.t = p.gale.t + 1
                if p.gale.t >= T.frames(D.Q.dv.MaxDuration) then JAN.release() end
            end
            -- Eye of the Storm's AD only while the shield holds
            if p.eShield and (p.eShield.amount <= 0 or p.eShield.left <= 0) then
                p.eShield = nil
                T.endBuff("E")
                T.vfxStop(p.eFx); p.eFx = nil
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            if p.gale then T.vfxStop(p.gale.fx); p.gale = nil; T.state().s.Q.recast = nil; T.startCd("Q") end
            p.eFx = nil
        end,
    },
})
D = kit.def
