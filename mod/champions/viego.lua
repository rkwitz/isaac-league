-- Viego. Numbers from ../reference/league/viego (scripts/champ_info.py viego), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...

local D

local VG = {}
-- the champions an enemy's wraith can be (by its type, as Sylas's Hijack): melee kits whose basic abilities he casts
-- with their own code, effects and sounds (champ_info.BORROW), drawn as their own model in his place
VG.POOL = { "garen", "darius", "malphite", "amumu", "leona", "nasus", "xinzhao", "olaf", "trundle", "warwick", "jax", "poppy" }
VG.W_DASH, VG.W_DASH_SPEED = 300, 1000   -- Spectral Maw's dash (DashDistance, DashSpeed)
VG.W_MIS_SPEED, VG.W_WIDTH = 1300, 60
VG.E_RANGE, VG.E_SPEED = 775, 1600       -- Harrowed Path's missile (ViegoEMissile)
VG.R_RANGE, VG.R_RADIUS = 500, 300       -- Heartbreaker (the wiki)
VG.R_KNOCK = 400
VG.TOUCH = 60                            -- how near he walks to a wraith to take it (he attacks it in League)

function VG.p(T) local K = T.state(); K.p.viego = K.p.viego or { marks = {}, wraiths = {}, hurt = {} }; return K.p.viego end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end
function VG.possessed(T) return VG.p(T).form ~= nil end
function VG.ultOf(e) return VG.POOL[((e.Type * 31 + e.Variant) % #VG.POOL) + 1] end

-- Blade of the Ruined King's passive: PercentHealthOnHit of current health (MinDamageOnHit at least, MonsterCapOnHit
-- at most to monsters). Abilities mark (MarkDuration): his next attack on a marked enemy strikes again
-- (SecondAttackDamage) and heals him for it (HealModVsChamps / HealModVsMonsters).
function VG.mark(T, e)
    if e.isGrid then return end
    local s = VG.p(T)
    local h = GetPtrHash(e)
    local m = s.marks[h]
    if m then T.vfxStop(m.fx) end
    s.marks[h] = { e = e, left = T.frames(VG.OWN.Q.dv.MarkDuration), fx = T.vfx("Viego_Q_Passive_Soul_Tar", { follow = e, height = T.midHeight(e), track = VG.OWN.Q.dv.MarkDuration }) }
end
function VG.markTick(T)
    for h, m in pairs(VG.p(T).marks) do
        m.left = m.left - 1
        if m.left <= 0 or not alive(m.e) then T.vfxStop(m.fx); VG.p(T).marks[h] = nil end
    end
end
function VG.onHit(T, player, t)
    if t.isGrid then return end
    local s = VG.p(T)
    s.hurt[GetPtrHash(t)] = T.frame()
    if T.rank("Q") > 0 and not s.form then
        local hp = T.leagueHp(t)
        local amt = math.max(T.val(VG.OWN.Q.dv.MinDamageOnHit, T.rank("Q")), T.val(VG.OWN.Q.dv.PercentHealthOnHit, T.rank("Q")) / 100 * hp)
        if not T.isChampion(t) then amt = math.min(amt, VG.OWN.Q.dv.MonsterCapOnHit) end
        T.damage(player, t, amt, "physical", true)
    end
    local m = s.marks[GetPtrHash(t)]
    if m then
        s.marks[GetPtrHash(t)] = nil
        T.vfxStop(m.fx)
        local dmg = T.damage(player, t, T.calc(VG.OWN.Q, "SecondAttackDamage", math.max(1, T.rank("Q"))), "physical", true) or 0
        T.heal(player, dmg * (T.isChampion(t) and VG.OWN.Q.dv.HealModVsChamps or VG.OWN.Q.dv.HealModVsMonsters))
        T.vfx("Viego_BA_DoubleAttack_01", { model = true })
        T.vfx("Viego_Q_Passive_Soul", { follow = t, height = T.midHeight(t) })
        T.play("sfx_Viego_ViegoQDoubleAttack_OnHit", 0.7)
        T.play("sfx_Viego_ViegoQDoubleAttack_Soul_hit", 0.6)
        if not s.form then T.playAction("viego_double_attacks_1", 1, T.dirTo(player.Position, t.Position), true) end
    end
end
function VG.thrust(T, ctx)   -- the active: a RectangleRange line for TotalDamage, marking
    local player, r = ctx.player, ctx.rank
    T.play("sfx_Viego_ViegoQ_OnCast", 0.8)
    T.vo("vo_Viego_ViegoQ_cast3D", 0.3)
    T.vfx("Viego_Q_CoreStab", { pos = player.Position, dir = ctx.dir })
    local any = false
    for _, e in ipairs(T.inLine(player.Position, ctx.dir, T.lu(VG.OWN.Q.dv.RectangleRange), T.lu(VG.OWN.Q.dv.RectangleWidth))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(VG.OWN.Q, "TotalDamage", r), "physical", true)
            T.vfx("Viego_Q_Tar", { follow = e, height = T.midHeight(e) })
            VG.mark(T, e)
            VG.p(T).hurt[GetPtrHash(e)] = T.frame()
            any = true
        end
    end
    if any then T.play("sfx_Viego_ViegoQ_hit", 0.7) end
end

-- Spectral Maw: he charges (MaxChargeTime, SelfSlowPercent slower); on the recast or at the end he dashes DashDistance
-- and sends the maw: MinMissileRange plus up to MaxBonusMissileRange and StunDuration to MaxStunTT over the first second,
-- TotalDamage to the first enemy. An interrupted charge cools for CDWheninterrupted.
function VG.charge(T, ctx)
    local s = VG.p(T)
    s.maw = { rank = ctx.rank, t = 0, fx = T.vfx("Viego_W_Charge", { model = true, track = VG.OWN.W.dv.MaxChargeTime }) }
    T.vfx("Viego_W_ChargeUp", { model = true })
    s.mawLoop = T.play("sfx_Viego_ViegoW_buffactivate", 0.6)
    T.playAction("viego_spell2_charge", 1, ctx.dir, true)
    T.state().s.W.recast = { left = T.frames(VG.OWN.W.dv.MaxChargeTime), text = "W", onExpire = function(T) VG.release(T, T.player(), T.mouse and T.mouse() or nil) end }
end
function VG.release(T, player, aim)
    local s = VG.p(T)
    local w = s.maw
    if not w then return false end
    s.maw = nil
    T.vfxStop(w.fx)
    T.state().s.W.recast = nil
    T.startCd("W")
    local f = math.min(1, w.t / T.FPS)
    local dir = aim and T.dirTo(player.Position, aim) or Vector(0, 1)
    local to = T.room():FindFreeTilePosition(T.room():GetClampedPosition(player.Position + dir * T.lu(VG.OWN.W.dv.DashDistance), 20), 0)
    T.playAction("viego_spell2_dash", 1, dir, true)
    T.play("sfx_Viego_ViegoW_OnBuffDeactivate", 0.6)
    T.resetAttack()
    local ctx = { key = "W", sp = VG.OWN.W, rank = w.rank, player = player, aim = aim, from = player.Position, dir = dir }
    T.dash(ctx, to, VG.OWN.W.dv.DashSpeed, { onEnd = function(T, c)
        T.play("sfx_Viego_ViegoW_missilelaunch", 0.8)
        T.play("sfx_Viego_ViegoWMis_OnMissileCast", 0.6)
        T.launch(c, { dir = dir, range = VG.OWN.W.dv.MinMissileRange + VG.OWN.W.dv.MaxBonusMissileRange * f, speed = VG.W_MIS_SPEED,
            width = VG.W_WIDTH, vfx = "Viego_W_Missile", height = 60,
            onArrive = function(T, c2, e)
                if e.isGrid or not T.validTarget(e) then return end
                T.damage(player, e, T.calc(VG.OWN.W, "TotalDamage", w.rank), "magic", true)
                T.stun(e, VG.OWN.W.dv.StunDuration + (VG.OWN.W.dv.MaxStunTT - VG.OWN.W.dv.StunDuration) * f)
                T.vfx("Viego_W_Tar", { follow = e, height = T.midHeight(e) })
                T.vfx("Viego_W_Stun", { follow = e, height = T.midHeight(e), track = VG.OWN.W.dv.MaxStunTT * f })
                T.play("sfx_Viego_ViegoWMis_OnHit", 0.8)
                VG.mark(T, e)
                VG.p(T).hurt[GetPtrHash(e)] = T.frame()
            end })
    end })
    return true
end
function VG.chargeTick(T)
    local w = VG.p(T).maw
    if w then w.t = w.t + 1 end
end
function VG.interrupt(T)   -- a possession cuts the charge short
    local s = VG.p(T)
    if not s.maw then return end
    T.vfxStop(s.maw.fx)
    s.maw = nil
    T.state().s.W.recast = nil
    T.state().s.W.cd = T.frames(VG.OWN.W.dv.CDWheninterrupted)
end

-- Harrowed Path: a wraith flies VG.E_RANGE and spreads mist (CamoRadius) where it lands, for MistDuration. In the mist
-- he has AttackSpeed attack speed and, RestealthTime after his last attack or cast, camouflage with TotalMovespeed.
-- (League's mist runs along the nearest wall; Isaac's rooms are walls all round, so it pools where the wraith lands.)
function VG.path(T, ctx)
    local s, player = VG.p(T), ctx.player
    T.play("sfx_Viego_ViegoE_OnCast", 0.8)
    T.vo("vo_Viego_ViegoE_cast3D", 0.3)
    T.vfx("Viego_E_Cast", { model = true })
    local function pool(at)
        s.mist = { pos = at, left = T.frames(VG.OWN.E.dv.MistDuration), rank = ctx.rank,
            fx = T.vfx("Viego_E_Cast_Mist", { pos = at, track = VG.OWN.E.dv.MistDuration }) }
    end
    local m = T.launch(ctx, { dir = ctx.dir, range = VG.E_RANGE, speed = VG.E_SPEED, width = 120, vfx = "Viego_E_Mis", height = 30, pierce = true,
        spec = { snd = { hit = false }, onHit = function() end } })
    if m then m.onEnd = function(T, c, at) T.vfx("Viego_E_Mis_End_Wall", { pos = at }); pool(at) end end
end
function VG.mistTick(T, player)
    local s = VG.p(T)
    local m = s.mist
    if not m then return end
    m.left = m.left - 1
    local inside = player.Position:Distance(m.pos) <= T.lu(VG.OWN.E.dv.CamoRadius)
    if inside then
        T.buff("mist", { as = T.val(VG.OWN.E.dv.AttackSpeed, m.rank), seconds = 0.1 })
        local quiet = T.frame() - (s.acted or -1e6) >= T.frames(VG.OWN.E.dv.RestealthTime)
        if quiet and not s.camo then
            s.camo = true
            T.vfx("Viego_E_Stealth_In", { model = true })
            T.play("sfx_Viego_ViegoEHaste_buffactivate", 0.5)
        end
    end
    if s.camo and (not inside or T.frame() - (s.acted or -1e6) < T.frames(VG.OWN.E.dv.RestealthTime)) then
        s.camo = false
        T.vfx("Viego_E_Stealth_Out", { model = true })
    end
    if s.camo then T.buff("camo", { ms = T.calc(VG.OWN.E, "TotalMovespeed", m.rank), seconds = 0.1 }) end
    if m.left <= 0 then
        s.mist = nil
    end
end

-- Heartbreaker: he blinks to the spot; the most wounded enemy within VG.R_RADIUS takes TotalPercentHealth of its missing
-- health on top, all take TotalDamage, the others are knocked away. Casting it ends a possession.
function VG.heartbreaker(T, ctx)
    local player, r = ctx.player, ctx.rank
    local at = T.room():FindFreeTilePosition(T.room():GetClampedPosition(ctx.point, 20), 0)
    VG.unpossess(T, true)
    T.vo("vo_Viego_ViegoR_cast3D", 0.6)
    T.play("sfx_Viego_ViegoR_cast", 0.8)
    player.Position = at
    T.playAction("viego_spell4_landing", 1, ctx.dir, true)
    T.vfx("Viego_R_Swipe", { pos = at, dir = ctx.dir })
    T.play("sfx_Viego_ViegoR_hitlocation", 0.8)
    local list, worst, low = {}, nil, 2
    for _, e in ipairs(T.enemiesNear(at, T.lu(VG.R_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            list[#list + 1] = e
            local hp, mx = T.leagueHp(e)
            if hp / math.max(1, mx) < low then worst, low = e, hp / math.max(1, mx) end
        end
    end
    for _, e in ipairs(list) do
        local dmg = T.calc(D.R, "TotalDamage", r)
        if e == worst then
            local hp, mx = T.leagueHp(e)
            dmg = dmg + T.calc(D.R, "TotalPercentHealth", r) / 100 * (mx - hp)
            T.slow(e, D.R.dv.SlowPercent, D.R.dv.SlowDuration)
            T.vfx("Viego_R_Tar_Kill", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Viego_ViegoR_Execution_hit", 0.9)
        else
            T.vfx("Viego_R_Tar_Secondary", { follow = e, height = T.midHeight(e) })
            T.knockback(e, at, math.max(0, VG.R_KNOCK - e.Position:Distance(at) / T.LU))
        end
        T.damage(player, e, dmg, "physical", true)
        VG.mark(T, e)
        VG.p(T).hurt[GetPtrHash(e)] = T.frame()
    end
    if #list > 0 then T.play("sfx_Viego_ViegoRCast_hit", 0.7) end
end

-- Sovereign's Domination: an enemy he hurt within TakedownWindow leaves a wraith for SoulDuration. Taking it (he
-- walks into it: InvulnTimeWhileAttackingSoul to reach in, unable to act) heals PercentHealthHeal of its max health and
-- possesses it for TransformDuration: its champion's model, attacks and basic abilities (free, their own cooldowns),
-- and a free Heartbreaker after LockoutTime. Heartbreaker or the time running out ends it.
function VG.onKill(T, player, npc)
    if npc.isGrid then return end
    local s = VG.p(T)
    local h = GetPtrHash(npc)
    if not s.hurt[h] or T.frame() - s.hurt[h] > T.frames(D.passive.dv.TakedownWindow) then return end
    s.hurt[h] = nil
    local src = VG.ultOf(npc)
    local def = T.kitDef(src)
    if not def then return end
    local _, mx = T.leagueHp(npc)
    local an = def.anims or {}
    local pet = T.pet({ model = src, pos = npc.Position, seconds = D.passive.dv.SoulDuration, ms = 0, range = 0,
        anims = { idle = an.idle, run = an.idle, attacks = { an.idle }, death = an.idle, dormant = an.idle }, lens = an.len })
    pet.dormant = true
    s.wraiths[#s.wraiths + 1] = { src = src, pet = pet, pos = npc.Position, maxHp = mx, left = T.frames(D.passive.dv.SoulDuration),
        fx = T.vfx("Viego_P_Timer", { pos = npc.Position, track = D.passive.dv.SoulDuration }),
        fx2 = T.vfx("Viego_P_Indicator", { pos = npc.Position, track = D.passive.dv.SoulDuration }) }
    T.play("sfx_Viego_ViegoPWarning_buffactivate", 0.5)
end
function VG.wraithTick(T, player)
    local s = VG.p(T)
    for i = #s.wraiths, 1, -1 do
        local w = s.wraiths[i]
        w.left = w.left - 1
        if not s.taking and not T.dashing() and player.Position:Distance(w.pos) <= T.lu(VG.TOUCH) + 20 then
            table.remove(s.wraiths, i)
            VG.take(T, player, w)
        elseif w.left <= 0 then
            T.vfx("Viego_P_Spirit_TimerOut", { pos = w.pos })
            VG.dropWraith(T, w)
            table.remove(s.wraiths, i)
        end
    end
end
function VG.dropWraith(T, w)
    T.vfxStop(w.fx); T.vfxStop(w.fx2)
    w.pet.gone = true
    local l = T.pets()
    for i = #l, 1, -1 do if l[i] == w.pet then table.remove(l, i) end end
end
function VG.take(T, player, w)
    local s = VG.p(T)
    s.taking = true
    VG.interrupt(T)
    T.vfx("Viego_P_Windup", { model = true })
    T.play("sfx_Viego_ViegoP_cast", 0.8)
    T.channel({ key = "P", seconds = D.passive.dv.InvulnTimeWhileAttackingSoul, lock = true, anim = "viego_passive_attack",
        onEnd = function(T, ch, reason)
            s.taking = false
            VG.dropWraith(T, w)
            T.vfx("Viego_P_Tar", { pos = w.pos })
            T.play("sfx_Viego_ViegoP_hit", 0.8)
            VG.possess(T, player, w)
        end })
end
local SAVE = { "Q", "W", "E" }
function VG.possess(T, player, w)
    local s = VG.p(T)
    VG.unpossess(T, false)
    local def = T.kitDef(w.src)
    local K = T.state()
    -- the kit's own state, which its abilities' code reads
    if def.hooks and def.hooks.reset then
        local fake = setmetatable({ p = {} }, { __index = K })
        pcall(def.hooks.reset, T, fake)
        for k, v in pairs(fake.p) do if K.p[k] == nil then K.p[k] = v end end
    end
    local form = { src = w.src, def = def, left = T.frames(D.passive.dv.TransformDuration), saved = {}, at = T.frame() }
    for _, k in ipairs(SAVE) do
        form.saved[k] = { sp = D[k], cd = K.s[k].cd, recast = K.s[k].recast }
        local sp = {}
        for f, v in pairs(def[k]) do sp[f] = v end
        sp.cost, sp.borrowed = 0, w.src
        D[k] = sp
        K.s[k].cd, K.s[k].recast = 0, nil
    end
    form.saved.R = K.s.R.cd
    K.s.R.cd = T.frames(D.R.dv.LockoutTime)   -- a free Heartbreaker
    local an = def.anims or {}
    form.body = T.pet({ model = w.src, pos = player.Position, seconds = 1e7, ms = 0, range = 0,
        anims = { idle = an.idle, run = an.run, attacks = { an.idle }, death = an.idle, dormant = an.idle }, lens = an.len })
    form.body.dormant = true
    form.runSpeed = an.runSpeed or 345
    s.form = form
    T.heal(player, T.calc(D.passive, "PercentHealthHeal", 1) / 100 * w.maxHp)
    T.vfx("Viego_P_Cas", { model = true })
    T.vfx("Viego_P_Cas_Chest", { model = true })
    s.crown = T.vfx("Viego_P_Crown", { model = true, track = D.passive.dv.TransformDuration })
    T.buff("dominion", { ms = D.passive.dv.MoveSpeedPercent, seconds = D.passive.dv.TransformDuration })
end
function VG.unpossess(T, byR)
    local s = VG.p(T)
    local form = s.form
    if not form then return end
    s.form = nil
    local K = T.state()
    local gone = T.frame() - form.at
    for _, k in ipairs(SAVE) do
        local sv = form.saved[k]
        D[k] = sv.sp
        K.s[k].cd, K.s[k].recast = math.max(0, sv.cd - gone), nil
    end
    -- Heartbreaker: its own cooldown resumes (LockoutTime at least if this cast ended it)
    local rcd = math.max(0, form.saved.R - gone)
    if byR then K.s.R.cd = math.max(rcd, T.frames(D.R.dv.LockoutTime)) else K.s.R.cd = math.max(K.s.R.cd, rcd) end
    form.body.gone = true
    local l = T.pets()
    for i = #l, 1, -1 do if l[i] == form.body then table.remove(l, i) end end
    T.vfxStop(s.crown); s.crown = nil
    T.endBuff("dominion")
    T.play("sfx_Viego_ViegoPassiveTransform_OnBuffDeactivate", 0.7)
end
function VG.formTick(T, player)
    local s = VG.p(T)
    local f = s.form
    if not f then return end
    f.left = f.left - 1
    local hooks = f.def.hooks or {}
    if hooks.tick then pcall(hooks.tick, T, player) end   -- their abilities' own upkeep (spins, empowered attacks)
    local c = f.body
    c.pos, c.dormant, c.left = player.Position, true, 1e7
    local v = player.Velocity
    local moving = v:Length() > 0.6
    local an = f.def.anims or {}
    c.o.anims.dormant = moving and an.run or an.idle
    local face = T.S.attackTarget and alive(T.S.attackTarget) and (T.S.attackTarget.Position - player.Position) or (moving and v or nil)
    if face and face:Length() > 0.1 then c.yaw = math.atan(face.X, face.Y) end
    if f.left <= 0 then VG.unpossess(T, false) end
end
function VG.bodyPlay(T, anim)
    local f = VG.p(T).form
    if f and anim then f.body.anim, f.body.time, f.body.flags = anim, 0, 2 end
end

local kit = T.define("viego", {
    base = { hp = 630, hpLvl = 109, regen = 7, regenLvl = 0.7, ad = 57, adLvl = 4, armor = 34, armorLvl = 4.6, mr = 32, mrLvl = 2.05, ms = 345, range = 200, as = 0.658, asLvl = 0.0275, windupOffset = 0 },
    anims = {
        idle = "viego_idle1", run = "viego_run", death = "viego_death", runSpeed = 345,   -- the run clip measured no feet: his base speed
        spawn = "viego_respawn",   -- played in the recall arrival beam
        len = {
            knockup = 1.03, knockup_start = 0.43, stun = 1.03, viego_attack1 = 2.73,
            viego_attack1_torun = 0.97, viego_attack1_towalk = 0.87, viego_attack2 = 2.5, viego_attack2_torun = 1.37,
            viego_attack2_towalk = 1.33, viego_attack_close = 3, viego_attackclose_torun = 0.63, viego_attackclose_towalk = 0.9,
            viego_channel = 1.37, viego_channel_windup = 1.37, viego_crit = 2.67, viego_crit2 = 2.67,
            viego_dance_intro = 0.3, viego_dance_loop = 2.83, viego_death = 3.7, viego_double_attacks_1 = 0.3,
            viego_double_attacks_2 = 0.33, viego_double_attacks_2_toidle = 2.4, viego_double_attacks_2_torun = 1.3, viego_double_attacks_2_towalk = 1.37,
            viego_idle1 = 2.03, viego_idle2 = 6.7, viego_idlein = 5.97, viego_idlein_forwalk = 6,
            viego_idlein_into_homeguard = 0.73, viego_joke = 6.2, viego_laugh = 5.93, viego_passive_attack = 1.67,
            viego_passive_attack2 = 1.67, viego_passive_ranged_attack = 1.33, viego_recall = 8.7, viego_respawn = 2.4,
            viego_run = 0.9, viego_run_homeguard = 1.23, viego_run_variation = 3.5, viego_runin = 1.27,
            viego_runtowalk = 1.2, viego_spell1 = 1.33, viego_spell1_toidle = 1.47, viego_spell1_torun = 0.97,
            ["viego_spell1_torun_-180"] = 0.97, ["viego_spell1_torun_-90"] = 0.97, viego_spell1_torun_180 = 0.97, viego_spell1_torun_90 = 0.97,
            viego_spell1_towalk = 0.97, ["viego_spell1_towalk_-180"] = 0.97, ["viego_spell1_towalk_-90"] = 0.97, viego_spell1_towalk_180 = 0.97,
            viego_spell1_towalk_90 = 0.97, viego_spell2_charge = 3.03, viego_spell2_charge_move = 3.03, viego_spell2_charge_move_torun = 1.2,
            viego_spell2_charge_move_towalk = 1.33, viego_spell2_charge_toidle = 1.03, viego_spell2_dash = 0.5, viego_spell2_dash_toidle = 1.3,
            viego_spell2_dash_torun = 1.5, viego_spell2_dash_towalk = 1.5, viego_spell3 = 0.63, ["viego_spell3_-180"] = 0.63,
            ["viego_spell3_-90"] = 0.63, viego_spell3_180 = 0.63, viego_spell3_90 = 0.63, viego_spell3_run = 0.9,
            viego_spell3_toidle = 2.5, viego_spell3_tospell3run = 0.37, viego_spell4 = 0.6, viego_spell4_hit = 0.33,
            viego_spell4_hit_toidle = 1.7, viego_spell4_hit_torun = 1.3, viego_spell4_hit_towalk = 1.47, viego_spell4_landing = 0.2,
            viego_spell4_landing_torun = 1.47, viego_spell4_landing_towalk = 1.6, viego_spell4_landingtoidle = 1.5, viego_taunt_intro = 3.37,
            viego_taunt_loop = 1.7, viego_walk = 1.03, viego_walkin = 1.37,
        },
        impact = { viego_attack1 = 8, viego_attack2 = 8, viego_attack_close = 8, viego_crit = 8, viego_crit2 = 8 },   -- castFrame
    },
    attack = {
        anims = { "viego_attack1", "viego_attack2", "viego_attack_close" }, crit = "viego_crit",
        snd = { "sfx_Viego_ViegoBasicAttack", "sfx_Viego_ViegoBasicAttack2", "sfx_Viego_ViegoBasicAttack3" },
        hit = "Viego_BA_Tar_01",
    },
    greet = "vo_Viego_Move2DFirst",
    killVo = "vo_Viego_Kill3DGeneral",
    -- Sovereign's Domination: wraiths VG.onKill / VG.wraithTick, VG.take, VG.possess / VG.formTick / VG.unpossess
    passive = {
        name = "Sovereign's Domination",
        dv = { MoveSpeedPercent = 0.1, TransformDuration = 10, BaseHealPercent = 2, TakedownWindow = 3, InvulnTimeWhileAttackingSoul = 1, SoulDuration = 8 },
        calc = {
            PercentHealthHeal = function(T, v, c) return v("BaseHealPercent") + 0.025 * T.bonusAd() + 0.02 * T.ap() + 5 * T.bonusAs() + 0.004 * T.bonusHp() end,
        },
        text = function(T) local f = VG.p(T).form; return f and tostring(math.ceil(f.left / T.FPS)) or "" end,
        tip = "An enemy Viego damaged within {TakedownWindow} seconds before it dies leaves a wraith for {SoulDuration} seconds (each kind of enemy is one of twelve champions). Walking into it, Viego reaches into the wraith for {InvulnTimeWhileAttackingSoul} second, heals {PercentHealthHeal}% of its max Health and possesses it for {TransformDuration} seconds: he takes that champion's form, attacks and basic Abilities (no cost), gains {MoveSpeedPercent*100}% Move Speed, and Heartbreaker is ready after {LockoutTime} seconds. Casting Heartbreaker ends the possession.",
    },
    -- Blade of the Ruined King: the thrust VG.thrust, the on-hit and second strike VG.onHit, the marks VG.mark
    Q = {
        name = "Blade of the Ruined King", spell = "ViegoQ",
        kind = "custom",
        cd = { 5, 5, 4.5, 4, 3.5, 3, 3 }, cast = 0.25, anim = "viego_spell1", range = 600, width = 70,   -- ViegoQ mLineWidth (centre to edge)
        snd = { cast = false, hit = false },
        dv = { Damage = { 10, 25, 40, 55, 70, 85, 100 }, ActiveADRatio = 0.7, ActiveCritMod = 0.6, PercentHealthOnHit = { 1, 2, 3, 4, 5, 6, 7 }, MinDamageOnHit = { 5, 10, 15, 20, 25, 30, 35 }, MonsterCapOnHit = 80, RectangleRange = 600, RectangleWidth = 125, HealModVsMinions = 1, HealModVsMonsters = 1.25, HealModVsChamps = 1.5, MarkDuration = 4, HealthCritMod = 0.7, SecondAttackAPRatio = 0.15 },
        calc = {
            TotalDamage = function(T, v, c) return (v("Damage") + v("ActiveADRatio") * T.totalAd()) * ((1 + (v("ActiveCritMod") * T.crit()) * ((1 * (1 + T.critDamage()) + -1)))) end,
            SecondAttackDamage = function(T, v, c) return 0.2 * T.totalAd() + v("SecondAttackAPRatio") * T.ap() end,
            TotalPercentHealthOnHit = function(T, v, c) return (v("PercentHealthOnHit")) * (0.01) end,
        },
        pct = { TotalPercentHealthOnHit = true },
        dmg = { calc = "TotalDamage", type = "physical" },
        fire = function(T, ctx) VG.thrust(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Spectral Maw: the charge VG.charge, the recast VG.release
    W = {
        name = "Spectral Maw", spell = "ViegoW",
        kind = "self", cdAfter = true,
        cd = 8,
        snd = { cast = false, hit = false },
        dv = { Damage = { 25, 80, 135, 190, 245, 300, 355 }, StunMultPercent = 4, StunDuration = 0.25, MaxStunTT = 1.25, DashDistance = 300, DashSpeed = 1000, MinMissileRange = 500, MaxBonusMissileRange = 400, SelfSlowPercent = 0.1, MaxChargeTime = 3, CDWheninterrupted = 3, APRatio = 1 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        fire = function(T, ctx) VG.charge(T, ctx) end,
        recast = function(T, rc, player, aim) return VG.release(T, player, aim) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Harrowed Path: VG.path, the mist VG.mistTick
    E = {
        name = "Harrowed Path", spell = "ViegoE",
        kind = "custom",
        cd = { 14, 14, 12, 10, 8, 6, 6 }, anim = "viego_spell3", range = 775,
        snd = { cast = false, hit = false },
        dv = { MistDuration = 8, MoveSpeed = { 0.225, 0.25, 0.275, 0.3, 0.325, 0.35, 0.375 }, AttackSpeed = { 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.55 }, CamoRadius = 450, RestealthTime = 0.6, RestealthTimeAfterHittingLargeMonster = 1.5, MSAPRatio = 0.0004 },
        calc = {
            TotalMovespeed = function(T, v, c) return v("MoveSpeed") + v("MSAPRatio") * T.ap() end,
        },
        pct = { TotalMovespeed = true, AttackSpeed = true },
        fire = function(T, ctx) VG.path(T, ctx) end,
        tip = "Viego sends a wraith that shrouds the area where it lands in Mist for {MistDuration} seconds. In the Mist he gains {AttackSpeed} Attack Speed and, when he hasn't attacked or cast for {RestealthTime} seconds, Camouflage and {TotalMovespeed} Move Speed.",
    },
    -- Heartbreaker: VG.heartbreaker
    R = {
        name = "Heartbreaker", spell = "ViegoR",
        kind = "custom",
        cd = { 120, 120, 100, 80, 80, 80, 80 }, cast = 0.5, anim = "viego_spell4", range = 500,
        snd = { cast = "sfx_Viego_ViegoR_cast_warning", hit = false },
        dv = { MaxHealthDamage = { 8, 12, 16, 20, 24, 28, 32 }, SlowDuration = 0.25, SlowPercent = 0.99, LockoutTime = 1.5, KnockbackBonusRange = 100, KnockbackSpeed = 1000, KnockbackGravity = 15, ADRatio = 1.2, CritMod = 0.7 },
        calc = {
            TotalDamage = function(T, v, c) return (v("ADRatio") * T.totalAd()) * ((1 + (v("CritMod") * T.crit()) * ((1 * (1 + T.critDamage()) + -1)))) end,
            TotalPercentHealth = function(T, v, c) return v("MaxHealthDamage") + 0.05 * T.bonusAd() end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        canCast = function(T, ctx) T.vfx("Viego_R_Tell", { pos = ctx.point, track = 0.5 }); return true end,
        fire = function(T, ctx) VG.heartbreaker(T, ctx) end,
        tip = "Viego blinks to the target location and strikes the most wounded enemy there for {TotalPercentHealth}% of its missing Health plus {TotalDamage} physical damage, Slowing it by {SlowPercent*100}% for {SlowDuration} seconds. Other enemies nearby take {TotalDamage} physical damage and are knocked away. Casting it ends a possession.",
    },
    hooks = {
        reset = function(T, K)
            K.p = {}
            if VG.OWN then for k, sp in pairs(VG.OWN) do D[k] = sp end end
        end,
        onCast = function(T, ctx)
            local s = VG.p(T)
            s.acted = T.frame()
            local f = s.form
            if f and ctx.sp.borrowed then
                VG.bodyPlay(T, ctx.sp.anim)
                local h = f.def.hooks or {}
                if h.onCast then pcall(h.onCast, T, ctx) end
            end
        end,
        noCast = function(T, key) return VG.p(T).maw ~= nil and key ~= "W" and key ~= "E" end,
        speedMult = function(T) return VG.p(T).maw and (1 - VG.OWN.W.dv.SelfSlowPercent) or 1 end,
        modelScale = function(T) if VG.possessed(T) then return 0.02 end end,   -- the possessed champion (a pet) is his body
        range = function(T, player, r)
            local f = VG.p(T).form
            if f then return r - D.base.range + (f.def.base.range or D.base.range) end
            return r
        end,
        attackAnim = function(T, n, player, t)
            local s = VG.p(T)
            s.acted = T.frame()
            local f = s.form
            if not f then return end
            local at, h = f.def.attack or {}, f.def.hooks or {}
            local a, snd
            if h.attackAnim then
                local ok, a2, s2 = pcall(h.attackAnim, T, n, player, t)
                if ok then a, snd = a2, s2 end
            end
            local list = at.anims or {}
            local i = n % math.max(1, #list) + 1
            a = a or list[i]
            snd = snd or (at.snd or {})[i] or (at.snd or {})[1]
            VG.bodyPlay(T, a)
            return "viego_attack1", snd
        end,
        autoHitVfx = function(T, crit) local f = VG.p(T).form; if f and f.def.attack then return f.def.attack.hit end end,
        onAutoHit = function(T, player, t)
            VG.onHit(T, player, t)
        end,
        dealing = function(T, e, dmg) if not e.isGrid then VG.p(T).hurt[GetPtrHash(e)] = T.frame() end end,
        onKill = function(T, player, npc) VG.onKill(T, player, npc) end,
        tick = function(T, player)
            VG.markTick(T)
            VG.chargeTick(T)
            VG.mistTick(T, player)
            VG.wraithTick(T, player)
            VG.formTick(T, player)
        end,
        newRoom = function(T, player)   -- a possessed body (a pet) comes along on its own
            local s = VG.p(T)
            for _, w in ipairs(s.wraiths) do VG.dropWraith(T, w) end
            for _, m in pairs(s.marks) do T.vfxStop(m.fx) end
            s.wraiths, s.marks, s.mist, s.hurt = {}, {}, nil, {}
        end,
    },
}) D = kit.def
VG.OWN = { Q = D.Q, W = D.W, E = D.E }
