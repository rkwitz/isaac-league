-- Zaahen. Numbers from ../reference/league/zaahen (scripts/champ_info.py zaahen), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local ZH = {}
ZH.W_STUN = 0.25                   -- wiki
ZH.R_SLAM_DELAY = 0.1              -- the slam after he lands (the wiki's 0.6 s counts from the dash start)

function ZH.p(T) return T.state().p end
function ZH.busy(T) return ZH.p(T).revive ~= nil end

-- Determination: a stack for every damage instance he deals (League: to champions; here to any enemy, or the
-- revive would never come up), 5 s from the last; then 1, 2, 3... stacks drop every 0.5 s. Each stack is
-- PercentBonusADCalc more AD (of his base AD), doubled at 12.
function ZH.pct(T) return T.byLevel(D.passive.dv.PBonusADMin, D.passive.dv.PBonusADMax) end
function ZH.full(T) return ZH.p(T).stacks >= D.passive.dv.MaxStacks end
function ZH.stack(T)
    local p, dv = ZH.p(T), D.passive.dv
    if p.revive then return end
    local was = p.stacks
    p.stacks = math.min(dv.MaxStacks, p.stacks + 1)
    p.hold, p.drop, p.dropN = T.frames(dv.FallOffDuration), 0, 0
    if p.stacks ~= was then T.recache() end
    if p.stacks >= dv.MaxStacks and was < dv.MaxStacks then ZH.fullFx(T, true) end
end
function ZH.fullFx(T, on)
    local p = ZH.p(T)
    T.vfxStop(p.fullFx); p.fullFx = nil
    T.vfxStop(p.readyFx); p.readyFx = nil
    if not on then return end
    p.fullFx = T.vfx("Zaahen_P_MaxStacks_Avatar", { model = true, track = 600 })
    T.play("sfx_Zaahen_ZaahenP_loop_stacks_max", 0.5)
    if p.reviveCd <= 0 then
        p.readyFx = T.vfx("Zaahen_P_MaxStacks_Will_Revive", { model = true, track = 600 })
        T.play("sfx_Zaahen_ZaahenP_revive_ready", 0.6)
    end
end
function ZH.stackTick(T)
    local p, dv = ZH.p(T), D.passive.dv
    if p.reviveCd > 0 then p.reviveCd = p.reviveCd - 1 end
    if p.stacks <= 0 or p.revive then return end
    if p.hold > 0 then p.hold = p.hold - 1; return end
    p.drop = p.drop + 1
    if p.drop >= T.frames(0.5) then
        local was = p.stacks
        p.drop, p.dropN = 0, p.dropN + 1
        p.stacks = math.max(0, p.stacks - p.dropN)
        if was >= dv.MaxStacks then ZH.fullFx(T, false) end
        T.recache()
    end
end

-- the revive: 4 s of stasis (untouchable, nothing to do), health climbing to RevivePercentCalc in 32 steps, then
-- back up with full Determination
function ZH.reviveStart(T, player)
    local p, dv = ZH.p(T), D.passive.dv
    local sec = dv.ReviveDuration
    p.reviveCd = T.frames(T.calc(D.passive, "ReviveCooldownCalc", 1))
    p.revive = { left = T.frames(sec), t = 0, goal = T.maxHp(player) * T.calc(D.passive, "RevivePercentCalc", 1),
                 fx = T.vfx("Zaahen_P_Revive", { model = true, track = sec }) }
    ZH.fullFx(T, false)
    T.endChannel("dead")
    T.H.hp = 1
    T.playAction("passive_revive", 1, nil, false)
    T.play("sfx_Zaahen_ZaahenP_revive_buffactivate", 1)
end
function ZH.reviveTick(T, player)
    local p, dv = ZH.p(T), D.passive.dv
    local v = p.revive
    if not v then return end
    v.left, v.t = v.left - 1, v.t + 1
    T.stopMoving()
    player.Velocity = Vector(0, 0)
    local step = math.max(1, math.floor(T.frames(dv.ReviveDuration) / dv.NumberOfTicks))
    if v.t % step == 0 then T.H.hp = math.max(1, v.goal * math.min(1, v.t / T.frames(dv.ReviveDuration))) end
    if v.left <= 0 then
        p.revive = nil
        T.vfxStop(v.fx)
        T.H.hp = v.goal
        T.vfx("Zaahen_P_Revive_End", { model = true })
        T.playAction("passive_revive_idlein", 1, nil, true)
        p.stacks, p.hold, p.drop, p.dropN = dv.MaxStacks, T.frames(dv.FallOffDuration), 0, 0
        ZH.fullFx(T, true)
        T.recache()
    end
end

-- The Darkin Glaive: the empowered attack strikes twice (InitialDamage, a heal of HealPercent max health, half off
-- non-champions); 1.5 s later the recast is up for 4 s, and its attack adds SecondHitDamage and a 0.75 s knock-up
function ZH.qHit(T, player, t)
    local p, sp = ZH.p(T), D.Q
    local r = math.max(1, T.rank("Q"))
    if p.q == 1 then
        p.q, p.qLeft = nil, 0
        T.vfxStop(p.qFx); p.qFx = nil
        T.damage(player, t, T.calc(sp, "InitialDamage", r), "physical")
        T.vfx("Zaahen_Q_1_Tar", { follow = t, height = T.midHeight(t) })
        local heal = T.val(sp.dv.HealPercent, r) * (T.isChampion(t) and 1 or sp.dv.MinionHealPercent)
        T.heal(player, T.maxHp(player) * heal)
        p.q2wait = T.frames(sp.dv.TimeBetweenAttacks)
    elseif p.q == 2 then
        p.q, p.qLeft = nil, 0
        T.vfxStop(p.qFx); p.qFx = nil
        T.damage(player, t, T.calc(sp, "SecondHitDamage", r), "physical")
        T.vfx("Zaahen_Q_Knockup_Tar", { follow = t })
        if T.validTarget(t) then T.knockUp(t, sp.dv.KnockUpDuration) end
    end
end
function ZH.qArm(T, stage)
    local p, sp = ZH.p(T), D.Q
    p.q, p.qLeft = stage, T.frames(sp.dv.RecastWindow)
    T.vfxStop(p.qFx)
    p.qFx = T.vfx(stage == 1 and "Zaahen_Q_1_Buff" or "Zaahen_Q_2_Buff", { model = true, track = sp.dv.RecastWindow })
    T.play(stage == 1 and "sfx_Zaahen_ZaahenQ1_buffactivate" or "sfx_Zaahen_ZaahenQ2_buffactivate", 0.7)
    T.resetAttack()
end
function ZH.qTick(T)
    local p, sp = ZH.p(T), D.Q
    if p.q then
        p.qLeft = p.qLeft - 1
        if p.qLeft <= 0 then p.q = nil; T.vfxStop(p.qFx); p.qFx = nil end
    end
    if p.q2wait then
        p.q2wait = p.q2wait - 1
        if p.q2wait <= 0 then
            p.q2wait = nil
            T.state().s.Q.recast = { left = T.frames(sp.dv.RecastWindow), text = "Q" }
            T.vfx("Zaahen_Q_2_Warning", { model = true, track = sp.dv.RecastWindow })
        end
    end
end

-- Dreaded Return: the glaive flies 850 through enemies (InitialDamage, a 0.25 s stun); where it stops, everyone it
-- hit is pulled up to 225 toward him for SecondaryDamage
function ZH.wFire(T, ctx)
    local sp, player = ctx.sp, ctx.player
    local hit = {}
    ctx.hits = {}
    T.vfx("Zaahen_W_Cas", { model = true, dir = ctx.dir })
    T.play("sfx_Zaahen_ZaahenW_OnMissileLaunch", 0.8)
    local m = T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = sp.speed, width = sp.width, pierce = true, height = 60, vfx = "Zaahen_w_mis",
        spec = { dmg = { calc = "InitialDamage", type = "physical" }, vfx = { hit = "Zaahen_W_Mis_Tar" },
            onHit = function(T, c, e)
                if not T.validTarget(e) then return end
                T.stun(e, ZH.W_STUN)
                T.play(T.isChampion(e) and "sfx_Zaahen_ZaahenW_hit_champion" or "sfx_Zaahen_ZaahenW_hit_minion", 0.6)
                hit[#hit + 1] = e
            end } })
    m.onEnd = function(T, c, pos)
        T.vfx("Zaahen_W_Mis_Death", { pos = pos })
        if #hit == 0 then return end
        T.play("sfx_Zaahen_ZaahenW_pull_cast", 0.8)
        T.vfx("Zaahen_W_Pull_Flourish", { model = true })
        for _, e in ipairs(hit) do
            if T.validTarget(e) then
                T.pull(e, player.Position, sp.dv.MaximumPullDistance)
                T.damage(player, e, T.calc(sp, "SecondaryDamage", c.rank), "physical")
                T.vfx("Zaahen_W_Pull_Tar_Chest", { follow = e, height = T.midHeight(e) })
                T.vfx("Zaahen_W_Pull_Tar_Ground", { follow = e })
                T.play(T.isChampion(e) and "sfx_Zaahen_ZaahenW_pull_champion" or "sfx_Zaahen_ZaahenW_pull_minion", 0.5)
            end
        end
    end
