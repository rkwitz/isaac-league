-- Darius. Numbers from ../reference/league/darius (scripts/champ_info.py darius), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D
local function Stacks(T, e)
    local K = T.state()
    local b = K and K.p.bleed and K.p.bleed[GetPtrHash(e)]
    return b and b.stacks or 0
end
-- Noxian Might: bonus AD for 5 s, every hit applying all 5 stacks
local function Might(T)
    local K = T.state()
    if not T.hasBuff("P") then
        T.play("sfx_Darius_DariusHemoMax_OnBuffActivate", 0.9)
        T.vo("vo_Darius_Spell3DPMax", 0.7)
        T.vfxStop(K.p.mightFx)
        K.p.mightFx = T.vfx("Darius_P_enraged", { model = true })
    end
    T.buff("P", { seconds = D.passive.dv.BleedDuration, onEnd = function()
        T.vfxStop(K.p.mightFx); K.p.mightFx = nil
    end })
    T.recache()
end
local function Bleed(T, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p = T.state().p
    local pv = D.passive.dv
    local h = GetPtrHash(e)
    local b = p.bleed[h]
    if not b then b = { e = e, stacks = 0, tick = 0 }; p.bleed[h] = b end
    b.stacks = T.hasBuff("P") and pv.MaxStacks or math.min(pv.MaxStacks, b.stacks + 1)
    b.left = T.frames(pv.BleedDuration)
    T.vfxStop(b.fx)
    b.fx = T.vfx("Darius_hemo_counter_0" .. tostring(b.stacks), { follow = e, height = T.midHeight(e) * 2.2 })
    if b.stacks >= pv.MaxStacks then Might(T) end
end
-- Apprehend's pull: a short slide to his feet
local function K_pull(T, e, to)
    T.state().p.pull = { e = e, from = e.Position, to = to, t = 0, total = T.frames(0.25) }
end
local kit = T.define("darius", {
    base = { hp = 652, hpLvl = 114, regen = 10, regenLvl = 0.95, ad = 64, adLvl = 5, armor = 37, armorLvl = 5.2, mr = 32, mrLvl = 2.05, ms = 340, range = 175, as = 0.625, asLvl = 0.01, windupOffset = -0.1 },
    mana = { 263, 58, 1.32, 0.07 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "darius_idle1", run = "darius_run", death = "darius_death", runSpeed = 361.4,   -- the run clip's own speed (feet) x skin scale
        len = {
            darius_attack1 = 1.37, darius_attack2 = 1.6, darius_channel = 4.3, darius_channelwindup = 2.03,
            darius_crit = 1.47, darius_dance = 7.03, darius_death = 1, darius_idle1 = 4.03,
            darius_idle2 = 3.23, darius_joke = 6.77, darius_laugh = 2.2, darius_recall = 10.03,
            darius_run = 2.3, darius_spell1 = 0.57, darius_spell1_in = 0.83, darius_spell2 = 1.7,
            darius_spell2_idle = 4.03, darius_spell2_run = 2.3, darius_spell3 = 0.8, darius_spell4 = 1.37,
            darius_taunt = 4.2,
        },
        impact = { darius_attack1 = 11, darius_attack2 = 9, darius_crit = 9 },   -- castFrame
    },
    attack = {
        anims = { "darius_attack1", "darius_attack2" }, crit = "darius_crit",
        snd = { "sfx_Darius_DariusBasicAttack", "sfx_Darius_DariusBasicAttack2" },
        hit = "Darius_BA", critHit = "Darius_BA_Crit",
    },
    greet = "vo_Darius_Move2DStandard",
    killVo = "vo_Darius_Laugh3DGeneral",
    -- Hemorrhage: attacks and ability hits bleed BleedDamagePerStack over 5 s, stacking to 5. At 5 stacks (or a kill
    -- with Noxian Guillotine) Noxian Might: NoxianMightBonusAD for 5 s, and every hit applies all 5 stacks.
    passive = {
        name = "Hemorrhage",
        dv = { MonsterMod = 2.5, SecondsPerTick = 1.26, BleedDuration = 5, MaxStacks = 5 },
        calc = {
            BleedDamagePerStack = function(T, v, c) return T.byLevel(13, 30) + 0.3 * T.bonusAd() end,
            NoxianMightBonusAD = function(T, v, c) return T.breakpoints(30, 5, { { 11, 10, 0 }, { 14, 25, 0 } }) end,
        },
        tip = "League's tooltip text (taken out of the history)",
        ready = function(T) return T.hasBuff("P") end,
    },
    -- Decimate: hefts the axe for 0.75 s (he can still move), then swings: the blade (205 to 460) deals BladeDamage
    -- and bleeds, the handle (inside 205) 35% and doesn't; each champion (Isaac's bosses and champion monsters) the
    -- blade hits heals 17% of his missing health, up to 51%. Windup and radii are League's wiki numbers (scripted).
    Q = {
        name = "Decimate", spell = "DariusCleave",
        kind = "self",
        cd = { 10, 9, 8, 7, 6, 5, 5 }, cost = { 25, 30, 35, 40, 45, 50 },
        dv = { MissingHealthHeal = 17, TotalADRatio = { 90, 100, 110, 120, 130, 140, 150 }, BaseDamage = { 10, 50, 80, 110, 140, 170, 200 }, InnerCircleDamagePercent = 35, MissingHealPercent = 51, Windup = 0.75, InnerRadius = 205, OuterRadius = 460 },
        calc = {
            BladeDamage = function(T, v, c) return v("BaseDamage") + ((v("TotalADRatio")) * (0.01)) * T.totalAd() end,
            HandleDamage = function(T, v, c) return (c("BladeDamage")) * (0.35) end,
        },
        dmg = { calc = "BladeDamage", type = "physical" },
        vfx = { hit = "Darius_Q_tar" },
        snd = { cast = "sfx_Darius_DariusCleave_OnCast", mis = false, hit = "sfx_Darius_DariusCleave_hit_outter" },
        vo = "vo_Darius_DariusCleave_cast3D",
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            T.vfx("Darius_Q_Ring_Windup", { model = true })
            T.channel({ seconds = T.calc(sp, "Windup", r), anim = "darius_spell1_in", once = true,
                onEnd = function(_, ch, reason)
                    if reason then return end
                    T.playAction("darius_spell1", 1, nil, true)
                    T.vfx("Darius_Q_Ring", { pos = player.Position })
                    T.vfx("darius_Q_aoe_cast", { pos = player.Position })
                    T.play("sfx_Darius_DariusQCast_OnBuffDeactivate", 0.8)
                    ctx.hits, ctx.hitSnd = {}, nil
                    local inner, outer = T.lu(T.calc(sp, "InnerRadius", r)), T.lu(T.calc(sp, "OuterRadius", r))
                    local champs, innerHit = 0, false
                    for _, e in ipairs(T.enemiesNear(player.Position, outer)) do
                        if not e.isGrid then
                            if e.Position:Distance(player.Position) - (e.Size or 10) < inner then
                                T.damage(player, e, T.calc(sp, "HandleDamage", r), "physical")
                                T.vfx("Darius_Q_tar_inner", { follow = e, height = T.midHeight(e) })
                                innerHit = true
                            else
                                T.hit(ctx, e)
                                if T.isChampion(e) then champs = champs + 1 end
                            end
                        end
                    end
                    if innerHit then T.play("sfx_Darius_DariusCleave_hit_inner", 0.8) end
                    if champs > 0 then
                        local share = math.min(T.calc(sp, "MissingHealPercent", r), champs * T.calc(sp, "MissingHealthHeal", r)) / 100
                        T.heal(player, (T.maxHp(player) - T.H.hp) * share)
                        T.vfx("Darius_Q_Heal", { model = true })
                    end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Crippling Strike: the next attack deals EmpoweredAttackDamage and slows 90% for 1 s; a kill refunds its mana and
    -- half its cooldown
    W = {
        name = "Crippling Strike", spell = "DariusNoxianTacticsONH",
        kind = "self",
        cd = 5, cost = 40,
        dv = { SlowPercent = 90, PercentCDRefund = 50, ADRatio = { 1.5, 1.4, 1.45, 1.5, 1.55, 1.6, 1.65 }, SlowDuration = 1 },
        calc = {
            EmpoweredAttackDamage = function(T, v, c) return (v("ADRatio")) * T.totalAd() end,
        },
        snd = { cast = "sfx_Darius_DariusNoxianTacticsONH_OnCast", mis = false, hit = false },
        vo = "vo_Darius_DariusNoxianTacticsONH_cast3D",
        empower = {
            seconds = 4, anim = "darius_spell2", snd = "sfx_Darius_DariusNoxianTacticsONHAttack", dmgType = "physical",
            dmg = function(T, rank, ctx) return T.calc(ctx.sp, "EmpoweredAttackDamage", rank) - T.totalAd() end,
            onHit = function(T, ctx, e)
                local K = T.state()
                T.slow(e, T.calc(ctx.sp, "SlowPercent", ctx.rank) / 100, T.calc(ctx.sp, "SlowDuration", ctx.rank))
                T.vfx("Darius_W_tar", { follow = e, height = T.midHeight(e) })
                T.vfxStop(K.p.wFx); K.p.wFx = nil
                K.p.wMark = { e = GetPtrHash(e), frame = T.frame() }
            end,
        },
        fire = function(T, ctx)
            local K = T.state()
            T.play("sfx_Darius_DariusNoxianTacticsONH_OnBuffActivate", 0.8)
            T.vfxStop(K.p.wFx)
            K.p.wFx = T.vfx("Darius_W_weapon_01", { model = true, bone = "Buffbone_Glb_Weapon_1" })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Apprehend: hooks everything in a 50° cone out to 535 towards him, a short knock-up and 40% slow for 1 s. (Its
    -- passive armor penetration: Isaac's monsters have no armor.) Bosses aren't pulled.
    E = {
        name = "Apprehend", spell = "DariusAxeGrabCone",
        kind = "cone",
        cd = { 26, 26, 23.5, 21, 18.5, 16, 16 }, cost = { 70, 60, 50, 40, 30, 20 }, cast = 0.25, anim = "darius_spell3", range = 535, angle = 50,
        vfx = { hit = "Darius_E_tar" },
        dv = { PassivePercentArmorPen = { 20, 20, 25, 30, 35, 40, 45 }, SlowPercent = 40, SlowDuration = 1 },
        cc = { slow = { 0.4, 1 }, knockup = 0.25 },
        snd = { cast = "sfx_Darius_DariusAxeGrabCone_OnCast", mis = false, hit = "sfx_Darius_DariusAxeGrabCone_OnHit" },
        onHit = function(T, ctx, e)
            if e:IsBoss() then return end
            local to = ctx.player.Position + T.dirTo(ctx.player.Position, e.Position) * (ctx.player.Size + e.Size + 8)
            K_pull(T, e, to)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Noxian Guillotine: leaps onto an enemy within 475 for Damage true damage, 20% more per Hemorrhage stack (at most
    -- double). A kill lets him cast it again within 20 s; from rank 3 a kill refreshes it completely.
    R = {
        name = "Noxian Guillotine", spell = "DariusExecute",
        kind = "target",
        cd = { 120, 120, 100, 80, 6, 6, 6 }, cost = { 100, 100, 0, 0, 0, 0 }, cast = 0.3667, anim = "darius_spell4", range = 475,
        vfx = { hit = "Darius_R_tar_04" },
        dv = { RBaseDamage = { 0, 125, 250, 375, 500, 625, 750 }, RDamagePercentPerHemoStack = 0.2, RRecastDuration = 20 },
        calc = {
            Damage = function(T, v, c) return v("RBaseDamage") + 0.75 * T.bonusAd() end,
            MaximumDamage = function(T, v, c) return (c("Damage")) * (2) end,
        },
        dmgType = "true",
        dmg = function(T, rank, ctx, e)
            return math.min(T.calc(ctx.sp, "MaximumDamage", rank),
                T.calc(ctx.sp, "Damage", rank) * (1 + T.calc(ctx.sp, "RDamagePercentPerHemoStack", rank) * Stacks(T, e)))
        end,
        snd = { cast = "sfx_Darius_DariusExecute_OnCast", mis = false, hit = "sfx_Darius_DariusExecute_OnHit" },
        vo = "vo_Darius_DariusExecute_cast3D", voChance = 1,
        fire = function(T, ctx)
            local K = T.state()
            T.vfx("Darius_R_cast_axe", { model = true })
            T.dash(ctx, ctx.target.Position, 1500, { target = ctx.target, onEnd = function(_, c)
                local e = c.target
                if not T.validTarget(e) then return end
                c.hits = {}
                T.hit(c, e)
                K.p.rMark = { e = GetPtrHash(e), frame = T.frame() }
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { bleed = {} } end,
        onAutoHit = function(T, player, t) Bleed(T, t) end,
        onSpellHit = function(T, ctx, e) Bleed(T, e) end,
        adBonus = function(T) return T.hasBuff("P") and T.calc(D.passive, "NoxianMightBonusAD", 1) or 0 end,
        onKill = function(T, player, npc)
            local K = T.state()
            local p = K.p
            local h = GetPtrHash(npc)
            p.bleed[h] = nil
            if p.wMark and p.wMark.e == h and T.frame() - p.wMark.frame <= 15 then   -- Crippling Strike's refund
                T.restoreMana(D.W.cost)
                K.s.W.cd = math.floor(K.s.W.cd * (1 - D.W.dv.PercentCDRefund / 100))
            end
            if p.rMark and p.rMark.e == h and T.frame() - p.rMark.frame <= 15 then   -- Noxian Guillotine's reset
                p.rMark = nil
                Might(T)
                T.vfx("darius_r_refresh_01", { model = true })
                T.play("sfx_Darius_DariusExecute_hit_kill", 0.9)
                if T.rank("R") >= 3 then K.s.R.cd = 0
                else p.rReset = { left = T.frames(D.R.dv.RRecastDuration), cd = K.s.R.cd }; K.s.R.cd = 0 end
            end
        end,
        tick = function(T, player)
            local K = T.state()
            local p = K.p
            local pv = D.passive.dv
            local every = T.frames(pv.SecondsPerTick)
            for h, b in pairs(p.bleed) do
                if not T.validTarget(b.e) then T.vfxStop(b.fx); p.bleed[h] = nil
                else
                    b.left = b.left - 1
                    b.tick = b.tick + 1
                    if b.tick >= every then
                        b.tick = 0
                        local ticks = pv.BleedDuration / pv.SecondsPerTick
                        T.damage(player, b.e, b.stacks * T.calc(D.passive, "BleedDamagePerStack", 1) / ticks, "physical")
                    end
                    if b.left <= 0 then T.vfxStop(b.fx); p.bleed[h] = nil end
                end
            end
            -- the guillotine's free recast runs out: the cooldown carries on from where it was
            if p.rReset then
                p.rReset.left = p.rReset.left - 1
                if K.s.R.cd > 0 then p.rReset = nil
                elseif p.rReset.left <= 0 then K.s.R.cd = math.max(0, p.rReset.cd - T.frames(D.R.dv.RRecastDuration)); p.rReset = nil end
            end
            -- Apprehend's pull
            local pl = p.pull
            if pl then
                pl.t = pl.t + 1
                if not T.validTarget(pl.e) or pl.t >= pl.total then p.pull = nil
                else pl.e.Position = pl.from + (pl.to - pl.from) * (pl.t / pl.total); pl.e.Velocity = Vector(0, 0) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.bleed, p.wFx, p.mightFx, p.pull = {}, nil, nil, nil
        end,
    },
})
D = kit.def
