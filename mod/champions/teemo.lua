-- Teemo. Numbers from ../reference/league/teemo (scripts/champ_info.py teemo), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

-- out of Guerrilla Warfare's invisibility: attack speed for a while
local function Unstealth(T)
    local p = T.state().p
    if not p.stealth then return end
    p.stealth = false
    T.vfxStop(p.pFx); p.pFx = nil
    T.play("sfx_Teemo_TeemoPStealthBuff_buffdeactivate", 0.6)
    T.buff("P", { as = T.calc(D.passive, "BonusAttackSpeed", 1), seconds = D.passive.dv.AttackSpeedDuration })
end

-- a Noxious Trap goes off: slow and damage over time on everything nearby
local function Burst(T, player, s)
    local dv = D.R.dv
    local secs = dv.DebuffDuration
    local total = T.calc(D.R, "TotalDamage", s.rank)
    local slow = T.calc(D.R, "SlowAmount", s.rank) / 100
    T.vfx("Teemo_R_tar", { pos = s.pos })
    T.play("sfx_TeemoMushroom_TeemoRTrap_hitlocation", 0.9)
    local p = T.state().p
    for _, e in ipairs(T.enemiesNear(s.pos, T.lu(dv.ExplosionRadius))) do
        if not e.isGrid then
            p.dots[#p.dots + 1] = { e = e, left = T.frames(secs), tick = 0, perTick = total / (secs * 4), slow = slow,
                fx = T.vfx("Teemo_R_Debuff", { follow = e, height = T.midHeight(e), track = secs }) }
        end
    end
    T.play("sfx_Teemo_TeemoRDot_OnBuffActivate", 0.7)
end

