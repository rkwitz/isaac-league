-- Sett. Numbers from ../reference/league/sett (scripts/champ_info.py sett), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local SE = {}
SE.RIGHT_WINDOW = 2                                      -- wiki: back to a Left Punch after 2 s without the Right
SE.RIGHT_AS, SE.RIGHT_RANGE = 8, 50                      -- wiki: the Right Punch at 8x attack speed, +50 range
SE.Q_RANGE, SE.Q_SEEK = 50, 2000                         -- wiki: Knuckle Down's attacks +50 range; champions within 2000
SE.W_BACK, SE.W_LEN, SE.W_NEAR, SE.W_FAR, SE.W_MID = 25, 720, 150, 310, 35   -- wiki: -25 to 720, widths 300 / 620 / 70 halved
SE.E_LEN, SE.E_HALF, SE.E_REBOUND, SE.E_LOCK = 450, 140, 150, 0.25   -- wiki: 450 each way, 280 wide, end 150 from him, 0.25 s lock
SE.R_SWEET, SE.R_RADIUS = 125, 600                       -- CraterSweetSpotRadius, CraterRadius

-- Grit: damage taken (after armour) is stored up to StoredHealth of his max health; each piece decays by
-- ResourceDecayRate of itself a second once AdrenalineStorageWindow seconds have passed
function SE.grit(T)
    local n = 0
    for _, g in ipairs(T.state().p.grit) do n = n + g.amt end
    return n
end
function SE.maxGrit(T) return D.W.dv.StoredHealth * T.maxHp() end
function SE.tickGrit(T)
    local p, dv = T.state().p, D.W.dv
    local wait = T.frames(dv.AdrenalineStorageWindow)
    for i = #p.grit, 1, -1 do
        local g = p.grit[i]
        g.age = g.age + 1
        if g.age > wait then g.amt = g.amt - g.orig * dv.ResourceDecayRate / T.FPS end
        if g.amt <= 0 then table.remove(p.grit, i) end
    end
    local full = #p.grit > 0 and SE.grit(T) >= SE.maxGrit(T) * 0.99
    if full and not p.fullFx then
        p.fullFx = { T.vfx("{cda2764c}", { model = true, track = 600 }), T.vfx("{7bcda55a}", { model = true, track = 600 }) }
    elseif not full and p.fullFx then
        T.vfxStop(p.fullFx[1]); T.vfxStop(p.fullFx[2]); p.fullFx = nil
    end
end

-- Pit Grit's regeneration: {7733e08c} (0.03 at level 1, 0.10 at 6, 0.20 at 11, 0.40 at 16) health a second per 1%
-- of his health missing
function SE.regen(T, player)
    local mx = T.maxHp(player)
    if mx <= 0 or T.H.hp <= 0 then return end
    local missing = math.max(0, 1 - T.H.hp / mx)
    local per = 0.01 * T.breakpoints(3, 0, { { 6, 0, 7 }, { 11, 0, 10 }, { 16, 0, 20 } })
    T.H.hp = math.min(mx, T.H.hp + per * missing * 100 / T.FPS)
    local p = T.state().p
    if missing >= 0.5 and not p.regenFx then p.regenFx = T.vfx("Sett_P_Buf_Regen", { model = true, track = 600 })
    elseif missing < 0.5 and p.regenFx then T.vfxStop(p.regenFx); p.regenFx = nil; T.vfx("{6875aa0e}", { model = true }) end
end

-- Haymaker's area: a trapezoid (300 wide at him, 620 at 720 out) inside a 720 circle; the 70-wide middle line takes
-- true damage
function SE.wArea(T, from, dir, e)
    local d = e.Position - from
    local along = d:Dot(dir)
    local perp = math.abs(d.X * -dir.Y + d.Y * dir.X)
    local r = e.Size or 10
    if along < -T.lu(SE.W_BACK) - r or along > T.lu(SE.W_LEN) + r then return nil end
    if d:Length() > T.lu(SE.W_LEN) + r then return nil end
    local f = math.max(0, math.min(1, along / T.lu(SE.W_LEN)))
    if perp > T.lu(SE.W_NEAR + (SE.W_FAR - SE.W_NEAR) * f) + r then return nil end
    return perp <= T.lu(SE.W_MID) + r and "center" or "edge"
