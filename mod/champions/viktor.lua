-- Viktor. Numbers from ../reference/league/viktor (scripts/champ_info.py viktor), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...


local D

local VK = {}
VK.Q_SPEED = 2000                                       -- ViktorQ missile
VK.Q_WINDOW = 4                                         -- Discharge: the next attack within 4 s (tooltip)
VK.W_ARM, VK.W_FIELD, VK.W_RADIUS = 0.75, 4.5, 340      -- wiki and tooltip: the bin's Size 275 / 4 s / 6 stacks are stale
VK.W_TICK, VK.W_STACKS = 0.25, 5                        -- a Heavy Gravity stack every 0.25 s; the 5th stuns (1.25 s)
VK.E_START, VK.E_SPEED, VK.E_W = 550, 1050, 90          -- start point within 550; ViktorEMissile 1050
VK.E_SHOCK_SPEED = 1500                                 -- ViktorEMissile2: the aftershock
VK.MAG_SLOW, VK.MAG_FOR = 0.2, 1                        -- Magnetize: other abilities slow 20% for 1 s
VK.FRAG_KILL, VK.FRAG_CHAMP, VK.FRAG_NEED = 1, 20, 100  -- ViktorPassive: MinionStacks / ChampionStacks / breakpoint

-- Glorious Evolution: an augment waits for the next ability he casts that has none (R only after Q, W and E)
function VK.augment(T, key)
    local p = T.state().p
    if p.banked <= 0 or p.aug[key] or key == "passive" then return end
    if key == "R" and not (p.aug.Q and p.aug.W and p.aug.E) then return end
    p.banked, p.aug[key] = p.banked - 1, true
    T.vfx(key == "R" and "Viktor_Augment_R" or "Viktor_Augment", { model = true })
    T.play("sfx_Viktor_ViktorPassive_buffactivate_self", 0.9)
end

function VK.frags(T, n)
    local p = T.state().p
    if p.aug.Q and p.aug.W and p.aug.E and p.aug.R then return end
    p.frags = p.frags + n
    while p.frags >= VK.FRAG_NEED do
        p.frags = p.frags - VK.FRAG_NEED
        p.banked = p.banked + 1
        T.play("sfx_Viktor_ViktorPassive_buffactivate_other", 0.7)
    end
end

-- Hextech Ray's aftershock: the beam's path blows up a second later
function VK.aftershock(T, ctx, from, dir, len)
    local sp = D.E
    local spec = { dmg = { calc = "AftershockDamage", type = "magic" }, vfx = { hit = "Viktor_E_Aug_Mis2_child" } }
    local c = { key = "E", sp = sp, rank = ctx.rank, player = ctx.player, dir = dir, hits = {} }
    T.play("sfx_Viktor_ViktorEAugMissile_missilelaunch_claw_aug", 0.8)
    T.launch(c, { from = from, dir = dir, range = len, speed = VK.E_SHOCK_SPEED, width = VK.E_W, pierce = true,
                  vfx = "Viktor_E_Aug_Mis2", spec = spec })
end

-- Gravity Field
function VK.tickFields(T)
    local p, sp = T.state().p, D.W
    for i = #p.fields, 1, -1 do
        local f = p.fields[i]
        if f.arm > 0 then f.arm = f.arm - 1
            if f.arm == 0 then T.play("sfx_Viktor_ViktorW_buffactivate", 0.7) end
        else
            f.left, f.tickT = f.left - 1, f.tickT - 1
            if f.tickT <= 0 then
                f.tickT = T.frames(VK.W_TICK)
                local slow = -T.val(sp.dv.SlowPotency, f.rank) / 100
                for _, e in ipairs(T.enemiesNear(f.pos, T.lu(VK.W_RADIUS))) do
                    if not e.isGrid and T.validTarget(e) then
                        local h = GetPtrHash(e)
                        T.slow(e, slow, sp.dv.SlowDuration, { 0.7, 0.5, 0.9 })
                        if not f.stunned[h] then
                            f.stacks[h] = (f.stacks[h] or 0) + 1
                            if f.stacks[h] == 1 then T.play("sfx_Viktor_ViktorWDebuffSlow_buffactivate", 0.4) end
                            if f.stacks[h] >= VK.W_STACKS then
                                f.stunned[h] = true
                                T.stun(e, sp.dv.StunDuration)
                                T.vfx("Viktor_W_Stun", { follow = e, height = T.midHeight(e), track = sp.dv.StunDuration })
                                T.play("sfx_Viktor_ViktorW_OnHitLocation", 0.7)
                                T.vo("vo_Viktor_Spell3DWStun", 0.5)
                            end
                        end
                    end
                end
            end
            if f.left <= 0 then
                T.vfxStop(f.fx)
                T.play("sfx_Viktor_ViktorW_buffdeactivate", 0.6)
                table.remove(p.fields, i)
            end
        end
    end
