-- Ambessa. Numbers from ../reference/league/ambessa (scripts/champ_info.py ambessa), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local AM = {}
AM.Q1_RADIUS, AM.Q1_EDGE = 400, 275      -- wiki: the sweep reaches 400; its outer edge is past 275 (135 wide)
AM.Q1_ANGLE = 180                        -- wiki
AM.Q2_RANGE, AM.Q2_WIDTH = 650, 40       -- wiki 80 is edge to edge; the toolkit takes centre to edge (bin line 40)
AM.LOCK = 0.225                          -- wiki: each ability's lockout
AM.W_BRACE, AM.W_RADIUS = 0.5, 325       -- wiki
AM.E_RADIUS = 325                        -- wiki
AM.E_SLOW = 0.5                          -- 99% decaying to nothing over 1 s: its average for the second
AM.R_RANGE, AM.R_WIDTH = 1250, 65       -- wiki 130 edge to edge; centre to edge as the bin
AM.R_BEHIND = 60                         -- she lands just past the target (guess)
AM.MONSTER_FLAT = 75                     -- Q's +75 against monsters (Isaac's non-champion enemies)

function AM.p(T) return T.state().p end

-- Drakehound's Step charges: one per cast, 3 at most, each cast refreshing the 4 s
function AM.charge(T)
    local p, dv = AM.p(T), D.passive.dv
    if p.stacks == 0 then
        p.readyFx = T.vfx("Ambessa_P_SpecialAttack_Ready_Avatar", { model = true, track = 1e6 })
        T.play("sfx_Ambessa_AmbessaSpecialAttackReady_buffactivate", 0.6)
    end
    p.stacks = math.min(dv.Attack_Buff_Max_Stacks, p.stacks + 1)
    p.stackLeft = T.frames(dv.Attack_Buff_Duration)
end
function AM.unchargeAll(T)
    local p = AM.p(T)
    p.stacks = 0
    T.vfxStop(p.readyFx); p.readyFx = nil
    T.play("sfx_Ambessa_AmbessaSpecialAttackReady_buffdeactivate", 0.5)
end

-- the dash window: a move or attack order given during an ability's lockout, or within Buffer_Dash_Forgiveness_Window of
-- it ending, dashes her toward it (Buffer_Dash_Min_Distance to Buffer_Dash_Distance) once the lockout is over
function AM.window(T, key, lock)
    local p, dv = AM.p(T), D.passive.dv
    local f = T.frame()
    T.S.moveTarget, T.S.path = nil, nil
    p.win = { key = key, start = f, lockEnd = f + T.frames(lock),
              ends = f + T.frames(lock + (key == "W" and dv.Buffer_Dash_W_Forgiveness_Window or dv.Buffer_Dash_Forgiveness_Window)) }
end
AM.DASH_ANIM = { Q1 = "passivedash_spell1a", Q2 = "passivedash_spell1b", W = "passivedash_spell2", E = "passivedash_spell3", R = "passivedash_spell4" }
function AM.dash(T, player, key, toward)
    local dv = D.passive.dv
    local d = toward - player.Position
    local len = d:Length()
    local dir = len > 0.01 and d * (1 / len) or Vector(1, 0)
    local dist = T.lu(math.max(dv.Buffer_Dash_Min_Distance, math.min(dv.Buffer_Dash_Distance, len / T.lu(1))))
    -- it can't go through terrain: stop at the first rock or wall
    local room, step, go = T.room(), 10, 0
    while go + step <= dist do
        local at = player.Position + dir * (go + step)
        if not room:IsPositionInRoom(at, 0) or room:GetGridCollisionAtPos(at) ~= GridCollisionClass.COLLISION_NONE then break end
        go = go + step
    end
    local ctx = { key = "P", sp = D.passive, rank = 1, player = player, dir = dir }
    T.playAction(AM.DASH_ANIM[key] or "passivedash_spell2", 1, dir, false)
    T.vfx("Ambessa_P_Dash", { model = true, dir = dir, track = 0.5 })
    T.play("sfx_Ambessa_AmbessaPassiveDash_OnCast", 0.8)
    T.vo("vo_Ambessa_AmbessaPassiveDash_cast3D", 0.2)
    local speed = T.byLevel(770, 950) + T.ms()   -- wiki: 770 / 830 / 890 / 950 by level, + her move speed
    T.dash(ctx, player.Position + dir * go, speed, { onEnd = function(T, c, pos)
        if key == "E" then AM.spin(T, player, true) end
    end })
