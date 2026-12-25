-- Ryze. Numbers from ../reference/league/ryze (scripts/champ_info.py ryze), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local function bounceRange(T, e, small, large) return T.lu(T.isChampion(e) and large or small) end

-- Flux on an enemy (true if there was any): W and Overload use it up
local function Unflux(T, e)
    local p = T.state().p
    local f = p.flux[GetPtrHash(e)]
    if not f then return false end
    T.vfxStop(f.fx)
    T.vfx("Ryze_E_Debuff_Break", { follow = e, height = T.midHeight(e) })
    p.flux[GetPtrHash(e)] = nil
    return true
end

-- Realm Warp's far end: the point, brought back into the room and off rocks and pits
local function warpTo(T, player, to)
    local room = T.room()
    local back = (player.Position - to):Normalized() * 10
    for _ = 1, 400 do
        if room:IsPositionInRoom(to, 10) then break end
        to = to + back
    end
    return room:FindFreeTilePosition(to, 0)
end

-- W and E charge a rune and refresh Overload
local function Rune(T)
    local p, K = T.state().p, T.state()
    p.runes = math.min(D.Q.dv.MaximumRunes, p.runes + 1)
    p.runeLeft = T.frames(D.Q.dv.RuneDuration)
    K.s.Q.cd = 0
end

-- Spell Flux lands: damage, then Flux (spreading first if the enemy already had it)
local function Flux(T, ctx, e)
    if e.isGrid then T.hit(ctx, e); return end
    local p, sp = T.state().p, ctx.sp
    local h = GetPtrHash(e)
    local had = p.flux[h] ~= nil
    T.hit(ctx, e)
    if not T.validTarget(e) then return end
    if p.flux[h] then T.vfxStop(p.flux[h].fx) end
    local secs = T.calc(sp, "DebuffDuration", ctx.rank)
    p.flux[h] = { e = e, left = T.frames(secs),
        fx = T.vfx(T.isChampion(e) and "Ryze_E_Debuff" or "Ryze_E_Debuff_Minion", { follow = e, height = T.midHeight(e), track = secs }) }
    if not had then return end
    local reach = bounceRange(T, e, sp.dv.BounceRadius, sp.dv.BounceRadiusLargeUnit)
    for _, o in ipairs(T.enemiesNear(e.Position, reach)) do
        if not o.isGrid and not ctx.hits[GetPtrHash(o)] then
            T.launch(ctx, { from = e.Position, target = o, speed = sp.dv.BounceSpeed, vfx = "Ryze_E_mis_bounce",
                onArrive = function(T, c, t) Flux(T, c, t) end })
        end
    end
end

-- Overload lands: Flux makes it hit harder and jump to the other Flux-marked enemies nearby
local function Overload(T, ctx, e)
    if e.isGrid then T.hit(ctx, e); return end
    local sp = ctx.sp
    local fluxed = Unflux(T, e)
    local mult = fluxed and 1 + T.calc(D.R, "OverloadDamageBonus", T.rank("R")) / 100 or 1
    T.hit(ctx, e, mult)
    T.play(fluxed and "sfx_Ryze_RyzeQ_hit_empowered" or (ctx.bounced and "sfx_Ryze_RyzeQ_hit_bounce" or "sfx_Ryze_RyzeQ_hit"), 0.9)
    if not fluxed then return end
    local p = T.state().p
    local reach = bounceRange(T, e, D.E.dv.BounceRadius, 500)
    for _, o in ipairs(T.enemiesNear(e.Position, reach)) do
        if not o.isGrid and p.flux[GetPtrHash(o)] and not ctx.hits[GetPtrHash(o)] then
            ctx.bounced = true
            T.launch(ctx, { from = e.Position, target = o, speed = sp.dv.BounceSpeed, vfx = "Ryze_Q_Mis",
                onArrive = function(T, c, t) Overload(T, c, t) end })
        end
    end
end

