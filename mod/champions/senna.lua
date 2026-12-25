-- Senna. Numbers from ../reference/league/senna (scripts/champ_info.py senna), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local SN = {}
SN.Q_CAST = 0.4                          -- Piercing Darkness winds up like an attack (castFrame 24 at her attack rate)
SN.W_RANGE, SN.W_SPEED, SN.W_W = 1300, 1200, 70
SN.R_LEN, SN.R_W = 2500, 180             -- the beam crosses the room (League: global)
SN.R_DELAY = 0.5                         -- between the cast and the beam (PostCastAnimLock)
SN.SOUL_GRAB = 1.6                       -- seconds between absorbing souls (an attack of hers, Attack_Passive1)

function SN.p(T) return T.state().p end
function SN.stacks(T) local K = T.state(); return K and K.p.stacks or 0 end
function SN.tiers(T) return math.floor(SN.stacks(T) / D.passive.dv.StacksForBonus) end

function SN.addStack(T, n)
    local p = SN.p(T)
    p.stacks = p.stacks + (n or 1)
    T.vfx("Senna_P_Soul_Take", { model = true })
    T.play("sfx_Senna_SennaPassiveStacks_OnHitLocation", 0.6)
end
-- Absolution: enemy champions hit twice by attacks or abilities give up Mist and BonusCurentHealthDamage % of their
-- current health
function SN.champHit(T, player, e)
    if e.isGrid or not T.isChampion(e) or not T.validTarget(e) then return end
    local p, pv = SN.p(T), D.passive
    local h = GetPtrHash(e)
    local m = p.marks[h]
    if not m or m.left <= 0 then
        p.marks[h] = { n = 1, left = T.frames(pv.dv.MarkDuration), fx = T.vfx("Senna_P_soul_ready", { follow = e, height = T.midHeight(e) * 2, track = pv.dv.MarkDuration }) }
        T.play("sfx_Senna_SennaPassiveMarker_OnBuffActivate", 0.5)
        return
    end
    T.vfxStop(m.fx)
    p.marks[h] = nil
    T.play("sfx_Senna_SennaPassiveMarker_OnBuffDeactivate", 0.6)
    T.vfx("Senna_P_purifiedSoul", { follow = e, height = T.midHeight(e) })
    local hp = T.leagueHp(e)
    T.damage(player, e, hp * T.calc(pv, "BonusCurentHealthDamage", 1) / 100, "physical", true)
    SN.addStack(T)
