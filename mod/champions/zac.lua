-- Zac. Numbers from ../reference/league/zac (scripts/champ_info.py zac), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local ZA = {}
ZA.CHUNK_LIFE, ZA.CHUNK_PICK, ZA.CHUNK_OUT = 6, 50, 100   -- wiki: 6 s, picked up within 50; lands near Zac (toward the target)
ZA.Q_RANGE, ZA.Q_SPEED, ZA.Q_W, ZA.Q_RANGE_BONUS = 800, 2800, 120, 25
ZA.Q_ROOT, ZA.Q_YANK_DELAY, ZA.Q_SLAM_STUN = 0.5, 0.4, 0.25
ZA.E_MAX_CHANNEL, ZA.E_RECAST, ZA.E_MIN_RANGE = 4.5, 0.15, 300
ZA.REVIVE_HP = 0.5                              -- wiki: 10-50% by the bloblets' health; Isaac's monsters can't hit them

function ZA.p(T) return T.state().p end
function ZA.busy(T) local p = ZA.p(T); return p.revive ~= nil end

-- the abilities cost a share of his current health
function ZA.pay(T, frac) T.H.hp = math.max(1, T.H.hp * (1 - frac)) end

-- Cell Division: a chunk of goo for an ability hit, landing near him toward the enemy; walking over it heals
function ZA.chunk(T, player, toward)
    local p = ZA.p(T)
    local dir = toward and T.dirTo(player.Position, toward) or Vector(1, 0):Rotated(math.random(0, 359))
    dir = dir:Rotated(math.random(-40, 40))
    local room = Game():GetRoom()
    local pos = player.Position + dir * T.lu(ZA.CHUNK_OUT)
    if not room:IsPositionInRoom(pos, 0) or room:GetGridCollisionAtPos(pos) ~= GridCollisionClass.COLLISION_NONE then
        pos = room:FindFreeTilePosition(pos, 0)
    end
    p.chunks[#p.chunks + 1] = { pos = pos, left = T.frames(ZA.CHUNK_LIFE), fx = T.vfx("Zac_P_Chunk", { pos = pos, track = ZA.CHUNK_LIFE }) }
    T.vfx("Zac_W_Chunk_Splat", { pos = pos })
end
function ZA.eat(T, player, i)
    local p = ZA.p(T)
    local c = table.remove(p.chunks, i)
    T.vfxStop(c.fx)
    T.heal(player, T.calc(D.passive, "TotalHeal", 1))
    T.vfx("Zac_W_Heal", { model = true })
    T.play("sfx_Zac_ZacWPassive_buffactivate_heal", 0.7)
    local st = T.state().s.W
    st.cd = math.max(0, st.cd - T.frames(D.W.dv.RefundOnBlobPickup))
end
function ZA.chunkTick(T, player)
    local p = ZA.p(T)
    for i = #p.chunks, 1, -1 do
        local c = p.chunks[i]
        c.left = c.left - 1
        if c.pos:Distance(player.Position) <= player.Size + T.lu(ZA.CHUNK_PICK) then ZA.eat(T, player, i)
        elseif c.left <= 0 then
            table.remove(p.chunks, i)
            T.vfxStop(c.fx)
            T.vfx("Zac_W_Chunk_Death", { pos = c.pos })
        end
    end
end

-- Stretching Strikes: the arm grabs the first enemy; the next attack is the second strike. On the same enemy it
-- hits again; on another, both are rooted, yanked 300 toward each other after 0.4 s and slammed if within 700
function ZA.qGrab(T, ctx, t)
    local p, sp, player = ZA.p(T), D.Q, ctx.player
    T.damage(player, t, T.calc(sp, "TotalDamage", ctx.rank), "magic", true)
    T.slow(t, -sp.dv.SlowAmount, sp.dv.SlowDuration)
    T.vfx("Zac_Q_tar", { follow = t, height = T.midHeight(t) })
    T.play("sfx_Zac_ZacQmissile_OnHit", 0.9)
    ZA.chunk(T, player, t.Position)
    ZA.qEnd(T)
    p.q = { t = t, rank = ctx.rank, left = T.frames(sp.dv.TetherDuration),
            fx = T.vfx("Zac_Q_Beam_Target1", { follow = t, height = T.midHeight(t), track = sp.dv.TetherDuration }) }
    T.resetAttack()
    T.S.attackTarget = t
end
function ZA.qEnd(T)
    local p = ZA.p(T)
    if p.q then T.vfxStop(p.q.fx); p.q = nil end
end
function ZA.qSecond(T, player, t)
    local p, sp = ZA.p(T), D.Q
    local q = p.q
    ZA.qEnd(T)
    local dmg = T.calc(sp, "TotalDamage", q.rank)
    T.damage(player, t, dmg, "magic", true)
    T.slow(t, -sp.dv.SlowAmount, sp.dv.SlowDuration)
    T.vfx("Zac_Q_tar", { follow = t, height = T.midHeight(t) })
    local a = q.t
    if t == a or not a:Exists() or a:IsDead() then return end
    ZA.chunk(T, player, t.Position)
    T.stun(a, ZA.Q_ROOT); T.stun(t, ZA.Q_ROOT)
    p.yank = { a = a, b = t, rank = q.rank, left = T.frames(ZA.Q_YANK_DELAY),
               fa = T.vfx("Zac_Q_Beam_Pull_Left", { follow = a, height = T.midHeight(a), track = 1 }),
               fb = T.vfx("Zac_Q_Beam_Pull_Right", { follow = t, height = T.midHeight(t), track = 1 }) }
end
function ZA.qTick(T, player)
    local p, sp = ZA.p(T), D.Q
    local q = p.q
    if q then
        q.left = q.left - 1
        if q.left <= 0 or not q.t:Exists() or q.t:IsDead() or q.t.Position:Distance(player.Position) > T.lu(sp.dv.TetherFalloffDistance) then
            if q.left > 0 then T.vfx("Zac_Q_Beam_Disconnect", { pos = q.t.Position }) end
            ZA.qEnd(T)
        end
    end
    local y = p.yank
    if not y then return end
    y.left = y.left - 1
    if y.left > 0 then return end
    p.yank = nil
    T.vfxStop(y.fa); T.vfxStop(y.fb)
    local a, b = y.a, y.b
    if not (a:Exists() and b:Exists()) or a:IsDead() or b:IsDead() then return end
    if a.Position:Distance(b.Position) > T.lu(sp.dv.MaxSlamDistance) then
        T.pull(a, b.Position, sp.dv.YankDistance); T.pull(b, a.Position, sp.dv.YankDistance)
        return
    end
    -- they meet in the middle (bosses hold their ground: the other comes all the way)
    local mid = (a.Position + b.Position) * 0.5
    if a:IsBoss() then mid = a.Position elseif b:IsBoss() then mid = b.Position end
    T.pull(a, mid, sp.dv.YankDistance); T.pull(b, mid, sp.dv.YankDistance)
    T.vfx("Zac_Q_tar_zaconly", { pos = mid })
    T.play("sfx_Zac_ZacQyankRoot_OnBuffDeactivate", 0.9)
    for _, e in ipairs(T.enemiesNear(mid, T.lu(sp.dv.CollisionAoE))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(sp, "TotalDamage", y.rank), "magic", true)
            T.slow(e, -sp.dv.SlowAmount, sp.dv.SlowDuration)
        end
    end
    for _, e in ipairs({ a, b }) do
        if e:Exists() and not e:IsDead() then T.knockUp(e, ZA.Q_SLAM_STUN); T.stun(e, ZA.Q_SLAM_STUN) end
    end
end

-- Elastic Slingshot: charging (locked) stretches the range from 300 to MaxRange over ChannelTime; the recast flings
-- him there; the landing knocks up (1 s if charged over a second) and damages. Not released in 4.5 s: half the
-- cooldown and health back
function ZA.eRange(T, ch)
    local sp = D.E
    local f = math.min(1, ch.t / T.frames(T.val(sp.dv.ChannelTime, ch.rank)))
    return ZA.E_MIN_RANGE + (T.val(sp.dv.MaxRange, ch.rank) - ZA.E_MIN_RANGE) * f
end
function ZA.fling(T, ctx, ch)
    local sp, player = D.E, ctx.player
    local aim = T.mouse()
    local d = math.min(T.lu(ZA.eRange(T, ch)), aim:Distance(player.Position))
    local dir = T.dirTo(player.Position, aim)
    local to = player.Position + dir * d
    local room = Game():GetRoom()
    local tl, br = room:GetTopLeftPos(), room:GetBottomRightPos()
    to = Vector(math.max(tl.X + 20, math.min(br.X - 20, to.X)), math.max(tl.Y + 20, math.min(br.Y - 20, to.Y)))
    local units = to:Distance(player.Position) / T.lu(1)
    local speed = math.max(sp.dv.MinimumSpeed, math.min(sp.dv.MaximumSpeed, units / sp.dv.DistanceToSpeedRatio))
    local long = ch.t > T.frames(1)
    T.startCd("E")
    T.playAction("zac_spell3_flying", 1, dir, true)
    T.play("sfx_Zac_ZacEMove_missilelaunch", 0.9)
    T.vo("vo_Zac_Spell3DE2Cast", 0.4)
    local mark = T.vfx("Zac_E_LandPositionIndicator", { pos = to, track = units / speed + 0.2 })
    T.dash(ctx, to, speed, { onEnd = function(T, c, pos)
        T.vfxStop(mark)
        T.vfx("Zac_E_LandSplash", { pos = pos })
        T.play("sfx_Zac_ZacE_hit", 1)
        local champs, any = 0, false
        for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.dv.KnockupRadius))) do
            if not e.isGrid and T.validTarget(e) then
                T.damage(player, e, T.calc(sp, "Damage", c.rank), "magic", true)
                T.knockUp(e, long and T.calc(sp, "MaxStun", c.rank) or sp.dv.MinimumStun)
                T.vfx("Zac_E_tar", { follow = e, height = T.midHeight(e) })
                any = true
                if T.isChampion(e) then champs = champs + 1 end
            end
        end
        for _ = 1, math.max(any and 1 or 0, champs) do ZA.chunk(T, player, nil) end
        T.playAction("zac_spell3_back", 1, nil, true)
    end })
