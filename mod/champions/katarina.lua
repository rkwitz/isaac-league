-- Katarina. Numbers from ../reference/league/katarina (scripts/champ_info.py katarina), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local KA = {}
KA.PICKUP = 150   -- how close she must come to a landed Dagger (no number in the bins; League's own is about this)

-- a Dagger thrown to pos, landing after `delay` s and lying there DaggerDuration s
function KA.dagger(pos, delay)
    local p = T.state().p
    local room = Game():GetRoom()
    pos = room:GetClampedPosition(pos, 10)
    local fx = T.vfx("Katarina_W_Indicator_Enemy", { pos = pos, track = delay })
    p.daggers[#p.daggers + 1] = { pos = pos, landF = T.frame() + T.frames(delay), fx = fx }
end

-- picking one up: a slash through everything within DaggerRadius and most of Shunpo's cooldown back
function KA.pickup(player, d)
    local p = T.state().p
    T.vfxStop(d.fx)
    T.vfx("Katarina_Dagger_PickUp_Cas", { model = true })
    T.play("sfx_Katarina_Dagger_PickUpPBAoE_Cast", 0.9)
    T.playAction("katarina_spell2", 1, nil, true)
    local dv = D.passive.dv
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(dv.DaggerRadius))) do
        T.damage(player, e, T.calc(D.passive, "TotalDamage", 1), "magic")
        T.vfx("Katarina_Dagger_PickUp_Tar", { follow = e, height = T.midHeight(e) })
    end
    local r = T.rank("E")
    local st = T.state().s.E
    if r > 0 and st.cd > 0 then
        st.cd = math.max(0, st.cd - T.frames(T.calc(D.E, "TooltipDaggerReduction", r) * T.val(D.E.cd, r)))
        T.vfx("katarina_spell_refresh_indicator", { model = true })
    end
end

-- Shunpo's target near the cursor: a landed Dagger first, then an enemy (champions before the rest)
function KA.eTarget(point, from)
    local p = T.state().p
    local reach = T.lu(D.E.dv.SearchRadius)
    local best, bd
    for _, d in ipairs(p.daggers) do
        local dd = d.pos:Distance(point)
        if T.frame() >= d.landF and dd <= reach and from:Distance(d.pos) <= T.lu(D.E.dv.DaggerRange) + reach and (not bd or dd < bd) then best, bd = d.pos, dd end
    end
    if best then return best, nil end
    local champ
    for _, e in ipairs(T.enemiesNear(point, reach)) do
        if from:Distance(e.Position) <= T.lu(D.E.range) + reach then
            local dd = e.Position:Distance(point)
            local c = T.isChampion(e)
            if not best or (c and not champ) or (c == champ and dd < bd) then best, bd, champ = e, dd, c end
        end
    end
    if best then return best.Position, best end
end