end

-- damage with Cunning Sweep / Sundering Slam's max-health part: monsters take +75 and the max-health part is
-- capped at Calc_Damage_Monster_Percent_Cap
function AM.qHit(T, ctx, e, flat, pct, mult)
    local player = ctx.player
    local champ = T.isChampion(e)
    local cap = T.calc(D.Q, "Calc_Damage_Monster_Percent_Cap", ctx.rank)
    local dealt = T.damage(player, e, (flat + (champ and 0 or AM.MONSTER_FLAT)) * mult, "physical")
    dealt = dealt + T.maxHpDamage(player, e, pct * mult, "physical", cap * mult)
    return dealt
end
function AM.sweep(T, ctx)
    local p, sp, r, player = AM.p(T), D.Q, ctx.rank, ctx.player
    T.vfx("Ambessa_Q_Broad_Swipe", { model = true, dir = ctx.dir })
    T.play("sfx_Ambessa_AmbessaQ1_OnCast", 0.8)
    T.vo("vo_Ambessa_AmbessaQ1_cast3D", 0.4)
    local flat, pct = T.calc(sp, "Calc_Damage_1_Max", r), T.calc(sp, "Calc_Damage_1_Percent_Max", r)
    local any, edge = false, false
    for _, e in ipairs(T.inCone(player.Position, ctx.dir, AM.Q1_RADIUS, AM.Q1_ANGLE)) do
        if not e.isGrid and T.validTarget(e) then
            local outer = e.Position:Distance(player.Position) >= T.lu(AM.Q1_EDGE)
            AM.qHit(T, ctx, e, flat, pct, outer and 1 or sp.dv.Damage_1_Min_Ratio)
            T.vfx(outer and "Ambessa_Q_Broad_Tar" or "Ambessa_Q_Broad_Lesser_Tar", { follow = e, height = T.midHeight(e) })
            any = true
            edge = edge or outer
        end
    end
    if any then
        T.play(edge and "sfx_Ambessa_AmbessaQ1SweetSpot_hit" or "sfx_Ambessa_AmbessaQ1_hit", 0.9)
        p.slamFx = T.vfx("Ambessa_Q_Precise_Ready", { model = true, track = sp.dv.Swap_Duration })
        T.play("sfx_Ambessa_AmbessaQEmpowerReady_OnBuffActivate", 0.6)
        T.state().s.Q.recast = { left = T.frames(sp.dv.Swap_Duration), text = "Q", rank = r,
            notBefore = T.frame() + T.frames(sp.dv.Swap_Static_Cooldown),
            onExpire = function(T) AM.slamGone(T); T.startCd("Q") end }
    else
        T.startCd("Q")
    end
end
function AM.slamGone(T)
    local p = AM.p(T)
    T.vfxStop(p.slamFx); p.slamFx = nil
    T.play("sfx_Ambessa_AmbessaQEmpowerReady_OnBuffDeactivate", 0.5)
end
function AM.slam(T, ctx)
    local sp, r, player = D.Q, ctx.rank, ctx.player
    T.vfx("Ambessa_Q_Precise_WhipSmash", { pos = player.Position, dir = ctx.dir })
    T.play("sfx_Ambessa_AmbessaQ2_OnCast", 0.8)
    T.vo("vo_Ambessa_AmbessaQ2_cast3D", 0.4)
    local flat, pct = T.calc(sp, "Calc_Damage_2_Max", r), T.calc(sp, "Calc_Damage_2_Percent_Max", r)
    local list = {}
    for _, e in ipairs(T.inLine(player.Position, ctx.dir, T.lu(AM.Q2_RANGE), T.lu(AM.Q2_WIDTH))) do
        if not e.isGrid and T.validTarget(e) then list[#list + 1] = e end
    end
    table.sort(list, function(a, b) return a.Position:Distance(player.Position) < b.Position:Distance(player.Position) end)
    for i, e in ipairs(list) do
        AM.qHit(T, ctx, e, flat, pct, i == 1 and 1 or sp.dv.Damage_2_Min_Ratio)
        T.vfx(i == 1 and "Ambessa_Q_Precise_Tar" or "Ambessa_Q_Precise_Lesser_Tar", { follow = e, height = T.midHeight(e) })
    end
    if #list > 0 then T.play("sfx_Ambessa_AmbessaQ2_hit", 0.9) end
end

-- Lacerate: one spin (and another at the end of a dash started from it)
function AM.spin(T, player, second)
    local sp, r = D.E, T.rank("E")
    T.vfx("Ambessa_E_SwipeRing", { pos = player.Position })
    T.play(second and "sfx_Ambessa_AmbessaE_buffactivate" or "sfx_Ambessa_AmbessaE_OnCast", 0.8)
    local ctx = { key = "E", sp = sp, rank = r, player = player, dir = Vector(1, 0), hits = {} }
    local any = false
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(AM.E_RADIUS))) do
        if not e.isGrid then
            T.hit(ctx, e, 1, { dmg = { calc = "Calc_Damage_Flat", type = "physical" }, vfx = { hit = "Ambessa_E_SwipeRing_Tar" } })
            if T.validTarget(e) then T.slow(e, AM.E_SLOW, sp.dv.Slow_Duration) end
            any = true
        end
    end
    if any then T.play("sfx_Ambessa_AmbessaE_hit", 0.9) end
