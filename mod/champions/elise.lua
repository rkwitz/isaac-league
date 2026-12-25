-- Elise. Numbers from ../reference/league/elise (scripts/champ_info.py elise), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local EL = {}
EL.SPIDER_RANGE = 125                -- the wiki: Spider Form is melee, 125 range
EL.SPIDER_MS = 25                    -- and +25 base move speed
EL.W_SEEK, EL.W_TOUCH = 550, 150     -- the wiki: Volatile Spiderling seeks within 550, bursts on touching (150)
EL.W_SPEED = 700                     -- its crawl (not in the bins)
EL.E_WIDTH = 55                      -- Cocoon's mLineWidth
EL.RAPPEL_UP, EL.RAPPEL_MAX = 0.6, 1.95   -- the wiki: 0.6 s lifting, then up to 1.95 s away
EL.RAPPEL_RECAST = 0.33              -- the wiki: she can come down 0.33 s in
EL.RAPPEL_RANGE = 825                -- EliseSpiderEDescent's castRange
EL.SPIDER_RUN = 355                  -- the spider run clip's speed (her Spider Form move speed; not in the bins)
EL.LING_AS, EL.LING_RANGE = 0.665, 175   -- the spiderlings' own stats (EliseSpiderling)
EL.SPIDER_LENS = { elisespider_attack1 = 1.7, elisespider_attack2 = 1.7, elisespider_attack3 = 1.7, elisespider_idle1 = 6.3,
    elisespider_run1 = 1.1, elisespider_spell1 = 1.7, elisespider_spell2 = 1.1, elisespider_spell3_c = 0.43, elisespider_spell3_d = 0.73,
    elisespider_spell3_e = 1, elisespider_death = 1.83 }
EL.LING_LENS = { elisespider_attack1 = 1.7, elisespider_attack2 = 1.7, elisespider_attack3 = 1.7, elisespider_idle1 = 6.3,
    elisespider_run1 = 1.1, elisespider_death3 = 2.2, elisespider_leap = 2.37 }

function EL.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end
function EL.spider(T) return EL.p(T).spider == true end

-- the human spells' own settings, kept while she is a spider; the spiders' from EliseSpiderQCast / W / E
local HUMAN = {}
local SPIDER = {
    Q = { name = "Venomous Bite", spell = "EliseSpiderQCast", cast = 0.25, kind = "target", range = 475, cd = 6,
          dv = { BaseDamage = { 20, 50, 80, 110, 140, 170, 200 }, MonsterCapDamage = { 45, 65, 85, 105, 125, 145, 165 }, APRatio = 0.03, TargetMissingHPDamage = 8, DashSpeed = 1150 },
          tip = "Spider Form: Elise leaps at an enemy, dealing {BaseDamage} plus {MissingPct} missing Health magic damage." },
    W = { name = "Skittering Frenzy", spell = "EliseSpiderW", cast = 0, kind = "self", cd = 6,
          dv = { PassiveAttackSpeed = { 0, 0.05, 0.1, 0.15, 0.2, 0.25, 0.3 }, ActiveAttackSpeed = { 0.55, 0.7, 0.85, 1, 1.15, 1.3, 1.45 }, BuffDuration = 3 },
          tip = "League's tooltip text (taken out of the history)" },
    E = { name = "Rappel", spell = "EliseSpiderE", cast = 0, kind = "custom", range = 825, cd = { 22, 22, 21, 20, 19, 18, 17 },
          dv = { PBonusIncrease = { 0.25, 0.4, 0.55, 0.7, 0.85, 1, 1.15 }, BuffDuration = 5 },
          tip = "League's tooltip text (taken out of the history)" },
}

