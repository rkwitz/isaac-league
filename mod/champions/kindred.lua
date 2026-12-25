-- Kindred. Numbers from ../reference/league/kindred (scripts/champ_info.py kindred), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local KD = {}
KD.MARK_DELAY = 8                    -- the wiki: Lamb's mark lands 8 s after she offers it
KD.VIGOR_UNITS = 27                  -- Hunter's Vigor: a stack per 27 units moved, 5 per attack, 100 at most
KD.VIGOR_ATTACK = 5
KD.Q_DASH = 340                      -- the wiki's 300-400 vault (the middle)
KD.Q_ARROWS = 3
KD.W_RANGE = 500                     -- the wiki: Wolf's Frenzy target range
KD.WOLF_DASH = 1400                  -- the wiki: Wolf's dash to the zone
KD.WOLF_AS = 0.558                   -- KindredWolf's own attack speed (its bin)
KD.WOLF_IMPACT = 5 / 30              -- its basic attack's castFrame
KD.WOLF_FOLLOW = 200                 -- he trots after her this close outside Wolf's Frenzy
KD.R_FLOOR = 0.1                     -- the tooltip: no one in the zone drops below 10% health

function KD.p(T) return T.state() and T.state().p or {} end
function KD.marks(T) return KD.p(T).marks or 0 end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- Mark of the Kindred: in each room the Kindred pick the toughest enemy to hunt (after Lamb's 8 s); its takedown
-- is a permanent Mark. Marks add attack range (75 at 4, then 25 per 3) and power up Q, W and E
function KD.bonusRange(T)
    local sp, m = D.passive, KD.marks(T)
    if m < sp.dv.InitialMarkThreshold then return 0 end
    return sp.dv.RangeIncrease * sp.dv.FirstTierMultiplier + sp.dv.RangeIncrease * math.floor((m - sp.dv.InitialMarkThreshold) / sp.dv.AdditionalMarkThreshold)
end
function KD.markTick(T, player)
    local p = KD.p(T)
    if p.hunt then
        if not p.hunt.e:Exists() then T.vfxStop(p.hunt.fx); p.hunt = nil end
        return
    end
    if p.huntDone then return end
    p.huntIn = (p.huntIn or T.frames(KD.MARK_DELAY)) - 1
    if p.huntIn > 0 then return end
    local best, bh = nil, 0
    for _, e in ipairs(T.enemiesNear(player.Position, 4000)) do
        if not e.isGrid and e.MaxHitPoints > bh then best, bh = e, e.MaxHitPoints end
    end
    if not best then p.huntIn = T.frames(1); return end
    p.hunt = { e = best, fx = T.vfx("Kindred_P_Mark_Persistent", { follow = best, height = T.midHeight(best) + 50, track = 1e6 }) }
    T.vfx("Kindred_P_Mark_Activate", { follow = best, height = T.midHeight(best) })
    T.play("sfx_Kindred_KindredP_mark_buffactivate", 0.7)
    T.vo("vo_Kindred_P_Mark_Enemy", 0.5)
end
function KD.onKill(T, player, npc)
    local p = KD.p(T)
    if p.hunt and GetPtrHash(p.hunt.e) == GetPtrHash(npc) then
        T.vfxStop(p.hunt.fx)
        p.hunt, p.huntDone = nil, true
        p.marks = (p.marks or 0) + 1
        T.vfx("Kindred_P_Bounty_Collect", { model = true })
        T.vfx("Kindred_P_Mark_deactivate", { pos = npc.Position })
        T.play("sfx_Kindred_KindredP_collect_buffactivate", 0.8)
        T.vo("vo_Kindred_P_Camp_Kill_Enemy", 0.5)
    end
end

-- Hunter's Vigor (W's passive): stacks from moving and attacking; at 100 her next attack heals up to AttackHeal,
-- the more the more she is missing
function KD.vigorTick(T, player)
    local p = KD.p(T)
    if p.vigor >= 100 then return end
    if p.lastPos then p.moved = (p.moved or 0) + player.Position:Distance(p.lastPos) end
    p.lastPos = player.Position
    p.moved = p.moved or 0
    local per = T.lu(KD.VIGOR_UNITS)
    while p.moved >= per do p.moved = p.moved - per; KD.addVigor(T, 1) end
