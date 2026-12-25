-- Yunara. Numbers from ../reference/league/yunara (scripts/champ_info.py yunara), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local YU = {}
YU.W_WIDTH = 60                    -- centre to edge: the bins give the bead 60 (the wiki 120 is edge to edge)
YU.E_MIN, YU.E_MAX = 225, 450      -- Untouchable Shadow's dash (wiki)
YU.BOUNCE_SPEED = 2500             -- the spread bolts (a guess: the attack's own missile speed)

function YU.p(T) return T.state().p end

-- Unleash: 1 a hit (2 on a champion: a boss or champion monster), 6 s from the last one, then one lost every 0.5 s
function YU.gain(T, n)
    local p, dv = YU.p(T), D.Q.dv
    local before = p.stacks
    p.stacks = math.min(dv.Resource_Max, p.stacks + n)
    p.hold, p.drain = T.frames(dv.Resource_Duration), 0
    if before < dv.Resource_Max and p.stacks >= dv.Resource_Max then
        T.play("sfx_Yunara_YunaraQPassive_buffactivate", 0.5)
        T.vo("vo_Yunara_MaxResource3DQ", 0.3)
    end
end
function YU.stackTick(T)
    local p, dv = YU.p(T), D.Q.dv
    if p.stacks <= 0 then return end
    if p.hold > 0 then p.hold = p.hold - 1; return end
    p.drain = p.drain + 1
    if p.drain >= T.frames(dv.Resource_Loss_Interval) then
        p.drain = 0
        if p.stacks >= dv.Resource_Max then T.play("sfx_Yunara_YunaraQPassive_buffdeactivate", 0.4) end
        p.stacks = p.stacks - dv.Resource_Loss
    end
end

-- Cultivation of Spirit's active: attack speed, more on-hit, a quicker missile, and every attack spreads
function YU.qOn(T, sec)
    local p, sp = YU.p(T), D.Q
    local r = math.max(1, T.rank("Q"))
    p.q = T.frames(sec)
    T.buff("yunaraq", { as = T.calc(sp, "Calc_Attack_Speed", r), seconds = sec,
        onEnd = function() T.play("sfx_Yunara_YunaraQ_buffdeactivate", 0.5); YU.p(T).q = 0
            T.vfxStop(YU.p(T).qBeads); YU.p(T).qBeads = nil end })
    T.vfxStop(p.qFx); T.vfxStop(p.qBeads)
    p.qFx = T.vfx("Yunara_Q_Buff_OnHands", { model = true, track = sec })
    p.qBeads = T.vfx("Yunara_Q_Buff_OnBeads", { model = true, bone = { "Bead1_SKN", "Bead2_SKN", "Bead3_SKN", "Bead4", "Bead5", "Bead6", "Bead7", "Bead8" } })
    T.play("sfx_Yunara_YunaraQ_buffactivate", 0.7)
    T.resetAttack()
end
function YU.spread(T, player, t, crit)
    local sp = D.Q
    local dmg = T.calc(sp, "Calc_Damage_Spread", math.max(1, T.rank("Q")))
    local ctx = { key = "Q", sp = sp, rank = 1, player = player, dir = Vector(1, 0) }
    for _, e in ipairs(T.enemiesNear(t.Position, T.lu(sp.dv.Spread_Radius))) do
        if not e.isGrid and e.Index ~= t.Index and T.validTarget(e) then
            T.launch(ctx, { from = t.Position, target = e, speed = YU.BOUNCE_SPEED, height = 60,
                vfx = crit and "Yunara_Q_AA_Crit_Bounce_Missile" or "Yunara_Q_AA_Bounce_Missile",
                onArrive = function(T, c, x)
                    local d = dmg * (crit and (1 + T.critDamage()) or 1)
                    local hp, mx = T.leagueHp(x)
                    if not T.isChampion(x) and hp < mx * sp.calc.Calc_Minion_Execute_Threshold() then d = d * sp.calc.Calc_Minion_Execute_Amp() end
                    T.damage(player, x, d, "physical")
                    T.vfx(crit and "Yunara_Q_AA_Crit_Bounce_Missile_Tar" or "Yunara_Q_AA_Bounce_Missile_Tar", { follow = x, height = T.midHeight(x) })
                    T.play(crit and "sfx_Yunara_YunaraQBounceCritMissile_OnHit" or "sfx_Yunara_YunaraQBounceMissile_OnHit", 0.4)
                end })
        end
    end
end

-- Arc of Judgment: the bead stops at the first enemy (or 1150): damage and a 99% slow decaying over 1.5 s, then it
-- lingers 1 s, ticking every 0.25 s for Calc_Damage_Per_Second around it. Non-champions take 50/75/100% by level.
function YU.minionMod(T, e) return T.isChampion(e) and 1 or T.calc(D.W, "Calc_Minion_Damage_Mod", 1) end
function YU.bead(T, ctx)
    local p, sp, player = YU.p(T), ctx.sp, ctx.player
    ctx.hits = {}
    T.play("sfx_Yunara_YunaraW_OnMissileLaunch", 0.8)
    local function linger(pos)
        T.play("sfx_Yunara_YunaraW_hitlocation", 0.6)
        p.lingers[#p.lingers + 1] = { pos = pos, rank = ctx.rank, left = T.frames(sp.dv.Linger_Duration), t = 0,
            fx = T.vfx("Yunara_W_Missile_Linger_AoE", { pos = pos, track = sp.dv.Linger_Duration }) }
    end
    local m = T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = sp.speed, width = YU.W_WIDTH, height = 60, vfx = "Yunara_W_Missile",
        onArrive = function(T, c, e)
            T.play("sfx_Yunara_YunaraW_OnHit", 0.8)
            T.hit(c, e, YU.minionMod(T, e), { dmg = { calc = "Calc_Damage_Initial", type = "magic" }, vfx = { hit = "Yunara_W_tar" } })
            if T.validTarget(e) then T.slow(e, sp.dv.Slow_Amount / 2, sp.dv.Slow_Duration) end   -- decaying: about half
            linger(e.Position)
        end })
    m.onEnd = function(T, c, pos) linger(pos) end
