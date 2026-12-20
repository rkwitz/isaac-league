-- Garen. Numbers from ../reference/league/garen (scripts/champ_info.py garen), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...
local P = {}
-- TODO calculation parts not translated: BuffCounterByNamedDataValueCalculationPart

local kit = T.define("garen", {
    base = { hp = 690, hpLvl = 98, regen = 8, regenLvl = 0.5, ad = 69, adLvl = 4.5, armor = 38, armorLvl = 4.2, mr = 32, mrLvl = 1.55, ms = 340, range = 175, as = 0.625, asLvl = 0.0365, windupOffset = -0.12 },
    anims = {
        idle = "garen_2013_idle1", run = "garen_2013_run", death = "garen_2013_death", runSpeed = 532,   -- the run clip's own speed (feet) x skin scale
        spawn = "garen_2013_respawn",   -- played in the recall arrival beam
        len = {
            garen_2013_attack_01 = 2.03, garen_2013_attack_02 = 2.03, garen_2013_channel = 1.03, garen_2013_channelin = 1.03,
            garen_2013_crit = 2.03, garen_2013_dance = 2.7, garen_2013_dance_loop = 4.7, garen_2013_death = 4.33,
            garen_2013_idle1 = 2.17, garen_2013_idle2 = 2.7, garen_2013_idle3 = 1.43, garen_2013_idle_leadin = 2.77,
            garen_2013_joke = 1.53, garen_2013_joke_loop = 1.77, garen_2013_laugh = 2.77, garen_2013_recall = 7.7,
            garen_2013_recall_leadout = 1.37, garen_2013_recall_loop = 5.53, garen_2013_respawn = 0.97, garen_2013_run = 0.97,
            garen_2013_run_fast = 1.3, garen_2013_run_haste = 1.63, garen_2013_run_spell1 = 1.37, garen_2013_spell1 = 1.03,
            garen_2013_spell4 = 1.6, garen_2013_taunt = 5.03, ["garen_base_spell3_-180"] = 3.03, ["garen_base_spell3_-90"] = 3.03,
            garen_base_spell3_0 = 3.03, garen_base_spell3_180 = 3.03, garen_base_spell3_90 = 3.03,
        },
        impact = { garen_2013_attack_01 = 10, garen_2013_attack_02 = 10, garen_2013_crit = 8 },   -- castFrame
    },
    attack = {
        anims = { "garen_2013_attack_01", "garen_2013_attack_02" }, crit = "garen_2013_crit",
        snd = { "sfx_Garen_GarenBasicAttack", "sfx_Garen_GarenBasicAttack2" },
        hit = "Garen_AA_Tar", critHit = "Garen_Crit_Tar",
    },
    greet = "vo_Garen_Move2DStandard",
    killVo = "vo_Garen_Laugh3DGeneral",
    -- Perseverance: out of combat for 8 s (no hits taken), he regenerates a share of max health every 5 s
    passive = {
        name = "Perseverance",
        dv = { DamageTimer = 8 },
        calc = {
            RegenCalc = function(T, v, c) return (T.breakpoints(1.5, 0.2, { { 7, 0.8, 0 }, { 14, 0.4, 0 } })) * (0.01) end,
        },
        pct = { RegenCalc = true },
        tip = "League's tooltip text (taken out of the history)",
        ready = function(T) local p = T.state().p; return T.frame() - (p.hurt or -9999) >= T.frames(8) end,
    },
    -- Decisive Strike: a burst of move speed, and his next attack (within 4.5 s) leaps in for TotalDamage instead of
    -- his attack damage. League's silence has nothing to stop in Isaac's monsters.
    Q = {
        name = "Decisive Strike", spell = "GarenQ",
        kind = "self",
        cd = 8,
        dv = { BaseDamage = { 0, 30, 60, 90, 120, 150, 180 }, SilenceDuration = 1.5, MovementSpeedDuration = { 0.85, 1.4, 1.95, 2.5, 3.05, 3.6, 4.15 }, MovementSpeedAmount = 0.35, AttackWindow = 4.5, tADRatio = 1.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("tADRatio") * T.totalAd() end,
        },
        self = { buff = { ms = 0.35, seconds = { 0.85, 1.4, 1.95, 2.5, 3.05, 3.6, 4.15 } } },
        snd = { cast = "sfx_Garen_GarenQ_OnCast", mis = false, hit = false },
        vo = "vo_Garen_GarenQ_cast3D",
        empower = {
            seconds = 4.5, range = 50, dmgType = "physical", anim = "garen_2013_spell1", snd = "sfx_Garen_GarenQAttack",
            -- the attack already deals his AD: the strike adds the rest of TotalDamage
            dmg = function(T, rank, ctx) return math.max(0, T.calc(ctx.sp, "TotalDamage", rank) - T.totalAd()) end,
            onHit = function(T, ctx, e)
                T.vfx("Garen_Q_Tar", { follow = e, height = T.midHeight(e) })
                T.vfx("Garen_Q_Silence", { follow = e, height = T.midHeight(e) * 2 })
                T.vo("vo_Garen_GarenQAttack_cast3D", 0.5)
                local K = T.state()
                T.vfxStop(K.p.qBuf); K.p.qBuf = nil
            end,
        },
        onFire = function(T, ctx)
            local K = T.state()
            T.play("sfx_Garen_GarenQ_OnBuffActivate", 0.8)
            T.vfx("Garen_Q_Cas", { model = true })
            K.p.qBuf = T.vfx("Garen_Q_Buf", { model = true })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Courage: 4 s of damage reduction, and a shield for the first 0.75 s. (Its passive resists only count with League
    -- items in Isaac, where armor and magic resist come from items.)
    W = {
        name = "Courage", spell = "GarenW",
        kind = "self",
        cd = { 22, 22, 19.5, 17, 14.5, 12, 12 },
        dv = { DRPercent = { 0.21, 0.25, 0.29, 0.33, 0.37, 0.41, 0.45 }, DRDuration = 4, UpfrontTenacity = 0.6, UpfrontDuration = 0.75, ShieldHealthRatio = 0.18, BaseShield = { 45, 65, 85, 105, 125, 145, 165 } },
        calc = {
            TotalShield = function(T, v, c) return v("BaseShield") + v("ShieldHealthRatio") * T.bonusHp() end,
        },
        snd = { cast = "sfx_Garen_GarenW_OnCast", mis = false, hit = false },
        vo = "vo_Garen_GarenW_cast3D",
        fire = function(T, ctx)
            local sp, r, K = ctx.sp, ctx.rank, T.state()
            T.shield(T.calc(sp, "TotalShield", r), T.calc(sp, "UpfrontDuration", r))
            T.buff("W", { dr = T.calc(sp, "DRPercent", r), seconds = T.calc(sp, "DRDuration", r),
                onEnd = function() T.play("sfx_Garen_GarenW_OnBuffDeactivate", 0.7); T.vfxStop(K.p.wFx); K.p.wFx = nil end })
            T.play("sfx_Garen_GarenW_OnBuffActivate", 0.8)
            T.vfx("Garen_W_Cas", { model = true })
            K.p.wFx = T.vfx("Garen_W_Buff", { model = true })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Judgment: spins for 3 s while moving, hitting everything within 325 seven times (one more per 25% bonus attack
    -- speed); the nearest enemy takes 25% more. Press E again to stop early. The cooldown starts when it ends.
    E = {
        name = "Judgment", spell = "GarenE",
        kind = "self", cdAfter = true,
        cd = { 9, 9, 8.25, 7.5, 6.75, 6, 6 }, radius = 325,
        dv = { NumTicks = 7, ASPerTick = 0.25, BaseDamagePerTick = { 1, 4, 7, 10, 13, 16, 19 }, ADRatioPerTick = { 0.37, 0.4, 0.43, 0.46, 0.49, 0.52, 0.55 }, Duration = 3, NearestEnemyBonus = 0.25 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamagePerTick") + v("ADRatioPerTick") * T.totalAd() end,
            NumberOfStrikes = function(T, v, c) return v("NumTicks") + math.floor(T.bonusAs() / v("ASPerTick")) end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        vfx = { hit = "Garen_E_Tar" },
        snd = { cast = "sfx_Garen_GarenE_OnCast", mis = false, hit = "sfx_Garen_GarenE_hit" },
        vo = "vo_Garen_GarenE_cast3D",
        fire = function(T, ctx)
            local sp, r, K = ctx.sp, ctx.rank, T.state()
            local n = T.calc(sp, "NumberOfStrikes", r)
            local secs = T.calc(sp, "Duration", r)
            T.play("sfx_Garen_GarenE_OnBuffActivate", 0.8)
            K.p.spinFx = T.vfx("Garen_E_Spin", { model = true })
            local every = math.max(1, T.frames(secs / n))
            local ch
            ch = T.channel({ seconds = secs, anim = "garen_base_spell3_0",
                onTick = function()
                    if ch.left % every ~= 0 then return end
                    local player = ctx.player
                    ctx.hits, ctx.hitSnd = {}, nil
                    local list = T.enemiesNear(player.Position, T.lu(sp.radius))
                    local near, nd = nil, math.huge
                    for _, e in ipairs(list) do
                        local d = e.Position:Distance(player.Position)
                        if not e.isGrid and d < nd then near, nd = e, d end
                    end
                    for _, e in ipairs(list) do T.hit(ctx, e, e == near and 1 + T.calc(sp, "NearestEnemyBonus", r) or 1) end
                end,
                onEnd = function()
                    T.state().s.E.recast = nil
                    T.vfxStop(K.p.spinFx); K.p.spinFx = nil
                    T.play("sfx_Garen_GarenE_OnBuffDeactivate", 0.7)
                    T.startCd("E")
                end })
            K.s.E.recast = { left = T.frames(secs) + 2 }
        end,
        recast = function(T, rc, player, aim)   -- stop spinning
            T.vfx("Garen_E_Cancel", { model = true })
            T.endChannel("recast")
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Demacian Justice: on an enemy within 400, BaseDamage plus a share of its missing health as true damage
    R = {
        name = "Demacian Justice", spell = "GarenR",
        kind = "target",
        cd = { 120, 120, 100, 80, 120, 120, 120 }, cast = 0.435, anim = "garen_2013_spell4", range = 400,
        dv = { BaseDamage = { 50, 125, 200, 275, 350, 425, 500 }, ExecuteDamage = { 0.2, 0.25, 0.3, 0.35, 0.4, 0.45, 0.5 } },
        dmg = function(T, rank, ctx, e)
            local sp = ctx.sp
            local hpUnit = T.DMG_PER_LEAGUE * T.C.damageScale   -- Isaac HP per League HP
            local missing = e.isGrid and 0 or T.pctHp(e, math.max(0, e.MaxHitPoints - e.HitPoints)) / hpUnit
            return T.calc(sp, "BaseDamage", rank) + T.calc(sp, "ExecuteDamage", rank) * missing
        end,
        dmgType = "true",
        snd = { cast = "sfx_Garen_GarenR_OnCast", mis = false, hit = "sfx_Garen_GarenR_OnHit" },
        vo = "vo_Garen_GarenR_cast3D", voChance = 1,
        onFire = function(T, ctx)
            if ctx.target and ctx.target:Exists() then
                T.vfx("Garen_R_Sword_Tar", { pos = ctx.target.Position })
                T.vfx("Garen_R_Tar_Impact", { follow = ctx.target, height = T.midHeight(ctx.target) })
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { hurt = -9999, regen = 0 } end,
        onDamage = function(T) T.state().p.hurt = T.frame() end,
        tick = function(T, player)
            local K = T.state()
            local p = K.p
            if p.qBuf and not K.empower then T.vfxStop(p.qBuf); p.qBuf = nil end   -- the empowered attack ran out
            p.regen = (p.regen or 0) + 1
            if p.regen >= T.frames(5) then
                p.regen = 0
                if T.frame() - p.hurt >= T.frames(8) and T.H.hp < T.maxHp(player) then
                    T.heal(player, T.maxHp(player) * T.calc(P.def, "RegenCalc", 1))
                    T.vfx("Garen_P_Heal", { model = true })
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.qBuf, p.wFx, p.spinFx = nil, nil, nil   -- cleared with the room's effects
        end,
    },
})
P.def = kit.def.passive
