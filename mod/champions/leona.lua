-- Leona. Numbers from ../reference/league/leona (scripts/champ_info.py leona), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local LE = {}
-- Eclipse's end: magic damage within 450; if it hits, her armor and MR last 3 s more
function LE.eclipse(player)
    local p = T.state().p
    local w = p.w
    if not w then return end
    p.w = nil
    T.vfxStop(w.fx)
    local sp, r = D.W, w.ctx.rank
    w.ctx.hits = {}
    local hit = false
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.Radius))) do
        if not e.isGrid then
            hit = true
            T.hit(w.ctx, e, 1, { dmg = sp.dmg, vfx = { hit = "Leona_W_tar" }, snd = { hit = false } })
        end
    end
    T.vfx(hit and "Leona_W_cas_hit" or "Leona_W_cas_fail", { model = true })
    T.play(hit and "sfx_Leona_LeonaSolarBarrier_hit" or "sfx_Leona_LeonaSolarBarrier_hitwhiff", 0.9)
    if hit then
        T.play("sfx_Leona_LeonaSolarBarrier2_OnBuffActivate", 0.7)
        local fx = T.vfx("Leona_W_buf_2", { model = true, track = sp.dv.ArmorMRDuration })
        T.buff("W", { armor = T.calc(sp, "BonusArmorTooltip", r), mr = T.calc(sp, "BonusMRTooltip", r), seconds = sp.dv.ArmorMRDuration,
            onEnd = function() T.vfxStop(fx) end })
    end
end

