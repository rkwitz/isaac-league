-- Poppy. Numbers from ../reference/league/poppy (scripts/champ_info.py poppy), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

-- Iron Ambassador: every ActualCooldown s her next attack throws the buckler (BonusRange more range, TotalDamage magic
-- more). It bounces BOUNCE units on past the target over 1 s and lies there ShieldPickUpTime s: walking over it gives
-- ShieldValue shield for ShieldDuration s; a champion stepping on it breaks it; if the throw kills, it comes straight back.
local PP = { BOUNCE = 250, PICKUP = 75 }   -- landing distance and pickup reach are guesses (the wiki gives neither)
function PP.ready() local p = T.state().p; return p.pCd <= 0 and not p.buckler end
function PP.shield()
    T.shield(T.calc(D.passive, "ShieldValue", 1), D.passive.dv.ShieldDuration)
    T.vfx("Poppy_P_shield_activate", { model = true })
    T.play("sfx_Poppy_PoppyPassiveShield_OnBuffActivate", 0.8)
end
-- a shockwave/tackle target meets the room's edge or a solid grid (rock, block): Heroic Charge's wall
function PP.wallAt(pos)
    local room = T.room()
    return not room:IsPositionInRoom(pos, 0) or room:GetGridCollisionAtPos(pos) >= GridCollisionClass.COLLISION_OBJECT
