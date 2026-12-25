-- Kayn. Numbers from ../reference/league/kayn (scripts/champ_info.py kayn), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local KY = {}
KY.Q_DASH, KY.Q_SPEED = 350, 1400        -- Reaping Slash's dash (the wiki's 350 range; its speed isn't in the bins: a guess)
KY.W_ASS_DAMAGE = { 90, 90, 135, 180, 225, 270, 315 }   -- KaynAssW's own BaseDamage
KY.EJECT_SPEED = 1500                     -- League's push out of terrain when Shadow Step ends inside it (engine
                                         -- behaviour, not in Kayn's bins: a quick dash, a guess at its speed)
KY.R_DASH = 2000                         -- the leap into the target and out (its speed isn't in the bins: a guess)
KY.R_MARK = 3.15                         -- the wiki: enemies Kayn damaged in the last 3.15 s can be entered
KY.COMBAT = 3                            -- seconds after a hit given or taken that count as "in combat"
KY.BAR, KY.BUCKET = 500, 60              -- the Darkin Scythe's bar and an orb's worth of points (the wiki)
KY.TRANSFORM = 6                         -- the transformation: 6 s, untouchable, full health and mana after
KY.SWAP = { slayer = 4, assassin = 3.8 } -- the clips' SubmeshVisibilityEventData frames (120 and 114 at 30 fps)
KY.FORM_WAIT, KY.ORB_CUT = 240, 5        -- the other form: 4 minutes after the bar fills, 5 s sooner per orb of it
KY.SKIN = { slayer = "kayn_slayer", assassin = "kayn_assassin" }
KY.TAG = { slayer = "s", assassin = "a" }
KY.RANGED = {}                           -- enemy type.variant -> true once one fires a projectile ("ranged": blue orbs)

T.mod:AddCallback(ModCallbacks.MC_POST_PROJECTILE_INIT, function(_, pr)
    local t = pr.SpawnerType
    if t and t > 0 then KY.RANGED[t .. "." .. pr.SpawnerVariant] = true end
end)

function KY.tip(sp, text, rank, fmtF) return T.tipText({ tip = text, calc = sp.calc, dv = sp.dv, pct = sp.pct }, rank, fmtF) end
function KY.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end
function KY.form(T) return KY.p(T).form end
function KY.slayer(T) return KY.p(T).form == "slayer" end
function KY.assassin(T) return KY.p(T).form == "assassin" end
function KY.inCombat(T) return T.frame() - (KY.p(T).combatAt or -1e6) < T.frames(KY.COMBAT) end
function KY.blocked(pos)
    local room = T.room()
    if not room:IsPositionInRoom(pos, 0) then return true end
    local c = room:GetGridCollisionAtPos(pos)
    return c ~= GridCollisionClass.COLLISION_NONE and c ~= GridCollisionClass.COLLISION_PIT
end

-- The Darkin Scythe. Every hit on an enemy (and every kill) fills the scythe: 3 points from enemies that shoot
-- (blue, the Shadow Assassin's), 2 from the rest (red, Rhaast's); kills 7 / 6. All of it times 3 to 10.39 (League
-- grows it by game minutes; here by level). At 500 the side with more points can be taken at once (Ctrl+Q:
-- Rhaast, Ctrl+W: Shadow Assassin) and the other 4 minutes later, 5 s sooner for each of its orbs.
function KY.points(T, e, kill)
    local p = KY.p(T)
    if p.form or e.isGrid then return end
    local blue = KY.RANGED[e.Type .. "." .. e.Variant] == true
    local n = (blue and (kill and 7 or 3) or (kill and 6 or 2)) * T.byLevel(3, 10.39)
    local side = blue and "assassin" or "slayer"
    p.pts[side] = p.pts[side] + n
    p.bucket[side] = p.bucket[side] + n
    if p.bucket[side] >= KY.BUCKET then   -- an orb: it flies from the enemy to his scythe
        p.bucket[side] = p.bucket[side] - KY.BUCKET
        p.orbs[side] = p.orbs[side] + 1
        local key = blue and "Kayn_Primary_P_Assassin_mis" or "Kayn_Primary_P_Slayer_mis"
        p.flying[#p.flying + 1] = { from = e.Position, t = 0, side = side, fx = T.vfx(key, { pos = e.Position, height = 60 }) }
    end
    if not p.full and p.pts.slayer + p.pts.assassin >= KY.BAR then
        p.full = true
        local first = p.pts.slayer >= p.pts.assassin and "slayer" or "assassin"
        local other = first == "slayer" and "assassin" or "slayer"
        p.ready[first] = 0
        p.ready[other] = T.frame() + T.frames(math.max(0, KY.FORM_WAIT - KY.ORB_CUT * p.orbs[other]))
        T.play("sfx_Kayn_KaynPassiveUI_ready", 0.7)
    end
end
function KY.canForm(T, form)
    local r = KY.p(T).ready[form]
    return r ~= nil and T.frame() >= r and not KY.p(T).form
end
function KY.orbTick(T, player)
    local p = KY.p(T)
    for i = #p.flying, 1, -1 do
        local o = p.flying[i]
        o.t = o.t + 1
        local k = o.t / T.frames(1)   -- mTravelTime 1
        T.moveVfx(o.fx, o.from + (player.Position - o.from) * math.min(1, k))
        if k >= 1 then
            T.vfxStop(o.fx)
            table.remove(p.flying, i)
            T.play(o.side == "assassin" and "sfx_Kayn_KaynPassiveAbsorbMissileAssassin_hit" or "sfx_Kayn_KaynPassiveAbsorbMissileSlayer_hit", 0.5)
            T.play("sfx_Kayn_KaynPassiveUI_absorb", 0.4)
        end
    end
    if p.full and not p.form and not p.changing then   -- the other form coming free
        for _, f in ipairs({ "slayer", "assassin" }) do
            if p.ready[f] > 0 and T.frame() == p.ready[f] then T.play("sfx_Kayn_KaynPassiveUI_ready", 0.6) end
        end
    end
end
-- the transformation: 6 s untouchable in the clip; the model changes at the clip's own frame
function KY.transform(T, form)
    local p, player = KY.p(T), T.player()
    if not KY.canForm(T, form) or T.locked() or p.inside then
        T.play("sfx_Kayn_KaynPassiveUI_error", 0.6)
        return false
    end
    p.changing = form
    KY.endWalk(T)
    T.stopMoving()
    T.play(form == "slayer" and "sfx_Kayn_KaynPassive_Transform_Slayer_cast" or "sfx_Kayn_KaynPassive_Transform_Assassin_cast", 0.9)
    T.vo(form == "slayer" and "vo_Kayn_Spell3DPCastRhaast" or "vo_Kayn_Spell3DPCastAssassin", 1)
    T.channel({ key = "P", seconds = KY.TRANSFORM, lock = true, once = true,
        anim = form == "slayer" and "kayn_transform_slayer" or "kayn_transform_assassin",
        onTick = function(T, ch)
            if not p.form and ch.total - ch.left >= T.frames(KY.SWAP[form]) then KY.setForm(T, form) end
        end,
        onEnd = function(T, ch)
            p.changing = nil
            KY.setForm(T, form)
            T.heal(T.player(), T.maxHp(T.player()))
            T.restoreMana(1e6)
            T.play("sfx_Kayn_KaynPassive_TransformedGlobal_cast", 0.6)
        end })
    return true
end
function KY.setForm(T, form)
    local p = KY.p(T)
    if p.form == form then return end
    p.form = form
    if form == "assassin" then   -- Blade's Reach: farther, and his shadow throws it (no cast time)
        D.W.range, D.W.cast, D.W.anim = D.W.dv.AssRange, 0, "kayn_spell2_assassin_cast"
        D.R.range = D.R.dv.AssassinCastRange
    else
        D.W.anim = "kayn_spell2_slayer"
    end
    T.recache()
end
function KY.resetSpecs()
    D.W.range, D.W.cast, D.W.anim, D.R.range = 700, 0.55, "kayn_spell2", D.R.dv.BaseCastRange
end

-- Rhaast heals a share of his abilities' physical damage; the Shadow Assassin's first 3 s in a fight (after 8 s out
-- of it) add 20-40% of his damage as magic damage
function KY.ampPct(T) return (D.passive.dv.PAmpPercentBaseAss + D.passive.dv.PAmpPercentPerLvlAss * T.level()) / 100 end
function KY.combat(T)
    local p = KY.p(T)
    local now = T.frame()
    if KY.assassin(T) and now - (p.combatAt or -1e6) > T.frames(D.passive.dv.PAmpCooldownAss) then
        p.amp = now + T.frames(D.passive.dv.PAmpDurationAss)
        T.vfx("Kayn_Assassin_P_buf", { model = true, track = D.passive.dv.PAmpDurationAss })
        T.play("sfx_Kayn_KaynPassiveAssMarker_OnBuffActivate", 0.6)
    end
    p.combatAt = now
end

-- Reaping Slash: a dash (enemies passed through take TotalDamage), then a sweep around him (AoERadius) for the same;
-- monsters take FlatBonusDmgToMonsters more. Rhaast's hits are DarkinFlatDamage plus a share of max health.
function KY.qDamage(T, player, e, rank)
    local dv = D.Q.dv
    local mon = not T.isChampion(e)
    if KY.slayer(T) then
        T.damage(player, e, T.calc(D.Q, "DarkinFlatDamage", rank) + (mon and dv.FlatBonusDmgToMonsters or 0), "physical", true)
        T.maxHpDamage(player, e, T.calc(D.Q, "DarkinPercentDamage", rank), "physical", T.val(dv.MaxDmgToMonsters, rank))
    else
        T.damage(player, e, T.calc(D.Q, "TotalDamage", rank) + (mon and dv.FlatBonusDmgToMonsters or 0), "physical", true)
    end
end
function KY.slash(T, ctx)
    local player = ctx.player
    local r = ctx.rank
    local to = T.room():GetClampedPosition(ctx.point or (player.Position + ctx.dir * T.lu(KY.Q_DASH)), 10)
    local tag = KY.assassin(T) and "Kayn_Assassin_" or "Kayn_Primary_"
    T.vo("vo_Kayn_KaynQ_cast3D", 0.4)
    T.play("sfx_Kayn_KaynQ_OnCast", 0.7)
    T.playAction("kayn_spell1_dash", 1, ctx.dir, false)
    T.vfx(tag .. "Q1", { model = true })
    ctx.hits = {}
    local spec = { snd = { hit = false }, onHit = function(T, c, e)
        if not T.validTarget(e) then return end
        KY.qDamage(T, player, e, r)
        T.vfx("Kayn_Primary_Q1_Tar", { follow = e, height = T.midHeight(e) })
        T.play("sfx_Kayn_KaynQ_Slide_hit", 0.6)
    end }
    T.dash(ctx, to, KY.Q_SPEED, { hitPath = true, width = D.Q.width, spec = spec, onEnd = function(T, c, at)
        T.playAction("kayn_spell1_circle", 1, ctx.dir, true)
        T.vfx(tag .. "Q2", { model = true })
        T.play("sfx_Kayn_KaynQ_spin", 0.7)
        for _, e in ipairs(T.enemiesNear(at, T.lu(D.Q.dv.AoERadius))) do
            if not e.isGrid and T.validTarget(e) then
                KY.qDamage(T, player, e, r)
                T.vfx("Kayn_Primary_Q2_Tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Kayn_KaynQ_hit", 0.5)
            end
        end
    end })
end

-- Blade's Reach: after the wind-up, a 700-unit sweep ahead: TotalDamage and a 90% slow fading over SlowDuration
-- (as three steps); Rhaast's knocks up for KnockupDuration. The Shadow Assassin's reaches 900 and his shadow throws
-- it from where he stood, so he isn't held in place.
function KY.reach(T, ctx)
    local p, player = KY.p(T), ctx.player
    local form = p.form
    if form == "assassin" then
        T.play("sfx_Kayn_KaynAssW_OnCast", 0.7)
        T.vo("vo_Kayn_KaynAssW_cast3D", 0.4)
        T.vfx("Kayn_Assassin_W_clone", { pos = player.Position, dir = ctx.dir })
        p.sweeps[#p.sweeps + 1] = { from = player.Position, dir = ctx.dir, rank = ctx.rank, left = T.frames(0.55), form = form }
        return
    end
    KY.sweep(T, player, player.Position, ctx.dir, ctx.rank, form)
end
function KY.sweep(T, player, from, dir, rank, form)
    local tag = form == "slayer" and "Kayn_Slayer_" or form == "assassin" and "Kayn_Assassin_" or "Kayn_Primary_"
    local dv = D.W.dv
    local len = form == "assassin" and dv.AssRange or 700
    T.vfx(tag .. "W_hit", { pos = from + dir * T.lu(len / 2), dir = dir })
    local hit = false
    for _, e in ipairs(T.inLine(from, dir, T.lu(len), T.lu(D.W.width))) do
        if not e.isGrid and T.validTarget(e) then
            local dmg = form == "assassin" and (KY.W_ASS_DAMAGE[rank + 1] or 90) + 1.1 * T.bonusAd() or T.calc(D.W, "TotalDamage", rank)
            T.damage(player, e, dmg, "physical", true)
            T.vfx(tag .. "W_tar", { follow = e, height = T.midHeight(e) })
            if form == "slayer" then T.knockUp(e, dv.KnockupDuration) end
            T.slow(e, -dv.SlowIntensity, dv.SlowDuration / 3)
            KY.p(T).fades[#KY.p(T).fades + 1] = { e = e, step = 1, left = T.frames(dv.SlowDuration / 3) }
            hit = true
        end
    end
    if hit then T.play(form == "slayer" and "sfx_Kayn_KaynW_tar_S" or form == "assassin" and "sfx_Kayn_KaynW_tar_A" or "sfx_Kayn_KaynW_tar_B", 0.7) end
end
function KY.reachTick(T, player)
    local p = KY.p(T)
    for i = #p.sweeps, 1, -1 do
        local s = p.sweeps[i]
        s.left = s.left - 1
        if s.left <= 0 then table.remove(p.sweeps, i); KY.sweep(T, player, s.from, s.dir, s.rank, s.form) end
    end
    local dv = D.W.dv
    for i = #p.fades, 1, -1 do   -- the slow fades: 90%, then 60%, then 30%
        local f = p.fades[i]
        f.left = f.left - 1
        if f.left <= 0 then
            f.step = f.step + 1
            if f.step > 3 or not alive(f.e) then table.remove(p.fades, i)
            else
                T.slow(f.e, -dv.SlowIntensity * (4 - f.step) / 3, dv.SlowDuration / 3)
                f.left = T.frames(dv.SlowDuration / 3)
            end
        end
    end
end

-- Shadow Step: WallWalkDuration through anything (rocks, and out past the room's walls: Ryan) with MS bonus move speed; the first time he enters one he
-- heals TotalHealing (the Shadow Assassin's speed rises to AssMS inside). In a fight (a hit given or taken in the last
-- 3 s) it lasts at most MaxInCombatTime more, and LingerTime out of terrain ends it; an attack ends it too.
function KY.step(T, ctx)
    local p, player = KY.p(T), ctx.player
    local r = ctx.rank
    KY.endWalk(T)
    local sec = T.val(D.E.dv.WallWalkDuration, r)
    p.walk = { left = T.frames(sec), rank = r, out = 0, healed = false,
        fx = T.vfx(KY.slayer(T) and "Kayn_Slayer_E_Buf" or "Kayn_Primary_E_Buf", { model = true, track = sec }) }
    T.vfx(KY.slayer(T) and "Kayn_Slayer_E_Cas" or "Kayn_Primary_E_cas", { model = true })
    T.vo("vo_Kayn_KaynE_cast3D", 0.4)
    T.play("sfx_Kayn_KaynE_OnCast", 0.7)
    T.play("sfx_Kayn_KaynE_OnBuffActivate", 0.6)
    T.buff("shadowStep", { ms = D.E.dv.MS / 100, seconds = sec })
    player.GridCollisionClass = EntityGridCollisionClass.GRIDCOLL_NONE
    if KY.assassin(T) then T.state().s.E.cd = T.frames(D.E.dv.AssassinCDReduction) end
end
function KY.endWalk(T)
    local p, player = KY.p(T), T.player()
    local w = p.walk
    if not w then return end
    p.walk = nil
    T.vfxStop(w.fx)
    T.endBuff("shadowStep")
    T.endBuff("shadowStepIn")
    T.play("sfx_Kayn_KaynE_OnBuffDeactivate", 0.6)
    local ds = T.state().dash
    if ds then ds.grid = EntityGridCollisionClass.GRIDCOLL_GROUND end
    player.GridCollisionClass = EntityGridCollisionClass.GRIDCOLL_GROUND
    -- out in a rock or past the room's walls (Shadow Step goes through anything): League pushes him out of the terrain
    -- to the nearest open ground in a quick dash (Ryan chose League's push-out, 2026-12-13; a snap looked like a
    -- teleport, a walk was slower than League)
    if KY.blocked(player.Position) then
        local room = T.room()
        local to = room:FindFreeTilePosition(room:GetClampedPosition(player.Position, 0), 0)
        player.GridCollisionClass = EntityGridCollisionClass.GRIDCOLL_NONE
        T.dash({ player = player, dir = Vector(0, 1) }, to, KY.EJECT_SPEED, {
            gridDuring = EntityGridCollisionClass.GRIDCOLL_NONE,
            onEnd = function(T, c, at) player.GridCollisionClass = EntityGridCollisionClass.GRIDCOLL_GROUND end })
    end
end
function KY.walkTick(T, player)
    local p = KY.p(T)
    local w = p.walk
    if not w then return end
    w.left = w.left - 1
    local inside = KY.blocked(player.Position)
    if inside and not w.healed then
        w.healed = true
        T.heal(player, T.calc(D.E, "TotalHealing", w.rank))
        T.vfx("Kayn_Primary_E_Buf_Chest", { model = true })
        if KY.assassin(T) then T.buff("shadowStepIn", { ms = (D.E.dv.AssMS - D.E.dv.MS) / 100, seconds = w.left / T.FPS }) end
    end
    if KY.inCombat(T) then
        local cap = T.frames(D.E.dv.MaxInCombatTime)
        if w.left > cap then w.left = cap end
        w.out = inside and 0 or w.out + 1
        if w.out >= T.frames(D.E.dv.LingerTime) then w.left = 0 end
    end
    if not T.dashing() then player.GridCollisionClass = EntityGridCollisionClass.GRIDCOLL_NONE end
    if w.left <= 0 then KY.endWalk(T) end
end

-- Umbral Trespass: into an enemy he damaged in the last 3.15 s; inside it he can't be touched for up to InfestDuration
-- and bursts out (recast after MinimumInfestTime, toward the cursor, JumpOutDistance) for Damage. Rhaast's deals
-- SlayerDamage of its max health and heals SlayerHealPercent of it; the Shadow Assassin's reaches farther and the
-- burst out renews his passive.
function KY.marked(T, e) return e and not e.isGrid and T.frame() - (KY.p(T).hitAt[GetPtrHash(e)] or -1e6) <= T.frames(KY.R_MARK) end
function KY.trespass(T, ctx)
    local p, player = KY.p(T), ctx.player
    local e = ctx.target
    local form = p.form
    KY.endWalk(T)
    T.vo("vo_Kayn_KaynR_cast3D", 0.6)
    T.play("sfx_Kayn_KaynR_Self_cast", 0.8)
    T.vfx(form == "slayer" and "Kayn_Slayer_R_cas" or "Kayn_Primary_R_cas", { model = true })
    T.playAction("kayn_spell4_air", 1, ctx.dir, false)
    T.dash(ctx, e.Position, KY.R_DASH, { target = e, onEnd = function(T, c, at)
        if not alive(e) then return end
        p.inside = { e = e, rank = ctx.rank, t = 0, form = form,
            fx = T.vfx(form == "slayer" and "Kayn_Slayer_R_tar_enemy" or form == "assassin" and "Kayn_Assassin_R_tar_enemy" or "Kayn_Primary_R_tar_enemy",
                { follow = e, height = T.midHeight(e), track = T.val(D.R.dv.InfestDuration, ctx.rank) }) }
        T.play("sfx_Kayn_KaynR_Enemy_cast", 0.7)
        T.play("sfx_Kayn_KaynRHost_OnBuffActivate", 0.6)
        T.state().s.R.recast = { left = T.frames(T.val(D.R.dv.InfestDuration, ctx.rank)), text = "R", onExpire = function(T) KY.burst(T, nil) end }
    end })
end
function KY.burst(T, aim)
    local p, player = KY.p(T), T.player()
    local ins = p.inside
    if not ins then return end
    p.inside = nil
    T.state().s.R.recast = nil
    T.vfxStop(ins.fx)
    player.EntityCollisionClass = EntityCollisionClass.ENTCOLL_ALL
    local e = ins.e
    local from = alive(e) and e.Position or player.Position
    local dir = aim and (aim - from) or Vector(0, 1)
    if dir:Length() < 1 then dir = Vector(0, 1) end
    dir = dir:Normalized()
    local out = ins.form == "assassin" and D.R.dv.AssassinJumpOutDistance or D.R.dv.JumpOutDistance
    local to = T.room():FindFreeTilePosition(T.room():GetClampedPosition(from + dir * T.lu(out), 20), 0)
    player.Position = from
    T.play("sfx_Kayn_KaynRExitCeremony_Self_buffdeactivate", 0.8)
    if alive(e) then
        if ins.form == "slayer" then
            local dealt = T.maxHpDamage(player, e, T.calc(D.R, "SlayerDamage", ins.rank), "physical")
            T.heal(player, dealt * D.R.dv.SlayerHealPercent)
            T.vfx("Kayn_Slayer_R_tar_exit", { follow = e, height = T.midHeight(e) })
        else
            T.damage(player, e, T.calc(D.R, "Damage", ins.rank), "physical", true)
            T.vfx("Kayn_Primary_R_tar_exit", { follow = e, height = T.midHeight(e) })
        end
        T.play("sfx_Kayn_KaynRExitCeremony_Enemy_buffdeactivate", 0.7)
        if not alive(e) then T.vo("vo_Kayn_InfestKill3D_cast", 0.8) end
    end
    if ins.form == "assassin" then KY.p(T).combatAt = -1e6; KY.combat(T) end   -- emerging renews his passive
    T.playAction("kayn_spell4_hit", 1, dir, true)
    T.dash({ player = player, dir = dir, rank = ins.rank, key = "R", sp = D.R }, to, KY.R_DASH)
    T.startCd("R")
end
function KY.recastR(T, rc, player, aim)
    local ins = KY.p(T).inside
    if not ins or ins.t < T.frames(D.R.dv.MinimumInfestTime) then return false end
    KY.burst(T, aim)
    return true
end
function KY.insideTick(T, player)
    local ins = KY.p(T).inside
    if not ins then return end
    ins.t = ins.t + 1
    if not alive(ins.e) then KY.burst(T, nil); return end
    player.Position = ins.e.Position
    player.Velocity = Vector(0, 0)
    player.EntityCollisionClass = EntityCollisionClass.ENTCOLL_NONE
end

local kit = T.define("kayn", {
    base = { hp = 655, hpLvl = 103, regen = 8, regenLvl = 0.75, ad = 68, adLvl = 3.3, armor = 38, armorLvl = 4.5, mr = 32, mrLvl = 2.05, ms = 340, range = 175, as = 0.669, asLvl = 0.027, windupOffset = -0.1 },
    mana = { 410, 50, 2.3, 0.19 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "kayn_idle1_loop", run = "kayn_run", death = "kayn_death", runSpeed = 507,   -- the run clip's own speed (feet) x skin scale (the forms': 451, Rhaast's feet unmeasurable)
        spawn = "kayn_recall_leadout",   -- played in the recall arrival beam
        len = {
            kayn_attack1 = 2.67, kayn_attack2 = 2.67, kayn_attack3 = 2.67, kayn_channel = 1.03,
            kayn_channel_windup = 1.37, kayn_crit = 2.67, kayn_dance = 5.13, kayn_death = 3,
            kayn_eye_cycle = 4.37, kayn_idle1_assassin = 1.9, kayn_idle1_in = 4, kayn_idle1_in2 = 2,
            kayn_idle1_in_assassin = 3.67, kayn_idle1_in_slayer = 5.13, kayn_idle1_loop = 1.53, kayn_idle1_slayer = 2.7,
            kayn_idle2 = 5.97, kayn_idle2_assassin = 3.37, kayn_idle3_assassin = 4.43, kayn_joke_in = 1.47,
            kayn_joke_loop = 3.13, kayn_laugh = 2.83, kayn_laugh_to_idle = 0.8, kayn_recall = 8.67,
            kayn_recall_assassin = 3.57, kayn_recall_leadout = 3.57, kayn_recall_slayer = 3.57, kayn_run = 1.23,
            kayn_run_assassin = 1.1, kayn_run_slayer = 1.17, kayn_spell1_circle = 0.7, kayn_spell1_dash = 0.53,
            kayn_spell1_exit_to_run = 0.37, kayn_spell1_stop = 0.33, kayn_spell2 = 1.17, kayn_spell2_assassin_cast = 0.7,
            kayn_spell2_idle = 3.07, kayn_spell2_into_run = 0.8, kayn_spell2_slayer = 0.77, kayn_spell2_slayer_idle = 1.37,
            kayn_spell2_slayer_run = 1.03, kayn_spell3_idle = 1.03, kayn_spell3_run = 1.03, kayn_spell3_run_in = 1.53,
            kayn_spell4_air = 0.83, kayn_spell4_hit = 0.53, kayn_taunt_loop = 1.57, kayn_taunt_start = 3.67,
            kayn_transform_assassin = 6.03, kayn_transform_slayer = 6.03,
        },
        impact = { kayn_attack1 = 11.5, kayn_attack2 = 11.5, kayn_attack3 = 11.5, kayn_crit = 13 },   -- castFrame
    },
    attack = {
        anims = { "kayn_attack1", "kayn_attack2", "kayn_attack3" }, crit = "kayn_crit",
        snd = { "sfx_Kayn_KaynBasicAttack", "sfx_Kayn_KaynBasicAttack2", "sfx_Kayn_KaynBasicAttack3" },
        hit = "Kayn_Primary_BA1_tar", critHit = "Kayn_Primary_CRIT_tar",
    },
    greet = "vo_Kayn_Move2DFirst",
    killVo = "vo_Kayn_Kill3DGeneral",
    -- The Darkin Scythe: KY.points (orbs: KY.orbTick), the choice by Ctrl+Q / Ctrl+W (hooks.rankKey -> KY.transform),
    -- Rhaast's healing and the Shadow Assassin's opening burst (hooks.dealing). The forms are their own models
    -- (champ_info FORM_SUBMESHES) drawn in his pose (hooks.skin).
    passive = {
        name = "The Darkin Scythe",
        dv = { TransformationVariable = 0.6, PAmpCooldownAss = 8, PAmpDurationAss = 3, PAmpPercentBaseAss = 18.823, PAmpPercentPerLvlAss = 1.1777, BonusHealRatio = 5e-05, SlayerHealing = 0.25, PassiveSecondFormDelayTooltip = 4, KaynAssMinValue = 0.2, KaynAssMaxValue = 0.4 },
        calc = {
            KaynSlayerHealing = function(T, v, c) return v("SlayerHealing") + v("BonusHealRatio") * T.bonusHp() end,
        },
        pct = { KaynSlayerHealing = true },
        icon = function(T) local f = KY.form(T); return f and ("icon_p" .. KY.TAG[f]) or "icon_passive" end,
        ready = function(T) return KY.canForm(T, "slayer") or KY.canForm(T, "assassin") end,
        text = function(T)
            local p = KY.p(T)
            if p.form then return "" end
            if not p.full then return math.floor(100 * (p.pts.slayer + p.pts.assassin) / KY.BAR) .. "%" end
            local s = (KY.canForm(T, "slayer") and "Q" or "") .. (KY.canForm(T, "assassin") and "W" or "")
            return s ~= "" and ("^" .. s) or ""
        end,
        tip = function(T, fmtF)
            local f = KY.form(T)
            if f == "slayer" then return "Rhaast: Kayn heals for " .. fmtF(100 * T.calc(D.passive, "KaynSlayerHealing", 1)) .. "% of the physical damage his Abilities deal." end
            if f == "assassin" then return "Shadow Assassin: for the first " .. D.passive.dv.PAmpDurationAss .. " seconds of a fight (after " .. D.passive.dv.PAmpCooldownAss .. " seconds out of one), Kayn deals " .. fmtF(100 * KY.ampPct(T)) .. "% bonus damage." end
            return "Kayn fights Rhaast for control of the scythe. Hitting enemies fills it: those that shoot feed the Shadow Assassin, the rest feed Rhaast. When it's full, the stronger side can be taken at once (Ctrl+Q: Rhaast, Ctrl+W: Shadow Assassin) and the other " .. KY.FORM_WAIT / 60 .. " minutes later (sooner for each of its orbs). Transforming takes " .. KY.TRANSFORM .. " seconds, during which Kayn can't be harmed, and restores his health and mana.\n\nRhaast heals for part of his Abilities' damage; the Shadow Assassin deals bonus damage when a fight begins and reaches farther."
        end,
    },
    -- Reaping Slash: KY.slash
    Q = {
        name = "Reaping Slash", spell = "KaynQ",
        kind = "custom",
        cd = { 7.5, 7, 6.5, 6, 5.5, 5, 4.5 }, cost = 40, cast = 0.15, anim = "kayn_spell1_dash", range = KY.Q_DASH, width = 100,
        snd = { cast = false, hit = false },
        dv = { SlayerBaseMaxHPDamage = 6, SlayerMaxHPPer100BAD = 3.5, SlayerMaxHPPer100BADTOOLTIPONLY = 0.035, BonusADRatio = 0.85, BaseDamage = { 75, 75, 105, 135, 165, 195, 195 }, SlayTADRatio = 0.65, MaxDmgToMonsters = { 175, 200, 250, 300, 350, 400, 0 }, FlatBonusDmgToMonsters = 40, AoERadius = 300, Effect1Amount = { 75, 75, 105, 135, 165, 195, 195 }, Effect2Amount = 0.65, Effect3Amount = 5, Effect4Amount = 3.5, Effect5Amount = { 175, 200, 250, 300, 350, 400, 0 }, Effect6Amount = 40, Effect7Amount = 300 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("BonusADRatio") * T.bonusAd() end,
            DarkinPercentDamage = function(T, v, c) return (v("SlayerBaseMaxHPDamage") + v("SlayerMaxHPPer100BADTOOLTIPONLY") * T.bonusAd()) * (0.01) end,
            DarkinFlatDamage = function(T, v, c) return 0.65 * T.totalAd() end,
        },
        pct = { DarkinPercentDamage = true },
        fire = function(T, ctx) KY.slash(T, ctx) end,
        tip = function(T, rank, fmtF)
            if KY.slayer(T) then return KY.tip(D.Q, "Kayn dashes, then sweeps his scythe. Each hits for {DarkinFlatDamage} physical damage plus {DarkinPercentDamage} of the enemy's max Health ({MaxDmgToMonsters} at most to monsters, which take {FlatBonusDmgToMonsters} more).", rank, fmtF) end
            return KY.tip(D.Q, "Kayn dashes, then sweeps his scythe. Each hits for {TotalDamage} physical damage ({FlatBonusDmgToMonsters} more to monsters).", rank, fmtF)
        end,
    },
    -- Blade's Reach: KY.reach / KY.sweep (the Shadow Assassin's: KY.reachTick)
    W = {
        name = "Blade's Reach", spell = "KaynW",
        kind = "custom",
        cd = { 13, 13, 12, 11, 10, 9, 9 }, cost = { 40, 45, 50, 55, 60, 65 }, cast = 0.55, anim = "kayn_spell2", range = 700, width = 175,
        snd = { cast = "sfx_Kayn_KaynW_OnCast", hit = false }, vo = "vo_Kayn_KaynW_cast3D", voChance = 0.4,
        dv = { BaseDamage = { 85, 85, 130, 175, 220, 265, 265 }, KnockupDuration = 1, SlowIntensity = -0.9, BoxWidth = 160, SlowDuration = 1.5, AssRange = 900, Effect1Amount = { 85, 85, 130, 175, 220, 265, 265 }, Effect2Amount = 1, Effect3Amount = -0.9, Effect4Amount = 160, Effect5Amount = 1.5, Effect6Amount = 900 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 1.1 * T.bonusAd() end,
        },
        fire = function(T, ctx) KY.reach(T, ctx) end,
        tip = function(T, rank, fmtF)
            if KY.slayer(T) then return KY.tip(D.W, "Kayn sweeps upward, dealing {TotalDamage} physical damage, Knocking Up for {KnockupDuration} second and Slowing by 90% (fading over {SlowDuration} seconds).", rank, fmtF) end
            if KY.assassin(T) then return KY.tip(D.W, "Kayn's living shadow sweeps " .. D.W.dv.AssRange .. "League's tooltip text (taken out of the history)", rank, fmtF) end
            return KY.tip(D.W, "League's tooltip text (taken out of the history)", rank, fmtF)
        end,
    },
    -- Shadow Step: KY.step, KY.walkTick
    E = {
        name = "Shadow Step", spell = "KaynE",
        kind = "self",
        cd = { 21, 21, 19, 17, 15, 13, 11 }, cost = 90, anim = "kayn_spell3_run_in",
        snd = { cast = false, hit = false },
        dv = { AssassinCDReduction = 10, AssMS = 70, MS = 40, WallWalkDuration = { 7, 7, 7.5, 8, 8.5, 9, 9.5 }, LingerTime = 1.5, WarningParticleRange = 1250, MaxInCombatTime = 1.5, HealAmount = { 80, 90, 100, 110, 120, 130, 140 }, HealBADRatio = 0.45, Effect1Amount = 40, Effect2Amount = { 7, 7, 7.5, 8, 8.5, 9, 9.5 }, Effect3Amount = 1.5, Effect4Amount = 1250, Effect5Amount = 70, Effect6Amount = 1.5, Effect7Amount = { 80, 90, 100, 110, 120, 130, 140 }, Effect8Amount = 0.45 },
        calc = {
            TotalHealing = function(T, v, c) return v("HealAmount") + 0.45 * T.bonusAd() end,
        },
        fire = function(T, ctx) KY.step(T, ctx) end,
        tip = "Kayn gains {MS}% Move Speed and walks through terrain for {WallWalkDuration} seconds. The first time he enters terrain he restores {TotalHealing} Health.\n\nIn a fight it lasts at most {MaxInCombatTime} more seconds, and ends after {LingerTime} seconds out of terrain. Attacking ends it.\n\nShadow Assassin: {AssassinCDReduction} second cooldown, and {AssMS}% Move Speed inside terrain.",
    },
    -- Umbral Trespass: KY.trespass, the burst out KY.recastR / KY.burst
    R = {
        name = "Umbral Trespass", spell = "KaynR",
        kind = "target",
        cd = { 120, 120, 100, 80, 0, 0, 0 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.1, range = 550, cdAfter = true,
        snd = { cast = false, hit = false },
        dv = { BaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, MinimumInfestTime = 0.5, InfestDuration = 2.5, JumpOutDistance = 300, SlayerMaxHPBaseDamage = 0.15, SlayerMaxHPDamagerPer100AD = 0.001, SlayerHealPercent = 0.75, AssassinCastRange = 750, BaseCastRange = 550, AssassinJumpOutDistance = 500, AssCastRange = 750, Effect2Amount = 0.5, Effect4Amount = 2.5, Effect5Amount = 300, Effect9Amount = 750, Effect10Amount = 550 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 1.5 * T.bonusAd() end,
            SlayerDamage = function(T, v, c) return v("SlayerMaxHPBaseDamage") + v("SlayerMaxHPDamagerPer100AD") * T.bonusAd() end,
        },
        pct = { SlayerDamage = true },
        canCast = function(T, ctx) return KY.marked(T, ctx.target) end,
        fire = function(T, ctx) KY.trespass(T, ctx) end,
        recast = function(T, rc, player, aim) return KY.recastR(T, rc, player, aim) end,
        tip = function(T, rank, fmtF)
            local t = "Kayn enters an enemy he damaged in the last " .. KY.R_MARK .. " seconds and can't be harmed for up to {InfestDuration} seconds. Recast (after {MinimumInfestTime} seconds) to burst out toward the cursor, "
            if KY.slayer(T) then return KY.tip(D.R, t .. "dealing {SlayerDamage} of its max Health as physical damage and healing for " .. fmtF(100 * D.R.dv.SlayerHealPercent) .. "% of it.", rank, fmtF) end
            return KY.tip(D.R, t .. "dealing {Damage} physical damage." .. (KY.assassin(T) and " Bursting out renews The Darkin Scythe's bonus damage." or ""), rank, fmtF)
        end,
    },
    hooks = {
        keep = { "pts", "bucket", "orbs", "full", "form", "readyIn" },   -- saved with the run (main.lua S.packKit)
        keeping = function(T, p)   -- frames left until each form is free (the frame counter may restart)
            p.readyIn = {}
            for f, at in pairs(p.ready) do p.readyIn[f] = math.max(0, at - T.frame()) end
        end,
        kept = function(T, p)
            for f, left in pairs(p.readyIn or {}) do p.ready[f] = left > 0 and T.frame() + left or 0 end
            local form = p.form
            p.form = nil
            if form then KY.setForm(T, form) end
        end,
        reset = function(T, K)
            K.p = { pts = { slayer = 0, assassin = 0 }, bucket = { slayer = 0, assassin = 0 }, orbs = { slayer = 0, assassin = 0 },
                    ready = {}, flying = {}, sweeps = {}, fades = {}, hitAt = {} }
            KY.resetSpecs()
        end,
        skin = function(T) local f = KY.form(T); return f and KY.SKIN[f] end,
        icon = function(T, k)
            local f = KY.form(T)
            local s = T.state().s
            if k == "R" and KY.p(T).inside then return "icon_r2" .. (f and KY.TAG[f] or "") end
            if f and not (k == "R" and f == "assassin") then return "icon_" .. k:lower() .. KY.TAG[f] end
        end,
        slotText = function(T, k)
            if k == "Q" and KY.canForm(T, "slayer") then return "RH" end
            if k == "W" and KY.canForm(T, "assassin") then return "SA" end
        end,
        rankKey = function(T, k)
            local f = k == "Q" and "slayer" or k == "W" and "assassin" or nil
            if not f or not KY.canForm(T, f) then return false end
            return KY.transform(T, f)
        end,
        ignoreHit = function(T) local p = KY.p(T); return p.changing ~= nil or p.inside ~= nil end,
        noAttack = function(T) local p = KY.p(T); return p.changing ~= nil or p.inside ~= nil end,
        modelScale = function(T) if KY.p(T).inside then return 0.02 end end,   -- inside his host
        locomotion = function(T, moving)
            local f, w = KY.form(T), KY.p(T).walk
            if w then return moving and "kayn_spell3_run" or "kayn_spell3_idle", 451 end
            if f == "slayer" then return moving and "kayn_run_slayer" or "kayn_idle1_slayer", 451 end
            if f == "assassin" then return moving and "kayn_run_assassin" or "kayn_idle1_assassin", 451 end
        end,
        attackAnim = function(T, n, player, t) KY.endWalk(T) end,
        dealing = function(T, e, dmg, kind, isAuto)
            if e.isGrid then return end
            local p = KY.p(T)
            KY.combat(T)
            p.hitAt[GetPtrHash(e)] = T.frame()
            KY.points(T, e, false)
            if KY.slayer(T) and not isAuto and kind == "physical" then
                T.heal(T.player(), dmg * T.calc(D.passive, "KaynSlayerHealing", 1))
            end
            if p.amp and T.frame() < p.amp then
                if T.frame() - (p.ampFx or -100) > 10 then p.ampFx = T.frame(); T.vfx("Kayn_Primary_Assassin_P_tar", { follow = e, height = T.midHeight(e) }) end
                return dmg * (1 + KY.ampPct(T))
            end
        end,
        onDamage = function(T, player, dmg) KY.combat(T) end,
        onKill = function(T, player, npc) KY.points(T, npc, true) end,
        tick = function(T, player)
            KY.orbTick(T, player)
            KY.reachTick(T, player)
            KY.walkTick(T, player)
            KY.insideTick(T, player)
        end,
        newRoom = function(T, player)
            local p = KY.p(T)
            for _, o in ipairs(p.flying) do T.vfxStop(o.fx) end
            p.flying, p.sweeps, p.fades, p.hitAt = {}, {}, {}, {}
            if p.inside then T.vfxStop(p.inside.fx); p.inside = nil; T.state().s.R.recast = nil; T.startCd("R"); player.EntityCollisionClass = EntityCollisionClass.ENTCOLL_ALL end
            KY.endWalk(T)
        end,
    },
}) D = kit.def
