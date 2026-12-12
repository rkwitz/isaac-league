-- Nautilus. Numbers from ../reference/league/nautilus (scripts/champ_info.py nautilus), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local NA = {}
NA.Q_RANGE, NA.Q_WIDTH, NA.Q_SPEED = 1122, 90, 2000   -- wiki: 1122 range, 90 radius (centre to edge), 2000 speed
NA.Q_STUN, NA.Q_PULL = 1, 0.9                          -- wiki: a 1 s stun; the two meet over 0.9 s
NA.W_RADIUS, NA.W_SPLIT = 250, 1.25                    -- wiki: 250 around the target; half now, half 1.25 s later
NA.E_WAVES = { { 0, 0, 350 }, { 0.297, 215, 465 }, { 0.561, 350, 590 } }   -- wiki: delay (s), inner, outer
NA.R_SPEED, NA.R_ACCEL, NA.R_STEP = 275, 466.67, 0.264  -- wiki: 275 speed, +466.67/s, an eruption every 0.264 s
NA.R_KNOCKUP = 1

-- first terrain (a rock, a block or the room's wall) along the anchor's line, in pixels; nil if clear
function NA.terrainAlong(from, dir, len)
    local room = Game():GetRoom()
    for d = 10, len, 10 do
        local pos = from + dir * d
        if not room:IsPositionInRoom(pos, 0) then return d end
        local coll = room:GetGridCollisionAtPos(pos)
        if coll ~= GridCollisionClass.COLLISION_NONE and coll ~= GridCollisionClass.COLLISION_PIT then return d end
    end
end

-- the anchor caught terrain: he drags himself to it and gets half the cooldown and mana back
function NA.toTerrain(T, ctx, pos)
    local sp, player = ctx.sp, ctx.player
    T.vfx("Nautilus_Q_Impact", { pos = pos })
    T.vfx("Nautilus_Q_imp_terrain_sfx_01", { pos = pos })
    T.play("sfx_Nautilus_NautilusAnchorDragMissile_hit_terrain", 0.9)
    local st = T.state().s.Q
    st.cd = math.floor(st.cd * (1 - sp.dv.TerrainCDR))
    T.restoreMana(T.val(sp.cost, ctx.rank) * sp.dv.TerrainManaRefund)
    local d = pos - player.Position
    local to = pos - (d:Length() > 0.01 and d:Normalized() or ctx.dir) * (player.Size + 10)
    T.playAction("nautilus_spell1_dash", 1, ctx.dir, false)
    T.play("sfx_Nautilus_NautilusAnchorDragMissile_dirt_slide", 0.7)
    local fx = T.vfx("Nautilus_Q_DustTrail_01", { model = true, track = 2 })
    T.dash(ctx, to, math.max(800, d:Length() / T.lu(1) / NA.Q_PULL), { onEnd = function() T.vfxStop(fx) end })
end

-- one wave of Riptide: everything in its band takes damage (later waves 50%) and is slowed
function NA.wave(T, w, band)
    local sp, r = D.E, w.rank
    local inner, outer = T.lu(band[2]), T.lu(band[3])
    T.vfx("Nautilus_E_impact", { pos = w.pos })
    for _, e in ipairs(T.enemiesNear(w.pos, outer + 60)) do
        if not e.isGrid then
            local dist = e.Position:Distance(w.pos) - (e.Size or 0)
            if dist <= outer and dist + 2 * (e.Size or 0) >= inner then
                local h = GetPtrHash(e)
                w.ctx.hits = {}
                T.hit(w.ctx, e, w.hit[h] and sp.dv.ExtraWavePenalty or 1)
                w.hit[h] = true
                T.slow(e, T.val(sp.dv.SlowPercent, r), sp.dv.SlowDuration)
                T.vfx("Nautilus_E_impact_unit_tar", { follow = e, height = T.midHeight(e) })
            end
        end
    end
end

-- Depth Charge's shockwave reaches its target
function NA.erupt(T, c)
    local e = c.target
    local ctx = c.ctx
    T.vfx("Nautilus_R_tar_impact", { pos = e.Position })
    T.vfx("Nautilus_R_GL_tar_01", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Nautilus_NautilusGrandLineTracker_hit", 1)
    ctx.hits = {}
    T.hit(ctx, e, 1, { dmg = { calc = "PrimaryTargetDamage", type = "magic" } })
    T.knockUp(e, NA.R_KNOCKUP)
    T.stun(e, math.max(NA.R_KNOCKUP, T.val(D.R.dv.StunDuration, ctx.rank)))
end

function NA.stopCharge(T)
    local p = T.state().p
    local c = p.charge
    if not c then return end
    p.charge = nil
    T.vfxStop(c.fx)
    T.vfxStop(c.mark)
end

-- Titan's Wrath's shield broke or ran out
function NA.endShield(T, silent)
    local p = T.state().p
    local w = p.w
    if not w then return end
    p.w = nil
    for _, f in ipairs(w.fx) do T.vfxStop(f) end
    if silent then return end
    T.vfx("Nautilus_W_deactive", { model = true })
    T.play("sfx_Nautilus_NautilusPiercingGazeShield_OnBuffDeactivate", 0.7)
end

local kit = T.define("nautilus", {
    base = { hp = 646, hpLvl = 100, regen = 8.5, regenLvl = 0.55, ad = 58, adLvl = 3.3, armor = 39, armorLvl = 4.95, mr = 32, mrLvl = 2.05, ms = 325, range = 175, as = 0.706, asLvl = 0.01, windupOffset = 0.0064 },
    mana = { 400, 47, 1.73, 0.1 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "nautilus_idle1", run = "nautilus_run", death = "nautilus_death", runSpeed = 313.5,   -- the run clip's own speed (feet) x skin scale
        len = {
            nautilus_attack1 = 2.07, nautilus_attack2 = 2.7, nautilus_attack3 = 2.17, nautilus_attack4 = 1.2,
            nautilus_attack_back = 1.57, nautilus_buffbones = 0.07, nautilus_channel = 0.7, nautilus_channel_windup = 0.83,
            nautilus_crit = 2.9, nautilus_dance = 13.9, nautilus_death = 3.97, nautilus_idle1 = 15.23,
            nautilus_idle2 = 9.33, nautilus_idle3 = 15.37, nautilus_idle4 = 15.03, nautilus_joke = 14.33,
            nautilus_laugh = 7.63, nautilus_run = 0.97, nautilus_run1 = 1.03, nautilus_run2 = 0.83,
            nautilus_spell1 = 0.5, nautilus_spell1_dash = 1.03, nautilus_spell1_idle = 0.6, nautilus_spell3 = 1.03,
            nautilus_spell4 = 1.93, nautilus_taunt = 9.77,
        },
        impact = { nautilus_attack3 = 11.745, nautilus_attack4 = 11.57, nautilus_attack_back = 12.96, nautilus_attack2 = 12.96, nautilus_crit = 12.15 },   -- castFrame
    },
    attack = {
        anims = { "nautilus_attack3", "nautilus_attack4", "nautilus_attack_back", "nautilus_attack2" }, crit = "nautilus_crit",
        snd = { "sfx_Nautilus_NautilusBasicAttack", "sfx_Nautilus_NautilusBasicAttack2", "sfx_Nautilus_NautilusBackSwingAttack", "sfx_Nautilus_NautilusWideSwingAttack" },
        hit = "Nautilus_BA_tar_02", critHit = "Nautilus_BA_tar_crit_02",
    },
    greet = "vo_Nautilus_Move2DStandard",
    killVo = "vo_Nautilus_Laugh3DGeneral",
    -- Staggering Blow: his first attack on a target deals BonusDamage more and roots it for RootDuration; that target
    -- is then immune to it for 6 s (with the Passive clip and the Ravage Strike sounds)
    passive = {
        name = "Staggering Blow",
        dv = { PerTargetCD = 6 },
        calc = {
            BonusDamage = function(T, v, c) return T.levelTable({ 14, 20, 26, 32, 38, 44, 50, 56, 62, 68, 74, 80, 86, 92, 98, 104, 110, 116 }) end,
            TotalDamageTooltip = function(T, v, c) return T.levelTable({ 14, 20, 26, 32, 38, 44, 50, 56, 62, 68, 74, 80, 86, 92, 98, 104, 110, 116 }) + 1 * T.totalAd() end,
            RootDuration = function(T, v, c) return T.breakpoints(0.75, 0, { { 6, 0, 0.25 }, { 11, 0, 0.25 }, { 16, 0, 0.25 }, { 21, 0, 0.25 }, { 26, 0, 0.25 } }) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Dredge Line: an anchor (1122, 180 wide, 2000). The first enemy hit takes QDamageCalc, is stunned 1 s and the two
    -- are dragged together over 0.9 s (bosses don't move: he goes to them). Terrain on the line: he drags himself to
    -- it and half the cooldown and mana come back.
    Q = {
        name = "Dredge Line", spell = "NautilusAnchorDrag",
        kind = "line",
        cd = { 14, 14, 13, 12, 11, 10, 9 }, cost = 60, cast = 0.25, anim = "nautilus_spell1", range = NA.Q_RANGE, width = NA.Q_WIDTH, speed = NA.Q_SPEED,
        vfx = { mis = "Nautilus_Q_mis", hit = "Nautilus_Q_tar" },
        dv = { BaseDamage = { 45, 85, 125, 165, 205, 245, 285 }, TerrainCDR = 0.5, TerrainMana = 0.5, TerrainReduction = 0.5, TerrainManaRefund = 0.5, Effect1Amount = { 70, 70, 115, 160, 205, 250, 250 }, Effect3Amount = 0.5, Effect4Amount = 0.5 },
        calc = {
            QDamageCalc = function(T, v, c) return v("BaseDamage") + 0.9 * T.ap() end,
        },
        dmg = { calc = "QDamageCalc", type = "magic" },
        snd = { cast = "sfx_Nautilus_NautilusAnchorDrag_OnCast", mis = "sfx_Nautilus_NautilusAnchorDragMissile_OnMissileLaunch", hit = "sfx_Nautilus_NautilusAnchorDragMissile_hit" },
        vo = "vo_Nautilus_NautilusAnchorDrag_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local len = T.lu(sp.range)
            local wall = NA.terrainAlong(player.Position, ctx.dir, len)
            local m = T.launch(ctx, { range = (wall or len) / T.lu(1), speed = sp.speed, width = sp.width, height = 60, onArrive = function(T, c, e)
                if e.isGrid then NA.toTerrain(T, c, e.Position); return end
                T.hit(c, e)
                T.vfx("Nautilus_Q_imp_01", { follow = e, height = T.midHeight(e) })
                T.vfx("Nautilus_Q_imp_enemy_sfx_01", { follow = e, height = T.midHeight(e) })
                if not T.validTarget(e) then return end
                T.stun(e, NA.Q_STUN)
                local meet = e:IsBoss() and e.Position or (player.Position + e.Position) * 0.5
                if not e:IsBoss() then
                    T.state().p.drag = { e = e, to = meet, left = T.frames(NA.Q_PULL), fx = T.vfx("Nautilus_Q_drag_imp_01", { follow = e, track = NA.Q_PULL }) }
                end
                local d = meet - player.Position
                local to = meet - (d:Length() > 0.01 and d:Normalized() or c.dir) * (player.Size + e.Size)
                T.playAction("nautilus_spell1_dash", 1, c.dir, false)
                T.play("sfx_Nautilus_NautilusAnchorDragMissile_dirt_slide", 0.7)
                T.dash(c, to, math.max(300, d:Length() / T.lu(1) / NA.Q_PULL))
            end })
            m.onEnd = function(T, c, pos)
                if wall then NA.toTerrain(T, c, pos); return end
                T.vfx("Nautilus_Q_impact_miss", { pos = pos })
                T.play("sfx_Nautilus_NautilusAnchorDragMissile_hit_miss", 0.7)
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Titan's Wrath: an attack reset and a 6 s ShieldCalc shield; while it holds, his attacks deal DotDamageCalc magic
    -- to the target and everything within 250 of it, half at once and half 1.25 s later
    W = {
        name = "Titan's Wrath", spell = "NautilusPiercingGaze",
        kind = "self",
        cd = 12, cost = 60, cast = 0.25, anim = "nautilus_spell1", radius = NA.W_RADIUS,
        vfx = { cast = "Nautilus_W_cas" },
        dv = { ShieldBase = { 40, 50, 60, 70, 80, 90, 100 }, ShieldHealthRatio = { 0.07, 0.08, 0.09, 0.1, 0.11, 0.12, 0.13 }, ShieldDuration = 6, DotDamageBase = { 20, 30, 40, 50, 60, 70, 80 }, DotDamageAPRatio = 0.4 },
        calc = {
            DotDamageCalc = function(T, v, c) return v("DotDamageBase") + v("DotDamageAPRatio") * T.ap() end,
            ShieldCalc = function(T, v, c) return v("ShieldBase") + v("ShieldHealthRatio") * T.maxHp() end,
        },
        snd = { cast = "sfx_Nautilus_NautilusPiercingGaze_OnCast", mis = false, hit = false },
        vo = "vo_Nautilus_NautilusPiercingGaze_cast3D",
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            NA.endShield(T, true)
            local secs = sp.dv.ShieldDuration
            p.w = { sh = T.shield(T.calc(sp, "ShieldCalc", r), secs), rank = r,
                    fx = { T.vfx("Nautilus_W_Shield_01", { model = true, track = secs }), T.vfx("Nautilus_W_shield", { model = true, track = secs }),
                           T.vfx("Nautilus_W_eyeglow", { model = true, track = secs }) } }
            T.play("sfx_Nautilus_NautilusPiercingGazeShield_OnBuffActivate", 0.8)
            T.resetAttack()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Riptide: three waves around him (at 0, 0.297 and 0.561 s; 0-350, 215-465 and 350-590): DamageCalc and a
    -- SlowPercent slow decaying over 1.25 s; an enemy already hit takes 50% from later waves (the monster bonus skipped)
    E = {
        name = "Riptide", spell = "NautilusSplashZone",
        kind = "self",
        cd = { 7.5, 7, 6.5, 6, 5.5, 5, 5 }, cost = { 50, 60, 70, 80, 90, 100 }, cast = 0.25, anim = "nautilus_spell3", radius = 590,
        vfx = { hit = "Nautilus_E_tar_02", cast = "Nautilus_E_cas" },
        dv = { DamageBase = { 20, 55, 90, 125, 160, 195, 230 }, SlowPercent = { 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55 }, SlowDuration = 1.25, MultiHitReduction = 0.5, DamageMonsterMod = 1.5, DamageAPRatio = 0.5, ExtraWavePenalty = 0.5, DamageRadius = 125 },
        calc = {
            DamageCalc = function(T, v, c) return v("DamageBase") + v("DamageAPRatio") * T.ap() end,
        },
        dmg = { calc = "DamageCalc", type = "magic" },
        snd = { cast = "sfx_Nautilus_NautilusSplashZone_OnCast", mis = false, hit = false },
        vo = "vo_Nautilus_NautilusSplashZone_cast3D",
        fire = function(T, ctx)
            local player = ctx.player
            T.vfx("Nautilus_E_GroundCast", { pos = player.Position })
            local w = { ctx = ctx, rank = ctx.rank, pos = player.Position, t = 0, next = 1, hit = {} }
            table.insert(T.state().p.waves, w)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Depth Charge: a shockwave chases an enemy within 825 (275 speed, +466.67/s): every 0.264 s it erupts, knocking
    -- up 1 s and dealing SecondaryTargetDamage to others in its path; on reaching the target, PrimaryTargetDamage,
    -- knocked up 1 s and stunned StunDuration in all. League lets it target only champions; here any enemy.
    R = {
        name = "Depth Charge", spell = "NautilusGrandLine",
        kind = "target",
        cd = { 120, 120, 100, 80, 80, 80, 80 }, cost = { 100, 100, 100, 100, 100, 0 }, cast = 0.46, anim = "nautilus_spell4", range = 825, radius = 100,
        dv = { PrimaryDamage = { 25, 150, 275, 400, 525, 650, 775 }, SecondaryDamage = { 75, 125, 175, 225, 275, 325, 375 }, StunDuration = { 0.5, 1, 1.5, 2, 2.5, 3, 3.5 } },
        calc = {
            PrimaryTargetDamage = function(T, v, c) return v("PrimaryDamage") + 0.8 * T.ap() end,
            SecondaryTargetDamage = function(T, v, c) return v("SecondaryDamage") + 0.4 * T.ap() end,
        },
        dmg = { calc = "SecondaryTargetDamage", type = "magic" },
        vfx = { cast = "Nautilus_R_GL_cas_01" },
        snd = { cast = "sfx_Nautilus_NautilusGrandLine_OnCast", mis = false, hit = false },
        vo = "vo_Nautilus_NautilusGrandLine_cast3D",
        fire = function(T, ctx)
            local player, e = ctx.player, ctx.target
            if not T.validTarget(e) then return end
            T.play("sfx_Nautilus_NautilusGrandLineStart_hit_ground", 0.9)
            T.play("sfx_Nautilus_NautilusGrandLineTarget_OnBuffActivate", 0.7)
            local p = T.state().p
            NA.stopCharge(T)
            p.charge = { ctx = ctx, target = e, pos = player.Position, speed = NA.R_SPEED, step = 0, hit = {},
                         fx = T.vfx("Nautilus_R_Cast_Trail", { pos = player.Position, track = 10 }),
                         mark = T.vfx("Nautilus_R_target_indicator_enemy", { follow = e, track = 10 }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stag = {}, waves = {}, dots = {} } end,
        attackAnim = function(T, n, player, t)
            if t.isGrid then return end
            if (T.state().p.stag[GetPtrHash(t)] or 0) <= T.frame() then return "nautilus_attack1", "sfx_Nautilus_NautilusRavageStrikeAttack" end
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid or not T.validTarget(t) then return end
            local p = T.state().p
            local h = GetPtrHash(t)
            if (p.stag[h] or 0) <= T.frame() then
                p.stag[h] = T.frame() + T.frames(D.passive.dv.PerTargetCD)
                T.damage(player, t, T.calc(D.passive, "BonusDamage", 1), "physical")
                if T.validTarget(t) then T.root(t, T.calc(D.passive, "RootDuration", 1)) end
                T.vfx("Nautilus_P_RavagingStrike_tar_01", { follow = t, height = T.midHeight(t) })
                T.vfx("Nautilus_P_root_02", { follow = t, track = T.calc(D.passive, "RootDuration", 1) })
            end
            if p.w then   -- Titan's Wrath: half now, half in 1.25 s, to the target and everything near it
                T.vfx("Nautilus_W_proc_01", { follow = t, height = T.midHeight(t) })
                local half = T.calc(D.W, "DotDamageCalc", p.w.rank) * 0.5
                for _, e in ipairs(T.enemiesNear(t.Position, T.lu(NA.W_RADIUS))) do
                    if not e.isGrid then
                        T.damage(player, e, half, "magic")
                        T.vfx("Nautilus_W_AOE_DOT_imp_01", { follow = e, height = T.midHeight(e) })
                        p.dots[#p.dots + 1] = { e = e, amt = half, left = T.frames(NA.W_SPLIT) }
                    end
                end
            end
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.w and (p.w.sh.amount <= 0 or p.w.sh.left <= 0) then NA.endShield(T) end
            for i = #p.dots, 1, -1 do
                local d = p.dots[i]
                d.left = d.left - 1
                if d.left <= 0 then
                    table.remove(p.dots, i)
                    if T.validTarget(d.e) then T.damage(player, d.e, d.amt, "magic") end
                end
            end
            local dr = p.drag
            if dr then
                dr.left = dr.left - 1
                local d = dr.to - dr.e.Position
                local stop = dr.e.Size + player.Size
                if not T.validTarget(dr.e) or dr.left <= 0 or d:Length() <= stop then p.drag = nil
                else
                    dr.e.Position = dr.e.Position + d:Resized(math.min(d:Length() - stop, math.max(4, d:Length() / math.max(1, dr.left))))
                    dr.e.Velocity = Vector(0, 0)
                end
            end
            for i = #p.waves, 1, -1 do
                local w = p.waves[i]
                w.t = w.t + 1
                local band = NA.E_WAVES[w.next]
                if band and w.t >= T.frames(band[1]) then
                    NA.wave(T, w, band)
                    w.next = w.next + 1
                end
                if w.next > #NA.E_WAVES then table.remove(p.waves, i) end
            end
            local c = p.charge
            if c then
                if not T.validTarget(c.target) then NA.stopCharge(T); return end
                c.speed = c.speed + NA.R_ACCEL / T.FPS
                local d = c.target.Position - c.pos
                local step = T.perFrame(c.speed)
                if d:Length() <= step + c.target.Size then
                    NA.erupt(T, c)
                    NA.stopCharge(T)
                    return
                end
                c.pos = c.pos + d:Resized(step)
                T.moveVfx(c.fx, c.pos, d:Normalized())
                c.step = c.step + 1
                if c.step >= T.frames(NA.R_STEP) then
                    c.step = 0
                    T.vfx("Nautilus_R_sequence_impact", { pos = c.pos })
                    for _, e in ipairs(T.enemiesNear(c.pos, T.lu(D.R.radius))) do
                        local h = not e.isGrid and GetPtrHash(e)
                        if h and e.Index ~= c.target.Index and not c.hit[h] then
                            c.hit[h] = true
                            T.hit(c.ctx, e)
                            T.knockUp(e, NA.R_KNOCKUP)
                        end
                    end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            NA.stopCharge(T)
            p.stag, p.waves, p.dots, p.drag = {}, {}, {}, nil
        end,
    },
}) D = kit.def
