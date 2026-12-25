-- Smolder. Numbers from ../reference/league/smolder (scripts/champ_info.py smolder), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...
-- the bins' buff counters are Dragon Practice stacks (SM.stacks)


local D

local SM = {}
SM.Q_SPEED = 1800                              -- SmolderQ's missile
SM.BLOW_TIME = 0.25                            -- SmolderQ2BlowbackMissile travel time
SM.W_SPEED, SM.W_W = 1400, 115                 -- the sneeze decelerates 2000 -> ~800; width 115
SM.E_SPEED = 2000                              -- SmolderEAttack
SM.R_SPEED, SM.R_W, SM.R_SWEET = 1700, 300, 125   -- SmolderRMomMissile / Sweetspot widths
SM.R_LEN = 4200

function SM.p(T) return T.state().p end
function SM.stacks(T) local K = T.state(); return K and K.p.stacks or 0 end
function SM.critMult(T, ratio) return 1 + ratio * T.crit() * T.critDamage() end
-- Dragon Practice: +1 a stack; crossing a Q tier plays its ceremony
function SM.stack(T, n)
    local p = SM.p(T)
    local before = p.stacks
    p.stacks = p.stacks + (n or 1)
    T.vfx("Smolder_Q_StackProc_Self", { model = true })
    local q = D.Q.dv
    for i, tier in ipairs({ q.StackTier1, q.StackTier2, q.StackTier3 }) do
        if before < tier and p.stacks >= tier then
            T.vfx("Smolder_Q_upgrade", { model = true })
            T.play("sfx_Smolder_SmolderQ_EvolveCeremony" .. i .. "_buffactivate", 0.9)
            T.vo("vo_Smolder_SmolderQUpgrade", 1)
            SM.horns(T, i)
        end
    end
end
function SM.horns(T, lvl)
    local p = SM.p(T)
    if p.hornFx then T.vfxStop(p.hornFx) end
    p.hornFx = T.vfx("Smolder_Idle_Lvl" .. lvl .. "Horns", { model = true, track = 1e6 })
end
function SM.tier(T)
    local s, q = SM.stacks(T), D.Q.dv
    return s >= q.StackTier3 and 3 or s >= q.StackTier2 and 2 or s >= q.StackTier1 and 1 or 0
end
-- an ability hit: damage, and a stack from a champion
function SM.abilityHit(T, player, e, phys, magic)
    local dealt = T.damage(player, e, phys, "physical", true)
    if magic and magic > 0 and T.validTarget(e) then dealt = dealt + T.damage(player, e, magic, "magic", true) end
    if T.isChampion(e) then SM.stack(T) end
    return dealt
end