-- Spider Form / Human Form: swaps the three spells (their cooldowns are kept per form), her range and her body
-- (the spider is its own model, drawn where she stands)
function EL.setForm(T, spider)
    local p = EL.p(T)
    local st = T.state().s
    for _, k in ipairs({ "Q", "W", "E" }) do
        local sp = D[k]
        if not HUMAN[k] then HUMAN[k] = { name = sp.name, spell = sp.spell, cast = sp.cast, kind = sp.kind, tip = sp.tip, cost = sp.cost, anim = sp.anim, cd = sp.cd, range = sp.range } end
        p.cds[p.spider and "s" or "h"][k] = st[k].cd
        local src = spider and SPIDER[k] or HUMAN[k]
        sp.name, sp.spell, sp.cast, sp.kind, sp.range = src.name, src.spell, src.cast, src.kind, src.range
        if spider then
            local s = src
            sp.tip = function(T, rank, fmtF)
                local extra = { MissingPct = function(T, v, c) return (v("TargetMissingHPDamage") + v("APRatio") * T.ap()) / 100 end }
                return T.tipText({ tip = s.tip, dv = s.dv, calc = extra, pct = { MissingPct = true } }, rank, fmtF)
            end
            sp.cost, sp.anim, sp.cd = 0, nil, src.cd
        else
            sp.tip, sp.cost, sp.anim, sp.cd = src.tip, src.cost, src.anim, src.cd
        end
        st[k].cd = p.cds[spider and "s" or "h"][k] or 0
    end
    p.spider = spider
    EL.body(T)
    T.recache()
end
function EL.restoreHuman()
    for k, src in pairs(HUMAN) do
        local sp = D[k]
        sp.name, sp.spell, sp.cast, sp.kind, sp.tip, sp.cost, sp.anim, sp.cd, sp.range = src.name, src.spell, src.cast, src.kind, src.tip, src.cost, src.anim, src.cd, src.range
    end
end
function EL.swap(T, ctx)
    local p = EL.p(T)
    local spider = not p.spider
    if p.rappel then return end
    EL.setForm(T, spider)
    T.vfx(spider and "Elise_R_cas" or "Elise_Spider_R_cas", { model = true })
    T.play(spider and "sfx_Elise_EliseR_OnCast" or "sfx_Elise_EliseRSpider_OnCast", 0.8)
    if spider then
        T.vo("vo_Elise_EliseRSpider_cast3D", 0.4)
        EL.release(T, ctx.player)
    else
        EL.store(T)
    end
end
-- the spider's body: a pet that stands where she does and plays what she does
function EL.body(T)
    local p, player = EL.p(T), T.player()
    if not p.spider then
        if p.body then p.body.gone = true; local l = T.pets(); for i = #l, 1, -1 do if l[i] == p.body then table.remove(l, i) end end end
        p.body = nil
        return
    end
    if p.body and not p.body.gone then return end
    p.body = T.pet({ model = "elise_spider", pos = player.Position, seconds = 1e7, ms = 0, range = 0,
        anims = { idle = "elisespider_idle1", run = "elisespider_run1", attacks = { "elisespider_attack1" }, death = "elisespider_idle1",
                  dormant = "elisespider_idle1" },
        lens = EL.SPIDER_LENS })
    p.body.dormant = true
end
function EL.bodyPlay(T, anim)
    local c = EL.p(T).body
    if c then c.anim, c.time, c.flags = anim, 0, 2 end
end
function EL.bodyTick(T, player)
    local p = EL.p(T)
    local c = p.body
    if not c then return end
    c.pos, c.dormant, c.left = player.Position, true, 1e7
    c.o.scale = p.rappel and p.rappel.gone and 0.001 or 1
    local v = player.Velocity
    local moving = v:Length() > 0.6
    c.o.anims.dormant = moving and "elisespider_run1" or "elisespider_idle1"
    local face = T.S.attackTarget and alive(T.S.attackTarget) and (T.S.attackTarget.Position - player.Position) or (moving and v or nil)
    if face and face:Length() > 0.1 then c.yaw = math.atan(face.X, face.Y) end
    if moving and c.flags ~= 2 then c.time = c.time + (v:Length() * T.FPS / T.LU / EL.SPIDER_RUN - 1) / T.FPS end
end

-- Spider Queen: in Human Form each ability hit stores a dormant spiderling (up to BaseSpiderlingsStored); Spider
-- Form lets them all out to fight beside her and stores the living ones again on the way back. Spider Form's
-- attacks add PassiveTotalDamage magic and heal PassiveTotalHealing (more for a while after Rappel)
function EL.storeOne(T)
    local p = EL.p(T)
    local cap = T.val(D.R.dv.BaseSpiderlingsStored, math.max(1, T.rank("R")))
    if p.stored < cap then p.stored = p.stored + 1 end
end
function EL.lingAs(T)
    local r = T.rank("W")
    local as = EL.LING_AS * (1 + T.val(SPIDER.W.dv.PassiveAttackSpeed, r))
    if T.hasBuff("frenzy") then as = as + EL.LING_AS * T.val(SPIDER.W.dv.ActiveAttackSpeed, math.max(1, r)) end
    return as
