-- Jayce. Numbers from ../reference/league/jayce (scripts/champ_info.py jayce), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local JA = {}
JA.CANNON_RANGE = 125 + 375          -- melee 125 plus RangedFormRangeIncrease
JA.Q_LEAP = 0.5                      -- the wiki: To the Skies! is a 0.5 s leap
JA.Q_RADIUS = 300                    -- the wiki: it lands in a 300 circle
JA.W_RADIUS = 285                    -- Lightning Field's castRange (the wiki: its 285 radius)
JA.W_TICK = 0.5                      -- its damage comes in 8 pulses over the 4 s (the wiki: per second)
JA.QC_RANGE, JA.QC_SPEED, JA.QC_RADIUS = 1050, 1450, 175            -- Shock Blast (the wiki; JayceShockBlastMis speed)
JA.QG_RANGE, JA.QG_SPEED, JA.QG_RADIUS = 1600, 2350, 250            -- through the gate (JayceShockBlastWallMis speed)
JA.QC_WIDTH = 70                     -- the missiles' mLineWidth
JA.E_RANGE = 650                     -- the wiki: Acceleration Gate's cast range
JA.RES_TIME = 1e6                    -- Transform's armor and magic resist last while he holds the hammer

function JA.p(T) return T.state() and T.state().p or {} end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end
function JA.cannon(T) return JA.p(T).cannon == true end

-- the hammer's spells, kept while he holds the cannon; the cannon's from JayceShockBlast / JayceHyperCharge /
-- JayceAccelerationGate / JayceStanceGtH
local HAMMER = {}
local CANNON = {
    Q = { name = "Shock Blast", spell = "JayceShockBlast", cast = 0.2143, kind = "line", anim = "jayce_ranged_spell1",
          range = JA.QC_RANGE, width = JA.QC_WIDTH, cd = 8, cost = { 55, 60, 65, 70, 75, 80 },
          dv = { BaseDamage = { 39, 80, 121, 162, 203, 244, 285 }, ADRatio = 1.3, EmpowerMultiplier = 1.4 },
          calc = {
              Damage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() end,
              EmpoweredDamage = function(T, v, c) return (v("BaseDamage") + v("ADRatio") * T.bonusAd()) * v("EmpowerMultiplier") end,
          },
          tip = "League's tooltip text (taken out of the history)" },
    W = { name = "Hyper Charge", spell = "JayceHyperCharge", cast = 0, kind = "self", anim = "jayce_ranged_spell2_attack1",
          cd = { 14.6, 13, 11.4, 9.8, 8.2, 6.6, 5 }, cost = 40,
          dv = { DamagePerc = { 0.62, 0.7, 0.78, 0.86, 0.94, 1.02, 1.1 }, NumAttacks = 3, Duration = 3.6, PercentIncreasedAS = 3.6 },
          calc = { ActualDamage = function(T, v, c) return v("DamagePerc") * T.totalAd() end },
          tip = "League's tooltip text (taken out of the history)" },
    E = { name = "Acceleration Gate", spell = "JayceAccelerationGate", cast = 0.25, kind = "circle", anim = "jayce_ranged_spell3",
          range = JA.E_RANGE, radius = 100, cd = 16, cost = 50,
          dv = { MovementSpeed = { 0.3, 0.35, 0.4, 0.45, 0.5, 0.55, 0.6 }, Duration = 4, ShockBlastAmp = 0.4, HasteDuration = 3, GateWidth = 750 },
          tip = "League's tooltip text (taken out of the history)" },
    R = { name = "Mercury Hammer", spell = "JayceStanceGtH",
          tip = "League's tooltip text (taken out of the history)" },
}
local FIELDS = { "name", "spell", "cast", "kind", "anim", "range", "radius", "width", "cd", "cost", "tip" }

-- Mercury Cannon / Mercury Hammer: swaps the four spells (their cooldowns kept per weapon), his range, his clips
function JA.setForm(T, cannon)
    local p = JA.p(T)
    local st = T.state().s
    for _, k in ipairs({ "Q", "W", "E", "R" }) do
        local sp = D[k]
        if not HAMMER[k] then
            HAMMER[k] = {}
            for _, f in ipairs(FIELDS) do HAMMER[k][f] = sp[f] end
        end
        if k ~= "R" then p.cds[p.cannon and "c" or "h"][k] = st[k].cd end
        local src = cannon and CANNON[k] or HAMMER[k]
        for _, f in ipairs(FIELDS) do if src[f] ~= nil or k ~= "R" then sp[f] = src[f] end end
        if cannon then
            local s = src
            sp.tip = function(T, rank, fmtF)
                if k == "R" then return T.tipText({ tip = s.tip, dv = D.R.dv, calc = D.R.calc }, math.max(1, rank), fmtF) end
                return T.tipText({ tip = s.tip, dv = s.dv, calc = s.calc }, rank, fmtF)
            end
        end
        if k ~= "R" then st[k].cd = p.cds[cannon and "c" or "h"][k] or 0 end
    end
    p.cannon = cannon
    T.recache()
