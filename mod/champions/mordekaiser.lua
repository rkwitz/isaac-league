-- Mordekaiser. Numbers from ../reference/league/mordekaiser (scripts/champ_info.py mordekaiser), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local MK = {}
MK.AURA_TICK = 0.25        -- the wiki's 0.125 s aura ticks, paired up for Isaac's damage numbers (same damage a second)
MK.Q_WIDTH = 80            -- the bins' RectangleWidth 160, centre to edge
MK.E_WIDTH = 100           -- the wiki's 200 wide claw, centre to edge
MK.W_RECAST = 0.5          -- the wiki: the shield can be recast after 0.5 s
MK.W_END_FRAC = 0.1        -- the shield decays exponentially to this share by its end (the wiki gives no rate)

function MK.p(T) return T.state().p end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- Darkness Rise: each enemy damaged by an attack or hit by Q / E adds a stack for 4 s (refreshing); at 3 the aura
-- burns everything within 375 every second (capped on monsters) and he moves faster
function MK.stack(T, e)
    if not e or e.isGrid then return end
    local p, sp = MK.p(T), D.passive
    p.stacks = math.min(sp.dv.MaximumStacks, p.stacks + 1)
    p.stackLeft = T.frames(sp.dv.CombatTrackingDuration)
    T.vfx(p.stacks >= sp.dv.MaximumStacks and "Mordekaiser_Passive_Hit_Streak" or "Mordekaiser_Passive_Hit", { model = true })
    if p.stacks >= sp.dv.MaximumStacks and not p.aura then
        p.aura = { tick = 0, fx = T.vfx("Mordekaiser_Passive_buf_AOE_Ally", { model = true, track = 600 }) }
        T.play("sfx_Mordekaiser_MordekaiserPassive_FullStacks_buffactivate_vfx", 0.6)
        T.play("sfx_Mordekaiser_MordekaiserPassiveReady_OnBuffActivate", 0.5)
    end
end
function MK.auraEnd(T)
    local p = MK.p(T)
    if not p.aura then return end
    T.vfxStop(p.aura.fx)
    p.aura = nil
    T.play("sfx_Mordekaiser_MordekaiserPassive_FullStacks_OnBuffDeactivate", 0.5)
end
function MK.passiveTick(T, player)
    local p, sp = MK.p(T), D.passive
    if p.stacks > 0 then
        p.stackLeft = p.stackLeft - 1
        if p.stackLeft <= 0 then p.stacks = 0; MK.auraEnd(T) end
    end
    local a = p.aura
    if not a then return end
    T.buff("darkness", { ms = T.calc(sp, "PassiveMovementSpeed", 1), seconds = 0.1 })
    a.tick = a.tick - 1
    if a.tick > 0 then return end
    a.tick = T.frames(MK.AURA_TICK)
    local per = MK.AURA_TICK
    local flat, frac = T.calc(sp, "AuraDamagePerStack", 1) * per, T.calc(sp, "PercentHealthForAura", 1) / 100 * per
    local cap = T.calc(sp, "MaxAuraMonsterDamage", 1) * per
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.DoTRadius))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, flat, "magic")
            T.maxHpDamage(player, e, frac, "magic", cap)
            T.vfx("Mordekaiser_Passive_Hit_Enemy", { follow = e, height = T.midHeight(e) })
        end
    end
end

-- Indestructible: 45% of the damage he deals and 7.5% of what he takes is stored (up to 30% max health); after 1 s
-- out of combat it decays, though not below 5% while the ability is ready. The active turns it into a shield
function MK.store(T, amount)
    local p = MK.p(T)
    if T.rank("W") <= 0 or p.w then return end
    p.pot = math.min(D.W.dv.MaxHealthCap * T.maxHp(), p.pot + amount)
    p.idle = 0
end
function MK.storeTick(T, player)
    local p, sp = MK.p(T), D.W
    p.idle = p.idle + 1
    if p.idle < T.frames(sp.dv.TimeBeforeDecay) or p.pot <= 0 then return end
    local floor = (T.rank("W") > 0 and T.state().s.W.cd <= 0) and sp.dv.BaseShield * T.maxHp() or 0
    if p.pot > floor then p.pot = math.max(floor, p.pot - T.calc(sp, "HealthDecay", 1) / T.FPS) end
