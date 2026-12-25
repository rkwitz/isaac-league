-- Rakan. Numbers from ../reference/league/rakan (scripts/champ_info.py rakan), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local RK = {}
RK.Q_RANGE, RK.Q_SPEED, RK.Q_W = 900, 1850, 65          -- RakanQMis castRange / speed / mLineWidth
RK.W_RANGE, RK.W_DELAY = 600, 0.35                      -- RakanWCast castRange / mCastTime (the spin after the dash)
RK.E_RANGE = 700                                        -- RakanEDash castRange
RK.CLOSE = 150                                          -- inside this his attacks are the short (melee) ones
RK.R_TOUCH_FADE = 1                                     -- the champion-touch speed fades over this long (a guess)

-- Fey Feathers: a shield every ShieldCooldown s (after the last one breaks); hits on champions take HitCooldown s off
function RK.passiveHit(T, e)
    local p = T.state().p
    if T.isChampion(e) and p.pCd > 0 then p.pCd = math.max(1, p.pCd - T.frames(D.passive.dv.HitCooldown)) end
end

-- Battle Dance's shield (League gives it to an ally; with none here, he takes it)
function RK.endE(T, broke)
    local p = T.state().p
    local e = p.eSh
    if not e then return end
    T.vfxStop(e.fx)
    if broke then
        T.vfx("Rakan_E_Shield_Break", { model = true })
        T.play("sfx_Rakan_RakanEShield_shieldbreak", 0.7)
    end
    p.eSh = nil
end
function RK.dance(T, ctx, rank)
    local player, sp, p = ctx.player, D.E, T.state().p
    local to = T.clamp(player.Position, ctx.aim, RK.E_RANGE)
    local dir = T.dirTo(player.Position, to)
    T.play("sfx_Rakan_RakanECast_OnCast", 0.9)
    T.play(p.eCasts == 0 and "sfx_Rakan_RakanECast_cast_anim01" or "sfx_Rakan_RakanECast_cast_anim02", 0.8)
    T.playAction("rakan_e", 1, dir, false)
    local dust = T.vfx("Rakan_E_Dash_dust", { model = true, track = 1 })
    T.dash(ctx, to, sp.dv.BonusDashSpeed + T.ms(), { onEnd = function(T)
        T.vfxStop(dust)
        T.vfx("Rakan_E_end_swirl", { model = true })
        T.playAction("rakan_e_to_idle", 1, dir, true)
        T.vo("vo_Rakan_RakanE_hit3D", 0.5)
        RK.endE(T, false)
        p.eSh = { sh = T.shield(T.calc(sp, "TotalShield", rank), sp.dv.Duration), fx = T.vfx("Rakan_E_shield_Tar", { model = true, track = sp.dv.Duration }) }
        T.play("sfx_Rakan_RakanEShield_OnBuffActivate", 0.8)
    end })
end

-- Grand Entrance: dash to the point, then spin up (RK.W_DELAY s): TotalDamage and a KnockupDuration s knock-up
function RK.spin(T, player, w)
    local sp = D.W
    T.playAction("rakan_w_activate", 1, w.dir, true)
    T.vfx("Rakan_W_cas", { model = true })
    T.vfx("Rakan_W_AoE", { pos = player.Position })
    T.play("sfx_Rakan_RakanWCast_cast", 0.9)
    local hit = false
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.radius))) do
        if not e.isGrid and T.validTarget(e) then
            hit = true
            T.damage(player, e, T.calc(sp, "TotalDamage", w.rank), "magic", true)
            RK.passiveHit(T, e)
            if T.validTarget(e) then
                T.knockUp(e, sp.dv.KnockupDuration)
                T.vfx("Rakan_W_knock_up_tar", { follow = e, track = sp.dv.KnockupDuration })
                T.vfx("Rakan_W_tar", { follow = e, height = T.midHeight(e) })
            end
        end
    end
    T.play(hit and "sfx_Rakan_RakanWCast_hit" or "sfx_Rakan_RakanWCast_miss", 0.9)
end

-- The Quickness: InitialCastSpeed% for Duration s; the first touch on each enemy deals TotalDamageTooltip and charms;
-- the first champion touched adds TouchSpeed% that fades
function RK.endR(T)
    local p = T.state().p
    if not p.r then return end
    T.vfxStop(p.r.fx); T.vfxStop(p.r.trail)
    p.r = nil
