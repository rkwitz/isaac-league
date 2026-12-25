-- Kha'Zix. Numbers from ../reference/league/khazix (scripts/champ_info.py khazix), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local KZ = {}
KZ.SHOW_ISO = 2500                                       -- wiki: Isolated marks show within 2500
KZ.Q_EVO_RANGE, KZ.AA_EVO = 375, 50                      -- KhazixQLong castRange; wiki: +50 attack range evolved
KZ.W_RANGE, KZ.W_SPEED, KZ.W_WIDTH = 1025, 1700, 70      -- KhazixWMissile
KZ.W_BLAST, KZ.W_CONE = 275, 28                          -- wiki: 275 blast; KhazixWLong castConeAngle across the 3 spikes
KZ.E_RANGE, KZ.E_SPEED = 700, 1000                       -- wiki: 700 (evolved EvolvedLeapRange); the leap's speed is a guess
KZ.R_EVO_WINDOW = 10                                     -- evolved tooltip: "twice within 10 seconds"
KZ.NAMES = { Q = "Evolved Reaper Claws", W = "Evolved Spike Racks", E = "Evolved Wings", R = "Evolved Adaptive Cloaking" }

-- Isolated: no other enemy within IsolationRange of it
function KZ.isolated(T, e)
    local r = T.lu(D.passive.dv.IsolationRange)
    for _, o in ipairs(T.enemiesNear(e.Position, r + 40)) do
        if not o.isGrid and GetPtrHash(o) ~= GetPtrHash(e) and T.validTarget(o) and o.Position:Distance(e.Position) <= r then return false end
    end
    return true
end
function KZ.evo(T, k) local p = T.state().p; return p.evo[k] == true end
function KZ.points(T)
    local p = T.state().p
    local n = T.val(D.R.dv.EvolutionsAvailable, T.rank("R"))
    for _ in pairs(p.evo) do n = n - 1 end
    return n
end

-- the evolved tooltip when that ability has evolved
function KZ.tip(sp, base, evolved)
    return function(T, rank, fmtF)
        return T.tipText(setmetatable({ tip = KZ.evo(T, sp) and evolved or base }, { __index = D[sp] }), rank, fmtF)
    end
end

-- Unseen Threat: his next attack deals TotalDamage magic and slows
function KZ.unseen(T)
    local p = T.state().p
    if p.unseen then return end
    p.unseen = true
    p.unseenFx = { T.vfx("Khazix_P_Buf_Left", { model = true, track = 999 }), T.vfx("Khazix_P_Buf_Right", { model = true, track = 999 }) }
end
function KZ.spendUnseen(T)
    local p = T.state().p
    p.unseen = false
    for _, id in ipairs(p.unseenFx or {}) do T.vfxStop(id) end
    p.unseenFx = nil
end

-- Void Spike: a spike to the first enemy, bursting in KZ.W_BLAST; heals him if he's in it; evolved, three spikes
-- that slow
function KZ.spike(T, ctx, dir, healed)
    local player, sp, r = ctx.player, ctx.sp, ctx.rank
    local c = { key = "W", sp = sp, rank = r, player = player, dir = dir }
    local m = T.launch(c, { dir = dir, range = KZ.W_RANGE, speed = KZ.W_SPEED, width = KZ.W_WIDTH, vfx = "Khazix_W_Mis", height = 70 })
    local function burst(at)
        T.vfx("Khazix_W_Tar", { pos = at })
        T.play("sfx_Khazix_KhazixWMissile_hit", 0.8)
        local evo = KZ.evo(T, "W")
        for _, e in ipairs(T.enemiesNear(at, T.lu(KZ.W_BLAST))) do
            if not e.isGrid and T.validTarget(e) then
                T.damage(player, e, T.calc(sp, "BaseDamage", r), "physical", true)
                T.vfx("Khazix_W_AZ_tar_01", { follow = e, height = T.midHeight(e) })
                if evo then
                    local iso = KZ.isolated(T, e)
                    T.slow(e, (iso and sp.dv.IsolatedSlowPercentage or sp.dv.SlowPercentage) / 100, iso and sp.dv.IsolatedSlowDuration or sp.dv.SlowDuration)
                end
            end
        end
        if not healed.done and player.Position:Distance(at) <= T.lu(KZ.W_BLAST) + player.Size then
            healed.done = true
            T.heal(player, T.calc(sp, "HealAmount", r))
            T.vfx("Khazix_W_Heal", { model = true })
            T.play("sfx_Khazix_KhazixWSelfHealing_buffactivate", 0.7)
        end
    end
    m.onArrive = function(T, cc, e) burst(e.Position) end
    m.onEnd = function(T) burst(m.pos) end