end

-- Arcane Storm: strikes once a second, drifts after the enemy it first hit (or where he guides it)
function VK.stormSpeed(T, player, s)
    local sp = D.R
    local d = s.pos:Distance(player.Position) / T.lu(1)
    local k = math.max(0, math.min(1, (d - sp.dv.MinDistance) / (sp.dv.MaxDistance - sp.dv.MinDistance)))
    local v = sp.dv.MaxStormSpeed - (sp.dv.MaxStormSpeed - sp.dv.MinStormSpeed) * k
    if T.state().p.aug.R then v = v * (1 + sp.dv.AugmentBoost) end
    return v
end

function VK.radius(s) return D.R.dv.StormRadius * (1 + D.R.dv.EnhancedSizeMult * s.grow) end

function VK.strike(T, player, s, first)
    local sp = D.R
    local c = s.ctx
    c.hits = {}
    local spec = first and sp or VK.rTick
    for _, e in ipairs(T.enemiesNear(s.pos, T.lu(VK.radius(s)))) do
        if not e.isGrid then
            T.hit(c, e, 1, spec)
            if T.validTarget(e) then s.marked[GetPtrHash(e)] = true end
            if first and not s.follow and T.validTarget(e) then s.follow = e end
        end
    end
    T.play(first and "sfx_Viktor_ViktorR_hit_initial" or "sfx_Viktor_ViktorR_OnHitLocation", 0.7)
end

function VK.tickStorm(T, player)
    local p = T.state().p
    local s = p.storm
    if not s then return end
    local sp = D.R
    s.left = s.left - 1
    -- where it goes: where he guided it, else after its enemy
    local goal = s.dest
    if not goal and s.follow then
        if T.validTarget(s.follow) then goal = s.follow.Position else s.follow = nil end
    end
    if goal then
        local d = goal - s.pos
        local step = T.lu(VK.stormSpeed(T, player, s)) / T.FPS
        if d:Length() <= step then s.pos = goal; s.dest = nil else s.pos = s.pos + d:Normalized() * step end
    end
    for _, f in ipairs(s.fx) do T.moveVfx(f, s.pos) end
    s.tickT = s.tickT - 1
    if s.tickT == T.frames(0.25) then T.vfx("Viktor_R_Pulse_Warning", { pos = s.pos }) end
    if s.tickT <= 0 and s.ticks < sp.dv.MaxTicks + s.extra then
        s.tickT, s.ticks = T.frames(sp.dv.TickCadence), s.ticks + 1
        VK.strike(T, player, s, false)
    end
    if s.left <= 0 then VK.endStorm(T) end
end

function VK.endStorm(T)
    local p = T.state().p
    local s = p.storm
    if not s then return end
    for _, f in ipairs(s.fx) do T.vfxStop(f) end
    T.play("sfx_Viktor_ViktorRTimer_OnBuffDeactivate", 0.6)
    p.storm = nil
    T.state().s.R.recast = nil
end
VK.rTick = { dmg = { calc = "SubsequentBurstDamage", type = "magic" }, vfx = { hit = "Viktor_R_tar2" }, snd = { hit = "sfx_Viktor_ViktorR_hit" } }