end

-- Repudiation's slam at the end of the brace: more if the shield took a hit
function AM.release(T, player)
    local p, sp, r = AM.p(T), D.W, T.rank("W")
    local br = p.brace
    p.brace = nil
    T.vfxStop(br.fx)
    local big = br.blocked or (br.sh and br.sh.amount < br.amt - 0.01)
    T.vfx(big and "Ambessa_W_Release_Greater" or "Ambessa_W_Release", { pos = player.Position })
    T.play(big and "sfx_Ambessa_AmbessaWRelease_greater_buffactivate" or "sfx_Ambessa_AmbessaWRelease_lesser_buffactivate", 0.9)
    local ctx = { key = "W", sp = sp, rank = r, player = player, dir = Vector(1, 0), hits = {} }
    local any = false
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(AM.W_RADIUS))) do
        if not e.isGrid then
            T.hit(ctx, e, 1, { dmg = { calc = big and "Calc_Damage_High" or "Calc_Damage_Low", type = "physical" }, vfx = { hit = "Ambessa_W_Dir_Tar" } })
            any = true
        end
    end
    if any then T.play("sfx_Ambessa_AmbessaWTarget_hit", 0.8) end
end

-- Public Execution: the farthest enemy in the line (champions first: Isaac's bosses and champion monsters)
function AM.rTarget(T, player, dir)
    local best, bd, bc
    for _, e in ipairs(T.inLine(player.Position, dir, T.lu(AM.R_RANGE), T.lu(AM.R_WIDTH))) do
        if not e.isGrid and T.validTarget(e) then
            local c = T.isChampion(e)
            local d = e.Position:Distance(player.Position)
            if not best or (c and not bc) or (c == bc and d > bd) then best, bd, bc = e, d, c end
        end
    end
    return best
end

local kit = T.define("ambessa", {
    base = { hp = 630, hpLvl = 110, regen = 8.5, regenLvl = 0.75, ad = 63, adLvl = 3, armor = 35, armorLvl = 4.9, mr = 32, mrLvl = 2.05, ms = 335, range = 125, as = 0.625, asLvl = 0.025, windupOffset = 0 },
    mana = { 200, 0, 10, 0 },   -- Energy: 200, 10 a second (shown on the mana bar)
    anims = {
        idle = "idle1", run = "runbase", death = "death", runSpeed = 379.5,   -- the run clip's own speed (feet) x skin scale
        spawn = "recall_winddown",   -- played in the recall arrival beam
        len = {
            ambessa_base_r_uppercut_swipe_c = 1, attack1 = 2.37, attack1chained = 2.37, attack1chained_short = 2.37,
            attack1chained_torunslow = 2.17, attack2 = 2.37, attack2chained = 2.53, attack2chained_short = 2.53,
            attack2chained_torunslow = 1.7, attacks_toidle = 3.13, channel = 2.03, crit1_torun = 2.23,
            crit1chained = 2.37, crit1chained_short = 2.37, crit1chained_torunslow = 2.17, crit2 = 2.37,
            crit2chained = 2.53, crit2chained_short = 2.53, crit2chained_torunslow = 1.7, dance2_intro = 1.83,
            dance2_loop = 6.03, death = 3.7, idle1 = 5.03, idlechained_toidlecombat = 1.7,
            idlecomabt_toidle = 4.3, idlecombat = 1.37, idlein_01 = 5.27, idlein_02 = 3.93,
            joke_intro_idle = 1.67, joke_intro_run = 1.2, joke_loop = 3.37, knockup = 1.03,
            laugh = 3.7, passivedash_spell1_toidle = 2.47, passivedash_spell1a = 1.7, passivedash_spell1b = 1.63,
            passivedash_spell2 = 1.9, passivedash_spell3 = 2.2, passivedash_spell4 = 1.13, passivedash_spell4_fail = 1.67,
            recall = 9.37, recall_winddown = 3.33, run_homeguard = 1.63, runbase = 1.1,
            runbase_fast2 = 1.17, runhomeguard_end = 1.1, runslowchained_torunslow = 1.6, spell1a = 2.87,
            spell1a_torunslow = 2.17, spell1b = 2.57, spell1b_torunslow = 1.1, spell2 = 2.83,
            spell3 = 5.8, spell3_idleloop = 5.03, spell3_torunslow = 1.7, spell4_hit = 2.23,
            spell4_hittorun = 1.13, spell4_misstorun = 1, spell4_start = 1, spell4_toidle = 2.7,
            stunned = 2.03, taunt = 3.2, taunt_loop = 2.87,
        },
        impact = { attack1 = 8, attack2 = 8, attack1chained = 8, attack2chained = 8, crit2 = 8, crit1chained = 8, crit2chained = 8 },   -- castFrame
    },
    attack = {
        anims = { "attack1", "attack2" }, crit = "crit2",
        snd = { "sfx_Ambessa_AmbessaBasicAttack", "sfx_Ambessa_AmbessaBasicAttack2" },
        hit = "Ambessa_BA_tar", critHit = "Ambessa_BA_Tar_Crit",
    },
    greet = "vo_Ambessa_FirstEncounter3DGeneral",
    killVo = "vo_Ambessa_Kill3DGeneral",
    -- Drakehound's Step: a move order during an ability's lockout (or just after) dashes her 175-350 toward it
    -- (AM.window, AM.dash; not through terrain). Each cast gives a charge (3, 4 s): +75 range and +50% attack speed,
    -- and an attack spends one for Calc_OnHit_Damage_Flat and Calc_OnHit_Energy_Refund Energy.
    passive = {
        name = "Drakehound's Step",
        dv = { Buffer_Dash_Time = 0.3, Buffer_Dash_Distance = 350, Buffer_Dash_Min_Distance = 175, Buffer_Dash_Forgiveness_Window = 0.275, Buffer_Dash_W_Forgiveness_Window = 0.25, Buffer_Dash_Wall_Forgiveness = 500, Attack_Range_Amount = 75, Attack_Range_Total = 200, Attack_Buff_Max_Stacks = 3, Attack_Buff_Duration = 4, Attack_Speed = 0.5 },
        calc = {
            Calc_OnHit_Damage_Flat = function(T, v, c) return T.byLevel(5, 25) + 0.2 * T.bonusAd() end,
            Calc_OnHit_Energy_Refund = function(T, v, c) return T.breakpoints(40, 0, { { 7, 0, 15 }, { 13, 0, 15 } }) end,
            Calc_Attack_Speed = function(T, v, c) return v("Attack_Speed") end,
        },
        pct = { Calc_Attack_Speed = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Cunning Sweep: a 180-degree sweep to 400: Calc_Damage_1_Max + max health at the outer edge (past 275), half
    -- inside it. A hit readies Sundering Slam for 4 s (after half a second): a 650 line, full on the first enemy,
    -- half on the rest, 70 Energy again. The cooldown starts after the slam (or when it lapses).
    Q = {
        name = "Cunning Sweep / Sundering Slam", spell = "AmbessaQ",
        kind = "custom", cdAfter = true,
        cd = { 14, 14, 13, 12, 11, 10, 10 }, cost = 70, cast = AM.LOCK, anim = "spell1a", range = AM.Q2_RANGE,
        snd = { cast = false, mis = false, hit = false },
        dv = { Swap_Duration = 4, Swap_Static_Cooldown = 0.5, Damage_1_Base = { 20, 40, 60, 80, 100, 120, 140 }, Damage_1_Percent = { 0.035, 0.04, 0.045, 0.05, 0.055, 0.06, 0.065 }, Damage_2_Base = { 25, 50, 75, 100, 125, 150, 175 }, Damage_2_Percent = { 0.035, 0.04, 0.045, 0.05, 0.055, 0.06, 0.065 }, Damage_1_Min_Ratio = 0.5, Damage_2_Min_Ratio = 0.5, Damage_1_BAD_Ratio = 0.6, Damage_2_BAD_Ratio = 0.9 },
        calc = {
            Calc_Damage_1_Max = function(T, v, c) return v("Damage_1_Base") + v("Damage_1_BAD_Ratio") * T.bonusAd() end,
            Calc_Damage_1_Percent_Max = function(T, v, c) return v("Damage_1_Percent") + 0.0003 * T.bonusAd() end,
            Calc_Damage_2_Max = function(T, v, c) return v("Damage_2_Base") + v("Damage_2_BAD_Ratio") * T.bonusAd() end,
            Calc_Damage_2_Percent_Max = function(T, v, c) return v("Damage_2_Percent") + 0.0004 * T.bonusAd() end,
            Calc_Damage_1_Min_Ratio = function(T, v, c) return v("Damage_1_Min_Ratio") end,
            Calc_Damage_2_Min_Ratio = function(T, v, c) return v("Damage_2_Min_Ratio") end,
            Calc_Damage_Monster_Flat_Bonus = function(T, v, c) return 75 end,
            Calc_Damage_Monster_Percent_Cap = function(T, v, c) return T.byLevel(100, 300) end,
        },
        pct = { Calc_Damage_1_Percent_Max = true, Calc_Damage_2_Percent_Max = true, Calc_Damage_1_Min_Ratio = true, Calc_Damage_2_Min_Ratio = true },
        fire = function(T, ctx) AM.sweep(T, ctx) end,
        recast = function(T, rc, player, aim)
            if T.frame() < (rc.notBefore or 0) or T.dashing() or T.locked() then return false end
            if not T.spend(T.costOf(D.Q, rc.rank)) then return false end
            T.state().s.Q.recast = nil
            AM.slamGone(T)
            local ctx = { key = "Q", sp = D.Q, rank = rc.rank, player = player, aim = aim, dir = T.dirTo(player.Position, aim) }
            AM.charge(T)
            AM.window(T, "Q2", AM.LOCK)
            T.playAction("spell1b", 1, ctx.dir, false)
            T.channel{ key = "Q2", seconds = AM.LOCK, lock = true, onEnd = function(T, ch, reason)
                if not reason then AM.slam(T, ctx) end
                T.startCd("Q")
            end }
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Repudiation: a Calc_Shield shield for 1.5 s and a 0.5 s brace (the first 0.225 locked); then a slam within
    -- 325 for Calc_Damage_Low, or Calc_Damage_High if the shield took a hit while she braced
    W = {
        name = "Repudiation", spell = "AmbessaW",
        kind = "self",
        cd = { 18, 18, 17, 16, 15, 14, 14 }, cost = 70, cast = 0,
        snd = { cast = "sfx_Ambessa_AmbessaW_OnCast", mis = false, hit = false },
        dv = { Dash_Delay = 0.225, Buff_Duration = 0.5, Shield_Duration = 1.5, BaseDamage = { 25, 50, 75, 100, 125, 150, 175 }, HighDamageMultiplier = 1.5, DamageADRatio = 0.5 },
        calc = {
            Calc_Shield = function(T, v, c) return T.byLevel(50, 320) + 1.5 * T.bonusAd() end,
            Calc_Damage_Low = function(T, v, c) return v("BaseDamage") + v("DamageADRatio") * T.bonusAd() end,
            Calc_Damage_High = function(T, v, c) return (c("Calc_Damage_Low")) * (v("HighDamageMultiplier")) end,
        },
        dmg = { calc = "Calc_Damage_Low", type = "physical" },
        fire = function(T, ctx)
            local p, sp = AM.p(T), ctx.sp
            local amt = T.calc(sp, "Calc_Shield", ctx.rank)
            T.playAction("spell2", 1, nil, false)
            T.vfx("Ambessa_W_Shield", { model = true, track = sp.dv.Shield_Duration })
            p.brace = { left = T.frames(AM.W_BRACE), amt = amt, sh = T.shield(amt, sp.dv.Shield_Duration),
                        fx = T.vfx("Ambessa_W_Parry_Windup", { model = true, track = AM.W_BRACE + 0.5 }) }
            T.channel{ key = "W", seconds = sp.dv.Dash_Delay, lock = true }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Lacerate: a spin within 325 (Calc_Damage_Flat, slowed); a dash started from it spins again where it ends
    E = {
        name = "Lacerate", spell = "AmbessaE",
        kind = "self",
        cd = { 13, 13, 12, 11, 10, 9, 9 }, cost = 70, cast = AM.LOCK, anim = "spell3",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Ambessa_AmbessaE_cast3D", voChance = 0.4,
        dv = { Slow_Duration = 1, Slow_Amount = 0.99, Damage_Flat_Base = { 20, 40, 60, 80, 100, 120, 140 }, ADRatio = 0.5 },
        calc = {
            Calc_Damage_Flat = function(T, v, c) return v("Damage_Flat_Base") + v("ADRatio") * T.bonusAd() end,
        },
        dmg = { calc = "Calc_Damage_Flat", type = "physical" },
        fire = function(T, ctx) AM.spin(T, ctx.player, false) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Public Execution: passive Omnivamp on her abilities (a quarter on Isaac's non-champions; Isaac's monsters have
    -- no armor to penetrate). Active: 0.7 s wind-up, then a blink behind the farthest enemy in a 1250 line (bosses
    -- and champion monsters first), suppressed 0.75 s, then the slam: Calc_Damage and a 0.4 s stun.
    R = {
        name = "Public Execution", spell = "AmbessaR",
        kind = "custom",
        cd = { 130, 130, 115, 100, 100, 100, 100 }, cast = 0.7, anim = "spell4_start", range = AM.R_RANGE,
        snd = { cast = "sfx_Ambessa_AmbessaR_OnCast", mis = false, hit = false },
        vo = "vo_Ambessa_AmbessaR_cast3D", voChance = 1,
        vfx = { cast = "Ambessa_R_Energy_Windup" },
        dv = { Damage = { 50, 150, 250, 350, 450, 550, 650 }, ADRatio = 0.8, Suppress_Duration = 0.75, Stun_Duration = 0.4, Armor_Penetration = { 0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6 }, Omnivamp = { 0.125, 0.15, 0.175, 0.2, 0.225, 0.25, 0.275 }, Omnivamp_LifeStealScaling = 0.5, Omnivamp_MinionMod = 0.25, Omnivamp_MonsterMod = 0.25 },
        calc = {
            Calc_Damage = function(T, v, c) return v("Damage") + v("ADRatio") * T.bonusAd() end,
            Calc_Omnivamp = function(T, v, c) return v("Omnivamp") end,
        },
        pct = { Calc_Omnivamp = true },
        dmg = { calc = "Calc_Damage", type = "physical" },
        fire = function(T, ctx)
            local p, sp, player = AM.p(T), ctx.sp, ctx.player
            local t = AM.rTarget(T, player, ctx.dir)
            T.vfx("Ambessa_R_Warning", { pos = player.Position, dir = ctx.dir, track = 0.5 })
            if not t then
                T.playAction("spell4_misstorun", 1, ctx.dir, true)
                return
            end
            T.vfx("Ambessa_R_Cas_BlinkDir", { pos = player.Position, dir = ctx.dir })
            T.vfx("Ambessa_R_Cas_Dust", { pos = player.Position })
            local dir = T.dirTo(player.Position, t.Position)
            player.Position = T.room():FindFreeTilePosition(T.room():GetClampedPosition(t.Position + dir * T.lu(AM.R_BEHIND), 20), 0)
            T.stopMoving()
            T.stun(t, sp.dv.Suppress_Duration + sp.dv.Stun_Duration)
            T.vfx("Ambessa_R_Uppercut_Swipe", { model = true, dir = -dir })
            T.vfx("Ambessa_R_Suppress_Icon", { follow = t, height = T.midHeight(t) + 40, track = sp.dv.Suppress_Duration })
            T.vfx("Ambessa_R_Debuff", { follow = t, height = T.midHeight(t), track = sp.dv.Suppress_Duration })
            T.play("sfx_Ambessa_AmbessaRBuffSuppressing_OnBuffCast", 0.9)
            T.playAction("spell4_hit", 1, -dir, false)
            T.channel{ key = "R", seconds = sp.dv.Suppress_Duration, lock = true, onEnd = function(T, ch, reason)
                T.play("sfx_Ambessa_AmbessaRBuffSuppressing_OnBuffDeactivate", 0.8)
                if not T.validTarget(t) then return end
                T.vfx("Ambessa_R_Hurl_Swipe", { pos = t.Position, dir = -dir })
                ctx.hits = {}
                T.hit(ctx, t, 1, { dmg = { calc = "Calc_Damage", type = "physical" } })
                T.stun(t, sp.dv.Stun_Duration)
            end }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = 0, stackLeft = 0 } end,
        onCast = function(T, ctx)
            AM.charge(T)
            local key = ctx.key == "Q" and "Q1" or ctx.key
            AM.window(T, key, ctx.key == "R" and (ctx.sp.cast + ctx.sp.dv.Suppress_Duration) or AM.LOCK)
        end,
        range = function(T, player, r) if AM.p(T).stacks > 0 then return r + D.passive.dv.Attack_Range_Amount end end,
        asBonus = function(T) return AM.p(T).stacks > 0 and D.passive.dv.Attack_Speed or 0 end,
        attackAnim = function(T, n, player, t)
            local crit = T.state().autoCrit
            if AM.p(T).stacks > 0 then
                if crit then return n % 2 == 0 and "crit1chained" or "crit2chained", n % 2 == 0 and "sfx_Ambessa_AmbessaCritAttackChained1" or "sfx_Ambessa_AmbessaCritAttackChained2" end
                return n % 2 == 0 and "attack1chained" or "attack2chained", n % 2 == 0 and "sfx_Ambessa_AmbessaBasicAttackChained1" or "sfx_Ambessa_AmbessaBasicAttackChained2"
            end
            if crit then return "crit2", "sfx_Ambessa_AmbessaCritAttack2" end
            return n % 2 == 0 and "attack1" or "attack2", n % 2 == 0 and "sfx_Ambessa_AmbessaBasicAttack" or "sfx_Ambessa_AmbessaBasicAttack2"
        end,
        onAutoHit = function(T, player, t)
            local p = AM.p(T)
            if p.stacks <= 0 or t.isGrid then return end
            p.stacks = p.stacks - 1
            T.damage(player, t, T.calc(D.passive, "Calc_OnHit_Damage_Flat", 1), "physical")
            T.restoreMana(T.calc(D.passive, "Calc_OnHit_Energy_Refund", 1))
            T.vfx("Ambessa_P_SpecialAttack_Tar", { follow = t, height = T.midHeight(t) })
            T.play("sfx_Ambessa_AmbessaPassiveChainDragCatch", 0.8)
            if p.stacks == 0 then AM.unchargeAll(T) end
        end,
        -- Public Execution's Omnivamp on ability damage
        dealing = function(T, e, dmg, kind, isAuto)
            if not isAuto and T.rank("R") > 0 and dmg > 0 then
                local f = T.calc(D.R, "Calc_Omnivamp", T.rank("R")) * (T.isChampion(e) and 1 or D.R.dv.Omnivamp_MonsterMod)
                T.heal(T.player(), dmg * f)
            end
            return dmg
        end,
        onDamage = function(T)
            local br = AM.p(T).brace
            if br and not br.blocked then
                br.blocked = true
                T.vfx("Ambessa_W_Parry_BlockDamage_Small", { model = true })
                T.play("sfx_Ambessa_AmbessaW_block_small", 0.8)
                T.vo("vo_Ambessa_Spell3DWParry", 0.5)
            end
        end,
        tick = function(T, player)
            local p = AM.p(T)
            if p.stacks > 0 then
                p.stackLeft = p.stackLeft - 1
                if p.stackLeft <= 0 then AM.unchargeAll(T) end
            end
            local br = p.brace
            if br then
                br.left = br.left - 1
                if br.left <= 0 and not T.dashing() then AM.release(T, player) end
            end
            local w = p.win
            if w then
                local f = T.frame()
                if f > w.ends then p.win = nil
                elseif f >= w.lockEnd and not T.locked() then
                    -- a move order, or an attack order (a right-click on an enemy)
                    local S = T.S
                    local to = S.moveTarget
                    if not to and S.clickTarget and (S.clickFrame or -1) >= w.start and T.validTarget(S.clickTarget) then to = S.clickTarget.Position end
                    if to then
                        p.win = nil
                        AM.dash(T, player, w.key, to)
                    end
                end
            end
        end,
        newRoom = function(T)
            local p = AM.p(T)
            p.win, p.brace, p.slamFx = nil, nil, nil
            if p.stacks > 0 then p.readyFx = T.vfx("Ambessa_P_SpecialAttack_Ready_Avatar", { model = true, track = 1e6 }) end
        end,
    },
}) D = kit.def