end

-- Aureate Rush: a 350 dash at 900, then a slice of 375 around him: BaseDamageCalc inside 200; at the edge
-- BonusDamageCalc plus PercentHPDamage of max health as magic (capped at 400 on non-champions, which take 50 more)
function ZH.eSlice(T, ctx, pos)
    local sp, player = ctx.sp, ctx.player
    local r = ctx.rank
    T.vfx("Zaahen_E_AoE", { pos = pos })
    T.play("sfx_Zaahen_ZaahenEAttack_AoE_buffactivate", 0.8)
    local inner, outer = T.lu(sp.dv.MinimumRadius), T.lu(sp.dv.MaximumRadius)
    local any = { inner = false, outer = false }
    for _, e in ipairs(T.enemiesNear(pos, outer)) do
        if not e.isGrid and T.validTarget(e) then
            local d = e.Position:Distance(pos) - (e.Size or 0)
            T.vfx("Zaahen_E_AoE_Tar", { follow = e, height = T.midHeight(e) })
            if d <= inner then
                T.damage(player, e, T.calc(sp, "BaseDamageCalc", r), "physical")
                any.inner = true
            else
                local champ = T.isChampion(e)
                T.damage(player, e, T.calc(sp, "BonusDamageCalc", r) + (champ and 0 or sp.dv.MonsterDamageBonus), "physical")
                T.maxHpDamage(player, e, T.val(sp.dv.PercentHPDamage, r), "magic", sp.dv.MonsterDamageCap)
                any.outer = true
            end
        end
    end
    if any.inner then T.play("sfx_Zaahen_ZaahenEAttack_hit_inner", 0.6) end
    if any.outer then T.play("sfx_Zaahen_ZaahenEAttack_hit_outer", 0.7) end
