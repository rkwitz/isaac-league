-- Sona. Numbers from ../reference/league/sona (scripts/champ_info.py sona), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...
-- TODO calculation parts not translated: BuffCounterByNamedDataValueCalculationPart

local D

-- a new Melody: one aura at a time, around her for AuraDuration
local function Melody(T, song, secs)
    local p = T.state().p
    T.vfxStop(p.auraFx)
    p.auraFx = T.vfx("Sona_" .. song .. "_Zone_Self", { model = true, track = secs })
    T.play("sfx_Sona_SonaAmbient" .. song .. "Sound_OnBuffActivate", 0.6)
end

-- a stack of Accelerando: ability haste up to the cap, then Crescendo's cooldown
local function Accelerando(T, e)
    local p, pv = T.state().p, D.passive.dv
    if p.stacks * pv.AccelerandoAHPerStack < pv.AccelerandoCap then
        p.stacks = p.stacks + 1
        if p.stacks * pv.AccelerandoAHPerStack >= pv.AccelerandoCap then T.vfx("Sona_P_Accelerando_Completed", { model = true }) end
    else
        local st = T.state().s.R
        st.cd = math.max(0, st.cd - T.frames(pv.AccelerandoUltCDR))
    end
    T.vfx("Sona_P_Accelerando_Tar", { model = true })
end

