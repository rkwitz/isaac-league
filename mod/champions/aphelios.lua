-- Aphelios. Numbers from ../reference/league/aphelios (scripts/champ_info.py aphelios), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local AP = {}
AP.ORDER = { "calibrum", "severum", "gravitum", "infernum", "crescendum" }   -- the starting order
AP.CAP = { calibrum = "Calibrum", severum = "Severum", gravitum = "Gravitum", infernum = "Infernum", crescendum = "Crescendum" }
AP.L = { severum = "a", calibrum = "b", gravitum = "c", infernum = "d", crescendum = "e" }   -- the clips' weapon letters
AP.AMMO, AP.Q_AMMO = 50, 10          -- wiki: 50 Moonlight a weapon; an attack 1, an ability 10
AP.ASSEMBLE, AP.ASSEMBLE_QCD = 1, 1.5   -- wiki: Alune takes 1 s; the new weapon's ability waits 1.5 s
AP.QCD = { calibrum = { 10, 8 }, severum = { 10, 8 }, gravitum = { 12, 10 }, infernum = { 8, 5 }, crescendum = { 9, 6 } }   -- wiki, by level
AP.Q_LEVEL = 2                       -- the tooltip: the weapon's ability unlocks at level 2
AP.RUN = 345.3                       -- the run clips are the same length; one speed for all five
AP.Q_CAST = { calibrum = 0.35, severum = 0, infernum = 0.4, gravitum = 0.25, crescendum = 0.25 }   -- each weapon's spellCastTime
AP.MOONSHOT = { range = 1450, speed = 1850, width = 60 }
AP.ONSLAUGHT_R = 550                 -- wiki
AP.DUSKWAVE = { range = 650, angle = 40, delay = 0.25 }   -- wiki
AP.SENTRY = { range = 475, arm = 0.35 }                   -- wiki
AP.INFERNUM_CONE, AP.INFERNUM_LEN = 40, 450   -- Infernum's lesser bolts: a cone past the target (sizes a guess)
AP.R_SPLASH = 400                    -- wiki: Infernum's Moonlight Vigil bolts burst in 400
AP.GRAV_SLOW, AP.GRAV_LOW, AP.GRAV_DECAY = 0.3, 0.15, 0.7   -- wiki: 30% for 2.5 s, 15% after 0.7 s

function AP.p(T) return T.state().p end
function AP.sfx(w, rest) return "sfx_Aphelios_Aphelios" .. AP.CAP[w] .. rest end

-- the five Lunari: main hand, off hand, and the queue Alune hands out from
function AP.equip(T, w)
    T.vfx("Aphelios_P_swap_avatar_" .. w, { model = true })
    T.vfx("Aphelios_P_swap_gun_" .. w, { model = true })
end
function AP.spend(T, n)
    local p = AP.p(T)
    local w = p.main
    p.ammo[w] = math.max(0, p.ammo[w] - n)
    if p.ammo[w] > 0 and p.ammo[w] <= 5 and not p.warned then
        p.warned = true
        T.play("sfx_Aphelios_ApheliosPAmmoWarning_cast", 0.5)
    end
    if p.ammo[w] <= 0 then AP.reload(T) end
end
-- out of Moonlight: the empty weapon goes to the back of the queue and Alune makes the next one
function AP.reload(T)
    local p = AP.p(T)
    local old = p.main
    p.ammo[old] = nil
    table.insert(p.queue, old)
    p.main = table.remove(p.queue, 1)
    p.ammo[p.main] = AP.AMMO
    p.warned = false
    p.assemble = T.frames(AP.ASSEMBLE)
    p.qcd[p.main] = math.max(p.qcd[p.main] or 0, T.frames(AP.ASSEMBLE_QCD))
    T.play("sfx_Aphelios_ApheliosPAluneGunSelf_cast", 0.8)
    T.vo("vo_Aphelios_Spell2DPReload", 0.3)
    AP.equip(T, p.main)
    T.recache()
end
function AP.qCd(T, w) local c = AP.QCD[w]; return T.byLevel(c[1], c[2]) end

-- the weapons' attack effects: w is the weapon that hit, ability = an attack made by an ability
function AP.mark(T, e, bonus)
    if e.isGrid then return end
    local p = AP.p(T)
    local h = GetPtrHash(e)
    local m = p.marks[h]
    if not m then
        m = { e = e, n = 0, bonus = 0 }
        p.marks[h] = m
        m.fx = T.vfx("Aphelios_Q_calibrum_mark_target", { follow = e, height = T.midHeight(e) + 30, track = D.Q.dv.MarkDuration })
    end
    m.n = m.n + 1
    m.bonus = m.bonus + (bonus or 0)
    m.till = T.frame() + T.frames(D.Q.dv.MarkDuration)
end
function AP.grav(T, e, slow, rootLong)
    if e.isGrid then return end
    local p = AP.p(T)
    local h = GetPtrHash(e)
    local g = p.grav[h] or { e = e }
    p.grav[h] = g
    g.till = T.frame() + T.frames(D.Q.dvG.SlowDuration)
    g.high = T.frame() + T.frames(AP.GRAV_DECAY)
    g.long = g.long or rootLong
    T.slow(e, slow or AP.GRAV_SLOW, AP.GRAV_DECAY)
    if not g.fx then g.fx = T.vfx("Aphelios_BA_gravitum_debuff", { follow = e, height = T.midHeight(e), track = D.Q.dvG.SlowDuration }) end
end
function AP.chakram(T, n)
    local p = AP.p(T)
    p.chak = math.min(20, p.chak + n)
    p.chakLeft = T.frames(D.Q.dvC.MiniBuffDuration)
