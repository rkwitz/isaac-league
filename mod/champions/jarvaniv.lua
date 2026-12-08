-- Jarvan IV. Numbers from ../reference/league/jarvaniv (scripts/champ_info.py jarvaniv), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local J4 = {}
J4.Q_WIDTH = 70               -- bin: 70 each side
J4.Q_FLAG_REACH = 180         -- bin: the lance's 180 collision radius finds the standard
J4.Q_DASH_SPEED = 1800        -- guess: the wiki gives no speed
J4.KNOCKUP, J4.KNOCK_WIDTH = 0.75, 180   -- wiki 0.75 s; bin EKnockUpAoE 180
J4.W_RADIUS, J4.W_SHIELD_SECONDS = 600, 4
J4.E_RANGE, J4.E_SECONDS, J4.E_AURA = 860, 8, 1000   -- wiki: 860, 8 s, aura 1000
J4.R_LEAP = 0.35              -- wiki: the leap takes 0.35 s
J4.R_RADIUS, J4.R_RECAST = 350, 0.75   -- wiki: radius 350; recast after 0.75 s
J4.R_ROCKS = 12

function J4.nearFlag(T, player)
    local f = T.state().p.flag
    return f ~= nil and player.Position:Distance(f.pos) <= T.lu(J4.E_AURA)
end

-- Cataclysm's ring comes down (recast or 3.5 s)
function J4.collapse(T)
    local p = T.state().p
    local a = p.arena
    if not a then return end
    p.arena = nil
    T.state().s.R.recast = nil
    for _, f in ipairs(a.rocks) do T.vfxStop(f) end
    T.play("sfx_JarvanIV_JarvanIVCataclysm_buffdeactivate", 0.7)
end

