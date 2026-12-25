-- Varus. Numbers from ../reference/league/varus (scripts/champ_info.py varus), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local VA = {}
VA.Q_MIN, VA.Q_MAX, VA.Q_GROW = 825, 1525, 1.25   -- wiki: 825 growing to 1525 over 1.25 s (damage too)
VA.Q_WIDTH, VA.Q_SPEED = 70, 1900                 -- wiki 140 edge to edge; centre to edge (bin 70)
VA.W_WINDOW = 5.5                                 -- wiki: the empowered Q must follow within 5.5 s
VA.E_DELAY = 0.5                                  -- wiki: the arrows land after 0.5 s
VA.R_RANGE, VA.R_WIDTH, VA.R_SPEED, VA.R_HOP = 1370, 120, 1500, 0.4   -- wiki (240 edge to edge: 120 centre to edge); the hop delay is a guess
VA.FX = { "Varus_W_counter_01", "Varus_W_counter_02", "Varus_W_counter_03" }

-- 0-1: how far Piercing Arrow has drawn (full at 1.25 s)
function VA.charge(q) return math.min(1, q.f / math.max(1, q.full)) end

-- Blighted Quiver: one more stack (6 s, up to 3)
function VA.addBlight(T, e)
    if e.isGrid or not T.validTarget(e) or T.rank("W") == 0 then return end
    local p = T.state().p
    local h = GetPtrHash(e)
    local b = p.blight[h] or { e = e, n = 0 }
    p.blight[h] = b
    b.n = math.min(D.W.dv.MaxStacks, b.n + 1)
    b.left = T.frames(D.W.dv.DebuffDuration)
    T.vfxStop(b.fx)
    b.fx = T.vfx(VA.FX[b.n], { follow = e, height = T.midHeight(e) * 2, track = D.W.dv.DebuffDuration })
end

-- an ability bursts the stacks: % max health each (more from a charged arrow); on champions it takes 11% of the
-- basic abilities' cooldowns off per stack
function VA.detonate(T, e, amp)
    local p = T.state().p
    local h = GetPtrHash(e)
    local b = p.blight[h]
    if not b or b.n <= 0 or not T.validTarget(e) then return end
    p.blight[h] = nil
    T.vfxStop(b.fx)
    local r, dv = T.rank("W"), D.W.dv
    local mult = 1 + (amp or 0)
    T.maxHpDamage(Isaac.GetPlayer(0), e, T.calc(D.W, "PercentHPPerStack", r) * b.n * mult, "magic", dv.MaxMonsterDamage * b.n * mult)
    T.vfx("Varus_W_Detonate" .. b.n, { follow = e, height = T.midHeight(e) })
    T.play("sfx_Varus_VarusW_detonate", 0.8)
    if T.isChampion(e) then
        for _, k in ipairs({ "Q", "W", "E" }) do
            local st, rk = T.state().s[k], T.rank(k)
            if rk > 0 and st.cd > 0 then st.cd = math.max(0, st.cd - T.frames(T.val(D[k].cd, rk)) * dv.CDRPerBlightStack * b.n * mult) end
        end
    end
end