end

-- The Show Stopper's slam: DamageCalc (plus MaxHealthDamage of the grabbed enemy's bonus health: Isaac's monsters
-- have none) within 600, falling to half at the edge past the 125 sweet spot; the grabbed enemy takes it all
function SE.slam(T, ctx, pos, grabbed)
    local sp, player = D.R, ctx.player
    T.playAction("sett_spell4_powerbomb", 1, ctx.dir, true)
    T.vfx("Sett_R_AoE", { pos = pos })
    T.vfx("Sett_R_AoE_Crater", { pos = pos, track = 2 })
    T.play("sfx_Sett_SettR_hit", 1)
    local dmg = T.calc(sp, "DamageCalc", ctx.rank)
    for _, e in ipairs(T.enemiesNear(pos, T.lu(SE.R_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            local d = math.max(0, e.Position:Distance(pos) / T.lu(1) - SE.R_SWEET)
            local mult = (e == grabbed) and 1 or 1 - sp.dv.CraterEdgeDamageReduction * math.min(1, d / (SE.R_RADIUS - SE.R_SWEET))
            T.damage(player, e, dmg * mult, "physical")
            T.slow(e, sp.dv.SlowAmount, sp.dv.SlowDuration)
        end
    end
end

local kit = T.define("sett", {
    base = { hp = 670, hpLvl = 114, regen = 7, regenLvl = 0.5, ad = 60, adLvl = 4, armor = 33, armorLvl = 4.7, mr = 28, mrLvl = 2.05, ms = 340, range = 125, as = 0.625, asLvl = 0.0175, windupOffset = 0 },
    -- no mana: Grit (Haymaker's passive) is his bar; his spells cost nothing
    anims = {
        idle = "sett_idle", run = "sett_runboots", death = "sett_death", runSpeed = 318.2,   -- the run clip's own speed (feet) x skin scale
        spawn = "sett_respawn",   -- played in the recall arrival beam
        len = {
            sett_attack1 = 2.4, sett_attack1_passive = 1.4, sett_attack1_passive_into_idle = 1.37, sett_attack1_passive_start = 0.33,
            sett_attack1_start = 0.33, sett_attack2 = 2.37, sett_attack2_passive = 1.5, sett_attack2_passive_into_idle = 1.37,
            sett_attack2_passive_start = 0.33, sett_attack2_start = 0.37, sett_channel = 1.03, sett_channel_windup = 1.37,
            sett_crit = 2.7, sett_crit_passive_hit = 1.57, sett_crit_passive_start = 1.5, sett_dance = 1.87,
            sett_dance_in = 1.2, sett_dance_spam = 1.43, sett_dance_var = 2.97, sett_death = 3.3,
            sett_idle = 3.37, sett_idleready = 6.27, sett_idlereadyin = 4.63, sett_idlevar1 = 4.2,
            sett_idlevar2 = 7.67, sett_joke = 8.7, sett_laugh = 3.7, sett_passive_into_run = 1.17,
            sett_rage = 0.37, sett_rage_add = 0.37, sett_recall = 8.7, sett_respawn = 6.2,
            sett_run = 1.1, sett_run_haste = 1.3, sett_run_into_boots = 1.1, sett_run_passive = 1.1,
            sett_run_variation = 2.17, sett_runboots = 1.1, sett_runslow = 1.03, sett_spell1_a = 2.5,
            sett_spell1_b = 1.53, sett_spell1_b_into_idle = 1.3, sett_spell1_b_into_run = 0.63, sett_spell2 = 1.6,
            sett_spell2_into_idle = 2.3, sett_spell2_into_run = 1.6, sett_spell2_into_run_left = 1.6, sett_spell2_into_run_left180 = 1.6,
            sett_spell2_into_run_right = 1.6, sett_spell2_into_run_right180 = 1.6, sett_spell2_strong = 1.2, sett_spell2_strong_into_idle = 2.53,
            sett_spell3_back = 0.33, sett_spell3_back_into_idle = 0.8, sett_spell3_both = 0.3, sett_spell3_both_into_idle = 0.93,
            sett_spell3_front = 0.5, sett_spell3_front_into_idle = 0.4, sett_spell3_miss_idle = 1.07, sett_spell3_miss_into_run = 1.07,
            sett_spell3_start = 0.43, sett_spell4 = 0.93, sett_spell4_cc_immune = 0.97, sett_spell4_dash = 0.53,
            sett_spell4_end = 0.73, sett_spell4_grab = 0.23, sett_spell4_powerbomb = 0.97, sett_spell4_spin = 1,
            sett_taunt = 6.47,
        },
        impact = { sett_attack1 = 8.97, sett_attack1_passive = 8.97, sett_attack2 = 8.97, sett_attack2_passive = 8.97, sett_crit = 8.97,
                   sett_spell1_a = 7.5, sett_spell1_b = 13 },   -- castFrame
    },
    attack = {
        anims = { "sett_attack1", "sett_attack1_passive" },   -- Left / Right Punch (the attackAnim hook picks)
        snd = { "sfx_Sett_SettBasicAttack", "sfx_Sett_SettBasicAttack2" },
        hit = "{70e6a503}", critHit = "{443c4844}",
    },
    greet = "vo_Sett_FirstEncounter3DGeneral",
    killVo = "vo_Sett_Kill3DGeneral",
    -- Pit Grit: attacks alternate Left and Right Punches; the Right follows at 8x speed with +50 range and deals
    -- RightPunchBonus more. He regenerates more health the more of it is missing.
    passive = {
        name = "Pit Grit",
        dv = { NumHits = 2, LockoutTimer = 10, MarkerDuration = 3, GrabDuration = 2, SelfSlowPercent = 0.5, MaxHPOnHit = 0.06, MissingHealthUnit = 0.01, AttackSpeed = 1.5, JabDamagePercent = 1, HookDamagePercentFinal = 1.5, PassiveHealthThreshold = 0.75, PassiveHealthThresholdAmp = 0.02 },
        calc = {
            RightPunchBonus = function(T, v, c) return T.levelTable({ 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60, 65, 70, 75, 80, 85, 90 }) + 0.55 * T.bonusAd() end,
            TooltipRegenPerMissingHealthCalc = function(T, v, c) return 0.05 * T.breakpoints(3, 0, { { 6, 0, 7 }, { 11, 0, 10 }, { 16, 0, 20 } }) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Knuckle Down: resets his attack; the next two attacks within 4 s (a Left then a Right, +50 range) deal BaseDamage
    -- plus MaxHealthDamageCalc of the target's max health (at most 400 off champions); 30% speed toward champions
    Q = {
        name = "Knuckle Down", spell = "SettQ",
        kind = "self",
        cd = { 9, 9, 8, 7, 6, 5, 9 },
        dv = { Duration = 4, BaseDamage = { 0, 10, 20, 30, 40, 50, 60 }, StackCount = 1, HealthCost = 0.1, MSAmount = 0.3, MSDuration = 1.5, AdrenalineDecayLockTimer = 1, BaseHealthCost = 20, ADRatio = 1.2, EnemyMaxHealthDamage = 0.01, QMinimumDamage = { 5, 10, 15, 20, 25, 30, 35 }, MaxHealthTADRatio = { 5e-05, 0.0001, 0.00015, 0.0002, 0.00025, 0.0003, 0.00035 }, MaxHealthTADRatioTOOLTIP = { 0.5, 1, 1.5, 2, 2.5, 3, 3.5 }, MonsterCap = 400 },
        calc = {
            MaxHealthDamageCalc = function(T, v, c) return v("EnemyMaxHealthDamage") + v("MaxHealthTADRatio") * T.totalAd() end,
        },
        pct = { MaxHealthDamageCalc = true },
        snd = { cast = "sfx_Sett_SettQ_OnBuffActivate", mis = false, hit = false },
        fire = function(T, ctx)
            local p, sp = T.state().p, ctx.sp
            p.q, p.qLeft, p.right, p.rightLeft = 2, T.frames(sp.dv.Duration), false, 0
            p.qMs = T.frames(sp.dv.MSDuration)
            T.resetAttack()
            T.vfx("Sett_Q_Buf_Hands", { model = true, track = sp.dv.Duration })
            T.vfx("Sett_Q_Buf_Feet", { model = true, track = sp.dv.Duration })
            T.vfx("Sett_Q_Buf_Avatar", { model = true, track = sp.dv.Duration })
            T.vfx("Sett_Q_Buf_Haste", { model = true, track = sp.dv.MSDuration })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Haymaker: Grit is stored from damage taken; the cast spends it all on a shield (decaying after 0.75 s over 3 s)
    -- and, 0.75 s later, a punch: DamageCalc + DamageConversion of the Grit, true down the middle, physical elsewhere
    W = {
        name = "Haymaker", spell = "SettW",
        kind = "line",
        cd = { 18, 18, 16.5, 15, 13.5, 12, 12 }, cast = 0.75, anim = "sett_spell2", range = SE.W_LEN, width = SE.W_FAR,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Sett_SettW_cast3D",
        dv = { BaseDamage = { 60, 80, 100, 120, 140, 160, 180 }, DamageAmp = 1, Duration = 0.75, MovementSpeed = 0.5, MSDuration = 2, GreyHealthDuration = 3, ShieldConversion = 1, DamageStored = 1, StoredHealth = 0.5, LockTime = 2, ResourceDecayRate = 0.3, DamageConversionBase = 0.25, EnrageDuration = 6, EnrageHealingMult = 0.5, EnrageADMult = 0.1, EnrageArmorPen = 0.5, ShieldMaxDuration = 3, ShieldDecayDelay = 0.75, AdrenalineStorageWindow = 4 },
        calc = {
            DamageCalc = function(T, v, c) return v("BaseDamage") end,
            DamageConversion = function(T, v, c) return v("DamageConversionBase") + 0.0025 * T.bonusAd() end,
            MaxGrit = function(T, v, c) return v("StoredHealth") * T.maxHp() end,
            f1 = function(T, v, c) return c("DamageCalc") + c("MaxGrit") * c("DamageConversion") end,
        },
        pct = { DamageConversion = true },
        fire = function(T, ctx)
            local player, sp = ctx.player, ctx.sp
            local grit, max = ctx.grit or 0, ctx.max
            local dmg = T.calc(sp, "DamageCalc", ctx.rank) + T.calc(sp, "DamageConversion", ctx.rank) * grit
            T.vfx(max and "{4522be8b}" or "{5b0f5975}", { pos = player.Position, dir = ctx.dir })
            T.vfx(max and "{5bb0ee06}" or "{4d9d5044}", { pos = player.Position, dir = ctx.dir })
            if max then T.vfx("{6b7c91e6}", { pos = player.Position, dir = ctx.dir }) end
            local any, center = false, false
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(SE.W_LEN) + 40)) do
                if not e.isGrid and T.validTarget(e) then
                    local where = SE.wArea(T, player.Position, ctx.dir, e)
                    if where then
                        any = true
                        if where == "center" then center = true end
                        T.damage(player, e, dmg, where == "center" and "true" or "physical", true)
                        T.vfx(where == "center" and (max and "{17c90320}" or "{c42cd18b}") or (max and "{e7c3124c}" or "{c6cda5c1}"),
                              { follow = e, height = T.midHeight(e), dir = ctx.dir })
                    end
                end
            end
            if any then T.play(max and "sfx_Sett_SettW_maxed_hit" or "sfx_Sett_SettW_hit", 0.9) end
            if center then T.play(max and "sfx_Sett_SettW_maxed_hit_center_sweetener" or "sfx_Sett_SettW_hit_center_sweetener", 0.9) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Facebreaker: enemies within 450 ahead of and behind him (280 wide) are hauled in to 150 from him over 0.25 s:
    -- DamageCalc (MonsterBonus more off champions), and a 1 s stun if both sides held someone, else the slow
    E = {
        name = "Facebreaker", spell = "SettE",
        kind = "line",
        cd = { 18, 16, 14.5, 13, 11.5, 10, 10 }, cast = 0.25, anim = "sett_spell3_start", range = SE.E_LEN, width = SE.E_HALF,
        vfx = { cast = "Sett_E_cas" },
        snd = { cast = "sfx_Sett_SettE_cast", mis = false, hit = false },
        vo = "vo_Sett_SettE_cast3D",
        dv = { Duration = 0.25, LeapDistance = 250, BaseDamage = { 30, 50, 70, 90, 110, 130, 150 }, MaxHealthDamage = 0.1, SlowAmount = 0.7, SlowDuration = 0.5, ThrowRange = 500, SingleBaseDamage = { 0, 10, 20, 30, 40, 50, 60 }, StunDuration = 1, MonsterDamage = { 125, 150, 175, 200, 225, 250, 275 } },
        calc = {
            DamageCalc = function(T, v, c) return v("BaseDamage") + 0.6 * T.totalAd() end,
            MonsterBonus = function(T, v, c) return T.byLevel(125, 250) end,
        },
        fire = function(T, ctx)
            local p, player, sp = T.state().p, ctx.player, ctx.sp
            local dir = ctx.dir
            local front, back = {}, {}
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(SE.E_LEN) + 60)) do
                if not e.isGrid and T.validTarget(e) then
                    local d = e.Position - player.Position
                    local along, perp = d:Dot(dir), math.abs(d.X * -dir.Y + d.Y * dir.X)
                    local r = e.Size or 10
                    if perp <= T.lu(SE.E_HALF) + r and math.abs(along) <= T.lu(SE.E_LEN) + r then
                        if along >= 0 then front[#front + 1] = e else back[#back + 1] = e end
                    end
                end
            end
            local both = #front > 0 and #back > 0
            local dmg = T.calc(sp, "DamageCalc", ctx.rank)
            local function haul(list, side)
                for _, e in ipairs(list) do
                    T.damage(player, e, dmg + (T.isChampion(e) and 0 or T.calc(sp, "MonsterBonus", ctx.rank)), "physical", true)
                    T.vfx("Sett_E_tar_child_hit", { follow = e, height = T.midHeight(e) })
                    if not e:IsBoss() then
                        p.pulls[#p.pulls + 1] = { e = e, from = e.Position, to = player.Position + dir * (side * T.lu(SE.E_REBOUND)),
                                                  t = 0, n = T.frames(sp.dv.Duration) }
                    end
                    if both then T.stun(e, sp.dv.StunDuration) else T.slow(e, sp.dv.SlowAmount, sp.dv.SlowDuration) end
                end
            end
            haul(front, 1); haul(back, -1)
            local anim
            if both then
                anim = "sett_spell3_both"
                T.vfx("Sett_E_tar_double", { pos = player.Position, dir = dir })
                T.vfx("Sett_E_tar_child_middle", { pos = player.Position })
                T.play("sfx_Sett_SettE_hit_both", 1)
            elseif #front + #back > 0 then
                anim = #front > 0 and "sett_spell3_front" or "sett_spell3_back"
                T.vfx(#front > 0 and "Sett_E_tar_single_front" or "Sett_E_tar_single_back", { pos = player.Position, dir = dir })
                T.play("sfx_Sett_SettE_hit_single", 0.9)
            else
                anim = "sett_spell3_miss_idle"
                T.vfx("Sett_E_tar_child_miss", { pos = player.Position, dir = dir })
            end
            T.vfx("Sett_E_tar_child_dust", { pos = player.Position })
            T.channel({ key = "E", seconds = SE.E_LOCK, anim = anim, once = true, lock = true, face = dir })
            local t = front[1] or back[1]
            if t then T.S.attackTarget = t end   -- he swings at the closest one he hauled in
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- The Show Stopper: grabs an enemy within 400, suppresses it and carries it 600 past where it stood (move speed
    -- + 800), then slams it down: the area damage and a 99% slow for 1 s (SE.slam)
    R = {
        name = "The Show Stopper", spell = "SettR",
        kind = "target",
        cd = { 120, 120, 100, 80, 80, 80, 80 }, anim = "sett_spell4_grab", range = 400, radius = SE.R_RADIUS,
        vfx = { cast = "Sett_R_Cas_Avatar" },
        snd = { cast = "sfx_Sett_SettR_cast", mis = false, hit = false },
        vo = "vo_Sett_SettR_cast3D", voChance = 1,
        dv = { GrabDuration = 1.5, MoveSpeedBonus = 800, MaxHealthDamage = { 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9 }, BaseDamage = { 100, 200, 300, 400, 500, 600, 700 }, DistanceToFirstHit = 400, DistancePastFirstHit = 600, MaxPassiveStacks = 4, DelayBeforeDecay = 3, CarryDistancePerStack = 200, ResistDuration = 6, SlowAmount = 0.99, SlowDuration = 1, CraterDuration = 10, CraterRadius = 600, CraterMaxHaste = 0.6, CraterMaxSlow = 0.99, CraterEdgeDamageReduction = 0.5, CraterSweetSpotRadius = 125 },
        calc = {
            DamageCalc = function(T, v, c) return v("BaseDamage") + 1.2 * T.bonusAd() end,
        },
        fire = function(T, ctx)
            local p, player, e, sp = T.state().p, ctx.player, ctx.target, ctx.sp
            if not (e and T.validTarget(e)) then return end
            local dir = T.dirTo(player.Position, e.Position)
            ctx.dir = dir
            T.stun(e, sp.dv.GrabDuration)
            T.play("sfx_Sett_SettRGrabbed_OnBuffActivate", 0.8)
            T.vfx("Sett_R_Cas_Body", { model = true, track = sp.dv.GrabDuration })
            local trail = T.vfx("Sett_R_Mis_Trail", { follow = player, track = sp.dv.GrabDuration })
            p.carry = not e:IsBoss() and e or nil
            T.playAction("sett_spell4_dash", 1, dir, false)
            local to = e.Position + dir * T.lu(sp.dv.DistancePastFirstHit)
            to = T.room():GetClampedPosition(to, 10)
            T.dash(ctx, to, T.ms() + sp.dv.MoveSpeedBonus, { onEnd = function(T, c, at)
                p.carry = nil
                T.vfxStop(trail)
                SE.slam(T, c, at, e)
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { grit = {}, pulls = {}, q = 0, qLeft = 0, qMs = 0, right = false, rightLeft = 0 } end,
        resource = function(T) return SE.grit(T), SE.maxGrit(T) end,
        mitigate = function(T, player, dmg)
            local p = T.state().p
            local room = SE.maxGrit(T) - SE.grit(T)
            local add = math.min(dmg * D.W.dv.DamageStored, room)
            if add > 0 then p.grit[#p.grit + 1] = { amt = add, orig = add, age = 0 } end
            return dmg
        end,
        -- Haymaker spends the Grit when the cast begins: the shield first, the punch at the end
        onCast = function(T, ctx)
            if ctx.key ~= "W" then return end
            local p, sp, player = T.state().p, ctx.sp, ctx.player
            local grit, mx = SE.grit(T), SE.maxGrit(T)
            ctx.grit, ctx.max = grit, mx > 0 and grit >= mx * 0.99
            p.grit = {}
            T.vfx("{9d244816}", { model = true })
            T.vfx(ctx.max and "{7afed70d}" or "{27f474f8}", { pos = player.Position, dir = ctx.dir, track = sp.cast })
            T.play(ctx.max and "sfx_Sett_SettW_maxed_cast" or "sfx_Sett_SettW_cast", 0.9)
            if ctx.max then
                T.playAction("sett_spell2_strong", 1, ctx.dir, false)
                T.play("sfx_Sett_SettW_maxed_oba", 0.7)
            end
            if grit > 0 then
                local sh = T.shield(grit * sp.dv.ShieldConversion, sp.dv.ShieldMaxDuration)
                p.wsh = { sh = sh, start = grit, delay = T.frames(sp.dv.ShieldDecayDelay),
                          step = grit / math.max(1, T.frames(sp.dv.ShieldMaxDuration - sp.dv.ShieldDecayDelay)) }
            end
        end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            local right = p.right
            p.swingQ, p.swingRight = p.q > 0, right
            local anim, snd
            if p.q > 0 then
                anim, snd = right and "sett_spell1_b" or "sett_spell1_a", right and "sfx_Sett_SettQAttack2" or "sfx_Sett_SettQAttack"
                T.vfx(right and "Sett_Q_Swipe_B" or "Sett_Q_Swipe_A", { model = true })
                T.vo(right and "vo_Sett_SettQAttack2_cast3D" or "vo_Sett_SettQAttack_cast3D", 0.3)
            else
                local alt = (math.floor(p.swings / 2) % 2) == 1   -- the two Left/Right pairs of clips take turns
                if right then anim, snd = alt and "sett_attack2_passive" or "sett_attack1_passive", alt and "sfx_Sett_SettBasicAttack4" or "sfx_Sett_SettBasicAttack2"
                else anim, snd = alt and "sett_attack2" or "sett_attack1", alt and "sfx_Sett_SettBasicAttack3" or "sfx_Sett_SettBasicAttack" end
                T.vfx(right and "Sett_BA_Swipe_02" or "Sett_BA_Swipe_01", { model = true })
                T.vo(snd:gsub("sfx_", "vo_") .. "_cast3D", 0.1)
            end
            p.swings = (p.swings or 0) + 1
            T.playKnown(snd .. "_cast", 0.8)
            return anim, snd
        end,
        asBonus = function(T)
            local p = T.state().p
            if not p.right then return 0 end
            local b = D.base
            return (SE.RIGHT_AS - 1) * (1 + b.asLvl * (T.level() - 1) + T.buffSum("as"))
        end,
        range = function(T, player, r)
            local p = T.state().p
            if p.q > 0 then return r + SE.Q_RANGE end
            if p.right then return r + SE.RIGHT_RANGE end
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            local right, q = p.swingRight, p.swingQ
            if not t.isGrid and T.validTarget(t) then
                if right then T.damage(player, t, T.calc(D.passive, "RightPunchBonus", 1), "physical") end
                if q then
                    local sp, rank = D.Q, math.max(1, T.rank("Q"))
                    T.damage(player, t, T.val(sp.dv.BaseDamage, rank), "physical")
                    T.maxHpDamage(player, t, T.calc(sp, "MaxHealthDamageCalc", rank), "physical", sp.dv.MonsterCap)
                    T.vfx(right and "Sett_Q_Hit_2" or "Sett_Q_Hit", { follow = t, height = T.midHeight(t) })
                end
            end
            if q then
                p.q = p.q - 1
                if p.q <= 0 then p.qLeft = 0 end
            end
            if right then   -- back to Left Punches at his usual pace
                p.right, p.rightLeft = false, 0
                T.S.attackCooldown = math.max(T.S.attackCooldown, p.leftRest or 0)
            else            -- the Right Punch comes straight after
                p.right, p.rightLeft = true, T.frames(SE.RIGHT_WINDOW)
                p.leftRest = T.S.attackCooldown
                T.S.attackCooldown = 0
            end
        end,
        speedMult = function(T)
            local p = T.state().p
            if p.qMs <= 0 then return 1 end
            local pl = T.player()
            if not pl or pl.Velocity:Length() < 0.5 then return 1 end
            for _, e in ipairs(T.enemiesNear(pl.Position, T.lu(SE.Q_SEEK))) do
                if not e.isGrid and T.isChampion(e) and pl.Velocity:Dot(e.Position - pl.Position) > 0 then return 1 + D.Q.dv.MSAmount end
            end
            return 1
        end,
        tick = function(T, player)
            local p = T.state().p
            SE.tickGrit(T)
            SE.regen(T, player)
            if p.qLeft > 0 then p.qLeft = p.qLeft - 1; if p.qLeft <= 0 then p.q = 0 end end
            if p.qMs > 0 then p.qMs = p.qMs - 1 end
            if p.rightLeft > 0 then p.rightLeft = p.rightLeft - 1; if p.rightLeft <= 0 then p.right = false end end
            local w = p.wsh
            if w then   -- the shield holds for 0.75 s, then wears away
                if w.sh.amount <= 0 or w.sh.left <= 0 then p.wsh = nil
                elseif w.delay > 0 then w.delay = w.delay - 1
                else
                    local d = math.min(w.step, w.sh.amount)
                    w.sh.amount = w.sh.amount - d
                    T.H.shield = math.max(0, T.H.shield - d)
                end
            end
            for i = #p.pulls, 1, -1 do
                local h = p.pulls[i]
                h.t = h.t + 1
                if not h.e:Exists() or h.e:IsDead() or h.t > h.n then table.remove(p.pulls, i)
                else
                    h.e.Position = h.from + (h.to - h.from) * (h.t / h.n)
                    h.e.Velocity = Vector(0, 0)
                end
            end
            local c = p.carry
            if c then
                if c:Exists() and not c:IsDead() then
                    local ds = T.state().dash
                    local dir = ds and ds.dir or Vector(1, 0)
                    c.Position = player.Position + dir * (player.Size + c.Size)
                    c.Velocity = Vector(0, 0)
                else p.carry = nil end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.grit, p.pulls, p.carry = {}, {}, nil
        end,
    },
}) D = kit.def
