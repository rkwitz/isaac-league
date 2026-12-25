-- Vex. Numbers from ../reference/league/vex (scripts/champ_info.py vex), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local VX = {}
VX.Q_SPLIT, VX.Q_RANGE = 500, 1200                      -- wiki: after 500 units the wave speeds up and narrows
VX.Q_SPEED1, VX.Q_W1, VX.Q_SPEED2, VX.Q_W2 = 600, 180, 3200, 80   -- VexQ missile 600 / 180 wide; wiki 3200 / 160 (half)
VX.E_RANGE, VX.E_SPEED = 800, 1300                      -- VexE castRange, missile speed
VX.R_SPEED, VX.R_WIDTH, VX.R_DASH = 1600, 130, 2200     -- VexR missile; wiki: "1600 / 2200" (the dash)
VX.DASH_SPEED = 1000                                    -- an enemy moving faster than this (League units/s) is dashing
VX.GLOOM_MIS = 8000                                     -- VexPGloomAttack missile

-- Gloom: dashing enemies within DashListenerRange and Looming Darkness hits; her next attack or Q/W hit on it
-- deals GloomProcCalc (GloomMinionMod of it off champions) and refunds 25% of Doom's cooldown (10% off champions)
function VX.gloom(T, e)
    local p = T.state().p
    local h = GetPtrHash(e)
    local g = p.gloom[h]
    if g then g.left = T.frames(D.passive.dv.GloomDuration); return end
    T.play("sfx_Vex_VexPGloom_buffactivate", 0.6)
    p.gloom[h] = { e = e, left = T.frames(D.passive.dv.GloomDuration),
        fx = T.vfx(T.isChampion(e) and "Vex_P_Gloom_Debuff" or "Vex_P_Gloom_Minions_Debuff", { follow = e, height = T.midHeight(e), track = D.passive.dv.GloomDuration }) }
