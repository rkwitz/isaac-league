-- Quinn. Numbers from ../reference/league/quinn (scripts/champ_info.py quinn), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local QU = {}
QU.MARK_RANGE = 1000                 -- Valor marks an enemy this near her (the wiki: "nearby"; not given: a guess)
QU.MARK_RETRY = 1                    -- the wiki: with no Harrier target for 1 s Valor marks a nearby enemy
QU.E_DASH, QU.E_BACK, QU.E_BACK_SPEED = 2500, 525, 1200   -- the wiki: Vault's 2500 dash, then a 525 leap back
QU.E_KNOCK = 100                     -- the wiki's "very short distance" (a guess)
QU.R_CHANNEL, QU.R_CANCEL = 2, 0.5   -- the wiki: a 2 s channel, cancellable from 0.5 s
QU.R_RADIUS = 700                    -- QuinnRFinale's castRadius

function QU.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end
function QU.valor(T) return QU.p(T).valor ~= nil end

-- Harrier: Valor marks an enemy (the weakest near her) whenever none is marked and the 7 s cooldown is up; abilities
-- mark too. Her next attack on a marked enemy deals BonusDamage and gives Heightened Senses' speed
function QU.mark(T, e, sec)
    local p = QU.p(T)
    if e.isGrid or not alive(e) then return end
    local h = GetPtrHash(e)
    local m = p.marks[h]
    if m then T.vfxStop(m.fx) end
    local s = sec or D.passive.dv.RevealDuration
    p.marks[h] = { e = e, left = T.frames(s), fx = T.vfx("Quinn_W_Vulnerable", { follow = e, height = T.midHeight(e), track = s }) }
    T.play("sfx_Quinn_QuinnP_buffactivate", 0.4)
end
function QU.marked(T, e) return e and not e.isGrid and QU.p(T).marks[GetPtrHash(e)] ~= nil end
function QU.clearMarks(T)
    local p = QU.p(T)
    for _, m in pairs(p.marks) do T.vfxStop(m.fx) end
    p.marks = {}
end
function QU.markTick(T, player)
    local p = QU.p(T)
    local any = false
    for h, m in pairs(p.marks) do
        m.left = m.left - 1
        if m.left <= 0 or not alive(m.e) then T.vfxStop(m.fx); p.marks[h] = nil else any = true end
    end
    if p.valor then return end   -- Harrier rests during Behind Enemy Lines
    if p.harrier > 0 then p.harrier = p.harrier - 1 end
    if any then p.none = 0; return end
    p.none = p.none + 1
    if p.harrier > 0 or p.none < T.frames(QU.MARK_RETRY) then return end
    local best, bh
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(QU.MARK_RANGE))) do
        if not e.isGrid and T.validTarget(e) then
            local hp = T.leagueHp(e)
            local score = (T.isChampion(e) and 0 or 1e6) + hp   -- champions (bosses) first, then the weakest
            if not bh or score < bh then best, bh = e, score end
        end
    end
    if best then
        QU.mark(T, best)
        p.harrier = T.frames(D.R.dv.HarrierCooldown)
        T.play("sfx_Quinn_QuinnP_Ready_buffactivate_valor", 0.4)
    end
end
function QU.consume(T, player, t)
    local p = QU.p(T)
    local h = GetPtrHash(t)
    local m = p.marks[h]
    if not m then return end
    T.vfxStop(m.fx)
    p.marks[h] = nil
    T.damage(player, t, T.calc(D.passive, "BonusDamage", 1), "physical")
    T.vfx("Quinn_W_Tar_Enhanced", { follow = t, height = T.midHeight(t) })
    T.play("sfx_Quinn_QuinnP_hit", 0.6)
    QU.senses(T)
end
-- Heightened Senses (passive): attack and move speed for 2 s after an attack on a Harrier target
function QU.senses(T)
    local r = T.rank("W")
    if r < 1 then return end
    local dv = D.W.dv
    T.buff("senses", { as = T.val(dv.AttackSpeedBonus, r), ms = T.val(dv.MovespeedAmount, r), seconds = dv.BuffDuration })
    T.vfx("Quinn_W_Cas_Passive", { model = true, track = dv.BuffDuration })
end

