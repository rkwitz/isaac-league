-- Orianna. Numbers from ../reference/league/orianna (scripts/champ_info.py orianna), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local OR = {}
OR.LEASH = 1290               -- the ball's leash (League's pet leash; not in her bins)
OR.PICKUP = 100               -- she picks a resting ball up walking this close
OR.Q_SPEED, OR.Q_WIDTH = 1400, 80   -- OrianaIzuna: speed, half of the wiki's 160 width
OR.Q_RADIUS = 175             -- the wiki: the landing hits within 175
OR.E_SPEED = 1850             -- OrianaRedact's speed
OR.R_PULL = 325               -- the wiki: Shockwave pulls 325 toward the ball
OR.W_RADIUS = 225             -- the wiki: Dissonance's radius

function OR.p(T) return T.state().p end

-- the Ball: a pet of its own. On her it is drawn by her own model (her rig carries it), so the pet hides
function OR.ballPos(T) local b = OR.p(T).ball; return b and b.pos or T.player().Position end
function OR.attached(T) local p = OR.p(T); return p.ball == nil or p.on end
function OR.makeBall(T, player)
    local p = OR.p(T)
    local b = T.pet({ model = "orianna_ball", pos = player.Position, seconds = 1e7, fixed = true, range = 0, scale = 0.001,
        anims = { idle = "orianna_ball_idle1", run = "orianna_ball_idle1", attacks = { "orianna_ball_idle1" }, death = "orianna_ball_idle1",
                  dormant = "orianna_ball_idle1" },
        lens = { orianna_ball_idle1 = 1.03 } })
    b.dormant = true
    p.ball, p.on, p.fly = b, true, nil
end
function OR.attach(T)
    local p = OR.p(T)
    p.on = true
    p.ball.o.scale = 0.001
    T.vfxStop(p.glow)
    p.glow = nil
end
function OR.detach(T)
    local p = OR.p(T)
    if not p.on then return end
    p.on = false
    p.ball.o.scale = 1
    p.glow = T.petVfx(p.ball, "Orianna_Z_ball_glow_green", 1e6)
end
function OR.ballTick(T, player)
    local p = OR.p(T)
    local b = p.ball
    if not b or b.gone or b.dying then OR.makeBall(T, player); b = p.ball end
    local f = p.fly
    if f then
        local to = f.home and player.Position or f.to
        local d = to - b.pos
        local len = d:Length()
        local dir = len > 0.01 and d * (1 / len) or Vector(1, 0)
        local step = math.min(len, f.speed)
        for _, e in ipairs(T.inLine(b.pos, dir, step + 20, T.lu(OR.Q_WIDTH))) do
            if not e.isGrid and T.validTarget(e) and not f.hit[GetPtrHash(e)] then
                f.hit[GetPtrHash(e)] = true
                if f.onPass then f.onPass(T, e) end
            end
        end
        b.pos = b.pos + dir * step
        T.moveVfx(f.fx, b.pos, dir)
        if len <= f.speed then
            p.fly = nil
            T.vfxStop(f.fx)
            if f.home then OR.attach(T) else b.o.scale = 1 end
            if f.onArrive then f.onArrive(T, b.pos) end
        end
    elseif p.on then
        b.pos = player.Position
    else
        local dist = b.pos:Distance(player.Position)
        if dist > T.lu(OR.LEASH) then   -- too far: it snaps back to her, and Shockwave waits 0.75 s
            T.vfx("Orianna_Z_Ball_Flash_Reverse", { pos = b.pos })
            OR.attach(T)
            b.pos = player.Position
            T.vfx("Orianna_Z_Ball_Flash", { model = true })
            local st = T.state().s.R
            st.cd = math.max(st.cd, T.frames(0.75))
        elseif dist <= T.lu(OR.PICKUP) then
            OR.attach(T)
            T.play("sfx_Orianna_OriannaBallFlash_buffactivate", 0.4)
        end
    end
    -- the ball on her: Command: Protect's armor and magic resist
    if p.on and not p.fly and T.rank("E") > 0 then
        local v = T.val(D.E.dv.DefenseBonus, T.rank("E"))
        T.buff("protect", { armor = v, mr = v, seconds = 0.1 })
    end
end
function OR.send(T, o)
    local p = OR.p(T)
    local b = p.ball
    if not b then return end
    OR.detach(T)
    if o.home then p.ball.o.scale = 1 end
    p.fly = { to = o.to, home = o.home, speed = T.perFrame(o.speed), hit = {}, onPass = o.onPass, onArrive = o.onArrive,
              fx = T.vfx(o.vfx, { pos = b.pos, height = 60, track = 5 }) }
