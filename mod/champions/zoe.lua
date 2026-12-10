-- Zoe. Numbers from ../reference/league/zoe (scripts/champ_info.py zoe), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local ZO = {}
ZO.P_SECONDS = 5                                -- wiki: the next attack within 5 s
ZO.Q_RANGE, ZO.Q_RECAST_SPEED, ZO.Q_LINGER, ZO.Q_RECAST = 800, 2500, 1, 0.25
ZO.Q_FULL = 1500                                -- distance the recast must fly for the whole +150% (wiki gives no curve: linear)
ZO.Q_RECAST_W = 140                             -- wiki: the redirected star is wider (100 -> 140)
ZO.W_BOLTS, ZO.W_ORBIT, ZO.W_RANGE, ZO.W_GAP = 3, 10, 525, 0.2
ZO.SHARD_CHANCE, ZO.SHARD_LIFE, ZO.SHARD_HOLD = 0.1, 20, 60   -- wiki: 10% of minions carry one, 20 s on the ground, 60 s held
ZO.E_TRAP_R = 100                               -- the trap's trigger radius (the wiki's 100 check at the end of the path)
ZO.E_EXTEND = 1000                              -- how far past terrain the bubble may go to land
ZO.R_RANGE, ZO.R_STAY, ZO.R_BACK = 575, 1, 25

function ZO.p(T) return T.state().p end

-- More Sparkles!: after an ability, the next attack or Spell Thief bolt deals PassiveDamage
function ZO.spark(T)
    local p = ZO.p(T)
    p.spark = T.frames(ZO.P_SECONDS)
    T.vfxStop(p.sparkFx)
    p.sparkFx = T.vfx("Zoe_P_buf", { model = true, track = ZO.P_SECONDS })
end
function ZO.sparkHit(T, player, e)
    local p = ZO.p(T)
    if (p.spark or 0) <= 0 or e.isGrid or not T.validTarget(e) then return end
    p.spark = 0
    T.vfxStop(p.sparkFx)
    T.damage(player, e, T.calc(D.passive, "PassiveDamage", 1), "magic", true)
end

-- Paddle Star!: the first flight; the recast sends the star from where it is toward the cursor, faster and wider,
-- until it is 800 out from Zoe; its damage grows 0-150% with the recast's own distance
function ZO.qLaunch(T, ctx, from, dir, recast)
    local p, sp, player = ZO.p(T), D.Q, ctx.player
    local q = { rank = ctx.rank, recast = recast, from = from, age = 0 }
    p.q = q
    q.m = T.launch(ctx, { from = from, dir = dir, range = recast and 5000 or ZO.Q_RANGE, speed = recast and ZO.Q_RECAST_SPEED or sp.speed,
        width = recast and ZO.Q_RECAST_W or sp.width, height = 50, vfx = recast and "Zoe_Q_mis_02" or "Zoe_Q_mis_01",
        onArrive = function(T, c, t) ZO.qBlast(T, c, t.Position, q) end })
    q.m.onEnd = function(T, c, pos)
        if q.done then return end
        if recast then ZO.qBlast(T, c, pos, q, true); return end
        -- the star waits at the end of its flight for a recast
        q.linger, q.pos = T.frames(ZO.Q_LINGER), pos
        q.fx = T.vfx("Zoe_Q_Mis_Linger", { pos = pos, height = 50, track = ZO.Q_LINGER })
        T.play("sfx_Zoe_ZoeQ_mis_linger", 0.6)
    end
    return q
end
function ZO.qBlast(T, ctx, pos, q, fizzle)
    local p, sp, player = ZO.p(T), D.Q, ctx.player
    q.done = true
    if p.q == q then p.q = nil; T.state().s.Q.recast = nil; T.startCd("Q") end
    T.vfxStop(q.fx)
    if fizzle then T.vfx("Zoe_Q_Mis_01_end_child", { pos = pos }); return end
    local mult = 1
    if q.recast then mult = 1 + 1.5 * math.min(1, pos:Distance(q.from) / T.lu(ZO.Q_FULL)) end
    T.vfx("Zoe_Q_Tar", { pos = pos })
    T.play(mult > 2 and "sfx_Zoe_ZoeQMis2_big_hit" or (q.recast and "sfx_Zoe_ZoeQMis2_OnHit" or "sfx_Zoe_ZoeQMissile_OnHit"), 0.9)
    if mult > 2 then T.vo("vo_Zoe_ZoeQMis2_big_hit", 0.4) end
    for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.radius))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(sp, "TotalDamageTooltip", q.rank) * mult, "magic", true)
        end
    end
