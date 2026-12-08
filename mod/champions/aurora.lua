-- Aurora. Numbers from ../reference/league/aurora (scripts/champ_info.py aurora), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local AU = {}
AU.Q_RECAST_DELAY = 0.1              -- wiki: the recast opens 0.1 s after the first cast
AU.Q_RETURN_SPEED = 2000             -- wiki: 1600 out, 2000 back
AU.MAX_SPIRITS = 4                   -- wiki
AU.HOPPER = 4                        -- wiki: Realm Hopper lasts 4 s after Across the Veil
AU.R_WARP = 0.4                      -- wiki: the jump across the rift takes 0.4 s
AU.R_LEAP = 0.4                      -- wiki: the first leap takes 0.4 s
AU.R_RECAST = 1                      -- wiki: the rift can be closed a second after it forms
AU.E_SLOW = 0.5                      -- 80% decaying over the second: about half on average

function AU.p(T) return T.state().p end

-- Spirit Abjuration: every attack or ability hit stacks (4 s); the third exorcises: ProcDamage % max health
-- (MonsterMaxDamage cap on monsters), and a champion (a boss or champion monster) frees a spirit that follows
-- her for 4 s, healing HealCalc a second each (up to 4; a new one refreshes them all)
function AU.stack(T, player, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p, pd = AU.p(T), D.passive
    local h = GetPtrHash(e)
    local s = p.stacks[h]
    if not s or T.frame() >= s.till then s = { n = 0, e = e }; p.stacks[h] = s end
    s.n = s.n + 1
    s.till = T.frame() + T.frames(pd.dv.DebuffDuration)
    if s.n < 3 then
        if s.n == 1 then T.play("sfx_Aurora_AuroraPDebuff_buffactivate", 0.4) end
        return
    end
    p.stacks[h] = nil
    T.vfx("Aurora_P_tar", { follow = e, height = T.midHeight(e) })
    T.maxHpDamage(player, e, T.calc(pd, "ProcDamage", 1), "magic", pd.dv.MonsterMaxDamage)
    if T.isChampion(e) then
        if #p.spirits >= AU.MAX_SPIRITS then
            local old = table.remove(p.spirits, 1)
            T.vfxStop(old.fx)
        end
        local colors = { "Aurora_P_SpiritBlue", "Aurora_P_SpiritPurple", "Aurora_P_SpiritRed", "Aurora_P_SpiritBlue" }
        p.spirits[#p.spirits + 1] = { fx = T.vfx(colors[#p.spirits + 1], { model = true, track = 1e5 }) }
        for _, sp in ipairs(p.spirits) do sp.left = T.frames(pd.dv.SpiritModeDuration) end
        T.vfx("Aurora_P_SpiritPoof", { pos = e.Position })
        T.play("sfx_Aurora_AuroraPSpiritmode_buffactivate", 0.6)
    end
end
function AU.spiritTick(T, player)
    local p = AU.p(T)
    for i = #p.spirits, 1, -1 do
        local s = p.spirits[i]
        s.left = s.left - 1
        if s.left % 30 == 0 then T.heal(player, T.calc(D.passive, "HealCalc", 1)) end
        if s.left <= 0 then
            T.vfxStop(s.fx)
            table.remove(p.spirits, i)
            if #p.spirits == 0 then T.play("sfx_Aurora_AuroraPSpiritmode_buffdeactivate", 0.5) end
        end
    end
    for h, s in pairs(p.stacks) do
        if T.frame() >= s.till or not s.e:Exists() then p.stacks[h] = nil end
    end
end

-- Twofold Hex: the recast (or the marks running out) pulls a bolt back from every marked enemy to her, through
-- everyone in its way: up to Q2DamageMax by missing health; an enemy's later bolts deal 20%
function AU.qReturn(T, player)
    local p, sp = AU.p(T), D.Q
    local q = p.q
    if not q then return end
    p.q = nil
    T.state().s.Q.recast = nil
    T.play("sfx_Aurora_AuroraQRecast_OnCast", 0.8)
    T.vo("vo_Aurora_AuroraQRecast_cast3D", 0.3)
    local hitOnce = {}
    for _, m in pairs(q.marks) do
        T.vfxStop(m.fx)
        if m.e:Exists() then
            local from = m.e.Position
            local d = player.Position - from
            local len = d:Length()
            if len > 1 then
                T.play("sfx_Aurora_AuroraQReturnMissile_OnMissileLaunch", 0.6)
                local ctx = { key = "Q", sp = sp, rank = q.rank, player = player, dir = d * (1 / len), hits = {} }
                T.launch(ctx, { from = from, dir = ctx.dir, range = len / T.lu(1), speed = AU.Q_RETURN_SPEED, width = sp.width, height = 60,
                    vfx = "Aurora_Q_misreturn", pierce = true,
                    spec = { dmg = function(T, rank, c, e)
                                local missing = 1 - e.HitPoints / math.max(1, e.MaxHitPoints)
                                local full = T.calc(sp, "Damage", rank) * (1 + sp.dv.MissingHealthPercentMod * missing)
                                local k = GetPtrHash(e)
                                local first = not hitOnce[k]
                                hitOnce[k] = true
                                return first and full or full * sp.dv.DamageReduction
                             end, dmgType = "magic",
                             vfx = { hit = "Aurora_Q_tarreturn" } } })
            end
        end
    end
end
function AU.qTick(T, player)
    local q = AU.p(T).q
    if not q then return end
    q.age = q.age + 1
    if q.age >= T.frames(D.Q.dv.MarkDuration) then AU.qReturn(T, player) end
end

-- Between Worlds: the rift (AU.R_RADIUS around where she lands). Touching its edge she crosses to the opposite
-- side in 0.4 s, untouchable; an enemy crossing its edge is slowed ExitSlowPercent for StunDuration.
function AU.riftOpen(T, player, ctx)
    local p, sp = AU.p(T), D.R
    local r = ctx.rank
    local pos = player.Position
    T.vfx("Aurora_R_AoERingExpand", { pos = pos })
    T.vfx("Aurora_R_TravelEnd", { model = true })
    T.play("sfx_Aurora_AuroraR_hit", 0.9)
    ctx.hits = {}
    local radius = T.lu(sp.dv.AoESize)
    for _, e in ipairs(T.enemiesNear(pos, radius)) do
        if not e.isGrid then
            T.hit(ctx, e, 1, { dmg = { calc = "DamageCalc", type = "magic" }, vfx = { hit = "Aurora_R_tar" } })
            if T.validTarget(e) then T.slow(e, -sp.dv.SlowPercent, 2) end
        end
    end
    local sec = T.val(sp.dv.AreaDuration, r)
    T.buff("hopper", { ms = T.val(D.W.dv.MoveSpeedBonus, T.rank("W")) / 100, seconds = sec })
    T.play("sfx_Aurora_AuroraR_buffactivate", 0.7)
    p.rift = { pos = pos, radius = radius, rank = r, left = T.frames(sec), age = 0, inside = {},
               fx = T.vfx("Aurora_R_AoERingStatic", { pos = pos, track = sec }) }
    for _, e in ipairs(T.enemiesNear(pos, radius)) do if not e.isGrid then p.rift.inside[GetPtrHash(e)] = true end end
    T.state().s.R.recast = { left = T.frames(sec), text = "R" }
end
function AU.riftClose(T)
    local p = AU.p(T)
    local rf = p.rift
    if not rf then return end
    p.rift = nil
    T.vfxStop(rf.fx)
    T.vfx("Aurora_R_AoERingRecast", { pos = rf.pos })
    T.play("sfx_Aurora_AuroraR_portal_door", 0.6)
    T.state().s.R.recast = nil
    T.endBuff("hopper")
    T.startCd("R")
end
function AU.riftTick(T, player)
    local p, sp = AU.p(T), D.R
    local rf = p.rift
    if not rf then return end
    rf.left, rf.age = rf.left - 1, rf.age + 1
    if rf.left <= 0 then AU.riftClose(T); return end
    -- enemies crossing the edge, either way
    local slowSec = T.val(sp.dv.StunDuration, rf.rank)
    for _, e in ipairs(T.enemiesNear(rf.pos, rf.radius + T.lu(300))) do
        if not e.isGrid and T.validTarget(e) then
            local h = GetPtrHash(e)
            local inside = e.Position:Distance(rf.pos) <= rf.radius
            if rf.inside[h] ~= nil and rf.inside[h] ~= inside then
                T.slow(e, -sp.dv.ExitSlowPercent, slowSec)
                T.vfx("Aurora_R_AoERingRecastEnemy", { follow = e })
                T.play(T.isChampion(e) and "sfx_Aurora_AuroraR_exit_champ_buffactivate" or "sfx_Aurora_AuroraR_exit_minion_buffactivate", 0.6)
            end
            rf.inside[h] = inside
        end
    end
    -- her: at the edge she crosses to the other side
    if p.warp then return end
    if T.dashing() then return end
    local d = player.Position - rf.pos
    if d:Length() >= rf.radius - player.Size - 2 then
        local to = T.room():GetClampedPosition(rf.pos - d:Normalized() * (rf.radius - T.lu(60)), 10)
        T.vfx("Aurora_R_TravelStart", { model = true })
        T.play("sfx_Aurora_AuroraR_teleport_buffactivate", 0.7)
        p.warp = true
        local ctx = { key = "R", sp = sp, rank = rf.rank, player = player, dir = (to - player.Position):Normalized() }
        T.dash(ctx, to, (to:Distance(player.Position) / T.lu(1)) / AU.R_WARP, { onEnd = function(T)
            p.warp = nil
            T.vfx("Aurora_R_TravelEnd", { model = true })
            T.stopMoving()
        end })
    end
end

local kit = T.define("aurora", {
    base = { hp = 607, hpLvl = 110, regen = 6, regenLvl = 0.55, ad = 53, adLvl = 3, armor = 23, armorLvl = 4.5, mr = 32, mrLvl = 1.3, ms = 335, range = 550, as = 0.668, asLvl = 0.02, windupOffset = -0.0995 },
    mana = { 475, 30, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle", run = "run_var1_b", death = "death", runSpeed = 476.3,   -- her Run clip has no planted foot to measure; Run_Var1 does
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            attack2 = 2.67, attack6 = 2.67, attack6_torun_fast = 2.43, attack6_torunc = 1.33,
            attack8 = 2.67, attack8_torun_fast = 2.43, attack8_torunc = 1.4, channel = 1.17,
            dance = 8, death = 2.1, homeguard_towalk = 1.8, homguard_torun = 1.43,
            idle = 2.03, idle_in = 1.43, idle_in_fast = 2.9, idle_var1 = 7.1,
            idle_var3 = 3.37, joke = 6.43, knockup = 1.47, laugh1 = 2.73,
            recall = 8.7, respawn = 4.03, respawn_tohomeguard = 3.7, respawn_torunfast = 2.33,
            respawn_torunslow = 1.47, run_fast_b = 1.63, run_fast_var1 = 3.73, run_homeguard = 3.2,
            run_homeguard_in = 4.5, run_in_b = 0.8, run_new_4 = 0.9, run_to_walk = 1.9,
            run_var1_b = 3.5, spel1_recast_torun2 = 1.8, spell1 = 0.67, spell1_recast = 1.43,
            spell1_recast_catch = 0.63, spell1_recast_towalk = 1.47, spell1_toidle = 1.83, spell1_torun = 1.57,
            spell1_towalk = 1, spell2 = 1.9, spell2_torun = 1.83, spell2_towalk = 1.9,
            spell3_reblock3 = 0.93, spell3_retime_to_run = 0.67, spell3_to_idle = 0.97, spell3_to_run_fast = 1.7,
            spell4_e = 1.1, spell4_to_idle_d = 1.33, spell4_to_run_e = 1, spell4_to_run_fast_e = 1.87,
            stunned = 1.67, taunt = 3.83, walk_to_run = 2.07,
        },
        impact = { attack2 = 10 },   -- castFrame
    },
    attack = {
        anims = { "attack2" }, crit = "attack2",
        snd = { "sfx_Aurora_AuroraBasicAttack2" },
        missile = { vfx = "Aurora_BA_mis", speed = 1750 },
        hit = "Aurora_BA_tar", critHit = "Aurora_BA_tar",
    },
    greet = "vo_Aurora_FirstEncounter3DGeneral",
    killVo = "vo_Aurora_Kill3DGeneral",
    -- Spirit Abjuration: AU.stack on every attack and ability hit; spirits heal her (AU.spiritTick)
    passive = {
        name = "Spirit Abjuration",
        dv = { DebuffDuration = 4, SpiritModeDuration = 4, BaseHPDamage = 0.01, MonsterMaxDamage = 90 },
        calc = {
            ProcDamage = function(T, v, c) return v("BaseHPDamage") + 0.00027 * T.ap() end,
            HealCalc = function(T, v, c) return T.byLevel(3, 20) + 0.02 * T.ap() end,
        },
        pct = { ProcDamage = true },
        text = function(T) local K = T.state(); return K and #K.p.spirits > 0 and tostring(#K.p.spirits) or "" end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Twofold Hex: a bolt to 900 at 1600 through everyone: Damage, marked 3.5 s. Recast (0.1 s on, while anyone
    -- is marked), or when the marks run out: bolts come back from each of them (AU.qReturn).
    Q = {
        name = "Twofold Hex", spell = "AuroraQ",
        kind = "custom",
        cd = { 9, 9, 8.5, 8, 7.5, 7, 6.5 }, cost = 60, cast = 0.25, anim = "spell1", range = 900, width = 90, speed = 1600,
        snd = { cast = "sfx_Aurora_AuroraQ_OnCast", mis = false, hit = false },
        vo = "vo_Aurora_AuroraQ_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 20, 45, 70, 95, 120, 145, 170 }, DamageReduction = 0.2, Q2BaseDamage = { 20, 45, 70, 95, 120, 145, 170 }, MarkDuration = 3.5, MinionDamageReduction = 0.1, MissingHealthPercentMod = 0.5, Q2MinionMod = 0.4 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 0.4 * T.ap() end,
            Q2DamageMax = function(T, v, c) return (v("Q2BaseDamage") + 0.4 * T.ap()) * (1.5) end,
        },
        dmg = { calc = "Damage", type = "magic" },
        fire = function(T, ctx)
            local p, sp, player = AU.p(T), ctx.sp, ctx.player
            if p.q then AU.qReturn(T, player) end
            T.play("sfx_Aurora_AuroraQ_OnMissileLaunch", 0.8)
            ctx.hits = {}
            local q = { rank = ctx.rank, marks = {}, age = 0 }
            T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = sp.speed, width = sp.width, height = 60, vfx = "Aurora_Q_backmis", pierce = true,
                spec = { dmg = { calc = "Damage", type = "magic" }, vfx = { hit = "Aurora_Q_tar" },
                    onHit = function(T, c, e)
                        if e.isGrid or not T.validTarget(e) then return end
                        T.play("sfx_Aurora_AuroraQ_OnHit", 0.7)
                        T.play("sfx_Aurora_AuroraQ_mark", 0.5)
                        local h = GetPtrHash(e)
                        if q.marks[h] then return end
                        q.marks[h] = { e = e, fx = T.vfx(T.isChampion(e) and "Aurora_Q_Vulnerable_Enemy" or "Aurora_Q_Vulnerable_Minion",
                                                         { follow = e, height = T.midHeight(e), track = sp.dv.MarkDuration }) }
                        if not p.q then
                            p.q = q
                            T.state().s.Q.recast = { left = T.frames(sp.dv.MarkDuration), text = "Q" }
                        end
                    end } })
        end,
        recast = function(T, rc)
            local q = AU.p(T).q
            if not q or q.age < T.frames(AU.Q_RECAST_DELAY) then return false end
            T.playAction("spell1_recast", 1, nil, true)
            AU.qReturn(T, T.player())
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Across the Veil: a 300 hop the way she aims (450 over a wall) at 350 + her move speed; landing, she's
    -- invisible InvisDuration (monsters lose her) and has Realm Hopper for 4 s: MoveSpeedBonus% move speed. A champion takedown within 3 s of hurting them resets the cooldown.
    W = {
        name = "Across the Veil", spell = "AuroraW",
        kind = "custom",
        cd = { 22, 22, 21, 20, 19, 18, 17 }, cost = 80, cast = 0, anim = "spell2", range = 300,
        snd = { cast = "sfx_Aurora_AuroraW_OnCast", mis = false, hit = false },
        vo = "vo_Aurora_AuroraW_cast3D", voChance = 0.4,
        dv = { InvisDuration = { 0.85, 1, 1.15, 1.3, 1.45, 1.6, 1.75 }, DashBonusSpeed = 350, JumpDistance = 300, WallCheatDistance = 450, MoveSpeedBonus = { 15, 20, 25, 30, 35, 40, 45 } },
        fire = function(T, ctx)
            local p, sp, player = AU.p(T), ctx.sp, ctx.player
            local to = player.Position + ctx.dir * T.lu(sp.dv.JumpDistance)
            local room = T.room()
            if room:GetGridCollisionAtPos(to) ~= GridCollisionClass.COLLISION_NONE then   -- over a wall: up to 450
                local far = player.Position + ctx.dir * T.lu(sp.dv.WallCheatDistance)
                if room:GetGridCollisionAtPos(far) == GridCollisionClass.COLLISION_NONE then to = far end
            end
            to = room:GetClampedPosition(to, 10)
            T.vfx("Aurora_W_Portal", { pos = player.Position })
            T.vfx("Aurora_W_JumpDust", { pos = player.Position })
            T.play("sfx_Aurora_AuroraW_portal_buffactivate", 0.7)
            T.dash(ctx, to, sp.dv.DashBonusSpeed + T.ms(), { onEnd = function(T, c, pos)
                local r = c.rank
                T.vfx("Aurora_W_LandDust", { pos = pos })
                local sec = T.val(sp.dv.InvisDuration, r)
                p.invis = T.frames(sec)
                p.invisFx = T.vfx("Aurora_W_IdleVFX", { model = true, track = sec })
                T.play("sfx_Aurora_AuroraWInvis_OnBuffActivate", 0.7)
                T.buff("hopper", { ms = T.val(sp.dv.MoveSpeedBonus, r) / 100, seconds = AU.HOPPER })
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- The Weirding: after 0.35 s a blast 825 long and 175 wide: DamageCalc, slowed 80% decaying over a second;
    -- she hops 250 back at 150 + 200% of her move speed
    E = {
        name = "The Weirding", spell = "AuroraE",
        kind = "custom",
        cd = { 15, 15, 14, 13, 12, 11, 10 }, cost = 80, cast = 0.35, anim = "spell3_reblock3", range = 825,
        snd = { cast = "sfx_Aurora_AuroraE_OnCast", mis = false, hit = false },
        vo = "vo_Aurora_AuroraE_cast3D", voChance = 0.4,
        dv = { BaseDamage = { 40, 80, 120, 160, 200, 240, 280 }, SlowPercent = -0.8, SelfKnockBackDistance = 250, AoELength = 825, AoEWidth = 175, SlowDecay = 0.85, SlowDuration = 1 },
        calc = {
            DamageCalc = function(T, v, c) return v("BaseDamage") + 0.7 * T.ap() end,
        },
        dmg = { calc = "DamageCalc", type = "magic" },
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            T.vfx("Aurora_E_beam2", { pos = player.Position, dir = ctx.dir })
            T.vfx("Aurora_E_CastWand", { model = true })
            T.play("sfx_Aurora_AuroraE_missilelaunch", 0.8)
            ctx.hits = {}
            local any = false
            for _, e in ipairs(T.inLine(player.Position, ctx.dir, T.lu(sp.dv.AoELength), T.lu(sp.dv.AoEWidth / 2))) do
                if not e.isGrid then
                    T.hit(ctx, e, 1, { dmg = { calc = "DamageCalc", type = "magic" }, vfx = { hit = "Aurora_E_tarPT" } })
                    if T.validTarget(e) then T.slow(e, AU.E_SLOW, sp.dv.SlowDuration) end
                    any = true
                end
            end
            if any then T.play("sfx_Aurora_AuroraE_hit", 0.8) end
            local back = T.room():GetClampedPosition(player.Position - ctx.dir * T.lu(sp.dv.SelfKnockBackDistance), 10)
            T.dash(ctx, back, 150 + 2 * T.ms())
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Between Worlds: a leap the way she aims (25 to 250) in 0.4 s; landing, a pulse of 700: DamageCalc, slowed 30%
    -- for 2 s, and the rift opens there for AreaDuration with Realm Hopper (AU.riftTick). Recast after 1 s closes it.
    -- The cooldown starts when it closes.
    R = {
        name = "Between Worlds", spell = "AuroraR",
        kind = "custom", cdAfter = true,
        cd = { 140, 140, 120, 100, 13, 10, 10 }, cost = 100, cast = 0, anim = "spell4_e", range = 250,
        snd = { cast = "sfx_Aurora_AuroraR_OnCast", mis = false, hit = false },
        vo = "vo_Aurora_AuroraR_cast3D", voChance = 0.6,
        dv = { BaseDamage = { 75, 175, 275, 375, 475, 575, 675 }, SlowPercent = -0.3, ExitBaseDamage = { 0, 50, 100, 150, 200, 250, 300 }, ExitSlowPercent = -0.5, AreaDuration = { 2.5, 3, 3.5, 4, 4.5, 5, 5.5 }, AoESize = 700, StunDuration = { 1.25, 1.5, 1.75, 2, 2.25, 2.5, 2.75 }, MSMultiplier = 2, JumpMaxDistance = 250, JumpMinDistance = 25 },
        calc = {
            DamageCalc = function(T, v, c) return v("BaseDamage") + 0.7 * T.ap() end,
        },
        dmg = { calc = "DamageCalc", type = "magic" },
        fire = function(T, ctx)
            local p, sp, player = AU.p(T), ctx.sp, ctx.player
            if p.rift then AU.riftClose(T) end
            local d = math.max(sp.dv.JumpMinDistance, math.min(sp.dv.JumpMaxDistance, player.Position:Distance(T.mouse()) / T.lu(1)))
            local to = T.room():GetClampedPosition(player.Position + ctx.dir * T.lu(d), 10)
            T.vfx("Aurora_R_CastBody", { model = true })
            T.vfx("Aurora_R_CastBeam", { pos = to })
            T.dash(ctx, to, d / AU.R_LEAP, { onEnd = function(T, c) AU.riftOpen(T, T.player(), c) end })
        end,
        recast = function(T, rc)
            local rf = AU.p(T).rift
            if not rf or rf.age < T.frames(AU.R_RECAST) then return false end
            AU.riftClose(T)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = {}, spirits = {}, fought = {}, invis = 0 } end,
        tick = function(T, player)
            local p = AU.p(T)
            AU.spiritTick(T, player)
            AU.qTick(T, player)
            AU.riftTick(T, player)
            if p.invis > 0 then
                p.invis = p.invis - 1
                if p.invis % 10 == 0 then   -- invisible: monsters lose her
                    for _, e in ipairs(T.enemiesNear(player.Position, 2000)) do
                        if not e.isGrid and not e:IsBoss() then e:AddConfusion(EntityRef(player), 15, false) end
                    end
                end
                if p.invis == 0 then
                    T.vfxStop(p.invisFx)
                    T.play("sfx_Aurora_AuroraWInvis_OnBuffDeactivate", 0.6)
                end
            end
        end,
        onAutoHit = function(T, player, t)
            local p = AU.p(T)
            if p.invis > 0 then p.invis = 1 end   -- attacking breaks the invisibility
            AU.stack(T, player, t)
        end,
        onSpellHit = function(T, ctx, e) AU.stack(T, ctx.player, e) end,
        dealing = function(T, e, dmg) if T.isChampion(e) then AU.p(T).fought[GetPtrHash(e)] = T.frame() end end,
        onKill = function(T, player, npc)
            local p = AU.p(T)
            local h = GetPtrHash(npc)
            if T.isChampion(npc) and p.fought[h] and T.frame() - p.fought[h] <= T.frames(3) then
                T.state().s.W.cd = 0
            end
            p.fought[h] = nil
            p.stacks[h] = nil
        end,
        ghost = function(T) local K = T.state(); return K ~= nil and (K.p.invis > 0 or K.p.warp == true) end,
        noAutoAcquire = function(T) local K = T.state(); return K ~= nil and K.p.invis > 0 end,
        ignoreHit = function(T) local K = T.state(); return K ~= nil and K.p.warp == true end,
        newRoom = function(T)
            local p = AU.p(T)
            if p.q then for _, m in pairs(p.q.marks) do T.vfxStop(m.fx) end; p.q = nil; T.state().s.Q.recast = nil end
            if p.rift then AU.riftClose(T) end
            p.stacks, p.fought, p.warp = {}, {}, nil
        end,
    },
}) D = kit.def
