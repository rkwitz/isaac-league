-- Shyvana. Numbers from ../reference/league/shyvana (scripts/champ_info.py shyvana), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...

local D

local SY = {}
SY.FURY = 100                         -- Dragon Fury's bar; Dragon's Descent needs it full
SY.R_SPEED = 1200                     -- the flight's speed (not in the bins: a guess)
SY.E_RANGE_DRAGON, SY.E_SPEED_DRAGON = 1000, 1600   -- the dragon's fireball (the wiki)
SY.E_REPEAT = 0.4                     -- Calc_Multihit_Efficacy: later dragon explosions on the same enemy
SY.W_MAX_NEAR = 5                     -- Inferno Aegis counts at most five nearby enemies (League's five champions)
SY.DRAGON_LENS = { idle2 = 2.03, run1 = 0.97, attack1 = 1.43, attack2 = 1.43, crit = 1.43, spell1_wing = 1.37,
    spell1_tail = 1.17, spell1_bite = 1.37, spell3 = 0.33, spell4 = 0.67, spell4_intro = 1.23, death = 2.93 }
SY.DRAGON_RUN = 350                   -- run1's own speed (feet)

function SY.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end
function SY.dragon(T) return SY.p(T).dragon ~= nil end

-- Dragon Fury (Dragon's Descent's passive): FuryGain a second in human form, Fury_Generation for each enemy an attack
-- or ability strikes (FuryDragonFormMult times as a dragon; Fury_AoE_Efficacy of it for monsters caught in an area).
-- As a dragon it drains FuryDrainPerSecond and she turns back at 0.
function SY.fury(T, n)
    local p = SY.p(T)
    if T.rank("R") == 0 then return end
    local was = p.fury
    p.fury = math.max(0, math.min(SY.FURY, p.fury + n))
    if was < SY.FURY and p.fury >= SY.FURY and not p.dragon then T.play("sfx_Shyvana_ShyvanaDragonR_ready_self", 0.6) end
end
function SY.strike(T, e, area)
    if e.isGrid then return end
    local dv = D.R.dv
    local n = dv.Fury_Generation * (SY.dragon(T) and dv.FuryDragonFormMult or 1)
    if area and not T.isChampion(e) then n = n * dv.Fury_AoE_Efficacy end
    SY.fury(T, n)
end
function SY.furyTick(T, player)
    local p = SY.p(T)
    if T.rank("R") > 0 and not p.learned then p.learned = true; SY.fury(T, SY.FURY) end   -- learning it fills the bar
    if p.dragon then
        p.fury = math.max(0, p.fury - D.R.dv.FuryDrainPerSecond / T.FPS)
        if p.fury <= 0 and not p.flying then SY.untransform(T) end
    else
        SY.fury(T, T.val(D.R.dv.FuryGain, T.rank("R")) / T.FPS)
    end
end

-- Scalemail: each takedown a stack (Stacks_Per_Champion for bosses), each BonusArmor armor and BonusMagicResist MR
function SY.scales(T, n)
    local p = SY.p(T)
    p.stacks = p.stacks + n
    T.buff("scalemail", { armor = p.stacks * D.passive.dv.BonusArmor, mr = p.stacks * D.passive.dv.BonusMagicResist, seconds = 1e7 })
end

-- The dragon: a body pet in her place (her own model hidden) that plays the dragon's clips
function SY.body(T, on)
    local p, player = SY.p(T), T.player()
    if not on then
        if p.body then p.body.gone = true; local l = T.pets(); for i = #l, 1, -1 do if l[i] == p.body then table.remove(l, i) end end end
        p.body = nil
        return
    end
    p.body = T.pet({ model = "shyvana_dragon", pos = player.Position, seconds = 1e7, ms = 0, range = 0,
        anims = { idle = "idle2", run = "run1", attacks = { "attack1" }, death = "idle2", dormant = "idle2" },
        lens = SY.DRAGON_LENS })
    p.body.dormant = true
end
function SY.bodyPlay(T, anim)
    local c = SY.p(T).body
    if c then c.anim, c.time, c.flags = anim, 0, 2 end
end
function SY.bodyTick(T, player)
    local p = SY.p(T)
    local c = p.body
    if not c then return end
    c.pos, c.dormant, c.left = player.Position, true, 1e7
    c.o.scale = 1 + T.val(D.R.dv.SizeScaling, p.dragon.rank)
    local v = player.Velocity
    local moving = v:Length() > 0.6
    c.o.anims.dormant = moving and "run1" or "idle2"
    local face = T.S.attackTarget and alive(T.S.attackTarget) and (T.S.attackTarget.Position - player.Position) or (moving and v or nil)
    if face and face:Length() > 0.1 then c.yaw = math.atan(face.X, face.Y) end
    if moving and c.flags ~= 2 then c.time = c.time + (v:Length() * T.FPS / T.LU / SY.DRAGON_RUN - 1) / T.FPS end
end

-- Emberstrike. Passive: attacks deal Calc_Max_Health_Damage of max health (monsters 10 to 200) and cut its cooldown
-- Cooldown_Reduction. Active: the next attack within EnhanceDuration (Bonus_Attack_Range farther) also strikes
-- around: the claw (a Q1Length cone), then on the recast the tail (Q2Radius around the target), each Calc_Damage
-- (+Damage_Monster_Bonus to monsters). The dragon gets a third: a bite for 1.5 times it as true damage. A recast is
-- ready after an attack or LockoutDuration, within RecastDuration.
SY.Q_ANIM = { "spell1_attack1", "spell1_attack2_start" }
SY.Q_DRAGON = { "spell1_wing", "spell1_tail", "spell1_bite" }
function SY.ember(T, ctx, step)
    local p = SY.p(T)
    p.ember = { step = step, left = T.frames(D.Q.dv.EnhanceDuration), rank = ctx and ctx.rank or p.emberRank }
    p.emberRank = p.ember.rank
    T.resetAttack()
    if SY.dragon(T) then
        T.play(step == 1 and "sfx_Shyvana_ShyvanaDragonQ_buffactivate" or step == 2 and "sfx_Shyvana_ShyvanaDragonQ2_buffactivate" or "sfx_Shyvana_ShyvanaDragonQ3_buffactivate", 0.6)
    else
        T.play(step == 1 and "sfx_Shyvana_ShyvanaQ_buffactivate" or "sfx_Shyvana_ShyvanaQ2_buffactivate", 0.6)
        p.emberFx = T.vfx("Shyvana_Q_Ready_OnWing", { model = true, track = D.Q.dv.EnhanceDuration })
    end
    local last = SY.dragon(T) and 3 or 2
    if step < last then   -- the next cast: ready after an attack or LockoutDuration, within RecastDuration
        p.qNext = { step = step + 1, ready = T.frame() + T.frames(D.Q.dv.LockoutDuration) }
        T.state().s.Q.recast = { left = T.frames(D.Q.dv.RecastDuration), text = "Q", onExpire = function(T) SY.p(T).qNext = nil end }
    else
        p.qNext = nil
        T.state().s.Q.recast = nil
    end
end
function SY.recastQ(T, rc, player, aim)
    local p = SY.p(T)
    if not p.qNext or T.frame() < p.qNext.ready then return false end
    local step = p.qNext.step
    p.qNext = nil
    SY.ember(T, nil, step)
    return true
end
function SY.qDamage(T, player, e, rank, bite)
    local dmg = T.calc(D.Q, "Calc_Damage", rank)
    if bite then
        T.damage(player, e, 1.5 * dmg, "true", true)
    else
        T.damage(player, e, dmg + (T.isChampion(e) and 0 or D.Q.dv.Damage_Monster_Bonus), "physical", true)
    end
end
function SY.emberHit(T, player, t)
    local p = SY.p(T)
    local em = p.ember
    if not em or t.isGrid then return end
    p.ember = nil
    T.vfxStop(p.emberFx)
    local dv = D.Q.dv
    local dragon = SY.dragon(T)
    local step = em.step
    local dir = (t.Position - player.Position)
    dir = dir:Length() > 1 and dir:Normalized() or Vector(0, 1)
    if step == 3 then
        SY.qDamage(T, player, t, em.rank, true)
        SY.strike(T, t, false)
        T.vfx("Shyvana_Q_3_tar", { follow = t, height = T.midHeight(t) })
    else
        if step == 1 then T.vfx("Shyvana_Q_AoE_Cone", { pos = player.Position, dir = dir })
        else T.vfx("Shyvana_Q_AoE_Circle", { pos = t.Position }) end
        local list = step == 1 and T.inCone(player.Position, dir, dv.Q1Length, 90) or T.enemiesNear(t.Position, T.lu(dv.Q2Radius))
        for _, e in ipairs(list) do
            if not e.isGrid and T.validTarget(e) then
                SY.qDamage(T, player, e, em.rank, false)
                SY.strike(T, e, e ~= t)
            end
        end
    end
    if not dragon and step == 2 then T.playAction("spell1_attack2_hit", 1, dir, true) end
    if p.qNext then p.qNext.ready = T.frame() end
end
function SY.onHit(T, player, t)   -- Emberstrike's passive on every attack
    if t.isGrid or T.rank("Q") == 0 then return end
    local cap = not T.isChampion(t) and T.calc(D.Q, "Calc_Max_Health_Monster_Maximum", 1) or nil
    local _, mx = T.leagueHp(t)
    local amt = T.calc(D.Q, "Calc_Max_Health_Damage", T.rank("Q")) * mx
    if not T.isChampion(t) then amt = math.max(T.calc(D.Q, "Calc_Max_Health_Monster_Minimum", 1), math.min(cap, amt)) end
    T.damage(player, t, amt, "magic", true)
    local st = T.state().s.Q
    st.cd = math.max(0, st.cd - T.frames(D.Q.dv.Cooldown_Reduction))
end
function SY.emberTick(T)
    local p = SY.p(T)
    local em = p.ember
    if em then
        em.left = em.left - 1
        if em.left <= 0 then p.ember = nil; T.vfxStop(p.emberFx) end
    end
end

-- Inferno Aegis: Calc_Shield for Duration (30% more for each enemy within Shield_Radius, up to five) and BaseMoveSpeed
-- (MoveSpeedAmpTowardsEnemies times toward enemies). Recast after 1 s, the shield breaking or running out detonates
-- Radius around her for Damage; the dragon's heals when it hits.
function SY.aegis(T, ctx)
    local p, player = SY.p(T), ctx.player
    local dv = D.W.dv
    local r = ctx.rank
    local near = 0
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(dv.Shield_Radius))) do
        if not e.isGrid and T.validTarget(e) then near = near + 1 end
    end
    local amt = T.calc(D.W, "Calc_Shield", r) * (1 + 0.3 * math.min(near, SY.W_MAX_NEAR))
    p.aegis = { rank = r, t = 0, sh = T.shield(amt, dv.Duration), left = T.frames(dv.Duration),
        fx = T.vfx("Shyvana_W_DR", { model = not SY.dragon(T), follow = SY.dragon(T) and player or nil, track = dv.Duration }) }
    T.buff("aegis", { ms = dv.BaseMoveSpeed, seconds = dv.Duration })
    T.play(SY.dragon(T) and "sfx_Shyvana_ShyvanaDragonW_buffcast" or "sfx_Shyvana_ShyvanaW_buffcast", 0.7)
    T.play(SY.dragon(T) and "sfx_Shyvana_ShyvanaDragonW_buffactivate" or "sfx_Shyvana_ShyvanaW_buffactivate", 0.6)
    T.state().s.W.recast = { left = T.frames(dv.Duration), text = "W" }
