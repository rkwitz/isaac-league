-- Rammus. Numbers from ../reference/league/rammus (scripts/champ_info.py rammus), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local RAM = {}
-- Powerball ends: by hitting someone, recasting or running out; the cooldown starts then
function RAM.endBall(hit)
    local p = T.state().p
    local b = p.ball
    if not b then return end
    p.ball = nil
    T.state().s.Q.recast = nil
    T.startCd("Q")
    T.vfxStop(b.fx)
    T.play("sfx_Rammus_PowerBall_buffdeactivate", 0.8)
    T.recache()
end
function RAM.endCurl()
    local p = T.state().p
    if not p.curl then return end
    p.curl = nil
    T.endBuff("W")
    T.state().s.W.recast = nil
    T.startCd("W")
    T.vfxStop(p.wFx); p.wFx = nil
    T.play("sfx_Rammus_DefensiveBallCurl_OnBuffDeactivate", 0.8)
    T.recache()
end

local kit = T.define("rammus", {
    base = { hp = 645, hpLvl = 100, regen = 8, regenLvl = 0.55, ad = 65, adLvl = 2.75, armor = 35, armorLvl = 4.5, mr = 32, mrLvl = 2.05, ms = 335, range = 125, as = 0.7, asLvl = 0.0221, windupOffset = -0.0708 },
    mana = { 310, 33, 1.57, 0.1 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "rammus_idle1", run = "rammus_run", death = "rammus_death", runSpeed = 335,   -- TODO runSpeed: feet not found, base MS used
        len = {
            rammus_attack1 = 1, rammus_attack2 = 1, rammus_channel = 1.03, rammus_channel_windup = 1.03,
            rammus_crit = 1, rammus_dance = 3.03, rammus_death = 1.2, rammus_idle1 = 2.03,
            rammus_idle2 = 3.7, rammus_laugh = 2.53, rammus_run = 0.97, rammus_spell1_windup = 0.7,
            rammus_spell3 = 1, rammus_spell4 = 0.87, rammus_taunt = 2.5, spell4_jump = 2.03,
        },
        impact = { rammus_attack1 = 11, rammus_attack2 = 11, rammus_crit = 11 },   -- castFrame
    },
    attack = {
        anims = { "rammus_attack1", "rammus_attack2" }, crit = "rammus_crit",
        snd = { "sfx_Rammus_RammusBasicAttack", "sfx_Rammus_RammusBasicAttack2" },
        hit = "Rammus_BA_tar", critHit = "Rammus_BA_tar_crit_01",
    },
    greet = "vo_Rammus_Move2DStandard",
    killVo = "vo_Rammus_Laugh3DGeneral",
    -- Spiked Shell: bonus AD of 15% of his armor and 15% of his magic resist
    passive = {
        name = "Spiked Shell",
        dv = { ArmorRatio = 0.15, MagicResistRatio = 0.15, BaseDamage = 10 },
        calc = {
            TotalDamage = function(T, v, c) return v("ArmorRatio") * T.armor() + v("MagicResistRatio") * T.mr() end,
        },
        tip = "Rammus gains {TotalDamage} Attack Damage.",
    },
    -- Powerball: up to 6 s rolling, gaining MinimumMoveSpeed per second (no attacking); the first enemy within 75 of him
    -- stops it: damage, a 125 knockback, a 0.35 s stun and a 1 s slow on everything within 250. Recast after 1 s ends it.
    Q = {
        name = "Powerball", spell = "PowerBall",
        kind = "self", cdAfter = true,
        cd = { 12, 12, 10.5, 9, 7.5, 6, 6 }, cost = 60, anim = "rammus_spell1_windup", radius = 250,
        dv = { QBaseDamage = { 40, 80, 120, 160, 200, 240, 280 }, MSMultiplier = 1, APRatio = 1, RollDuration = 6, StunDuration = 0.35, KnockbackDistance = 125, HeightVariable = 25, SelfStunTiming = 0.25, SlowPercent = { 30, 40, 50, 60, 70, 80, 90 }, SlowDuration = 1, CollisionRadius = 75, RecastAfter = 1 },
        calc = {
            PowerBallDamage = function(T, v, c) return v("QBaseDamage") + v("APRatio") * T.ap() end,
            MinimumMoveSpeed = function(T, v, c) return (T.byLevel(0.25, 0.391)) * (v("MSMultiplier")) end,
            MaximumMoveSpeed = function(T, v, c) return (c("MinimumMoveSpeed")) * (v("RollDuration")) end,
        },
        pct = { MinimumMoveSpeed = true, MaximumMoveSpeed = true },
        snd = { cast = "sfx_Rammus_PowerBall_OnBuffActivate", mis = false, hit = false },
        fire = function(T, ctx)
            local p = T.state().p
            RAM.endCurl()
            p.ball = { ctx = ctx, t = 0, fx = T.vfx("Rammus_PB_buff", { model = true, track = ctx.sp.dv.RollDuration + 0.2 }) }
            T.state().s.Q.recast = { left = T.frames(ctx.sp.dv.RollDuration) + 2 }
            T.recache()
        end,
        recast = function(T, rc)
            local b = T.state().p.ball
            if not b or b.t < T.frames(D.Q.dv.RecastAfter) then return false end
            RAM.endBall()
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Defensive Ball Curl: 7 s of bonus armor and MR (flat + a share of his own), and whatever hits him takes
    -- ReturnDamageCalc; recast after 1 s ends it, and Powerball cancels it
    W = {
        name = "Defensive Ball Curl", spell = "DefensiveBallCurl",
        kind = "self", cdAfter = true,
        cd = 7, cost = 40, cast = 0.25, anim = "rammus_spell3",
        dv = { BonusArmorPercent = { 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55 }, BonusMRPercent = { 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55 }, FlatBonusArmor = { 20, 25, 30, 35, 40, 45, 50 }, FlatBonusMR = { 15, 20, 25, 30, 35, 40, 45 }, BuffDuration = 7, DamageArmorRatio = 0.1, DamageMRRatio = 0.1, FlatDamageReturn = 15, RecastAfter = 1 },
        calc = {
            ReturnDamageCalc = function(T, v, c) return v("FlatDamageReturn") + v("DamageArmorRatio") * T.armor() + v("DamageMRRatio") * T.mr() end,
            BonusArmorTooltip = function(T, v, c) return v("FlatBonusArmor") + v("BonusArmorPercent") * T.armor() end,
            BonusMRTooltip = function(T, v, c) return v("FlatBonusMR") + v("BonusMRPercent") * T.mr() end,
        },
        snd = { cast = "sfx_Rammus_DefensiveBallCurl_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            local secs = sp.dv.BuffDuration
            local armor, mr = T.calc(sp, "BonusArmorTooltip", r), T.calc(sp, "BonusMRTooltip", r)
            T.buff("W", { armor = armor, mr = mr, seconds = secs })
            p.curl = { left = T.frames(secs), t = 0, rank = r }
            T.vfxStop(p.wFx); p.wFx = T.vfx("Rammus_W_buf_01", { model = true, track = secs })
            T.play("sfx_Rammus_DefensiveBallCurl_OnBuffActivate", 0.8)
            T.state().s.W.recast = { left = T.frames(secs) + 2 }
            T.recache()
        end,
        recast = function(T, rc)
            local c = T.state().p.curl
            if not c or c.t < T.frames(D.W.dv.RecastAfter) then return false end
            RAM.endCurl()
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Frenzying Taunt: an enemy within 325 is Taunted (it walks at him and its shots miss) and, being a monster,
    -- takes MonsterDamageCalc
    E = {
        name = "Frenzying Taunt", spell = "PuncturingTaunt",
        kind = "target",
        cd = 12, cost = 50, cast = 0.25, anim = "rammus_taunt", range = 325,
        dv = { Duration = { 1, 1.2, 1.4, 1.6, 1.8, 2, 2.2 }, MonsterDamage = { 60, 80, 100, 120, 140, 160, 180 }, APRatio = 0.7 },
        calc = {
            MonsterDamageCalc = function(T, v, c) return v("MonsterDamage") + v("APRatio") * T.ap() end,
        },
        snd = { cast = "sfx_Rammus_PuncturingTaunt_OnCast", mis = false, hit = false },
        canCast = function(T, ctx) return T.state().p.ball == nil end,
        fire = function(T, ctx)
            local sp, r, t = ctx.sp, ctx.rank, ctx.target
            if not T.validTarget(t) then return end
            local secs = T.calc(sp, "Duration", r)
            T.damage(ctx.player, t, T.calc(sp, "MonsterDamageCalc", r), "magic")
            T.state().p.taunt[GetPtrHash(t)] = { e = t, left = T.frames(secs) }
            T.vfx("Rammus_E_Beam", { follow = t, target = ctx.player, height = T.midHeight(t), track = secs })
            T.vfx("Rammus_E_Buf", { follow = t, height = T.midHeight(t) * 2, track = secs })
            T.play("sfx_Rammus_PuncturingTaunt_OnHit", 0.9)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Soaring Slam: leaps to a point (800, or 150% of his move speed if farther; 900-2000 speed), then damage and a slow
    -- within 400 and 3 aftershocks over 3.5 s re-slowing; from Powerball the centre (200) is knocked up 0.75 s and takes
    -- Powerball's damage too
    R = {
        name = "Soaring Slam", spell = "Tremors2",
        kind = "custom",
        cd = { 120, 120, 105, 90, 90, 90, 90 }, cost = 100, anim = "spell4_jump", radius = 400,
        dv = { SlowDuration = 1.5, SlowAmount = { 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8 }, TurretDamageModifier = 2, InitialDamage = { 50, 150, 250, 350, 450, 550, 650 }, NumberOfPulses = 3, BuffDuration = 3.5, BaseCastRange = 800, TremorsAoERange = 400, TremorsKnockupRange = 200, KnockupDuration = 0.75, DashRangeGrowth = 1.5, MaxRangeForDmgGrowth = 1700, DashSpeedGrowth = 1.1, MinDashSpeed = 900, MaxDashSpeed = 2000, APRatio = 0.6 },
        calc = {
            InitialDamageCalc = function(T, v, c) return v("InitialDamage") + v("APRatio") * T.ap() end,
            MaxSlow = function(T, v, c) return ((v("SlowAmount")) * (100)) * (v("NumberOfPulses")) end,
        },
        snd = { cast = "sfx_Rammus_Tremors2_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, player, p = ctx.sp, ctx.rank, ctx.player, T.state().p
            local far = math.max(sp.dv.BaseCastRange, sp.dv.DashRangeGrowth * T.ms() * (p.ball and (1 + T.calc(D.Q, "MaximumMoveSpeed", T.rank("Q"))) or 1))
            local d = ctx.aim - player.Position
            if d:Length() > T.lu(far) then d = d:Resized(T.lu(far)) end
            local to = Game():GetRoom():FindFreeTilePosition(player.Position + d, 0)
            local dist = player.Position:Distance(to) / T.lu(1)
            local speed = math.min(sp.dv.MaxDashSpeed, math.max(sp.dv.MinDashSpeed, dist * sp.dv.DashSpeedGrowth))
            local fromBall = p.ball ~= nil
            if fromBall then RAM.endBall() end
            T.vfx(fromBall and "Rammus_R_PBLandPositionIndicator" or "Rammus_R_LandPositionIndicator", { pos = to, track = dist / speed })
            T.vfx("Rammus_R_dash_trail", { model = true, track = dist / speed })
            T.dash(ctx, to, speed, { onEnd = function(T, c, pos)
                c.hits = {}
                T.vfx("Rammus_R_AOE_1", { pos = pos })
                T.play("sfx_Rammus_Tremors2_land", 1)
                local rad = T.lu(sp.dv.TremorsAoERange)
                for _, e in ipairs(T.enemiesNear(pos, rad)) do
                    T.hit(c, e, 1, { dmg = { calc = "InitialDamageCalc", type = "magic" } })
                    if not e.isGrid then
                        T.slow(e, T.calc(sp, "SlowAmount", r), sp.dv.SlowDuration)
                        T.vfx("Rammus_R_Tremors_Hit", { follow = e, height = T.midHeight(e) })
                        if fromBall and e.Position:Distance(pos) <= T.lu(sp.dv.TremorsKnockupRange) + e.Size then
                            T.damage(c.player, e, T.calc(D.Q, "PowerBallDamage", math.max(1, T.rank("Q"))), "magic")
                            T.applyCc(e, { knockup = sp.dv.KnockupDuration }, r, pos)
                            T.play("sfx_Rammus_RammusRKnockup_hit", 0.8)
                        end
                    end
                end
                T.play("sfx_Rammus_Tremors2_buffactivate", 0.8)
                T.zone(c, pos, { radius = sp.dv.TremorsAoERange, seconds = sp.dv.BuffDuration,
                    every = sp.dv.BuffDuration / sp.dv.NumberOfPulses, spec = false,
                    onTick = function(T, cc, z)
                        T.vfx("Rammus_R_TremorAftershocks", { pos = z.pos })
                        for _, e in ipairs(T.enemiesNear(z.pos, rad)) do
                            if not e.isGrid then T.slow(e, T.calc(sp, "SlowAmount", r), sp.dv.SlowDuration) end
                        end
                    end })
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { taunt = {} } end,
        adBonus = function(T) return T.calc(D.passive, "TotalDamage", 1) end,
        speedMult = function(T)
            local b = T.state().p.ball
            if not b then return 1 end
            local per = T.calc(D.Q, "MinimumMoveSpeed", b.ctx.rank)
            return 1 + math.min(per * D.Q.dv.RollDuration, per * math.max(1, b.t / T.FPS))
        end,
        noAttack = function(T) return T.state().p.ball ~= nil end,
        pose = function(T)
            if T.state().p.ball then return "rammus_spell1_windup", 0.69 end   -- curled up, rolling
        end,
        -- Defensive Ball Curl hurts whatever hits him; a Taunted monster's shots miss
        mitigate = function(T, player, dmg, flags, source)
            local p = T.state().p
            local src = source and source.Entity
            if src and src.SpawnerEntity then src = src.SpawnerEntity end
            if p.curl and src and src:IsEnemy() and src:Exists() then
                T.damage(player, src, T.calc(D.W, "ReturnDamageCalc", p.curl.rank), "magic")
                T.vfx("Rammus_W_RAA_tar_01", { follow = src, height = T.midHeight(src) })
            end
            return dmg
        end,
        ignoreHit = function(T, player, amount, flags, source)
            local src = source and source.Entity
            local sp = src and src.SpawnerEntity
            return sp ~= nil and T.state().p.taunt[GetPtrHash(sp)] ~= nil
        end,
        tick = function(T, player)
            local p = T.state().p
            local b = p.ball
            if b then
                b.t = b.t + 1
                if b.t % 10 == 0 then T.recache() end
                local hit
                for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.Q.dv.CollisionRadius) + player.Size)) do
                    if not e.isGrid then hit = e; break end
                end
                if hit then
                    local ctx, r = b.ctx, b.ctx.rank
                    ctx.hits = {}
                    T.vfx("Rammus_Q_AOE", { model = true })
                    T.play("sfx_Rammus_PowerBall_hit", 1)
                    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.Q.radius))) do
                        T.hit(ctx, e, 1, { dmg = { calc = "PowerBallDamage", type = "magic" } })
                        if not e.isGrid then
                            T.knockback(e, player.Position, D.Q.dv.KnockbackDistance)
                            T.stun(e, D.Q.dv.StunDuration)
                            T.slow(e, T.calc(D.Q, "SlowPercent", r) / 100, D.Q.dv.SlowDuration)
                            T.vfx("Rammus_Q_tar_01", { follow = e, height = T.midHeight(e) })
                        end
                    end
                    T.vfx("Rammus_Q_stop_01", { model = true })
                    RAM.endBall()
                elseif b.t >= T.frames(D.Q.dv.RollDuration) then
                    RAM.endBall()
                end
            end
            local c = p.curl
            if c then
                c.t = c.t + 1
                if c.t >= c.left then RAM.endCurl() end
            end
            for h, tt in pairs(p.taunt) do
                tt.left = tt.left - 1
                if tt.left <= 0 or not T.validTarget(tt.e) then p.taunt[h] = nil
                elseif not tt.e:IsBoss() then
                    local d = player.Position - tt.e.Position
                    if d:Length() > 1 then tt.e.Velocity = d:Resized(math.max(2, tt.e.Velocity:Length())) end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.taunt = {}
            if p.ball then T.vfxStop(p.ball.fx); p.ball = nil; T.state().s.Q.recast = nil; T.startCd("Q") end
            p.wFx = nil
        end,
    },
})
D = kit.def
