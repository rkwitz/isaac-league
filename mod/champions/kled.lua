-- Kled. Numbers from ../reference/league/kled (scripts/champ_info.py kled), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local KL = {}
KL.Q_SPEED, KL.Q_WIDTH = 1600, 45     -- KledQMissile
KL.Q_LEASH = 800                     -- the wiki: the rope snaps if he gets farther than 800 (it shrinks to 625: kept at 800)
KL.Q_PULL = 150                      -- the wiki: the yank pulls 150
KL.P_RANGE, KL.P_SPEED, KL.P_WIDTH = 700, 3000, 40   -- KledRiderQMissile
KL.P_PELLETS, KL.P_CONE = 5, 20      -- the wiki: five pellets over 20 degrees
KL.P_CHARGES = 2                     -- the wiki: two shots
KL.P_RECHARGE = { 20, 18, 16, 14, 12, 10, 8 }   -- KledRiderQ RechargeTime
KL.E_RECAST_AFTER = 0.5              -- the wiki: the second dash from 0.5 s
KL.R_RANGE = { 3500, 3500, 4000, 4500, 4500, 4500, 4500 }   -- KledR castRange
KL.R_SPEED = 1000                    -- the wiki: Skaarl charges at 1000
KL.R_KNOCK = 150                     -- the wiki: the ram knocks back 150
KL.R_SHIELD_TICK = 0.25              -- the wiki: the shield grows every 0.25 s
KL.REMOUNT_WARN = 75                 -- the remount warning shows from this much Courage (a guess)
KL.RIDER_RUN = 343                   -- the rider run clip's own speed (feet) x skin scale
KL.RIDER_LENS = { rider_attack1 = 1.87, rider_crit = 1.6, rider_idle1 = 5.37, rider_run2 = 1.77, rider_spell1_1 = 0.87,
    rider_spell2_1 = 2.03, rider_spell2_2 = 2.03, rider_spell2_3 = 2.2, rider_mount_off = 0.57, rider_mount_on = 0.57,
    rider_death = 2.6 }

function KL.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end
function KL.mounted(T) return not KL.p(T).foot end

-- Skaarl: while mounted Skaarl takes the hits (his own SkaarlHealth); at 0 Kled is thrown off (a 0.5 s untouchable
-- lunge away from the nearest enemy) and fights on foot, Q becoming Pocket Pistol. Courage from attacks (and
-- pellets, kills) remounts him at 100 with SkaarlRemountHealth of Skaarl's health, resetting Q and E
function KL.skaarlMax(T) return D.passive.calc.SkaarlHealth(T) end
function KL.dismount(T, player)
    local p = KL.p(T)
    p.foot, p.courage, p.skaarl = true, 0, 0
    p.invuln = T.frames(D.passive.dv.DismountInvulnWindow)
    local away = nil
    local best, bd = nil, math.huge
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(1200))) do
        if not e.isGrid and T.validTarget(e) then local d = e.Position:Distance(player.Position); if d < bd then best, bd = e, d end end
    end
    away = best and (player.Position - best.Position) or Vector(0, 1)
    if away:Length() < 1 then away = Vector(0, 1) end
    local to = T.room():GetClampedPosition(player.Position + away:Normalized() * T.lu(D.passive.dv.DismountDistanceBase), 10)
    T.dash({ player = player, dir = away:Normalized(), sp = D.passive, rank = 1, key = "P" }, to, 1000)
    T.vfx("Kled_P_offmount", { pos = player.Position })
    T.play("sfx_Kled_KledDismountDash_OnBuffCast", 0.8)
    T.vo("vo_Kled_Spell3DPDismount", 0.6)
    KL.setQ(T, true)
    KL.body(T)
    KL.bodyPlay(T, "rider_mount_off")
    p.ammo, p.ammoCd = KL.P_CHARGES, 0
    T.state().s.Q.cd = 0
    T.recache()
end
function KL.courage(T, n)
    local p = KL.p(T)
    if not p.foot then return end
    local was = p.courage
    p.courage = math.min(100, p.courage + n)
    if was < KL.REMOUNT_WARN and p.courage >= KL.REMOUNT_WARN then
        p.warnFx = T.vfx("Kled_P_Remount_warning", { model = true, track = 30 })
        T.play("sfx_Kled_KledMountReturn_warning", 0.5)
    end
    if p.courage >= 100 then KL.remount(T, T.player()) end