end
function SY.recastW(T)
    local a = SY.p(T).aegis
    if not a or a.t < T.frames(1) then return false end
    SY.detonate(T)
    return true
end
function SY.detonate(T)
    local p, player = SY.p(T), T.player()
    local a = p.aegis
    if not a then return end
    p.aegis = nil
    T.vfxStop(a.fx)
    T.state().s.W.recast = nil
    a.sh.amount = 0
    local dragon = SY.dragon(T)
    T.vfx("Shyvana_W_AoE", { pos = player.Position })
    T.play(dragon and "sfx_Shyvana_ShyvanaDragonW_buffdeactivate" or "sfx_Shyvana_ShyvanaW_buffdeactivate", 0.7)
    local hit = false
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.W.dv.Radius))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(D.W, "Damage", a.rank), "magic", true)
            T.vfx("Shyvana_W_tar", { follow = e, height = T.midHeight(e) })
            SY.strike(T, e, true)
            hit = true
        end
    end
    if hit then T.play("sfx_Shyvana_ShyvanaW_buffdeactivate_champ_hit", 0.6) end
    if hit and dragon then   -- 60-104.71 by level plus 4-8.47% of missing health (the wiki)
        local miss = T.maxHp(player) - T.H.hp
        T.heal(player, T.byLevel(60, 104.71) + T.byLevel(0.04, 0.0847) * miss)
        T.play("sfx_Shyvana_ShyvanaDragonW_heal", 0.6)
    end