-- Super Scorcher Breath landing on its target, then its tier effects
function SM.qLand(T, player, ctx, e)
    local sp, r = D.Q, ctx.rank
    local tier = SM.tier(T)
    local phys = T.calc(sp, "TotalDamage", r)
    local magic = T.calc(D.passive, "Passive_QDamageIncrease", 1)
    local function hit(t, mult)
        if t.isGrid or not T.validTarget(t) then return end
        SM.abilityHit(T, player, t, phys * mult, magic * mult)
        T.vfx("Smolder_Q_tar", { follow = t, height = T.midHeight(t) })
        if not T.validTarget(t) and not ctx.refunded then   -- League: a kill refunds ManaRestore once per cast
            ctx.refunded = true
            T.restoreMana(sp.dv.ManaRestore)
            SM.stack(T)
        end
    end
    T.play("sfx_Smolder_SmolderQ_OnHit", 0.9)
    local pos = e.Position
    hit(e, 1)
    if tier >= 1 then   -- everything around the target
        T.vfx("Smolder_Q_AoE_Lvl2", { pos = pos })
        T.play("sfx_Smolder_SmolderQ_aoe_hit", 0.7)
        for _, o in ipairs(T.enemiesNear(pos, T.lu(sp.dv.Tier1_ExplosionRadius))) do
            if GetPtrHash(o) ~= GetPtrHash(e) then hit(o, 1) end
        end
    end
    if tier >= 2 then   -- explosions beyond the target
        local n = math.floor(T.calc(sp, "Tier2_NumberOfBlowback", r))
        local dir = T.dirTo(player.Position, pos)
        local spread = sp.dv.Tier2_BlowbackSpreadAngle
        T.play("sfx_Smolder_SmolderQ_blowback_missilelaunch", 0.7)
        local p = SM.p(T)
        for i = 1, n do
            local ang = (i - (n + 1) / 2) * spread
            local to = Game():GetRoom():GetClampedPosition(pos + dir:Rotated(ang) * T.lu(sp.dv.Tier2_BlowbackDistance), 10)
            p.blow[#p.blow + 1] = { from = pos, to = to, t = 0, n = T.frames(SM.BLOW_TIME), ctx = ctx, skip = GetPtrHash(e),
                fx = T.vfx("Smolder_Q_Mis_Lvl3_Bounce", { pos = pos, dir = dir, height = 40, track = 1 }) }
        end
    end
    if tier >= 3 and T.validTarget(e) then   -- the burn, and the execute on champions
        local p = SM.p(T)
        p.burns[GetPtrHash(e)] = { e = e, left = T.frames(sp.dv.Tier3_DotLength), wait = 0,
            frac = T.calc(sp, "Tier3_Burn", r), fx = T.vfx("Smolder_Q_Burn", { follow = e, height = T.midHeight(e), track = sp.dv.Tier3_DotLength }) }
        T.play("sfx_Smolder_SmolderQ3Burn_OnBuffActivate", 0.7)
    end
end
function SM.blowTick(T, player, b)
    b.t = b.t + 1
    local pos = b.from + (b.to - b.from) * (b.t / b.n)
    T.moveVfx(b.fx, pos, T.dirTo(b.from, b.to))
    if b.t < b.n then return false end
    T.vfxStop(b.fx)
    local sp = D.Q
    T.vfx("Smolder_Q_Lvl3_Bounce_Tar", { pos = b.to })
    T.play("sfx_Smolder_SmolderQ_blowback_hit", 0.6)
    local mult = sp.dv.Tier2_BlowbackPercentageDamage / 100
    for _, e in ipairs(T.enemiesNear(b.to, T.lu(sp.dv.Tier2_BlowbackExplosionRadius))) do
        if not e.isGrid and T.validTarget(e) and GetPtrHash(e) ~= b.skip then
            SM.abilityHit(T, player, e, T.calc(sp, "TotalDamage", b.ctx.rank) * mult, T.calc(D.passive, "Passive_QDamageIncrease", 1) * mult)
        end
    end
    return true
end
-- Tier 3: Tier3_Burn max health true damage over Tier3_DotLength s (Tier3_MonsterCap off champions); a burning
-- champion under Tier3_ExecuteThreshold health dies
function SM.burnTick(T, player, b)
    local sp = D.Q
    if not T.validTarget(b.e) then T.vfxStop(b.fx); return true end
    b.left = b.left - 1
    b.wait = b.wait - 1
    if b.wait <= 0 then
        b.wait = T.frames(0.5)
        local ticks = sp.dv.Tier3_DotLength / 0.5
        T.maxHpDamage(player, b.e, b.frac / ticks, "true", sp.dv.Tier3_MonsterCap / ticks)
    end
    if T.isChampion(b.e) and T.validTarget(b.e) then
        local hp, max = T.leagueHp(b.e)
        if hp < max * T.calc(sp, "Tier3_ExecuteThreshold", 1) then
            T.vfx("Smolder_Q_Execute", { pos = b.e.Position })
            T.play("sfx_Smolder_SmolderQ3Burn_execute", 1)
            T.damage(player, b.e, hp + 1000, "true", true)
            T.vfxStop(b.fx)
            return true
        end
    end
    if b.left <= 0 then T.vfxStop(b.fx); return true end
    return false
