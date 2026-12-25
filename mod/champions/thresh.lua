-- Thresh. Numbers from ../reference/league/thresh (scripts/champ_info.py thresh), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local TH = {}
TH.SOUL_RADIUS, TH.SOUL_LIFE, TH.SOUL_CHANCE = 1900, 8, 1 / 3   -- wiki: deaths within 1900; souls last 8 s; 33.3% off non-champions
TH.PICKUP, TH.LANTERN_PICKUP = 150, 350                          -- guess: walking within 150; the lantern's castRadius 350
TH.Q_RANGE, TH.Q_WIDTH, TH.Q_SPEED = 1100, 70, 1900              -- ThreshQMissile
TH.Q_TUGS, TH.Q_TUG = { 0.1, 0.7 }, 150                          -- wiki: tugs 0.1 s and 0.6 s after that; 150 a tug is a guess
TH.LEAP_SPEED = 1400                                             -- wiki: Death Sentence speeds "1900 / 1400"
TH.W_FLIGHT, TH.W_TETHER = 0.5, 1500                             -- ThreshWLanternOut mTravelTime; wiki tether
TH.E_BACK, TH.E_LEN, TH.E_WIDTH, TH.E_PUSH = 550, 1075, 110, 200 -- ThreshEMissile1 (1075, 110 wide) from 550 behind him; wiki: 200
TH.R_SIDES, TH.R_LOCKOUT = 5, 1                                  -- wiki: one wall break per enemy each second

