-- Briar. Numbers from ../reference/league/briar (scripts/champ_info.py briar), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local BR = {}
BR.Q_LAND = 100                                 -- wiki: she lands about 100 in front of the target
BR.SNACK_WINDOW, BR.SNACK_RANGE = 5, 50         -- wiki: the empowered attack within 5 s, +50 range
BR.W_RADIUS = 675                               -- the frenzy starts if an enemy is this close when she lands
BR.E_CHARGE, BR.E_TICK, BR.E_RECAST = 1, 0.25, 0.15
BR.E_MIN = 0.025                                -- wiki: the scream's damage starts at 2.5% of the maximum
BR.R_SECOND = 1.25                              -- wiki: the second cast (the launch) takes 1.25 s
BR.R_IDEAL = 0.5                                -- IdealDashTime: the dash speed is distance / 0.5 s within its bounds

function BR.p(T) return T.state().p end

-- Crimson Curse: her healing grows with her missing health (0.4% per 1% missing, + 0.025% per bonus health)
function BR.heal(T, player, amt)
    local hp, max = T.H.hp, T.maxHp(player)
    local missing = math.max(0, 1 - hp / math.max(1, max))
    T.heal(player, amt * (1 + (D.passive.dv.HealShieldPerMissingHPPercent + 0.00025 * T.bonusHp()) * missing))
end
-- her abilities cost 5% of her current health
function BR.pay(T)
    T.H.hp = math.max(1, T.H.hp * (1 - D.passive.dv.CurrentHealthPercentCost))
end
-- the bleed: per second byLevel(2,10) + 10% bonus AD, each stack past the first adding 25%; heals 25% of it
function BR.bleed(T, player, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p, pv = BR.p(T), D.passive.dv
    local h = GetPtrHash(e)
    local b = p.bleeds[h]
    if not b then b = { e = e, n = 0, tick = 0 }; p.bleeds[h] = b end
    b.n = math.min(pv.MaxBleedStacks, b.n + 1)
    b.left = T.frames(pv.BleedDuration)
    T.vfxStop(b.fx)
    b.fx = T.vfx(b.n >= pv.MaxBleedStacks and "Briar_P_Counter_05_Creep" or "Briar_P_Counter_01_Creep", { follow = e, height = T.midHeight(e) + 30 })
end
function BR.bleedPerSecond(T, b)
    return (T.byLevel(2, 10) + 0.1 * T.bonusAd()) * (1 + D.passive.dv.BleedPercentAdd * (b.n - 1))
end
function BR.bleedTick(T, player)
    local p, pv = BR.p(T), D.passive.dv
    for h, b in pairs(p.bleeds) do
        if not b.e:Exists() or b.e:IsDead() then
            -- a kill heals 125% of what the rest of the bleed would have
            if b.left > 0 then BR.heal(T, player, BR.bleedPerSecond(T, b) * b.left / T.FPS * pv.HealPercent * pv.PercentOfBleedHealedOnKill) end
            p.bleeds[h] = nil; T.vfxStop(b.fx)
        else
            b.left, b.tick = b.left - 1, b.tick + 1
            if b.tick >= T.frames(pv.BleedTickRate) then
                b.tick = 0
                local d = BR.bleedPerSecond(T, b) * pv.BleedTickRate
                T.damage(player, b.e, d, "physical", false)
                BR.heal(T, player, d * pv.HealPercent)
            end
            if b.left <= 0 then p.bleeds[h] = nil; T.vfxStop(b.fx) end
        end
    end
    for h, s in pairs(p.shred) do
        s.left = s.left - 1
        if s.left <= 0 or not s.e:Exists() then p.shred[h] = nil; T.vfxStop(s.fx) end
    end
end

-- Blood Frenzy: forced to attack the nearest enemy (bosses as champions first), her prey first during Certain Death
function BR.frenzyTarget(T, player)
    local p = BR.p(T)
    local f = p.frenzy
    if f.prey and f.prey:Exists() and not f.prey:IsDead() and T.validTarget(f.prey) then return f.prey end
    local best, bestD, bestC
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.W.dv.TauntRange))) do
        if not e.isGrid and T.validTarget(e) then
            local c = T.isChampion(e) or e:IsBoss()
            local d = e.Position:Distance(player.Position)
            if not best or (c and not bestC) or (c == bestC and d < bestD) then best, bestD, bestC = e, d, c end
        end
    end
    return best