end

-- Grim Deliverance: 50% damage reduction from the cast on; he flies to the point (10-600) at 2800 and stabs
-- down: DamageEndCalc to everyone within 550, healing HealPercent of what it dealt to champions
function ZH.rSlam(T, ctx)
    local p, sp, player = ZH.p(T), ctx.sp, ctx.player
    p.rDr = nil
    T.vfxStop(p.rFx); p.rFx = nil
    T.playAction("spell4_finish", 1, nil, true)
    T.vfx("Zaahen_R_AoE", { pos = player.Position })
    T.play("sfx_Zaahen_ZaahenR_AoE_buffactivate", 1)
    local healed = 0
    local champ, minion = false, false
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.AoESize))) do
        if not e.isGrid and T.validTarget(e) then
            local dealt = T.damage(player, e, T.calc(sp, "DamageEndCalc", ctx.rank), "physical")
            T.vfx("Zaahen_R_Tar", { follow = e, height = T.midHeight(e) })
            if T.isChampion(e) then champ = true; healed = healed + (dealt or 0) * sp.dv.HealPercent else minion = true end
        end
    end
    if champ then T.play("sfx_Zaahen_ZaahenR_AoE_hit_champion", 0.8) end
    if minion then T.play("sfx_Zaahen_ZaahenR_AoE_hit_minion", 0.6) end
    if healed > 0 then T.heal(player, healed) end
end

