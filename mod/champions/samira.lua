-- Samira. Numbers from ../reference/league/samira (scripts/champ_info.py samira), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local SA = {}
SA.GRADES = { "E", "D", "C", "B", "A", "S" }
SA.Q_RANGE, SA.Q_SPEED, SA.Q_W = 950, 2600, 60     -- SamiraQGun
SA.SWORD, SA.SWORD_W = 325, 65                      -- SamiraQSword / SamiraW reach
SA.R_RANGE, SA.R_SHOTS, SA.R_SECS = 600, 10, 2      -- wiki: 600 around her; the tooltip: 10 shots over 2 s
SA.R_SPEED = 2800
SA.PDASH_SPEED = 2000                               -- the immobilized-target dash (the bins give no speed)
SA.E_RESET_SECS = 3

function SA.p(T) return T.state().p end
function SA.melee(T, player, e) return player.Position:Distance(e.Position) <= T.lu(D.passive.dv.SwordRange) + (e.Size or 10) end

-- Daredevil Impulse: hitting an enemy other than the last one raises her Style (League: enemy champions; Isaac
-- has few, so any enemy), E to S; it fades DurationTOOLTIP s after the last raise
function SA.style(T, e)
    local p, pv = SA.p(T), D.passive
    local h = GetPtrHash(e)
    p.styleLeft = T.frames(pv.dv.DurationTOOLTIP)
    if h == p.lastHit or p.style >= #SA.GRADES then return end
    p.lastHit = h
    p.style = p.style + 1
    T.vfx("Samira_P_StyleUp", { model = true })
    T.play("sfx_Samira_SamiraPassiveCombo_style_cast", 0.6)
    T.buff("Style", { ms = p.style * T.calc(pv, "MSBonusNew", 1), seconds = pv.dv.DurationTOOLTIP })
    if p.style >= #SA.GRADES then
        T.play("sfx_Samira_SamiraRReadyBuff_OnBuffActivate", 0.8)
        T.vo("vo_Samira_Spell3DRCastReady", 0.7)
    end
end
function SA.dropStyle(T)
    local p = SA.p(T)
    if p.style > 0 then T.play("sfx_Samira_SamiraPassiveCombo_OnBuffDeactivate", 0.5) end
    p.style, p.lastHit, p.styleLeft = 0, nil, 0
end
-- melee hits add BonusMeleeDamage magic, up to double on low-health targets
function SA.meleeBonus(T, player, e)
    if e.isGrid or not T.validTarget(e) or not SA.melee(T, player, e) then return end
    local hp, max = T.leagueHp(e)
    local missing = max > 0 and (1 - hp / max) or 0
    T.damage(player, e, T.calc(D.passive, "BonusMeleeDamage", 1) * (1 + missing), "magic", true)
end
function SA.hit(T, player, e, amt, kind)
    if e.isGrid or not T.validTarget(e) then return 0 end
    local dealt = T.damage(player, e, amt, kind or "physical", true)
    SA.meleeBonus(T, player, e)
    local p = SA.p(T)
    if T.isChampion(e) then p.marked[GetPtrHash(e)] = { e = e, left = T.frames(SA.E_RESET_SECS) } end
    return dealt
end

-- Flair: the gun (950, first enemy) or, toward an enemy in reach, the sword (a SA.SWORD slash through all)
function SA.qCrit(T, c)
    local crit = math.random() < T.crit()
    return T.calc(D.Q, crit and "CriticalDamageCalc" or "DamageCalc", c.rank), crit
end
function SA.qSword(T, player, ctx, dir)
    T.playAction("spell1_sword", 1, dir, true)
    T.play("sfx_Samira_SamiraQSword_OnCast", 0.9)
    T.vo("vo_Samira_SamiraQSword_cast3D", 0.4)
    T.vfx("{fdca0315}", { model = true, dir = dir })
    for _, e in ipairs(T.inLine(player.Position, dir, T.lu(SA.SWORD), T.lu(SA.SWORD_W) * 2)) do
        if not e.isGrid and T.validTarget(e) then
            SA.hit(T, player, e, (SA.qCrit(T, ctx)))
            T.vfx("Samira_Q_Melee_Tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Samira_SamiraQSword_OnHit", 0.7)
        end
    end