end
function KL.remount(T, player)
    local p = KL.p(T)
    p.foot, p.courage = false, 0
    T.vfxStop(p.warnFx)
    p.skaarl = KL.skaarlMax(T) * D.passive.calc.SkaarlRemountHealth(T)
    T.vfx("Kled_P_Remount", { pos = player.Position })
    T.play("sfx_Kled_KledMountReturn_buffactivate", 0.8)
    T.play("sfx_Kled_KledRemounttDash_explosion", 0.6)
    T.vo("vo_Kled_Spell3DPRemount", 0.6)
    KL.setQ(T, false)
    KL.body(T)
    local s = T.state().s
    s.Q.cd, s.E.cd = 0, 0
    T.playAction("kled_mount_on_to_run", 1, nil, true)
    T.recache()
end

-- Bear Trap on a Rope (mounted) / Pocket Pistol (on foot): Q's spell settings per form
local TRAP = {}
local PISTOL = { name = "Pocket Pistol", spell = "KledRiderQ", kind = "line", range = KL.P_RANGE, width = KL.P_WIDTH, cast = 0.25, anim = false,
    tip = "League's tooltip text (taken out of the history)" }
local QF = { "name", "spell", "kind", "range", "width", "cast", "anim", "tip" }
function KL.setQ(T, foot)
    local sp = D.Q
    if not TRAP.name then for _, f in ipairs(QF) do TRAP[f] = sp[f] end; TRAP.cd = sp.cd end
    local src = foot and PISTOL or TRAP
    for _, f in ipairs(QF) do sp[f] = src[f] end
    if sp.anim == false then sp.anim = nil end
    sp.cd = foot and 3 or TRAP.cd   -- Pocket Pistol: cooldownTime 3 between shots
end
function KL.restoreQ() if TRAP.name then for _, f in ipairs(QF) do D.Q[f] = TRAP[f] end; D.Q.cd = TRAP.cd end end

-- the on-foot body: a pet that stands where he does and plays what he does
function KL.body(T)
    local p, player = KL.p(T), T.player()
    if not p.foot then
        if p.rider then p.rider.gone = true; local l = T.pets(); for i = #l, 1, -1 do if l[i] == p.rider then table.remove(l, i) end end end
        p.rider = nil
        return
    end
    if p.rider and not p.rider.gone then return end
    p.rider = T.pet({ model = "kled_rider", pos = player.Position, seconds = 1e7, ms = 0, range = 0,
        anims = { idle = "rider_idle1", run = "rider_run2", attacks = { "rider_attack1" }, death = "rider_idle1", dormant = "rider_idle1" },
        lens = KL.RIDER_LENS })
    p.rider.dormant = true
end
function KL.bodyPlay(T, anim)
    local c = KL.p(T).rider
    if c then c.anim, c.time, c.flags = anim, 0, 2 end
end
function KL.bodyTick(T, player)
    local c = KL.p(T).rider
    if not c then return end
    c.pos, c.dormant, c.left = player.Position, true, 1e7
    local v = player.Velocity
    local moving = v:Length() > 0.6
    c.o.anims.dormant = moving and "rider_run2" or "rider_idle1"
    local face = T.S.attackTarget and alive(T.S.attackTarget) and (T.S.attackTarget.Position - player.Position) or (moving and v or nil)
    if face and face:Length() > 0.1 then c.yaw = math.atan(face.X, face.Y) end
    if moving and c.flags ~= 2 then c.time = c.time + (v:Length() * T.FPS / T.LU / KL.RIDER_RUN - 1) / T.FPS end
end

-- Bear Trap on a Rope: the first enemy hit takes TotalDamage and is hooked; if he stays within 800 for 1.75 s he
-- yanks it out: TotalYankDamage, a 150 pull and a slow
function KL.trap(T, ctx)
    local p, player = KL.p(T), ctx.player
    T.playAction("kled_spell1", 1, ctx.dir, true)
    T.play("sfx_Kled_KledQMissile_OnMissileLaunch", 0.6)
    T.launch(ctx, { dir = ctx.dir, range = D.Q.range, speed = KL.Q_SPEED, width = KL.Q_WIDTH, height = 70, vfx = "Kled_Q_mis",
        onArrive = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            local champ = T.isChampion(e)
            T.damage(player, e, T.calc(D.Q, "TotalDamage", ctx.rank) * (champ and 1 or D.Q.dv.MinionDamageMultiplier), "physical")
            T.vfx(champ and "Kled_Q_hit_champ_tar" or "Kled_Q_hit_minion_tar", { follow = e, height = T.midHeight(e) })
            T.play(champ and "sfx_Kled_KledQMissile_champ_hit" or "sfx_Kled_KledQMissile_minion_hit", 0.7)
            T.vo("vo_Kled_KledQMissile_hit3D", 0.3)
            if p.hook then T.vfxStop(p.hook.fx) end
            p.hook = { e = e, rank = ctx.rank, left = T.frames(D.Q.dv.TetherPopTime),
                       fx = T.vfx("Kled_Q_beam_trap_tar", { follow = e, height = T.midHeight(e), track = D.Q.dv.TetherPopTime }) }
            T.play("sfx_Kled_KledQMark_OnBuffActivate", 0.5)
        end })