local kit = T.define("ryze", {
    base = { hp = 620, hpLvl = 124, regen = 8, regenLvl = 0.8, ad = 55, adLvl = 3, armor = 22, armorLvl = 4.7, mr = 32, mrLvl = 1.3, ms = 340, range = 550, as = 0.658, asLvl = 0.0211, windupOffset = -0.1 },
    mana = { 300, 70, 1.6, 0.2 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "ryze_idle1", run = "ryze_run_fast", death = "ryze_death", runSpeed = 318.5,   -- the run clip's own speed (feet) x skin scale
        spawn = "ryze_respawn",   -- played in the recall arrival beam
        len = {
            ryze_attack1 = 2.03, ryze_attack2 = 2.03, ryze_attack3 = 2.03, ryze_attack4 = 2.03,
            ryze_channel = 1.03, ryze_channel_windup = 2.37, ryze_dance = 4.2, ryze_death = 4.37,
            ryze_idle1 = 3.57, ryze_idlein = 7.9, ryze_joke = 6.7, ryze_laugh = 3.87,
            ryze_recall = 8.7, ryze_respawn = 1.9, ryze_run_fast = 1.1, ryze_run_haste = 1.37,
            ryze_spell1 = 1.53, ryze_spell2 = 1.53, ryze_spell3 = 1.53, ryze_spell4 = 4.7,
            ryze_spell4_running = 2.37, ryze_spell4_running_winddown = 0.53, ryze_spell4_winddown = 0.57, ryze_taunt = 4.7,
        },
        impact = { ryze_attack1 = 9, ryze_attack2 = 9, ryze_attack3 = 9, ryze_attack4 = 9 },   -- castFrame
    },
    attack = {
        anims = { "ryze_attack1", "ryze_attack2", "ryze_attack3", "ryze_attack4" }, crit = "ryze_attack1",
        snd = { "sfx_Ryze_RyzeBasicAttack", "sfx_Ryze_RyzeBasicAttack2", "sfx_Ryze_RyzeBasicAttack3", "sfx_Ryze_RyzeBasicAttack4" },
        missile = { vfx = "Ryze_BA_Mis", speed = 2400 },
        hit = "Ryze_BA_Tar", critHit = "Ryze_BA_Tar",
    },
    greet = "vo_Ryze_Move2DFirst",
    killVo = "vo_Ryze_Kill3DGeneral",
    -- Arcane Mastery: 10% more max mana per 100 AP; his abilities add a share of his bonus mana (Isaac has no
    -- mana items, so this is all of it)
    passive = {
        name = "Arcane Mastery",
        dv = { PercentManaIncrease = 10, APAmount = 100 },
        calc = {
            PassiveManaCalcTooltip = function(T, v, c) return v("PercentManaIncrease") * T.ap() / v("APAmount") end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Overload: a bolt (1000 at 1700) at the first enemy. Flux on it is used up for R's OverloadDamageBonus more
    -- damage, and the bolt jumps (1500) on to every Flux-marked enemy within 350 (500 from a champion). Casting
    -- spends the runes W and E charge; two give MovementSpeedAmount for 2 s.
    Q = {
        name = "Overload", spell = "RyzeQWrapper",
        kind = "line",
        cd = 5, cost = { 40, 38, 36, 34, 32, 32 }, cast = 0.25, anim = "ryze_spell1", range = 1000, width = 55, speed = 1700,
        vfx = { cast = "Ryze_Q_cas", mis = "Ryze_Q_Mis", hit = "Ryze_Q_tar" },
        dv = { BaseDamage = { 55, 75, 95, 115, 135, 155, 175 }, MovementSpeedAmount = { 25, 30, 35, 40, 45, 50, 55 }, MovementSpeedDuration = 2, MaximumRunes = 2, RuneDuration = 4, BounceSpeed = 1500 },
        calc = {
            QDamageCalc = function(T, v, c) return v("BaseDamage") + 0.55 * T.ap() + 0.02 * T.bonusMana() end,
        },
        dmg = { calc = "QDamageCalc", type = "magic" },
        snd = { cast = "sfx_Ryze_RyzeQ_OnCast", mis = "sfx_Ryze_RyzeQ_OnMissileLaunch", hit = false },
        vo = "vo_Ryze_RyzeQ_cast3D",
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            if p.runes >= T.calc(sp, "MaximumRunes", r) then
                local secs = T.calc(sp, "MovementSpeedDuration", r)
                T.buff("Q", { ms = T.calc(sp, "MovementSpeedAmount", r) / 100, seconds = secs })
                T.vfx("Ryze_Q_Haste", { model = true, track = secs })
            end
            p.runes, p.runeLeft = 0, 0
            ctx.hits = {}
            T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, onArrive = function(T, c, e) Overload(T, c, e) end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Rune Prison: an enemy within 550: damage and a 50% slow for 1.5 s, or with Flux (used up) a root (a freeze)
    W = {
        name = "Rune Prison", spell = "RyzeW",
        kind = "target",
        cd = { 11, 11, 10.5, 10, 9.5, 9, 8.5 }, cost = { 50, 60, 70, 80, 90, 100 }, cast = 0.25, anim = "ryze_spell2", range = 550,
        vfx = { cast = "Ryze_W_cas" },
        dv = { SlowAmount = 0.5, BaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, CCDuration = 1.5 },
        calc = {
            WDamageCalc = function(T, v, c) return v("BaseDamage") + 0.7 * T.ap() + 0.03 * T.bonusMana() end,
        },
        dmg = { calc = "WDamageCalc", type = "magic" },
        snd = { cast = "sfx_Ryze_RyzeW_OnCast", mis = false, hit = false },
        vo = "vo_Ryze_RyzeW_cast3D",
        fire = function(T, ctx)
            local sp, r, e = ctx.sp, ctx.rank, ctx.target
            Rune(T)
            if not T.validTarget(e) then return end
            local fluxed = Unflux(T, e)
            T.hit(ctx, e)
            if not e:Exists() or e:IsDead() then
                T.vfx(fluxed and "Ryze_W_tar_empowered_kill" or "Ryze_W_tar_kill", { pos = e.Position, height = T.midHeight(e) })
                return
            end
            local secs = T.calc(sp, "CCDuration", r)
            if fluxed then
                T.root(e, secs)
                T.vfx("Ryze_W_tar_empowered", { follow = e, height = 0, track = secs })
                T.play("sfx_Ryze_RyzeW_empowered_hit", 0.9)
            else
                T.slow(e, T.calc(sp, "SlowAmount", r), secs)
                T.vfx("Ryze_W_tar", { follow = e, height = 0, track = secs })
                T.play("sfx_Ryze_RyzeW_hit", 0.9)
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Spell Flux: an orb (4000) at an enemy within 550: damage and Flux for 4 s. An enemy already in Flux spreads it
    -- (orbs at 1500) to every enemy within 350 (400 from a champion), which spread on in turn.
    E = {
        name = "Spell Flux", spell = "RyzeE",
        kind = "target",
        cd = { 3.75, 3.5, 3.25, 3, 2.75, 2.5, 2.5 }, cost = { 40, 50, 60, 70, 80, 90 }, cast = 0.25, anim = "ryze_spell3", range = 550, speed = 4000,
        vfx = { cast = "Ryze_E_Cas", mis = "Ryze_E_mis", hit = "Ryze_E_tar" },
        dv = { BaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, DebuffDuration = 4, BounceRadius = 350, BounceRadiusLargeUnit = 400, BounceSpeed = 1500 },
        calc = {
            EDamageCalc = function(T, v, c) return v("BaseDamage") + 0.5 * T.ap() + 0.02 * T.bonusMana() end,
        },
        dmg = { calc = "EDamageCalc", type = "magic" },
        snd = { cast = "sfx_Ryze_RyzeE_OnCast", mis = "sfx_Ryze_RyzeE_OnMissileLaunch", hit = "sfx_Ryze_RyzeE_OnHit" },
        vo = "vo_Ryze_RyzeE_cast3D",
        fire = function(T, ctx)
            Rune(T)
            if not T.validTarget(ctx.target) then return end
            ctx.hits = {}
            T.launch(ctx, { target = ctx.target, speed = ctx.sp.speed, onArrive = function(T, c, e) Flux(T, c, e) end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Realm Warp: a portal where he stands and one at a point 1000 to 3000 away (inside the room); 2.1 s later he
    -- goes through if he's still within 365 of the first. The bigger Overload bonus on Flux is in Overload.
    R = {
        name = "Realm Warp", spell = "RyzeR",
        indicatorCenter = function(T, player, aim)   -- the same point as the cast's: 1000 to 3000 away
            local to = T.clamp(player.Position, aim, D.R.range)
            if to:Distance(player.Position) < T.lu(D.R.minRange) then to = player.Position + T.dirTo(player.Position, aim) * T.lu(D.R.minRange) end
            return warpTo(T, player, to)
        end,
        kind = "circle",
        cd = { 180, 180, 160, 140, 140, 140, 140 }, cost = 100, anim = "ryze_spell4", range = 3000, minRange = 1000, radius = 365,
        vfx = { cast = "Ryze_R_cas" },
        dv = { ChargeTime = 2.1, OverloadDamageBonus = { 10, 40, 70, 100, 130, 160, 190 }, MinimumCastRange = 1000, ChargeTimeTooltip = 2 },
        snd = { cast = "sfx_Ryze_RyzeRChannel_buffactivate", mis = false, hit = false },
        vo = "vo_Ryze_RyzeR_cast3D", voChance = 1,
        fire = function(T, ctx)
            local sp, r, p, player = ctx.sp, ctx.rank, T.state().p, ctx.player
            local to = warpTo(T, player, ctx.point)
            local secs = T.calc(sp, "ChargeTime", r)
            if p.warp then T.vfxStop(p.warp.fxA); T.vfxStop(p.warp.fxB) end
            p.warp = { from = player.Position, to = to, left = T.frames(secs),
                fxA = T.vfx("Ryze_R_Start_Ally", { pos = player.Position, track = secs + 0.2 }),
                fxB = T.vfx("Ryze_R_Unit_Destination", { pos = to, track = secs + 0.2 }) }
            T.vfx("Ryze_R_Buf", { model = true, track = secs })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { flux = {}, runes = 0, runeLeft = 0 } end,
        maxMana = function(T, base) return base * (1 + T.calc(D.passive, "PassiveManaCalcTooltip", 1) / 100) end,
        slotText = function(T, key)
            local n = T.state().p.runes or 0
            if key == "Q" and n > 0 then return string.rep("*", n) end
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.runeLeft > 0 then
                p.runeLeft = p.runeLeft - 1
                if p.runeLeft <= 0 then p.runes = 0 end
            end
            for h, f in pairs(p.flux) do
                f.left = f.left - 1
                if f.left <= 0 or not T.validTarget(f.e) then T.vfxStop(f.fx); p.flux[h] = nil end
            end
            local w = p.warp
            if w then
                w.left = w.left - 1
                if w.left <= 0 then
                    T.vfxStop(w.fxA); T.vfxStop(w.fxB)
                    p.warp = nil
                    if player.Position:Distance(w.from) <= T.lu(D.R.radius) + player.Size then
                        T.vfx("Ryze_R_Being_Teleported", { model = true })
                        player.Position = w.to
                        player.Velocity = Vector(0, 0)
                        T.stopMoving()
                        T.vfx("Ryze_R_Portal_Arrival", { pos = w.to })
                        T.vfx("Ryze_R_Portal_Close", { pos = w.from })
                        T.play("sfx_Ryze_RyzeR_teleport", 1)
                    else
                        T.vfx("Ryze_R_Interrupted", { pos = w.from })
                        T.play("sfx_Ryze_RyzeR_interrupted", 0.9)
                    end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.flux, p.warp = {}, nil
        end,
    },
})
D = kit.def