end
-- Flair cast during Wild Rush: a whirl at the end of the dash
function SA.qWhirl(T, player, ctx)
    T.play("sfx_Samira_SamiraQBufferedSword_OnCast", 0.9)
    T.vfx("Samira_Q_EBufferCast", { model = true })
    T.vfx("Samira_W_CircleCut", { pos = player.Position })
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(SA.SWORD))) do
        if not e.isGrid and T.validTarget(e) then
            SA.hit(T, player, e, (SA.qCrit(T, ctx)))
            T.vfx("Samira_Q_Melee_Tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Samira_SamiraQBufferedSword_hit", 0.7)
        end
    end
end

-- Blade Whirl: two hits (start, end) in SA.SWORD; enemy projectiles entering it are destroyed
function SA.wTick(T, player, w)
    w.left = w.left - 1
    for _, pr in ipairs(Isaac.FindInRadius(player.Position, T.lu(SA.SWORD), EntityPartition.BULLET)) do
        if pr:Exists() then
            T.vfx("Samira_W_Missle_Block", { pos = pr.Position })
            pr:Die()
            if T.frame() % 3 == 0 then T.play("sfx_Samira_SamiraW_hit_block_sml", 0.5) end
        end
    end
    if w.left == w.half or w.left <= 0 then
        for _, e in ipairs(T.enemiesNear(player.Position, T.lu(SA.SWORD))) do
            if not e.isGrid and T.validTarget(e) then
                SA.hit(T, player, e, T.calc(D.W, "DamageCalc", w.rank))
                T.vfx("Samira_W_tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Samira_SamiraW_hit", 0.6)
            end
        end
    end
    return w.left <= 0
end

-- Inferno Trigger: SA.R_SHOTS volleys over SA.R_SECS at every enemy within SA.R_RANGE
function SA.rTick(T, player, r)
    r.left = r.left - 1
    r.wait = r.wait - 1
    if r.wait > 0 then return r.left <= 0 end
    r.wait = r.every
    r.n = r.n + 1
    local ctx = { key = "R", sp = {}, rank = r.rank, player = player, hits = {} }
    T.vfx("Samira_R_Tracer_Flash", { model = true })
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(SA.R_RANGE))) do
        if not e.isGrid and T.validTarget(e) then
            T.play("sfx_Samira_SamiraRMissile_OnMissileCast", 0.4)
            ctx.dir = T.dirTo(player.Position, e.Position)
            T.launch(ctx, { target = e, speed = SA.R_SPEED, height = 60, vfx = "Samira_R_mis", onArrive = function(T, c, t)
                if t.isGrid or not T.validTarget(t) then return end
                local crit = math.random() < T.crit()
                SA.hit(T, player, t, T.calc(D.R, crit and "CriticalDamageCalc" or "DamageCalc", r.rank))
                T.vfx("Samira_R_Tar", { follow = t, height = T.midHeight(t) })
                T.play("sfx_Samira_SamiraRMissile_OnHit", 0.4)
            end })
        end
    end
    return r.n >= SA.R_SHOTS or r.left <= 0
end