end
-- Keeper's Verdict released: under ChargeMin s it's a short swing (HalfDamage, KnockupDurationSnap knock-up); charged,
-- a shockwave (850 -> 1200 over the next 0.5 s) bursts on the first champion or at its end (EruptRadius): Damage,
-- knocked back (MinKnockback -> MaxKnockback, Isaac's room stops them sooner) or, for bosses, KnockupDurationCharged up.
function PP.rRelease(player)
    local p = T.state().p
    local h = p.rHold
    if not h then return end
    p.rHold = nil
    T.vfxStop(h.fx)
    local sp, r = D.R, h.rank
    local dv = sp.dv
    local dir = (T.mouse() - player.Position):Normalized()
    if dir:Length() < 0.5 then dir = Vector(0, 1) end
    local charge = h.f / T.frames(dv.ChargeMin)
    T.startCd("R")
    T.recache()
    -- the swing is a spell of its own (PoppyRSpellInstant / PoppyRSpell): she stands still for its spellCastTime first
    local function swing()
        if charge < 1 then
            T.vfx("Poppy_R_swipe_instant", { model = true, dir = dir })
            T.vfx("Poppy_R_cas_Instant_weaponPivot", { model = true, dir = dir })
            local any
            for _, e in ipairs(T.inLine(player.Position, dir, T.lu(dv.SnapRange), T.lu(dv.Width) / 2)) do
                if not e.isGrid then
                    any = true
                    T.damage(player, e, T.calc(sp, "HalfDamage", r), "physical")
                    T.knockUp(e, dv.KnockupDurationSnap)
                    T.vfx("Poppy_R_hit_instant", { follow = e, height = T.midHeight(e) })
                end
            end
            if any then T.play("sfx_Poppy_PoppyRSpell_closehit", 0.9) end
        else
            local f = math.min(1, (h.f - T.frames(dv.ChargeMin)) / T.frames(dv.GrowTime))
            local range = dv.MinRange + (dv.MaxRange - dv.MinRange) * f
            local push = dv.MinKnockback + (dv.MaxKnockback - dv.MinKnockback) * f
            T.vfx("Poppy_R_swipe", { model = true, dir = dir })
            T.vfx("Poppy_R_swipe_glow", { model = true, dir = dir })
            T.play("sfx_Poppy_PoppyRMissile_OnMissileLaunch", 0.9)
            local ctx = { key = "R", sp = sp, rank = r, player = player, from = player.Position, dir = dir, hits = {} }
            local m
            local function fling(e)
                if T.isChampion(e) then T.knockUp(e, dv.KnockupDurationCharged)
                else T.knockback(e, player.Position, push) end
                T.play("sfx_Poppy_PoppyRKnockUp_OnBuffActivate", 0.7)
            end
            local function erupt(pos)
                if m.done then return end
                m.done, m.left = true, 0
                T.vfx("Poppy_R_Impact", { pos = pos, dir = dir })
                T.play("sfx_Poppy_PoppyRMissile_hit", 1)
                T.vo("vo_Poppy_PoppyRMissile_hit3D", 0.4)
                for _, e in ipairs(T.enemiesNear(pos, T.lu(dv.EruptRadius))) do
                    if not ctx.hits[GetPtrHash(e)] then
                        ctx.hits[GetPtrHash(e)] = true
                        T.damage(player, e, T.calc(sp, "Damage", r), "physical")
                        T.vfx("Poppy_R_tar", { follow = e, height = T.midHeight(e) })
                        fling(e)
                    end
                end
            end
            m = T.launch(ctx, { range = range, speed = dv.MissileSpeed, width = dv.Width / 2, pierce = true, vfx = "Poppy_R_mis", height = 20,
                spec = { dmg = { calc = "Damage", type = "physical" }, vfx = { hit = "Poppy_R_hit" },
                    onHit = function(T, c, e) if T.isChampion(e) then erupt(e.Position) else fling(e) end end } })
            m.onEnd = function(T, c, pos) erupt(pos) end
        end
    end
    if charge < 1 then
        T.playAction("poppy_spell4_instant", 1, dir, true)
        T.play("sfx_Poppy_PoppyRSpellInstant_cast", 1)
        T.vo("vo_Poppy_PoppyRSpellInstant_cast3D", 0.5)
    else
        T.playAction("poppy_spell4_charged", 1, dir, true)
        T.play("sfx_Poppy_PoppyRSpell_OnCast", 1)
        T.vo("vo_Poppy_PoppyRSpell_cast3D", 0.5)
    end
    T.windup({ key = "R", seconds = dv.SwingCastTime, fn = swing })
end

local kit = T.define("poppy", {
    base = { hp = 610, hpLvl = 110, regen = 9, regenLvl = 0.8, ad = 56, adLvl = 4, armor = 35, armorLvl = 5, mr = 32, mrLvl = 2.05, ms = 345, range = 125, as = 0.658, asLvl = 0.025, windupOffset = 0 },
    mana = { 300, 45, 1.4, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "poppy_idle1", run = "poppy_run", death = "poppy_death", runSpeed = 326.5,   -- the run clip's own speed (feet) x skin scale
        spawn = "poppy_respawn",   -- played in the recall arrival beam
        len = {
            poppy_attack1 = 2.37, poppy_attack2 = 2.37, poppy_attack3 = 2.37, poppy_channel = 1.03,
            poppy_channel_windup = 1.37, poppy_crit = 1.87, poppy_dance = 11.07, poppy_death = 1.87,
            poppy_idle1 = 3.9, poppy_idle2 = 5.83, poppy_idle_to_dance = 1.27, poppy_idlein = 1.43,
            poppy_joke01 = 4.03, poppy_joke02 = 5.97, poppy_joke03 = 2.67, poppy_laugh = 2.53,
            poppy_passive_to_idle = 1.7, poppy_recall = 8.67, poppy_respawn = 1.8, poppy_run = 1.03,
            poppy_run_fast = 1.03, poppy_run_homeguard = 0.7, poppy_spell1 = 0.5, poppy_spell1_to_idle = 0.7,
            poppy_spell1_to_run = 0.33, poppy_spell2_to_idle = 0.83, poppy_spell2_to_run = 0.73, poppy_spell3 = 2.03,
            poppy_spell4_charged = 1.5, poppy_spell4_charged_to_idle = 0.67, poppy_spell4_charged_to_run = 0.67, poppy_spell4_instant = 2.7,
            poppy_spell4_runcharging = 7.37, poppy_spell4_windup = 7.37, poppy_taunt = 5.37,
        },
        impact = { poppy_attack1 = 15, poppy_attack2 = 15, poppy_attack3 = 15, poppy_crit = 15, poppy_passive_to_idle = 15 },   -- castFrame
    },
    attack = {
        anims = { "poppy_attack1", "poppy_attack2", "poppy_attack3" }, crit = "poppy_crit",
        snd = { "sfx_Poppy_PoppyBasicAttack", "sfx_Poppy_PoppyBasicAttack2", "sfx_Poppy_PoppyBasicAttack" },
        missile = { vfx = "Poppy_P_mis", speed = 1600 },   -- only the buckler throw (hooks.ranged)
        hit = "Poppy_BA", critHit = "Poppy_BA_Crit",
    },
    greet = "vo_Poppy_Move2DFirst",
    killVo = "vo_Poppy_Kill3DGeneral",
    passive = {
        name = "Iron Ambassador",
        dv = { BonusRange = 350, ShieldDuration = 3, ShieldPickUpTime = 4 },
        calc = {
            ActualCooldown = function(T, v, c) return T.breakpoints(16, 0, { { 7, 0, -4 }, { 13, 0, -4 }, { 19, 0, -2 } }) end,
            TotalDamage = function(T, v, c) return T.byLevel(20, 180) end,
            ShieldValue = function(T, v, c) return (T.byLevel(0.11, 0.2)) * T.maxHp() end,
        },
        ready = function(T) return PP.ready() end,
        cd = function(T) return T.state().p.pCd end,
        cdTotal = function(T) return T.frames(T.calc(D.passive, "ActualCooldown", 1)) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hammer Shock: a 430 x 100 strip ahead takes BaseDamage plus HealthDamagePercent% of max health (that part capped
    -- at MaxHealthDamageToNonHeroes off champions), is Slowed by MoveSpeedMod while in it, and after
    -- DelayBetweenTwoHits s erupts for the same again
    Q = {
        name = "Hammer Shock", spell = "PoppyQ",
        kind = "line",
        cd = { 9, 8, 7, 6, 5, 4, 3 }, cost = { 35, 40, 45, 50, 55, 60 }, cast = 0.3325, anim = "poppy_spell1", range = 430, width = 100,
        vfx = { cast = "Poppy_Q_cas" },
        snd = { cast = "sfx_Poppy_PoppyQSpell_OnCast", mis = false, hit = false },
        vo = "vo_Poppy_PoppyQ_cast3D",
        dv = { HealthDamagePercent = { 6.5, 7, 7.5, 8, 8.5, 9, 9.5 }, BaseDamageValue = { 30, 30, 55, 80, 105, 130, 130 }, SlowDuration = 0.5, BaseMoveSpeedMod = { 0.17, 0.2, 0.23, 0.26, 0.29, 0.32, 0.35 }, DelayBetweenTwoHits = 1, MaxHealthDamageToNonHeroes = { 35, 70, 105, 140, 175, 210, 245 } },
        calc = {
            BaseDamage = function(T, v, c) return v("BaseDamageValue") + 0.75 * T.bonusAd() end,
            MoveSpeedMod = function(T, v, c) return v("BaseMoveSpeedMod") + 8e-05 * T.bonusHp() end,
        },
        pct = { MoveSpeedMod = true },
        fire = function(T, ctx)
            local sp, player, r, p = ctx.sp, ctx.player, ctx.rank, T.state().p
            local from, dir = player.Position, ctx.dir
            local function smash(second)
                local any
                for _, e in ipairs(T.inLine(from, dir, T.lu(sp.range), T.lu(sp.width))) do
                    if not e.isGrid then
                        any = true
                        local _, max = T.leagueHp(e)
                        local pct = T.val(sp.dv.HealthDamagePercent, r) / 100 * max
                        if not T.isChampion(e) then pct = math.min(pct, T.val(sp.dv.MaxHealthDamageToNonHeroes, r)) end
                        T.damage(player, e, T.calc(sp, "BaseDamage", r) + pct, "physical")
                        T.vfx(second and "Poppy_Q_hit2" or "Poppy_Q_hit", { follow = e, height = T.midHeight(e) })
                    end
                end
                if any or second then T.play(second and "sfx_Poppy_PoppyQ_hit2" or "sfx_Poppy_PoppyQSpell_OnHitLocation", 0.9) end
            end
            smash(false)
            local mid = from + dir * T.lu(sp.range / 2)
            local fx = T.vfx("Poppy_Q_tar", { pos = mid, dir = dir, track = sp.dv.DelayBetweenTwoHits })
            T.vfx("Poppy_Q_warning_blue", { pos = mid, dir = dir, track = sp.dv.DelayBetweenTwoHits })
            p.qZones[#p.qZones + 1] = { from = from, dir = dir, left = T.frames(sp.dv.DelayBetweenTwoHits), rank = r, fx = fx, smash = smash }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Steadfast Presence. Passive: PassiveResistPercent more armor and magic resist (doubled under
    -- PassiveEmpoweredHealthPercent health). Active: Haste% speed and, for Duration s, a 400 field: an enemy that dashes
    -- (moves faster than DASH_SPEED in Isaac) into or inside it takes InterruptDamage magic, a KnockupDuration knock-up
    -- and a GroundingDuration slow (Isaac has no grounding), once per cast
    W = {
        name = "Steadfast Presence", spell = "PoppyW",
        kind = "self",
        cd = { 22, 20, 18, 16, 14, 12, 12 }, cost = 50, cast = 0, radius = 400,
        dv = { GroundingDuration = 2, SlowAmount = -0.25, PassiveResistPercent = 0.16, PassiveEmpoweredHealthPercent = 0.4, Duration = 2, Haste = 40, KnockupDuration = 0.5, DamageValue = { 30, 70, 110, 150, 190, 230, 270 }, DashSpeed = 7 },
        calc = {
            BonusArmor = function(T, v, c) return v("PassiveResistPercent") * (T.armor() - T.state().p.wRes.armor) end,
            BonusMR = function(T, v, c) return v("PassiveResistPercent") * (T.mr() - T.state().p.wRes.mr) end,
            InterruptDamage = function(T, v, c) return v("DamageValue") + 0.7 * T.ap() end,
        },
        snd = { cast = "sfx_Poppy_PoppyW_OnCast", mis = false, hit = false },
        vo = "vo_Poppy_PoppyW_cast3D",
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            T.buff("W", { ms = sp.dv.Haste / 100, seconds = sp.dv.Duration })
            T.vfx("Poppy_W_buf", { model = true, track = sp.dv.Duration })
            p.wZone = { left = T.frames(sp.dv.Duration), rank = ctx.rank, hit = {}, fx = T.vfx("Poppy_W_Zone", { follow = ctx.player, track = sp.dv.Duration }) }
            T.play("sfx_Poppy_PoppyWZone_OnBuffActivate", 0.7)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Heroic Charge: dashes (1800/s) at an enemy within 475 for TackleDamage and carries it up to
    -- MaxEnemyPushbackDistance; if it meets a wall (the room's edge or a rock) it's Stunned for StunDuration and takes
    -- TackleDamage again. Bosses aren't carried; they're stunned if a wall is within that distance behind them.
    E = {
        name = "Heroic Charge", spell = "PoppyE",
        kind = "target",
        cd = { 15, 14, 13, 12, 11, 10, 10 }, cost = 70, cast = 0, anim = "poppy_spell3", range = 475,
        snd = { cast = "sfx_Poppy_PoppyE_OnCast", mis = false, hit = false },
        vo = "vo_Poppy_PoppyE_cast3D",
        dv = { BaseDamageValue = { 0, 40, 60, 80, 100, 120, 140 }, StunDuration = { 1.5, 1.6, 1.7, 1.8, 1.9, 2, 2.1 }, DashSpeed = 1800, MaxEnemyPushbackDistance = 400 },
        calc = {
            TackleDamage = function(T, v, c) return v("BaseDamageValue") + 0.6 * T.bonusAd() end,
        },
        fire = function(T, ctx)
            local sp, player, r, e, p = ctx.sp, ctx.player, ctx.rank, ctx.target, T.state().p
            T.vfx("Poppy_E_mis", { follow = player, track = 0.5 })
            T.dash(ctx, e.Position, sp.dv.DashSpeed, { target = e, onEnd = function(T, c, pos)
                if not T.validTarget(e) then return end
                T.damage(player, e, T.calc(sp, "TackleDamage", r), "physical")
                T.vfx("Poppy_E_tar_enemy", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Poppy_PoppyE_hit", 0.9)
                local dir = (e.Position - player.Position):Normalized()
                if dir:Length() < 0.5 then dir = c.dir end
                p.carry = { e = e, dir = dir, left = T.lu(sp.dv.MaxEnemyPushbackDistance), rank = r, boss = T.isChampion(e) and e:IsBoss() }
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Keeper's Verdict: press to charge (up to ChannelMaxDuration s, SelfSlow% slower), let go to swing (PP.rRelease);
    -- held to the end, it's cancelled onto a CancelCDRefund s cooldown
    R = {
        name = "Keeper's Verdict", spell = "PoppyR",
        kind = "self", cdAfter = true,
        cd = { 10, 140, 120, 100, 10, 10, 10 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0,
        dv = { BaseDamage = { 200, 200, 300, 400, 500, 600, 700 }, ChannelMaxDuration = 4, MaxKnockbackDistance = 3400, KnockupDurationCharged = 2, KnockupDurationSnap = 1, DurationUntilFullyCharged = 1, SelfSlow = 15, CancelCDRefund = 30, SnapCastDamageRatio = 0.5,
               ChargeMin = 0.5, SwingCastTime = 0.33, GrowTime = 0.5, MinRange = 850, MaxRange = 1200, SnapRange = 500, Width = 180, EruptRadius = 225, MissileSpeed = 2500, MinKnockback = 1700, MaxKnockback = 3400 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 0.9 * T.bonusAd() end,
            HalfDamage = function(T, v, c) return c("Damage") * v("SnapCastDamageRatio") end,
        },
        snd = { cast = "sfx_Poppy_PoppyR_OnCast", mis = false, hit = false },
        vo = "vo_Poppy_PoppyR_cast3D",
        fire = function(T, ctx)
            local p = T.state().p
            T.vfx("Poppy_R_preChannel", { model = true })
            p.rHold = { f = 0, rank = ctx.rank, fx = T.vfx("Poppy_R_channel", { model = true, track = ctx.sp.dv.ChannelMaxDuration }) }
            T.play("sfx_Poppy_PoppyR_chargeup", 0.8)
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { pCd = 0, qZones = {}, wRes = { armor = 0, mr = 0 }, wTick = 0 } end,
        ranged = function(T) return PP.ready() end,
        range = function(T, player, r) if PP.ready() then return r + D.passive.dv.BonusRange end end,
        attackAnim = function(T, n, player, t)
            if PP.ready() then
                T.play("sfx_Poppy_PoppyPassiveAttack_throw", 0.8)
                T.vo("vo_Poppy_PoppyPassiveAttack_cast3D", 0.4)
                return "poppy_passive_to_idle", "sfx_Poppy_PoppyPassiveAttack"
            end
        end,
        autoHitVfx = function(T, crit) local p = T.state().p; if p.throwHit then p.throwHit = nil; return "Poppy_P_mis_tar" end end,
        noCast = function(T) return T.state().p.rHold ~= nil end,
        noAttack = function(T) local p = T.state().p; return p.rHold ~= nil end,
        speedMult = function(T) if T.state().p.rHold then return 1 - D.R.dv.SelfSlow / 100 end return 1 end,
        locomotion = function(T, moving)
            if T.state().p.rHold then return moving and "poppy_spell4_runcharging" or "poppy_spell4_windup", 302.3 end
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            if t.isGrid then return end
            local p = T.state().p
            if not PP.ready() then return end
            p.pCd = T.frames(T.calc(D.passive, "ActualCooldown", 1))
            p.throwHit = true
            T.vfxStop(p.readyFx); p.readyFx = nil
            T.damage(player, t, T.calc(D.passive, "TotalDamage", 1), "magic")
            T.play("sfx_Poppy_PoppyPassiveAttack_OnHit", 0.8)
            if not T.validTarget(t) or t:IsDead() then   -- the throw killed: it comes straight back
                T.vfx("Poppy_P_mis_killbounce", { pos = t.Position, target = player, track = 0.4 })
                T.play("sfx_Poppy_PoppyPassive_KillBounce_hit", 0.8)
                PP.shield()
                return
            end
            local away = (t.Position - player.Position):Normalized()
            local land = T.room():GetClampedPosition(t.Position + away * T.lu(PP.BOUNCE), 20)
            T.vfx("Poppy_P_mis_bounce", { pos = t.Position, targetPos = land, track = 1 })
            T.play("sfx_Poppy_PoppyPassiveBounce_OnMissileLaunch", 0.7)
            p.buckler = { pos = land, flight = T.frames(1), left = T.frames(1 + D.passive.dv.ShieldPickUpTime) }
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.pCd > 0 and not p.buckler then
                p.pCd = p.pCd - 1
                if p.pCd <= 0 then
                    p.readyFx = T.vfx("Poppy_P_Buff", { model = true, track = 600 })
                    T.play("sfx_Poppy_PoppyPassiveBuff_OnBuffActivate", 0.6)
                end
            end
            local b = p.buckler
            if b then
                b.left = b.left - 1
                if b.flight > 0 then
                    b.flight = b.flight - 1
                    if b.flight == 0 then
                        b.fx = T.vfx("Poppy_P_mis_ground", { pos = b.pos, track = D.passive.dv.ShieldPickUpTime })
                        T.play("sfx_Poppy_PoppyPassiveBounce_OnHitLocation", 0.7)
                    end
                elseif player.Position:Distance(b.pos) <= T.lu(PP.PICKUP) then
                    T.vfxStop(b.fx); p.buckler = nil
                    PP.shield()
                else
                    for _, e in ipairs(T.enemiesNear(b.pos, T.lu(PP.PICKUP))) do
                        if T.isChampion(e) then
                            T.vfxStop(b.fx); p.buckler = nil
                            T.vfx("Poppy_P_mis_ground_outro", { pos = b.pos })
                            T.play("sfx_Poppy_PoppyPassiveShield_stomp", 0.8)
                            break
                        end
                    end
                    if p.buckler and b.left <= 0 then
                        T.vfxStop(b.fx); p.buckler = nil
                        T.vfx("Poppy_P_mis_ground_outro", { pos = b.pos })
                        T.play("sfx_Poppy_PoppyPassiveShield_timeout", 0.6)
                    end
                end
            end
            -- Steadfast Presence passive: refreshed twice a second off the armor/MR without it
            p.wTick = p.wTick - 1
            if p.wTick <= 0 then
                p.wTick = 15
                local f = (T.H.hp < D.W.dv.PassiveEmpoweredHealthPercent * T.maxHp()) and 2 or 1
                local a, m = f * T.calc(D.W, "BonusArmor", 1), f * T.calc(D.W, "BonusMR", 1)
                p.wRes = { armor = a, mr = m }
                T.buff("WPassive", { armor = a, mr = m, seconds = 1 })
            end
            for i = #p.qZones, 1, -1 do
                local z = p.qZones[i]
                z.left = z.left - 1
                if z.left % 10 == 0 then
                    for _, e in ipairs(T.inLine(z.from, z.dir, T.lu(D.Q.range), T.lu(D.Q.width))) do
                        if not e.isGrid then T.slow(e, T.calc(D.Q, "MoveSpeedMod", z.rank), D.Q.dv.SlowDuration) end
                    end
                end
                if z.left <= 0 then table.remove(p.qZones, i); z.smash(true) end
            end
            local w = p.wZone
            if w then
                w.left = w.left - 1
                for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.W.radius))) do
                    local h = GetPtrHash(e)
                    if not e.isGrid and not w.hit[h] and e.Velocity:Length() > D.W.dv.DashSpeed then
                        w.hit[h] = true
                        T.damage(player, e, T.calc(D.W, "InterruptDamage", w.rank), "magic")
                        T.knockUp(e, D.W.dv.KnockupDuration)
                        T.slow(e, -D.W.dv.SlowAmount, D.W.dv.GroundingDuration)
                        T.vfx("Poppy_W_tar", { follow = e, height = T.midHeight(e) })
                        T.play("sfx_Poppy_PoppyWKnockUp_OnBuffActivate", 0.8)
                        T.vo("vo_Poppy_Spell3DWHit", 0.4)
                    end
                end
                if w.left <= 0 then
                    p.wZone = nil
                    T.vfx("Poppy_W_Zone_death", { pos = player.Position })
                    T.play("sfx_Poppy_PoppyWZone_OnBuffDeactivate", 0.6)
                end
            end
            local c = p.carry
            if c then
                local e = c.e
                local step = math.min(T.lu(D.E.dv.DashSpeed) / 30, c.left)
                local ahead = e.Position + c.dir * (step + (e.Size or 10))
                local stop = not T.validTarget(e)
                if not stop and PP.wallAt(ahead) then
                    stop = true
                    T.damage(player, e, T.calc(D.E, "TackleDamage", c.rank), "physical")
                    T.stun(e, T.val(D.E.dv.StunDuration, c.rank))
                    T.vfx("Poppy_E_tar_stun", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Poppy_PoppyE_stun", 1)
                    T.vo("vo_Poppy_Spell3DEStun", 0.5)
                elseif not stop and not c.boss then
                    e.Position = e.Position + c.dir * step
                    e.Velocity = Vector(0, 0)
                    player.Position = e.Position - c.dir * (e.Size + player.Size)
                    c.left = c.left - step
                elseif not stop then   -- a boss isn't carried: look for a wall behind it
                    local wall = false
                    for d = 20, T.lu(D.E.dv.MaxEnemyPushbackDistance), 20 do
                        if PP.wallAt(e.Position + c.dir * d) then wall = true; break end
                    end
                    if wall then   -- slam it into that wall's stun
                        T.damage(player, e, T.calc(D.E, "TackleDamage", c.rank), "physical")
                        T.stun(e, T.val(D.E.dv.StunDuration, c.rank))
                        T.vfx("Poppy_E_tar_stun", { follow = e, height = T.midHeight(e) })
                        T.play("sfx_Poppy_PoppyE_stun", 1)
                        stop = true
                    end
                end
                if stop or c.left <= 0 then p.carry = nil end
            end
            local h = p.rHold
            if h then
                h.f = h.f + 1
                if h.f == T.frames(D.R.dv.ChargeMin + D.R.dv.GrowTime) then T.play("sfx_Poppy_PoppyR_fullcharge", 0.8) end
                if not Input.IsButtonPressed(T.KEYS.R, player.ControllerIndex) then PP.rRelease(player)
                elseif h.f >= T.frames(D.R.dv.ChannelMaxDuration) then   -- never let go: cancelled
                    p.rHold = nil
                    T.vfxStop(h.fx)
                    T.state().s.R.cd = T.frames(D.R.dv.CancelCDRefund)
                    T.recache()
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            if p.buckler then T.vfxStop(p.buckler.fx); p.buckler = nil end
            p.qZones, p.carry, p.wZone, p.rHold = {}, nil, nil, nil
        end,
    },
}) D = kit.def