end
function MK.indestructible(T, ctx)
    local p, sp = MK.p(T), ctx.sp
    local amt = math.max(sp.dv.BaseShield * T.maxHp(), math.min(sp.dv.MaxHealthCap * T.maxHp(), p.pot))
    p.pot = 0
    local sec = sp.dv.Duration
    p.w = { sh = T.shield(amt, sec), total = amt, age = 0, len = T.frames(sec), rank = ctx.rank,
            fx = T.vfx("Mordekaiser_W_Shields", { model = true, track = sec }) }
    T.vfx("Mordekaiser_W_Shield_ignition", { model = true })
    T.play("sfx_Mordekaiser_MordekaiserW_OnBuffActivate", 0.6)
    T.state().s.W.recast = { left = T.frames(sec), text = "W" }
end
function MK.consume(T, player)
    local p = MK.p(T)
    local w = p.w
    if not w then return true end
    if w.age < T.frames(MK.W_RECAST) then return true end
    local left = math.max(0, w.sh.amount)
    T.heal(player, left * T.val(D.W.dv.HealingPercent, w.rank))
    T.H.shield = math.max(0, T.H.shield - left)
    w.sh.amount, w.sh.left = 0, 0
    T.vfx("Mordekaiser_W_Shield_Consume", { model = true })
    T.play("sfx_Mordekaiser_MordekaiserWHeal_OnCast", 0.7)
    T.playAction("spell2_consume_shield", 1, nil, true)
    MK.wEnd(T, true)
    return true
end
function MK.wEnd(T, quiet)
    local p = MK.p(T)
    if not p.w then return end
    T.vfxStop(p.w.fx)
    p.w = nil
    T.state().s.W.recast = nil
    if not quiet then T.play("sfx_Mordekaiser_MordekaiserW_OnBuffDeactivate", 0.5) end
end
function MK.wTick(T)
    local w = MK.p(T).w
    if not w then return end
    w.age = w.age + 1
    local target = w.total * MK.W_END_FRAC ^ (w.age / w.len)
    if w.sh.amount > target then
        local drop = w.sh.amount - target
        w.sh.amount = target
        T.H.shield = math.max(0, T.H.shield - drop)
    end
    if w.age >= w.len or w.sh.amount <= 0.5 or T.H.shield <= 0 then
        w.sh.amount, w.sh.left = 0, 0
        MK.wEnd(T)
    end
end

