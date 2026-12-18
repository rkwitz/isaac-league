-- Isaac's own items acting on the League kit. main.lua loads ttheir through the native layer (like mod/champions/) and
-- calls it with the pieces it needs; docs/ISAAC_ITEMS.md lists every Afterbirth+ collectible and what it does here.
--
-- How items reach a champion who never fires a tear:
--   * stats: Damage is AD (and through bonus AD, ability power), Tears is attack speed (main.lua) plus ability haste
--     (II.haste), Range is attack reach and how far skillshots fly (II.rangeMult), Shot Speed is how fast League
--     missiles fly (II.shotSpeed), Speed is move speed, health is League HP, Luck is the proc chance of tear effects.
--   * tear effects: every hit (autos always, abilities once per enemy every 2/3 s) also fires one of Isaac's own tears
--     at point blank, invisible and at a quarter of the champion's damage (II.onHit -> proxy). Isaac then applies the
--     whole tear the way it would: poison, slow, freeze, charm, fear, burn, confusion, shrink, Midas, Parasite and
--     Cricket's Body splits, Ipecac and Explosivo blasts, Holy Light beams, Jacob's Ladder sparks, Mulligan flies,
--     Euthanasia needles, Little Horn, Tough Love teeth, heart/coin drops on kill... with Luck rolling the chances.
--   * weapons (Brimstone, Technology, Tech X, Dr. Fetus, Epic Fetus, Mom's Knife, Ludovico, Monstro's Lung) fire
--     their own attack at what the champion hits: on autos and, at most every second or so, on ability hits.
--   * multi-shot items (20/20, The Inner Eye, Mutant Spider, The Wiz, Loki's Horns, Mom's Eye, Conjoined): each
--     extra "tear" is an extra auto attack bouncing to another enemy near the target at half damage.
--   * familiars that shoot when Isaac shoots (Brother Bobby, Sister Maggy, Incubus, Lil Brimstone...) shoot at what
--     the champion last hit. Familiars with their own AI, orbitals, actives, pickups and everything else need nothing.
-- Afterbirth+ vanilla API only (EntityPlayer:FireTear/FireBrimstone/FireTechLaser/FireTechXLaser/FireBomb,
-- HasWeaponType, Game:BombExplosionEffects, EntityLaser.ShootAngle).
local X = ...
local T, S, log, frames = X.T, X.S, X.log, X.frames
local DMG = X.DMG_PER_LEAGUE
local game, SFX = Game(), SFXManager()
local II = {}

local function flag(name) return TearFlags[name] or 0 end
local function item(name) return CollectibleType[name] end
local function has(player, name) local id = item(name); return id ~= nil and player:HasCollectible(id) end
local function now() return Isaac.GetFrameCount() end
local function towards(a, b)
    local d = b - a
    if d:Length() < 0.5 then return Vector(0, 1) end
    return d:Normalized()
end
local function alive(e) return e and e:Exists() and not e:IsDead() and e:IsVulnerableEnemy() end

-- flags that only steer a tear in flight: a proxy fired at point blank would only be sent astray by them
local MOVE = flag("TEAR_ORBIT") | flag("TEAR_WAIT") | flag("TEAR_BOMBERANG") | flag("TEAR_SPIRAL") | flag("TEAR_BIG_SPIRAL")
    | flag("TEAR_CONTINUUM") | flag("TEAR_TRACTOR_BEAM") | flag("TEAR_WIGGLE") | flag("TEAR_SQUARE") | flag("TEAR_LUDOVICO")
    | flag("TEAR_HYDROBOUNCE") | flag("TEAR_BOUNCE") | flag("TEAR_PULSE") | flag("TEAR_FLAT") | flag("TEAR_SHRINK")
    | flag("TEAR_GROW") | flag("TEAR_SPECTRAL") | flag("TEAR_HOMING") | flag("TEAR_ATTRACTOR") | flag("TEAR_ABSORB")
