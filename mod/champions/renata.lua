-- Renata Glasc. Numbers from ../reference/league/renata (scripts/champ_info.py renata), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local RN = {}
RN.Q_FLING_SPEED = 1400              -- the throw's speed (not given: a guess)
RN.Q_FLING_HIT = 120                 -- enemies within this of the thrown one's path are hit (not given)
RN.W_DECAY = 3                       -- the tooltip: the saved health decays over 3 seconds
RN.E_GAP = 60                        -- the pair of canisters, either side of the aim line

function RN.p(T) return T.state().p end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- Leverage: her attack marks (one target at a time) with bonus max-health damage on an unmarked one; she is her own
-- ally here, so her abilities consume the mark for PercentAmpCalc
function RN.mark(T, player, t)
    local p, sp = RN.p(T), D.passive
    if t.isGrid then return end
    if not (p.mark and p.mark.e.Index == t.Index) then
        T.maxHpDamage(player, t, T.calc(sp, "PercentAmpCalcSelf", 1), "magic", sp.dv.MonsterDamageCap)
        T.play("sfx_Renata_RenataPassive_hit", 0.5)
    end
    if p.mark then T.vfxStop(p.mark.fx) end
    p.mark = { e = t, left = T.frames(sp.dv.PassiveDuration),
        fx = T.vfx("Renata_P_Vulnerable_Enemy", { follow = t, height = T.midHeight(t) + 40, track = sp.dv.PassiveDuration }) }
end
function RN.consume(T, e)
    local p, sp = RN.p(T), D.passive
    if not (p.mark and p.mark.e.Index == e.Index) or p.consuming then return end
    T.vfxStop(p.mark.fx)
    p.mark = nil
    p.consuming = true
    T.maxHpDamage(T.player(), e, T.calc(sp, "PercentAmpCalc", 1), "magic", sp.dv.MonsterDamageCap)
    p.consuming = false
    T.play("sfx_Renata_RenataPassive_detonate", 0.7)
end

-- Handshake: the first enemy hit is rooted and held; recast throws it the way she aims, hitting enemies it passes
function RN.handshake(T, ctx)
    local p, sp, r, player = RN.p(T), ctx.sp, ctx.rank, ctx.player
    T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = sp.speed, width = sp.width, height = 70, vfx = "Renata_Q_Mis",
        onArrive = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            T.damage(player, e, T.calc(sp, "TotalDamage", r), "magic")
            T.vfx("Renata_Q_Tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Renata_RenataQ_OnHit", 0.8)
            T.root(e, sp.dv.RootDuration)
            RN.consume(T, e)
            p.held = { e = e, rank = r,
                tether = T.vfx("Renata_Q_tether", { follow = player, height = 80, target = e, targetHeight = T.midHeight(e), track = sp.dv.RootDuration }) }
            T.state().s.Q.recast = { left = T.frames(sp.dv.RootDuration), text = "Q" }
        end })
end
function RN.fling(T, player, aim)
    local p, sp = RN.p(T), D.Q
    local h = p.held
    p.held = nil
    T.state().s.Q.recast = nil
    if not h or not alive(h.e) then return false end
    T.vfxStop(h.tether)
    local e, r = h.e, h.rank
    local d = aim - player.Position
    d = d:Length() > 1 and d:Normalized() or Vector(1, 0)
    local to = T.room():GetClampedPosition(player.Position + d * T.lu(sp.dv.PullDistance), e.Size)
    T.play("sfx_Renata_RenataQRecast_OnCast", 0.8)
    T.vo("vo_Renata_RenataQRecast_cast3D", 0.3)
    T.playAction(d:Dot(e.Position - player.Position) >= 0 and "spell1_fling_forward" or "spell1_fling_back")
    T.vfx("Renata_Q_Throw", { follow = e, height = T.midHeight(e) })
    p.fly = { e = e, from = e.Position, to = to, t = 0, n = math.max(1, T.frames((to - e.Position):Length() / T.lu(RN.Q_FLING_SPEED))),
              hit = {}, rank = r, champ = T.isChampion(e) }
    return true
