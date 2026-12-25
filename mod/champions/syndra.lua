-- Syndra. Numbers from ../reference/league/syndra (scripts/champ_info.py syndra), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local SY = {}
SY.Q_DELAY, SY.Q_RADIUS = 0.6, 210   -- the wiki: the sphere forms after 0.6 s; 210 radius
SY.Q_STATIC_CD = 1.25                -- the wiki: with charges, a 1.25 s static cooldown
SY.W_GRAB = 450                      -- ExtraSpherePickupRadius: what she can take around the point
SY.W_HOLD = 5                        -- the wiki: held up to 5 s
SY.W_RANGE, SY.W_RADIUS = 950, 210   -- SyndraWCast's range, SyndraWDebuff's radius
SY.W_SPEED = 1450
SY.E_KNOCK = 400                     -- the wiki: enemies knocked back 400
SY.E_PUSH, SY.E_PUSH_SPEED, SY.E_PUSH_WIDTH = 950, 2000, 50   -- the wiki's 950; SyndraESphereMissile's speed, half its 100 width
SY.E_STUN_KNOCK = 70                 -- the wiki: a pushed sphere knocks enemies 70
SY.R_GRAB = 1010                     -- SyndraR's castRadius: spheres this near join in
SY.R_MIS_SPEED = 1500
SY.qCd = 7                           -- Dark Sphere's cooldown without charges

function SY.p(T) return T.state().p end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- Splinters of Wrath: two instances of ability damage on an enemy within 4 s claim StacksPerProc (8 s per enemy)
-- and give mana; ranking abilities past 1 gives 5 each (up to 85). 40: two Dark Sphere charges; 60: Force of Will
-- adds true damage; 80: Scatter the Weak wider and slowing; 100: Unleashed Power executes; 120: 15% more AP
function SY.splinters(T)
    local p, sp = SY.p(T), D.passive
    local ranks = 0
    for _, k in ipairs({ "Q", "W", "E", "R" }) do ranks = ranks + math.max(0, T.rank(k) - 1) end
    return math.min(sp.dv.MaxStackAmount, p.earned + math.min(85, ranks * sp.dv.PassiveStacksPerLevel))
end
function SY.has(T, key) return SY.splinters(T) >= D.passive.dv[key] end
function SY.mark(T, e)
    if e.isGrid or not alive(e) then return end
    local p, sp = SY.p(T), D.passive
    local h, now = GetPtrHash(e), T.frame()
    if (p.cdUntil[h] or 0) > now then return end
    local m = p.marks[h]
    if not m or m.untilF < now then
        p.marks[h] = { untilF = now + T.frames(sp.dv.MarkDuration) }
        T.vfx("Syndra_P_debuff_timer", { follow = e, height = T.midHeight(e), track = sp.dv.MarkDuration })
        return
    end
    p.marks[h], p.cdUntil[h] = nil, now + T.frames(sp.dv.PassiveMarkCooldown)
    p.earned = p.earned + T.calc(sp, "StacksPerProc", 1)
    T.restoreMana(T.calc(sp, "ManaPerProc", 1))
    T.vfx("Syndra_P_collect_mis", { pos = e.Position, height = T.midHeight(e) })
    T.vfx("Syndra_P_Collection", { model = true })
end
function SY.thresholds(T, before)
    local now, dv = SY.splinters(T), D.passive.dv
    for _, k in ipairs({ "Q1UpgradeThreshold", "WUpgradeThreshold", "EUpgradeThreshold", "RUpgradeThreshold", "MaxStackAmount" }) do
        if before < dv[k] and now >= dv[k] then
            T.vfx("Syndra_P_upgrade_celebration", { model = true })
            T.playAction("passive_powerup", 1, nil, true)
        end
    end
    SY.qCharges(T)
