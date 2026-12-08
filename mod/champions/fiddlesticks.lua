-- Fiddlesticks. Numbers from ../reference/league/fiddlesticks (scripts/champ_info.py fiddlesticks), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

-- Fiddlesticks' shared bits: who he Feared lately (Terrify's cooldown), Silences, the Effigy disguise
local FID = {}
function FID.foes(pos, radius)
    local out = {}
    for _, e in ipairs(T.enemiesNear(pos, T.lu(radius))) do if not e.isGrid then out[#out + 1] = e end end
    return out
end
function FID.recent(e) return T.state().p.feared[GetPtrHash(e)] ~= nil end
function FID.fear(e)
    local r = math.max(1, T.rank("Q"))
    local secs = T.calc(D.Q, "FearDuration", r)
    T.fear(e, secs)
    T.state().p.feared[GetPtrHash(e)] = T.frame() + T.frames(T.val(D.Q.cd, r))
    T.vfx("Fiddlesticks_Terrify_Buff", { follow = e, height = T.midHeight(e) * 2, track = secs })
    T.play("sfx_Fiddlesticks_FiddlesticksQpassiveterrify_OnBuffActivate", 0.7)
end
function FID.silence(e, secs)
    T.state().p.silenced[GetPtrHash(e)] = { e = e, left = T.frames(secs) }
end
function FID.dread()
    local p = T.state().p
    return p.effigy or p.ooc >= T.frames(D.passive.dv.OutOfCombat)
end
function FID.effigy(on)
    local p = T.state().p
    if (p.effigy or false) == on then return end
    p.effigy = on
    T.vfxStop(p.eFx); p.eFx = nil
    if on then
        p.eFx = T.vfx("FiddleSticks_P_Effigy_Eye_Glow", { model = true, track = 9999 })
        T.play("sfx_Fiddlesticks_FiddlesticksScarecrowEffigy_OnHitLocation", 0.8)
    end
end

local kit = T.define("fiddlesticks", {
    base = { hp = 650, hpLvl = 106, regen = 5.5, regenLvl = 0.6, ad = 55, adLvl = 2.65, armor = 34, armorLvl = 4.7, mr = 30, mrLvl = 1.3, ms = 335, range = 480, as = 0.625, asLvl = 0.0211, windupOffset = 0 },
    mana = { 500, 28, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "fiddlesticks_idle1", run = "fiddlesticks_run", death = "fiddlesticks_death_v2", runSpeed = 364.2,   -- the run clip's own speed (feet) x skin scale
        spawn = "fiddlesticks_respawn",   -- played in the recall arrival beam
        len = {
            fiddlesticks_attack1_a = 0.37, fiddlesticks_attack1_b = 2, ["fiddlesticks_attack1_to_run_-90"] = 0.6, fiddlesticks_attack1_to_run_0 = 0.6,
            fiddlesticks_attack1_to_run_90 = 0.6, fiddlesticks_attack1_toidle = 2.8, fiddlesticks_attack2_a = 0.37, fiddlesticks_attack2_b = 2,
            ["fiddlesticks_attack2_to_run_-90"] = 0.6, fiddlesticks_attack2_to_run_0 = 0.6, fiddlesticks_attack2_to_run_90 = 0.6, fiddlesticks_attack2_toidle = 2.87,
            fiddlesticks_attack_melee_1_a = 0.4, fiddlesticks_attack_melee_1_b = 1.3, fiddlesticks_attack_melee_1_to_run = 0.9, fiddlesticks_attack_melee_2_a = 0.43,
            fiddlesticks_attack_melee_2_b = 1.3, fiddlesticks_attack_melee_2_to_run = 0.9, fiddlesticks_channel = 1.37, fiddlesticks_channel_windup = 1.37,
            fiddlesticks_crit = 0.43, fiddlesticks_crit_toidle = 4.7, fiddlesticks_dance_in = 0.4, fiddlesticks_dance_loop = 6.37,
            fiddlesticks_death_effigies = 1.97, fiddlesticks_death_v2 = 4, fiddlesticks_idle1 = 4.03, fiddlesticks_idle2_in = 0.6,
            fiddlesticks_idle2_loop = 3.97, fiddlesticks_idle3_in = 0.7, fiddlesticks_idle3_loop = 4.13, fiddlesticks_idlein1 = 2.73,
            fiddlesticks_joke = 9.6, fiddlesticks_laugh = 8.17, fiddlesticks_recall = 8.83, fiddlesticks_respawn = 4.33,
            fiddlesticks_run = 0.9, fiddlesticks_run_haste = 0.77, fiddlesticks_run_in = 0.8, fiddlesticks_run_variation = 3.8,
            fiddlesticks_spell1 = 0.5, ["fiddlesticks_spell1_to_run_-180"] = 0.57, ["fiddlesticks_spell1_to_run_-90"] = 0.57, fiddlesticks_spell1_to_run_0 = 0.57,
            fiddlesticks_spell1_to_run_180 = 0.57, fiddlesticks_spell1_to_run_90 = 0.57, fiddlesticks_spell1_toidle = 3.77, fiddlesticks_spell2 = 0.3,
            fiddlesticks_spell2_channel = 2.03, fiddlesticks_spell2_channel_toidle = 2.63, fiddlesticks_spell2_hit = 0.27, fiddlesticks_spell2_hit_to_run = 1.67,
            fiddlesticks_spell2_hit_toidle = 3.23, fiddlesticks_spell2_to_run = 1.7, fiddlesticks_spell3 = 0.93, fiddlesticks_spell3_mid = 0.93,
            fiddlesticks_spell3_short = 0.93, fiddlesticks_spell3_to_idle = 2.93, ["fiddlesticks_spell3_to_run_-179"] = 2.03, ["fiddlesticks_spell3_to_run_-90"] = 2.03,
            fiddlesticks_spell3_to_run_0 = 2.03, fiddlesticks_spell3_to_run_179 = 2.03, fiddlesticks_spell3_to_run_90 = 2.03, fiddlesticks_spell4 = 1.57,
            fiddlesticks_spell4_nomove = 0.83, fiddlesticks_spell4_nomove_toidle = 3.13, fiddlesticks_spell4_run = 0.83, fiddlesticks_spell4_torun = 1.23,
            fiddlesticks_taunt = 5.5,
        },
        impact = { fiddlesticks_crit = 11, fiddlesticks_attack1_a = 11, fiddlesticks_attack2_a = 10 },   -- castFrame
    },
    attack = {
        anims = { "fiddlesticks_attack1_a", "fiddlesticks_attack2_a" }, crit = "fiddlesticks_crit",
        snd = { "sfx_Fiddlesticks_FiddlesticksBasicAttack", "sfx_Fiddlesticks_FiddlesticksBasicAttack2" },
        missile = { vfx = "Fiddlesticks_BA_mis", speed = 1750, height = 90 },
        hit = "FiddleSticks_BasicAttack_tar", critHit = "FiddleSticks_BasicAttack_tar",
    },
    greet = "vo_Fiddlesticks_Move2DFirst",
    killVo = "vo_Fiddlesticks_Kill3DGeneral",
    -- A Harmless Scarecrow / Dread: standing still 2 s (no moving, attacking, casting or being hit) he impersonates an
    -- Effigy; while impersonating, or 2.25 s out of combat, his damaging abilities Fear what they hit for Terrify's
    -- FearDuration. A monster he fears can't be feared by him again for Terrify's cooldown. (The placeable Effigy
    -- trinket is vision, which Isaac doesn't have.)
    passive = {
        name = "A Harmless Scarecrow",
        dv = { StillSeconds = 2, OutOfCombat = 2.25 },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Terrify: a crow at an enemy within 575 (0.35 s travel) Fears it at once and deals % current health (a minimum,
    -- 400 at most to monsters); a target he Feared recently isn't Feared again and takes double instead
    Q = {
        name = "Terrify", spell = "FiddleSticksQ",
        kind = "target",
        cd = { 16, 15, 14.5, 14, 13.5, 13, 12.5 }, cost = 65, cast = 0.35, anim = "fiddlesticks_spell1", range = 575,
        vfx = { cast = "FiddleSticks_Q_Cas" },
        dv = { MaxHealthDamage = { 0.035, 0.04, 0.045, 0.05, 0.055, 0.06, 0.065 }, FearDuration = { 1, 1.2, 1.4, 1.6, 1.8, 2, 2.2 }, MinimumDamage = { 20, 40, 60, 80, 100, 120, 140 }, TravelTime = 0.35, MonsterCap = 400 },
        calc = {
            TotalPercentHealthDamage = function(T, v, c) return v("MaxHealthDamage") + 0.0003 * T.ap() end,
            TotalPercentHealthDamageFeared = function(T, v, c) return (c("TotalPercentHealthDamage")) * (2) end,
        },
        pct = { TotalPercentHealthDamage = true, TotalPercentHealthDamageFeared = true },
        snd = { cast = "sfx_Fiddlesticks_FiddlesticksQ_OnCast", mis = "sfx_Fiddlesticks_FiddlesticksQmissilefear_OnMissileLaunch", hit = false },
        fire = function(T, ctx)
            local sp, r, t = ctx.sp, ctx.rank, ctx.target
            if not t or not T.validTarget(t) then return end
            local twice = FID.recent(t)
            if not twice then FID.fear(t) end
            T.vfx("FiddleSticks_Terrify_cas", { model = true })
            local dist = ctx.player.Position:Distance(t.Position) / T.lu(1)
            T.launch(ctx, { target = t, speed = math.max(300, dist / sp.dv.TravelTime), vfx = "{c529563a}", height = 90,
                onArrive = function(T, c, e)
                    if e.isGrid then return end
                    local cur = T.leagueHp(e)
                    local pct = T.calc(sp, twice and "TotalPercentHealthDamageFeared" or "TotalPercentHealthDamage", r)
                    local amt = math.max(T.calc(sp, "MinimumDamage", r) * (twice and 2 or 1), pct * cur)
                    if not T.isChampion(e) then amt = math.min(amt, sp.dv.MonsterCap) end
                    T.damage(c.player, e, amt, "magic")
                    T.vfx(twice and "FiddleSticks_Q_2_Tar" or "FiddleSticks_Q_1_tar", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Fiddlesticks_FiddlesticksQmissilefear_OnHit", 0.9)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bountiful Harvest: tethers every enemy within 650 (broken past 725) and drains them for 2 s, a tick every 0.25 s,
    -- healing VampPercentage (45% from monsters, which also take 135%); moving, attacking or casting ends it early.
    -- Uninterrupted, the last tick adds % missing health (400 at most to monsters) and 60% of the cooldown comes back.
    W = {
        name = "Bountiful Harvest", spell = "FiddleSticksW",
        kind = "self",
        cd = { 10, 10, 9.5, 9, 8.5, 8, 8 }, cost = { 60, 65, 70, 75, 80, 85 }, cast = 0.25, anim = "fiddlesticks_spell2", radius = 650,
        vfx = { cast = "FiddleSticks_W_cas" },
        dv = { DamagePerSecond = { 30, 60, 90, 120, 150, 180, 210 }, TicksPerSecond = 4, VampPercentage = { 17.5, 25, 32.5, 40, 47.5, 55, 62.5 }, DrainDuration = 2, DrainLeashRange = 725, PercentMultiplier = { 0.095, 0.12, 0.145, 0.17, 0.195, 0.22, 0.245 }, PercentForTooltip = { 9.5, 12, 14.5, 17, 19.5, 22, 24.5 }, MonsterDamageMod = 1.35, MonsterHealingMod = 0.45, MinionDamageMod = 0.5, MinionHealingMod = 15, MonsterMaxDamage = 400, CooldownRefund = 0.6 },
        calc = {
            DrainDamageCalc = function(T, v, c) return v("DamagePerSecond") + 0.45 * T.ap() end,
        },
        snd = { cast = "sfx_Fiddlesticks_FiddlesticksW_OnCast", mis = false, hit = false },
        canCast = function(T, ctx) return #FID.foes(ctx.player.Position, 650) > 0 end,
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            local ties = {}
            for _, e in ipairs(FID.foes(player.Position, sp.radius)) do
                ties[#ties + 1] = { e = e, fx = T.vfx("FiddleSticks_W_Tar", { follow = e, height = T.midHeight(e), track = 2.2 }) }
            end
            local body = T.vfx("FiddleSticks_W_Body_Tendrils", { model = true, track = 2.2 })
            T.vfx("FiddleSticks_W_indicator_ring", { model = true, track = 2 })
            T.play("sfx_Fiddlesticks_FiddlesticksWdrain_OnBuffActivate", 0.9)
            local every, start, n = T.frames(1 / sp.dv.TicksPerSecond), player.Position, 0
            local function drain(e, last)
                local per = T.calc(sp, "DrainDamageCalc", r) / sp.dv.TicksPerSecond
                local champ = T.isChampion(e)
                if not champ then per = per * sp.dv.MonsterDamageMod end
                ctx.hits = {}
                local dealt = T.hit(ctx, e, 1, { dmg = function() return per end, dmgType = "magic" })
                if last then
                    dealt = dealt + T.missingHpDamage(player, e, T.calc(sp, "PercentMultiplier", r), "magic", sp.dv.MonsterMaxDamage)
                    T.vfx("FiddleSticks_W_Mis", { pos = e.Position, height = T.midHeight(e) })
                end
                local heal = champ and T.calc(sp, "VampPercentage", r) / 100 or sp.dv.MonsterHealingMod
                T.heal(player, (dealt or 0) * heal)
            end
            local ch
            ch = T.channel({ seconds = sp.dv.DrainDuration, anim = "fiddlesticks_spell2_channel", key = "W",
                onTick = function(T, c)
                    if player.Position:Distance(start) > 6 then T.endChannel("moved"); return end
                    for i = #ties, 1, -1 do
                        local t = ties[i]
                        if not T.validTarget(t.e) or t.e.Position:Distance(player.Position) > T.lu(sp.dv.DrainLeashRange) then
                            T.vfxStop(t.fx); table.remove(ties, i)
                        end
                    end
                    if #ties == 0 then T.endChannel("broken"); return end
                    n = n + 1
                    if n % every == 0 and c.left > 0 then
                        for _, t in ipairs(ties) do drain(t.e, false) end
                        T.vfx("FiddleSticks_W_Healing_Sparks", { model = true })
                    end
                end,
                onEnd = function(T, c, reason)
                    T.vfxStop(body)
                    if not reason then
                        for _, t in ipairs(ties) do if T.validTarget(t.e) then drain(t.e, true) end end
                        T.play("sfx_Fiddlesticks_FiddlesticksW_finaltick", 0.9)
                        local st = T.state().s.W
                        st.cd = math.floor(st.cd * (1 - sp.dv.CooldownRefund))
                    end
                    for _, t in ipairs(ties) do T.vfxStop(t.fx) end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Reap: a scythe sweep at a point within 850: damage and a 1.25 s slow in a 500-wide area (the bin's castRadius);
    -- the centre (100, the wiki gives no size) also Silences, so the monster's shots miss
    E = {
        name = "Reap", spell = "FiddleSticksE",
        kind = "circle",
        cd = { 10, 10, 9, 8, 7, 6, 5 }, cost = { 40, 45, 50, 55, 60, 65 }, cast = 0.4, anim = "fiddlesticks_spell3", range = 850, radius = 250,
        dv = { BaseDamage = { 35, 70, 105, 140, 175, 210, 245 }, SlowAmount = { -0.25, -0.3, -0.35, -0.4, -0.45, -0.5, -0.55 }, EmpoweredSlowAmount = { -0.45, -0.5, -0.55, -0.6, -0.65, -0.7, -0.75 }, CastRange = 850, SilenceDuration = 1.25, CenterRadius = 100 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 0.5 * T.ap() end,
        },
        snd = { cast = "sfx_Fiddlesticks_FiddlesticksE_OnCast", mis = false, hit = false },
        vo = "vo_Fiddlesticks_FiddlesticksE_cast3D",
        fire = function(T, ctx)
            local sp, r, pt = ctx.sp, ctx.rank, ctx.point or ctx.player.Position
            ctx.hits = {}
            T.vfx("FiddleSticks_E_Scythe_Ground_Impact", { pos = pt, dir = ctx.dir })
            T.vfx("FiddleSticks_E_Cut", { pos = pt, dir = ctx.dir })
            local secs, centre, slowed = T.calc(sp, "SilenceDuration", r), T.lu(sp.dv.CenterRadius), false
            for _, e in ipairs(T.enemiesNear(pt, T.lu(sp.radius))) do
                T.hit(ctx, e, 1, { dmg = { calc = "Damage", type = "magic" } })
                if not e.isGrid then
                    T.slow(e, -T.calc(sp, "SlowAmount", r), secs)
                    T.vfx("Fiddlesticks_E_Tar", { follow = e, height = T.midHeight(e) })
                    if e.Position:Distance(pt) <= centre + e.Size then
                        FID.silence(e, secs)
                        T.vfx("FiddleSticks_E_SweetSpot_Tar", { follow = e, height = T.midHeight(e), track = secs })
                        slowed = true
                    end
                end
            end
            T.play(slowed and "sfx_Fiddlesticks_FiddlesticksE_hit_slowed" or "sfx_Fiddlesticks_FiddlesticksE_hit_regular", 0.9)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Crowstorm: channels 1.5 s (no moving, attacking or casting), blinks to the point (800 at most, the wiki's), then
    -- crows around him for 5 s hit everything within 600 every 0.25 s
    R = {
        name = "Crowstorm", spell = "FiddleSticksR",
        kind = "custom",
        cd = { 140, 140, 110, 80, 80, 80, 80 }, cost = { 100, 100, 100, 0, 0, 0 }, anim = "fiddlesticks_spell4", range = 800, radius = 600,
        dv = { DamagePerSecond = { 50, 150, 250, 350, 450, 550, 650 }, APRatio = 0.5, Duration = 5, ChannelTime = 1.5, Effect1Amount = { 125, 125, 225, 325, 0, 0, 0 }, Effect2Amount = 5, Effect3Amount = 1.5, TickSeconds = 0.25 },
        calc = {
            DamageDone = function(T, v, c) return (v("DamagePerSecond") + v("APRatio") * T.ap()) * (0.25) end,
            TotalDamage = function(T, v, c) return (v("DamagePerSecond") + v("APRatio") * T.ap()) * (v("Duration")) end,
            APRatioFullDuration = function(T, v, c) return (v("APRatio") * T.ap()) * (v("Duration")) end,
            APRatioTick = function(T, v, c) return v("APRatio") * T.ap() end,
        },
        snd = { cast = "sfx_Fiddlesticks_FiddlesticksR_OnCast", mis = false, hit = false },
        vo = "vo_Fiddlesticks_FiddlesticksR_cast3D", voChance = 1,
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            local d = ctx.aim - player.Position
            local far = T.lu(sp.range)
            if d:Length() > far then d = d:Resized(far) end
            local to = Game():GetRoom():FindFreeTilePosition(player.Position + d, 0)
            local secs = T.calc(sp, "ChannelTime", r)
            local fx = { T.vfx("Fiddlesticks_R_Channel_Chest", { model = true, track = secs }),
                         T.vfx("Fiddlesticks_R_Channel_Hands", { model = true, track = secs }),
                         T.vfx("FiddleSticks_R_Channel_Ground_Glow", { model = true, track = secs }),
                         T.vfx("FiddleSticks_R_Terrify_Indicator", { pos = to, track = secs }) }
            T.play("sfx_Fiddlesticks_FiddlesticksR_cast_self", 0.9)
            T.channel({ seconds = secs, lock = true, anim = "fiddlesticks_spell4_nomove", key = "R",
                onEnd = function(T, c, reason)
                    for _, f in ipairs(fx) do T.vfxStop(f) end
                    if reason then return end
                    player.Position = to
                    T.state().p.storm = T.frames(sp.dv.Duration)
                    T.play("sfx_Fiddlesticks_FiddlesticksR_OnBuffActivate", 1)
                    T.vfx("FiddleSticks_R_Ult_Crow_Child", { model = true, track = sp.dv.Duration })
                    T.zone(ctx, player.Position, { radius = sp.radius, seconds = sp.dv.Duration, every = sp.dv.TickSeconds,
                        follow = player, vfx = "Fiddlesticks_R_AOE",
                        spec = { dmg = { calc = "DamageDone", type = "magic" }, vfx = { hit = "FiddleSticks_R_Tar" } } })
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { feared = {}, silenced = {}, still = 0, ooc = 0, last = nil } end,
        onCast = function(T, ctx)
            local p = T.state().p
            ctx.dread = FID.dread() and T.rank("Q") > 0
            p.still, p.ooc = 0, 0
            FID.effigy(false)
            -- any other cast ends the drain
            local ch = T.state().channel
            if ch and ch.key == "W" and ctx.key ~= "W" then T.endChannel("cast") end
        end,
        onSpellHit = function(T, ctx, e, dealt)
            if ctx.dread and ctx.key ~= "Q" and not e.isGrid and (dealt or 0) > 0 and not FID.recent(e) then FID.fear(e) end
        end,
        dealing = function(T, e, dmg) T.state().p.ooc = 0; return dmg end,
        onDamage = function(T) local p = T.state().p; p.ooc, p.still = 0, 0; FID.effigy(false) end,
        noAttack = function(T)
            local ch = T.state().channel
            return ch ~= nil and ch.key == "W"
        end,
        -- a Silenced monster's shots miss
        ignoreHit = function(T, player, amount, flags, source)
            local src = source and source.Entity
            local sp = src and src.SpawnerEntity
            return sp ~= nil and T.state().p.silenced[GetPtrHash(sp)] ~= nil
        end,
        pose = function(T)
            if T.state().p.effigy then return "fiddlesticks_idle1", 0 end   -- the Effigy stands frozen
        end,
        locomotion = function(T, moving)
            if (T.state().p.storm or 0) > 0 and moving then return "fiddlesticks_spell4_run", 335 end
        end,
        tick = function(T, player)
            local p, S = T.state().p, T.S
            p.ooc = p.ooc + 1
            local idle = player.Velocity:Length() < 0.3 and not S.swing and not T.locked() and not T.state().channel
            p.still = idle and p.still + 1 or 0
            if p.still >= T.frames(D.passive.dv.StillSeconds) and not p.effigy then FID.effigy(true) end
            if not idle and p.effigy then FID.effigy(false) end
            for h, t in pairs(p.feared) do if T.frame() >= t then p.feared[h] = nil end end
            for h, s in pairs(p.silenced) do
                s.left = s.left - 1
                if s.left <= 0 or not T.validTarget(s.e) then p.silenced[h] = nil end
            end
            if (p.storm or 0) > 0 then p.storm = p.storm - 1 end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.silenced, p.storm, p.eFx = {}, 0, nil
            p.effigy = false
        end,
    },
})
D = kit.def
