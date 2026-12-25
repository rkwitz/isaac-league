-- Gangplank. Numbers from ../reference/league/gangplank (scripts/champ_info.py gangplank), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

-- Powder Kegs: attackable things on the floor (hooks.clickTarget hands them to the attack code as isGrid-style
-- targets). 3 health, losing one every BarrelDecayTime s down to 1; each of his attacks or Parrrley takes one.
-- At 0 the keg blows up with the hit's damage, chaining to kegs whose blasts overlap.
local GP = {}
GP.BLAST = 325   -- the bin's castRadius (the wiki now lists 345)

function GP.keg(pos)
    local k = { pos = pos, hp = 3, isKeg = true }
    local t = { isGrid = true, keg = k, Position = pos, Size = 18, MaxHitPoints = 1, HitPoints = 1, Velocity = Vector(0, 0), Type = -1 }
    function t:Exists() return k.alive == true end
    function t:IsDead() return not k.alive end
    function t:IsVulnerableEnemy() return true end
    function t:IsBoss() return false end
    function t:TakeDamage() end   -- GP.hit does a keg's damage
    k.t, k.alive = t, true
    return k
end

-- a hit from his attack (or Parrrley, q = true) for `dmg` League damage
function GP.hit(player, k, dmg, crit, q)
    if not k.alive then return end
    k.hp = k.hp - 1
    T.vfx("Gangplank_E_Smoke", { pos = k.pos })
    if k.hp <= 0 then GP.explode(player, k, { dmg = dmg, crit = crit, q = q, hit = {} }) end
end

