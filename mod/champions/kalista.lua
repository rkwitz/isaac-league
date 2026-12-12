-- Kalista. Numbers from ../reference/league/kalista (scripts/champ_info.py kalista), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local KA = {}
KA.DASH_SPEED = 1025                 -- wiki: 1025 with tier-1 boots (tier 0 isn't given)
KA.DASH_T = 0.8                      -- wiki: the range factor without boots
KA.Q_RANGE, KA.Q_WIDTH, KA.Q_SPEED = 1200, 40, 2400   -- wiki; width centre to edge (KalistaMysticShot mLineWidth 40)
KA.SPEAR_SEC = 4                     -- Rend: spears linger 4 s (the tooltip)
KA.W_MS = 560                        -- KalistaSpawn's bin
KA.W_LAPS = 3                        -- the tooltip: three laps
KA.W_PATH = 500                      -- the patrol's length along the cast direction (not given: a guess)
KA.W_SIGHT = 300                     -- how near an enemy must be for the ghost to see it (not given: a guess)
KA.R_HOLD = 4                        -- the tooltip: stasis for up to 4 s
KA.R_RANGE, KA.R_SPEED = 1200, 1500  -- the launch (range from the cast range; speed not given: a guess)
KA.R_RADIUS = 250                    -- enemies around the landing are knocked up (radius not given: a guess)

function KA.p(T) return T.state().p end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- Rend's spears: one per attack or Pierce, 4 s, refreshed by each new one
function KA.spear(T, e, n)
    if e.isGrid or not alive(e) then return end
    local p = KA.p(T)
    local h = GetPtrHash(e)
    local s = p.spears[h] or { e = e, n = 0 }
    p.spears[h] = s
    s.n = s.n + (n or 1)
    s.left = T.frames(KA.SPEAR_SEC)
    T.vfxStop(s.fx)
    s.fx = T.vfx(s.n <= 6 and ("Kalista_E_Spear_tar" .. s.n) or "Kalista_E_Spear_tar6", { follow = e, height = T.midHeight(e), track = KA.SPEAR_SEC })
    if s.n == 10 then T.vo("vo_Kalista_KalistaVOEHighStack_OnBuffCast", 0.5) end
end
function KA.spearTick(T)
    local p = KA.p(T)
    for h, s in pairs(p.spears) do
        s.left = s.left - 1
        if s.left <= 0 or not alive(s.e) then T.vfxStop(s.fx); p.spears[h] = nil end
    end
end

-- Rend: rip every spear out
function KA.rend(T, ctx)
    local p, sp, r, player = KA.p(T), ctx.sp, ctx.rank, ctx.player
    T.play("sfx_Kalista_KalistaExpunge_cast", 0.9)
    local killed = false
    for h, s in pairs(p.spears) do
        local e = s.e
        if alive(e) and e.Position:Distance(player.Position) <= T.lu(sp.range) then
            local dmg = T.calc(sp, "NormalDamage", r) + T.calc(sp, "AdditionalDamage", r) * (s.n - 1)
            T.damage(player, e, dmg, "physical")
            T.slow(e, T.calc(sp, "TotalSlowAmount", r), sp.dv.SlowDuration)
            T.vfx("Kalista_E_Spear_out" .. math.min(9, s.n), { follow = e, height = T.midHeight(e) })
            if not alive(e) then killed = true end
        end
        T.vfxStop(s.fx)
        p.spears[h] = nil
    end
    T.vfx("Kalista_E_Spear_Out_Sound", { model = true })
    if killed then
        T.state().s.E.cd = 0
        T.restoreMana(T.val(sp.dv.ManaRefund, r))
    end
end

-- Soul-Marked: with no Oathsworn in Isaac she is her own (ally-only effects land on the champion): her second attack
-- on a target within MarkDuration deals the max-health damage; PerTargetCooldown per target
function KA.soulMark(T, player, t)
    if t.isGrid or T.rank("W") <= 0 then return end
    local p, sp, r = KA.p(T), D.W, T.rank("W")
    local h = GetPtrHash(t)
    local m = p.marks[h]
    local now = T.frame()
    if m and m.cd > now then return end
    if m and m.until_ >= now then
        p.marks[h] = { cd = now + T.frames(sp.dv.PerTargetCooldown), until_ = 0 }
        T.maxHpDamage(player, t, T.val(sp.dv.MaxHealthDamage, r), "magic", T.val(sp.dv.MaximumMonsterDamage, r))
        T.play(T.isChampion(t) and "sfx_Kalista_KalistaCoopStrikeProc_hit_champ" or "sfx_Kalista_KalistaCoopStrikeProc_hit_minion", 0.7)
        T.vfx("Kalista_P_LinkIcon", { follow = t, height = T.midHeight(t) + 40 })
    else
        p.marks[h] = { cd = 0, until_ = now + T.frames(sp.dv.MarkDuration) }
    end
end

-- Martial Poise: a move order given during the wind-up becomes a hop toward it as the spear leaves
function KA.hop(T, player, aimDir, base, back)
    local mt = T.S.moveTarget
    if not mt or T.dashing() then return end
    local d = mt - player.Position
    if d:Length() < 10 then return end
    d = d:Normalized()
    aimDir = aimDir or d
    local cos = math.max(-1, math.min(1, d:Dot(aimDir)))
    local th = math.acos(cos)
    local units
    if base == "Q" then units = cos < -0.7 and 300 or 150 + 150 * math.sin(th)
    else units = cos < -0.7 and 225 or (175 + 125 * math.sin(th)) * KA.DASH_T end
    -- the dash clip by angle from the attack direction
    local cross = aimDir.X * d.Y - aimDir.Y * d.X
    local deg = math.deg(th)
    local tag = deg < 45 and "0" or (deg > 135 and "180" or (cross > 0 and "90" or "-90"))
    T.playAction((base == "Q" and "kalista_spell1_dash_" or "kalista_attack1_dash_") .. tag)
    T.play("sfx_Kalista_KalistaBasicAttack_dash", 0.6)
    T.vfx("Kalista_Z_Jump_Buff", { model = true })
    T.dash({ player = player, dir = d }, player.Position + d * T.lu(units), KA.DASH_SPEED,
        { onEnd = function(T, c, pos) T.vfx("Kalista_Z_Jump_Land", { pos = pos }) end })
end

-- Pierce: the first enemy hit takes it; a kill lets it fly on, carrying that enemy's spears
function KA.pierce(T, ctx)
    local p, sp, r, player = KA.p(T), ctx.sp, ctx.rank, ctx.player
    local carry = 0
    local m
    T.play("sfx_Kalista_KalistaMysticShotMisTrue_OnMissileLaunch", 0.8)
    m = T.launch(ctx, { dir = ctx.dir, range = KA.Q_RANGE, speed = KA.Q_SPEED, width = KA.Q_WIDTH, pierce = true, height = 70,
        vfx = "Kalista_Q_mis",
        spec = { onHit = function(T, c, e)
            if m.done or not T.validTarget(e) then return end
            local h = GetPtrHash(e)
            local had = p.spears[h] and p.spears[h].n or 0
            T.damage(player, e, T.calc(sp, "TotalDamage", r), "physical")
            T.vfx("Kalista_Q_tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Kalista_KalistaMysticShotMisTrue_hit", 0.8)
            if alive(e) then
                KA.spear(T, e, 1 + carry)
                m.done = true
                m.left = 0
            else
                carry = carry + had
            end
        end } })
    KA.hop(T, player, ctx.dir, "Q")
end

-- Sentinel: a ghost that walks out and patrols back and forth along the cast direction (3 laps); it sees enemies
function KA.sentinel(T, ctx)
    local p, player = KA.p(T), ctx.player
    local a = player.Position + ctx.dir * T.lu(100)
    local b = T.room():GetClampedPosition(ctx.point, 20)
    local c = T.room():GetClampedPosition(b + ctx.dir * T.lu(KA.W_PATH), 20)
    local pet = T.pet({ model = "kalista_sentinel", pos = a, seconds = 120, ms = 0, fixed = true, range = 0,
        lens = { kalistaspawn_detect = 13 / 30, kalistaspawn_death = 44 / 30 },
        anims = { idle = "kalistaspawn_run", run = "kalistaspawn_run", attacks = { "kalistaspawn_run" }, death = "kalistaspawn_death",
                  dormant = "kalistaspawn_run" },
        tick = function(T, pet) KA.sentinelTick(T, pet) end })
    pet.dormant = true
    pet.way = { b, c }
    pet.leg, pet.legs = 0, KA.W_LAPS * 2 + 1   -- out to the path, then back and forth
    pet.seen = {}
    T.petVfx(pet, "Kalista_W_Glow", 120)
    T.play("sfx_KalistaW_OnBuffActivate", 0.6)
end
function KA.sentinelTick(T, pet)
    local goal = pet.way[(pet.leg % 2 == 0) and 1 or 2]
    if pet.leg == 0 then goal = pet.way[1] end
    local d = goal - pet.pos
    local len = d:Length()
    local step = KA.W_MS * T.LU / T.FPS
    if len <= step then
        pet.pos = goal
        pet.leg = pet.leg + 1
        if pet.leg >= pet.legs then T.petEnd(pet) end
    else
        pet.pos = pet.pos + d * (step / len)
        pet.yaw = math.atan(d.X, d.Y)
    end
    for _, e in ipairs(T.enemiesNear(pet.pos, T.lu(KA.W_SIGHT))) do
        local h = GetPtrHash(e)
        if not e.isGrid and T.validTarget(e) and not pet.seen[h] then
            pet.seen[h] = true
            T.vfx("Kalista_W_Alerted", { follow = e, height = T.midHeight(e) + 60 })
            T.play("sfx_Kalista_KalistaWSeesEnemy_alerted", 0.5)
        end
    end
end

-- Fate's Call on herself (no Oathsworn): stasis for up to 4 s, then she launches at the cursor, stopping at the first
-- enemy and knocking up those around her
function KA.launch(T, player, aim)
    local p, r = KA.p(T), T.rank("R")
    p.stasis = false
    T.vfxStop(p.rFx); p.rFx = nil
    local d = aim - player.Position
    local len = math.min(d:Length(), T.lu(KA.R_RANGE))
    d = len > 1 and d:Normalized() or Vector(1, 0)
    T.play("sfx_Kalista_KalistaRMis_OnMissileLaunch", 0.8)
    T.vo("vo_Kalista_KalistaRMis_cast3D", 0.5)
    T.playAction("kalista_spell4_throw")
    local ctx = { player = player, dir = d, key = "R", sp = D.R, rank = r, hits = {} }
    local function land(pos)
        T.vfx("Kalista_R_AOE", { pos = pos })
        T.play("sfx_Kalista_KalistaRMis_hit", 0.9)
        for _, e in ipairs(T.enemiesNear(pos, T.lu(KA.R_RADIUS))) do
            if not e.isGrid and T.validTarget(e) then
                T.knockUp(e, T.val(D.R.dv.KnockupDuration, r))
                T.vfx("Kalista_R_Tar", { follow = e, height = T.midHeight(e) })
            end
        end
    end
    -- stop at the first enemy in the way
    local first = T.firstInLine(player.Position, d, len, T.lu(60))
    local to = player.Position + d * len
    if first then to = first.Position - d * (first.Size + player.Size + 5) end
    T.vfx("Kalista_R_Knockup_Trail", { model = true })
    T.dash(ctx, to, KA.R_SPEED, { onEnd = function(T, c, pos) land(pos) end })
end

local kit = T.define("kalista", {
    base = { hp = 560, hpLvl = 114, regen = 4, regenLvl = 0.75, ad = 57, adLvl = 4.75, armor = 24, armorLvl = 5.2, mr = 33, mrLvl = 1.1, ms = 330, range = 525, as = 0.694, asLvl = 0.045, windupOffset = 0.06 },
    mana = { 300, 45, 1.26, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "kalista_idle1", run = "kalista_run1", death = "kalista_death", runSpeed = 267.3,   -- the run clip's own speed (feet) x skin scale
        spawn = "kalista_recall_winddown",   -- played in the recall arrival beam
        len = {
            kalista_attack1 = 1.87, ["kalista_attack1_-180"] = 2.03, ["kalista_attack1_-90"] = 2.03, kalista_attack1_180 = 2.03,
            kalista_attack1_90 = 2.03, ["kalista_attack1_dash2idle_-180"] = 6.17, ["kalista_attack1_dash2idle_-90"] = 6.23, kalista_attack1_dash2idle_0 = 6.1,
            kalista_attack1_dash2idle_180 = 6.17, kalista_attack1_dash2idle_90 = 6.3, ["kalista_attack1_dash2run_-180"] = 0.43, ["kalista_attack1_dash2run_-90"] = 0.43,
            kalista_attack1_dash2run_0 = 0.27, kalista_attack1_dash2run_180 = 0.43, kalista_attack1_dash2run_90 = 0.43, ["kalista_attack1_dash_-180"] = 0.37,
            ["kalista_attack1_dash_-90"] = 0.37, kalista_attack1_dash_0 = 0.37, kalista_attack1_dash_180 = 0.37, kalista_attack1_dash_90 = 0.37,
            kalista_channel_loop = 1.3, kalista_channel_wndup = 1.67, kalista_dance = 7.87, kalista_death = 4.37,
            kalista_idle1 = 3.03, kalista_idle1_alt_a = 6.03, kalista_idle1_alt_b = 6.73, kalista_idle1_in = 5.07,
            kalista_invocation = 5.8, kalista_invocation_loop = 5.03, kalista_joke = 6.2, kalista_laugh = 2.7,
            kalista_recall = 8.7, kalista_recall_leadout = 2.7, kalista_recall_winddown = 4.7, kalista_run1 = 1.63,
            kalista_run1_alt_c = 3.23, kalista_run1_alt_d = 2.43, kalista_run2 = 1.03, kalista_run_haste = 2.63,
            kalista_run_injured = 2.03, kalista_spell1 = 0.93, kalista_spell1_2idle = 3.5, ["kalista_spell1_dash_-180"] = 0.67,
            ["kalista_spell1_dash_-90"] = 0.67, kalista_spell1_dash_0 = 0.67, kalista_spell1_dash_180 = 0.67, kalista_spell1_dash_90 = 0.67,
            kalista_spell2 = 1.93, kalista_spell3 = 1.03, kalista_spell3_move = 0.53, kalista_spell4_call = 1.03,
            kalista_spell4_throw = 1.03, kalista_spell4_throw2idle = 0.37, kalista_stun = 1.4, kalista_taunt = 3.87,
        },
        impact = { kalista_attack1 = 17 },   -- castFrame
    },
    attack = {
        anims = { "kalista_attack1" }, crit = "kalista_attack1",
        snd = { "sfx_Kalista_KalistaBasicAttack" },
        missile = { vfx = "Kalista_BA_Spear_mis", speed = 2600 },
        hit = "Kalista_BA_Cold_hit", critHit = "Kalista_BA_Hot_hit",
    },
    greet = "vo_Kalista_Move2DFirst",
    killVo = "vo_Kalista_Kill3DGeneral",
    -- Martial Poise: a move order during an attack's wind-up (which it can't cancel) or Pierce's cast is a hop toward
    -- it, longer the more sideways (KA.hop; the wiki's (175 + 125 sin θ) x 0.8, 225 backwards; Pierce 150 + 150 sin θ)
    passive = {
        name = "Martial Poise",
        dv = { DashSpeedDivisor = 1.5, GameModeInteger = 1, ModesASCap = 6, ModesAStoADRatio = 0.7 },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Pierce: a spear at the first enemy; a kill lets it fly on, carrying that enemy's Rend spears (KA.pierce)
    Q = {
        name = "Pierce", spell = "KalistaMysticShot",
        kind = "line",
        cd = 9, cost = { 60, 65, 70, 75, 80, 85 }, cast = 0.25, anim = "kalista_spell1", range = 1200, width = 40, speed = 2400,
        vfx = { cast = "Kalista_Q_mis_Precast" },
        snd = { hit = false, mis = false },
        vo = "vo_Kalista_KalistaMysticShot_cast3D", voChance = 0.3,
        dv = { BaseDamage = { -55, 10, 75, 140, 205, 270, 335 }, TotalADRatio = 1.05 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("TotalADRatio") * T.totalAd() end,
        },
        fire = function(T, ctx) KA.pierce(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Sentinel: passive Soul-Marked (KA.soulMark: she is her own Oathsworn), active a patrolling ghost (KA.sentinel)
    W = {
        name = "Sentinel", spell = "KalistaW",
        kind = "custom",
        cd = 30, cost = 0, cast = 0.5, anim = "kalista_spell2", range = 1400, radius = 160,
        charges = 2, chargeCd = "AmmoRechargeTooltip",
        vfx = { cast = "Kalista_W_Avatar" },
        snd = { hit = false },
        vo = "vo_Kalista_KalistaW_cast3D", voChance = 0.3,
        dv = { MarkDuration = 4, MaximumMonsterDamage = { 75, 100, 125, 150, 175, 200, 225 }, MaxHealthDamage = { 0.08, 0.1, 0.12, 0.14, 0.16, 0.18, 0.2 }, PerTargetCooldown = 10, AmmoRechargeTooltip = { 100, 90, 80, 70, 60, 50, 40 }, Effect1Amount = 80, Effect3Amount = { 100, 125, 150, 175, 200, 225, 250 }, Effect4Amount = { 100, 90, 80, 70, 60, 50, 40 }, Effect6Amount = { 50, 75, 100, 125, 150, 175, 200 }, Effect7Amount = 10, AmmoRechargeTime = { 100, 90, 80, 70, 60, 50, 50 } },
        fire = function(T, ctx) KA.sentinel(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Rend: spears from her attacks and Pierce linger 4 s; ripping them out hurts more per spear and slows; a kill
    -- resets the cooldown and refunds ManaRefund (KA.spear / KA.rend)
    E = {
        name = "Rend", spell = "KalistaExpungeWrapper",
        kind = "self",
        cd = { 10.5, 10, 9.5, 9, 8.5, 8, 7.5 }, cost = 30, cast = 0.25, anim = "kalista_spell3", range = 1000,
        snd = { hit = false },
        vo = "vo_Kalista_KalistaExpunge_cast3D", voChance = 0.3,
        canCast = function(T, ctx) return next(KA.p(T).spears) ~= nil end,
        dv = { EpicMonsterDamageMod = 0.5, BaseDamage = { -5, 5, 15, 25, 35, 45, 55 }, MaxSpears = 254, AdditionalBaseDamage = { 0, 7, 14, 21, 28, 35, 42 }, ManaRefund = { 5, 10, 15, 20, 25, 30, 35 }, SlowAmount = { 0.02, 0.1, 0.18, 0.26, 0.34, 0.42, 0.5 }, SlowDuration = 2, AdditionalADRatio = { 0.125, 0.2, 0.275, 0.35, 0.425, 0.5, 0.575 }, FakedCooldown = { 10.5, 10, 9.5, 9, 8.5, 8, 7.5 }, APRatio = 0.65, SlowAPRatio = 0.0005, BaseADRatio = 0.7, AdditionalAPRatio = 0.5, Effect7Amount = 2 },
        calc = {
            NormalDamage = function(T, v, c) return v("BaseDamage") + v("BaseADRatio") * T.totalAd() + v("APRatio") * T.ap() end,
            AdditionalDamage = function(T, v, c) return v("AdditionalBaseDamage") + v("AdditionalADRatio") * T.totalAd() + v("AdditionalAPRatio") * T.ap() end,
            TotalSlowAmount = function(T, v, c) return v("SlowAmount") + v("SlowAPRatio") * T.ap() end,
        },
        pct = { TotalSlowAmount = true },
        fire = function(T, ctx) KA.rend(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Fate's Call on herself: stasis up to 4 s; recast (or the 4 s ending) launches her at the cursor (KA.launch)
    R = {
        name = "Fate's Call", spell = "KalistaRx",
        kind = "self",
        cd = { 160, 160, 140, 120, 100, 80, 60 }, cost = 100, cast = 0.25, anim = "kalista_spell4_call", range = 1200,
        snd = { cast = "sfx_Kalista_KalistaRx_OnCast", hit = false },
        vo = "vo_Kalista_KalistaVORNormal_OnBuffCast", voChance = 0.8,
        dv = { KnockupDuration = { 0, 1, 1.5, 2, 0, 0, 0 }, Effect2Amount = { 0, 1, 1.5, 2, 0, 0, 0 }, Effect3Amount = { 0, 40, 60, 80, 0, 0, 0 } },
        fire = function(T, ctx)
            local p, player = KA.p(T), ctx.player
            p.stasis = true
            p.rFx = T.vfx("Kalista_R_Charged_Sphere", { model = true, track = KA.R_HOLD })
            T.play("sfx_Kalista_KalistaRVFX_OnBuffActivate", 0.7)
            T.state().s.R.recast = { left = T.frames(KA.R_HOLD), text = "R" }
            T.channel({ seconds = KA.R_HOLD, lock = true, anim = "kalista_channel_loop", key = "R",
                onEnd = function(T, c, reason)
                    if KA.p(T).stasis then
                        T.state().s.R.recast = nil
                        KA.launch(T, player, T.mouse())
                    end
                end })
        end,
        recast = function(T, rc, player, aim)
            if not KA.p(T).stasis then return false end
            T.state().s.R.recast = nil
            KA.p(T).stasis = false
            T.endChannel("launch")
            KA.launch(T, player, aim)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { spears = {}, marks = {}, stasis = false } end,
        keepSwing = function(T, sw) return T.S.attackTarget == nil end,
        autoMissile = function(T, sw)
            local player = T.player()
            local dir = sw.target and (sw.target.Position - player.Position) or nil
            if dir and dir:Length() > 1 then dir = dir:Normalized() else dir = nil end
            KA.hop(T, player, dir, "A")
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid then return end
            KA.spear(T, t, 1)
            KA.soulMark(T, player, t)
        end,
        -- in stasis nothing touches her
        ignoreHit = function(T) return KA.p(T).stasis end,
        tick = function(T, player) KA.spearTick(T) end,
        newRoom = function(T)
            local p = KA.p(T)
            p.spears, p.marks = {}, {}
        end,
    },
}) D = kit.def
