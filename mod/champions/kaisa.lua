-- Kai'Sa. Numbers from ../reference/league/kaisa (scripts/champ_info.py kaisa), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local KA = {}
KA.MONSTER_CAP = 400                                     -- PDamageCap: the burst's cap off champions
KA.Q_RANGE, KA.Q_FLY = 600, 0.4                          -- KaisaQ castRange; KaisaQLeftMissile mTravelTime
KA.W_SPEED, KA.W_REFUND = 1750, 0.75                     -- KaisaW missile; Effect3Amount (evolved: 75% back on a champion)
KA.R_SPEED, KA.R_NEAR = 3800, 525                        -- wiki: dash 3800; castRadius 525 around the target
KA.EVOLVE = { Q = 100, W = 100, E = 1 }                  -- Effect6Amount / Effect2Amount / Effect6Amount: AD, AP, attack speed
KA.STACK_FX = { "Kaisa_P_stack_01", "Kaisa_P_stack_02", "Kaisa_P_stack_03", "Kaisa_P_stack_Max" }

-- Second Skin: each application deals PBaseDamage + PCurrentPerStackDamage per stack already there and adds stacks
-- (4 s); the 5th consumes them all for PExecutePercentage of the target's missing health (400 at most off champions)
function KA.plasma(T, player, e, n)
    if e.isGrid or not T.validTarget(e) then return end
    local p, pv = T.state().p, D.passive
    local h = GetPtrHash(e)
    local s = p.plasma[h]
    if not s then s = { e = e, n = 0 }; p.plasma[h] = s end
    T.damage(player, e, T.calc(pv, "PBaseDamage", 1) + T.calc(pv, "PCurrentPerStackDamage", 1) * s.n, "magic")
    s.n, s.left = s.n + n, T.frames(pv.dv.PDuration)
    T.vfxStop(s.fx)
    if s.n > pv.dv.PMaxStacks then
        local carry = s.n - pv.dv.PMaxStacks - 1
        T.missingHpDamage(player, e, T.calc(pv, "PExecutePercentage", 1), "magic", KA.MONSTER_CAP)
        T.vfx("Kaisa_P_Max_hit_tar", { follow = e, height = T.midHeight(e) })
        T.play("sfx_Kaisa_KaisaPassiveAttack_hit", 0.9)
        s.n, s.fx = carry, nil
        if carry <= 0 then p.plasma[h] = nil; return end
    end
    s.fx = T.vfx(KA.STACK_FX[math.min(4, s.n)], { follow = e, height = T.midHeight(e) * 2, track = pv.dv.PDuration })
    T.play(s.n >= pv.dv.PMaxStacks and "sfx_Kaisa_KaisaPassiveStack4_buffactivate" or "sfx_Kaisa_KaisaPassiveStack_buffactivate", 0.5)
end
function KA.stacks(T, e) local s = T.state().p.plasma[GetPtrHash(e)]; return s and s.n or 0 end

-- Living Weapon: Q at 100 AD over her level-1 AD, W at 100 AP, E at 100% bonus attack speed (items and levels)
function KA.evolved(T, k)
    if k == "Q" then return T.totalAd() - D.base.ad >= KA.EVOLVE.Q end
    if k == "W" then return T.ap() >= KA.EVOLVE.W end
    if k == "E" then return T.bonusAs() + D.base.asLvl * (T.level() - 1) >= KA.EVOLVE.E end
end
function KA.checkEvolve(T)
    local p = T.state().p
    for _, k in ipairs({ "Q", "W", "E" }) do
        if not p.evo[k] and T.rank(k) > 0 and KA.evolved(T, k) then
            p.evo[k] = true
            T.playAction("kaisa_evolve01", 1, nil, true)
            T.play("sfx_Kaisa_KaisaEvolveSelf_cast", 0.9)
            T.vo("vo_Kaisa_Kaisa" .. k .. "Evolved_cast3D", 1)
        end
    end
end

-- Supercharge: charging for TotalCastTime (1.2 s, down to 0.6 with bonus attack speed) at TotalMoveSpeed, then
-- Effect5Amount attack speed for 4 s; evolved, she is invisible for the first 0.5 s
function KA.bonusAsFrac(T) return math.max(0, math.min(1, T.bonusAs())) end