function GP.explode(player, k, blast)
    if not k.alive then return end
    k.alive = false
    local p = T.state().p
    for i = #p.kegs, 1, -1 do if p.kegs[i] == k then table.remove(p.kegs, i) end end
    for _, f in ipairs(k.fx or {}) do T.vfxStop(f) end
    T.vfx(blast.crit and "Gangplank_E_Explosion_Crit" or "Gangplank_E_Explosion", { pos = k.pos })
    T.vfx("Gangplank_E_Detonate", { pos = k.pos })
    T.play("sfx_Gangplank_GangplankEBarrelExplosionSound_OnBuffCast", 1)
    local sp, r = D.E, math.max(1, T.rank("E"))
    for _, e in ipairs(T.enemiesNear(k.pos, T.lu(GP.BLAST))) do
        local h = GetPtrHash(e)
        if not blast.hit[h] then
            blast.hit[h] = true
            local dmg = blast.dmg + (T.isChampion(e) and T.val(sp.dv.BonusDamageToChampions, r) or 0)
            local wasAlive = not e:IsDead()
            T.damage(player, e, dmg, "physical")
            T.slow(e, T.val(sp.dv.BarrelSlow, r) / 100, sp.dv.DebuffDuration)
            if blast.q and wasAlive and (e:IsDead() or e.HitPoints <= 0) then GP.plunder(e) end
        end
    end
    -- Trial by Fire comes back, with its move speed
    p.pCd = 0
    GP.haste()
    -- kegs whose blasts overlap go off a moment later
    for _, o in ipairs(p.kegs) do
        if o.alive and not o.chained and o.pos:Distance(k.pos) <= T.lu(2 * GP.BLAST) then
            o.chained = true
            T.vfx("Gangplank_E_Link", { pos = k.pos, dir = (o.pos - k.pos):Normalized() })
            p.later[#p.later + 1] = { f = T.frame() + T.frames(D.E.dv.ChainDelay), fn = function() GP.explode(player, o, blast) end }
        end
    end
end

-- Parrrley's kill: gold and Silver Serpents; every 500 Serpents buys the next Cannon Barrage upgrade
function GP.plunder(e)
    local p = T.state().p
    local r = math.max(1, T.rank("Q"))
    T.addGold(T.val(D.Q.dv.GoldProc, r), e.Position)
    T.vfx("Gangplank_Q_Gold", { pos = e.Position })
    p.serpents = p.serpents + T.val(D.Q.dv.SSProc, r)
    local order = { "fire", "daughter", "morale" }
    while p.serpents >= D.Q.dv.PlunderThreshold and #p.upgrades < 3 do
        p.serpents = p.serpents - D.Q.dv.PlunderThreshold
        local u = order[#p.upgrades + 1]
        p.upgrades[#p.upgrades + 1] = u
        p.has[u] = true
        T.play("sfx_Gangplank_GangplankBilgewaterToken_buffcast", 0.9)
        T.vo(u == "fire" and "vo_Gangplank_GangplankRUpgradeOne" or u == "daughter" and "vo_Gangplank_GangplankRUpgradeTwo" or "vo_Gangplank_GangplankRUpgradeThree", 1)
    end
end

function GP.haste()
    T.buff("TrialByFire", { ms = T.calc(D.passive, "MoveSpeed", 1), seconds = D.passive.dv.MoveSpeedDuration })
    T.vfx("Gangplank_P_Speed", { model = true, track = D.passive.dv.MoveSpeedDuration })
end

local kit = T.define("gangplank", {
    base = { hp = 630, hpLvl = 114, regen = 6, regenLvl = 0.6, ad = 64, adLvl = 4.2, armor = 31, armorLvl = 4.7, mr = 32, mrLvl = 2.05, ms = 345, range = 125, as = 0.658, asLvl = 0.032, windupOffset = 0 },
    mana = { 280, 60, 1.6, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "gangplank_idle1", run = "gangplank_run", death = "gangplank_death", runSpeed = 408.4,   -- the run clip's own speed (feet) x skin scale
        spawn = "gangplank_recall_winddown",   -- played in the recall arrival beam
        len = {
            gangplank_attack1 = 2.17, gangplank_attack2 = 2.17, gangplank_channel_in = 1.47, gangplank_channel_loop = 1.03,
            gangplank_channel_wndup = 1.07, gangplank_crit = 2.17, gangplank_dance = 1.83, gangplank_death = 3.27,
            gangplank_idle1 = 3.33, gangplank_idlein = 8.3, gangplank_joke_in = 4.03, gangplank_joke_loop = 1.37,
            gangplank_laugh = 4.03, gangplank_passive_attack = 2.17, gangplank_recall = 8.7, gangplank_recall_winddown = 1.87,
            gangplank_run = 1.1, gangplank_run_haste = 2.03, gangplank_runin = 1.2, gangplank_runin2 = 1.2,
            gangplank_spell1 = 1.37, gangplank_spell1_alt1 = 1.37, gangplank_spell1_alt2 = 1.37, gangplank_spell2 = 0.7,
            gangplank_spell2_idle_tra = 0.7, gangplank_spell3 = 0.7, gangplank_spell4 = 0.53, gangplank_taunt = 4.87,
        },
        impact = { gangplank_attack1 = 8.71, gangplank_crit = 8.71 },   -- castFrame
    },
    attack = {
        anims = { "gangplank_attack1", "gangplank_attack2" }, crit = "gangplank_crit",
        snd = { "sfx_Gangplank_GangplankBasicAttack" },
        hit = "Gangplank_BA_tar", critHit = "Gangplank_BA_Tar_Crit",
    },
    greet = "vo_Gangplank_Move2DFirst",
    killVo = "vo_Gangplank_Laugh3DGeneral",
    -- Trial by Fire: every 15 s his next attack on an enemy burns it for TotalDamage true over 2.5 s (every 0.25 s)
    -- and gives him MoveSpeed for 2 s. A keg going off brings it straight back, with the move speed.
    passive = {
        name = "Trial by Fire",
        dv = { Cooldown = 15, MoveSpeedDuration = 2, DoTDuration = 2.5, TurretDamageMult = 0.5, ADRatio = 1, TickSeconds = 0.25 },
        calc = {
            TotalDamage = function(T, v, c) return T.byLevel(50, 250) + v("ADRatio") * T.bonusAd() end,
            MoveSpeed = function(T, v, c) return T.byLevel(0.15, 0.3) end,
        },
        pct = { MoveSpeed = true },
        cd = function(T) return T.state().p.pCd or 0 end,
        cdTotal = function(T) return T.frames(D.passive.dv.Cooldown) end,
        ready = function(T) return (T.state().p.pCd or 1) <= 0 end,
        text = function(T) local p = T.state().p; return p.serpents and tostring(p.serpents) or "" end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Parrrley: a shot (2600) at an enemy or keg within 625 for ShotDamage physical, critting like an attack; a kill
    -- (also by a keg it set off) plunders GoldProc gold and SSProc Silver Serpents (GP.plunder)
    Q = {
        name = "Parrrley", spell = "GangplankQWrapper",
        kind = "circle",   -- aimed at whatever is under the cursor: an enemy, or one of his kegs
        cd = 4.5, cost = { 50, 45, 40, 35, 30, 30 }, cast = 0.25, anim = "gangplank_spell1", range = 625, radius = 40, speed = 2600,
        dv = { SpellDamage = { -20, 10, 40, 70, 100, 130, 160 }, ADRatio = 1, CritDamageMod = 1, GoldProc = { 2, 3, 4, 5, 6, 7, 8 }, SSProc = { 3, 4, 5, 6, 7, 8, 9 }, PlunderThreshold = 500 },
        calc = {
            ShotDamage = function(T, v, c) return v("SpellDamage") + v("ADRatio") * T.totalAd() end,
            ShotCrit = function(T, v, c) return (c("ShotDamage")) * ((1 + (v("CritDamageMod")) * ((1 * (1 + T.critDamage()) + -1)))) end,
            Serpents = function(T, v, c) local K = T.state(); return K and K.p.serpents or 0 end,
        },
        snd = { cast = false, mis = false, hit = false },
        canCast = function(T, ctx)
            local p, player = T.state().p, ctx.player
            local best, bd
            for _, k in ipairs(p.kegs) do
                local d = k.pos:Distance(ctx.aim)
                if d <= T.lu(120) and k.pos:Distance(player.Position) <= T.lu(ctx.sp.range) + 20 and (not bd or d < bd) then best, bd = k.t, d end
            end
            ctx.target = best or T.targetAt(player, ctx.aim, ctx.sp.range)
            return ctx.target ~= nil
        end,
        fire = function(T, ctx)
            local sp, player, r = ctx.sp, ctx.player, ctx.rank
            local crit = math.random() < T.crit()
            local dmg = T.calc(sp, crit and "ShotCrit" or "ShotDamage", r)
            local sfx = crit and "sfx_Gangplank_GangplankQProceedCrit" or "sfx_Gangplank_GangplankQProceed"
            T.play(sfx .. "_OnCast", 0.9)
            T.play(sfx .. "_OnMissileLaunch", 0.8)
            T.vo(crit and "vo_Gangplank_GangplankQProceedCrit_cast3D" or "vo_Gangplank_GangplankQProceed_cast3D", 0.5)
            T.vfx("Gangplank_Q_Cas", { model = true })
            T.launch(ctx, { target = ctx.target, speed = sp.speed, vfx = crit and "Gangplank_Q_Mis_Crit" or "Gangplank_Q_Mis", height = 80,
                onArrive = function(T, c, e)
                    T.play(sfx .. "_OnHit", 0.9)
                    if e.keg then GP.hit(player, e.keg, dmg, crit, true); return end
                    T.vfx(crit and "Gangplank_Q_Tar_Crit" or "Gangplank_Q_Tar", { follow = e, height = T.midHeight(e) })
                    local alive = not e:IsDead()
                    T.damage(player, e, dmg, "physical")
                    if alive and (e:IsDead() or e.HitPoints <= 0) then GP.plunder(e) end
                end })
        end,
        -- (League's tooltip here is a game-mode stringtable switch; this one says what the kit does)
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Remove Scurvy: heals BaseHealth plus PercentHeal% of missing health (the cleanse has no Isaac crowd control to
    -- lift from him)
    W = {
        name = "Remove Scurvy", spell = "GangplankW",
        kind = "self",
        cd = { 24, 22, 20, 18, 16, 14, 14 }, cost = { 60, 70, 80, 90, 100, 110 }, cast = 0.25, anim = "gangplank_spell2",
        dv = { BaseHeal = { 20, 45, 70, 95, 120, 145, 170 }, PercentHeal = 13 },
        calc = {
            BaseHealth = function(T, v, c) return v("BaseHeal") + 0.9 * T.ap() end,
        },
        snd = { cast = "sfx_Gangplank_GangplankW_OnCast", mis = false, hit = false },
        vo = "vo_Gangplank_GangplankW_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local missing = T.maxHp() - T.H.hp
            T.heal(player, T.calc(sp, "BaseHealth", ctx.rank) + sp.dv.PercentHeal / 100 * missing)
            T.vfx("Gangplank_W_Citrus", { model = true })
            T.vfx("Gangplank_W_Heal", { model = true })
            T.play("sfx_Gangplank_GangplankW_foley", 0.7)
            T.play("sfx_Gangplank_GangplankWAudioCleanse_OnBuffCast", 0.6)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Powder Keg: ammo (MaxBarrels, one back every AmmoRechargeTime s, 0.5 s between kegs); a keg within 1000 that
    -- lasts 25 s (GP.keg). Blasts (325) slow BarrelSlow% for 2 s, champions take BonusDamageToChampions more.
    -- (Its 40% armor penetration has no armor to pierce on Isaac's monsters.)
    E = {
        name = "Powder Keg", spell = "GangplankE",
        kind = "circle",
        cd = 0.5, cast = 0.25, anim = "gangplank_spell3", range = 1000, radius = 325,
        charges = { 3, 3, 3, 4, 4, 5, 5 }, chargeCd = "AmmoRechargeTime",
        dv = { BarrelSlow = { 30, 40, 50, 60, 70, 80, 90 }, MaxBarrels = { 3, 3, 3, 4, 4, 5, 5 }, DebuffDuration = 2, BonusDamageToChampions = { 55, 75, 95, 115, 135, 155, 175 }, BarrelDuration = 25, BarrelBaseDecay = 2, CooldownBetweenBarrels = 0.5, BarrelArmorPenetration = 40, AmmoRechargeTime = { 17, 17, 16, 15, 14, 13, 12 }, ChainDelay = 0.33 },
        calc = {
            FinalSlowAmount = function(T, v, c) return v("BarrelSlow") end,
            AmmoRechargeTime = function(T, v, c) return v("AmmoRechargeTime") end,
            BarrelDecayTime = function(T, v, c) return T.breakpoints(2, 0, { { 7, 0, -1 }, { 13, 0, -0.5 } }) end,
        },
        snd = { cast = "sfx_Gangplank_GangplankE_OnCast", mis = false, hit = false },
        vo = "vo_Gangplank_GangplankE_cast3D",
        fire = function(T, ctx)
            local p, sp = T.state().p, ctx.sp
            local pos = Game():GetRoom():GetClampedPosition(ctx.point, 10)
            local k = GP.keg(pos)
            local life = sp.dv.BarrelDuration
            k.expire = T.frame() + T.frames(life)
            k.decay = T.frames(T.calc(sp, "BarrelDecayTime", ctx.rank))
            k.nextDecay = k.decay
            k.fx = { T.vfx("Gangplank_idle_barrel_01", { pos = pos, track = life }), T.vfx("Gangplank_E_AoE_Green", { pos = pos, track = life }) }
            p.kegs[#p.kegs + 1] = k
            T.play("sfx_Gangplank_GangplankEBarrelLife_OnBuffCast", 0.6)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Cannon Barrage: anywhere in the room, 525; after 0.5 s a cluster of 3 waves (0.25 s apart) every 2 s, 12 waves in
    -- all, each OneWaveDamage magic to everything in it and a 30% slow for 0.5 s. Upgrades from Silver Serpents: Fire
    -- at Will (18 waves, a cluster every 1.33 s), Death's Daughter (a 170-radius center shot after the first cluster:
    -- DeathsDaughterDamage true, 75% slow 1 s), Raise Morale (40% move speed for 2 s while he stands in it).
    R = {
        name = "Cannon Barrage", spell = "GangplankR",
        kind = "circle",
        cd = { 160, 160, 140, 120, 120, 120, 120 }, cost = 100, cast = 0.25, anim = "gangplank_spell4", range = 30000, radius = 525,
        dv = { DamagePerWave = { 10, 40, 70, 100, 130, 160, 190 }, DeathsDaughterBaseDamage = { 30, 120, 210, 300, 390, 480, 570 }, RaiseMoraleHaste = 40, ZoneDuration = 8, CannonDelay = 0.5, CannonInterval = 2, SlowPercent = 30, SlowDuration = 0.5, DeathsDaughterSlow = 75, DeathsDaughterSlowDuration = 1, RaiseMoraleHasteDuration = 2, TotalWavesTooltip = 12, WaveGap = 0.25, FireAtWillWaves = 18, FireAtWillInterval = 1.33, DaughterRadius = 170 },
        calc = {
            OneWaveDamage = function(T, v, c) return v("DamagePerWave") + 0.1 * T.ap() end,
            DeathsDaughterDamage = function(T, v, c) return v("DeathsDaughterBaseDamage") + 0.3 * T.ap() end,
            TotalDamageTooltip = function(T, v, c) return (c("OneWaveDamage")) * (v("TotalWavesTooltip")) end,
        },
        snd = { cast = "sfx_Gangplank_GangplankR_OnCast", mis = false, hit = false },
        vo = "vo_Gangplank_GangplankR_cast3D",
        fire = function(T, ctx)
            local sp, player, r, p = ctx.sp, ctx.player, ctx.rank, T.state().p
            local pos = ctx.point
            local fire = p.has.fire
            local waves = fire and sp.dv.FireAtWillWaves or sp.dv.TotalWavesTooltip
            local every = fire and sp.dv.FireAtWillInterval or sp.dv.CannonInterval
            local secs = sp.dv.CannonDelay + (waves / 3 - 1) * every + 2 * sp.dv.WaveGap + 0.2
            T.vfx("Gangplank_R_Cas", { model = true })
            T.vfx("Gangplank_R_AoE_Red", { pos = pos, track = secs })
            if p.has.morale then T.vfx("Gangplank_R_Speed_Zone", { pos = pos, track = secs }) end
            T.play("sfx_Gangplank_GangplankR_distantshots", 0.8)
            local radius = T.lu(sp.radius)
            local function wave()
                for i = 1, 4 do
                    local a, d = math.random() * 2 * math.pi, math.sqrt(math.random()) * radius
                    T.vfx("GangPlank_R_tar", { pos = pos + Vector(math.cos(a), math.sin(a)) * d })
                end
                T.play("sfx_Gangplank_GangplankR_bomb_hit", 0.6)
                for _, e in ipairs(T.enemiesNear(pos, radius)) do
                    T.damage(player, e, T.calc(sp, "OneWaveDamage", r), "magic")
                    T.slow(e, sp.dv.SlowPercent / 100, sp.dv.SlowDuration)
                end
            end
            local t0 = T.frame() + T.frames(sp.dv.CannonDelay)
            for c = 0, waves / 3 - 1 do
                for w = 0, 2 do p.later[#p.later + 1] = { f = t0 + T.frames(c * every + w * sp.dv.WaveGap), fn = wave } end
            end
            if p.has.daughter then
                T.vfx("Gangplank_R_Point_Large", { pos = pos, track = 2 * sp.dv.WaveGap + 0.5 })
                p.later[#p.later + 1] = { f = t0 + T.frames(2 * sp.dv.WaveGap + 0.5), fn = function()
                    T.vfx("Gangplank_R_Tar_Large", { pos = pos })
                    T.play("sfx_Gangplank_GangplankR_bigshot", 1)
                    for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.dv.DaughterRadius))) do
                        T.damage(player, e, T.calc(sp, "DeathsDaughterDamage", r), "true")
                        T.slow(e, sp.dv.DeathsDaughterSlow / 100, sp.dv.DeathsDaughterSlowDuration)
                    end
                end }
            end
            p.barrage = { pos = pos, untilF = T.frame() + T.frames(secs) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "serpents", "upgrades", "has" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { kegs = {}, later = {}, pCd = 0, serpents = 0, upgrades = {}, has = {} } end,
        clickTarget = function(_, pos)
            local p = T.state() and T.state().p
            if not (p and p.kegs) then return nil end
            for _, k in ipairs(p.kegs) do
                if k.alive and k.pos:Distance(pos) <= 40 then return k.t end
            end
        end,
        attackAnim = function(T, n, player, t)
            if t and not t.isGrid and (T.state().p.pCd or 1) <= 0 then return "gangplank_passive_attack", "sfx_Gangplank_GangplankBasicAttack" end
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            local p = T.state().p
            if t.keg then GP.hit(player, t.keg, dealt or 0, crit, false); return end
            if t.isGrid or p.pCd > 0 then return end
            p.pCd = T.frames(D.passive.dv.Cooldown)
            local dv = D.passive.dv
            local n = dv.DoTDuration / dv.TickSeconds
            p.burns[#p.burns + 1] = { e = t, n = n, per = T.calc(D.passive, "TotalDamage", 1) / n, t = 0,
                fx = T.vfx("Gangplank_P_Burn", { follow = t, height = T.midHeight(t), track = dv.DoTDuration }) }
            T.vfx("Gangplank_P_Tar", { follow = t, height = T.midHeight(t) })
            T.play("sfx_Gangplank_GangplankPassiveAttack_OnBuffCast", 0.8)
            T.play("sfx_Gangplank_GangplankPassiveAttackDoT_OnBuffCast", 0.6)
            GP.haste()
        end,
        tick = function(T, player)
            local p = T.state().p
            p.burns = p.burns or {}
            if p.pCd > 0 then
                p.pCd = p.pCd - 1
                if p.pCd == 0 then T.vfx("Gangplank_P_Buf", { model = true, track = 1 }) end
            end
            local now = T.frame()
            for i = #p.later, 1, -1 do
                local l = p.later[i]
                if now >= l.f then table.remove(p.later, i); l.fn() end
            end
            for i = #p.burns, 1, -1 do
                local b = p.burns[i]
                if not T.validTarget(b.e) or b.n <= 0 then T.vfxStop(b.fx); table.remove(p.burns, i)
                else
                    b.t = b.t - 1
                    if b.t <= 0 then b.t = T.frames(D.passive.dv.TickSeconds); b.n = b.n - 1; T.damage(player, b.e, b.per, "true") end
                end
            end
            local decayRank = math.max(1, T.rank("E"))
            for i = #p.kegs, 1, -1 do
                local k = p.kegs[i]
                if now >= k.expire then
                    k.alive = false
                    for _, f in ipairs(k.fx) do T.vfxStop(f) end
                    table.remove(p.kegs, i)
                    T.play("sfx_Gangplank_GangplankEBarrelDecaySound_OnBuffCast", 0.5)
                elseif k.hp > 1 then
                    k.nextDecay = k.nextDecay - 1
                    if k.nextDecay <= 0 then
                        k.hp = k.hp - 1
                        k.nextDecay = T.frames(T.calc(D.E, "BarrelDecayTime", decayRank))
                        T.vfx("Gangplank_E_Timer" .. (k.hp + 1), { pos = k.pos })
                    end
                end
            end
            local b = p.barrage
            if b then
                if now > b.untilF then p.barrage = nil
                elseif p.has.morale and player.Position:Distance(b.pos) <= T.lu(D.R.radius) and not T.hasBuff("RaiseMorale") then
                    T.buff("RaiseMorale", { ms = D.R.dv.RaiseMoraleHaste / 100, seconds = D.R.dv.RaiseMoraleHasteDuration })
                    T.vfx("Gangplank_R_Speed_Buf", { model = true, track = D.R.dv.RaiseMoraleHasteDuration })
                    T.play("sfx_Gangplank_GangplankRZoneSpeed_buffactivate", 0.6)
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, k in ipairs(p.kegs) do k.alive = false end
            p.kegs, p.later, p.burns, p.barrage = {}, {}, {}, nil
        end,
    },
}) D = kit.def