end

-- Clockwork Windup: attacks add TotalDamage magic, 15% more per earlier attack on the same target within 4 s (2 stacks)
function OR.windup(T, player, t)
    if t.isGrid then return end
    local p, sp = OR.p(T), D.passive
    local h = GetPtrHash(t)
    if p.pt ~= h or T.frame() > (p.pUntil or 0) then p.pt, p.stacks = h, 0 end
    T.damage(player, t, T.calc(sp, "TotalDamage", 1) * (1 + sp.dv.StackMult * p.stacks), "magic")
    p.stacks = math.min(sp.dv.StackCount, p.stacks + 1)
    p.pUntil = T.frame() + T.frames(sp.dv.StackDuration)
end

-- Command: Attack: the ball flies to the point and rests there; what it passes and what is within 175 of the
-- landing take TotalDamage, every enemy after the first 70% of it
function OR.attack(T, ctx)
    local sp, player = ctx.sp, ctx.player
    local to = T.room():GetClampedPosition(T.clamp(player.Position, ctx.point or ctx.aim or player.Position, sp.range), 10)
    local n, done = 0, {}
    local function strike(e)
        local h = GetPtrHash(e)
        if done[h] then return end
        done[h] = true
        n = n + 1
        T.hit(ctx, e, n == 1 and 1 or sp.dv.ReducedDamagePercent)
        T.vfx("Orianna_Z_Izuna_tar", { follow = e, height = T.midHeight(e) })
        T.play("sfx_Orianna_OriannaIzuna_hit", 0.5)
    end
    ctx.hits = nil   -- each enemy is counted here, once
    T.play("sfx_OrianaIzuna_OnMissileLaunch", 0.6)
    OR.send(T, { to = to, speed = OR.Q_SPEED, vfx = "Orianna_Q_Ghost_mis", onPass = function(T, e) strike(e) end,
        onArrive = function(T, at)
            T.vfx("Orianna_Z_Izuna_nova", { pos = at })
            T.play("sfx_Orianna_OriannaIzuna_buffdeactivate", 0.4)
            for _, e in ipairs(T.enemiesNear(at, T.lu(OR.Q_RADIUS))) do
                if not e.isGrid and T.validTarget(e) then strike(e) end
            end
        end })
end

