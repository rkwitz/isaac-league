-- Naafiri. Numbers from ../reference/league/naafiri (scripts/champ_info.py naafiri), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local NF = {}
NF.Q_RANGE, NF.Q_SPEED, NF.Q_WIDTH = 900, 1700, 75   -- NaafiriQ: the bins' 150-wide dagger (75 centre to edge)
NF.E_MIN, NF.E_MAX = 250, 450        -- NaafiriE's MinDashDistance / DashDistance
NF.R_RANGE, NF.R_FRONT = 900, 125    -- Hounds' Pursuit: reach, and she lands 125 in front of the target (the wiki)
NF.R_CHANNEL = 0.75                  -- NaafiriW mChannelDuration
NF.W_SPAWN_AT = 1.25                 -- the wiki: Call of the Pack's two extra packmates come at 1.25 s
NF.W_PACK_GONE = 0.9                 -- the wiki: her packmates vanish for the first 0.9 s
NF.PACK_RANGE = 125                  -- the wiki: packmate attack range
NF.PACK_LENS = { attack1 = 2.03, attack2 = 2.13, attack3 = 2.13, death1 = 2.03, idle1 = 5.7, runvariant2 = 0.77, toidle1c = 1.43,
    spell2dash = 0.23, attackdash1 = 1.37 }

