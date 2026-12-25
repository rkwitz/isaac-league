-- Lucian. Numbers from ../reference/league/lucian (scripts/champ_info.py lucian), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...


local D

local LU = {}
LU.SHOT_DELAY = 0.15                 -- guess: the second Lightslinger shot follows the first by this much
LU.W_RANGE, LU.W_SPEED = 900, 1600   -- LucianWMissile
LU.W_BLAST = 200                     -- VisionBubbleSize: the burst's reach
LU.R_RANGE, LU.R_SPEED, LU.R_WIDTH = 1200, 2800, 110   -- LucianRMissile

-- Ardent Blaze's mark: damaging a marked enemy gives the move speed
function LU.markHit(T, e)
    local p = T.state().p
    local m = p.marks[GetPtrHash(e)]
    if not m then return end
    local r = math.max(1, T.rank("W"))
    T.buff("Wms", { ms = T.val(D.W.dv.MoveSpeedAmount, r) / 100, seconds = D.W.dv.BuffDuration })
    if not p.wBufFx then p.wBufFx = T.vfx("Lucian_W_Buf_Self", { model = true, track = D.W.dv.BuffDuration }) end
    T.play("sfx_Lucian_LucianWSelfBuff_buffactivate", 0.4)
end

-- Lightslinger shots take time off Relentless Pursuit
function LU.refund(T, e)
    local st = T.state().s.E
    if st.cd > 0 then
        st.cd = math.max(0, st.cd - T.frames(T.isChampion(e) and D.E.dv.CDRefundChampion or D.E.dv.CDRefundBase))
    end
end

function LU.lslFx(T, on)
    local p = T.state().p
    if on and not p.pFx then
        p.pFx = T.vfx("Lucian_P_buf", { model = true, bone = "Buffbone_Cstm_Lightgun", track = D.passive.dv.PassiveDuration })
        p.pFx2 = T.vfx("Lucian_P_buf_Right", { model = true, bone = "Buffbone_Cstm_Darkgun", track = D.passive.dv.PassiveDuration })
    elseif not on and p.pFx then
        T.vfxStop(p.pFx); T.vfxStop(p.pFx2)
        p.pFx, p.pFx2 = nil, nil
    end
end

function LU.endR(T)
    local p = T.state().p
    if not p.r then return end
    p.r = nil
    T.state().s.R.recast = nil
    local ch = T.state().channel
    if ch and ch.key == "R" then T.endChannel("done") end
end

