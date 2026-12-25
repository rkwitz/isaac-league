-- Yone. Numbers from ../reference/league/yone (scripts/champ_info.py yone), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local YO = {}
YO.Q_W = 40                                -- Width 80, centre to edge
YO.Q_STACKS = 2
YO.Q3_W = 80                               -- YoneQ3Missile width
YO.W_RANGE, YO.W_ANGLE = 600, 80           -- wiki: the cleave reaches 600 (castRange 700 is where it can be aimed)
YO.R_HALF = 112                            -- Width 225, centre to edge
YO.R_SPEED = 3000                          -- how fast he crosses the path (RKnockTowardsSpeed)

function YO.p(T) return T.state().p end

-- Mortal Steel and Spirit Cleave get faster with bonus attack speed (not with ability haste in League)
function YO.asCut(T, per, max) return math.min(max, per * T.bonusAs()) end

-- Steel and Spirit: every second attack is half magic (dealing splits it; onAutoHit deals the magic half)
-- Q stacks: a hit gives one (BuffDuration); at Q_STACKS the next cast is the dash
function YO.stack(T)
    local p = YO.p(T)
    p.qStacks = math.min(YO.Q_STACKS, p.qStacks + 1)
    p.qLeft = T.frames(D.Q.dv.BuffDuration)
    if p.qStacks >= YO.Q_STACKS and not p.qFx then
        p.qFx = T.vfx("Yone_Q3_Ready_Buf", { model = true, track = D.Q.dv.BuffDuration })
        T.vfx("Yone_Q3_Ready_Ring", { model = true })
        T.play("sfx_Yone_YoneQ3Ready_OnBuffActivate", 0.7)
    end
end
function YO.clearStacks(T)
    local p = YO.p(T)
    T.vfxStop(p.qFx)
    p.qStacks, p.qLeft, p.qFx = 0, 0, nil
end
function YO.qDamage(T, rank)
    local crit = math.random() < T.crit()
    return T.calc(D.Q, crit and "TotalDamageCrit" or "QDamage", rank) * (crit and D.passive.dv.CritDamageMod or 1), crit
end
function YO.stab(T, ctx)
    local player = ctx.player
    local dmg, crit = YO.qDamage(T, ctx.rank)
    T.play("sfx_Yone_YoneQ_OnCast", 0.9)
    T.vfx("Yone_Q1_Slash", { pos = player.Position, dir = ctx.dir })
    local hit = false
    for _, e in ipairs(T.inLine(player.Position, ctx.dir, T.lu(D.Q.range), T.lu(YO.Q_W))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, dmg, "physical", true)
            YO.mark(T, e, dmg)
            T.vfx("Yone_Q1_Tar", { follow = e, height = T.midHeight(e) })
            hit = true
        end
    end
    if hit then T.play("sfx_Yone_YoneQ_hit", 0.9); YO.stack(T) end
end
-- the third: a Q3DashSpeed dash of Q3MaxDistance; everything on the way is struck and Knocked Up
function YO.q3(T, ctx)
    local player, sp = ctx.player, D.Q
    YO.clearStacks(T)
    local dmg = T.calc(sp, "QDamage", ctx.rank)
    T.play("sfx_Yone_YoneQ3_OnCast", 0.9)
    T.vo("vo_Yone_YoneQ3_cast3D", 0.8)
    T.vfx("Yone_Q3_Slash", { pos = player.Position, dir = ctx.dir })
    T.vfx("Yone_Q3_Dash_Mis_Secondary", { pos = player.Position, dir = ctx.dir, track = 0.4 })
    local to = Game():GetRoom():GetClampedPosition(player.Position + ctx.dir * T.lu(sp.dv.Q3MaxDistance), 10)
    ctx.hits = {}
    T.dash(ctx, to, sp.dv.Q3DashSpeed, { hitPath = true, width = YO.Q3_W, spec = { onHit = function(T, c, e)
        if e.isGrid or not T.validTarget(e) then return end
        T.damage(player, e, dmg, "physical", true)
        YO.mark(T, e, dmg)
        T.knockUp(e, sp.dv.Q3KnockupDuration)
        T.vfx("Yone_Q3_Tar", { follow = e, height = T.midHeight(e) })
        T.vfx("Yone_Q3_Knockup", { follow = e, track = sp.dv.Q3KnockupDuration })
        T.play("sfx_Yone_YoneQ3_hit", 0.8)
    end } })
    T.playAction("yone_spell1c_dash", 1, ctx.dir, true)
