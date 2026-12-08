-- Vel'Koz. Numbers from ../reference/league/velkoz (scripts/champ_info.py velkoz), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local VK = {}
VK.Q_RANGE, VK.Q_SPEED, VK.Q_W = 1100, 1300, 50         -- VelkozQMissile
VK.Q_SPLIT_RANGE, VK.Q_SPLIT_SPEED, VK.Q_SPLIT_W = 1100, 2100, 45   -- VelkozQMissileSplit
VK.W_RANGE, VK.W_W = 1105, 87.5                         -- wiki 1105; VelkozWMissile mLineWidth
VK.W_OPEN, VK.W_ERUPT = 0.25, 0.75                      -- wiki: opens after 0.25 s, collapses 0.75 s later
VK.E_RANGE, VK.E_NEAR = 800, 300                        -- wiki: cast close to him it also knocks back (300 is a guess)
VK.R_RANGE, VK.R_W = 1555, 87.5                         -- wiki: 1555, 175 wide
VK.R_TICK, VK.R_STACK, VK.R_RECAST = 0.25, 0.7, 1       -- wiki: a tick every 0.25 s, a stack every 0.7 s, recast after 1 s
VK.R_TICKS = 10                                         -- 450 / 700 / 950 total = 10 ticks of 45 / 70 / 95
VK.R_TURN = 0.06                                        -- how far the ray turns toward the cursor each frame (wiki: "gradually")
VK.SLOW_STEP = 0.25