end
-- souls of slain enemies: SoulDropPercentChance each, lasting SoulDuration s
function SN.dropSoul(T, pos)
    local p, pv = SN.p(T), D.passive
    if math.random() >= pv.dv.SoulDropPercentChance then return end
    local ang = math.random() * 360
    local r = T.lu(pv.dv.SoulTravelVarianceRadiusInner + math.random() * (pv.dv.SoulTravelVarianceRadiusOuter - pv.dv.SoulTravelVarianceRadiusInner))
    local at = Game():GetRoom():GetClampedPosition(pos + Vector(r, 0):Rotated(ang), 20)
    T.vfx("Senna_P_Soul_Spawn", { pos = pos })
    T.play("sfx_Senna_SennaSoul_spawn", 0.6)
    p.souls[#p.souls + 1] = { pos = at, left = T.frames(pv.dv.SoulDuration), fx = T.vfx("Senna_P_soul", { pos = at, height = 30, track = pv.dv.SoulDuration }) }
end
-- she shoots a soul within her attack range when not otherwise attacking, absorbing its Mist
function SN.soulTick(T, player)
    local p = SN.p(T)
    if p.grab > 0 then p.grab = p.grab - 1 end
    for i = #p.souls, 1, -1 do
        local s = p.souls[i]
        s.left = s.left - 1
        if s.left <= 0 then
            T.vfxStop(s.fx); T.vfx("Senna_P_Soul_Death", { pos = s.pos })
            table.remove(p.souls, i)
        elseif p.grab <= 0 and not T.locked() and player.Position:Distance(s.pos) <= T.lu(D.base.range + SN.tiers(T) * D.passive.dv.BonusRange) then
            p.grab = T.frames(SN.SOUL_GRAB)
            T.playAction("senna_attackpassive01", 1.5, T.dirTo(player.Position, s.pos), true)
            T.play("sfx_Senna_SennaBasicAttackSouls_OnCast", 0.8)
            T.vo("vo_Senna_SennaBasicAttackSouls_cast3D", 0.2)
            T.vfxStop(s.fx)
            T.vfx("Senna_P_soulSteal", { pos = s.pos, dir = T.dirTo(s.pos, player.Position), target = player, track = 0.4 })
            T.play("sfx_Senna_SennaBasicAttackSouls_OnHit", 0.7)
            table.remove(p.souls, i)
            SN.addStack(T)
        end
    end
end

-- Piercing Darkness: through the target, RectangleRange long, every enemy in it; heals Senna herself (League: allies)
function SN.q(T, player, ctx)
    local sp, r = D.Q, ctx.rank
    local dir = ctx.dir
    T.vfx("Senna_Q_tacLight_beam", { pos = player.Position, dir = dir, track = 0.3 })
    T.vfx("Senna_Q_AOE", { pos = player.Position, dir = dir })
    for _, e in ipairs(T.inLine(player.Position, dir, T.lu(sp.dv.RectangleRange), T.lu(sp.dv.RectangleWidthEnemy / 2))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(sp, "TotalDamage", r), "physical", true)
            T.vfx("Senna_Q_hitFlash", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Senna_SennaQ_enemy_hit", 0.7)
            if T.validTarget(e) then T.slow(e, T.calc(sp, "TotalSlow", r), T.val(sp.dv.SlowDuration, r)) end
            SN.champHit(T, player, e)
        end
    end
    T.heal(player, T.calc(sp, "TotalHeal", r))
    T.vfx("Senna_Q_hitFlash_heal", { model = true })
    T.play("sfx_Senna_SennaQ_ally_hit", 0.6)
end

-- Last Embrace: the first enemy hit; DelayTime s later it and enemies near it are rooted
function SN.wTick(T, player, w)
    w.left = w.left - 1
    if w.left > 0 then return false end
    local sp = D.W
    local pos = T.validTarget(w.e) and w.e.Position or w.pos
    T.vfx("Senna_W_AoE", { pos = pos })
    T.play("sfx_Senna_SennaWRoot_ground_hit", 0.8)
    local secs = T.val(sp.dv.RootDuration, w.rank)
    for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.radius))) do
        if not e.isGrid and T.validTarget(e) then
            T.root(e, secs)
            T.vfx("Senna_W_Root", { follow = e, track = secs })
            T.play("sfx_Senna_SennaWRoot_buffactivate", 0.5)
        end
    end
    return true
end

-- Dawning Shadow: the beam (enemies take TotalDamage: League hurts only champions, Isaac has few) and her shield
function SN.rBeam(T, player, r)
    local sp = D.R
    T.vfx("Senna_R_centerBeam", { pos = player.Position, dir = r.dir, track = 0.5 })
    T.vfx("Senna_R_holyWave", { pos = player.Position, dir = r.dir, track = 0.5 })
    T.play("sfx_Senna_SennaR_OnMissileLaunch", 0.9)
    for _, e in ipairs(T.inLine(player.Position, r.dir, T.lu(SN.R_LEN), T.lu(SN.R_W))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(sp, "TotalDamage", r.rank), "physical", true)
            T.vfx("Senna_R_Tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Senna_SennaR_OnHit", 0.7)
            SN.champHit(T, player, e)
        end
    end
    T.shield(T.calc(sp, "TotalShield", r.rank), sp.dv.ShieldDuration)
    T.vfx("Senna_R_Shield", { model = true, track = sp.dv.ShieldDuration })
    T.play("sfx_Senna_SennaRAlly_OnBuffActivate", 0.6)
