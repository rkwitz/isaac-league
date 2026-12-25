-- Milio. Numbers from ../reference/league/milio (scripts/champ_info.py milio), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local MI = {}
MI.P_SECONDS, MI.BURN_TICK = 4, 0.25           -- wiki: the enchantment lasts 4 s; the burn ticks every 0.25 s
MI.Q_WIDTH = 100                                -- the missile's radius 50 either side
MI.W_TICK = 0.25                                -- wiki: heals every 0.264 s over the 6 s

function MI.p(T) return T.state().p end

-- Fired Up!: his Abilities touching him (the only ally champion in Isaac) enchant his next Attack or Ability hit
function MI.enchant(T)
    local p = MI.p(T)
    T.vfxStop(p.fx)
    p.fired = T.frames(MI.P_SECONDS)
    p.fx = T.vfx("Milio_P_Aura_Buff", { model = true, track = MI.P_SECONDS })
end
function MI.fire(T, player, e)
    local p, pv = MI.p(T), D.passive.dv
    if (p.fired or 0) <= 0 or e.isGrid or not T.validTarget(e) then return end
    p.fired = 0
    T.vfxStop(p.fx)
    p.busy = true
    local burst = T.calc(D.passive, "ADBurstRatio", 1) * T.totalAd(player)
    if not T.isChampion(e) then burst = math.min(burst, pv.MaxMonsterDamage) end
    T.damage(player, e, burst, "magic", true)
    p.busy = false
    T.vfx("Milio_P_tar_big", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Milio_MilioP_hit", 0.8)
    T.play("sfx_Milio_MilioP_burn_buffactivate", 0.6)
    local h = GetPtrHash(e)
    local b = p.burns[h]
    if b then T.vfxStop(b.fx) end
    p.burns[h] = { e = e, left = T.frames(pv.BurnDuration), tick = 0,
                   per = T.calc(D.passive, "BurnDamage", 1) / (pv.BurnDuration / MI.BURN_TICK),
                   fx = T.vfx("Milio_P_Burn", { follow = e, height = T.midHeight(e), track = pv.BurnDuration }) }
end
function MI.tick(T, player)
    local p = MI.p(T)
    if (p.fired or 0) > 0 then
        p.fired = p.fired - 1
        if p.fired <= 0 then T.vfxStop(p.fx) end
    end
    p.busy = true
    for h, b in pairs(p.burns) do
        if not b.e:Exists() or b.e:IsDead() then p.burns[h] = nil; T.vfxStop(b.fx)
        else
            b.left, b.tick = b.left - 1, b.tick + 1
            if b.tick >= T.frames(MI.BURN_TICK) then b.tick = 0; T.damage(player, b.e, b.per, "magic", true) end
            if b.left <= 0 then p.burns[h] = nil; T.vfxStop(b.fx) end
        end
    end
    p.busy = false
    -- Cozy Campfire: the fuemigo follows him (the closest ally champion), heals, and re-enchants every 3 s
    local w = p.w
    if w then
        w.left, w.t = w.left - 1, w.t + 1
        if w.t % T.frames(MI.W_TICK) == 0 then
            T.heal(player, w.total * MI.W_TICK / D.W.dv.ZoneDuration)
        end
        if w.t % T.frames(D.W.dv.HealFrequencySeconds) == 0 then
            MI.enchant(T)
            T.vfx("Milio_W_AoE_Pulse_Buff", { model = true })
            T.play("sfx_Milio_MilioW_aoe_pulse_buffactivate", 0.5)
        end
        if w.left <= 0 then
            p.w = nil
            T.vfxStop(w.fx); T.vfxStop(w.zone)
            T.vfx("Milio_W_AoE_Death", { pos = player.Position })
        end
    end
end

-- Ultra Mega Fire Kick: the first enemy is knocked back (farther for non-champions) and the ball bounces past it,
-- landing FallTime later in FallRadius (larger for non-champions) for the damage and slow
function MI.kick(T, ctx)
    local sp, player = ctx.sp, ctx.player
    T.play("sfx_Milio_MilioQ_OnMissileLaunch", 0.8)
    local m = T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = sp.speed, width = MI.Q_WIDTH, height = 40,
        onArrive = function(T, c, t)
            local champ = T.isChampion(t)
            local dist = champ and sp.dv.KnockbackDistance or sp.dv.KnockbackMinionDistance
            local fall = champ and sp.dv.FallTime or sp.dv.MinionFallTime
            local radius = champ and sp.dv.FallRadius or sp.dv.MinionFallRadius
            T.vfx("Milio_Q_Tar", { follow = t, height = T.midHeight(t) })
            T.vfx("Milio_Q_Tar_Knockback", { follow = t, height = T.midHeight(t), track = fall })
            T.play(champ and "sfx_Milio_MilioQ1_hit_enemy" or "sfx_Milio_MilioQ1_hit_minion", 0.9)
            T.vo("vo_Milio_MilioQ_hit3D", 0.3)
            local land = t.Position + c.dir * T.lu(dist + sp.dv.ImpactAdjustment)
            local room = Game():GetRoom()
            local tl, br = room:GetTopLeftPos(), room:GetBottomRightPos()
            land = Vector(math.max(tl.X, math.min(br.X, land.X)), math.max(tl.Y, math.min(br.Y, land.Y)))
            if not t:IsBoss() then
                T.knockUp(t, fall)
                T.knockback(t, t.Position - c.dir, dist)
            else
                T.stun(t, fall)
            end
            MI.p(T).falls[#MI.p(T).falls + 1] = { pos = land, left = T.frames(fall), radius = radius, rank = c.rank,
                warn = T.vfx("Milio_Q_Tar_Knockback_Warning_Red", { pos = land, track = fall }),
                ball = T.vfx("Milio_Q_Kick_Mis_Air", { pos = land, height = 80, track = fall }) }
        end })
    m.onEnd = function(T, c, pos)
        T.vfx("Milio_Q_Mis_Dissolve", { pos = pos })
        T.vo("vo_Milio_MilioQ_miss3D", 0.2)
    end
