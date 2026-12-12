-- Lee Sin. Numbers from ../reference/league/leesin (scripts/champ_info.py leesin), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local LS = {}
LS.P_AS, LS.P_HITS, LS.P_WINDOW = 0.4, 2, 3         -- wiki: 40% for the next 2 attacks within 3 s
LS.Q_WIDTH, LS.Q_MARK, LS.Q_RECAST_COST = 60, 3, 25 -- wiki: 120 wide (60 centre to edge, as the bin); mark 3 s; Resonating Strike 25 energy
LS.Q_DASH = 1350                                     -- bin DashSpeed; the wiki adds his move speed
LS.W_RANGE, LS.W_WINDOW, LS.W_RECAST_COST = 700, 3, 25
LS.E_WINDOW, LS.E_RECAST_COST, LS.E2_RADIUS = 3, 25, 550   -- wiki: Cripple 25 energy, 550 around him
LS.E_MARK = 4
LS.R_KICK, LS.R_FLIGHT, LS.R_KNOCKUP, LS.R_COLLIDE = 800, 0.8, 1, 160   -- wiki: 800 over 0.8 s, 1 s up, 160 radius

function LS.dashSpeed(T) return LS.Q_DASH + T.ms() end

-- Flurry: any ability gives the next two attacks 40% attack speed and energy back
function LS.flurry(T)
    local p = T.state().p
    p.flurry = { n = LS.P_HITS, left = T.frames(LS.P_WINDOW) }
    if not p.flurryFx then
        p.flurryFx = { T.vfx("LeeSin_P_buf_L", { model = true, track = LS.P_WINDOW }), T.vfx("LeeSin_P_buf_R", { model = true, track = LS.P_WINDOW }) }
    end
    T.recache()
end

function LS.endFlurry(T)
    local p = T.state().p
    p.flurry = nil
    for _, f in ipairs(p.flurryFx or {}) do T.vfxStop(f) end
    p.flurryFx = nil
    T.recache()
end