local kit = T.define("leona", {
    base = { hp = 646, hpLvl = 101, regen = 8.5, regenLvl = 0.85, ad = 60, adLvl = 3, armor = 43, armorLvl = 4.8, mr = 32, mrLvl = 2.05, ms = 335, range = 125, as = 0.625, asLvl = 0.029, windupOffset = -0.0708 },
    mana = { 302, 40, 1.2, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "leona_idle1", run = "leona_run", death = "leona_death_60fps", runSpeed = 436.2,   -- the run clip's own speed (feet) x skin scale
        len = {
            leona_attack1 = 1.03, leona_attack2 = 1.03, leona_attack3 = 1.03, leona_channel = 1.03,
            leona_channel_windup = 1.03, leona_crit = 1.03, leona_dance = 6.37, leona_death_60fps = 9.1,
            leona_idle1 = 6.73, leona_idle2_60fps = 8.97, leona_idle3 = 5.77, leona_joke_60fps = 10.67,
            leona_laugh = 4.53, leona_run = 1.03, leona_spell1 = 0.93, leona_spell2 = 1.03,
            leona_spell2_attack = 1.03, leona_spell2_idle = 5.03, leona_spell2_run = 1.3, leona_spell3 = 1.13,
            leona_spell4 = 1.03, leona_taunt_60fps = 6.97,
        },
        impact = { leona_spell1 = 7.5, leona_spell2_attack = 11, leona_attack1 = 11, leona_attack2 = 11, leona_attack3 = 11, leona_crit = 10 },   -- castFrame
    },
    attack = {
        anims = { "leona_attack1", "leona_attack2", "leona_attack3" }, crit = "leona_crit",
        snd = { "sfx_Leona_LeonaBasicAttack", "sfx_Leona_LeonaBasicAttack2", "sfx_Leona_LeonaBasicAttack3" },
    },
    greet = "vo_Leona_Move2DStandard",
    killVo = "vo_Leona_Laugh3DGeneral",
    -- Sunlight's mark only pays out to her allies' damage: solo it has nothing to do
    passive = {
        name = "Sunlight",
        dv = { MarkDuration = 2.5 },
        calc = {
            TotalDamage = function(T, v, c) return T.levelTable({ 32, 39, 46, 53, 60, 67, 74, 81, 88, 95, 102, 109, 116, 123, 130, 137, 144, 151 }) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Shield of Daybreak: an attack reset; her next attack within 6 s (+50 range) adds TotalDamageTooltip magic and
    -- stuns 1 s
    Q = {
        name = "Shield of Daybreak", spell = "LeonaShieldOfDaybreak",
        kind = "self",
        cd = 5, cost = { 30, 35, 40, 45, 50, 55 },
        dv = { StunDuration = 1, BaseDamage = { 10, 10, 35, 60, 85, 110, 135 }, Effect1Amount = 1, Effect2Amount = { 10, 10, 35, 60, 85, 110, 135 }, Window = 6, BonusRange = 50 },
        calc = {
            TotalDamageTooltip = function(T, v, c) return v("BaseDamage") + 0.3 * T.ap() end,
        },
        snd = { cast = "sfx_Leona_LeonaShieldOfDaybreak_OnCast", mis = false, hit = false },
        empower = {
            seconds = 6, range = 50, dmgType = "magic", anim = "leona_spell1", snd = "sfx_Leona_LeonaShieldOfDaybreakAttack",
            dmg = function(T, rank, ctx) return T.calc(ctx.sp, "TotalDamageTooltip", rank) end,
            onHit = function(T, ctx, e)
                T.stun(e, ctx.sp.dv.StunDuration)
                T.vfx("Leona_Q_tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Leona_LeonaShieldOfDaybreakAttack_hit", 0.9)
                T.vo("vo_Leona_LeonaShieldOfDaybreakAttack_cast3D", 0.6)
                local p = T.state().p
                T.vfxStop(p.qFx); p.qFx = nil
            end,
        },
        onFire = function(T, ctx)
            local p = T.state().p
            T.play("sfx_Leona_LeonaShieldOfDaybreak_OnBuffActivate", 0.8)
            T.vfxStop(p.qFx)
            p.qFx = T.vfx("Leona_Q_cas", { model = true, track = ctx.sp.dv.Window })
            T.S.attackCooldown = 0
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Eclipse: for 3 s she takes FlatDamageReduction less from each hit (at most half of it) and gains armor and MR;
    -- then it bursts (LE.eclipse)
    W = {
        name = "Eclipse", spell = "LeonaSolarBarrier",
        kind = "self",
        cd = { 14, 14, 13, 12, 11, 10, 9 }, cost = 60, radius = 450,
        dv = { FlatDamageReduction = { 4, 8, 12, 16, 20, 24, 28 }, FlatDamageReductionMax = 0.5, APRatio = 0.4, ExplosionBaseDamage = { 25, 55, 85, 115, 145, 175, 205 }, MRBaseBonus = { 12.5, 20, 27.5, 35, 42.5, 50, 57.5 }, ArmorBaseBonus = { 12.5, 20, 27.5, 35, 42.5, 50, 57.5 }, ArmorMRDuration = 3, Effect1Amount = { 45, 55, 85, 115, 145, 175, 175 }, Effect2Amount = { 20, 20, 27.5, 35, 42.5, 50, 50 }, Effect3Amount = 3, Effect4Amount = { 20, 20, 27.5, 35, 42.5, 50, 50 }, Radius = 450 },
        calc = {
            BonusArmorTooltip = function(T, v, c) return v("ArmorBaseBonus") + 0.2 * T.bonusArmor() end,
            BonusMRTooltip = function(T, v, c) return v("MRBaseBonus") + 0.2 * T.bonusMr() end,
            TotalDamageTooltip = function(T, v, c) return v("ExplosionBaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamageTooltip", type = "magic" },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            local secs = sp.dv.ArmorMRDuration
            T.play("sfx_Leona_LeonaSolarBarrier_OnBuffActivate", 0.8)
            T.endBuff("W")
            T.buff("W", { armor = T.calc(sp, "BonusArmorTooltip", r), mr = T.calc(sp, "BonusMRTooltip", r), seconds = secs })
            p.w = { ctx = ctx, left = T.frames(secs), fx = T.vfx("Leona_W_buf_1", { model = true, track = secs }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Zenith Blade: a sword of light (900, 140 wide, 2000 speed) through every enemy for magic damage; if it struck a
    -- champion she dashes to the last one (its speed isn't in the data: 2000 here) and Roots it 0.5 s
    E = {
        name = "Zenith Blade", spell = "LeonaZenithBlade",
        kind = "line",
        cd = { 13, 12, 10.5, 9, 7.5, 6, 6 }, cost = { 40, 45, 50, 55, 60, 65 }, cast = 0.25, anim = "leona_spell3", range = 900, width = 140, speed = 2000,
        dv = { BaseDamage = { 10, 50, 90, 130, 170, 210, 250 }, RootDuration = 0.5, Effect1Amount = { 10, 50, 90, 130, 170, 210, 250 }, Effect2Amount = 0.5, DashSpeed = 2000 },
        calc = {
            TotalDamageTooltip = function(T, v, c) return v("BaseDamage") + 0.4 * T.ap() end,
        },
        dmg = { calc = "TotalDamageTooltip", type = "magic" },
        snd = { mis = "sfx_Leona_LeonaZenithBladeMissile_OnMissileLaunch", hit = false },
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            T.vo("vo_Leona_LeonaZenithBlade_cast3D")
            local last
            local m = T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, pierce = true, vfx = "Leona_E_mis_weapon", height = 50,
                spec = { dmg = sp.dmg, vfx = { hit = "Leona_E_tar" }, snd = { hit = "sfx_Leona_LeonaZenithBladeMissile_hit" },
                    onHit = function(T, c, e) if not e.isGrid and T.isChampion(e) then last = e end end } })
            m.onEnd = function(T, c)
                if not last or not T.validTarget(last) then return end
                T.root(last, sp.dv.RootDuration)
                T.play("sfx_Leona_LeonaZenithBladeMissile_hitchampion", 0.9)
                T.play("sfx_Leona_LeonaZenithBladeDash_missilelaunch", 0.8)
                local trail = T.vfx("Leona_E_mis_dash", { model = true, track = 2 })
                T.dash(c, last.Position, sp.dv.DashSpeed, { target = last, onEnd = function(T, cc, pos)
                    T.vfxStop(trail)
                    T.vfx("Leona_E_cas_arrive", { pos = pos })
                    T.play("sfx_Leona_LeonaZenithBladeDash_hit", 0.8)
                end })
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Solar Flare: 0.625 s after the cast, a flare at a point within 1200: ExplosionCalculatedDamage magic within 325
    -- and an 80% slow for 1.75 s; within 175 of the centre a 1.75 s stun instead (the wiki's hitboxes; the bin's
    -- indicator shows 120)
    R = {
        name = "Solar Flare", spell = "LeonaSolarFlare",
        kind = "circle",
        cd = { 90, 90, 75, 60, 90, 90, 150 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.25, anim = "leona_spell4", range = 1200, radius = 325,
        vfx = { cast = "Leona_R_cas" },
        dv = { OnHitBaseDamage = { 20, 30, 40, 50, 60, 70, 80 }, OnHitStacks = { 2, 3, 4, 5, 6, 7, 8 }, OnHitDuration = 5, AttackRangeIncrease = 100, OnHitAPRatio = 0.15, ExplosionBaseDamage = { 75, 150, 225, 300, 375, 450, 525 }, ExplosionAPRatio = 0.8, SlowPercent = 80, CCDuration = 1.75, Effect4Amount = { 0, 100, 100, 100, 100, 100, 100 }, Effect5Amount = { 0, 3, 3, 3, 3, 3, 3 }, Delay = 0.625, InnerRadius = 175 },
        calc = {
            ExplosionCalculatedDamage = function(T, v, c) return v("ExplosionBaseDamage") + v("ExplosionAPRatio") * T.ap() end,
        },
        dmg = { calc = "ExplosionCalculatedDamage", type = "magic" },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local pos = ctx.point
            T.vo("vo_Leona_LeonaSolarFlare_cast3D")
            T.vfx("Leona_R_hit_aoe_red", { pos = pos, track = sp.dv.Delay })
            T.zone(ctx, pos, { radius = sp.radius, delay = sp.dv.Delay,
                spec = { dmg = sp.dmg, vfx = { hit = "Leona_R_tar" }, snd = { hit = "sfx_Leona_LeonaSolarFlare_hit" }, onHit = function(T, c, e)
                    if e.isGrid then return end
                    if e.Position:Distance(pos) <= T.lu(sp.dv.InnerRadius) + (e.Size or 0) then T.stun(e, sp.dv.CCDuration)
                    else T.slow(e, sp.dv.SlowPercent / 100, sp.dv.CCDuration) end
                end },
                onLand = function(T, c, z)
                    T.vfx("Leona_R_hit_impact", { pos = pos })
                    T.play("sfx_Leona_LeonaSolarFlare_buffactivate", 0.9)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = {} end,
        mitigate = function(T, player, dmg)
            local w = T.state().p.w
            if not w then return dmg end
            return dmg - math.min(T.calc(D.W, "FlatDamageReduction", w.ctx.rank), dmg * D.W.dv.FlatDamageReductionMax)
        end,
        locomotion = function(T, moving)
            if T.state().p.w then return moving and "leona_spell2_run" or "leona_spell2_idle", D.anims.runSpeed end
        end,
        attackAnim = function(T, n, player, t)
            if T.state().p.w and not T.state().empower then return "leona_spell2_attack", "sfx_Leona_LeonaBasicAttack" end
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.w then
                p.w.left = p.w.left - 1
                if p.w.left <= 0 then LE.eclipse(player) end
            end
            if p.qFx and not T.state().empower then T.vfxStop(p.qFx); p.qFx = nil end
        end,
        newRoom = function(T) local p = T.state().p; p.qFx = nil; if p.w then p.w.fx = nil end end,
    },
}) D = kit.def