end
function BR.frenzyStart(T, player, rank, prey)
    local p, sp = BR.p(T), D.W
    BR.frenzyEnd(T, true)
    p.frenzy = { rank = rank, left = prey and 1e9 or T.frames(sp.dv.BerserkDuration), prey = prey,
                 fx = T.vfx("Briar_Z_Frenzy_Daggers", { model = true }) }
    T.buff("Blood Frenzy", { as = T.val(sp.dv.BerserkAS, rank), ms = T.val(sp.dv.BerserkMS, rank), seconds = prey and 9999 or sp.dv.BerserkDuration })
    T.vfx("Briar_W_Frenzy_Activate", { model = true })
    T.play("sfx_Briar_BriarWFrenzyStateBuff_OnBuffActivate", 0.8)
    if not prey then
        T.state().s.W.recast = { left = T.frames(sp.dv.BerserkDuration), text = "W", rank = rank }
    end
    T.resetAttack()
end
function BR.frenzyEnd(T, quiet)
    local p = BR.p(T)
    local f = p.frenzy
    if not f then return end
    p.frenzy, p.snack = nil, nil
    T.vfxStop(f.fx)
    T.endBuff("Blood Frenzy")
    if f.prey then BR.huntEnd(T) end
    T.state().s.W.recast = nil
    T.S.attackTarget = nil
    if not quiet then
        T.play("sfx_Briar_BriarWFrenzyStateBuff_OnBuffDeactivate", 0.7)
        T.vo("vo_Briar_Unique3DFrenzyEnd", 0.3)
        T.playAction("frenzyexit_to_idle", 1, nil, true)
    end
end
function BR.frenzyTick(T, player)
    local p = BR.p(T)
    local f = p.frenzy
    if not f then return end
    if p.snack then
        p.snack = p.snack - 1
        if p.snack <= 0 then p.snack = nil end
    end
    if T.dashing() then return end
    if f.prey and (not f.prey:Exists() or f.prey:IsDead()) then BR.frenzyEnd(T); return end
    f.left = f.left - 1
    local t = BR.frenzyTarget(T, player)
    if f.left <= 0 or not t then BR.frenzyEnd(T); return end
    T.S.attackTarget = t
    T.stopMoving()
end
-- the frenzied attack cleaves around the target; Snack Attack bites for missing health and heals
function BR.frenzyHit(T, player, t, dealt)
    local p, sp = BR.p(T), D.W
    local f = p.frenzy
    for _, e in ipairs(T.enemiesNear(t.Position, T.lu(sp.dv.AoEAttackRadius))) do
        if e ~= t and not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(sp, "TotalAoEDamage", f.rank), "physical", false)
            T.vfx("Briar_W_AoE_Tar", { follow = e, height = T.midHeight(e) })
        end
    end
    T.vfx("Briar_W_Frenzy_AoE", { pos = t.Position })
    if p.snack then
        p.snack = nil
        local champ = T.isChampion(t)
        local mod = champ and 1 or (1 + sp.dv.MonsterAndMinionPercentMod)
        local hp, max = T.leagueHp(t)
        local miss = (max - hp) * T.calc(sp, "TotalAttackPercentMissingHealth", f.rank) / 100 * mod
        if not champ then miss = math.min(miss, sp.dv.MaxMonsterDamage) end
        local bonus = (T.val(sp.dv.AttackBonusDamage, f.rank) + 0.05 * T.totalAd(player)) * mod + miss
        T.damage(player, t, bonus, "physical", true)
        BR.heal(T, player, T.calc(sp, "AttackMaxHPHeal", f.rank) + T.val(sp.dv.AttackHealPercent, f.rank) * (bonus + (dealt or 0)))
        T.vfx("Briar_W_Bite_Tar", { follow = t, height = T.midHeight(t) })
        T.play("sfx_Briar_BriarWAttackSpell_buffactivate_others", 0.9)
    end
