-- Gragas. Numbers from ../reference/league/gragas (scripts/champ_info.py gragas), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local GG = {}
-- Barrel Roll's cask goes off: MinDamage magic and SlowPercent, both up to BarrelCookMaxAmp% after BarrelCookMaxTime s
function GG.boom(player)
    local p = T.state().p
    local c = p.cask
    if not c or c.flight > 0 then return end
    p.cask = nil
    T.state().s.Q.recast = nil
    local sp = D.Q
    T.vfxStop(c.fx)
    local f = 1 + (sp.dv.BarrelCookMaxAmp / 100 - 1) * math.min(1, c.age / T.frames(sp.dv.BarrelCookMaxTime))
    T.vfx("Gragas_Q_End", { pos = c.pos })
    T.vfx("Gragas_Q_End_Liquid", { pos = c.pos })
    T.play("sfx_Gragas_GragasQMissile_boom", 1)
    for _, e in ipairs(T.enemiesNear(c.pos, T.lu(sp.radius))) do
        T.damage(player, e, T.calc(sp, "MinDamage", c.rank) * f, "magic")
        T.slow(e, T.val(sp.dv.SlowPercent, c.rank) / 100 * f, sp.dv.SlowDuration)
    end
    T.startCd("Q")
end

local kit = T.define("gragas", {
    base = { hp = 640, hpLvl = 115, regen = 5.5, regenLvl = 0.5, ad = 64, adLvl = 3.5, armor = 38, armorLvl = 5, mr = 32, mrLvl = 2.05, ms = 330, range = 125, as = 0.675, asLvl = 0.0205, windupOffset = -0.05 },
    mana = { 400, 47, 1.2, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "gragas_idle1", run = "gragas_run", death = "gragas_death", runSpeed = 261.4,   -- the run clip's own speed (feet) x skin scale
        len = {
            gragas_attack1 = 1.1, gragas_attack2 = 1.03, gragas_attack_passive = 1.7, gragas_buffbones_additive = 0.03,
            gragas_channel = 1.03, gragas_channel_windup = 1.03, gragas_crit = 1.1, gragas_dance = 3.6,
            gragas_death = 3.03, gragas_idle1 = 2.03, gragas_idle2 = 2.7, gragas_idle3 = 2.17,
            gragas_laugh = 2.23, gragas_run = 0.97, gragas_spell1 = 1.03, gragas_spell2_loop = 0.4,
            gragas_spell2_winddown = 0.77, gragas_spell2_windup = 0.77, gragas_spell3 = 0.9, gragas_spell4 = 1.53,
            gragas_taunt = 3.8,
        },
        impact = { gragas_attack1 = 13.54, gragas_attack2 = 13.54, gragas_crit = 21.7, gragas_attack_passive = 13.54 },   -- castFrame
    },
    attack = {
        anims = { "gragas_attack1", "gragas_attack2" }, crit = "gragas_crit",
        snd = { "sfx_Gragas_GragasBasicAttack", "sfx_Gragas_GragasBasicAttack2" },
        hit = "{f54a5b38}", critHit = "{1147d6ed}",
    },
    greet = "vo_Gragas_Move2DStandard",
    killVo = "vo_Gragas_Laugh3DGeneral",
    passive = {
        name = "Happy Hour",
        dv = { HealRatio = 0.055 },
        calc = {
            HealAmount = function(T, v, c) return v("HealRatio") * T.maxHp() end,
            HealCooldown = function(T, v, c) return T.breakpoints(12, 0, { { 7, 0, -2 }, { 13, 0, -2 }, { 19, 0, -2 } }) end,
        },
        ready = function(T) return T.state().p.pCd <= 0 end,
        cd = function(T) return T.state().p.pCd end,
        cdTotal = function(T) return T.frames(T.calc(D.passive, "HealCooldown", 1)) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Barrel Roll: rolls a cask (1000/s) to a spot within 850; it ferments there up to BarrelMaxDuration s and goes off
    -- on the recast or at the end (GG.boom, 250 around it). The cooldown starts when it goes off.
    Q = {
        name = "Barrel Roll", spell = "GragasQ",
        kind = "circle", cdAfter = true,
        cd = { 11, 10, 9, 8, 7, 6, 6 }, cost = 80, cast = 0.25, anim = "gragas_spell1", range = 850, radius = 250, speed = 1000,
        snd = { cast = "sfx_Gragas_GragasQ_OnCast", mis = false, hit = false },
        vo = "vo_Gragas_GragasQ_cast3D",
        dv = { BaseDamage = { 40, 80, 120, 160, 200, 240, 280 }, SlowPercent = { 35, 40, 45, 50, 55, 60, 65 }, SlowDuration = 2, BarrelMaxDuration = 4, BarrelCookMaxTime = 2, BarrelCookMaxAmp = 150 },
        calc = {
            MinDamage = function(T, v, c) return v("BaseDamage") + 0.8 * T.ap() end,
            MaxDamage = function(T, v, c) return (c("MinDamage")) * (1.5) end,
        },
        fire = function(T, ctx)
            local sp, player, p, at = ctx.sp, ctx.player, T.state().p, ctx.point
            local d = at - player.Position
            local len = d:Length()
            local m = T.launch({ key = "Q", sp = sp, rank = ctx.rank, player = player, from = player.Position, dir = len > 1 and d * (1 / len) or ctx.dir },
                { range = math.max(1, len / T.lu(1)), speed = sp.speed, width = 1, vfx = "Gragas_Q_Mis", height = 30, pierce = true, spec = {} })
            p.cask = { pos = at, flight = math.max(1, math.ceil(len / (T.lu(sp.speed) / 30))), age = 0, rank = ctx.rank }
            m.onEnd = function() end
        end,
        recast = function(T, rc, player) GG.boom(player); return true end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Drunken Rage: drinks for 0.75 s (he can walk, not attack or cast), takes DamageReduction less damage for
    -- DefenseDuration s; his next attack within AttackDuration s (+AttackRangeBuff range) adds TotalDamage plus
    -- MaxHPPercentDamage% max health magic (capped at MonsterDamageCap off champions) to it and everyone within 250
    W = {
        name = "Drunken Rage", spell = "GragasW",
        kind = "self",
        cd = 5, cost = 30, cast = 0, anim = "gragas_spell2_windup",
        snd = { cast = "sfx_Gragas_GragasW_OnCast", mis = false, hit = false },
        vo = "vo_Gragas_GragasW_OnCast",
        dv = { AttackRangeBuff = 50, MaxHPPercentDamage = 7, BaseDamageReduction = { 6, 10, 14, 18, 22, 26, 30 }, DamageReductionAP = 0.04, BaseDamage = { -10, 20, 50, 80, 110, 140, 170 }, BaseDamageAP = 0.7, MonsterDamageCap = 300, DefenseDuration = 2.5, AttackDuration = 5, Drink = 0.75, Splash = 250 },
        calc = {
            DamageReduction = function(T, v, c) return (v("BaseDamageReduction") + v("DamageReductionAP") * T.ap()) * (0.01) end,
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("BaseDamageAP") * T.ap() end,
        },
        pct = { DamageReduction = true },
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            p.drink = T.frames(sp.dv.Drink)
            p.dr = { left = T.frames(sp.dv.DefenseDuration), amount = T.calc(sp, "DamageReduction", ctx.rank) }
            T.vfx("Gragas_W_Cas", { model = true })
            T.vfx("Gragas_W_Buf_Bubbles", { model = true, track = sp.dv.DefenseDuration })
            T.play("sfx_Gragas_GragasWSelf_OnBuffActivate", 0.7)
            p.wNext = nil
            p.wRank = ctx.rank
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Body Slam: charges (910/s) up to 600 toward the cursor and stops on the first enemy: everyone within HitboxArea
    -- takes TotalDamage magic and a StunDuration knock-up, and the cooldown drops by CooldownRefund
    E = {
        name = "Body Slam", spell = "GragasE",
        kind = "custom",
        cd = { 14, 14, 13.5, 13, 12.5, 12, 12 }, cost = 50, cast = 0, anim = "gragas_spell3", range = 600,
        vfx = { cast = "Gragas_E_Cas" },
        snd = { cast = "sfx_Gragas_GragasE_OnCast", mis = false, hit = false },
        vo = "vo_Gragas_GragasE_cast3D",
        dv = { BaseDamage = { 35, 80, 125, 170, 215, 260, 305 }, APRatio = 0.6, CooldownRefund = 0.4, StunDuration = 1, DashSpeed = 910, HitboxArea = 180, Distance = 600 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local sp, player, r, p = ctx.sp, ctx.player, ctx.rank, T.state().p
            local to = T.room():GetClampedPosition(player.Position + ctx.dir * T.lu(sp.dv.Distance), 10)
            p.slamHit = nil
            T.dash(ctx, to, sp.dv.DashSpeed, { hitPath = true, width = 120, spec = { onHit = function(T, c, e)
                if p.slamHit then return end
                p.slamHit = e
                local ds = T.state().dash
                if ds then ds.left = 0 end
            end }, onEnd = function(T, c, pos)
                if not p.slamHit then return end
                p.slamHit = nil
                T.vfx("Gragas_E_Tar_Ground", { pos = pos })
                T.play("sfx_Gragas_GragasE_hit", 1)
                for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.dv.HitboxArea) + player.Size)) do
                    T.damage(player, e, T.calc(sp, "TotalDamage", r), "magic")
                    T.knockUp(e, sp.dv.StunDuration)
                    T.vfx("Gragas_E_Tar_Chest", { follow = e, height = T.midHeight(e) })
                end
                local st = T.state().s.E
                st.cd = math.floor(st.cd * (1 - sp.dv.CooldownRefund))
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Explosive Cask: a cask lobbed within 1050 lands in 0.5 s: DamageDone magic within 350 and everyone in it is
    -- knocked KnockbackDistance away from the middle
    R = {
        name = "Explosive Cask", spell = "GragasR",
        kind = "circle",
        cd = { 100, 100, 85, 70, 70, 70, 70 }, cost = 100, cast = 0.25, anim = "gragas_spell4", range = 1050, radius = 350,
        snd = { cast = "sfx_Gragas_GragasR_OnCast", mis = false, hit = false },
        vo = "vo_Gragas_GragasR_cast3D",
        dv = { BaseDamage = { 100, 200, 300, 400, 500, 600, 700 }, APRatio = 0.8, KnockbackDistance = 900, TravelTime = 0.5 },
        calc = {
            DamageDone = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local sp, player, r, p, at = ctx.sp, ctx.player, ctx.rank, T.state().p, ctx.point
            T.vfx("Gragas_R_Mis", { pos = player.Position, targetPos = at, height = 100, track = sp.dv.TravelTime })
            p.later[#p.later + 1] = { f = T.frame() + T.frames(sp.dv.TravelTime), fn = function()
                T.vfx("Gragas_R_End", { pos = at })
                T.play("sfx_Gragas_GragasR_boom", 1)
                for _, e in ipairs(T.enemiesNear(at, T.lu(sp.radius))) do
                    T.damage(player, e, T.calc(sp, "DamageDone", r), "magic")
                    T.vfx("Gragas_R_Tar", { follow = e, height = T.midHeight(e) })
                    T.knockback(e, at, sp.dv.KnockbackDistance)
                end
            end }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { pCd = 0, later = {} } end,
        onCast = function(T, ctx)
            local p = T.state().p
            if p.pCd <= 0 then
                p.pCd = T.frames(T.calc(D.passive, "HealCooldown", 1))
                T.heal(ctx.player, T.calc(D.passive, "HealAmount", 1))
            end
        end,
        noAttack = function(T) return (T.state().p.drink or 0) > 0 end,
        range = function(T, player, r) if T.state().p.wNext then return r + D.W.dv.AttackRangeBuff end end,
        mitigate = function(T, player, dmg, flags, source)
            local dr = T.state().p.dr
            if dr then return dmg * (1 - dr.amount) end
        end,
        attackAnim = function(T, n, player, t)
            if T.state().p.wNext then return "gragas_attack_passive", "sfx_Gragas_GragasWAttack" end
        end,
        autoHitVfx = function(T, crit) if T.state().p.wHitFx then T.state().p.wHitFx = nil; return "Gragas_W_Tar" end end,
        onAutoHit = function(T, player, t, dealt, crit)
            local p = T.state().p
            if t.isGrid or not p.wNext then return end
            p.wNext, p.wHitFx = nil, true
            T.vfxStop(p.wHands); p.wHands = nil
            local sp, r = D.W, p.wRank
            for _, e in ipairs(T.enemiesNear(t.Position, T.lu(sp.dv.Splash))) do
                local _, max = T.leagueHp(e)
                local pct = sp.dv.MaxHPPercentDamage / 100 * max
                if not T.isChampion(e) then pct = math.min(pct, sp.dv.MonsterDamageCap) end
                T.damage(player, e, T.calc(sp, "TotalDamage", r) + pct, "magic")
            end
            T.play("sfx_Gragas_GragasW_hit", 0.9)
        end,
        tick = function(T, player)
            local p, now = T.state().p, T.frame()
            for i = #p.later, 1, -1 do local l = p.later[i]; if now >= l.f then table.remove(p.later, i); l.fn() end end
            if p.pCd > 0 then p.pCd = p.pCd - 1 end
            if p.drink and p.drink > 0 then
                p.drink = p.drink - 1
                if p.drink == 0 then   -- done drinking: the next attack is primed
                    T.playAction("gragas_spell2_winddown", 1, nil, true)
                    p.wNext = T.frames(D.W.dv.AttackDuration)
                    p.wHands = T.vfx("Gragas_W_Buf_Hands", { model = true, track = D.W.dv.AttackDuration })
                end
            end
            if p.wNext then p.wNext = p.wNext - 1; if p.wNext <= 0 then p.wNext = nil; T.vfxStop(p.wHands) end end
            if p.dr then p.dr.left = p.dr.left - 1; if p.dr.left <= 0 then p.dr = nil end end
            local c = p.cask
            if c then
                if c.flight > 0 then
                    c.flight = c.flight - 1
                    if c.flight == 0 then
                        c.fx = T.vfx("Gragas_Q_Ally", { pos = c.pos, track = D.Q.dv.BarrelMaxDuration })
                        T.play("sfx_Gragas_GragasQMissile_foam", 0.6)
                        T.state().s.Q.recast = { left = T.frames(D.Q.dv.BarrelMaxDuration) + 1, text = "!" }
                    end
                else
                    c.age = c.age + 1
                    if c.age >= T.frames(D.Q.dv.BarrelMaxDuration) then GG.boom(player) end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            if p.cask then T.vfxStop(p.cask.fx); p.cask = nil; T.state().s.Q.recast = nil; T.startCd("Q") end
            p.later = {}
        end,
    },
}) D = kit.def
