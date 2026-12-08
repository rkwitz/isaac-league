-- Nidalee. Numbers from ../reference/league/nidalee (scripts/champ_info.py nidalee), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local ND = {}
ND.HUNT = 4                          -- the tooltip: Hunted lasts 4 s
ND.HUNT_MS, ND.HUNT_MS_TOWARD = 0.1, 0.3   -- and she runs 10% faster (30% toward the Hunted enemy)
ND.Q_FAR = 1300                      -- the wiki: Javelin Toss grows 0-225% from 525 out to its 1300 flight
ND.W_ARM = 1.5                       -- the wiki: Bushwhack arms after 1.5 s
ND.TAKEDOWN_HUNTED = 0.3             -- the tooltip: +30% on a Hunted enemy
ND.POUNCE = 375                      -- the wiki: Pounce's leap; EnhancedPounceRange 750 toward a Hunted enemy
ND.POUNCE_SPEED = 1500               -- (not given: a guess)
ND.POUNCE_RADIUS = 235               -- Pounce's castRadius
ND.SWIPE_RANGE, ND.SWIPE_ANGLE = 310, 180   -- Swipe's castConeDistance; the wiki's 180-degree arc
ND.COUGAR_RANGE = 125                -- the wiki: Cougar Form's melee range
ND.COUGAR_CD = { Q = 6, W = 6, E = 6 }      -- Takedown / Pounce / Swipe cooldownTime
ND.COUGAR_RUN = 380                  -- the cougar run clip's speed (not in the bins: a guess)

function ND.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end
function ND.cougar(T) return ND.p(T).cougar == true end

-- the human spells' own settings, kept while she is a cougar
local HUMAN = {}
local COUGAR = {
    Q = { name = "Takedown", spell = "Takedown", cast = 0, kind = "custom",
          tip = "League's tooltip text (taken out of the history)" },
    W = { name = "Pounce", spell = "Pounce", cast = 0, kind = "custom",
          tip = "League's tooltip text (taken out of the history)" },
    E = { name = "Swipe", spell = "Swipe", cast = 0.25, kind = "custom",
          tip = "League's tooltip text (taken out of the history)" },
}
-- Aspect of the Cougar: swaps the three spells (their cooldowns are kept per form), her range and her body (the
-- cougar is its own model, drawn where she stands)
function ND.setForm(T, cougar)
    local p = ND.p(T)
    local st = T.state().s
    for _, k in ipairs({ "Q", "W", "E" }) do
        local sp = D[k]
        if not HUMAN[k] then HUMAN[k] = { name = sp.name, spell = sp.spell, cast = sp.cast, kind = sp.kind, tip = sp.tip, cost = sp.cost, anim = sp.anim, cd = sp.cd } end
        p.cds[p.cougar and "c" or "h"][k] = st[k].cd
        local src = cougar and COUGAR[k] or HUMAN[k]
        sp.name, sp.spell, sp.cast, sp.kind = src.name, src.spell, src.cast, src.kind
        if cougar then
            local tip = src.tip
            sp.tip = function(T, rank, fmtF)
                return T.tipText({ tip = tip, calc = D.R.calc, dv = D.R.dv, pct = { TakedownDamageAmp = true } }, math.max(1, T.rank("R")), fmtF)
            end
            sp.cost, sp.anim, sp.cd = 0, nil, ND.COUGAR_CD[k]
        else
            sp.tip, sp.cost, sp.anim, sp.cd = src.tip, src.cost, src.anim, src.cd
        end
        st[k].cd = p.cds[cougar and "c" or "h"][k] or 0
    end
    p.cougar = cougar
    D.ranks = cougar and { maxR = 4, freeR = true, free = { Q = true, W = true, E = true } } or { maxR = 4, freeR = true }
    if not cougar and p.takedown then p.takedown = nil; T.vfxStop(p.takedownFx) end
    ND.body(T)
    T.recache()