end

-- Let's Bounce!: four bounces a second apart; a first hit knocks back and deals DamagePerBounce, later ones half
-- and slow; each bounce eats the chunks under him; he speeds up from 20% to 50%
function ZA.bounce(T, player)
    local p, sp = ZA.p(T), D.R
    local r = p.r
    r.n = r.n + 1
    local any = false
    T.vfx(r.n == 1 and "Zac_R_FirstSlam" or "Zac_R_SmallerSlam", { pos = player.Position })
    T.play("sfx_Zac_ZacR_bounce_lua", 0.9)
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.radius))) do
        if not e.isGrid and T.validTarget(e) then
            any = true
            local h = GetPtrHash(e)
            if not r.hit[h] then
                r.hit[h] = true
                T.damage(player, e, T.calc(sp, "DamagePerBounce", r.rank), "magic", true)
                T.knockback(e, player.Position, sp.dv.KnockbackDistance)
            else
                T.damage(player, e, T.calc(sp, "DamagePerSubsequentBounce", r.rank), "magic", true)
                T.slow(e, sp.dv.SlowAmount, sp.dv.SlowDuration)
                T.vfx("Zac_R_slow_tar", { follow = e, height = T.midHeight(e) })
            end
            T.vfx("Zac_R_tar", { follow = e, height = T.midHeight(e) })
        end
    end
    if any then ZA.chunk(T, player, nil) end
    for i = #p.chunks, 1, -1 do
        if p.chunks[i].pos:Distance(player.Position) <= T.lu(sp.radius) then ZA.eat(T, player, i) end
    end
