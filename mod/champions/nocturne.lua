-- Nocturne. Numbers from ../reference/league/nocturne (scripts/champ_info.py nocturne), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...


local D

local NO = {}
NO.Q_WIDTH, NO.Q_PIECE = 60, 175            -- wiki width 120 edge to edge; a path piece every 175 units (guess)
NO.TRACK_EVERY = 0.15                        -- a champion's trail: a new segment every 0.15 s (guess)
NO.R_DARK = 0.7                              -- how dark Paranoia makes the room (guess)

-- distance from a point to a segment
function NO.segDist(p, a, b)
    local ab = b - a
    local l2 = ab:LengthSquared()
    if l2 < 0.01 then return p:Distance(a) end
    local t = math.max(0, math.min(1, (p - a):Dot(ab) / l2))
    return p:Distance(a + ab * t)
end

function NO.onTrail(T, pos)
    local w = T.lu(NO.Q_WIDTH) + 6
    for _, tr in ipairs(T.state().p.trails) do
        if NO.segDist(pos, tr.from, tr.to) <= w then return true end
    end
    return false
end

-- passive ready: the blades glow
function NO.readyFx(T, on)
    local p = T.state().p
    if on and not p.readyFx then
        p.readyFx = T.vfx("Nocturne_P_Ready_01", { model = true, track = 3600 })
        p.readyFx2 = T.vfx("Nocturne_P_Ready_02", { model = true, track = 3600 })
    elseif not on and p.readyFx then
        T.vfxStop(p.readyFx); T.vfxStop(p.readyFx2)
        p.readyFx, p.readyFx2 = nil, nil
    end
end

function NO.endTether(T, broke)
    local p = T.state().p
    local t = p.tether
    if not t then return end
    p.tether = nil
    T.vfxStop(t.beam); T.vfxStop(t.fx)
    if broke then
        T.vfx("Nocturne_E_break_01", { pos = t.e.Position })
        T.play("sfx_Nocturne_NocturneUnspeakableHorror_buffdeactivate", 0.7)
    end
end

