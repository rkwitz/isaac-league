-- Ezreal. Numbers from ../reference/league/ezreal (scripts/champ_info.py ezreal), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local EZ = {}
-- Rising Spell Force: one stack per ability cast that hits (10% attack speed each, 6 s, up to 5)
function EZ.stack(ctx)
    if ctx.ezStacked then return end
    ctx.ezStacked = true
    local p = T.state().p
    p.stacks = math.min(D.passive.dv.MaxStacks, p.stacks + 1)
    p.stackLeft = T.frames(D.passive.dv.StackDuration)
    T.vfxStop(p.glow)
    p.glow = T.vfx("Ezreal_P_glow0" .. p.stacks, { model = true, track = D.passive.dv.StackDuration })
    T.recache()
end
-- Essence Flux's orb goes off when his attack or ability hits its carrier; an ability gets its mana back plus
-- ManaReturn
function EZ.detonate(player, e, ctx)
    local p = T.state().p
    local m = p.flux
    if not m or m.e ~= e then return end
    p.flux = nil
    T.vfxStop(m.fx)
    T.damage(player, e, T.calc(D.W, "Damage", m.rank), "magic")
    T.vfx("Ezreal_W_hit", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Ezreal_EzrealWAttach_detonate", 0.9)
    if ctx and ctx.sp then T.restoreMana(T.costOf(ctx.sp, ctx.rank) + D.W.dv.ManaReturn) end
end

local kit = T.define("ezreal", {
    base = { hp = 600, hpLvl = 102, regen = 4, regenLvl = 0.65, ad = 60, adLvl = 3.75, armor = 24, armorLvl = 4.2, mr = 33, mrLvl = 1.1, ms = 325, range = 550, as = 0.625, asLvl = 0.025, windupOffset = -0.1116 },
    mana = { 375, 70, 1.7, 0.2 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "ezreal_idle", run = "ezreal_run", death = "ezreal_death", runSpeed = 332.4,   -- the run clip's own speed (feet) x skin scale
        spawn = "ezreal_recall_winddown",   -- played in the recall arrival beam
        len = {
            ezreal_attack1 = 2.8, ezreal_attack2 = 2.8, ezreal_attack3 = 2.8, ezreal_attack4 = 2.8,
            ezreal_channel = 2.07, ezreal_channel_windup = 1.03, ezreal_crit = 2.8, ezreal_dance_loop = 11.2,
            ezreal_dance_windup = 1.73, ezreal_death = 1.37, ezreal_idle = 2.7, ezreal_idle2 = 3.17,
            ezreal_joke = 5.87, ezreal_laugh = 1.77, ezreal_recall = 8.2, ezreal_recall_leadout = 0.57,
            ezreal_recall_winddown = 3.53, ezreal_run = 1.03, ezreal_run_to_idle = 3.97, ezreal_runhomeguard = 0.83,
            ezreal_spell1 = 0.43, ezreal_spell1_to_idle = 1.03, ezreal_spell1_to_run = 0.73, ezreal_spell2 = 0.37,
            ezreal_spell2_to_idle = 1.17, ezreal_spell2_to_run = 1.13, ["ezreal_spell3_-180"] = 0.43, ["ezreal_spell3_-90"] = 0.43,
            ezreal_spell3_180 = 0.43, ezreal_spell3_90 = 0.43, ezreal_spell3_exit = 1.17, ezreal_spell3_exit_notarget = 0.3,
            ezreal_spell3_exit_notarget_idle = 1.4, ezreal_spell3_exit_notarget_run = 0.83, ezreal_spell3_exit_run = 0.93, ezreal_spell3_generic = 0.43,
            ezreal_spell4 = 1.03, ezreal_spell4_to_idle = 1.57, ezreal_spell4_to_run = 1.23, ezreal_taunt = 3.2,
        },
        impact = { ezreal_attack1 = 9.5, ezreal_attack2 = 9.5, ezreal_crit = 9.5 },   -- castFrame
    },
    attack = {
        anims = { "ezreal_attack1", "ezreal_attack2" }, crit = "ezreal_crit",
        snd = { "sfx_Ezreal_EzrealBasicAttack", "sfx_Ezreal_EzrealBasicAttack2" },
        missile = { vfx = "Ezreal_BA_mis", speed = 2000 },
        hit = "Ezreal_BA_tar", critHit = "Ezreal_BA_crit_tar",
    },
    greet = "vo_Ezreal_FirstEncounter3DGeneral",
    killVo = "vo_Ezreal_Kill3DGeneral",
    passive = {
        name = "Rising Spell Force",
        dv = { AttackSpeedPerStack = 0.1, StackDuration = 6, MaxStacks = 5 },
        ready = function(T) return (T.state().p.stacks or 0) >= D.passive.dv.MaxStacks end,
        text = function(T) local s = T.state().p.stacks or 0; return s > 0 and tostring(s) or "" end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Mystic Shot: a bolt (1200, 2000, 60 wide) at the first enemy for Damage physical; a hit takes CDRefund s off
    -- all his cooldowns
    Q = {
        name = "Mystic Shot", spell = "EzrealQ",
        kind = "line",
        cd = { 5.75, 5.5, 5.25, 5, 4.75, 4.5, 3.5 }, cost = { 28, 31, 34, 37, 40, 43 }, cast = 0.25, anim = "ezreal_spell1", range = 1200, width = 60, speed = 2000,
        vfx = { mis = "Ezreal_Q_mis", hit = "Ezreal_Q_tar" },
        dv = { BaseDamage = { -5, 20, 45, 70, 95, 120, 145 }, CDRefund = 1.5, BaseDamageADRatio = 1.3, BaseDamageAPRatio = 0.4 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + v("BaseDamageADRatio") * T.totalAd() + v("BaseDamageAPRatio") * T.ap() end,
        },
        dmg = { calc = "Damage", type = "physical" },
        snd = { cast = "sfx_Ezreal_EzrealQ_OnCast", mis = "sfx_Ezreal_EzrealQ_OnMissileLaunch", hit = "sfx_Ezreal_EzrealQ_OnHit" },
        vo = "vo_Ezreal_EzrealQ_cast3D",
        onHit = function(T, ctx, e)
            local K = T.state()
            for _, k in ipairs({ "Q", "W", "E", "R" }) do
                local st = K.s[k]
                if st and st.cd > 0 then st.cd = math.max(0, st.cd - T.frames(ctx.sp.dv.CDRefund)) end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Essence Flux: an orb (1200, 1700, 80 wide) passing through everything but a champion (boss or champion monster),
    -- which it sticks to for 4 s (EZ.detonate)
    W = {
        name = "Essence Flux", spell = "EzrealW",
        kind = "line",
        cd = 8, cost = 50, cast = 0.25, anim = "ezreal_spell2", range = 1200, width = 80, speed = 1700,
        dv = { BaseDamage = { 25, 80, 135, 190, 245, 300, 355 }, ManaReturn = 60, DetonationTimeout = 4, APRatio = 1 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 1.15 * T.bonusAd() + v("APRatio") * T.ap() end,
        },
        snd = { cast = "sfx_Ezreal_EzrealW_OnCast", mis = "sfx_Ezreal_EzrealW_OnMissileLaunch", hit = false },
        vo = "vo_Ezreal_EzrealW_cast3D",
        fire = function(T, ctx)
            local sp = ctx.sp
            ctx.wPass = true
            local m
            m = T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, pierce = true, vfx = "Ezreal_W_mis", height = 70,
                spec = { onHit = function(T, c, e)
                    if not T.isChampion(e) or T.state().p.flux and T.state().p.flux.e == e then return end
                    local p = T.state().p
                    if p.flux then T.vfxStop(p.flux.fx) end
                    p.flux = { e = e, rank = c.rank, untilF = T.frame() + T.frames(sp.dv.DetonationTimeout),
                        fx = T.vfx("Ezreal_W_tar", { follow = e, height = T.midHeight(e), track = sp.dv.DetonationTimeout }) }
                    T.play("sfx_Ezreal_EzrealW_OnHit", 0.8)
                    EZ.stack(c)
                    m.left = 0
                end } })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Arcane Shift: blinks up to 475 (League's) toward the cursor, then a bolt (2000) at the nearest enemy within
    -- MissileRange, an Essence Flux carrier first, for Damage magic
    E = {
        name = "Arcane Shift", spell = "EzrealE",
        kind = "circle",
        cd = { 26, 26, 23, 20, 17, 14, 10 }, cost = 70, cast = 0.25, anim = "ezreal_spell3_generic", range = 475, radius = 40,
        dv = { BaseDamage = { 30, 80, 130, 180, 230, 280, 330 }, MissileRange = 750, EAPRatio = 0.75, BoltSpeed = 2000 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 0.6 * T.bonusAd() + v("EAPRatio") * T.ap() end,
        },
        dmg = { calc = "Damage", type = "magic" },
        snd = { cast = "sfx_Ezreal_EzrealE_OnCast", mis = false, hit = "sfx_Ezreal_EzrealEMissile_OnHit" },
        vo = "vo_Ezreal_EzrealE_cast3D",
        fire = function(T, ctx)
            local sp, player, p = ctx.sp, ctx.player, T.state().p
            T.vfx("Ezreal_E_cas", { pos = player.Position })
            local to = Game():GetRoom():GetClampedPosition(ctx.point, 10)
            player.Position = to
            player.Velocity = Vector(0, 0)
            T.vfx("Ezreal_Teleport_Dest", { pos = to })
            T.vfx("Ezreal_E_Flash", { model = true })
            T.play("sfx_Ezreal_EzrealE_return", 0.7)
            local tgt = p.flux and T.validTarget(p.flux.e) and p.flux.e.Position:Distance(to) <= T.lu(sp.dv.MissileRange) and p.flux.e
            if not tgt then
                local bd
                for _, e in ipairs(T.enemiesNear(to, T.lu(sp.dv.MissileRange))) do
                    local d = e.Position:Distance(to)
                    if not bd or d < bd then tgt, bd = e, d end
                end
            end
            if tgt then
                T.play("sfx_Ezreal_EzrealEMissile_OnMissileLaunch", 0.8)
                T.launch(ctx, { from = to, target = tgt, speed = sp.dv.BoltSpeed, vfx = "Ezreal_E_mis", height = 70,
                    spec = { dmg = sp.dmg, vfx = { hit = "Ezreal_E_tar" } } })
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Trueshot Barrage: after a 1 s wind-up, an arc (2000, 160 wide) across the room through everything: Damage magic
    -- to champions, DamageMinionMonster to the rest, 10% less for each enemy before it (down to 30%)
    R = {
        name = "Trueshot Barrage", spell = "EzrealR",
        kind = "line",
        cd = { 10, 120, 105, 90, 10, 10, 10 }, cost = 100, cast = 1, anim = "ezreal_spell4", range = 25000, width = 160, speed = 2000,
        dv = { BaseDamage = { 100, 350, 600, 850, 1100, 1350, 1600 }, DamageReductionPerHit = 0.1, MinimumDamagePercent = 0.3, RAPRatio = 1.2, BaseDamageMinionMonster = { 75, 150, 225, 300, 375, 450, 525 } },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 1.1 * T.bonusAd() + v("RAPRatio") * T.ap() end,
            DamageMinionMonster = function(T, v, c) return v("BaseDamageMinionMonster") + 1 * T.bonusAd() + 1.1 * T.ap() end,
        },
        snd = { cast = "sfx_Ezreal_EzrealR_OnCast", mis = "sfx_Ezreal_EzrealR_OnMissileLaunch", hit = false },
        vo = "vo_Ezreal_EzrealR_cast3D",
        fire = function(T, ctx)
            local sp = ctx.sp
            local n = 0
            T.vfx("Ezreal_R_bow_01", { model = true })
            T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, pierce = true, vfx = "Ezreal_R_mis", height = 80,
                spec = { dmg = function(T, rank, c, e)
                        local base = T.calc(sp, T.isChampion(e) and "Damage" or "DamageMinionMonster", rank)
                        local m = math.max(sp.dv.MinimumDamagePercent, 1 - sp.dv.DamageReductionPerHit * n)
                        n = n + 1
                        return base * m
                    end, dmgType = "magic", vfx = { hit = "Ezreal_R_tar" }, snd = { hit = "sfx_Ezreal_EzrealR_OnHit" } } })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = 0, stackLeft = 0 } end,
        asBonus = function(T) local p = T.state().p; return (p.stacks or 0) * D.passive.dv.AttackSpeedPerStack end,
        onAutoHit = function(T, player, t, dealt, crit)
            if not t.isGrid then EZ.detonate(player, t, nil) end
        end,
        onSpellHit = function(T, ctx, e)
            if ctx.wPass then return end   -- Essence Flux's orb passing through
            EZ.stack(ctx)
            EZ.detonate(ctx.player, e, ctx)
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.stackLeft > 0 then
                p.stackLeft = p.stackLeft - 1
                if p.stackLeft == 0 then p.stacks = 0; T.vfxStop(p.glow); T.recache() end
            end
            if p.flux and (T.frame() > p.flux.untilF or not T.validTarget(p.flux.e)) then T.vfxStop(p.flux.fx); p.flux = nil end
        end,
        newRoom = function(T) local p = T.state().p; p.flux = nil end,
    },
}) D = kit.def