end
function SY.aegisTick(T, player)
    local a = SY.p(T).aegis
    if not a then return end
    a.t = a.t + 1
    a.left = a.left - 1
    if a.t == T.frames(1) then T.play("sfx_Shyvana_ShyvanaW_recast_ready_oc", 0.4) end
    -- toward an enemy: the speed rises MoveSpeedAmpTowardsEnemies times
    local v = player.Velocity
    local toward = false
    if v:Length() > 0.6 then
        for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.W.dv.Shield_Radius * 2))) do
            if not e.isGrid and (e.Position - player.Position):Normalized():Dot(v:Normalized()) > 0.7 then toward = true; break end
        end
    end
    local ms = D.W.dv.BaseMoveSpeed * (toward and D.W.dv.MoveSpeedAmpTowardsEnemies or 1)
    local b = T.state().buffs.aegis
    if b and b.ms ~= ms then b.ms = ms; T.recache() end
    if a.sh.amount <= 0.01 or a.left <= 0 then SY.detonate(T) end
end

-- Molten Burst: a fireball to the spot that bursts on the first enemy or at the end (GroundRadius) for Damage plus
-- MaxHealthDamage of max health (200 at most to monsters) and a SlowAmount slow. The dragon's flies farther, wider and
-- through enemies, scorching each (DamageDragonMod) and bursting (DragonGroundRadius) on bosses and at the end (later
-- hits on one enemy 40%), and leaves a burning trail (GroundLingerDuration, DamagePerSecond).
function SY.eDamage(T, player, e, rank, dragon, hitCount)
    local dv = D.E.dv
    local h = GetPtrHash(e)
    local k = (dragon and dv.DamageDragonMod or 1) * ((hitCount[h] or 0) > 0 and SY.E_REPEAT or 1)
    hitCount[h] = (hitCount[h] or 0) + 1
    local _, mx = T.leagueHp(e)
    local pct = dv.MaxHealthDamage * mx
    if not T.isChampion(e) then pct = math.min(pct, T.calc(D.E, "Calc_Max_Health_Monster_Maximum", 1)) end
    T.damage(player, e, (T.calc(D.E, "Damage", rank) + pct) * k, "magic", true)
    T.slow(e, dv.SlowAmount, dv.SlowDuration)
    T.vfx(dragon and "Shyvana_E_dragon_sfx_tar" or "Shyvana_E_sfx_tar", { follow = e, height = T.midHeight(e) })
    SY.strike(T, e, true)