end
function EL.release(T, player)
    local p = EL.p(T)
    for i = 1, p.stored do
        local a = (i - 1) * 2 * math.pi / math.max(1, p.stored)
        local at = T.room():FindFreeTilePosition(player.Position + Vector(math.cos(a), math.sin(a)) * T.lu(80), 0)
        local s
        s = T.pet({ model = "elise_spiderling", pos = at, seconds = 1e7, ms = 350, range = EL.LING_RANGE, leash = 700, impact = 9 / 30, runSpeed = 350,
            anims = { idle = "elisespider_idle1", run = "elisespider_run1", attacks = { "elisespider_attack1", "elisespider_attack2", "elisespider_attack3" },
                      death = "elisespider_death3" },
            lens = EL.LING_LENS,
            as = function(T, pet) return EL.lingAs(T) end,
            snd = function() return "sfx_Elise_EliseSpiderlingBasicAttack_OnCast" end,
            onHit = function(T, pet, e)
                T.damage(player, e, T.calc(D.R, "SpiderlingTotalDamage", math.max(1, T.rank("R"))), "magic")
                T.vfx(T.hasBuff("frenzy") and "EliseSpiderling_BA_tar_W" or "EliseSpiderling_BA_tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Elise_EliseSpiderlingBasicAttack_hit", 0.4)
            end,
            onEnd = function(T, pet) T.vfx("Elise_Spiderling_R_despawn", { pos = pet.pos }) end })
        T.vfx("Elise_Spiderling_R_spawn", { pos = at })
        p.lings[#p.lings + 1] = s
    end
    p.stored = 0
end
function EL.store(T)
    local p = EL.p(T)
    local n = 0
    for _, s in ipairs(p.lings) do
        if not s.gone and not s.dying then n = n + 1; T.petEnd(s) end
    end
    p.lings = {}
    p.stored = math.min(T.val(D.R.dv.BaseSpiderlingsStored, math.max(1, T.rank("R"))), p.stored + n)
end
function EL.queen(T, player, t)
    local sp, r = D.R, math.max(1, T.rank("R"))
    local amp = 1
    if T.hasBuff("rappel") then amp = 1 + T.val(SPIDER.E.dv.PBonusIncrease, math.max(1, T.rank("E"))) end
    T.damage(player, t, T.calc(sp, "PassiveTotalDamage", r) * amp, "magic")
    T.heal(player, T.calc(sp, "PassiveTotalHealing", r) * amp)
end

-- Neurotoxin: a bolt at an enemy, BaseDamage plus a share of its current health (capped on monsters)
function EL.neurotoxin(T, ctx)
    local sp, player, t = ctx.sp, ctx.player, ctx.target
    if not alive(t) then return end
    T.launch(ctx, { target = t, speed = 2200, vfx = "Elise_Q_mis", height = 70,
        onArrive = function(T, c, e)
            local cur = T.leagueHp(e)
            local pct = T.calc(sp, "HumanPercentHealth", ctx.rank) * cur
            if not T.isChampion(e) then pct = math.min(pct, T.calc(sp, "MonsterDamageCapCalc", ctx.rank)) end
            T.hit(c, e, 1, { dmg = function() return T.val(sp.dv.BaseDamage, ctx.rank) + pct end, dmgType = "magic", vfx = { hit = "Elise_Q_tar" } })
            T.play("sfx_Elise_EliseHumanQ_OnHit", 0.6)
        end })
end

-- Volatile Spiderling: crawls to the point, then hunts the nearest enemy within 550; bursts on touch or after 3 s
function EL.volatile(T, ctx)
    local p, sp, player = EL.p(T), ctx.sp, ctx.player
    local to = T.room():GetClampedPosition(T.clamp(player.Position, ctx.point or ctx.aim or player.Position, sp.range), 10)
    p.boom[#p.boom + 1] = { pos = player.Position, to = to, left = T.frames(sp.dv.TimeToExplode), ctx = ctx,
                            fx = T.vfx("Elise_W_volatile_green", { pos = player.Position, track = sp.dv.TimeToExplode + 0.5 }) }
    T.play("sfx_Elise_EliseHumanWBoom_OnBuffActivate", 0.5)
end
function EL.boomTick(T, player)
    local p = EL.p(T)
    for i = #p.boom, 1, -1 do
        local b = p.boom[i]
        b.left = b.left - 1
        local best, bd = nil, T.lu(EL.W_SEEK)
        for _, e in ipairs(T.enemiesNear(b.pos, T.lu(EL.W_SEEK))) do
            local d = e.Position:Distance(b.pos)
            if not e.isGrid and T.validTarget(e) and d < bd then best, bd = e, d end
        end
        local goal = best and best.Position or b.to
        local d = goal - b.pos
        local step = math.min(d:Length(), T.perFrame(EL.W_SPEED))
        if d:Length() > 0.5 then b.pos = b.pos + d:Normalized() * step end
        T.moveVfx(b.fx, b.pos)
        if b.left <= 0 or (best and bd <= T.lu(EL.W_TOUCH) * 0.5 + (best.Size or 10)) then
            table.remove(p.boom, i)
            T.vfxStop(b.fx)
            T.vfx("Elise_W_detonate", { pos = b.pos })
                    for _, e in ipairs(T.enemiesNear(b.pos, T.lu(D.W.dv.ExplosionSize))) do
                if not e.isGrid and T.validTarget(e) then
                    T.hit(b.ctx, e, 1, { dmg = { calc = "TotalDamage", type = "magic", from = D.W }, vfx = { hit = "Elise_W_detonate_tar" } })
                end
            end
        end
    end
end

-- Cocoon: the first enemy in its line is stunned
function EL.cocoon(T, ctx)
    local sp = ctx.sp
    T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = 1600, width = EL.E_WIDTH, vfx = "Elise_E_mis", height = 60,
        onArrive = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            T.stun(e, T.calc(sp, "TotalStunDuration", ctx.rank))
            T.vfx("Elise_E_tar", { follow = e, height = T.midHeight(e), track = T.calc(sp, "TotalStunDuration", ctx.rank) })
            T.play("sfx_Elise_EliseHumanE_hit", 0.6)
            if D.hooks.onSpellHit then D.hooks.onSpellHit(T, c, e) end
        end })
