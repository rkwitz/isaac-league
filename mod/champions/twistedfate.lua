-- Twisted Fate. Numbers from ../reference/league/twistedfate (scripts/champ_info.py twistedfate), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local TF = {}
TF.CARDS = { "Blue", "Red", "Gold" }
TF.SELECT = { Blue = "TwistedFate_W_SelectBlue", Red = "TwistedFate_W_SelectRed", Gold = "TwistedFate_W_SelectYellow" }
TF.HAND = { Blue = "TwistedFate_W_BlueCard", Red = "TwistedFate_W_RedCard", Gold = "TwistedFate_W_GoldCard" }
TF.MIS = { Blue = "TwistedFate_W_Blue_Mis", Red = "TwistedFate_W_Red_Mis", Gold = "TwistedFate_W_Yellow_Mis" }
TF.TAR = { Blue = "TwistedFate_W_Blue_Tar", Red = "TwistedFate_W_Red_Tar", Gold = "TwistedFate_W_Yellow_Tar" }
-- Pick a Card's lock: the card showing becomes his next attack (within 6 s), his attack resets, the cooldown starts
function TF.lock()
    local p, K = T.state().p, T.state()
    local s = p.shuffle
    if not s then return end
    p.shuffle = nil
    K.s.W.recast = nil
    T.startCd("W")
    T.vfxStop(s.fx)
    local card = TF.CARDS[s.i]
    local sp, r = D.W, s.ctx.rank
    p.card = card
    T.vfxStop(p.cFx); p.cFx = T.vfx(TF.HAND[card], { model = true, track = 6 })
    T.play("sfx_TwistedFate_" .. card .. "CardPreAttack_OnBuffActivate", 0.9)
    -- the card's damage includes his AD, which the attack already deals: the card adds the rest as magic
    local spec = {
        seconds = 6,
        dmg = function(T, rank) return math.max(0, T.calc(sp, card .. "Damage", r) - T.totalAd()) end, dmgType = "magic",
        onHit = function(T, ctx, e)
            T.vfx(TF.TAR[card], { follow = e, height = T.midHeight(e) })
            T.play("sfx_TwistedFate_" .. card .. "CardAttack_hit", 0.9)
            if card == "Blue" then
                T.restoreMana(T.calc(sp, "Effect6Amount", r))
                T.vfx("TwistedFate_ManaRestore_Tar", { model = true })
            elseif card == "Red" then
                for _, x in ipairs(T.enemiesNear(e.Position, T.lu(sp.dv.RedRadius))) do
                    if not x.isGrid then
                        if x ~= e then T.damage(ctx.player, x, T.calc(sp, "RedDamage", r), "magic") end
                        T.slow(x, T.calc(sp, "Effect2Amount", r) / 100, sp.dv.RedSlowDuration)
                    end
                end
            else
                T.stun(e, T.calc(sp, "Effect3Amount", r))
                T.vfx("TwistedFate_Q_GoldCard_stun_01", { follow = e, height = T.midHeight(e) * 2, track = T.calc(sp, "Effect3Amount", r) })
            end
            local pp = T.state().p
            pp.card = nil
            T.vfxStop(pp.cFx); pp.cFx = nil
        end,
    }
    K.empower = { ctx = s.ctx, spec = spec, left = T.frames(6) }
    T.S.attackCooldown = 0
end

