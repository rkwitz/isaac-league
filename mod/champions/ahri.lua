-- Ahri. Numbers from ../reference/league/ahri (scripts/champ_info.py ahri), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...


local D

local AH = {}
AH.Q_OUT, AH.Q_SPEED, AH.Q_DECEL = 970, 2500, 3200      -- AhriQMissile: 2500 slowing by 3200/s (stops near 976)
AH.Q_BACK, AH.Q_ACCEL, AH.Q_MAX = 60, 1900, 2600        -- AhriQReturnMissile: 60 speeding up 1900/s to 2600
AH.W_SPEED, AH.W_GAP = 1400, 0.1                        -- AhriWDamageMissile speed; guess: fires leave 0.1 s apart
AH.R_BOLT = 1400                                        -- AhriRMissile speed
AH.P_SPEED = 1300                                       -- AhriPassiveMissile speed

-- the orb of Orb of Deception: out (magic) then back to her (true), each enemy once each way
function AH.moveOrb(T, player, o)
    local fps = T.FPS
    if not o.back then
        local step = T.lu(o.v) / fps
        o.v = math.max(0, o.v - AH.Q_DECEL / fps)
        local prev = o.pos
        o.pos = o.pos + o.dir * step
        o.went = o.went + step
        for _, e in ipairs(T.inLine(prev, o.dir, step, T.lu(D.Q.width))) do
            if not e.isGrid then T.hit(o.out, e) end
        end
        if o.went >= T.lu(AH.Q_OUT) or o.v <= 0 or not T.room():IsPositionInRoom(o.pos, 0) then
            o.back, o.v = true, AH.Q_BACK
            T.play("sfx_Ahri_AhriQReturnMissile_OnMissileLaunch", 0.7)
            T.vfxStop(o.fx)
            o.fx = T.vfx("Ahri_Q_mis_02", { pos = o.pos, dir = o.dir * -1, height = 60, track = 3 })
        end
        T.moveVfx(o.fx, o.pos, o.dir)
        return false
    end
    o.v = math.min(AH.Q_MAX, o.v + AH.Q_ACCEL / fps)
    local d = player.Position - o.pos
    local len = d:Length()
    local step = T.lu(o.v) / fps
    local dir = len > 0.01 and d * (1 / len) or o.dir
    local prev = o.pos
    o.pos = len <= step and player.Position or o.pos + dir * step
    for _, e in ipairs(T.inLine(prev, dir, math.min(step, len), T.lu(D.Q.width))) do
        if not e.isGrid then T.hit(o.ret, e, 1, AH.qBack) end
    end
    T.moveVfx(o.fx, o.pos, dir)
    if len <= step + 4 then
        T.vfxStop(o.fx)
        T.play("sfx_Ahri_AhriQReturnMissile_buffdeactivate", 0.6)
        return true
    end
    return false
end
AH.qBack = { dmg = { calc = "TotalDamage", type = "true" }, vfx = { hit = "Ahri_Q_tar_02" }, snd = { hit = "sfx_Ahri_AhriQReturnDamage_hit" } }

