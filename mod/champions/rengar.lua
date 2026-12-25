-- Rengar. Numbers from ../reference/league/rengar (scripts/champ_info.py rengar), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local RE = {}
RE.MAX = 4                                               -- MaxFerocity
RE.STACK_LIFE = 1                                        -- wiki: a stack made out of combat lasts 1 s
RE.LEAP_SPEED, RE.LEAP_SHORT = 1450, 50                  -- wiki: 1450, landing 50 in front of the target
RE.Q_WINDOW, RE.Q_HITS, RE.Q_RANGE = 3, 2, 25            -- BuffDuration; wiki: 2 attacks, +25 range on the first
RE.W_RADIUS = 450                                        -- RengarW castRange
RE.E_RANGE, RE.E_SPEED, RE.E_WIDTH = 1000, 1500, 70      -- RengarEMis
RE.TROPHIES = 5                                          -- wiki: up to 5 unique champion takedowns; 1-36% bonus AD (n^2: a guess)

function RE.empowered(T) return T.state().p.fero >= RE.MAX end

-- Ferocity: +1 per basic ability (and a leap); at 4 the next basic ability is empowered, an extra cast that
-- leaves the cooldowns where they were. Out of combat (no damage dealt or taken for InCombatTimer s) stacks made
-- more than 1 s ago are lost
function RE.gain(T, n)
    local p = T.state().p
    if p.fero >= RE.MAX then return end
    p.fero = math.min(RE.MAX, p.fero + (n or 1))
    p.lastGain = T.frame()
    T.vo("vo_Rengar_Spell3DPStack" .. ({ "One", "Two", "Three", "Four" })[p.fero], 0.3)
    if p.fero >= RE.MAX then
        T.vfx("Rengar_P_Buf_Max", { model = true, track = 2 })
        T.play("sfx_Rengar_RengarPEmp_buffactivate", 0.8)
        p.maxFx = T.vfx("Rengar_P_Buf_Enhanced_Ring", { model = true, track = 999 })
        -- an extra cast: the basic abilities are ready now, their cooldowns held until it's spent
        local K = T.state()
        p.held, p.heldAt = {}, T.frame()
        for _, k in ipairs({ "Q", "W", "E" }) do p.held[k] = K.s[k].cd; K.s[k].cd = 0 end
    end
end
function RE.dropHeld(T)
    local p, K = T.state().p, T.state()
    if not p.held then return end
    local gone = T.frame() - p.heldAt
    for k, cd in pairs(p.held) do K.s[k].cd = math.max(K.s[k].cd, cd - gone) end
    p.held = nil
    T.vfxStop(p.maxFx); p.maxFx = nil
end
function RE.lose(T)
    local p = T.state().p
    p.fero = 0
    RE.dropHeld(T)
end
-- a cast: empowered at 4 (spends it all, move speed), else a stack. Returns whether it was empowered
function RE.spend(T, key)
    local p = T.state().p
    if p.fero >= RE.MAX then
        T.state().s[key].cd = 0   -- the extra cast: the cooldown goes back to what it was held at
        RE.lose(T)
        T.buff("FerocityMs", { ms = T.calc(D.passive, "EmpoweredMS", 1), seconds = D.passive.dv.EmpoweredMSDuration })
        T.vfx("Rengar_P_Buf_Dash_01", { model = true })
        return true
    end
    RE.gain(T, 1)
    return false
end

-- Unseen Predator: from cover (walking into a room unseen, Isaac's brush, or Thrill of the Hunt's camouflage) his
-- attack leaps (LeapRange) to the target
function RE.canLeap(T)
    local p = T.state().p
    return p.unseen or p.camo