end
function MI.fallTick(T, player)
    local p, sp = MI.p(T), D.Q
    for i = #p.falls, 1, -1 do
        local f = p.falls[i]
        f.left = f.left - 1
        if f.left <= 0 then
            table.remove(p.falls, i)
            T.vfxStop(f.warn); T.vfxStop(f.ball)
            T.vfx("Milio_Q_AoE_Hit_Tar", { pos = f.pos })
            T.play("sfx_Milio_MilioQ2_hit", 0.9)
            for _, e in ipairs(T.enemiesNear(f.pos, T.lu(f.radius))) do
                if not e.isGrid and T.validTarget(e) then
                    T.damage(player, e, T.calc(sp, "Damage", f.rank), "magic", true)
                    T.slow(e, T.calc(sp, "SlowAmountPercent", f.rank), sp.dv.SlowDuration)
                end
            end
        end
    end
end

local kit = T.define("milio", {
    base = { hp = 560, hpLvl = 88, regen = 0, regenLvl = 0.5, ad = 48, adLvl = 3.2, armor = 26, armorLvl = 4.6, mr = 30, mrLvl = 1.3, ms = 330, range = 525, as = 0.625, asLvl = 0.03, windupOffset = 0 },
    mana = { 365, 43, 2.3, 0.08 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle01", run = "run_alt_6", death = "death", runSpeed = 410.3,   -- the run clip's own speed (feet) x skin scale
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            attack1 = 0.37, attack1_settle = 2.37, attack2 = 0.37, attack2_settle = 2.37,
            attack3 = 2.03, attack4 = 2.07, attack_crit = 2.17, channel = 1.37,
            channel_wndup = 0.83, dance_intro = 1.1, dance_loop = 3.13, death = 4.03,
            idle01 = 1.87, idle_variant = 2.03, idlein_7 = 1.6, intro_idle_variant = 0.43,
            joke = 5.63, joke_loop = 1.07, knockup = 1.37, laugh_intro = 4.37,
            laugh_loop = 3.7, recall = 8.7, respawn = 3.2, run_alt_2 = 0.97,
            run_alt_6 = 1.3, run_fast = 1.3, run_in_ability = 2.03, ["spell1_-1"] = 0.47,
            ["spell1_-180"] = 0.47, ["spell1_-90"] = 0.47, spell1_0 = 0.47, spell1_180 = 0.47,
            spell1_90 = 0.47, spell1_hit = 0.9, spell1_idle_in = 1.1, spell2_base = 0.67,
            spell2_idle_in = 1, spell3_moving_a = 1.27, spell3_moving_b = 1.3, spell3_moving_c = 1.3,
            spell3_still_a = 1, spell3_still_b = 1, spell3_still_c = 1, spell3_to_idle = 1.7,
            spell4 = 0.83, spell4_idle_in = 1, stun = 1.37, taunt_intro = 1.43,
            taunt_loop = 4.83, winddown = 2.17,
        },
        impact = { attack1 = 11, attack2 = 11, attack_crit = 10 },   -- castFrame (attack1/2 are only the windup: the ball leaves at their end)
    },
    attack = {
        anims = { "attack1", "attack2" }, crit = "attack_crit",
        snd = { "sfx_Milio_MilioBasicAttack", "sfx_Milio_MilioBasicAttack2" },
        missile = { vfx = "Milio_BA_mis_buddy", speed = 1900 },
        hit = "Milio_BA_Tar", critHit = "Milio_BA_Crit_Tar",
    },
    greet = "vo_Milio_FirstEncounter3DGeneral",
    killVo = "vo_Milio_Kill3DGeneral",
    -- Fired Up!: MI.enchant (W, E, R on himself), MI.fire on his next damage (the dealing hook), the burn in MI.tick
    passive = {
        name = "Fired Up!",
        dv = { MaxMonsterDamage = 100, BurnDuration = 1.5, BaseDamageStart = 10, BaseDamageEnd = 50 },
        calc = {
            ADBurstRatio = function(T, v, c) return T.breakpoints(0.07, 0, { { 6, 0, 0.04 }, { 9, 0, 0.04 } }) end,
            BurnDamage = function(T, v, c) return T.byLevel(v("BaseDamageStart"), v("BaseDamageEnd")) + 0.2 * T.ap() end,
        },
        pct = { ADBurstRatio = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ultra Mega Fire Kick: MI.kick, MI.fallTick
    Q = {
        name = "Ultra Mega Fire Kick", spell = "MilioQ",
        kind = "custom",
        cd = 10, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, anim = "spell1_0", range = 1200, speed = 1200,
        snd = { cast = "sfx_Milio_MilioQ_OnCast", mis = false, hit = false },
        vfx = { mis = "Milio_Q_Kick_Mis", cast = "Milio_Q_Cas" },
        vo = "vo_Milio_MilioQ_cast3D", voChance = 0.4,
        dv = { SlowAmount = { 0.35, 0.4, 0.45, 0.5, 0.55, 0.6, 0.65 }, SlowDuration = 1.5, FallDamage = { 20, 80, 140, 200, 260, 320, 380 }, FallTime = 0.8, FallRadius = 250, KnockbackDistance = 140, KnockbackMinionDistance = 340, ImpactAdjustment = 50, ExtraVisionDuration = 1.25, MinionFallRadius = 275, MinionFallTime = 0.9, RefundRatio = 0.5 },
        calc = {
            Damage = function(T, v, c) return v("FallDamage") + 1.2 * T.ap() end,
            SlowAmountPercent = function(T, v, c) return v("SlowAmount") + 0.0005 * T.ap() end,
        },
        pct = { SlowAmountPercent = true },
        fire = function(T, ctx) MI.kick(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Cozy Campfire: the fuemigo follows Milio (the only ally champion); heal, range and enchant in MI.tick
    W = {
        name = "Cozy Campfire", spell = "MilioW",
        kind = "self",
        cd = { 29, 29, 27, 25, 23, 21, 19 }, cost = { 90, 100, 110, 120, 130, 140 }, cast = 0.25, anim = "spell2_base",
        snd = { cast = "sfx_Milio_MilioW_buffactivate", mis = false, hit = false },
        vfx = { cast = "Milio_W_Entry" },
        vo = "vo_Milio_MilioW_cast3D", voChance = 0.4,
        dv = { ZoneDuration = 6, Radius = 350, RangePctIncrease = { 0.075, 0.1, 0.125, 0.15, 0.175, 0.2, 0.225 }, HealFrequencySeconds = 3, TotalHealingOverTime = { 50, 70, 90, 110, 130, 150, 170 }, HealAPRatio = 0.15 },
        calc = {
            RangePercent = function(T, v, c) return v("RangePctIncrease") end,
            HealingOverTime = function(T, v, c) return v("TotalHealingOverTime") + v("HealAPRatio") * T.ap() end,
        },
        pct = { RangePercent = true },
        fire = function(T, ctx)
            local p, sp = MI.p(T), ctx.sp
            if p.w then T.vfxStop(p.w.fx); T.vfxStop(p.w.zone) end
            p.w = { left = T.frames(sp.dv.ZoneDuration), t = 0, rank = ctx.rank, total = T.calc(sp, "HealingOverTime", ctx.rank),
                    fx = T.vfx("Milio_W_Buddy", { model = true, track = sp.dv.ZoneDuration }),
                    zone = T.vfx("Milio_W_AoE_OnGoing", { model = true, track = sp.dv.ZoneDuration }) }
            T.vfx("Milio_W_Buff_Overhead", { model = true, track = sp.dv.ZoneDuration })
            T.play("sfx_Milio_MilioW_target_buffactivate", 0.6)
            MI.enchant(T)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Warm Hugs: on himself; two charges, the shields and speed stack
    E = {
        name = "Warm Hugs", spell = "MilioE",
        kind = "self",
        cd = 0.5, cost = { 50, 60, 70, 80, 90, 100 }, cast = 0, anim = "spell3_still_a",
        charges = 2, chargeCd = "AmmoRechargeTime",
        snd = { cast = "sfx_Milio_MilioE_buffactivate", mis = false, hit = false },
        vo = "vo_Milio_MilioE_cast3D", voChance = 0.3,
        dv = { MoveSpeedAmount = { 0.1, 0.12, 0.14, 0.16, 0.18, 0.2, 0.22 }, MoveSpeedDuration = 2.5, ShieldBase = { 15, 45, 75, 105, 135, 165, 195 }, DecayDelay = 0.15, AmmoRechargeTime = { 17, 17, 16, 15, 14, 13, 12 } },
        calc = {
            ShieldCalc = function(T, v, c) return v("ShieldBase") + 0.45 * T.ap() end,
        },
        fire = function(T, ctx)
            local sp = ctx.sp
            T.shield(T.calc(sp, "ShieldCalc", ctx.rank), sp.dv.MoveSpeedDuration)
            local name = T.hasBuff("Warm Hugs") and "Warm Hugs 2" or "Warm Hugs"
            T.buff(name, { ms = T.val(sp.dv.MoveSpeedAmount, ctx.rank), seconds = sp.dv.MoveSpeedDuration })
            T.vfx(name == "Warm Hugs" and "Milio_E_ShieldBuf_Self" or "Milio_E_ShieldBuf_Stack", { model = true, track = sp.dv.MoveSpeedDuration })
            MI.enchant(T)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Breath of Life: heals him; Isaac's monsters put no crowd control on him to cleanse, and tenacity has nothing to shorten
    R = {
        name = "Breath of Life", spell = "MilioR",
        kind = "self",
        cd = { 160, 160, 145, 130, 70, 40, 10 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.713, castMove = 0, anim = "spell4",
        snd = { cast = "sfx_Milio_MilioR_OnCast", mis = false, hit = false },
        vfx = { cast = "Milio_R_Cast" },
        vo = "vo_Milio_MilioR_cast3D", voChance = 0.6,
        dv = { HealBase = { 50, 150, 250, 350, 450, 550, 650 }, TenacityDuration = 3, TenacityAmount = 0.65, HealFXDelay = 0.1 },
        calc = {
            HealCalc = function(T, v, c) return v("HealBase") + 0.5 * T.ap() end,
        },
        fire = function(T, ctx)
            local sp = ctx.sp
            T.vfx("Milio_R_AoE", { pos = ctx.player.Position })
            T.vfx("Milio_R_Tar", { model = true })
            T.vfx("Milio_R_Tenacity", { model = true, track = sp.dv.TenacityDuration })
            T.play("sfx_Milio_MilioR_hit", 0.8)
            T.heal(ctx.player, T.calc(sp, "HealCalc", ctx.rank))
            MI.enchant(T)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { burns = {}, falls = {}, fired = 0 } end,
        newRoom = function(T)
            local p = MI.p(T)
            for _, b in pairs(p.burns) do T.vfxStop(b.fx) end
            p.burns, p.falls = {}, {}
            if p.w then
                p.w.fx = T.vfx("Milio_W_Buddy", { model = true, track = p.w.left / T.FPS })
                p.w.zone = T.vfx("Milio_W_AoE_OnGoing", { model = true, track = p.w.left / T.FPS })
            end
        end,
        dealing = function(T, e, dmg, kind, isAuto)
            local p = MI.p(T)
            if not p.busy and (p.fired or 0) > 0 then MI.fire(T, T.player(), e) end
        end,
        range = function(T, player, r)
            local K = T.state()
            if K and K.p.w then return r + D.base.range * T.val(D.W.dv.RangePctIncrease, K.p.w.rank) end
        end,
        tick = function(T, player)
            MI.tick(T, player)
            MI.fallTick(T, player)
        end,
    },
}) D = kit.def
