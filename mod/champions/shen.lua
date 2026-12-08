-- Shen. Numbers from ../reference/league/shen (scripts/champ_info.py shen), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local SH = {}
SH.LEASH = 2250              -- the blade blinks back within this of him (bin LeashPreferredResultDistance)
SH.Q_WIDTH, SH.Q_SPEED, SH.Q_MAX, SH.Q_ACCEL = 80, 2000, 5000, 2000   -- wiki/bin: 2000 accelerating 2000/s to 5000
SH.Q_RANGE = 75              -- wiki: empowered attacks gain 75 range
SH.Q_AS = 0.5                -- wiki: +50% attack speed after a champion hit
SH.W_RADIUS = 350
SH.E_MIN, SH.E_MAX, SH.E_SPEED, SH.E_WIDTH = 300, 600, 800, 75   -- wiki: 300-600, 800 + move speed; 150 edge to edge

-- the Spirit Blade lies on the ground where it was last left
function SH.placeBlade(T, pos)
    local p = T.state().p
    if p.blade then T.vfxStop(p.blade.fx) end
    p.blade = { pos = pos, fx = T.vfx("Shen_P_sword_ground", { pos = pos, track = 1e6 }) }
end

-- Ki Barrier: a shield after an ability, 11 s cooldown
function SH.barrier(T)
    local p = T.state().p
    if (p.pCd or 0) > 0 then return end
    p.pCd = T.frames(D.passive.dv.ShieldCooldown)
    T.shield(T.calc(D.passive, "ShieldValue", 1), D.passive.dv.ShieldDuration)
    T.vfx("Shen_P_Shield", { model = true, track = D.passive.dv.ShieldDuration })
    T.play("sfx_Shen_ShenPassiveShield_OnBuffActivate", 0.7)
end

-- Shadow Dash / Twilight Assault damage gives energy back, once a cast
function SH.refund(T, c)
    if c.refunded then return end
    c.refunded = true
    T.restoreMana(T.calc(D.E, "EnergyRefund", 1))
end