end

-- Venomous Bite: she leaps at the enemy (her spiderlings with her): BaseDamage plus a share of its missing health
function EL.bite(T, ctx)
    local p, player, t = EL.p(T), ctx.player, ctx.target
    if not alive(t) then return end
    local s = SPIDER.Q.dv
    EL.bodyPlay(T, "elisespider_spell1")
    T.vfx("EliseSpider_Q_cas", { model = true })
    T.dash(ctx, t.Position, s.DashSpeed, { target = t, onEnd = function()
        if not alive(t) then return end
        local _, maxL = T.leagueHp(t)
        local cur = T.leagueHp(t)
        local pct = (s.TargetMissingHPDamage + s.APRatio * T.ap()) / 100 * (maxL - cur)
        if not T.isChampion(t) then pct = math.min(pct, T.val(s.MonsterCapDamage, ctx.rank) + 0.9 * T.ap()) end
        T.damage(player, t, T.val(s.BaseDamage, ctx.rank) + pct, "magic")
        T.vfx("Elise_Spider_Q_tar", { follow = t, height = T.midHeight(t) })
        T.play("sfx_Elise_EliseSpiderQCast_OnHit", 0.6)
        for _, l in ipairs(p.lings) do if not l.gone and not l.dying then l.pos = T.room():FindFreeTilePosition(t.Position, 0); l.order = t end end
    end })
end

-- Skittering Frenzy: she and her spiderlings attack faster for 3 s
function EL.frenzy(T, ctx)
    local s = SPIDER.W.dv
    T.buff("frenzy", { as = T.val(s.ActiveAttackSpeed, ctx.rank), seconds = s.BuffDuration })
    EL.bodyPlay(T, "elisespider_spell2")
    T.vfx("Elise_Spider_W_LegBuff", { model = true, track = s.BuffDuration })
    T.play("sfx_Elise_EliseSpiderW_OnBuffActivate", 0.6)
    for _, l in ipairs(EL.p(T).lings) do if not l.gone then T.petVfx(l, "Elise_Spiderling_W_buf", s.BuffDuration) end end
end

