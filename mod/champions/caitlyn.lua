-- Caitlyn. Numbers from ../reference/league/caitlyn (scripts/champ_info.py caitlyn), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local CA = {}
CA.MARK_SECONDS = 1.8     -- wiki: a trapped/netted target can be Headshot from 1300 for 1.8 s
CA.MARK_RANGE = 1300
CA.TRAP_IMMUNE = 3        -- wiki: a trapped target ignores traps for 3 s
CA.ARM = 1                -- wiki: a trap arms after 1 s
CA.R_CHANNEL = 1          -- wiki: Ace in the Hole channels 1 s; cancelling it leaves a 5 s cooldown
CA.R_CANCEL_CD = 5
CA.R_SPEED, CA.R_WIDTH = 3200, 80
CA.Q_WIDE = 180           -- wiki: the bolt opens from 120 to 180 wide after its first hit
CA.E_RECOIL, CA.E_RECOIL_SPEED = 390, 1000

-- a trapped or netted target: the next attack on it is a Headshot from 1300 that doesn't use up the stacks
function CA.mark(T, e, bonus)
    if e.isGrid or not T.validTarget(e) then return end
    local p = T.state().p
    local h = GetPtrHash(e)
    local m = p.marks[h]
    if m then
        m.left = T.frames(CA.MARK_SECONDS)
        m.bonus = math.max(m.bonus, bonus)
        return
    end
    p.marks[h] = { e = e, left = T.frames(CA.MARK_SECONDS), bonus = bonus,
        fx = T.vfx("Caitlyn_W_E_Tar_Headshot_Beam", { follow = e, height = T.midHeight(e), track = CA.MARK_SECONDS }) }
end
function CA.unmark(T, h)
    local p = T.state().p
    local m = p.marks[h]
    if not m then return end
    T.vfxStop(m.fx)
    p.marks[h] = nil
end

-- Headshot's extra physical damage: more against everything that isn't a champion
function CA.headshotBonus(T, e, trapBonus)
    local v = T.calc(D.passive, "HeadShotBonusDamage", 1)
    if not T.isChampion(e) then v = v + T.calc(D.passive, "HeadShotMinionBonusDamage", 1) end
    return v + (trapBonus or 0)
end

function CA.ready(T) return (T.state().p.count or 0) >= D.passive.dv.AttacksPerHeadshot end

-- a trap springs on e: root, Headshot mark with the trap's extra damage
function CA.spring(T, player, s, e)
    local sp = D.W
    local p = T.state().p
    T.vfxStop(s.fx)
    T.vfx("Caitlyn_W_Trap_Trigger", { pos = s.pos })
    T.vfx("Caitlyn_W_tar_debuf", { follow = e, height = T.midHeight(e), track = sp.dv.RootDuration })
    T.play("sfx_Caitlyn_CaitlynWSnare_OnBuffActivate", 0.9)
    T.vo("vo_Caitlyn_CaitlynWSnare_hit3D", 0.5)
    T.root(e, sp.dv.RootDuration)
    p.immune[GetPtrHash(e)] = T.frames(CA.TRAP_IMMUNE)
    CA.mark(T, e, T.calc(sp, "HeadShotBonusDamage", s.rank))
end

