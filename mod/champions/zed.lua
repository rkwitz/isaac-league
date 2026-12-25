-- Zed. Numbers from ../reference/league/zed (scripts/champ_info.py zed), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local ZD = {}
ZD.Q_RANGE, ZD.Q_SPEED, ZD.Q_WIDTH = 925, 1700, 50    -- ZedQMissile: castRange, mSpeed, width
ZD.Q_PASS = 0.6                                         -- PassThroughDamage: 60% after the first enemy
ZD.W_SPEED = 2500                                       -- ZedWMissile's speed
ZD.R_WAIT, ZD.R_DASH = 0.35, 0.35                       -- the wiki: 0.6 s untargetable (0.25 of it the cast), a 0.35 s dash
ZD.R_PAST = 125                                         -- he lands 125 past the target
ZD.R_SWAP_LOCK = 0.5                                    -- RReactivateCD
ZD.LENS = { zed_idle1 = 3.37, zed_spell1 = 1.57, zed_spell2 = 1.03, zed_spell3 = 1.03, zed_death = 0.3 }

function ZD.p(T) return T.state().p end
local function alive(e) return e and e:Exists() and not e:IsDead() and e.HitPoints > 0 end

-- Contempt for the Weak: an attack on an enemy under half health adds 5 / 7.5 / 10% (levels 1 / 7 / 17) of its max
-- health as magic damage; monsters take 75%, capped at 175. Champions (Isaac's bosses) only once every 10 s each
function ZD.pctMaxHp(T)
    local lv = T.level()
    return lv >= 17 and 0.1 or (lv >= 7 and 0.075 or 0.05)
end
function ZD.contempt(T, player, e)
    local p, sp = ZD.p(T), D.passive
    if e.isGrid or not alive(e) or e.HitPoints >= e.MaxHitPoints * sp.dv.CurrentHealthThreshold then return end
    local h, now = GetPtrHash(e), T.frame()
    local champ = T.isChampion(e)
    if champ and p.cdUntil[h] and now < p.cdUntil[h] then return end
    if champ then p.cdUntil[h] = now + T.frames(sp.dv.PerUnitCD) end
    local frac = ZD.pctMaxHp(T)
    if champ then T.maxHpDamage(player, e, frac, "magic")
    else T.maxHpDamage(player, e, frac * sp.dv.MonsterDamageMod, "magic", sp.dv.MonsterDamageCap) end
    T.vfx("Zed_Passive_Proc_tar", { follow = e, height = T.midHeight(e) })
end

-- Shadows: Zed's own model, standing still, mimicking Razor Shuriken and Shadow Slash
function ZD.shadow(T, pos, sec, kind)
    local s
    s = T.pet({ model = "zed", pos = pos, seconds = sec, fixed = true, range = 0,
        anims = { idle = "zed_idle1", run = "zed_idle1", attacks = { "zed_idle1" }, death = "zed_death", dormant = "zed_idle1" },
        lens = ZD.LENS,
        onEnd = function(T, pet)
            T.vfx("Zed_CloneDeath", { pos = pet.pos })
            local p = ZD.p(T)
            if p.w == pet then p.w = nil; T.state().s.W.recast = nil end
            if p.rs == pet then p.rs = nil; T.state().s.R.recast = nil end
        end })
    s.dormant, s.kind, s.yaw = true, kind, ZD.p(T).yaw or 0
    T.petVfx(s, "Zed_Clone_Idle", sec)
    return s
end
function ZD.shadows(T)
    local p, out = ZD.p(T), {}
    for _, k in ipairs({ "w", "rs" }) do   -- (p.w may be nil: ipairs would stop there)
        local s = p[k]
        if s and not s.dying and not s.gone and not s.moving then out[#out + 1] = s end
    end
    return out
end
function ZD.shadowAct(T, s, anim, toward)
    s.anim, s.time, s.flags = anim, 0, 2
    if toward then
        local d = toward - s.pos
        if d:Length() > 1 then s.yaw = math.atan(d.X, d.Y) end
    end
end
-- swapping places with a shadow
function ZD.swap(T, player, s, buf)
    if not s or s.dying or s.gone or s.moving then return end
    local a, b = player.Position, s.pos
    T.vfx("Zed_CloneSwap", { pos = a })
    T.vfx("Zed_CloneSwap", { pos = b })
    T.stopMoving()
    player.Position, s.pos = b, a
    player.Velocity = Vector(0, 0)
    T.vfx(buf, { model = true })
end

-- the energy back when he and a shadow hit the same enemy with one cast (once per cast)
function ZD.mark(T, cast, e, src)
    if e.isGrid then return end
    local h = GetPtrHash(e)
    local m = cast.who[h] or {}
    cast.who[h] = m
    m[src] = true
    if m.zed and m.shadow and not cast.restored and T.rank("W") > 0 then
        cast.restored = true
        T.restoreMana(T.val(D.W.dv.EnergyRestoreDoubleHit, T.rank("W")))
    end
end

-- Razor Shuriken: Zed and each shadow throw at the target point; full damage to the first enemy, 60% after
function ZD.shuriken(T, ctx)
    local sp, player = ctx.sp, ctx.player
    local aim = (ctx.point or ctx.aim) or (player.Position + ctx.dir * T.lu(ZD.Q_RANGE))
    local cast = { who = {} }
    local function throw(from, src)
        local d = aim - from
        local dir = d:Length() > 1 and d:Normalized() or ctx.dir
        local sub = { player = player, sp = sp, rank = ctx.rank, key = "Q", dir = dir, hits = {}, cast = cast, src = src }
        T.launch(sub, { from = from, dir = dir, range = ZD.Q_RANGE, speed = ZD.Q_SPEED, width = ZD.Q_WIDTH, pierce = true,
            vfx = "Zed_Q_Mis", height = 40,
            spec = { dmgType = "physical", vfx = { hit = "Zed_Q_tar" },
                dmg = function(T, rank, c, e)
                    local first = not c.first
                    c.first = true
                    return T.calc(sp, "TotalDamage", rank) * (first and 1 or ZD.Q_PASS)
                end,
                onHit = function(T, c, e)
                    T.play(c.src == "zed" and "sfx_Zed_ZedShurikenMisOne_hit" or "sfx_Zed_ZedShurikenMisTwo_hit", 0.5)
                    local m = cast.who[GetPtrHash(e)]
                    if m and ((c.src == "zed" and m.shadow) or (c.src == "shadow" and m.zed)) then
                        T.vfx("Zed_Q_Tar_Double", { follow = e, height = T.midHeight(e) })
                    end
                    ZD.mark(T, cast, e, c.src)
                end } })
    end
    T.play("sfx_Zed_ZedQMissile_OnMissileLaunch", 0.6)
    throw(player.Position, "zed")
    for _, s in ipairs(ZD.shadows(T)) do
        ZD.shadowAct(T, s, "zed_spell1", aim)
        T.play("sfx_ZedShadow_ZedQ_OnCast", 0.5)
        throw(s.pos, "shadow")
    end
end

-- Living Shadow: the shadow dashes out to his aim and stays 5.25 s; recast swaps
function ZD.living(T, ctx)
    local p, sp, player = ZD.p(T), ctx.sp, ctx.player
    if p.w then T.petEnd(p.w) end
    local to = T.room():GetClampedPosition(T.clamp(player.Position, (ctx.point or ctx.aim) or (player.Position + ctx.dir * T.lu(sp.range)), sp.range), 10)
    local s = ZD.shadow(T, player.Position, sp.dv.ShadowDuration, "w")
    s.moving, s.to = true, to
    s.mis = T.vfx("Zed_W_Mis", { pos = player.Position, dir = ctx.dir, height = 40, track = 1 })
    p.w = s
    T.play("sfx_Zed_ZedShadowDashMissile_OnMissileLaunch", 0.6)
    T.state().s.W.recast = { left = T.frames(sp.dv.SwapTimeLimit), text = "W" }
end
function ZD.wTick(T)
    local s = ZD.p(T).w
    if not s or not s.moving then return end
    local d = s.to - s.pos
    local step = T.perFrame(ZD.W_SPEED)
    if d:Length() <= step then
        s.pos, s.moving = s.to, nil
        T.vfxStop(s.mis)
        T.play("sfx_Zed_ZedWShadowBuff_OnBuffActivate", 0.5)
        if s.queued then s.queued = nil; ZD.swapW(T, T.player()) end
    else
        s.pos = s.pos + d:Normalized() * step
        s.yaw = math.atan(d.X, d.Y)
        T.moveVfx(s.mis, s.pos, d:Normalized())
    end
end
function ZD.swapW(T, player)
    local s = ZD.p(T).w
    if not s then return true end
    if s.moving then s.queued = true; return true end   -- the wiki: a recast during the dash swaps once it lands
    ZD.swap(T, player, s, "Zed_W_cloneswap_buf")
    T.play("sfx_Zed_ZedW2_OnCast", 0.7)
    T.vo("vo_Zed_ZedW2_cast3D", 0.3)
    T.state().s.W.recast = nil
    return true
end

-- Shadow Slash: Zed (315) and each shadow (290) slash. Each enemy takes the damage once; a shadow's slash slows,
-- two or more slow harder. Each champion his own slash hits takes 3 s off Living Shadow
function ZD.slash(T, ctx)
    local sp, player = ctx.sp, ctx.player
    local cast, n = { who = {} }, {}
    local hit = {}
    local function slash(pos, radius, src)
        for _, e in ipairs(T.enemiesNear(pos, T.lu(radius))) do
            if not e.isGrid and T.validTarget(e) then
                local h = GetPtrHash(e)
                if not hit[h] then
                    hit[h] = true
                    T.hit(ctx, e)
                    if src == "zed" and T.isChampion(e) then
                        local st = T.state().s.W
                        st.cd = math.max(0, st.cd - T.frames(sp.dv.ShadowHitCDR))
                    end
                end
                if src == "shadow" then n[h] = { e = e, n = ((n[h] or {}).n or 0) + 1 } end
                ZD.mark(T, cast, e, src)
            end
        end
    end
    T.vfx("Zed_E_Cas", { model = true })
    slash(player.Position, sp.dv.ZedRadius, "zed")
    for _, s in ipairs(ZD.shadows(T)) do
        ZD.shadowAct(T, s, "zed_spell2")
        T.vfx("Zed_E_Cas_Shadow", { pos = s.pos })
        T.play("sfx_Zed_ZedPBAOE_buffactivate", 0.4)
        slash(s.pos, sp.dv.ShadowRadius, "shadow")
    end
    for _, v in pairs(n) do
        T.slow(v.e, -T.val(v.n >= 2 and sp.dv.MoveSpeedModBonus or sp.dv.MoveSpeedMod, ctx.rank), sp.dv.SlowDuration)
    end
end

-- Death Mark: untargetable, he vanishes, then dashes 125 past the enemy and marks it for 3 s (ghosted, the mark
-- storing RDamageAmp of all he deals to it); then it pops for his AD plus the store. A shadow stays where he cast:
-- recast to swap, 0.5 s after he lands
function ZD.deathMark(T, ctx)
    local p, sp, player = ZD.p(T), ctx.sp, ctx.player
    local t = ctx.target
    if not alive(t) then return end
    if p.rs then T.petEnd(p.rs) end
    p.yaw = math.atan(ctx.dir.X, ctx.dir.Y)
    p.rs = ZD.shadow(T, player.Position, sp.dv.RShadowDurationDisplayed, "r")
    p.rv = { left = T.frames(ZD.R_WAIT), t = t, ctx = ctx }
    T.vfx("Zed_R_Dash", { pos = player.Position })
    T.vfx("Zed_R_target_tell", { follow = t, height = T.midHeight(t) })
    T.stopMoving()
end
function ZD.rTick(T, player)
    local p, sp = ZD.p(T), D.R
    local v = p.rv
    if v then
        v.left = v.left - 1
        if v.left <= 0 then
            p.rv = nil
            local t = v.t
            if not alive(t) then p.rIn = nil; return end
            local d = t.Position - player.Position
            local dir = d:Length() > 1 and d:Normalized() or v.ctx.dir
            local to = T.room():GetClampedPosition(t.Position + dir * T.lu(ZD.R_PAST), 10)
            local speed = math.max(300, (to - player.Position):Length() / T.LU / ZD.R_DASH)
            p.rIn = true
            T.dash(v.ctx, to, speed, { onEnd = function()
                p.rIn = nil
                if not alive(t) then return end
                T.vfx("Zed_R_tar_Impact", { follow = t, height = T.midHeight(t) })
                T.play("sfx_Zed_ZedR_OnHit", 0.7)
                T.play("sfx_Zed_ZedUltExecute_buffactiavte", 0.5)
                p.mark = { t = t, h = GetPtrHash(t), left = T.frames(sp.dv.RDeathMarkDuration), stored = 0, rank = v.ctx.rank, ctx = v.ctx,
                           fx = T.vfx("Zed_R_tar_TargetMarker", { follow = t, height = T.midHeight(t), track = sp.dv.RDeathMarkDuration }) }
                p.ghost = T.frames(sp.dv.RDeathMarkDuration)
                p.rLock = T.frames(ZD.R_SWAP_LOCK)
                if p.rs then T.state().s.R.recast = { left = math.max(1, p.rs.left), text = "R" } end
                T.resetAttack()
            end })
        end
    end
    if p.ghost and p.ghost > 0 then p.ghost = p.ghost - 1 end
    if p.rLock and p.rLock > 0 then p.rLock = p.rLock - 1 end
    local m = p.mark
    if m then
        m.left = m.left - 1
        if not alive(m.t) then T.vfxStop(m.fx); p.mark = nil
        elseif m.left <= 0 then
            p.mark = nil
            T.vfxStop(m.fx)
            local dmg = T.calc(sp, "RCalculatedDamage", m.rank) + m.stored
            T.vfx("Zed_R_tar_DelayedDamage", { follow = m.t, height = T.midHeight(m.t) })
            T.damage(player, m.t, dmg, "physical")
            local dead = not alive(m.t)
            T.vfx(dead and "Zed_R_Tar_pop_Kill" or "Zed_R_Tar_pop_noKill", { pos = m.t.Position, height = T.midHeight(m.t) })
            T.play("sfx_Zed_ZedUlt_hit", 0.7)
            T.play(dead and "sfx_Zed_ZedUltExecute_buffdeactivate2" or "sfx_Zed_ZedUltExecute_buffdeactivate", 0.6)
        end
    end
end
function ZD.swapR(T, player)
    local p = ZD.p(T)
    if not p.rs or (p.rLock or 0) > 0 or p.rv or p.rIn then return true end
    ZD.swap(T, player, p.rs, "Zed_R_cloneswap_buf")
    T.play("sfx_Zed_ZedR2_OnCast", 0.7)
    T.state().s.R.recast = nil
    return true
end

local kit = T.define("zed", {
    base = { hp = 654, hpLvl = 99, regen = 7, regenLvl = 0.65, ad = 63, adLvl = 3.4, armor = 32, armorLvl = 4.7, mr = 29, mrLvl = 2.05, ms = 345, range = 125, as = 0.651, asLvl = 0.033, windupOffset = -0.1024 },
    mana = { 200, 0, 10, 0 },   -- Energy: 200, 50 every 5 s (shown on the mana bar)
    anims = {
        idle = "zed_idle1", run = "zed_run_fast", death = "zed_death", runSpeed = 305.3,   -- the run clip's own speed (feet) x skin scale
        spawn = "zed_spawn",   -- played in the recall arrival beam
        len = {
            zed_attack1 = 1.53, zed_attack2 = 1.53, zed_attack2_part1 = 1.03, zed_attack_passive = 1.03,
            zed_attack_spell4 = 1.03, zed_channel = 0.7, zed_channel_leadin = 0.43, zed_channel_wndup = 0.7,
            zed_crit = 1.47, zed_dance = 9.37, zed_dance_leadin = 1.17, zed_death = 5.37,
            zed_idle1 = 3.37, zed_idle2 = 4.37, zed_idle3 = 4.1, zed_idle4 = 5.93,
            zed_idle_leadin1 = 0.53, zed_idle_leadin2 = 0.53, zed_idle_leadin3 = 3.77, zed_joke_kg_loss = 4.57,
            zed_joke_kg_win = 3.73, zed_laugh = 3.37, zed_recall = 1.03, zed_recall_leadout = 0.87,
            zed_recall_windup = 7.53, zed_run = 1.03, zed_run_fast = 1.03, zed_run_haste = 1.23,
            zed_run_leadin = 1.3, zed_spawn = 1.5, zed_spell1 = 1.57, zed_spell2 = 1.03,
            zed_spell2_cast = 0.6, zed_spell3 = 1.03, zed_spell4_leadin = 1.67, zed_spell4_strike = 1.03,
            zed_taunt_kg = 9.3,
        },
        impact = { zed_attack1 = 9.5, zed_attack2 = 9.5, zed_crit = 9.5 },   -- castFrame
    },
    attack = {
        anims = { "zed_attack1", "zed_attack2" }, crit = "zed_crit",
        snd = { "sfx_Zed_ZedBasicAttack", "sfx_Zed_ZedBasicAttack2" },
        hit = "Zed_BA_tar", critHit = "Zed_BA_tar",
    },
    greet = "vo_Zed_Move2DStandard",
    killVo = "vo_Zed_Laugh3DGeneral",
    -- Contempt for the Weak: max-health magic damage on attacks against enemies under half health (ZD.contempt)
    passive = {
        name = "Contempt for the Weak",
        dv = { CurrentHealthThreshold = 0.5, PerUnitCD = 10, MonsterDamageCap = 175, MonsterDamageMod = 0.75, ShenZedQuestKillCount = 2, ShenZedQuestBonus = 0.02 },
        calc = {
            MaxHPDamage = function(T, v, c) return ZD.pctMaxHp(T) end,
        },
        pct = { MaxHPDamage = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Razor Shuriken: he and his shadows throw at the target point (ZD.shuriken)
    Q = {
        name = "Razor Shuriken", spell = "ZedQ",
        indicatorFrom = function(T)   -- his shadows throw it too
            local out = {}
            for _, s in ipairs(ZD.shadows(T)) do out[#out + 1] = s.pos end
            return out
        end,
        kind = "line",
        cd = 6, cost = { 75, 70, 65, 60, 55, 50 }, cast = 0.25, anim = "zed_spell1", range = 925, width = 50,
        vfx = { cast = "Zed_Q_Cas" },
        snd = { cast = "sfx_Zed_ZedQ_OnCast", hit = false },
        vo = "vo_Zed_ZedQ_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 40, 80, 120, 160, 200, 240, 280 }, BonusADRatio = 1 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("BonusADRatio") * T.bonusAd() end,
            PassThroughDamage = function(T, v, c) return (c("TotalDamage")) * (0.6) end,
        },
        fire = function(T, ctx) ZD.shuriken(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Living Shadow: a shadow dashes out and stays; recast swaps; energy when he and a shadow hit one enemy
    -- (ZD.living, ZD.swapW, ZD.mark)
    W = {
        name = "Living Shadow", spell = "ZedW",
        kind = "custom",
        cd = { 20, 20, 19, 18, 17, 16, 16 }, cost = { 40, 35, 30, 25, 20, 15 }, cast = 0.25, anim = "zed_spell2_cast", range = 700,
        snd = { cast = "sfx_Zed_ZedShadowDash_OnCast", hit = false },
        vo = "vo_Zed_ZedW_cast3D", voChance = 0.3,
        dv = { RecastRange = 2000, MimickRange = 25000, SwapTimeLimit = 5.25, EnergyRestoreDoubleHit = { 25, 30, 35, 40, 45, 50, 55 }, ShadowDuration = 5.25, ShadowDurationTooltip = 5, Effect1Amount = 5.25, Effect3Amount = { 25, 30, 35, 40, 45, 50, 55 }, Effect4Amount = 5.25, Effect5Amount = 5 },
        fire = function(T, ctx) ZD.living(T, ctx) end,
        recast = function(T, rc, player, aim) return ZD.swapW(T, player) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Shadow Slash: he and his shadows slash; shadow slashes slow (ZD.slash)
    E = {
        name = "Shadow Slash", spell = "ZedE",
        kind = "self",
        cd = { 5, 5, 4.5, 4, 3.5, 3, 3 }, cost = 40, cast = 0.25, anim = "zed_spell2", radius = 290,
        vfx = { hit = "Zed_E_tar" },
        snd = { cast = "sfx_Zed_ZedE_cast", hit = "sfx_Zed_ZedE_hit" },
        vo = "vo_Zed_ZedE_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 47.5, 70, 92.5, 115, 137.5, 160, 182.5 }, ADRatio = 0.7, MoveSpeedMod = { -0.15, -0.2, -0.25, -0.3, -0.35, -0.4, -0.45 }, MoveSpeedModBonus = { -0.225, -0.3, -0.375, -0.45, -0.525, -0.6, -0.675 }, SlowDuration = 1.5, ShadowHitCDR = 3, ZedRadius = 315, ShadowRadius = 290 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("ADRatio") * T.bonusAd() end,
        },
        dmg = { calc = "TotalDamage", type = "physical" },
        fire = function(T, ctx) ZD.slash(T, ctx) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Death Mark: vanish, dash past an enemy, mark it; a shadow where he cast, recast to swap (ZD.deathMark, ZD.rTick)
    R = {
        name = "Death Mark", spell = "ZedR",
        kind = "target",
        cd = { 120, 120, 110, 100, 100, 100, 100 }, cast = 0.25, anim = "zed_spell4_leadin", range = 625,
        vfx = { cast = "Zed_R_cas" },
        snd = { cast = "sfx_Zed_ZedR_OnCast", hit = false },
        vo = "vo_Zed_ZedR_cast3D", voChance = 0.8,
        dv = { RDamageAmp = { 0.1, 0.25, 0.4, 0.55, 0.7, 0.85, 1 }, RReactivateCD = 0.5, RShadowDurationDisplayed = 7.5, RDeathMarkDuration = 3, RCanSwapBuffDuration = 7.5, RGhostedDuration = 4, RVisionDuration = 0.5 },
        calc = {
            RCalculatedDamage = function(T, v, c) return 1 * T.totalAd() end,
        },
        fire = function(T, ctx) ZD.deathMark(T, ctx) end,
        recast = function(T, rc, player, aim) return ZD.swapR(T, player) end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { cdUntil = {} } end,
        onAutoHit = function(T, player, t) ZD.contempt(T, player, t) end,
        -- the mark stores a share of all he (and his shadows) deal to its target
        dealing = function(T, e, dmg)
            local m = ZD.p(T).mark
            if m and not e.isGrid and GetPtrHash(e) == m.h then m.stored = m.stored + dmg * T.val(D.R.dv.RDamageAmp, m.rank) end
        end,
        ghost = function(T) return (ZD.p(T).ghost or 0) > 0 end,
        ignoreHit = function(T) local p = ZD.p(T); return p.rv ~= nil or p.rIn ~= nil end,   -- untargetable in Death Mark
        modelScale = function(T) if ZD.p(T).rv then return 0.02 end end,                      -- vanished before the dash
        tick = function(T, player)
            ZD.wTick(T)
            ZD.rTick(T, player)
        end,
        newRoom = function(T)
            local p = ZD.p(T)
            p.w, p.rs, p.rv, p.rIn, p.mark, p.ghost = nil, nil, nil, nil, nil, 0
            p.cdUntil = {}
        end,
    },
}) D = kit.def