end
function RE.leap(T, player, t, anim, snd)
    local p = T.state().p
    local d = T.dirTo(player.Position, t.Position)
    local to = t.Position - d * (t.Size + player.Size + T.lu(RE.LEAP_SHORT) * 0.2)
    local camo = p.camo
    p.unseen, p.leaping = false, true
    if camo then RE.endR(T, true) end
    RE.gain(T, D.passive.dv.LeapFerocityGeneration)
    T.play("sfx_Rengar_RengarP_cast", 0.9)
    T.vfx("Rengar_P_Leap_Grass", { pos = player.Position })
    T.playAction("rengar_dash1", 1, d, false)
    local ctx = { key = "A", sp = {}, rank = 0, player = player, dir = d }
    T.dash(ctx, to, RE.LEAP_SPEED, { target = t, onEnd = function(T)
        p.leaping = false
        if not T.validTarget(t) then return end
        T.play("sfx_Rengar_RengarP_leaphit", 0.9)
        T.autoLands(player, t, false, { target = t, snd = snd, anim = anim, dir = d })
        T.playKnown(snd .. "_OnHit", 0.9)
        if camo then
            T.damage(player, t, T.calc(D.R, "BonusDamage", T.rank("R")), "physical")
            T.vfx("Rengar_R_Armor_shred_tar", { follow = t, height = T.midHeight(t), track = D.R.dv.ArmorShredDuration })
        end
        T.S.attackCooldown = T.frames(1 / (D.base.as * (1 + T.bonusAs())))
    end })
end

-- Thrill of the Hunt: StealthMS move speed for StealthDuration s; after FadeTime s he's camouflaged (enemies more
-- than SelfRevealRange away lose him) and his attack leaps, the leap dealing BonusDamage and ending it
function RE.endR(T, leapt)
    local p = T.state().p
    if not p.r then return end
    T.vfxStop(p.r.fx); T.vfxStop(p.r.mark)
    T.endBuff("ThrillMs")
    T.play("sfx_Rengar_RengarRstealth_end", 0.7)
    T.play("sfx_Rengar_RengarR_OnBuffDeactivate", 0.6)
    p.r, p.camo = nil, false
end

