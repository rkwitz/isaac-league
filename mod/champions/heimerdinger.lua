-- Heimerdinger. Numbers from ../reference/league/heimerdinger (scripts/champ_info.py heimerdinger), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local HD = {}
-- H-28G (HeimerTYellow's bin): range 550, 1.25 attacks/s, the bolt at castFrame 12.775; the beam is its
-- HeimerdingerTurretEnergyBlast: a 1000-long, 50-wide line. Charge fills over BeamCooldown (90 s); W and E add to it.
HD.T_RANGE, HD.T_AS, HD.T_IMPACT = 550, 1.25, 12.775 / 30
HD.T_MIS_SPEED = 1599.4
HD.T_BEAM_RANGE, HD.T_BEAM_WIDTH, HD.T_BEAM_SPEED = 1000, 50, 1650
HD.T_LENS = { heimerturret_spawn = 33 / 30, heimerturret_attack1 = 51 / 30, heimerturret_death = 31 / 30, heimerturret_deactivate = 31 / 30 }
HD.T_CHARGE_NEAR = 1000          -- wiki: W and E charge turrets within 1000
HD.T_DORMANT = 8                 -- the tooltip: turrets go dormant 8 s after he leaves (DistanceToHeimer)
-- H-28Q Apex (HeimerTBlue's bin): range 650, 1.25 attacks/s, castFrame 12.95; beam 75 wide.
HD.A_RANGE, HD.A_AS, HD.A_IMPACT = 650, 1.25, 12.95 / 30
HD.A_LENS = { heimerturret_mega_spawn = 31 / 30, heimerturret_mega_attack1 = 51 / 30, heimerturret_mega_death = 57 / 30 }
HD.A_SECONDS = 8
HD.A_SPLASH = 150                -- its shots hit an area (size not given: a guess)
HD.A_SLOW, HD.A_SLOW_SEC = 0.25, 2   -- the tooltip
HD.A_CHARGE_S, HD.A_CHARGE_HIT = 0.125, 0.2   -- wiki: 12.5% a second and 20% an attack
HD.P_RADIUS = 300                -- Hextech Affinity
HD.W_SPREAD = 45                 -- League units between rockets at launch (not given: a guess); they cross at the aim point
HD.W_RANGE, HD.W_WIDTH, HD.W_SPEED = 1350, 40, 1500   -- HeimerdingerWAttack2 (750 accelerating to 3000: a mean)
HD.WR_WIDTH, HD.WR_WAVES, HD.WR_GAP = 60, 4, 0.2      -- Rocket Swarm: 4 waves (the gap is a guess)
HD.E_SPEED = 1200
HD.EU_BOUNCE = 250               -- CH-3X: three discharges along the cast direction (spacing not given: a guess)

function HD.p(T) return T.state().p end

local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- charge every turret (normal ones) within range of a point
function HD.charge(T, pos, amt)
    for _, pet in ipairs(HD.p(T).turrets) do
        if not pet.dying and pet.pos:Distance(pos) <= T.lu(HD.T_CHARGE_NEAR) then pet.charge = math.min(1, pet.charge + amt) end
    end
end

-- a turret's bolt
function HD.bolt(T, pet, e, apex)
    local player, r = T.player(), pet.rank
    local ctx = { key = "Q", sp = D.Q, rank = r, player = player, hits = {} }
    T.launch(ctx, { from = pet.pos, target = e, speed = HD.T_MIS_SPEED, height = 60,
        vfx = apex and "Heimerdinger_R_MegaTurret_Mis" or "Heimerdinger_Q_Turret_Mis",
        onArrive = function(T, c, t)
            if apex then
                T.vfx("Heimerdinger_R_MegaTurret_Tar", { pos = t.Position, height = T.midHeight(t) })
                T.play("sfx_HeimerTBlue_HeimerTBlueBasicAttack_OnHit", 0.5)
                for _, o in ipairs(T.enemiesNear(t.Position, T.lu(HD.A_SPLASH))) do
                    if not o.isGrid and T.validTarget(o) then
                        T.damage(player, o, T.calc(D.R, "QUltDamage", pet.rRank), "magic")
                        T.slow(o, HD.A_SLOW, HD.A_SLOW_SEC)
                    end
                end
            else
                T.vfx("Heimerdinger_Q_Turret_Tar", { follow = t, height = T.midHeight(t) })
                T.play(pet.n % 2 == 0 and "sfx_HeimerTYellow_HeimerTYellowBasicAttack2_OnHit" or "sfx_HeimerTYellow_HeimerTYellowBasicAttack_OnHit", 0.4)
                T.damage(player, t, T.calc(D.Q, "Damage", r), "magic")
            end
        end })
end

-- the charged shot: a line through everything
function HD.beam(T, pet, e, apex)
    local player = T.player()
    local d = e.Position - pet.pos
    if d:Length() < 1 then return end
    d = d:Normalized()
    pet.charge = 0
    T.vfxStop(pet.chargeFx); pet.chargeFx = nil
    local ctx = { key = "Q", sp = D.Q, rank = pet.rank, player = player, dir = d, hits = {} }
    T.vfx(apex and "Heimerdinger_R_MegaTurret_Charged_Cas" or "Heimerdinger_Q_Turret_Cas", { pos = pet.pos, dir = d, height = 60 })
    T.play(apex and "sfx_HeimerTBlue_HeimerdingerTurretBigEnergyBlast_OnCast" or "sfx_HeimerTYellow_HeimerdingerTurretEnergyBlast_OnCast", 0.8)
    T.launch(ctx, { from = pet.pos, dir = d, range = HD.T_BEAM_RANGE, speed = HD.T_BEAM_SPEED, width = apex and 75 or HD.T_BEAM_WIDTH,
        pierce = true, height = 60, vfx = apex and "Heimerdinger_R_MegaTurret_Charged_Mis" or "Heimerdinger_Q_Turret_Charged_Mis",
        spec = { onHit = function(T, c, t)
            if not T.validTarget(t) then return end
            T.damage(player, t, apex and T.calc(D.R, "QUltDamageBeam", pet.rRank) or T.calc(D.Q, "DamageBeam", pet.rank), "magic")
            T.vfx(apex and "Heimerdinger_R_MegaTurret_Charged_Tar" or "Heimerdinger_Q_Turret_Charged_Tar", { follow = t, height = T.midHeight(t) })
            T.play(apex and "sfx_HeimerTBlue_HeimerdingerTurretBigEnergyBlast_OnHit" or "sfx_HeimerTYellow_HeimerdingerTurretEnergyBlast_OnHit", 0.6)
        end } })
end

-- per-frame turret upkeep: charge, the beam when full, going dormant away from him
function HD.turretTick(T, pet, apex)
    local player = T.player()
    if apex then
        pet.charge = math.min(1, pet.charge + HD.A_CHARGE_S / T.FPS)
    else
        pet.charge = math.min(1, pet.charge + 1 / (T.calc(D.Q, "BeamCooldown", pet.rank) * T.FPS))
        local far = pet.pos:Distance(player.Position) > T.lu(T.val(D.Q.dv.DistanceToHeimer, pet.rank))
        pet.away = far and (pet.away or 0) + 1 or 0
        local dormant = pet.away >= T.frames(HD.T_DORMANT)
        if dormant ~= (pet.dormant or false) then
            pet.dormant = dormant
            pet.anim, pet.time, pet.flags = dormant and "heimerturret_deactivate" or "heimerturret_spawn", 0, 2
            pet.busy = T.frames(HD.T_LENS[pet.anim])
            T.play(dormant and "sfx_HeimerTYellow_HeimerTurretShutdown_OnBuffActivate" or "sfx_HeimerTYellow_HeimerTurretShutdown_OnBuffDeactivate", 0.5)
        end
        if dormant then return end
    end
    if pet.charge >= 1 and not pet.chargeFx then
        pet.chargeFx = T.petVfx(pet, apex and "Heimerdinger_R_MegaTurret_Charge_Up" or "Heimerdinger_Q_Turret_Charge_Up", 999)
    end
    if pet.charge >= 1 and (pet.busy or 0) <= 0 then
        local best, bd = nil, T.lu(HD.T_BEAM_RANGE)
        for _, e in ipairs(T.enemiesNear(pet.pos, T.lu(HD.T_BEAM_RANGE))) do
            local d = e.Position:Distance(pet.pos)
            if not e.isGrid and T.validTarget(e) and d < bd then best, bd = e, d end
        end
        if best then HD.beam(T, pet, best, apex) end
    end
end

function HD.turret(T, ctx, apex)
    local p, player, r = HD.p(T), ctx.player, ctx.rank
    local pos = T.room():FindFreeTilePosition(ctx.point, 0)
    local pet
    if apex then
        T.vfx("Heimerdinger_R_MegaTurret_Spawn", { pos = pos })
        T.play("sfx_Heimerdinger_HeimerdingerSuperTurret_OnBuffActivate", 0.8)
        pet = T.pet({ model = "heimerdinger_turretblue", pos = pos, seconds = HD.A_SECONDS, ms = 0, fixed = true,
            range = HD.A_RANGE, impact = HD.A_IMPACT, lens = HD.A_LENS,
            anims = { idle = "heimerturret_mega_idle1", run = "heimerturret_mega_idle1", attacks = { "heimerturret_mega_attack1" },
                      death = "heimerturret_mega_death", spawn = "heimerturret_mega_spawn" },
            as = function() return HD.A_AS end,
            snd = function() return "sfx_HeimerTBlue_HeimerTBlueBasicAttack_OnCast" end,
            onHit = function(T, pet, e)
                pet.charge = math.min(1, pet.charge + HD.A_CHARGE_HIT)
                HD.bolt(T, pet, e, true)
            end,
            tick = function(T, pet) HD.turretTick(T, pet, true) end,
            onEnd = function(T, pet)
                T.vfx("Heimerdinger_R_MegaTurret_Die", { pos = pet.pos })
                T.play("sfx_Heimerdinger_HeimerdingerSuperTurret_OnBuffDeactivate", 0.6)
            end })
        pet.rRank = ctx.rRank
        T.petVfx(pet, "Heimerdinger_R_MegaTurret_Smoke", HD.A_SECONDS)
    else
        -- past the max, the oldest goes
        local live = {}
        for _, t in ipairs(p.turrets) do if not t.dying then live[#live + 1] = t end end
        if #live >= T.val(D.Q.dv.MaxTurrets, r) then T.petEnd(live[1]) end
        T.vfx("Heimerdinger_Q_Turret_Spawn", { pos = pos })
        T.play("sfx_HeimerTYellow_HeimerdingerQSpawnDestroyAudio_OnBuffActivate", 0.7)
        pet = T.pet({ model = "heimerdinger_turret", pos = pos, seconds = 99999, ms = 0, fixed = true,
            range = HD.T_RANGE, impact = HD.T_IMPACT, lens = HD.T_LENS,
            anims = { idle = "heimerturret_idle1", run = "heimerturret_idle1", attacks = { "heimerturret_attack1" },
                      death = "heimerturret_death", spawn = "heimerturret_spawn", dormant = "heimerturret_deactivate_idle" },
            as = function() return HD.T_AS end,
            snd = function(T, pet) return pet.n % 2 == 0 and "sfx_HeimerTYellow_HeimerTYellowBasicAttack2_OnCast" or "sfx_HeimerTYellow_HeimerTYellowBasicAttack_OnCast" end,
            onHit = function(T, pet, e) HD.bolt(T, pet, e, false) end,
            tick = function(T, pet) HD.turretTick(T, pet, false) end,
            onEnd = function(T, pet)
                T.play("sfx_HeimerTYellow_HeimerdingerQSpawnDestroyAudio_OnBuffDeactivate", 0.5)
                local q = HD.p(T)
                for i, t in ipairs(q.turrets) do if t == pet then table.remove(q.turrets, i); break end end
            end })
        p.turrets[#p.turrets + 1] = pet
        T.petVfx(pet, "Heimerdinger_Q_Turret_Yellow_Idle", 99999)
    end
    pet.rank, pet.charge = r, 0
    return pet
end

-- Micro-Rockets / Rocket Swarm: a fan of rockets that cross at the aim point; the first hits an enemy for the full
-- damage, the rest of its wave (and later waves) for less
function HD.rockets(T, ctx, up)
    local p, player, r, sp = HD.p(T), ctx.player, ctx.rank, ctx.sp
    local n = sp.dv.Rockets
    local side = Vector(-ctx.dir.Y, ctx.dir.X)
    local got = {}   -- hash -> rockets taken this cast
    local rr = ctx.rRank
    local function wave(w)
        T.play(up and "sfx_Heimerdinger_HeimerdingerWAttack2Ult_OnMissileLaunch" or "sfx_Heimerdinger_HeimerdingerWAttack2_OnMissileLaunch", 0.6)
        for i = 1, n do
            local off = (i - (n + 1) / 2) * HD.W_SPREAD
            local from = player.Position + side * T.lu(off)
            local d = ctx.point - from
            d = d:Length() > 1 and d:Normalized() or ctx.dir
            local c = { key = "W", sp = sp, rank = r, player = player, dir = d, hits = {} }
            T.launch(c, { from = from, dir = d, range = HD.W_RANGE, speed = HD.W_SPEED, width = up and HD.WR_WIDTH or HD.W_WIDTH, height = 60,
                vfx = up and "Heimerdinger_W_Mis_Ult" or "Heimerdinger_W_Mis",
                spec = { onHit = function(T, c2, e)
                    if not T.validTarget(e) then return end
                    local h = GetPtrHash(e)
                    got[h] = (got[h] or 0) + 1
                    local k, champ = got[h], T.isChampion(e)
                    local dmg
                    if up then
                        dmg = (k == 1 or not champ) and T.calc(D.R, "WUltDamage", rr)
                            or (T.val(D.R.dv.WUltExtraHitBaseDamage, rr) + 0.12 * T.ap()) * (k > 5 and 0.5 or 1)
                    else
                        dmg = k == 1 and T.calc(sp, "Damage", r) or T.calc(sp, champ and "ExtraHitDamage" or "ExtraHitDamageMinions", r)
                    end
                    T.damage(player, e, dmg, "magic")
                    T.vfx(up and "Heimerdinger_W_ULT_Tar" or "Heimerdinger_W_Tar", { follow = e, height = T.midHeight(e) })
                    T.play(up and "sfx_Heimerdinger_HeimerdingerWAttack2Ult_hit" or "sfx_Heimerdinger_HeimerdingerWAttack2_hit", 0.4)
                    if champ then HD.charge(T, e.Position, 0.2) end
                end } })
        end
    end
    wave(1)
    if up then
        for w = 2, HD.WR_WAVES do p.later[#p.later + 1] = { left = (w - 1) * T.frames(HD.WR_GAP), fn = function() wave(w) end } end
    end
end

-- CH-2 / CH-3X: a grenade to the point; slow in the area, stun in the middle; CH-3X discharges three times along
-- the cast direction and damages each enemy once
function HD.grenade(T, ctx, up)
    local player, r, sp = ctx.player, ctx.rank, ctx.sp
    local rr = ctx.rRank
    local outer, inner = up and 300 or 250, up and 150 or 100
    local hit = {}
    local function blast(pos, last)
        T.vfx(up and (last and "Heimerdinger_E_Explosion_Ult_End" or "Heimerdinger_E_Explosion_Ult") or "Heimerdinger_E_Explosion", { pos = pos })
        T.play(up and "sfx_Heimerdinger_HeimerdingerESpell_Ult_hit" or "sfx_Heimerdinger_HeimerdingerESpell_hit", 0.8)
        local champHit = false
        for _, e in ipairs(T.enemiesNear(pos, T.lu(outer))) do
            if not e.isGrid and T.validTarget(e) then
                local h = GetPtrHash(e)
                if not hit[h] then
                    hit[h] = true
                    T.damage(player, e, up and T.calc(D.R, "EUltDamage", rr) or T.calc(sp, "Damage", r), "magic")
                    T.vfx("Heimerdinger_E_Tar", { follow = e, height = T.midHeight(e) })
                end
                T.slow(e, sp.dv.SlowPercent, sp.dv.SlowDuration)
                if e.Position:Distance(pos) <= T.lu(inner) + (e.Size or 10) then T.stun(e, sp.dv.StunDuration) end
                if T.isChampion(e) then champHit = true end
            end
        end
        if champHit then HD.charge(T, pos, 1) end
    end
    local c = { key = "E", sp = sp, rank = r, player = player, dir = ctx.dir, hits = {} }
    local d = ctx.point - player.Position
    T.launch(c, { dir = d:Length() > 1 and d:Normalized() or ctx.dir, range = d:Length() / T.lu(1), speed = HD.E_SPEED, pierce = true, height = 80,
        vfx = up and "Heimerdinger_E_Mis_Ult" or "Heimerdinger_E_Mis", spec = {} }).onEnd = function(T, c2, pos)
        if not up then blast(pos, true); return end
        blast(pos, false)
        local p = HD.p(T)
        for k = 1, 2 do
            local at = pos + ctx.dir * T.lu(HD.EU_BOUNCE * k)
            if not T.room():IsPositionInRoom(at, 0) then break end
            p.later[#p.later + 1] = { left = k * T.frames(0.3), fn = function() blast(at, k == 2) end }
        end
    end
end

-- UPGRADE!!!: the next Q, W or E is the upgraded one and costs nothing
function HD.useUp(T, ctx)
    local p = HD.p(T)
    if not p.up then return false end
    p.up = false
    ctx.rRank = T.rank("R")
    T.vfxStop(p.upFx); p.upFx = nil
    T.state().s.R.recast = nil
    return true
end
function HD.cost(base) return function(T, rank) if HD.p(T).up then return 0 end return T.val(base, rank) end end

local kit = T.define("heimerdinger", {
    base = { hp = 558, hpLvl = 105, regen = 7, regenLvl = 0.55, ad = 56, adLvl = 2.7, armor = 19, armorLvl = 4.2, mr = 30, mrLvl = 1.3, ms = 340, range = 550, as = 0.658, asLvl = 0.0136, windupOffset = -0.1 },
    mana = { 385, 20, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "heimerdinger_base_idle1", run = "heimerdinger_base_run1", death = "heimerdinger_base_death", runSpeed = 521.5,   -- the run clip's own speed (feet) x skin scale
        spawn = "heimerdinger_base_respawn",   -- played in the recall arrival beam
        len = {
            heimerdinger_base_adjustbase = 0.37, heimerdinger_base_attack1 = 1.57, heimerdinger_base_attack2 = 1.57, heimerdinger_base_attackcrit = 1.83,
            heimerdinger_base_channel_intro_windup = 1.5, heimerdinger_base_channel_loop = 0.7, heimerdinger_base_channel_windup = 0.87, heimerdinger_base_death = 1.7,
            heimerdinger_base_idle1 = 1.37, heimerdinger_base_idle2 = 5.3, heimerdinger_base_idle4 = 5.87, heimerdinger_base_idlein1 = 1.2,
            heimerdinger_base_idlein2 = 2.13, heimerdinger_base_joke = 8.73, heimerdinger_base_joke2 = 5.33, heimerdinger_base_laugh = 1.7,
            heimerdinger_base_northadjust = 0.37, heimerdinger_base_recall = 8.7, heimerdinger_base_respawn = 1.97, heimerdinger_base_run1 = 0.83,
            heimerdinger_base_run_haste1 = 2.7, heimerdinger_base_run_swag = 0.83, heimerdinger_base_runin_haste1 = 1.7, heimerdinger_base_spell1 = 1.2,
            heimerdinger_base_spell2 = 1.17, heimerdinger_base_spell3 = 1.23, heimerdinger_base_taunt = 4.7, heimerdinger_dance_loop = 6.03,
            heimerdinger_dance_windup = 3.97, heimerdinger_spell4_in = 0.57, heimerdinger_spell4_loop = 0.8, heimerdinger_spell4_windown = 1.37,
        },
        impact = { heimerdinger_base_attack1 = 6.0234, heimerdinger_base_attack2 = 6.0234, heimerdinger_base_attackcrit = 14.105 },   -- castFrame
    },
    attack = {
        anims = { "heimerdinger_base_attack1", "heimerdinger_base_attack2" }, crit = "heimerdinger_base_attackcrit",
        snd = { "sfx_Heimerdinger_HeimerdingerBasicAttack", "sfx_Heimerdinger_HeimerdingerBasicAttack2" },
        missile = { vfx = "Heimerdinger_AA_mis", speed = 1500 },
        hit = "Heimerdinger_AA_Tar", critHit = "Heimerdinger_Crit_Tar",
    },
    greet = "vo_Heimerdinger_Move2DStandard",
    killVo = "vo_Heimerdinger_Laugh3DGeneral",
    -- Hextech Affinity: 20% move speed within 300 of his turrets (the tick)
    passive = {
        name = "Hextech Affinity",
        dv = { MovementSpeed = 0.2 },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- H-28G Evolution Turret: up to 3 stationary turrets (oldest goes), kits recharge; bolts, a charged beam, dormant
    -- 8 s after he's past DistanceToHeimer (HD.turret / HD.turretTick). Upgraded: the H-28Q Apex for 8 s.
    Q = {
        name = "H-28G Evolution Turret", spell = "HeimerdingerQ",
        kind = "custom",
        cd = 1, cost = HD.cost(20), cast = 0.25, anim = "heimerdinger_base_spell1", range = 350, radius = 75,
        charges = 3, chargeCd = "AmmoRechargeTime",
        vfx = { cast = "Heimerdinger_Q_Cas" },
        snd = { hit = false },
        vo = "vo_Heimerdinger_HeimerdingerQ_cast3D", voChance = 0.3,
        dv = { MaxTurrets = { 0, 3, 3, 3, 3, 3, 3 }, MaxKits = { 0, 3, 3, 3, 3, 3, 3 }, KitCost = { 0, 1, 1, 1, 1, 1, 1 }, DistanceToHeimer = { 0, 900, 900, 900, 900, 900, 900 }, BaseDamage = { 3, 7, 11, 15, 19, 23, 27 }, BaseDamageBeam = { 20, 40, 60, 80, 100, 120, 140 }, TurretAPRatio = 0.35, BeamAPRatio = 0.55, TurretHealthMod = 1, Effect5Amount = 900, AmmoRechargeTime = 20 },
        calc = {
            TurretHealth = function(T, v, c) return (T.byLevel(130, 640) + (T.breakpoints(0.05, 0.005, { { 10, 0.04, 0 } })) * T.ap()) * (v("TurretHealthMod")) end,
            KitCooldown = function(T, v, c) return (20) * (1) end,
            BeamCooldown = function(T, v, c) return (90) * (1) end,
            Damage = function(T, v, c) return v("BaseDamage") + v("TurretAPRatio") * T.ap() end,
            DamageBeam = function(T, v, c) return v("BaseDamageBeam") + v("BeamAPRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            if HD.useUp(T, ctx) then
                local st = T.state().s.Q
                st.charges = math.min(T.val(ctx.sp.charges, ctx.rank), (st.charges or 0) + 1)   -- the Apex uses no kit
                T.vfx("Heimerdinger_Q_Cas_Ult", { model = true })
                T.vo("vo_Heimerdinger_HeimerdingerQUlt_cast3D", 1)
                HD.turret(T, ctx, true)
            else
                HD.turret(T, ctx, false)
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hextech Micro-Rockets: 5 rockets crossing at the aim point (HD.rockets); upgraded: 4 waves (Rocket Swarm)
    W = {
        name = "Hextech Micro-Rockets", spell = "HeimerdingerW",
        kind = "custom",
        cd = { 11, 11, 10, 9, 8, 7, 7 }, cost = HD.cost({ 50, 60, 70, 80, 90, 90 }), cast = 0.25, anim = "heimerdinger_base_spell2", range = 1150, radius = 60,
        vfx = { cast = "Heimerdinger_W_Cas" },
        snd = { hit = false },
        vo = "vo_Heimerdinger_HeimerdingerW_cast3D", voChance = 0.3,
        dv = { Rockets = 5, BaseDamage = { 25, 50, 75, 100, 125, 150, 175 }, ExtraHitBaseDamage = { 5, 10, 15, 20, 25, 30, 35 }, TotalBaseDamage = { 45, 90, 135, 180, 225, 270, 315 }, InitialDamageAPRatio = 0.55, Effect1Amount = { 30, 60, 90, 120, 150, 180, 210 }, Effect2Amount = { 6, 12, 18, 24, 30, 36, 42 }, Effect3Amount = 25, Effect4Amount = 20, Effect5Amount = 30, Effect6Amount = { 54, 108, 162, 216, 270, 324, 378 }, Effect7Amount = 5 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + v("InitialDamageAPRatio") * T.ap() end,
            ExtraHitDamage = function(T, v, c) return v("ExtraHitBaseDamage") + 0.12 * T.ap() end,
            TotalDamage = function(T, v, c) return v("TotalBaseDamage") + 1.03 * T.ap() end,
            ExtraHitDamageMinions = function(T, v, c) return (c("ExtraHitDamage")) * (3) end,
        },
        fire = function(T, ctx)
            local up = HD.useUp(T, ctx)
            if up then
                T.vfx("Heimerdinger_W_Cas_Ult", { model = true })
                T.vo("vo_Heimerdinger_HeimerdingerWUlt_cast3D", 1)
            end
            HD.rockets(T, ctx, up)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- CH-2 Electron Storm Grenade: slow area, stun centre (HD.grenade); upgraded: CH-3X, three discharges
    E = {
        name = "CH-2 Electron Storm Grenade", spell = "HeimerdingerE",
        kind = "custom",
        cd = 11, cost = HD.cost(85), cast = 0.25, anim = "heimerdinger_base_spell3", range = 925, radius = 250,
        vfx = { cast = "Heimerdinger_E_Cas" },
        snd = { hit = false },
        vo = "vo_Heimerdinger_HeimerdingerE_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 20, 60, 100, 140, 180, 220, 260 }, SlowDuration = 2, SlowPercent = 0.35, StunDuration = 1.5 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 0.6 * T.ap() end,
        },
        fire = function(T, ctx)
            local up = HD.useUp(T, ctx)
            if up then
                T.vfx("Heimerdinger_E_Ult_Cas", { model = true })
                T.vo("vo_Heimerdinger_HeimerdingerEUlt_cast3D", 1)
            end
            HD.grenade(T, ctx, up)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- UPGRADE!!!: the next Q, W or E is upgraded and free; recast to cancel (a 3 s cooldown, the bin's static one)
    R = {
        name = "UPGRADE!!!", spell = "HeimerdingerR",
        kind = "self",
        cd = { 100, 100, 85, 70, 70, 70, 75 }, cost = { 100, 100, 100, 100, 100, 0 }, cast = 0.3812, anim = "heimerdinger_spell4_in",
        vfx = { cast = "Heimerdinger_R_Cast" },
        snd = { cast = "sfx_Heimerdinger_HeimerdingerR_OnBuffActivate", hit = false },
        vo = "vo_Heimerdinger_HeimerdingerR_cast3D", voChance = 1,
        dv = { QUltBaseDamage = { 60, 80, 100, 120, 140, 160, 180 }, QUltBaseDamageBeam = { 60, 100, 140, 180, 220, 260, 300 }, WUltBaseDamage = { 90, 135, 180, 225, 270, 315, 360 }, WUltExtraHitBaseDamage = { 19, 32, 45, 58, 71, 84, 97 }, WUltTotalBaseDamage = { 0, 503, 697.5, 892, 1086.5, 1281, 1475.5 }, EUltBaseDamage = { 0, 100, 200, 300, 400, 500, 600 }, WUltSecondaryAPRatio = { 0, 0.12, 0.12, 0.12, 0, 0, 0 }, WUltPrimaryAPRatio = { 0, 0.45, 0.45, 0.45, 0, 0, 0 }, WUltPrimaryBaseDamage = { 0, 135, 180, 225, 0, 0, 0 }, WUltSecondaryBaseDamage = { 0, 28, 39, 49, 0, 0, 0 }, Effect1Amount = { 0, 100, 140, 180, 0, 0, 0 }, Effect2Amount = { 0, 80, 80, 80, 0, 0, 0 }, Effect3Amount = { 0, 1.5, 1.5, 1.5, 0, 0, 0 }, Effect4Amount = { 0, 0.12, 0.12, 0.12, 0, 0, 0 }, Effect5Amount = { 0, 500, 690, 865, 0, 0, 0 }, Effect6Amount = { 0, 0.45, 0.45, 0.45, 0, 0, 0 }, Effect7Amount = { 0, 80, 100, 120, 0, 0, 0 }, Effect8Amount = { 0, 135, 180, 225, 0, 0, 0 }, Effect9Amount = { 0, 28, 39, 49, 0, 0, 0 }, Effect10Amount = { 0, 150, 250, 350, 0, 0, 0 } },
        calc = {
            QUltTurretHealth = function(T, v, c) return T.breakpoints(725, 0, { { 7, 25, 0 }, { 11, 50, 0 }, { 16, 150, 0 } }) + 0.5 * T.ap() end,
            QUltDamage = function(T, v, c) return v("QUltBaseDamage") + 0.35 * T.ap() end,
            QUltDamageBeam = function(T, v, c) return v("QUltBaseDamageBeam") + 0.7 * T.ap() end,
            WUltDamage = function(T, v, c) return v("WUltBaseDamage") + 0.45 * T.ap() end,
            WUltTotalDamage = function(T, v, c) return v("WUltTotalBaseDamage") + 1.83 * T.ap() end,
            EUltDamage = function(T, v, c) return v("EUltBaseDamage") + 0.6 * T.ap() end,
            RQTurretResists = function(T, v, c) return T.breakpoints(30, 0, { { 7, 5, 0 } }) end,
        },
        fire = function(T, ctx)
            local p = HD.p(T)
            p.up = true
            T.vfxStop(p.upFx)
            p.upFx = T.vfx("Heimerdinger_R_Antenna_Glow", { model = true, track = 9999 })
            T.state().s.R.recast = { left = T.frames(9999), text = "R" }
        end,
        recast = function(T, rc, player, aim)
            local p = HD.p(T)
            if not p.up then return false end
            p.up = false
            T.vfxStop(p.upFx); p.upFx = nil
            T.play("sfx_Heimerdinger_HeimerdingerR_OnBuffDeactivate", 0.6)
            T.state().s.R.cd = T.frames(3)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { turrets = {}, later = {}, up = false } end,
        tick = function(T, player)
            local p = HD.p(T)
            D.Q.range = p.up and 450 or 350   -- HeimerdingerQUlt's cast range
            local near = false
            for _, pet in ipairs(T.pets()) do
                if not pet.dying and pet.pos:Distance(player.Position) <= T.lu(HD.P_RADIUS) then near = true end
            end
            if near then T.buff("hextechaffinity", { ms = D.passive.dv.MovementSpeed, seconds = 0.1 }) end
            for i = #p.later, 1, -1 do
                local l = p.later[i]
                l.left = l.left - 1
                if l.left <= 0 then table.remove(p.later, i); l.fn() end
            end
        end,
        newRoom = function(T)
            local p = HD.p(T)
            p.turrets, p.later = {}, {}
            if p.up then p.upFx = T.vfx("Heimerdinger_R_Antenna_Glow", { model = true, track = 9999 }) end
        end,
    },
}) D = kit.def
