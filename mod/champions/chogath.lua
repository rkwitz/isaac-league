-- Cho'Gath. Numbers from ../reference/league/chogath (scripts/champ_info.py chogath), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...
-- TODO calculation parts not translated: BuffCounterByNamedDataValueCalculationPart

local D

local CG = {}
-- Feast's size per stack (wiki: 6/8/10% by rank, capped at 100%); the bins don't carry it
CG.SIZE = { 0.06, 0.08, 0.10 }
function CG.bonusSize()
    local p, r = T.state().p, math.max(1, T.rank("R"))
    return math.min(1, p.stacks * CG.SIZE[math.min(3, r)])
end
-- Vorpal Spikes' missile grows with his size: the bin has seven (VorpalSpikesMissle..7, 170 -> 250 wide); we step
-- through them evenly from no bonus size to the 100% cap (League's own thresholds aren't in the data)
CG.SPIKES = { { "Chogath_E_mis", 170 }, { "Chogath_E_mis2", 185 }, { "Chogath_E_mis3", 190 }, { "Chogath_E_mis4", 205 },
              { "Chogath_E_mis5", 220 }, { "Chogath_E_mis6", 235 }, { "Chogath_E_mis6", 250 } }
function CG.spike(player, t)
    local p, r = T.state().p, T.rank("E")
    local sp = D.E
    local s = CG.SPIKES[math.min(7, 1 + math.floor(CG.bonusSize() * 6 + 0.001))]
    local d = t.Position - player.Position
    local dir = d:Length() > 0.01 and d:Normalized() or Vector(1, 0)
    local ctx = { player = player, sp = sp, rank = r, key = "E", dir = dir, hits = {} }
    T.play("sfx_Chogath_VorpalSpikesMissle_OnMissileLaunch", 0.8)
    T.launch(ctx, { dir = dir, range = sp.dv.SpikeRange, speed = sp.dv.SpikeSpeed, width = s[2], pierce = true, vfx = s[1], height = 30,
        spec = { dmg = { calc = "FlatDamageCalc", type = "magic" }, vfx = { hit = "Chogath_E_tar" }, snd = { hit = "sfx_Chogath_VorpalSpikesMissle_hit" },
            onHit = function(T, c, e)
                if e.isGrid then return end
                local pct = (T.calc(sp, "PercentHealthDamage", r) + sp.dv.FeastStackMultiplier * p.stacks) / 100
                T.maxHpDamage(player, e, pct, "magic", not T.isChampion(e) and T.calc(sp, "ModifiedMonsterCap", r) or nil)
                -- the slow decays over SlowDuration: full, two thirds, one third
                local amt, third = T.calc(sp, "SlowAmountPercentage", r) / 100, sp.dv.SlowDuration / 3
                T.slow(e, amt, third)
                p.later[#p.later + 1] = { left = T.frames(third), f = function() if T.validTarget(e) then T.slow(e, amt * 2 / 3, third) end end }
                p.later[#p.later + 1] = { left = T.frames(third * 2), f = function() if T.validTarget(e) then T.slow(e, amt / 3, third) end end }
            end } })
end
function CG.endSpikes()
    local p = T.state().p
    if p.spikes <= 0 and not p.eFx then return end
    p.spikes, p.spikeLeft = 0, 0
    T.vfxStop(p.eFx); p.eFx = nil
    T.play("sfx_Chogath_VorpalSpikes_OnBuffDeactivate", 0.7)
end
-- Feast's health: a lasting buff of stacks x RHealthPerStack (at his current rank, so a rank-up raises it)
function CG.syncHp()
    local p, r = T.state().p, T.rank("R")
    local hp = r > 0 and p.stacks * T.calc(D.R, "RHealthPerStack", r) or 0
    if hp == p.feastHp then return end
    local gained = hp - (p.feastHp or 0)
    p.feastHp = hp
    T.buff("Feast", { hp = hp, seconds = 1e6 })
    if gained > 0 then T.heal(T.player(), gained) end
end

local kit = T.define("chogath", {
    base = { hp = 644, hpLvl = 94, regen = 9, regenLvl = 0.85, ad = 69, adLvl = 4.2, armor = 38, armorLvl = 4.5, mr = 32, mrLvl = 2.05, ms = 345, range = 125, as = 0.658, asLvl = 0.0144, windupOffset = -0.081 },
    mana = { 270, 60, 1.44, 0.09 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "chogath_idle1", run = "chogath_run", death = "chogath_death", runSpeed = 236.1,   -- the run clip's own speed (feet) x skin scale
        len = {
            chogath_attack1 = 0.87, chogath_attack2 = 0.87, chogath_channel = 1.03, chogath_channel_windup = 1.03,
            chogath_crit = 0.87, chogath_dance = 5.03, chogath_death = 4.2, chogath_idle1 = 2.03,
            chogath_idle2 = 2.03, chogath_laugh = 2.87, chogath_run = 1.03, chogath_spell1 = 1.07,
            chogath_spell2 = 1.37, chogath_spell3 = 1, chogath_spell4 = 0.97, chogath_taunt = 1.87,
        },
        impact = { chogath_attack1 = 14, chogath_attack2 = 14.25, chogath_crit = 14.125 },   -- castFrame
    },
    attack = {
        anims = { "chogath_attack1", "chogath_attack2" }, crit = "chogath_crit",
        snd = { "sfx_Chogath_ChogathBasicAttack", "sfx_Chogath_ChogathBasicAttack2" },
        hit = "Chogath_BA_tar", critHit = "Chogath_BA_Crit_tar",
    },
    greet = "vo_Chogath_Move2DStandard",
    killVo = "vo_Chogath_Laugh3DGeneral",
    passive = {
        name = "Carnivore",
        calc = {
            ChogathCarnivoreHeal = function(T, v, c) return T.breakpoints(18, 2, {  }) end,
            ChogathCarnivoreMana = function(T, v, c) return T.breakpoints(4.72, 0.28, {  }) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Rupture: after 0.625 s (Effect4Amount) the ground at the point erupts in 230: magic damage, a 1 s knock-up,
    -- then a 60% slow for 1.5 s
    Q = {
        name = "Rupture", spell = "Rupture",
        kind = "circle",
        cd = 6, cost = 50, cast = 0.5, anim = "chogath_spell4", range = 950, radius = 230,
        dv = { BaseDamage = { 25, 80, 135, 190, 245, 300, 355 }, SlowAmountPercentage = 60, Effect2Amount = 60, Effect3Amount = 1.5, Effect4Amount = 0.625, Effect5Amount = 1 },
        calc = {
            TotalDamageTooltip = function(T, v, c) return v("BaseDamage") + 1 * T.ap() end,
        },
        dmg = { calc = "TotalDamageTooltip", type = "magic" },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local pos = ctx.point
            local delay = sp.dv.Effect4Amount
            T.vfx("Chogath_Q_Enemy_team", { pos = pos, track = delay })
            T.play("sfx_Chogath_Rupture_cast2", 0.8)
            T.zone(ctx, pos, { radius = sp.radius, delay = delay,
                spec = { dmg = sp.dmg, onHit = function(T, c, e)
                    if e.isGrid then return end
                    local up = T.calc(sp, "Effect5Amount", r)
                    T.knockUp(e, up)
                    T.slow(e, T.calc(sp, "Effect2Amount", r) / 100, up + T.calc(sp, "Effect3Amount", r))
                end },
                onLand = function(T, c, z)
                    T.vfx("Chogath_Q_cas", { pos = pos })
                    T.play("sfx_Chogath_Rupture_OnHitLocation", 0.9)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Feral Scream: a cone (the bin's 28 degree half-angle, 585 long) of magic damage that Silences: a silenced
    -- monster's shots miss
    W = {
        name = "Feral Scream", spell = "FeralScream",
        kind = "cone",
        cd = { 11, 11, 10.5, 10, 9.5, 9, 9 }, cost = { 70, 75, 80, 85, 90, 95 }, cast = 0.5, anim = "chogath_spell1", range = 585, radius = 210, angle = 56,
        vfx = { cast = "Chogath_W_cas" },
        dv = { Effect1Amount = { 80, 80, 130, 180, 230, 280, 280 }, Effect2Amount = { 1.6, 1.6, 1.7, 1.8, 1.9, 2, 2 } },
        calc = {
            TotalDamageTooltip = function(T, v, c) return v("Effect1Amount") + 0.7 * T.ap() end,
        },
        dmg = { calc = "TotalDamageTooltip", type = "magic" },
        snd = { mis = false, hit = "sfx_Chogath_FeralScream_hit" },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            T.vfx("Chogath_W_cas_child", { model = true, dir = ctx.dir })
            local p = T.state().p
            for _, e in ipairs(T.inCone(ctx.player.Position, ctx.dir, sp.range, sp.angle)) do
                T.hit(ctx, e, 1, { dmg = sp.dmg, vfx = { hit = "Chogath_W_tar" }, snd = sp.snd, onHit = function(T, c, x)
                    if x.isGrid then return end
                    local secs = T.calc(sp, "Effect2Amount", r)
                    p.silenced[GetPtrHash(x)] = { e = x, left = T.frames(secs) }
                    T.vfx("Chogath_W_Sound01", { follow = x, height = T.midHeight(x) * 2, track = secs })
                end })
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Vorpal Spikes: his next 3 attacks within 6 s (an attack reset, +50 range) each launch spikes along the attack
    -- (650, 1475 speed, through everything): FlatDamageCalc plus PercentHealthDamage (+0.5% per Feast stack) of max
    -- health as magic (the % part capped at ModifiedMonsterCap on non-champions), and a slow decaying over 1.5 s
    E = {
        name = "Vorpal Spikes", spell = "VorpalSpikes",
        kind = "self",
        cd = { 8, 8, 7, 6, 5, 4, 4 }, cost = 30, anim = "chogath_spell2", radius = 270, width = 170,
        vfx = { cast = "Chogath_E_Cas" },
        dv = { BaseDamage = { 10, 30, 50, 70, 90, 110, 130 }, APRatio = 0.3, PercentHealthDamage = { 2.15, 2.5, 2.85, 3.2, 3.55, 3.9, 4.25 }, FeastStackMultiplier = 0.5, MonsterDamageCap = 200, SlowAmountPercentage = { 25, 30, 35, 40, 45, 50, 55 }, SlowDuration = 1.5, AttackRangeIncrease = 50, MaximumAttacks = 3, BuffDuration = 6, ModifiedMonsterCap = { 50, 80, 110, 140, 170, 200, 230 }, SpikeRange = 650, SpikeSpeed = 1475 },
        calc = {
            FlatDamageCalc = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            MaxHealthPercentCalc = function(T, v, c) return (v("PercentHealthDamage") + v("FeastStackMultiplier") * (T.state().p.stacks or 0)) * (0.01) end,
        },
        pct = { MaxHealthPercentCalc = true },
        snd = { cast = "sfx_Chogath_VorpalSpikes_buffactivate", mis = false, hit = false },
        fire = function(T, ctx)
            local p, sp = T.state().p, ctx.sp
            T.vfxStop(p.eFx)
            p.spikes, p.spikeLeft = sp.dv.MaximumAttacks, T.frames(sp.dv.BuffDuration)
            p.eFx = T.vfx("Chogath_E_Cas_Spikes", { model = true, track = sp.dv.BuffDuration })
            T.S.attackCooldown = 0
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Feast: true damage to an enemy in reach (175, +2.5 a stack up to +25): RDamage to champions, RMonsterDamage to
    -- the rest. A kill is a stack for the run: RHealthPerStack max health, AttackRangePerStack range (max 75) and
    -- size; only RMinionMaxStacks of them can come from monsters that aren't champions
    R = {
        name = "Feast", spell = "Feast",
        kind = "target",
        cd = { 70, 80, 70, 60, 10, 10, 70 }, cost = { 100, 100, 100, 60, 60, 0 }, cast = 0.25, anim = "chogath_spell2", range = 175,
        dv = { RBaseMonsterDamage = 1200, RBaseDamage = { 125, 300, 475, 650, 825, 1000, 1175 }, RHealthPerStack = { 40, 80, 120, 160, 200, 240, 280 }, RMinionMaxStacks = 6, RStoneplateRatio = 1, CastRangePerStack = 2.5, MaxBonusCastRange = 25, AttackRangePerStack = { 3.2, 4.7, 6.2, 7.7, 9.2, 10.7, 12.2 }, MaxBonusAttackRange = 75 },
        calc = {
            RMonsterDamage = function(T, v, c) return v("RBaseMonsterDamage") + 0.5 * T.ap() + 0.1 * T.bonusHp() end,
            RDamage = function(T, v, c) return v("RBaseDamage") + 0.5 * T.ap() + 0.1 * T.bonusHp() end,
            BonusAttackRange = function(T, v, c) return math.min(v("MaxBonusAttackRange"), v("AttackRangePerStack") * (T.state().p.stacks or 0)) end,
        },
        dmg = { calc = "RDamage", type = "true" },
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, t, player = ctx.sp, ctx.rank, ctx.target, ctx.player
            if not T.validTarget(t) then return end
            local champ = T.isChampion(t)
            T.damage(player, t, T.calc(sp, champ and "RDamage" or "RMonsterDamage", r), "true")
            T.vfx("Chogath_R_tar", { follow = t, height = T.midHeight(t) })
            T.play("sfx_Chogath_Feast_OnHit", 0.9)
            if t:IsDead() or t.HitPoints <= 0 then
                local p = T.state().p
                if champ or p.small < sp.dv.RMinionMaxStacks then
                    if not champ then p.small = p.small + 1 end
                    p.stacks = p.stacks + 1
                    T.vfx("Chogath_R_mis", { pos = t.Position, height = T.midHeight(t) })
                    CG.syncHp()
                end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "stacks", "small", "feastHp" },   -- saved with the run (main.lua S.packKit)
        kept = function(T, p) T.buff("Feast", { hp = p.feastHp, seconds = 1e6 }) end,
        reset = function(T, K) K.p = { stacks = 0, small = 0, spikes = 0, spikeLeft = 0, silenced = {}, later = {}, feastHp = 0 } end,
        onKill = function(T, player, npc)
            T.heal(player, T.calc(D.passive, "ChogathCarnivoreHeal", 1))
            T.restoreMana(T.calc(D.passive, "ChogathCarnivoreMana", 1))
            T.vfx("Chogath_P_heal", { model = true })
        end,
        range = function(T, player, r)
            local p, rr = T.state().p, T.rank("R")
            if rr > 0 then r = r + T.calc(D.R, "BonusAttackRange", rr) end
            if p.spikes > 0 then r = r + D.E.dv.AttackRangeIncrease end
            return r
        end,
        modelScale = function(T)
            local b = CG.bonusSize()
            return b > 0 and 1 + b or nil
        end,
        attackAnim = function(T, n, player, t)
            if T.state().p.spikes > 0 then return "chogath_crit", "sfx_ChogathEAttack" end
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            if p.spikes <= 0 then return end
            p.spikes = p.spikes - 1
            if not t.isGrid then T.vfx("Chogath_E_Tar02", { follow = t, height = T.midHeight(t) }) end
            CG.spike(player, t)
            if p.spikes <= 0 then CG.endSpikes() end
        end,
        -- a Silenced monster's shots miss
        ignoreHit = function(T, player, amount, flags, source)
            local src = source and source.Entity
            local sp = src and src.SpawnerEntity
            return sp ~= nil and T.state().p.silenced[GetPtrHash(sp)] ~= nil
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.spikes > 0 then
                p.spikeLeft = p.spikeLeft - 1
                if p.spikeLeft <= 0 then CG.endSpikes() end
            end
            for h, s in pairs(p.silenced) do
                s.left = s.left - 1
                if s.left <= 0 or not T.validTarget(s.e) then p.silenced[h] = nil end
            end
            for i = #p.later, 1, -1 do
                local l = p.later[i]
                l.left = l.left - 1
                if l.left <= 0 then table.remove(p.later, i); l.f() end
            end
            D.R.range = 175 + math.min(D.R.dv.MaxBonusCastRange, D.R.dv.CastRangePerStack * p.stacks)
            CG.syncHp()
        end,
        newRoom = function(T)
            local p = T.state().p
            p.silenced, p.later, p.eFx = {}, {}, nil
            if p.spikes > 0 then p.eFx = T.vfx("Chogath_E_Cas_Spikes", { model = true, track = p.spikeLeft / T.FPS }) end
        end,
    },
}) D = kit.def
