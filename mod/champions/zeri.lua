-- Zeri. Numbers from ../reference/league/zeri (scripts/champ_info.py zeri), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local ZE = {}
ZE.Q_RANGE, ZE.Q_SPEED, ZE.QR_SPEED, ZE.Q_W = 750, 2600, 3400, 60   -- ZeriQMis / ZeriQMisEmpowered
ZE.CHAIN_RANGE = 650                         -- Lightning Crash's chain reach (the bins don't give it)
ZE.W_RANGE, ZE.W_SPEED, ZE.W_W = 1200, 2500, 40
ZE.BEAM_W = 100                              -- BeamWidth 200, centre to edge
ZE.FULL = 100                                -- Living Battery's charge

function ZE.p(T) return T.state().p end
function ZE.rolledCrit(T) return math.random() < T.crit() end
function ZE.critMult(T) return 1 + T.critDamage() end

-- Living Battery: charge from moving (ChargeDistanceMultiplier per unit) and Burst Fire casts
function ZE.charge(T, amt)
    local p = ZE.p(T)
    local was = p.charge >= ZE.FULL
    p.charge = math.min(ZE.FULL, p.charge + amt)
    if not was and p.charge >= ZE.FULL then
        T.play("sfx_Zeri_ZeriQPassiveReady_OnBuffCast", 0.8)
        T.vo("vo_Zeri_ZeriQPassiveReady_OnBuffActivate", 0.3)
        if p.readyFx then T.vfxStop(p.readyFx) end
        p.readyFx = T.vfx("Zeri_Q_Passive_Back_Ready", { model = true, track = 1e6 })
    end
end

-- a hit from an attack or Burst Fire on a champion: Lightning Crash's Overcharge and duration
function ZE.champHit(T, e, crit)
    if not T.isChampion(e) then return end
    local p, sp = ZE.p(T), D.R
    if p.r <= 0 then return end
    p.r = math.max(p.r, T.frames(sp.dv.MaxHyperchargeDuration))
    p.oc = p.oc + (crit and 3 or 1)
    p.ocLeft = T.frames(sp.dv.MaxHyperchargeDuration)
    T.buff("Overcharge", { ms = p.oc * sp.dv.MSPercent, seconds = sp.dv.MaxHyperchargeDuration })
end
-- Spark Surge: attack hits take CDReductionPerHit (crits CritCDReductionPerHit) off its cooldown
function ZE.eRefund(T, crit)
    local st = T.state().s.E
    if st.cd > 0 then st.cd = math.max(0, st.cd - T.frames(crit and D.E.dv.CritCDReductionPerHit or D.E.dv.CDReductionPerHit)) end
end

-- Burst Fire's rounds landing on e (first = the first enemy struck; later ones pierce for PenDamagePercent)
function ZE.qHit(T, player, c, e, first)
    if e.isGrid or not T.validTarget(e) then return end
    local sp, p = D.Q, ZE.p(T)
    local crit = ZE.rolledCrit(T)
    local dmg = T.calc(sp, "ActiveDamageThatCanCrit", c.rank) * (crit and ZE.critMult(T) or 1)
    if not first then dmg = dmg * T.val(D.E.dv.PenDamagePercent, math.max(1, T.rank("E"))) end
    T.damage(player, e, dmg, "physical", true)
    if first and c.special then T.damage(player, e, T.calc(D.E, "BonusDamageTotal", math.max(1, T.rank("E"))), "magic", true) end
    T.vfx(c.ult and "Zeri_Q_R_Hit_Tar" or "Zeri_Q_Mis_Death", { follow = e, height = T.midHeight(e) })
    T.play(crit and "sfx_Zeri_ZeriQCritAttack_hit" or (c.ult and "sfx_Zeri_ZeriQMisEmpowered_hit" or "sfx_Zeri_ZeriQMis_hit"), 0.6)
    if first then ZE.eRefund(T, crit) end
    ZE.champHit(T, e, crit)
    if c.ult and first then   -- Lightning Crash: the shot chains to nearby enemies
        local n = 0
        for _, o in ipairs(T.enemiesNear(e.Position, T.lu(ZE.CHAIN_RANGE))) do
            if n >= D.R.dv.MaxChainTargets then break end
            if not o.isGrid and GetPtrHash(o) ~= GetPtrHash(e) and T.validTarget(o) then
                n = n + 1
                T.damage(player, o, T.calc(D.R, "ChainPhysicalDamage", math.max(1, T.rank("R"))), "physical", true)
                T.vfx("Zeri_Q_R_Mis_Lightning", { pos = e.Position, dir = T.dirTo(e.Position, o.Position), target = o, targetHeight = T.midHeight(o), track = 0.2 })
                T.play("sfx_Zeri_ZeriRChain_hit", 0.4)
            end
        end
    end