-- Command: Dissonance: a pulse at the ball, then a 3 s field: she runs faster in it, enemies are slowed, both
-- fading over 2 s after leaving
function OR.dissonance(T, ctx)
    local p, sp = OR.p(T), ctx.sp
    local at = OR.ballPos(T)
    T.vfx("Orianna_W_Dissonance_cas_green", { pos = at })
    for _, e in ipairs(T.enemiesNear(at, T.lu(OR.W_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            T.hit(ctx, e)
            T.vfx("Orianna_W_Dissonance_tar", { follow = e, height = T.midHeight(e) })
        end
    end
    T.play("sfx_Orianna_OriannaDissonanceCommand_hit", 0.5)
    p.field = { pos = at, left = T.frames(sp.dv.FieldDuration), rank = ctx.rank, tick = 0,
                fx = T.vfx("Orianna_W_Dissonance_ball_green", { pos = at, track = sp.dv.FieldDuration }) }
end
function OR.fieldTick(T, player)
    local p, sp = OR.p(T), D.W
    local f = p.field
    if not f then return end
    f.left = f.left - 1
    if f.left <= 0 then p.field = nil; return end
    f.tick = f.tick - 1
    if f.tick > 0 then return end
    f.tick = 6
    local r = T.lu(OR.W_RADIUS)
    if player.Position:Distance(f.pos) <= r then
        T.buff("dissonance", { ms = T.val(sp.dv.HasteAmount, f.rank), seconds = sp.dv.SlowAndHasteDuration, decay = true })
    end
    for _, e in ipairs(T.enemiesNear(f.pos, r)) do
        if not e.isGrid then T.slow(e, T.val(sp.dv.SlowAmount, f.rank), sp.dv.SlowAndHasteDuration) end
    end
end

-- Command: Protect: the ball comes back to her (the ally is herself), hitting what it passes; a shield on arrival
function OR.protect(T, ctx)
    local p, sp = OR.p(T), ctx.sp
    local function shield()
        T.shield(T.calc(sp, "TotalShieldTooltip", ctx.rank), sp.dv.ShieldDuration)
        T.vfx("Orianna_E_ProtectShield", { model = true, track = sp.dv.ShieldDuration })
        T.play("sfx_OrianaRedactShield_OnBuffActivate", 0.6)
    end
    if OR.attached(T) and not p.fly then shield(); return end
    T.play("sfx_OrianaRedact_OnMissileLaunch", 0.6)
    OR.send(T, { home = true, speed = OR.E_SPEED, vfx = "Orianna_Q_Ghost_mis_protect",
        onPass = function(T, e)
            T.hit(ctx, e)
            T.vfx("Orianna_Z_Redact_tar", { follow = e, height = T.midHeight(e) })
        end,
        onArrive = function(T) shield() end })
end

-- Command: Shockwave: at the ball when the cast ends, 415 around: TotalDamage, a 0.75 s stun, pulled 325 toward it
function OR.shockwave(T, ctx)
    local sp = ctx.sp
    local at = OR.ballPos(T)
    T.vfx("Orianna_Z_Shockwave_nova_ally", { pos = at })
    T.play("sfx_Orianna_OriannaDetonateCommand_buffactivate", 0.7)
    for _, e in ipairs(T.enemiesNear(at, T.lu(sp.dv.AoERadius))) do
        if not e.isGrid and T.validTarget(e) then
            T.hit(ctx, e)
            T.stun(e, sp.dv.StunDuration)
            T.pull(e, at, OR.R_PULL)
            T.vfx("Orianna_Z_Detonate_tar", { follow = e, height = T.midHeight(e) })
        end
    end
    T.play("sfx_Orianna_OriannaDetonateCommand_hit", 0.6)
end

local kit = T.define("orianna", {
    base = { hp = 565, hpLvl = 110, regen = 7, regenLvl = 0.55, ad = 44, adLvl = 2.6, armor = 20, armorLvl = 4.2, mr = 26, mrLvl = 1.3, ms = 325, range = 525, as = 0.658, asLvl = 0.035, windupOffset = -0.1246 },
    mana = { 418, 25, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "orianna_idle1", run = "orianna_run", death = "orianna_death", runSpeed = 325,   -- no feet in the bins: base move speed
        len = {
            orianna_attack1 = 1.03, orianna_attack2 = 1.03, orianna_attack3 = 1.03, orianna_channel = 1.03,
            orianna_channel_windup = 1.03, orianna_crit = 1.03, orianna_dance = 12.03, orianna_death = 3.03,
            orianna_idle1 = 5.83, orianna_idle2 = 7.37, orianna_idle3 = 5.07, orianna_joke = 6.03,
            orianna_laugh = 7.7, orianna_run = 5.37, orianna_spell1_left = 1.03, orianna_spell1_right = 1.03,
            orianna_spell2 = 1.03, orianna_spell3 = 0.97, orianna_spell4 = 1.03, orianna_taunt = 7.03,
        },
        impact = { orianna_attack1 = 8, orianna_attack2 = 8, orianna_attack3 = 8, orianna_crit = 8 },   -- castFrame
    },
    attack = {
        anims = { "orianna_attack1", "orianna_attack2", "orianna_attack3" }, crit = "orianna_crit",
        snd = { "sfx_Orianna_OriannaBasicAttack", "sfx_Orianna_OriannaBasicAttack2", "sfx_Orianna_OriannaBasicAttack3" },
        missile = { vfx = "Orianna_BA_Mis", speed = 1500 },
        hit = "Orianna_BA_tar", critHit = "Orianna_Crit_tar",
    },
    greet = "vo_Orianna_Move2DStandard",
    killVo = "vo_Orianna_Laugh3DGeneral",
    -- Clockwork Windup: magic damage on attacks, growing on the same target (OR.windup). Her abilities come from the
    -- Ball, which returns to her past its leash (OR.ballTick)
    passive = {
        name = "Clockwork Windup",
        dv = { StackMult = 0.15, StackCount = 2, StackDuration = 4, APRatio = 0.15 },
        calc = {
            TotalDamage = function(T, v, c) return T.byLevel(10, 50) + v("APRatio") * T.ap() end,
            StackDamage = function(T, v, c) return (c("TotalDamage")) * (v("StackMult")) end,
            StackDamageMax = function(T, v, c) return (c("TotalDamage")) * ((v("StackMult")) * (2)) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Command: Attack: the ball flies to a point and rests there (OR.attack)
    Q = {
        name = "Command: Attack", spell = "OrianaIzunaCommand",
        indicatorFrom = function(T) return { OR.ballPos(T) } end,
        kind = "circle",
        cd = { 7, 7, 6, 5, 4, 3, 3 }, cost = 35, cast = 0.25, anim = "orianna_spell1_right", range = 825, radius = 175,
        snd = { cast = "sfx_OrianaIzunaCommand_OnCast", hit = false },
        vo = "vo_Orianna_OrianaIzunaCommand_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, ReducedDamagePercent = 0.7 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.6 * T.ap() end,
            ReducedDamage = function(T, v, c) return (c("TotalDamage")) * (v("ReducedDamagePercent")) end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        fire = function(T, ctx) OR.attack(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Command: Dissonance: a pulse and a 3 s field at the ball (OR.dissonance, OR.fieldTick)
    W = {
        name = "Command: Dissonance", spell = "OrianaDissonanceCommand",
        indicatorFrom = function(T) return { OR.ballPos(T) } end,
        kind = "custom",
        cd = 7, cost = { 60, 65, 70, 75, 80, 85 }, cast = 0.25, anim = "orianna_spell2",
        snd = { cast = "sfx_OrianaDissonanceCommand_OnCast", hit = false },
        vo = "vo_Orianna_OrianaDissonanceCommand_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 30, 70, 110, 150, 190, 230, 270 }, APRatio = 0.85, SlowAmount = { 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45 }, HasteAmount = { 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45 }, FieldDuration = 3, SlowAndHasteDuration = 2 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        fire = function(T, ctx) OR.dissonance(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Command: Protect: the ball to her, a shield; on her it adds armor and magic resist (OR.protect)
    E = {
        name = "Command: Protect", spell = "OrianaRedactCommand",
        indicatorFrom = function(T) return OR.attached(T) and {} or { OR.ballPos(T) } end,
        indicatorAt = function(T, player) return player.Position end,   -- the ball always comes back to her
        kind = "custom",
        cd = 9, cost = 60, cast = 0.25, anim = "orianna_spell3",
        snd = { cast = "sfx_OrianaRedactCommand_OnCast", hit = false },
        vo = "vo_Orianna_OrianaRedactCommand_cast3D", voChance = 0.3,
        dv = { ShieldAmount = { 20, 55, 90, 125, 160, 195, 230 }, DefenseBonus = { 0, 6, 12, 18, 24, 30, 36 }, BaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, ShieldDuration = 2.5, Effect1Amount = { 20, 55, 90, 125, 160, 195, 230 }, Effect2Amount = { 0, 6, 12, 18, 24, 30, 36 }, Effect3Amount = { 30, 60, 90, 120, 150, 180, 210 }, Effect4Amount = 75, Effect5Amount = 2.5 },
        calc = {
            TotalDamageTooltip = function(T, v, c) return v("BaseDamage") + 0.3 * T.ap() end,
            TotalShieldTooltip = function(T, v, c) return v("ShieldAmount") + 0.45 * T.ap() end,
        },
        dmg = { calc = "TotalDamageTooltip", type = "magic" },
        fire = function(T, ctx) OR.protect(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Command: Shockwave: stun and pull around the ball (OR.shockwave)
    R = {
        name = "Command: Shockwave", spell = "OrianaDetonateCommand",
        indicatorFrom = function(T) return { OR.ballPos(T) } end,
        kind = "custom",
        cd = { 110, 110, 95, 80, 80, 80, 80 }, cost = 100, cast = 0.5, anim = "orianna_spell4",
        vfx = { cast = "Orianna_R_VacuumIndicatorSelfRing" },
        snd = { cast = "sfx_OrianaDetonateCommand_OnCast", hit = false },
        vo = "vo_Orianna_OrianaDetonateCommand_cast3D", voChance = 0.8,
        dv = { Damage = { 100, 225, 350, 475, 600, 725, 850 }, AoERadius = 415, StunDuration = 0.75 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + 1.1 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        fire = function(T, ctx) OR.shockwave(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = 0 } end,
        onAutoHit = function(T, player, t) OR.windup(T, player, t) end,
        tick = function(T, player)
            OR.ballTick(T, player)
            OR.fieldTick(T, player)
        end,
        newRoom = function(T)
            local p = OR.p(T)
            p.ball, p.fly, p.field, p.glow, p.on = nil, nil, nil, nil, true
        end,
    },
}) D = kit.def