local kit = T.define("kaisa", {
    base = { hp = 640, hpLvl = 102, regen = 4, regenLvl = 0.55, ad = 59, adLvl = 2.6, armor = 25, armorLvl = 4.2, mr = 33, mrLvl = 1.1, ms = 335, range = 525, as = 0.644, asLvl = 0.018, windupOffset = 0 },
    mana = { 345, 40, 1.64, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "kaisa_idle1", run = "kaisa_run", death = "kaisa_death01", runSpeed = 534.9,   -- the run clip's own speed (feet) x skin scale
        spawn = "kaisa_respawn",   -- played in the recall arrival beam
        len = {
            ["kaisa_attack1_-180"] = 2.67, ["kaisa_attack1_-90"] = 2.67, kaisa_attack1_0 = 2.67, kaisa_attack1_180 = 2.67,
            kaisa_attack1_90 = 2.67, ["kaisa_attack2_-180"] = 2.67, ["kaisa_attack2_-90"] = 2.67, kaisa_attack2_0 = 2.67,
            kaisa_attack2_180 = 2.67, kaisa_attack2_90 = 2.67, ["kaisa_attack3_-180"] = 2.67, ["kaisa_attack3_-90"] = 2.67,
            kaisa_attack3_0 = 2.67, kaisa_attack3_180 = 2.67, kaisa_attack3_90 = 2.67, kaisa_channel = 1.03,
            kaisa_channel_windup = 1.33, kaisa_dance = 4.93, kaisa_dash_to_run01 = 0.9, kaisa_dash_to_rune = 0.73,
            kaisa_death01 = 2.37, kaisa_e_passivefinisher01 = 4, kaisa_e_run_to_run01 = 0.9, kaisa_e_warpattack01 = 2.83,
            kaisa_e_warpattack02 = 2.87, kaisa_e_warpattack03 = 2.9, kaisa_e_warpattack04 = 2.83, kaisa_e_warpattack05 = 2.87,
            kaisa_e_warptoidle = 0.23, kaisa_evolve01 = 1.67, kaisa_evolve_into_idle = 2.93, kaisa_hastetorun = 0.9,
            kaisa_helmet = 0.53, kaisa_idle1 = 2.03, kaisa_idle1_var1 = 3.93, kaisa_idle1_var2 = 2.03,
            kaisa_idle1_var3 = 6, kaisa_idle_e = 5.67, kaisa_idle_e_in = 0.83, kaisa_idle_e_to_idle01 = 1.33,
            kaisa_idle_in = 4.2, kaisa_idle_in2 = 2.83, kaisa_idle_to_e = 2.03, kaisa_joke01 = 10.67,
            kaisa_laugh = 6.37, kaisa_passivefinisher01 = 4, kaisa_recall = 8.7, kaisa_respawn = 3.7,
            kaisa_run = 0.9, kaisa_run1_in = 0.53, kaisa_run_e = 5.37, kaisa_run_e_base03 = 0.7,
            kaisa_run_fast = 0.9, kaisa_run_slow01 = 2.03, kaisa_run_to_e = 0.37, kaisa_runfast_in = 0.53,
            kaisa_runhaste01 = 0.8, kaisa_spawn = 3.37, kaisa_spell1 = 1.03, kaisa_spell1_to_idle = 1.03,
            kaisa_spell1_upper = 1, kaisa_spell2 = 0.97, kaisa_spell2_0 = 0.77, kaisa_spell2_l = 0.77,
            kaisa_spell2_r = 0.8, kaisa_spell2_toidle = 1.37, kaisa_spell4 = 0.07, kaisa_spell4_in = 0.37,
            kaisa_spell4_out = 2.13, kaisa_spell4_ready_in = 0.3, kaisa_spell4_ready_loop = 1.7, kaisa_spell4_ready_var = 0.77,
            kaisa_taunt01 = 5.27, kaisa_turn_0 = 0.53, kaisa_turn_l = 0.53, kaisa_turn_r = 0.5,
        },
        impact = { kaisa_e_warpattack01 = 8, kaisa_e_warpattack02 = 9, kaisa_e_warpattack03 = 8, kaisa_e_warpattack04 = 9,
                   kaisa_attack1_0 = 8, kaisa_attack2_0 = 8, kaisa_attack3_0 = 8, kaisa_passivefinisher01 = 9, kaisa_e_passivefinisher01 = 9 },   -- castFrame
    },
    attack = {
        anims = { "kaisa_e_warpattack01", "kaisa_e_warpattack02", "kaisa_e_warpattack03", "kaisa_e_warpattack04" },   -- Supercharge's; attackAnim picks
        snd = { "sfx_Kaisa_KaisaEAttack", "sfx_Kaisa_KaisaEAttack2", "sfx_Kaisa_KaisaEAttack3", "sfx_Kaisa_KaisaEAttack4" },
        missile = { vfx = "Kaisa_BA6_mis", speed = 2000 },
        hit = "Kaisa_AA_tar", critHit = "Kaisa_AA_tar_Crit",
    },
    greet = "vo_Kaisa_Move2DFirst",
    killVo = "vo_Kaisa_Laugh3DGeneral",
    -- Second Skin: attacks (and Void Seeker) stack Plasma (KA.plasma); her basic abilities evolve with her stats
    passive = {
        name = "Second Skin",
        dv = { PCoefficient = 0.25, PMaxStacks = 4, PDuration = 4, PDamageCap = 400, PAPRatioBase = 0.12, PAPRatioPerStack = 0.03, PExecuteRatio = 0.15, PAllyStacks = 1, PExecuteAPRatio = 0.0006, PTotalDamageMultiplier_ForModesBalance = 1 },
        calc = {
            PBaseDamage = function(T, v, c) return (T.byLevel(4, 30) + v("PAPRatioBase") * T.ap()) * v("PTotalDamageMultiplier_ForModesBalance") end,
            PCurrentPerStackDamage = function(T, v, c) return (T.byLevel(1, 8) + v("PAPRatioPerStack") * T.ap()) * v("PTotalDamageMultiplier_ForModesBalance") end,
            PExecutePercentage = function(T, v, c) return v("PExecuteRatio") + v("PExecuteAPRatio") * T.ap() end,
            ["f1.1"] = function(T, v, c) return T.totalAd() - D.base.ad end,
            ["f2.1"] = function(T, v, c) return T.ap() end,
            ["f3.1"] = function(T, v, c) return 100 * (T.bonusAs() + D.base.asLvl * (T.level() - 1)) end,
        },
        pct = { PExecutePercentage = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Icathian Rain: 6 missiles (12 evolved) shared out among the enemies within 600, each landing 0.4 s later:
    -- TotalIndividualMissileDamage, a quarter of it for each missile after the first on the same enemy
    Q = {
        name = "Icathian Rain", spell = "KaisaQ",
        kind = "self",
        cd = { 10, 10, 9, 8, 7, 6, 6 }, cost = 55, anim = "kaisa_spell1_upper", range = KA.Q_RANGE,
        vfx = { cast = "Kaisa_Q_cas" },
        snd = { mis = false, hit = false },
        vo = "vo_Kaisa_KaisaQ_cast3D",
        dv = { MaxDamage = { 56.25, 90, 123.75, 157.5, 191.25, 225, 258.75 }, MaxDamageNL = { 90, 123.75, 157.5, 191.25, 225, 258.75, 292.5 }, MaxDamageEvolved = { 93.75, 150, 206.25, 262.5, 318.75, 375, 431.25 }, MaxDamageEvolvedNL = { 150, 206.25, 262.5, 318.75, 375, 431.25, 487.5 }, BonusADRatio = 0.55, APRatio = 0.2, BaseDamage = { 25, 40, 55, 70, 85, 100, 115 }, ExtraHitReduction = 0.25, MinionDamageMultiplier = 2, MinionHPThreshold = 0.35, Effect1Amount = { 40, 40, 55, 70, 85, 100, 115 }, Effect2Amount = 6, Effect3Amount = 0.25, Effect4Amount = 2, Effect5Amount = 0.35, Effect6Amount = 100, Effect7Amount = 12 },
        calc = {
            TotalIndividualMissileDamage = function(T, v, c) return v("BaseDamage") + v("BonusADRatio") * T.bonusAd() + v("APRatio") * T.ap() end,
            ["f11.1"] = function(T, v, c) return T.totalAd() - D.base.ad end,
            MaxDamageDisplay = function(T, v, c) return c("TotalIndividualMissileDamage") * (1 + (v("Effect2Amount") - 1) * v("ExtraHitReduction")) end,
        },
        canCast = function(T, ctx)
            for _, e in ipairs(T.enemiesNear(ctx.player.Position, T.lu(KA.Q_RANGE))) do
                if not e.isGrid and T.validTarget(e) then return true end
            end
            return false
        end,
        fire = function(T, ctx)
            local player, sp = ctx.player, ctx.sp
            local list = {}
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(KA.Q_RANGE))) do
                if not e.isGrid and T.validTarget(e) then list[#list + 1] = e end
            end
            if #list == 0 then return end
            local evo = T.state().p.evo.Q
            local n = evo and sp.dv.Effect7Amount or sp.dv.Effect2Amount
            local got = {}
            local dmg = T.calc(sp, "TotalIndividualMissileDamage", ctx.rank)
            for i = 1, n do
                local e = list[(i - 1) % #list + 1]
                local side = i % 2 == 0 and "Right" or "Left"
                local num = math.floor((i - 1) / 2) % 6 + 1
                local dist = math.max(1, e.Position:Distance(player.Position) / T.lu(1))
                T.launch(ctx, { target = e, speed = dist / KA.Q_FLY, vfx = "Kaisa_Q_Flashbang_Mis", height = 90,
                    onArrive = function(T, c, t)
                        local h = GetPtrHash(t)
                        local first = not got[h]
                        got[h] = true
                        T.damage(player, t, dmg * (first and 1 or sp.dv.ExtraHitReduction), "physical", true)
                        T.vfx(evo and "Kaisa_Q_tar_Evolved" or "Kaisa_Q_tar_Base", { follow = t, height = T.midHeight(t) })
                        T.play("sfx_Kaisa_KaisaQ" .. side .. "Missile" .. num .. "_OnHit", 0.4)
                    end })
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Void Seeker: after 0.4 s a blast 3000 out (1750, 100 wide) to the first enemy: TotalDamage and 2 Plasma (3
    -- evolved; evolved, a champion hit gives back 75% of the cooldown)
    W = {
        name = "Void Seeker", spell = "KaisaW",
        kind = "line",
        cd = { 26, 22, 20, 18, 16, 14, 14 }, cost = { 55, 60, 65, 70, 75, 85 }, cast = 0.4, anim = "kaisa_spell2_0", range = 3000, width = 100, speed = KA.W_SPEED,
        vfx = { cast = "Kaisa_W_cas" },
        snd = { mis = "sfx_Kaisa_KaisaW_OnMissileCast", hit = false },
        vo = "vo_Kaisa_KaisaW_cast3D",
        dv = { Effect1Amount = { 30, 30, 55, 80, 105, 130, 130 }, Effect2Amount = 100, Effect3Amount = 75, Effect4Amount = 2, Effect5Amount = 3 },
        calc = {
            TotalDamage = function(T, v, c) return v("Effect1Amount") + 1.3 * T.totalAd() + 0.45 * T.ap() end,
            ["f2.1"] = function(T, v, c) return T.ap() end,
        },
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local evo = T.state().p.evo.W
            ctx.hits = {}
            local m = T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = KA.W_SPEED, width = sp.width, vfx = evo and "Kaisa_W_evolved_mis" or "Kaisa_W_mis", height = 70,
                onArrive = function(T, c, e)
                    if e.isGrid or not T.validTarget(e) then return end
                    T.damage(player, e, T.calc(sp, "TotalDamage", c.rank), "magic", true)
                    T.play("sfx_Kaisa_KaisaW_OnHit", 0.9)
                    T.vo("vo_Kaisa_KaisaW_hit3D", 0.5)
                    local champ = T.isChampion(e)
                    T.vfx(champ and "Kaisa_W_Tar_Champ" or "Kaisa_W_tar", { follow = e, height = T.midHeight(e) })
                    T.vfx("Kaisa_W_vision_tar", { follow = e, track = D.passive.dv.PDuration })
                    KA.plasma(T, player, e, evo and sp.dv.Effect5Amount or sp.dv.Effect4Amount)
                    if evo and champ then local st = T.state().s.W; st.cd = st.cd * (1 - KA.W_REFUND) end
                end })
            m.onEnd = function(T) T.vo("vo_Kaisa_KaisaW_miss3D", 0.5) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Supercharge: charges while moving faster, then attack speed (KA notes); attacks take 0.5 s off its cooldown
    E = {
        name = "Supercharge", spell = "KaisaE",
        kind = "self",
        cd = { 17, 16, 14.5, 13, 11.5, 10, 11 }, cost = 30,
        vo = "vo_Kaisa_KaisaE_cast3D",
        dv = { Effect1Amount = { 0.55, 0.55, 0.6, 0.65, 0.7, 0.75, 0.75 }, Effect2Amount = 4, Effect3Amount = 1.2, Effect4Amount = 0.5, Effect5Amount = { 0.4, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9 }, Effect6Amount = 100, Effect7Amount = 0.5, Effect8Amount = 0.6 },
        calc = {
            TotalMoveSpeed = function(T, v, c) return v("Effect1Amount") * (1 + KA.bonusAsFrac(T)) end,
            TotalCastTime = function(T, v, c) return v("Effect3Amount") - v("Effect8Amount") * KA.bonusAsFrac(T) end,
            ["f10.1"] = function(T, v, c) return 100 * (T.bonusAs() + D.base.asLvl * (T.level() - 1)) end,
        },
        pct = { TotalMoveSpeed = true },
        fire = function(T, ctx)
            local p, sp, r = T.state().p, ctx.sp, ctx.rank
            local secs = T.calc(sp, "TotalCastTime", r)
            T.buff("SuperchargeMs", { ms = T.calc(sp, "TotalMoveSpeed", r), seconds = secs })
            p.eCharge = T.frames(secs)
            p.eRank = r
            p.efx = T.vfx("Kaisa_E_active", { model = true, track = secs })
            if p.evo.E then
                p.invis = T.frames(sp.dv.Effect7Amount)
                T.vfx("Kaisa_E_stealth_activate", { model = true })
                T.vo("vo_Kaisa_KaisaEEvolved_cast3D", 0.5)
            end
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Killer Instinct: to a spot within 525 of a Plasma-marked enemy within RRange (3800), a shield for 2 s (renewed
    -- when she lands) and her attack reset
    R = {
        name = "Killer Instinct", spell = "KaisaR",
        kind = "circle",
        cd = { 130, 130, 100, 70, 70, 70, 70 }, cost = 100, anim = "kaisa_spell4_in", range = 2000, radius = KA.R_NEAR,
        snd = { mis = false, hit = false },
        vo = "vo_Kaisa_KaisaR_cast3D", voChance = 1,
        dv = { RBaseValue = { 50, 100, 150, 200, 250, 300, 350 }, RRange = { 1500, 2000, 2500, 3000, 3500, 4000, 4500 }, RShieldDuration = 2, RTotalADRatio = { 0.45, 0.9, 1.35, 1.8, 2.25, 2.7, 3.15 }, RAPRatio = 1.2 },
        calc = {
            RCalculatedShieldValue = function(T, v, c) return v("RBaseValue") + v("RTotalADRatio") * T.totalAd() + v("RAPRatio") * T.ap() end,
        },
        canCast = function(T, ctx)
            local best, bd
            local range = T.lu(T.val(ctx.sp.dv.RRange, ctx.rank))
            for _, s in pairs(T.state().p.plasma) do
                local e = s.e
                if T.validTarget(e) and e.Position:Distance(ctx.player.Position) <= range then
                    local d = e.Position:Distance(ctx.aim)
                    if not bd or d < bd then best, bd = e, d end
                end
            end
            ctx.rTarget = best
            return best ~= nil
        end,
        fire = function(T, ctx)
            local sp, player, e = ctx.sp, ctx.player, ctx.rTarget
            if not (e and T.validTarget(e)) then return end
            local off = ctx.aim - e.Position
            if off:Length() > T.lu(KA.R_NEAR) then off = off:Resized(T.lu(KA.R_NEAR)) end
            local to = T.room():GetClampedPosition(e.Position + off, 10)
            local amt, secs = T.calc(sp, "RCalculatedShieldValue", ctx.rank), sp.dv.RShieldDuration
            local sh = T.shield(amt, secs)
            T.play("sfx_Kaisa_KaisaRDashCas_cast", 0.9)
            T.vfx("Kaisa_R_DashCas", { pos = player.Position })
            T.vfx("Kaisa_R_mark_tar", { follow = e, height = T.midHeight(e) })
            T.vfx("Kaisa_R_Destination", { pos = to, track = 0.5 })
            local trail = T.vfx("Kaisa_R_DashTrail", { follow = player, track = 1 })
            T.playAction("kaisa_spell4", 1, T.dirTo(player.Position, to), false)
            T.dash(ctx, to, KA.R_SPEED, { onEnd = function(T, c, at)
                T.vfxStop(trail)
                if sh and sh.amount > 0 then sh.left = T.frames(secs) end   -- the shield's time starts again when she lands
                T.vfx("Kaisa_R_Shield_Buf", { model = true, bone = "C_Buffbone_Glb_Center_Loc", track = secs })
                T.play("sfx_Kaisa_KaisaRShield_OnBuffActivate", 0.8)
                T.playAction("kaisa_spell4_out", 1, nil, true)
                T.resetAttack()
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "evo" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { plasma = {}, evo = {}, eCharge = 0, eAs = 0, invis = 0 } end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            local s = (not t.isGrid) and KA.stacks(T, t) or 0
            if s >= D.passive.dv.PMaxStacks then
                p.finisher = true
                T.vo("vo_Kaisa_KaisaPAttack_cast3D", 0.3)
                return p.eAs > 0 and "kaisa_e_passivefinisher01" or "kaisa_passivefinisher01", "sfx_Kaisa_KaisaPassiveAttack"
            end
            p.finisher = false
            if p.eAs > 0 then
                local i = n % 4 + 1
                T.vo("vo_Kaisa_KaisaEAttack" .. (i == 1 and "" or i) .. "_cast3D", 0.1)
                return D.attack.anims[i], D.attack.snd[i]
            end
            local i = n % 3 + 1
            T.vo("vo_Kaisa_KaisaBasicAttack" .. (i == 1 and "" or i) .. "_cast3D", 0.1)
            return ({ "kaisa_attack1_0", "kaisa_attack2_0", "kaisa_attack3_0" })[i], "sfx_Kaisa_KaisaBasicAttack" .. (i == 1 and "" or i)
        end,
        noAttack = function(T) return T.state().p.eCharge > 0 end,
        launchAuto = function(T, player, sw)
            local p, t = T.state().p, sw.target
            if not T.validTarget(t) then return end
            local fin, e = p.finisher, p.eAs > 0
            local ctx = { key = "A", sp = {}, rank = 0, player = player, dir = T.dirTo(player.Position, t.Position) }
            T.playKnown(sw.snd .. "_OnMissileLaunch", 0.8)
            T.playKnown(sw.snd .. "_OnMissileCast", 0.6)
            if fin then T.play("sfx_Kaisa_KaisaPassiveAttack_cast", 0.8) end
            T.vfx("Kaisa_AA_Hand_Glow", { model = true })
            T.launch(ctx, { target = t, speed = (e or fin) and 2500 or 2000, height = 70,
                vfx = fin and "Kaisa_BAPlasma_mis" or (e and "{b01e27d0}" or "Kaisa_BA6_mis"),
                onArrive = function(_, _, x)
                    T.playKnown(sw.snd .. "_OnHit", 0.9)
                    T.autoLands(player, x, false, sw)
                end })
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            KA.plasma(T, player, t, 1)
            local st = T.state().s.E
            if T.rank("E") > 0 and st.cd > 0 then st.cd = math.max(0, st.cd - T.frames(D.E.dv.Effect4Amount)) end
            if p.eAs > 0 then T.vfx("Kaisa_E_Attack_steam", { model = true }) end
        end,
        locomotion = function(T, moving)
            if T.state().p.eCharge > 0 then
                if moving then return "kaisa_runhaste01", 564.9 end
                return "kaisa_idle_e", D.anims.runSpeed
            end
        end,
        ghost = function(T) local K = T.state(); return K ~= nil and K.p.invis > 0 end,
        tick = function(T, player)
            local p = T.state().p
            for h, s in pairs(p.plasma) do
                s.left = s.left - 1
                if s.left <= 0 or not s.e:Exists() or s.e:IsDead() then
                    T.vfxStop(s.fx); p.plasma[h] = nil
                    if s.left <= 0 then T.play("sfx_Kaisa_KaisaPassiveMarker_OnBuffDeactivate", 0.3) end
                end
            end
            if p.eCharge > 0 then
                p.eCharge = p.eCharge - 1
                if p.eCharge <= 0 then
                    local dv = D.E.dv
                    T.buff("SuperchargeAs", { as = T.val(dv.Effect5Amount, p.eRank), seconds = dv.Effect2Amount })
                    p.eAs = T.frames(dv.Effect2Amount)
                    T.vfx("Kaisa_E_HandBuff", { model = true, bone = { "L_Hand", "R_Hand" }, track = dv.Effect2Amount })
                    T.vfx("Kaisa_E_End_weapon", { model = true })
                    T.recache()
                end
            elseif p.eAs > 0 then
                p.eAs = p.eAs - 1
                if p.eAs <= 0 then T.play("sfx_Kaisa_KaisaEAttackSpeed_buffdeactivate", 0.5) end
            end
            if p.invis > 0 then
                p.invis = p.invis - 1
                if p.invis % 10 == 0 then
                    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(1500))) do
                        if not e.isGrid and T.validTarget(e) then e:AddConfusion(EntityRef(player), 15, false) end
                    end
                end
            end
            if T.frame() % 15 == 0 then KA.checkEvolve(T) end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, s in pairs(p.plasma) do T.vfxStop(s.fx) end
            p.plasma = {}
        end,
    },
}) D = kit.def
