-- Ornn. Numbers from ../reference/league/ornn (scripts/champ_info.py ornn), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local OR = {}
OR.P_AMP = 0.1                                 -- wiki (Master Craftsman): +10% bonus armor, MR and health
OR.BRITTLE_CC, OR.BRITTLE_KB = 1.3, 150        -- wiki: brittle CC lasts 30% longer; the attack knock-back (no distance given)
OR.BRITTLE_CAP = { 200, 275, 350, 425, 500 }   -- wiki: brittle damage cap on monsters by Bellows Breath rank
OR.Q_PAST, OR.Q_DELAY, OR.Q_PILLAR = 200, 1.125, 90   -- wiki: stops 200 past the first champion; erupts after 1.125 s;
                                                      -- the pillar's radius isn't given
OR.W_TICK = 0.15                               -- wiki: a tick every 0.15 s
OR.E_CHEAT = 150                               -- DashWallCheating
OR.R_RECAST = 1.25                             -- wiki: recast after 1.25 s
OR.R_ACCEL = 400                               -- the elemental's speed-up a second, 450 to RMissileMaxSpeed (no rate in the wiki)
OR.R_DASH, OR.R_DASH_SPEED = 300, 1650         -- the recast headbutt (no distance in the bins or wiki)

function OR.p(T) return T.state().p end
function OR.clamp(pos, m)
    local room = Game():GetRoom()
    local tl, br = room:GetTopLeftPos(), room:GetBottomRightPos()
    return Vector(math.max(tl.X + m, math.min(br.X - m, pos.X)), math.max(tl.Y + m, math.min(br.Y - m, pos.Y)))
end