end

-- Spirit Cleave: half physical, half magic, each BaseDamage/2 + MaxHealthDamage/2 of max health; a Shield if it hits,
-- more for each champion (the first adds FirstChampShieldMultiplier, the rest SecondChampShieldMultiplier)
function YO.cleave(T, ctx)
    local player, sp = ctx.player, D.W
    T.play("sfx_Yone_YoneW_OnCast", 0.9)
    T.vfx("Yone_W_Slash", { pos = player.Position, dir = ctx.dir })
    local base = T.val(sp.dv.BaseDamage, ctx.rank) / 2
    local frac = T.val(sp.dv.MaxHealthDamage, ctx.rank) / 2
    local hit, champs = false, 0
    for _, e in ipairs(T.inCone(player.Position, ctx.dir, YO.W_RANGE, YO.W_ANGLE)) do
        if not e.isGrid and T.validTarget(e) then
            local a = T.damage(player, e, base, "physical", true) + T.maxHpDamage(player, e, frac, "physical")
            local b = T.damage(player, e, base, "magic", true) + T.maxHpDamage(player, e, frac, "magic")
            YO.mark(T, e, (a or 0) + (b or 0))
            T.vfx("Yone_W_Tar", { follow = e, height = T.midHeight(e) })
            hit = true
            if T.isChampion(e) then champs = champs + 1 end
        end
    end
    if not hit then return end
    T.play("sfx_Yone_YoneW_hit", 0.8)
    local mult = 1
    if champs >= 1 then mult = mult + sp.dv.FirstChampShieldMultiplier + (champs - 1) * sp.dv.SecondChampShieldMultiplier end
    T.shield(T.calc(sp, "WShield", ctx.rank) * mult, sp.dv.ShieldDuration)
    local p = YO.p(T)
    T.vfxStop(p.wFx)
    p.wFx = T.vfx("Yone_W_Shield", { model = true, track = sp.dv.ShieldDuration })
end