end

-- Flap, Flap, Flap: a bolt at the lowest-health enemy within Range
function SM.eShot(T, player, f)
    local sp = D.E
    local best, low
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.Range))) do
        if not e.isGrid and T.validTarget(e) and (not low or e.HitPoints < low) then best, low = e, e.HitPoints end
    end
    if not best then return end
    T.play("sfx_Smolder_SmolderEAttack_OnMissileLaunch", 0.6)
    T.launch(f.ctx, { target = best, speed = SM.E_SPEED, height = 70, vfx = "Smolder_E_mis",
        onArrive = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            SM.abilityHit(T, player, e, T.calc(sp, "DamagePerHit", f.rank), T.calc(D.passive, "EBonusDamage", 1))
            T.vfx("Smolder_E_tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Smolder_SmolderEAttack_OnHit", 0.6)
        end })
end

-- MMOOOMMMM!: his mom flies in from behind him after MomSpawnDelay s, burning a line; its centre is the sweet spot
function SM.rTick(T, player, m)
    local sp = D.R
    if m.delay > 0 then
        m.delay = m.delay - 1
        if m.delay == 0 then
            m.fx = T.vfx("Smolder_R_mis", { pos = m.pos, dir = m.dir, height = 80, track = 4 })
            T.play("sfx_Smolder_SmolderR_MomMissile_falling", 0.8)
        end
        return false
    end
    local step = T.perFrame(SM.R_SPEED)
    for _, e in ipairs(T.inLine(m.pos, m.dir, step, T.lu(SM.R_W))) do
        local h = GetPtrHash(e)
        if not e.isGrid and not m.hits[h] and T.validTarget(e) then
            m.hits[h] = true
            local off = math.abs((e.Position - m.pos):Cross(m.dir))
            local sweet = off <= T.lu(SM.R_SWEET) + (e.Size or 10)
            T.damage(player, e, T.calc(sp, "TotalDamage", m.rank) * (sweet and sp.dv.SweetspotPercentageIncrease or 1), "physical", true)
            if T.isChampion(e) then SM.stack(T) end
            T.vfx("Smolder_R_tar", { follow = e, height = T.midHeight(e) })
            T.play(sweet and "sfx_Smolder_SmolderRMomMissileSweetSpot_OnHit" or "sfx_Smolder_SmolderR_MomMissile_OnHit_champion", 0.7)
            if sweet and T.validTarget(e) then T.slow(e, sp.dv.SlowAmount, sp.dv.SlowDuration) end
            if sweet then m.sweetHit = true end
        end
    end
    if not m.healed and player.Position:Distance(m.pos) <= T.lu(SM.R_W) then   -- she heals her son as she passes
        m.healed = true
        T.heal(player, T.calc(sp, "MomHealCalc", m.rank))
        T.vfx("Smolder_R_Heal", { model = true })
        T.play("sfx_Smolder_SmolderR_MomMissile_self_heal", 0.8)
    end
    m.pos = m.pos + m.dir * step
    m.left = m.left - step
    T.moveVfx(m.fx, m.pos, m.dir)
    local inRoom = Game():GetRoom():IsPositionInRoom(m.pos, 0)
    m.entered = m.entered or inRoom
    if m.left <= 0 or (m.entered and not inRoom) then   -- she starts behind him, maybe outside the room
        T.vfxStop(m.fx)
        T.vo(m.sweetHit and "vo_Smolder_SmolderRMomMissileSweetspot_hit3D" or "vo_Smolder_SmolderRMomMissileSweetspot_miss3D", 0.5)
        return true
    end
    return false
end