end
function SY.burst(T, player, at, rank, dragon, hitCount)
    local dv = D.E.dv
    T.vfx("Shyvana_E_AoE", { pos = at })
    T.play(dragon and "sfx_Shyvana_ShyvanaEDragon_hitlocation" or "sfx_Shyvana_ShyvanaE_hitlocation", 0.7)
    local any = false
    for _, e in ipairs(T.enemiesNear(at, T.lu(dragon and dv.DragonGroundRadius or dv.GroundRadius))) do
        if not e.isGrid and T.validTarget(e) then SY.eDamage(T, player, e, rank, dragon, hitCount); any = true end
    end
    if any then T.play(dragon and "sfx_Shyvana_ShyvanaEDragon_hitlocation_champ_sweetener" or "sfx_Shyvana_ShyvanaE_hitlocation_champ_sweetener", 0.5) end
end
function SY.molten(T, ctx)
    local p, player = SY.p(T), ctx.player
    local dragon = SY.dragon(T)
    local dv = D.E.dv
    local r = ctx.rank
    local range = dragon and SY.E_RANGE_DRAGON or D.E.range
    local hits = {}
    local from = player.Position
    T.vo("vo_Shyvana_ShyvanaE_cast3D", 0.3)
    T.play(dragon and "sfx_Shyvana_ShyvanaEDragon_OnMissileLaunch" or "sfx_Shyvana_ShyvanaE_OnMissileLaunch", 0.7)
    if dragon then SY.bodyPlay(T, "spell3") end
    local m = T.launch(ctx, { from = from, dir = ctx.dir, range = range, speed = dragon and SY.E_SPEED_DRAGON or D.E.speed,
        width = dragon and dv.DragonTrailRadius or dv.TrailRadius, pierce = dragon, height = 60, vfx = "Shyvana_E_mis",
        spec = { snd = { hit = false }, onHit = function(T, c, e)   -- the dragon's, through enemies
            if e.isGrid or not T.validTarget(e) then return end
            if T.isChampion(e) then SY.burst(T, player, e.Position, r, true, hits)   -- bosses set off a pulse
            elseif not hits[GetPtrHash(e)] then SY.eDamage(T, player, e, r, true, hits) end
        end },
        onArrive = function(T, c, e) SY.burst(T, player, e.Position, r, false, hits) end })   -- hers: the first enemy
    if m then m.onEnd = function(T, c, at) SY.burst(T, player, at, r, dragon, hits) end end
    if dragon then   -- the burning trail
        local to = T.room():GetClampedPosition(from + ctx.dir * T.lu(range), 0)
        p.trails[#p.trails + 1] = { from = from, to = to, rank = r, left = T.frames(dv.GroundLingerDuration), tick = 0,
            fx = T.vfx("Shyvana_Base_RE_GroundTrail", { pos = (from + to) * 0.5, dir = ctx.dir, track = dv.GroundLingerDuration }) }
    end
