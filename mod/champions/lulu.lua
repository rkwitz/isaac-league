-- Lulu. Numbers from ../reference/league/lulu (scripts/champ_info.py lulu), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local LU = {}
LU.PIX_SPEED, LU.PIX_WIDTH = 900, 30    -- LuluPassiveMissile
LU.PIX_GAP = 0.1                     -- the three bolts leave this far apart (not given: a guess)
LU.PIX_OFFSET = 70                   -- Pix floats this far behind her shoulder (a guess)
LU.Q_RANGE, LU.Q_SPEED, LU.Q_WIDTH = 950, 1450, 60   -- LuluQMissile
LU.Q_SLOW_TIME = 1                   -- the 80% slow decays over 2 s: held at full for 1 s (the average)
LU.W_SPEED = 2250                    -- LuluWTwo
LU.W_ENEMY_MS = 300                  -- Whimsy's 60 flat slow is taken against this speed (a guess)
LU.R_SCALE = 1.4                     -- the wiki: Wild Growth makes her 40% bigger
LU.PIX_LENS = { lulu_faerie_attack = 1.03, lulu_faerie_idle1 = 2.4 }
LU.CRITTER_LENS = { lulu_squill_idle = 1.3, lulu_squill_run = 0.87 }

function LU.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- Pix: a pet that floats by her (or by the enemy Help, Pix! sent him to) and fires 3 bolts whenever she attacks
function LU.pix(T)
    local p, player = LU.p(T), T.player()
    if p.pix and not p.pix.gone then return p.pix end
    p.pix = T.pet({ model = "lulu_pix", pos = player.Position, seconds = 1e7, ms = 0, range = 0,
        anims = { idle = "lulu_faerie_idle1", run = "lulu_faerie_idle1", attacks = { "lulu_faerie_attack" }, death = "lulu_faerie_idle1",
                  dormant = "lulu_faerie_idle1" },
        lens = LU.PIX_LENS })
    p.pix.dormant = true
    return p.pix
end
function LU.pixPos(T, player)
    local h = LU.p(T).hamper
    if h and alive(h.e) then
        local d = h.e.Position - player.Position
        local dir = d:Length() > 1 and d:Normalized() or Vector(1, 0)
        return h.e.Position + dir * (h.e.Size + T.lu(40))   -- the enemy's far side
    end
    local v = player.Velocity
    local back = v:Length() > 0.5 and v:Normalized() * -1 or Vector(-1, -1):Normalized()
    return player.Position + back * T.lu(LU.PIX_OFFSET)
end
function LU.pixTick(T, player)
    local p = LU.p(T)
    local px = LU.pix(T)
    px.dormant, px.left = true, 1e7
    local goal = LU.pixPos(T, player)
    px.pos = px.pos + (goal - px.pos) * 0.25
    local face = (T.S.attackTarget and alive(T.S.attackTarget) and T.S.attackTarget.Position) or (player.Position + player.Velocity * 10)
    local f = face - px.pos
    if f:Length() > 0.1 then px.yaw = math.atan(f.X, f.Y) end
    for i = #p.bolts, 1, -1 do
        local b = p.bolts[i]
        b.wait = b.wait - 1
        if b.wait <= 0 then
            table.remove(p.bolts, i)
            if alive(b.t) then
                local ctx = { player = player, rank = 1, sp = D.passive, key = "P" }
                T.launch(ctx, { from = px.pos, target = b.t, speed = LU.PIX_SPEED, vfx = "Lulu_Pix_BA_mis", height = 90,
                    onArrive = function(T, c, e)
                        T.damage(player, e, T.calc(D.passive, "TotalDamage", 1), "magic")
                        T.vfx("Lulu_Pix_BA_tar", { follow = e, height = T.midHeight(e) })
                        T.play("sfx_Lulu_LuluPassiveMissile_hit", 0.3)
                    end })
            end
        end
    end
