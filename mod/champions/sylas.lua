-- Sylas. Numbers from ../reference/league/sylas (scripts/champ_info.py sylas), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...

local D

local SL = {}
SL.MAX_CHARGES = 3                    -- Petricite Burst stacks to three (the wiki; the bins' PassiveCharges is by rank)
SL.Q_SPREAD = 100                     -- each chain starts this far to his side (castConeDistance)
SL.Q_LEN = 850                        -- the chains run on to Chain Lash's castRange
SL.W_SPEED = 1450                     -- Kingslayer's lunge (not in the bins: a guess)
SL.W_RANGE = 400
SL.E1_RANGE, SL.E1_SPEED = 400, 1450  -- Abscond (the wiki)
SL.E2_RANGE, SL.E2_SPEED = 950, 2100  -- Abduct's chain: 2500 slowing by 3200/s, about 2100 over its range
SL.E2_PULL = 1600                     -- his pull to the chained enemy (the E missile's speed)
SL.E_WINDOW, SL.E_DELAY = 3.5, 0.2
SL.R_MISSILE = 2200
-- the ultimates Hijack can steal (their effects and sounds: champ_info.BORROW). An Isaac enemy is "that champion"
-- by its type, so the same enemy always gives the same ultimate. adOnly: no AP ratio, so his AD ratios count as AP.
SL.POOL = { "garen", "ezreal", "lux", "malphite", "veigar", "amumu", "sona", "ashe", "jinx", "darius", "leona", "ziggs" }
SL.AD_ONLY = { darius = true, jinx = true }
SL.VO = { amumu = "Amumu", garen = "Garen", lux = "Lux", sona = "Sona" }   -- his line on stealing theirs
SL.CONVERT = 4                        -- seconds after a stolen cast that its AD ratios still read AP (missiles in flight)

function SL.p(T) local K = T.state(); K.p.sylas = K.p.sylas or { charges = 0, chargeLeft = 0, locks = {} }; return K.p.sylas end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- Hijacked ultimates with AD ratios and no AP: 0.6% AP per 1% total AD, 0.4% per 1% bonus AD (the wiki)
SL.AD, SL.BONUS_AD = T.totalAd, T.bonusAd
function SL.converting()
    if T.champ() ~= "sylas" then return false end
    local K = T.state()
    local s = K and K.p and K.p.sylas
    return s ~= nil and (s.convert or 0) > T.frame()
end
SL.inAp = false   -- T.ap reads AD itself (adaptive stats): no conversion inside it
local function apNow() SL.inAp = true; local ok, v = pcall(T.ap); SL.inAp = false; return ok and v or 0 end
T.totalAd = function(...) if not SL.inAp and SL.converting() then return 0.6 * apNow() end return SL.AD(...) end
T.bonusAd = function(...) if not SL.inAp and SL.converting() then return 0.4 * apNow() end return SL.BONUS_AD(...) end

-- Petricite Burst: each ability a charge (three at most, PassiveDuration each refresh); while charged PassiveAttackSpeed
-- attack speed, and an attack spends one to whirl his chains: PassiveDamage to the target, PassiveAoEDamage to the
-- others within AoE (MonsterDamageMulti to monsters)
function SL.charge(T)
    local s = SL.p(T)
    s.charges = math.min(SL.MAX_CHARGES, s.charges + 1)
    s.chargeLeft = T.frames(D.passive.dv.PassiveDuration)
    T.buff("unshackled", { as = D.passive.dv.PassiveAttackSpeed, seconds = D.passive.dv.PassiveDuration })
    if not s.handFx then s.handFx = T.vfx("Sylas_P_Hand", { model = true, track = 1e5 }) end
end
function SL.chargeTick(T)
    local s = SL.p(T)
    if s.charges <= 0 then return end
    s.chargeLeft = s.chargeLeft - 1
    if s.chargeLeft <= 0 then SL.unshackle(T) end
end
function SL.unshackle(T)
    local s = SL.p(T)
    s.charges = 0
    T.endBuff("unshackled")
    T.vfxStop(s.handFx); s.handFx = nil
end
function SL.whirl(T, player, t)
    local s = SL.p(T)
    if s.charges <= 0 or t.isGrid then return end
    s.charges = s.charges - 1
    if s.charges <= 0 then SL.unshackle(T) end
    local dv = D.passive.dv
    local mult = function(e) return T.isChampion(e) and 1 or dv.MonsterDamageMulti end
    T.damage(player, t, (1.3 * SL.AD() + 0.3 * T.ap()) * mult(t), "magic", true)
    T.vfx("Sylas_P_hit", { follow = t, height = T.midHeight(t) })
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(dv.AoE))) do
        if e ~= t and not e.isGrid and T.validTarget(e) then
            T.damage(player, e, (0.4 * SL.AD() + 0.2 * T.ap()) * mult(e), "magic", true)
            T.vfx("Sylas_P_hit", { follow = e, height = T.midHeight(e) })
        end
    end
