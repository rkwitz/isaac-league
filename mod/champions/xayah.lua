-- Xayah. Numbers from ../reference/league/xayah (scripts/champ_info.py xayah), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local XA = {}
XA.P_RANGE, XA.P_SPEED, XA.P_WIDTH = 1000, 4000, 60      -- XayahPassiveAttack: the empowered feather flies on to 1000
XA.Q_SPEED, XA.Q_GAP, XA.Q_SIDE = 3500, 0.25, 50         -- Missile1/2DelaySpeed, Missile2DelayTime - Missile1DelayTime; wiki: one from each side
XA.E_SPEED, XA.E_WIDTH, XA.E_FLOOR = 4000, 80, 0.1       -- XayahEMissile; wiki: falls to 10% after many feathers
XA.R_UP, XA.R_FEATHERS, XA.R_CONE, XA.R_RANGE, XA.R_WIDTH = 1.5, 5, 30, 1100, 20   -- tooltip 1.5 s; wiki: 5 feathers in 30 degrees; XayahRMissile

-- Feathers lie where they land for PFeatherDuration seconds, waiting for Bladecaller
function XA.feather(T, pos)
    local p, dv = T.state().p, D.passive.dv
    pos = T.room():GetClampedPosition(pos, 10)
    p.feathers[#p.feathers + 1] = { pos = pos, left = T.frames(dv.PFeatherDuration),
                                    fx = T.vfx("Xayah_Passive_Dagger_Mark8s", { pos = pos, track = dv.PFeatherDuration }) }
    T.playKnown("sfx_Xayah_XayahPassiveAttack_feather_dirt", 0.4)
end

-- Clean Cuts: an ability gives 3 empowered attacks (5 at most) for 8 s
function XA.stack(T)
    local p, dv = T.state().p, D.passive.dv
    p.pst = math.min(dv.PStackMax, p.pst + dv.PStacksPerCast)
    p.pLeft = T.frames(dv.PEmpoweredDuration)
    if not p.pfx then p.pfx = T.vfx("Xayah_Passive_Ready_weapon", { model = true, track = 600 }) end
end
function XA.passPct(T) return T.breakpoints(D.passive.dv.PDamageFalloffMin, 0, { { 7, 0, 0.1 }, { 13, 0, 0.1 } }) end

