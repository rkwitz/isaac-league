-- Yuumi. Numbers from ../reference/league/yuumi (scripts/champ_info.py yuumi), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local YM = {}
YM.Q_TURN = 180                      -- the wiki: Prowling Projectile turns 90 degrees per 0.5 s while steered
YM.Q_TURN_MAX = 243                  -- and at most 243 degrees in all before it accelerates
YM.Q_DETACHED_SPEED = 950            -- the wiki's first listed speed, for a missile cast while not Attached (a guess)
YM.HOP = 250                         -- the wiki: recast with no ally to go to, she hops 250 units toward the aim
YM.HOP_CD = 0.25                     -- and W goes on a 0.25 s cooldown
YM.R_WIDTH = 225                     -- the wiki's 450 wide wave, centre to edge
YM.R_SPEED = 3000

function YM.p(T) return T.state().p end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end
local function rot(v, deg)
    local a = math.rad(deg)
    local c, s = math.cos(a), math.sin(a)
    return Vector(v.X * c - v.Y * s, v.X * s + v.Y * c)
end

-- Feline Friendship: every PassiveCooldown seconds her next attack (or ability hit, when she is missing health)
-- heals her
function YM.friendship(T, player, e, fromAuto)
    local p = YM.p(T)
    if p.pcd > 0 or e.isGrid then return end
    if not fromAuto and T.H.hp >= T.maxHp(player) then return end
    p.pcd = T.frames(T.calc(D.passive, "PassiveCooldown", 1))
    T.heal(player, T.calc(D.passive, "HealAmount", 1))
    T.vfx("Yuumi_P_tar", { follow = e, height = T.midHeight(e) })
    T.vfx("Yuumi_P_buf", { model = true })
    T.play("sfx_Yuumi_YuumiPAttack_OnHit", 0.6)
    T.vfxStop(p.readyFx)
    p.readyFx = nil
end
function YM.passiveTick(T, player)
    local p = YM.p(T)
    if p.pcd > 0 then
        p.pcd = p.pcd - 1
        if p.pcd <= 0 then T.play("sfx_Yuumi_YuumiPHealMark_OnBuffDeactivate", 0.4) end
    end
    if p.pcd <= 0 and not p.readyFx then p.readyFx = T.vfx("Yuumi_P_buff_Book", { model = true, track = 1e6 }) end
end