end
function ZO.qTick(T, player)
    local p = ZO.p(T)
    local q = p.q
    if not q then return end
    q.age = q.age + 1
    if q.linger then
        q.linger = q.linger - 1
        if q.linger <= 0 then
            q.done = true; p.q = nil; T.state().s.Q.recast = nil
            T.vfxStop(q.fx)
            T.vfx("Zoe_Q_Mis_01_end_child", { pos = q.pos })
            T.startCd("Q")
        end
    elseif q.recast and q.m then
        -- the redirected star flies on until it is 800 out from her
        local d = q.m.pos - player.Position
        if d:Length() > T.lu(ZO.Q_RANGE) and d:Dot(q.m.dir) > 0 then q.m.left = 0 end
    end
end

-- Spell Thief: Wheeeee (Spell Thief or a "summoner spell", here an Isaac active item): Move Speed and three bolts
-- that fly one at a time at her attack target or the nearest enemy within 525 over the next 10 s
function ZO.wheee(T)
    local p, sp = ZO.p(T), D.W
    local rank = math.max(1, T.rank("W"))
    T.buff("Wheeeee", { ms = T.val(sp.dv.MovementSpeed, rank), seconds = T.val(sp.dv.MSDuration, rank), decay = true })
    T.vfx("Zoe_W_P_cas", { model = true })
    T.play("sfx_Zoe_ZoeWPassive_OnCast", 0.8)
    T.vfxStop(p.boltsFx)
    p.bolts = { n = ZO.W_BOLTS, left = T.frames(ZO.W_ORBIT), gap = 0, rank = rank }
    p.boltsFx = T.vfx("Zoe_Base_W_P_buf", { model = true, track = ZO.W_ORBIT })
