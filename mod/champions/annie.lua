-- Annie. Numbers from ../reference/league/annie (scripts/champ_info.py annie), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local AN = {}
AN.T_SPAWN_LEN = 21 / 30                 -- annietibbers_spawn: 21 frames
AN.T_ATTACK_LEN = 46 / 30                -- annietibbers_attack1/2
AN.T_DEATH_LEN = 60 / 30
AN.T_IMPACT = 11 / 30                    -- AnnieTibbersBasicAttack castFrame 11
AN.T_RUN_SPEED = 154.9                   -- annietibbers_run, measured
AN.T_RANGE, AN.T_AS = 150, 0.625         -- Tibbers' bin / wiki
AN.T_ENRAGE_AS = { 1.736, 1.536, 1.307, 1.043, 0.739 }   -- wiki: his next five attacks while enraged
AN.T_AURA = 350                          -- wiki: Flame Aura radius, every 0.25 s
AN.T_LEASH = 1200                        -- he blinks back past this (older patch notes; current value not given)

function AN.p(T) return T.state().p end

-- Pyromania: every cast is a stack; at 4 the next Q, W or R stuns everyone it hits
function AN.cast(T, ctx)
    local p = AN.p(T)
    if p.ready and (ctx.key == "Q" or ctx.key == "W" or ctx.key == "R") then
        p.ready, p.stacks = false, 0
        T.vfxStop(p.readyFx); p.readyFx = nil
        ctx.stun = true
        return
    end
    if p.ready then return end
    p.stacks = p.stacks + 1
    if p.stacks >= D.passive.dv.MaxStacks then AN.prime(T) end
end
function AN.prime(T)
    local p = AN.p(T)
    p.ready, p.stacks = true, D.passive.dv.MaxStacks
    T.vfxStop(p.readyFx)
    p.readyFx = T.vfx("Annie_StunReady", { model = true, track = 9999 })
    T.play("sfx_Annie_AnniePassivePrimed_OnBuffActivate", 0.7)
end
function AN.stun(T, e)
    T.stun(e, T.calc(D.passive, "StunDuration", 1))
    T.vfx("Annie_P_Stun", { follow = e, height = T.midHeight(e) + 30 })
    if T.isChampion(e) and AN.p(T).tib then AN.enrage(T, AN.p(T).tib, D.R.dv.EnrageDuration) end
end

-- Tibbers
function AN.enrage(T, pet, sec)
    pet.rage, pet.rageMax, pet.rageHits = T.frames(sec), T.frames(sec), 0
    T.petVfx(pet, "Annie_TibbersFrenzyBuff", sec)
    T.play("sfx_Annie_AnnieR_tibbers_enraged_buffactivate", 0.8)
end
function AN.summon(T, ctx)
    local p, sp, player = AN.p(T), ctx.sp, ctx.player
    local r = ctx.rank
    if p.tib then T.petEnd(p.tib) end
    local pet = T.pet({ model = "annie_tibbers", pos = T.room():FindFreeTilePosition(ctx.point, 0), seconds = sp.dv.TibbersLifetime,
        ms = 350 + T.val(sp.dv.TibbersBonusMS, r), range = AN.T_RANGE, runSpeed = AN.T_RUN_SPEED, impact = AN.T_IMPACT,
        anims = { idle = "annietibbers_idle1", run = "annietibbers_run", attacks = { "annietibbers_attack1", "annietibbers_attack2" },
                  death = "annietibbers_death", spawn = "annietibbers_spawn" },
        lens = { annietibbers_spawn = AN.T_SPAWN_LEN, annietibbers_attack1 = AN.T_ATTACK_LEN, annietibbers_attack2 = AN.T_ATTACK_LEN,
                 annietibbers_death = AN.T_DEATH_LEN },
        as = function(T, pet)
            if pet.rage and pet.rage > 0 and pet.rageHits < #AN.T_ENRAGE_AS then
                pet.rageHits = pet.rageHits + 1
                return AN.T_ENRAGE_AS[pet.rageHits]
            end
            return AN.T_AS
        end,
        snd = function(T, pet) return pet.n % 2 == 0 and "sfx_AnnieTibbers_AnnieTibbersBasicAttack2_OnCast" or "sfx_AnnieTibbers_AnnieTibbersBasicAttack_OnCast" end,
        onHit = function(T, pet, e)
            T.damage(player, e, T.calc(D.R, "TibbersAADamage", r), "magic")
            T.vfx("AnnieTibbers_BA", { follow = e, height = T.midHeight(e) })
            T.play(pet.n % 2 == 0 and "sfx_AnnieTibbers_AnnieTibbersBasicAttack2_OnHit" or "sfx_AnnieTibbers_AnnieTibbersBasicAttack_OnHit", 0.7)
        end,
        tick = function(T, pet) AN.tibTick(T, pet, r) end,
        onEnd = function(T, pet)
            T.play("sfx_AnnieTibbers_AnnieR_death_buffactivate", 0.8)
            local q = AN.p(T)
            if q.tib == pet then q.tib = nil; T.state().s.R.recast = nil end
        end })
    pet.base = pet.o.ms
    pet.aura = 0
    p.tib = pet
    T.petVfx(pet, "AnnieTibbers_Idle_Ground", sp.dv.TibbersLifetime)
    AN.enrage(T, pet, sp.dv.EnrageDuration)
    T.state().s.R.recast = { left = T.frames(sp.dv.TibbersLifetime), text = "R" }