end
function RN.flyTick(T, player)
    local p, sp = RN.p(T), D.Q
    local f = p.fly
    if not f then return end
    if not alive(f.e) then p.fly = nil; return end
    f.t = f.t + 1
    local k = math.min(1, f.t / f.n)
    f.e.Position = f.from + (f.to - f.from) * k
    f.e.Velocity = Vector(0, 0)
    for _, o in ipairs(T.enemiesNear(f.e.Position, T.lu(RN.Q_FLING_HIT))) do
        local h = GetPtrHash(o)
        if not o.isGrid and o.Index ~= f.e.Index and T.validTarget(o) and not f.hit[h] then
            f.hit[h] = true
            T.damage(player, o, T.calc(sp, "TotalDamage", f.rank), "magic")
            T.vfx("Renata_Q_Tar_02", { follow = o, height = T.midHeight(o) })
            if f.champ then T.stun(o, sp.dv.StunDuration); T.play("sfx_Renata_RenataQ_stun", 0.7) end
            if not f.hitAny then f.hitAny = true; T.damage(player, f.e, T.calc(sp, "TotalDamage", f.rank), "magic") end
        end
    end
    if k >= 1 then p.fly = nil end
end

-- Bailout on herself (ally-only spells land on the champion): ramping attack and move speed; if she would die she
-- returns to full health that decays over 3 s, and a takedown then leaves her at TriumphPercent
function RN.bailout(T, ctx)
    local p, sp, r = RN.p(T), ctx.sp, ctx.rank
    p.saved = false
    p.w = { left = T.frames(sp.dv.Duration), total = T.frames(sp.dv.Duration), rank = r,
            fx = T.vfx("Renata_W_buf_01", { model = true, track = sp.dv.Duration }) }
    T.play("sfx_Renata_RenataW_buffcast_player", 0.7)
end
function RN.wTick(T, player)
    local p, sp = RN.p(T), D.W
    local w = p.w
    if w then
        w.left = w.left - 1
        local f = 1 - w.left / w.total
        local as = T.calc(sp, "ASCalc", w.rank) + (T.calc(sp, "FinalASCalc", w.rank) - T.calc(sp, "ASCalc", w.rank)) * f
        local ms = T.calc(sp, "MSCalc", w.rank) + (T.calc(sp, "FinalMSCalc", w.rank) - T.calc(sp, "MSCalc", w.rank)) * f
        T.buff("bailout", { as = as, ms = ms, seconds = 0.1 })
        if w.left <= 0 then
            p.w = nil
            T.vfxStop(w.fx)
            T.play("sfx_Renata_RenataW_OnBuffDeactivate", 0.5)
        end
    end
    local d = p.decay
    if d then
        T.H.hp = T.H.hp - d.per
        if T.H.hp <= 0 then
            p.decay, p.lethal = nil, true
            T.vfxStop(d.fx)
            T.H.hp = 0
            T.finishDeath(player)
        end
    end
end

-- the decay only ends in her death if nothing stops it; a takedown leaves her at TriumphPercent
function RN.lethal(T, player)
    local p, sp = RN.p(T), D.W
    if p.lethal then return false end
    if p.decay then return true end
    if not p.w or p.saved then return false end
    p.saved = true
    local mx = T.maxHp(player)
    T.H.hp = mx
    p.decay = { per = mx / T.frames(RN.W_DECAY), fx = T.vfx("Renata_W_Buf_02", { model = true, track = RN.W_DECAY }) }
    T.vfx("Renata_W_Heal", { model = true })
    T.play("sfx_Renata_RenataW_revive_buffactivate", 1)
    return true
end
function RN.takedown(T, player)
    local p, sp = RN.p(T), D.W
    if p.w then p.w.left = p.w.total end
    if p.decay then
        T.vfxStop(p.decay.fx)
        p.decay = nil
        T.H.hp = T.maxHp(player) * sp.dv.TriumphPercent / 100
        T.play("sfx_Renata_RenataW_OnBuffActivate", 0.8)
    end
end

