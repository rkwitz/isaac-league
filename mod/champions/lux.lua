-- Lux. Numbers from ../reference/league/lux (scripts/champ_info.py lux), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D
local function Marked(T, e)
    local K = T.state()
    return K and K.p.marks and K.p.marks[GetPtrHash(e)] ~= nil
end
local function Mark(T, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p = T.state().p
    local h = GetPtrHash(e)
    local m = p.marks[h]
    if m then T.vfxStop(m.fx) end
    p.marks[h] = { e = e, left = T.frames(D.passive.dv.DebuffDuration), fx = T.vfx("Lux_P_debuff", { follow = e, height = T.midHeight(e) }) }
end
-- Illumination's detonation
local function Detonate_mark(T, player, e)
    local p = T.state().p
    local h = GetPtrHash(e)
    local m = p.marks[h]
    if not m then return end
    T.vfxStop(m.fx); p.marks[h] = nil
    T.damage(player, e, T.calc(D.passive, "TotalDamage", 1), "magic")
    T.vfx("Lux_P_tar", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Lux_LuxIlluminationPassive_hit", 0.9)
end
-- Lucent Singularity going off: damage and a lingering slow inside, then the zone is gone
local function Detonate(T, ctx, z)
    if not z or z.left <= 0 then return end
    local K = T.state()
    local sp, r = D.E, T.rank("E")
    local c = z.ctx
    T.vfx("Lux_E_tar_nova", { pos = z.pos })
    c.hits, c.hitSnd = {}, nil
    for _, e in ipairs(T.enemiesNear(z.pos, z.radius)) do
        if not e.isGrid then
            T.hit(c, e)
            T.slow(e, T.calc(sp, "SlowPercent", r) / 100, T.calc(sp, "SlowLingerDuration", r))
        end
    end
    z.left = 0
end
local kit = T.define("lux", {
    base = { hp = 580, hpLvl = 99, regen = 5.5, regenLvl = 0.55, ad = 54, adLvl = 3.3, armor = 21, armorLvl = 5.2, mr = 30, mrLvl = 1.3, ms = 330, range = 550, as = 0.669, asLvl = 0.03, windupOffset = -0.1437 },
    mana = { 440, 23.5, 1.8, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "lux_idle1", run = "lux_run", death = "lux_death", runSpeed = 363.7,   -- the run clip's own speed (feet) x skin scale
        spawn = "lux_npe_spawn",   -- played in the recall arrival beam
        len = {
            lux_attack1 = 1.03, lux_attack2 = 1.03, lux_channel = 1.03, lux_channel_windup = 1.03,
            lux_crit = 1.03, lux_dance_60fps = 37.37, lux_death = 2.03, lux_idle1 = 1.1,
            lux_idle2_60fps = 10.37, lux_idle3 = 5.7, lux_idle4 = 7.63, lux_joke = 3.87,
            lux_laugh_60fps = 12.03, lux_npe_spawn = 2.7, lux_run = 4.83, lux_spell1 = 1.03,
            lux_spell2 = 1.03, lux_spell3 = 1.03, lux_spell4 = 2.03, lux_taunt = 6.5,
        },
        impact = { lux_attack1 = 7.5, lux_attack2 = 7.5, lux_crit = 7.5 },   -- castFrame
    },
    attack = {
        anims = { "lux_attack1", "lux_attack2" }, crit = "lux_crit",
        snd = { "sfx_Lux_LuxBasicAttack", "sfx_Lux_LuxBasicAttack2" },
        missile = { vfx = "Lux_BA_mis", speed = 1600 },
        hit = "Lux_BA_tar", critHit = "Lux_BA_tar_crit",
    },
    greet = "vo_Lux_Move2DFirst",
    killVo = "vo_Lux_Kill3DGeneral",
    -- Illumination: her ability hits mark enemies for 6 s; her next attack on a marked enemy detonates it for
    -- TotalDamage magic damage
    passive = {
        name = "Illumination",
        dv = { DebuffDuration = 6, APRatio = 0.35 },
        calc = {
            TotalDamage = function(T, v, c) return T.levelTable({ 30, 40, 50, 60, 70, 80, 90, 100, 110, 120, 130, 140, 150, 160, 170, 180, 190, 200 }) + v("APRatio") * T.ap() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Light Binding: a ball of light (1300) that roots the first two enemies for 2 s and damages each
    Q = {
        name = "Light Binding", spell = "LuxLightBinding",
        kind = "line",
        cd = 10, cost = 50, cast = 0.25, anim = "lux_spell1", range = 1300, width = 70, speed = 1200,
        vfx = { cast = "Lux_Q_cas", mis = "Lux_Q_mis" },
        dv = { BaseDamage = { 40, 80, 120, 160, 200, 240, 280 }, APRatio = 0.75, RootDuration = 2, MaxTargets = 2 },
        calc = {
            TotalDamageTT = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        snd = { cast = "sfx_Lux_LuxLightBinding_OnCast", mis = "sfx_Lux_LuxLightBindingDummy_OnMissileLaunch", hit = false },
        vo = "vo_Lux_LuxLightBinding_cast3D",
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local n = 0
            local m
            local spec = { onHit = function(_, c, e)
                if n >= T.calc(sp, "MaxTargets", r) then return end
                n = n + 1
                local dealt = T.damage(c.player, e, T.calc(sp, "TotalDamageTT", r), "magic")
                T.root(e, T.calc(sp, "RootDuration", r))
                T.vfx("Lux_Q_tar", { follow = e, height = 0, track = T.calc(sp, "RootDuration", r) })
                T.play("sfx_Lux_LuxLightBinding_OnBuffActivate", 0.9)
                if n == 1 then T.vo("vo_Lux_LuxLightBindingMis_hit3D", 0.4) end
                Mark(T, e)
                if n >= T.calc(sp, "MaxTargets", r) and m then m.left = 0 end
            end }
            ctx.hits = {}
            m = T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, pierce = true, spec = spec })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Prismatic Barrier: her wand flies 1175 and back, shielding her TotalShieldTT for 2.5 s on the way out and again
    -- when it returns
    W = {
        name = "Prismatic Barrier", spell = "LuxPrismaticWave",
        kind = "line",
        cd = { 12, 12, 11.5, 11, 10.5, 10, 9.5 }, cost = { 60, 65, 70, 75, 80, 85 }, cast = 0.25, anim = "lux_spell2", range = 1175, width = 110, speed = 2200,
        dv = { BaseShieldAmount = { 25, 40, 55, 70, 85, 100, 115 }, APRatio = 0.4, ShieldDuration = 2.5 },
        calc = {
            TotalShieldTT = function(T, v, c) return v("BaseShieldAmount") + v("APRatio") * T.ap() end,
        },
        snd = { cast = "sfx_Lux_LuxPrismaticWave_OnCast", mis = "sfx_Lux_LuxPrismaticWaveMissile_OnMissileLaunch", hit = false },
        vo = "vo_Lux_LuxPrismaticWave_cast3D",
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            local function shield()
                T.shield(T.calc(sp, "TotalShieldTT", r), T.calc(sp, "ShieldDuration", r))
                T.vfx("Lux_W_tar_shield", { model = true })
                T.play("sfx_Lux_LuxPrismaticWaveShieldSelf_buffactivate", 0.8)
            end
            shield()
            local m = T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, pierce = true, vfx = "Lux_W_mis", spec = {} })
            m.onEnd = function(_, c, pos)
                -- the way back: home in on her
                local back = { pos = pos, t = 0 }
                T.state().p.wand = back
                back.fx = T.vfx("Lux_W_mis_return", { pos = pos, dir = T.dirTo(pos, player.Position), track = 3 })
                back.done = shield
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Lucent Singularity: a light zone (radius 310) at a point within 1100 slows by SlowPercent for 5 s; it detonates
    -- then, or when she presses E again, for TotalDamageTT and a 1 s lingering slow
    E = {
        name = "Lucent Singularity", spell = "LuxLightStrikeKugel",
        kind = "circle",
        cd = { 10, 10, 9.5, 9, 8.5, 8, 8 }, cost = { 70, 80, 90, 100, 110, 110 }, cast = 0.25, anim = "lux_spell3", range = 1100, radius = 310, speed = 1200,
        vfx = { mis = "Lux_E_mis", hit = "Lux_E_tar_hit" },
        dv = { VisionRadius = 650, SlowLingerDuration = 1, SlowPercent = { 20, 25, 30, 35, 40, 45, 50 }, SlowZoneDuration = 5, BaseDamage = { 20, 65, 115, 165, 215, 265, 315 }, Effect4Amount = 310 },
        calc = {
            TotalDamageTT = function(T, v, c) return v("BaseDamage") + 0.8 * T.ap() end,
        },
        dmg = { calc = "TotalDamageTT", type = "magic" },
        snd = { cast = "sfx_Lux_LuxLightStrikeKugel_OnCast", mis = "sfx_Lux_LuxLightStrikeKugel_OnMissileLaunch", hit = "sfx_Lux_LuxLightStrikeKugel_hit" },
        vo = "vo_Lux_LuxLightStrikeKugel_cast3D",
        fire = function(T, ctx)
            local sp, r, K, player = ctx.sp, ctx.rank, T.state(), ctx.player
            local to = ctx.point
            local fly = math.max(1, T.frames(to:Distance(player.Position) / T.lu(sp.speed)))
            local slow = T.calc(sp, "SlowPercent", r) / 100
            local z
            z = T.zone(ctx, to, { radius = sp.radius, delay = fly / T.FPS, seconds = T.calc(sp, "SlowZoneDuration", r), every = 0.2,
                spec = false, vfx = "Lux_E_tar_aoe_green",
                onLand = function()
                    T.play("sfx_Lux_LuxLightStrikeKugel_buffactivate", 0.8)
                    K.s.E.recast = { left = T.frames(T.calc(sp, "SlowZoneDuration", r)) - 2, zone = z,   -- goes off just before the zone ends
                        onExpire = function() Detonate(T, ctx, z) end }
                end,
                onTick = function(_, _, zz) for _, e in ipairs(T.enemiesNear(zz.pos, zz.radius)) do T.slow(e, slow, 0.25) end end })
            T.vfx("Lux_E_mis", { pos = player.Position, dir = ctx.dir, track = fly / T.FPS })
            K.p.eZone = z
        end,
        recast = function(T, rc)
            T.state().s.E.recast = nil
            Detonate(T, nil, rc.zone)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Final Spark: after 1.375 s, a ray of light 3400 long and 190 wide; it detonates and re-applies Illumination.
    -- Kills of champions (Isaac's bosses and champion monsters) refund ResetPercent of its cooldown.
    R = {
        name = "Final Spark", spell = "LuxR",
        kind = "line",
        cd = { 60, 60, 50, 40, 40, 40, 30 }, cost = 100, cast = 1.375, anim = "lux_spell4", range = 3400, width = 100,   -- wiki 200 edge to edge (the bin line is 190)
        vfx = { cast = "Lux_R_cas" },
        dv = { Damage = { 200, 300, 400, 500, 600, 700, 800 }, ResetPercent = { 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8 }, ResetAssistWindow = 1.75 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + 1.2 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Lux_LuxR_OnCast", mis = false, hit = false },
        vo = "vo_Lux_LuxR_cast3D", voChance = 1,
        fire = function(T, ctx)
            local sp, r, player, K = ctx.sp, ctx.rank, ctx.player, T.state()
            local len = T.lu(sp.range)
            local far = player.Position + ctx.dir * len
            T.vfx("Lux_R_mis_beam", { pos = player.Position, dir = ctx.dir, targetPos = far, height = 60, track = 1 })
            T.vfx("Lux_R_mis_beam_middle", { pos = player.Position + ctx.dir * (len / 2), dir = ctx.dir, height = 60, track = 1 })
            T.play("sfx_Lux_LuxRBeam_beammiddle", 1)
            ctx.hits = {}
            for _, e in ipairs(T.inLine(player.Position, ctx.dir, len, T.lu(sp.width))) do
                if not e.isGrid then
                    if Marked(T, e) then Detonate_mark(T, player, e) end
                    T.hit(ctx, e)
                    T.vfx("Lux_R_tar", { follow = e, height = T.midHeight(e) })
                    K.p.rMark[GetPtrHash(e)] = T.frame()
                end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { marks = {}, rMark = {} } end,
        onSpellHit = function(T, ctx, e) Mark(T, e) end,
        onAutoHit = function(T, player, t) if Marked(T, t) then Detonate_mark(T, player, t) end end,
        onKill = function(T, player, npc)
            local K = T.state()
            local f = K.p.rMark[GetPtrHash(npc)]
            if f and T.isChampion(npc) and T.frame() - f <= T.frames(D.R.dv.ResetAssistWindow) then
                K.s.R.cd = math.floor(K.s.R.cd * (1 - T.calc(D.R, "ResetPercent", T.rank("R"))))
            end
        end,
        tick = function(T, player)
            local p = T.state().p
            for h, m in pairs(p.marks) do
                m.left = m.left - 1
                if m.left <= 0 or not T.validTarget(m.e) then T.vfxStop(m.fx); p.marks[h] = nil end
            end
            -- Prismatic Barrier's wand on its way back
            local w = p.wand
            if w then
                w.t = w.t + 1
                local d = player.Position - w.pos
                local step = T.lu(math.min(2400, 50 + 1800 * w.t / T.FPS)) / T.FPS
                if d:Length() <= step + player.Size then
                    T.vfxStop(w.fx); p.wand = nil
                    w.done()
                else
                    w.pos = w.pos + d * (step / d:Length())
                    T.moveVfx(w.fx, w.pos, d:Normalized())
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.marks, p.wand = {}, nil
        end,
    },
})
D = kit.def