end
function RK.touch(T, player)
    local p, sp = T.state().p, D.R
    local r = p.r
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.dv.TouchRadius) + player.Size)) do
        local h = not e.isGrid and GetPtrHash(e)
        if h and not r.touched[h] and T.validTarget(e) then
            r.touched[h] = true
            local champ = T.isChampion(e)
            T.damage(player, e, T.calc(sp, "TotalDamageTooltip", r.rank), "magic", true)
            RK.passiveHit(T, e)
            T.vfx("Rakan_R_Tar", { follow = e, height = T.midHeight(e) })
            T.play(champ and "sfx_Rakan_RakanRDebuff_hit_champ" or "sfx_Rakan_RakanRDebuff_hit_minion", 0.8)
            if T.validTarget(e) then
                local secs = T.val(sp.dv.CharmDuration, r.rank)
                T.charm(e, secs)
                T.vfx("Rakan_R_Charm_Tar", { follow = e, height = T.midHeight(e) * 2, track = secs })
                T.vfx(champ and "Rakan_R_Charm_Sound_Champion" or "Rakan_R_Charm_Sound_Minion", { follow = e })
            end
            if champ and not r.champ then
                r.champ = true
                T.buff("QuicknessTouch", { ms = sp.dv.TouchSpeed / 100, seconds = RK.R_TOUCH_FADE, decay = true })
            end
        end
    end
end

