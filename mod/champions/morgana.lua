-- Morgana. Numbers from ../reference/league/morgana (scripts/champ_info.py morgana), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D
local kit = T.define("morgana", {
    base = { hp = 630, hpLvl = 104, regen = 5.5, regenLvl = 0.4, ad = 56, adLvl = 3.5, armor = 25, armorLvl = 4.2, mr = 30, mrLvl = 1.3, ms = 335, range = 450, as = 0.625, asLvl = 0.0153, windupOffset = -0.16 },
    mana = { 340, 60, 2.2, 0.08 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "morgana_idle1", run = "morgana_attack2_to_run", death = "morgana_death", runSpeed = 347.4,   -- the run clip's own speed (feet) x skin scale
        spawn = "morgana_recallwinddown",   -- played in the recall arrival beam
        len = {
            morgana_attack1 = 2.37, morgana_attack1_to_idle = 0.97, ["morgana_attack1_to_run_-180"] = 1.43, ["morgana_attack1_to_run_-90"] = 1.43,
            morgana_attack1_to_run_0 = 1.43, morgana_attack1_to_run_180 = 1.37, morgana_attack1_to_run_90 = 1.43, morgana_attack2 = 2.37,
            morgana_attack2_to_idle = 1.17, morgana_attack2_to_run = 1.43, ["morgana_attack2_to_run_-179"] = 1.43, ["morgana_attack2_to_run_-90"] = 1.43,
            morgana_attack2_to_run_179 = 1.43, morgana_attack2_to_run_90 = 1.43, morgana_base_idle_in = 1.43, morgana_base_idle_in2 = 1.23,
            morgana_channel = 0.57, morgana_channel_windup = 1.03, morgana_dance = 6.4, morgana_death = 4.03,
            morgana_idle1 = 1.9, morgana_idle2 = 5.63, morgana_idle3 = 3.77, morgana_idle4 = 5.9,
            morgana_joke_love = 10.37, morgana_joke_nolove = 9.7, morgana_laugh = 3.53, morgana_recall = 9.37,
            morgana_recallwinddown = 3.37, morgana_run = 1.37, morgana_run2 = 2.7, morgana_run_haste = 1.63,
            morgana_run_slow = 1.37, ["morgana_spell1_-135"] = 0.8, ["morgana_spell1_-179"] = 0.8, ["morgana_spell1_-45"] = 0.8,
            ["morgana_spell1_-90"] = 0.8, morgana_spell1_0 = 0.8, morgana_spell1_135 = 0.8, morgana_spell1_179 = 0.8,
            morgana_spell1_45 = 0.8, morgana_spell1_90 = 0.8, morgana_spell1_to_idle = 1, morgana_spell1_to_run = 0.6,
            morgana_spell2 = 1.57, morgana_spell2_to_idle = 1.57, morgana_spell2_to_run = 1.43, ["morgana_spell2_to_run_-179"] = 1.43,
            ["morgana_spell2_to_run_-90"] = 1.43, morgana_spell2_to_run_179 = 1.43, morgana_spell2_to_run_90 = 1.43, morgana_spell3 = 0.3,
            morgana_spell3_idle = 0.6, morgana_spell3_to_run = 1.37, morgana_spell4 = 1.1, morgana_spell4_attack1 = 1.03,
            morgana_spell4_idle1 = 1.37, morgana_spell4_off = 0.7, morgana_spell4_run = 1.37, morgana_spell4_spell3 = 0.03,
            morgana_spell4_to_idle = 0.53, morgana_spell4_to_run_spin = 0.53, morgana_taunt = 5.27,
        },
        impact = { morgana_attack1 = 7, morgana_attack2 = 8 },   -- castFrame
    },
    attack = {
        anims = { "morgana_attack1", "morgana_attack2" }, crit = "morgana_attack2",
        snd = { "sfx_Morgana_MorganaBasicAttack", "sfx_Morgana_MorganaBasicAttack2" },
        missile = { vfx = "Morgana_BA__one_Mis", speed = 1600 },
        hit = "Morgana_BA_Tar", critHit = "Morgana_BA_Tar",
    },
    greet = "vo_Morgana_FirstEncounter3DGeneral",
    killVo = "vo_Morgana_Kill3DGeneral",
    -- Soul Siphon: her abilities heal her for 18% of their damage to champions, large minions and medium and larger
    -- jungle monsters: Isaac's enemies are all monsters of that size, so all of them. Each heal takes 5% off
    -- Tormented Shadow's cooldown.
    passive = {
        name = "Soul Siphon",
        dv = { HealPercent = 18 },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Dark Binding: starfire (1300) that roots the first enemy hit for RootDuration
    Q = {
        name = "Dark Binding", spell = "MorganaQ",
        kind = "line",
        cd = 10, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, anim = "morgana_spell1_0", range = 1300, width = 70, speed = 1200,
        vfx = { cast = "Morgana_Q_Cas", mis = "Morgana_Q_Mis", hit = "Morgana_Q_Tar" },
        dv = { Damage = { 25, 80, 135, 190, 245, 300, 355 }, RootDuration = { 1.75, 2, 2.25, 2.5, 2.75, 3, 3.25 } },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + 0.9 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Morgana_MorganaQ_OnCast", mis = "sfx_Morgana_MorganaQ_OnMissileLaunch", hit = "sfx_Morgana_MorganaQ_OnHit" },
        vo = "vo_Morgana_MorganaQ_cast3D",
        onHit = function(T, ctx, e)
            if e.isGrid then return end
            local secs = T.calc(ctx.sp, "RootDuration", ctx.rank)
            T.root(e, secs)
            T.vfx("Morgana_Q_Tar_Buf", { follow = e, height = 0, track = secs })
            T.vo("vo_Morgana_MorganaQ_hit3D", 0.4)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Tormented Shadow: 5 s of cursed ground (radius 280) at a point within 900, TotalMinDamage a second (in half-second
    -- ticks), up to double on enemies missing health
    W = {
        name = "Tormented Shadow", spell = "MorganaW",
        kind = "circle",
        cd = 12, cost = { 70, 80, 90, 100, 110, 120 }, cast = 0.25, anim = "morgana_spell2", range = 900, radius = 280,
        dv = { BaseDamage = { 5, 18, 31, 44, 57, 70, 83 }, BaseAPRatio = 0.2, TickRate = 0.5, MissingHealthAmpPercent = 1, WDuration = 5, CDRefundPercent = 0.05, MonsterMod = 170 },
        calc = {
            TotalMinDamage = function(T, v, c) return v("BaseDamage") + v("BaseApRatio") * T.ap() end,
            TotalMaxDamage = function(T, v, c) return (c("TotalMinDamage")) * ((1 + v("MissingHealthAmpPercent"))) end,
        },
        dmg = function(T, rank, ctx, e)
            local missing = (e.MaxHitPoints or 0) > 0 and (1 - e.HitPoints / e.MaxHitPoints) or 0
            return T.calc(ctx.sp, "TotalMinDamage", rank) * T.calc(ctx.sp, "TickRate", rank)
                * (1 + T.calc(ctx.sp, "MissingHealthAmpPercent", rank) * missing)
        end,
        vfx = { hit = "Morgana_W_Tar_Wisp_1" },
        snd = { cast = "sfx_Morgana_MorganaW_cast", mis = false, hit = false },
        vo = "vo_Morgana_MorganaW_cast3D",
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            T.vfx("Morgana_W_Cas", { model = true })
            T.vfx("Morgana_W_DirtCloud", { pos = ctx.point })
            T.zone(ctx, ctx.point, { radius = sp.radius, seconds = T.calc(sp, "WDuration", r), every = T.calc(sp, "TickRate", r),
                vfx = "Morgana_W_Tar_Green", spec = sp })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Black Shield: a magic shield on herself, TotalShieldStrength for 5 s, absorbing magic damage only (Isaac's
    -- lasers, fire and explosions). Immunity to disables has nothing to guard against: Isaac doesn't disable her.
    E = {
        name = "Black Shield", spell = "MorganaE",
        kind = "self",
        cd = { 26, 26, 23.5, 21, 18.5, 16, 16 }, cost = 80, cast = 0.5153, anim = "morgana_spell3",
        dv = { ShieldStrength = { 45, 100, 155, 210, 265, 320, 375 }, ShieldDuration = 5 },
        calc = {
            TotalShieldStrength = function(T, v, c) return v("ShieldStrength") + 0.7 * T.ap() end,
        },
        snd = { cast = "sfx_Morgana_MorganaE_cast_self", mis = false, hit = false },
        vo = "vo_Morgana_MorganaE_cast3D",
        fire = function(T, ctx)
            local K = T.state()
            T.vfxStop(K.p.eFx)
            K.p.eFx = T.vfx("Morgana_E_Tar", { model = true })
            T.play("sfx_Morgana_MorganaE_OnBuffActivate", 0.8)
            K.p.eShield = T.calc(ctx.sp, "TotalShieldStrength", ctx.rank)
            T.buff("E", { seconds = T.calc(ctx.sp, "ShieldDuration", ctx.rank), onEnd = function()
                K.p.eShield = nil
                T.vfxStop(K.p.eFx); K.p.eFx = nil
                T.play("sfx_Morgana_MorganaE_OnBuffDeactivate", 0.7)
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Soul Shackles: chains to every champion (Isaac's bosses and champion monsters) within 625: TotalDamage and a 20%
    -- slow; after 3 s, those still within 1050 take TotalDamage again and are stunned. She's faster while it lasts.
    R = {
        name = "Soul Shackles", spell = "MorganaR",
        kind = "self",
        cd = { 10, 120, 110, 100, 10, 10, 10 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.35, anim = "morgana_spell4", radius = 625,
        dv = { Damage = { 125, 200, 275, 350, 425, 500, 575 }, ChainDuration = 3, StunDuration = { 1.25, 1.5, 1.75, 2, 2.25, 2.5, 2.75 }, SlowPercent = 20, HastePercent = { 0, 20, 40, 60, 80, 100, 120 }, BreakRange = 1050 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + 0.8 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        vfx = { cast = "Morgana_R_cas", hit = "Morgana_R_Tar" },
        snd = { cast = "sfx_Morgana_MorganaR_cast_self", mis = false, hit = "sfx_Morgana_MorganaR_hit_self" },
        vo = "vo_Morgana_MorganaR_cast3D", voChance = 1,
        fire = function(T, ctx)
            local sp, r, K, player = ctx.sp, ctx.rank, T.state(), ctx.player
            local chains = {}
            ctx.hits = {}
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.radius))) do
                if not e.isGrid and T.isChampion(e) then
                    T.hit(ctx, e)
                    chains[#chains + 1] = { e = e, beam = T.vfx("Morgana_R_Beam", { model = true, target = e, targetHeight = T.midHeight(e), track = 4 }) }
                end
            end
            local secs = T.calc(sp, "ChainDuration", r)
            K.p.rFx = T.vfx("Morgana_R_Buff", { model = true })
            T.buff("R", { ms = T.calc(sp, "HastePercent", r) / 100, seconds = secs, onEnd = function()
                T.vfxStop(K.p.rFx); K.p.rFx = nil
                local pl = T.player()
                for _, ch in ipairs(K.p.chains or {}) do
                    T.vfxStop(ch.beam)
                    if T.validTarget(ch.e) and pl and ch.e.Position:Distance(pl.Position) <= T.lu(T.calc(sp, "BreakRange", r)) then
                        ctx.hits = {}
                        T.hit(ctx, ch.e)
                        T.stun(ch.e, T.calc(sp, "StunDuration", r))
                        T.vfx("Morgana_R_Tar_Explode", { follow = ch.e, height = T.midHeight(ch.e) })
                        T.play("sfx_Morgana_MorganaR_detonate", 0.9)
                    end
                end
                K.p.chains = nil
            end })
            K.p.chains = chains
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = {} end,
        onSpellHit = function(T, ctx, e, dealt)
            if e.isGrid or (dealt or 0) <= 0 then return end
            local player = ctx.player
            T.heal(player, dealt * D.passive.dv.HealPercent / 100)
            local K = T.state()
            if K.s.W.cd > 0 then K.s.W.cd = math.floor(K.s.W.cd * (1 - D.W.dv.CDRefundPercent)) end
            if T.frame() - (K.p.healFx or -99) > 20 then K.p.healFx = T.frame(); T.vfx("Morgana_P_Heal", { model = true }) end
        end,
        -- Black Shield soaks magic damage first
        mitigate = function(T, player, dmg, flags)
            local p = T.state().p
            if not p.eShield then return dmg end
            local magicFlags = (DamageFlag.DAMAGE_LASER or 0) | (DamageFlag.DAMAGE_EXPLOSION or 0) | (DamageFlag.DAMAGE_FIRE or 0)
            if (flags or 0) & magicFlags == 0 then return dmg end
            local soak = math.min(p.eShield, dmg)
            p.eShield = p.eShield - soak
            if p.eShield <= 0.01 then T.endBuff("E") end
            return dmg - soak
        end,
        tick = function(T, player)
            local p = T.state().p
            for _, ch in ipairs(p.chains or {}) do
                if T.validTarget(ch.e) then T.slow(ch.e, D.R.dv.SlowPercent / 100, 0.1) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.eFx, p.rFx, p.chains = nil, nil, nil
        end,
    },
})
D = kit.def
