-- Kennen. Numbers from ../reference/league/kennen (scripts/champ_info.py kennen), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

-- Mark of the Storm: each ability hit adds a stack for MarkDuration s; the third consumes them, Stuns for
-- StunDuration (ReducedStunDuration if this mark stunned it within DiminishingReturnDuration s) and restores EnergyRestore
local KN = {}
function KN.mark(e)
    if not T.validTarget(e) then return end
    local p, dv, now = T.state().p, D.passive.dv, T.frame()
    local h = GetPtrHash(e)
    local m = p.marks[h]
    if not m then m = { e = e, n = 0, stunF = -1e9 }; p.marks[h] = m end
    T.vfxStop(m.fx)
    m.n = m.n + 1
    m.untilF = now + T.frames(dv.MarkDuration)
    local champ = T.isChampion(e)
    if m.n >= 3 then
        m.n, m.fx = 0, nil
        local short = now - m.stunF < T.frames(dv.DiminishingReturnDuration)
        m.stunF = now
        T.stun(e, short and dv.ReducedStunDuration or dv.StunDuration)
        T.vfx(champ and "Kennen_Proc_tar" or "Kennen_P_Proc_tar_Not_Champion", { follow = e, height = T.midHeight(e) })
        T.play("sfx_Kennen_KennenMarkoftheStorm_stun", 0.9)
        T.restoreMana(dv.EnergyRestore)
    else
        local key = champ and ("Kennen_Proc_" .. m.n) or ("Kennen_P_Proc_" .. m.n .. "_Minion")
        m.fx = T.vfx(key, { follow = e, height = T.midHeight(e) * 2 + 20, track = dv.MarkDuration })
    end
end
function KN.marked(e) local m = T.state().p.marks[GetPtrHash(e)]; return m ~= nil and m.n > 0 end

