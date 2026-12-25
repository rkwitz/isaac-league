-- Bel'Veth. Numbers from ../reference/league/belveth (scripts/champ_info.py belveth), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local BV = {}
BV.SHEEN = 0.2                        -- Empress's Decree: 20% attack speed for SheenDuration after an ability (the wiki)
BV.Q_WIDTH = 100                      -- Void Surge's collision radius (the wiki)
BV.W_LEN, BV.W_WIDTH = 660, 100       -- Above and Below: 660 long, 200 wide (the wiki)
BV.E_PER_AS = 0.4                     -- Royal Maelstrom: one more slash per 40% bonus attack speed (the wiki)
BV.SIDES = { "N", "E", "S", "W" }
BV.SIDE_SND = { N = "ne", E = "se", S = "sw", W = "nw" }
BV.CORAL_LENS = { bind = 1 }

function BV.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end
function BV.ult(T) return BV.p(T).trueForm ~= nil end

-- Death in Lavender: takedowns give Lavender stacks (MonsterStacks; ChampionStacks for bosses), each permanently
-- AttackSpeedPerStack (0.1% at level 1 up to 2% at 18); abilities give SheenSpeedPerStack for SheenDuration
function BV.perStack(T)
    local dv, lv = D.passive.dv, T.level()
    local v = dv.ASPerStackLevel1Value
    v = v + dv.ASPerStackInitialBonusPerLevel * math.max(0, math.min(lv, 5) - 1)
    v = v + dv.ASPerStackLevel6BonusPerLevel * math.max(0, math.min(lv, 10) - 5)
    v = v + dv.ASPerStackLevel11BonusPerLevel * math.max(0, lv - 10)
    return v / 100
end
function BV.lavender(T)
    local p = BV.p(T)
    local as = p.stacks * BV.perStack(T)
    if p.trueForm then as = as + (1 + as) * T.val(D.R.dv.TotalASMod, p.trueForm.rank) end   -- true form: total attack speed
    T.buff("lavender", { as = as, seconds = 1e7 })
    p.lvl = T.level()
