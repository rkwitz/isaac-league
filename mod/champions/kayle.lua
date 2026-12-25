-- Kayle. Numbers from ../reference/league/kayle (scripts/champ_info.py kayle), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D
local kit = T.define("kayle", {
    base = { hp = 670, hpLvl = 92, regen = 0, regenLvl = 0.5, ad = 50, adLvl = 2.5, armor = 26, armorLvl = 4.2, mr = 22, mrLvl = 1.3, ms = 335, range = 175, as = 0.625, asLvl = 0.015, windupOffset = 0 },
    mana = { 330, 50, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "kayle_idle1", run = "kayle_run1", death = "kayle_death", runSpeed = 335,   -- feet not found: base MS (locomotion hook picks Exalted clips)
        spawn = "kayle_recall_winddown",   -- played in the recall arrival beam
        len = {
            kayle_attack1 = 2.2, kayle_attack1fast = 2.2, kayle_attack2 = 2.2, kayle_attack2fast = 2.2,
            kayle_attack3 = 2.2, kayle_attack3fast = 2.2, kayle_attack4 = 2.2, kayle_attack4fast = 2.2,
            kayle_attackpassive = 2.2, kayle_attackpassivefast = 2.2, kayle_attackranged1 = 2.2, kayle_attackranged2 = 2.2,
            kayle_attackrangedfast1 = 2.2, kayle_attackrangedfast2 = 2.2, kayle_channel = 1.93, kayle_channel_wndup = 3.03,
            kayle_dance_in = 0.77, kayle_dance_loop = 3.93, kayle_death = 4.2, kayle_evolve1 = 2.1,
            kayle_evolve1_toidle = 1.2, kayle_evolve1_torun = 1.2, kayle_evolve2 = 1.87, kayle_evolve2_toidle = 1.13,
            kayle_evolve2_torun = 1.13, kayle_evolve3 = 2.03, kayle_evolve3_toidle = 1.03, kayle_evolve3_torun = 1.03,
            kayle_evolve4 = 2.07, kayle_homeguard = 3.03, kayle_homeguard_in = 0.57, kayle_homeguard_torun = 0.7,
            kayle_idle1 = 2, kayle_idle2 = 2.6, kayle_idle_to_passive = 1.03, kayle_idlein = 1.5,
            kayle_idleinpassive = 1.5, kayle_idlepassive = 2, kayle_idlepassivetransition = 1.03, kayle_joke = 3.27,
            kayle_joke_asleep = 2.73, kayle_joke_cycle = 2.67, kayle_joke_fallingasleep = 2, kayle_joke_kindaasleep = 3.33,
            kayle_laugh = 3.23, kayle_laugh_in = 0.33, kayle_laugh_out = 2.17, kayle_recall = 9.37,
            kayle_recall_winddown = 2.9, kayle_run1 = 4.3, kayle_run2 = 4.3, kayle_run_to_homeguard = 0.47,
            kayle_runin = 1.03, kayle_runinpassive = 1.03, kayle_runpassive = 4.3, kayle_runpassivetransition = 1.53,
            kayle_spell1 = 3.7, ["kayle_spell1_-90"] = 3.7, kayle_spell1_90 = 3.7, kayle_spell1trans_idle = 0.7,
            kayle_spell2 = 1.03, ["kayle_spell2_-180"] = 1.03, ["kayle_spell2_-90"] = 1.03, kayle_spell2_180 = 1.03,
            kayle_spell2_90 = 1.03, kayle_spell2_transidle = 1.03, kayle_spell3 = 2.2, kayle_spell3_l = 2.2,
            kayle_spell3enraged = 2.2, kayle_spell3melee = 2.2, kayle_spell3runtransition = 1.27, kayle_spell3runtransitionleft = 0.77,
            kayle_spell4 = 0.77, kayle_spell4trans = 1.97, kayle_spell4trans_toidleenraged = 2.13, kayle_spell4transenraged = 1.97,
            kayle_spell_toidle = 2.13, kayle_taunt = 4.73, kayle_taunt_out = 1.27, kayle_turn_0 = 0.7,
            kayle_turn_left = 0.7, kayle_turn_left180 = 0.7, kayle_turn_right = 0.7, kayle_turn_right180 = 0.7,
        },
        impact = { kayle_attack1 = 9.5, kayle_attack2 = 9.5, kayle_attackranged1 = 8, kayle_attackranged2 = 8, kayle_spell3 = 11 },   -- castFrame (BasicAttack3/4 are AttackRanged2/1, KayleEAttack is Spell3)
    },
    attack = {
        -- melee BasicAttack/BasicAttack2 until level 6, then the ranged BasicAttack4/3 (attackAnim hook)
        anims = { "kayle_attack1", "kayle_attack2" }, crit = "kayle_attack1",
        snd = { "sfx_Kayle_KayleBasicAttack", "sfx_Kayle_KayleBasicAttack2" },
        missile = { vfx = "Kayle_BA_Ranged", speed = 2250, height = 90 },   -- flies only while hooks.ranged
        hit = "Kayle_BA_Tar_2",
    },
    greet = "vo_Kayle_FirstEncounter3DGeneral",
    killVo = "vo_Kayle_Kill3DGeneral",
    -- Divine Ascent, by level: Zealous (1) attacks stack 6% AS for 5 s up to 5, and at 5 she's Exalted (+10% MS);
    -- Arisen (6) her attacks turn ranged at 525; Aflame (11) Exalted attacks send a fire wave (850 long, 200 wide,
    -- 2800 speed, through everything, from 75 behind her); Transcendent (16) always Exalted, range 625
    passive = {
        name = "Divine Ascent",
        dv = { LevelForPassiveRank0 = 1, LevelForPassiveRank1 = 6, LevelForPassiveRank2 = 11, LevelForPassiveRank3 = 16, UpgradedAttackRange = 525, FinalAttackRange = 625, MSTowardsEnemy = 0.1, MSTowardsEnemyRadius = 2000, EnrageMaxStacks = 5, EnrageDuration = 5, EnrageASPerStack = 6, PassiveWaveAPRatio = 0.25, PassiveWaveBonusADRatio = 0.1 },
        calc = {
            EnrageTotalASPerStack = function(T, v, c) return v("EnrageASPerStack") end,
            PassiveWaveDamage = function(T, v, c) return T.breakpoints(20, 0, { { 12, 3, 0 } }) + v("PassiveWaveAPRatio") * T.ap() + v("PassiveWaveBonusADRatio") * T.bonusAd() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Radiant Blast: a sword (1600 speed, 75 wide) that stops on the first enemy and bursts in a cross centred 100
    -- ahead of it: a 100 circle, 400 forward and 100 back (90 wide), 150 to each side (125 wide). Armor/MR shred skipped.
    Q = {
        name = "Radiant Blast", spell = "KayleQ",
        kind = "line",
        cd = { 12, 12, 11, 10, 9, 8, 7 }, cost = { 60, 70, 80, 90, 100, 100 }, cast = 0.25, anim = "kayle_spell1", range = 900, width = 75, speed = 1600,
        vfx = { cast = "Kayle_Q_Cas" },
        dv = { ManaRefundPercent = 0.5, CastDelay = 0.25, Damage = { 30, 60, 90, 120, 150, 180, 210 }, SlowPercent = { 20, 25, 30, 35, 40, 45, 50 }, SlowDuration = 2, ShredPercent = 15, ShredDuration = 4, ExplosionLeftRightDist = 150, ExplosionLeftRightWidth = 125, ExplosionForwardDist = 400, ExplosionBackwardDist = 100, ExplosionForwardBackWidth = 90, ExplosionCenterAoERadius = 100, ExplosionForwardOffset = 100 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + 0.5 * T.ap() + 0.6 * T.bonusAd() end,
        },
        snd = { cast = "sfx_Kayle_KayleQ_OnCast", mis = "sfx_Kayle_KayleQMis_OnMissileCast", hit = "sfx_Kayle_KayleQMis_OnHit" },
        vo = "vo_Kayle_KayleQ_cast3D",
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            ctx.hits = {}
            local function blast(e)
                if T.hit(ctx, e, 1, { dmg = { calc = "TotalDamage", type = "magic" } }) > 0 or not e.isGrid then
                    if not e.isGrid then
                        T.slow(e, T.calc(sp, "SlowPercent", r) / 100, T.calc(sp, "SlowDuration", r))
                        T.vfx("Kayle_Q_Tar", { follow = e, height = T.midHeight(e) })
                    end
                end
            end
            T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, vfx = "Kayle_Q_Mis", height = 90,
                onArrive = function(T, c, e)
                    local d = ctx.dir
                    local side = Vector(-d.Y, d.X)
                    local o = (e.isGrid and e.Position or e.Position) + d * T.lu(T.calc(sp, "ExplosionForwardOffset", r))
                    T.vfx("Kayle_Q_hit", { pos = o, dir = d })
                    T.play("sfx_Kayle_KayleQMis_OnHit", 0.9)
                    blast(e)
                    local lw, fb = T.lu(T.calc(sp, "ExplosionLeftRightWidth", r)) / 2, T.lu(T.calc(sp, "ExplosionForwardBackWidth", r)) / 2
                    local set = T.enemiesNear(o, T.lu(T.calc(sp, "ExplosionCenterAoERadius", r)))
                    for _, part in ipairs({
                        T.inLine(o, d, T.lu(T.calc(sp, "ExplosionForwardDist", r)), fb),
                        T.inLine(o, d * -1, T.lu(T.calc(sp, "ExplosionBackwardDist", r)), fb),
                        T.inLine(o, side, T.lu(T.calc(sp, "ExplosionLeftRightDist", r)), lw),
                        T.inLine(o, side * -1, T.lu(T.calc(sp, "ExplosionLeftRightDist", r)), lw) }) do
                        for _, x in ipairs(part) do set[#set + 1] = x end
                    end
                    for _, x in ipairs(set) do if not x.isGrid then blast(x) end end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Celestial Blessing: with no ally to pick, it heals and hastes Kayle herself
    W = {
        name = "Celestial Blessing", spell = "KayleW",
        kind = "self",
        cd = 15, cost = { 70, 75, 80, 85, 90, 90 }, cast = 0.25, castMove = 0, anim = "kayle_spell2",
        dv = { Heal = { 30, 55, 80, 105, 130, 155, 180 }, Haste = { 0.2, 0.24, 0.28, 0.32, 0.36, 0.4, 0.44 }, HasteDuration = 2 },
        calc = {
            TotalHeal = function(T, v, c) return v("Heal") + 0.25 * T.ap() end,
            TotalHaste = function(T, v, c) return v("Haste") + 0.0008 * T.ap() end,
        },
        pct = { TotalHaste = true },
        snd = { cast = "sfx_Kayle_KayleWHeal_OnCast", mis = false, hit = false },
        vo = "vo_Kayle_KayleW_hit3D",
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            T.heal(ctx.player, T.calc(sp, "TotalHeal", r))
            T.buff("W", { ms = T.calc(sp, "TotalHaste", r), seconds = T.calc(sp, "HasteDuration", r) })
            T.vfx("Kayle_W_Tar", { model = true, track = T.calc(sp, "HasteDuration", r) })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Starfire Spellblade: passive magic on-hit; the active resets her attack and makes the next one (within 5 s)
    -- ranged at 525 for missing-health magic damage (400 at most on monsters); from level 11 it bursts in 350 around
    -- the target
    E = {
        name = "Starfire Spellblade", spell = "KayleE",
        kind = "self",
        cd = { 8, 8, 7.5, 7, 6.5, 6, 8 }, range = 550, radius = 210,
        vfx = { cast = "Kayle_E_Cas" },
        dv = { PassiveDamage = { 15, 15, 20, 25, 30, 35, 40 }, ActiveExecutePercent = { 7.5, 8, 8.5, 9, 9.5, 10, 10.5 }, MaxExecuteVsMonsters = 400, ExplosionRadius = 350, BuffDuration = 5, PassiveAPRatio = 0.2, PassiveBonusADRatio = 0.1 },
        calc = {
            EPassiveTotalDamage = function(T, v, c) return v("PassiveDamage") + v("PassiveAPRatio") * T.ap() + v("PassiveBonusADRatio") * T.bonusAd() end,
            ActiveTotalExecuteDamage = function(T, v, c) return (v("ActiveExecutePercent") + 0.015 * T.ap()) * (0.01) end,
        },
        pct = { ActiveTotalExecuteDamage = true },
        snd = { cast = "sfx_Kayle_KayleE_OnCast", mis = false, hit = false },
        vo = "vo_Kayle_KayleE_cast3D",
        empower = {
            seconds = 5,
            onHit = function(T, ctx, t)
                if t.isGrid then return end
                local sp, r = ctx.sp, ctx.rank
                local frac, cap = T.calc(sp, "ActiveTotalExecuteDamage", r), sp.dv.MaxExecuteVsMonsters
                T.missingHpDamage(ctx.player, t, frac, "magic", cap)
                T.play("sfx_Kayle_KayleEMagic_hit", 0.8)
                if T.level() >= D.passive.dv.LevelForPassiveRank2 then
                    T.vfx("Kayle_E_Tar_AOE", { pos = t.Position })
                    for _, e in ipairs(T.enemiesNear(t.Position, T.lu(sp.dv.ExplosionRadius))) do
                        if e ~= t and not e.isGrid then
                            T.missingHpDamage(ctx.player, e, frac, "magic", cap)
                            T.damage(ctx.player, e, T.calc(sp, "EPassiveTotalDamage", r), "magic")
                            T.vfx("Kayle_E_hit_Lvl6", { follow = e, height = T.midHeight(e) })
                        end
                    end
                else
                    T.vfx("Kayle_E_Tar", { follow = t, height = T.midHeight(t) })
                end
            end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Divine Judgment on herself: invulnerable for 2.5 s from the cast's start (she can move, not attack), then swords
    -- rain on everything within AoERadius of her
    R = {
        name = "Divine Judgment", spell = "KayleR",
        kind = "self",
        cd = { 160, 160, 120, 80, 80, 80, 80 }, cost = { 100, 50, 0, 0, 0, 0 }, cast = 0.5, castMove = 0, anim = "kayle_spell4",
        vfx = { cast = "Kayle_R_Cas" },
        dv = { Damage = { 100, 200, 300, 400, 500, 600, 700 }, InvulnDuration = 2.5, AoERadius = { 675, 675, 675, 775, 775, 775, 775 } },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + 0.7 * T.ap() + 1 * T.bonusAd() end,
        },
        snd = { cast = "sfx_Kayle_KayleR_OnCast", mis = "sfx_Kayle_KayleR_cast_blades_up", hit = "sfx_Kayle_KayleR_hit" },
        vo = "vo_Kayle_KayleR_hit3D", voChance = 1,
        fire = function(T, ctx)
            local p = T.state().p
            p.rLeft = math.max(1, (p.rInv or 0))
            p.rCtx = ctx
            T.vfx("Kayle_R_Self", { model = true, track = p.rLeft / T.FPS })
            T.vfx("Kayle_R_Swords_Self", { model = true, track = p.rLeft / T.FPS })
            T.vfx("Kayle_R_AoE_Indicator_Green", { model = true, track = p.rLeft / T.FPS })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { zeal = 0, zealLeft = 0, prank = 0 } end,
        onCast = function(T, ctx)   -- Divine Judgment's invulnerability starts with the cast
            if ctx.key == "R" then T.state().p.rInv = T.frames(D.R.dv.InvulnDuration) end
        end,
        -- passive rank from her level
        ranged = function(T)
            return T.level() >= D.passive.dv.LevelForPassiveRank1 or (T.state().empower ~= nil and T.state().empower.ctx.key == "E")
        end,
        range = function(T, player, r)
            local lv, dv = T.level(), D.passive.dv
            if lv >= dv.LevelForPassiveRank3 then return dv.FinalAttackRange end
            if lv >= dv.LevelForPassiveRank1 then return dv.UpgradedAttackRange end
            local em = T.state().empower
            if em and em.ctx.key == "E" then return dv.UpgradedAttackRange end
            return r
        end,
        noAttack = function(T) return (T.state().p.rLeft or 0) > 0 end,
        ignoreHit = function(T) return (T.state().p.rInv or 0) > 0 end,
        asBonus = function(T)
            local p = T.state().p
            return p.zeal * D.passive.dv.EnrageASPerStack / 100
        end,
        speedMult = function(T)
            return T.state().p.zeal >= D.passive.dv.EnrageMaxStacks and 1 + D.passive.dv.MSTowardsEnemy or 1
        end,
        attackAnim = function(T, n)
            local em = T.state().empower
            if em and em.ctx.key == "E" then
                return "kayle_spell3", T.level() >= D.passive.dv.LevelForPassiveRank2 and "sfx_Kayle_KayleEAttackUpgrade" or "sfx_Kayle_KayleEAttack"
            end
            if T.level() >= D.passive.dv.LevelForPassiveRank1 then
                return n == 0 and "kayle_attackranged1" or "kayle_attackranged2", n == 0 and "sfx_Kayle_KayleBasicAttack4" or "sfx_Kayle_KayleBasicAttack3"
            end
            return n == 0 and "kayle_attack1" or "kayle_attack2", n == 0 and "sfx_Kayle_KayleBasicAttack" or "sfx_Kayle_KayleBasicAttack2"
        end,
        autoMissile = function(T, sw)
            local em = T.state().empower
            if em and em.ctx.key == "E" then
                return T.level() >= D.passive.dv.LevelForPassiveRank2 and "Kayle_E_Mis_lvl6" or "Kayle_E_Mis"
            end
        end,
        autoHitVfx = function(T)
            if T.level() >= D.passive.dv.LevelForPassiveRank1 then return "Kayle_BA_Ranged_Tar" end
        end,
        locomotion = function(T, moving)
            local ex = T.state().p.zeal >= D.passive.dv.EnrageMaxStacks
            if moving then return ex and "kayle_runpassive" or "kayle_run1", 335 end
            return ex and "kayle_idlepassive" or "kayle_idle1", 335
        end,
        onAutoHit = function(T, player, t)
            local p, dv = T.state().p, D.passive.dv
            local was = p.zeal
            p.zeal = math.min(dv.EnrageMaxStacks, p.zeal + 1)
            p.zealLeft = T.frames(dv.EnrageDuration)
            if p.zeal >= dv.EnrageMaxStacks and was < dv.EnrageMaxStacks then
                T.play("sfx_Kayle_KayleEnrage_buffactivate", 0.9)
                T.recache()
                T.vfxStop(p.zFx); p.zFx = T.vfx("Kayle_P_Enrage_Buff", { model = true, track = 9999 })
            end
            -- Starfire Spellblade's passive on-hit
            local er = T.rank("E")
            if er > 0 and not t.isGrid then T.damage(player, t, T.calc(D.E, "EPassiveTotalDamage", er), "magic") end
            -- Aflame: Exalted attacks send a fire wave the way she faces
            if p.zeal >= dv.EnrageMaxStacks and T.level() >= dv.LevelForPassiveRank2 then
                local d = (t.Position - player.Position)
                d = d:Length() > 0.1 and d:Normalized() or Vector(1, 0)
                local wctx = { player = player, rank = 1, sp = D.passive, key = "P", dir = d, hits = {} }
                T.launch(wctx, { from = player.Position - d * T.lu(75), dir = d, range = 850, speed = 2800, width = 100,
                    pierce = true, vfx = "Kayle_P_Enraged_Mis_2", height = 80,
                    spec = { dmg = function(T) return T.calc(D.passive, "PassiveWaveDamage", 1) end, dmgType = "magic",
                             vfx = { hit = "{0ccf045a}" }, snd = { hit = "sfx_Kayle_KayleEnrageConeMis_hit" } } })
                T.play("sfx_Kayle_KayleEnrageConeMisUpgrade_cast", 0.8)
            end
        end,
        tick = function(T, player)
            local p, dv = T.state().p, D.passive.dv
            -- the passive's ranks as she levels: the ascension effect and line
            local lv, pr = T.level(), 0
            for i, need in ipairs({ dv.LevelForPassiveRank1, dv.LevelForPassiveRank2, dv.LevelForPassiveRank3 }) do
                if lv >= need then pr = i end
            end
            if pr > p.prank then
                if p.seen then
                    T.vfx("Kayle_Evolve_" .. pr, { model = true })
                    T.play("sfx_Kayle_KaylePassiveCeremony" .. pr .. "_cast", 0.9)
                    T.vo("vo_Kayle_Spell2DPRank" .. (pr + 1))
                end
                p.prank = pr
            end
            p.seen = true
            -- Zeal: Transcendent keeps her Exalted
            if lv >= dv.LevelForPassiveRank3 then
                if p.zeal < dv.EnrageMaxStacks then
                    p.zeal = dv.EnrageMaxStacks
                    T.recache()
                    T.vfxStop(p.zFx); p.zFx = T.vfx("Kayle_P_Enrage_Buff", { model = true, track = 9999 })
                end
            elseif p.zeal > 0 then
                p.zealLeft = p.zealLeft - 1
                if p.zealLeft <= 0 then
                    p.zeal = 0
                    T.vfxStop(p.zFx); p.zFx = nil
                    T.recache()
                end
            end
            -- Divine Judgment
            if (p.rInv or 0) > 0 then p.rInv = p.rInv - 1 end
            if p.rLeft then
                p.rLeft = p.rLeft - 1
                if p.rLeft <= 0 then
                    p.rLeft = nil
                    local c = p.rCtx
                    c.hits = {}
                    local rad = T.lu(T.calc(D.R, "AoERadius", c.rank))
                    T.vfx("Kayle_R_Explosion", { pos = player.Position })
                    T.play("sfx_Kayle_KayleR_cast_blades_down", 0.9)
                    for _, e in ipairs(T.enemiesNear(player.Position, rad)) do
                        T.hit(c, e, 1, { dmg = { calc = "TotalDamage", type = "magic" } })
                        if not e.isGrid then T.vfx("Kayle_R_Tar", { follow = e, height = T.midHeight(e) }) end
                    end
                    T.play("sfx_Kayle_KayleR_hit", 0.9)
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.zFx = nil
            if p.zeal > 0 then p.zFx = T.vfx("Kayle_P_Enrage_Buff", { model = true, track = 9999 }) end
        end,
    },
})
D = kit.def
