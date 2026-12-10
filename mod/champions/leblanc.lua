-- LeBlanc. Numbers from ../reference/league/leblanc (scripts/champ_info.py leblanc), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local LB = {}
LB.Q_SPEED = 2000                    -- LeblancQ's missile
LB.W_SPEED = 1450                    -- the wiki's Distortion dash speed
LB.E_RANGE, LB.E_SPEED, LB.E_WIDTH = 950, 1750, 55   -- LeblancEMissile
LB.P_THRESHOLD = 0.4                 -- Mirror Image: below 40% health
LB.P_INVIS, LB.P_CLONE = 1, 8        -- invisible 1 s, the clone lasts 8 s
LB.CLONE_LENS = { idle1 = 6.03, run1 = 1.17, death = 2.13 }
-- Mimic copies her latest basic ability: its targeting, reach, clip and cast time
LB.MIMIC = {
    Q = { kind = "target", range = 700, anim = "spell1", cast = 0.25 },
    W = { kind = "circle", range = 600, radius = 220, anim = "spell2", cast = 0.25 },
    E = { kind = "line", range = LB.E_RANGE, width = LB.E_WIDTH, anim = "spell3", cast = 0.25 },
}

function LB.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- Mimic becomes her latest basic ability (its icon too: hooks.icon)
function LB.setLast(T, k, p)
    (p or LB.p(T)).last = k
    local f, R = LB.MIMIC[k], D.R
    R.kind, R.range, R.radius, R.width, R.anim, R.cast = f.kind, f.range, f.radius, f.width, f.anim, f.cast
end

-- Kills by either part of a sigil hand back the mana and 30% of the remaining cooldown
function LB.refund(T, key)
    local st = T.state().s[key]
    if key == "Q" then T.restoreMana(D.Q.cost) end
    st.cd = math.floor(st.cd * (1 - D.Q.dv.CooldownRefund))
    T.vfx("LeBlanc_Q_tar", { model = true })
