-- Rek'Sai. Numbers from ../reference/league/reksai (scripts/champ_info.py reksai), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local RK = {}
RK.MAX = 100                         -- wiki: Fury 100
RK.DECAY_DELAY, RK.DECAY = 8, 20     -- wiki: after 8 s out of combat, 20 Fury a second
RK.R_RANGE = 1500                    -- wiki: Void Rush 1500
RK.TUNNEL_REACH = 100                -- how near an entrance she has to be to take it (guess)
RK.BURROW_RUN = 340                  -- the burrowed mound has no feet to match: played at her base speed
RK.UNBURROW_CD = 1                   -- wiki: Un-burrow 1 s
RK.ATTACK_REACH = 175                -- an attack command on an enemy this near (her range) unburrows her

function RK.p(T) return T.state().p end
function RK.fury(T, n)
    local p = RK.p(T)
    p.fury = math.min(RK.MAX, p.fury + n)
    p.combat = T.frame()
end
-- dealing or taking damage pauses the burrowed heal for PauseDuration (guess at what PauseDuration is)
function RK.fight(T)
    local p = RK.p(T)
    p.combat = T.frame()
    p.pause = T.frame()
end

-- her per-form cooldowns (Queen's Wrath / Prey Seeker, Furious Bite / Tunnel): the slot shows the current form's
function RK.setCd(T, key, form, sec)
    local p = RK.p(T)
    p.cd[key][form] = T.frames(sec)
    if (form == "b") == p.burrowed then T.state().s[key].cd = p.cd[key][form] end
end

-- Prey marks: anyone she damaged in the last PreyMarkDuration seconds
function RK.mark(T, e)
    if e.isGrid then return end
    local p = RK.p(T)
    local h = GetPtrHash(e)
    local m = p.marks[h]
    if not m then
        m = { e = e }
        p.marks[h] = m
    end
    m.f = T.frame()
    if T.rank("R") > 0 and T.state().s.R.cd <= 0 and not m.fx then
        m.fx = T.vfx("RekSai_R_Mark", { follow = e, height = T.midHeight(e) + 40, track = D.R.dv.PreyMarkDuration })
    end
end
function RK.prey(T, player, aim)
    local p = RK.p(T)
    local best, bd
    for _, m in pairs(p.marks) do
        local e = m.e
        if T.validTarget(e) and e.Position:Distance(player.Position) <= T.lu(RK.R_RANGE) then
            local d = e.Position:Distance(aim)
            if not bd or d < bd then best, bd = e, d end
        end
    end
    return best
end

-- Burrow / Un-burrow
function RK.burrow(T, player)
    local p = RK.p(T)
    p.burrowed = true
    T.S.attackTarget, T.S.swing = nil, nil
    T.playAction("reksai_spell2", 1, nil, false)
    T.vfx("RekSai_W_cas_burrow", { pos = player.Position })
    T.play("sfx_Reksai_ReksaiW_buffactivate", 0.8)
    T.vo("vo_Reksai_RekSaiW_OnBuffActivate", 0.4)
    p.overlay = T.vfx("RekSai_Burrowed_W_overlay", { model = true, track = 1e6 })
    p.trail = T.vfx("RekSai_Burrowed_W_movement_idle", { model = true, track = 1e6 })
    T.buff("burrow", { ms = T.val(D.W.dv.BurrowedMoveSpeed, T.rank("W")) / D.base.ms, seconds = 1e6 })
    if T.state().empower then T.state().empower = nil end
    if T.hasBuff("Q") then T.endBuff("Q") end
    D.Q.onPress = nil   -- Prey Seeker aims
    RK.sync(T)
end
-- quiet: Void Rush brings her up without the knock-up
function RK.unburrow(T, player, quiet, primary)
    local p = RK.p(T)
    if not p.burrowed then return end
    p.burrowed = false
    T.endBuff("burrow")
    T.vfxStop(p.overlay); T.vfxStop(p.trail); p.overlay, p.trail = nil, nil
    T.play("sfx_Reksai_ReksaiW_buffdeactivate", 0.7)
    D.Q.onPress = true
    RK.sync(T)
    if quiet then return end
    local sp, r = D.W, T.rank("W")
    T.playAction("reksai_spell2_unburrow", 1, nil, false)
    T.vfx("RekSai_Burrowed_W_cas_knockup", { pos = player.Position })
    T.play("sfx_Reksai_ReksaiW_hit", 0.9)
    T.vo("vo_Reksai_RekSaiW_OnBuffDeactivate", 0.4)
    local ctx = { key = "W", sp = sp, rank = r, player = player, dir = Vector(1, 0), hits = {} }
    local imm = T.val(sp.dv.KnockupImmunity, r)
    local spec = { dmg = { calc = "UnburrowDamage", type = "magic" } }
    local hit = false
    local list = T.enemiesNear(player.Position, T.lu(sp.dv.KnockupRange))
    if primary and T.validTarget(primary) then list[#list + 1] = primary end
    for _, e in ipairs(list) do
        if not e.isGrid then
            T.hit(ctx, e, 1, spec)
            hit = true
            local h = GetPtrHash(e)
            if T.frame() >= (p.immune[h] or -1) and T.validTarget(e) then
                p.immune[h] = T.frame() + T.frames(imm)
                T.knockUp(e, sp.dv.KnockupDuration)
                T.vfx("RekSai_Burrowed_W_tar_knockup", { follow = e, height = T.midHeight(e) })
                T.vfx("RekSai_Burrowed_W_tar_KnockupImmune" .. (r > 1 and ("_Rank" .. math.min(5, r)) or ""),
                    { follow = e, height = T.midHeight(e) + 40, track = imm })
            end
        end
    end
    if hit then RK.fury(T, D.passive.dv.FuryFromAbilities) end
    if primary and T.validTarget(primary) then T.S.attackTarget = primary end
end
-- the slot's cooldown and Queen's Wrath's quick cast follow the form
function RK.sync(T)
    local p = RK.p(T)
    local s = T.state().s
    local f = p.burrowed and "b" or "u"
    s.Q.cd = p.cd.Q[f]
    s.E.cd = p.cd.E[f]
    if p.burrowed and RK.entrance(T, T.player()) then s.E.cd = 0 end
end

-- Tunnels: two linked entrances, each pair with its own reuse cooldown; the oldest goes past MaximumTunnels
function RK.entrance(T, player)
    local p = RK.p(T)
    for _, tn in ipairs(p.tunnels) do
        if tn.cd <= 0 then
            if player.Position:Distance(tn.a) <= T.lu(RK.TUNNEL_REACH) then return tn, tn.b end
            if player.Position:Distance(tn.b) <= T.lu(RK.TUNNEL_REACH) then return tn, tn.a end
        end
    end
end
function RK.dropTunnel(T, i)
    local p = RK.p(T)
    local tn = table.remove(p.tunnels, i)
    T.vfxStop(tn.fa); T.vfxStop(tn.fb)
    T.vfx("RekSai_Burrowed_E_Tunnel_Destroyed", { pos = tn.a })
    T.vfx("RekSai_Burrowed_E_Tunnel_Destroyed", { pos = tn.b })
    T.play("sfx_Reksai_ReksaiE_burrowed_tunnel_destroyed", 0.5)
end
function RK.digSpeed(T) return D.E.dv.DashSpeedBase + D.E.dv.DashSpeedMod * T.ms() end
function RK.dig(T, ctx)
    local p, player, sp = RK.p(T), ctx.player, D.E
    local from = player.Position
    local to = T.room():GetClampedPosition(from + ctx.dir * T.lu(sp.dv.DashDistance), 20)
    T.playAction("reksai_spell3_burrowed", 1, ctx.dir, false)
    T.vfx("RekSai_Burrowed_E_tunnel_birth", { pos = from })
    T.play("sfx_Reksai_ReksaiE_burrowed_launchsound", 0.8)
    local fx = T.vfx("RekSai_Burrowed_E_tunnel_travel", { model = true, track = 2 })
    T.dash(ctx, to, RK.digSpeed(T), { onEnd = function(T, c, pos)
        T.vfxStop(fx)
        T.playAction("reksai_spell3_burrowed_exit", 1, c.dir, true)
        T.vfx("RekSai_Burrowed_E_tunnel_birth2", { pos = pos })
        T.play("sfx_Reksai_ReksaiE_burrowed_endsound", 0.8)
        local tn = { a = from, b = pos, cd = 0,
                     fa = T.vfx("RekSai_E_tunnel_hole", { pos = from, track = 9999 }),
                     fb = T.vfx("RekSai_E_tunnel_hole", { pos = pos, track = 9999 }) }
        p.tunnels[#p.tunnels + 1] = tn
        while #p.tunnels > sp.dv.MaximumTunnels do RK.dropTunnel(T, 1) end
    end })
end
-- through a tunnel: the dig's speed over TunnelTimeRatio of its time
function RK.travel(T, ctx, tn, to)
    local player, sp = ctx.player, D.E
    tn.cd = T.frames(T.val(sp.dv.TunnelReuseCooldown, ctx.rank))
    T.play("sfx_Reksai_ReksaiE_burrowed_movethroughsound", 0.8)
    T.vfx("RekSai_Burrowed_E_tunnel_groundcrack", { pos = player.Position })
    local fx = T.vfx("RekSai_Burrowed_E_tunnel_travel", { model = true, track = 2 })
    T.dash(ctx, to, RK.digSpeed(T) / sp.dv.TunnelTimeRatio, { onEnd = function(T, c, pos)
        T.vfxStop(fx)
        T.vfx("RekSai_Burrowed_E_tunnel_enable", { pos = pos })
        T.play("sfx_Reksai_ReksaiE_burrowed_endsound", 0.7)
    end })
end

-- Void Rush: under the ground for CastBuffDuration (untargetable), then the leap
function RK.rush(T, ctx, t)
    local p, player, sp = RK.p(T), ctx.player, D.R
    p.under = true
    T.playAction("reksai_spell4_cast", 1, ctx.dir, false)
    T.vfx("RekSai_R_hands_cas", { model = true })
    local ch = T.vfx("RekSai_R_Channeling", { pos = player.Position, track = sp.dv.CastBuffDuration })
    T.channel{ key = "R", seconds = sp.dv.CastBuffDuration, lock = true,
        onEnd = function(T, c, reason)
            T.vfxStop(ch)
            if reason or not T.validTarget(t) then p.under = false; return end
            T.play("sfx_Reksai_ReksaiR_leap", 0.9)
            T.vfx("RekSai_R_roar", { model = true })
            T.play("sfx_Reksai_ReksaiR_roar", 0.8)
            T.playAction("reksai_spell4", 1, T.dirTo(player.Position, t.Position), false)
            local fx = T.vfx("RekSai_R_Traveling", { model = true, track = 2 })
            T.dash(ctx, t.Position, sp.dv.LeapMovementSpeed, { target = t, onEnd = function(T, c2, pos)
                p.under = false
                T.vfxStop(fx)
                T.playAction("reksai_spell4_hit", 1, nil, false)
                if T.validTarget(t) then
                    c2.hits = {}
                    T.hit(c2, t, 1, { dmg = { calc = "RBaseDamageCalc", type = "physical" }, vfx = { hit = "RekSai_R_Hit" } })
                    T.maxHpDamage(player, t, T.val(sp.dv.PercentHealthDamage, c2.rank) / 100, "physical")
                    T.play("sfx_Reksai_ReksaiR_hit", 0.9)
                    -- the leap carries her ExtraDistance past them
                    local d = T.dirTo(player.Position, t.Position)
                    player.Position = T.room():FindFreeTilePosition(T.room():GetClampedPosition(t.Position + d * T.lu(sp.dv.ExtraDistance), 20), 0)
                end
                T.state().s.W.cd = 0
            end })
        end }
end

local kit = T.define("reksai", {
    name = "RekSai", event = "RekSai",
    base = { hp = 600, hpLvl = 99, regen = 2.5, regenLvl = 0.5, ad = 62, adLvl = 3, armor = 35, armorLvl = 4.5, mr = 32, mrLvl = 2.05, ms = 340, range = 175, as = 0.667, asLvl = 0.02, windupOffset = 0 },
    -- no mana: Fury (Fury of the Xer'Sai) is her resource
    anims = {
        idle = "reksai_idle01", run = "reksai_run", death = "reksai_death", runSpeed = 155.8,   -- the run clip's own speed (feet) x skin scale
        spawn = "reksai_recall_return",   -- played in the recall arrival beam
        len = {
            reksai_attack1 = 2.07, reksai_attack2 = 2.07, reksai_attack3 = 2.03, reksai_attack4 = 2.03,
            reksai_attack5 = 1.57, reksai_attack6 = 1.57, reksai_buffbones = 0.03, reksai_channel_loop = 1.03,
            reksai_channel_transition = 0.37, reksai_channel_windup = 1.03, reksai_crit1 = 1.87, reksai_crit2 = 1.87,
            reksai_dance = 4.63, reksai_death = 3.97, reksai_idle01 = 9.37, reksai_idle01_burrowed = 2.03,
            reksai_idle02 = 6.2, reksai_idle_in1 = 1.03, reksai_joke = 6.37, reksai_knockup = 1.33,
            reksai_laugh = 5.1, reksai_recall = 8.53, reksai_recall_return = 1.1, ["reksai_run-90"] = 0.63,
            reksai_run = 1.03, reksai_run01_variant_tongue = 2.03, reksai_run90 = 0.63, reksai_run_burrowed = 1.77,
            reksai_run_injured = 1.3, reksai_runhaste = 1.37, reksai_spell1 = 2.03, reksai_spell1_burrowed = 0.63,
            reksai_spell1_frenzy_mirror = 2.03, reksai_spell2 = 0.83, reksai_spell2_knockup = 0.9, reksai_spell2_unburrow = 0.77,
            reksai_spell3 = 1.43, reksai_spell3_burrowed = 0.5, reksai_spell3_burrowed_exit = 0.5, reksai_spell4 = 1.53,
            reksai_spell4_airtime = 0.27, reksai_spell4_cast = 0.4, reksai_spell4_emerge = 0.13, reksai_spell4_hit = 0.87,
            reksai_spell4_run = 1.77, reksai_spell4_unburrowed = 1.5, reksai_stunned = 1.37, ["reksai_tail-30"] = 0.07,
            reksai_tail0 = 0.07, reksai_taunt = 5.27, reksai_turretattack01 = 2.03,
        },
        impact = { reksai_attack1 = 10, reksai_attack4 = 10, reksai_attack2 = 10, reksai_attack3 = 10, reksai_attack5 = 10, reksai_attack6 = 10, reksai_crit1 = 10, reksai_crit2 = 10, reksai_spell1 = 10, reksai_spell1_frenzy_mirror = 10 },   -- castFrame (Queen's Wrath's clips: the attack's)
    },
    attack = {
        anims = { "reksai_attack1", "reksai_attack4", "reksai_attack2", "reksai_attack3", "reksai_attack5", "reksai_attack6" },
        crit = "reksai_crit1",
        snd = { "sfx_Reksai_ReksaiBasicAttack", "sfx_Reksai_ReksaiBasicAttack2", "sfx_Reksai_ReksaiBasicAttack3", "sfx_Reksai_ReksaiBasicAttack4", "sfx_Reksai_ReksaiBasicAttack5", "sfx_Reksai_ReksaiBasicAttack6" },
        hit = "RekSai_BA_tar",
    },
    -- Fury of the Xer'Sai: Fury (0-100) is her resource, FuryFromAttacks per attack and FuryFromAbilities per
    -- ability that hits (Isaac's enemies count as monsters, not minions: no FuryMinionMod); it drains after 8 s out
    -- of combat. Burrowed, she turns it into health: all 100 is HealAmount over HealDuration, paused for
    -- PauseDuration after a fight.
    passive = {
        name = "Fury of the Xer'Sai",
        dv = { FuryFromAttacks = 25, FuryFromAbilities = 25, FuryMinionMod = 0.16, HealDuration = 3, PauseDuration = 5, HealPercentStartValue = 0.09, HealPercentEndValue = 0.2 },
        calc = {
            HealAmount = function(T, v, c) return T.byLevel(v("HealPercentStartValue"), v("HealPercentEndValue")) * T.maxHp() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Queen's Wrath: three attacks in 3 s (refreshed by each) with +35% attack speed, each hitting everyone within
    -- AoERange of the target for TotalDamageTooltip; the cooldown starts when it's spent.
    -- Prey Seeker (burrowed): a line to 1500 at 1950 that bursts on the first enemy for BurrowDamageTooltip magic
    -- in BurrowedAoE.
    Q = {
        name = "Queen's Wrath / Prey Seeker", spell = "RekSaiQ",
        kind = "custom", onPress = true,
        cd = { 4, 4, 3.5, 3, 2.5, 2, 2 }, cast = 0, range = 1500, speed = 1950, width = 65,
        snd = { cast = false, mis = false, hit = false },
        dv = { BuffDuration = 3, UnburrowedBaseDamage = { 0, 5, 10, 15, 20, 25, 30 }, UnburrowedADRatio = { 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55 }, BuffDuration = 3, AoERange = 300, AttackSpeed = 0.35, BurrowedBaseDamage = { 20, 50, 80, 110, 140, 170, 200 }, BurrowedBonusADRatio = 0.25, BurrowedAPRatio = 0.7, BurrowedCooldown = { 12.5, 12, 11.5, 11, 10.5, 10, 9.5 }, BurrowedAoE = 200, BurrowedDebuffDuration = 5, Effect5Amount = { 12, 12, 11, 10, 9, 8, 8 }, Effect6Amount = 5, Effect7Amount = 3, Effect8Amount = 300 },
        calc = {
            TotalDamageTooltip = function(T, v, c) return v("UnburrowedADRatio") * T.totalAd() end,
            BurrowDamageTooltip = function(T, v, c) return v("BurrowedBaseDamage") + v("BurrowedBonusADRatio") * T.bonusAd() + v("BurrowedAPRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamageTooltip", type = "physical" },
        fire = function(T, ctx)
            local p, sp, player = RK.p(T), ctx.sp, ctx.player
            if p.burrowed then
                RK.setCd(T, "Q", "b", T.val(sp.dv.BurrowedCooldown, ctx.rank))
                T.playAction("reksai_spell1_burrowed", 1, ctx.dir, false)
                T.play("sfx_Reksai_ReksaiQBurrowed_OnCast", 0.8)
                T.play("sfx_Reksai_ReksaiQBurrowedMis_OnMissileLaunch", 0.8)
                ctx.hits = {}
                T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = sp.speed, width = sp.width, height = 20, vfx = "RekSai_Burrowed_Q_mis",
                    onArrive = function(T, c, t)
                        local at = t.Position
                        T.vfx("RekSai_Burrowed_Q_hit", { pos = at })
                        T.play("sfx_Reksai_ReksaiQBurrowedMis_hit", 0.9)
                        local spec = { dmg = { calc = "BurrowDamageTooltip", type = "magic" }, vfx = { hit = "RekSai_Burrowed_Q_tar" } }
                        for _, e in ipairs(T.enemiesNear(at, T.lu(sp.dv.BurrowedAoE))) do
                            if not e.isGrid then T.hit(c, e, 1, spec) end
                        end
                        if not t.isGrid then T.hit(c, t, 1, spec) end
                    end })
            else
                RK.setCd(T, "Q", "u", 9999)   -- held until the three attacks are spent
                T.vfx("RekSai_Q_cas_frenzy", { model = true })
                T.play("sfx_Reksai_ReksaiQ_OnCast", 0.8)
                T.play("sfx_Reksai_ReksaiQ_OnBuffActivate", 0.6)
                p.qLeft, p.qN = 3, 0
                T.resetAttack()
                T.buff("Q", { as = sp.dv.AttackSpeed, seconds = sp.dv.BuffDuration, onEnd = function(T)
                    local q = RK.p(T)
                    q.qLeft = 0
                    T.play("sfx_Reksai_ReksaiQ_OnBuffDeactivate", 0.5)
                    RK.setCd(T, "Q", "u", T.val(D.Q.cd, T.rank("Q")))
                end })
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Burrow: +BurrowedMoveSpeed, ghosted, no attacks (an attack command on a near enemy brings her up), Q and E
    -- become Prey Seeker and Tunnel. Un-burrow: UnburrowDamage magic within KnockupRange, knocking up for
    -- KnockupDuration anyone not knocked up by it in the last KnockupImmunity seconds. 1 s to come up, 4 to go back.
    W = {
        name = "Burrow / Un-burrow", spell = "RekSaiW",
        kind = "self",
        cd = 4, cast = 0,
        snd = { cast = false, mis = false, hit = false },
        dv = { BaseDamage = { 5, 30, 55, 80, 105, 130, 155 }, ADRatio = 0.5, APRatio = 0.8, KnockupDuration = 1, KnockupImmunity = { 11, 10, 9, 8, 7, 6, 5 }, ChampKnockbackRange = 250, OtherKnockbackRange = 175, KnockbackDuration = 0.3, Slow = { -0.25, -0.3, -0.35, -0.4, -0.45, -0.5, -0.55 }, SlowDuration = 1.25, VisionRadiusMod = -0.65, KnockupRange = 220, LockoutTime = 0.15, SearchRange = 1500, TremorTickTime = 1, DistanceCheck = 85, BurrowedMoveSpeed = { 0, 5, 10, 15, 20, 25, 30 }, Effect1Amount = 1500, Effect5Amount = 1, Effect6Amount = 10, Effect7Amount = 250, Effect8Amount = 175, Effect9Amount = 3, Effect10Amount = 0.3 },
        calc = {
            UnburrowDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local st = T.state().s.W
            if RK.p(T).burrowed then
                RK.unburrow(T, ctx.player, false)
                st.cd = T.frames(D.W.cd)
            else
                RK.burrow(T, ctx.player)
                st.cd = T.frames(RK.UNBURROW_CD)
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Furious Bite: a bite for BaseDamageCalculation physical, or EmpoweredDamageCalculation true at 100 Fury.
    -- Tunnel (burrowed): an 850 dig at 500 + her speed leaving two linked entrances; standing at one, E takes her
    -- through to the other (that tunnel then waits TunnelReuseCooldown). Up to 8 tunnels in a room.
    E = {
        name = "Furious Bite / Tunnel", spell = "RekSaiE",
        kind = "custom",
        cd = 6, cast = 0, range = 250,
        snd = { cast = false, mis = false, hit = false },
        dv = { BaseDamage = { 45, 70, 95, 120, 145, 170, 195 }, BonusAD = 0.6, EmpoweredRatio = 1.2, DashDistance = 850, MinimumRange = 850, DashSpeedBase = 500, DashSpeedMod = 1, MaximumTunnels = 8, TunnelDurationMinutes = 10, TunnelReuseCooldown = { 7, 6, 5, 4, 3, 2, 1 }, DashCooldown = { 19, 18, 17, 16, 15, 14, 13 }, TunnelTimeRatio = 0.65 },
        calc = {
            BaseDamageCalculation = function(T, v, c) return v("BaseDamage") + v("BonusAD") * T.bonusAd() end,
            EmpoweredDamageCalculation = function(T, v, c) return (c("BaseDamageCalculation")) * (v("EmpoweredRatio")) end,
            DashSpeed = function(T, v, c) return v("DashSpeedBase") + v("DashSpeedMod") * T.ms() end,
        },
        canCast = function(T, ctx)
            local sp = ctx.sp
            sp.cast, sp.anim = 0, nil   -- Tunnel; Furious Bite has RekSaiE's 0.25 s
            if RK.p(T).burrowed then return true end
            sp.cast, sp.anim = 0.25, "reksai_spell3"
            ctx.target = T.targetAt(ctx.player, ctx.aim, sp.range)
            if not ctx.target then return false end
            ctx.dir = T.dirTo(ctx.player.Position, ctx.target.Position)
            return true
        end,
        fire = function(T, ctx)
            local p, sp, player = RK.p(T), ctx.sp, ctx.player
            if p.burrowed then
                local tn, to = RK.entrance(T, player)
                if tn then
                    RK.travel(T, ctx, tn, to)
                else
                    RK.setCd(T, "E", "b", T.val(sp.dv.DashCooldown, ctx.rank))
                    RK.dig(T, ctx)
                end
                return
            end
            RK.setCd(T, "E", "u", T.val(sp.cd, ctx.rank))
            local t = ctx.target
            if not T.validTarget(t) then return end
            local full = p.fury >= RK.MAX
            T.vfx("Reksai_E_bite_cas", { model = true, dir = ctx.dir })
            T.play("sfx_Reksai_ReksaiE_OnCast", 0.8)
            T.vo("vo_Reksai_RekSaiE_cast3D", 0.4)
            ctx.hits = {}
            T.hit(ctx, t, 1, { dmg = { calc = full and "EmpoweredDamageCalculation" or "BaseDamageCalculation", type = full and "true" or "physical" },
                vfx = { hit = full and "RekSai_E_hit_tar_full" or "RekSai_E_hit_tar" } })
            T.play(full and "sfx_Reksai_ReksaiE_hit_fullstacks" or "sfx_Reksai_ReksaiE_hit", 0.9)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Void Rush: an enemy she damaged in the last PreyMarkDuration seconds, within 1500; under the ground
    -- (untargetable) for CastBuffDuration, then an unstoppable leap at LeapMovementSpeed for RBaseDamageCalc +
    -- PercentHealthDamage% max health, landing ExtraDistance past them; Burrow's cooldown resets. Cast burrowed,
    -- she comes up without the knock-up.
    R = {
        name = "Void Rush", spell = "RekSaiR",
        kind = "custom",
        cd = { 120, 120, 100, 80, 80, 80, 80 }, cast = 0, range = 1500,
        snd = { cast = false, mis = false, hit = false },
        dv = { TravelDistancePercent = 0.4, ExtraDistance = 125, LeapMovementSpeed = 1400, VODistance = 4000, DamageCheckRadius = 1000, PreyMarkDuration = 5, RBaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, PercentHealthDamage = { 10, 15, 20, 25, 30, 35, 40 }, CastBuffDuration = 1.1, ADRatio = 1 },
        calc = {
            RBaseDamageCalc = function(T, v, c) return v("RBaseDamage") + v("ADRatio") * T.bonusAd() end,
        },
        canCast = function(T, ctx)
            ctx.target = RK.prey(T, ctx.player, ctx.aim)
            if not ctx.target then return false end
            ctx.dir = T.dirTo(ctx.player.Position, ctx.target.Position)
            return true
        end,
        fire = function(T, ctx)
            local p = RK.p(T)
            if p.burrowed then RK.unburrow(T, ctx.player, true) end
            T.play("sfx_Reksai_ReksaiR_OnCast", 0.9)
            T.vo("vo_Reksai_RekSaiR_OnBuffDeactivate", 0.5)
            for _, m in pairs(p.marks) do T.vfxStop(m.fx); m.fx = nil end
            RK.rush(T, ctx, ctx.target)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K)
            K.p = { fury = 0, combat = -9999, pause = -9999, burrowed = false, qLeft = 0, qN = 0, marks = {}, immune = {},
                    tunnels = {}, cd = { Q = { u = 0, b = 0 }, E = { u = 0, b = 0 } } }
            D.Q.onPress = true
        end,
        resource = function(T) return T.state().p.fury or 0, RK.MAX end,
        ghost = function(T) local K = T.state(); return K ~= nil and (K.p.burrowed or K.p.under) end,
        ignoreHit = function(T) local K = T.state(); return K ~= nil and K.p.under == true end,
        noAttack = function(T) local K = T.state(); return K ~= nil and K.p.burrowed end,
        noAutoAcquire = function(T) local K = T.state(); return K ~= nil and K.p.burrowed end,
        locomotion = function(T, moving)
            local K = T.state()
            if K and K.p.burrowed then return moving and "reksai_run_burrowed" or "reksai_idle01_burrowed", RK.BURROW_RUN end
        end,
        slotText = function(T, k)
            local K = T.state()
            if K and K.p.burrowed and k == "E" and RK.entrance(T, T.player()) then return "E" end
        end,
        attackAnim = function(T, n, player, t)
            local p = RK.p(T)
            if p.qLeft > 0 then
                p.qN = p.qN + 1
                local i = p.qN
                return i % 2 == 1 and "reksai_spell1" or "reksai_spell1_frenzy_mirror",
                    i == 1 and "sfx_Reksai_ReksaiQAttack" or ("sfx_Reksai_ReksaiQAttack" .. math.min(3, i))
            end
            if T.state().autoCrit then return "reksai_crit" .. (n % 2 + 1), "sfx_Reksai_ReksaiCritAttack" end
        end,
        onAutoHit = function(T, player, t)
            local p = RK.p(T)
            RK.fury(T, D.passive.dv.FuryFromAttacks)
            if p.qLeft > 0 and not t.isGrid then
                p.qLeft = p.qLeft - 1
                local sp, r = D.Q, T.rank("Q")
                local amt = T.calc(sp, "TotalDamageTooltip", r)
                T.vfx("RekSai_Q_BA_aoe_tar", { pos = t.Position })
                for _, e in ipairs(T.enemiesNear(t.Position, T.lu(sp.dv.AoERange))) do
                    if not e.isGrid then T.damage(player, e, amt, "physical") end
                end
                if p.qLeft <= 0 then T.endBuff("Q")
                else local b = T.state().buffs.Q; if b then b.left = b.total end end
            end
        end,
        onSpellHit = function(T, ctx, e)
            if ctx.key ~= "W" and not ctx.fury then ctx.fury = true; RK.fury(T, D.passive.dv.FuryFromAbilities) end
        end,
        dealing = function(T, e, dmg)
            if dmg > 0 then RK.mark(T, e); RK.fight(T) end
            return dmg
        end,
        onDamage = function(T) RK.fight(T) end,
        tick = function(T, player)
            local p, K = RK.p(T), T.state()
            for _, k in ipairs({ "Q", "E" }) do
                for _, f in ipairs({ "u", "b" }) do if p.cd[k][f] > 0 then p.cd[k][f] = p.cd[k][f] - 1 end end
            end
            for _, tn in ipairs(p.tunnels) do if tn.cd > 0 then tn.cd = tn.cd - 1 end end
            RK.sync(T)
            local dur = T.frames(D.R.dv.PreyMarkDuration)
            for h, m in pairs(p.marks) do
                if T.frame() - m.f > dur or not m.e:Exists() then T.vfxStop(m.fx); p.marks[h] = nil end
            end
            if p.burrowed then
                -- an attack command on an enemy in reach brings her up
                local t = T.S.attackTarget
                if T.validTarget(t) and K.s.W.cd <= 0 and player.Position:Distance(t.Position) <= T.lu(RK.ATTACK_REACH) + (t.Size or 10) then
                    RK.unburrow(T, player, false, t)
                    K.s.W.cd = T.frames(D.W.cd)
                end
                -- the heal: Fury into health while out of the fight
                local dv = D.passive.dv
                if p.fury > 0 and T.frame() - p.pause > T.frames(dv.PauseDuration) and T.H.hp < T.maxHp() then
                    local use = math.min(p.fury, RK.MAX / dv.HealDuration / T.FPS)
                    if not p.healFx then
                        p.healFx = T.vfx("RekSai_P_Heal", { model = true, track = dv.HealDuration })
                        T.play("sfx_Reksai_RekSaiPRegen_OnBuffActivate", 0.5)
                    end
                    p.fury = p.fury - use
                    T.heal(player, T.calc(D.passive, "HealAmount", 1) * use / RK.MAX)
                elseif p.healFx then T.vfxStop(p.healFx); p.healFx = nil end
            else
                if p.healFx then T.vfxStop(p.healFx); p.healFx = nil end
                if p.fury > 0 and T.frame() - p.combat > T.frames(RK.DECAY_DELAY) then
                    p.fury = math.max(0, p.fury - RK.DECAY / T.FPS)
                end
            end
            if p.fury >= RK.MAX and not p.fullFx then
                p.fullFx = T.vfx("RekSai_P_full_stack", { model = true, track = 1e6 })
                T.play("sfx_Reksai_ReksaiP_fullstacks", 0.6)
            elseif p.fury < RK.MAX and p.fullFx then T.vfxStop(p.fullFx); p.fullFx = nil end
        end,
        newRoom = function(T)
            local p = RK.p(T)
            p.tunnels, p.marks, p.immune = {}, {}, {}
            p.healFx, p.fullFx, p.under = nil, nil, false
            if p.burrowed then
                p.overlay = T.vfx("RekSai_Burrowed_W_overlay", { model = true, track = 1e6 })
                p.trail = T.vfx("RekSai_Burrowed_W_movement_idle", { model = true, track = 1e6 })
            end
        end,
    },
}) D = kit.def
