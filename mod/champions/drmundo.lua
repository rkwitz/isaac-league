-- Dr. Mundo. Numbers from ../reference/league/drmundo (scripts/champ_info.py drmundo), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local DM = {}
-- his abilities cost health: he can't spend what he hasn't got
function DM.canPay(cost) return T.H.hp > cost end
function DM.pay(cost) T.H.hp = math.max(1, T.H.hp - cost) end
-- Heart Zapper's end: magic damage within 325 and back comes half the stored gray health, all of it if anything
-- was hit (Isaac's monsters are League monsters, which count as large)
function DM.detonate(player)
    local p = T.state().p
    local w = p.w
    if not w then return end
    p.w = nil
    T.state().s.W.recast = nil
    T.startCd("W")
    T.vfxStop(w.fx); T.vfxStop(w.fx2)
    local sp, r = D.W, w.ctx.rank
    w.ctx.hits = {}
    local hit = false
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.SecondCastRange))) do
        if not e.isGrid then
            hit = true
            T.hit(w.ctx, e, 1, { dmg = sp.dmg, vfx = { hit = "DrMundo_W_2_Tar" }, snd = { hit = "sfx_DrMundo_DrMundoW_hit" } })
        end
    end
    T.vfx("DrMundo_W_2", { model = true })
    T.play("sfx_DrMundo_DrMundoW_buffdeactivate", 0.8)
    local back = w.gray * (hit and sp.dv.GrayHealthBigMod or sp.dv.GrayHealthSmallMod)
    if back > 0 then
        T.heal(player, back)
        T.play("sfx_DrMundo_DrMundoW_heal_buffactivate", 0.8)
        T.vfx("DrMundo_P_Heal", { model = true })
    end
end
-- Blunt Force Trauma's bonus: AdditionalDamage, raised by up to 40% as his missing health reaches 70%
function DM.eBonus(player)
    local sp, r = D.E, T.rank("E")
    local missing = 1 - math.min(1, T.H.hp / T.maxHp(player))
    local amp = (sp.dv.MaxDamageAmp - 1) * math.min(1, missing / sp.dv.MaxMissingHealthThreshold)
    return T.calc(sp, "AdditionalDamage", r) * (1 + amp)
end

