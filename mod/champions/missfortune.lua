-- Miss Fortune. Numbers from ../reference/league/missfortune (scripts/champ_info.py missfortune), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local MF = {}
-- Love Tap: AD x 50%, +10% at levels 4, 7, 9, 11 and 13 (the bin's ByCharLevelBreakpoints)
function MF.tapRatio()
    local r, lv = 0.5, T.level()
    for _, b in ipairs({ 4, 7, 9, 11, 13 }) do if lv >= b then r = r + 0.1 end end
    return r
end
-- A hit on anyone but the marked enemy: bonus physical damage, 2 s off Strut, and the mark moves to them
function MF.tap(player, e)
    if e.isGrid then return end
    local p = T.state().p
    local h = GetPtrHash(e)
    if p.markH == h then return end
    T.damage(player, e, T.totalAd() * MF.tapRatio(), "physical")
    T.vfx("MissFortune_P_Tar", { follow = e, height = T.midHeight(e) })
    local st = T.state().s.W
    if T.rank("W") > 0 and st.cd > 0 then st.cd = math.max(0, st.cd - T.frames(T.calc(D.W, "LoveTapRefund", T.rank("W")))) end
    p.markH, p.markE = h, e
    T.vfxStop(p.markFx)
    p.markFx = T.vfx("MissFortune_P_Mark", { follow = e, height = T.midHeight(e), track = 9999 })
end
function MF.isNew(t) return t ~= nil and not t.isGrid and GetPtrHash(t) ~= T.state().p.markH end
-- Strut's passive tier: 0, 1 after 4 s without taking damage, 2 after another 3 s
function MF.tier()
    local p = T.state().p
    if T.rank("W") <= 0 then return 0 end
    local w = D.W.dv
    if p.calm >= T.frames(w.PassiveBaseMSOOC + w.PassiveMaxMSExtraOOC) then return 2 end
    if p.calm >= T.frames(w.PassiveBaseMSOOC) then return 1 end
    return 0
end
function MF.setTier(n)
    local p = T.state().p
    if p.tier == n then return end
    local was = p.tier
    p.tier = n
    T.vfxStop(p.wFx); p.wFx = nil
    -- tier 1 shows nothing: MissFortune_W_Buf is empty in League's data, and its stand-ins are the cast's gun glows
    if n == 2 then
        if was ~= 2 then T.vfx("MissFortune_W_MaxStart", { model = true }); T.play("sfx_MissFortune_MissFortuneStrutStacks_OnBuffCast", 0.7) end
        p.wFx = T.vfx("MissFortune_W_Max", { model = true, track = 9999 })
    end
    T.recache()
end
-- Double Up's bounce: the nearest enemy within 500 behind the first target, searched in widening cones
-- (20, 40, 110 degrees), then anything within 150 in a 160 degree cone
MF.BOUNCE = { { 500, 20 }, { 500, 40 }, { 500, 110 }, { 150, 160 } }
function MF.bounceTarget(from, t, dir)
    for _, tier in ipairs(MF.BOUNCE) do
        local best, bd = nil, math.huge
        for _, e in ipairs(T.enemiesNear(t.Position, T.lu(tier[1]))) do
            if not e.isGrid and e ~= t and GetPtrHash(e) ~= GetPtrHash(t) then
                local d = e.Position - t.Position
                local len = d:Length()
                if len > 0.01 then
                    local ang = math.deg(math.acos(math.max(-1, math.min(1, d:Dot(dir) / len))))
                    if ang <= tier[2] / 2 and len < bd then best, bd = e, len end
                end
            end
        end
        if best then return best end
    end
end

local kit = T.define("missfortune", {
    name = "MissFortune", event = "MissFortune",
    base = { hp = 625, hpLvl = 100, regen = 3.75, regenLvl = 0.65, ad = 55, adLvl = 2.4, armor = 25, armorLvl = 4, mr = 33, mrLvl = 1.1, ms = 325, range = 550, as = 0.656, asLvl = 0.03, windupOffset = -0.152 },
    mana = { 300, 40, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "missfortune_idle1", run = "missfortune_run", death = "missfortune_death", runSpeed = 338.2,   -- the run clip's own speed (feet) x skin scale
        spawn = "missfortune_npe_spawn",   -- played in the recall arrival beam
        len = {
            missfortune_attack1 = 2.7, missfortune_attack2 = 2.7, missfortune_channel = 1.03, missfortune_channel_windup = 1.03,
            missfortune_crit = 2.37, missfortune_dance = 11.73, missfortune_death = 4.07, missfortune_idle1 = 1.37,
            missfortune_idle2 = 6.03, missfortune_idle3 = 4.03, missfortune_idle_in = 0.77, missfortune_joke = 6.17,
            missfortune_laugh = 4.13, missfortune_npe_spawn = 2.7, missfortune_run = 0.83, missfortune_run_passive = 0.83,
            missfortune_spell1 = 1.37, missfortune_spell3 = 1.37, missfortune_spell4_loop = 1.1, missfortune_spell4_to_idle = 0.57,
            missfortune_spell4_windup = 0.23, missfortune_taunt = 4.03,
        },
        impact = { missfortune_attack1 = 9, missfortune_attack2 = 9, missfortune_crit = 9 },   -- castFrame
    },
    attack = {
        anims = { "missfortune_attack1", "missfortune_attack2" }, crit = "missfortune_crit",
        snd = { "sfx_MissFortune_MissFortuneBasicAttack", "sfx_MissFortune_MissFortuneBasicAttack2" },
        missile = { vfx = "MissFortune_BA_mis", speed = 2000 },
        hit = "MissFortune_BA_Tar", critHit = "MissFortune_BA_Crit_Tar",
    },
    greet = "vo_MissFortune_Move2DStandard",
    killVo = "vo_MissFortune_Laugh3DGeneral",
    passive = {
        name = "Love Tap",
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Double Up: a shot at an enemy within 550 (1400 speed); it bounces to the nearest enemy behind them (see
    -- MF.bounceTarget), which can crit for TotalDamageCrit and always does if the first shot killed. No one behind:
    -- a dud flies 176 on (400 speed) and hits the first enemy it meets. The first hit counts as a Love Tap.
    Q = {
        name = "Double Up", spell = "MissFortuneRicochetShot",
        kind = "target",
        cd = { 8, 7, 6, 5, 4, 3, 3 }, cost = 40, cast = 0.25, anim = "missfortune_spell1", range = 550, radius = 710, angle = 60, speed = 1400,
        vfx = { mis = "MissFortune_Q_Mis", cast = "MissFortune_Q_Cas" },
        dv = { BaseDamage = { -5, 20, 45, 70, 95, 120, 145 }, ADRatio = 1, APRatio = 0.35, BounceCriticalMod = 0.5, Effect2Amount = { 0, 20, 45, 70, 95, 120, 120 }, Effect5Amount = 40, Effect6Amount = 20, Effect7Amount = 40, Effect8Amount = 110, Effect9Amount = 160, BounceRange = 500, DudRange = 176, DudSpeed = 400, DudWidth = 60 },
        calc = {
            TotalDamageTooltip = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.totalAd() + v("APRatio") * T.ap() end,
            TotalDamageCrit = function(T, v, c) return (c("TotalDamageTooltip")) * ((1 + (v("BounceCriticalMod")) * ((1 * (1 + T.critDamage()) + -1)))) end,
        },
        dmg = { calc = "TotalDamageTooltip", type = "physical" },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, t, player = ctx.sp, ctx.target, ctx.player
            T.vo("vo_MissFortune_MissFortuneRicochetShot_cast3D")
            T.play("sfx_MissFortune_MissFortuneRicochetShot_OnMissileLaunch", 0.8)
            T.launch(ctx, { target = t, speed = sp.speed, vfx = "MissFortune_Q_Mis", height = 70, onArrive = function(T, c, e)
                c.hits = {}
                local dir = e.Position - player.Position
                dir = dir:Length() > 0.01 and dir:Normalized() or c.dir
                T.hit(c, e, 1, { dmg = sp.dmg, vfx = { hit = "MissFortune_Q_Tar" }, snd = { hit = "sfx_MissFortune_MissFortuneRicochetShot_OnHit" } })
                MF.tap(player, e)
                local killed = e:IsDead() or e.HitPoints <= 0
                if killed then T.vfx("MissFortune_Q_Tar_killed", { pos = e.Position, height = T.midHeight(e) }) end
                local from = e.Position
                local nxt = MF.bounceTarget(player.Position, e, dir)
                local c2 = { player = player, sp = sp, rank = c.rank, key = c.key, dir = dir, hits = { [GetPtrHash(e)] = true } }
                T.play("sfx_MissFortune_MissFortuneRShotExtra_OnMissileLaunch", 0.8)
                if nxt then
                    T.launch(c2, { from = from, target = nxt, speed = sp.speed, vfx = "MissFortune_Q_Mis", height = 70, onArrive = function(T, c3, e2)
                        local crit = killed or math.random() < T.crit()
                        T.hit(c3, e2, 1, { dmg = { calc = crit and "TotalDamageCrit" or "TotalDamageTooltip", type = "physical" },
                            vfx = { hit = crit and "MissFortune_Q_second_02_tar" or "MissFortune_Q_second_tar" },
                            snd = { hit = "sfx_MissFortune_MissFortuneRShotExtra_OnHit" } })
                    end })
                else
                    T.launch(c2, { from = from, dir = dir, range = sp.dv.DudRange, speed = sp.dv.DudSpeed, width = sp.dv.DudWidth,
                        vfx = "MissFortune_Q_Mis_Dud", height = 40,
                        spec = { dmg = sp.dmg, vfx = { hit = "MissFortune_Q_Mis_Dud_Splash" }, snd = { hit = "sfx_MissFortune_MissFortuneRShotExtra_OnHit" } } })
                end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Strut: passively PassiveBaseMS after 4 s without taking damage (any hit resets it), PassiveMaxMS after 3 s more;
    -- the cast gives the full bonus at once plus ActiveAS attack speed for 4 s. Love Taps take 2 s off its cooldown.
    W = {
        name = "Strut", spell = "MissFortuneViciousStrikes",
        kind = "self",
        cd = 12, cost = 45, anim = "missfortune_spell1", range = 600, radius = 210, speed = 1400,
        dv = { PassiveBaseMS = { 25, 30, 35, 40, 45, 50, 55 }, PassiveMaxMS = { 50, 60, 70, 80, 90, 100, 110 }, LoveTapBaseRefund = 2, ActiveAS = { 0.25, 0.4, 0.55, 0.7, 0.85, 1, 1.15 }, ActiveDuration = 4, PassiveBaseMSOOC = 4, PassiveMaxMSExtraOOC = 3 },
        calc = {
            LoveTapRefund = function(T, v, c) return (v("LoveTapBaseRefund")) * (1) end,
        },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            T.vo("vo_MissFortune_MissFortuneViciousStrikes_cast3D")
            p.calm = math.max(p.calm, T.frames(sp.dv.PassiveBaseMSOOC + sp.dv.PassiveMaxMSExtraOOC))
            MF.setTier(2)
            T.play("sfx_MissFortune_MissFortuneViciousStrikes_OnBuffActivate", 0.8)
            T.endBuff("Strut")
            local fx = { T.vfx("MissFortune_W_Buf_LWeapon", { model = true, bone = "Buffbone_Cstm_Weapon_2", track = sp.dv.ActiveDuration }),
                         T.vfx("MissFortune_W_Buf_RWeapon", { model = true, bone = "Buffbone_Glb_Weapon_1", track = sp.dv.ActiveDuration }) }
            T.buff("Strut", { as = T.calc(sp, "ActiveAS", r), seconds = sp.dv.ActiveDuration, onEnd = function()
                for _, f in ipairs(fx) do T.vfxStop(f) end
                T.vfx("MissFortune_W_Buf_End_LWeapon", { model = true, bone = "Buffbone_Cstm_Weapon_2" })
                T.vfx("MissFortune_W_Buf_End_RWeapon", { model = true, bone = "Buffbone_Glb_Weapon_1" })
                T.play("sfx_MissFortune_MissFortuneViciousStrikes_OnBuffDeactivate", 0.7)
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Make It Rain: a 350 area within 1000 for 2 s, TicksPerSecond hits of a quarter of the damage per second each
    -- (8 in all), slowing TotalSlowAmount while they stand in it (League gives no lingering slow)
    E = {
        name = "Make It Rain", spell = "MissFortuneScattershot",
        kind = "circle",
        cd = { 20, 18, 17, 16, 15, 14, 13 }, cost = 80, cast = 0.25, anim = "missfortune_spell3", range = 1000, radius = 350,
        vfx = { cast = "MissFortune_E_cas" },
        dv = { BaseDamagePerSecond = { 30, 45, 60, 75, 90, 105, 120 }, BaseDuration = 2, BaseSlowAmount = 0.4, APRatioPerSecond = 0.6, TicksPerSecond = 4, CastDelay = 0.25, SlowPer100AP = 0.0006 },
        calc = {
            TotalDamagePerSecond = function(T, v, c) return v("BaseDamagePerSecond") + v("APRatioPerSecond") * T.ap() end,
            TotalSlowAmount = function(T, v, c) return v("BaseSlowAmount") + v("SlowPer100AP") * T.ap() end,
            TotalDamage = function(T, v, c) return (c("TotalDamagePerSecond")) * (v("BaseDuration")) end,
        },
        pct = { TotalSlowAmount = true },
        dmg = { calc = "TotalDamagePerSecond", type = "magic" },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            local pos = T.clamp(player.Position, ctx.aim, sp.range)
            local every = 1 / sp.dv.TicksPerSecond
            local n = sp.dv.BaseDuration * sp.dv.TicksPerSecond
            -- MissFortune_E_Hit is an empty placeholder in League's data (it played nothing: the E looked invisible):
            -- her script rains E_Hit_Dirt impacts (a bullet falling, dirt, a blast ring) across the area instead
            local function rain(k)
                for _ = 1, k do
                    local a, d = math.random() * 2 * math.pi, T.lu(sp.radius) * math.sqrt(math.random()) * 0.9
                    T.vfx("MissFortune_E_Hit_Dirt", { pos = pos + Vector(math.cos(a) * d, math.sin(a) * d) })
                end
            end
            -- E_Unit_Tar_green is the area itself: the ring in her own side's colour and the pulsing orange ground
            T.zone(ctx, pos, { radius = sp.radius, seconds = sp.dv.BaseDuration + 2 * every, every = every, spec = false,
                vfx = "MissFortune_E_Unit_Tar_green",
                onLand = function(T, c, z)
                    z.n = 0
                    rain(3)
                    T.play("sfx_MissFortune_MissFortuneScattershot_ground_buffactivate", 0.8)
                end,
                onTick = function(T, c, z)
                    z.n = z.n + 1
                    if z.n > n then z.left = 0; return end
                    rain(3)
                    local dmg = T.calc(sp, "TotalDamagePerSecond", r) * every
                    local slow = T.calc(sp, "TotalSlowAmount", r)
                    for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.radius))) do
                        if not e.isGrid then
                            T.damage(player, e, dmg, "magic")
                            T.slow(e, slow, every + 0.1)
                            if z.n == 1 then T.vfx("MissFortune_E_Unit_Tar", { follow = e, height = T.midHeight(e), track = sp.dv.BaseDuration }) end
                        end
                    end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bullet Time: a 3 s channel (moving ends it; no attacks) firing BaseWaves waves into a 30 degree cone, 1450 long:
    -- each wave is six streams at +-3, 9 and 15 degrees (2000 speed, 40 wide, piercing), hitting each enemy once for
    -- PhysicalDamagePerWave; a wave can crit (one roll a wave) for CritDamagePerWave. First wave at 0.066 s, last at 2.904 s.
    R = {
        name = "Bullet Time", spell = "MissFortuneBulletTime",
        kind = "cone",
        cd = { 130, 120, 110, 100, 90, 80, 70 }, cost = 100, cast = 0.001, anim = "missfortune_spell4_windup", range = 1450, radius = 210, width = 20, angle = 30, speed = 2000,
        vfx = { mis = "MissFortune_R_mis", tell = "MissFortune_R_Indicator" },   -- R_cas is empty in League's data: its stand-in was the closing smoke
        dv = { BaseWaves = { 12, 14, 16, 18, 20, 22, 24 }, BaseDamage = { 10, 20, 30, 40, 50, 60, 70 }, tADRatio = 0.6, APRatio = 0.25, CritDamageMultiplier = 0.45, BaseChannelDuration = 3, FirstWave = 0.066, LastWave = 2.904, Streams = { -15, -9, -3, 3, 9, 15 } },
        calc = {
            PhysicalDamagePerWave = function(T, v, c) return v("BaseDamage") + v("tADRatio") * T.totalAd() + v("APRatio") * T.ap() end,
            CritDamagePerWave = function(T, v, c) return (c("PhysicalDamagePerWave")) * ((1 + (v("CritDamageMultiplier")) * ((1 * (1 + T.critDamage()) + -1)))) end,
            TotalPhysicalDamage = function(T, v, c) return (c("PhysicalDamagePerWave")) * (v("BaseWaves")) end,
        },
        dmg = { calc = "PhysicalDamagePerWave", type = "physical" },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            local waves = T.calc(sp, "BaseWaves", r)
            local gap = (sp.dv.LastWave - sp.dv.FirstWave) / math.max(1, waves - 1)
            local start, dir = player.Position, ctx.dir
            T.vo("vo_MissFortune_MissFortuneBulletTime_cast3D")
            local shot = 0
            T.channel({ seconds = sp.dv.BaseChannelDuration, anim = "missfortune_spell4_loop", key = "BulletTime", face = dir,
                onTick = function(T, ch)
                    if player.Position:Distance(start) > 6 then T.endChannel("moved"); return end
                    local t = (ch.total - ch.left) / T.FPS
                    while shot < waves and t >= sp.dv.FirstWave + shot * gap do
                        shot = shot + 1
                        local crit = math.random() < T.crit()
                        local wctx = { player = player, sp = sp, rank = r, key = ctx.key, dir = dir, hits = {} }
                        local spec = { dmg = { calc = crit and "CritDamagePerWave" or "PhysicalDamagePerWave", type = "physical" },
                            vfx = { hit = "MissFortune_R_Tar" }, snd = { hit = false } }
                        T.vfx("MissFortune_R_MuzzleFlash_Cas", { model = true, dir = dir })
                        T.play("sfx_MissFortune_MissFortuneBulletEMPTY_OnMissileLaunch", 0.5)
                        for _, a in ipairs(sp.dv.Streams) do
                            T.launch(wctx, { dir = dir:Rotated(a), range = sp.range, speed = sp.speed, width = sp.width, pierce = true,
                                vfx = "MissFortune_R_mis", height = 70, spec = spec })
                        end
                    end
                end,
                onEnd = function(T, ch, reason)
                    T.vfx("MissFortune_R_cas_smoke", { model = true })
                    if not reason then T.playAction("missfortune_spell4_to_idle", 1, dir, true) end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { calm = 0, tier = 0 } end,
        tick = function(T, player)
            local p = T.state().p
            p.calm = p.calm + 1
            MF.setTier(MF.tier())
            if p.markE and not T.validTarget(p.markE) then T.vfxStop(p.markFx); p.markFx, p.markE = nil, nil end
        end,
        -- any hit (not damage over time: Isaac has none on the player) resets Strut's passive
        onDamage = function(T, player, dmg)
            local p = T.state().p
            p.calm = 0
            MF.setTier(0)
        end,
        speedMult = function(T)
            local p, r = T.state().p, T.rank("W")
            if r <= 0 or p.tier == 0 then return 1 end
            return 1 + T.calc(D.W, p.tier == 2 and "PassiveMaxMS" or "PassiveBaseMS", r) / D.base.ms
        end,
        locomotion = function(T, moving)
            if moving and T.state().p.tier == 2 then return "missfortune_run_passive", D.anims.runSpeed end
        end,
        noAttack = function() local ch = T.state().channel; return ch ~= nil and ch.key == "BulletTime" end,
        attackAnim = function(T, n, player, t)
            if MF.isNew(t) then
                return n == 0 and "missfortune_attack1" or "missfortune_attack2",
                    n == 0 and "sfx_MissFortune_MissFortunePassiveAttack" or "sfx_MissFortune_MissFortunePassiveAttack2"
            end
        end,
        autoMissile = function(T, sw) if sw and MF.isNew(sw.target) then return "MissFortune_P_Mis" end end,
        onAutoHit = function(T, player, t) MF.tap(player, t) end,
        newRoom = function(T)
            local p = T.state().p
            p.markFx, p.markE, p.markH, p.wFx = nil, nil, nil, nil
            local n = p.tier; p.tier = -1; MF.setTier(n)
        end,
    },
}) D = kit.def