end
function AP.chakramBonus(T)
    local dv, n, sum = D.Q.dvC, AP.p(T).chak, 0
    for i = 1, n do sum = sum + math.max(dv.MiniDamageRatioMin, dv.MiniDamageRatioMax - (i - 1) * dv.MiniDamageRatioDecPer) end
    return sum * T.totalAd()
end
-- Severum: attacks heal a share of the damage; healing past full becomes a shield (capped)
function AP.severumHeal(T, player, dealt, ability)
    local p = AP.p(T)
    local f = ability and T.byLevel(0.05, 0.2) or T.byLevel(0.02, 0.08)
    local amt = dealt * f
    local missing = T.maxHp(player) - T.H.hp
    if amt > missing then
        local cap = T.byLevel(10, 160) + 0.06 * T.maxHp(player)
        local over = math.min(amt - math.max(0, missing), cap - (p.sevShield and p.sevShield.amount or 0))
        if over > 0 then
            if p.sevShield and p.sevShield.amount > 0 then
                p.sevShield.amount = p.sevShield.amount + over
                T.H.shield = T.H.shield + over
            else
                p.sevShield = T.shield(over, 30)
            end
        end
    end
    if missing > 0 then T.heal(player, math.min(amt, missing)) end
end
function AP.infernumSplash(T, player, w, t, amt)
    local dir = T.dirTo(player.Position, t.Position)
    for _, e in ipairs(T.inCone(t.Position, dir, AP.INFERNUM_LEN, AP.INFERNUM_CONE)) do
        if not e.isGrid and e.Index ~= t.Index and T.validTarget(e) then
            T.damage(player, e, amt, "physical")
            T.vfx("Aphelios_BA_Infernum_hit_tar", { follow = e, height = T.midHeight(e) })
        end
    end
end
function AP.weaponHit(T, player, w, t, dealt, ability)
    if t.isGrid or not T.validTarget(t) then
        if w == "severum" then AP.severumHeal(T, player, dealt, ability) end
        return
    end
    if w == "calibrum" and ability then AP.mark(T, t)
    elseif w == "severum" then AP.severumHeal(T, player, dealt, ability)
    elseif w == "gravitum" then AP.grav(T, t)
    elseif w == "infernum" then
        local pen = T.isChampion(t) and T.byLevel(0.75, 1) or T.byLevel(0.23, 0.3)
        AP.infernumSplash(T, player, w, t, T.totalAd() * pen)
    elseif w == "crescendum" then AP.chakram(T, 1) end
end
-- an attack made by an ability (the off hand's in Moonshot, Onslaught, Duskwave, the Sentry; the main hand's in
-- Moonlight Vigil): its own missile and hit, AD damage, then the weapon's effect
function AP.abilityShot(T, ctx, w, t, mult, from, extra)
    local player = ctx.player
    T.playKnown(AP.sfx(w, "LineAttack_OnCast"), 0.6)
    T.launch(ctx, { from = from, target = t, speed = 2400, height = 70, vfx = "Aphelios_BA_" .. w .. "_mis",
        onArrive = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            local dealt = T.damage(player, e, T.totalAd() * (mult or 1), "physical")
            T.vfx(w == "infernum" and "Aphelios_BA_Infernum_hit_tar" or ("Aphelios_BA_" .. w .. "_hit" .. ((w == "severum" or w == "crescendum") and "_tar" or "")),
                { follow = e, height = T.midHeight(e) })
            T.playKnown(AP.sfx(w, "LineAttack_OnHit"), 0.7)
            AP.weaponHit(T, player, w, e, dealt, true)
            if extra then extra(T, e, dealt) end
        end })
end

-- Moonshot (Calibrum): a long shot that marks the first enemy; the off hand then attacks it
function AP.moonshot(T, ctx)
    local p, player = AP.p(T), ctx.player
    local off = p.off
    T.play("sfx_Aphelios_ApheliosCalibrumQ_cast", 0.9)
    T.vo("vo_Aphelios_ApheliosCalibrumQ_cast3D", 0.4)
    T.vfx("Aphelios_Q_calibrum_cas", { model = true, dir = ctx.dir })
    ctx.hits = {}
    T.launch(ctx, { dir = ctx.dir, range = AP.MOONSHOT.range, speed = AP.MOONSHOT.speed, width = AP.MOONSHOT.width, height = 70, vfx = "Aphelios_Q_calibrum_mis",
        onArrive = function(T, c, t)
            if t.isGrid then return end
            T.hit(c, t, 1, { dmg = { calc = "MoonshotDamage", type = "physical" }, vfx = { hit = "Aphelios_Q_calibrum_hit" } })
            T.play("sfx_Aphelios_ApheliosCalibrumQ_OnHit", 0.9)
            if T.validTarget(t) then
                AP.mark(T, t)
                AP.abilityShot(T, c, off, t, 1)
            end
        end })
end
-- Onslaught (Severum): 1.75 s of shots at enemies around her, Severum and the off hand by turns
function AP.onslaught(T, ctx)
    local p = AP.p(T)
    local dv = D.Q.dvS
    local n = math.floor(dv.StartingAttacks * (1 + dv.ASCoeff * T.bonusAs()) + 0.5)
    local dur = T.frames(dv.Duration)
    p.onsl = { left = dur, every = math.max(1, math.floor(dur / n)), t = 0, n = 0, off = p.off, ctx = ctx }
    T.buff("onslaught", { ms = 0.25 + 0.001 * T.ap(), seconds = dv.Duration })
    T.vfx("Aphelios_Q_severum_cas", { model = true })
    p.onsl.fx = T.vfx("Aphelios_Q_severum_buff", { model = true, track = dv.Duration })
    T.play("sfx_Aphelios_ApheliosSeverumQ_OnCast", 0.9)
    T.vo("vo_Aphelios_ApheliosSeverumQ_cast3D", 0.4)