-- Rappel: up on a thread, untargetable and out of reach (her spiderlings too); the recast (after 0.33 s) brings her
-- down behind an enemy within 825 of where she is, or in place; she comes down on her own after 1.95 s
function EL.rappel(T, ctx)
    local p, player = EL.p(T), ctx.player
    p.rappel = { left = T.frames(EL.RAPPEL_UP + EL.RAPPEL_MAX), up = T.frames(EL.RAPPEL_UP), age = 0 }
    EL.bodyPlay(T, "elisespider_spell3_c")
    T.vfx("Elise_Spider_E_cas", { model = true })
    T.vfx("Elise_Spider_E_dragline", { pos = player.Position, track = EL.RAPPEL_UP + EL.RAPPEL_MAX })
    T.stopMoving()
    for _, l in ipairs(p.lings) do l.o.scale = 0.001 end
    T.state().s.E.recast = { left = p.rappel.left, text = "E" }
end
function EL.descend(T, player, aim)
    local p = EL.p(T)
    local r = p.rappel
    if not r then return true end
    if r.age < T.frames(EL.RAPPEL_RECAST) then return true end
    local t = aim and T.targetAt(player, aim, EL.RAPPEL_RANGE)
    if t then
        local d = t.Position - player.Position
        local dir = d:Length() > 1 and d:Normalized() or Vector(1, 0)
        player.Position = T.room():GetClampedPosition(t.Position + dir * (t.Size + T.lu(60)), player.Size)
    end
    EL.land(T, player)
    return true
end
function EL.land(T, player)
    local p = EL.p(T)
    p.rappel = nil
    T.state().s.E.recast = nil
    player.Velocity = Vector(0, 0)
    EL.bodyPlay(T, "elisespider_spell3_e")
    T.vfx("EliseSpider_E_land", { pos = player.Position })
    T.play("sfx_Elise_EliseSpiderE_land", 0.7)
    T.buff("rappel", { seconds = SPIDER.E.dv.BuffDuration })
    for _, l in ipairs(p.lings) do
        l.o.scale = 1
        l.pos = T.room():FindFreeTilePosition(player.Position, 0)
    end
end
function EL.rappelTick(T, player)
    local p = EL.p(T)
    local r = p.rappel
    if not r then return end
    r.age, r.left = r.age + 1, r.left - 1
    player.Velocity = Vector(0, 0)
    if r.age == r.up then r.gone = true; T.play("sfx_Elise_EliseSpiderE_buffactivate", 0.5) end
    if r.left <= 0 then EL.land(T, player) end
end

