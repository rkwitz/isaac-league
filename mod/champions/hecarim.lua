-- Hecarim. Numbers from ../reference/league/hecarim (scripts/champ_info.py hecarim), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local HE = {}
HE.P_RATIO = { 0.12, 0.14, 0.16, 0.18, 0.2, 0.22, 0.24 }   -- wiki/bin: 12% +2% at 3/6/9/12/15/18
HE.Q_DECAY = 1                                    -- wiki: stacks fall off one a second once they expire
HE.W_RADIUS = 525                                 -- wiki: 525
HE.E_RANGE_MIN, HE.E_RANGE_MAX = 50, 250          -- wiki: +50 to +250 attack range by distance travelled
HE.E_STUN, HE.E_LUNGE = 0.25, 1600                -- wiki: 0.25 s stun; lunge speed a guess
HE.R_MIN, HE.R_RIDERS = 300, 1510                 -- wiki: 300-1000; riders travel 1510
HE.R_FORM = { { 0, 0 }, { -145, 100 }, { -145, -100 }, { -290, 200 }, { -290, -200 } }   -- wiki: the arrow of riders

-- bonus move speed in League units: buffs plus Devastating Charge's
function HE.eMs(T)
    local e = T.state().p.e
    if not e then return 0 end
    local dv = D.E.dv
    return dv.MinMoveSpeed + (dv.MaxMoveSpeed - dv.MinMoveSpeed) * math.min(1, e.t / T.frames(dv.TimeToMaxMoveSpeed))
end
function HE.bonusMs(T) return D.base.ms * (T.bonusMs() + HE.eMs(T)) end
function HE.ratio(T) return HE.P_RATIO[math.min(7, 1 + math.floor(T.level() / 3))] end

-- Devastating Charge's 0-1 charge: distance travelled since cast, out of 1200
function HE.charge(T)
    local e = T.state().p.e
    return e and math.min(1, e.dist / D.E.dv.DistanceToMaxDamage) or 0
end

