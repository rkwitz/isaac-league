-- Karthus. Numbers from ../reference/league/karthus (scripts/champ_info.py karthus), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

-- Defile off
local function StopDefile(T)
    local K = T.state()
    local d = K.p.defile
    if not d then return end
    T.vfxStop(d.fx)
    K.p.defile = nil
    K.s.E.recast = nil
    T.play("sfx_Karthus_KarthusDefile_OnBuffDeactivate", 0.7)
end

-- Death Defied's own clips for his spells
local LIVE = { Q = "karthus_spell1a", W = "karthus_spell2", R = "karthus_spell4_in" }
local DEAD = { Q = "karthus_passive_spell1", W = "karthus_passive_spell2", R = "karthus_passive_spell4" }
local function SwapAnims(dead)
    for k, a in pairs(dead and DEAD or LIVE) do D[k].anim = a end
end

local kit = T.define("karthus", {
    base = { hp = 620, hpLvl = 110, regen = 6.5, regenLvl = 0.55, ad = 46, adLvl = 3.25, armor = 21, armorLvl = 4.7, mr = 30, mrLvl = 1.3, ms = 335, range = 450, as = 0.625, asLvl = 0.0211, windupOffset = 0 },
    mana = { 467, 31, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "karthus_idle01", run = "karthus_run", death = "karthus_death", runSpeed = 335,   -- TODO runSpeed: feet not found, base MS used
        spawn = "karthus_recall_leadout",   -- played in the recall arrival beam
        len = {
            karthus_attack1 = 1.87, karthus_attack2 = 1.87, karthus_channel = 1.03, karthus_channelin = 1.37,
            karthus_dance_in = 2.1, karthus_dance_loop = 3.77, karthus_death = 6.7, karthus_idle01 = 2.7,
            karthus_idle02 = 13.37, karthus_idle_in = 5.37, karthus_joke = 8.37, karthus_laugh = 6.03,
            karthus_passive_idle = 1.37, karthus_passive_spell1 = 1.37, karthus_passive_spell2 = 1.37, karthus_passive_spell4 = 4.03,
            karthus_recall = 7.43, karthus_recall_leadout = 1.3, karthus_run = 2.7, karthus_run_haste = 2.7,
            karthus_run_in = 4.03, karthus_spell1_b = 1.7, karthus_spell1_c = 1.7, karthus_spell1a = 1.7,
            karthus_spell2 = 1.7, karthus_spell3 = 2.7, karthus_spell4_in = 0.37, karthus_spell4_loop = 3.87,
            karthus_taunt = 9.37,
        },
        impact = { karthus_attack1 = 14, karthus_attack2 = 14, karthus_idle01 = 16.5 },   -- castFrame
    },
    attack = {
        anims = { "karthus_attack1", "karthus_attack2" }, crit = "karthus_idle01",
        snd = { "sfx_Karthus_KarthusBasicAttack", "sfx_Karthus_KarthusBasicAttack2" },
        missile = { vfx = "Karthus_AA_Mis", speed = 1500 },
        hit = "Karthus_AA_Tar", critHit = "Karthus_Crit_Tar",
    },
    greet = "vo_Karthus_Move2DFirst",
    killVo = "vo_Karthus_Laugh3DGeneral",
    -- Death Defied: when he would die he stays for 7 s, unable to move or attack, casting for free (Requiem only in
    -- the first 4 s); then Isaac's own death runs. Once per life.
    passive = {
        name = "Death Defied",
        dv = { PassiveDuration = 7, RequiemCutoff = 4 },
        tip = "League's tooltip text (taken out of the history)",
        text = function(T) local p = T.state().p; return p.dead and string.format("%.1f", p.dead / 30) or nil end,
    },
    -- Lay Waste: a blast (radius 160) at a point within 875, 0.528 s after the cast; double damage if it hits only one
    -- enemy. Two charges coming back after 1 s (the bin's ammo).
    Q = {
        name = "Lay Waste", spell = "KarthusLayWasteA1",
        kind = "circle",
        cd = 0, cost = { 20, 25, 30, 35, 40, 45 }, cast = 0.25, anim = "karthus_spell1a", range = 875, radius = 160,
        charges = 2, chargeCd = "AmmoRechargeTime",
        dv = { BaseDamage = { 21, 40, 59, 78, 97, 116, 135 }, APRatio = 0.35, AmmoRechargeTime = 1, Delay = 0.528 },
        calc = {
            QDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            QSingleTargetDamage = function(T, v, c) return c("QDamage") * 2 end,
        },
        dmg = { calc = "QDamage", type = "magic" },
        snd = { cast = "sfx_Karthus_KarthusLayWasteA1_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            T.zone(ctx, ctx.point, { radius = sp.radius, delay = T.calc(sp, "Delay", r), vfx = "Karthus_Q_Point", spec = false,
                onLand = function(T, c, z)
                    local list = {}
                    for _, e in ipairs(T.enemiesNear(z.pos, z.radius)) do list[#list + 1] = e end
                    local single = #list == 1
                    T.vfx("Karthus_Q_Explosion", { pos = z.pos })
                    c.hits = {}
                    for _, e in ipairs(list) do
                        T.hit(c, e, single and 2 or 1)
                        if not e.isGrid then T.vfx(single and "Karthus_Q_Hit_Single" or "Karthus_Q_Hit_Many", { follow = e, height = T.midHeight(e) }) end
                    end
                    if #list == 0 then T.vfx("Karthus_Q_Hit_Miss", { pos = z.pos })
                    else T.play(single and "sfx_Karthus_KarthusLayWasteSoundDummy_hitsingle" or "sfx_Karthus_KarthusLayWasteSoundDummy_hitmany", 0.9) end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Wall of Pain: a wall TT_WallWidth long across the aim at a point within 1000, for 5 s (100 thick, the bin's
    -- radius). Each enemy touching it is slowed SlowPercent, fading to nothing over 5 s; once per cast. Isaac's
    -- monsters have no magic resist to shred.
    W = {
        name = "Wall of Pain", spell = "KarthusWallOfPain",
        kind = "circle",
        cd = 15, cost = 70, cast = 0.25, anim = "karthus_spell2", range = 1000, radius = 100,
        vfx = { cast = "Karthus_W_Cas" },
        dv = { MagicResistShred = 25, TT_WallWidth = { 700, 800, 900, 1000, 1100, 1200, 1300 }, SlowPercent = { 30, 40, 50, 60, 70, 80, 90 }, WallDuration = 5, DebuffDuration = 5 },
        snd = { cast = "sfx_Karthus_KarthusWallOfPain_OnCast", mis = false, hit = false },
        vo = "vo_Karthus_KarthusWallOfPain_cast3D",
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            local across = Vector(-ctx.dir.Y, ctx.dir.X)
            local half = T.lu(T.calc(sp, "TT_WallWidth", r)) / 2
            local secs = T.calc(sp, "WallDuration", r)
            local w = { a = ctx.point - across * half, b = ctx.point + across * half, left = T.frames(secs), hit = {},
                        slow = T.calc(sp, "SlowPercent", r) / 100, debuff = T.calc(sp, "DebuffDuration", r),
                        fx = { T.vfx("Karthus_W_Wall", { pos = ctx.point, dir = across, track = secs }),
                               T.vfx("Karthus_W_Post", { pos = ctx.point - across * half, track = secs }),
                               T.vfx("Karthus_W_Post", { pos = ctx.point + across * half, track = secs }) } }
            p.walls[#p.walls + 1] = w
            T.play("sfx_Karthus_KarthusWallOfPainSoundDummy_OnBuffActivate", 0.8)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Defile: toggle, mana per second; TotalDPS magic damage within 550 in quarter-second ticks. Passive: a kill
    -- gives back ManaRestoreOnKill mana.
    E = {
        name = "Defile", spell = "KarthusDefile",
        kind = "self",
        cd = 0.5, cost = { 30, 42, 54, 66, 78, 90 }, anim = "karthus_spell3", radius = 550,
        dv = { DamagePerSecond = { 10, 30, 50, 70, 90, 110, 130 }, APRatioPerSecond = 0.2, ManaRestoreOnKill = { 0, 10, 20, 30, 40, 50, 60 }, TickRate = 0.25, ToggleCooldown = 0.5 },
        calc = {
            TotalDPS = function(T, v, c) return v("DamagePerSecond") + v("APRatioPerSecond") * T.ap() end,
        },
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Karthus_KarthusDefileSoundDummy2_cast3D",
        fire = function(T, ctx)
            local K = T.state()
            K.p.defile = { tick = 0, fx = T.vfx("Karthus_E_Defile", { model = true, track = 1e6 }) }
            T.vfx("Karthus_e_Defile_Cas", { model = true })
            T.play("sfx_Karthus_KarthusDefile_OnBuffActivate", 0.8)
            K.s.E.recast = { left = 1e9, text = "on" }
            K.s.E.cd = 0
        end,
        recast = function(T, rc)   -- off (not while Death Defied runs); half a second before it can go on again
            local K = T.state()
            if K.p.dead then return true end
            StopDefile(T)
            K.s.E.cd = T.frames(D.E.dv.ToggleCooldown)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Requiem: a 3 s channel, then TotalDamage to every champion in the room (Isaac's bosses and champion monsters)
    R = {
        name = "Requiem", spell = "KarthusFallenOne",
        kind = "self",
        cd = { 200, 200, 180, 160, 180, 180, 200 }, cost = 100, cast = 0.25, anim = "karthus_spell4_in",
        vfx = { cast = "Karthus_R_Cas" },
        dv = { BaseDamage = { 50, 200, 350, 500, 650, 800, 950 }, APRatio = 0.7, ChannelTime = 3 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Karthus_KarthusFallenOne_OnCast", mis = false, hit = false },
        vo = "vo_Karthus_KarthusFallenOne_cast3D", voChance = 1,
        canCast = function(T, ctx)
            local p = T.state().p
            return not p.dead or (D.passive.dv.PassiveDuration * 30 - p.dead) < T.frames(D.passive.dv.RequiemCutoff)
        end,
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local marks = {}
            for _, e in ipairs(T.enemiesNear(ctx.player.Position, 4000)) do
                if not e.isGrid and T.isChampion(e) then
                    marks[#marks + 1] = { e = e, fx = T.vfx("Karthus_R_Target", { follow = e, height = T.midHeight(e), track = 4 }) }
                end
            end
            T.play("sfx_Karthus_KarthusFallenOneCastSound_OnBuffActivate", 0.9)
            local glow = T.vfx("Karthus_R_Cas_Hand_Glow", { model = true, track = 4 })
            T.channel({ seconds = T.calc(sp, "ChannelTime", r), lock = true, anim = "karthus_spell4_loop",
                onEnd = function(T, ch, reason)
                    T.vfxStop(glow)
                    for _, m in ipairs(marks) do T.vfxStop(m.fx) end
                    if reason then return end
                    ctx.hits = {}
                    for _, e in ipairs(T.enemiesNear(ctx.player.Position, 4000)) do
                        if not e.isGrid and T.isChampion(e) then
                            T.hit(ctx, e)
                            T.vfx("Karthus_R_Explosion", { follow = e, height = T.midHeight(e) })
                        end
                    end
                    T.play("sfx_Karthus_KarthusFallenOneDamageSound_OnBuffActivate", 1)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { walls = {}, slowed = {} } end,
        freeCast = function(T) return T.state().p.dead ~= nil end,
        onLethal = function(T, player)
            local p = T.state().p
            if p.used then return false end
            p.used, p.dead = true, T.frames(D.passive.dv.PassiveDuration)
            p.entColl = player.EntityCollisionClass
            player.EntityCollisionClass = EntityCollisionClass.ENTCOLL_NONE
            p.avatar = T.vfx("Karthus_P_Avatar", { model = true, track = 1e6 })
            T.play("sfx_Karthus_KarthusDeathDefiedBuff_OnBuffActivate", 1)
            T.vo("vo_Karthus_Death3D", 1)
            SwapAnims(true)
            T.recache()
            return true
        end,
        ignoreHit = function(T) return T.state().p.dead ~= nil end,
        ghost = function(T) return T.state().p.dead ~= nil end,
        speedMult = function(T) return T.state().p.dead and 0.01 or 1 end,
        pose = function(T, player, dt)
            local p = T.state().p
            if not p.dead or T.locked() or T.S.action then return nil end
            p.idleT = (p.idleT or 0) + dt
            return "karthus_passive_idle", p.idleT, 0
        end,
        onKill = function(T, player)
            local r = T.rank("E")
            if r > 0 then T.restoreMana(T.calc(D.E, "ManaRestoreOnKill", r)) end
        end,
        tick = function(T, player)
            local p, K = T.state().p, T.state()
            -- Death Defied
            if p.dead then
                T.H.hp = 0
                T.stopMoving()
                T.S.attackTarget, T.S.swing = nil, nil
                player.Velocity = Vector(0, 0)
                p.dead = p.dead - 1
                if p.dead <= 0 then
                    p.dead = nil
                    T.vfxStop(p.avatar); p.avatar = nil
                    StopDefile(T)
                    SwapAnims(false)
                    player.EntityCollisionClass = p.entColl or EntityCollisionClass.ENTCOLL_ALL
                    T.vfx("Karthus_P_Death_Fade", { model = true })
                    T.play("sfx_Karthus_KarthusDeathDefiedBuff_OnBuffDeactivate", 1)
                    T.recache()
                    T.finishDeath(player)
                    return
                end
            end
            -- Defile: mana per second, a tick every quarter second
            local d = p.defile
            if d then
                local e_, r = D.E, T.rank("E")
                if not T.spend(e_.cost[math.max(1, r)] / T.FPS) then StopDefile(T); K.s.E.cd = T.frames(e_.dv.ToggleCooldown)
                else
                    d.tick = d.tick - 1
                    if d.tick <= 0 then
                        d.tick = T.frames(e_.dv.TickRate)
                        local amt = T.calc(e_, "TotalDPS", r) * e_.dv.TickRate
                        for _, e in ipairs(T.enemiesNear(player.Position, T.lu(e_.radius))) do
                            if not e.isGrid then
                                T.damage(player, e, amt, "magic")
                                if T.frame() % 15 == 0 then T.vfx("Karthus_E_Tar_Hit", { follow = e, height = T.midHeight(e) }) end
                            end
                        end
                    end
                end
            end
            -- Wall of Pain
            for i = #p.walls, 1, -1 do
                local w = p.walls[i]
                w.left = w.left - 1
                if w.left <= 0 then
                    for _, f in ipairs(w.fx) do T.vfxStop(f) end
                    table.remove(p.walls, i)
                else
                    local ab = w.b - w.a
                    local len2 = ab:LengthSquared()
                    for _, e in ipairs(T.enemiesNear((w.a + w.b) * 0.5, math.sqrt(len2) / 2 + 60)) do
                        local h = GetPtrHash(e)
                        if not e.isGrid and not w.hit[h] then
                            local t = math.max(0, math.min(1, (e.Position - w.a):Dot(ab) / len2))
                            if e.Position:Distance(w.a + ab * t) <= T.lu(D.W.radius) / 2 + e.Size then
                                w.hit[h] = true
                                p.slowed[#p.slowed + 1] = { e = e, left = T.frames(w.debuff), total = T.frames(w.debuff), amt = w.slow }
                                T.vfx("Karthus_W_Tar_Slow", { follow = e, height = 0, track = w.debuff })
                            end
                        end
                    end
                end
            end
            for i = #(p.slowed or {}), 1, -1 do
                local s = p.slowed[i]
                s.left = s.left - 1
                if s.left <= 0 or not T.validTarget(s.e) then table.remove(p.slowed, i)
                elseif s.left % 3 == 0 then T.slow(s.e, s.amt * s.left / s.total, 0.15) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.walls, p.slowed = {}, {}
            if p.defile then p.defile.fx = T.vfx("Karthus_E_Defile", { model = true, track = 1e6 }) end
            if p.dead then p.avatar = T.vfx("Karthus_P_Avatar", { model = true, track = 1e6 }) end
        end,
    },
})
D = kit.def
