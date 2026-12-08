-- Wukong. Numbers from ../reference/league/monkeyking (scripts/champ_info.py monkeyking), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local WK = {}
WK.W_DASH = 300                      -- the bins' RangeClamp (MinRange 100)
WK.CLONE_IMPACT = 9.5 / 30           -- his second attack's castFrame
WK.E_OFFSET = 75                     -- he lands this far short of the target
WK.R_RADIUS = 315                    -- the wiki's Cyclone radius
WK.R_RANGE_CUT = 125                 -- the wiki: spinning, his (and the clone's) attack range drops by 125

function WK.p(T) return T.state().p end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- Stone Skin: armor and max-health regen, doubled per stack; hits by him or his clone add a stack for 5 s, and
-- stacks then drop one a second
function WK.stack(T)
    local p, sp = WK.p(T), D.passive
    if p.stacks == 0 then T.vfx("MonkeyKing_P_Shield_Activate", { model = true }) end
    p.stacks = math.min(sp.dv.MaxStacks, p.stacks + 1)
    p.stackLeft = T.frames(sp.dv.StackDuration)
end
function WK.passiveTick(T, player)
    local p, sp = WK.p(T), D.passive
    if p.stacks > 0 then
        p.stackLeft = p.stackLeft - 1
        if p.stackLeft <= 0 then
            p.stacks = p.stacks - 1
            p.stackLeft = T.frames(sp.dv.FallOffRate)
            if p.stacks == 0 then T.vfx("MonkeyKing_P_shield_break", { model = true }) end
        end
    end
    local mult = 1 + p.stacks * sp.dv.StackMultiplier
    T.buff("stoneskin", { armor = T.calc(sp, "BonusArmor", 1) * mult, seconds = 0.1 })
    if T.H.hp < T.maxHp(player) then T.heal(player, T.maxHp(player) * sp.dv.HealthPercentPer5 * mult / 5 / T.FPS) end
end

-- a hit by him or the clone: Stone Skin, and Crushing Blow's cooldown drops
function WK.onHit(T, e)
    if e.isGrid then return end
    WK.p(T).lastTarget = e
    WK.stack(T)
    local st = T.state().s.Q
    if st.cd > 0 then st.cd = math.max(0, st.cd - T.frames(D.Q.dv.CooldownDecrease)) end
end

-- Warrior Trickster: a 300 dash and a second of invisibility (enemies lose him: Isaac's confusion); a stationary
-- clone stays 4 s, attacking what he has been hitting for CloneDamageMod of his damage and mimicking Cyclone
function WK.trickster(T, ctx)
    local p, sp, r, player = WK.p(T), ctx.sp, ctx.rank, ctx.player
    local from = player.Position
    local d = ctx.aim - from
    local len = math.max(T.lu(sp.dv.MinRange), math.min(T.lu(WK.W_DASH), d:Length()))
    local dir = d:Length() > 1 and d:Normalized() or ctx.dir
    WK.cloneEnd(T)
    p.invis = T.frames(sp.dv.StealthDuration)
    T.vfx("MonkeyKing_W_cas_ally_01", { pos = from })
    T.play("sfx_MonkeyKing_MonkeyKingW_cast", 0.8)
    T.dash(ctx, T.room():GetClampedPosition(from + dir * len, player.Size), sp.dv.DashSpeed)
    local mod = T.val(sp.dv.CloneDamageMod, r)
    local clone
    clone = T.pet({ model = "monkeyking", pos = from, seconds = sp.dv.CloneDuration, fixed = true, range = D.base.range, impact = WK.CLONE_IMPACT,
        anims = { idle = "monkeyking_idle1", run = "monkeyking_run", attacks = { "monkeyking_attack1_60fps", "monkeyking_attack2" },
                  death = "monkeyking_idle1", dormant = "monkeyking_spell4_60fps" },
        lens = { monkeyking_attack1_60fps = 2.03, monkeyking_attack2 = 1.2, monkeyking_idle1 = 0.1, monkeyking_spell4_60fps = 0.63 },
        as = function(T, pet) return 1 / T.attackSeconds(player) end,
        snd = function(T, pet) return pet.n % 2 == 0 and "sfx_MonkeyKing_MonkeyKingBasicAttack2_OnCast" or "sfx_MonkeyKing_MonkeyKingBasicAttack_OnCast" end,
        onHit = function(T, pet, e)
            local dmg = T.totalAd()
            if pet.q then
                pet.q = nil
                dmg = dmg + T.calc(D.Q, "TotalDamage", T.rank("Q"))
                T.vfx("MonkeyKing_Q_Tar_01", { follow = e, height = T.midHeight(e) })
                T.play("sfx_MonkeyKing_MonkeyKingQAttack_OnHit", 0.6)
            else
                T.vfx("MonkeyKing_BA_tar_02", { follow = e, height = T.midHeight(e) })
            end
            T.damage(player, e, dmg * mod, "physical")
            WK.onHit(T, e)
        end,
        onEnd = function(T, pet)
            T.vfx("MonkeyKing_W_death_ally_01", { pos = pet.pos })
            T.play("sfx_MonkeyKing_MonkeyKingW_deactivate", 0.6)
            if WK.p(T).clone == pet then WK.p(T).clone = nil end
        end })
    clone.yaw, clone.mod = math.atan(dir.X, dir.Y), mod
    T.petVfx(clone, "MonkeyKing_W_copy_01", sp.dv.CloneDuration)
    p.clone = clone
end
function WK.cloneEnd(T)
    local c = WK.p(T).clone
    if c and not c.dying and not c.gone then T.petEnd(c) end
end
function WK.cloneTick(T, player)
    local p = WK.p(T)
    local c = p.clone
    if not c or c.gone or c.dying then p.clone = nil; return end
    -- it goes for what he last hit, when that is in reach
    if alive(p.lastTarget) and T.validTarget(p.lastTarget) then c.order = p.lastTarget end
    c.dormant = c.spin ~= nil
    if c.spin then WK.spinTick(T, player, c.spin, c.pos, c.mod) end
end

-- Crushing Blow: the next attack reaches further and hits harder (the clone's too)
function WK.crushing(T, ctx)
    local c = WK.p(T).clone
    if c and not c.dying then c.q = true end
    T.vfx("MonkeyKing_Q_Buf_A", { model = true, track = ctx.sp.dv.BuffDuration })
end

-- Nimbus Strike: he dashes to an enemy while cloud clones strike up to ExtraTargets others nearby; attack speed after
function WK.nimbus(T, ctx)
    local sp, r, player = ctx.sp, ctx.rank, ctx.player
    local t = ctx.target
    if not t then return end
    local others = {}
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.ExtraTargetRange))) do
        if not e.isGrid and GetPtrHash(e) ~= GetPtrHash(t) then others[#others + 1] = e end
    end
    table.sort(others, function(a, b) return a.Position:Distance(t.Position) < b.Position:Distance(t.Position) end)
    local function strike(e)
        T.damage(player, e, T.calc(sp, "TotalDamage", r), "magic")
        T.vfx("MonkeyKing_E_tar_01", { follow = e, height = T.midHeight(e) })
        T.play("sfx_MonkeyKing_MonkeyKingNimbusKick_hit", 0.6)
        WK.onHit(T, e)
    end
    for i = 1, math.min(sp.dv.ExtraTargets, #others) do
        T.launch(ctx, { target = others[i], speed = sp.dv.DashSpeed, vfx = "MonkeyKing_E_Mis_self_01", height = 0,
            onArrive = function(T, c, e) strike(e) end })
    end
    local d = t.Position - player.Position
    local to = t.Position - (d:Length() > 1 and d:Normalized() or ctx.dir) * T.lu(WK.E_OFFSET)
    T.vfx("MonkeyKing_E_Mis_self_01", { follow = player, track = 0.5 })
    T.dash(ctx, to, sp.dv.DashSpeed, { onEnd = function()
        if alive(t) and T.validTarget(t) then strike(t) end
        T.buff("nimbus", { as = T.val(sp.dv.AttackSpeed, r), seconds = sp.dv.AttackSpeedDuration })
        T.play("sfx_MonkeyKing_MonkeyKingNimbusKick_OnBuffActivate", 0.5)
    end })
end

-- Cyclone: 2 s spinning, faster and ghosted; each enemy is knocked up once, and every 0.25 s takes AD plus max
-- health damage (capped on monsters). A second spin within 8 s (1 s after the first cast), then the cooldown.
-- The clone spins with him
function WK.cyclone(T, ctx, second)
    local p, sp, r = WK.p(T), D.R, ctx.rank
    p.spin = { left = T.frames(sp.dv.SpinDuration), tick = 0, rank = r, up = {},
               fx = T.vfx("MonkeyKing_R_Cas_01", { model = true, track = sp.dv.SpinDuration }) }
    T.buff("cyclone", { ms = sp.dv.MoveSpeed, seconds = sp.dv.SpinDuration })
    T.play("sfx_MonkeyKing_MonkeyKingSpinToWin_OnBuffActivate", 0.8)
    local c = p.clone
    if c and not c.dying then
        c.spin = { left = p.spin.left, tick = 0, rank = r, up = p.spin.up }
        c.spinFx = T.petVfx(c, "MonkeyKing_R_Cas_01", sp.dv.SpinDuration)
    end
    local st = T.state().s.R
    if second then
        st.recast = nil
        T.startCd("R")
    else
        st.recast = { left = T.frames(sp.dv.RecastWindow), text = "R" }
        p.rLock = T.frames(sp.dv.LockoutTimeBetweenCasts)
    end
end
function WK.spinTick(T, player, s, pos, mod)
    local sp = D.R
    s.left = s.left - 1
    s.tick = s.tick - 1
    if s.tick > 0 then return s.left > 0 end
    s.tick = T.frames(sp.dv.SecondsPerTick)
    local per = sp.dv.SecondsPerTick
    for _, e in ipairs(T.enemiesNear(pos, T.lu(WK.R_RADIUS))) do
        if not e.isGrid then
            local h = GetPtrHash(e)
            if not s.up[h] then
                s.up[h] = true
                T.knockUp(e, sp.dv.KnockupDuration)
                T.play("sfx_MonkeyKing_MonkeyKingSpinToWin_hitbig", 0.6)
            end
            T.damage(player, e, T.calc(sp, "DamagePerSecondTotal", s.rank) * per * mod, "physical")
            T.maxHpDamage(player, e, T.val(sp.dv.BasePercentMaxHPDmgPerSec, s.rank) * per * mod, "physical", T.calc(sp, "MonsterCap", s.rank) * per * mod)
            T.vfx("MonkeyKing_R_tar_01", { follow = e, height = T.midHeight(e) })
            WK.onHit(T, e)
        end
    end
    T.play("sfx_MonkeyKing_MonkeyKingSpinToWin_hit", 0.3)
    return s.left > 0
end
function WK.rTick(T, player)
    local p = WK.p(T)
    if p.rLock and p.rLock > 0 then p.rLock = p.rLock - 1 end
    if p.spin then
        if not WK.spinTick(T, player, p.spin, player.Position, 1) then WK.stopSpin(T) end
    end
    local c = p.clone
    if c and c.spin and c.spin.left <= 0 then c.spin = nil end
end
function WK.stopSpin(T)
    local p = WK.p(T)
    if not p.spin then return end
    T.vfxStop(p.spin.fx)
    p.spin = nil
    T.play("sfx_MonkeyKing_MonkeyKingSpinToWin_OnBuffDeactivate", 0.6)
end

local kit = T.define("monkeyking", {
    name = "MonkeyKing", event = "MonkeyKing",
    base = { hp = 610, hpLvl = 99, regen = 5.5, regenLvl = 0.65, ad = 66, adLvl = 3.5, armor = 31, armorLvl = 4.7, mr = 28, mrLvl = 2.05, ms = 340, range = 175, as = 0.69, asLvl = 0.03, windupOffset = -0.0917 },
    mana = { 330, 65, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "monkeyking_idle1", run = "monkeyking_run", death = "monkeyking_death_60fps", runSpeed = 861.5,   -- the run clip's own speed (feet) x skin scale
        len = {
            monkeyking_attack1_60fps = 2.03, monkeyking_attack2 = 1.2, monkeyking_channel = 1.03, monkeyking_channel_windup = 1.03,
            monkeyking_crit_60fps = 2.9, monkeyking_dance = 9.73, monkeyking_death_60fps = 19.37, monkeyking_idle1 = 4.8,
            monkeyking_idle2 = 6.03, monkeyking_idle3 = 11.7, monkeyking_idle4 = 4.97, monkeyking_joke = 10.03,
            monkeyking_laugh = 7.77, monkeyking_run = 3.13, monkeyking_spell1 = 1.1, monkeyking_spell2 = 1.17,
            monkeyking_spell3 = 1.03, monkeyking_spell4_60fps = 0.63, monkeyking_taunt = 8.27,
        },
        impact = { monkeyking_attack1_60fps = 19, monkeyking_attack2 = 9.5, monkeyking_spell3 = 9.5 },   -- castFrame
    },
    attack = {
        anims = { "monkeyking_attack1_60fps", "monkeyking_attack2" }, crit = "monkeyking_spell3",
        snd = { "sfx_MonkeyKing_MonkeyKingBasicAttack", "sfx_MonkeyKing_MonkeyKingBasicAttack2" },
        hit = "MonkeyKing_BA_tar_02", critHit = "MonkeyKing_BA_tar_crit_01",
    },
    greet = "vo_MonkeyKing_Move2DStandard",
    killVo = "vo_MonkeyKing_Laugh3DGeneral",
    -- Stone Skin: armor and max-health regen, doubled per stack from hits by him or his clone (WK.stack)
    passive = {
        name = "Stone Skin",
        dv = { CombatDuration = 3, StackDuration = 5, MaxStacks = 5, StackMultiplier = 1, HealthPercentPer5 = 0.0035, TooltipMult = 6, TooltipMaxHealthPercentPer5 = 2.1, FallOffRate = 1 },
        calc = {
            BonusArmor = function(T, v, c) return T.byLevel(4.5, 10) end,
            TooltipMaxArmor = function(T, v, c) return (c("BonusArmor")) * (v("TooltipMult")) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Crushing Blow: the next attack gains range and bonus damage (League's armor cut is one of the enemy stat cuts
    -- Isaac skips); hits by him or the clone shorten the cooldown (WK.onHit)
    Q = {
        name = "Crushing Blow", spell = "MonkeyKingDoubleAttack",
        kind = "self",
        cd = { 8, 8, 7.5, 7, 6.5, 6, 6 }, cost = 20, cast = 0, anim = "monkeyking_spell1",
        snd = { cast = "sfx_MonkeyKing_MonkeyKingDoubleAttack_OnCast", hit = false },
        dv = { BaseDamage = { -5, 20, 45, 70, 95, 120, 145 }, ADRatio = 0.5, ArmorShredPercent = { 0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35 }, ShredDuration = 3, BuffDuration = 6, AttackRangeBonus = { 125, 135, 145, 155, 165, 175, 185 }, CooldownDecrease = 0.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() end,
            BonusDamageTT = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() end,
        },
        empower = {
            seconds = 6, anim = "monkeyking_spell1", snd = "sfx_MonkeyKing_MonkeyKingQAttack", dmgType = "physical",
            range = { 125, 135, 145, 155, 165, 175, 185 },   -- AttackRangeBonus
            dmg = function(T, rank, ctx) return T.calc(ctx.sp, "TotalDamage", rank) end,
            onHit = function(T, ctx, e)
                T.vfx("MonkeyKing_Q_Tar_01", { follow = e, height = T.midHeight(e) })
                T.vfx("MonkeyKing_Q_Tar_debuff_01", { follow = e, height = T.midHeight(e), track = ctx.sp.dv.ShredDuration })
                T.vo("vo_MonkeyKing_MonkeyKingQAttack_cast3D", 0.3)
            end,
        },
        fire = function(T, ctx) WK.crushing(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Warrior Trickster: dash, a second invisible, a stationary clone for 4 s (WK.trickster)
    W = {
        name = "Warrior Trickster", spell = "MonkeyKingDecoy",
        kind = "custom",
        cd = { 22, 22, 21, 20, 19, 18, 18 }, cost = { 60, 55, 50, 45, 40, 40 }, cast = 0, anim = "monkeyking_spell2", range = 300,
        snd = { hit = false },
        vo = "vo_MonkeyKing_MonkeyKingDecoySwipe_OnCast", voChance = 0.3,
        dv = { CloneDamageMod = { 0.35, 0.4, 0.45, 0.5, 0.55, 0.6, 0.65 }, StealthDuration = 1, CloneDuration = 4, DashSpeed = 900, RangeClamp = 300, MinRange = 100 },
        fire = function(T, ctx) WK.trickster(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Nimbus Strike: dash to an enemy, cloud clones strike two more, then attack speed (WK.nimbus)
    E = {
        name = "Nimbus Strike", spell = "MonkeyKingNimbus",
        kind = "target",
        cd = { 10, 10, 9.25, 8.5, 7.75, 7, 7 }, cost = { 30, 35, 40, 45, 50, 50 }, cast = 0, anim = "monkeyking_spell3", range = 650,
        snd = { cast = "sfx_MonkeyKing_MonkeyKingNimbus_OnCast", hit = false },
        vo = "vo_MonkeyKing_MonkeyKingNimbus_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 40, 80, 120, 160, 200, 240, 280 }, AttackSpeed = { 0.35, 0.4, 0.45, 0.5, 0.55, 0.6, 0.65 }, AttackSpeedDuration = 5, DashSpeed = 1050, EndPointOffsetDistance = 75, ExtraTargets = 2, ExtraTargetRange = 700, MonsterDamageRatio = 1 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 1 * T.ap() end,
            TotalDamageMonsters = function(T, v, c) return (c("TotalDamage")) * (v("MonsterDamageRatio")) end,
        },
        fire = function(T, ctx) WK.nimbus(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Cyclone: a 2 s spin with knock-ups and max-health damage; a second spin within 8 s (WK.cyclone)
    R = {
        name = "Cyclone", spell = "MonkeyKingSpinToWin",
        kind = "custom",
        cd = { 130, 130, 110, 90, 90, 90, 90 }, cost = 100, cast = 0,
        snd = { cast = "sfx_MonkeyKing_MonkeyKingSpinToWin_OnCast", hit = false },
        vo = "vo_MonkeyKing_MonkeyKingSpinToWin_cast3D", voChance = 0.8,
        dv = { KnockupDuration = 0.6, SpinDuration = 2, MoveSpeed = 0.2, BasePercentMaxHPDmgPerSec = { 0.02, 0.04, 0.06, 0.08, 0.1, 0.12, 0.14 }, SecondsPerTick = 0.25, RecastWindow = 8, LockoutTimeBetweenCasts = 1, ADRatioPerSecond = 1.375 },
        calc = {
            DamagePerSecondTotal = function(T, v, c) return v("ADRatioPerSecond") * T.totalAd() end,
            MonsterCap = function(T, v, c) return T.breakpoints(200, 0, { { 11, 0, 200 }, { 16, 0, 200 } }) end,
            TotalDamageTT = function(T, v, c) return (c("DamagePerSecondTotal")) * (v("SpinDuration")) end,
            PercentHPDamageTT = function(T, v, c) return v("BasePercentMaxHPDmgPerSec") * v("SpinDuration") end,
            MonsterCapTT = function(T, v, c) return (c("MonsterCap")) * (v("SpinDuration")) end,
        },
        pct = { PercentHPDamageTT = true },
        fire = function(T, ctx) WK.cyclone(T, ctx, false) end,
        recast = function(T, rc, player, aim)
            local p = WK.p(T)
            if p.spin or (p.rLock or 0) > 0 then return true end
            T.play("sfx_MonkeyKing_MonkeyKingSpinToWin_OnCast", 0.8)
            T.vo("vo_MonkeyKing_MonkeyKingSpinToWin_cast3D", 0.5)
            WK.cyclone(T, { rank = T.rank("R"), player = player }, true)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = 0, stackLeft = 0, invis = 0 } end,
        onAutoHit = function(T, player, t) WK.onHit(T, t) end,
        onSpellHit = function(T, ctx, e) WK.onHit(T, e) end,
        onCast = function(T, ctx) if ctx.key ~= "R" then WK.stopSpin(T) end end,   -- a basic ability ends Cyclone
        ghost = function(T) return WK.p(T).spin ~= nil end,
        range = function(T, player, r) if WK.p(T).spin then return math.max(50, r - WK.R_RANGE_CUT) end end,
        locomotion = function(T, moving) if WK.p(T).spin then return "monkeyking_spell4_60fps", 330 end end,
        tick = function(T, player)
            local p = WK.p(T)
            WK.passiveTick(T, player)
            if p.invis > 0 then
                p.invis = p.invis - 1
                if p.invis % 10 == 0 then
                    for _, e in ipairs(T.enemiesNear(player.Position, 4000)) do
                        if not e.isGrid then e:AddConfusion(EntityRef(player), 15, false) end
                    end
                end
            end
            WK.cloneTick(T, player)
            WK.rTick(T, player)
        end,
        newRoom = function(T)
            local p = WK.p(T)
            WK.stopSpin(T)
            p.clone, p.lastTarget = nil, nil
        end,
    },
}) D = kit.def