-- Obliterate: the mace comes down in a 625 line from where he stands when the cast ends; one enemy alone takes
-- IsolationScalar times the damage
function MK.obliterate(T, ctx)
    local sp, player = ctx.sp, ctx.player
    local from, dir = player.Position, ctx.dir
    local list = {}
    for _, e in ipairs(T.inLine(from, dir, T.lu(sp.dv.MaceLength), T.lu(MK.Q_WIDTH))) do
        if not e.isGrid and T.validTarget(e) then list[#list + 1] = e end
    end
    T.vfx("Mordekaiser_Q_Impact", { pos = from, dir = dir })
    if #list == 0 then
        T.vfx("Mordekaiser_Q_Impact_Miss", { pos = from + dir * T.lu(sp.dv.MaceLength * 0.6), dir = dir })
        T.play("sfx_Mordekaiser_MordekaiserQ_miss", 0.6)
        return
    end
    local alone = #list == 1
    local mult = alone and T.val(sp.dv.IsolationScalar, ctx.rank) or 1
    for _, e in ipairs(list) do
        T.hit(ctx, e, mult)
        T.vfx(alone and "Mordekaiser_Q_Hit_Empowered" or "Mordekaiser_Q_Hit", { follow = e, height = T.midHeight(e) })
    end
    T.play(alone and "sfx_Mordekaiser_MordekaiserQ_hit2" or "sfx_Mordekaiser_MordekaiserQ_hit1", 0.7)
end

-- Death's Grasp: a claw down a 700 x 200 line in his aim; after 0.5 s it hits and pulls them 250 toward him
function MK.grasp(T, ctx)
    local sp, player = ctx.sp, ctx.player
    local from, dir = player.Position, ctx.dir
    local len = T.lu(sp.range)
    T.vfx("Mordekaiser_E_Cast_Ground", { pos = from, dir = dir })
    T.vfx("Mordekaiser_E_HandGlow", { model = true })
    T.vfx("Mordekaiser_E_aoe", { pos = from + dir * (len / 2), dir = dir })
    T.play("sfx_Mordekaiser_MordekaiserEMissile_OnMissileCast", 0.6)
    MK.p(T).e = { left = T.frames(sp.dv.DelayBeforeMovement), ctx = ctx, from = from, dir = dir, len = len }
end
function MK.eTick(T, player)
    local p = MK.p(T)
    local g = p.e
    if not g then return end
    g.left = g.left - 1
    if g.left > 0 then return end
    p.e = nil
    local ctx, sp = g.ctx, D.E
    local any = false
    for _, e in ipairs(T.inLine(g.from, g.dir, g.len, T.lu(MK.E_WIDTH))) do
        if not e.isGrid and T.validTarget(e) then
            any = true
            T.hit(ctx, e)
            T.vfx("Mordekaiser_E_mis_Enemy", { follow = e, height = T.midHeight(e) })
            T.pull(e, player.Position, sp.dv.KnockTowardsDistance)
        end
    end
    if any then T.play("sfx_Mordekaiser_MordekaiserEMissile_OnHit", 0.7) end
end

-- Realm of Death: he takes an enemy into the Death Realm for 7 s. The rest of the room turns to spirits: he and they
-- can't hurt each other (T.shun, hooks.mitigate). He heals 10% of its max health and steals 10% of it; the other core
-- stats he steals as 10% of his own, Isaac's monsters having none. Killing it there keeps them for the floor
function MK.realm(T, ctx)
    local p, sp, player = MK.p(T), ctx.sp, ctx.player
    local t = ctx.target
    if not alive(t) then return end
    MK.realmEnd(T)
    local _, maxL = T.leagueHp(t)
    local frac = sp.dv.StatStealPercentScalar
    local steal = { hp = maxL * frac, ad = T.totalAd() * frac, armor = T.armor() * frac, mr = T.mr() * frac }
    t.MaxHitPoints = t.MaxHitPoints * (1 - frac)
    t.HitPoints = math.max(1, math.min(t.HitPoints, t.MaxHitPoints))
    local sec = sp.dv.SpiritRealmDuration
    T.buff("deathrealm", { hp = steal.hp, ad = steal.ad, armor = steal.armor, mr = steal.mr, seconds = sec })
    T.heal(player, maxL * frac)
    p.r = { t = t, h = GetPtrHash(t), left = T.frames(sec), centre = t.Position, steal = steal, tick = 0,
            fx = { T.vfx("Mordekaiser_R_Morde_Aura_Self", { model = true, track = sec }),
                   T.vfx("Mordekaiser_R_Crown", { model = true, track = sec }),
                   T.vfx("Mordekaiser_R_Victim_Aura_Enemy", { follow = t, height = T.midHeight(t), track = sec }) } }
    T.vfx("Mordekaiser_R_Cast_Beam", { follow = t, height = T.midHeight(t) })
    T.vfx("Mordekaiser_R_Victim_Enter", { follow = t, height = T.midHeight(t) })
    T.vfx("Mordekaiser_R_Morde_Enter", { model = true })
    T.play("sfx_Mordekaiser_MordekaiserR_Hit", 0.7)
    T.play("sfx_Mordekaiser_MordekaiserR_InsideSpiritRealm_OnBuffActivate_self_vfx", 0.6)
    T.play("sfx_Mordekaiser_MordekaiserR_InsideSpiritRealm_OnBuffActivate_target_vfx", 0.5)
    MK.shunTick(T)
end
function MK.shunTick(T)
    local r = MK.p(T).r
    local set = {}
    for _, e in ipairs(T.enemiesNear(T.player().Position, 4000)) do
        if not e.isGrid and GetPtrHash(e) ~= r.h then
            set[GetPtrHash(e)] = true
            e:SetColor(Color(0.6, 0.7, 0.8, 0.35, 0, 0, 0), 12, 1, false, false)
        end
    end
    T.shun(set)
end
function MK.realmEnd(T)
    local p = MK.p(T)
    local r = p.r
    if not r then return end
    p.r = nil
    T.shun(nil)
    for _, id in ipairs(r.fx) do T.vfxStop(id) end
    if r.t:Exists() and not r.t:IsDead() then T.vfx("Mordekaiser_R_Victim_Exit", { follow = r.t, height = T.midHeight(r.t) }) end
    T.play("sfx_Mordekaiser_MordekaiserR_InsideSpiritRealm_BuffDeactivate_self", 0.5)
    if r.killed then
        -- its soul: the stolen stats stay for the rest of the floor
        local lv = Game():GetLevel()
        p.kept = { stage = lv:GetStage(), stype = lv:GetStageType() }
        T.buff("deathrealm", { hp = r.steal.hp, ad = r.steal.ad, armor = r.steal.armor, mr = r.steal.mr, seconds = 36000 })
        T.vfx("Mordekaiser_R_Crown_Flame", { model = true })
    else
        T.endBuff("deathrealm")
    end
end
function MK.rTick(T, player)
    local p = MK.p(T)
    if p.kept then
        local lv = Game():GetLevel()
        if lv:GetStage() ~= p.kept.stage or lv:GetStageType() ~= p.kept.stype then p.kept = nil; T.endBuff("deathrealm") end
    end
    local r = p.r
    if not r then return end
    r.left = r.left - 1
    if not alive(r.t) then
        r.killed = r.t:IsDead() or r.t.HitPoints <= 0
        MK.realmEnd(T)
        return
    end
    if r.left <= 0 then MK.realmEnd(T); return end
    r.tick = r.tick - 1
    if r.tick <= 0 then r.tick = 10; MK.shunTick(T) end
    -- the realm's edge holds both of them in
    local rad = T.lu(D.R.dv.ZoneRadius)
    for _, u in ipairs({ player, r.t }) do
        local d = u.Position - r.centre
        if d:Length() > rad then u.Position = r.centre + d:Normalized() * rad end
    end
end
-- a hit from anything in the other realm (its body or its shots) does nothing
function MK.spirit(T, source)
    local r = MK.p(T).r
    if not r or not source or not source.Entity then return false end
    local e = source.Entity
    if e.SpawnerEntity then e = e.SpawnerEntity end
    return GetPtrHash(e) ~= r.h and e.Type ~= EntityType.ENTITY_PLAYER
end

local kit = T.define("mordekaiser", {
    base = { hp = 645, hpLvl = 104, regen = 0, regenLvl = 0.75, ad = 61, adLvl = 4, armor = 37, armorLvl = 4.2, mr = 32, mrLvl = 2.05, ms = 335, range = 175, as = 0.625, asLvl = 0.01, windupOffset = 0 },
    -- no mana: the damage Indestructible has stored is his bar (hooks.resource)
    anims = {
        idle = "idle", run = "run", death = "death", runSpeed = 297.9,   -- the run clip's own speed (feet) x skin scale
        len = {
            attack_turret = 3.37, autoattack1 = 3, autoattack1_fast = 3, autoattack1_to_idle = 1.8,
            autoattack1_to_run = 1.63, autoattack2 = 3, autoattack2_to_idle = 1.23, autoattack2_to_run = 1.43,
            battle_idle_1 = 4.37, battle_idle_to_idle = 2.03, battle_idle_to_walk = 1.07, channel = 3.37,
            channel_wndup = 1.37, dance_intro = 7.3, dance_loop = 4.3, death = 3.37,
            idle = 4.27, idle_in = 1.17, mordekaiser_joke = 7.03, mordekaiser_joke_idlein = 1.33,
            mordekaiser_laugh = 4.53, old_morde_walk = 4.73, old_morde_walk_to_battle_idle = 1.37, passive = 2.03,
            pk_dance_intro = 7.3, pk_dance_loop = 5.4, recall = 8.7, respawn_part1 = 0.97,
            respawn_part2 = 1.13, run = 1.63, spell1_to_attack = 3, spell1_to_spell2_idle = 1.83,
            spell1_to_spell2_run = 1.1, spell2_cast = 1.7, spell2_consume_shield = 2.4, spell2_idle = 4.37,
            spell2_idle_in = 0.5, spell2_idle_to_spell2_walk = 0.97, spell2_intro = 1.63, spell2_intro_upper_walk = 1.27,
            spell2_outro = 1.67, spell2_run_exit = 1.37, spell2_run_sheild_consume_exit = 2.13, spell2_walk = 1.17,
            spell3_cast = 2.7, spell3_cast_from_spell2 = 2.53, spell3_cast_to_idle = 1.37, spell3_cast_walk = 2.7,
            spell3_cast_walk_from_spell2 = 2.37, spell3_cast_walk_to_run = 1.37, spell3_hand = 3.03, spell4_move = 2.03,
            spell_1 = 0.9, spell_1_to_idle = 1.8, ["spell_1_torun_-180"] = 1.07, ["spell_1_torun_-90"] = 1.13,
            spell_1_torun_0 = 1.07, spell_1_torun_180 = 1.07, spell_1_torun_90 = 1.1, spell_4_cast = 0.53,
            spell_4_cast_to_idle = 2.3, spell_4_cast_to_run = 1.17, spell_4_cast_to_spell2_idle = 2.03, spell_4_cast_to_spell2_run = 1.2,
            taunt = 3.53, turn_0 = 0.53, turn_right_90 = 0.57, turns_left_90 = 0.57,
            walk = 1.17,
        },
        impact = { autoattack2 = 18, attack_turret = 18 },   -- castFrame
    },
    attack = {
        anims = { "autoattack2" }, crit = "attack_turret",
        snd = { "sfx_Mordekaiser_MordekaiserBasicAttack2" },
        hit = "Mordekaiser_BA_tar",
    },
    greet = "vo_Mordekaiser_FirstEncounter3DGeneral",
    killVo = "vo_Mordekaiser_Kill3DGeneral",
    -- Darkness Rise: attacks add BonusAPAuto magic damage; 3 stacks from hits light the aura (MK.stack, MK.passiveTick)
    passive = {
        name = "Darkness Rise",
        dv = { CombatTrackingDuration = 4, MaximumStacks = 3, PercentAPAddedToAutos = 0.4, FuryForQHit = 1, FuryForAutoHit = 1, FuryForEHit = 1, DoTRadius = 375, MovementSpeed = 0.03 },
        calc = {
            AuraDamagePerStack = function(T, v, c) return 5 + 0.3 * T.ap() end,
            PercentHealthForAura = function(T, v, c) return T.byLevel(1, 5) end,
            MaxAuraMonsterDamage = function(T, v, c) return T.byLevel(40, 200) end,
            BonusAPAuto = function(T, v, c) return 0.4 * T.ap() end,
            PassiveMovementSpeed = function(T, v, c) return T.breakpoints(0.03, 0, { { 6, 0, 0.03 }, { 11, 0, 0.03 }, { 19, 0, 0.03 }, { 24, 0, 0.03 }, { 30, 0, 0.03 } }) end,
        },
        pct = { PassiveMovementSpeed = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Obliterate: a 625 line slam at the end of the cast, stronger on a lone enemy (MK.obliterate)
    Q = {
        name = "Obliterate", spell = "MordekaiserQ",
        kind = "line",
        cd = { 8, 8, 7, 6, 5, 4, 4 }, cast = 0.5, anim = "spell_1", range = 625, width = 80,
        vfx = { cast = "Mordekaiser_Q_Mace" },
        snd = { cast = "sfx_Mordekaiser_MordekaiserQ_OnCast", hit = false },
        vo = "vo_Mordekaiser_MordekaiserQ_cast3D", voChance = 0.3,
        dv = { QBaseDamage = { 45, 80, 115, 150, 185, 220, 255 }, APRatio = 0.7, IsolationScalar = { 1.25, 1.3, 1.35, 1.4, 1.45, 1.5, 1.55 }, IsolationTooltip = { 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55 }, MaceStartDistance = 400, MaceLength = 625, RectangleWidth = 160, ADRatio = 1.2 },
        calc = {
            QDamage = function(T, v, c) return v("QBaseDamage") + T.breakpoints(0, 0, { { 10, 7, 0 } }) + v("ADRatio") * T.bonusAd() + v("APRatio") * T.ap() end,
            EmpoweredDamageTooltip = function(T, v, c) return (c("QDamage")) * (v("IsolationScalar")) end,
        },
        dmg = { calc = "QDamage", type = "magic" },
        fire = function(T, ctx) MK.obliterate(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Indestructible: the stored damage becomes a decaying shield; recast to heal from what's left (MK.indestructible,
    -- MK.consume). The stored amount is his bar (hooks.resource)
    W = {
        name = "Indestructible", spell = "MordekaiserW",
        kind = "self",
        cd = { 12, 12, 11, 10, 9, 8, 8 }, cast = 0.25, anim = "spell2_cast",
        snd = { cast = "sfx_Mordekaiser_MordekaiserW_cast_vfx", hit = false },
        vo = "vo_Mordekaiser_MordekaiserW_cast3D", voChance = 0.3,
        dv = { Duration = 5, DamageConversion = 0.45, BaseShield = 0.05, HealingPercent = { 0.325, 0.35, 0.375, 0.4, 0.425, 0.45, 0.475 }, MinionPenalty = 0.25, DamageTakenConversion = 0.075, MaxHealthCap = 0.3, TimeBeforeDecay = 1, DecayPerSecond = 0.005 },
        calc = {
            HealthDecay = function(T, v, c) return v("DecayPerSecond") * T.maxHp() end,
            MaxHealthTooltip = function(T, v, c) return 0.3 * T.maxHp() end,
            MinHealthTooltip = function(T, v, c) return 0.05 * T.maxHp() end,
        },
        fire = function(T, ctx) MK.indestructible(T, ctx) end,
        recast = function(T, rc, player, aim) return MK.consume(T, player) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Death's Grasp: a claw down his aim that hits and pulls after 0.5 s (MK.grasp, MK.eTick). Its magic
    -- penetration is one of the enemy stat cuts Isaac skips
    E = {
        name = "Death's Grasp", spell = "MordekaiserE",
        kind = "line",
        cd = { 18, 18, 16, 14, 12, 10, 10 }, cast = 0.25, anim = "spell3_cast", range = 700, width = 100,
        snd = { cast = "sfx_Mordekaiser_MordekaiserE_OnCast", hit = false },
        vo = "vo_Mordekaiser_MordekaiserE_cast3D", voChance = 0.3,
        dv = { Damage = { 40, 60, 80, 100, 120, 140, 160 }, DelayBeforeMovement = 0.5, MaxDistance = 550, KnockTowardsDistance = 250, StandAsideRange = 900, MagicPen = { 0.025, 0.05, 0.075, 0.1, 0.125, 0.15, 0.175 } },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + 0.45 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        fire = function(T, ctx) MK.grasp(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Realm of Death: an enemy and he alone for 7 s, stealing its stats (MK.realm, MK.rTick)
    R = {
        name = "Realm of Death", spell = "MordekaiserR",
        kind = "target",
        cd = { 140, 140, 120, 100, 90, 80, 8 }, cast = 0.5, anim = "spell_4_cast", range = 650,
        vfx = { cast = "Mordekaiser_R_Cast" },
        snd = { cast = "sfx_Mordekaiser_MordekaiserR_OnCast", hit = false },
        vo = "vo_Mordekaiser_MordekaiserR_cast2D", voChance = 1,
        dv = { SpiritRealmDuration = 7, StatStealPercentScalar = 0.1, ZoneRadius = 1200, GhostAPRatio = 0.6 },
        fire = function(T, ctx) MK.realm(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = 0, stackLeft = 0, pot = 0, idle = 0 } end,
        onAutoHit = function(T, player, t)
            if t.isGrid then return end
            T.damage(player, t, T.calc(D.passive, "BonusAPAuto", 1), "magic")
            MK.stack(T, t)
        end,
        onSpellHit = function(T, ctx, e) if ctx.key == "Q" or ctx.key == "E" then MK.stack(T, e) end end,
        onCast = function(T, ctx)   -- the target is slowed 75% while he casts the realm
            if ctx.key == "R" and ctx.target and not ctx.target.isGrid then T.slow(ctx.target, 0.75, D.R.cast) end
        end,
        dealing = function(T, e, dmg) if not e.isGrid then MK.store(T, dmg * D.W.dv.DamageConversion) end end,
        onDamage = function(T, player, dmg) MK.store(T, dmg * D.W.dv.DamageTakenConversion) end,
        mitigate = function(T, player, dmg, flags, source) if MK.spirit(T, source) then return 0 end end,
        resource = function(T) local K = T.state(); return K and K.p.pot or 0, D.W.dv.MaxHealthCap * T.maxHp() end,
        tick = function(T, player)
            MK.passiveTick(T, player)
            MK.storeTick(T, player)
            MK.wTick(T)
            MK.eTick(T, player)
            MK.rTick(T, player)
        end,
        newRoom = function(T)
            local p = MK.p(T)
            MK.realmEnd(T)
            MK.auraEnd(T)
            p.e, p.stacks = nil, 0
        end,
    },
}) D = kit.def
