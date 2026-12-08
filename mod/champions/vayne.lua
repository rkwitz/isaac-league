-- Vayne. Numbers from ../reference/league/vayne (scripts/champ_info.py vayne), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local VY = {}
VY.TUMBLE, VY.TUMBLE_SPEED = 300, 830   -- wiki: Tumble range 300, speed 500 + her move speed (330 base)
VY.NH_LINGER = 2                        -- wiki: Night Hunter lasts 2 s after losing the enemy
VY.CONDEMN_SPEED = 1900                 -- guess: the 475 shove takes a quarter second
VY.EMPOWER_SECONDS = 3

function VY.ult(T) return T.hasBuff("R") end

-- Silver Bolts: a stack per attack or Condemn on one enemy (3.5 s, a new target starts over); the third deals
-- max(DamageFloor, MaxHealthRatio of max health) true damage, at most DamageVsMonsters against non-champions
function VY.bolt(T, player, e)
    local r = T.rank("W")
    if r <= 0 or e.isGrid or not T.validTarget(e) then return end
    local p = T.state().p
    local b = p.bolts
    if not b or b.e ~= e then
        if b then T.vfxStop(b.fx) end
        b = { e = e, n = 0 }
        p.bolts = b
    end
    b.n = b.n + 1
    b.left = T.frames(D.W.dv.DebuffDuration)
    T.vfxStop(b.fx); b.fx = nil
    if b.n >= 3 then
        p.bolts = nil
        local _, mx = T.leagueHp(e)
        local amt = math.max(T.val(D.W.dv.DamageFloor, r), T.val(D.W.dv.MaxHealthRatio, r) * mx)
        if not T.isChampion(e) then amt = math.min(amt, T.val(D.W.dv.DamageVsMonsters, r)) end
        T.damage(player, e, amt, "true")
        T.vfx("Vayne_W_tar", { follow = e, height = T.midHeight(e) })
        T.play("sfx_Vayne_VayneSilveredBolts_hit", 0.9)
        return
    end
    b.fx = T.vfx(b.n == 1 and "Vayne_W_Ring1" or "Vayne_W_Ring2", { follow = e, height = T.midHeight(e), track = D.W.dv.DebuffDuration })
    T.play("sfx_Vayne_VayneSilveredBolts_OnBuffActivate", 0.5)
end

-- Final Hour's Tumble stealth: enemies lose her until it ends or she attacks or casts
function VY.unstealth(T)
    local p = T.state().p
    if (p.stealth or 0) <= 0 then return end
    p.stealth = 0
    T.vfxStop(p.stealthFx); p.stealthFx = nil
    T.play("sfx_Vayne_VayneTumbleFade_OnBuffDeactivate", 0.6)
end

