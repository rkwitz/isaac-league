-- Taric. Numbers from ../reference/league/taric (scripts/champ_info.py taric), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D
local kit = T.define("taric", {
    base = { hp = 645, hpLvl = 99, regen = 6, regenLvl = 0.5, ad = 55, adLvl = 3.5, armor = 40, armorLvl = 4.3, mr = 28, mrLvl = 2.05, ms = 340, range = 150, as = 0.625, asLvl = 0.02, windupOffset = -0.12 },
    mana = { 300, 60, 1.7, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "taric_idle1", run = "taric_run", death = "taric_death", runSpeed = 344.3,   -- the run clip's own speed (feet) x skin scale
        spawn = "taric_respawn",   -- played in the recall arrival beam
        len = {
            taric_attack1 = 2.1, taric_attack2 = 2.1, taric_attack3 = 2.1, taric_channel = 2.03,
            taric_channel_windup = 1.33, taric_danceloop = 8.37, taric_dancewindup = 9.7, taric_death = 3.03,
            taric_gems_idle = 5.37, taric_idle1 = 5.37, taric_idle2 = 7.03, taric_joke_1_start = 1.2,
            taric_joke_2 = 0.67, taric_joke_3 = 0.67, taric_joke_4_end = 1.83, taric_laugh = 2.53,
            taric_passiveattack1 = 2.1, taric_passiveattack2 = 2.1, taric_recall = 8.7, taric_respawn = 1.37,
            taric_run = 1.23, taric_run_haste = 1.03, taric_run_to_idle = 7.1, taric_spell1 = 1.37,
            taric_spell2 = 1.53, ["taric_spell3_-180"] = 1.77, ["taric_spell3_-90"] = 1.77, taric_spell3_0 = 1.77,
            taric_spell3_180 = 1.77, taric_spell3_90 = 1.77, ["taric_spell3_run_-180"] = 1.77, ["taric_spell3_run_-90"] = 1.77,
            taric_spell3_run_0 = 1.77, taric_spell3_run_180 = 1.77, taric_spell3_run_90 = 1.77, taric_spell4 = 1.4,
            taric_spell4_run = 1.4, taric_taunt = 4.83, ["taric_turn_-180"] = 1, ["taric_turn_-90"] = 1,
            taric_turn_0 = 1.03, taric_turn_180 = 1, taric_turn_90 = 1,
        },
        impact = { taric_attack1 = 16, taric_attack2 = 10, taric_attack3 = 10, taric_passiveattack1 = 20, taric_passiveattack2 = 20 },   -- castFrame
    },
    attack = {
        anims = { "taric_attack1", "taric_attack2", "taric_attack3" }, crit = "taric_attack1",
        snd = { "sfx_Taric_TaricBasicAttack", "sfx_Taric_TaricBasicAttack2", "sfx_Taric_TaricBasicAttack3" },
        hit = "Taric_BA_Tar_01",
    },
    greet = "vo_Taric_Move2DFirst",
    killVo = "vo_Taric_Kill3DGeneral",
    -- Bravado: after each ability his next two attacks within 5 s get 100% attack speed, TotalDamage more magic damage,
    -- take CDR s off his basic abilities and add a Starlight's Touch charge
    passive = {
        name = "Bravado",
        dv = { Duration = 5, BaseDamageMultiplierForModesBalance = 1, ArmorDamageValue = 0.15, Attacks = 2, AttackSpeed = 1 },
        calc = {
            TotalDamage = function(T, v, c) return T.byLevel(25, 93) * v("BaseDamageMultiplierForModesBalance") + v("ArmorDamageValue") * T.bonusArmor() end,
            CDR = function(T, v, c) return 1 end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Starlight's Touch: a charge every 15 s (and per Bravado hit) up to MaxCharges; spends them all to heal
    -- HealingPerStack each
    Q = {
        name = "Starlight's Touch", spell = "TaricQ",
        kind = "self",
        cd = 3, cost = 60, cast = 0.25, anim = "taric_spell1",
        vfx = { cast = "Taric_Q_cas" },
        dv = { Recharge = 15, HealingPerStackBase = 25, HealingAPRatio = 0.15, HealingHPRatio = 0.01, MaxCharges = { 1, 1, 2, 3, 4, 5, 6 } },
        calc = {
            StackCooldown = function(T, v, c) return v("Recharge") end,
            HealingPerStack = function(T, v, c) return v("HealingPerStackBase") + v("HealingAPRatio") * T.ap() + v("HealingHPRatio") * T.maxHp() end,
            MaxStackHealing = function(T, v, c) return c("HealingPerStack") * v("MaxCharges") end,
        },
        snd = { cast = "sfx_Taric_TaricQ_OnCast", mis = false, hit = false },
        vo = "vo_Taric_TaricQ_cast3D",
        fire = function(T, ctx)
            local p = T.state().p
            local n = p.charges or 0
            p.charges = 0
            if n <= 0 then return end
            T.heal(ctx.player, n * T.calc(ctx.sp, "HealingPerStack", ctx.rank))
            T.vfx("Taric_Q_AoE_Taric_only", { model = true })
            T.vfx("Taric_Q_tar_0" .. math.min(3, n), { model = true })
            T.play("sfx_Taric_TaricQ_heal" .. math.min(3, n), 0.9)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bastion: passive BonusArmor; with no ally to bind, the active shields himself for ShieldHPRatio% of his max health
    W = {
        name = "Bastion", spell = "TaricW",
        kind = "self",
        cd = 15, cost = 60, cast = 0.25, anim = "taric_spell2",
        dv = { ArmorBonusPercentage = { 0.05, 0.06, 0.07, 0.08, 0.09, 0.1, 0.11 }, ShieldHPRatio = { 6, 7, 8, 9, 10, 11, 12 }, ShieldDuration = 2.5 },
        calc = {
            BonusArmor = function(T, v, c) return v("ArmorBonusPercentage") * (T.armor() - T.buffSum("armor")) end,
        },
        snd = { cast = "sfx_Taric_TaricWAllyBuff_buffcast", mis = false, hit = false },
        vo = "vo_Taric_TaricW_cast3D",
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local secs = T.calc(sp, "ShieldDuration", r)
            T.shield(T.maxHp() * T.calc(sp, "ShieldHPRatio", r) / 100, secs)
            T.vfx("Taric_W_buf_Shield", { model = true, track = secs })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Dazzle: a beam 575 long and 100 wide (the bin's) toward the cursor, bursting after 1 s to damage and stun
    -- (a freeze) every enemy on it; he can move meanwhile
    E = {
        name = "Dazzle", spell = "TaricE",
        kind = "line",
        cd = { 17, 16, 15, 14, 13, 12, 11 }, cost = 40, anim = "taric_spell3_0", range = 575, width = 100,
        dv = { BaseDamage = { 50, 90, 130, 170, 210, 250, 290 }, StunDuration = 1.5, ChargeDuration = 1 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.5 * T.ap() + 0.5 * T.bonusArmor() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Taric_TaricE_cast", mis = false, hit = "sfx_Taric_TaricE_hit" },
        vo = "vo_Taric_TaricE_cast3D",
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            local secs = T.calc(sp, "ChargeDuration", r)
            p.dazzle = { ctx = ctx, dir = ctx.dir, left = T.frames(secs),
                fx = T.vfx("Taric_E_Indicator", { model = true, dir = ctx.dir, track = secs + 0.1 }) }
            T.vfx("Taric_E_Cast", { model = true, dir = ctx.dir })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Cosmic Radiance: a star comes down over 2.5 s, then he's invulnerable for 2.5 s
    R = {
        name = "Cosmic Radiance", spell = "TaricR",
        kind = "self",
        cd = { 210, 180, 150, 120, 90, 60, 30 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.25,
        vfx = { cast = "Taric_R_cas" },
        dv = { InitialDelay = 2.5, InvulnDuration = 2.5 },
        snd = { cast = "sfx_Taric_TaricR_OnCast", mis = false, hit = false },
        vo = "vo_Taric_TaricR_cast3D", voChance = 1,
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            p.rDelay = T.frames(T.calc(sp, "InitialDelay", r))
            T.vfx("Taric_R_Indicator", { model = true })   -- the area, over the same 2.5 s
            p.rFx = T.vfx("Taric_R_Delay", { model = true, track = T.calc(sp, "InitialDelay", r) })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { charges = 0, recharge = 0 } end,
        onCast = function(T, ctx)
            local p = T.state().p
            p.brav = { n = D.passive.dv.Attacks, left = T.frames(D.passive.dv.Duration) }
            T.vfxStop(p.bFx); p.bFx = T.vfx("Taric_P_Buf", { model = true, track = D.passive.dv.Duration })
        end,
        asBonus = function(T)
            local b = T.state().p.brav
            return b and D.passive.dv.AttackSpeed or 0
        end,
        attackAnim = function(T, n)
            if T.state().p.brav then
                return n % 2 == 0 and "taric_passiveattack1" or "taric_passiveattack2", n % 2 == 0 and "sfx_Taric_TaricPassiveAttack" or "sfx_Taric_TaricPassiveAttack2"
            end
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            local b = p.brav
            if not b then return end
            b.n = b.n - 1
            b.left = T.frames(D.passive.dv.Duration)   -- the first attack refreshes it
            if b.n <= 0 then p.brav = nil; T.vfxStop(p.bFx); p.bFx = nil end
            if not t.isGrid then
                T.damage(player, t, T.calc(D.passive, "TotalDamage", 1), "magic")
                T.vfx("Taric_P_Tar_0" .. (b.n <= 0 and 2 or 1), { follow = t, height = T.midHeight(t) })
            end
            local s, f = T.state().s, T.frames(T.calc(D.passive, "CDR", 1))
            for _, k in ipairs({ "Q", "W", "E" }) do s[k].cd = math.max(0, s[k].cd - f) end
            local qr = T.rank("Q")
            if qr > 0 then p.charges = math.min(T.calc(D.Q, "MaxCharges", qr), p.charges + 1) end
        end,
        ignoreHit = function(T) return (T.state().p.invuln or 0) > 0 end,
        tick = function(T, player)
            local p = T.state().p
            -- Bravado's window
            if p.brav then
                p.brav.left = p.brav.left - 1
                if p.brav.left <= 0 then p.brav = nil; T.vfxStop(p.bFx); p.bFx = nil end
            end
            -- Starlight's Touch charges
            local qr = T.rank("Q")
            if qr > 0 and p.charges < T.calc(D.Q, "MaxCharges", qr) then
                p.recharge = p.recharge + 1
                if p.recharge >= T.frames(D.Q.dv.Recharge) then p.recharge = 0; p.charges = p.charges + 1 end
            else p.recharge = 0 end
            -- Bastion's armor
            local wr = T.rank("W")
            if wr > 0 and (not T.hasBuff("Warmor") or T.frame() % 30 == 0) then
                T.buff("Warmor", { armor = T.calc(D.W, "BonusArmor", wr), seconds = 2 })
            end
            -- Dazzle
            local dz = p.dazzle
            if dz then
                dz.left = dz.left - 1
                if dz.left <= 0 then
                    p.dazzle = nil
                    local c = dz.ctx
                    c.hits = {}
                    T.vfx("Taric_E_Tar", { pos = player.Position + dz.dir * T.lu(D.E.range) * 0.5, dir = dz.dir })
                    for _, e in ipairs(T.inLine(player.Position, dz.dir, T.lu(D.E.range), T.lu(D.E.width))) do
                        T.hit(c, e)
                        if not e.isGrid then T.stun(e, T.calc(D.E, "StunDuration", c.rank)) end
                    end
                    T.play("sfx_Taric_TaricE_missilelaunch", 0.9)
                end
            end
            -- Cosmic Radiance
            if p.rDelay then
                p.rDelay = p.rDelay - 1
                if p.rDelay <= 0 then
                    p.rDelay = nil
                    p.invuln = T.frames(D.R.dv.InvulnDuration)
                    T.vfx("Taric_R_AoE", { model = true })
                    p.rBuf = T.vfx("Taric_R_buf", { model = true, track = D.R.dv.InvulnDuration })
                end
            elseif (p.invuln or 0) > 0 then
                p.invuln = p.invuln - 1
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.dazzle, p.bFx = nil, nil
        end,
    },
})
D = kit.def