-- the ring is terrain: what is inside stays in, what is outside stays out (bosses aren't held)
function J4.hold(T, e, a, inside)
    local d = e.Position - a.pos
    local len = d:Length()
    local r = T.lu(J4.R_RADIUS)
    if inside and len > r - e.Size then
        e.Position = a.pos + (len > 0.01 and d * (1 / len) or Vector(1, 0)) * (r - e.Size)
        if e.Velocity:Dot(d) > 0 then e.Velocity = Vector(0, 0) end
    elseif not inside and len < r + e.Size then
        e.Position = a.pos + (len > 0.01 and d * (1 / len) or Vector(1, 0)) * (r + e.Size)
        if e.Velocity:Dot(d) < 0 then e.Velocity = Vector(0, 0) end
    end
end

local kit = T.define("jarvaniv", {
    name = "JarvanIV", event = "JarvanIV",
    base = { hp = 640, hpLvl = 104, regen = 8, regenLvl = 0.7, ad = 64, adLvl = 3, armor = 36, armorLvl = 4.6, mr = 32, mrLvl = 2.05, ms = 340, range = 175, as = 0.658, asLvl = 0.025, windupOffset = -0.1246 },
    mana = { 300, 55, 1.3, 0.09 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "jarvaniv_idle1", run = "jarvaniv_run", death = "jarvaniv_death_60fps", runSpeed = 314.4,   -- the run clip's own speed (feet) x skin scale
        len = {
            jarvaniv_attack1 = 1.37, jarvaniv_attack2_60fps = 2.7, jarvaniv_attack3_60fps = 2.37, jarvaniv_channel = 1.03,
            jarvaniv_channel_windup = 1.03, jarvaniv_crit = 1.73, jarvaniv_dance = 8.03, jarvaniv_death_60fps = 12.43,
            jarvaniv_idle1 = 10.2, jarvaniv_idle2 = 11.7, jarvaniv_idle3 = 6.13, jarvaniv_idle4 = 11.9,
            jarvaniv_joke = 8.53, jarvaniv_laugh = 6.63, jarvaniv_passive = 1.37, jarvaniv_run = 1.03,
            jarvaniv_spell1 = 1.77, jarvaniv_spell1_dash = 0.7, jarvaniv_spell2 = 1.5, jarvaniv_spell3_60fps = 2.03,
            jarvaniv_spell4_60fps = 4.03, jarvaniv_taunt = 8.87,
        },
        impact = { jarvaniv_attack1 = 9, jarvaniv_attack2_60fps = 18, jarvaniv_attack3_60fps = 18, jarvaniv_crit = 9 },   -- castFrame
    },
    attack = {
        anims = { "jarvaniv_attack1", "jarvaniv_attack2_60fps", "jarvaniv_attack3_60fps" }, crit = "jarvaniv_crit",
        snd = { "sfx_JarvanIV_JarvanIVBasicAttack", "sfx_JarvanIV_JarvanIVBasicAttack2", "sfx_JarvanIV_JarvanIVBasicAttack3" },
        hit = "JarvanIV_BA_tar_blood_02", critHit = "JarvanIV_BA_blood_crit_01",
    },
    greet = "vo_JarvanIV_Move2DStandard",
    killVo = "vo_JarvanIV_Laugh3DGeneral",
    -- Martial Cadence: an attack deals 8% of the target's current health more (at least 20; at most 400 against
    -- non-champions), then that target is immune to it for TooltipCooldown seconds (with the Passive clip)
    passive = {
        name = "Martial Cadence",
        dv = { MaximumCadenceDamage = 400, MinimumCadenceDamage = 20, TooltipCurrentHealthDamage = 0.08 },
        calc = {
            TooltipCooldown = function(T, v, c) return T.breakpoints(6, 0, { { 6, 0, -1 }, { 11, 0, -1 }, { 16, 0, -1 } }) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Dragon Strike: a 770 lance, 140 wide: TotalDamage to everything on it (armor shred skipped). If it reaches his
    -- Demacian Standard he dashes to it, knocking up 0.75 s along the way and 180 around the flag.
    Q = {
        name = "Dragon Strike", spell = "JarvanIVDragonStrike",
        kind = "line",
        cd = { 10, 10, 9, 8, 7, 6, 6 }, cost = { 45, 50, 55, 60, 65, 70 }, cast = 0.25, anim = "jarvaniv_spell1", range = 770, width = J4.Q_WIDTH,
        dv = { BaseDamage = { 50, 90, 130, 170, 210, 250, 290 }, BaseARShred = { 0.06, 0.1, 0.14, 0.18, 0.22, 0.26, 0.3 }, Effect3Amount = 3 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 1.45 * T.bonusAd() end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        vfx = { hit = "JarvanIV_Q_hit_01" },
        snd = { cast = "sfx_JarvanIV_JarvanIVDragonStrike_OnCast", mis = false, hit = "sfx_JarvanIV_JarvanIVDragonStrike_hit" },
        vo = "vo_JarvanIV_JarvanIVdragonstrike_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            ctx.hits = {}
            T.vfx("JarvanIV_Q_buff_01", { model = true, dir = ctx.dir })
            for _, e in ipairs(T.inLine(player.Position, ctx.dir, T.lu(sp.range), T.lu(sp.width))) do
                if not e.isGrid then
                    T.hit(ctx, e)
                    T.vfx("JarvanIV_Q_debuff_01", { follow = e, height = T.midHeight(e), track = sp.dv.Effect3Amount })
                end
            end
            local f = T.state().p.flag
            if not f then return end
            local rel = f.pos - player.Position
            local along = rel:Dot(ctx.dir)
            local side = math.abs(rel.X * ctx.dir.Y - rel.Y * ctx.dir.X)
            if along < 0 or along > T.lu(sp.range) + T.lu(J4.Q_FLAG_REACH) or side > T.lu(J4.Q_FLAG_REACH) then return end
            ctx.hits = {}   -- the lance's hits can still be knocked up
            local up = { cc = { knockup = J4.KNOCKUP } }
            T.playAction("jarvaniv_spell1_dash", 1, ctx.dir, false)
            T.play("sfx_JarvanIV_JarvanIVDragonStrikePH_hit", 0.8)
            T.dash(ctx, f.pos, J4.Q_DASH_SPEED, { hitPath = true, width = J4.KNOCK_WIDTH, spec = up, onEnd = function(T, c, pos)
                for _, e in ipairs(T.enemiesNear(pos, T.lu(J4.KNOCK_WIDTH))) do
                    if not e.isGrid then T.hit(c, e, 1, up) end
                end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Golden Aegis: enemies within 600 slowed BaseSlowAmount for 2 s; a 4 s shield of TotalShield plus BonusShield
    -- for each champion (boss) caught
    W = {
        name = "Golden Aegis", spell = "JarvanIVGoldenAegis",
        kind = "self",
        cd = 9, cost = 30, cast = 0.125, anim = "jarvaniv_spell2", radius = J4.W_RADIUS,
        dv = { BaseSlowAmount = { 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.4 }, Effect1Amount = { 60, 60, 80, 100, 120, 140, 160 }, Effect4Amount = 4, Effect5Amount = 2, Effect6Amount = 0.013 },
        calc = {
            TotalShield = function(T, v, c) return v("Effect1Amount") + 0.7 * T.bonusAd() end,
            BonusShield = function(T, v, c) return 0.013 * T.maxHp() end,
        },
        snd = { cast = "sfx_JarvanIV_JarvanIVGoldenAegis_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            T.vfx("JarvanIV_W_nova_01", { pos = player.Position })
            local champs = 0
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(J4.W_RADIUS))) do
                if not e.isGrid then
                    T.slow(e, T.val(sp.dv.BaseSlowAmount, r), sp.dv.Effect5Amount)
                    T.vfx("JarvanIV_W_tar_01", { follow = e, height = T.midHeight(e) })
                    if T.isChampion(e) then champs = champs + 1 end
                end
            end
            T.shield(T.calc(sp, "TotalShield", r) + champs * T.calc(sp, "BonusShield", r), J4.W_SHIELD_SECONDS)
            T.vfx("JarvanIV_W_buf_01", { model = true, track = J4.W_SHIELD_SECONDS })
            T.play("sfx_JarvanIV_JarvanIVGoldenAegis_OnBuffActivate", 0.7)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Demacian Standard: passive PermanentAttackSpeed; thrown (1450) to a point within 860: TotalDamage magic within
    -- 175, and the flag stands 8 s, giving him BaseAuraAS more within 1000
    E = {
        name = "Demacian Standard", spell = "JarvanIVDemacianStandard",
        kind = "circle",
        cd = { 12, 12, 11.5, 11, 10.5, 10, 10 }, cost = 55, cast = 0.25, anim = "jarvaniv_spell3_60fps", range = J4.E_RANGE, radius = 175, speed = 1450,
        dv = { EDashSpeed = 1400, EKnockUpAoE = { 0, 180, 180, 180, 180, 180, 180 }, PermanentAttackSpeed = { 0.175, 0.2, 0.225, 0.25, 0.275, 0.3, 0.325 }, APRatio = 0.8, BaseAuraAS = { 0.175, 0.2, 0.225, 0.25, 0.275, 0.3, 0.325 }, Effect2Amount = { 80, 80, 120, 160, 200, 240, 280 }, Effect4Amount = 8 },
        calc = {
            TotalDamage = function(T, v, c) return v("Effect2Amount") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_JarvanIV_JarvanIVDemacianStandard_OnCast", mis = false, hit = "sfx_JarvanIV_JarvanIVDemacianStandard_hit" },
        vo = "vo_JarvanIV_JarvanIVDemacianStandard_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local to = ctx.point
            local d = to - player.Position
            ctx.hits = {}
            local m = T.launch(ctx, { from = player.Position, dir = d:Length() > 0.01 and d:Normalized() or ctx.dir, range = math.max(1, d:Length() / T.lu(1)),
                speed = sp.speed, width = 1, pierce = true, spec = {}, vfx = "JarvanIV_E_mis_01", height = 90 })
            m.onEnd = function(T, c, pos)
                local p = T.state().p
                if p.flag then T.vfxStop(p.flag.fx) end
                p.flag = { pos = pos, left = T.frames(J4.E_SECONDS), fx = T.vfx("JarvanIV_E_flag_hld_01", { pos = pos, track = J4.E_SECONDS }) }
                T.vfx("JarvanIV_E_flag_hit_01", { pos = pos })
                T.play("sfx_JarvanIV_JarvanIVDemacianStandard_fall", 0.8)
                for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.radius))) do
                    if not e.isGrid then T.hit(c, e, 1, { dmg = sp.dmg, vfx = { hit = "JarvanIV_E_hit_01" }, snd = sp.snd }) end
                end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Cataclysm: leaps (0.35 s) onto an enemy near the cursor (650): DamageCalc within 350 and a ring of rocks for
    -- 3.5 s that nothing crosses (bosses excepted); recast after 0.75 s brings it down. League lets it target only
    -- champions; here any enemy.
    R = {
        name = "Cataclysm", spell = "JarvanIVCataclysm",
        kind = "target",
        cd = { 0, 120, 105, 90, 8, 5, 0 }, cost = 100, cast = 0.25, anim = "jarvaniv_spell4_60fps", range = 650,
        dv = { BaseDamage = { 75, 200, 325, 450, 575, 700, 825 }, WallDuration = 3.5 },
        calc = {
            DamageCalc = function(T, v, c) return v("BaseDamage") + 1.8 * T.bonusAd() end,
        },
        dmg = { calc = "DamageCalc", type = "physical" },
        vfx = { cast = "JarvanIV_R_cas_01" },
        snd = { cast = "sfx_JarvanIV_JarvanIVCataclysm_OnCast", mis = "sfx_JarvanIV_JarvanIVCataclysm_missilelaunch", hit = "sfx_JarvanIV_JarvanIVCataclysm_hit" },
        vo = "vo_JarvanIV_JarvanIVCataclysm_cast3D",
        recast = function(T, rc, player, aim)
            if T.frame() - rc.at < T.frames(J4.R_RECAST) then return false end
            J4.collapse(T)
            return true
        end,
        fire = function(T, ctx)
            local sp, player, e = ctx.sp, ctx.player, ctx.target
            if not T.validTarget(e) then return end
            J4.collapse(T)
            local dist = player.Position:Distance(e.Position) / T.lu(1)
            T.dash(ctx, e.Position, math.max(600, dist / J4.R_LEAP), { target = e, onEnd = function(T, c, pos)
                c.hits = {}
                T.vfx("JarvanIV_R_tar_01", { pos = pos })
                T.vfx("JarvanIV_R_Tar02", { pos = pos })
                for _, x in ipairs(T.enemiesNear(pos, T.lu(J4.R_RADIUS))) do
                    if not x.isGrid then T.hit(c, x) end
                end
                local a = { pos = pos, left = T.frames(sp.dv.WallDuration), rocks = {}, inside = {} }
                for i = 0, J4.R_ROCKS - 1 do
                    local at = pos + Vector(1, 0):Rotated(i * 360 / J4.R_ROCKS) * T.lu(J4.R_RADIUS)
                    a.rocks[#a.rocks + 1] = T.vfx("JarvanIV_R_Wall_rock_01", { pos = at, track = sp.dv.WallDuration })
                end
                for _, x in ipairs(T.enemiesNear(pos, 4000)) do
                    if not x.isGrid then a.inside[GetPtrHash(x)] = x.Position:Distance(pos) < T.lu(J4.R_RADIUS) end
                end
                a.playerIn = true
                T.state().p.arena = a
                T.state().s.R.recast = { left = a.left, text = "R", at = T.frame() }
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { cad = {} } end,
        asBonus = function(T)
            local r = T.rank("E")
            if r <= 0 then return 0 end
            local as = T.val(D.E.dv.PermanentAttackSpeed, r)
            if J4.nearFlag(T, Isaac.GetPlayer(0)) then as = as + T.val(D.E.dv.BaseAuraAS, r) end
            return as
        end,
        attackAnim = function(T, n, player, t)
            if t.isGrid then return end
            if (T.state().p.cad[GetPtrHash(t)] or 0) <= T.frame() then return "jarvaniv_passive", "sfx_JarvanIV_JarvanIVMartialCadenceAttack" end
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid or not T.validTarget(t) then return end
            local p = T.state().p
            local h = GetPtrHash(t)
            if (p.cad[h] or 0) > T.frame() then return end
            p.cad[h] = T.frame() + T.frames(T.calc(D.passive, "TooltipCooldown", 1))
            local pv = D.passive.dv
            local hp = T.leagueHp(t)
            local amt = math.max(pv.MinimumCadenceDamage, hp * pv.TooltipCurrentHealthDamage)
            if not T.isChampion(t) then amt = math.min(amt, pv.MaximumCadenceDamage) end
            T.damage(player, t, amt, "physical")
            T.vfx("JarvanIV_BA_tar_blood_01", { follow = t, height = T.midHeight(t) })
        end,
        tick = function(T, player)
            local p = T.state().p
            local f = p.flag
            if f then
                f.left = f.left - 1
                if f.left <= 0 then p.flag = nil end
            end
            local near = f ~= nil and J4.nearFlag(T, player)
            if near ~= (p.wasNear or false) then
                p.wasNear = near
                T.recache()
                if near then p.auraFx = T.vfx("JarvanIV_E_buf_green", { model = true, track = 1e6 })
                else T.vfxStop(p.auraFx); p.auraFx = nil end
            end
            local a = p.arena
            if a then
                a.left = a.left - 1
                if a.left <= 0 then J4.collapse(T)
                else
                    for _, e in ipairs(T.enemiesNear(a.pos, 4000)) do
                        if not e.isGrid and not e:IsBoss() and T.validTarget(e) then
                            local h = GetPtrHash(e)
                            if a.inside[h] == nil then a.inside[h] = e.Position:Distance(a.pos) < T.lu(J4.R_RADIUS) end
                            J4.hold(T, e, a, a.inside[h])
                        end
                    end
                    if not T.dashing() then J4.hold(T, player, a, a.playerIn) end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.flag, p.arena, p.cad, p.wasNear, p.auraFx = nil, nil, {}, false, nil
            T.state().s.R.recast = nil
        end,
    },
}) D = kit.def