end
function KL.hookTick(T, player)
    local p = KL.p(T)
    local h = p.hook
    if not h then return end
    h.left = h.left - 1
    if not alive(h.e) or h.e.Position:Distance(player.Position) > T.lu(KL.Q_LEASH) then
        T.vfxStop(h.fx)
        T.vfx("Kled_Q_break_rope", { pos = alive(h.e) and h.e.Position or player.Position })
        T.play("sfx_Kled_KledQMark_buffdeactivate", 0.5)
        p.hook = nil
        return
    end
    if h.left <= 0 then
        p.hook = nil
        T.vfxStop(h.fx)
        local e = h.e
        T.damage(player, e, T.calc(D.Q, "TotalYankDamage", h.rank), "physical")
        T.pull(e, player.Position, KL.Q_PULL)
        T.slow(e, -T.val(D.Q.dv.SlowAmount, h.rank), D.Q.dv.SlowDuration)
        T.vfx("Kled_Q_pull_tar", { follow = e, height = T.midHeight(e) })
        T.vfx("Kled_Q_slow_tar", { follow = e, height = T.midHeight(e), track = D.Q.dv.SlowDuration })
        T.play("sfx_Kled_KledQSlow_buffactivate", 0.7)
    end
end

-- Pocket Pistol: five pellets over 20 degrees; each enemy takes DismountedQDamage from its first pellet and 20% more
-- for each one after; each pellet that hits gives Courage; the recoil throws him back 300. Two shots, reloading
function KL.pistol(T, ctx)
    local p, player = KL.p(T), ctx.player
    if p.ammo <= 0 then return end
    p.ammo = p.ammo - 1
    if p.ammoCd <= 0 then p.ammoCd = T.frames(T.val(KL.P_RECHARGE, ctx.rank)) end
    KL.bodyPlay(T, "rider_spell1_1")
    T.vfx("KledRider_Q_Cas", { pos = player.Position, dir = ctx.dir })
    T.play("sfx_Kled_KledRiderQMissile_OnMissileLaunch", 0.7)
    local hits = {}
    local dmg = T.calc(D.Q, "DismountedQDamage", ctx.rank)
    for i = 1, KL.P_PELLETS do
        local a = math.rad((i - (KL.P_PELLETS + 1) / 2) * KL.P_CONE / (KL.P_PELLETS - 1))
        local d = ctx.dir
        local dir = Vector(d.X * math.cos(a) - d.Y * math.sin(a), d.X * math.sin(a) + d.Y * math.cos(a))
        T.launch({ player = player, rank = ctx.rank, sp = D.Q, key = "Q", dir = dir }, { dir = dir, range = KL.P_RANGE, speed = KL.P_SPEED,
            width = KL.P_WIDTH, height = 60, vfx = "KledRider_Q_mis",
            onArrive = function(T, c, e)
                if e.isGrid or not T.validTarget(e) then return end
                local h = GetPtrHash(e)
                hits[h] = (hits[h] or 0) + 1
                T.damage(player, e, dmg * (hits[h] == 1 and 1 or 0.2), "physical")   -- FalloffPerMissile
                T.vfx("KledRider_Q_hit_tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Kled_KledRiderQMissile_OnHit", 0.4)
                KL.courage(T, D.Q.dv.CouragePerPellet)
            end })
    end
    local to = T.room():GetClampedPosition(player.Position - ctx.dir * T.lu(300), 10)
    T.dash(ctx, to, 1500)
end
function KL.ammoTick(T)
    local p = KL.p(T)
    if not p.foot or p.ammo >= KL.P_CHARGES then p.ammoCd = 0; return end
    p.ammoCd = p.ammoCd - 1
    if p.ammoCd <= 0 then
        p.ammo = p.ammo + 1
        if p.ammo < KL.P_CHARGES then p.ammoCd = T.frames(T.val(KL.P_RECHARGE, math.max(1, T.rank("Q")))) end
    end
