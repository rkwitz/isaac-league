-- Urgot. Numbers from ../reference/league/urgot (scripts/champ_info.py urgot), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local UR = {}
UR.LEG_ARC, UR.LEG_RANGE = 60, 700                       -- wiki: each leg's shotgun is a 60 degree cone, 700
UR.Q_FLY, UR.Q_FUSE = 0.2, 0.3                           -- UrgotQMissile mTravelTime; wiki: bursts 0.3 s after landing
UR.W_RANGE, UR.W_SPEED, UR.W_MS, UR.W_RECAST = 490, 2500, 125, 0.5   -- wiki: Purge 490, bolts 2500, -125 move speed
UR.MARK = 5                                              -- wiki: the mark from his other abilities lasts 5 s
UR.E_RANGE, UR.E_PASS_STUN, UR.E_THROW_DELAY = 475, 1, 0.25   -- wiki: 475; passed through: stunned 1 s; thrown after 0.25 s
UR.R_SPEED, UR.R_W = 3200, 80                            -- UrgotR missile

-- Echoing Flames: six legs fixed to the ground under him (the body turns, the legs never do), each 60 degrees of the
-- compass; an attack or Purge shot on a target fires the leg facing it, unless that leg is cooling down: a 700
-- cone dealing ADDamage plus PercentHPRatio of max health (capped at MonsterCap against non-champions)
function UR.leg(T, player, t)
    if t.isGrid or not T.validTarget(t) then return end
    local p = T.state().p
    local rel = t.Position - player.Position
    if rel:Length() > T.lu(UR.LEG_RANGE) then return end
    local a = (math.deg(math.atan(rel.Y, rel.X)) + 360 + UR.LEG_ARC / 2) % 360
    local i = math.floor(a / UR.LEG_ARC) + 1
    if p.legs[i] > 0 then return end
    local sp = D.passive
    p.legs[i] = T.frames(T.calc(sp, "PerLegCD", 1))
    local dir = rel:Normalized()
    T.vfx("Urgot_P_Explosion", { pos = player.Position + dir * 20, dir = dir, height = 30 })
    T.vfx("Urgot_P_BlastStreamer", { pos = player.Position, dir = dir, height = 30 })
    T.play("sfx_Urgot_UrgotP_cast", 0.8)
    local ad, pct, cap = T.calc(sp, "ADDamage", 1), T.calc(sp, "PercentHPRatio", 1), T.calc(sp, "MonsterCap", 1)
    for _, e in ipairs(T.inCone(player.Position, dir, UR.LEG_RANGE, UR.LEG_ARC)) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, ad, "physical")
            T.maxHpDamage(player, e, pct, "physical", (not T.isChampion(e)) and cap or nil)
            T.vfx("Urgot_P_tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Urgot_UrgotP_hit", 0.6)
        end
    end
end

function UR.tickLegs(T)
    local p = T.state().p
    for i = 1, 6 do
        if p.legs[i] > 0 then
            p.legs[i] = p.legs[i] - 1
            if p.legs[i] == 0 then T.play("sfx_Urgot_UrgotP_ready", 0.3) end
        end
    end
end

-- Purge: three shots a second at the nearest enemy within 490, the marked champion first
function UR.mark(T, e)
    if e.isGrid or not T.validTarget(e) or not T.isChampion(e) then return end
    local p = T.state().p
    if p.mark and p.mark.e ~= e then T.vfxStop(p.mark.fx) end
    if not (p.mark and p.mark.e == e) then
        p.mark = { e = e, fx = T.vfx("Urgot_W_Marker", { follow = e, height = T.midHeight(e) + 40, track = UR.MARK }) }
    end
    p.mark.left = T.frames(UR.MARK)
end