local kit = T.define("shen", {
    base = { hp = 610, hpLvl = 99, regen = 8.5, regenLvl = 0.75, ad = 64, adLvl = 3, armor = 34, armorLvl = 4.2, mr = 32, mrLvl = 2.05, ms = 340, range = 125, as = 0.751, asLvl = 0.03, windupOffset = 0 },
    mana = { 400, 0, 10, 0 },   -- Energy: 400, 50 every 5 s
    anims = {
        idle = "shen_idle1", run = "shen_run", death = "shen_death", runSpeed = 353,   -- the run clip's own speed (feet) x skin scale
        len = {
            shen_attack1 = 1.87, shen_attack2 = 1.87, shen_channel = 1.03, shen_channel_windup = 1.03,
            shen_crit = 1.87, shen_dance = 12.5, shen_death = 4.03, shen_idle1 = 1.37,
            shen_idle2 = 4.03, shen_idle3 = 4.03, shen_idle4 = 4.03, shen_idle_in = 2.07,
            shen_laugh = 2.87, shen_passive_attack = 1.03, shen_run = 0.83, shen_spell1 = 0.7,
            shen_spell1_attack1 = 1.7, shen_spell1_attack2 = 1.7, shen_spell1_attack3 = 2.2, shen_spell3 = 1.03,
            shen_spell4 = 3.03, shen_spell4_windup = 0.97, shen_taunt = 4.03, shen_walk = 0.9,
        },
        impact = { shen_attack1 = 8, shen_attack2 = 8, shen_crit = 8 },   -- castFrame
    },
    attack = {
        anims = { "shen_attack1", "shen_attack2" }, crit = "shen_crit",
        snd = { "sfx_Shen_ShenBasicAttack", "sfx_Shen_ShenBasicAttack2" },
        hit = "Shen_BA_tar_blood_01", critHit = "Shen_BA_blood_crit_01",
    },
    greet = "vo_Shen_Move2DStandard",
    killVo = "vo_Shen_Laugh3DGeneral",
    -- Ki Barrier: casting an ability shields him (47-128.6 by level + 13% bonus health) for 2.5 s; 11 s cooldown.
    -- The Spirit Blade lies where it was left (it blinks back if he gets 2250 away); Q and W work from it.
    passive = {
        name = "Ki Barrier",
        dv = { ShieldDuration = 2.5, LeashDistanceThreshold = 3500, LeashPreferredResultDistance = 2250, ShieldCooldown = 11 },
        calc = {
            ShieldCooldownReduction = function(T, v, c) return T.breakpoints(4, 0.235, { { 19, 0.125, 0 } }) end,
            ShieldValue = function(T, v, c) return T.byLevel(47, 128.59) + 0.13 * T.bonusHp() end,
        },
        ready = function(T) return (T.state().p.pCd or 0) <= 0 end,
        cd = function(T) return T.state().p.pCd or 0 end,
        cdTotal = function(T) return T.frames(D.passive.dv.ShieldCooldown) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Twilight Assault: the blade flies back to him (2000 rising to 5000, 160 wide), slowing what it passes 2 s; then
    -- his next 3 attacks in 8 s get +75 range and BaseFlatDamage + BasePercentHealth of max health magic (capped
    -- against non-champions). Through a champion (boss): EmpPercentHealth and +50% attack speed.
    Q = {
        name = "Twilight Assault", spell = "ShenQ",
        kind = "self",
        cd = { 8.75, 8, 7.25, 6.5, 5.75, 5, 5 }, cost = { 140, 130, 120, 110, 100, 90 }, anim = "shen_spell1",
        dv = { QBaseOnHitDamage = 10, QPerLevelOnHitDamage = 6, MonsterAmp = 1, BasePercentDamage = { 1.5, 2, 2.5, 3, 3.5, 4, 4.5 }, NumEnhancedAttacks = 3, SlowPercent = { 25, 25, 30, 35, 40, 45, 50 }, SlowDuration = 2, EnhancedPercentDamage = { 4.5, 5, 5.5, 6, 6.5, 7, 7.5 }, MinionDamageCap = { 100, 120, 140, 160, 180, 200, 220 }, AttackBuffDuration = 8, SteroidAS = 50 },
        calc = {
            BaseFlatDamage = function(T, v, c) return T.breakpoints(10, 0, { { 4, 0, 6 }, { 7, 0, 6 }, { 10, 0, 6 }, { 13, 0, 6 }, { 16, 0, 6 } }) end,
            BasePercentHealth = function(T, v, c) return (v("BasePercentDamage") + 0.015 * T.ap()) * (0.01) end,
            EmpPercentHealth = function(T, v, c) return (v("EnhancedPercentDamage") + 0.02 * T.ap()) * (0.01) end,
        },
        pct = { BasePercentHealth = true, EmpPercentHealth = true },
        snd = { cast = "sfx_Shen_ShenQ_OnCast", mis = "sfx_Shen_ShenQMissile_OnMissileLaunch", hit = false },
        fire = function(T, ctx)
            local p = T.state().p
            local b = p.blade
            if not b then return end
            T.vfxStop(b.fx)
            p.blade = nil
            p.qm = { pos = b.pos, speed = SH.Q_SPEED, rank = ctx.rank, hits = {}, strong = false,
                fx = T.vfx("Shen_Q_mis", { pos = b.pos, height = 60, track = 1 }),
                }
            T.vfx("Shen_Q_activate", { model = true })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Spirit's Refuge: primes a 350 zone at the blade; it forms when he walks in (or after 2 s) and lasts 1.75 s,
    -- blocking the hits he'd take inside it
    W = {
        name = "Spirit's Refuge", spell = "ShenW",
        kind = "self",
        cd = { 18.5, 16, 14.5, 13, 11.5, 10, 10 }, cost = 40, anim = "shen_spell1",
        dv = { ZoneDuration = 1.75, ZoneDelay = 2 },
        snd = { cast = "sfx_Shen_ShenW_OnCast", mis = false, hit = false },
        vo = "vo_Shen_ShenW_cast3D",
        fire = function(T, ctx)
            local p = T.state().p
            local pos = p.blade and p.blade.pos or (p.qm and p.qm.pos) or ctx.player.Position
            if p.w then T.vfxStop(p.w.fx) end
            p.w = { pos = pos, wait = T.frames(D.W.dv.ZoneDelay), left = T.frames(D.W.dv.ZoneDuration),
                fx = T.vfx("Shen_W_BufPreCast", { pos = pos, track = D.W.dv.ZoneDelay }) }
            T.vfx("Shen_W_hand_cas", { model = true })
            T.play("sfx_Shen_ShenW_cast_sword", 0.7)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Shadow Dash: dashes 300-600 toward the cursor (800 + move speed), TauntDamage and a 1.5 s taunt (they walk at
    -- him and their shots miss; bosses keep moving) on what he passes; damage refunds energy once
    E = {
        name = "Shadow Dash", spell = "ShenE",
        kind = "custom",
        cd = { 20, 18, 16, 14, 12, 10, 10 }, cost = 150, anim = "shen_spell3", range = SH.E_MAX, width = SH.E_WIDTH,
        dv = { BaseDamage = { 35, 60, 85, 110, 135, 160, 185 }, BonusHPRatio = 0.11, CCDuration = 1.5, DashBonusSpeed = 800, MinimumDistance = 300 },
        calc = {
            EnergyRefund = function(T, v, c) return T.breakpoints(30, 0, { { 4, 0, 10 }, { 12, 0, 10 } }) end,
            TauntDamage = function(T, v, c) return v("BaseDamage") + v("BonusHPRatio") * T.bonusHp() end,
        },
        dmg = { calc = "TauntDamage", type = "physical" },
        snd = { cast = "sfx_Shen_ShenE_OnCast", mis = false, hit = false },
        vo = "vo_Shen_ShenE_cast3D",
        fire = function(T, ctx)
            local player, sp = ctx.player, ctx.sp
            local d = math.max(T.lu(SH.E_MIN), math.min(T.lu(SH.E_MAX), (ctx.aim - player.Position):Length()))
            local to = T.room():GetClampedPosition(player.Position + ctx.dir * d, 20)
            ctx.hits = {}
            local fx = T.vfx("Shen_E_mis", { model = true, dir = ctx.dir, track = 1 })
            T.dash(ctx, to, SH.E_SPEED + T.ms(), { hitPath = true, width = SH.E_WIDTH,
                spec = { dmg = sp.dmg, vfx = { hit = "Shen_E_hit" }, snd = { hit = false },
                    onHit = function(T, c, e)
                        SH.refund(T, c)
                        if T.validTarget(e) then T.state().p.taunt[GetPtrHash(e)] = { e = e, left = T.frames(sp.dv.CCDuration) } end
                    end },
                onEnd = function(T)
                    T.vfxStop(fx)
                    T.play("sfx_Shen_ShenEDash_OnBuffDeactivate", 0.7)
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Stand United: with no allies in Isaac, it lands on himself: a Shield to MaxShield (by missing health, full at
    -- 60% missing) for 5 s, and a 3 s channel (moving ends it) after which the blade blinks to him
    R = {
        name = "Stand United", spell = "ShenR",
        kind = "self",
        cd = { 200, 200, 180, 160, 160, 160, 160 },
        dv = { BaseShieldAmount = { 20, 120, 220, 320, 420, 520, 620 }, ShieldAPRatio = 1.35, MaxShieldThreshold = 0.4, MaxShieldMult = 1.6, ShieldDuration = 5, ChannelDuration = 3 },
        calc = {
            Shield = function(T, v, c) return v("BaseShieldAmount") + 0.15 * T.bonusHp() + v("ShieldAPRatio") * T.ap() end,
            MaxShield = function(T, v, c) return (c("Shield")) * (v("MaxShieldMult")) end,
        },
        snd = { cast = "sfx_Shen_ShenR_OnCast", mis = false, hit = false },
        vo = "vo_Shen_ShenR_cast3D",
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            local mx = T.maxHp()
            local missing = mx > 0 and math.max(0, 1 - T.H.hp / mx) or 0
            local f = math.min(1, missing / (1 - sp.dv.MaxShieldThreshold))
            local amt = T.calc(sp, "Shield", r) * (1 + (sp.dv.MaxShieldMult - 1) * f)
            T.shield(amt, sp.dv.ShieldDuration)
            T.vfx(f >= 1 and "Shen_R_tar_ShieldPowerUp" or "Shen_R_tar_Shield", { model = true, track = sp.dv.ShieldDuration })
            T.play("sfx_Shen_ShenRshield_OnBuffActivate", 0.8)
            local start = player.Position
            local fx = T.vfx("Shen_R_Buf_Teleport", { model = true, track = sp.dv.ChannelDuration })
            T.play("sfx_Shen_ShenRChannelBuffBar_OnBuffActivate", 0.6)
            T.channel({ seconds = sp.dv.ChannelDuration, anim = "shen_channel", key = "StandUnited", face = ctx.dir,
                onTick = function(T, ch)
                    if player.Position:Distance(start) > 6 then T.endChannel("moved") end
                end,
                onEnd = function(T, ch, reason)
                    T.vfxStop(fx)
                    T.play("sfx_Shen_ShenRChannelManager_OnBuffDeactivate", 0.6)
                    if reason then return end
                    T.vfx("Shen_R_teleport_arrival", { pos = player.Position })
                    T.play("sfx_Shen_ShenR_foley", 0.7)
                    if T.state().p.blade then SH.placeBlade(T, player.Position) end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { pCd = 0, taunt = {}, qn = 0 } end,
        onCast = function(T, ctx) SH.barrier(T) end,
        range = function(T, player, r) if (T.state().p.qn or 0) > 0 then return r + SH.Q_RANGE end end,
        asBonus = function(T) local p = T.state().p; if (p.qn or 0) > 0 and p.qStrong then return SH.Q_AS end return 0 end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            if (p.qn or 0) > 0 then
                local i = D.Q.dv.NumEnhancedAttacks - p.qn + 1
                return "shen_spell1_attack" .. math.max(1, math.min(3, i)), "sfx_Shen_ShenQAttack"
            end
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            if (p.qn or 0) <= 0 then return end
            p.qn = p.qn - 1
            if p.qn <= 0 then T.vfxStop(p.qFx); p.qFx = nil; T.recache() end
            if t.isGrid then return end
            local r = p.qRank
            local _, mx = T.leagueHp(t)
            local amt = T.calc(D.Q, "BaseFlatDamage", r) + T.calc(D.Q, p.qStrong and "EmpPercentHealth" or "BasePercentHealth", r) * mx
            if not T.isChampion(t) then amt = math.min(amt, T.val(D.Q.dv.MinionDamageCap, r)) end
            T.damage(player, t, amt, "magic")
            T.vfx(p.qStrong and "Shen_Q_hit_tar_empowered" or "Shen_Q_hit_tar", { follow = t, height = T.midHeight(t) })
            T.play(p.qStrong and "sfx_Shen_ShenQAttack_hit_strong" or "sfx_Shen_ShenQAttack_hit_weak", 0.8)
            SH.refund(T, p.qCtx)
        end,
        ignoreHit = function(T, player, amount, flags, source)
            local p = T.state().p
            local w = p.w
            if w and w.wait <= 0 and player.Position:Distance(w.pos) <= T.lu(SH.W_RADIUS) then
                T.vfx("Shen_W_Sound_Block", { model = true })
                T.play("sfx_Shen_ShenW_hit_block", 0.8)
                return true
            end
            local src = source and source.Entity
            local sp = src and src.SpawnerEntity
            return sp ~= nil and p.taunt[GetPtrHash(sp)] ~= nil
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.pCd > 0 then p.pCd = p.pCd - 1 end
            if not p.blade and not p.qm then SH.placeBlade(T, player.Position) end
            if p.blade and p.blade.pos:Distance(player.Position) > T.lu(SH.LEASH) then SH.placeBlade(T, player.Position) end
            -- the blade flying back
            local q = p.qm
            if q then
                local d = player.Position - q.pos
                local len = d:Length()
                local dir = len > 0.01 and d * (1 / len) or Vector(1, 0)
                local step = math.min(T.perFrame(q.speed), len)
                q.speed = math.min(SH.Q_MAX, q.speed + SH.Q_ACCEL / T.FPS)
                for _, e in ipairs(T.inLine(q.pos, dir, step, T.lu(SH.Q_WIDTH))) do
                    local h = GetPtrHash(e)
                    if not e.isGrid and not q.hits[h] then
                        q.hits[h] = true
                        T.slow(e, T.val(D.Q.dv.SlowPercent, q.rank) / 100, D.Q.dv.SlowDuration)
                        T.vfx("Shen_Q_Slow_hit", { follow = e, height = T.midHeight(e) })
                        if T.isChampion(e) then q.strong = true end
                    end
                end
                q.pos = q.pos + dir * step
                T.moveVfx(q.fx, q.pos, dir)
                if p.w then p.w.pos = q.pos end
                if len <= step + player.Size then
                    T.vfxStop(q.fx)
                    p.qm = nil
                    SH.placeBlade(T, player.Position)
                    p.qn, p.qStrong, p.qRank, p.qLeft = D.Q.dv.NumEnhancedAttacks, q.strong, q.rank, T.frames(D.Q.dv.AttackBuffDuration)
                    p.qCtx = {}
                    T.vfxStop(p.qFx)
                    p.qFx = T.vfx(q.strong and "Shen_Q_ready_Strong" or "Shen_Q_ready_Weak", { model = true, track = D.Q.dv.AttackBuffDuration })
                    T.play(q.strong and "sfx_Shen_ShenQBuffStrong_OnBuffActivate" or "sfx_Shen_ShenQBuffWeak_OnBuffActivate", 0.8)
                    T.recache()
                end
            end
            if (p.qn or 0) > 0 then
                p.qLeft = p.qLeft - 1
                if p.qLeft <= 0 then
                    p.qn = 0
                    T.vfxStop(p.qFx); p.qFx = nil
                    T.play("sfx_Shen_ShenQBuffWeak_OnBuffDeactivate", 0.5)
                    T.recache()
                end
            end
            -- Spirit's Refuge
            local w = p.w
            if w then
                if w.wait > 0 then
                    w.wait = w.wait - 1
                    if player.Position:Distance(w.pos) <= T.lu(SH.W_RADIUS) then w.wait = 0 end
                    if w.wait <= 0 then
                        T.vfxStop(w.fx)
                        w.fx = T.vfx("Shen_W_Buf", { pos = w.pos, track = D.W.dv.ZoneDuration })
                        T.vfx("Shen_W_Nova", { pos = w.pos })
                        T.play("sfx_Shen_ShenW_buffactivate_zone", 0.8)
                    end
                else
                    T.moveVfx(w.fx, w.pos, Vector(1, 0))
                    w.left = w.left - 1
                    if w.left <= 0 then
                        T.vfxStop(w.fx)
                        T.vfx("Shen_W_Deactivate", { pos = w.pos })
                        T.play("sfx_Shen_ShenW_buffdeactivate_zone", 0.6)
                        p.w = nil
                    end
                end
            end
            -- taunted enemies walk at him
            for h, tt in pairs(p.taunt) do
                tt.left = tt.left - 1
                if tt.left <= 0 or not T.validTarget(tt.e) then p.taunt[h] = nil
                elseif not tt.e:IsBoss() then
                    local d = player.Position - tt.e.Position
                    if d:Length() > 1 then tt.e.Velocity = d:Resized(math.max(2, tt.e.Velocity:Length())) end
                end
            end
        end,
        newRoom = function(T, player)
            local p = T.state().p
            p.blade, p.qm, p.w, p.taunt = nil, nil, nil, {}
            p.qFx = nil
        end,
    },
}) D = kit.def