local kit = T.define("drmundo", {
    name = "DrMundo", event = "DrMundo",
    base = { hp = 640, hpLvl = 103, regen = 7, regenLvl = 0.5, ad = 61, adLvl = 2.5, armor = 32, armorLvl = 4.5, mr = 29, mrLvl = 2.3, ms = 345, range = 125, as = 0.67, asLvl = 0.033, windupOffset = -0.1397 },
    anims = {
        idle = "drmundo_idle01", run = "drmundo_run_homeguard", death = "drmundo_death", runSpeed = 292.8,   -- the run clip's own speed (feet) x skin scale
        spawn = "drmundo_respawn",   -- played in the recall arrival beam
        len = {
            drmundo_attack1 = 1.7, ["drmundo_attack1_-90"] = 0.57, drmundo_attack1_0 = 0.57, drmundo_attack1_90 = 0.57,
            drmundo_attack1_toidle = 1.8, drmundo_attack2 = 0.87, ["drmundo_attack2_-90"] = 0.57, drmundo_attack2_0 = 0.57,
            drmundo_attack2_90 = 0.57, drmundo_attack2_toidle = 1.8, drmundo_attack_tower = 2.6, drmundo_buffbone_snap = 0.07,
            drmundo_buffbone_ult_snap = 10.03, drmundo_channel = 1.03, drmundo_channel_wndup = 1.37, drmundo_crit = 0.87,
            drmundo_crit_toidle = 1.8, drmundo_dance_in = 0.7, drmundo_dance_loop = 1.87, drmundo_death = 4.33,
            drmundo_idle01 = 1.97, drmundo_idle02 = 3.43, drmundo_idle_in = 9.73, drmundo_idle_in_passive = 9.73,
            drmundo_joke = 8.17, drmundo_knockup = 1.03, drmundo_laugh = 3, drmundo_recall = 8.7,
            drmundo_recall_winddown = 4.2, drmundo_respawn = 3.53, drmundo_run = 1.1, ["drmundo_run_-90"] = 0.4,
            drmundo_run_90 = 0.5, drmundo_run_homeguard = 1.43, drmundo_run_passive = 2.17, ["drmundo_runpassive_-90"] = 0.4,
            drmundo_runpassive_90 = 0.5, drmundo_runpassivetrans = 1.1, drmundo_spell2 = 0.67, drmundo_spell2activate = 1.1,
            drmundo_spell2activateidle = 1.1, drmundo_spell2idle = 0.83, drmundo_spell2run = 3.53, drmundo_spell3 = 0.4,
            drmundo_spell3_toidle = 1.1, drmundo_spell3_torun = 1.1, drmundo_spell4 = 1.1, drmundo_spell4_idle = 1.1,
            drmundo_spell4_out = 1.1, drmundo_spell4_out_idle = 1.1, drmundo_stun = 1.37, spell1 = 0.37,
            ["spell1_-180"] = 1.43, ["spell1_-90"] = 1.43, spell1_0 = 1.43, spell1_180 = 1.43,
            spell1_90 = 1.43, spell1_idle = 1.43, taunt = 7.03,
        },
        impact = { drmundo_spell3 = 4, drmundo_attack1 = 9.695, drmundo_attack2 = 7.83, drmundo_crit = 7.965 },   -- castFrame
    },
    attack = {
        anims = { "drmundo_attack1", "drmundo_attack2", "drmundo_attack2" }, crit = "drmundo_crit",
        snd = { "sfx_DrMundo_DrMundoBasicAttack", "sfx_DrMundo_DrMundoBasicAttack2", "sfx_DrMundo_DrMundoBasicAttack3" },
        hit = "DrMundo_BA_tar_01", critHit = "DrMundo_BA_tar_crit_01",
    },
    greet = "vo_DrMundo_FirstEncounter3DGeneral",
    killVo = "vo_DrMundo_Kill3DGeneral",
    -- Goes Where He Pleases: MaxHealthRegen of his max health every 5 s. Its other half (shrugging off the first
    -- immobilize and dropping a cannister) has nothing to answer: Isaac's monsters never root or stun him.
    passive = {
        name = "Goes Where He Pleases",
        dv = { CannisterGroundDuration = 7, CannisterPickupRadius = 115, CannisterDistanceAway = 525, CannisterMaxAngle = 70, VFXLineIndicatorRange = 1000, PassiveCooldownRefund = 15, CurrentHealthLoss = 0.04, MaxHealthGain = 0.04 },
        calc = {
            PassiveCooldown = function(T, v, c) return T.breakpoints(60, 0, { { 3, 0, -9 }, { 6, 0, -9 }, { 9, 0, -9 }, { 12, 0, -9 }, { 15, 0, -9 }, { 21, 0, -9 } }) end,
            MaxHealthRegen = function(T, v, c) return T.breakpoints(0.004, 0.0005, { { 7, 0.001, 0 }, { 13, 0.0015, 0 }, { 16, 0.002, 0 } }) end,
        },
        pct = { MaxHealthRegen = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Infected Bonesaw (HealthCost health): the first enemy in the line takes CurrentHealthDamage of its current health
    -- (at least MinimumDamage; at most MaximumMonsterDamage on non-champions) and a 40% slow for 2 s; a hit gives
    -- the whole cost back (everything in Isaac counts as a champion or monster)
    Q = {
        name = "Infected Bonesaw", spell = "DrMundoQ",
        kind = "line",
        cd = 4, cast = 0.25, anim = "spell1", range = 1050, width = 60, speed = 2000,
        vfx = { mis = "DrMundo_Q_mis_01" },
        dv = { SlowDuration = 2, SlowAmount = 0.4, CurrentHealthDamage = { 0.175, 0.2, 0.225, 0.25, 0.275, 0.3, 0.325 }, MinimumDamage = { 30, 80, 130, 180, 230, 280, 330 }, MaximumMonsterDamage = { 175, 250, 325, 400, 475, 550, 625 }, HealthCost = { 40, 50, 60, 70, 80, 90, 100 }, HealthRefundOnHitChampionMonsterPercent = 1, HealthRefundOnHitMinionPercent = 0.5 },
        calc = {
            HealthRestoreOnHitChampionMonster = function(T, v, c) return (v("HealthRefundOnHitChampionMonsterPercent")) * (v("HealthCost")) end,
            HealthRestoreOnHitMinion = function(T, v, c) return (v("HealthRefundOnHitMinionPercent")) * (v("HealthCost")) end,
        },
        canCast = function(T, ctx) return DM.canPay(T.calc(ctx.sp, "HealthCost", ctx.rank)) end,
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            DM.pay(T.calc(sp, "HealthCost", r))
            T.vo("vo_DrMundo_DrMundoQ_cast3D")
            local m = T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, vfx = "DrMundo_Q_mis_01", height = 60, onArrive = function(T, c, e)
                if e.isGrid then return end
                local cur = T.leagueHp(e)
                local dmg = math.max(T.calc(sp, "MinimumDamage", r), T.calc(sp, "CurrentHealthDamage", r) * cur)
                if not T.isChampion(e) then dmg = math.min(dmg, T.calc(sp, "MaximumMonsterDamage", r)) end
                T.damage(player, e, dmg, "magic")
                T.slow(e, sp.dv.SlowAmount, sp.dv.SlowDuration)
                T.vfx((e:IsDead() or e.HitPoints <= 0) and "DrMundo_Q_Tar_Cleaver_Killed" or "DrMundo_Q_tar_01", { follow = e, height = T.midHeight(e) })
                T.play("sfx_DrMundo_DrMundoQ_OnHit", 0.9)
                T.heal(player, T.calc(sp, "HealthRestoreOnHitChampionMonster", r))
            end })
            m.onEnd = function(T, c, pos) T.play("sfx_DrMundo_DrMundoQ_hit_ground", 0.7) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Heart Zapper (8% current health): for up to 3 s, DamagePerTick magic every 0.25 s within 325, storing
    -- GrayHealthStorageInitial of the damage he takes in the first 0.75 s and 25% after; recast (after 0.5 s) or
    -- the 3 s running out detonates it (DM.detonate). The cooldown starts then.
    W = {
        name = "Heart Zapper", spell = "DrMundoW",
        kind = "self", cdAfter = true,
        cd = { 17, 17, 16.5, 16, 15.5, 15, 15 }, anim = "drmundo_spell2", range = 325,
        dv = { Duration = 3, CurrentHealthCost = 0.08, GrayHealthStorage = 0.25, GrayHealthInitialDuration = 0.75, GrayHealthBigMod = 1, GrayHealthSmallMod = 0.5, SecondCastRange = 325, SecondCastLockout = 0.5, DamagePerTick = { 1.25, 5, 8.75, 12.5, 16.25, 20, 23.75 }, RecastBaseDamage = { 5, 20, 35, 50, 65, 80, 95 }, TickRate = 0.25 },
        calc = {
            TotalDamage = function(T, v, c) return v("RecastBaseDamage") + 0.07 * T.bonusHp() end,
            GrayHealthStorageInitial = function(T, v, c) return T.byLevel(0.8, 0.95) end,
        },
        pct = { GrayHealthStorageInitial = true },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            DM.pay(T.H.hp * sp.dv.CurrentHealthCost)
            T.vo("vo_DrMundo_DrMundoW_cast3D")
            T.play("sfx_DrMundo_DrMundoW_OnBuffActivate", 0.8)
            T.vfx("DrMundo_W_Cas_Head_Shock", { model = true })
            p.w = { ctx = ctx, t = 0, gray = 0, first = true,
                    fx = T.vfx("DrMundo_W_cas_01", { model = true, track = sp.dv.Duration }),
                    fx2 = T.vfx("DrMundo_W_Sparks_Child", { model = true, track = sp.dv.Duration }) }
            T.state().s.W.recast = { left = T.frames(sp.dv.Duration) + 5 }
        end,
        recast = function(T, rc, player)
            local w = T.state().p.w
            if not w or w.t < T.frames(D.W.dv.SecondCastLockout) then return false end
            DM.detonate(player)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Blunt Force Trauma. Passive: HealthToADRatio% of max health as AD. Active (FlatHealthCost health): an attack
    -- reset; his next attack within 4 s (+50 range) adds DM.eBonus physical, and against anything but champions
    -- the whole hit is x1.4. If it kills, the body is swatted 800 along the swing, hitting what it passes for his AD
    -- plus AdditionalDamage (its speed isn't in the data: 1250 here)
    E = {
        name = "Blunt Force Trauma", spell = "DrMundoE",
        kind = "self",
        cd = { 9, 9, 8.25, 7.5, 6.75, 6, 6 },
        dv = { AttackOverrideDuration = 4, FlatHealthCost = { -5, 10, 25, 40, 55, 70, 85 }, BaseDamage = { -5, 5, 15, 25, 35, 45, 55 }, BonusHealthRatio = 0.05, MaxMissingHealthThreshold = 0.7, MaxDamageAmp = 1.4, MinionMod = 1.4, MissileDistance = 800, MonsterMod = 1.4, HealthToADRatio = { 1.7, 2, 2.3, 2.6, 2.9, 3.2, 3.5 }, BonusRange = 50, SwatSpeed = 1250 },
        calc = {
            AdditionalDamage = function(T, v, c) return v("BaseDamage") + v("BonusHealthRatio") * T.bonusHp() end,
            MaxDamageAmpTooltip = function(T, v, c) return v("MaxDamageAmp") + -1 end,
            PassiveBonusAD = function(T, v, c) return (v("HealthToADRatio") * T.maxHp()) * (0.01) end,
        },
        pct = { MaxDamageAmpTooltip = true },
        canCast = function(T, ctx) return DM.canPay(T.calc(ctx.sp, "FlatHealthCost", ctx.rank)) end,
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            DM.pay(T.calc(sp, "FlatHealthCost", ctx.rank))
            T.vo("vo_DrMundo_DrMundoE_cast3D")
            T.play("sfx_DrMundo_DrMundoE_OnBuffActivate", 0.8)
            T.vfx("DrMundo_E_cas_01", { model = true })
            T.vfxStop(p.eFx)
            p.eLeft = T.frames(sp.dv.AttackOverrideDuration)
            p.eFx = T.vfx("DrMundo_E_weapon_01", { model = true, track = sp.dv.AttackOverrideDuration })
            T.S.attackCooldown = 0
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Maximum Dosage: for 10 s, MissingHealthHeal of his missing health as max health, SpeedBoostAmount move speed,
    -- and MaxHealthHoT of his max health healed over the 10 s (every 0.5 s); at rank 3, +5% to both health parts
    -- for each champion within 1200 as he casts
    R = {
        name = "Maximum Dosage", spell = "DrMundoR",
        kind = "self",
        cd = 120, cast = 0.25, anim = "drmundo_spell4",
        dv = { Duration = 10, SpeedBoostAmount = { 0.05, 0.15, 0.25, 0.35, 0.45, 0.55, 0.65 }, MissingHealthHeal = { 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.4 }, MaxHealthHoT = { 0, 0.2, 0.4, 0.6, 0.8, 1, 1.2 }, TakedownDurationExtension = 2, BonusPerNearbyChampion = 0.05, NearbyRange = 1200, HotEvery = 0.5 },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, player, p = ctx.sp, ctx.rank, ctx.player, T.state().p
            local bonus = 0
            if r >= 3 then
                for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.NearbyRange))) do
                    if not e.isGrid and T.isChampion(e) then bonus = bonus + sp.dv.BonusPerNearbyChampion end
                end
            end
            T.vo("vo_DrMundo_DrMundoR_cast3D")
            T.play("sfx_DrMundo_DrMundoR_OnBuffActivate", 0.8)
            T.vfx("DrMundo_R_cas_01", { model = true }); T.vfx("DrMundo_R_cas_02", { model = true })
            local hp = (T.calc(sp, "MissingHealthHeal", r) + bonus) * math.max(0, T.maxHp(player) - T.H.hp)
            local fx = { T.vfx("DrMundo_R_EyeGlow_L", { model = true, track = sp.dv.Duration }),
                         T.vfx("DrMundo_R_EyeGlow_R", { model = true, track = sp.dv.Duration }),
                         T.vfx("DrMundo_R_Haste", { model = true, track = sp.dv.Duration }) }
            T.endBuff("R")
            T.buff("R", { hp = hp, ms = T.calc(sp, "SpeedBoostAmount", r), seconds = sp.dv.Duration, onEnd = function()
                for _, f in ipairs(fx) do T.vfxStop(f) end
                T.play("sfx_DrMundo_DrMundoR_OnBuffDeactivate", 0.7)
                T.state().p.hot = nil
            end })
            T.heal(player, hp)   -- the new health comes full
            local ticks = sp.dv.Duration / sp.dv.HotEvery
            p.hot = { per = (T.calc(sp, "MaxHealthHoT", r) + bonus) / ticks, t = 0 }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { eLeft = 0, lastMax = 0 } end,
        adBonus = function(T, player)
            local r = T.rank("E")
            return r > 0 and T.calc(D.E, "PassiveBonusAD", r) or 0
        end,
        range = function(T, player, r) return T.state().p.eLeft > 0 and r + D.E.dv.BonusRange or r end,
        attackAnim = function(T, n, player, t)
            if T.state().p.eLeft > 0 then return "drmundo_spell3", "sfx_DrMundo_DrMundoEAttack" end
        end,
        onAutoHit = function(T, player, t, dealt)
            local p = T.state().p
            if p.eLeft <= 0 or t.isGrid then return end
            p.eLeft = 0
            T.vfxStop(p.eFx); p.eFx = nil
            local sp, r = D.E, T.rank("E")
            local champ = T.isChampion(t)
            local extra = DM.eBonus(player)
            if not champ then extra = extra * sp.dv.MonsterMod + dealt * (sp.dv.MonsterMod - 1) end
            T.damage(player, t, extra, "physical")
            T.vfx("DrMundo_E_Tar", { follow = t, height = T.midHeight(t) })
            T.play("sfx_DrMundo_DrMundoE_OnBuffDeactivate", 0.7)
            if t:IsDead() or t.HitPoints <= 0 then
                local d = t.Position - player.Position
                local dir = d:Length() > 0.01 and d:Normalized() or Vector(1, 0)
                local ctx = { player = player, sp = sp, rank = r, key = "E", dir = dir, hits = { [GetPtrHash(t)] = true } }
                T.vfx("DrMundo_E_Knockback_Tar", { pos = t.Position, height = T.midHeight(t) })
                T.play("sfx_DrMundo_DrMundoEMissile_missilelaunch", 0.8)
                local m = T.launch(ctx, { from = t.Position, dir = dir, range = sp.dv.MissileDistance, speed = sp.dv.SwatSpeed, width = 40, pierce = true,
                    vfx = "DrMundo_E_Knockback_Wave", height = 40,
                    spec = { dmg = function(T, rank) return T.totalAd() + T.calc(sp, "AdditionalDamage", rank) end, dmgType = "physical",
                        vfx = { hit = "DrMundo_E_Knockback_Tar" }, snd = { hit = "sfx_DrMundo_DrMundoEMissile_hit" } } })
                m.onEnd = function() T.play("sfx_DrMundo_DrMundoEMissile_end", 0.7) end
            end
        end,
        onDamage = function(T, player, dmg)
            local w = T.state().p.w
            if not w then return end
            local share = w.t < T.frames(D.W.dv.GrayHealthInitialDuration) and T.calc(D.W, "GrayHealthStorageInitial", w.ctx.rank) or D.W.dv.GrayHealthStorage
            w.gray = w.gray + dmg * share
        end,
        locomotion = function(T, moving)
            local p, an = T.state().p, D.anims
            if p.w then return moving and "drmundo_spell2run" or "drmundo_spell2idle", an.runSpeed end
            if T.hasBuff("R") then return moving and "drmundo_spell4" or "drmundo_spell4_idle", an.runSpeed end
        end,
        tick = function(T, player)
            local p = T.state().p
            T.heal(player, T.maxHp(player) * T.calc(D.passive, "MaxHealthRegen", 1) / 5 / T.FPS)
            if p.eLeft > 0 then
                p.eLeft = p.eLeft - 1
                if p.eLeft <= 0 then T.vfxStop(p.eFx); p.eFx = nil end
            end
            local w = p.w
            if w then
                w.t = w.t + 1
                if w.t % T.frames(D.W.dv.TickRate) == 0 then
                    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.W.range))) do
                        if not e.isGrid then
                            T.damage(player, e, T.calc(D.W, "DamagePerTick", w.ctx.rank), "magic")
                            if w.first then T.vfx("DrMundo_W_Tar", { follow = e, height = T.midHeight(e) }) end
                        end
                    end
                    w.first = false
                end
                if w.t >= T.frames(D.W.dv.Duration) then DM.detonate(player) end
            end
            if p.hot then
                p.hot.t = p.hot.t + 1
                if p.hot.t >= T.frames(D.R.dv.HotEvery) then
                    p.hot.t = 0
                    T.heal(player, T.maxHp(player) * p.hot.per)
                end
            end
            -- his max health feeds Blunt Force Trauma's AD
            local mx = T.maxHp(player)
            if math.abs(mx - p.lastMax) >= 1 then p.lastMax = mx; T.recache() end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.eFx = nil
            if p.w then p.w.fx, p.w.fx2 = nil, nil end
        end,
    },
}) D = kit.def