local kit = T.define("elise", {
    base = { hp = 620, hpLvl = 109, regen = 5.5, regenLvl = 0.6, ad = 55, adLvl = 3, armor = 30, armorLvl = 4.5, mr = 30, mrLvl = 1.3, ms = 330, range = 550, as = 0.625, asLvl = 0.0175, windupOffset = -0.1125 },
    mana = { 324, 50, 1.2, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "elise_idle1", run = "elise_run1", death = "elise_death", runSpeed = 330,   -- no feet in the bins: base move speed
        len = {
            elise_attack1 = 1.87, elise_attack2 = 1.87, elise_attack3 = 1.87, elise_channel = 3.37,
            elise_channel_wndup = 3.37, elise_dance = 2.7, elise_dance_in = 0.6, elise_death = 3,
            elise_idle1 = 3.37, elise_idle1_in = 4.2, elise_idle2 = 3.37, elise_idle3 = 15.03,
            elise_idle4 = 10.43, elise_joke = 4.53, elise_knockedup = 1, elise_laugh = 3.13,
            elise_recall = 10.03, elise_recall2 = 10.03, elise_run1 = 1.03, elise_run1_wndup = 0.53,
            elise_spell1 = 1.53, elise_spell2 = 1.2, elise_spell3 = 1.47, elise_stunned = 1.3,
            elise_taunt = 4.33,
        },
        impact = { elise_attack1 = 9, elise_attack2 = 9 },   -- castFrame
    },
    attack = {
        anims = { "elise_attack1", "elise_attack2" }, crit = "elise_attack2",
        snd = { "sfx_Elise_EliseBasicAttack", "sfx_Elise_EliseBasicAttack2" },
        missile = { vfx = "Elise_BA_mis", speed = 1600 },
        hit = "Elise_BA_tar",
    },
    greet = "vo_Elise_Move2DStandard",
    killVo = "vo_Elise_Laugh3DGeneral",
    -- Spider Queen: stored spiderlings and Spider Form's on-hit (EL.storeOne, EL.release, EL.queen)
    passive = {
        name = "Spider Queen",
        dv = { SpiderlingAPRatio = 0.15, SpiderlingAoEReduction = 0.75 },
        calc = {
            Stored = function(T, v, c) return T.val(D.R.dv.BaseSpiderlingsStored, math.max(1, T.rank("R"))) end,
            Dmg = function(T, v, c) return T.calc(D.R, "PassiveTotalDamage", math.max(1, T.rank("R"))) end,
            Heal = function(T, v, c) return T.calc(D.R, "PassiveTotalHealing", math.max(1, T.rank("R"))) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Neurotoxin (human) / Venomous Bite (spider): EL.neurotoxin, EL.bite
    Q = {
        name = "Neurotoxin / Venomous Bite", spell = "EliseHumanQ",
        kind = "target",
        cd = 6, cost = { 80, 85, 90, 95, 100, 105 }, cast = 0.25, anim = "elise_spell1", range = 575,
        snd = { hit = false },   -- the cast and missile sounds come from the spell names
        vo = "vo_Elise_EliseHumanQ_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 10, 40, 70, 100, 130, 160, 190 }, MonsterCapDamage = { 45, 65, 85, 105, 125, 145, 165 }, APRatio = 0.03, TargetHPDamage = 4, SpiderBaseDamage = { 20, 50, 80, 110, 140, 170, 200 } },
        calc = {
            HumanPercentHealth = function(T, v, c) return (v("TargetHPDamage") + v("APRatio") * T.ap()) * (0.01) end,
            MonsterDamageCapCalc = function(T, v, c) return v("MonsterCapDamage") + 0.9 * T.ap() end,
        },
        pct = { HumanPercentHealth = true },
        fire = function(T, ctx)
            if EL.spider(T) then EL.bite(T, ctx) else EL.neurotoxin(T, ctx) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Volatile Spiderling (human) / Skittering Frenzy (spider): EL.volatile, EL.frenzy
    W = {
        name = "Volatile Spiderling / Skittering Frenzy", spell = "EliseHumanW",
        kind = "circle",
        cd = 12, cost = { 60, 70, 80, 90, 100, 110 }, cast = 0.125, anim = "elise_spell2", range = 950, radius = 275,
        vfx = { cast = "Elise_W_cas" },
        snd = { hit = false },
        dv = { BaseDamage = { 20, 60, 100, 140, 180, 220, 260 }, APRatio = 0.75, TimeToExplode = 3, ExplosionSize = 275, Effect1Amount = 4, Effect4Amount = 3, Effect5Amount = { 55, 65, 75, 85, 95, 105, 115 }, Effect6Amount = 275 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            if EL.spider(T) then EL.frenzy(T, ctx)
            else T.vo("vo_Elise_EliseHumanW_cast3D", 0.3); EL.volatile(T, ctx) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Cocoon (human) / Rappel (spider): EL.cocoon, EL.rappel
    E = {
        name = "Cocoon / Rappel", spell = "EliseHumanE",
        kind = "line",
        cd = { 12, 12, 11.5, 11, 10.5, 10, 10 }, cost = 50, cast = 0.25, anim = "elise_spell3", range = 1100, width = 55,
        vfx = { cast = "Elise_E_cas" },
        snd = { hit = false },
        dv = { BaseStunDuration = { 1.4, 1.6, 1.8, 2, 2.2, 2.4, 2.6 }, VisionRadius = 250, RappelCooldown = { 22, 22, 21, 20, 19, 18, 17 }, RappelDamageAmp = { 25, 40, 55, 70, 85, 100, 115 }, Effect1Amount = { 12, 12, 11.5, 11, 10.5, 10, 9.5 }, Effect2Amount = { 10, 15, 20, 25, 30, 35, 40 }, Effect3Amount = { 22, 22, 21, 20, 19, 18, 18 }, Effect4Amount = 2, Effect6Amount = { 25, 40, 55, 70, 85, 100, 115 }, Effect7Amount = 250 },
        calc = {
            TotalStunDuration = function(T, v, c) return v("BaseStunDuration") end,
        },
        fire = function(T, ctx)
            if EL.spider(T) then EL.rappel(T, ctx)
            else T.vo("vo_Elise_EliseHumanE_cast3D", 0.3); EL.cocoon(T, ctx) end
        end,
        recast = function(T, rc, player, aim) return EL.descend(T, player, aim) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Spider Form: the swap (EL.swap)
    R = {
        name = "Spider Form", spell = "EliseR",
        kind = "custom",
        cd = 3, cast = 0,
        snd = { cast = false, hit = false },   -- EL.swap plays the right form's own
        dv = { PassiveBonusDamage = { 4, 14, 24, 34, 44, 54, 64 }, PassiveHealing = { 4, 6, 8, 10, 12, 14, 16 }, PassiveMSOnHit = 0.1, BaseSpiderlingsStored = { 2, 2, 3, 4, 5, 6, 7 }, SpiderlingBaseDamage = { 0, 10, 20, 30, 40, 50, 60 }, SpiderlingAPRatio = 0.15, SpiderlingBonusResist = { -20, 0, 20, 40, 60, 80, 100 }, SpiderlingArmor = { 0, 30, 50, 70, 90, 0, 0 }, SpiderlingsStoredCap = 20, SpiderlingMagicResist = { 0, 50, 70, 90, 110, 0, 0 }, Effect2Amount = { 0, 14, 24, 34, 44, 0, 0 }, Effect3Amount = { 0, 25, 25, 25, 25, 0, 0 }, Effect4Amount = { 0, 25, 25, 25, 25, 0, 0 }, Effect5Amount = { 0, 2, 3, 4, 5, 0, 0 }, Effect6Amount = { 0, 30, 50, 70, 90, 0, 0 }, Effect7Amount = { 0, 50, 70, 90, 110, 0, 0 }, Effect8Amount = { 4, 6, 8, 10, 12, 0, 0 }, Effect9Amount = 0.08 },
        calc = {
            PassiveTotalDamage = function(T, v, c) return v("PassiveBonusDamage") + 0.15 * T.ap() end,
            PassiveTotalHealing = function(T, v, c) return v("PassiveHealing") + 0.08 * T.ap() end,
            SpiderlingTotalDamage = function(T, v, c) return v("SpiderlingBaseDamage") + v("SpiderlingAPRatio") * T.ap() end,
        },
        fire = function(T, ctx) EL.swap(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    ranks = { maxR = 4, freeR = true },   -- League: she starts with Spider Form, which ranks up at 6, 11 and 16
    hooks = {
        reset = function(T, K)
            K.p = { cds = { h = {}, s = {} }, spider = false, stored = 0, lings = {}, boom = {} }
            EL.restoreHuman()   -- a new run starts in Human Form
        end,
        ranged = function(T) return not EL.spider(T) end,
        range = function(T, player, r) if EL.spider(T) then return EL.SPIDER_RANGE end end,
        speedMult = function(T) if EL.spider(T) then return 1 + EL.SPIDER_MS / D.base.ms end return 1 end,
        modelScale = function(T) if EL.spider(T) then return 0.02 end end,   -- the spider pet is her body
        icon = function(T, k) if EL.spider(T) and k ~= "R" then return "icon_c" .. k:lower() end end,
        attackAnim = function(T, n, player, t)
            if not EL.spider(T) then return end
            local a = n % 2 == 0 and "elisespider_attack1" or "elisespider_attack2"
            EL.bodyPlay(T, a)
            return a, n % 2 == 0 and "sfx_Elise_EliseSpiderBasicAttack" or "sfx_Elise_EliseSpiderBasicAttack2"
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid or not EL.spider(T) then return end
            EL.queen(T, player, t)
            T.vfx("Elise_Spider_BA_tar", { follow = t, height = T.midHeight(t) })
            for _, l in ipairs(EL.p(T).lings) do if not l.gone then l.order = t end end
        end,
        onSpellHit = function(T, ctx, e) if not EL.spider(T) and not e.isGrid and ctx.key ~= "R" then EL.storeOne(T) end end,
        ignoreHit = function(T) return EL.p(T).rappel ~= nil end,   -- untargetable on her thread
        noAttack = function(T) local K = T.state(); return K ~= nil and K.p.rappel ~= nil end,
        tick = function(T, player)
            EL.bodyTick(T, player)
            EL.boomTick(T, player)
            EL.rappelTick(T, player)
        end,
        newRoom = function(T, player)   -- her spider body and spiderlings (pets) come along on their own
            local p = EL.p(T)
            p.boom = {}
            if p.rappel then
                p.rappel = nil
                T.state().s.E.recast = nil
                for _, l in ipairs(p.lings) do l.o.scale = 1 end
            end
        end,
    },
}) D = kit.def
