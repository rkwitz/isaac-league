-- Seraphine. Numbers from ../reference/league/seraphine (scripts/champ_info.py seraphine), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local SE = {}
SE.Q_SPEED = 1300                                       -- SeraphineQInitialMissile
SE.E_RANGE, SE.E_SPEED, SE.E_W = 1300, 1200, 70         -- SeraphineEMissile
SE.R_SPEED, SE.R_W = 1600, 160                          -- SeraphineR missile
SE.ECHO_DELAY = 0.35                                    -- the echo goes off this long after the cast (her P_Spell clips)
SE.W_DECAY = 2.5                                        -- Surround Sound's speed fades over the shield's 2.5 s

-- Stage Presence: every third basic ability echoes. Notes: one per cast (League: one per nearby ally; she has none),
-- up to MaxNotes for NoteDuration s; her next attack uses them all, +BonusAARange range and AutoDamage each
function SE.note(T)
    local p, pv = T.state().p, D.passive
    p.notes = math.min(pv.dv.MaxNotes, p.notes + 1)
    p.noteLeft = T.frames(pv.dv.NoteDuration)
    if not p.noteFx then
        p.noteFx = T.vfx("Seraphine_P_Harmony_Notes", { model = true, track = 999 })
        T.play("sfx_Seraphine_SeraphinePassiveNotesBuff_OnBuffActivate", 0.6)
    end
end
function SE.dropNotes(T)
    local p = T.state().p
    p.notes = 0
    if p.noteFx then T.vfxStop(p.noteFx); p.noteFx = nil end
