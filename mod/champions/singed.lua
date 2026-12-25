-- Singed. Numbers from ../reference/league/singed (scripts/champ_info.py singed), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D
local kit = T.define("singed", {
    base = { hp = 650, hpLvl = 96, regen = 9.5, regenLvl = 0.55, ad = 63, adLvl = 3.4, armor = 34, armorLvl = 4.2, mr = 32, mrLvl = 2.05, ms = 345, range = 125, as = 0.7, asLvl = 0.019, windupOffset = -0.1 },
    mana = { 330, 45, 1.5, 0.11 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "singed_idle1", run = "singed_run", death = "singed_death", runSpeed = 338.4,   -- the run clip's own speed (feet) x skin scale
        len = {
            singed_attack1 = 1, singed_attack2 = 1, singed_base_idle2run = 0.2, singed_base_run2idle = 0.2,
            singed_channel = 1.03, singed_channel_windup = 1.03, singed_crit = 1, singed_dance = 5.03,
            singed_death = 1.8, singed_idle1 = 1.67, singed_idle2 = 2.67, singed_idle3 = 2.33,
            singed_laugh = 2.7, singed_run = 1, singed_spell1 = 1, singed_spell2 = 1.03,
            singed_spell3 = 2.37, singed_spell4 = 0.97, singed_spell5 = 1, singed_taunt = 2.67,
        },
        impact = { singed_attack1 = 14.645, singed_attack2 = 14.5, singed_crit = 14.5 },   -- castFrame
    },
    attack = {
        anims = { "singed_attack1", "singed_attack2" }, crit = "singed_crit",
        snd = { "sfx_Singed_SingedBasicAttack", "sfx_Singed_SingedBasicAttack2" },
        hit = "Singed_BA_tar", critHit = "Singed_BA_crit_tar",
    },
    greet = "vo_Singed_Move2DStandard",
    killVo = "vo_Singed_Laugh3DGeneral",
    -- Noxious Slipstream: passing within 225 of a champion (Isaac's bosses and champion monsters) gives 25% move speed
    -- for 2 s, once per 8 s per champion
    passive = {
        name = "Noxious Slipstream",
        dv = { MSPercent = 0.25, MSDuration = 2, PerTargetCD = 8, TriggerArea = 225 },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Poison Trail (toggle, 13 mana a second): clouds behind him for 3.25 s; enemies in them are poisoned for 2 s,
    -- DamagePerSecond in 4 ticks a second
    Q = {
        name = "Poison Trail", spell = "PoisonTrail",
        kind = "self",
        cd = 0, cost = 13, radius = 210,
        dv = { BaseDamagePerSecond = { 10, 20, 30, 40, 50, 60, 70 }, APRatioPerSecond = 0.425, ToggleCooldown = 1, CloudDuration = 3.25, PoisonDuration = 2, TicksPerSecond = 4, MaxLingerTicks = 8 },
        calc = {
            DamagePerSecond = function(T, v, c) return v("BaseDamagePerSecond") + v("APRatioPerSecond") * T.ap() end,
            ApproximateTotalDamageTooltip = function(T, v, c) return (c("DamagePerSecond")) * (4.75) end,
        },
        snd = { cast = false, mis = false, hit = false },
        fire = function(T, ctx)
            local K = T.state()
            K.p.trail = { drop = 0, fx = T.vfx("Singed_Q_Trail", { model = true }) }
            T.vfx("Singed_Q_Cast", { model = true })
            T.play("sfx_Singed_PoisonTrail_OnBuffActivate", 0.7)
            K.s.Q.recast = { left = 1e9, text = "on" }
        end,
        recast = function(T, rc)   -- off; the toggle has a 1 s cooldown
            local K = T.state()
            if K.p.trail then T.vfxStop(K.p.trail.fx) end
            K.p.trail = nil
            K.s.Q.recast = nil
            K.s.Q.cd = T.frames(D.Q.dv.ToggleCooldown)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Mega Adhesive: a cask at a point within 1000 lands after 0.375 s, leaving glue (radius 265) for 3 s that slows
    -- by SlowPercent. (Grounding has no Isaac counterpart: monsters don't dash.)
    W = {
        name = "Mega Adhesive", spell = "MegaAdhesive",
        kind = "circle",
        cd = { 17, 17, 16, 15, 14, 13, 13 }, cost = { 60, 70, 80, 90, 100, 100 }, cast = 0.25, anim = "singed_spell3", range = 1000, radius = 265,
        dv = { SlowPercent = { 45, 50, 55, 60, 65, 70, 75 }, WDuration = 3, WRadius = 265, DelayExecute = 0.375 },
        snd = { cast = "sfx_Singed_MegaAdhesive_OnCast", mis = false, hit = false },
        vfx = { cast = "Singed_W_cas_01" },
        fire = function(T, ctx)
            local sp, r, K = ctx.sp, ctx.rank, T.state()
            local pos = ctx.point
            T.vfx("Singed_W_Mis", { pos = ctx.player.Position, dir = ctx.dir, track = T.calc(sp, "DelayExecute", r) })
            local slow, secs = T.calc(sp, "SlowPercent", r) / 100, T.calc(sp, "WDuration", r)
            T.zone(ctx, pos, { radius = T.calc(sp, "WRadius", r), delay = T.calc(sp, "DelayExecute", r), seconds = secs,
                every = 0.25, spec = false, vfx = "Singed_W_green_pool",
                onLand = function(_, _, z)
                    T.play("sfx_Singed_MegaAdhesive_OnBuffActivate", 0.8)
                    K.p.glue = { pos = pos, radius = z.radius, left = T.frames(secs) }
                end,
                onTick = function(_, _, z)
                    for _, e in ipairs(T.enemiesNear(z.pos, z.radius)) do T.slow(e, slow, 0.3) end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Fling: an enemy within 125 is thrown 420 over his shoulder for BaseDamage plus MaxHPDamage% of its max health
    -- (at most 300 to non-champions); landing in the glue roots it. Bosses take the damage but stay put.
    E = {
        name = "Fling", spell = "Fling",
        kind = "target",
        cd = { 10, 10, 9.5, 9, 8.5, 8, 8 }, cost = { 60, 70, 80, 90, 100, 110 }, cast = 0.25, anim = "singed_spell5", range = 125,
        dv = { BaseDamageValue = { 50, 50, 60, 70, 80, 90, 100 }, RootDuration = { 0.75, 1, 1.25, 1.5, 1.75, 2, 2.25 }, MaxHPDamage = { 6, 6, 6.5, 7, 7.5, 8, 8.5 }, FlingDistance = 420, NonChampionDamageCap = 300, FlightTime = 0.5 },
        calc = {
            BaseDamage = function(T, v, c) return v("BaseDamageValue") + 0.55 * T.ap() end,
        },
        snd = { cast = "sfx_Singed_Fling_OnCast", mis = false, hit = false },
        vo = "vo_Singed_Fling_cast3D",
        fire = function(T, ctx)
            local sp, r, K, player = ctx.sp, ctx.rank, T.state(), ctx.player
            local e = ctx.target
            if not T.validTarget(e) then return end
            local hpUnit = T.DMG_PER_LEAGUE * T.C.damageScale   -- Isaac HP per League HP
            local pct = T.calc(sp, "MaxHPDamage", r) / 100 * T.pctHp(e, e.MaxHitPoints) / hpUnit
            if not T.isChampion(e) then pct = math.min(pct, T.calc(sp, "NonChampionDamageCap", r)) end
            T.damage(player, e, T.calc(sp, "BaseDamage", r) + pct, "magic")
            T.vfx("Singed_E_tar_Fling_01", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Singed_Fling_OnHit", 0.9)
            if e:IsBoss() then return end
            local land = T.room():FindFreeTilePosition(player.Position - ctx.dir * T.lu(T.calc(sp, "FlingDistance", r)), 0)
            local secs = T.calc(sp, "FlightTime", r)
            T.knockUp(e, secs)
            K.p.fling = { e = e, from = e.Position, to = land, t = 0, total = T.frames(secs), root = T.calc(sp, "RootDuration", r) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Insanity Potion: 25 s of StatAmount ability power, armor, magic resist, move speed, health regen and mana regen.
    -- (Its Grievous Wounds: Isaac's monsters don't heal.)
    R = {
        name = "Insanity Potion", spell = "InsanityPotion",
        kind = "self",
        cd = 100, cost = 100, cast = 0.25, anim = "singed_spell2",
        dv = { StatAmount = { -5, 25, 55, 85, 115, 145, 175 }, Duration = 25, GrievousAmount = 0.4, GrievousDuration = 1 },
        snd = { cast = "sfx_Singed_InsanityPotion_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, K = ctx.sp, ctx.rank, T.state()
            local amt = T.calc(sp, "StatAmount", r)
            T.play("sfx_Singed_InsanityPotion_OnBuffActivate", 0.9)
            T.vfxStop(K.p.rFx); T.vfxStop(K.p.rSteam)
            K.p.rFx = T.vfx("Singed_R_buf", { model = true, bone = "C_Buffbone_Glb_Head_Loc" })
            K.p.rSteam = T.vfx("Singed_R_steam", { model = true })
            T.buff("R", { ap = amt, armor = amt, mr = amt, ms = amt / T.ms(), regen = amt, seconds = T.calc(sp, "Duration", r),
                onEnd = function()
                    T.vfxStop(K.p.rFx); T.vfxStop(K.p.rSteam); K.p.rFx, K.p.rSteam = nil, nil
                    T.play("sfx_Singed_InsanityPotion_OnBuffDeactivate", 0.8)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { clouds = {}, poison = {}, draft = {} } end,
        tick = function(T, player)
            local K = T.state()
            local p = K.p
            local q = D.Q
            local rq = T.rank("Q")
            -- the trail: a cloud every 0.25 s while on; 13 mana a second
            if p.trail then
                if not T.spend(q.cost / T.FPS) then D.Q.recast(T, K.s.Q.recast)
                else
                    p.trail.drop = p.trail.drop - 1
                    if p.trail.drop <= 0 then
                        p.trail.drop = T.frames(1 / q.dv.TicksPerSecond)
                        p.clouds[#p.clouds + 1] = { pos = player.Position, left = T.frames(q.dv.CloudDuration) }
                    end
                end
            end
            local poisonFrames = T.frames(q.dv.PoisonDuration)
            for i = #p.clouds, 1, -1 do
                local c = p.clouds[i]
                c.left = c.left - 1
                if c.left <= 0 then table.remove(p.clouds, i)
                else
                    for _, e in ipairs(T.enemiesNear(c.pos, T.lu(q.radius))) do
                        if not e.isGrid then
                            local h = GetPtrHash(e)
                            local ps = p.poison[h]
                            if not ps then
                                ps = { e = e, tick = 0 }
                                p.poison[h] = ps
                                T.vfx("Singed_Q_Cast_enemy", { follow = e, height = T.midHeight(e) })
                            end
                            ps.left = poisonFrames
                        end
                    end
                end
            end
            local every = T.frames(1 / q.dv.TicksPerSecond)
            for h, ps in pairs(p.poison) do
                ps.left = ps.left - 1
                ps.tick = ps.tick + 1
                if ps.left <= 0 or not T.validTarget(ps.e) then p.poison[h] = nil
                elseif ps.tick >= every then
                    ps.tick = 0
                    T.damage(player, ps.e, T.calc(q, "DamagePerSecond", math.max(1, rq)) / q.dv.TicksPerSecond, "magic")
                end
            end
            -- glue (for Fling's root)
            if p.glue then p.glue.left = p.glue.left - 1; if p.glue.left <= 0 then p.glue = nil end end
            -- Fling's flight
            local f = p.fling
            if f then
                f.t = f.t + 1
                if not T.validTarget(f.e) then p.fling = nil
                else
                    local a = math.min(1, f.t / f.total)
                    f.e.Position = f.from + (f.to - f.from) * a
                    f.e.Velocity = Vector(0, 0)
                    if a >= 1 then
                        p.fling = nil
                        T.vfx("Singed_E_tar_fling_land", { pos = f.e.Position })
                        T.play("sfx_Singed_Fling_land", 0.8)
                        if p.glue and f.e.Position:Distance(p.glue.pos) <= p.glue.radius then
                            T.root(f.e, f.root)
                            T.vfx("Singed_W_Root", { follow = f.e, height = 0 })
                        end
                    end
                end
            end
            -- Noxious Slipstream
            local pd = D.passive.dv
            for h, left in pairs(p.draft) do p.draft[h] = left > 1 and left - 1 or nil end
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(pd.TriggerArea))) do
                if not e.isGrid and T.isChampion(e) and not p.draft[GetPtrHash(e)] then
                    p.draft[GetPtrHash(e)] = T.frames(pd.PerTargetCD)
                    T.buff("P", { ms = pd.MSPercent, seconds = pd.MSDuration })
                    T.vfx("Singed_P_timer", { model = true })
                    T.play("sfx_Singed_Passive_buffactivate", 0.7)
                end
            end
            -- Insanity Potion's health and mana regen (per 5 s, as League's stats)
            local b = K.buffs.R
            if b then
                T.heal(player, b.regen / 5 / T.FPS)
                T.restoreMana(b.regen / 5 / T.FPS)
            end
        end,
        newRoom = function(T)
            local K = T.state()
            local p = K.p
            p.clouds, p.poison, p.glue, p.fling, p.rFx, p.rSteam = {}, {}, nil, nil, nil, nil
            if p.trail then p.trail.fx = T.vfx("Singed_Q_Trail", { model = true }) end
        end,
    },
})
D = kit.def