end

-- Violent Tendencies: off cooldown, his next attack starts four quick ones (+150% attack speed, 4 s); the fourth
-- adds BaseFlatDamage plus PercentDamage of max health (MonsterCap on monsters). On cooldown, attacks shorten it
function KL.wStart(T)
    local p = KL.p(T)
    local st = T.state().s.W
    if p.w or T.rank("W") < 1 or st.cd > 0 then return end
    p.w = { n = 0, rank = T.rank("W") }
    T.vfxStop(p.wReady); p.wReady = nil
    T.buff("violent", { as = D.W.dv.AttackSpeed, seconds = D.W.dv.ActiveDuration, onEnd = function() KL.wEnd(T) end })
    T.play("sfx_Kled_KledWActive_OnBuffActivate", 0.6)
end
function KL.wEnd(T)
    local p = KL.p(T)
    if not p.w then return end
    local r = p.w.rank
    p.w = nil
    if T.hasBuff("violent") then T.state().buffs.violent = nil; T.recache() end
    T.state().s.W.cd = T.frames(T.val(D.W.dv.WCooldown, r))
    T.play("sfx_Kled_KledWActive_buffdeactivate", 0.5)
end
function KL.wHit(T, player, t)
    local p = KL.p(T)
    local st = T.state().s.W
    if not p.w then
        if st.cd > 0 then st.cd = math.max(0, st.cd - T.frames(T.isChampion(t) and D.W.dv.ChampCooldownRefund or D.W.dv.NonChampCooldownRefund)) end
        return
    end
    p.w.n = p.w.n + 1
    if p.w.n >= 4 then
        local r = p.w.rank
        T.damage(player, t, T.val(D.W.dv.BaseFlatDamage, r), "physical")
        T.maxHpDamage(player, t, T.calc(D.W, "PercentDamage", r), "physical", D.W.dv.MonsterCap)
        T.vfx("Kled_W_hit_tar_04", { follow = t, height = T.midHeight(t) })
        KL.wEnd(T)
    end
end
function KL.wTick(T)
    local p = KL.p(T)
    if not p.w and not p.wReady and T.rank("W") > 0 and T.state().s.W.cd <= 0 then
        p.wReady = T.vfx("Kled_W_ready_weapon", { model = true, track = 1e4 })
        T.play("sfx_Kled_KledW_buffactivate", 0.4)
    end
end

-- Jousting: a dash through enemies (TotalDamage); the first enemy hit is marked for 3 s and gives 50% move speed
-- for 1 s; from 0.5 s the recast dashes back through it (350 past it) for the same damage
function KL.joust(T, ctx)
    local p, player = KL.p(T), ctx.player
    local to = T.room():GetClampedPosition(T.clamp(player.Position, ctx.point or ctx.aim or player.Position, D.E.range), 10)
    ctx.hits = {}
    if p.foot then KL.bodyPlay(T, "rider_run2") else T.playAction("kled_spell3", 1, ctx.dir, true) end
    T.vfx("Kled_E_Dash_01", { model = true, track = 0.6 })
    T.vo("vo_Kled_KledEDash_cast3D", 0.3)
    T.play("sfx_Kled_KledEDash_OnCast", 0.7)
    local spec = { dmg = { calc = "TotalDamage", type = "physical", from = D.E }, vfx = { hit = "Kled_E_tar" },
        onHit = function(T, c, e)
            T.play("sfx_Kled_KledEDash_hit", 0.6)
            if not p.joust and not e.isGrid then
                p.joust = { e = e, age = 0, left = T.frames(D.E.dv.RecastWindow), rank = ctx.rank,
                            fx = T.vfx("Kled_E_Mark", { follow = e, height = T.midHeight(e), track = D.E.dv.RecastWindow }) }
                T.buff("joust", { ms = D.E.dv.MoveSpeed, seconds = D.E.dv.MoveSpeedDuration })
                T.vfx("Kled_E_buf_speed_01", { model = true, track = D.E.dv.MoveSpeedDuration })
                T.state().s.E.recast = { left = p.joust.left, text = "E" }
            end
        end }
    p.joust = nil
    T.dash(ctx, to, D.E.dv.DashSpeed + T.ms(), { hitPath = true, width = 80, spec = spec })
