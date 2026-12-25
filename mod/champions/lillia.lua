-- Lillia. Numbers from ../reference/league/lillia (scripts/champ_info.py lillia), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local LL = {}
LL.W_RANGE = 500                                        -- LilliaW MinimumDistance (the wiki's cast range)
LL.E_RANGE, LL.E_SPEED = 700, 1400                      -- LilliaE castRange / missile speed
LL.E_ROLL_SPEED, LL.E_ROLL_W, LL.E_ROLL_RANGE = 1150, 60, 3000   -- LilliaERollingMissile; it rolls until it hits
LL.E_RADIUS = 175                                       -- half the landing hitbox's 350 width
LL.R_MIS = 0.2                                          -- LilliaR missile travel time
LL.DUST_TICK = 0.5                                      -- Dream Dust: DotTicks (6) over Duration (3 s)

-- Dream-Laden Bough: ability hits apply Dream Dust, DotPercentTotal max Health over Duration s in DotTicks ticks
-- (MonsterDamageCap in all off champions); against champions she heals ChampionHeal a tick
function LL.dust(T, player, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p = T.state().p
    local h = GetPtrHash(e)
    local d = p.dust[h]
    local pv = D.passive
    if d then T.vfxStop(d.fx) end
    p.dust[h] = { e = e, ticks = pv.dv.DotTicks, wait = T.frames(LL.DUST_TICK),
        fx = T.vfx(T.isChampion(e) and "Lillia_P_poison_debuff" or "Lillia_P_poison_debuff_minion", { follow = e, height = T.midHeight(e), track = pv.dv.Duration }) }
end
function LL.dustTick(T, player, d)
    local pv = D.passive
    local frac = T.calc(pv, "DotPercentTotal", 1) / 100 / pv.dv.DotTicks
    local cap = T.calc(pv, "MonsterDamageCap", 1) / pv.dv.DotTicks
    T.maxHpDamage(player, d.e, frac, "magic", cap)
    if T.isChampion(d.e) then T.heal(player, T.calc(pv, "ChampionHeal", 1)) end
end

-- Blooming Blows' passive: each ability that hits adds a Prance stack (PranceDuration s, up to PranceMaxStacks)
function LL.prance(T)
    local p, sp = T.state().p, D.Q
    local r = T.rank("Q")
    if r <= 0 then return end
    p.prance = math.min(sp.dv.PranceMaxStacks, p.prance + 1)
    p.pranceLeft = T.frames(sp.dv.PranceDuration)
    T.buff("Prance", { ms = p.prance * T.calc(sp, "PranceSpeed", r), seconds = sp.dv.PranceDuration })
    T.vfx(p.prance >= sp.dv.PranceMaxStacks and "Lillia_P_Stack_5" or (p.prance >= 3 and "Lillia_P_Stack_3" or "Lillia_P_Stack_1"), { model = true })
    if p.prance >= sp.dv.PranceMaxStacks then
        T.play("sfx_Lilla_LilliaP_OnBuffActivate", 0.7)
        T.vo("vo_Lillia_Spell3DPMax", 0.3)
        if not p.pranceFx then p.pranceFx = T.vfx("Lillia_P_Buff_Dust_Child", { model = true, track = 999 }) end
    end
end
function LL.endPrance(T)
    local p = T.state().p
    if p.pranceFx then
        T.vfxStop(p.pranceFx); p.pranceFx = nil
        T.vfx("Lillia_P_Stack5_Deactivate", { model = true })
    end
    p.prance = 0
end

-- one ability's hits: damage, Dream Dust, and a Prance stack for the cast (once)
function LL.hit(T, player, ctx, e, amt, kind)
    if e.isGrid or not T.validTarget(e) then return false end
    T.damage(player, e, amt, kind or "magic", true)
    LL.dust(T, player, e)
    if not ctx.pranced then ctx.pranced = true; LL.prance(T) end
    return true
end

-- Swirlseed: where it lands, ImpactDamageTotal and a slow in LL.E_RADIUS; with nothing there it rolls on
function LL.seedHit(T, player, ctx, e)
    local sp = D.E
    if not LL.hit(T, player, ctx, e, T.calc(sp, "ImpactDamageTotal", ctx.rank)) then return end
    T.vfx(T.isChampion(e) and "Lillia_E_Hit_Champ" or "Lillia_E_slow", { follow = e, height = T.midHeight(e) })
    if T.validTarget(e) then
        T.slow(e, sp.dv.SlowAmount, sp.dv.SlowDuration)
        T.vfx("Lillia_E_Slow_Trail", { follow = e, track = sp.dv.SlowDuration })
    end
end
function LL.seedLands(T, player, s)
    local sp = D.E
    T.vfx("Lillia_E_Ground_Bounce", { pos = s.at })
    T.play("sfx_Lillia_LilliaE_OnHitLocation", 0.8)
    local any = false
    for _, e in ipairs(T.enemiesNear(s.at, T.lu(LL.E_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then any = true; LL.seedHit(T, player, s.ctx, e) end
    end
    if any then return end
    T.play("sfx_Lillia_LilliaERollingMissile_OnMissileLaunch", 0.8)
    T.launch(s.ctx, { from = s.at, dir = s.ctx.dir, range = LL.E_ROLL_RANGE, speed = LL.E_ROLL_SPEED, width = LL.E_ROLL_W, height = 10, vfx = "Lillia_E_Mis_Ground",
        onArrive = function(T, c, e)
            T.play("sfx_Lillia_LilliaERollingMissile_hit", 0.8)
            LL.seedHit(T, player, s.ctx, e)
        end })
end

-- Lilting Lullaby: everything with Dream Dust is Drowsy (slowed) DrowsyDuration s, then Asleep SleepDuration s;
-- the next damage wakes it for TotalDamage more (hooks.dealing)
function LL.sleep(T, e, rank)
    local p, sp = T.state().p, D.R
    local h = GetPtrHash(e)
    local secs = T.val(sp.dv.SleepDuration, rank)
    T.stun(e, secs)
    p.sleep[h] = { e = e, left = T.frames(secs), rank = rank,
        fx = T.vfx("Lillia_R_Sleep_Buff", { follow = e, height = T.midHeight(e), track = secs }),
        zz = T.vfx("Lillia_R_Overhead_Sleep_Buff", { follow = e, height = T.midHeight(e) * 2, track = secs }) }
    T.play("sfx_Lillia_LilliaRSleep_OnBuffActivate", 0.7)
end
function LL.wake(T, h, s)
    local p = T.state().p
    p.sleep[h] = nil
    T.vfxStop(s.fx); T.vfxStop(s.zz)
    if s.e:Exists() then s.e:ClearEntityFlags(EntityFlag.FLAG_FREEZE) end
    T.play("sfx_Lillia_LilliaRSleep_OnBuffDeactivate", 0.6)
end

local kit = T.define("lillia", {
    base = { hp = 605, hpLvl = 105, regen = 2.5, regenLvl = 0.55, ad = 61, adLvl = 3.1, armor = 24, armorLvl = 4.5, mr = 32, mrLvl = 1.55, ms = 330, range = 325, as = 0.625, asLvl = 0.027, windupOffset = 0 },
    mana = { 410, 50, 2.3, 0.19 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "lillia_idle1", run = "lillia_run2_0", death = "lillia_death", runSpeed = 364,   -- the run clip's own speed (feet) x skin scale
        spawn = "lillia_respawn",   -- played in the recall arrival beam
        len = {
            lillia_attack1 = 1.97, ["lillia_attack1_-180"] = 0.83, lillia_attack1_180 = 0.83, lillia_attack1_run = 0.83,
            ["lillia_attack1_run_-90"] = 0.83, lillia_attack1_run_90 = 0.83, lillia_attack1_short = 1.97, ["lillia_attack1_short_-180"] = 0.83,
            lillia_attack1_short_180 = 0.83, lillia_attack1_short_run = 0.83, ["lillia_attack1_short_run_-90"] = 0.83, lillia_attack1_short_run_90 = 0.83,
            lillia_channel = 1.37, lillia_channel_wndup = 1, lillia_dance_in = 4.2, lillia_dance_loop = 4.93,
            lillia_death = 2.97, lillia_idle1 = 5.83, lillia_idle2 = 4.13, lillia_idle_in = 1.17,
            lillia_idle_in2 = 1.37, lillia_joke_in = 13.53, lillia_joke_loop = 1.37, lillia_laugh_in = 2.9,
            lillia_laugh_loop = 2.4, lillia_recall = 8.7, lillia_respawn = 3.87, ["lillia_run2_-30"] = 0.5,
            ["lillia_run2_-90"] = 0.47, lillia_run2_0 = 0.77, lillia_run2_30 = 0.5, lillia_run2_90 = 0.47,
            lillia_run_homeguard = 0.8, lillia_run_homeguard_in = 0.4, lillia_run_in = 0.6, lillia_run_passive = 2.03,
            ["lillia_run_passive_-180"] = 0.57, ["lillia_run_passive_-90"] = 0.57, lillia_run_passive_180 = 0.57, lillia_run_passive_90 = 0.57,
            lillia_run_passive_full = 2.03, lillia_run_passive_out = 0.97, lillia_run_passive_torun = 0.57, lillia_spell1 = 1.13,
            lillia_spell1_torun = 0.9, lillia_spell2_close = 1.63, lillia_spell2b = 1.63, lillia_spell3 = 1.17,
            ["lillia_spell3_-90"] = 1.17, lillia_spell3_90 = 1.17, lillia_spell3_close = 1.17, ["lillia_spell3_close_-90"] = 1.17,
            lillia_spell3_close_90 = 1.17, lillia_spell3_torun = 0.57, lillia_spell4 = 1.13, lillia_spell4_toidle = 0.63,
            lillia_taunt = 8.03, lillia_turn_0 = 0.43, lillia_turn_l = 0.43, lillia_turn_r = 0.43,
        },
        impact = { lillia_attack1 = 9 },   -- castFrame
    },
    attack = {
        anims = { "lillia_attack1" },
        snd = { "sfx_Lillia_LilliaBasicAttack1" },
        hit = "Lillia_BA_Tar", critHit = "Lillia_BA_Tar",
    },
    greet = "vo_Lillia_FirstEncounter3DGeneral",
    killVo = "vo_Lillia_Kill3DGeneral",
    -- Dream-Laden Bough: LL.dust on ability hits (LilliaP)
    passive = {
        name = "Dream-Laden Bough",
        dv = { Duration = 3, DotDamagePercent = 5, DotTicks = 6, ChampionHealingPercent = 1 },
        calc = {
            DotPercentTotal = function(T, v, c) return v("DotDamagePercent") + 0.0125 * T.ap() end,
            MonsterDamageCap = function(T, v, c) return T.byLevel(70, 180) end,
            ChampionHeal = function(T, v, c) return T.byLevel(1, 15) + 0.05 * T.ap() end,
            ChampionHealTT = function(T, v, c) return (T.byLevel(1, 15) + 0.05 * T.ap()) * v("DotTicks") end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Blooming Blows: TotalDamage in 485 around her, BonusTrueDamage more in the outer ring (past 225). Passive:
    -- Prance (LL.prance)
    Q = {
        name = "Blooming Blows", spell = "LilliaQ",
        kind = "self",
        cd = { 4, 6, 5.5, 5, 4.5, 4, 4 }, cost = 65, cast = 0.25, castMove = 0, anim = "lillia_spell1", radius = 485,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Lillia_LilliaQ_cast3D",
        dv = { MinimumRadius = 225, MaximumRadius = 485, FlatDamageBase = { 25, 35, 45, 55, 65, 75, 85 }, FlatDamageTrue = { 25, 35, 45, 55, 65, 75, 85 }, MinionDamageMod = 1, PranceDuration = 6.5, PranceMaxStacks = 4, PranceFalloffTime = 1, PranceBonusPerStack = { 0.02, 0.03, 0.04, 0.05, 0.06, 0.07, 0.08 }, APRatio = 0.35 },
        calc = {
            TotalDamage = function(T, v, c) return v("FlatDamageBase") + v("APRatio") * T.ap() end,
            PranceSpeed = function(T, v, c) return v("PranceBonusPerStack") + 0.0003 * T.ap() end,
            BonusTrueDamage = function(T, v, c) return v("FlatDamageTrue") + v("APRatio") * T.ap() end,
        },
        pct = { PranceSpeed = true },
        fire = function(T, ctx)
            local player, sp, r = ctx.player, ctx.sp, ctx.rank
            T.play("sfx_Lillia_LilliaQ_OnCast", 0.9)
            T.vfx("Lillia_Q_Ring", { pos = player.Position })
            T.vfx("Lillia_Q_Weapon_Glow", { model = true })
            T.vfx("Lillia_Q_Plants", { pos = player.Position })
            ctx.hits = {}
            local inner, outer = false, false
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.MaximumRadius))) do
                if not e.isGrid and T.validTarget(e) then
                    local far = e.Position:Distance(player.Position) - (e.Size or 0) > T.lu(sp.dv.MinimumRadius)
                    LL.hit(T, player, ctx, e, T.calc(sp, "TotalDamage", r))
                    if far and T.validTarget(e) then
                        T.damage(player, e, T.calc(sp, "BonusTrueDamage", r), "true")
                        T.vfx("Lillia_Q_Tar", { follow = e, height = T.midHeight(e) })
                        outer = true
                    else
                        inner = true
                    end
                end
            end
            if outer then T.play("sfx_Lillia_LilliaQ_Outer_hit", 0.9); T.vfx("Lillia_Q_Heal", { model = true }) end
            if inner then T.play("sfx_Lillia_LilliaQ_Inner_hit", 0.8) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Watch Out! Eep!: she winds up (0.6-0.75 s by distance) and strikes the point (500): FlatDamage in 250,
    -- SweetSpotBonus times that in the 65 middle
    W = {
        name = "Watch Out! Eep!", spell = "LilliaW",
        kind = "custom",
        cd = { 18, 14, 13, 12, 11, 10, 9 }, cost = 50, cast = 0, range = LL.W_RANGE, radius = 250,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Lillia_LilliaW_cast3D",
        dv = { FlatDamageBase = { 60, 80, 100, 120, 140, 160, 180 }, MaximumDistance = 700, MaxSpeed = 500, MinimumDistance = 500, LandingOffset = 150, MaximumCastTime = 0.75, MinimumCastTime = 0.6, MinimumRadius = 250, SweetSpotRadius = 65, SweetSpotBonus = 3, AnimRangeCutoff = 300, MinionDamageMod = 0.5 },
        calc = {
            FlatDamage = function(T, v, c) return v("FlatDamageBase") + 0.35 * T.ap() end,
            FlatDamageSweetSpot = function(T, v, c) return (v("FlatDamageBase") + 0.35 * T.ap()) * v("SweetSpotBonus") end,
        },
        fire = function(T, ctx)
            local player, sp, p = ctx.player, ctx.sp, T.state().p
            local to = ctx.point or T.clamp(player.Position, ctx.aim, LL.W_RANGE)
            local dist = to:Distance(player.Position) / T.lu(1)
            local secs = sp.dv.MinimumCastTime + (sp.dv.MaximumCastTime - sp.dv.MinimumCastTime) * math.min(1, dist / LL.W_RANGE)
            local close = dist < sp.dv.AnimRangeCutoff
            T.play("sfx_Lillia_LilliaW_OnCast", 0.9)
            T.playAction(close and "lillia_spell2_close" or "lillia_spell2b", 1, ctx.dir, false)
            T.vfx(close and "Lillia_W_Weapon_Glow_Short" or "Lillia_W_Weapon_Glow", { model = true, track = secs })
            T.vfx(close and "Lillia_W_trail_Short" or "Lillia_W_trail", { model = true, track = secs })
            T.vfx("Lillia_W_AOE_indicator_Enemy", { pos = to, track = secs })
            p.w = { at = to, ctx = ctx }
            T.channel({ key = "W", seconds = secs, once = true, lock = true, onEnd = function(T)
                local w = p.w
                p.w = nil
                if not w then return end
                T.vfx("Lillia_W_AOE_Explosion", { pos = w.at })
                T.vfx("Lillia_W_Center", { pos = w.at })
                ctx.hits = {}
                local inner, outer = false, false
                for _, e in ipairs(T.enemiesNear(w.at, T.lu(sp.dv.MinimumRadius))) do
                    if not e.isGrid and T.validTarget(e) then
                        local mid = e.Position:Distance(w.at) - (e.Size or 0) <= T.lu(sp.dv.SweetSpotRadius)
                        LL.hit(T, player, ctx, e, T.calc(sp, mid and "FlatDamageSweetSpot" or "FlatDamage", ctx.rank))
                        T.vfx("Lillia_W_tar", { follow = e, height = T.midHeight(e) })
                        if mid then inner = true else outer = true end
                    end
                end
                if inner then T.play("sfx_Lillia_LilliaW_Inner_hit", 0.9) end
                if outer then T.play("sfx_Lillia_LilliaW_Outer_hit", 0.8) end
                if not inner and not outer then T.play("sfx_Lillia_LilliaW_Miss_hit", 0.7) end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Swirlseed: lobbed to the point (700 at 1400); LL.seedLands
    E = {
        name = "Swirlseed", spell = "LilliaE",
        kind = "custom",
        cd = 12, cost = 70, cast = 0.35, anim = "lillia_spell3", range = LL.E_RANGE, radius = LL.E_RADIUS,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Lillia_LilliaE_cast3D",
        dv = { SlowAmount = 0.4, SlowDuration = 3, BounceRange = 25000, ImpactDamage = { 35, 60, 85, 110, 135, 160, 185 }, ImpactRangeCheck = 115, HitboxWidth = 350, HitboxLength = 200, AnimCutoffRange = 350, APRatio = 0.5 },
        calc = {
            ImpactDamageTotal = function(T, v, c) return v("ImpactDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local player, p = ctx.player, T.state().p
            local to = ctx.point or T.clamp(player.Position, ctx.aim, LL.E_RANGE)
            local secs = math.max(0.15, to:Distance(player.Position) / T.lu(LL.E_SPEED))
            T.play("sfx_Lillia_LilliaE_OnCast", 0.9)
            T.vfx("Lillia_E_Cas_Trail", { model = true })
            T.vfx("Lillia_E_Mis", { pos = player.Position, targetPos = to, height = 120, track = secs })
            T.vfx("Lillia_E_End_Indicator", { pos = to, track = secs })
            ctx.hits = {}
            p.seeds[#p.seeds + 1] = { at = to, ctx = ctx, left = math.max(1, T.frames(secs)) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Lilting Lullaby: everything with Dream Dust (League: champions) goes Drowsy, then to sleep (LL.sleep)
    R = {
        name = "Lilting Lullaby", spell = "LilliaR",
        kind = "self",
        cd = { 150, 150, 130, 110, 110, 110, 110 }, cost = 50, cast = 0.4, castMove = 0, anim = "lillia_spell4",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Lillia_LilliaR_cast3D", voChance = 1,
        canCast = function(T) for _ in pairs(T.state().p.dust) do return true end return false end,
        dv = { DrowsyDuration = 1.5, SleepDuration = { 2.25, 2.5, 2.75, 3, 3.25, 3.5, 3.75 }, ImpactDamage = 25, BreakDamageBase = { 50, 100, 150, 200, 250, 300, 350 }, InitialSlow = -0.1 },
        calc = {
            TotalDamage = function(T, v, c) return v("BreakDamageBase") + 0.4 * T.ap() end,
        },
        fire = function(T, ctx)
            local player, sp, p = ctx.player, ctx.sp, T.state().p
            T.play("sfx_Lillia_LilliaR_OnCast", 0.9)
            T.vfx("Lillia_R_Cas", { model = true })
            T.vfx("Lillia_R_Weapon_Glow", { model = true })
            for h, d in pairs(p.dust) do
                local e = d.e
                if T.validTarget(e) then
                    T.vfx("Lillia_R_mis", { pos = player.Position, target = e, targetHeight = T.midHeight(e), height = 100, track = LL.R_MIS })
                    T.vfx("Lillia_R_Tar_Swirl", { follow = e, height = T.midHeight(e), track = sp.dv.DrowsyDuration })
                    T.slow(e, -sp.dv.InitialSlow, sp.dv.DrowsyDuration)
                    p.drowsy[h] = { e = e, left = T.frames(LL.R_MIS + sp.dv.DrowsyDuration), rank = ctx.rank,
                        fx = T.vfx("Lillia_R_Sleep_Timer", { follow = e, height = T.midHeight(e) * 2, track = LL.R_MIS + sp.dv.DrowsyDuration }) }
                end
            end
            T.play("sfx_Lillia_LilliaR_Drowsey_buffactivate", 0.8)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { dust = {}, drowsy = {}, sleep = {}, seeds = {}, prance = 0, pranceLeft = 0 } end,
        attackAnim = function(T, n, player, t)
            local i = n % 3 + 1
            T.vo("vo_Lillia_LilliaBasicAttack" .. i .. "_cast3D", 0.1)
            T.vfx("Lillia_BA_Swipe", { model = true })
            return "lillia_attack1", "sfx_Lillia_LilliaBasicAttack1"
        end,
        locomotion = function(T, moving)
            local p = T.state().p
            if p.prance > 0 and moving then
                return p.prance >= D.Q.dv.PranceMaxStacks and "lillia_run_passive_full" or "lillia_run_passive", 406.5
            end
        end,
        -- Lilting Lullaby: damage wakes a sleeper for TotalDamage more (Dream Dust's ticks don't)
        dealing = function(T, e, dmg, kind)
            local p = T.state().p
            if p.dusting or e.isGrid then return dmg end
            local h = GetPtrHash(e)
            local s = p.sleep[h]
            if not s then return dmg end
            LL.wake(T, h, s)
            T.vfx("Lillia_R_Sleep_Break_Tar", { follow = e, height = T.midHeight(e) })
            return dmg + T.calc(D.R, "TotalDamage", s.rank)
        end,
        tick = function(T, player)
            local p = T.state().p
            for h, d in pairs(p.dust) do
                if not T.validTarget(d.e) then T.vfxStop(d.fx); p.dust[h] = nil
                else
                    d.wait = d.wait - 1
                    if d.wait <= 0 then
                        d.wait = T.frames(LL.DUST_TICK)
                        d.ticks = d.ticks - 1
                        p.dusting = true
                        LL.dustTick(T, player, d)
                        p.dusting = nil
                        if d.ticks <= 0 then T.vfxStop(d.fx); p.dust[h] = nil end
                    end
                end
            end
            if p.prance > 0 then
                p.pranceLeft = p.pranceLeft - 1
                if p.pranceLeft <= 0 then LL.endPrance(T) end
            end
            for i = #p.seeds, 1, -1 do
                local s = p.seeds[i]
                s.left = s.left - 1
                if s.left <= 0 then table.remove(p.seeds, i); LL.seedLands(T, player, s) end
            end
            for h, d in pairs(p.drowsy) do
                d.left = d.left - 1
                if not T.validTarget(d.e) then T.vfxStop(d.fx); p.drowsy[h] = nil
                elseif d.left <= 0 then
                    T.vfxStop(d.fx); p.drowsy[h] = nil
                    LL.sleep(T, d.e, d.rank)
                end
            end
            for h, s in pairs(p.sleep) do
                s.left = s.left - 1
                if s.left <= 0 or not T.validTarget(s.e) then LL.wake(T, h, s) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, d in pairs(p.dust) do T.vfxStop(d.fx) end
            for _, d in pairs(p.drowsy) do T.vfxStop(d.fx) end
            for _, s in pairs(p.sleep) do T.vfxStop(s.fx); T.vfxStop(s.zz) end
            p.dust, p.drowsy, p.sleep, p.seeds, p.w = {}, {}, {}, {}, nil
        end,
    },
}) D = kit.def