function KA.nearest(pos, px, n, avoid)
    local list = {}
    for _, e in ipairs(T.enemiesNear(pos, px)) do
        if not (avoid and avoid[GetPtrHash(e)]) then list[#list + 1] = e end
    end
    table.sort(list, function(a, b)
        local ca, cb = T.isChampion(a), T.isChampion(b)
        if ca ~= cb then return ca end
        return a.Position:Distance(pos) < b.Position:Distance(pos)
    end)
    local out = {}
    for i = 1, math.min(n, #list) do out[i] = list[i] end
    return out
end

local kit = T.define("katarina", {
    base = { hp = 672, hpLvl = 108, regen = 7.5, regenLvl = 0.7, ad = 58, adLvl = 3.2, armor = 32, armorLvl = 4.7, mr = 32, mrLvl = 2.05, ms = 335, range = 125, as = 0.658, asLvl = 0.0274, windupOffset = -0.15 },
    anims = {
        idle = "katarina_idle1", run = "katarina_run", death = "katarina_death", runSpeed = 409,   -- the run clip's own speed (feet) x skin scale
        spawn = "katarina_idle1",   -- played in the recall arrival beam
        len = {
            katarina_attack1 = 1.53, katarina_attack2 = 1.53, katarina_channel = 1.03, katarina_channel_windup = 1.03,
            katarina_crit = 1.53, katarina_dance = 7.57, katarina_death = 1.37, katarina_idle1 = 1,
            katarina_idle2 = 4.03, katarina_idle_in = 0.8, katarina_joke = 4.03, katarina_laugh = 2.03,
            katarina_recall = 9.47, katarina_run = 0.83, katarina_run_haste = 0.57, katarina_spell1 = 1.03,
            katarina_spell2 = 0.53, katarina_spell2_throw = 0.4, katarina_spell3 = 0.33, katarina_spell4 = 0.83,
            katarina_taunt = 3.47,
        },
        impact = { katarina_attack1 = 9, katarina_attack2 = 9, katarina_crit = 9 },   -- castFrame
    },
    attack = {
        anims = { "katarina_attack1", "katarina_attack2" }, crit = "katarina_crit",
        snd = { "sfx_Katarina_KatarinaBasicAttack", "sfx_Katarina_KatarinaBasicAttack2" },
        hit = "Katarina_BA_Tar", critHit = "Katarina_Crit",
    },
    greet = "vo_Katarina_Move2DStandard",
    killVo = "vo_Katarina_Laugh3DGeneral",
    -- Voracity: Daggers she throws lie on the ground for DaggerDuration s; walking over one (KA.pickup) slashes
    -- everything within DaggerRadius and takes 78-96% of Shunpo's cooldown off. A champion she kills takes ResetCDR s
    -- off all her cooldowns.
    passive = {
        name = "Voracity",
        dv = { ResetWindow = 3, ResetCDR = 15, DaggerRadius = 340, DaggerDuration = 4, BonusADRatio = 0.6 },
        calc = {
            TotalDamage = function(T, v, c) return T.levelTable({ 68.1846, 72.1385, 76.8615, 82.3538, 88.6154, 95.6462, 103.4462, 112.0154, 121.3538, 131.4615, 142.3385, 153.9846, 166.4, 179.5846, 193.5385, 208.2615, 223.7538, 240.0154 }) + v("BonusADRatio") * T.bonusAd() + (T.breakpoints(0.7, 0, { { 6, 0, 0.1 }, { 11, 0, 0.1 }, { 16, 0, 0.1 } })) * T.ap() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bouncing Blade: a Dagger (1600) at an enemy within 625, then on to up to MaxBounces more within BounceRadius
    -- (0.15 s a hop); it lands BounceOffset behind the first target 1.023 s after hitting it
    Q = {
        name = "Bouncing Blade", spell = "KatarinaQ",
        kind = "target",
        cd = { 12, 11, 10, 9, 8, 7, 7 }, cast = 0.25, anim = "katarina_spell1", range = 625, radius = 100, width = 60, speed = 1600,
        vfx = { mis = "Katarina_Q_mis", hit = "Katarina_Q_tar" },
        dv = { BaseDamage = { 45, 80, 115, 150, 185, 220, 255 }, BounceOffset = 350, BounceRadius = 450, MaxBounces = 2, QAPRatio = 0.4, HopTime = 0.15, LandTime = 1.023 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("QAPRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { mis = false, hit = "sfx_Katarina_Katarina_Q_OnHit" },
        vo = "vo_Katarina_KatarinaQ_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local first = ctx.target
            T.play("sfx_Katarina_KatarinaQ_OnMissileLaunch", 0.8)
            T.launch(ctx, { target = first, speed = sp.speed, vfx = "Katarina_Q_mis", height = 60, onArrive = function(T, c, e)
                local hit = { [GetPtrHash(e)] = true }
                T.hit(c, e, 1, sp)
                local away = e.Position - player.Position
                away = away:Length() > 0.01 and away:Normalized() or ctx.dir
                KA.dagger(e.Position + away * T.lu(sp.dv.BounceOffset), sp.dv.LandTime)
                T.play("sfx_Katarina_KatarinaQdaggerarc_OnMissileLaunch", 0.6)
                local from, n = e, 0
                local function hop()
                    if n >= sp.dv.MaxBounces or not T.validTarget(from) then return end
                    local nxt = KA.nearest(from.Position, T.lu(sp.dv.BounceRadius), 1, hit)[1]
                    if not nxt then return end
                    n = n + 1
                    hit[GetPtrHash(nxt)] = true
                    local d = from.Position:Distance(nxt.Position)
                    T.launch(c, { from = from.Position, target = nxt, speed = math.max(sp.speed, d / T.lu(1) / sp.dv.HopTime), vfx = "Katarina_Q_mis", height = 60,
                        onArrive = function(T, c2, e2) T.hit(c2, e2, 1, sp); from = e2; hop() end })
                end
                hop()
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Preparation: a Dagger tossed straight up lands where she stood after MovespeedDuration s; meanwhile she gets
    -- MovespeedAmount% move speed, fading to nothing
    W = {
        name = "Preparation", spell = "KatarinaW",
        kind = "self",
        cd = { 16, 15, 14, 13, 12, 11, 11 }, cast = 0.25,
        dv = { MovespeedDuration = 1.25, MovespeedAmount = { 40, 50, 60, 70, 80, 90, 100 } },
        snd = { cast = "sfx_Katarina_KatarinaW_OnCast", mis = false, hit = false },
        vo = "vo_Katarina_KatarinaW_cast3D",
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            local secs = sp.dv.MovespeedDuration
            T.vfx("Katarina_W_Missile_TopArc", { pos = ctx.player.Position, track = secs, height = 60 })
            KA.dagger(ctx.player.Position, secs)
            p.wMs, p.wLeft, p.wTotal = T.val(sp.dv.MovespeedAmount, ctx.rank) / 100, T.frames(secs), T.frames(secs)
            T.vfx("Katarina_W_SpeedBoost", { model = true, track = secs })
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Shunpo: blinks next to a Dagger or an enemy near the cursor (725, Daggers 800); the nearest enemy within
    -- SearchRadius takes TotalDamage magic and her attack resets. She lands on the cursor's side of the target, close
    -- enough to a Dagger to pick it up.
    E = {
        name = "Shunpo", spell = "KatarinaEWrapper",
        kind = "circle",
        cd = { 12, 12, 11, 10, 9, 8, 8 }, cast = 0.15, anim = "katarina_spell3", range = 725, radius = 150,
        dv = { BaseDamage = { 10, 20, 30, 40, 50, 60, 70 }, DataCooldown = { 13, 12, 11, 10, 9, 8, 7 }, EADRatio = 0.4, EAPRatio = 0.25, SearchRadius = 225, DaggerRange = 800 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("EAPRatio") * T.ap() + v("EADRatio") * T.totalAd() end,
            TooltipDaggerReduction = function(T, v, c) return T.breakpoints(0.78, 0, { { 6, 0, 0.06 }, { 11, 0, 0.06 }, { 16, 0, 0.06 }, { 21, 0, 0.04 } }) end,
            DaggerCooldownReduction = function(T, v, c) return c("TooltipDaggerReduction") * v("DataCooldown") end,
        },
        pct = { TooltipDaggerReduction = true },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { mis = false, hit = false },
        canCast = function(T, ctx) return KA.eTarget(ctx.point, ctx.player.Position) ~= nil end,
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local at, unit = KA.eTarget(ctx.point, player.Position)
            if not at then return end
            local off = ctx.point - at
            if off:Length() > T.lu(KA.PICKUP - 25) then off = off:Resized(T.lu(KA.PICKUP - 25)) end
            if unit and off:Length() < T.lu(60) then off = (at - player.Position):Resized(T.lu(60)) end
            local to = Game():GetRoom():GetClampedPosition(at + off, 10)
            T.vfx("Katarina_E_Beam", { pos = player.Position })
            T.play(unit and "sfx_Katarina_KatarinaE_OnCast" or "sfx_Katarina_KatarinaEDagger_OnCast", 0.9)
            player.Position = to
            player.Velocity = Vector(0, 0)
            T.vfx("Katarina_E_Beam", { pos = to })
            local victim = KA.nearest(to, T.lu(sp.dv.SearchRadius), 1)[1]
            if victim then
                T.hit(ctx, victim, 1, { dmg = sp.dmg, vfx = { hit = "Katarina_E_Tar" }, snd = { hit = false } })
                T.S.attackTarget = victim
            end
            T.S.attackCooldown = 0
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Death Lotus: a 2.5 s channel (moving or casting ends it) throwing a knife (2400) six times a second at the 3
    -- nearest enemies within 550, each for DamageCalc magic plus ADDamageCalc physical. League throws them at champions
    -- only; here champions come first and other enemies fill in, or the ult would rarely have a target. (The 25-50%
    -- on-hit and Grievous Wounds have nothing to act on here.)
    R = {
        name = "Death Lotus", spell = "KatarinaR",
        kind = "self",
        cd = { 75, 75, 60, 45, 0, 0, 0 }, range = 550, radius = 550, speed = 2400,
        dv = { DamagePerTick = { 12.5, 25, 37.5, 50, 62.5, 75, 87.5 }, TicksPerSecond = 6, Duration = 2.5, GrievousDuration = 3, GrievousAmount = 0.4, OnHitRatio = { 0.2, 0.25, 0.3, 0.35, 0.4, 0.45, 0.5 }, RAPRatio = 0.19, Targets = 3, CastRange = 500 },
        calc = {
            DamageCalc = function(T, v, c) return v("DamagePerTick") + v("RAPRatio") * T.ap() end,
            TotalDamageCalc = function(T, v, c) return (c("DamageCalc")) * ((v("TicksPerSecond")) * (v("Duration"))) end,
            ADDamageCalc = function(T, v, c) return (((0.16) * ((1 + 3.125 * T.bonusAs())))) * T.bonusAd() end,
            TotalADDamageCalc = function(T, v, c) return (c("ADDamageCalc")) * ((v("TicksPerSecond")) * (v("Duration"))) end,
        },
        snd = { cast = "sfx_Katarina_KatarinaR_OnCast", mis = false, hit = false },
        vo = "vo_Katarina_KatarinaR_cast3D",
        canCast = function(T, ctx) return #T.enemiesNear(ctx.player.Position, T.lu(ctx.sp.dv.CastRange)) > 0 end,
        fire = function(T, ctx)
            local sp, player, r = ctx.sp, ctx.player, ctx.rank
            local start = player.Position
            local fx = { T.vfx("Katarina_R_cas", { model = true, track = sp.dv.Duration }),
                T.vfx("Katarina_R_Indicator_Ring", { follow = player, track = sp.dv.Duration }) }
            local every, t = T.frames(1 / sp.dv.TicksPerSecond), 0
            T.channel({ seconds = sp.dv.Duration, anim = "katarina_spell4", key = "R",
                onTick = function(T, ch)
                    if player.Position:Distance(start) > 6 then T.endChannel("moved"); return end
                    t = t - 1
                    if t > 0 then return end
                    t = every
                    for _, e in ipairs(KA.nearest(player.Position, T.lu(sp.radius), sp.dv.Targets)) do
                        T.launch(ctx, { target = e, speed = sp.speed, vfx = "Katarina_R_mis", height = 60, onArrive = function(T, c, x)
                            T.damage(player, x, T.calc(sp, "DamageCalc", r), "magic")
                            T.damage(player, x, T.calc(sp, "ADDamageCalc", r), "physical")
                            T.vfx("Katarina_R_Tar", { follow = x, height = T.midHeight(x) })
                            T.play("sfx_Katarina_KatarinaRmis_OnHit", 0.5)
                        end })
                    end
                end,
                onEnd = function(T, ch, reason)
                    for _, f in ipairs(fx) do T.vfxStop(f) end
                    T.vfx(reason and "Katarina_R_ChannelStop" or "Katarina_R_Success", { model = true })
                    T.play("sfx_Katarina_KatarinaRSound_OnBuffDeactivate", 0.7)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { daggers = {} } end,
        speedMult = function(T)
            local p = T.state().p
            if p.wLeft and p.wLeft > 0 then return 1 + p.wMs * p.wLeft / p.wTotal end
            return 1
        end,
        onKill = function(T, player, npc)
            if not T.isChampion(npc) then return end
            local K = T.state()
            for _, k in ipairs({ "Q", "W", "E", "R" }) do
                local st = K.s[k]
                if st and st.cd > 0 then st.cd = math.max(0, st.cd - T.frames(D.passive.dv.ResetCDR)) end
            end
            T.play("sfx_Katarina_KatarinaPassive_buffactivate", 0.8)
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.wLeft and p.wLeft > 0 then
                p.wLeft = p.wLeft - 1
                if p.wLeft % 5 == 0 then T.recache() end
            end
            local now = T.frame()
            for i = #p.daggers, 1, -1 do
                local d = p.daggers[i]
                if not d.landed and now >= d.landF then
                    d.landed = true
                    T.vfxStop(d.fx)
                    d.fx = T.vfx("Katarina_Dagger_Ground_Indicator", { pos = d.pos, track = D.passive.dv.DaggerDuration })
                    T.vfx("Katarina_Q_Dagger_Land_Stone", { pos = d.pos })
                    T.play("sfx_Katarina_Q_dagger_land_stone", 0.6)
                end
                if d.landed then
                    if player.Position:Distance(d.pos) <= T.lu(KA.PICKUP) and not T.dashing() then
                        table.remove(p.daggers, i)
                        KA.pickup(player, d)
                    elseif now >= d.landF + T.frames(D.passive.dv.DaggerDuration) then
                        table.remove(p.daggers, i)
                        T.vfxStop(d.fx)
                        T.vfx("Katarina_Dagger_Ground_Indicator_Death", { pos = d.pos })
                        T.play("sfx_Katarina_Dagger_GroundIndicator_death", 0.5)
                    end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.daggers, p.wLeft = {}, 0
        end,
    },
}) D = kit.def
