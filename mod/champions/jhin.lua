-- Jhin. Numbers from ../reference/league/jhin (scripts/champ_info.py jhin), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local JH = {}
JH.CRIT_CUT = 0.75                                       -- Whisper's crits deal 25% less (CritReductionPercent)
JH.MONSTER_CAP = 800                                     -- wiki: the 4th shot's missing-health damage caps at 800 off champions
JH.Q_BOUNCE_SPEED = 1300                                 -- JhinQMisBounce: 600 accelerating to 2000
JH.W_RANGE = 2520                                        -- wiki: Deadly Flourish's range
JH.E_SPEED = 1600                                        -- JhinETrap missile
JH.E_LIFE = 180                                          -- TrapDuration: 3 minutes
JH.R_RANGE, JH.R_WIDTH, JH.R_SPEED, JH.R_CONE = 3500, 80, 5000, 60   -- JhinRShotMis; wiki: 60 degree cone
JH.R_CHANNEL = 10                                        -- wiki: channels up to 10 s

-- Caught Out: enemies Jhin hurts (or that set off a trap) are marked for SpottingDuration seconds
function JH.mark(T, e)
    if e.isGrid then return end
    local p = T.state().p
    local h = GetPtrHash(e)
    if not p.marks[h] or p.marks[h] < T.frame() then
        T.vfx("Jhin_E_passive_mark", { follow = e, height = T.midHeight(e) * 2, track = D.W.dv.SpottingDuration })
    end
    p.marks[h] = T.frame() + T.frames(D.W.dv.SpottingDuration)
end
function JH.marked(T, e) local m = T.state().p.marks[GetPtrHash(e)]; return m ~= nil and m >= T.frame() end

-- Every Moment Matters' speed burst (crits, Deadly Flourish roots)
function JH.haste(T)
    local pv = D.passive.dv
    T.buff("JhinHaste", { ms = T.calc(D.passive, "CritMoveSpeedPercent", 1), seconds = pv.HasteDuration })
    T.vfx("Jhin_P_Speedbuff", { model = true, track = pv.HasteDuration })
    T.play("sfx_Jhin_JhinPassiveHaste_OnBuffActivate", 0.6)
    T.recache()
end

-- Whisper's reload: 2.5 s once the 4 rounds are spent (no attacks meanwhile)
function JH.reload(T)
    local p = T.state().p
    if p.reload > 0 then return end
    p.reload = T.frames(D.passive.dv.ReloadTime)
    T.vfxStop(p.readyFx); p.readyFx = nil
    T.play("sfx_Jhin_JhinPassiveReload_cast", 0.7)
    T.playAction("jhin_reload", 1, nil, true)
end
function JH.refill(T)
    local p = T.state().p
    p.ammo, p.reload = D.passive.dv.MaxAmmo, 0
    T.play("sfx_Jhin_JhinPassiveReload_cast_recoil", 0.6)
end

