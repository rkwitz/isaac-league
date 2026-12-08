-- Tristana. Numbers from ../reference/league/tristana (scripts/champ_info.py tristana), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local TR = {}
-- Draw a Bead: 0 -> 150 attack range over levels 1-18; Explosive Charge and Buster Shot reach as far as her attacks
function TR.bonusRange() return T.byLevel(0, 150) end
TR.CHARGE = { "Tristana_E_charge_buff", "Tristana_E_charge_buff_2", "Tristana_E_charge_buff_3", "Tristana_E_charge_buff_max" }
function TR.bombOn(e) local b = T.state().p.bomb; return b ~= nil and e ~= nil and not e.isGrid and GetPtrHash(e) == b.h end
-- Explosive Charge: physical ActiveDamage (+25% a stack) to the target and everyone within 300
function TR.detonate(player)
    local p = T.state().p
    local b = p.bomb
    if not b then return end
    p.bomb = nil
    T.vfxStop(b.fx)
    local sp, r = D.E, b.rank
    local pos = b.e:Exists() and b.e.Position or b.pos
    local dmg = T.calc(sp, "ActiveDamage", r) * (1 + sp.dv.ActivePerStackAmp * b.stacks)
    T.vfx("Tristana_E_explosion", { pos = pos, height = 30 })
    T.play("sfx_Tristana_TristanaE_OnHit", 0.9)
    for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.dv.ActiveRadius))) do
        if not e.isGrid then
            T.damage(player, e, dmg, "physical")
            T.vfx(GetPtrHash(e) == b.h and "Tristana_E_explosion_tar" or "Tristana_E_explosion_tar_adjacent", { follow = e, height = T.midHeight(e) })
        end
    end
    -- a full charge on a champion resets Rocket Jump
    if b.stacks >= sp.dv.ActiveMaxStacks and b.champ then T.state().s.W.cd = 0 end
end
function TR.stack(n)
    local p = T.state().p
    local b = p.bomb
    if not b then return end
    b.stacks = math.min(D.E.dv.ActiveMaxStacks, b.stacks + (n or 1))
    T.vfxStop(b.fx)
    b.fx = T.vfx(TR.CHARGE[b.stacks], { follow = b.e, height = T.midHeight(b.e), track = b.left / T.FPS })
    T.play("sfx_Tristana_TristanaE_stack", 0.7)
    if b.stacks >= D.E.dv.ActiveMaxStacks then
        if b.holdForKnock then b.left = math.min(b.left, T.frames(0.4)) else TR.detonate(T.player()) end
    end
end

