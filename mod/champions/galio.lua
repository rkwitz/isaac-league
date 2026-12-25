-- Galio. Numbers from ../reference/league/galio (scripts/champ_info.py galio), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local GA = {}
GA.P_RADIUS, GA.P_AS = 250, 0.4                    -- wiki: 250 around the target; +40% attack speed while it's up
GA.Q_RANGE, GA.Q_SIDE, GA.Q_WIDTH, GA.Q_SPEED = 825, 250, 60, 1400   -- wiki: blasts start 250 to either side; width centre to edge (bin 60)
GA.Q_BACK, GA.Q_M0, GA.Q_M1 = -100, { 0.27, 1.0747 }, { -0.8415, 0.1434 }   -- GalioQMissile / R's HermiteSplineInfo { right, forward }
GA.Q_TORNADO, GA.Q_TICK = 150, 0.5                 -- wiki: tornado radius 150, a tick every 0.5 s
GA.W_RMIN, GA.W_RMAX, GA.W_FULL = 175, 350, 1.25   -- wiki: radius grows 175-350 over the first 1.25 s
GA.E_RANGE, GA.E_SPEED = 650, 2300                 -- wiki: 250-650, 2300
GA.R_HOVER, GA.R_FLIGHT, GA.R_RADIUS = 1.75, 1, 650   -- wiki: a 2.75 s channel ending in a 0.8 s leap and 0.2 s dash; 650
GA.MAGIC = (DamageFlag.DAMAGE_LASER or 0) | (DamageFlag.DAMAGE_EXPLOSION or 0) | (DamageFlag.DAMAGE_FIRE or 0)

-- an ability hit a champion: Colossal Smash comes back 3 s sooner (once a cast)
function GA.smashCdr(T, ctx, e)
    if ctx.smashCdr or not T.isChampion(e) then return end
    ctx.smashCdr = true
    local p = T.state().p
    p.pCd = math.max(0, (p.pCd or 0) - T.frames(D.passive.dv.ChargeRatePerHit))
end

-- Shield of Durand's passive: a magic-damage shield, back after a while without being hurt
function GA.fillShield(T, amount)
    local p = T.state().p
    if p.mshield <= 0 then
        T.vfxStop(p.mshieldFx)
        p.mshieldFx = T.vfx("Galio_W_SelfShield", { model = true, track = 1e6 })
    end
    p.mshield = math.max(p.mshield, amount)
end

function GA.dropShield(T)
    local p = T.state().p
    p.mshield = 0
    T.vfxStop(p.mshieldFx); p.mshieldFx = nil
end

-- Shield of Durand's release: bigger, harder and longer the longer he held it
function GA.release(T)
    local p = T.state().p
    local w = p.w
    if not w then return end
    p.w = nil
    T.state().s.W.recast = nil
    T.vfxStop(w.fx)
    T.recache()
    local sp, r, player = D.W, w.rank, Isaac.GetPlayer(0)
    local f = math.min(1, (T.frame() - w.at) / T.frames(GA.W_FULL))
    local radius = GA.W_RMIN + (GA.W_RMAX - GA.W_RMIN) * f
    local dmg = T.calc(sp, "MinTotalDamage", r) * (1 + 2 * f)
    local taunt = sp.dv.CCDurationMin + (sp.dv.CCDurationMax - sp.dv.CCDurationMin) * f
    T.vfx("Galio_W_Cas_AOE_Return", { pos = player.Position })
    T.play("sfx_Galio_GalioW_OnCast", 0.9)
    T.play("sfx_Galio_GalioW_OnBuffDeactivate", 0.6)
    local ctx = { key = "W", sp = sp, rank = r, player = player, dir = Vector(1, 0), hits = {} }
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(radius))) do
        if not e.isGrid then
            T.hit(ctx, e, 1, { dmg = function() return dmg end, dmgType = "magic", vfx = sp.vfx, snd = { hit = "sfx_Galio_GalioW_hit" } })
            if T.validTarget(e) then p.taunt[GetPtrHash(e)] = { e = e, left = T.frames(taunt) } end
        end
    end
    p.wLinger = T.frames(sp.dv.DRLingerDuration)
    p.wRank = r
end

-- Winds of War's two blasts met: a tornado for 2 s, % max health every 0.5 s
function GA.tornado(T, ctx, pos)
    local sp = ctx.sp
    T.vfx("Galio_Q_Mis_Super", { pos = pos, track = sp.dv.SuperQDuration })
    T.play("sfx_Galio_GalioQMissile_buffactivate", 0.8)
    table.insert(T.state().p.tornados, { ctx = ctx, pos = pos, left = T.frames(sp.dv.SuperQDuration), tick = 0 })