end
function LU.volley(T, t)
    local p = LU.p(T)
    LU.pixPlay(T, "lulu_faerie_attack")
    T.play("sfx_Lulu_LuluPassiveMissileController_OnMissileCast", 0.4)
    for i = 1, D.passive.dv.NumberOfBolts do p.bolts[#p.bolts + 1] = { t = t, wait = 1 + T.frames(LU.PIX_GAP) * (i - 1) } end
end
function LU.pixPlay(T, anim)
    local c = LU.p(T).pix
    if c then c.anim, c.time, c.flags = anim, 0, 2 end
end

-- Glitterlance: she and Pix each fire a piercing bolt toward the aim; TotalDamage and a slow from the first,
-- BonusMissileDamage (half) from a second bolt on the same enemy
function LU.glitterlance(T, ctx)
    local p, player = LU.p(T), ctx.player
    local aim = ctx.point or ctx.aim or (player.Position + ctx.dir * T.lu(LU.Q_RANGE))
    local hits = {}
    local function bolt(from, dir)
        local c = { player = player, rank = ctx.rank, sp = D.Q, key = "Q", dir = dir, hits = {} }
        T.launch(c, { from = from, dir = dir, range = LU.Q_RANGE, speed = LU.Q_SPEED, width = LU.Q_WIDTH, pierce = true, height = 70, vfx = "Lulu_Q_mis",
            spec = { onHit = function(T, cc, e)
                if e.isGrid then return end
                local h = GetPtrHash(e)
                local second = hits[h]
                hits[h] = true
                local dmg = T.calc(D.Q, "TotalDamage", ctx.rank) * (second and D.Q.dv.DoubleHitBonus or 1) * (T.isChampion(e) and 1 or D.Q.dv.MinionMod)
                T.damage(player, e, dmg, "magic")
                T.slow(e, -D.Q.dv.SlowAmount, LU.Q_SLOW_TIME)
                T.vfx("Lulu_Q_tar", { follow = e, height = T.midHeight(e) })
                T.vfx("Lulu_Q_tar_slow", { follow = e, height = T.midHeight(e), track = D.Q.dv.SlowDuration })
                T.play("sfx_Lulu_LuluQ_hit", 0.5)
            end } })
    end
    bolt(player.Position, ctx.dir)
    local px = LU.pix(T)
    local d = aim - px.pos
    bolt(px.pos, d:Length() > 1 and d:Normalized() or ctx.dir)
    LU.pixPlay(T, "lulu_faerie_attack")
    T.play("sfx_Lulu_LuluQMissile_OnMissileLaunch", 0.5)
    T.play("sfx_Lulu_LuluQMissileTwo_OnMissileLaunch", 0.4)
end

-- Whimsy: an enemy near the cursor is polymorphed (a harmless critter, confused and 60 slower) for CCDuration;
-- with no enemy there she takes it herself: TotalMS move speed and ASBonus attack speed
function LU.whimsy(T, ctx)
    local p, player = LU.p(T), ctx.player
    local t = T.targetAt(player, ctx.point or ctx.aim or player.Position, D.W.range)
    if not t then
        local sec = T.val(D.W.dv.MSDuration, ctx.rank)
        T.buff("whimsy", { ms = T.calc(D.W, "TotalMS", ctx.rank), as = T.val(D.W.dv.ASBonus, ctx.rank), seconds = sec })
        T.vfx("Lulu_W_buf_ally", { model = true, track = sec })
        T.vfx("Lulu_W_Tar_Ally", { model = true })
        T.play("sfx_Lulu_LuluWBuff_OnBuffActivate", 0.6)
        T.vo("vo_Lulu_LuluW_cast3DAlly", 0.4)
        return
    end
    T.vo("vo_Lulu_LuluW_cast3DEnemy", 0.4)
    T.play("sfx_Lulu_LuluWTwo_OnMissileLaunch", 0.5)
    T.launch(ctx, { target = t, speed = LU.W_SPEED, vfx = "Lulu_W_Mis", height = 70, onArrive = function(T, c, e)
        local sec = T.val(D.W.dv.CCDuration, ctx.rank)
        T.vfx("Lulu_W_Tar_Enemy", { follow = e, height = T.midHeight(e) })
        T.vfx("Lulu_W_tar_01", { follow = e, height = T.midHeight(e), track = sec })
        T.play("sfx_Lulu_LuluWTwo_OnHit", 0.6)
        e:AddConfusion(EntityRef(player), T.frames(sec), false)
        T.slow(e, -D.W.dv.SlowAmount / LU.W_ENEMY_MS, sec)   -- 60 flat, as a share of an enemy's ~300 speed
        LU.polymorph(T, e, sec)
    end })
end
function LU.polymorph(T, e, sec)
    local p = LU.p(T)
    local h = GetPtrHash(e)
    local old = p.morphs[h]
    if old then old.left = T.frames(sec); return end
    local c = T.pet({ model = "lulu_critter", pos = e.Position, seconds = 1e7, ms = 0, range = 0,
        anims = { idle = "lulu_squill_idle", run = "lulu_squill_run", attacks = { "lulu_squill_idle" }, death = "lulu_squill_idle",
                  dormant = "lulu_squill_idle" },
        lens = LU.CRITTER_LENS })
    c.dormant = true
    p.morphs[h] = { e = e, pet = c, left = T.frames(sec), vis = e.Visible }
    e.Visible = false
end
function LU.unmorph(T, h)
    local p = LU.p(T)
    local m = p.morphs[h]
    if not m then return end
    p.morphs[h] = nil
    if m.e:Exists() then m.e.Visible = true end
    m.pet.gone = true
    local l = T.pets()
    for i = #l, 1, -1 do if l[i] == m.pet then table.remove(l, i) end end
    T.play("sfx_Lulu_LuluWTwo_OnBuffDeactivate", 0.4)
end
function LU.morphTick(T)
    local p = LU.p(T)
    for h, m in pairs(p.morphs) do
        m.left = m.left - 1
        if m.left <= 0 or not alive(m.e) then LU.unmorph(T, h)
        else
            local c = m.pet
            c.pos, c.left, c.dormant = m.e.Position, 1e7, true
            local v = m.e.Velocity
            c.o.anims.dormant = v:Length() > 0.3 and "lulu_squill_run" or "lulu_squill_idle"
            if v:Length() > 0.1 then c.yaw = math.atan(v.X, v.Y) end
        end
    end
end

-- Help, Pix!: an enemy near the cursor takes TotalDamage and Pix hampers it for 4 s (Glitterlance's second bolt
-- comes from there); with no enemy there Pix shields her for TotalShield (2.5 s)
function LU.helpPix(T, ctx)
    local p, player = LU.p(T), ctx.player
    local t = T.targetAt(player, ctx.point or ctx.aim or player.Position, D.E.range)
    T.vfx("Lulu_Pix_E_Teleport", { pos = LU.pix(T).pos })
    if not t then
        p.hamper = nil
        T.shield(T.calc(D.E, "TotalShield", ctx.rank), D.E.dv.ShieldDuration)
        T.vfx("Lulu_E_tar_ally", { model = true, track = D.E.dv.ShieldDuration })
        T.play("sfx_Lulu_LuluFaerieShield_OnBuffActivate", 0.6)
        return
    end
    T.damage(player, t, T.calc(D.E, "TotalDamage", ctx.rank), "magic")
    T.vfx("Lulu_E_Tar_Enemy", { follow = t, height = T.midHeight(t), track = D.E.dv.PixOnEnemyDuration })
    T.play("sfx_Lulu_LuluFaerieBurn_OnBuffActivate", 0.6)
    p.hamper = { e = t, left = T.frames(D.E.dv.PixOnEnemyDuration) }
    LU.pix(T).pos = t.Position
end
function LU.hamperTick(T)
    local p = LU.p(T)
    local h = p.hamper
    if not h then return end
    h.left = h.left - 1
    if h.left <= 0 or not alive(h.e) then
        p.hamper = nil
        T.play("sfx_Lulu_LuluFaerieOverride_blink", 0.4)
    end
end

-- Wild Growth (on herself): enemies within 400 are knocked up for 1 s; for 7 s she is 40% bigger with
-- TotalBonusHealth and slows everything within 400 by SlowPercent
function LU.wildGrowth(T, ctx)
    local p, player = LU.p(T), ctx.player
    local dv = D.R.dv
    local hp = T.calc(D.R, "TotalBonusHealth", ctx.rank)
    T.buff("wild", { hp = hp, seconds = dv.BuffDuration, onEnd = function()
        LU.p(T).grow = nil
        T.vfx("Lulu_R_tar_buf_end", { model = true })
        T.play("sfx_Lulu_LuluR_OnBuffDeactivate", 0.5)
    end })
    T.heal(player, hp)
    p.grow = { rank = ctx.rank, next = 0 }
    T.vo("vo_Lulu_LuluR_cast3D", 0.5)
    T.vfx("Lulu_R_Tar_buf", { model = true, track = dv.BuffDuration })
    T.vfx("Lulu_R_tar_slow", { model = true, track = dv.BuffDuration })
    T.play("sfx_Lulu_LuluR_OnBuffActivate", 0.7)
    T.play("sfx_Lulu_LuluRBoom_OnBuffActivate", 0.7)
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(dv.AoERadius))) do
        if not e.isGrid and T.validTarget(e) then
            T.knockUp(e, dv.KnockbackDuration)
            T.knockback(e, player.Position, dv.KnockbackDistance)
            T.vfx("Lulu_R_tar_knockup", { follow = e, height = T.midHeight(e) })
        end
    end
    T.recache()
