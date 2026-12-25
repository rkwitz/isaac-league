-- Akali. Numbers from ../reference/league/akali (scripts/champ_info.py akali), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local AK = {}
AK.RING_R, AK.RING_SEC, AK.KAMA_SEC = 500, 4, 4          -- wiki: Assassin's Mark ring 500, 4 s; Swinging Kama 4 s
AK.Q_RANGE, AK.Q_TIP_W = 500, 175                       -- wiki: Five Point Strike 500 long, 350 wide at the tip
AK.Q_ANGLE = 2 * math.deg(math.atan(AK.Q_TIP_W / AK.Q_RANGE))
AK.Q_TIP = 100                                          -- AkaliQ castConeDistance: the slowed tip of the cone
AK.Q_MIS_SPEED, AK.Q_KUNAI = 3200, 5                    -- AkaliQMis0..3
AK.W_R0, AK.W_R1, AK.W_GROW = 350, 1175, 5              -- wiki: the shroud spreads from 350 to 1175 over 5 s
AK.E_FLIP_SPEED = 1600                                  -- the 400 flip inside the 0.25 s cast
AK.E_SPEED, AK.E_W, AK.E_MARK = 1800, 60, 3             -- AkaliEMis; wiki: the mark lasts 3 s
AK.E2_SPEED = 1200                                      -- AkaliEb
AK.R1_LEN, AK.R1_PAST, AK.R1_MAX, AK.R1_SPEED = 750, 150, 900, 1500   -- wiki: 750, at least 150 past them, 900 at most
AK.R2_LEN, AK.R2_SPEED, AK.R_W, AK.R_WINDOW = 800, 3000, 110, 10      -- wiki: recast 800 within 10 s; 110 path

-- Assassin's Mark: an ability hitting a champion enemy draws a 500 ring around it for 4 s; crossing the ring
-- readies Swinging Kama (4 s): the next attack has double range and deals the passive's Damage as magic damage
function AK.mark(T, e)
    if e.isGrid or not T.validTarget(e) or not T.isChampion(e) then return end
    local p = T.state().p
    if p.kama then return end
    if p.ring then p.ring.left = T.frames(AK.RING_SEC); return end
    local player = Isaac.GetPlayer(0)
    p.ring = { pos = e.Position, left = T.frames(AK.RING_SEC),
               inside = player.Position:Distance(e.Position) <= T.lu(AK.RING_R),
               fx = T.vfx("Akali_P_Indicator_Circle_Activate", { pos = e.Position, track = AK.RING_SEC }) }
    T.play("sfx_Akali_AkaliP_Activate_Enemy", 0.7)
end

function AK.endRing(T, expired)
    local p = T.state().p
    if not p.ring then return end
    T.vfxStop(p.ring.fx)
    if expired then T.vfx("Akali_P_Indicator_Circle_Expired", { pos = p.ring.pos }) end
    p.ring = nil
end

function AK.kamaReady(T)
    local p = T.state().p
    AK.endRing(T, false)
    p.kama = { left = T.frames(AK.KAMA_SEC), fx = T.vfx("Akali_P_WeaponGlow", { model = true, track = AK.KAMA_SEC }) }
    T.vfx("Akali_P_Activate", { model = true })
    T.play("sfx_Akali_AkaliPweapon_active", 0.8)
    T.play("sfx_Akali_AkaliP_readyVFX_2D_SelfOnly", 0.6)
end

function AK.endKama(T)
    local p = T.state().p
    if not p.kama then return end
    T.vfxStop(p.kama.fx)
    p.kama = nil
end

-- the smoke: a shroud spreading over its first 5 s; inside it Akali is invisible, unless she attacked or cast
-- in the last 1 (level 1) to 0.625 (level 18) seconds
function AK.smokeRadius(T, s)
    local t = math.min(1, (T.frame() - s.born) / T.frames(AK.W_GROW))
    return T.lu(AK.W_R0 + (AK.W_R1 - AK.W_R0) * t)
end

function AK.inSmoke(T, pos)
    for _, s in ipairs(T.state().p.smokes) do
        if pos:Distance(s.pos) <= AK.smokeRadius(T, s) then return s end
    end
end

