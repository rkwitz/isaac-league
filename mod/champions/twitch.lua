-- Twitch. Numbers from ../reference/league/twitch (scripts/champ_info.py twitch), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...


local D

local TW = {}
TW.W_SPEED = 1400                                       -- TwitchVenomCaskMissile
TW.E_SPEED = 3000                                       -- TwitchEParticle: a bolt from him to each poisoned enemy
TW.R_SPEED, TW.R_W = 5000, 60                           -- TwitchSprayAndPrayAttack missile
TW.AA_SPEED = 2500                                      -- his crossbow bolt

-- Deadly Venom: one stack per hit (up to MaxStacks), Duration from the last; DamagePerSecond true damage a stack
function TW.venom(T, player, e, n)
    if e.isGrid or not T.validTarget(e) then return end
    local p, sp = T.state().p, D.passive
    local h = GetPtrHash(e)
    local v = p.venom[h]
    if not v then v = { e = e, n = 0, tick = T.frames(1) }; p.venom[h] = v end
    v.n = math.min(sp.dv.MaxStacks, v.n + (n or 1))
    v.left = T.frames(sp.dv.Duration)
    T.vfxStop(v.fx)
    v.fx = T.vfx("Twitch_P_Stack_0" .. v.n, { follow = e, height = T.midHeight(e) + 30, track = sp.dv.Duration })
    if v.n >= sp.dv.MaxStacks then T.vfx("Twitch_P_Impact_Stack_06", { follow = e, height = T.midHeight(e) }) end
end

function TW.tickVenom(T, player)
    local p = T.state().p
    for h, v in pairs(p.venom) do
        if not v.e:Exists() or v.e:IsDead() then T.vfxStop(v.fx); p.venom[h] = nil
        else
            v.left, v.tick = v.left - 1, v.tick - 1
            if v.tick <= 0 then
                v.tick = T.frames(1)
                T.damage(player, v.e, T.calc(D.passive, "DamagePerSecond", 1) * v.n, "true")
            end
            if v.left <= 0 then T.vfxStop(v.fx); p.venom[h] = nil end
        end
    end
end

-- Ambush: camouflaged (fading in for MaxFadeTime first); an attack or another ability ends it, then attack speed
function TW.unhide(T)
    local p = T.state().p
    if not p.q then return end
    local sp, r = D.Q, p.q.rank
    T.vfxStop(p.q.fx)
    p.q = nil
    T.endBuff("Q")
    T.vfx("Twitch_Q_Invisiible_Outro", { model = true })
    T.play("sfx_Twitch_TwitchHideInShadows_OnBuffDeactivate", 0.7)
    T.vo("vo_Twitch_Spell3DQEnd", 0.5)
    T.vfx("Twitch_Q_Buff_Hands", { model = true, track = sp.dv.AttackSpeedDuration })
    T.buff("QAs", { as = T.val(sp.dv.AttackSpeedMod, r), seconds = sp.dv.AttackSpeedDuration })
end

-- Spray and Pray: each attack is a bolt through everyone on its line, 10% less per enemy after the first (to 60%)
function TW.bolt(T, player, sw)
    local p, sp, t = T.state().p, D.R, sw.target
    local d = t.Position - player.Position
    local dist = d:Length() / T.lu(1)
    local len = dist + math.max(sp.dv.OvershootMin, dist * sp.dv.OvershootMult)
    local ctx = { key = "A", sp = {}, rank = 0, player = player, dir = T.dirTo(player.Position, t.Position), hits = {}, n = 0 }
    T.play("sfx_Twitch_TwitchSprayAndPrayAttack_OnMissileLaunch", 0.8)
    local spec = { onHit = function(T, c, e)
        if e.isGrid then return end
        c.n = c.n + 1
        T.play("sfx_Twitch_TwitchSprayAndPrayAttack_OnHit", 0.6)
        if c.n == 1 then T.autoLands(player, e, false, sw); return end
        local mult = math.max(sp.dv.MinimumFallOffDamage, 1 - sp.dv.FallOffDamage * (c.n - 1))
        T.damage(player, e, T.totalAd() * mult, "physical")
        T.vfx("Twitch_R_Tar", { follow = e, height = T.midHeight(e) })
        TW.venom(T, player, e)
    end }
    T.launch(ctx, { range = len, speed = TW.R_SPEED, width = TW.R_W, pierce = true, vfx = "Twitch_R_mis", height = 70, spec = spec })
