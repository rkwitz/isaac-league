-- Shaco. Numbers from ../reference/league/shaco (scripts/champ_info.py shaco), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local SC = {}
SC.Q_RANGE = 400                     -- the wiki: Deceive's blink
SC.BOX_RANGE = 300                   -- the wiki: the box's attack range (its detection radius is the spell's 300 too)
SC.BOX_AS = 2                        -- the wiki: a shot every 0.5 s
SC.BOX_FIRING = 5                    -- for 5 s once sprung
SC.BOX_MIS_SPEED = 1450              -- ShacoBoxSpell's missile
SC.R_VANISH = 0.5                    -- the wiki: he vanishes for 0.5 s
SC.R_RADIUS = 250                    -- the wiki's Hallucinate effect radius, for the clone's explosion
SC.CLONE_RANGE = 125                 -- the wiki: the clone's attack range

function SC.p(T) return T.state().p end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- Backstab: the target is moving away from him (Isaac's enemies have no facing); once per target every PerUnitCD
function SC.behind(T, player, e)
    local away = e.Position - player.Position
    return e.Velocity:Length() > 0.3 and e.Velocity:Dot(away) > 0
end
function SC.backstab(T, player, e)
    local p, sp = SC.p(T), D.passive
    local h = GetPtrHash(e)
    if (p.stabCd[h] or 0) > T.frame() or not SC.behind(T, player, e) then return false end
    p.stabCd[h] = T.frame() + T.frames(sp.dv.PerUnitCD)
    T.vfx("Shaco_BA_tar_Backstab", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Shaco_ShacoP_hit", 0.6)
    return true
end
function SC.onAutoHit(T, player, t)
    if t.isGrid then return end
    local p = SC.p(T)
    local stab = SC.backstab(T, player, t)
    if stab then T.damage(player, t, T.calc(D.passive, "BasicAttackDamage", 1), "physical") end
    if p.invis > 0 then   -- Deceive's attack
        local q, r = D.Q, math.max(1, T.rank("Q"))
        local dmg = T.calc(q, "TotalDamage", r)
        if stab then dmg = dmg + T.totalAd() * (T.calc(q, "QCritDamageMod", r) - 1) end
        T.damage(player, t, dmg, "physical")
        T.vfx(stab and "Shaco_Q_tar_crit" or "Shaco_Q_tar", { follow = t, height = T.midHeight(t) })
        SC.unhide(T)
    end
    local e = T.state().s.E
    if T.rank("E") > 0 and e.cd <= 0 then
        T.slow(t, -T.val(D.E.dv.SlowAmount, T.rank("E")), D.E.dv.SlowDurationPassive)
        T.vfx("Shaco_E_tar_Slow", { follow = t, height = T.midHeight(t), track = D.E.dv.SlowDurationPassive })
    end
end

-- invisibility: enemies lose him (Isaac's confusion), like the other stealth kits
function SC.hide(T, sec)
    local p = SC.p(T)
    p.invis = math.max(p.invis, T.frames(sec))
    T.vfxStop(p.invisFx)
    p.invisFx = T.vfx("Shaco_Q_buf", { model = true, track = sec })
end
function SC.unhide(T)
    local p = SC.p(T)
    if p.invis <= 0 then return end
    p.invis = 0
    T.vfxStop(p.invisFx)
    T.play("sfx_Shaco_Deceive_OnBuffDeactivate", 0.5)
end
function SC.invisTick(T, player)
    local p = SC.p(T)
    if p.invis <= 0 then return end
    p.invis = p.invis - 1
    if p.invis % 10 == 0 then
        for _, e in ipairs(T.enemiesNear(player.Position, 4000)) do
            if not e.isGrid then e:AddConfusion(EntityRef(player), 15, false) end
        end
    end
    if p.invis <= 0 then T.vfxStop(p.invisFx); T.play("sfx_Shaco_Deceive_OnBuffDeactivate", 0.5) end
end

-- Deceive: invisible, and a blink to the spot after 0.125 s
function SC.deceive(T, ctx)
    local p, sp, player = SC.p(T), ctx.sp, ctx.player
    local d = ctx.aim - player.Position
    if d:Length() > T.lu(SC.Q_RANGE) then d = d:Resized(T.lu(SC.Q_RANGE)) end
    T.vfx("Shaco_Q_poof", { pos = player.Position })
    SC.hide(T, T.val(sp.dv.StealthDuration, ctx.rank))
    p.blink = { to = T.room():GetClampedPosition(player.Position + d, player.Size), left = T.frames(sp.dv.PseudoCastTime) }
end
function SC.blinkTick(T, player)
    local p = SC.p(T)
    local b = p.blink
    if not b then return end
    b.left = b.left - 1
    if b.left > 0 then return end
    p.blink = nil
    player.Position = b.to
    T.stopMoving()
    T.vfx("Shaco_Q_poof", { pos = b.to })
end

-- Jack In The Box (and Hallucinate's mini boxes): arms after ArmTime, springs on an enemy within 300, fearing
-- those around and firing at them every 0.5 s for 5 s (AoEDamage, STDamage on a lone target, more on monsters)
function SC.box(T, pos, o)
    local p, player = SC.p(T), T.player()
    local box = T.pet({ model = "shaco_box", pos = T.room():FindFreeTilePosition(pos, 0), seconds = o.life, fixed = true,
        range = SC.BOX_RANGE, impact = 0.2,
        anims = { idle = "jackinthebox_idle1", run = "jackinthebox_idle1", attacks = { "jackinthebox_attack1" }, death = "jackinthebox_death",
                  dormant = "jackinthebox_idle1" },
        lens = { jackinthebox_idle1 = 1.23, jackinthebox_attack1 = 1.03, jackinthebox_death = 1.9 },
        as = function() return SC.BOX_AS end,
        onHit = function(T, pet, e)
            T.play("sfx_ShacoBox_ShacoBoxSpell_OnMissileLaunch", 0.4)
            T.launch({ player = player, sp = D.W, rank = o.rank, key = "W", dir = Vector(1, 0) }, { from = pet.pos, target = e,
                speed = SC.BOX_MIS_SPEED, vfx = "Shaco_W_Box_Mis", height = 50, onArrive = function(T, c, t)
                    local lone = #T.enemiesNear(pet.pos, T.lu(SC.BOX_RANGE)) <= 1
                    local dmg = lone and o.st() or o.aoe()
                    if not T.isChampion(t) and o.monster then dmg = dmg + o.monster end
                    T.damage(player, t, dmg, "magic")
                    T.vfx("Shaco_W_box_hit", { follow = t, height = T.midHeight(t) })
                    T.play("sfx_ShacoBox_ShacoBoxSpell_OnHit", 0.4)
                end })
        end,
        onEnd = function(T, pet) T.vfx("Shaco_W_box_poof", { pos = pet.pos }) end })
    box.dormant, box.arm, box.box = true, T.frames(o.arm), o
    box.yaw = math.random() * 6.28
    box.ring = T.petVfx(box, "Shaco_W_CollisionBox_Ring", o.life)   -- how near an enemy springs it
    if o.arm <= 0 then SC.spring(T, box) end
    return box
end
function SC.spring(T, box)
    local o = box.box
    box.sprung, box.dormant = true, false
    T.vfxStop(box.ring)
    box.left = math.min(box.left, T.frames(SC.BOX_FIRING))
    T.vfx("Shaco_W_box_aoe", { pos = box.pos })
    T.play("sfx_Shaco_JackInTheBox_BuffActivate", 0.8)
    for _, e in ipairs(T.enemiesNear(box.pos, T.lu(D.W.radius))) do
        if not e.isGrid then T.fear(e, T.isChampion(e) and o.fear or o.fearMinion) end
    end
end
function SC.boxTick(T)
    for _, pet in ipairs(T.pets()) do
        if pet.box and not pet.sprung and not pet.dying then
            if pet.arm > 0 then
                pet.arm = pet.arm - 1
            else
                for _, e in ipairs(T.enemiesNear(pet.pos, T.lu(D.W.radius))) do
                    if not e.isGrid then SC.spring(T, pet); break end
                end
            end
        end
    end
end
function SC.jack(T, ctx)
    local sp, r, player = ctx.sp, ctx.rank, ctx.player
    local d = ctx.aim - player.Position
    if d:Length() > T.lu(sp.range) then d = d:Resized(T.lu(sp.range)) end
    local pos = player.Position + d
    T.vfx("Shaco_W_Placement_tar", { pos = pos })
    SC.box(T, pos, { rank = r, life = T.calc(sp, "TrapDuration", r), arm = sp.dv.ArmTime,
        fear = T.val(sp.dv.FearDuration, r), fearMinion = sp.dv.MinionFearDuration, monster = T.val(sp.dv.MonsterBonusDamage, r),
        st = function() return T.calc(D.W, "STDamage", r) end, aoe = function() return T.calc(D.W, "AoEDamage", r) end })
end

-- Two-Shiv Poison: a shiv that damages (half again under 30% health) and slows; Backstab adds ShivDamage
function SC.shiv(T, ctx)
    local sp, r, player = ctx.sp, ctx.rank, ctx.player
    local t = ctx.target
    if not t then return end
    SC.unhide(T)
    local stab = SC.backstab(T, player, t)
    T.launch(ctx, { target = t, speed = sp.speed, vfx = "Shaco_E_mis", height = 60, onArrive = function(T, c, e)
        local hp, mx = T.leagueHp(e)
        local low = hp < mx * sp.dv.ExecuteHealthThreshold
        local dmg = T.calc(sp, low and "TotalExecuteDamage" or "TotalDamage", r)
        if stab then dmg = dmg + T.calc(D.passive, low and "ShivDamageExecute" or "ShivDamage", 1) end
        T.damage(player, e, dmg, "magic")
        T.slow(e, -T.val(sp.dv.SlowAmount, r), sp.dv.SlowDurationActive)
        T.vfx(low and "Shaco_E_tar_Max" or "Shaco_E_tar", { follow = e, height = T.midHeight(e) })
        T.play("sfx_Shaco_TwoShivPoison_OnHit", 0.7)
    end })
    T.play("sfx_Shaco_TwoShivPoison_OnMissileLaunch", 0.6)
end

-- Hallucinate: he vanishes 0.5 s and blinks toward the aim while a clone appears the other way; it fights for 18 s
-- at CloneAADamagePercent of his damage (recast sends it to the cursor), then explodes into three mini boxes
function SC.hallucinate(T, ctx)
    local p, sp, r, player = SC.p(T), ctx.sp, ctx.rank, ctx.player
    SC.cloneEnd(T, false)
    SC.hide(T, SC.R_VANISH)
    local dir = ctx.dir
    local from = player.Position
    T.vfx("Shaco_R_cas", { pos = from })
    player.Position = T.room():GetClampedPosition(from + dir * T.lu(sp.dv.TeleportRange), player.Size)
    T.stopMoving()
    local clone = T.pet({ model = "shaco", pos = T.room():GetClampedPosition(from - dir * T.lu(sp.dv.TeleportRange), 20),
        seconds = sp.dv.CloneLifetime, ms = D.base.ms, range = SC.CLONE_RANGE, impact = 9.25 / 30, runSpeed = 330, leash = 900,
        anims = { idle = "shaco_idle1", run = "shaco_run", attacks = { "shaco_attack1", "shaco_attack2" }, death = "shaco_idle1" },
        lens = { shaco_attack1 = 0.9, shaco_attack2 = 0.9, shaco_idle1 = 0.1, shaco_run = 0.97 },
        as = function(T, pet) return 1 / T.attackSeconds(player) end,
        snd = function(T, pet) return pet.n % 2 == 0 and "sfx_Shaco_ShacoBasicAttack2_OnCast" or "sfx_Shaco_ShacoBasicAttack_OnCast" end,
        onHit = function(T, pet, e)
            T.damage(player, e, T.totalAd() * sp.dv.CloneAADamagePercent, "physical")
            T.vfx("Shaco_BA_tar", { follow = e, height = T.midHeight(e) })
        end,
        onEnd = function(T, pet) SC.explode(T, pet) end })
    clone.yaw, clone.rank = math.atan(-dir.X, -dir.Y), r
    T.petVfx(clone, "Shaco_R_clone_copy", 1)
    p.clone = clone
    T.state().s.R.recast = { left = T.frames(sp.dv.CloneLifetime), text = "R" }
end
function SC.order(T, player, aim)
    local c = SC.p(T).clone
    if not c or c.dying or c.gone then return false end
    local best, bd = nil, T.lu(150)
    for _, e in ipairs(T.enemiesNear(aim, T.lu(150))) do
        local d = e.Position:Distance(aim)
        if not e.isGrid and d < bd then best, bd = e, d end
    end
    T.petOrder(c, best, not best and aim or nil)
    return true
end
function SC.cloneEnd(T)
    local c = SC.p(T).clone
    if c and not c.dying and not c.gone then T.petEnd(c) end
end
function SC.explode(T, pet)
    local p, sp, player = SC.p(T), D.R, T.player()
    if p.clone == pet then p.clone = nil; T.state().s.R.recast = nil end
    local r = pet.rank
    T.vfx("Shaco_R_nova", { pos = pet.pos })
    T.vfx("Shaco_R_clone_poof", { pos = pet.pos })
    T.play("sfx_Shaco_HallucinateFull_nova", 0.9)
    for _, e in ipairs(T.enemiesNear(pet.pos, T.lu(SC.R_RADIUS))) do
        if not e.isGrid then T.damage(player, e, T.calc(sp, "ExplosionTotalDamage", r), "magic") end
    end
    p.spawn = p.spawn or {}
    for i = 1, 3 do   -- added after the pet list is walked (a new pet mid-walk would be skipped or walked twice)
        local a = i * 2.094
        p.spawn[#p.spawn + 1] = { pos = pet.pos + Vector(math.cos(a), math.sin(a)) * T.lu(90), rank = r }
    end
end
function SC.spawnTick(T)
    local p = SC.p(T)
    if not p.spawn then return end
    local list = p.spawn
    p.spawn = nil
    for _, s in ipairs(list) do
        local r = s.rank
        SC.box(T, s.pos, { rank = r, life = D.R.dv.BoxLifetime, arm = 0, fear = D.R.dv.BoxFearDuration, fearMinion = D.R.dv.BoxFearDuration,
            st = function() return T.calc(D.R, "STDamage", r) end, aoe = function() return T.calc(D.R, "AoEDamage", r) end })
    end
end

local kit = T.define("shaco", {
    base = { hp = 630, hpLvl = 99, regen = 8.5, regenLvl = 0.55, ad = 63, adLvl = 3, armor = 30, armorLvl = 4, mr = 32, mrLvl = 2.05, ms = 345, range = 125, as = 0.694, asLvl = 0.03, windupOffset = -0.0785 },
    mana = { 297, 40, 1.2, 0.07 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "shaco_idle1", run = "shaco_run_new", death = "shaco_death", runSpeed = 307.5,   -- the run clip's own speed (feet) x skin scale
        len = {
            shaco_attack1 = 0.9, shaco_attack2 = 0.9, shaco_attack3 = 0.93, shaco_channel = 1.03,
            shaco_channel_windup = 1.03, shaco_dance = 6.13, shaco_death = 2.67, shaco_idle1 = 1,
            shaco_idle2 = 3.27, shaco_laugh = 3, shaco_run = 0.97, shaco_run_new = 2.03,
            shaco_spell1 = 1.5, shaco_spell2 = 0.9, shaco_spell3 = 1.27, shaco_taunt = 4.23,
        },
        impact = { shaco_attack1 = 9.25, shaco_attack2 = 9.36, shaco_attack3 = 9.315 },   -- castFrame
    },
    attack = {
        anims = { "shaco_attack1", "shaco_attack2" }, crit = "shaco_attack3",
        snd = { "sfx_Shaco_ShacoBasicAttack", "sfx_Shaco_ShacoBasicAttack2" },
        hit = "Shaco_BA_tar", critHit = "Shaco_BA_tar_crit",
    },
    greet = "vo_Shaco_Move2DStandard",
    killVo = "vo_Shaco_Laugh3DGeneral",
    -- Backstab: an attack or shiv on an enemy moving away from him (Isaac's enemies have no facing) deals bonus
    -- damage, once per target every 3 s (SC.backstab)
    passive = {
        name = "Backstab",
        dv = { PerUnitCD = 3, MonsterCritMod = 2, APRatio = 0.4, CloneMult = 0.75, ShivSlowAmount = -0.4, ShredDuration = 4, ShivExecuteDamagePercent = 1.5, AttackBonusADRatio = 0.2 },
        calc = {
            MonsterDamageTooltip = function(T, v, c) return ((v("MonsterCritMod") + 1 * (T.critDamage() - 0.75))) * T.totalAd() + v("APRatio") * T.ap() end,
            BasicAttackDamage = function(T, v, c) return T.byLevel(20, 35) + v("AttackBonusADRatio") * T.bonusAd() end,
            ShivDamage = function(T, v, c) return T.byLevel(15, 50) + 0.1 * T.ap() end,
            ShivDamageExecute = function(T, v, c) return (c("ShivDamage")) * (v("ShivExecuteDamagePercent")) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Deceive: invisible, a blink, and a stronger next attack (a crit from behind) (SC.deceive)
    Q = {
        name = "Deceive", spell = "Deceive",
        kind = "custom",
        cd = { 13, 13, 12.5, 12, 11.5, 11, 11 }, cost = 40, cast = 0, range = 400,
        snd = { cast = "sfx_Shaco_Deceive_OnCast", hit = false },
        dv = { BaseDamage = { 15, 25, 35, 45, 55, 65, 75 }, StealthDuration = { 2.25, 2.5, 2.75, 3, 3.25, 3.5, 3.75 }, CDRefund = 2.5, ExtraAATime = 0.25, PseudoCastTime = 0.125, BonusADRatio = 0.6, NonCritBackstabMod = 0.6 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("BonusADRatio") * T.bonusAd() end,
            QCritDamageMod = function(T, v, c) return (1 + (v("NonCritBackstabMod")) * ((1 * (1 + T.critDamage()) + -1))) end,
        },
        pct = { QCritDamageMod = true },
        fire = function(T, ctx) SC.deceive(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Jack In The Box: a trap that arms, springs, fears and shoots (SC.jack / SC.box)
    W = {
        name = "Jack In The Box", spell = "JackInTheBox",
        kind = "custom",
        cd = 15, cost = { 70, 65, 60, 55, 50, 50 }, cast = 0.25, anim = "shaco_spell2", range = 500, radius = 300,
        snd = { cast = "sfx_Shaco_JackInTheBox_OnCast", hit = false },
        dv = { AoEBaseDamage = { 5, 10, 15, 20, 25, 30, 35 }, STBaseDamage = { 10, 25, 40, 55, 70, 85, 100 }, MinionFearDuration = 2, MonsterBonusDamage = { 5, 20, 35, 50, 65, 80, 95 }, MaxTraps = 25000, FearDuration = { 0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75 }, WAoEAPRatio = 0.12, WSingleTargetAPRatio = 0.18, BoxDuration = 40, ArmTime = 2, Effect1Amount = { 20, 35, 50, 65, 80, 95, 110 }, Effect2Amount = { 100, 200, 300, 400, 500, 600, 700 }, Effect3Amount = { 0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75 }, Effect4Amount = 40, Effect5Amount = 2 },
        calc = {
            AoEDamage = function(T, v, c) return v("AoEBaseDamage") + v("WAoEAPRatio") * T.ap() end,
            STDamage = function(T, v, c) return v("STBaseDamage") + v("WSingleTargetAPRatio") * T.ap() end,
            TrapDuration = function(T, v, c) return v("BoxDuration") + 0.1 * T.ap() end,
        },
        fire = function(T, ctx) SC.jack(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Two-Shiv Poison: attacks slow while it is ready; the shiv damages (more under 30%) and slows (SC.shiv)
    E = {
        name = "Two-Shiv Poison", spell = "TwoShivPoison",
        kind = "target",
        cd = 8, cost = 75, cast = 0.25, anim = "shaco_spell3", range = 625, speed = 1500,
        snd = { cast = "sfx_Shaco_TwoShivPoison_OnCast", hit = false },
        vo = "vo_Shaco_TwoShivPoison_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 45, 70, 95, 120, 145, 170, 195 }, ExecuteDamagePercent = 1.5, ExecuteHealthThreshold = 0.3, SlowAmount = { -0.175, -0.2, -0.225, -0.25, -0.275, -0.3, -0.325 }, SlowDurationPassive = 2, SlowDurationActive = 3, APRatio = 0.6, BonusADRatio = 0.8 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("BonusADRatio") * T.bonusAd() + v("APRatio") * T.ap() end,
            TotalExecuteDamage = function(T, v, c) return (c("TotalDamage")) * (v("ExecuteDamagePercent")) end,
        },
        fire = function(T, ctx) SC.shiv(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hallucinate: a clone that fights 18 s (recast: send it to the cursor), then explodes into mini boxes
    R = {
        name = "Hallucinate", spell = "HallucinateFull",
        kind = "custom",
        cd = { 100, 100, 90, 80, 80, 80, 80 }, cost = 100, cast = 0.25, anim = "shaco_taunt", range = 200,
        snd = { cast = "sfx_Shaco_HallucinateFull_cast", hit = false },
        dv = { TeleportRange = 150, STBaseDamage = { 0, 25, 50, 75, 100, 125, 150 }, AoEBaseDamage = { 0, 10, 20, 30, 40, 50, 60 }, CloneAADamagePercent = 0.6, CloneIncomingDamagePercent = 0.5, BoxFearDuration = 1, ExplosionBaseDamage = { 75, 150, 225, 300, 375, 450, 525 }, BoxArmTime = 2, BoxLifetime = 6, CloneLifetime = 18, Effect5Amount = 6 },
        calc = {
            STDamage = function(T, v, c) return v("STBaseDamage") + 0.15 * T.ap() end,
            AoEDamage = function(T, v, c) return v("AoEBaseDamage") + 0.1 * T.ap() end,
            ExplosionTotalDamage = function(T, v, c) return v("ExplosionBaseDamage") + 0.7 * T.ap() end,
        },
        fire = function(T, ctx) SC.hallucinate(T, ctx) end,
        recast = function(T, rc, player, aim) return SC.order(T, player, aim) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stabCd = {}, invis = 0 } end,
        onAutoHit = function(T, player, t) SC.onAutoHit(T, player, t) end,
        tick = function(T, player)
            SC.blinkTick(T, player)
            SC.invisTick(T, player)
            SC.boxTick(T)
            SC.spawnTick(T)
        end,
        newRoom = function(T)
            local p = SC.p(T)
            p.stabCd, p.blink, p.spawn = {}, nil, nil
            local c = p.clone
            if c and (c.gone or c.dying) then p.clone = nil; T.state().s.R.recast = nil end
        end,
    },
}) D = kit.def