end
function ND.restoreHuman()
    for k, src in pairs(HUMAN) do
        local sp = D[k]
        sp.name, sp.spell, sp.cast, sp.kind, sp.tip, sp.cost, sp.anim, sp.cd = src.name, src.spell, src.cast, src.kind, src.tip, src.cost, src.anim, src.cd
    end
    D.ranks = { maxR = 4, freeR = true }
end
function ND.swap(T, ctx)
    local p = ND.p(T)
    local cougar = not p.cougar
    ND.setForm(T, cougar)
    T.vfx("Nidalee_R_Cas", { model = true })
    T.play(cougar and "sfx_Nidalee_AspectOfTheCougar_OnCast" or "sfx_NidaleeCougar_AspectOfTheCougar_OnCast", 0.8)
    T.vo(cougar and "vo_Nidalee_AspectOfTheCougar_cast3D" or "vo_NidaleeCougar_AspectOfTheCougar_OnCast", 0.3)
end
-- the cougar's body: a pet that stands where she does and plays what she does
function ND.body(T)
    local p, player = ND.p(T), T.player()
    if not p.cougar then
        if p.cat then p.cat.gone = true; local l = T.pets(); for i = #l, 1, -1 do if l[i] == p.cat then table.remove(l, i) end end end
        p.cat = nil
        return
    end
    if p.cat and not p.cat.gone then return end
    p.cat = T.pet({ model = "nidalee_cougar", pos = player.Position, seconds = 1e7, ms = 0, range = 0,
        anims = { idle = "nidaleecougar_idle1", run = "nidaleecougar_run1", attacks = { "nidaleecougar_attack1" }, death = "nidaleecougar_idle1",
                  dormant = "nidaleecougar_idle1" },
        lens = { nidaleecougar_idle1 = 4.03, nidaleecougar_run1 = 1.5, nidaleecougar_attack1 = 1.37, nidaleecougar_attack2 = 1.37,
                 nidaleecougar_crit = 1.37, nidaleecougar_spell1 = 1.4, nidaleecougar_spell2 = 0.5, nidaleecougar_spell3 = 1.37 } })
    p.cat.dormant = true
end
function ND.catPlay(T, anim)
    local c = ND.p(T).cat
    if c then c.anim, c.time, c.flags = anim, 0, 2 end
end
function ND.catTick(T, player)
    local p = ND.p(T)
    local c = p.cat
    if not c then return end
    c.pos, c.dormant, c.left = player.Position, true, 1e7
    local v = player.Velocity
    local moving = v:Length() > 0.6
    c.o.anims.dormant = moving and "nidaleecougar_run1" or "nidaleecougar_idle1"
    local face = T.S.attackTarget and alive(T.S.attackTarget) and (T.S.attackTarget.Position - player.Position) or (moving and v or nil)
    if face and face:Length() > 0.1 then c.yaw = math.atan(face.X, face.Y) end
    if moving and c.flags ~= 2 then c.time = c.time + (v:Length() * T.FPS / T.LU / ND.COUGAR_RUN - 1) / T.FPS end
end

-- Prowl's Hunt: Javelin Toss and Bushwhack mark for 4 s; in Human Form a fresh mark refreshes Aspect of the Cougar
function ND.hunt(T, e)
    if e.isGrid then return end
    local p = ND.p(T)
    local h = GetPtrHash(e)
    local old = p.hunted[h]
    if old then T.vfxStop(old.fx) end
    p.hunted[h] = { e = e, left = T.frames(ND.HUNT), fx = T.vfx("Nidalee_Q_buff_indicator", { follow = e, height = T.midHeight(e) + 40, track = ND.HUNT }) }
    T.play("sfx_Nidalee_JavelinToss_mark", 0.5)
    if not p.cougar then T.state().s.R.cd = 0 end
end
function ND.isHunted(T, e) return e and ND.p(T).hunted[GetPtrHash(e)] ~= nil end
function ND.huntTick(T, player)
    local p = ND.p(T)
    local near, nd = nil, 1e9
    for h, m in pairs(p.hunted) do
        m.left = m.left - 1
        if m.left <= 0 or not alive(m.e) then
            T.vfxStop(m.fx)
            p.hunted[h] = nil
        else
            local d = m.e.Position:Distance(player.Position)
            if d < nd then near, nd = m.e, d end
        end
    end
    if near and nd < T.lu(1400) then
        local toward = player.Velocity:Dot(near.Position - player.Position) > 0
        T.buff("hunt", { ms = toward and ND.HUNT_MS_TOWARD or ND.HUNT_MS, seconds = 0.1 })
    end