end
function SY.trailTick(T, player)
    local p = SY.p(T)
    for i = #p.trails, 1, -1 do
        local tr = p.trails[i]
        tr.left = tr.left - 1
        tr.tick = tr.tick + 1
        if tr.tick >= T.frames(0.25) then   -- every 0.25 s; 15 to 25 a second by level (the wiki) plus 5% AP
            tr.tick = 0
            local d = tr.to - tr.from
            local len = d:Length()
            if len > 1 then
                for _, e in ipairs(T.inLine(tr.from, d * (1 / len), len, T.lu(D.E.dv.DragonTrailRadius))) do
                    if not e.isGrid and T.validTarget(e) then
                        T.damage(player, e, (T.byLevel(15, 25) + 0.05 * T.ap()) * 0.25, "magic", true)
                        T.vfx("Shyvana_E_DoT_Tar", { follow = e, height = T.midHeight(e) })
                    end
                end
                T.play("sfx_Shyvana_ShyvanaEDragon_hitlocation_dot", 0.2)
            end
        end
        if tr.left <= 0 then T.vfxStop(tr.fx); table.remove(p.trails, i) end
    end
end

-- Dragon's Descent: with full Fury she becomes the dragon and flies to the spot (MinCastRange to 1050), breathing
-- fire below: Damage and a FearDuration flee (and a 99% slow) to enemies under her path (Width). As a dragon:
-- BonusHealth, BonusAttackRange and SizeScaling bigger; it lasts while Fury does.
function SY.descent(T, ctx)
    local p, player = SY.p(T), ctx.player
    local dv = D.R.dv
    local r = ctx.rank
    local to = ctx.point
    if to:Distance(player.Position) < T.lu(dv.MinCastRange) then to = player.Position + ctx.dir * T.lu(dv.MinCastRange) end
    to = T.room():FindFreeTilePosition(T.room():GetClampedPosition(to, 20), 0)
    p.dragon = { rank = r }
    p.flying = true
    SY.body(T, true)
    SY.bodyPlay(T, "spell4_intro")
    T.buff("dragon", { hp = T.calc(D.R, "Calc_Bonus_Health", r), seconds = 1e7 })
    T.vfx("Shyvana_R_Cast_Transform", { pos = player.Position })
    T.vo("vo_Shyvana_ShyvanaR_cast3D", 0.8)
    T.play("sfx_Shyvana_ShyvanaDragonR_oncast", 0.8)
    T.play("sfx_Shyvana_ShyvanaDragonR_omc", 0.6)
    p.furyLoop = T.play("sfx_Shyvana_ShyvanaDragonRTransform_buffactivate_loop", 0.3)
    ctx.hits = {}
    local spec = { snd = { hit = false }, onHit = function(T, c, e)
        if not T.validTarget(e) then return end
        T.damage(player, e, T.calc(D.R, "Damage", r), "magic", true)
        T.fear(e, dv.FearDuration)
        T.slow(e, 0.99, dv.FearDuration)
        T.play("sfx_Shyvana_ShyvanaDragonR_hit", 0.6)
    end }
    T.dash(ctx, to, SY.R_SPEED, { hitPath = true, width = dv.Width, spec = spec, onEnd = function(T)
        p.flying = false
        SY.bodyPlay(T, "spell4")
        T.vfx("Shyvana_R_AoE_Landing", { pos = player.Position, dir = ctx.dir })
        T.play("sfx_Shyvana_ShyvanaDragonR_obd", 0.6)
    end })
end
function SY.untransform(T)
    local p = SY.p(T)
    if not p.dragon then return end
    p.dragon = nil
    SY.body(T, false)
    T.endBuff("dragon")
    T.vfx("Shyvana_R_Untransform", { model = true })
    T.play("sfx_Shyvana_ShyvanaDragonR_untransform", 0.7)
    T.state().s.Q.recast, p.qNext = nil, nil
end