end
function LB.watch(T, e, key) local p = LB.p(T); p.watch[#p.watch + 1] = { e = e, key = key, left = 2 } end

-- Sigil of Malice: a homing sigil for Damage and a 3.5 s mark; the next ability damage on the marked enemy
-- detonates it for MarkDamage (mimicked: RQ1Damage, then RQ2Damage)
function LB.sigil(T, ctx, mimic)
    local player, t = ctx.player, ctx.target
    if not t then return end
    local r = ctx.rank
    T.vo(mimic and "vo_Leblanc_LeBlancRQ_cast3D" or "vo_Leblanc_LeBlancQ_cast3D", 0.4)
    if mimic then T.play("sfx_Leblanc_LeblancRQ_OnCast", 0.7) end
    T.play(mimic and "sfx_Leblanc_LeblancRQ_OnMissileLaunch" or "sfx_Leblanc_LeblancQ_OnMissileLaunch", 0.6)
    T.launch(ctx, { target = t, speed = LB.Q_SPEED, vfx = mimic and "LeBlanc_RQ_mis" or "LeBlanc_Q_mis", height = 80,
        onArrive = function(T, c, e)
            if e.isGrid then return end
            local dmg = mimic and T.calc(D.R, "RQ1Damage", r) or T.calc(D.Q, "Damage", r)
            T.damage(player, e, dmg, "magic", true)   -- pops an older mark first
            T.vfx(mimic and "LeBlanc_RQ_tar" or "LeBlanc_Q_tar", { follow = e, height = T.midHeight(e) })
            T.play(mimic and "sfx_Leblanc_LeblancRQ_OnHit" or "sfx_Leblanc_LeblancQ_OnHit", 0.6)
            if not alive(e) then LB.refund(T, mimic and "R" or "Q"); return end
            LB.mark(T, e, mimic, r)
        end })
end
function LB.mark(T, e, mimic, r)
    local p = LB.p(T)
    local h = GetPtrHash(e)
    local old = p.marks[h]
    if old then T.vfxStop(old.fx) end
    local sec = mimic and D.R.dv.RQMarkDuration or D.Q.dv.MarkDuration
    p.marks[h] = { e = e, mimic = mimic, rank = r, left = T.frames(sec),
        fx = T.vfx(mimic and "LeBlanc_RQ_Tar_Mark" or "Leblanc_Q_Tar_Mark", { follow = e, height = T.midHeight(e), track = sec }) }
    T.play(mimic and "sfx_Leblanc_LeblancRQMark_OnBuffActivate" or "sfx_Leblanc_LeblancQMark_OnBuffActivate", 0.5)
end
function LB.detonate(T, e, m)
    local p, player = LB.p(T), T.player()
    T.vfxStop(m.fx)
    p.det = true
    local dmg = m.mimic and T.calc(D.R, "RQ2Damage", m.rank) or T.calc(D.Q, "MarkDamage", m.rank)
    T.damage(player, e, dmg, "magic", true)
    p.det = false
    T.vfx(m.mimic and "Leblanc_RQ_Tar_Mark_Detonate" or "Leblanc_Q_Tar_Mark_Detonate", { follow = e, height = T.midHeight(e) })
    T.play(m.mimic and "sfx_Leblanc_LeblancRQDetonate_buffactivate" or "sfx_Leblanc_LeblancQDetonate_buffactivate", 0.7)
    LB.watch(T, e, m.mimic and "R" or "Q")   -- the hit that popped it hasn't landed yet
end
function LB.markTick(T)
    local p = LB.p(T)
    for h, m in pairs(p.marks) do
        m.left = m.left - 1
        if m.left <= 0 or not alive(m.e) then
            p.marks[h] = nil
            T.vfxStop(m.fx)
            T.play(m.mimic and "sfx_Leblanc_LeblancRQMark_OnBuffDeactivate" or "sfx_Leblanc_LeblancQMark_OnBuffDeactivate", 0.3)
        end
    end
    for i = #p.watch, 1, -1 do
        local w = p.watch[i]
        w.left = w.left - 1
        if not alive(w.e) then table.remove(p.watch, i); LB.refund(T, w.key)
        elseif w.left <= 0 then table.remove(p.watch, i) end
    end
end

-- Distortion: she dashes to the spot and blasts TotalDamage around it (mimicked: RWDamage); for 4 s (from 0.2 s)
-- the recast takes her back to where she left (W and Mimic each keep their own marker)
function LB.distortion(T, ctx, mimic)
    local p, player = LB.p(T), ctx.player
    local key = mimic and "R" or "W"
    local from = player.Position
    local to = T.room():GetClampedPosition(ctx.point or (from + ctx.dir * T.lu(LB.MIMIC.W.range)), player.Size)
    local r = ctx.rank
    LB.back(T, key, true)
    T.vo(mimic and "vo_Leblanc_LeBlancRW_cast3D" or "vo_Leblanc_LeBlancW_cast3D", 0.4)
    T.vfx(mimic and "Leblanc_RW_cas" or "LeBlanc_W_cas", { pos = from })
    T.play(mimic and "sfx_Leblanc_LeblancRW_missilelaunch" or "sfx_Leblanc_LeblancW_missilelaunch", 0.7)
    T.play("sfx_Leblanc_LeblancW_foley", 0.4)
    local trail = T.vfx(mimic and "Leblanc_RW_mis" or "LeBlanc_W_mis", { model = true, track = 1 })
    T.dash(ctx, to, LB.W_SPEED, { onEnd = function(T, c, at)
        T.vfxStop(trail)
        T.vfx(mimic and "LeBlanc_RW_aoe_impact_02" or "LeBlanc_W_aoe_impact", { pos = at })
        T.play(mimic and "sfx_Leblanc_LeblancRW_hitlocation" or "sfx_Leblanc_LeblancW_hitlocation", 0.7)
        local dmg = mimic and T.calc(D.R, "RWDamage", r) or T.calc(D.W, "TotalDamage", r)
        local hit = false
        for _, e in ipairs(T.enemiesNear(at, T.lu(D.W.radius))) do
            if not e.isGrid and T.validTarget(e) then
                T.damage(player, e, dmg, "magic", true)
                T.vfx(mimic and "LeBlanc_RW_tar" or "LeBlanc_W_tar_02", { follow = e, height = T.midHeight(e) })
                hit = true
            end
        end
        if hit then T.play(mimic and "sfx_Leblanc_LeblancRW_hit" or "sfx_Leblanc_LeblancW_hit", 0.6) end
    end })
    local sec = D.W.dv.SnapbackTimeAllowed
    p.backs[key] = { pos = from, wait = T.frames(D.W.dv.SnapbackDelay),
        fx = T.vfx(mimic and "LeBlanc_RW_return_indicator" or "LeBlanc_W_return_indicator", { pos = from, track = sec }) }
    T.play(mimic and "sfx_Leblanc_LeblancRW_clone_buffactivate" or "sfx_Leblanc_LeblancW_clone_buffactivate", 0.4)
    T.state().s[key].recast = { left = T.frames(sec), text = key, onExpire = function(T) LB.back(T, key, true) end }
end
-- the recast (go = false: just drop the marker)
function LB.back(T, key, drop)
    local p, player = LB.p(T), T.player()
    local b = p.backs[key]
    if not b then return false end
    if not drop and b.wait > 0 then return false end
    p.backs[key] = nil
    T.state().s[key].recast = nil
    T.vfxStop(b.fx)
    local mimic = key == "R"
    if drop then
        T.vfx(mimic and "LeBlanc_RW_Return_indicator_death" or "LeBlanc_W_Return_indicator_death", { pos = b.pos })
        T.play(mimic and "sfx_Leblanc_LeblancRW_clone_buffdeactivate" or "sfx_Leblanc_LeblancW_clone_buffdeactivate", 0.3)
        return true
    end
    T.vfx("LeBlanc_W_return_activation", { pos = player.Position })
    player.Position = b.pos
    player.Velocity = Vector(0, 0)
    T.stopMoving()
    T.vfx("LeBlanc_W_return_activation", { pos = b.pos })
    T.play(mimic and "sfx_Leblanc_LeblancRWReturn_cast" or "sfx_Leblanc_LeblancWReturn_cast", 0.8)
    T.play(mimic and "sfx_Leblanc_LeblancRW_buffdeactivate" or "sfx_Leblanc_LeblancW_buffdeactivate", 0.4)
    return true
end
function LB.backTick(T)
    for _, b in pairs(LB.p(T).backs) do if b.wait > 0 then b.wait = b.wait - 1 end end
end

-- Ethereal Chains: a chain that shackles the first enemy hit (InitialDamage); if it stays within 865 for 1.5 s
-- it is rooted 1.5 s and takes DelayedDamage (mimicked: RE1Damage, RE2Damage)
function LB.chains(T, ctx, mimic)
    local player = ctx.player
    local r = ctx.rank
    T.vo(mimic and "vo_Leblanc_LeBlancRE_cast3D" or "vo_Leblanc_LeBlancE_cast3D", 0.4)
    if mimic then T.play("sfx_Leblanc_LeblancRE_OnCast", 0.7) end
    T.play(mimic and "sfx_Leblanc_LeblancREMissile_missilelaunch" or "sfx_Leblanc_LeblancEMissile_missilelaunch", 0.6)
    T.launch(ctx, { from = player.Position, dir = ctx.dir, range = LB.E_RANGE, speed = LB.E_SPEED, width = LB.E_WIDTH, height = 50,
        vfx = mimic and "LeBlanc_RE_mis" or "LeBlanc_E_mis",
        onArrive = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            local p = LB.p(T)
            T.damage(player, e, mimic and T.calc(D.R, "RE1Damage", r) or T.calc(D.E, "InitialDamage", r), "magic", true)
            T.vfx(mimic and "LeBlanc_RE_tar" or "LeBlanc_E_tar", { follow = e, height = T.midHeight(e) })
            T.play(mimic and "sfx_Leblanc_LeblancREMissile_OnHit" or "sfx_Leblanc_LeblancEMissile_OnHit", 0.6)
            T.play(mimic and "sfx_Leblanc_LeblancRE_OnBuffActivate" or "sfx_Leblanc_LeblancE_OnBuffActivate", 0.5)
            if not alive(e) then return end
            local sec = D.E.dv.TetherDuration
            p.tethers[#p.tethers + 1] = { e = e, mimic = mimic, rank = r, left = T.frames(sec),
                beam = T.vfx(mimic and "LeBlanc_RE_chain" or "LeBlanc_E_chain", { model = true, target = e, targetHeight = T.midHeight(e), track = sec + 0.2 }),
                buf = T.vfx(mimic and "LeBlanc_RE_buf" or "LeBlanc_E_buf", { follow = e, height = T.midHeight(e), track = sec + 0.2 }) }
        end })
end
function LB.tetherTick(T, player)
    local p = LB.p(T)
    for i = #p.tethers, 1, -1 do
        local t = p.tethers[i]
        local e = t.e
        if not alive(e) or not T.validTarget(e) or e.Position:Distance(player.Position) > T.lu(D.E.dv.TetherDistance) then
            table.remove(p.tethers, i)
            T.vfxStop(t.beam); T.vfxStop(t.buf)
            if alive(e) then T.vfx(t.mimic and "Leblanc_Base_RE_Buf_break" or "Leblanc_E_buf_Break", { follow = e, height = T.midHeight(e) }) end
            T.play(t.mimic and "sfx_Leblanc_LeblancRE_OnBuffDeactivate" or "sfx_Leblanc_LeblancE_OnBuffDeactivate", 0.5)
        else
            t.left = t.left - 1
            if t.left <= 0 then
                table.remove(p.tethers, i)
                T.vfxStop(t.beam); T.vfxStop(t.buf)
                local sec = D.E.dv.RootDuration
                T.damage(player, e, t.mimic and T.calc(D.R, "RE2Damage", t.rank) or T.calc(D.E, "DelayedDamage", t.rank), "magic", true)
                T.play(t.mimic and "sfx_Leblanc_LeblancRERoot_OnBuffActivate" or "sfx_Leblanc_LeblancERoot_OnBuffActivate", 0.8)
                if T.validTarget(e) then
                    T.root(e, sec)
                    T.vfx(t.mimic and "LeBlanc_RE_tar_02" or "LeBlanc_E_tar_02", { follow = e, height = T.midHeight(e), track = sec })
                end
            end
        end
    end
end

-- Mimic: her latest basic ability again, for the R numbers
function LB.mimic(T, ctx)
    local k = LB.p(T).last or "Q"
    if k == "Q" then LB.sigil(T, ctx, true)
    elseif k == "W" then LB.distortion(T, ctx, true)
    else LB.chains(T, ctx, true) end
end

-- Mirror Image: below 40% health she is invisible for 1 s (enemies lose her: Isaac's confusion) and a harmless
-- clone runs off the other way for 8 s; 60 s cooldown
function LB.mirrorTick(T, player)
    local p = LB.p(T)
    if p.pcd > 0 then p.pcd = p.pcd - 1 end
    if p.invis > 0 then
        p.invis = p.invis - 1
        if p.invis % 10 == 0 then
            for _, e in ipairs(T.enemiesNear(player.Position, 4000)) do
                if not e.isGrid then e:AddConfusion(EntityRef(player), 15, false) end
            end
        end
    end
    local c = p.clone
    if c then
        if c.gone or c.dying then p.clone = nil
        elseif not c.goTo then T.petOrder(c, nil, LB.wander(T, c.pos)) end
    end
    if p.pcd > 0 or T.H.hp <= 0 or T.H.hp >= LB.P_THRESHOLD * T.maxHp(player) then return end
    p.pcd = T.frames(D.passive.dv.Cooldown)
    p.invis = T.frames(LB.P_INVIS)
    T.vfx("LeBlanc_P_Poof", { pos = player.Position })
    T.vfx("LeBlanc_MirrorImagePoof", { model = true })
    T.play("sfx_Leblanc_LeblancP_buffactivate", 0.8)
    T.play("sfx_Leblanc_LeblancP_buffactivate_self", 0.5)
    T.vo("vo_Leblanc_LeBlancP_cast3D", 0.6)
    if c and not c.gone and not c.dying then T.petEnd(c) end
    local v = player.Velocity
    local dir = v:Length() > 0.5 and v:Normalized() * -1 or Vector(1, 0)
    c = T.pet({ model = "leblanc", pos = player.Position, seconds = LB.P_CLONE, ms = T.ms(), range = 0, runSpeed = D.anims.runSpeed,
        anims = { idle = "idle1", run = "run1", attacks = { "idle1" }, death = "death" },
        lens = LB.CLONE_LENS,
        onEnd = function(T, pet)
            T.vfx("LeBlanc_P_imageDeath", { pos = pet.pos })
            T.play("sfx_Leblanc_LeblancP_clone_buffdeactivate", 0.5)
            if LB.p(T).clone == pet then LB.p(T).clone = nil end
        end })
    c.yaw = math.atan(dir.X, dir.Y)
    T.petVfx(c, "LeBlanc_P_Image", LB.P_CLONE)
    T.petOrder(c, nil, T.room():GetClampedPosition(player.Position + dir * T.lu(600), 20))
    p.clone = c
end
function LB.wander(T, from)
    local a = math.random() * 2 * math.pi
    return T.room():GetClampedPosition(from + Vector(math.cos(a), math.sin(a)) * T.lu(400), 20)
end

local kit = T.define("leblanc", {
    base = { hp = 598, hpLvl = 108, regen = 7.5, regenLvl = 0.55, ad = 55, adLvl = 2.2, armor = 22, armorLvl = 4.2, mr = 30, mrLvl = 1.3, ms = 340, range = 525, as = 0.658, asLvl = 0.015, windupOffset = -0.1333 },
    mana = { 400, 25, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle1", run = "run1", death = "death", runSpeed = 320.9,   -- the run clip's own speed (feet) x skin scale
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            attack1 = 2.03, attack2 = 2.03, channel = 1.03, channel_wndup = 1.03,
            dance = 5.6, death = 2.13, idle1 = 6.03, idle3 = 2.7,
            idle_in = 3.8, joke = 7.53, knockup = 2.03, laugh = 3.2,
            recall = 9.37, respawn = 3.13, run1 = 1.17, run_homeguard = 1.97,
            run_homeguard_in = 0.7, spell1 = 2.63, spell1_run = 1.37, spell2 = 0.53,
            spell2_recast = 1.2, spell2_recast2 = 1.2, spell2_recast_idle = 1.2, spell2_toidle = 1.87,
            spell2_torun = 1.87, spell3 = 2.3, spell3_channel = 1.03, spell3_run = 2.3,
            stunned = 1.7, taunt = 6.87, weaponspin = 1.37,
        },
        impact = { attack1 = 8, attack2 = 8 },   -- castFrame
    },
    attack = {
        anims = { "attack1", "attack2" }, crit = "attack2",
        snd = { "sfx_Leblanc_LeblancBasicAttack", "sfx_Leblanc_LeblancBasicAttack2" },
        missile = { vfx = "LeBlanc_BA_mis", speed = 1700 },
        hit = "LeBlanc_BA_tar", critHit = "LeBlanc_BA_Crit_tar",
    },
    greet = "vo_Leblanc_FirstEncounter3DGeneral",
    killVo = "vo_Leblanc_Kill3DGeneral",
    -- Mirror Image: LB.mirrorTick (below 40% health: 1 s invisible and a harmless clone for 8 s)
    passive = {
        name = "Mirror Image",
        dv = { TooltipCooldown = 60, Cooldown = 60 },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Sigil of Malice: LB.sigil, a homing sigil; ability damage on the mark detonates it (hooks.dealing)
    Q = {
        name = "Sigil of Malice", spell = "LeblancQ",
        kind = "target",
        cd = 6, cost = 50, cast = 0.25, anim = "spell1", range = 700,
        snd = { hit = false },
        dv = { BaseDamage = { 40, 65, 90, 115, 140, 165, 190 }, BaseMarkDamage = { 40, 65, 90, 115, 140, 165, 190 }, MarkDuration = 3.5, CooldownRefund = 0.3, ManaRefund = 1, APRatio = 0.35 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            MarkDamage = function(T, v, c) return v("BaseMarkDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx) LB.sigil(T, ctx, false) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Distortion: LB.distortion, a dash and a blast; the recast returns her (LB.back)
    W = {
        name = "Distortion", spell = "LeblancW", targeter = "LeblancW",
        kind = "circle",
        cd = { 15, 15, 13.75, 12.5, 11.25, 10, 10 }, cost = { 60, 70, 80, 90, 100, 120 }, cast = 0.25, anim = "spell2", range = 600, radius = 220,
        snd = { hit = false },
        dv = { WAPRatio = 0.9, BaseDamage = { 35, 75, 115, 155, 195, 235, 275 }, SnapbackTimeAllowed = 4, SnapbackDelay = 0.2, SnapbackQueueWindow = 0.2, SpellMaxRange = 600, Effect2Amount = 2, Effect3Amount = 4, Effect4Amount = 600, Effect5Amount = 0.2, Effect6Amount = 0.2 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("WAPRatio") * T.ap() end,
        },
        fire = function(T, ctx) LB.distortion(T, ctx, false) end,
        recast = function(T, rc, player, aim) return LB.back(T, "W") end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ethereal Chains: LB.chains, a chain to the first enemy hit; held 1.5 s, it roots (LB.tetherTick)
    E = {
        name = "Ethereal Chains", spell = "LeblancE", targeter = "LeblancE",
        kind = "line",
        cd = { 14, 14, 13.25, 12.5, 11.75, 11, 11 }, cost = 50, cast = 0.25, anim = "spell3", range = LB.E_RANGE, width = LB.E_WIDTH,
        snd = { hit = false },
        dv = { BaseInitialDamage = { 30, 50, 70, 90, 110, 130, 150 }, BaseDelayedDamage = { 40, 80, 120, 160, 200, 240, 280 }, InitialAPRatio = 0.4, DelayedAPRatio = 0.85, TetherDuration = 1.5, RootDuration = 1.5, TetherDistance = 865, Effect3Amount = 1.5, Effect4Amount = 1.5, Effect5Amount = 865, Effect6Amount = { 14, 14, 13.25, 12.5, 11.75, 11, 11 } },
        calc = {
            InitialDamage = function(T, v, c) return v("BaseInitialDamage") + v("InitialAPRatio") * T.ap() end,
            DelayedDamage = function(T, v, c) return v("BaseDelayedDamage") + v("DelayedAPRatio") * T.ap() end,
        },
        fire = function(T, ctx) LB.chains(T, ctx, false) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Mimic: LB.mimic, her latest basic ability again (LB.setLast gives R its targeting); a mimicked Distortion
    -- has its own return
    R = {
        name = "Mimic", spell = "LeblancR",
        kind = "target",
        cd = { 45, 45, 35, 25, 25, 25, 25 }, cast = 0.25, anim = "spell1", range = 700,
        snd = { hit = false },
        dv = { RQ1Base = { -10, 70, 150, 230, 310, 390, 470 }, RQ2Base = { -20, 140, 300, 460, 620, 780, 940 }, RWBase = { -15, 150, 315, 480, 645, 810, 975 }, RE1Base = { -10, 70, 150, 230, 310, 390, 470 }, RE2Base = { -20, 140, 300, 460, 620, 780, 940 }, RQMarkDuration = 3.5, RQ1RE1BaseAPRatio = 0.4 },
        calc = {
            RQ1Damage = function(T, v, c) return v("RQ1Base") + v("RQ1RE1BaseAPRatio") * T.ap() end,
            RQ2Damage = function(T, v, c) return v("RQ2Base") + 0.8 * T.ap() end,
            RWDamage = function(T, v, c) return v("RWBase") + 0.9 * T.ap() end,
            RE1Damage = function(T, v, c) return v("RE1Base") + v("RQ1RE1BaseAPRatio") * T.ap() end,
            RE2Damage = function(T, v, c) return v("RE2Base") + 0.85 * T.ap() end,
        },
        fire = function(T, ctx) LB.mimic(T, ctx) end,
        recast = function(T, rc, player, aim) return LB.back(T, "R") end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K)
            K.p = { marks = {}, tethers = {}, backs = {}, watch = {}, pcd = 0, invis = 0 }
            LB.setLast(T, "Q", K.p)
        end,
        onCast = function(T, ctx) if ctx.key ~= "R" then LB.setLast(T, ctx.key) end end,
        icon = function(T, k)
            local s = T.state().s
            if k == "W" and s.W.recast then return "icon_wreturn" end
            if k == "R" then
                if s.R.recast then return "icon_rwreturn" end
                return "icon_r" .. (LB.p(T).last or "Q"):lower()
            end
        end,
        -- ability damage on a sigil's mark detonates it
        dealing = function(T, e, dmg, kind, isAuto)
            local p = LB.p(T)
            if isAuto or p.det or e.isGrid then return end
            local h = GetPtrHash(e)
            local m = p.marks[h]
            if m then p.marks[h] = nil; LB.detonate(T, e, m) end
        end,
        tick = function(T, player)
            LB.markTick(T)
            LB.backTick(T)
            LB.tetherTick(T, player)
            LB.mirrorTick(T, player)
        end,
        newRoom = function(T)
            local p = LB.p(T)
            for _, m in pairs(p.marks) do T.vfxStop(m.fx) end
            for _, t in ipairs(p.tethers) do T.vfxStop(t.beam); T.vfxStop(t.buf) end
            LB.back(T, "W", true); LB.back(T, "R", true)
            if p.clone and not p.clone.gone then T.petEnd(p.clone) end
            p.marks, p.tethers, p.watch, p.clone = {}, {}, {}, nil
        end,
    },
}) D = kit.def
