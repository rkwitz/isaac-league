-- Draven. Numbers from ../reference/league/draven (scripts/champ_info.py draven), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local DR = {}
DR.MAX_AXES = 2                                          -- wiki: up to two Spinning Axes at once
DR.BOUNCE = 1.2                                          -- DravenSpinningReturn mTravelTime: target to landing spot
DR.CATCH = 120                                           -- DravenSpinningReturn mLineWidth: the reticle he must stand in
DR.AHEAD = 0.75                                          -- the axe lands where his run takes him in 0.75 s (wiki: "into his path")
DR.SIDE = 100                                            -- standing still: on him or up to 100 to a side (wiki)
DR.E_RANGE, DR.E_SPEED, DR.E_KNOCK = 1100, 1400, 100     -- DravenDoubleShotMissile; knocked 100 aside (wiki: "aside")
DR.R_SPEED, DR.R_ACCEL, DR.R_GAP = 2000, 4500, 70        -- DravenR missile: max speed, acceleration; the two axes 70 apart
DR.R_RECAST = 1                                          -- DravenRDoublecast cooldownTime: recast after 1 s

-- League of Draven: Adoration stacks; champion kills cash them in for 25 + 2 a stack
function DR.stack(T, n)
    local p = T.state().p
    p.stacks = p.stacks + n
end

-- League glows the right axe (DravenSpinning), and the left one too with two spinning (DravenSpinningLeft)
function DR.glow(T)
    local p = T.state().p
    if p.qGlow == p.axes and p.qfx then return end
    T.vfxStop(p.qfx); p.qfx = nil
    p.qGlow = p.axes
    if p.axes > 0 then p.qfx = T.vfx("Draven_Q_buf", { model = true, bone = p.axes > 1 and { "r_weapon", "l_weapon" } or "r_weapon" }) end
end
-- Spinning Axe in hand: refreshed for AxeDuration on cast and on a catch, at most two
function DR.addAxe(T)
    local p = T.state().p
    p.axes = math.min(DR.MAX_AXES, p.axes + 1)
    p.qLeft = T.frames(D.Q.dv.AxeDuration)
    DR.glow(T)
    T.play("sfx_Draven_DravenSpinning_OnBuffActivate", 0.6)
end
function DR.dropAxes(T)
    local p = T.state().p
    p.axes, p.qLeft = 0, 0
    DR.glow(T)
    T.play("sfx_Draven_DravenSpinning_buffdeactivate", 0.5)
end

-- the axe ricochets off the target and lands 1.2 s later: in his path when he runs, else on him or to a side
function DR.bounce(T, player, t)
    local land
    local v = player.Velocity
    if v:Length() > 0.5 then
        land = player.Position + v:Normalized() * T.lu(T.ms() * DR.AHEAD)
    else
        local a = math.random() * 2 * math.pi
        land = player.Position + Vector(math.cos(a), math.sin(a)) * T.lu(DR.SIDE) * math.random()
    end
    land = T.room():GetClampedPosition(land, 10)
    local from = t.Position
    local dist = math.max(1, from:Distance(land) / T.lu(1))
    local ctx = { key = "Q", sp = {}, rank = 0, player = player, dir = T.dirTo(from, land), hits = {} }
    T.play("sfx_Draven_DravenSpinningReturn_OnMissileLaunch", 0.6)
    local fx = T.vfx("Draven_Q_reticle", { pos = land, track = DR.BOUNCE })
    local m = T.launch(ctx, { from = from, dir = ctx.dir, range = dist, speed = dist / DR.BOUNCE, width = 1,
                              vfx = "Draven_Q_Mis", height = 140, pierce = true, spec = {} })
    m.onEnd = function(T)
        T.vfxStop(fx)
        local pl = T.player()
        if pl and pl.Position:Distance(land) <= T.lu(DR.CATCH) + pl.Size then
            T.vfx("Draven_Q_ReticleCatchSuccess", { pos = land })
            T.play("sfx_Draven_DravenSpinningReturn_catch", 0.8)
            T.playAction("draven_spell1_arm_catches", 1, nil, true)
            DR.addAxe(T)
            T.state().s.W.cd = 0                         -- a catch refreshes Blood Rush
            DR.stack(T, D.passive.dv.StackGain)
            T.vfx("Draven_P_lesser", { model = true })
        end
    end
end

