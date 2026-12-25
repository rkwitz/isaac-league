-- Rell. Numbers from ../reference/league/rell (scripts/champ_info.py rell), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local RE = {}
RE.Q_RANGE, RE.Q_WIDTH, RE.Q_LUNGE = 520, 75, 100   -- wiki: 520 long, 150 wide; she lunges 100
RE.W_MIN, RE.W_MAX, RE.W_LEAP = 100, 400, 0.625     -- wiki: target range 100 to 400, the leap over the 0.625 s cast
RE.W_LAND, RE.W_SLIDE_T = 180, 0.5                  -- wiki: landing radius 180; the slide takes 0.5 s
RE.FLIP_RANGE, RE.FLIP_AS, RE.FLIP_WINDOW = 100, 0.4, 3.5   -- wiki: Mount Up's attack +100 range, +40% AS, 3.5 s
RE.FLIP_STUN, RE.FLIP_DIST = 0.6, 150               -- wiki: stunned 0.6 s, flung 150 over her
RE.MOUNT_MS, RE.MOUNT_DECAY = 0.3, 2                -- wiki: 30% decaying over 2 s
RE.E_EMPOWER = 5                                    -- wiki: the empowered hit within 5 s
RE.E_FACING = 60                                    -- the cone she counts as "facing" (no angle given)
RE.R_RADIUS = 450                                   -- wiki: 450 from her centre
RE.R_TICK = 0.25

function RE.p(T) return T.state().p end