-- Blinding Assault: Valor dives along a line; the first enemy is marked and blinded (confused) and everything
-- within 210 of it takes TotalDamage
function QU.assault(T, ctx)
    local player = ctx.player
    T.vo("vo_Quinn_QuinnQ_cast3D", 0.3)
    T.vfx("Quinn_Q_Cas_Arm_Bird", { model = true })
    local function burst(at, first)
        T.vfx("Quinn_Q_tar", { pos = at })
        T.play("sfx_Quinn_QuinnQ_hit", 0.7)
        for _, e in ipairs(T.enemiesNear(at, T.lu(210))) do
            if not e.isGrid and T.validTarget(e) then
                T.damage(player, e, T.calc(D.Q, "TotalDamage", ctx.rank), "physical")
                T.vfx("Quinn_Q_AOE_unit_tar", { follow = e, height = T.midHeight(e) })
            end
        end
        if first and alive(first) then
            QU.mark(T, first)
            local s = D.Q.dv.VisionReductionDuration
            first:AddConfusion(EntityRef(player), T.frames(s), false)
            T.vfx("Quinn_Q_Tar_Blind", { follow = first, height = T.midHeight(first) * 2, track = s })
        end
    end
    local m = T.launch(ctx, { dir = ctx.dir, range = D.Q.range, speed = D.Q.speed, width = D.Q.width, height = 80, vfx = "Quinn_Q_Mis",
        onArrive = function(T, c, e) burst(e.Position, e) end })
    m.onEnd = function(T, c, at) burst(at) end
end

-- Heightened Senses (active): Valor scouts the rooms next to hers on the map
function QU.scout(T, ctx)
    T.vo("vo_Quinn_QuinnW_cast3D", 0.3)
    T.vfx("Quinn_W_Cas_Nova", { pos = ctx.player.Position })
    local level = Game():GetLevel()
    local idx = level:GetCurrentRoomIndex()
    local cx, cy = idx % 13, math.floor(idx / 13)
    local seen = 0
    for gx = cx - 2, cx + 2 do
        for gy = cy - 2, cy + 2 do
            if gx >= 0 and gx < 13 and gy >= 0 and gy < 13 then
                local d = level:GetRoomByIdx(gy * 13 + gx)
                if d and d.GridIndex >= 0 and d.DisplayFlags == 0 then d.DisplayFlags = 5; seen = seen + 1 end
            end
        end
    end
    if seen > 0 then level:UpdateVisibility() end
end

-- Vault: she dashes to the enemy (TotalDamage, Harrier, a short knockback and a 50% slow), then leaps back 525;
-- an attack reset
function QU.vault(T, ctx)
    local player, t = ctx.player, ctx.target
    if not alive(t) then return end
    T.vo("vo_Quinn_Spell3DECast", 0.3)
    T.playAction("quinn_spell3_dash", 1, t.Position - player.Position, false)
    T.vfx("Quinn_E_Dash", { model = true, track = 0.4 })
    T.dash(ctx, t.Position, QU.E_DASH, { target = t, onEnd = function()
        if alive(t) then
            T.damage(player, t, T.calc(D.E, "TotalDamage", ctx.rank), "physical")
            QU.mark(T, t)
            T.knockback(t, player.Position, QU.E_KNOCK)
            T.slow(t, D.E.dv.SlowAmount, D.E.dv.SlowDecayTime)
            T.vfx("Quinn_E_Tar", { follow = t, height = T.midHeight(t) })
            T.play("sfx_Quinn_QuinnE_OnHit", 0.7)
        end
        local away = alive(t) and (player.Position - t.Position) or (ctx.dir * -1)
        if away:Length() < 1 then away = ctx.dir * -1 end
        local to = T.room():GetClampedPosition(player.Position + away:Normalized() * T.lu(QU.E_BACK), 10)
        T.playAction("quinn_spell3_flip", 1, t.Position - player.Position, false)
        T.dash(ctx, to, QU.E_BACK_SPEED, { onEnd = function() T.vfx("Quinn_E_End", { pos = player.Position }) end })
        T.resetAttack()
    end })
end

-- Behind Enemy Lines: a 2 s channel (the recast from 0.5 s calls it off), then she rides Valor at
-- MovementSpeedMod speed. Recasting, attacking or Q / E dives down in Skystrike: Damage within 700 and Harrier on
-- those hit. Taking damage takes the speed away for 3 s
function QU.call(T, ctx)
    local p, player = QU.p(T), ctx.player
    T.vo("vo_Quinn_QuinnR_cast3D", 0.4)
    T.play("sfx_Quinn_QuinnR_summon", 0.6)
    p.rFx = T.vfx("Quinn_R_channel", { model = true, track = QU.R_CHANNEL })
    p.rAge = 0
    T.state().s.R.recast = { left = T.frames(QU.R_CHANNEL) + 1, text = "R" }
    T.channel({ key = "R", seconds = QU.R_CHANNEL, lock = true, anim = "quinn_spell4_channel",
        onTick = function() p.rAge = p.rAge + 1 end,
        onEnd = function(T, ch, reason)
            T.vfxStop(p.rFx)
            if reason then return end
            QU.ride(T, ctx)
        end })