end

-- Javelin Toss: more damage the further it flew past 525 (up to x DamageMulti at 1300); hunts what it hits
function ND.javelin(T, ctx)
    local sp, r, player = ctx.sp, ctx.rank, ctx.player
    local from = player.Position
    T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = sp.speed, width = sp.width, height = 70, vfx = "Nidalee_Q_Mis",
        onArrive = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            local d = (e.Position - from):Length() / T.LU
            local k = math.max(0, math.min(1, (d - sp.dv.RangeThreshold) / (ND.Q_FAR - sp.dv.RangeThreshold)))
            local dmg = T.calc(sp, "HumanMinimumDamage", r) * (1 + (sp.dv.DamageMulti - 1) * k)
            T.damage(player, e, dmg, "magic")
            T.vfx("Nidalee_Q_Tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Nidalee_JavelinToss_hit", 0.5 + 0.4 * k)
            if k > 0.8 then T.vo("vo_Nidalee_JavelinToss_hit3D", 0.5) end
            ND.hunt(T, e)
        end })
    T.play("sfx_Nidalee_JavelinToss_OnMissileLaunch", 0.7)
end

-- Bushwhack: a trap that arms after 1.5 s, lasts 2 minutes (MaxTraps at once); an enemy stepping on it burns for
-- DamagePerSecond over 4 s and is Hunted
function ND.bushwhack(T, ctx)
    local p, sp, r, player = ND.p(T), ctx.sp, ctx.rank, ctx.player
    local d = ctx.aim - player.Position
    if d:Length() > T.lu(sp.range) then d = d:Resized(T.lu(sp.range)) end
    local pos = T.room():GetClampedPosition(player.Position + d, 10)
    while #p.traps >= T.calc(sp, "MaxTraps", r) do
        local old = table.remove(p.traps, 1)
        T.vfxStop(old.fx)
    end
    p.traps[#p.traps + 1] = { pos = pos, rank = r, arm = T.frames(ND.W_ARM), left = T.frames(sp.dv.TrapLifetime),
        fx = T.vfx("Nidalee_W_TC_Green", { pos = pos, track = sp.dv.TrapLifetime }) }
    T.vfx("Nidalee_W_Cas", { pos = pos })
    T.play("sfx_Nidalee_Bushwhack_set", 0.6)
end
function ND.trapTick(T, player)
    local p, sp = ND.p(T), D.W
    for i = #p.traps, 1, -1 do
        local t = p.traps[i]
        t.left = t.left - 1
        if t.arm > 0 then t.arm = t.arm - 1 end
        local hit
        if t.arm <= 0 then
            for _, e in ipairs(T.enemiesNear(t.pos, T.lu(sp.radius) + 20)) do
                if not e.isGrid then hit = e; break end
            end
        end
        if hit or t.left <= 0 then
            table.remove(p.traps, i)
            T.vfxStop(t.fx)
            if hit then
                T.vfx("Nidalee_W_Tar", { follow = hit, height = T.midHeight(hit) })
                T.play("sfx_Nidalee_Bushwhack_hit", 0.8)
                p.dots[GetPtrHash(hit)] = { e = hit, rank = t.rank, left = T.frames(sp.dv.DotDuration), tick = 1 }
                ND.hunt(T, hit)
            end
        end
    end
    for h, b in pairs(p.dots) do
        b.left, b.tick = b.left - 1, b.tick - 1
        if b.left < 0 or not alive(b.e) then
            p.dots[h] = nil
        elseif b.tick <= 0 then
            b.tick = T.frames(1)
            T.damage(player, b.e, T.calc(sp, "DamagePerSecond", b.rank), "magic")
        end
    end
