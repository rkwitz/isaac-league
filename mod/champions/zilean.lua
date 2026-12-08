-- Zilean. Numbers from ../reference/league/zilean (scripts/champ_info.py zilean), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...
-- TODO calculation parts not translated: BuffCounterByCoefficientCalculationPart

local D

-- a Time Bomb goes off where it is (stun: the double-bomb blast)
local function Boom(T, b, stun)
    T.vfxStop(b.fx)
    local c = b.ctx
    c.hits = {}
    T.vfx(stun and "Zilean_Q_TimeBombExploStun_red" or "Zilean_Q_TimeBombExplo_Red", { pos = b.pos })
    T.play(stun and "sfx_Zilean_ZileanQStunAudio_buffcast" or "sfx_Zilean_ZileanQDetonateAudio_buffcast", 0.9)
    for _, e in ipairs(T.enemiesNear(b.pos, T.lu(D.Q.radius))) do
        T.hit(c, e)
        if stun and not e.isGrid then T.stun(e, T.calc(D.Q, "StunDuration", c.rank)) end
    end
end

-- a loose Time Bomb sticks to the first enemy near it; one already carrying a bomb sets that one off with a stun
local function Stick(T, b)
    local reach = T.lu(D.Q.dv.AttachWidth) / 2
    for _, e in ipairs(T.enemiesNear(b.pos, reach + 30)) do
        if not e.isGrid and e.Position:Distance(b.pos) <= reach + e.Size then
            local p = T.state().p
            for i = #p.bombs, 1, -1 do
                local o = p.bombs[i]
                if o ~= b and o.carrier and GetPtrHash(o.carrier) == GetPtrHash(e) then
                    table.remove(p.bombs, i)
                    Boom(T, o, true)
                end
            end
            b.carrier, b.pos = e, e.Position
            T.vfxStop(b.fx)
            b.fx = T.vfx("Zilean_Q_Attach_Enemy", { follow = e, height = T.midHeight(e), track = b.left / 30 + 0.2 })
            T.play("sfx_Zilean_ZileanQAttachAudio_OnHit", 0.8)
            return
        end
    end
end