end
function YU.lingerTick(T, player)
    local p, sp = YU.p(T), D.W
    for i = #p.lingers, 1, -1 do
        local l = p.lingers[i]
        l.left, l.t = l.left - 1, l.t + 1
        if l.t % T.frames(0.25) == 0 then
            T.vfx("Yunara_W_AoE_Pulse", { pos = l.pos })
            local dmg = T.calc(sp, "Calc_Damage_Per_Second", l.rank) * 0.25
            for _, e in ipairs(T.enemiesNear(l.pos, T.lu(sp.radius))) do
                if not e.isGrid and T.validTarget(e) then T.damage(player, e, dmg * YU.minionMod(T, e), "magic") end
            end
        end
        if l.left <= 0 then T.vfxStop(l.fx); table.remove(p.lingers, i) end
    end
end

-- Arc of Ruin: a laser along the whole 1150 at once, Calc_RW_Damage (by Transcend's rank) and a 99% slow decaying over 1 s
function YU.laser(T, ctx)
    local sp, player = D.R, ctx.player
    local rr = math.max(1, T.rank("R"))
    T.vfx("Yunara_RW_Laser", { pos = player.Position, dir = ctx.dir })
    T.play("sfx_Yunara_YunaraW2_missilelaunch", 0.9)
    ctx.hits = {}
    for _, e in ipairs(T.inLine(player.Position, ctx.dir, T.lu(D.W.range), T.lu(YU.W_WIDTH))) do
        if not e.isGrid then
            T.hit(ctx, e, 1, { dmg = function(T) return T.calc(sp, "Calc_RW_Damage", rr) end, dmgType = "magic", vfx = { hit = "Yunara_RW_Tar" } })
            if T.validTarget(e) then T.slow(e, sp.dv.RW_Slow_Amount / 2, sp.dv.RW_Slow_Duration) end
            T.play("sfx_Yunara_YunaraW2_hit", 0.5)
        end
    end
end

-- Transcendent State: 15 s; Cultivation of Spirit runs free the whole time, W and E become Arc of Ruin and
-- Untouchable Shadow at no cost. Going in and coming out resets Kanmei's Steps and takes 80% off Arc of Judgment.
function YU.swapCds(T)
    local s = T.state().s
    s.E.cd = 0
    s.W.cd = math.floor(s.W.cd * (1 - D.R.dv.RW_CDR))
end
function YU.rEnd(T)
    local p = YU.p(T)
    if not p.r then return end
    p.r = nil
    T.vfxStop(p.rFx); p.rFx = nil
    T.play("sfx_Yunara_YunaraR_OnBuffDeactivate", 0.7)
    YU.swapCds(T)
end
-- the W/E cast times, animations and costs follow the state; W's cast time shortens with bonus attack speed
function YU.specTick(T)
    local p, dv = YU.p(T), D.W.dv
    local f = math.min(1, T.bonusAs() * 100 / dv.Cast_Time_Attack_Speed_Cap)
    if p.r then
        D.W.cast = dv.Cast_Time_Base_Empowered - (dv.Cast_Time_Base_Empowered - dv.Cast_Time_Min_Empowered) * f
        D.W.anim, D.E.anim = "spell4_w", "spell4_e"
    else
        D.W.cast = dv.Cast_Time_Base - (dv.Cast_Time_Base - dv.Cast_Time_Min) * f
        D.W.anim, D.E.anim = "spell2", "spell3"
    end
end
-- Kanmei's Steps' move speed: more while she heads toward a champion (a boss or champion monster)
function YU.eTick(T, player)
    local p = YU.p(T)
    if not p.e then return end
    p.e.left = p.e.left - 1
    if p.e.left <= 0 then p.e = nil; return end
    if p.e.left % 6 ~= 0 then return end
    local b = T.state().buffs and T.state().buffs.yunarae
    if not b then return end
    local toward = false
    local v = player.Velocity
    if v:Length() > 0.5 then
        for _, e in ipairs(T.enemiesNear(player.Position, T.lu(1000))) do
            if not e.isGrid and T.isChampion(e) and v:Dot(e.Position - player.Position) > 0 then toward = true; break end
        end
    end
    local want = T.calc(D.E, toward and "Calc_Move_Speed_Enhanced" or "Calc_Move_Speed", p.e.rank)
    if b.ms ~= want then b.ms = want; T.recache() end
end

local kit = T.define("yunara", {
    base = { hp = 590, hpLvl = 110, regen = 4, regenLvl = 0.55, ad = 55, adLvl = 3, armor = 25, armorLvl = 4.4, mr = 33, mrLvl = 1.1, ms = 325, range = 575, as = 0.65, asLvl = 0.02, windupOffset = 0 },
    mana = { 275, 45, 1.5, 0.15 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle_1", run = "run", death = "death", runSpeed = 351.1,   -- the run clip's own speed (feet) x skin scale
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            attack1 = 0.37, attack1_to_idle = 5.97, attack1_to_run = 2.37, attack2 = 0.37,
            attack2_to_idle = 6, attack2_to_run = 2.33, channel = 0.7, channel_wndup = 1,
            crit1 = 0.37, crit1_to_idle = 6, crit1_to_run = 2.33, crit2 = 0.37,
            crit2_to_idle = 6, crit2_to_run = 1.93, dance_intro = 0.5, dance_loop = 2.43,
            death = 4.03, idle2 = 5.87, idle_1 = 5.37, idlein = 4.63,
            joke_intro = 3.1, joke_loop = 2.7, knockup = 1.03, laugh = 5.03,
            recall = 8.7, recall_winddown = 2.8, respawn = 3.43, run = 4.03,
            run_homeguard = 2.03, run_homeguard_e = 2.03, run_homeguard_in = 1, run_homeguard_torun = 1.27,
            run_in = 0.9, run_slow = 1.03, spell1_attack1 = 0.67, spell1_attack1_to_idle = 5.7,
            spell1_attack1_to_run = 1.93, spell1_attack2 = 0.67, spell1_attack2_to_idle = 5.7, spell1_attack2_to_run = 2.33,
            spell1_crit1 = 1.3, spell1_crit1_to_idle = 5.17, spell1_crit1_to_run = 2.07, spell1_crit2 = 1.3,
            spell1_crit2_to_idle = 5.07, spell1_crit2_to_run = 2.43, spell2 = 1.07, spell2_to_idle = 5.07,
            spell2_to_run = 2.4, spell3 = 1.03, spell3_to_run = 0.97, spell4_e = 0.27,
            spell4_e_long = 0.43, spell4_e_long_to_idle = 5.63, spell4_e_long_to_run = 2.43, spell4_e_to_idle = 5.7,
            spell4_e_to_run = 2.7, spell4_move = 0.97, spell4_move_to_run = 0.4, spell4_nomove = 0.97,
            spell4_nomove_to_idle = 1.93, spell4_w = 1.03, spell4_w_to_idle = 5.17, spell4_w_to_run = 1.93,
            stunned = 2.03, taunt = 6.03,
        },
        impact = { attack1 = 8, attack2 = 8, crit1 = 8, crit2 = 8 },   -- castFrame
    },
    attack = {
        anims = { "attack1", "attack2" },
        snd = { "sfx_Yunara_YunaraBasicAttack", "sfx_Yunara_YunaraBasicAttack2" },
        missile = { vfx = "Yunara_BA_Missile", speed = 2500 },
        hit = "Yunara_BA_Tar",
    },
    greet = "vo_Yunara_FirstEncounter3DGeneral",
    killVo = "vo_Yunara_Kill3DGeneral",
    -- Vow of the First Lands: a crit adds Calc_Damage_Amp of itself as magic damage (onAutoHit)
    passive = {
        name = "Vow of the First Lands",
        calc = {
            Calc_Damage_Amp = function(T, v, c) return 0.1 + 0.001 * T.ap() end,
        },
        pct = { Calc_Damage_Amp = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Cultivation of Spirit: Unleash from attacks (YU.gain / YU.stackTick); the active needs all 8 (YU.qOn, YU.spread)
    Q = {
        name = "Cultivation of Spirit", spell = "YunaraQ",
        kind = "self",
        cd = 0, cost = 30, radius = 300,
        vfx = { cast = "Yunara_Q_Cast" },
        snd = { cast = false, mis = false, hit = false },
        dv = { Resource_Max = 8, Resource_Champion = 2, Resource_Nonchampion = 1, Resource_Loss = 1, Resource_Loss_Interval = 0.5, Resource_Duration = 6, Buff_Duration = 5, Spread_Radius = 300, Spread_AD_Ratio = 0.3, Spread_Lifesteal_Efficacy = 1, Spread_Onhit_Efficacy = 0.3, Attack_Speed = { 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7 }, Damage = { 0, 3, 8, 13, 18, 23, 28 }, Damage_Passive = { 0, 3, 8, 13, 18, 23, 28 } },
        calc = {
            Calc_Passive_Damage = function(T, v, c) return v("Damage_Passive") + 0.2 * T.ap() end,
            Calc_Attack_Speed = function(T, v, c) return v("Attack_Speed") end,
            Calc_Damage = function(T, v, c) return v("Damage") + 0.2 * T.ap() end,
            Calc_Damage_Spread = function(T, v, c) return v("Spread_AD_Ratio") * T.totalAd() end,
            Calc_Minion_Execute_Threshold = function(T, v, c) return 0.3 end,
            Calc_Minion_Execute_Amp = function(T, v, c) return 2.5 end,
        },
        pct = { Calc_Attack_Speed = true, Calc_Minion_Execute_Threshold = true, Calc_Minion_Execute_Amp = true },
        canCast = function(T, ctx) local p = YU.p(T); return not p.r and p.q <= 0 and p.stacks >= ctx.sp.dv.Resource_Max end,
        fire = function(T, ctx)
            YU.p(T).stacks = 0
            YU.qOn(T, ctx.sp.dv.Buff_Duration)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Arc of Judgment (YU.bead, YU.lingerTick) or, transcendent, Arc of Ruin (YU.laser)
    W = {
        name = "League's tooltip text (taken out of the history)", spell = "YunaraW",
        kind = "custom",
        cd = 10, cost = function(T, rank) return YU.p(T).r and 0 or 60 end, cast = 0.45, anim = "spell2", range = 1150, radius = 150, speed = 2150,
        snd = { cast = false, mis = false, hit = false },
        dv = { Cast_Time_Base = 0.45, Cast_Time_Min = 0.225, Cast_Time_Attack_Speed_Cap = 100, Cast_Time_Base_Empowered = 0.6, Cast_Time_Min_Empowered = 0.45, Cast_Time_Attack_Speed_Cap_Empowered = 100, Linger_Duration = 1, Damage = { 15, 55, 95, 135, 175, 215, 255 }, ADRatio = 0.85, APRatio = 0.5, DPS_Modifier = 0.6, Slow_Duration = 1.5, Slow_Amount = 0.99, Minion_Execute_Tick_Count = 6 },
        calc = {
            Calc_Damage_Initial = function(T, v, c) return v("Damage") + v("ADRatio") * T.bonusAd() + v("APRatio") * T.ap() end,
            Calc_Damage_Per_Second = function(T, v, c) return (c("Calc_Damage_Initial")) * (v("DPS_Modifier")) end,
            Calc_Slow = function(T, v, c) return v("Slow_Amount") end,
            Calc_Minion_Damage_Mod = function(T, v, c) return T.breakpoints(0.5, 0, { { 9, 0, 0.25 }, { 13, 0, 0.25 } }) end,
            Calc_RW_Damage = function(T, v, c) return T.calc(D.R, "Calc_RW_Damage", math.max(1, T.rank("R"))) end,
            Calc_RW_Slow_Amount = function(T, v, c) return D.R.dv.RW_Slow_Amount end,
            RW_Slow_Duration = function(T, v, c) return D.R.dv.RW_Slow_Duration end,
        },
        pct = { Calc_Slow = true, Calc_Minion_Damage_Mod = true, Calc_RW_Slow_Amount = true },
        dmg = { calc = "Calc_Damage_Initial", type = "magic" },
        fire = function(T, ctx)
            local r = YU.p(T).r
            T.vo(r and "vo_Yunara_YunaraW2_cast3D" or "vo_Yunara_YunaraW_cast3D", 0.3)
            if r then YU.laser(T, ctx) else YU.bead(T, ctx) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Kanmei's Steps (ghosted, move speed; YU.eTick) or, transcendent, Untouchable Shadow (a 225-450 dash, attack reset)
    E = {
        name = "Kanmei's Steps | Untouchable Shadow", spell = "YunaraE",
        kind = "custom",
        cd = 9, cost = function(T, rank) return YU.p(T).r and 0 or 40 end, anim = "spell3", range = 450,
        snd = { cast = false, mis = false, hit = false },
        dv = { Buff_Duration = 1.5, Move_Speed = { 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55 }, Move_Speed_Modifier = 1.5 },
        calc = {
            Calc_Move_Speed = function(T, v, c) return v("Move_Speed") end,
            Calc_Move_Speed_Enhanced = function(T, v, c) return (c("Calc_Move_Speed")) * (v("Move_Speed_Modifier")) end,
        },
        pct = { Calc_Move_Speed = true, Calc_Move_Speed_Enhanced = true },
        fire = function(T, ctx)
            local p, sp, player = YU.p(T), ctx.sp, ctx.player
            T.vo(p.r and "vo_Yunara_YunaraE2_cast3D" or "vo_Yunara_YunaraE_cast3D", 0.3)
            if p.r then
                local d = (ctx.point or player.Position) - player.Position
                local len = math.max(T.lu(YU.E_MIN), math.min(T.lu(YU.E_MAX), d:Length()))
                local to = T.room():GetClampedPosition(player.Position + ctx.dir * len, 10)
                T.play("sfx_Yunara_YunaraE2_cast", 0.7)
                T.play("sfx_Yunara_YunaraE2_dash_cast", 0.8)
                T.vfx("Yunara_RE_ShortDash", { model = true, dir = ctx.dir })
                T.dash(ctx, to, T.val(D.R.dv.RE_Dash_Speed, math.max(1, T.rank("R"))), { onEnd = function(T)
                    T.vfx("Yunara_RE_FlipKick", { model = true })
                    T.play("sfx_Yunara_YunaraE2_beads", 0.5)
                    T.resetAttack()
                end })
                return
            end
            local sec = sp.dv.Buff_Duration
            T.play("sfx_Yunara_YunaraE_cast", 0.8)
            T.endBuff("yunarae")
            local fx = { T.vfx("Yunara_E_SpeedBuff", { model = true }),
                         T.vfx("Yunara_E_SpeedBuff_OnFeet", { model = true, bone = { "L_Buffbone_Glb_Foot_Loc", "R_Buffbone_Glb_Foot_Loc" } }) }
            T.buff("yunarae", { ms = T.calc(sp, "Calc_Move_Speed", ctx.rank), seconds = sec,
                onEnd = function() for _, f in pairs(fx) do T.vfxStop(f) end end })
            p.e = { left = T.frames(sec), rank = ctx.rank }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Transcend One's Self: YU.rEnd, YU.swapCds, YU.specTick
    R = {
        name = "Transcend One's Self", spell = "YunaraR",
        kind = "self",
        cd = { 100, 100, 90, 80, 70, 60, 50 }, cost = 100, anim = "spell4_nomove",
        vfx = { cast = "Yunara_R_Cast" },
        snd = { cast = "sfx_Yunara_YunaraR_buffactivate", mis = false, hit = false },
        vo = "vo_Yunara_YunaraR_cast3D", voChance = 0.7,
        dv = { Buff_Duration = 15, RW_Damage_Base = { 160, 160, 320, 480, 640, 800, 960 }, RW_ADRatio = 1.2, RW_APRatio = 0.75, RW_Slow_Duration = 1, RW_Slow_Amount = 0.99, RE_Dash_Speed = { 1200, 1350, 1500, 1650, 1800, 1950, 2100 }, RW_CDR = 0.8 },
        calc = {
            Calc_RW_Damage = function(T, v, c) return v("RW_Damage_Base") + v("RW_ADRatio") * T.bonusAd() + v("RW_APRatio") * T.ap() end,
            Calc_RW_Slow_Amount = function(T, v, c) return v("RW_Slow_Amount") end,
            Calc_RW_Cooldown_Reduction = function(T, v, c) return v("RW_CDR") end,
        },
        pct = { Calc_RW_Slow_Amount = true, Calc_RW_Cooldown_Reduction = true },
        fire = function(T, ctx)
            local p, sp = YU.p(T), ctx.sp
            local sec = sp.dv.Buff_Duration
            p.r = T.frames(sec)
            T.play("sfx_Yunara_YunaraR_OnBuffActivate", 0.8)
            T.vfxStop(p.rFx)
            p.rFx = T.vfx("Yunara_R_Buff_OnBase", { model = true, track = sec })
            YU.swapCds(T)
            YU.qOn(T, sec)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = 0, hold = 0, drain = 0, q = 0, lingers = {} } end,
        tick = function(T, player)
            local p = YU.p(T)
            YU.stackTick(T)
            if p.q > 0 then p.q = p.q - 1 end
            if p.r then
                p.r = p.r - 1
                if p.r <= 0 then YU.rEnd(T) end
            end
            YU.specTick(T)
            YU.eTick(T, player)
            YU.lingerTick(T, player)
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            if t.isGrid then return end
            local p, sp = YU.p(T), D.Q
            local r = T.rank("Q")
            if crit then T.damage(player, t, dealt * T.calc(D.passive, "Calc_Damage_Amp", 1), "magic") end
            if r > 0 then T.damage(player, t, T.calc(sp, "Calc_Passive_Damage", r), "magic") end
            if p.q > 0 then
                if r > 0 then T.damage(player, t, T.calc(sp, "Calc_Damage", r), "magic") end
                YU.spread(T, player, t, crit)
            else
                YU.gain(T, T.isChampion(t) and sp.dv.Resource_Champion or sp.dv.Resource_Nonchampion)
            end
        end,
        attackAnim = function(T, n, player, t)
            if YU.p(T).q > 0 then
                if n % 2 == 1 then return "spell1_attack2", "sfx_Yunara_YunaraQAttack2" end
                return "spell1_attack1", "sfx_Yunara_YunaraQAttack"
            end
        end,
        autoMissile = function(T, sw) if YU.p(T).q > 0 then return "Yunara_Q_AA_Missile" end end,
        autoHitVfx = function(T, crit)
            if YU.p(T).q > 0 then return crit and "Yunara_Q_AA_Crit_Tar" or "Yunara_Q_AA_Tar" end
            if crit then return "Yunara_P_BA_Crit_Tar" end
        end,
        ghost = function(T) local K = T.state(); return K ~= nil and K.p.e ~= nil end,
        slotText = function(T, key) if key == "Q" then local K = T.state(); if K and K.p.q <= 0 then return tostring(K.p.stacks) end end end,
        newRoom = function(T)
            local p = YU.p(T)
            for _, l in ipairs(p.lingers) do T.vfxStop(l.fx) end
            p.lingers = {}
        end,
    },
}) D = kit.def