end
function KL.joustBack(T, player)
    local p = KL.p(T)
    local j = p.joust
    if not j then return true end
    if j.age < T.frames(KL.E_RECAST_AFTER) then return true end
    p.joust = nil
    T.vfxStop(j.fx)
    T.state().s.E.recast = nil
    if not alive(j.e) then return true end
    local d = j.e.Position - player.Position
    local dir = d:Length() > 1 and d:Normalized() or Vector(1, 0)
    local to = T.room():GetClampedPosition(j.e.Position + dir * T.lu(D.E.dv.PassthroughDistance), 10)
    local ctx = { player = player, dir = dir, rank = j.rank, sp = D.E, key = "E", hits = {} }
    if not KL.mounted(T) then KL.bodyPlay(T, "rider_run2") else T.playAction("kled_spell3", 1, dir, true) end
    T.dash(ctx, to, D.E.dv.DashSpeed + T.ms(), { hitPath = true, width = 80,
        spec = { dmg = { calc = "TotalDamage", type = "physical", from = D.E }, vfx = { hit = "Kled_E_tar" },
                 onHit = function() T.play("sfx_Kled_KledEDash_hit", 0.6) end } })
    return true
end
function KL.joustTick(T)
    local j = KL.p(T).joust
    if not j then return end
    j.age, j.left = j.age + 1, j.left - 1
    if j.left <= 0 then KL.p(T).joust = nil; T.vfxStop(j.fx) end
end

-- Chaaaaaaaarge!!!: Skaarl charges to the spot, the shield growing every 0.25 s to MaximumShield over 3 s (it
-- lasts 2 s past the charge); the first enemy met stops it: a share of its max health (more the longer the
-- charge, up to three times) and a knockback
function KL.charge(T, ctx)
    local p, player = KL.p(T), ctx.player
    local to = T.room():GetClampedPosition(T.clamp(player.Position, ctx.point or ctx.aim or player.Position, T.val(KL.R_RANGE, ctx.rank)), 10)
    ctx.hits = {}
    T.vo("vo_Kled_KledR_cast3D", 0.5)
    T.play("sfx_Kled_KledR_cast", 0.8)
    T.vfx("Kled_R_Cas", { model = true })
    T.vfx("Kled_R_destination_mark", { pos = to, track = 3 })
    p.charge = { age = 0, next = 0, rank = ctx.rank, fx = T.vfx("Kled_R_Charge_head", { model = true, track = 6 }) }
    T.vfx("Kled_R_shield_activate", { model = true })
    T.play("sfx_Kled_KledRChargeShield_buffactivate", 0.6)
    if not p.foot then T.playAction("kled_spell4_into", 1, ctx.dir, true) else KL.bodyPlay(T, "rider_run2") end
    T.dash(ctx, to, KL.R_SPEED, { hitPath = true, width = 100, onEnd = function() KL.chargeEnd(T) end,
        spec = { onHit = function(T, c, e)
            if e.isGrid or p.charge == nil or p.charge.rammed then return end
            p.charge.rammed = true
            local power = 1 + 2 * math.min(1, p.charge.age / T.frames(D.R.dv.SecondsToMaxPower))
            local pct = T.calc(D.R, "MinimumDamageTooltip", ctx.rank) * power
            T.maxHpDamage(player, e, pct, "magic")
            T.knockback(e, player.Position, KL.R_KNOCK)
            T.vfx("Kled_R_hit_tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Kled_KledRDash_hit", 0.8)
            T.state().dash.left = 0
        end } })
end
function KL.chargeTick(T, player)
    local c = KL.p(T).charge
    if not c then return end
    c.age, c.next = c.age + 1, c.next - 1
    if c.next <= 0 and c.age <= T.frames(D.R.dv.SecondsToMaxPower) then
        c.next = T.frames(KL.R_SHIELD_TICK)
        local per = T.calc(D.R, "MaximumShield", c.rank) * KL.R_SHIELD_TICK / D.R.dv.SecondsToMaxPower
        T.shield(per, D.R.dv.SecondsToMaxPower + 2 - c.age / T.FPS)
    end
end
function KL.chargeEnd(T)
    local p = KL.p(T)
    local c = p.charge
    if not c then return end
    p.charge = nil
    T.vfxStop(c.fx)
    if not p.foot then T.playAction("kled_spell4_outattack", 1, nil, true) end
end

