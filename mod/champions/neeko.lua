-- Neeko. Numbers from ../reference/league/neeko (scripts/champ_info.py neeko), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local NK = {}
NK.Q_SPEED, NK.Q_RANGE = 2000, 800   -- NeekoQ
NK.E_RANGE, NK.E_SPEED, NK.E_WIDTH = 1000, 1300, 70   -- NeekoE's missile (empowered: EmpoweredWidth 100, +EmpoweredSpeed)
NK.R_RADIUS = 600                    -- NeekoR's castRange (SelfAoe)
NK.CLONE_MS = 340                    -- the clone runs at her base speed (not given)
NK.DISGUISE = "soraka"               -- Glamour: she looks like an ally (Soraka, one of the allies her files know)
NK.DISGUISE_LENS = { soraka_idle1 = 4.03, soraka_run = 1.03 }
NK.CLONE_LENS = { neeko_idle1 = 3, neeko_run = 0.8, neeko_death = 2 }

function NK.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end
local function unpet(T, pet)
    if not pet then return end
    pet.gone = true
    for _, id in ipairs(pet.fx) do T.vfxStop(id) end
    local l = T.pets()
    for i = #l, 1, -1 do if l[i] == pet then table.remove(l, i) end end
end

-- Inherent Glamour: after ChargeTime out of combat (and PassiveCooldown after the last disguise broke) she turns
-- into an ally (a body pet; her own model hidden) and enemies lose her. Taking a hit, being stunned or casting a
-- damaging ability breaks it.
function NK.combat(T) NK.p(T).calm = 0 end
function NK.glamourTick(T, player)
    local p = NK.p(T)
    p.calm = p.calm + 1
    if p.pcd > 0 then p.pcd = p.pcd - 1 end
    if p.breakIn then
        p.breakIn = p.breakIn - 1
        if p.breakIn <= 0 then p.breakIn = nil; NK.reveal(T) end
    end
    if not p.disguise then
        if p.pcd <= 0 and p.calm >= T.frames(D.passive.dv.ChargeTime) then NK.disguise(T, player) end
        return
    end
    local c = p.disguise
    c.pos, c.dormant, c.left = player.Position, true, 1e7
    local v = player.Velocity
    local moving = v:Length() > 0.6
    c.o.anims.dormant = moving and "soraka_run" or "soraka_idle1"
    if moving then c.yaw = math.atan(v.X, v.Y) end
    p.hide = (p.hide or 0) - 1
    if p.hide <= 0 and not p.seen then
        p.hide = 10
        for _, e in ipairs(T.enemiesNear(player.Position, 4000)) do
            if not e.isGrid then e:AddConfusion(EntityRef(player), 15, false) end
        end
    end
end
function NK.disguise(T, player)
    local p = NK.p(T)
    p.seen = false
    p.disguise = T.pet({ model = NK.DISGUISE, pos = player.Position, seconds = 1e7, ms = 0, range = 0,
        anims = { idle = "soraka_idle1", run = "soraka_run", attacks = { "soraka_idle1" }, death = "soraka_idle1", dormant = "soraka_idle1" },
        lens = NK.DISGUISE_LENS })
    p.disguise.dormant = true
    T.vfx("Neeko_P_cas", { model = true })
    T.vfx("Neeko_Disguise_CAC", { model = true })
    T.play("sfx_Neeko_NeekoP_cast_self", 0.6)
    T.vo("vo_Neeko_Spell2DPCastGeneral", 0.3)
    T.recache()
end
function NK.reveal(T)
    local p = NK.p(T)
    if not p.disguise then return end
    unpet(T, p.disguise)
    p.disguise = nil
    p.pcd = T.frames(D.passive.dv.PassiveCooldown)
    T.vfx("Neeko_P_Transform_Nonchamp", { model = true })
    T.play("sfx_Neeko_NeekoP_buffdeactivate", 0.6)
    T.recache()
end