end
function VX.consume(T, player, e)
    local p, pv = T.state().p, D.passive
    local h = GetPtrHash(e)
    local g = p.gloom[h]
    if not g then return end
    T.vfxStop(g.fx)
    p.gloom[h] = nil
    local champ = T.isChampion(e)
    local dmg = T.calc(pv, "GloomProcCalc", 1) * (champ and 1 or T.calc(pv, "GloomMinionMod", 1))
    T.damage(player, e, dmg, "magic")
    T.vfx("Vex_P_Gloom_Consume", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Vex_VexPGloomAttack_OnHitLocation", 0.8)
    if p.doomCd > 0 then p.doomCd = math.floor(p.doomCd * (1 - (champ and pv.dv.GloomCDChamp or pv.dv.GloomCDNonChamp))) end
end

-- Doom: every DoomCD s her next basic ability fears what it hits for FearDuration s
function VX.takeDoom(T)
    local p = T.state().p
    if not p.doom then return false end
    p.doom = false
    T.vfxStop(p.doomFx); p.doomFx = nil
    p.doomCd = T.frames(T.calc(D.passive, "DoomCD", 1))
    T.vfx("Vex_P_Doom_ActiveProc", { model = true })
    return true
end
function VX.fear(T, e, from)
    if not T.validTarget(e) then return end
    T.fear(e, T.calc(D.passive, "FearDuration", 1))
    T.play("sfx_Vex_VexPFear_buffactivate", 0.5)
end

-- Shadow Surge's recast: dash to the marked enemy, RecastDamageCalc there
function VX.endMark(T)
    local p = T.state().p
    if p.mark then T.vfxStop(p.mark.fx) end
    p.mark = nil
end

local kit = T.define("vex", {
    base = { hp = 590, hpLvl = 104, regen = 6.5, regenLvl = 0.6, ad = 54, adLvl = 2.75, armor = 23, armorLvl = 4.45, mr = 28, mrLvl = 1.3, ms = 335, range = 550, as = 0.669, asLvl = 0.01, windupOffset = 0 },
    mana = { 490, 32, 1.2, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle", run = "run", death = "death", runSpeed = 335,   -- she glides (the clip covers 101): played at her own speed
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            attack_1 = 0.33, attack_1_hit = 1.4, attack_1_into_idle = 1.2, attack_1_into_run = 1.37,
            attack_2 = 0.33, attack_2_hit = 1.4, attack_2_into_idle = 1.2, attack_2_into_run = 1.37,
            attack_passive = 0.37, attack_passive_extrafar = 0.37, attack_passive_hit = 0.73, attack_passive_into_idle = 1.17,
            attack_passive_into_run = 1.37, attack_passive_near = 0.37, channel = 1.03, channel_wndup = 1.37,
            crit = 0.33, crit_hit = 1.27, crit_into_idle = 1.17, crit_into_run = 1.37,
            dance = 5.47, death = 2.37, homeguard = 1.03, homeguard_start = 1.27,
            idle = 12.03, idle_in = 2.37, idle_in_into_run = 1.37, idle_variation = 12.03,
            idle_variation2 = 6.03, joke = 8.2, knockup = 1.03, knockup_start = 0.6,
            laugh = 3.03, recall = 8.7, recall_winddown = 2.7, respawn = 5.03,
            run = 8.03, run_haste = 8.03, run_haste_start = 1.7, run_slow = 1.37,
            run_start = 1.37, spell1 = 1.07, spell1_into_idle = 1, spell1_into_run = 0.67,
            spell1_moving = 1.07, spell2 = 0.87, spell2_into_idle = 1.03, spell2_into_run = 1.03,
            spell2_moving = 0.87, spell3 = 0.8, spell3_into_idle = 0.8, spell3_into_run = 0.97,
            spell3_left = 0.8, spell3_left180 = 0.8, spell3_right = 0.8, spell3_right180 = 0.8,
            spell4_attack = 0.83, spell4_attack_into_idle = 0.9, spell4_attack_into_run = 0.93, spell4_cast = 0.8,
            spell4_cast_into_idle = 1.13, spell4_cast_into_run = 1, spell4_cast_left = 0.8, spell4_cast_left180 = 0.8,
            spell4_cast_right = 0.8, spell4_cast_right180 = 0.8, spell4_dash = 0.7, spell4_dash_start = 0.37,
            stun = 1.03, taunt_loop = 1.7, taunt_start = 4.03, turn_0 = 0.7,
            turn_l = 0.7, turn_r = 0.7,
        },
        impact = { crit = 8, attack_1 = 8, attack_2 = 8, attack_passive = 2 },   -- castFrame
    },
    attack = {
        anims = { "attack_1", "attack_2" }, crit = "crit",   -- attackAnim picks (the Gloom shot too)
        snd = { "sfx_Vex_VexBasicAttack", "sfx_Vex_VexBasicAttack2" },
        missile = { vfx = "Vex_BA_mis", speed = 2000 },
        hit = "Vex_BA_tar", critHit = "Vex_BA_tar",
    },
    greet = "vo_Vex_FirstEncounter3DGeneral",
    killVo = "vo_Vex_Kill3DGeneral",
    -- Doom 'n Gloom: VX.takeDoom / VX.fear, VX.gloom / VX.consume; dashes are enemies moving faster than VX.DASH_SPEED
    passive = {
        name = "Doom 'n Gloom",
        dv = { GloomDuration = 6, MaxDoomCD = 15, DashListenerRange = 1600, DashLockoutTime = 0.5, GloomCDChamp = 0.25, GloomCDNonChamp = 0.1, FearSlowPercentMax = 0.99, FearedMinionSpeed = 25, EFearedMinionSpeed = 5, FearSlowPercentMin = 0.6, RangeOfMaxFearSlow = 800, RangeOfMinFearSlow = 250, APRatio = 0.25 },
        calc = {
            GloomProcCalc = function(T, v, c) return T.byLevel(40, 150) + v("APRatio") * T.ap() end,
            FearDuration = function(T, v, c) return T.breakpoints(0.75, 0, { { 6, 0, 0.25 }, { 9, 0, 0.25 }, { 13, 0, 0.25 } }) end,
            DoomCD = function(T, v, c) return T.breakpoints(25, 0, { { 6, 0, -3 }, { 11, 0, -3 }, { 16, 0, -3 } }) end,
            GloomMinionMod = function(T, v, c) return T.breakpoints(0.4, 0, { { 6, 0, 0.05 }, { 9, 0, 0.05 }, { 13, 0, 0.05 }, { 16, 0, 0.05 } }) end,
        },
        pct = { GloomMinionMod = true },
        ready = function(T) local K = T.state(); return K ~= nil and K.p.doom == true end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Mistral Bolt: a wave through everything, 500 out at 600 (180 wide), then to 1200 at 3200 (80 wide)
    Q = {
        name = "Mistral Bolt", spell = "VexQ",
        kind = "custom",
        cd = { 8, 8, 7, 6, 5, 4, 4 }, cost = { 45, 50, 55, 60, 65, 65 }, cast = 0.15, anim = "spell1", range = VX.Q_RANGE, width = VX.Q_W1, speed = VX.Q_SPEED1,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Vex_VexQ_cast3D",
        dv = { BaseDamage = { 25, 70, 115, 160, 205, 250, 295 }, APRatio = 0.7 },
        calc = {
            QDamageCalc = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local player, sp, r = ctx.player, ctx.sp, ctx.rank
            local doom = VX.takeDoom(T)
            T.play("sfx_Vex_VexQ_OnCast", 0.9)
            T.play(doom and "sfx_Vex_VexQ_Doom_missilelaunch" or "sfx_Vex_VexQ_missilelaunch", 0.8)
            T.vfx(doom and "Vex_Q_Transform_Fear" or "Vex_Q_Spawn", { pos = player.Position, dir = ctx.dir })
            ctx.hits = {}
            local function hit(T, c, e)
                if e.isGrid or not T.validTarget(e) then return end
                T.damage(player, e, T.calc(sp, "QDamageCalc", r), "magic", true)
                T.vfx("Vex_Q_New_tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Vex_VexQ_OnHit", 0.7)
                VX.consume(T, player, e)
                if doom then VX.fear(T, e) end
            end
            local m = T.launch(ctx, { dir = ctx.dir, range = VX.Q_SPLIT, speed = VX.Q_SPEED1, width = VX.Q_W1, pierce = true, height = 60,
                vfx = doom and "Vex_Q_Mis_Wide_Fear" or "{cff9956d}", spec = { onHit = hit } })
            m.onEnd = function(T)
                T.vfx(doom and "Vex_Q_Transform_Fear" or "Vex_Q_Transform", { pos = m.pos, dir = ctx.dir })
                T.launch(ctx, { from = m.pos, dir = ctx.dir, range = VX.Q_RANGE - VX.Q_SPLIT, speed = VX.Q_SPEED2, width = VX.Q_W2, pierce = true, height = 60,
                    vfx = doom and "Vex_Q_Mis_Pt2_Fear" or "{7a558919}", spec = { onHit = hit } })
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Personal Space: ShieldCalc for ShieldDuration s and WDamageCalc magic within AOERadius
    W = {
        name = "Personal Space", spell = "VexW",
        kind = "self",
        cd = { 17, 16, 15, 14, 13, 12, 11 }, cost = 75, cast = 0.25, castMove = 0, anim = "spell2", radius = 475,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Vex_VexW_cast3D",
        dv = { ShieldAmount = { 25, 50, 75, 100, 125, 150, 175 }, BaseDamage = { 40, 80, 120, 160, 200, 240, 280 }, ShieldDuration = 2.5, AOERadius = 475, BonusAOERadiusVsDashes = 75, DamageAPRatio = 0.3 },
        calc = {
            ShieldCalc = function(T, v, c) return v("ShieldAmount") + 0.75 * T.ap() end,
            WDamageCalc = function(T, v, c) return v("BaseDamage") + v("DamageAPRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local player, sp, r = ctx.player, ctx.sp, ctx.rank
            local doom = VX.takeDoom(T)
            T.play(doom and "sfx_Vex_VexW_cast_doom" or "sfx_Vex_VexW_cast", 0.9)
            T.vfx(doom and "Vex_W_Ground_Fear" or "Vex_W_ground", { pos = player.Position })
            local sh = T.shield(T.calc(sp, "ShieldCalc", r), sp.dv.ShieldDuration)
            T.state().p.wShield = { sh = sh, fx = T.vfx("Vex_W_shield", { model = true, track = sp.dv.ShieldDuration }) }
            local hit = false
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.AOERadius))) do
                if not e.isGrid and T.validTarget(e) then
                    T.damage(player, e, T.calc(sp, "WDamageCalc", r), "magic", true)
                    T.vfx("Vex_W_tar", { follow = e, height = T.midHeight(e) })
                    VX.consume(T, player, e)
                    if doom then VX.fear(T, e) end
                    hit = true
                end
            end
            if hit then T.play("sfx_Vex_VexW_hit", 0.8) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Looming Darkness: Shadow flies to the point (800, 1300) and bursts, StartingRadius to MaxRadius by distance:
    -- EDamageCalc, a slow and Gloom (it can't consume it)
    E = {
        name = "Looming Darkness", spell = "VexE",
        kind = "custom",
        cd = 13, cost = { 70, 80, 90, 100, 110, 110 }, cast = 0.25, anim = "spell3", range = VX.E_RANGE, radius = 300,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Vex_VexE_cast3D",
        dv = { BaseDamage = { 30, 50, 70, 90, 110, 130, 150 }, SlowAmount = { 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55 }, SlowDuration = 2, StartingRadius = 200, RadiusGrowthRate = 13, APRatio = { 0.35, 0.4, 0.45, 0.5, 0.55, 0.6, 0.65 }, MaxRadius = 300, GloomCDChampTooltip = 0.25, GloomCDNonChampTooltip = 0.1 },
        calc = {
            EDamageCalc = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local player, sp, p = ctx.player, ctx.sp, T.state().p
            local doom = VX.takeDoom(T)
            local to = ctx.point or ctx.aim
            local dist = to:Distance(player.Position) / T.lu(1)
            local secs = dist / VX.E_SPEED
            local rad = sp.dv.StartingRadius + (sp.dv.MaxRadius - sp.dv.StartingRadius) * math.min(1, dist / VX.E_RANGE)
            T.play("sfx_Vex_VexE_OnCast", 0.9)
            T.play("sfx_Vex_VexE_missilelaunch", 0.8)
            if doom then T.play("sfx_Vex_VexE_buffactivate_doom", 0.7) end
            T.vfx("Vex_E_cas", { model = true })
            T.vfx("Vex_E_mis", { pos = player.Position, targetPos = to, height = 80, track = secs })
            T.vfx(doom and "Vex_E_Tell_Fear" or "Vex_E_Tell", { pos = to, track = secs })
            p.eLand[#p.eLand + 1] = { at = to, left = math.max(1, T.frames(secs)), rad = rad, doom = doom, rank = ctx.rank }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Shadow Surge: a bolt (range by rank, 1600) to the first enemy: RDamageCalc and a 4 s mark; recast to dash
    -- there (2200) for RecastDamageCalc. A kill within TakedownWindow s of its damage resets the cooldown
    R = {
        name = "Shadow Surge", spell = "VexR",
        kind = "custom",
        cd = { 140, 140, 120, 100, 100, 100, 100 }, cost = 100, cast = 0.25, anim = "spell4_cast", range = 3000, width = VX.R_WIDTH, speed = VX.R_SPEED,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Vex_VexR_cast3D", voChance = 1,
        dv = { BaseDamage = { 25, 75, 125, 175, 225, 275, 325 }, RecastDamage = { 50, 150, 250, 350, 450, 550, 650 }, R2Duration = 4, TakedownWindow = 8, ResetWindow = 12 },
        calc = {
            RDamageCalc = function(T, v, c) return v("BaseDamage") + 0.2 * T.ap() end,
            RecastDamageCalc = function(T, v, c) return v("RecastDamage") + 0.5 * T.ap() end,
        },
        fire = function(T, ctx)
            local player, sp, r, p = ctx.player, ctx.sp, ctx.rank, T.state().p
            local range = ({ 2000, 2000, 2500, 3000 })[math.min(4, r + 1)]
            T.play("sfx_Vex_VexR_OnCast", 0.9)
            T.play("sfx_Vex_VexR_missilelaunch", 0.8)
            T.vfx("Vex_R_cas", { model = true })
            T.launch(ctx, { dir = ctx.dir, range = range, speed = VX.R_SPEED, width = VX.R_WIDTH, height = 80, vfx = "Vex_R_Travel_mis",
                onArrive = function(T, c, e)
                    if e.isGrid or not T.validTarget(e) then return end
                    T.damage(player, e, T.calc(sp, "RDamageCalc", r), "magic", true)
                    p.rHit[GetPtrHash(e)] = T.frame()
                    T.vfx("Vex_R_R1_tar", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Vex_VexR_OnHit", 0.9)
                    VX.endMark(T)
                    p.mark = { e = e, fx = T.vfx("Vex_R_Target", { follow = e, height = T.midHeight(e) * 2, track = sp.dv.R2Duration }) }
                    T.state().s.R.recast = { left = T.frames(sp.dv.R2Duration), text = "R", e = e, rank = r, onExpire = function(T) VX.endMark(T) end }
                end })
        end,
        recast = function(T, rc, player, aim)
            local e, p = rc.e, T.state().p
            T.state().s.R.recast = nil
            if not T.validTarget(e) then VX.endMark(T); return false end
            local ctx = { key = "R", sp = D.R, rank = rc.rank, player = player, aim = aim, dir = T.dirTo(player.Position, e.Position) }
            T.play("sfx_Vex_VexR2_OnCast", 0.9)
            T.play("sfx_Vex_VexR2_travel_missilelaunch", 0.7)
            T.vo("vo_Vex_VexR2_cast3D", 0.8)
            T.playAction("spell4_dash_start", 1, ctx.dir, false)
            local trail = T.vfx("Vex_R_cas_Trails", { model = true, track = 2 })
            T.dash(ctx, e.Position, VX.R_DASH, { target = e, onEnd = function(T)
                T.vfxStop(trail)
                VX.endMark(T)
                T.playAction("spell4_attack", 1, ctx.dir, true)
                if not T.validTarget(e) then return end
                T.damage(player, e, T.calc(D.R, "RecastDamageCalc", rc.rank), "magic", true)
                p.rHit[GetPtrHash(e)] = T.frame()
                T.vfx("Vex_R_R2_tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Vex_VexR2_hit", 0.9)
            end })
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { gloom = {}, doom = false, doomCd = T.frames(15), eLand = {}, rHit = {}, eHit = {}, dashLock = {} } end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            if not t.isGrid and p.gloom[GetPtrHash(t)] then
                p.gloomShot = true
                return "attack_passive", "sfx_Vex_VexPGloomAttack"
            end
            p.gloomShot = false
            local i = n % 2 + 1
            T.vo(i == 1 and "vo_Vex_VexBasicAttack_cast3D" or "vo_Vex_VexBasicAttack2_cast3D", 0.1)
            return i == 1 and "attack_1" or "attack_2", i == 1 and "sfx_Vex_VexBasicAttack" or "sfx_Vex_VexBasicAttack2"
        end,
        launchAuto = function(T, player, sw)
            local p, t = T.state().p, sw.target
            if not T.validTarget(t) then return end
            local gl = p.gloomShot
            local ctx = { key = "A", sp = {}, rank = 0, player = player, dir = T.dirTo(player.Position, t.Position) }
            T.playKnown(sw.snd .. "_missilelaunch", 0.8)
            T.vfx("Vex_BA_cas", { model = true })
            T.launch(ctx, { target = t, speed = gl and VX.GLOOM_MIS or 2000, height = 70, vfx = gl and "Vex_P_Gloom_Debuff_Mis" or "Vex_BA_mis",
                onArrive = function(_, _, x)
                    T.playKnown(sw.snd .. "_OnHit", 0.9)
                    T.autoLands(player, x, false, sw)
                    if gl then VX.consume(T, player, x) end
                end })
        end,
        onKill = function(T, player, npc)
            local p = T.state().p
            local h = GetPtrHash(npc)
            local at = p.rHit[h]
            if at and T.frame() - at <= T.frames(D.R.dv.TakedownWindow) then
                T.state().s.R.cd = 0
                T.vfx("Vex_R_mis_max", { model = true })
            end
            p.rHit[h] = nil
            if p.eHit[h] and T.frame() - p.eHit[h] <= T.frames(1) then
                local champ = T.isChampion(npc)
                p.doomCd = math.floor(p.doomCd * (1 - (champ and D.E.dv.GloomCDChampTooltip or D.E.dv.GloomCDNonChampTooltip)))
            end
        end,
        tick = function(T, player)
            local p, pv = T.state().p, D.passive
            if not p.doom then
                p.doomCd = p.doomCd - 1
                if p.doomCd <= 0 then
                    p.doom = true
                    p.doomFx = T.vfx("Vex_P_Doom", { model = true, track = 999 })
                    T.play("sfx_Vex_VexPDoom_buffactivate", 0.8)
                    T.vo("vo_Vex_Spell3DPReady", 0.4)
                end
            end
            -- enemies dashing near her get Gloom
            local fast = T.lu(VX.DASH_SPEED) / T.FPS
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(pv.dv.DashListenerRange))) do
                if not e.isGrid and T.validTarget(e) and e.Velocity:Length() > fast then
                    local h = GetPtrHash(e)
                    if (p.dashLock[h] or 0) <= T.frame() then
                        p.dashLock[h] = T.frame() + T.frames(pv.dv.DashLockoutTime)
                        T.vfx("Vex_P_DashProc", { follow = e, height = T.midHeight(e) })
                        VX.gloom(T, e)
                    end
                end
            end
            for h, g in pairs(p.gloom) do
                g.left = g.left - 1
                if g.left <= 0 or not T.validTarget(g.e) then T.vfxStop(g.fx); p.gloom[h] = nil end
            end
            for i = #p.eLand, 1, -1 do
                local l = p.eLand[i]
                l.left = l.left - 1
                if l.left <= 0 then
                    table.remove(p.eLand, i)
                    local sp = D.E
                    T.vfx("Vex_E_explosion", { pos = l.at })
                    T.play("sfx_Vex_VexE_hit", 0.9)
                    for _, e in ipairs(T.enemiesNear(l.at, T.lu(l.rad))) do
                        if not e.isGrid and T.validTarget(e) then
                            p.eHit[GetPtrHash(e)] = T.frame()
                            T.damage(player, e, T.calc(sp, "EDamageCalc", l.rank), "magic", true)
                            T.slow(e, T.val(sp.dv.SlowAmount, l.rank), sp.dv.SlowDuration)
                            if T.validTarget(e) then VX.gloom(T, e) end
                            if l.doom then VX.fear(T, e) end
                        end
                    end
                end
            end
            local w = p.wShield
            if w and w.sh and w.sh.left <= 0 then T.vfxStop(w.fx); T.play("sfx_Vex_VexW_buffdeactivate", 0.5); p.wShield = nil end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, g in pairs(p.gloom) do T.vfxStop(g.fx) end
            p.gloom, p.eLand, p.rHit, p.eHit, p.dashLock = {}, {}, {}, {}, {}
            VX.endMark(T)
            T.state().s.R.recast = nil
        end,
    },
}) D = kit.def
