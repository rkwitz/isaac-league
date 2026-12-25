-- Azir. Numbers from ../reference/league/azir (scripts/champ_info.py azir), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local AZ = {}
AZ.W_RANGE = 525              -- the wiki: Arise!'s target range
AZ.STAB_WIDTH = 50            -- a stab's half width (no size in the bins; about the soldiers' 70-wide Q missile)
AZ.Q_WIDTH = 35               -- the soldiers' Q missile: 70 wide (Effect4Amount)
AZ.Q_PAST = 50                -- the wiki: the soldiers dash about 50 past the point
AZ.Q_SLOW = 1                 -- the wiki: 25% for 1 s
AZ.R_SPEED = 1000             -- AzirSoldierRMissile's speed
AZ.R_BEHIND, AZ.R_CHARGE = 175, 575   -- the wiki: the phalanx forms 175 behind him and charges 575
AZ.R_SPACING = 110            -- between soldiers in the wall (about a soldier's width; not in the bins)
AZ.DISC_RANGE, AZ.DISC_AS = 750, 0.833   -- the Sun Disc's own stats (AzirSunDisc: range, attack speed)
AZ.DISC_MIS_SPEED = 1200      -- a turret's shot (the Sun Disc's missile speed isn't in its bin)
AZ.SOLDIER_LENS = { azirsoldier_attack1 = 4.03, azirsoldier_attack2 = 4.03, azirsoldier_attack3 = 4.03, azirsoldier_dash2 = 1.5,
    azirsoldier_dash_exit = 1.1, azirsoldier_death = 0.87, azirsoldier_idle1 = 3.03, azirsoldier_spawn = 2.23, azirsoldier_spawn3 = 1.17 }
AZ.ULT_LENS = { azirultsoldier_attack1 = 1.1, azirultsoldier_dash = 2.83, azirultsoldier_dash_exit = 1.03, azirultsoldier_death1 = 1.33,
    azirultsoldier_idle1 = 1.33, azirultsoldier_spawn1 = 0.77 }

function AZ.p(T) return T.state().p end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end
local function act(pet, anim) pet.anim, pet.time, pet.flags = anim, 0, 2 end
local function face(pet, at)
    local d = at - pet.pos
    if d:Length() > 1 then pet.yaw = math.atan(d.X, d.Y) end
end

-- Sand Soldiers: untargetable, 10 s; they expire when he is more than 660 away
function AZ.soldiers(T)
    local out = {}
    for _, s in ipairs(AZ.p(T).sol) do if not s.dying and not s.gone then out[#out + 1] = s end end
    return out
end
function AZ.arise(T, ctx)
    local p, sp, player = AZ.p(T), ctx.sp, ctx.player
    local at = T.room():GetClampedPosition(T.clamp(player.Position, ctx.point or ctx.aim or player.Position, AZ.W_RANGE), 10)
    local s
    s = T.pet({ model = "azir_soldier", pos = at, seconds = sp.dv.SoldierDuration, fixed = true, range = 0,
        anims = { spawn = "azirsoldier_spawn3", idle = "azirsoldier_idle1", run = "azirsoldier_dash2", attacks = { "azirsoldier_idle1" },
                  death = "azirsoldier_death", dormant = "azirsoldier_idle1" },
        lens = AZ.SOLDIER_LENS,
        onEnd = function(T, pet)
            T.vfx("Azir_W_Soldier_Dissipate", { pos = pet.pos })
            T.play("sfx_Azir_AzirWSpawnSound_OnBuffDeactivate", 0.4)
        end })
    s.dormant = true
    face(s, at + (at - player.Position))
    T.petVfx(s, "Azir_W_SoldierGlowIdle", sp.dv.SoldierDuration)
    T.vfx("Azir_W_SpawnIn", { pos = at })
    T.vfx("Azir_W_Soldier_Cas", { model = true })
    T.play("sfx_Azir_AzirWSpawnSound_OnBuffCast", 0.6)
    p.sol[#p.sol + 1] = s
end
function AZ.soldierTick(T, player)
    local p = AZ.p(T)
    local far = T.lu(D.passive.dv.SoldierDeactivationRange)
    for i = #p.sol, 1, -1 do
        local s = p.sol[i]
        if s.gone or s.dying then table.remove(p.sol, i)
        else
            if not s.warned and s.left <= T.frames(1.5) then
                s.warned = true
                T.petVfx(s, "Azir_W_SoldierTimeout", 1.5)
            end
            if not s.dash and s.pos:Distance(player.Position) > far then T.petEnd(s) end
        end
    end
end

-- His attack: soldiers within stab range of the target stab instead (a 350 line through it); the first stab deals
-- TotalDamage to the target and SecondaryTargetDamageMod of it to the others in the line; more soldiers on the same
-- target deal SubsequentDamageMod%
function AZ.stabbers(T, t)
    local out = {}
    if not t or t.isGrid then return out end
    local reach = T.lu(D.passive.dv.SoldierStabRange)
    for _, s in ipairs(AZ.soldiers(T)) do
        if not s.dash and s.pos:Distance(t.Position) - (t.Size or 10) <= reach then out[#out + 1] = s end
    end
    return out
end
function AZ.stab(T, player, t, list)
    local sp, r = D.W, math.max(1, T.rank("W"))
    local dmg = T.calc(sp, "TotalDamage", r)
    local second = T.calc(sp, "SecondaryTargetDamageMod", r)
    local got = {}
    for i, s in ipairs(list) do
        face(s, t.Position)
        act(s, i % 2 == 1 and "azirsoldier_attack1" or "azirsoldier_attack2")
        T.play("sfx_Azir_AzirBasicAttackSoldier_cast" .. ((i - 1) % 3 + 1), 0.5)
        local d = t.Position - s.pos
        local dir = d:Length() > 1 and d:Normalized() or Vector(1, 0)
        local hits = T.inLine(s.pos, dir, T.lu(D.passive.dv.SoldierStabRange) + (t.Size or 10), T.lu(AZ.STAB_WIDTH))
        local primary = false
        for _, e in ipairs(hits) do if GetPtrHash(e) == GetPtrHash(t) then primary = true end end
        if not primary then hits[#hits + 1] = t end
        for _, e in ipairs(hits) do
            if not e.isGrid and T.validTarget(e) then
                local h = GetPtrHash(e)
                local mult = (h == GetPtrHash(t)) and 1 or second
                if got[h] then mult = mult * sp.dv.SubsequentDamageMod / 100 end
                got[h] = true
                T.damage(player, e, dmg * mult, "magic")
                T.vfx(h == GetPtrHash(t) and "Azir_W_SoldierBA1_Buffed_Tar" or "Azir_BA_tar", { follow = e, height = T.midHeight(e) })
            end
        end
    end
    T.play("sfx_Azir_AzirBasicAttackSoldier_OnHit", 0.6)
end

-- Conquering Sands: every soldier dashes to the point (keeping its place in the formation, within 200), hitting
-- what it passes once per cast; the first hit slows
function AZ.conquer(T, ctx)
    local sp, player = ctx.sp, ctx.player
    local list = AZ.soldiers(T)
    if #list == 0 then return end
    local aim = T.clamp(player.Position, ctx.point or ctx.aim or player.Position, sp.range)
    local cx, cy = 0, 0
    for _, s in ipairs(list) do cx, cy = cx + s.pos.X, cy + s.pos.Y end
    local centre = Vector(cx / #list, cy / #list)
    local hit = {}
    for _, s in ipairs(list) do
        local off = s.pos - centre
        local clump = T.lu(sp.dv.SoldierFormationClumpDistance)
        if off:Length() > clump then off = off:Normalized() * clump end
        local to = aim + off
        local d = to - s.pos
        if d:Length() > 1 then to = to + d:Normalized() * T.lu(AZ.Q_PAST) end
        to = T.room():GetClampedPosition(to, 10)
        s.dash = { to = to, speed = T.perFrame(sp.dv.SoldierDashSpeed), ctx = ctx, hit = hit,
                   fx = T.vfx("Azir_Q_Soldiers_Mis_White", { pos = s.pos, dir = d:Length() > 1 and d:Normalized() or ctx.dir, height = 0, track = 2 }) }
        face(s, to)
        s.left = s.left + T.frames(1)   -- the move doesn't eat into its 10 s
        s.dormant = true
        s.anim, s.time, s.flags = "azirsoldier_dash2", 0, 0
    end
    T.play("sfx_AzirSoldier_AzirSoldierMissile_OnMissileLaunch", 0.6)
end
function AZ.dashTick(T, player)
    for _, s in ipairs(AZ.soldiers(T)) do
        local m = s.dash
        if m then
            local d = m.to - s.pos
            local len = d:Length()
            local step = math.min(len, m.speed)
            local dir = len > 0.01 and d * (1 / len) or Vector(1, 0)
            for _, e in ipairs(T.inLine(s.pos, dir, step + 20, T.lu(AZ.Q_WIDTH))) do
                if not e.isGrid and T.validTarget(e) and not m.hit[GetPtrHash(e)] then
                    local first = next(m.hit) == nil
                    m.hit[GetPtrHash(e)] = true
                    T.hit(m.ctx, e)
                    if first then T.slow(e, -D.Q.dv.SlowAmount, AZ.Q_SLOW) end
                    T.vfx("Azir_Q_Tar", { follow = e, height = T.midHeight(e) })
                    T.play(T.isChampion(e) and "sfx_Azir_AzirSoldierMissile_hit_champ" or "sfx_Azir_AzirSoldierMissile_hit_minion", 0.5)
                end
            end
            s.pos = s.pos + dir * step
            T.moveVfx(m.fx, s.pos, dir)
            if len <= m.speed then
                T.vfxStop(m.fx)
                s.dash = nil
                act(s, "azirsoldier_dash_exit")
                T.vfx("Azir_Q_End", { pos = s.pos })
            end
        end
    end
end

-- Shifting Sands: a shield, then a dash to the soldier nearest the cursor, hitting what he passes; the first
-- champion (Isaac's bosses) stops him and gives back a soldier charge
function AZ.shifting(T, ctx)
    local sp, player = ctx.sp, ctx.player
    local aim = ctx.point or ctx.aim or player.Position
    local best, bd = nil, math.huge
    for _, s in ipairs(AZ.soldiers(T)) do
        local d = s.pos:Distance(aim)
        if d < bd and s.pos:Distance(player.Position) <= T.lu(sp.dv.CastRange) then best, bd = s, d end
    end
    if not best then return end
    T.shield(T.calc(sp, "TotalShield", ctx.rank), sp.dv.ShieldDuration)
    T.vfx("Azir_E_Shield", { model = true, track = sp.dv.ShieldDuration })
    T.vfx("Azir_E_SelfDustTrail", { model = true, track = 0.6 })
    T.play("sfx_Azir_AzirEShield_OnBuffActivate", 0.6)
    T.play("sfx_Azir_AzirE_missilelaunch", 0.6)
    T.play("sfx_Azir_AzirE_missilelaunch_soldier", 0.4)
    local to = best.pos
    local p = AZ.p(T)
    p.e = { ctx = ctx, hit = {} }
    T.dash(ctx, to, sp.dv.DashSpeed, { onEnd = function() p.e = nil end })
end
function AZ.eTick(T, player)
    local p = AZ.p(T)
    local e0 = p.e
    if not e0 then return end
    if not T.dashing() then p.e = nil; return end
    for _, e in ipairs(T.enemiesNear(player.Position, player.Size + 30)) do
        local h = GetPtrHash(e)
        if not e.isGrid and T.validTarget(e) and not e0.hit[h] then
            e0.hit[h] = true
            T.hit(e0.ctx, e)
            T.vfx("Azir_E_hit_child", { follow = e, height = T.midHeight(e) })
            if T.isChampion(e) then
                T.play("sfx_Azir_AzirEKnockup_OnBuffCast", 0.6)
                local st = T.state().s.W
                if st.charges then st.charges = math.min(2, st.charges + 1) end
                local ds = T.state().dash
                if ds then ds.left = 0 end   -- the dash ends here (its own end restores his collision)
                p.e = nil
                return
            end
        end
    end
end

-- Emperor's Divide: a wall of soldiers forms behind him and charges 575 ahead, knocking enemies along with it and
-- dealing TotalDamage once; it then stands as terrain for 5 s
function AZ.divide(T, ctx)
    local p, sp, player = AZ.p(T), ctx.sp, ctx.player
    AZ.wallEnd(T)
    local dir = ctx.dir
    local side = Vector(-dir.Y, dir.X)
    local n = T.val(sp.dv.NumberOfSoldiers, ctx.rank)
    local start = player.Position - dir * T.lu(AZ.R_BEHIND)
    local w = { dir = dir, side = side, half = (n - 1) * T.lu(AZ.R_SPACING) / 2 + 20, centre = start, travel = T.lu(AZ.R_BEHIND + AZ.R_CHARGE),
                speed = T.perFrame(AZ.R_SPEED), pets = {}, hit = {}, ctx = ctx, stand = nil }
    for i = 1, n do
        local off = (i - (n + 1) / 2) * T.lu(AZ.R_SPACING)
        local s = T.pet({ model = "azir_ultsoldier", pos = start + side * off, seconds = 60, fixed = true, range = 0,
            anims = { spawn = "azirultsoldier_spawn1", idle = "azirultsoldier_idle1", run = "azirultsoldier_dash", attacks = { "azirultsoldier_idle1" },
                      death = "azirultsoldier_death1", dormant = "azirultsoldier_dash" },
            lens = AZ.ULT_LENS,
            onEnd = function(T, pet) T.vfx("Azir_R_Soldier_Dissipate", { pos = pet.pos }) end })
        s.dormant, s.yaw, s.off = true, math.atan(dir.X, dir.Y), off
        T.petVfx(s, "Azir_R_SoldierCape", 8)
        w.pets[#w.pets + 1] = s
    end
    T.vfx("Azir_R_Buff", { model = true })
    T.play("sfx_Azir_AzirRSpawnSound_OnBuffCast", 0.7)
    T.play("sfx_Azir_AzirRSpawnSound_OnBuffActivate", 0.5)
    p.wall = w
end
function AZ.wallTick(T, player)
    local p = AZ.p(T)
    local w = p.wall
    if not w then return end
    if w.travel > 0 then
        local step = math.min(w.speed, w.travel)
        w.travel = w.travel - step
        w.centre = w.centre + w.dir * step
        for _, s in ipairs(w.pets) do s.pos = w.centre + w.side * s.off end
        for _, e in ipairs(T.enemiesNear(w.centre, w.half + 80)) do
            if not e.isGrid and T.validTarget(e) then
                local rel = e.Position - w.centre
                local along, ahead = rel:Dot(w.side), rel:Dot(w.dir)
                if math.abs(along) <= w.half + (e.Size or 10) and ahead > -T.lu(60) and ahead < T.lu(60) + (e.Size or 10) then
                    local h = GetPtrHash(e)
                    if not w.hit[h] then
                        w.hit[h] = true
                        T.hit(w.ctx, e)
                        T.vfx("Azirbase_R_Tar_BV2", { follow = e, height = T.midHeight(e) })
                        T.play("sfx_Azir_AzirRBump_OnBuffCast", 0.5)
                    end
                    if not e:IsBoss() then   -- carried before the wall (Isaac's bosses only take the hit)
                        e.Position = T.room():GetClampedPosition(w.centre + w.side * along + w.dir * (T.lu(60) + (e.Size or 10)), e.Size or 10)
                        e.Velocity = w.dir * step
                    end
                end
            end
        end
        if w.travel <= 0 then
            w.stand = T.frames(D.R.dv.WallDuration)
            for _, s in ipairs(w.pets) do s.dormant = false; act(s, "azirultsoldier_idle1") end
        end
        return
    end
    -- standing: terrain for enemies (they're held on their own side of it)
    w.stand = w.stand - 1
    for _, e in ipairs(T.enemiesNear(w.centre, w.half + 60)) do
        if not e.isGrid then
            local rel = e.Position - w.centre
            local along, ahead = rel:Dot(w.side), rel:Dot(w.dir)
            local r = (e.Size or 10) + T.lu(30)
            if math.abs(along) <= w.half and math.abs(ahead) < r then
                e.Position = w.centre + w.side * along + w.dir * (ahead >= 0 and r or -r)
            end
        end
    end
    if w.stand <= 0 then AZ.wallEnd(T) end
end
function AZ.wallEnd(T)
    local p = AZ.p(T)
    local w = p.wall
    if not w then return end
    p.wall = nil
    for _, s in ipairs(w.pets) do T.petEnd(s) end
    T.play("sfx_Azir_AzirRSpawnSound_OnBuffDeactivate", 0.5)
end

-- Shurima's Legacy: Isaac has no turret rubble, so the Sun Disc rises by itself in the first room with enemies he
-- enters once its 90 s cooldown is up. It assembles for 5 s, then shoots like a turret for TowerDamage until it
-- disintegrates TowerDisintegrationTime later
function AZ.disc(T, player)
    local p, sp = AZ.p(T), D.passive
    local at = T.room():FindFreeTilePosition(T.room():GetCenterPos(), 0)
    local life = 5 + sp.dv.TowerDisintegrationTime
    local disc
    disc = T.pet({ model = "azir_sundisc", pos = at, seconds = life, fixed = true, range = AZ.DISC_RANGE, impact = 4.95 / 30,
        anims = { spawn = "azirsundisc_spawn", idle = "azirsundisc_idle1", run = "azirsundisc_idle1", attacks = { "azirsundisc_attack1", "azirsundisc_attack2" },
                  death = "azirsundisc_death" },
        lens = { azirsundisc_attack1 = 1.33, azirsundisc_attack2 = 1.33, azirsundisc_death = 3.7, azirsundisc_idle1 = 2, azirsundisc_spawn = 5 },
        as = function() return AZ.DISC_AS end,
        onHit = function(T, pet, e)
            T.launch({ player = player, rank = 0, sp = {}, key = "P" }, { from = pet.pos, target = e, speed = AZ.DISC_MIS_SPEED,
                vfx = "Azir_P_Turret_mis", height = 120,
                onArrive = function(T, c, t)
                    T.damage(player, t, T.calc(sp, "TowerDamage", 1), "magic")
                    T.vfx("Azir_P_Turret_tar", { follow = t, height = T.midHeight(t) })
                end })
        end,
        onEnd = function(T, pet)
            T.vfx("Azir_P_Sundisc_Death", { pos = pet.pos })
            T.play("sfx_Azir_AzirObeliskSound_OnBuffDeactivate", 0.5)
        end })
    T.petVfx(disc, "Azir_P_SunDisc_SpawnIn", 5)
    T.petVfx(disc, "Azir_P_SundDisc_Idle", life)
    T.vfx("Azir_P_ActivateBeam", { pos = at })
    T.play("sfx_Azir_AzirObeliskSound_OnBuffCast", 0.6)
    T.vo("vo_Azir_AzirObeliskVOAlly_OnBuffCast", 0.8)
    p.discCd = T.frames(90)   -- AzirPassive's cooldownTime
end
function AZ.discTick(T, player)
    local p = AZ.p(T)
    if p.discCd > 0 then p.discCd = p.discCd - 1 end
    if p.roomCheck then
        p.roomCheck = p.roomCheck - 1
        if p.roomCheck <= 0 then
            p.roomCheck = nil
            if p.discCd <= 0 and not T.room():IsClear() then AZ.disc(T, player) end
        end
    end
end

local kit = T.define("azir", {
    base = { hp = 575, hpLvl = 108, regen = 7, regenLvl = 0.75, ad = 56, adLvl = 3.5, armor = 25, armorLvl = 5, mr = 30, mrLvl = 1.3, ms = 330, range = 550, as = 0.625, asLvl = 0.05, windupOffset = -0.15 },
    mana = { 320, 50, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "azir_idle1", run = "azir_run_in", death = "azir_death", runSpeed = 413,   -- the run clip's own speed (feet) x skin scale
        spawn = "azir_respawn",   -- played in the recall arrival beam
        len = {
            azir_attack1 = 2.33, azir_attack2 = 2.33, azir_attack_command = 2, azir_attack_command_turnleft = 0.87,
            azir_attack_command_turnright = 0.87, azir_buffbones = 0.03, azir_channel = 4, azir_channel_windup = 4,
            azir_dance_loop = 1.03, azir_dance_windup = 2.57, azir_death = 6.2, azir_ga_death = 6.13,
            azir_idle1 = 3.97, azir_idle2 = 4, azir_idle3 = 5.5, azir_idle4 = 7.97,
            azir_idle_in1 = 5.97, azir_idle_in3 = 5.67, azir_joke = 5.7, azir_knockedup_leadin = 0.37,
            azir_knockedup_loop = 1.03, azir_laugh = 4, azir_recall_leadin = 2, azir_recall_leadout = 1.93,
            azir_recall_loop = 2.03, azir_recall_winddown = 7.53, azir_respawn = 10.53, azir_run = 2.17,
            azir_run_haste = 1.7, azir_run_in = 2.57, azir_run_slow = 2.17, azir_run_slow_in = 2.57,
            azir_run_variant = 4.3, azir_spell2 = 0.83, azir_spell3_dash = 2.03, azir_spell3_dash_exit = 5.7,
            azir_spell3_dash_loop = 0.07, azir_spell4 = 0.93, azir_spellp = 1.13, azir_taunt = 8.03,
            azir_turn0 = 1.03, azir_turn180 = 1.03, azir_turn90 = 1.03, azir_turnneg180 = 1.03,
            azir_turnneg90 = 1.03,
        },
        impact = { azir_attack1 = 6, azir_attack2 = 7.5 },   -- castFrame
    },
    attack = {
        anims = { "azir_attack1", "azir_attack2" }, crit = "azir_attack1",
        snd = { "sfx_Azir_AzirBasicAttack", "sfx_Azir_AzirBasicAttack2" },
        hit = "Azir_BA_tar",
        missile = { vfx = "Azir_BA_Beam", speed = 2600 },   -- AzirBasicAttack missileSpeed
    },
    greet = "vo_Azir_FirstEncounter3DGeneral",
    killVo = "vo_Azir_Kill3DGeneral",
    -- Shurima's Legacy: the Sun Disc, a turret of his own (AZ.disc). Its armor and magic resist have nothing to
    -- stop in Isaac: pets aren't hit
    passive = {
        name = "Shurima's Legacy",
        dv = { TowerDisintegrationTime = 45, SoldierStabRange = 350, SoldierDeactivationRange = 660, APRatio = 0.4 },
        calc = {
            TowerDamage = function(T, v, c) return T.breakpoints(230, 0, { { 7, 15, 0 } }) + v("APRatio") * T.ap() end,
            BonusResists = function(T, v, c) return T.breakpoints(30, 0, { { 7, 5, 0 } }) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Conquering Sands: every soldier dashes to the point (AZ.conquer, AZ.dashTick)
    Q = {
        name = "Conquering Sands", spell = "AzirQWrapper",
        indicatorFrom = function(T)   -- a line from every soldier
            local out = {}
            for _, s in ipairs(AZ.soldiers(T)) do out[#out + 1] = s.pos end
            return out
        end,
        kind = "circle",
        cd = { 14, 14, 12, 10, 8, 6, 6 }, cost = { 70, 80, 90, 100, 110, 110 }, cast = 0.25, anim = "azir_attack_command", range = 720, radius = 100,
        snd = { cast = "sfx_Azir_AzirQ_OnCast", hit = false },
        vo = "vo_Azir_AzirQ_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 55, 75, 95, 115, 135, 155, 175 }, SlowAmount = -0.25, SpearLength = 325, APRatio = { 0.3, 0.35, 0.4, 0.45, 0.5, 0.55, 0.6 }, SoldierDashSpeed = 1600, SoldierFormationClumpDistance = 200, Effect4Amount = 70, Effect5Amount = 1600, Effect6Amount = 200 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        canCast = function(T, ctx) return #AZ.soldiers(T) > 0 end,
        fire = function(T, ctx) AZ.conquer(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Arise!: a Sand Soldier at the point; two charges. His attacks near one become its stabs (hooks.launchAuto)
    W = {
        name = "Arise!", spell = "AzirW",
        kind = "circle",
        cd = 1.5, cost = { 40, 35, 30, 25, 20, 20 }, cast = 0.25, anim = "azir_spell2", range = 525, radius = 60,
        charges = 2, chargeCd = "AmmoRechargeTime",
        snd = { hit = false },
        vo = "vo_Azir_AzirW_cast3D", voChance = 0.3,
        dv = { APRatio = { 0.275, 0.35, 0.425, 0.5, 0.575, 0.65, 0.725 }, BaseDamage = { 35, 50, 65, 80, 95, 110, 125 }, OnHitMultiplier = 0.67, SoldierDuration = 10, SubsequentDamageMod = 25, InputBufferProtection = 0.5, Effect1Amount = 10, Effect6Amount = 3, Effect8Amount = 5, Effect9Amount = 25, Effect10Amount = 0.5, AmmoRechargeTime = { 12, 12, 10.5, 9, 7.5, 6, 5 } },
        calc = {
            SecondaryTargetDamageMod = function(T, v, c) return T.breakpoints(0.2, 0, { { 9, 0.08, 0 }, { 19, 0, 0 } }) end,
            TotalDamage = function(T, v, c) return v("BaseDamage") + T.breakpoints(0, 0, { { 10, 8, 0 } }) + v("APRatio") * T.ap() end,
            AmmoRechargeTime = function(T, v, c) return v("AmmoRechargeTime") end,
            MaxAmmo = function(T, v, c) return 2 end,
        },
        pct = { SecondaryTargetDamageMod = true },
        fire = function(T, ctx) AZ.arise(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Shifting Sands: shield and dash to a soldier (AZ.shifting, AZ.eTick)
    E = {
        name = "Shifting Sands", spell = "AzirEWrapper",
        kind = "custom",
        cd = { 22, 22, 20.5, 19, 17.5, 16, 16 }, cost = 60, anim = "azir_spell3_dash", range = 1100,
        snd = { cast = "sfx_Azir_AzirE_OnBuffCast", hit = false },
        vo = "vo_Azir_AzirE_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 30, 70, 110, 150, 190, 230, 270 }, DamageRatio = 0.6, BaseShield = { 30, 70, 110, 150, 190, 230, 270 }, ShieldAPRatio = 0.6, DashSpeed = 1700, ShieldDuration = 1.5, CastRange = 1100, Effect1Amount = 1700, Effect5Amount = { 0, 0.3, 0.5, 0.7, 0.9, 1.1, 1.3 }, Effect6Amount = 1.5, Effect7Amount = 1100, Effect9Amount = 5, Effect10Amount = 25 },
        calc = {
            TotalShield = function(T, v, c) return v("BaseShield") + v("ShieldAPRatio") * T.ap() end,
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("DamageRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        canCast = function(T, ctx)
            for _, s in ipairs(AZ.soldiers(T)) do if s.pos:Distance(ctx.player.Position) <= T.lu(ctx.sp.dv.CastRange) then return true end end
            return false
        end,
        fire = function(T, ctx) AZ.shifting(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Emperor's Divide: a charging wall of soldiers that stays as terrain (AZ.divide, AZ.wallTick)
    R = {
        name = "Emperor's Divide", spell = "AzirR",
        kind = "line",
        cd = { 120, 120, 105, 90, 90, 90, 90 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.5, anim = "azir_spell4", range = 575, width = 300,
        snd = { hit = false },
        vo = "vo_Azir_AzirR_cast3D", voChance = 0.8,
        dv = { BaseDamage = { 0, 200, 400, 600, 800, 1000, 1200 }, WallDuration = 5, NumberOfSoldiers = { 5, 6, 7, 8, 9, 10, 11 }, Effect1Amount = { 200, 200, 400, 600, 0, 0, 0 }, Effect3Amount = { 6, 6, 7, 8, 0, 0, 0 }, Effect4Amount = 5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.75 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        fire = function(T, ctx) AZ.divide(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { sol = {}, discCd = 0, roomCheck = 2 } end,
        attackAnim = function(T, n, player, t)
            if #AZ.stabbers(T, t) > 0 then return "azir_attack_command", "sfx_Azir_AzirBasicAttackSoldier" end
        end,
        launchAuto = function(T, player, sw)
            local list = AZ.stabbers(T, sw.target)
            if #list > 0 then AZ.stab(T, player, sw.target, list); return end
            T.playKnown(sw.snd .. "_OnMissileLaunch", 0.8)
            T.launch({ player = player, rank = 0, sp = {}, key = "A" }, { target = sw.target, speed = D.attack.missile.speed,
                vfx = D.attack.missile.vfx, height = 70,
                onArrive = function(_, _, t)
                    T.playKnown(sw.snd .. "_OnHit", 0.9)
                    T.autoLands(player, t, false, sw)
                end })
        end,
        tick = function(T, player)
            AZ.soldierTick(T, player)
            AZ.dashTick(T, player)
            AZ.eTick(T, player)
            AZ.wallTick(T, player)
            AZ.discTick(T, player)
        end,
        newRoom = function(T)
            local p = AZ.p(T)
            p.sol, p.wall, p.e = {}, nil, nil
            p.roomCheck = 2
        end,
    },
}) D = kit.def