end

local kit = T.define("galio", {
    base = { hp = 600, hpLvl = 126, regen = 8, regenLvl = 0.8, ad = 59, adLvl = 3.5, armor = 24, armorLvl = 4.7, mr = 32, mrLvl = 2.05, ms = 340, range = 150, as = 0.625, asLvl = 0.015, windupOffset = 0 },
    mana = { 410, 40, 1.9, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "galio_idle01", run = "galio_run", death = "galio_death", runSpeed = 297.9,   -- the run clip's own speed (feet) x skin scale
        spawn = "galio_recall_winddown",   -- played in the recall arrival beam
        len = {
            galio_attack01 = 2.03, galio_attack02 = 2.03, galio_attack03 = 2.03, galio_attack04 = 2.03,
            galio_channel = 1.03, galio_channel_wndup = 1.37, galio_crit = 2.03, galio_dance_in = 4.9,
            galio_dance_loop = 2.67, galio_death = 5.03, galio_idle01 = 3.03, galio_idle02 = 10.7,
            galio_idlein = 3.7, galio_joke = 7.1, galio_laugh = 3.57, galio_passive_attack = 2.03,
            galio_recall = 8.7, galio_recall_winddown = 2.2, galio_run = 1, galio_run_hguard = 2.03,
            galio_spell1 = 1.03, galio_spell1_to_run = 0.53, galio_spell2_idle = 2.03, galio_spell2_idle_cast = 0.8,
            galio_spell2_run = 1.37, galio_spell2_run_cast = 0.8, galio_spell2_tra = 0.53, galio_spell3 = 0.67,
            galio_spell3_hit = 0.5, galio_spell3_windup = 0.53, galio_spell4 = 0.27, galio_spell4_channel = 1.03,
            galio_spell4_in = 1.03, galio_spell4_out = 1.03, galio_spell4_short = 0.3, galio_spell4_short_in = 1.07,
            galio_spell4_short_out = 1, galio_taunt = 7.53,
        },
        impact = { galio_attack01 = 10, galio_crit = 10 },   -- castFrame
    },
    attack = {
        anims = { "galio_attack01" }, crit = "galio_crit",
        snd = { "sfx_Galio_GalioBasicAttack" },
    },
    greet = "vo_Galio_Move2DFirst",
    killVo = "vo_Galio_Kill3DGeneral",
    -- Colossal Smash: every 5 s his next attack (40% faster) deals TotalDamage magic to everything within 250 of the
    -- target (the target's share is on top of the attack's own AD); ability hits on champions take 3 s off, once a cast
    passive = {
        name = "Colossal Smash",
        dv = { ChargeRatePerHit = 3, PassiveCooldown = 5 },
        calc = {
            TotalDamage = function(T, v, c) return T.byLevel(15, 115) + 1 * T.totalAd() + 0.4 * T.ap() + 0.6 * T.bonusMr() end,
            PassiveCooldownModified = function(T, v, c) return (1) * (v("PassiveCooldown")) end,
        },
        cd = function(T) return T.state().p.pCd or 0 end,
        cdTotal = function(T) return T.frames(D.passive.dv.PassiveCooldown) end,
        ready = function(T) return (T.state().p.pCd or 0) <= 0 end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Winds of War: two blasts from 250 to either side of him (1400, 120 wide) converge on a point within 825, each
    -- dealing QMissileDamage to what it passes; if both arrive, a tornado (150) deals SuperQPercent% max health every
    -- 0.5 s for 2 s (at most 50 a tick to non-champions)
    Q = {
        name = "Winds of War", spell = "GalioQ",
        kind = "circle",
        cd = { 11, 11, 10, 9, 8, 7, 7 }, cost = { 60, 65, 70, 75, 80, 80 }, cast = 0.25, anim = "galio_spell1", range = GA.Q_RANGE, radius = GA.Q_TORNADO, width = GA.Q_WIDTH, speed = GA.Q_SPEED,
        vfx = { cast = "Galio_Q_Cas", mis = "Galio_Q_mis", hit = "Galio_Q_hit_tar" },
        dv = { BaseDamage = { 35, 70, 105, 140, 175, 210, 245 }, SuperQDuration = 2, SuperQMonsterMaxDamage = 50, SuperQBasePercentage = 2, TornadoTicks = 4 },
        calc = {
            QMissileDamage = function(T, v, c) return v("BaseDamage") + 0.7 * T.ap() end,
            SuperQPercent = function(T, v, c) return v("SuperQBasePercentage") + 0.01 * T.ap() end,
            PercentSuperQDamageTT = function(T, v, c) return (c("SuperQPercent")) * (v("TornadoTicks")) end,
            SuperQMonsterMaxDamageTotal = function(T, v, c) return (v("SuperQMonsterMaxDamage")) * (v("TornadoTicks")) end,
        },
        dmg = { calc = "QMissileDamage", type = "magic" },
        snd = { cast = "sfx_Galio_GalioQ_OnCast", mis = "sfx_Galio_GalioQMissile_OnMissileLaunch", hit = "sfx_Galio_GalioQMissile_hit" },
        vo = "vo_Galio_GalioQ_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local to = ctx.point
            local gusts = T.state().p.gusts
            local step = T.perFrame(sp.speed) * (T.S.II and T.S.II.shotSpeed(player) or 1)   -- Isaac's Shot Speed stat, as T.launch
            for i, s in ipairs({ -1, 1 }) do   -- from his left, from his right
                local c = { key = "Q", sp = sp, rank = ctx.rank, player = player, aim = ctx.aim, dir = ctx.dir, point = to, hits = {} }
                local ends = { s * GA.Q_SIDE, GA.Q_BACK }
                local m0, m1 = { s * GA.Q_M0[1], GA.Q_M0[2] }, { s * GA.Q_M1[1], GA.Q_M1[2] }
                local _, len = T.spline(player.Position, to, ends, m0, m1, 1)
                local path = T.spline(player.Position, to, ends, m0, m1, math.max(1, math.ceil(len / step)))
                gusts[#gusts + 1] = { ctx = c, path = path, i = 1, last = i == 2 and ctx or nil,   -- the tornado: once, when both are in
                    fx = T.vfx(i == 1 and "Galio_Q_mis" or "Galio_Q_mis_R", { pos = path[1], dir = ctx.dir, height = 60, track = 1 }) }
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Shield of Durand: passive, a TotalPassiveShield magic shield back after PassiveShieldOOCTimer s unhurt. Active:
    -- charges up to 2 s, 15% slower, taking MagicDamageReduction less magic and PhysicalDamageReduction less physical;
    -- release (recast, or at 2 s): MinTotalDamage up to 3x and a 0.5-1.5 s taunt within 175-350, by charge (full at
    -- 1.25 s); the reduction lingers 2 s. League taunts champions only; here every enemy.
    W = {
        name = "Shield of Durand", spell = "GalioW",
        kind = "self",
        cd = { 18, 18, 17, 16, 15, 14, 14 }, cost = 50, radius = GA.W_RMAX,
        vfx = { hit = "Galio_W_tar" },
        dv = { MinimumWBaseDamage = { 10, 20, 30, 40, 50, 60, 70 }, MaximumWBaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, PassiveShieldHealthRatio = { 0.05, 0.08, 0.11, 0.14, 0.17, 0.2, 0.23 }, MRRatio = 0.0008, PhysicalDRPercent = 0.5, DamageReductionBase = { 0.2, 0.25, 0.3, 0.35, 0.4, 0.45, 0.5 }, MaxChargeDuration = 2, SelfSlowPercent = 15, CCDurationMin = 0.5, HpRatio = 0.0001, CCDurationMax = 1.5, DRLingerDuration = 2, ApRatio = 0.0004 },
        calc = {
            TotalPassiveShield = function(T, v, c) return v("PassiveShieldHealthRatio") * T.maxHp() end,
            MagicDamageReduction = function(T, v, c) return (v("DamageReductionBase") + v("ApRatio") * T.ap() + v("MRRatio") * T.bonusMr() + v("HpRatio") * T.bonusHp()) * (1) end,
            PhysicalDamageReduction = function(T, v, c) return (c("MagicDamageReduction")) * (v("PhysicalDRPercent")) end,
            MinTotalDamage = function(T, v, c) return v("MinimumWBaseDamage") + 0.3 * T.ap() end,
            MaxTotalDamage = function(T, v, c) return (c("MinTotalDamage")) * (3) end,
            PassiveShieldOOCTimer = function(T, v, c) return T.breakpoints(12, 0, { { 6, 0, -1 }, { 11, 0, -3 } }) end,
        },
        pct = { MagicDamageReduction = true },
        snd = { cast = "sfx_Galio_GalioW_OnBuffActivate", mis = false, hit = false },
        vo = "vo_Galio_GalioW_cast3D",
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            local secs = sp.dv.MaxChargeDuration
            local w = { rank = ctx.rank, at = T.frame(), fx = T.vfx("Galio_W_DR", { model = true, track = secs }) }
            T.vfx("Galio_W_Cas_AOE", { model = true })
            T.vfx("Galio_W_Flares", { model = true, track = secs })
            w.ch = T.channel({ seconds = secs, anim = "galio_spell2_idle", onEnd = function(T, ch, reason)
                if reason == nil then GA.release(T) end
            end })
            p.w = w
            T.state().s.W.recast = { left = T.frames(secs) + 2, text = "W" }
            T.recache()
        end,
        recast = function(T, rc, player, aim)
            if T.frame() - (T.state().p.w and T.state().p.w.at or 0) < 2 then return false end
            T.endChannel("release")
            GA.release(T)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Justice Punch: after a 0.4 s step back he dashes 250-650 (2300): TotalDamage (80% to non-champions) and a
    -- 0.75 s knockup to everything in the way; the first champion hit, or terrain, stops him
    E = {
        name = "Justice Punch", spell = "GalioE",
        kind = "circle",
        cd = { 11, 11, 10, 9, 8, 7, 7 }, cost = 50, cast = 0.4, anim = "galio_spell3_windup", range = GA.E_RANGE, minRange = 250, radius = 200, width = 160,
        vfx = { hit = "Galio_E_tar" },
        dv = { BaseDamage = { 65, 100, 135, 170, 205, 240, 275 }, KnockupDuration = 0.75, MinRange = 250 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 1 * T.ap() end,
            PVEDamage = function(T, v, c) return (c("TotalDamage")) * (0.8) end,
        },
        dmgType = "magic",
        dmg = function(T, rank, ctx, e) return T.calc(D.E, T.isChampion(e) and "TotalDamage" or "PVEDamage", rank) end,
        cc = { knockup = 0.75 },
        snd = { cast = "sfx_Galio_GalioE_OnCast", mis = false, hit = "sfx_Galio_GalioE_hit" },
        vo = "vo_Galio_GalioE_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local len = ctx.point:Distance(player.Position)
            local room = Game():GetRoom()
            for d = 10, len, 10 do   -- terrain stops the punch
                local pos = player.Position + ctx.dir * d
                local coll = room:GetGridCollisionAtPos(pos)
                if not room:IsPositionInRoom(pos, 0) or (coll ~= GridCollisionClass.COLLISION_NONE and coll ~= GridCollisionClass.COLLISION_PIT) then
                    len = math.max(0, d - player.Size - 5)
                    ctx.wall = true
                    break
                end
            end
            for _, e in ipairs(T.inLine(player.Position, ctx.dir, len + T.lu(sp.width), T.lu(sp.width))) do   -- or a champion
                if not e.isGrid and T.isChampion(e) then
                    local along = (e.Position - player.Position):Dot(ctx.dir)
                    if along < len then len = math.max(0, along - e.Size - player.Size); ctx.wall = false end
                end
            end
            T.playAction("galio_spell3", 1, ctx.dir, false)
            T.play("sfx_Galio_GalioEMove_buffactivate", 0.7)
            T.vfx("Galio_E_Cas_Dust", { pos = player.Position })
            local fx = { T.vfx("Galio_E_Wings", { model = true, track = 1 }), T.vfx("Galio_E_Swipes", { model = true, track = 1 }) }
            T.dash(ctx, player.Position + ctx.dir * len, GA.E_SPEED, { hitPath = true, width = sp.width, onEnd = function(T, c, pos)
                for _, f in ipairs(fx) do T.vfxStop(f) end
                T.playAction("galio_spell3_hit", 1, c.dir, true)
                for _, e in ipairs(T.enemiesNear(pos + c.dir * (player.Size + 20), T.lu(sp.width) / 2 + 20)) do
                    if not e.isGrid then T.hit(c, e) end
                end
                if c.wall then T.vfx("Galio_E_Wall_Hit", { pos = pos + c.dir * player.Size }) end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hero's Entrance: League lands on an ally; here on any point in the room. He takes Shield of Durand's passive
    -- shield (5 s), hovers 1.75 s, then flies 1 s untouchable and lands: TotalDamage magic within 650, knocked up 0.75 s.
    R = {
        name = "Hero's Entrance", spell = "GalioR",
        kind = "circle",
        cd = { 180, 180, 160, 140, 140, 140, 140 }, cost = 100, anim = "galio_spell4_in", range = 4000, radius = GA.R_RADIUS,
        dv = { BaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, StunDurationOuter = 0.75, TemporaryWShieldDuration = 5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.7 * T.ap() + 1 * T.bonusMr() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        cc = { knockup = 0.75 },
        vfx = { cast = "Galio_R_Cas_ChargeUp", hit = "Galio_R_Tar" },
        snd = { cast = "sfx_Galio_GalioR_OnCast", mis = false, hit = false },
        vo = "vo_Galio_GalioR_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local to = ctx.point
            local p = T.state().p
            T.play("sfx_Galio_GalioRShield_OnBuffCast", 0.7)
            GA.fillShield(T, T.rank("W") > 0 and T.calc(D.W, "TotalPassiveShield", T.rank("W")) or 0)
            p.rShieldLeft = T.frames(sp.dv.TemporaryWShieldDuration)
            local mark = T.vfx("Galio_R_Tar_Ground_Enemy", { pos = to, track = GA.R_HOVER + GA.R_FLIGHT })
            T.vfx("Galio_R_Cas_Hover", { model = true, track = GA.R_HOVER })
            T.play("sfx_Galio_GalioRHover_buffactivate", 0.7)
            T.channel({ seconds = GA.R_HOVER, anim = "galio_spell4_channel", lock = true, onEnd = function(T, ch, reason)
                if reason ~= nil then T.vfxStop(mark); return end
                T.vfx("Galio_R_Cas_Takeoff", { model = true })
                T.play("sfx_Galio_GalioRDescent_buffactivate", 0.8)
                p.flying = true
                T.playAction("galio_spell4_out", 1, ctx.dir, false)
                local fly = T.vfx("Galio_R_Cas_Fly", { model = true, track = GA.R_FLIGHT + 0.5 })
                local d = to:Distance(player.Position) / T.lu(1)
                T.dash(ctx, to, math.max(300, d / GA.R_FLIGHT), { onEnd = function(T, c, pos)
                    p.flying = false
                    T.vfxStop(fly); T.vfxStop(mark)
                    T.vfx("Galio_R_Tar_Impact", { pos = pos })
                    T.vfx("Galio_R_Cas_Hover_Shockwave", { pos = pos })
                    T.play("sfx_Galio_GalioR_land", 1)
                    T.play("sfx_Galio_GalioR_aoe", 0.8)
                    c.hits = {}
                    for _, e in ipairs(T.enemiesNear(pos, T.lu(GA.R_RADIUS))) do
                        if not e.isGrid then T.hit(c, e) end
                    end
                end })
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { pCd = 0, mshield = 0, ooc = 0, taunt = {}, tornados = {}, gusts = {}, wLinger = 0, rShieldLeft = 0 } end,
        asBonus = function(T) return (T.state().p.pCd or 0) <= 0 and GA.P_AS or 0 end,
        noCast = function(T, key) return T.state().p.w ~= nil and key ~= "W" end,
        speedMult = function(T) return T.state().p.w and (1 - D.W.dv.SelfSlowPercent / 100) or 1 end,
        attackAnim = function(T, n, player, t)
            if (T.state().p.pCd or 0) <= 0 and not t.isGrid then return "galio_passive_attack", "sfx_Galio_GalioPassiveAttack" end
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            if p.pCd > 0 or t.isGrid then return end
            p.pCd = T.frames(D.passive.dv.PassiveCooldown)
            T.recache()
            local dmg = T.calc(D.passive, "TotalDamage", 1)
            T.vfx("Galio_P_tar_Ground", { pos = t.Position })
            for _, e in ipairs(T.enemiesNear(t.Position, T.lu(GA.P_RADIUS))) do
                if not e.isGrid then
                    T.damage(player, e, e.Index == t.Index and math.max(0, dmg - T.totalAd()) or dmg, "magic")
                end
            end
        end,
        onSpellHit = function(T, ctx, e) GA.smashCdr(T, ctx, e) end,
        ignoreHit = function(T, player, amount, flags, source)
            local p = T.state().p
            if p.flying then return true end
            local src = source and source.Entity
            local sp = src and src.SpawnerEntity
            return sp ~= nil and p.taunt[GetPtrHash(sp)] ~= nil
        end,
        mitigate = function(T, player, dmg, flags)
            local p = T.state().p
            local magic = (flags or 0) & GA.MAGIC ~= 0
            p.ooc = 0
            local r = p.w and p.w.rank or (p.wLinger > 0 and p.wRank)
            if r then
                local red = T.calc(D.W, "MagicDamageReduction", r)
                dmg = dmg * (1 - math.min(0.9, magic and red or red * D.W.dv.PhysicalDRPercent))
            end
            if magic and p.mshield > 0 then
                local soak = math.min(p.mshield, dmg)
                p.mshield = p.mshield - soak
                dmg = dmg - soak
                if p.mshield <= 0 then GA.dropShield(T) end
            end
            return dmg
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.pCd > 0 then
                p.pCd = p.pCd - 1
                if p.pCd <= 0 then
                    T.recache()
                    T.play("sfx_Galio_GalioPassiveBuff_OnBuffActivate", 0.5)
                end
            end
            local ready = p.pCd <= 0
            if ready and not p.pFx then
                p.pFx = { T.vfx("Galio_P_buf_Hand_Left", { model = true, track = 1e6 }), T.vfx("Galio_P_buf_Hand_Right", { model = true, track = 1e6 }) }
            elseif not ready and p.pFx then
                for _, f in ipairs(p.pFx) do T.vfxStop(f) end
                p.pFx = nil
            end
            if p.wLinger > 0 then p.wLinger = p.wLinger - 1 end
            if p.rShieldLeft > 0 then
                p.rShieldLeft = p.rShieldLeft - 1
                if p.rShieldLeft <= 0 and T.rank("W") == 0 and p.mshield > 0 then GA.dropShield(T) end
            end
            local wr = T.rank("W")
            if wr > 0 then
                p.ooc = p.ooc + 1
                if p.mshield <= 0 and p.ooc >= T.frames(T.calc(D.W, "PassiveShieldOOCTimer", wr)) then
                    GA.fillShield(T, T.calc(D.W, "TotalPassiveShield", wr))
                end
            end
            for i = #p.gusts, 1, -1 do   -- a stretch of the curve a frame
                local g = p.gusts[i]
                local a, b = g.path[g.i], g.path[g.i + 1]
                local d = b - a
                if d:Length() > 0.01 then
                    local dir = d:Normalized()
                    for _, e in ipairs(T.inLine(a, dir, d:Length(), T.lu(g.ctx.sp.width))) do
                        if not e.isGrid then T.hit(g.ctx, e) end
                    end
                    T.moveVfx(g.fx, b, dir)
                end
                g.i = g.i + 1
                if g.i >= #g.path then
                    T.vfxStop(g.fx)
                    table.remove(p.gusts, i)
                    if g.last then GA.tornado(T, g.last, b) end
                end
            end
            for i = #p.tornados, 1, -1 do
                local tn = p.tornados[i]
                tn.left = tn.left - 1
                tn.tick = tn.tick + 1
                if tn.tick >= T.frames(GA.Q_TICK) then
                    tn.tick = 0
                    local frac = T.calc(D.Q, "SuperQPercent", tn.ctx.rank) / 100
                    for _, e in ipairs(T.enemiesNear(tn.pos, T.lu(GA.Q_TORNADO))) do
                        if not e.isGrid then
                            T.maxHpDamage(player, e, frac, "magic", D.Q.dv.SuperQMonsterMaxDamage)
                            T.vfx("Galio_Q_hit_minion_tar", { follow = e, height = T.midHeight(e) })
                        end
                    end
                end
                if tn.left <= 0 then table.remove(p.tornados, i) end
            end
            for h, tt in pairs(p.taunt) do
                tt.left = tt.left - 1
                if tt.left <= 0 or not T.validTarget(tt.e) then p.taunt[h] = nil
                elseif not tt.e:IsBoss() then
                    local d = player.Position - tt.e.Position
                    if d:Length() > 1 then tt.e.Velocity = d:Resized(math.max(2, tt.e.Velocity:Length())) end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.taunt, p.tornados, p.flying = {}, {}, false
            for _, g in ipairs(p.gusts) do T.vfxStop(g.fx) end
            p.gusts = {}
            if p.w then T.vfxStop(p.w.fx); p.w = nil; T.state().s.W.recast = nil; T.recache() end
        end,
    },
}) D = kit.def