local kit = T.define("rengar", {
    base = { hp = 590, hpLvl = 104, regen = 6, regenLvl = 0.5, ad = 68, adLvl = 3, armor = 34, armorLvl = 4.2, mr = 32, mrLvl = 2.05, ms = 345, range = 125, as = 0.667, asLvl = 0.03, windupOffset = 0 },
    -- resource type 9: Ferocity (hooks.resource)
    anims = {
        idle = "rengar_idle1", run = "rengar_run1", death = "rengar_death", runSpeed = 309.3,   -- the run clip's own speed (feet) x skin scale
        len = {
            rengar_attack1 = 2.03, rengar_attack2 = 2.03, rengar_attack3 = 2.1, rengar_attack4 = 1.7,
            rengar_channel = 6.7, rengar_channel_wndpup = 3.07, rengar_crit = 2.03, rengar_dance = 10.8,
            rengar_dash1 = 1.7, rengar_death = 2.27, rengar_idle1 = 2.03, rengar_idle2 = 10.03,
            rengar_idle3 = 8, rengar_joke = 5.5, rengar_laugh = 3.97, rengar_recall = 1.5,
            rengar_recall_idle = 1.7, rengar_run1 = 1.03, rengar_run1_fast = 1.03, rengar_run2 = 1.03,
            rengar_spell1 = 0.53, rengar_spell1_run2_tra = 0.4, rengar_spell1_run_tra = 0.57, rengar_spell1_tra = 0.87,
            rengar_spell2 = 1.03, rengar_spell2_run = 1.03, rengar_spell3 = 1.9, rengar_taunt = 5.53,
        },
        impact = { rengar_attack1 = 8, rengar_attack2 = 8, rengar_attack3 = 8, rengar_attack4 = 8.5, rengar_crit = 8.4 },   -- castFrame
    },
    attack = {
        anims = { "rengar_attack1", "rengar_attack2" }, crit = "rengar_crit",
        snd = { "sfx_Rengar_RengarBasicAttack", "sfx_Rengar_RengarBasicAttack2" },
        hit = "Rengar_BA_tar_01", critHit = "Rengar_BA_tar_crit_01",
    },
    greet = "vo_Rengar_Move2DStandard",
    killVo = "vo_Rengar_Laugh3DGeneral",
    -- Unseen Predator: leaps (RE.leap), Ferocity (RE.gain / RE.spend); Bonetooth Necklace: a trophy per unique
    -- champion killed (up to 5), n^2 % bonus AD
    passive = {
        name = "Unseen Predator",
        dv = { MaxFerocity = 4, InCombatTimer = 10, InCombatTimerVisual = 10, EmpoweredMSDuration = 1.5, RengarPassiveRangeIncrease = 620, LeapFerocityGeneration = 1, BonusLeapRange = 620 },
        calc = {
            EmpoweredMS = function(T, v, c) return T.breakpoints(0.3, 0, { { 7, 0, 0.1 }, { 13, 0, 0.1 }, { 19, 0, 0.1 }, { 25, 0, 0.1 } }) end,
        },
        pct = { EmpoweredMS = true },
        text = function(T) local n = T.state().p.trophies or 0; return n > 0 and tostring(n) or "" end,
        ready = function(T) return RE.empowered(T) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Savagery: an attack reset; his next 2 attacks within 3 s get ASBonus% attack speed, the first QBonusDamage
    -- more (and 25 more range). Empowered: the first deals the empowered bonus and gives EmpoweredQAS for 5 s
    Q = {
        name = "Savagery", spell = "RengarQ",
        kind = "self",
        cd = { 6, 6, 5.5, 5, 4.5, 4, 4 },
        snd = { cast = false, mis = false, hit = false },
        dv = { BaseDamage = { -15, 20, 55, 90, 125, 160, 195 }, BaseADRatio = 0.05, BaseADRatioTooltip = 5, EmpoweredADRatio = 0.2, TowerMod = 0.6, ASDuration = 5, ASBonus = 40, BuffDuration = 3 },
        calc = {
            EmpoweredQAS = function(T, v, c) return (T.breakpoints(50, 3, {  })) * (0.01) end,
            QBonusDamage = function(T, v, c) return v("BaseDamage") + v("BaseADRatio") * T.totalAd() end,
            QTotalDamage = function(T, v, c) return v("BaseDamage") + 1 * T.totalAd() + v("BaseADRatio") * T.totalAd() end,
            EmpoweredQBonus = function(T, v, c) return T.breakpoints(35, 15, { { 9, 10, 0 } }) + v("EmpoweredADRatio") * T.totalAd() end,
            EmpoweredQTotalDamage = function(T, v, c) return T.breakpoints(35, 15, { { 9, 10, 0 } }) + 1 * T.totalAd() + v("EmpoweredADRatio") * T.totalAd() end,
        },
        pct = { EmpoweredQAS = true },
        fire = function(T, ctx)
            local p = T.state().p
            local emp = RE.spend(T, "Q")
            p.q = { left = T.frames(RE.Q_WINDOW), hits = RE.Q_HITS, first = true, emp = emp,
                    fx = T.vfx(emp and "Rengar_Q_Buf_Blade_Max" or "Rengar_Q_Buf_Blade", { model = true, track = RE.Q_WINDOW }) }
            T.vfx(emp and "Rengar_Q_Buf_Claw_Max" or "Rengar_Q_Buf_Claw", { model = true, track = RE.Q_WINDOW })
            T.vfx(emp and "Rengar_Q_Cas_Max" or "Rengar_Q_Cas", { model = true })
            T.play(emp and "sfx_Rengar_RengarQEmp_OnCast" or "sfx_Rengar_RengarQ_OnCast", 0.9)
            T.play("sfx_Rengar_RengarQ_buffactivate", 0.6)
            T.vo(emp and "vo_Rengar_RengarQEmp_cast3D" or "vo_Rengar_RengarQ_cast3D", 0.5)
            T.resetAttack()
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Battle Roar: TotalDamage magic within 450 (BonusMonsterDamage more off champions) and heals
    -- DamagePercentageHealed% of what he took in the last HealingWindow s. Empowered: TotalDamageEmpowered and his
    -- slows end
    W = {
        name = "Battle Roar", spell = "RengarW",
        kind = "self",
        cd = { 16, 16, 14.5, 13, 11.5, 10, 10 }, anim = "rengar_spell2", radius = RE.W_RADIUS,
        snd = { cast = false, mis = false, hit = false },
        dv = { BaseDamage = { 20, 50, 80, 110, 140, 170, 200 }, DamagePercentageHealed = 50, APRatio = 0.8, EmpoweredAPRatio = 0.8, HealingWindow = 1.5, CCImmuneDuration = 1.5, MonsterHealingMod = 100 },
        calc = {
            BonusMonsterDamage = function(T, v, c) return T.byLevel(65, 130) end,
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            TotalDamageEmpowered = function(T, v, c) return T.levelTable({ 50, 60, 70, 80, 90, 100, 110, 120, 130, 140, 150, 160, 170, 180, 190, 200, 210, 220 }) + v("EmpoweredAPRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local player, sp, r, p = ctx.player, ctx.sp, ctx.rank, T.state().p
            local emp = RE.spend(T, "W")
            T.vfx(emp and "Rengar_W_Max_Roar" or "Rengar_W_Roar", { model = true })
            T.play(emp and "sfx_Rengar_RengarWEmp_OnCast" or "sfx_Rengar_RengarW_OnCast", 0.9)
            T.vo(emp and "vo_Rengar_RengarWEmp_cast3D" or "vo_Rengar_RengarW_cast3D", 0.6)
            local dmg = T.calc(sp, emp and "TotalDamageEmpowered" or "TotalDamage", r)
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(RE.W_RADIUS))) do
                if not e.isGrid and T.validTarget(e) then
                    T.damage(player, e, dmg + (T.isChampion(e) and 0 or T.calc(sp, "BonusMonsterDamage", r)), "magic", true)
                    T.vfx(emp and "Rengar_W_Max_Tar" or "Rengar_W_Tar", { follow = e, height = T.midHeight(e) })
                end
            end
            local took, since = 0, T.frame() - T.frames(sp.dv.HealingWindow)
            for _, h in ipairs(p.hurt) do if h.at >= since then took = took + h.dmg end end
            if took > 0 then
                T.heal(player, took * sp.dv.DamagePercentageHealed / 100)
                T.vfx("Rengar_W_Heal", { model = true })
                T.play("sfx_Rengar_RengarWBuff_buffactivate", 0.6)
            end
            if emp then
                player:ClearEntityFlags(EntityFlag.FLAG_SLOW)
                T.vfx("Rengar_W_Max_Buf", { model = true, track = sp.dv.CCImmuneDuration })
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bola Strike: a bola (1000, 1500) to the first enemy: TotalDamage and a SlowAmount% slow for CCDuration s.
    -- Empowered: TotalEmpoweredDamage and a root
    E = {
        name = "Bola Strike", spell = "RengarE",
        kind = "custom",
        cd = { 10, 10, 10, 10, 10, 10, 10 }, cast = 0.25, anim = "rengar_spell3", range = RE.E_RANGE, width = RE.E_WIDTH, speed = RE.E_SPEED,
        snd = { cast = false, mis = false, hit = false },
        dv = { RevealDuration = 2, BaseDamage = { 10, 55, 100, 145, 190, 235, 280 }, SlowAmount = { 15, 30, 45, 60, 75, 90, 105 }, CCDuration = 1.75, BonusADRatio = 0.8 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("BonusADRatio") * T.bonusAd() end,
            TotalEmpoweredDamage = function(T, v, c) return T.breakpoints(50, 15, {  }) + v("BonusADRatio") * T.bonusAd() end,
        },
        fire = function(T, ctx)
            local player, sp, r = ctx.player, ctx.sp, ctx.rank
            local emp = RE.spend(T, "E")
            T.play(emp and "sfx_Rengar_RengarEEmp_OnCast" or "sfx_Rengar_RengarE_OnCast", 0.9)
            T.play(emp and "sfx_Rengar_RengarEEmpmis_OnMissileLaunch" or "sfx_Rengar_RengarE_missilelaunch", 0.8)
            T.vo(emp and "vo_Rengar_RengarEEmp_cast3D" or "vo_Rengar_RengarE_cast3D", 0.5)
            T.launch(ctx, { dir = ctx.dir, range = RE.E_RANGE, speed = RE.E_SPEED, width = RE.E_WIDTH, height = 80,
                vfx = emp and "Rengar_E_Max_Mis" or "Rengar_E_Mis",
                onArrive = function(T, c, e)
                    if e.isGrid or not T.validTarget(e) then return end
                    T.damage(player, e, T.calc(sp, emp and "TotalEmpoweredDamage" or "TotalDamage", r), "physical", true)
                    if emp then T.applyCc(e, { root = sp.dv.CCDuration }, r, player.Position)
                    else T.slow(e, T.val(sp.dv.SlowAmount, r) / 100, sp.dv.CCDuration) end
                    T.vfx(emp and "Rengar_E_Max_Tar" or "Rengar_E_Tar", { follow = e, height = T.midHeight(e), track = sp.dv.CCDuration })
                    T.play(emp and "sfx_Rengar_RengarEEmpmis_OnHit" or "sfx_Rengar_RengarE_hit", 0.9)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Thrill of the Hunt: RE.endR
    R = {
        name = "Thrill of the Hunt", spell = "RengarR",
        kind = "self",
        cd = { 100, 100, 90, 80, 80, 80, 80 }, cast = 0.25,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Rengar_RengarR_cast3D", voChance = 1,
        dv = { StealthDuration = { 8, 12, 16, 20, 24, 28, 32 }, EnemyDetectionRange = 1600, SelfVisionRange = { 2000, 2500, 3000, 3500, 4000, 4500, 5000 }, SelfRevealRange = 750, StealthMS = { 30, 40, 50, 60, 70, 80, 90 }, FadeTime = 2, ArmorShred = { 10, 15, 20, 25, 30, 35, 40 }, ArmorShredDuration = 4, LeapRange = 725 },
        calc = {
            BonusDamage = function(T, v, c) return 1 * T.totalAd() end,
        },
        fire = function(T, ctx)
            local p, sp, r = T.state().p, ctx.sp, ctx.rank
            RE.endR(T)
            local secs = T.val(sp.dv.StealthDuration, r)
            p.r = { left = T.frames(secs), fade = T.frames(sp.dv.FadeTime), fx = T.vfx("Rengar_R_Buf", { model = true, track = secs }) }
            T.buff("ThrillMs", { ms = T.val(sp.dv.StealthMS, r) / 100, seconds = secs })
            T.play("sfx_Rengar_RengarR_OnCast", 0.9)
            T.play("sfx_Rengar_RengarR_buffactivateheartbeat", 0.6)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "trophies", "killed" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { fero = 0, combat = 0, lastGain = 0, hurt = {}, trophies = 0, killed = {}, unseen = true } end,
        resource = function(T) local K = T.state(); return K and K.p.fero or 0, RE.MAX end,
        range = function(T, player, r)
            local p = T.state().p
            if RE.canLeap(T) then return math.max(r, D.R.dv.LeapRange) end
            if p.q and p.q.first then return r + RE.Q_RANGE end
            return r
        end,
        asBonus = function(T)
            local p = T.state().p
            return (p.q and p.q.hits > 0) and D.Q.dv.ASBonus / 100 or 0
        end,
        adBonus = function(T, player)
            local p = T.state().p
            if p.inAd or p.trophies <= 0 then return 0 end
            p.inAd = true
            local b = T.bonusAd(player)
            p.inAd = false
            return b * p.trophies * p.trophies / 100
        end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            local anim, snd
            if p.q and p.q.first then
                anim, snd = "rengar_attack4", p.q.emp and "sfx_Rengar_RengarQEmpAttack" or "sfx_Rengar_RengarQAttack"
            else
                local i = n % 3 + 1
                anim, snd = ({ "rengar_attack1", "rengar_attack2", "rengar_attack3" })[i], "sfx_Rengar_RengarBasicAttack" .. (i == 1 and "" or i)
                T.vo("vo_Rengar_RengarBasicAttack" .. (i == 1 and "" or i) .. "_cast3D", 0.1)
            end
            if RE.canLeap(T) and not t.isGrid and t.Position:Distance(player.Position) > T.lu(D.base.range) + t.Size + player.Size + 10 then
                RE.leap(T, player, t, anim, snd)
            end
            return anim, snd
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            p.unseen = false
            local q = p.q
            if not q then return end
            if q.first and not t.isGrid and T.validTarget(t) then
                q.first = false
                local sp = D.Q
                T.damage(player, t, T.calc(sp, q.emp and "EmpoweredQBonus" or "QBonusDamage", T.rank("Q")), "physical")
                T.vfx(q.emp and "Rengar_Q_Max_Tar" or "Rengar_Q_Tar", { follow = t, height = T.midHeight(t) })
                T.vfx("Rengar_Q_Strike", { follow = t, height = T.midHeight(t) })
                if q.emp then
                    T.buff("SavageryAs", { as = T.calc(sp, "EmpoweredQAS", T.rank("Q")), seconds = sp.dv.ASDuration })
                    T.vfx("Rengar_Q_AS_Buf", { model = true, track = sp.dv.ASDuration })
                end
            end
            q.hits = q.hits - 1
            if q.hits <= 0 then
                T.vfxStop(q.fx)
                T.play(q.emp and "sfx_Rengar_RengarQEmp_OnBuffDeactivate" or "sfx_Rengar_RengarQ_OnBuffDeactivate", 0.5)
                p.q = nil
            end
            T.recache()
        end,
        dealing = function(T, e, dmg) T.state().p.combat = T.frames(D.passive.dv.InCombatTimer); return dmg end,
        mitigate = function(T, player, dmg)
            local p = T.state().p
            p.combat = T.frames(D.passive.dv.InCombatTimer)
            p.unseen = false
            p.hurt[#p.hurt + 1] = { at = T.frame(), dmg = dmg }
            if #p.hurt > 30 then table.remove(p.hurt, 1) end
            return dmg
        end,
        onKill = function(T, player, npc)
            local p = T.state().p
            if not T.isChampion(npc) or p.trophies >= RE.TROPHIES then return end
            local key = npc.Type .. "." .. npc.Variant
            if p.killed[key] then return end
            p.killed[key] = true
            p.trophies = p.trophies + 1
            T.recache()
        end,
        ghost = function(T) local K = T.state(); return K ~= nil and K.p.camo == true end,
        tick = function(T, player)
            local p = T.state().p
            if p.combat > 0 then p.combat = p.combat - 1 end
            if p.fero > 0 and p.combat <= 0 and T.frame() - p.lastGain > T.frames(RE.STACK_LIFE) then RE.lose(T) end
            if p.q then
                p.q.left = p.q.left - 1
                if p.q.left <= 0 then T.vfxStop(p.q.fx); p.q = nil; T.recache() end
            end
            local r = p.r
            if r then
                r.left, r.fade = r.left - 1, r.fade - 1
                if r.fade == 0 then
                    p.camo = true
                    T.play("sfx_Rengar_RengarRstealth_start", 0.8)
                end
                if p.camo and T.frame() % 10 == 0 then
                    local near, nd
                    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(2500))) do
                        if not e.isGrid and T.validTarget(e) then
                            local d = e.Position:Distance(player.Position)
                            if d > T.lu(D.R.dv.SelfRevealRange) then e:AddConfusion(EntityRef(player), 15, false) end
                            if not nd or d < nd then near, nd = e, d end
                        end
                    end
                    if near and (not r.target or GetPtrHash(r.target) ~= GetPtrHash(near)) then
                        T.vfxStop(r.mark)
                        r.target = near
                        r.mark = T.vfx("Rengar_R_Primary_Target", { follow = near, height = T.midHeight(near) * 2, track = 999 })
                        T.play("sfx_Rengar_RengarRSecondaryTarget_start", 0.5)
                    end
                end
                if r.left <= 0 then RE.endR(T) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.unseen = true
            RE.endR(T)
        end,
    },
}) D = kit.def
