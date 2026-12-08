-- Fiora. Numbers from ../reference/league/fiora (scripts/champ_info.py fiora), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...


local D

local FI = {}
FI.RANGE = 1200                          -- wiki: Vitals on enemies within 1200
FI.WARN, FI.LIFE = 1.75, 13.25           -- wiki: hittable after 1.75 s, then 13.25 s
FI.TIMEOUT_WARN = 1.5                    -- guess: the timing-out look shows for the last 1.5 s
FI.MS_DECAY = 1.85                       -- wiki: the speed decays over 1.85 s
FI.Q_MIN, FI.Q_MAX, FI.Q_STAB = 50, 400, 420   -- wiki: lunge 50 to 400, stab within 420
FI.W_RANGE, FI.W_SPEED, FI.W_WIDTH = 900, 3200, 70   -- wiki (140 edge to edge)
FI.E_RANGE = 25                          -- wiki: +25 range
FI.R_DELAY, FI.ZONE_R, FI.ZONE_TICK = 0.5, 600, 0.25  -- wiki: vitals after 0.5 s; zone 600, heals every 0.25 s
-- the four quadrants as screen directions (Isaac's y points down)
FI.QUAD = { NE = Vector(0.7071, -0.7071), NW = Vector(-0.7071, -0.7071), SE = Vector(0.7071, 0.7071), SW = Vector(-0.7071, 0.7071) }
FI.NAMES = { "NE", "NW", "SE", "SW" }

-- is she striking from the side the vital is on (a 90 degree arc)?
function FI.facing(player, e, q)
    local d = player.Position - e.Position
    if d:Length() < 1 then return true end
    return d:Normalized():Dot(FI.QUAD[q]) >= 0.7071
end

-- a vital pops: true damage, heal, decaying speed
function FI.proc(T, player, e, rVital)
    local pv = D.passive
    T.maxHpDamage(player, e, T.calc(pv, "PassiveDamageTotal", 1), "true")
    T.heal(player, T.calc(pv, "PassiveHealAmount", 1))
    local rr = T.rank("R")
    T.buff("Vital", { ms = rr > 0 and T.val(D.R.dv.PercentMS, rr) or 0.2, seconds = FI.MS_DECAY, decay = true })
    T.vfx("Fiora_Passive_Hit_Tar", { follow = e, height = T.midHeight(e) })
    T.vfx(rVital and "Fiora_R_Hit_Tar" or "Fiora_Passive_Heal", { model = not rVital, follow = rVital and e or nil, height = rVital and T.midHeight(e) or nil })
    T.vfx("Fiora_Passive_Speed_Buf", { model = true, track = FI.MS_DECAY })
    T.play(rVital and "sfx_Fiora_FioraRHitSound_OnBuffActivate" or "sfx_Fiora_FioraPassiveHitSound_OnBuffCast", 0.8)
    T.play("sfx_Fiora_FioraPassiveSpeed_OnBuffActivate", 0.5)
end

function FI.clearVital(T)
    local p = T.state().p
    if p.vital then T.vfxStop(p.vital.fx) end
    p.vital = nil
end

-- a new vital on the nearest enemy (champions first), not the Grand Challenge target
function FI.newVital(T, player)
    local p = T.state().p
    local best
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(FI.RANGE))) do
        if not e.isGrid and T.validTarget(e) and not (p.r and p.r.e.Index == e.Index) then
            if not best or (T.isChampion(e) and not T.isChampion(best))
               or (T.isChampion(e) == T.isChampion(best) and e.Position:Distance(player.Position) < best.Position:Distance(player.Position)) then
                best = e
            end
        end
    end
    if not best then return end
    local pick = {}
    for _, n in ipairs(FI.NAMES) do if n ~= p.lastQ then pick[#pick + 1] = n end end
    local q = pick[math.random(#pick)]
    p.lastQ = q
    p.vital = { e = best, q = q, warn = T.frames(FI.WARN), left = T.frames(FI.LIFE),
                fx = T.vfx("Fiora_Passive_" .. q .. "_Warning", { follow = best, height = T.midHeight(best), track = FI.WARN }) }
    T.play("sfx_Fiora_FioraPassiveManager_OnBuffActivate", 0.4)
end

-- any damage she deals to an enemy: does it strike a vital?
function FI.struck(T, player, e)
    if e.isGrid then return end
    local p = T.state().p
    local v = p.vital
    if v and v.warn <= 0 and v.e.Index == e.Index and FI.facing(player, e, v.q) then
        FI.clearVital(T)
        p.nextIn = 1
        FI.proc(T, player, e, false)
    end
    local r = p.r
    if r and r.e.Index == e.Index and r.wait <= 0 then
        for _, q in ipairs(FI.NAMES) do
            local m = r.marks[q]
            if m and FI.facing(player, e, q) then
                T.vfxStop(m)
                r.marks[q] = nil
                r.hit = r.hit + 1
                FI.proc(T, player, e, true)
                if r.hit >= 4 then FI.victory(T, e.Position) end
                break
            end
        end
    end
end

function FI.endR(T)
    local p = T.state().p
    local r = p.r
    if not r then return end
    p.r = nil
    for _, m in pairs(r.marks) do T.vfxStop(m) end
    T.play("sfx_Fiora_FioraRMark_OnBuffDeactivate", 0.5)
end

-- Victory Zone: 5 s of healing for whoever stands in it (her)
function FI.victory(T, pos)
    local p = T.state().p
    local r = p.r
    if not r then return end
    local rank = r.rank
    FI.endR(T)
    p.zone = { pos = pos, rank = rank, left = T.frames(D.R.dv.HealDuration), t = 0,
               fx = T.vfx("Fiora_R_Heal_Zone", { pos = pos, track = D.R.dv.HealDuration }) }
    T.play("sfx_Fiora_FioraRHeal_buffactivate", 0.8)
end

local kit = T.define("fiora", {
    base = { hp = 620, hpLvl = 105, regen = 8.5, regenLvl = 0.55, ad = 66, adLvl = 3.3, armor = 33, armorLvl = 4.7, mr = 32, mrLvl = 2.05, ms = 345, range = 150, as = 0.69, asLvl = 0.032, windupOffset = 0 },
    mana = { 300, 60, 1.6, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "fiora_idle1", run = "fiora_run", death = "fiora_death", runSpeed = 400.4,   -- the run clip's own speed (feet) x skin scale
        len = {
            fiora_attack1 = 2.03, fiora_attack2 = 2.03, fiora_channel = 1.03, fiora_channel_windup = 1.03,
            fiora_crit = 2.03, fiora_dance = 6.9, fiora_death = 4.47, fiora_idle1 = 7.77,
            fiora_idle3 = 6.03, fiora_idlein = 8.73, fiora_joke = 5.6, fiora_laugh = 3.7,
            fiora_run = 1.17, fiora_runwalk = 1.03, fiora_spell1 = 0.43, fiora_spell2 = 0.37,
            fiora_spell2_in = 0.77, fiora_taunt = 4.37,
        },
        impact = { fiora_attack1 = 10, fiora_attack2 = 10, fiora_crit = 10 },   -- castFrame
    },
    attack = {
        anims = { "fiora_attack1", "fiora_attack2" }, crit = "fiora_crit",
        snd = { "sfx_Fiora_FioraBasicAttack", "sfx_Fiora_FioraBasicAttack2" },
        hit = "Fiora_BA1_tar", critHit = "Fiora_BA_Crit_tar",
    },
    greet = "vo_Fiora_Move2DStandard",
    killVo = "vo_Fiora_Laugh3DGeneral",
    -- Duelist's Dance: a Vital on the nearest enemy within 1200 (champions first) on one of four sides; hittable after
    -- 1.75 s, for 13.25 s. Damage from that side pops it: PassiveDamageTotal of max health true, PassiveHealAmount
    -- health, and 20% move speed (Grand Challenge's rank raises it) decaying over 1.85 s. Then a new one.
    passive = {
        name = "Duelist's Dance",
        dv = { PassiveDamageADRatio = 0.0004, PassiveDamageBase = 0.03, MovementSpeedDuration = 2 },
        calc = {
            PassiveHealAmount = function(T, v, c) return T.byLevel(35, 100) end,
            PassiveDamageTotal = function(T, v, c) return v("PassiveDamageBase") + v("PassiveDamageADRatio") * T.bonusAd() end,
            RDamageTotal = function(T, v, c) return (c("PassiveDamageTotal")) * (4) end,
        },
        pct = { PassiveDamageTotal = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Lunge: a dash of 50 to 400 toward the cursor, then a stab at an enemy within 420 of where she lands (a Vital
    -- facing her first, then the Grand Challenge target, then one under 20% health, else the nearest): TotalDamage
    -- physical; a stab halves the cooldown
    Q = {
        name = "Lunge", spell = "FioraQ",
        kind = "line",
        cd = { 13, 13, 11.25, 9.5, 7.75, 6, 6 }, cost = 20, cast = 0, anim = "fiora_spell1", range = FI.Q_MAX, width = 50,
        vfx = { cast = "Fiora_Q_Slash_Cas", hit = "Fiora_Q_Hit_Tar" },
        dv = { Damage = { 60, 70, 80, 90, 100, 110, 120 }, bADRatio = { 0.85, 0.9, 0.95, 1, 1.05, 1.1, 1.15 }, CDRefundPercent = 0.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + v("bADRatio") * T.bonusAd() end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        snd = { cast = "sfx_Fiora_FioraQ_OnCast", mis = false, hit = "sfx_Fiora_FioraQAttack_OnBuffCast" },
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local d = math.max(FI.Q_MIN, math.min(FI.Q_MAX, player.Position:Distance(ctx.aim) / T.lu(1)))
            local speed = math.max(850, math.min(1600, 1100 + 3 * T.bonusMs()))
            T.vfx("Fiora_Q_Dash_Trail_ground", { pos = player.Position, dir = ctx.dir })
            T.play("sfx_Fiora_FioraQ_OnBuffActivate", 0.6)
            T.dash(ctx, player.Position + ctx.dir * T.lu(d), speed, { onEnd = function(T, c, pos)
                local p = T.state().p
                local best, rank = nil, 99
                for _, e in ipairs(T.enemiesNear(pos, T.lu(FI.Q_STAB))) do
                    if not e.isGrid and T.validTarget(e) then
                        local r = 4
                        if p.vital and p.vital.e.Index == e.Index and p.vital.warn <= 0 and FI.facing(player, e, p.vital.q) then r = 1
                        elseif p.r and p.r.e.Index == e.Index then r = 2
                        else
                            local hp, max = T.leagueHp(e)
                            if T.isChampion(e) and max > 0 and hp / max < 0.2 then r = 3 end
                        end
                        if r < rank or (r == rank and e.Position:Distance(pos) < best.Position:Distance(pos)) then best, rank = e, r end
                    end
                end
                if not best then return end
                T.playAction("fiora_spell2", 1.5, T.dirTo(pos, best.Position), true)
                T.hit(c, best)
                T.vo("vo_Fiora_Spell3DQHit", 0.5)
                local st = T.state().s.Q
                st.cd = math.floor(st.cd * (1 - sp.dv.CDRefundPercent))
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Riposte: 0.75 s in place blocking every hit, then a thrust (3200, 140 wide) out to 900 through enemies until the
    -- first champion: StabDamage magic; that champion is slowed 50% for 2 s. (Its stun needs a blocked immobilize,
    -- which nothing in Isaac does to her.)
    W = {
        name = "Riposte", spell = "FioraW",
        kind = "line",
        cd = { 26, 24, 22, 20, 18, 16, 14 }, cost = 50, cast = 0, anim = "fiora_spell2_in", range = FI.W_RANGE, width = FI.W_WIDTH,
        vfx = { cast = "Fiora_W_Cas", hit = "Fiora_W_Hit_Tar" },
        dv = { BaseDamage = { 70, 110, 150, 190, 230, 270, 310 }, ParryDuration = 0.75, CCDuration = 2, MSSlowPercent = -0.5, SmallBlockPercent = 0.03, BigBlockPercent = 0.15, AttackSlowPercent = -0.25 },
        calc = {
            StabDamage = function(T, v, c) return v("BaseDamage") + 1 * T.ap() end,
        },
        dmg = { calc = "StabDamage", type = "magic" },
        snd = { cast = "sfx_Fiora_FioraW_OnCast", mis = false, hit = false },
        vo = "vo_Fiora_FioraW_cast3D",
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            p.parry = true
            local tele = T.vfx("Fiora_W_Telegraph_Blue", { pos = ctx.player.Position, dir = ctx.dir, track = sp.dv.ParryDuration })
            T.channel({ key = "W", seconds = sp.dv.ParryDuration, anim = "fiora_spell2_in", once = true, lock = true, onEnd = function(T, ch, reason)
                p.parry = false
                T.vfxStop(tele)
                local player = ctx.player
                local dir = T.mouse() - player.Position
                dir = dir:Length() > 0.5 and dir:Normalized() or ctx.dir
                ctx.dir, ctx.hits = dir, {}
                T.playAction("fiora_spell2", 1, dir, true)
                T.vo("vo_Fiora_Spell3DW2Cast", 0.5)
                T.play("sfx_Fiora_FioraWMissile_OnMissileLaunch", 0.8)
                local m
                m = T.launch(ctx, { dir = dir, range = sp.range, speed = FI.W_SPEED, width = sp.width, pierce = true, height = 60, vfx = "Fiora_W_Slow_Mis",
                    spec = { dmg = sp.dmg, vfx = sp.vfx, onHit = function(T, c, e)
                        if e.isGrid then return end
                        FI.struck(T, player, e)
                        if T.isChampion(e) then
                            T.slow(e, -sp.dv.MSSlowPercent, sp.dv.CCDuration)
                            T.vfx("Fiora_W_CC_Hit_Tar", { follow = e, height = T.midHeight(e), track = sp.dv.CCDuration })
                            T.play("sfx_Fiora_FioraWSlow_hit", 0.8)
                            m.left = 0
                        else
                            T.vfx("Fiora_W_hit_tar_minions", { follow = e, height = T.midHeight(e) })
                            T.play("sfx_Fiora_FioraWMinionSound_hit", 0.6)
                        end
                    end } })
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bladework: her next two attacks within 3 s get ASPercent attack speed and +25 range; it resets her attack. The
    -- first slows 30% for 1 s; the second strikes for AttackTwoPercentTAD of her damage.
    E = {
        name = "Bladework", spell = "FioraE",
        kind = "self",
        cd = { 11, 11, 10, 9, 8, 7, 7 }, cost = 40, cast = 0,
        dv = { BuffDuration = 3, SlowDuration = 1, SlowPercent = -0.3, ASPercent = { 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1 }, AttackOnePercentTAD = 1, AttackTwoPercentTAD = { 1.5, 1.6, 1.7, 1.8, 1.9, 2, 2.1 } },
        snd = { cast = "sfx_Fiora_FioraE_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local p, sp = T.state().p, ctx.sp
            if p.e then T.vfxStop(p.e.fx) end
            p.e = { n = 0, rank = ctx.rank, left = T.frames(sp.dv.BuffDuration),
                    fx = T.vfx("Fiora_E_Sword_Glow", { model = true, track = sp.dv.BuffDuration }) }
            T.play("sfx_Fiora_FioraE_OnBuffActivate", 0.6)
            T.resetAttack()
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Grand Challenge: all four Vitals on an enemy within 500 for 8 s (after 0.5 s); she keeps the speed while near it.
    -- Popping all four, or the enemy dying after at least one, leaves a 600 Victory Zone for 5 s that heals her
    -- HealPerSecondCalc a second while she stands in it.
    R = {
        name = "Grand Challenge", spell = "FioraR",
        kind = "target",
        cd = { 10, 110, 90, 70, 10, 10, 10 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.25, anim = "fiora_spell1", range = 500,
        dv = { MarkDuration = 8, PassiveAS = { 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8 }, PercentMS = { 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8 }, MSRingRadius = 500, HealDuration = 5, HealPerSecond = { 55, 80, 105, 130, 155, 180, 205 }, HealRingRadius = 600, HealDurationExtension = 1, Ratio = 0.7 },
        calc = {
            HealPerSecondCalc = function(T, v, c) return v("HealPerSecond") + 0.7 * T.bonusAd() end,
            RDamageTotal = function(T, v, c) return T.calc(D.passive, "PassiveDamageTotal", 1) * 4 end,
        },
        pct = { RDamageTotal = true },
        snd = { cast = "sfx_Fiora_FioraRMark_OnBuffActivate", mis = false, hit = false },
        vo = "vo_Fiora_FioraR_cast3D",
        fire = function(T, ctx)
            local e = ctx.target
            if not T.validTarget(e) then return end
            local p = T.state().p
            FI.endR(T)
            if p.vital and p.vital.e.Index == e.Index then FI.clearVital(T); p.nextIn = 1 end
            p.r = { e = e, rank = ctx.rank, left = T.frames(ctx.sp.dv.MarkDuration), wait = T.frames(FI.R_DELAY), hit = 0, marks = {} }
            T.vfx("Fiora_R_ALL_Warning", { follow = e, height = T.midHeight(e), track = FI.R_DELAY })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { nextIn = 1 } end,
        asBonus = function(T)
            local e = T.state().p.e
            return e and T.val(D.E.dv.ASPercent, e.rank) or 0
        end,
        range = function(T, player, r) if T.state().p.e then return r + FI.E_RANGE end end,
        ignoreHit = function(T, player, amount, flags, source)
            local K = T.state()
            if not (K and K.p.parry) then return false end
            T.vfx(amount >= 2 and "Fiora_W_Block_Large" or "Fiora_W_Block_Small", { model = true })
            T.play("sfx_Fiora_FioraWBlockHitSound_OnBuffCast", 0.7)
            return true
        end,
        onAutoHit = function(T, player, t, dealt)
            if t.isGrid then return end
            local p = T.state().p
            local e = p.e
            if e then
                e.n = e.n + 1
                if e.n == 1 then
                    if T.validTarget(t) then T.slow(t, -D.E.dv.SlowPercent, D.E.dv.SlowDuration) end
                    T.vfx("Fiora_E_Hit_tar", { follow = t, height = T.midHeight(t) })
                    T.play("sfx_Fiora_FioraEAttack_OnHit", 0.7)
                    T.vfxStop(e.fx)
                    e.fx = T.vfx("Fiora_E_Sword_Glow_Blue", { model = true, track = e.left / T.FPS })
                    T.play("sfx_Fiora_FioraE2_OnBuffActivate", 0.5)
                else
                    local mult = T.val(D.E.dv.AttackTwoPercentTAD, e.rank)
                    T.damage(player, t, (mult - 1) * T.totalAd(), "physical")
                    T.vfx("Fiora_E_hit_tar_blue", { follow = t, height = T.midHeight(t) })
                    T.vfx("Fiora_BA_Crit_tar", { follow = t, height = T.midHeight(t) })
                    T.play("sfx_Fiora_FioraEAttack2_OnHit", 0.8)
                    T.vfxStop(e.fx)
                    p.e = nil
                    T.recache()
                end
            end
            FI.struck(T, player, t)
        end,
        attackAnim = function(T, n, player, t)
            local e = T.state().p.e
            if e then return e.n == 0 and "fiora_attack1" or "fiora_crit", e.n == 0 and "sfx_Fiora_FioraBasicAttack" or "sfx_Fiora_FioraCritAttack" end
        end,
        onSpellHit = function(T, ctx, e) if ctx.key ~= "W" then FI.struck(T, ctx.player, e) end end,
        onKill = function(T, player, npc)
            local p = T.state().p
            if p.r and p.r.e.Index == npc.Index and p.r.hit > 0 then FI.victory(T, npc.Position) end
        end,
        tick = function(T, player)
            local p = T.state().p
            -- the vital
            local v = p.vital
            if v then
                if not T.validTarget(v.e) or v.e.Position:Distance(player.Position) > T.lu(FI.RANGE) * 1.5 then
                    FI.clearVital(T); p.nextIn = 1
                elseif v.warn > 0 then
                    v.warn = v.warn - 1
                    if v.warn <= 0 then
                        T.vfxStop(v.fx)
                        v.fx = T.vfx("Fiora_Passive_" .. v.q, { follow = v.e, height = T.midHeight(v.e), track = FI.LIFE })
                        T.play("sfx_Fiora_FioraPassiveReadySound_OnBuffActivate", 0.4)
                    end
                else
                    v.left = v.left - 1
                    if v.left == T.frames(FI.TIMEOUT_WARN) then
                        T.vfxStop(v.fx)
                        v.fx = T.vfx("Fiora_Passive_" .. v.q .. "_Timeout", { follow = v.e, height = T.midHeight(v.e), track = FI.TIMEOUT_WARN })
                    end
                    if v.left <= 0 then FI.clearVital(T); p.nextIn = 1 end
                end
            elseif p.nextIn > 0 then
                p.nextIn = p.nextIn - 1
                if p.nextIn <= 0 then
                    FI.newVital(T, player)
                    if not p.vital then p.nextIn = 15 end
                end
            end
            -- Bladework's window
            if p.e then
                p.e.left = p.e.left - 1
                if p.e.left <= 0 then T.vfxStop(p.e.fx); p.e = nil; T.recache() end
            end
            -- Grand Challenge
            local r = p.r
            if r then
                r.left = r.left - 1
                if not T.validTarget(r.e) then
                    if r.hit > 0 and r.e:IsDead() then FI.victory(T, r.e.Position) else FI.endR(T) end
                elseif r.wait > 0 then
                    r.wait = r.wait - 1
                    if r.wait <= 0 then
                        for _, q in ipairs(FI.NAMES) do
                            r.marks[q] = T.vfx("Fiora_R_Mark_" .. q .. "_FioraOnly", { follow = r.e, height = T.midHeight(r.e), track = r.left / T.FPS })
                        end
                    end
                elseif r.left <= 0 then FI.endR(T) end
            end
            local z = p.zone
            if z then
                z.left = z.left - 1
                z.t = z.t + 1
                if z.t >= T.frames(FI.ZONE_TICK) then
                    z.t = 0
                    if player.Position:Distance(z.pos) <= T.lu(FI.ZONE_R) then
                        T.heal(player, T.calc(D.R, "HealPerSecondCalc", z.rank) * FI.ZONE_TICK)
                        T.vfx("Fiora_R_Heal_Tar", { model = true })
                    end
                end
                if z.left <= 0 then T.vfxStop(z.fx); p.zone = nil end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            FI.clearVital(T)
            FI.endR(T)
            if p.zone then T.vfxStop(p.zone.fx); p.zone = nil end
            p.nextIn = 1
        end,
    },
}) D = kit.def