-- Break the Mold: each hit steals 3% resists a stack (at least StealFloor), 5 stacks, 5 s. Isaac's monsters have no
-- resists, so (like Kog'Maw's shred) a stack makes them take 3% more from her; she gains the floor as armor and MR
function RE.stack(T, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p, pv = RE.p(T), D.passive.dv
    local h = GetPtrHash(e)
    local s = p.mold[h]
    if not s then s = { e = e, n = 0 }; p.mold[h] = s end
    s.left = T.frames(pv.ShredDuration)
    if s.n < pv.MaxStacks then
        s.n = s.n + 1
        T.vfxStop(s.fx)
        local mini = not T.isChampion(e)
        local name = (mini and "Rell_P_ArmorShred_Minion" or "Rell_P_ArmorShred") .. (s.n > 1 and tostring(s.n) or "")
        s.fx = T.vfx(name, { follow = e, height = T.midHeight(e) })
        if s.n == pv.MaxStacks then T.play("sfx_Rell_RellP_debuff_maxstack_buffactivate", 0.6) end
        p.moldDirty = true
    end
end
function RE.moldTick(T)
    local p = RE.p(T)
    for h, s in pairs(p.mold) do
        s.left = s.left - 1
        if s.left <= 0 or not s.e:Exists() or s.e:IsDead() then p.mold[h] = nil; T.vfxStop(s.fx); p.moldDirty = true end
    end
    if p.moldDirty or T.frame() % 15 == 0 then
        p.moldDirty = false
        local n = 0
        for _, s in pairs(p.mold) do n = n + s.n end
        local floor = T.calc(D.passive, "StealFloor", 1) * n
        -- Ferromancy's dismounted 15% more armor and MR, on what she has without it
        local da, dm = 0, 0
        if not p.mounted then
            da = (T.armor() - p.amp.a) * D.W.dv.ResistanceIncrease
            dm = (T.mr() - p.amp.m) * D.W.dv.ResistanceIncrease
        end
        if math.abs(floor + da - p.amp.a) + math.abs(floor + dm - p.amp.m) > 0.2 then
            p.amp = { a = floor + da, m = floor + dm }
            T.buff("BreakTheMold", { armor = p.amp.a, mr = p.amp.m, seconds = 1e6 })
        end
    end
end

-- Full Tilt's explosion: max-health magic damage (capped on monsters) around the target
function RE.explode(T, player, t)
    local p, sp = RE.p(T), D.E
    local ev = p.e
    if not ev or ev.arm <= 0 then return end
    ev.arm = 0
    T.vfxStop(ev.lance)
    T.vfx("Rell_E_Cricle_Explosion", { pos = t.Position })
    T.play("sfx_Rell_RellE_empowered_hit", 0.9)
    for _, e in ipairs(T.enemiesNear(t.Position, T.lu(sp.dv.ExplosionRadius))) do
        if not e.isGrid and T.validTarget(e) then
            T.maxHpDamage(player, e, T.calc(sp, "MaxHealthDamageCalc", ev.rank), "magic", T.calc(sp, "PercentHealthDamageCap", ev.rank))
            RE.stack(T, e)
        end
    end
end
function RE.eTick(T, player)
    local p, sp = RE.p(T), D.E
    local ev = p.e
    if not ev then return end
    if ev.left > 0 then
        ev.left = ev.left - 1
        -- facing a champion (Isaac's champions and bosses): the higher speed
        local dir = player.Velocity:Length() > 0.3 and player.Velocity:Normalized() or ev.dir
        ev.dir = dir
        local facing = false
        for _, e in ipairs(T.inCone(player.Position, dir, sp.range, RE.E_FACING)) do
            if not e.isGrid and T.isChampion(e) and T.validTarget(e) then facing = true; break end
        end
        if facing ~= ev.facing then
            ev.facing = facing
            if facing then T.play("sfx_Rell_RellE_RampSpeed_buffactivate", 0.6) end
        end
        T.buff("FullTilt", { ms = facing and sp.dv.MaxMS or sp.dv.MinMS, seconds = 0.1 })
        if ev.left <= 0 then T.vfxStop(ev.fx) end
    end
    if ev.arm > 0 then
        ev.arm = ev.arm - 1
        if ev.arm <= 0 then T.vfxStop(ev.lance) end
    end
    if ev.left <= 0 and ev.arm <= 0 then p.e = nil end
end

-- Ferromancy: Crash Down leaps to the point (the 0.625 s cast), lands (knock-up, stun), slides 320 hitting what
-- it passes, and leaves her dismounted with a shield; Mount Up remounts for decaying speed and a flipping attack
function RE.crash(T, ctx)
    local p, player = RE.p(T), ctx.player
    local to = ctx.point or player.Position
    local dist = (to - player.Position):Length() / T.lu(1)
    if dist < RE.W_MIN then to = player.Position + ctx.dir * T.lu(RE.W_MIN); dist = RE.W_MIN end
    ctx.hits = {}
    p.mounted = false
    p.moldDirty = true
    T.vfx("Rell_W_Dismount_Jump", { model = true })
    T.vfx("Rell_W_Dismount_AOE_Indicator_Friendly", { pos = to, dir = ctx.dir })
    T.vfx("Rell_W_Dismount_Slide_Indicator_Friendly", { pos = to, dir = ctx.dir })
    T.play("sfx_Rell_RellW_Dismount_OnCast", 0.9)
    T.playAction("rell_spell2_dismount", 1, ctx.dir, false)
    T.dash(ctx, to, dist / RE.W_LEAP, { onEnd = function(T, c, pos) RE.land(T, c, pos) end })
end
function RE.crashHit(T, ctx, e)
    local sp, player = D.W, ctx.player
    if e.isGrid or not T.validTarget(e) then return end
    T.damage(player, e, T.calc(sp, "DismountDamage", ctx.rank), "magic", true)
    T.knockUp(e, sp.dv.CrashDownKnockupDuration)
    T.stun(e, sp.dv.CrashDownStunDuration)
    RE.stack(T, e)
    T.vfx("Rell_W_Tar_KnockUp", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Rell_RellW_Dismount_hit", 0.7)
end
function RE.land(T, ctx, pos)
    local p, sp, player = RE.p(T), D.W, ctx.player
    T.vfx("Rell_W_Dismount_AOE", { pos = pos })
    T.play("sfx_Rell_RellW_Dismount_land", 1)
    for _, e in ipairs(T.enemiesNear(pos, T.lu(RE.W_LAND))) do
        if not e.isGrid and not ctx.hits[GetPtrHash(e)] then ctx.hits[GetPtrHash(e)] = true; RE.crashHit(T, ctx, e) end
    end
    RE.dropShield(T)
    p.sh = T.shield(T.calc(sp, "Shield", ctx.rank), 1e5)
    p.shFx = T.vfx("Rell_W_Shield", { model = true })
    T.play("sfx_Rell_RellW_Dismount_OnBuffActivate", 0.7)
    -- the slide: 320 over 0.5 s, not through terrain
    local slideTo = pos + ctx.dir * T.lu(sp.dv.SlideDistance)
    local room = Game():GetRoom()
    for d = 10, T.lu(sp.dv.SlideDistance), 10 do
        local q = pos + ctx.dir * d
        local c = room:GetGridCollisionAtPos(q)
        if not room:IsPositionInRoom(q, 0) or (c ~= GridCollisionClass.COLLISION_NONE and c ~= GridCollisionClass.COLLISION_PIT) then
            slideTo = pos + ctx.dir * math.max(0, d - player.Size - 10)
            break
        end
    end
    T.vfx("Rell_W_Dismount_Slide_AOE", { pos = pos, dir = ctx.dir })
    T.playAction("spell2_dismount_into_idle", 1, ctx.dir, true)
    local dist = slideTo:Distance(pos) / T.lu(1)
    if dist > 5 then
        T.dash(ctx, slideTo, dist / RE.W_SLIDE_T, { hitPath = true, width = RE.W_LAND,
            spec = { onHit = function(T, c, e) RE.crashHit(T, c, e) end } })
    end
    T.resetAttack()
end
function RE.dropShield(T)
    local p = RE.p(T)
    if p.sh then
        T.H.shield = math.max(0, T.H.shield - p.sh.amount)
        p.sh.amount, p.sh.left = 0, 0
        p.sh = nil
    end
    T.vfxStop(p.shFx)
    p.shFx = nil
end
function RE.mountUp(T, ctx)
    local p = RE.p(T)
    p.mounted = true
    p.moldDirty = true
    RE.dropShield(T)
    T.buff("MountUp", { ms = RE.MOUNT_MS, seconds = RE.MOUNT_DECAY, decay = true })
    T.vfxStop(p.flip and p.flip.fx)
    p.flip = { left = T.frames(RE.FLIP_WINDOW), rank = ctx.rank, fx = T.vfx("Rell_W_Mount_Buf_Lance", { model = true }) }
    T.vfx("Rell_W_Mount_Transform", { model = true })
    T.vfx("Rell_W_Mount_Buf_Steam", { model = true })
    T.play("sfx_Rell_RellW_MountUp_OnCast", 0.9)
    T.play("sfx_Rell_RellW_MountUp_OnBuffActivate", 0.6)
    T.vo("vo_Rell_RellW_MountUp_cast3D", 0.5)
    T.playAction("spell2_to_mount_master", 1, ctx.dir, true)
    T.resetAttack()
end
-- the flip: stunned 0.6 s and thrown 150 over her, to land behind
function RE.flip(T, player, t)
    local p = RE.p(T)
    local f = p.flip
    p.flip = nil
    T.vfxStop(f.fx)
    T.play("sfx_Rell_RellW_EmpoweredAttack_hit", 0.9)
    T.vfx("Rell_W_Flip_Swipe", { model = true })
    T.vfx("Rell_W_Tar_KnockUp", { follow = t, height = T.midHeight(t) })
    T.damage(player, t, T.calc(D.W, "FlipDamage", f.rank), "magic", true)
    T.knockUp(t, 0.4)
    T.stun(t, RE.FLIP_STUN)
    if not t:IsBoss() then
        local behind = player.Position + T.dirTo(t.Position, player.Position) * (player.Size + t.Size + T.lu(RE.FLIP_DIST) * 0.5)
        local room = Game():GetRoom()
        local c = room:GetGridCollisionAtPos(behind)
        if room:IsPositionInRoom(behind, 0) and (c == GridCollisionClass.COLLISION_NONE or c == GridCollisionClass.COLLISION_PIT) then
            t.Position = behind
            t.Velocity = Vector(0, 0)
        end
    end
end
function RE.flipTick(T)
    local p = RE.p(T)
    local f = p.flip
    if f then
        f.left = f.left - 1
        if f.left <= 0 then T.vfxStop(f.fx); p.flip = nil end
    end
end

-- Magnet Storm: a pull from 450, then 2 s of drag toward her (300 a second, to within 225) and damage every 0.25 s
function RE.rTick(T, player)
    local p, sp = RE.p(T), D.R
    local r = p.r
    if not r then return end
    r.t = r.t + 1
    local inner = T.lu(sp.dv.GravityHorizon)
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(RE.R_RADIUS))) do
        if not e.isGrid and T.validTarget(e) and not e:IsBoss() then
            local d = player.Position - e.Position
            local len = d:Length()
            if len > inner + e.Size then
                local step = math.min(T.perFrame(sp.dv.GravityForce), len - inner - e.Size)
                e.Position = e.Position + d * (step / len)
            end
        end
    end
    if r.t % math.floor(RE.R_TICK * 30 + 0.5) == 0 then
        for _, e in ipairs(T.enemiesNear(player.Position, T.lu(RE.R_RADIUS))) do
            if not e.isGrid and T.validTarget(e) then
                T.damage(player, e, T.calc(sp, "DamagePerSecond", r.rank) * RE.R_TICK, "magic", true)
                if r.t % 30 == 0 then RE.stack(T, e) end
                T.vfx("Rell_R_Hit_Tick", { follow = e, height = T.midHeight(e) })
            end
        end
        T.play("sfx_Rell_RellR_Damage_OnBuffCast", 0.4)
    end
    if r.t >= T.frames(sp.dv.Duration) then
        p.r = nil
        T.vfxStop(r.fx)
        T.vfxStop(r.buf)
    end
end

local kit = T.define("rell", {
    base = { hp = 620, hpLvl = 104, regen = 7.5, regenLvl = 0.85, ad = 55, adLvl = 3, armor = 30, armorLvl = 4, mr = 28, mrLvl = 1.8, ms = 315, range = 175, as = 0.625, asLvl = 0.02, windupOffset = 0 },
    mana = { 320, 40, 1.4, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle", run = "run_slow", death = "death", runSpeed = 315,   -- the horse's feet don't read from the clip: base MS
        spawn = "spawn",   -- played in the recall arrival beam
        len = {
            attack1_biped = 1.73, attack1_biped_into_idle = 1.4, attack2_biped = 1.73, attack2_biped_into_idle = 1.53,
            attack_biped_1 = 3.03, auto_attack1 = 4.1, ["auto_attack_to_run_-90"] = 1.97, auto_attack_to_run_180 = 1.57,
            auto_attack_to_run_90 = 1.97, auto_attak_to_run_0 = 1.97, auto_attak_to_rungallop = 1.43, ["biped_attack_into_run_-180"] = 1.1,
            ["biped_attack_into_run_-90"] = 1.1, biped_attack_into_run_0 = 1.1, biped_attack_into_run_180 = 1.1, biped_attack_into_run_90 = 1.1,
            biped_channel = 1.03, biped_channel_windup = 1.37, biped_crit = 2.33, biped_dance_in = 2.13,
            biped_death = 3.53, biped_homeguard = 1.17, biped_idle = 2.63, biped_idle_in = 2.07,
            biped_into_walk = 1.1, biped_laugh = 3.7, biped_recall = 9.2, biped_spell1 = 1.4,
            biped_spell1_into_idle = 2.2, ["biped_spell1_into_walk_-180"] = 1.3, ["biped_spell1_into_walk_-90"] = 1.3, biped_spell1_into_walk_0 = 1.3,
            biped_spell1_into_walk_180 = 1.3, biped_spell1_into_walk_90 = 1.3, biped_spell3_break = 0.53, biped_spell3_break_into_idle = 1.87,
            biped_spell3_break_into_run = 1.03, ["biped_spell3_cast_-180"] = 1.83, ["biped_spell3_cast_-90"] = 1.83, biped_spell3_cast_0 = 1.83,
            biped_spell3_cast_180 = 1.83, biped_spell3_cast_90 = 1.83, biped_spell3_into_idle = 0.5, biped_spell3_into_run = 0.5,
            biped_spell4_cast = 1.3, biped_spell4_end = 0.83, biped_spell4_into_walk = 1.1, biped_taunt = 2.53,
            biped_turn_0 = 1.03, biped_turn_left = 0.87, biped_turn_right = 0.87, biped_walk = 1.1,
            canter_to_gallop = 1.7, canter_to_trot = 1.37, channel = 1.03, channel_windup = 1.37,
            crit = 0.37, crit_to_idle = 1.83, crit_to_run = 1.27, dance_1 = 2.63,
            dance_2 = 2.63, dance_3 = 5.23, dance_mounted_in = 2.13, death = 3.27,
            gallop = 1.3, gallop_negative180 = 0.93, gallop_positive180 = 0.87, gallop_totrot = 1.97,
            homeguard = 0.7, ["homeguard_-90"] = 0.7, homeguard_90 = 0.7, idle = 2.87,
            idle_var1 = 2.9, idletogallop = 0.43, joke_cycle = 2.73, joke_cycly_biped = 2.73,
            joke_intro = 5.1, joke_intro_biped = 5.1, laugh = 4.13, recall = 9.93,
            rell_biped_to_mount_trot = 2.3, rell_mounted_run_to_stop = 2.2, rell_mounted_spell1_to_run = 1.8, rell_mounted_spell1_to_run_gallop = 1.67,
            rell_mounted_spell1_to_run_right = 1.67, rell_mounted_spell4_additive_armor_flare = 3.1, rell_mounted_spell4_running = 0.53, rell_mounted_spell4_running_to_idle = 2.13,
            rell_mounted_spell4_to_run = 2.07, rell_mounted_spell4_to_run_gallop = 1.63, rell_spell2_dismount = 1.43, run_slow = 1.03,
            run_slow_var1 = 4.03, spawn = 4.87, spell1 = 1.17, spell1_to_idle = 1.57,
            spell1_to_run_left = 1.67, spell2_dismount_into_idle = 1.83, spell2_flip = 0.7, spell2_flip_to_idle = 1.2,
            spell2_flip_to_run = 1.2, spell2_into_biped_walk = 0.9, spell2_mount_to_gallop = 2.53, spell2_mount_to_idle = 3,
            spell2_to_mount_master = 1.07, spell2_to_mount_to_idle = 3, spell3_activation = 1.43, spell3_break = 0.43,
            spell3_break_to_idle = 1.5, spell3_break_to_run = 1.7, spell3_cast_0 = 2.5, spell3_cast_180 = 2.5,
            ["spell3_cast_l_-180"] = 2.5, ["spell3_cast_l_-90"] = 2.5, spell3_cast_r_90 = 2.5, taunt = 2.87,
            trot_togallop = 0.37, turn_0 = 1.03, turn_180_left = 1.03, turn_180_right = 1.53,
            turn_left_90 = 1.03, ["turn_right_-90"] = 1.03,
        },
        impact = { auto_attack1 = 8, crit = 8, attack1_biped = 8, attack2_biped = 8, biped_crit = 8, spell2_flip = 6 },   -- castFrame
    },
    attack = {
        anims = { "auto_attack1", "auto_attack1" }, crit = "crit",
        snd = { "sfx_Rell_RellBasicAttack", "sfx_Rell_RellBasicAttack2" },
        hit = "{65ee4617}", critHit = "{d7e05705}",
    },
    greet = "vo_Rell_Move2DFirst",
    killVo = "vo_Rell_Kill3DGeneral",
    -- Break the Mold: RE.stack / RE.moldTick; the on-hit in onAutoHit
    passive = {
        name = "Break the Mold",
        dv = { RefreshDuration = 3.5, StealPercent = 0.03, ShredDuration = 5, MaxStacks = 5, MaxPercentTooltipOnly = 15 },
        calc = {
            StealFloor = function(T, v, c) return T.byLevel(1.5, 3) end,
            OnHitDamage = function(T, v, c) return 0.05 * T.armor() + 0.05 * T.mr() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    Q = {
        name = "Shattering Strike", spell = "RellQ",
        kind = "custom",
        cd = { 11, 11, 10.5, 10, 9.5, 9, 8 }, cost = 50, cast = 0.4, range = RE.Q_RANGE,
        snd = { cast = "sfx_Rell_RellQ_OnCast", mis = false, hit = false },
        vfx = { cast = "Rell_Q_Cast" },
        vo = "vo_Rell_RellQ_cast3D",
        dv = { BaseDamage = { 20, 60, 100, 140, 180, 220, 260 }, StunDuration = 0.65 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 0.6 * T.ap() end,
        },
        fire = function(T, ctx)
            local p, sp, player = RE.p(T), ctx.sp, ctx.player
            T.vfx(p.mounted and "Rell_Q_Stab" or "Rell_Q_Stab_Grounded", { pos = player.Position, dir = ctx.dir })
            local first
            for _, e in ipairs(T.inLine(player.Position, ctx.dir, T.lu(RE.Q_RANGE), T.lu(RE.Q_WIDTH))) do
                if not e.isGrid and T.validTarget(e) then
                    first = first or e
                    T.damage(player, e, T.calc(sp, "Damage", ctx.rank), "magic", true)
                    T.stun(e, sp.dv.StunDuration)
                    RE.stack(T, e)
                    T.vfx("Rell_Q_Tar", { follow = e, height = T.midHeight(e) })
                end
            end
            if first then
                T.play("sfx_Rell_RellQ_hit", 0.8)
                RE.explode(T, player, first)
            end
            T.dash(ctx, player.Position + ctx.dir * T.lu(RE.Q_LUNGE), 1000, {})
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ferromancy: Crash Down (mounted) / Mount Up (dismounted): RE.crash, RE.land, RE.mountUp, RE.flip
    W = {
        name = "Ferromancy: Crash Down", spell = "RellW_Dismount",
        kind = "custom",
        cd = 10, cost = function(T, rank) return RE.p(T).mounted and 40 or 0 end, cast = 0, range = RE.W_MAX,
        snd = { cast = false, mis = false, hit = false },
        dv = { CrashDownDamage = { 30, 60, 90, 120, 150, 180, 210 }, CrashDownKnockupDuration = 0.4, CrashDownStunDuration = 0.8, SlideDistance = 320, ResistanceIncrease = 0.15, ShieldBase = { 20, 20, 40, 60, 80, 100, 120 }, ShieldHealthRatio = 0.11, DismountedASBoost = 0.2, DismountedRangeBoost = 75, MountUpDamage = { 10, 10, 25, 40, 55, 70, 85 }, MountUpSpeed = 0.3, MountUpSpeedDuration = 3.5, MountedMoveSpeed = { 15, 20, 25, 30, 35, 40, 45 }, FlipBaseDamage = { -5, 10, 25, 40, 55, 70, 85 }, FlipKnockupDuration = 0.4, FlipStunDuration = 0.6 },
        calc = {
            DismountDamage = function(T, v, c) return v("CrashDownDamage") + 0.6 * T.ap() end,
            Shield = function(T, v, c) return v("ShieldBase") + v("ShieldHealthRatio") * T.maxHp() end,
            FlipDamage = function(T, v, c) return v("MountUpDamage") + 0.4 * T.ap() end,
        },
        fire = function(T, ctx)
            if RE.p(T).mounted then
                T.vo("vo_Rell_RellW_Dismount_cast3D", 0.5)
                RE.crash(T, ctx)
            else
                RE.mountUp(T, ctx)
            end
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Full Tilt: RE.eTick, RE.explode
    E = {
        name = "Full Tilt", spell = "RellE",
        kind = "self",
        cd = { 14, 14, 13, 12, 11, 10, 10 }, cost = 40, cast = 0, range = 1200,
        snd = { cast = "sfx_Rell_RellE_OnCast", mis = false, hit = false },
        vfx = { cast = "Rell_E_Cast" },
        vo = "vo_Rell_RellE_cast3D",
        dv = { MaxMS = 0.3, MinMS = 0.15, Duration = 3, MSModPhase1 = 1, ExplosionRadius = 300, PercentHealthDamage = { 0.045, 0.05, 0.055, 0.06, 0.065, 0.07, 0.075 }, PassiveMSCombatPenalty = 0.5, EmpowermentBuffer = 2, Phase3Start = 0.5 },
        calc = {
            MaxHealthDamageCalc = function(T, v, c) return v("PercentHealthDamage") + 0.0003 * T.ap() end,
            PercentHealthDamageCap = function(T, v, c) return T.byLevel(150, 317.65) end,
        },
        pct = { MaxHealthDamageCalc = true },
        fire = function(T, ctx)
            local p, sp = RE.p(T), ctx.sp
            if p.e then T.vfxStop(p.e.fx); T.vfxStop(p.e.lance) end
            p.e = { rank = ctx.rank, left = T.frames(sp.dv.Duration), arm = T.frames(RE.E_EMPOWER), dir = ctx.dir,
                    fx = T.vfx("Rell_E_buff", { model = true, bone = "C_Buffbone_Glb_Chest_Loc" }), lance = T.vfx("Rell_E_Empowered_Lance", { model = true, bone = "Lance_Base" }) }
            T.vfx("Rell_E_Ring_Solo", { model = true, track = sp.dv.Duration })
            T.play("sfx_Rell_RellE_buffactivate", 0.7)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Magnet Storm: RE.rTick
    R = {
        name = "Magnet Storm", spell = "RellR",
        kind = "self",
        cd = { 120, 120, 100, 80, 80, 80, 80 }, cost = 100, cast = 0.25, range = RE.R_RADIUS,
        snd = { cast = "sfx_Rell_RellR_OnCast", mis = false, hit = false },
        vfx = { cast = "Rell_R_Cas_Body" },
        vo = "vo_Rell_RellR_cast3D", voChance = 1,
        dv = { Duration = 2, BaseDamagePerSecond = { 25, 75, 125, 175, 225, 275, 325 }, GravityHorizon = 225, GravityRadius = 375, GravityForce = 300, InitialRadius = 425 },
        calc = {
            DamagePerSecond = function(T, v, c) return v("BaseDamagePerSecond") + 0.55 * T.ap() end,
            TotalDamage = function(T, v, c) return (c("DamagePerSecond")) * (v("Duration")) end,
        },
        fire = function(T, ctx)
            local p, sp, player = RE.p(T), ctx.sp, ctx.player
            T.vfx("Rell_R_Cas_AOE", { pos = player.Position })
            T.play("sfx_Rell_RellR_DamageZone_OnBuffCast", 0.8)
            local inner = T.lu(sp.dv.GravityHorizon)
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(RE.R_RADIUS))) do
                if not e.isGrid and T.validTarget(e) then
                    local d = e.Position:Distance(player.Position)
                    if d > inner then T.pull(e, player.Position, (d - inner) / T.lu(1)) end
                    T.vfx("Rell_R_Suck_tar", { follow = e, height = T.midHeight(e) })
                    RE.stack(T, e)
                end
            end
            p.r = { rank = ctx.rank, t = 0,
                    fx = T.vfx("Rell_R_AOE", { follow = player, track = sp.dv.Duration }),
                    buf = T.vfx("Rell_R_Buf", { model = true }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { mounted = true, mold = {}, amp = { a = 0, m = 0 } } end,
        newRoom = function(T)
            local p = RE.p(T)
            for _, s in pairs(p.mold) do T.vfxStop(s.fx) end
            p.mold, p.moldDirty = {}, true
            if p.r then T.vfxStop(p.r.buf); p.r = nil end
            if p.sh then p.shFx = T.vfx("Rell_W_Shield", { model = true }) end
            if p.e then p.e.fx = p.e.left > 0 and T.vfx("Rell_E_buff", { model = true, bone = "C_Buffbone_Glb_Chest_Loc" }) or nil
                p.e.lance = p.e.arm > 0 and T.vfx("Rell_E_Empowered_Lance", { model = true, bone = "Lance_Base" }) or nil end
            if p.flip then p.flip.fx = T.vfx("Rell_W_Mount_Buf_Lance", { model = true }) end
        end,
        onCast = function(T, ctx)
            local m = RE.p(T).mounted
            local a = ({ Q = m and "spell1" or "biped_spell1", E = m and "spell3_activation" or "biped_spell3_cast_0",
                         R = m and "rell_mounted_spell4_running" or "biped_spell4_cast" })[ctx.key]
            if a then T.playAction(a, 1, ctx.dir, (ctx.sp.cast or 0) <= 0) end
        end,
        -- a stack of Break the Mold: 3% more damage from her (Isaac's monsters have no resists to steal)
        dealing = function(T, e, dmg, kind, isAuto)
            if kind == "true" or e.isGrid then return end
            local s = RE.p(T).mold[GetPtrHash(e)]
            if s then return dmg * (1 + D.passive.dv.StealPercent * s.n) end
        end,
        attackAnim = function(T, n, player, t)
            local p = RE.p(T)
            if p.flip then
                T.play("sfx_Rell_RellW_EmpoweredAttack_cast", 0.8)
                return "spell2_flip", "sfx_Rell_RellBasicAttack"
            end
            if not p.mounted then
                if T.state().autoCrit then return "biped_crit", "sfx_Rell_RellCritAttack" end
                return n % 2 == 0 and "attack2_biped" or "attack1_biped", n % 2 == 0 and "sfx_Rell_RellBasicAttack2" or "sfx_Rell_RellBasicAttack"
            end
        end,
        onAutoHit = function(T, player, t)
            local p = RE.p(T)
            if t.isGrid or not T.validTarget(t) then return end
            T.damage(player, t, T.calc(D.passive, "OnHitDamage", 1), "magic", false)
            RE.stack(T, t)
            if p.flip then RE.flip(T, player, t) end
            RE.explode(T, player, t)
        end,
        asBonus = function(T)
            local K = T.state()
            if not K then return 0 end
            return (K.p.mounted and 0 or D.W.dv.DismountedASBoost) + (K.p.flip and RE.FLIP_AS or 0)
        end,
        range = function(T, player, r)
            local K = T.state()
            if not K then return end
            return r + (K.p.mounted and 0 or D.W.dv.DismountedRangeBoost) + (K.p.flip and RE.FLIP_RANGE or 0)
        end,
        -- Mounted Alacrity
        speedMult = function(T)
            local K = T.state()
            if not K or not K.p.mounted or T.rank("W") <= 0 then return 1 end
            return 1 + T.val(D.W.dv.MountedMoveSpeed, T.rank("W")) / D.base.ms
        end,
        locomotion = function(T, moving)
            local K = T.state()
            if K and not K.p.mounted then return moving and "biped_walk" or "biped_idle", D.anims.runSpeed end
        end,
        tick = function(T, player)
            RE.moldTick(T)
            RE.flipTick(T)
            RE.eTick(T, player)
            RE.rTick(T, player)
        end,
    },
}) D = kit.def