function AK.reveal(T)
    local p = T.state().p
    p.revealed = T.frames(1 - 0.375 * (T.level() - 1) / 17)
    if p.hidden then AK.unhide(T) end
end

function AK.unhide(T)
    local p = T.state().p
    if not p.hidden then return end
    p.hidden = false
    T.vfx("Akali_W_InvisibilityExit", { model = true })
    T.play("sfx_Akali_AkaliW_cloud_exit", 0.6)
end

function AK.tickSmoke(T, player)
    local p = T.state().p
    for i = #p.smokes, 1, -1 do
        local s = p.smokes[i]
        s.left = s.left - 1
        if s.left <= 0 then
            T.vfxStop(s.fx)
            table.remove(p.smokes, i)
            T.play("sfx_Akali_AkaliW_OnExpireSelf", 0.6)
        end
    end
    if p.revealed > 0 then p.revealed = p.revealed - 1 end
    local hide = p.revealed <= 0 and not T.dashing() and AK.inSmoke(T, player.Position) ~= nil
    if hide and not p.hidden then
        p.hidden = true
        T.vfx("Akali_W_InvisibilityEnter", { model = true })
        T.play("sfx_Akali_AkaliW_cloud_enter", 0.6)
    elseif not hide and p.hidden then AK.unhide(T) end
    if p.hidden and T.frame() % 10 == 0 then   -- invisible: enemies lose her
        for _, e in ipairs(T.enemiesNear(player.Position, 4000)) do
            if not e.isGrid then e:AddConfusion(EntityRef(player), 15, false) end
        end
    end
end

-- Perfect Execution's recast: 0 to 200% more damage with the target's missing health, the most at 30% health
function AK.execute(T, e, rank)
    local hp, max = T.leagueHp(e)
    local missing = max > 0 and math.max(0, 1 - hp / max) or 0
    local f = math.min(1, missing / (1 - D.R.dv.MaxExecuteThreshold))
    return T.calc(D.R, "Cast2DamageMin", rank) * (1 + 2 * f)
end

function AK.eMark(T, ctx, e, pos)
    local p = T.state().p
    local mark = e and T.vfx("Akali_E_Enemy_Indicator", { follow = e, height = T.midHeight(e), track = AK.E_MARK })
                 or T.vfx("Akali_E_Enemy_Indicator_Smoke", { pos = pos, track = AK.E_MARK })
    T.state().s.E.recast = { left = T.frames(AK.E_MARK), text = "E", e = e, pos = pos, mark = mark, rank = ctx.rank,
        onExpire = function(T, rc) T.vfxStop(rc.mark) end }
end