local kit = T.define("leesin", {
    name = "LeeSin", event = "LeeSin",
    base = { hp = 645, hpLvl = 108, regen = 7.5, regenLvl = 0.7, ad = 66, adLvl = 3.4, armor = 36, armorLvl = 4.5, mr = 32, mrLvl = 2.05, ms = 345, range = 125, as = 0.651, asLvl = 0.03, windupOffset = -0.1047 },
    mana = { 200, 0, 10, 0 },   -- energy: 200, 10 a second
    anims = {
        idle = "idle_passive", run = "run_combat", death = "death", runSpeed = 370.3,   -- the run clip's own speed (feet) x skin scale
        spawn = "recall_winddown",   -- played in the recall arrival beam
        len = {
            attack1 = 0.37, attack1_toidle = 1.93, attack2 = 0.4, attack2_toidle = 2.17,
            attack3 = 0.4, attack3_toidle = 2.3, attack4 = 0.4, attack4_toidle = 2.17,
            channel = 2.43, channel_loop = 0.77, dance = 6.97, dance_in = 0.7,
            death = 5.03, homeguard = 1.57, homeguard_in = 0.33, idle_active = 3.03,
            idle_activein = 3.07, idle_passive = 3.5, idle_passivein = 3.07, idle_var1 = 5.93,
            joke = 5.77, laugh = 5.4, recall = 8.6, recall_winddown = 1.77,
            run_base = 1.57, run_combat = 0.7, run_combatout = 3.77, run_in = 1.03,
            run_in_base = 0.73, run_inleft = 1.03, run_inright = 1.03, spell1_b = 0.7,
            spell1_b_loop = 0.37, spell1_cast = 1.2, spell1_toidle = 1, spell1_torun = 1.27,
            spell2_fly = 1.37, spell2_toidle = 1.3, spell2b_idle = 0.87, spell2b_run = 0.7,
            spell3_b_idle = 0.8, spell3_b_moving = 1.2, spell3_cast = 2.2, spell3_to_run = 1.2,
            spell3_toidle = 1.07, spell4_toidle = 1, spell4_torun = 1.73, spell4a = 0.33,
            taunt = 5.4,
        },
        impact = { attack1 = 9, attack2 = 9, attack3 = 9, attack4 = 9 },   -- castFrame
    },
    attack = {
        anims = { "attack1", "attack2", "attack3", "attack4" }, crit = "attack4",
        snd = { "sfx_LeeSin_LeeSinBasicAttack", "sfx_LeeSin_LeeSinBasicAttack2", "sfx_LeeSin_LeeSinBasicAttack3", "sfx_LeeSin_LeeSinBasicAttack4" },
        hit = "LeeSin_BA_01", critHit = "LeeSin_BA_crit_01",
    },
    greet = "vo_LeeSin_Move2DFirst",
    killVo = "vo_LeeSin_Kill3DGeneral",
    -- Flurry: after each ability his next 2 attacks within 3 s get 40% attack speed; the first gives back
    -- TTFirstHitEnergy energy, the second EnergyReturn
    passive = {
        name = "Flurry",
        dv = { PassiveAS = 40, FirstHitEnergyMult = 2 },
        calc = {
            EnergyReturn = function(T, v, c) return T.breakpoints(10, 0, { { 7, 0, 5 }, { 13, 0, 5 } }) end,
            TTFirstHitEnergy = function(T, v, c) return (c("EnergyReturn")) * (v("FirstHitEnergyMult")) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Sonic Wave: a 1200 wave (120 wide, 1800): InitialDamage to the first enemy hit, marked 3 s. Recast (25 energy):
    -- Resonating Strike dashes to it (1350 + move speed) for RecastDamage, up to double with its missing health.
    Q = {
        name = "Sonic Wave / Resonating Strike", spell = "LeeSinQOne",
        kind = "line",
        cd = { 11, 10, 9, 8, 7, 6, 6 }, cost = 50, cast = 0.25, anim = "spell1_cast", range = 1200, width = LS.Q_WIDTH, speed = 1800,
        vfx = { mis = "LeeSin_Q_mis_01", hit = "LeeSin_Q_tar" },
        dv = { Q1BaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, Q2BaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, Q1ADRatio = 0.9, Q2ADRatio = 0.9, Q2MaxMissingHealthMod = 1, ReactivateTime = 3, CherryBonusHaste = 30, DashSpeed = 1350 },
        calc = {
            InitialDamage = function(T, v, c) return v("Q1BaseDamage") + v("Q1ADRatio") * T.bonusAd() end,
            RecastDamage = function(T, v, c) return v("Q2BaseDamage") + v("Q2ADRatio") * T.bonusAd() end,
            EmpoweredDamage = function(T, v, c) return (c("RecastDamage")) * (2) end,
        },
        dmg = { calc = "InitialDamage", type = "physical" },
        snd = { cast = "sfx_LeeSin_LeeSinQOne_OnCast", mis = "sfx_LeeSin_LeeSinQOne_OnMissileLaunch", hit = "sfx_LeeSin_LeeSinQOne_OnHit" },
        vo = "vo_LeeSin_LeeSinQOne_cast3D",
        fire = function(T, ctx)
            local sp = ctx.sp
            T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, height = 60, onArrive = function(T, c, e)
                if e.isGrid then return end
                T.hit(c, e)
                if not T.validTarget(e) then return end
                T.play("sfx_LeeSin_LeeSinQOne_OnBuffActivate", 0.7)
                local mark = T.vfx("LeeSin_Q_SonicWave_tar_Watched_01", { follow = e, height = T.midHeight(e), track = sp.dv.ReactivateTime })
                T.state().s.Q.recast = { left = T.frames(sp.dv.ReactivateTime), text = "Q", e = e, mark = mark, rank = c.rank,
                    onExpire = function(T, rc) T.vfxStop(rc.mark) end }
            end })
        end,
        recast = function(T, rc, player, aim)
            local e = rc.e
            if not T.validTarget(e) then T.vfxStop(rc.mark); T.state().s.Q.recast = nil; return false end
            if not T.spend(LS.Q_RECAST_COST) then return false end
            T.state().s.Q.recast = nil
            local sp = D.Q
            local ctx = { key = "Q", sp = sp, rank = rc.rank, player = player, aim = aim, dir = T.dirTo(player.Position, e.Position), hits = {} }
            T.play("sfx_LeeSin_LeeSinQTwo_OnCast", 0.8)
            T.vo("vo_LeeSin_LeeSinQTwo_cast3D", 0.5)
            T.playAction("spell1_b_loop", 1, ctx.dir, false)
            local trail = T.vfx("LeeSin_Q_Dash_Trail", { model = true, track = 2 })
            T.vfx("LeeSin_Q_Dash_Floor", { pos = player.Position })
            LS.flurry(T)
            T.dash(ctx, e.Position, LS.dashSpeed(T), { target = e, onEnd = function(T, c)
                T.vfxStop(trail)
                T.vfxStop(rc.mark)
                if not T.validTarget(e) then return end
                local hp, max = T.leagueHp(e)
                local missing = max > 0 and math.max(0, 1 - hp / max) or 0
                local dmg = T.calc(sp, "RecastDamage", c.rank) * (1 + sp.dv.Q2MaxMissingHealthMod * missing)
                T.damage(player, e, dmg, "physical")
                T.vfx("Leesin_Q2_Tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_LeeSin_LeeSinQTwoDash_hit", 0.9)
            end })
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Safeguard: a ward hop: he dashes (1350 + move speed) to a point within 700 and takes a ShieldAmount shield for
    -- 2 s (there are no allies to shield). Recast within 3 s (25 energy): Iron Will, LifestealAndSpellVamp% omnivamp 4 s.
    W = {
        name = "Safeguard / Iron Will", spell = "LeeSinWOne",
        kind = "circle",
        cd = 7, cost = 50, anim = "spell2_fly", range = LS.W_RANGE,
        dv = { LifestealAndSpellVamp = { 6, 10, 14, 18, 22, 26, 30 }, ShieldValue = { 15, 60, 105, 150, 195, 240, 285 }, ShieldDuration = 2, DashSpeed = 1350, W1ReactivateTime = 3, W1CooldownRecovered = 0.5, LifestealAndSpellVampTime = 4 },
        calc = {
            ShieldAmount = function(T, v, c) return v("ShieldValue") + 0.8 * T.ap() end,
        },
        snd = { cast = "sfx_LeeSin_LeeSinWOne_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            local function arrive()
                T.shield(T.calc(sp, "ShieldAmount", r), sp.dv.ShieldDuration)
                T.vfx("LeeSin_W_shield_self", { model = true, track = sp.dv.ShieldDuration })
                T.play("sfx_LeeSin_LeeSinWOneShield_OnBuffActivate", 0.8)
                T.vo("vo_LeeSin_LeeSinWOne_hit3D", 0.5)
            end
            T.state().s.W.recast = { left = T.frames(sp.dv.W1ReactivateTime), text = "W", rank = r }
            local to = ctx.point
            if to:Distance(player.Position) < T.lu(60) then arrive(); return end
            T.play("sfx_LeeSin_LeeSinWOneDash_OnBuffActivate", 0.7)
            local trail = T.vfx("LeeSin_W_Dash_ToAlly_Trail", { model = true, track = 2 })
            T.vfx("LeeSin_W_Dash_ToAlly_Floor", { pos = player.Position })
            T.dash(ctx, to, LS.dashSpeed(T), { onEnd = function() T.vfxStop(trail); arrive() end })
        end,
        recast = function(T, rc, player, aim)
            if not T.spend(LS.W_RECAST_COST) then return false end
            T.state().s.W.recast = nil
            local dv = D.W.dv
            T.play("sfx_LeeSin_LeeSinWTwo_OnCast", 0.8)
            T.vo("vo_LeeSin_LeeSinWTwo_cast3D", 0.5)
            T.vfxStop(T.state().p.ironFx)
            T.state().p.iron = { vamp = T.val(dv.LifestealAndSpellVamp, rc.rank) / 100, left = T.frames(dv.LifestealAndSpellVampTime) }
            T.state().p.ironFx = T.vfx("LeeSin_W_ironWill_armor", { model = true, track = dv.LifestealAndSpellVampTime })
            LS.flurry(T)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Tempest: InitialDamage magic within 450, marking what it hits for 4 s. If it hit, recast within 3 s (25 energy):
    -- Cripple slows marked enemies within 550 by SlowAmount% (League's decay over 4 s kept as the full slow for 2 s)
    E = {
        name = "Tempest / Cripple", spell = "LeeSinEOne",
        kind = "self",
        cd = 8, cost = 50, cast = 0.25, anim = "spell3_cast", radius = 450,
        vfx = { cast = "LeeSin_E_cas" },
        dv = { SlowAmount = { 25, 35, 45, 55, 65, 75, 85 }, E1Damage = { 10, 35, 60, 85, 110, 135, 160 }, ReactivateTime = 3, SlowDuration = 4 },
        calc = {
            InitialDamage = function(T, v, c) return v("E1Damage") + 0.9 * T.totalAd() end,
        },
        dmg = { calc = "InitialDamage", type = "magic" },
        snd = { cast = "sfx_LeeSin_LeeSinEOne_OnCast", mis = false, hit = "sfx_LeeSin_LeeSinEOne_OnHitLocation" },
        vo = "vo_LeeSin_LeeSinEOne_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            T.vfx("LeeSin_E_AOE_Explosion", { pos = player.Position })
            T.play("sfx_LeeSin_LeeSinEOne_hitlocation_ground", 0.8)
            local marked = {}
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.radius))) do
                if not e.isGrid then
                    T.hit(ctx, e)
                    if T.validTarget(e) then
                        marked[#marked + 1] = { e = e, fx = T.vfx("LeeSin_E_Debuff_onEnemy", { follow = e, track = LS.E_MARK }) }
                    end
                end
            end
            if #marked == 0 then return end
            T.state().s.E.recast = { left = T.frames(sp.dv.ReactivateTime), text = "E", rank = ctx.rank, marked = marked, at = T.frame() }
        end,
        recast = function(T, rc, player, aim)
            if T.frame() - rc.at < T.frames(0.1) then return false end
            if not T.spend(LS.E_RECAST_COST) then return false end
            T.state().s.E.recast = nil
            local dv = D.E.dv
            T.play("sfx_LeeSin_LeeSinETwo_OnCast", 0.8)
            T.vo("vo_LeeSin_LeeSinETwo_cast3D", 0.5)
            T.vfx("LeeSin_E_Debuff_Cas", { model = true })
            for _, m in ipairs(rc.marked) do
                if T.validTarget(m.e) and m.e.Position:Distance(player.Position) <= T.lu(LS.E2_RADIUS) + m.e.Size then
                    T.slow(m.e, T.val(dv.SlowAmount, rc.rank) / 100, dv.SlowDuration / 2)
                    T.play("sfx_LeeSin_LeeSinETwoDebuff_buffactivate", 0.5)
                end
            end
            LS.flurry(T)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Dragon's Rage: kicks an enemy within 375 800 away over 0.8 s, Damage and up 1 s; whatever it flies into (160)
    -- takes Damage and is knocked up 1 s (the bonus-health part skipped: Isaac's monsters have none). Bosses don't fly.
    R = {
        name = "Dragon's Rage", spell = "LeeSinR",
        kind = "target",
        cd = { 100, 110, 85, 60, 60, 60, 60 }, cast = 0.25, anim = "spell4a", range = 375,
        vfx = { cast = "LeeSin_R_kick_cas", hit = "LeeSin_R_impact" },
        dv = { BaseDamage = { -50, 150, 350, 550, 750, 950, 1150 }, PercentHPCarryThrough = { 12, 12, 15, 18, 21, 24, 27 }, KickDistance = 800 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 2 * T.bonusAd() end,
        },
        dmg = { calc = "Damage", type = "physical" },
        snd = { cast = "sfx_LeeSin_LeeSinR_OnCast", mis = false, hit = "sfx_LeeSin_LeeSinR_OnHit" },
        vo = "vo_LeeSin_LeeSinR_cast3D",
        fire = function(T, ctx)
            local sp, player, e = ctx.sp, ctx.player, ctx.target
            if not T.validTarget(e) then return end
            ctx.hits = {}
            T.hit(ctx, e)
            T.knockUp(e, LS.R_KNOCKUP)
            if not T.validTarget(e) or e:IsBoss() then return end
            local dir = T.dirTo(player.Position, e.Position)
            T.state().p.kick = { e = e, ctx = ctx, dir = dir, left = T.frames(LS.R_FLIGHT),
                                 step = T.lu(sp.dv.KickDistance) / T.frames(LS.R_FLIGHT), hit = { [GetPtrHash(e)] = true },
                                 fx = T.vfx("LeeSin_R_self_mis", { follow = e, height = T.midHeight(e), track = LS.R_FLIGHT }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = {} end,
        onCast = function(T, ctx) LS.flurry(T) end,
        asBonus = function(T) return T.state().p.flurry and LS.P_AS or 0 end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            local f = p.flurry
            if not f or t.isGrid then return end
            local back = T.calc(D.passive, "EnergyReturn", 1)
            T.restoreMana(f.n == LS.P_HITS and back * D.passive.dv.FirstHitEnergyMult or back)
            f.n = f.n - 1
            if f.n <= 0 then LS.endFlurry(T) end
        end,
        dealing = function(T, e, dmg)
            local iron = T.state().p.iron
            if iron and dmg and dmg > 0 then T.heal(Isaac.GetPlayer(0), dmg * iron.vamp) end
            return dmg
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.flurry then
                p.flurry.left = p.flurry.left - 1
                if p.flurry.left <= 0 then LS.endFlurry(T) end
            end
            if p.iron then
                p.iron.left = p.iron.left - 1
                if p.iron.left <= 0 then p.iron = nil; T.vfxStop(p.ironFx); p.ironFx = nil end
            end
            local k = p.kick
            if k then
                local e = k.e
                k.left = k.left - 1
                local room = Game():GetRoom()
                local to = e.Position + k.dir * k.step
                local blocked = not room:IsPositionInRoom(to, 0) or room:GetGridCollisionAtPos(to) ~= GridCollisionClass.COLLISION_NONE
                if not T.validTarget(e) or k.left <= 0 or blocked then
                    T.vfxStop(k.fx)
                    p.kick = nil
                else
                    e.Position = to
                    e.Velocity = Vector(0, 0)
                    for _, x in ipairs(T.enemiesNear(e.Position, T.lu(LS.R_COLLIDE))) do
                        local h = not x.isGrid and GetPtrHash(x)
                        if h and not k.hit[h] then
                            k.hit[h] = true
                            T.hit(k.ctx, x, 1, { dmg = D.R.dmg })
                            T.play("sfx_LeeSin_LeeSinR_hit2", 0.9)
                            T.knockUp(x, LS.R_KNOCKUP)
                            T.vfx("LeeSin_R_unit_impact", { follow = x, height = T.midHeight(x) })
                        end
                    end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            if p.kick then T.vfxStop(p.kick.fx) end
            p.kick = nil
            LS.endFlurry(T)
            for _, k in ipairs({ "Q", "E" }) do
                local rc = T.state().s[k].recast
                if rc then
                    if rc.mark then T.vfxStop(rc.mark) end
                    T.state().s[k].recast = nil
                end
            end
        end,
    },
}) D = kit.def
