-- Bard. Numbers from ../reference/league/bard (scripts/champ_info.py bard), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local BA = {}
BA.CHIME_EVERY, BA.CHIME_MAX, BA.CHIME_PICK = 30, 2, 40   -- wiki: ARAM's every 30 s; here a room holds 2 at most
BA.MS_EXTRA, BA.MS_CAP = 0.14, 1.5                        -- wiki: +14% per chime past the first, 150% at most
BA.MEEP_SPLASH, BA.MEEP_CONE = 150, 350                   -- wiki: 150 around the target; the cone's length is a guess
BA.Q_RANGE, BA.Q_SPEED, BA.Q_W, BA.Q_BEHIND = 850, 1500, 120, 300
BA.W_RANGE, BA.W_PICK = 800, 40
BA.E_SPEED_BONUS = 1.33                                   -- Bard and allies travel 33% faster
BA.R_TRAVEL = { 0.65, 1.8 }                               -- wiki: ~0.65 s point blank to ~1.8 s at 3400

function BA.p(T) return T.state().p end

-- Traveler's Call: meeps by chimes collected (wiki's table)
function BA.tier(chimes, list)
    local n = 0
    for _, c in ipairs(list) do if chimes >= c then n = n + 1 end end
    return n
end
function BA.meepCd(T)
    return D.passive.dv.BaseMeepSpawnCD - BA.tier(BA.p(T).chimes, { 20, 40, 55, 70 })
end
function BA.meepMax(T) return 1 + BA.tier(BA.p(T).chimes, { 10, 30, 50, 65, 80, 90, 95, 100 }) end
function BA.meepSlow(T)
    local n = BA.tier(BA.p(T).chimes, { 5, 25, 45, 60, 75, 85 })
    return n > 0 and (0.15 + 0.1 * n) or 0
end
function BA.meepDamage(T)
    local pv = D.passive.dv
    return pv.BaseMeepDamage + pv.DamagePerCheckpoint * math.floor(BA.p(T).chimes / pv.TooltipChimeDamageCheckpoint) + pv.MeepAPRatio * T.ap()