end
function QU.ride(T, ctx)
    local p = QU.p(T)
    QU.clearMarks(T)
    p.valor = { rank = ctx.rank, hurt = 0 }
    T.state().s.R.recast = { left = 1e7, text = "R" }
    T.vfx("Quinn_R_Cas", { model = true })
    p.valor.fx = T.vfx("Quinn_R_BirdTrail_L", { model = true, track = 1e4 })
    T.play("sfx_Quinn_QuinnR_OnBuffActivate", 0.6)
    T.playAction("quinn_spell4_idlein", 1, nil, true)
    T.recache()
end
function QU.recast(T, player)
    local p = QU.p(T)
    if p.valor then QU.skystrike(T, player); return true end
    if (p.rAge or 0) < T.frames(QU.R_CANCEL) then return true end   -- too early to call it off
    T.state().s.R.recast = nil
    T.endChannel("cancel")
    T.startCd("R")
    return true
end
function QU.skystrike(T, player)
    local p = QU.p(T)
    local v = p.valor
    if not v then return end
    p.valor = nil
    T.vfxStop(v.fx)
    T.state().s.R.recast = nil
    T.startCd("R")
    T.recache()
    T.playAction("quinn_spell4", 1, nil, false)
    T.vfx("Quinn_R_Cas_Finale", { pos = player.Position })
    T.play("sfx_Quinn_QuinnRFinale_OnCast", 0.8)
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(QU.R_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(D.R, "Damage", v.rank), "physical")
            T.vfx("Quinn_R_tar_01", { follow = e, height = T.midHeight(e) })
            QU.mark(T, e, D.R.dv.RHarrierMarkDuration)
        end
    end
    p.harrier = 0
end
function QU.valorTick(T, player)
    local v = QU.p(T).valor
    if not v then return end
    if v.hurt > 0 then v.hurt = v.hurt - 1 end
    if T.S.attackTarget then T.S.attackTarget = nil; QU.skystrike(T, player) end   -- attacking dives down
end