end
function BV.addStacks(T, n, from)
    local p = BV.p(T)
    p.stacks = p.stacks + n
    BV.lavender(T)
    if from then
        p.essence[#p.essence + 1] = { from = from, t = 0, fx = T.vfx("Belveth_P_Mis_Essence", { pos = from, height = 40 }) }
        T.play("sfx_Belveth_BelvethPassiveMissile_missilelaunch", 0.4)
    end
end
function BV.essenceTick(T, player)
    local p = BV.p(T)
    if p.lvl ~= T.level() then BV.lavender(T) end
    for i = #p.essence, 1, -1 do
        local m = p.essence[i]
        m.t = m.t + 1
        local k = m.t / T.frames(0.4)   -- mTravelTime 0.4
        T.moveVfx(m.fx, m.from + (player.Position - m.from) * math.min(1, k))
        if k >= 1 then table.remove(p.essence, i); T.vfxStop(m.fx); T.play("sfx_Belveth_BelvethP_hit", 0.4) end
    end
end

-- Void Surge: a dash in one of four directions (each its own PerSideCooldown, shortened by attack speed); everything
-- passed through takes BaseDamage (MonsterMod more to monsters). Resets her attack.
function BV.side(dir)
    if math.abs(dir.X) > math.abs(dir.Y) then return dir.X > 0 and "E" or "W" end
    return dir.Y > 0 and "S" or "N"
end
function BV.sideCd(T, rank)
    local haste = D.Q.dv.PerSideCDAttackSpeedMultiplier * 100 * T.bonusAs()
    return T.val(D.Q.dv.PerSideCooldown, rank) * 100 / (100 + haste)
end
function BV.sideReady(T, s) return (BV.p(T).sides[s] or 0) <= 0 end
function BV.surge(T, ctx)
    local p, player = BV.p(T), ctx.player
    local r = ctx.rank
    local s = BV.side(ctx.dir)
    p.sides[s] = T.frames(BV.sideCd(T, r))
    local to = T.room():GetClampedPosition(player.Position + ctx.dir * T.lu(D.Q.dv.DashDistance), 10)
    T.vo("vo_BelVeth_Spell3DQCast", 0.3)
    T.play("sfx_Belveth_BelvethQ_cast", 0.7)
    T.playAction(BV.ult(T) and "spell1_ult_in" or "q_spell1", 1, ctx.dir, false)
    T.vfx(BV.ult(T) and "Belveth_Q_Dash_Ult" or "Belveth_Q_Dash", { model = true, dir = ctx.dir })
    ctx.hits = {}
    local spec = { snd = { hit = false }, onHit = function(T, c, e)
        if not T.validTarget(e) then return end
        local dmg = T.calc(D.Q, "BaseDamage", r) + (T.isChampion(e) and 0 or D.Q.dv.MonsterMod)
        T.damage(player, e, dmg, "physical", true)
        T.vfx("Belveth_Q_Tar", { follow = e, height = T.midHeight(e) })
        T.play("sfx_Belveth_BelvethQ_hit", 0.6)
    end }
    T.dash(ctx, to, D.Q.dv.BaseDashSpeed + T.ms(), { hitPath = true, width = BV.Q_WIDTH, spec = spec,
        onEnd = function(T) T.resetAttack(); T.playAction(BV.ult(T) and "spell1_ult_out" or "qspell1_out_idle", 1, nil, true) end })
end
function BV.sideTick(T)
    local p = BV.p(T)
    for _, s in ipairs(BV.SIDES) do
        if (p.sides[s] or 0) > 0 then
            p.sides[s] = p.sides[s] - 1
            if p.sides[s] <= 0 then T.play("sfx_Belveth_BelvethQ_buffactivate_" .. BV.SIDE_SND[s], 0.4) end
        end
    end
end

-- Above and Below: her tail slams a line ahead (from where she stood): Damage, a Duration knock-up and a slow.
-- Each enemy hit refreshes Void Surge's cooldown in its direction.
function BV.tail(T, ctx)
    local p, player = BV.p(T), ctx.player
    local r = ctx.rank
    local dv = D.W.dv
    local from = ctx.from or player.Position
    T.play("sfx_Belveth_BelvethW_missilelaunch", 0.6)
    T.vfx("Belveth_W_Cas_Trail", { pos = from + ctx.dir * T.lu(BV.W_LEN / 2), dir = ctx.dir })
    local hit = false
    for _, e in ipairs(T.inLine(from, ctx.dir, T.lu(BV.W_LEN), T.lu(BV.W_WIDTH))) do
        if not e.isGrid and T.validTarget(e) then
            local to = e.Position - player.Position
            if to:Length() > 1 then p.sides[BV.side(to:Normalized())] = 0 end
            T.damage(player, e, T.calc(D.W, "Damage", r), "magic", true)
            T.knockUp(e, T.val(dv.Duration, r))
            T.slow(e, dv.SlowPercent, dv.SlowDuration)
            T.vfx("Belveth_W_Tar", { follow = e, height = T.midHeight(e) })
            hit = true
        end
    end
    if hit then T.play("sfx_Belveth_BelvethW_hit", 0.7); T.play("sfx_Belveth_BelvethW_knockup", 0.6) end
end

-- Royal Maelstrom: she stops for TotalDuration, takes DRPercent less damage and slashes NumberOfStrikes times (one
-- more per 40% bonus attack speed), each at the enemy with the lowest health share within 500: DamagePerStrike,
-- up to MissingHealthMult more by its missing health, MonsterMod times on monsters; BonusLifeSteal of it heals her.
-- Recast (after 0.75 s) or another ability ends it.
function BV.maelstrom(T, ctx)
    local p, player = BV.p(T), ctx.player
    local r = ctx.rank
    local dv = D.E.dv
    local n = dv.NumberOfStrikes + math.floor(T.bonusAs() / BV.E_PER_AS)
    p.storm = { rank = r, n = n, done = 0, t = 0, every = T.frames(dv.TotalDuration) / n,
        pool = T.vfx("Belveth_E_pool", { pos = player.Position, track = dv.TotalDuration }) }
    T.buff("maelstrom", { dr = T.val(dv.DRPercent, r), seconds = dv.TotalDuration })
    T.vfx(T.bonusAs() > 1 and "Belveth_E_Cas_Faster" or "Belveth_E_Cas", { model = true })
    T.vo("vo_BelVeth_BelVethE_cast3D", 0.4)
    T.play("sfx_Belveth_BelvethE_cast", 0.7)
    T.stopMoving()
    T.channel({ key = "E", seconds = dv.TotalDuration, anim = BV.ult(T) and "spell3_attack_fast_ult" or "spell3_attack_slow",
        onEnd = function(T) BV.stormEnd(T) end })
    T.state().s.E.recast = { left = T.frames(dv.TotalDuration), text = "E" }
end
function BV.stormEnd(T)
    local p = BV.p(T)
    if not p.storm then return end
    T.vfxStop(p.storm.pool)
    p.storm = nil
    T.endBuff("maelstrom")
    T.state().s.E.recast = nil
    local ch = T.state().channel
    if ch and ch.key == "E" then T.endChannel("recast") end
end
function BV.recastE(T)
    local s = BV.p(T).storm
    if not s or s.t < T.frames(0.75) then return false end
    BV.stormEnd(T)
    return true
end
function BV.stormTick(T, player)
    local s = BV.p(T).storm
    if not s then return end
    s.t = s.t + 1
    if s.done >= s.n or s.t < (s.done + 1) * s.every then return end
    s.done = s.done + 1
    local best, bestK, bestD
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.E.range))) do
        if not e.isGrid and T.validTarget(e) then
            local cur, mx = T.leagueHp(e)
            local k = cur / math.max(1, mx)
            local d = e.Position:Distance(player.Position)
            if not best or k < bestK - 1e-3 or (math.abs(k - bestK) <= 1e-3 and d < bestD) then best, bestK, bestD = e, k, d end
        end
    end
    T.play(s.n > 8 and "sfx_Belveth_BelvethE_slice_cast_fast" or "sfx_Belveth_BelvethE_slice_cast", 0.5)
    if not best then return end
    local dv = D.E.dv
    local dmg = T.calc(D.E, "DamagePerStrike", s.rank) * (1 + dv.MissingHealthMult * (1 - bestK))
    if not T.isChampion(best) then dmg = dmg * dv.MonsterMod end
    local dealt = T.damage(player, best, dmg, "physical", true) or 0
    T.heal(player, dealt * T.val(dv.BonusLifeSteal, s.rank))
    T.vfx("Belveth_E_Tar", { follow = best, height = T.midHeight(best), dir = best.Position - player.Position })
    T.play("sfx_Belveth_BelvethE_hit", 0.5)