-- Piercing Arrow leaves the bow
function VA.release(T, player)
    local p = T.state().p
    local q = p.q
    if not q then return end
    p.q = nil
    T.vfxStop(q.fx)
    T.recache()
    T.startCd("Q")
    local sp = D.Q
    local f = VA.charge(q)
    local amp = sp.dv.MaxChannelAmp * f
    local dir = T.mouse() - player.Position
    dir = dir:Length() > 0.5 and dir:Normalized() or Vector(1, 0)
    local emp = p.wEmp and p.wEmp > 0
    p.wEmp = 0
    T.playAction("varus_spell1_fire", 1, dir, true)
    T.play("sfx_Varus_VarusQMissile_OnMissileLaunch", 0.9)
    if emp then T.play("sfx_Varus_VarusQEmpoweredFired_OnBuffCast", 0.8) end
    local ctx = { key = "Q", sp = sp, rank = q.rank, player = player, dir = dir, hits = {}, n = 0 }
    local range = VA.Q_MIN + (VA.Q_MAX - VA.Q_MIN) * f
    T.launch(ctx, { dir = dir, range = range, speed = VA.Q_SPEED, width = VA.Q_WIDTH, pierce = true, height = 60, vfx = "Varus_Q_Mis",
        spec = { dmg = function(T, rank, c, e)
            local base = T.calc(sp, "TotalDamageMin", rank) * (1 + amp)
            local fall = math.max(sp.dv.MinDamagePercent, 1 - sp.dv.FalloffPercent * c.n)
            c.n = c.n + 1
            return base * fall
        end, dmgType = "physical", vfx = { hit = "Varus_Q_Hit" }, snd = { hit = "sfx_Varus_VarusQ_hit_champ" },
        onHit = function(T, c, e)
            if not T.validTarget(e) then return end
            if emp then
                local wr = T.rank("W")
                local _, max = T.leagueHp(e)
                local hp = T.leagueHp(e)
                local amt = (max - hp) * T.calc(D.W, "QEmpowerPercentHP", wr) * (1 + (D.W.dv.VarusWMaxChargeHPDamage - 1) * f)
                if not T.isChampion(e) then amt = math.min(amt, D.W.dv.QEmpowerMonsterCap) end
                T.damage(player, e, amt, "magic")
            end
            VA.detonate(T, e, amp)
        end } })
end

-- Chain of Corruption takes hold of an enemy: damage, root, Blight over the root, and it reaches for the next
function VA.infect(T, ctx, e)
    local p = T.state().p
    local h = GetPtrHash(e)
    if p.infected[h] or not T.validTarget(e) then return end
    p.infected[h] = true
    local dv = D.R.dv
    T.hit(ctx, e)
    VA.detonate(T, e)
    if not T.validTarget(e) then return end
    T.root(e, dv.RootDuration)
    T.vfx("Varus_R_TendrilTarget", { follow = e, height = T.midHeight(e), track = dv.RootDuration })
    T.play("sfx_Varus_VarusR_buffactivate", 0.6)
    table.insert(p.chains, { ctx = ctx, e = e, left = T.frames(dv.RootDuration), add = 0, added = 0, hop = T.frames(VA.R_HOP) })
end