-- nearest enemies to a point, champions first
function AH.targets(T, pos, range, n)
    local list = {}
    for _, e in ipairs(T.enemiesNear(pos, T.lu(range))) do
        if not e.isGrid and T.validTarget(e) then list[#list + 1] = e end
    end
    table.sort(list, function(a, b)
        local ca, cb = T.isChampion(a), T.isChampion(b)
        if ca ~= cb then return ca end
        return a.Position:Distance(pos) < b.Position:Distance(pos)
    end)
    local out = {}
    for i = 1, math.min(n, #list) do out[i] = list[i] end
    return out
end

function AH.endR(T)
    local p = T.state().p
    T.vfxStop(p.rFx); p.rFx = nil
    T.play("sfx_Ahri_AhriR_OnBuffDeactivate", 0.6)
end

local kit = T.define("ahri", {
    base = { hp = 590, hpLvl = 104, regen = 2.5, regenLvl = 0.6, ad = 53, adLvl = 3, armor = 21, armorLvl = 4.2, mr = 30, mrLvl = 1.3, ms = 330, range = 550, as = 0.668, asLvl = 0.022, windupOffset = -0.1 },
    mana = { 418, 25, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle1", run = "run_fast", death = "death", runSpeed = 310.2,   -- the run clip's own speed (feet) x skin scale
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            attack1 = 0.4, attack1_toidle = 2.7, attack1_torun = 1.5, attack2 = 0.37,
            attack2_toidle = 2.9, attack3 = 0.37, channel_in = 1.33, channel_loop = 0.5,
            crit = 0.3, crit_toidle = 2.17, dance_in = 8.83, dance_loop = 8.17,
            death = 4.07, idle1 = 4, idle_in = 7.5, idle_to_run_haste = 0.93,
            idle_var2 = 5.77, idle_var3 = 5.07, joke_in = 3.07, joke_loop = 6.67,
            knockup = 1, laugh = 4.7, recall = 8.7, respawn = 6.27,
            run = 1.03, run_fast = 1.03, run_haste = 0.97, run_haste_toidle = 2.37,
            run_var1 = 2.03, run_var2 = 2.4, spell1 = 0.47, spell1_toidle = 2.57,
            spell1_torun1 = 0.93, spell2 = 1.37, spell2_toidle = 1.57, spell2_torun = 2.93,
            spell3_east = 2.8, spell3_north = 2.8, spell3_south = 2.8, spell3_west = 2.8,
            spell4 = 0.43, spell4_idle = 1.83, spell4_run = 1, spell4_toidle = 6.2,
            spell4_toidleloop = 1.9, spell4_torun = 1.5, stunned = 1.33, taunt = 6.43,
            ult_end = 2.07, ult_torun = 1.7,
        },
        impact = { attack1 = 9, attack2 = 9, crit = 10 },   -- castFrame
    },
    attack = {
        anims = { "attack1", "attack2" }, crit = "crit",
        snd = { "sfx_Ahri_AhriBasicAttack", "sfx_Ahri_AhriBasicAttack2" },
        missile = { vfx = "Ahri_BA_mis", speed = 1750 },
        hit = "Ahri_BA_tar", critHit = "Ahri_BA_tar",
    },
    greet = "vo_Ahri_FirstEncounter3DGeneral",
    killVo = "vo_Ahri_Kill3DGeneral",
    -- Essence Theft: every kill sends an essence back to her; 9 of them heal MinionHeal. A champion (boss) kill heals
    -- ChampionHeal instead, and during Spirit Rush adds 10 s and a dash.
    passive = {
        name = "Essence Theft",
        dv = { TakedownWindow = 3, MaxStacks = 9 },
        calc = {
            ChampionHeal = function(T, v, c) return T.byLevel(75, 165) + 0.3 * T.ap() end,
            MinionHeal = function(T, v, c) return T.byLevel(35, 95) + 0.2 * T.ap() end,
        },
        text = function(T) local n = T.state().p.frags or 0; return n > 0 and tostring(n) or "" end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Orb of Deception: the orb flies out 970 (2500, slowing) for TotalDamage magic, then speeds back to her for
    -- TotalDamage true damage
    Q = {
        name = "Orb of Deception", spell = "AhriQ",
        kind = "line",
        cd = 7, cost = { 55, 65, 75, 85, 95, 95 }, cast = 0.25, anim = "spell1", range = AH.Q_OUT, width = 100,
        vfx = { cast = "Ahri_Q_Cas", hit = "Ahri_Q_tar" },
        dv = { BaseDamage = { 10, 35, 60, 85, 110, 135, 160 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.5 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Ahri_AhriQ_OnCast", mis = "sfx_Ahri_AhriQMissile_OnMissileLaunch", hit = "sfx_Ahri_AhriQDamage_hit" },
        vo = "vo_Ahri_AhriQ_cast3D",
        fire = function(T, ctx)
            local pos = ctx.player.Position
            local ret = { key = "Q", sp = ctx.sp, rank = ctx.rank, player = ctx.player, dir = ctx.dir * -1, hits = {} }
            table.insert(T.state().p.orbs, { out = ctx, ret = ret, pos = pos, dir = ctx.dir, v = AH.Q_SPEED, went = 0,
                fx = T.vfx("Ahri_Q_mis", { pos = pos, dir = ctx.dir, height = 60, track = 3 }) })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Fox-Fire: three fires circle her (150) for 2.5 s; after 0.25 s each flies (1400) at the nearest enemy within 550,
    -- SingleFireDamage magic, MultiFireDamage for fires after the first on the same enemy. 40% move speed decaying over 2 s.
    W = {
        name = "Fox-Fire", spell = "AhriW",
        kind = "self",
        cd = { 9, 9, 8, 7, 6, 5, 4 }, cost = 30, cast = 0.25, anim = "spell2",
        vfx = { cast = "Ahri_W_cas", hit = "Ahri_W_tar" },
        dv = { MovementSpeed = 0.4, MovementSpeedDuration = 2, MinionBonusDamageMultiplier = 2, MinionBonusDamageThreshold = 0.2, BaseDamage = { 20, 40, 60, 80, 100, 120, 140 }, RepeatDamageMod = 0.4, AcquisitionRange = 550, BonusAcquisitionRange = 725, InitialDelay = 0.25, SecondaryDelay = 0.4, FlameDuration = 2.5, OrbitRadius = 150, APRatio = 0.4 },
        calc = {
            SingleFireDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            MultiFireDamage = function(T, v, c) return (c("SingleFireDamage")) * (v("RepeatDamageMod")) end,
        },
        dmg = { calc = "SingleFireDamage", type = "magic" },
        snd = { cast = "sfx_Ahri_AhriW_OnCast", mis = false, hit = "sfx_Ahri_AhriWDamageMissile_hit" },
        vo = "vo_Ahri_AhriW_cast3D",
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            if p.w then for _, f in ipairs(p.w.fires) do T.vfxStop(f.fx) end end
            p.w = { ctx = ctx, left = T.frames(sp.dv.FlameDuration), wait = T.frames(sp.dv.InitialDelay), a = 0, fires = {}, hitN = {} }
            for i = 1, 3 do p.w.fires[i] = { fx = T.vfx("Ahri_W_mis", { pos = ctx.player.Position, height = 60, track = sp.dv.FlameDuration }) } end
            T.vfx("Ahri_W_weap_cas", { model = true })
            T.buff("W", { ms = sp.dv.MovementSpeed, seconds = sp.dv.MovementSpeedDuration, decay = true })
            T.play("sfx_Ahri_AhriW_OnBuffActivate", 0.6)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Charm: a kiss (1550, 60 wide) out to 1000 that charms the first enemy for CharmDuration and deals TotalDamage magic
    E = {
        name = "Charm", spell = "AhriE",
        kind = "line",
        cd = 12, cost = 60, cast = 0.25, anim = "spell1", range = 1000, width = 60, speed = 1550,
        vfx = { cast = "Ahri_E_cas", mis = "Ahri_E_mis", hit = "Ahri_E_tar" },
        dv = { BaseDamage = { 40, 80, 120, 160, 200, 240, 280 }, SlowPercent = -0.65, CharmDuration = { 1.05, 1.2, 1.35, 1.5, 1.65, 1.8, 1.95 }, APRatio = 0.85 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Ahri_AhriE_OnCast", mis = "sfx_Ahri_AhriEMissile_OnMissileLaunch", hit = "sfx_Ahri_AhriEMissile_hit" },
        vo = "vo_Ahri_AhriE_cast3D",
        onHit = function(T, ctx, e)
            if e.isGrid or not T.validTarget(e) then return end
            local dur = T.val(ctx.sp.dv.CharmDuration, ctx.rank)
            T.charm(e, dur)
            T.vfx("Ahri_E_buf", { follow = e, height = T.midHeight(e), track = dur })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Spirit Rush: a dash (1200) of 500 toward the cursor, then bolts (1400) at up to 3 enemies within 600, champions
    -- first, RCalculatedDamage magic each. Two more dashes within 15 s, 1 s apart.
    R = {
        name = "Spirit Rush", spell = "AhriR",
        kind = "self",
        cd = { 140, 140, 120, 100, 100, 100, 100 }, cost = 100, anim = "spell4",
        vfx = { cast = "Ahri_R_cas", hit = "Ahri_R_Tar" },
        dv = { RBaseDamage = { 25, 75, 125, 175, 225, 275, 325 }, RMaxTargetsPerCast = 3, RMaxCasts = 3, RDashDistance = 500, RBaseDashSpeed = 1200, RRecastWindow = 15, RAcquisitionRange = 600, RDashCooldown = 1, RAPCoefficient = 0.35, RResetCasts = 1, PDurationExtension = 10 },
        calc = {
            RCalculatedDamage = function(T, v, c) return v("RBaseDamage") + v("RAPCoefficient") * T.ap() end,
        },
        dmg = { calc = "RCalculatedDamage", type = "magic" },
        snd = { cast = "sfx_Ahri_AhriR_OnCast", mis = false, hit = "sfx_Ahri_AhriRMissile_OnHit" },
        vo = "vo_Ahri_AhriR_cast3D",
        dashTo = function(T, ctx, aim)
            local sp, player = D.R, ctx.player
            local to = T.clamp(player.Position, aim, sp.dv.RDashDistance)
            if to:Distance(player.Position) < 1 then to = player.Position + ctx.dir * T.lu(sp.dv.RDashDistance) end
            T.playAction("spell4", 1, T.dirTo(player.Position, to), false)
            T.dash(ctx, to, sp.dv.RBaseDashSpeed, { onEnd = function(T, c, pos)
                c.hits = {}
                local bolts = AH.targets(T, pos, sp.dv.RAcquisitionRange, sp.dv.RMaxTargetsPerCast)
                if #bolts > 0 then T.play("sfx_Ahri_AhriRMissile_OnMissileLaunch", 0.7) end
                for _, e in ipairs(bolts) do T.launch(c, { target = e, speed = AH.R_BOLT, vfx = "Ahri_R_mis_02", height = 60 }) end
            end })
        end,
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            p.rFx = T.vfx("Ahri_R_Eyes", { model = true, bone = { "L_Eye", "R_Eye" }, track = sp.dv.RRecastWindow })
            T.play("sfx_Ahri_AhriR_OnBuffActivate", 0.6)
            T.state().s.R.recast = { left = T.frames(sp.dv.RRecastWindow), text = "R", rank = ctx.rank, n = sp.dv.RMaxCasts - 1,
                onExpire = function(T, rc) AH.endR(T) end }
            p.rWait = T.frames(sp.dv.RDashCooldown)
            sp.dashTo(T, ctx, ctx.aim)
        end,
        recast = function(T, rc, player, aim)
            local p = T.state().p
            if (p.rWait or 0) > 0 then return false end
            rc.n = rc.n - 1
            if rc.n <= 0 then T.state().s.R.recast = nil; AH.endR(T) end
            p.rWait = T.frames(D.R.dv.RDashCooldown)
            local ctx = { key = "R", sp = D.R, rank = rc.rank, player = player, aim = aim, dir = T.dirTo(player.Position, aim), hits = {} }
            T.play("sfx_Ahri_AhriR_OnCast", 0.8)
            D.R.dashTo(T, ctx, aim)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "frags" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { frags = 0, orbs = {}, ess = {}, rWait = 0 } end,
        onKill = function(T, player, npc)
            local p = T.state().p
            local champ = T.isChampion(npc)
            p.ess[#p.ess + 1] = { pos = npc.Position, champ = champ,
                fx = T.vfx("Ahri_P_mis", { pos = npc.Position, height = 40, track = 3 }) }
            T.vfx(champ and "Ahri_P_tar_champion" or "Ahri_P_tar_minion", { pos = npc.Position })
            T.play("sfx_Ahri_AhriPassiveMissile_missilelaunch", 0.5)
            local rc = champ and T.state().s.R.recast
            if rc then   -- a champion's essence in Spirit Rush: 10 s more and another dash
                rc.left = rc.left + T.frames(D.R.dv.PDurationExtension)
                rc.n = math.min(D.R.dv.RMaxCasts, rc.n + D.R.dv.RResetCasts)
            end
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.rWait > 0 then p.rWait = p.rWait - 1 end
            for i = #p.orbs, 1, -1 do
                if AH.moveOrb(T, player, p.orbs[i]) then table.remove(p.orbs, i) end
            end
            -- essences flying home
            for i = #p.ess, 1, -1 do
                local s = p.ess[i]
                local d = player.Position - s.pos
                local step = T.lu(AH.P_SPEED) / T.FPS
                if d:Length() <= step then
                    table.remove(p.ess, i)
                    T.vfxStop(s.fx)
                    if s.champ then
                        T.heal(player, T.calc(D.passive, "ChampionHeal", 1))
                        T.vfx("Ahri_P_Heal_champion", { model = true })
                        T.play("sfx_Ahri_AhriPassive_hit", 0.7)
                    else
                        p.frags = p.frags + 1
                        T.play("sfx_Ahri_AhriPassiveMissile_buffactivate", 0.4)
                        if p.frags >= D.passive.dv.MaxStacks then
                            p.frags = 0
                            T.heal(player, T.calc(D.passive, "MinionHeal", 1))
                            T.vfx("Ahri_P_Heal_minion", { model = true })
                            T.play("sfx_Ahri_AhriPassive_minionheal_buffactivate", 0.7)
                        end
                    end
                else
                    s.pos = s.pos + d:Normalized() * step
                    T.moveVfx(s.fx, s.pos)
                end
            end
            -- fox-fires: circling, then one by one at the nearest enemy
            local w = p.w
            if w then
                local sp = D.W
                w.left = w.left - 1
                w.a = w.a + 6
                local n = 0
                for i, f in ipairs(w.fires) do
                    if not f.gone then
                        n = n + 1
                        f.pos = player.Position + Vector(1, 0):Rotated(w.a + (i - 1) * 120) * T.lu(sp.dv.OrbitRadius)
                        T.moveVfx(f.fx, f.pos)
                    end
                end
                if w.wait > 0 then w.wait = w.wait - 1
                else
                    local e = AH.targets(T, player.Position, sp.dv.AcquisitionRange, 1)[1]
                    if e then
                        for _, f in ipairs(w.fires) do
                            if not f.gone then
                                f.gone = true
                                T.vfxStop(f.fx)
                                local h = GetPtrHash(e)
                                local mult = (w.hitN[h] or 0) > 0 and sp.dv.RepeatDamageMod or 1
                                w.hitN[h] = (w.hitN[h] or 0) + 1
                                local c = { key = "W", sp = sp, rank = w.ctx.rank, player = player, dir = T.dirTo(f.pos, e.Position), hits = {} }
                                T.launch(c, { from = f.pos, target = e, speed = AH.W_SPEED, vfx = "Ahri_W_mis_02", height = 60,
                                              onArrive = function(T, cc, t) T.hit(cc, t, mult) end })
                                T.play("sfx_Ahri_AhriWDamageMissile_missilelaunch", 0.5)
                                w.wait = T.frames(AH.W_GAP)
                                break
                            end
                        end
                    end
                end
                if w.left <= 0 or n == 0 then
                    for _, f in ipairs(w.fires) do T.vfxStop(f.fx) end
                    p.w = nil
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, o in ipairs(p.orbs) do T.vfxStop(o.fx) end
            for _, s in ipairs(p.ess) do T.vfxStop(s.fx) end
            if p.w then for _, f in ipairs(p.w.fires) do T.vfxStop(f.fx) end end
            p.orbs, p.ess, p.w = {}, {}, nil
        end,
    },
}) D = kit.def
