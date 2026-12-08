-- Graves. Numbers from ../reference/league/graves (scripts/champ_info.py graves), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

-- New Destiny: two shells, then a reload; each shot is PELLETS bullets (CRIT_PELLETS in a wider cone on a crit), each
-- stopping on the first enemy it meets within PELLET_RANGE. The first bullet on an enemy deals SingleBulletDamage
-- (in place of the attack's damage), each more MultiBulletDamage; non-champions hit by several are knocked back.
local GV = { PELLETS = 4, CRIT_PELLETS = 6, CONE = 24, CRIT_CONE = 30, PELLET_RANGE = 625, PELLET_WIDTH = 40, PELLET_SPEED = 3800,
             RELOAD = 2.08, RELOAD_ONE = 1.3, IDLE_RELOAD = 2.08, MIN_RELOAD = 1.12, KNOCKBACK = 100 }
function GV.reloadTime(full)   -- the wiki: bonus attack speed shortens it a little (exact formula unknown; this one is a guess)
    local t = (full and GV.RELOAD or GV.RELOAD_ONE) / (1 + 0.5 * T.bonusAs())
    return math.max(full and GV.MIN_RELOAD or GV.MIN_RELOAD * GV.RELOAD_ONE / GV.RELOAD, t)
end
function GV.startReload(full)
    local p = T.state().p
    p.reload = T.frames(GV.reloadTime(full))
    T.playAction("graves_reload", 1, nil, true)
    T.play("sfx_Graves_GravesBasicAttackSpread_reload_open", 0.7)
end
function GV.shells(n)
    local p = T.state().p
    p.shells, p.reload, p.idle = math.min(2, n), nil, 0
end
-- True Grit: Quickdraw stacks, ArmorPerStack armor and MRGrant magic resist each, BuffDuration s, refreshed by damage
function GV.grit()
    local p = T.state().p
    if p.grit <= 0 then return end
    local r = math.max(1, T.rank("E"))
    T.buff("TrueGrit", { armor = p.grit * T.val(D.E.dv.ArmorPerStack, r), mr = p.grit * T.calc(D.E, "MRGrant", r), seconds = D.E.dv.BuffDuration,
        onEnd = function() p.grit = 0; T.vfxStop(p.gritFx); p.gritFx = nil end })
end

local kit = T.define("graves", {
    base = { hp = 625, hpLvl = 106, regen = 8, regenLvl = 0.7, ad = 66, adLvl = 4, armor = 33, armorLvl = 4.6, mr = 33, mrLvl = 1.1, ms = 340, range = 425, as = 0.475, asLvl = 0.03, windupOffset = -0.295 },
    mana = { 325, 40, 1.6, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "graves_idle1", run = "graves_run", death = "graves_death", runSpeed = 395.9,   -- the run clip's own speed (feet) x skin scale
        len = {
            graves_attack1 = 1.53, graves_attack2 = 1.37, graves_channel = 1.03, graves_channel_windup = 1.03,
            graves_dance = 12.03, graves_death = 2.9, graves_idle1 = 5.03, graves_idle2 = 9.2,
            graves_idle3 = 5.03, graves_joke = 7.03, graves_laugh = 6.5, graves_reload = 2.03,
            graves_reload_slow = 1.53, graves_run = 1.03, graves_spell1 = 1.5, graves_spell2 = 1.03,
            graves_spell3 = 1.03, graves_spell4 = 0.3, graves_spell4_back = 0.6, graves_taunt = 8.2,
        },
        impact = { graves_attack2 = 7 },   -- castFrame
    },
    attack = {
        anims = { "graves_attack2" }, crit = "graves_attack2",
        snd = { "sfx_Graves_GravesBasicAttack" },
        missile = { vfx = "Graves_BA_Dummy_Controller", speed = 3000 },
        hit = "Graves_BA_Tar",
    },
    greet = "vo_Graves_Move2DStandard",
    killVo = "vo_Graves_Laugh3DGeneral",
    passive = {
        name = "New Destiny",
        dv = { CritDamageRatio = 0.5, StructureDamageReduction = 0.25 },
        calc = {
            SingleBulletDamage = function(T, v, c) return (T.levelTable({ 0.7, 0.7113, 0.7234, 0.7363, 0.75, 0.7644, 0.7797, 0.7958, 0.8126, 0.8303, 0.8487, 0.8679, 0.888, 0.9088, 0.9304, 0.9528, 0.976, 1.0001 })) * T.totalAd() end,
            MultiBulletDamage = function(T, v, c) return (c("SingleBulletDamage")) * (0.333) end,
            CritDamageMult = function(T, v, c) return (v("CritDamageRatio")) * ((-1 + 1 * (1 + T.critDamage()))) end,
        },
        pct = { CritDamageMult = true },
        text = function(T) local p = T.state().p; return p.reload and "R" or tostring(p.shells) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- End of the Line: a powder round (800, 80 wide) through everything for TotalDamage; it lies at the end for
    -- Fuse s (TerrainCollisionDelay if it hit the room's edge), then blows up: TotalDetonationDamage to everyone near
    -- the blast (BlastRadius, a guess for League's 500 x 200 area) and back along its path
    Q = {
        name = "End of the Line", spell = "GravesQLineSpell",
        kind = "line",
        cd = { 13, 13, 11.25, 9.5, 7.75, 6, 6 }, cost = 80, cast = 0.25, anim = "graves_spell1", range = 800, width = 80, speed = 3000,
        vfx = { cast = "Graves_Q_cas", mis = "Graves_Q_Mis", hit = "Graves_Q_Tar" },
        snd = { cast = "sfx_Graves_GravesQLineSpell_OnCast", mis = false, hit = "sfx_Graves_GravesQLineMis_OnHit" },
        dv = { BaseDamage = { 25, 50, 75, 100, 125, 150, 175 }, FirstADRatio = 0.55, BaseDetonationDamage = { 35, 80, 125, 170, 215, 260, 305 }, bADDetonationRatio = { 0.3, 0.45, 0.6, 0.75, 0.9, 1.05, 1.2 }, TerrainCollisionDelay = 0.2, Fuse = 1, BlastRadius = 250 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("FirstADRatio") * T.bonusAd() end,
            TotalDetonationDamage = function(T, v, c) return v("BaseDetonationDamage") + v("bADDetonationRatio") * T.bonusAd() end,
        },
        fire = function(T, ctx)
            local sp, player, r, p = ctx.sp, ctx.player, ctx.rank, T.state().p
            local from = player.Position
            ctx.hits = {}
            local m
            m = T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, pierce = true, height = 60,
                spec = { dmg = { calc = "TotalDamage", type = "physical" }, vfx = { hit = "Graves_Q_Tar" }, snd = { hit = "sfx_Graves_GravesQLineMis_OnHit" } } })
            m.onEnd = function(T, c, pos)
                local wall = m.left > 0
                local bomb = T.vfx(wall and "Graves_Q_Bomb_Wall" or "Graves_Q_Bomb", { pos = pos, dir = ctx.dir, track = sp.dv.Fuse + 0.2 })
                T.play("sfx_Graves_GravesQZoneTimer_piercingbullet", 0.6)
                p.later[#p.later + 1] = { f = T.frame() + T.frames(wall and sp.dv.TerrainCollisionDelay or sp.dv.Fuse), fn = function()
                    T.vfxStop(bomb)
                    T.vfx("Graves_Q_Explosion", { pos = pos, dir = ctx.dir })
                    T.play("sfx_Graves_GravesQZoneTimer_boom", 1)
                    local back = from - pos
                    local len = back:Length()
                    local hit, any = {}, false
                    local function boom(e)
                        local h = GetPtrHash(e)
                        if e.isGrid or hit[h] then return end
                        hit[h], any = true, true
                        T.damage(player, e, T.calc(sp, "TotalDetonationDamage", r), "physical")
                        T.vfx("Graves_Q_Tar_Return", { follow = e, height = T.midHeight(e) })
                    end
                    for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.dv.BlastRadius))) do boom(e) end
                    if len > 1 then
                        for _, e in ipairs(T.inLine(pos, back * (1 / len), len, T.lu(sp.width))) do boom(e) end
                        local rc = { key = "Q", sp = sp, rank = r, player = player, from = pos, dir = back * (1 / len) }
                        T.launch(rc, { range = len / T.lu(1), speed = 1600, width = 100, vfx = "Graves_Q_Return_Mis", height = 60, pierce = true, spec = {} })
                    end
                    if any then T.play("sfx_Graves_GravesQReturn_OnHit", 0.9) end
                end }
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Smoke Screen: a canister (1500/s) bursts within 950 for ImpactDamage magic and a SlowAmount% slow for SlowDuration
    -- in SmokeRadius; the cloud stays SmokeDuration s, and enemies in it can't see out (Isaac's confusion: they wander)
    W = {
        name = "Smoke Screen", spell = "GravesSmokeGrenade",
        kind = "circle",
        cd = { 26, 26, 24, 22, 20, 18, 18 }, cost = { 70, 75, 80, 85, 90, 95 }, cast = 0.25, anim = "graves_spell2", range = 950, radius = 200, speed = 1500,
        vfx = { cast = "Graves_W_cas" },
        snd = { cast = "sfx_Graves_GravesSmokeGrenade_OnCast", mis = false, hit = false },
        vo = "vo_Graves_GravesSmokeGrenade_cast3D",
        dv = { BaseDamage = { 10, 60, 110, 160, 210, 260, 310 }, SlowAmount = 50, SmokeRadius = 200, SmokeDuration = 4, SlowDuration = 0.5 },
        calc = {
            ImpactDamage = function(T, v, c) return v("BaseDamage") + 0.6 * T.ap() end,
        },
        fire = function(T, ctx)
            local sp, player, r, p, at = ctx.sp, ctx.player, ctx.rank, T.state().p, ctx.point
            local d = at - player.Position
            local len = d:Length()
            T.play("sfx_Graves_GravesSmokeGrenadeBoom_OnMissileLaunch", 0.8)
            local mc = { key = "W", sp = sp, rank = r, player = player, from = player.Position, dir = len > 1 and d * (1 / len) or Vector(0, 1) }
            local m = T.launch(mc, { range = math.max(1, len / T.lu(1)), speed = sp.speed, width = 1, vfx = "Graves_W_mis", height = 80, pierce = true, spec = {} })   -- flies over enemies to the spot
            m.onEnd = function()
                T.vfx("Graves_W_hit", { pos = at })
                T.play("sfx_Graves_GravesSmokeGrenadeBoom_hit", 1)
                for _, e in ipairs(T.enemiesNear(at, T.lu(sp.dv.SmokeRadius))) do
                    T.damage(player, e, T.calc(sp, "ImpactDamage", r), "magic")
                    T.slow(e, sp.dv.SlowAmount / 100, sp.dv.SlowDuration)
                end
                T.vfxStop(p.smoke and p.smoke.fx)
                p.smoke = { pos = at, left = T.frames(sp.dv.SmokeDuration), fx = T.vfx("Graves_W_tar_green", { pos = at, track = sp.dv.SmokeDuration }) }
                T.play("sfx_Graves_GravesSmokeGrenadeBoom_loop", 0.5)
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Quickdraw: dashes toward the cursor (DashMinDistance..DashMaxDistance at DashSpeed), loads a shell, resets the
    -- attack and adds a True Grit stack (two toward an enemy champion: one within 1300 in the 180 degrees ahead)
    E = {
        name = "Quickdraw", spell = "GravesMove",
        kind = "custom",
        cd = { 17, 16, 15, 14, 13, 12, 11 }, cost = 40, cast = 0, anim = "graves_spell3", range = 375,
        vfx = { cast = "Graves_E_cas" },
        snd = { cast = "sfx_Graves_GravesMove_OnCast", mis = false, hit = false },
        vo = "vo_Graves_GravesMove_cast3D",
        dv = { ArmorPerStack = { 4, 7, 10, 13, 16, 19, 22 }, MRGrantPercent = 0.5, BuffDuration = 4, CooldownPerHit = 0.5, MaxStacks = 8, DashSpeed = 750, DashMaxDistance = 375, DashMinDistance = 275, ChampionSight = 1300 },
        calc = {
            MRGrant = function(T, v, c) return (v("ArmorPerStack")) * (v("MRGrantPercent")) end,
        },
        fire = function(T, ctx)
            local sp, player, p = ctx.sp, ctx.player, T.state().p
            local dist = math.max(sp.dv.DashMinDistance, math.min(sp.dv.DashMaxDistance, (ctx.aim - player.Position):Length() / T.lu(1)))
            local to = player.Position + ctx.dir * T.lu(dist)
            local n = 1
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.ChampionSight))) do
                if T.isChampion(e) and (e.Position - player.Position):Dot(ctx.dir) > 0 then n = 2; break end
            end
            p.grit = math.min(sp.dv.MaxStacks, p.grit + n)
            GV.grit()
            T.vfxStop(p.gritFx)
            p.gritFx = T.vfx("Graves_E_buf_" .. math.min(6, p.grit), { model = true, track = sp.dv.BuffDuration })
            GV.shells(p.shells + 1)
            T.play("sfx_Graves_GravesBasicAttackSpread_reload_set", 0.7)
            T.dash(ctx, to, sp.dv.DashSpeed, { onEnd = function() T.S.attackCooldown = 0 end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Collateral Damage: recoils RKnockbackDistance back; the shell (1100, 100 wide, 2100/s) deals Damage to everyone
    -- it passes and bursts on a champion or at its end into a 60 degree, 740 cone (from 150 behind) for FalloffDamage
    R = {
        name = "Collateral Damage", spell = "GravesChargeShot",
        kind = "line",
        cd = { 100, 100, 80, 60, 60, 60, 60 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.25, anim = "graves_spell4", range = 1100, width = 100, speed = 2100,
        snd = { cast = "sfx_Graves_GravesChargeShot_OnCast", mis = false, hit = false },
        vo = "vo_Graves_GravesChargeShot_cast3D",
        dv = { RBaseDamage = { 125, 275, 425, 575, 725, 875, 1025 }, RFalloffDamage = { 80, 200, 320, 440, 560, 680, 800 }, RKnockbackDistance = 400, ConeAngle = 60, ConeLength = 740, ConeBack = 150, RecoilSpeed = 1600 },
        calc = {
            Damage = function(T, v, c) return v("RBaseDamage") + 1.5 * T.bonusAd() end,
            FalloffDamage = function(T, v, c) return v("RFalloffDamage") + 1.2 * T.bonusAd() end,
        },
        fire = function(T, ctx)
            local sp, player, r = ctx.sp, ctx.player, ctx.rank
            local dir = ctx.dir
            ctx.hits = {}
            T.vfx("Graves_R_ChargeShot_cas_01", { model = true, dir = dir })
            T.play("sfx_Graves_GravesChargeShotShot_OnMissileLaunch", 1)
            local m
            local function burst(pos)
                if m.burst then return end
                m.burst, m.left = true, 0
                T.vfx("Graves_R_Explosion_Cone", { pos = pos, dir = dir })
                T.play("sfx_Graves_GravesChargeShotShot_oml2", 1)
                local apex = pos - dir * T.lu(sp.dv.ConeBack)
                for _, e in ipairs(T.inCone(apex, dir, sp.dv.ConeLength, sp.dv.ConeAngle)) do
                    if not e.isGrid and not ctx.hits[GetPtrHash(e)] then
                        T.damage(player, e, T.calc(sp, "FalloffDamage", r), "physical")
                        T.vfx("Graves_R_hit", { follow = e, height = T.midHeight(e) })
                    end
                end
            end
            m = T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, pierce = true, vfx = "Graves_R_mis", height = 70,
                spec = { dmg = { calc = "Damage", type = "physical" }, vfx = { hit = "Graves_R_hit" }, snd = { hit = "sfx_Graves_GravesChargeShotShot_hit" },
                    onHit = function(T, c, e) if T.isChampion(e) then burst(e.Position) end end } })
            m.onEnd = function(T, c, pos) burst(pos) end
            local back = player.Position - dir * T.lu(sp.dv.RKnockbackDistance)
            T.playAction("graves_spell4_back", 1, dir, false)
            T.dash({ key = "R", sp = sp, rank = r, player = player, dir = dir }, T.room():GetClampedPosition(back, 20), sp.dv.RecoilSpeed, {})
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { shells = 2, idle = 0, grit = 0, later = {} } end,
        noAttack = function(T) return T.state().p.shells <= 0 end,
        critBonus = function(T) if T.state().p.noCrit then return -1 end end,
        dealing = function(T, e, dmg, kind, isAuto)
            local p = T.state().p
            if isAuto and p.autoMult then return dmg * p.autoMult end
        end,
        launchAuto = function(T, player, sw)
            local p, t = T.state().p, sw.target
            if not T.validTarget(t) then return end
            local crit = math.random() < T.crit()
            local n = crit and GV.CRIT_PELLETS or GV.PELLETS
            local cone = math.rad(crit and GV.CRIT_CONE or GV.CONE)
            local from = player.Position
            local aim = (t.Position - from):Normalized()
            local base = math.atan(aim.Y, aim.X)
            local snd = crit and "sfx_Graves_GravesCritAttack" or "sfx_Graves_GravesBasicAttack"
            T.play(snd .. "_OnMissileLaunch", 0.9)
            T.play("sfx_Graves_GravesBasicAttack_pump", 0.6)
            T.vfx("Graves_BA_cas", { model = true, dir = aim })
            local count, order = {}, {}
            for i = 1, n do
                local a = base - cone / 2 + cone * (i - 0.5) / n
                local d = Vector(math.cos(a), math.sin(a))
                local e = T.firstInLine(from, d, T.lu(GV.PELLET_RANGE), T.lu(GV.PELLET_WIDTH))
                local ctx = { key = "A", sp = {}, rank = 0, player = player, from = from, dir = d }
                T.launch(ctx, { range = GV.PELLET_RANGE, speed = GV.PELLET_SPEED, width = GV.PELLET_WIDTH, vfx = "Graves_BA_mis", height = 70, onArrive = function() end })
                if e and not e.isGrid then
                    local h = GetPtrHash(e)
                    if not count[h] then count[h] = { e = e, n = 0 }; order[#order + 1] = h end
                    count[h].n = count[h].n + 1
                end
            end
            local ad, pv = T.totalAd(), D.passive
            local hits = 0
            for _, h in ipairs(order) do
                local c = count[h]
                hits = hits + c.n
                local dmg = T.calc(pv, "SingleBulletDamage", 1) + (c.n - 1) * T.calc(pv, "MultiBulletDamage", 1)
                if crit then dmg = dmg * (1 + T.calc(pv, "CritDamageMult", 1)) end
                p.autoMult, p.noCrit = ad > 0 and dmg / ad or 1, true
                T.play(snd .. "_OnHit", 0.8)
                T.autoLands(player, c.e, crit, sw)
                p.autoMult, p.noCrit = nil, nil
                if c.n > 1 and not T.isChampion(c.e) and T.validTarget(c.e) then T.knockback(c.e, from, GV.KNOCKBACK) end
            end
            local st = T.state().s.E   -- Quickdraw: CooldownPerHit off per bullet that hit
            if hits > 0 and st.cd > 0 then st.cd = math.max(0, st.cd - hits * T.frames(D.E.dv.CooldownPerHit)) end
            p.shells, p.idle = p.shells - 1, 0
            if p.shells <= 0 then GV.startReload(true) end
        end,
        attackAnim = function(T, n, player, t) return "graves_attack2", "sfx_Graves_GravesBasicAttack" end,
        onAutoHit = function(T, player, t, dealt, crit) if not t.isGrid then GV.grit() end end,
        onSpellHit = function(T, ctx, e, dealt) GV.grit() end,
        tick = function(T, player)
            local p, now = T.state().p, T.frame()
            for i = #p.later, 1, -1 do local l = p.later[i]; if now >= l.f then table.remove(p.later, i); l.fn() end end
            if p.reload then
                p.reload = p.reload - 1
                if p.reload <= 0 then
                    GV.shells(2)
                    T.play("sfx_Graves_GravesBasicAttackSpread_reload_close", 0.7)
                end
            elseif p.shells == 1 then   -- idling on one shell starts a one-shell reload
                p.idle = p.idle + 1
                if p.idle >= T.frames(GV.IDLE_RELOAD) then GV.startReload(false) end
            end
            local s = p.smoke
            if s then
                s.left = s.left - 1
                if s.left % 8 == 0 then
                    for _, e in ipairs(T.enemiesNear(s.pos, T.lu(D.W.dv.SmokeRadius))) do
                        if not e.isGrid and e:Exists() then
                            e:AddConfusion(EntityRef(player), 10, false)
                            if not T.isChampion(e) or s.left % 30 == 0 then T.vfx("Graves_W_Nearsight", { follow = e, height = T.midHeight(e) * 2, track = 0.35 }) end
                        end
                    end
                end
                if s.left <= 0 then p.smoke = nil end
            end
        end,
        newRoom = function(T) local p = T.state().p; p.later, p.smoke = {}, nil end,
    },
}) D = kit.def