end

-- Chain Lash: two chains from his sides through the spot and on to SL.Q_LEN, each enemy they cross taking Damage
-- and a SlowAmount slow; DetonationDelay later the crossing explodes (Q2AoE) for ExplosionDamage
function SL.lash(T, ctx)
    local player, r = ctx.player, ctx.rank
    local dv = D.Q.dv
    local at = ctx.point
    local side = Vector(-ctx.dir.Y, ctx.dir.X) * T.lu(SL.Q_SPREAD)
    local hit = {}
    T.play("sfx_Sylas_SylasQ_OnCast", 0.8)
    T.vo("vo_Sylas_SylasQ_cast3D", 0.3)
    for _, sgn in ipairs({ 1, -1 }) do
        local from = player.Position + side * sgn
        local d = at - from
        local dir = d:Length() > 1 and d:Normalized() or ctx.dir
        T.vfx("Sylas_Q_cas_chains", { pos = from, dir = dir, targetPos = from + dir * T.lu(SL.Q_LEN), height = 50, track = 0.5 })
        for _, e in ipairs(T.inLine(from, dir, T.lu(SL.Q_LEN), T.lu(D.Q.width))) do
            local h = GetPtrHash(e)
            if not e.isGrid and T.validTarget(e) and not hit[h] then
                hit[h] = true
                T.damage(player, e, T.calc(D.Q, "Damage", r), "magic", true)
                T.slow(e, T.val(dv.SlowAmount, r), dv.SlowDuration)
                T.vfx("Sylas_Q_hit", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Sylas_SylasQ1_hit", 0.6)
            end
        end
    end
    T.vfx("Sylas_Q_X_Mark_Anticipation", { pos = at, track = dv.DetonationDelay })
    T.zone(ctx, at, { radius = dv.Q2AoE, delay = dv.DetonationDelay,
        onLand = function(T)
            T.vfx("Sylas_Q_GroundAoE", { pos = at })
            T.play("sfx_Sylas_SylasQ2_hit", 0.9)
        end,
        spec = { snd = { hit = false }, onHit = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            T.damage(player, e, T.calc(D.Q, "ExplosionDamage", r) * (T.isChampion(e) and 1 or dv.MonsterMod), "magic", true)
            T.vfx("Sylas_Q_POF_tar", { follow = e, height = T.midHeight(e) })
        end } })
end

-- Kingslayer: he lunges to the enemy and strikes for MinDamage, healing MinHealing, up to MaxHealingPercentAmp times
-- that the lower his health (the most at MaxExecuteThreshold or below)
function SL.kingslayer(T, ctx)
    local player, r, t = ctx.player, ctx.rank, ctx.target
    T.play("sfx_Sylas_SylasW_OnCast", 0.8)
    T.vo("vo_Sylas_SylasW_cast3D", 0.4)
    T.vfx("Sylas_W_Dash_In", { model = true })
    local function strike(T, c)
        if not T.validTarget(t) then return end
        T.playAction("sylas_spell2_b", 1, T.dirTo(player.Position, t.Position), true)
        T.damage(player, t, T.calc(D.W, "MinDamage", r), "magic", true)
        T.vfx("Sylas_W_tar", { follow = t, height = T.midHeight(t) })
        T.vfx("Sylas_W_Nova", { pos = t.Position })
        T.play("sfx_Sylas_SylasW_hit", 0.9)
        local frac = T.H.hp / T.maxHp(player)
        local f = math.max(0, math.min(1, (1 - frac) / (1 - D.W.dv.MaxExecuteThreshold)))
        T.heal(player, T.calc(D.W, "MinHealing", r) * (1 + (D.W.dv.MaxHealingPercentAmp - 1) * f))
    end
    if player.Position:Distance(t.Position) <= T.lu(D.base.range) + t.Size then strike(T, ctx)
    else T.dash(ctx, t.Position, SL.W_SPEED, { target = t, onEnd = function(T, c) strike(T, c) end }) end
end

-- Abscond / Abduct: a short dash, then within E_WINDOW the chain (the first enemy it meets is stunned, he pulls
-- himself to it, dealing Damage and a KnockUpDuration knock-up)
function SL.abscond(T, ctx)
    local s, player = SL.p(T), ctx.player
    local to = T.clamp(player.Position, ctx.aim, SL.E1_RANGE)
    to = T.room():FindFreeTilePosition(T.room():GetClampedPosition(to, 20), 0)
    T.play("sfx_Sylas_SylasE_OnCast", 0.8)
    T.vfx("Sylas_E_cas_swipe", { model = true })
    T.playAction("sylas_spell3_dash", 1, ctx.dir, true)
    T.dash(ctx, to, SL.E1_SPEED, {})
    s.e2 = { ready = T.frame() + T.frames(SL.E_DELAY), rank = ctx.rank }
    T.state().s.E.recast = { left = T.frames(SL.E_WINDOW), text = "E", onExpire = function(T) SL.p(T).e2 = nil; T.startCd("E") end }
end
function SL.abduct(T, rc, player, aim)
    local s = SL.p(T)
    if not s.e2 or T.frame() < s.e2.ready or T.dashing() then return false end
    local r = s.e2.rank
    s.e2 = nil
    T.state().s.E.recast = nil
    T.startCd("E")
    SL.charge(T)
    local dir = T.dirTo(player.Position, aim)
    local ctx = { key = "E", sp = D.E, rank = r, player = player, aim = aim, from = player.Position, dir = dir }
    T.playAction("sylas_spell3_bhit_cast", 1, dir, true)
    T.play("sfx_Sylas_SylasE2_OnCast", 0.8)
    T.vo("vo_Sylas_SylasE_cast3D", 0.4)
    T.windup({ key = "E", seconds = 0.25, fn = function(T)   -- SylasE2's spellCastTime
        T.play("sfx_Sylas_SylasE2_OnMissileCast", 0.7)
        T.launch(ctx, { dir = dir, range = SL.E2_RANGE, speed = SL.E2_SPEED, width = 60, vfx = "Sylas_E_chain", height = 50,
            onArrive = function(T, c, e)
                if e.isGrid or not T.validTarget(e) then return end
                T.stun(e, 0.5)
                T.vfx("Sylas_E_Root", { follow = e, height = T.midHeight(e), track = 0.5 })
                T.play("sfx_Sylas_SylasE2_hittarget", 0.8)
                T.play("sfx_Sylas_SylasE3_cast", 0.7)
                T.playAction("sylas_spell3_bdash", 1, T.dirTo(player.Position, e.Position), true)
                local fx = T.vfx("Sylas_E_chain_move", { model = true, target = e, track = 2 })
                T.dash(c, e.Position, SL.E2_PULL, { target = e, onEnd = function(T)
                    T.vfxStop(fx)
                    if not T.validTarget(e) then return end
                    T.playAction("sylas_spell3_bhit", 1, T.dirTo(player.Position, e.Position), true)
                    T.damage(player, e, T.calc(D.E, "Damage", r), "magic", true)
                    T.knockUp(e, D.E.dv.KnockUpDuration)
                    T.play("sfx_Sylas_SylasE3_hit", 0.9)
                    T.play("sfx_Sylas_SylasE2_hit", 0.7)
                end })
            end })
    end })
    return true
end

-- Hijack: his chain flies to the enemy; it gives him its ultimate (SL.POOL, by its type) for UltHoldDuration, cast at
-- his Hijack rank with his stats and no cost. Hijack's cooldown starts when he casts it (or lets it go). The enemy
-- can't be hijacked again for EnemyCooldownPercent of that ultimate's cooldown (MinimumEnemyCooldown at least).
function SL.ultOf(e) return SL.POOL[((e.Type * 31 + e.Variant) % #SL.POOL) + 1] end
function SL.locked(T, e) return (SL.p(T).locks[GetPtrHash(e)] or 0) > T.frame() end
function SL.hijack(T, ctx)
    local player, t = ctx.player, ctx.target
    T.play("sfx_Sylas_SylasR_OnCast", 0.8)
    T.play("sfx_Sylas_SylasR_OnMissileCast", 0.7)
    T.vfx("Sylas_R_Cas_Arm", { model = true })
    T.launch(ctx, { target = t, speed = SL.R_MISSILE, vfx = "Sylas_R_hookmis", height = 60,
        onArrive = function(T, c, e)
            if e.isGrid or not alive(e) then return end
            SL.steal(T, player, e, ctx.rank)
        end })
end
function SL.steal(T, player, e, rank)
    local s = SL.p(T)
    local src = SL.ultOf(e)
    local def = T.kitDef(src)
    if not def or not def.R then return end
    -- the kit's own state, which its ultimate's code reads (Lux's marks, Veigar's missile...)
    if def.hooks and def.hooks.reset then
        local K = T.state()
        local fake = setmetatable({ p = {} }, { __index = K })
        pcall(def.hooks.reset, T, fake)
        for k, v in pairs(fake.p) do if K.p[k] == nil then K.p[k] = v end end
    end
    local sp = {}
    for k, v in pairs(def.R) do sp[k] = v end
    sp.cost, sp.cd, sp.anim, sp.animRate, sp.cdAfter = 0, SL.HIJACK.cd, "sylas_spell4_cast", nil, nil
    sp.stolen = src
    sp.name = def.R.name .. " (" .. (def.name or src) .. ")"
    SL.release(T, false)
    s.stolen = { src = src, sp = sp, left = T.frames(SL.HIJACK.dv.UltHoldDuration), adOnly = SL.AD_ONLY[src] }
    D.R = sp
    local lock = math.max(SL.HIJACK.dv.MinimumEnemyCooldown, SL.HIJACK.dv.EnemyCooldownPercent * T.val(def.R.cd, rank))
    s.locks[GetPtrHash(e)] = T.frame() + T.frames(lock)
    T.vfx("Sylas_R_Hit", { follow = e, height = T.midHeight(e) })
    T.vfx("Sylas_R_Ult_Absorbed_Chest", { model = true })
    s.handFxR = T.vfx("Sylas_R_Hand_Buff", { model = true, bone = { "L_Buffbone_Gauntlet", "R_Buffbone_Gauntlet" }, track = SL.HIJACK.dv.UltHoldDuration })
    T.play("sfx_Sylas_SylasR_hit", 0.9)
    T.vo(SL.VO[src] and ("vo_Sylas_SylasR_hit3D" .. SL.VO[src]) or (T.isChampion(e) and "vo_Sylas_SylasR_hit3D" or "vo_Sylas_SylasR_hit3DMonster"), 1)
end
function SL.release(T, startCd)   -- back to Hijack
    local s = SL.p(T)
    if not s.stolen then return end
    s.stolen = nil
    D.R = SL.HIJACK
    T.vfxStop(s.handFxR); s.handFxR = nil
    if startCd then T.startCd("R") end
end
function SL.stolenCast(T, ctx)   -- hooks.onCast: the stolen ultimate goes, and Hijack comes back on cooldown
    local s = SL.p(T)
    if ctx.key ~= "R" or not s.stolen or ctx.sp ~= s.stolen.sp then return end
    if s.stolen.adOnly then s.convert = T.frame() + T.frames(ctx.sp.cast or 0) + T.frames(SL.CONVERT) end
    T.play("sfx_Sylas_SylasR2_cast", 0.6)
    T.play("sfx_Sylas_SylasR2_self_cast", 0.5)
    T.vo("vo_Sylas_SylasR2_cast", 0.5)
    SL.release(T, false)   -- T.cast already set the cooldown: the stolen copy carries Hijack's
end
function SL.stolenTick(T)
    local s = SL.p(T)
    local st = s.stolen
    if not st then return end
    st.left = st.left - 1
    if st.left <= 0 then SL.release(T, true) end
end

local kit = T.define("sylas", {
    base = { hp = 600, hpLvl = 122, regen = 9, regenLvl = 0.9, ad = 61, adLvl = 3, armor = 29, armorLvl = 5.2, mr = 32, mrLvl = 2.55, ms = 340, range = 175, as = 0.645, asLvl = 0.035, windupOffset = 0 },
    mana = { 400, 70, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "sylas_idle", run = "sylas_run_fast", death = "sylas_death", runSpeed = 362.4,   -- the run clip's own speed (feet) x skin scale
        spawn = "sylas_respawn",   -- played in the recall arrival beam
        len = {
            sylas_attack1_into_idle = 0.9, sylas_attack2_into_idle = 0.87, sylas_attack_01 = 0.4, sylas_attack_01_end = 1.63,
            sylas_attack_01_to_runfast = 1.1, sylas_attack_02 = 0.4, sylas_attack_02_end = 1.63, sylas_attack_02_to_runfast = 1.53,
            sylas_attack_1_to_run = 1.03, sylas_attack_2_to_run = 2.03, sylas_attack_passive = 2.13, sylas_attack_passive_intro_default = 0.27,
            sylas_attack_passive_intro_passive = 0.27, sylas_attk1_into_walk = 1.2, sylas_channel = 1.03, sylas_close_attack_01_to_runfast = 1,
            sylas_close_attack_02_to_runfast = 1.4, sylas_closeattack_01 = 2.03, sylas_closeattack_02 = 2.03, sylas_crit = 3.37,
            sylas_dance_loop = 2.03, sylas_dance_windup = 7.37, sylas_death = 5.03, sylas_homeguard = 1.37,
            sylas_idle = 4.2, sylas_idle_in = 2.6, sylas_idle_to_run = 1.03, sylas_idle_var_1 = 5.37,
            sylas_into_runfast = 0.6, sylas_into_sp4channel = 0.43, sylas_into_sp4channelb = 0.43, sylas_into_walk_2 = 0.97,
            sylas_joke = 5.2, sylas_knockup = 1.03, sylas_laugh = 3.5, sylas_recall = 6.4,
            sylas_recall_end = 1.87, sylas_recall_into_fastrun = 1.53, sylas_recall_into_homeguard = 1.57, sylas_recall_into_walk = 1.57,
            sylas_recall_start = 0.43, sylas_recall_winddown = 3, sylas_respawn = 2.03, sylas_run = 1.03,
            sylas_run_fast = 1.03, sylas_sp4channel = 0.57, sylas_sp4channel_into_run = 1.03, sylas_sp4channelb = 0.57,
            sylas_spell1_cast = 0.47, sylas_spell1_to_idle = 1.2, sylas_spell1_to_run = 1.9, sylas_spell2 = 0.33,
            sylas_spell2_autoattack = 2.13, sylas_spell2_b = 0.5, sylas_spell2_c_to_idle = 1.73, sylas_spell2_c_to_run = 0.77,
            sylas_spell2_into_passive = 0.23, sylas_spell3 = 0.13, sylas_spell3_bdash = 0.6, sylas_spell3_bhit = 0.67,
            sylas_spell3_bhit_cast = 0.9, sylas_spell3_bhit_cast_toidle = 0.67, sylas_spell3_bhit_cast_torun = 0.6, sylas_spell3_bhit_close = 0.5,
            sylas_spell3_dash = 0.3, sylas_spell3_dash_into_run = 0.63, sylas_spell3_into_idle = 2, ["sylas_spell3_lookat_-180"] = 0.8,
            ["sylas_spell3_lookat_-90"] = 0.8, sylas_spell3_lookat_0 = 0.8, sylas_spell3_lookat_180 = 0.8, sylas_spell3_lookat_90 = 0.8,
            sylas_spell4_2_spell4_idle = 0.47, sylas_spell4_cast = 0.9, sylas_spell4_channelrun = 3.03, sylas_spell4_idle = 0.53,
            sylas_spell4_spinult_into_idle = 1.63, sylas_spell4_spinult_into_run = 1.23, sylas_spell4_to_run_idle = 0.07, sylas_taunt = 4.77,
        },
        impact = { sylas_attack_01 = 9, sylas_attack_02 = 9, sylas_attack_passive = 10, sylas_crit = 10 },   -- castFrame
    },
    attack = {
        anims = { "sylas_attack_01", "sylas_attack_02" }, crit = "sylas_crit",
        snd = { "sfx_Sylas_SylasBasicAttack", "sfx_Sylas_SylasBasicAttack2" },
        hit = "Sylas_BA_tar", critHit = "Sylas_BA_tar",
    },
    greet = "vo_Sylas_Move2DFirst",
    killVo = "vo_Sylas_Laugh3DGeneral",
    -- Petricite Burst: SL.charge (hooks.onCast), the whirl SL.whirl (hooks.onAutoHit)
    passive = {
        name = "Petricite Burst",
        dv = { AoE = 300, PassiveCharges = { 2, 3, 3, 3, 3, 3, 3 }, PassiveDuration = 4, CheatingThreshold = 25, PassiveAttackSpeed = 1.25, MonsterDamageMulti = 1.15 },
        calc = {
            PassiveDamage = function(T, v, c) return 1.3 * SL.AD() + 0.3 * T.ap() end,
            PassiveAoEDamage = function(T, v, c) return 0.4 * SL.AD() + 0.2 * T.ap() end,
        },
        text = function(T) local n = SL.p(T).charges; return n > 0 and tostring(n) or "" end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Chain Lash: SL.lash
    Q = {
        name = "Chain Lash", spell = "SylasQ",
        kind = "custom",
        cd = { 10, 10, 9, 8, 7, 6, 6 }, cost = 55, cast = 0.4, anim = "sylas_spell1_cast", range = 775, width = 70,
        snd = { cast = false, hit = false },
        dv = { BaseDamage = { 20, 40, 60, 80, 100, 120, 140 }, APRatio1 = 0.4, ExplosionBaseDamage = { 5, 60, 115, 170, 225, 280, 335 }, APRatio2 = 0.8, SlowAmount = { 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.4 }, MinionMod = 0.4, Q2AoE = 180, DetonationDelay = 0.6, SlowDuration = 1.5, MonsterMod = 1 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + v("APRatio1") * T.ap() end,
            SlowAmountCalc = function(T, v, c) return v("SlowAmount") end,
            ExplosionDamage = function(T, v, c) return v("ExplosionBaseDamage") + v("APRatio2") * T.ap() end,
        },
        pct = { SlowAmountCalc = true },
        dmg = { calc = "Damage", type = "magic" },
        fire = function(T, ctx) SL.lash(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Kingslayer: SL.kingslayer
    W = {
        name = "Kingslayer", spell = "SylasW",
        kind = "target",
        cd = { 12, 12, 10.5, 9, 7.5, 6, 5.25 }, cost = { 50, 60, 70, 80, 90, 100 }, cast = 0.15, anim = "sylas_spell2", range = 400,
        snd = { cast = false, hit = false },
        dv = { Damage = { 40, 75, 110, 145, 180, 215, 250 }, Healing = { 0, 20, 40, 60, 80, 100, 120 }, MaxHealingPercentAmp = 2, MaxExecuteThreshold = 0.4, DamageAPRatio = 0.6, HealMinAPRatio = 0.3, HealMinHPRatio = 0.05 },
        calc = {
            MinDamage = function(T, v, c) return v("Damage") + v("DamageAPRatio") * T.ap() end,
            MinHealing = function(T, v, c) return v("Healing") + v("HealMinAPRatio") * T.ap() + v("HealMinHPRatio") * T.bonusHp() end,
            MaxHealing = function(T, v, c) return (c("MinHealing")) * (v("MaxHealingPercentAmp")) end,
        },
        dmg = { calc = "MinDamage", type = "magic" },
        fire = function(T, ctx) SL.kingslayer(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Abscond / Abduct: SL.abscond, the recast SL.abduct
    E = {
        name = "Abscond / Abduct", spell = "SylasE",
        kind = "custom", cdAfter = true,
        cd = { 13, 13, 12, 11, 10, 9, 9 }, cost = 65, range = 400,
        snd = { cast = false, hit = false },
        dv = { PullDamage = { 30, 80, 130, 180, 230, 280, 330 }, KnockUpDuration = 0.5, APRatio = 0.8 },
        calc = {
            Damage = function(T, v, c) return v("PullDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "Damage", type = "magic" },
        fire = function(T, ctx) SL.abscond(T, ctx) end,
        recast = function(T, rc, player, aim) return SL.abduct(T, rc, player, aim) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hijack: SL.hijack / SL.steal; the stolen ultimate takes this slot (SL.stolenCast, SL.release)
    R = {
        name = "Hijack", spell = "SylasR",
        kind = "target", cdAfter = true,
        cd = { 80, 80, 55, 30, 10, 10, 10 }, cost = 75, cast = 0.25, anim = "sylas_spell4_cast", range = 950,
        snd = { cast = false, hit = false },
        dv = { EnemyCooldownPercent = 2, EnemyCooldownTooltip = 200, MinimumEnemyCooldown = 40, UltHoldDuration = 90 },
        calc = {
            PerTargetCooldown = function(T, v, c) return v("EnemyCooldownTooltip") end,
        },
        canCast = function(T, ctx) return ctx.target ~= nil and not ctx.target.isGrid and not SL.locked(T, ctx.target) end,
        fire = function(T, ctx) SL.hijack(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = {}; if SL.HIJACK then D.R = SL.HIJACK end end,
        onCast = function(T, ctx)
            SL.stolenCast(T, ctx)
            SL.charge(T)
        end,
        icon = function(T, k) local st = SL.p(T).stolen; if k == "R" and st then return "icon_r_" .. st.src end end,
        slotText = function(T, k) local st = SL.p(T).stolen; if k == "R" and st then return tostring(math.ceil(st.left / T.FPS)) end end,
        attackAnim = function(T, n, player, t)
            if SL.p(T).charges > 0 then
                T.play("sfx_Sylas_SylasPassiveAttack_OnCast", 0.6)
                return "sylas_attack_passive", "sfx_Sylas_SylasPassiveAttack"
            end
            T.play(n % 2 == 0 and "sfx_Sylas_SylasBasicAttack_OnCast" or "sfx_Sylas_SylasBasicAttack2_OnCast", 0.5)
            return n % 2 == 0 and "sylas_attack_01" or "sylas_attack_02", n % 2 == 0 and "sfx_Sylas_SylasBasicAttack" or "sfx_Sylas_SylasBasicAttack2"
        end,
        onAutoHit = function(T, player, t) SL.whirl(T, player, t) end,
        tick = function(T, player)
            SL.chargeTick(T)
            SL.stolenTick(T)
        end,
        newRoom = function(T, player) SL.p(T).locks = {} end,
    },
}) D = kit.def
SL.HIJACK = D.R