-- You and Me! (ally-only, so she attaches to herself): curled up in the Book she is untargetable but can't move or
-- attack; her Prowling Projectile and Final Chapter can then be steered, and Zoomies restores her mana. Recast hops
-- her 250 units toward the aim (the wiki's recast with no ally to go to); AttachCooldown then runs
function YM.attach(T, ctx)
    local p = YM.p(T)
    p.attached, p.attachedAt = true, T.frame()
    T.stopMoving()
    T.vfx("Yuumi_W_Attach", { model = true })
    T.play("sfx_Yuumi_YuumiW_cast_jump", 0.7)
    T.state().s.W.recast = { left = 1e9, text = "W" }
end
function YM.detach(T, player, aim)
    local p = YM.p(T)
    if not p.attached then return false end
    if T.frame() - p.attachedAt < T.frames(0.5) then return true end   -- recastable after 0.5 s attached
    p.attached = false
    T.state().s.W.recast = nil
    T.state().s.W.cd = T.frames(math.max(YM.HOP_CD, T.calc(D.W, "AttachCooldown", T.rank("W"))))
    local d = aim - player.Position
    d = d:Length() > 1 and d:Normalized() or Vector(1, 0)
    T.play("sfx_Yuumi_YuumiW_end_jumpoff", 0.7)
    T.vo("vo_Yuumi_YuumiWEnd_cast3D", 0.3)
    T.playAction("yuumi_spell2_detach")
    T.vfx("Yuumi_W_Trail", { follow = player, track = 0.4 })
    local to = T.room():GetClampedPosition(player.Position + d * T.lu(YM.HOP), player.Size)
    T.dash({ player = player, sp = D.W, rank = T.rank("W") }, to, T.val(D.W.dv.DashSpeed, T.rank("W")))
    return true
end

-- Prowling Projectile: straight and unempowered when she is free; Attached she steers it toward the cursor for
-- TimeToAfterburners, then it speeds up in a line and hits harder, slowing more
function YM.projectile(T, ctx)
    local p, sp, r, player = YM.p(T), ctx.sp, ctx.rank, ctx.player
    local steer = p.attached
    local speed = steer and sp.dv.StartingSpeed or YM.Q_DETACHED_SPEED
    local life = steer and (sp.dv.TimeToAfterburners + sp.dv.MissileLifetime) or sp.dv.MissileLifetime
    local q = { steer = steer, t = 0, turned = 0, rank = r }
    q.m = T.launch(ctx, { from = player.Position + ctx.dir * T.lu(sp.dv.MissileStartingOffset), dir = ctx.dir,
        range = speed * life, speed = speed, width = sp.width, height = 60, vfx = "Yuumi_Q_Mis",
        onArrive = function(T, c, e) YM.qHit(T, player, e, q) end })
    q.m.onEnd = function(T, c, pos)
        T.vfx("Yuumi_Q_Timeout", { pos = pos })
        T.play("sfx_Yuumi_YuumiQ_expire", 0.4)
    end
    p.q = q
    T.play(steer and "sfx_Yuumi_YuumiQCast_OnMissileLaunch" or "sfx_Yuumi_YuumiQskillshot_OnMissileLaunch", 0.7)
end
function YM.qHit(T, player, e, q)
    local sp = D.Q
    YM.p(T).q = nil
    if e.isGrid or not T.validTarget(e) then return end
    local emp = q.empowered
    T.damage(player, e, T.calc(sp, emp and "TotalMissileDamageEmpowered" or "TotalMissileDamage", q.rank), "magic")
    if emp then
        T.slow(e, T.val(sp.dv.EmpoweredSlowAmount, q.rank) / 100, sp.dv.EmpoweredSlowDuration)
    else
        T.slow(e, sp.dv.SlowAmount / 100, sp.dv.SlowDuration)
    end
    T.vfx("Yuumi_Q_Tar", { follow = e, height = T.midHeight(e) })
    T.vfx("Yuumi_Q_Slow", { follow = e, track = emp and sp.dv.EmpoweredSlowDuration or sp.dv.SlowDuration })
    local champ = T.isChampion(e)
    T.play("sfx_Yuumi_YuumiQ_hit_" .. (champ and "champion" or "minion") .. (emp and "_empowered" or ""), 0.8)
    YM.friendship(T, player, e, false)
end
function YM.qTick(T, player)
    local p, sp = YM.p(T), D.Q
    local q = p.q
    if not q then return end
    local m = q.m
    if m.left <= 0 then p.q = nil; return end
    if not q.steer then return end
    q.t = q.t + 1
    if q.t < T.frames(sp.dv.TimeToAfterburners) then
        local want = T.mouse() - m.pos
        if want:Length() > 1 and q.turned < YM.Q_TURN_MAX then
            local da = math.deg(math.atan(want.Y, want.X) - math.atan(m.dir.Y, m.dir.X))
            da = (da + 180) % 360 - 180
            local step = math.min(math.abs(da), YM.Q_TURN / T.FPS, YM.Q_TURN_MAX - q.turned)
            q.turned = q.turned + step
            m.dir = rot(m.dir, da < 0 and -step or step)
        end
    elseif not q.empowered then
        q.empowered = true
        m.speed = m.speed * sp.dv.AfterburnerSpeed / sp.dv.StartingSpeed
        m.left = math.min(m.left, m.speed * T.frames(sp.dv.MissileLifetime))
        T.vfx("Yuumi_Q_Mis_Speedup", { pos = m.pos, dir = m.dir, height = 60 })
    end
end

-- Zoomies: shield, attack speed for MSDuration and move speed while the shield holds; Attached it also restores
-- her mana (more the emptier she is)
function YM.zoomies(T, ctx)
    local p, sp, r = YM.p(T), ctx.sp, ctx.rank
    local sec = sp.dv.MSDuration
    p.zoom = { sh = T.shield(T.calc(sp, "TotalShielding", r), sec), left = T.frames(sec) }
    T.buff("zoomies_as", { as = T.calc(sp, "TotalAttackSpeed", r) / 100, seconds = sec })
    T.vfx("Yuumi_E_AS_Buff", { model = true, track = sec })
    T.vfx("Yuumi_E_JumpPad", { pos = ctx.player.Position })
    T.play("sfx_Yuumi_YuumiEShield_buffactivate", 0.6)
    if p.attached then
        local missing = 1 - T.mana() / T.maxMana()
        T.restoreMana(T.val(sp.dv.ManaRestore, r) * (1 + sp.dv.MaxManaPercIncrease * missing))
    end
end
function YM.zoomTick(T)
    local p, sp = YM.p(T), D.E
    local z = p.zoom
    if not z then return end
    z.left = z.left - 1
    if z.left <= 0 or z.sh.amount <= 0 then p.zoom = nil; return end
    T.buff("zoomies_ms", { ms = sp.dv.MSAmount / 100, seconds = 0.1 })
end

-- Final Chapter: NumberOfWaves waves over UltDuration; each hit slows a further 10% (WavesToRoot hits root), later
-- waves on the same enemy deal MultiMissileReduction, and each wave that lands heals her. Cast while Attached, the
-- waves follow the cursor; free, she can walk while they go out the way she cast them
function YM.finalChapter(T, ctx)
    local p, sp = YM.p(T), ctx.sp
    p.r = { ctx = ctx, n = 0, next = 0, dir = ctx.dir, steer = p.attached, hits = {}, left = T.frames(sp.dv.UltDuration),
            fx = T.vfx("Yuumi_R_Book_Cas", { model = true, track = sp.dv.UltDuration }) }
    T.vfx("Yuumi_R_Book_Cas_Burst", { model = true })
end
function YM.rTick(T, player)
    local p, sp = YM.p(T), D.R
    local R = p.r
    if not R then return end
    R.left = R.left - 1
    if R.left <= 0 then
        p.r = nil
        T.vfxStop(R.fx)
        T.playAction("yuumi_spell4_out")
        return
    end
    R.next = R.next - 1
    if R.next > 0 or R.n >= sp.dv.NumberOfWaves then return end
    R.n, R.next = R.n + 1, T.frames(sp.dv.TimeBetweenWaves)
    local dir = R.dir
    if R.steer and p.attached then
        local d = T.mouse() - player.Position
        if d:Length() > 1 then dir = d:Normalized(); R.dir = dir end
    end
    local ctx = { key = "R", sp = sp, rank = R.ctx.rank, player = player, dir = dir, hits = {} }
    local healed = false
    T.launch(ctx, { dir = dir, range = sp.dv.UltLength, speed = YM.R_SPEED, width = YM.R_WIDTH, pierce = true, height = 40,
        vfx = "Yuumi_R_wave_mis", spec = { onHit = function(T, c, e)
            if not T.validTarget(e) then return end
            local h = GetPtrHash(e)
            local n = (R.hits[h] or 0) + 1
            R.hits[h] = n
            T.damage(player, e, T.calc(sp, n == 1 and "TotalMissileDamage" or "MultiMissileTotal", c.rank), "magic")
            if n >= sp.dv.WavesToRoot then
                T.root(e, sp.dv.CCDuration)
                T.vfx("Yuumi_R_Root", { follow = e, track = sp.dv.CCDuration })
            else
                T.slow(e, -(sp.dv.BaseSlow + sp.dv.BonusSlowPerWave * (n - 1)), sp.dv.CCDuration)
            end
            T.vfx("Yuumi_R_tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Yuumi_YuumiRmissile_OnHit", 0.5)
            YM.friendship(T, player, e, false)
            if not healed then
                healed = true
                T.heal(player, T.calc(sp, "TotalHealPerWave", c.rank))
            end
        end } })
    T.play("sfx_Yuumi_YuumiRmissile_OnMissileCast", 0.6)
    T.playAction(R.n % 2 == 1 and "yuumi_spell4_loop01" or "yuumi_spell4_loop02")
end

local kit = T.define("yuumi", {
    base = { hp = 500, hpLvl = 69, regen = 0, regenLvl = 0.55, ad = 49, adLvl = 3.1, armor = 25, armorLvl = 4.2, mr = 25, mrLvl = 1.1, ms = 330, range = 425, as = 0.625, asLvl = 0.01, windupOffset = 0 },
    mana = { 440, 45, 2, 0.08 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "yuumi_idle01", run = { "yuumi_run01", "yuumi_run01_var03", "yuumi_run01_var03", "yuumi_run01_var02" }, death = "yuumi_death01", runSpeed = 330,   -- League plays these clips in turn (skin0.bin SequencerClipData), 1x at base speed
        spawn = "yuumi_respawn01",   -- played in the recall arrival beam
        len = {
            yuumi_attack01 = 2.7, yuumi_channel_in = 1.03, yuumi_channel_loop = 1.03, yuumi_crit01 = 2.13,
            yuumi_dance_in = 5.87, yuumi_dance_loop = 4.7, yuumi_death01 = 3.37, yuumi_fall01 = 2.03,
            yuumi_healthbar_attached = 0.1, yuumi_healthbar_detached = 0.1, yuumi_homeguard01 = 3.63, yuumi_homeguard01_in = 1.37,
            yuumi_homeguard01_out = 2.37, yuumi_idle01 = 4.7, yuumi_idle01_torun01 = 1.03, yuumi_idle01_var01 = 4.7,
            yuumi_idle01_var02 = 4.7, yuumi_idle01_var03 = 4.7, yuumi_idle01_var04 = 4.7, yuumi_idle01_var05 = 4.7,
            yuumi_idle02 = 4.03, yuumi_idle02_var01 = 4.03, yuumi_idle02_var02 = 4.03, yuumi_idle02_var03 = 4.03,
            yuumi_joke_01 = 3.2, yuumi_joke_attached_out = 1.53, yuumi_joke_in = 3.37, yuumi_joke_out = 1.53,
            yuumi_laugh01 = 7.7, yuumi_laugh01_attached_out = 0.7, yuumi_laugh01_out = 0.7, yuumi_recall01 = 8.7,
            yuumi_respawn01 = 3.37, yuumi_run01 = 3.37, yuumi_run01_reaction01 = 3.37, yuumi_run01_toidle01 = 1.03,
            yuumi_run01_var01 = 3.37, yuumi_run01_var02 = 6.7, yuumi_run01_var03 = 3.37, yuumi_run_slow01 = 3.37,
            yuumi_spawn01 = 6.37, yuumi_spell1_0 = 1.33, yuumi_spell1_attached_out = 2.03, yuumi_spell1_detached = 2.1,
            yuumi_spell1_in = 0.53, yuumi_spell1_in_0 = 1.33, yuumi_spell1_in_l = 1.33, yuumi_spell1_in_r = 1.33,
            yuumi_spell1_l = 1.33, yuumi_spell1_out = 1.57, yuumi_spell1_r = 1.33, yuumi_spell2 = 1.7,
            yuumi_spell2_attach_in = 1.63, yuumi_spell2_attach_loop = 0.07, yuumi_spell2_attach_out = 2.6, yuumi_spell2_detach = 2.37,
            yuumi_spell2_detach_in = 0.1, yuumi_spell2_detach_loop = 0.07, yuumi_spell2_detach_out = 2.2, yuumi_spell3_attached_big = 1.3,
            yuumi_spell3_attached_out = 1.63, yuumi_spell3_attached_small = 1.3, yuumi_spell3_detached = 2.53, yuumi_spell4_attached_out = 2.03,
            yuumi_spell4_in = 1.7, yuumi_spell4_loop01 = 2.3, yuumi_spell4_loop02 = 2.33, yuumi_spell4_loop03 = 2.33,
            yuumi_spell4_out = 1.7, yuumi_taunt01 = 3.7, yuumi_taunt01_attached_out = 1.43, yuumi_taunt01_out = 1.33,
        },
        impact = { yuumi_attack01 = 9, yuumi_crit01 = 7.75 },   -- castFrame
    },
    attack = {
        anims = { "yuumi_attack01" }, crit = "yuumi_crit01",
        snd = { "sfx_Yuumi_YuumiBasicAttack" },
        missile = { vfx = "Yuumi_BA_mis", speed = 1500 },
        hit = "Yuumi_BA_tar", critHit = "Yuumi_BA_tar",
    },
    greet = "vo_Yuumi_FirstEncounter3DGeneral",
    killVo = "vo_Yuumi_Kill3DGeneral",
    -- Feline Friendship: every PassiveCooldown seconds her next attack, or ability hit while she is hurt, heals her
    -- (YM.friendship). Best Friend needs an ally champion, which Isaac doesn't have
    passive = {
        name = "Feline Friendship",
        dv = { TakedownCompanionship = 2, HealDelayTime = 4, MinionKillCompanionship = 2, PityTimer = 6 },
        calc = {
            PassiveCooldown = function(T, v, c) return T.breakpoints(20, -1, { { 14, 0, 0 } }) end,
            HealAmount = function(T, v, c) return T.byLevel(20, 110) + 0.3 * T.ap() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Prowling Projectile: straight when she is free, steerable then faster and stronger when Attached (YM.projectile)
    Q = {
        name = "Prowling Projectile", spell = "YuumiQ",
        kind = "custom",
        cd = 6.5, cost = { 50, 55, 60, 65, 70, 75 }, anim = "yuumi_spell1_detached", range = 850, width = 65,
        snd = { cast = "sfx_Yuumi_YuumiQ_OnCast", hit = false },
        vo = "vo_Yuumi_YuumiQCast_cast3D", voChance = 0.3,
        canCast = function(T, ctx) return YM.p(T).r == nil end,   -- not during Final Chapter
        dv = { MissileDamage = { 25, 60, 95, 130, 165, 200, 235 }, SlowAmount = 20, SlowDuration = 1, TimeToAfterburners = 1.35, MissileLifetime = 1.85, StartingSpeed = 650, AfterburnerSpeed = 950, InitialTimeDelay = 0.2, MissileStartingOffset = 75, EmpoweredSlowAmount = { 47, 50, 53, 56, 59, 62, 65 }, EmpoweredSlowDuration = 2, EmpoweredMissileDamage = { 25, 80, 135, 190, 245, 300, 355 }, OnHitBase = { 8, 10, 12, 14, 16, 18, 20 }, AllyCritChanceMaxAmp = 0.75, BuffDuration = 5, APRatio = 0.2, EmpoweredAPRatio = 0.3 },
        calc = {
            TotalMissileDamage = function(T, v, c) return v("MissileDamage") + v("APRatio") * T.ap() end,
            TotalMissileDamageEmpowered = function(T, v, c) return v("EmpoweredMissileDamage") + v("EmpoweredAPRatio") * T.ap() end,
            OnHitDamageCalc = function(T, v, c) return 0.05 * T.ap() + v("OnHitBase") end,
        },
        fire = function(T, ctx) YM.projectile(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- You and Me! on herself: Attached in her Book (untargetable, can't move or attack); recast hops off (YM.attach)
    W = {
        name = "You and Me!", spell = "YuumiW",
        kind = "custom",
        cd = 0, cost = 0,   -- AttachCooldown starts when she hops off (YM.detach)
        cast = 0.25, anim = "yuumi_spell2_attach_in", range = 700,
        snd = { cast = "sfx_Yuumi_YuumiW_cast_start", hit = false },
        vo = "vo_Yuumi_YuumiWCast_cast3DGeneral", voChance = 0.3,
        dv = { DashSpeed = { 1250, 1300, 1350, 1400, 1450, 1500, 1550 }, CastForgivenessRange = 200, CastRange = 700, MaxBonusHealShieldPower = 0.15, BaseHealthOnHit = { 2, 3, 4, 5, 6, 7, 8 }, HealAndShieldPower = { 0.03, 0.04, 0.05, 0.06, 0.07, 0.08, 0.09 }, MinBonusHealShieldPower = 0.05 },
        calc = {
            AttachCooldown = function(T, v, c) return T.breakpoints(10, 0, { { 6, 0, -5 }, { 11, 0, -5 } }) end,
            CCAttachLockout = function(T, v, c) return 5 end,
            HealthOnHit = function(T, v, c) return v("BaseHealthOnHit") + 0.03 * T.ap() end,
        },
        fire = function(T, ctx) YM.attach(T, ctx) end,
        recast = function(T, rc, player, aim) return YM.detach(T, player, aim) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Zoomies: shield, attack speed, move speed while the shield holds; mana too when Attached (YM.zoomies)
    E = {
        name = "Zoomies", spell = "YuumiE",
        kind = "custom",
        cd = 10, cost = { 80, 90, 100, 110, 120, 130 }, anim = "yuumi_spell3_detached",
        vfx = { cast = "Yuumi_E_Heal" },
        snd = { cast = "sfx_Yuumi_YuumiE_cast", hit = false },
        vo = "vo_Yuumi_YuumiE_cast3D", voChance = 0.3,
        dv = { MSDuration = 3, MSAmount = 20, AttackSpeedAmount = { 22.5, 25, 27.5, 30, 32.5, 35, 37.5 }, BaseShielding = { 40, 65, 90, 115, 140, 165, 190 }, ManaRestore = { 16, 20, 24, 28, 32, 36, 40 }, MaxManaPercIncrease = 1, APRatio = 0.4 },
        calc = {
            TotalShielding = function(T, v, c) return v("BaseShielding") + v("APRatio") * T.ap() end,
            TotalAttackSpeed = function(T, v, c) return v("AttackSpeedAmount") + 0.08 * T.ap() end,
        },
        fire = function(T, ctx) YM.zoomies(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Final Chapter: five waves over 3.5 s, steered by the cursor if cast while Attached (YM.finalChapter)
    R = {
        name = "Final Chapter", spell = "YuumiR",
        kind = "custom",
        cd = { 120, 120, 110, 100, 100, 100, 100 }, cost = 100, anim = "yuumi_spell4_in", range = 1100,
        snd = { cast = "sfx_Yuumi_YuumiR_OnCast", hit = false },
        vo = "vo_Yuumi_YuumiR_cast3D", voChance = 0.8,
        dv = { UltLength = 1300, BaseMissileDamage = { 25, 75, 125, 175, 225, 275, 325 }, MultiMissileReduction = 0.25, CCDuration = 1.25, UltDuration = 3.5, NumberOfWaves = 5, WavesToRoot = 3, TimeBetweenWaves = 0.75, MissileSlowPercent = -0.4, SpaceBehindWave = 200, BaseHealPerWave = { 10, 30, 50, 70, 90, 110, 130 }, BaseSlow = -0.1, BonusSlowPerWave = -0.1, OvershieldBonusDuration = 1.5, DegreesPerTick = 10 },
        calc = {
            TotalMissileDamage = function(T, v, c) return v("BaseMissileDamage") + 0.25 * T.ap() end,
            TotalSingleTargetDamage = function(T, v, c) return (c("TotalMissileDamage")) * ((1 + ((v("NumberOfWaves") + -1)) * (v("MultiMissileReduction")))) end,
            MultiMissileTotal = function(T, v, c) return (c("TotalMissileDamage")) * (v("MultiMissileReduction")) end,
            TotalHealPerWave = function(T, v, c) return v("BaseHealPerWave") + 0.12 * T.ap() end,
            EnhancedHealPerWave = function(T, v, c) return (c("TotalHealPerWave")) * (c("AllyHealingPerc")) end,
            AllyHealingPerc = function(T, v, c) return T.breakpoints(1.3, 0, { { 7, 0.05, 0 }, { 13, 0, 0 } }) end,
        },
        fire = function(T, ctx) YM.finalChapter(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { pcd = 0, attached = false } end,
        onAutoHit = function(T, player, t) YM.friendship(T, player, t, true) end,
        ignoreHit = function(T) return YM.p(T).attached end,
        noAttack = function(T) return YM.p(T).attached end,
        ghost = function(T) return YM.p(T).r ~= nil end,
        locomotion = function(T, moving)
            if YM.p(T).attached then return "yuumi_spell2_attach_loop", 330 end
        end,
        tick = function(T, player)
            local p = YM.p(T)
            if p.attached then
                T.stopMoving()
                player.Velocity = Vector(0, 0)
            end
            YM.passiveTick(T, player)
            YM.qTick(T, player)
            YM.zoomTick(T)
            YM.rTick(T, player)
        end,
        newRoom = function(T)
            local p = YM.p(T)
            p.q, p.r = nil, nil
        end,
    },
}) D = kit.def