end

-- Ultrashock Laser's pulse: the first enemy, or terrain (a rock, a block, the room's wall) turns it into the laser
function ZE.isWall(pos)
    local room = Game():GetRoom()
    local coll = room:GetGridCollisionAtPos(pos)
    return not room:IsPositionInRoom(pos, 0) or (coll ~= GridCollisionClass.COLLISION_NONE and coll ~= GridCollisionClass.COLLISION_PIT)
end
function ZE.wTick(T, player, w)
    local sp = D.W
    local step = T.perFrame(ZE.W_SPEED)
    local e = T.firstInLine(w.pos, w.dir, step, T.lu(ZE.W_W))
    if e then
        T.vfxStop(w.fx)
        T.damage(player, e, T.calc(sp, "TotalDamage", w.rank), "physical", true)
        T.vfx("Zeri_W_tar", { follow = e, height = T.midHeight(e) })
        T.play("sfx_Zeri_ZeriW_hit", 0.8)
        if T.validTarget(e) then T.slow(e, T.val(sp.dv.SlowPercent, w.rank), sp.dv.SlowDuration) end
        return true
    end
    w.pos = w.pos + w.dir * step
    w.left = w.left - step
    T.moveVfx(w.fx, w.pos, w.dir)
    if ZE.isWall(w.pos) then
        T.vfxStop(w.fx)
        ZE.laser(T, player, w)
        return true
    end
    if w.left <= 0 then
        T.vfxStop(w.fx)
        T.vo("vo_Zeri_ZeriW_miss3D", 0.3)
        return true
    end
    return false
end
-- the laser: from Zeri along the pulse's line for WallBeamRange, striking everything (critting: WallDamage)
function ZE.laser(T, player, w)
    local sp = D.W
    T.vfx("Zeri_W_Wall_Tar", { pos = w.pos })
    T.vfx("Zeri_W_SecondImpact_Beam_Extended", { pos = player.Position, dir = w.dir, track = 0.6 })
    T.play("sfx_Zeri_ZeriW_beam_buffactivate", 0.9)
    for _, e in ipairs(T.inLine(player.Position, w.dir, T.lu(sp.dv.WallBeamRange), T.lu(ZE.BEAM_W))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(sp, "WallDamage", w.rank), "physical", true)
            T.vfx("Zeri_W_tar", { follow = e, height = T.midHeight(e) })
            if T.validTarget(e) then T.slow(e, T.val(sp.dv.SlowPercent, w.rank), sp.dv.SlowDuration) end
        end
    end
end

-- Spark Surge's landing: MaxDistance toward the cursor, or over any terrain met on the way (MaxDistanceOverWalls)
function ZE.eTarget(T, player, dir)
    local sp = D.E
    local room = Game():GetRoom()
    local step = T.lu(20)
    local function blocked(pos)
        local c = room:GetGridCollisionAtPos(pos)
        return c ~= GridCollisionClass.COLLISION_NONE
    end
    local short = T.lu(sp.dv.MaxDistance)
    local pos, d, vault = player.Position, 0, false
    while d < short do
        local nxt = pos + dir * step
        if not room:IsPositionInRoom(nxt, 0) then return pos, false end
        if blocked(nxt) then vault = true; break end
        pos, d = nxt, d + step
    end
    if not vault then return pos, false end
    local far = T.lu(sp.dv.MaxDistanceOverWalls)
    local probe = pos
    while d < far do
        probe = probe + dir * step
        d = d + step
        if not room:IsPositionInRoom(probe, 0) then return pos, false end   -- the room's edge: no way over
        if not blocked(probe) then return probe + dir * T.lu(30), true end
    end
    return pos, false