local kit = T.define("rakan", {
    base = { hp = 610, hpLvl = 99, regen = 0, regenLvl = 0.5, ad = 62, adLvl = 3.5, armor = 30, armorLvl = 4.9, mr = 32, mrLvl = 2.05, ms = 335, range = 300, as = 0.635, asLvl = 0.03, windupOffset = 0 },
    mana = { 315, 50, 1.75, 0.1 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "rakan_idle01", run = "rakan_run_fast", death = "rakan_death", runSpeed = 293.3,   -- the run clip's own speed (feet) x skin scale
        spawn = "rakan_respawn",   -- played in the recall arrival beam
        len = {
            rakan_attack1 = 2.67, rakan_attack2 = 3.37, rakan_channel = 1.1, rakan_channel_wndup = 1.33,
            rakan_crit_fast = 3.97, rakan_dance_into = 1.23, rakan_dance_loop = 3.3, rakan_death = 4,
            rakan_duo_dance_into = 1.23, rakan_duo_dance_loop = 8.5, rakan_duo_recall = 7.13, rakan_duo_recall_into = 1.57,
            rakan_duo_recall_ready = 8.67, rakan_e = 0.37, rakan_e_to_idle = 1.2, rakan_e_to_run = 0.7,
            rakan_idle01 = 4.3, rakan_idle01_variant1 = 6.83, rakan_idle01_variant2 = 8.37, rakan_idlein = 6.07,
            rakan_idlein_2 = 1.1, rakan_joke = 7.17, rakan_laugh = 3.43, rakan_melee_attack1 = 2.77,
            rakan_melee_attack2 = 2.9, rakan_q_b = 0.57, rakan_recall = 8.7, rakan_respawn = 1.57,
            rakan_run = 5.03, rakan_run_fast = 2.03, rakan_run_haste = 1.1, rakan_run_haste_into = 0.9,
            rakan_run_haste_out = 0.77, rakan_run_slow = 2.17, rakan_run_variant1 = 2.03, rakan_run_variant2 = 2.1,
            rakan_spell1 = 0.4, rakan_spell1_to_idle = 0.87, rakan_spell1_to_run = 0.63, rakan_spell1_to_walk = 0.63,
            rakan_spell4_charm1 = 0.83, rakan_spell4_charm2 = 0.83, rakan_spell4_charm3 = 0.83, rakan_spell4_idle = 1.03,
            rakan_spell4_idlein = 1.2, rakan_spell4_into = 1.07, rakan_spell4_run = 1.03, rakan_w_activate = 1.23,
            rakan_w_dash = 0.53, rakan_w_exit_to_fast_run = 0.47, rakan_w_exit_to_idle = 1, rakan_w_exit_to_run = 1.03,
            taunt_loop = 2.17, taunt_wndup = 8.43,
        },
        impact = { rakan_attack1 = 10, rakan_attack2 = 10, rakan_crit_fast = 10, rakan_melee_attack1 = 10, rakan_melee_attack2 = 10 },   -- castFrame
    },
    attack = {
        anims = { "rakan_attack1", "rakan_attack2" }, crit = "rakan_crit_fast",   -- attackAnim picks (the short ones up close)
        snd = { "sfx_Rakan_RakanBasicAttack", "sfx_Rakan_RakanBasicAttack2" },
        missile = { vfx = "Rakan_BA_trail_01", speed = 1000 },
        hit = "Rakan_BA_tar_01", critHit = "Rakan_BA_crit_tar_01",
    },
    greet = "vo_Rakan_Move2DFirst",
    killVo = "vo_Rakan_Kill3DGeneral",
    -- Fey Feathers: a TotalShield shield every ShieldCooldown s; RK.passiveHit takes HitCooldown s off per champion hit
    passive = {
        name = "Fey Feathers",
        dv = { HitCooldown = 1 },
        calc = {
            TotalShield = function(T, v, c) return T.byLevel(30, 225) + 0.95 * T.ap() end,
            ShieldCooldown = function(T, v, c) return T.breakpoints(40, -1.5, { { 19, -0.875, 0 } }) end,
        },
        ready = function(T) local K = T.state(); return K ~= nil and K.p.pSh ~= nil end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Gleaming Quill: a feather (900 at 1850) to the first enemy: TotalDamage; off a champion he heals TotalHeal
    -- HealDelay s later
    Q = {
        name = "Gleaming Quill", spell = "RakanQ",
        kind = "line",
        cd = { 12, 12, 11, 10, 9, 8, 7 }, cost = 45, cast = 0.25, anim = "rakan_spell1", range = RK.Q_RANGE, width = RK.Q_W, speed = RK.Q_SPEED,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Rakan_RakanQ_cast3D",
        dv = { BaseDamage = { 25, 70, 115, 160, 205, 250, 295 }, HealDelay = 3, BaseCDActual = { 12, 11, 10, 9, 8, 7, 6 }, DamageAPRatio = 0.7, HealAPRatio = 0.55 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("DamageAPRatio") * T.ap() end,
            TotalHeal = function(T, v, c) return T.byLevel(40, 210) + v("HealAPRatio") * T.ap() end,
        },
        fire = function(T, ctx)
            local player, sp, r, p = ctx.player, ctx.sp, ctx.rank, T.state().p
            T.play("sfx_Rakan_RakanQ_OnCast", 0.9)
            T.play("sfx_Rakan_RakanQMis_OnMissileLaunch", 0.8)
            T.launch(ctx, { dir = ctx.dir, range = RK.Q_RANGE, speed = RK.Q_SPEED, width = RK.Q_W, height = 70, vfx = "Rakan_Q_mis",
                onArrive = function(T, c, e)
                    if e.isGrid or not T.validTarget(e) then return end
                    local champ = T.isChampion(e)
                    T.damage(player, e, T.calc(sp, "TotalDamage", r), "magic", true)
                    RK.passiveHit(T, e)
                    T.vfx(champ and "Rakan_Q_hit_champion" or "Rakan_Q_hit_minion", { follow = e, height = T.midHeight(e) })
                    T.play(champ and "sfx_Rakan_RakanQ_hit_champ" or "sfx_Rakan_RakanQ_hit_minion", 0.8)
                    if champ then
                        if p.qHeal then T.vfxStop(p.qHeal.fx) end
                        T.vfx("Rakan_Q_Return_mis", { pos = e.Position, targetPos = player.Position, height = 70, track = 0.5 })
                        T.play("sfx_Rakan_RakanQMark_buffactivate_healcharge", 0.7)
                        p.qHeal = { left = T.frames(sp.dv.HealDelay), rank = r,
                            fx = T.vfx("Rakan_Q_heal_indicator", { model = true, track = sp.dv.HealDelay }) }
                    end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Grand Entrance: a dash (600 at 1700) to the point, then RK.spin
    W = {
        name = "Grand Entrance", spell = "RakanW",
        kind = "custom",
        cd = { 14, 14, 13, 12, 11, 10, 10 }, cost = { 50, 60, 70, 80, 90, 100 }, cast = 0, range = RK.W_RANGE, radius = 275,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Rakan_RakanW_cast3D",
        dv = { BaseDashSpeed = 1700, BaseDamage = { 20, 70, 120, 170, 220, 270, 320 }, KnockupDuration = 1, Effect1Amount = { 70, 70, 120, 170, 220, 270, 320 }, Effect3Amount = 1 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.8 * T.ap() end,
        },
        fire = function(T, ctx)
            local player, sp, p = ctx.player, ctx.sp, T.state().p
            local to = ctx.point or T.clamp(player.Position, ctx.aim, RK.W_RANGE)
            T.play("sfx_Rakan_RakanW_OnCast", 0.9)
            T.playAction("rakan_w_dash", 1, ctx.dir, false)
            T.vfx("Rakan_W_indicator", { pos = to, dir = ctx.dir })
            local trail = T.vfx("Rakan_W_shadowDash_mis", { model = true, track = 1 })
            T.dash(ctx, to, sp.dv.BaseDashSpeed, { onEnd = function(T)
                T.vfxStop(trail)
                p.w = { left = T.frames(RK.W_DELAY), dir = ctx.dir, rank = ctx.rank }
                T.channel({ key = "W", seconds = RK.W_DELAY, once = true, lock = true })
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Battle Dance: a dash to the cursor (700) and TotalShield for Duration s; one recast within RecastWindow s, then
    -- the cooldown (League: to an ally; there are none, so the shield is his)
    E = {
        name = "Battle Dance", spell = "RakanE",
        kind = "custom", cdAfter = true,
        cd = { 20, 20, 18, 16, 14, 12, 12 }, cost = { 40, 45, 50, 55, 60, 65 }, cast = 0, range = RK.E_RANGE,
        snd = { cast = false, mis = false, hit = false },
        dv = { BaseShield = { 25, 50, 75, 100, 125, 150, 175 }, RecastWindow = 5, Duration = 3, Cooldown = { 20, 20, 18, 16, 14, 12, 12 }, BonusDashSpeed = 1150, XayahBonusDashSpeed = 1250, Effect2Amount = 5, Effect3Amount = 3, Effect4Amount = { 20, 20, 18, 16, 14, 12, 12 }, Effect5Amount = { 40, 40, 45, 50, 55, 60, 110 }, Effect6Amount = 700, Effect7Amount = 1000, Effect8Amount = 1150, Effect9Amount = 1250 },
        calc = {
            TotalShield = function(T, v, c) return v("BaseShield") + 0.7 * T.ap() end,
        },
        fire = function(T, ctx)
            local p = T.state().p
            p.eCasts = 0
            RK.dance(T, ctx, ctx.rank)
            p.eCasts = 1
            T.state().s.E.recast = { left = T.frames(ctx.sp.dv.RecastWindow), text = "E", rank = ctx.rank, onExpire = function(T) T.startCd("E") end }
        end,
        recast = function(T, rc, player, aim)
            T.state().s.E.recast = nil
            local ctx = { key = "E", sp = D.E, rank = rc.rank, player = player, aim = aim, dir = T.dirTo(player.Position, aim) }
            RK.dance(T, ctx, rc.rank)
            T.startCd("E")
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- The Quickness: RK.touch every frame while it lasts
    R = {
        name = "The Quickness", spell = "RakanR",
        kind = "self",
        cd = { 130, 130, 110, 90, 0, 0, 0 }, cost = 100, cast = 0.25, anim = "rakan_spell4_into",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Rakan_RakanR_cast3D", voChance = 1,
        dv = { BaseDamage = { 100, 100, 200, 300, 0, 0, 0 }, Duration = 4, CharmDuration = { 1, 1, 1.25, 1.5, 0, 0, 0 }, BuffExtensionDuration = 0.25, InitialCastSpeed = 75, TouchSpeed = 150, TouchRadius = 150, Effect1Amount = { 100, 100, 200, 300, 0, 0, 0 }, Effect2Amount = 4, Effect3Amount = { 1, 1, 1.25, 1.5, 0, 0, 0 }, Effect4Amount = 0.25, Effect5Amount = 75, Effect6Amount = 150, Effect7Amount = 150, Effect8Amount = { 130, 130, 110, 90, 0, 0, 0 } },
        calc = {
            TotalDamageTooltip = function(T, v, c) return v("BaseDamage") + 0.5 * T.ap() end,
        },
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            RK.endR(T)
            T.play("sfx_Rakan_RakanR_OnCast", 0.9)
            T.play("sfx_Rakan_RakanR_buffactivate_trail", 0.8)
            T.vfx("Rakan_R_activate", { model = true })
            T.buff("Quickness", { ms = sp.dv.InitialCastSpeed / 100, seconds = sp.dv.Duration })
            p.r = { left = T.frames(sp.dv.Duration), rank = ctx.rank, touched = {},
                fx = T.vfx("Rakan_R_Avatar", { model = true, track = sp.dv.Duration }),
                trail = T.vfx("Rakan_R_Rush_Trail", { model = true, track = sp.dv.Duration }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { pCd = T.frames(10), eCasts = 0, swingN = 1 } end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            local i = n % 2 + 1
            p.swingN = i
            p.close = player.Position:Distance(t.Position) - (t.Size or 0) <= T.lu(RK.CLOSE)
            if p.close then
                local ev = i == 1 and "RakanBasicAttackShort" or "RakanBasicAttackShort2"
                T.vo("vo_Rakan_" .. ev .. "_cast3D", 0.1)
                return i == 1 and "rakan_melee_attack1" or "rakan_melee_attack2", "sfx_Rakan_" .. ev
            end
            local ev = i == 1 and "RakanBasicAttack" or "RakanBasicAttack2"
            T.vo("vo_Rakan_" .. ev .. "_cast3D", 0.1)
            return i == 1 and "rakan_attack1" or "rakan_attack2", "sfx_Rakan_" .. ev
        end,
        autoMissile = function(T)
            local p = T.state().p
            if p.close then return p.swingN == 1 and "Rakan_BA_close_trail_01" or "Rakan_BA_close_trail_02" end
            return p.swingN == 1 and "Rakan_BA_trail_01" or "Rakan_BA_trail_02"
        end,
        autoHitVfx = function(T, crit)
            local p = T.state().p
            if crit then return "Rakan_BA_crit_tar_01" end
            if p.close then return "Rakan_BA_close_tar_01" end
            return p.swingN == 1 and "Rakan_BA_tar_01" or "Rakan_BA_tar_02"
        end,
        onAutoHit = function(T, player, t) if not t.isGrid then RK.passiveHit(T, t) end end,
        locomotion = function(T, moving)
            if T.state().p.r then return moving and "rakan_spell4_run" or "rakan_spell4_idle", 513.5 end
        end,
        tick = function(T, player)
            local p, pv = T.state().p, D.passive
            -- Fey Feathers
            if p.pSh then
                if p.pSh.sh.amount <= 0 or p.pSh.sh.left <= 0 then
                    T.vfxStop(p.pSh.fx)
                    T.vfx("Rakan_P_Shield_self_Break", { model = true })
                    p.pSh = nil
                    p.pCd = T.frames(T.calc(pv, "ShieldCooldown", 1))
                end
            else
                p.pCd = p.pCd - 1
                if p.pCd <= 0 then
                    T.vfx("Rakan_P_shield_activate", { model = true })
                    T.play("sfx_Rakan_RakanPassiveReady_buffactivate", 0.7)
                    T.play("sfx_Rakan_RakanPassiveReady_shield", 0.6)
                    p.pSh = { sh = T.shield(T.calc(pv, "TotalShield", 1), 3600), fx = T.vfx("Rakan_P_shield_self", { model = true, track = 3600 }) }
                end
            end
            -- Gleaming Quill's heal
            local q = p.qHeal
            if q then
                q.left = q.left - 1
                if q.left <= 0 then
                    p.qHeal = nil
                    T.vfxStop(q.fx)
                    T.heal(player, T.calc(D.Q, "TotalHeal", q.rank))
                    T.vfx("Rakan_Q_heal", { model = true })
                    T.vfx("Rakan_Q_heal_avatar", { model = true })
                    T.play("sfx_Rakan_RakanQMark_buffdeactivate_heal", 0.8)
                end
            end
            -- Grand Entrance's spin
            local w = p.w
            if w then
                w.left = w.left - 1
                if w.left <= 0 then p.w = nil; RK.spin(T, player, w) end
            end
            -- Battle Dance's shield
            local e = p.eSh
            if e and (e.sh.left <= 0 or e.sh.amount <= 0) then RK.endE(T, e.sh.amount <= 0) end
            -- The Quickness
            if p.r then
                p.r.left = p.r.left - 1
                if p.r.left <= 0 then RK.endR(T) else RK.touch(T, player) end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            RK.endR(T)
            if p.qHeal then T.vfxStop(p.qHeal.fx); p.qHeal = nil end
            p.w = nil
        end,
    },
}) D = kit.def