-- Blooming Burst: a seed to the spot blooms for ExplosionDamage (250 around); when it hits an enemy it blooms
-- again 0.75 s later for SecondDamage (monsters MonsterBonus more), at most twice more
function NK.burst(T, ctx)
    local p, player = NK.p(T), ctx.player
    local to = T.room():GetClampedPosition(ctx.point or (player.Position + ctx.dir * T.lu(NK.Q_RANGE)), 10)
    T.vo("vo_Neeko_NeekoQ_cast3D", 0.4)
    T.play("sfx_Neeko_NeekoQ_OnMissileLaunch", 0.6)
    local n = math.max(1, math.floor(to:Distance(player.Position) / (T.lu(NK.Q_SPEED) / T.FPS)))
    p.seeds[#p.seeds + 1] = { from = player.Position, to = to, t = 0, n = n, rank = ctx.rank,
        fx = T.vfx("Neeko_Q_mis", { pos = player.Position, track = 2 }) }
end
function NK.bloom(T, player, b)
    local first = b.blooms == 0
    T.vfx("Neeko_Q_AoE_0" .. (b.blooms + 1), { pos = b.at })
    local hit = false
    for _, e in ipairs(T.enemiesNear(b.at, T.lu(D.Q.radius))) do
        if not e.isGrid and T.validTarget(e) then
            local dmg = first and T.calc(D.Q, "ExplosionDamage", b.rank) or T.calc(D.Q, "SecondDamage", b.rank)
            if not first and not T.isChampion(e) then dmg = dmg + T.val(D.Q.dv.MonsterBonus, b.rank) end
            T.damage(player, e, dmg, "magic", true)
            T.vfx("Neeko_Q_Hit", { follow = e, height = T.midHeight(e) })
            hit = true
        end
    end
    T.play(hit and ("sfx_Neeko_NeekoQ_hit" .. (b.blooms + 1)) or "sfx_Neeko_NeekoQ_hit_noenemy", 0.6)
    b.blooms = b.blooms + 1
    return hit and b.blooms < 3