local kit = T.define("tristana", {
    base = { hp = 640, hpLvl = 102, regen = 4, regenLvl = 0.5, ad = 60, adLvl = 3.4, armor = 30, armorLvl = 4, mr = 33, mrLvl = 1.1, ms = 325, range = 550, as = 0.656, asLvl = 0.015, windupOffset = -0.152 },
    mana = { 300, 32, 1.44, 0.09 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "tristana_idle01", run = "tristana_run", death = "tristana_death", runSpeed = 231.2,   -- the run clip's own speed (feet) x skin scale
        spawn = "tristana_respawn",   -- played in the recall arrival beam
        len = {
            tristana_attack1 = 1.87, tristana_attack2 = 1.87, tristana_channel = 1.03, tristana_channel_in = 1.37,
            tristana_crit = 1.87, tristana_dance_in = 4.8, tristana_dance_loop = 3.27, tristana_death = 1.83,
            tristana_idle01 = 2.03, tristana_idle2 = 5.07, tristana_idlein = 1.77, tristana_joke = 5.2,
            tristana_knockedup = 0.97, tristana_knockedup_in = 0.6, tristana_laugh = 4.9, tristana_mortar = 2.03,
            tristana_recall = 8.7, tristana_respawn = 1.5, ["tristana_run-90"] = 0.37, tristana_run = 0.97,
            tristana_run90 = 0.37, tristana_run_fast = 0.97, tristana_run_haste = 1.37, tristana_run_slow = 0.7,
            tristana_run_slow_in_tran = 0.7, tristana_run_slow_out_tran = 0.27, tristana_spell2_in = 0.3, tristana_spell2_lng = 1.37,
            tristana_spell2_mid = 1.03, tristana_spell2_shrt = 0.87, tristana_spell3 = 1.03, tristana_spell4 = 1.23,
            tristana_stunned = 1.57, tristana_taunt = 5.3,
        },
        impact = { tristana_attack1 = 6.4625, tristana_attack2 = 6.4625, tristana_crit = 6.4625 },   -- castFrame
    },
    attack = {
        anims = { "tristana_attack1", "tristana_attack2" }, crit = "tristana_crit",
        snd = { "sfx_Tristana_TristanaBasicAttack", "sfx_Tristana_TristanaBasicAttack2" },
        missile = { vfx = "Tristana_BA_mis", speed = 2250 },
        hit = "Tristana_BA_tar",
    },
    greet = "vo_Tristana_Move2DFirst",
    killVo = "vo_Tristana_Kill3DGeneral",
    passive = {
        name = "Draw a Bead",
        calc = { BonusPassiveRange = function(T, v, c) return TR.bonusRange() end },
        tip = "Increases Tristana's Attack Range by {BonusPassiveRange} as she levels.",
    },
    -- Rapid Fire: AttackSpeedMod attack speed for 7 s
    Q = {
        name = "Rapid Fire", spell = "TristanaQ",
        kind = "self",
        cd = { 21, 20, 19, 18, 17, 16, 16 }, cost = { 30, 35, 40, 45, 50, 50 },
        dv = { AttackSpeedMod = { 0.2, 0.4, 0.6, 0.8, 1, 1.2, 1.4 }, BuffDuration = 7 },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp = ctx.sp
            T.vo("vo_Tristana_TristanaQ_cast3D")
            T.play("sfx_Tristana_TristanaQ_OnBuffActivate", 0.8)
            T.endBuff("Q")
            local fx = T.vfx("Tristana_Q_Buf", { model = true, track = sp.dv.BuffDuration })
            T.buff("Q", { as = T.calc(sp, "AttackSpeedMod", ctx.rank), seconds = sp.dv.BuffDuration, onEnd = function()
                T.vfxStop(fx); T.play("sfx_Tristana_TristanaQ_OnBuffDeactivate", 0.7)
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Rocket Jump: she leaps (1100 speed, over rocks) to a point within 900; landing deals LandingDamage magic in 350
    -- and a 40% slow for 2 s. Killing a champion, or a full Explosive Charge on one, resets it.
    W = {
        name = "Rocket Jump", spell = "TristanaW",
        kind = "circle",
        cd = { 24, 22, 20, 18, 16, 14, 14 }, cost = { 30, 35, 40, 45, 50, 50 }, cast = 0.25, anim = "tristana_spell2_in", range = 900, radius = 350,
        dv = { BaseDamage = { 35, 70, 105, 140, 175, 210, 245 }, SlowDuration = 2, SlowMod = -0.4, DamageRadius = 350, ADRatio = 1, APRatio = 0.5, DashSpeed = 1100 },
        calc = {
            LandingDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "LandingDamage", type = "magic" },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, player, p = ctx.sp, ctx.player, T.state().p
            local to = ctx.point
            local dist = to:Distance(player.Position) / T.lu(1)
            local size = dist < 300 and "Shrt" or dist < 600 and "Mid" or "Lng"
            T.vo("vo_Tristana_TristanaW_cast3D")
            T.vfx("Tristana_W_launch", { pos = player.Position })
            T.vfx("Tristana_W_" .. size .. "_cas", { model = true })
            local trail = T.vfx("Tristana_W_trail_sound", { model = true, track = 3 })
            T.play("sfx_Tristana_TristanaWTrailSound_OnBuffActivate", 0.7)
            p.jump = { clip = "tristana_spell2_" .. size:lower(), t = 0 }
            T.dash(ctx, to, sp.dv.DashSpeed, { onEnd = function(T, c, pos)
                p.jump = nil
                T.vfxStop(trail)
                T.vfx("Tristana_W_land", { pos = pos })
                T.play("sfx_Tristana_TristanaWSlow_hit", 0.9)
                c.hits = {}
                local any = false
                for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.dv.DamageRadius))) do
                    if not e.isGrid then
                        any = true
                        T.hit(c, e, 1, { dmg = sp.dmg, vfx = { hit = "Tristana_W_tar" }, snd = { hit = false } })
                        T.slow(e, -sp.dv.SlowMod, sp.dv.SlowDuration)
                        if TR.bombOn(e) then TR.stack() end
                    end
                end
                if any then T.play("sfx_Tristana_TristanaWSlow_hitenemy", 0.8) end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Explosive Charge. Passive: an enemy her attack kills explodes for PassiveDamage magic in 300. Active: a charge
    -- (2400 speed) on an enemy in her attack range that blows after 4 s (TR.detonate); her attacks and abilities on
    -- them add stacks (+25% each), and the 4th blows it at once
    E = {
        name = "Explosive Charge", spell = "TristanaE",
        kind = "target",
        cd = { 16, 16, 15.5, 15, 14.5, 14, 14 }, cost = { 50, 55, 60, 65, 70, 70 }, anim = "tristana_spell3", range = 550, speed = 2400,
        dv = { PassiveBaseDamage = { 30, 45, 60, 75, 90, 105, 120 }, PassiveRadius = 300, ActiveBaseDamage = { 35, 60, 85, 110, 135, 160, 185 }, ActiveBADRatio = 0.8, ActiveRadius = 300, ActiveTowerRadius = 600, ActiveMaxStacks = 4, ActiveDuration = 4, ActivePerStackAmp = 0.25, CritChanceModifier = 0.4, APRatio = 0.5 },
        calc = {
            PassiveDamage = function(T, v, c) return v("PassiveBaseDamage") + 0.25 * T.ap() end,
            ActiveDamage = function(T, v, c) return (v("ActiveBaseDamage") + (v("ActiveBADRatio")) * T.bonusAd() + v("APRatio") * T.ap()) * ((1 + (v("CritChanceModifier") * T.crit()) * ((1 * (1 + T.critDamage()) + -1)))) end,
            ActiveMaxDamage = function(T, v, c) return (c("ActiveDamage")) * ((1 + (v("ActivePerStackAmp")) * (v("ActiveMaxStacks")))) end,
        },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, t, player = ctx.sp, ctx.rank, ctx.target, ctx.player
            T.vo("vo_Tristana_TristanaE_cast3D")
            T.play("sfx_Tristana_TristanaE_OnMissileLaunch", 0.8)
            T.launch(ctx, { target = t, speed = sp.speed, vfx = "Tristana_E_mis", height = 70, onArrive = function(T, c, e)
                local p = T.state().p
                if p.bomb then TR.detonate(player) end
                T.vfx("Tristana_E_tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Tristana_TristanaEChargeSound_OnBuffActivate", 0.8)
                p.bomb = { e = e, h = GetPtrHash(e), pos = e.Position, stacks = 0, rank = r, champ = T.isChampion(e), left = T.frames(sp.dv.ActiveDuration),
                           fx = T.vfx(TR.CHARGE[1], { follow = e, height = T.midHeight(e), track = sp.dv.ActiveDuration }) }
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Buster Shot: a shot (2000 speed) at an enemy in her attack range: DamageCalc magic, knocked back KnockbackDistance
    -- away from her and stunned; enemies within 200 of them are knocked back the same way and stunned. Adds a charge stack.
    R = {
        name = "Buster Shot", spell = "TristanaR",
        kind = "target",
        cd = 100, cost = 100, cast = 0.25, anim = "tristana_spell4", range = 550, speed = 2000,
        vfx = { cast = "Tristana_R_cas" },
        dv = { BaseDamage = { 175, 225, 275, 325, 375, 425, 475 }, KnockbackDistance = { 400, 600, 800, 1000, 1200, 1400, 1600 }, KnockbackArea = 200, StunDuration = { 0.25, 0.4, 0.55, 0.7, 0.85, 1, 1.15 }, APRatio = 1 },
        calc = {
            DamageCalc = function(T, v, c) return v("BaseDamage") + 0.7 * T.bonusAd() + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "DamageCalc", type = "magic" },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, t, player = ctx.sp, ctx.rank, ctx.target, ctx.player
            T.play("sfx_Tristana_TristanaR_OnMissileLaunch", 0.8)
            T.launch(ctx, { target = t, speed = sp.speed, vfx = "Tristana_R_mis", height = 70, onArrive = function(T, c, e)
                c.hits = {}
                local dir = e.Position - player.Position
                dir = dir:Length() > 0.01 and dir:Normalized() or c.dir
                local kb, stun = T.calc(sp, "KnockbackDistance", r), T.calc(sp, "StunDuration", r)
                if TR.bombOn(e) then T.state().p.bomb.holdForKnock = true end
                T.hit(c, e, 1, { dmg = sp.dmg, vfx = { hit = "Tristana_R_tar" }, snd = { hit = "sfx_Tristana_TristanaR_OnHit" } })
                T.vfx("Tristana_R_tar_dust", { pos = e.Position })
                T.vo(player.Position:Distance(e.Position) < T.lu(250) and "vo_Tristana_TristanaR_hit3DCloseRange" or "vo_Tristana_TristanaR_hit3D")
                for _, x in ipairs(T.enemiesNear(e.Position, T.lu(sp.dv.KnockbackArea))) do
                    if not x.isGrid then
                        if x ~= e and GetPtrHash(x) ~= GetPtrHash(e) then T.vfx("Tristana_R_tar_adjacent", { follow = x, height = T.midHeight(x) }) end
                        T.knockback(x, x.Position - dir, kb)
                        T.stun(x, stun)
                    end
                end
                if TR.bombOn(e) then TR.stack() end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = {} end,
        range = function(T, player, r) return r + TR.bonusRange() end,
        pose = function(T, player, dt, moving)
            local j = T.state().p.jump
            if j and T.dashing() then
                j.t = j.t + dt
                return j.clip, j.t, 2
            end
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid then return end
            if TR.bombOn(t) then TR.stack() end
            -- Explosive Charge's passive: what her attack kills explodes
            local r = T.rank("E")
            if r > 0 and (t:IsDead() or t.HitPoints <= 0) then
                T.vfx("Tristana_P_Explosion", { pos = t.Position, height = T.midHeight(t) })
                for _, e in ipairs(T.enemiesNear(t.Position, T.lu(D.E.dv.PassiveRadius))) do
                    if not e.isGrid and GetPtrHash(e) ~= GetPtrHash(t) then T.damage(player, e, T.calc(D.E, "PassiveDamage", r), "magic") end
                end
            end
        end,
        onKill = function(T, player, npc)
            if T.isChampion(npc) then T.state().s.W.cd = 0 end   -- a champion takedown resets Rocket Jump
            local b = T.state().p.bomb
            if b and GetPtrHash(npc) == b.h then b.pos = npc.Position; TR.detonate(player) end
        end,
        tick = function(T, player)
            local p = T.state().p
            local reach = 550 + TR.bonusRange()
            D.E.range, D.R.range = reach, reach
            local b = p.bomb
            if b then
                if b.e:Exists() then b.pos = b.e.Position end
                b.left = b.left - 1
                if b.left <= 0 or not b.e:Exists() then TR.detonate(player) end
            end
        end,
        newRoom = function(T) local p = T.state().p; p.bomb, p.jump = nil, nil end,
    },
}) D = kit.def