local kit = T.define("viktor", {
    base = { hp = 600, hpLvl = 105, regen = 8, regenLvl = 0.65, ad = 53, adLvl = 3, armor = 23, armorLvl = 4.4, mr = 30, mrLvl = 1.3, ms = 330, range = 525, as = 0.658, asLvl = 0.0211, windupOffset = -0.12 },
    mana = { 405, 45, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle1", run = "run", death = "death", runSpeed = 264.9,   -- the run clip's own speed (feet) x skin scale
        spawn = "respawn",   -- played in the recall arrival beam
        len = {
            attack1_a = 0.27, attack1_b = 2.43, attack1_torun = 3.07, attack2_a = 0.27,
            attack2_b = 2.43, attack2_torun = 3.63, attacks_to_idle = 4.87, capetest = 2.03,
            channel = 0.83, channel_wndup = 2.07, crit = 2.7, dance_intro = 1.33,
            dance_loop = 5.23, death = 4.2, evolve = 1.1, evolve_torun = 2.03,
            idle1 = 8.03, idle2 = 3.6, idle3 = 4.57, idlein = 6.53,
            idlein_02 = 3.77, idlein_float = 6.53, joke = 8.77, knockup = 1.03,
            laugh = 3.77, recall = 8.7, respawn = 6.63, run = 8.57,
            run_homeguard = 8.03, run_to_float = 1.87, runfast = 8.57, runfast_in = 1.07,
            spell1 = 0.33, spell1_attack_a = 0.23, spell1_attack_b = 0.3, spell1_attack_toidle = 2.77,
            spell1_attack_torun = 1.63, spell1_to_idle = 2.23, spell1_torun = 1.93, spell2 = 0.37,
            spell2_toidle = 2.07, spell2_torun = 1.9, ["spell3_-135"] = 1.03, ["spell3_-180"] = 1.03,
            ["spell3_-45"] = 1.03, ["spell3_-90"] = 1.03, spell3_0 = 1.03, spell3_135 = 1.03,
            spell3_180 = 1.03, spell3_45 = 1.03, spell3_90 = 1.03, spell4 = 0.5,
            spell4_attack1_a = 0.27, spell4_attack1_b = 2.43, spell4_attack1_to_spell4_run = 1.37, spell4_crit = 2.7,
            spell4_emote = 2.37, spell4_emote_intro = 0.97, spell4_idle = 2.37, spell4_idle_toidle = 6.87,
            spell4_run = 2.37, spell4_run_torun = 2.27, spell4_spell1 = 0.37, spell4_spell1_attack_a = 0.23,
            spell4_spell1_attack_b = 0.3, spell4_spell1_attack_to_spell4_run = 1.93, spell4_spell1_to_spell4_idle = 2.23, spell4_spell1_to_spell4_run = 2.03,
            spell4_spell2 = 0.37, spell4_spell2_to_spell4_run = 1.2, spell4_to_spell4_idle = 3.37, spell4_to_spell4_run = 0.87,
            stunned = 2.03, taunt = 5.57,
        },
        impact = { attack1_a = 8, attack2_a = 8, crit = 10 },   -- castFrame 10; the _a clips are 8 frames long
    },
    attack = {
        anims = { "attack1_a", "attack2_a" }, crit = "crit",
        snd = { "sfx_Viktor_ViktorBasicAttack", "sfx_Viktor_ViktorBasicAttack2" },
        missile = { vfx = "ViktorBasicAttack_mis_BV2", speed = 2300 },
        hit = "ViktorBasicAttack_tar_BV2", critHit = "ViktorBasicAttack_crit_tar_BV2",
    },
    greet = "vo_Viktor_Move2DFirst",
    killVo = "vo_Viktor_Kill3DGeneral",
    -- Glorious Evolution: kills give Hex Fragments (1, or 20 for bosses and champion monsters); every 100 is an
    -- augment, which goes to the next ability he casts that has none. Arcane Storm only after Q, W and E.
    passive = {
        name = "Glorious Evolution",
        dv = { MinionStacks = 1, ChampionStacks = 20, EvolutionStackBreakpoint = 100 },
        text = function(T)
            local p = T.state().p
            if p.aug.Q and p.aug.W and p.aug.E and p.aug.R then return "" end
            return (p.banked > 0 and "+" or "") .. tostring(p.frags)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Siphon Power: a bolt (2000) at an enemy within 600, TotalMissileDamage magic and a ShieldLevelScaling shield for
    -- BuffDuration; his next attack within 4 s adds AttackTotalDMG's bonus as magic damage.
    -- Upgraded: 60% more shield and 30% move speed for 2.5 s.
    Q = {
        name = "Siphon Power", spell = "ViktorQ",
        kind = "target",
        cd = { 9, 9, 8, 7, 6, 5, 5 }, cost = { 45, 50, 55, 60, 65, 70 }, cast = 0.25, anim = "spell1", range = 600, speed = VK.Q_SPEED,
        vfx = { mis = "Viktor_Reverb_mis_BV2", hit = "Viktor_Reverb_tar_BV2" },
        dv = { MissileDamage = { 45, 60, 75, 90, 105, 120, 135 }, AABonusDamage = { -5, 20, 45, 70, 95, 120, 145 }, BuffDuration = 2.5, MissileAPRatio = 0.4, HitAPRatio = 0.5, ShieldAPRatio = 0.2, AugmentShieldBonus = 1.6, AugmentMoveSpeedBonus = 30 },
        calc = {
            TotalMissileDamage = function(T, v, c) return v("MissileDamage") + v("MissileAPRatio") * T.ap() end,
            AttackTotalDMG = function(T, v, c) return v("AABonusDamage") + v("HitAPRatio") * T.ap() + 1 * T.totalAd() end,
            AttackBonus = function(T, v, c) return v("AABonusDamage") + v("HitAPRatio") * T.ap() end,
            ShieldLevelScaling = function(T, v, c) return T.byLevel(30, 130) + v("ShieldAPRatio") * T.ap() end,
            TotalAugmentedShieldValue = function(T, v, c) return (c("ShieldLevelScaling")) * (v("AugmentShieldBonus")) end,
        },
        dmg = { calc = "TotalMissileDamage", type = "magic" },
        snd = { cast = "sfx_Viktor_ViktorQ_OnCast", mis = "sfx_Viktor_ViktorQ_missilelaunch", hit = "sfx_Viktor_ViktorQ_OnHit" },
        fire = function(T, ctx)
            T.launch(ctx, { target = ctx.target, speed = VK.Q_SPEED, vfx = T.state().p.aug.Q and "Viktor_Q_Aug_Mis" or nil })
        end,
        onHit = function(T, ctx, e)
            local sp, r, p = D.Q, ctx.rank, T.state().p
            local aug = p.aug.Q
            local amt = T.calc(sp, aug and "TotalAugmentedShieldValue" or "ShieldLevelScaling", r)
            T.shield(amt, sp.dv.BuffDuration)
            T.vfx("Viktor_Reverb_shield_BV2", { model = true, track = sp.dv.BuffDuration })
            T.play("sfx_Viktor_ViktorQ_buffactivate", 0.6)
            if aug then
                T.buff("Q", { ms = sp.dv.AugmentMoveSpeedBonus / 100, seconds = sp.dv.BuffDuration })
                T.vfx("Viktor_Q2_Haste_Buff", { model = true, track = sp.dv.BuffDuration })
                T.vfx("Viktor_Q_Aug_Hit", { follow = e, height = T.midHeight(e) })
            end
            T.state().empower = { ctx = ctx, spec = sp.discharge, left = T.frames(VK.Q_WINDOW) }
            p.qFx = T.vfx(aug and "Viktor_Q_Aug_Buff" or "Viktor_Catalyst_buf_BV2", { model = true, track = VK.Q_WINDOW })
            T.play("sfx_Viktor_ViktorQBuff_buffactivate", 0.6)
        end,
        discharge = { dmg = { calc = "AttackBonus", type = "magic" }, vfx = { hit = "Viktor_Q_Empowered_BA" },
            onHit = function(T, ctx, t)
                T.vfxStop(T.state().p.qFx)
                T.play("sfx_Viktor_ViktorQBuff_hit", 0.8)
                T.vo("vo_Viktor_ViktorQBuff_cast3D", 0.5)
            end },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Gravity Field: a device at a point within 800. After 0.75 s, for 4.5 s, enemies within 340 are slowed by
    -- SlowPotency% and gain a stack every 0.25 s; the 5th stuns for StunDuration (once each).
    -- Upgraded: his other abilities slow 20% for 1 s.
    W = {
        name = "Gravity Field", spell = "ViktorW",
        kind = "circle",
        cd = { 18, 17, 16, 15, 14, 13, 13 }, cost = 65, cast = 0.25, anim = "spell2", range = 800, radius = VK.W_RADIUS,
        vfx = { cast = "Viktor_W_Cast_Swipe" },
        dv = { SlowPotency = { -30, -33, -36, -39, -42, -45, -48 }, StunDuration = 1.5, FieldDuration = VK.W_FIELD, SlowDuration = 1, AugmentSlow = 20 },
        snd = { cast = "sfx_Viktor_ViktorW_OnCast", mis = false, hit = false },
        vo = "vo_Viktor_ViktorW_cast3D",
        fire = function(T, ctx)
            local p = T.state().p
            local f = { pos = ctx.point, rank = ctx.rank, arm = T.frames(VK.W_ARM), left = T.frames(VK.W_FIELD), tickT = 0,
                        stacks = {}, stunned = {},
                        fx = T.vfx(p.aug.W and "Viktor_W_Aug" or "Viktor_W_AOE_green_child", { pos = ctx.point, track = VK.W_ARM + VK.W_FIELD }) }
            p.fields[#p.fields + 1] = f
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hextech Ray: aim the start (within 550); the ray (1050) runs 700 on, away from him, through everyone:
    -- LaserDamage magic. Upgraded: 1 s later an aftershock runs the same path for AftershockDamage.
    E = {
        name = "Hextech Ray", spell = "ViktorE",
        indicatorFrom = function(T, player, aim) return { T.clamp(player.Position, aim, VK.E_START) } end,
        kind = "line",
        cd = { 12, 12, 11, 10, 9, 8, 8 }, cost = { 60, 70, 80, 90, 100, 100 }, cast = 0, anim = "spell3_0", range = VK.E_START + 700, width = VK.E_W, speed = VK.E_SPEED,
        vfx = { mis = "Viktor_DeathRay_Fix_Mis_BV2", hit = "ViktorEntropicBeam_hit_BV2" },
        dv = { LaserRange = 700, BaseDamageLaser = { 30, 70, 110, 150, 190, 230, 270 }, BaseDamageAftershock = { -10, 20, 50, 80, 110, 140, 170 }, Delay = 1, LaserAPRatio = 0.5, AftershockAPRatio = 0.8 },
        calc = {
            LaserDamage = function(T, v, c) return v("BaseDamageLaser") + v("LaserAPRatio") * T.ap() end,
            AftershockDamage = function(T, v, c) return v("BaseDamageAftershock") + v("AftershockAPRatio") * T.ap() end,
        },
        dmg = { calc = "LaserDamage", type = "magic" },
        snd = { cast = "sfx_Viktor_ViktorE_OnCast", mis = "sfx_Viktor_ViktorEMissile_missilelaunch_claw", hit = "sfx_Viktor_ViktorEMissile_hit" },
        vo = "vo_Viktor_ViktorE_cast3D",
        fire = function(T, ctx)
            local sp, player, p = ctx.sp, ctx.player, T.state().p
            local from = T.clamp(player.Position, ctx.aim, VK.E_START)
            local len = sp.dv.LaserRange
            T.play("sfx_Viktor_ViktorEMissile_missilelaunch_ground", 0.5)
            T.vfx(p.aug.E and "Viktor_E_Beam_Origin_Aug" or "Viktor_E_Beam_Origin", { pos = from, dir = ctx.dir })
            T.launch(ctx, { from = from, range = len, speed = VK.E_SPEED, width = VK.E_W, pierce = true })
            if p.aug.E then
                T.vfx("Viktor_E_Aug_Mis_buildup", { pos = from, dir = ctx.dir, track = sp.dv.Delay })
                T.play("sfx_Viktor_ViktorEAugParticle_missilelaunch", 0.5)
                p.shocks[#p.shocks + 1] = { ctx = ctx, from = from, dir = ctx.dir, len = len, wait = T.frames(sp.dv.Delay) }
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Arcane Storm: a storm (325) at a point within 700: InitialBurstDamage at once, then SubsequentBurstDamage every
    -- second, 6 strikes over 6.5 s. It drifts (200-275, faster near him) after the enemy it first hit; recast R to
    -- send it to the cursor. Upgraded: 25% faster; each enemy it damaged that dies makes it 40% bigger and adds 3 s
    -- (up to 6 times, at most 6.5 s more).
    R = {
        name = "Arcane Storm", spell = "ViktorR",
        kind = "circle",
        cd = { 0, 120, 100, 80, 0, 0, 0 }, cost = 100, cast = 0.25, anim = "spell4", range = 700, radius = 325,
        vfx = { cast = "Viktor_R_Cas_Halo", hit = "Viktor_R_tar2" },
        dv = { InitialBurstBaseDamage = { 100, 100, 175, 250, 325, 400, 475 }, SubsequentBurstBaseDamage = { 25, 65, 105, 145, 185, 225, 265 }, StormDuration = 6.5, TickCadence = 1, MaxTicks = 6, MaxStormSpeed = 275, MinStormSpeed = 200, MinDistance = 300, MaxDistance = 1000, AugmentBoost = 0.25, StormRadius = 325, EnhancedSizeMult = 0.4, MaxGrowths = 6, SubsequentBurstAPRaio = 0.35, InitialBurstAPRatio = 0.6, Tooltip_DurationExtension = 3 },
        calc = {
            InitialBurstDamage = function(T, v, c) return v("InitialBurstBaseDamage") + v("InitialBurstAPRatio") * T.ap() end,
            SubsequentBurstDamage = function(T, v, c) return v("SubsequentBurstBaseDamage") + v("SubsequentBurstAPRaio") * T.ap() end,
        },
        dmg = { calc = "InitialBurstDamage", type = "magic" },
        snd = { cast = "sfx_Viktor_ViktorR_OnCast", mis = false, hit = "sfx_Viktor_ViktorR_hit" },
        vo = "vo_Viktor_ViktorR_cast3D",
        fire = function(T, ctx)
            local sp, p, player = ctx.sp, T.state().p, ctx.player
            VK.endStorm(T)
            local dur = sp.dv.StormDuration
            local s = { ctx = ctx, pos = ctx.point, left = T.frames(dur), tickT = T.frames(sp.dv.TickCadence), ticks = 0,
                        grow = 0, extra = 0, marked = {},
                        fx = { T.vfx("Viktor_R_Droid", { pos = ctx.point, track = 30 }),
                               T.vfx("Viktor_R_AOE_green_child", { pos = ctx.point, track = 30 }),
                               T.vfx("Viktor_R_Electricity_child", { pos = ctx.point, track = 30 }) } }
            p.storm = s
            T.play("sfx_Viktor_ViktorRTimer_buffactivate", 0.6)
            VK.strike(T, player, s, true)
            T.state().s.R.recast = { left = T.frames(dur), text = "R", onExpire = function(T) end }
        end,
        recast = function(T, rc, player, aim)
            local s = T.state().p.storm
            if not s then T.state().s.R.recast = nil; return false end
            s.dest, s.follow = T.room():GetClampedPosition(aim, 10), nil
            T.play("sfx_Viktor_ViktorR_OnCast", 0.5)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "frags", "banked", "aug" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { frags = 0, banked = 0, aug = {}, fields = {}, shocks = {} } end,
        onCast = function(T, ctx) VK.augment(T, ctx.key) end,
        onKill = function(T, player, npc)
            VK.frags(T, T.isChampion(npc) and VK.FRAG_CHAMP or VK.FRAG_KILL)
            local p = T.state().p
            local s = p.storm
            if s and p.aug.R and s.marked[GetPtrHash(npc)] and s.grow < D.R.dv.MaxGrowths then   -- Perfect Storm
                s.grow = s.grow + 1
                local add = math.min(D.R.dv.Tooltip_DurationExtension, D.R.dv.StormDuration - s.extra)
                if add > 0 then
                    s.extra = s.extra + add
                    s.left = s.left + T.frames(add)
                    local rc = T.state().s.R.recast
                    if rc then rc.left = rc.left + T.frames(add) end
                end
                T.play("sfx_Viktor_ViktorRAOE_buffactivate_grow", 0.8)
            end
        end,
        -- Magnetize: with W upgraded, his other abilities' hits slow (not the storm's ticks)
        onSpellHit = function(T, ctx, e)
            local p = T.state().p
            if p.aug.W and ctx.key ~= "W" and not (ctx.key == "R" and p.storm and p.storm.ticks > 0) and not e.isGrid and T.validTarget(e) then
                T.slow(e, VK.MAG_SLOW, VK.MAG_FOR, { 0.7, 0.5, 0.9 })
            end
        end,
        attackAnim = function(T, n, player, t)
            if T.state().empower then return n % 2 == 0 and "spell1_attack_a" or "spell1_attack_b", "sfx_Viktor_ViktorQBuff" end
        end,
        tick = function(T, player)
            local p = T.state().p
            VK.tickFields(T)
            VK.tickStorm(T, player)
            for i = #p.shocks, 1, -1 do
                local s = p.shocks[i]
                s.wait = s.wait - 1
                if s.wait <= 0 then table.remove(p.shocks, i); VK.aftershock(T, s.ctx, s.from, s.dir, s.len) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, f in ipairs(p.fields) do T.vfxStop(f.fx) end
            p.fields, p.shocks = {}, {}
            VK.endStorm(T)
        end,
    },
}) D = kit.def