end

local kit = T.define("zeri", {
    base = { hp = 600, hpLvl = 110, regen = 3.25, regenLvl = 0.7, ad = 56, adLvl = 2, armor = 24, armorLvl = 4.2, mr = 33, mrLvl = 1.1, ms = 330, range = 550, as = 0.658, asLvl = 0.02, windupOffset = 0 },
    mana = { 250, 45, 1.2, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle", run = "run_in", death = "death", runSpeed = 352.4,   -- the run clip's own speed (feet) x skin scale
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            attack1 = 0.4, attack1_toidle = 2.23, ["attack1_torun_-90"] = 0.7, attack1_torun_0 = 0.7,
            attack1_torun_90 = 0.7, ["attack1_ult_torun_-90"] = 0.7, attack1_ult_torun_0 = 0.7, attack1_ult_torun_90 = 0.7,
            attack1_var = 0.4, attack2 = 0.4, attack2_toidle = 2.23, backpack_passive = 0.53,
            channel_loop = 0.83, channel_windup = 1.57, dance_in = 0.73, dance_loop = 1.63,
            death = 2.87, homeguard = 2.7, homeguard_idlein = 2.3, homeguard_idlein2 = 2.5,
            homeguard_in = 1.5, idle = 2.77, idle_in = 5.63, idle_var1 = 3.37,
            joke = 6.17, knockup = 1, laugh = 2.33, recall = 8.7,
            recall_winddown = 3.3, respawn = 5.53, run = 1.1, run2 = 2.3,
            run2_left = 0.83, run2_right = 0.57, run_in = 0.63, spell1 = 1.1,
            spell1_toidle = 2.97, ["spell1_torun_-90"] = 0.5, spell1_torun_0 = 0.5, spell1_torun_90 = 0.5,
            spell1_ult = 1.1, spell1_ult_toidle = 1.97, ["spell1_ult_torun_-90"] = 1.03, spell1_ult_torun_0 = 0.83,
            spell1_ult_torun_90 = 1.03, spell1_var = 1.1, spell2 = 0.37, spell2_toidle = 2.17,
            spell2_torun = 1.1, spell2_torunult = 1.8, spell2_vault = 0.97, spell2_vault_toloop = 0.9,
            spell2_vault_torun = 0.5, spell3 = 0.43, spell3_toidle = 1.8, spell3_torun = 0.57,
            spell3_vault_long = 0.6, spell3_vault_long_loop = 0.33, spell3_vault_long_torun = 0.5, spell3_vault_med = 0.67,
            spell3_vault_med_torun = 0.27, spell3_vault_short = 0.5, spell3_vault_short_torun = 0.27, spell4_activate = 1.07,
            spell4_activate_idle = 1.07, stun = 1, taunt = 3.67,
        },
        impact = { attack1 = 8, attack2 = 8 },   -- castFrame
    },
    attack = {
        anims = { "attack1", "attack2" }, crit = "attack1",
        snd = { "sfx_Zeri_ZeriQBasicAttack", "sfx_Zeri_ZeriQBasicAttack" },
        missile = { vfx = "Zeri_BA_UnchargedAttack_Beam", speed = 8000 },   -- launchAuto draws it as a beam
    },
    greet = "vo_Zeri_Move2DFirst",
    killVo = "vo_Zeri_Kill3DGeneral",
    -- Living Battery: her attacks (launchAuto) are magic shots charged by moving and Burst Fire (ZE.charge)
    passive = {
        name = "Living Battery",
        dv = { ShieldDuration = 3, HastePercent = 0.1, EnergizedDuration = 2, PercentShieldSteal = 0.45, ChampHitHasteDuration = 1.5 },
        ready = function(T) local K = T.state(); return K ~= nil and K.p.charge >= ZE.FULL end,
        calc = {
            MinDamage = function(T, v, c) return T.calc(D.Q, "MinDamage", 1) end,
            PassiveMaxDamage = function(T, v, c) return T.calc(D.Q, "PassiveMaxDamage", 1) end,
            PassiveMaxChargePercentHealth = function(T, v, c) return T.calc(D.Q, "PassiveMaxChargePercentHealth", 1) end,
            PassiveExecuteThreshold = function(T, v, c) return T.calc(D.Q, "PassiveExecuteThreshold", 1) end,
            Charge = function(T, v, c) local K = T.state(); return K and math.floor(K.p.charge) or 0 end,
        },
        pct = { PassiveMaxChargePercentHealth = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Burst Fire: her main weapon; its cooldown is her attack timer (T.attackSeconds), Attack Speed past
    -- AttackSpeedCap becoming AD (hooks.adBonus)
    Q = {
        name = "Burst Fire", spell = "ZeriQ",
        kind = "custom",
        cd = 0, cast = 0, anim = "spell1", range = ZE.Q_RANGE, width = ZE.Q_W,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Zeri_ZeriQ_cast3D", voChance = 0.15,
        dv = { MinCooldown = 0.5, AttackSpeedCap = 1.5, ExcessAttackSpeedToADMult = 0.6, BaseDamage = { 18, 22, 26, 30, 34, 38, 42 }, ActiveADRatio = { 1, 1.02, 1.04, 1.06, 1.08, 1.1, 1.12 }, NumberOfMissiles = 7, EnergizedMissiles = 3, SlowDuration = 0.25, SlowPercent = 0.99, ActivePercentDamageToTowers = 1, MaxPercentHealthToMonsters = 300, ChargePerAttack = 10, ChargeDistanceMultiplier = 0.025 },
        calc = {
            ActiveDamageThatCanCrit = function(T, v, c) return v("BaseDamage") + T.val(D.Q.dv.ActiveADRatio, math.max(1, T.rank("Q"))) * T.totalAd() end,
            MinDamage = function(T, v, c) return T.byLevel(10, 25) + 0.03 * T.ap() end,
            PassiveMaxDamage = function(T, v, c) return T.byLevel(75, 160) + 1.1 * T.ap() end,
            PassiveMaxChargePercentHealth = function(T, v, c) return T.byLevel(0.01, 0.11) end,
            PassiveExecuteThreshold = function(T, v, c) return T.byLevel(70, 160) + 0.2 * T.ap() end,
        },
        pct = { PassiveMaxChargePercentHealth = true },
        fire = function(T, ctx)
            local player = ctx.player
            local p = ZE.p(T)
            T.state().s.Q.cd = T.frames(math.max(1 / ctx.sp.dv.AttackSpeedCap, T.attackSeconds(player)))
            ctx.ult, ctx.special = p.r > 0, p.e > 0
            if ctx.ult then T.playAction("spell1_ult", 1, ctx.dir, true) end
            T.play("sfx_Zeri_ZeriQ_OnCast", 0.7)
            -- ZeriQ is timed like an attack (mUseAutoattackCastTimeData): she stands still for the wind-up, then fires
            T.windup({ key = "Q", seconds = math.min(T.attackWindup(player), T.state().s.Q.cd / T.FPS), fn = function(T)
                T.play(ctx.special and (ctx.ult and "sfx_Zeri_ZeriQMisEmpoweredPierce_OnMissileLaunch" or "sfx_Zeri_ZeriQMisPierce_OnMissileLaunch")
                    or (ctx.ult and "sfx_Zeri_ZeriQMisEmpowered_OnMissileLaunch" or "sfx_Zeri_ZeriQMis_OnMissileLaunch"), 0.7)
                T.vfx(ctx.special and "Zeri_Q_E_Mis_Cas" or "Zeri_Q_Mis_Cas", { model = true })
                ZE.charge(T, ctx.sp.dv.ChargePerAttack)
                local key = ctx.special and (ctx.ult and "Zeri_E_R_Mis_Bullets" or "Zeri_Q_E_Mis") or (ctx.ult and "Zeri_Q_R_Mis_Bullets" or "Zeri_Q_Mis")
                local speed = ctx.ult and ZE.QR_SPEED or ZE.Q_SPEED
                if ctx.special then
                    local first = true
                    T.launch(ctx, { dir = ctx.dir, range = ZE.Q_RANGE, speed = speed, width = ZE.Q_W, pierce = true, height = 60, vfx = key,
                        spec = { onHit = function(T, c, e) ZE.qHit(T, player, c, e, first); first = false end } })
                else
                    T.launch(ctx, { dir = ctx.dir, range = ZE.Q_RANGE, speed = speed, width = ZE.Q_W, height = 60, vfx = key,
                        onArrive = function(T, c, e) ZE.qHit(T, player, c, e, true) end })
                end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ultrashock Laser: ZE.wTick (the pulse) and ZE.laser
    W = {
        name = "Ultrashock Laser", spell = "ZeriW",
        indicatorWall = function(T, player, aim)   -- where it meets a wall, and the beam's end behind it
            local dir, step = T.dirTo(player.Position, aim), T.perFrame(ZE.W_SPEED)
            for d = step, T.lu(ZE.W_RANGE), step do
                local at = player.Position + dir * d
                if ZE.isWall(at) then return { at, at + dir * T.lu(D.W.dv.WallBeamRange) } end
            end
        end,
        kind = "custom",
        cd = { 12, 12, 11, 10, 9, 8, 8 }, cost = { 50, 60, 70, 80, 90, 100 }, cast = 0.55, anim = "spell2", range = ZE.W_RANGE, width = ZE.W_W,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Zeri_ZeriW_cast3D",
        dv = { Damage = { -10, 30, 70, 110, 150, 190, 230 }, ADRatio = 1, CriticalEffectiveness = 0.5, SlowPercent = { 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55 }, SlowDuration = 2, WallBeamRange = 1500, BeamWidth = 200, BeamCastTime = 0.85, MinCastTime = 0.3, ASpeedCastTimeScalarPerHundrethSecond = 0.09, BaseCastTime = 0.55, APRatio = 0.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + v("ADRatio") * T.totalAd() + v("APRatio") * T.ap() end,
            WallDamage = function(T, v, c) return (c("TotalDamage")) * ((1 + (v("CriticalEffectiveness")) * ((1 * (1 + T.critDamage()) + -1)))) end,
        },
        fire = function(T, ctx)
            local player, p = ctx.player, ZE.p(T)
            T.play("sfx_Zeri_ZeriW_OnCast", 0.9)
            T.play("sfx_Zeri_ZeriW_OnMissileLaunch", 0.8)
            T.vfx("Zeri_W_InitialMissile_Cas", { model = true })
            p.w[#p.w + 1] = { pos = player.Position, dir = ctx.dir, left = T.lu(ZE.W_RANGE), rank = ctx.rank,
                fx = T.vfx("Zeri_W_InitialMissile", { pos = player.Position, dir = ctx.dir, height = 60, track = 1 }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    E = {
        name = "Spark Surge", spell = "ZeriE",
        kind = "custom",
        cd = { 24, 24, 22.5, 21, 19.5, 18, 18 }, cost = { 90, 85, 80, 75, 70, 70 }, cast = 0, range = 300,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Zeri_ZeriE_cast3D",
        dv = { MaxDistance = 300, MaxDistanceOverWalls = 3000, BuffDuration = 5, NumberOfPierceShots = 3, PenDamagePercent = { 0.75, 0.8, 0.85, 0.9, 0.95, 1, 1.05 }, CDReductionPerHit = 0.5, ShortHopAnimCutoff = 250, MediumHopAnimCutoff = 550, RevealRangeOverWalls = 1500, BonusDamageBase = { 20, 22, 24, 26, 28, 30, 32 }, BonusAPRatio = 0.2, IndicatorRevealTime = 0.75, CritScalingMod = 1, CritCDReductionPerHit = 1.5, CDReductionModNonChamp = 1 },
        calc = {
            DashSpeed = function(T, v, c) return 600 + T.ms() end,
            BonusDamageTotal = function(T, v, c) return (v("BonusDamageBase") + v("BonusAPRatio") * T.ap()) * ((1 + (v("CritScalingMod") * T.crit()) * ((1 * (1 + T.critDamage()) + -1)))) end,
        },
        fire = function(T, ctx)
            local player, sp, p = ctx.player, ctx.sp, ZE.p(T)
            local to, vault = ZE.eTarget(T, player, ctx.dir)
            local dist = player.Position:Distance(to) / T.lu(1)
            T.play("sfx_Zeri_ZeriE_cast", 0.9)
            T.play(dist > sp.dv.MediumHopAnimCutoff and "sfx_Zeri_ZeriE_foley_long_cast" or dist > sp.dv.ShortHopAnimCutoff and "sfx_Zeri_ZeriE_foley_med_cast" or "sfx_Zeri_ZeriE_foley_short_cast", 0.7)
            T.playAction(not vault and "spell3" or dist > sp.dv.MediumHopAnimCutoff and "spell3_vault_long" or dist > sp.dv.ShortHopAnimCutoff and "spell3_vault_med" or "spell3_vault_short", 1, ctx.dir, true)
            local trail = T.vfx(vault and "Zeri_E_Vault_Body_Long" or "Zeri_E_Dash", { model = true, track = 1 })
            p.e = T.frames(sp.dv.BuffDuration)
            if p.eFx then T.vfxStop(p.eFx) end
            p.eFx = T.vfx("Zeri_E_Buff", { model = true, track = sp.dv.BuffDuration })
            T.play("sfx_Zeri_ZeriESpecialRounds_OnBuffActivate", 0.6)
            T.dash(ctx, to, T.calc(sp, "DashSpeed", ctx.rank) * (vault and 2 or 1), { onEnd = function(T)
                T.vfxStop(trail)
                T.vfx("Zeri_E_Dismount", { model = true })
                T.play("sfx_Zeri_ZeriE_foley_land_hit", 0.6)
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Lightning Crash: a NovaRange nova; hitting an enemy (League: a champion; Isaac has few) powers her up for
    -- RDuration s, and Burst Fire becomes a faster shot that chains (ZE.qHit)
    R = {
        name = "Lightning Crash", spell = "ZeriR",
        kind = "custom",
        cd = { 80, 80, 75, 70, 70, 70, 70 }, cost = 100, cast = 0.25, castMove = 0, anim = "spell4_activate",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Zeri_ZeriR_cast3D", voChance = 1,
        dv = { StackDuration = 5, MaxStacks = 100000, DurationIncreasePerHit = 2.5, MaxHyperchargeDuration = 2.5, BaseASPercent = 0.3, MSPercent = 0.015, RDuration = 5, BonusMagicDamage = { 0, 5, 10, 15, 20, 25, 30 }, ActiveDamage = { 50, 150, 250, 350, 450, 550, 650 }, NovaRange = 825, MaxChainTargets = 5, BaseBonusMS = 0.15, ChainADRatio = 0.4 },
        calc = {
            TotalBonusDamage = function(T, v, c) return v("BonusMagicDamage") + 0.15 * T.ap() end,
            TotalActiveDamage = function(T, v, c) return v("ActiveDamage") + 1.1 * T.ap() + 0.6 * T.bonusAd() end,
            ChainPhysicalDamage = function(T, v, c) return v("ChainADRatio") * T.totalAd() end,
        },
        fire = function(T, ctx)
            local player, sp, p = ctx.player, ctx.sp, ZE.p(T)
            T.play("sfx_Zeri_ZeriR_OnCast", 0.9)
            T.vfx("Zeri_R_Cas_Start", { model = true })
            T.vfx("Zeri_R_Cas_AOE", { pos = player.Position })
            local any = false
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.NovaRange))) do
                if not e.isGrid and T.validTarget(e) then
                    any = true
                    T.damage(player, e, T.calc(sp, "TotalActiveDamage", ctx.rank), "magic", true)
                    T.vfx("Zeri_R_Tar", { follow = e, height = T.midHeight(e) })
                end
            end
            if not any then return end
            p.r = T.frames(sp.dv.RDuration)
            T.buff("LightningCrash", { as = sp.dv.BaseASPercent, ms = sp.dv.BaseBonusMS, seconds = sp.dv.RDuration })
            T.play("sfx_Zeri_ZeriR_OnBuffActivate", 0.7)
            T.vo("vo_Zeri_Spell3DRActivate", 0.5)
            if p.rFx then T.vfxStop(p.rFx) end
            p.rFx = T.vfx("Zeri_R_State", { model = true, track = 60 })
            p.rFx2 = p.rFx2 or T.vfx("Zeri_R_ElectroBoots", { model = true, track = 60 })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { charge = 0, r = 0, e = 0, oc = 0, ocLeft = 0, w = {} } end,
        adBonus = function(T, player)   -- Burst Fire: attack speed past the cap becomes AD
            local q = D.Q.dv
            local as = 1 / T.attackSeconds(player)
            return math.max(0, as - q.AttackSpeedCap) * 100 * q.ExcessAttackSpeedToADMult
        end,
        attackAnim = function(T, n, player, t)
            local full = ZE.p(T).charge >= ZE.FULL
            T.vo(full and "vo_Zeri_ZeriQBasicAttackEmpowered_cast3D" or "vo_Zeri_ZeriQBasicAttack_cast3D", 0.15)
            return n % 2 == 0 and "attack1" or "attack2", full and "sfx_Zeri_ZeriQBasicAttackEmpowered" or "sfx_Zeri_ZeriQBasicAttack"
        end,
        -- her attacks: MinDamage magic with an execute, or the full-charge shot
        launchAuto = function(T, player, sw)
            local t = sw.target
            if not T.validTarget(t) then return end
            local p, q = ZE.p(T), D.Q
            local full = p.charge >= ZE.FULL
            T.vfx(full and "Zeri_BA_ChargedAttack_Beam" or "Zeri_BA_UnchargedAttack_Beam",
                { follow = player, height = 60, target = t, targetHeight = T.midHeight(t), track = 0.15 })
            T.vfx(full and "Zeri_BA_ChargedAttack_Tar" or "Zeri_BA_UnchargedAttack_Tar", { follow = t, height = T.midHeight(t) })
            T.playKnown(sw.snd .. "_OnHit", 0.8)
            if t.isGrid then return end
            if full then
                p.charge = 0
                if p.readyFx then T.vfxStop(p.readyFx); p.readyFx = nil end
                T.damage(player, t, T.calc(q, "PassiveMaxDamage", 1), "magic", true)
                T.maxHpDamage(player, t, T.calc(q, "PassiveMaxChargePercentHealth", 1), "magic", q.dv.MaxPercentHealthToMonsters)
                if T.validTarget(t) then
                    T.slow(t, q.dv.SlowPercent, q.dv.SlowDuration)
                    T.vfx("Zeri_Q_Passive_Slow", { follow = t, height = T.midHeight(t), track = q.dv.SlowDuration })
                end
            else
                T.damage(player, t, T.calc(q, "MinDamage", 1), "magic", true)
                local hp = T.leagueHp(t)
                if T.validTarget(t) and hp < T.calc(q, "PassiveExecuteThreshold", 1) then
                    T.damage(player, t, hp + 100, "true", true)
                    T.play("sfx_Zeri_ZeriPassive_hit", 0.6)
                end
            end
            ZE.champHit(T, t, false)
        end,
        tick = function(T, player)
            local p = ZE.p(T)
            local last = p.last or player.Position
            local moved = player.Position:Distance(last) / T.lu(1)
            if moved > 0 and moved < 200 then ZE.charge(T, moved * D.Q.dv.ChargeDistanceMultiplier) end
            p.last = player.Position
            for i = #p.w, 1, -1 do if ZE.wTick(T, player, p.w[i]) then table.remove(p.w, i) end end
            if p.e > 0 then
                p.e = p.e - 1
                if p.e <= 0 then
                    if p.eFx then T.vfxStop(p.eFx); p.eFx = nil end
                    T.play("sfx_Zeri_ZeriESpecialRounds_OnBuffDeactivate", 0.5)
                end
            end
            if p.ocLeft > 0 then p.ocLeft = p.ocLeft - 1; if p.ocLeft <= 0 then p.oc = 0 end end
            if p.r > 0 then
                p.r = p.r - 1
                if p.r <= 0 then
                    if p.rFx then T.vfxStop(p.rFx); p.rFx = nil end
                    if p.rFx2 then T.vfxStop(p.rFx2); p.rFx2 = nil end
                    T.play("sfx_Zeri_ZeriR_OnBuffDeactivate", 0.6)
                    T.vo("vo_Zeri_ZeriR_OnBuffDeactivate", 0.4)
                end
            end
        end,
        locomotion = function(T, moving) local K = T.state(); if moving and K and K.p.r > 0 then return "run2", 352.4 end end,
    },
}) D = kit.def