-- Dancing Grenade: hits, then flies to the nearest enemy within 450 it hasn't hit (4 hits at most); each enemy it hit
-- that has died since makes the next hits 35% stronger
function JH.qHit(T, ctx, e, n)
    local sp, player = ctx.sp, ctx.player
    local dead = 0
    for _, h in ipairs(ctx.qHit) do if not h:Exists() or h:IsDead() then dead = dead + 1 end end
    if dead > ctx.qDead then
        ctx.qDead = dead
        T.vfx("Jhin_Q_Kill_bounce_0" .. math.min(3, dead), { follow = e, height = T.midHeight(e) })
    end
    local last = n >= 1 + sp.dv.NumberOfBounces
    T.damage(player, e, T.calc(sp, "TotalDamage", ctx.rank) * (1 + sp.dv.PercentAmpOnKill * dead), "physical", true)
    T.vfx(n == 1 and "Jhin_Q_hit_tar" or "Jhin_Q_bounce_tar", { follow = e, height = T.midHeight(e) })
    T.play(last and "sfx_Jhin_JhinQMisBounce_hit_lastbounce" or (n == 1 and "sfx_Jhin_JhinQ_OnHit" or "sfx_Jhin_JhinQMisBounce_OnHit"), 0.8)
    ctx.qHit[#ctx.qHit + 1] = e
    ctx.hits[GetPtrHash(e)] = true
    if last then return end
    local best, bd
    for _, o in ipairs(T.enemiesNear(e.Position, T.lu(sp.dv.BounceRange))) do
        if not o.isGrid and T.validTarget(o) and not ctx.hits[GetPtrHash(o)] then
            local d = o.Position:Distance(e.Position)
            if not bd or d < bd then best, bd = o, d end
        end
    end
    if not best then return end
    T.play("sfx_Jhin_JhinQMisBounce_OnMissileLaunch", 0.6)
    ctx.from = e.Position
    T.launch(ctx, { from = e.Position, target = best, speed = JH.Q_BOUNCE_SPEED, vfx = "Jhin_Q_bounce_mis", height = 60,
        onArrive = function(T, c, t) JH.qHit(T, c, t, n + 1) end })
end

-- Lotus Trap: armed after TrapArmTime, an enemy within 160 sets it blooming: those near it are slowed (and marked),
-- and 2 s later it bursts within 260 for TotalDamage (65% off champions); killOn: a free one that blooms at once
function JH.trap(T, pos, rank, killOn)
    local p, dv = T.state().p, D.E.dv
    local tr = { pos = pos, rank = rank, arm = killOn and 0 or T.frames(dv.TrapArmTime), left = T.frames(JH.E_LIFE), bloom = nil, kill = killOn }
    tr.fx = T.vfx("Jhin_E_Trap_Idle", { pos = pos, track = JH.E_LIFE })
    if not killOn then T.play("sfx_Jhin_JhinETrap_OnBuffActivate", 0.6) end
    p.traps[#p.traps + 1] = tr
    if killOn then JH.bloom(T, tr) end
end
function JH.bloom(T, tr)
    local dv = D.E.dv
    tr.bloom = T.frames(dv.TrapDetonationTime)
    T.vfxStop(tr.fx)
    T.vfx(tr.kill and "Jhin_E_Trap_activate_OnKill" or "Jhin_E_Trap_activate", { pos = tr.pos, track = dv.TrapDetonationTime })
    T.vfx("Jhin_E_Trap_indicator", { pos = tr.pos, track = dv.TrapDetonationTime })
    T.play(tr.kill and "sfx_Jhin_JhinETrapSlow_buffcast_triggerondeath" or "sfx_Jhin_JhinETrapSlow_buffcast_trigger", 0.8)
end
function JH.tickTraps(T, player)
    local p, dv = T.state().p, D.E.dv
    for i = #p.traps, 1, -1 do
        local tr = p.traps[i]
        local done = false
        if tr.bloom then
            tr.bloom = tr.bloom - 1
            if tr.bloom % 10 == 0 then
                for _, e in ipairs(T.enemiesNear(tr.pos, T.lu(dv.TrapAoERadius))) do
                    if not e.isGrid and T.validTarget(e) then T.slow(e, dv.TrapSlowAmount, 0.4); JH.mark(T, e) end
                end
            end
            if tr.bloom <= 0 then
                done = true
                T.vfx(tr.kill and "Jhin_E_Trap_explosion_OnKill" or "Jhin_E_Trap_explosion", { pos = tr.pos })
                T.play(tr.kill and "sfx_Jhin_JhinETrapSlow_buffdeactivate_explodeondeath" or "sfx_Jhin_JhinETrapSlow_buffdeactivate_explode", 0.9)
                local dmg = T.calc(D.E, "TotalDamage", tr.rank)
                for _, e in ipairs(T.enemiesNear(tr.pos, T.lu(dv.TrapAoERadius))) do
                    if not e.isGrid and T.validTarget(e) then
                        T.damage(player, e, dmg * (T.isChampion(e) and 1 or dv.ReducedDamagePercent), "magic", true)
                        T.vfx("Jhin_E_Trap_hit_tar", { follow = e, height = T.midHeight(e) })
                    end
                end
            end
        else
            if tr.arm > 0 then tr.arm = tr.arm - 1
            else
                for _, e in ipairs(T.enemiesNear(tr.pos, T.lu(dv.TrapTriggerRadius))) do
                    if not e.isGrid and T.validTarget(e) then
                        T.vfx("Jhin_E_Trap_Activate_enemy", { follow = e, height = T.midHeight(e) })
                        JH.bloom(T, tr); break
                    end
                end
            end
            tr.left = tr.left - 1
            if tr.left <= 0 and not tr.bloom then done = true; T.vfxStop(tr.fx) end
        end
        if done then table.remove(p.traps, i) end
    end
end

-- Curtain Call's shots: within 60 degrees of where he set up, first enemy in line (champions first): DamageCalc,
-- up to 4x on a target with no health left (PercentMissingAmp), the 4th a crit (FourthShotMultiplier + crit damage)
function JH.rShot(T, player, aim)
    local p = T.state().p
    local r = p.r
    local sp = D.R
    r.shots = r.shots + 1
    r.ready = T.frame() + T.frames(sp.dv.MInimumDelayBetweenShots)
    local dir = T.dirTo(player.Position, aim)
    local a = math.atan(dir.Y, dir.X) - math.atan(r.dir.Y, r.dir.X)
    a = (a + math.pi) % (2 * math.pi) - math.pi
    local half = math.rad(JH.R_CONE / 2)
    if math.abs(a) > half then
        local b = math.atan(r.dir.Y, r.dir.X) + (a > 0 and half or -half)
        dir = Vector(math.cos(b), math.sin(b))
    end
    local big = r.shots >= 4
    local ctx = { key = "R", sp = sp, rank = r.rank, player = player, dir = dir, hits = {} }
    T.play("sfx_Jhin_JhinRShot_OnCast", 0.8)
    T.play(big and "sfx_Jhin_JhinRShotMis4_OnMissileLaunch" or "sfx_Jhin_JhinRShotMis_OnMissileLaunch", 1)
    T.playKnown(big and "sfx_Jhin_JhinRShotMis4_OnMissileCast" or "sfx_Jhin_JhinRShotMis_OnMissileCast", 0.6)
    local ch = T.state().channel
    if ch then ch.anim, ch.t, ch.shotLeft = "jhin_spell4_shooting1", 0, T.frames(1) end
    T.launch(ctx, { dir = dir, range = JH.R_RANGE, speed = JH.R_SPEED, width = JH.R_WIDTH, vfx = big and "Jhin_R_Big_mis" or "Jhin_R_small_mis", height = 70,
        onArrive = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            local cur, mx = T.leagueHp(e)
            local missing = mx > 0 and math.max(0, 1 - cur / mx) or 0
            local mult = (1 + sp.dv.PercentMissingAmp * missing) * (big and (sp.dv.FourthShotMultiplier + T.critDamage() - 0.75) or 1)
            T.damage(player, e, T.calc(sp, "DamageCalc", c.rank) * mult, "physical", true)
            T.slow(e, sp.dv.SlowPercent, sp.dv.SlowDuration)
            T.vfx(big and "Jhin_R_big_hit_tar" or "Jhin_R_small_hit_tar", { follow = e, height = T.midHeight(e) })
            local champ = T.isChampion(e)
            T.play((big and "sfx_Jhin_JhinRShotMis4_" or "sfx_Jhin_JhinRShotMis_") .. (champ and "hit_champ" or "hit_minion"), 1)
        end })
    if big then T.endChannel("done") end
end

local kit = T.define("jhin", {
    base = { hp = 655, hpLvl = 107, regen = 3.75, regenLvl = 0.55, ad = 61, adLvl = 4.4, armor = 24, armorLvl = 4.7, mr = 33, mrLvl = 1.1, ms = 330, range = 550, as = 0.625, asLvl = 0.03, windupOffset = 0 },   -- asLvl: Whisper's PercentAttackSpeedPerLevel,
    mana = { 300, 50, 1.2, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "jhin_idle01", run = "jhin_walkrun", death = "jhin_death", runSpeed = 264,   -- the run clip's own speed (feet) x skin scale
        spawn = "jhin_respawn",   -- played in the recall arrival beam
        len = {
            deadeye_idle01_variant = 11.33, jhin_attack1 = 2.6, jhin_attack2 = 2.63, jhin_attack3 = 2.93,
            jhin_attack4 = 2.9, jhin_attack5 = 2.53, jhin_channel = 0.93, jhin_channel_windup = 1.33,
            jhin_dance_in = 0.5, jhin_dance_loop = 5.83, jhin_death = 5.1, jhin_idle01 = 7.97,
            jhin_idle01_variant = 3.57, jhin_idlein = 1.23, jhin_joke = 11.33, jhin_laugh = 8.77,
            jhin_recall = 9.03, jhin_reload = 2.53, jhin_reload_recoil = 2.53, jhin_respawn = 4.07,
            jhin_run01 = 1.07, jhin_run_haste = 1.37, jhin_run_injured = 1.3, jhin_spell1 = 2.1,
            jhin_spell1_to_run = 0.57, jhin_spell2 = 2.33, jhin_spell2_to_run = 0.63, jhin_spell3 = 1.3,
            jhin_spell4_deploy = 1.33, jhin_spell4_idle = 2.03, jhin_spell4_shooting1 = 1.03, jhin_spell4_to_run = 0.67,
            jhin_taunt = 5.6, jhin_testpose = 1.03, jhin_walkrun = 8.13, jhin_walkrun_aggro = 0.93,
        },
        impact = { jhin_attack1 = 7, jhin_attack2 = 7, jhin_attack5 = 7, jhin_attack3 = 7, jhin_attack4 = 7 },   -- castFrame
    },
    attack = {
        anims = { "jhin_attack1", "jhin_attack2", "jhin_attack5" }, crit = "jhin_attack3",
        snd = { "sfx_Jhin_JhinBasicAttack", "sfx_Jhin_JhinBasicAttack2", "sfx_Jhin_JhinBasicAttack3" },
        missile = { vfx = "Jhin_BA_Mis_01", speed = 2600 },
        hit = "Jhin_BA_Hit_tar_01", critHit = "Jhin_BA_Crit_Hit_tar",
    },
    greet = "vo_Jhin_Move2DFirst",
    killVo = "vo_Jhin_Laugh3DGeneral",
    -- Whisper: a fixed 0.625 attack speed (+3% a level; bonus attack speed turns into AD), four rounds then a 2.5 s
    -- reload (or a full one after 8 s without shooting); the 4th always crits and adds FourthShotExecutePercent of
    -- the target's missing health (800 at most off champions); crits deal 25% less but give a 2 s burst of speed
    passive = {
        name = "Whisper",
        dv = { MaxAmmo = 4, ReloadTime = 2.5, HasteDuration = 2, OutOfCombatTimeBeforeReload = 8, FourthShotDamageMult = 1.5, CritReductionPercent = 0.25, BaseAttackSpeed = 0.625, PercentAttackSpeedPerLevel = 0.03, CritMoveSpeedPercentASRatio = 0.44 },
        calc = {
            FourthShotExecutePercent = function(T, v, c) return T.breakpoints(0.15, 0, { { 6, 0, 0.05 }, { 11, 0, 0.05 } }) end,
            TotalADPercent = function(T, v, c) return T.breakpoints(0.04, 0.01, { { 10, 0.02, 0 }, { 12, 0.04, 0 } }) + 0.35 * T.crit() + 0.3 * T.bonusAs() end,
            CritMoveSpeedPercent = function(T, v, c) return 0.14 + v("CritMoveSpeedPercentASRatio") * T.bonusAs() end,
        },
        pct = { FourthShotExecutePercent = true, TotalADPercent = true, CritMoveSpeedPercent = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Dancing Grenade: at an enemy within 550 (1800), then up to 3 bounces to the nearest enemy within 450 not yet hit
    Q = {
        name = "Dancing Grenade", spell = "JhinQ",
        kind = "target",
        cd = { 7.5, 7, 6.5, 6, 5.5, 5, 5 }, cost = { 40, 45, 50, 55, 60, 65 }, cast = 0.25, anim = "jhin_spell3", range = 550,
        snd = { mis = false, hit = false },
        vo = "vo_Jhin_JhinQ_cast3D",
        dv = { BaseDamage = { 19, 44, 69, 94, 119, 144, 169 }, ADRatio = { 0.365, 0.44, 0.515, 0.59, 0.665, 0.74, 0.815 }, PercentAmpOnKill = 0.35, NumberOfBounces = 3, BounceRange = 450 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.totalAd() + 0.6 * T.ap() end,
            TooltipMaxTargetsHit = function(T, v, c) return 1 + v("NumberOfBounces") end,
        },
        fire = function(T, ctx)
            local e = ctx.target
            if not (e and T.validTarget(e)) then return end
            ctx.hits, ctx.qHit, ctx.qDead = {}, {}, 0
            T.play("sfx_Jhin_JhinQ_OnMissileLaunch", 0.8)
            T.playKnown("sfx_Jhin_JhinQ_OnMissileCast", 0.6)
            T.launch(ctx, { target = e, speed = 1800, vfx = "Jhin_Q_mis", height = 70,
                onArrive = function(T, c, t) JH.qHit(T, c, t, 1) end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Deadly Flourish: after 0.75 s a shot 2520 long (40 wide) that stops on the first champion and goes through the
    -- rest (MinionMod of the damage); an enemy he has Caught Out is rooted and he gets the crit speed burst
    W = {
        name = "Deadly Flourish", spell = "JhinW",
        kind = "line",
        cd = 12, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.75, anim = "jhin_spell2", range = JH.W_RANGE, width = 40,
        vfx = { cast = "Jhin_W_cas" },
        snd = { mis = false, hit = false },
        vo = "vo_Jhin_JhinW_cast3D",
        dv = { BaseDamage = { 35, 70, 105, 140, 175, 210, 245 }, RootDuration = { 1, 1.25, 1.5, 1.75, 2, 2.25, 2.5 }, MinionMod = 0.75, SpottingDuration = 4 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.5 * T.totalAd() end,
        },
        fire = function(T, ctx)
            local sp, player, dir = ctx.sp, ctx.player, ctx.dir
            local len = T.lu(JH.W_RANGE)
            local stop
            local list = {}
            for _, e in ipairs(T.inLine(player.Position, dir, len, T.lu(sp.width))) do
                if not e.isGrid and T.validTarget(e) then list[#list + 1] = e end
            end
            table.sort(list, function(a, b) return (a.Position - player.Position):Dot(dir) < (b.Position - player.Position):Dot(dir) end)
            for _, e in ipairs(list) do if T.isChampion(e) then stop = e; break end end
            local reach = stop and (stop.Position - player.Position):Dot(dir) or len
            T.play("sfx_Jhin_JhinW_misslelaunch", 1)
            T.vfx("Jhin_W_beam", { pos = player.Position, dir = dir, targetPos = player.Position + dir * reach })
            local dmg = T.calc(sp, "TotalDamage", ctx.rank)
            for _, e in ipairs(list) do
                if (e.Position - player.Position):Dot(dir) > reach + 1 then break end
                local champ = e == stop
                local caught = JH.marked(T, e)
                T.damage(player, e, dmg * (champ and 1 or sp.dv.MinionMod), "physical", true)
                T.vfx(champ and "Jhin_W_hit_tar" or "Jhin_W_minion_tar", { follow = e, height = T.midHeight(e) })
                T.play(champ and "sfx_Jhin_JhinW_champ_hit" or "sfx_Jhin_JhinW_minion_hit", 0.8)
                if caught then
                    T.root(e, T.val(sp.dv.RootDuration, ctx.rank))
                    T.vfx("Jhin_E_Root_Tar", { follow = e, track = T.val(sp.dv.RootDuration, ctx.rank) })
                    JH.haste(T)
                end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Captive Audience: 2 charges; a Lotus Trap thrown within 750 (JH.trap); champions he kills leave one that blooms
    E = {
        name = "Captive Audience", spell = "JhinE",
        kind = "circle",
        cd = 2, cost = 30, cast = 0.25, anim = "jhin_spell1", range = 750, radius = 260,
        charges = 2, chargeCd = "AmmoRechargeRateTooltip",
        snd = { mis = false, hit = false },
        dv = { AmmoRechargeRateBaseTooltip = { 26.5, 24, 21.5, 19, 16.5, 14, 11.5 }, TrapSlowAmount = 0.35, ReducedDamagePercent = 0.65, BaseDamage = { -40, 20, 80, 140, 200, 260, 320 }, TrapDuration = 3, TrapAoERadius = 260, TrapTriggerRadius = 160, TrapDetonationTime = 2, TrapRevealDuration = 4, TrapArmTime = 0.75, AmmoRechargeTime = { 28, 24, 21.5, 19, 16.5, 14, 13 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 1.2 * T.totalAd() + 1 * T.ap() end,
            AmmoRechargeRateTooltip = function(T, v, c) return v("AmmoRechargeRateBaseTooltip") end,
        },
        fire = function(T, ctx)
            local player, to, rank = ctx.player, ctx.point, ctx.rank
            local dist = math.max(1, to:Distance(player.Position) / T.lu(1))
            T.play("sfx_Jhin_JhinETrap_OnMissileLaunch", 0.7)
            local m = T.launch(ctx, { dir = T.dirTo(player.Position, to), range = dist, speed = JH.E_SPEED, width = 1, vfx = "Jhin_E_Trap_Cas", height = 60, pierce = true, spec = {} })
            m.onEnd = function(T, c, at) JH.trap(T, at, rank) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Curtain Call: after a 1 s set-up he channels up to 10 s; each R press (1 s apart) fires a shot (JH.rShot), the
    -- 4th ends it; moving cancels it
    R = {
        name = "Curtain Call", spell = "JhinR",
        kind = "cone", angle = JH.R_CONE,
        cd = { 120, 120, 105, 90, 0, 0, 0 }, cost = 100, cast = 1, anim = "jhin_spell4_deploy", range = JH.R_RANGE,
        snd = { mis = false, hit = false },
        vo = "vo_Jhin_JhinR_cast3D", voChance = 1,
        dv = { Damage = { 0, 64, 128, 192, 256, 320, 384 }, FourthShotMultiplier = 2, SlowPercent = 0.8, SlowDuration = 0.5, PercentMissingAmp = 3, MInimumDelayBetweenShots = 1, ADRatio = 0.25 },
        calc = {
            DamageCalc = function(T, v, c) return v("Damage") + v("ADRatio") * T.totalAd() end,
            MaxIncreaseCalc = function(T, v, c) return c("DamageCalc") * (1 + v("PercentMissingAmp")) end,
        },
        fire = function(T, ctx)
            local p, player = T.state().p, ctx.player
            T.stopMoving()
            T.play("sfx_Jhin_JhinR_buffcast", 0.7)
            T.vfx("Jhin_R_Petals", { model = true, track = JH.R_CHANNEL })
            p.r = { dir = ctx.dir, rank = ctx.rank, shots = 0, ready = T.frame(), down = true,
                    fx = T.vfx("Jhin_R_ViewCone", { pos = player.Position, dir = ctx.dir, track = JH.R_CHANNEL }) }
            T.channel({ key = "R", seconds = JH.R_CHANNEL, anim = "jhin_spell4_idle", lock = true, face = ctx.dir,
                onTick = function(T, ch)
                    if ch.shotLeft then
                        ch.shotLeft = ch.shotLeft - 1
                        if ch.shotLeft <= 0 then ch.shotLeft, ch.anim, ch.t = nil, "jhin_spell4_idle", 0 end
                    end
                    if T.S.moveTarget then T.endChannel("moved") end
                end,
                onEnd = function(T)
                    local r = T.state().p.r
                    if r then T.vfxStop(r.fx) end
                    T.state().p.r = nil
                    T.playAction("jhin_spell4_to_run", 1, nil, true)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { ammo = 4, reload = 0, idle = 0, marks = {}, traps = {} } end,
        -- the gun's fixed attack speed: only his level adds to it
        asBonus = function(T)
            local g = D.base.asLvl * (T.level() - 1)
            local buffs = T.buffSum("as")
            local items = T.bonusAs() - buffs
            return (1 + g) / (1 + items) - 1 - g - buffs
        end,
        adBonus = function(T, player)
            local p = T.state().p
            if p.inAd then return 0 end
            p.inAd = true
            local total = T.totalAd(player)
            p.inAd = false
            return total * T.calc(D.passive, "TotalADPercent", 1)
        end,
        critBonus = function(T) local K = T.state(); if K and K.p.fourth then return 1 end end,
        noAttack = function(T) local K = T.state(); return K ~= nil and (K.p.reload > 0 or K.p.ammo <= 0) end,
        dealing = function(T, e, dmg, kind, isAuto)
            if not e.isGrid and T.validTarget(e) then JH.mark(T, e) end
            if isAuto and T.state().autoCrit then return dmg * JH.CRIT_CUT end
            return dmg
        end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            if p.ammo == 1 then
                T.vo("vo_Jhin_JhinPassiveAttack_cast3D", 0.4)
                T.play("sfx_Jhin_JhinPassiveAttack_buffactivate", 0.5)
                return "jhin_attack4", "sfx_Jhin_JhinPassiveAttack"
            end
            local i = (4 - p.ammo) % 3 + 1
            T.vo(({ "vo_Jhin_JhinBasicAttack_cast3D", "vo_Jhin_JhinBasicAttack2_cast3D", "vo_Jhin_JhinBasicAttack3_cast3D" })[i], 0.1)
            return D.attack.anims[i], D.attack.snd[i]
        end,
        launchAuto = function(T, player, sw)
            local p, t = T.state().p, sw.target
            if not T.validTarget(t) or p.ammo <= 0 then return end
            local fourth = p.ammo == 1
            p.ammo, p.idle = p.ammo - 1, 0
            local ctx = { key = "A", sp = {}, rank = 0, player = player, dir = T.dirTo(player.Position, t.Position) }
            T.vfx(fourth and "Jhin_BA_Cas_04" or "Jhin_BA_Cas_01", { model = true })
            T.playKnown(sw.snd .. "_OnMissileLaunch", 0.8)
            T.playKnown(sw.snd .. "_OnMissileCast", 0.6)
            if p.ammo == 1 then
                p.readyFx = T.vfx("Jhin_BA_4th_shot_readyhand", { model = true, track = 600 })
                T.vo("vo_Jhin_Spell3DP4Ready", 0.3)
            elseif p.ammo == 0 then JH.reload(T) end
            T.launch(ctx, { target = t, speed = fourth and 3000 or D.attack.missile.speed, height = 70, vfx = fourth and "Jhin_BA_Mis_04" or "Jhin_BA_Mis_01",
                onArrive = function(_, _, e)
                    T.playKnown(sw.snd .. "_OnHit", 0.9)
                    p.fourth = fourth
                    T.autoLands(player, e, false, sw)
                    p.fourth = false
                end })
        end,
        autoHitVfx = function(T, crit) if T.state().p.fourth then return "Jhin_BA_Hit_tar_04" end end,
        onAutoHit = function(T, player, t, dealt, crit)
            local p = T.state().p
            if t.isGrid or not T.validTarget(t) then return end
            if p.fourth then
                T.missingHpDamage(player, t, T.calc(D.passive, "FourthShotExecutePercent", 1), "physical", JH.MONSTER_CAP)
            end
            if crit then JH.haste(T) end
        end,
        onKill = function(T, player, npc)
            if T.isChampion(npc) and T.rank("E") > 0 then JH.trap(T, npc.Position, T.rank("E"), true) end
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.reload > 0 then
                p.reload = p.reload - 1
                if p.reload <= 0 then JH.refill(T) end
            elseif p.ammo < D.passive.dv.MaxAmmo then
                p.idle = p.idle + 1
                if p.idle >= T.frames(D.passive.dv.OutOfCombatTimeBeforeReload) then p.idle = 0; JH.refill(T) end
            end
            if p.ammo ~= 1 and p.readyFx then T.vfxStop(p.readyFx); p.readyFx = nil end
            JH.tickTraps(T, player)
            local r = p.r
            if r then   -- Curtain Call's shots come from R presses while the channel holds the other keys
                local down = Input.IsButtonPressed(T.KEYS.R, player.ControllerIndex)
                if down and not r.down and T.frame() >= r.ready and r.shots < 4 then JH.rShot(T, player, T.mouse()) end
                r.down = down
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, tr in ipairs(p.traps) do T.vfxStop(tr.fx) end
            p.traps, p.marks = {}, {}
        end,
    },
}) D = kit.def