local kit = T.define("lucian", {
    base = { hp = 641, hpLvl = 100, regen = 3.75, regenLvl = 0.65, ad = 60, adLvl = 2.9, armor = 28, armorLvl = 4.2, mr = 33, mrLvl = 1.1, ms = 335, range = 500, as = 0.638, asLvl = 0.025, windupOffset = -0.15 },
    mana = { 320, 43, 1.4, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "lucian_idle1", run = "lucian_run1", death = "lucian_death", runSpeed = 286.7,   -- the run clip's own speed (feet) x skin scale
        spawn = "lucian_recall_winddown",   -- played in the recall arrival beam
        len = {
            lucian_attack1 = 1.57, lucian_attack1_fast = 1.57, lucian_attack2 = 1.57, lucian_attack2_fast = 1.57,
            lucian_buffbones = 0.07, lucian_channel = 1, lucian_channel_windup = 1, lucian_crit1 = 1.57,
            lucian_crit1_fast = 1.57, lucian_crit2 = 1.57, lucian_crit2_fast = 1.57, lucian_dance2 = 8.7,
            lucian_death = 2.67, lucian_idle1 = 2, lucian_idle2 = 3.33, lucian_idle3 = 6.7,
            lucian_idle_in = 1.03, lucian_idle_ready = 1.03, lucian_idle_readyout = 3, lucian_joke = 6.03,
            lucian_laugh = 4.6, lucian_npe_spawn = 2.47, lucian_passive = 1.57, ["lucian_passive_-180"] = 1.57,
            ["lucian_passive_-90"] = 1.57, lucian_passive_180 = 1.57, lucian_passive_90 = 1.57, lucian_passive_crit = 1.8,
            lucian_passive_override = 0.03, lucian_recall_loop = 1.03, lucian_recall_winddown = 1.7, lucian_recall_windup = 1.67,
            lucian_run1 = 0.97, lucian_run1_in = 0.97, lucian_run2 = 1.37, lucian_run2_in = 1.27,
            lucian_run3 = 1, lucian_spell1 = 1.67, lucian_spell2 = 1.33, ["lucian_spell2_-180"] = 1,
            ["lucian_spell2_-90"] = 1, lucian_spell2_0 = 1.03, lucian_spell2_180 = 1, lucian_spell2_90 = 1,
            lucian_spell3 = 1.23, ["lucian_spell3_-180"] = 1.23, ["lucian_spell3_-90"] = 1.23, lucian_spell3_180 = 1.23,
            lucian_spell3_90 = 1.23, ["lucian_spell4_-180"] = 0.97, ["lucian_spell4_-90"] = 0.97, lucian_spell4_0 = 0.97,
            lucian_spell4_180 = 0.97, lucian_spell4_90 = 0.97, lucian_spell4_arms = 0.43, ["lucian_spell4_idle_-180"] = 2,
            ["lucian_spell4_idle_-90"] = 2, lucian_spell4_idle_0 = 2, lucian_spell4_idle_180 = 2.03, lucian_spell4_idle_90 = 2,
            lucian_taunt = 6.5,
        },
        impact = { lucian_attack1 = 8, lucian_attack2 = 8, lucian_crit1 = 8, lucian_crit2 = 8 },   -- castFrame
    },
    attack = {
        anims = { "lucian_attack1", "lucian_attack2" }, crit = "lucian_crit2",
        snd = { "sfx_Lucian_LucianBasicAttack", "sfx_Lucian_LucianBasicAttack2" },
        missile = { vfx = "Lucian_AA_mis", speed = 2800 },
        hit = "Lucian_AA_tar", critHit = "Lucian_AA_tar_Crit",
    },
    -- Lightslinger: after an ability, his next attack within 3.5 s fires a second shot for TotalDamage physical
    -- (50/55/60% AD by level; it can crit). Each Lightslinger shot takes 1 s off Relentless Pursuit (2 s on champions).
    -- Vigilance: when an enemy champion within 1000 is immobilized, his next 2 attacks within 6 s add
    -- PassiveTotalDamage magic. With no allies, a boss being frozen near him is what sets it off.
    passive = {
        name = "Lightslinger",
        dv = { PassiveDuration = 3.5, PassiveDamageBase = 5, OnhitPassiveDuration = 6, NumAuto = 2, MaxAutos = 4, CCRange = 1000 },
        calc = {
            TotalDamage = function(T, v, c) return (T.breakpoints(0.5, 0, { { 7, 0, 0.05 }, { 13, 0, 0.05 } })) * T.totalAd() end,
            CritDamage = function(T, v, c) return (c("TotalDamage")) * ((1.75 + 1 * (T.critDamage() - 0.75))) end,
            MinionDamage = function(T, v, c) return 1 * T.totalAd() end,
            MinionCritDamage = function(T, v, c) return (c("MinionDamage")) * ((1.75 + 1 * (T.critDamage() - 0.75))) end,
            PassiveTotalDamage = function(T, v, c) return v("PassiveDamageBase") + 0.15 * T.totalAd() end,
        },
        ready = function(T) return (T.state().p.lsl or 0) > 0 end,
        text = function(T) local n = T.state().p.vig or 0; return n > 0 and tostring(n) or "" end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Piercing Light: after a 0.35 s windup, a beam 1000 long and 100 wide, TotalDamage physical to all in it
    Q = {
        name = "Piercing Light", spell = "LucianQ",
        kind = "line",
        cd = { 10, 9, 8, 7, 6, 5, 5 }, cost = { 48, 56, 64, 72, 80, 90 }, cast = 0.35, anim = "lucian_spell1", range = 1000, width = 65,   -- LucianQ mLineWidth
        vfx = { hit = "Lucian_Q_tar" },
        dv = { BaseDamage = { 50, 90, 130, 170, 210, 250, 290 }, BonusADRatio = 1, Range = 1000, Width = 100, Effect4Amount = 0.41 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("BonusADRatio") * T.bonusAd() end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        snd = { cast = "sfx_Lucian_LucianQ_OnCast", mis = "sfx_Lucian_LucianQLaser_buffactivate", hit = "sfx_Lucian_LucianQTar_hit" },
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            T.vfx("Lucian_Q_laser", { pos = player.Position, dir = ctx.dir, height = 50 })
            for _, e in ipairs(T.inLine(player.Position, ctx.dir, T.lu(sp.dv.Range), T.lu(sp.dv.Width) / 2)) do
                if not e.isGrid then T.hit(ctx, e) end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Ardent Blaze: a shot (1600) out to 900 that bursts on the first enemy or at the end, TotalDamage magic within 200,
    -- marking for 6 s; damaging a marked enemy gives him MoveSpeedAmount% move speed for 1 s
    W = {
        name = "Ardent Blaze", spell = "LucianW",
        kind = "line",
        cd = { 15, 14, 13, 12, 11, 10, 10 }, cost = 60, cast = 0.25, anim = "lucian_spell3", range = LU.W_RANGE, width = 55, speed = LU.W_SPEED,
        vfx = { mis = "Lucian_W_mis", hit = "Lucian_W_tar" },
        dv = { BaseDamage = { 40, 75, 110, 145, 180, 215, 250 }, MoveSpeedAmount = { 55, 60, 65, 70, 75, 80, 85 }, BuffDuration = 1, VisionBubbleSize = 200, VisionBubbleDuration = 1, DebuffDuration = 6, DebuffMarkerDuration = 1, ImpactRangeCheck = 700, Effect1Amount = { 75, 75, 110, 145, 180, 215, 215 }, Effect2Amount = { 55, 60, 65, 70, 75, 80, 85 }, Effect3Amount = 900, Effect5Amount = 1, Effect6Amount = 200, Effect7Amount = 1, Effect8Amount = 6, Effect9Amount = 1, Effect10Amount = 700 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.9 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Lucian_LucianW_OnCast", mis = "sfx_Lucian_LucianWMissile_OnMissileLaunch", hit = "sfx_Lucian_LucianWDamage_buffactivate" },
        vo = "vo_Lucian_LucianW_cast3D",
        burst = function(T, ctx, pos)
            local sp, p = ctx.sp, T.state().p
            T.vfx("Lucian_W_blowup", { pos = pos })
            T.play("sfx_Lucian_LucianWBlowup_buffdeactivate", 0.7)
            for _, e in ipairs(T.enemiesNear(pos, T.lu(LU.W_BLAST))) do
                if not e.isGrid then
                    T.hit(ctx, e)
                    if T.validTarget(e) then
                        local h = GetPtrHash(e)
                        if p.marks[h] then T.vfxStop(p.marks[h].fx) end
                        p.marks[h] = { e = e, left = T.frames(sp.dv.DebuffDuration),
                            fx = T.vfx(T.isChampion(e) and "Lucian_W_Tar_Champ" or "Lucian_W_Mark", { follow = e, height = T.midHeight(e), track = sp.dv.DebuffDuration }) }
                    end
                end
            end
        end,
        fire = function(T, ctx)
            local sp = ctx.sp
            local m = T.launch(ctx, { range = sp.range, speed = sp.speed, width = sp.width, height = 50,
                onArrive = function(T, c, e) sp.burst(T, c, e.Position) end })
            m.onEnd = function(T, c, pos) sp.burst(T, c, pos) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Relentless Pursuit: a dash (1350) toward the cursor, 200 to 425; it resets his attack
    E = {
        name = "Relentless Pursuit", spell = "LucianE",
        kind = "line",
        cd = { 16, 16, 15.5, 15, 14.5, 14, 13.5 }, cost = { 32, 24, 16, 8, 0, 0 }, cast = 0, anim = "lucian_spell2_0", range = 425, width = 50,
        dv = { CDRefundBase = 1, CDRefundChampion = 2, MaxDistance = 425, MinDistance = 200, DashSpeed = 1350, Effect1Amount = 1, Effect2Amount = 2, Effect3Amount = 425, Effect4Amount = 200, Effect5Amount = 1350 },
        snd = { cast = "sfx_Lucian_LucianE_OnCast", mis = false, hit = false },
        vo = "vo_Lucian_LucianE_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local d = math.max(sp.dv.MinDistance, math.min(sp.dv.MaxDistance, player.Position:Distance(ctx.aim) / T.lu(1)))
            local trail = T.vfx("Lucian_E_cas_trail", { model = true, track = 1 })
            T.playAction("lucian_spell2_0", 1, ctx.dir, true)
            T.dash(ctx, player.Position + ctx.dir * T.lu(d), sp.dv.DashSpeed, { onEnd = function(T)
                T.vfxStop(trail)
                T.resetAttack()
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- The Culling: TotalNumShots shots (22, more with crit) over 3 s in one direction, each (2800, 110 wide, 1200) hitting
    -- the first enemy for DamagePerBullet physical. He can move and dash meanwhile; recast after 0.75 s stops it.
    R = {
        name = "The Culling", spell = "LucianR",
        kind = "line",
        cd = { 10, 110, 100, 90, 10, 10, 10 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0, range = LU.R_RANGE, width = LU.R_WIDTH,
        vfx = { hit = "Lucian_R_tar" },
        dv = { BaseDamage = { 0, 15, 30, 45, 60, 75, 90 }, DamageADRatio = 0.25, DamageAPRatio = 0.15, CritValueMod = 1, PercentDamageAmpToMinions = 200, NumShots = 22, Duration = 3, RecastLockout = 0.75, RangeCheck = 1050, VisionBubbleRadius = 100, VisionBubbleDuration = 1 },
        calc = {
            DamagePerBullet = function(T, v, c) return v("BaseDamage") + v("DamageADRatio") * T.totalAd() + v("DamageAPRatio") * T.ap() end,
            TotalDamage = function(T, v, c) return (c("TotalNumShots")) * ((v("BaseDamage") + v("DamageADRatio") * T.totalAd() + v("DamageAPRatio") * T.ap())) end,
            TotalNumShots = function(T, v, c) return ((1 + (v("CritValueMod") * T.crit()) * ((1 * (1 + T.critDamage()) + -1)))) * (v("NumShots")) end,
        },
        dmg = { calc = "DamagePerBullet", type = "physical" },
        snd = { cast = "sfx_Lucian_LucianR_OnCast", mis = false, hit = "sfx_Lucian_LucianRTar_hit" },
        vo = "vo_Lucian_LucianR_cast3D",
        fire = function(T, ctx)
            local sp = ctx.sp
            local secs = sp.dv.Duration
            local n = math.floor(T.calc(sp, "TotalNumShots", ctx.rank) + 0.5)
            T.state().p.r = { ctx = ctx, dir = ctx.dir, t = 0, total = T.frames(secs), shots = n, fired = 0, hand = 0 }
            T.play("sfx_Lucian_LucianR_OnBuffActivate", 0.6)
            T.channel({ key = "R", seconds = secs, anim = "lucian_spell4_0", face = ctx.dir, onEnd = function(T, ch, reason)
                if reason ~= "done" then LU.endR(T) end
            end })
            T.state().s.R.recast = { left = T.frames(secs), text = "R", onExpire = function(T) LU.endR(T) end }
        end,
        recast = function(T, rc, player, aim)
            local r = T.state().p.r
            if not r or r.t < T.frames(D.R.dv.RecastLockout) then return false end
            LU.endR(T)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { lsl = 0, vig = 0, vigLeft = 0, shots = {}, marks = {}, frozen = {} } end,
        onCast = function(T, ctx)
            local p = T.state().p
            p.lsl = T.frames(D.passive.dv.PassiveDuration)
            LU.lslFx(T, true)
        end,
        attackAnim = function(T, n, player, t)
            if (T.state().p.lsl or 0) > 0 and not t.isGrid then return "lucian_passive", "sfx_Lucian_LucianPassiveAttack" end
        end,
        onAutoHit = function(T, player, t, dealt, crit)
            if t.isGrid then return end
            local p = T.state().p
            LU.markHit(T, t)
            if p.vig > 0 then
                p.vig = p.vig - 1
                T.damage(player, t, T.calc(D.passive, "PassiveTotalDamage", 1), "magic")
                T.vfx("Lucian_P_Ally_Passive", { follow = t, height = T.midHeight(t) })
                if p.vig <= 0 then T.vfxStop(p.vFx); p.vFx = nil end
            end
            if p.lsl > 0 then   -- the second shot
                p.lsl = 0
                LU.lslFx(T, false)
                LU.refund(T, t)
                p.shots[#p.shots + 1] = { e = t, wait = T.frames(LU.SHOT_DELAY), crit = crit }
            end
        end,
        onSpellHit = function(T, ctx, e) if not e.isGrid then LU.markHit(T, e) end end,
        tick = function(T, player)
            local p = T.state().p
            if p.lsl > 0 then
                p.lsl = p.lsl - 1
                if p.lsl <= 0 then LU.lslFx(T, false); T.play("sfx_Lucian_LucianPSoundOnly_buffdeactivate", 0.4) end
            end
            if p.wBufFx and not T.hasBuff("Wms") then T.vfxStop(p.wBufFx); p.wBufFx = nil end
            for i = #p.shots, 1, -1 do
                local s = p.shots[i]
                s.wait = s.wait - 1
                if s.wait <= 0 then
                    table.remove(p.shots, i)
                    if T.validTarget(s.e) then
                        local c = { key = "P", sp = D.passive, rank = 1, player = player, dir = T.dirTo(player.Position, s.e.Position), hits = {} }
                        local dmg = T.calc(D.passive, s.crit and "CritDamage" or "TotalDamage", 1)
                        T.play("sfx_Lucian_LucianPassiveShot_OnMissileLaunch", 0.6)
                        T.launch(c, { target = s.e, speed = 2800, vfx = s.crit and "Lucian_AA_mis_Crit" or "Lucian_AA_mis", height = 50,
                            onArrive = function(T, cc, e)
                                T.damage(player, e, dmg, "physical")
                                T.vfx(s.crit and "Lucian_AA_tar_Crit" or "Lucian_AA_tar", { follow = e, height = T.midHeight(e) })
                                T.play("sfx_Lucian_LucianPassiveShot_OnHit", 0.6)
                                LU.markHit(T, e)
                                LU.refund(T, e)
                            end })
                    end
                end
            end
            for h, m in pairs(p.marks) do
                m.left = m.left - 1
                if m.left <= 0 or not T.validTarget(m.e) then T.vfxStop(m.fx); p.marks[h] = nil end
            end
            -- Vigilance: a champion near him newly held in place
            local now = {}
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(D.passive.dv.CCRange))) do
                if not e.isGrid and T.isChampion(e) and e:HasEntityFlags(EntityFlag.FLAG_FREEZE) then
                    local h = GetPtrHash(e)
                    now[h] = true
                    if not p.frozen[h] then
                        p.vig, p.vigLeft = D.passive.dv.NumAuto, T.frames(D.passive.dv.OnhitPassiveDuration)
                        T.vfxStop(p.vFx)
                        p.vFx = T.vfx("Lucian_P_Ally_Gun_Glow", { model = true, track = D.passive.dv.OnhitPassiveDuration })
                    end
                end
            end
            p.frozen = now
            if p.vigLeft > 0 then
                p.vigLeft = p.vigLeft - 1
                if p.vigLeft <= 0 then p.vig = 0; T.vfxStop(p.vFx); p.vFx = nil end
            end
            -- The Culling
            local r = p.r
            if r then
                r.t = r.t + 1
                local due = math.floor(r.shots * r.t / r.total)
                while r.fired < math.min(due, r.shots) do
                    r.fired = r.fired + 1
                    r.hand = 1 - r.hand
                    local side = Vector(-r.dir.Y, r.dir.X) * (r.hand == 0 and 6 or -6)
                    local c = { key = "R", sp = D.R, rank = r.ctx.rank, player = player, dir = r.dir, hits = {} }
                    T.launch(c, { from = player.Position + side, dir = r.dir, range = LU.R_RANGE, speed = LU.R_SPEED, width = LU.R_WIDTH,
                                  vfx = "Lucian_R_mis", height = 50 })
                    if r.fired % 2 == 1 then T.play("sfx_Lucian_LucianRMis_cast", 0.35) end
                end
                if r.t >= r.total then LU.endR(T) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            LU.endR(T)
            for _, m in pairs(p.marks) do T.vfxStop(m.fx) end
            p.marks, p.shots, p.frozen = {}, {}, {}
        end,
    },
}) D = kit.def