end
function JA.restoreHammer()
    for k, src in pairs(HAMMER) do
        for _, f in ipairs(FIELDS) do D[k][f] = src[f] end
    end
end

-- Hextech Capacitor and the transform's own bonus: every swap gives 30 move speed for 0.75 s; to the cannon his
-- next attack is charged (its armor/magic resist shred is skipped: Isaac's monsters have none), to the hammer he
-- gains armor and magic resist while he holds it and his next attack adds Damage magic
function JA.swap(T, ctx)
    local p, player = JA.p(T), ctx.player
    local cannon = not p.cannon
    JA.setForm(T, cannon)
    local pv = D.passive.dv
    T.buff("capacitor", { ms = pv.FlatMovementSpeed / D.base.ms, seconds = pv.MovementSpeedDuration })
    T.vfx(cannon and "Jayce_Stance_Range" or "Jayce_Stance_Melee", { model = true })
    T.vfx(cannon and "Jayce_Model_Swap2" or "Jayce_Model_Swap", { model = true })
    T.playAction(cannon and "jayce_ranged_passive" or "jayce_melee_passive", 1, nil, true)
    T.vo(cannon and "vo_Jayce_JayceStanceHtG_cast3D" or "vo_Jayce_JayceStanceGtH_cast3D", 0.3)
    if cannon then T.endBuff("hammerRes") end   -- JA.resTick gives them back with the hammer
    T.vfxStop(p.readyFx)
    p.charged = cannon and "cannon" or "hammer"
    p.readyFx = T.vfx(cannon and "Jayce_PassiveReadyRange" or "Jayce_PassiveReadyMelee", { model = true, track = 30 })
    if cannon and p.hyper then JA.endHyper(T) end
end

function JA.resTick(T)
    if JA.cannon(T) then return end
    local res = T.calc(D.R, "Resists", 1)
    local b = T.state().buffs.hammerRes
    if b then b.armor, b.mr, b.left = res, res, b.total
    else T.buff("hammerRes", { armor = res, mr = res, seconds = JA.RES_TIME }) end
end

-- To the Skies!: a leap at an enemy; landing hits everything within 300 and slows it
function JA.leap(T, ctx)
    local player, t, sp = ctx.player, ctx.target, ctx.sp
    if not alive(t) then return end
    local dist = (t.Position - player.Position):Length() / T.lu(1)
    T.vo("vo_Jayce_JayceToTheSkies_cast3D", 0.3)
    T.dash(ctx, t.Position, math.max(600, dist / JA.Q_LEAP), { target = t, onEnd = function()
        local at = player.Position
        T.vfx("Jayce_Q_jump_land", { pos = at })
        T.play("sfx_Jayce_JayceToTheSkies_hit", 0.7)
        for _, e in ipairs(T.enemiesNear(at, T.lu(JA.Q_RADIUS))) do
            if not e.isGrid and T.validTarget(e) then
                T.hit(ctx, e, 1, { dmg = { calc = "Damage", type = "physical", from = D.Q } })
                T.slow(e, -T.val(D.Q.dv.Slow, ctx.rank), D.Q.dv.SlowDuration)
            end
        end
    end })
end

-- Lightning Field: an aura of Damage magic over 4 s around him
function JA.field(T, ctx)
    local p = JA.p(T)
    T.vfxStop(p.field and p.field.fx)
    p.field = { left = T.frames(D.W.dv.Duration), next = 0, ctx = ctx,
                fx = T.vfx("Jayce_StaticStorm_aura", { model = true, track = D.W.dv.Duration }) }
    T.play("sfx_Jayce_JayceStaticField_OnBuffActivate", 0.6)
end
function JA.fieldTick(T, player)
    local p = JA.p(T)
    local f = p.field
    if not f then return end
    f.left, f.next = f.left - 1, f.next - 1
    if f.next <= 0 then
        f.next = T.frames(JA.W_TICK)
        local per = T.calc(D.W, "Damage", f.ctx.rank) * JA.W_TICK / D.W.dv.Duration
        for _, e in ipairs(T.enemiesNear(player.Position, T.lu(JA.W_RADIUS))) do
            if not e.isGrid and T.validTarget(e) then
                T.damage(player, e, per, "magic")
                T.vfx("Jayce_StaticStorm_Hit", { follow = e, height = T.midHeight(e) })
            end
        end
    end
    if f.left <= 0 then
        p.field = nil
        T.play("sfx_Jayce_JayceStaticField_OnBuffDeactivate", 0.5)
    end
end

-- Thundering Blow: FlatDamage plus PercHPDamage of its max health (MonsterCap on monsters), knocked back 600
function JA.blow(T, ctx)
    local player, t, sp = ctx.player, ctx.target, ctx.sp
    if not alive(t) then return end
    T.vo("vo_Jayce_JayceThunderingBlow_cast3D", 0.3)
    T.damage(player, t, T.calc(sp, "FlatDamage", ctx.rank), "magic")
    T.maxHpDamage(player, t, T.val(sp.dv.PercHPDamage, ctx.rank), "magic", T.val(sp.dv.MonsterCap, ctx.rank))
    T.knockback(t, player.Position, sp.dv.KnockbackDistance)
    T.vfx("Jayce_ThunderingBlow_Hit", { follow = t, height = T.midHeight(t) })
    T.play("sfx_Jayce_JayceThunderingBlow_OnHit", 0.7)
end

-- Shock Blast: an orb that bursts on the first enemy or at the end of its flight; fired across an Acceleration Gate
-- it flies farther and faster, bursts wider and hits 40% harder
function JA.throughGate(T, from, dir)
    local g = JA.p(T).gate
    if not g then return false end
    local a = (from - g.pos):Dot(g.n)
    local along = dir:Dot(g.n)
    if math.abs(along) < 0.01 or a * along >= 0 then return false end   -- moving away from the gate, or along it
    local tHit = -a / along
    if tHit > T.lu(JA.QC_RANGE) then return false end
    local cross = from + dir * tHit
    return math.abs((cross - g.pos):Dot(g.side)) <= T.lu(CANNON.E.dv.GateWidth / 2)
end
function JA.blast(T, ctx)
    local player = ctx.player
    local charged = JA.throughGate(T, player.Position, ctx.dir)
    local radius = charged and JA.QG_RADIUS or JA.QC_RADIUS
    local mult = charged and CANNON.Q.dv.EmpowerMultiplier or 1
    T.vo("vo_Jayce_JayceShockBlast_cast3D", 0.3)
    T.play(charged and "sfx_Jayce_JayceShockBlastWallMis_OnMissileLaunch" or "sfx_Jayce_JayceShockBlastMis_OnMissileLaunch", 0.7)
    local function burst(at)
        T.vfx(charged and "Jayce_Q_range_xp_gate" or "Jayce_Q_range_xp", { pos = at })
        T.play(charged and "sfx_Jayce_JayceShockBlastWallMis_hit" or "sfx_Jayce_JayceShockBlastMis_hit", 0.7)
        local dmg = T.calc(CANNON.Q, "Damage", ctx.rank) * mult
        for _, e in ipairs(T.enemiesNear(at, T.lu(radius))) do
            if not e.isGrid and T.validTarget(e) then T.damage(player, e, dmg, "physical") end
        end
    end
    local m = T.launch(ctx, { dir = ctx.dir, range = charged and JA.QG_RANGE or JA.QC_RANGE, speed = charged and JA.QG_SPEED or JA.QC_SPEED,
        width = JA.QC_WIDTH, height = 70, vfx = charged and "Jayce_OrbLightningCharged" or "Jayce_OrbLightning",
        onArrive = function(T, c, e) burst(e.Position) end })
    m.onEnd = function(T, c, at) burst(at) end
end

-- Hyper Charge: an attack reset, then his next 3 attacks within 3.6 s at +360% attack speed deal DamagePerc of AD
function JA.hyperCharge(T, ctx)
    local p = JA.p(T)
    local dv = CANNON.W.dv
    JA.endHyper(T)
    p.hyper = { left = dv.NumAttacks, rank = ctx.rank }
    T.buff("hyper", { as = dv.PercentIncreasedAS, seconds = dv.Duration, onEnd = function() JA.endHyper(T) end })
    p.hyperFx = T.vfx("Jayce_W_Attk1_Hex_Buff_01", { model = true, track = dv.Duration })
    T.play("sfx_Jayce_JayceHyperCharge_OnBuffActivate", 0.6)
    T.resetAttack()
end
function JA.endHyper(T)
    local p = JA.p(T)
    if not p.hyper then return end
    p.hyper = nil
    T.vfxStop(p.hyperFx)
    if T.hasBuff("hyper") then local K = T.state(); K.buffs.hyper = nil; T.recache() end
    T.play("sfx_Jayce_JayceHyperCharge_OnBuffDeactivate", 0.5)
end

-- Acceleration Gate: a 750-wide gate across his aim for 4 s; crossing it gives MovementSpeed decaying over 3 s
function JA.gate(T, ctx)
    local p, player = JA.p(T), ctx.player
    local at = T.room():GetClampedPosition(T.clamp(player.Position, ctx.point or ctx.aim or player.Position, JA.E_RANGE), 10)
    local n = ctx.dir
    JA.gateEnd(T)
    p.gate = { pos = at, n = n, side = Vector(-n.Y, n.X), left = T.frames(CANNON.E.dv.Duration), rank = ctx.rank,
               last = (player.Position - at):Dot(n),
               fx = T.vfx("Jayce_accel_gate_start", { pos = at, dir = n, track = CANNON.E.dv.Duration }) }
    T.play("sfx_Jayce_JayceAcceleratorBeam_buffactivate_loop", 0.4)
end
function JA.gateEnd(T)
    local p = JA.p(T)
    local g = p.gate
    if not g then return end
    p.gate = nil
    T.vfxStop(g.fx)
    T.vfx("Jayce_accel_gate_end", { pos = g.pos, dir = g.n })
    T.play("sfx_Jayce_JayceAcceleratorBeam_buffdeactivate", 0.4)
end
function JA.gateTick(T, player)
    local g = JA.p(T).gate
    if not g then return end
    g.left = g.left - 1
    local s = (player.Position - g.pos):Dot(g.n)
    if s * g.last < 0 and math.abs((player.Position - g.pos):Dot(g.side)) <= T.lu(CANNON.E.dv.GateWidth / 2) then
        local dv = CANNON.E.dv
        T.buff("gate", { ms = T.val(dv.MovementSpeed, g.rank), seconds = dv.HasteDuration, decay = true })
        T.vfx("Jayce_Wall_Accel_Buf", { model = true, track = dv.HasteDuration })
        T.play("sfx_Jayce_JayceAcceleratorChampionBuff_OnBuffActivate", 0.6)
    end
    if s ~= 0 then g.last = s end
    if g.left <= 0 then JA.gateEnd(T) end
end

local kit = T.define("jayce", {
    base = { hp = 590, hpLvl = 109, regen = 6, regenLvl = 0.6, ad = 59, adLvl = 4.25, armor = 22, armorLvl = 5, mr = 30, mrLvl = 1.3, ms = 335, range = 125, as = 0.658, asLvl = 0.03, windupOffset = -0.205 },
    mana = { 375, 45, 1.2, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "jayce_melee_idle1", run = "jayce_melee_run1", death = "jayce_death", runSpeed = 434.1,   -- the run clip's own speed (feet) x skin scale
        len = {
            jayce_channel = 1.7, jayce_channel_wndup = 1.7, jayce_dance_loop = 4.13, jayce_dance_loop_melee = 4.13,
            jayce_dance_windup = 0.67, jayce_dance_windup_ranged = 0.67, jayce_death = 4, jayce_joke = 5.23,
            jayce_joke_melee = 5.23, jayce_laugh = 5.57, jayce_laugh_melee = 5.57, jayce_melee_attack1 = 1.53,
            jayce_melee_attack2 = 1.53, jayce_melee_attack3 = 1.53, jayce_melee_idle1 = 2.77, jayce_melee_idle2 = 5,
            jayce_melee_idle3 = 6.23, jayce_melee_passive = 0.37, jayce_melee_run1 = 1.03, jayce_melee_run2 = 1.03,
            jayce_melee_spell1 = 1.53, jayce_melee_spell3 = 1.83, jayce_ranged_attack1 = 1.53, jayce_ranged_attack2 = 1.53,
            jayce_ranged_idle1 = 3.03, jayce_ranged_idle2 = 4.37, jayce_ranged_idle3 = 4.93, jayce_ranged_passive = 0.37,
            jayce_ranged_run1 = 1.03, jayce_ranged_run2 = 1.03, jayce_ranged_spell1 = 1.53, jayce_ranged_spell2_attack1 = 1.53,
            jayce_ranged_spell2_attack2 = 1.53, jayce_ranged_spell3 = 1.03, jayce_recall_loop = 2.8, jayce_recall_loop_ranged = 2.8,
            jayce_recall_windup = 3.8, jayce_recall_windup_ranged = 3.8, jayce_taunt = 7.07, jayce_taunt_melee = 7.07,
        },
        impact = { jayce_melee_attack1 = 9, jayce_melee_attack2 = 9, jayce_melee_attack3 = 10, jayce_ranged_attack1 = 3.6,
                   jayce_ranged_attack2 = 3.6, jayce_ranged_spell2_attack1 = 4.56, jayce_ranged_spell2_attack2 = 4.56 },   -- castFrame
    },
    attack = {
        anims = { "jayce_melee_attack1", "jayce_melee_attack2" }, crit = "jayce_melee_attack3",
        snd = { "sfx_Jayce_JayceBasicAttack", "sfx_Jayce_JayceBasicAttack2" },
        missile = { vfx = "Jayce_Range_Basic_Mis", speed = 2000 },   -- the cannon's (hooks.ranged: only with it)
        hit = "Jayce_BA_1", critHit = "Jayce_CA_1",
    },
    greet = "vo_Jayce_Move2DStandard",
    killVo = "vo_Jayce_Laugh3DGeneral",
    passive = {
        name = "Hextech Capacitor",
        dv = { FlatMovementSpeed = 30, MovementSpeedDuration = 0.75 },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- To the Skies! (hammer) / Shock Blast (cannon): JA.leap, JA.blast
    Q = {
        name = "To the Skies!", spell = "JayceToTheSkies",
        kind = "target",
        cd = { 18, 16, 14, 12, 10, 8, 6 }, cost = 40, cast = 0.125, anim = "jayce_melee_spell1", range = 600, radius = JA.Q_RADIUS,
        snd = { hit = false },   -- the cast sounds come from the spell names
        dv = { BaseDamage = { 10, 60, 110, 160, 210, 260, 310 }, Slow = { -0.3, -0.35, -0.4, -0.45, -0.5, -0.55, -0.6 }, SlowDuration = 2, MonsterBonusDamage = 10 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 1.35 * T.bonusAd() end,
        },
        fire = function(T, ctx) if JA.cannon(T) then JA.blast(T, ctx) else JA.leap(T, ctx) end end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Lightning Field (hammer) / Hyper Charge (cannon): JA.field, JA.hyperCharge
    W = {
        name = "Lightning Field", spell = "JayceStaticField",
        kind = "self",
        cd = 10, cost = 40, cast = 0, radius = JA.W_RADIUS,
        snd = { hit = false },
        dv = { ManaGain = { 13, 15, 17, 19, 21, 23, 25 }, BaseDamage = { 80, 140, 200, 260, 320, 380, 440 }, Duration = 4 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 1 * T.ap() end,
        },
        fire = function(T, ctx) if JA.cannon(T) then JA.hyperCharge(T, ctx) else JA.field(T, ctx) end end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Thundering Blow (hammer) / Acceleration Gate (cannon): JA.blow, JA.gate
    E = {
        name = "Thundering Blow", spell = "JayceThunderingBlow",
        kind = "target",
        cd = { 20, 20, 18, 16, 14, 12, 10 }, cost = 55, cast = 0.25, anim = "jayce_melee_spell3", range = 240,
        snd = { hit = false },
        dv = { MonsterCap = { 100, 200, 300, 400, 500, 600, 700 }, PercHPDamage = { 0.052, 0.08, 0.108, 0.136, 0.164, 0.192, 0.22 }, KnockbackDistance = 600, KnockbackDuration = 0.35 },
        calc = {
            FlatDamage = function(T, v, c) return 1 * T.bonusAd() end,
        },
        fire = function(T, ctx) if JA.cannon(T) then JA.gate(T, ctx) else JA.blow(T, ctx) end end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Mercury Cannon / Mercury Hammer: the swap (JA.swap)
    R = {
        name = "Mercury Cannon", spell = "JayceStanceHtG",
        kind = "self",
        cd = 6, cast = 0,
        snd = { hit = false },
        dv = { RangedFormRangeIncrease = 375, ShredDuration = 5, ADRatio = 0.3 },
        calc = {
            RangedFormShred = function(T, v, c) return T.breakpoints(0.2, 0, { { 6, 0, 0.05 }, { 11, 0, 0.05 }, { 16, 0, 0.05 } }) end,
            Damage = function(T, v, c) return T.breakpoints(25, 0, { { 6, 0, 35 }, { 11, 0, 35 }, { 16, 0, 35 } }) + v("ADRatio") * T.bonusAd() end,
            Resists = function(T, v, c) return T.breakpoints(5, 0, { { 6, 0, 7 }, { 11, 0, 7 }, { 16, 0, 7 } }) + 0.075 * T.bonusAd() end,
        },
        pct = { RangedFormShred = true },
        fire = function(T, ctx) JA.swap(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    ranks = { max = 6, maxR = 1, freeR = true },   -- League: Transform from level 1 (it grows with his level); Q/W/E go to 6
    hooks = {
        reset = function(T, K)
            K.p = { cds = { h = {}, c = {} }, cannon = false }
            JA.restoreHammer()   -- a new run starts with the hammer
        end,
        ranged = function(T) return JA.cannon(T) end,
        range = function(T, player, r) if JA.cannon(T) then return JA.CANNON_RANGE end end,
        icon = function(T, k) if JA.cannon(T) then return "icon_c" .. k:lower() end end,
        locomotion = function(T, moving)
            if JA.cannon(T) then return moving and "jayce_ranged_run1" or "jayce_ranged_idle1", D.anims.runSpeed end
            return moving and "jayce_melee_run1" or "jayce_melee_idle1", D.anims.runSpeed
        end,
        attackAnim = function(T, n, player, t)
            local p = JA.p(T)
            if not p.cannon then
                if p.charged == "hammer" then return "jayce_melee_attack3", "sfx_Jayce_JaycePassiveMeleeAttack" end
                return
            end
            if p.hyper then
                return n % 2 == 0 and "jayce_ranged_spell2_attack1" or "jayce_ranged_spell2_attack2", "sfx_Jayce_JayceHyperChargeRangedAttack"
            end
            if p.charged == "cannon" then return "jayce_ranged_attack2", "sfx_Jayce_JaycePassiveRangedAttack" end
            return n % 2 == 0 and "jayce_ranged_attack1" or "jayce_ranged_attack2", n % 2 == 0 and "sfx_Jayce_JayceRangedAttack" or "sfx_Jayce_JayceRangedAttack2"
        end,
        autoHitVfx = function(T, crit)
            local p = JA.p(T)
            if p.lastHit then local k = p.lastHit; p.lastHit = nil; return k end
            if p.cannon then return crit and "{c3ab2be3}" or "{1eca46a9}" end
        end,
        dealing = function(T, e, dmg, kind, isAuto)
            local p = JA.p(T)
            if isAuto and p.hyper and p.cannon then return dmg * T.val(CANNON.W.dv.DamagePerc, p.hyper.rank) end
        end,
        onAutoHit = function(T, player, t)
            local p = JA.p(T)
            if t.isGrid then return end
            if not p.cannon then
                local K = T.state()
                if T.rank("W") > 0 and K.mana then K.mana = math.min(T.maxMana(), K.mana + T.val(D.W.dv.ManaGain, T.rank("W"))) end
            end
            if p.charged then
                if p.charged == "hammer" then
                    T.damage(player, t, T.calc(D.R, "Damage", 1), "magic")
                    p.lastHit = "Jayce_P_charged_hit"
                else
                    p.lastHit = "Jayce_P_charged_hit_ranged"
                    T.vfx("Jayce_P_Debuff_Armor_MR_Shred", { follow = t, height = T.midHeight(t), track = D.R.dv.ShredDuration })
                end
                p.charged = nil
                T.vfxStop(p.readyFx)
            elseif p.hyper and p.cannon then
                p.lastHit = "Jayce_BA_2"
            end
            if p.hyper and p.cannon then
                p.hyper.left = p.hyper.left - 1
                if p.hyper.left <= 0 then JA.endHyper(T) end
            end
        end,
        tick = function(T, player)
            JA.resTick(T)
            JA.fieldTick(T, player)
            JA.gateTick(T, player)
        end,
        newRoom = function(T, player)
            local p = JA.p(T)
            if p.field then T.vfxStop(p.field.fx); p.field = nil end
            JA.gateEnd(T)
        end,
    },
}) D = kit.def