function NF.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- We Are More: packmates (pets) up to PackmateCap, one more every PackmateSpawnCooldown; they go for what she hits
-- (PackmateTauntDuration) for PackmateTotalDamage a bite, 30% more for the next 3 after one of her abilities
function NF.pack(T)
    local out = {}
    for _, m in ipairs(NF.p(T).pack) do if not m.gone and not m.dying then out[#out + 1] = m end end
    NF.p(T).pack = out
    return out
end
function NF.spawnMate(T, pos, seconds)
    local p, player = NF.p(T), T.player()
    local m = T.pet({ model = "naafiri_packmate", pos = T.room():GetClampedPosition(pos, 15), seconds = seconds or 1e7,
        ms = T.ms(), range = NF.PACK_RANGE, impact = 10 / 30, runSpeed = 288.5, leash = 500,
        anims = { spawn = "toidle1c", idle = "idle1", run = "runvariant2", attacks = { "attack1", "attack2", "attack3" }, death = "death1" },
        lens = NF.PACK_LENS,
        as = function(T, pet) return 1 / T.attackSeconds(player) end,
        snd = function(T, pet) return "sfx_Naafiri_PackmateBasicAttack_cast" end,
        onHit = function(T, pet, e) NF.bite(T, player, pet, e) end,
        tick = function(T, pet) pet.o.ms = T.ms() end })
    m.extra = seconds ~= nil
    T.vfx("Naafiri_P_Spawn_Packmate", { pos = m.pos })
    T.play("sfx_Naafiri_NaafiriPackmate_buffactivate", 0.3)
    p.pack[#p.pack + 1] = m
    return m
end
function NF.bite(T, player, pet, e)
    local p = NF.p(T)
    local dmg = T.calc(D.passive, "PackmateTotalDamage", 1)
    if p.frenzy > 0 and (pet.frenzy or 0) < D.passive.dv.PackmateFrenzyMaxCounters then
        pet.frenzy = (pet.frenzy or 0) + 1
        dmg = dmg * D.passive.dv.PackmateFrenzyDamageMult
    end
    p.biting = true
    T.damage(player, e, dmg, "physical", true)
    p.biting = false
    T.vfx("Naafiri_Basic_Attack_Hit_01", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Naafiri_PackmateBasicAttack_OnHit", 0.3)
end
-- she hit something: the pack goes for it for PackmateTauntDuration
function NF.command(T, e)
    if not e or e.isGrid or not T.validTarget(e) then return end
    local p = NF.p(T)
    p.focus, p.focusLeft = e, T.frames(D.passive.dv.PackmateTauntDuration)
    for _, m in ipairs(NF.pack(T)) do if not m.hidden then T.petOrder(m, e, nil) end end
end
function NF.passiveCut(T, sec)
    local p = NF.p(T)
    p.spawnCd = math.max(0, p.spawnCd - T.frames(sec))
end
function NF.packTick(T, player)
    local p = NF.p(T)
    if p.frenzy > 0 then
        p.frenzy = p.frenzy - 1
        if p.frenzy == 0 then for _, m in ipairs(NF.pack(T)) do m.frenzy = 0 end end
    end
    if p.focusLeft > 0 then
        p.focusLeft = p.focusLeft - 1
        if p.focusLeft == 0 or not alive(p.focus) then
            p.focusLeft, p.focus = 0, nil
            for _, m in ipairs(NF.pack(T)) do if not m.hidden then T.petOrder(m, nil, nil) end end
        end
    end
    -- hidden packmates (recalled by Call of the Pack / Eviscerate) reappear by her
    for _, m in ipairs(NF.pack(T)) do
        if m.hidden then
            m.hidden = m.hidden - 1
            m.pos, m.dormant = player.Position, true
            if m.hidden <= 0 then
                m.hidden, m.dormant = nil, false
                local a = math.random() * 2 * math.pi
                m.pos = T.room():GetClampedPosition(player.Position + Vector(math.cos(a), math.sin(a)) * T.lu(90), 15)
                T.vfx("Naafiri_P_Spawn_Packmate02", { pos = m.pos })
            end
        end
    end
    local n = 0
    for _, m in ipairs(NF.pack(T)) do if not m.extra then n = n + 1 end end
    if n >= T.calc(D.passive, "PackmateCap", 1) then return end
    if p.spawnCd > 0 then p.spawnCd = p.spawnCd - 1; return end
    p.spawnCd = T.frames(T.calc(D.passive, "PackmateSpawnCooldown", 1))
    NF.spawnMate(T, player.Position + Vector(math.random() * 2 - 1, math.random() * 2 - 1):Resized(T.lu(80)))
    T.vfx("Naafiri_P_Spawn_Naafiri", { model = true })
end
-- hide the pack (they reappear by her after `sec`)
function NF.recall(T, sec)
    for _, m in ipairs(NF.pack(T)) do
        m.hidden = math.max(m.hidden or 0, T.frames(sec))
        m.order, m.goTo, m.swing = nil, nil, nil
        T.vfx("Naafiri_E_Packmate_Disappear", { pos = m.pos })
    end
end

-- Darkin Daggers: a dagger at the first enemy hit (TotalDamageFirstCast and a 5 s bleed); within 4 s (from 0.75 s)
-- the recast throws again: on a bleeding enemy it deals the rest of the bleed plus TotalMinDamageSecondCast to
-- TotalMaxDamageSecondCast by its missing health, and heals her TotalHealSecondCast
function NF.daggers(T, ctx, second)
    local p, player = NF.p(T), ctx.player
    local r = ctx.rank
    T.vo(second and "vo_Naafiri_NaafiriQRecast_cast3D" or "vo_Naafiri_NaafiriQ_cast3D", 0.4)
    T.play(second and "sfx_Naafiri_NaafiriQRecast_OnMissileLaunch" or "sfx_Naafiri_NaafiriQ_OnMissileLaunch", 0.6)
    T.launch(ctx, { from = player.Position, dir = ctx.dir, range = NF.Q_RANGE, speed = NF.Q_SPEED, width = NF.Q_WIDTH, height = 60, vfx = "Naafiri_Q_Mis",
        onArrive = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            local h = GetPtrHash(e)
            local b = p.bleeds[h]
            if second and b then
                p.bleeds[h] = nil
                T.vfxStop(b.fx)
                local cur, max = T.leagueHp(e)
                local miss = max > 0 and math.max(0, math.min(1, 1 - cur / max)) or 0
                local lo, hi = T.calc(D.Q, "TotalMinDamageSecondCast", r), T.calc(D.Q, "TotalMaxDamageSecondCast", r)
                T.damage(player, e, b.perTick * b.ticks + lo + (hi - lo) * miss, "physical", true)
                T.vfx("Naafiri_Q_Missile_Bleeding_Tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Naafiri_NaafiriQRecast_OnHit", 0.7)
                T.heal(player, T.calc(D.Q, "TotalHealSecondCast", r))
                T.vfx("Naafiri_Q_Heal", { model = true })
            else
                T.damage(player, e, T.calc(D.Q, "TotalDamageFirstCast", r), "physical", true)
                T.vfx("Naafiri_Q_Missile_Tar", { follow = e, height = T.midHeight(e) })
                T.play(second and "sfx_Naafiri_NaafiriQRecast_OnHit" or "sfx_Naafiri_NaafiriQ_OnHit", 0.6)
                if alive(e) then
                    if b then T.vfxStop(b.fx) end
                    local ticks = math.floor(D.Q.dv.BleedDuration / D.Q.dv.BleedInterval)
                    p.bleeds[h] = { e = e, ticks = ticks, perTick = T.calc(D.Q, "TotalBleedDamage", r) / ticks, next = T.frames(D.Q.dv.BleedInterval),
                        fx = T.vfx("Naafiri_Q_Bleed_Tick", { follow = e, height = T.midHeight(e), track = D.Q.dv.BleedDuration }) }
                    T.play("sfx_Naafiri_NaafiriQBleed_oba", 0.4)
                end
            end
            NF.command(T, e)
            NF.leap(T, e)
        end })
    if not second then
        T.state().s.Q.recast = { left = T.frames(D.Q.dv.RecastWindow), text = "Q", lock = T.frames(D.Q.dv.RecastLockout) }
    end
end
function NF.recastQ(T, rc, player, aim)
    if rc.lock > 0 then return false end
    T.state().s.Q.recast = nil
    local d = aim - player.Position
    local ctx = { key = "Q", sp = D.Q, rank = T.rank("Q"), player = player, aim = aim, dir = d:Length() > 1 and d:Normalized() or Vector(1, 0) }
    T.playAction("spell1_idle", 1, ctx.dir, true)
    T.play("sfx_Naafiri_NaafiriQRecast_OnCast", 0.6)
    T.windup({ key = "Q", seconds = 0.25, fn = function(T)   -- NaafiriQRecast's mCastTime
        NF.daggers(T, ctx, true)
        NF.afterAbility(T)
    end })
    return true
end
-- the pack leaps at the dagger's first enemy (LeapSpeed)
function NF.leap(T, e)
    for _, m in ipairs(NF.pack(T)) do
        if not m.hidden and m.pos:Distance(e.Position) <= T.lu(D.passive.dv.LeapMax) then
            T.vfx("Naafiri_P_Packmate_Leap", { pos = m.pos })
            m.pos = T.room():GetClampedPosition(e.Position + (m.pos - e.Position):Resized(e.Size + T.lu(40)), 15)
        end
    end
    T.play("sfx_Naafiri_PackmatePounce_Qhit_cast", 0.4)
end
function NF.bleedTick(T, player)
    local p = NF.p(T)
    for h, b in pairs(p.bleeds) do
        if not alive(b.e) then p.bleeds[h] = nil; T.vfxStop(b.fx)
        else
            b.next = b.next - 1
            if b.next <= 0 then
                b.next = T.frames(D.Q.dv.BleedInterval)
                b.ticks = b.ticks - 1
                p.bleedTick = true
                T.damage(player, b.e, b.perTick, "physical", true)
                p.bleedTick = false
                if b.ticks <= 0 then p.bleeds[h] = nil; T.vfxStop(b.fx); T.play("sfx_Naafiri_NaafiriQBleed_obd", 0.3) end
            end
        end
    end
    local rc = T.state().s.Q.recast
    if rc and rc.lock > 0 then rc.lock = rc.lock - 1 end
end

-- The Call of the Pack: untargetable 1 s, her pack vanishes 0.9 s and comes back by her; 2 more packmates
-- at 1.25 s for the rest of the hunt; BonusAD and MoveSpeedAmount for Duration
function NF.call(T, ctx)
    local p, player = NF.p(T), ctx.player
    local sec = D.W.dv.Duration
    p.untarget = T.frames(D.W.dv.UntargetableDuration)
    NF.recall(T, NF.W_PACK_GONE)
    p.extraIn = T.frames(NF.W_SPAWN_AT)
    p.extraFor = sec - NF.W_SPAWN_AT
    T.play("sfx_Naafiri_NaafiriR_cast", 0.8)
    T.vo("vo_Naafiri_NaafiriW_cast3D", 0.5)
    T.windup({ key = "W", seconds = 0.75, move = 0, fn = function(T)   -- NaafiriR's mCastTime; she walks through it
        T.buff("hunt", { ad = T.calc(D.W, "BonusAD", ctx.rank), ms = T.val(D.W.dv.MoveSpeedAmount, ctx.rank), seconds = sec, onEnd = function()
            T.play("sfx_Naafiri_NaafiriR_OnBuffDeactivate", 0.5)
        end })
        T.vfx("Naafiri_R_Transform", { model = true })
        T.vfx("Naafiri_R_Buff", { model = true, track = sec })
        T.vfx("Naafiri_R_Movespeed", { model = true, track = sec })
    end })
end
function NF.callTick(T, player)
    local p = NF.p(T)
    if p.untarget > 0 then p.untarget = p.untarget - 1 end
    if p.extraIn > 0 then
        p.extraIn = p.extraIn - 1
        if p.extraIn == 0 then
            for i = 1, D.W.dv.PackmatesToAdd do
                local m = NF.spawnMate(T, player.Position + Vector(i == 1 and -1 or 1, 0.4) * T.lu(90), p.extraFor)
                T.petVfx(m, "Naafiri_R_Buff_Packmate", p.extraFor)
            end
        end
    end
end

-- Eviscerate: a dash (250 - 450) cutting through for TotalDamageFirstSlash, then a flurry (230 around her) for
-- TotalDamageSecondSlash; the pack vanishes and reappears by her
function NF.eviscerate(T, ctx)
    local player = ctx.player
    local d = (ctx.point or ctx.aim or player.Position) - player.Position
    local len = math.max(T.lu(NF.E_MIN), math.min(T.lu(NF.E_MAX), d:Length()))
    local dir = d:Length() > 1 and d:Normalized() or ctx.dir
    local to = T.room():GetClampedPosition(player.Position + dir * len, player.Size)
    NF.recall(T, len / (T.lu(D.E.dv.DashSpeed) / T.FPS) / T.FPS + 0.1)
    T.vfx("Naafiri_E_Dash", { model = true, track = 0.6 })
    T.vo("vo_Naafiri_NaafiriE_cast3D", 0.4)
    T.dash(ctx, to, D.E.dv.DashSpeed, { hitPath = true, width = 60,
        spec = { dmg = { calc = "TotalDamageFirstSlash", type = "physical" }, vfx = { hit = "Naafiri_E_Tar" } },
        onEnd = function(T, c, at)
            T.vfx("Naafiri_E_SecondHit", { pos = at })
            T.play("sfx_Naafiri_NaafiriE_hit", 0.7)
            local first
            for _, e in ipairs(T.enemiesNear(at, T.lu(D.E.dv.RadiusSecondSlash))) do
                if not e.isGrid and T.validTarget(e) then
                    T.damage(player, e, T.calc(D.E, "TotalDamageSecondSlash", ctx.rank), "physical", true)
                    T.vfx("Naafiri_E_Tar", { follow = e, height = T.midHeight(e) })
                    first = first or e
                end
            end
            for _, m in ipairs(NF.pack(T)) do T.vfx("Naafiri_E_SecondHit_Packmate", { pos = at }) ; break end
            if first then NF.command(T, first) end
        end })
end

-- Hounds' Pursuit: she and the pack wind up 0.75 s on an enemy within 900, then dash (1800) to land 125 before
-- it: TotalDamage and a 99% slow (0.25 s); each packmate PackmateDamage. A kill within 7 s allows a free recast
-- within 12 s that first grants ShieldTotal for 3 s. If the target is lost, half the cooldown comes back.
function NF.pursuit(T, ctx, again)
    local p, player = NF.p(T), ctx.player
    local t = ctx.target
    if not t then return end
    T.vo("vo_Naafiri_NaafiriR_cast3D", 0.5)
    T.play("sfx_Naafiri_NaafiriW_cast", 0.7)
    if again then
        T.shield(T.calc(D.R, "ShieldTotal", ctx.rank), D.R.dv.ShieldDuration)
        T.vfx("Naafiri_R_Shield", { model = true, track = D.R.dv.ShieldDuration })
    end
    local wind = T.vfx("Naafiri_W_Windup", { model = true, track = NF.R_CHANNEL })
    local beam = T.vfx("Naafiri_W_beam", { model = true, target = t, targetHeight = T.midHeight(t), track = NF.R_CHANNEL })
    T.vfx("Naafiri_W_Tar_Indicator_Overhead_Enemy", { follow = t, height = T.midHeight(t) + 40, track = NF.R_CHANNEL })
    for _, m in ipairs(NF.pack(T)) do if not m.hidden then m.dormant = true; T.petVfx(m, "Naafiri_W_Windup_Packmate", NF.R_CHANNEL) end end
    T.channel({ key = "R", seconds = NF.R_CHANNEL, lock = true, anim = "spell2cast", onEnd = function(T, ch, reason)
        T.vfxStop(wind); T.vfxStop(beam)
        for _, m in ipairs(NF.pack(T)) do if not m.hidden then m.dormant = false end end
        if reason or not alive(t) or t.Position:Distance(player.Position) > T.lu(NF.R_RANGE * 1.5) then
            local st = T.state().s.R
            st.cd = math.floor(st.cd * (1 - D.R.dv.FailCastCDRefund))
            return
        end
        local d = t.Position - player.Position
        local dir = d:Length() > 1 and d:Normalized() or ctx.dir
        local to = t.Position - dir * (T.lu(NF.R_FRONT) + t.Size * 0.5)
        T.vfx("Naafiri_W_Dash", { model = true, track = 0.5 })
        T.play("sfx_Naafiri_NaafiriPackmateR_oml", 0.5)
        T.dash(ctx, to, D.R.dv.DashSpeed, { target = t, onEnd = function(T, c, at)
            T.playAction("spell2hitidle", 1, dir, true)
            if not alive(t) or not T.validTarget(t) then return end
            T.damage(player, t, T.calc(D.R, "TotalDamage", ctx.rank), "physical", true)
            T.slow(t, -D.R.dv.SlowPercent, D.R.dv.SlowDuration)
            T.vfx("Naafiri_W_Tar", { follow = t, height = T.midHeight(t) })
            T.play("sfx_Naafiri_NaafiriR_hit", 0.7)
            for _, m in ipairs(NF.pack(T)) do
                if not m.hidden and alive(t) then
                    m.pos = T.room():GetClampedPosition(t.Position + (m.pos - t.Position):Resized(t.Size + T.lu(40)), 15)
                    T.damage(player, t, T.calc(D.R, "PackmateDamage", ctx.rank), "physical", true)
                    T.vfx("Naafiri_W_Tar_Packmate", { follow = t, height = T.midHeight(t) })
                end
            end
            T.play("sfx_Naafiri_NaafiriPackmateR_hit", 0.5)
            NF.command(T, t)
            if not again then p.takedown = { e = t, left = T.frames(D.R.dv.TakedownWindow), rank = ctx.rank } end
        end })
    end })
end
function NF.pursuitTick(T, player)
    local p = NF.p(T)
    local k = p.takedown
    if not k then return end
    k.left = k.left - 1
    if not alive(k.e) then
        p.takedown = nil
        T.vfx("Naafiri_R_Refresh", { model = true })
        T.vfx("Naafiri_R_Vision_Pulse", { model = true })
        T.play("sfx_Naafiri_NaafiriR_kill_reset", 0.7)
        T.state().s.R.recast = { left = T.frames(D.R.dv.RecastWindow), text = "R" }
    elseif k.left <= 0 then p.takedown = nil end
end
function NF.recastR(T, rc, player, aim)
    if T.locked() then return false end
    local t = T.targetAt(player, aim, NF.R_RANGE)
    if not t then return false end
    T.state().s.R.recast = nil
    local d = t.Position - player.Position
    NF.pursuit(T, { key = "R", sp = D.R, rank = T.rank("R"), player = player, aim = aim, target = t, dir = d:Length() > 1 and d:Normalized() or Vector(1, 0) }, true)
    return true
end

-- after any ability: the pack's next bites are frenzied
function NF.afterAbility(T)
    NF.p(T).frenzy = T.frames(D.passive.dv.PackmateFrenzyDuration)
    for _, m in ipairs(NF.pack(T)) do m.frenzy = 0 end
end

local kit = T.define("naafiri", {
    base = { hp = 610, hpLvl = 105, regen = 6.25, regenLvl = 0.6, ad = 55, adLvl = 2, armor = 28, armorLvl = 4.2, mr = 32, mrLvl = 2.05, ms = 340, range = 125, as = 0.663, asLvl = 0.021, windupOffset = 0 },
    mana = { 400, 55, 1.5, 0.2 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle", run = "run", death = "death", runSpeed = 340.3,   -- the run clip's own speed (feet) x skin scale
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            attack1 = 2.03, attack1torun = 0.97, attack2 = 2.13, attack2torun = 0.97,
            attack3 = 2.13, attack4 = 2.03, channel = 1.1, dance = 4.57,
            dance_intro = 0.4, death = 3.67, idle = 2.37, idle1 = 2,
            idle_sit = 5.13, idle_sit_loop = 2.37, idlein = 2.9, idlein_2 = 3.07,
            joke_intro = 1.37, joke_loop = 0.97, knockup = 0.9, laugh = 5.03,
            ["naafiri_turn_-180"] = 0.53, ["naafiri_turn_-90"] = 0.53, naafiri_turn_0 = 0.53, naafiri_turn_180 = 0.53,
            naafiri_turn_90 = 0.53, pet = 4.37, pet2 = 2.93, pet3 = 3.4,
            recall_v02 = 8.7, respawn = 4.27, run = 0.83, run_fast = 1.03,
            run_in = 1.37, spell1_idle = 2.4, spell1_run = 2.4, spell2cast = 0.83,
            spell2dash = 0.53, spell2hitidle = 1.67, spell2hitrun = 2.13, spell2missidle = 1.67,
            spell2missrun = 2.13, spell3idle = 2.03, spell3run = 1.77, spell4_idle = 2.53,
            spell4_run = 1.93, spell4_to_idle = 1.53, spell4_to_run = 1.3, stunned = 1.03,
            taunt_intro = 0.87, taunt_look_l = 2.13, taunt_look_r = 2.1, taunt_loop = 0.43,
            winddown = 4.27,
        },
        impact = { attack1 = 9, attack2 = 9 },   -- castFrame
    },
    attack = {
        anims = { "attack1", "attack2" }, crit = "attack1",
        snd = { "sfx_Naafiri_NaafiriBasicAttack", "sfx_Naafiri_NaafiriBasicAttack2" },
        hit = "Naafiri_Basic_Attack_Hit_01", critHit = "Naafiri_Crit_Attack_Hit_01",
    },
    greet = "vo_Naafiri_FirstEncounter3DGeneral",
    killVo = "vo_Naafiri_Kill3DGeneral",
    -- We Are More: NF.packTick (packmates are pets), NF.command (they go for what she hits), NF.bite
    passive = {
        name = "We Are More",
        dv = { CooldownReduceOnKill = 1, CooldownReduceOnAbilityHit = 4, PackmateBaseAS = 0.688, PackmateBaseMS = 340, PackmateModifierTooltipOnly = 0.08, LeapSpeed = 1250, LeapMin = 75, LeapMax = 1200, PackmateTowerModifier = 0.5, PackmateMonsterMod = 1.55, PackmateTauntDuration = 2, PackmateLastHitHelpCD = 10, PackmateCSHelpRadiusMax = 800, PackmateCSHelpRadiusMin = 300, PackmateFrenzyDuration = 3, PackmateFrenzyMaxCounters = 3, PackmateFrenzyDamageMult = 1.3, ProcDamageModifier = 0.5, HealthRegenDelay = 5, HealthRegenPercent = 0.25, NonChampDamageModifier = 0.5, MeleeAttackDamageModifier = 2, PackmateBonusADRatio = 0.04 },
        calc = {
            PackmateSpawnCooldown = function(T, v, c) return T.breakpoints(30, 0, { { 6, 0, -5 }, { 9, 0, -5 }, { 12, 0, -5 }, { 15, 0, -5 } }) end,
            PackmateCap = function(T, v, c) return T.breakpoints(2, 0, { { 9, 0, 1 }, { 12, 0, 1 }, { 15, 0, 1 } }) end,
            PackmateTotalDamage = function(T, v, c) return T.byLevel(10, 20) + v("PackmateBonusADRatio") * T.bonusAd() end,
            FrenzyDamageTooltipOnly = function(T, v, c) return (c("PackmateTotalDamage")) * (v("PackmateFrenzyDamageMult")) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Darkin Daggers: NF.daggers, the recast NF.recastQ (bleeds: NF.bleedTick)
    Q = {
        name = "Darkin Daggers", spell = "NaafiriQ",
        kind = "line",
        cd = { 9, 9, 8.5, 8, 7.5, 7, 7 }, cost = { 50, 60, 70, 80, 90, 90 }, cast = 0.25, anim = "spell1_idle", range = NF.Q_RANGE, width = NF.Q_WIDTH,
        snd = { hit = false },
        dv = { BaseDamageFirstCast = { 30, 35, 40, 45, 50, 55, 60 }, BaseDamageSecondCast = { 17.5, 30, 42.5, 55, 67.5, 80, 92.5 }, BleedBaseDamage = { 10, 35, 60, 85, 110, 135, 160 }, BleedInterval = 0.5, RecastWindow = 4, RecastLockout = 0.75, BaseHealSecondCast = { 40, 55, 70, 85, 100, 115, 130 }, BleedDuration = 5, ExecuteMultiplier = 2, MinionMod = 1, FirstCastBonusADRatio = 0.2, SecondCastBonusADRatio = 0.4, BleedBonusADRatio = 0.8, HealBonusADRatio = 0.45, SecondCastMaxADRatio = 0.7 },
        calc = {
            TotalDamageFirstCast = function(T, v, c) return v("BaseDamageFirstCast") + v("FirstCastBonusADRatio") * T.bonusAd() end,
            TotalMinDamageSecondCast = function(T, v, c) return v("BaseDamageSecondCast") + v("SecondCastBonusADRatio") * T.bonusAd() end,
            TotalHealSecondCast = function(T, v, c) return v("BaseHealSecondCast") + v("HealBonusADRatio") * T.bonusAd() end,
            TotalBleedDamage = function(T, v, c) return v("BleedBaseDamage") + v("BleedBonusADRatio") * T.bonusAd() end,
            TotalMaxDamageSecondCast = function(T, v, c) return (v("BaseDamageSecondCast") + v("SecondCastMaxADRatio") * T.bonusAd()) * (v("ExecuteMultiplier")) end,
        },
        fire = function(T, ctx) NF.daggers(T, ctx, false) end,
        recast = function(T, rc, player, aim) return NF.recastQ(T, rc, player, aim) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- The Call of the Pack: NF.call (NaafiriR in the bins: Riot swapped it to W)
    W = {
        name = "The Call of the Pack", spell = "NaafiriR",
        kind = "self",
        cd = { 26, 26, 24, 22, 20, 18, 18 }, cost = 60, anim = "spell4_idle",
        snd = { cast = false, hit = false },
        dv = { PackmatesToAdd = 2, Duration = 5, MoveSpeedAmount = { 0.175, 0.2, 0.225, 0.25, 0.275, 0.3, 0.325 }, MoveSpeedDuration = 5, PackmateSpawnRateIncrease = 0.5, NaafiriADPercentBoost = 0.22, UntargetableDuration = 1 },
        calc = {
            BonusAD = function(T, v, c) return v("NaafiriADPercentBoost") * T.totalAd() end,
        },
        fire = function(T, ctx) NF.call(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Eviscerate: NF.eviscerate
    E = {
        name = "Eviscerate", spell = "NaafiriE",
        kind = "circle",
        cd = { 11, 11, 10, 9, 8, 7, 7 }, cost = 40, anim = "spell3idle", range = NF.E_MAX, radius = 230,
        snd = { hit = false },
        dv = { BaseDamageFirstSlash = { 5, 15, 25, 35, 45, 55, 65 }, ADRatioFirstSlash = 0.4, BaseDamageSecondHit = { 35, 60, 85, 110, 135, 160, 185 }, ADRatioSecondHit = 0.8, RadiusSecondSlash = 230, DashDistance = 450, DashSpeed = 900, MaxDashCheatDistance = 650, MinDashDistance = 250 },
        calc = {
            TotalDamageFirstSlash = function(T, v, c) return v("BaseDamageFirstSlash") + v("ADRatioFirstSlash") * T.bonusAd() end,
            TotalDamageSecondSlash = function(T, v, c) return v("BaseDamageSecondHit") + v("ADRatioSecondHit") * T.bonusAd() end,
        },
        fire = function(T, ctx) NF.eviscerate(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hounds' Pursuit: NF.pursuit, the takedown recast NF.recastR (NaafiriW in the bins)
    R = {
        name = "Hounds' Pursuit", spell = "NaafiriW",
        kind = "target",
        cd = { 110, 110, 95, 80, 80, 80, 80 }, cost = 100, range = NF.R_RANGE,
        snd = { cast = false, hit = false },
        dv = { BaseDamage = { 50, 125, 200, 275, 350, 425, 500 }, DashSpeed = 1800, SlowDuration = 0.25, SlowPercent = -0.99, PackmateModifier = 0.1, FailCastCDRefund = 0.5, ShredDuration = 3, TakedownWindow = 7, RecastWindow = 12, ShieldDuration = 3, ShieldSize = { 50, 100, 150, 200, 250, 300, 350 }, VisionDuration = 4, VisionPulseDuration = 1, VisionRadius = 2100, WRefreshOnCast = 1.75 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 1 * T.bonusAd() end,
            PackmateDamage = function(T, v, c) return (c("TotalDamage")) * (v("PackmateModifier")) end,
            ShieldTotal = function(T, v, c) return v("ShieldSize") + 1.5 * T.bonusAd() end,
        },
        fire = function(T, ctx) NF.pursuit(T, ctx, false) end,
        recast = function(T, rc, player, aim) return NF.recastR(T, rc, player, aim) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { pack = {}, bleeds = {}, spawnCd = 0, frenzy = 0, focusLeft = 0, untarget = 0, extraIn = 0, fill = true } end,
        onCast = function(T, ctx) NF.afterAbility(T); NF.p(T).cut = false end,
        onAutoHit = function(T, player, t) NF.command(T, t) end,
        onKill = function(T, player, npc) NF.passiveCut(T, D.passive.dv.CooldownReduceOnKill) end,
        ignoreHit = function(T) return NF.p(T).untarget > 0 end,
        -- her abilities' hits shorten the next packmate (once a cast; not bleeds or the pack's bites)
        dealing = function(T, e, dmg, kind, isAuto)
            local p = NF.p(T)
            if isAuto or p.bleedTick or p.biting or p.cut or e.isGrid then return end
            p.cut = true
            NF.passiveCut(T, D.passive.dv.CooldownReduceOnAbilityHit)
        end,
        tick = function(T, player)
            local p = NF.p(T)
            if p.fill then   -- she starts with a full pack
                p.fill = false
                for i = 1, T.calc(D.passive, "PackmateCap", 1) do NF.spawnMate(T, player.Position + Vector(math.cos(i * 2.1), math.sin(i * 2.1)) * T.lu(90)) end
                p.spawnCd = T.frames(T.calc(D.passive, "PackmateSpawnCooldown", 1))
            end
            NF.packTick(T, player)
            NF.bleedTick(T, player)
            NF.callTick(T, player)
            NF.pursuitTick(T, player)
        end,
        newRoom = function(T, player)   -- the pack (pets) comes along
            local p = NF.p(T)
            for _, b in pairs(p.bleeds) do T.vfxStop(b.fx) end
            p.bleeds, p.takedown, p.focus, p.focusLeft = {}, nil, nil, 0
            for _, m in ipairs(NF.pack(T)) do m.pos, m.order, m.goTo = player.Position, nil, nil end
        end,
    },
}) D = kit.def