end

local kit = T.define("twitch", {
    base = { hp = 630, hpLvl = 98, regen = 3.75, regenLvl = 0.6, ad = 59, adLvl = 3, armor = 27, armorLvl = 4, mr = 33, mrLvl = 1.1, ms = 330, range = 550, as = 0.679, asLvl = 0.03, windupOffset = -0.0981 },
    mana = { 300, 40, 1.45, 0.14 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "twitch_base_idle1", run = "twitch_base_run", death = "twitch_base_death", runSpeed = 328.2,   -- the run clip's own speed (feet) x skin scale
        spawn = "twitch_base_idlein_run1",   -- played in the recall arrival beam
        len = {
            twitch_base_attack1 = 1.87, twitch_base_channel = 1.03, twitch_base_channelin = 2.03, twitch_base_crit = 1.87,
            twitch_base_dance = 1.57, twitch_base_dancein = 2.23, twitch_base_death = 1.53, twitch_base_idle1 = 0.7,
            twitch_base_idle2 = 6.7, twitch_base_idle3 = 2.87, twitch_base_idle_sneak = 1.1, twitch_base_idlein_run1 = 3.33,
            twitch_base_joke = 5.7, twitch_base_laugh = 3.83, twitch_base_recall = 8.67, twitch_base_run = 0.83,
            twitch_base_run_haste = 1.37, twitch_base_run_sneak = 0.83, twitch_base_spell2 = 1.03, twitch_base_spell3 = 1.03,
            twitch_base_spell4 = 1.87, twitch_base_taunt = 5.9, twitch_idle1 = 5.7, twitch_turn_l = 0.4,
            twitch_turn_r = 0.4,
        },
        impact = { twitch_base_attack1 = 13.16, twitch_base_crit = 12.74 },   -- castFrame
    },
    attack = {
        anims = { "twitch_base_attack1", "twitch_base_attack1" }, crit = "twitch_base_crit",
        snd = { "sfx_Twitch_TwitchBasicAttack", "sfx_Twitch_TwitchBasicAttack" },
        missile = { vfx = "Twitch_AA_mis", speed = 2500 },
        hit = "Twitch_AA_tar", critHit = "Twitch_AA_crit_tar",
    },
    greet = "vo_Twitch_Move2DStandard",
    killVo = "vo_Twitch_Laugh3DGeneral",
    -- Deadly Venom: his attacks add a stack (up to 6, 6 s): DamagePerSecond true damage each second per stack
    passive = {
        name = "Deadly Venom",
        dv = { Duration = 6, MaxStacks = 6, APRatio = 0.03 },
        calc = {
            DamagePerSecond = function(T, v, c) return T.breakpoints(1, 0, { { 5, 0, 1 }, { 9, 0, 1 }, { 13, 0, 1 }, { 17, 0, 1 }, { 21, 0, 1 }, { 25, 0, 1 }, { 29, 0, 1 } }) + v("APRatio") * T.ap() end,
            DamagePerSecondMax = function(T, v, c) return (c("DamagePerSecond")) * (v("MaxStacks")) end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ambush: camouflaged for StealthDuration (enemies lose him), MoveSpeedMod% faster, HiddenSpeed% with an enemy within
    -- 1000. An attack or another ability ends it: AttackSpeedMod attack speed for 6 s. A boss or champion enemy dying
    -- with venom on it resets the cooldown.
    Q = {
        name = "Ambush", spell = "TwitchHideInShadows",
        kind = "self",
        cd = 16, cost = 40, cast = 0.25, anim = "twitch_base_channelin",
        vfx = { cast = "Twitch_Q_Cas_Invisible" },
        dv = { AttackSpeedMod = { 0.35, 0.4, 0.45, 0.5, 0.55, 0.6, 0.65 }, AttackSpeedDuration = 6, StealthDuration = { 9, 10, 11, 12, 13, 14, 15 }, MaxFadeTime = 1, MoveSpeedMod = 10, HiddenSpeed = 30, MoveBonusRange = 1000 },
        snd = { cast = "sfx_Twitch_TwitchHideInShadows_OnCast", mis = false, hit = false },
        vo = "vo_Twitch_TwitchHideInShadows_cast3D",
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            TW.unhide(T)
            local dur = T.val(sp.dv.StealthDuration, ctx.rank)
            p.q = { rank = ctx.rank, left = T.frames(dur), fade = T.frames(sp.dv.MaxFadeTime),
                    fx = T.vfx("Twitch_Q_Invisible", { model = true, track = dur }) }
            T.vfx("Twitch_Q_Bamf", { model = true })
            T.vfx("Twitch_Q_Camouflage_Ring", { model = true, track = sp.dv.MaxFadeTime })
            T.play("sfx_Twitch_TwitchHideInShadows_OnBuffActivate", 0.7)
            T.buff("Q", { ms = sp.dv.MoveSpeedMod / 100, seconds = dur })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Venom Cask: a cask (1400) to a point within 950: a venom stack on everyone within 300, then a cloud for Duration
    -- that slows by TotalSlowAmount% and adds a stack each second
    W = {
        name = "Venom Cask", spell = "TwitchVenomCask",
        kind = "circle",
        cd = { 14, 13, 12, 11, 10, 9, 9 }, cost = 70, cast = 0.25, anim = "twitch_base_spell2", range = 950, radius = 300,
        vfx = { cast = "Twitch_W_cas" },
        dv = { BaseSlowAmount = { 25, 30, 35, 40, 45, 50, 55 }, Duration = 3, AoERadius = 300, SlowAPRatio = 0.06 },
        calc = {
            TotalSlowAmount = function(T, v, c) return v("BaseSlowAmount") + v("SlowAPRatio") * T.ap() end,
        },
        snd = { cast = "sfx_Twitch_TwitchVenomCask_OnCast", mis = "sfx_Twitch_TwitchVenomCaskMissile_OnMissileLaunch", hit = false },
        vo = "vo_Twitch_TwitchVenomCask_cast3D",
        fire = function(T, ctx)
            local sp, player, to = ctx.sp, ctx.player, ctx.point
            local fly = math.max(1, (to - player.Position):Length() / T.lu(1))
            local m = T.launch(ctx, { dir = T.dirTo(player.Position, to), range = fly, speed = TW.W_SPEED, width = 1, vfx = "Twitch_W_Mis",
                                     height = 80, pierce = true, spec = {} })   -- arcs over enemies to the spot
            m.onEnd = function(T, c, pos)
                T.play("sfx_Twitch_TwitchVenomCaskMissile_OnHitLocation", 0.8)
                local slow = T.calc(sp, "TotalSlowAmount", c.rank) / 100
                for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.dv.AoERadius))) do
                    if not e.isGrid and T.validTarget(e) then
                        TW.venom(T, player, e)
                        T.vfx("Twitch_W_Tar", { follow = e, height = T.midHeight(e) })
                    end
                end
                local p = T.state().p
                p.clouds[#p.clouds + 1] = { pos = pos, left = T.frames(sp.dv.Duration), tick = T.frames(1), slow = slow,
                    fx = T.vfx("Twitch_W_Persist", { pos = pos, track = sp.dv.Duration }),
                    ring = T.vfx("Twitch_W_indicator_ally_01", { pos = pos, track = sp.dv.Duration }) }
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Contaminate: every poisoned enemy within 1200: BaseDamage plus PhysicalDamagePerStack physical and
    -- MagicDamagePerStack magic for each venom stack
    E = {
        name = "Contaminate", spell = "TwitchExpunge",
        kind = "self",
        cd = { 13, 12, 11, 10, 9, 8, 8 }, cost = { 50, 60, 70, 80, 90, 100 }, cast = 0.25, anim = "twitch_base_spell3", range = 1200,
        vfx = { cast = "Twitch_E_cas" },
        dv = { BaseDamage = { 10, 20, 30, 40, 50, 60, 70 }, BasePhysicalDamagePerStack = { 10, 15, 20, 25, 30, 35, 40 }, bADRatioPerStack = 0.35, APRatioPerStack = 0.35, MaxStacks = 6 },
        calc = {
            PhysicalDamagePerStack = function(T, v, c) return v("BasePhysicalDamagePerStack") + v("bADRatioPerStack") * T.bonusAd() end,
            MagicDamagePerStack = function(T, v, c) return v("APRatioPerStack") * T.ap() end,
            MaxPhysicalDamage = function(T, v, c) return v("BaseDamage") + (v("MaxStacks")) * (v("BasePhysicalDamagePerStack")) + ((v("bADRatioPerStack")) * (v("MaxStacks"))) * T.bonusAd() end,
            MaxMagicDamage = function(T, v, c) return (c("MagicDamagePerStack")) * (v("MaxStacks")) end,
        },
        snd = { cast = "sfx_Twitch_TwitchExpunge_OnCast", mis = "sfx_Twitch_TwitchExpunge_missilelaunch", hit = "sfx_Twitch_TwitchExpunge_OnHit" },
        vo = "vo_Twitch_TwitchExpunge_cast3D",
        canCast = function(T, ctx)
            for _, v in pairs(T.state().p.venom) do
                if v.e.Position:Distance(ctx.player.Position) <= T.lu(D.E.range) then return true end
            end
            return false
        end,
        fire = function(T, ctx)
            local sp, r, player, p = ctx.sp, ctx.rank, ctx.player, T.state().p
            for h, v in pairs(p.venom) do
                if v.e.Position:Distance(player.Position) <= T.lu(sp.range) then
                    local n = v.n
                    T.launch(ctx, { target = v.e, speed = TW.E_SPEED, vfx = "Twitch_E_Mis", height = 70, onArrive = function(T, c, e)
                        T.damage(player, e, T.val(sp.dv.BaseDamage, r) + n * T.calc(sp, "PhysicalDamagePerStack", r), "physical")
                        local mag = n * T.calc(sp, "MagicDamagePerStack", r)
                        if mag > 0 then T.damage(player, e, mag, "magic") end
                        T.vfx("Twitch_E_tar", { follow = e, height = T.midHeight(e) })
                        T.play("sfx_Twitch_TwitchExpunge_OnHit", 0.6)
                    end })
                end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Spray and Pray: for Duration, BonusRange range and BonusAD attack damage; his attacks are bolts through every
    -- enemy on the line, 10% less per enemy after the first (down to 60%)
    R = {
        name = "Spray and Pray", spell = "TwitchFullAutomatic",
        kind = "self",
        cd = 90, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0, anim = "twitch_base_spell4",
        vfx = { cast = "Twitch_R_cas" },
        dv = { BonusRange = 300, FallOffDamage = 0.1, MinimumFallOffDamage = 0.6, BonusAD = { 15, 30, 45, 60, 75, 90, 105 }, Duration = 6, OvershootMult = 0.3, OvershootMin = 250 },
        snd = { cast = "sfx_Twitch_TwitchFullAutomatic_OnCast", mis = false, hit = false },
        vo = "vo_Twitch_TwitchFullAutomatic_cast3D",
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            p.rFx = T.vfx("Twitch_R_Buff", { model = true, track = sp.dv.Duration })
            T.vfx("Twitch_R_Weapon_Glow", { model = true, track = sp.dv.Duration })
            T.play("sfx_Twitch_TwitchFullAutomatic_OnBuffActivate", 0.8)
            T.buff("R", { ad = T.val(sp.dv.BonusAD, ctx.rank), seconds = sp.dv.Duration,
                onEnd = function(T) T.play("sfx_Twitch_TwitchFullAutomatic_OnBuffDeactivate", 0.7) end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { venom = {}, clouds = {} } end,
        onAutoHit = function(T, player, t) TW.venom(T, player, t) end,
        onCast = function(T, ctx) if ctx.key ~= "Q" then TW.unhide(T) end end,
        onKill = function(T, player, npc)
            local p = T.state().p
            if T.isChampion(npc) and p.venom[GetPtrHash(npc)] then T.state().s.Q.cd = 0 end
        end,
        range = function(T, player, r) return T.hasBuff("R") and r + D.R.dv.BonusRange or r end,
        attackAnim = function(T, n, player, t)
            TW.unhide(T)
            if T.hasBuff("R") then return "twitch_base_spell4", "sfx_Twitch_TwitchSprayAndPrayAttack" end
        end,
        launchAuto = function(T, player, sw)
            local t = sw.target
            if not T.validTarget(t) then return end
            if T.hasBuff("R") then return TW.bolt(T, player, sw) end
            local ctx = { key = "A", sp = {}, rank = 0, player = player, dir = T.dirTo(player.Position, t.Position) }
            T.playKnown(sw.snd .. "_OnMissileLaunch", 0.8)
            T.launch(ctx, { target = t, speed = TW.AA_SPEED, height = 70, vfx = "Twitch_AA_mis",
                onArrive = function(_, _, e) T.playKnown(sw.snd .. "_OnHit", 0.9); T.autoLands(player, e, false, sw) end })
        end,
        ghost = function(T) local K = T.state(); return K ~= nil and K.p.q ~= nil and K.p.q.fade <= 0 end,
        speedMult = function(T)
            local p = T.state().p
            if p.q and p.q.near then return (1 + D.Q.dv.HiddenSpeed / 100) / (1 + D.Q.dv.MoveSpeedMod / 100) end
            return 1
        end,
        locomotion = function(T, moving)
            if T.state().p.q then return moving and "twitch_base_run_sneak" or "twitch_base_idle_sneak", D.anims.runSpeed end
        end,
        tick = function(T, player)
            local p = T.state().p
            TW.tickVenom(T, player)
            for i = #p.clouds, 1, -1 do
                local c = p.clouds[i]
                c.left, c.tick = c.left - 1, c.tick - 1
                local each = c.tick <= 0
                if each then c.tick = T.frames(1) end
                if T.frame() % 8 == 0 or each then
                    for _, e in ipairs(T.enemiesNear(c.pos, T.lu(D.W.dv.AoERadius))) do
                        if not e.isGrid and T.validTarget(e) then
                            T.slow(e, c.slow, 0.3, { 0.5, 0.8, 0.4 })
                            if each then TW.venom(T, player, e) end
                        end
                    end
                end
                if c.left <= 0 then T.vfxStop(c.fx); T.vfxStop(c.ring); table.remove(p.clouds, i) end
            end
            local q = p.q
            if q then
                q.left = q.left - 1
                if q.fade > 0 then q.fade = q.fade - 1 end
                q.near = #T.enemiesNear(player.Position, T.lu(D.Q.dv.MoveBonusRange)) > 0
                if q.fade <= 0 and T.frame() % 10 == 0 then   -- camouflaged: enemies lose him
                    for _, e in ipairs(T.enemiesNear(player.Position, 4000)) do
                        if not e.isGrid then e:AddConfusion(EntityRef(player), 15, false) end
                    end
                end
                if q.left <= 0 then TW.unhide(T) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, v in pairs(p.venom) do T.vfxStop(v.fx) end
            for _, c in ipairs(p.clouds) do T.vfxStop(c.fx); T.vfxStop(c.ring) end
            p.venom, p.clouds = {}, {}
        end,
    },
}) D = kit.def