local kit = T.define("zaahen", {
    base = { hp = 640, hpLvl = 114, regen = 7.5, regenLvl = 0.8, ad = 63, adLvl = 4, armor = 36, armorLvl = 5, mr = 32, mrLvl = 2.05, ms = 345, range = 175, as = 0.625, asLvl = 0.025, windupOffset = 0 },
    mana = { 350, 55, 1.63, 0.15 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idlebase", run = "runfast", death = "death", runSpeed = 769.1,   -- the run clip's own speed (feet) x skin scale
        spawn = "recall_winddown",   -- played in the recall arrival beam
        len = {
            attack_01 = 3.13, attack_01_to_run = 1.6, attack_02 = 1.67, attack_02_to_idle = 2.07,
            attack_02_to_run = 2.2, attack_03 = 1.7, attack_03_to_idle = 1.77, attack_03_to_run = 2.57,
            channel = 2.17, crit = 1.7, crit_to_idle = 2.2, crit_to_run = 1.57,
            dance_intro = 0.33, dance_loop = 5.13, death = 3.37, homeguard_to_runbase = 2.27,
            idle_var01 = 5.63, idle_var02 = 6.03, idlebase = 5.37, idlein = 3.07,
            idlein_homeguard = 1.7, joke = 11.9, knockup = 0.9, laugh = 5.77,
            passive_revive = 4.37, passive_revive_idlein = 2.07, passive_revive_runin = 2.17, recall = 8.7,
            recall_winddown = 2.03, run_homeguard = 2.7, run_homeguardin = 1.4, runfast = 0.87,
            runin = 2, runslow = 1.1, spell1_aa1 = 1.7, spell1_aa1_to_idle = 2.07,
            spell1_aa1_to_run = 2.13, spell1_aa2 = 1.7, spell1_aa2_to_idle = 2.03, spell1_aa2_to_run = 2.03,
            spell2 = 0.63, spell2_hit_move = 0.37, ["spell2_hit_move_-180"] = 0.37, ["spell2_hit_move_-180_torun"] = 1.13,
            ["spell2_hit_move_-90"] = 0.37, ["spell2_hit_move_-90_torun"] = 1.13, spell2_hit_move_180 = 0.37, spell2_hit_move_180_torun = 1.13,
            spell2_hit_move_90 = 0.37, spell2_hit_move_90_torun = 1.13, spell2_hit_move_torun = 1.13, spell2_hit_nomove = 0.37,
            spell2_hit_nomove_toidle = 1.63, spell2_to_run = 1.7, spell2_toidle = 1.6, spell3_dash = 0.23,
            spell3_to_idle = 2.27, spell3_to_run = 3, spell4_dash = 0.33, spell4_finish = 0.7,
            spell4_intro = 0.87, spell4_toidle = 2.17, spell4_torun_a = 2.77, stunned = 3.3,
            taunt = 3.87, taunt_loop = 6,
        },
        impact = { attack_01 = 8.1, attack_02 = 8.1, attack_03 = 8.1, crit = 7.36, spell1_aa1 = 8.1, spell1_aa2 = 8.1 },   -- castFrame
    },
    attack = {
        anims = { "attack_01", "attack_02", "attack_03" }, crit = "crit",
        snd = { "sfx_Zaahen_ZaahenBasicAttack", "sfx_Zaahen_ZaahenBasicAttack2", "sfx_Zaahen_ZaahenBasicAttack3" },
        hit = "Zaahen_BA_Tar", critHit = "Zaahen_BA_Crit_Tar",
    },
    greet = "vo_Zaahen_FirstEncounter3DGeneral",
    killVo = "vo_Zaahen_Kill3DGeneral",
    -- Cultivation of War: Determination (ZH.stack / ZH.stackTick, AD in adBonus) and the revive (onLethal, ZH.reviveTick)
    passive = {
        name = "Cultivation of War",
        dv = { PercentBonusAD = 0.025, FallOffDuration = 5, RevivePercent = 0.6, MaxStacks = 12, ReviveDuration = 4, NumberOfTicks = 32, MaxStacksMultiplier = 2, PBonusADMin = 0.015, PBonusADMax = 0.028, ReviveLevel1Value = 0.3, ReviveAdditionalBonusAtThisLevel = 0.15 },
        calc = {
            ReviveCooldownCalc = function(T, v, c) return T.breakpoints(300, 0, { { 6, 0, -60 }, { 11, 0, -60 }, { 16, 0, -60 } }) end,
            RevivePercentCalc = function(T, v, c) return T.breakpoints(v("ReviveLevel1Value"), 0, { { 6, 0, v("ReviveAdditionalBonusAtThisLevel") }, { 11, 0, v("ReviveAdditionalBonusAtThisLevel") }, { 16, 0, v("ReviveAdditionalBonusAtThisLevel") } }) end,
            PercentBonusADCalc = function(T, v, c) return T.byLevel(v("PBonusADMin"), v("PBonusADMax")) end,
        },
        pct = { RevivePercentCalc = true, PercentBonusADCalc = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- The Darkin Glaive: ZH.qArm / ZH.qHit / ZH.qTick
    Q = {
        name = "The Darkin Glaive", spell = "ZaahenQ",
        kind = "self",
        cd = { 10, 10, 9, 8, 7, 6, 5 }, cost = 25,
        snd = { mis = false, hit = false },
        vo = "vo_Zaahen_ZaahenQAttack_cast3D", voChance = 0.3,
        dv = { Q1BaseDamage = { 0, 15, 30, 45, 60, 75, 90 }, KnockUpDuration = 0.75, RecastWindow = 4, TimeBetweenAttacks = 1.5, HealPercent = { 0.04, 0.05, 0.06, 0.07, 0.08, 0.09, 0.1 }, MinionHealPercent = 0.5, Q2BaseDamage = { 0, 30, 60, 90, 120, 150, 180 }, QBonusRange = 25, QCoeff = { 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45 }, MonsterDamagePercent = 1 },
        calc = {
            InitialDamage = function(T, v, c) return v("Q1BaseDamage") + v("QCoeff") * T.bonusAd() end,
            SecondHitDamage = function(T, v, c) return v("Q2BaseDamage") + v("QCoeff") * T.bonusAd() end,
        },
        canCast = function(T, ctx) return not ZH.busy(T) end,
        fire = function(T, ctx) ZH.qArm(T, 1) end,
        recast = function(T, rc)
            if ZH.busy(T) then return false end
            T.state().s.Q.recast = nil
            T.play("sfx_Zaahen_ZaahenQ2_OnCast", 0.8)
            ZH.qArm(T, 2)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Dreaded Return: ZH.wFire
    W = {
        name = "Dreaded Return", spell = "ZaahenW",
        kind = "custom",
        cd = { 16, 16, 15, 14, 13, 12, 11 }, cost = 50, cast = 0.5, anim = "spell2", range = 850, width = 70, speed = 2900,
        snd = { mis = false, hit = false },
        vo = "vo_Zaahen_ZaahenW_cast3D", voChance = 0.3,
        dv = { InitialBaseDamage = { 20, 40, 60, 80, 100, 120, 140 }, SecondaryBaseDamage = { 10, 30, 50, 70, 90, 110, 130 }, MaximumPullDistance = 225, PullSpeed = 900 },
        calc = {
            InitialDamage = function(T, v, c) return v("InitialBaseDamage") + 0.5 * T.bonusAd() end,
            SecondaryDamage = function(T, v, c) return v("SecondaryBaseDamage") + 0.3 * T.bonusAd() end,
        },
        dmg = { calc = "InitialDamage", type = "physical" },
        canCast = function(T, ctx) return not ZH.busy(T) end,
        fire = function(T, ctx) ZH.wFire(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Aureate Rush: a dash, then ZH.eSlice
    E = {
        name = "Aureate Rush", spell = "ZaahenE",
        kind = "custom",
        cd = { 10, 10, 9.5, 9, 8.5, 8, 8 }, cost = 40, anim = "spell3_dash",
        vfx = { cast = "Zaahen_E_Cas" },
        snd = { mis = false, hit = false },
        vo = "vo_Zaahen_ZaahenE_cast3D", voChance = 0.3,
        dv = { Damage_Base = { 20, 40, 60, 80, 100, 120, 140 }, DashDistance = 350, DashSpeed = 900, MaximumRadius = 375, MinimumRadius = 200, PercentHPDamage = { 0.035, 0.04, 0.045, 0.05, 0.055, 0.06, 0.065 }, MonsterDamageCap = 400, MonsterDamageBonus = 50, SweetSpotDamageMod = 1.5, DamageBonusBase = { 30, 60, 90, 120, 150, 180, 210 } },
        calc = {
            BaseDamageCalc = function(T, v, c) return v("Damage_Base") + 0.5 * T.bonusAd() end,
            BonusDamageCalc = function(T, v, c) return (c("BaseDamageCalc")) * (v("SweetSpotDamageMod")) end,
        },
        dmg = { calc = "BaseDamageCalc", type = "physical" },
        canCast = function(T, ctx) return not ZH.busy(T) end,
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local to = T.room():GetClampedPosition(player.Position + ctx.dir * T.lu(sp.dv.DashDistance), 10)
            T.dash(ctx, to, sp.dv.DashSpeed, { onEnd = function(T, c, pos) ZH.eSlice(T, c, pos) end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Grim Deliverance: the damage reduction (mitigate), the dash, then ZH.rSlam
    R = {
        name = "Grim Deliverance", spell = "ZaahenR",
        kind = "custom",
        cd = { 110, 110, 95, 80, 65, 60, 20 }, cost = 100, cast = 0.5, anim = "spell4_intro", range = 600, minRange = 10,
        vfx = { cast = "Zaahen_R_cas" },
        snd = { mis = false, hit = false },
        vo = "vo_Zaahen_ZaahenR_cast3D", voChance = 0.7,
        dv = { DashMaxDistance = 600, DashMinDistance = 10, EndDamage = { 100, 250, 400, 550, 700, 850, 1000 }, DashSpeed = 2800, HealPercent = 0.33, AoESize = 550, DamageReduction = 0.5, ArmorPen = { 0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6 }, BonusADDamageRatio = 2 },
        calc = {
            DamageEndCalc = function(T, v, c) return v("EndDamage") + v("BonusADDamageRatio") * T.bonusAd() end,
        },
        dmg = { calc = "DamageEndCalc", type = "physical" },
        canCast = function(T, ctx) return not ZH.busy(T) end,
        fire = function(T, ctx)
            local p, sp, player = ZH.p(T), ctx.sp, ctx.player
            T.playAction("spell4_dash", 1, ctx.dir, false)
            T.play("sfx_Zaahen_ZaahenR_dash", 0.9)
            T.vfxStop(p.rFx)
            p.rFx = T.vfx("Zaahen_R_Trail", { model = true, track = 1 })
            T.vfx("Zaahen_R_AOE_Indicator_Enemy", { pos = ctx.point, track = 0.5 })
            T.play("sfx_Zaahen_ZaahenR_AoE_warning", 0.6)
            T.dash(ctx, ctx.point, sp.dv.DashSpeed, { onEnd = function(T, c)
                ZH.p(T).rSlam = { ctx = c, left = T.frames(ZH.R_SLAM_DELAY) }
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "reviveCd" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { stacks = 0, hold = 0, drop = 0, dropN = 0, reviveCd = 0 } end,
        tick = function(T, player)
            local p = ZH.p(T)
            ZH.stackTick(T)
            ZH.reviveTick(T, player)
            ZH.qTick(T)
            local s = p.rSlam
            if s then
                s.left = s.left - 1
                if s.left <= 0 then p.rSlam = nil; ZH.rSlam(T, s.ctx) end
            end
        end,
        onCast = function(T, ctx) if ctx.key == "R" then ZH.p(T).rDr = true end end,
        dealing = function(T, e, dmg, kind) if not e.isGrid then ZH.stack(T) end end,
        adBonus = function(T)
            local K = T.state()
            if not K or not K.p.stacks or K.p.stacks <= 0 then return 0 end
            local n = K.p.stacks * (K.p.stacks >= D.passive.dv.MaxStacks and D.passive.dv.MaxStacksMultiplier or 1)
            return ZH.pct(T) * n * T.baseAd()
        end,
        mitigate = function(T, player, dmg) if ZH.p(T).rDr then return dmg * (1 - D.R.dv.DamageReduction) end end,
        onAutoHit = function(T, player, t) if not t.isGrid and ZH.p(T).q then ZH.qHit(T, player, t) end end,
        attackAnim = function(T, n, player, t)
            local q = ZH.p(T).q
            if q == 1 then return "spell1_aa1", "sfx_Zaahen_ZaahenQAttack" end
            if q == 2 then return "spell1_aa2", "sfx_Zaahen_ZaahenQ2Attack" end
        end,
        range = function(T, player, r) if ZH.p(T).q then return r + D.Q.dv.QBonusRange end end,
        onLethal = function(T, player)
            local p = ZH.p(T)
            if p.revive then return true end
            if not ZH.full(T) or p.reviveCd > 0 then return false end
            ZH.reviveStart(T, player)
            return true
        end,
        ignoreHit = function(T) local K = T.state(); return K ~= nil and K.p.revive ~= nil end,
        noAttack = function(T) local K = T.state(); return K ~= nil and K.p.revive ~= nil end,
        locomotion = function(T, moving) if ZH.busy(T) then return "passive_revive", D.anims.runSpeed end end,
        newRoom = function(T)
            local p = ZH.p(T)
            p.rSlam, p.rDr = nil, nil
        end,
    },
}) D = kit.def