function UR.shoot(T, player)
    local p, sp = T.state().p, D.W
    local t
    if p.mark and T.validTarget(p.mark.e) and p.mark.e.Position:Distance(player.Position) <= T.lu(UR.W_RANGE) + p.mark.e.Size then
        t = p.mark.e
    else
        local best
        for _, e in ipairs(T.enemiesNear(player.Position, T.lu(UR.W_RANGE))) do
            if not e.isGrid and T.validTarget(e) then
                local d = e.Position:Distance(player.Position)
                if not best or d < best then t, best = e, d end
            end
        end
    end
    if not t then return end
    local rank = p.w.rank
    local ctx = { key = "W", sp = {}, rank = rank, player = player, dir = T.dirTo(player.Position, t.Position) }
    T.play("sfx_Urgot_UrgotWMissileExtra_OnMissileLaunch", 0.5)
    if T.frame() % 3 == 0 then T.vfx("Urgot_W_ShellSmoke", { model = true }) end
    T.launch(ctx, { target = t, speed = UR.W_SPEED, height = 70, vfx = "Urgot_W_mis", onArrive = function(T, c, e)
        T.damage(player, e, T.calc(sp, "DamagePerShot", rank), "physical")
        T.vfx("Urgot_W_tar", { follow = e, height = T.midHeight(e) })
        T.play("sfx_Urgot_UrgotWMissile_hit", 0.4)
        if p.mark and p.mark.e == e then p.mark.left = T.frames(UR.MARK) end
        UR.leg(T, player, e)
    end })
end

function UR.endW(T)
    local p = T.state().p
    if not p.w then return end
    T.vfxStop(p.w.fx)
    p.w = nil
    T.state().s.W.recast = nil
    T.play("sfx_Urgot_UrgotW_OnBuffDeactivate", 0.7)
    T.startCd("W")
end

-- Fear Beyond Death: the impaled enemy (4 s) is slowed 1% per 1% missing health (75% at most); below 25% he can
-- recast: it is suppressed and reeled in over 1 s, then executed, fearing enemies within 600 for 1.5 s
function UR.tickR(T, player)
    local p, sp = T.state().p, D.R
    local r = p.r
    if not r then return end
    local e = r.e
    if r.reel then
        r.reel = r.reel - 1
        if T.validTarget(e) then
            T.stun(e, 0.1)
            if not e:IsBoss() then e.Position = r.from + (player.Position - r.from) * (1 - r.reel / r.reelTotal) end
        end
        if r.reel <= 0 then UR.execute(T, player) end
        return
    end
    r.left = r.left - 1
    if not T.validTarget(e) or r.left <= 0 then UR.endR(T); return end
    local hp, max = T.leagueHp(e)
    local missing = max > 0 and (1 - hp / max) or 0
    if T.frame() % 6 == 0 then T.slow(e, math.min(sp.dv.RMoveSpeedMod / 100, missing * sp.dv.RSlowMultiplier), 0.25) end
    local st = T.state().s.R
    if max > 0 and hp / max * 100 < sp.dv.RHealthThreshold and not st.recast then
        st.recast = { left = r.left, text = "R", onExpire = function(T) end }
        r.low = T.vfx("Urgot_R_LowHealthIndicator", { follow = e, height = T.midHeight(e) + 40, track = r.left / T.FPS })
        T.play("sfx_Urgot_R_recast_ready", 0.8)
    end
end

function UR.endR(T)
    local p = T.state().p
    if not p.r then return end
    T.vfxStop(p.r.chain); T.vfxStop(p.r.tag); T.vfxStop(p.r.low)
    p.r = nil
    T.state().s.R.recast = nil
end

function UR.execute(T, player)
    local p, sp = T.state().p, D.R
    local e = p.r.e
    UR.endR(T)
    T.vfx("Urgot_R_crush", { model = true })
    T.play("sfx_Urgot_UrgotRGrind_cast", 0.9)
    if T.validTarget(e) then
        T.vfx("Urgot_R_Grind", { follow = e, height = T.midHeight(e) })
        e:Kill()
        for _, x in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.RFearRadius))) do
            if not x.isGrid and T.validTarget(x) then
                T.fear(x, sp.dv.RFearDuration)
                T.vfx("Urgot_R_Fear", { follow = x, height = T.midHeight(x), track = sp.dv.RFearDuration })
                T.play("sfx_Urgot_UrgotRGrind_fear_hit", 0.5)
            end
        end
    end
end

