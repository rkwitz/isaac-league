-- Evelynn. Numbers from ../reference/league/evelynn (scripts/champ_info.py evelynn), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

-- Evelynn. Demon Shade: 4 s after her last attack or cast (1.5 s after a champion hurts her, 1.25 s after Last
-- Caress) she slips into it: healing while low, camouflaged (a ghostly model) from level 6, Whiplash refreshed and
-- empowered. Attacking or casting (not Allure) drops it.
local EV = {}

function EV.act(T, reset)
    local p = T.state().p
    p.shadeAt = T.frame() + T.frames(reset or D.passive.dv.DemonShadeTimer)
    if p.shade then
        p.shade = false
        T.vfx("Evelynn_invis_exit_cas", { model = true })
        T.vfx("Evelynn_P_Stealth_Exit", { model = true })
        T.play("sfx_Evelynn_EvelynnStealthRing_OnBuffDeactivate", 0.6)
    end
end

-- Hate Spike's mark (the next 3 attacks or abilities on the unit add TotalBonusDamage) and Allure's curse, both
-- spent by her hits
function EV.onHit(player, e, fromQ1)
    if not e or e.isGrid then return end
    local p = T.state().p
    local h = GetPtrHash(e)
    local m = p.qMarks[h]
    if m and not fromQ1 then
        T.damage(player, e, T.calc(D.Q, "TotalBonusDamage", m.rank), "magic")
        T.vfx("Evelynn_Q_Tar", { follow = e, height = T.midHeight(e) })
        m.n = m.n - 1
        if m.n <= 0 then T.vfxStop(m.fx); p.qMarks[h] = nil end
    end
    local w = p.wMarks[h]
    if w then
        p.wMarks[h] = nil
        T.vfxStop(w.fx)
        local sp, r = D.W, w.rank
        T.restoreMana(T.costOf(sp, r))
        T.vfx("Evelynn_W_Heart_Break", { follow = e, height = T.midHeight(e) })
        T.play("sfx_Evelynn_EvelynnW_OnBuffDeactivate", 0.8)
        if T.frame() - w.start >= T.frames(sp.dv.EmpowerTime) then
            local champ = T.isChampion(e)
            T.charm(e, champ and T.val(sp.dv.CharmDuration, r) or T.val(sp.dv.MonsterCharm, r))
            T.vfx("Evelynn_P_Charm_buf", { follow = e, height = T.midHeight(e) + 30, track = 2 })
            T.play("sfx_Evelynn_EvelynnWcharmvfx_OnBuffCast", 0.8)
            if not champ then T.damage(player, e, T.calc(sp, "MonsterDamageTotalTOOLTIP", r), "magic") end
        else
            T.slow(e, sp.dv.SlowAmount, sp.dv.SlowDuration)
        end
    end
end

-- Hate Spike's recast target: the last champion hit, the nearest champion, the last other enemy hit, the nearest
function EV.spikeTarget(player)
    local p = T.state().p
    local near = T.enemiesNear(player.Position, T.lu(D.Q.dv.RecastRange))
    local function inRange(e) for _, x in ipairs(near) do if x == e then return true end end end
    if p.lastChamp and T.validTarget(p.lastChamp) and inRange(p.lastChamp) then return p.lastChamp end
    local best, bd
    for _, e in ipairs(near) do
        if T.isChampion(e) then local d = e.Position:Distance(player.Position); if not bd or d < bd then best, bd = e, d end end
    end
    if best then return best end
    if p.lastOther and T.validTarget(p.lastOther) and inRange(p.lastOther) then return p.lastOther end
    for _, e in ipairs(near) do local d = e.Position:Distance(player.Position); if not bd or d < bd then best, bd = e, d end end
    return best
end

