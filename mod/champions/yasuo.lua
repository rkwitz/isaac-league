-- Yasuo. Numbers from ../reference/league/yasuo (scripts/champ_info.py yasuo), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local YA = {}
YA.CRIT_MOD = 0.95                                       -- passive CritDamageMod: his crits deal 95% of the usual
YA.FLOW_MAX, YA.FLOW_PER = 100, { 59, 52.5, 46 }         -- wiki: 1 Flow per 59 / 52.5 / 46 units (levels 1 / 7 / 13: guess)
YA.SHIELD_SEC = 1                                        -- wiki: the Flow shield lasts 1 s
YA.Q_STACKS, YA.Q_KNOCKUP = 2, 0.9                       -- wiki: 0.9 s (the bin's 1 is KnockUpDurationTOOLTIPONLY)
YA.Q_AS_CAP = 1.11                                       -- wiki: 4 -> 1.33 s; cast 0.35 -> 0.175 (whirlwind -> 0.28) at 111% bonus AS
YA.Q_STAB_W, YA.Q_WIND_W, YA.Q_WIND_SPEED = 55, 90, 1200 -- YasuoQ1Wrapper / YasuoQ3Mis mLineWidth, YasuoQ3Mis speed
YA.EQ_RADIUS = 215                                       -- wiki: the circle cast during Sweeping Blade
YA.E_DIST = 475                                          -- the dash's fixed length (castRange)
YA.E_SPEED, YA.E_MS = 750, 0.6                           -- BaseDashSpeed + 60% of his move speed (wiki)
YA.W_SPEED, YA.W_ACCEL, YA.W_PUSH, YA.W_DRIFT = 850, 1200, 0.6, 50   -- YasuoWMovingWallMis; wiki: 0.6 s, then 50 units
YA.R_HOLD, YA.R_HIT = 1, 0.86                            -- RKnockupDuration; YasuoRKnockUpCombo castFrame 25.85 (30 fps)

-- how far bonus attack speed has taken Steel Tempest toward its floor
function YA.qFrac(T) return math.max(0, math.min(1, T.bonusAs() / YA.Q_AS_CAP)) end
function YA.qCd(T) return 4 - (4 - 1.33) * YA.qFrac(T) end

-- Gathering Storm: Steel Tempest hits give a stack (6 s); at 2 the next cast is the whirlwind
function YA.stack(T)
    local p = T.state().p
    p.qStacks = math.min(YA.Q_STACKS, p.qStacks + 1)
    p.qLeft = T.frames(D.Q.dv.GatheringStormDuration)
    if p.qStacks >= YA.Q_STACKS and not p.qFx then
        p.qFx = T.vfx("Yasuo_Q_wind_ready_buff", { model = true, track = D.Q.dv.GatheringStormDuration })
        T.vfx("Yasuo_Q3_Hand", { model = true, track = D.Q.dv.GatheringStormDuration })
        T.play("sfx_Yasuo_YasuoQ3W_OnBuffActivate", 0.7)
    end
end
function YA.clearStacks(T)
    local p = T.state().p
    if p.qFx then T.vfxStop(p.qFx); T.play("sfx_Yasuo_YasuoQ3W_OnBuffDeactivate", 0.5) end
    p.qStacks, p.qLeft, p.qFx = 0, 0, nil
end

-- Steel Tempest's damage: it can crit (at his 95%)
function YA.qDamage(T, rank)
    local crit = math.random() < T.crit()
    return T.calc(D.Q, crit and "TotalDamageCrit" or "TotalDamage", rank), crit
end

-- the whirlwind: 1100 out, through everything, knocking up
function YA.whirlwind(T, ctx)
    local player, sp = ctx.player, ctx.sp
    local dmg = T.calc(D.Q, "TotalDamage", ctx.rank)
    YA.clearStacks(T)
    T.play("sfx_Yasuo_YasuoQ3W_OnCast", 0.9)
    T.play("sfx_Yasuo_YasuoQ3W_missilelaunch", 0.8)
    T.vo("vo_Yasuo_YasuoQ3Wrapper_cast3D", 1)
    ctx.hits = {}
    T.launch(ctx, { dir = ctx.dir, range = D.Q.dv.TornadoRange, speed = YA.Q_WIND_SPEED, width = YA.Q_WIND_W, pierce = true,
        vfx = "Yasuo_Q_wind_mis", height = 0,
        spec = { onHit = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            T.damage(player, e, dmg, "physical", true)
            T.knockUp(e, YA.Q_KNOCKUP)
            T.vfx("Yasuo_Q_wind_hit_tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Yasuo_YasuoQ3W_hit", 0.8)
        end } })
end

-- the stab: a 450 line, everything in it
function YA.stab(T, ctx)
    local player, p = ctx.player, T.state().p
    local dmg, crit = YA.qDamage(T, ctx.rank)
    local second = p.qStacks >= 1
    T.play(second and "sfx_Yasuo_YasuoQ2_OnCast" or "sfx_Yasuo_YasuoQW_OnCast", 0.9)
    T.vo(second and "vo_Yasuo_YasuoQ2_cast3D" or "vo_Yasuo_YasuoQ1_cast3D", 0.5)
    T.vfx(second and "Yasuo_Q_WindStrike_02" or "Yasuo_Q_WindStrike", { pos = player.Position, dir = ctx.dir })
    local hit = false
    for _, e in ipairs(T.inLine(player.Position, ctx.dir, T.lu(D.Q.dv.StabRange), T.lu(YA.Q_STAB_W))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, dmg, "physical", true)
            T.vfx(crit and "Yasuo_BA_Crit_hit_01" or "Yasuo_Q_hit_tar", { follow = e, height = T.midHeight(e) })
            hit = true
        end
    end
    if hit then T.play("sfx_Yasuo_YasuoQ_hit", 0.9); YA.stack(T) end
end

-- Steel Tempest at the end of Sweeping Blade: a circle around him, knocking up with 2 stacks
function YA.eq(T, player)
    local p, rank = T.state().p, T.rank("Q")
    local wind = p.qStacks >= YA.Q_STACKS
    local dmg, crit = YA.qDamage(T, rank)
    if wind then dmg = T.calc(D.Q, "TotalDamage", rank); crit = false end
    T.state().s.Q.cd = T.frames(YA.qCd(T))
    T.playAction("yasuo_spell1_dash", 1, nil, true)
    T.vfx(wind and "Yasuo_EQ3_cas" or "Yasuo_EQ_cas", { pos = player.Position })
    T.vfx("Yasuo_EQ_SwordGlow", { model = true })
    T.play("sfx_Yasuo_YasuoEQComboSoundHit_OnBuffActivate", 0.9)
    T.vo(wind and "vo_Yasuo_YasuoQ3Wrapper_cast3D" or "vo_Yasuo_YasuoQ1_cast3D", 0.6)
    local hit = false
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(YA.EQ_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, dmg, "physical", true)
            if wind then T.knockUp(e, YA.Q_KNOCKUP) end
            T.vfx(wind and "Yasuo_Q_wind_hit_tar" or (crit and "Yasuo_BA_Crit_hit_01" or "Yasuo_Q_hit_tar"), { follow = e, height = T.midHeight(e) })
            hit = true
        end
    end
    if hit then T.play("sfx_Yasuo_YasuoEQComboSoundHit_OnHit", 0.9) end
    if wind then YA.clearStacks(T) elseif hit then YA.stack(T) end
end

-- Wind Wall: drifts out (850, slowing at 1200 for 0.6 s, then 50 more over the rest) and deletes enemy shots that
-- reach it
function YA.tickWall(T, w)
    w.t = w.t + 1
    local s = w.t / T.FPS
    local along
    if s <= YA.W_PUSH then along = YA.W_SPEED * s - YA.W_ACCEL * s * s / 2
    else
        local p0 = YA.W_SPEED * YA.W_PUSH - YA.W_ACCEL * YA.W_PUSH * YA.W_PUSH / 2
        along = p0 + YA.W_DRIFT * (s - YA.W_PUSH) / (D.W.dv.WallLife - YA.W_PUSH)
    end
    w.pos = w.from + w.dir * T.lu(along)
    T.moveVfx(w.fx, w.pos, w.dir)
    local side = Vector(-w.dir.Y, w.dir.X)
    local half, thick = T.lu(w.width / 2), T.lu(D.W.dv.Thickness / 2)
    for _, ent in ipairs(Isaac.FindInRadius(w.pos, half + 40, EntityPartition.BULLET)) do
        local pr = ent:ToProjectile()
        if pr and not pr:IsDead() then
            local d = pr.Position - w.pos
            if math.abs(d:Dot(w.dir)) <= thick + pr.Size and math.abs(d:Dot(side)) <= half then
                T.vfx("Yasuo_W_Windwall_big_impact", { pos = pr.Position })
                T.play("sfx_Yasuo_YasuoWMovingWall_hit", 0.5)
                pr:Remove()
            end
        end
    end
    return w.t >= T.frames(D.W.dv.WallLife)
end

-- Way of the Wanderer: Flow from distance moved; at full, a hit is met by a 1 s shield
function YA.flowPer(T)
    local l = T.level()
    return YA.FLOW_PER[l >= 13 and 3 or (l >= 7 and 2 or 1)]
end

local kit = T.define("yasuo", {
    base = { hp = 590, hpLvl = 110, regen = 6.5, regenLvl = 0.9, ad = 60, adLvl = 2.5, armor = 32, armorLvl = 4.6, mr = 32, mrLvl = 2.05, ms = 345, range = 175, as = 0.697, asLvl = 0.035, windupOffset = -0.08 },
    -- resource type 11: Flow (hooks.resource)
    anims = {
        idle = "yasuo_idle1", run = "yasuo_run1", death = "yasuo_death", runSpeed = 397.5,   -- the run clip's own speed (feet) x skin scale
        spawn = "yasuo_recall_winddown",   -- played in the recall arrival beam
        len = {
            yasuo_attack1 = 1.7, yasuo_attack2 = 1.67, yasuo_attack3 = 1.67, yasuo_attack4 = 1.67,
            yasuo_channel = 1.37, yasuo_channel_windup = 1.37, yasuo_dance_in = 3.83, yasuo_dance_loop = 9.1,
            yasuo_death = 3, yasuo_idle1 = 13.37, yasuo_idle2 = 8.5, yasuo_idle_in = 1.53,
            yasuo_idle_in_sheathed = 1.7, yasuo_idle_out = 4.13, yasuo_joke = 7.77, yasuo_laugh = 4.03,
            yasuo_recall = 6.7, yasuo_recall_loop = 1.2, yasuo_recall_winddown = 0.07, yasuo_run1 = 0.93,
            yasuo_run2 = 0.97, yasuo_run_fast_in = 1.03, yasuo_run_fast_in_sheathed = 0.37, yasuo_run_fast_loop = 1.03,
            yasuo_run_haste = 1.2, yasuo_run_haste_out = 2.9, yasuo_run_out = 2.73, yasuo_run_out_loop = 0.93,
            yasuo_sheath_run = 1.8, yasuo_sheath_run_haste = 1.97, yasuo_spell1_dash = 1.03, yasuo_spell1_wind = 1.03,
            yasuo_spell1a = 1, yasuo_spell1b = 1, yasuo_spell1c = 1.03, yasuo_spell2 = 0.73,
            ["yasuo_spell2_-180"] = 1, ["yasuo_spell2_-90"] = 1.03, yasuo_spell2_0 = 0.73, yasuo_spell2_180 = 1.03,
            yasuo_spell2_90 = 1, yasuo_spell3 = 1.1, yasuo_spell4 = 1.4, yasuo_taunt = 7.4,
        },
        impact = { yasuo_attack1 = 8, yasuo_attack2 = 8, yasuo_attack3 = 8, yasuo_attack4 = 8 },   -- castFrame
    },
    attack = {
        anims = { "yasuo_attack1", "yasuo_attack2", "yasuo_attack3", "yasuo_attack4" }, crit = "yasuo_attack4",
        snd = { "sfx_Yasuo_YasuoBasicAttack", "sfx_Yasuo_YasuoBasicAttack2", "sfx_Yasuo_YasuoBasicAttack3", "sfx_Yasuo_YasuoBasicAttack4" },
        hit = "Yasuo_BA_hit_tar_01", critHit = "Yasuo_BA_Crit_hit_04",
    },
    greet = "vo_Yasuo_Move2DStandard",
    killVo = "vo_Yasuo_Laugh3DGeneral",
    -- Way of the Wanderer: double crit chance (crit over 100% is 0.5 AD per 1%), crits at 95%; Flow (YA.flowPer)
    passive = {
        name = "Way of the Wanderer",
        dv = { YasuoCritToAD = 50, CritChanceMultiplier = 1, CritDamageMod = 0.95 },
        calc = {
            ShieldValue = function(T, v, c) return T.byLevel(125, 600) end,
            CurrentCritDamage = function(T, v, c) return v("CritDamageMod") * (1 + T.critDamage()) end,
        },
        pct = { CurrentCritDamage = true },
        ready = function(T) return (T.state().p.flow or 0) >= YA.FLOW_MAX end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Steel Tempest: a stab (450, YA.stab) that stacks Gathering Storm; at 2 stacks a whirlwind (1100, YA.whirlwind)
    -- that knocks up; during Sweeping Blade a circle (YA.eq). Bonus attack speed shortens its cooldown and cast
    Q = {
        name = "Steel Tempest", spell = "YasuoQ1Wrapper",
        kind = "custom",
        cd = 4, cast = 0.35, anim = "yasuo_spell1a", range = 450,
        snd = { cast = false, mis = false, hit = false },
        dv = { BaseDamage = { -5, 20, 45, 70, 95, 120, 145 }, StabRange = 450, TornadoRange = 1100, Cooldown = 4, StabWidth = 80, SpinWidth = 260, GatheringStormDuration = 6, KnockUpDurationTOOLTIPONLY = 1, ADRatio = 1 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.totalAd() end,
            TotalDamageCrit = function(T, v, c) return v("BaseDamage") + v("ADRatio") * (1 + T.critDamage()) * YA.CRIT_MOD * T.totalAd() end,
        },
        canCast = function(T, ctx)
            local p, f = T.state().p, YA.qFrac(T)
            local wind = p.qStacks >= YA.Q_STACKS
            ctx.wind = wind
            ctx.sp.cast = wind and 0.35 - 0.07 * f or 0.35 - 0.175 * f
            ctx.sp.anim = wind and "yasuo_spell1_wind" or (p.qStacks >= 1 and "yasuo_spell1b" or "yasuo_spell1a")
            ctx.sp.animRate = 0.35 / ctx.sp.cast
            T.vfx(wind and "Yasuo_Q3_Hand" or "Yasuo_Q_Hand", { model = true })
            return true
        end,
        fire = function(T, ctx)
            T.state().s.Q.cd = T.frames(YA.qCd(T))
            if ctx.wind then YA.whirlwind(T, ctx) else YA.stab(T, ctx) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Wind Wall: a wall Width wide that drifts out for WallLife s deleting enemy shots (YA.tickWall)
    W = {
        name = "Wind Wall", spell = "YasuoW",
        kind = "custom",
        cd = { 27, 25, 23, 21, 19, 17, 15 }, anim = "yasuo_spell2_0", range = 450,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Yasuo_YasuoW_cast3D", voChance = 1,
        dv = { WallLife = 4, Width = { 250, 320, 390, 460, 530, 600, 670 }, TravelRange = 450, BubbleRadius = 300, Thickness = 100, Effect1Amount = { 10, 15, 20, 25, 30, 35, 40 }, Effect2Amount = { 30, 60, 90, 120, 150, 180, 210 }, Effect3Amount = { 0, 3, 6, 9, 12, 15, 18 }, Effect4Amount = { 250, 300, 350, 400, 450, 500, 550 }, Effect5Amount = { 250, 320, 390, 460, 530, 600, 670 } },
        fire = function(T, ctx)
            local player, r = ctx.player, ctx.rank
            local w = { from = player.Position, pos = player.Position, dir = ctx.dir, t = 0, width = T.val(ctx.sp.dv.Width, r) }
            w.fx = T.vfx("Yasuo_W_windwall" .. math.max(1, math.min(5, r)), { pos = w.pos, dir = w.dir, track = 1 })
            T.vfx("Yasuo_W_windwall_activate", { pos = player.Position, dir = ctx.dir })
            T.play("sfx_Yasuo_YasuoWMovingWall_OnCast", 0.9)
            T.play("sfx_Yasuo_YasuoWMovingWall_buffactivate", 0.7)
            local p = T.state().p
            p.walls[#p.walls + 1] = w
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Sweeping Blade: a fixed 475 dash through the enemy (750 + 60% move speed), TotalDamage plus a quarter more per
    -- stack (4, 5 s); not the same enemy again for PerTargetCooldown s. Steel Tempest during it is YA.eq
    E = {
        name = "Sweeping Blade", spell = "YasuoE",
        kind = "target",
        cd = { 0.5, 0.5, 0.4, 0.3, 0.2, 0.1, 0.1 }, range = 475,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Yasuo_YasuoEDash_cast3D",
        dv = { MaxStacks = 4, StackDuration = 5, BaseDamage = { 55, 70, 85, 100, 115, 130, 145 }, APRatio = 0.6, ADRatio = 0.2, PerTargetCooldown = { 11, 10, 9, 8, 7, 6, 6 }, BaseDashSpeed = 750, Effect2Amount = { 11, 10, 9, 8, 7, 6, 6 }, Effect3Amount = { 0.5, 0.5, 0.4, 0.3, 0.2, 0.1, 0.1 }, Effect6Amount = 750 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() + v("APRatio") * T.ap() end,
            BonusDamagePerStack = function(T, v, c) return (c("TotalDamage")) * (0.25) end,
        },
        canCast = function(T, ctx)
            local imm = T.state().p.eImm[GetPtrHash(ctx.target)]
            return not (imm and imm.left > 0)
        end,
        fire = function(T, ctx)
            local player, sp, e, r = ctx.player, ctx.sp, ctx.target, ctx.rank
            local p = T.state().p
            if not T.validTarget(e) then return end
            T.damage(player, e, T.calc(sp, "TotalDamage", r) + T.calc(sp, "BonusDamagePerStack", r) * p.eStacks, "magic", true)
            T.vfx("Yasuo_E_dash_hit", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Yasuo_YasuoDashWrapper_hit", 0.8)
            local secs = T.val(sp.dv.PerTargetCooldown, r)
            local h = GetPtrHash(e)
            if p.eImm[h] then T.vfxStop(p.eImm[h].fx) end
            p.eImm[h] = { left = T.frames(secs), fx = T.vfx("Yasuo_E_timer" .. math.max(1, math.min(5, r)), { follow = e, track = secs }) }
            p.eStacks, p.eLeft = math.min(sp.dv.MaxStacks, p.eStacks + 1), T.frames(sp.dv.StackDuration)
            local to = T.room():GetClampedPosition(player.Position + ctx.dir * T.lu(YA.E_DIST), 10)
            T.play("sfx_Yasuo_YasuoDashWrapper_cast", 0.9)
            T.playAction("yasuo_spell3", 1, ctx.dir, false)
            local trail = T.vfx("Yasuo_E_Dash", { follow = player, track = 1 })
            p.eDash = true
            T.dash(ctx, to, YA.E_SPEED + YA.E_MS * T.ms(), { onEnd = function(T, c)
                T.vfxStop(trail)
                p.eDash = false
                if p.eq then p.eq = false; YA.eq(T, c.player) end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Last Breath: to the far side of a knocked-up enemy within 1400 (nearest the cursor); every airborne enemy within
    -- 400 of it stays up 1 s more and takes Damage when he strikes (YA.R_HIT); full Flow, no Gathering Storm, and
    -- 15 s of crits ignoring 60% bonus armor (Isaac's enemies have none)
    R = {
        name = "Last Breath", spell = "YasuoR",
        kind = "custom",
        cd = { 105, 70, 50, 30, 30, 30, 30 }, range = 1400, radius = 400,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Yasuo_YasuoR_cast3D", voChance = 1,
        dv = { RBaseDamage = { 50, 200, 350, 500, 650, 800, 950 }, RPercentArmorPen = 60, RBuffDuration = 15, RKnockupDuration = 1, RRadius = 400, RCastSearchRadius = 1100 },
        calc = {
            Damage = function(T, v, c) return v("RBaseDamage") + 1.5 * T.bonusAd() end,
        },
        canCast = function(T, ctx)
            local best, bd
            local reach = T.lu(ctx.sp.range) + ctx.player.Size
            for _, e in ipairs(T.enemiesNear(ctx.player.Position, reach + 40)) do
                if not e.isGrid and T.validTarget(e) and T.airborne(e) and e.Position:Distance(ctx.player.Position) - e.Size <= reach then
                    local d = e.Position:Distance(ctx.aim)
                    if not bd or d < bd then best, bd = e, d end
                end
            end
            ctx.rTarget = best
            return best ~= nil
        end,
        fire = function(T, ctx)
            local player, sp, e = ctx.player, ctx.sp, ctx.rTarget
            local p = T.state().p
            local dir = T.dirTo(player.Position, e.Position)
            local to = T.room():GetClampedPosition(e.Position + dir * (e.Size + player.Size + T.lu(25)), 10)
            T.vfx("Yasuo_R_dash", { pos = player.Position, targetPos = to })
            T.vfx("Yasuo_R_cas_marker_01", { pos = player.Position })
            T.play("sfx_Yasuo_YasuoRDummySpell_OnCast", 0.9)
            player.Position = to
            player.Velocity = Vector(0, 0)
            T.stopMoving()
            local held = {}
            for _, x in ipairs(T.enemiesNear(e.Position, T.lu(sp.dv.RRadius))) do
                local h = (not x.isGrid) and T.validTarget(x) and T.airborne(x)
                if h then
                    h.total, h.left = T.frames(sp.dv.RKnockupDuration) * 2, T.frames(sp.dv.RKnockupDuration)   -- held at the top, then down
                    x:AddFreeze(EntityRef(player), T.frames(sp.dv.RKnockupDuration))
                    T.vfx("Yasuo_R_tar_marker_01", { follow = x, height = T.midHeight(x), track = sp.dv.RKnockupDuration })
                    held[#held + 1] = x
                end
            end
            p.flow = YA.FLOW_MAX
            YA.clearStacks(T)
            T.play("sfx_Yasuo_YasuoRKnockUpCombo_OnBuffActivate", 0.8)
            local dmg, struck = T.calc(sp, "Damage", ctx.rank), false
            T.channel({ key = "R", seconds = sp.dv.RKnockupDuration, anim = "yasuo_spell4", once = true, lock = true, face = dir,
                onTick = function(T, ch)
                    if struck or ch.total - ch.left < T.frames(YA.R_HIT) then return end
                    struck = true
                    T.vfx("Yasuo_R_slash_cas", { pos = player.Position, dir = dir })
                    T.play("sfx_Yasuo_YasuoRKnockUpCombo_hit_land", 0.9)
                    for _, x in ipairs(held) do
                        if T.validTarget(x) then
                            T.damage(player, x, dmg, "physical", true)
                            T.vfx("Yasuo_R_impact_tar", { follow = x, height = T.midHeight(x) })
                        end
                    end
                end,
                onEnd = function(T)
                    T.vfx("Yasuo_R_land_tar", { pos = player.Position })
                    p.rBuff = T.frames(sp.dv.RBuffDuration)
                    T.vfx("Yasuo_R_SwordGlow", { model = true, track = sp.dv.RBuffDuration })
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { flow = 0, qStacks = 0, qLeft = 0, eStacks = 0, eLeft = 0, eImm = {}, walls = {}, rBuff = 0 } end,
        resource = function(T) local K = T.state(); return K and K.p.flow or 0, YA.FLOW_MAX end,
        critBonus = function(T) return T.itemCrit() * D.passive.dv.CritChanceMultiplier end,
        adBonus = function(T) return math.max(0, 2 * T.itemCrit() - 1) * 100 * D.passive.dv.YasuoCritToAD / 100 end,
        dealing = function(T, e, dmg, kind, isAuto)
            if isAuto and T.state().autoCrit then return dmg * YA.CRIT_MOD end
            return dmg
        end,
        mitigate = function(T, player, dmg)
            local p = T.state().p
            if dmg <= 0 or p.flow < YA.FLOW_MAX then return dmg end
            p.flow = 0
            local amt = T.calc(D.passive, "ShieldValue", 1)
            local soak = math.min(amt, dmg)
            if amt > soak then T.shield(amt - soak, YA.SHIELD_SEC) end
            T.vfx("Yasuo_Passive_Activate", { model = true, track = YA.SHIELD_SEC })
            T.vfx("Yasuo_Passive_Burst", { model = true })
            T.play("sfx_Yasuo_YasuoPassiveShield_OnBuffActivate", 0.8)
            return dmg - soak
        end,
        slotText = function(T, key)
            local p = T.state().p
            if key == "Q" and p.qStacks > 0 then return tostring(p.qStacks) end
            if key == "E" and p.eStacks > 0 then return tostring(p.eStacks) end
        end,
        tick = function(T, player)
            local p = T.state().p
            -- Flow from the ground covered
            if p.lastPos then
                local moved = player.Position:Distance(p.lastPos) / T.lu(1)
                if moved > 0.01 and moved < 200 and p.flow < YA.FLOW_MAX then
                    p.flow = math.min(YA.FLOW_MAX, p.flow + moved / YA.flowPer(T))
                    if p.flow >= YA.FLOW_MAX then T.play("sfx_Yasuo_YasuoPassiveMSShieldOn_buffdeactivate", 0.4) end
                end
            end
            p.lastPos = player.Position
            if p.qLeft > 0 then p.qLeft = p.qLeft - 1; if p.qLeft <= 0 then YA.clearStacks(T) end end
            if p.eLeft > 0 then p.eLeft = p.eLeft - 1; if p.eLeft <= 0 then p.eStacks = 0 end end
            for h, imm in pairs(p.eImm) do imm.left = imm.left - 1; if imm.left <= 0 then p.eImm[h] = nil end end
            if p.rBuff > 0 then p.rBuff = p.rBuff - 1 end
            -- Steel Tempest pressed during Sweeping Blade goes off where the dash ends
            local qDown = Input.IsButtonPressed(T.KEYS.Q, player.ControllerIndex)
            if p.eDash and qDown and not p.qWas and T.rank("Q") > 0 and T.state().s.Q.cd <= 0 then p.eq = true end
            p.qWas = qDown
            for i = #p.walls, 1, -1 do
                local w = p.walls[i]
                if YA.tickWall(T, w) then T.vfxStop(w.fx); table.remove(p.walls, i) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, w in ipairs(p.walls) do T.vfxStop(w.fx) end
            for _, imm in pairs(p.eImm) do T.vfxStop(imm.fx) end
            p.walls, p.eImm, p.eDash, p.eq, p.lastPos = {}, {}, false, false, nil
        end,
    },
}) D = kit.def
