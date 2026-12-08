-- Qiyana. Numbers from ../reference/league/qiyana (scripts/champ_info.py qiyana), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local QI = {}
-- Isaac's terrain for her three Elements: rocks, blocks and walls are Terrain; pits are River; grass decorations,
-- cobwebs and poop are Brush
QI.FX = { rock = "Earth", water = "Ice", grass = "Grass" }
QI.SND = { rock = "Rock", water = "Water", grass = "Grass" }
QI.P_CD = 25                                   -- the tooltip: once a target every 25 s
QI.Q_FALLOFF2 = 0.35                           -- wiki: Terrain's bonus on targets after the first
QI.Q_BLAST, QI.Q_BLAST_W = 365, 125            -- wiki: Elemental Wrath reaches 865 (500 flight, then the blast), 250 wide
QI.Q_CANOPY_W = 125                            -- the canopy's half width (the wiki gives none)
QI.W_RANGE, QI.W_PICK, QI.W_DASH = 1100, 366, 300   -- wiki: target range, the radius she picks terrain in, dash 300
QI.W_RANGE_BONUS = 25                          -- wiki: +25 range while holding an Element
QI.COMBAT = 3                                  -- seconds after a hit she counts as in combat
QI.E_REACH = 250                               -- wiki: damage if the target is within 250 on arrival
QI.R_RANGE, QI.R_W, QI.R_SPEED, QI.R_KB = 875, 140, 2000, 375   -- wiki: range, 280 wide, knock-back 375
QI.R_EDGE, QI.R_SPREAD, QI.R_DELAY = 220, 1100, 0.5   -- the burst reach off each cell; how far along the edge it runs;
                                                      -- River and Brush go off after this delay (none given)

function QI.p(T) return T.state().p end

function QI.cellType(room, i)
    if i < 0 or i >= room:GetGridSize() then return "rock" end
    local g = room:GetGridEntity(i)
    local t = g and g:GetType()
    if t == GridEntityType.GRID_DECORATION or t == GridEntityType.GRID_SPIDERWEB or t == GridEntityType.GRID_POOP then
        if t ~= GridEntityType.GRID_POOP or g.State < 1000 then return "grass" end
        return nil
    end
    local c = room:GetGridCollision(i)
    if c == GridCollisionClass.COLLISION_PIT then return "water" end
    if c ~= GridCollisionClass.COLLISION_NONE then return "rock" end
    return nil
end
function QI.typeAt(pos)
    local room = Game():GetRoom()
    if not room:IsPositionInRoom(pos, 0) then return "rock" end
    return QI.cellType(room, room:GetGridIndex(pos))
end
-- the nearest Element to a point, within W_PICK of it
function QI.pick(T, pos)
    local room = Game():GetRoom()
    local best, bestD, bestPos
    local r = T.lu(QI.W_PICK)
    for i = 0, room:GetGridSize() - 1 do
        local gp = room:GetGridPosition(i)
        local d = gp:Distance(pos)
        if d <= r + 20 and (not bestD or d < bestD) then
            local t = QI.cellType(room, i)
            if t then best, bestD, bestPos = t, d, gp end
        end
    end
    -- the room's walls
    if not best and not room:IsPositionInRoom(pos, -T.lu(QI.W_PICK)) then
        best, bestPos = "rock", pos
    end
    return best, bestPos
end