end
function AN.tibTick(T, pet, r)
    local player = T.player()
    -- enraged: +100% move speed decaying over the rage
    if pet.rage and pet.rage > 0 then
        pet.rage = pet.rage - 1
        pet.o.ms = pet.base * (1 + D.R.dv.MovespeedBurst * pet.rage / pet.rageMax)
    else
        pet.o.ms = pet.base
    end
    if pet.pos:Distance(player.Position) > T.lu(AN.T_LEASH) then   -- too far: he blinks back to her
        pet.pos = T.room():FindFreeTilePosition(player.Position + Vector(30, 0), 0)
        pet.order = nil
    end
    -- Flame Aura: TibbersAuraDamage a second, in quarters
    pet.aura = pet.aura + 1
    if pet.aura >= T.frames(0.25) then
        pet.aura = 0
        local dmg = T.calc(D.R, "TibbersAuraDamage", r) / 4
        for _, e in ipairs(T.enemiesNear(pet.pos, T.lu(AN.T_AURA))) do
            if not e.isGrid and T.validTarget(e) then T.damage(player, e, dmg, "magic") end
        end
    end
end

local kit = T.define("annie", {
    base = { hp = 560, hpLvl = 96, regen = 5.5, regenLvl = 0.55, ad = 50, adLvl = 2.65, armor = 23, armorLvl = 4, mr = 30, mrLvl = 1.3, ms = 335, range = 625, as = 0.61, asLvl = 0.0136, windupOffset = -0.1042 },
    mana = { 418, 25, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "annie_2012_idle1", run = "annie_2012_run", death = "annie_2012_death", runSpeed = 356,   -- the run clip's own speed (feet) x skin scale
        len = {
            annie_2012_attack1 = 1.53, annie_2012_attack2 = 1.53, annie_2012_channel = 0.83, annie_2012_channel_windup = 1.37,
            annie_2012_dance = 1.03, annie_2012_dance_loop = 10.47, annie_2012_death = 2.5, annie_2012_idle1 = 3.37,
            annie_2012_idle_enter = 4.37, annie_2012_joke = 4.97, annie_2012_laugh = 2.47, annie_2012_recall = 2.17,
            annie_2012_recall_idle = 2.03, annie_2012_run = 1.23, annie_2012_spell1 = 1.03, annie_2012_spell2 = 1.03,
            annie_2012_spell4 = 1.03, annie_2012_taunt = 4.57, annie_spell3 = 0.6,
        },
        impact = { annie_2012_attack1 = 11, annie_2012_attack2 = 8.5 },   -- castFrame
    },
    attack = {
        anims = { "annie_2012_attack1", "annie_2012_attack2" }, crit = "annie_2012_attack1",
        snd = { "sfx_Annie_AnnieBasicAttack", "sfx_Annie_AnnieBasicAttack2" },
        missile = { vfx = "Annie_BA_mis", speed = 1500 },
        hit = "Annie_BA_tar", critHit = "Annie_BA_crit_tar",
    },
    greet = "vo_Annie_Move2DStandard",
    killVo = "vo_Annie_Laugh3DGeneral",
    -- Pyromania: AN.cast (onCast), AN.stun (onSpellHit)
    passive = {
        name = "Pyromania",
        dv = { MaxStacks = 4, StunBaseDuration = 1.25, StunDurationPerTier = 0.25 },
        calc = {
            StunDuration = function(T, v, c) return T.breakpoints(1.25, 0, { { 6, 0, 0.25 }, { 11, 0, 0.25 } }) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Disintegrate: a fireball at an enemy; a kill refunds the mana and half the cooldown
    Q = {
        name = "Disintegrate", spell = "AnnieQ",
        kind = "target",
        cd = 4, cost = { 60, 65, 70, 75, 80, 85 }, cast = 0.25, anim = "annie_2012_spell1", range = 625, speed = 1400,
        vfx = { mis = "Annie_Q_mis", cast = "Annie_Q_cas", hit = "Annie_Q_tar" },
        vo = "vo_Annie_Spell3DQCast", voChance = 0.3,
        dv = { BaseDamage = { 35, 80, 125, 170, 215, 260, 305 }, APRatio = 0.8 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        onHit = function(T, ctx, e)
            if not e:Exists() or e:IsDead() or e.HitPoints <= 0 then
                T.restoreMana(T.costOf(ctx.sp, ctx.rank))
                local st = T.state().s.Q
                st.cd = math.floor(st.cd * 0.5)
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Incinerate: a cone of fire
    W = {
        name = "Incinerate", spell = "AnnieW",
        kind = "cone",
        cd = 7, cost = { 70, 75, 80, 85, 90, 95 }, cast = 0.25, anim = "annie_2012_spell2", range = 600, angle = 49.52,   -- castConeAngle 24.76 each side
        vfx = { cast = "Annie_W_cas_Left", hit = "Annie_W_Hit" },
        snd = { hit = "sfx_Annie_AnnieW_hit" },
        vo = "vo_Annie_Spell3DBasic", voChance = 0.2,
        dv = { BaseDamage = { 30, 70, 110, 150, 190, 230, 270 }, APRatio = 0.8 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Molten Shield: on herself and Tibbers; a burst of decaying move speed; enemies that hit the shield are burned
    -- (DamageReturn, once each)
    E = {
        name = "Molten Shield", spell = "AnnieE",
        kind = "self",
        cd = 10, cost = { 60, 65, 70, 75, 80, 85 }, anim = "annie_spell3",
        dv = { ShieldDuration = 3, DamageReduction = { 9, 13, 17, 21, 25, 29, 33 }, DamageReflection = { 15, 25, 35, 45, 55, 65, 75 }, MovementSpeed = { 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.4 }, MovementSpeedDuration = 1.5, ShieldAmount = { 25, 60, 95, 130, 165, 200, 235 }, CastRangeGenerosity = 225 },
        calc = {
            DamageReturn = function(T, v, c) return v("DamageReflection") + 0.4 * T.ap() end,
            MoveSpeedCalc = function(T, v, c) return T.byLevel(0.2, 0.5) end,
            ShieldBlockTotal = function(T, v, c) return v("ShieldAmount") + 0.4 * T.ap() end,
        },
        pct = { MoveSpeedCalc = true },
        fire = function(T, ctx)
            local p, sp, r = AN.p(T), ctx.sp, ctx.rank
            local sec = sp.dv.ShieldDuration
            p.shield = { sh = T.shield(T.calc(sp, "ShieldBlockTotal", r), sec), left = T.frames(sec), hit = {}, rank = r }
            T.buff("anniee", { ms = T.calc(sp, "MoveSpeedCalc", r), seconds = sp.dv.MovementSpeedDuration, decay = true })
            T.vfxStop(p.eFx)
            p.eFx = T.vfx("Annie_E_buf", { model = true, track = sec })
            T.play("sfx_Annie_AnnieE_OnBuffActivate", 0.7)
            if p.tib then T.petVfx(p.tib, "Annie_E_Tibbers_buf", sec) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Summon: Tibbers: a burst where he lands, then the bear (AN.summon / AN.tibTick); recast to send him
    R = {
        name = "Summon: Tibbers", spell = "AnnieR",
        kind = "custom",
        cd = { 130, 130, 115, 100, 100, 100, 100 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.25, anim = "annie_2012_spell4", range = 600, radius = 250,
        vfx = { cast = "Annie_R_cas" },
        snd = { hit = false },
        vo = "vo_Annie_Spell3DRCast", voChance = 0.8,
        dv = { InitialDamage = { 25, 150, 275, 400, 525, 650, 775 }, AuraDamage = { 5, 10, 15, 20, 25, 30, 35 }, TibbersAttackDamage = { 10, 30, 50, 70, 90, 110, 130 }, TibbersAttackSpeedDecay = -0.1, TibbersAttackAPRatio = 0.1, MovespeedBurst = 1, EnrageDuration = 3, AvengerEnrageDuration = 10, TibbersLifetime = 45, TibbersBonusMS = { -25, 0, 25, 50, 75, 100, 125 }, TibbersModeSpecificHPMod = 1, RPercentPenBuff = { 0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35 } },
        calc = {
            InitialBurstDamage = function(T, v, c) return v("InitialDamage") + 0.75 * T.ap() end,
            TibbersAuraDamage = function(T, v, c) return v("AuraDamage") + 0.04 * T.ap() end,
            TibbersAADamage = function(T, v, c) return v("TibbersAttackDamage") + v("TibbersAttackAPRatio") * T.ap() end,
            TibbersTotalHP = function(T, v, c) return (T.breakpoints(1275, 0, { { 7, 75, 0 }, { 11, 275, 0 }, { 16, 350, 0 } })) * (v("TibbersModeSpecificHPMod")) + 0.5 * T.ap() + 1.5 * T.bonusHp() end,
            TibbersTotalResists = function(T, v, c) return T.breakpoints(30, 0, { { 7, 5, 0 } }) end,
        },
        dmg = { calc = "InitialBurstDamage", type = "magic" },
        fire = function(T, ctx)
            T.play("sfx_Annie_AnnieR_OnHitLocation", 0.9)
            ctx.hits = {}
            for _, e in ipairs(T.enemiesNear(ctx.point, T.lu(ctx.sp.radius))) do
                if not e.isGrid then T.hit(ctx, e) end
            end
            AN.summon(T, ctx)
        end,
        recast = function(T, rc, player, aim)
            local tib = AN.p(T).tib
            if not tib then return false end
            local t = nil
            for _, e in ipairs(T.enemiesNear(aim, T.lu(150))) do if not e.isGrid and T.validTarget(e) then t = e; break end end
            T.petOrder(tib, t, not t and aim or nil)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { stacks = 0, ready = false } ; AN.prime(T) end,
        tick = function(T, player)
            local p = AN.p(T)
            local s = p.shield
            if s then
                s.left = s.left - 1
                if s.left <= 0 or s.sh.amount <= 0 then
                    p.shield = nil
                    T.vfxStop(p.eFx); p.eFx = nil
                    T.play("sfx_Annie_AnnieE_OnBuffDeactivate", 0.5)
                end
            end
        end,
        onCast = function(T, ctx) AN.cast(T, ctx) end,
        onSpellHit = function(T, ctx, e) if ctx.stun and not e.isGrid and T.validTarget(e) then AN.stun(T, e) end end,
        mitigate = function(T, player, dmg, flags, source)
            local s = AN.p(T).shield
            local e = source and source.Entity
            if e and e.SpawnerEntity and e.Type == EntityType.ENTITY_PROJECTILE then e = e.SpawnerEntity end
            if s and e and T.validTarget(e) and not s.hit[GetPtrHash(e)] then
                s.hit[GetPtrHash(e)] = true
                T.damage(player, e, T.calc(D.E, "DamageReturn", s.rank), "magic")
                T.vfx("Annie_E_tar", { follow = e, height = T.midHeight(e) })
            end
        end,
        newRoom = function(T) AN.p(T).shield = nil end,
    },
}) D = kit.def