local kit = T.define("samira", {
    base = { hp = 630, hpLvl = 108, regen = 3.25, regenLvl = 0.55, ad = 57, adLvl = 3, armor = 26, armorLvl = 4.7, mr = 33, mrLvl = 1.1, ms = 335, range = 500, as = 0.658, asLvl = 0.033, windupOffset = -0.15 },
    mana = { 349, 38, 1.64, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle", run = "run_sword", death = "death", runSpeed = 329.5,   -- the run clip's own speed (feet) x skin scale
        spawn = "recall_winddown",   -- played in the recall arrival beam
        len = {
            attack1_gun_hit = 0.1, attack1_gun_into_idle = 2.37, attack1_gun_start = 0.3, attack1_sword = 0.3,
            attack1_sword_hit = 0.1, attack1_sword_into_idle = 2.37, attack1_sword_into_run = 1.17, attack2_gun_hit = 0.1,
            attack2_gun_into_idle = 2.63, attack2_gun_start = 0.3, attack2_sword = 0.3, attack2_sword_hit = 0.1,
            attack2_sword_into_idle = 2.37, attack2_sword_into_run = 1.6, attack_gun_into_run_front = 1.13, attack_gun_into_run_left = 1.13,
            attack_gun_into_run_right = 1.13, channel_loop = 1.03, channel_windup = 1.37, crit_gun_hit = 0.1,
            crit_gun_into_idle = 2.5, crit_gun_start = 0.3, crit_sword = 0.3, crit_sword_hit = 0.1,
            crit_sword_into_idle = 3.03, crit_sword_into_run_boots = 1.53, dance_loop = 7.93, dance_start = 3,
            death = 4.03, idle = 3.37, idle_gun = 1.37, idle_gun_in = 1.7,
            idle_in = 2.43, idle_sword = 1, idle_sword_in = 2.03, joke_loop = 2.17,
            joke_start = 2.57, knockup = 0.37, laugh = 4, passive = 1.77,
            passive_dash = 0.2, passive_into_idle = 1.33, passive_melee = 0.47, passive_melee_into_idle = 0.93,
            recall = 8.7, recall_winddown = 3.17, run_gun = 1.03, run_gun_boots = 1.03,
            run_gun_haste = 0.97, run_ooc = 1.1, run_ooc_boots = 1.1, run_ooc_haste = 1.17,
            run_sword = 1.03, run_sword_boots = 1.03, run_sword_haste = 1.1, sheath_gun_idle = 3.5,
            sheath_gun_run = 3.37, sheath_sword_idle = 3.5, sheath_sword_run = 3.37, spell1_during_dash = 0.83,
            spell1_during_dash_into_run = 0.47, spell1_gun = 1, spell1_gun_into_idle = 1.17, spell1_into_run_gun = 1.13,
            spell1_into_run_gun_haste = 1.3, spell1_sword = 1.03, spell1_sword_into_idle = 1.33, spell1_sword_into_run = 0.93,
            spell1_sword_into_run_haste = 1.03, spell1_sword_run = 1.03, spell2 = 1.07, ["spell2_-90"] = 1.07,
            spell2_135 = 1.07, spell2_180 = 1.07, spell2_45 = 1.07, spell2_90 = 1.07,
            spell2_dash = 0.2, spell2_into_idle = 0.77, spell2_into_run = 0.77, spell3 = 0.73,
            spell3_into_run = 0.5, spell4 = 1.5, spell4_dash = 0.5, spell4_into_run = 0.97,
            spell4_start = 0.9, taunt = 5, walkover_forward = 1.27, walkover_left = 1.27,
            walkover_right = 1.27,
        },
        impact = { attack1_gun_start = 8, attack2_gun_start = 8, crit_gun_start = 8, attack1_sword = 8, attack2_sword = 8, crit_sword = 8 },   -- castFrame
    },
    attack = {
        anims = { "attack1_gun_start", "attack2_gun_start" }, crit = "crit_gun_start",
        snd = { "sfx_Samira_SamiraBasicAttack", "sfx_Samira_SamiraBasicAttack2" },
        missile = { vfx = "{82c9f04d}", speed = 2800 },
        hit = "{d8bd63c1}", critHit = "Samira_AA_tar_Crit",
    },
    greet = "vo_Samira_Move2DFirst",
    killVo = "vo_Samira_Kill3DGeneral",
    -- Daredevil Impulse: Style (SA.style, from hooks.dealing), melee bonus (SA.meleeBonus), and a dash at
    -- immobilized enemies she attacks (attackAnim); Style shows on R's slot
    passive = {
        name = "Daredevil Impulse",
        dv = { SwordRange = 200, VisualBonusRange = 400, DurationTOOLTIP = 6 },
        calc = {
            BonusMeleeDamage = function(T, v, c) return T.breakpoints(2, 1, {  }) + (T.byLevel(0.035, 0.105)) * T.totalAd() end,
            EmpoweredMeleeDamageTooltip = function(T, v, c) return (c("BonusMeleeDamage")) * (2) end,
            MSBonusNew = function(T, v, c) return T.breakpoints(0.0275, 0, { { 6, 0, 0.0025 }, { 11, 0, 0.0025 }, { 16, 0, 0.0025 } }) end,
        },
        pct = { MSBonusNew = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    Q = {
        name = "Flair", spell = "SamiraQ",
        kind = "custom",
        cd = { 6, 6, 5, 4, 3, 2, 2 }, cost = 30, cast = 0, range = SA.Q_RANGE, width = SA.Q_W,
        snd = { cast = false, mis = false, hit = false },
        dv = { BaseDamage = { -5, 0, 5, 10, 15, 20, 25 }, CheatingThreshold = 20, CritDamageMod = 0.5, LifestealMod = 1, QADRatio = 1.1 },
        calc = {
            DamageCalc = function(T, v, c) return v("BaseDamage") + v("QADRatio") * T.totalAd() end,
            CriticalDamageCalc = function(T, v, c) return (c("DamageCalc")) * ((1 + (v("CritDamageMod")) * ((1 * (1 + T.critDamage()) + -1)))) end,
        },
        fire = function(T, ctx)
            local player, p = ctx.player, SA.p(T)
            if T.dashing() and p.eDash then p.eDash.q = ctx; return end   -- (a cast mid-dash: tick reads the key)
            local near = T.firstInLine(player.Position, ctx.dir, T.lu(SA.SWORD), T.lu(SA.SWORD_W) * 2)
            if near and not near.isGrid then SA.qSword(T, player, ctx, ctx.dir); return end
            T.playAction("spell1_gun", 1, ctx.dir, true)
            T.play("sfx_Samira_SamiraQGun_OnCast", 0.9)
            T.play("sfx_Samira_SamiraQGun_OnMissileLaunch", 0.8)
            T.vo("vo_Samira_SamiraQGun_cast3D", 0.4)
            T.vfx("Samira_Q_Shell_Eject", { model = true })
            T.launch(ctx, { dir = ctx.dir, range = SA.Q_RANGE, speed = SA.Q_SPEED, width = SA.Q_W, height = 60, vfx = "{240e498c}",
                onArrive = function(T, c, e)
                    if e.isGrid or not T.validTarget(e) then return end
                    local amt, crit = SA.qCrit(T, c)
                    SA.hit(T, player, e, amt)
                    T.vfx(crit and "Samira_AA_tar_Crit" or "{d8bd63c1}", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Samira_SamiraQGun_OnHit", 0.8)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    W = {
        name = "Blade Whirl", spell = "SamiraW",
        kind = "self",
        cd = { 30, 30, 28, 26, 24, 22, 20 }, cost = 60, cast = 0, anim = "spell2",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Samira_SamiraW_cast3D",
        dv = { BaseDamage = { 5, 20, 35, 50, 65, 80, 95 }, SlashDuration = 0.75 },
        calc = {
            DamageCalc = function(T, v, c) return v("BaseDamage") + 0.5 * T.bonusAd() end,
        },
        fire = function(T, ctx)
            local p, sp = SA.p(T), ctx.sp
            T.play("sfx_Samira_SamiraW_OnCast", 0.9)
            T.play("sfx_Samira_SamiraW_OnBuffActivate", 0.7)
            T.vfx("Samira_W_Zone", { model = true, track = sp.dv.SlashDuration })
            T.vfx("Samira_W_CircleCut", { model = true, track = sp.dv.SlashDuration })
            T.vfx("Samira_W_Cas_Dirt_clouds", { model = true })
            local n = T.frames(sp.dv.SlashDuration)
            p.w = { left = n, half = n - 1, rank = ctx.rank }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Wild Rush: through the target, DashTotalDistance at DashSpeed; a champion she damaged dying within
    -- SA.E_RESET_SECS resets it (onKill)
    E = {
        name = "Wild Rush", spell = "SamiraE",
        kind = "target",
        cd = { 22, 20, 18, 16, 14, 12, 10 }, cost = 40, cast = 0.15, range = 600, width = 50,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Samira_SamiraE_cast3D",
        dv = { BaseDamage = { 40, 50, 60, 70, 80, 90, 100 }, BonusAttackSpeed = { 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45 }, DashSpeed = 1600, DashTotalDistance = 650, AttackSpeedDuration = 5 },
        calc = {
            DashDamage = function(T, v, c) return v("BaseDamage") + 0.2 * T.bonusAd() end,
        },
        fire = function(T, ctx)
            local player, sp, p = ctx.player, ctx.sp, SA.p(T)
            T.play("sfx_Samira_SamiraE_cast", 0.9)
            T.playAction("spell3", 1, ctx.dir, true)
            local trail = T.vfx("Samira_E_DashTrail", { model = true, track = 0.6 })
            p.eDash = {}
            T.buff("WildRush", { as = T.val(sp.dv.BonusAttackSpeed, ctx.rank), seconds = sp.dv.AttackSpeedDuration })
            T.vfx("Samira_Q_Attack_Speed_Buff", { model = true, track = sp.dv.AttackSpeedDuration })
            T.dash(ctx, player.Position + ctx.dir * T.lu(sp.dv.DashTotalDistance), sp.dv.DashSpeed, { hitPath = true, width = 50,   -- SamiraE mLineWidth
                spec = { onHit = function(T, c, e)
                    if e.isGrid or not T.validTarget(e) then return end
                    SA.hit(T, player, e, T.calc(sp, "DashDamage", c.rank), "magic")
                    T.vfx("Samira_E_dash_hit", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Samira_SamiraE_hit", 0.7)
                end },
                onEnd = function(T, c)
                    T.vfxStop(trail)
                    T.resetAttack()
                    local ed = p.eDash
                    p.eDash = nil
                    if ed and ed.q then SA.qWhirl(T, player, ed.q) end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    R = {
        name = "Inferno Trigger", spell = "SamiraR",
        kind = "self",
        cd = 5, cast = 0, anim = "spell4_start",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Samira_SamiraR_cast3D", voChance = 1,
        canCast = function(T) return SA.p(T).style >= #SA.GRADES end,
        dv = { BaseDamage = { 0, 20, 40, 60, 80, 100, 120 }, BaseMSBonus = 0.02, LifestealMod = 1, MinionDamageMod = 0.25, ADRatio = 0.3 },
        calc = {
            DamageCalc = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.totalAd() end,
            CriticalDamageCalc = function(T, v, c) return (c("DamageCalc")) * (1 * (1 + T.critDamage())) end,
        },
        fire = function(T, ctx)
            local p = SA.p(T)
            SA.dropStyle(T)
            T.play("sfx_Samira_SamiraR_OnCast", 0.9)
            T.play("sfx_Samira_SamiraR_OnBuffActivate", 0.7)
            T.vfx("Samira_R_Cas", { model = true })
            p.r = { left = T.frames(SA.R_SECS + 0.2), wait = 1, every = math.floor(T.frames(SA.R_SECS) / SA.R_SHOTS), n = 0, rank = ctx.rank,
                fx = T.vfx("Samira_R_After_Images", { model = true, track = SA.R_SECS }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { style = 0, styleLeft = 0, marked = {}, pdash = 0 } end,
        slotText = function(T, key) if key == "R" then local K = T.state(); local s = K and K.p.style or 0; return s > 0 and SA.GRADES[s] or nil end end,
        dealing = function(T, e, dmg) if not e.isGrid then SA.style(T, e) end; return dmg end,
        noAttack = function() local K = T.state(); return K ~= nil and K.p.r ~= nil end,
        locomotion = function(T, moving) local K = T.state(); if K and K.p.r then return "spell4", 200 end end,
        attackAnim = function(T, n, player, t)
            local p = SA.p(T)
            local i = n % 2 + 1
            -- an immobilized target: dash to it (Daredevil Impulse)
            if p.pdash <= 0 and not t.isGrid and t:HasEntityFlags(EntityFlag.FLAG_FREEZE) and not SA.melee(T, player, t) then
                p.pdash = T.frames(T.levelTable({ 10, 10, 10, 10, 10, 9, 9, 9, 9, 9, 8, 8, 8, 8, 8, 7, 7, 7 }))
                T.play("sfx_Samira_SamiraPDash_cast", 0.8)
                local trail = T.vfx("Samira_P_cas_trail", { model = true, track = 0.5 })
                T.dash({ player = player, dir = T.dirTo(player.Position, t.Position), key = "P", sp = {}, rank = 1 }, t.Position, SA.PDASH_SPEED,
                    { target = t, onEnd = function(T) T.vfxStop(trail); T.resetAttack() end })
                return "passive_dash", "sfx_Samira_SamiraPDash"
            end
            p.melee = SA.melee(T, player, t)
            if p.melee then
                T.vo(i == 1 and "vo_Samira_SamiraBasicAttackMelee_cast3D" or "vo_Samira_SamiraBasicAttackMelee2_cast3D", 0.1)
                return i == 1 and "attack1_sword" or "attack2_sword", i == 1 and "sfx_Samira_SamiraBasicAttackMelee" or "sfx_Samira_SamiraBasicAttackMelee2"
            end
            T.vo(i == 1 and "vo_Samira_SamiraBasicAttack_cast3D" or "vo_Samira_SamiraBasicAttack2_cast3D", 0.1)
            return i == 1 and "attack1_gun_start" or "attack2_gun_start", i == 1 and "sfx_Samira_SamiraBasicAttack" or "sfx_Samira_SamiraBasicAttack2"
        end,
        -- the sword in melee range (no missile), else her pistols
        launchAuto = function(T, player, sw)
            local p, t = SA.p(T), sw.target
            if not T.validTarget(t) then return end
            if p.melee then
                T.vfx(T.frame() % 2 == 0 and "Samira_BA_Melee_One" or "Samira_BA_Melee_Two", { model = true, dir = T.dirTo(player.Position, t.Position) })
                T.playKnown(sw.snd .. "_OnHit", 0.9)
                T.autoLands(player, t, false, sw)
                return
            end
            T.playKnown(sw.snd .. "_OnMissileLaunch", 0.8)
            T.vfx("Samira_BasicAttack_Pistol_Muzzle_Flash", { model = true })
            local ctx = { key = "A", sp = {}, rank = 0, player = player, dir = T.dirTo(player.Position, t.Position), hits = {} }
            T.launch(ctx, { target = t, speed = 2800, height = 60, vfx = "{82c9f04d}", onArrive = function(T, c, e)
                T.playKnown(sw.snd .. "_OnHit", 0.8)
                T.autoLands(player, e, false, sw)
            end })
        end,
        autoHitVfx = function(T, crit)
            local p = SA.p(T)
            if p.melee then return crit and "Samira_BA_Melee_Crit_Tar" or "Samira_BA_Melee_One_Tar" end
            return crit and "Samira_AA_tar_Crit" or "{d8bd63c1}"
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid then return end
            SA.meleeBonus(T, player, t)
            if T.isChampion(t) then SA.p(T).marked[GetPtrHash(t)] = { e = t, left = T.frames(SA.E_RESET_SECS) } end
        end,
        onKill = function(T, player, npc)
            local p = SA.p(T)
            local h = GetPtrHash(npc)
            if p.marked[h] and p.marked[h].left > 0 then
                p.marked[h] = nil
                T.state().s.E.cd = 0
                T.vfx("Samira_E_Rose_Petal_Glow", { model = true })
            end
        end,
        tick = function(T, player)
            local p = SA.p(T)
            if p.pdash > 0 then p.pdash = p.pdash - 1 end
            if p.style > 0 then
                p.styleLeft = p.styleLeft - 1
                if p.styleLeft <= 0 then SA.dropStyle(T) end
            end
            for h, m in pairs(p.marked) do m.left = m.left - 1; if m.left <= 0 then p.marked[h] = nil end end
            if p.w and SA.wTick(T, player, p.w) then p.w = nil end
            if p.r and SA.rTick(T, player, p.r) then T.vfxStop(p.r.fx); p.r = nil end
            -- Flair pressed during Wild Rush (casting is locked while dashing)
            local down = Input.IsButtonPressed(T.KEYS.Q, player.ControllerIndex)
            local ed = p.eDash
            if ed and T.dashing() and down and not p.qDown and not ed.q and T.rank("Q") > 0 and T.state().s.Q.cd == 0 and T.spend(D.Q.cost) then
                T.startCd("Q")
                ed.q = { rank = T.rank("Q") }
                T.vfx("Samira_Q__E_Buffer_Center_Explosions_Child", { model = true })
                T.play("sfx_Samira_SamiraQBufferedSword_buffactivate", 0.6)
            end
            p.qDown = down
        end,
    },
}) D = kit.def
