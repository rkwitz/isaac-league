-- Veigar. Numbers from ../reference/league/veigar (scripts/champ_info.py veigar), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

-- a stack of Phenomenal Evil the first time each cast strikes a champion
local function Stack(T, e, ctx)
    if e.isGrid or not T.isChampion(e) then return end
    ctx.stacked = ctx.stacked or {}
    local h = GetPtrHash(e)
    if ctx.stacked[h] then return end
    ctx.stacked[h] = true
    local p = T.state().p
    p.stacks = p.stacks + D.passive.dv.dAbilityStacks
end

local kit = T.define("veigar", {
    base = { hp = 580, hpLvl = 108, regen = 6.5, regenLvl = 0.6, ad = 52, adLvl = 2.7, armor = 18, armorLvl = 5.2, mr = 32, mrLvl = 1.3, ms = 340, range = 550, as = 0.625, asLvl = 0.0224, windupOffset = -0.1091 },
    mana = { 490, 26, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "veigar_idle1", run = "veigar_run", death = "veigar_death", runSpeed = 324,   -- the run clip's own speed (feet) x skin scale
        len = {
            veigar_attack1 = 0.73, veigar_attack2 = 0.73, veigar_channel = 1.03, veigar_channel_windup = 1.03,
            veigar_dance = 5.87, veigar_death = 1.7, veigar_idle1 = 1.03, veigar_idle2 = 2.03,
            veigar_idle3 = 1.8, veigar_laugh = 1.03, veigar_run = 1.03, veigar_spell2 = 1.03,
            veigar_spell3 = 1.03, veigar_taunt = 2.37,
        },
        impact = { veigar_attack1 = 9, veigar_attack2 = 9 },   -- castFrame
    },
    attack = {
        anims = { "veigar_attack1", "veigar_attack2" }, crit = "veigar_attack2",
        snd = { "sfx_Veigar_VeigarBasicAttack", "sfx_Veigar_VeigarBasicAttack2" },
        missile = { vfx = "Veigar_BA_mis", speed = 1500 },
        hit = "Veigar_BA_tar", critHit = "globalhit_physical_crit",
    },
    greet = "vo_Veigar_Move2DStandard",
    killVo = "vo_Veigar_Laugh3DGeneral",
    -- Phenomenal Evil Power: a stack (1 AP each) when an ability strikes a champion (Isaac's bosses and champion
    -- monsters), 5 more for a champion takedown; Baleful Strike kills add 1, or 3 for big targets (same
    -- champions). Stacks last the run. Every 50 take 10% off Dark Matter's cooldown.
    passive = {
        name = "Phenomenal Evil Power",
        dv = { dQKillStacks = 1, dAbilityStacks = 1, dTakedownStacks = 5, dQKillStacksLarge = 3, PStacksPerDarkMatterCDR = 50, DarkMatterCDRIncrement = 0.1 },
        calc = {
            APPerStack = function(T, v, c) return 1 end,
        },
        tip = "League's tooltip text (taken out of the history)",
        text = function(T) local s = T.state().p.stacks or 0; return s > 0 and tostring(s) or nil end,
    },
    -- Baleful Strike: a bolt (1050 at 2200) through the first two enemies
    Q = {
        name = "Baleful Strike", spell = "VeigarBalefulStrike",
        kind = "line", pierce = 2,
        cd = { 6.5, 6, 5.5, 5, 4.5, 4, 3.5 }, cost = { 30, 35, 40, 45, 50, 50 }, cast = 0.25, anim = "veigar_attack2", range = 1050, width = 70, speed = 2200,
        vfx = { cast = "Veigar_Q_Cas", mis = "Veigar_Q_mis", hit = "Veigar_Q_tar" },
        dv = { APRatio = { 0.45, 0.5, 0.55, 0.6, 0.65, 0.7, 0.75 }, BaseDamage = { 40, 80, 120, 160, 200, 240, 280 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Veigar_VeigarBalefulStrike_OnCast", mis = "sfx_Veigar_VeigarBalefulStrikeMis_OnMissileLaunch", hit = "sfx_Veigar_VeigarBalefulStrikeMis_OnHit" },
        onHit = function(T, ctx, e)
            if e.isGrid then return end
            local p = T.state().p
            p.qMark[GetPtrHash(e)] = T.frame()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Dark Matter: lands 1.2 s later in a 225 circle. BaseCooldown 8 (the bin's own cooldown is 0), less 10% per 50 stacks
    W = {
        name = "Dark Matter", spell = "VeigarDarkMatter",
        kind = "circle",
        cd = 8, cost = { 60, 65, 70, 75, 80, 85 }, cast = 0.25, anim = "veigar_spell2", range = 950, radius = 225,
        vfx = { cast = "Veigar_W_cas" },
        dv = { APRatio = { 0.6, 0.7, 0.8, 0.9, 1, 1.1, 1.2 }, BaseDamage = { 30, 85, 140, 195, 250, 305, 360 }, ImpactDelay = 1.2, BaseCooldown = 8 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Veigar_VeigarDarkMatter_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, K = ctx.sp, ctx.rank, T.state()
            local pv = D.passive.dv
            local steps = math.floor((K.p.stacks or 0) / pv.PStacksPerDarkMatterCDR)
            K.s.W.cd = T.frames(T.calc(sp, "BaseCooldown", r) * math.max(0, 1 - steps * pv.DarkMatterCDRIncrement))
            T.zone(ctx, ctx.point, { radius = sp.radius, delay = T.calc(sp, "ImpactDelay", r), vfx = "Veigar_W_warning",
                onLand = function(T, c, z)
                    T.vfx("Veigar_W_aoe_explosion", { pos = z.pos })
                    T.play("sfx_Veigar_VeigarDarkMatter_hit", 0.9)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Event Horizon: after 0.5 s a cage (radius 390) stands for 3 s; an enemy crossing its edge is stunned (a freeze),
    -- once per cast
    E = {
        name = "Event Horizon", spell = "VeigarEventHorizon",
        kind = "circle",
        cd = { 20, 20, 18.5, 17, 15.5, 14, 14 }, cost = { 70, 75, 80, 85, 90, 95 }, cast = 0.25, anim = "veigar_spell3", range = 700, radius = 390,
        vfx = { cast = "Veigar_E_cas" },
        dv = { StunDuration = { 1.25, 1.5, 1.75, 2, 2.25, 2.5, 2.75 }, CageDelay = 0.5, CageDuration = 3 },
        snd = { cast = "sfx_Veigar_VeigarEventHorizon_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local stunned = {}
            local secs = T.calc(sp, "CageDuration", r)
            T.zone(ctx, ctx.point, { radius = sp.radius + 60, delay = T.calc(sp, "CageDelay", r), seconds = secs, every = 1 / 30,
                vfx = "Veigar_E_Warning_Green", spec = false,
                onLand = function(T, c, z)
                    T.vfx("Veigar_E_cage_green", { pos = z.pos, track = secs })
                    T.play("sfx_Veigar_VeigarEventHorizon_buffactivate", 0.9)
                    T.play("sfx_Veigar_VeigarEventHorizon_loop", 0.5)
                end,
                onTick = function(T, c, z)
                    local edge, band = T.lu(sp.radius), T.lu(40)
                    for _, e in ipairs(T.enemiesNear(z.pos, edge + band + 40)) do
                        local h = GetPtrHash(e)
                        if not e.isGrid and not stunned[h] and math.abs(e.Position:Distance(z.pos) - edge) <= band + e.Size then
                            stunned[h] = true
                            T.stun(e, T.calc(sp, "StunDuration", r))
                            T.vfx("Veigar_E_des_cas_enemy_01", { follow = e, height = T.midHeight(e) })
                            Stack(T, e, c)
                        end
                    end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Primordial Burst: an accelerating bolt (500 to 4000, +4000/s) at an enemy; up to double damage with missing
    -- health, full double below 33%
    R = {
        name = "Primordial Burst", spell = "VeigarR",
        kind = "target",
        cd = { 120, 120, 90, 60, 30, 30, 30 }, cost = 100, cast = 0.25, anim = "veigar_attack2", range = 650,
        vfx = { cast = "Veigar_R_cas" },
        dv = { APRatio = { 0.6, 0.65, 0.7, 0.75, 0.8, 0.85, 0.9 }, BaseDamage = { 100, 175, 250, 325, 400, 475, 550 }, MaxExecuteMult = 2,
               InitialSpeed = 500, MaxSpeed = 4000, Acceleration = 4000, MaxAtHealth = 0.33 },
        calc = {
            MinDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            MaxDamage = function(T, v, c) return c("MinDamage") * v("MaxExecuteMult") end,
        },
        dmg = function(T, rank, ctx, e)
            local sp = ctx.sp
            local missing = (e.MaxHitPoints or 0) > 0 and (1 - e.HitPoints / e.MaxHitPoints) or 0
            local f = math.min(1, missing / (1 - T.calc(sp, "MaxAtHealth", rank)))
            return T.calc(sp, "MinDamage", rank) * (1 + (T.calc(sp, "MaxExecuteMult", rank) - 1) * f)
        end,
        dmgType = "magic",
        snd = { cast = "sfx_Veigar_VeigarR_OnCast", mis = "sfx_Veigar_VeigarR_OnMissileLaunch", hit = "sfx_Veigar_VeigarR_OnHit" },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local t = ctx.target
            if not T.validTarget(t) then return end
            local low = t.HitPoints / math.max(1, t.MaxHitPoints) < T.calc(sp, "MaxAtHealth", r)
            local m = T.launch(ctx, { target = t, speed = T.calc(sp, "InitialSpeed", r), vfx = low and "Veigar_R_mis_max" or "Veigar_R_mis",
                onArrive = function(T, c, e)
                    local max = e.HitPoints / math.max(1, e.MaxHitPoints) < T.calc(sp, "MaxAtHealth", r)
                    T.vfx(max and "Veigar_R_tar_max" or "Veigar_R_tar", { follow = e, height = T.midHeight(e) })
                    T.state().p.rMark[GetPtrHash(e)] = T.frame()
                    T.hit(c, e)
                end })
            m.accel = true
            T.state().p.rMis = m
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "stacks" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { stacks = 0, qMark = {}, rMark = {} } end,
        ap = function(T) return (T.state().p.stacks or 0) * T.calc(D.passive, "APPerStack", 1) end,
        onSpellHit = function(T, ctx, e) Stack(T, e, ctx) end,
        onKill = function(T, player, npc)
            local p = T.state().p
            local h, now = GetPtrHash(npc), T.frame()
            local pv = D.passive.dv
            local champ = T.isChampion(npc)
            local gain = champ and pv.dTakedownStacks or 0
            if p.qMark[h] and now - p.qMark[h] <= 15 then
                gain = gain + (champ and pv.dQKillStacksLarge or pv.dQKillStacks)
                T.vfx("Veigar_Q_powerup", { model = true })
            end
            if p.rMark[h] and now - p.rMark[h] <= 15 then
                T.vfx("Veigar_R_Laugh", { model = true })
                T.vo("vo_Veigar_Kill3DR", 1)
            end
            p.qMark[h], p.rMark[h] = nil, nil
            p.stacks = p.stacks + gain
        end,
        -- Primordial Burst speeds up in flight
        tick = function(T, player)
            local p = T.state().p
            local m = p.rMis
            if not m then return end
            local dv = D.R.dv
            m.speed = math.min(T.perFrame(dv.MaxSpeed), m.speed + T.perFrame(dv.Acceleration) / 30)
            if not T.validTarget(m.target) or m.speed <= 0 then p.rMis = nil end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.qMark, p.rMark, p.rMis = {}, {}, nil
        end,
    },
})
D = kit.def