end

-- Endless Banquet. Passive: her attacks on one enemy add FinalOnHitDamage true damage per attack on it so far
-- (RPassiveStackDuration); takedowns leave Void Coral for CorpseDuration. Active: she devours a coral near the cursor:
-- after the cast it explodes (AoERange) for TotalExplosionDamage plus MissingHealthDamage of missing health (at most
-- MaxExecuteVsMonsters on monsters) as true damage, gives a Lavender stack and her true form for SteroidDuration
-- (SteroidDurationUpgrade from StackThresholdForUpgrade stacks, for good from StackThresholdForPermanent):
-- MaxHealthOnDevour health, BonusAARange range, TotalASMod total attack speed, SizeIncreasePercent bigger.
function BV.coral(T, at)
    local p = BV.p(T)
    local c = T.pet({ model = "belveth_coral", pos = at, seconds = D.R.dv.CorpseDuration, ms = 0, range = 0, fixed = true,
        anims = { idle = "bind", run = "bind", attacks = { "bind" }, death = "bind", dormant = "bind" }, lens = BV.CORAL_LENS,
        onEnd = function(T, pet)
            local q = BV.p(T)
            for i = #q.corals, 1, -1 do if q.corals[i] == pet then table.remove(q.corals, i) end end
            T.play("sfx_Belveth_BelvethRCorpse_OnBuffDeactivate", 0.4)
        end })
    c.dormant = true
    p.corals[#p.corals + 1] = c
end
function BV.coralAt(T, player, aim)
    local best, bd
    for _, c in ipairs(BV.p(T).corals) do
        if not c.gone and not c.dying and c.pos:Distance(player.Position) <= T.lu(D.R.range) + 20 then
            local d = c.pos:Distance(aim)
            if not best or d < bd then best, bd = c, d end
        end
    end
    return best
end
function BV.devour(T, ctx)
    local p, player = BV.p(T), ctx.player
    local c = ctx.coral
    if not c or c.gone then return end
    local at = c.pos
    T.petEnd(c)
    T.vfx("Belveth_R_Explosion", { pos = at })
    T.vo("vo_BelVeth_Spell3DRHit", 0.6)
    T.play("sfx_Belveth_BelvethR_hit", 0.8)
    local dv = D.R.dv
    for _, e in ipairs(T.enemiesNear(at, T.lu(dv.AoERange))) do
        if not e.isGrid and T.validTarget(e) then
            local cur, mx = T.leagueHp(e)
            local miss = dv.MissingHealthDamage * (mx - cur)
            if not T.isChampion(e) then miss = math.min(miss, dv.MaxExecuteVsMonsters) end
            T.damage(player, e, T.calc(D.R, "TotalExplosionDamage", ctx.rank) + miss, "true", true)
            T.vfx("Belveth_R_Explosion_Tar", { follow = e, height = T.midHeight(e) })
        end
    end
    BV.addStacks(T, dv.PassiveStacksOnDevour, at)
    BV.trueForm(T, ctx.rank)
end
function BV.trueForm(T, rank)
    local p = BV.p(T)
    local dv = D.R.dv
    local sec = p.stacks >= dv.StackThresholdForPermanent and 1e7 or p.stacks >= dv.StackThresholdForUpgrade and dv.SteroidDurationUpgrade or dv.SteroidDuration
    if p.trueForm then T.vfxStop(p.trueForm.fx) end
    p.trueForm = { rank = rank, left = T.frames(sec), fx = T.vfx("Belveth_R_EyeGlow", { model = true, track = math.min(sec, 1e5) }) }
    T.buff("trueForm", { hp = T.calc(D.R, "MaxHealthOnDevour", rank), seconds = sec })
    BV.lavender(T)
    T.vfx("Belveth_R_Cas_Body", { model = true })
    T.play("sfx_Belveth_BelvethR_transform", 0.8)
    T.play("sfx_Belveth_BelvethRSteroid_cast", 0.6)
end
function BV.formTick(T)
    local f = BV.p(T).trueForm
    if not f or f.left > 1e6 then return end
    f.left = f.left - 1
    if f.left <= 0 then
        BV.p(T).trueForm = nil
        T.vfxStop(f.fx)
        T.vfx("Belveth_R_End", { model = true })
        BV.lavender(T)
    end
end
function BV.banquet(T, player, t)
    if T.rank("R") == 0 or t.isGrid then return end
    local p = BV.p(T)
    local h = GetPtrHash(t)
    local st = p.marks[h]
    if not st or T.frame() > st.expires then st = { n = 0 }; p.marks[h] = st end
    st.n = st.n + 1
    T.damage(player, t, T.calc(D.R, "FinalOnHitDamage", T.rank("R")) * st.n, "true", true)
    T.vfx("Belveth_R_Passive_Tar", { follow = t, height = T.midHeight(t) })
    T.play("sfx_Belveth_BelvethRPassive_hit", 0.4)
    st.expires = T.frame() + T.frames(D.R.dv.RPassiveStackDuration)
end

local kit = T.define("belveth", {
    base = { hp = 580, hpLvl = 105, regen = 6, regenLvl = 0.6, ad = 55, adLvl = 1.5, armor = 28, armorLvl = 5, mr = 32, mrLvl = 2.05, ms = 340, range = 150, as = 0.67, asLvl = 0, windupOffset = 0 },
    -- no resource
    anims = {
        idle = "idle1_relaxed_base", run = "run_combat", death = "death", runSpeed = 340,   -- she glides (no feet to measure): base MS
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            additive_headscale = 0.07, attack_fast1a = 0.33, attack_fast1b = 3.03, attack_fast1neg90 = 0.7,
            attack_fast1pos90 = 0.7, attack_fast1run = 0.7, attack_fast2a = 0.33, attack_fast2b = 3,
            attack_fast2neg90 = 0.7, attack_fast2pos90 = 0.7, attack_fast2run = 0.7, ["attack_slow1_torun-90"] = 0.7,
            attack_slow1_torun = 0.7, attack_slow1_torun90 = 0.7, attack_slow1a = 0.43, attack_slow1b = 2.6,
            ["attack_slow2_torun-90"] = 0.7, attack_slow2_torun = 0.7, attack_slow2_torun90 = 0.7, attack_slow2a = 0.37,
            attack_slow2b = 2.67, attack_ult_slowtofast1 = 0.5, attack_ult_slowtofast1_pt2 = 1.2, attack_ult_slowtofast2 = 0.37,
            attack_ult_slowtofast2_pt2 = 1.17, attack_ult_superfast_loopmultiples1 = 1.77, attack_ult_superfast_loopmultiples2 = 1.77, attack_ult_superfast_loopmultiples3 = 1.77,
            attackswipe1 = 3.03, attackswipe1_in = 0.33, attackswipe2 = 3.03, attackswipe2_in = 0.33,
            channel_loop = 1.2, channel_wndup = 1.07, combatidle_to_noncombatidle = 1.03, combatrun_to_noncombatrun = 2.37,
            dance_loop = 6.63, dance_start = 1.7, death = 3.77, homeguard = 4.03,
            homeguard_glide = 4.03, homeguard_start = 5.23, homeguard_torun = 1.23, idle1_combat = 4.03,
            idle1_combat_variation2 = 7.97, idle1_in = 1.83, idle1_relaxed_base = 8, idle1_relaxed_var1 = 8.03,
            idle_to_run = 1.7, idle_ult = 4.03, idle_ult_in = 4.03, idle_ult_var1 = 4.03,
            idle_ult_var2 = 4.87, joke = 9.37, knockup = 1, laugh = 4.47,
            q_spell1 = 0.3, qspell1_out_idle = 0.3, qspell1_toidle = 1.83, qspell1_toidlecombat = 2.2,
            qspell1_torun = 2.43, qspell1_toruncombat = 1.73, recall02 = 9.37, respawn = 1.77,
            respawn_ult = 1.77, run_combat = 2.03, run_combat_var1 = 4.37, run_combat_var2 = 1.7,
            run_ult = 4.03, run_ult_var1 = 4.03, runclosed = 2.7, spell1_ult_in = 0.2,
            spell1_ult_out = 0.27, spell1_ult_toidle = 1.33, spell1_ult_torun = 1.5, ["spell2_-180"] = 1.5,
            spell2_0 = 1.5, spell2_180 = 1.5, ["spell2_ult_-180"] = 1.5, spell2_ult_0 = 1.5,
            spell2_ult_180 = 1.5, spell3_attack_fast_ult = 2.03, spell3_attack_slow = 2.03, spell3_attack_toidle_0 = 1.17,
            spell3_attack_torun_ult_0 = 1.17, spell3_noattack = 2.23, spell3_noattack_torunrelax_0 = 0.97, spell3_noattack_ult = 2.17,
            spell4 = 3.37, stun = 0.97, taunt = 4.23,
        },
        impact = { attack_slow1a = 9, attack_slow2a = 9, attack_fast1a = 7, attack_fast2a = 7, attack_ult_slowtofast1 = 9, attack_ult_slowtofast2 = 9 },   -- castFrame 9 (the fast clips are 10 frames long)
    },
    attack = {
        anims = { "attack_slow1a", "attack_slow2a" }, crit = "attack_slow1a",
        snd = { "sfx_Belveth_BelvethBasicAttack", "sfx_Belveth_BelvethBasicAttack" },
        hit = "Belveth_BA_Tar", critHit = "Belveth_BA_Crit_Tar",
    },
    greet = "vo_Belveth_Move2DFirst",
    -- Death in Lavender: BV.addStacks / BV.lavender (a lasting attack speed buff), Empress's Decree on each cast
    passive = {
        name = "Death in Lavender",
        dv = { MonsterStacks = 1, ChampionStacks = 2, ARAMBonusStacks = 1, TakedownDuration = 4, SheenDuration = 3, BaronBuffDuration = 180, SheenNumberOfAttacks = 2, AttackADRatio = 1, OnHitRatio = 1, BrawlBonusStacks = 2, ASPerStackLevel1Value = 0.1, ASPerStackInitialBonusPerLevel = 0.05, ASPerStackLevel6BonusPerLevel = 0.1, ASPerStackLevel11BonusPerLevel = 0.15 },
        calc = {
            AttackSpeedPerStack = function(T, v, c) return BV.perStack(T) end,
            SheenSpeedPerStack = function(T, v, c) return BV.SHEEN end,
            TotalAttackSpeedFromStacks = function(T, v, c) return BV.perStack(T) * BV.p(T).stacks end,
        },
        pct = { SheenSpeedPerStack = true, AttackSpeedPerStack = true, TotalAttackSpeedFromStacks = true },
        text = function(T) return tostring(BV.p(T).stacks or 0) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Void Surge: BV.surge (the four sides' cooldowns: BV.sideTick)
    Q = {
        name = "Void Surge", spell = "BelvethQ",
        kind = "custom",
        cd = { 4, 4, 3.25, 2.5, 1.75, 1, 1 }, range = 400,
        snd = { cast = false, hit = false },
        dv = { PerSideCooldown = { 16, 16, 15, 14, 13, 12, 11 }, PerSideCDAttackSpeedMultiplier = 0.2, BaseDashSpeed = 850, DashDistance = 400, MaxDistanceOverWalls = 625, RiftDashSpeed = 1500, CDReduction = 0.5, AttackSpeed = 0.4, NumberOfAttacks = 2, SpeedDuration = 4, AttackSpeedDuration = 2, BaseHealthSteal = { 0, 0.01, 0.02, 0.03, 0.04, 0.05, 0.06 }, ADRatio = 1.05, Damage = { 10, 12, 14, 16, 18, 20, 22 }, MonsterMod = 70, MinonMod = 1 },
        calc = {
            BaseDamage = function(T, v, c) return v("Damage") + v("ADRatio") * T.totalAd() end,
            SideCooldown = function(T, v, c, rank) return BV.sideCd(T, rank or 1) end,
        },
        canCast = function(T, ctx) return BV.sideReady(T, BV.side(ctx.dir)) end,
        fire = function(T, ctx) BV.surge(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Above and Below: BV.tail
    W = {
        name = "Above and Below", spell = "BelvethW",
        kind = "custom",
        cd = { 12, 12, 11, 10, 9, 8, 10 }, cast = 0.5, anim = "spell2_0", range = BV.W_LEN, width = BV.W_WIDTH,
        snd = { cast = "sfx_Belveth_BelvethW_OnCast", hit = false }, vo = "vo_BelVeth_BelVethW_cast3D", voChance = 0.4,
        vfx = { tell = "Belveth_W_Tell", cast = "Belveth_W_TailTell" },
        dv = { Duration = { 0.5, 0.6, 0.7, 0.8, 0.9, 1, 1.1 }, BaseDamage = { 20, 80, 140, 200, 260, 320, 380 }, SlowPercent = 0.3, SlowDuration = 2 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 1.5 * T.ap() end,
        },
        fire = function(T, ctx) BV.tail(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Royal Maelstrom: BV.maelstrom, BV.stormTick, the recast BV.recastE
    E = {
        name = "Royal Maelstrom", spell = "BelvethE",
        kind = "self",
        cd = { 24, 24, 21, 18, 15, 12, 12 }, range = 500,
        snd = { cast = "sfx_Belveth_BelvethE_OnCast", hit = false },
        dv = { TotalDuration = 1.5, AttackSpeedMult = 8, DamagePerHit = { 8, 10, 12, 14, 16, 18, 20 }, OnHitRatio = 0.12, NumberOfStrikes = 6, MonsterMod = 2, MissingHealthMult = 1, DRPercent = { 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7 }, BonusLifeSteal = { 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45 } },
        calc = {
            TotalStrikes = function(T, v, c) return v("NumberOfStrikes") + math.floor(T.bonusAs() / BV.E_PER_AS) end,
            DamagePerStrike = function(T, v, c) return v("DamagePerHit") + 0.12 * T.totalAd() end,
            MaxDamagePerStrikeTooltip = function(T, v, c) return c("DamagePerStrike") * (1 + v("MissingHealthMult")) end,
        },
        fire = function(T, ctx) BV.maelstrom(T, ctx) end,
        recast = function(T, rc, player, aim) return BV.recastE(T) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Endless Banquet: the on-hit BV.banquet, coral BV.coral (hooks.onKill), the devouring BV.devour / BV.trueForm
    R = {
        name = "Endless Banquet", spell = "BelvethR",
        kind = "custom",
        cd = 1, cast = 1, anim = "spell4", range = 450,
        snd = { cast = "sfx_Belveth_BelvethR_OnCast", hit = false },
        dv = { PassiveStacksOnDevour = 1, OnHitDamage = { 0, 2, 4, 6, 8, 10, 12 }, CorpseDuration = 15, BaseDamage = { 100, 150, 200, 250, 300, 350, 400 }, MissingHealthDamage = 0.2, AoERange = 500, MaxExecuteVsMonsters = 1500, SteroidDuration = 45, SteroidDurationUpgrade = 90, StackThresholdForUpgrade = 40, StackThresholdForPermanent = 80, VoidDuration = 180, MinionRadius = 1000, BonusAARange = { -25, 25, 75, 125, 175, 225, 275 }, RPassiveStackDuration = 5, BaseMaxHealth = { -50, 100, 250, 400, 550, 700, 850 }, TotalASMod = { -0.01, 0.06, 0.13, 0.2, 0.27, 0.34, 0.41 }, MaxEpicMonsterStacks = 8, VoidlingHPScale = { -0.05, 0.2, 0.45, 0.7, 0.95, 1.2, 1.45 }, VoidlingADScale = 1.1, MeleeVoidlingSkinScaleMod = 0.15, VoidlingMovementSpeedMod = 100, SizeIncreasePercent = { -0.03, 0.05, 0.13, 0.21, 0.29, 0.37, 0.45 } },
        calc = {
            FinalOnHitDamage = function(T, v, c) return v("OnHitDamage") + 0.03 * T.bonusAd() end,
            MaxHealthOnDevour = function(T, v, c) return v("BaseMaxHealth") + 1.5 * T.bonusAd() + 1.5 * T.ap() end,
            TotalExplosionDamage = function(T, v, c) return v("BaseDamage") + 1.5 * T.ap() end,
        },
        indicatorAt = function(T, player, aim) local c = BV.coralAt(T, player, aim); return c and c.pos end,
        canCast = function(T, ctx)
            ctx.coral = BV.coralAt(T, ctx.player, ctx.aim)
            if not ctx.coral then return false end
            T.vfx("Belveth_R_Tell", { pos = ctx.coral.pos })
            return true
        end,
        fire = function(T, ctx) BV.devour(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "stacks" },   -- saved with the run (main.lua S.packKit)
        kept = function(T) BV.lavender(T) end,
        reset = function(T, K) K.p = { stacks = 0, sides = {}, essence = {}, corals = {}, marks = {} } end,
        onCast = function(T, ctx)
            if ctx.key ~= "E" then BV.stormEnd(T) end
            T.buff("decree", { as = BV.SHEEN, seconds = D.passive.dv.SheenDuration })
        end,
        onKill = function(T, player, npc)
            if npc.isGrid then return end
            BV.addStacks(T, T.isChampion(npc) and D.passive.dv.ChampionStacks or D.passive.dv.MonsterStacks, npc.Position)
            if T.rank("R") > 0 then BV.coral(T, npc.Position) end
        end,
        onAutoHit = function(T, player, t) BV.banquet(T, player, t) end,
        speedMult = function(T) return BV.p(T).storm and 0 or 1 end,   -- she can't move while slashing
        noAttack = function(T) return BV.p(T).storm ~= nil end,
        range = function(T, player, r) local f = BV.p(T).trueForm; if f then return r + T.val(D.R.dv.BonusAARange, f.rank) end return r end,
        modelScale = function(T) local f = BV.p(T).trueForm; if f then return 1 + T.val(D.R.dv.SizeIncreasePercent, f.rank) end end,
        slotText = function(T, k)
            if k ~= "Q" or T.rank("Q") == 0 then return end
            local s = ""
            for _, d in ipairs(BV.SIDES) do if BV.sideReady(T, d) then s = s .. d end end
            return s
        end,
        locomotion = function(T, moving)
            if BV.ult(T) then return moving and "run_ult" or "idle_ult", 340 end
        end,
        attackAnim = function(T, n, player, t)
            local fast = T.attackSeconds(player) < 0.5
            local i = n % 2 + 1
            if BV.ult(T) then return "attack_ult_slowtofast" .. i, "sfx_Belveth_BelvethBasicAttack" end
            T.play(fast and "sfx_Belveth_BelvethBasicAttack_cast_fast" or "sfx_Belveth_BelvethBasicAttack_cast_slow", 0.5)
            return (fast and "attack_fast" or "attack_slow") .. i .. "a", "sfx_Belveth_BelvethBasicAttack"
        end,
        tick = function(T, player)
            BV.essenceTick(T, player)
            BV.sideTick(T)
            BV.stormTick(T, player)
            BV.formTick(T)
        end,
        newRoom = function(T, player)
            local p = BV.p(T)
            for _, m in ipairs(p.essence) do T.vfxStop(m.fx) end
            p.essence, p.marks = {}, {}
            for _, c in ipairs(p.corals) do if not c.gone then T.petEnd(c) end end
            p.corals = {}
        end,
    },
}) D = kit.def