local kit = T.define("kennen", {
    base = { hp = 580, hpLvl = 98, regen = 5.5, regenLvl = 0.65, ad = 48, adLvl = 3.75, armor = 29, armorLvl = 4.95, mr = 30, mrLvl = 1.3, ms = 335, range = 550, as = 0.625, asLvl = 0.034, windupOffset = -0.1 },
    mana = { 200, 0, 10, 0 },   -- Energy: 200, 10/s (shown on the mana bar)
    anims = {
        idle = "kennen_idle1", run = "kennen_run", death = "kennen_death", runSpeed = 335,   -- TODO runSpeed: feet not found, base MS used
        len = {
            kennen_attack1 = 1.03, kennen_attack2 = 1.03, kennen_channel = 1.03, kennen_channel_windup = 1.03,
            kennen_dance = 5.27, kennen_death = 2.07, kennen_idle1 = 4.6, kennen_idle2 = 6.37,
            kennen_idle3 = 2.1, kennen_laugh = 3.03, kennen_run = 0.83, kennen_spell1 = 1.13,
            kennen_spell2 = 1.07, kennen_spell5 = 0.97, kennen_taunt = 2.57, spell4 = 0.47,
        },
        impact = { kennen_attack1 = 14, kennen_attack2 = 12, kennen_spell2 = 16 },   -- castFrame
    },
    attack = {
        anims = { "kennen_attack1", "kennen_attack2" }, crit = "kennen_attack1",
        snd = { "sfx_Kennen_KennenBasicAttack", "sfx_Kennen_KennenBasicAttack2" },
        missile = { vfx = "Kennen_BA_mis", speed = 1700 },
        hit = "Kennen_BA_tar", critHit = "Kennen_BA_Crit_tar",
    },
    greet = "vo_Kennen_Move2DStandard",
    killVo = "vo_Kennen_Laugh3DGeneral",
    passive = {
        name = "Mark of the Storm",
        dv = { EnergyRestore = 25, StunDuration = 1.25, ReducedStunDuration = 0.5, MarkDuration = 6, DiminishingReturnDuration = 6 },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Thundering Shuriken: the first enemy hit takes TotalDamage magic and a Mark
    Q = {
        name = "Thundering Shuriken", spell = "KennenShurikenHurlMissile1",
        kind = "line",
        cd = { 9, 7, 6.25, 5.5, 4.75, 4, 4 }, cost = { 60, 55, 50, 45, 40, 35 }, cast = 0.175, anim = "kennen_spell1", range = 1050, width = 50, speed = 1700,
        vfx = { mis = "Kennen_Q_mis", hit = "Kennen_Q_tar" },
        snd = { cast = "sfx_Kennen_KennenShurikenHurlMissile1_OnCast", mis = "sfx_Kennen_KennenShurikenHurlMissile1_OnMissileLaunch", hit = "sfx_Kennen_KennenShurikenHurlMissile1_hit" },
        vo = "vo_Kennen_KennenShurikenHurlMissile1_cast3D",
        dv = { BaseDamage = { 25, 75, 125, 175, 225, 275, 325 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.75 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        onHit = function(T, ctx, e) KN.mark(e) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Electrical Surge. Passive: every 5th attack (4 attacks charge it; he spawns charged) adds TotalDamagePassive magic
    -- (TotalDamagePassiveCrit on a crit) and a Mark. Active: TotalDamageActive magic and a Mark to every Marked enemy
    -- within 775 (the wiki's), and to everyone in Slicing Maelstrom
    W = {
        name = "Electrical Surge", spell = "KennenBringTheLight",
        kind = "self",
        cd = { 13, 13, 11.25, 9.5, 7.75, 6, 6 }, cost = 40, cast = 0.25, anim = "kennen_spell5", radius = 775,
        dv = { bADRatio = { 0.7, 0.8, 0.9, 1, 1.1, 1.2, 1.3 }, BaseOnHitDamage = { 25, 35, 45, 55, 65, 75, 85 }, BaseDamageActive = { 45, 70, 95, 120, 145, 170, 195 }, APRatioActive = 0.8, Charge = 4 },
        calc = {
            TotalDamagePassive = function(T, v, c) return v("BaseOnHitDamage") + 0.35 * T.ap() + v("bADRatio") * T.bonusAd() end,
            TotalDamageActive = function(T, v, c) return v("BaseDamageActive") + v("APRatioActive") * T.ap() end,
            TotalDamagePassiveCrit = function(T, v, c) return (c("TotalDamagePassive")) * ((1.4 + 0.4 * (T.critDamage() - 0.75))) end,
        },
        snd = { cast = "sfx_Kennen_KennenBringTheLight_OnCast", mis = false, hit = false },
        vo = "vo_Kennen_KennenBringTheLight_cast3D",
        canCast = function(T, ctx)
            local p = T.state().p
            for _, e in ipairs(T.enemiesNear(ctx.player.Position, T.lu(ctx.sp.radius))) do
                if KN.marked(e) or (p.rLeft > 0 and e.Position:Distance(ctx.player.Position) <= T.lu(D.R.radius)) then return true end
            end
            return false
        end,
        fire = function(T, ctx)
            local sp, player, r, p = ctx.sp, ctx.player, ctx.rank, T.state().p
            local any
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.radius))) do
                if KN.marked(e) or (p.rLeft > 0 and e.Position:Distance(player.Position) <= T.lu(D.R.radius)) then
                    any = true
                    T.vfx("Kennen_W_Active_Beam", { pos = player.Position, height = 80, target = e, targetHeight = T.midHeight(e), track = 0.4 })
                    T.vfx("Kennen_W_Active_Tar", { follow = e, height = T.midHeight(e) })
                    T.damage(player, e, T.calc(sp, "TotalDamageActive", r), "magic")
                    KN.mark(e)
                end
            end
            if any then T.play("sfx_Kennen_KennenBringTheLight_hit", 0.9) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Lightning Rush: a ball of lightning for DurationAsBall s, +MovementSpeed move speed, ghosted, no attacks; every
    -- enemy within DamageRadius takes TotalDamage magic once (DamageToMinions of it on non-champions) and a Mark;
    -- EnergyRefund back on the first hit. Recast after 0.5 s to end it. After it: TotalAS attack speed for
    -- DurationAfterBall s, each crit adding CritDurationBonus s (up to the full duration)
    E = {
        name = "Lightning Rush", spell = "KennenLightningRush",
        kind = "self",
        cd = { 10, 10, 9, 8, 7, 6, 6 }, cost = 80, cast = 0,
        dv = { BaseDamage = { 40, 80, 120, 160, 200, 240, 280 }, EnergyRefund = 40, MovementSpeed = 1, DurationAsBall = 2, TotalAS = { 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1 }, DurationAfterBall = 4, DamageToMinions = 0.65, DamageRadius = 200, CritDurationBonus = 1, RecastAfter = 0.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.8 * T.ap() end,
        },
        snd = { cast = "sfx_Kennen_KennenLightningRush_OnCast", mis = false, hit = false },
        vo = "vo_Kennen_KennenLightningRush_cast3D",
        fire = function(T, ctx)
            local sp, player, p = ctx.sp, ctx.player, T.state().p
            p.ball = { left = T.frames(sp.dv.DurationAsBall), age = 0, rank = ctx.rank, hits = {}, refunded = false }
            T.vfx("Kennen_E_Cas", { pos = player.Position, height = 40 })
            T.vfxStop(p.ballFx)
            p.ballFx = T.vfx("Kennen_E_Body_Child", { follow = player, height = 40, track = sp.dv.DurationAsBall + 0.1 })
            T.play("sfx_Kennen_KennenLightningRush_OnBuffActivate", 0.8)
            T.S.attackTarget = nil
            T.recache()
        end,
        recast = function(T, rc, player)
            local p = T.state().p
            if p.ball and p.ball.age >= T.frames(D.E.dv.RecastAfter) then KN.endBall(player) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Slicing Maelstrom: for KennenRDuration s, every KennenRTickRate s, PerTickDamageCalculated magic to every enemy
    -- within 550, +DamageAmp of it for each earlier bolt on that enemy (at most +50%), and a Mark (at most 3 per
    -- enemy, then 6 s without); KennenRDefenses armor and magic resist meanwhile
    R = {
        name = "Slicing Maelstrom", spell = "KennenShurikenStorm",
        kind = "self",
        cd = 120, cast = 0.25, castMove = 0, anim = "spell4", radius = 550,
        dv = { BaseDamage = { 0, 40, 80, 120, 160, 200, 240 }, APRatio = 0.25, DamageAmp = 0.1, KennenRTickRate = 0.5, KennenRDefenses = { 0, 25, 50, 75, 100, 125, 150 }, KennenRDuration = 3, MaxAmp = 0.5, MaxMarks = 3, MarkImmunity = 6 },
        calc = {
            PerTickDamageCalculated = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        snd = { cast = "sfx_Kennen_KennenShurikenStorm_OnCast", mis = false, hit = false },
        vo = "vo_Kennen_KennenShurikenStorm_cast3D",
        fire = function(T, ctx)
            local sp, player, p = ctx.sp, ctx.player, T.state().p
            p.rLeft, p.rTick, p.rRank, p.rHits = T.frames(sp.dv.KennenRDuration), 0, ctx.rank, {}
            local d = T.val(sp.dv.KennenRDefenses, ctx.rank)
            T.buff("R", { armor = d, mr = d, seconds = sp.dv.KennenRDuration })
            T.vfxStop(p.rFx)
            p.rFx = T.vfx("Kennen_R_Cast_Green", { follow = player, track = sp.dv.KennenRDuration })
            T.play("sfx_Kennen_KennenShurikenStorm_OnBuffActivate", 0.8)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { marks = {}, charge = D.W.dv.Charge, rLeft = 0, asLeft = 0 } end,
        speedMult = function(T) local b = T.state().p.ball; return b and (1 + D.E.dv.MovementSpeed) or 1 end,
        asBonus = function(T) local p = T.state().p; return p.asLeft > 0 and T.val(D.E.dv.TotalAS, p.asRank) or 0 end,
        noAttack = function(T) return T.state().p.ball ~= nil end,
        ghost = function() local K = T.state(); return K ~= nil and K.p.ball ~= nil end,
        modelScale = function(T) if T.state().p.ball then return 0.02 end end,   -- he is the ball (Kennen_E_Body_Child)
        attackAnim = function(T, n, player, t)
            if T.state().p.charge >= D.W.dv.Charge then return "kennen_spell2", "sfx_Kennen_KennenMegaProc" end
        end,
        autoMissile = function(T, sw) if T.state().p.charge >= D.W.dv.Charge then return "Kennen_W_BA_mis" end end,
        autoHitVfx = function(T, crit) if T.state().p.charge >= D.W.dv.Charge then return "Kennen_W_BA_tar" end end,
        onAutoHit = function(T, player, t, dealt, crit)
            if t.isGrid then return end
            local p = T.state().p
            if crit and p.asLeft > 0 then p.asLeft = math.min(T.frames(D.E.dv.DurationAfterBall), p.asLeft + T.frames(D.E.dv.CritDurationBonus)) end
            if p.charge >= D.W.dv.Charge then
                p.charge = 0
                local r = math.max(1, T.rank("W"))
                T.damage(player, t, T.calc(D.W, crit and "TotalDamagePassiveCrit" or "TotalDamagePassive", r), "magic")
                KN.mark(t)
                T.vfxStop(p.wFx); p.wFx = nil
            else
                p.charge = p.charge + 1
                if p.charge >= D.W.dv.Charge then
                    T.play("sfx_Kennen_KennenDoubleStrikeLive_OnBuffActivate", 0.7)
                    p.wFx = T.vfx("Kennen_W_proc", { model = true, track = 600 })
                end
            end
        end,
        tick = function(T, player)
            local p, now = T.state().p, T.frame()
            for h, m in pairs(p.marks) do
                if now > m.untilF and m.n > 0 then T.vfxStop(m.fx); m.n, m.fx = 0, nil end
                if not T.validTarget(m.e) or now - m.untilF > T.frames(10) then T.vfxStop(m.fx); p.marks[h] = nil end
            end
            local b = p.ball
            if b then
                b.age = b.age + 1
                T.state().s.E.recast = b.age >= T.frames(D.E.dv.RecastAfter) and { left = b.left, text = "!" } or nil
                for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.E.dv.DamageRadius))) do
                    local h = GetPtrHash(e)
                    if not b.hits[h] then
                        b.hits[h] = true
                        local dmg = T.calc(D.E, "TotalDamage", b.rank)
                        if not T.isChampion(e) then dmg = dmg * D.E.dv.DamageToMinions end
                        T.damage(player, e, dmg, "magic")
                        T.vfx("Kennen_E_Tar", { follow = e, height = T.midHeight(e) })
                        T.play("sfx_Kennen_KennenLightningRush_hit", 0.8)
                        KN.mark(e)
                        if not b.refunded then b.refunded = true; T.restoreMana(D.E.dv.EnergyRefund) end
                    end
                end
                b.left = b.left - 1
                if b.left <= 0 then KN.endBall(player) end
            end
            if p.asLeft > 0 then
                p.asLeft = p.asLeft - 1
                if p.asLeft <= 0 then T.vfx("Kennen_E_Buff_Off", { model = true }); T.recache() end
            end
            if p.rLeft > 0 then
                p.rLeft, p.rTick = p.rLeft - 1, p.rTick + 1
                if p.rTick >= T.frames(D.R.dv.KennenRTickRate) then
                    p.rTick = 0
                    local dv = D.R.dv
                    local base, any = T.calc(D.R, "PerTickDamageCalculated", p.rRank), false
                    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.R.radius))) do
                        local h = GetPtrHash(e)
                        local rh = p.rHits[h] or { n = 0 }
                        p.rHits[h] = rh
                        any = true
                        T.damage(player, e, base * (1 + math.min(dv.MaxAmp, dv.DamageAmp * rh.n)), "magic")
                        rh.n = rh.n + 1
                        T.vfx("Kennen_R_Tar", { follow = e, height = T.midHeight(e) })
                        local m = p.marks[h]
                        if not (m and m.rImmF and now < m.rImmF) then
                            rh.marks = (rh.marks or 0) + 1
                            KN.mark(e)
                            if rh.marks >= dv.MaxMarks then p.marks[h].rImmF = now + T.frames(dv.MarkImmunity); rh.marks = 0 end
                        elseif m then m.rImmF = now + T.frames(dv.MarkImmunity) end
                    end
                    if any then T.play("sfx_Kennen_KennenShurikenStorm_hit", 0.7) end
                end
                if p.rLeft <= 0 then T.vfxStop(p.rFx); T.play("sfx_Kennen_KennenShurikenStorm_OnBuffDeactivate", 0.7) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.marks, p.rHits = {}, {}
        end,
    },
}) D = kit.def

function KN.endBall(player)
    local p = T.state().p
    local b = p.ball
    if not b then return end
    p.ball = nil
    T.state().s.E.recast = nil
    T.vfxStop(p.ballFx)
    T.play("sfx_Kennen_KennenLightningRush_OnBuffDeactivate", 0.8)
    T.vo("vo_Kennen_Spell3DEEnd", 0.5)
    T.vfx("Kennen_E_Buff_Cas", { model = true, track = D.E.dv.DurationAfterBall })
    p.asLeft, p.asRank = T.frames(D.E.dv.DurationAfterBall), b.rank
    T.recache()
end