end

-- Primal Surge on herself: a heal growing with her missing health, and attack speed (kept in Cougar Form)
function ND.surge(T, ctx)
    local sp, r, player = ctx.sp, ctx.rank, ctx.player
    local missing = 1 - T.H.hp / T.maxHp(player)
    T.heal(player, T.calc(sp, "TotalHealing", r) * (1 + sp.dv.MaxHealMult * missing))
    T.buff("surge", { as = T.val(sp.dv.BonusAS, r), seconds = sp.dv.ASDuration })
    T.vfx("Nidalee_E_Tar", { model = true })
    T.vfx("Nidalee_E_Buf", { model = true, track = sp.dv.ASDuration })
    T.play("sfx_Nidalee_PrimalSurge_OnBuffActivate", 0.6)
end

-- Takedown: the next attack within BuffDuration reaches 75 further and deals magic damage, more the more the target
-- is missing (and 30% more on a Hunted one)
function ND.takedown(T)
    local p, r = ND.p(T), math.max(1, T.rank("R"))
    p.takedown = T.frames(10)
    T.vfxStop(p.takedownFx)
    p.takedownFx = T.vfx("Nidalee_Q_Buf", { model = true, track = 10 })
    T.play("sfx_NidaleeCougar_Takedown_OnBuffActivate", 0.6)
    T.resetAttack()
end
function ND.takedownHit(T, player, t)
    local p, sp, r = ND.p(T), D.R, math.max(1, T.rank("R"))
    p.takedown = nil
    T.vfxStop(p.takedownFx)
    local hp, mx = T.leagueHp(t)
    local dmg = T.calc(sp, "TotalTakedownDamage", r) * (1 + T.val(sp.dv.TakedownDamageAmp, r) * (1 - hp / math.max(1, mx)))
    if ND.isHunted(T, t) then dmg = dmg * (1 + ND.TAKEDOWN_HUNTED) end
    T.damage(player, t, dmg, "magic")
    T.vfx("Nidalee_BA_Cougar_Swipe_02", { follow = t, height = T.midHeight(t) })
    T.play("sfx_NidaleeCougar_NidaleeTakedownAttack_OnHit", 0.8)
end

-- Pounce: a 375 leap at the aim, or up to 750 onto a Hunted enemy near it (which brings the cooldown down to
-- PounceCooldown); damage around where she lands
function ND.pounce(T, ctx)
    local p, sp, player = ND.p(T), D.R, ctx.player
    local r = math.max(1, T.rank("R"))
    local target
    for _, m in pairs(p.hunted) do
        if alive(m.e) and m.e.Position:Distance(player.Position) <= T.lu(750)   -- EnhancedPounceRange
           and m.e.Position:Distance(ctx.aim) <= T.lu(200) then target = m.e end
    end
    local to
    if target then
        to = target.Position
        T.play("sfx_NidaleeCougar_Pounce_markjump", 0.7)
    else
        local d = ctx.aim - player.Position
        to = player.Position + (d:Length() > 1 and d:Normalized() or ctx.dir) * T.lu(ND.POUNCE)
    end
    to = T.room():GetClampedPosition(to, player.Size)
    ND.catPlay(T, "nidaleecougar_spell2")
    T.play("sfx_NidaleeCougar_Pounce_OnCast", 0.7)
    T.dash(ctx, to, ND.POUNCE_SPEED, { onEnd = function()
        T.play("sfx_NidaleeCougar_Pounce_land", 0.7)
        for _, e in ipairs(T.enemiesNear(player.Position, T.lu(ND.POUNCE_RADIUS))) do
            if not e.isGrid then
                T.damage(player, e, T.calc(sp, "TotalPounceDamage", r), "magic")
                T.play("sfx_NidaleeCougar_Pounce_hit", 0.5)
            end
        end
    end })
    if target then p.pounceReset = true end