-- Damnation: souls dropped where enemies die (all champions, a third of the rest), picked up near him or the lantern
function TH.drop(T, npc)
    local player = T.player()
    if npc.Position:Distance(player.Position) > T.lu(TH.SOUL_RADIUS) then return end
    if not T.isChampion(npc) and math.random() >= TH.SOUL_CHANCE then return end
    local p = T.state().p
    local s = { pos = npc.Position, left = T.frames(TH.SOUL_LIFE) }
    s.fx = T.vfx(T.isChampion(npc) and "Thresh_Soul_giant" or "Thresh_Soul", { pos = s.pos, height = 60, track = TH.SOUL_LIFE })
    p.souls[#p.souls + 1] = s
    T.play("sfx_Thresh_ThreshPassiveSouls_buffactivate_spawn", 0.6)
end
function TH.collect(T, s, from)
    local p = T.state().p
    T.vfxStop(s.fx)
    T.vfx("Thresh_Soul_Eat", { pos = s.pos, targetPos = from, height = 60, track = 0.5 })
    T.vfx("Thresh_Soul_Eat_buf", { model = true })
    T.play("sfx_Thresh_ThreshPassiveSouls_buffactivate_collect", 0.7)
    p.soulCount = p.soulCount + D.passive.dv.SoulsToGainOnPickUp
    T.buff("Damnation", { armor = p.soulCount * D.passive.dv.StatValuePerSoul, seconds = 1e6 })
end
function TH.tickSouls(T, player)
    local p = T.state().p
    for i = #p.souls, 1, -1 do
        local s = p.souls[i]
        s.left = s.left - 1
        if player.Position:Distance(s.pos) <= T.lu(TH.PICKUP) + player.Size then
            TH.collect(T, s, player.Position); table.remove(p.souls, i)
        elseif p.lantern and p.lantern.landed and p.lantern.pos:Distance(s.pos) <= T.lu(TH.LANTERN_PICKUP) then
            TH.collect(T, s, p.lantern.pos); table.remove(p.souls, i)
        elseif s.left <= 0 then
            T.vfxStop(s.fx); table.remove(p.souls, i)
        end
    end
end

-- Flay's passive: bonus magic damage on attacks, building over FullChargeDuration s since his last attack
function TH.charge(T) return math.min(1, (T.state().p.sinceAuto or 0) / T.frames(D.E.dv.FullChargeDuration)) end

-- Death Sentence: the scythe flies TH.Q_RANGE to the first enemy; it's stunned 1.5 s and tugged toward him twice
function TH.hook(T, ctx)
    local player, sp, p = ctx.player, ctx.sp, T.state().p
    T.play("sfx_Thresh_ThreshQ_missilelaunch", 0.9)
    T.playAction("thresh_spell1_out", 1, ctx.dir, true)
    local q = { beam = T.vfx("Thresh_Q_whip_beam", { follow = player, height = 100, targetPos = player.Position, track = 1 }) }
    p.q = q
    q.m = T.launch(ctx, { dir = ctx.dir, range = TH.Q_RANGE, speed = TH.Q_SPEED, width = TH.Q_WIDTH, height = 100,
        onArrive = function(T, c, e)
            if e.isGrid then return end
            q.m = nil
            T.vfxStop(q.beam)
            if not T.validTarget(e) then return end
            T.damage(player, e, T.calc(sp, "TotalDamage", c.rank), "magic", true)
            T.applyCc(e, { stun = sp.dv.TauntLength }, c.rank, player.Position)
            T.vfx("Thresh_Q_stab_tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Thresh_ThreshQ_hit", 0.9)
            T.play("sfx_Thresh_ThreshQPullMissile_buffactivate", 0.7)
            local st = T.state().s.Q
            st.cd = math.max(0, st.cd - T.frames(sp.dv.HitBonusCooldown))
            p.pull = { e = e, t = 0, left = T.frames(sp.dv.TauntLength),
                beam = T.vfx("Thresh_Q_whip_pull_beam", { follow = player, height = 100, target = e, targetHeight = T.midHeight(e), track = sp.dv.TauntLength }) }
            T.state().s.Q.recast = { left = T.frames(sp.dv.TauntLength), text = "Q", e = e, rank = c.rank }
        end })
    q.m.onEnd = function(T)
        if p.q == q and q.m then
            T.vfxStop(q.beam)
            T.vfx("Thresh_Q_whip_break_beam", { pos = player.Position, targetPos = q.m.pos, height = 100 })
            q.m = nil
        end
    end
end
function TH.tickHook(T, player)
    local p = T.state().p
    local q = p.q
    if q and q.m then T.aimVfx(q.beam, q.m.pos) end
    local pl = p.pull
    if not pl then return end
    pl.t, pl.left = pl.t + 1, pl.left - 1
    for i, at in ipairs(TH.Q_TUGS) do
        local f = T.frames(at + (i > 1 and TH.Q_TUGS[1] or 0))
        if pl.t == f and T.validTarget(pl.e) then
            T.pull(pl.e, player.Position, TH.Q_TUG)
            T.playAction(i == 1 and "thresh_spell1_pull1" or "thresh_spell1_pull2", 1, T.dirTo(player.Position, pl.e.Position), true)
        end
    end
    if pl.left <= 0 or not T.validTarget(pl.e) then T.vfxStop(pl.beam); p.pull = nil end
end

-- The Box: five walls around him (ThreshRCageRadius at the corners). The first enemy through any wall breaks it for
-- TotalDamage and a 99% slow for 2 s; the walls broken after that only slow, for half as long
function TH.tickBox(T, player)
    local p = T.state().p
    local box = p.box
    if not box then return end
    box.left = box.left - 1
    local rv = D.R.dv
    local inner = T.lu(rv.ThreshRCageRadius) * math.cos(math.pi / TH.R_SIDES)
    for _, e in ipairs(T.enemiesNear(box.at, inner * 1.6)) do
        if not e.isGrid and T.validTarget(e) then
            local h = GetPtrHash(e)
            local d = e.Position - box.at
            local inside = d:Length() < inner
            local was = box.side[h]
            box.side[h] = inside
            if was ~= nil and was ~= inside and (box.lock[h] or 0) <= T.frame() then
                local a = (math.atan(d.Y, d.X) - box.rot) % (2 * math.pi)
                local wall = box.walls[math.floor(a / (2 * math.pi / TH.R_SIDES)) % TH.R_SIDES + 1]
                if wall and not wall.broken then
                    wall.broken = true
                    box.lock[h] = T.frame() + T.frames(TH.R_LOCKOUT)
                    T.vfxStop(wall.fx)
                    T.vfx("Thresh_R_wall_break", { pos = wall.pos, dir = wall.dir })
                    T.vfx("Thresh_R_wall_hit", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Thresh_ThreshR_hit", 0.9)
                    if not box.first then
                        box.first = true
                        T.damage(player, e, T.calc(D.R, "TotalDamage", box.rank), "magic", true)
                        T.slow(e, rv.SlowAmount / 100, rv.SlowDuration)
                    else
                        T.slow(e, rv.SlowAmount / 100, rv.SlowDuration / 2)
                    end
                end
            end
        end
    end
    if box.left <= 0 then TH.endBox(T) end
end
function TH.endBox(T)
    local p = T.state().p
    if not p.box then return end
    for _, w in ipairs(p.box.walls) do T.vfxStop(w.fx) end
    p.box = nil
end

function TH.endLantern(T)
    local p = T.state().p
    local l = p.lantern
    if not l then return end
    T.vfxStop(l.fx); T.vfxStop(l.timer)
    T.vfx("Thresh_W_Lantern_Disappear", { pos = l.pos })
    T.vfx("Thresh_W_Lantern_Return_inHand", { model = true })
    T.play("sfx_Thresh_ThreshWLanternOut_OnBuffDeactivate", 0.6)
    p.lantern = nil
end

local kit = T.define("thresh", {
    base = { hp = 620, hpLvl = 120, regen = 7, regenLvl = 0.55, ad = 54, adLvl = 2.2, armor = 33, armorLvl = 0, mr = 30, mrLvl = 1.55, ms = 330, range = 450, as = 0.625, asLvl = 0.035, windupOffset = -0.0604 },
    mana = { 274, 44, 1.2, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "thresh_idle1", run = "thresh_run", death = "thresh_death", runSpeed = 166.4,   -- the run clip's own speed (feet) x skin scale
        spawn = "thresh_respawn",   -- played in the recall arrival beam
        len = {
            thresh_attack1_long = 1.83, ["thresh_attack1_long_p-180"] = 1.83, ["thresh_attack1_long_p-90"] = 1.83, thresh_attack1_long_p180 = 1.83,
            thresh_attack1_long_p90 = 1.83, thresh_attack1_mid = 1.83, thresh_attack1_short = 1.83, thresh_attack2_mid = 1.83,
            thresh_attack2_short = 1.67, thresh_channel = 2, thresh_channel_windup = 1, thresh_crit = 1.7,
            thresh_dance = 9.43, thresh_dance_loop = 5.97, thresh_death = 8.7, thresh_idle1 = 3.37,
            thresh_idle2 = 5.73, thresh_idle3 = 7.37, thresh_idle4 = 7.33, thresh_idle_in1 = 4.87,
            thresh_idle_in2 = 5.37, thresh_joke = 6, thresh_lantern_null = 3.37, thresh_lantern_open = 1.9,
            thresh_laugh = 5.63, thresh_recall = 2.83, thresh_recall_loop = 2.03, thresh_respawn = 5.87,
            thresh_run = 2.03, thresh_run_fast = 2.3, thresh_run_fast_in = 2.3, thresh_run_haste = 4.03,
            thresh_run_haste_in = 5.87, thresh_run_in = 2.03, thresh_spell1_dash = 2.03, thresh_spell1_grab = 1.2,
            thresh_spell1_in = 1.7, thresh_spell1_out = 0.77, thresh_spell1_pull1 = 0.6, thresh_spell1_pull2 = 1,
            thresh_spell2 = 1.67, thresh_spell3 = 2.17, ["thresh_spell3_p-180"] = 2.17, ["thresh_spell3_p-90"] = 2.17,
            thresh_spell3_p180 = 2.17, thresh_spell3_p90 = 2.17, thresh_spell4 = 1.87, thresh_taunt = 8.33,
            thresh_taunt2 = 4.87,
        },
        impact = { thresh_attack1_long = 11.5, thresh_attack1_mid = 12.5, thresh_attack2_mid = 12.5, thresh_attack1_short = 11.5, thresh_attack2_short = 11.5 },   -- castFrame
    },
    attack = {
        anims = { "thresh_attack1_long" }, crit = "thresh_attack1_long",
        snd = { "sfx_Thresh_ThreshBasicAttack" },
        hit = "Thresh_BA_Tar_01", critHit = "Thresh_BA_Tar_01",
    },
    greet = "vo_Thresh_Move2DStandard",
    killVo = "vo_Thresh_Kill3DGeneral",
    -- Damnation: souls (TH.drop / TH.tickSouls); each is 1 armor and 1 AP for the rest of the run
    passive = {
        name = "Damnation",
        dv = { StatValuePerSoul = 1, SoulsToGainOnPickUp = 1 },
        calc = {
            CurrentSoulBonus = function(T, v, c) return v("StatValuePerSoul") * (T.state().p.soulCount or 0) end,
        },
        text = function(T) local n = T.state().p.soulCount or 0; return n > 0 and tostring(n) or "" end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Death Sentence: TH.hook; recast while the enemy is held to leap to it (TH.LEAP_SPEED)
    Q = {
        name = "Death Sentence", spell = "ThreshQ",
        kind = "custom",
        cd = { 19, 19, 16.5, 14, 11.5, 9, 9 }, cost = 70, cast = 0.5, anim = "thresh_spell1_in", range = TH.Q_RANGE, width = TH.Q_WIDTH, speed = TH.Q_SPEED,
        snd = { cast = "sfx_Thresh_ThreshQ_OnCast", mis = false, hit = false },
        vfx = { cast = "Thresh_Q_Cast" },
        vo = "vo_Thresh_ThreshQ_cast3D",
        dv = { BaseDamage = { 50, 100, 150, 200, 250, 300, 350 }, APRatio = 0.9, TauntLength = 1.5, SlowPercent = 75, HitBonusCooldown = 2, Effect1Amount = 100, Effect2Amount = 1.5, Effect3Amount = 75, Effect4Amount = 12 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx) TH.hook(T, ctx) end,
        recast = function(T, rc, player, aim)
            local e = rc.e
            T.state().s.Q.recast = nil
            if not T.validTarget(e) then return false end
            local ctx = { key = "Q", sp = D.Q, rank = rc.rank, player = player, aim = aim, dir = T.dirTo(player.Position, e.Position) }
            T.play("sfx_Thresh_ThreshQLeap_OnCast", 0.9)
            T.playAction("thresh_spell1_dash", 1, ctx.dir, false)
            T.dash(ctx, e.Position, TH.LEAP_SPEED, { target = e })
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Dark Passage: the lantern lands at the cursor (950) after 0.5 s and stays LanternDuration s (gone if he's 1500
    -- away), gathering souls near it; he takes TotalShield for ShieldDuration s
    W = {
        name = "Dark Passage", spell = "ThreshW",
        kind = "custom",
        cd = { 21, 21, 20, 19, 18, 17, 16 }, cost = { 50, 55, 60, 65, 70, 75 }, anim = "thresh_spell2", range = 950, radius = TH.LANTERN_PICKUP,
        snd = { cast = "sfx_Thresh_ThreshW_OnCast", mis = false, hit = false },
        vo = "vo_Thresh_ThreshW_cast3D",
        dv = { ShieldPerSoul = 2, LanternDuration = 6, BaseShieldValue = { 30, 50, 70, 90, 110, 130, 150 }, ShieldDuration = 4, Effect1Amount = 1, Effect2Amount = 2, Effect4Amount = 6, Effect5Amount = 4 },
        calc = {
            TotalShield = function(T, v, c) return v("BaseShieldValue") + v("ShieldPerSoul") * (T.state().p.soulCount or 0) end,
        },
        fire = function(T, ctx)
            local p, sp, player = T.state().p, ctx.sp, ctx.player
            TH.endLantern(T)
            local at = ctx.point or ctx.aim
            T.vfx("Thresh_Lantern_mis", { pos = player.Position, targetPos = at, height = 80, track = TH.W_FLIGHT })
            T.play("sfx_Thresh_ThreshWLanternOut_OnMissileLaunch", 0.8)
            p.lantern = { pos = at, fly = T.frames(TH.W_FLIGHT), left = T.frames(sp.dv.LanternDuration + TH.W_FLIGHT) }
            local secs = sp.dv.ShieldDuration
            T.shield(T.calc(sp, "TotalShield", ctx.rank), secs)
            T.vfx("Thresh_W_Shield", { model = true, track = secs })
            T.play("sfx_Thresh_ThreshWShield_OnBuffActivate", 0.7)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Flay: passive, TH.charge; active, a 1075 sweep from 550 behind him to 525 ahead (110 wide) that knocks enemies
    -- 200 toward the cursor's side, slows and deals TotalDamage
    E = {
        name = "Flay", spell = "ThreshE",
        kind = "custom",
        cd = { 13, 13, 12.25, 11.5, 10.75, 10, 9.25 }, cost = { 60, 65, 70, 75, 80, 85 }, cast = 0.3889, anim = "thresh_spell3", range = TH.E_LEN - TH.E_BACK, width = TH.E_WIDTH,
        vfx = { tell = "Thresh_E_Warn_green" },
        snd = { cast = "sfx_Thresh_ThreshE_OnCast", mis = false, hit = false },
        vo = "vo_Thresh_ThreshE_cast3D",
        dv = { PassiveADRatioTT = { 0.6, 0.9, 1.2, 1.5, 1.8, 2.1, 2.4 }, PassiveADRatio = { 60, 90, 120, 150, 180, 210, 240 }, APRatio = 0.6, ActiveBaseDamage = { 20, 65, 110, 155, 200, 245, 290 }, ActiveSlowPercentage = { 20, 20, 25, 30, 35, 40, 45 }, SlowDuration = 1, PassiveDmgPerSoul = 1.5, DmgPerSoul = 1.7, FullChargeDuration = 10, Icon1ThresholdPercentage = 0.3, Icon2ThresholdPercentage = 0.6, Icon3ThresholdPercentage = 0.975, Effect1Amount = { 75, 75, 120, 165, 210, 255, 300 }, Effect2Amount = { 20, 20, 25, 30, 35, 40, 45 }, Effect3Amount = { 80, 80, 110, 140, 170, 200, 225 }, Effect4Amount = 1, Effect5Amount = 1.5, Effect6Amount = 1.7 },
        calc = {
            PAttackDamageMin = function(T, v, c) return v("DmgPerSoul") * T.ap() end,
            PAttackDamageMax = function(T, v, c) return v("DmgPerSoul") * T.ap() + v("PassiveADRatioTT") * T.totalAd() end,
            TotalDamage = function(T, v, c) return v("ActiveBaseDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local player, sp, r = ctx.player, ctx.sp, ctx.rank
            local from = player.Position - ctx.dir * T.lu(TH.E_BACK)
            T.vfx("Thresh_E_mis", { pos = from, dir = ctx.dir, targetPos = from + ctx.dir * T.lu(TH.E_LEN), height = 40, track = 0.4 })
            T.vfx("Thresh_E_HookMesh", { model = true })
            local hit = false
            for _, e in ipairs(T.inLine(from, ctx.dir, T.lu(TH.E_LEN), T.lu(TH.E_WIDTH))) do
                if not e.isGrid and T.validTarget(e) then
                    T.damage(player, e, T.calc(sp, "TotalDamage", r), "magic", true)
                    T.slow(e, T.val(sp.dv.ActiveSlowPercentage, r) / 100, sp.dv.SlowDuration)
                    T.knockback(e, e.Position - ctx.dir * 10, TH.E_PUSH)
                    T.vfx("Thresh_E_mis_tar_01", { follow = e, height = T.midHeight(e) })
                    hit = true
                end
            end
            if hit then T.play("sfx_Thresh_ThreshEMissile_hit", 0.9) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- The Box: TH.tickBox, for WallDuration s
    R = {
        name = "The Box", spell = "ThreshRPenta",
        kind = "custom",
        cd = { 120, 120, 100, 80, 80, 80, 80 }, cost = { 100, 100, 100, 100, 100, 0 }, cast = 0.45, anim = "thresh_spell4", radius = 400,
        snd = { cast = "sfx_Thresh_ThreshRPenta_OnCast", mis = false, hit = false },
        vo = "vo_Thresh_ThreshRPenta_cast3D", voChance = 1,
        dv = { ThreshRCageRadius = 400, ThreshRWallThickness = 30, ThreshRWallLength = 470.228, APRatio = 1, Damage = { 50, 200, 350, 500, 650, 800, 950 }, SlowDuration = 2, SlowAmount = 99, WallDuration = 4, Effect2Amount = 2, Effect3Amount = 99, Effect4Amount = 4 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local player, sp = ctx.player, ctx.sp
            TH.endBox(T)
            local box = { at = player.Position, rank = ctx.rank, left = T.frames(sp.dv.WallDuration), walls = {}, side = {}, lock = {},
                          rot = math.atan(ctx.dir.Y, ctx.dir.X) }
            local step = 2 * math.pi / TH.R_SIDES
            local apo = T.lu(sp.dv.ThreshRCageRadius) * math.cos(math.pi / TH.R_SIDES)
            for i = 1, TH.R_SIDES do
                local a = box.rot + (i - 0.5) * step
                local n = Vector(math.cos(a), math.sin(a))
                local w = { pos = box.at + n * apo, dir = n }
                w.fx = T.vfx("Thresh_R_wall", { pos = w.pos, dir = n, track = sp.dv.WallDuration })
                box.walls[i] = w
            end
            for _, e in ipairs(T.enemiesNear(box.at, apo * 1.6)) do
                if not e.isGrid then box.side[GetPtrHash(e)] = e.Position:Distance(box.at) < apo end
            end
            T.play("sfx_Thresh_ThreshR_buffactivate_pillars", 0.9)
            T.play("sfx_Thresh_ThreshR_buffactivate", 0.7)
            T.state().p.box = box
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "soulCount" },   -- saved with the run (main.lua S.packKit)
        kept = function(T, p) T.buff("Damnation", { armor = p.soulCount * D.passive.dv.StatValuePerSoul, seconds = 1e6 }) end,
        reset = function(T, K) K.p = { souls = {}, soulCount = 0, sinceAuto = 0 } end,
        ap = function(T) local K = T.state(); return K and K.p.soulCount * D.passive.dv.StatValuePerSoul or 0 end,
        attackAnim = function(T, n, player, t)
            local d = t.Position:Distance(player.Position) / T.lu(1)
            if d > 350 then return "thresh_attack1_long", "sfx_Thresh_ThreshBasicAttack" end
            local i = n % 2 + 1
            if d > 200 then return "thresh_attack" .. i .. "_mid", "sfx_Thresh_ThreshBasicAttack" .. i .. "M" end
            return "thresh_attack" .. i .. "_short", "sfx_Thresh_ThreshBasicAttack" .. i .. "S"
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            if T.rank("E") > 0 and not t.isGrid and T.validTarget(t) then
                local f = TH.charge(T)
                local dmg = T.calc(D.E, "PAttackDamageMin", T.rank("E")) + f * (T.calc(D.E, "PAttackDamageMax", T.rank("E")) - T.calc(D.E, "PAttackDamageMin", T.rank("E")))
                if dmg > 0 then T.damage(player, t, dmg, "magic") end
                if f >= 1 then T.vfx("Thresh_E_glow", { follow = t, height = T.midHeight(t) }) end
            end
            p.sinceAuto = 0
            p.fullFx = nil
        end,
        onKill = function(T, player, npc) TH.drop(T, npc) end,
        tick = function(T, player)
            local p = T.state().p
            p.sinceAuto = p.sinceAuto + 1
            if T.rank("E") > 0 and not p.fullFx and TH.charge(T) >= 1 then
                p.fullFx = true
                T.vfx("Thresh_SpinningScythe_PassiveRamp", { model = true, track = 1 })
                T.play("sfx_Thresh_ThreshEPassive4_OnBuffActivate", 0.5)
            end
            TH.tickSouls(T, player)
            TH.tickHook(T, player)
            TH.tickBox(T, player)
            local l = p.lantern
            if l then
                l.left = l.left - 1
                if not l.landed then
                    l.fly = l.fly - 1
                    if l.fly <= 0 then
                        l.landed = true
                        l.fx = T.vfx("Thresh_Lantern", { pos = l.pos, height = 40, track = D.W.dv.LanternDuration })
                        l.timer = T.vfx("Thresh_LanternTimer", { pos = l.pos, height = 40, track = D.W.dv.LanternDuration })
                        T.vfx("Thresh_W_LightShaft", { pos = l.pos })
                        T.play("sfx_Thresh_ThreshWLanternOut_OnBuffActivate", 0.7)
                    end
                end
                if l.left <= 0 or player.Position:Distance(l.pos) > T.lu(TH.W_TETHER) then TH.endLantern(T) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, s in ipairs(p.souls) do T.vfxStop(s.fx) end
            p.souls = {}
            TH.endBox(T)
            TH.endLantern(T)
            if p.pull then T.vfxStop(p.pull.beam); p.pull = nil end
            if p.q then T.vfxStop(p.q.beam); p.q = nil end
            T.state().s.Q.recast = nil
        end,
    },
}) D = kit.def