end

-- Chilling Scream: a 1 s charge (35% damage reduction, healing every 0.25 s); the scream grows with it, and fully
-- charged it knocks back 575: those stopped by a rock or wall take WallHitDamage, are knocked up and stunned
function BR.scream(T, ctx, charge)
    local p, sp, player = BR.p(T), D.E, ctx.player
    local full = charge >= 1 - 1e-6
    local dir = ctx.dir
    local range = sp.dv.MinMissileRange + (sp.dv.MaxMissileRange - sp.dv.MinMissileRange) * charge
    local from = player.Position - dir * T.lu(sp.dv.RectangleDistanceBehindCaster)
    T.playAction("spell3_scream", 1, dir, true)
    T.vfx(full and "Briar_E_Mis_Max" or "Briar_E_mis", { pos = player.Position, dir = dir })
    T.vfx("Briar_E_Charge_Release", { model = true })
    T.play(full and "sfx_Briar_BriarEMisStrong_missilelaunch_charged" or "sfx_Briar_BriarEMis_missilelaunch", 0.9)
    local dmg = T.calc(sp, "Damage", ctx.rank) * math.max(BR.E_MIN, charge)
    local room = Game():GetRoom()
    for _, e in ipairs(T.inLine(from, dir, T.lu(range + sp.dv.RectangleDistanceBehindCaster), T.lu(sp.dv.Width / 2))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, dmg, "magic", true)
            T.slow(e, sp.dv.SlowPercent, sp.dv.SlowDuration)
            BR.bleed(T, player, e)
            T.vfx(full and "Briar_E_Mis_Collision_Tar" or "Briar_E_Mis_Tar", { follow = e, height = T.midHeight(e) })
            if full and not e:IsBoss() then
                -- slide it back 575, stopping at the first rock, pit edge or wall
                local pos, step, wall = e.Position, 10, false
                local total = T.lu(sp.dv.KnockbackDistance)
                local moved = 0
                while moved < total do
                    local nxt = pos + dir * step
                    local c = room:GetGridCollisionAtPos(nxt + dir * e.Size)
                    if not room:IsPositionInRoom(nxt, 0) or (c ~= GridCollisionClass.COLLISION_NONE and c ~= GridCollisionClass.COLLISION_PIT) then
                        wall = true; break
                    end
                    pos, moved = nxt, moved + step
                end
                e.Position, e.Velocity = pos, Vector(0, 0)
                if wall then
                    T.damage(player, e, T.calc(sp, "WallHitDamage", ctx.rank), "magic", true)
                    T.knockUp(e, sp.dv.RKnockupDuration)
                    T.stun(e, sp.dv.WallStunDuration)
                    T.play("sfx_Briar_BriarEKnockback_buffcast", 0.9)
                end
            end
        end
    end
    T.play(full and "sfx_Briar_BriarEMisStrong_OnHit" or "sfx_Briar_BriarEMis_OnHit", 0.6)
end