end
function ZA.rTick(T, player)
    local p, sp = ZA.p(T), D.R
    local r = p.r
    if not r then return end
    r.t = r.t + 1
    if r.t % T.frames(sp.dv.TimeBetweenBounces) == 1 then ZA.bounce(T, player) end
    if r.n >= sp.dv.Bounces and r.t % T.frames(sp.dv.TimeBetweenBounces) == 0 then
        p.r = nil
        T.vfxStop(r.fx)
        T.vfx("Zac_R_Puddle", { pos = player.Position })
        T.playAction("zac_revert_spell4_3", 1, nil, true)
    end
end

-- the revive: on a lethal hit he splits (here a puddle he can't leave) and reforms after ReviveBlobletDuration
function ZA.reviveTick(T, player)
    local p = ZA.p(T)
    if p.reviveCd > 0 then p.reviveCd = p.reviveCd - 1 end
    local v = p.revive
    if not v then return end
    v.left = v.left - 1
    T.stopMoving()
    player.Velocity = Vector(0, 0)
    T.H.hp = math.max(T.H.hp, 1)
    if v.left <= 0 then
        p.revive = nil
        T.vfxStop(v.fx)
        T.H.hp = T.maxHp(player) * ZA.REVIVE_HP
        T.vfx("Zac_P_Explosion", { pos = player.Position })
        T.play("sfx_Zac_Respawn", 0.9)
        T.playAction("zac_respawn", 1, nil, true)
        T.recache()
    end
end

local kit = T.define("zac", {
    base = { hp = 685, hpLvl = 109, regen = 0, regenLvl = 0.5, ad = 60, adLvl = 3.4, armor = 33, armorLvl = 5.2, mr = 32, mrLvl = 2.05, ms = 340, range = 175, as = 0.736, asLvl = 0.016, windupOffset = 0 },
    anims = {
        idle = "zac_idle1", run = "zac_run_slow", death = "zac_death2", runSpeed = 362.7,   -- the run clip's own speed (feet) x skin scale
        spawn = "zac_respawn",   -- played in the recall arrival beam
        len = {
            zac_attack1 = 1.6, zac_attack2 = 1.7, zac_attack3 = 1.73, zac_attack4 = 1.73,
            zac_channel = 0.97, zac_channel_leadin = 0.47, zac_channel_windup = 1.1, zac_channel_wup_leadin = 0.43,
            zac_crit = 1.73, zac_dance = 9.2, zac_death = 0.97, zac_death2 = 4.53,
            zac_death_unite = 5.5, zac_idle1 = 4.03, zac_idle2 = 10.63, zac_idle3 = 7.6,
            zac_idle4 = 8.1, zac_idle_in1 = 5.53, zac_idle_in2 = 6.03, zac_idle_in3 = 6.37,
            zac_idle_in4 = 6.33, zac_joke = 7.53, zac_joke2_loop = 6.23, zac_joke2_windup = 2.83,
            zac_laugh = 5.53, zac_laugh2 = 6.53, zac_pickup = 1.03, zac_recall = 2.03,
            zac_recall_back = 0.87, zac_recall_leadin = 1.9, zac_recall_leadout = 1.17, zac_respawn = 2.37,
            zac_revert_spell4 = 1, zac_revert_spell4_2 = 1.07, zac_revert_spell4_3 = 2.43, zac_revert_spell4_windup = 0.33,
            zac_run = 1.03, zac_run_haste = 1.17, zac_run_slow = 1.03, zac_spell1_b1 = 0.4,
            zac_spell1_b2 = 0.4, zac_spell1_b3 = 0.4, zac_spell1_max = 1.33, zac_spell1_min = 1.33,
            zac_spell1_regrow_idle = 0.9, zac_spell1_regrow_run = 0.9, zac_spell1_slam = 1.03, zac_spell2_scale = 1.3,
            zac_spell3_back = 1.37, zac_spell3_backrun = 1.37, zac_spell3_flying = 0.9, zac_spell3_windup = 4.53,
            zac_spell4 = 1, zac_spell4_3 = 1.43, zac_spell4_snapcast = 1, zac_spell4_snapcastrun = 1,
            zac_taunt = 4.37,
        },
        impact = { zac_attack1 = 11.745, zac_attack2 = 11.57, zac_crit = 12.15, zac_spell1_slam = 7.5 },   -- castFrame
    },
    attack = {
        anims = { "zac_attack1", "zac_attack2" }, crit = "zac_crit",
        snd = { "sfx_Zac_ZacBasicAttack", "sfx_Zac_ZacBasicAttack2" },
        hit = "Zac_BA_tar", critHit = "Zac_BA_tar",
    },
    greet = "vo_Zac_Move2DStandard",
    killVo = "vo_Zac_Laugh3DGeneral",
    -- Cell Division: chunks (ZA.chunk, ZA.chunkTick), the revive (onLethal, ZA.reviveTick); health costs in onCast
    passive = {
        name = "Cell Division",
        dv = { ReviveCooldown = 300 },
        calc = {
            HealPercent = function(T, v, c) return T.byLevel(0.04, 0.08) end,
            ReviveBlobletDuration = function(T, v, c) return T.breakpoints(8, 0, { { 6, 0, -1 }, { 10, 0, -1 }, { 13, 0, -1 }, { 17, 0, -1 } }) end,
            TotalHeal = function(T, v, c) return (c("HealPercent")) * (1 * T.maxHp()) end,
        },
        pct = { HealPercent = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Stretching Strikes: ZA.qGrab, the second strike on his next attack (ZA.qSecond), the slam in ZA.qTick
    Q = {
        name = "Stretching Strikes", spell = "ZacQ",
        kind = "custom",
        cd = { 14, 14, 12.5, 11, 9.5, 8, 8 }, cost = 0, cast = 0.33, anim = "zac_spell1_max", range = ZA.Q_RANGE,
        snd = { cast = "sfx_Zac_ZacQ_OnCast", mis = false, hit = false },
        vo = "vo_Zac_ZacQ_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, APRatio = 0.3, HealthRatio = 0.03, HPCost = 0.08, MissileRange = 800, SlowAmount = -0.4, SlowDuration = 0.5, TetherDuration = 2.5, TetherFalloffDistance = 900, MaxSlamDistance = 700, YankDistance = 300, CollisionAoE = 300, Effect2Amount = 0.08, Effect3Amount = 800, Effect4Amount = -0.4, Effect5Amount = 0.5, Effect6Amount = 2.5, Effect7Amount = 900, Effect8Amount = 700, Effect9Amount = 300, Effect10Amount = 300 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() + v("HealthRatio") * T.bonusHp() end,
            MaxDamageTooltip = function(T, v, c) return (c("TotalDamage")) * (2) end,
            HealthCostTooltip = function(T, v, c) return v("HPCost") * T.H.hp end,
        },
        canCast = function(T, ctx) return not ZA.busy(T) and ZA.p(T).r == nil end,
        fire = function(T, ctx)
            local m = T.launch(ctx, { dir = ctx.dir, range = ZA.Q_RANGE, speed = ZA.Q_SPEED, width = ZA.Q_W, height = 50, vfx = "Zac_Q_Mis",
                onArrive = function(T, c, t) if not t.isGrid and T.validTarget(t) then ZA.qGrab(T, c, t) end end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Unstable Matter
    W = {
        name = "Unstable Matter", spell = "ZacW",
        kind = "self",
        cd = 5, cost = 0, cast = 0, anim = "zac_spell2_scale", range = 350,
        snd = { cast = "sfx_Zac_ZacW_OnCast", mis = false, hit = false },
        vfx = { cast = "Zac_W_cas" },
        vo = "vo_Zac_ZacW_cast3D", voChance = 0.2,
        dv = { BaseDamage = { 30, 40, 50, 60, 70, 80, 90 }, APRatioToPercentDamage = 0.03, BaseMaxHealthDamage = { 0.03, 0.04, 0.05, 0.06, 0.07, 0.08, 0.09 }, HealthPercentTooltip = { 3, 4, 5, 6, 7, 8, 9 }, HPCost = 0.04, PercentHealthDamage = { 0.04, 0.04, 0.05, 0.06, 0.07, 0.08, 0.09 }, RefundOnBlobPickup = 1, MaxMinionDamage = 200, Effect1Amount = { 40, 40, 50, 60, 70, 80, 80 }, Effect2Amount = 0.04, Effect3Amount = { 0.04, 0.04, 0.05, 0.06, 0.07, 0.08, 0.09 }, Effect4Amount = 1, Effect5Amount = 200 },
        calc = {
            DisplayPercentDamage = function(T, v, c) return (v("HealthPercentTooltip") + v("APRatioToPercentDamage") * T.ap()) * (0.01) end,
            TooltipHealthCost = function(T, v, c) return v("HPCost") * T.H.hp end,
        },
        pct = { DisplayPercentDamage = true },
        canCast = function(T, ctx) return not ZA.busy(T) end,
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            local any
            for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.range))) do
                if not e.isGrid and T.validTarget(e) then
                    T.damage(player, e, T.val(sp.dv.Effect1Amount, ctx.rank), "magic", true)
                    T.maxHpDamage(player, e, T.calc(sp, "DisplayPercentDamage", ctx.rank), "magic", sp.dv.MaxMinionDamage)
                    T.vfx("Zac_W_tar", { follow = e, height = T.midHeight(e) })
                    any = e
                end
            end
            if any then ZA.chunk(T, player, any.Position) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Elastic Slingshot: the charge (a locked channel), released by the recast (ZA.fling)
    E = {
        name = "Elastic Slingshot", spell = "ZacE",
        kind = "custom", cdAfter = true,
        cd = { 25, 22, 19, 16, 13, 10, 10 }, cost = 0, cast = 0, anim = "zac_channel_wup_leadin",
        snd = { cast = "sfx_Zac_ZacE_OnCast", mis = false, hit = false },
        vo = "vo_Zac_ZacE_cast3D", voChance = 0.3,
        dv = { BaseDamage = { 60, 60, 105, 150, 195, 240, 240 }, HPCost = 0.04, MaxRange = { 1050, 1200, 1350, 1500, 1650, 1800, 1950 }, ChannelTime = { 0.8, 0.9, 1, 1.1, 1.2, 1.3, 1.4 }, MinimumStun = 0.5, MinimumSpeed = 500, MaximumSpeed = 1350, DistanceToSpeedRatio = 0.6, KnockupRadius = 265, VFXWarningTime = 1, Effect1Amount = { 60, 60, 105, 150, 195, 240, 240 }, Effect2Amount = 0.04, Effect3Amount = { 1050, 1200, 1350, 1500, 1650, 1800, 1950 }, Effect4Amount = { 0.8, 0.9, 1, 1.1, 1.2, 1.3, 1.4 }, Effect5Amount = 0.5, Effect6Amount = 500, Effect7Amount = 1350, Effect8Amount = 0.6, Effect9Amount = 265, Effect10Amount = 1 },
        calc = {
            MaxStun = function(T, v, c) return (v("MinimumStun")) * (2) end,
            Damage = function(T, v, c) return v("BaseDamage") + 0.8 * T.ap() end,
            HealthCostTooltip = function(T, v, c) return v("HPCost") * T.H.hp end,
        },
        canCast = function(T, ctx) return not ZA.busy(T) and ZA.p(T).r == nil end,
        fire = function(T, ctx)
            local player = ctx.player
            local fx = T.vfx("Zac_E_Ground_Start_BV2", { pos = player.Position, track = ZA.E_MAX_CHANNEL })
            T.play("sfx_Zac_ZacE_OnBuffActivate", 0.8)
            T.channel({ key = "E", seconds = ZA.E_MAX_CHANNEL, lock = true, anim = "zac_spell3_windup", t = 0, rank = ctx.rank, wasDown = true,
                onTick = function(T, ch)
                    ch.t = ch.t + 1
                    local down = Input.IsButtonPressed(T.KEYS.E, player.ControllerIndex)
                    if down and not ch.wasDown and ch.t >= T.frames(ZA.E_RECAST) then T.endChannel("release") end
                    ch.wasDown = down
                end,
                onEnd = function(T, ch, reason)
                    T.vfxStop(fx)
                    if reason == "release" then ZA.fling(T, ctx, ch); return end
                    -- held too long: half the cooldown and the health cost back
                    T.startCd("E")
                    local st = T.state().s.E
                    st.cd = math.floor(st.cd * 0.5)
                    T.H.hp = math.min(T.maxHp(player), T.H.hp / (1 - D.E.dv.HPCost * 0.5))
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Let's Bounce!: ZA.bounce, ZA.rTick
    R = {
        name = "Let's Bounce!", spell = "ZacR",
        kind = "self",
        cd = { 120, 120, 105, 90, 90, 90, 90 }, cost = 0, cast = 0.3, anim = "zac_spell4_snapcast", radius = 300,
        snd = { cast = "sfx_Zac_ZacR_OnCast", mis = false, hit = false },
        vfx = { cast = "Zac_R_Launch" },
        vo = "vo_Zac_ZacR_cast3D", voChance = 0.5,
        dv = { Bounces = 4, TimeBetweenBounces = 1, KnockupDuration = 1, BaseDamageBounce = { 50, 120, 190, 260, 330, 400, 470 }, DamageReductionBounce = 0.5, KnockbackDistance = 250, KnockbackRange = 300, BeginningMS = 0.2, EndingMS = 0.5, SlowAmount = 0.2, SlowDuration = 1, BounceAPRatioTooltip = 0.4 },
        calc = {
            DamagePerBounce = function(T, v, c) return v("BaseDamageBounce") + v("BounceAPRatioTooltip") * T.ap() end,
            DamagePerSubsequentBounce = function(T, v, c) return (c("DamagePerBounce")) * (v("DamageReductionBounce")) end,
            DurationTooltip = function(T, v, c) return (v("TimeBetweenBounces")) * ((v("Bounces") + -1)) end,
            MaxDamageTooltip = function(T, v, c) return v("BounceAPRatioTooltip") * T.ap() + v("BaseDamageBounce") + (((v("BaseDamageBounce") + v("BounceAPRatioTooltip") * T.ap())) * (v("DamageReductionBounce"))) * ((v("Bounces") + -1)) end,
        },
        canCast = function(T, ctx) return not ZA.busy(T) end,
        fire = function(T, ctx)
            local p = ZA.p(T)
            ZA.qEnd(T)
            p.r = { rank = ctx.rank, t = 0, n = 0, hit = {}, fx = T.vfx("Zac_R_Bubble", { model = true }) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "reviveCd" },   -- saved with the run (main.lua S.packKit)
        reset = function(T, K) K.p = { chunks = {}, reviveCd = 0 } end,
        newRoom = function(T)
            local p = ZA.p(T)
            for _, c in ipairs(p.chunks) do T.vfxStop(c.fx) end
            p.chunks, p.yank = {}, nil
            ZA.qEnd(T)
            if p.r then T.vfxStop(p.r.fx); p.r = nil end
        end,
        onCast = function(T, ctx)
            local hp = ({ Q = D.Q.dv.HPCost, W = D.W.dv.HPCost, E = D.E.dv.HPCost })[ctx.key]
            if hp then ZA.pay(T, hp) end
        end,
        onLethal = function(T, player)
            local p = ZA.p(T)
            if p.revive then return true end
            if p.reviveCd > 0 then return false end
            local sec = T.calc(D.passive, "ReviveBlobletDuration", 1)
            p.reviveCd = T.frames(D.passive.dv.ReviveCooldown)
            p.revive = { left = T.frames(sec), fx = T.vfx("Zac_R_Puddle", { pos = player.Position, track = sec }) }
            ZA.qEnd(T)
            if p.r then T.vfxStop(p.r.fx); p.r = nil end
            T.endChannel("dead")
            T.H.hp = 1
            T.play("sfx_Zac_zacrebirthstart_OnBuffActivate", 1)
            T.vo("vo_Zac_Spell3DPReviveStart", 1, true)
            return true
        end,
        ignoreHit = function(T) local K = T.state(); return K ~= nil and K.p.revive ~= nil end,
        noAttack = function(T) local K = T.state(); return K ~= nil and (K.p.revive ~= nil or K.p.r ~= nil) end,
        attackAnim = function(T, n, player, t)
            if ZA.p(T).q then return "zac_spell1_slam", "sfx_Zac_ZacQattack" end
        end,
        onAutoHit = function(T, player, t)
            if t.isGrid or not T.validTarget(t) then return end
            if ZA.p(T).q then ZA.qSecond(T, player, t) end
        end,
        range = function(T, player, r)
            local K = T.state()
            if K and K.p.q then return r + ZA.Q_RANGE_BONUS end
        end,
        speedMult = function(T)
            local K = T.state()
            if not K or not K.p.r then return 1 end
            local sp = D.R
            local f = math.min(1, K.p.r.t / T.frames(T.calc(sp, "DurationTooltip", 1)))
            return 1 + sp.dv.BeginningMS + (sp.dv.EndingMS - sp.dv.BeginningMS) * f
        end,
        locomotion = function(T, moving)
            local K = T.state()
            if not K then return end
            if K.p.revive then return "zac_death_unite", D.anims.runSpeed end
            if K.p.r then return "zac_spell4", D.anims.runSpeed end
        end,
        tick = function(T, player)
            ZA.reviveTick(T, player)
            ZA.chunkTick(T, player)
            ZA.qTick(T, player)
            ZA.rTick(T, player)
        end,
    },
}) D = kit.def