local kit = T.define("evelynn", {
    base = { hp = 642, hpLvl = 98, regen = 8.5, regenLvl = 0.75, ad = 61, adLvl = 3, armor = 37, armorLvl = 4.7, mr = 32, mrLvl = 2.05, ms = 335, range = 125, as = 0.667, asLvl = 0.021, windupOffset = 0 },
    mana = { 315, 42, 1.622, 0.12 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "evelynn_idle01", run = "evelynn_run", death = "evelynn_death", runSpeed = 220.6,   -- the run clip's own speed (champ_lua.run_speed)
        spawn = "evelynn_recallin_respawn",   -- played in the recall arrival beam
        len = {
            evelynn_attack1 = 2.37, evelynn_attack2 = 2.37, evelynn_attack3 = 2.37, evelynn_channel = 0.7,
            evelynn_channelwndup = 1.37, evelynn_crit = 2.37, evelynn_dance = 7.27, evelynn_death = 5.6,
            evelynn_giggle = 1.33, evelynn_idle01 = 4.03, evelynn_idle_var01 = 4.03, evelynn_idlein = 7.97,
            evelynn_joke = 7.2, evelynn_knockup = 0.23, evelynn_knockup_loop = 1.03, evelynn_laugh = 1.83,
            evelynn_recallin = 5.7, evelynn_recallin_hookup01 = 2.97, evelynn_recallin_hookup02 = 2.97, evelynn_recallin_respawn = 1.33,
            evelynn_recallin_respawn_idle_hookup = 2.63, evelynn_recallin_respawn_stealthidle_hookup = 1.07, evelynn_run = 1.03, evelynn_run2 = 1.03,
            evelynn_run_empower_active = 1.03, evelynn_run_homeguard = 1.7, evelynn_run_hurt = 1.03, evelynn_run_turn_0 = 1.03,
            evelynn_run_turn_l_360 = 1.03, evelynn_run_turn_r_360 = 1.03, evelynn_slow_stealth_run = 1.03, evelynn_spell1 = 1.03,
            evelynn_spell1_b_stand_lh = 2, evelynn_spell1_b_stand_rh = 2, evelynn_spell1_b_walking_lh = 1.03, evelynn_spell1_b_walking_rh = 1.03,
            evelynn_spell1_to_run = 1.47, evelynn_spell2 = 0.6, evelynn_spell2_trans_idle = 4.3, evelynn_spell2_trans_nslow_run = 1.37,
            evelynn_spell2_trans_stea_idle = 2.03, evelynn_spell2_trans_stea_run = 1.4, evelynn_spell2_trans_stea_slrun = 1.3, evelynn_spell3 = 2.37,
            evelynn_spell3_empowered = 0.7, evelynn_spell3_empowered_attack = 2.37, evelynn_spell4 = 0.83, evelynn_spell4_out = 0.23,
            evelynn_spell4_runin = 1.4, evelynn_stealth_idle01_in = 1.07, evelynn_stealth_idle01_in_slow = 1.07, evelynn_stealth_idle01_to_stealth_idle = 0.97,
            evelynn_stealth_idle01_var_01 = 2, evelynn_stealth_idle01_var_02 = 5.4, evelynn_stealth_idle_to_steath_run = 1.1, evelynn_stealth_run_haste_transition = 1.6,
            evelynn_stealth_run_transition = 1.3, evelynn_stealth_runhaste = 1.03, evelynn_stun = 1.7, evelynn_taunt = 3.47,
            evelynn_taunt_hookup_idle = 0.9, evelynn_taunt_hookup_stealth = 0.77,
        },
        impact = { evelynn_attack1 = 9, evelynn_attack2 = 9, evelynn_attack3 = 9, evelynn_crit = 9 },   -- castFrame
    },
    attack = {
        anims = { "evelynn_attack1", "evelynn_attack2", "evelynn_attack3" }, crit = "evelynn_crit",
        snd = { "sfx_Evelynn_EvelynnBasicAttack", "sfx_Evelynn_EvelynnBasicAttack2", "sfx_Evelynn_EvelynnBasicAttack3" },
        hit = "{c5416058}", critHit = "Evelynn_BA_Crit_Tar",
    },
    passive = {
        name = "Demon Shade",
        dv = { DemonShadeTimer = 4, StealthDropTimer = 1.5 },
        calc = {
            HealingThresholdTOOLTIP = function(T, v, c) return T.breakpoints(250, 20, {  }) + 2.5 * T.ap() end,
            HealPerSecondTOOLTIP = function(T, v, c) return T.byLevel(15, 150) end,
        },
        ready = function(T) return T.state().p.shade == true end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hate Spike: a dart (800, 2400, 60 wide) at the first enemy for MissileDamage magic, marking it (EV.onHit) for
    -- 4 s; while the 4 s cooldown runs she can recast it 3 times (0.5 s apart): spikes (3000, 90 wide, 680) through
    -- EV.spikeTarget within 550, MissileDamage magic to everything on the line
    Q = {
        name = "Hate Spike", spell = "EvelynnQ",
        kind = "line",
        cd = 4, cost = { 40, 45, 50, 55, 60, 65 }, cast = 0.25, anim = "evelynn_spell1", range = 800, width = 60, speed = 2400,
        dv = { MissileBaseDamage = { 25, 30, 35, 40, 45, 50, 55 }, BonusDamageBase = { 5, 15, 25, 35, 45, 55, 65 }, CooldownRefund = 0.5, HateSpikeBaseDamage = { 20, 25, 30, 35, 40, 45, 50 }, BonusDamageAPRatio = 0.25, HateSpikeAPRatio = 0.25, QStackCount = 3, MarkDuration = 4, RecastRange = 550, SpikeRange = 680, SpikeWidth = 90, SpikeSpeed = 3000, RecastGap = 0.5 },
        calc = {
            MissileDamage = function(T, v, c) return v("HateSpikeBaseDamage") + v("HateSpikeAPRatio") * T.ap() end,
            TotalBonusDamage = function(T, v, c) return v("BonusDamageBase") + v("BonusDamageAPRatio") * T.ap() end,
        },
        dmg = { calc = "MissileDamage", type = "magic" },
        snd = { cast = "sfx_Evelynn_EvelynnQ_OnCast", mis = "sfx_Evelynn_EvelynnQ_OnMissileLaunch", hit = "sfx_Evelynn_EvelynnQ_OnHit" },
        vo = "vo_Evelynn_EvelynnQ_cast3D",
        fire = function(T, ctx)
            local sp = ctx.sp
            T.vfx("Evelynn_Q_Cas", { model = true })
            T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, vfx = "Evelynn_Q_Mis", height = 60,
                spec = { dmg = sp.dmg, vfx = { hit = "Evelynn_Q_HateSpike_tar" }, onHit = function(T, c, e)
                    local p = T.state().p
                    local h = GetPtrHash(e)
                    if p.qMarks[h] then T.vfxStop(p.qMarks[h].fx) end
                    p.qMarks[h] = { e = e, n = sp.dv.QStackCount, rank = c.rank, untilF = T.frame() + T.frames(sp.dv.MarkDuration),
                        fx = T.vfx("Evelynn_Q_Buf", { follow = e, height = T.midHeight(e), track = sp.dv.MarkDuration }) }
                    c.q1 = true
                end } })
            T.state().s.Q.recast = { left = T.frames(sp.cd), n = sp.dv.QStackCount, next = T.frame() + T.frames(sp.dv.RecastGap), text = tostring(sp.dv.QStackCount) }
        end,
        recast = function(T, rc, player, aim)
            if T.locked() or T.frame() < rc.next then return false end
            local sp = D.Q
            local tgt = EV.spikeTarget(player)
            if not tgt then return false end
            EV.act(T)
            rc.n = rc.n - 1
            rc.text = tostring(rc.n)
            rc.next = T.frame() + T.frames(sp.dv.RecastGap)
            if rc.n <= 0 then T.state().s.Q.recast = nil end
            local dir = (tgt.Position - player.Position):Normalized()
            local ctx = { key = "Q", sp = sp, rank = T.rank("Q"), player = player, from = player.Position, dir = dir, aim = tgt.Position, hits = {} }
            T.playAction("evelynn_spell1", 1.4, dir, true)
            T.vfx("Evelynn_Q_Hatespike_Cas", { model = true, dir = dir })
            T.play("sfx_Evelynn_EvelynnQ2_missilelaunch", 0.8)
            T.vo("vo_Evelynn_EvelynnQ2_cast3D", 0.3)
            T.launch(ctx, { range = sp.dv.SpikeRange, speed = sp.dv.SpikeSpeed, width = sp.dv.SpikeWidth, pierce = true, vfx = "Evelynn_Q_HateSpike_Mis", height = 60,
                spec = { dmg = sp.dmg, vfx = { hit = "Evelynn_Q_HateSpike_tar" }, snd = { hit = "sfx_Evelynn_EvelynnQlinemissile_OnHit" } } })
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Allure: curses a monster or champion within 1200-1600 for 5 s; her next hit on it (EV.onHit) refunds the mana
    -- and slows 45% for 0.75 s, or after 2.5 s charms it (Isaac's charm) for CharmDuration (champions) or MonsterCharm
    -- plus MonsterDamageTotalTOOLTIP magic (everything else). The champions' magic-resist cut is skipped.
    W = {
        name = "Allure", spell = "EvelynnW",
        kind = "target",
        cd = { 15, 15, 14, 13, 12, 11, 11 }, cost = { 60, 70, 80, 90, 100, 110 }, cast = 0.15, anim = "evelynn_spell2", range = 1600, speed = 2400,
        dv = { CastRange = { 1200, 1200, 1300, 1400, 1500, 1600, 1200 }, CharmDuration = { 1, 1.25, 1.5, 1.75, 2, 2.25, 2.5 }, MonsterCharm = { 2.75, 3, 3.25, 3.5, 3.75, 4, 4.25 }, MRShred = { 0.325, 0.35, 0.375, 0.4, 0.425, 0.45, 0.475 }, ShredDuration = 4, MonsterDamage = { 200, 250, 300, 350, 400, 450, 500 }, SlowAmount = 0.45, SlowDuration = 0.75, BuffDuration = 5, EmpowerTime = 2.5 },
        calc = {
            MonsterDamageTotalTOOLTIP = function(T, v, c) return v("MonsterDamage") + 0.6 * T.ap() end,
        },
        snd = { cast = "sfx_Evelynn_EvelynnW_OnCast", mis = false, hit = false },
        canCast = function(T, ctx)
            return ctx.target.Position:Distance(ctx.player.Position) <= T.lu(T.val(ctx.sp.dv.CastRange, ctx.rank)) + ctx.target.Size
        end,
        fire = function(T, ctx)
            local sp, e = ctx.sp, ctx.target
            T.vfx("Evelynn_W_Cas", { model = true })
            T.vo(T.isChampion(e) and "vo_Evelynn_EvelynnW_OnEnemy_start" or "vo_Evelynn_EvelynnW_OnSelf_start", 0.6)
            T.launch(ctx, { target = e, speed = sp.speed, vfx = "Evelynn_W_Cas_Mis", height = 60, onArrive = function(T, c, x)
                local p = T.state().p
                local h = GetPtrHash(x)
                if p.wMarks[h] then T.vfxStop(p.wMarks[h].fx) end
                p.wMarks[h] = { e = x, start = T.frame(), rank = c.rank, untilF = T.frame() + T.frames(sp.dv.BuffDuration),
                    fx = T.vfx("Evelynn_W_Mark_Cook", { follow = x, height = T.midHeight(x) + 40, track = sp.dv.BuffDuration }) }
                T.play("sfx_Evelynn_EvelynnWmissile_OnHit", 0.7)
                T.play("sfx_Evelynn_EvelynnW_OnEnemy_Mark_start", 0.7)
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Whiplash: whips an enemy within 210 for BaseDamage plus PercentHealthBaseTOOLTIP of its max health (the % part
    -- capped at 450 on non-champions) and gives SpeedAmount move speed for 2 s. Empowered (by Demon Shade): she dashes
    -- to it from up to 470, hitting it and everything she passes for EmpoweredDamage + PercentHealthEmpoweredTOOLTIP.
    E = {
        name = "Whiplash", spell = "EvelynnE",
        kind = "target",
        cd = 8, cost = { 40, 45, 50, 55, 60, 60 }, cast = 0.25, range = 470,
        dv = { BaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, EmpoweredDamage = { 40, 80, 120, 160, 200, 240, 280 }, BasePercentHealth = 3, EmpoweredPercentHealth = 4, MonsterCap = 450, SpeedAmount = { 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55 }, SpeedDuration = 2, WhipRange = 210, DashSpeed = 1500 },
        calc = {
            PercentHealthBaseTOOLTIP = function(T, v, c) return (v("BasePercentHealth") + 0.015 * T.ap()) * (0.01) end,
            PercentHealthEmpoweredTOOLTIP = function(T, v, c) return (v("EmpoweredPercentHealth") + 0.025 * T.ap()) * (0.01) end,
        },
        pct = { PercentHealthBaseTOOLTIP = true, PercentHealthEmpoweredTOOLTIP = true },
        snd = { cast = false, mis = false, hit = false },
        canCast = function(T, ctx)
            if T.state().p.eEmp then return true end
            return ctx.target.Position:Distance(ctx.player.Position) <= T.lu(ctx.sp.dv.WhipRange) + ctx.target.Size + ctx.player.Size
        end,
        fire = function(T, ctx)
            local sp, p, player, r = ctx.sp, T.state().p, ctx.player, ctx.rank
            local emp = p.eEmp
            p.eEmp = false
            T.vfxStop(p.eFx); p.eFx = nil
            local function whip(e)
                ctx.hits = ctx.hits or {}
                T.hit(ctx, e, 1, { dmg = { calc = emp and "EmpoweredDamage" or "BaseDamage", type = "magic" },
                    vfx = { hit = emp and "Evelynn_E_Empowered_Tar" or "Evelynn_E_Tar" }, snd = { hit = emp and "sfx_Evelynn_EvelynnE2_OnHit" or "sfx_Evelynn_EvelynnE_OnHit" } })
                T.maxHpDamage(player, e, T.calc(sp, emp and "PercentHealthEmpoweredTOOLTIP" or "PercentHealthBaseTOOLTIP", r), "magic", sp.dv.MonsterCap)
            end
            T.buff("Whiplash", { ms = T.val(sp.dv.SpeedAmount, r), seconds = sp.dv.SpeedDuration })
            if emp then
                T.playAction("evelynn_spell3_empowered", 1, ctx.dir, false)
                T.play("sfx_Evelynn_EvelynnE2_OnCast", 0.9)
                T.vo("vo_Evelynn_EvelynnE2_cast3D", 0.5)
                local trail = T.vfx("Evelynn_E_Empowered_Trail", { model = true, track = 0.6 })
                T.dash(ctx, ctx.target.Position, sp.dv.DashSpeed, { target = ctx.target, hitPath = true,
                    spec = { dmg = { calc = "EmpoweredDamage", type = "magic" }, vfx = { hit = "Evelynn_E_Empowered_Tar" }, snd = { hit = false },
                        onHit = function(T, c, e) T.maxHpDamage(player, e, T.calc(sp, "PercentHealthEmpoweredTOOLTIP", r), "magic", sp.dv.MonsterCap) end },
                    onEnd = function(T, c)
                        T.vfxStop(trail)
                        T.play("sfx_Evelynn_EvelynnE2_empowered_attack", 0.9)
                        T.vfx("Evelynn_E_Empowered", { model = true })
                        if T.validTarget(ctx.target) and not (c.hits and c.hits[GetPtrHash(ctx.target)]) then whip(ctx.target) end
                    end })
            else
                T.playAction("evelynn_spell3", 1, ctx.dir, true)
                T.play("sfx_Evelynn_EvelynnE_OnCast", 0.9)
                T.vo("vo_Evelynn_EvelynnE_cast3D", 0.4)
                T.vfx("Evelynn_E_Swipe", { model = true, dir = ctx.dir })
                whip(ctx.target)
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Last Caress: a 180 degree, 500 cone (the wiki's) in front of her for Damage magic, CritDamage on enemies under
    -- 30% health; she's untargetable and blinks 700 back, and Demon Shade comes back after 1.25 s
    R = {
        name = "Last Caress", spell = "EvelynnR",
        kind = "cone",
        cd = { 120, 120, 100, 80, 70, 80, 80 }, cost = 100, cast = 0.35, anim = "evelynn_spell4", range = 500, angle = 180,
        dv = { CritMultiplier = 2.4, PassiveReset = 1.25, BaseDamage = { 0, 125, 250, 375, 500, 650, 775 }, CritTreshold = 0.3, BlinkDistance = 700, BlinkSpeed = 1400, Untargetable = 0.85 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 0.75 * T.ap() end,
            CritDamage = function(T, v, c) return (c("Damage")) * (v("CritMultiplier")) end,
        },
        snd = { cast = "sfx_Evelynn_EvelynnR_OnCast", mis = false, hit = false },
        vo = "vo_Evelynn_EvelynnR_cast3D",
        fire = function(T, ctx)
            local sp, player, r, p = ctx.sp, ctx.player, ctx.rank, T.state().p
            p.rUntil = T.frame() + T.frames(sp.dv.Untargetable)
            T.vfx("Evelynn_R_cas", { model = true, dir = ctx.dir })
            T.vfx("Evelynn_R_Swipe", { model = true, dir = ctx.dir })
            for _, e in ipairs(T.inCone(player.Position, ctx.dir, sp.range, sp.angle)) do
                if not e.isGrid then
                    local hp, max = T.leagueHp(e)
                    local low = max > 0 and hp / max < sp.dv.CritTreshold
                    T.hit(ctx, e, 1, { dmg = { calc = low and "CritDamage" or "Damage", type = "magic" },
                        vfx = { hit = low and "Evelynn_R_Tar_Crit" or "Evelynn_R_Tar" }, snd = { hit = low and "sfx_Evelynn_EvelynnR_OnHit_crit" or "sfx_Evelynn_EvelynnR_OnHit_basic" } })
                end
            end
            local to = Game():GetRoom():GetClampedPosition(player.Position - ctx.dir * T.lu(sp.dv.BlinkDistance), 20)
            local trail = T.vfx("Evelynn_R_Trail", { model = true, track = 0.6 })
            T.dash(ctx, to, sp.dv.BlinkSpeed, { onEnd = function()
                T.vfxStop(trail)
                T.vfx("Evelynn_R_Landing", { model = true })
                T.playAction("evelynn_spell4_out", 1, nil, true)
            end })
            EV.act(T, sp.dv.PassiveReset)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { qMarks = {}, wMarks = {}, shadeAt = 0, shade = false } end,
        onCast = function(T, ctx)
            if ctx.key ~= "W" then EV.act(T) end
        end,
        attackAnim = function(T, n, player, t)
            EV.act(T)
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            if t.isGrid then return end
            local p = T.state().p
            if T.isChampion(t) then p.lastChamp = t else p.lastOther = t end
            EV.onHit(player, t, false)
        end,
        onSpellHit = function(T, ctx, e)
            if e.isGrid then return end
            local p = T.state().p
            if T.isChampion(e) then p.lastChamp = e else p.lastOther = e end
            EV.onHit(ctx.player, e, ctx.q1 == true)   -- the dart doesn't spend the mark it just put on
        end,
        mitigate = function(T, player, dmg, flags, source)
            local e = source and source.Entity
            local s = e and (e.SpawnerEntity or e)
            if s and s:ToNPC() and T.isChampion(s) then EV.act(T, D.passive.dv.StealthDropTimer) end
            return dmg
        end,
        ignoreHit = function(T, player, amount, flags, source)
            return (T.state().p.rUntil or 0) > T.frame()
        end,
        ghost = function()
            local K = T.state()
            return K and K.p.shade and T.level() >= 6 or false
        end,
        locomotion = function(T, moving)
            local p = T.state().p
            if p.shade and T.level() >= 6 then
                if moving then return "evelynn_slow_stealth_run", 365.5 end
                return "evelynn_stealth_idle01_var_01", 365.5
            end
        end,
        tick = function(T, player)
            local p = T.state().p
            local now = T.frame()
            if not p.shade and now >= p.shadeAt and not T.locked() then
                p.shade = true
                local K = T.state()
                if T.rank("E") > 0 then
                    K.s.E.cd = 0
                    if not p.eEmp then
                        p.eEmp = true
                        p.eFx = T.vfx("Evelynn_E_Empowered_Buf", { model = true, track = 600 })
                    end
                end
                T.vfx("Evelynn_invis_cas", { model = true })
                T.play("sfx_Evelynn_EvelynnStealthRing_OnBuffActivate", 0.6)
                if T.level() >= 6 then T.vo("vo_Evelynn_EvelynnStealth_activate", 0.3) end
            end
            if p.shade and T.H.hp < T.calc(D.passive, "HealingThresholdTOOLTIP", 1) then
                T.heal(player, T.calc(D.passive, "HealPerSecondTOOLTIP", 1) / T.FPS)
                if now % T.frames(1) == 0 then T.vfx("Evelynn_P_Heal_tar", { model = true }) end
            end
            for h, m in pairs(p.qMarks) do if now > m.untilF or not T.validTarget(m.e) then T.vfxStop(m.fx); p.qMarks[h] = nil end end
            for h, w in pairs(p.wMarks) do
                if now > w.untilF or not T.validTarget(w.e) then T.vfxStop(w.fx); p.wMarks[h] = nil
                elseif now - w.start == T.frames(D.W.dv.EmpowerTime) then
                    T.play("sfx_Evelynn_EvelynnW_OnEnemy_Mark_ready", 0.7)
                    T.vfx("Evelynn_W_Fizz_Mark", { follow = w.e, height = T.midHeight(w.e) + 40 })
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.qMarks, p.wMarks, p.lastChamp, p.lastOther = {}, {}, nil, nil
            if p.eEmp then p.eFx = T.vfx("Evelynn_E_Empowered_Buf", { model = true, track = 600 }) end
        end,
    },
}) D = kit.def