local kit = T.define("shyvana", {
    base = { hp = 625, hpLvl = 95, regen = 7, regenLvl = 0.65, ad = 62, adLvl = 4, armor = 35, armorLvl = 4, mr = 32, mrLvl = 2.05, ms = 350, range = 150, as = 0.638, asLvl = 0.02, windupOffset = 0 },
    anims = {
        idle = "idle1", run = "run", death = "death", runSpeed = 350,   -- feet not found: her base speed
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            attack1_hit = 0.73, attack1_start = 0.33, attack1_to_idle = 2, attack1_to_run = 1.6,
            attack2_hit = 0.73, attack2_start = 0.33, attack2_to_idle = 2, attack2_to_run = 1.13,
            channel = 0.67, channel_wndup = 1, crit = 3, dance = 1.33,
            dance_loop = 7.2, death = 3.9, idle1 = 4.7, idle2 = 8.63,
            idle_combat = 4.03, idlebase_torun = 1.1, idlecombat_in = 2.07, idlecombat_to_idlebase = 1.73,
            idlecombat_torunslow = 1.1, idlein = 3.7, joke1 = 3.43, knockup = 1,
            laugh = 4.57, recall = 8.7, recall_winddown = 1.4, respawn = 1.4,
            run = 5.37, run_homeguard = 1.63, spell1_attack1 = 0.43, spell1_attack1_hit = 0.6,
            spell1_attack1_to_idle = 2, spell1_attack1_to_run = 1.63, spell1_attack2_hit = 0.6, spell1_attack2_start = 0.47,
            spell1_attack2_to_run = 2.1, spell2 = 1.63, spell2_attack2_to_idle = 3.77, spell2_in = 0.53,
            spell3 = 0.5, spell3_to_idle = 2.5, spell3_to_run = 1.13, spell4_cast = 0.7,
            stunned = 1, taunt = 3.63,
        },
        impact = { attack1_start = 9, attack2_start = 9, spell1_attack1 = 9, spell1_attack2_start = 13, crit = 9 },   -- castFrame; the windups end at the strike
    },
    attack = {
        anims = { "attack1_start", "attack2_start" }, crit = "crit",
        snd = { "sfx_Shyvana_ShyvanaBasicAttack", "sfx_Shyvana_ShyvanaBasicAttack2" },
        hit = "Shyvana_BA_tar", critHit = "Shyvana_BA_tar_crit_01",
    },
    greet = "vo_Shyvana_FirstEncounter3DGeneral",
    killVo = "vo_Shyvana_Kill3DGeneral",
    -- Scalemail: SY.scales from hooks.onKill
    passive = {
        name = "Scalemail",
        dv = { BonusArmor = 0.3, BonusMagicResist = 0.3, PassiveScale = 0.3, Stacks_Per_Epic_Monster = 3, Stacks_Per_Champion = 3, Stacks_Per_Buff_Monster = 1, Stacks_Per_Large_Monster = 1 },
        calc = {
            Calc_Bonus_Armor = function(T, v, c) return SY.p(T).stacks * v("BonusArmor") end,
            Calc_Bonus_MR = function(T, v, c) return SY.p(T).stacks * v("BonusMagicResist") end,
        },
        text = function(T) return tostring(SY.p(T).stacks or 0) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Emberstrike: the passive SY.onHit, the empowered attack SY.ember / SY.emberHit, the recasts SY.recastQ
    Q = {
        name = "Emberstrike", spell = "ShyvanaQ",
        kind = "self",
        cd = { 10, 10, 9, 8, 7, 6, 6 },
        snd = { cast = false, hit = false },
        dv = { EnhanceDuration = 6, RecastDuration = 4, LockoutDuration = 1.5, Q1Length = 450, Q2Radius = 275, Cooldown_Reduction = 0.5, Max_Health_Damage = 0.01, Max_Health_AD_Ratio = 0.00011, Base_Damage = { 5, 10, 15, 20, 25, 30, 35 }, Damage_AD_Ratio = 1.1, Bonus_Attack_Range = 50, Damage_Monster_Bonus = 10 },
        calc = {
            Calc_Max_Health_Damage = function(T, v, c) return v("Max_Health_Damage") + v("Max_Health_AD_Ratio") * T.bonusAd() end,
            Calc_Damage = function(T, v, c) return v("BASE_DAMAGE") + v("Damage_AD_Ratio") * T.totalAd() + 0.3 * T.ap() end,
            Calc_Dragon_Form_Damage = function(T, v, c) return (c("Calc_Damage")) * (1.5) end,
            Calc_Max_Health_Monster_Minimum = function(T, v, c) return 10 end,
            Calc_Max_Health_Monster_Maximum = function(T, v, c) return 200 end,
            Calc_Monster_Bonus = function(T, v, c) return v("Damage_Monster_Bonus") end,
        },
        pct = { Calc_Max_Health_Damage = true },
        dmg = { calc = "Calc_Damage", type = "physical" },
        fire = function(T, ctx) SY.ember(T, ctx, 1) end,
        recast = function(T, rc, player, aim) return SY.recastQ(T, rc, player, aim) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Inferno Aegis: SY.aegis, SY.aegisTick, the detonation SY.detonate (and SY.recastW)
    W = {
        name = "Inferno Aegis", spell = "ShyvanaW",
        kind = "self",
        cd = { 13, 13, 12.25, 11.5, 10.75, 10, 10 }, range = 350,
        snd = { cast = false, hit = false },
        dv = { Duration = 2.5, Radius = 350, Shield = { 40, 60, 80, 100, 120, 140, 160 }, Shield_Radius = 600, BaseMoveSpeed = 0.25, BaseDamage = { 60, 80, 100, 120, 140, 160, 180 }, MissingHealthHealMultiplier = 2, MoveSpeedAmpTowardsEnemies = 1.75, ShieldMaxHealth = 0.12 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 0.65 * T.ap() end,
            MoveSpeed = function(T, v, c) return v("BaseMoveSpeed") end,
            Calc_Shield = function(T, v, c) return v("Shield") + v("ShieldMaxHealth") * T.bonusHp() end,
            Calc_Shield_Per_Nearby_Champion = function(T, v, c) return (c("Calc_Shield")) * (0.3) end,
            Calc_Heal_Min = function(T, v, c) return T.byLevel(75, 200) + 0.1 * T.bonusAd() + 0.05 * T.ap() end,
            Calc_Heal_Max = function(T, v, c) return (c("Calc_Heal_Min")) * (v("MissingHealthHealMultiplier")) end,
            MoveSpeedTowardsEnemies = function(T, v, c) return (c("MoveSpeed")) * (v("MoveSpeedAmpTowardsEnemies")) end,
            Calc_Missing_Health_Heal = function(T, v, c) return T.byLevel(0.04, 0.08) end,
            Calc_Base_Heal = function(T, v, c) return T.byLevel(60, 100) end,
        },
        pct = { MoveSpeed = true, MoveSpeedTowardsEnemies = true, Calc_Missing_Health_Heal = true },
        dmg = { calc = "Damage", type = "magic" },
        fire = function(T, ctx) SY.aegis(T, ctx) end,
        recast = function(T, rc, player, aim) return SY.recastW(T) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Molten Burst: SY.molten (the bursts SY.burst, the dragon's trail SY.trailTick)
    E = {
        name = "Molten Burst", spell = "ShyvanaE",
        kind = "custom",
        cd = { 12, 12, 11, 10, 9, 8, 8 }, cast = 0.25, anim = "spell3", range = 800, speed = 1500, width = 75,   -- ShyvanaE mMissileWidth (centre to edge)
        snd = { cast = false, hit = false },
        dv = { BaseDamage = { 35, 50, 65, 80, 95, 110, 125 }, BaseDamagePerSecond = { 0, 10, 20, 30, 40, 50, 60 }, GroundLingerDuration = 2, GroundRadius = 150, TrailRadius = 75, SlowDuration = 2, SlowAmount = 0.3, DragonGroundRadius = 300, DragonTrailRadius = 100, DragonCastRangeScale = 0.4, RepeatExplosionDelay = 0.25, DamageAPRatio = { 0.55, 0.6, 0.65, 0.7, 0.75, 0.8, 0.85 }, MaxHealthDamage = 0.05, DamageDragonMod = 1.25 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + v("DamageAPRatio") * T.ap() end,
            DamagePerSecond = function(T, v, c) return T.byLevel(15, 25) + 0.05 * T.ap() end,
            Calc_Multihit_Efficacy = function(T, v, c) return 0.4 end,
            Calc_Dragon_Damage = function(T, v, c) return (c("Damage")) * (1.25) end,
            Calc_Slow = function(T, v, c) return v("SlowAmount") end,
            Calc_Slow_Dragon = function(T, v, c) return (c("Calc_Slow")) * (1) end,
            Calc_Max_Health_Damage = function(T, v, c) return v("MaxHealthDamage") end,
            Calc_Max_Health_Dragon_Damage = function(T, v, c) return (c("Calc_Max_Health_Damage")) * (v("DamageDragonMod")) end,
            Calc_Max_Health_Monster_Minimum = function(T, v, c) return 0 end,
            Calc_Max_Health_Monster_Maximum = function(T, v, c) return 200 end,
        },
        pct = { Calc_Multihit_Efficacy = true, Calc_Slow = true, Calc_Slow_Dragon = true, Calc_Max_Health_Damage = true, Calc_Max_Health_Dragon_Damage = true },
        dmg = { calc = "Damage", type = "magic" },
        fire = function(T, ctx) SY.molten(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Dragon's Descent: Dragon Fury (SY.fury, SY.strike, SY.furyTick), the flight SY.descent, SY.untransform
    R = {
        name = "Dragon's Descent", spell = "ShyvanaR",
        kind = "custom",
        cd = 0, cast = 0.25, anim = "spell4_cast", range = 1050, minRange = 400,
        snd = { cast = false, hit = false },
        dv = { MinCastRange = 400, JumpDelay = 0.15, JumpDampening = 70, JumpGravity = 25, JumpForwardMultiplier = 100, Width = 225, FuryGain = { 0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75 }, FuryDrainPerSecond = 6.6667, Fury_Generation = 1.25, FuryDragonFormMult = 3, Fury_AoE_Efficacy = 0.25, FearDuration = 0.75, BaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, BonusHealth = { 50, 150, 250, 350, 450, 550, 650 }, SizeScaling = { -0.025, 0.05, 0.125, 0.2, 0.275, 0.35, 0.425 }, BonusAttackRange = { 0, 25, 50, 75, 100, 125, 150 }, FuryGainPerUltHaste = 0.01 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 1 * T.ap() end,
            Calc_Bonus_Health = function(T, v, c) return v("BonusHealth") end,
            TT_Fury_Mult = function(T, v, c) return v("FuryDragonFormMult") + -1 end,
            TT_Fury_AoE_Penalty = function(T, v, c) return 1 + (-1) * (v("Fury_AoE_Efficacy")) end,
        },
        pct = { TT_Fury_Mult = true, TT_Fury_AoE_Penalty = true },
        dmg = { calc = "Damage", type = "magic" },
        canCast = function(T, ctx) local p = SY.p(T); return not p.dragon and (p.fury or 0) >= SY.FURY end,
        fire = function(T, ctx) SY.descent(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "stacks" },   -- saved with the run (main.lua S.packKit)
        kept = function(T) SY.scales(T, 0) end,
        reset = function(T, K) K.p = { fury = 0, stacks = 0, trails = {} } end,
        resource = function(T) return SY.p(T).fury or 0, SY.FURY end,
        modelScale = function(T) if SY.dragon(T) then return 0.02 end end,   -- the dragon pet is her body
        range = function(T, player, r)
            local p = SY.p(T)
            if p.ember then r = r + D.Q.dv.Bonus_Attack_Range end
            if p.dragon then r = r + T.val(D.R.dv.BonusAttackRange, p.dragon.rank) end
            return r
        end,
        attackAnim = function(T, n, player, t)
            local p = SY.p(T)
            local em = p.ember
            local i = n % 2 + 1
            p.swing = i
            if SY.dragon(T) then
                SY.bodyPlay(T, em and SY.Q_DRAGON[em.step] or (i == 1 and "attack1" or "attack2"))
                if em then return "attack1_start", em.step == 1 and "sfx_Shyvana_ShyvanaQAttackDragon" or "sfx_Shyvana_ShyvanaQAttackDragon" .. em.step end
                return "attack1_start", i == 1 and "sfx_Shyvana_ShyvanaDragonBasicAttack" or "sfx_Shyvana_ShyvanaDragonBasicAttack2"
            end
            if em then
                T.vo(em.step == 1 and "vo_Shyvana_ShyvanaQAttack_cast3D" or "vo_Shyvana_ShyvanaQAttack2_cast3D", 0.3)
                return SY.Q_ANIM[em.step], em.step == 1 and "sfx_Shyvana_ShyvanaQAttack" or "sfx_Shyvana_ShyvanaQAttack2"
            end
            return i == 1 and "attack1_start" or "attack2_start", i == 1 and "sfx_Shyvana_ShyvanaBasicAttack" or "sfx_Shyvana_ShyvanaBasicAttack2"
        end,
        onAutoHit = function(T, player, t)
            local p = SY.p(T)
            if not p.dragon and not p.ember then   -- the swing's follow-through
                local d = t.Position - player.Position
                T.playAction(p.swing == 2 and "attack2_hit" or "attack1_hit", 1, d:Length() > 1 and d:Normalized() or Vector(0, 1), true)
            end
            SY.onHit(T, player, t)
            if not t.isGrid and not p.ember then SY.strike(T, t, false) end
            SY.emberHit(T, player, t)
        end,
        onKill = function(T, player, npc) if not npc.isGrid then SY.scales(T, T.isChampion(npc) and D.passive.dv.Stacks_Per_Champion or 1) end end,
        tick = function(T, player)
            SY.furyTick(T, player)
            SY.bodyTick(T, player)
            SY.emberTick(T)
            SY.aegisTick(T, player)
            SY.trailTick(T, player)
        end,
        newRoom = function(T, player)   -- the dragon (a pet) comes along on its own
            local p = SY.p(T)
            for _, tr in ipairs(p.trails) do T.vfxStop(tr.fx) end
            p.trails = {}
        end,
    },
}) D = kit.def