-- Loyalty Program: a pair of canisters to the spot; enemies hit and those around where they land take damage and
-- are slowed (once each); she shields herself (ally-only, so on her)
function RN.loyalty(T, ctx)
    local sp, r, player = ctx.sp, ctx.rank, ctx.player
    local to = ctx.point or (player.Position + ctx.dir * T.lu(sp.range))
    local hit = {}
    local function hurt(e)
        local h = GetPtrHash(e)
        if hit[h] or not T.validTarget(e) then return end
        hit[h] = true
        T.damage(player, e, T.calc(sp, "TotalDamage", r), "magic")
        T.slow(e, sp.dv.SlowPercent / 100, sp.dv.SlowDuration)
        T.vfx("Renata_E_tar", { follow = e, height = T.midHeight(e) })
        T.play("sfx_Renata_RenataE_hit", 0.6)
        RN.consume(T, e)
    end
    local side = Vector(-ctx.dir.Y, ctx.dir.X) * T.lu(RN.E_GAP)
    local len = math.min((to - player.Position):Length(), T.lu(sp.range))
    for _, s in ipairs({ 1, -1 }) do
        local m = T.launch(ctx, { from = player.Position + side * s, dir = ctx.dir, range = len / T.LU, speed = sp.speed, width = sp.width,
            pierce = true, height = 70, vfx = "Renata_E_Mis", spec = { onHit = function(T, c, e) hurt(e) end } })
        m.onEnd = function(T, c, pos)
            T.vfx("Renata_E_AoE_End", { pos = pos })
            T.play("sfx_Renata_RenataE_hitlocation", 0.5)
            for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.dv.EndAoE))) do hurt(e) end
        end
    end
    T.vfx("Renata_E_Cas_Center", { pos = player.Position })
    T.play("sfx_Renata_RenataE_OnMissileLaunch", 0.7)
    T.shield(T.calc(sp, "ShieldCalc", r), sp.dv.ShieldDuration)
    T.vfx("Renata_E_shield", { model = true, track = sp.dv.ShieldDuration })
    T.play("sfx_Renata_RenataESelf_OnBuffActivate", 0.5)
end

-- Hostile Takeover: a wide wave; every enemy it washes over turns on its own side (Isaac's charm) for BerserkDuration
function RN.takeover(T, ctx)
    local sp, r = ctx.sp, ctx.rank
    T.play("sfx_Renata_RenataRMissile_OnMissileLaunch", 0.8)
    T.vfx("Renata_R_Cast_Muzzle", { pos = ctx.player.Position, dir = ctx.dir })
    T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = sp.speed, width = sp.width, pierce = true, height = 40, vfx = "Renata_R_Mis_03",
        spec = { onHit = function(T, c, e)
            if not T.validTarget(e) then return end
            T.charm(e, T.val(sp.dv.BerserkDuration, r))
            T.play("sfx_Renata_RenataRMissile_hit", 0.6)
            RN.consume(T, e)
        end } })
end