end
-- Dark Sphere: one charge on its 7 s cooldown, or two (1.25 s apart) from 40 Splinters
function SY.qCharges(T)
    local q = D.Q
    if SY.has(T, "Q1UpgradeThreshold") then
        if not q.charges then q.charges, q.cd = q.dv.Upgrade1MaxAmmo, SY.Q_STATIC_CD end
    elseif q.charges then
        q.charges, q.cd = nil, SY.qCd
        T.state().s.Q.charges, T.state().s.Q.recharge = nil, nil
    end
end

-- Dark Spheres: League's own sphere effects on the floor for 6 s
function SY.sphere(T, pos, sec)
    local p = SY.p(T)
    local s = { pos = pos, left = T.frames(sec), fx = T.vfx("Syndra_Q_idle", { pos = pos, track = 60 }) }
    p.spheres[#p.spheres + 1] = s
    return s
end
function SY.sphereEnd(T, s, quiet)
    local p = SY.p(T)
    for i, x in ipairs(p.spheres) do if x == s then table.remove(p.spheres, i); break end end
    T.vfxStop(s.fx)
    if not quiet then
        T.vfx("Syndra_Q_sphereDeath", { pos = s.pos })
        T.play("sfx_Syndra_SyndraQSpell_buffdeactivate", 0.3)
    end
end
function SY.sphereTick(T, player)
    local p = SY.p(T)
    for i = #p.spheres, 1, -1 do
        local s = p.spheres[i]
        if s.push then
            local m = s.push
            local step = math.min(m.left, m.speed)
            for _, e in ipairs(T.inLine(s.pos, m.dir, step + 20, T.lu(SY.E_PUSH_WIDTH))) do
                local h = GetPtrHash(e)
                if not e.isGrid and T.validTarget(e) and not m.stunned[h] then
                    m.stunned[h] = true
                    if not m.ctx.hitE[h] then m.ctx.hitE[h] = true; T.hit(m.ctx, e) end
                    T.stun(e, D.E.dv.StunDuration)
                    T.knockback(e, s.pos, SY.E_STUN_KNOCK)
                    T.vfx("Syndra_E_upgrade_stun_tar", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Syndra_SyndraEMissile2_hit", 0.5)
                end
            end
            s.pos = s.pos + m.dir * step
            m.left = m.left - step
            T.moveVfx(s.fx, s.pos, m.dir)
            T.moveVfx(m.trail, s.pos, m.dir)
            if m.left <= 0 or not T.room():IsPositionInRoom(s.pos, 0) then T.vfxStop(m.trail); s.push = nil end
        elseif not s.held then
            s.left = s.left - 1
            if s.left <= 0 then SY.sphereEnd(T, s) end
        end
    end
end

-- Dark Sphere: the sphere forms at the point after 0.6 s, hitting what is within 210, and stays 6 s
function SY.darkSphere(T, ctx)
    local p, sp = SY.p(T), ctx.sp
    local at = T.room():GetClampedPosition(T.clamp(ctx.player.Position, ctx.point or ctx.aim or ctx.player.Position, sp.range), 10)
    T.vfx(SY.has(T, "Q1UpgradeThreshold") and "Syndra_Q_Lv5_aoe_gather" or "Syndra_Q_aoe_gather", { pos = at })
    T.play("sfx_Syndra_SyndraQSpell_buffactivate", 0.6)
    p.forming[#p.forming + 1] = { at = at, left = T.frames(SY.Q_DELAY), ctx = ctx }
end
function SY.formTick(T)
    local p = SY.p(T)
    for i = #p.forming, 1, -1 do
        local f = p.forming[i]
        f.left = f.left - 1
        if f.left <= 0 then
            table.remove(p.forming, i)
            T.vfx("Syndra_Q_aoe_explode", { pos = f.at })
            T.play("sfx_Syndra_SyndraQ_explode", 0.6)
            local any = false
            for _, e in ipairs(T.enemiesNear(f.at, T.lu(SY.Q_RADIUS))) do
                if not e.isGrid and T.validTarget(e) then any = true; T.hit(f.ctx, e) end
            end
            if any then T.play("sfx_Syndra_SyndraQ_hit", 0.5) end
            SY.sphere(T, f.at, D.Q.dv.SphereDuration)
        end
    end
end

-- Force of Will: she takes the nearest sphere or (non-boss) enemy around the point and holds it up to 5 s; the
-- recast throws it to a point: ThrowDamage within 210 and a 25% slow (60 Splinters: extra true damage). A sphere
-- lands as a fresh sphere; an enemy is held in stasis until it lands
function SY.grabTarget(T, at)
    local best, bd = nil, math.huge
    for _, s in ipairs(SY.p(T).spheres) do
        local d = s.pos:Distance(at)
        if not s.push and d <= T.lu(SY.W_GRAB) and d < bd then best, bd = { sphere = s }, d end
    end
    for _, e in ipairs(T.enemiesNear(at, T.lu(SY.W_GRAB))) do
        local d = e.Position:Distance(at)
        if not e.isGrid and T.validTarget(e) and not e:IsBoss() and d < bd then best, bd = { e = e }, d end
    end
    return best
end
function SY.grab(T, ctx)
    local p, sp, player = SY.p(T), ctx.sp, ctx.player
    local at = T.clamp(player.Position, ctx.point or ctx.aim or player.Position, sp.range)
    local g = SY.grabTarget(T, at)
    if not g then return end
    if g.sphere then g.sphere.held = true; g.sphere.left = T.frames(D.Q.dv.SphereDuration) end
    p.held = g
    g.fx = T.vfx("Syndra_W_tether", { model = true, track = SY.W_HOLD })
    if g.e then T.vfx("Syndra_W_heldTarget_buf_01", { follow = g.e, height = T.midHeight(g.e), track = SY.W_HOLD }) end
    T.play("sfx_Syndra_SyndraW_OnBuffActivate", 0.6)
    T.state().s.W.recast = { left = T.frames(SY.W_HOLD), text = "W", onExpire = function(T) SY.throw(T, player, T.mouse()) end }
end
function SY.heldTick(T, player)
    local g = SY.p(T).held
    if not g then return end
    local at = player.Position + Vector(0, -T.lu(60))
    if g.sphere then
        g.sphere.pos = at
        T.moveVfx(g.sphere.fx, at)
    elseif alive(g.e) then
        g.e.Position, g.e.Velocity = at + Vector(T.lu(40), 0), Vector(0, 0)
        if T.frame() % 10 == 0 then g.e:AddFreeze(EntityRef(player), 12) end
    else
        SY.p(T).held = nil
    end
end
function SY.throw(T, player, aim)
    local p = SY.p(T)
    local g = p.held
    if not g then return true end
    p.held = nil
    T.state().s.W.recast = nil
    T.vfxStop(g.fx)
    T.startCd("W")
    local sp, r = D.W, math.max(1, T.rank("W"))
    local to = T.room():GetClampedPosition(T.clamp(player.Position, aim or player.Position, SY.W_RANGE), 10)
    T.playAction("syndra_spell2_throw", 1, (to - player.Position):Normalized(), true)
    T.play("sfx_Syndra_SyndraWCast_missilelaunch", 0.6)
    T.vo("vo_Syndra_SyndraWCast_cast3D", 0.3)
    local from = g.sphere and g.sphere.pos or (g.e and g.e.Position) or player.Position
    local d = to - from
    p.flying = { from = from, to = to, g = g, dir = d:Length() > 1 and d:Normalized() or Vector(1, 0), left = d:Length(),
                 speed = T.perFrame(SY.W_SPEED), rank = r,
                 fx = g.sphere and g.sphere.fx or T.vfx("Syndra_W_fling_01", { pos = from, track = 2 }) }
    return true
end
function SY.flyTick(T, player)
    local p = SY.p(T)
    local f = p.flying
    if not f then return end
    local step = math.min(f.left, f.speed)
    f.from, f.left = f.from + f.dir * step, f.left - step
    T.moveVfx(f.fx, f.from, f.dir)
    if f.g.sphere then f.g.sphere.pos = f.from
    elseif alive(f.g.e) then f.g.e.Position, f.g.e.Velocity = f.from, Vector(0, 0) end
    if f.left > 0 then return end
    p.flying = nil
    local sp = D.W
    local up = SY.has(T, "WUpgradeThreshold")
    T.vfx(up and "Syndra_W_Lv5_aoe_explode" or "Syndra_W_aoe_explode", { pos = f.to })
    T.play(up and "sfx_Syndra_SyndraWCast_land_lvl5" or "sfx_Syndra_SyndraWCast_land", 0.6)
    local ctx = { player = player, sp = sp, rank = f.rank, key = "W", dir = f.dir }
    for _, e in ipairs(T.enemiesNear(f.to, T.lu(SY.W_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(sp, "ThrowDamage", f.rank), "magic")
            if up then T.damage(player, e, T.calc(sp, "PassiveBonusDamage", f.rank), "true") end
            T.slow(e, sp.dv.BaseSlow / 100, sp.dv.SlowDuration)
            T.vfx(up and "Syndra_W_Lv5_tar" or "Syndra_W_tar", { follow = e, height = T.midHeight(e) })
        end
    end
    if f.g.sphere then
        f.g.sphere.held, f.g.sphere.left = nil, T.frames(D.Q.dv.SphereDuration)
    else
        T.vfxStop(f.fx)
    end
end

-- Scatter the Weak: a 56 degree cone (84 from 80 Splinters, and a 70% slow) knocks enemies back 400; spheres in
-- it are pushed 950 and stun what they cross
function SY.scatter(T, ctx)
    local sp, player = ctx.sp, ctx.player
    local up = SY.has(T, "EUpgradeThreshold")
    local angle = up and sp.dv.UpgradedConeAngle or sp.dv.ConeAngle
    ctx.hitE = {}
    T.vfx(up and "Syndra_E_Cone_Max_Upgraded" or "Syndra_E_Cone", { pos = player.Position, dir = ctx.dir })
    T.play("sfx_Syndra_SyndraEMissile_missilelaunch", 0.6)
    for _, e in ipairs(T.inCone(player.Position, ctx.dir, sp.range, angle)) do
        if not e.isGrid and T.validTarget(e) then
            ctx.hitE[GetPtrHash(e)] = true
            T.hit(ctx, e)
            T.knockback(e, player.Position, SY.E_KNOCK)
            if up then T.slow(e, sp.dv.UpgradedSlowAmount, sp.dv.UpgradedSlowDuration) end
        end
    end
    local cosHalf = math.cos(math.rad(angle / 2))
    for _, s in ipairs(SY.p(T).spheres) do
        local rel = s.pos - player.Position
        local len = rel:Length()
        if not s.held and not s.push and len <= T.lu(sp.range) + 20 and (len < 1 or rel:Dot(ctx.dir) / len >= cosHalf) then
            local dir = len > 1 and rel * (1 / len) or ctx.dir
            s.push = { dir = dir, left = T.lu(SY.E_PUSH), speed = T.perFrame(SY.E_PUSH_SPEED), ctx = ctx, stunned = {},
                       trail = T.vfx(up and "Syndra_E_Lv5_pushedSphere_trail" or "Syndra_E_pushedSphere_trail", { pos = s.pos, dir = dir, track = 1 }) }
            s.left = T.frames(D.Q.dv.SphereDuration)
        end
    end
end

-- Unleashed Power: three new spheres plus the ones within 1010 (seven at most) fly at an enemy, DamageCalc each;
-- from 100 Splinters it is executed under 15% health. The new spheres stay for 6 s
function SY.unleash(T, ctx)
    local p, sp, player = SY.p(T), ctx.sp, ctx.player
    local t = ctx.target
    if not alive(t) then return end
    local from = {}
    for i = 1, sp.dv.MinSpheresToUse do
        local a = (i - 1) * 2 * math.pi / sp.dv.MinSpheresToUse
        local s = SY.sphere(T, player.Position + Vector(math.cos(a), math.sin(a)) * T.lu(90), D.Q.dv.SphereDuration)
        T.vfx("Syndra_R_sphereActivate", { pos = s.pos })
        from[#from + 1] = s.pos
    end
    for _, s in ipairs(p.spheres) do
        if #from >= sp.dv.MaxSpheresToUse then break end
        if not s.held and s.pos:Distance(player.Position) <= T.lu(SY.R_GRAB) then
            local fresh = false
            for _, f in ipairs(from) do if f.X == s.pos.X and f.Y == s.pos.Y then fresh = true end end
            if not fresh then from[#from + 1] = s.pos end
        end
    end
    local up = SY.has(T, "RUpgradeThreshold")
    T.play("sfx_Syndra_SyndraRSpell_OnMissileLaunch", 0.6)
    for i, pos in ipairs(from) do
        T.launch(ctx, { from = pos, target = t, speed = SY.R_MIS_SPEED + i * 60, vfx = "Syndra_R_mis", height = 70,
            onArrive = function(T, c, e)
                T.hit({ player = player, sp = sp, rank = ctx.rank, key = "R", dir = ctx.dir }, e)
                T.play("sfx_Syndra_SyndraRSpell_OnHit", 0.4)
                if up and alive(e) and e.HitPoints <= e.MaxHitPoints * sp.dv.UpgradeExecuteThreshold and not e:IsDead() then
                    T.vfx("Syndra_R_execute_tar", { follow = e, height = T.midHeight(e) })
                    e:TakeDamage(e.HitPoints + 1, 0, EntityRef(player), 0)
                end
            end })
    end
end

local kit = T.define("syndra", {
    base = { hp = 583, hpLvl = 100, regen = 6.5, regenLvl = 0.6, ad = 54, adLvl = 2.9, armor = 25, armorLvl = 4, mr = 30, mrLvl = 1.3, ms = 330, range = 550, as = 0.658, asLvl = 0.02, windupOffset = -0.1125 },
    mana = { 480, 40, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "syndra_idle1", run = "syndra_run", death = "syndra_death", runSpeed = 330,   -- no feet in the bins: base move speed
        spawn = "syndra_recall_winddown",   -- played in the recall arrival beam
        len = {
            passive_powerup = 2.2, syndra_attack1 = 2.23, syndra_attack2 = 2.53, syndra_channel = 2,
            syndra_channel_windup = 2, syndra_dance = 13.53, syndra_death = 4, syndra_idle1 = 2,
            syndra_idle2 = 4.5, syndra_idle3 = 5.87, syndra_idle4 = 5.67, syndra_joke = 6.6,
            syndra_laugh = 5, syndra_recall_loop = 1.03, syndra_recall_winddown = 1.03, syndra_recall_windup = 1.03,
            syndra_run = 1.9, syndra_run1 = 1.9, syndra_run2 = 1.9, syndra_spell1 = 1.53,
            syndra_spell2_pull = 1.2, syndra_spell2_throw = 1.03, syndra_spell3_cast = 1.13, syndra_spell3_start = 0.27,
            syndra_spell4_cast = 1.57, syndra_spell4_start = 0.27, syndra_taunt = 4.8,
        },
        impact = { syndra_attack1 = 10, syndra_attack2 = 10 },   -- castFrame
    },
    attack = {
        anims = { "syndra_attack1", "syndra_attack2" },
        snd = { "sfx_Syndra_SyndraBasicAttack", "sfx_Syndra_SyndraBasicAttack2" },
        missile = { vfx = "Syndra_BA_mis", speed = 1800 },
        hit = "Syndra_BA_tar", critHit = "Syndra_BA_Crit_tar",
    },
    greet = "vo_Syndra_Move2DStandard",
    killVo = "vo_Syndra_Laugh3DGeneral",
    -- Transcendent: Splinters of Wrath from two ability hits on an enemy (hooks.dealing, SY.mark) and from ranks;
    -- they upgrade her abilities (SY.thresholds)
    passive = {
        name = "Transcendent",
        dv = { MarkDuration = 4, Q1UpgradeThreshold = 40, WUpgradeThreshold = 60, EUpgradeThreshold = 80, RUpgradeThreshold = 100, CapstoneAPPerc = 0.15, MaxStackAmount = 120, StackPerSiege = 1, PassiveMarkCooldown = 8, PassiveStacksPerLevel = 5 },
        calc = {
            StacksPerProc = function(T, v, c) return T.breakpoints(1, 0, { { 11, 0, 1 }, { 18, 0, 1 } }) end,
            ManaPerProc = function(T, v, c) return T.breakpoints(20, 4, { { 7, 6, 0 }, { 11, 15, 0 }, { 16, 20, 0 } }) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Dark Sphere: a sphere forms at the point after 0.6 s and stays 6 s (SY.darkSphere, SY.formTick)
    Q = {
        name = "Dark Sphere", spell = "SyndraQ",
        kind = "circle",
        cd = 7, cost = { 40, 45, 50, 55, 60, 60 }, cast = 0, anim = "syndra_spell1", range = 800, radius = 210,
        chargeCd = "Recharge",
        vfx = { cast = "Syndra_Q_cas_01", hit = "Syndra_Q_tar" },
        snd = { hit = false },
        vo = "vo_Syndra_SyndraQ_cast3D", voChance = 0.3,
        dv = { Upgrade1MaxAmmo = 2, Upgrade2MaxAmmo = 3, SphereDuration = 6, BaseDamage = { 55, 90, 125, 160, 195, 230, 265 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.7 * T.ap() end,
            Recharge = function(T, v, c) return SY.qCd end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        fire = function(T, ctx) SY.darkSphere(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Force of Will: grab a sphere or an enemy, recast to throw it (SY.grab, SY.throw); the cooldown starts on the throw
    W = {
        name = "Force of Will", spell = "SyndraW",
        kind = "circle",
        cd = { 12, 12, 11, 10, 9, 8, 8 }, cost = { 60, 70, 80, 90, 100, 100 }, cast = 0.25, anim = "syndra_spell2_pull", range = 925, radius = 210,
        cdAfter = true,
        vfx = { cast = "Syndra_W_cas" },
        snd = { cast = "sfx_Syndra_SyndraW_cast", hit = false },
        dv = { BaseSlow = 25, SlowDuration = 1.5, BaseDamage = { 40, 70, 100, 130, 160, 190, 220 }, ExtraSpherePickupRadius = 450 },
        calc = {
            ThrowDamage = function(T, v, c) return v("BaseDamage") + 0.65 * T.ap() end,
            PassiveBonusDamage = function(T, v, c) return (c("ThrowDamage")) * ((0.12 + (0.02 * T.ap()) * (0.01))) end,
            TotalSlowAmount = function(T, v, c) return v("BaseSlow") end,
            TOOLTIPONLYPassiveBonusPercent = function(T, v, c) return (12 + 0.02 * T.ap()) * (0.01) end,
        },
        pct = { TOOLTIPONLYPassiveBonusPercent = true },
        canCast = function(T, ctx)
            if SY.p(T).held or SY.p(T).flying then return false end
            return SY.grabTarget(T, T.clamp(ctx.player.Position, ctx.point or ctx.aim or ctx.player.Position, ctx.sp.range)) ~= nil
        end,
        fire = function(T, ctx) SY.grab(T, ctx) end,
        recast = function(T, rc, player, aim) return SY.throw(T, player, aim) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Scatter the Weak: a cone that knocks enemies back and launches spheres to stun (SY.scatter, SY.sphereTick)
    E = {
        name = "Scatter the Weak", spell = "SyndraE",
        kind = "cone",
        cd = 15, cost = 50, cast = 0.25, anim = "syndra_spell3_start", range = 650, angle = 56,
        vfx = { cast = "Syndra_E_cas", hit = "Syndra_E_tar" },
        snd = { cast = "sfx_Syndra_SyndraE_OnCast", hit = "sfx_Syndra_SyndraEMissile_hit" },
        vo = "vo_Syndra_SyndraE_cast3D", voChance = 0.3,
        dv = { ConeAngle = 56, StunDuration = 1.25, UpgradedSlowDuration = 1.25, UpgradedSlowAmount = 0.7, UpgradedConeAngle = 84, BaseDamage = { 25, 60, 95, 130, 165, 200, 235 }, APRatio = 0.6 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        fire = function(T, ctx) SY.scatter(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Unleashed Power: every sphere at one enemy (SY.unleash); each rank also gives Dark Sphere 10 haste (hooks.haste)
    R = {
        name = "Unleashed Power", spell = "SyndraR",
        kind = "target",
        cd = { 120, 120, 100, 80, 60, 60, 60 }, cost = 100, cast = 0.25, anim = "syndra_spell4_start", range = 675,
        snd = { cast = "sfx_Syndra_SyndraR_OnCast", hit = false },
        vo = "vo_Syndra_SyndraR_cast3D", voChance = 0.8,
        dv = { DamagePerSphere = { 40, 80, 120, 160, 200, 240, 280 }, MaxSpheresToUse = 7, UpgradeExecuteThreshold = 0.15, QHastePerRank = 10, TOOLTIPONLYTotalQHaste = { 0, 10, 20, 30, 40, 50, 60 }, MinSpheresToUse = 3, APRatio = 0.2 },
        calc = {
            DamageCalc = function(T, v, c) return v("DamagePerSphere") + v("APRatio") * T.ap() end,
            MinDamageCalc = function(T, v, c) return (c("DamageCalc")) * (v("MinSpheresToUse")) end,
            MaxDamageCalc = function(T, v, c) return (c("DamageCalc")) * (v("MaxSpheresToUse")) end,
        },
        dmg = { calc = "DamageCalc", type = "magic" },
        fire = function(T, ctx) SY.unleash(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "earned" },   -- saved with the run (main.lua S.packKit)
        kept = function(T, p) p.lastSplinters = SY.splinters(T); SY.qCharges(T) end,   -- no upgrade show again
        reset = function(T, K)
            K.p = { earned = 0, marks = {}, cdUntil = {}, spheres = {}, forming = {} }
            D.Q.charges, D.Q.cd = nil, SY.qCd
        end,
        dealing = function(T, e, dmg, kind, isAuto) if not isAuto and kind ~= "true" then SY.mark(T, e) end end,
        ap = function(T)   -- 120 Splinters: 15% more ability power
            if SY.splinters(T) >= D.passive.dv.MaxStackAmount then return T.bonusAd() * D.passive.dv.CapstoneAPPerc end
        end,
        haste = function(T, k) if k == "Q" then return D.R.dv.QHastePerRank * T.rank("R") end end,
        tick = function(T, player)
            local p = SY.p(T)
            if T.frame() % 30 == 0 then SY.thresholds(T, p.lastSplinters or 0); p.lastSplinters = SY.splinters(T) end
            SY.formTick(T)
            SY.sphereTick(T, player)
            SY.heldTick(T, player)
            SY.flyTick(T, player)
        end,
        newRoom = function(T)
            local p = SY.p(T)
            for i = #p.spheres, 1, -1 do SY.sphereEnd(T, p.spheres[i], true) end
            p.held, p.flying, p.forming, p.marks = nil, nil, {}, {}
            T.state().s.W.recast = nil
        end,
    },
}) D = kit.def