local kit = T.define("kled", {
    base = { hp = 410, hpLvl = 84, regen = 6, regenLvl = 0.75, ad = 65, adLvl = 3.5, armor = 35, armorLvl = 5.2, mr = 28, mrLvl = 2.05, ms = 345, range = 125, as = 0.625, asLvl = 0.035, windupOffset = 0 },
    -- Skaarl's health / Courage (hooks.resource), no mana
    anims = {
        idle = "kled_idle1", run = "kled_run1_base", death = "rider_death", runSpeed = 269.8,   -- the run clip's own speed (feet) x skin scale
        len = {
            kled_attack1 = 1.9, kled_attack2 = 2.27, kled_attack3 = 2.17, kled_channel = 0.57,
            kled_channel_windup = 1.37, kled_crit = 1.07, kled_dance_loop = 5.1, kled_dance_start = 2.1,
            kled_idle0 = 6.63, kled_idle1 = 7.47, kled_idle2 = 2.43, kled_idle_in = 1.37,
            kled_joke_2_into = 1.4, kled_joke_2_loop = 5.5, kled_joke_into = 1.93, kled_joke_loop = 2.1,
            kled_laugh = 4.37, kled_mount_on_to_run = 0.63, kled_recall = 8.37, kled_run0_in = 0.97,
            kled_run0_lookat_0 = 0.03, kled_run0_lookat_l60 = 0.03, kled_run0_lookat_r60 = 0.03, kled_run0_to_1 = 1.27,
            kled_run1_base = 0.97, kled_run1_to_0 = 1.1, kled_run2_fast = 0.83, kled_run_celebrate = 1.9,
            kled_run_injured = 1.1, kled_runhaste = 1.47, kled_spell1 = 0.4, kled_spell1_2 = 0.6,
            kled_spell1_to_idle = 0.67, kled_spell1_to_run = 1.5, kled_spell2 = 1.23, kled_spell2_1 = 2.3,
            kled_spell2_2 = 2.3, kled_spell2_3 = 2.3, kled_spell2_to_idle = 0.5, kled_spell3 = 1.3,
            kled_spell3_to_run = 0.63, kled_spell4 = 0.7, kled_spell4_cycle_to_run0 = 1.67, kled_spell4_into = 1.57,
            kled_spell4_outattack = 1.13, kled_spell4_to_run0 = 0.73, kled_taunt = 4.43, ["kled_turn-90"] = 0.77,
            kled_turn90 = 0.77, rider_death = 2.6,
        },
        impact = { kled_attack1 = 12, kled_attack2 = 7, kled_attack3 = 12, kled_crit = 12, kled_spell2_1 = 6, kled_spell2_2 = 6,
                   kled_spell2_3 = 6, kled_spell2 = 6, rider_attack1 = 7, rider_crit = 12, rider_spell2_1 = 6, rider_spell2_2 = 6,
                   rider_spell2_3 = 8 },   -- castFrame (the rider's from KledRiderBasicAttack / KledRiderWAttack)
    },
    attack = {
        anims = { "kled_attack1", "kled_attack2", "kled_attack3" }, crit = "kled_crit",
        snd = { "sfx_Kled_KledBasicAttack", "sfx_Kled_KledBasicAttack2", "sfx_Kled_KledBasicAttack3" },
        hit = "Kled_BA_hit_tar_01", critHit = "Kled_BA_Crit_hit_tar_01",
    },
    greet = "vo_Kled_Move2DFirst",
    killVo = "vo_Kled_Kill3DGeneral",
    passive = {
        name = "Skaarl, the Cowardly Lizard",
        dv = { CourageVsChamps = 15, CourageVsOther = 5, CourageLastHit = 5, DismountedResistRatio = 0.01, DismountedMSPenalty = 40, RemountDashDuration = 0.25, MountReturnTime = 0.25, DismountInvulnWindow = 0.5, DismountDistanceBase = 200, DismountSpeedRadius = 1200, ResistBonusPerEnemy = 0.3, ResistBonusRange = 1400, MountCD = 30 },
        calc = {
            DismountedMS = function(T, v, c) return T.breakpoints(70, 5, {  }) end,
            SkaarlHealth = function(T, v, c) return T.byLevel(400, 1400) end,
            SkaarlRemountHealth = function(T, v, c) return T.breakpoints(0.4, 0, { { 6, 0, 0.1 }, { 11, 0, 0.1 }, { 16, 0, 0.1 } }) end,
            DismountedResistBonus = function(T, v, c) return 4 + v("DismountedResistRatio") * T.bonusHp() end,
            MountCooldown = function(T, v, c) return v("MountCD") end,
            DismountedResistBonusMax = function(T, v, c) return (c("DismountedResistBonus")) * (2.5) end,
            DismountedAttackPenalty = function(T, v, c) return T.breakpoints(0.15, 0, { { 6, 0, -0.05 }, { 11, 0, -0.05 }, { 16, 0, -0.05 } }) end,
        },
        pct = { SkaarlRemountHealth = true, DismountedAttackPenalty = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bear Trap on a Rope (mounted) / Pocket Pistol (on foot): KL.trap, KL.pistol
    Q = {
        name = "Bear Trap on a Rope", spell = "KledQ",
        kind = "line",
        cd = { 12, 11, 10, 9, 8, 7, 6 }, cast = 0.25, range = 800, width = KL.Q_WIDTH,
        snd = { hit = false },   -- the cast sounds come from the spell names
        dv = { GrievousAmount = 0.4, GrievousDuration = 5, SlowAmount = { -0.25, -0.3, -0.35, -0.4, -0.45, -0.5, -0.55 }, SlowDuration = 2.5, CouragePerPellet = 5, DismountedBaseDamage = { 20, 35, 50, 65, 80, 95, 110 }, FirstHitBaseDamage = { 5, 30, 55, 80, 105, 130, 155 }, TetherPopTime = 1.75, TetherPopDamageMultiplier = 2, MinionDamageMultiplier = 1.5, MissileSpawnCheckRadius = 60 },
        calc = {
            TotalDamage = function(T, v, c) return v("FirstHitBaseDamage") + 0.6 * T.bonusAd() end,
            TotalYankDamage = function(T, v, c) return (c("TotalDamage")) * (v("TetherPopDamageMultiplier")) end,
            DismountedQDamage = function(T, v, c) return v("DismountedBaseDamage") + 0.65 * T.bonusAd() end,
        },
        canCast = function(T) local p = KL.p(T); return not p.foot or (p.ammo or 0) > 0 end,
        fire = function(T, ctx) if KL.p(T).foot then KL.pistol(T, ctx) else KL.trap(T, ctx) end end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Violent Tendencies: passive (KL.wStart / KL.wHit)
    W = {
        name = "Violent Tendencies", spell = "KledW",
        kind = "self",
        cd = { 14, 13, 12, 11, 10, 9, 9 },
        dv = { WCooldown = { 14, 13, 12, 11, 10, 9, 8 }, ChampCooldownRefund = 1.5, NonChampCooldownRefund = 0.5, AttackSpeed = 1.5, ["4HitMaxHealthDamage"] = { 4, 4.5, 5, 5.5, 6, 6.5, 7 }, BaseFlatDamage = { 10, 20, 30, 40, 50, 60, 70 }, ActiveDuration = 4, MonsterCap = 200 },
        calc = {
            PercentDamage = function(T, v, c) return (v("4HitMaxHealthDamage") + 0.02 * T.bonusAd() + 0.004 * T.bonusHp()) * (0.01) end,
        },
        pct = { PercentDamage = true },
        canCast = function(T) return false end,   -- passive: his next attack starts it
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Jousting: KL.joust, KL.joustBack
    E = {
        name = "Jousting", spell = "KledE",
        kind = "circle",
        cd = { 14, 13, 12, 11, 10, 9, 9 }, cast = 0, range = 550, radius = 80,
        snd = { hit = false },
        dv = { DashSpeed = 600, BaseDamage = { 10, 35, 60, 85, 110, 135, 160 }, MoveSpeed = 0.5, MoveSpeedDuration = 1, RecastWindow = 3, PassthroughDistance = 350, TetherRange = 700 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.55 * T.bonusAd() end,
        },
        fire = function(T, ctx) KL.joust(T, ctx) end,
        recast = function(T, rc, player, aim) return KL.joustBack(T, player) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Chaaaaaaaarge!!!: KL.charge
    R = {
        name = "Chaaaaaaaarge!!!", spell = "KledR",
        kind = "circle",
        cd = { 140, 140, 125, 110, 110, 110, 110 }, cast = 0, range = 3500, radius = 100,   -- KL.R_RANGE by rank
        snd = { hit = false },
        dv = { ShieldCapBase = { 100, 200, 300, 400, 500, 600, 700 }, PercentHPBase = { 2, 4, 6, 8, 10, 12, 14 }, DashAreaRange = 700, BackwardsCheckRange = 150, AreaTriggerRadius = 500, TOOLTIPRange = { 3000, 3500, 4000, 4500, 5000, 5500, 6000 }, SecondsToMaxPower = 3 },
        calc = {
            MaximumShield = function(T, v, c) return v("ShieldCapBase") + 3 * T.bonusAd() end,
            MaximumChargeDamage = function(T, v, c) return (v("PercentHPBase") + 0.03 * T.bonusAd()) * (0.03) end,
            MinimumDamageTooltip = function(T, v, c) return (v("PercentHPBase") + 0.03 * T.bonusAd()) * (0.01) end,
        },
        pct = { MaximumChargeDamage = true, MinimumDamageTooltip = true },
        fire = function(T, ctx) KL.charge(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K)
            K.p = { foot = false, courage = 0, ammo = KL.P_CHARGES, ammoCd = 0 }
            KL.restoreQ()   -- a new run starts mounted
        end,
        resource = function(T)
            local p = KL.p(T)
            if p.foot then return p.courage or 0, 100 end
            return p.skaarl or KL.skaarlMax(T), KL.skaarlMax(T)
        end,
        mitigate = function(T, player, dmg)
            local p = KL.p(T)
            if (p.invuln or 0) > 0 then return 0 end
            if p.foot or not p.skaarl then return end
            p.skaarl = p.skaarl - dmg
            if p.skaarl <= 0 then KL.dismount(T, player) end
            return 0   -- Skaarl takes the hit
        end,
        ignoreHit = function(T) return (KL.p(T).invuln or 0) > 0 end,
        speedMult = function(T)
            local p = KL.p(T)
            if not p.foot then return 1 end
            local ms = -D.passive.dv.DismountedMSPenalty
            local player = T.player()
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.passive.dv.DismountSpeedRadius))) do
                if not e.isGrid and T.isChampion(e) and T.validTarget(e) then ms = ms + D.passive.calc.DismountedMS(T); break end
            end
            return 1 + ms / D.base.ms
        end,
        modelScale = function(T) if KL.p(T).foot then return 0.02 end end,   -- the rider pet is his body
        icon = function(T, k) if k == "Q" and KL.p(T).foot then return "icon_cq" end end,
        slotText = function(T, k) local p = KL.p(T); if k == "Q" and p.foot then return tostring(p.ammo) end end,
        attackAnim = function(T, n, player, t)
            local p = KL.p(T)
            if t and not t.isGrid then KL.wStart(T) end
            local w = p.w and math.min(4, p.w.n + 1)
            if p.foot then
                local a, s
                if w then a, s = (w == 4 and "rider_spell2_3" or ("rider_spell2_" .. w)), "sfx_KledRider_KledRiderWAttack" .. w
                else a, s = "rider_attack1", n % 2 == 0 and "sfx_KledRider_KledRiderBasicAttack" or "sfx_KledRider_KledRiderBasicAttack2" end
                KL.bodyPlay(T, a)
                return a, s
            end
            if w then return (w == 4 and "kled_spell2" or ("kled_spell2_" .. w)), "sfx_Kled_KledWAttack" .. w end
        end,
        autoHitVfx = function(T, crit)
            local p = KL.p(T)
            if p.w then return p.foot and "KledRider_W_hit_tar_01" or "Kled_W_hit_tar_01" end
            if p.foot then return "KledRider_BA_hit_tar_01" end
        end,
        dealing = function(T, e, dmg, kind, isAuto)
            if isAuto and KL.p(T).foot and not e.isGrid and T.isChampion(e) then return dmg * (1 - D.passive.calc.DismountedAttackPenalty(T)) end
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid then return end
            local dv = D.passive.dv
            KL.courage(T, T.isChampion(t) and dv.CourageVsChamps or dv.CourageVsOther)
            KL.wHit(T, player, t)
        end,
        onKill = function(T, player, npc) KL.courage(T, D.passive.dv.CourageLastHit) end,
        tick = function(T, player)
            local p = KL.p(T)
            local mx = KL.skaarlMax(T)
            if not p.skaarl then p.skaarl, p.skaarlMax = mx, mx end
            if mx > (p.skaarlMax or mx) and not p.foot then p.skaarl = p.skaarl + mx - p.skaarlMax end   -- levels grow Skaarl
            p.skaarlMax = mx
            if (p.invuln or 0) > 0 then p.invuln = p.invuln - 1 end
            KL.bodyTick(T, player)
            KL.hookTick(T, player)
            KL.ammoTick(T)
            KL.wTick(T)
            KL.joustTick(T)
            KL.chargeTick(T, player)
        end,
        newRoom = function(T, player)   -- the rider body (a pet) comes along on its own
            local p = KL.p(T)
            if p.hook then T.vfxStop(p.hook.fx); p.hook = nil end
            if p.joust then T.vfxStop(p.joust.fx); p.joust = nil; T.state().s.E.recast = nil end
        end,
    },
}) D = kit.def