end
function ND.pounceReset(T)
    local st = T.state().s.W
    local cd = T.frames(T.val(D.R.dv.PounceCooldown, math.max(1, T.rank("R"))))
    if ND.p(T).cougar then
        if st.cd > cd then st.cd = cd end
    else
        local c = ND.p(T).cds.c
        if (c.W or 0) > cd then c.W = cd end
    end
    T.play("sfx_NidaleeCougar_Pounce_cooldownreset", 0.5)
end

-- Swipe: a claw in front of her
function ND.swipe(T, ctx)
    local sp, player = D.R, ctx.player
    local r = math.max(1, T.rank("R"))
    ND.catPlay(T, "nidaleecougar_spell3")
    for _, e in ipairs(T.inCone(player.Position, ctx.dir, ND.SWIPE_RANGE, ND.SWIPE_ANGLE)) do
        if not e.isGrid then
            T.damage(player, e, T.calc(sp, "TotalSwipeDamage", r), "magic")
            T.vfx("Nidalee_BA_Cougar_Swipe_01", { follow = e, height = T.midHeight(e) })
            T.play("sfx_NidaleeCougar_Swipe_OnHit", 0.5)
        end
    end
end

local kit = T.define("nidalee", {
    base = { hp = 610, hpLvl = 109, regen = 6, regenLvl = 0.6, ad = 58, adLvl = 3.5, armor = 32, armorLvl = 5, mr = 30, mrLvl = 1.45, ms = 335, range = 525, as = 0.638, asLvl = 0.0322, windupOffset = -0.15 },
    mana = { 295, 45, 1.2, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "nidalee_2012_idle1", run = "nidalee_2012_run", death = "nidalee_2012_death", runSpeed = 335,   -- no feet in the bins: base move speed
        len = {
            nidalee_2012_attack1 = 1.63, nidalee_2012_attack2 = 1.63, nidalee_2012_channel = 1.03, nidalee_2012_channel_windup = 1.7,
            nidalee_2012_crit = 1.63, nidalee_2012_dance = 5.87, nidalee_2012_death = 3.03, nidalee_2012_idle1 = 1.7,
            nidalee_2012_idle2 = 3.7, nidalee_2012_idle_enter = 2.7, nidalee_2012_joke = 4.53, nidalee_2012_laugh = 3.77,
            nidalee_2012_recall = 3.7, nidalee_2012_recall_idle = 5.53, nidalee_2012_run = 1.03, nidalee_2012_spell1 = 1.37,
            nidalee_2012_spell2 = 1.03, nidalee_2012_spell3 = 1.03, nidalee_2012_taunt = 4.9,
            -- Cougar Form's clips (the cougar pet plays them; these time her attacks)
            nidaleecougar_attack1 = 1.37, nidaleecougar_attack2 = 1.37, nidaleecougar_spell1 = 1.4,
        },
        impact = { nidalee_2012_attack1 = 18.29, nidalee_2012_attack2 = 9, nidalee_2012_crit = 9, nidaleecougar_attack1 = 9, nidaleecougar_attack2 = 9, nidaleecougar_spell1 = 11 },   -- castFrame
    },
    attack = {
        anims = { "nidalee_2012_attack1", "nidalee_2012_attack2", "nidalee_2012_attack2" }, crit = "nidalee_2012_crit",
        snd = { "sfx_Nidalee_NidaleeBasicAttack", "sfx_Nidalee_NidaleeBasicAttack2", "sfx_Nidalee_NidaleeCougarBasicAttack2" },
        missile = { vfx = "Nidalee_BA_Mis", speed = 2500 },
        hit = "Nidalee_BA_Tar", critHit = "Nidalee_BA_Crit",
    },
    greet = "vo_Nidalee_FirstEncounter3DGeneral",
    killVo = "vo_Nidalee_Kill3DGeneral",
    -- Prowl: Javelin Toss and Bushwhack Hunt for 4 s; while one is Hunted she runs faster (more toward it), and her
    -- Takedown and Pounce are stronger against it (ND.hunt). Isaac has no brush, so that half is left out
    passive = {
        name = "Prowl",
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Javelin Toss (human) / Takedown (cougar) (ND.javelin / ND.takedown)
    Q = {
        name = "Javelin Toss", spell = "JavelinToss",
        kind = "custom",
        cd = 6, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, anim = "nidalee_2012_spell1", range = 1500, width = 40, speed = 1300,
        snd = { hit = false },
        vo = "vo_Nidalee_JavelinToss_cast3D", voChance = 0.3,
        dv = { TooltipCougarMinimumDamage = { -20, 5, 30, 55, 80, 105, 130 }, SpearMinimumAPRatio = 0.5, SpearMinimumDamage = { 50, 70, 90, 110, 130, 150, 170 }, SpearMaximumDamage = { 162.5, 227.5, 292.5, 357.5, 422.5, 487.5, 552.5 }, DamageMulti = 3.25, RangeThreshold = 525, Effect1Amount = { 50, 70, 90, 110, 130, 150, 170 }, Effect2Amount = { 150, 227.5, 292.5, 357.5, 422.5, 487.5, 555 }, Effect5Amount = 0.4, Effect6Amount = 1.2, Effect7Amount = 525 },
        calc = {
            HumanMinimumDamage = function(T, v, c) return v("SpearMinimumDamage") + v("SpearMinimumAPRatio") * T.ap() end,
            HumanMaximumDamage = function(T, v, c) return (c("HumanMinimumDamage")) * (v("DamageMulti")) end,
        },
        fire = function(T, ctx)
            if ND.cougar(T) then ND.takedown(T) else ND.javelin(T, ctx) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Bushwhack (human) / Pounce (cougar) (ND.bushwhack / ND.pounce)
    W = {
        name = "Bushwhack", spell = "Bushwhack",
        kind = "custom",
        cd = { 14, 13, 12, 11, 10, 9, 9 }, cost = { 30, 35, 40, 45, 50, 55 }, cast = 0.25, anim = "nidalee_2012_spell2", range = 900, radius = 80,
        snd = { hit = false },
        dv = { DotDuration = 4, BaseDamagePerTick = { 0, 10, 20, 30, 40, 50, 60 }, TrapLifetime = 120, TotalFlatDamage = { 0, 40, 80, 120, 160, 200, 240 }, Effect3Amount = 4, Effect4Amount = { 14, 13, 12, 11, 10, 9, 9 }, Effect5Amount = { 0, 10, 20, 30, 40, 50, 60 }, Effect6Amount = 120, Effect7Amount = { 0, 40, 80, 120, 160, 200, 240 } },
        calc = {
            MaxTraps = function(T, v, c) return T.breakpoints(4, 0, { { 6, 0, 2 }, { 11, 0, 2 }, { 16, 0, 2 } }) end,
            DamagePerSecond = function(T, v, c) return v("BaseDamagePerTick") + 0.05 * T.ap() end,
        },
        fire = function(T, ctx)
            if ND.cougar(T) then ND.pounce(T, ctx) else ND.bushwhack(T, ctx) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Primal Surge (human, on herself) / Swipe (cougar) (ND.surge / ND.swipe)
    E = {
        name = "Primal Surge", spell = "PrimalSurge",
        kind = "self",
        cd = 12, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, anim = "nidalee_2012_spell3", range = 900,
        snd = { hit = false },
        dv = { BaseHeal = { 25, 50, 75, 100, 125, 150, 175 }, MaxHealMult = 1, MaxHealThreshold = 0.05, BonusAS = { 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7 }, ASDuration = 7 },
        calc = {
            TotalHealing = function(T, v, c) return v("BaseHeal") + 0.35 * T.ap() end,
            MaxHealing = function(T, v, c) return (c("TotalHealing")) * ((1 + v("MaxHealMult"))) end,
        },
        fire = function(T, ctx)
            if ND.cougar(T) then ND.swipe(T, ctx) else ND.surge(T, ctx) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Aspect of the Cougar: swap forms (ND.swap); the cougar's spells rank with it
    R = {
        name = "Aspect Of The Cougar", spell = "AspectOfTheCougar",
        kind = "self",
        cd = 3, cast = 0,
        snd = { cast = false, hit = false },
        dv = { PassivePercentMS = 10, TakedownBaseDamage = { -20, 5, 30, 55, 80, 105, 130 }, TakedownADRatio = 0.75, TakedownAPRatio = 0.4, TakedownDamageAmp = { 0.75, 1, 1.25, 1.5, 1.75, 2, 2.25 }, PounceCooldown = { 3.5, 3, 2.5, 2, 1.5, 1.5, 1.5 }, PounceDamage = { 10, 50, 90, 130, 170, 210, 250 }, PounceADRatio = 0.5, PounceAPRatio = 0.3, SwipeDamage = { 10, 70, 130, 190, 250, 310, 370 }, SwipeADRatio = 0.7, SwipeAPRatio = 0.55, Effect6Amount = 6 },
        calc = {
            TotalPounceDamage = function(T, v, c) return v("PounceDamage") + v("PounceADRatio") * T.bonusAd() + v("PounceAPRatio") * T.ap() end,
            TotalSwipeDamage = function(T, v, c) return v("SwipeDamage") + v("SwipeADRatio") * T.bonusAd() + v("SwipeAPRatio") * T.ap() end,
            TotalTakedownDamage = function(T, v, c) return v("TakedownBaseDamage") + v("TakedownADRatio") * T.totalAd() + v("TakedownAPRatio") * T.ap() end,
        },
        fire = function(T, ctx) ND.swap(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    ranks = { maxR = 4, freeR = true },   -- League: she starts with Aspect of the Cougar, which ranks up at 6, 11 and 16
    hooks = {
        reset = function(T, K)
            K.p = { hunted = {}, traps = {}, dots = {}, cds = { h = {}, c = {} }, cougar = false }
            ND.restoreHuman()   -- a new run starts in Human Form
        end,
        ranged = function(T) return not ND.cougar(T) end,
        range = function(T, player, r)
            local p = ND.p(T)
            if p.cougar then return ND.COUGAR_RANGE + (p.takedown and 75 or 0) end   -- Takedown: BonusAttackRange 75
        end,
        modelScale = function(T) if ND.cougar(T) then return 0.02 end end,   -- the cougar pet is her body
        icon = function(T, k) if ND.cougar(T) then return "icon_c" .. k:lower() end end,
        attackAnim = function(T, n, player, t)
            local p = ND.p(T)
            if not p.cougar then return end
            if p.takedown then
                ND.catPlay(T, "nidaleecougar_spell1")
                return "nidaleecougar_spell1", "sfx_NidaleeCougar_NidaleeTakedownAttack"
            end
            local a = n % 2 == 0 and "nidaleecougar_attack1" or "nidaleecougar_attack2"
            ND.catPlay(T, a)
            return a, n % 2 == 0 and "sfx_NidaleeCougar_NidaleeCougarBasicAttack" or "sfx_NidaleeCougar_NidaleeCougarBasicAttack2"
        end,
        onAutoHit = function(T, player, t)
            local p = ND.p(T)
            if t.isGrid or not p.cougar then return end
            if p.takedown then ND.takedownHit(T, player, t) else T.vfx("Nidalee_BA_Cougar_Swipe_01", { follow = t, height = T.midHeight(t) }) end
        end,
        onKill = function(T, player, npc) if ND.cougar(T) then ND.p(T).pounceReset = true end end,
        tick = function(T, player)
            local p = ND.p(T)
            if p.pounceReset then p.pounceReset = nil; ND.pounceReset(T) end
            if p.takedown then
                p.takedown = p.takedown - 1
                if p.takedown <= 0 then p.takedown = nil; T.vfxStop(p.takedownFx) end
            end
            ND.huntTick(T, player)
            ND.trapTick(T, player)
            ND.catTick(T, player)
        end,
        newRoom = function(T, player)
            local p = ND.p(T)
            for _, t in ipairs(p.traps) do T.vfxStop(t.fx) end
            p.traps, p.dots, p.hunted = {}, {}, {}
            if p.cougar then ND.body(T) end   -- the cougar (a pet) comes along on its own
        end,
    },
}) D = kit.def
