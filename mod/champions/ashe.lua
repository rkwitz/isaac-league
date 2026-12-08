-- Ashe. Numbers from ../reference/league/ashe (scripts/champ_info.py ashe), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...
local P   -- the passive's table (its numbers drive the slow on everything she hits)
-- TODO calculation parts not translated: CooldownMultiplierCalculationPart

local kit = T.define("ashe", {
    base = { hp = 610, hpLvl = 101, regen = 3.5, regenLvl = 0.55, ad = 59, adLvl = 3, armor = 26, armorLvl = 4.6, mr = 33, mrLvl = 1.1, ms = 325, range = 600, as = 0.658, asLvl = 0.03, windupOffset = -0.0807 },
    mana = { 280, 35, 1.4, 0.13 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "ashe_idle1", run = "ashe_run_jog", death = "ashe_death", runSpeed = 244.9,   -- the run clip's own speed (feet) x skin scale
        len = {
            ashe_attack1 = 2.17, ashe_attack2 = 2.17, ashe_channel = 1.03, ashe_channel_windup = 1.03,
            ashe_crit1 = 2.17, ashe_dance1 = 6.83, ashe_death = 1.97, ashe_idle1 = 9.37,
            ashe_idle2 = 6.63, ashe_idle3 = 4.03, ashe_idle4 = 6.43, ashe_idle5 = 6.03,
            ashe_joke = 8.97, ashe_laugh = 3.2, ashe_run = 9.03, ashe_run_jog = 9.03,
            ashe_run_walk = 7.23, ashe_spell1 = 1.87, ashe_spell1_in = 0.37, ashe_spell2 = 1.87,
            ashe_spell3 = 1.7, ashe_taunt = 4.43,
        },
        impact = { ashe_attack1 = 9, ashe_attack2 = 9, ashe_crit1 = 9 },   -- castFrame
    },
    attack = {
        anims = { "ashe_attack1", "ashe_attack2" }, crit = "ashe_crit1",
        snd = { "sfx_Ashe_AsheBasicAttack", "sfx_Ashe_AsheBasicAttack2" },
        missile = { vfx = "Ashe_BA_mis", speed = 2500 },
        hit = "Ashe_BA_tar",
    },
    greet = "vo_Ashe_FirstEncounter3DGeneral",
    killVo = "vo_Ashe_Kill3DGeneral",
    passive = {
        name = "Frost Shot",
        dv = { SlowDuration = 2 },
        calc = {
            SlowAmount = function(T, v, c) return T.byLevel(0.2, 0.3) end,
            EmpoweredSlowAmount = function(T, v, c) return T.byLevel(0.4, 0.6) end,
            DamageBonus = function(T, v, c) return 1 + ((1 + 1 * (T.critDamage() - 0.75))) * T.crit() end,   -- bonus crit damage (stat 9, bonus form)
        },
        pct = { SlowAmount = true, EmpoweredSlowAmount = true, DamageBonus = true },
        tip = "League's tooltip text (taken out of the history)",
        -- the HUD's passive slot shows Ranger's Focus stacks (League shows them as a buff counter)
        text = function(T) local n = T.state().p.stacks or 0; return n > 0 and tostring(n) or "" end,
        ready = function(T) return (T.state().p.stacks or 0) >= 4 end,
    },
    -- Ranger's Focus: attacks build Focus (4 stacks, 4 s, then one falls off a second); at 4 she can fire a flurry:
    -- attack speed, and each attack hits for DamagePerStrike x AD (League's five-arrow flurry) for 6 s
    Q = {
        name = "Ranger's Focus", spell = "AsheQ",
        kind = "self",
        cd = 0, cost = 30, anim = "ashe_spell3",
        dv = { DamagePerStrike = { 1.05, 1.1, 1.15, 1.2, 1.25, 1.3, 1.35 }, ShotsPerStrike = 5, StackDuration = 4, MaxStacks = 4, BuffDuration = 6, BonusAS = { 20, 20, 30, 40, 50, 60, 60 }, TimerDuration = 1, StackFalloffDuration = 1 },
        calc = {
            EmpoweredDamage = function(T, v, c) return v("DamagePerStrike") * T.totalAd() end,
        },
        snd = { cast = "sfx_Ashe_AsheQAttack_OnBuffCast", mis = false, hit = false },
        vo = "vo_Ashe_AsheQ_cast3D", voChance = 0.7,
        canCast = function(T, ctx) return (T.state().p.stacks or 0) >= T.calc(ctx.sp, "MaxStacks", ctx.rank) end,
        fire = function(T, ctx)
            local K, sp = T.state(), ctx.sp
            K.p.stacks, K.p.stackLeft = 0, 0
            T.vfxStop(K.p.readyFx); K.p.readyFx = nil
            T.buff("Q", { as = T.calc(sp, "BonusAS", ctx.rank) / 100, seconds = T.calc(sp, "BuffDuration", ctx.rank),
                onEnd = function() T.vfxStop(K.p.qFx); T.vfxStop(K.p.qBow); K.p.qFx, K.p.qBow = nil, nil end })
            K.p.qRank = ctx.rank
            K.p.qFx = T.vfx("Ashe_Q_Buf", { model = true })
            K.p.qBow = T.vfx("Ashe_Q_Buf_bow", { model = true, bone = "Bow_01" })
            T.S.attackCooldown = 0
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Volley: 6-12 arrows fanned over League's 40 degree cone (castConeAngle 20 each side), 1200 range, each a
    -- missile that stops at the first enemy; an enemy takes damage from the first arrow only
    W = {
        name = "Volley", spell = "Volley",
        kind = "cone",
        cd = { 18, 18, 14.5, 11, 7.5, 4, 4 }, cost = { 75, 70, 65, 60, 55, 50 }, cast = 0.25, anim = "ashe_spell2", range = 1200, angle = 40, width = 20, speed = 1500,
        vfx = { hit = "Ashe_W_Tar" },
        dv = { BaseDamage = { 25, 60, 95, 130, 165, 200, 235 }, NumberOfArrowsTooltip = { 6, 7, 8, 9, 10, 11, 12 }, ADRatio = 1 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        snd = { cast = "sfx_Ashe_Volley_OnCast", mis = "sfx_Ashe_VolleyAttackWithSound_OnMissileLaunch", hit = "sfx_Ashe_VolleyAttack_OnHit" },
        vo = "vo_Ashe_Volley_cast3D",
        fire = function(T, ctx)
            local sp = ctx.sp
            local n = T.calc(sp, "NumberOfArrowsTooltip", ctx.rank)
            local half = math.rad(sp.angle / 2)
            local base = math.atan(ctx.dir.Y, ctx.dir.X)
            for i = 0, n - 1 do
                local a = base - half + (n > 1 and 2 * half * i / (n - 1) or half)
                local d = Vector(math.cos(a), math.sin(a))
                local mid = math.abs(i - (n - 1) / 2) < 0.6
                T.launch(ctx, { dir = d, range = sp.range, speed = sp.speed, width = sp.width,
                    vfx = mid and "Ashe_W_Mid_Mis" or (i < n / 2 and "Ashe_W_mis" or "Ashe_W_FlipedOnX_mis") })
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hawkshot: Isaac has no fog of war, but it has an unexplored floor: the hawk flies off toward the cursor and
    -- reveals the rooms along its path on the map (two charges, as in League)
    E = {
        name = "Hawkshot", spell = "AsheSpiritOfTheHawk",
        kind = "line",
        cd = 5, cast = 0.25, anim = "ashe_spell3", range = 1500, width = 1, speed = 1400,
        charges = 2, chargeCd = "ChargeCooldown",
        dv = { BaseCooldown = { 100, 90, 80, 70, 60, 50, 40 }, VisionDuration = 5 },
        calc = {
            ChargeCooldown = function(T, v, c) return (1) * (v("BaseCooldown")) end,
        },
        snd = { cast = "sfx_Ashe_AsheSpiritOfTheHawk_OnCast", mis = "sfx_Ashe_AsheSpiritOfTheHawk_OnMissileLaunch", hit = false },
        vo = "vo_Ashe_AsheSpiritOfTheHawk_cast3D", voChance = 0.7,
        fire = function(T, ctx)
            local m = T.launch(ctx, { range = 1500, speed = 1400, width = 1, pierce = true, spec = {}, vfx = "Ashe_E_mis", height = 120 })
            m.onEnd = function(_, _, pos)
                T.play("sfx_Ashe_AsheSpiritOfTheHawk_hit", 0.8)
                T.vfx("Ashe_E_tar_explode", { pos = pos })
            end
            -- the rooms of the floor the hawk passes over (13-wide room grid), and the ones beside its path
            local level = Game():GetLevel()
            local cur = level:GetCurrentRoomDesc()
            if not cur or cur.GridIndex < 0 then return end
            local cx, cy = cur.GridIndex % 13, math.floor(cur.GridIndex / 13)
            local dx, dy = ctx.dir.X, ctx.dir.Y
            local seen = 0
            for step = 1, 12 do
                local x, y = math.floor(cx + dx * step + 0.5), math.floor(cy + dy * step + 0.5)
                for _, o in ipairs({ { 0, 0 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                    local gx, gy = x + o[1], y + o[2]
                    if gx >= 0 and gx < 13 and gy >= 0 and gy < 13 then
                        local d = level:GetRoomByIdx(gy * 13 + gx)
                        if d and d.GridIndex >= 0 and d.DisplayFlags == 0 then d.DisplayFlags = 5; seen = seen + 1 end
                    end
                end
            end
            if seen > 0 then level:UpdateVisibility() end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Enchanted Crystal Arrow: flies until it hits an enemy or a wall; stuns the first enemy hit for 1 s, growing
    -- with the distance flown to 3.5 s (League: at 1500 units), and Frost Shot slows everything within 400
    R = {
        name = "Enchanted Crystal Arrow", spell = "EnchantedCrystalArrow",
        kind = "line",
        cd = { 100, 100, 80, 60, 60, 60, 60 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.25, anim = "ashe_crit1", range = 5000, width = 130, speed = 1600,
        dv = { RBaseDamage = { 0, 200, 400, 600, 800, 1000, 1200 }, MinStunDuration = 1, MaxStunDuration = 3.5, SlowRadius = 400, AoECoefficient = 1, APRatio = 1.2 },
        calc = {
            RMainDamage = function(T, v, c) return v("RBaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "RMainDamage", type = "magic" },
        vfx = { hit = "Ashe_R_Tar" },
        snd = { cast = "sfx_Ashe_EnchantedCrystalArrow_OnCast", mis = "sfx_Ashe_EnchantedCrystalArrow_OnMissileLaunch", hit = "sfx_Ashe_EnchantedCrystalArrow_hit" },
        fire = function(T, ctx)
            local sp = ctx.sp
            T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, vfx = "Ashe_R_mis", height = 80,
                onArrive = function(_, c, e)
                    local flown = (e.Position - c.from):Length() / T.LU
                    local stun = math.min(T.calc(sp, "MaxStunDuration", c.rank),
                        T.calc(sp, "MinStunDuration", c.rank) + (T.calc(sp, "MaxStunDuration", c.rank) - T.calc(sp, "MinStunDuration", c.rank)) * flown / 1500)
                    T.hit(c, e)
                    T.stun(e, stun)
                    for _, o in ipairs(T.enemiesNear(e.Position, T.lu(T.calc(sp, "SlowRadius", c.rank)))) do
                        if o ~= e and not o.isGrid then P.slow(T, o, false) end
                    end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = 0, stackLeft = 0 } end,
        tick = function(T, player)
            local p = T.state().p
            if (p.stacks or 0) > 0 and p.stacks < 4 then   -- Focus falls off a stack a second after 4 s without attacking
                p.stackLeft = p.stackLeft - 1
                if p.stackLeft <= 0 then p.stacks = p.stacks - 1; p.stackLeft = T.frames(1) end
            end
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            P.slow(T, t, crit)
            local p = T.state().p
            if not T.hasBuff("Q") and T.rank("Q") > 0 and p.stacks < 4 then
                p.stacks = p.stacks + 1
                p.stackLeft = T.frames(4)
                if p.stacks == 4 then
                    T.play("sfx_Ashe_AsheQCastReady_OnBuffActivate", 0.8)
                    p.readyFx = T.vfx("Ashe_Q_ready", { model = true })
                end
            elseif p.stacks >= 4 then p.stackLeft = T.frames(4) end
        end,
        onSpellHit = function(T, ctx, e) if ctx.key ~= "R" then P.slow(T, e, false) end end,
        -- her crits deal no extra damage: attacks deal DamageBonus instead; Ranger's Focus multiplies them
        dealing = function(T, e, dmg, kind, isAuto)
            if not isAuto then return dmg end
            local K = T.state()
            if K.autoCrit then dmg = dmg / (1 + T.critDamage()) end
            dmg = dmg * T.calc(P.def, "DamageBonus", 1)
            if T.hasBuff("Q") then dmg = dmg * T.calc(P.q, "DamagePerStrike", K.p.qRank or 1) end
            return dmg
        end,
        autoMissile = function(T) return T.hasBuff("Q") and "Ashe_Q_mis" or nil end,
        autoHitVfx = function(T, crit) if T.hasBuff("Q") then return "Ashe_Q_tar" end if crit then return "Ashe_BA_Crit_tar" end end,
        attackAnim = function(T, n)
            if T.hasBuff("Q") then return n % 2 == 0 and "ashe_attack1" or "ashe_attack2", "sfx_Ashe_AsheQAttack" end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.readyFx = nil   -- cleared with the room's effects
            if p.stacks >= 4 then p.readyFx = T.vfx("Ashe_Q_ready", { model = true }) end
        end,
    },
})
-- Frost Shot's slow, shared by her attacks (crits slow harder, decaying) and abilities
P = { def = kit.def.passive, q = kit.def.Q }
function P.slow(T, e, crit)
    if e.isGrid or not e:Exists() then return end
    local amt = T.calc(P.def, crit and "EmpoweredSlowAmount" or "SlowAmount", 1)
    T.slow(e, amt, T.calc(P.def, "SlowDuration", 1), { 0.55, 0.75, 1.0 })
    T.vfx("Ashe_freeze", { follow = e, height = T.midHeight(e), track = 2 })
end
