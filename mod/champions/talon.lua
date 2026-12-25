-- Talon. Numbers from ../reference/league/talon (scripts/champ_info.py talon), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local TL = {}
TL.CLOSE = 225              -- guess: "melee range" for Noxian Diplomacy's crit (range 125 + reach)
TL.LEAP_SPEED = 1400        -- wiki
TL.W_BLADES, TL.W_SPREAD = 3, 11   -- guess: three daggers across Rake's 22-degree cone
TL.W_RANGE, TL.W_SPEED, TL.W_BACK = 900, 2571, 3000   -- wiki: 900 in 0.35 s; the return at 3000
TL.W_WIDTH = 75
TL.E_REACH, TL.E_VAULT, TL.E_CD = 725, 800, 2          -- wiki: target range 725, up to 800 over, 2 s cooldown
TL.R_BLADES, TL.R_SPEED, TL.R_BACK, TL.R_WIDTH = 12, 2400, 4000, 140
TL.R_RECAST = 1             -- wiki: recast after 1 s
TL.BLEED_TICKS = 16         -- wiki: every 0.125 s for 2 s

-- Blade's End: an ability hit adds a Wound (6 s, max 3); not while it bleeds
function TL.wound(T, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p = T.state().p
    local h = GetPtrHash(e)
    if p.bleeds[h] then return end
    local w = p.wounds[h]
    if not w then w = { e = e, n = 0 }; p.wounds[h] = w end
    w.n = math.min(3, w.n + 1)
    w.left = T.frames(D.passive.dv.StackDuration)
    T.vfxStop(w.fx)
    w.fx = T.vfx("Talon_P_Stack_" .. w.n, { follow = e, height = T.midHeight(e) * 2, track = 1e6 })
end
function TL.unwound(T, h)
    local p = T.state().p
    local w = p.wounds[h]
    if w then T.vfxStop(w.fx); p.wounds[h] = nil end
end

-- blades on their way back (Rake to Talon, Shadow Assault to Talon or a target): hit once on the way
function TL.recall(T, b, to, speed, spec, ctx)
    local p = T.state().p
    b.to, b.speed, b.spec, b.ctx = to, T.perFrame(speed), spec, ctx
    p.back[#p.back + 1] = b
end

-- Shadow Assault's blades come together (on Talon, or on the target he broke stealth on)
function TL.converge(T, player, target)
    local p = T.state().p
    local r = p.r
    if not r then return end
    p.r = nil
    T.state().s.R.recast = nil
    T.endBuff("R")
    T.vfxStop(r.invis)
    local ctx = { player = player, sp = D.R, rank = r.rank, key = "R", hits = {}, dir = Vector(1, 0) }
    local spec = { dmg = D.R.dmg, vfx = { hit = "Talon_R_Tar_return" }, snd = { hit = "sfx_Talon_TalonR_hit" }, width = TL.R_WIDTH }
    local to = (target and T.validTarget(target)) and target or player
    for _, b in ipairs(r.blades) do
        if not b.held then b.pos = b.m.pos; b.m.left = 0 end   -- still flying out: turn back now
        b.recalled = true
        T.vfxStop(b.fx)
        b.fx = T.vfx("Talon_R_Mis_02", { pos = b.pos, height = 60, track = 1 })
        TL.recall(T, b, to, TL.R_BACK, spec, ctx)
    end
end

local kit = T.define("talon", {
    base = { hp = 658, hpLvl = 109, regen = 8.5, regenLvl = 0.75, ad = 68, adLvl = 3.1, armor = 30, armorLvl = 4.7, mr = 36, mrLvl = 2.05, ms = 335, range = 125, as = 0.625, asLvl = 0.029, windupOffset = 0 },
    mana = { 400, 37, 1.52, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "talon_idle1", run = "talon_run", death = "talon_death", runSpeed = 368.3,   -- the run clip's own speed (feet) x skin scale
        len = {
            talon_attack1 = 1.37, talon_attack2 = 1.37, talon_channel = 1.03, talon_channel_windup = 1.03,
            talon_crit = 1.37, talon_dance = 9, talon_death = 1.3, talon_idle1 = 3.73,
            talon_idle2 = 6.87, talon_idle3 = 4.63, talon_idle4 = 4.7, talon_joke = 5.7,
            talon_laugh = 4.87, talon_run = 1.03, talon_spell1 = 0.87, talon_spell1_leap = 0.77,
            talon_spell2 = 1.03, talon_spell3_jump = 0.8, talon_spell3_long = 1, talon_spell3_longtorun = 0.73,
            talon_spell3_medium = 0.93, talon_spell3_medium_torun = 0.37, talon_spell4 = 1.03, talon_taunt = 4.77,
        },
        impact = { talon_attack1 = 6.5, talon_attack2 = 9, talon_crit = 9 },   -- castFrame
    },
    attack = {
        anims = { "talon_attack1", "talon_attack2" }, crit = "talon_crit",
        snd = { "sfx_Talon_TalonBasicAttack", "sfx_Talon_TalonBasicAttack2" },
        hit = "Talon_BA_tar", critHit = "Talon_BA_tar_crit_01",
    },
    greet = "vo_Talon_Move2DStandard",
    killVo = "vo_Talon_Laugh3DGeneral",
    -- Blade's End: abilities Wound what they hit (6 s, up to 3); his next attack on a 3-Wound enemy makes it bleed
    -- BleedDamage over 2 s (16 ticks), and it can't be Wounded meanwhile. League takes only champions and large
    -- monsters; here every enemy, or the kit's core would only work on bosses.
    passive = {
        name = "Blade's End",
        dv = { MonsterMod = 1, StackDuration = 6, BleedDuration = 2, BonusADRatio = 2.1 },
        calc = {
            BleedDamage = function(T, v, c) return T.byLevel(80, 280) + v("BonusADRatio") * T.bonusAd() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Noxian Diplomacy: on an enemy near the cursor (575). Close by: a stab that crits for CriticalDamage; farther:
    -- a leap (1400) for LeapDamage. Resets the attack. A kill heals TotalHealing and refunds half the cooldown.
    Q = {
        name = "Noxian Diplomacy", spell = "TalonQ",
        kind = "target",
        cd = { 8, 8, 7.5, 7, 6.5, 6, 6 }, cost = 40, range = 575,
        dv = { BaseDamage = { 45, 65, 85, 105, 125, 145, 165 }, BonusADRatio = 1, EnhancedDamageMod = 1.5, CooldownRefund = 0.5 },
        calc = {
            TotalHealing = function(T, v, c) return T.byLevel(9, 55) end,
            LeapDamage = function(T, v, c) return v("BaseDamage") + v("BonusADRatio") * T.bonusAd() end,
            CriticalDamage = function(T, v, c) return (c("LeapDamage")) * ((v("EnhancedDamageMod") + 1 * (T.critDamage() - 0.75))) end,
        },
        dmg = { calc = "LeapDamage", type = "physical" },
        snd = { cast = false, mis = false, hit = false },
        empower = { seconds = 3 },   -- the attack reset
        vo = "vo_Talon_TalonQ_cast3D",
        fire = function(T, ctx)
            local player, e, sp = ctx.player, ctx.target, ctx.sp
            if not T.validTarget(e) then return end
            TL.converge(T, player, e)
            ctx.hits = {}
            local function strike(calc, hitFx)
                T.hit(ctx, e, 1, { dmg = { calc = calc, type = "physical" }, vfx = { hit = hitFx } })
                if e:IsDead() or e.HitPoints <= 0 then
                    T.heal(player, T.calc(sp, "TotalHealing", ctx.rank))
                    local st = T.state().s.Q
                    st.cd = math.floor(st.cd * (1 - sp.dv.CooldownRefund) + 0.5)
                end
            end
            local d = player.Position:Distance(e.Position) - e.Size - player.Size
            if d <= T.lu(TL.CLOSE) then
                T.playAction("talon_spell1", 1, ctx.dir, false)
                T.vfx("Talon_Q1_cas", { model = true, dir = ctx.dir })
                T.play("sfx_Talon_TalonQAttack_OnCast", 0.9)
                T.play("sfx_Talon_TalonQAttack_OnHit", 0.9)
                strike("CriticalDamage", "Talon_Q1_tar")
            else
                T.playAction("talon_spell1_leap", 1, ctx.dir, false)
                T.vfx("Talon_Q2_cas", { model = true, dir = ctx.dir })
                T.play("sfx_Talon_TalonQ_cast", 0.9)
                T.dash(ctx, e.Position, TL.LEAP_SPEED, { target = e, onEnd = function(T, c)
                    if not T.validTarget(e) then return end
                    T.play("sfx_Talon_TalonQ_hit", 0.9)
                    strike("LeapDamage", "Talon_Q2_tar")
                end })
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Rake: three daggers across a 22-degree cone out to 900 (TotalInitialDamage); they wait 0.7 s and fly back to
    -- him (TotalReturnDamage and the slow). Each pass hits an enemy once.
    W = {
        name = "Rake", spell = "TalonW",
        kind = "cone",
        cd = { 9, 9, 8.5, 8, 7.5, 7, 7 }, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, anim = "talon_spell2", range = 900, angle = 22, width = 75,
        dv = { InitialBaseDamage = { 40, 50, 60, 70, 80, 90, 100 }, ReturnBaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, MovespeedSlow = { 0.35, 0.4, 0.45, 0.5, 0.55, 0.6, 0.65 }, SlowDuration = 1, ReturnDelay = 0.7, InitialBonusADRatio = 0.4, ReturnBonusADRatio = 0.9 },
        calc = {
            TotalInitialDamage = function(T, v, c) return v("InitialBaseDamage") + v("InitialBonusADRatio") * T.bonusAd() end,
            TotalReturnDamage = function(T, v, c) return v("ReturnBaseDamage") + v("ReturnBonusADRatio") * T.bonusAd() end,
        },
        dmg = { calc = "TotalInitialDamage", type = "physical" },
        snd = { mis = "sfx_Talon_TalonWMissileOne_OnMissileLaunch", hit = "sfx_Talon_TalonWMissileOne_OnHit" },
        vo = "vo_Talon_TalonW_cast3D",
        fire = function(T, ctx)
            local sp, player, r = ctx.sp, ctx.player, ctx.rank
            ctx.hits = {}
            local back = { player = player, sp = sp, rank = r, key = "W", hits = {}, dir = ctx.dir }
            local spec = { dmg = { calc = "TotalReturnDamage", type = "physical" },
                cc = { slow = { T.val(sp.dv.MovespeedSlow, r), sp.dv.SlowDuration } },
                vfx = { hit = "Talon_W_Tar_return" }, snd = { hit = "sfx_Talon_TalonWMissileTwo_OnHit" }, width = TL.W_WIDTH }
            local out = { dmg = sp.dmg, vfx = { hit = "Talon_W_Tar" }, snd = sp.snd }
            for i = 1, TL.W_BLADES do
                local a = (i - (TL.W_BLADES + 1) / 2) * TL.W_SPREAD
                local m = T.launch(ctx, { dir = ctx.dir:Rotated(a), range = TL.W_RANGE, speed = TL.W_SPEED, width = TL.W_WIDTH,
                    pierce = true, vfx = "Talon_W_Mis_01", height = 60, spec = out })
                m.onEnd = function(T, c, pos)
                    local b = { pos = pos, wait = T.frames(sp.dv.ReturnDelay), spec = spec, ctx = back,
                        fx = T.vfx("Talon_W_Mis_02", { pos = pos, height = 60, track = 1 }) }
                    local p = T.state().p
                    p.waiting[#p.waiting + 1] = b
                end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Assassin's Path: vaults over the first rock, pit or block within 725 toward the cursor, landing up to 800 on
    -- (at his move speed); the same spot can't be vaulted again for WallCD. Nothing to vault: no cast.
    E = {
        name = "Assassin's Path", spell = "TalonE",
        kind = "custom",
        cd = 2, cast = 0, range = 725,
        dv = { WallCD = { 185, 160, 135, 110, 85, 60, 35 }, WallJumpDistance = 625, WallLockoutWidth = 1250, DisplayCD = 2 },
        snd = { cast = "sfx_Talon_TalonE_cast", mis = false, hit = false },
        vo = "vo_Talon_Spell3DECast",
        -- League's arrow starts at the terrain he would vault
        indicatorAt = function(T, player, aim)
            local ctx = { player = player, dir = T.dirTo(player.Position, aim) }
            return D.E.canCast(T, ctx) and ctx.wallAt
        end,
        canCast = function(T, ctx)
            local room = T.room()
            local player = ctx.player
            local step = T.lu(20)
            local start, wall
            local p = T.state().p
            for i = 1, math.floor(T.lu(TL.E_REACH + TL.E_VAULT) / step) do
                local pos = player.Position + ctx.dir * (i * step)
                if not room:IsPositionInRoom(pos, 0) then return false end
                local coll = room:GetGridCollisionAtPos(pos)
                if coll == GridCollisionClass.COLLISION_WALL then return false end   -- the room's own walls
                if not wall then
                    if coll ~= GridCollisionClass.COLLISION_NONE then
                        if pos:Distance(player.Position) > T.lu(TL.E_REACH) then return false end
                        wall = room:GetGridIndex(pos)
                        if (p.wallCd[wall] or 0) > T.frame() then return false end
                        start = pos
                    end
                elseif coll == GridCollisionClass.COLLISION_NONE then
                    if pos:Distance(start) > T.lu(TL.E_VAULT) then return false end
                    ctx.wallAt = start
                    ctx.land, ctx.wall = pos + ctx.dir * (player.Size + 4), wall
                    if room:GetGridCollisionAtPos(ctx.land) ~= GridCollisionClass.COLLISION_NONE then ctx.land = pos end
                    return true
                end
            end
            return false
        end,
        fire = function(T, ctx)
            local player = ctx.player
            local p = T.state().p
            p.wallCd[ctx.wall] = T.frame() + T.frames(T.val(ctx.sp.dv.WallCD, ctx.rank))
            local dist = ctx.land:Distance(player.Position) / T.lu(1)
            local anim, snd = "talon_spell3_jump", "sfx_Talon_TalonE_buffactivate_short"
            if dist > 450 then anim, snd = "talon_spell3_long", "sfx_Talon_TalonE_buffactivate_long"
            elseif dist > 250 then anim, snd = "talon_spell3_medium", "sfx_Talon_TalonE_buffactivate_medium" end
            T.playAction(anim, 1, ctx.dir, false)
            T.play(snd, 0.8)
            local fx = T.vfx(dist > 450 and "Talon_E_cas_trail_long" or "Talon_E_cas_trail", { model = true, dir = ctx.dir, track = 1 })
            T.dash(ctx, ctx.land, T.ms(), { onEnd = function(T, c, pos)
                T.vfxStop(fx)
                T.vfx("Talon_E_land", { pos = pos })
                T.play(dist > 450 and "sfx_Talon_TalonE_land_long" or "sfx_Talon_TalonE_land", 0.8)
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Shadow Assault: 12 blades at 30 degrees (map-aligned) out to 550 (Damage each), Talon invisible and faster
    -- for up to 2.5 s. Recast after 1 s, the end of it, or breaking it: they come back to him; breaking it with an
    -- attack or Noxian Diplomacy sends them to that target instead (Damage again).
    R = {
        name = "Shadow Assault", spell = "TalonR",
        kind = "self",
        cd = { 100, 100, 80, 60, 60, 60, 60 }, cost = 100, cast = 0.25, anim = "talon_spell4", range = 550,
        vfx = { cast = "Talon_R_Cas" },
        dv = { BaseDamage = { 45, 90, 135, 180, 225, 270, 315 }, MoveSpeed = { 0.25, 0.4, 0.55, 0.7, 0.85, 1, 1.15 }, Duration = 2.5 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 1 * T.bonusAd() end,
        },
        dmg = { calc = "Damage", type = "physical" },
        snd = { cast = "sfx_Talon_TalonR_OnCast", mis = false, hit = "sfx_Talon_TalonR_hit" },
        vo = "vo_Talon_TalonR_cast3D",
        recast = function(T, rc, player, aim)
            local p = T.state().p
            if not p.r or T.frame() - p.r.at < T.frames(TL.R_RECAST) then return false end
            T.vo("vo_Talon_Spell3DR2Cast", 0.5)
            TL.converge(T, player, nil)
            return true
        end,
        fire = function(T, ctx)
            local sp, player, r = ctx.sp, ctx.player, ctx.rank
            local p = T.state().p
            TL.converge(T, player, nil)
            ctx.hits = {}
            local out = { dmg = sp.dmg, vfx = { hit = "Talon_R_Tar" }, snd = sp.snd }
            local rr = { rank = r, at = T.frame(), blades = {},
                invis = T.vfx("Talon_R_Cas_Invis", { model = true, track = sp.dv.Duration }) }
            p.r = rr
            T.play("sfx_Talon_TalonR_hold", 0.6)
            for i = 0, TL.R_BLADES - 1 do
                local b = {}
                b.m = T.launch(ctx, { dir = Vector(1, 0):Rotated(i * 360 / TL.R_BLADES), range = sp.range, speed = TL.R_SPEED,
                    width = TL.R_WIDTH, pierce = true, vfx = "Talon_R_Mis", height = 60, spec = out })
                b.m.onEnd = function(T, c, pos)
                    if b.recalled then return end
                    b.held, b.pos = true, pos
                    b.fx = T.vfx("Talon_R_Blade_Hold", { pos = pos, height = 60, track = 1e6 })
                end
                rr.blades[#rr.blades + 1] = b
            end
            T.buff("R", { ms = T.val(sp.dv.MoveSpeed, r), seconds = sp.dv.Duration,
                onEnd = function(T) TL.converge(T, player, nil) end })
            T.state().s.R.recast = { left = T.frames(sp.dv.Duration), text = "R" }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { wounds = {}, bleeds = {}, waiting = {}, back = {}, wallCd = {} } end,
        onSpellHit = function(T, ctx, e) TL.wound(T, e) end,
        onCast = function(T, ctx)
            if ctx.key == "Q" and ctx.target then TL.converge(T, ctx.player, ctx.target) end
        end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            if p.r then TL.converge(T, player, t) end
            local w = not t.isGrid and p.wounds[GetPtrHash(t)]
            if w and w.n >= 3 then return "talon_crit", "sfx_Talon_TalonCritAttack" end
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid then return end
            local p = T.state().p
            local h = GetPtrHash(t)
            local w = p.wounds[h]
            if not w then return end
            if w.n >= 3 then
                TL.unwound(T, h)
                local total = T.calc(D.passive, "BleedDamage", 1)
                p.bleeds[h] = { e = t, ticks = TL.BLEED_TICKS, per = total / TL.BLEED_TICKS, next = 0 }
                T.play("sfx_Talon_TalonPassive_hit", 0.9)
                T.vfx("Talon_P_pro_cas_01", { follow = t, height = T.midHeight(t) })
            else
                w.left = T.frames(D.passive.dv.StackDuration)
            end
        end,
        tick = function(T, player)
            local p = T.state().p
            for h, w in pairs(p.wounds) do
                w.left = w.left - 1
                if w.left <= 0 or not T.validTarget(w.e) then TL.unwound(T, h) end
            end
            local every = T.frames(D.passive.dv.BleedDuration / TL.BLEED_TICKS)
            for h, b in pairs(p.bleeds) do
                if not T.validTarget(b.e) then p.bleeds[h] = nil
                else
                    b.next = b.next - 1
                    if b.next <= 0 then
                        b.next = math.max(1, every)
                        b.ticks = b.ticks - 1
                        T.damage(player, b.e, b.per, "physical")
                        if b.ticks % 4 == 0 then T.vfx("Talon_P_tar_tick", { follow = b.e, height = T.midHeight(b.e) }) end
                        if b.ticks <= 0 then p.bleeds[h] = nil end
                    end
                end
            end
            -- Rake's daggers waiting at the end
            for i = #p.waiting, 1, -1 do
                local b = p.waiting[i]
                b.wait = b.wait - 1
                if b.wait <= 0 then
                    table.remove(p.waiting, i)
                    T.play("sfx_Talon_TalonWMissileTwo_OnMissileLaunch", 0.4)
                    TL.recall(T, b, player, TL.W_BACK, b.spec, b.ctx)
                end
            end
            -- blades flying back
            for i = #p.back, 1, -1 do
                local b = p.back[i]
                local to = b.to
                if to ~= player and not T.validTarget(to) then to = player; b.to = player end
                local d = to.Position - b.pos
                local len = d:Length()
                local done = len <= b.speed + (to.Size or 10)
                local dir = len > 0.01 and d * (1 / len) or Vector(1, 0)
                local step = math.min(b.speed, len)
                for _, e in ipairs(T.inLine(b.pos, dir, step, T.lu(b.spec.width))) do
                    if not e.isGrid then T.hit(b.ctx, e, 1, b.spec) end
                end
                if done and to ~= player then T.hit(b.ctx, to, 1, b.spec) end
                b.pos = b.pos + dir * step
                T.moveVfx(b.fx, b.pos, dir)
                if done then
                    T.vfxStop(b.fx)
                    if b.spec.width == TL.W_WIDTH then T.vfx("Talon_W_End", { model = true }) end
                    table.remove(p.back, i)
                end
            end
            -- Shadow Assault's invisibility: enemies lose him
            if p.r and T.frame() % 10 == 0 then
                for _, e in ipairs(T.enemiesNear(player.Position, 4000)) do
                    if not e.isGrid then e:AddConfusion(EntityRef(player), 15, false) end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for h in pairs(p.wounds) do TL.unwound(T, h) end
            p.wounds, p.bleeds, p.waiting, p.back = {}, {}, {}, {}
            if p.r then
                p.r = nil
                T.state().s.R.recast = nil
                T.endBuff("R")
            end
        end,
    },
}) D = kit.def