-- Bladecaller: every feather flies back to her; an enemy takes FeatherDamage from each, 5% less for each feather
-- before it (10% at least), half off champions, and 3 feathers root it
function XA.recall(T, ctx)
    local p, sp, player = T.state().p, ctx.sp, ctx.player
    local count = {}
    local dmg = T.calc(sp, "FeatherDamage", ctx.rank)
    T.play("sfx_Xayah_XayahE_feather_pullout", 0.8)
    for _, f in ipairs(p.feathers) do
        T.vfxStop(f.fx)
        local d = player.Position - f.pos
        local len = math.max(1, d:Length() / T.lu(1))
        local c = { key = "E", sp = sp, rank = ctx.rank, player = player, dir = d:Normalized(), hits = {} }
        local m = T.launch(c, { from = f.pos, dir = c.dir, range = len, speed = XA.E_SPEED, width = XA.E_WIDTH, vfx = "Xayah_E_Mis", height = 40, pierce = true,
            spec = { onHit = function(T, cc, e)
                if e.isGrid or not T.validTarget(e) then return end
                local h = GetPtrHash(e)
                count[h] = (count[h] or 0) + 1
                local n = count[h]
                local mult = math.max(XA.E_FLOOR, 1 - sp.dv.FeatherFalloff * (n - 1)) * (T.isChampion(e) and 1 or sp.dv.MinionMultiplier)
                T.damage(player, e, dmg * mult, "physical", true)
                T.vfx("Xayah_E_tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Xayah_XayahE_feather_hit", 0.6)
                if n == sp.dv.FeatherThreshold then
                    T.root(e, sp.dv.RootDuration)
                    T.vfx("Xayah_E_Root_Tar", { follow = e, track = sp.dv.RootDuration })
                    T.vfx("Xayah_DaggerReturn_RootSuccess", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Xayah_XayahE_root_hit", 0.9)
                    T.vo("vo_Xayah_Spell3DERoot", 0.5)
                end
            end } })
        m.onEnd = function(T) T.play("sfx_Xayah_XayahE_feather_catch", 0.4) end
    end
    T.play("sfx_Xayah_XayahE_feather_launch", 0.8)
    p.feathers = {}
end

local kit = T.define("xayah", {
    base = { hp = 630, hpLvl = 107, regen = 3.25, regenLvl = 0.75, ad = 60, adLvl = 3.5, armor = 25, armorLvl = 4.2, mr = 33, mrLvl = 1.1, ms = 330, range = 525, as = 0.658, asLvl = 0.039, windupOffset = 0 },
    mana = { 340, 40, 1.65, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "xayah_idle", run = "xayah_run", death = "xayah_death", runSpeed = 329.3,   -- the run clip's own speed (feet) x skin scale
        spawn = "xayah_respawn",   -- played in the recall arrival beam
        len = {
            xayah_attack1 = 2.5, xayah_attack2 = 2.5, xayah_attack3 = 2.5, xayah_channel = 1.03,
            xayah_channel_windup = 1.37, xayah_crit = 2.5, xayah_crit1 = 2.5, xayah_crit2 = 2.5,
            xayah_dance = 1.83, xayah_dance_loop = 8, xayah_death = 3.6, xayah_duo_dance_into = 1.23,
            xayah_duo_dance_loop = 8.5, xayah_duo_recall = 7.13, xayah_duo_recall_into = 1.57, xayah_duo_recall_ready = 8.67,
            xayah_idle = 8.03, xayah_idle2 = 8.87, xayah_idle_torun = 0.43, xayah_idlein = 6.8,
            xayah_idlein_torun = 0.43, xayah_idlein_torun_fast = 0.43, xayah_joke = 9.33, xayah_laugh = 4.17,
            xayah_recall = 9.33, xayah_respawn = 3.7, xayah_run = 0.9, xayah_run_fast = 0.9,
            xayah_run_haste = 1.73, xayah_run_slow = 0.9, xayah_spell1 = 0.37, xayah_spell1_2idle = 2,
            xayah_spell1_2run = 0.97, xayah_spell1_2runfast = 0.97, xayah_spell2 = 0.43, xayah_spell2_to_idle = 2.3,
            xayah_spell2_to_runbase = 0.17, xayah_spell2_to_runfast = 0.17, xayah_spell3 = 0.57, xayah_spell3_2idle = 2.8,
            xayah_spell3_2run = 0.8, xayah_spell3_2runfast = 0.8, xayah_spell4_2idle = 2.23, xayah_spell4_2run = 1,
            xayah_spell4_2run_fast = 1, xayah_spell4_base = 1.17, xayah_spell4_lft180 = 1.17, xayah_spell4_lft90 = 1.17,
            xayah_spell4_rgt180 = 1.17, xayah_spell4_rgt90 = 1.17, xayah_taunt = 7.63, xayah_wingturn = 0.47,
            xayah_wingturn_lft = 0.43, xayah_wingturn_lft_small = 0.43, xayah_wingturn_rgt = 0.43, xayah_wingturn_rgt_small = 0.43,
        },
        impact = { xayah_attack1 = 6, xayah_attack2 = 6, xayah_attack3 = 6, xayah_crit = 6 },   -- castFrame
    },
    attack = {
        anims = { "xayah_attack1", "xayah_attack2", "xayah_attack3" }, crit = "xayah_crit",
        snd = { "sfx_Xayah_XayahBasicAttack" },
        missile = { vfx = "Xayah_BA_Mis", speed = 2500 },
        hit = "Xayah_BA_Hit_Tar", critHit = "Xayah_BA_Hit_Tar_Crit",
    },
    greet = "vo_Xayah_Move2DFirst",
    killVo = "vo_Xayah_Kill3DGeneral",
    -- Clean Cuts: after an ability her next 3 attacks (5 at most, 8 s) fly on through the target to 1000, dealing
    -- f16 of the attack to everything else on the way, and drop a Feather where they stop (6 s)
    passive = {
        name = "Clean Cuts",
        dv = { PFeatherDuration = 6, PFeatherSpacingMin = 25, PFeatherSpacingMax = 40, PDamageFalloffMax = 0.55, PEmpoweredDuration = 8, PStacksPerCast = 3, PStackMax = 5, PDamageFalloffMin = 0.35, PDamageFalloffMid = 0.45 },
        calc = {
            f14 = function(T, v, c) return v("PStacksPerCast") end,
            f16 = function(T, v, c) return XA.passPct(T) end,
            f12 = function(T, v, c) return v("PFeatherDuration") end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Double Daggers: two daggers, one from each side, 0.25 s apart, out to 1100 (3500, 50 wide) through everything:
    -- TotalDamage to the first enemy each hits, MultiHitDamage after; a Feather where each stops
    Q = {
        name = "Double Daggers", spell = "XayahQ",
        kind = "line",
        cd = { 10, 10, 9.5, 9, 8.5, 8, 6 }, cost = 35, cast = 0.25, anim = "xayah_spell1", range = 1100, width = 50,
        snd = { mis = false, hit = false },
        vo = "vo_Xayah_XayahQ_cast3D",
        vfx = { cast = "Xayah_Q_cas_handGlow" },
        canCast = function(T, ctx) return T.state().p.rLeft <= 0 end,
        dv = { BaseDamage = { 30, 45, 60, 75, 90, 105, 120 }, MultiHitRatio = 0.5, StartingCastTime = 0.25, MinCastTime = { 0, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1 }, ASpeedCastTimeScalarPerHundrethSecond = { 0, 0.07, 0.07, 0.07, 0.07, 0.07, 0.07 }, Missile1DelayTime = 0.334, Missile2DelayTime = 0.584, Missile1DelaySpeed = 3500, Missile2DelaySpeed = 3500, Effect1Amount = { 30, 45, 60, 75, 90, 105, 120 }, Effect2Amount = 0.5, Effect3Amount = 0.334, Effect4Amount = 0.584, Effect5Amount = 3500, Effect6Amount = 3500 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.5 * T.bonusAd() end,
            MultiHitDamage = function(T, v, c) return c("TotalDamage") * v("MultiHitRatio") end,
        },
        fire = function(T, ctx)
            local p, sp, player, dir = T.state().p, ctx.sp, ctx.player, ctx.dir
            local side = Vector(-dir.Y, dir.X)
            local dist = 1100   -- mProjectTargetToCastRange: always out to full range
            local function dagger(n)
                local c = { key = "Q", sp = sp, rank = ctx.rank, player = player, dir = dir, hits = {} }
                local first = true
                local from = player.Position + side * T.lu(n == 1 and XA.Q_SIDE or -XA.Q_SIDE)
                T.play("sfx_Xayah_XayahQMissile1_OnMissileLaunch", 0.7)   -- both daggers share it
                local m = T.launch(c, { from = from, dir = dir, range = dist, speed = XA.Q_SPEED, width = sp.width, vfx = n == 1 and "Xayah_Q_Mis" or "Xayah_Q_Mis2", height = 60, pierce = true,
                    spec = { onHit = function(T, cc, e)
                        if e.isGrid or not T.validTarget(e) then return end
                        T.damage(player, e, T.calc(sp, first and "TotalDamage" or "MultiHitDamage", cc.rank), "physical", true)
                        first = false
                        T.vfx("Xayah_Q_tar", { follow = e, height = T.midHeight(e) })
                    end } })
                m.onEnd = function(T, cc, at)
                    T.play(n == 1 and "sfx_Xayah_XayahQMissile1_OnHitLocation" or "sfx_Xayah_XayahQMissile2_OnHitLocation", 0.6)
                    XA.feather(T, at)
                end
            end
            dagger(1)
            p.q2 = { left = T.frames(XA.Q_GAP), fire = function() dagger(2) end }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Deadly Plumage: 4 s of WAttackSpeedAmount% attack speed; each attack sends a second blade for 25% of it, and a
    -- blade hitting a champion gives 30% speed for 1.5 s
    W = {
        name = "Deadly Plumage", spell = "XayahW",
        kind = "self",
        cd = { 20, 18, 17, 16, 15, 14, 14 }, cost = { 60, 55, 50, 45, 40, 35 }, anim = "xayah_spell2",
        canCast = function(T, ctx) return T.state().p.rLeft <= 0 end,
        dv = { BonusDamagePercent = 25, WAttackSpeedAmount = { 30, 35, 40, 45, 50, 55, 60 }, WAttackSpeedDuration = 4, WMoveSpeedAmount = 30, WMoveSpeedDuration = 1.5, WRakanSeekDistance = 1000, Effect1Amount = { 30, 35, 40, 45, 50, 55, 60 }, Effect2Amount = 4, Effect3Amount = 30, Effect4Amount = 1.5, Effect5Amount = 20, Effect6Amount = 1000 },
        fire = function(T, ctx)
            local p, sp = T.state().p, ctx.sp
            local secs = sp.dv.WAttackSpeedDuration
            T.buff("Plumage", { as = T.val(sp.dv.WAttackSpeedAmount, ctx.rank) / 100, seconds = secs })
            p.wLeft = T.frames(secs)
            T.vfxStop(p.wfx)
            p.wfx = T.vfx("Xayah_W_buf", { model = true, track = secs })
            T.vfx("Xayah_W_cas_SFX_ONLY", { model = true })
            T.play("sfx_Xayah_XayahW_cast_loop", 0.5)
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bladecaller: needs a Feather down; calls them all back (XA.recall)
    E = {
        name = "Bladecaller", spell = "XayahE",
        kind = "self",
        cd = { 12, 12, 11, 10, 9, 8, 7 }, cost = 20, anim = "xayah_spell3",
        snd = { cast = "sfx_Xayah_XayahE_cast", mis = false, hit = false },
        vo = "vo_Xayah_XayahE_cast3D",
        dv = { BaseDamage = { 35, 50, 65, 80, 95, 110, 125 }, bADRatio = 0.4, CritRatio = 0.5, FeatherFalloff = 0.05, MinionMultiplier = 0.5, FeatherThreshold = 3, RootDuration = 1.25, FeatherReturnDelay = 0.25 },
        calc = {
            FeatherDamage = function(T, v, c) return (v("BaseDamage") + v("bADRatio") * T.bonusAd()) * (1 + v("CritRatio") * T.crit() * T.critDamage()) end,
            MinionDamage = function(T, v, c) return c("FeatherDamage") * v("MinionMultiplier") end,
        },
        canCast = function(T, ctx) local p = T.state().p; return #p.feathers > 0 and p.rLeft <= 0 end,
        fire = function(T, ctx) XA.recall(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Featherstorm: 1.5 s in the air, untargetable; after 1 s, 5 feathers in a 30 degree cone (1100): Damage to each
    -- enemy, and a Feather where each stops
    R = {
        name = "Featherstorm", spell = "XayahR",
        kind = "cone", angle = XA.R_CONE,
        cd = { 160, 140, 120, 100, 100, 100, 100 }, cost = 100, anim = "xayah_spell4_base", range = XA.R_RANGE,
        vfx = { cast = "Xayah_R_Body_Cas" },
        snd = { mis = false, hit = false },
        vo = "vo_Xayah_XayahR_cast3D", voChance = 1,
        dv = { RBaseDamage = { 100, 200, 300, 400, 500, 600, 700 }, RAttackDelay = 1, RUntargetable = 1.25 },
        calc = {
            Damage = function(T, v, c) return v("RBaseDamage") + 1 * T.bonusAd() end,
        },
        fire = function(T, ctx)
            local p, player = T.state().p, ctx.player
            p.rLeft = T.frames(XA.R_UP)
            p.rShoot = { left = T.frames(ctx.sp.dv.RAttackDelay), ctx = ctx }
            T.vfx("Xayah_R_Ground_Cas", { pos = player.Position, track = XA.R_UP })
            T.vfx("Xayah_R_Ground_Cas_indicator", { pos = player.Position, dir = ctx.dir })   -- the cone
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { feathers = {}, pst = 0, pLeft = 0, wLeft = 0, rLeft = 0 } end,
        onCast = function(T, ctx) XA.stack(T) end,
        ignoreHit = function(T) local K = T.state(); return K ~= nil and K.p.rLeft > 0 end,
        noAttack = function(T) return T.state().p.rLeft > 0 end,
        attackAnim = function(T, n, player, t)
            local i = n % 3 + 1
            return ({ "xayah_attack1", "xayah_attack2", "xayah_attack3" })[i], "sfx_Xayah_XayahBasicAttack"
        end,
        launchAuto = function(T, player, sw)
            local p, t = T.state().p, sw.target
            if not T.validTarget(t) then return end
            local emp = p.pst > 0
            if emp then
                p.pst = p.pst - 1
                if p.pst <= 0 then T.vfxStop(p.pfx); p.pfx = nil end
            end
            local ev = emp and "sfx_Xayah_XayahPassiveAttack" or "sfx_Xayah_XayahBasicAttack"
            local ctx = { key = "A", sp = {}, rank = 0, player = player, dir = T.dirTo(player.Position, t.Position) }
            T.playKnown(ev .. "_OnMissileLaunch", 0.8)
            local from = player.Position
            T.launch(ctx, { target = t, speed = emp and XA.P_SPEED or D.attack.missile.speed, height = 60, vfx = emp and "Xayah_Passive_Mis" or "Xayah_BA_Mis",
                onArrive = function(_, _, e)
                    T.playKnown(ev .. "_OnHit", 0.9)
                    p.autoDealt = 0
                    T.autoLands(player, e, false, sw)
                    if not emp then return end
                    T.vfx("Xayah_Passive_tar", { follow = e, height = T.midHeight(e) })
                    local dir = T.dirTo(from, e.Position)
                    local gone = e.Position:Distance(from)
                    local left = T.lu(XA.P_RANGE) - gone
                    if left <= 1 then XA.feather(T, e.Position); return end
                    local c = { key = "A", sp = {}, rank = 0, player = player, dir = dir, hits = { [GetPtrHash(e)] = true } }
                    local dmg = p.autoDealt * XA.passPct(T)
                    local m = T.launch(c, { from = e.Position, dir = dir, range = left / T.lu(1), speed = XA.P_SPEED, width = XA.P_WIDTH, vfx = "Xayah_Passive_Mis", height = 60, pierce = true,
                        spec = { onHit = function(T, cc, o)
                            if o.isGrid or not T.validTarget(o) then return end
                            T.damage(player, o, dmg, "physical")
                            T.vfx("Xayah_Passive_tar", { follow = o, height = T.midHeight(o) })
                        end } })
                    m.onEnd = function(T, cc, at) XA.feather(T, at) end
                end })
        end,
        onAutoHit = function(T, player, t, dealt)
            local p = T.state().p
            p.autoDealt = dealt or 0
            if p.wLeft <= 0 or t.isGrid or not T.validTarget(t) then return end
            local extra = (dealt or 0) * D.W.dv.BonusDamagePercent / 100
            local ctx = { key = "W", sp = {}, rank = 0, player = player, dir = T.dirTo(player.Position, t.Position) }
            T.play("sfx_Xayah_XayahWMissile_cast", 0.5)
            T.launch(ctx, { target = t, from = player.Position, speed = 3000, height = 70, vfx = "Xayah_W_Mis",
                onArrive = function(_, _, e)
                    T.damage(player, e, extra, "physical")
                    T.vfx("Xayah_W_return_tar", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Xayah_XayahW_hit", 0.6)
                    if T.isChampion(e) then
                        local dv = D.W.dv
                        T.buff("PlumageMs", { ms = dv.WMoveSpeedAmount / 100, seconds = dv.WMoveSpeedDuration })
                        T.vfx("Xayah_P_Speedbuff", { model = true, track = dv.WMoveSpeedDuration })
                        T.recache()
                    end
                end })
        end,
        slotText = function(T, k) if k == "E" then local n = #T.state().p.feathers; return n > 0 and tostring(n) or nil end end,
        tick = function(T, player)
            local p = T.state().p
            if p.pLeft > 0 then
                p.pLeft = p.pLeft - 1
                if p.pLeft <= 0 then p.pst = 0; T.vfxStop(p.pfx); p.pfx = nil end
            end
            if p.wLeft > 0 then p.wLeft = p.wLeft - 1 end
            for i = #p.feathers, 1, -1 do
                local f = p.feathers[i]
                f.left = f.left - 1
                if f.left <= 0 then T.vfxStop(f.fx); table.remove(p.feathers, i) end
            end
            if p.q2 then
                p.q2.left = p.q2.left - 1
                if p.q2.left <= 0 then local f = p.q2.fire; p.q2 = nil; f() end
            end
            if p.rLeft > 0 then
                p.rLeft = p.rLeft - 1
                if p.rLeft <= 0 then
                    T.vfx("Xayah_R_Ground_impact", { pos = player.Position })
                    T.playAction("xayah_spell4_2idle", 1, nil, true)
                end
            end
            local rs = p.rShoot
            if rs then
                rs.left = rs.left - 1
                if rs.left <= 0 then
                    p.rShoot = nil
                    local ctx = rs.ctx
                    local base = math.atan(ctx.dir.Y, ctx.dir.X)
                    local c = { key = "R", sp = ctx.sp, rank = ctx.rank, player = player, dir = ctx.dir, hits = {} }
                    T.play("sfx_Xayah_XayahRMissile_OnMissileLaunch", 1)
                    for i = 1, XA.R_FEATHERS do
                        local a = base + math.rad(XA.R_CONE) * ((i - 1) / (XA.R_FEATHERS - 1) - 0.5)
                        local d = Vector(math.cos(a), math.sin(a))
                        local m = T.launch(c, { from = player.Position, dir = d, range = XA.R_RANGE, speed = 4000, width = XA.R_WIDTH, vfx = "Xayah_Passive_Mis", height = 80, pierce = true,
                            spec = { onHit = function(T, cc, e)
                                if e.isGrid or not T.validTarget(e) then return end
                                T.damage(player, e, T.calc(ctx.sp, "Damage", cc.rank), "physical", true)
                                T.vfx("Xayah_R_Tar", { follow = e, height = T.midHeight(e) })
                            end } })
                        m.onEnd = function(T, cc, at) XA.feather(T, at) end
                    end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, f in ipairs(p.feathers) do T.vfxStop(f.fx) end
            p.feathers, p.q2, p.rShoot = {}, nil, nil
        end,
    },
}) D = kit.def