-- Certain Death: the gem flies until it hits an enemy; after the second cast she flies to it, the landing hits
-- everything within 575 and makes all but her prey flee; then an endless Blood Frenzy on the prey (Hematomania)
function BR.rHit(T, ctx, prey)
    local p, sp, player = BR.p(T), D.R, ctx.player
    BR.frenzyEnd(T, true)
    T.vfx("Briar_R_Mis_Tar", { follow = prey, height = T.midHeight(prey) })
    p.rMark = T.vfx("Briar_R_Berserk_Target", { follow = prey, height = T.midHeight(prey) + 40 })
    T.play("sfx_Briar_BriarR_OnHit", 0.9)
    T.vo("vo_Briar_Spell3DRHit", 0.6)
    T.stun(prey, 0.01)
    T.channel({ key = "R", seconds = BR.R_SECOND, lock = true, anim = "spell4_transform",
        onEnd = function(T, ch, reason)
            if not prey:Exists() or prey:IsDead() then T.vfxStop(p.rMark); return end
            local d = prey.Position:Distance(player.Position) / T.lu(1)
            local speed = math.max(sp.dv.MinDashSpeed, math.min(sp.dv.MaxDashSpeed, d / BR.R_IDEAL))
            T.vfx("Briar_R_Cas_BackJets_BlastOff", { model = true })
            T.play("sfx_Briar_BriarR_OnMissileLaunch", 0.9)
            T.dash(ctx, prey.Position, speed, { target = prey,
                onEnd = function(T, c, pos) BR.rLand(T, c, prey) end })
        end })
end
function BR.rLand(T, ctx, prey)
    local p, sp, player = BR.p(T), D.R, ctx.player
    T.vfx("Briar_R_AoE", { pos = player.Position })
    T.play("sfx_Briar_BriarR_hit_other", 1)
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.AoERadius))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(sp, "Damage", ctx.rank), "magic", true)
            BR.bleed(T, player, e)
            if e ~= prey then T.fear(e, sp.dv.FearDuration); T.slow(e, sp.dv.FleeSlowPercent, sp.dv.FearDuration) end
        end
    end
    if prey:Exists() and not prey:IsDead() then
        p.hunt = { rank = ctx.rank }
        local rs = T.calc(sp, "TotalResists", ctx.rank)
        T.buff("Hematomania", { armor = rs, mr = rs, ms = T.val(sp.dv.ExtraMoveSpeedPercent, ctx.rank), seconds = 9999 })
        p.hunt.fx = T.vfx("Briar_R_EyeGlow", { model = true })
        T.play("sfx_Briar_BriarR_buffactive_rampup", 0.8)
        BR.frenzyStart(T, player, math.max(1, T.rank("W")), prey)
    else
        T.vfxStop(p.rMark)
    end
end
function BR.huntEnd(T)
    local p = BR.p(T)
    if not p.hunt then return end
    T.vfxStop(p.hunt.fx); T.vfxStop(p.rMark)
    p.hunt = nil
    T.endBuff("Hematomania")
    T.play("sfx_Briar_BriarR_buffdeactive", 0.7)
end