local kit = T.define("zilean", {
    base = { hp = 574, hpLvl = 96, regen = 5.5, regenLvl = 0.5, ad = 52, adLvl = 3, armor = 24, armorLvl = 5, mr = 30, mrLvl = 1.3, ms = 335, range = 550, as = 0.658, asLvl = 0.0213, windupOffset = -0.12 },
    mana = { 452, 50, 2.27, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "zilean_idle1", run = "zilean_run", death = "zilean_death", runSpeed = 335,   -- TODO runSpeed: feet not found, base MS used
        len = {
            zilean_attack1 = 1, zilean_attack2 = 1, zilean_channel = 1.03, zilean_channel_windup = 1.03,
            zilean_dance = 3.37, zilean_death = 2.1, zilean_idle1 = 1.7, zilean_idle2 = 3.7,
            zilean_laugh = 2.03, zilean_run = 0.83, zilean_spell1 = 1, zilean_spell2 = 1,
            zilean_spell3 = 1.2, zilean_spin = 1.7, zilean_taunt = 3.03,
        },
        impact = { zilean_attack1 = 14.21, zilean_attack2 = 13.63 },   -- castFrame
    },
    attack = {
        anims = { "zilean_attack1", "zilean_attack2" }, crit = "zilean_attack2",
        snd = { "sfx_Zilean_ZileanBasicAttack", "sfx_Zilean_ZileanBasicAttack2" },
        missile = { vfx = "Zilean_BA_mis_01", speed = 1500 },
        hit = "Zilean_BA_tar_01", critHit = "Zilean_BA_tar_crit_01",
    },
    greet = "vo_Zilean_Move2DStandard",
    killVo = "vo_Zilean_Laugh3DGeneral",
    -- Time in a Bottle: Zilean stores experience to give to an allied champion. He can't take it himself, and he
    -- has no ally in Isaac, so it does nothing here.
    passive = {
        name = "Time In A Bottle",
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Time Bomb: a bomb tossed (1100) to a point within 900 sticks to the first enemy that comes near it; 3 s later it
    -- blows up (250). A second bomb on a carrier sets the first off at once, stunning (a freeze) everything in the blast.
    Q = {
        name = "Time Bomb", spell = "ZileanQ",
        kind = "circle",
        cd = { 10.5, 10, 9.5, 9, 8.5, 8, 8 }, cost = { 60, 65, 70, 75, 80, 85 }, cast = 0.25, anim = "zilean_spell2", range = 900, radius = 250, speed = 1100,
        dv = { BombBaseDamage = { 30, 75, 115, 165, 230, 300, 380 }, APRatio = 0.9, StunDuration = { 1, 1.1, 1.2, 1.3, 1.4, 1.5, 1.6 }, FuseDuration = 3, AttachWidth = 120 },
        calc = {
            TotalDamage = function(T, v, c) return v("BombBaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Zilean_ZileanQ_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local d = ctx.point - ctx.player.Position
            local m = T.launch(ctx, { range = d:Length() / T.lu(1), speed = sp.speed, width = 1, pierce = true, spec = {}, vfx = "Zilean_Q_mis" })
            m.onEnd = function(T, c, pos)
                T.play("sfx_Zilean_ZileanQLandingAudio_hit", 0.8)
                local p = T.state().p
                local b = { ctx = c, pos = pos, left = T.frames(T.calc(sp, "FuseDuration", r)),
                            fx = T.vfx("Zilean_Q_TimeBombGroundRed", { pos = pos, track = 4 }) }
                p.bombs[#p.bombs + 1] = b
                Stick(T, b)
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Rewind: Time Bomb's and Time Warp's cooldowns drop by 10 s
    W = {
        name = "Rewind", spell = "ZileanW",
        kind = "self",
        cd = { 16, 14, 12, 10, 8, 6, 6 }, cost = 35, cast = 0.5183, anim = "zilean_spell1",
        dv = { CooldownReduction = 10 },
        snd = { cast = "sfx_Zilean_Rewind_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local s = T.state().s
            local f = T.frames(T.calc(ctx.sp, "CooldownReduction", ctx.rank))
            for _, k in ipairs({ "Q", "E" }) do s[k].cd = math.max(0, s[k].cd - f) end
            T.vfx("Zilean_W_ChronoRefresh_tar", { model = true })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Time Warp: a champion (boss or champion monster) under the cursor within 550 is slowed SpeedAmount% for 2.5 s;
    -- with none there, Zilean (the allied champion) gets SpeedAmount% move speed
    E = {
        name = "Time Warp", spell = "TimeWarp",
        kind = "self",
        cd = 15, cost = 50, cast = 0.5153, anim = "zilean_spell1", range = 550,
        dv = { Duration = 2.5, SpeedAmount = { 25, 40, 55, 70, 85, 99, 114 } },
        snd = { cast = false, mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            local secs = T.calc(sp, "Duration", r)
            local amt = T.calc(sp, "SpeedAmount", r) / 100
            local t = T.targetAt(player, ctx.point or player.Position, sp.range)
            if t and T.isChampion(t) then
                T.slow(t, math.min(0.99, amt), secs)
                T.vfx("Zilean_E_Cas_Enemy", { model = true })
                T.vfx("Zilean_E_ChronoClockSlow_tar", { follow = t, height = T.midHeight(t), track = secs })
                T.play("sfx_Zilean_TimeWarpSlow_OnCast", 0.9)
            else
                T.buff("E", { ms = amt, seconds = secs })
                T.vfx("Zilean_E_Cas", { model = true })
                T.vfx("Zilean_E_ChronoClockFast_tar", { model = true, track = secs })
                T.play("sfx_Zilean_TimeWarp_OnCast", 0.9)
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Chronoshift: a rune on himself for 5 s; if he'd die meanwhile he's held in stasis for 3 s, then revived with
    -- RTotalHeal health
    R = {
        name = "Chronoshift", spell = "ChronoShift",
        kind = "self",
        cd = { 10, 120, 90, 60, 0, 0, 10 }, cost = { 125, 150, 175, 0, 0, 0 }, cast = 0.5183, anim = "zilean_spell3",
        dv = { RBaseHeal = { 350, 600, 850, 1100, 1350, 1600, 1850 }, RDuration = 5, APRatio = 2, ReviveStateDuration = 3 },
        calc = {
            RTotalHeal = function(T, v, c) return v("RBaseHeal") + v("APRatio") * T.ap() end,
        },
        snd = { cast = "sfx_Zilean_ChronoShift_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            local secs = T.calc(sp, "RDuration", r)
            T.vfxStop(p.runeFx)
            p.runeFx = T.vfx("Zilean_R_buf_01", { model = true, track = secs })
            p.runeHeal = T.calc(sp, "RTotalHeal", r)
            T.play("sfx_Zilean_ChronoShift_OnBuffActivate", 0.8)
            T.buff("R", { seconds = secs, onEnd = function()
                local q = T.state().p
                if not q.revive then T.vfxStop(q.runeFx); q.runeFx = nil end
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { bombs = {} } end,
        onLethal = function(T, player)
            local p = T.state().p
            if not T.hasBuff("R") or p.revive then return false end
            T.endBuff("R")
            p.revive = T.frames(D.R.dv.ReviveStateDuration)
            T.vfxStop(p.runeFx)
            p.runeFx = T.vfx("Zilean_R_Timer", { model = true, track = D.R.dv.ReviveStateDuration })
            T.play("sfx_Zilean_ChronoRevive_buffactivate", 1)
            return true
        end,
        ignoreHit = function(T) return T.state().p.revive ~= nil end,
        ghost = function(T) return T.state().p.revive ~= nil end,
        tick = function(T, player)
            local p = T.state().p
            if p.revive then
                T.H.hp = 0
                T.stopMoving()
                T.S.attackTarget, T.S.swing = nil, nil
                player.Velocity = Vector(0, 0)
                p.revive = p.revive - 1
                if p.revive <= 0 then
                    p.revive = nil
                    T.vfxStop(p.runeFx); p.runeFx = nil
                    T.H.hp = 0
                    T.heal(player, p.runeHeal or 0)
                    T.vfx("Zilean_R_tar_01", { model = true })
                end
            end
            for i = #p.bombs, 1, -1 do
                local b = p.bombs[i]
                if b.carrier and not T.validTarget(b.carrier) then b.pos = b.carrier.Position; b.carrier = nil end
                if b.carrier then b.pos = b.carrier.Position else Stick(T, b) end
                b.left = b.left - 1
                if b.left <= 0 then table.remove(p.bombs, i); Boom(T, b, false) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.bombs = {}
            if p.revive then p.runeFx = T.vfx("Zilean_R_Timer", { model = true, track = 3 }) end
        end,
    },
})
D = kit.def