end
function AP.onslaughtTick(T, player)
    local p = AP.p(T)
    local o = p.onsl
    o.left = o.left - 1
    o.t = o.t + 1
    if o.t >= o.every then
        o.t = 0
        local best, bd
        for _, e in ipairs(T.enemiesNear(player.Position, T.lu(AP.ONSLAUGHT_R))) do
            if not e.isGrid and T.validTarget(e) then
                local d = e.Position:Distance(player.Position)
                if not bd or d < bd then best, bd = e, d end
            end
        end
        if best then
            o.n = o.n + 1
            local sev = o.n % 2 == 1
            local w = sev and "severum" or o.off
            T.playAction(sev and "aphelios_a_spell1_attack1_fast" or "aphelios_a_spell1_attack2_fast", 1, T.dirTo(player.Position, best.Position), true)
            local mult = T.byLevel(0.2, 0.41)
            if sev then
                local dealt = T.damage(player, best, T.totalAd() * mult, "physical")
                T.vfx("Aphelios_BA_severum_hit_tar", { follow = best, height = T.midHeight(best) })
                T.play("sfx_Aphelios_ApheliosSeverumLineAttack_cast", 0.6)
                AP.severumHeal(T, player, dealt, true)
            else
                AP.abilityShot(T, o.ctx, w, best, mult)
            end
        end
    end
    if o.left <= 0 then
        T.vfxStop(o.fx)
        p.onsl = nil
    end
end
-- Binding Eclipse (Gravitum): every enemy Gravitum slowed, anywhere, takes the damage and is rooted
function AP.eclipse(T, ctx)
    local p, player = AP.p(T), ctx.player
    T.play("sfx_Aphelios_ApheliosGravitumQ_cast", 0.9)
    T.vo("vo_Aphelios_ApheliosGravitumQ_cast3D", 0.4)
    T.vfx("Aphelios_Q_gravitum_cas", { model = true })
    ctx.hits = {}
    local any = false
    for h, g in pairs(p.grav) do
        local e = g.e
        if T.frame() < g.till and T.validTarget(e) then
            T.vfx("Aphelios_Q_gravitum_beam", { pos = player.Position, target = e, track = 0.4 })
            T.hit(ctx, e, 1, { dmg = { calc = "EclipseDamage", type = "magic" }, vfx = { hit = "Aphelios_Q_gravitum_root_activate" } })
            T.stun(e, g.long and D.R.dv.GravitumRRootDuration or D.Q.dvG.RootDuration)
            T.vfx("Aphelios_Q_gravitum_root_ground", { pos = e.Position, track = 1 })
            T.vfxStop(g.fx)
            p.grav[h] = nil
            any = true
        end
    end
    if any then T.play("sfx_Aphelios_ApheliosGravitumRoot_buffactivate", 0.8) end
end
-- Duskwave (Infernum): a cone; a moment later the off hand shoots everyone it hit
function AP.duskwave(T, ctx)
    local p, player = AP.p(T), ctx.player
    local off = p.off
    T.play("sfx_Aphelios_ApheliosInfernumQ_OnCast", 0.9)
    T.play("sfx_Aphelios_ApheliosInfernumQCastBurst_cast", 0.7)
    T.vo("vo_Aphelios_ApheliosInfernumQ_cast3D", 0.4)
    T.vfx("Aphelios_Q_infernum_cone", { pos = player.Position, dir = ctx.dir })
    ctx.hits = {}
    local hit = {}
    for _, e in ipairs(T.inCone(player.Position, ctx.dir, AP.DUSKWAVE.range, AP.DUSKWAVE.angle)) do
        if not e.isGrid then
            T.hit(ctx, e, 1, { dmg = { calc = "DuskwaveDamage", type = "physical" }, vfx = { hit = "Aphelios_BA_Infernum_hit_tar" } })
            if T.validTarget(e) then hit[#hit + 1] = e end
        end
    end
    if #hit > 0 then p.dusk = { left = T.frames(AP.DUSKWAVE.delay), list = hit, off = off, ctx = ctx } end
end
-- Sentry (Crescendum): a turret that shoots with a copy of the off hand; it lasts 20 s, 4 once it starts shooting
function AP.sentry(T, ctx)
    local p = AP.p(T)
    local dv = D.Q.dvC
    local pos = T.clamp(ctx.player.Position, ctx.aim, AP.SENTRY.range)
    T.play("sfx_Aphelios_ApheliosCrescendumQ_OnCast", 0.9)
    T.vo("vo_Aphelios_ApheliosCrescendumQ_cast3D", 0.4)
    T.vfx("Aphelios_Q_crescendum_mis", { pos = ctx.player.Position, target = nil, track = 0.3 })
    local s = { pos = pos, w = p.off, arm = T.frames(AP.SENTRY.arm), left = T.frames(dv.TurretDurationIdle), cd = 0, active = false,
                fx = T.vfx("Aphelios_Q_crescendum_turret_indicator_dormant", { pos = pos, track = dv.TurretDurationIdle }),
                ctx = { key = "Q", sp = D.Q, rank = 1, player = ctx.player, dir = ctx.dir } }
    T.playKnown("sfx_Aphelios_ApheliosCrescendumQ" .. AP.CAP[p.off] .. "_buffactivate", 0.7)
    p.sentries[#p.sentries + 1] = s
end
function AP.sentryTick(T, player)
    local p = AP.p(T)
    local dv = D.Q.dvC
    for i = #p.sentries, 1, -1 do
        local s = p.sentries[i]
        s.left = s.left - 1
        if s.arm > 0 then s.arm = s.arm - 1
        else
            if s.cd > 0 then s.cd = s.cd - 1 end
            if s.cd <= 0 then
                local best, bd
                for _, e in ipairs(T.enemiesNear(s.pos, T.lu(dv.AttackRange))) do
                    if not e.isGrid and T.validTarget(e) then
                        local d = e.Position:Distance(s.pos)
                        if not bd or d < bd then best, bd = e, d end
                    end
                end
                if best then
                    if not s.active then
                        s.active = true
                        s.left = math.min(s.left, T.frames(dv.TurretDurationActive))
                        T.vfxStop(s.fx)
                        s.fx = T.vfx("Aphelios_Q_crescendum_turret_indicator_Active", { pos = s.pos, track = dv.TurretDurationActive })
                    end
                    s.cd = math.max(6, T.frames(T.attackSeconds(player)))
                    local w = s.w
                    T.playKnown(AP.sfx(w, "LineAttack_OnCast"), 0.5)
                    T.launch(s.ctx, { from = s.pos, target = best, speed = 2400, height = 60, vfx = "Aphelios_BA_" .. w .. "_mis",
                        onArrive = function(T, c, e)
                            if e.isGrid or not T.validTarget(e) then return end
                            local dealt = T.damage(player, e, T.calc(D.Q, "SentryDamage", 1), "physical")
                            T.vfx("Aphelios_Q_crescendum_turret_tar", { follow = e, height = T.midHeight(e) })
                            AP.weaponHit(T, player, w, e, dealt, true)
                        end })
                end
            end
        end
        if s.left <= 0 then
            T.vfxStop(s.fx)
            T.play("sfx_Aphelios_ApheliosCrescendumQ_OnBuffDeactivate", 0.5)
            table.remove(p.sentries, i)
        end
    end
end

-- Moonlight Vigil: a moon-blast that bursts on the first enemy; then the main hand shoots everyone it hit
function AP.vigil(T, ctx)
    local p, player, sp = AP.p(T), ctx.player, D.R
    local w = p.main
    T.play("sfx_Aphelios_ApheliosRMis_OnMissileLaunch", 0.9)
    ctx.hits = {}
    local m = T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = sp.speed, width = sp.width, height = 80, vfx = "Aphelios_R_Mis_" .. w,
        onArrive = function(T, c, t) AP.vigilBurst(T, c, w, t.Position) end })
    m.onEnd = function(T, c, pos) T.vfx("Aphelios_R_Fizzle", { pos = pos }) end