-- Whirling Death: two axes out to the room's edge or the first champion, then (or on recast) they slow to a stop
-- and home back on him; each pass hits an enemy once, 5% less for each enemy before it, down to 50%
function DR.rHit(T, player, r, e)
    local sp = D.R
    local mult = math.max(sp.dv.RMinDamagePercent / 100, 1 - sp.dv.RDamageReductionPerHit * r.n)
    r.n = r.n + 1
    T.damage(player, e, T.calc(sp, "RCalculatedDamage", r.rank) * mult, "physical")
    T.vfx("Draven_R_Tar", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Draven_DravenR_hit", 0.8)
    if T.isChampion(e) and e:Exists() and not e:IsDead() then
        if T.leagueHp(e) < T.state().p.stacks * sp.dv.RPassiveStacksCoefficient then e:Kill() end   -- execute
    end
end
function DR.rReverse(T, r)
    if r.phase ~= "out" then return end
    r.phase, r.hits, r.n = "stop", {}, 0
    T.state().s.R.recast = nil
end
function DR.tickR(T, player)
    local p = T.state().p
    local r = p.r
    if not r then return end
    local acc = T.lu(DR.R_ACCEL) / (T.FPS * T.FPS)
    local vmax = T.perFrame(DR.R_SPEED)
    if r.phase == "stop" then
        r.speed = r.speed - acc
        if r.speed <= 0 then r.speed, r.phase = 0, "back" end
    elseif r.phase == "back" then
        local d = player.Position - r.pos
        local len = d:Length()
        if len <= r.speed + player.Size then
            T.vfxStop(r.fx1); T.vfxStop(r.fx2)
            T.play("sfx_Draven_DravenR_buffdeactivate", 0.7)
            p.r = nil
            return
        end
        r.dir = d * (1 / len)
        r.speed = math.min(vmax, r.speed + acc)
    end
    local step = r.speed
    if r.phase ~= "stop" and step > 0 then
        for _, e in ipairs(T.inLine(r.pos, r.dir, step, T.lu(D.R.width))) do
            local h = GetPtrHash(e)
            if not e.isGrid and not r.hits[h] and T.validTarget(e) then
                r.hits[h] = true
                DR.rHit(T, player, r, e)
                if r.phase == "out" and T.isChampion(e) then DR.rReverse(T, r) end
            end
        end
    end
    r.pos = r.pos + r.dir * step
    if r.phase == "out" and not T.room():IsPositionInRoom(r.pos, 0) then
        r.pos = T.room():GetClampedPosition(r.pos, 0)
        DR.rReverse(T, r)
    end
    local side = Vector(-r.dir.Y, r.dir.X) * T.lu(DR.R_GAP)
    T.moveVfx(r.fx1, r.pos + side, r.dir)
    T.moveVfx(r.fx2, r.pos - side, r.dir)
end

local kit = T.define("draven", {
    base = { hp = 675, hpLvl = 104, regen = 3.75, regenLvl = 0.7, ad = 64, adLvl = 3.4, armor = 29, armorLvl = 4.5, mr = 33, mrLvl = 1.1, ms = 330, range = 550, as = 0.679, asLvl = 0.027, windupOffset = -0.1188 },
    mana = { 361, 39, 1.61, 0.13 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "draven_idle1", run = "draven_run", death = "draven_death", runSpeed = 344,   -- the run clip's own speed (feet) x skin scale
        len = {
            draven_attack1 = 1.5, draven_attack2 = 1.5, draven_beam_channel = 1.1, draven_beam_winddown = 2.3,
            draven_beam_windup = 2.13, draven_channel = 1.03, draven_channel_windup = 1.03, draven_crit = 1.5,
            draven_crit_left = 1.43, draven_dance = 12.63, draven_death = 5.03, draven_idle1 = 1.7,
            draven_idle1_botharms = 1.7, draven_idle2 = 4.57, draven_idle3 = 8.23, draven_idle4 = 5,
            draven_idle5 = 4.8, draven_joke = 7.3, draven_laugh = 7.87, draven_run = 1.03,
            draven_run_arms_out = 1.03, draven_spell1_arm_catches = 0.7, draven_spell1_rwpn_off = 0.7, draven_spell1_spin_left_right = 1.03,
            draven_spell2 = 1.03, draven_spell3 = 1.53, draven_spell4 = 1.47, draven_taunt = 3.53,
        },
        impact = { draven_attack1 = 7.2, draven_attack2 = 7.2, draven_crit = 7.2, draven_crit_left = 7.2 },   -- castFrame
    },
    attack = {
        anims = { "draven_attack1", "draven_attack2" }, crit = "draven_crit",
        snd = { "sfx_Draven_DravenBasicAttack", "sfx_Draven_DravenBasicAttack2" },
        missile = { vfx = "Draven_BA_Mis", speed = 1600 },   -- DravenAttackP_R / _L (Draven_BA2_Mis)
        hit = "Draven_BA_Tar", critHit = "Draven_Crit_Tar",
    },
    greet = "vo_Draven_Move2DStandard",
    killVo = "vo_Draven_Laugh3DGeneral",
    -- League of Draven: an Adoration stack for each non-champion kill and each axe caught; a champion kill pays
    -- 25 + 2 gold a stack and spends them all; dying loses half. Whirling Death executes below the stack count.
    passive = {
        name = "League of Draven",
        dv = { PassiveGoldBase = 25, PassiveGoldPerStack = 2, PercentOfStacksLost = 50, StackGain = 1, StackGainEnemy = 10, CherryStacksPerRoundBeforeMultiplier = 10, CherryStackMultiplier = 5 },
        calc = {
            DravenPassiveGoldEarned = function(T, v, c) local K = T.state(); return K and K.p.gold or 0 end,
            DravenPassiveHighestBounty = function(T, v, c) local K = T.state(); return K and K.p.best or 0 end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Spinning Axe: the next attack deals TotalDamage more and ricochets up, landing 1.2 s later in his path (or by
    -- him when standing); standing in the reticle as it lands catches it: another axe, Blood Rush refreshed, a stack
    Q = {
        name = "Spinning Axe", spell = "DravenSpinning",
        kind = "self",
        cd = { 12, 12, 11, 10, 9, 8, 8 }, cost = 45,
        dv = { BaseDamage = { 35, 40, 45, 50, 55, 60, 65 }, ADScaling = { 0.65, 0.75, 0.85, 0.95, 1.05, 1.15, 1.25 }, DurationTOOLTIP = 6, AxeDuration = 5.75, Effect2Amount = 75, Effect4Amount = 5.75 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("ADScaling") * T.bonusAd() end,
        },
        vo = "vo_Draven_Spell3DQPCast", voChance = 0.4,
        fire = function(T, ctx)
            T.vfx("Draven_Q_activation", { model = true })
            DR.addAxe(T)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Blood Rush: Temp_MSMod% move speed decaying over 1.5 s and Temp_AS% attack speed for 3 s
    W = {
        name = "Blood Rush", spell = "DravenFury",
        kind = "self",
        cd = 12, cost = { 40, 35, 30, 25, 20, 15 }, anim = "draven_spell2",
        dv = { AttackSpeed = { 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45 }, AttackSpeedDuration = 3, MoveSpeed = { 0.45, 0.5, 0.55, 0.6, 0.65, 0.7, 0.75 }, MoveSpeedDuration = 1.5, Temp_MSMod = { 45, 50, 55, 60, 65, 70, 75 }, Temp_MSDuration = 1.5, Temp_AS = { 20, 20, 25, 30, 35, 40, 45 }, Temp_ASDuration = 3, Temp_MSDecay = { -0.056, -0.062, -0.069, -0.075, -0.081, -0.087, -0.094 }, Effect2Amount = { 45, 50, 55, 60, 65, 70, 75 }, Effect3Amount = 1.5, Effect4Amount = { 20, 20, 25, 30, 35, 40, 45 }, Effect5Amount = 3, Effect6Amount = { -0.056, -0.062, -0.069, -0.075, -0.081, -0.087, -0.094 } },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            T.buff("BloodRushMs", { ms = T.val(sp.dv.Temp_MSMod, r) / 100, seconds = sp.dv.Temp_MSDuration, decay = true })
            T.buff("BloodRushAs", { as = T.val(sp.dv.Temp_AS, r) / 100, seconds = sp.dv.Temp_ASDuration })
            T.vfx("Draven_W_move_buf", { model = true, track = sp.dv.Temp_MSDuration })
            T.vfx("Draven_W_attack_buf", { model = true, track = sp.dv.Temp_ASDuration })
            T.play("sfx_Draven_DravenFuryBuff_OnBuffActivate", 0.6)
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Stand Aside: an axe 1100 out (1400, 130 wide) through everything: TotalDamage, knocked aside off its path, slowed
    E = {
        name = "Stand Aside", spell = "DravenDoubleShot",
        kind = "line", pierce = true,
        cd = { 19, 18, 17, 16, 15, 14, 14 }, cost = 70, cast = 0.25, anim = "draven_spell3", range = DR.E_RANGE, width = 130, speed = DR.E_SPEED,
        vfx = { mis = "Draven_E_mis", hit = "Draven_E_Tar" },
        snd = { mis = "sfx_Draven_DravenDoubleShotMissile_OnMissileLaunch", hit = "sfx_Draven_DravenDoubleShotMissile_OnHit" },
        vo = "vo_Draven_DravenDoubleShot_cast3D",
        dv = { BaseDamage = { 40, 75, 110, 145, 180, 215, 250 }, SlowAmount = { 15, 20, 25, 30, 35, 40, 45 }, SlowDuration = 2, KnockbackDuration = 0.5, Effect1Amount = { 40, 75, 110, 145, 180, 215, 250 }, Effect2Amount = { 15, 20, 25, 30, 35, 40, 45 }, Effect3Amount = 2, Effect4Amount = 0.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.5 * T.bonusAd() end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        onHit = function(T, ctx, e)
            if e.isGrid or not T.validTarget(e) then return end
            local sp = ctx.sp
            T.slow(e, T.val(sp.dv.SlowAmount, ctx.rank) / 100, sp.dv.SlowDuration)
            local side = Vector(-ctx.dir.Y, ctx.dir.X)
            if (e.Position - ctx.from):Dot(side) < 0 then side = -side end
            T.knockUp(e, sp.dv.KnockbackDuration)
            T.knockback(e, e.Position - side * 10, DR.E_KNOCK)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Whirling Death: two axes (2000, 160 wide) to the room's edge or the first champion, then (or on recast after
    -- 1 s) back to him; each pass RCalculatedDamage, 5% less per enemy before, at least 50%; executes champions left
    -- under his Adoration stacks
    R = {
        name = "Whirling Death", spell = "DravenRCast",
        kind = "line",
        cd = { 100, 100, 90, 80, 0, 0, 0 }, cost = 100, cast = 0.5, anim = "draven_spell4", range = 5000, width = 160,
        vfx = { cast = "Draven_R_cas" },
        snd = { mis = false, hit = false },
        vo = "vo_Draven_DravenRCast_cast3D", voChance = 1,
        dv = { RBaseDamage = { 100, 200, 300, 400, 500, 600, 700 }, RMinDamagePercent = 50, RDamageReductionPerHit = 0.05, RCoefficient = { 0.9, 1.1, 1.3, 1.5, 1.7, 1.9, 2.1 }, RPassiveStacksCoefficient = 1 },
        calc = {
            RCalculatedDamage = function(T, v, c) return v("RBaseDamage") + v("RCoefficient") * T.bonusAd() end,
            RPassiveTrueDamage = function(T, v, c) local K = T.state(); return (K and K.p.stacks or 0) * v("RPassiveStacksCoefficient") end,
        },
        fire = function(T, ctx)
            local p, player = T.state().p, ctx.player
            if p.r then T.vfxStop(p.r.fx1); T.vfxStop(p.r.fx2) end
            T.vfx("Draven_R_cas_ground", { pos = player.Position })
            T.play("sfx_Draven_DravenR_OnMissileLaunch", 0.9)
            T.play("sfx_Draven_DravenR_buffactivate", 0.6)
            p.r = { pos = player.Position, dir = ctx.dir, speed = T.perFrame(DR.R_SPEED), phase = "out", hits = {}, n = 0, rank = ctx.rank,
                    fx1 = T.vfx("Draven_R_mis", { pos = player.Position, dir = ctx.dir, height = 60, track = 1 }),
                    fx2 = T.vfx("Draven_R_mis", { pos = player.Position, dir = ctx.dir, height = 60, track = 1 }) }
            T.state().s.R.recast = { left = T.frames(30), text = "R", ready = T.frame() + T.frames(DR.R_RECAST) }
        end,
        recast = function(T, rc, player, aim)
            local r = T.state().p.r
            if not r then T.state().s.R.recast = nil; return false end
            if T.frame() < rc.ready then return false end
            DR.rReverse(T, r)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "stacks", "gold", "best" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { axes = 0, qLeft = 0, stacks = 0, gold = 0, best = 25 } end,
        attackAnim = function(T, n, player, t)
            local q = T.state().p.axes > 0
            if q then T.vo(n == 0 and "vo_Draven_DravenSpinningAttack_cast3D" or "vo_Draven_DravenSpinningAttack2_cast3D", 0.15)
            else T.vo(n == 0 and "vo_Draven_DravenBasicAttack_cast3D" or "vo_Draven_DravenBasicAttack2_cast3D", 0.1) end
            return n == 0 and "draven_attack1" or "draven_attack2",
                   (q and "sfx_Draven_DravenSpinningAttack" or "sfx_Draven_DravenBasicAttack") .. (n == 0 and "" or "2")
        end,
        -- right hand (Attack1) or left (Attack2); a Spinning Axe swing throws the spinning axe and spends one
        launchAuto = function(T, player, sw)
            local p, t = T.state().p, sw.target
            if not T.validTarget(t) then return end
            local q = p.axes > 0 and sw.snd:find("Spinning") ~= nil
            local left = sw.anim == "draven_attack2"
            if q then
                p.axes = p.axes - 1
                DR.glow(T)
            end
            local ev = "sfx_Draven_DravenAttackP_" .. (left and "L" or "R") .. (q and "Q" or "")
            local vfx = q and (left and "Draven_Q_Alt_mis" or "Draven_Q_Mis") or (left and "Draven_BA2_Mis" or "Draven_BA_Mis")
            local ctx = { key = "A", sp = {}, rank = 0, player = player, dir = T.dirTo(player.Position, t.Position) }
            T.playKnown(ev .. "_OnMissileLaunch", 0.8)
            T.playKnown(ev .. "_OnMissileCast", 0.6)
            T.launch(ctx, { target = t, speed = D.attack.missile.speed, height = 70, vfx = vfx,
                onArrive = function(_, _, e)
                    T.playKnown(ev .. "_OnHit", 0.9)
                    p.qHit = q
                    T.autoLands(player, e, false, sw)
                    p.qHit = false
                end })
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            if not p.qHit or t.isGrid then return end
            if T.validTarget(t) then
                T.damage(player, t, T.calc(D.Q, "TotalDamage", math.max(1, T.rank("Q"))), "physical")
                T.vfx("Draven_Q_Tar", { follow = t, height = T.midHeight(t) })
            end
            DR.bounce(T, player, t)
        end,
        locomotion = function(T, moving)
            if T.state().p.axes > 0 then return moving and "draven_run_arms_out" or "draven_spell1_spin_left_right", D.anims.runSpeed end
        end,
        slotText = function(T, k) if k == "Q" then local n = T.state().p.axes; return n > 0 and tostring(n) or nil end end,
        onKill = function(T, player, npc)
            local p, pv = T.state().p, D.passive.dv
            if T.isChampion(npc) then
                local g = pv.PassiveGoldBase + pv.PassiveGoldPerStack * p.stacks
                T.addGold(g, npc.Position)
                p.gold = p.gold + g
                p.stacks = 0
                T.vfx("Draven_P", { model = true })
                T.play("sfx_Draven_DravenNewPassive_buffactivate", 0.8)
            else
                DR.stack(T, pv.StackGain)
            end
            p.best = pv.PassiveGoldBase + pv.PassiveGoldPerStack * p.stacks
        end,
        onLethal = function(T, player)
            local p = T.state().p
            p.stacks = math.floor(p.stacks * (1 - D.passive.dv.PercentOfStacksLost / 100))
            return false
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.axes > 0 then
                p.qLeft = p.qLeft - 1
                if p.qLeft <= 0 then DR.dropAxes(T) end
            end
            p.best = D.passive.dv.PassiveGoldBase + D.passive.dv.PassiveGoldPerStack * p.stacks
            DR.tickR(T, player)
        end,
        newRoom = function(T)
            local p = T.state().p
            if p.r then T.vfxStop(p.r.fx1); T.vfxStop(p.r.fx2); p.r = nil; T.state().s.R.recast = nil end
            p.qfx = nil; DR.glow(T)   -- a new room clears every effect: the axes in hand glow again
        end,
    },
}) D = kit.def