local EXPLODES = flag("TEAR_EXPLOSIVE") | flag("TEAR_STICKY")
-- items whose on-hit chance Isaac rolls per tear (it can be missing from player.TearFlags between tears)
local PROC_ITEMS = {}
for _, n in ipairs({ "COLLECTIBLE_HOLY_LIGHT", "COLLECTIBLE_TOUGH_LOVE", "COLLECTIBLE_APPLE", "COLLECTIBLE_JACOBS_LADDER",
    "COLLECTIBLE_DEAD_TOOTH", "COLLECTIBLE_MOMS_CONTACTS", "COLLECTIBLE_COMMON_COLD", "COLLECTIBLE_SPIDER_BITE",
    "COLLECTIBLE_MOMS_EYESHADOW", "COLLECTIBLE_IRON_BAR", "COLLECTIBLE_MOMS_PERFUME", "COLLECTIBLE_FIRE_MIND",
    "COLLECTIBLE_DARK_MATTER", "COLLECTIBLE_ABADDON", "COLLECTIBLE_LITTLE_HORN", "COLLECTIBLE_EUTHANASIA",
    "COLLECTIBLE_PARASITOID", "COLLECTIBLE_GLAUCOMA", "COLLECTIBLE_EXPLOSIVO", "COLLECTIBLE_MYSTERIOUS_LIQUID",
    "COLLECTIBLE_SINUS_INFECTION", "COLLECTIBLE_SERPENTS_KISS", "COLLECTIBLE_SCORPIO", "COLLECTIBLE_HEAD_OF_THE_KEEPER",
    "COLLECTIBLE_MULLIGAN", "COLLECTIBLE_BALL_OF_TAR", "COLLECTIBLE_GODHEAD", "COLLECTIBLE_EYE_OF_GREED",
    "COLLECTIBLE_LITTLE_HORN", "COLLECTIBLE_LODESTONE", "COLLECTIBLE_ROTTEN_TOMATO", "COLLECTIBLE_NUMBER_TWO",
    "COLLECTIBLE_POP", "COLLECTIBLE_TRISAGION", "COLLECTIBLE_TECHNOLOGY_ZERO", "COLLECTIBLE_BACKSTABBER" }) do
    local id = item(n)
    if id then PROC_ITEMS[#PROC_ITEMS + 1] = id end
end

II.busy = false              -- true while ttheir file deals its own extra damage (no proxies of proxies)
II.blastUntil = -1           -- the champion ignores explosions until ttheir frame (their own Dr. Fetus / Ipecac blasts)
II.target, II.targetFrame = nil, -1e9
II.pending = {}              -- Epic Fetus strikes waiting to land: { at, pos, dmg }
II.lastProc = {}             -- per enemy (InitSeed): frame of the last ability-hit proxy
II.weaponReady = 0           -- frame the next ability-hit weapon shot may fire
II.autoCount = 0

-- Stats ------------------------------------------------------------------------------------------------
-- Tears beyond Isaac's base (fire delay 10, 2.73 tears/s) is also ability haste, 60 AH per doubling of the rate
-- (tears down items lower it, to -30 at most)
function II.haste(player)
    player = player or X.getPlayer()
    if not player then return 0 end
    local rate = 30 / (math.max(0, player.MaxFireDelay) + 1)
    return math.max(-30, math.min(150, (rate / (30 / 11) - 1) * 60))
end
-- Range: Isaac's tear height (-23.75 base) scales attack reach and skillshot travel, half as strongly
function II.rangeMult(player)
    player = player or X.getPlayer()
    if not player then return 1 end
    local raw = -player.TearHeight / 23.75
    return math.max(0.75, math.min(1.6, 1 + (raw - 1) * 0.5))
end
-- Shot Speed scales League missiles
function II.shotSpeed(player)
    player = player or X.getPlayer()
    if not player then return 1 end
    return math.max(0.6, math.min(2.0, player.ShotSpeed))
end

-- Point-blank Isaac tear ------------------------------------------------------------------------------------
local function wantsProxy(player)
    if (player.TearFlags & ~MOVE) ~= 0 then return true end
    for _, id in ipairs(PROC_ITEMS) do if player:HasCollectible(id) then return true end end
    return false
end
local function proxy(player, e, share)
    local dir = towards(player.Position, e.Position)
    local ok, t = pcall(function()
        return player:FireTear(e.Position - dir * (e.Size + 8), dir * 10, false, true, false)
    end)
    if not ok or not t then return end
    t = t:ToTear() or t
    local flags = t.TearFlags
    t.TearFlags = flags & ~MOVE
    t.CollisionDamage = player.Damage * share
    t.FallingSpeed, t.FallingAcceleration = 0, 0
    t.Visible = false
    t:GetData().leagueProxy = now()
    if (flags & EXPLODES) ~= 0 then II.blastUntil = now() + 45 end
    SFX:Stop(SoundEffect.SOUND_TEARS_FIRE)
end

-- Weapons --------------------------------------------------------------------------------------------------
local function weapon(player, w) return player:HasWeaponType(w) end
local function extraHit(player, e, leagueDmg)
    if not alive(e) then return end
    II.busy = true
    pcall(T.damage, player, e, leagueDmg, "physical", false)
    II.busy = false
end
local function nearestOthers(e, radius, n, skip)
    local out = {}
    for _, o in ipairs(Isaac.FindInRadius(e.Position, radius, EntityPartition.ENEMY)) do
        if o.Index ~= e.Index and alive(o) and not (skip and skip[o.Index]) then out[#out + 1] = o end
    end
    table.sort(out, function(a, b) return a.Position:Distance(e.Position) < b.Position:Distance(e.Position) end)
    while #out > n do table.remove(out) end
    return out
end
-- one shot of the champion's Isaac weapon at e. auto = from a basic attack (true) or an ability (false)
local function fireWeapon(player, e, leagueDmg, auto)
    local dir = towards(player.Position, e.Position)
    local fired = false
    if weapon(player, WeaponType.WEAPON_BRIMSTONE) and (not auto or II.autoCount % 3 == 0) then
        local l = player:FireBrimstone(dir)
        if l then pcall(function() l:SetTimeout(9) end) end
        fired = true
    end
    if weapon(player, WeaponType.WEAPON_LASER) then
        player:FireTechLaser(player.Position, LaserOffset.LASER_TECH1_OFFSET, dir, false, false)
        fired = true
    end
    if weapon(player, WeaponType.WEAPON_TECH_X) and (not auto or II.autoCount % 2 == 0) then
        player:FireTechXLaser(player.Position, dir * 9 * II.shotSpeed(player), 30)
        fired = true
    end
    if weapon(player, WeaponType.WEAPON_BOMBS) and (not auto or II.autoCount % 2 == 0) then   -- Dr. Fetus
        player:FireBomb(e.Position - dir * 24, dir * 6)
        II.blastUntil = now() + 60
        fired = true
    end
    if weapon(player, WeaponType.WEAPON_ROCKETS) and not auto then   -- Epic Fetus: a strike lands on the target a moment later
        II.pending[#II.pending + 1] = { at = now() + 18, pos = e.Position, dmg = player.Damage * 8 }
        II.blastUntil = now() + 60
        fired = true
    end
    if weapon(player, WeaponType.WEAPON_KNIFE) then   -- Mom's Knife: the blow carries on through enemies behind the target
        local a, b = e.Position, e.Position + dir * 140
        for _, o in ipairs(Isaac.FindInRadius((a + b) / 2, 80, EntityPartition.ENEMY)) do
            if o.Index ~= e.Index and alive(o) then
                local p = o.Position - a
                local along = p:Dot(dir)
                if along > 0 and along < 140 and (p - dir * along):Length() < 20 + o.Size then extraHit(player, o, leagueDmg * 0.75) end
            end
        end
        fired = true
    end
    if weapon(player, WeaponType.WEAPON_LUDOVICO_TECHNIQUE) then   -- the tear sits on the target: everything close is hit too
        for _, o in ipairs(nearestOthers(e, 50, 6)) do extraHit(player, o, leagueDmg * 0.4) end
        fired = true
    end
    if weapon(player, WeaponType.WEAPON_MONSTROS_LUNGS) and not auto then   -- a burst of tears at the target
        for i = 1, 6 do
            local a = (math.random() - 0.5) * 50
            local v = dir:Rotated(a) * (8 + math.random() * 4) * II.shotSpeed(player)
            local t = player:FireTear(player.Position, v, false, true, false)
            if t then t.CollisionDamage = player.Damage * 0.6 end
        end
        fired = true
    end
    return fired
end

-- Multi-shot: extra tears are extra auto hits on other enemies near the target -----------------------------
local function extraShots(player)
    local n = 0
    if has(player, "COLLECTIBLE_20_20") then n = n + 1 end
    if has(player, "COLLECTIBLE_INNER_EYE") then n = n + 2 end
    if has(player, "COLLECTIBLE_MUTANT_SPIDER") then n = n + 3 end
    if has(player, "COLLECTIBLE_THE_WIZ") then n = n + 1 end
    if has(player, "COLLECTIBLE_CURSED_EYE") then n = n + 2 end
    if PlayerForm and PlayerForm.PLAYERFORM_BABY and player:HasPlayerForm(PlayerForm.PLAYERFORM_BABY) then n = n + 2 end
    if has(player, "COLLECTIBLE_LOKIS_HORNS") and math.random() < 0.25 + 0.05 * math.max(0, player.Luck) then n = n + 3 end
    if has(player, "COLLECTIBLE_MOMS_EYE") and math.random() < 0.5 + 0.1 * math.max(0, player.Luck) then n = n + 1 end
    if player:GetPlayerType() == PlayerType.PLAYER_KEEPER then n = n + 2 end
    return n
end

-- Every hit the champion lands (main.lua bladeHit): dmg in Isaac damage, ability = false for basic attacks
function II.onHit(player, e, dmg, ability)
    if II.busy or e.isGrid or not e:Exists() or not e:IsVulnerableEnemy() then return end
    II.target, II.targetFrame = e, now()
    local leagueDmg = dmg / DMG
    local seed = e.InitSeed
    if not ability then
        II.autoCount = II.autoCount + 1
        if wantsProxy(player) then proxy(player, e, 0.25) end
        fireWeapon(player, e, leagueDmg, true)
        local n = extraShots(player)
        if has(player, "COLLECTIBLE_CHOCOLATE_MILK") then   -- a charge shot: some autos land harder
            if math.random() < 0.3 then extraHit(player, e, leagueDmg * 0.75) end
        end
        if n > 0 then
            for _, o in ipairs(nearestOthers(e, 110, n)) do
                extraHit(player, o, leagueDmg * 0.5)
                if wantsProxy(player) then proxy(player, o, 0.15) end
            end
        end
        return
    end
    -- ability hits: tear effects once per enemy every 2/3 s, the weapon at most every 1.2 s
    if (II.lastProc[seed] or -1e9) + 20 <= now() then
        II.lastProc[seed] = now()
        if wantsProxy(player) then proxy(player, e, 0.25) end
    end
    if II.weaponReady <= now() then
        if fireWeapon(player, e, leagueDmg, false) then II.weaponReady = now() + 36 end
    end
end

-- The champion's own blasts (Dr. Fetus, Epic Fetus, Ipecac and Explosivo proxies) don't hurt the champion
function II.ignoreSelfHit(flags)
    return now() <= II.blastUntil and (flags & DamageFlag.DAMAGE_EXPLOSION) ~= 0
end

-- Familiars that shoot only when Isaac shoots: { damage, frames between shots, kind, tear flags }
local FV = FamiliarVariant
local SHOOTERS = {}
local function shooter(name, dmg, delay, kind, flags) if FV[name] then SHOOTERS[FV[name]] = { dmg, delay, kind or "tear", flags or 0 } end end
shooter("BROTHER_BOBBY", 3.5, 20)
shooter("SISTER_MAGGY", 7, 20)
shooter("LITTLE_GISH", 3.5, 22, "tear", flag("TEAR_SLOW") | flag("TEAR_GISH"))
shooter("LITTLE_STEVEN", 3.5, 20, "tear", flag("TEAR_HOMING"))
shooter("GHOST_BABY", 3.5, 20, "tear", flag("TEAR_SPECTRAL") | flag("TEAR_PIERCING"))
shooter("HARLEQUIN_BABY", 3.5, 20, "spread")
shooter("RAINBOW_BABY", 3.5, 20, "rainbow")
shooter("ABEL", 3.5, 20)
shooter("ROBO_BABY", 3.5, 20, "laser")
shooter("ROBO_BABY_2", 3.5, 24, "laser")
shooter("LIL_BRIMSTONE", 3.5, 60, "brimstone")
shooter("SERAPHIM", 10, 20, "spread")
shooter("LIL_LOKI", 3.5, 20, "four")
shooter("FATES_REWARD", 3.5, 20)
shooter("MONGO_BABY", 3.5, 20)
shooter("LIL_MONSTRO", 3.5, 75, "burst")
shooter("BUDDY_IN_A_BOX", 3.5, 20, "rainbow")
shooter("INCUBUS", 0, 0, "incubus")
shooter("LIL_GURDY", 3.5, 45, "burst")
shooter("LIL_SPEWER", 3.5, 40, "burst")
local RAINBOW = { flag("TEAR_SLOW"), flag("TEAR_POISON"), flag("TEAR_FREEZE"), flag("TEAR_CHARM"), flag("TEAR_CONFUSION"),
                  flag("TEAR_HOMING"), flag("TEAR_PIERCING"), flag("TEAR_FEAR"), 0 }

local function famTear(fam, vel, dmg, flags)
    local t = Isaac.Spawn(EntityType.ENTITY_TEAR, TearVariant.BLUE, 0, fam.Position, vel, fam):ToTear()
    if not t then return end
    t.CollisionDamage = dmg
    if flags ~= 0 then t.TearFlags = t.TearFlags | flags end
end
local function familiarShoot(player, fam, info, target)
    local dir = towards(fam.Position, target.Position)
    local dmg = info[1] * (has(player, "COLLECTIBLE_BFFS") and 2 or 1)
    local kind = info[3]
    local v = dir * 10 * II.shotSpeed(player)
    if kind == "incubus" then   -- Incubus fires the champion's own tears at 75% damage
        local t = player:FireTear(fam.Position, v, false, true, false)
        if t then t.CollisionDamage = player.Damage * 0.75 end
        SFX:Stop(SoundEffect.SOUND_TEARS_FIRE)
    elseif kind == "laser" then
        pcall(function()
            local l = EntityLaser.ShootAngle(2, fam.Position, dir:GetAngleDegrees(), 3, Vector(0, -10), fam)
            l.CollisionDamage = dmg
        end)
    elseif kind == "brimstone" then
        pcall(function()
            local l = EntityLaser.ShootAngle(1, fam.Position, dir:GetAngleDegrees(), 12, Vector(0, -10), fam)
            l.CollisionDamage = dmg
        end)
    elseif kind == "spread" then
        famTear(fam, v:Rotated(-8), dmg, info[4]); famTear(fam, v:Rotated(8), dmg, info[4])
    elseif kind == "four" then
        for i = 0, 3 do famTear(fam, v:Rotated(90 * i), dmg, info[4]) end
    elseif kind == "burst" then
        for i = 1, 6 do famTear(fam, v:Rotated((math.random() - 0.5) * 40) * (0.8 + math.random() * 0.4), dmg, info[4]) end
    elseif kind == "rainbow" then
        famTear(fam, v, dmg, RAINBOW[math.random(#RAINBOW)])
    else
        famTear(fam, v, dmg, info[4])
    end
end

-- once per update while the champion plays
function II.tick(player)
    local f = now()
    for i = #II.pending, 1, -1 do   -- Epic Fetus strikes
        local p = II.pending[i]
        if f >= p.at then
            table.remove(II.pending, i)
            pcall(function() game:BombExplosionEffects(p.pos, p.dmg, 0, Color(1, 1, 1, 1, 0, 0, 0), player, 1.2, true, false) end)
        end
    end
    -- proxies that found nothing to hit don't linger (they are invisible)
    if f % 5 == 0 then
        for _, t in ipairs(Isaac.FindByType(EntityType.ENTITY_TEAR, -1, -1, false, false)) do
            local born = t:GetData().leagueProxy
            if born and f - born > 8 then t:Remove() end
        end
        for k, v in pairs(II.lastProc) do if f - v > 120 then II.lastProc[k] = nil end end
    end
    -- shooting familiars fire at what the champion fought last (for 3 s after their last hit)
    local target = II.target
    if not (target and alive(target) and f - II.targetFrame < 90) then return end
    for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_FAMILIAR, -1, -1, false, false)) do
        local fam = ent:ToFamiliar()
        local info = fam and SHOOTERS[fam.Variant]
        if info and fam.Player and fam.Player.Index == player.Index then
            local d = fam:GetData()
            local delay = info[3] == "incubus" and math.max(6, player.MaxFireDelay + 1) or info[2]
            if (d.leagueShot or -1e9) + delay <= f and fam.Position:Distance(target.Position) < 420 then
                d.leagueShot = f
                familiarShoot(player, fam, info, target)
            end
        end
    end
end

-- Tractor Beam (397) is a laser (type 7, variant 7) that Isaac points the way he shoots, and its tears ride it. A
-- champion never shoots, so Isaac's head stays turned down and the beam pointed down forever. Instead it follows the
-- way the champion faces (main.lua's model.yaw: 0 = down, pi/2 = right), from the beam's usual spot on Isaac's head.
-- Set after both the player's and the laser's own update, whichever the game runs last, so the render sees ours.
local TRACTOR_VARIANT = 7
local function aimTractorBeams()
    local m = S.model
    if not m then return end
    local player = X.getPlayer()
    if not (player and X.isChampion and X.isChampion(player)) then return end
    local dir = Vector(math.sin(m.yaw), math.cos(m.yaw))
    for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_LASER, TRACTOR_VARIANT, -1, false, false)) do
        local l = ent:ToLaser()
        local parent = l and l.Parent
        if parent and GetPtrHash(parent) == GetPtrHash(player) then
            if not II.beamLogged then
                II.beamLogged = true
                log("tractor beam found: Angle", l.Angle, "AngleDegrees", l.AngleDegrees, "-> aiming along champion yaw")
            end
            l.Angle = dir:GetAngleDegrees()
            l.ParentOffset = player:GetLaserOffset(LaserOffset.LASER_TRACTOR_BEAM_OFFSET, dir)
        end
    end
end
if X.addCallback then
    X.addCallback(ModCallbacks.MC_POST_PLAYER_UPDATE, aimTractorBeams, "tractor beam (player)")
    X.addCallback(ModCallbacks.MC_POST_LASER_UPDATE, function(_, l)
        if l.Variant == TRACTOR_VARIANT then aimTractorBeams() end
    end, "tractor beam (laser)")
end

function II.newRoom()
    II.pending, II.lastProc, II.target = {}, {}, nil
end

log("isaac_items.lua loaded:", #PROC_ITEMS, "proc items known")
return II
