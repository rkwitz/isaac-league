-- Amumu. Numbers from ../reference/league/amumu (scripts/champ_info.py amumu), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

-- Cursed Touch's curse: refreshed to its full 3 s
local function Curse(T, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p = T.state().p
    local h = GetPtrHash(e)
    local c = p.curse[h]
    if not c then
        c = { e = e, fx = T.vfx("Amumu_P_Shred_Maintain", { follow = e, height = T.midHeight(e), track = 1e6 }) }
        p.curse[h] = c
    end
    c.left = T.frames(D.passive.dv.DebuffDuration)
end

-- Despair off
local function StopCry(T)
    local K = T.state()
    local cry = K.p.cry
    if cry then T.vfxStop(cry.fx); T.vfxStop(cry.pool) end
    K.p.cry = nil
    K.s.W.recast = nil
    T.play("sfx_Amumu_AuraofDespair_OnBuffDeactivate", 0.7)
end

local kit = T.define("amumu", {
    base = { hp = 685, hpLvl = 94, regen = 9, regenLvl = 0.85, ad = 57, adLvl = 3.8, armor = 33, armorLvl = 4, mr = 32, mrLvl = 2.05, ms = 335, range = 125, as = 0.736, asLvl = 0.0218, windupOffset = -0.0662 },
    mana = { 285, 40, 1.48, 0.11 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "amumu_idle1", run = "amumu_run", death = "amumu_death", runSpeed = 174.9,   -- the run clip's own speed (feet) x skin scale
        len = {
            amumu_attack1 = 0.83, amumu_attack2 = 0.83, amumu_channel = 1.03, amumu_channel_windup = 1.03,
            amumu_crit = 0.83, amumu_dance = 2.2, amumu_death = 1.93, amumu_idle1 = 1.3,
            amumu_idle2 = 2.53, amumu_laugh = 2.13, amumu_run = 0.6, amumu_spell1 = 1,
            amumu_spell2 = 0.4, amumu_spell3 = 1.13, amumu_spell4 = 1.5, amumu_taunt = 3.6,
        },
        impact = { amumu_attack1 = 11, amumu_attack2 = 11, amumu_crit = 11 },   -- castFrame
    },
    attack = {
        anims = { "amumu_attack1", "amumu_attack2" }, crit = "amumu_crit",
        snd = { "sfx_Amumu_AmumuBasicAttack", "sfx_Amumu_AmumuBasicAttack2" },
        hit = "Amumu_BA_tar", critHit = "Amumu_BA_tar_crit",
    },
    greet = "vo_Amumu_Move2DStandard",
    killVo = "vo_Amumu_Laugh3DGeneral",
    -- Cursed Touch: attacks curse for 3 s; cursed enemies take 10% more of any magic damage as true damage
    passive = {
        name = "Cursed Touch",
        dv = { DebuffDuration = 3, DamageAmp = 0.1 },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bandage Toss: a bandage (1100 at 2000, 80 wide); the first enemy hit takes damage and is stunned (a freeze),
    -- and he pulls himself to it at 1800. Two charges.
    Q = {
        name = "Bandage Toss", spell = "BandageToss",
        kind = "line",
        cd = 3, cost = 50, cast = 0.25, anim = "amumu_spell1", range = 1100, width = 80, speed = 2000,
        charges = 2, chargeCd = "AmmoRechargeTime",
        vfx = { mis = "Amumu_Q_mis", hit = "Amumu_Q_Tar" },
        dv = { BaseDamage = { 45, 70, 95, 120, 145, 170, 195 }, StunDuration = 1, DashSpeed = 1800, AmmoRechargeTime = { 16, 16, 15, 14, 13, 12, 12 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.85 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Amumu_BandageToss_OnCast", mis = "sfx_Amumu_BandageToss_missilelaunch", hit = "sfx_Amumu_BandageToss_hit" },
        vo = "vo_Amumu_BandageToss_cast3D",
        fire = function(T, ctx)
            local sp = ctx.sp
            ctx.hits = {}
            T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, onArrive = function(T, c, e)
                T.hit(c, e)
                if e.isGrid or not T.validTarget(e) then return end
                T.stun(e, T.calc(c.sp, "StunDuration", c.rank))
                local beam = T.vfx("Amumu_Q_beam", { model = true, target = e, targetHeight = T.midHeight(e), track = 2 })
                local fly = T.vfx("Amumu_Q_Fly", { model = true, track = 2 })
                T.dash(c, e.Position, T.calc(c.sp, "DashSpeed", c.rank), { target = e,
                    onEnd = function() T.vfxStop(beam); T.vfxStop(fly) end })
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Despair: toggle, 8 mana a second: every second BaseDamage + TotalHealthDamage% max health magic damage within
    -- 300, refreshing Curse
    W = {
        name = "Despair", spell = "AuraofDespair",
        kind = "self",
        cd = 1, cost = 8, anim = "amumu_crit", radius = 300,
        dv = { BaseDamage = 10, HealthDamage = { 0.75, 1, 1.25, 1.5, 1.75, 2, 2.25 }, APRatio = 0.005, TickRate = 1, ToggleCooldown = 1 },
        calc = {
            TotalHealthDamage = function(T, v, c) return v("HealthDamage") + v("APRatio") * T.ap() end,
        },
        snd = { cast = false, mis = false, hit = false },
        fire = function(T, ctx)
            local K = T.state()
            K.p.cry = { tick = 0, fx = T.vfx("Amumu_W_Despair_Buf", { model = true, track = 1e6 }),
                        pool = T.vfx("Amumu_W_Despairpool_tar", { model = true, track = 1e6 }) }
            T.play("sfx_Amumu_AuraofDespair_OnBuffActivate", 0.7)
            K.s.W.recast = { left = 1e9, text = "on" }
            K.s.W.cd = 0
        end,
        recast = function(T, rc)   -- off; the toggle has a 1 s cooldown
            local K = T.state()
            StopCry(T)
            K.s.W.cd = T.frames(D.W.dv.ToggleCooldown)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Tantrum: passive, physical hits on him are DamageReduction smaller (at most halved) and take 0.75 s off its
    -- cooldown; active, magic damage within 350
    E = {
        name = "Tantrum", spell = "Tantrum",
        kind = "self",
        cd = { 10, 9, 8, 7, 6, 5, 4 }, cost = 35, cast = 0.25, anim = "amumu_crit", radius = 350,
        vfx = { cast = "Amumu_E_Tantrum_cas", hit = "Amumu_E_Tantrum_Tar" },
        dv = { FlatDamageReductionMax = 0.5, BaseDamage = { 35, 65, 95, 125, 155, 185, 215 }, BaseDamageReduction = { 0, 5, 7, 9, 11, 13, 15 }, CDROnHit = 0.75 },
        calc = {
            DamageReduction = function(T, v, c) return v("BaseDamageReduction") + 0.03 * T.bonusArmor() + 0.03 * T.bonusMr() end,
            TantrumDamage = function(T, v, c) return v("BaseDamage") + 0.5 * T.ap() end,
        },
        dmg = { calc = "TantrumDamage", type = "magic" },
        snd = { cast = "sfx_Amumu_Tantrum_OnCast", mis = false, hit = "sfx_Amumu_Tantrum_hit" },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Curse of the Sad Mummy: everything within 550 is stunned (a freeze) 1.5 s, damaged and cursed
    R = {
        name = "Curse of the Sad Mummy", spell = "CurseoftheSadMummy",
        kind = "self",
        cd = { 150, 150, 125, 100, 100, 100, 100 }, cost = 100, cast = 0.25, anim = "amumu_spell4", radius = 550,
        vfx = { cast = "Amumu_R_cas_01", hit = "Amumu_R_CurseBandages_Tar" },
        dv = { RDamage = { 100, 200, 300, 400, 500, 600, 700 }, RDuration = 1.5, RCoefficient = 0.8 },
        calc = {
            RCalculatedDamage = function(T, v, c) return v("RDamage") + v("RCoefficient") * T.ap() end,
        },
        dmg = { calc = "RCalculatedDamage", type = "magic" },
        snd = { cast = "sfx_Amumu_CurseoftheSadMummy_OnCast", mis = "sfx_Amumu_CurseoftheSadMummy_hitlocation", hit = "sfx_Amumu_CurseoftheSadMummy_hit" },
        onHit = function(T, ctx, e)
            if e.isGrid then return end
            T.stun(e, T.calc(ctx.sp, "RDuration", ctx.rank))
            Curse(T, e)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { curse = {} } end,
        onAutoHit = function(T, player, t) Curse(T, t) end,
        dealing = function(T, e, dmg, kind)
            if kind ~= "magic" or e.isGrid then return dmg end
            local c = T.state().p.curse[GetPtrHash(e)]
            if not c then return dmg end
            if T.frame() - (c.fxT or -99) > 10 then c.fxT = T.frame(); T.vfx("Amumu_P_Shred_Hit", { follow = e, height = T.midHeight(e) }) end
            return dmg * (1 + D.passive.dv.DamageAmp)
        end,
        -- Tantrum's passive: physical hits (not Isaac's lasers, fire or explosions)
        mitigate = function(T, player, dmg, flags)
            local magicFlags = (DamageFlag.DAMAGE_LASER or 0) | (DamageFlag.DAMAGE_EXPLOSION or 0) | (DamageFlag.DAMAGE_FIRE or 0)
            if (flags or 0) & magicFlags ~= 0 then return dmg end
            local r = T.rank("E")
            if r <= 0 then return dmg end
            local st = T.state().s.E
            st.cd = math.max(0, st.cd - T.frames(D.E.dv.CDROnHit))
            return dmg - math.min(T.calc(D.E, "DamageReduction", r), dmg * D.E.dv.FlatDamageReductionMax)
        end,
        tick = function(T, player)
            local p, K = T.state().p, T.state()
            for h, c in pairs(p.curse) do
                c.left = c.left - 1
                if c.left <= 0 or not T.validTarget(c.e) then T.vfxStop(c.fx); p.curse[h] = nil end
            end
            local cry = p.cry
            if cry then
                local w, r = D.W, T.rank("W")
                if not T.spend(w.cost / T.FPS) then StopCry(T); K.s.W.cd = T.frames(w.dv.ToggleCooldown); return end
                cry.tick = cry.tick - 1
                if cry.tick <= 0 then
                    cry.tick = T.frames(w.dv.TickRate)
                    local frac = T.calc(w, "TotalHealthDamage", r) / 100
                    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(w.radius))) do
                        if not e.isGrid then
                            T.damage(player, e, w.dv.BaseDamage, "magic")
                            T.maxHpDamage(player, e, frac, "magic")
                            if T.validTarget(e) then Curse(T, e); T.vfx("Amumu_W_tar", { follow = e, height = T.midHeight(e) }) end
                        end
                    end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.curse = {}
            if p.cry then
                p.cry.fx = T.vfx("Amumu_W_Despair_Buf", { model = true, track = 1e6 })
                p.cry.pool = T.vfx("Amumu_W_Despairpool_tar", { model = true, track = 1e6 })
            end
        end,
    },
})
D = kit.def