local kit = T.define("twistedfate", {
    name = "TwistedFate", event = "TwistedFate",
    base = { hp = 604, hpLvl = 108, regen = 5.5, regenLvl = 0.6, ad = 52, adLvl = 2.5, armor = 24, armorLvl = 4.35, mr = 30, mrLvl = 1.3, ms = 330, range = 525, as = 0.625, asLvl = 0.025, windupOffset = -0.1 },
    mana = { 333, 39, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "twistedfate_2012_idle1", run = "twistedfate_2012_run", death = "twistedfate_2012_death", runSpeed = 308.8,   -- the run clip's own speed (feet) x skin scale
        len = {
            twistedfate_2012_attack1 = 1.73, twistedfate_2012_attack2 = 1.73, twistedfate_2012_attack3 = 1.73, twistedfate_2012_attack4 = 1.7,
            twistedfate_2012_channel = 0.57, twistedfate_2012_channel_windup = 2.03, twistedfate_2012_crit = 1.7, twistedfate_2012_dance_loop = 7.63,
            twistedfate_2012_dance_windup = 0.7, twistedfate_2012_death = 3.03, twistedfate_2012_idle1 = 2.53, twistedfate_2012_idle2 = 4.03,
            twistedfate_2012_idle_enter = 2.8, twistedfate_2012_joke = 3.47, twistedfate_2012_knockup = 3.37, twistedfate_2012_laugh = 3.37,
            twistedfate_2012_recall = 0.87, twistedfate_2012_recall_idle = 8.37, twistedfate_2012_run = 1.03, twistedfate_2012_spell1 = 1.03,
            twistedfate_2012_spell4 = 1.87, twistedfate_2012_taunt = 4.03, twistedfate_2012_taunt2 = 4.03, twistedfate_turn_0 = 0.6,
            twistedfate_turn_l = 0.5, twistedfate_turn_r = 0.47, twistedfate_walk = 1.77,
        },
        impact = { twistedfate_2012_attack1 = 7.3211, twistedfate_2012_attack2 = 7.3211, twistedfate_2012_crit = 11.62 },   -- castFrame
    },
    attack = {
        anims = { "twistedfate_2012_attack1", "twistedfate_2012_attack2" }, crit = "twistedfate_2012_crit",
        snd = { "sfx_TwistedFate_TwistedFateBasicAttack", "sfx_TwistedFate_TwistedFateBasicAttack2" },
        missile = { vfx = "TwistedFate_BA_Mis", speed = 1500 },
        hit = "TwistedFate_BA_Tar", critHit = "TwistedFate_BA_Tar_Crit",
    },
    greet = "vo_TwistedFate_Move2DStandard",
    killVo = "vo_TwistedFate_Laugh3DGeneral",
    -- Loaded Dice: each kill pays 1-6 gold, and again 1-6 at his crit chance
    passive = {
        name = "Loaded Dice",
        dv = { GoldRatioMinCherry = 0.02, GoldRatioMaxCherry = 0.08, GameModeInteger = 1 },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Wild Cards: three cards fanned 56 degrees, 1450 at 1000 (80 wide), through everything; an enemy takes one card
    Q = {
        name = "Wild Cards", spell = "WildCards",
        kind = "line",
        cd = { 6, 6, 5.75, 5.5, 5.25, 5, 5 }, cost = { 60, 70, 80, 90, 100, 110 }, cast = 0.25, anim = "twistedfate_2012_spell1", range = 1450, width = 80, speed = 1000,
        dv = { BaseDamage = { 15, 60, 105, 150, 195, 240, 285 }, APRatio = 0.85, BonusADRatio = 0.5, Spread = 56 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("BonusADRatio") * T.bonusAd() + v("APRatio") * T.ap() end,
        },
        snd = { cast = "sfx_TwistedFate_WildCards_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp = ctx.sp
            ctx.hits = {}
            T.vfx("TwistedFate_Q_CircusCas", { model = true, dir = ctx.dir })
            for i = -1, 1 do
                local d = ctx.dir:Rotated(i * sp.dv.Spread / 2)
                T.launch(ctx, { dir = d, range = sp.range, speed = sp.speed, width = sp.width, pierce = true, vfx = "TwistedFate_Q_Mis", height = 60,
                    spec = { dmg = { calc = "TotalDamage", type = "magic" }, vfx = { hit = "TwistedFate_Q_Tar" } } })
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Pick a Card: shuffles Blue, Red, Gold (a new card every 0.5 s, the first at random) for up to 6 s; recast (or the
    -- 6 s running out) locks the one showing into his next attack. Blue: damage and mana; Red: damage and a 2.5 s
    -- slow in 325; Gold: damage and a stun.
    W = {
        name = "Pick a Card", spell = "PickACard",
        kind = "self", cdAfter = true,
        cd = 6, cost = { 50, 55, 60, 65, 70, 75 },
        dv = { BlueBase = { 20, 40, 60, 80, 100, 120, 140 }, RedBase = { 15, 30, 45, 60, 75, 90, 105 }, GoldBase = { 7.5, 15, 22.5, 30, 37.5, 45, 52.5 }, BlueCritMultiplier = 0.575, RedCritMultiplier = 0.35, GoldCritMultiplier = 0.25, ttBlueAP = 1, ttRedAP = 0.7, ttGoldAP = 0.5, ttAD = 1, Effect1Amount = { 20, 40, 60, 80, 100, 120, 140 }, Effect2Amount = { 25, 30, 35, 40, 45, 50, 55 }, Effect3Amount = { 0.75, 1, 1.25, 1.5, 1.75, 2, 2.25 }, Effect4Amount = { 15, 30, 45, 60, 75, 90, 105 }, Effect5Amount = { 7.5, 15, 22.5, 30, 37.5, 45, 52.5 }, Effect6Amount = { 70, 70, 90, 110, 130, 150, 165 }, CycleTime = 0.5, ShuffleTime = 6, RedRadius = 325, RedSlowDuration = 2.5 },
        calc = {
            BlueDamage = function(T, v, c) return v("BlueBase") + 1 * T.totalAd() + 1 * T.ap() + ((v("BlueCritMultiplier")) * ((v("BlueBase") + 1 * T.totalAd() + 1 * T.ap()))) * T.crit() end,
            RedDamage = function(T, v, c) return v("RedBase") + 1 * T.totalAd() + 0.7 * T.ap() + ((v("RedCritMultiplier")) * ((v("RedBase") + 1 * T.totalAd() + 0.7 * T.ap()))) * T.crit() end,
            GoldDamage = function(T, v, c) return v("GoldBase") + 1 * T.totalAd() + 0.5 * T.ap() + ((v("GoldCritMultiplier")) * ((v("GoldBase") + 1 * T.totalAd() + 0.5 * T.ap()))) * T.crit() end,
        },
        snd = { cast = "sfx_TwistedFate_PickACard_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local p = T.state().p
            local i = math.random(1, 3)
            p.shuffle = { ctx = ctx, i = i, t = 0, fx = T.vfx(TF.SELECT[TF.CARDS[i]], { model = true, height = 220, track = 0.6 }) }
            T.state().s.W.recast = { left = T.frames(ctx.sp.dv.ShuffleTime) + 2 }
        end,
        recast = function(T) TF.lock(); return true end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Stacked Deck (passive only): attack speed, and every 4th attack adds BonusDamage magic
    E = {
        name = "Stacked Deck", spell = "CardmasterStack",
        kind = "self",
        cd = 0,
        dv = { AttackSpeedBonus = { 5, 15, 25, 35, 45, 55, 65 }, Damage = { 40, 65, 90, 115, 140, 165, 190 }, APRatio = 0.4, BonusADRatio = 0.2, TowerEffectiveness = 0.5, Effect4Amount = 4 },
        calc = {
            BonusDamage = function(T, v, c) return v("Damage") + v("BonusADRatio") * T.bonusAd() + v("APRatio") * T.ap() end,
        },
        canCast = function() return false end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Destiny: for RecastDuration he may recast (after 0.5 s) to Gate: a 1.5 s channel (no moving or attacking; shots at
    -- him are destroyed), then he blinks to the cursor anywhere in the room. (The map-wide sight has no use in Isaac.)
    R = {
        name = "Destiny", spell = "Destiny",
        kind = "self",
        cd = { 170, 170, 140, 110, 110, 110, 110 }, cost = { 100, 100, 100, 115, 130, 0 }, cast = 0.25, anim = "twistedfate_2012_spell4",
        dv = { RecastDuration = { 6, 6, 8, 10, 12, 14, 16 }, Effect1Amount = { 0, 6, 8, 10, 0, 0, 0 }, Effect4Amount = { 0, 5500, 5500, 5500, 0, 0, 0 }, RecastAfter = 0.5, GateChannel = 1.5 },
        snd = { cast = "sfx_TwistedFate_Destiny_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local secs = T.calc(sp, "RecastDuration", r)
            T.vfx("TwistedFate_R_DestinyEye_Cas", { model = true })
            T.vfx("TwistedFate_R_DestinyEye", { model = true, height = 200, track = secs })
            T.play("sfx_TwistedFate_Destiny_OnBuffActivate", 0.8)
            T.state().s.R.recast = { left = T.frames(secs), t0 = T.frame(),
                onExpire = function() T.play("sfx_TwistedFate_Destiny_OnBuffDeactivate", 0.7) end }
        end,
        recast = function(T, rc, player, aim)
            if T.frame() - rc.t0 < T.frames(D.R.dv.RecastAfter) then return false end
            T.state().s.R.recast = nil
            local to = Game():GetRoom():FindFreeTilePosition(aim, 0)
            local secs = D.R.dv.GateChannel
            local fx = { T.vfx("TwistedFate_R_Gatemarker_Green", { pos = to, track = secs }),
                         T.vfx("TwistedFate_R_Hands_cas_01", { model = true, track = secs }) }
            T.play("sfx_TwistedFate_Gate_OnBuffActivate", 0.9)
            T.play("sfx_TwistedFate_Gate_marker", 0.7)
            T.channel({ seconds = secs, lock = true, anim = "twistedfate_2012_channel", key = "Gate",
                onEnd = function(T, c, reason)
                    for _, f in ipairs(fx) do T.vfxStop(f) end
                    if reason then return end
                    T.vfx("TwistedFate_R_Teleport_Green", { pos = player.Position })
                    player.Position = to
                    T.vfx("TwistedFate_R_Teleport_Green", { pos = to })
                end })
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { deck = 0 } end,
        asBonus = function(T)
            local r = T.rank("E")
            return r > 0 and T.calc(D.E, "AttackSpeedBonus", r) / 100 or 0
        end,
        attackAnim = function(T, n)
            local card = T.state().p.card
            if card and T.state().empower then
                return n == 0 and "twistedfate_2012_attack1" or "twistedfate_2012_attack2", "sfx_TwistedFate_" .. card .. "CardAttack"
            end
            local r = T.rank("E")
            if r > 0 and T.state().p.deck >= D.E.dv.Effect4Amount - 1 then
                return n == 0 and "twistedfate_2012_attack3" or "twistedfate_2012_attack4", n == 0 and "sfx_TwistedFate_TwistedFateBasicAttack3" or "sfx_TwistedFate_TwistedFateBasicAttack4"
            end
        end,
        autoMissile = function(T)
            local card = T.state().p.card
            if card and T.state().empower then return TF.MIS[card] end
            if T.rank("E") > 0 and T.state().p.deck >= D.E.dv.Effect4Amount - 1 then return "TwistedFate_E_BasicCardChild" end
        end,
        onAutoHit = function(T, player, t)
            local p, r = T.state().p, T.rank("E")
            if r <= 0 then return end
            p.deck = p.deck + 1
            if p.deck >= D.E.dv.Effect4Amount then
                p.deck = 0
                T.vfxStop(p.eFx); p.eFx = nil
                if not t.isGrid then
                    T.damage(player, t, T.calc(D.E, "BonusDamage", r), "magic")
                    T.vfx("TwistedFate_E_Tar", { follow = t, height = T.midHeight(t) })
                    T.play("sfx_TwistedFate_CardmasterStack_hit", 0.8)
                end
            elseif p.deck == D.E.dv.Effect4Amount - 1 then
                T.vfxStop(p.eFx); p.eFx = T.vfx("TwistedFate_E_Ready", { model = true, track = 9999 })
                T.play("sfx_TwistedFate_CardmasterStackParticle_OnBuffActivate", 0.6)
            end
        end,
        onKill = function(T, player, npc)
            local g = math.random(1, 6)
            if math.random() < T.crit() then g = g + math.random(1, 6) end
            if T.addGold then T.addGold(g, npc.Position) end
        end,
        -- Gate destroys what's thrown at him
        ignoreHit = function(T, player, amount, flags, source)
            local ch = T.state().channel
            local src = source and source.Entity
            return ch ~= nil and ch.key == "Gate" and src ~= nil and src.Type == EntityType.ENTITY_PROJECTILE
        end,
        tick = function(T, player)
            local p = T.state().p
            local s = p.shuffle
            if s then
                s.t = s.t + 1
                if s.t >= T.frames(D.W.dv.ShuffleTime) then TF.lock()
                elseif s.t % T.frames(D.W.dv.CycleTime) == 0 then
                    s.i = s.i % 3 + 1
                    T.vfxStop(s.fx)
                    s.fx = T.vfx(TF.SELECT[TF.CARDS[s.i]], { model = true, height = 220, track = 0.6 })
                    T.play("sfx_TwistedFate_PickACard_flip", 0.5)
                end
            end
            if p.card and not T.state().empower then p.card = nil; T.vfxStop(p.cFx); p.cFx = nil end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.cFx, p.eFx = nil, nil
            if p.shuffle then p.shuffle.fx = nil end
            if p.deck == D.E.dv.Effect4Amount - 1 then p.eFx = T.vfx("TwistedFate_E_Ready", { model = true, track = 9999 }) end
        end,
    },
})
D = kit.def