local kit = T.define("caitlyn", {
    base = { hp = 580, hpLvl = 107, regen = 3.5, regenLvl = 0.55, ad = 62, adLvl = 3.8, armor = 27, armorLvl = 4.7, mr = 33, mrLvl = 1.1, ms = 325, range = 650, as = 0.681, asLvl = 0.04, windupOffset = -0.1229 },
    mana = { 315, 40, 1.48, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle1", run = "run_variant", death = "death", runSpeed = 329.5,   -- the run clip's own speed (feet) x skin scale
        spawn = "spawn",   -- played in the recall arrival beam
        len = {
            attack1 = 0.3, attack1_to_idle = 2.8, attack2 = 0.37, attack2_to_idle = 3.9,
            attack_to_run = 2.9, channel = 1.03, channelin = 1.67, crit = 0.3,
            dance_in = 1.23, dance_loop = 5.27, death = 3, idle1 = 4.1,
            idle2 = 5.43, idle3 = 4.37, idle_in = 4.13, joke = 7.87,
            knockup_loop = 1.37, knockup_start = 0.37, laugh = 5.4, passive = 0.33,
            passive_to_idle = 3.6, recall = 8.7, run = 0.97, run_fast = 1.07,
            run_fast_variant = 4.3, run_haste = 0.97, run_in = 0.43, run_variant = 4.7,
            run_variant2 = 4.7, spawn = 3.03, spell1 = 1.1, spell1_to_idle = 1.73,
            spell1_to_run = 3.3, spell2 = 0.67, spell2_to_idle = 1.37, spell2_to_run = 1.33,
            spell3 = 1.1, spell3_to_idle = 0.6, spell3_toidle = 0.4, spell4 = 2.3,
            ["spell4_-90"] = 2.3, spell4_90 = 2.3, spell4_to_idle = 2.57, spell4_to_run = 1.5,
            stunned = 1.03, taunt = 4.27,
        },
        impact = { attack1 = 8.5, crit = 8.5 },   -- castFrame
    },
    attack = {
        anims = { "attack1", "attack2" }, crit = "crit",
        snd = { "sfx_Caitlyn_CaitlynBasicAttack", "sfx_Caitlyn_CaitlynBasicAttack" },
        missile = { vfx = "Caitlyn_BA_mis", speed = 2500 },
        hit = "caitlyn_BA_tar", critHit = "Caitlyn_BA_Crit_tar",
    },
    greet = "vo_Caitlyn_FirstEncounter3DGeneral",
    killVo = "vo_Caitlyn_Kill3DGeneral",
    -- Headshot: each attack adds a stack; at 5 the next attack is a Headshot (her Passive shot, its own 3000-speed
    -- bolt) dealing HeadShotBonusDamage more (plus HeadShotMinionBonusDamage on non-champions). A trapped or netted
    -- target can be Headshot from 1300 for 1.8 s without spending the stacks. Brush doesn't exist in Isaac.
    passive = {
        name = "Headshot",
        dv = { CriticalStrikeScaling = 0.8, TowerCap = 2.5, AttacksPerHeadshot = 5, BrushStackBonus = 1 },
        calc = {
            HeadShotBonusDamage = function(T, v, c) return ((T.breakpoints(0.6, 0, { { 7, 0, 0.1 }, { 13, 0, 0.1 } }) + (v("CriticalStrikeScaling") * T.crit()) * ((1 * (1 + T.critDamage()) + -1)))) * T.totalAd() end,
            HeadShotMinionBonusDamage = function(T, v, c) return ((1 + (-1) * (T.breakpoints(0.5, 0, { { 7, 0, 0.1 }, { 13, 0, 0.1 } })))) * T.totalAd() end,
            BrushAttackTotal = function(T, v, c) return (1 + v("BrushStackBonus")) end,
        },
        ready = function(T) return CA.ready(T) end,
        text = function(T) local n = T.state().p.count or 0; return n > 0 and tostring(n) or "" end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Piltover Peacemaker: a 120-wide bolt through everything; after its first hit it opens to 180 and deals 60%
    Q = {
        name = "Piltover Peacemaker", spell = "CaitlynQ",
        kind = "line",
        cd = { 11, 10, 9, 8, 7, 6, 6 }, cost = { 55, 60, 65, 70, 75, 80 }, cast = 0.625, anim = "spell1", range = 1300, width = 120, speed = 2200,
        vfx = { cast = "caitlyn_Q_cas", mis = "Caitlyn_Q_mis", hit = "Caitlyn_Q_tar" },
        dv = { BaseDamage = { 5, 50, 95, 140, 185, 230, 275 }, SecondaryMult = 0.6, tADRatio = { 1.05, 1.25, 1.45, 1.65, 1.85, 2.05, 2.25 } },
        calc = {
            InitialDamage = function(T, v, c) return v("BaseDamage") + (v("tADRatio")) * T.totalAd() end,
            SecondaryDamage = function(T, v, c) return (c("InitialDamage")) * (v("SecondaryMult")) end,
        },
        dmg = { calc = "InitialDamage", type = "physical" },
        vo = "vo_Caitlyn_CaitlynQ_cast3D",
        fire = function(T, ctx)
            local sp = ctx.sp
            ctx.hits, ctx.wide = {}, false
            local m
            local spec = {
                dmg = function(T, rank, c) return T.calc(D.Q, c.wide and "SecondaryDamage" or "InitialDamage", rank) end,
                dmgType = "physical", snd = { hit = false },
                onHit = function(T, c, e)
                    local champ = T.isChampion(e)
                    if not c.wide then
                        c.wide = true
                        T.vfx(champ and "Caitlyn_Q_tar" or "Caitlyn_Q_tar_minion", { follow = e, height = T.midHeight(e), dir = c.dir })
                        T.play("sfx_Caitlyn_CaitlynQ_OnHit", 0.9)
                        m.width = T.lu(CA.Q_WIDE)
                        T.vfxStop(m.vfx)
                        m.vfx = T.vfx("Caitlyn_Q_mis2", { pos = m.pos, dir = m.dir, height = 70, track = 1 })
                        T.play("sfx_Caitlyn_CaitlynQ2_OnMissileLaunch", 0.7)
                    else
                        T.vfx("Caitlyn_Q_2_tar", { follow = e, height = T.midHeight(e), dir = c.dir })
                        T.play("sfx_Caitlyn_CaitlynQ2_OnHit", 0.6)
                    end
                end,
            }
            T.sound(sp, "mis")
            m = T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = sp.speed, width = sp.width, pierce = true,
                vfx = "Caitlyn_Q_mis", height = 70, spec = spec })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Yordle Snap Trap: set at a point (800); arms in 1 s, lasts TrapDuration, at most MaximumTraps (the oldest goes).
    -- The first enemy to step on it is rooted 1.5 s and marked for a Headshot that deals HeadShotBonusDamage more.
    -- League's traps take only champions; here any enemy springs them, or they would only matter against bosses.
    W = {
        name = "Yordle Snap Trap", spell = "CaitlynW",
        kind = "circle",
        cd = 0.5, cost = 20, cast = 0.25, anim = "spell2", range = 800, radius = 75,
        charges = { 2, 3, 3, 4, 4, 5, 5 }, chargeCd = "AmmoRechargeTime",
        dv = { BaseDamage = { 35, 35, 80, 125, 170, 215, 260 }, ADRatio = 0.3, TrapDuration = { 25, 30, 35, 40, 45, 50, 55 }, MaximumTraps = { 3, 3, 3, 4, 4, 5, 5 }, RootDuration = 1.5, MaximumCharges = { 3, 3, 3, 4, 4, 5, 5 }, AmmoRechargeTime = { 38, 26, 22, 18, 14, 10, 10 } },
        calc = {
            HeadShotBonusDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() end,
        },
        vo = "vo_Caitlyn_CaitlynW_cast3D",
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local room = Game():GetRoom()
            local pos = ctx.point
            if not room:IsPositionInRoom(pos, 0) then pos = room:FindFreeTilePosition(pos, 0) end
            local p = T.state().p
            local maxT = T.val(sp.dv.MaximumTraps, r)
            while #p.traps >= maxT do
                local old = table.remove(p.traps, 1)
                T.vfxStop(old.fx)
            end
            p.traps[#p.traps + 1] = { pos = pos, rank = r, arm = T.frames(CA.ARM), left = T.frames(T.val(sp.dv.TrapDuration, r)),
                fx = T.vfx("Caitlyn_W_trap_set", { pos = pos, track = CA.ARM }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- 90 Caliber Net: a net (1600) at the cursor; the first enemy takes NetDamage, is slowed 50% for 1 s and marked
    -- for a Headshot. Caitlyn recoils 390 the other way.
    E = {
        name = "90 Caliber Net", spell = "CaitlynE",
        kind = "line",
        cd = { 18, 16, 14, 12, 10, 8, 6 }, cost = 75, cast = 0.15, anim = "spell3", range = 800, width = 140, speed = 1600,
        vfx = { cast = "Caitlyn_E_cas", mis = "Caitlyn_E_mis" },
        dv = { Damage = { 30, 80, 130, 180, 230, 280, 330 }, SlowDuration = 1, SlowAmount = 50 },
        calc = {
            NetDamage = function(T, v, c) return v("Damage") + 0.8 * T.ap() end,
        },
        dmg = { calc = "NetDamage", type = "magic" },
        snd = { hit = "sfx_Caitlyn_CaitlynEMissile_hit" },
        vo = "vo_Caitlyn_CaitlynE_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            ctx.hits = {}
            T.play("sfx_Caitlyn_CaitlynEMissile_OnMissileLaunch", 0.9)
            T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = sp.speed, width = sp.width, vfx = "Caitlyn_E_mis", height = 60,
                onArrive = function(T, c, e)
                    T.hit(c, e, 1, { dmg = sp.dmg, cc = { slow = { sp.dv.SlowAmount / 100, sp.dv.SlowDuration } },
                        vfx = { hit = "caitlyn_E_Tar" }, snd = sp.snd })
                    T.play("sfx_Caitlyn_CaitlynEMissile_decal_buffactivate", 0.6)
                    T.vo("vo_Caitlyn_CaitlynEMissile_hit3D", 0.4)
                    CA.mark(T, e, 0)
                end })
            local to = T.room():GetClampedPosition(player.Position - ctx.dir * T.lu(CA.E_RECOIL), 20)
            T.dash(ctx, to, CA.E_RECOIL_SPEED)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ace in the Hole: on an enemy near the cursor (3500); a 1 s channel (moving cancels it: 5 s cooldown), then a
    -- 3200-speed shot for RTotalDamage. A champion (boss) in its path takes it instead.
    R = {
        name = "Ace in the Hole", spell = "CaitlynR",
        kind = "target",
        cd = 90, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.375, anim = "spell4", range = 3500, cdAfter = true,
        vfx = { mis = "Caitlyn_R_mis", hit = "Caitlyn_R_tar" },
        dv = { RBaseDamage = { 125, 300, 475, 650, 825, 1000, 1175 }, RADRatio = 1, CriticalStrikeModifier = 0.3 },
        calc = {
            RTotalDamage = function(T, v, c) return (v("RBaseDamage") + v("RADRatio") * T.bonusAd()) * ((1 + (v("CriticalStrikeModifier") * T.crit()) * ((1 * (1 + T.critDamage()) + -1)))) end,
        },
        dmg = { calc = "RTotalDamage", type = "physical" },
        snd = { mis = "sfx_Caitlyn_CaitlynRMissile_OnMissileLaunch", hit = "sfx_Caitlyn_CaitlynRMissile_hit" },
        vo = "vo_Caitlyn_CaitlynR_cast3D",
        fire = function(T, ctx)
            local player, tgt = ctx.player, ctx.target
            T.state().s.R.cd = T.frames(CA.R_CANCEL_CD)
            if not T.validTarget(tgt) then return end
            local start = player.Position
            local fx = {
                T.vfx("Caitlyn_R_Scope_Hologram", { model = true, dir = ctx.dir, track = CA.R_CHANNEL }),
                T.vfx("Caitlyn_R_targetting_beam", { model = true, dir = ctx.dir, track = CA.R_CHANNEL }),
                T.vfx("Caitlyn_R_Tar_Indicator_Overhead", { follow = tgt, height = T.midHeight(tgt) * 2, track = CA.R_CHANNEL }),
                T.vfx("Caitlyn_R_Tar_Indicator_Floor", { follow = tgt, track = CA.R_CHANNEL }),
            }
            T.play("sfx_Caitlyn_CaitlynR_OnBuffActivate", 0.8)
            T.channel({ seconds = CA.R_CHANNEL, key = "AceInTheHole", face = ctx.dir,
                onTick = function(T, ch)
                    if player.Position:Distance(start) > 6 then T.endChannel("moved"); return end
                    if not T.validTarget(tgt) then T.endChannel("lost") end
                end,
                onEnd = function(T, ch, reason)
                    for _, f in ipairs(fx) do T.vfxStop(f) end
                    if reason or not T.validTarget(tgt) then return end
                    ctx.hits = {}
                    T.sound(ctx.sp, "mis")
                    T.vo("vo_Caitlyn_CaitlynRMissile_hit2DSelf", 0.3)
                    local m = T.launch(ctx, { target = tgt, speed = CA.R_SPEED, vfx = "Caitlyn_R_mis", height = 70,
                        onArrive = function(T, c, e)
                            T.state().p.rMis = nil
                            T.hit(c, e, 1)
                            T.vo("vo_Caitlyn_CaitlynRMissile_hit3D", 0.5)
                        end })
                    T.state().p.rMis = m
                    T.startCd("R")
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { count = 0, marks = {}, traps = {}, immune = {} } end,
        -- a marked target can be attacked from 1300
        range = function(T, player, r, t)
            if t and not t.isGrid and T.state().p.marks[GetPtrHash(t)] then return CA.MARK_RANGE end
            return r
        end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            local h = not t.isGrid and GetPtrHash(t) or nil
            local mk = h and p.marks[h]
            if mk or CA.ready(T) then
                p.hs = { t = t, mark = mk and h or nil, bonus = mk and mk.bonus or 0 }
                return "passive", "sfx_Caitlyn_CaitlynPassiveMissile"
            end
            p.hs = nil
        end,
        launchAuto = function(T, player, sw)
            local p = T.state().p
            local hs = p.hs
            p.hs = nil
            local ctx = { player = player, rank = 0, sp = {}, key = "A" }
            local t = sw.target
            if hs and hs.t == t then
                if hs.mark then
                    CA.unmark(T, hs.mark)
                    p.count = math.min(D.passive.dv.AttacksPerHeadshot, p.count + 1)
                else
                    p.count = 0
                end
                T.play("sfx_Caitlyn_CaitlynPassiveMissile_OnMissileLaunch", 0.9)
                T.vo("vo_Caitlyn_CaitlynPassiveMissile_cast3D", 0.3)
                T.vfx("caitlyn_P_Cas", { model = true, dir = sw.dir })
                T.launch(ctx, { target = t, speed = 3000, vfx = "Caitlyn_P_mis", height = 70,
                    onArrive = function(_, _, e)
                        T.play("sfx_Caitlyn_CaitlynPassiveMissile_OnHit", 0.9)
                        p.landing = hs
                        T.autoLands(player, e, false, sw)
                        p.landing = nil
                    end })
                return
            end
            p.count = math.min(D.passive.dv.AttacksPerHeadshot, p.count + 1)
            T.play(sw.snd .. "_OnMissileLaunch", 0.8)
            T.launch(ctx, { target = t, speed = 2500, vfx = "Caitlyn_BA_mis", height = 70,
                onArrive = function(_, _, e)
                    T.play(sw.snd .. "_OnHit", 0.9)
                    T.autoLands(player, e, false, sw)
                end })
        end,
        onAutoHit = function(T, player, t)
            local hs = T.state().p.landing
            if not hs or t.isGrid then return end
            T.damage(player, t, CA.headshotBonus(T, t, hs.bonus), "physical")
        end,
        autoHitVfx = function(T, crit)
            if T.state().p.landing then return "Caitlyn_P_headshot_tar" end
        end,
        tick = function(T, player)
            local p = T.state().p
            -- Headshot ready glow
            if CA.ready(T) then
                if not p.readyFx then
                    p.readyFx = T.vfx("Caitlyn_P_Ready_idle", { model = true, track = 1e6 })
                    T.play("sfx_Caitlyn_CaitlynPassiveDriver_OnBuffActivate", 0.6)
                end
            elseif p.readyFx then T.vfxStop(p.readyFx); p.readyFx = nil end
            for h, m in pairs(p.marks) do
                m.left = m.left - 1
                if m.left <= 0 or not T.validTarget(m.e) then CA.unmark(T, h) end
            end
            for h, f in pairs(p.immune) do
                if f <= 1 then p.immune[h] = nil else p.immune[h] = f - 1 end
            end
            -- traps
            for i = #p.traps, 1, -1 do
                local s = p.traps[i]
                s.left = s.left - 1
                if s.left <= 0 then
                    T.vfxStop(s.fx); table.remove(p.traps, i)
                elseif s.arm > 0 then
                    s.arm = s.arm - 1
                    if s.arm == 0 then s.fx = T.vfx("Caitlyn_W_trap_idle_ally", { pos = s.pos, track = 1e6 }) end
                else
                    for _, e in ipairs(T.enemiesNear(s.pos, T.lu(D.W.radius))) do
                        if not e.isGrid and T.validTarget(e) and not p.immune[GetPtrHash(e)] then
                            table.remove(p.traps, i)
                            CA.spring(T, player, s, e)
                            break
                        end
                    end
                end
            end
            -- Ace in the Hole: a champion (boss) in the shot's path takes it
            local m = p.rMis
            if m then
                if not T.validTarget(m.target) then p.rMis = nil
                else
                    local e = T.firstInLine(m.pos, m.dir, m.speed * 2, T.lu(CA.R_WIDTH))
                    if e and e ~= m.target and T.isChampion(e) and T.validTarget(e) then m.target = e; p.rMis = nil end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, s in ipairs(p.traps) do T.vfxStop(s.fx) end
            for h in pairs(p.marks) do CA.unmark(T, h) end
            p.traps, p.marks, p.immune, p.rMis, p.hs, p.landing = {}, {}, {}, nil, nil, nil
            if p.readyFx then p.readyFx = T.vfx("Caitlyn_P_Ready_idle", { model = true, track = 1e6 }) end
        end,
    },
}) D = kit.def