local kit = T.define("teemo", {
    base = { hp = 615, hpLvl = 104, regen = 5.5, regenLvl = 0.65, ad = 54, adLvl = 3, armor = 24, armorLvl = 4.5, mr = 30, mrLvl = 1.3, ms = 330, range = 500, as = 0.69, asLvl = 0.0338, windupOffset = -0.1 },
    mana = { 334, 25, 1.92, 0.09 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "idle", run = "run", death = "death", runSpeed = 144.9,   -- the run clip's own speed (feet) x skin scale
        spawn = "spawn",   -- played in the recall arrival beam
        len = {
            attack1 = 0.37, attack1_toidle = 1.7, channel = 1, crit = 0.33,
            crit_toidle = 1.7, dance_1 = 1.07, dance_1_spam = 1, dance_2 = 0.93,
            dance_2_spam = 0.87, death = 3.1, homeguard = 0.8, idle = 1.33,
            idle_in_ = 2.27, idle_stealth_in = 2.07, idle_stealth_loop = 1.37, idle_stealth_var1 = 5.4,
            joke_in = 0.27, joke_out = 3.43, joke_spam = 0.33, knockup = 0.37,
            laugh = 2.03, laugh_toidle = 0.77, recall = 8.7, run = 0.67,
            run_in = 0.8, run_in_right = 1.3, run_in_turnleft = 1.3, spawn = 1.5,
            spawn_toidle = 1.47, spell1 = 0.33, spell1_toidle = 3.67, spell1_torun = 0.7,
            spell2 = 1.2, spell2_torun = 0.67, ["spell4_-180"] = 0.5, ["spell4_-45"] = 0.5,
            ["spell4_-90"] = 0.43, spell4_0 = 0.5, spell4_180 = 0.5, spell4_45 = 0.5,
            spell4_90 = 0.5, spell4_in = 0.27, spell4_toidle = 1.53, spell4_torun = 1.03,
            stun = 0.97, taunt = 2.13,
        },
        impact = { attack1 = 10, crit = 10.83 },   -- castFrame
    },
    attack = {
        anims = { "attack1" }, crit = "crit",
        snd = { "sfx_Teemo_TeemoBasicAttack" },
        missile = { vfx = "Teemo_BA_mis", speed = 1500 },
        hit = "Teemo_BA_tar", critHit = "Teemo_BA_tar",
    },
    greet = "vo_Teemo_FirstEncounter3DGeneral",
    killVo = "vo_Teemo_Kill3DGeneral",
    -- Guerrilla Warfare: standing still 1.5 s unhurt he turns invisible until he moves or attacks; Isaac's
    -- monsters can't see him and wander confused (bosses too). Coming out gives BonusAttackSpeed for 5 s.
    passive = {
        name = "Guerrilla Warfare",
        dv = { AttackSpeedDuration = 5, StealthCooldownDuration = 1.5 },
        calc = {
            BonusAttackSpeed = function(T, v, c) return T.breakpoints(0.2, 0, { { 5, 0, 0.2 }, { 10, 0, 0.2 }, { 15, 0, 0.2 } }) end,
        },
        pct = { BonusAttackSpeed = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Blinding Dart: a dart (2500) at an enemy within 680: damage and Blind. A blinded monster's hits (its body and
    -- its shots) miss him; twice as long on anything that isn't a champion (MinionMonsterDurationMod).
    Q = {
        name = "Blinding Dart", spell = "TeemoQ",
        kind = "target",
        cd = 7, cost = { 70, 75, 80, 85, 90, 95 }, cast = 0.25, anim = "spell1", range = 680, speed = 2500,
        vfx = { mis = "Teemo_Q_mis", hit = "Teemo_Q_tar", cast = "Teemo_Q_cas" },
        dv = { BaseDamage = { 35, 80, 125, 170, 215, 260, 305 }, APRatio = 0.7, BlindDuration = { 1.75, 2, 2.25, 2.5, 2.75, 3, 3.25 }, MinionMonsterDurationMod = 2 },
        calc = {
            CalculatedDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "CalculatedDamage", type = "magic" },
        snd = { cast = "sfx_Teemo_TeemoQ_OnCast", mis = "sfx_Teemo_TeemoQ_OnMissileLaunch", hit = "sfx_Teemo_TeemoQ_OnHit" },
        vo = "vo_Teemo_TeemoQ_cast3D",
        onHit = function(T, ctx, e)
            if e.isGrid or not T.validTarget(e) then return end
            local secs = T.calc(ctx.sp, "BlindDuration", ctx.rank) * (T.isChampion(e) and 1 or ctx.sp.dv.MinionMonsterDurationMod)
            local p = T.state().p
            local h = GetPtrHash(e)
            if p.blind[h] then T.vfxStop(p.blind[h].fx) end
            p.blind[h] = { e = e, left = T.frames(secs), fx = T.vfx("Teemo_Q_debuf", { follow = e, height = T.midHeight(e), track = secs }) }
            T.play("sfx_Teemo_TeemoQ_buffactivate", 0.7)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Move Quick: passive move speed unless a champion (boss or champion monster) hurt him in the last 5 s; active,
    -- ActiveMoveSpeedBonus for 3 s that being hit doesn't take away
    W = {
        name = "Move Quick", spell = "TeemoW",
        kind = "self",
        cd = 14, cost = 40, cast = 0.5287, anim = "spell2",
        dv = { PassiveMoveSpeedBonus = { 0.08, 0.12, 0.16, 0.2, 0.24, 0.28, 0.32 }, ActiveMoveSpeedBuffDuration = 3, ActiveMoveSpeedBonus = { 0.16, 0.24, 0.32, 0.4, 0.48, 0.56, 0.64 }, PassiveCooldownOnDamageTaken = 5 },
        snd = { cast = "sfx_Teemo_TeemoW_OnCast", mis = false, hit = false },
        vo = "vo_Teemo_TeemoW_cast3D",
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            local secs = T.calc(sp, "ActiveMoveSpeedBuffDuration", r)
            T.vfxStop(p.wFx); p.wFx = T.vfx("Teemo_W_buf", { model = true, track = secs })
            T.play("sfx_Teemo_TeemoW_OnBuffActivate", 0.8)
            T.buff("W", { ms = T.calc(sp, "ActiveMoveSpeedBonus", r), seconds = secs, onEnd = function()
                local q = T.state().p
                T.vfxStop(q.wFx); q.wFx = nil
                T.play("sfx_Teemo_TeemoW_OnBuffDeactivate", 0.6)
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Toxic Shot (passive only): attacks deal ImpactCalculatedDamage more and poison for TickCalculatedDamage a
    -- second over 4 s
    E = {
        name = "Toxic Shot", spell = "TeemoE",
        kind = "self",
        cd = 0,
        dv = { TickBaseDamage = { 0, 6, 12, 18, 24, 30, 36 }, TickAPRatio = 0.1, ImpactBaseDamage = { -5, 9, 23, 37, 51, 65, 79 }, ImpactAPRatio = 0.3, PoisonDuration = 4, TickFrequency = 1, TickBonusADRatio = 0.025, ImpactBonusADRatio = 0.05 },
        calc = {
            TickCalculatedDamage = function(T, v, c) return v("TickBaseDamage") + v("TickAPRatio") * T.ap() + v("TickBonusADRatio") * T.bonusAd() end,
            ImpactCalculatedDamage = function(T, v, c) return v("ImpactBaseDamage") + v("ImpactAPRatio") * T.ap() + v("ImpactBonusADRatio") * T.bonusAd() end,
            TotalDotDamage = function(T, v, c) return c("TickCalculatedDamage") * v("PoisonDuration") end,
        },
        canCast = function() return false end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Noxious Trap: a mushroom tossed (1000) to a point (range by rank); one landing on another bounces on up to
    -- MaxBounceDistance. It arms in 1 s and stays for the room; an enemy within 160 sets it off: every enemy within
    -- 450 is slowed and takes TotalDamage over 4 s. Charges from the bin's ammo.
    R = {
        name = "Noxious Trap", spell = "TeemoR",
        kind = "circle",
        cd = 0.25, cost = { 75, 55, 35, 35, 35, 35 }, cast = 0.25, anim = "spell4_0", range = 900, radius = 135, speed = 1000,
        charges = { 3, 3, 4, 5, 3, 3, 3 }, chargeCd = "AmmoRechargeTime",
        vfx = { cast = "Teemo_R_Cas" },
        dv = { CastRange = { 600, 600, 750, 900, 900, 900, 900 }, TriggerRadius = 160, MaxAmmo = { 2, 3, 4, 5, 6, 7, 8 }, MaxBounceDistance = { 360, 360, 440, 550, 550, 550, 550 }, ArmTime = 1, MushroomDuration = 5, BaseDamage = { 75, 200, 325, 450, 575, 700, 825 }, SlowAmount = { 20, 30, 40, 50, 60, 70, 80 }, DebuffDuration = 4, APRatioPerTick = 0.5, ExplosionRadius = 450, AmmoRechargeTime = { 0, 35, 30, 25, 0, 0, 0 } },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatioPerTick") * T.ap() end,
        },
        snd = { cast = "sfx_Teemo_TeemoR_OnCast", mis = "sfx_Teemo_TeemoR_missilelaunch", hit = false },
        vo = "vo_Teemo_TeemoR_cast3D",
        fire = function(T, ctx)
            local sp, r, player, p = ctx.sp, ctx.rank, ctx.player, T.state().p
            local to = T.clamp(player.Position, ctx.point, T.calc(sp, "CastRange", r))
            local function toss(from, at, bounced)
                local d = at - from
                local m = T.launch(ctx, { from = from, dir = d:Length() > 0.01 and d:Normalized() or ctx.dir, range = d:Length() / T.lu(1),
                    speed = sp.speed, width = 1, pierce = true, spec = {}, vfx = bounced and "Teemo_R_Mis_Bounce" or "Teemo_R_Mis" })
                m.onEnd = function(T, c, pos)
                    for _, s in ipairs(T.state().p.shrooms) do
                        if not bounced and s.pos:Distance(pos) <= T.lu(sp.dv.TriggerRadius) then
                            local dir = d:Length() > 0.01 and d:Normalized() or c.dir
                            T.play("sfx_Teemo_TeemoRBounce_missilecast", 0.7)
                            toss(pos, pos + dir * T.lu(T.calc(sp, "MaxBounceDistance", r)), true)
                            return
                        end
                    end
                    local room = Game():GetRoom()
                    if not room:IsPositionInRoom(pos, 0) then pos = room:FindFreeTilePosition(pos, 0) end
                    local q = T.state().p
                    q.shrooms[#q.shrooms + 1] = { pos = pos, arm = T.frames(sp.dv.ArmTime), rank = r,
                        fx = T.vfx("Teemo_R_Arming", { pos = pos, track = sp.dv.ArmTime }),
                        ring = T.vfx("Teemo_R_CollisionBox_Ring", { pos = pos, track = 1e6 }) }
                    T.vfx("Teemo_R_GroundImpact_Dust", { pos = pos })
                    T.play("sfx_TeemoMushroom_TeemoRTrap_buffactivate_arm", 0.6)
                end
            end
            toss(player.Position, to, false)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { blind = {}, poison = {}, shrooms = {}, dots = {}, still = 0, champHit = -9999 } end,
        speedMult = function(T) return T.state().p.wMs or 1 end,
        -- a blinded monster's hits miss
        ignoreHit = function(T, player, amount, flags, source)
            local src = source and source.Entity
            if not src then return false end
            local p = T.state().p
            return (p.blind[GetPtrHash(src)] or (src.SpawnerEntity and p.blind[GetPtrHash(src.SpawnerEntity)])) ~= nil
        end,
        mitigate = function(T, player, dmg, flags, source)
            local p = T.state().p
            p.still, p.hurt = 0, T.frame()
            Unstealth(T)
            local src = source and source.Entity
            local champ = src and ((not src.isGrid and src:ToNPC() and T.isChampion(src))
                or (src.SpawnerEntity and src.SpawnerEntity:ToNPC() and T.isChampion(src.SpawnerEntity)))
            if champ then p.champHit = T.frame() end
            return dmg
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            Unstealth(T)
            local r = T.rank("E")
            if r <= 0 or t.isGrid then return end
            T.damage(player, t, T.calc(D.E, "ImpactCalculatedDamage", r), "magic")
            if not T.validTarget(t) then return end
            local h = GetPtrHash(t)
            local ps = p.poison[h]
            if not ps then
                ps = { e = t, tick = T.frames(D.E.dv.TickFrequency), fx = T.vfx("Teemo_E_Poison", { follow = t, height = T.midHeight(t), track = 1e6 }) }
                p.poison[h] = ps
            end
            ps.left = T.frames(D.E.dv.PoisonDuration)
        end,
        tick = function(T, player)
            local p = T.state().p
            -- Guerrilla Warfare
            local moving = player.Velocity:Length() > 0.3 or T.S.moveTarget ~= nil
            if moving or T.S.swing then
                p.still = 0
                if moving then Unstealth(T) end
            else
                p.still = p.still + 1
                if not p.stealth and p.still >= T.frames(D.passive.dv.StealthCooldownDuration) then
                    p.stealth = true
                    p.pFx = T.vfx("Teemo_P_Buf", { model = true, track = 1e6 })
                    T.play("sfx_Teemo_TeemoPStealthBuff_buffactivate", 0.7)
                end
            end
            if p.stealth and T.frame() % 10 == 0 then
                for _, e in ipairs(T.enemiesNear(player.Position, 4000)) do
                    if not e.isGrid then e:AddConfusion(EntityRef(player), 15, false) end
                end
            end
            -- Move Quick's passive
            local wr = T.rank("W")
            local ms = 1
            if wr > 0 and T.frame() - p.champHit > T.frames(D.W.dv.PassiveCooldownOnDamageTaken) then
                ms = 1 + T.calc(D.W, "PassiveMoveSpeedBonus", wr)
            end
            if math.abs(ms - (p.wMs or 1)) > 0.001 then p.wMs = ms; T.recache() end
            -- Blind
            for h, b in pairs(p.blind) do
                b.left = b.left - 1
                if b.left <= 0 or not T.validTarget(b.e) then T.vfxStop(b.fx); p.blind[h] = nil end
            end
            -- Toxic Shot's poison
            local er = math.max(1, T.rank("E"))
            for h, ps in pairs(p.poison) do
                ps.left, ps.tick = ps.left - 1, ps.tick - 1
                if not T.validTarget(ps.e) or ps.left < 0 then T.vfxStop(ps.fx); p.poison[h] = nil
                elseif ps.tick <= 0 then
                    ps.tick = T.frames(D.E.dv.TickFrequency)
                    T.damage(player, ps.e, T.calc(D.E, "TickCalculatedDamage", er), "magic")
                end
            end
            -- Noxious Traps
            for i = #p.shrooms, 1, -1 do
                local s = p.shrooms[i]
                if s.arm > 0 then
                    s.arm = s.arm - 1
                    if s.arm == 0 then T.vfxStop(s.fx); s.fx = T.vfx("Teemo_R_Firefly_GroundLight", { pos = s.pos, track = 1e6 }) end
                else
                    local trig = false
                    for _, e in ipairs(T.enemiesNear(s.pos, T.lu(D.R.dv.TriggerRadius))) do
                        if not e.isGrid then trig = true; break end
                    end
                    if trig then
                        T.vfxStop(s.fx); T.vfxStop(s.ring)
                        table.remove(p.shrooms, i)
                        Burst(T, player, s)
                    end
                end
            end
            for i = #p.dots, 1, -1 do
                local d = p.dots[i]
                d.left, d.tick = d.left - 1, d.tick - 1
                if d.left < 0 or not T.validTarget(d.e) then T.vfxStop(d.fx); table.remove(p.dots, i)
                else
                    if d.tick <= 0 then d.tick = T.frames(0.25); T.damage(player, d.e, d.perTick, "magic") end
                    if d.left % 3 == 0 then T.slow(d.e, d.slow, 0.15) end
                end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.blind, p.poison, p.shrooms, p.dots, p.wFx = {}, {}, {}, {}, nil
            if p.stealth then p.pFx = T.vfx("Teemo_P_Buf", { model = true, track = 1e6 }) end
        end,
    },
})
D = kit.def