local kit = T.define("smolder", {
    base = { hp = 575, hpLvl = 100, regen = 3.75, regenLvl = 0.6, ad = 58, adLvl = 2.3, armor = 24, armorLvl = 4, mr = 33, mrLvl = 1.1, ms = 330, range = 550, as = 0.638, asLvl = 0.04, windupOffset = 0 },
    mana = { 300, 40, 1.7, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle2", run = "run_collar", death = "death2", runSpeed = 224,   -- the run clip's own speed (feet) x skin scale
        spawn = "winddown3",   -- played in the recall arrival beam
        len = {
            attack1_m_to_idle = 2.73, attack1_p_to_run = 2.8, attack2_m_to_idle = 2.73, attack2_p_to_run = 2.57,
            attack_h_1 = 0.27, attack_h_2 = 0.27, channel_loop = 1.9, channel_windup = 2.03,
            crit = 0.27, crit_to_idle = 2.37, crit_to_run = 1.67, dance_loop = 3.53,
            death2 = 4.53, idle2 = 2.43, idle_in2 = 3, idle_var2 = 12.6,
            joke3 = 4.73, knockup = 2.03, laugh_intro = 2.67, laugh_loop = 3.13,
            recall = 8.7, run_collar = 0.7, run_homeguard = 1.23, run_homeguard_torun = 1.67,
            spell1_attack2 = 0.33, spell1_attack2_to_idle = 2.77, spell1_attack2_to_run = 1.63, spell1_f = 0.33,
            spell1_f_to_idle = 2.47, spell1_f_to_run = 1.33, spell2_a = 0.37, spell2_a_to_idle = 1.33,
            spell2_a_to_run = 1.5, ["spell3_-180"] = 1.03, ["spell3_-90"] = 2.17, spell3_0 = 3.03,
            spell3_180 = 1.03, spell3_90 = 2.17, spell3_idle = 0.7, spell3_to_idle_a = 1.9,
            spell3_to_run_h = 2.77, spell4_a = 0.27, spell4_to_idle_b = 2.57, spell4_to_run_b = 2.87,
            stunned = 2.03, taunt_intro2 = 1.07, taunt_loop2 = 4.37, winddown3 = 4.43,
        },
        impact = { attack_h_1 = 7, attack_h_2 = 7, crit = 7 },   -- castFrame
    },
    attack = {
        anims = { "attack_h_1", "attack_h_2" }, crit = "crit",
        snd = { "sfx_Smolder_SmolderBasicAttack", "sfx_Smolder_SmolderBasicAttack2" },
        missile = { vfx = "Smolder_BA_mis", speed = 1600 },
        hit = "Smolder_BA_tar", critHit = "Smolder_BA_tar_crit",
    },
    greet = "vo_Smolder_FirstEncounter3DGeneral",
    killVo = "vo_Smolder_Kill3DGeneral",
    -- Dragon Practice: SM.stack (champion hits with abilities, kills with Q); the stacks show on Q's slot
    passive = {
        name = "Dragon Practice",
        dv = { QCritRatio = 1.4, QDamagePerStack = 0.25, WDamagePerStack = 0.55, EDamagePerStack = 0.08, EStacksPerAttackTooltip = 100 },
        calc = {
            Passive_QDamageIncrease = function(T, v, c) return SM.stacks(T) * v("QDamagePerStack") * SM.critMult(T, v("QCritRatio")) end,
            Passive_WDamageIncrease = function(T, v, c) return SM.stacks(T) * v("WDamagePerStack") end,
            EBonusDamage = function(T, v, c) return SM.stacks(T) * v("EDamagePerStack") * SM.critMult(T, 0.75) end,
            Stacks = function(T, v, c) return SM.stacks(T) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    Q = {
        name = "Super Scorcher Breath", spell = "SmolderQ",
        kind = "target",
        cd = { 5.5, 5.5, 5, 4.5, 4, 3.5, 3.5 }, cost = 25, cast = 0.25, anim = "spell1_f", range = 550,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Smolder_SmolderQ_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 50, 60, 70, 80, 90, 100, 110 }, ADRatio = 1.3, StackTier1 = 25, StackTier2 = 125, StackTier3 = 225, Tier1_ExplosionRadius = 285, Tier2_BlowbackDistance = 500, Tier2_BlowbackAmountBase = 2, Tier2_BlowbackExplosionRadius = 150, Tier2_BlowbackSpreadAngle = 15, Tier3_TrueDamagePercent = 0.01, Tier3_MonsterCap = 300, CritRatio = 0.75, LifestealMod = 0.5, Tier3_ExecuteThresholdStart = 6.5, Tier3_DotLength = 3, Tier2_BlowbackPercentageDamage = 50, minionmod = 1, Tier3_Burn_Stack_Mult = 5e-05, ManaRestore = 15 },
        calc = {
            TotalDamage = function(T, v, c) return (v("BaseDamage") + v("ADRatio") * T.bonusAd()) * SM.critMult(T, v("CritRatio")) end,
            QBonus = function(T, v, c) return T.calc(D.passive, "Passive_QDamageIncrease", 1) end,
            Tier2_NumberOfBlowback = function(T, v, c) return math.floor(v("Tier2_BlowbackAmountBase") + 0.008 * SM.stacks(T)) end,
            Tier3_ExecuteThreshold = function(T, v, c) return (v("Tier3_ExecuteThresholdStart")) * (0.01) end,
            Tier3_Burn = function(T, v, c) return 0.00025 * T.bonusAd() + v("Tier3_Burn_Stack_Mult") * SM.stacks(T) end,
        },
        pct = { Tier3_ExecuteThreshold = true, Tier3_Burn = true },
        fire = function(T, ctx)
            local player = ctx.player
            local tier = SM.tier(T)
            T.play("sfx_Smolder_SmolderQ_OnCast", 0.9)
            T.play("sfx_Smolder_SmolderQ_OnMissileLaunch", 0.7)
            T.launch(ctx, { target = ctx.target, speed = SM.Q_SPEED, height = 50,
                vfx = tier >= 2 and "Smolder_Q_Mis_Lvl3" or tier == 1 and "Smolder_Q_Mis_Lvl2" or "Smolder_Q_Mis_Lvl1",
                onArrive = function(T, c, e) SM.qLand(T, player, c, e) end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Achooo!: a sneeze through everything (1500, SM.W_SPEED); champions it hits explode in ExplosionRadius
    W = {
        name = "Achooo!", spell = "SmolderW",
        kind = "custom",
        cd = { 14, 14, 13, 12, 11, 10, 10 }, cost = { 50, 55, 60, 65, 70, 70 }, cast = 0.35, anim = "spell2_a", range = 1500, width = SM.W_W,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Smolder_SmolderW_cast3D",
        dv = { BaseDamage = { 50, 60, 70, 80, 90, 100, 110 }, HitADRatio = 0.6, ExplosionBaseDamage = { 0, 25, 50, 75, 100, 125, 150 }, ExplosionRadius = 385, SlowAmount = 0.35, SlowDuration = 1.5, ExplosionDamageMult = 1, ExplosionDamageMultihitPenalty = 0.75, MinionMod = 1 },
        calc = {
            InitialDamage = function(T, v, c) return v("BaseDamage") + v("HitADRatio") * T.bonusAd() end,
            ExplosionDamage = function(T, v, c) return v("ExplosionBaseDamage") + 0.5 * T.bonusAd() + 0.8 * T.ap() end,
            WBonus = function(T, v, c) return T.calc(D.passive, "Passive_WDamageIncrease", 1) end,
        },
        fire = function(T, ctx)
            local player, sp, r = ctx.player, ctx.sp, ctx.rank
            T.play("sfx_Smolder_SmolderW_OnCast", 0.9)
            T.play("sfx_Smolder_SmolderW_OnMissileLaunch", 0.8)
            T.vfx("Smolder_W_Cas", { model = true })
            T.launch(ctx, { dir = ctx.dir, range = 1500, speed = SM.W_SPEED, width = SM.W_W, pierce = true, height = 40, vfx = "Smolder_W_mis",
                spec = { onHit = function(T, c, e)
                    if e.isGrid or not T.validTarget(e) then return end
                    local champ = T.isChampion(e)
                    local pos = e.Position
                    SM.abilityHit(T, player, e, T.calc(sp, "InitialDamage", r), 0)
                    T.play(champ and "sfx_Smolder_SmolderW_hit_champ" or "sfx_Smolder_SmolderW_hit_minion", 0.7)
                    if T.validTarget(e) then T.slow(e, sp.dv.SlowAmount, sp.dv.SlowDuration) end
                    if not champ then T.vfx("Smolder_W_Tar_Minion", { follow = e, height = T.midHeight(e) }); return end
                    T.vfx("Smolder_W_AoE", { pos = pos })
                    T.vo("vo_Smolder_SmolderW_hit3D", 0.5)
                    local mult = c.boom and sp.dv.ExplosionDamageMultihitPenalty or sp.dv.ExplosionDamageMult
                    c.boom = true
                    for _, o in ipairs(T.enemiesNear(pos, T.lu(sp.dv.ExplosionRadius))) do
                        if not o.isGrid and T.validTarget(o) then
                            SM.abilityHit(T, player, o, T.calc(sp, "ExplosionDamage", r) * mult, T.calc(D.passive, "Passive_WDamageIncrease", 1) * mult)
                            T.vfx("Smolder_W_AoE_Tar", { follow = o, height = T.midHeight(o) })
                        end
                    end
                end } })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Flap, Flap, Flap: flies over terrain with MoveSpeed for Duration s, firing TotalNumberOfAttacks bolts (SM.eShot)
    E = {
        name = "Flap, Flap, Flap", spell = "SmolderE",
        kind = "self",
        cd = { 24, 24, 22, 20, 18, 16, 16 }, cost = 65, cast = 0, anim = "spell3_0",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Smolder_SmolderE_cast3D",
        dv = { Duration = 1.25, MoveSpeed = 0.75, NumOfAttacksBase = 5, BaseDamage = { 5, 10, 15, 20, 25, 30, 35 }, ADRatio = 0.3, Range = 700, NumAttackStackRatio = 0.01 },
        calc = {
            TotalNumberOfAttacks = function(T, v, c) return math.floor(v("NumOfAttacksBase") + v("NumAttackStackRatio") * SM.stacks(T)) end,
            DamagePerHit = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.totalAd() end,
            EBonus = function(T, v, c) return T.calc(D.passive, "EBonusDamage", 1) end,
        },
        fire = function(T, ctx)
            local sp, p = ctx.sp, SM.p(T)
            local n = T.calc(sp, "TotalNumberOfAttacks", ctx.rank)
            T.play("sfx_Smolder_SmolderE_OnCast", 0.9)
            T.play("sfx_Smolder_SmolderE_OnBuffActivate", 0.7)
            T.vfx("Smolder_E_Cas", { model = true })
            T.buff("FlapFlapFlap", { ms = sp.dv.MoveSpeed, seconds = sp.dv.Duration })
            p.fly = { ctx = ctx, rank = ctx.rank, left = T.frames(sp.dv.Duration), n = n, every = math.max(1, math.floor(T.frames(sp.dv.Duration) / n)),
                wait = 1, grid = ctx.player.GridCollisionClass }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    R = {
        name = "MMOOOMMMM!", spell = "SmolderR",
        kind = "custom",
        cd = { 120, 120, 110, 100, 100, 100, 100 }, cost = 100, cast = 0.75, castMove = 0.4, anim = "spell4_a", range = SM.R_LEN, width = SM.R_W,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Smolder_SmolderR_cast3D", voChance = 1,
        dv = { BaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, ADRatio = 1, MomDistBehindOffset = 600, SlowDuration = 2, SlowAmount = 0.4, MomSpawnDelay = 1, SweetspotPercentageIncrease = 1.5, MomHeal = { 25, 100, 175, 250, 325, 400, 475 }, SoundDistanceBehindSmolder = 100, SoundDistanceBehindSmolderSelfOnly = 1000, LingeringSimmerSoundAmount = 3, LingeringSimmerSoundOffset = 1500, MissileLandingSound = 500, VFXNorthAngleReplacement = 90, LingeringSimmerSoundDelay = 1, MinionMod = 0.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() + 1 * T.ap() end,
            TooltipOnly_TotalSweetspotDamage = function(T, v, c) return (c("TotalDamage")) * (v("SweetspotPercentageIncrease")) end,
            MomHealCalc = function(T, v, c) return v("MomHeal") + 0.75 * T.bonusAd() + 0.75 * T.ap() end,
        },
        fire = function(T, ctx)
            local player, sp, p = ctx.player, ctx.sp, SM.p(T)
            T.play("sfx_Smolder_SmolderR_OnCast", 0.9)
            T.play("sfx_Smolder_SmolderR_roar_self", 0.8)
            T.vfx("Smolder_R_Cas", { model = true })
            local start = player.Position - ctx.dir * T.lu(sp.dv.MomDistBehindOffset)
            T.vfx("Smolder_R_Mis_MomShadow", { pos = player.Position, dir = ctx.dir, track = sp.dv.MomSpawnDelay })
            T.play("sfx_Smolder_SmolderR_momshadow", 0.6)
            p.mom[#p.mom + 1] = { pos = start, dir = ctx.dir, left = T.lu(SM.R_LEN + sp.dv.MomDistBehindOffset), rank = ctx.rank,
                delay = T.frames(sp.dv.MomSpawnDelay), hits = {} }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "stacks" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { stacks = 0, blow = {}, burns = {}, mom = {} } end,
        slotText = function(T, key) if key == "Q" then local K = T.state(); return K and tostring(K.p.stacks) or nil end end,
        tick = function(T, player)
            local p = SM.p(T)
            if not p.hornFx then SM.horns(T, SM.tier(T)) end
            for i = #p.blow, 1, -1 do if SM.blowTick(T, player, p.blow[i]) then table.remove(p.blow, i) end end
            for h, b in pairs(p.burns) do if SM.burnTick(T, player, b) then p.burns[h] = nil end end
            for i = #p.mom, 1, -1 do if SM.rTick(T, player, p.mom[i]) then table.remove(p.mom, i) end end
            local f = p.fly
            if f then
                player.GridCollisionClass = EntityGridCollisionClass.GRIDCOLL_WALLS   -- over rocks and pits
                f.left = f.left - 1
                f.wait = f.wait - 1
                if f.wait <= 0 and f.n > 0 then
                    f.wait, f.n = f.every, f.n - 1
                    SM.eShot(T, player, f)
                end
                if T.frame() % 12 == 0 then T.play("sfx_Smolder_SmolderE_wingflap", 0.4) end
                if f.left <= 0 then
                    p.fly = nil
                    player.GridCollisionClass = T.S.groundColl(player, f.grid or EntityGridCollisionClass.GRIDCOLL_GROUND)
                    local room = Game():GetRoom()
                    if room:GetGridCollisionAtPos(player.Position) ~= GridCollisionClass.COLLISION_NONE then
                        player.Position = room:FindFreeTilePosition(player.Position, 0)
                    end
                    T.vfx("Smolder_E_End", { model = true })
                    T.play("sfx_Smolder_SmolderE_OnBuffDeactivate", 0.6)
                end
            end
        end,
        locomotion = function(T, moving) local K = T.state(); if K and K.p.fly then return "spell3_0", 330 * 1.75 end end,
    },
}) D = kit.def