end
function LU.growTick(T, player)
    local g = LU.p(T).grow
    if not g then return end
    g.next = g.next - 1
    if g.next > 0 then return end
    g.next = 8
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.R.dv.AoERadius))) do
        if not e.isGrid and T.validTarget(e) then T.slow(e, T.val(D.R.dv.SlowPercent, g.rank) / 100, 0.25 + 8 / T.FPS) end
    end
end

local kit = T.define("lulu", {
    base = { hp = 565, hpLvl = 92, regen = 6, regenLvl = 0.6, ad = 47, adLvl = 2.6, armor = 26, armorLvl = 4.6, mr = 30, mrLvl = 1.3, ms = 330, range = 550, as = 0.625, asLvl = 0.0225, windupOffset = -0.1125 },
    mana = { 350, 55, 2.2, 0.12 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "lulu_idle1", run = "lulu_run2", death = "lulu_death", runSpeed = 312.2,   -- the run clip's own speed (feet) x skin scale
        len = {
            lulu_attack1 = 1.17, lulu_attack2 = 1.03, lulu_channel = 1.1, lulu_channel_windup = 1.1,
            lulu_dance = 6.3, lulu_death = 4.2, lulu_idle0 = 4.63, lulu_idle1 = 7.37,
            lulu_idle2 = 5.2, lulu_idle3 = 5.07, lulu_idle4 = 9.1, lulu_joke = 5.7,
            lulu_laugh = 4.63, lulu_run = 2.03, lulu_run2 = 2.03, lulu_run3 = 3.37,
            lulu_spell1 = 1.3, lulu_spell2 = 0.97, lulu_spell3 = 1.03, lulu_spell4 = 1.03,
            lulu_taunt = 4.37,
        },
        impact = { lulu_attack1 = 7.5, lulu_attack2 = 7.5 },   -- castFrame
    },
    attack = {
        anims = { "lulu_attack1", "lulu_attack2" }, crit = "lulu_attack2",
        snd = { "sfx_Lulu_LuluBasicAttack", "sfx_Lulu_LuluBasicAttack2" },
        missile = { vfx = "Lulu_BA_mis", speed = 1450 },
        hit = "Lulu_BA_tar",
    },
    greet = "vo_Lulu_Move2DStandard",
    killVo = "vo_Lulu_Laugh3DGeneral",
    passive = {
        name = "Pix, Faerie Companion",
        dv = { NumberOfBolts = 3, APRatioPerHit = 0.05 },
        calc = {
            TotalDamage = function(T, v, c) return T.byLevel(5, 39) + v("APRatioPerHit") * T.ap() end,
            CombinedDamage = function(T, v, c) return (c("TotalDamage")) * (v("NumberOfBolts")) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Glitterlance: LU.glitterlance
    Q = {
        name = "Glitterlance", spell = "LuluQ",
        indicatorFrom = function(T) return { LU.pix(T).pos } end,   -- Pix's bolt
        kind = "line",
        cd = 7, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, anim = "lulu_spell1", range = LU.Q_RANGE, width = LU.Q_WIDTH,
        snd = { hit = false },   -- the cast sounds come from the spell names
        dv = { MinionMod = 0.7, DoubleHitBonus = 0.5, APRatio = 0.5, BaseDamage = { 25, 60, 95, 130, 165, 200, 235 }, SlowAmount = -0.8, SlowDuration = 2, SlowDecayTicks = 8 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            BonusMissileDamage = function(T, v, c) return (v("BaseDamage") + v("APRatio") * T.ap()) * v("DoubleHitBonus") end,
        },
        fire = function(T, ctx) LU.glitterlance(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Whimsy: LU.whimsy (an enemy at the cursor, else herself)
    W = {
        name = "Whimsy", spell = "LuluW",
        kind = "circle",
        cd = 18, cost = 65, cast = 0.175, anim = "lulu_spell2", range = 650, radius = 80,
        snd = { hit = false },
        dv = { BaseMS = 0.25, CCDuration = { 1, 1.2, 1.4, 1.6, 1.8, 2, 2.2 }, SlowAmount = -60, MSDuration = { 2.75, 3, 3.25, 3.5, 3.75, 4, 4.25 }, AmountToMultiplyCoefficient2ByForPurposesOfCalculatingMovementSpeed = 0.01, ASBonus = { 0.2, 0.2, 0.225, 0.25, 0.275, 0.3, 0.3 }, Effect1Amount = 0.25, Effect3Amount = { 1, 1.2, 1.4, 1.6, 1.8, 2, 2.2 }, Effect4Amount = -60, Effect5Amount = { 2.75, 3, 3.25, 3.5, 3.75, 4, 4.25 }, Effect6Amount = 0.01, Effect7Amount = { 0.2, 0.2, 0.225, 0.25, 0.275, 0.3, 0.3 } },
        calc = {
            TotalMS = function(T, v, c) return v("BaseMS") + 0.0005 * T.ap() end,
        },
        pct = { TotalMS = true },
        fire = function(T, ctx) LU.whimsy(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Help, Pix!: LU.helpPix (an enemy at the cursor, else herself)
    E = {
        name = "Help, Pix!", spell = "LuluE",
        kind = "circle",
        cd = { 10, 10, 9.5, 9, 8.5, 8, 7.5 }, cost = { 60, 65, 70, 75, 80, 85 }, cast = 0.175, anim = "lulu_spell3", range = 650, radius = 80,
        snd = { hit = false },
        dv = { BaseDamage = { 30, 70, 110, 150, 190, 230, 270 }, DamageAPRatio = 0.5, BaseShield = { 30, 70, 110, 150, 190, 230, 270 }, ShieldAPRatio = 0.5, ShieldDuration = 2.5, PixOnAllyDuration = 6, PixOnEnemyDuration = 4, Effect1Amount = 6, Effect3Amount = 50, Effect5Amount = 25, Effect6Amount = 4, Effect7Amount = 2.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("DamageAPRatio") * T.ap() end,
            TotalShield = function(T, v, c) return v("BaseShield") + v("ShieldAPRatio") * T.ap() end,
        },
        fire = function(T, ctx) LU.helpPix(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Wild Growth (on herself): LU.wildGrowth
    R = {
        name = "Wild Growth", spell = "LuluR",
        kind = "self",
        cd = { 130, 120, 100, 80, 60, 40, 20 }, cost = { 100, 100, 100, 100, 100, 0 }, cast = 0.25, anim = "lulu_spell4", radius = 400,
        snd = { hit = false },
        dv = { BonusHealth = { 125, 275, 425, 575, 725, 875, 1025 }, SlowPercent = { 15, 30, 45, 60, 75, 90, 105 }, BuffDuration = 7, AoERadius = 400, KnockbackDuration = 1, KnockbackDistance = 275 },
        calc = {
            TotalBonusHealth = function(T, v, c) return v("BonusHealth") + 0.55 * T.ap() end,
        },
        fire = function(T, ctx) LU.wildGrowth(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { bolts = {}, morphs = {} } end,
        modelScale = function(T) if LU.p(T).grow then return LU.R_SCALE end end,
        attackAnim = function(T, n, player, t)
            if t and not t.isGrid then LU.volley(T, t) end
        end,
        tick = function(T, player)
            LU.pixTick(T, player)
            LU.morphTick(T)
            LU.hamperTick(T)
            LU.growTick(T, player)
        end,
        newRoom = function(T, player)   -- Pix (a pet) comes along on his own
            local p = LU.p(T)
            for h in pairs(p.morphs) do LU.unmorph(T, h) end
            p.bolts, p.hamper = {}, nil
            LU.pix(T).pos = player.Position
        end,
    },
}) D = kit.def
