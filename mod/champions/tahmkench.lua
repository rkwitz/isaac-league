-- Tahm Kench. Numbers from ../reference/league/tahmkench (scripts/champ_info.py tahmkench), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local TK = {}
TK.Q_RANGE, TK.Q_W = 900, 140                   -- wiki: width 140
TK.W_RANGE = { 1000, 1000, 1050, 1100, 1150, 1200, 1250 }
TK.W_RADIUS, TK.W_BLINK, TK.W_STUCK = 275, 0.15, 0.65
TK.E_TICK = 0.264                               -- wiki: the grey health heals 10% max health every 0.264 s
TK.R_RANGE, TK.R_RECAST, TK.R_SPIT = 250, 1, 300

function TK.p(T) return T.state().p end

-- An Acquired Taste: stacks on any enemy here (Isaac has no champions), 5 s, then dropping one at a time
function TK.stacks(T, e) local s = TK.p(T).taste[GetPtrHash(e)]; return s and s.n or 0 end
function TK.stack(T, e)
    local p, pv = TK.p(T), D.passive.dv
    local h = GetPtrHash(e)
    local s = p.taste[h]
    if not s then s = { e = e, n = 0 }; p.taste[h] = s end
    s.n = math.min(pv.MaxStacks, s.n + 1)
    s.left, s.decay = T.frames(pv.Duration), 0
    TK.marker(T, s)
    if s.n == pv.MaxStacks then T.play("sfx_TahmKench_TahmKenchP_buffactivate", 0.6) end
end
function TK.marker(T, s)
    T.vfxStop(s.fx)
    s.fx = s.n > 0 and T.vfx("TahmKench_P_Marker0" .. s.n, { follow = s.e, height = T.midHeight(s.e) + 40 }) or nil
end
function TK.consume(T, e)
    local p = TK.p(T)
    local h = GetPtrHash(e)
    local s = p.taste[h]
    if s then T.vfxStop(s.fx); p.taste[h] = nil end
end
function TK.tasteTick(T)
    local p, pv = TK.p(T), D.passive.dv
    for h, s in pairs(p.taste) do
        if not s.e:Exists() or s.e:IsDead() then T.vfxStop(s.fx); p.taste[h] = nil
        elseif s.left > 0 then s.left = s.left - 1
        else
            s.decay = s.decay + 1
            if s.decay >= T.frames(pv.PerStackDecayTimer) then
                s.decay, s.n = 0, s.n - 1
                if s.n <= 0 then T.vfxStop(s.fx); p.taste[h] = nil else TK.marker(T, s) end
            end
        end
    end
end