end
function ZO.boltTick(T, player)
    local p, sp = ZO.p(T), D.W
    local b = p.bolts
    if not b then return end
    b.left, b.gap = b.left - 1, b.gap - 1
    if b.left <= 0 or b.n <= 0 then p.bolts = nil; T.vfxStop(p.boltsFx); return end
    if b.gap > 0 then return end
    local t = T.S.attackTarget
    if not (t and not t.isGrid and T.validTarget(t) and t.Position:Distance(player.Position) <= T.lu(ZO.W_RANGE)) then
        t = nil
        local bd
        for _, e in ipairs(T.enemiesNear(player.Position, T.lu(ZO.W_RANGE))) do
            if not e.isGrid and T.validTarget(e) and not ZO.asleep(T, e) then
                local d = e.Position:Distance(player.Position)
                if not bd or d < bd then t, bd = e, d end
            end
        end
    end
    if not t then return end
    b.n, b.gap = b.n - 1, T.frames(ZO.W_GAP)
    local ctx = { player = player, rank = b.rank, sp = sp, key = "W", hits = {} }
    T.play("sfx_Zoe_ZoeW_orb_missilelaunch", 0.7)
    T.launch(ctx, { target = t, speed = sp.speed, vfx = "Zoe_W_P_Mis", height = 60,
        onArrive = function(T, c, e)
            T.damage(player, e, T.calc(sp, "MissileDamageTooltip", c.rank), "magic", true)
            ZO.sparkHit(T, player, e)
            T.vfx("Zoe_W_tar", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Zoe_ZoeW_orb_hit", 0.7)
        end })
end
-- the shards: a killed monster drops one 10% of the time; she picks it up by walking over it
function ZO.shardTick(T, player)
    local p = ZO.p(T)
    for i = #p.ground, 1, -1 do
        local g = p.ground[i]
        g.left = g.left - 1
        if g.pos:Distance(player.Position) <= player.Size + 18 then
            table.remove(p.ground, i)
            T.vfxStop(g.fx)
            p.shard = T.frames(ZO.SHARD_HOLD)
            T.vfx("Zoe_W_pickup", { model = true })
            T.play("sfx_Zoe_ZoeW_spellorbland", 0.7)
        elseif g.left <= 0 then
            table.remove(p.ground, i)
            T.vfxStop(g.fx)
        end
    end
    if (p.shard or 0) > 0 then p.shard = p.shard - 1 end
end

-- Sleepy Trouble Bubble: drowsy (slowed) for 1.4 s, then asleep; the first hit on a sleeper deals as much again as
-- true damage (capped)
function ZO.asleep(T, e)
    local s = ZO.p(T).sleep[GetPtrHash(e)]
    return s ~= nil and s.drowsy <= 0
end
function ZO.bubbleHit(T, ctx, e)
    local p, sp, player = ZO.p(T), D.E, ctx.player
    T.damage(player, e, T.calc(sp, "TotalDamageTooltip", ctx.rank), "magic", true)
    T.slow(e, T.val(sp.dv.DrowsySlow, ctx.rank), sp.dv.DrowsyDuration)
    T.vfx("Zoe_E_Tar", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Zoe_ZoeESleepCountDownSlow_buffactivate", 0.8)
    p.sleep[GetPtrHash(e)] = { e = e, rank = ctx.rank, drowsy = T.frames(sp.dv.DrowsyDuration), left = T.frames(sp.dv.SleepDuration),
        fx = T.vfx("Zoe_E_child_timer", { follow = e, height = T.midHeight(e) + 30, track = sp.dv.DrowsyDuration }) }
    if T.isChampion(e) then
        local st = T.state().s.E
        st.cd = math.floor(st.cd * (1 - T.val(sp.dv.CooldownRefresh, ctx.rank)))
    end
end
function ZO.sleepTick(T, player)
    local p, sp = ZO.p(T), D.E
    for h, s in pairs(p.sleep) do
        if not s.e:Exists() or s.e:IsDead() then p.sleep[h] = nil; T.vfxStop(s.fx)
        elseif s.drowsy > 0 then
            s.drowsy = s.drowsy - 1
            if s.drowsy <= 0 then
                T.stun(s.e, sp.dv.SleepDuration)
                T.vfxStop(s.fx)
                s.fx = T.vfx("Zoe_E_Ring_Enemy", { follow = s.e, height = T.midHeight(s.e) + 30, track = sp.dv.SleepDuration })
                T.play("sfx_Zoe_ZoeESleepStun_buffactivate", 0.8)
            end
        else
            s.left = s.left - 1
            if s.left <= 0 then p.sleep[h] = nil; T.vfxStop(s.fx) end
        end
    end
end
function ZO.wake(T, e, dmg)
    local p = ZO.p(T)
    local h = GetPtrHash(e)
    local s = p.sleep[h]
    if not s or s.drowsy > 0 then return end
    p.sleep[h] = nil
    T.vfxStop(s.fx)
    T.stun(e, 0.01)
    p.waking = true
    T.damage(T.player(), e, math.min(dmg, T.calc(D.E, "BreakDamageTooltip", s.rank)), "true", true)
    p.waking = false
    T.vfx("Zoe_E_tar_sleep_BREAK", { follow = e, height = T.midHeight(e) })
    T.play("sfx_Zoe_ZoeESleepStun_OnBuffDeactivate", 0.8)
end
function ZO.trapTick(T, player)
    local p = ZO.p(T)
    for i = #p.traps, 1, -1 do
        local tr = p.traps[i]
        tr.left = tr.left - 1
        local hit
        for _, e in ipairs(T.enemiesNear(tr.pos, T.lu(ZO.E_TRAP_R) + 20)) do
            if not e.isGrid and T.validTarget(e) then hit = e; break end
        end
        if hit or tr.left <= 0 then
            table.remove(p.traps, i)
            T.vfxStop(tr.fx)
            T.play("sfx_Zoe_ZoeEB_pop", 0.8)
            if hit then ZO.bubbleHit(T, tr.ctx, hit) end
        end
    end
end
-- the bubble flies over rocks: landing on one, it goes on to the first free spot
function ZO.landing(pos, dir, lu)
    local room = Game():GetRoom()
    local free = function(q) return room:IsPositionInRoom(q, 0) and room:GetGridCollisionAtPos(q) == GridCollisionClass.COLLISION_NONE end
    if free(pos) then return pos end
    local step = 10
    for d = step, lu, step do
        local q = pos + dir * d
        if not room:IsPositionInRoom(q, 0) then break end
        if free(q) then return q end
    end
    return room:FindFreeTilePosition(pos, 0)
end

-- Portal Jump: a blink, a second there (attacks and abilities but no walking), and back
function ZO.rTick(T, player)
    local p = ZO.p(T)
    local r = p.r
    if not r then return end
    r.left = r.left - 1
    T.stopMoving()
    player.Velocity = Vector(0, 0)
    if r.left <= 0 then
        p.r = nil
        T.vfx("Zoe_R_portal_exit", { pos = player.Position })
        player.Position = r.back
        T.vfx("Zoe_R_portal_entrance", { pos = r.back })
        T.play("sfx_Zoe_ZoeR_buffonactivate", 0.7)
    end
end

-- Isaac's active items stand in for summoner spells (Wheeeee)
T.mod:AddCallback(ModCallbacks.MC_USE_ITEM, function()
    if T.champ() == "zoe" and T.state() and T.rank("W") > 0 then ZO.wheee(T) end
end)

local kit = T.define("zoe", {
    base = { hp = 630, hpLvl = 106, regen = 7.5, regenLvl = 0.6, ad = 58, adLvl = 3.3, armor = 21, armorLvl = 4.7, mr = 30, mrLvl = 1.3, ms = 340, range = 550, as = 0.658, asLvl = 0.025, windupOffset = -0.1385 },
    mana = { 425, 25, 1.6, 0.13 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "zoe_idle1", run = "zoe_run_variant01", death = "zoe_death", runSpeed = 366.6,   -- the run clip's own speed (feet) x skin scale
        spawn = "zoe_respawn",   -- played in the recall arrival beam
        len = {
            idle_to_run = 1.37, ["spell1_-180"] = 0.8, ["spell1_-90"] = 0.8, spell1_180 = 0.8,
            spell1_90 = 0.8, ["spell1_b_-180"] = 0.53, ["spell1_b_-90"] = 0.53, spell1_b_180 = 0.53,
            spell1_b_90 = 0.53, spell1_b_base = 0.53, spell1_b_to_idle = 1.33, spell1_b_to_run = 0.87,
            spell1_base = 0.8, spell1_to_idle = 2.7, spell1_to_run = 1.03, zoe_attack1 = 2.17,
            zoe_attack2 = 2.17, zoe_attack3 = 2.17, zoe_channel_loop = 1.37, zoe_channel_wndup = 1.37,
            zoe_dance = 6.4, zoe_death = 2.5, zoe_empowered_attack = 0.97, zoe_empowered_attack_to_run = 0.7,
            zoe_empowered_to_idle = 0.77, zoe_idle1 = 4.43, zoe_idle1_in = 3.87, zoe_idle2 = 3.5,
            zoe_idle2_in = 3.47, zoe_idle3 = 5.37, zoe_idle3_in = 4.07, zoe_idle_to_hasterun = 1.1,
            zoe_into_yoyo_idle1 = 1.9, zoe_joke_loop = 1.97, zoe_joke_start = 11.6, zoe_laugh = 4.3,
            zoe_orbs = 5.37, zoe_orbs_into = 0.57, zoe_recall = 9.03, zoe_respawn = 2.93,
            zoe_run1 = 1.37, zoe_run_haste = 1.1, zoe_run_slow = 1.1, zoe_run_variant01 = 0.73,
            zoe_run_variant01_to_run = 2.23, zoe_run_variant02 = 1, zoe_run_variant02_to_run = 1.7, zoe_runhomeguard = 2.37,
            zoe_runhomeguard_into = 1.53, zoe_runhomeguard_out = 1.57, zoe_skippingrope_idle01 = 0.47, zoe_skippingrope_idle02 = 2.2,
            zoe_skippingrope_into = 1.8, zoe_skippingrope_run01 = 0.47, zoe_spell2 = 0.77, zoe_spell2_missile = 0.53,
            zoe_spell2_missile1_to_hasterun = 1.1, zoe_spell2_missile2 = 0.53, ["zoe_spell2_missile2_-180"] = 0.57, ["zoe_spell2_missile2_-90"] = 0.57,
            zoe_spell2_missile2_180 = 0.57, zoe_spell2_missile2_90 = 0.6, zoe_spell2_missile2_to_hasterun = 1.1, zoe_spell2_missile2_to_idle = 0.37,
            ["zoe_spell2_missile_-180"] = 0.57, ["zoe_spell2_missile_-90"] = 0.57, zoe_spell2_missile_180 = 0.57, zoe_spell2_missile_90 = 0.57,
            zoe_spell2_missile_to_idle = 0.37, zoe_spell3 = 0.73, zoe_spell3_to_idle = 0.8, zoe_spell3_to_run = 0.93,
            zoe_spell4 = 0.83, zoe_spell4_b = 0.83, zoe_spell4_enter = 0.87, zoe_spell4_exit = 0.23,
            zoe_spell4_exit_b = 0.23, zoe_spell4_exit_to_run = 0.67, zoe_taunt = 19.93, zoe_yoyo_attack1 = 2.17,
            zoe_yoyo_idle01 = 4.3, zoe_yoyo_idle02 = 11.53, zoe_yoyo_idle_to_run = 1.37, zoe_yoyo_idlein01 = 1.6,
            zoe_yoyo_run01 = 1.37,
        },
        impact = { zoe_attack3 = 9, zoe_empowered_attack = 7.75, zoe_attack2 = 9, zoe_attack1 = 9 },   -- castFrame
    },
    attack = {
        anims = { "zoe_attack1", "zoe_attack2", "zoe_attack3" }, crit = "zoe_empowered_attack",
        snd = { "sfx_Zoe_ZoeBasicAttack", "sfx_Zoe_ZoeBasicAttack2", "sfx_Zoe_ZoeBasicAttack3" },
        missile = { vfx = "Zoe_BA_mis", speed = 1600 },
        hit = "Zoe_BA_tar", critHit = "Zoe_BA_tar_crit",
    },
    greet = "vo_Zoe_Move2DStandard",
    killVo = "vo_Zoe_Kill3DGeneral",
    -- More Sparkles!: ZO.spark on every cast, ZO.sparkHit on her next attack or Spell Thief bolt
    passive = {
        name = "More Sparkles!",
        dv = { APRatio = 0.2, WPickupDurationMinion = 20, WPickupDurationChampion = 40 },
        calc = {
            PassiveDamage = function(T, v, c) return T.breakpoints(16, 4, { { 7, 6, 0 }, { 12, 8, 0 }, { 15, 10, 0 } }) + v("APRatio") * T.ap() end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Paddle Star!: ZO.qLaunch, ZO.qBlast, ZO.qTick
    Q = {
        name = "Paddle Star!", spell = "ZoeQ",
        kind = "custom", cdAfter = true,
        cd = { 8.5, 8.5, 8, 7.5, 7, 6.5, 6 }, cost = { 40, 45, 50, 55, 60, 65 }, cast = 0.25, anim = "spell1_base",
        range = ZO.Q_RANGE, radius = 175, width = 70, speed = 1200,
        snd = { cast = "sfx_Zoe_ZoeQ_OnCast", mis = false, hit = false },
        vfx = { cast = "Zoe_Q_Cas_Paddle" },
        vo = "vo_Zoe_ZoeQ_OnCast", voChance = 0.3,
        dv = { BaseDamage = { 20, 50, 80, 110, 140, 170, 200 }, APRatio = 0.6, MinionDamageMod = 1 },
        calc = {
            TotalDamageTooltip = function(T, v, c) return v("BaseDamage") + T.breakpoints(2, 2, { { 10, 3, 0 }, { 14, 4, 0 } }) + v("APRatio") * T.ap() end,
            MaxDamageTooltip = function(T, v, c) return (c("TotalDamageTooltip")) * (2.5) end,
        },
        fire = function(T, ctx)
            T.play("sfx_Zoe_ZoeQMissile_OnMissileLaunch", 0.8)
            ZO.qLaunch(T, ctx, ctx.player.Position, ctx.dir, false)
            T.state().s.Q.recast = { left = 1e9, text = "Q", rank = ctx.rank }
        end,
        recast = function(T, rc, player, aim)
            local p = ZO.p(T)
            local q = p.q
            if not q or q.recast or q.age < T.frames(ZO.Q_RECAST) then return false end
            local from = q.linger and q.pos or q.m.pos
            q.done = true
            q.m.left = 0
            T.vfxStop(q.fx)
            T.state().s.Q.recast = nil
            local ctx = { key = "Q", sp = D.Q, rank = q.rank, player = player, hits = {} }
            local dir = T.dirTo(from, aim)
            T.playAction("spell1_b_base", 1, T.dirTo(player.Position, aim), true)
            T.play("sfx_Zoe_ZoeQMis2Warning_OnMissileLaunch", 0.8)
            T.vo("vo_Zoe_ZoeQrecast_OnCast", 0.3)
            ZO.qLaunch(T, ctx, from, dir, true)
            ZO.spark(T)
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Spell Thief: shards from 10% of kills; casting one (or an Isaac active item) is Wheeeee (ZO.wheee, ZO.boltTick)
    W = {
        name = "Spell Thief", spell = "ZoeW",
        kind = "self",
        cd = 0.25, cost = 0, cast = 0, anim = "zoe_spell4", speed = 2000,
        snd = { cast = false, mis = false, hit = false },
        dv = { TotalBaseDamage = { 5, 15, 25, 35, 45, 55, 65 }, TotalAPRatio = 0.1, MoveSpeedMod = { 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8 }, MoveSpeedDuration = { 1.75, 2, 2.25, 2.5, 2.75, 3, 3.25 }, DurationOfSummonerCanCast = 60, MovementSpeed = { 0.3, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8 }, MSDuration = { 2, 2, 2.25, 2.5, 2.75, 3, 3.25 }, Effect2Amount = { 3000, 3000, 4500, 6000, 0, 0, 0 }, Effect3Amount = 0.1, Effect4Amount = 2500, Effect5Amount = 60, Effect6Amount = { 20, 20, 50, 80, 110, 140, 20 }, Effect7Amount = 0.2, Effect9Amount = { 0.3, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8 }, Effect10Amount = { 2, 2, 2.25, 2.5, 2.75, 3, 3.25 } },
        calc = {
            MissileDamageTooltip = function(T, v, c) return v("TotalBaseDamage") + v("TotalAPRatio") * T.ap() end,
        },
        canCast = function(T, ctx) return (ZO.p(T).shard or 0) > 0 end,
        fire = function(T, ctx)
            ZO.p(T).shard = 0
            T.vfx("Zoe_W_SS_YoumusBlade", { model = true })
            ZO.wheee(T)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Sleepy Trouble Bubble: ZO.bubbleHit, the trap (ZO.trapTick), sleep and the wake-up (ZO.sleepTick, ZO.wake)
    E = {
        name = "Sleepy Trouble Bubble", spell = "ZoeE", targeter = "ZoeEb2",
        kind = "custom",
        cd = { 18, 18, 17, 16, 15, 14, 14 }, cost = 80, cast = 0.3, anim = "zoe_spell3", range = 800, speed = 1850,
        snd = { cast = "sfx_Zoe_ZoeE_OnCast", mis = false, hit = false },
        vfx = { cast = "Zoe_E_Cas" },
        vo = "vo_Zoe_ZoeE_OnCast", voChance = 0.3,
        dv = { PercentPen = 0.3, BaseDamage = { 30, 70, 110, 150, 190, 230, 270 }, CooldownRefresh = { 0.125, 0.16, 0.195, 0.23, 0.265, 0.3, 0.335 }, TrapLife = 5, DrowsySlow = { 0.1, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35 }, DrowsyDuration = 1.4, SleepDuration = 2.25, BrittleLinger = 1, Effect1Amount = { 70, 70, 110, 150, 190, 230, 270 }, Effect2Amount = { 0.1, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35 }, Effect3Amount = { 5, 5, 15, 25, 35, 45, 55 }, Effect4Amount = 5, Effect5Amount = { 0.1, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35 }, Effect6Amount = { 70, 70, 110, 150, 190, 230, 270 }, Effect7Amount = 0.45, Effect8Amount = 1.4, Effect9Amount = 2.25, Effect10Amount = 1 },
        calc = {
            TotalDamageTooltip = function(T, v, c) return v("BaseDamage") + 0.45 * T.ap() end,
            BreakDamageTooltip = function(T, v, c) return v("BaseDamage") + 0.45 * T.ap() end,
        },
        fire = function(T, ctx)
            local sp = ctx.sp
            T.play("sfx_Zoe_ZoeEMisAudio_OnMissileLaunch", 0.8)
            local m = T.launch(ctx, { dir = ctx.dir, range = sp.range, speed = sp.speed, width = 80, height = 40, vfx = "Zoe_E_mis",
                onArrive = function(T, c, t)
                    T.play("sfx_Zoe_ZoeEB_pop", 0.8)
                    T.vfx("Zoe_E_Mis_direct_hit", { pos = t.Position })
                    if not t.isGrid and T.validTarget(t) then ZO.bubbleHit(T, c, t) end
                end })
            m.onEnd = function(T, c, pos)
                local land = ZO.landing(pos, c.dir, T.lu(ZO.E_EXTEND))
                T.vfx("Zoe_E_land", { pos = land })
                T.play("sfx_Zoe_ZoeEB_bounce", 0.7)
                local p = ZO.p(T)
                p.traps[#p.traps + 1] = { pos = land, ctx = c, left = T.frames(sp.dv.TrapLife),
                                          fx = T.vfx("Zoe_E_AoE", { pos = land, track = sp.dv.TrapLife }) }
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Portal Jump: ZO.rTick
    R = {
        name = "Portal Jump", spell = "ZoeR",
        kind = "custom",
        cd = { 11, 11, 8, 5, 0, 0, 0 }, cost = 40, cast = 0.25, anim = "zoe_spell2", range = ZO.R_RANGE,
        snd = { cast = "sfx_Zoe_ZoeR_OnCast", mis = false, hit = false },
        vo = "vo_Zoe_ZoeR_OnCast", voChance = 0.3,
        dv = { Effect1Amount = { -0.3, -0.3, -0.4, -0.5, -0.6, -0.7, -0.7 }, Effect2Amount = { 1.5, 1.5, 2, 2.5, 3, 3.5, 3.5 }, Effect3Amount = 4, Effect4Amount = 0.5, Effect5Amount = 3, Effect6Amount = { 100, 100, 200, 300, 300, 300, 300 } },
        fire = function(T, ctx)
            local p, player = ZO.p(T), ctx.player
            local room = Game():GetRoom()
            local to = ctx.point
            if room:GetGridCollisionAtPos(to) ~= GridCollisionClass.COLLISION_NONE then to = room:FindFreeTilePosition(to, 0) end
            local back = player.Position + ctx.dir * T.lu(ZO.R_BACK)
            if room:GetGridCollisionAtPos(back) ~= GridCollisionClass.COLLISION_NONE then back = player.Position end
            T.vfx("Zoe_R_portal_entrance", { pos = player.Position })
            p.r = { back = back, left = T.frames(ZO.R_STAY), fx = T.vfx("Zoe_R_Body_Avatar", { pos = back, track = ZO.R_STAY }) }
            player.Position = to
            T.vfx("Zoe_R_portal_exit", { pos = to })
            T.play("sfx_Zoe_ZoeR_cast_self", 0.8)
            T.resetAttack()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { spark = 0, sleep = {}, traps = {}, ground = {}, shard = 0 } end,
        newRoom = function(T)
            local p = ZO.p(T)
            for _, s in pairs(p.sleep) do T.vfxStop(s.fx) end
            p.q, p.r, p.bolts, p.sleep, p.traps, p.ground = nil, nil, nil, {}, {}, {}
            T.state().s.Q.recast = nil
        end,
        onCast = function(T, ctx) ZO.spark(T) end,
        dealing = function(T, e, dmg, kind, isAuto)
            local p = ZO.p(T)
            if not p.waking and not e.isGrid then ZO.wake(T, e, dmg) end
        end,
        attackAnim = function(T, n, player, t)
            if (ZO.p(T).spark or 0) > 0 then return "zoe_empowered_attack", "sfx_Zoe_ZoeBasicAttackSpecial" end
            if T.state().autoCrit then return "zoe_empowered_attack", "sfx_Zoe_ZoeCritAttack" end
        end,
        onAutoHit = function(T, player, t) ZO.sparkHit(T, player, t) end,
        onKill = function(T, player, npc)
            if T.rank("W") > 0 and math.random() < ZO.SHARD_CHANCE then
                local p = ZO.p(T)
                p.ground[#p.ground + 1] = { pos = npc.Position, left = T.frames(ZO.SHARD_LIFE),
                    fx = T.vfx("Zoe_W_PickUp_TEMPLATE", { pos = npc.Position, track = ZO.SHARD_LIFE }) }
                T.play("sfx_Zoe_ZoeW_balloonpop", 0.6)
            end
        end,
        slotText = function(T, k) if k == "W" and (ZO.p(T).shard or 0) > 0 then return "1" end end,
        tick = function(T, player)
            local p = ZO.p(T)
            if (p.spark or 0) > 0 then
                p.spark = p.spark - 1
                if p.spark <= 0 then T.vfxStop(p.sparkFx) end
            end
            ZO.qTick(T, player)
            ZO.boltTick(T, player)
            ZO.shardTick(T, player)
            ZO.sleepTick(T, player)
            ZO.trapTick(T, player)
            ZO.rTick(T, player)
        end,
    },
}) D = kit.def