end
function BA.meepHit(T, player, t)
    local p, pv = BA.p(T), D.passive.dv
    if p.meeps <= 0 then return end
    p.meeps = p.meeps - 1
    if p.meeps <= 0 then T.vfxStop(p.meepFx); p.meepFx = nil end
    local dmg, slow = BA.meepDamage(T), BA.meepSlow(T)
    local hits = { t }
    if p.chimes >= 15 then
        local dir = T.dirTo(player.Position, t.Position)
        local seen = { [GetPtrHash(t)] = true }
        local add = function(e) if not e.isGrid and T.validTarget(e) and not seen[GetPtrHash(e)] then seen[GetPtrHash(e)] = true; hits[#hits + 1] = e end end
        for _, e in ipairs(T.enemiesNear(t.Position, T.lu(BA.MEEP_SPLASH))) do add(e) end
        local angle = p.chimes >= 35 and 60 or 30
        for _, e in ipairs(T.inCone(t.Position, dir, BA.MEEP_CONE, angle)) do add(e) end
        T.vfx(p.chimes >= 35 and "Bard_P_Meep_cone60" or "Bard_P_Meep_cone30", { pos = t.Position, dir = dir })
        T.play("sfx_Bard_meep_hit_cone", 0.7)
    end
    for _, e in ipairs(hits) do
        T.damage(player, e, dmg, "magic", true)
        if slow > 0 then T.slow(e, slow, pv.SlowDuration); T.vfx("Bard_P_Meep_slow", { follow = e, height = T.midHeight(e) }) end
        T.vfx("Bard_P_Meep_hit", { follow = e, height = T.midHeight(e) })
    end
    T.play("sfx_Bard_meep_hit", 0.8)
end
function BA.chimeSpawn(T)
    local p = BA.p(T)
    if #p.bells >= BA.CHIME_MAX then return end
    local room = Game():GetRoom()
    local pos
    for _ = 1, 20 do
        local q = room:GetRandomPosition(20)
        if room:GetGridCollisionAtPos(q) == GridCollisionClass.COLLISION_NONE and q:Distance(T.player().Position) > 120 then pos = q; break end
    end
    if not pos then return end
    p.bells[#p.bells + 1] = { pos = pos, fx = T.vfx("Bard_P_Chime", { pos = pos, height = 30, track = 9999 }) }
end
function BA.passiveTick(T, player)
    local p, pv = BA.p(T), D.passive.dv
    -- meeps
    if p.meeps < BA.meepMax(T) then
        p.meepT = p.meepT - 1
        if p.meepT <= 0 then
            p.meepT = T.frames(BA.meepCd(T))
            p.meeps = p.meeps + 1
            T.vfx("Bard_P_Meep_appear", { model = true })
            T.play("sfx_Bard_BardMeepSpawn", 0.5)
            if not p.meepFx then p.meepFx = T.vfx("Bard_P_Meep_Flight_Idle", { model = true }) end
        end
    else
        p.meepT = T.frames(BA.meepCd(T))
    end
    -- chimes
    p.bellT = p.bellT - 1
    if p.bellT <= 0 then p.bellT = T.frames(BA.CHIME_EVERY); BA.chimeSpawn(T) end
    for i = #p.bells, 1, -1 do
        local b = p.bells[i]
        if b.pos:Distance(player.Position) <= player.Size + BA.CHIME_PICK then
            table.remove(p.bells, i)
            T.vfxStop(b.fx)
            p.chimes = p.chimes + 1
            T.restoreMana(pv.TooltipManaRestore / 100 * T.maxMana())
            p.speed = math.min(pv.MaxSpeedStacks, p.speed + 1)
            local ms = math.min(BA.MS_CAP, pv.TooltipMSPerStack / 100 + BA.MS_EXTRA * (p.speed - 1))
            T.buff("Traveler's Call", { ms = ms, seconds = pv.SpeedStackDuration, onEnd = function() BA.p(T).speed = 0 end })
            T.vfx("Bard_P_Collection_speedlines", { model = true })
            T.play("sfx_Bard_BardPChimePickedUp", 0.8)
            if p.chimes % 5 == 0 then
                T.vfx("Bard_P_Collection_upgrade_ceremony", { model = true })
                T.play("sfx_Bard_BardPChimePickedUp_upgradeceremony", 0.8)
            end
        end
    end
end

-- Cosmic Binding: the bolt hits the first enemy and goes on 300 behind it; a second enemy or a rock/wall there stuns
-- both (and the second takes the damage too), otherwise the first is slowed
function BA.qFirst(T, ctx, t)
    local sp, player = D.Q, ctx.player
    T.damage(player, t, T.calc(sp, "TotalDamage", ctx.rank), "magic", true)
    T.play("sfx_Bard_BardQMissile_OnHit", 0.8)
    local dir = ctx.dir
    local room = Game():GetRoom()
    local reach, wall = T.lu(BA.Q_BEHIND), false
    for d = 10, reach, 10 do
        local q = t.Position + dir * (d + t.Size)
        local c = room:GetGridCollisionAtPos(q)
        if not room:IsPositionInRoom(q, 0) or c == GridCollisionClass.COLLISION_SOLID or c == GridCollisionClass.COLLISION_WALL then
            reach, wall = d, true; break
        end
    end
    local c2 = { player = player, rank = ctx.rank, sp = sp, key = "Q", hits = { [GetPtrHash(t)] = true }, dir = dir }
    T.play("sfx_Bard_BardQMissile2_OnMissileLaunch", 0.7)
    local beam = T.vfx("Bard_Q_beam", { follow = t, height = T.midHeight(t), track = 0.5 })
    local m = T.launch(c2, { from = t.Position + dir * t.Size, dir = dir, range = reach / T.lu(1), speed = BA.Q_SPEED, width = BA.Q_W,
        height = 50, vfx = "Bard_Q_Missile2_mis",
        onArrive = function(T, c, e)
            if e == t or e.isGrid or not T.validTarget(e) then return end
            T.damage(player, e, T.calc(sp, "TotalDamage", c.rank), "magic", true)
            BA.bind(T, t, c.rank); BA.bind(T, e, c.rank)
        end })
    m.onEnd = function(T, c, pos)
        if wall then
            T.vfx("Bard_Q_stun_flash_wall", { pos = pos })
            BA.bind(T, t, c.rank)
        elseif t:Exists() then
            T.slow(t, sp.dv.SlowAmountPercentage / 100, T.val(sp.dv.SlowDuration, c.rank))
            T.vfx("Bard_Q_SlowHit", { follow = t, height = T.midHeight(t) })
        end
    end
end
function BA.bind(T, e, rank)
    if not e:Exists() or e:IsDead() then return end
    T.stun(e, T.val(D.Q.dv.StunDuration, rank))
    T.vfx("Bard_Q_stun_flash", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Bard_BardQShackleDebuff_buffactivate", 0.8)
end

-- Caretaker's Shrine: up to 3; it grows from MinimumHeal to MaximumHeal over 5 s; Bard stepping on it heals and
-- speeds up (decaying over 1.5 s); a monster stepping on it destroys it
function BA.shrineTick(T, player)
    local p, sp = BA.p(T), D.W
    for i = #p.shrines, 1, -1 do
        local s = p.shrines[i]
        s.age = s.age + 1
        if s.age == T.frames(sp.dv.ChargeupTime) then
            T.vfxStop(s.fx)
            s.fx = T.vfx("Bard_W_pack_charged", { pos = s.pos, track = 9999 })
            T.play("sfx_Bard_BardWHealthPack_charged", 0.5)
        end
        local enemy
        for _, e in ipairs(T.enemiesNear(s.pos, T.lu(BA.W_PICK) + 10)) do
            if not e.isGrid and T.validTarget(e) then enemy = e; break end
        end
        if enemy then
            table.remove(p.shrines, i)
            T.vfxStop(s.fx)
            T.vfx("Bard_W_pack_disappear", { pos = s.pos })
            T.play("sfx_Bard_BardWHealthPack_destroy", 0.7)
        elseif s.pos:Distance(player.Position) <= player.Size + T.lu(BA.W_PICK) then
            table.remove(p.shrines, i)
            T.vfxStop(s.fx)
            local f = math.min(1, s.age / T.frames(sp.dv.ChargeupTime))
            local lo, hi = T.calc(sp, "InitialHeal", s.rank), T.calc(sp, "MaxHeal", s.rank)
            T.heal(player, lo + (hi - lo) * f)
            T.buff("Caretaker's Shrine " .. p.shrineN, { ms = T.calc(sp, "Calc_MoveSpeed", s.rank), seconds = sp.dv.MoveSpeed_Duration, decay = true })
            p.shrineN = p.shrineN + 1
            T.vfx("Bard_W_Pack_Stomp", { pos = s.pos })
            T.vfx("Bard_W_heal", { model = true })
            T.vfx("Bard_W_speed", { model = true, track = sp.dv.MoveSpeed_Duration })
            T.play("sfx_Bard_BardWActualHealing_OnBuffActivate", 0.8)
        end
    end
end

-- Magical Journey: a door before the first rock or wall-run in front of him, an exit past it (up to 2600); for 10 s
-- walking into the door carries him through at 900 x 1.33
function BA.corridor(T, from, dir)
    local room = Game():GetRoom()
    local free = function(q) return room:IsPositionInRoom(q, 0) and room:GetGridCollisionAtPos(q) == GridCollisionClass.COLLISION_NONE end
    local door, inside
    local step = 10
    for d = step, T.lu(D.E.range), step do
        local q = from + dir * d
        if not room:IsPositionInRoom(q, 0) then return end
        if not free(q) then door = from + dir * math.max(0, d - step); inside = d; break end
    end
    if not door then return end
    for d = inside, inside + T.lu(D.E.radius), step do
        local q = from + dir * d
        if not room:IsPositionInRoom(q, 0) then return end
        if free(q) then return door, q + dir * 10 end
    end
end
function BA.doorTick(T, player)
    local p, sp = BA.p(T), D.E
    local d = p.door
    if not d then return end
    d.left = d.left - 1
    if d.left <= 0 then
        p.door = nil
        T.vfxStop(d.fx); T.vfxStop(d.fx2); T.vfxStop(d.line)
        return
    end
    if not T.dashing() and player.Position:Distance(d.door) <= player.Size + 16 then
        T.play("sfx_Bard_BardEDoorMovement_buffactivate", 0.8)
        local ctx = { key = "E", sp = sp, rank = d.rank, player = player, dir = T.dirTo(d.door, d.exit) }
        local fx = T.vfx("Bard_E_traveler", { model = true })
        player.Position = d.door
        T.dash(ctx, d.exit, sp.dv.BaseTravelSpeed * BA.E_SPEED_BONUS, { onEnd = function(T, c, pos)
            T.vfxStop(fx)
            T.vfx("Bard_E_Exit", { pos = pos })
        end })
    end
end

-- Tempered Fate: after the flight, everything within 350 is put in stasis for 2.5 s (monsters stunned, Bard
-- untouchable and frozen)
function BA.rTick(T, player)
    local p, sp = BA.p(T), D.R
    for i = #p.fates, 1, -1 do
        local f = p.fates[i]
        f.left = f.left - 1
        if f.left <= 0 then
            table.remove(p.fates, i)
            T.vfxStop(f.warn)
            T.vfx("Bard_R_explo", { pos = f.pos })
            T.play("sfx_Bard_BardR_explo", 1)
            for _, e in ipairs(T.enemiesNear(f.pos, T.lu(sp.radius))) do
                if not e.isGrid and e:Exists() and not e:IsDead() then
                    T.stun(e, sp.dv.RStasisDuration)
                    T.vfx("Bard_R_Stasis_Skin_Full", { follow = e, height = T.midHeight(e), track = sp.dv.RStasisDuration })
                end
            end
            if player.Position:Distance(f.pos) <= T.lu(sp.radius) + player.Size then
                p.stasis = T.frames(sp.dv.RStasisDuration)
                T.vfx("Bard_R_Stasis_Skin_Full", { model = true, track = sp.dv.RStasisDuration })
                T.endChannel("stasis")
            end
            T.play("sfx_Bard_bardr_stasis_tar", 0.8)
        end
    end
    if (p.stasis or 0) > 0 then
        p.stasis = p.stasis - 1
        T.stopMoving()
        player.Velocity = Vector(0, 0)
    end
end

local kit = T.define("bard", {
    base = { hp = 630, hpLvl = 103, regen = 5.5, regenLvl = 0.55, ad = 52, adLvl = 3, armor = 32, armorLvl = 4.7, mr = 30, mrLvl = 1.3, ms = 335, range = 500, as = 0.658, asLvl = 0.02, windupOffset = -0.1 },
    mana = { 350, 50, 1.2, 0.09 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "bard_idle01", run = "bard_run01", death = "bard_death", runSpeed = 335,   -- the run clip has no feet to measure: base MS
        len = {
            bard__channel_transition = 0.37, bard_attack01 = 3.03, bard_attack02 = 3.2, bard_attack03 = 2.83,
            bard_channel_loop = 1.03, bard_channel_windup = 1.37, bard_crit = 2.63, bard_dance = 5.23,
            bard_dance_loop = 3.87, bard_death = 5.03, bard_float_0 = 0.2, bard_float_idle01 = 1.37,
            bard_float_idlein = 2.03, bard_float_left = 0.8, bard_float_right = 0.8, bard_float_run01 = 1.37,
            bard_float_run01_boost = 1.07, bard_float_run01_into = 1.13, bard_float_run01_out = 2.1, bard_float_spell2 = 1.6,
            bard_float_spell3 = 0.93, bard_idle01 = 13.37, bard_idle02 = 4.1, bard_idle1 = 0.03,
            bard_idle_in = 1.67, bard_joke = 10.77, bard_knockup = 1.47, bard_laugh = 5.07,
            bard_recall = 9.07, bard_run01 = 1.47, bard_run_haste = 1.43, bard_run_slow = 1.5,
            bard_spell1 = 1.3, bard_spell2 = 1.13, bard_spell3 = 0.97, bard_spell4 = 1.53,
            bard_stun = 1.37, bard_taunt = 7.87, bard_turntech_left = 0.47, bard_turntech_right = 0.47,
        },
        impact = { bard_attack01 = 10.5, bard_attack02 = 10.5, bard_attack03 = 10.5, bard_crit = 12 },   -- castFrame
    },
    attack = {
        anims = { "bard_attack01", "bard_attack02", "bard_attack03" }, crit = "bard_crit",
        snd = { "sfx_Bard_BardBasicAttack", "sfx_Bard_BardBasicAttack2", "sfx_Bard_BardBasicAttack3" },
        missile = { vfx = "Bard_BA_Mis", speed = 2000 },
        hit = "Bard_BA_Tar", critHit = "Bard_BA_Crit_Tar",
    },
    greet = "vo_Bard_Move2DStandard",
    killVo = "vo_Bard_Laugh3DGeneral",
    -- Traveler's Call: chimes in the room every 30 s, meeps on his attacks (BA.passiveTick, BA.meepHit)
    passive = {
        name = "Traveler's Call",
        dv = { TooltipMSPerStack = 24, TooltipMSMax = 150, TooltipManaRestore = 12, BaseMeepSpawnCD = 8, BaseMeepDamage = 30, TooltipChimeDamageCheckpoint = 5, DamagePerCheckpoint = 6, SlowDuration = 1, ChimesPerUpgrade = { 0, 5, 5, 5, 5, 5, 5 }, MeepAPRatio = 0.4, MaxSpeedStacks = 10, SpeedStackDuration = 20 },
        calc = {
            MeepDamageNoChime = function(T, v, c) return v("BaseMeepDamage") + v("MeepAPRatio") * T.ap() end,
            MeepCd = function(T, v, c) return T.state() and BA.meepCd(T) or v("BaseMeepSpawnCD") end,
            MeepMax = function(T, v, c) return T.state() and BA.meepMax(T) or 1 end,
            ChimesForSlowUpgrade = function(T, v, c) return (v("ChimesPerUpgrade")) * (1) end,
            ChimesForSplashDamageUpgrade = function(T, v, c) return (v("ChimesPerUpgrade")) * (3) end,
            ChimesForSplashAreaUpgrade = function(T, v, c) return (v("ChimesPerUpgrade")) * (7) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Cosmic Binding: BA.qFirst, BA.bind
    Q = {
        name = "Cosmic Binding", spell = "BardQ",
        kind = "custom",
        cd = { 12, 11, 10, 9, 8, 7, 7 }, cost = 60, cast = 0.25, anim = "bard_spell1", range = BA.Q_RANGE,
        snd = { cast = "sfx_Bard_BardQ_OnCast", mis = false, hit = false },
        vfx = { cast = "Bard_Q_cas" },
        dv = { BaseDamage = { 35, 80, 125, 170, 215, 260, 305 }, APRatio = 1, SlowAmountPercentage = 60, SlowDuration = { 0.8, 1, 1.2, 1.4, 1.6, 1.8, 2 }, StunDuration = { 0.8, 1, 1.2, 1.4, 1.6, 1.8, 2 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            T.play("sfx_Bard_BardQMissile_OnMissileLaunch", 0.8)
            T.launch(ctx, { dir = ctx.dir, range = BA.Q_RANGE, speed = BA.Q_SPEED, width = BA.Q_W, height = 50, vfx = "Bard_Q_Missile_mis",
                onArrive = function(T, c, t) if not t.isGrid and T.validTarget(t) then BA.qFirst(T, c, t) end end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Caretaker's Shrine: BA.shrineTick
    W = {
        name = "Caretaker's Shrine", spell = "BardW",
        kind = "custom",
        cd = 0, cost = 70, cast = 0.25, anim = "bard_spell3", range = BA.W_RANGE,
        charges = 2, chargeCd = "AmmoRechargeTime",
        snd = { cast = "sfx_Bard_BardWHealthPack_OnCast", mis = false, hit = false },
        vfx = { cast = "Bard_W_hand_cas" },
        vo = "vo_Bard_BardWHealthPack_cast3D", voChance = 0.3,
        dv = { ChargeupTime = 5, MaxPacks = 3, HealingMult = 1, Ammo_Limit = 2, Ammo_Cooldown = 18, MoveSpeed_Duration = 1.5, MoveSpeed_Base = { 0.175, 0.2, 0.225, 0.25, 0.275, 0.3, 0.325 }, MoveSpeed_Ratio = 0.0006, APRatio_Min = 0.4, APRatio_Max = 0.7, MinimumHeal = { 0, 25, 50, 75, 100, 125, 150 }, MaximumHeal = { 12.5, 50, 87.5, 125, 162.5, 200, 237.5 }, Effect3Amount = 3, Effect8Amount = 5, AmmoRechargeTime = 18 },
        calc = {
            InitialHeal = function(T, v, c) return (v("MinimumHeal") + v("APRatio_Min") * T.ap()) * (v("HealingMult")) end,
            MaxHeal = function(T, v, c) return (v("MaximumHeal") + v("APRatio_Max") * T.ap()) * (v("HealingMult")) end,
            Calc_MoveSpeed = function(T, v, c) return v("MoveSpeed_Base") + v("MoveSpeed_Ratio") * T.ap() end,
        },
        pct = { Calc_MoveSpeed = true },
        fire = function(T, ctx)
            local p, sp = BA.p(T), ctx.sp
            local room = Game():GetRoom()
            local pos = ctx.point
            if room:GetGridCollisionAtPos(pos) ~= GridCollisionClass.COLLISION_NONE then pos = room:FindFreeTilePosition(pos, 0) end
            if #p.shrines >= sp.dv.MaxPacks then
                local old = table.remove(p.shrines, 1)
                T.vfxStop(old.fx)
                T.vfx("Bard_W_pack_disappear", { pos = old.pos })
            end
            p.shrines[#p.shrines + 1] = { pos = pos, age = 0, rank = ctx.rank, fx = T.vfx("Bard_W_pack_charging", { pos = pos, track = 9999 }) }
            T.play("sfx_Bard_BardWHealthPack_grow", 0.6)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Magical Journey: BA.corridor, BA.doorTick
    E = {
        name = "Magical Journey", spell = "BardE",
        indicatorWall = function(T, player, aim)
            local door, exit = BA.corridor(T, player.Position, T.dirTo(player.Position, aim))
            return door and { door, exit }
        end,
        kind = "custom",
        cd = { 22, 22, 20.5, 19, 17.5, 16, 16 }, cost = 30, cast = 0.25, anim = "bard_spell2", range = 900, radius = 2600,
        snd = { cast = "sfx_Bard_BardE_OnCast", mis = false, hit = false },
        vfx = { cast = "Bard_E_cas" },
        dv = { FriendlyMovementBonusPercentage = 33, DoorDuration = 10, BaseTravelSpeed = 900, Effect1Amount = 10, Effect2Amount = 33, Effect3Amount = 900 },
        canCast = function(T, ctx) return BA.corridor(T, ctx.player.Position, ctx.dir) ~= nil end,
        fire = function(T, ctx)
            local p, sp = BA.p(T), ctx.sp
            local door, exit = BA.corridor(T, ctx.player.Position, ctx.dir)
            if not door then return end
            if p.door then T.vfxStop(p.door.fx); T.vfxStop(p.door.fx2); T.vfxStop(p.door.line) end
            p.door = { door = door, exit = exit, rank = ctx.rank, left = T.frames(sp.dv.DoorDuration),
                       fx = T.vfx("Bard_E_Door", { pos = door, dir = ctx.dir, track = sp.dv.DoorDuration }),
                       fx2 = T.vfx("Bard_E_Exit", { pos = exit, dir = ctx.dir, track = sp.dv.DoorDuration }),
                       line = T.vfx("Bard_E_Corridor", { pos = (door + exit) * 0.5, dir = ctx.dir, track = sp.dv.DoorDuration }) }
            T.play("sfx_Bard_BardECreateDoor_OnBuffActivate", 0.8)
            T.play("sfx_Bard_BardECreateDoor_exitappear", 0.6)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Tempered Fate: BA.rTick
    R = {
        name = "Tempered Fate", spell = "BardR",
        kind = "custom",
        cd = { 10, 110, 95, 80, 10, 10, 10 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.5, anim = "bard_spell4", range = 3400, radius = 350,
        snd = { cast = "sfx_Bard_BardR_OnCast", mis = false, hit = false },
        dv = { RStasisDuration = 2.5 },
        fire = function(T, ctx)
            local p, sp, player = BA.p(T), ctx.sp, ctx.player
            local d = ctx.point:Distance(player.Position) / T.lu(sp.range)
            local sec = BA.R_TRAVEL[1] + (BA.R_TRAVEL[2] - BA.R_TRAVEL[1]) * math.min(1, d)
            T.play("sfx_Bard_BardR_mis", 0.8)
            T.vfx("Bard_R_mis", { pos = ctx.point, height = 120, track = sec })
            p.fates[#p.fates + 1] = { pos = ctx.point, left = T.frames(sec),
                warn = T.vfx("Bard_R_Stasis_tar_warn_red", { pos = ctx.point, track = sec }) }
            T.play("sfx_Bard_BardR_warn_oba", 0.6)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "chimes" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { chimes = 0, meeps = 0, meepT = 0, bells = {}, bellT = 90, speed = 0, shrines = {}, shrineN = 0, fates = {}, stasis = 0 } end,
        newRoom = function(T)
            local p = BA.p(T)
            for _, b in ipairs(p.bells) do T.vfxStop(b.fx) end
            for _, s in ipairs(p.shrines) do T.vfxStop(s.fx) end
            p.bells, p.shrines, p.door, p.fates, p.stasis = {}, {}, nil, {}, 0
            p.bellT = T.frames(3)   -- a fresh room calls a chime soon
            if p.meeps > 0 then p.meepFx = T.vfx("Bard_P_Meep_Flight_Idle", { model = true }) end
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid or not T.validTarget(t) then return end
            BA.meepHit(T, player, t)
        end,
        ignoreHit = function(T) local K = T.state(); return K ~= nil and (K.p.stasis or 0) > 0 end,
        noAttack = function(T) local K = T.state(); return K ~= nil and (K.p.stasis or 0) > 0 end,
        slotText = function(T, k) if k == "E" and BA.p(T).door then return "E" end end,
        tick = function(T, player)
            BA.passiveTick(T, player)
            BA.shrineTick(T, player)
            BA.doorTick(T, player)
            BA.rTick(T, player)
        end,
    },
}) D = kit.def