-- Royal Privilege: her first hit on each enemy deals FinalDamage more (once a target every 25 s)
function QI.privilege(T, player, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p = QI.p(T)
    local h = GetPtrHash(e)
    if (p.priv[h] or 0) > T.frame() then return end
    p.priv[h] = T.frame() + T.frames(QI.P_CD)
    T.damage(player, e, T.calc(D.passive, "FinalDamage", 1), "physical", true)
    T.vfx("Qiyana_P_FirstHit_" .. (p.elem and QI.FX[p.elem] or "NoEle"), { follow = e, height = T.midHeight(e) })
end

-- Terrashape's passive: with an Element her attacks and abilities deal OnHitDamage more magic damage
function QI.enchantHit(T, player, e)
    if not QI.p(T).elem or T.rank("W") <= 0 or e.isGrid or not T.validTarget(e) then return end
    T.damage(player, e, T.calc(D.W, "OnHitDamage", T.rank("W")), "magic", false)
end

function QI.setElement(T, player, kind)
    local p = QI.p(T)
    if p.elem ~= kind then p.priv = {} end   -- a new Element resets Royal Privilege
    p.elem = kind
    T.vfxStop(p.blade)
    p.blade = kind == "grass" and T.vfx("Qiyana_Blade_Idle_Grass", { model = true }) or nil
    T.vfx("Qiyana_W_Gain_" .. QI.FX[kind], { model = true })
    T.play("sfx_Qiyana_QiyanaWMis_" .. QI.SND[kind] .. "_OnMissileCast", 0.8)
    T.vo("vo_Qiyana_QiyanaWMis_" .. QI.SND[kind] .. "_hit3D", 0.4)
end

-- Edge of Ixtal (no Element): a slash in a line. Elemental Wrath: the Element flies 500 to the first enemy, then
-- blasts on in a line; the first enemy takes it all, the rest 75%. River roots then slows, Terrain hits harder below
-- half health, Brush leaves a canopy that hides her
function QI.qHit(T, ctx, e, first)
    local p, sp, player = QI.p(T), ctx.sp, ctx.player
    local elem = ctx.elem
    local dmg = T.calc(sp, elem and "EnchantedDamage" or "VanillaDamage", ctx.rank)
    if not first then dmg = dmg * sp.dv.FalloffMod end
    if elem == "rock" then
        local hp, maxHp = T.leagueHp(e)
        if hp < maxHp * sp.dv.CritThreshold then
            if first then dmg = dmg + T.calc(sp, "TremorDamage", ctx.rank) else dmg = dmg * (1 + QI.Q_FALLOFF2) end
        end
    end
    T.damage(player, e, dmg, "physical", true)
    QI.privilege(T, player, e)
    QI.enchantHit(T, player, e)
    if elem == "water" then
        T.root(e, sp.dv.RootDuration)
        T.slow(e, -sp.dv.SlowPotency, sp.dv.RootDuration + sp.dv.SlowDuration)
        T.vfx("Qiyana_Q_Hit_Freeze", { follow = e, height = T.midHeight(e) })
    end
    T.vfx(elem and ("Qiyana_Q_hit_" .. (elem == "rock" and "Earth" or (elem == "water" and "Water" or "Grass"))) or "Qiyana_Q_hit_Noele",
        { follow = e, height = T.midHeight(e) })
    if not ctx.hitSnd then
        ctx.hitSnd = true
        T.play(elem and ("sfx_Qiyana_QiyanaQ_" .. QI.SND[elem] .. "_hit") or "sfx_Qiyana_QiyanaQ_hit", 0.7)
    end
end
function QI.qFire(T, ctx)
    local p, sp, player = QI.p(T), ctx.sp, ctx.player
    ctx.elem = p.elem
    ctx.hits = {}
    local first = true
    local function hitAll(list)
        for _, e in ipairs(list) do
            if not e.isGrid and T.validTarget(e) and not ctx.hits[GetPtrHash(e)] then
                ctx.hits[GetPtrHash(e)] = true
                QI.qHit(T, ctx, e, first)
                first = false
            end
        end
    end
    if not ctx.elem then
        T.vfx("Qiyana_Q_mis_NoEle", { pos = player.Position, dir = ctx.dir })
        hitAll(T.inLine(player.Position, ctx.dir, T.lu(sp.range), T.lu(sp.width)))
        return
    end
    local ex = QI.FX[ctx.elem]
    T.play("sfx_Qiyana_QiyanaQ_" .. QI.SND[ctx.elem] .. "_OnCast", 0.8)
    local function blast(T, c, pos)
        T.play("sfx_Qiyana_QiyanaQ_ExplosionMissile_" .. QI.SND[ctx.elem] .. "_cast", 0.8)
        T.vfx("Qiyana_Q_Cas_" .. ex, { pos = pos, dir = ctx.dir })
        hitAll(T.inLine(pos, ctx.dir, T.lu(QI.Q_BLAST), T.lu(QI.Q_BLAST_W)))
        if ctx.elem == "grass" then QI.canopy(T, player.Position, pos + ctx.dir * T.lu(QI.Q_BLAST)) end
    end
    local m = T.launch(ctx, { dir = ctx.dir, range = 500, speed = 1600, width = 100, height = 40, vfx = "Qiyana_Q_mis_" .. ex,
        onArrive = function(T, c, e)
            if not e.isGrid and T.validTarget(e) and not ctx.hits[GetPtrHash(e)] then
                ctx.hits[GetPtrHash(e)] = true
                QI.qHit(T, ctx, e, true)
                first = false
            end
            blast(T, c, e.Position)
        end })
    m.onEnd = blast
end
-- the canopy: while she stays in it she is camouflaged and 20% faster, until she attacks or casts (not Terrashape)
function QI.canopy(T, a, b)
    local p, sp = QI.p(T), D.Q
    QI.canopyEnd(T, true)
    local mid = (a + b) * 0.5
    p.canopy = { a = a, b = b, left = T.frames(sp.dv.StealthDuration), in_ = false,
                 fx = T.vfx("Qiyana_Q_Grass_StealthZone", { pos = mid, dir = T.dirTo(a, b), track = sp.dv.StealthDuration }) }
end
function QI.inCanopy(T, pos)
    local c = QI.p(T).canopy
    if not c then return false end
    local ab = c.b - c.a
    local len = ab:Length()
    if len < 1 then return pos:Distance(c.a) <= T.lu(QI.Q_CANOPY_W) end
    local t = math.max(0, math.min(1, (pos - c.a):Dot(ab) / (len * len)))
    return pos:Distance(c.a + ab * t) <= T.lu(QI.Q_CANOPY_W)
end
function QI.canopyEnd(T, quiet)
    local p = QI.p(T)
    local c = p.canopy
    if not c then return end
    p.canopy = nil
    T.vfxStop(c.fx)
    T.endBuff("Canopy")
    if c.in_ and not quiet then T.play("sfx_Qiyana_QiyanaQ_Grass_Stealth_Buff_OnBuffDeactivate", 0.6) end
end
function QI.canopyTick(T, player)
    local p = QI.p(T)
    local c = p.canopy
    if not c then return end
    c.left = c.left - 1
    local inside = QI.inCanopy(T, player.Position)
    if c.in_ and not inside then QI.canopyEnd(T); return end
    if inside and not c.in_ then T.play("sfx_Qiyana_QiyanaQ_Grass_Stealth_oba", 0.6) end
    c.in_ = inside
    if inside then
        T.buff("Canopy", { ms = D.Q.dv.Haste, seconds = 0.1 })
        if T.frame() % 10 == 0 then   -- Isaac's monsters lose track of her (camouflage)
            for _, e in ipairs(T.enemiesNear(player.Position, 2000)) do
                if not e.isGrid and not e:IsBoss() then e:AddConfusion(EntityRef(player), 12, false) end
            end
        end
    end
    if c.left <= 0 then QI.canopyEnd(T) end
end

-- Supreme Display of Talent: a shockwave that knocks enemies back and bursts on terrain: the burst runs along the
-- edge (the connected solid cells within R_SPREAD), stunning 1 s near her down to 0.5 s at full range; pits and
-- brush it crossed go off after a delay too
function QI.rBurst(T, player, rank, pos, kind, travelled)
    local sp = D.R
    local f = math.min(1, travelled / T.lu(QI.R_RANGE))
    local stun = sp.dv.StunDuration - (sp.dv.StunDuration - sp.dv.StunDurationMin) * f
    local done = {}
    local cells = { pos }
    if kind == "rock" then   -- the edge: flood the solid cells joined to where it hit
        local room = Game():GetRoom()
        local w = room:GetGridWidth()
        local start = room:GetGridIndex(pos)
        local seen, queue = {}, { start }
        while #queue > 0 and #cells < 80 do
            local i = table.remove(queue, 1)
            if i >= 0 and i < room:GetGridSize() and not seen[i] then
                seen[i] = true
                local gp = room:GetGridPosition(i)
                if gp:Distance(pos) <= T.lu(QI.R_SPREAD) and QI.cellType(room, i) == "rock" then
                    cells[#cells + 1] = gp
                    for _, n in ipairs({ i - 1, i + 1, i - w, i + w }) do queue[#queue + 1] = n end
                end
            end
        end
        T.vfx("Qiyana_R_Rock_Mis_Left", { pos = pos })
        T.vfx("Qiyana_R_Rock_Mis_Right", { pos = pos })
        T.play("sfx_Qiyana_QiyanaR_Rock_hit", 1)
    else
        T.vfx(kind == "water" and "Qiyana_R_Hit_Ice" or "Qiyana_R_Hit_Grass", { pos = pos })
        T.play("sfx_Qiyana_QiyanaR_" .. QI.SND[kind] .. "_hit", 0.9)
    end
    local reach = T.lu(QI.R_EDGE)
    local any = false
    for _, c in ipairs(cells) do
        for _, e in ipairs(T.enemiesNear(c, reach)) do
            local h = not e.isGrid and GetPtrHash(e)
            if h and not done[h] and T.validTarget(e) then
                done[h] = true
                any = true
                T.damage(player, e, T.calc(sp, "Damage", rank), "physical", true)
                T.maxHpDamage(player, e, sp.dv.PercentHPDamageBaseRock, "physical", T.calc(sp, "MonsterCap", rank))
                T.stun(e, stun)
                QI.privilege(T, player, e)
                T.vfx(kind == "rock" and "Qiyana_R_Tar_Wall" or (kind == "water" and "Qiyana_R_Tar_Water_Stun" or "Qiyana_R_Tar_Grass_Stun"),
                    { follow = e, height = T.midHeight(e) })
            end
        end
    end
    if any then T.play("sfx_Qiyana_QiyanaR_" .. QI.SND[kind] .. "_stun", 0.8) end
end
function QI.rTick(T, player)
    local p = QI.p(T)
    for i = #p.rPend, 1, -1 do
        local b = p.rPend[i]
        b.left = b.left - 1
        if b.left <= 0 then
            table.remove(p.rPend, i)
            QI.rBurst(T, player, b.rank, b.pos, b.kind, b.travelled)
        end
    end
    local r = p.r
    if not r then return end
    local step = math.min(T.perFrame(QI.R_SPEED), r.left)
    local room = Game():GetRoom()
    for _, e in ipairs(T.inLine(r.pos, r.dir, step, T.lu(QI.R_W))) do
        if not e.isGrid and T.validTarget(e) and not r.hit[GetPtrHash(e)] then
            r.hit[GetPtrHash(e)] = true
            T.knockback(e, e.Position - r.dir * 10, QI.R_KB)
            T.play("sfx_Qiyana_QiyanaRMis_OnHit", 0.6)
        end
    end
    r.pos = r.pos + r.dir * step
    r.left = r.left - step
    r.travelled = r.travelled + step
    T.moveVfx(r.fx, r.pos, r.dir)
    local kind = QI.typeAt(r.pos + r.dir * 10)
    if kind == "rock" then
        p.r = nil
        T.vfxStop(r.fx)
        T.play("sfx_Qiyana_QiyanaR_Rock_start", 0.9)
        QI.rBurst(T, player, r.rank, r.pos + r.dir * 10, "rock", r.travelled)
        return
    elseif kind and not r.crossed[room:GetGridIndex(r.pos)] then   -- River and Brush it passes go off after a delay
        r.crossed[room:GetGridIndex(r.pos)] = true
        p.rPend[#p.rPend + 1] = { pos = room:GetGridPosition(room:GetGridIndex(r.pos)), kind = kind, rank = r.rank,
                                  travelled = r.travelled, left = T.frames(QI.R_DELAY) }
        T.vfx(kind == "water" and "Qiyana_R_Indicator_Ice" or "Qiyana_R_Indicator_Grass", { pos = r.pos, track = QI.R_DELAY })
        if kind == "water" then T.play("sfx_Qiyana_QiyanaR_Water_omc", 0.6) end
    end
    if r.left <= 0 then p.r = nil; T.vfxStop(r.fx) end
end

local kit = T.define("qiyana", {
    base = { hp = 590, hpLvl = 115, regen = 8, regenLvl = 0.9, ad = 64, adLvl = 3.1, armor = 31, armorLvl = 4.5, mr = 32, mrLvl = 2.05, ms = 335, range = 150, as = 0.688, asLvl = 0.021, windupOffset = 0 },
    mana = { 375, 60, 1.6, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "qiyana_base_idle2", run = "qiyana_base_walk", death = "qiyana_base_death", runSpeed = 324.7,   -- the run clip's own speed (feet) x skin scale
        spawn = "qiyana_base_respawn",   -- played in the recall arrival beam
        len = {
            qiyana_base_attack1 = 0.3, qiyana_base_attack1_end = 1.13, qiyana_base_attack1_into_walk = 1, qiyana_base_attack1_mid = 0.67,
            qiyana_base_attack2 = 0.27, qiyana_base_attack2_end = 1.8, qiyana_base_attack2_into_walk = 1.17, qiyana_base_attack3 = 0.27,
            qiyana_base_attack3_end = 1.93, qiyana_base_attack3_into_walk = 0.87, qiyana_base_channel = 1.03, qiyana_base_channel_wndp = 1.37,
            qiyana_base_crit = 0.3, qiyana_base_crit_end = 0.47, qiyana_base_crit_into_idle = 0.8, qiyana_base_crit_into_walk = 0.73,
            qiyana_base_dance_intro = 2.1, qiyana_base_dance_loop = 5.07, qiyana_base_death = 3.53, qiyana_base_elementrun_into_run = 0.47,
            qiyana_base_idle = 3.03, qiyana_base_idle2 = 6.03, qiyana_base_idle3 = 5.03, qiyana_base_idleready = 4.57,
            qiyana_base_idleready_in = 1.17, qiyana_base_idleready_into_relaxed = 2.7, qiyana_base_idleready_into_relaxed_2 = 1.73, qiyana_base_imsorryloop = 0.37,
            qiyana_base_into_imsorry = 0.27, qiyana_base_joke = 7.03, qiyana_base_laugh = 4.77, qiyana_base_recall = 8.7,
            qiyana_base_respawn = 2.8, qiyana_base_run = 0.97, qiyana_base_run_element = 1.03, qiyana_base_run_haste = 0.97,
            qiyana_base_run_hastetorun = 0.9, qiyana_base_run_into_elementrun = 0.43, qiyana_base_run_stealth = 0.97, qiyana_base_spell1 = 0.73,
            qiyana_base_spell1_grass = 0.7, qiyana_base_spell1_grass_into_idle = 0.6, qiyana_base_spell1_grass_into_run = 0.73, qiyana_base_spell1_into_idle = 0.63,
            qiyana_base_spell1_into_walk = 1.13, qiyana_base_spell1_river = 0.73, qiyana_base_spell1_river_into_idle = 1.13, qiyana_base_spell1_river_into_walk = 0.93,
            qiyana_base_spell1_wall = 0.73, qiyana_base_spell1_wall_into_idle = 0.57, qiyana_base_spell1_wall_into_walk = 1.1, qiyana_base_spell2 = 0.7,
            qiyana_base_spell2_into_elementrun = 0.47, qiyana_base_spell2_into_walk = 0.47, qiyana_base_spell3 = 0.53, qiyana_base_spell3_hit = 0.5,
            qiyana_base_spell4 = 0.97, qiyana_base_spell4_into_elementwalk = 1.1, qiyana_base_spell4_into_idle = 0.43, qiyana_base_spell4_into_walk = 1.07,
            qiyana_base_taunt = 6.73, qiyana_base_walk = 0.97, qiyana_base_walk_into_run = 0.97,
        },
        impact = { qiyana_base_attack1 = 6.5, qiyana_base_attack2 = 6.5, qiyana_base_attack3 = 6.5, qiyana_base_crit = 6.5 },   -- castFrame
    },
    attack = {
        anims = { "qiyana_base_attack1", "qiyana_base_attack2", "qiyana_base_attack3" }, crit = "qiyana_base_crit",
        snd = { "sfx_Qiyana_QiyanaBasicAttack", "sfx_Qiyana_QiyanaBasicAttack2", "sfx_Qiyana_QiyanaBasicAttack3" },
        hit = "Qiyana_BA_tar", critHit = "Qiyana_Crit_tar",
    },
    greet = "vo_Qiyana_FirstEncounter3DGeneral",
    killVo = "vo_Qiyana_Kill3DGeneral",
    -- Royal Privilege: QI.privilege
    passive = {
        name = "Royal Privilege",
        dv = { BurnDuration = 4, SlowDuration = 1.5, StunDuration = 0.5, HasteDuration = 1.5, StoneExecuteBase = 0.06, HealDuration = 4, HealRadius = 360, DoubleHitBuffDuration = 6, BonusADRatio = 0.25, APRatio = 0.3 },
        calc = {
            FinalDamage = function(T, v, c) return T.breakpoints(15, 4, { { 6, 4, 0 }, { 11, 4, 0 } }) + v("BonusADRatio") * T.bonusAd() + v("APRatio") * T.ap() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Edge of Ixtal / Elemental Wrath: QI.qFire, QI.qHit, QI.canopy
    Q = {
        name = "Elemental Wrath / Edge of Ixtal", spell = "QiyanaQ",
        kind = "custom",
        cd = 7, cost = 35, cast = 0.25, range = 525, width = 70,
        snd = { cast = "sfx_Qiyana_QiyanaQ_OnCast", mis = false, hit = false },
        dv = { VanillaBase = { 40, 70, 100, 130, 160, 190, 220 }, BaseDamage = { 40, 70, 100, 130, 160, 190, 220 }, StealthDuration = 3, TremorBonus = 0.4, Haste = 0.2, RockExplosionDelay = 0.4, RootDuration = 0.5, SlowDuration = 1, SlowPotency = -0.2, CritThreshold = 0.5, FalloffMod = 0.75, JungleDamageAmp = 1.6 },
        calc = {
            EnchantedDamage = function(T, v, c) return v("BaseDamage") + 0.9 * T.bonusAd() end,
            VanillaDamage = function(T, v, c) return v("VanillaBase") + 0.9 * T.bonusAd() end,
            TremorDamage = function(T, v, c) return (c("EnchantedDamage")) * (T.breakpoints(0.6, 0, { { 6, 0, 0 }, { 11, 0, 0 } })) end,
            FalloffDamage = function(T, v, c) return v("FalloffMod") end,
        },
        pct = { FalloffDamage = true },
        fire = function(T, ctx) QI.qFire(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Terrashape: QI.pick, QI.setElement; the passive in asBonus, range, onAutoHit and the tick
    W = {
        name = "Terrashape", spell = "QiyanaW",
        kind = "custom",
        cd = 7, cost = { 25, 30, 35, 40, 45, 50 }, cast = 0, anim = "qiyana_base_spell2", range = QI.W_RANGE,
        snd = { cast = false, mis = false, hit = false },
        dv = { BaseDamage = { 0, 8, 16, 24, 32, 40, 48 }, StealthDuration = 3, SlowDuration = 1.5, Range = 425, AttackSpeed = { 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.4 }, TremorBonus = 0.35, PassiveMS = { 0.01, 0.03, 0.05, 0.07, 0.09, 0.11, 0.13 }, TravelDistance = 300, DashSpeed = 440, OnHitAPRatio = 0.45, OnHitADRatio = 0.2 },
        calc = {
            OnHitDamage = function(T, v, c) return v("BaseDamage") + v("OnHitAPRatio") * T.ap() + v("OnHitADRatio") * T.bonusAd() end,
        },
        pct = { AttackSpeed = true, PassiveMS = true },
        canCast = function(T, ctx)
            ctx.elem, ctx.elemPos = QI.pick(T, ctx.point or ctx.player.Position)
            return ctx.elem ~= nil
        end,
        fire = function(T, ctx)
            local player = ctx.player
            QI.setElement(T, player, ctx.elem)
            T.state().s.Q.cd = 0
            local d = ctx.elemPos - player.Position
            local dist = math.min(d:Length(), T.lu(QI.W_DASH))
            T.vfx("Qiyana_W_Mis_" .. QI.FX[ctx.elem], { pos = ctx.elemPos })
            if dist > 5 then T.dash(ctx, player.Position + d:Normalized() * dist, ctx.sp.dv.DashSpeed + T.ms(), {}) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    E = {
        name = "Audacity", spell = "QiyanaE",
        kind = "target",
        cd = { 11, 11, 10, 9, 8, 7, 7 }, cost = { 40, 45, 50, 55, 60, 60 }, cast = 0, anim = "qiyana_base_spell3", range = 650,
        snd = { cast = "sfx_Qiyana_QiyanaE_OnCast", mis = false, hit = false },
        vo = "vo_Qiyana_QiyanaE_cast3D",
        dv = { BaseDamage = { 10, 50, 90, 130, 170, 210, 250 }, DashSpeed = 600, DashSpeedMax = 1200, ADRatio = 0.5 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() end,
        },
        fire = function(T, ctx)
            local e, player, sp = ctx.target, ctx.player, ctx.sp
            if not e or not T.validTarget(e) then return end
            local dir = T.dirTo(player.Position, e.Position)
            T.vfx("Qiyana_E_Dash", { model = true, track = 0.5 })
            T.dash(ctx, e.Position + dir * (e.Size + player.Size), sp.dv.DashSpeed + T.ms(), { onEnd = function(T, c, pos)
                if not T.validTarget(e) or e.Position:Distance(pos) > T.lu(QI.E_REACH) + e.Size then return end
                T.damage(player, e, T.calc(sp, "Damage", c.rank), "physical", true)
                QI.privilege(T, player, e)
                QI.enchantHit(T, player, e)
                T.vfx("Qiyana_E_tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Qiyana_QiyanaE_hit", 0.8)
                T.playAction("qiyana_base_spell3_hit", 1, dir, true)
                T.S.attackTarget = e
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Supreme Display of Talent: QI.rTick, QI.rBurst
    R = {
        name = "Supreme Display of Talent", spell = "QiyanaR",
        kind = "custom",
        cd = 120, cost = 100, cast = 0.25, anim = "qiyana_base_spell4", range = QI.R_RANGE,
        snd = { cast = "sfx_Qiyana_QiyanaR_OnCast", mis = false, hit = false },
        vfx = { cast = "Qiyana_R_Cas" },
        vo = "vo_Qiyana_QiyanaR_cast3D", voChance = 1,
        dv = { BaseDamage = { 0, 100, 200, 300, 400, 500, 600 }, Slow = { 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9 }, BonusDamageBase = { 0, 50, 100, 150, 200, 250, 300 }, SlowDuration = 2, RecastWindow = 10, StunDuration = 1, MonsterCapBase = { 250, 500, 750, 1000, 1250, 1500, 1750 }, PercentHPDamageBaseRock = 0.1, RootDuration = 1.5, StunDurationMin = 0.5 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 1.25 * T.bonusAd() end,
            MissingHealthDamageRock = function(T, v, c) return v("PercentHPDamageBaseRock") end,
            MonsterCap = function(T, v, c) return v("MonsterCapBase") + 1.25 * T.bonusAd() end,
        },
        pct = { MissingHealthDamageRock = true },
        fire = function(T, ctx)
            local p, player = QI.p(T), ctx.player
            p.r = { rank = ctx.rank, pos = player.Position, dir = ctx.dir, left = T.lu(QI.R_RANGE), travelled = 0, hit = {}, crossed = {},
                    fx = T.vfx("Qiyana_R_Mis", { pos = player.Position, dir = ctx.dir, height = 30, track = 2 }) }
            T.play("sfx_Qiyana_QiyanaRmis_OnMissileCast", 0.8)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { priv = {}, rPend = {}, combat = 0, elem = "rock" } end,   -- she starts with Terrain
        newRoom = function(T)
            local p = QI.p(T)
            QI.canopyEnd(T, true)
            p.r, p.rPend = nil, {}
            if p.elem == "grass" then p.blade = T.vfx("Qiyana_Blade_Idle_Grass", { model = true }) end
        end,
        onCast = function(T, ctx)
            local p = QI.p(T)
            if ctx.key ~= "W" then QI.canopyEnd(T) end
            if ctx.key == "Q" then
                local a = ({ rock = "qiyana_base_spell1_wall", water = "qiyana_base_spell1_river", grass = "qiyana_base_spell1_grass" })[p.elem or ""]
                    or "qiyana_base_spell1"
                T.playAction(a, 1, ctx.dir, false)
                T.vo(p.elem and ("vo_Qiyana_QiyanaQ_" .. QI.SND[p.elem] .. "_cast3D") or "vo_Qiyana_QiyanaQ_cast3D", 0.4)
            end
        end,
        dealing = function(T, e, dmg, kind, isAuto) QI.p(T).combat = T.frames(QI.COMBAT) end,
        onDamage = function(T) QI.p(T).combat = T.frames(QI.COMBAT) end,
        attackAnim = function(T) QI.canopyEnd(T) end,
        onAutoHit = function(T, player, t)
            if t.isGrid or not T.validTarget(t) then return end
            QI.privilege(T, player, t)
            QI.enchantHit(T, player, t)
        end,
        asBonus = function(T) local K = T.state(); return (K and K.p.elem and T.rank("W") > 0) and T.val(D.W.dv.AttackSpeed, T.rank("W")) or 0 end,
        range = function(T, player, r) local K = T.state(); if K and K.p.elem and T.rank("W") > 0 then return r + QI.W_RANGE_BONUS end end,
        ghost = function(T) local K = T.state(); return K ~= nil and K.p.canopy ~= nil and K.p.canopy.in_ end,
        locomotion = function(T, moving)
            local K = T.state()
            if moving and K and K.p.canopy and K.p.canopy.in_ then return "qiyana_base_run_stealth", D.anims.runSpeed end
        end,
        tick = function(T, player)
            local p = QI.p(T)
            if p.combat > 0 then p.combat = p.combat - 1 end
            -- Terrashape's passive speed: out of combat near her Element
            if p.elem and p.combat <= 0 and T.rank("W") > 0 and T.frame() % 15 == 0 then
                local kind = QI.pick(T, player.Position)
                if kind == p.elem then T.buff("Terrashape", { ms = T.val(D.W.dv.PassiveMS, T.rank("W")), seconds = 0.6 }) end
            end
            QI.canopyTick(T, player)
            QI.rTick(T, player)
        end,
    },
}) D = kit.def