local kit = T.define("nocturne", {
    base = { hp = 640, hpLvl = 109, regen = 7, regenLvl = 0.75, ad = 62, adLvl = 2.6, armor = 36, armorLvl = 4.2, mr = 32, mrLvl = 1.55, ms = 345, range = 125, as = 0.721, asLvl = 0.027, windupOffset = -0.0995 },
    mana = { 275, 35, 1.4, 0.09 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "nocturne_idle1", run = "nocturne_run", death = "nocturne_death", runSpeed = 142,   -- the run clip's own speed (feet) x skin scale
        len = {
            nocturne_attack1 = 1.03, nocturne_attack2 = 1.03, nocturne_attack3 = 1.03, nocturne_channel = 1.03,
            nocturne_channel_windup = 1.03, nocturne_crit = 1.03, nocturne_dance = 12.53, nocturne_death = 4.27,
            nocturne_idle1 = 8.03, nocturne_idle2 = 5.03, nocturne_idle3 = 4.37, nocturne_idle4 = 3.03,
            nocturne_joke = 5.7, nocturne_laugh = 5.77, nocturne_run = 3.37, nocturne_spell1 = 1.03,
            nocturne_spell2 = 1.2, nocturne_spell3 = 1.03, nocturne_spell4 = 1.07, nocturne_spell4_activate = 1.17,
            nocturne_taunt = 4.2,
        },
        impact = { nocturne_attack1 = 9, nocturne_attack2 = 9, nocturne_attack3 = 9, nocturne_crit = 7 },   -- castFrame
    },
    attack = {
        anims = { "nocturne_attack1", "nocturne_attack2", "nocturne_attack3" }, crit = "nocturne_crit",
        snd = { "sfx_Nocturne_NocturneBasicAttack", "sfx_Nocturne_NocturneBasicAttack2", "sfx_Nocturne_NocturneBasicAttack" },
        hit = "Nocturne_BA_hit_02", critHit = "Nocturne_BA_tar_crit_01",
    },
    greet = "vo_Nocturne_Move2DStandard",
    killVo = "vo_Nocturne_Laugh3DGeneral",
    -- Umbra Blades: every 12 s his next attack sweeps everything within 360 for TotalDamageNoCrit physical (the target
    -- takes the rest over the attack's own damage) and heals TotalHealing per enemy hit. Attacks take 1 s off the
    -- cooldown, 3 s against champions. Isaac's enemies count as monsters: 3 s, full damage and healing.
    passive = {
        name = "Umbra Blades",
        dv = { AACDR = 1, AAChampMonsterCDR = 3, Cooldown = 12, Radius = 360, DamageMinionMod = 0.5, HealMinionMod = 0.5, HealingAPRatio = 0.3, HealLevel1Value = 13, HealLevel18Value = 32, TotalDamageNoCritADRatio = 1.2, TotalDamageCritADRatio = 1.1 },
        calc = {
            TotalDamageNoCrit = function(T, v, c) return v("TotalDamageNoCritADRatio") * T.totalAd() end,
            TotalHealing = function(T, v, c) return T.byLevel(v("HealLevel1Value"), v("HealLevel18Value")) + v("HealingAPRatio") * T.ap() end,
            TotalDamageCrit = function(T, v, c) return v("TotalDamageCritADRatio") * T.totalAd() end,
        },
        cd = function(T) return T.state().p.pCd or 0 end,
        cdTotal = function(T) return T.frames(D.passive.dv.Cooldown) end,
        ready = function(T) return (T.state().p.pCd or 0) <= 0 end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Duskbringer: a blade (1600, 120 wide) through everything for 1200, TotalDamage physical, leaving a dusk trail for
    -- 5 s; champions it hits trail one too. On a trail he is ghosted with MoveSpeed% speed and BonusTrailAD.
    Q = {
        name = "Duskbringer", spell = "NocturneDuskbringer",
        kind = "line",
        cd = 8, cost = { 60, 65, 70, 75, 80, 85 }, cast = 0.25, anim = "nocturne_spell1", range = 1200, width = NO.Q_WIDTH, speed = 1600, pierce = true,
        vfx = { mis = "Nocturne_Q_mis_01", hit = "Nocturne_Q_tar_01" },
        dv = { BaseDamage = { 25, 65, 105, 145, 185, 225, 265 }, MoveSpeed = { 15, 20, 25, 30, 35, 40, 45 }, BonusTrailAD = { 5, 15, 25, 35, 45, 55, 65 }, TrailDuration = 5, Effect1Amount = { 15, 15, 20, 25, 30, 35, 40 }, Effect2Amount = { 65, 65, 105, 145, 185, 225, 225 }, Effect3Amount = 5, Effect4Amount = { 15, 15, 25, 35, 45, 55, 55 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.85 * T.bonusAd() end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        snd = { cast = "sfx_Nocturne_NocturneDuskbringer_OnCast", mis = "sfx_Nocturne_NocturneDuskbringer_OnMissileLaunch", hit = "sfx_Nocturne_NocturneDuskbringer_hit" },
        vo = "vo_Nocturne_NocturneDuskbringer_cast3D",
        fire = function(T, ctx)
            local sp = ctx.sp
            local m = T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, pierce = true, height = 60 })
            local pos = ctx.player.Position
            table.insert(T.state().p.trails, { m = m, from = pos, to = pos, laid = pos, rank = ctx.rank,
                                               left = T.frames(sp.dv.TrailDuration + sp.range / sp.speed) })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Shroud of Darkness: ActiveAS% attack speed always; the active is a 1.5 s barrier that blocks the next hit. If it
    -- blocks one, the attack speed doubles for 5 s.
    W = {
        name = "Shroud of Darkness", spell = "NocturneShroudofDarkness",
        kind = "self",
        cd = { 22, 20, 18, 16, 14, 12, 12 }, cost = 50, anim = "nocturne_spell2",
        dv = { ActiveAS = { 30, 30, 35, 40, 45, 50, 55 }, PassiveAS = { 0.3, 0.3, 0.05, 0.05, 0.05, 0.05, 0.05 }, ShieldDuration = 1.5, DoubleASDuration = 5, Effect1Amount = { 30, 30, 35, 40, 45, 50, 55 }, Effect2Amount = { 0.3, 0.3, 0.05, 0.05, 0.05, 0.05, 0.05 }, Effect3Amount = 1.5, Effect4Amount = 5 },
        snd = { cast = "sfx_Nocturne_NocturneShroudofDarkness_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local p, sp = T.state().p, ctx.sp
            if p.wFx then T.vfxStop(p.wFx) end
            p.wShield = T.frames(sp.dv.ShieldDuration)
            p.wFx = T.vfx("Nocturne_W_Shield_01", { model = true, track = sp.dv.ShieldDuration })
            T.vfx("Nocturne_W_cas_shield_01", { model = true })
            T.vfx("Nocturne_W_Shield_cas_ground_01", { pos = ctx.player.Position })
            T.play("sfx_Nocturne_NocturneShroudofDarkness_OnBuffActivate", 0.7)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Unspeakable Horror: a tether to an enemy within 425 for 2 s, TotalDamage magic over it (every 0.5 s); if it
    -- isn't broken (465) the enemy is feared for CCDuration. He runs 90% faster toward feared enemies.
    E = {
        name = "Unspeakable Horror", spell = "NocturneUnspeakableHorror",
        kind = "target",
        cd = { 16, 15, 14, 13, 12, 11, 11 }, cost = { 60, 65, 70, 75, 80, 85 }, cast = 0.25, anim = "nocturne_spell3", range = 425,
        vfx = { hit = "Nocturne_E_counter_01" },
        dv = { TooltipFearMS = 0.9, DamageToDeal = { 35, 80, 125, 170, 215, 260, 305 }, CCDuration = { 1, 1.25, 1.5, 1.75, 2, 2.25, 2.5 }, LeashDuration = 2, LeashBreakRange = 465, Effect1Amount = { 35, 80, 125, 170, 215, 260, 305 }, Effect2Amount = { 1, 1.25, 1.5, 1.75, 2, 2.25, 2.5 }, Effect3Amount = 2, Effect4Amount = 465 },
        calc = {
            TotalDamage = function(T, v, c) return v("DamageToDeal") + 1 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Nocturne_NocturneUnspeakableHorror_OnCast", mis = false, hit = false },
        vo = "vo_Nocturne_NocturneUnspeakableHorror_cast3D",
        fire = function(T, ctx)
            local e, sp = ctx.target, ctx.sp
            if not T.validTarget(e) then return end
            NO.endTether(T, false)
            local secs = sp.dv.LeashDuration
            T.state().p.tether = { e = e, ctx = ctx, left = T.frames(secs), t = 0,
                beam = T.vfx("Nocturne_E_beam_01", { model = true, target = e, targetHeight = T.midHeight(e), track = secs }),
                fx = T.vfx("Nocturne_E_tar_01", { follow = e, height = T.midHeight(e), track = secs }) }
            T.play("sfx_Nocturne_NocturneUnspeakableHorror_OnBuffActivate", 0.7)
            T.play("sfx_Nocturne_NocturneUnspeakableHorror_loop", 0.5)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Paranoia: the room goes dark for 6 s; recast in that time to launch himself (1800) at the enemy nearest the
    -- cursor for Damage physical. League marks only champions; here any enemy in the room.
    R = {
        name = "Paranoia", spell = "NocturneParanoia",
        kind = "self",
        cd = { 140, 140, 115, 90, 90, 90, 90 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.25, anim = "nocturne_spell4",
        vfx = { hit = "Nocturne_R_tar_01" },
        dv = { ParanoiaDuration = 6, TrackDistance = { 3500, 3500, 4250, 5000, 5750, 6500, 7250 }, BaseDamage = { 150, 150, 275, 400, 525, 650, 775 }, DashSpeed = 1800 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 1.2 * T.bonusAd() end,
        },
        dmg = { calc = "Damage", type = "physical" },
        snd = { cast = "sfx_Nocturne_NocturneParanoia_OnCast", mis = false, hit = "sfx_Nocturne_NocturneParanoiaDash_hit" },
        fire = function(T, ctx)
            local sp = ctx.sp
            local secs = sp.dv.ParanoiaDuration
            Game():Darken(NO.R_DARK, T.frames(secs))
            T.vfx("Nocturne_R_strt_Chaos_Ally_01", { model = true })
            T.play("sfx_Nocturne_NocturneParanoiaStartChaosFriend_silence", 0.8)
            T.play("sfx_Nocturne_NocturneParanoia_allyloop", 0.5)
            local marks = {}
            for _, e in ipairs(T.enemiesNear(ctx.player.Position, 4000)) do
                if not e.isGrid and T.validTarget(e) then
                    marks[#marks + 1] = T.vfx("Nocturne_R_Targeting_01", { follow = e, height = T.midHeight(e), track = secs })
                end
            end
            T.state().s.R.recast = { left = T.frames(secs), text = "R", rank = ctx.rank, marks = marks,
                onExpire = function(T, rc) for _, m in ipairs(rc.marks) do T.vfxStop(m) end end }
        end,
        recast = function(T, rc, player, aim)
            local e = T.targetAt(player, aim, 4000)
            if not e then
                local best
                for _, x in ipairs(T.enemiesNear(aim, 4000)) do
                    if not x.isGrid and T.validTarget(x) and (not best or x.Position:Distance(aim) < best.Position:Distance(aim)) then best = x end
                end
                e = best
            end
            if not e then return false end
            T.state().s.R.recast = nil
            for _, m in ipairs(rc.marks) do T.vfxStop(m) end
            local sp = D.R
            local ctx = { key = "R", sp = sp, rank = rc.rank, player = player, aim = aim, dir = T.dirTo(player.Position, e.Position), hits = {} }
            T.vo("vo_Nocturne_NocturneParanoiaTargetChaosVO_OnBuffActivate", 0.6)
            T.play("sfx_NocturneParanoiaDash_OnBuffActivate", 0.8)
            T.play("sfx_Nocturne_NocturneParanoiaTargetChaos_OnBuffActivate", 0.6)
            T.playAction("nocturne_spell4_activate", 1, ctx.dir, false)
            T.vfx("Nocturne_R_Dash_Start", { pos = player.Position, dir = ctx.dir })
            local trail = T.vfx("Nocturne_R_trail_01", { model = true, track = 2 })
            T.dash(ctx, e.Position, sp.dv.DashSpeed, { target = e, onEnd = function(T, c, pos)
                T.vfxStop(trail)
                T.vfx("Nocturne_R_Shockwave", { pos = pos })
                if T.validTarget(e) then T.hit(c, e) end
            end })
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { pCd = 0, trails = {}, tracks = {}, feared = {}, wShield = 0, wDouble = 0 } end,
        attackAnim = function(T, n, player, t)
            if (T.state().p.pCd or 0) <= 0 and not t.isGrid then return "nocturne_attack3", "sfx_Nocturne_NocturneUmbraBladesAttack" end
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            local p = T.state().p
            if t.isGrid then return end
            if p.pCd > 0 then
                p.pCd = math.max(0, p.pCd - T.frames(D.passive.dv.AAChampMonsterCDR))   -- Isaac's enemies count as monsters
                return
            end
            local pv = D.passive.dv
            p.pCd = T.frames(pv.Cooldown)
            NO.readyFx(T, false)
            local dmg = T.calc(D.passive, crit and "TotalDamageCrit" or "TotalDamageNoCrit", 1)
            local heal = T.calc(D.passive, "TotalHealing", 1)
            T.vfx("Nocturne_P_cleave_AoE", { pos = player.Position, dir = T.dirTo(player.Position, t.Position) })
            T.play("sfx_Nocturne_NocturneUmbraBladesAttack_hit", 0.8)
            local n = 0
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(pv.Radius))) do
                if not e.isGrid and T.validTarget(e) then
                    n = n + 1
                    T.damage(player, e, e.Index == t.Index and math.max(0, dmg - (dealt or 0)) or dmg, "physical")
                    T.vfx("Nocturne_P_tar_01", { follow = e, height = T.midHeight(e) })
                end
            end
            if n > 0 then T.heal(player, heal * n) end
        end,
        onSpellHit = function(T, ctx, e)
            if ctx.key == "Q" and T.isChampion(e) then   -- a champion hit trails dusk behind it
                local p = T.state().p
                p.tracks[GetPtrHash(e)] = { e = e, last = e.Position, t = 0, left = T.frames(D.Q.dv.TrailDuration) }
            end
        end,
        asBonus = function(T)
            local r = T.rank("W")
            if r < 1 then return 0 end
            local as = T.val(D.W.dv.ActiveAS, r) / 100
            return T.state().p.wDouble > 0 and as * 2 or as
        end,
        adBonus = function(T)
            local p = T.state().p
            return p.onTrail and T.val(D.Q.dv.BonusTrailAD, p.onTrail) or 0
        end,
        speedMult = function(T)
            local p = T.state().p
            local m = 1
            if p.onTrail then m = m * (1 + T.val(D.Q.dv.MoveSpeed, p.onTrail) / 100) end
            if p.haste then m = m * (1 + D.E.dv.TooltipFearMS) end
            return m
        end,
        ghost = function(T) local K = T.state(); return K ~= nil and K.p.onTrail ~= nil end,
        ignoreHit = function(T)
            local p = T.state().p
            if p.wShield <= 0 then return false end
            p.wShield = 0
            T.vfxStop(p.wFx); p.wFx = nil
            T.vfx("Nocturne_W_spellblock_01", { model = true })
            T.vfx("Nocturne_W_Trigger_Deactivate_01", { model = true })
            T.play("sfx_Nocturne_NocturneShroudofDarknessBuff_OnBuffActivate", 0.8)
            T.vo("vo_Nocturne_Spell3DWProc", 0.6)
            local secs = D.W.dv.DoubleASDuration
            p.wDouble = T.frames(secs)
            T.vfxStop(p.wAsFx)
            p.wAsFx = T.vfx("Nocturne_W_buf_attackspeed_01", { model = true, track = secs })
            T.recache()
            return true
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.pCd > 0 then p.pCd = p.pCd - 1 end
            NO.readyFx(T, p.pCd <= 0)
            if p.wShield > 0 then
                p.wShield = p.wShield - 1
                if p.wShield <= 0 then T.vfxStop(p.wFx); p.wFx = nil end
            end
            if p.wDouble > 0 then
                p.wDouble = p.wDouble - 1
                if p.wDouble <= 0 then T.vfxStop(p.wAsFx); p.wAsFx = nil; T.recache() end
            end
            -- dusk trails: the blade's path grows behind it; tracked champions lay segments as they move
            local secs = D.Q.dv.TrailDuration
            for i = #p.trails, 1, -1 do
                local tr = p.trails[i]
                if tr.m then
                    tr.to = tr.m.pos
                    local d = tr.to - tr.laid
                    local piece = T.lu(NO.Q_PIECE)
                    while d:Length() >= piece do
                        local dir = d:Normalized()
                        T.vfx("Nocturne_Q_path_ally_01", { pos = tr.laid + dir * (piece * 0.5), dir = dir, track = tr.left / T.FPS })
                        tr.laid = tr.laid + dir * piece
                        d = tr.to - tr.laid
                    end
                    if tr.m.left <= 0 then tr.m = nil end
                end
                tr.left = tr.left - 1
                if tr.left <= 0 then table.remove(p.trails, i) end
            end
            for h, k in pairs(p.tracks) do
                k.left = k.left - 1
                k.t = k.t + 1
                if k.left <= 0 or not T.validTarget(k.e) then p.tracks[h] = nil
                elseif k.t >= T.frames(NO.TRACK_EVERY) then
                    k.t = 0
                    if k.e.Position:Distance(k.last) > 4 then
                        local dir = T.dirTo(k.last, k.e.Position)
                        p.trails[#p.trails + 1] = { from = k.last, to = k.e.Position, laid = k.e.Position, left = T.frames(secs) }
                        T.vfx("Nocturne_Q_path_ally_01", { pos = (k.last + k.e.Position) * 0.5, dir = dir, track = secs })
                        k.last = k.e.Position
                    end
                end
            end
            local on = nil
            if NO.onTrail(T, player.Position) then on = math.max(1, T.rank("Q")) end
            if on ~= p.onTrail then
                if on and not p.onTrail then
                    T.play("sfx_Nocturne_NocturneDuskbringerHaste_OnBuffActivate", 0.6)
                    p.qFx = T.vfx("Nocturne_Q_buf_01", { model = true, track = secs })
                elseif not on then T.vfxStop(p.qFx); p.qFx = nil end
                p.onTrail = on
                T.recache()
            end
            -- the tether: damage every 0.5 s, broken past 465, fear at the end
            local t = p.tether
            if t then
                local e = t.e
                if not T.validTarget(e) then NO.endTether(T, false)
                elseif e.Position:Distance(player.Position) > T.lu(D.E.dv.LeashBreakRange) + e.Size + player.Size then NO.endTether(T, true)
                else
                    t.t = t.t + 1
                    t.left = t.left - 1
                    if t.t >= T.frames(0.5) then
                        t.t = 0
                        t.ctx.hits = {}
                        T.hit(t.ctx, e, 0.25)
                    end
                    if t.left <= 0 then
                        NO.endTether(T, false)
                        local dur = T.val(D.E.dv.CCDuration, t.ctx.rank)
                        T.fear(e, dur)
                        T.vfx("Nocturne_E_fear_01", { follow = e, height = T.midHeight(e), track = dur })
                        T.play("sfx_Nocturne_NocturneUnspeakableHorror_fear", 0.8)
                        p.feared[GetPtrHash(e)] = { e = e, left = T.frames(dur) }
                    end
                end
            end
            local haste = false
            local v = player.Velocity
            for h, f in pairs(p.feared) do
                f.left = f.left - 1
                if f.left <= 0 or not T.validTarget(f.e) then p.feared[h] = nil
                elseif v:Length() > 0.3 and v:Dot(f.e.Position - player.Position) > 0 then haste = true end
            end
            if haste ~= (p.haste or false) then
                p.haste = haste
                if haste then p.hFx = T.vfx("Nocturne_E_Haste_buf_01", { model = true, track = 3 })
                else T.vfxStop(p.hFx); p.hFx = nil end
                T.recache()
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            NO.endTether(T, false)
            NO.readyFx(T, false)
            T.vfxStop(p.qFx); T.vfxStop(p.hFx)
            p.trails, p.tracks, p.feared, p.onTrail, p.haste, p.qFx, p.hFx = {}, {}, {}, nil, false, nil, nil
        end,
    },
}) D = kit.def
