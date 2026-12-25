-- Kassadin. Numbers from ../reference/league/kassadin (scripts/champ_info.py kassadin), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...
-- TODO calculation parts not translated: AbilityResourceByCoefficientCalculationPart

local D

local kit = T.define("kassadin", {
    base = { hp = 646, hpLvl = 113, regen = 6, regenLvl = 0.5, ad = 59, adLvl = 3.9, armor = 21, armorLvl = 4, mr = 30, mrLvl = 1.3, ms = 335, range = 150, as = 0.64, asLvl = 0.037, windupOffset = -0.15 },
    mana = { 400, 87, 1.2, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "kassadin_idle1", run = "kassadin_run", death = "kassadin_death", runSpeed = 335,   -- TODO runSpeed: feet not found, base MS used
        spawn = "kassadin_respawn",   -- played in the recall arrival beam
        len = {
            kassadin_attack1 = 2.03, kassadin_attack2 = 2.03, kassadin_channel_in = 0.63, kassadin_channel_loop = 1.23,
            kassadin_channel_wndup = 1.37, kassadin_crit = 2.03, kassadin_dance = 4.37, kassadin_death = 3.27,
            kassadin_idle1 = 2.03, kassadin_idle2 = 7.5, kassadin_idlein = 3.03, kassadin_laugh = 3.87,
            kassadin_respawn = 3.37, kassadin_run = 1.63, kassadin_run_haste = 2.03, kassadin_runin = 2.03,
            kassadin_spell1 = 1.37, kassadin_spell2 = 1.03, kassadin_spell3 = 1.37, kassadin_spell4 = 0.37,
            kassadin_spell4_to_idle = 3.17, kassadin_spell4_to_run = 2.7, kassadin_taunt = 5.17,
        },
        impact = { kassadin_attack1 = 8.04, kassadin_attack2 = 7.8, kassadin_crit = 7.68 },   -- castFrame
    },
    attack = {
        anims = { "kassadin_attack1", "kassadin_attack2", "kassadin_crit" }, crit = "kassadin_crit",
        snd = { "sfx_Kassadin_KassadinBasicAttack", "sfx_Kassadin_KassadinBasicAttack2", "sfx_Kassadin_KassadinBasicAttack3" },
        hit = "Kassadin_BA_tar_01", critHit = "Kassadin_BA_tar_Crit",
    },
    greet = "vo_Kassadin_Move2DStandard",
    killVo = "vo_Kassadin_Laugh3DGeneral",
    passive = {
        name = "Void Stone",
        dv = { DamageReductionPercent = 0.1 },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Null Sphere: an orb (1400/s) at an enemy within 650 for TotalDamage magic; TotalShield against magic damage
    -- (Isaac's lasers, explosions and fire) for ShieldDuration s from the start of the cast
    Q = {
        name = "Null Sphere", spell = "NullLance",
        kind = "target",
        cd = { 9, 9, 8.5, 8, 7.5, 7, 8 }, cost = { 60, 65, 70, 75, 80, 80 }, cast = 0.25, anim = "kassadin_spell1", range = 650, speed = 1400,
        vfx = { mis = "Kassadin_Q_mis", hit = "Kassadin_Q_tar" },
        snd = { cast = "sfx_Kassadin_NullLance_OnCast", mis = "sfx_Kassadin_NullLance_OnMissileLaunch", hit = "sfx_Kassadin_NullLance_OnHit" },
        dv = { BaseDamage = { 35, 65, 95, 125, 155, 185, 215 }, ShieldAmount = { 50, 80, 110, 140, 170, 200, 230 }, ShieldDuration = 1.5 },
        calc = {
            TotalShield = function(T, v, c) return v("ShieldAmount") + 0.3 * T.ap() end,
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.8 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Nether Blade. Passive: attacks add OnHitDamage magic. Active: an attack reset; the next attack within 5 s
    -- (+50 range) adds ActiveDamage magic instead and restores MissingManaRatio% of missing mana
    -- (ChampionMissingManaRatio% on a champion)
    W = {
        name = "Nether Blade", spell = "NetherBlade",
        kind = "self",
        cd = 7, cost = 1, cast = 0, anim = "kassadin_spell2",
        snd = { cast = "sfx_Kassadin_NetherBlade_OnCast", mis = false, hit = false },
        dv = { ActiveBaseDamage = { 25, 50, 75, 100, 125, 150, 175 }, PassiveBaseDamage = 25, MissingManaRatio = { 3.5, 4, 4.5, 5, 5.5, 6, 6.5 }, ChampionMissingManaRatio = { 17.5, 20, 22.5, 25, 27.5, 30, 32.5 }, Window = 5, BonusRange = 50 },
        calc = {
            ActiveDamage = function(T, v, c) return v("ActiveBaseDamage") + 0.8 * T.ap() end,
            OnHitDamage = function(T, v, c) return v("PassiveBaseDamage") + 0.1 * T.ap() end,
        },
        fire = function(T, ctx)
            local p = T.state().p
            T.vfxStop(p.wFx)
            p.w = { left = T.frames(ctx.sp.dv.Window), rank = ctx.rank }
            -- the blade on his arm; W_buf_Sword and W_buf_Face are empty in League's data
            p.wFx = T.vfx("Kassadin_W_buf", { model = true, bone = "Buffbone_Glb_Weapon_1" })
            T.play("sfx_Kassadin_NetherBlade_OnBuffActivate", 0.7)
            T.S.attackCooldown = 0
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Force Pulse: a 78 degree, 600 cone for TotalDamage magic and a SlowAmount% slow for SlowDuration s. Its cooldown
    -- drops ReductionPerSpellCast s whenever he casts (no other champions cast in Isaac)
    E = {
        name = "Force Pulse", spell = "ForcePulse",
        kind = "cone",
        cd = { 22, 21, 20, 19, 18, 17, 16 }, cost = { 60, 65, 70, 75, 80, 85 }, cast = 0.25, anim = "kassadin_spell3", range = 600, angle = 78,
        vfx = { cast = "Kassadin_E_cas", hit = "Kassadin_E_tar" },
        snd = { cast = "sfx_Kassadin_ForcePulse_OnCast", mis = false, hit = "sfx_Kassadin_ForcePulse_OnHit" },
        dv = { ReductionPerSpellCast = 0.75, BaseDamage = { 40, 70, 100, 130, 160, 190, 220 }, APRatio = 0.7, SlowAmount = { 50, 50, 55, 60, 65, 70, 75 }, SlowDuration = 1 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        onHit = function(T, ctx, e) T.slow(e, T.val(ctx.sp.dv.SlowAmount, ctx.rank) / 100, ctx.sp.dv.SlowDuration) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Riftwalk: blinks to a spot within CastRange for BaseDamage magic within 270; each cast within RStackDuration s
    -- adds a stack (MaxStacks): BonusDamage more per stack and the mana cost doubled per stack
    R = {
        name = "Riftwalk", spell = "RiftWalk",
        kind = "blink",
        cd = { 5, 5, 3.5, 2, 2, 2, 2 }, cast = 0.25, anim = "kassadin_spell4", range = 500, radius = 270,
        cost = function(T, rank) local p = T.state().p; return 40 * 2 ^ (p and p.rStacks or 0) end,
        vfx = { cast = "Kassadin_R_cas" },
        snd = { cast = "sfx_Kassadin_RiftWalk_OnCast", mis = false, hit = false },
        dv = { RBaseDamage = { 80, 80, 95, 110, 110, 110, 110 }, StackDamage = { 35, 35, 45, 55, 55, 55, 55 }, APRatio = 0.5, APStackRatio = 0.07, RStackDuration = 15, MaxStacks = 4, CastRange = 500 },
        calc = {
            BaseDamage = function(T, v, c) return v("RBaseDamage") + v("APRatio") * T.ap() + 0.02 * T.maxMana() end,
            BonusDamage = function(T, v, c) return v("StackDamage") + v("APStackRatio") * T.ap() + 0.01 * T.maxMana() end,
        },
        fire = function(T, ctx)
            local sp, player, r, p, to = ctx.sp, ctx.player, ctx.rank, T.state().p, ctx.point
            T.vfx("Kassadin_R_vanish", { pos = player.Position })
            player.Position = T.room():GetClampedPosition(to, 10)
            player.Velocity = Vector(0, 0)
            T.vfx("Kassadin_R_appear", { pos = player.Position })
            T.play("sfx_Kassadin_RiftWalk_buffactivate", 0.9)
            local dmg = T.calc(sp, "BaseDamage", r) + p.rStacks * T.calc(sp, "BonusDamage", r)
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.radius))) do
                T.damage(player, e, dmg, "magic")
            end
            p.rStacks = math.min(sp.dv.MaxStacks, p.rStacks + 1)
            p.rLeft = T.frames(sp.dv.RStackDuration)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { rStacks = 0, rLeft = 0, mShield = 0 } end,
        slotText = function(T, k) if k == "R" then local n = T.state().p.rStacks; return n > 0 and tostring(n) or nil end end,
        onCast = function(T, ctx)
            local p = T.state().p
            local st = T.state().s.E
            if ctx.key ~= "E" and st.cd > 0 then st.cd = math.max(0, st.cd - T.frames(D.E.dv.ReductionPerSpellCast)) end
            if ctx.key == "Q" then   -- the magic shield comes with the start of the cast
                p.mShield, p.mLeft = T.calc(D.Q, "TotalShield", ctx.rank), T.frames(D.Q.dv.ShieldDuration)
                T.vfxStop(p.mFx)
                p.mFx = T.vfx("Kassadin_Q_Shield", { model = true, track = D.Q.dv.ShieldDuration })
                T.vfx("Kassadin_Q_ShieldOn", { model = true })
                T.play("sfx_Kassadin_NullLance_OnBuffActivate", 0.6)
            end
        end,
        range = function(T, player, r) if T.state().p.w then return r + D.W.dv.BonusRange end end,
        mitigate = function(T, player, dmg, flags, source)
            local magic = (DamageFlag.DAMAGE_LASER | DamageFlag.DAMAGE_EXPLOSION | DamageFlag.DAMAGE_FIRE)
            if (flags or 0) & magic == 0 then return dmg end
            dmg = dmg * (1 - D.passive.dv.DamageReductionPercent)
            local p = T.state().p
            if p.mShield > 0 and dmg > 0 then
                local soak = math.min(p.mShield, dmg)
                p.mShield, dmg = p.mShield - soak, dmg - soak
                if p.mShield <= 0 then T.vfxStop(p.mFx); p.mFx = nil end
            end
            return dmg
        end,
        autoHitVfx = function(T, crit) local p = T.state().p; if p.wHit then p.wHit = nil; return "Kassadin_W_tar" end end,
        onAutoHit = function(T, player, t, dealt, crit)
            if t.isGrid then return end
            local p = T.state().p
            local w = p.w
            if w then
                p.w, p.wHit = nil, true
                T.vfxStop(p.wFx); p.wFx = nil
                T.damage(player, t, T.calc(D.W, "ActiveDamage", w.rank), "magic")
                local pct = T.val(T.isChampion(t) and D.W.dv.ChampionMissingManaRatio or D.W.dv.MissingManaRatio, w.rank) / 100
                T.restoreMana(pct * (T.maxMana() - T.mana()))
                T.play("sfx_Kassadin_NetherBlade_hit", 0.9)
            elseif T.rank("W") > 0 then
                T.damage(player, t, T.calc(D.W, "OnHitDamage", 1), "magic")
            end
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.w then p.w.left = p.w.left - 1; if p.w.left <= 0 then p.w = nil; T.vfxStop(p.wFx); T.play("sfx_Kassadin_NetherBlade_OnBuffDeactivate", 0.5) end end
            if p.mLeft and p.mLeft > 0 then
                p.mLeft = p.mLeft - 1
                if p.mLeft <= 0 then p.mShield = 0; T.vfxStop(p.mFx); T.play("sfx_Kassadin_NullLance_OnBuffDeactivate", 0.5) end
            end
            if p.rLeft > 0 then p.rLeft = p.rLeft - 1; if p.rLeft <= 0 then p.rStacks = 0 end end
            local st = T.state().s.E
            if st and st.cd == 1 then T.vfx("Kassadin_E_ready_buf", { model = true }) end
        end,
    },
}) D = kit.def
