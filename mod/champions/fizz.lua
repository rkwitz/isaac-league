-- Fizz. Numbers from ../reference/league/fizz (scripts/champ_info.py fizz), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local FZ = {}
FZ.Q_SPEED = 1400                    -- Urchin Strike's dash speed (not in the bins or on the wiki: a guess)
FZ.Q_PAST = 75                       -- he ends this far past the target
FZ.Q_LEASH = 200                     -- the wiki: no damage if the target moved 200 from where it was
FZ.W_RANGE = 50                      -- the wiki: the empowered attack's bonus range
FZ.E_RANGE = 400                     -- the wiki: Playful 25-400, Trickster 75-300
FZ.E2_RANGE = 300
FZ.E_DASH = 1200                     -- the jump onto the trident (not given: a guess)
FZ.E_BALANCE = 0.75                  -- the tooltip: untargetable 0.75 s on the trident
FZ.E_RECAST_AFTER = 0.15             -- the wiki: Trickster from 0.15 s into it
FZ.E_HOP = 0.5                       -- then a 0.5 s hop with 50% move speed
FZ.R_TIERS = { 455, 910 }            -- the wiki: Guppy under 455, Chomper to 910, then Gigalodon
FZ.R_SLOWS = { 0.4, 0.6, 0.8 }       -- the tooltip: 40% to 80% by distance
FZ.R_KNOCKBACK = { 150, 250, 350 }   -- the wiki (Gigalodon's 350 from its summary)
FZ.R_KNOCKUP = 1                     -- the tooltip

function FZ.p(T) return T.state().p end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end
local function monster(T, e) return not T.isChampion(e) end

-- Nimble Fighter: flat damage off every hit (Isaac's enemies are monsters to him), at most half
function FZ.mitigate(T, player, dmg)
    local cut = T.calc(D.passive, "MonsterDamageReductionCalc", 1)
    return math.max(dmg * (1 - D.passive.dv.DamageReductionMax), dmg - cut)
end

-- Seastone Trident's passive: attacks rend for DoTDamage over 3 s (refreshed); after an empowered attack that
-- didn't kill, attacks deal OnHitBuffDamage for 5 s
function FZ.onAutoHit(T, player, t)
    if t.isGrid then return end
    local p, sp, r = FZ.p(T), D.W, math.max(1, T.rank("W"))
    if T.rank("W") > 0 then
        local h = GetPtrHash(t)
        local b = p.bleeds[h]
        if b then T.vfxStop(b.fx) end
        p.bleeds[h] = { e = t, left = T.frames(sp.dv.BleedDuration), tick = T.frames(1 / sp.dv.DoTTicksPerSecond), rank = r,
            fx = T.vfx(T.isChampion(t) and "Fizz_W_DmgMarker_champion" or "Fizz_W_DmgMarker_Minion", { follow = t, height = T.midHeight(t), track = sp.dv.BleedDuration }) }
    end
    if p.onHit and p.onHit > 0 then
        T.damage(player, t, T.calc(sp, "OnHitBuffDamage", r) + (monster(T, t) and sp.dv.BonusMonsterDamage or 0), "magic")
        T.play("sfx_Fizz_FizzW_hit", 0.4)
    end
end
function FZ.bleedTick(T, player)
    local p, sp = FZ.p(T), D.W
    for h, b in pairs(p.bleeds) do
        b.left, b.tick = b.left - 1, b.tick - 1
        if not alive(b.e) or b.left < 0 then
            T.vfxStop(b.fx)
            p.bleeds[h] = nil
        elseif b.tick <= 0 then
            b.tick = T.frames(1 / sp.dv.DoTTicksPerSecond)
            T.damage(player, b.e, T.calc(sp, "DoTDamage", b.rank) / (sp.dv.BleedDuration * sp.dv.DoTTicksPerSecond), "magic")
        end
    end
    if p.onHit and p.onHit > 0 then
        p.onHit = p.onHit - 1
        if p.onHit <= 0 then T.vfxStop(p.onHitFx); T.play("sfx_Fizz_FizzW_OnBuffDeactivate", 0.4) end
    end
end
-- the empowered attack: a kill brings the cooldown down to 1 s and refunds the mana, else the on-hit buff
function FZ.tridentHit(T, ctx, e)
    local p, sp, r, player = FZ.p(T), ctx.sp, ctx.rank, ctx.player
    T.vfx("Fizz_W_buff_crit", { follow = e, height = T.midHeight(e) })
    if monster(T, e) then T.damage(player, e, sp.dv.BonusMonsterDamage, "magic") end
    if not alive(e) then
        T.state().s.W.cd = T.frames(sp.dv.OnKillNewCooldown)
        T.restoreMana(T.val(sp.dv.OnKillManaRefund, r))
    else
        p.onHit = T.frames(sp.dv.OnHitBuffDuration)
        T.vfxStop(p.onHitFx)
        p.onHitFx = T.vfx("Fizz_W_Weapon", { model = true, track = sp.dv.OnHitBuffDuration })
        T.play("sfx_Fizz_FizzW_OnBuffActivate", 0.5)
    end
end

-- Urchin Strike: he dashes through the target; if it stayed put he hits it with his attack (on-hit included) and
-- QDamage magic
function FZ.urchin(T, ctx)
    local sp, r, player = ctx.sp, ctx.rank, ctx.player
    local t = ctx.target
    if not t then return end
    local was = t.Position
    local d = t.Position - player.Position
    local dir = d:Length() > 1 and d:Normalized() or ctx.dir
    local to = T.room():GetClampedPosition(t.Position + dir * T.lu(FZ.Q_PAST), player.Size)
    T.vfx("Fizz_Q_Dash", { follow = player, track = 0.5 })
    T.play("sfx_Fizz_FizzPiercingStrike_missilelaunch", 0.6)
    T.dash(ctx, to, FZ.Q_SPEED, { onEnd = function()
        if not (alive(t) and T.validTarget(t)) or t.Position:Distance(was) > T.lu(FZ.Q_LEASH) then return end
        T.damage(player, t, T.calc(sp, "TotalDamage", r), "physical")
        T.damage(player, t, T.calc(sp, "QDamage", r), "magic")
        FZ.onAutoHit(T, player, t)
        T.vfx("Fizz_Q_tar", { follow = t, height = T.midHeight(t) })
        T.vfx("Fizz_Q_tar_hit_01", { follow = t, height = T.midHeight(t) })
        T.play("sfx_Fizz_FizzPiercingStrike_hit", 0.8)
        T.S.attackTarget = t
    end })
end

-- Playful / Trickster: onto the trident (untargetable) for 0.75 s, then a 0.5 s hop and a big slowing splash; or
-- recast to leap again and land at once in a smaller splash without the slow
function FZ.playful(T, ctx)
    local p, sp, player = FZ.p(T), ctx.sp, ctx.player
    local d = ctx.aim - player.Position
    if d:Length() > T.lu(FZ.E_RANGE) then d = d:Resized(T.lu(FZ.E_RANGE)) end
    p.e = { stage = "balance", left = T.frames(FZ.E_BALANCE), since = 0, rank = ctx.rank }
    T.dash(ctx, T.room():GetClampedPosition(player.Position + d, player.Size), FZ.E_DASH)
    p.e.fx = T.vfx("Fizz_E_WeaponGlow", { model = true, track = FZ.E_BALANCE + FZ.E_HOP })
    T.vfx("Fizz_E1_Indicator_Ring", { follow = player, track = FZ.E_BALANCE + FZ.E_HOP })
    T.play("sfx_Fizz_FizzJump_OnCast", 0.8)
    T.playAction("fizz_spell3a")
    T.state().s.E.recast = { left = T.frames(FZ.E_BALANCE), text = "E" }
end
function FZ.trickster(T, player, aim)
    local p = FZ.p(T)
    local e = p.e
    if not e or e.stage ~= "balance" then return false end
    if e.since < T.frames(FZ.E_RECAST_AFTER) then return true end
    T.state().s.E.recast = nil
    local d = aim - player.Position
    if d:Length() > T.lu(FZ.E2_RANGE) then d = d:Resized(T.lu(FZ.E2_RANGE)) end
    e.stage = "trick"
    T.play("sfx_Fizz_FizzJumpTwo_OnCast", 0.8)
    T.vo("vo_Fizz_FizzETwo_cast3D", 0.3)
    T.playAction("fizz_spell3c")
    T.dash({ player = player, sp = D.E, rank = e.rank, dir = d:Length() > 1 and d:Normalized() or Vector(1, 0) },
        T.room():GetClampedPosition(player.Position + d, player.Size), FZ.E_DASH, { onEnd = function()
            FZ.land(T, player, false)
        end })
    return true
end
function FZ.land(T, player, big)
    local p, sp = FZ.p(T), D.E
    local e = p.e
    if not e then return end
    p.e = nil
    T.vfxStop(e.fx)
    T.state().s.E.recast = nil
    local radius = big and sp.dv.LargeAoESize or sp.dv.SmallAoESize
    T.vfx(big and "Fizz_E_Land" or "Fizz_E_Land_02", { pos = player.Position })
    T.play(big and "sfx_Fizz_FizzTrickSlam_hit_ground_lrg" or "sfx_Fizz_FizzJumpTwo_hit_ground_sml", 0.8)
    for _, t in ipairs(T.enemiesNear(player.Position, T.lu(radius))) do
        if not t.isGrid then
            T.damage(player, t, T.calc(sp, "EDamage", e.rank), "magic")
            if big then T.slow(t, T.val(sp.dv.SlowAmount, e.rank), sp.dv.SlowDuration) end
            T.vfx("Fizz_E_Land_tar", { follow = t, height = T.midHeight(t) })
        end
    end
end
function FZ.eTick(T, player)
    local p = FZ.p(T)
    local e = p.e
    if not e or e.stage == "trick" then return end
    e.since = e.since + 1
    if T.dashing() then return end
    if e.stage == "balance" then
        T.stopMoving()
        player.Velocity = Vector(0, 0)
        e.left = e.left - 1
        if e.left <= 0 then
            e.stage, e.left = "hop", T.frames(FZ.E_HOP)
            T.state().s.E.recast = nil
            T.buff("playful", { ms = 0.5, seconds = FZ.E_HOP })
            T.playAction("fizz_spell3b")
        end
    else
        e.left = e.left - 1
        if e.left <= 0 then FZ.land(T, player, true) end
    end
end

-- Chum the Waters: a fish that sticks to the first enemy it hits (slowing it) or lands at the spot; the further it
-- flew, the bigger the shark. After DetonationTime the shark erupts: the hooked enemy is knocked up, the rest are
-- knocked back and slowed
function FZ.chum(T, ctx)
    local p, sp, r, player = FZ.p(T), ctx.sp, ctx.rank, ctx.player
    local from = player.Position
    local to = ctx.aim
    local len = math.min((to - from):Length() / T.LU, sp.dv.MaxDistance)
    local function tier(dist) return dist < FZ.R_TIERS[1] and 1 or dist < FZ.R_TIERS[2] and 2 or 3 end
    local function set(pos, e, dist)
        local k = tier(dist)
        local fish = { pos = pos, e = e, tier = k, rank = r, left = T.frames(sp.dv.DetonationTime) }
        local key = ({ "Fizz_R_OrbitFish_small", "Fizz_R_OrbitFish", "Fizz_R_OrbitFish_big" })[k]
        fish.fx = e and T.vfx(key, { follow = e, height = T.midHeight(e), track = sp.dv.DetonationTime })
                    or T.vfx("Fizz_R_DeadFish", { pos = pos, track = sp.dv.DetonationTime })
        fish.ring = T.vfx("Fizz_R_Ring_RedGround", { follow = e, pos = pos, track = sp.dv.DetonationTime })
        if e then T.slow(e, FZ.R_SLOWS[k], sp.dv.DetonationTime) end
        T.play("sfx_Fizz_FizzRMissile_buffactivate", 0.6)
        p.fish[#p.fish + 1] = fish
    end
    local m
    m = T.launch(ctx, { dir = ctx.dir, range = len, speed = sp.speed, width = T.val(sp.dv.MissileWidthTiers, r) / 2, height = 40, vfx = "Fizz_R_mis",
        onArrive = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            set(e.Position, e, (e.Position - from):Length() / T.LU)
        end })
    m.onEnd = function(T, c, pos) set(pos, nil, (pos - from):Length() / T.LU) end
    T.play("sfx_Fizz_FizzRMissile_OnMissileLaunch", 0.7)
end
function FZ.fishTick(T, player)
    local p, sp = FZ.p(T), D.R
    for i = #p.fish, 1, -1 do
        local f = p.fish[i]
        f.left = f.left - 1
        if f.e and alive(f.e) then f.pos = f.e.Position end
        if f.left <= 0 then
            table.remove(p.fish, i)
            T.vfxStop(f.fx)
            T.vfxStop(f.ring)
            local k = f.tier
            local radius = ({ sp.dv.SmallFishSize, sp.dv.MidFishSize, sp.dv.BigFishSize })[k]
            local dmg = T.calc(sp, "SmallSharkDamage", f.rank) * ({ 1, sp.dv.MidDamageMulti, sp.dv.LargeDamageMulti })[k]
            T.vfx(k == 1 and "Fizz_R_tar_Small" or "Fizz_R_Tar", { pos = f.pos })
            T.vfx("Fizz_R_Pool", { pos = f.pos })
            T.play("sfx_Fizz_FizzMarinerDoomBomb_hit", 1)
            for _, e in ipairs(T.enemiesNear(f.pos, T.lu(radius))) do
                if not e.isGrid then
                    T.damage(player, e, dmg, "magic")
                    if f.e and GetPtrHash(e) == GetPtrHash(f.e) then
                        T.knockUp(e, FZ.R_KNOCKUP)
                    else
                        T.knockback(e, f.pos, FZ.R_KNOCKBACK[k])
                    end
                    T.slow(e, FZ.R_SLOWS[k], sp.dv.SlowDuration)
                end
            end
        end
    end
end

local kit = T.define("fizz", {
    base = { hp = 640, hpLvl = 106, regen = 8, regenLvl = 0.7, ad = 58, adLvl = 3, armor = 26, armorLvl = 4.6, mr = 32, mrLvl = 2.05, ms = 335, range = 175, as = 0.658, asLvl = 0.031, windupOffset = -0.097 },
    mana = { 317, 52, 1.2, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "fizz_idle1", run = "fizz_run", death = "fizz_death", runSpeed = 335,   -- no feet in the bins: base move speed
        len = {
            fizz_attack1 = 1.03, fizz_attack2 = 1.03, fizz_attack3 = 1.03, fizz_channel = 1.03,
            fizz_channel_windup = 1.03, fizz_crit = 1.03, fizz_dance = 9.37, fizz_death = 2.03,
            fizz_idle1 = 4.03, fizz_idle2 = 4.37, fizz_idle3 = 4.37, fizz_idle4 = 6.37,
            fizz_idle5 = 4.2, fizz_idle6 = 5.87, fizz_joke = 6.13, fizz_laugh = 5.47,
            fizz_run = 4.03, fizz_spell1 = 1.03, fizz_spell3a = 1.03, fizz_spell3a_idle = 1.03,
            fizz_spell3b = 1.03, fizz_spell3c = 1.03, fizz_spell4 = 1.03, fizz_taunt = 8.37,
        },
        impact = { fizz_attack1 = 7.8, fizz_attack2 = 7.8, fizz_crit = 7.36 },   -- castFrame
    },
    attack = {
        anims = { "fizz_attack1", "fizz_attack2", "fizz_attack2" }, crit = "fizz_crit",
        snd = { "sfx_Fizz_FizzBasicAttack", "sfx_Fizz_FizzBasicAttack2", "sfx_Fizz_FizzWBasicAttack" },
        hit = "Fizz_BA", critHit = "Fizz_BA_crit",
    },
    greet = "vo_Fizz_Move2DStandard",
    killVo = "vo_Fizz_Laugh3DGeneral",
    -- Nimble Fighter: always ghosted; every hit he takes is cut by a flat amount, at most half (FZ.mitigate)
    passive = {
        name = "Nimble Fighter",
        dv = { DamageReduction = 4, DamageReductionMax = 0.5, MonsterDamageReduction = 14, APRatio = 0.01 },
        calc = {
            DamageReductionCalc = function(T, v, c) return v("DamageReduction") + v("APRatio") * T.ap() end,
            MonsterDamageReductionCalc = function(T, v, c) return v("MonsterDamageReduction") + v("APRatio") * T.ap() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Urchin Strike: dash through an enemy, hitting it with his attack plus magic damage (FZ.urchin)
    Q = {
        name = "Urchin Strike", spell = "FizzQ",
        kind = "target",
        cd = { 8.5, 8, 7.5, 7, 6.5, 6, 6 }, cost = 50, cast = 0, anim = "fizz_spell1", range = 550,
        vfx = { cast = "Fizz_Q_cas" },
        snd = { cast = "sfx_Fizz_FizzPiercingStrike_OnCast", hit = false },
        vo = "vo_Fizz_FizzQ_cast3D", voChance = 0.3,
        dv = { Effect1Amount = { 0, 10, 25, 40, 55, 70, 85 }, Effect3Amount = { 550, 650, 750, 850, 950, 1050, 1150 }, Effect4Amount = 1.5, Effect5Amount = 600, Effect6Amount = 1, Effect7Amount = 0.35, Effect8Amount = 40 },
        calc = {
            QDamage = function(T, v, c) return v("Effect1Amount") + 0.55 * T.ap() end,
            TotalDamage = function(T, v, c) return 1 * T.totalAd() end,
        },
        fire = function(T, ctx) FZ.urchin(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Seastone Trident: attacks bleed; the active empowers the next attack (FZ.onAutoHit / FZ.tridentHit)
    W = {
        name = "Seastone Trident", spell = "FizzW",
        kind = "self",
        cd = { 7, 7, 6, 5, 4, 3, 3 }, cost = { 30, 40, 50, 60, 70, 80 }, cast = 0,
        snd = { cast = "sfx_Fizz_FizzW_OnCast", hit = false },
        dv = { DoTBaseDamage = { 15, 30, 45, 60, 75, 90, 105 }, DoTRatio = 0.25, ActiveBaseDamage = { 25, 50, 75, 100, 125, 150, 175 }, ActiveRatio = 0.45, OnHitBuffBaseDamage = { 15, 20, 25, 30, 35, 40, 45 }, OnHitRatio = 0.3, BleedDuration = 3, DoTTicksPerSecond = 2, ActiveDuration = 4, OnHitBuffDuration = 5, OnKillManaRefund = { 20, 30, 40, 50, 60, 70, 80 }, OnKillNewCooldown = 1, PassiveDoTDuration = 3, TurretMod = 0.5, BonusMonsterDamage = 90 },
        calc = {
            DoTDamage = function(T, v, c) return v("DoTBaseDamage") + v("DoTRatio") * T.ap() end,
            ActiveDamage = function(T, v, c) return v("ActiveBaseDamage") + v("ActiveRatio") * T.ap() end,
            OnHitBuffDamage = function(T, v, c) return v("OnHitBuffBaseDamage") + v("OnHitRatio") * T.ap() end,
        },
        empower = {
            seconds = 4, range = 50, anim = "fizz_attack2", snd = "sfx_Fizz_FizzWBasicAttack", dmgType = "magic",
            dmg = function(T, rank, ctx) return T.calc(ctx.sp, "ActiveDamage", rank) end,
            onHit = function(T, ctx, e) FZ.tridentHit(T, ctx, e) end,
        },
        fire = function(T, ctx)
            T.vfx("Fizz_W_buff_self", { model = true, track = 4 })
            T.resetAttack()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Playful / Trickster: untargetable on the trident, then a slowing splash, or recast for a quick small one
    E = {
        name = "Playful / Trickster", spell = "FizzE",
        kind = "custom",
        cd = { 16, 16, 14, 12, 10, 8, 6 }, cost = { 75, 80, 85, 90, 95, 100 }, cast = 0, range = 400,
        vfx = { cast = "Fizz_E_cas" },
        snd = { hit = false },
        vo = "vo_Fizz_FizzE_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 30, 80, 130, 180, 230, 280, 330 }, SmallAoESize = 225, LargeAoESize = 375, SlowDuration = 2, SlowAmount = { 0.35, 0.4, 0.45, 0.5, 0.55, 0.6, 0.65 } },
        calc = {
            EDamage = function(T, v, c) return v("BaseDamage") + 0.95 * T.ap() end,
        },
        pct = { SlowAmount = true },
        fire = function(T, ctx) FZ.playful(T, ctx) end,
        recast = function(T, rc, player, aim) return FZ.trickster(T, player, aim) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Chum the Waters: a fish that hooks the first enemy or lands; a shark sized by its flight erupts 2 s later
    R = {
        name = "Chum the Waters", spell = "FizzR",
        kind = "custom",
        cd = { 120, 120, 100, 80, 80, 80, 80 }, cost = 100, cast = 0.25, anim = "fizz_spell4", range = 1300, speed = 1300,
        vfx = { cast = "Fizz_R_cas" },
        snd = { cast = "sfx_Fizz_FizzR_OnCast", hit = false },
        vo = "vo_Fizz_FizzR_cast3D", voChance = 0.8,
        dv = { SmallDamage = { 60, 180, 300, 420, 540, 660, 780 }, SmallAPRatio = 0.6, MidDamageMulti = 1.25, LargeDamageMulti = 1.5, SmallFishSize = 200, MidFishSize = 325, BigFishSize = 450, MissileWidthTiers = { 40, 80, 120, 160, 200, 240, 280 }, MaxDistance = 1300, DetonationTime = 2, SlowDuration = 2, SlowAmount = 60 },
        calc = {
            SmallSharkDamage = function(T, v, c) return v("SmallDamage") + v("SmallAPRatio") * T.ap() end,
            BigSharkDamage = function(T, v, c) return (c("SmallSharkDamage")) * (v("LargeDamageMulti")) end,
        },
        fire = function(T, ctx) FZ.chum(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { bleeds = {}, fish = {} } end,
        ghost = function(T) return true end,
        mitigate = function(T, player, dmg) return FZ.mitigate(T, player, dmg) end,
        ignoreHit = function(T) local e = FZ.p(T).e; return e ~= nil end,   -- untargetable on the trident
        onAutoHit = function(T, player, t) FZ.onAutoHit(T, player, t) end,
        tick = function(T, player)
            FZ.bleedTick(T, player)
            FZ.eTick(T, player)
            FZ.fishTick(T, player)
        end,
        newRoom = function(T)
            local p = FZ.p(T)
            p.bleeds, p.fish, p.e = {}, {}, nil
        end,
    },
}) D = kit.def