end

local kit = T.define("senna", {
    base = { hp = 530, hpLvl = 89, regen = 3.5, regenLvl = 0.55, ad = 50, adLvl = 0, armor = 25, armorLvl = 4, mr = 33, mrLvl = 1.1, ms = 330, range = 600, as = 0.625, asLvl = 0.026, windupOffset = 0 },
    mana = { 350, 45, 2.3, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "senna_idle01", run = "senna_run01", death = "senna_death01", runSpeed = 359.3,   -- the run clip's own speed (feet) x skin scale
        spawn = "senna_respawn01",   -- played in the recall arrival beam
        len = {
            senna_attack01 = 3.33, ["senna_attack01_-90"] = 3.33, senna_attack01_90 = 6.67, senna_attack01_out = 2.73,
            ["senna_attack01_out_-90"] = 1.03, senna_attack01_out_0 = 1.03, senna_attack01_out_90 = 1.03, senna_attack02 = 3.33,
            ["senna_attack02_-90"] = 3.33, senna_attack02_90 = 3.33, senna_attack02_out = 2.73, senna_attack03 = 3.33,
            ["senna_attack03_-90"] = 3.33, senna_attack03_90 = 3.33, senna_attack03_out = 2.73, senna_attackpassive01 = 1.7,
            senna_attackpassive01_toidle = 1.23, senna_attackpassive01_torun = 1.23, senna_channel_in = 1.37, senna_channel_loop = 0.7,
            senna_crit01 = 3.33, ["senna_crit01_-90"] = 3.33, senna_crit01_90 = 3.33, senna_crit01_out = 2.73,
            senna_dance01_in = 2.03, senna_dance01_loop = 4.53, senna_death01 = 3.7, senna_homeguard01 = 1.03,
            senna_homeguard01_in = 0.7, senna_homeguard01_out_torun = 1.27, ["senna_homeguard01_turn_-90"] = 0.33, senna_homeguard01_turn_0 = 0.33,
            senna_homeguard01_turn_90 = 0.33, senna_idle01 = 2.67, senna_idle01_toidle02 = 1.77, senna_idle01_var01 = 2.67,
            senna_idle02 = 2.03, senna_idle02_toidle01 = 1.23, senna_idle02_torun01 = 1.13, senna_idle02_var01 = 4.03,
            senna_joke01 = 10.37, senna_laugh01 = 3.87, senna_recall = 8.7, senna_recall_winddown = 1.9,
            senna_respawn01 = 1.37, senna_run01 = 1.03, senna_run01_in_var01 = 3.03, senna_run01_towalk01 = 1.13,
            ["senna_run01_turn_-90"] = 0.43, senna_run01_turn_0 = 0.43, senna_run01_turn_90 = 0.43, senna_spawn01 = 4.03,
            senna_spell1 = 1.03, senna_spell1_out = 4.37, senna_spell2 = 1.17, senna_spell2_toidle02 = 1.53,
            ["senna_spell2_torun_-180"] = 1.03, ["senna_spell2_torun_-90"] = 1.07, senna_spell2_torun_0 = 1.07, senna_spell2_torun_180 = 1.07,
            senna_spell2_torun_90 = 1.07, senna_spell3_idle = 2.63, senna_spell3_inidle = 1.87, senna_spell3_inrun = 1.43,
            senna_spell3_out_toidle = 1.17, senna_spell3_out_torun = 1.13, senna_spell3_run = 2.97, senna_spell3_toidle = 0.97,
            senna_spell3_torun = 1.03, senna_spell4 = 1.27, senna_spell4_toidle = 2, senna_spell4_torun = 2.07,
            senna_taunt01 = 6.53, senna_walk01 = 1.17, senna_walk01_toidle01 = 2.17, ["senna_walk01_turn_-90"] = 0.53,
            senna_walk01_turn_0 = 0.53, senna_walk01_turn_90 = 0.53,
        },
        impact = { senna_attack01 = 14, senna_attack02 = 14, senna_attack03 = 14, senna_crit01 = 14 },   -- castFrame
    },
    attack = {
        anims = { "senna_attack01", "senna_attack02" }, crit = "senna_crit01",
        snd = { "sfx_Senna_SennaBasicAttack", "sfx_Senna_SennaBasicAttack2" },
        missile = { vfx = "Senna_BA_muzzleFlash", speed = 8000 },   -- launchAuto draws the shot
        hit = "Senna_BA_Hit",
    },
    -- Absolution: Mist stacks from souls (SN.dropSoul / SN.soulTick) and champions hit twice (SN.champHit);
    -- stacks give AD (adBonus), and every StacksForBonus range (range) and crit chance (critBonus)
    passive = {
        name = "Absolution",
        dv = { ADPerStack = 0.75, StacksForBonus = 20, SoulDuration = 8, BonusRange = 20, CritDamageMod = 0.8, BonusCritChance = 10, CritToLifestealConversionPercent = 0.35, SoulDropPercentChance = 0.32, SoulDropPercentChanceOnSennaKill = 0.05, MSStealDuration = 0.5, SoulTravelDistanceBad = 350, SoulTravelDistanceGood = -50, SoulTravelVarianceRadiusInner = 130, SoulTravelVarianceRadiusOuter = 150, ChanceForGoodSoul = 0.2, ThreshSoulsToTriggerQuest = 50, SennaSoulsToTriggerQuest = 100, QuestRewardForSennaStacks = 40, QuestRewardSennaAPPerStack = 1, QuestRewardSennaArmorPerStack = 1, QuestRewardForThreshStacks = 40, QuestAssistWindow = 3, MarkDuration = 4, ArmorShredDuration = 6 },
        calc = {
            BonusOnHitDamage = function(T, v, c) return 0.2 * T.totalAd() end,
            MSSteal = function(T, v, c) return T.breakpoints(0.1, 0, { { 6, 0, 0.05 }, { 9, 0, 0.05 } }) end,
            BonusCurentHealthDamage = function(T, v, c) return T.breakpoints(1, 1, { { 11, 0, 0 } }) end,
            Stacks = function(T, v, c) return SN.stacks(T) end,
        },
        pct = { MSSteal = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    Q = {
        name = "Piercing Darkness", spell = "SennaQ",
        kind = "target",
        cd = 15, cost = { 70, 80, 90, 100, 110, 110 }, cast = SN.Q_CAST, anim = "senna_spell1", range = 600,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Senna_SennaQ_cast3D",
        dv = { BaseDamage = { 5, 30, 55, 80, 105, 130, 155 }, BaseHeal = { 20, 40, 60, 80, 100, 120, 140 }, HealAPRatio = 0.35, HealADRatio = 0.4, CDReductionOnHit = 1, RectangleWidthEnemy = 100, RectangleWidthAlly = 280, RectangleLeadDistance = 80, RectangleRange = 1300, MaxTargetingRange = 1100, BaseSlow = 0.15, SlowDuration = { 0.75, 1, 1.25, 1.5, 1.75, 2, 2.25 }, SlowAPRatio = 0.0007, BADDamageRatio = 0.6 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("BADDamageRatio") * T.bonusAd() end,
            TotalHeal = function(T, v, c) return v("BaseHeal") + v("HealAPRatio") * T.ap() + v("HealADRatio") * T.bonusAd() end,
            TotalSlow = function(T, v, c) return v("BaseSlow") + v("SlowAPRatio") * T.ap() + 0.0015 * T.bonusAd() end,
        },
        pct = { TotalSlow = true },
        fire = function(T, ctx)
            T.play("sfx_Senna_SennaQ_OnCast", 0.9)
            T.vfx("Senna_Q_Cast", { model = true })
            SN.q(T, ctx.player, ctx)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    W = {
        name = "Last Embrace", spell = "SennaW",
        kind = "custom",
        cd = 11, cost = { 50, 55, 60, 65, 70, 70 }, cast = 0.25, anim = "senna_spell2", range = SN.W_RANGE, width = SN.W_W, radius = 280,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Senna_SennaW_cast3D",
        dv = { BaseDamage = { 30, 70, 110, 150, 190, 230, 270 }, RootDuration = { 1, 1.25, 1.5, 1.75, 2, 2.25, 2.5 }, DelayTime = { 0, 1, 1, 1, 1, 1, 1 } },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 0.9 * T.bonusAd() end,
        },
        fire = function(T, ctx)
            local player, sp, p = ctx.player, ctx.sp, SN.p(T)
            T.play("sfx_Senna_SennaW_OnCast", 0.9)
            T.play("sfx_Senna_SennaW_OnMissileLaunch", 0.8)
            T.vfx("Senna_W_Cas", { model = true })
            T.launch(ctx, { dir = ctx.dir, range = SN.W_RANGE, speed = SN.W_SPEED, width = SN.W_W, height = 60, vfx = "Senna_W_Mis",
                onArrive = function(T, c, e)
                    if e.isGrid or not T.validTarget(e) then return end
                    T.damage(player, e, T.calc(sp, "Damage", c.rank), "physical", true)
                    T.vfx("Senna_W_hit", { follow = e, height = T.midHeight(e) })
                    T.vfx("Senna_W_AoE_Enemy", { follow = e, track = T.val(sp.dv.DelayTime, c.rank) })
                    T.play("sfx_Senna_SennaW_OnHit", 0.8)
                    T.play("sfx_Senna_SennaW_OnBuffActivate", 0.6)
                    SN.champHit(T, player, e)
                    p.w[#p.w + 1] = { e = e, pos = e.Position, left = T.frames(T.val(sp.dv.DelayTime, c.rank)), rank = c.rank }
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Curse of the Black Mist: a SmokeArmTime-to-1 s cloud, then a Wraith (TotalMS) for BuffDuration s. Wraiths are
    -- Unselectable in League; Isaac's enemies don't pick targets, so here it is the speed
    E = {
        name = "Curse of the Black Mist", spell = "SennaE",
        kind = "self",
        cd = { 26, 26, 24.5, 23, 21.5, 20, 20 }, cost = 70, cast = 0, anim = "senna_spell3_inidle",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Senna_SennaE_cast3D",
        dv = { BuffDuration = { 5.5, 6, 6.5, 7, 7.5, 8, 8.5 }, MovementSpeedPercent = 0.2, DefenseRadius = 400, DurationBeforeRestealth = 1.5, MinAllyduration = 2, AllyMSMult = 1, SmokeLinger = 3.5, SmokeArmTime = 0.25, SmokeRadius = 150, MSAPRatio = 0.0005 },
        calc = {
            TotalMS = function(T, v, c) return v("MovementSpeedPercent") + v("MSAPRatio") * T.ap() end,
        },
        pct = { TotalMS = true },
        fire = function(T, ctx)
            local sp, p = ctx.sp, SN.p(T)
            local secs = T.val(sp.dv.BuffDuration, ctx.rank)
            T.play("sfx_Senna_SennaE_OnCast", 0.9)
            T.play("sfx_Senna_SennaE_cast_self", 0.7)
            T.vfx("Senna_E_cas", { model = true })
            T.vfx("Senna_E_mistArea", { model = true, track = 1 })
            T.vfx("Senna_E_mistArea_wave", { model = true })
            p.e = { left = T.frames(1 + secs), wraith = T.frames(secs), secs = secs, rank = ctx.rank }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    R = {
        name = "Dawning Shadow", spell = "SennaR",
        kind = "custom",
        cd = { 140, 140, 120, 100, 100, 100, 100 }, cost = 100, cast = 1, anim = "senna_spell4", range = SN.R_LEN, width = SN.R_W,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Senna_SennaR_cast3D", voChance = 1,
        dv = { Damage = { 100, 250, 400, 550, 700, 850, 1000 }, Shield = { 80, 120, 160, 200, 240, 280, 320 }, ShieldDuration = 3, PostCastAnimLock = 0.5, DamageAPRatio = 0.7, ShieldAPRatio = 0.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + v("DamageAPRatio") * T.ap() + 1.15 * T.bonusAd() end,
            TotalShield = function(T, v, c) return v("Shield") + v("ShieldAPRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            T.play("sfx_Senna_SennaR_OnCast", 0.9)
            T.vfx("Senna_R_Cast", { model = true })
            T.vfx("Senna_R_Cast_muzzle", { model = true })
            SN.rBeam(T, ctx.player, { dir = ctx.dir, rank = ctx.rank })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "stacks" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { stacks = 0, marks = {}, souls = {}, grab = 0, w = {} } end,
        adBonus = function(T) return SN.stacks(T) * D.passive.dv.ADPerStack end,
        range = function(T, player, r) local n = SN.tiers(T); if n > 0 then return r + n * D.passive.dv.BonusRange end end,
        critBonus = function(T) return SN.tiers(T) * D.passive.dv.BonusCritChance / 100 end,
        attackAnim = function(T, n, player, t)
            local i = n % 3 + 1
            return ({ "senna_attack01", "senna_attack02", "senna_attack03" })[i], ({ "sfx_Senna_SennaBasicAttack", "sfx_Senna_SennaBasicAttack2", "sfx_Senna_SennaBasicAttack3" })[i]
        end,
        launchAuto = function(T, player, sw)
            local t = sw.target
            if not T.validTarget(t) then return end
            T.vfx("Senna_BA_muzzleFlash", { model = true })
            T.playKnown(sw.snd .. "_OnHit", 0.9)
            T.autoLands(player, t, false, sw)
        end,
        -- her attacks: BonusOnHitDamage, a brief MSSteal, 1 s off Piercing Darkness
        onAutoHit = function(T, player, t)
            local pv = D.passive
            local st = T.state().s.Q
            if st.cd > 0 then st.cd = math.max(0, st.cd - T.frames(D.Q.dv.CDReductionOnHit)) end
            if t.isGrid or not T.validTarget(t) then return end
            T.damage(player, t, T.calc(pv, "BonusOnHitDamage", 1), "physical", false)
            T.buff("MistSteal", { ms = T.calc(pv, "MSSteal", 1), seconds = pv.dv.MSStealDuration })
            SN.champHit(T, player, t)
        end,
        onKill = function(T, player, npc) SN.dropSoul(T, npc.Position) end,
        tick = function(T, player)
            local p = SN.p(T)
            SN.soulTick(T, player)
            for h, m in pairs(p.marks) do m.left = m.left - 1; if m.left <= 0 then p.marks[h] = nil end end
            for i = #p.w, 1, -1 do if SN.wTick(T, player, p.w[i]) then table.remove(p.w, i) end end
            local e = p.e
            if e then
                e.left = e.left - 1
                if e.left == e.wraith then   -- the mist becomes a Wraith
                    T.buff("Wraith", { ms = T.calc(D.E, "TotalMS", e.rank), seconds = e.secs })
                    e.fx = T.vfx("Senna_E_Senna_smokeTrail", { model = true, track = e.secs })
                    T.play("sfx_Senna_SennaEWraithForm_OnBuffActivate", 0.7)
                end
                if e.left <= 0 then
                    p.e = nil
                    T.vfx("Senna_E_mistArea_outro", { model = true })
                    T.play("sfx_Senna_SennaEWraithForm_OnBuffDeactivate", 0.6)
                end
            end
        end,
    },
}) D = kit.def