local kit = T.define("akali", {
    base = { hp = 600, hpLvl = 119, regen = 9, regenLvl = 0.9, ad = 62, adLvl = 3.3, armor = 23, armorLvl = 4.7, mr = 37, mrLvl = 2.05, ms = 345, range = 125, as = 0.625, asLvl = 0.032, windupOffset = -0.161 },
    mana = { 200, 0, 10, 0 },   -- Energy: 200, 50 every 5 s (shown on the mana bar)
    anims = {
        idle = "akali_base_idle1", run = "akali_base_run_passive", death = "akali_base_death", runSpeed = 334.8,   -- the run clip's own speed (feet) x skin scale
        spawn = "akali_base_respawn",   -- played in the recall arrival beam
        len = {
            akali_attack_passive = 2.33, akali_attack_passive_to_idle = 0.97, akali_base_attack1 = 2.33, akali_base_attack1_to_idle = 0.7,
            akali_base_attack1_to_run = 1.67, akali_base_attack1_to_run2 = 1.67, akali_base_attack1_to_run_fast = 1.37, akali_base_attack1_to_run_fast_2 = 1.37,
            akali_base_attack2 = 2.33, akali_base_attack2_to_idle = 0.7, akali_base_attack2_to_run = 1.17, akali_base_attack2_to_run_2 = 1.17,
            akali_base_attack2_to_run_fast = 1.17, akali_base_attack_passive_to_run = 1.07, akali_base_attack_passive_to_run_fast = 1.43, akali_base_channel_loop = 0.7,
            akali_base_channel_windup = 1.43, akali_base_crit = 2.33, akali_base_dance = 5.43, akali_base_death = 3.83,
            akali_base_idle1 = 1.5, akali_base_idle3 = 10.13, akali_base_idle4 = 6.93, akali_base_idle5 = 11.97,
            akali_base_idle_in1 = 4.73, akali_base_idle_in2 = 5.83, akali_base_idle_passive = 0.57, akali_base_joke_loop = 2.03,
            akali_base_joke_start = 5.97, akali_base_laugh = 3.63, akali_base_melee_attack_passive = 2.4, akali_base_passive = 0.73,
            akali_base_recall = 9.03, akali_base_respawn = 3.2, akali_base_run = 1.1, akali_base_run_fast = 1.63,
            akali_base_run_fast_variant1 = 1.63, akali_base_run_fast_variants2 = 3.23, akali_base_run_homeguard = 1.03, akali_base_run_passive = 0.57,
            ["akali_base_run_passive_-135"] = 0.57, ["akali_base_run_passive_-180"] = 0.57, ["akali_base_run_passive_-45"] = 0.57, ["akali_base_run_passive_-90"] = 0.57,
            akali_base_run_passive_135 = 0.57, akali_base_run_passive_180 = 0.57, akali_base_run_passive_45 = 0.57, akali_base_run_passive_90 = 0.57,
            akali_base_run_slow = 1.1, akali_base_run_variant1 = 3.23, akali_base_spell1 = 0.8, ["akali_base_spell1_-180"] = 0.83,
            ["akali_base_spell1_-90"] = 0.83, akali_base_spell1_180 = 0.83, akali_base_spell1_90 = 0.83, akali_base_spell1_to_attack1 = 0.17,
            akali_base_spell1_to_attack2 = 0.17, akali_base_spell1_to_idle = 2.5, akali_base_spell1_to_run = 1.33, akali_base_spell1_to_run_fast = 0.67,
            akali_base_spell2 = 0.83, akali_base_spell3 = 0.8, akali_base_spell3_dash = 0.83, akali_base_spell3_dash_attack = 0.27,
            akali_base_spell3_dash_attack_in_idle = 2.47, akali_base_spell3_dash_in = 0.27, akali_base_spell3_jump = 1.37, akali_base_spell3_jump_attack = 0.23,
            akali_base_spell3_jump_attack_in_idle = 2, akali_base_spell3_jump_to_dash = 0.3, akali_base_spell3_to_idle = 2.3, akali_base_spell3_to_passive_idle = 0.7,
            akali_base_spell3_to_passive_run = 0.37, ["akali_base_spell3_to_passive_run_135_-135_180_-180"] = 0.43, akali_base_spell3_to_run = 0.33, akali_base_spell4 = 0.33,
            akali_base_spell4_dash = 0.63, akali_base_spell4_dash1_hit = 0.53, akali_base_spell4_dash1_hit_to_idle = 1.83, akali_base_spell4_dash1_hit_to_idle_passive = 0.9,
            akali_base_spell4_dash1_hit_to_run_fast = 2.2, akali_base_spell4_dash1_hit_to_run_passive = 0.67, akali_base_spell4_dash1_to_run_passive = 0.9, akali_base_spell4_dash2 = 0.73,
            akali_base_spell4_dash2_to_idle = 5.8, akali_base_spell4_dash2_to_run = 2.27, akali_base_spell4_dash2_to_run_passive = 0.5, akali_base_spell4_dash_to_idle = 1.5,
            akali_base_spell4_dash_to_idle_passive = 0.87, akali_base_spell4_dash_to_run = 0.6, akali_base_spell4_dash_to_run_fast = 2.27, akali_base_spell4_out = 0.33,
            akali_base_spell4_to_dash = 0.3, akali_base_taunt_loop = 3.97, akali_base_taunt_start = 5.77,
        },
        impact = { akali_base_attack1 = 9.6, akali_base_attack2 = 9.6, akali_base_crit = 10 },   -- castFrame
    },
    attack = {
        anims = { "akali_base_attack1", "akali_base_attack2" }, crit = "akali_base_crit",
        snd = { "sfx_Akali_AkaliBasicAttack", "sfx_Akali_AkaliBasicAttack2" },
        hit = "Akali_BA_Tar", critHit = "Akali_Crit_Tar",
    },
    greet = "vo_Akali_FirstEncounter3DGeneral",
    killVo = "vo_Akali_Kill3DGeneral",
    -- Assassin's Mark: an ability hitting a champion enemy (a boss or Isaac champion) rings it (500, 4 s);
    -- PassiveSpeedBonus move speed while heading for the ring; crossing it readies Swinging Kama for 4 s:
    -- the next attack has double range and deals Damage more magic damage
    passive = {
        name = "Assassin's Mark",
        dv = { PassiveAPRatio = 0.55, PassiveBADRatio = 0.6, Level1MS = 0.3, MSAdditionalBonusAtThreshold = 0.1 },
        calc = {
            Damage = function(T, v, c) return T.breakpoints(35, 3, { { 8, 9, 0 }, { 14, 15, 0 } }) + v("PassiveBADRatio") * T.bonusAd() + v("PassiveAPRatio") * T.ap() end,
            PassiveSpeedBonus = function(T, v, c)   -- Level1MS, MSAdditionalBonusAtThreshold more at 6, 11 and 16
                local l, n = T.level(), 0
                for _, at in ipairs({ 6, 11, 16 }) do if l >= at then n = n + 1 end end
                return v("Level1MS") + n * v("MSAdditionalBonusAtThreshold")
            end,
        },
        pct = { PassiveSpeedBonus = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Five Point Strike: kunai in a 500 cone (350 wide at the tip): Damage to everyone in it; the tip slows 50% 0.5 s
    Q = {
        name = "Five Point Strike", spell = "AkaliQ",
        kind = "cone",
        cd = 1.5, cost = { 110, 100, 90, 80, 70, 60 }, cast = 0.25, anim = "akali_base_spell1", range = AK.Q_RANGE, angle = AK.Q_ANGLE,
        vfx = { cast = "Akali_Q_Cas", hit = "Akali_Q_Tar" },
        dv = { BaseDamageNamed = { 20, 45, 70, 95, 120, 145, 170 }, tADRatio = 0.65, SlowDuration = 0.5, SlowPercentage = 0.5, BonusDamageToMinions = 1, APRatio = 0.6 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamageNamed") + v("tADRatio") * T.totalAd() + v("APRatio") * T.ap() end,
            MinionDamage = function(T, v, c) return (c("Damage")) * (v("BonusDamageToMinions")) end,
        },
        dmg = { calc = "Damage", type = "magic" },
        snd = { cast = "sfx_Akali_AkaliQ_OnCast", mis = false, hit = "sfx_Akali_AkaliQ_hit" },
        vo = "vo_Akali_AkaliQ_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local base = math.atan(ctx.dir.Y, ctx.dir.X)
            for i = 1, AK.Q_KUNAI do
                local a = base + math.rad(AK.Q_ANGLE * ((i - 1) / (AK.Q_KUNAI - 1) - 0.5))
                T.launch(ctx, { dir = Vector(math.cos(a), math.sin(a)), range = AK.Q_RANGE, speed = AK.Q_MIS_SPEED, width = 1,
                                vfx = "Akali_Q_Mis", height = 60, pierce = true, spec = {} })
            end
            for _, e in ipairs(T.inCone(player.Position, ctx.dir, AK.Q_RANGE, AK.Q_ANGLE)) do
                if not e.isGrid then
                    T.hit(ctx, e)
                    if T.validTarget(e) and e.Position:Distance(player.Position) >= T.lu(AK.Q_RANGE - AK.Q_TIP) then
                        T.slow(e, sp.dv.SlowPercentage, sp.dv.SlowDuration)
                        if T.isChampion(e) then T.play("sfx_Akali_AkaliQ_hitchamp", 0.7) end
                    end
                end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Twilight Shroud: 100 energy back and +100 max energy while a shroud stands; MovementSpeed% decaying over 2 s;
    -- a smoke 250 ahead spreading from 350 to 1175 over 5 s, lasting BaseDuration: inside it she is invisible
    W = {
        name = "Twilight Shroud", spell = "AkaliW",
        kind = "self",
        cd = { 20, 20, 19, 18, 17, 16, 16 }, cast = 0.25, castMove = 0, anim = "akali_base_spell2", range = 250,
        vfx = { cast = "Akali_W_Cas" },
        dv = { MovementSpeed = { 25, 30, 35, 40, 45, 50, 55 }, EnergyRestore = 100, BaseDuration = { 4.5, 5, 5.5, 6, 6.5, 7, 7.5 }, MaxDuration = { 6.5, 7, 7.5, 8, 8.5, 9, 9.5 }, CloudRadius = 140, MovementSpeedDuration = 2, CherryBonusHaste = 30, Effect1Amount = 140, Effect2Amount = 4, Effect4Amount = 250, Effect5Amount = { 60, 60, 65, 70, 75, 80, 80 }, Effect6Amount = { 0.2, 0.3, 0.35, 0.4, 0.45, 0.5, 0.45 }, Effect7Amount = 1, Effect9Amount = { 5, 5, 5.5, 6, 6.5, 7, 7.5 } },
        snd = { cast = "sfx_Akali_AkaliW_OnCastSelf", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, player, p = ctx.sp, ctx.player, T.state().p
            local dur = T.val(sp.dv.BaseDuration, ctx.rank)
            local pos = player.Position + ctx.dir * T.lu(sp.range)
            p.smokes[#p.smokes + 1] = { pos = pos, born = T.frame(), left = T.frames(dur),
                                        fx = T.vfx("Akali_W_Smoke", { pos = pos, track = dur }) }
            T.restoreMana(sp.dv.EnergyRestore)
            T.buff("W", { ms = T.val(sp.dv.MovementSpeed, ctx.rank) / 100, seconds = sp.dv.MovementSpeedDuration, decay = true })
            p.revealed = 0
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Shuriken Flip: she flips 400 back and throws a shuriken (825, 1800): E1Damage to the first enemy, marking it
    -- (or the last smoke it crossed) for 3 s. Recast: she dashes to the mark, E2DamageCalc to a marked enemy
    E = {
        name = "Shuriken Flip", spell = "AkaliE",
        kind = "line",
        cd = { 16, 16, 14.5, 13, 11.5, 10, 8.5 }, cost = 30, cast = 0.25, anim = "akali_base_spell3", range = 825, width = AK.E_W,
        dv = { BaseDamage = { 0, 70, 140, 210, 280, 350, 420 }, SelfKnockbackRange = 400, E1PercentageOfTotal = 0.3, TotalADRatio = 1, TotalAPRatio = 1.1, E2PercentageOfTotal = 0.7 },
        calc = {
            E1Damage = function(T, v, c) return (v("BaseDamage") + v("TotalADRatio") * T.totalAd() + v("TotalAPRatio") * T.ap()) * (v("E1PercentageOfTotal")) end,
            E2DamageCalc = function(T, v, c) return (v("BaseDamage") + v("TotalADRatio") * T.totalAd() + v("TotalAPRatio") * T.ap()) * (v("E2PercentageOfTotal")) end,
        },
        dmg = { calc = "E1Damage", type = "magic" },
        vfx = { hit = "Akali_E_Tar" },
        snd = { cast = "sfx_Akali_AkaliE_OnCast", mis = false, hit = "sfx_Akali_AkaliEmis_Hit" },
        vo = "vo_Akali_AkaliE_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local from, dir = player.Position, ctx.dir
            T.dash(ctx, from - dir * T.lu(sp.dv.SelfKnockbackRange), AK.E_FLIP_SPEED, { onEnd = function(T)
                T.vfx("Akali_E_Dash_Dust", { pos = player.Position })
            end })
            T.play("sfx_Akali_AkaliEmis_OnMissileLaunch", 0.8)
            local m = T.launch(ctx, { from = from, dir = dir, range = sp.range, speed = AK.E_SPEED, width = AK.E_W, vfx = "Akali_E_Mis", height = 60,
                onArrive = function(T, c, e)
                    if e.isGrid then return end
                    T.hit(c, e)
                    T.vfx("Akali_E_HasHit_Shuriken", { follow = e, height = T.midHeight(e) })
                    if T.validTarget(e) then AK.eMark(T, c, e) end
                end })
            m.onEnd = function(T, c, pos)   -- no enemy: the last smoke it crossed
                local hit
                local len = pos:Distance(from)
                for d = 0, len, 20 do
                    local at = from + dir * d
                    if AK.inSmoke(T, at) then hit = at end
                end
                if hit then
                    T.play("sfx_Akali_AkaliEmis_cloudhit", 0.7)
                    AK.eMark(T, c, nil, hit)
                else
                    T.vfx("Akali_E_Missed_Ground", { pos = pos })
                    T.play("sfx_Akali_AkaliEmis_land", 0.6)
                end
            end
        end,
        recast = function(T, rc, player, aim)
            local e = rc.e
            if e and not T.validTarget(e) then T.vfxStop(rc.mark); T.state().s.E.recast = nil; return false end
            T.state().s.E.recast = nil
            local to = e and e.Position or rc.pos
            local ctx = { key = "E", sp = D.E, rank = rc.rank, player = player, aim = aim, dir = T.dirTo(player.Position, to), hits = {} }
            AK.reveal(T)
            T.play("sfx_Akali_AkaliEb_OnCast", 0.8)
            T.play("sfx_Akali_AkaliEb_leap", 0.7)
            T.vo("vo_Akali_Spell3DEHit", 0.5)
            T.playAction("akali_base_spell3_dash", 1, ctx.dir, false)
            local trail = T.vfx("Akali_E_Run", { model = true, track = 2 })
            T.dash(ctx, to, AK.E2_SPEED, { target = e, onEnd = function(T, c)
                T.vfxStop(trail)
                T.vfxStop(rc.mark)
                if not (e and T.validTarget(e)) then return end
                T.playAction("akali_base_spell3_dash_attack", 1, c.dir, true)
                T.damage(player, e, T.calc(D.E, "E2DamageCalc", c.rank), "magic")
                T.vfx("Akali_E_Tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Akali_AkaliEbattack_hit", 0.9)
                AK.mark(T, e)
            end })
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Perfect Execution: she vaults at an enemy within 675 (1500): 750 on, at least 150 past it (900 at most),
    -- Cast1Damage to everyone on the path. Recast from 2.5 s to 10 s: an 800 thrust (3000) dealing Cast2DamageMin,
    -- up to 3x by missing health (the most at 30% health)
    R = {
        name = "Perfect Execution", spell = "AkaliR",
        kind = "target",
        cd = { 120, 120, 90, 60, 60, 60, 60 }, cast = 0.25, anim = "akali_base_spell4", range = 675,
        vfx = { cast = "Akali_R_Cas", hit = "Akali_R_Tar" },
        dv = { BaseDamage = { 0, 110, 220, 330, 440, 550, 660 }, R2BaseDamage = { 0, 70, 140, 210, 280, 350, 420 }, R1ADRatio = 0.5, R1APRatio = 0.3, R2APRatio = 0.3, MaxExecuteThreshold = 0.3, CooldownBetweenCasts = 2.5, DashDistance = 715, Effect3Amount = 1 },
        calc = {
            Cast1Damage = function(T, v, c) return v("BaseDamage") + v("R1ADRatio") * T.bonusAd() + v("R1APRatio") * T.ap() end,
            Cast2DamageMin = function(T, v, c) return v("R2BaseDamage") + v("R2APRatio") * T.ap() end,
            Cast2DamageMax = function(T, v, c) return (c("Cast2DamageMin")) * (3) end,
        },
        dmg = { calc = "Cast1Damage", type = "magic" },
        snd = { cast = "sfx_Akali_AkaliR_Cast", mis = false, hit = "sfx_Akali_AkaliR1_hit" },
        vo = "vo_Akali_AkaliR_cast3D",
        fire = function(T, ctx)
            local sp, player, t = ctx.sp, ctx.player, ctx.target
            local dist = T.validTarget(t) and t.Position:Distance(player.Position) / T.lu(1) or AK.R1_LEN
            local len = math.min(AK.R1_MAX, math.max(AK.R1_LEN, dist + AK.R1_PAST))
            T.playAction("akali_base_spell4_dash", 1, ctx.dir, false)
            local trail = T.vfx("Akali_R_Dash1_Trail", { model = true, track = 1 })
            ctx.hits = {}
            T.dash(ctx, player.Position + ctx.dir * T.lu(len), AK.R1_SPEED, { hitPath = true, width = AK.R_W, onEnd = function(T)
                T.vfxStop(trail)
                T.vfx("Akali_R_Dash_Dust", { pos = player.Position })
            end })
            T.state().s.R.recast = { left = T.frames(AK.R_WINDOW), text = "R", rank = ctx.rank, ready = T.frame() + T.frames(sp.dv.CooldownBetweenCasts),
                fx = T.vfx("Akali_R_Buff_Indicator", { model = true, track = AK.R_WINDOW }),
                onExpire = function(T, rc) T.vfxStop(rc.fx) end }
        end,
        recast = function(T, rc, player, aim)
            if T.frame() < rc.ready or T.locked() then return false end
            T.state().s.R.recast = nil
            T.vfxStop(rc.fx)
            local ctx = { key = "R", sp = D.R, rank = rc.rank, player = player, aim = aim, dir = T.dirTo(player.Position, aim), hits = {} }
            AK.reveal(T)
            T.play("sfx_Akali_AkaliRb_OnCast", 0.8)
            T.vo("vo_Akali_AkaliRb_cast3D", 0.6)
            T.playAction("akali_base_spell4_dash2", 1, ctx.dir, false)
            T.vfx("Akali_R_AfterImage", { pos = player.Position, dir = ctx.dir })
            local trail = T.vfx("Akali_R_Trail", { model = true, track = 1 })
            local spec = { onHit = function(T, c, e)
                if e.isGrid or not T.validTarget(e) then return end
                T.damage(player, e, AK.execute(T, e, c.rank), "magic")
                T.vfx("Akali_R_Tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Akali_AkaliRb_hit", 0.9)
            end }
            T.dash(ctx, player.Position + ctx.dir * T.lu(AK.R2_LEN), AK.R2_SPEED, { hitPath = true, width = AK.R_W, spec = spec,
                onEnd = function(T) T.vfxStop(trail) end })
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { smokes = {}, revealed = 0 } end,
        onSpellHit = function(T, ctx, e) AK.mark(T, e) end,
        onCast = function(T, ctx) AK.reveal(T) end,
        maxMana = function(T, base) return #T.state().p.smokes > 0 and base + D.W.dv.EnergyRestore or base end,
        range = function(T, player, r) local p = T.state().p; return p.kama and r * 2 or r end,
        attackAnim = function(T, n, player, t)
            AK.reveal(T)
            local p = T.state().p
            if not p.kama then return end
            p.kamaSwing = true
            if t and t.Position:Distance(player.Position) <= T.lu(D.base.range) + t.Size + player.Size then
                return "akali_base_melee_attack_passive", "sfx_Akali_AkaliBasicAttackPassiveMelee"
            end
            return "akali_attack_passive", "sfx_Akali_AkaliBasicAttackPassive"
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            if not (p.kamaSwing and p.kama) then return end
            p.kamaSwing = nil
            AK.endKama(T)
            if t.isGrid or not T.validTarget(t) then return end
            T.damage(player, t, T.calc(D.passive, "Damage", 1), "magic")
            T.vfx("Akali_P_Tar", { follow = t, height = T.midHeight(t) })
        end,
        ghost = function(T) local K = T.state(); return K ~= nil and K.p.hidden == true end,
        speedMult = function(T, player)
            local p = T.state().p
            if not p.ring then return 1 end
            player = player or Isaac.GetPlayer(0)
            local rel = player.Position - p.ring.pos
            local v = player.Velocity
            if v:Length() < 0.1 or rel:Length() < 0.1 then return 1 end
            local out = v:Dot(rel) > 0
            if out == p.ring.inside then return 1 + T.calc(D.passive, "PassiveSpeedBonus", 1) end   -- heading for the ring
            return 1
        end,
        tick = function(T, player)
            local p = T.state().p
            AK.tickSmoke(T, player)
            if p.ring then
                local r = p.ring
                r.left = r.left - 1
                local inside = player.Position:Distance(r.pos) <= T.lu(AK.RING_R)
                if inside ~= r.inside then AK.kamaReady(T)
                elseif r.left <= 0 then AK.endRing(T, true) end
            end
            if p.kama then
                p.kama.left = p.kama.left - 1
                if p.kama.left <= 0 then p.kamaSwing = nil; AK.endKama(T) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, s in ipairs(p.smokes) do T.vfxStop(s.fx) end
            AK.endRing(T, false)
            p.smokes, p.hidden, p.revealed = {}, false, 0
        end,
    },
}) D = kit.def