end
-- after a basic ability's cast: count toward the echo; the third one repeats (fn(T, ctx, true)) after ECHO_DELAY
function SE.cast(T, ctx, fn, echoAnim, echoSnd, echoVo)
    local p = T.state().p
    SE.note(T)
    if p.armed then
        p.armed = false
        T.vfxStop(p.armedFx); p.armedFx = nil
        local c = {}
        for k, v in pairs(ctx) do c[k] = v end
        c.hits = nil
        p.echo[#p.echo + 1] = { left = T.frames(SE.ECHO_DELAY), ctx = c, fn = fn, anim = echoAnim, snd = echoSnd, vo = echoVo }
        p.count = 0
        return
    end
    p.count = p.count + 1
    if p.count >= 2 then
        p.armed = true
        p.armedFx = T.vfx("Seraphine_P_Echo_Buf_Armed", { model = true, track = 999 })
        T.play("sfx_Seraphine_SeraphinePEcho_ready_buffactivate_self", 0.6)
    end
end

-- High Note: a note to the point (900) that bursts in 350: ExplosionDamage, up to DamageAmp% more by missing Health
-- (the full amount below ExecuteThreshold)
function SE.q(T, ctx, echo)
    local player, sp, p = ctx.player, D.Q, T.state().p
    local to = ctx.point or T.clamp(player.Position, ctx.aim, sp.range)
    local from = Vector(player.Position.X, player.Position.Y)
    local secs = math.max(0.1, to:Distance(from) / T.lu(SE.Q_SPEED))
    T.play("sfx_Seraphine_SeraphineQInitialMissile_OnMissileLaunch", 0.8)
    T.vfx(echo and "Seraphine_P_Q_Cas" or "Seraphine_Q_Cas", { model = true })
    T.vfx("Seraphine_Q_Mis", { pos = from, targetPos = to, height = 60, track = secs })
    T.vfx("Seraphine_Q_AoE", { pos = to, track = secs })
    p.qLand[#p.qLand + 1] = { at = to, rank = ctx.rank, left = math.max(1, T.frames(secs)) }
end
function SE.qLands(T, player, q)
    local sp = D.Q
    T.vfx("Seraphine_Q_Impact", { pos = q.at })
    T.play("sfx_Seraphine_SeraphineQInitialMissile_OnHitLocation", 0.8)
    local champ, other = false, false
    for _, e in ipairs(T.enemiesNear(q.at, T.lu(sp.radius))) do
        if not e.isGrid and T.validTarget(e) then
            local hp, mx = T.leagueHp(e)
            local missing = 1 - hp / math.max(1, mx)
            local amp = math.min(1, missing / (1 - sp.dv.ExecuteThreshold)) * sp.dv.DamageAmp / 100
            T.damage(player, e, T.calc(sp, "ExplosionDamage", q.rank) * (1 + amp), "magic", true)
            local c = T.isChampion(e)
            T.vfx((c and "Seraphine_Q_Tar" or "Seraphine_Q_Tar_Minion") .. (amp >= sp.dv.DamageAmp / 100 * 0.99 and "_Crit" or ""), { follow = e, height = T.midHeight(e) })
            if c then champ = true else other = true end
        end
    end
    if champ then T.play("sfx_Seraphine_SeraphineQ_hit_champ", 0.8) end
    if other then T.play("sfx_Seraphine_SeraphineQ_hit_minion", 0.7) end
end

-- Surround Sound: ShieldValueSeraphine for ShieldDuration s and WMSBonusTotal fading speed; cast while shielded she
-- also restores WMissingHPHeal% missing Health after WHealSplitDelay s
function SE.w(T, ctx, echo)
    local player, sp, p = ctx.player, D.W, T.state().p
    local shielded = T.H.shield > 0
    T.vfx(echo and "Seraphine_P_W_Cas" or "Seraphine_W_Cas", { model = true })
    T.vfx("Seraphine_W_Buf_Ground", { pos = player.Position })
    if p.wSh then T.vfxStop(p.wSh.fx) end
    p.wSh = { sh = T.shield(T.calc(sp, "ShieldValueSeraphine", ctx.rank), sp.dv.ShieldDuration),
              fx = T.vfx("Seraphine_W_Buf", { model = true, track = sp.dv.ShieldDuration }) }
    T.play("sfx_Seraphine_SeraphineWShield_buffactivate", 0.8)
    T.buff("SurroundSound", { ms = T.calc(sp, "WMSBonusTotal", ctx.rank), seconds = SE.W_DECAY, decay = true })
    if shielded then
        T.play("sfx_Seraphine_SeraphineW2Warning_OnBuffActivate", 0.7)
        p.wHeal = { left = T.frames(sp.dv.WHealSplitDelay), rank = ctx.rank,
            fx = T.vfx("Seraphine_W_Heal_AoE_Indicator", { model = true, track = sp.dv.WHealSplitDelay }) }
    end
end

-- Beat Drop: a wave (1300 at 1200) through everything: FinalDamage and a SlowValue% slow; already slowed: Rooted;
-- already held: Stunned
function SE.e(T, ctx, echo)
    local player, sp = ctx.player, D.E
    T.play("sfx_Seraphine_SeraphineEMissile_OnMissileLaunch", 0.8)
    T.vfx(echo and "Seraphine_P_E_Cas" or "Seraphine_E_Cas", { model = true })
    T.vfx("Seraphine_E_Cas_Hands", { model = true })
    local c = { key = "E", sp = sp, rank = ctx.rank, player = player, dir = ctx.dir, hits = {} }
    T.launch(c, { dir = ctx.dir, range = SE.E_RANGE, speed = SE.E_SPEED, width = SE.E_W, pierce = true, height = 50, vfx = "Seraphine_E_Mis",
        spec = { onHit = function(T, cc, e)
            if e.isGrid or not T.validTarget(e) then return end
            local held = e:HasEntityFlags(EntityFlag.FLAG_FREEZE)
            local slowed = e:HasEntityFlags(EntityFlag.FLAG_SLOW)
            T.damage(player, e, T.calc(sp, "FinalDamage", ctx.rank), "magic", true)
            T.play("sfx_Seraphine_SeraphineEMissile_OnHit", 0.8)
            if not T.validTarget(e) then return end
            local secs = T.val(sp.dv.SlowDuration, ctx.rank)
            if held then
                T.stun(e, secs)
                T.vfx("Seraphine_E_Passive_Stun_Mark_Activate", { follow = e, height = T.midHeight(e) * 2, track = secs })
                T.play("sfx_Seraphine_SeraphineEStun_OnBuffActivate", 0.8)
            elseif slowed then
                T.root(e, secs)
                T.vfx("Seraphine_E_Tar_Root", { follow = e, track = secs })
                T.play("sfx_Seraphine_SeraphineERoot_OnBuffActivate", 0.8)
            else
                T.slow(e, sp.dv.SlowValue / 100, secs)
                T.vfx("Seraphine_E_tar", { follow = e, height = T.midHeight(e) })
            end
        end } })
end

local kit = T.define("seraphine", {
    base = { hp = 570, hpLvl = 95, regen = 6.5, regenLvl = 0.6, ad = 50, adLvl = 3, armor = 26, armorLvl = 4.2, mr = 30, mrLvl = 1.3, ms = 330, range = 525, as = 0.669, asLvl = 0.02, windupOffset = -0.113 },
    mana = { 360, 40, 2.3, 0.19 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "seraphin_idle2", run = "seraphin_run", death = "seraphin_death", runSpeed = 330,   -- she glides: the run clip plays at her own speed
        spawn = "seraphin_respawn",   -- played in the recall arrival beam
        len = {
            seraphin_attack1 = 2.37, seraphin_attack1_to_idle = 0.57, seraphin_attack1_to_run = 0.63, seraphin_attack2 = 2.37,
            seraphin_channel_loop = 1.03, seraphin_channel_start = 1.03, seraphin_dance = 6.67, seraphin_dance_start = 0.67,
            seraphin_death = 2.7, seraphin_death_loop = 1, seraphin_idle2 = 5.83, seraphin_idle3 = 3.23,
            seraphin_idlein = 4.7, seraphin_joke_loop = 3.5, seraphin_joke_start = 0.83, seraphin_laugh = 3.7,
            seraphin_p_spell1 = 1.03, ["seraphin_p_spell1_-90"] = 1.03, seraphin_p_spell1_180 = 1.03, seraphin_p_spell1_90 = 1.03,
            seraphin_passive_attack1 = 0.77, ["seraphin_passive_attack1_-179"] = 0.77, ["seraphin_passive_attack1_-90"] = 0.77, seraphin_passive_attack1_179 = 0.77,
            seraphin_passive_attack1_90 = 0.77, seraphin_passive_attack1_to_idle = 0.57, seraphin_passive_attack1_to_run = 0.63, seraphin_passive_spell2 = 1,
            seraphin_passive_spell3 = 1.03, ["seraphin_passive_spell3_-179"] = 1.03, ["seraphin_passive_spell3_-90"] = 1.03, seraphin_passive_spell3_179 = 1.03,
            seraphin_passive_spell3_90 = 1.03, seraphin_recall = 8.7, seraphin_respawn = 4.7, seraphin_run = 1.1,
            seraphin_run2 = 7.5, seraphin_run3 = 7.5, seraphin_run4 = 5.43, seraphin_run5 = 3.7,
            seraphin_run6 = 4.83, seraphin_run_homeguard = 1.1, seraphin_run_slow = 1.1, seraphin_runin = 1,
            seraphin_spell1 = 1.03, ["seraphin_spell1_-90"] = 1.03, seraphin_spell1_180 = 1.03, seraphin_spell1_90 = 1.03,
            seraphin_spell1_to_idle = 0.6, seraphin_spell1_to_run = 0.73, seraphin_spell2 = 0.7, seraphin_spell2_to_idle = 0.4,
            seraphin_spell2_to_run = 0.53, seraphin_spell3 = 0.83, ["seraphin_spell3_-180"] = 0.83, ["seraphin_spell3_-90"] = 0.83,
            seraphin_spell3_180 = 0.83, seraphin_spell3_90 = 0.83, seraphin_spell3_to_idle = 0.97, seraphin_spell3_to_run = 0.93,
            ["seraphin_spell3_to_run_-180"] = 0.93, ["seraphin_spell3_to_run_-90"] = 0.93, seraphin_spell3_to_run_180 = 0.93, seraphin_spell3_to_run_90 = 0.93,
            seraphin_spell4 = 0.53, ["seraphin_spell4_-135"] = 0.53, ["seraphin_spell4_-179"] = 0.53, ["seraphin_spell4_-45"] = 0.53,
            ["seraphin_spell4_-90"] = 0.53, seraphin_spell4_135 = 0.53, seraphin_spell4_179 = 0.53, seraphin_spell4_45 = 0.53,
            seraphin_spell4_90 = 0.53, ["seraphin_spell4_cast-135"] = 2.17, ["seraphin_spell4_cast-179"] = 2.17, ["seraphin_spell4_cast-45"] = 2.17,
            ["seraphin_spell4_cast-90"] = 2.17, seraphin_spell4_cast = 2.17, seraphin_spell4_cast135 = 2.17, seraphin_spell4_cast179 = 2.17,
            seraphin_spell4_cast45 = 2.17, seraphin_spell4_cast90 = 2.17, ["seraphin_spell4_to_run-179"] = 0.97, ["seraphin_spell4_to_run-90"] = 0.97,
            seraphin_spell4_to_run = 0.97, seraphin_spell4_to_run179 = 0.97, seraphin_spell4_to_run90 = 0.97, seraphin_taunt = 4.3,
        },
        impact = { seraphin_attack1 = 5, seraphin_attack2 = 5, seraphin_passive_attack1 = 5 },   -- castFrame
    },
    attack = {
        anims = { "seraphin_attack1", "seraphin_attack2" },   -- attackAnim picks (the Note shot too)
        snd = { "sfx_Seraphine_SeraphineBasicAttack", "sfx_Seraphine_SeraphineBasicAttack2" },
        missile = { vfx = "Seraphine_BasicAttack_mis", speed = 1800 },
        hit = "Seraphine_BasicAttack_tar",
    },
    greet = "vo_Seraphine_FirstEncounter3DGeneral",
    killVo = "vo_Seraphine_Kill3DGeneral",
    -- Stage Presence: SE.cast (echo, Notes); attacks spend the Notes (attackAnim / onAutoHit)
    passive = {
        name = "Stage Presence",
        dv = { EchoCastDelay = 0.01, AutoAPRatio = 0.075, MaxNotes = 4, AllyNoteDamagePercent = 0.25, NoteDuration = 6, BonusAARange = 25, DelayBetweenNoteCasts = 0.075, NoteRadius = 100, DelayBetweenNoteCastsDecayRate = 0.95, MinionDamageMultiplier = 1, NoteAPRatio = 0.04 },
        calc = {
            AutoDamage = function(T, v, c) return T.byLevel(4, 25) + v("NoteAPRatio") * T.ap() end,
        },
        ready = function(T) local K = T.state(); return K ~= nil and K.p.armed == true end,
        tip = "League's tooltip text (taken out of the history)",
    },
    Q = {
        name = "High Note", spell = "SeraphineQ",
        kind = "circle",
        cd = { 8, 8, 7.5, 7, 6.5, 6, 6 }, cost = { 60, 70, 80, 90, 100, 100 }, cast = 0.25, anim = "seraphin_spell1", range = 900, radius = 350,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Seraphine_SeraphineQCast_cast3D",
        dv = { BaseDamage = { 35, 60, 85, 110, 135, 160, 185 }, APRatio = 0.4, ExecuteThreshold = 0.25, DamageAmp = 75 },
        calc = {
            ExplosionDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            TotalEmpoweredDamage = function(T, v, c) return (c("ExplosionDamage")) * (1 + v("DamageAmp") / 100) end,
        },
        fire = function(T, ctx)
            T.play("sfx_Seraphine_SeraphineQ_OnCast", 0.9)
            SE.q(T, ctx, false)
            SE.cast(T, ctx, SE.q, "seraphin_p_spell1", "sfx_Seraphine_SeraphineQCastEcho_OnCast", "vo_Seraphine_SeraphineQCastEcho_cast3D")
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    W = {
        name = "Surround Sound", spell = "SeraphineW",
        kind = "self",
        cd = 22, cost = { 70, 75, 80, 85, 90, 90 }, cast = 0.25, castMove = 0, anim = "seraphin_spell2",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Seraphine_SeraphineWCast_cast3D",
        dv = { ShieldDuration = 2.5, ShieldStrength = { 40, 60, 80, 100, 120, 140, 160 }, ShieldAPRatio = 0.2, WMSBonus = 0.2, WMSBonusAPRatio = 0.0002, HasteValueForAllies = 0.4, WMissingHPBase = { 6, 8, 10, 12, 14, 16, 18 }, WHealSplitDelay = 2.5, ShieldAmpForSeraphine = 1 },
        calc = {
            TotalShieldStrength = function(T, v, c) return v("ShieldStrength") + v("ShieldAPRatio") * T.ap() end,
            WMSBonusTotal = function(T, v, c) return v("WMSBonus") + v("WMSBonusAPRatio") * T.ap() end,
            WMissingHPHeal = function(T, v, c) return v("WMissingHPBase") end,
            ShieldValueSeraphine = function(T, v, c) return (c("TotalShieldStrength")) * (v("ShieldAmpForSeraphine")) end,
        },
        pct = { WMSBonusTotal = true },
        fire = function(T, ctx)
            T.play("sfx_Seraphine_SeraphineW_OnCast", 0.9)
            SE.w(T, ctx, false)
            SE.cast(T, ctx, SE.w, "seraphin_passive_spell2", "sfx_Seraphine_SeraphineWCastEcho_OnCast", "vo_Seraphine_SeraphineWCastEcho_cast3D")
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    E = {
        name = "Beat Drop", spell = "SeraphineE",
        kind = "custom",
        cd = { 11, 11, 10.5, 10, 9.5, 9, 9 }, cost = 60, cast = 0.25, castMove = 0, anim = "seraphin_spell3", range = SE.E_RANGE, width = SE.E_W,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Seraphine_SeraphineECast_cast3D",
        dv = { BaseDamage = { 40, 70, 100, 130, 160, 190, 220 }, APRatio = 0.5, SlowValue = 99, SlowDuration = { 1, 1.1, 1.2, 1.3, 1.4, 1.5, 1.6 }, MinionDamageMod = 0.7 },
        calc = {
            FinalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            T.play("sfx_Seraphine_SeraphineE_OnCast", 0.9)
            SE.e(T, ctx, false)
            SE.cast(T, ctx, SE.e, "seraphin_passive_spell3", "sfx_Seraphine_SeraphineECastEcho_OnCast", "vo_Seraphine_SeraphineECastEcho_cast3D")
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Encore: a wave (1200 at 1600, 160 wide) through everything: R1TotalDamage and a RChannelDuration s Charm;
    -- each champion it strikes carries it RRange further
    R = {
        name = "Encore", spell = "SeraphineR",
        kind = "custom",
        cd = { 160, 160, 140, 120, 120, 120, 120 }, cost = 100, cast = 0.5, anim = "seraphin_spell4_cast", range = 1200, width = SE.R_W,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Seraphine_SeraphineR_cast3D", voChance = 1,
        dv = { RChannelDuration = { 1, 1.25, 1.5, 1.75, 2, 2.25, 2.5 }, R1BaseDamage = { 100, 150, 200, 250, 300, 350, 400 }, R1APRatio = 0.4, RRange = 1200, RMinSlow = -0.4, RMaxSlow = -0.99 },
        calc = {
            R1TotalDamage = function(T, v, c) return v("R1BaseDamage") + v("R1APRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local player, sp, r = ctx.player, ctx.sp, ctx.rank
            T.play("sfx_Seraphine_SeraphineR_OnCast", 0.9)
            T.play("sfx_Seraphine_SeraphineR_OnMissileLaunch", 0.8)
            T.vfx("Seraphine_R_Cas", { model = true })
            T.vfx("Seraphine_R_Cas_Speakers", { model = true })
            SE.note(T)
            ctx.hits = {}
            local m
            m = T.launch(ctx, { dir = ctx.dir, range = sp.dv.RRange, speed = SE.R_SPEED, width = SE.R_W, pierce = true, height = 60, vfx = "Seraphine_R_mis",
                spec = { onHit = function(T, c, e)
                    if e.isGrid or not T.validTarget(e) then return end
                    T.damage(player, e, T.calc(sp, "R1TotalDamage", r), "magic", true)
                    T.vfx("Seraphine_R_Tar_Enemy", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Seraphine_SeraphineR_hit", 0.8)
                    if T.isChampion(e) then
                        m.left = m.left + T.lu(sp.dv.RRange)
                        T.vfx("Seraphine_R_Speakers_Recast", { follow = e, height = T.midHeight(e) })
                    end
                    if T.validTarget(e) then
                        local secs = T.val(sp.dv.RChannelDuration, r)
                        T.charm(e, secs)
                        T.vfx("Seraphine_R_Charm", { follow = e, height = T.midHeight(e) * 2, track = secs })
                        T.play("sfx_Seraphine_SeraphineRCharm_hit", 0.7)
                    end
                end } })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { notes = 0, noteLeft = 0, count = 0, armed = false, echo = {}, qLand = {} } end,
        range = function(T, player, r) local p = T.state().p; if p.notes > 0 then return r + p.notes * D.passive.dv.BonusAARange end end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            p.noteShot = p.notes
            if p.notes > 0 then return "seraphin_passive_attack1", "sfx_Seraphine_SeraphinePassiveAttack" end
            local i = n % 2 + 1
            T.vo(i == 1 and "vo_Seraphine_SeraphineBasicAttack_cast3D" or "vo_Seraphine_SeraphineBasicAttack2_cast3D", 0.1)
            return i == 1 and "seraphin_attack1" or "seraphin_attack2", i == 1 and "sfx_Seraphine_SeraphineBasicAttack" or "sfx_Seraphine_SeraphineBasicAttack2"
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            local n = p.noteShot or 0
            p.noteShot = 0
            if n <= 0 or t.isGrid or not T.validTarget(t) then return end
            T.damage(player, t, n * T.calc(D.passive, "AutoDamage", 1), "magic")
            T.vfx("Seraphine_P_Harmony_Tar", { follow = t, height = T.midHeight(t) })
            T.play("sfx_Seraphine_SeraphinePassiveNotesMissileTarget1_OnHit", 0.7)
            SE.dropNotes(T)
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.notes > 0 then
                p.noteLeft = p.noteLeft - 1
                if p.noteLeft <= 0 then SE.dropNotes(T) end
            end
            for i = #p.echo, 1, -1 do
                local e = p.echo[i]
                e.left = e.left - 1
                if e.left <= 0 then
                    table.remove(p.echo, i)
                    T.playAction(e.anim, 1, e.ctx.dir, true)
                    T.vfx("Seraphine_P_Echo_Cas", { model = true })
                    T.play(e.snd, 0.9)
                    T.vo(e.vo, 0.5)
                    T.play("sfx_Seraphine_SeraphinePassiveEchoStage2_OnBuffActivate", 0.6)
                    e.ctx.player = player
                    e.fn(T, e.ctx, true)
                end
            end
            for i = #p.qLand, 1, -1 do
                local q = p.qLand[i]
                q.left = q.left - 1
                if q.left <= 0 then table.remove(p.qLand, i); SE.qLands(T, player, q) end
            end
            local h = p.wHeal
            if h then
                h.left = h.left - 1
                if h.left <= 0 then
                    p.wHeal = nil
                    T.vfxStop(h.fx)
                    T.heal(player, (T.maxHp() - T.H.hp) * T.calc(D.W, "WMissingHPHeal", h.rank) / 100)
                    T.vfx("Seraphine_W_Heal", { model = true })
                    T.play("sfx_Seraphine_SeraphineW2Warning_OnBuffDeactivate", 0.7)
                end
            end
            local w = p.wSh
            if w and w.sh.left <= 0 then T.vfxStop(w.fx); p.wSh = nil end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.echo, p.qLand = {}, {}
            if p.wHeal then T.vfxStop(p.wHeal.fx); p.wHeal = nil end
        end,
    },
}) D = kit.def
