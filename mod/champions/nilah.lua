-- Nilah. Numbers from ../reference/league/nilah (scripts/champ_info.py nilah), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local NI = {}
NI.Q_RANGE, NI.Q_W = 600, 75                            -- NilahQ CastRange; wiki: 150 wide
NI.CONE = 50                                            -- the empowered attacks' cone, degrees (the wiki gives no angle)
NI.EQ_SPEED, NI.EQ_W = 2400, 125                        -- NilahEQMis
NI.R_RADIUS, NI.R_TICK, NI.R_TICKS = 450, 0.25, 4       -- wiki: 450, every 0.25 s over 1 s
NI.R_PULL, NI.R_SLOW_SECS = 250, 3                      -- wiki: pulled 250 toward her; 10% slow for 3 s
NI.Q_SHIELD_SECS = 4                                    -- Formless Blade's overheal shield (ShieldDuration)

-- her own healing, overheal becoming a shield for secs; Joy Unending's bonuses (League: from allies' heals and shields)
-- apply to her own here, having no allies
function NI.heal(T, player, amt, secs)
    if amt <= 0 then return end
    local pv = D.passive
    amt = amt * (1 + pv.dv.HealingIncrease)
    local missing = math.max(0, T.maxHp() - T.H.hp)
    local healed = math.min(missing, amt)
    if healed > 0 then T.heal(player, healed) end
    local over = amt - healed
    local p = T.state().p
    if over > 0 then
        T.shield(over * (1 + pv.dv.ShieldIncrease), secs)
        if not p.pShFx then
            p.pShFx = T.vfx("Nilah_P_shieldeffect", { model = true, track = secs })
            p.pShLeft = T.frames(secs)
            T.play("sfx_Nilah_NilahPShield_oba", 0.6)
        end
    elseif healed > 0 then
        T.vfx("Nilah_P_healeffect", { model = true })
        T.play("sfx_Nilah_NilahPHeal_hit", 0.5)
    end
end

-- Formless Blade's line: DamageCalc to everything in it; a hit empowers her for BuffDuration s
function NI.qLine(T, player, ctx, from, dir, len, width, vfxKey)
    local sp = D.Q
    local any = false
    T.vfx(vfxKey, { pos = from, dir = dir })
    for _, e in ipairs(T.inLine(from, dir, T.lu(len), T.lu(width))) do
        if not e.isGrid and T.validTarget(e) then
            any = true
            local dealt = T.damage(player, e, T.calc(sp, "DamageCalc", ctx.rank), "physical", true)
            T.vfx("Nilah_Q_hit_tar", { follow = e, height = T.midHeight(e) })
            NI.lifesteal(T, player, e, dealt)
        end
    end
    if any then
        T.play("sfx_Nilah_NilahQ_hit", 0.8)
        NI.empower(T, ctx.rank)
    end
    return any
end
function NI.empower(T, rank)
    local p, sp = T.state().p, D.Q
    if p.qFx then T.vfxStop(p.qFx) end
    p.qBuff = T.frames(sp.dv.BuffDuration)
    T.buff("FormlessBlade", { as = T.calc(sp, "BonusAttackSpeedCalc", rank) / 100, seconds = sp.dv.BuffDuration })
    p.qFx = T.vfx("Nilah_E_Buff_R_Hand", { model = true, track = sp.dv.BuffDuration })
end
-- Formless Blade's passive: hits on champions heal CritLifesteal of the damage
function NI.lifesteal(T, player, e, dealt)
    if T.rank("Q") <= 0 or not T.isChampion(e) then return end
    local amt = (dealt or 0) * T.calc(D.Q, "CritLifesteal", T.rank("Q"))
    NI.heal(T, player, amt, NI.Q_SHIELD_SECS)
end

-- Apotheosis: a tick every R_TICK s in R_RADIUS, then DamageCalc and a pull; heals ChampHealingPercent of the damage
-- to champions (OtherHealingPercent off them), overheal a shield for Duration s
function NI.rHit(T, player, e, amt, rank)
    local sp = D.R
    local dealt = T.damage(player, e, amt, "physical", true) or 0
    local champ = T.isChampion(e)
    local pct = champ and (T.calc(sp, "ChampHealingPercent", rank) + T.calc(D.Q, "CritLifesteal", math.max(1, T.rank("Q")))) or sp.dv.OtherHealingPercent
    NI.heal(T, player, dealt * pct, sp.dv.Duration)
    if T.validTarget(e) then T.slow(e, -sp.dv.Microslow, NI.R_SLOW_SECS) end
    return dealt