local kit = T.define("renata", {
    base = { hp = 545, hpLvl = 94, regen = 5.5, regenLvl = 0.55, ad = 49, adLvl = 3, armor = 27, armorLvl = 4.7, mr = 30, mrLvl = 1.3, ms = 330, range = 550, as = 0.625, asLvl = 0.0211, windupOffset = -0.112 },
    mana = { 350, 50, 2.3, 0.1 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle1", run = "weapon_run1", death = "death", runSpeed = 299.7,   -- the run clip's own speed (feet) x skin scale
        spawn = "recall_winddown",   -- played in the recall arrival beam
        len = {
            attack1 = 2.37, attack1_into_wrun = 0.9, attack1_passive = 0.33, attack1_passive_end = 2.03,
            attack2_passive = 0.33, attack2_passive_end = 2.03, attack_passive_robot_0 = 0.7, attack_passive_robot_180 = 0.7,
            attack_passive_robot_left = 0.7, attack_passive_robot_neg180 = 0.7, attack_passive_robot_right = 0.7, channel_loop = 2.03,
            channel_windup = 1.37, dance_cycle = 2.37, dance_intro = 4.47, death = 3.8,
            homeguard = 0.9, idle1 = 3.37, idle2 = 16.7, idle_in = 8.13,
            joke1 = 5.63, knockup = 1.03, recall1 = 8.7, recall_winddown = 2.7,
            renata_base_laugh1 = 6.77, run = 3.23, run1_boots = 3.23, run1_fast_weapon = 3.23,
            spell1_activate = 0.97, spell1_fling_back = 0.17, spell1_fling_back_into_idle = 1.5, spell1_fling_back_into_run = 1.5,
            spell1_fling_back_short = 0.17, spell1_fling_forward = 0.17, spell1_fling_forward_into_idle = 1.5, spell1_fling_forward_into_run = 1.5,
            spell1_fling_forward_short = 0.17, spell1_fling_left = 0.17, spell1_fling_left_into_idle = 1.87, spell1_fling_left_into_run = 1.5,
            spell1_fling_left_short = 0.17, spell1_fling_right = 0.17, spell1_fling_right_into_idle = 1.5, spell1_fling_right_into_run = 1.5,
            spell1_fling_right_short = 0.17, spell1_idle = 1.03, spell1_idle_to_base_idle = 2, spell1_to_run = 2.07,
            spell1_walk_back = 2.1, spell1_walk_fwd = 2.17, spell1_walk_left = 2.03, spell1_walk_right = 2.03,
            spell2_idle = 1.1, spell2_run = 1.17, spell2_run_left = 1.13, spell2_run_right = 1.13,
            spell3 = 1, spell3_to_idle = 2.07, spell3_to_run_0 = 1.57, spell3_to_run_left = 1.57,
            spell3_to_run_right = 1.63, spell4 = 2.7, spell4_into_idle = 0.53, spell4_walk = 2.7,
            spell4_walk_into_walk = 0.5, taunt = 6.03, weapon_idle1 = 3.37, weapon_idle_in = 2.87,
            weapon_idle_to_idle = 3.03, weapon_run1 = 3.23, weapon_run_fast_putaway = 3.23, weapon_run_putaway = 3.23,
        },
        impact = { attack1 = 8 },   -- castFrame
    },
    attack = {
        anims = { "attack1" },
        snd = { "sfx_Renata_RenataBasicAttack" },
        missile = { vfx = "Renata_BA_mis", speed = 1800 },
        hit = "Renata_BA_Tar", critHit = "Renata_BA_Tar",
    },
    greet = "vo_Renata_FirstEncounter3DGeneral",
    killVo = "vo_Renata_Kill3DGeneral",
    -- Leverage: her attacks mark one enemy at a time for bonus max-health damage if unmarked; her own abilities
    -- consume the mark (she is her own ally here), capped on monsters (RN.mark / RN.consume)
    passive = {
        name = "Leverage",
        dv = { PercentAmp = 0.1, APToPercentRatio = 0.0002, MonsterDamageCap = 150, PassiveDuration = 6 },
        calc = {
            PercentAmpCalc = function(T, v, c) return T.breakpoints(0.01, 0.0012, { { 6, 0.0013, 0 }, { 9, 0, 0.0013 } }) + v("APToPercentRatio") * T.ap() end,
            PercentAmpCalcSelf = function(T, v, c) return T.breakpoints(0.01, 0.0012, { { 6, 0.0013, 0 }, { 9, 0, 0.0013 } }) + v("APToPercentRatio") * T.ap() end,
        },
        pct = { PercentAmpCalc = true, PercentAmpCalcSelf = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Handshake: roots the first enemy hit; recast throws it PullDistance past her toward the aim, hurting (and, if it
    -- is a champion, stunning) the enemies it hits on the way (RN.handshake / RN.fling)
    Q = {
        name = "Handshake", spell = "RenataQ",
        kind = "custom",
        cd = 16, cost = 80, cast = 0.25, anim = "spell1_activate", range = 900, width = 70, speed = 1450,
        snd = { cast = "sfx_Renata_RenataQ_OnMissileLaunch", hit = false },
        vo = "vo_Renata_RenataQ_cast3D", voChance = 0.3,
        dv = { Damage = { 35, 80, 125, 170, 215, 260, 305 }, RootDuration = 1, SelfSlow = -0.3, StunDuration = 0.5, PullDistance = 275, APRatio = 0.8 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx) RN.handshake(T, ctx) end,
        recast = function(T, rc, player, aim) return RN.fling(T, player, aim) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bailout on herself: attack and move speed growing to double over the duration, takedowns refresh it; a lethal
    -- hit instead fills her health, which decays over 3 s unless a takedown sets it to TriumphPercent (RN.lethal)
    W = {
        name = "Bailout", spell = "RenataW",
        kind = "self",
        cd = { 24, 28, 27, 26, 25, 24, 10 }, cost = 80, cast = 0.25, anim = "spell3", range = 800,
        vfx = { cast = "Renata_W_Cas" },
        snd = { cast = "sfx_Renata_RenataW_OnCast", hit = false },
        vo = "vo_Renata_RenataW_cast3D", voChance = 0.3,
        dv = { Duration = 5, BonusAttackSpeed = { 5, 10, 15, 20, 25, 30, 35 }, BonusMoveSpeed = { 7.5, 10, 12.5, 15, 17.5, 20, 22.5 }, APToPercentRatio = 0.01, TriumphPercent = 20, TicksBeforeDeath = 10, MaxStatMultiplier = 2, TicksPerSecond = 4, TagDuration = 6 },
        calc = {
            ASCalc = function(T, v, c) return (v("BonusAttackSpeed") + v("APToPercentRatio") * T.ap()) * (0.01) end,
            MSCalc = function(T, v, c) return (v("BonusMoveSpeed") + v("APToPercentRatio") * T.ap()) * (0.01) end,
            FinalASCalc = function(T, v, c) return (v("BonusAttackSpeed") + v("APToPercentRatio") * T.ap()) * (0.02) end,
            FinalMSCalc = function(T, v, c) return (v("BonusMoveSpeed") + v("APToPercentRatio") * T.ap()) * (0.02) end,
        },
        pct = { ASCalc = true, MSCalc = true, FinalASCalc = true, FinalMSCalc = true },
        fire = function(T, ctx) RN.bailout(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Loyalty Program: two canisters to the spot, damaging and slowing what they pass and land near; shields her
    E = {
        name = "Loyalty Program", spell = "RenataE",
        kind = "custom",
        cd = { 14, 14, 13, 12, 11, 10, 10 }, cost = { 70, 80, 90, 100, 110, 120 }, cast = 0.25, anim = "spell3", range = 800, width = 110, speed = 1450,
        snd = { hit = false },
        vo = "vo_Renata_RenataE_cast3D", voChance = 0.3,
        dv = { Damage = { 35, 65, 95, 125, 155, 185, 215 }, SlowPercent = 30, ShieldValue = { 35, 50, 65, 80, 95, 110, 125 }, ShieldDuration = 3, SlowDuration = 2, InitialAoE = 325, EndAoE = 225, ShieldAPRatio = 0.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + 0.55 * T.ap() end,
            ShieldCalc = function(T, v, c) return v("ShieldValue") + v("ShieldAPRatio") * T.ap() end,
        },
        fire = function(T, ctx) RN.loyalty(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hostile Takeover: a wide wave; enemies it reaches are Berserked (Isaac's charm: they turn on each other)
    R = {
        name = "Hostile Takeover", spell = "RenataR",
        kind = "custom",
        cd = { 150, 150, 130, 110, 10, 10, 10 }, cost = 100, cast = 0.75, anim = "spell4", range = 2000, width = 325, speed = 1200,
        snd = { cast = "sfx_Renata_RenataR_OnCast", hit = false },
        vo = "vo_Renata_RenataR_cast3D", voChance = 0.8,
        dv = { BerserkDuration = { 0.75, 1.25, 1.75, 2.25, 2.75, 3.25, 3.75 }, BonusAttackSpeed = 1 },
        fire = function(T, ctx) RN.takeover(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = {} end,
        onAutoHit = function(T, player, t) RN.mark(T, player, t) end,
        onLethal = function(T, player) return RN.lethal(T, player) end,
        onKill = function(T, player, npc) RN.takedown(T, player) end,
        tick = function(T, player)
            local p = RN.p(T)
            if p.mark then
                p.mark.left = p.mark.left - 1
                if p.mark.left <= 0 or not p.mark.e:Exists() or p.mark.e:IsDead() then T.vfxStop(p.mark.fx); p.mark = nil end
            end
            if p.held and not T.state().s.Q.recast then T.vfxStop(p.held.tether); p.held = nil end
            RN.flyTick(T, player)
            RN.wTick(T, player)
        end,
        newRoom = function(T)
            local p = RN.p(T)
            p.mark, p.held, p.fly = nil, nil, nil
        end,
    },
}) D = kit.def