end
function KD.addVigor(T, n)
    local p = KD.p(T)
    if p.vigor >= 100 then return end
    p.vigor = math.min(100, p.vigor + n)
    if p.vigor >= 100 then
        p.vigorFx = T.vfx("Kindred_W_Heal_Ready_Avatar", { model = true, track = 1e6 })
        T.play("sfx_Kindred_KindredWChargePassive_ready_buffactivate", 0.5)
    end
end
function KD.vigorHit(T, player)
    local p = KD.p(T)
    if p.vigor < 100 then KD.addVigor(T, KD.VIGOR_ATTACK); return end
    local mx = T.maxHp(player)
    if T.H.hp >= mx then return end
    p.vigor = 0
    T.vfxStop(p.vigorFx)
    T.heal(player, T.calc(D.W, "AttackHeal", 1) * (1 - T.H.hp / mx))
    T.vfx("Kindred_W_Heal", { model = true })
    T.play("sfx_Kindred_KindredWChargePassive_heal_buffactivate", 0.6)
end

-- Wolf: always at Lamb's side; in Wolf's Frenzy he holds the zone and bites (KD.wolfTick)
function KD.wolf(T, player)
    local p = KD.p(T)
    if p.wolf and not p.wolf.gone and not p.wolf.dying then return p.wolf end
    p.wolf = T.pet({ model = "kindred_wolf", pos = T.room():FindFreeTilePosition(player.Position + Vector(-30, 0), 0), seconds = 1e7,
        ms = 330, range = 200, runSpeed = 350, impact = KD.WOLF_IMPACT, leash = 0,
        anims = { idle = "wolf_idle_base_movement", run = "wolf_run_01", attacks = { "wolf_w_attack1", "wolf_w_attack2" }, death = "wolf_death" },
        lens = { wolf_w_attack1 = 1.2, wolf_w_attack2 = 1.2, wolf_death = 4.37, wolf_q1 = 1.03 },
        as = function(T, pet) return KD.WOLF_AS * (1 + D.W.dv.LambToWolfAttackSpeedConversionPercent * T.bonusAs()) end,
        snd = function(T, pet) return "sfx_Kindred_KindredWolfBasicAttack_OnCast" end,
        onHit = function(T, pet, e) KD.bite(T, e) end })
    return p.wolf