-- Organic Deconstruction: ability hits stack it (Duration s); the third deals TotalDamage true and a champion is
-- Researched (R's true damage) for Duration s. Attacks only refresh it
function VK.stack(T, player, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p, pv = T.state().p, D.passive
    local h = GetPtrHash(e)
    local s = p.dec[h]
    if not s then s = { e = e, n = 0 }; p.dec[h] = s end
    if s.fx then T.vfxStop(s.fx); s.fx = nil end
    s.n = s.n + 1
    s.left = T.frames(pv.dv.Duration)
    local champ = T.isChampion(e)
    if s.n >= pv.dv.MaxStacks then
        p.dec[h] = nil
        T.damage(player, e, T.calc(pv, "TotalDamage", 1), "true")
        T.vfx("Velkoz_P_ResearchProc_Tar", { follow = e, height = T.midHeight(e) })
        T.play(champ and "sfx_Velkoz_VelkozPFull_buffactivate_champ" or "sfx_Velkoz_VelkozPFull_buffactivate_minion", 0.8)
        if champ and T.validTarget(e) then
            local r = p.res[h]
            if r then T.vfxStop(r.fx) end
            p.res[h] = { e = e, left = T.frames(pv.dv.Duration), fx = T.vfx("Velkoz_P_ResearchedFull", { follow = e, height = T.midHeight(e) * 2, track = pv.dv.Duration }) }
            T.play("sfx_Velkoz_VelkozPFull_buffactivate", 0.6)
        end
        return
    end
    local key = s.n == 1 and "Velkoz_P_Research1" or "Velkoz_P_Research2"
    if not champ then key = key .. "b" end
    s.fx = T.vfx(key, { follow = e, height = T.midHeight(e) * 2, track = pv.dv.Duration })
    T.play("sfx_Velkoz_VelkozP" .. s.n .. "_buffactivate_" .. (champ and "champ" or "minion"), 0.6)
end
function VK.refresh(T, e)
    local p = T.state().p
    local h = GetPtrHash(e)
    if p.dec[h] then p.dec[h].left = T.frames(D.passive.dv.Duration) end
    if p.res[h] then p.res[h].left = T.frames(D.passive.dv.Duration); T.keepVfx(p.res[h].fx, D.passive.dv.Duration) end
end
function VK.hit(T, player, e, amt, kind)
    if e.isGrid or not T.validTarget(e) then return false end
    T.damage(player, e, amt, kind or "magic", true)
    VK.refresh(T, e)
    VK.stack(T, player, e)
    return true
end

-- a slow that fades out (Plasma Fission)
function VK.fadingSlow(T, e, amount, secs)
    T.state().p.slows[GetPtrHash(e)] = { e = e, amount = amount, left = T.frames(secs), total = T.frames(secs), step = 0 }
end

-- Plasma Fission: the bolt splits into two at right angles (on a hit, at the end, or on the recast)
function VK.qHit(T, player, ctx, e)
    local sp = D.Q
    if not VK.hit(T, player, e, T.calc(sp, "TotalDamage", ctx.rank)) then return end
    T.state().p.qKill[GetPtrHash(e)] = T.frame()
    T.vfx("Velkoz_Q_Missile_Tar", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Velkoz_VelkozQ_hit", 0.8)
    if T.validTarget(e) then VK.fadingSlow(T, e, sp.dv.SlowAmount, T.val(sp.dv.SlowDuration, ctx.rank)) end
end
function VK.split(T, player, ctx, at, dir)
    local p = T.state().p
    if p.qm then p.qm = nil end
    T.state().s.Q.recast = nil
    T.vfx("Velkoz_Q_SplitExplosion", { pos = at, dir = dir })
    T.play("sfx_Velkoz_VelkozQSplitExplosion_buffactivate", 0.8)
    T.play("sfx_Velkoz_VelkozQSplitMis_missilelaunch", 0.7)
    for _, d in ipairs({ Vector(-dir.Y, dir.X), Vector(dir.Y, -dir.X) }) do
        local c = { key = "Q", sp = D.Q, rank = ctx.rank, player = player, dir = d }
        T.launch(c, { from = at, dir = d, range = VK.Q_SPLIT_RANGE, speed = VK.Q_SPLIT_SPEED, width = VK.Q_SPLIT_W, height = 60, vfx = "Velkoz_Q_Split_mis",
            onArrive = function(T, cc, e) VK.qHit(T, player, ctx, e) end })
    end
end

-- Void Rift: opens along the line after W_OPEN s (InitialDamage), erupts W_ERUPT s later (SecondaryDamage)
function VK.wTick(T, player, w)
    local sp = D.W
    w.left = w.left - 1
    if w.left > 0 then return false end
    local len = T.lu(VK.W_RANGE)
    local hits = T.inLine(w.from, w.dir, len, T.lu(VK.W_W))
    if w.stage == 1 then
        local any = false
        for _, e in ipairs(hits) do
            if VK.hit(T, player, e, T.calc(sp, "InitialDamage", w.rank)) then
                any = true
                T.vfx("Velkoz_W_Turret_tar", { follow = e, height = T.midHeight(e) })
            end
        end
        if any then T.play("sfx_Velkoz_VelkozWTar_hit", 0.8) end
        w.stage, w.left = 2, T.frames(VK.W_ERUPT)
        return false
    end
    T.vfxStop(w.tele)
    T.play("sfx_Velkoz_VelkozW_buffactivate", 0.9)
    for i = 0, 4 do T.vfx("Velkoz_W_Explode", { pos = w.from + w.dir * (len * (i + 0.5) / 5), dir = w.dir }) end
    local any = false
    for _, e in ipairs(hits) do
        if VK.hit(T, player, e, T.calc(sp, "SecondaryDamage", w.rank)) then
            any = true
            T.vfx("Velkoz_W_Turret_tar_persist", { follow = e, height = T.midHeight(e) })
        end
    end
    if any then T.play("sfx_Velkoz_VelkozWTarPersist_hit", 0.8) end
    return true
end

-- Life Form Disintegration Ray: the beam turns toward the cursor; each enemy in it takes a tick every R_TICK s
-- (true if Researched) and a Deconstruction stack every R_STACK s, and is slowed 20% for 1 s
function VK.rTick(T, player, ch)
    local p, sp = T.state().p, D.R
    local r = p.r
    local want = T.dirTo(player.Position, T.mouse())
    r.dir = (r.dir + (want - r.dir) * VK.R_TURN):Normalized()
    local far = player.Position + r.dir * T.lu(VK.R_RANGE)
    T.aimVfx(r.beam, far)
    T.moveVfx(r.endFx, far, r.dir)
    local per = T.calc(sp, "TotalDamage", r.rank) / VK.R_TICKS
    local any, emp = false, false
    for _, e in ipairs(T.inLine(player.Position, r.dir, T.lu(VK.R_RANGE), T.lu(VK.R_W))) do
        if not e.isGrid and T.validTarget(e) then
            local h = GetPtrHash(e)
            local t = r.hit[h]
            if not t then t = { tick = 0, stack = T.frames(VK.R_STACK) }; r.hit[h] = t end
            t.tick = t.tick - 1
            if t.tick <= 0 then
                t.tick = T.frames(VK.R_TICK)
                local researched = p.res[h] ~= nil
                T.damage(player, e, per, researched and "true" or "magic", true)
                VK.refresh(T, e)
                T.vfx(researched and "Velkoz_R_Empowered_hit" or "Velkoz_R_hit", { follow = e, height = T.midHeight(e) })
                any, emp = true, emp or researched
                if T.validTarget(e) then T.slow(e, T.val(sp.dv.Effect3Amount, r.rank) / 100, 1) end
            end
            t.stack = t.stack - 1
            if t.stack <= 0 then t.stack = T.frames(VK.R_STACK); VK.stack(T, player, e) end
        end
    end
    if any then T.play(emp and "sfx_Velkoz_VelkozR_hit_researched" or "sfx_Velkoz_VelkozR_hit", 0.5) end
end
function VK.endR(T)
    local p = T.state().p
    local r = p.r
    if not r then return end
    p.r = nil
    T.vfxStop(r.beam); T.vfxStop(r.endFx); T.vfxStop(r.eye)
    T.play("sfx_Velkoz_VelkozR_OnBuffDeactivate", 0.7)
    T.play("sfx_Velkoz_VelkozRBeamEnd_buffactivate", 0.6)
end

local kit = T.define("velkoz", {
    base = { hp = 590, hpLvl = 102, regen = 5.5, regenLvl = 0.55, ad = 55, adLvl = 3.1416, armor = 22, armorLvl = 4.7, mr = 30, mrLvl = 1.3, ms = 340, range = 525, as = 0.643, asLvl = 0.0159, windupOffset = -0.1 },
    mana = { 469, 21, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "velkoz_idle1v2", run = "velkoz_run", death = "velkoz_death", runSpeed = 340,   -- he floats: the run clip plays at his own speed
        spawn = "velkoz_respawn",   -- played in the recall arrival beam
        len = {
            velkoz_attack1 = 1.67, velkoz_attack2 = 1.67, velkoz_attack3 = 1.67, velkoz_channel = 8.03,
            velkoz_channel_windup = 8.03, velkoz_crit = 1.7, velkoz_dance = 8.03, velkoz_death = 6.37,
            velkoz_idle1v2 = 8.03, velkoz_idle_in = 8.03, velkoz_idle_in_additive = 8.03, velkoz_joke = 15.17,
            velkoz_laugh = 6.27, velkoz_lookaround = 8.03, velkoz_recall = 8.7, velkoz_recall_leadout = 0.7,
            velkoz_recall_winddown = 4.27, velkoz_respawn = 5.07, velkoz_run = 8.03, velkoz_run_haste = 4.03,
            velkoz_spell1 = 1.37, velkoz_spell2 = 1.03, velkoz_spell2_leadout = 7.77, velkoz_spell3 = 1.03,
            velkoz_spell3_leadout = 4, velkoz_spell4 = 2.87, velkoz_spell4_in = 0.3, velkoz_spell4_leadout = 8.23,
            velkoz_taunt = 16.03, velkoz_turn_additve_left = 1.03, velkoz_turn_additve_right = 1.03, velkoz_turn_zeroadditive = 1.03,
            velkoz_turnzero_additive = 1.03,
        },
        impact = { velkoz_attack1 = 9.5, velkoz_attack2 = 9, velkoz_attack3 = 9, velkoz_crit = 9.5 },   -- castFrame
    },
    attack = {
        anims = { "velkoz_attack1", "velkoz_attack2", "velkoz_attack3" }, crit = "velkoz_crit",
        snd = { "sfx_Velkoz_VelkozBasicAttack", "sfx_Velkoz_VelkozBasicAttack2", "sfx_Velkoz_VelkozBasicAttack3" },
        missile = { vfx = "Velkoz_BA_Beam", speed = 8000 },   -- launchAuto draws it as a beam
        hit = "Velkoz_BA_tar",
    },
    greet = "vo_Velkoz_Move2DStandard",
    killVo = "vo_Velkoz_Laugh3DGeneral",
    -- Organic Deconstruction: VK.stack on ability hits, VK.refresh on attacks
    passive = {
        name = "Organic Deconstruction",
        dv = { Duration = 7, MaxStacks = 3 },
        calc = {
            TotalDamage = function(T, v, c) return 0.65 * T.ap() + T.byLevel(35, 205) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Plasma Fission: a bolt (1100 at 1300) to the first enemy: TotalDamage and a SlowAmount slow fading over
    -- SlowDuration s; on a hit, at its end or on the recast it splits into two bolts at right angles (VK.split)
    Q = {
        name = "Plasma Fission", spell = "VelkozQ",
        kind = "line",
        cd = 7, cost = { 40, 45, 50, 55, 60, 65 }, cast = 0.25, anim = "velkoz_spell1", range = VK.Q_RANGE, width = VK.Q_W, speed = VK.Q_SPEED,
        snd = { cast = false, mis = false, hit = false },
        dv = { PassiveStacksToAdd = 1, BaseDamage = { 40, 80, 120, 160, 200, 240, 280 }, SlowAmount = 0.7, SlowDuration = { 0.6, 1, 1.4, 1.8, 2.2, 2.6, 3 }, SplitTelegraphTime = 0.25, ManaRefund = 0.5, TooltipManaRefund = { 17.5, 20, 22.5, 25, 27.5, 30, 32.5 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.9 * T.ap() end,
        },
        fire = function(T, ctx)
            local player, p = ctx.player, T.state().p
            T.play("sfx_Velkoz_VelkozQ_OnCast", 0.9)
            T.play("sfx_Velkoz_VelkozQ_missilelaunch", 0.8)
            T.vfx("Velkoz_Q_cas", { model = true })
            local m
            m = T.launch(ctx, { dir = ctx.dir, range = VK.Q_RANGE, speed = VK.Q_SPEED, width = VK.Q_W, height = 60, vfx = "Velkoz_Q_Mis",
                onArrive = function(T, c, e)
                    VK.qHit(T, player, ctx, e)
                    VK.split(T, player, ctx, m.pos, ctx.dir)
                end })
            m.onEnd = function(T) VK.split(T, player, ctx, m.pos, ctx.dir) end
            p.qm = m
            T.state().s.Q.recast = { left = T.frames(VK.Q_RANGE / VK.Q_SPEED), text = "Q", ctx = ctx }
        end,
        recast = function(T, rc, player)
            local p = T.state().p
            local m = p.qm
            T.state().s.Q.recast = nil
            if not m then return false end
            m.onEnd, m.onArrive = nil, function() end
            m.left = 0
            VK.split(T, player, rc.ctx, m.pos, rc.ctx.dir)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Void Rift: a 1105 line (VK.wTick), two charges
    W = {
        name = "Void Rift", spell = "VelkozW",
        kind = "custom",
        cd = 1.5, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, anim = "velkoz_spell2", range = VK.W_RANGE, width = VK.W_W,
        charges = 2, chargeCd = "AmmoRechargeTime",
        snd = { cast = false, mis = false, hit = false },
        dv = { PassiveStacksToAdd = 1, BaseInitialDamage = { 10, 30, 50, 70, 90, 110, 130 }, BaseSecondaryDamage = { 15, 45, 75, 105, 135, 165, 195 }, Effect1Amount = { 10, 30, 50, 70, 90, 110, 130 }, Effect2Amount = { 15, 45, 75, 105, 135, 165, 195 }, Effect3Amount = 100, Effect5Amount = 0.25, Effect6Amount = 0.5, Effect7Amount = 88, Effect8Amount = 500, AmmoRechargeTime = { 19, 18, 17, 16, 15, 14, 14 } },
        calc = {
            InitialDamage = function(T, v, c) return v("BaseInitialDamage") + 0.2 * T.ap() end,
            SecondaryDamage = function(T, v, c) return v("BaseSecondaryDamage") + 0.25 * T.ap() end,
            AmmoRechargeTime = function(T, v, c) return v("AmmoRechargeTime") end,
        },
        fire = function(T, ctx)
            local player, p = ctx.player, T.state().p
            local from = Vector(player.Position.X, player.Position.Y)
            local to = from + ctx.dir * T.lu(VK.W_RANGE)
            T.play("sfx_Velkoz_VelkozW_OnCast", 0.9)
            T.play("sfx_Velkoz_VelkozWSoundDummyBuff_OnBuffActivate", 0.6)
            T.vfx("Velkoz_W_Turret_Appear", { pos = from, dir = ctx.dir })
            T.vfx("Velkoz_W_Turret", { pos = from, targetPos = to, height = 20, track = VK.W_OPEN + VK.W_ERUPT })
            p.w[#p.w + 1] = { from = from, dir = ctx.dir, rank = ctx.rank, stage = 1, left = T.frames(VK.W_OPEN),
                tele = T.vfx("Velkoz_W_Telegraph_Red", { pos = from + ctx.dir * (T.lu(VK.W_RANGE) / 2), dir = ctx.dir, track = VK.W_OPEN + VK.W_ERUPT }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Tectonic Disruption: the ground at the point (800) bursts after 0.25-0.55 s by distance: TotalDamage, a
    -- StunDuration s knock-up in 225; cast close, it also knocks them away from him
    E = {
        name = "Tectonic Disruption", spell = "VelkozE",
        kind = "custom",
        cd = { 12, 12, 11.5, 11, 10.5, 10, 10 }, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, anim = "velkoz_spell3", range = VK.E_RANGE, radius = 225,
        snd = { cast = false, mis = false, hit = false },
        dv = { PassiveStacksToAdd = 1, BaseDamage = { 40, 70, 100, 130, 160, 190, 220 }, StunDuration = 0.75, MoveDistance = 225, APRatio = 0.3, MaxDetonationTime = 0.55, MinDetonationTime = 0.25 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local player, sp, p = ctx.player, ctx.sp, T.state().p
            local to = ctx.point or T.clamp(player.Position, ctx.aim, VK.E_RANGE)
            local dist = to:Distance(player.Position) / T.lu(1)
            local secs = sp.dv.MinDetonationTime + (sp.dv.MaxDetonationTime - sp.dv.MinDetonationTime) * math.min(1, dist / VK.E_RANGE)
            T.play("sfx_Velkoz_VelkozE_OnCast", 0.9)
            T.play("sfx_Velkoz_VelkozEMissile_missilelaunch", 0.8)
            T.vfx("Velkoz_E_Cas_Center", { model = true })
            T.vfx(math.random() < 0.5 and "Velkoz_E_Swipe_cas_L" or "Velkoz_E_Swipe_cas_R", { model = true })
            T.vfx("Velkoz_E_terraform_mis", { pos = player.Position, targetPos = to, height = 0, track = secs })
            p.e[#p.e + 1] = { at = to, from = Vector(player.Position.X, player.Position.Y), near = dist <= VK.E_NEAR, dir = ctx.dir, rank = ctx.rank,
                left = math.max(1, T.frames(secs)), tele = T.vfx("Velkoz_E_AOE_red", { pos = to, track = secs }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Life Form Disintegration Ray: a 2.6 s channel (VK.rTick); recast after 1 s to stop it
    R = {
        name = "Life Form Disintegration Ray", spell = "VelkozR",
        kind = "custom",
        cd = { 10, 100, 90, 80, 10, 10, 10 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.25, anim = "velkoz_spell4_in", range = VK.R_RANGE, width = VK.R_W,
        snd = { cast = false, mis = false, hit = false },
        dv = { PassiveStacksToAddPerTick = 1, Effect1Amount = { 0, 450, 700, 950, 0, 0, 0 }, Effect2Amount = 7, Effect3Amount = { 0, 20, 20, 20, 0, 0, 0 }, Effect4Amount = 40, Effect5Amount = 175, Effect6Amount = 7 },
        calc = {
            TotalDamage = function(T, v, c) return v("Effect1Amount") + 1.25 * T.ap() end,
        },
        fire = function(T, ctx)
            local player, p = ctx.player, T.state().p
            VK.endR(T)
            local far = player.Position + ctx.dir * T.lu(VK.R_RANGE)
            T.play("sfx_Velkoz_VelkozR_OnCast", 0.9)
            T.play("sfx_Velkoz_VelkozR_OnBuffActivate", 0.8)
            p.r = { dir = ctx.dir, rank = ctx.rank, hit = {},
                beam = T.vfx("Velkoz_R_beam", { follow = player, height = 80, targetPos = far, track = 3 }),
                endFx = T.vfx("Velkoz_R_Beam_End", { pos = far, dir = ctx.dir, track = 3 }),
                eye = T.vfx("Velkoz_R_Beam_Eye", { model = true, track = 3 }) }
            T.vfx("Velkoz_R_Lens", { model = true })
            local ch
            ch = T.channel({ key = "R", seconds = 2.6, anim = "velkoz_spell4", lock = true,
                onTick = function(T) if p.r then VK.rTick(T, player, ch) end end,
                onEnd = function(T) VK.endR(T) end })
            p.rRecastAt = T.frame() + T.frames(VK.R_RECAST)
            p.rKey = true   -- the press that cast it
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { dec = {}, res = {}, slows = {}, qKill = {}, w = {}, e = {} } end,
        launchAuto = function(T, player, sw)
            local t = sw.target
            if not T.validTarget(t) then return end
            T.playKnown(sw.snd .. "_OnMissileLaunch", 0.8)
            T.vfx("Velkoz_BA_Cas", { model = true })
            T.vfx("Velkoz_BA_Beam", { follow = player, height = 80, target = t, targetHeight = T.midHeight(t), track = 0.15 })
            T.playKnown(sw.snd .. "_OnHit", 0.9)
            T.autoLands(player, t, false, sw)
        end,
        onAutoHit = function(T, player, t) if not t.isGrid then VK.refresh(T, t) end end,
        onKill = function(T, player, npc)
            local p = T.state().p
            local h = GetPtrHash(npc)
            local at = p.qKill[h]
            if at and T.frame() - at <= 2 then
                T.restoreMana(T.val(D.Q.dv.TooltipManaRefund, T.rank("Q")))
                T.vfx("Velkoz_Q_ManaRefund", { model = true })
            end
            p.qKill[h] = nil
        end,
        tick = function(T, player)
            local p = T.state().p
            for h, s in pairs(p.dec) do
                s.left = s.left - 1
                if s.left <= 0 or not T.validTarget(s.e) then T.vfxStop(s.fx); p.dec[h] = nil end
            end
            for h, r in pairs(p.res) do
                r.left = r.left - 1
                if r.left <= 0 or not T.validTarget(r.e) then T.vfxStop(r.fx); p.res[h] = nil end
            end
            for h, s in pairs(p.slows) do
                s.left = s.left - 1
                if s.left <= 0 or not T.validTarget(s.e) then p.slows[h] = nil
                else
                    s.step = s.step - 1
                    if s.step <= 0 then
                        s.step = T.frames(VK.SLOW_STEP)
                        T.slow(s.e, s.amount * s.left / s.total, VK.SLOW_STEP + 0.05)
                    end
                end
            end
            if p.qm and p.qm.left <= 0 then p.qm = nil end
            -- the ray ends early on a second R press after VK.R_RECAST s (casting is locked meanwhile, so read the key)
            local down = Input.IsButtonPressed(T.KEYS.R, player.ControllerIndex)
            if p.r and down and not p.rKey and T.frame() >= (p.rRecastAt or 0) then T.endChannel("recast") end
            p.rKey = down
            for i = #p.w, 1, -1 do
                if VK.wTick(T, player, p.w[i]) then table.remove(p.w, i) end
            end
            for i = #p.e, 1, -1 do
                local e = p.e[i]
                e.left = e.left - 1
                if e.left <= 0 then
                    table.remove(p.e, i)
                    local sp = D.E
                    T.vfxStop(e.tele)
                    T.vfx("Velkoz_E_explo", { pos = e.at })
                    T.play("sfx_Velkoz_VelkozE_explo", 0.9)
                    local any = false
                    for _, x in ipairs(T.enemiesNear(e.at, T.lu(sp.radius))) do
                        if VK.hit(T, player, x, T.calc(sp, "TotalDamage", e.rank)) and T.validTarget(x) then
                            any = true
                            if e.near then T.knockback(x, e.from, 100) end
                            T.knockUp(x, sp.dv.StunDuration)
                            T.vfx("Velkoz_E_Stun_tar", { follow = x, height = T.midHeight(x) * 2, track = sp.dv.StunDuration })
                        end
                    end
                    if any then T.play("sfx_Velkoz_VelkozEStun_OnBuffActivate", 0.7) end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            VK.endR(T)
            for _, s in pairs(p.dec) do T.vfxStop(s.fx) end
            for _, r in pairs(p.res) do T.vfxStop(r.fx) end
            for _, w in ipairs(p.w) do T.vfxStop(w.tele) end
            for _, e in ipairs(p.e) do T.vfxStop(e.tele) end
            p.dec, p.res, p.slows, p.qKill, p.w, p.e, p.qm = {}, {}, {}, {}, {}, {}, nil
        end,
    },
}) D = kit.def