-- Soul Unbound: his body stays; his spirit dashes EDashRange and speeds up from StartingMS to MovementSpeed; when it
-- ends he snaps back and repeats DeathmarkPercent of the damage he dealt champions (Isaac's champions and bosses)
function YO.mark(T, e, dmg)
    local s = YO.p(T).spirit
    if not s or not dmg or dmg <= 0 or not T.isChampion(e) then return end
    local h = GetPtrHash(e)
    local m = s.marks[h]
    if not m then
        m = { e = e, dmg = 0, fx = T.vfx("Yone_E_Mark", { follow = e, height = T.midHeight(e), track = s.left / 30 + 0.5 }) }
        s.marks[h] = m
        T.play("sfx_Yone_YoneE_mark_buffactivate", 0.6)
    end
    m.dmg = m.dmg + dmg
end
function YO.spiritStart(T, ctx)
    local p, sp, player = YO.p(T), D.E, ctx.player
    p.spirit = { body = player.Position, left = T.frames(sp.dv.ReturnTimer), total = T.frames(sp.dv.ReturnTimer), t = 0, rank = ctx.rank,
        marks = {}, beam = T.vfx("Yone_E_Beam", { pos = player.Position, targetPos = player.Position, track = 1 }),
        avatar = T.vfx("Yone_E_Demon_Avatar", { model = true, track = sp.dv.ReturnTimer }) }
    T.vfx("Yone_E_Sheath", { pos = player.Position, track = sp.dv.ReturnTimer })
    T.play("sfx_Yone_YoneE_cast", 0.9)
    T.play("sfx_Yone_YoneE_beam_buffactivate", 0.6)
    T.state().s.E.recast = { left = T.frames(sp.dv.ReturnTimer) + 2 }
    T.dash(ctx, T.clamp(player.Position, ctx.aim, sp.dv.EDashRange), sp.dv.EDashSpeed)
    T.vfx("Yone_E_Dash", { model = true, track = 0.3 })
end
function YO.spiritTick(T, player)
    local p, sp = YO.p(T), D.E
    local s = p.spirit
    if not s then return end
    s.t, s.left = s.t + 1, s.left - 1
    T.aimVfx(s.beam, player.Position)
    T.keepVfx(s.beam, 0.1)
    local f = s.t / s.total
    T.buff("SoulUnbound", { ms = sp.dv.StartingMS + (sp.dv.MovementSpeed - sp.dv.StartingMS) * f, seconds = 0.1 })
    if s.left == T.frames(1) then T.play("sfx_Yone_YoneE_warning_cast", 0.7) end
    if s.left <= 0 then YO.spiritEnd(T, player) end
end
function YO.spiritEnd(T, player)
    local p, sp = YO.p(T), D.E
    local s = p.spirit
    if not s then return end
    p.spirit = nil
    T.state().s.E.recast = nil
    T.vfxStop(s.beam)
    T.vfxStop(s.avatar)
    T.endBuff("SoulUnbound")
    player.Position, player.Velocity = s.body, Vector(0, 0)
    T.stopMoving()
    T.play("sfx_Yone_YoneE_return_cast", 0.9)
    T.play("sfx_Yone_YoneE_sheath", 0.7)
    T.playAction("yone_spell3_end1", 1, nil, true)
    local pct = T.val(sp.dv.DeathmarkPercent, s.rank)
    for _, m in pairs(s.marks) do
        T.vfxStop(m.fx)
        if T.validTarget(m.e) then
            T.damage(player, m.e, m.dmg * pct, "true", true)
            T.vfx("Yone_E_Mark_Execute", { follow = m.e, height = T.midHeight(m.e) })
            T.play("sfx_Yone_YoneE_hit", 0.8)
        end
    end
end

-- Fate Sealed: everything in a Range x Width path takes Damage/2 physical + Damage/2 magic and is Knocked Up toward
-- where he lands: behind the last champion hit (BlinkDistanceBehindTarget), else the end of the path
function YO.seal(T, ctx)
    local player, sp = ctx.player, D.R
    local from, dir = player.Position, ctx.dir
    local len = T.lu(sp.range)
    local hits = T.inLine(from, dir, len, T.lu(YO.R_HALF))
    local last, lastD = nil, -1
    for _, e in ipairs(hits) do
        if not e.isGrid and T.isChampion(e) and T.validTarget(e) then
            local d = (e.Position - from):Dot(dir)
            if d > lastD then last, lastD = e, d end
        end
    end
    local to = last and (from + dir * (lastD + T.lu(sp.dv.BlinkDistanceBehindTarget))) or (from + dir * len)
    to = Game():GetRoom():GetClampedPosition(to, 10)
    local half = T.calc(sp, "TooltipDamage", ctx.rank)
    T.play("sfx_Yone_YoneR_cast_dash", 0.9)
    T.vfx("Yone_R_Dash_Mis", { pos = from, dir = dir, track = 0.4 })
    T.vfx("Yone_R_Cas_Residual", { pos = from, dir = dir })
    for _, e in ipairs(hits) do
        if not e.isGrid and T.validTarget(e) then
            local a = T.damage(player, e, half, "physical", true)
            local b = T.damage(player, e, half, "magic", true)
            YO.mark(T, e, (a or 0) + (b or 0))
            T.knockUp(e, sp.dv.RKnockupDuration)
            if not e:IsBoss() then T.pull(e, to, e.Position:Distance(to) / T.lu(1) * sp.dv.RKnockTowardsDampener) end
            T.vfx("Yone_R_Tar_Initial", { follow = e, height = T.midHeight(e) })
            T.vfx("Yone_R_tar_Knockback", { follow = e, track = sp.dv.RKnockupDuration })
        end
    end
    if #hits > 0 then T.play("sfx_Yone_YoneR_hit_initial", 0.9) end
    T.dash(ctx, to, YO.R_SPEED)
    T.playAction("yone_spell4_out_notmoving", 1, dir, true)
end

local kit = T.define("yone", {
    base = { hp = 620, hpLvl = 105, regen = 7.5, regenLvl = 0.75, ad = 62, adLvl = 2, armor = 33, armorLvl = 4.6, mr = 32, mrLvl = 2.05, ms = 345, range = 175, as = 0.625, asLvl = 0.035, windupOffset = -0.08 },
    -- no resource (League's resource type 11: none)
    anims = {
        idle = "yone_idle01", run = "yone_walk01", death = "yone_death01", runSpeed = 272.6,   -- the run clip's own speed (feet) x skin scale
        spawn = "yone_respawn01",   -- played in the recall arrival beam
        len = {
            dusk_spell3_dash = 0.1, yone_attack01 = 0.37, yone_attack01_toidle01 = 4.67, yone_attack01_towalk01 = 2.63,
            yone_attack02 = 0.37, yone_attack02_toidle01 = 4.67, yone_attack02_towalk01 = 2.63, yone_attack03 = 0.37,
            yone_attack03_toidle01 = 4.67, yone_attack03_towalk01 = 2.63, yone_attack04 = 0.37, yone_attack04_toidle01 = 2.2,
            yone_attack04_towalk01 = 2.63, yone_attacks_fast01 = 0.37, yone_attacks_fast01_toidle = 1.67, yone_attacks_fast01_torun = 1.67,
            yone_attacks_fast02 = 0.37, yone_attacks_fast02_toidle = 1.67, yone_attacks_fast02_torun = 1.67, yone_attacks_fast03 = 0.37,
            yone_attacks_fast03_toidle = 1.67, yone_attacks_fast03_torun = 1.67, yone_attacks_fast04 = 0.37, yone_attacks_fast04_toidle = 1.67,
            yone_attacks_fast04_torun = 1.67, yone_attacks_fast_toidle = 0.8, yone_channel_in = 1.37, yone_channel_loop = 1.37,
            yone_dance_in = 3.13, yone_dance_loop = 9.1, yone_death01 = 1.6, yone_homeguard01 = 2.03,
            yone_homeguard01_in = 1.03, yone_homeguard01_toidle01 = 2.1, yone_homeguard_towalk01 = 1.3, yone_idle01 = 3,
            yone_idle01_torun01 = 1, yone_idle01_tosheath = 6.37, yone_idle01_tosheath_loop = 3.37, yone_idlesheathed_torun01 = 1.03,
            yone_joke = 8.87, yone_joke_loop = 7.7, yone_laugh = 1.8, yone_laugh_loop = 3.37,
            yone_recall = 9.37, yone_recall_winddown = 3.6, yone_respawn01 = 4.37, yone_run01 = 0.83,
            yone_run01_toidle = 0.83, yone_spell1_a_01 = 0.27, yone_spell1_a_02 = 0.73, yone_spell1a_towalk01 = 1.3,
            yone_spell1c_dash = 0.5, yone_spell1c_in = 0.43, yone_spell1c_out = 0.1, yone_spell1c_toidle = 2.6,
            ["yone_spell1c_towalk_-90"] = 2.6, yone_spell1c_towalk_0 = 2.6, yone_spell1c_towalk_90 = 2.6, yone_spell2 = 0.53,
            yone_spell2_toidle = 1.5, yone_spell2_towalk = 2.53, yone_spell3_bodyin = 0.77, yone_spell3_bodyloop = 2.03,
            yone_spell3_end1 = 0.1, yone_spell3_end2 = 1.2, yone_spell3_out = 0.2, yone_spell3_out_toidle = 1.43,
            yone_spell3_spiritin = 0.2, yone_spell3_spiritin_toidle = 3.37, yone_spell4_in = 1.7, yone_spell4_out_moving = 0.7,
            yone_spell4_out_notmoving = 0.3, yone_spell4_out_toidle = 9.2, yone_spell4_towalk = 1.9, yone_taunt = 2.67,
            yone_taunt_loop = 3.37, yone_walk01 = 1.3, yone_walk01_toidle_var01 = 0.83, ["yone_walk01_turn_-90"] = 0.47,
            yone_walk01_turn_0 = 0.47, yone_walk01_turn_90 = 0.47,
        },
        impact = { yone_attack01 = 8, yone_attack02 = 8, yone_attack03 = 8, yone_attack04 = 8 },   -- castFrame
    },
    attack = {
        anims = { "yone_attack01", "yone_attack02", "yone_attack03", "yone_attack04" },   -- hooks.attackAnim picks them
        snd = { "sfx_Yone_YoneBasicAttack", "sfx_Yone_YoneBasicAttack2", "sfx_Yone_YoneBasicAttack3", "sfx_Yone_YoneBasicAttack4" },
        hit = "Yone_BA_Tar_01", critHit = "{60a4d2d4}",
    },
    greet = "vo_Yone_FirstEncounter3DGeneral",
    killVo = "vo_Yone_Kill3DGeneral",
    -- Way of the Hunter: every second attack half magic (dealing / onAutoHit); crit chance doubled at CritDamageMod,
    -- AD for crit chance over 100% (critBonus / adBonus)
    passive = {
        name = "Way of the Hunter",
        dv = { MagicDamageSplit = 0.5, YoneCritToAD = 50, CritChanceMultiplier = 1, CritDamageMod = 0.95 },
        calc = {
            CurrentCritDamage = function(T, v, c) return v("CritDamageMod") * (1 + T.critDamage()) end,
        },
        pct = { CurrentCritDamage = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    Q = {
        name = "Mortal Steel", spell = "YoneQ",
        kind = "custom",
        cd = 4, cast = 0.35, anim = "yone_spell1_a_01", range = 450,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Yone_YoneQ_cast3D",
        dv = { BaseDamage = { 0, 25, 50, 75, 100, 125, 150 }, ADRatio = 1.05, Width = 80, BuffDuration = 6, Q3MaxDistance = 450, Q3MinDistance = 450, Q3DashSpeed = 1500, Q3AoESize = 100, QAttackSpeedCDPercent = 0.6, QAttackSpeedCDMax = 0.6667, QAttackSpeedCastReductionPercent = 0.4167, QAttackSpeedCastReductionMax = 0.5, QBaseCastTime = 0.35, Q3KnockupHeight = 0.5, Q3KnockupDuration = 0.75 },
        calc = {
            QDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.totalAd() end,
            TotalDamageCrit = function(T, v, c) return v("BaseDamage") + (v("ADRatio") * (1 + T.critDamage())) * T.totalAd() end,
        },
        -- bonus attack speed cuts the cast time and cooldown (QAttackSpeedCastReduction..., QAttackSpeedCD...)
        canCast = function(T, ctx)
            local dv, p = ctx.sp.dv, YO.p(T)
            ctx.sp.cast = dv.QBaseCastTime * (1 - YO.asCut(T, dv.QAttackSpeedCastReductionPercent, dv.QAttackSpeedCastReductionMax))
            ctx.sp.anim = p.qStacks >= YO.Q_STACKS and "yone_spell1c_in" or (p.alt and "yone_spell1_a_02" or "yone_spell1_a_01")
            p.alt = not p.alt
            return true
        end,
        fire = function(T, ctx)
            local dv = ctx.sp.dv
            T.state().s.Q.cd = T.frames(4 * (1 - YO.asCut(T, dv.QAttackSpeedCDPercent, dv.QAttackSpeedCDMax)))
            if YO.p(T).qStacks >= YO.Q_STACKS then YO.q3(T, ctx) else YO.stab(T, ctx) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    W = {
        name = "Spirit Cleave", spell = "YoneW",
        kind = "custom",
        cd = 14, cast = 0.5, anim = "yone_spell2", range = 700,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Yone_YoneW_cast3D",
        dv = { BaseDamage = { 0, 10, 20, 30, 40, 50, 60 }, MinionMod = 0.25, HealthStealMultiplier = 1, ConeWidth = 40, WAttackSpeedCDPercent = 0.6, WAttackSpeedCDMax = 0.5714, WAttackSpeedCastReductionPercent = 0.4167, WAttackSpeedCastReductionMax = 0.5, WBaseCastTime = 0.5, WCritMultiplier = 0.8, MaxHealthDamage = { 0.07, 0.08, 0.09, 0.1, 0.11, 0.12, 0.13 }, BaseShield = { 0, 10, 20, 30, 40, 50, 60 }, FirstChampShieldMultiplier = 1, SecondChampShieldMultiplier = 0.5, ShieldDuration = 1.5, ShieldbADRatio = 0.65 },
        calc = {
            WDamage = function(T, v, c) return v("BaseDamage") + 1 * T.totalAd() end,
            WShield = function(T, v, c) return T.byLevel(40, 90) + v("ShieldBADRatio") * T.bonusAd() end,
        },
        canCast = function(T, ctx)
            local dv = ctx.sp.dv
            ctx.sp.cast = dv.WBaseCastTime * (1 - YO.asCut(T, dv.WAttackSpeedCastReductionPercent, dv.WAttackSpeedCastReductionMax))
            return true
        end,
        fire = function(T, ctx)
            local dv = ctx.sp.dv
            T.state().s.W.cd = T.frames(14 * (1 - YO.asCut(T, dv.WAttackSpeedCDPercent, dv.WAttackSpeedCDMax)))
            YO.cleave(T, ctx)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    E = {
        name = "Soul Unbound", spell = "YoneE",
        kind = "custom",
        cd = { 22, 22, 19, 16, 13, 10, 10 }, cast = 0, anim = "yone_spell3_spiritin",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Yone_YoneE_cast3D",
        dv = { ReturnTimer = 5, MovementSpeed = 0.3, DeathmarkBase = { 5, 20, 35, 50, 65, 80, 95 }, DeathmarkPercent = { 0.225, 0.25, 0.275, 0.3, 0.325, 0.35, 0.375 }, RecastLockout = 0.5, EDashRange = 300, EDashSpeed = 1200, OnHitIncrease = 0.25, StartingMS = 0.1, MissingHealthPercent = { 0.225, 0.25, 0.275, 0.3, 0.325, 0.35, 0.375 } },
        fire = function(T, ctx) YO.spiritStart(T, ctx) end,
        recast = function(T, rc, player, aim)
            local s = YO.p(T).spirit
            if not s or s.t < T.frames(D.E.dv.RecastLockout) then return false end
            YO.spiritEnd(T, player)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    R = {
        name = "Fate Sealed", spell = "YoneR",
        kind = "custom",
        cd = { 120, 120, 100, 80, 80, 80, 80 }, cast = 0.75, anim = "yone_spell4_in", range = 1000, width = YO.R_HALF,
        snd = { cast = false, mis = false, hit = false },
        vfx = { cast = "Yone_R_Cas_Warning" },
        vo = "vo_Yone_YoneR_cast3D", voChance = 1,
        dv = { BaseDamage = { 0, 200, 400, 600, 800, 1000, 1200 }, ADRatio = 0.8, BlinkDistanceBehindTarget = 200, Width = 225, RKnockupHeight = 0.5, RKnockupDuration = 0.75, RKnockTowardsSpeed = 3000, RKnockTowardsDampener = 0.8 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() end,
            TooltipDamage = function(T, v, c) return (c("Damage")) * (0.5) end,
        },
        fire = function(T, ctx) YO.seal(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { qStacks = 0, qLeft = 0, n = 0 } end,
        onCast = function(T, ctx)
            if ctx.key == "R" then T.play("sfx_Yone_YoneR_OnCast", 0.9) end
        end,
        attackAnim = function(T, n, player, t)
            local p = YO.p(T)
            p.n = n
            p.split = n % 2 == 1
            local i = n % 4 + 1
            return ({ "yone_attack01", "yone_attack02", "yone_attack03", "yone_attack04" })[i],
                ({ "sfx_Yone_YoneBasicAttack", "sfx_Yone_YoneBasicAttack2", "sfx_Yone_YoneBasicAttack3", "sfx_Yone_YoneBasicAttack4" })[i]
        end,
        critBonus = function(T) return T.itemCrit() * D.passive.dv.CritChanceMultiplier end,
        adBonus = function(T) return math.max(0, 2 * T.itemCrit() - 1) * 100 * D.passive.dv.YoneCritToAD / 100 end,
        -- crits at CritDamageMod; the second blade's attacks are half magic
        dealing = function(T, e, dmg, kind, isAuto)
            local p = YO.p(T)
            if not isAuto or p.inSplit then YO.mark(T, e, dmg); return dmg end
            if T.state().autoCrit then dmg = dmg * D.passive.dv.CritDamageMod end
            if p.split then
                p.splitDmg = dmg * D.passive.dv.MagicDamageSplit
                dmg = dmg - p.splitDmg
            end
            YO.mark(T, e, dmg)
            return dmg
        end,
        onAutoHit = function(T, player, t)
            local p = YO.p(T)
            if p.splitDmg and not t.isGrid and T.validTarget(t) then
                p.inSplit = true
                T.damage(player, t, p.splitDmg, "magic", false)
                p.inSplit = false
            end
            p.splitDmg = nil
        end,
        autoHitVfx = function(T, crit) return YO.p(T).split and "Yone_BA_Tar_02" or "Yone_BA_Tar_01" end,
        slotText = function(T, key) if key == "Q" then local n = YO.p(T).qStacks; if n > 0 then return tostring(n) end end end,
        tick = function(T, player)
            local p = YO.p(T)
            if p.qLeft > 0 then p.qLeft = p.qLeft - 1; if p.qLeft <= 0 then YO.clearStacks(T) end end
            YO.spiritTick(T, player)
        end,
        newRoom = function(T)
            local p = YO.p(T)
            p.qFx, p.wFx = nil, nil
            if p.spirit then p.spirit = nil; T.state().s.E.recast = nil; T.endBuff("SoulUnbound") end
        end,
    },
}) D = kit.def