local kit = T.define("briar", {
    base = { hp = 625, hpLvl = 95, regen = 0, regenLvl = 0, ad = 60, adLvl = 2.5, armor = 30, armorLvl = 4.5, mr = 32, mrLvl = 2.05, ms = 340, range = 125, as = 0.644, asLvl = 0.02, windupOffset = 0 },
    -- no mana: her abilities cost 5% of her current health (BR.pay)
    anims = {
        idle = "idle1_sway", run = "run_frenzyc", death = "death", runSpeed = 241.5,   -- the run clip's own speed (feet) x skin scale
        spawn = "windown",   -- played in the recall arrival beam
        len = {
            attack1 = 1.67, attack1_frenzy = 2.7, attack2 = 1.67, attack2_frenzy = 2.7,
            attack3 = 1.67, attack3_frenzy = 2.83, attack4 = 1.67, attack5 = 1.67,
            attack6 = 1.67, attack_torun2 = 2.03, channel = 1.83, crit = 1.67,
            crit_frenzy = 2.87, dance = 6.8, death = 4.93, frenzyexit_to_idle = 1.93,
            frenzyexit_to_runfast = 2, idle1_in1 = 2.87, idle1_in2 = 1.3, idle1_sway = 2.03,
            idle1_var1 = 2.37, idle2 = 5.23, idle_frenzy = 2.07, joke = 7.2,
            knockup = 1.03, knockup_frenzy = 1.03, laugh_enter = 2.03, laugh_loop = 1,
            recall = 8.7, run1 = 1.03, run1_in1 = 1.33, run1_in2 = 2.77,
            run_fast = 1.17, run_frenzy = 0.97, run_frenzy_in_1 = 0.8, run_frenzy_in_2 = 1.1,
            run_frenzy_in_3 = 0.8, run_frenzy_in_crit = 0.93, run_frenzyc = 2.97, run_homeguard = 3.27,
            spell1_ally = 0.5, spell1_ally_frenzy = 0.5, spell1_ally_toidle = 0.7, spell1_ally_torun = 0.8,
            spell1_enter = 0.5, spell1_exit = 0.8, spell1_frenzy = 0.47, spell1_frenzy_exit = 0.57,
            spell1_frenzy_short = 0.27, spell1_short = 0.33, spell2 = 0.53, spell2_attack = 2.03,
            spell2_frenzy = 0.53, spell2_to_frenzy = 2, spell2_to_idle = 1.17, spell3_blast_frenzy = 0.8,
            spell3_scream = 0.5, spell3_scream_frenzy = 0.8, spell3_toidle = 1.3, spell3_windup = 1,
            spell3_windup_frenzy = 1, spell4_cast_in = 1.1, spell4_dash_enter = 4.7, spell4_dash_exit = 0.7,
            spell4_exit_toidle = 0.97, spell4_exit_torun = 1.73, spell4_torun0 = 1.8, spell4_torun90l = 1.8,
            spell4_torun90r = 1.8, spell4_transform = 4.03, stunned = 1.37, stunned_frenzy = 1.37,
            taunt = 4.17, windown = 2.67,
        },
        impact = { attack1 = 9, attack2 = 9, attack3 = 9, attack4 = 9, attack5 = 9, attack6 = 9, attack1_frenzy = 9, attack2_frenzy = 9, attack3_frenzy = 9, crit_frenzy = 9 },   -- castFrame
    },
    attack = {
        anims = { "attack1", "attack2", "attack3", "attack4", "attack5", "attack6", "attack1_frenzy", "attack2_frenzy", "attack3_frenzy" }, crit = "crit_frenzy",
        snd = { "sfx_Briar_BriarBasicAttack", "sfx_Briar_BriarBasicAttack2", "sfx_Briar_BriarBasicAttack3", "sfx_Briar_BriarBasicAttack4", "sfx_Briar_BriarBasicAttack5", "sfx_Briar_BriarBasicAttack6", "sfx_Briar_BriarBasicAttackFrenzy", "sfx_Briar_BriarBasicAttackFrenzy2", "sfx_Briar_BriarBasicAttackFrenzy3" },
        hit = "Briar_Basic_Attack_Hit_01", critHit = "Base_BA_Frenzy_Tar_Crit",
    },
    greet = "vo_Briar_FirstEncounter3DGeneral",
    killVo = "vo_Briar_Kill3DGeneral",
    -- Crimson Curse: BR.bleed (attacks and abilities), BR.bleedTick, BR.heal; the health costs in onCast (BR.pay)
    passive = {
        name = "Crimson Curse",
        dv = { BleedDuration = 5, BleedTickRate = 0.5, HealPercent = 0.25, HealShieldPerMissingHPPercent = 0.4, CurrentHealthPercentCost = 0.05, BleedPercentAdd = 0.25, MaxBleedStacks = 5, PercentOfBleedHealedOnKill = 1.25 },
        calc = {
            BleedDamageOverDurationTooltip = function(T, v, c) return (T.byLevel(2, 10) + 0.1 * T.bonusAd()) * v("BleedDuration") end,
            BleedMaxDamageOverDurationTooltip = function(T, v, c) return (T.byLevel(2, 10) + 0.1 * T.bonusAd()) * v("BleedDuration") * 2 end,
            TotalHealPerMissingHPPercentTooltip = function(T, v, c) return (v("HealShieldPerMissingHPPercent") + 0.00025 * T.bonusHp()) * 100 end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Head Rush: a leap to the target; stun, and the shred as more damage from her (Isaac's monsters have no resists)
    Q = {
        name = "Head Rush", spell = "BriarQ",
        kind = "target",
        cd = { 13, 13, 12, 11, 10, 9, 8 }, cost = 0, cast = 0, anim = "spell1_enter", range = 475,
        snd = { cast = "sfx_Briar_BriarQ_OnCast", mis = false, hit = false },
        vo = "vo_Briar_BriarQ_cast3D", voChance = 0.4,
        dv = { BaseDamage = { 35, 60, 85, 110, 135, 160, 185 }, DashSpeedBase = 600, ExtraDashSpeedBasedOnDistance = 300, StunDuration = 0.85, ShredPercent = { 0.075, 0.1, 0.125, 0.15, 0.175, 0.2, 0.225 }, ShredDuration = 5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.6 * T.ap() + 0.8 * T.bonusAd() end,
        },
        fire = function(T, ctx)
            local sp, t, player = ctx.sp, ctx.target, ctx.player
            local d = math.min(1, t.Position:Distance(player.Position) / T.lu(sp.range))
            T.vfx("Briar_Q_Tell", { follow = t, height = T.midHeight(t) })
            T.dash(ctx, t.Position, sp.dv.DashSpeedBase + sp.dv.ExtraDashSpeedBasedOnDistance * d, { target = t,
                onEnd = function(T, c, pos)
                    if not t:Exists() or t:IsDead() then return end
                    local p = BR.p(T)
                    T.damage(player, t, T.calc(sp, "TotalDamage", c.rank), "physical", true)
                    T.stun(t, sp.dv.StunDuration)
                    BR.bleed(T, player, t)
                    local h = GetPtrHash(t)
                    if p.shred[h] then T.vfxStop(p.shred[h].fx) end
                    p.shred[h] = { e = t, left = T.frames(sp.dv.ShredDuration), pct = T.val(sp.dv.ShredPercent, c.rank),
                                   fx = T.vfx("Briar_Q_Shred", { follow = t, height = T.midHeight(t), track = sp.dv.ShredDuration }) }
                    T.vfx("Briar_Q_Tar", { follow = t, height = T.midHeight(t) })
                    T.play("sfx_Briar_BriarQ_hit_vfx", 0.9)
                    T.playAction("spell1_exit", 1, c.dir, true)
                    T.resetAttack()
                    if not p.frenzy then T.S.attackTarget = t end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Blood Frenzy / Snack Attack: BR.frenzyStart, BR.frenzyTick, BR.frenzyHit
    W = {
        name = "Blood Frenzy / Snack Attack", spell = "BriarW",
        kind = "custom",
        cd = { 14, 14, 13, 12, 11, 10, 10 }, cost = 0, cast = 0, anim = "spell2", range = 300,
        snd = { cast = "sfx_Briar_BriarW_OnCast", mis = false, hit = false },
        vo = "vo_Briar_BriarW_cast3D", voChance = 0.4,
        dv = { TauntRange = 1000, MinDashDistance = 75, MaxDashDistance = 300, MaxRangeOverWalls = 650, DashSpeed = 1200, BerserkDuration = 5, BerserkAS = { 0.45, 0.55, 0.65, 0.75, 0.85, 0.95, 1.05 }, BerserkMS = { 0.15, 0.24, 0.33, 0.42, 0.51, 0.6, 0.69 }, AttackBonusDamage = { -10, 5, 20, 35, 50, 65, 80 }, AttackPercentMissingHealth = 9, AttackHealPercent = { 0.2, 0.24, 0.28, 0.32, 0.36, 0.4, 0.44 }, MaxMonsterDamage = 400, AoEAttackRadius = 275, AoEAttackDamagePercent = { 0.5, 0.6, 0.7, 0.8, 0.9, 1, 1.1 }, MonsterAndMinionPercentMod = 0.1 },
        calc = {
            TotalAttackBonusDamage = function(T, v, c) return v("AttackBonusDamage") + 1.05 * T.totalAd() end,
            TotalAoEDamage = function(T, v, c) return v("AoEAttackDamagePercent") * T.totalAd() end,
            TotalAttackPercentMissingHealth = function(T, v, c) return v("AttackPercentMissingHealth") + 0.025 * T.bonusAd() end,
            AttackMaxHPHeal = function(T, v, c) return 0.05 * T.maxHp() end,
        },
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local d = math.max(T.lu(sp.dv.MinDashDistance), math.min(T.lu(sp.dv.MaxDashDistance), ctx.point:Distance(player.Position)))
            T.play("sfx_Briar_BriarW_cast_foley_jump", 0.7)
            T.dash(ctx, player.Position + ctx.dir * d, sp.dv.DashSpeed, {
                onEnd = function(T, c, pos)
                    for _, e in ipairs(T.enemiesNear(pos, T.lu(BR.W_RADIUS))) do
                        if not e.isGrid and T.validTarget(e) then BR.frenzyStart(T, player, c.rank); return end
                    end
                end })
        end,
        recast = function(T, rc, player, aim)
            local p = BR.p(T)
            if not p.frenzy then return false end
            T.state().s.W.recast = nil
            p.snack = T.frames(BR.SNACK_WINDOW)
            T.play("sfx_Briar_BriarWAttackSpell_buffactivate_self", 0.8)
            T.resetAttack()
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Chilling Scream: a locked 1 s charge, released by the recast or at full charge (BR.scream)
    E = {
        name = "Chilling Scream", spell = "BriarE",
        kind = "custom",
        cd = 16, cost = 0, cast = 0, anim = "spell3_windup",
        snd = { cast = "sfx_Briar_BriarE_OnCast", mis = false, hit = false },
        dv = { MaxBaseDamage = { 45, 80, 115, 150, 185, 220, 255 }, WallHitBaseDamage = { 65, 140, 215, 290, 365, 440, 515 }, MinMissileRange = 400, MaxMissileRange = 600, Width = 380, RectangleDistanceBehindCaster = 100, RectangleDistanceInFrontOfCaster = 10, RKnockupHeight = 2, RKnockupDuration = 0.5, RKnockTowardsSpeed = 1800, WallStunDuration = 1.5, KnockbackDistance = 575, SlowPercent = 0.8, SlowDuration = 0.5, DRPercent = 35, HealHPPercent = { 0.085, 0.1, 0.115, 0.13, 0.145, 0.16, 0.175 } },
        calc = {
            Damage = function(T, v, c) return v("MaxBaseDamage") + 1 * T.bonusAd() + 1 * T.ap() end,
            WallHitDamage = function(T, v, c) return v("WallHitBaseDamage") + 2.4 * T.bonusAd() + 2.4 * T.ap() end,
            PercentMaxHPHeal = function(T, v, c) return v("HealHPPercent") * T.maxHp() end,
        },
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            BR.frenzyEnd(T, true)
            local ticks = BR.E_CHARGE / BR.E_TICK
            T.buff("Chilling Scream", { dr = sp.dv.DRPercent / 100, seconds = BR.E_CHARGE + 0.1 })
            local fx = T.vfx("Briar_E_Mouth_Charge", { model = true, track = BR.E_CHARGE })
            T.play("sfx_Briar_BriarEMisStrong_cast_charge", 0.7)
            T.channel({ key = "E", seconds = BR.E_CHARGE, lock = true, anim = "spell3_windup", t = 0, wasDown = true,
                onTick = function(T, ch)
                    ch.t = ch.t + 1
                    if ch.t % T.frames(BR.E_TICK) == 0 then BR.heal(T, player, T.calc(sp, "PercentMaxHPHeal", ctx.rank) / ticks) end
                    local down = Input.IsButtonPressed(T.KEYS.E, player.ControllerIndex)
                    if down and not ch.wasDown and ch.t >= T.frames(BR.E_RECAST) then T.endChannel("release") end
                    ch.wasDown = down
                end,
                onEnd = function(T, ch, reason)
                    T.vfxStop(fx)
                    T.endBuff("Chilling Scream")
                    ctx.dir = T.dirTo(player.Position, T.mouse())
                    BR.scream(T, ctx, math.min(1, ch.t / ch.total))
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Certain Death: BR.rHit (the mark and the second cast), BR.rLand, then Blood Frenzy on the prey
    R = {
        name = "Certain Death", spell = "BriarR",
        kind = "custom",
        cd = { 120, 120, 100, 80, 70, 70, 70 }, cost = 0, cast = 1, anim = "spell4_cast_in", range = 12000, speed = 2000,
        snd = { cast = "sfx_Briar_BriarR_OnCast", mis = false, hit = false },
        vfx = { cast = "Briar_R_cas" },
        vo = "vo_Briar_BriarR_cast3D", voChance = 0.6,
        dv = { BaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, HuntDuration = 25000, FearDuration = 1.5, FleeSlowPercent = 0.35, AoERadius = 575, MinDashSpeed = 2500, MaxDashSpeed = 5000, IdealDashTime = 0.5, LifestealPercent = { 0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35 }, ResistADRatio = 0.2, ExtraMoveSpeedPercent = { 0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6 } },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 1.3 * T.ap() end,
            TotalResists = function(T, v, c) return v("ResistADRatio") * T.totalAd() end,
        },
        canCast = function(T, ctx) return BR.p(T).hunt == nil end,
        fire = function(T, ctx)
            local sp = ctx.sp
            T.play("sfx_Briar_BriarR_OnMissileLaunch", 0.8)
            local m = T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = sp.speed, width = 160, height = 40, vfx = "Briar_R_Mis",
                onArrive = function(T, c, t) BR.rHit(T, c, t) end })
            m.onEnd = function(T, c, pos) T.vfx("Briar_R_Mis_Expire", { pos = pos }) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { bleeds = {}, shred = {} } end,
        newRoom = function(T)
            local p = BR.p(T)
            BR.frenzyEnd(T, true)
            BR.huntEnd(T)
            for _, b in pairs(p.bleeds) do T.vfxStop(b.fx) end
            p.bleeds, p.shred = {}, {}
        end,
        onCast = function(T, ctx) BR.pay(T) end,
        -- Head Rush's shred: Isaac's monsters have no Armor or Magic Resist, so it's the damage she'd gain
        dealing = function(T, e, dmg, kind, isAuto)
            if kind == "true" or e.isGrid then return end
            local s = BR.p(T).shred[GetPtrHash(e)]
            if s then return dmg / (1 - s.pct) end
        end,
        attackAnim = function(T, n, player, t)
            local p = BR.p(T)
            if p.frenzy then
                if T.state().autoCrit then return "crit_frenzy", "sfx_Briar_BriarCritAttackFrenzy" end
                local i = n % 3
                return ({ "attack1_frenzy", "attack2_frenzy", "attack3_frenzy" })[i + 1],
                       ({ "sfx_Briar_BriarBasicAttackFrenzy", "sfx_Briar_BriarBasicAttackFrenzy2", "sfx_Briar_BriarBasicAttackFrenzy3" })[i + 1]
            end
            if T.state().autoCrit then return "crit", "sfx_Briar_BriarCritAttack" end
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            if t.isGrid or not T.validTarget(t) then return end
            local p = BR.p(T)
            BR.bleed(T, player, t)
            if p.frenzy then BR.frenzyHit(T, player, t, dealt) end
            if p.hunt and dealt then BR.heal(T, player, T.val(D.R.dv.LifestealPercent, p.hunt.rank) * dealt) end
        end,
        range = function(T, player, r)
            local K = T.state()
            if K and K.p.snack then return r + BR.SNACK_RANGE end
        end,
        locomotion = function(T, moving)
            local K = T.state()
            if K and K.p.frenzy then return moving and "run_frenzy" or "idle_frenzy", D.anims.runSpeed end
        end,
        tick = function(T, player)
            BR.bleedTick(T, player)
            BR.frenzyTick(T, player)
        end,
    },
}) D = kit.def