end
function NI.rTick(T, player, r)
    local sp = D.R
    r.wait = r.wait - 1
    if r.wait > 0 then return false end
    r.wait = T.frames(NI.R_TICK)
    r.n = r.n + 1
    local burst = r.n > NI.R_TICKS
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(NI.R_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            NI.rHit(T, player, e, T.calc(sp, burst and "DamageCalc" or "DamagePerTickCalc", r.rank), r.rank)
            T.vfx(burst and "Nilah_R_explo_tar" or "Nilah_R_hits", { follow = e, height = T.midHeight(e) })
            if burst and T.validTarget(e) then
                T.pull(e, player.Position, NI.R_PULL)
                T.play("sfx_Nilah_NilahRPull_hit", 0.7)
            end
        end
    end
    if burst then
        T.vfx("Nilah_R_full_explo", { pos = player.Position })
        T.play("sfx_Nilah_NilahR_hit", 0.9)
        return true
    end
    return false
end

-- Slipstream + Formless Blade: a Q pressed mid-dash sweeps the path she dashed along once she lands (NilahEQMis)
function NI.eq(T, player, from, to)
    local d = to - from
    local len = d:Length()
    if len < 1 then return end
    local ctx = { player = player, sp = D.Q, rank = math.max(1, T.rank("Q")), dir = d * (1 / len), hits = {} }
    T.play("sfx_Nilah_NilahEQ_oml", 0.8)
    T.launch(ctx, { from = from, dir = ctx.dir, range = len / T.lu(1) + 50, speed = NI.EQ_SPEED, width = NI.EQ_W, pierce = true,
        height = 50, vfx = "Nilah_E_Q_buffer_Mis",
        spec = { onHit = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            local dealt = T.damage(player, e, T.calc(D.Q, "DamageCalc", c.rank), "physical", true)
            T.vfx("Nilah_Q_hit_tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Nilah_NilahEQ_hit", 0.8)
            NI.lifesteal(T, player, e, dealt)
            if not c.emp then c.emp = true; NI.empower(T, c.rank) end
        end } })
end

local kit = T.define("nilah", {
    base = { hp = 570, hpLvl = 101, regen = 6, regenLvl = 0.9, ad = 58, adLvl = 2, armor = 27, armorLvl = 4.2, mr = 32, mrLvl = 2.05, ms = 340, range = 225, as = 0.697, asLvl = 0.0125, windupOffset = -0.08 },
    mana = { 350, 35, 1.64, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle1", run = "run", death = "death", runSpeed = 342.8,   -- the run clip's own speed (feet) x skin scale
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            attack1_emp_a = 0.3, attack1_emp_b = 0.3, attack1_emp_c = 0.83, attack1_emp_toidle = 3.4,
            attack1_emp_torun = 0.7, attack1_torun = 0.7, attack1_torunleft = 2.23, attack1_torunright = 2.23,
            attack1a = 0.3, attack1b = 0.3, attack1b_short = 0.3, attack1bshort = 0.3,
            attack1c = 0.43, attack1c_toidle = 3.07, attack1c_torun = 0.7, attack2_emp_a = 0.3,
            attack2_emp_b = 0.3, attack2_emp_c = 0.83, attack2_emp_toidle = 3.33, attack2_emp_torun = 0.7,
            attack2_torunleft = 2.23, attack2_torunright = 2.23, attack2a = 0.3, attack2b = 0.3,
            attack2b_short = 0.3, attack2c = 0.43, attack2c_toidle = 3.07, attack2c_torun = 0.7,
            channel = 1.6, channel_windup = 2.43, crita = 0.3, critb = 0.3,
            critc = 1.77, danceloop = 5.83, dancestart = 1.2, dancestart_nowhip = 1.2,
            death = 2.63, idle1 = 5.37, idle_in = 7.67, idle_in_nowhip = 7.67,
            joke = 6, knockup_in = 0.17, knockuploop = 1, laugh1 = 4.17,
            recall = 8.67, recallwinddown = 2.67, respawn = 3.33, run = 1.43,
            run2 = 1.43, run_homeguard = 2.2, run_homeguard_in = 1.5, run_in = 0.83,
            run_in2 = 1.1, run_torun2 = 0.83, spell1_toidle = 1.6, spell1_torun2 = 0.63,
            spell1_torun_center = 0.83, spell1_torun_left = 0.83, spell1_torun_left180 = 0.83, spell1_torun_right = 0.83,
            spell1_torun_right180 = 0.83, spell1a = 0.23, spell1b = 0.23, spell1c = 0.3,
            spell2 = 0.83, spell2_run = 1.43, spell3_cast = 0.47, spell3_toruna = 1.23,
            spell3_torunb = 1.23, spell3a = 0.73, spell3b = 0.7, spell4 = 1.63,
            spell4_idle = 1.63, stunned = 1.37, taunt1 = 5.17,
        },
        impact = { attack1a = 8, attack2a = 8, crita = 8, attack1_emp_a = 8, attack2_emp_a = 8 },   -- castFrame
    },
    attack = {
        anims = { "attack1a", "attack2a" }, crit = "crita",
        snd = { "sfx_Nilah_NilahBasicAttack", "sfx_Nilah_NilahBasicAttack2" },
        hit = "Nilah_BA_hit_tar_01", critHit = "Nilah_BA_Crit_hit_02",
    },
    greet = "vo_Nilah_FirstEncounter3DGeneral",
    killVo = "vo_Nilah_Kill3DGeneral",
    -- Joy Unending: League's bonuses are to heals and shields from allies; with none, they apply to her own (NI.heal)
    passive = {
        name = "Joy Unending",
        dv = { ExperiencePercentage = 0.5, HealDistance = 1000, ShieldIncrease = 0.15, HealingIncrease = 0.075, ShieldMaxDuration = 4 },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Formless Blade: a 600 line; a hit empowers her attacks (NI.empower: +125 range, attack speed, cone hits)
    Q = {
        name = "Formless Blade", spell = "NilahQ",
        kind = "custom",
        cd = 4, cost = 30, cast = 0.25, castMove = 0, anim = "spell1a", range = NI.Q_RANGE, width = NI.Q_W,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Nilah_NilahQ_cast3D",
        dv = { BaseDamage = { -10, 0, 10, 20, 30, 40, 50 }, CheatingThreshold = 20, QADRatio = 1, CastRange = 600, CritHealScalar = 0.2, CritArmorPenScalar = 0.3, MinionMod = 0.33, BuffDuration = 4, RangeIncrease = 125, MonsterMod = 1, ShieldDuration = 4, ActiveCritScaling = 0.7 },
        calc = {
            DamageCalc = function(T, v, c) return (v("BaseDamage") + v("QADRatio") * T.totalAd()) * ((1 + (v("ActiveCritScaling") * T.crit()) * ((1 * (1 + T.critDamage()) + -1)))) end,
            AttackTotalDamageTooltip = function(T, v, c) return 1 * T.totalAd() end,
            BonusAttackSpeedCalc = function(T, v, c) return T.byLevel(10, 60) end,
            CritLifesteal = function(T, v, c) return v("CritHealScalar") * T.crit() end,
            CritArmorPen = function(T, v, c) return v("CritArmorPenScalar") * T.crit() end,
        },
        pct = { CritLifesteal = true, CritArmorPen = true },
        fire = function(T, ctx)
            local player = ctx.player
            T.play("sfx_Nilah_NilahQ_OnCast", 0.9)
            T.vfx("Nilah_Q_Impact_Trail", { pos = player.Position, dir = ctx.dir })
            NI.qLine(T, player, ctx, player.Position, ctx.dir, NI.Q_RANGE, NI.Q_W, "Nilah_Q_Impact")
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    W = {
        name = "Jubilant Veil", spell = "NilahW",
        kind = "self",
        cd = { 26, 26, 25, 24, 23, 22, 21 }, cost = { 60, 45, 30, 15, 0, 0 }, cast = 0.013, anim = "spell2",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Nilah_NilahW_cast3D",
        dv = { MoveSpeedPercent = { 0.125, 0.15, 0.175, 0.2, 0.225, 0.25, 0.275 }, BaseDuration = 2.25, ShareBaseDuration = 1.5, ExtensionBonus = 0.75, AreaTriggerSize = 150, MagicDamageReduction = 0.25 },
        fire = function(T, ctx)
            local p, sp = T.state().p, ctx.sp
            T.play("sfx_Nilah_NilahW_cast_self", 0.9)
            T.play("sfx_Nilah_NilahW_buffactivate_self", 0.7)
            p.wLeft = T.frames(sp.dv.BaseDuration)
            if p.wFx then T.vfxStop(p.wFx) end
            p.wFx = T.vfx("Nilah_W_Spirit", { model = true, track = sp.dv.BaseDuration })
            T.buff("JubilantVeil", { ms = T.val(sp.dv.MoveSpeedPercent, ctx.rank), seconds = sp.dv.BaseDuration })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Slipstream: 600 through the target at 2200, DashDamage to all she passes; resets her attack. A Q pressed
    -- during the dash becomes NI.eq (read in tick: the dash locks casting)
    E = {
        name = "Slipstream", spell = "NilahE",
        kind = "target",
        cd = 0.5, cost = 40, cast = 0.15, castMove = 0, anim = "spell3a", range = 550, width = 50,   -- NilahE mLineWidth (centre to edge)
        charges = 2, chargeCd = "AmmoRechargeTime",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Nilah_NilahE_cast3D",
        dv = { BaseDamage = { 50, 60, 70, 80, 90, 100, 110 }, DashSpeed = 2200, DashTotalDistance = 600, AmmoRechargeTime = { 26, 26, 22.5, 19, 15.5, 12, 8.5 } },
        calc = {
            DashDamage = function(T, v, c) return v("BaseDamage") + 0.2 * T.bonusAd() end,
        },
        fire = function(T, ctx)
            local player, sp = ctx.player, ctx.sp
            local p = T.state().p
            local from = player.Position
            T.play("sfx_Nilah_NilahE_OnCast", 0.9)
            T.vfx("Nilah_E_Cas2", { pos = from, dir = ctx.dir })
            local trail = T.vfx("Nilah_E_Dash", { model = true, track = 0.5 })
            local water = T.vfx("Nilah_E_Dash_Water", { model = true, track = 0.5 })
            p.eDash = { from = from, q = false }
            T.dash(ctx, from + ctx.dir * T.lu(sp.dv.DashTotalDistance), sp.dv.DashSpeed, { hitPath = true, width = sp.width,
                spec = { dmg = { calc = "DashDamage", type = "physical" }, vfx = { hit = "Nilah_E_Tar" }, snd = { hit = false },
                    onHit = function(T, c, e) T.play("sfx_Nilah_NilahE_hit", 0.8) end },
                onEnd = function(T, c, pos)
                    T.vfxStop(trail); T.vfxStop(water)
                    T.resetAttack()
                    local ed = p.eDash
                    p.eDash = nil
                    if ed and ed.q then NI.eq(T, player, ed.from, pos) end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Apotheosis: NI.rTick, 4 ticks over 1 s in 450 then a burst that pulls; she can't attack while whirling
    R = {
        name = "Apotheosis", spell = "NilahR",
        kind = "self",
        cd = { 110, 110, 95, 80, 160, 160, 100 }, cost = 100, cast = 0.25, anim = "spell4", radius = NI.R_RADIUS,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Nilah_NilahR_cast3D", voChance = 1,
        dv = { Duration = 6, DamageBase = { 25, 125, 225, 325, 425, 525, 625 }, ShieldBase = { 15, 65, 115, 165, 215, 265, 315 }, DamagePerTick = { 5, 15, 25, 35, 45, 55, 65 }, OtherHealingPercent = 0.1, Microslow = -0.1, NumTicks = 6, TickDelay = 0.2 },
        calc = {
            DamageCalc = function(T, v, c) return v("DamageBase") + 1 * T.bonusAd() end,
            DamagePerTickCalc = function(T, v, c) return v("DamagePerTick") + 0.1 * T.bonusAd() end,
            DamagePerTickCalcTooltip = function(T, v, c) return (c("DamagePerTickCalc")) * (4) end,
            ChampHealingPercent = function(T, v, c) return 0.2 + 0.1 * T.crit() end,
        },
        pct = { ChampHealingPercent = true },
        fire = function(T, ctx)
            local p = T.state().p
            T.play("sfx_Nilah_NilahR_OnCast", 0.9)
            T.play("sfx_Nilah_NilahR_buffactivate_self", 0.7)
            T.vfx("Nilah_R_CasCircle", { model = true, track = 1.1 })
            p.r = { wait = 1, n = 0, rank = ctx.rank, fx = T.vfx("Nilah_R_buf", { model = true, track = 1.1 }) }
            T.playAction("spell4_idle", 1, ctx.dir, false)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { qBuff = 0, wLeft = 0, evade = 0 } end,
        range = function(T, player, r) local p = T.state().p; if p.qBuff > 0 then return r + D.Q.dv.RangeIncrease end end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            local i = n % 2 + 1
            p.qShot = p.qBuff > 0
            if p.qShot then
                T.vo(i == 1 and "vo_Nilah_NilahQAttack_cast3D" or "vo_Nilah_NilahQAttack2_cast3D", 0.15)
                return i == 1 and "attack1_emp_a" or "attack2_emp_a", i == 1 and "sfx_Nilah_NilahQAttack" or "sfx_Nilah_NilahQAttack2"
            end
            T.vo(i == 1 and "vo_Nilah_NilahBasicAttack_cast3D" or "vo_Nilah_NilahBasicAttack2_cast3D", 0.1)
            return i == 1 and "attack1a" or "attack2a", i == 1 and "sfx_Nilah_NilahBasicAttack" or "sfx_Nilah_NilahBasicAttack2"
        end,
        autoHitVfx = function(T, crit)
            local p = T.state().p
            if p.qShot then return crit and "Nilah_Q_Empowered_Tar_02" or "Nilah_Q_Empowered_Tar_01" end
            if crit then return T.frame() % 2 == 0 and "Nilah_BA_Crit_hit_01" or "Nilah_BA_Crit_hit_02" end
            return T.frame() % 2 == 0 and "Nilah_BA_hit_tar_01" or "Nilah_BA_hit_tar_02"
        end,
        -- empowered attacks hit everything in a cone (the full attack damage, crits included)
        onAutoHit = function(T, player, t, dealt)
            local p = T.state().p
            if not t.isGrid then NI.lifesteal(T, player, t, dealt) end
            if not p.qShot then return end
            local dir = T.dirTo(player.Position, t.Position)
            T.vfx(T.frame() % 2 == 0 and "Nilah_Q_Melee_Cone" or "Nilah_Q_Melee_Cone2", { pos = player.Position, dir = dir })
            for _, e in ipairs(T.inCone(player.Position, dir, 225 + D.Q.dv.RangeIncrease, NI.CONE)) do
                if not e.isGrid and GetPtrHash(e) ~= GetPtrHash(t) and T.validTarget(e) then
                    local d = T.damage(player, e, dealt or T.totalAd(), "physical", false)
                    T.play("sfx_Nilah_NilahQWrapper_OnHitLocation", 0.5)
                    NI.lifesteal(T, player, e, d)
                end
            end
        end,
        noAttack = function() local K = T.state(); return K ~= nil and K.p.r ~= nil end,
        ignoreHit = function(T)
            local K = T.state()
            if not K or K.p.wLeft <= 0 then return false end
            if K.p.evade <= 0 then K.p.evade = T.frames(0.5); T.play("sfx_Nilah_NilahW_evade", 0.6) end
            return true
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.evade > 0 then p.evade = p.evade - 1 end
            if p.qBuff > 0 then
                p.qBuff = p.qBuff - 1
                if p.qBuff <= 0 and p.qFx then T.vfxStop(p.qFx); p.qFx = nil end
            end
            if p.wLeft > 0 then
                p.wLeft = p.wLeft - 1
                if p.wLeft <= 0 then
                    if p.wFx then T.vfxStop(p.wFx); p.wFx = nil end
                    T.vfx("Nilah_W_Spirit_End", { model = true })
                    T.play("sfx_Nilah_NilahW_OnBuffDeactivate", 0.6)
                end
            end
            if p.pShFx then
                p.pShLeft = p.pShLeft - 1
                if p.pShLeft <= 0 or T.H.shield <= 0 then
                    T.vfxStop(p.pShFx); p.pShFx = nil
                    T.play("sfx_Nilah_NilahPShield_OnBuffDeactivate", 0.5)
                end
            end
            -- Slipstream + Formless Blade: Q pressed mid-dash (casting is locked while dashing)
            local down = Input.IsButtonPressed(T.KEYS.Q, player.ControllerIndex)
            local ed = p.eDash
            if ed and T.dashing() and down and not p.qDown and not ed.q and T.rank("Q") > 0
                and T.state().s.Q.cd == 0 and T.spend(D.Q.cost) then
                ed.q = true
                T.startCd("Q")
                T.play("sfx_Nilah_NilahQ_OnCast", 0.8)
                T.vo("vo_Nilah_NilahQ_cast3D", 0.5)
            end
            p.qDown = down
            if p.r then
                if NI.rTick(T, player, p.r) then
                    T.vfxStop(p.r.fx)
                    T.play("sfx_Nilah_NilahR_obd", 0.6)
                    p.r = nil
                end
            end
        end,
    },
}) D = kit.def