local kit = T.define("hecarim", {
    base = { hp = 625, hpLvl = 106, regen = 7, regenLvl = 0.75, ad = 66, adLvl = 3.7, armor = 32, armorLvl = 5.45, mr = 32, mrLvl = 2.05, ms = 345, range = 175, as = 0.67, asLvl = 0.025, windupOffset = -0.05 },
    mana = { 280, 40, 1.4, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "hecarim_idle1", run = "hecarim_run", death = "hecarim_death", runSpeed = 399.5,   -- the run clip's own speed (feet) x skin scale
        len = {
            hecarim_attack1 = 2.03, hecarim_attack2 = 2.03, hecarim_channel = 1.03, hecarim_channel_windup = 1.03,
            hecarim_crit = 2.03, hecarim_dance = 8.13, hecarim_death = 3.9, hecarim_idle1 = 11.73,
            hecarim_idle3 = 5.03, hecarim_idle4 = 5.2, hecarim_joke = 4.23, hecarim_laugh = 4.7,
            hecarim_run = 2.03, hecarim_run2 = 2.03, hecarim_run3 = 0.43, hecarim_spell1 = 1.03,
            hecarim_spell2 = 1.6, hecarim_spell3 = 1.1, hecarim_spell3run = 2.03, hecarim_spell4 = 2.03,
            hecarim_spell4b = 0.7, hecarim_spell4windup = 1.03, hecarim_taunt = 5.8, hecarim_turn_0 = 0.6,
            hecarim_turn_l = 0.6, hecarim_turn_r = 0.6,
        },
        impact = { hecarim_attack1 = 12, hecarim_attack2 = 12, hecarim_crit = 12 },   -- castFrame
    },
    attack = {
        anims = { "hecarim_attack1", "hecarim_attack2" }, crit = "hecarim_crit",
        snd = { "sfx_Hecarim_HecarimBasicAttack", "sfx_Hecarim_HecarimBasicAttack2" },
        critHit = "Hecarim_BA_CritAttack_tar",
    },
    greet = "vo_Hecarim_Move2DStandard",
    killVo = "vo_Hecarim_Laugh3DGeneral",
    -- Warpath: bonus AD equal to 12-24% (by level) of his bonus move speed
    passive = {
        name = "Warpath",
        calc = {
            BonusAD = function(T, v, c) return HE.ratio(T) * HE.bonusMs(T) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Rampage: Damage physical within 375; a hit gives a stack (8 s, up to 3): each takes 0.75 s off the cooldown and
    -- adds RampageBonusDamagePerc% damage (League's 60% to minions skipped: Isaac's enemies count as monsters)
    Q = {
        name = "Rampage", spell = "HecarimRapidSlash",
        kind = "self",
        cd = 4, cost = { 28, 26, 24, 22, 20, 20 }, anim = "hecarim_spell2", radius = 375,
        vfx = { hit = "Hecarim_Q_tar", cast = "Hecarim_Q_Cas" },
        dv = { BaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, MinionDamageRatio = 0.6, RampageBonusRatio = 3, RampageDuration = 6, RampageCooldownReduction = 0.75, BaseDamageBonusAD = 0.9, MaxStacks = 3, BuffDuration = 8, Effect2Amount = 3, Effect3Amount = 1, Effect4Amount = 3, Effect5Amount = 60, Effect6Amount = 8 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + v("BaseDamageBonusAD") * T.bonusAd() end,
            MinionDamage = function(T, v, c) return (c("Damage")) * (v("MinionDamageRatio")) end,
            RampageBonusDamagePerc = function(T, v, c) return v("RampageBonusRatio") + 0.03 * T.bonusAd() end,
        },
        dmg = { calc = "Damage", type = "physical" },
        snd = { cast = "sfx_Hecarim_HecarimRapidSlash_OnCast", mis = false, hit = "sfx_Hecarim_HecarimRapidSlash_hit" },
        vo = "vo_Hecarim_HecarimRapidSlash_cast3D",
        fire = function(T, ctx)
            local sp, player, p = ctx.sp, ctx.player, T.state().p
            local mult = 1 + p.qStacks * T.calc(sp, "RampageBonusDamagePerc", ctx.rank) / 100
            local hit = false
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.radius))) do
                if not e.isGrid then T.hit(ctx, e, mult); hit = true end
            end
            if not hit then return end
            p.qStacks = math.min(sp.dv.MaxStacks, p.qStacks + 1)
            p.qLeft = T.frames(sp.dv.BuffDuration)
            if not p.qFx then p.qFx = T.vfx("Hecarim_Q_buf", { model = true, track = 1e6 }) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Spirit of Dread: 4 s around him (525): TotalDamage magic over the duration (a tick every 0.5 s), ResistAmount
    -- armor and MR, and he heals 25% of all damage he deals to enemies inside (at most MinionHealCap from non-champions)
    W = {
        name = "Spirit of Dread", spell = "HecarimW",
        kind = "self",
        cd = 14, cost = { 50, 55, 60, 65, 70, 70 }, radius = HE.W_RADIUS,
        vfx = { cast = "Hecarim_W_cas" },
        dv = { NonSelfLeechRatio = 0.5, DamageLeechPerc = 25, Damage = { 40, 80, 120, 160, 200, 240, 280 }, BuffDuration = 4, TickTime = 0.5, MinionHealCap = { 90, 120, 150, 180, 210, 240, 270 }, ResistAmount = { 0, 5, 10, 15, 20, 25, 30 }, HealBonusADRatio = 0.02, APRatio = 0.8 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + v("APRatio") * T.ap() end,
            LeechAmount = function(T, v, c) return v("DamageLeechPerc") end,
            AllyTooltipLeachValue = function(T, v, c) return (c("LeechAmount")) * (v("NonSelfLeechRatio")) end,
        },
        snd = { cast = "sfx_Hecarim_HecarimW_OnCast", mis = false, hit = false },
        vo = "vo_Hecarim_HecarimW_cast3D",
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            local secs = sp.dv.BuffDuration
            local res = T.val(sp.dv.ResistAmount, r)
            if p.w then T.vfxStop(p.w.fx) end
            p.w = { ctx = ctx, rank = r, left = T.frames(secs), tick = 0, healed = 0,
                    per = T.calc(sp, "TotalDamage", r) * sp.dv.TickTime / secs,
                    fx = T.vfx("Hecarim_W_AoE", { model = true, track = secs }) }
            T.vfx("Hecarim_W_heal_buf", { model = true, track = secs })
            T.buff("W", { armor = res, mr = res, seconds = secs })
            T.play("sfx_Hecarim_HecarimW_OnBuffActivate", 0.7)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Devastating Charge: 4 s ghosted, 25% move speed rising to 65% over 2.5 s; his next attack (+50 to +250 range)
    -- lunges to the target for MinDamage to MaxDamage more, knocking it back 150-350 and stunning 0.25 s, all scaling
    -- with the distance he travelled (full at 1200)
    E = {
        name = "Devastating Charge", spell = "HecarimRamp",
        kind = "self",
        cd = { 20, 20, 19, 18, 17, 16, 15 }, cost = 60,
        dv = { MinMoveSpeed = 0.25, MaxMoveSpeed = 0.65, MinBaseDamage = { 15, 30, 45, 60, 75, 90, 105 }, BonusADRatio = 0.5, MaxBaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, MinKnockback = 150, MaxKnockback = 350, Duration = 4, DistanceToMaxDamage = 1200, TimeToMaxMoveSpeed = 2.5, Effect1Amount = 150, Effect2Amount = 350, Effect3Amount = { 0, 60, 90, 120, 150, 180, 180 }, Effect4Amount = { 0, 30, 45, 60, 75, 90, 90 }, Effect5Amount = 4, Effect6Amount = 0.65, Effect7Amount = 1200, Effect8Amount = 0.25, Effect9Amount = 2.5 },
        calc = {
            MinDamage = function(T, v, c) return v("MinBaseDamage") + v("BonusADRatio") * T.bonusAd() end,
            MaxDamage = function(T, v, c) return (c("MinDamage")) * (2) end,
        },
        snd = { cast = "sfx_Hecarim_HecarimRamp_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, p, player = ctx.sp, T.state().p, ctx.player
            if p.e then for _, f in ipairs(p.e.fx) do T.vfxStop(f) end end
            p.e = { rank = ctx.rank, left = T.frames(sp.dv.Duration), t = 0, dist = 0, last = player.Position,
                    fx = { T.vfx("Hecarim_E_buf", { model = true, track = sp.dv.Duration }), T.vfx("Hecarim_E_speed_buf", { model = true, track = sp.dv.Duration }),
                           T.vfx("Hecarim_E_weapon_buf", { model = true, track = sp.dv.Duration }) } }
            T.play("sfx_Hecarim_HecarimRamp_buffactivate", 0.7)
            T.play("sfx_Hecarim_HecarimRampSpeed_buffactivate", 0.6)
            T.resetAttack()
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Onslaught of Shadows: he charges (1100) to a point 300-1000 away while 5 spectral riders sweep 1510 forward in an
    -- arrow (DamageDone magic, once per enemy; he deals none himself); landing fears within 300 for 0.75-1.5 s by distance
    R = {
        name = "Onslaught of Shadows", spell = "HecarimUlt",
        kind = "circle",
        cd = { 0, 140, 120, 100, 100, 100, 0 }, cost = { 100, 100, 100, 100, 100, 0 }, anim = "hecarim_spell4", range = 1000, minRange = HE.R_MIN, radius = 300, width = 200, speed = 1200,
        vfx = { mis = "Hecarim_R_mis", hit = "Hecarim_R_tar" },
        dv = { BaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, FearDurationMin = 0.75, FearDurationMax = 1.5, APRatio = 1, DashSpeed = 1100, MaxDashRange = 1000, RangeForMaxFearDuration = 950, Effect1Amount = { 0, 150, 250, 350, 0, 0, 0 }, Effect2Amount = 0.75, Effect3Amount = 1.5, Effect4Amount = 1100, Effect5Amount = 1000, Effect6Amount = 950 },
        calc = {
            DamageDone = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "DamageDone", type = "magic" },
        snd = { cast = "sfx_Hecarim_HecarimUlt_OnCast", mis = "sfx_Hecarim_HecarimUltMissile_OnMissileLaunch", hit = "sfx_Hecarim_HecarimUltCharge_hit" },
        vo = "vo_Hecarim_HecarimUlt_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local to = ctx.point
            local dist = to:Distance(player.Position) / T.lu(1)
            local dir = ctx.dir
            local side = Vector(-dir.Y, dir.X)
            ctx.hits = {}
            for _, f in ipairs(HE.R_FORM) do
                local from = player.Position + dir * T.lu(f[1]) + side * T.lu(f[2])
                T.launch(ctx, { from = from, dir = dir, range = HE.R_RIDERS, speed = sp.speed, width = sp.width, pierce = true, height = 0 })
            end
            T.play("sfx_Hecarim_HecarimUltSound_OnBuffActivate", 0.7)
            local hooves = T.vfx("Hecarim_R_Hooves", { model = true, track = 2 })
            T.dash(ctx, to, sp.dv.DashSpeed, { onEnd = function(T, c, pos)
                T.vfxStop(hooves)
                T.vfx("Hecarim_R_impact", { pos = pos })
                local f = math.min(1, dist / sp.dv.RangeForMaxFearDuration)
                local fear = sp.dv.FearDurationMin + (sp.dv.FearDurationMax - sp.dv.FearDurationMin) * f
                for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.radius))) do
                    if not e.isGrid then T.fear(e, fear) end
                end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { qStacks = 0, qLeft = 0, msSeen = 0 } end,
        adBonus = function(T) return HE.ratio(T) * HE.bonusMs(T) end,
        ghost = function(T) return T.state().p.e ~= nil end,
        speedMult = function(T) return 1 + HE.eMs(T) end,
        range = function(T, player, r)
            if not T.state().p.e then return r end
            return r + HE.E_RANGE_MIN + (HE.E_RANGE_MAX - HE.E_RANGE_MIN) * HE.charge(T)
        end,
        onCast = function(T, ctx)
            if ctx.key ~= "Q" then return end
            local st = T.state().s.Q
            st.cd = math.max(1, st.cd - T.frames(D.Q.dv.RampageCooldownReduction) * T.state().p.qStacks)
        end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            if p.e and not t.isGrid then
                p.lunge = { t = t }
                return "hecarim_attack1", "sfx_Hecarim_HecarimRampAttack"
            end
        end,
        dealing = function(T, e, dmg)
            local w = T.state().p.w
            if w and dmg and dmg > 0 and not e.isGrid and e.Position:Distance(Isaac.GetPlayer(0).Position) <= T.lu(HE.W_RADIUS) then
                local amt = dmg * D.W.dv.DamageLeechPerc / 100
                if not T.isChampion(e) then
                    amt = math.max(0, math.min(amt, T.val(D.W.dv.MinionHealCap, w.rank) - w.healed))
                    w.healed = w.healed + amt
                end
                if amt > 0 then T.heal(Isaac.GetPlayer(0), amt) end
            end
            return dmg
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            local e = p.e
            p.lunge = nil
            if not e then return end
            local f = HE.charge(T)
            for _, fx in ipairs(e.fx) do T.vfxStop(fx) end
            p.e = nil
            T.recache()
            if t.isGrid or not T.validTarget(t) then return end
            local dv = D.E.dv
            local lo, hi = T.calc(D.E, "MinDamage", e.rank), T.calc(D.E, "MaxDamage", e.rank)
            T.damage(player, t, lo + (hi - lo) * f, "physical")
            T.vfx("Hecarim_E_tar", { follow = t, height = T.midHeight(t) })
            if T.validTarget(t) then
                T.knockback(t, player.Position, dv.MinKnockback + (dv.MaxKnockback - dv.MinKnockback) * f)
                T.stun(t, HE.E_STUN)
            end
        end,
        tick = function(T, player)
            local p = T.state().p
            local ms = HE.bonusMs(T)
            if math.abs(ms - p.msSeen) > 5 then p.msSeen = ms; T.recache() end
            if p.qStacks > 0 then
                p.qLeft = p.qLeft - 1
                if p.qLeft <= 0 then
                    p.qStacks = p.qStacks - 1
                    p.qLeft = T.frames(HE.Q_DECAY)
                    if p.qStacks <= 0 then T.vfxStop(p.qFx); p.qFx = nil end
                end
            end
            local w = p.w
            if w then
                w.left = w.left - 1
                w.tick = w.tick + 1
                if w.tick >= T.frames(D.W.dv.TickTime) then
                    w.tick = 0
                    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(HE.W_RADIUS))) do
                        if not e.isGrid then
                            T.damage(player, e, w.per, "magic")
                            T.vfx("Hecarim_W_debuff_01", { follow = e, height = T.midHeight(e) })
                        end
                    end
                end
                if w.left <= 0 then
                    p.w = nil
                    T.play("sfx_Hecarim_HecarimW_OnBuffDeactivate", 0.6)
                end
            end
            local e = p.e
            if e then
                e.t = e.t + 1
                e.left = e.left - 1
                e.dist = e.dist + player.Position:Distance(e.last) / T.lu(1)
                e.last = player.Position
                if e.t % 10 == 0 then T.recache() end
                if e.left <= 0 then
                    for _, fx in ipairs(e.fx) do T.vfxStop(fx) end
                    p.e, p.lunge = nil, nil
                    T.recache()
                end
            end
            local l = p.lunge
            if l then   -- the empowered attack carries him to the target
                if not T.validTarget(l.t) then p.lunge = nil
                else
                    local d = l.t.Position - player.Position
                    local gap = d:Length() - l.t.Size - player.Size - 4
                    if gap > 0 then player.Position = player.Position + d:Resized(math.min(gap, T.perFrame(HE.E_LUNGE))) end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.w, p.lunge = nil, nil
            if p.e then for _, f in ipairs(p.e.fx) do T.vfxStop(f) end; p.e = nil end
            T.recache()
        end,
    },
}) D = kit.def