-- Brittle: CC on a brittle enemy lasts 30% longer and consumes it for BrittlePercentMaxHPCalc max-health magic damage
function OR.brittle(T, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p = OR.p(T)
    local h = GetPtrHash(e)
    local b = p.brittle[h]
    if b then T.vfxStop(b.fx) else T.play("sfx_Ornn_OrnnVulnerableDebuff_OnBuffActivate", 0.6) end
    local sec = D.W.dv.BrittleDuration
    p.brittle[h] = { e = e, left = T.frames(sec),
        fx = T.vfx("Ornn_W_Debuff_overlay", { follow = e, height = T.midHeight(e), track = sec }) }
end
function OR.consume(T, player, e)
    local p = OR.p(T)
    local h = GetPtrHash(e)
    local b = p.brittle[h]
    if not b then return false end
    p.brittle[h] = nil
    T.vfxStop(b.fx)
    local cap = OR.BRITTLE_CAP[math.max(1, math.min(5, T.rank("W")))]
    T.maxHpDamage(player, e, T.calc(D.W, "BrittlePercentMaxHPCalc", math.max(1, T.rank("W"))), "magic", cap)
    T.vfx("Ornn_W_Debuff_hit", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Ornn_OrnnVulnerableDebuff_burn", 0.8)
    return true
end
function OR.knockUp(T, player, e, sec)
    if OR.consume(T, player, e) then sec = sec * OR.BRITTLE_CC end
    T.knockUp(e, sec)
    T.stun(e, sec)
end
function OR.brittleTick(T)
    local p = OR.p(T)
    for h, b in pairs(p.brittle) do
        b.left = b.left - 1
        if b.left <= 0 or not b.e:Exists() or b.e:IsDead() then
            p.brittle[h] = nil
            T.vfxStop(b.fx)
            if b.e:Exists() then T.play("sfx_Ornn_OrnnVulnerableDebuff_buffdeactivate", 0.4) end
        end
    end
end

-- Master Craftsman: 10% more bonus armor, magic resist and health
function OR.craftTick(T)
    local p = OR.p(T)
    if T.frame() % 15 ~= 0 then return end
    local a = (T.bonusArmor() - p.amp.a) * OR.P_AMP
    local m = (T.bonusMr() - p.amp.m) * OR.P_AMP
    local h = (T.bonusHp() - p.amp.h) * OR.P_AMP
    if math.abs(a - p.amp.a) + math.abs(m - p.amp.m) + math.abs(h - p.amp.h) < 0.5 then return end
    p.amp = { a = a, m = m, h = h }
    T.buff("MasterCraftsman", { armor = a, mr = m, hp = h, seconds = 1e6 })
end

-- terrain: Isaac's rocks and walls, and Ornn's pillars
function OR.solid(T, pos, pad)
    local room = Game():GetRoom()
    if not room:IsPositionInRoom(pos, 0) then return true end
    local c = room:GetGridCollisionAtPos(pos)
    if c ~= GridCollisionClass.COLLISION_NONE and c ~= GridCollisionClass.COLLISION_PIT then return true end
    for _, pl in ipairs(OR.p(T).pillars) do
        if pl.up and pos:Distance(pl.pos) <= T.lu(OR.Q_PILLAR) + (pad or 0) then return pl end
    end
    return false
end

-- Volcanic Rupture: a piercing fissure that stops 200 past the first champion; a pillar erupts at its end
function OR.fissure(T, ctx)
    local p, sp, player = OR.p(T), ctx.sp, ctx.player
    local m
    local champ = false
    m = T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = sp.speed, width = sp.width, height = 0, pierce = true, vfx = "Ornn_Q_mis",
        spec = { onHit = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            T.damage(player, e, T.calc(sp, "TotalDamage", c.rank), "physical", true)
            T.slow(e, sp.dv.SlowAmount / 100, sp.dv.SlowDuration)
            T.vfx(T.isChampion(e) and "Ornn_Q_hit_tar" or "Ornn_Q_hit_tar_minion", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Ornn_OrnnQ_OnHitLocation", 0.6)
            if T.isChampion(e) and not champ then
                champ = true
                m.left = math.min(m.left, (e.Position - m.pos):Dot(m.dir) + T.lu(OR.Q_PAST))
            end
        end } })
    m.onEnd = function(T, c, pos) OR.pillar(T, player, pos) end
    T.vfx("Ornn_Q_ground", { pos = player.Position, dir = ctx.dir })
    T.play("sfx_Ornn_OrnnQ_OnMissileLaunch", 0.8)
end
function OR.pillar(T, player, pos)
    local p = OR.p(T)
    pos = OR.clamp(pos, 20)
    local pl = { pos = pos, delay = T.frames(OR.Q_DELAY), left = T.frames(D.Q.dv.PillarDuration), up = false,
                 mark = T.vfx("Ornn_Q_Indicator", { pos = pos, track = OR.Q_DELAY }) }
    table.insert(p.pillars, pl)
    T.play("sfx_Ornn_OrnnQ_spellonmissileend", 0.6)
end
function OR.breakPillar(T, pl, quiet)
    local p = OR.p(T)
    for i, x in ipairs(p.pillars) do if x == pl then table.remove(p.pillars, i); break end end
    T.vfxStop(pl.fx)
    T.vfxStop(pl.mark)
    if not quiet then
        T.vfx("Ornn_Q_tar_despawn", { pos = pl.pos })
        T.play("sfx_Ornn_OrnnQ_pillar_break", 0.8)
    end
end
function OR.pillarTick(T, player)
    local p = OR.p(T)
    for i = #p.pillars, 1, -1 do
        local pl = p.pillars[i]
        if not pl.up then
            pl.delay = pl.delay - 1
            if pl.delay <= 0 then
                pl.up = true
                pl.fx = T.vfx("Ornn_Q_tar", { pos = pl.pos, track = D.Q.dv.PillarDuration })
                T.play("sfx_Ornn_OrnnQ_OnMissileCast", 0.7)
            end
        else
            -- Searing Charge's dash keeps it from crumbling mid-charge
            if not (p.e and T.dashing()) then pl.left = pl.left - 1 end
            if pl.left <= 0 then OR.breakPillar(T, pl) else
                local r = T.lu(OR.Q_PILLAR)
                for _, e in ipairs(T.enemiesNear(pl.pos, r + 40)) do   -- it shoulders aside what it rises under
                    if not e.isGrid and e.GridCollisionClass ~= EntityGridCollisionClass.GRIDCOLL_NONE then
                        local d = e.Position - pl.pos
                        if d:Length() < r + e.Size then
                            e.Position = pl.pos + (d:Length() > 0.1 and d:Normalized() or Vector(1, 0)) * (r + e.Size)
                        end
                    end
                end
                if not T.dashing() then
                    local d = player.Position - pl.pos
                    if d:Length() < r + player.Size then
                        player.Position = pl.pos + (d:Length() > 0.1 and d:Normalized() or Vector(1, 0)) * (r + player.Size)
                    end
                end
            end
        end
    end
end

-- Bellows Breath: Ornn marches forward at 35% of his speed for 0.75 s, breathing fire every 0.15 s; the last gout
-- reaches farther and leaves enemies Brittle
function OR.wTick(T, player)
    local p, sp = OR.p(T), D.W
    local w = p.w
    if not w then return end
    w.t = w.t + 1
    if w.t >= w.next then
        w.n = w.n + 1
        w.next = w.next + OR.W_TICK * 30
        local last = w.n >= sp.dv.NumberOfTicks
        local len = last and sp.dv.FinalTickRectangleLength or sp.dv.RectangleLength
        for _, e in ipairs(T.inLine(player.Position, w.dir, T.lu(len), T.lu(sp.dv.RectangleWidth / 2))) do
            if not e.isGrid and T.validTarget(e) then
                local _, maxHp = T.leagueHp(e)
                local amt = math.max(T.val(sp.dv.MinimumDamagePerTick, w.rank), T.val(sp.dv.PercentHPPerTick, w.rank) * maxHp)
                if not T.isChampion(e) then amt = math.min(amt, T.val(sp.dv.MonsterDamagePerTickCap, w.rank)) end
                T.damage(player, e, amt, "magic", true)
                if not w.hit[GetPtrHash(e)] then
                    w.hit[GetPtrHash(e)] = true
                    T.vfx("Ornn_W_hit_tar", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Ornn_OrnnW_hit", 0.5)
                end
                if last then OR.brittle(T, e) end
            end
        end
        if last then p.w = nil; T.vfxStop(w.fx) end
    end
end

-- Searing Charge: a charge that hits what it passes; ramming terrain (or ending within 150 of it) sends out a
-- shockwave that knocks up and stuns, hits those the charge missed and breaks his pillars
function OR.eTick(T, player)
    local p = OR.p(T)
    local e = p.e
    if not e or e.boom then return end
    local ds = T.state().dash
    if not ds then return end
    local ahead = player.Position + ds.dir * (player.Size + ds.speed + 2)
    if OR.solid(T, ahead) then e.wall = true; ds.left = 0 end
end
function OR.eEnd(T, ctx, pos)
    local p, sp, player = OR.p(T), D.E, ctx.player
    local e = p.e
    if not e then return end
    p.e = nil
    T.vfxStop(e.fx)
    local wall = e.wall
    if not wall then
        for d = 10, T.lu(OR.E_CHEAT) + player.Size, 10 do
            if OR.solid(T, pos + e.dir * d) then wall = true; break end
        end
    end
    if not wall then T.playAction("ornn_spell3_2idle", 1, e.dir, true); return end
    local r = T.lu(sp.dv.ShockwaveRadius)
    T.vfx("Ornn_E_Explosion", { pos = pos })
    T.play("sfx_Ornn_OrnnE_BuffOnMoveEnd_explosion", 1)
    T.playAction("ornn_spell3_hit", 1, e.dir, true)
    for _, x in ipairs(T.enemiesNear(pos, r)) do
        if not x.isGrid and T.validTarget(x) then
            if not ctx.hits[GetPtrHash(x)] then T.damage(player, x, T.calc(sp, "TotalDamage", ctx.rank), "physical", true) end
            OR.knockUp(T, player, x, sp.dv.KnockupDuration)
            T.play("sfx_Ornn_OrnnEKnockUp_OnBuffActivate", 0.5)
        end
    end
    for i = #p.pillars, 1, -1 do
        local pl = p.pillars[i]
        if pl.pos:Distance(pos) <= r + T.lu(OR.Q_PILLAR) then OR.breakPillar(T, pl) end
    end
end

-- Call of the Forge God: the elemental rises far off in the aimed direction and stampedes back to where Ornn
-- cast, speeding up; once, after 1.25 s, Ornn can headbutt: meeting it turns it his way, empowered
function OR.waveTick(T, player)
    local p, sp = OR.p(T), D.R
    local w = p.wave
    if not w then return end
    w.t = w.t + 1
    if w.t < w.delay then return end
    if not w.launched then
        w.launched = true
        T.play(w.second and "sfx_Ornn_OrnnRWave2_OnMissileLaunch" or "sfx_Ornn_OrnnRWave_OnMissileLaunch", 0.9)
    end
    if not w.second then w.speed = math.min(sp.dv.RMissileMaxSpeed, w.speed + OR.R_ACCEL / 30) end
    local step = math.min(T.perFrame(w.speed), w.left)
    for _, e in ipairs(T.inLine(w.pos, w.dir, step, T.lu(w.width))) do
        if not e.isGrid and T.validTarget(e) and not w.hit[GetPtrHash(e)] then
            w.hit[GetPtrHash(e)] = true
            T.damage(player, e, T.calc(sp, "RDamageCalc", w.rank), "magic", true)
            if w.second then
                OR.knockUp(T, player, e, w.first and sp.dv.RStunDuration or T.calc(sp, "MinStun", w.rank))
                w.first = false
            else
                T.slow(e, T.val(sp.dv.RSlowPercentBasePreMath, w.rank) / 100, sp.dv.RSlowDuration)
            end
            OR.brittle(T, e)
            T.vfx("Ornn_R_hit_tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Ornn_OrnnRWave_OnHit", 0.6)
        end
    end
    w.pos = w.pos + w.dir * step
    w.left = w.left - step
    T.moveVfx(w.fx, w.pos, w.dir)
    -- the headbutt meets it
    if p.butt and not w.second and player.Position:Distance(w.pos) <= T.lu(w.width) + player.Size then
        OR.redirect(T, player, w, p.butt.dir)
        return
    end
    if w.left <= 0 or OR.clamp(w.pos, -40):Distance(w.pos) > 0.5 then OR.waveEnd(T) end
end
function OR.redirect(T, player, w, dir)
    local p, sp = OR.p(T), D.R
    T.vfxStop(w.fx)
    T.vfx("Ornn_R_explosion", { pos = w.pos })
    T.play("sfx_Ornn_OrnnR_redirect_hit", 1)
    T.playAction("ornn_spell4_hit", 1, dir, true)
    local ds = T.state().dash
    if ds then ds.left = 0 end
    p.butt = nil
    p.wave = { rank = w.rank, t = 0, delay = 0, pos = player.Position, dir = dir, speed = 1650, width = 200, hit = {}, first = true,
               second = true, left = T.lu(3500),
               fx = T.vfx("Ornn_R_Wave_Mis2", { pos = player.Position, dir = dir, height = 0, track = 5 }) }
    T.play("sfx_Ornn_OrnnRWave2_OnMissileCast", 0.8)
    T.state().s.R.recast = nil
end
function OR.waveEnd(T)
    local p = OR.p(T)
    local w = p.wave
    if not w then return end
    p.wave = nil
    T.vfxStop(w.fx)
    T.vfxStop(w.mark)
    T.state().s.R.recast = nil
end

local kit = T.define("ornn", {
    base = { hp = 660, hpLvl = 109, regen = 9, regenLvl = 0.9, ad = 69, adLvl = 3.5, armor = 33, armorLvl = 5.2, mr = 32, mrLvl = 2.05, ms = 335, range = 175, as = 0.625, asLvl = 0.02, windupOffset = 0 },
    mana = { 341, 65, 1.6, 0.12 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "ornn_idle1", run = "ornn_run", death = "ornn_death", runSpeed = 243.9,   -- the run clip's own speed (feet) x skin scale
        spawn = "ornn_respawn",   -- played in the recall arrival beam
        len = {
            ornn_attack1 = 2.17, ornn_attack2 = 2.23, ornn_attack3 = 2.17, ornn_channel_in = 1.33,
            ornn_channel_loop = 1.03, ornn_crit = 2.17, ornn_dance = 0.7, ornn_dancein = 0.7,
            ornn_death = 4.33, ornn_forge = 4.13, ornn_forge_toidle = 1.87, ornn_forge_torun = 1.3,
            ornn_idle1 = 4, ornn_idle1_look = 7.97, ornn_idle2 = 5.67, ornn_idlein = 6.53,
            ornn_idlein_toidle = 4.9, ornn_joke = 13, ornn_laugh = 7.33, ornn_recall = 8.67,
            ornn_respawn = 1.5, ornn_run = 1.07, ornn_run_haste = 1.2, ornn_run_slow = 1.07,
            ornn_spell1 = 0.43, ornn_spell1_toidle = 6.53, ornn_spell1_torun = 2.4, ornn_spell2 = 0.97,
            ornn_spell2_attack = 2.03, ornn_spell2_to_idle = 6.17, ornn_spell2_torun = 1.1, ornn_spell3 = 0.57,
            ornn_spell3_2idle = 1.4, ornn_spell3_2run = 0.8, ornn_spell3_dash = 0.47, ornn_spell3_hit = 0.37,
            ornn_spell3_hit_toidle = 1.57, ornn_spell4 = 0.63, ornn_spell4_charge = 0.33, ornn_spell4_hit = 0.23,
            ornn_spell4_hit_to_idle = 6, ornn_spell4_hit_to_run = 2.23, ornn_spell4_toidle = 6.33, ornn_spell4_torun = 2.1,
            ornn_spell4_windup = 0.53, ornn_taunt = 5.67,
        },
        impact = { ornn_attack1 = 8.5, ornn_attack2 = 8.5, ornn_attack3 = 8.5, ornn_crit = 11 },   -- castFrame
    },
    attack = {
        anims = { "ornn_attack1", "ornn_attack2", "ornn_attack3" }, crit = "ornn_crit",
        snd = { "sfx_Ornn_OrnnBasicAttack", "sfx_Ornn_OrnnBasicAttack2", "sfx_Ornn_OrnnBasicAttack3" },
        hit = "Ornn_BA_Tar1", critHit = "Ornn_BA_Tar1",
    },
    greet = "vo_Ornn_Move2DFirst",
    killVo = "vo_Ornn_Kill3DGeneral",
    -- Living Forge: Isaac's shop already opens anywhere once a room is clear, which is Ornn's forge rule; Master
    -- Craftsman's 10% (OR.craftTick). Masterwork upgrades have no Isaac counterpart (no Mythic items)
    passive = {
        name = "Living Forge",
        dv = { MasterworkLevel = 13, BaseStatAmp = 0.1, AdditionalMythicStatAmp = 0.04, GameModeInteger = 1, UpgradeTotalGoldValue = 1000, UpgradeADEff = 35, UpgradeAPEff = 20, UpgradeHPEff = 2.66, UpgradeAREff = 20, UpgradeMREff = 18, UpgradeAHEff = 31.25, UpgradeASEff = 30 },
        tip = "Ornn gains an additional 10% bonus Armor, Magic Resist and Health from all sources.\n\nOrnn can forge items anywhere out of combat (once a room is clear).",
    },
    -- Volcanic Rupture: OR.fissure, OR.pillar
    Q = {
        name = "Volcanic Rupture", spell = "OrnnQ",
        kind = "custom",
        cd = { 9, 9, 8.5, 8, 7.5, 7, 6.5 }, cost = 45, cast = 0.3, anim = "ornn_spell1", range = 750, width = 65, speed = 1800,
        snd = { cast = "sfx_Ornn_OrnnQ_OnCast", mis = false, hit = false },
        vfx = { cast = "Ornn_Q_Cas_Hand" },
        vo = "vo_Ornn_OrnnQ_cast3D",
        dv = { BaseDamage = { -5, 20, 45, 70, 95, 120, 145 }, PillarDuration = 4, SlowAmount = 40, SlowDuration = 2, Effect1Amount = { 20, 20, 45, 70, 95, 120, 145 }, Effect2Amount = 1, Effect3Amount = 4, Effect5Amount = 40, Effect6Amount = 2 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 1.1 * T.totalAd() end,
        },
        fire = function(T, ctx) OR.fissure(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bellows Breath: OR.wTick; Brittle: OR.brittle / OR.consume
    W = {
        name = "Bellows Breath", spell = "OrnnW",
        kind = "custom",
        cd = { 12.5, 12, 11.5, 11, 10.5, 10, 9.5 }, cost = { 45, 50, 55, 60, 65, 70 }, cast = 0, anim = "ornn_spell2", range = 500,
        snd = { cast = "sfx_Ornn_OrnnW_OnCast", mis = false, hit = false },
        vfx = { cast = "Ornn_W_Cas_Mouth" },
        dv = { MinimumDamagePerTick = { 6, 16, 26, 36, 46, 56, 66 }, NumberOfTicks = 5, BaseDamageTooltip = { 50, 100, 150, 200, 250, 300, 350 }, BreathDuration = 0.75, RectangleWidth = 175, RectangleLength = 500, MovementSpeedReduction = 0.35, FinalTickRectangleLength = 560, PercentHPPerTick = { 0.022, 0.024, 0.026, 0.028, 0.03, 0.032, 0.034 }, MaxPercentHPPerTickTooltip = { 11, 12, 13, 14, 15, 16, 17 }, MonsterDamagePerTickCap = { 40, 52, 64, 76, 88, 100, 112 }, BrittleDuration = 3 },
        calc = {
            BrittlePercentMaxHPCalc = function(T, v, c) return T.byLevel(0.09, 0.17) end,
            TotalMinimumDamage = function(T, v, c) return (v("MinimumDamagePerTick")) * (v("NumberOfTicks")) end,
            TotalMonsterDamageCap = function(T, v, c) return (v("MonsterDamagePerTickCap")) * (v("NumberOfTicks")) end,
        },
        pct = { BrittlePercentMaxHPCalc = true },
        fire = function(T, ctx)
            local p, player = OR.p(T), ctx.player
            p.w = { rank = ctx.rank, t = 0, n = 0, next = 0, dir = ctx.dir, hit = {},
                    fx = T.vfx("Ornn_W_Flamethrower_cas", { model = true, track = ctx.sp.dv.BreathDuration }) }
            T.vfx("Ornn_W_buf_head", { model = true, track = ctx.sp.dv.BreathDuration })
            local speed = T.ms() * ctx.sp.dv.MovementSpeedReduction
            T.dash(ctx, player.Position + ctx.dir * T.lu(speed * ctx.sp.dv.BreathDuration), speed, {})
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Searing Charge: OR.eTick (terrain ahead), OR.eEnd (the shockwave)
    E = {
        name = "Searing Charge", spell = "OrnnE",
        kind = "custom",
        cd = { 14, 14, 13.5, 13, 12.5, 12, 12 }, cost = { 35, 40, 45, 50, 55, 60 }, cast = 0.35, anim = "ornn_spell3", range = 650,
        snd = { cast = "sfx_Ornn_OrnnE_OnCast", mis = false, hit = false },
        vo = "vo_Ornn_OrnnE_cast3D",
        dv = { BaseDamage = { 35, 80, 125, 170, 215, 260, 305 }, KnockupDuration = 1.25, DashRange = 650, ShockwaveRadius = 360, DashWallCheating = 150, DashSpeed = 1600, DashRadius = 175, ArmorRatio = 0.4, MRRatio = 0.4 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("ArmorRatio") * T.bonusArmor() + v("MRRatio") * T.bonusMr() end,
        },
        fire = function(T, ctx)
            local p, player, sp = OR.p(T), ctx.player, ctx.sp
            ctx.hits = {}
            p.e = { dir = ctx.dir, fx = T.vfx("Ornn_E_feet_spin", { model = true, track = 1 }) }
            T.vfx("Ornn_E_headglow", { model = true, track = 0.6 })
            T.play("sfx_Ornn_OrnnE_fs", 0.7)
            T.playAction("ornn_spell3_dash", 1, ctx.dir, false)
            T.dash(ctx, player.Position + ctx.dir * T.lu(sp.dv.DashRange), sp.dv.DashSpeed, { hitPath = true, width = sp.dv.DashRadius,
                spec = { onHit = function(T, c, e)
                    if not T.validTarget(e) then return end
                    T.damage(player, e, T.calc(sp, "TotalDamage", c.rank), "physical", true)
                    T.vfx("Ornn_E_hit", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Ornn_OrnnEKnockAway_buffactivate", 0.5)
                end },
                onEnd = function(T, c, pos) OR.eEnd(T, c, pos) end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Call of the Forge God: OR.waveTick, OR.redirect
    R = {
        name = "Call of the Forge God", spell = "OrnnR",
        kind = "custom",
        cd = { 140, 140, 120, 100, 100, 100, 100 }, cost = 100, cast = 0.5, anim = "ornn_spell4",
        snd = { cast = "sfx_Ornn_OrnnR_cast", mis = false, hit = false },
        vfx = { cast = "Ornn_R_Cas" },
        dv = { RCastRange = 2500, RBaseDamage = { 75, 125, 175, 225, 275, 325, 375 }, RMissileMaxSpeed = 1200, RMissileAccelerationBase = 100, RSlowPercentBasePreMath = { 30, 40, 50, 60, 70, 80, 90 }, RSlowDuration = 2, RRatio = 0.2, BrittleDurationTOOLTIPONLY = 3, RStunDuration = 1, RStunReduction = 0.5 },
        calc = {
            RDamageCalc = function(T, v, c) return v("RBaseDamage") + v("RRatio") * T.ap() end,
            MinStun = function(T, v, c) return (v("RStunDuration")) * (v("RStunReduction")) end,
        },
        fire = function(T, ctx)
            local p, player, sp = OR.p(T), ctx.player, ctx.sp
            OR.waveEnd(T)
            local from = OR.clamp(player.Position + ctx.dir * T.lu(sp.dv.RCastRange), 30)
            local d = player.Position - from
            p.wave = { rank = ctx.rank, t = 0, delay = T.frames(0.25), pos = from, dir = d:Length() > 1 and d:Normalized() or ctx.dir * -1,
                       speed = 450, width = 250, hit = {}, left = d:Length(),
                       fx = T.vfx("Ornn_R_Wave_Mis", { pos = from, dir = d:Normalized(), height = 0, track = 8 }),
                       mark = T.vfx("Ornn_R_indicator", { pos = player.Position, track = 3 }) }
            T.vfx("Ornn_R_Cas_Body", { model = true })
            T.play("sfx_Ornn_OrnnRWave_OnMissileCast", 0.8)
            T.state().s.R.recast = { left = T.frames(10) }
        end,
        recast = function(T, rc, player, aim)
            local p = OR.p(T)
            local w = p.wave
            if not w or w.second or p.butt or w.t < T.frames(OR.R_RECAST) then return false end
            local dir = T.dirTo(player.Position, aim)
            p.butt = { dir = dir }
            local ctx = { player = player, rank = w.rank, sp = D.R, key = "R", dir = dir, hits = {} }
            T.dash(ctx, player.Position + dir * T.lu(OR.R_DASH), OR.R_DASH_SPEED, { onEnd = function(T) OR.p(T).butt = nil end })
            T.playAction("ornn_spell4_charge", 1, dir, false)
            T.play("sfx_Ornn_OrnnRCharge_OnCast", 0.9)
            T.vo("vo_Ornn_OrnnRCharge_cast3D", 1)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { brittle = {}, pillars = {}, amp = { a = 0, m = 0, h = 0 } } end,
        newRoom = function(T)
            local p = OR.p(T)
            for i = #p.pillars, 1, -1 do OR.breakPillar(T, p.pillars[i], true) end
            for h, b in pairs(p.brittle) do T.vfxStop(b.fx) end
            p.brittle, p.w, p.e, p.butt = {}, nil, nil, nil
            OR.waveEnd(T)
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid or not T.validTarget(t) then return end
            if OR.consume(T, player, t) then T.knockback(t, player.Position, OR.BRITTLE_KB) end
        end,
        tick = function(T, player)
            OR.craftTick(T)
            OR.brittleTick(T)
            OR.pillarTick(T, player)
            OR.wTick(T, player)
            OR.eTick(T, player)
            OR.waveTick(T, player)
        end,
    },
}) D = kit.def