end
function NK.seedTick(T, player)
    local p = NK.p(T)
    for i = #p.seeds, 1, -1 do
        local s = p.seeds[i]
        s.t = s.t + 1
        T.moveVfx(s.fx, s.from + (s.to - s.from) * (s.t / s.n))
        if s.t >= s.n then
            table.remove(p.seeds, i)
            T.vfxStop(s.fx)
            local b = { at = s.to, rank = s.rank, blooms = 0 }
            if NK.bloom(T, player, b) then b.next = T.frames(D.Q.dv.RepeatDelay); p.blooms[#p.blooms + 1] = b end
        end
    end
    for i = #p.blooms, 1, -1 do
        local b = p.blooms[i]
        b.next = b.next - 1
        if b.next <= 0 then
            T.vfx("Neeko_Q_bounce_0" .. math.min(2, b.blooms), { pos = b.at })
            if NK.bloom(T, player, b) then b.next = T.frames(D.Q.dv.RepeatDelay) else table.remove(p.blooms, i) end
        end
    end
end

-- Shapesplitter, passive: every 3rd attack is the passive bolt for PassiveBonusDamageCalc and PassiveHaste for 1 s
function NK.thirdHit(T, player, t)
    local p = NK.p(T)
    if p.wPassive then
        p.wPassive = false
        p.stacks = 0
        T.vfxStop(p.readyFx); p.readyFx = nil
        if T.rank("W") > 0 and not t.isGrid then
            local r = T.rank("W")
            local dmg = T.calc(D.W, "PassiveBonusDamageCalc", r)
            if not T.isChampion(t) then dmg = dmg + D.W.dv.MonsterBonus end
            T.damage(player, t, dmg, "magic", true)
            T.vfx("Neeko_W_P_Hit", { follow = t, height = T.midHeight(t) })
            T.buff("splitHaste", { ms = T.val(D.W.dv.PassiveHaste, r) / 100, seconds = D.W.dv.PassiveHasteDuration })
        end
        return
    end
    p.stacks = p.stacks + 1
    if p.stacks >= 2 and T.rank("W") > 0 and not p.readyFx then
        p.readyFx = T.vfx("Neeko_W_P_Ready", { model = true, track = 1e6 })
    end
end
-- Shapesplitter, active: invisible StealthDuration, and a clone of her runs on toward the aim for CloneDuration;
-- both gain Haste. The recast sends the clone elsewhere. The cooldown starts when the clone is gone.
function NK.split(T, ctx)
    local p, player = NK.p(T), ctx.player
    local r = ctx.rank
    local sec = D.W.dv.CloneDuration
    NK.cloneEnd(T)
    p.invis = T.frames(T.val(D.W.dv.StealthDuration, r))
    T.buff("split", { ms = T.val(D.W.dv.Haste, r) / 100, seconds = D.W.dv.HasteDuration })
    T.vfx("Neeko_W_Global_Haste", { model = true, track = D.W.dv.HasteDuration })
    T.play("sfx_Neeko_NeekoW_cast", 0.7)
    local c = T.pet({ model = "neeko", pos = player.Position, seconds = sec, ms = NK.CLONE_MS * (1 + T.val(D.W.dv.Haste, r) / 100), range = 0,
        runSpeed = D.anims.runSpeed,
        anims = { idle = "neeko_idle1", run = "neeko_run", attacks = { "neeko_idle1" }, death = "neeko_idle1" },
        lens = NK.CLONE_LENS,
        onEnd = function(T, pet)
            T.vfx("Neeko_W_clone_death", { pos = pet.pos })
            T.play("sfx_Neeko_NeekoWClone_clonedeath", 0.6)
            local q = NK.p(T)
            if q.clone == pet then q.clone = nil; T.state().s.W.recast = nil; T.startCd("W") end
        end })
    T.petVfx(c, "Neeko_W_Clone_Overlay", sec)
    T.petOrder(c, nil, T.room():GetClampedPosition(ctx.point or (player.Position + ctx.dir * T.lu(D.W.range)), 15))
    p.clone = c
    T.state().s.W.recast = { left = T.frames(sec), text = "W" }
end
function NK.order(T, player, aim)
    local c = NK.p(T).clone
    if not c or c.gone or c.dying then return false end
    T.petOrder(c, nil, T.room():GetClampedPosition(aim, 15))
    return true
end
function NK.cloneEnd(T)
    local c = NK.p(T).clone
    if c and not c.gone and not c.dying then T.petEnd(c) end
end
function NK.splitTick(T, player)
    local p = NK.p(T)
    local c = p.clone
    if c and not c.gone and not c.dying and not c.goTo then c.goTo = c.pos end   -- it stands where it stopped
    if p.invis > 0 then
        p.invis = p.invis - 1
        if p.invis % 10 == 0 then
            for _, e in ipairs(T.enemiesNear(player.Position, 4000)) do
                if not e.isGrid then e:AddConfusion(EntityRef(player), 15, false) end
            end
        end
    end
end

-- Tangle-Barbs: a barb through enemies, BaseDamage and a MinRootDuration root; after its first enemy it grows
-- (EmpoweredWidth), speeds up (+EmpoweredSpeed) and roots for MaxRootDuration
function NK.barbs(T, ctx)
    local player = ctx.player
    local r = ctx.rank
    local m
    local hits = 0
    T.vo("vo_Neeko_NeekoE_cast3D", 0.4)
    T.play("sfx_Neeko_NeekoE_OnMissileLaunch", 0.6)
    m = T.launch(ctx, { from = player.Position, dir = ctx.dir, range = NK.E_RANGE, speed = NK.E_SPEED, width = NK.E_WIDTH, pierce = true, height = 30,
        vfx = "Neeko_E_mis",
        spec = { onHit = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            local strong = hits > 0
            local sec = strong and T.val(D.E.dv.MaxRootDuration, r) or T.val(D.E.dv.MinRootDuration, r)
            T.damage(player, e, T.calc(D.E, "BaseDamage", r), "magic", true)
            T.root(e, sec)
            T.vfx(strong and "Neeko_E_Empowered_Tar" or "Neeko_E_tar", { follow = e, height = T.midHeight(e) })
            T.vfx("Neeko_E_Root", { follow = e, track = sec })
            T.play(strong and "sfx_Neeko_NeekoE_hit_empowered" or "sfx_Neeko_NeekoE_hit_first", 0.6)
            T.play("sfx_Neeko_NeekoE_hit_root", 0.5)
            hits = hits + 1
            if hits == 1 and m then   -- empowered from here on
                m.width = m.width * D.E.dv.EmpoweredWidth / NK.E_WIDTH
                m.speed = m.speed * (NK.E_SPEED + D.E.dv.EmpoweredSpeed) / NK.E_SPEED
                T.vfx("Neeko_E_Mis_empowered", { pos = m.pos, track = 0.8 })
                T.play("sfx_Neeko_NeekoE_missile_empowered", 0.5)
            end
        end } })
end

-- Pop Blossom: DelayUntilReveal of gathering power, then she leaps: enemies around (600) are knocked up for
-- DelayUntilExplosion; she lands for TotalDamage and a StunDuration stun. Prepared while disguised, it breaks the
-- disguise 0.5 s in.
function NK.blossom(T, ctx)
    local p, player = NK.p(T), ctx.player
    local dv = D.R.dv
    local r = ctx.rank
    p.pop = { rank = r, left = T.frames(T.val(dv.DelayUntilReveal, r)), phase = 1,
        fx = T.vfx("Neeko_R_Indicator_Enemy", { model = true, track = T.val(dv.DelayUntilReveal, r) + T.val(dv.DelayUntilExplosion, r) }) }
    T.play("sfx_Neeko_NeekoR_cast_self", 0.6)
    if p.disguise then p.breakIn = T.frames(dv.DelayBeforePassiveRemoval) end
end
function NK.popTick(T, player)
    local p = NK.p(T)
    local b = p.pop
    if not b then return end
    b.left = b.left - 1
    if b.left > 0 then return end
    local dv = D.R.dv
    if b.phase == 1 then
        NK.reveal(T)
        b.phase, b.left = 2, T.frames(T.val(dv.DelayUntilExplosion, b.rank))
        T.playAction("neeko_spell4", 1, nil, false)
        T.vfx("Neeko_R_Cas_EnemyOnly", { model = true })
        T.vo("vo_Neeko_NeekoR_cast3D", 0.6)
        T.play("sfx_Neeko_NeekoR_cast", 0.8)
        for _, e in ipairs(T.enemiesNear(player.Position, T.lu(NK.R_RADIUS))) do
            if not e.isGrid and T.validTarget(e) then T.knockUp(e, T.val(dv.DelayUntilExplosion, b.rank)) end
        end
        return
    end
    p.pop = nil
    T.vfxStop(b.fx)
    T.vfx("Neeko_R_Hit_AoE", { pos = player.Position })
    T.vfx("Neeko_Dunk_Zone", { pos = player.Position })
    local sec = T.val(dv.StunDuration, b.rank)
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(NK.R_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(D.R, "TotalDamage", b.rank), "magic", true)
            T.stun(e, sec)
            T.vfx("Neeko_R_Tar", { follow = e, height = T.midHeight(e), track = sec })
        end
    end
end

local kit = T.define("neeko", {
    base = { hp = 610, hpLvl = 104, regen = 7.5, regenLvl = 0.75, ad = 48, adLvl = 2.5, armor = 21, armorLvl = 5.2, mr = 30, mrLvl = 1.3, ms = 340, range = 550, as = 0.625, asLvl = 0.035, windupOffset = 0 },
    mana = { 450, 30, 1.4, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "neeko_idle1", run = "neeko_run", death = "neeko_death", runSpeed = 340,   -- base MS (the feet measure was of a jungle run clip)
        spawn = "neeko_respawn",   -- played in the recall arrival beam
        len = {
            neeko_attack1 = 3.17, neeko_attack2 = 3.17, neeko_channel = 1.03, neeko_channel_wndup = 1.3,
            neeko_dance_in = 0.27, neeko_dance_loop = 3.97, neeko_death = 3.33, neeko_idle1 = 8,
            neeko_idle2 = 8.37, neeko_idle3 = 2.03, neeko_idlein_animal = 7.4, neeko_idlein_toidle1 = 6.27,
            ["neeko_jg_run_-180"] = 2.73, ["neeko_jg_run_-90"] = 2.73, neeko_jg_run_0 = 2.73, neeko_jg_run_180 = 2.73,
            neeko_jg_run_90 = 2.73, neeko_joke_in = 3.6, neeko_joke_loop = 1.77, neeko_laugh = 3.47,
            neeko_passive_attack = 2.93, neeko_recall = 8.67, neeko_respawn = 6.23, neeko_run = 0.93,
            neeko_run_animal = 3.5, neeko_run_slow = 0.93, neeko_run_variation = 9.03, neeko_spell1 = 0.6,
            neeko_spell1_toidle = 9, neeko_spell1_torun = 1.3, neeko_spell2_torun = 1.7, ["neeko_spell3_-180"] = 0.83,
            ["neeko_spell3_-90"] = 0.83, neeko_spell3_0 = 0.83, neeko_spell3_180 = 0.83, neeko_spell3_90 = 0.83,
            neeko_spell3_toidle = 7.1, neeko_spell4 = 0.93, neeko_spell4_movetorun = 1.43, neeko_spell4_toidle = 8.17,
            neeko_taunt = 5.13, passive_celebration = 0.77, passive_jungle_transform = 0.8,
        },
        impact = { neeko_attack1 = 10, neeko_attack2 = 10, neeko_passive_attack = 10 },   -- castFrame
    },
    attack = {
        anims = { "neeko_attack1", "neeko_attack2" }, crit = "neeko_passive_attack",
        snd = { "sfx_Neeko_NeekoBasicAttack", "sfx_Neeko_NeekoBasicAttack" },
        missile = { vfx = "Neeko_BA_mis", speed = 2000 },
        hit = "Neeko_BA_tar", critHit = "Neeko_BA_crit_tar",
    },
    greet = "vo_Neeko_FirstEncounter3DGeneral",
    killVo = "vo_Neeko_Kill3DGeneral",
    -- Inherent Glamour: NK.glamourTick (the disguise is a Soraka body pet, her own model hidden). Enemies lose her
    -- until she damages something; a hit taken or a damaging ability breaks it. Magic penetration after it breaks
    -- does nothing here (Isaac's enemies have no magic resist).
    passive = {
        name = "Inherent Glamour",
        dv = { MagicPen = 0.2, MagicPenDuration = 4, ChargeTime = 2, PassiveCooldown = 6 },
        tip = "After {ChargeTime} seconds out of combat Neeko disguises herself as an allied champion (Soraka). Enemies lose track of her until she deals damage.\n\nThe disguise breaks when Neeko takes damage or casts a damaging Ability, and can't be used again for {PassiveCooldown} seconds.",
    },
    -- Blooming Burst: NK.burst, the blooms NK.seedTick / NK.bloom
    Q = {
        name = "Blooming Burst", spell = "NeekoQ",
        kind = "custom",
        cd = { 9, 9, 8.5, 8, 7.5, 7, 7 }, cost = { 50, 60, 70, 80, 90, 85 }, cast = 0.25, anim = "neeko_spell1", range = NK.Q_RANGE, radius = 250,
        vfx = { cast = "Neeko_Q_cas" },
        snd = { cast = false, hit = false },
        dv = { SlowAmount = 40, SlowDuration = 1, ZoneDamage = { 10, 60, 110, 160, 210, 260, 310 }, SecondaryDamage = { 10, 35, 60, 85, 110, 135, 160 }, RepeatDelay = 0.75, MonsterBonus = { 20, 35, 50, 65, 80, 95, 110 } },
        calc = {
            ExplosionDamage = function(T, v, c) return v("ZoneDamage") + 0.6 * T.ap() end,
            SecondDamage = function(T, v, c) return v("SecondaryDamage") + 0.25 * T.ap() end,
        },
        fire = function(T, ctx) NK.burst(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Shapesplitter: the third-attack bolt NK.thirdHit, the clone NK.split, its recast NK.order
    W = {
        name = "Shapesplitter", spell = "NeekoW",
        kind = "self",
        cd = { 16, 16, 15, 14, 13, 12, 12 }, range = 900, anim = "neeko_spell2_torun", cdAfter = true,
        snd = { cast = false, hit = false },
        dv = { CloneDuration = 3, StealthDuration = { 0, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5 }, CloneDamageTimer = { 0, 0.75, 0.75, 0.75, 0.75, 0.75, 0.75 }, Haste = { 15, 20, 25, 30, 35, 40, 45 }, HasteDuration = 3, PassiveDamage = { -5, 30, 65, 100, 135, 170, 205 }, PassiveHaste = { 2.5, 10, 17.5, 25, 32.5, 40, 47.5 }, PassiveHasteDuration = 1, MonsterBonus = 75, APRatio = 0.6 },
        calc = {
            PassiveBonusDamageCalc = function(T, v, c) return v("PassiveDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx) NK.split(T, ctx) end,
        recast = function(T, rc, player, aim) return NK.order(T, player, aim) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Tangle-Barbs: NK.barbs
    E = {
        name = "Tangle-Barbs", spell = "NeekoE",
        kind = "custom",
        cd = { 12, 12, 11.5, 11, 10.5, 10, 10 }, cost = { 60, 65, 70, 75, 80, 60 }, cast = 0.25, anim = "neeko_spell3_0", range = NK.E_RANGE, width = NK.E_WIDTH,
        vfx = { cast = "Neeko_E_cas_body" },
        snd = { cast = false, hit = false },
        dv = { Damage = { 45, 80, 115, 150, 185, 220, 255 }, BaseRootDuration = { 0, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5 }, MinRootDuration = { 0.5, 0.7, 0.9, 1.1, 1.3, 1.5, 1.7 }, TargetsRequiredForMaxValue = { 0, 2, 2, 2, 2, 2, 2 }, MaxRootDuration = { 1.75, 2, 2.25, 2.5, 2.75, 3, 3.25 }, EmpoweredWidth = 100, EmpoweredSpeed = 200 },
        calc = {
            BaseDamage = function(T, v, c) return v("Damage") + 0.65 * T.ap() end,
        },
        fire = function(T, ctx) NK.barbs(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Pop Blossom: NK.blossom, then NK.popTick (windup, leap, crash). Its shield was removed from League.
    R = {
        name = "Pop Blossom", spell = "NeekoR",
        kind = "self",
        cd = { 120, 120, 105, 90, 90, 90, 90 }, cost = 100, range = NK.R_RADIUS, anim = "neeko_channel_wndup",
        snd = { cast = false, hit = false },
        dv = { Damage = { -50, 150, 350, 550, 750, 950, 1150 }, Duration = { 0, 2.5, 2.5, 2.5, 2.5, 2.5, 2.5 }, StunDuration = { 0, 0.75, 0.75, 0.75, 0.75, 0.75, 0.75 }, ShieldAmount = { 50, 75, 100, 125, 150, 175, 200 }, ShieldDuration = { 0, 2, 2, 2, 2, 2, 2 }, DelayUntilReveal = { 0, 1.25, 1.25, 1.25, 1.25, 1.25, 1.25 }, DelayUntilExplosion = { 0, 0.6, 0.6, 0.6, 0.6, 0.6, 0.6 }, ShieldPerChampion = { 20, 40, 60, 80, 100, 120, 140 }, SlowAmount = 40, DelayBeforePassiveRemoval = 0.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + 1.2 * T.ap() end,
        },
        fire = function(T, ctx) NK.blossom(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { calm = 0, pcd = 0, seeds = {}, blooms = {}, stacks = 0, invis = 0 } end,
        modelScale = function(T) if NK.p(T).disguise then return 0.02 end end,   -- the Soraka pet is her body
        onCast = function(T, ctx)
            NK.combat(T)
            if ctx.key == "Q" or ctx.key == "E" then NK.reveal(T) end
        end,
        dealing = function(T, e, dmg, kind, isAuto)
            local p = NK.p(T)
            NK.combat(T)
            if p.disguise and not e.isGrid then p.seen = true end
        end,
        onDamage = function(T, player, dmg) NK.combat(T); NK.reveal(T) end,
        attackAnim = function(T, n, player, t)
            local p = NK.p(T)
            if p.stacks >= 2 and T.rank("W") > 0 then
                p.wPassive = true
                return "neeko_passive_attack", "sfx_Neeko_NeekoWPassiveAttack"
            end
            p.wPassive = false
        end,
        autoMissile = function(T, sw) if NK.p(T).wPassive then return "Neeko_W_P_mis" end end,
        onAutoHit = function(T, player, t) NK.thirdHit(T, player, t) end,
        tick = function(T, player)
            NK.glamourTick(T, player)
            NK.seedTick(T, player)
            NK.splitTick(T, player)
            NK.popTick(T, player)
        end,
        newRoom = function(T, player)
            local p = NK.p(T)
            for _, s in ipairs(p.seeds) do T.vfxStop(s.fx) end
            p.seeds, p.blooms = {}, {}
            NK.cloneEnd(T)
            if p.disguise then p.disguise.pos = player.Position end
        end,
    },
}) D = kit.def