local kit = T.define("vayne", {
    base = { hp = 580, hpLvl = 98, regen = 5.5, regenLvl = 0.4, ad = 60, adLvl = 2.35, armor = 23, armorLvl = 4.6, mr = 33, mrLvl = 1.1, ms = 330, range = 550, as = 0.658, asLvl = 0.028, windupOffset = -0.1246 },
    mana = { 232, 35, 1.4, 0.08 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "vayne_idle1", run = "vayne_run", death = "vayne_death", runSpeed = 327.2,   -- the run clip's own speed (feet) x skin scale
        len = {
            vayne_attack1 = 1.03, vayne_attack2 = 1.03, vayne_channel = 1.03, vayne_channel_windup = 1.03,
            vayne_crit = 1.03, vayne_dance = 8.07, vayne_death = 5.2, vayne_idle1 = 3.37,
            vayne_idle2 = 4.7, vayne_idle3 = 6.7, vayne_idle4 = 4.53, vayne_joke = 4.03,
            vayne_laugh = 4.37, vayne_run = 2.03, vayne_spell1 = 0.77, vayne_spell3 = 1.03,
            vayne_taunt = 4.63, vayne_tumble_attack1 = 1.03, vayne_tumble_idle1 = 3.37, vayne_tumble_run = 1.03,
            vayne_tumbleult_attack1 = 1.03, vayne_tumbleult_idle = 3.37, vayne_tumbleult_run = 1.03, vayne_ult_attack1 = 1.03,
            vayne_ult_idle1 = 3.37, vayne_ult_run = 1.03,
        },
        impact = { vayne_attack1 = 8, vayne_attack2 = 8, vayne_crit = 8, vayne_ult_attack1 = 8, vayne_tumble_attack1 = 8, vayne_tumbleult_attack1 = 8 },   -- castFrame
    },
    attack = {
        anims = { "vayne_attack1", "vayne_attack2" }, crit = "vayne_crit",
        snd = { "sfx_Vayne_VayneBasicAttack", "sfx_Vayne_VayneBasicAttack2" },
        missile = { vfx = "Vayne_BA_mis", speed = 2000 },
        hit = "Vayne_BA_tar", critHit = "Vayne_BA_crit_tar",
    },
    greet = "vo_Vayne_Move2DStandard",
    killVo = "vo_Vayne_Laugh3DGeneral",
    -- Night Hunter: +30 move speed (90 in Final Hour) while moving toward an enemy within 2000, for 2 s after.
    -- League counts only champions; here any enemy does, or it would only work against bosses.
    passive = {
        name = "Night Hunter",
        dv = { MovementSpeed = 30, Range = 2000 },
        ready = function(T) return (T.state().p.nh or 0) > 0 end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Tumble: rolls 300 toward the cursor (resets the attack); the next attack within 3 s deals ADRatioBonus more.
    -- In Final Hour its cooldown is TumbleCDReduction% shorter and she turns invisible for 1 s.
    Q = {
        name = "Tumble", spell = "VayneTumble",
        kind = "custom",
        cd = { 6, 6, 5, 4, 3, 2, 2 }, cost = 30, cast = 0, anim = "vayne_spell1", range = 300,
        vfx = { cast = "Vayne_Q_cas" },
        dv = { TotalADRatio = { 0.65, 0.75, 0.85, 0.95, 1.05, 1.15, 1.25 }, Duration = 3, APRatio = 0.5 },
        calc = {
            ADRatioBonus = function(T, v, c) return v("TotalADRatio") * T.totalAd() + v("APRatio") * T.ap() end,
        },
        empower = { dmg = { calc = "ADRatioBonus", type = "physical" }, seconds = VY.EMPOWER_SECONDS, vfx = { hit = "Vayne_Q_tar" }, snd = { hit = false } },
        vo = "vo_Vayne_VayneTumble_cast3D",
        fire = function(T, ctx)
            local player = ctx.player
            local to = T.room():GetClampedPosition(player.Position + ctx.dir * T.lu(VY.TUMBLE), 20)
            T.dash(ctx, to, VY.TUMBLE_SPEED)
            T.vfx("Vayne_Q_buf", { model = true, track = VY.EMPOWER_SECONDS })
            if VY.ult(T) then
                local p = T.state().p
                p.stealth = T.frames(D.R.dv.TumbleStealthDuration)
                p.stealthFx = T.vfx("Vayne_R_cas_invisible", { model = true, track = D.R.dv.TumbleStealthDuration })
                T.vfx("Vayne_R_cas_invisible02", { model = true })
                T.play("sfx_Vayne_VayneTumbleFade_OnBuffActivate", 0.7)
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Silver Bolts: passive only (see VY.bolt)
    W = {
        name = "Silver Bolts", spell = "VayneSilveredBolts",
        kind = "self",
        cd = 0,
        dv = { MaxHealthRatio = { 0.025, 0.04, 0.055, 0.07, 0.085, 0.1, 0.115 }, DamageFloor = { 25, 40, 55, 70, 85, 100, 115 }, DamageVsMonsters = { 125, 140, 155, 170, 185, 200, 215 }, DebuffDuration = 3.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("MaxHealthRatio") end,
        },
        pct = { TotalDamage = true },
        canCast = function() return false end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Condemn: a bolt (2200) at an enemy near the cursor (550): TotalDamage, shoved 475 away; a wall stops it for
    -- EmpoweredDamageTT more and a 1.5 s stun. Bosses aren't shoved.
    E = {
        name = "Condemn", spell = "VayneCondemn",
        kind = "target",
        cd = { 22, 20, 18, 16, 14, 12, 12 }, cost = 90, cast = 0.25, anim = "vayne_spell3", range = 550, speed = 2200,
        vfx = { mis = "Vayne_E_mis", hit = "Vayne_E_tar" },
        dv = { Damage = { 15, 50, 85, 120, 155, 190, 225 }, StunDamage = 1.5, StunDuration = 1.5, KnockbackDistance = 475 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + 0.5 * T.bonusAd() end,
            EmpoweredDamageTT = function(T, v, c) return (c("TotalDamage")) * (v("StunDamage")) end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        snd = { mis = "sfx_Vayne_VayneCondemnMissile_OnMissileLaunch", hit = "sfx_Vayne_VayneCondemnMissile_OnHit" },
        vo = "vo_Vayne_VayneCondemn_cast3D",
        fire = function(T, ctx)
            local player, sp = ctx.player, ctx.sp
            if not T.validTarget(ctx.target) then return end
            ctx.hits = {}
            local dir = ctx.dir
            T.launch(ctx, { target = ctx.target, speed = sp.speed, vfx = "Vayne_E_mis", height = 70,
                onArrive = function(T, c, e)
                    T.hit(c, e, 1)
                    VY.bolt(T, player, e)
                    if T.validTarget(e) and not e:IsBoss() then
                        T.state().p.condemn = { e = e, dir = dir, left = T.lu(sp.dv.KnockbackDistance), rank = c.rank, ctx = c }
                    end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Final Hour: BonusAttackDamage for BaseDuration; a champion (boss) she damaged in the last 3 s dying adds 4 s,
    -- up to the full duration. Night Hunter gives 90; Tumble's cooldown drops and it turns her invisible.
    R = {
        name = "Final Hour", spell = "VayneInquisition",
        kind = "self",
        cd = { 100, 100, 85, 70, 70, 70, 70 }, cost = 80, cast = 0.4043,
        dv = { BonusAttackDamage = { 20, 35, 50, 65, 80, 95, 110 }, BaseDuration = { 6, 8, 10, 12, 14, 16, 18 }, TumbleStealthDuration = 1, MovementSpeed = 90, DurationToAdd = 4, DamagedMarkerDuration = 3, TumbleCDReduction = { 20, 30, 40, 50, 60, 70, 80 } },
        snd = { hit = false },
        vo = "vo_Vayne_VayneInquisition_cast3D",
        fire = function(T, ctx)
            local r = ctx.rank
            local sec = T.val(ctx.sp.dv.BaseDuration, r)
            local p = T.state().p
            for _, f in ipairs(p.rFx or {}) do T.vfxStop(f) end
            p.rFx = {
                T.vfx("Vayne_R_buf_chst", { model = true, track = 1e6 }),
                T.vfx("Vayne_R_buf_cntr", { model = true, track = 1e6 }),
                T.vfx("Vayne_R_buf_grnd", { model = true, track = 1e6 }),
            }
            T.play("sfx_Vayne_VayneInquisition_OnBuffActivate", 0.9)
            T.buff("R", { ad = T.val(ctx.sp.dv.BonusAttackDamage, r), seconds = sec,
                onEnd = function(T)
                    local q = T.state().p
                    for _, f in ipairs(q.rFx or {}) do T.vfxStop(f) end
                    q.rFx = nil
                    T.play("sfx_Vayne_VayneInquisition_OnBuffDeactivate", 0.7)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { nh = 0, stealth = 0, marked = {} } end,
        speedMult = function(T)
            if (T.state().p.nh or 0) <= 0 then return 1 end
            local bonus = VY.ult(T) and D.R.dv.MovementSpeed or D.passive.dv.MovementSpeed
            return 1 + bonus / D.base.ms
        end,
        onCast = function(T, ctx)
            VY.unstealth(T)
            if ctx.key == "Q" and VY.ult(T) then
                local st = T.state().s.Q
                st.cd = math.floor(st.cd * (1 - T.val(D.R.dv.TumbleCDReduction, T.rank("R")) / 100) + 0.5)
            end
        end,
        attackAnim = function(T, n, player, t)
            VY.unstealth(T)
            local ult, em = VY.ult(T), T.state().empower ~= nil
            if em then
                return ult and "vayne_tumbleult_attack1" or "vayne_tumble_attack1", ult and "sfx_Vayne_VayneTumbleUltAttack" or "sfx_Vayne_VayneTumbleAttack"
            end
            if ult then return "vayne_ult_attack1", "sfx_Vayne_VayneUltAttack" end
        end,
        autoMissile = function(T, sw) if VY.ult(T) then return "Vayne_R_mis" end end,
        autoHitVfx = function(T, crit) if VY.ult(T) and not crit then return "Vayne_R_tar" end end,
        locomotion = function(T, moving)
            local ult, em = VY.ult(T), T.state().empower ~= nil
            if em and ult then return moving and "vayne_tumbleult_run" or "vayne_tumbleult_idle", D.anims.runSpeed end
            if em then return moving and "vayne_tumble_run" or "vayne_tumble_idle1", D.anims.runSpeed end
            if ult then return moving and "vayne_ult_run" or "vayne_ult_idle1", D.anims.runSpeed end
        end,
        onAutoHit = function(T, player, t)
            VY.bolt(T, player, t)
        end,
        dealing = function(T, e, dmg)
            if not e.isGrid and T.isChampion(e) then T.state().p.marked[GetPtrHash(e)] = T.frame() end
            return dmg
        end,
        onKill = function(T, player, npc)
            local p = T.state().p
            local h = GetPtrHash(npc)
            local at = p.marked[h]
            p.marked[h] = nil
            if not at or T.frame() - at > T.frames(D.R.dv.DamagedMarkerDuration) then return end
            local b = T.state().buffs.R
            if b then b.left = math.min(b.total, b.left + T.frames(D.R.dv.DurationToAdd)) end
        end,
        tick = function(T, player)
            local p = T.state().p
            -- Night Hunter
            local was = (p.nh or 0) > 0
            local v = player.Velocity
            local toward = false
            if v:Length() > 0.5 then
                for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.passive.dv.Range))) do
                    if not e.isGrid and T.validTarget(e) then
                        local d = e.Position - player.Position
                        if d:Length() > 1 and v:Normalized():Dot(d:Normalized()) > 0.7 then toward = true; break end
                    end
                end
            end
            if toward then p.nh = T.frames(VY.NH_LINGER) elseif (p.nh or 0) > 0 then p.nh = p.nh - 1 end
            local now = p.nh > 0
            if now ~= was then
                T.recache()
                if now then
                    p.nhFx = T.vfx(VY.ult(T) and "Vayne_R_speed_buf" or "Vayne_P_speed_buf", { model = true, track = 1e6 })
                else T.vfxStop(p.nhFx); p.nhFx = nil end
            end
            -- Silver Bolts stacks wear off
            local b = p.bolts
            if b then
                b.left = b.left - 1
                if b.left <= 0 or not T.validTarget(b.e) then T.vfxStop(b.fx); p.bolts = nil end
            end
            -- Tumble stealth
            if (p.stealth or 0) > 0 then
                p.stealth = p.stealth - 1
                if T.frame() % 10 == 0 then
                    for _, e in ipairs(T.enemiesNear(player.Position, 4000)) do
                        if not e.isGrid then e:AddConfusion(EntityRef(player), 15, false) end
                    end
                end
                if p.stealth <= 0 then VY.unstealth(T) end
            end
            -- Condemn's shove: a wall (or the room's edge) on the way stuns and deals the bonus
            local c = p.condemn
            if c then
                local e = c.e
                if not T.validTarget(e) then p.condemn = nil
                else
                    local step = math.min(T.perFrame(VY.CONDEMN_SPEED), c.left)
                    local room = T.room()
                    local ahead = e.Position + c.dir * (step + e.Size)
                    local coll = room:GetGridCollisionAtPos(ahead)
                    local wall = not room:IsPositionInRoom(ahead, 0) or coll == GridCollisionClass.COLLISION_SOLID
                        or coll == GridCollisionClass.COLLISION_OBJECT or coll == GridCollisionClass.COLLISION_WALL
                    if wall then
                        p.condemn = nil
                        e.Velocity = Vector(0, 0)
                        T.damage(player, e, T.calc(D.E, "EmpoweredDamageTT", c.rank), "physical")
                        T.stun(e, D.E.dv.StunDuration)
                        T.vfx("Vayne_E_terrain_tar", { pos = e.Position, dir = c.dir })
                        T.play("sfx_Vayne_VayneCondemnMissile_hit", 0.9)
                    else
                        e.Position = e.Position + c.dir * step
                        e.Velocity = Vector(0, 0)
                        c.left = c.left - step
                        if c.left <= 0.5 then p.condemn = nil end
                    end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            if p.bolts then T.vfxStop(p.bolts.fx) end
            p.bolts, p.condemn, p.marked, p.nh = nil, nil, {}, 0
            p.nhFx = nil
            VY.unstealth(T)
            if T.hasBuff("R") then
                p.rFx = {
                    T.vfx("Vayne_R_buf_chst", { model = true, track = 1e6 }),
                    T.vfx("Vayne_R_buf_cntr", { model = true, track = 1e6 }),
                    T.vfx("Vayne_R_buf_grnd", { model = true, track = 1e6 }),
                }
            end
        end,
    },
}) D = kit.def