end

-- Void Assault's stealth: invisible (enemies lose him: Isaac's confusion), faster, and Unseen Threat
function KZ.stealth(T)
    local p, dv = T.state().p, D.R.dv
    local evo = KZ.evo(T, "R")
    local secs = evo and dv.EvolvedStealthDuration or dv.StealthDuration
    T.vfxStop(p.invisFx)
    p.invis = T.frames(secs)
    p.invisFx = T.vfx("Khazix_R_Invisible", { model = true, track = secs })
    T.vfx(evo and "Khazix_R_Evo2_Invisible_Cas" or "Khazix_R_Cas", { model = true })
    T.play("sfx_Khazix_KhazixRStealth_buffactivate", 0.9)
    T.buff("VoidAssault", { ms = dv.BonusMovementSpeedPercent, seconds = secs })
    KZ.unseen(T)
end

local kit = T.define("khazix", {
    base = { hp = 643, hpLvl = 99, regen = 7.5, regenLvl = 0.75, ad = 60, adLvl = 3.1, armor = 32, armorLvl = 4.2, mr = 32, mrLvl = 2.05, ms = 345, range = 125, as = 0.668, asLvl = 0.027, windupOffset = -0.0995 },
    mana = { 327, 40, 1.518, 0.1 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "khazix_idle1", run = "khazix_run", death = "khazix_death", runSpeed = 293.5,   -- the run clip's own speed (feet) x skin scale
        spawn = "khazix_recall_winddown",   -- played in the recall arrival beam
        len = {
            khazix_attack1 = 1.57, khazix_attack2 = 1.57, khazix_attack_passive = 1.57, khazix_bbs = 0.37,
            khazix_channel_loop = 1.03, khazix_channel_transition = 0.4, khazix_channel_wndup = 1.03, khazix_crit = 1.57,
            khazix_dance1 = 5.83, khazix_dance2 = 5.1, khazix_death = 2.33, khazix_evo2e = 2.03,
            khazix_evo2q = 2.03, khazix_evo2r = 2.03, khazix_evo2w = 2.03, khazix_evo_overrides = 1.03,
            khazix_idle1 = 8.03, khazix_idle2 = 4.1, khazix_idle3 = 4.6, khazix_idle4 = 1.67,
            khazix_idle_leadin1 = 0.73, khazix_idle_leadin2 = 0.73, khazix_idle_leadin3 = 1.5, khazix_joke = 6.1,
            khazix_knockup = 1.5, khazix_laugh = 3, khazix_npc_spawn = 1.03, khazix_recall_loop = 1.03,
            khazix_recall_winddown = 0.93, khazix_recall_windup = 2.6, khazix_run = 1.03, khazix_runbrush = 1.03,
            khazix_runfast1 = 1.03, khazix_runfast2 = 1.03, khazix_runfastfly = 3.03, khazix_runfly = 2.37,
            khazix_runheadtwitch = 2.03, khazix_runwingjitter = 1.03, khazix_spell1 = 1.37, khazix_spell1_evo = 1.03,
            khazix_spell2 = 1.37, khazix_spell2_evo = 1.37, khazix_spell3 = 1.03, khazix_spell3_evo = 1.03,
            khazix_spell3_evo_landing = 1, khazix_spell3_evo_standup = 1.7, khazix_spell3_landing = 1, khazix_spell3_standup = 1.63,
            khazix_stunned = 3.37, khazix_taunt = 5.6,
        },
        impact = { khazix_attack1 = 9, khazix_attack2 = 9, khazix_crit = 9, khazix_attack_passive = 9 },   -- castFrame
    },
    attack = {
        anims = { "khazix_attack1", "khazix_attack2" }, crit = "khazix_crit",
        snd = { "sfx_Khazix_KhazixBasicAttack", "sfx_Khazix_KhazixBasicAttack2" },
        hit = "Khazix_BA_Tar", critHit = "Khazix_BA_Tar",
    },
    greet = "vo_Khazix_Move2DStandard",
    killVo = "vo_Khazix_Laugh3DGeneral",
    -- Unseen Threat: given by Void Assault and on walking into a room unseen (Isaac has no vision to lose); enemies
    -- with no other enemy within IsolationRange are Isolated (KZ.isolated), marked within 2500
    passive = {
        name = "Unseen Threat",
        dv = { SlowAmount = 0.25, SlowDuration = 2, IsolationRange = 375, BonusADRatio = 0.5 },
        calc = {
            TotalDamage = function(T, v, c) return T.levelTable({ 22, 29, 36, 43, 50, 57, 64, 71, 78, 85, 92, 99, 106, 113, 120, 127, 134, 141 }) + v("BonusADRatio") * T.bonusAd() end,
        },
        ready = function(T) local K = T.state(); return K ~= nil and K.p.unseen == true end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Taste Their Fear: a slash at an enemy within 325 (375 evolved), IsoDamage if Isolated; evolved, an Isolated
    -- target takes 45% off the cooldown and his attacks reach 50 further
    Q = {
        name = "Taste Their Fear", spell = "KhazixQ",
        kind = "target",
        cd = 4, cost = 20, cast = 0.25, anim = "khazix_spell1", range = 325,
        snd = { cast = false, mis = false, hit = false },
        dv = { EvolutionIsolationCDRPercentage = 45, BonusADRatio = 1.05, Effect1Amount = { 80, 80, 105, 130, 155, 180, 180 }, Effect2Amount = 110, Effect3Amount = 50, Effect4Amount = 45 },
        calc = {
            BaseDamage = function(T, v, c) return v("Effect1Amount") + v("BonusADRatio") * T.bonusAd() end,
            IsoDamage = function(T, v, c) return (c("BaseDamage")) * (2.1) end,
        },
        canCast = function(T, ctx)
            local evo = KZ.evo(T, "Q")
            ctx.sp.anim = evo and "khazix_spell1_evo" or "khazix_spell1"
            T.vfx(evo and "Khazix_Q_Evo2_WeaponTrail" or "Khazix_Q_WeaponTrail", { model = true })
            T.vo(evo and "vo_Khazix_KhazixQLong_cast3D" or "vo_Khazix_KhazixQ_cast3D", 0.5)
            return true
        end,
        fire = function(T, ctx)
            local player, sp, e, r = ctx.player, ctx.sp, ctx.target, ctx.rank
            if not T.validTarget(e) then return end
            local iso, evo = KZ.isolated(T, e), KZ.evo(T, "Q")
            T.damage(player, e, T.calc(sp, iso and "IsoDamage" or "BaseDamage", r), "physical", true)
            local fx = iso and "SingleEnemy_Tar" or "MultiEnemy_Tar"
            T.vfx(evo and "Khazix_Q_Evo2_" .. fx or "Khazix_Q_" .. fx, { follow = e, height = T.midHeight(e) })
            T.play(iso and "sfx_Khazix_KhazixQ_hit3" or "sfx_Khazix_KhazixQ_hit2", 0.9)
            if evo and iso then local st = T.state().s.Q; st.cd = math.floor(st.cd * (1 - sp.dv.EvolutionIsolationCDRPercentage / 100)) end
        end,
        tip = KZ.tip("Q", "League's tooltip text (taken out of the history)",
            "League's tooltip text (taken out of the history)"),
    },
    -- Void Spike: KZ.spike, three across 28 degrees evolved
    W = {
        name = "Void Spike", spell = "KhazixW",
        kind = "custom",
        cd = 9, cost = { 55, 60, 65, 70, 75, 80 }, cast = 0.25, anim = "khazix_spell2", range = KZ.W_RANGE, width = KZ.W_WIDTH, speed = KZ.W_SPEED,
        snd = { cast = false, mis = false, hit = false },
        dv = { BaseHeal = { 35, 55, 75, 95, 115, 135, 155 }, HealAPRatio = 0.5, SlowPercentage = 40, SlowDuration = 2.25, IsolatedSlowPercentage = 60, IsolatedSlowDuration = 2.25, Effect1Amount = { 75, 75, 105, 135, 165, 195, 195 }, Effect2Amount = { 35, 55, 75, 95, 115, 135, 155 }, Effect3Amount = 40, Effect4Amount = 2.25, Effect6Amount = 2.25, Effect7Amount = 60 },
        calc = {
            BaseDamage = function(T, v, c) return v("Effect1Amount") + 1 * T.bonusAd() end,
            HealAmount = function(T, v, c) return v("BaseHeal") + v("HealAPRatio") * T.ap() end,
        },
        canCast = function(T, ctx)
            local evo = KZ.evo(T, "W")
            ctx.sp.anim = evo and "khazix_spell2_evo" or "khazix_spell2"
            T.vo(evo and "vo_Khazix_KhazixWLong_cast3D" or "vo_Khazix_KhazixW_cast3D", 0.5)
            return true
        end,
        fire = function(T, ctx)
            local healed = {}
            if KZ.evo(T, "W") then
                for i = -1, 1 do
                    local a = math.rad(KZ.W_CONE / 2) * i
                    local c, s = math.cos(a), math.sin(a)
                    KZ.spike(T, ctx, Vector(ctx.dir.X * c - ctx.dir.Y * s, ctx.dir.X * s + ctx.dir.Y * c), healed)
                end
            else
                KZ.spike(T, ctx, ctx.dir, healed)
            end
        end,
        tip = KZ.tip("W", "League's tooltip text (taken out of the history)",
            "League's tooltip text (taken out of the history)"),
    },
    -- Leap: to a point within 700 (EvolvedLeapRange evolved), TotalDamage within 300 where he lands; evolved, a
    -- champion kill refreshes it
    E = {
        name = "Leap", spell = "KhazixE",
        kind = "custom",
        cd = { 22, 20, 18, 16, 14, 12, 12 }, cost = 50, cast = 0.25, anim = "khazix_spell3", range = KZ.E_RANGE, radius = 300,
        snd = { cast = false, mis = false, hit = false },
        dv = { EvolvedLeapRange = 1000, BaseDamage = { 30, 65, 100, 135, 170, 205, 240 }, ADRatio = 0.4, Effect1Amount = { 30, 65, 100, 135, 170, 205, 240 }, Effect2Amount = { 25, 30, 35, 40, 45, 50, 55 }, Effect3Amount = 10, Effect4Amount = 2.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("Effect1Amount") + 0.4 * T.bonusAd() end,
        },
        canCast = function(T, ctx)
            local evo = KZ.evo(T, "E")
            ctx.sp.anim = evo and "khazix_spell3_evo" or "khazix_spell3"
            T.vo(evo and "vo_Khazix_KhazixELong_cast3D" or "vo_Khazix_KhazixE_cast3D", 0.5)
            return true
        end,
        fire = function(T, ctx)
            local player, sp, r = ctx.player, ctx.sp, ctx.rank
            local evo = KZ.evo(T, "E")
            local to = T.room():GetClampedPosition(ctx.point or ctx.aim, 10)
            T.vfx("Khazix_E_Jump_Puff", { pos = player.Position })
            T.play("sfx_Khazix_KhazixE_missilelaunch", 0.9)
            local trail = T.vfx("Khazix_E_WeaponTrails", { model = true, track = 1 })
            T.dash(ctx, to, KZ.E_SPEED, { onEnd = function(T, c, at)
                T.vfxStop(trail)
                T.vfx("Khazix_E_Land", { pos = at })
                if evo then T.vfx("Khazix_E_Evo2_Slime", { pos = at }) end
                T.playAction(evo and "khazix_spell3_evo_landing" or "khazix_spell3_landing", 1, nil, true)
                T.play("sfx_Khazix_KhazixE_hit", 0.9)
                for _, e in ipairs(T.enemiesNear(at, T.lu(sp.radius))) do
                    if not e.isGrid and T.validTarget(e) then
                        T.damage(player, e, T.calc(sp, "TotalDamage", r), "physical", true)
                        T.vfx("Khazix_E_Tar", { follow = e, height = T.midHeight(e) })
                    end
                end
            end })
        end,
        tip = KZ.tip("E", "League's tooltip text (taken out of the history)",
            "League's tooltip text (taken out of the history)"),
    },
    -- Void Assault: invisible for StealthDuration s (EvolvedStealthDuration evolved) with BonusMovementSpeedPercent
    -- move speed and Unseen Threat; recast once (twice evolved) within RecastWindow s, RecastCD s apart. Its ranks
    -- give the Evolutions
    R = {
        name = "Void Assault", spell = "KhazixR",
        kind = "self", cdAfter = true,
        cd = { 100, 100, 85, 70, 70, 70, 70 }, cost = 100,
        snd = { cast = false, mis = false, hit = false },
        dv = { StealthDuration = 1.25, RecastWindow = 12, BonusMovementSpeedPercent = 0.4, EvolutionsAvailable = { 0, 1, 2, 3, 3, 3, 3 }, EvolvedStealthDuration = 2, RecastCD = 2, NumberOfCasts = 2, EvolvedNumberOfCasts = 3 },
        fire = function(T, ctx)
            local evo = KZ.evo(T, "R")
            KZ.stealth(T)
            T.state().s.R.recast = { left = T.frames(evo and KZ.R_EVO_WINDOW or ctx.sp.dv.RecastWindow), text = "R",
                casts = (evo and ctx.sp.dv.EvolvedNumberOfCasts or ctx.sp.dv.NumberOfCasts) - 1,
                ready = T.frame() + T.frames(ctx.sp.dv.RecastCD), onExpire = function(T) T.startCd("R") end }
        end,
        recast = function(T, rc, player, aim)
            if T.frame() < rc.ready then return false end
            KZ.stealth(T)
            rc.casts = rc.casts - 1
            rc.ready = T.frame() + T.frames(D.R.dv.RecastCD)
            if rc.casts <= 0 then T.state().s.R.recast = nil; T.startCd("R") end
            return true
        end,
        tip = KZ.tip("R", "League's tooltip text (taken out of the history)",
            "League's tooltip text (taken out of the history)"),
    },
    hooks = {
        keep = { "evo" },   -- saved with the run (main.lua S.packKit)
        kept = function(T, p)
            if p.evo.Q then D.Q.range = KZ.Q_EVO_RANGE end
            if p.evo.E then D.E.range = D.E.dv.EvolvedLeapRange end
        end,
        reset = function(T, K) K.p = { evo = {}, marks = {}, invis = 0 }; D.Q.range, D.E.range = 325, KZ.E_RANGE end,
        rankKey = function(T, k)
            local p = T.state().p
            if KZ.points(T) <= 0 or p.evo[k] or (k ~= "R" and T.rank("R") == 0) then return false end
            p.evo[k] = true
            if k == "Q" then D.Q.range = KZ.Q_EVO_RANGE end
            if k == "E" then D.E.range = D.E.dv.EvolvedLeapRange end
            T.playAction("khazix_evo2" .. k:lower(), 1, nil, true)
            T.vo("vo_Khazix_Khazix" .. k .. "Evo_cast3D", 1)
            T.vfx(k == "E" and "Khazix_E_Evo2_Slime" or "Khazix_R_Evo2_SkinShed", { model = true })
            T.log("khazix evolved", k)
            return true
        end,
        slotText = function(T, key)
            local p = T.state().p
            if KZ.points(T) > 0 and not p.evo[key] then return "EVO" end
            local rc = key == "R" and T.state().s.R.recast
            if rc then return tostring(rc.casts) end
        end,
        range = function(T, player, r) if KZ.evo(T, "Q") then return r + KZ.AA_EVO end return r end,
        attackAnim = function(T, n, player, t)
            if T.state().p.unseen and not t.isGrid then return "khazix_attack_passive", "sfx_Khazix_KhazixBasicAttack" end
            local i = n % 2 + 1
            T.vo(i == 1 and "vo_Khazix_KhazixBasicAttack_cast3D" or "vo_Khazix_KhazixBasicAttack2_cast3D", 0.1)
            return D.attack.anims[i], D.attack.snd[i]
        end,
        onAutoHit = function(T, player, t)
            local p, pv = T.state().p, D.passive
            if p.unseen and not t.isGrid and T.validTarget(t) then
                T.damage(player, t, T.calc(pv, "TotalDamage", 1), "magic")
                T.slow(t, pv.dv.SlowAmount, pv.dv.SlowDuration)
                T.vfx("Khazix_P_Tar", { follow = t, height = T.midHeight(t) })
                T.play("sfx_Khazix_KhazixPDamage_hit", 0.9)
                KZ.spendUnseen(T)
            end
        end,
        onKill = function(T, player, npc)
            if KZ.evo(T, "E") and T.isChampion(npc) then T.state().s.E.cd = 0 end
        end,
        ghost = function(T) local K = T.state(); return K ~= nil and K.p.invis > 0 end,
        tick = function(T, player)
            local p = T.state().p
            if p.invis > 0 then
                p.invis = p.invis - 1
                if p.invis % 10 == 0 then
                    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(1500))) do
                        if not e.isGrid and T.validTarget(e) then e:AddConfusion(EntityRef(player), 15, false) end
                    end
                end
                if p.invis <= 0 then
                    T.vfxStop(p.invisFx)
                    T.vfx("Khazix_R_End", { model = true })
                    if KZ.evo(T, "R") then T.vfx("Khazix_R_Evo2_Remove", { model = true }) end
                end
            end
            if T.frame() % 10 == 0 then
                local seen = {}
                for _, e in ipairs(T.enemiesNear(player.Position, T.lu(KZ.SHOW_ISO))) do
                    if not e.isGrid and T.validTarget(e) then
                        local h = GetPtrHash(e)
                        seen[h] = true
                        local iso = KZ.isolated(T, e)
                        if iso and not p.marks[h] then
                            p.marks[h] = T.vfx("Khazix_Q_SingleEnemy_Indicator", { follow = e, height = T.midHeight(e) * 2, track = 999 })
                        elseif not iso and p.marks[h] then
                            T.vfxStop(p.marks[h]); p.marks[h] = nil
                        end
                    end
                end
                for h, id in pairs(p.marks) do if not seen[h] then T.vfxStop(id); p.marks[h] = nil end end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, id in pairs(p.marks) do T.vfxStop(id) end
            p.marks = {}
            KZ.unseen(T)   -- he walks in unseen
        end,
    },
}) D = kit.def