local kit = T.define("urgot", {
    base = { hp = 655, hpLvl = 102, regen = 7.5, regenLvl = 0.7, ad = 63, adLvl = 4, armor = 36, armorLvl = 5, mr = 32, mrLvl = 2.05, ms = 330, range = 350, as = 0.625, asLvl = 0.0375, windupOffset = -0.15 },
    mana = { 340, 45, 1.45, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "urgot_idle", run = "urgot_run_fwd_offset", death = "urgot_death", runSpeed = 232.2,   -- the run clip's own speed (side feet) x skin scale
        spawn = "urgot_respawn",   -- played in the recall arrival beam
        len = {
            ["test_urgot_counteranim_-135"] = 0.13, ["test_urgot_counteranim_-179"] = 0.17, ["test_urgot_counteranim_-45"] = 0.17, test_urgot_counteranim_135 = 0.13,
            test_urgot_counteranim_179 = 0.17, test_urgot_counteranim_45 = 0.17, urgot_attack1_incombat_bwd = 1.77, urgot_attack1_incombat_fwd = 1.77,
            urgot_attack1_incombat_left = 1.77, urgot_attack1_incombat_right = 1.77, urgot_attack2_bwd = 1.77, urgot_attack2_fwd = 1.77,
            urgot_attack2_left = 1.77, urgot_attack2_right = 1.77, urgot_channel = 0.37, urgot_channel_wndup = 1.53,
            urgot_crit_bwd = 1.77, urgot_crit_fwd = 1.77, urgot_crit_left = 1.77, urgot_crit_right = 1.77,
            urgot_dance_loop = 5.63, urgot_dance_windup = 2.1, urgot_death = 5.7, urgot_idle = 2.03,
            urgot_idle_fidget_01 = 6.03, urgot_idle_fidget_02 = 8.37, urgot_idle_in = 4.03, urgot_joke = 6.83,
            urgot_kneecapdown_loop = 0.07, urgot_kneecapup_loop = 0.07, urgot_knockup = 0.23, urgot_knockup_loop = 1.03,
            urgot_laugh = 3.37, urgot_passive = 0.63, urgot_recall = 8.7, urgot_recall_winddown = 2.3,
            urgot_respawn = 1.37, urgot_run_bwd_offset = 4.43, urgot_run_fwd_offset = 4.43, urgot_run_left_offset = 4.43,
            urgot_run_right_offset = 4.43, urgot_runhaste_bwd_02 = 0.77, urgot_runhaste_fwd_02 = 0.77, urgot_runhaste_left_02 = 0.77,
            urgot_runhaste_right_02 = 0.77, urgot_runslow_bwd = 0.77, urgot_runslow_fwd = 0.77, urgot_runslow_left = 0.77,
            urgot_runslow_right = 0.77, urgot_runvar_bwd = 4.43, urgot_runvar_fwd = 4.43, urgot_runvar_left = 4.43,
            urgot_runvar_right = 4.43, urgot_spell1_bwd = 1.03, urgot_spell1_fwd = 1.03, urgot_spell1_left = 1.03,
            urgot_spell1_right = 1.03, urgot_spell2_cast = 1.03, urgot_spell2_fwd = 0.43, ["urgot_spell2_fwd_-180"] = 0.43,
            urgot_spell2_fwd_180 = 0.43, urgot_spell3 = 0.53, urgot_spell3_bwd = 0.53, urgot_spell3_grabthrow_bwd = 0.87,
            urgot_spell3_grabthrow_fwd = 0.87, urgot_spell3_grabthrow_left = 0.87, urgot_spell3_grabthrow_right = 0.87, urgot_spell3_left = 0.53,
            urgot_spell3_move = 0.3, urgot_spell3_move_bwd = 0.3, urgot_spell3_move_left = 0.3, urgot_spell3_move_right = 0.3,
            urgot_spell3_recovery_bwd = 0.73, urgot_spell3_recovery_fwd = 0.73, urgot_spell3_recovery_left = 0.77, urgot_spell3_recovery_moving = 0.77,
            urgot_spell3_recovery_moving_bwd = 0.77, urgot_spell3_recovery_moving_left = 0.77, urgot_spell3_recovery_moving_right = 0.77, urgot_spell3_recovery_right = 0.73,
            urgot_spell3_right = 0.53, urgot_spell4_additve_intro = 0.7, urgot_spell4_additve_loop = 1.37, urgot_spell4_bwd = 1.53,
            urgot_spell4_execute_laugh = 5.03, urgot_spell4_fwd = 1.53, urgot_spell4_left = 1.53, urgot_stun = 1.7,
            urgot_taunt = 4.8, urgot_trans_attack_to_idle = 1.53, urgot_turn_0 = 0.17, urgot_turnleft_180 = 1.2,
            urgot_turnleft_90 = 1.2, urgot_turnright_180 = 1.23, urgot_turnright_90 = 1.2,
        },
        impact = { urgot_attack1_incombat_fwd = 8, urgot_attack2_fwd = 8 },   -- castFrame
    },
    attack = {
        anims = { "urgot_attack1_incombat_fwd", "urgot_attack2_fwd" }, crit = "urgot_attack2_fwd",
        snd = { "sfx_Urgot_UrgotBasicAttack", "sfx_Urgot_UrgotBasicAttack2" },
        missile = { vfx = "Urgot_BA_mis", speed = 2500 },
        hit = "Urgot_BA_tar", critHit = "globalhit_physical_crit_BV2",
    },
    greet = "vo_Urgot_Move2DFirst",
    killVo = "vo_Urgot_Kill3DGeneral",
    -- Echoing Flames: six leg shotguns fixed to the compass; an attack or Purge shot fires the leg facing the
    -- target (a 700, 60 degree cone): ADDamage plus PercentHPRatio max health; each leg then waits PerLegCD
    passive = {
        name = "Echoing Flames",
        dv = { LegWarningTime = 2.5 },
        calc = {
            PerLegCD = function(T, v, c) return T.breakpoints(30, 0, { { 6, 0, -10 }, { 9, 0, -10 }, { 11, 0, -5 }, { 13, 0, -2.5 } }) end,
            ADDamage = function(T, v, c) return (T.breakpoints(0.4, 0, { { 6, 0, 0.12 }, { 9, 0, 0.12 }, { 11, 0, 0.12 }, { 13, 0, 0.12 }, { 15, 0, 0.12 } })) * T.totalAd() end,
            PercentHPRatio = function(T, v, c) return T.breakpoints(0.02, 0, { { 6, 0, 0.01 }, { 9, 0, 0.01 }, { 11, 0, 0.01 }, { 13, 0, 0.01 } }) end,
            MonsterCap = function(T, v, c) return T.byLevel(100, 360) end,
            TriggerRange = function(T, v, c) return 650 end,
            CastRange = function(T, v, c) return 700 end,
        },
        pct = { PercentHPRatio = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Corrosive Charge: a canister to a point within 800 (0.2 s); 0.3 s later it bursts (210): TotalDamage, slowed
    -- SlowAmount for 1.25 s
    Q = {
        name = "Corrosive Charge", spell = "UrgotQ",
        kind = "circle",
        cd = { 10, 10, 9.5, 9, 8.5, 8, 7.5 }, cost = 70, cast = 0.25, anim = "urgot_spell1_fwd", range = 800, radius = 210,
        dv = { SlowDuration = 1.25, SlowAmount = { 0.4, 0.45, 0.5, 0.55, 0.6, 0.65, 0.7 }, BaseDamage = { -20, 25, 70, 115, 160, 205, 250 }, ExplosionDelayPostMissile = 0.3, DelayOnMissileLaunch = 0.1, WHalterDuration = 0.3, AoERadius = 210 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.7 * T.totalAd() end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        vfx = { hit = "Urgot_Q_tar" },
        snd = { cast = "sfx_Urgot_UrgotQ_OnCast", mis = false, hit = "sfx_Urgot_UrgotQ_hit" },
        vo = "vo_Urgot_UrgotQ_cast3D",
        fire = function(T, ctx)
            local sp, player, to = ctx.sp, ctx.player, ctx.point
            local dist = math.max(1, to:Distance(player.Position) / T.lu(1))
            T.play("sfx_Urgot_UrgotQMissile_OnMissileLaunch", 0.8)
            T.launch(ctx, { dir = T.dirTo(player.Position, to), range = dist, speed = dist / UR.Q_FLY, width = 1, vfx = "Urgot_Q_mis",
                            height = 80, pierce = true, spec = {} })
            T.vfx("Urgot_Q_Indicator_Ring", { pos = to, track = UR.Q_FLY + UR.Q_FUSE })
            T.zone(ctx, to, { radius = sp.dv.AoERadius, delay = UR.Q_FLY + UR.Q_FUSE,
                onLand = function(T) T.vfx("Urgot_Q_Explosion", { pos = to }) end,
                spec = { dmg = sp.dmg, vfx = sp.vfx, snd = sp.snd, onHit = function(T, c, e)
                    if not e.isGrid and T.validTarget(e) then T.slow(e, T.val(sp.dv.SlowAmount, c.rank), sp.dv.SlowDuration) end
                end } })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Purge: for Duration (for good at rank 5, a toggle) his chain gun fires WAttacksPerSecond shots a second at the
    -- nearest enemy within 490, a champion his other abilities marked (5 s) first: DamagePerShot each, setting off
    -- his legs. No normal attacks meanwhile, and 125 less move speed. Recast after 0.5 s to stop
    W = {
        name = "Purge", spell = "UrgotW",
        kind = "self",
        cd = { 12, 12, 9, 6, 3, 0, 0 }, cost = { 40, 30, 20, 10, 0, 0 }, cast = 0, anim = "urgot_spell2_cast", range = UR.W_RANGE, cdAfter = true,
        dv = { ADRatioTT = { 0.165, 0.2, 0.235, 0.27, 0.305, 0.34, 0.375 }, OnHitDamageReduction = 0.5, WAttacksPerSecond = 3, BaseDamage = 12, MinionMinimumDamage = 50, SlowResistance = 40, Duration = { 4, 4, 4, 4, 4, 25000, 25000 }, MoveSpeedMod = 125, MoveSpeedDuration = 0.5, Effect1Amount = { 30, 30, 60, 90, 120, 150, 180 }, Effect2Amount = 40, Effect3Amount = { 4, 4, 4, 4, 4, 25000, 25000 }, Effect5Amount = 125, Effect6Amount = 0.5, Effect7Amount = { 20, 20, 23.5, 27, 30.5, 34, 37.5 }, Effect8Amount = 3, Effect9Amount = 12, Effect10Amount = 50 },
        calc = {
            DamagePerShot = function(T, v, c) return v("BaseDamage") + v("ADRatioTT") * T.totalAd() end,
        },
        snd = { cast = "sfx_Urgot_UrgotW_OnCast", mis = false, hit = false },
        vo = "vo_Urgot_UrgotW_cast3D",
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            local dur = T.val(sp.dv.Duration, ctx.rank)
            p.w = { rank = ctx.rank, every = T.frames(1 / sp.dv.WAttacksPerSecond), next = 0, minRecast = T.frames(UR.W_RECAST),
                    fx = T.vfx("Urgot_W_Shield", { model = true, track = math.min(dur, 600) }) }
            T.state().s.W.recast = { left = T.frames(math.min(dur, 1e5)), text = "W", onExpire = function(T) T.state().s.W.recast = nil; UR.endW(T) end }
        end,
        recast = function(T, rc, player, aim)
            local p = T.state().p
            if not p.w or p.w.minRecast > 0 then return false end
            UR.endW(T)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Disdain: a charge (1200 + move speed) toward a point, 450 to 475 long; ETotalShieldHealth shield for 4 s.
    -- Enemies he runs through take EDamage and a 1 s stun; the first champion enemy (a boss or Isaac champion) stops
    -- him, takes EDamage, is stunned 1.5 s and 0.25 s later thrown 100 behind him
    E = {
        name = "Disdain", spell = "UrgotE",
        kind = "line",
        cd = { 16, 16, 15.5, 15, 14.5, 14, 13.5 }, cost = { 60, 70, 80, 90, 100, 110 }, cast = 0.45, anim = "urgot_spell3", range = UR.E_RANGE, width = 100,
        vfx = { cast = "Urgot_E_Cas" },
        dv = { EShieldDuration = 4, EShieldBaseHealth = { 35, 55, 75, 95, 115, 135, 155 }, EShieldbADRatio = { 1.5, 1.35, 1.35, 1.35, 1.35, 1.35, 1.35 }, EBaseDamage = { 60, 90, 120, 150, 180, 210, 240 }, EShieldBonusHealthRatio = { 0, 0.135, 0.135, 0.135, 0.135, 0.135, 0.135 }, StunDuration = 1.5, BaseDashSpeed = 1200, MinimumDashRange = 450, ThrowDistance = 100, WHalterDuration = 1.5 },
        calc = {
            ETotalShieldHealth = function(T, v, c) return v("EShieldBaseHealth") + v("EShieldbADRatio") * T.bonusAd() + v("EShieldBonusHealthRatio") * T.bonusHp() end,
            EDamage = function(T, v, c) return v("EBaseDamage") + 1 * T.bonusAd() end,
        },
        dmg = { calc = "EDamage", type = "physical" },
        snd = { cast = "sfx_Urgot_UrgotE_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, player, p = ctx.sp, ctx.player, T.state().p
            local len = math.max(sp.dv.MinimumDashRange, math.min(UR.E_RANGE, ctx.point:Distance(player.Position) / T.lu(1)))
            T.shield(T.calc(sp, "ETotalShieldHealth", ctx.rank), sp.dv.EShieldDuration)
            T.play("sfx_Urgot_UrgotEShield_OnBuffActivate", 0.7)
            T.playAction("urgot_spell3_move", 1, ctx.dir, false)
            ctx.hits = {}
            local spec = { onHit = function(T, c, e)
                if e.isGrid or not T.validTarget(e) or c.caught then return end
                T.damage(player, e, T.calc(sp, "EDamage", c.rank), "physical")
                T.vfx("Urgot_E_tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Urgot_UrgotE_OnHitLocation", 0.7)
                UR.mark(T, e)
                if T.isChampion(e) then
                    c.caught = e
                    T.stun(e, sp.dv.StunDuration)
                    T.vo("vo_Urgot_Spell3DEHit", 0.6)
                    local ds = T.state().dash
                    if ds then ds.left = 0 end
                    p.throws[#p.throws + 1] = { e = e, left = T.frames(UR.E_THROW_DELAY), dir = c.dir }
                else
                    T.stun(e, UR.E_PASS_STUN)
                    T.knockback(e, player.Position, 60)
                end
            end }
            T.dash(ctx, player.Position + ctx.dir * T.lu(len), sp.dv.BaseDashSpeed + T.ms(), { hitPath = true, width = sp.width, spec = spec })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Fear Beyond Death: a chem-drill (3200, 2500 long) impales the first enemy: RCalculatedDamage, and for 4 s it is
    -- slowed 1% per 1% missing health (75% at most). Below 25% health he can recast: it is suppressed, reeled in over
    -- 1 s and executed, and enemies within 600 are feared 1.5 s
    R = {
        name = "Fear Beyond Death", spell = "UrgotR",
        kind = "line",
        cd = { 100, 100, 85, 70, 70, 70, 70 }, cost = 100, cast = 0.5, anim = "urgot_spell4_fwd", range = 2500, width = UR.R_W,
        dv = { RBaseDamage = { 100, 100, 225, 350, 475, 600, 725 }, RBonusADRatio = 0.5, RMoveSpeedMod = 75, RSlowDuration = 4, RSlowMultiplier = 1, RFearDuration = 1.5, RHealthThreshold = 25, RChannelTimeReel = 1, RFearRadius = 600 },
        calc = {
            RCalculatedDamage = function(T, v, c) return v("RBaseDamage") + v("RBonusADRatio") * T.bonusAd() end,
        },
        dmg = { calc = "RCalculatedDamage", type = "physical" },
        snd = { cast = "sfx_Urgot_UrgotR_OnCast", mis = false, hit = "sfx_Urgot_UrgotR_OnHit" },
        vo = "vo_Urgot_UrgotR_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            T.play("sfx_Urgot_UrgotR_OnMissileLaunch", 0.8)
            T.launch(ctx, { range = sp.range, speed = UR.R_SPEED, width = sp.width, vfx = "Urgot_R_Tracker_mis", height = 60, onArrive = function(T, c, e)
                if e.isGrid then return end
                T.hit(c, e)
                if not T.validTarget(e) then return end
                UR.endR(T)
                local p = T.state().p
                p.r = { e = e, left = T.frames(sp.dv.RSlowDuration),
                        chain = T.vfx("Urgot_R_chain", { follow = player, height = 60, target = e, targetHeight = T.midHeight(e), track = sp.dv.RSlowDuration }),
                        tag = T.vfx("Urgot_R_Tracker_tar", { follow = e, height = T.midHeight(e), track = sp.dv.RSlowDuration }) }
                T.play("sfx_Urgot_Tracker_target", 0.7)
            end })
        end,
        recast = function(T, rc, player, aim)
            local r = T.state().p.r
            if not r or r.reel or T.locked() then return false end
            local sp = D.R
            T.state().s.R.recast = nil
            r.reel, r.reelTotal, r.from = T.frames(sp.dv.RChannelTimeReel), T.frames(sp.dv.RChannelTimeReel), r.e.Position
            T.vfxStop(r.low)
            T.vfx("Urgot_R_Drag", { follow = r.e, height = T.midHeight(r.e), track = sp.dv.RChannelTimeReel })
            T.vfx("Urgot_R_mis", { pos = player.Position, target = r.e, height = 60, track = sp.dv.RChannelTimeReel })
            T.play("sfx_Urgot_UrgotRRecastMissile_OnMissileLaunch", 0.8)
            T.vo("vo_Urgot_UrgotRRecastMissile_cast3D", 0.8, true)
            T.channel({ key = "R", seconds = sp.dv.RChannelTimeReel, anim = "urgot_channel", lock = true })
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { legs = { 0, 0, 0, 0, 0, 0 }, throws = {} } end,
        onAutoHit = function(T, player, t) UR.leg(T, player, t) end,
        onSpellHit = function(T, ctx, e) if ctx.key ~= "W" then UR.mark(T, e) end end,
        noAttack = function(T) return T.state().p.w ~= nil end,
        speedMult = function(T)
            if not T.state().p.w then return 1 end
            local ms = T.ms()
            return math.max(0.1, (ms - UR.W_MS) / ms)
        end,
        attackAnim = function(T, n, player, t)
            T.vo(n % 3 == 0 and "vo_Urgot_UrgotBasicAttack_cast3D" or n % 3 == 1 and "vo_Urgot_UrgotBasicAttack2_cast3D" or "vo_Urgot_UrgotBasicAttack3_cast3D", 0.15)
        end,
        tick = function(T, player)
            local p = T.state().p
            UR.tickLegs(T)
            if p.mark then
                p.mark.left = p.mark.left - 1
                if p.mark.left <= 0 or not p.mark.e:Exists() then T.vfxStop(p.mark.fx); p.mark = nil end
            end
            if p.w then
                if p.w.minRecast > 0 then p.w.minRecast = p.w.minRecast - 1 end
                p.w.next = p.w.next - 1
                if p.w.next <= 0 and not T.state().dash then p.w.next = p.w.every; UR.shoot(T, player) end
            end
            for i = #p.throws, 1, -1 do
                local th = p.throws[i]
                th.left = th.left - 1
                if th.left <= 0 then
                    table.remove(p.throws, i)
                    if T.validTarget(th.e) and not th.e:IsBoss() then
                        T.playAction("urgot_spell3_grabthrow_fwd", 1, th.dir, true)
                        th.e.Position = player.Position - th.dir * T.lu(D.E.dv.ThrowDistance)
                        T.play("sfx_Urgot_UrgotEToss_OnBuffCast", 0.8)
                    end
                end
            end
            UR.tickR(T, player)
        end,
        newRoom = function(T)
            local p = T.state().p
            UR.endR(T)
            if p.mark then T.vfxStop(p.mark.fx); p.mark = nil end
            p.throws = {}
        end,
    },
}) D = kit.def
