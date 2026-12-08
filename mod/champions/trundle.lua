-- Trundle. Numbers from ../reference/league/trundle (scripts/champ_info.py trundle), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local TR = {}
TR.P_RANGE = 1400                                   -- wiki: an enemy dying within 1400
TR.Q_SLOW, TR.Q_SLOW_SEC = 0.75, 0.1
TR.W_RANGE, TR.W_HEAL = 750, 0.25                   -- wiki: placed within 750; +25% healing inside
TR.E_PILLAR, TR.E_PUSH, TR.E_SLOW_R = 150, 225, 360 -- wiki: pillar 150 (terrain), knockback to 225, slow within 360
TR.R_GROW = 0.18                                    -- wiki: he grows 18%
TR.R_TICKS, TR.R_DRAIN = 4, 4                       -- half at once, half over 4 s in 4 ticks

function TR.inDomain(T, player)
    local d = T.state().p.domain
    return d ~= nil and player.Position:Distance(d.pos) <= T.lu(D.W.dv.DomainArea)
end

-- his own heals, raised by Frozen Domain
function TR.heal(T, player, amt)
    if TR.inDomain(T, player) then amt = amt * (1 + D.W.dv.HealingBonus) end
    T.heal(player, amt)
end

-- the pillar is terrain: nothing walks through it (bosses aren't held)
function TR.hold(T, e, pos)
    local d = e.Position - pos
    local len = d:Length()
    local r = T.lu(TR.E_PILLAR) + (e.Size or 10)
    if len < r then
        e.Position = pos + (len > 0.01 and d * (1 / len) or Vector(1, 0)) * r
        if e.Velocity:Dot(d) < 0 then e.Velocity = Vector(0, 0) end
    end
end

local kit = T.define("trundle", {
    base = { hp = 650, hpLvl = 110, regen = 6, regenLvl = 0.75, ad = 68, adLvl = 4.5, armor = 37, armorLvl = 4.5, mr = 32, mrLvl = 2.05, ms = 350, range = 175, as = 0.67, asLvl = 0.029, windupOffset = -0.0917 },
    mana = { 340, 45, 1.5, 0.12 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "trundle_2013_idle1", run = "trundle_2013_run", death = "trundle_2013_death", runSpeed = 362.2,   -- the run clip's own speed (feet) x skin scale
        spawn = "trundle_2013_respawn",   -- played in the recall arrival beam
        len = {
            trundle_2013_attack1 = 1.7, trundle_2013_attack3 = 1.7, trundle_2013_bite = 1.37, trundle_2013_cast_hop = 0.77,
            trundle_2013_cast_wave = 0.53, trundle_2013_channel = 0.7, trundle_2013_channelwndup = 0.7, trundle_2013_crit = 1.7,
            trundle_2013_dance = 0.7, trundle_2013_death = 4.7, trundle_2013_idle1 = 2.03, trundle_2013_idle1_leadin_01 = 0.87,
            trundle_2013_idle2 = 4.27, trundle_2013_idle3 = 5.03, trundle_2013_joke = 4.03, trundle_2013_laugh = 4.03,
            trundle_2013_recall = 8.87, trundle_2013_respawn = 1.8, trundle_2013_run = 0.97, trundle_2013_runalt = 1.9,
            trundle_2013_runexhaust = 1.1, trundle_2013_runhomeguard = 0.83, trundle_2013_spell4 = 1.03, trundle_2013_stun = 2.03,
            trundle_2013_taunt = 4.53, trundle_2013_traditional_laugh = 7.7, trundle_junkyard_2013_channel = 0.7,
        },
        impact = { trundle_2013_attack1 = 7, trundle_2013_attack3 = 7, trundle_2013_crit = 7 },   -- castFrame
    },
    attack = {
        anims = { "trundle_2013_attack1", "trundle_2013_attack3", "trundle_2013_attack3" }, crit = "trundle_2013_crit",
        snd = { "sfx_Trundle_TrundleBasicAttack", "sfx_Trundle_TrundleBasicAttack2", "sfx_Trundle_TrundleBasicAttack3" },
        hit = "Trundle_BA_tar_01", critHit = "Trundle_BA_tar_crit_01",
    },
    greet = "vo_Trundle_Move2DStandard",
    killVo = "vo_Trundle_Laugh3DGeneral",
    -- King's Tribute: an enemy dying within 1400 heals him RegenPercent of its max health
    passive = {
        name = "King's Tribute",
        calc = {
            RegenPercent = function(T, v, c) return T.byLevel(0.018, 0.055) end,
        },
        pct = { RegenPercent = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Chomp: an attack reset; his next attack within 7 s (+25 range) deals TotalDamage in all and slows 75% for 0.1 s,
    -- and he gains BonusAD for 5 s (taking the target's AD is skipped)
    Q = {
        name = "Chomp", spell = "TrundleTrollSmash",
        kind = "self",
        cd = 3.5, cost = 20,
        dv = { TooltipQADRatio = { 0.05, 0.15, 0.25, 0.35, 0.45, 0.55, 0.65 }, BonusRange = 25, ADScaling = { 1.05, 1.15, 1.25, 1.35, 1.45, 1.55, 1.65 }, BonusDamage = { -10, 10, 30, 50, 70, 90, 110 }, BonusAD = { 15, 20, 25, 30, 35, 40, 45 }, SappedAD = { -7.5, -10, -12.5, -15, -17.5, -20, -22.5 }, SapDebuffDuration = 5, SlowDuration = 0.1, SlowAmount = 0.75, PrepDuration = 7 },
        calc = {
            TotalDamage = function(T, v, c) return v("BonusDamage") + v("ADScaling") * T.totalAd() end,
        },
        snd = { cast = "sfx_Trundle_TrundleTrollSmash_OnCast", mis = false, hit = false },
        vo = "vo_Trundle_TrundleQ_cast3D",
        fire = function(T, ctx)
            local p = T.state().p
            T.vfxStop(p.qFx)
            p.q = { rank = ctx.rank, left = T.frames(ctx.sp.dv.PrepDuration) }
            p.qFx = T.vfx("Trundle_Q_TrollSmash_buf", { model = true, track = ctx.sp.dv.PrepDuration })
            T.play("sfx_Trundle_TrundleTrollSmash_OnBuffActivate", 0.7)
            T.resetAttack()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Frozen Domain: an 8 s domain (775) at a point within 750; inside it he has MSBonus move speed, ASBonus attack
    -- speed and 25% more healing (from his own heals)
    W = {
        name = "Frozen Domain", spell = "trundledesecrate",
        kind = "circle",
        cd = { 18, 18, 17, 16, 15, 14, 13 }, cost = 40, cast = 0.25, anim = "trundle_2013_cast_hop", range = TR.W_RANGE, radius = 775,
        dv = { MSBonus = { 0.12, 0.2, 0.28, 0.36, 0.44, 0.52, 0.6 }, ASBonus = { 0.1, 0.3, 0.5, 0.7, 0.9, 1.1, 1.3 }, HealingBonus = 0.25, Duration = 8, DomainArea = 775 },
        snd = { cast = "sfx_Trundle_TrundleDesecrate_OnCast", mis = false, hit = false },
        vo = "vo_Trundle_TrundleDesecrate_cast3D",
        fire = function(T, ctx)
            local p, sp = T.state().p, ctx.sp
            if p.domain then T.vfxStop(p.domain.fx) end
            p.domain = { pos = ctx.point, rank = ctx.rank, left = T.frames(sp.dv.Duration),
                         fx = T.vfx("Trundle_W_ground", { pos = ctx.point, track = sp.dv.Duration }) }
            T.vfx("Trundle_W_Green_Ring", { pos = ctx.point, track = sp.dv.Duration })
            T.play("sfx_Trundle_TrundleDesecrate_buffactivate", 0.7)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Pillar of Ice: a pillar (150, terrain) at a point within 1000 for 6 s; enemies over it are knocked back to 225
    -- and everything within 360 is slowed SlowAmount%
    E = {
        name = "Pillar of Ice", spell = "TrundleCircle",
        kind = "circle",
        cd = { 21, 21, 19.5, 18, 16.5, 15, 15 }, cost = 75, cast = 0.25, anim = "trundle_2013_cast_wave", range = 1000, radius = TR.E_SLOW_R,
        dv = { PillarDuration = 6, SlowAmount = { 30, 34, 38, 42, 46, 50, 54 }, SlowRadius = 360, KnockbackRadius = 225, AllyDisplacementRange = 150, EnemyDisplacementRange = 225, EnemyDisplacementSpeed = 400, EnemyDisplacementGravity = 60, Effect1Amount = 6, Effect2Amount = { 30, 34, 38, 42, 46, 50, 54 }, Effect3Amount = 360, Effect4Amount = 225, Effect5Amount = 150, Effect6Amount = 225, Effect7Amount = 400, Effect8Amount = 60 },
        snd = { cast = "sfx_Trundle_TrundleCircle_OnCast", mis = false, hit = false },
        vo = "vo_Trundle_TrundleCircle_cast3D",
        fire = function(T, ctx)
            local p, sp, player = T.state().p, ctx.sp, ctx.player
            local pos = ctx.point
            if Game():GetRoom():GetGridCollisionAtPos(pos) ~= GridCollisionClass.COLLISION_NONE then
                pos = Game():GetRoom():FindFreeTilePosition(pos, 0)
            end
            if p.pillar then T.vfxStop(p.pillar.fx) end
            p.pillar = { pos = pos, rank = ctx.rank, left = T.frames(sp.dv.PillarDuration), slowTick = 0,
                         fx = T.vfx("Trundle_E_PlagueBlock", { pos = pos, track = sp.dv.PillarDuration }) }
            T.vfx("Trundle_E_red", { pos = pos, track = sp.dv.PillarDuration })
            T.play("sfx_Trundle_TrundleCircle_buffactivate", 0.8)
            for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.dv.KnockbackRadius))) do
                if not e.isGrid then T.knockback(e, pos, sp.dv.EnemyDisplacementRange) end
            end
            if player.Position:Distance(pos) < T.lu(TR.E_PILLAR) + player.Size then
                player.Position = pos + T.dirTo(pos, player.Position) * (T.lu(TR.E_PILLAR) + player.Size)
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Subjugate: an enemy within 650 takes TotalPercentHPDamage of its max health as magic, half at once and half over
    -- 4 s, and he heals what it deals; he grows 18% while draining (the armor/MR theft is skipped). League lets it target
    -- only champions; here any enemy.
    R = {
        name = "Subjugate", spell = "TrundlePain",
        kind = "target",
        cd = { 120, 120, 100, 80, 80, 80, 80 }, cost = 100, cast = 0.25, anim = "trundle_2013_spell4", range = 650,
        vfx = { cast = "Trundle_R_Cast" },
        dv = { PercentHPDamage = { 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45 }, ArmorMRShred = 0.4, DurationOfDrainForTooltip = 4, NumberOfTicks = 4, ShredDuration = 8, PercentOfDamageAndShredUpfront = 0.5, ActualDurationOfDrainBuff = 5, ScaleModelAmount = 0.02, PercentHPDamageAPRatio = 0.0002 },
        calc = {
            TotalPercentHPDamage = function(T, v, c) return v("PercentHPDamage") + v("PercentHPDamageAPRatio") * T.ap() end,
        },
        pct = { TotalPercentHPDamage = true },
        snd = { cast = "sfx_Trundle_TrundlePain_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, player, e = ctx.sp, ctx.player, ctx.target
            if not T.validTarget(e) then return end
            local p = T.state().p
            local frac = T.calc(sp, "TotalPercentHPDamage", ctx.rank)
            local up = sp.dv.PercentOfDamageAndShredUpfront
            T.play("sfx_Trundle_TrundlePain_OnBuffActivate", 0.8)
            T.vo("vo_Trundle_TrundlePain_hit3D", 0.6)
            T.vfx("Trundle_R_Debuff_Armor_MR_Shred", { follow = e, height = T.midHeight(e), track = TR.R_DRAIN })
            local dealt = T.maxHpDamage(player, e, frac * up, "magic")
            TR.heal(T, player, dealt)
            T.vfx("Trundle_R_Big_Heal_mis", { model = true })
            if p.drain then for _, f in ipairs(p.drain.fx) do T.vfxStop(f) end end
            p.drain = { e = e, frac = frac * (1 - up) / TR.R_TICKS, ticks = TR.R_TICKS, tick = 0,
                        fx = { T.vfx("Trundle_R_self_buf", { model = true, track = TR.R_DRAIN + 0.5 }), T.vfx("Trundle_R_Glowy_Eyes", { model = true, track = TR.R_DRAIN + 0.5 }) } }
            T.vfx("Trundle_R_Grow", { model = true })
            T.play("sfx_Trundle_TrundlePainBuff_OnBuffActivate", 0.6)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = {} end,
        asBonus = function(T)
            local d = T.state().p.domain
            return (d and TR.inDomain(T, Isaac.GetPlayer(0))) and T.val(D.W.dv.ASBonus, d.rank) or 0
        end,
        speedMult = function(T)
            local d = T.state().p.domain
            return (d and TR.inDomain(T, Isaac.GetPlayer(0))) and 1 + T.val(D.W.dv.MSBonus, d.rank) or 1
        end,
        modelScale = function(T) return T.state().p.drain and 1 + TR.R_GROW or 1 end,
        range = function(T, player, r) return T.state().p.q and r + D.Q.dv.BonusRange or r end,
        attackAnim = function(T, n, player, t)
            if T.state().p.q then return "trundle_2013_bite", "sfx_Trundle_TrundleQ" end
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            local q = p.q
            if not q then return end
            p.q = nil
            T.vfxStop(p.qFx); p.qFx = nil
            local sp = D.Q
            T.buff("Q", { ad = T.val(sp.dv.BonusAD, q.rank), seconds = sp.dv.SapDebuffDuration })
            T.vfx("Trundle_Q_Buff", { model = true, track = sp.dv.SapDebuffDuration })
            if t.isGrid or not T.validTarget(t) then return end
            T.damage(player, t, math.max(0, T.calc(sp, "TotalDamage", q.rank) - T.totalAd()), "physical")
            T.slow(t, sp.dv.SlowAmount, sp.dv.SlowDuration)
            T.vfx("Trundle_Q_bite_tar", { follow = t, height = T.midHeight(t) })
        end,
        onKill = function(T, player, npc)
            if not npc or player.Position:Distance(npc.Position) > T.lu(TR.P_RANGE) then return end
            local _, max = T.leagueHp(npc)
            TR.heal(T, player, max * T.calc(D.passive, "RegenPercent", 1))
            T.vfx("Trundle_R_Heal_mis", { model = true })
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.q then
                p.q.left = p.q.left - 1
                if p.q.left <= 0 then p.q = nil; T.vfxStop(p.qFx); p.qFx = nil; T.vfx("Trundle_Q_Buff_End", { model = true }) end
            end
            local d = p.domain
            if d then
                d.left = d.left - 1
                if d.left <= 0 then p.domain = nil end
            end
            local inside = p.domain ~= nil and TR.inDomain(T, player)
            if inside ~= (p.wasInside or false) then
                p.wasInside = inside
                T.recache()
                if inside then p.wFx = T.vfx("Trundle_W_Speed_buff", { model = true, track = 1e6 })
                else T.vfxStop(p.wFx); p.wFx = nil end
            end
            local pl = p.pillar
            if pl then
                pl.left = pl.left - 1
                if pl.left <= 0 then p.pillar = nil
                else
                    pl.slowTick = pl.slowTick - 1
                    for _, e in ipairs(T.enemiesNear(pl.pos, T.lu(TR.E_SLOW_R))) do
                        if not e.isGrid and T.validTarget(e) then
                            if not e:IsBoss() then TR.hold(T, e, pl.pos) end
                            if pl.slowTick <= 0 then T.slow(e, T.val(D.E.dv.SlowAmount, pl.rank) / 100, 0.25) end
                        end
                    end
                    if pl.slowTick <= 0 then pl.slowTick = T.frames(0.2) end
                    if not T.dashing() then TR.hold(T, player, pl.pos) end
                end
            end
            local dr = p.drain
            if dr then
                dr.tick = dr.tick + 1
                if dr.tick >= T.frames(TR.R_DRAIN / TR.R_TICKS) then
                    dr.tick = 0
                    dr.ticks = dr.ticks - 1
                    if T.validTarget(dr.e) then
                        TR.heal(T, player, T.maxHpDamage(player, dr.e, dr.frac, "magic"))
                        T.vfx("Trundle_R_Heal_mis", { model = true })
                    end
                    if dr.ticks <= 0 then
                        for _, f in ipairs(dr.fx) do T.vfxStop(f) end
                        p.drain = nil
                    end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.domain, p.pillar, p.wasInside = nil, nil, false
            if p.wFx then T.vfxStop(p.wFx); p.wFx = nil end
            T.recache()
        end,
    },
}) D = kit.def