local kit = T.define("varus", {
    base = { hp = 600, hpLvl = 105, regen = 3.5, regenLvl = 0.55, ad = 59, adLvl = 3.4, armor = 24, armorLvl = 4, mr = 33, mrLvl = 1.1, ms = 330, range = 575, as = 0.658, asLvl = 0.035, windupOffset = -0.1246 },
    mana = { 320, 40, 1.6, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "varus_idle1", run = "varus_run", death = "varus_death", runSpeed = 308.5,   -- the run clip's own speed (feet) x skin scale
        len = {
            varus_attack1 = 2.53, varus_attack2 = 2.53, varus_base_weapon = 0.37, varus_channel = 1.03,
            varus_channel_windup = 1.03, varus_crit = 2.53, varus_dance = 8.77, varus_death = 6.7,
            varus_idle1 = 2.13, varus_idle2 = 6.37, varus_idle3 = 5.07, varus_idle4 = 5,
            varus_joke = 4.43, varus_laugh = 4.5, varus_run = 1.1, varus_run2 = 1.1,
            varus_spell1_fire = 0.6, varus_spell1_idle = 2.37, varus_spell1_upper = 6.7, varus_spell1_walk = 1.03,
            varus_spell3 = 1.03, varus_spell4 = 1.03, varus_taunt = 4.6,
        },
        impact = { varus_attack1 = 8, varus_attack2 = 8, varus_crit = 8 },   -- castFrame
    },
    attack = {
        anims = { "varus_attack1", "varus_attack2" }, crit = "varus_crit",
        snd = { "sfx_Varus_VarusBasicAttack", "sfx_Varus_VarusBasicAttack2" },
        missile = { vfx = "Varus_BA_mis", speed = 2000 },
        hit = "Varus_BA_hit", critHit = "Varus_critAttack_hit_BV2",
    },
    greet = "vo_Varus_FirstEncounter3DGeneral",
    killVo = "vo_Varus_Kill3DGeneral",
    -- Living Vengeance: a kill gives MinionAS attack speed and MinionAD AD / MinionAP AP (14x his bonus attack speed)
    -- for ASDuration s; a champion (boss) kill gives ChampionAS and 42x instead
    passive = {
        name = "Living Vengeance",
        dv = { PassiveAS = 0.3, PassiveASMinion = 0.1, PassiveASRatio = 0.4, PassiveASRatioMinion = 0.2, AStoADMinion = 14, AStoAPMinion = 14, AStoADChampion = 42, AStoAPChampion = 42, NewASCap = 3.33 },
        calc = {
            MinionAS = function(T, v, c) return T.breakpoints(0.1, 0, { { 7, 0, 0.05 }, { 13, 0, 0.05 } }) end,
            ChampionAS = function(T, v, c) return v("PassiveAS") end,
            ASDuration = function(T, v, c) return T.breakpoints(5, 0, { { 6, 0, 2 }, { 11, 0, 2 }, { 16, 0, 2 }, { 21, 0, 2 }, { 26, 0, 2 } }) end,
            MinionAD = function(T, v, c) return v("AStoADMinion") * T.bonusAs() end,
            MinionAP = function(T, v, c) return v("AStoAPMinion") * T.bonusAs() end,
            ChampionAD = function(T, v, c) return v("AStoADChampion") * T.bonusAs() end,
            ChampionAP = function(T, v, c) return v("AStoAPChampion") * T.bonusAs() end,
        },
        pct = { MinionAS = true, ChampionAS = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Piercing Arrow: hold Q to draw (20% slower, up to 4 s), release to fire toward the cursor: 825 growing to 1525
    -- and TotalDamageMin up to +70% over 1.25 s, 140 wide (1900), 15% less per enemy already hit (to 33%); it bursts
    -- Blight. Held 4 s: cancelled, half the mana back.
    Q = {
        name = "Piercing Arrow", spell = "VarusQ",
        kind = "self", cdAfter = true,
        cd = { 17, 16, 15, 14, 13, 12, 11 }, cost = { 50, 55, 60, 65, 70, 75 }, anim = "varus_spell1_upper", range = VA.Q_MAX, width = VA.Q_WIDTH,
        dv = { BaseDamageMin = { 0, 50, 100, 150, 200, 250, 300 }, tADRatioMin = 0.8, MaxChannelAmp = 0.7, FalloffPercent = 0.15, ManaRefund = 0.5, MaxChannelDuration = 4, CDRefund = 3, MoveSpeedMod = -0.2, MinDamagePercent = 0.33 },
        calc = {
            TotalDamageMin = function(T, v, c) return v("BaseDamageMin") + v("tADRatioMin") * T.bonusAd() end,
            TotalDamageMax = function(T, v, c) return (c("TotalDamageMin")) * ((1 + v("MaxChannelAmp"))) end,
        },
        snd = { cast = "sfx_Varus_VarusQ_OnCast", mis = false, hit = false },
        vo = "vo_Varus_Spell3DQCast",
        fire = function(T, ctx)
            local p = T.state().p
            p.q = { rank = ctx.rank, f = 0, full = T.frames(VA.Q_GROW), cost = T.val(ctx.sp.cost, ctx.rank),
                    fx = T.vfx("Varus_Q_Channel", { model = true, track = ctx.sp.dv.MaxChannelDuration }) }
            T.play("sfx_Varus_VarusQ_OnBuffActivate", 0.7)
            if p.wEmp and p.wEmp > 0 then T.play("sfx_Varus_VarusQEmpoweredWChargeSFX_OnBuffActivate", 0.7) end
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Blighted Quiver: attacks deal OnHitDamage magic and add a Blight stack (6 s, max 3); Q, E and R burst them for
    -- PercentHPPerStack max health each (120 a stack vs non-champions). Active: his next Piercing Arrow within 5.5 s
    -- adds QEmpowerPercentHP of missing health (up to x1.7 charged; 360 cap vs non-champions).
    W = {
        name = "Blighted Quiver", spell = "VarusW",
        kind = "self",
        cd = 40, cast = 0,
        dv = { VarusWDebuffDuration = 6, VarusWMaxStacks = 3, MaxMonsterDamage = 120, BasePercentHPPerStack = { 0.02, 0.025, 0.03, 0.035, 0.04, 0.045, 0.05 }, QEmpowerMonsterCap = 360, VarusWOnHitDamage = { -2, 4, 10, 16, 22, 28, 34 }, CDRPerBlightStack = 0.11, VarusWMaxChargeHPDamage = 1.7, OnHitRatio = 0.3, OnHitADRatio = 0.2, WQHealthDamage = { 0.05, 0.06, 0.07, 0.08, 0.09, 0.1, 0.11 }, DebuffDuration = 6, MaxStacks = 3 },
        calc = {
            PercentHPPerStack = function(T, v, c) return v("BasePercentHPPerStack") + ((0.01) * (0.014)) * T.ap() end,
            QEmpowerPercentHP = function(T, v, c) return v("WQHealthDamage") end,
            OnHitDamage = function(T, v, c) return v("VarusWOnHitDamage") + v("OnHitRatio") * T.ap() + v("OnHitADRatio") * T.bonusAd() end,
            MaxPercentHPPerStack = function(T, v, c) return (c("PercentHPPerStack")) * (3) end,
            MaxQEmpowerPercentHP = function(T, v, c) return (c("QEmpowerPercentHP")) * (v("VarusWMaxChargeHPDamage")) end,
        },
        pct = { PercentHPPerStack = true, QEmpowerPercentHP = true },
        snd = { cast = "sfx_Varus_VarusW_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local p = T.state().p
            p.wEmp = T.frames(VA.W_WINDOW)
            T.vfxStop(p.wFx)
            p.wFx = T.vfx("Varus_W_Empowerment", { model = true, track = VA.W_WINDOW })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hail of Arrows: arrows land on a point within 925 after 0.5 s: TotalDamage physical within 300, then the ground
    -- slows SlowPercent for 4 s (Grievous Wounds skipped: Isaac's monsters don't heal); it bursts Blight
    E = {
        name = "Hail of Arrows", spell = "VarusE",
        kind = "circle",
        cd = { 18, 18, 16, 14, 12, 10, 10 }, cost = 90, cast = 0.2419, anim = "varus_spell3", range = 925, radius = 300,
        dv = { GrievousAmount = 0.4, GrievousDuration = 0.5, BonusADRatio = 0.9, BaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, SlowPercent = { -0.25, -0.3, -0.35, -0.4, -0.45, -0.5, -0.55 }, AoERange = 300, DebuffDuration = 4, GroundDuration = 4, Effect3Amount = 4, Effect5Amount = 300 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("BonusADRatio") * T.bonusAd() end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        vfx = { hit = "Varus_E_tar_01" },
        snd = { cast = "sfx_Varus_VarusE_OnCast", mis = "sfx_Varus_VarusEMissile_OnMissileLaunch", hit = "sfx_Varus_VarusE_hit" },
        vo = "vo_Varus_VarusE_cast3D",
        fire = function(T, ctx)
            local pos = ctx.point
            T.vfx("Varus_E_mis_DW_01", { pos = pos })
            T.vfx("Varus_E_Circle_Red", { pos = pos, track = VA.E_DELAY })
            table.insert(T.state().p.hail, { ctx = ctx, pos = pos, t = 0, left = T.frames(VA.E_DELAY + ctx.sp.dv.GroundDuration) })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Chain of Corruption: a tendril (1370, 240 wide, 1500) takes the first enemy hit: TotalDamage magic, rooted 2 s,
    -- 3 Blight stacks over the root; it spreads to uninfected enemies within 650, who get the same. League takes only
    -- champions; here any enemy.
    R = {
        name = "Chain of Corruption", spell = "VarusR",
        kind = "line",
        cd = { 100, 100, 80, 60, 60, 60, 60 }, cost = 100, cast = 0.2419, anim = "varus_spell4", range = VA.R_RANGE, width = VA.R_WIDTH, speed = VA.R_SPEED,
        vfx = { cast = "Varus_R_hand_cas", mis = "Varus_R_Mis", hit = "Varus_R_Hit" },
        dv = { BaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, RootDuration = 2, VarusRTargetAcquisitionRange = 650, PassiveStacksAdded = 3, TimeBetweenStackAddition = 0.5, VarusRTargetLeashRange = 600, VarusRLeashTimer = 1.75, VarusWDebuffDuration = 6, VarusWMaxStacks = 3, PassiveStacks = 3, Effect1Amount = { 150, 150, 250, 350, 350, 350, 350 }, Effect2Amount = 2, Effect3Amount = 650, Effect4Amount = 3, Effect5Amount = 0.5, Effect6Amount = 600, Effect7Amount = 1.75 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 1 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Varus_VarusR_OnCast", mis = "sfx_Varus_VarusRMissile_OnMissileLaunch", hit = "sfx_Varus_VarusRMissile_hit" },
        vo = "vo_Varus_VarusR_cast3D",
        fire = function(T, ctx)
            T.state().p.infected = {}
            T.launch(ctx, { range = ctx.sp.range, speed = ctx.sp.speed, width = ctx.sp.width, height = 60, onArrive = function(T, c, e)
                if e.isGrid then return end
                T.vfx("Varus_R_Hit_Flash", { follow = e, height = T.midHeight(e) })
                VA.infect(T, c, e)
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { blight = {}, hail = {}, chains = {}, infected = {}, wEmp = 0 } end,
        asBonus = function(T)
            local pv = T.state().p.pv
            if not pv then return 0 end
            return pv.champ and T.calc(D.passive, "ChampionAS", 1) or T.calc(D.passive, "MinionAS", 1)
        end,
        adBonus = function(T)
            local pv = T.state().p.pv
            if not pv then return 0 end
            return T.calc(D.passive, pv.champ and "ChampionAD" or "MinionAD", 1)
        end,
        ap = function(T)
            local pv = T.state().p.pv
            if not pv then return 0 end
            return (pv.champ and D.passive.dv.AStoAPChampion or D.passive.dv.AStoAPMinion) * T.bonusAs()
        end,
        speedMult = function(T) return T.state().p.q and (1 + D.Q.dv.MoveSpeedMod) or 1 end,
        noCast = function(T, key)   -- mid-draw only Blighted Quiver, in the first 0.85 s (the wiki)
            local q = T.state().p.q
            return q ~= nil and not (key == "W" and q.f < T.frames(0.85))
        end,
        noAttack = function(T) return T.state().p.q ~= nil end,
        onKill = function(T, player, npc)
            local p = T.state().p
            local champ = npc ~= nil and T.isChampion(npc)
            if p.pv and p.pv.champ and not champ then p.pv.left = math.max(p.pv.left, T.frames(T.calc(D.passive, "ASDuration", 1))); return end
            T.vfxStop(p.pv and p.pv.fx)
            p.pv = { champ = champ, left = T.frames(T.calc(D.passive, "ASDuration", 1)),
                     fx = T.vfx(champ and "Varus_Passive" or "Varus_Passive_Minion", { model = true, track = T.calc(D.passive, "ASDuration", 1) }) }
            T.play("sfx_Varus_VarusPassiveBuffDisplay_OnBuffActivate", 0.6)
            T.recache()
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid or T.rank("W") == 0 or not T.validTarget(t) then return end
            T.damage(player, t, T.calc(D.W, "OnHitDamage", T.rank("W")), "magic")
            T.play("sfx_Varus_VarusW_hit", 0.5)
            VA.addBlight(T, t)
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.pv then
                p.pv.left = p.pv.left - 1
                if p.pv.left <= 0 then T.vfxStop(p.pv.fx); p.pv = nil; T.recache() end
            end
            if p.wEmp > 0 then
                p.wEmp = p.wEmp - 1
                if p.wEmp <= 0 and not p.q then T.vfxStop(p.wFx); p.wFx = nil end
            end
            local q = p.q
            if q then
                q.f = q.f + 1
                if q.f == q.full then T.vfx("Varus_Q_Channel2", { model = true, track = 2.75 }) end
                if not Input.IsButtonPressed(T.KEYS.Q, player.ControllerIndex) then VA.release(T, player); T.vfxStop(p.wFx); p.wFx = nil
                elseif q.f >= T.frames(D.Q.dv.MaxChannelDuration) then   -- held too long: cancelled, half the mana back
                    p.q = nil
                    T.vfxStop(q.fx)
                    T.vfx("Varus_Q_Expire", { model = true })
                    T.play("sfx_Varus_VarusQ_buffdeactivate", 0.7)
                    T.startCd("Q")
                    T.restoreMana(q.cost * D.Q.dv.ManaRefund)
                    T.recache()
                end
            end
            for h, b in pairs(p.blight) do
                b.left = b.left - 1
                if b.left <= 0 or not T.validTarget(b.e) then T.vfxStop(b.fx); p.blight[h] = nil end
            end
            for i = #p.hail, 1, -1 do
                local hl = p.hail[i]
                hl.t = hl.t + 1
                hl.left = hl.left - 1
                local r = T.lu(D.E.radius)
                if hl.t == T.frames(VA.E_DELAY) then
                    T.vfx("Varus_E_AOE_Mini", { pos = hl.pos })
                    hl.fx = T.vfx("Varus_E_Circle_Green", { pos = hl.pos, track = D.E.dv.GroundDuration })
                    for _, e in ipairs(T.enemiesNear(hl.pos, r)) do
                        if not e.isGrid then T.hit(hl.ctx, e); VA.detonate(T, e) end
                    end
                end
                if hl.t >= T.frames(VA.E_DELAY) and hl.t % 6 == 0 then
                    for _, e in ipairs(T.enemiesNear(hl.pos, r)) do
                        if not e.isGrid then T.slow(e, -T.val(D.E.dv.SlowPercent, hl.ctx.rank), 0.25) end
                    end
                end
                if hl.left <= 0 then table.remove(p.hail, i) end
            end
            for i = #p.chains, 1, -1 do
                local c = p.chains[i]
                c.left = c.left - 1
                c.add = c.add + 1
                if c.add >= T.frames(D.R.dv.TimeBetweenStackAddition) and c.added < D.R.dv.PassiveStacksAdded then
                    c.add = 0
                    c.added = c.added + 1
                    VA.addBlight(T, c.e)
                end
                if c.hop then
                    c.hop = c.hop - 1
                    if c.hop <= 0 then
                        c.hop = nil
                        if T.validTarget(c.e) then
                            for _, x in ipairs(T.enemiesNear(c.e.Position, T.lu(D.R.dv.VarusRTargetAcquisitionRange))) do
                                if not x.isGrid and not p.infected[GetPtrHash(x)] then
                                    T.vfx("Varus_R_secondary_beam", { pos = c.e.Position, dir = T.dirTo(c.e.Position, x.Position) })
                                    VA.infect(T, c.ctx, x)
                                end
                            end
                        end
                    end
                end
                if c.left <= 0 and not c.hop then table.remove(p.chains, i) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.blight, p.hail, p.chains, p.infected = {}, {}, {}, {}
            if p.q then T.vfxStop(p.q.fx); p.q = nil; T.startCd("Q"); T.recache() end
        end,
    },
}) D = kit.def