local kit = T.define("sona", {
    base = { hp = 550, hpLvl = 91, regen = 5.5, regenLvl = 0.55, ad = 49, adLvl = 3, armor = 26, armorLvl = 4.2, mr = 30, mrLvl = 1.3, ms = 325, range = 550, as = 0.644, asLvl = 0.023, windupOffset = -0.1282 },
    mana = { 340, 45, 2.3, 0.08 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "sona_idle1", run = "sona_run", death = "sona_death", runSpeed = 325,   -- TODO runSpeed: feet not found, base MS used
        len = {
            sona_attack1 = 1.03, sona_attack2 = 1.03, sona_attack3 = 1.03, sona_channel = 1.03,
            sona_channel_windup = 1.03, sona_crit = 1.03, sona_dance = 6.3, sona_death = 6.37,
            sona_idle1 = 6.7, sona_idle2 = 7.7, sona_idle3 = 6.7, sona_joke = 2.37,
            sona_laugh = 3.7, sona_run = 2.53, sona_spell1 = 1.03, sona_spell2 = 1.5,
            sona_spell3 = 1.03, sona_spell4 = 2.03, sona_taunt = 2.77,
        },
        impact = { sona_attack1 = 11, sona_attack2 = 11, sona_crit = 8 },   -- castFrame
    },
    attack = {
        anims = { "sona_attack1", "sona_attack2" }, crit = "sona_crit",
        snd = { "sfx_Sona_SonaBasicAttack", "sfx_Sona_SonaBasicAttack2" },
        missile = { vfx = "Sona_BA_Mis", speed = 1500 },
        hit = "Sona_BA_Tar", critHit = "Sona_BA_Tar",
    },
    greet = "vo_Sona_Move2DFirst",
    killVo = "vo_Sona_Laugh3DGeneral",
    -- Power Chord: every third basic ability readies an attack with PowerChordDamage more magic damage and the last
    -- song's effect (Staccato: TotalStaccatoDamage instead; Diminuendo: the target deals less damage, read from
    -- the source of each hit on her; Tempo: a slow). Accelerando: a stack per champion (Isaac's bosses and champion
    -- monsters) Hymn of Valor hits, each +0.5 basic ability haste up to 60; past that a stack cuts 1.5 s off
    -- Crescendo's cooldown. Stacks last the run.
    passive = {
        name = "Power Chord",
        dv = { TempoDuration = 2, PowerChordPassiveCountMax = 3, AccelerandoAHPerStack = 0.5, AccelerandoCap = 60, AccelerandoUltCDR = 1.5 },
        calc = {
            PowerChordDamage = function(T, v, c) return T.breakpoints(20, 10, { { 9, 15, 0 } }) + 0.2 * T.ap() end,
            AccelerandoAHCurrent = function(T, v, c) return math.min(v("AccelerandoCap"), (T.state().p.stacks or 0) * v("AccelerandoAHPerStack")) end,
        },
        tip = "League's tooltip text (taken out of the history)",
        text = function(T) local p = T.state().p; return (p.chord or 0) > 0 and tostring(p.chord) or nil end,
    },
    -- Hymn of Valor: bolts (1300) at the two nearest enemies within 825, champions first; her aura (she's the
    -- allied champion in it) then gives her next attack within 5 s TotalOnHitDamage more
    Q = {
        name = "Hymn of Valor", spell = "SonaQ",
        kind = "self",
        cd = 8, cost = { 50, 55, 60, 65, 70, 75 }, cast = 0.25, anim = "sona_spell1", range = 825,
        vfx = { hit = "Sona_Q_Tar" },
        dv = { BaseDamage = { 15, 50, 85, 120, 155, 190, 225 }, BaseOnHitDamage = { 5, 10, 15, 20, 25, 30, 35 }, OnHitDuration = 5, EnemiesToHit = 2, AuraDuration = 3, OnHitRatio = 0.1, MissileSpeed = 1300 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.4 * T.ap() end,
            TotalOnHitDamage = function(T, v, c) return v("BaseOnHitDamage") + v("OnHitRatio") * T.ap() end,
            TotalStaccatoDamage = function(T, v, c) return T.breakpoints(30, 15, { { 9, 22.5, 0 } }) + 0.3 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Sona_SonaQ_OnCast", mis = "sfx_Sona_SonaQMissile_OnMissileLaunch", hit = "sfx_Sona_SonaQMissile_OnHit" },
        vo = "vo_Sona_SonaQ_cast2D",
        fire = function(T, ctx)
            local sp, r, player = ctx.sp, ctx.rank, ctx.player
            local list = {}
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.range))) do
                if not e.isGrid then list[#list + 1] = e end
            end
            table.sort(list, function(a, b)
                local ca, cb = T.isChampion(a), T.isChampion(b)
                if ca ~= cb then return ca end
                return a.Position:Distance(player.Position) < b.Position:Distance(player.Position)
            end)
            ctx.hits = {}
            for i = 1, math.min(#list, T.calc(sp, "EnemiesToHit", r)) do
                T.launch(ctx, { target = list[i], speed = T.calc(sp, "MissileSpeed", r), vfx = "Sona_Q_Mis",
                    onArrive = function(T, c, e)
                        local dealt = T.hit(c, e)
                        if dealt > 0 and T.isChampion(e) then Accelerando(T, e) end
                    end })
            end
            local p = T.state().p
            Melody(T, "Q", T.calc(sp, "AuraDuration", r))
            p.qOnHit = T.frames(T.calc(sp, "OnHitDuration", r))
            p.qOnHitAmt = T.calc(sp, "TotalOnHitDamage", r)
            T.vfxStop(p.qBuf); p.qBuf = T.vfx("Sona_Q_Buff", { model = true, track = T.calc(sp, "OnHitDuration", r) })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Aria of Perseverance: heals her TotalHeal; her aura shields her for TotalShield (1.5 s)
    W = {
        name = "Aria of Perseverance", spell = "SonaW",
        kind = "self",
        cd = 10, cost = { 80, 85, 90, 95, 100, 105 }, cast = 0.25, anim = "sona_spell1",
        dv = { BaseHeal = { 15, 30, 45, 60, 75, 90, 105 }, BaseShield = { 5, 25, 45, 65, 85, 105, 125 }, AuraDuration = 3, DiminuendoDuration = 3, ShieldDuration = 1.5, HealRatio = 0.3, ShieldRatio = 0.25 },
        calc = {
            TotalHeal = function(T, v, c) return v("BaseHeal") + v("HealRatio") * T.ap() end,
            TotalShield = function(T, v, c) return v("BaseShield") + v("ShieldRatio") * T.ap() end,
            TotalDiminuendoWeakenPercent = function(T, v, c) return 0.25 + 0.0004 * T.ap() end,
        },
        pct = { TotalDiminuendoWeakenPercent = true },
        snd = { cast = "sfx_Sona_SonaW_OnCast", mis = false, hit = false },
        vo = "vo_Sona_SonaW_cast2D",
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            T.heal(ctx.player, T.calc(sp, "TotalHeal", r))
            T.vfx("Sona_W_tar", { model = true })
            Melody(T, "W", T.calc(sp, "AuraDuration", r))
            local secs = T.calc(sp, "ShieldDuration", r)
            T.shield(T.calc(sp, "TotalShield", r), secs)
            T.vfx("Sona_W_Shield", { model = true, track = secs })
            T.play("sfx_Sona_SonaWShield_buffactivate", 0.8)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Song of Celerity: TotalSelfMovementSpeed for 3 s, up to 7 s if she isn't hurt; her aura adds
    -- TotalAllyMovementSpeed for 3 s
    E = {
        name = "Song of Celerity", spell = "SonaE",
        kind = "self",
        cd = 14, cost = 65, cast = 0.25, anim = "sona_spell1",
        dv = { SelfBaseMovementSpeed = 0.2, AllyBaseMovementSpeed = { 0.08, 0.1, 0.12, 0.14, 0.16, 0.18, 0.2 }, SelfMovementSpeedDurationMin = 3, SelfMovementSpeedDurationMax = 7, AllyMovementSpeedDuration = 3, AuraDuration = 3, TempoDuration = 2 },
        calc = {
            TotalSelfMovementSpeed = function(T, v, c) return v("SelfBaseMovementSpeed") + 0.0002 * T.ap() end,
            TotalAllyMovementSpeed = function(T, v, c) return v("AllyBaseMovementSpeed") + 0.0002 * T.ap() end,
            TotalTempoMoveSpeedSlow = function(T, v, c) return 0.5 + 0.0004 * T.ap() end,
        },
        pct = { TotalSelfMovementSpeed = true, TotalAllyMovementSpeed = true, TotalTempoMoveSpeedSlow = true },
        snd = { cast = "sfx_Sona_SonaE_OnCast", mis = false, hit = false },
        vo = "vo_Sona_SonaE_cast2D",
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            local maxS = T.calc(sp, "SelfMovementSpeedDurationMax", r)
            p.eStart, p.eHurt = T.frame(), false
            T.vfxStop(p.eFx); p.eFx = T.vfx("Sona_E_Buff", { model = true, track = maxS })
            T.buff("E", { ms = T.calc(sp, "TotalSelfMovementSpeed", r), seconds = maxS,
                onEnd = function() local q = T.state().p; T.vfxStop(q.eFx); q.eFx = nil end })
            T.play("sfx_Sona_SonaESelfHaste_OnBuffActivate", 0.8)
            Melody(T, "E", T.calc(sp, "AuraDuration", r))
            T.buff("Eaura", { ms = T.calc(sp, "TotalAllyMovementSpeed", r), seconds = T.calc(sp, "AllyMovementSpeedDuration", r) })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Crescendo: a wave (1000 at 2400, 140 wide) through every enemy: damage and a stun (a freeze)
    R = {
        name = "Crescendo", spell = "SonaR",
        kind = "line", pierce = true,
        cd = { 140, 140, 120, 100, 100, 100, 100 }, cost = 100, cast = 0.25, anim = "sona_spell4", range = 1000, width = 140, speed = 2400,
        vfx = { cast = "Sona_R_Cas", mis = "Sona_R_Missile", hit = "Sona_R_Tar" },
        dv = { BaseDamage = { 50, 150, 250, 350, 450, 550, 650 }, StunDuration = 1.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.5 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Sona_SonaR_OnCast", mis = "sfx_Sona_SonaR_OnMissileLaunch", hit = "sfx_Sona_SonaR_OnHit" },
        vo = "vo_Sona_SonaR_cast2D", voChance = 1,
        onHit = function(T, ctx, e)
            if e.isGrid then return end
            local secs = T.calc(ctx.sp, "StunDuration", ctx.rank)
            T.stun(e, secs)
            T.vfx("Sona_R_tar_flash", { follow = e, height = T.midHeight(e) })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "stacks" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { stacks = 0, chord = 0, weak = {} } end,
        haste = function(T, key)
            if key == "R" then return 0 end
            return T.calc(D.passive, "AccelerandoAHCurrent", 1)
        end,
        onCast = function(T, ctx)
            if ctx.key == "R" then return end
            local p = T.state().p
            p.song = ctx.key
            if p.chord >= D.passive.dv.PowerChordPassiveCountMax then return end
            p.chord = p.chord + 1
            if p.chord >= D.passive.dv.PowerChordPassiveCountMax then
                T.play("sfx_Sona_SonaP_stack_buffactivate", 0.8)
            end
        end,
        onAutoHit = function(T, player, t, dealt)
            if t.isGrid then return end
            local p = T.state().p
            if p.qOnHit and p.qOnHit > 0 then
                p.qOnHit = 0
                T.vfxStop(p.qBuf); p.qBuf = nil
                T.damage(player, t, p.qOnHitAmt, "magic")
                T.vfx("Sona_Q_Target_Hit", { follow = t, height = T.midHeight(t) })
                T.play("sfx_Sona_SonaQProc_hit", 0.8)
            end
            if p.chord < D.passive.dv.PowerChordPassiveCountMax then return end
            p.chord = 0
            T.vfxStop(p.chordFx); p.chordFx = nil
            local song = p.song or "Q"
            local amt = song == "Q" and T.calc(D.Q, "TotalStaccatoDamage", T.rank("Q")) or T.calc(D.passive, "PowerChordDamage", 1)
            T.damage(player, t, amt, "magic")
            T.vfx(song == "Q" and "Sona_Q_PowerChord_Tar" or (song == "W" and "Sona_W_Powerchord_Tar" or "Sona_E_Powerchord_Tar"),
                { follow = t, height = T.midHeight(t) })
            T.play("sfx_Sona_Sona" .. song .. "PassiveAttack_OnHit", 0.9)
            if not T.validTarget(t) then return end
            if song == "W" then
                local r = math.max(1, T.rank("W"))
                p.weak[GetPtrHash(t)] = { e = t, left = T.frames(D.W.dv.DiminuendoDuration),
                    amt = T.calc(D.W, "TotalDiminuendoWeakenPercent", r) }
            elseif song == "E" then
                local r = math.max(1, T.rank("E"))
                T.slow(t, T.calc(D.E, "TotalTempoMoveSpeedSlow", r), D.E.dv.TempoDuration)
            end
        end,
        -- Diminuendo: hits from a weakened enemy (or its shots) do less
        mitigate = function(T, player, dmg, flags, source)
            local src = source and source.Entity
            if not src then return dmg end
            local p = T.state().p
            local w = p.weak[GetPtrHash(src)] or (src.SpawnerEntity and p.weak[GetPtrHash(src.SpawnerEntity)])
            if w then return dmg * (1 - w.amt) end
            return dmg
        end,
        onDamage = function(T, player) T.state().p.eHurt = true end,
        tick = function(T, player)
            local p = T.state().p
            if p.qOnHit and p.qOnHit > 0 then
                p.qOnHit = p.qOnHit - 1
                if p.qOnHit <= 0 then T.vfxStop(p.qBuf); p.qBuf = nil end
            end
            for h, w in pairs(p.weak) do
                w.left = w.left - 1
                if w.left <= 0 or not T.validTarget(w.e) then p.weak[h] = nil end
            end
            if T.hasBuff("E") and p.eHurt and T.frame() - (p.eStart or 0) >= T.frames(D.E.dv.SelfMovementSpeedDurationMin) then
                T.endBuff("E")
            end
            local ready = p.chord >= D.passive.dv.PowerChordPassiveCountMax
            if ready and not p.chordFx then
                local song = p.song or "Q"
                p.chordFx = T.vfx("Sona_" .. song .. "_PCReady_CoreRings", { model = true, track = 600 })
            elseif not ready and p.chordFx then
                T.vfxStop(p.chordFx); p.chordFx = nil
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.weak, p.chordFx, p.qBuf, p.eFx, p.auraFx = {}, nil, nil, nil, nil
        end,
    },
})
D = kit.def
