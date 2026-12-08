-- Braum. Numbers from ../reference/league/braum (scripts/champ_info.py braum), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...


local D

local BR = {}
BR.Q_RANGE, BR.Q_SPEED, BR.Q_W = 1050, 1700, 60        -- BraumQMissile
BR.Q_SLOW, BR.Q_SLOW_FOR, BR.Q_STEP = 0.7, 2, 0.25     -- 70% decaying over 2 s (wiki), stepped every 0.25 s
BR.W_SPEED = 1500                                      -- BraumW missileSpeed
BR.E_GUARD = 80                                        -- guess: the shield meets projectiles this far in front of him
BR.R_RANGE, BR.R_SPEED, BR.R_W = 1200, 1400, 115       -- BraumRMissile
BR.R_NEAR = 300                                        -- wiki: effect radius 300 around Braum
BR.R_TICK = 0.25                                       -- the fissure slows every 0.25 s (SlowDebuffDuration)

-- Concussive Blows: 4 stacks stun and burst; then StunCD of immunity, during which his attacks deal OnHitDamage more
function BR.stack(T, player, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p, sp = T.state().p, D.passive
    local h = GetPtrHash(e)
    if (p.immune[h] or 0) > 0 then return end
    local s = p.stacks[h]
    if not s then s = { e = e, n = 0 }; p.stacks[h] = s end
    s.n, s.left = s.n + 1, T.frames(sp.dv.StackDuration)
    T.vfxStop(s.fx)
    if s.n >= sp.dv.StackCap then
        p.stacks[h] = nil
        p.immune[h] = T.frames(T.calc(sp, "StunCD", 1))
        local dur = T.calc(sp, "StunDuration", 1)
        T.stun(e, dur)
        T.damage(player, e, T.calc(sp, "TotalDamage", 1), "magic")
        T.vfx("Braum_P_stack_4", { follow = e, height = T.midHeight(e) })
        T.vfx("Braum_P_Stun_tar", { follow = e, height = T.midHeight(e), track = dur })
        T.play("sfx_Braum_BraumBasicAttackPassiveOverride_hit", 0.9)
        return
    end
    local key = s.n == 3 and "Braum_P_stack_3_warning" or ("Braum_P_stack_" .. s.n)
    s.fx = T.vfx(key, { follow = e, height = T.midHeight(e) + 30, track = sp.dv.StackDuration })
end

function BR.tickPassive(T)
    local p = T.state().p
    for h, s in pairs(p.stacks) do
        s.left = s.left - 1
        if s.left <= 0 or not s.e:Exists() or s.e:IsDead() then T.vfxStop(s.fx); p.stacks[h] = nil end
    end
    for h, n in pairs(p.immune) do
        if n <= 1 then p.immune[h] = nil else p.immune[h] = n - 1 end
    end
end

-- Unbreakable: is a hit (or a projectile) coming from in front of the shield?
function BR.fromFront(T, player, ent)
    local p = T.state().p
    if not p.eDir or not ent then return false end
    local d = ent.Position - player.Position
    if d:Length() < 4 then d = ent.Velocity * -1 end   -- on top of him: use where it came from
    if d:Length() < 0.01 then return false end
    return d:Normalized():Dot(p.eDir) > 0                -- a 180 degree arc
end

function BR.block(T, player, first)
    T.vfx(first and "Braum_E_shield_first_block" or "Braum_E_Block_Spell_cas", { model = true })
    T.play(first and "sfx_Braum_BraumEShieldBuff_block_large" or "sfx_Braum_BraumEShieldBuff_block_small", 0.8)
end

function BR.endE(T)
    local p = T.state().p
    if not p.eDir then return end
    T.vfxStop(p.eFx); T.vfxStop(p.eSpd)
    T.vfx(p.eFirst and "Braum_E_shield_end" or "Braum_E_Shield_first_block_end", { model = true })
    T.play("sfx_Braum_BraumEShieldBuff_OnBuffDeactivate", 0.7)
    p.eDir, p.eFx, p.eSpd = nil, nil, nil
end

-- the shield stops enemy shots that reach it from the front: they hit Braum instead
function BR.intercept(T, player)
    local reach = player.Size + T.lu(BR.E_GUARD)
    for _, ent in ipairs(Isaac.FindInRadius(player.Position, reach + 40, EntityPartition.BULLET)) do
        local pr = ent:ToProjectile()
        if pr and not pr:IsDead() and pr.Position:Distance(player.Position) <= reach and BR.fromFront(T, player, pr)
           and pr.Velocity:Dot(player.Position - pr.Position) > 0 then
            player:TakeDamage(1, 0, EntityRef(pr), 0)
            pr:Remove()
        end
    end
end

-- Glacial Fissure's slowing zone along the line
function BR.tickZones(T)
    local p = T.state().p
    for i = #p.zones, 1, -1 do
        local z = p.zones[i]
        z.left, z.tickT = z.left - 1, z.tickT - 1
        if z.tickT <= 0 then
            z.tickT = T.frames(BR.R_TICK)
            for _, e in ipairs(T.inLine(z.from, z.dir, z.len, T.lu(BR.R_W))) do
                if not e.isGrid and T.validTarget(e) then
                    T.slow(e, z.slow, D.R.dv.SlowDebuffDuration + BR.R_TICK, { 0.6, 0.75, 0.95 })
                    local h = GetPtrHash(e)
                    if not z.fxd[h] then z.fxd[h] = true; T.vfx("Braum_R_Slow_tar", { follow = e, height = T.midHeight(e), track = 1 }) end
                end
            end
        end
        if z.left <= 0 then for _, f in ipairs(z.fx) do T.vfxStop(f) end; table.remove(p.zones, i) end
    end
end

function BR.clear(T)
    local p = T.state().p
    for _, s in pairs(p.stacks) do T.vfxStop(s.fx) end
    for _, z in ipairs(p.zones) do for _, f in ipairs(z.fx) do T.vfxStop(f) end end
    p.stacks, p.immune, p.zones, p.qSlow = {}, {}, {}, {}
    if p.eDir then p.eFx = T.vfx("Braum_E_Shield_cas", { model = true, track = 30 }) end
end

local kit = T.define("braum", {
    base = { hp = 610, hpLvl = 112, regen = 8.5, regenLvl = 1, ad = 55, adLvl = 3.2, armor = 35, armorLvl = 5, mr = 32, mrLvl = 2.05, ms = 335, range = 125, as = 0.644, asLvl = 0.035, windupOffset = -0.07 },
    mana = { 311, 45, 1.4, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "braum_idle_01_loop", run = "braum_run_02", death = "braum_death", runSpeed = 335,   -- feet not found: base MS
        spawn = "braum_recall_return",   -- played in the recall arrival beam
        len = {
            braum_attack_01 = 1.73, braum_attack_02 = 1.77, braum_attack_03 = 1.73, braum_attack_turret_01 = 2.53,
            braum_channel_in = 0.3, braum_channel_loop = 0.8, braum_channelwindup = 1.37, braum_critical_attack_01 = 1.9,
            braum_dance_loop = 8.77, braum_dance_windup = 2.23, braum_death = 3.37, braum_idle_01_in = 9.63,
            braum_idle_01_loop = 2.9, braum_idle_in = 1.1, braum_joke2_into = 1.43, braum_joke2_loop = 1.1,
            braum_joke_in = 5.2, braum_joke_loop = 1.57, braum_laugh = 6.4, braum_passive_attack_01 = 1.87,
            braum_recall = 9.17, braum_recall_return = 13.33, braum_run_02 = 1.1, braum_run_haste_01 = 1.2,
            braum_run_slow = 1.2, braum_spell1 = 0.7, braum_spell2 = 0.67, ["braum_spell3_idle-180"] = 1.93,
            ["braum_spell3_idle-90"] = 1.93, braum_spell3_idle0 = 1.93, braum_spell3_idle180 = 1.93, braum_spell3_idle90 = 1.93,
            braum_spell3_leapback = 0.7, braum_spell3_leapback2 = 0.7, braum_spell3_leapforward = 0.7, braum_spell3_leapleft = 0.7,
            braum_spell3_leapright = 0.7, ["braum_spell3_punch-135"] = 1.37, ["braum_spell3_punch-179"] = 1.37, ["braum_spell3_punch-45"] = 1.37,
            ["braum_spell3_punch0-179"] = 1.37, ["braum_spell3_punch0-45"] = 1.37, braum_spell3_punch0 = 1.37, braum_spell3_punch0179 = 1.37,
            braum_spell3_punch045 = 1.37, braum_spell3_punch135 = 1.37, braum_spell3_punch179 = 1.37, braum_spell3_punch45 = 1.37,
            ["braum_spell3_punchleft-179"] = 1.37, ["braum_spell3_punchleft-45"] = 1.37, braum_spell3_punchright179 = 1.37, braum_spell3_punchright45 = 1.37,
            ["braum_spell3_run-179"] = 0.93, ["braum_spell3_run-90"] = 0.93, braum_spell3_run0 = 0.93, braum_spell3_run179 = 0.93,
            braum_spell3_run90 = 0.93, braum_spell4 = 1, braum_taunt_01 = 7.7,
        },
        impact = { braum_attack_01 = 11, braum_attack_02 = 9.5, braum_attack_03 = 9.5 },   -- castFrame
    },
    attack = {
        anims = { "braum_attack_01", "braum_attack_02", "braum_attack_03" }, crit = "braum_critical_attack_01",
        snd = { "sfx_Braum_BraumBasicAttack", "sfx_Braum_BraumBasicAttack2", "sfx_Braum_BraumBasicAttack3" },
        hit = "Braum_BA_hit_tar_01", critHit = "Braum_BA_hit_crit_tar",
    },
    greet = "vo_Braum_Move2DFirst",
    killVo = "vo_Braum_Laugh3DGeneral",
    -- Concussive Blows: his attacks and Winter's Bite stack it (4 s each); the 4th stack stuns for StunDuration and
    -- deals TotalDamage magic. That enemy then takes no stacks for StunCD, and his attacks deal it OnHitDamage more.
    passive = {
        name = "Concussive Blows",
        dv = { StackDuration = 4, StackCap = 4, AlreadyStunnedDamageAmp = 0.4 },
        calc = {
            TotalDamage = function(T, v, c) return T.levelTable({ 26, 36, 46, 56, 66, 76, 86, 96, 106, 116, 126, 136, 146, 156, 166, 176, 186, 196 }) end,
            OnHitDamage = function(T, v, c) return (c("TotalDamage")) * (v("AlreadyStunnedDamageAmp")) end,
            StunCD = function(T, v, c) return T.breakpoints(8, 0, { { 6, 0, -2 }, { 11, 0, -2 } }) end,
            StunDuration = function(T, v, c) return T.breakpoints(1.25, 0, { { 7, 0, 0.25 }, { 13, 0, 0.25 } }) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Winter's Bite: ice (1700) out to 1050 at the first enemy: TotalDamage magic (2.5% of his max Health on top),
    -- a 70% slow decaying over 2 s, and a Concussive Blows stack
    Q = {
        name = "Winter's Bite", spell = "BraumQ",
        kind = "line",
        cd = { 8.5, 8, 7.5, 7, 6.5, 6, 5.5 }, cost = { 45, 50, 55, 60, 65, 70 }, cast = 0.25, anim = "braum_spell1", range = BR.Q_RANGE, width = BR.Q_W, speed = BR.Q_SPEED,
        vfx = { cast = "Braum_Q_Shield_cas", mis = "Braum_Q_mis" },
        dv = { BaseDamage = { 30, 75, 120, 165, 210, 255, 300 }, MaxHPDamageValue = 0.025, InitialSlow = 70, SlowDuration = 2 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("MaxHPDamageValue") * T.maxHp() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Braum_BraumQ_OnCast", mis = "sfx_Braum_BraumQMissile_OnMissileLaunch", hit = "sfx_Braum_BraumQMissile_hit" },
        vo = "vo_Braum_BraumQ_cast3D",
        fire = function(T, ctx)
            T.sound(ctx.sp, "mis")
            T.launch(ctx, { range = BR.Q_RANGE, speed = BR.Q_SPEED, width = BR.Q_W })
        end,
        onHit = function(T, ctx, e)
            if e.isGrid or not T.validTarget(e) then return end
            T.vfx(T.isChampion(e) and "Braum_Q_hit_tar" or "Braum_Q_Hit_Monster_tar", { follow = e, height = T.midHeight(e) })
            T.state().p.qSlow[GetPtrHash(e)] = { e = e, t = 0, step = 0 }
            BR.stack(T, ctx.player, e)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Stand Behind Me: no allies here, so it is his own leap (1500) to a point within 650 (like Lee Sin's ward hop);
    -- landing gives him his self-cast GrantedBraumArmor / GrantedBraumMR for Duration
    W = {
        name = "Stand Behind Me", spell = "BraumW",
        kind = "dash",
        cd = { 13, 12, 11, 10, 9, 8, 7 }, cost = 40, anim = "braum_spell2", range = 650,
        vfx = { cast = "Braum_W_cas" },
        dv = { BaseResists = { 15, 20, 25, 30, 35, 40, 45 }, BraumArmorPercent = 0.36, Duration = 3 },
        calc = {
            GrantedBraumArmor = function(T, v, c) return v("BaseResists") + v("BraumArmorPercent") * T.bonusArmor() end,
            GrantedBraumMR = function(T, v, c) return v("BaseResists") + v("BraumArmorPercent") * T.bonusMr() end,
        },
        snd = { cast = "sfx_Braum_BraumWDummySpell_OnCast", mis = false, hit = false },
        vo = "vo_Braum_BraumWDummySpell_cast3D",
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            T.dash(ctx, ctx.point, BR.W_SPEED, { onEnd = function(T, c, pos)
                T.vfx("Braum_W_Dash_Land", { pos = pos })
                T.play("sfx_Braum_BraumWDash_land", 0.8)
                T.play("sfx_Braum_BraumWPassiveStatsDoubler_OnBuffActivate", 0.6)
                local q = T.state().p
                T.vfxStop(q.wFx)
                q.wFx = T.vfx("Braum_W_Shield_buf", { model = true, track = sp.dv.Duration })
                T.buff("W", { armor = T.calc(sp, "GrantedBraumArmor", r), mr = T.calc(sp, "GrantedBraumMR", r), seconds = sp.dv.Duration,
                    onEnd = function(T) T.play("sfx_Braum_BraumWPassiveStatsDoubler_OnBuffDeactivate", 0.5) end })
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Unbreakable: for ShieldHoldDuration he raises his shield toward the cursor (then the way he walks): enemy shots
    -- from the front hit the shield instead; the first hit from the front does nothing, later ones ShieldFacingDRAmount%
    -- less. 10% move speed, and he walks through enemies.
    E = {
        name = "Unbreakable", spell = "BraumE",
        kind = "self",
        cd = { 18, 16, 14, 12, 10, 8, 8 }, cost = { 30, 35, 40, 45, 50, 55 }, cast = 0,
        vfx = { cast = "Braum_E_Shield_cas" },
        dv = { ShieldHoldDuration = { 2.75, 3, 3.25, 3.5, 3.75, 4, 4.25 }, ShieldFacingDRAmount = { 30, 35, 40, 45, 50, 55, 60 }, MoveSpeedPercent = 10 },
        snd = { cast = "sfx_Braum_BraumE_OnCast", mis = false, hit = false },
        vo = "vo_Braum_BraumE_cast3D",
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            local dur = T.val(sp.dv.ShieldHoldDuration, ctx.rank)
            BR.endE(T)
            p.eDir, p.eFirst, p.eRank = ctx.dir, true, ctx.rank
            p.eFx = T.vfx("Braum_E_Shield_cas", { model = true, track = dur })
            p.eSpd = T.vfx("Braum_E_speed_buff", { model = true, track = dur })
            T.play("sfx_Braum_BraumEShieldBuff_OnBuffActivate", 0.8)
            T.buff("E", { ms = sp.dv.MoveSpeedPercent / 100, seconds = dur, onEnd = function(T) BR.endE(T) end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Glacial Fissure: after 0.5 s a fissure (1400) runs 1200 through everyone, and everyone within 300 of him is caught
    -- too: TotalDamage magic, MinKnockup up. The first enemy on the line flies longer, up to MaxKnockup at 90% of the
    -- range. The fissure slows by MoveSpeedMod% for SlowZoneDuration.
    R = {
        name = "Glacial Fissure", spell = "BraumRWrapper",
        kind = "line",
        cd = { 130, 130, 115, 100, 85, 85, 85 }, cost = 100, cast = 0.5, anim = "braum_spell4", range = BR.R_RANGE, width = BR.R_W, speed = BR.R_SPEED,
        vfx = { cast = "Braum_R_cas", mis = "Braum_R_mis" },
        dv = { BaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, MoveSpeedMod = { 30, 40, 50, 60, 70, 80, 90 }, SlowZoneDuration = 4, SlowDebuffDuration = 0.25, MinKnockup = 0.6, MaxKnockup = { 0.5, 1, 1.5, 2, 2.5, 3, 3.5 }, MaxKnockupRatio = 0.9 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.6 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Braum_BraumRWrapper_OnCast", mis = "sfx_Braum_BraumRMissile_OnMissileLaunch", hit = "sfx_Braum_BraumRMissile_OnHit" },
        vo = "vo_Braum_BraumRWrapper_cast3D",
        fire = function(T, ctx)
            local sp, r, player, p = ctx.sp, ctx.rank, ctx.player, T.state().p
            local from = player.Position
            T.sound(sp, "mis")
            T.play("sfx_Braum_BraumRWrapper_buffactivate", 0.8)
            T.vfx("Braum_R_PBAOE_Cas", { pos = from })
            Game():ShakeScreen(10)
            for _, e in ipairs(T.enemiesNear(from, T.lu(BR.R_NEAR))) do
                if not e.isGrid then ctx.near = true; T.hit(ctx, e) end
            end
            ctx.near = nil
            T.launch(ctx, { range = BR.R_RANGE, speed = BR.R_SPEED, width = BR.R_W, pierce = true })
            -- the slowing fissure, laid down along the whole line
            local len = T.lu(BR.R_RANGE)
            local room = T.room()
            local z = { from = from, dir = ctx.dir, len = len, left = T.frames(sp.dv.SlowZoneDuration), tickT = 0,
                        slow = T.val(sp.dv.MoveSpeedMod, r) / 100, fx = {}, fxd = {} }
            for d = T.lu(150), len, T.lu(300) do
                local at = from + ctx.dir * d
                if room:IsPositionInRoom(at, 0) then
                    z.fx[#z.fx + 1] = T.vfx("Braum_T_Ground_crack", { pos = at, dir = ctx.dir, track = sp.dv.SlowZoneDuration })
                end
            end
            T.play("sfx_Braum_BraumRMissile_OnMissileCast", 0.6)
            p.zones[#p.zones + 1] = z
        end,
        onHit = function(T, ctx, e)
            if e.isGrid or not T.validTarget(e) then return end
            local sp = D.R
            local dur = sp.dv.MinKnockup
            if not ctx.near and not ctx.firstHit then   -- the first on the line: longer the farther it is
                ctx.firstHit = true
                local far = math.min(1, e.Position:Distance(ctx.from) / T.lu(BR.R_RANGE * sp.dv.MaxKnockupRatio))
                dur = math.max(dur, dur + (T.val(sp.dv.MaxKnockup, ctx.rank) - dur) * far)
                T.vfx("Braum_R_Firstknockup_tar", { follow = e, height = T.midHeight(e), track = dur })
            else
                T.vfx("Braum_R_small_knockup_tar", { follow = e, height = T.midHeight(e), track = dur })
            end
            T.knockUp(e, dur)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = {}, immune = {}, zones = {}, qSlow = {} } end,
        -- the next attack that will stun gets his Concussive Blows swing; with the shield up, his shield swing
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            local s = t and not t.isGrid and p.stacks[GetPtrHash(t)]
            if s and s.n == D.passive.dv.StackCap - 1 then return "braum_passive_attack_01", "sfx_Braum_BraumBasicAttackPassiveOverride" end
            if p.eDir then local a = D.attack.anims; return a[(n % #a) + 1], "sfx_Braum_BraumBasicAttackShieldOverride" end
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid then return end
            local p = T.state().p
            local h = GetPtrHash(t)
            if (p.immune[h] or 0) > 0 then
                T.damage(player, t, T.calc(D.passive, "OnHitDamage", 1), "magic")
                T.vfx("Braum_P_coolddown_hit_tar", { follow = t, height = T.midHeight(t) })
            else
                BR.stack(T, player, t)
            end
        end,
        locomotion = function(T, moving)
            if T.state().p.eDir then return moving and "braum_spell3_run0" or "braum_spell3_idle0", D.anims.runSpeed end
        end,
        ghost = function(T) local K = T.state(); return K ~= nil and K.p.eDir ~= nil end,
        -- Unbreakable: the first hit from the front is nothing, the rest are cut
        ignoreHit = function(T, player, amount, flags, source)
            local p = T.state().p
            if p.eDir and p.eFirst and source and BR.fromFront(T, player, source.Entity) then
                p.eFirst = false
                BR.block(T, player, true)
                return true
            end
        end,
        mitigate = function(T, player, dmg, flags, source)
            local p = T.state().p
            if p.eDir and source and BR.fromFront(T, player, source.Entity) then
                BR.block(T, player, false)
                return dmg * (1 - T.val(D.E.dv.ShieldFacingDRAmount, p.eRank) / 100)
            end
            return dmg
        end,
        tick = function(T, player)
            local p = T.state().p
            BR.tickPassive(T)
            BR.tickZones(T)
            for h, q in pairs(p.qSlow) do   -- Winter's Bite: 70% fading to nothing over 2 s
                q.step = q.step - 1
                if q.step <= 0 then
                    q.step = T.frames(BR.Q_STEP)
                    local left = 1 - q.t / BR.Q_SLOW_FOR
                    if left <= 0 or not q.e:Exists() then p.qSlow[h] = nil
                    else T.slow(q.e, BR.Q_SLOW * left, BR.Q_STEP + 0.05, { 0.6, 0.75, 0.95 }) end
                end
                q.t = q.t + 1 / T.FPS
            end
            if p.eDir then
                if player.Velocity:Length() > 0.5 then p.eDir = player.Velocity:Normalized() end
                BR.intercept(T, player)
            end
        end,
        newRoom = function(T) BR.clear(T) end,
    },
}) D = kit.def