end
function KD.bite(T, e)
    local p, sp = KD.p(T), D.W
    if not p.frenzy then return end
    local r = p.frenzy.rank
    local hp = T.leagueHp(e)
    T.damage(T.player(), e, T.calc(sp, "BaseWolfDamage", r) + T.calc(sp, "PercentWolfDamage", r) * hp, "magic")
    T.vfx("Kindred_W_wolf_bite", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Kindred_KindredWolfBasicAttack_OnHit", 0.6)
end

-- Wolf's Frenzy: Wolf bounds to the spot and claims it for ZoneDuration; he bites the last enemy Lamb attacked in
-- it, else the nearest; it ends when Lamb leaves. Dance of Arrows recharges faster inside
function KD.frenzy(T, ctx)
    local p, sp, r, player = KD.p(T), ctx.sp, ctx.rank, ctx.player
    local wolf = KD.wolf(T, player)
    local d = ctx.aim - player.Position
    if d:Length() > T.lu(KD.W_RANGE) then d = d:Resized(T.lu(KD.W_RANGE)) end
    local at = T.room():GetClampedPosition(player.Position + d, 20)
    if p.frenzy then T.vfxStop(p.frenzy.fx) end
    p.frenzy = { pos = at, rank = r, left = T.frames(sp.dv.ZoneDuration),
                 fx = T.vfx("Kindred_W_Indicator_Green", { pos = at, track = sp.dv.ZoneDuration }) }
    wolf.o.ms = KD.WOLF_DASH
    wolf.goTo, wolf.dashing = at, true
    T.petVfx(wolf, "Kindred_Wolf_I_Trail", 0.6)
    T.vfx("Kindred_W_RingCast_Sound", { pos = at })
    T.play("sfx_Kindred_KindredWCloneBuff_ring_cast", 0.7)
    KD.qInZone(T, player)
end
function KD.inZone(T, pos)
    local f = KD.p(T).frenzy
    return f and pos:Distance(f.pos) <= T.lu(D.W.dv.RingRange)
end
function KD.qInZone(T, player)
    local st = T.state().s.Q
    if KD.inZone(T, player.Position) and T.rank("Q") > 0 then
        st.cd = math.min(st.cd, T.frames(T.val(D.Q.dv.CDNewValue, T.rank("Q"))))
    end
end
function KD.wolfTick(T, player)
    local p = KD.p(T)
    local wolf = KD.wolf(T, player)
    if wolf.dashing and not wolf.goTo then wolf.dashing = false; wolf.o.ms = 330 end
    local f = p.frenzy
    if f then
        f.left = f.left - 1
        if f.left <= 0 or not KD.inZone(T, player.Position) then
            T.vfxStop(f.fx)
            p.frenzy = nil
            T.petVfx(wolf, "Kindred_W_wolf_PopSmoke", 1)
            T.play("sfx_Kindred_KindredWCloneBuff_poof_buffactivate", 0.5)
        elseif not wolf.dashing then
            local radius = T.lu(D.W.dv.RingRange)
            local t = p.lastTarget
            if not (alive(t) and T.validTarget(t) and t.Position:Distance(f.pos) <= radius) then
                t = nil
                local bd = 1e9
                for _, e in ipairs(T.enemiesNear(f.pos, radius)) do
                    local d = e.Position:Distance(wolf.pos)
                    if not e.isGrid and d < bd then t, bd = e, d end
                end
            end
            wolf.order = t
            if not t and wolf.pos:Distance(f.pos) > T.lu(150) then wolf.goTo = f.pos end
        end
    end
    if not p.frenzy and not wolf.dashing then
        wolf.order = nil
        if wolf.pos:Distance(player.Position) > T.lu(1500) then wolf.pos = player.Position + Vector(-30, 0) end
    end
end

-- Dance of Arrows: a vault toward the aim, then arrows at up to 3 enemies nearby (her target first) and attack speed
function KD.dance(T, ctx)
    local sp, r, player = ctx.sp, ctx.rank, ctx.player
    local to = T.room():GetClampedPosition(player.Position + ctx.dir * T.lu(KD.Q_DASH), player.Size)
    T.playAction("lamb_spell1forward")
    T.play("sfx_Kindred_KindredQ_cast_ground", 0.6)
    T.dash(ctx, to, sp.dv.DashSpeed + D.base.ms,   -- 500 + her move speed (her base)
        { onEnd = function()
        local radius = T.lu(sp.dv.Effect3Amount + KD.bonusRange(T))
        local list, first = {}, KD.p(T).lastTarget
        if alive(first) and T.validTarget(first) and first.Position:Distance(player.Position) <= radius then list[1] = first end
        local near = T.enemiesNear(player.Position, radius)
        table.sort(near, function(a, b) return a.Position:Distance(player.Position) < b.Position:Distance(player.Position) end)
        for _, e in ipairs(near) do
            if #list >= KD.Q_ARROWS then break end
            if not e.isGrid and not (list[1] and GetPtrHash(list[1]) == GetPtrHash(e)) then list[#list + 1] = e end
        end
        for _, e in ipairs(list) do
            T.launch(ctx, { target = e, speed = 1600, vfx = "Kindred_Q_mis", height = 70,
                onArrive = function(T, c, t)
                    T.damage(player, t, T.calc(sp, "TotalDamage", r), "physical")
                    T.vfx("Kindred_Q_mis_tar", { follow = t, height = T.midHeight(t) })
                    T.play("sfx_Kindred_KindredQMissile_OnHit", 0.5)
                end })
        end
        if #list > 0 then T.play(#list > 1 and "sfx_Kindred_KindredQ_missilelaunch_multi" or "sfx_Kindred_KindredQ_missilelaunch_single", 0.7) end
        T.buff("dance", { as = T.calc(sp, "TotalQAttackSpeed", r), seconds = sp.dv.BaseASDuration })
        T.vfx("Kindred_Q_AS_Buf", { model = true, track = sp.dv.BaseASDuration })
        T.resetAttack()
    end })
end

-- Mounting Dread: a shot that slows and starts a count; her attacks on it within TotalDuration add to it, and at
-- StacksToProc Wolf pounces for damage plus a share of missing health (capped on monsters)
function KD.dread(T, ctx)
    local p, sp, r, player = KD.p(T), ctx.sp, ctx.rank, ctx.player
    local t = ctx.target
    if not t then return end
    T.launch(ctx, { target = t, speed = sp.speed, vfx = "Kindred_E_mis", height = 70,
        onArrive = function(T, c, e)
            T.slow(e, T.calc(sp, "TotalSlow", r) / 100, sp.dv.SlowDuration)
            T.vfx("Kindred_E_mis_tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Kindred_KindredE_OnHit", 0.7)
            if p.dread then T.vfxStop(p.dread.fx) end
            p.dread = { e = e, n = 1, rank = r, left = T.frames(sp.dv.TotalDuration) }
            p.dread.fx = T.vfx("Kindred_E_Stack_1", { follow = e, height = T.midHeight(e) + 40, track = sp.dv.TotalDuration })
        end })
end
function KD.dreadHit(T, player, t)
    local p, sp = KD.p(T), D.E
    local d = p.dread
    if not d or GetPtrHash(d.e) ~= GetPtrHash(t) then return end
    d.n, d.left = d.n + 1, T.frames(sp.dv.TotalDuration)
    T.vfxStop(d.fx)
    if d.n < sp.dv.StacksToProc then
        d.fx = T.vfx("Kindred_E_Stack_" .. d.n, { follow = t, height = T.midHeight(t) + 40, track = sp.dv.TotalDuration })
        return
    end
    p.dread = nil
    local wolf = KD.wolf(T, player)
    T.vfx("Kindred_E_Full_stack_tar", { follow = t, height = T.midHeight(t) })
    T.play("sfx_Kindred_KindredEWolfMissile_OnMissileLaunch", 0.7)
    wolf.busy, wolf.anim, wolf.time, wolf.flags = T.frames(0.4), "wolf_q1", 0, 2
    T.launch({ player = player, sp = sp, rank = d.rank, key = "E", dir = Vector(1, 0) }, { from = wolf.pos, target = t, speed = 2000,
        vfx = "Kindred_Wolf_E_wolf_mis", height = 40,
        onArrive = function(T, c, e)
            local hp, mx = T.leagueHp(e)
            local pct = (T.calc(sp, "PercentBiteDamage", d.rank)) * (mx - hp)
            if not T.isChampion(e) then pct = math.min(pct, sp.dv.MonsterCap) end
            T.damage(player, e, T.calc(sp, "BaseBiteDamage", d.rank) + pct, "physical")
            T.vfx("Kindred_E_Excute", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Kindred_KindredEWolfMissile_OnHitLocation", 0.8)
            wolf.pos = e.Position + (wolf.pos - e.Position):Resized(e.Size + 20)
        end })
end

-- Lamb's Respite: for BuffDuration nothing inside can drop under 10% health (her, and the enemies); then everyone in
-- it heals HealFlat
function KD.respite(T, ctx)
    local p, sp, r = KD.p(T), ctx.sp, ctx.rank
    p.respite = { pos = ctx.player.Position, rank = r, left = T.frames(sp.dv.BuffDuration),
                  fx = T.vfx("Kindred_R_AOE", { pos = ctx.player.Position, track = sp.dv.BuffDuration }) }
    T.play("sfx_Kindred_KindredR_buffactivate", 0.8)
end
function KD.inRespite(T, pos)
    local R = KD.p(T).respite
    return R and pos:Distance(R.pos) <= T.lu(D.R.dv.AoERadius)
end
function KD.respiteTick(T, player)
    local p, sp = KD.p(T), D.R
    local R = p.respite
    if not R then return end
    R.left = R.left - 1
    local radius = T.lu(sp.dv.AoERadius)
    for _, e in ipairs(T.enemiesNear(R.pos, radius)) do
        if not e.isGrid then e.HitPoints = math.max(e.HitPoints, e.MaxHitPoints * KD.R_FLOOR) end
    end
    if R.left > 0 then return end
    p.respite = nil
    T.vfxStop(R.fx)
    T.vfx("Kindred_R_AOE_End", { pos = R.pos })
    T.play("sfx_Kindred_KindredR_buffdeactivate", 0.7)
    local heal = T.val(sp.dv.HealFlat, R.rank)
    if player.Position:Distance(R.pos) <= radius then
        T.heal(player, heal)
        T.vfx("Kindred_R_heal", { model = true })
        T.play("sfx_Kindred_KindredR_heal_buffactivate", 0.7)
    end
    for _, e in ipairs(T.enemiesNear(R.pos, radius)) do
        if not e.isGrid then e.HitPoints = math.min(e.MaxHitPoints, e.HitPoints + heal * T.DMG_PER_LEAGUE * T.C.damageScale) end
    end
end

local kit = T.define("kindred", {
    base = { hp = 595, hpLvl = 104, regen = 7, regenLvl = 0.55, ad = 65, adLvl = 3.25, armor = 29, armorLvl = 4.7, mr = 33, mrLvl = 1.1, ms = 325, range = 500, as = 0.625, asLvl = 0.035, windupOffset = -0.1246 },
    mana = { 300, 35, 1.4, 0.08 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "lamb_idle", run = "lamb_run", death = "lamb_death", runSpeed = 319.2,   -- the run clip's own speed (feet) x skin scale
        spawn = "recall_return",   -- played in the recall arrival beam
        len = {
            lamb_attack1 = 2.77, lamb_attack3 = 2.77, lamb_attack4 = 2.77, lamb_channel = 1.03,
            lamb_channelwndup = 1.33, lamb_crit1 = 2.5, lamb_dance = 0.33, lamb_dance_loop = 5.43,
            lamb_death = 4.37, lamb_idle = 10.07, lamb_idle_loop = 2.23, lamb_idlein = 5.1,
            lamb_joke = 5.83, lamb_laugh = 5.27, lamb_recall = 9.03, lamb_run = 1.03,
            lamb_run_injured = 1.43, lamb_run_variant01 = 2.3, lamb_runhaste = 0.87, lamb_spell1back = 0.67,
            lamb_spell1forward = 0.7, lamb_spell1left = 0.7, lamb_spell1right = 0.7, lamb_spell2 = 1.7,
            lamb_spell2_arm = 1.7, lamb_spell3 = 2.37, lamb_spell3_2 = 2.43, lamb_spell4 = 2.1,
            lamb_taunt = 5.4, lamb_tpose = 1.7, recall_return = 2.17,
        },
        impact = { lamb_attack1 = 8, lamb_crit1 = 8 },   -- castFrame
    },
    attack = {
        anims = { "lamb_attack1" }, crit = "lamb_crit1",
        snd = { "sfx_Kindred_KindredBasicAttack" },
        missile = { vfx = "Kindred_BA_mis", speed = 2000 },
        hit = "Kindred_BA_hit_tar", critHit = "Kindred_BA_Crit_hit",
    },
    greet = "vo_Kindred_Move2DFirst",
    killVo = "vo_Kindred_Laugh3DGeneral",
    -- Mark of the Kindred: each room they hunt its toughest enemy; its takedown is a permanent Mark (KD.markTick).
    -- Marks lengthen her attacks and power up Q (attack speed), W (current-health bites) and E (missing health)
    passive = {
        name = "Mark of the Kindred",
        dv = { BaseHealAmount = 45, HealAmountPerLevel = 2, InitialMarkThreshold = 4, RangeIncrease = 25, FirstTierMultiplier = 3, ASPerMark = 0.05, EDamagePerMark = 0.5, AdditionalMarkThreshold = 3 },
        calc = {
            QMarkBonus = function(T, v, c) return KD.marks(T) * v("ASPerMark") end,
            WMarkBonus = function(T, v, c) return KD.marks(T) * 0.01 end,
            EMarkBonus = function(T, v, c) return KD.marks(T) * v("EDamagePerMark") / 100 end,
        },
        pct = { QMarkBonus = true, WMarkBonus = true, EMarkBonus = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Dance of Arrows: vault, then arrows at up to 3 enemies and attack speed; quicker inside Wolf's Frenzy (KD.dance)
    Q = {
        name = "Dance of Arrows", spell = "KindredQ",
        kind = "custom",
        cd = 9, cost = 35, range = 340,
        snd = { cast = "sfx_Kindred_KindredQ_OnCast", hit = false },
        vo = "vo_Kindred_KindredQ_cast3D", voChance = 0.3,
        dv = { DashSpeed = 500, DashSpeedScaling = 12, BaseASDuration = 4, CDNewValue = { 4.5, 4, 3.5, 3, 2.5, 2, 1.5 }, BaseDamage = { 15, 40, 65, 90, 115, 140, 165 }, BaseBonusAS = 0.35, Effect1Amount = { 25, 40, 65, 90, 115, 140, 175 }, Effect3Amount = 500, Effect4Amount = { 4.5, 4, 3.5, 3, 2.5, 2, 2 }, Effect5Amount = 100, Effect6Amount = 12, Effect7Amount = 0.35, Effect8Amount = 4 },
        calc = {
            TotalQAttackSpeed = function(T, v, c) return v("BaseBonusAS") + KD.marks(T) * D.passive.dv.ASPerMark end,
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.75 * T.bonusAd() end,
        },
        pct = { TotalQAttackSpeed = true },
        fire = function(T, ctx) KD.dance(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Wolf's Frenzy: Wolf claims a spot for 8.5 s and bites there; passive Hunter's Vigor (KD.frenzy / KD.vigorHit)
    W = {
        name = "Wolf's Frenzy", spell = "KindredW",
        kind = "custom",
        cd = { 19, 18, 17, 16, 15, 14, 14 }, cost = 40, cast = 0.25, anim = "lamb_spell2", range = 500,
        snd = { cast = "sfx_Kindred_KindredW_OnCast", hit = false },
        vo = "vo_Kindred_KindredW_cast3D", voChance = 0.3,
        dv = { LambToWolfAttackSpeedConversionPercent = 0.25, RingRange = 800, APRatio = 0.2, CloneBasePercentDamage = 0.015, CloneDamageFlat = { 20, 25, 30, 35, 40, 45, 50 }, CloneADRatio = 0.2, ClonePercentDamagePerBounty = 0.01, BaseCurrentHealthDamage = 1.5, ZoneDuration = 8.5, MonsterBonusDmg = 0.65, MonsterSlowAmount = 0.5, Effect1Amount = { 40, 40, 45, 50, 55, 60, 65 }, Effect2Amount = 1, Effect3Amount = 1.5, Effect4Amount = 8.5, Effect5Amount = { 25, 25, 30, 35, 40, 45, 50 }, Effect6Amount = 800, Effect7Amount = 0.5, Effect8Amount = 0.5 },
        calc = {
            AttackHeal = function(T, v, c) return T.breakpoints(47, 2, {  }) end,
            BaseWolfDamage = function(T, v, c) return v("CloneDamageFlat") + v("CloneADRatio") * T.bonusAd() + v("APRatio") * T.ap() end,
            PercentWolfDamage = function(T, v, c) return v("CloneBasePercentDamage") + KD.marks(T) * v("ClonePercentDamagePerBounty") end,
        },
        pct = { PercentWolfDamage = true },
        fire = function(T, ctx) KD.frenzy(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Mounting Dread: slow and a count; her third attack after it sends Wolf pouncing (KD.dread / KD.dreadHit)
    E = {
        name = "Mounting Dread", spell = "KindredEWrapper",
        kind = "target",
        cd = { 14, 14, 12.5, 11, 9.5, 8, 8 }, cost = 50, cast = 0.25, anim = "lamb_spell3", range = 500, speed = 2200,
        snd = { cast = "sfx_Kindred_KindredE_OnCast", hit = false },
        vo = "vo_Kindred_KindredE_cast3D", voChance = 0.3,
        dv = { MonsterCap = 200, BaseDamage = { 50, 80, 110, 140, 170, 200, 230 }, SlowAmount = 30, SlowDuration = 1.5, TotalDuration = 4, StacksToProc = 4, SlowAPRatio = 0.05, BasePercentDamage = 0.05, CritMod = 0.5, BonusADRatio = 1 },
        calc = {
            BaseBiteDamage = function(T, v, c) return (v("BaseDamage") + v("BonusADRatio") * T.bonusAd()) * ((1 + (v("CritMod") * T.crit()) * ((1 * (1 + T.critDamage()) + -1)))) end,
            PercentBiteDamage = function(T, v, c) return (v("BasePercentDamage") + KD.marks(T) * D.passive.dv.EDamagePerMark / 100) * ((1 + (v("CritMod") * T.crit()) * ((1 * (1 + T.critDamage()) + -1)))) end,
            CritDamage = function(T, v, c) return (c("PercentBiteDamage")) * ((1.5 + 1 * (T.critDamage() - 0.75))) end,
            TotalSlow = function(T, v, c) return v("SlowAmount") + v("SlowAPRatio") * T.ap() end,
        },
        pct = { PercentBiteDamage = true },
        fire = function(T, ctx) KD.dread(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Lamb's Respite: a 4 s zone where no one drops under 10% health, then a heal for all inside (KD.respite)
    R = {
        name = "Lamb's Respite", spell = "KindredR",
        kind = "custom",
        cd = { 160, 160, 140, 120, 120, 120, 120 }, cost = 100, cast = 0.25, anim = "lamb_spell4", range = 500,
        snd = { hit = false },
        vo = "vo_Kindred_KindredR_cast3D", voChance = 0.8,
        dv = { HealFlat = { 150, 225, 300, 375, 450, 525, 600 }, BuffDuration = 4, AoERadius = 530, Effect1Amount = { 225, 225, 300, 375, 400, 400, 400 }, Effect2Amount = { 4, 4, 4, 4, 0, 0, 0 }, Effect3Amount = { 530, 530, 530, 530, 0, 0, 0 }, Effect4Amount = 400 },
        fire = function(T, ctx) KD.respite(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "marks" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { marks = 0, vigor = 100 } end,
        range = function(T, player, r) return r + KD.bonusRange(T) end,
        onAutoHit = function(T, player, t)
            if t.isGrid then return end
            KD.p(T).lastTarget = t
            KD.vigorHit(T, player)
            KD.dreadHit(T, player, t)
        end,
        onKill = function(T, player, npc) KD.onKill(T, player, npc) end,
        minHp = function(T, player)
            if KD.inRespite(T, player.Position) then return T.maxHp(player) * KD.R_FLOOR end
        end,
        tick = function(T, player)
            local p = KD.p(T)
            KD.markTick(T, player)
            KD.vigorTick(T, player)
            KD.wolfTick(T, player)
            KD.respiteTick(T, player)
            if p.dread then
                p.dread.left = p.dread.left - 1
                if p.dread.left <= 0 or not p.dread.e:Exists() then T.vfxStop(p.dread.fx); p.dread = nil end
            end
        end,
        newRoom = function(T, player)
            local p = KD.p(T)
            if p.hunt then T.vfxStop(p.hunt.fx) end
            if p.frenzy then T.vfxStop(p.frenzy.fx) end
            p.hunt, p.huntDone, p.huntIn, p.frenzy, p.dread, p.respite, p.lastTarget = nil, nil, nil, nil, nil, nil, nil
            p.lastPos = player and player.Position
            if p.wolf then p.wolf.goTo, p.wolf.dashing, p.wolf.o.ms = nil, false, 330 end
        end,
    },
}) D = kit.def