end
function AP.vigilBurst(T, ctx, w, pos)
    local p, player, sp, r = AP.p(T), ctx.player, D.R, ctx.rank
    T.vfx("Aphelios_R_Explosion_" .. w, { pos = pos })
    T.play("sfx_Aphelios_ApheliosRMis_OnHit", 0.9)
    local list = {}
    for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.radius))) do
        if not e.isGrid then
            local extra = w == "infernum" and T.calc(sp, "InfernumRBonusDamage", r) or 0
            T.hit(ctx, e, 1, { dmg = function(T, rank) return T.calc(sp, "MaxDamage", rank) + extra end, dmgType = "physical", vfx = { hit = "Aphelios_R_hit_tar" } })
            if T.validTarget(e) then
                list[#list + 1] = e
                T.vfx("Aphelios_R_mark", { follow = e, height = T.midHeight(e) + 30, track = 0.4 })
                if w == "gravitum" then AP.grav(T, e, sp.dv.GravitumRBonusSlowBase, true) end
                if w == "crescendum" then AP.chakram(T, T.val(sp.dv.CrescendumRBonusMinis, r)) end
            end
        end
    end
    if #list > 0 and w == "severum" then T.heal(player, T.val(sp.dv.SeverumRHealBonus, r)) end
    if #list > 0 then p.vigil = { left = T.frames(0.3), list = list, w = w, ctx = ctx } end
end
function AP.vigilShots(T, v)
    local sp, r = D.R, v.ctx.rank
    local mult = T.calc(sp, "CritDamageModCalc", r) * (v.w == "infernum" and D.Q.dvI.InfernumDamageMultiplier or 1)
    for _, e in ipairs(v.list) do
        if T.validTarget(e) then
            T.vfx("Aphelios_R_moonbeam_" .. v.w, { follow = e, height = 0, track = 0.5 })
            AP.abilityShot(T, v.ctx, v.w, e, mult, nil, function(T, t, dealt)
                T.vfx("Aphelios_R_moonbeam_" .. v.w .. "_boom", { pos = t.Position })
                if v.w == "calibrum" then AP.mark(T, t, T.val(sp.dv.CalibrumRMarkBonusDamage, r)) end
                if v.w == "infernum" then
                    for _, o in ipairs(T.enemiesNear(t.Position, T.lu(AP.R_SPLASH))) do
                        if not o.isGrid and o.Index ~= t.Index and T.validTarget(o) then
                            T.damage(T.player(), o, T.totalAd() * D.Q.dvI.InfernumDamageMultiplier * T.calc(sp, "InfernumRPenalty", r), "physical")
                        end
                    end
                end
            end)
        end
    end
end

local kit = T.define("aphelios", {
    base = { hp = 600, hpLvl = 102, regen = 3.25, regenLvl = 0.55, ad = 55, adLvl = 2.3, armor = 26, armorLvl = 4.2, mr = 33, mrLvl = 1.1, ms = 325, range = 550, as = 0.665, asLvl = 0.021, windupOffset = 0 },
    mana = { 348, 42, 1.3, 0.08 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "aphelios_a_idle1", run = "aphelios_d_run_fast", death = "aphelios_death", runSpeed = 345.3,   -- the run clip's own speed (feet) x skin scale
        len = {
            aphelios_a_attack1 = 0.43, aphelios_a_attack1_to_idle = 3.97, aphelios_a_attack1_to_run1 = 0.57, aphelios_a_attack1_to_run2 = 1.6,
            aphelios_a_attack2 = 0.43, aphelios_a_attack2_to_idle = 3.97, aphelios_a_attack2_to_run1 = 1.63, aphelios_a_idle1 = 2.17,
            aphelios_a_idle_in = 6.03, aphelios_a_run1 = 1.1, aphelios_a_run_fast = 1.1, aphelios_a_run_homeguard = 1.37,
            aphelios_a_spell1_activate = 0.63, aphelios_a_spell1_attack1 = 0.4, ["aphelios_a_spell1_attack1_-90"] = 0.4, aphelios_a_spell1_attack1_180 = 0.4,
            aphelios_a_spell1_attack1_90 = 0.4, aphelios_a_spell1_attack1_fast = 0.4, aphelios_a_spell1_attack1_nomove = 0.4, aphelios_a_spell1_attack2 = 0.4,
            ["aphelios_a_spell1_attack2_-90"] = 0.4, aphelios_a_spell1_attack2_180 = 0.4, aphelios_a_spell1_attack2_90 = 0.4, aphelios_a_spell1_attack2_fast = 0.43,
            aphelios_a_spell1_attack2_nomove = 0.4, aphelios_a_spell1_idle = 1.37, aphelios_a_spell1_idle_in = 1.17, aphelios_a_spell1_run = 1.1,
            aphelios_a_spell1_run_in = 0.57, aphelios_a_spell1_to_a_run1 = 0.77, aphelios_a_spell2 = 0.63, aphelios_a_spell2_to_idle = 2.33,
            aphelios_a_spell2_to_run = 0.27, aphelios_b_attack1 = 2.37, aphelios_b_attack2 = 2.37, aphelios_b_attack_to_idle = 1.1,
            aphelios_b_attack_to_run = 1.1, ["aphelios_b_attack_to_run3_-135"] = 1.1, ["aphelios_b_attack_to_run3_-180"] = 1.1, ["aphelios_b_attack_to_run3_-45"] = 1.1,
            ["aphelios_b_attack_to_run3_-90"] = 1.1, aphelios_b_attack_to_run3_0 = 1.1, aphelios_b_attack_to_run3_135 = 1.1, aphelios_b_attack_to_run3_180 = 1.1,
            aphelios_b_attack_to_run3_45 = 1.1, aphelios_b_attack_to_run3_90 = 1.1, aphelios_b_idle1 = 1.63, aphelios_b_idle_in = 4.4,
            aphelios_b_run1 = 1.1, aphelios_b_run_fast = 1.1, aphelios_b_run_homeguard = 1.37, aphelios_b_spell1 = 1.7,
            aphelios_b_spell1_attack = 0.97, aphelios_b_spell1_attack2 = 0.7, aphelios_b_spell1_attack_to_idle = 1.93, aphelios_b_spell1_to_run = 0.7,
            ["aphelios_b_spell1_to_run_-90"] = 0.7, aphelios_b_spell1_to_run_180 = 0.7, aphelios_b_spell1_to_run_90 = 0.7, aphelios_b_spell2 = 0.63,
            aphelios_b_spell2_to_idle = 2.27, aphelios_b_spell2_to_run = 1.2, aphelios_base_channel = 1.03, aphelios_base_channel_wndp = 1.03,
            aphelios_base_recall = 9.37, aphelios_c_attack1 = 0.43, aphelios_c_attack2 = 0.43, aphelios_c_attack_to_idle = 3.93,
            aphelios_c_attack_to_run = 1.1, aphelios_c_idle1 = 1.9, aphelios_c_idle_in = 6, aphelios_c_run1 = 1.1,
            aphelios_c_run_fast = 1.1, aphelios_c_run_homeguard = 1.37, aphelios_c_spell1 = 1.7, aphelios_c_spell1_to_idle = 1.63,
            aphelios_c_spell1_to_run = 0.5, aphelios_c_spell2 = 0.63, aphelios_c_spell2_to_idle = 2.67, aphelios_c_spell2_to_run = 1.2,
            aphelios_d_attack1 = 0.4, aphelios_d_attack2 = 0.4, ["aphelios_d_attack2_-179"] = 1.4, ["aphelios_d_attack2_-90"] = 1.4,
            aphelios_d_attack2_179 = 1.4, aphelios_d_attack2_90 = 1.4, aphelios_d_attack_to_idle = 3.97, aphelios_d_attack_to_run = 0.57,
            aphelios_d_attack_to_run2 = 1.4, aphelios_d_idle1 = 1.63, aphelios_d_idle_in = 2.5, aphelios_d_run1 = 1.1,
            aphelios_d_run_fast = 1.1, aphelios_d_run_homeguard = 1.37, aphelios_d_spell1 = 1.3, aphelios_d_spell1_to_idle = 1.93,
            aphelios_d_spell1a = 0.7, aphelios_d_spell1a_to_idle = 3, aphelios_d_spell1a_to_run = 0.47, aphelios_d_spell1b = 0.7,
            aphelios_d_spell1b_to_idle = 2.97, aphelios_d_spell1b_to_run = 0.6, aphelios_d_spell2 = 0.63, aphelios_d_spell2_to_idle = 2.27,
            aphelios_d_spell2_to_run = 0.73, aphelios_dance = 8.7, aphelios_death = 4.43, aphelios_e_attack1 = 0.53,
            aphelios_e_attack2 = 0.53, aphelios_e_attack_to_idle1 = 3.93, aphelios_e_attack_to_idle2 = 3.93, aphelios_e_attack_to_run = 1.23,
            aphelios_e_catch = 0.63, aphelios_e_idle1 = 1.63, aphelios_e_idle_in = 6.43, aphelios_e_run1 = 1.1,
            aphelios_e_run_homeguard = 1.37, aphelios_e_spell1 = 1.57, aphelios_e_spell1__to_idle = 1.37, ["aphelios_e_spell1_to_run_-180"] = 1.1,
            ["aphelios_e_spell1_to_run_-90"] = 1.1, aphelios_e_spell1_to_run_0 = 1.1, aphelios_e_spell1_to_run_180 = 1.1, aphelios_e_spell1_to_run_90 = 1.1,
            aphelios_e_spell2 = 0.63, aphelios_e_spell2_run = 1.27, aphelios_e_spell2_to_idle = 2.8, aphelios_joke_loop = 1.03,
            aphelios_joke_start = 5.33, aphelios_laugh_a = 2.17, aphelios_laugh_b = 1.63, aphelios_laugh_c = 1.9,
            aphelios_laugh_d = 1.63, aphelios_laugh_e = 1.63, aphelios_respawn_a = 2.7, aphelios_respawn_b = 2.53,
            aphelios_spell4 = 1.23, aphelios_taunt = 5.87, aphelios_taunt_loop = 1.03,
        },
        impact = { aphelios_a_attack1 = 7.3, aphelios_a_attack2 = 7.3, aphelios_b_attack1 = 7.3, aphelios_b_attack2 = 7.3, aphelios_c_attack1 = 7.3,
                   aphelios_c_attack2 = 7.3, aphelios_d_attack1 = 7.3, aphelios_d_attack2 = 7.3, aphelios_e_attack1 = 10, aphelios_e_attack2 = 10 },   -- castFrame
    },
    -- each weapon's own clips, sounds and missile come from the hooks (attackAnim, autoMissile); Severum hits at once
    attack = {
        anims = { "aphelios_b_attack1", "aphelios_b_attack2" },
        snd = { "sfx_Aphelios_ApheliosCalibrumAttack" },
        missile = { vfx = "Aphelios_BA_calibrum_mis", speed = 1500 },
        hit = "Aphelios_BA_calibrum_hit",
    },
    greet = "vo_Aphelios_Move2DFirst",
    killVo = "vo_Aphelios_Laugh3DGeneral",
    -- The Hitman and the Seer: his rank-ups are stats, not abilities: Q = attack damage (ADPerRank), W = attack speed
    -- (ASPerRank), E = lethality (APPerRank; Isaac's monsters have no armor, so it does nothing). The weapon's
    -- ability (Q) and Phase (W) need no rank; Q unlocks at level 2.
    -- The five Lunari: AP.equip / AP.spend / AP.reload; each attack spends 1 Moonlight, each ability 10.
    passive = {
        name = "The Hitman and the Seer",
        dv = { MaxRanksPerStat = 6, ADPerRank = 4, ASPerRank = 0.09, APPerRank = 4.5 },
        calc = {
            AttackSpeed = function(T, v, c) return v("ASPerRank") * T.rank("W") end,
            AttackSpeedMax = function(T, v, c) return (v("MaxRanksPerStat")) * (v("ASPerRank")) end,
            AttackDamage = function(T, v, c) return v("ADPerRank") * T.rank("Q") end,
            AttackDamageMax = function(T, v, c) return (v("MaxRanksPerStat")) * (v("ADPerRank")) end,
            ArPenBonus = function(T, v, c) return v("APPerRank") * T.rank("E") end,
            ArPenBonusMax = function(T, v, c) return (v("MaxRanksPerStat")) * (v("APPerRank")) end,
        },
        pct = { AttackSpeed = true, AttackSpeedMax = true },
        text = function(T) local p = T.state().p; return p.main and tostring(p.ammo[p.main] or 0) or "" end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- the main-hand weapon's ability: Moonshot, Onslaught, Binding Eclipse, Duskwave or Sentry (AP.moonshot ...);
    -- 60 mana and 10 Moonlight; each weapon keeps its own cooldown (AP.QCD, by level)
    Q = {
        name = "Weapon Abilities", spell = "ApheliosQ_ClientTooltipWrapper",
        kind = "custom",
        cd = 9, cost = 60, cast = 0.25, range = AP.MOONSHOT.range,
        snd = { cast = false, mis = false, hit = false },
        dv = { MarkDuration = 4.5, BonusRange = 100, MaxMarkRange = 1800 },
        dvG = { SlowDuration = 2.5, RootDuration = 1 },
        dvS = { Duration = 1.75, StartingAttacks = 6, ASCoeff = 0.33334 },
        dvI = { InfernumDamageMultiplier = 1.1 },
        dvC = { MiniBuffDuration = 5, TurretDurationIdle = 20, TurretDurationActive = 4, AttackRange = 500, MiniDamageRatioMax = 0.16, MiniDamageRatioMin = 0.05, MiniDamageRatioDecPer = 0.015, TurretAPRatio = 0.5 },
        calc = {
            -- the bins give these by level breakpoints the extraction can't read: the wiki's ranges, by level
            MoonshotDamage = function(T, v, c) return T.byLevel(80, 170) + T.byLevel(0.42, 0.6) * T.bonusAd() + T.ap() end,
            EclipseDamage = function(T, v, c) return T.byLevel(50, 140) + T.byLevel(0.32, 0.5) * T.bonusAd() + 0.7 * T.ap() end,
            DuskwaveDamage = function(T, v, c) return T.byLevel(20, 110) + T.byLevel(0.15, 0.21) * T.bonusAd() + 0.7 * T.ap() end,
            SentryDamage = function(T, v, c) return T.byLevel(35, 125) + T.byLevel(0.34, 0.52) * T.bonusAd() + 0.5 * T.ap() end,
            BonusDamagePerMark = function(T, v, c) return 15 + 0.15 * T.totalAd() end,
        },
        canCast = function(T, ctx)
            local p = AP.p(T)
            if T.level() < AP.Q_LEVEL or p.assemble > 0 or p.onsl then return false end
            local w = p.main
            ctx.weapon = w
            local q = AP.p(T).qcd[w] or 0
            ctx.sp.cast = AP.Q_CAST[w] or 0.25
            return q <= 0
        end,
        fire = function(T, ctx)
            local p = AP.p(T)
            local w = ctx.weapon
            p.qcd[w] = T.frames(AP.qCd(T, w))
            T.playAction("aphelios_" .. AP.L[w] .. (AP.L[w] == "a" and "_spell1_activate" or "_spell1"), 1, ctx.dir, true)   -- Calibrum has no plain A_Spell1
            if w == "calibrum" then AP.moonshot(T, ctx)
            elseif w == "severum" then AP.onslaught(T, ctx)
            elseif w == "gravitum" then AP.eclipse(T, ctx)
            elseif w == "infernum" then AP.duskwave(T, ctx)
            else AP.sentry(T, ctx) end
            AP.spend(T, math.min(AP.Q_AMMO, p.ammo[w] or 0))
        end,
        tip = "Aphelios uses his main-hand weapon's Ability:\nCalibrum, Moonshot: a long-range shot for {MoonshotDamage} physical damage that Marks its target; the off-hand weapon then attacks it.\nSeverum, Onslaught: speed and a flurry of shots at nearby enemies with both weapons, healing.\nGravitum, Binding Eclipse: every enemy slowed by Gravitum takes {EclipseDamage} magic damage and is Rooted.\nInfernum, Duskwave: a cone for {DuskwaveDamage} physical damage; the off-hand weapon then shoots everyone hit.\nCrescendum, Sentry: a turret that attacks with the off-hand weapon for {SentryDamage} physical damage.",
    },
    -- Phase: swap the main and off hands (not while Alune is making a weapon, nor during Onslaught)
    W = {
        name = "Phase", spell = "ApheliosW",
        kind = "self",
        cd = 0.8,
        snd = { cast = false, mis = false, hit = false },
        canCast = function(T) local p = AP.p(T); return p.assemble <= 0 and p.onsl == nil end,
        fire = function(T, ctx)
            local p = AP.p(T)
            p.main, p.off = p.off, p.main
            p.ammo[p.main] = p.ammo[p.main] or AP.AMMO
            T.playAction("aphelios_" .. AP.L[p.main] .. "_spell2", 1, nil, true)
            T.play("sfx_Aphelios_ApheliosW" .. AP.CAP[p.main] .. "_swap", 0.8)
            T.vo("vo_Aphelios_ApheliosW_cast3D", 0.3)
            AP.equip(T, p.main)
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- the off-hand weapon's slot: no ability of its own (its rank is the Lethality stat)
    E = {
        name = "Weapon Queue System", spell = "ApheliosE_ClientTooltipWrapper",
        kind = "self",
        cd = 0,
        canCast = function() return false end,
        tip = "Shows Aphelios' off-hand weapon. Ranking it up grants Lethality.",
    },
    -- Moonlight Vigil: a blast to 1300 at 1000 that bursts on the first enemy (210) for MaxDamage, then the main
    -- hand shoots everyone it hit (AD, its crit scaling), with that weapon's extra: Calibrum's marks hit harder,
    -- Severum heals, Gravitum slows 99% and roots longer, Infernum's blast and bolts hit harder and burst,
    -- Crescendum gets 5 chakrams a target
    R = {
        name = "Moonlight Vigil", spell = "ApheliosR",
        kind = "custom",
        cd = { 120, 120, 110, 100, 100, 100, 100 }, cost = 100, cast = 0.5, anim = "aphelios_spell4", range = 1300, radius = 210, width = 110, speed = 1000,
        vfx = { cast = "Aphelios_R_cas" },
        snd = { cast = "sfx_Aphelios_ApheliosR_OnCast", mis = false, hit = false },
        vo = "vo_Aphelios_ApheliosR_cast3D", voChance = 1,
        dv = { RBaseDamage = { 75, 125, 175, 225, 275, 325, 375 }, SeverumRHealBonus = { 150, 250, 350, 450, 550, 650, 750 }, CalibrumRMarkBonusDamage = { 20, 50, 80, 110, 140, 170, 200 }, CrescendumRBonusMinis = { 0, 5, 5, 5, 5, 5, 5 }, InfernumRBonusDamageBase = { 0, 50, 100, 150, 200, 250, 300 }, GravitumRBonusSlowBase = 0.99, CritDamageMod = 0.3, GravitumRRootDuration = 1.35 },
        calc = {
            MaxDamage = function(T, v, c) return v("RBaseDamage") + 0.2 * T.bonusAd() + 1 * T.ap() end,
            InfernumRBonusDamage = function(T, v, c) return v("InfernumRBonusDamageBase") + 0.25 * T.bonusAd() end,
            GravitumRBonusSlow = function(T, v, c) return v("GravitumRBonusSlowBase") end,
            CritDamageModCalc = function(T, v, c) return 1 + (v("CritDamageMod")) * ((1 * T.crit()) * ((1 * (1 + T.critDamage()) + -1))) end,
            InfernumRPenalty = function(T, v, c) return 0.9 end,
        },
        pct = { GravitumRBonusSlow = true, CritDamageModCalc = true, InfernumRPenalty = true },
        dmg = { calc = "MaxDamage", type = "physical" },
        canCast = function(T) return AP.p(T).onsl == nil end,
        fire = function(T, ctx)
            T.vfx("Aphelios_R_cas_" .. AP.p(T).main, { model = true })
            AP.vigil(T, ctx)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    ranks = { max = 6, free = { Q = true, W = true } },
    hooks = {
        keep = { "main", "off", "queue", "ammo" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K)
            K.p = { main = "calibrum", off = "severum", queue = { "gravitum", "infernum", "crescendum" },
                    ammo = { calibrum = AP.AMMO, severum = AP.AMMO }, qcd = {}, assemble = 0, marks = {}, grav = {},
                    chak = 0, chakLeft = 0, sentries = {} }
        end,
        icon = function(T, k)
            local p = T.state().p
            if not p.main then return end
            if k == "Q" then return "icon_q_" .. p.main end
            if k == "E" then return "icon_e_" .. p.off end
        end,
        slotText = function(T, k)
            local p = T.state().p
            if k == "E" and p.off then return tostring(p.ammo[p.off] or AP.AMMO) end
            if k == "Q" and p.main then return tostring(p.ammo[p.main] or 0) end
        end,
        adBonus = function(T) return D.passive.dv.ADPerRank * T.rank("Q") end,
        asBonus = function(T) return D.passive.dv.ASPerRank * T.rank("W") end,
        -- Severum hits at once (no missile)
        ranged = function(T) local K = T.state(); return not (K and K.p.main == "severum") end,
        autoMissile = function(T, sw) return "Aphelios_BA_" .. AP.p(T).main .. "_mis" end,
        range = function(T, player, r, t)
            local p = AP.p(T)
            if t and not t.isGrid then
                local m = p.marks[GetPtrHash(t)]
                if m and T.frame() < m.till then return math.max(r, D.Q.dv.MaxMarkRange) end
            end
            if p.main == "calibrum" then return r + D.Q.dv.BonusRange end
        end,
        attackAnim = function(T, n, player, t)
            local p = AP.p(T)
            local l = AP.L[p.main]
            return "aphelios_" .. l .. "_attack" .. (n % 2 + 1), AP.sfx(p.main, "Attack")
        end,
        dealing = function(T, e, dmg, kind, isAuto)
            if not isAuto then return dmg end
            local p = AP.p(T)
            if p.main == "infernum" then dmg = dmg * D.Q.dvI.InfernumDamageMultiplier end
            if p.main == "crescendum" and p.chak > 0 then dmg = dmg + AP.chakramBonus(T) end
            return dmg
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            local p = AP.p(T)
            local w = p.main
            if crit then T.playKnown("sfx_Aphelios_ApheliosCritAttack_hit", 0.7) end
            T.playKnown(AP.sfx(w, "Attack_hit"), 0.8)
            if not t.isGrid then
                -- Calibrum's marks: an attack on a marked enemy (from as far as 1800) spends them all
                local h = GetPtrHash(t)
                local m = p.marks[h]
                if m and T.frame() < m.till then
                    T.damage(player, t, T.calc(D.Q, "BonusDamagePerMark", 1) * m.n + m.bonus, "physical")
                    T.vfx("Aphelios_Q_Calibrum_Chain_Hit", { follow = t, height = T.midHeight(t) })
                    T.play("sfx_Aphelios_ApheliosCalibrumQMarkRed_hit", 0.8)
                    T.vfxStop(m.fx)
                    p.marks[h] = nil
                end
                AP.weaponHit(T, player, w, t, dealt, false)
            end
            AP.spend(T, 1)
        end,
        tick = function(T, player)
            local p, K = AP.p(T), T.state()
            if p.assemble > 0 then p.assemble = p.assemble - 1 end
            for w, f in pairs(p.qcd) do if f > 0 then p.qcd[w] = f - 1 end end
            K.s.Q.cd = (T.level() >= AP.Q_LEVEL) and (p.qcd[p.main] or 0) or 0
            if p.chak > 0 then
                p.chakLeft = p.chakLeft - 1
                if p.chakLeft <= 0 then p.chak = 0; T.play("sfx_Aphelios_ApheliosCrescendumOrbitManager_OnBuffDeactivate", 0.4) end
            end
            for h, m in pairs(p.marks) do
                if T.frame() >= m.till or not m.e:Exists() then T.vfxStop(m.fx); p.marks[h] = nil end
            end
            for h, g in pairs(p.grav) do
                if T.frame() >= g.till or not g.e:Exists() then T.vfxStop(g.fx); p.grav[h] = nil
                elseif T.frame() == g.high and T.validTarget(g.e) then T.slow(g.e, AP.GRAV_LOW, (g.till - T.frame()) / 30) end
            end
            if p.onsl then AP.onslaughtTick(T, player) end
            if p.dusk then
                local d = p.dusk
                d.left = d.left - 1
                if d.left <= 0 then
                    p.dusk = nil
                    T.play("sfx_Aphelios_ApheliosInfernumLineAttack_OnCast", 0.7)
                    for _, e in ipairs(d.list) do if T.validTarget(e) then AP.abilityShot(T, d.ctx, d.off, e, 1) end end
                end
            end
            if p.vigil then
                local v = p.vigil
                v.left = v.left - 1
                if v.left <= 0 then p.vigil = nil; AP.vigilShots(T, v) end
            end
            AP.sentryTick(T, player)
        end,
        locomotion = function(T, moving)
            local K = T.state()
            if not K or not K.p.main then return end
            local l = AP.L[K.p.main]
            if moving then return "aphelios_" .. l .. (l == "e" and "_run1" or "_run_fast"), AP.RUN end
            return "aphelios_" .. l .. "_idle1", AP.RUN
        end,
        newRoom = function(T)
            local p = AP.p(T)
            p.marks, p.grav, p.sentries, p.onsl, p.dusk, p.vigil = {}, {}, {}, nil, nil, nil
        end,
    },
}) D = kit.def
