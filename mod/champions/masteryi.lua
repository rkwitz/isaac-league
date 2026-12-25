-- Master Yi. Numbers from ../reference/league/masteryi (scripts/champ_info.py masteryi), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D
local kit = T.define("masteryi", {
    name = "MasterYi", event = "MasterYi",
    base = { hp = 640, hpLvl = 105, regen = 7.5, regenLvl = 0.65, ad = 65, adLvl = 2.5, armor = 33, armorLvl = 5, mr = 32, mrLvl = 2.05, ms = 355, range = 175, as = 0.679, asLvl = 0.025, windupOffset = -0.056 },
    mana = { 251, 42, 1.45, 0.09 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "masteryi_2013_idle1", run = "masteryi_2013_run", death = "masteryi_2013_death", runSpeed = 333.3,   -- the run clip's own speed (feet) x skin scale
        spawn = "masteryi_npe_spawn",   -- played in the recall arrival beam
        len = {
            masteryi_2013_attack1 = 1.87, masteryi_2013_attack2 = 1.87, masteryi_2013_channel = 1, masteryi_2013_channelwindup = 1.03,
            masteryi_2013_crit = 1.87, masteryi_2013_dance = 7.03, masteryi_2013_death = 1.73, masteryi_2013_headhunter_claw = 3.03,
            masteryi_2013_idle1 = 4.03, masteryi_2013_idle2 = 8.03, masteryi_2013_idle_enter = 1.37, masteryi_2013_joke = 5.23,
            masteryi_2013_laugh = 2.53, masteryi_2013_passive = 1.87, masteryi_2013_recall = 4.73, masteryi_2013_recall_loop = 2.03,
            masteryi_2013_run = 2.03, masteryi_2013_run_fast = 2.03, masteryi_2013_run_haste = 1.63, masteryi_2013_spell2 = 0.33,
            masteryi_2013_spell2_loop = 1.7, masteryi_2013_stun = 2.17, masteryi_2013_taunt = 4, masteryi_chosen_joke = 2.63,
            masteryi_npe_spawn = 2.7, masteryi_spell3 = 0.87,
        },
        impact = { masteryi_2013_attack1 = 8, masteryi_2013_attack2 = 8, masteryi_2013_passive = 7, masteryi_2013_crit = 7 },   -- castFrame
    },
    attack = {
        anims = { "masteryi_2013_attack1", "masteryi_2013_attack2" }, crit = "masteryi_2013_crit",
        snd = { "sfx_MasterYi_MasterYiBasicAttack", "sfx_MasterYi_MasterYiBasicAttack2" },
        hit = "MasterYi_BA_Tar_01", critHit = "MasterYi_Crit_tar",
    },
    greet = "vo_MasterYi_Move2DStandard",
    killVo = "vo_MasterYi_Laugh3DGeneral",
    -- Double Strike: every 4th attack (counted while he keeps attacking, 4 s apart at most) strikes twice; the second
    -- strike deals TotalDamage
    passive = {
        name = "Double Strike",
        dv = { StackDuration = 4, AttackCount = 4 },
        calc = {
            TotalDamage = function(T, v, c) return 0.5 * T.totalAd() end,
        },
        tip = "League's tooltip text (taken out of the history)",
        text = function(T) local p = T.state().p; return (p.stacks or 0) > 0 and tostring(p.stacks) or nil end,
        ready = function(T) return (T.state().p.stacks or 0) >= 3 end,
    },
    -- Alpha Strike: on an enemy within 600, he vanishes (untargetable) and strikes 4 times among enemies within 300 of
    -- it; with no one else around, repeat strikes on one enemy deal 25%. Crits add CritBonus. Resets his attack.
    -- (BonusMonsterDamage is for League's jungle camps; Isaac's monsters are the lane here, as for every champion.)
    Q = {
        name = "Alpha Strike", spell = "AlphaStrike",
        kind = "target",
        cd = { 20.5, 20, 19.5, 19, 18.5, 18, 17.5 }, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, range = 600, radius = 300,
        anim = "masteryi_2013_attack1",
        dv = { SubsequentHitMultiplier = 0.25, BaseDamage = { 0, 20, 40, 60, 80, 100, 120 }, BonusMonsterDamage = { 35, 60, 85, 110, 135, 160, 185 }, AttackDamageRatio = 0.6, BonusCritDamageRatio = 1, BasicAttackCDR = 1, AlphaStrikeBounces = 4, BaseOnHitMultiplier = 0.75, BounceTime = 0.18 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("AttackDamageRatio") * T.totalAd() end,
            SubesquentDamage = function(T, v, c) return ((v("BaseDamage") + v("AttackDamageRatio") * T.totalAd())) * (v("SubsequentHitMultiplier")) end,
            CritBonus = function(T, v, c) return (c("TotalDamage")) * ((v("BonusCritDamageRatio")) * ((1 * (1 + T.critDamage()) + -1))) end,
            SingleTotalDamage = function(T, v, c) return (c("TotalDamage")) * ((1 + (v("SubsequentHitMultiplier")) * ((-1 + v("AlphaStrikeBounces"))))) end,
        },
        snd = { cast = false, mis = "sfx_MasterYi_AlphaStrike_missilecast", hit = false },
        vo = "vo_MasterYi_AlphaStrike_cast3D",
        vfx = { cast = "MasterYi_Q_Cas" },
        fire = function(T, ctx)
            local sp, r, K, player = ctx.sp, ctx.rank, T.state(), ctx.player
            local center = ctx.target.Position
            local hit = {}   -- times each enemy was struck
            local strikes = T.calc(sp, "AlphaStrikeBounces", r)
            local every = math.max(1, T.frames(T.calc(sp, "BounceTime", r)))
            K.p.alpha = true
            local last = ctx.target
            local n = 0
            local ch
            ch = T.channel({ seconds = strikes * T.calc(sp, "BounceTime", r) + 0.05, lock = true,
                onTick = function()
                    if ch.left % every ~= 0 or n >= strikes then return end
                    -- the next target: an enemy near the first one not struck yet, else the least struck
                    local best, bestN = nil, math.huge
                    for _, e in ipairs(T.enemiesNear(center, T.lu(sp.radius))) do
                        if not e.isGrid then
                            local h = hit[GetPtrHash(e)] or 0
                            if h < bestN then best, bestN = e, h end
                        end
                    end
                    if not best then return end
                    n = n + 1
                    local again = bestN > 0
                    hit[GetPtrHash(best)] = bestN + 1
                    last = best
                    local dmg = T.calc(sp, "TotalDamage", r) * (again and T.calc(sp, "SubsequentHitMultiplier", r) or 1)
                    local crit = math.random() < T.crit()
                    if crit then dmg = dmg + T.calc(sp, "CritBonus", r) * (again and T.calc(sp, "SubsequentHitMultiplier", r) or 1) end
                    T.damage(player, best, dmg, "physical")
                    T.vfx("MasterYi_Q_Mis", { pos = best.Position, height = T.midHeight(best) })
                    T.vfx(crit and "MasterYi_Q_Crit_tar" or "MasterYi_Q_Tar", { follow = best, height = T.midHeight(best) })
                    T.play("sfx_MasterYi_AlphaStrike_hit", 0.9)
                end,
                onEnd = function()
                    K.p.alpha = nil
                    -- he reappears beside the last enemy struck
                    if last and last:Exists() then
                        local d = T.dirTo(last.Position, player.Position)
                        player.Position = T.room():FindFreeTilePosition(last.Position + d * (last.Size + player.Size + 6), 0)
                    end
                    player.Velocity = Vector(0, 0)
                    T.vfx("MasterYi_Q_End", { pos = player.Position })
                    T.S.attackCooldown = 0   -- BasicAttackCDR: the attack resets
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Meditate: channels up to 4 s (moving or pressing W again ends it), healing TotalHeal over the channel in 0.5 s
    -- ticks, up to double at low health; damage reduction InitialDR for the first 0.5 s, DamageReduction after, and
    -- for 0.5 s past the end. Costs 6% max mana per second on top. Resets his attack.
    W = {
        name = "Meditate", spell = "Meditate",
        kind = "self",
        cd = 10, cost = 40, anim = "masteryi_2013_spell2",
        dv = { BaseHeal = { 40, 120, 200, 280, 360, 440, 520 }, HealDuration = 4, MaxMissingHealthPercent = 1, TickFrequency = 0.5, DamageReduction = { 0.425, 0.45, 0.475, 0.5, 0.525, 0.55, 0.575 }, DamageReductionTowerMod = 0.5, BaseManaCost = 40, PercentManaCostPerSecond = 0.06, InitialExtraDR = { 0.275, 0.25, 0.225, 0.2, 0.175, 0.15, 0.125 }, InitialExtraDRDuration = 0.5, DRLinger = 0.5 },
        calc = {
            TotalHeal = function(T, v, c) return v("BaseHeal") + 1 * T.ap() end,
            InitialDR = function(T, v, c) return (v("DamageReduction") + v("InitialExtraDR")) end,
        },
        pct = { InitialDR = true },
        snd = { cast = "sfx_MasterYi_Meditate_OnCast", mis = false, hit = false },
        vo = "vo_MasterYi_Meditate_cast3D",
        vfx = { cast = "MasterYi_W_Cas" },
        fire = function(T, ctx)
            local sp, r, K, player = ctx.sp, ctx.rank, T.state(), ctx.player
            local secs = T.calc(sp, "HealDuration", r)
            local ticks = math.floor(secs / T.calc(sp, "TickFrequency", r) + 0.5)
            local every = T.frames(T.calc(sp, "TickFrequency", r))
            local perTick = T.calc(sp, "TotalHeal", r) / ticks
            local drainPerFrame = T.calc(sp, "PercentManaCostPerSecond", r) * T.maxMana() / T.FPS
            local start = player.Position
            T.S.attackCooldown = 0
            T.buff("W", { dr = T.calc(sp, "InitialDR", r), seconds = T.calc(sp, "InitialExtraDRDuration", r) })
            T.play("sfx_MasterYi_Meditate_OnBuffActivate", 0.8)
            K.p.wFx = T.vfx("MasterYi_W_Buf", { model = true })
            local foley = T.play("sfx_MasterYi_Meditate_foley", 0.6)
            local ch
            ch = T.channel({ seconds = secs, anim = "masteryi_2013_spell2_loop",
                onTick = function()
                    local el = ch.total - ch.left
                    if el == T.frames(T.calc(sp, "InitialExtraDRDuration", r)) then
                        T.buff("W", { dr = T.calc(sp, "DamageReduction", r), seconds = secs })
                    end
                    -- moving breaks the channel, as in League
                    if player.Position:Distance(start) > 6 then T.endChannel("moved"); return end
                    if not T.spend(drainPerFrame) then T.endChannel("mana"); return end
                    if el > 0 and el % every == 0 then
                        local missing = 1 - math.min(1, T.H.hp / T.maxHp(player))
                        T.heal(player, perTick * (1 + T.calc(sp, "MaxMissingHealthPercent", r) * missing))
                        T.vfx("MasterYi_W_Dmg", { model = true })
                    end
                end,
                onEnd = function()
                    K.s.W.recast = nil
                    T.buff("W", { dr = T.calc(sp, "DamageReduction", r), seconds = T.calc(sp, "DRLinger", r) })
                    T.vfxStop(K.p.wFx); K.p.wFx = nil
                    T.play("sfx_MasterYi_Meditate_OnBuffDeactivate", 0.7)
                end })
            K.s.W.recast = { left = T.frames(secs) + 2 }
        end,
        recast = function(T, rc, player, aim) T.endChannel("recast"); return true end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Wuju Style: 5 s of attacks dealing TotalDamage extra true damage
    E = {
        name = "Wuju Style", spell = "WujuStyle",
        kind = "self",
        cd = 14, cast = 0.3812, anim = "masteryi_spell3",
        dv = { BaseDamage = { 15, 20, 25, 30, 35, 40, 45 }, ADRatio = 0.35, Duration = 5, LegacySwordVFXDuration = 3 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() end,
        },
        snd = { cast = "sfx_MasterYi_WujuStyle_OnCast", mis = false, hit = false },
        vo = "vo_MasterYi_WujuStyle_cast3D",
        fire = function(T, ctx)
            local K = T.state()
            T.vfxStop(K.p.eFx); T.vfxStop(K.p.eSword); T.vfxStop(K.p.eSword4)
            K.p.eFx = T.vfx("MasterYi_E_SuperChraged_buf", { model = true, bone = "Buffbone_Cstm_Sword1_Loc" })
            K.p.eSword = T.vfx("MasterYi_E_SuperChraged_Sword1_buf", { model = true, bone = { "Buffbone_Cstm_Sword2_Loc", "Buffbone_Cstm_Sword3_Loc" } })
            K.p.eSword4 = T.vfx("MasterYi_E_SuperChraged_Sword4_buf", { model = true, bone = "Buffbone_Cstm_Sword4_Loc" })
            T.play("sfx_MasterYi_WujuStyleSuperCharged_OnBuffActivate", 0.8)
            T.buff("E", { seconds = T.calc(ctx.sp, "Duration", ctx.rank), onEnd = function()
                T.vfxStop(K.p.eFx); T.vfxStop(K.p.eSword); T.vfxStop(K.p.eSword4)
                K.p.eFx, K.p.eSword, K.p.eSword4 = nil, nil, nil
                T.play("sfx_MasterYi_WujuStyleSuperCharged_OnBuffDeactivate", 0.7)
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Highlander: 7 s of move and attack speed. Champion takedowns (Isaac's bosses and champion monsters) extend it by
    -- 7 s and take 70% off his basic abilities' cooldowns. (Slow immunity: Isaac doesn't slow the player.)
    R = {
        name = "Highlander", spell = "Highlander",
        kind = "self",
        cd = 85, cost = { 100, 100, 100, 100, 100, 0 }, cast = 0.4043, anim = "masteryi_2013_channel",
        dv = { RDuration = 7, RASBonus = { 5, 25, 45, 65, 85, 105, 125 }, RMSBonus = { 30, 40, 50, 60, 70, 80, 90 }, RKillAssistExtension = 7, RCooldownRefund = 0.7 },
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_MasterYi_Highlander_cast3D", voChance = 1,
        vfx = { cast = "MasterYi_R_Cas" },
        fire = function(T, ctx)
            local K, sp, r = T.state(), ctx.sp, ctx.rank
            T.vfxStop(K.p.rFx)
            K.p.rFx = T.vfx("MasterYi_R_Buf", { model = true })
            T.play("sfx_MasterYi_Highlander_OnBuffActivate", 0.9)
            T.buff("R", { ms = T.calc(sp, "RMSBonus", r) / 100, as = T.calc(sp, "RASBonus", r) / 100,
                seconds = T.calc(sp, "RDuration", r), onEnd = function()
                    T.vfxStop(K.p.rFx); K.p.rFx = nil
                    T.play("sfx_MasterYi_Highlander_OnBuffDeactivate", 0.8)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = 0, last = -9999 } end,
        -- the 4th attack plays League's Double Strike clip and sound
        attackAnim = function(T, n)
            local p = T.state().p
            if (p.stacks or 0) >= 3 and T.frame() - p.last <= T.frames(4) then
                return "masteryi_2013_passive", "sfx_MasterYi_MasterYiDoubleStrike"
            end
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            local K = T.state()
            local p = K.p
            if T.hasBuff("E") then
                T.damage(player, t, T.calc(D.E, "TotalDamage", T.rank("E")), "true")
                T.play("sfx_MasterYi_MasterYiBasicAttack_basicwuju", 0.7)
            end
            if T.frame() - p.last > T.frames(D.passive.dv.StackDuration) then p.stacks = 0 end
            p.last = T.frame()
            p.stacks = p.stacks + 1
            if p.stacks >= D.passive.dv.AttackCount then
                p.stacks = 0
                p.double = { t = t, left = 6 }   -- the second strike follows a moment later
            end
        end,
        tick = function(T, player)
            local p = T.state().p
            local d = p.double
            if d then
                d.left = d.left - 1
                if d.left <= 0 then
                    p.double = nil
                    if T.validTarget(d.t) then
                        T.damage(player, d.t, T.calc(D.passive, "TotalDamage", 1), "physical")
                        if T.hasBuff("E") then T.damage(player, d.t, T.calc(D.E, "TotalDamage", T.rank("E")), "true") end
                        T.vfx("MasterYi_P_Tar", { follow = d.t, height = T.midHeight(d.t) })
                        T.vfx(T.hasBuff("E") and "MasterYi_P_Wuju_Trail_1" or "MasterYi_P_Trail_1", { model = true })
                        T.playKnown(T.hasBuff("E") and "sfx_MasterYi_MasterYiBasicAttack_doublestrikewuju" or "sfx_MasterYi_MasterYiDoubleStrike_OnHit", 0.9)
                    end
                end
            end
        end,
        onKill = function(T, player, npc)
            if not T.isChampion(npc) or T.rank("R") == 0 then return end
            local K = T.state()
            local refund = T.calc(D.R, "RCooldownRefund", T.rank("R"))
            for _, k in ipairs({ "Q", "W", "E" }) do K.s[k].cd = math.floor(K.s[k].cd * (1 - refund)) end
            local b = K.buffs.R
            if b then
                b.left = b.left + T.frames(T.calc(D.R, "RKillAssistExtension", T.rank("R")))
                T.vfx("MasterYi_R_OnBuffKill", { model = true })
            end
        end,
        -- untargetable while Alpha Strike carries him from enemy to enemy
        ignoreHit = function(T) local K = T.state(); return K ~= nil and K.p.alpha == true end,
        ghost = function(T) local K = T.state(); return K ~= nil and K.p.alpha == true end,   -- faded while he darts about
        newRoom = function(T)
            local p = T.state().p
            p.wFx, p.eFx, p.eSword, p.eSword4, p.rFx, p.double = nil, nil, nil, nil, nil, nil   -- cleared with the room's effects
        end,
    },
})
D = kit.def