local kit = T.define("quinn", {
    base = { hp = 565, hpLvl = 107, regen = 5.5, regenLvl = 0.55, ad = 59, adLvl = 3.2, armor = 28, armorLvl = 4.7, mr = 33, mrLvl = 1.1, ms = 330, range = 525, as = 0.668, asLvl = 0.031, windupOffset = -0.1246 },
    mana = { 269, 35, 1.4, 0.08 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "quinn_idle1", run = "quinn_run_fast", death = "quinn_death", runSpeed = 359.1,   -- the run clip's own speed (feet) x skin scale
        spawn = "quinn_respawn",   -- played in the recall arrival beam
        len = {
            quinn_attack1 = 2.73, quinn_attack1_p = 2.57, quinn_attack2 = 2.73, quinn_attack3 = 2.7,
            quinn_attack4 = 2.7, quinn_channel = 0.87, quinn_channel_leadin = 0.53, quinn_channel_windup = 1.03,
            quinn_crit = 2.73, quinn_dance = 10.27, quinn_dance_in = 1.33, quinn_death = 3.23,
            quinn_idle1 = 2.53, quinn_idle1_in = 4.2, quinn_idle2 = 4.67, quinn_idle3 = 7.03,
            quinn_joke = 9.67, quinn_laugh = 2.4, quinn_recall = 10.17, quinn_respawn = 3.77,
            quinn_run = 1.9, quinn_run_fast = 1.03, quinn_run_haste = 1.23, quinn_spell1 = 1.03,
            quinn_spell3_dash = 0.87, quinn_spell3_flip = 0.6, quinn_spell4 = 2.87, quinn_spell4_channel = 2.03,
            quinn_spell4_flap = 1.57, quinn_spell4_glide = 3.1, quinn_spell4_idle = 2.9, quinn_spell4_idle_tra = 3.6,
            quinn_spell4_idlein = 2.3, quinn_spell4_leadin = 0.43, quinn_spell4_runin = 1.37, quinn_stunned = 1.03,
            quinn_taunt = 3.67, recall_quinn_new = 10.17,
        },
        impact = { quinn_attack1 = 5.2, quinn_crit = 5.2 },   -- castFrame
    },
    attack = {
        anims = { "quinn_attack1" }, crit = "quinn_crit",
        snd = { "sfx_Quinn_QuinnBasicAttack" },
        missile = { vfx = "Quinn_BA_Mis", speed = 2000 },
        hit = "Quinn_BA_Hit", critHit = "Quinn_BA_crit_tar",
    },
    greet = "vo_Quinn_Move2DStandard",
    killVo = "vo_Quinn_Laugh3DGeneral",
    passive = {
        name = "Harrier",
        dv = { RevealDuration = 4, ModesPassiveDamageMultiplier = 1, ADRatio = 0.4 },
        calc = {
            BonusDamage = function(T, v, c) return (T.byLevel(15, 132.35) + v("ADRatio") * T.bonusAd()) * (v("ModesPassiveDamageMultiplier")) end,   -- the wiki: 15 -> 132.35
            f1 = function(T, v, c) return D.R.dv.HarrierCooldown end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Blinding Assault: QU.assault
    Q = {
        name = "Blinding Assault", spell = "QuinnQ",
        kind = "line",
        cd = { 11.5, 11, 10.5, 10, 9.5, 9, 9 }, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, anim = "quinn_spell1", range = 1050, width = 60, speed = 1550,
        snd = { hit = false },   -- the cast and missile sounds come from the spell name
        dv = { BaseDamage = { 30, 65, 100, 135, 170, 205, 240 }, ADRatio = { 0.75, 0.8, 0.85, 0.9, 0.95, 1, 1.05 }, APRatio = 0.5, VisionReductionRadius = -1000, VisionReductionDuration = 1.75, BonusMonsterDmgMult = 1, Effect2Amount = -1000, Effect3Amount = 1.75 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx) QU.skystrike(T, ctx.player); QU.assault(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Heightened Senses: QU.senses (passive), QU.scout
    W = {
        name = "Heightened Senses", spell = "QuinnW",
        kind = "self",
        cd = { 55, 50, 45, 40, 35, 30, 30 }, cast = 0,
        snd = { hit = false },
        dv = { AttackSpeedBonus = { 0.15, 0.28, 0.41, 0.54, 0.67, 0.8, 0.93 }, CherryBonusHaste = 100, BuffDuration = 2, MovespeedAmount = { 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45 }, VisionRadius = 2100, VisionDuration = 2, Effect1Amount = 2, Effect3Amount = { 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45 }, Effect4Amount = 2100, Effect5Amount = 2 },
        fire = function(T, ctx) QU.scout(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Vault: QU.vault
    E = {
        name = "Vault", spell = "QuinnE",
        kind = "target",
        cd = { 13, 12, 11, 10, 9, 8, 8 }, cost = 50, cast = 0, range = 600,
        snd = { hit = false },
        dv = { SlowAmount = 0.5, BaseDamage = { 40, 40, 65, 90, 115, 140, 140 }, SlowDecayTime = 1.5, Effect1Amount = 0.5, Effect2Amount = { 40, 40, 65, 90, 115, 140, 140 }, Effect3Amount = 1.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.2 * T.bonusAd() end,
        },
        fire = function(T, ctx) QU.skystrike(T, ctx.player); QU.vault(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Behind Enemy Lines: QU.call, QU.ride, QU.skystrike
    R = {
        name = "Behind Enemy Lines", spell = "QuinnR",
        kind = "self",
        cd = 3, cost = { 50, 25, 0, 0, 0, 0 }, cast = 0.25, cdAfter = true,
        snd = { hit = false },
        dv = { MovementSpeedMod = { 0.4, 0.7, 1, 1.3, 1.6, 1.9, 2.2 }, SlowDuration = 3, HarrierCooldown = 7, RHarrierMarkDuration = 4.5, ADRatio = 0.35, BaseDamage = { 30, 60, 90, 120, 150, 180, 210 } },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() end,
        },
        fire = function(T, ctx) QU.call(T, ctx) end,
        recast = function(T, rc, player, aim) return QU.recast(T, player) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { marks = {}, harrier = 0, none = 0 } end,
        speedMult = function(T)
            local v = QU.p(T).valor
            if v and v.hurt <= 0 then return 1 + T.val(D.R.dv.MovementSpeedMod, v.rank) end
            return 1
        end,
        locomotion = function(T, moving)
            if QU.valor(T) then return moving and "quinn_spell4_glide" or "quinn_spell4_idle", D.anims.runSpeed end
        end,
        noAutoAcquire = function(T) return QU.valor(T) end,
        attackAnim = function(T, n, player, t)
            if QU.marked(T, t) then return "quinn_attack1_p", "sfx_Quinn_QuinnWEnhanced" end
        end,
        autoMissile = function(T, sw) if QU.marked(T, sw.target) then return "Quinn_W_Mis" end end,
        onAutoHit = function(T, player, t) if not t.isGrid then QU.consume(T, player, t) end end,
        onDamage = function(T, player, dmg)
            local v = QU.p(T).valor
            if v and dmg > 0 then v.hurt = T.frames(D.R.dv.SlowDuration); T.recache() end
        end,
        tick = function(T, player)
            QU.markTick(T, player)
            QU.valorTick(T, player)
        end,
        newRoom = function(T, player) QU.clearMarks(T) end,
    },
}) D = kit.def