-- Tongue Lash: damage (and the passive's as a separate hit), slow, heal; on 3 stacks a stun, or a devour if Devour
-- was pressed while the tongue flew
function TK.lash(T, ctx, t)
    local p, sp, player = TK.p(T), D.Q, ctx.player
    T.damage(player, t, T.calc(sp, "TotalDamage", ctx.rank), "magic", true)
    T.damage(player, t, T.calc(D.passive, "TotalDamage", 1), "magic", true)
    T.slow(t, sp.dv.SlowAmount, sp.dv.SlowDuration)
    T.vfx("TahmKench_Q_Tar", { follow = t, height = T.midHeight(t) })
    T.vfx("TahmKench_Q_Slow", { follow = t, height = T.midHeight(t), track = sp.dv.SlowDuration })
    T.play("sfx_TahmKench_TahmKenchQMissile_hit", 0.9)
    local hp, max = T.H.hp, T.maxHp(player)
    T.heal(player, T.val(sp.dv.BaseHeal, ctx.rank) + T.val(sp.dv.PercentHealthHealing, ctx.rank) * math.max(0, max - hp))
    T.vfx("TahmKench_Q_Heal_Tar", { model = true })
    T.play("sfx_TahmKench_TahmKenchQ_heal", 0.6)
    if TK.stacks(T, t) >= D.passive.dv.MaxStacks then
        if p.rQueued and TK.canDevour(T, t) and T.spend(T.costOf(D.R, T.rank("R"))) then
            p.rQueued = nil
            T.pull(t, player.Position, t.Position:Distance(player.Position) / T.lu(1))
            TK.devour(T, player, t, T.rank("R"))
            return
        end
        TK.consume(T, t)
        T.stun(t, sp.dv.StunDuration)
        T.vfx("TahmKench_Q_StunTar", { follow = t, height = T.midHeight(t), track = sp.dv.StunDuration })
        T.play("sfx_TahmKench_TahmKenchQMissile_stun", 0.9)
    else
        TK.stack(T, t)
    end
end

-- Abyssal Dive: a 1.35 s locked channel, then (after 0.15 s under) he surfaces at the spot: damage and a 1 s
-- knock-up within 275; he can't act for 0.65 s after
function TK.surface(T, ctx, to)
    local sp, player = D.W, ctx.player
    local room = Game():GetRoom()
    if room:GetGridCollisionAtPos(to) ~= GridCollisionClass.COLLISION_NONE then to = room:FindFreeTilePosition(to, 0) end
    player.Position = to
    T.vfx("TahmKench_W_Impact", { pos = to })
    T.play("sfx_TahmKench_TahmKenchW_arrive", 1)
    local champ = false
    for _, e in ipairs(T.enemiesNear(to, T.lu(TK.W_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(sp, "TotalDamage", ctx.rank), "magic", true)
            T.knockUp(e, sp.dv.KnockUpDuration)
            T.stun(e, sp.dv.KnockUpDuration)
            if T.isChampion(e) then champ = true end
        end
    end
    if champ then
        local st = T.state().s.W
        st.cd = math.floor(st.cd * (1 - T.val(sp.dv.ChampRefund, ctx.rank)))
        T.restoreMana(T.costOf(sp, ctx.rank) * T.val(sp.dv.ChampRefund, ctx.rank))
    end
    T.playAction("spell2_channel_arrive", 1, nil, false)
    T.channel({ key = "W", seconds = TK.W_STUCK, lock = true })
end

-- Thick Skin: a share of damage taken becomes grey health; 4 s untouched (and the active ready) it heals him for
-- GreyHealthHealingRatio of it, 10% max health every 0.264 s
function TK.greyTick(T, player)
    local p, sp = TK.p(T), D.E
    if p.quiet > 0 then p.quiet = p.quiet - 1 end
    if p.grey <= 0 or p.quiet > 0 or T.state().s.E.cd > 0 then return end
    p.greyT = p.greyT + 1
    if p.greyT < T.frames(TK.E_TICK) then return end
    p.greyT = 0
    local use = math.min(p.grey, sp.dv.MaxHPHealRatio * T.maxHp(player))
    p.grey = p.grey - use
    T.heal(player, use * T.calc(sp, "GreyHealthHealingRatio", math.max(1, T.rank("E"))))
    if not p.healFx then
        p.healFx = T.vfx("TahmKench_E_HealthBuff", { model = true, track = 1 })
        T.play("sfx_TahmKench_TahmKenchE_heal", 0.6)
    end
    if p.grey <= 0 then p.healFx = nil end
end

-- Devour: an enemy with 3 stacks within 250 (bosses are too big) is swallowed for up to 3 s (he's slowed 40%); the
-- recast after 1 s, or the end, spits it 300 ahead for BaseDamage + PercentHPDamage of its max health
function TK.canDevour(T, e)
    return e and not e.isGrid and T.validTarget(e) and not e:IsBoss() and TK.stacks(T, e) >= D.passive.dv.MaxStacks
end
function TK.target(T, player, aim)
    local best, bd
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(TK.R_RANGE) + 60)) do
        if TK.canDevour(T, e) and e.Position:Distance(player.Position) - e.Size - player.Size <= T.lu(TK.R_RANGE) then
            local d = e.Position:Distance(aim)
            if not bd or d < bd then best, bd = e, d end
        end
    end
    return best
end
function TK.devour(T, player, e, rank, shown)   -- shown: the cast already plays the clip
    local p, sp = TK.p(T), D.R
    TK.consume(T, e)
    p.r = { e = e, rank = rank, t = 0, coll = e.EntityCollisionClass,
            fx = T.vfx("TahmKench_R_DevourAvatar", { model = true, track = sp.dv.EnemyDuration }),
            slow = T.vfx("TahmKench_R_SelfSlow", { model = true, track = sp.dv.EnemyDuration }) }
    e.Visible = false
    e.EntityCollisionClass = EntityCollisionClass.ENTCOLL_NONE
    T.stun(e, sp.dv.EnemyDuration + 0.5)
    T.state().s.R.recast = { left = T.frames(sp.dv.EnemyDuration), text = "R", rank = rank,
        onExpire = function(T, rc) TK.spit(T, T.player(), nil) end }
    T.startCd("R")
    if not shown then T.playAction("tahmkench_spell4_short", 1, nil, false) end
    T.play("sfx_TahmKench_TahmKenchRTargetEnemy_buffactivate", 1)
end
function TK.spit(T, player, aim)
    local p, sp = TK.p(T), D.R
    local r = p.r
    if not r then return end
    p.r = nil
    T.state().s.R.recast = nil
    T.vfxStop(r.fx); T.vfxStop(r.slow)
    local e = r.e
    if not e:Exists() then return end
    local dir = aim and T.dirTo(player.Position, aim) or (player.Velocity:Length() > 0.3 and player.Velocity:Normalized() or Vector(0, 1))
    local room = Game():GetRoom()
    local to = player.Position
    for d = 10, T.lu(TK.R_SPIT), 10 do
        local q = player.Position + dir * d
        if not room:IsPositionInRoom(q, 0) or room:GetGridCollisionAtPos(q) ~= GridCollisionClass.COLLISION_NONE then break end
        to = q
    end
    e.Position, e.Velocity = to, Vector(0, 0)
    e.Visible = true
    e.EntityCollisionClass = r.coll
    T.stun(e, 0.01)
    T.damage(player, e, math.max(0, T.val(sp.dv.BaseDamage, r.rank)), "magic", true)
    T.maxHpDamage(player, e, T.calc(sp, "PercentHPDamage", r.rank), "magic")
    T.vfx("TahmKench_R_Spit", { pos = to })
    T.playAction("tahmkench_spit", 1, dir, false)
    T.play("sfx_TahmKench_TahmKenchR_buffdeactivate", 0.9)
    T.vo("vo_TahmKench_Spell3DREnd", 0.5)
end
function TK.rTick(T, player)
    local r = TK.p(T).r
    if not r then return end
    r.t = r.t + 1
    if not r.e:Exists() or r.e:IsDead() then TK.p(T).r = nil; T.state().s.R.recast = nil; T.vfxStop(r.fx); T.vfxStop(r.slow); return end
    r.e.Position, r.e.Velocity = player.Position, Vector(0, 0)
end

local kit = T.define("tahmkench", {
    name = "TahmKench", event = "TahmKench",
    base = { hp = 640, hpLvl = 103, regen = 6.5, regenLvl = 0.55, ad = 56, adLvl = 3.2, armor = 39, armorLvl = 4.7, mr = 32, mrLvl = 2.05, ms = 335, range = 175, as = 0.658, asLvl = 0.025, windupOffset = 0 },
    mana = { 325, 50, 1.6, 0.2 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "tahmkench_idle1", run = "tahmkench_run", death = "tahmkench_death", runSpeed = 263.8,   -- the run clip's own speed (feet) x skin scale
        spawn = "tahmkench_respawn",   -- played in the recall arrival beam
        len = {
            spell2_channel_arrive = 1.23, tahmkench_attack1 = 2.5, tahmkench_attack2 = 2.5, tahmkench_attack3 = 2.5,
            tahmkench_channel = 1.03, tahmkench_channel_windup = 1.37, tahmkench_crit = 2.5, tahmkench_dance = 7.7,
            tahmkench_death = 3.33, tahmkench_idle1 = 15.4, tahmkench_idle_aggro = 3.23, tahmkench_idle_aggro_toidle = 2.93,
            tahmkench_idlein = 6.27, tahmkench_idlein_aggro = 0.5, tahmkench_joke = 8.23, tahmkench_laugh = 4.23,
            tahmkench_recall = 9.33, tahmkench_respawn = 1.2, tahmkench_run = 1.23, tahmkench_run_aggro = 2.43,
            tahmkench_run_haste = 1.63, tahmkench_run_slow = 1.23, tahmkench_run_spell2 = 1.63, tahmkench_run_spell2_fast = 1.63,
            tahmkench_run_spell4 = 1.63, tahmkench_run_spell4_fast = 1.63, tahmkench_spell1 = 0.57, tahmkench_spell1_alt = 0.57,
            tahmkench_spell1_alt_out = 0.37, tahmkench_spell1_alt_out_toidle = 2.27, tahmkench_spell1_alt_up = 0.57, tahmkench_spell1_out = 0.37,
            tahmkench_spell1_out_toidle = 2.27, tahmkench_spell1_up = 0.57, tahmkench_spell2_channel = 1.4, tahmkench_spell3 = 1,
            tahmkench_spell4_alt = 1.53, tahmkench_spell4_alt_short = 1.53, tahmkench_spell4_cast2 = 0.6, tahmkench_spell4_long = 1.53,
            tahmkench_spell4_short = 1.53, tahmkench_spit = 0.6, tahmkench_taunt = 4.33,
        },
        impact = { tahmkench_attack1 = 10, tahmkench_attack2 = 10, tahmkench_attack3 = 10, tahmkench_crit = 10 },   -- castFrame
    },
    attack = {
        anims = { "tahmkench_attack1", "tahmkench_attack2", "tahmkench_attack3" }, crit = "tahmkench_crit",
        snd = { "sfx_TahmKench_TahmKenchBasicAttack", "sfx_TahmKench_TahmKenchBasicAttack2", "sfx_TahmKench_TahmKenchBasicAttack3" },
        hit = "TahmKench_BA_Tar",
    },
    greet = "vo_TahmKench_Move2DFirst",
    killVo = "vo_TahmKench_Laugh3DGeneral",
    -- An Acquired Taste: the bonus damage and stacks in onAutoHit (TK.stack), TK.tasteTick
    passive = {
        name = "An Acquired Taste",
        dv = { Duration = 5, MaxStacks = 3, PerStackDecayTimer = 1, APRatioPer100BonusHP = 0.0125 },
        calc = {
            TotalDamage = function(T, v, c) return T.breakpoints(5, 5, { { 12, 0, 5 } }) + 0.04 * T.bonusHp() + ((v("APRatioPer100BonusHP") * T.bonusHp()) * (0.01)) * T.ap() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Tongue Lash: TK.lash
    Q = {
        name = "Tongue Lash", spell = "TahmKenchQ",
        kind = "custom",
        cd = { 7.5, 7, 6.5, 6, 5.5, 5, 4.5 }, cost = { 50, 46, 42, 38, 34, 30 }, cast = 0.25, anim = "tahmkench_spell1", range = TK.Q_RANGE, speed = 2800,
        snd = { cast = "sfx_TahmKench_TahmKenchQ_OnCast", mis = false, hit = false },
        vfx = { tell = "TahmKench_Q_Indicator", cast = "TahmKench_Q_Cas" },
        dv = { BaseDamage = { 30, 75, 120, 165, 210, 255, 300 }, SlowAmount = 0.5, SlowDuration = 2, StunDuration = 1.5, PercentHealthHealing = { 0.045, 0.05, 0.055, 0.06, 0.065, 0.07, 0.075 }, BaseHeal = { 0, 10, 20, 30, 40, 50, 60 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 1 * T.ap() end,
        },
        fire = function(T, ctx)
            local p = TK.p(T)
            local m
            m = T.launch(ctx, { dir = ctx.dir, range = TK.Q_RANGE, speed = ctx.sp.speed, width = TK.Q_W, height = 60, vfx = "TahmKench_Q_Mis",
                onArrive = function(T, c, t)
                    if p.qm == m then p.qm = nil end
                    if not t.isGrid and T.validTarget(t) then TK.lash(T, c, t) end
                    p.rQueued = nil
                end })
            m.onEnd = function(T, c, pos) if p.qm == m then p.qm = nil end; p.rQueued = nil end
            p.qm = m
            T.playAction("tahmkench_spell1_out", 1, ctx.dir, false)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Abyssal Dive: the channel here, TK.surface
    W = {
        name = "Abyssal Dive", spell = "TahmKenchW",
        kind = "custom",
        cd = { 22, 21, 20, 19, 18, 17, 16 }, cost = { 60, 75, 90, 105, 120, 135 }, cast = 0, range = 1250,
        snd = { cast = "sfx_TahmKench_TahmKenchW_OnCast", mis = false, hit = false },
        vfx = { cast = "TahmKench_W_Cas" },
        dv = { BaseDamage = { 65, 100, 135, 170, 205, 240, 275 }, KnockUpDuration = 1, AoEDelayFromChannelStart = 1.5, TotalTime = 2, ChannelTime = 1.35, EnemyWarningDelayFromChannelStart = 0.75, ChampRefund = { 0.375, 0.4, 0.425, 0.45, 0.475, 0.5, 0.525 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 1.5 * T.ap() end,
        },
        canCast = function(T, ctx) return TK.p(T).r == nil end,
        fire = function(T, ctx)
            local p, sp, player = TK.p(T), ctx.sp, ctx.player
            local to = T.clamp(player.Position, ctx.aim, T.val(TK.W_RANGE, ctx.rank))
            local warn = T.vfx("TahmKench_W_ImpactWarning_Enemy", { pos = to, track = sp.dv.ChannelTime + TK.W_BLINK })
            T.channel({ key = "W", seconds = sp.dv.ChannelTime, lock = true, anim = "tahmkench_spell2_channel",
                onEnd = function(T, ch, reason)
                    if reason ~= nil then T.vfxStop(warn); return end
                    p.wPend = { ctx = ctx, to = to, left = T.frames(TK.W_BLINK), warn = warn }
                end })
            T.play("sfx_TahmKench_TahmKenchW_warning", 0.6)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Thick Skin: grey health in onDamage, healed in TK.greyTick; the active turns it into a shield
    E = {
        name = "Thick Skin", spell = "TahmKenchE",
        kind = "self",
        cd = 3, cost = 0, cast = 0.25, anim = "tahmkench_spell3",
        snd = { cast = "sfx_TahmKench_TahmKenchE_OnCast", mis = false, hit = false },
        dv = { ShieldDuration = 2.5, OOCTimer = 4, GreyHealthRatio = { 0.07, 0.15, 0.23, 0.31, 0.39, 0.47, 0.55 }, MaxHPHealRatio = 0.1, GreyHealthRatioEnhanced = { 0.4, 0.42, 0.44, 0.46, 0.48, 0.5, 0.52 }, EnhancedThreshold = 2, ThresholdRadius = 2400 },
        calc = {
            GreyHealthHealingRatio = function(T, v, c) return T.byLevel(0.6, 1) end,
            GreyHealthMaximum = function(T, v, c) return 3 * T.maxHp() end,
        },
        pct = { GreyHealthHealingRatio = true },
        canCast = function(T, ctx) return TK.p(T).grey > 0 end,
        fire = function(T, ctx)
            local p, sp = TK.p(T), ctx.sp
            T.shield(p.grey, sp.dv.ShieldDuration)
            p.grey = 0
            T.vfx("TahmKench_E_Shield", { model = true, track = sp.dv.ShieldDuration })
            T.play("sfx_TahmKench_TahmKenchEShield_buffactivate", 0.8)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Devour: TK.target, TK.devour, TK.spit, TK.rTick
    R = {
        name = "Devour", spell = "TahmKenchRWrapper",
        kind = "custom", cdAfter = true,
        cd = { 140, 120, 100, 80, 60, 40, 20 }, cost = 100, cast = 0.25, anim = "tahmkench_spell4_short", range = TK.R_RANGE,
        snd = { cast = "sfx_TahmKench_TahmKenchR_OnCast", mis = false, hit = false },
        vfx = { cast = "TahmKench_R_Cas" },
        dv = { EnemyDuration = 3, BaseDamage = { -50, 100, 250, 400, 550, 700, 850 }, AllyDuration = 3, BaseShield = { 500, 650, 800, 950, 1100, 1250, 1400 }, SlowAmount = 0.4, BasePercentHPDamage = 0.15, DataCooldown = { 140, 120, 100, 80, 60, 40, 20 }, DataManaCost = 100, SpitOutRangeAlly = 300, SpitOutRangeEnemy = 300, CastTime = 0.25, MinimumAllyDuration = 1, AllySpeedAmount = 0.6, ShieldDecayPerSecond = 200 },
        calc = {
            PercentHPDamage = function(T, v, c) return v("BasePercentHPDamage") + 0.0007 * T.ap() end,
            TotalShield = function(T, v, c) return v("BaseShield") + 1 * T.ap() end,
            CDCalc = function(T, v, c) return (v("DataCooldown")) * (1) end,
        },
        pct = { PercentHPDamage = true },
        canCast = function(T, ctx)
            local p = TK.p(T)
            ctx.target = TK.target(T, ctx.player, ctx.aim)
            if not ctx.target and p.qm then p.rQueued = true end   -- the tongue may still land on a 3-stack enemy
            return ctx.target ~= nil
        end,
        fire = function(T, ctx)
            local t = ctx.target
            if not TK.canDevour(T, t) then T.startCd("R"); return end
            TK.devour(T, ctx.player, t, ctx.rank, true)
        end,
        recast = function(T, rc, player, aim)
            local r = TK.p(T).r
            if not r or r.t < T.frames(TK.R_RECAST) then return false end
            TK.spit(T, player, aim)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { taste = {}, grey = 0, quiet = 0, greyT = 0 } end,
        newRoom = function(T)
            local p = TK.p(T)
            for _, s in pairs(p.taste) do T.vfxStop(s.fx) end
            p.taste, p.wPend, p.qm, p.rQueued = {}, nil, nil, nil
            if p.r then T.vfxStop(p.r.fx); T.vfxStop(p.r.slow); p.r = nil; T.state().s.R.recast = nil end
        end,
        onDamage = function(T, player, dmg)
            local p, sp = TK.p(T), D.E
            p.quiet = T.frames(sp.dv.OOCTimer)
            local rank = T.rank("E")
            if rank <= 0 or dmg <= 0 then return end
            p.grey = math.min(T.calc(sp, "GreyHealthMaximum", rank), p.grey + T.val(sp.dv.GreyHealthRatio, rank) * dmg)
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid or not T.validTarget(t) then return end
            T.damage(player, t, T.calc(D.passive, "TotalDamage", 1), "magic", false)
            TK.stack(T, t)
        end,
        speedMult = function(T)
            local K = T.state()
            if K and K.p.r then return 1 - D.R.dv.SlowAmount end
            return 1
        end,
        locomotion = function(T, moving)
            local K = T.state()
            if K and K.p.r and moving then return "tahmkench_run_spell4", D.anims.runSpeed end
        end,
        slotText = function(T, k) if k == "E" and TK.p(T).grey >= 1 then return tostring(math.floor(TK.p(T).grey)) end end,
        tick = function(T, player)
            local p = TK.p(T)
            TK.tasteTick(T)
            TK.greyTick(T, player)
            TK.rTick(T, player)
            local w = p.wPend
            if w then
                w.left = w.left - 1
                if w.left <= 0 then p.wPend = nil; T.vfxStop(w.warn); TK.surface(T, w.ctx, w.to) end
            end
        end,
    },
}) D = kit.def
