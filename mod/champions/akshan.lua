-- Akshan. Numbers from ../reference/league/akshan (scripts/champ_info.py akshan), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local AK = {}
AK.P_STACK_TIME = 5                        -- wiki: Dirty Fighting stacks last 5 s (DebuffDuration 4.5 in the bin)
AK.P_DELAY, AK.P_DELAY_AS = 0.35, 0.075    -- wiki: Second Shot Delay 0.35 (-0.075 per 100% bonus attack speed)
AK.P_SPEED = 5000                          -- AkshanPassiveAttack missile
AK.Q_OUT, AK.Q_BACK, AK.Q_W = 1500, 2400, 60   -- AkshanQMissile / AkshanQMissileReturn
AK.W_NEAR = 175                            -- PassiveWallRange
AK.W_RECAST = 1                            -- wiki: Going Rogue can be ended after 1 s
AK.W_FACING = 5000                         -- wiki: Scoundrel bonuses within 5000
AK.E_HOOK, AK.E_SWING, AK.E_DIVE = 2500, 1200, 3000   -- AkshanEMissile; the wiki's swing and dive speeds
AK.E_RANGE, AK.E_SHOT_RANGE, AK.E_DIVE_RANGE = 800, 500, 350   -- AkshanE / the wiki's effect radius / AkshanE3
AK.E_MIN_R, AK.E_SHOT_SPEED = 150, 3000    -- shortest rope (a guess, so he can't spin in place) / AkshanEAttack
AK.R_RANGE, AK.R_SPEED, AK.R_W = 2500, 3200, 60   -- AkshanR / AkshanRMissile

function AK.p(T) return T.state().p end
function AK.blocked(pos)
    local room = Game():GetRoom()
    if not room:IsPositionInRoom(pos, 0) then return true end
    local c = room:GetGridCollisionAtPos(pos)
    return c ~= GridCollisionClass.COLLISION_NONE and c ~= GridCollisionClass.COLLISION_PIT
end
function AK.near(player, r)
    for i = 0, 7 do if AK.blocked(player.Position + Vector(player.Size + r, 0):Rotated(i * 45)) then return true end end
    return false
end

-- Dirty Fighting: every hit stacks; the third deals PassiveProcDamage (and a Shield against champions, once per
-- PassiveCooldown). The procs land after the hit that set them off (AK.procTick)
function AK.stack(T, e)
    local p = AK.p(T)
    if p.procing or e.isGrid or not T.validTarget(e) then return end
    local h = GetPtrHash(e)
    local m = p.marks[h]
    if not m then m = { n = 0 }; p.marks[h] = m end
    m.n, m.left = m.n + 1, T.frames(AK.P_STACK_TIME)
    T.vfxStop(m.fx)
    if m.n >= D.passive.dv.MaxStacks then
        p.marks[h] = nil
        p.procs[#p.procs + 1] = e
    else
        m.fx = T.vfx(m.n == 1 and "Akshan_P_Stack1" or "Akshan_P_Stack2", { follow = e, height = T.midHeight(e) * 2, track = AK.P_STACK_TIME })
    end
end
function AK.procTick(T, player)
    local p, pv = AK.p(T), D.passive
    for h, m in pairs(p.marks) do
        m.left = m.left - 1
        if m.left <= 0 then T.vfxStop(m.fx); p.marks[h] = nil end
    end
    if p.shieldCd > 0 then p.shieldCd = p.shieldCd - 1 end
    local list = p.procs
    p.procs = {}
    for _, e in ipairs(list) do
        if T.validTarget(e) then
            p.procing = true
            T.damage(player, e, T.calc(pv, "PassiveProcDamage", 1), "magic", true)
            p.procing = false
            T.vfx("Akshan_P_StackDetonate", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Akshan_AkshanPassiveDetonate_hit", 0.8)
            if T.isChampion(e) and p.shieldCd <= 0 then
                p.shieldCd = T.frames(T.calc(pv, "PassiveCooldown", 1))
                T.shield(T.calc(pv, "TotalShieldAmount", 1), pv.dv.ShieldDuration)
                T.vfx("Akshan_P_shield", { model = true, track = pv.dv.ShieldDuration })
                T.play("sfx_Akshan_AkshanPassiveShield_OnBuffCast", 0.7)
            end
        end
    end
end
-- the second shot: SecondAutoDamage after the Second Shot Delay; a move order first cancels it for ASModdedMS
function AK.second(T, player, sw)
    local p = AK.p(T)
    local d = math.max(0.1, AK.P_DELAY - AK.P_DELAY_AS * T.bonusAs())
    p.second = { t = sw.target, sw = sw, left = T.frames(d), right = Input.IsMouseBtnPressed(Mouse.MOUSE_BUTTON_RIGHT) }
end
function AK.secondTick(T, player)
    local p = AK.p(T)
    local s = p.second
    if not s then return end
    local right = Input.IsMouseBtnPressed(Mouse.MOUSE_BUTTON_RIGHT)
    if right and not s.right then   -- canceled for speed
        p.second = nil
        local pv = D.passive
        T.buff("DirtyFighting", { ms = T.calc(pv, "ASModdedMS", 1) / D.base.ms, seconds = pv.dv.HasteDuration, decay = true })
        T.vfx("Akshan_P_Speed", { model = true, track = pv.dv.HasteDuration })
        T.play("sfx_Akshan_AkshanPassiveMovementSpeed_OnBuffCast", 0.7)
        return
    end
    s.right = right
    s.left = s.left - 1
    if s.left > 0 then return end
    p.second = nil
    local t = s.t
    local reach = T.lu(D.base.range + D.passive.dv.SecondAutoFlexedAttackRange) + (t.Size or 10)
    if not T.validTarget(t) or t.Position:Distance(player.Position) > reach then return end
    T.playAction("attack2_from_base_attack1", 1.5, T.dirTo(player.Position, t.Position), true)
    T.play("sfx_Akshan_AkshanPassiveAttack_OnMissileCast", 0.8)
    T.launch({ player = player, rank = 0, sp = {}, key = "A" }, { target = t, speed = AK.P_SPEED, vfx = "Akshan_P_mis", height = 70,
        onArrive = function(T, c, e)
            T.play("sfx_Akshan_AkshanPassiveAttack_OnHit", 0.8)
            p.half = true
            T.autoLands(player, e, false, s.sw)
            p.half = false
        end })
end

-- Avengerang: out FinalDamage, back FinalDamage; each hit carries it on ExtensionDistance more
function AK.qTick(T, player)
    local p, q = AK.p(T), D.Q
    local b = p.q
    if not b then return end
    local step
    if b.out then
        step = math.min(b.speedOut, b.left)
    else
        local d = player.Position - b.pos
        if d:Length() <= b.speedBack + player.Size then
            T.vfxStop(b.fx)
            T.vfx("Akshan_Q_End", { model = true })
            T.play("sfx_Akshan_AkshanQ_catch", 0.8)
            T.playAction("spell1_catch", 1, b.dir * -1, true)
            p.q = nil
            return
        end
        b.dir = d:Normalized()
        step = b.speedBack
    end
    for _, e in ipairs(T.inLine(b.pos, b.dir, step, T.lu(AK.Q_W))) do
        local h = GetPtrHash(e)
        if not e.isGrid and T.validTarget(e) and not b.hit[h] then
            b.hit[h] = true
            T.damage(player, e, T.calc(q, "FinalDamage", b.rank), "physical", true)
            T.vfx("Akshan_Q_Tar", { follow = e, height = T.midHeight(e) })
            if T.isChampion(e) then
                T.play("sfx_Akshan_AkshanQ_hit_champ", 0.8)
                T.buff("Avengerang", { ms = T.calc(q, "TotalHaste", b.rank), seconds = q.dv.HasteDuration, decay = true })
                T.play("sfx_Akshan_AkshanQHaste_OnBuffActivate", 0.6)
            else
                T.play("sfx_Akshan_AkshanQ_hit_minion", 0.7)
            end
            if b.out then b.left = math.max(b.left, T.lu(q.dv.ExtensionDistance)) end
        end
    end
    b.pos = b.pos + b.dir * step
    T.moveVfx(b.fx, b.pos, b.dir)
    if b.out then
        b.left = b.left - step
        if b.left <= 0 or not Game():GetRoom():IsPositionInRoom(b.pos, -40) then   -- it turns for home: a new pass
            b.out, b.hit = false, {}
            T.vfxStop(b.fx)
            b.fx = T.vfx("Akshan_Q_mis2", { pos = b.pos, dir = b.dir, height = 60, track = 1 })
        end
    end
end

-- Going Rogue: Camouflage while within PassiveWallRange of terrain and WallGracePeriod s after; attacking or casting
-- ends it. Facing a Scoundrel (here Isaac's champions and bosses) gives MSValue Move Speed and missing-mana regen
function AK.rogue(T)
    local p = AK.p(T)
    p.rogue = { grace = T.frames(D.W.dv.WallGracePeriod), t = 0, rank = T.rank("W") }
    T.state().s.W.recast = { left = 1e7 }
    T.vfx("Akshan_W_Cas", { model = true })
    T.play("sfx_Akshan_AkshanWStealth_buffactivate", 0.8)
    T.vo("vo_Akshan_AkshanW_voProcessing_ON", 1)
end
function AK.endRogue(T)
    local p = AK.p(T)
    if not p.rogue then return end
    p.rogue = nil
    T.state().s.W.recast = nil
    T.startCd("W")
    T.endBuff("Rogue")
    T.play("sfx_Akshan_AkshanWStealth_buffdeactivate", 0.7)
    T.vo("vo_Akshan_AkshanW_voProcessing_OFF", 1)
end
function AK.scoundrel(T, player)
    local best, bd = nil, T.lu(AK.W_FACING)
    for _, e in ipairs(T.enemiesNear(player.Position, bd)) do
        if not e.isGrid and T.isChampion(e) and T.validTarget(e) then
            local d = e.Position:Distance(player.Position)
            if d < bd then best, bd = e, d end
        end
    end
    return best
end
function AK.rogueTick(T, player)
    local p = AK.p(T)
    if p.wPend then
        p.wPend = p.wPend - 1
        if p.wPend <= 0 then p.wPend = nil; AK.rogue(T) end
        return
    end
    local r = p.rogue
    if not r then return end
    r.t = r.t + 1
    if AK.near(player, T.lu(AK.W_NEAR)) then r.grace = T.frames(D.W.dv.WallGracePeriod)
    else
        r.grace = r.grace - 1
        if r.grace <= 0 then AK.endRogue(T); return end
    end
    if T.frame() % 10 == 0 then   -- camouflaged: monsters lose him
        for _, e in ipairs(T.enemiesNear(player.Position, 4000)) do
            if not e.isGrid then e:AddConfusion(EntityRef(player), 15, false) end
        end
    end
    local s = AK.scoundrel(T, player)
    local facing = s and player.Velocity:Length() > 0.5 and player.Velocity:Dot(s.Position - player.Position) > 0
    if facing then
        if not T.hasBuff("Rogue") then
            T.play("sfx_Akshan_AkshanWSpeed_buffcast", 0.6)
            T.vfx("Akshan_W_Speed", { model = true, track = 1 })
        end
        T.buff("Rogue", { ms = T.val(D.W.dv.MSValue, r.rank) / D.base.ms, seconds = 0.2 })
        T.restoreMana((T.maxMana() - T.mana()) * D.W.dv.MissingManaRegen / 5 / 30)   -- League shows mana regen per 5 s
    end
end

-- Heroic Swing: the hook flies to the first terrain; the recast swings around it at E_SWING, firing at the nearest
-- enemy every AttackFrequency s; a third cast dives off with a final shot. Terrain or a champion ends the swing
function AK.hookTick(T, player)
    local p = AK.p(T)
    local h = p.hook
    if not h then return end
    local n = 4
    for i = 1, n do
        local pos = h.pos + h.dir * (h.speed / n)
        if AK.blocked(pos) then
            T.vfxStop(h.fx)
            p.hook = nil
            p.anchor = { pos = h.pos, rank = h.rank, fx = T.vfx("Akshan_E_HookImpact", { pos = h.pos, track = D.E.dv.AnchorLifetime }) }
            T.play("sfx_Akshan_AkshanE_hit_terrain", 0.9)
            T.state().s.E.recast = { left = T.frames(D.E.dv.AnchorLifetime), onExpire = function() AK.p(T).anchor = nil end }
            return
        end
        h.pos = pos
        h.left = h.left - h.speed / n
    end
    T.moveVfx(h.fx, h.pos, h.dir)
    if h.left <= 0 then T.vfxStop(h.fx); p.hook = nil end
end
function AK.shot(T, player, final)
    local best, bd = nil, T.lu(AK.E_SHOT_RANGE)
    for _, e in ipairs(T.enemiesNear(player.Position, bd)) do
        if not e.isGrid and T.validTarget(e) then
            local d = e.Position:Distance(player.Position)
            if d < bd then best, bd = e, d end
        end
    end
    if not best then return end
    local r = AK.p(T).swing and AK.p(T).swing.rank or T.rank("E")
    T.play("sfx_Akshan_AkshanEAttack_OnMissileCast", 0.6)
    T.launch({ player = player, rank = r, sp = D.E, key = "E" }, { target = best, speed = AK.E_SHOT_SPEED, vfx = "Akshan_E_mis", height = 70,
        onArrive = function(T, c, e)
            local crit = math.random() < T.crit()
            T.damage(player, e, T.calc(D.E, crit and "CriticalCalc" or "DamageToDeal", c.rank), "physical", true)
            T.vfx("Akshan_E_tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Akshan_AkshanEAttack_OnHit", 0.7)
        end })
end
function AK.startSwing(T, player)
    local p = AK.p(T)
    local a = p.anchor
    local rel = player.Position - a.pos
    local r = math.max(T.lu(AK.E_MIN_R), math.min(T.lu(AK.E_RANGE), rel:Length()))
    local ang = rel:Length() > 1 and rel:GetAngleDegrees() or 0
    local toMouse = T.mouse() - player.Position
    local cw = (rel.X * toMouse.Y - rel.Y * toMouse.X) >= 0 and 1 or -1   -- swing toward the cursor
    p.swing = { anchor = a.pos, r = r, ang = ang, dirSign = cw, t = 0, shot = 0, rank = a.rank, anchorFx = a.fx,
        fx = T.vfx(cw > 0 and "Akshan_E_SwingDust_CCW" or "Akshan_E_SwingDust_CW", { model = true, track = 1e5 }) }
    p.anchor = nil
    T.play("sfx_Akshan_AkshanE2_OnCast", 0.9)
    T.play("sfx_Akshan_AkshanE_swinging_buffactivate", 0.6)
    T.vo("vo_Akshan_AkshanE2_cast3D", 0.5)
    T.state().s.E.recast = { left = 1e7 }
end
function AK.endSwing(T)
    local p = AK.p(T)
    local s = p.swing
    if not s then return end
    p.swing = nil
    T.vfxStop(s.fx)
    T.vfxStop(s.anchorFx)
    T.state().s.E.recast = nil
end
function AK.swingTick(T, player)
    local p = AK.p(T)
    local s = p.swing
    if not s then return end
    s.t = s.t + 1
    s.ang = s.ang + s.dirSign * math.deg(T.perFrame(AK.E_SWING) / s.r)
    local pos = s.anchor + Vector(s.r, 0):Rotated(s.ang)
    local bump = AK.blocked(pos)
    for _, e in ipairs(T.enemiesNear(pos, player.Size + 10)) do
        if not e.isGrid and T.isChampion(e) and T.validTarget(e) then bump = true end
    end
    if bump then AK.endSwing(T); player.Velocity = Vector(0, 0); return end
    player.Velocity = (pos - player.Position) * 0.5
    player.Position = pos
    s.shot = s.shot - 1
    if s.shot <= 0 then
        s.shot = T.frames(D.E.dv.AttackFrequency)
        AK.shot(T, player)
    end
end

-- Comeuppance: lock onto an enemy (League: a champion), store a bullet every ChannelDuration / (bullets - 1) s; the
-- recast (after MinimumChannelDuration) or the channel's end fires them CastTimePerBullet apart, each up to
-- MaxIncrease times the damage against a target missing health
function AK.rStart(T, ctx)
    local p, r = AK.p(T), D.R
    local n = T.val(r.dv.NumberOfBullets, ctx.rank)
    p.r = { target = ctx.target, rank = ctx.rank, n = n, ammo = 1, t = 0, every = T.frames(r.dv.ChannelDuration / math.max(1, n - 1)),
        fx = T.vfx("Akshan_R_Reticle", { follow = ctx.target, track = r.dv.ChannelDuration + 2 }), ammoFx = {} }
    p.r.ammoFx[1] = T.vfx("Akshan_R_ammo", { model = true, track = r.dv.ChannelDuration + 2 })
    T.play("sfx_Akshan_AkshanR_OnCast", 0.9)
    T.play("sfx_Akshan_AkshanRReticle_buffactivate", 0.7)
    T.play("sfx_Akshan_AkshanRAmmo_cast", 0.6)
    T.state().s.R.recast = { left = T.frames(r.dv.ChannelDuration) + 2, onExpire = function() AK.rFire(T) end }
end
function AK.rFire(T)
    local p = AK.p(T)
    local c = p.r
    if not c or c.firing then return end
    c.firing, c.shot = true, 0
    T.state().s.R.recast = nil
    T.vfxStop(c.fx)
    T.play("sfx_Akshan_AkshanRReticle_buffdeactivate", 0.6)
    T.vo("vo_Akshan_AkshanRMissile_cast3D", 0.6)
end
function AK.bullet(T, player, c, last)
    local r = D.R
    local aimAt = T.validTarget(c.target) and c.target.Position or c.lastPos or (player.Position + Vector(1, 0))
    local dir = T.dirTo(player.Position, aimAt)
    T.playAction(last and "akshan_base_spell4_lasthit" or "akshan_base_spell4_hit", 1, dir, true)
    T.play("sfx_Akshan_AkshanRMissile_OnMissileLaunch", 0.8)
    local fx = table.remove(c.ammoFx)
    T.vfxStop(fx)
    local ctx = { player = player, rank = c.rank, sp = r, key = "R" }
    T.launch(ctx, { dir = dir, range = AK.R_RANGE, speed = AK.R_SPEED, width = AK.R_W, height = 70, vfx = "Akshan_R_mis",
        onArrive = function(T, cx, e)
            if e.isGrid or not T.validTarget(e) then return end
            local hp, mx = T.leagueHp(e)
            local missing = mx > 0 and math.max(0, 1 - hp / mx) or 0
            T.damage(player, e, T.calc(r, "DamagePerBulletWithCrit", cx.rank) * (1 + (r.dv.MaxIncrease - 1) * missing), "physical", true)
            T.vfx("Akshan_R_Tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Akshan_AkshanRMissile_OnHit", 0.8)
        end })
end
function AK.rTick(T, player)
    local p, r = AK.p(T), D.R
    local c = p.r
    if not c then return end
    if T.validTarget(c.target) then c.lastPos = c.target.Position end
    if not c.firing then
        c.t = c.t + 1
        if c.ammo < c.n and c.t >= c.every * c.ammo then
            c.ammo = c.ammo + 1
            c.ammoFx[#c.ammoFx + 1] = T.vfx("Akshan_R_ammo", { model = true, track = r.dv.ChannelDuration + 2 })
            T.play("sfx_Akshan_AkshanRAmmo_cast", 0.5)
        end
        return
    end
    c.shot = c.shot - 1
    if c.shot > 0 then return end
    c.ammo = c.ammo - 1
    AK.bullet(T, player, c, c.ammo == 0)
    c.shot = T.frames(r.dv.CastTimePerBullet)
    if c.ammo <= 0 then
        for _, f in ipairs(c.ammoFx) do T.vfxStop(f) end
        p.r = nil
        T.play("sfx_Akshan_AkshanR_OnBuffDeactivate", 0.6)
    end
end

local kit = T.define("akshan", {
    base = { hp = 610, hpLvl = 107, regen = 3.75, regenLvl = 0.65, ad = 52, adLvl = 3, armor = 26, armorLvl = 4.7, mr = 33, mrLvl = 1.1, ms = 330, range = 500, as = 0.638, asLvl = 0.04, windupOffset = 0 },
    mana = { 350, 40, 1.64, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "akshan_idle1", run = "run_boots", death = "death", runSpeed = 470.3,   -- the run clip's own speed (feet) x skin scale
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            akshan_base_attack1 = 2.33, akshan_base_attack4_to_idle = 1.7, akshan_base_crit = 2.37, akshan_base_spell3_attack = 0.37,
            akshan_base_spell3_attack_toidle = 1.53, ["akshan_base_spell3_for_r_-180"] = 3.17, ["akshan_base_spell3_for_r_-90"] = 3.17, akshan_base_spell3_for_r_0 = 3.17,
            akshan_base_spell3_for_r_180 = 3.17, akshan_base_spell3_for_r_90 = 3.17, akshan_base_spell4_cast_nomove = 0.4, akshan_base_spell4_hit = 0.57,
            akshan_base_spell4_lasthit = 0.27, akshan_base_spell4_lasthit_to_idle = 2.47, ["akshan_base_spell4_nomove_-180"] = 3.17, ["akshan_base_spell4_nomove_-90"] = 3.17,
            akshan_base_spell4_nomove_0 = 3.17, akshan_base_spell4_nomove_180 = 3.17, akshan_base_spell4_nomove_90 = 3.17, akshan_idle1 = 4.33,
            akshan_runfast = 0.83, akshan_spell3 = 2, akshan_spell3_close = 0.4, akshan_spell3_close_toidle = 0.97,
            akshan_spell3_counter_swing_idle = 1, ["akshan_spell3_counter_swing_r_-180"] = 0.4, ["akshan_spell3_counter_swing_r_-90"] = 0.4, akshan_spell3_counter_swing_r_0 = 0.4,
            akshan_spell3_counter_swing_r_180 = 0.4, akshan_spell3_counter_swing_r_90 = 0.4, ["akshan_spell3_counter_swing_shooting_-180"] = 0.4, ["akshan_spell3_counter_swing_shooting_-90"] = 0.4,
            akshan_spell3_counter_swing_shooting_0 = 0.4, akshan_spell3_counter_swing_shooting_180 = 0.4, akshan_spell3_counter_swing_shooting_90 = 0.4, akshan_spell3_roll = 0.67,
            akshan_spell3_swing_idle_0 = 1, ["akshan_spell3_swing_r_-180"] = 0.07, akshan_spell3_swing_r_0 = 0.4, ["akshan_spell3_swing_shooting_-180"] = 0.4,
            ["akshan_spell3_swing_shooting_-90"] = 0.4, akshan_spell3_swing_shooting_0 = 0.4, akshan_spell3_swing_shooting_180 = 0.4, akshan_spell3_swing_shooting_90 = 0.4,
            akshan_spell3_to_idle = 2.03, akshan_spell3_to_run = 2.03, attack1 = 2.33, attack1_to_idle = 1.7,
            attack2 = 2.33, attack2_from_base_attack1 = 2.03, attack2_to_idle = 1.7, attack2_to_run = 1.57,
            channel = 1.03, channel_windup = 1.37, crit_to_idle = 1.77, dance_intro = 1.57,
            dance_loop = 4.7, death = 3.1, idle1_var1 = 4.33, idle_in = 5.5,
            joke = 6.4, knock_up = 1.03, laugh = 6.13, recall = 8.7,
            respawn = 4.37, run = 1.03, run_boots = 0.97, run_homeguard = 1.03,
            run_slow = 1.1, run_varient = 4.03, spell1 = 3.1, spell1_catch = 1.13,
            spell1_to_run = 2.1, spell1_to_run_left = 2.03, spell1_to_run_right = 2.03, spell2_exit = 1.7,
            spell2_exit_to_run = 1.5, spell2_idle = 3.7, spell2_intro = 1.67, spell2_intro_to_run = 1.5,
            spell2_run = 0.83, spell2_sneak_walk = 1.17, spell2_walk_look_around = 4.57, spell3_impact = 1.53,
            spell3_into_counter_swing_idle_0 = 0.87, spell3_into_swing_idle_0 = 0.87, spell3_roll_to_idle = 1.2, ["spell3_swing_r_-90"] = 0.43,
            spell3_swing_r_180 = 0.43, spell3_swing_r_90 = 0.43, spell4_cast_back = 0.4, spell4_cast_left = 0.4,
            spell4_cast_move_forward = 0.4, spell4_cast_move_right = 0.4, spell4_last_hit_to_run = 2.6, spell4_move_back = 3.17,
            spell4_move_forward = 3.17, spell4_move_left = 3.17, spell4_move_right = 3.17, stun = 2,
            taunt_cycle = 0.57, taunt_intro = 3.43, turn_0 = 1.03, turn_left = 1.03,
            turn_right = 1.03,
        },
        impact = { attack1 = 9, attack2 = 9, akshan_base_crit = 8.97 },   -- castFrame
    },
    attack = {
        anims = { "attack1", "attack2" }, crit = "akshan_base_crit",
        snd = { "sfx_Akshan_AkshanBasicAttack", "sfx_Akshan_AkshanBasicAttack2" },
        missile = { vfx = "Akshan_BA_mis", speed = 2000 },
        hit = "Akshan_BA_tar", critHit = "Akshan_BA_tar_crit",
    },
    greet = "vo_Akshan_FirstEncounter3DGeneral",
    killVo = "vo_Akshan_Kill3DGeneral",
    -- Dirty Fighting: the second shot (launchAuto / AK.secondTick, half damage through dealing) and the 3-hit proc
    -- (AK.stack / AK.procTick)
    passive = {
        name = "Dirty Fighting",
        dv = { MaxStacks = 3, DebuffDuration = 4.5, ShieldBADRatio = 0.35, ShieldDuration = 2, SecondAutoADRatio = 0.5, HasteDuration = 1, SecondAutoFlexedAttackRange = 200, SecondAutoCritRatio = 1, APRatio = 0.6 },
        calc = {
            MS = function(T, v, c) return T.byLevel(20, 75) end,
            TotalShieldAmount = function(T, v, c) return T.byLevel(40, 280) + v("ShieldBADRatio") * T.bonusAd() end,
            PassiveProcDamage = function(T, v, c) return T.breakpoints(15, 0, { { 6, 0, 25 }, { 11, 0, 40 }, { 16, 0, 70 } }) + v("APRatio") * T.ap() end,
            SecondAutoDamage = function(T, v, c) return v("SecondAutoADRatio") * T.totalAd() end,
            PassiveCooldown = function(T, v, c) return T.breakpoints(16, 0, { { 6, 0, -4 }, { 11, 0, -4 }, { 16, 0, -4 } }) end,
            ASModdedMS = function(T, v, c) return (c("MS")) * ((1 + 1 * T.bonusAs())) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    Q = {
        name = "Avengerang", spell = "AkshanQ",
        kind = "custom",
        cd = { 9, 9, 8, 7, 6, 5, 5 }, cost = { 60, 65, 70, 75, 80, 80 }, cast = 0.25, anim = "spell1", range = 750, width = AK.Q_W,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Akshan_AkshanQ_cast3D",
        dv = { BaseDamage = { 15, 45, 75, 105, 135, 165, 195 }, ADRatio = 0.7, SecondaryTargetDamage = { 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9 }, HasteDuration = 1, HasteValue = 0.2, ExtensionDistance = 500, RevealDuration = 1, HasteAPRatio = 0.0005 },
        calc = {
            FinalDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() end,
            TotalHaste = function(T, v, c) return v("HasteValue") + v("HasteAPRatio") * T.ap() end,
        },
        pct = { TotalHaste = true },
        fire = function(T, ctx)
            local p, player = AK.p(T), ctx.player
            if p.q then T.vfxStop(p.q.fx) end
            T.play("sfx_Akshan_AkshanQ_OnCast", 0.8)
            T.play("sfx_Akshan_AkshanQ_missilelaunch", 0.8)
            p.q = { pos = player.Position, dir = ctx.dir, out = true, left = T.lu(ctx.sp.range), rank = ctx.rank, hit = {},
                speedOut = T.perFrame(AK.Q_OUT), speedBack = T.perFrame(AK.Q_BACK),
                fx = T.vfx("Akshan_Q_mis", { pos = player.Position, dir = ctx.dir, height = 60, track = 1 }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Going Rogue: a toggle (AK.rogue / AK.rogueTick); no allies in Isaac, so no Scoundrels from their deaths or revives
    W = {
        name = "Going Rogue", spell = "AkshanW",
        kind = "self", cdAfter = true,
        cd = { 10, 18, 14, 10, 6, 2, 10 }, cost = { 40, 30, 20, 10, 0, 30 }, cast = 0,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Akshan_AkshanW_cast3D",
        dv = { VengeanceDuration = 60, MSValue = { 70, 80, 90, 100, 110, 120, 130 }, ShredValue = { 12.5, 15, 17.5, 20, 22.5, 25, 27.5 }, DeathTimer = 1, PassiveSecondAutoRatio = { 0.4, 0.46, 0.52, 0.58, 0.64, 0.7, 0.76 }, WallGracePeriod = 2, MissingManaRegen = 0.12, GoldReward = 100, RecentlyDamagedWindow = 3, VFXTrailSpeed = 3, PassiveWallRange = 175, StealthDetectionRange = 800, GameModeInteger = 1, ReviveHealthPercent = 1 },
        canCast = function(T, ctx) local p = AK.p(T); return not p.wPend and not p.rogue end,
        fire = function(T, ctx)
            local p = AK.p(T)
            p.wPend = T.frames(0.5)   -- the cast time: he keeps moving
            T.play("sfx_Akshan_AkshanW_OnCast", 0.8)
            T.playAction("spell2_intro", 1, ctx.dir, true)
        end,
        recast = function(T, rc, player, aim)
            local r = AK.p(T).rogue
            if not r or r.t < T.frames(AK.W_RECAST) then return false end
            AK.endRogue(T)
            return true
        end,
        tip = "Akshan becomes Camouflaged indefinitely while near terrain, and for {WallGracePeriod} seconds after leaving it. Attacking or casting ends it; Recast to end it early.\n\nWhile heading toward a champion or boss (a Scoundrel), he gains {MSValue} Move Speed and Mana regeneration equal to {MissingManaRegen*100}% of his missing Mana.",
    },
    E = {
        name = "Heroic Swing", spell = "AkshanE",
        kind = "custom",
        cd = { 8, 18, 16.5, 15, 13.5, 12, 8 }, cost = 70, cast = 0, anim = "akshan_spell3", range = AK.E_RANGE,
        snd = { cast = false, mis = false, hit = false },
        dv = { BaseDamage = { 0, 8, 16, 24, 32, 40, 48 }, ADRatio = 0.25, AttackSpeedCoefficient = 0.3, CritDamageMod = 0.5, OnHitDamageReduction = 0.25, AttackFrequency = 0.2, TimeToCastE2 = 2, AnchorLifetime = 3, MinJumpbackDistance = 250, EdgeToEdgeCollisionRadius = 50, ResetCooldownToSet = 0.5, DistanceShiftTowardsWall = 175, E3LockoutDuration = 0.5, SpinDuration = 25000 },
        calc = {
            DamageToDeal = function(T, v, c) return (v("BaseDamage") + v("ADRatio") * T.totalAd()) * ((1 + v("AttackSpeedCoefficient") * T.bonusAs())) end,
            CriticalCalc = function(T, v, c) return (c("DamageToDeal")) * ((1 + (v("CritDamageMod")) * ((1 * (1 + T.critDamage()) + -1)))) end,
        },
        fire = function(T, ctx)
            local p, player = AK.p(T), ctx.player
            T.play("sfx_Akshan_AkshanE_OnCast", 0.9)
            T.vfx("Akshan_E_HookCast", { model = true })
            p.hook = { pos = player.Position, dir = ctx.dir, left = T.lu(AK.E_RANGE), speed = T.perFrame(AK.E_HOOK), rank = ctx.rank,
                fx = T.vfx("Akshan_E_HookShot", { pos = player.Position, dir = ctx.dir, height = 60, track = 1 }) }
        end,
        recast = function(T, rc, player, aim)
            local p = AK.p(T)
            if p.anchor then AK.startSwing(T, player); return true end
            local s = p.swing
            if not s or s.t < T.frames(D.E.dv.E3LockoutDuration) then return false end
            AK.endSwing(T)   -- the dive: a final shot on the way down
            T.play("sfx_Akshan_AkshanE3_OnCast", 0.9)
            AK.shot(T, player, true)
            T.dash({ player = player, rank = s.rank, sp = D.E, key = "E", dir = T.dirTo(player.Position, aim) },
                T.clamp(player.Position, aim, AK.E_DIVE_RANGE), AK.E_DIVE)
            T.playAction("akshan_spell3_roll", 1, T.dirTo(player.Position, aim), true)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    R = {
        name = "Comeuppance", spell = "AkshanR",
        kind = "target",
        cd = { 100, 100, 85, 70, 70, 70, 70 }, cost = 100, cast = 0, range = AK.R_RANGE,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Akshan_AkshanR_cast3D", voChance = 1,
        dv = { BonusDamage = { 15, 25, 35, 45, 55, 65, 75 }, ADRatio = 0.15, CritDamageMod = 0.3, MaxIncrease = 3, ChannelDuration = 2.5, GraceCooldown = 5, CastTimePerBullet = 0.15, MinimumChannelDuration = 0.5, NumberOfBullets = { 4, 5, 6, 7, 8, 9, 10 } },
        calc = {
            MaxDamagePerBullet = function(T, v, c) return (c("DamagePerBulletWithCrit")) * (v("MaxIncrease")) end,
            DamagePerBulletWithCrit = function(T, v, c) return (v("BonusDamage") + v("ADRatio") * T.totalAd()) * ((1 + (v("CritDamageMod") * T.crit()) * ((1 * (1 + T.critDamage()) + -1)))) end,
        },
        fire = function(T, ctx) AK.rStart(T, ctx) end,
        recast = function(T, rc, player, aim)
            local c = AK.p(T).r
            if not c or c.t < T.frames(D.R.dv.MinimumChannelDuration) then return false end
            AK.rFire(T)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K)
            K.p = { marks = {}, procs = {}, shieldCd = 0, procing = false, half = false }
        end,
        newRoom = function(T)
            local p = AK.p(T)
            AK.endSwing(T)
            p.marks, p.procs, p.second, p.q, p.hook, p.anchor, p.r = {}, {}, nil, nil, nil, nil, nil
            local s = T.state().s
            s.E.recast, s.R.recast = nil, nil
            if p.rogue then s.W.recast = { left = 1e7 } end
        end,
        -- the second shot deals SecondAutoADRatio of an attack; every hit stacks Dirty Fighting
        dealing = function(T, e, dmg, kind, isAuto)
            local p = AK.p(T)
            if p.half and isAuto then dmg = dmg * D.passive.dv.SecondAutoADRatio end
            AK.stack(T, e)
            return dmg
        end,
        autoHitVfx = function(T, crit) if AK.p(T).half then return "Akshan_P_tar" end end,
        launchAuto = function(T, player, sw)
            T.playKnown(sw.snd .. "_OnMissileCast", 0.8)
            T.launch({ player = player, rank = 0, sp = {}, key = "A" }, { target = sw.target, speed = D.attack.missile.speed,
                vfx = D.attack.missile.vfx, height = 70,
                onArrive = function(_, _, t)
                    T.playKnown(sw.snd .. "_OnHit", 0.9)
                    T.autoLands(player, t, false, sw)
                end })
            AK.second(T, player, sw)
        end,
        attackAnim = function(T, n, player, t) AK.endRogue(T) end,   -- an attack breaks Camouflage at its windup
        onCast = function(T, ctx) if ctx.key ~= "W" then AK.endRogue(T) end end,
        noAttack = function() local K = T.state(); return K ~= nil and (K.p.swing ~= nil or K.p.hook ~= nil) end,
        ghost = function(T) local K = T.state(); return K ~= nil and K.p.rogue ~= nil end,
        onKill = function(T, player, npc) if T.isChampion(npc) then T.state().s.E.cd = 0 end end,
        locomotion = function(T, moving)
            local K = T.state()
            if not moving or not K then return end
            if K.p.rogue then return "spell2_sneak_walk", 262.7 end
            if K.p.r and not K.p.r.firing then return "spell4_move_forward", 337.9 end
        end,
        pose = function(T, player, dt, moving)
            local p = AK.p(T)
            p.poseT = (p.poseT or 0) + dt
            if p.swing then
                return p.swing.dirSign > 0 and "akshan_spell3_swing_shooting_0" or "akshan_spell3_counter_swing_shooting_0", p.poseT, 0
            end
            if moving or T.locked() or T.S.action then return nil end
            if p.rogue then return "spell2_idle", p.poseT, 0 end
            if p.r and not p.r.firing then return "akshan_base_spell4_nomove_0", p.poseT, 0 end
        end,
        tick = function(T, player)
            AK.procTick(T, player)
            AK.secondTick(T, player)
            AK.qTick(T, player)
            AK.rogueTick(T, player)
            AK.hookTick(T, player)
            AK.swingTick(T, player)
            AK.rTick(T, player)
        end,
    },
}) D = kit.def
