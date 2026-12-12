-- A small stand-in for Afterbirth+'s Lua API, enough to run mod/main.lua outside the game (scripts/smoke_test.py).
-- It catches runtime errors in kit code (main.lua logs "ERROR in <callback>"), not feel or balance: enemies stand
-- still, rooms are an empty 15x9 box, and the native layer answers every call.
MOCK = { log = {}, errors = {}, callbacks = {}, frame = 0, render = 0, keys = {}, mouse = { false, false, false },
         dmg = {}, warn = {}, used = {} }
-- every one-shot animation the mod started (playAction) and for how many draws the model then showed it
MOCK.actions = {}
ISAACLEAGUE_TEST = { action = function(anim, sec)
    local prev = MOCK.actions[#MOCK.actions]
    if prev then prev.closed = true end
    MOCK.actions[#MOCK.actions + 1] = { anim = anim:sub(1, 31), sec = sec, shown = 0, label = MOCK.label or "start" }
end }
-- what each input (MOCK.label: Q, W, E, R, auto, move...) set off: model animations, effects and sounds
function MOCK.use(kind, name)
    local l = MOCK.label or "start"
    local u = MOCK.used[l] or { anim = {}, vfx = {}, snd = {} }
    MOCK.used[l] = u
    u[kind][name] = (u[kind][name] or 0) + 1
end

local function enum(name)   -- unknown members get distinct numbers, so any enum the mod reads exists
    local n = 1000
    return setmetatable({}, { __index = function(t, k) n = n + 1; rawset(t, k, n); return n end })
end

---------------------------------------------------------------------------------------------- Vector, Color
local V = {}
V.__index = V
function Vector(x, y) return setmetatable({ X = x or 0, Y = y or 0 }, V) end
V.__add = function(a, b) return Vector(a.X + b.X, a.Y + b.Y) end
V.__sub = function(a, b) return Vector(a.X - b.X, a.Y - b.Y) end
V.__unm = function(a) return Vector(-a.X, -a.Y) end
V.__mul = function(a, b)
    if type(a) == "number" then return Vector(b.X * a, b.Y * a) end
    if type(b) == "number" then return Vector(a.X * b, a.Y * b) end
    return Vector(a.X * b.X, a.Y * b.Y)
end
V.__div = function(a, b) if type(b) == "number" then return Vector(a.X / b, a.Y / b) end return Vector(a.X / b.X, a.Y / b.Y) end
V.__eq = function(a, b) return a.X == b.X and a.Y == b.Y end
V.__tostring = function(a) return string.format("(%.1f,%.1f)", a.X, a.Y) end
function V:Length() return math.sqrt(self.X * self.X + self.Y * self.Y) end
function V:LengthSquared() return self.X * self.X + self.Y * self.Y end
function V:Normalized() local l = self:Length(); if l == 0 then return Vector(0, 0) end return Vector(self.X / l, self.Y / l) end
function V:Normalize() local n = self:Normalized(); self.X, self.Y = n.X, n.Y end
function V:Distance(o) return (self - o):Length() end
function V:DistanceSquared(o) return (self - o):LengthSquared() end
function V:Dot(o) return self.X * o.X + self.Y * o.Y end
function V:Cross(o) return self.X * o.Y - self.Y * o.X end
function V:Resized(l) return self:Normalized() * l end
function V:Rotated(deg) local r = math.rad(deg); local c, s = math.cos(r), math.sin(r); return Vector(self.X * c - self.Y * s, self.X * s + self.Y * c) end
function V:GetAngleDegrees() return math.deg(math.atan(self.Y, self.X)) end
function V:Clamped(a, b, c, d) return Vector(math.max(a, math.min(c, self.X)), math.max(b, math.min(d, self.Y))) end
function V:Lerp(o, t) return Vector(self.X + (o.X - self.X) * t, self.Y + (o.Y - self.Y) * t) end
function Color(r, g, b, a, ro, go, bo) return { R = r, G = g, B = b, A = a, RO = ro, GO = go, BO = bo } end
function EntityRef(e) return { Entity = e, Type = e and e.Type or 0 } end
function GetPtrHash(e) return e and e.Index or 0 end
function RNG() return { SetSeed = function() end, RandomInt = function(_, n) return math.random(0, math.max(0, n - 1)) end,
                        RandomFloat = function() return math.random() end, Next = function() return math.random(1, 1e9) end } end

---------------------------------------------------------------------------------------------- enums
ModCallbacks = enum(); CacheFlag = setmetatable({ CACHE_DAMAGE = 1, CACHE_FIREDELAY = 2, CACHE_SHOTSPEED = 4,
    CACHE_RANGE = 8, CACHE_SPEED = 16, CACHE_TEARFLAG = 32, CACHE_TEARCOLOR = 64, CACHE_FLYING = 128,
    CACHE_WEAPON = 256, CACHE_FAMILIARS = 512, CACHE_LUCK = 1024, CACHE_ALL = 0xFFFF }, { __index = function() return 0 end })
PlayerType = enum(); rawset(PlayerType, "NUM_PLAYER_TYPES", 18); rawset(PlayerType, "PLAYER_ISAAC", 0)
Keyboard = enum(); ButtonAction = enum()
for i, k in ipairs({ "ACTION_LEFT", "ACTION_RIGHT", "ACTION_UP", "ACTION_DOWN", "ACTION_SHOOTLEFT", "ACTION_SHOOTRIGHT",
    "ACTION_SHOOTUP", "ACTION_SHOOTDOWN", "ACTION_BOMB", "ACTION_ITEM", "ACTION_PILLCARD", "ACTION_DROP", "ACTION_PAUSE",
    "ACTION_MAP", "ACTION_MENUCONFIRM", "ACTION_MENUBACK", "ACTION_RESTART" }) do rawset(ButtonAction, k, i - 1) end
InputHook = { IS_ACTION_PRESSED = 0, IS_ACTION_TRIGGERED = 1, GET_ACTION_VALUE = 2 }
Mouse = { MOUSE_BUTTON_LEFT = 0, MOUSE_BUTTON_RIGHT = 1, MOUSE_BUTTON_MIDDLE = 2 }
EntityType = enum(); rawset(EntityType, "ENTITY_PLAYER", 1); rawset(EntityType, "ENTITY_TEAR", 2)
rawset(EntityType, "ENTITY_PICKUP", 5); rawset(EntityType, "ENTITY_EFFECT", 1000); rawset(EntityType, "ENTITY_FIREPLACE", 33)
EntityPartition = setmetatable({ FAMILIAR = 1, BULLET = 2, TEAR = 4, ENEMY = 8, PICKUP = 16, PLAYER = 32, EFFECT = 64 },
    { __index = function() return 0 end })
local function bits()   -- flag enums: each unknown member gets the next bit
    return setmetatable({}, { __index = function(t, k) local n = 0; for _ in pairs(t) do n = n + 1 end; local v = 1 << n; rawset(t, k, v); return v end })
end
EntityFlag, DamageFlag = bits(), bits()
GridEntityType = enum(); GridCollisionClass = { COLLISION_NONE = 0, COLLISION_PIT = 1, COLLISION_OBJECT = 2,
    COLLISION_SOLID = 3, COLLISION_WALL = 4, COLLISION_WALL_EXCEPT_PLAYER = 5 }
EntityCollisionClass = enum(); EntityGridCollisionClass = enum(); SoundEffect = enum(); rawset(SoundEffect, "NUM_SOUND_EFFECTS", 600)
HeartSubType = enum(); PickupVariant = enum(); EffectVariant = enum(); RoomType = enum(); DoorSlot = { NUM_DOOR_SLOTS = 8 }
CollectibleType = enum(); TearFlags = enum(); ItemType = enum(); Direction = enum(); LevelStage = enum(); Card = enum()
PillEffect = enum(); TearVariant = enum(); FamiliarVariant = enum(); LaserVariant = enum(); ProjectileVariant = enum()
WeaponType = enum(); LaserOffset = enum(); PlayerForm = enum()
Difficulty = enum(); LevelCurse = enum(); RoomShape = enum(); ActionTriggers = enum(); EntityRef = EntityRef

---------------------------------------------------------------------------------------------- entities
local nextIndex = 1
local ENTS = {}
local E = { SpawnerEntity = false }   -- nothing spawned the mock entities
E.__index = function(t, k)
    local v = rawget(E, k)
    if v ~= nil then return v end
    if type(k) == "string" and k:match("^[A-Z]") and not MOCK.warn[k] then
        MOCK.warn[k] = true
        MOCK.warn[#MOCK.warn + 1] = "entity has no mocked member " .. k
    end
    return nil
end
local function newEntity(o)
    o.Index = nextIndex; o.InitSeed = 7919 * nextIndex; nextIndex = nextIndex + 1
    o.Position = o.Position or Vector(0, 0); o.Velocity = o.Velocity or Vector(0, 0)
    o.Size = o.Size or 13; o.HitPoints = o.HitPoints or 10; o.MaxHitPoints = o.MaxHitPoints or o.HitPoints
    o.Type = o.Type or 10; o.Variant = o.Variant or 0; o.SubType = o.SubType or 0; o.FrameCount = 0
    o.SpriteOffset = Vector(0, 0); o.PositionOffset = Vector(0, 0); o.Visible = true; o.flags = 0; o.EntityCollisionClass = 4
    o.CollisionClass = 0; o.GridCollisionClass = 0; o.Mass = 10; o.Friction = 1; o.SpriteScale = Vector(1, 1)
    o.SizeMulti = Vector(1, 1); o.DepthOffset = 0; o.RenderZOffset = 0; o.Color = Color(1, 1, 1, 1)
    o.dead = false; o.data = {}
    setmetatable(o, E)
    ENTS[#ENTS + 1] = o
    return o
end
function E:Exists() return not self.removed end
function E:IsDead() return self.dead end
function E:IsVulnerableEnemy() return self.enemy and not self.dead end
function E:IsActiveEnemy() return self.enemy and not self.dead end
function E:IsEnemy() return self.enemy == true end
function E:IsBoss() return self.boss == true end
function E:IsChampion() return self.champion == true end
function E:IsInvincible() return false end
function E:IsFlying() return false end
function E:ToNPC() return self.enemy and self or nil end
function E:ToPlayer() return self.isPlayer and self or nil end
function E:ToEffect() return self.isEffect and self or nil end
function E:ToTear() return nil end
function E:ToPickup() return self.isPickup and self or nil end
function E:ToFamiliar() return nil end
function E:ToBomb() return nil end
function E:ToLaser() return nil end
function E:ToKnife() return nil end
function E:ToProjectile() return nil end
function E:GetData() return self.data end
function E:GetSprite()
    self.sprite = self.sprite or Sprite()
    return self.sprite
end
function E:HasEntityFlags(f) return self.flags & f ~= 0 end
function E:AddEntityFlags(f) self.flags = self.flags | f end
function E:ClearEntityFlags(f) self.flags = self.flags & ~f end
for _, n in ipairs({ "AddFreeze", "AddSlowing", "AddFear", "AddConfusion", "AddPoison", "AddBurn", "AddCharmed",
    "AddShrink", "AddMidasFreeze", "AddVelocity", "SetColor", "SetSpriteFrame", "SetSize", "AddHealth",
    "BloodExplode", "PostRender", "Render", "Update", "SetShieldStrength", "AddKnockback" }) do
    E[n] = function(self, ...) self.status = self.status or {}; self.status[n] = (self.status[n] or 0) + 1 end
end
function E:Remove() self.removed = true end
function E:Kill() self.HitPoints = 0; self.dead = true; self.removed = true end
function E:TakeDamage(amount, flags, source, countdown)
    if self.isPlayer then
        for _, cb in ipairs(MOCK.callbacks[ModCallbacks.MC_ENTITY_TAKE_DMG] or {}) do
            if cb.extra == nil or cb.extra == EntityType.ENTITY_PLAYER then
                local r = cb.fn(cb.mod, self, amount, flags or 0, source or EntityRef(nil), countdown or 0)
                if r == false then return false end
            end
        end
        return true
    end
    if self.dead then return false end
    self.HitPoints = self.HitPoints - amount
    MOCK.dmg[#MOCK.dmg + 1] = { frame = MOCK.frame, target = self.Index, amount = amount, label = MOCK.label }
    if self.HitPoints <= 0 and not self.dead then
        self.dead = true
        MOCK.deaths[#MOCK.deaths + 1] = self
    end
    return true
end

-- player
PLAYER = newEntity({ isPlayer = true, Type = 1, Size = 10, Position = Vector(320, 280), HitPoints = 6 })
local P = PLAYER
P.ControllerIndex = 0; P.Damage = 3.5; P.MaxFireDelay = 10; P.MoveSpeed = 1; P.ShotSpeed = 1; P.TearHeight = -24
P.TearFallingSpeed = 0; P.TearFlags = 0; P.Luck = 0; P.CanFly = false; P.TearColor = Color(1, 1, 1, 1); P.FireDelay = 0
P.hearts, P.maxHearts, P.soul, P.ptype = 6, 6, 0, 18
P.ControlsEnabled, P.EntityCollisionClass = true, 0
function P:IsExtraAnimationFinished() return true end
function P:IsHoldingItem() return false end
function P:GetPlayerType() return self.ptype end
function P:GetName() return "Isaac" end
function P:GetMaxHearts() return self.maxHearts end
function P:GetEffectiveMaxHearts() return self.maxHearts end
function P:GetHearts() return self.hearts end
function P:GetSoulHearts() return self.soul end
function P:GetBlackHearts() return 0 end
function P:GetEternalHearts() return 0 end
function P:GetBoneHearts() return 0 end
function P:AddHearts(n) self.hearts = math.max(0, math.min(self.maxHearts, self.hearts + n)) end
function P:AddMaxHearts(n) self.maxHearts = self.maxHearts + n end
function P:AddSoulHearts(n) self.soul = math.max(0, self.soul + n) end
function P:AddBlackHearts(n) end
function P:GetNumBombs() return 1 end
function P:GetNumKeys() return 0 end
function P:GetNumCoins() return 0 end
function P:AddCoins() end
function P:AddBombs() end
function P:GetCard() return 0 end
function P:GetPill() return 0 end
function P:HasCollectible() return false end
function P:GetCollectibleNum() return 0 end
function P:HasTrinket() return false end
function P:GetActiveItem() return 0 end
function P:GetActiveCharge() return 0 end
function P:HasWeaponType() return false end
function P:HasPlayerForm() return false end
function P:GetCollectibleRNG() return RNG() end
function P:IsDead() return false end
function P:GetLastDirection() return Vector(0, 1) end
function P:GetMovementDirection() return 0 end
function P:GetAimDirection() return Vector(0, 0) end
function P:AnimateHappy() end
function P:AnimateSad() end
function P:AddCostume() end
function P:TryRemoveNullCostume() end
function P:GetEffects() return { HasCollectibleEffect = function() return false end, AddCollectibleEffect = function() end } end
P.cache = 0
function P:AddCacheFlags(f) self.cache = self.cache | f end
function P:EvaluateItems()
    local f = self.cache
    self.cache = 0
    if f == 0 then return end
    self.Damage, self.MoveSpeed, self.CanFly, self.MaxFireDelay = 3.5, 1, false, 10
    for _, flag in ipairs({ CacheFlag.CACHE_DAMAGE, CacheFlag.CACHE_FIREDELAY, CacheFlag.CACHE_SPEED, CacheFlag.CACHE_FLYING,
                            CacheFlag.CACHE_RANGE, CacheFlag.CACHE_SHOTSPEED, CacheFlag.CACHE_LUCK, CacheFlag.CACHE_TEARFLAG }) do
        for _, cb in ipairs(MOCK.callbacks[ModCallbacks.MC_EVALUATE_CACHE] or {}) do cb.fn(cb.mod, self, flag) end
    end
end

function Sprite()
    local s = { Color = Color(1, 1, 1, 1), Scale = Vector(1, 1), Offset = Vector(0, 0), Rotation = 0, FlipX = false, PlaybackSpeed = 1 }
    for _, n in ipairs({ "Load", "Play", "Update", "Render", "SetFrame", "SetAnimation", "ReplaceSpritesheet",
        "LoadGraphics", "Stop", "Reset", "SetOverlayFrame", "PlayOverlay", "RenderLayer", "SetLastFrame" }) do
        s[n] = function() end
    end
    -- the animation last played: the mod hides the champion while Isaac's player plays a floor-transition one, so a
    -- sprite that said yes to every name kept the whole HUD from ever being drawn here
    s.Play = function(self, name) self.anim = name end
    s.SetAnimation = function(self, name) self.anim = name end
    s.IsPlaying = function(self, name) return name == nil or name == self.anim end
    s.IsFinished = function() return false end
    s.IsLoaded = function() return true end
    s.GetFrame = function() return 0 end
    s.GetAnimation = function(self) return self.anim or "" end
    return s
end

function MOCK.spawnEnemy(pos, hp, boss, champion)
    return newEntity({ enemy = true, Type = boss and 19 or 10, Position = pos, HitPoints = hp or 30, Size = boss and 30 or 13,
                       boss = boss, champion = champion })
end

---------------------------------------------------------------------------------------------- room, level, game
local W, Hh = 15, 9
local ROOM = {}
local function gridPos(i) return Vector(60 + (i % W) * 40, 140 + math.floor(i / W) * 40) end
function ROOM:GetGridSize() return W * Hh end
function ROOM:GetGridWidth() return W end
function ROOM:GetGridHeight() return Hh end
function ROOM:GetGridIndex(p)
    local x, y = math.floor((p.X - 40) / 40), math.floor((p.Y - 120) / 40)
    if x < 0 or y < 0 or x >= W or y >= Hh then return -1 end
    return x + y * W
end
function ROOM:GetGridPosition(i) return gridPos(i) end
function ROOM:GetGridEntity() return nil end
function ROOM:GetGridEntityFromPos() return nil end
function ROOM:GetGridCollision(i)
    local x, y = i % W, math.floor(i / W)
    if x == 0 or y == 0 or x == W - 1 or y == Hh - 1 then return GridCollisionClass.COLLISION_WALL end
    return GridCollisionClass.COLLISION_NONE
end
function ROOM:GetGridCollisionAtPos(p) local i = self:GetGridIndex(p); if i < 0 then return GridCollisionClass.COLLISION_WALL end return self:GetGridCollision(i) end
function ROOM:GetGridPath() return 0 end
function ROOM:IsClear() for _, e in ipairs(ENTS) do if e.enemy and not e.dead then return false end end return true end
function ROOM:IsPositionInRoom(p, m) return p.X >= 60 - (m or 0) and p.X <= 620 + (m or 0) and p.Y >= 140 - (m or 0) and p.Y <= 420 + (m or 0) end
function ROOM:GetDoor() return nil end
function ROOM:GetType() return 1 end
function ROOM:GetRoomShape() return 1 end
function ROOM:GetCenterPos() return Vector(340, 280) end
function ROOM:GetTopLeftPos() return Vector(60, 140) end
function ROOM:GetBottomRightPos() return Vector(620, 420) end
function ROOM:FindFreeTilePosition(p) return p end
function ROOM:FindFreePickupSpawnPosition(p) return p end
function ROOM:GetRandomPosition() return Vector(340, 280) end
function ROOM:GetClampedPosition(p) return p end
function ROOM:GetRenderScrollOffset() return Vector(0, 0) end
function ROOM:IsFirstVisit() return true end
function ROOM:GetFrameCount() return MOCK.frame end
function ROOM:GetAliveEnemiesCount() local n = 0; for _, e in ipairs(ENTS) do if e.enemy and not e.dead then n = n + 1 end end return n end
function ROOM:GetAliveBossesCount() return 0 end
function ROOM:GetDecorationSeed() return 1 end
function ROOM:GetSpawnSeed() return 1 end
function ROOM:GetBossID() return 0 end
function ROOM:IsAmbushActive() return false end
function ROOM:SpawnGridEntity() return false end
function ROOM:RemoveGridEntity() end
function ROOM:GetLaserTarget() return Vector(0, 0) end
function ROOM:WorldToScreenPosition(p) return p end
function ROOM:ScreenWrapPosition(p) return p end
function ROOM:CheckLine() return true end
function ROOM:GetShopLevel() return 1 end
function ROOM:TurnGold() end
function ROOM:SetClear() end

local DESC = { SafeGridIndex = 45, GridIndex = 45, Data = { Shape = 1, Type = 1, Variant = 0 }, VisitedCount = 1,
               DisplayFlags = 5, Clear = false, ListIndex = 0 }
local LEVEL = {}
function LEVEL:GetStage() return 1 end
function LEVEL:GetStageType() return 0 end
function LEVEL:GetCurrentRoomDesc() return DESC end
function LEVEL:GetCurrentRoomIndex() return 45 end
function LEVEL:GetStartingRoomIndex() return 45 end
function LEVEL:GetRooms() return { Size = 1, Get = function() return DESC end } end
function LEVEL:GetRoomByIdx() return DESC end
function LEVEL:GetCurses() return 0 end
function LEVEL:GetName() return "Basement I" end
function LEVEL:GetAbsoluteStage() return 1 end
function LEVEL:IsAltStage() return false end
function LEVEL:GetPreviousRoomIndex() return 45 end
function LEVEL:GetEnterPosition() return Vector(320, 280) end

local GAME = {}
function Game() return GAME end
function GAME:GetRoom() return setmetatable({}, { __index = ROOM }) end
function GAME:GetLevel() return setmetatable({}, { __index = LEVEL }) end
function GAME:GetFrameCount() return MOCK.frame end
function GAME:IsPaused() return false end
function GAME:ShakeScreen() end
function GAME:Darken() end
function GAME:GetSeeds() return { GetStartSeed = function() return 12345 end, GetStartSeedString = function() return "ABCD EFGH" end,
    HasSeedEffect = function() return false end } end
function GAME:GetHUD() return { ShowItemText = function() end } end
function GAME:GetNumPlayers() return 1 end
function GAME:GetPlayer() return PLAYER end
function GAME:Spawn(...) return Isaac.Spawn(...) end
function GAME:GetItemPool() return { GetCollectible = function() return 1 end, RemoveCollectible = function() end,
    GetCard = function() return 1 end, GetPill = function() return 1 end, GetTrinket = function() return 1 end } end
function GAME:Fart() end
function GAME:BombExplosionEffects() end
function GAME:SpawnParticles() end
function GAME:GetDifficulty() return 0 end
function GAME:IsGreedMode() return false end
function GAME:GetScreenShakeCountdown() return 0 end
function GAME:GetVictoryLap() return 0 end
function GAME:GetStateFlag() return false end
function GAME:SetStateFlag() end
function GAME:GetFont() return nil end
function GAME:End() end
function GAME:MakeShockwave() end
function GAME:ButterBeanFart() end
function GAME:GetDarknessModifier() return 0 end
function GAME:ShowHallucination() end
function GAME:GetCursedRoomsCount() return 0 end

local SFXM = { playing = {} }
function SFXManager() return SFXM end
function SFXM:Play(id) self.playing[id] = MOCK.frame end
function SFXM:Stop(id) self.playing[id] = nil end
function SFXM:IsPlaying(id) return self.playing[id] ~= nil and MOCK.frame - self.playing[id] < 30 end
function SFXM:StopLoopingSounds() end
function SFXM:AdjustVolume() end
function SFXM:SetAmbientSound() end

function Font() return { Load = function() end, DrawString = function() end, GetStringWidth = function() return 10 end,
                         IsLoaded = function() return true end } end
function KColor(r, g, b, a) return { r, g, b, a } end

---------------------------------------------------------------------------------------------- Isaac, Input
local PLAYERS = {}
for i, n in ipairs(MOCK_PLAYERS or {}) do PLAYERS[n] = 17 + i end
local MODDATA = nil
Isaac = {}
function Isaac.DebugString(s)
    MOCK.log[#MOCK.log + 1] = s
    if s:find("ERROR") then MOCK.errors[#MOCK.errors + 1] = s end
end
function Isaac.GetPlayer() return PLAYER end
function Isaac.GetPlayerTypeByName(n) return PLAYERS[n] or -1 end
function Isaac.GetSoundIdByName() return -1 end
function Isaac.GetFrameCount() return MOCK.render end
function Isaac.GetTime() return MOCK.render * 16 end
function Isaac.WorldToScreen(p) return Vector(p.X, p.Y) end
function Isaac.WorldToRenderPosition(p) return Vector(p.X, p.Y) end
function Isaac.ScreenToWorld(p) return Vector(p.X, p.Y) end
function Isaac.RenderText() end
function Isaac.RenderScaledText() end
function Isaac.GetTextWidth() return 10 end
function Isaac.ExecuteCommand() return "" end
function Isaac.HasModData() return MODDATA ~= nil end
function Isaac.LoadModData() return MODDATA or "" end
function Isaac.SaveModData(_, s) MODDATA = s end
function Isaac.RemoveModData() MODDATA = nil end
function Isaac.GetRoomEntities() local out = {}; for _, e in ipairs(ENTS) do if not e.removed then out[#out + 1] = e end end return out end
function Isaac.FindInRadius(pos, r, part)
    local out = {}
    for _, e in ipairs(ENTS) do
        if not e.removed and e.Position:Distance(pos) <= r + e.Size then
            local isEnemy = e.enemy
            if (part == nil or part == 0xFFFFFFFF) or (part & EntityPartition.ENEMY ~= 0 and isEnemy)
                or (part & EntityPartition.PLAYER ~= 0 and e.isPlayer) or (part & EntityPartition.PICKUP ~= 0 and e.isPickup)
                or (part & EntityPartition.EFFECT ~= 0 and e.isEffect) then
                out[#out + 1] = e
            end
        end
    end
    return out
end
function Isaac.FindByType(t, v, s)
    local out = {}
    for _, e in ipairs(ENTS) do
        if not e.removed and e.Type == t and (v == nil or v == -1 or e.Variant == v) and (s == nil or s == -1 or e.SubType == s) then
            out[#out + 1] = e
        end
    end
    return out
end
function Isaac.CountEntities() return 0 end
function Isaac.Spawn(t, v, s, pos, vel, spawner)
    local e = newEntity({ Type = t, Variant = v, SubType = s, Position = pos, Velocity = vel, SpawnerEntity = spawner,
                          isEffect = t == EntityType.ENTITY_EFFECT, isPickup = t == EntityType.ENTITY_PICKUP })
    e.Timeout = 0; e.LifeSpan = 0; e.State = 0; e.Price = 0; e.Charge = 0
    return e
end
function Isaac.GetItemConfig() return { GetCollectible = function() return nil end, GetCollectibles = function() return { Size = 0 } end } end
function Isaac.GetItemIdByName() return -1 end
function Isaac.GetCardIdByName() return -1 end
function Isaac.GetEntityTypeByName() return 0 end
function Isaac.GetEntityVariantByName() return 0 end
function Isaac.GetRandomPosition() return Vector(340, 280) end
function Isaac.GetFreeNearPosition(p) return p end
function Isaac.ConsoleOutput() end
function Isaac.GetScreenWidth() return 480 end
function Isaac.GetScreenHeight() return 270 end
function print() end

Input = {}
function Input.IsButtonPressed(k) return MOCK.keys[k] == true end
function Input.IsButtonTriggered(k) return MOCK.keys[k] == true and not MOCK.prevKeys[k] end
function Input.IsActionPressed() return false end
function Input.IsActionTriggered() return false end
function Input.GetActionValue() return 0 end
function Input.IsMouseBtnPressed(b) return MOCK.mouse[b + 1] == true end
function Input.GetMousePosition() return MOCK.mousePos end
MOCK.prevKeys, MOCK.mousePos, MOCK.deaths = {}, Vector(400, 280), {}

---------------------------------------------------------------------------------------------- native layer
local nid = 0
IsaacLeagueNative = setmetatable({
    viewfix = function() return 1, 0, 0 end,
    clicked = function() return nil end,
    hit = function() return nil end,
    sound = function(name)
        if MOCK.knownSnd and not MOCK.knownSnd[name] then
            local w = "unknown sound " .. name
            if not MOCK.warn[w] then MOCK.warn[w] = true; MOCK.warn[#MOCK.warn + 1] = w end
            return 0
        end
        nid = nid + 1; MOCK.sounds = MOCK.sounds or {}; MOCK.sounds[name] = (MOCK.sounds[name] or 0) + 1
        MOCK.use("snd", name)
        return nid
    end,
    soundplaying = function() return false end,
    soundhas = function(name) if MOCK.knownSnd then return MOCK.knownSnd[name] and 1 or 0 end return 1 end,
    version = function() return "mock" end,
    status = function() return "mock" end,
    hideVanillaCharacters = function() return true end,
    shopevents = function() return nil end,
    vfx = function(key)
        if MOCK.knownVfx and not MOCK.knownVfx[key] then
            local w = "unknown effect " .. key
            if not MOCK.warn[w] then MOCK.warn[w] = true; MOCK.warn[#MOCK.warn + 1] = w end
        end   -- whether a known effect actually draws anything: scripts/vfx_visible.py
        nid = nid + 1; MOCK.vfx = MOCK.vfx or {}; MOCK.vfx[key] = (MOCK.vfx[key] or 0) + 1
        MOCK.use("vfx", key)
        return nid
    end,
    -- the champion model: the animation it shows this frame (an unknown name draws the idle pose in the game)
    draw = function(x, y, yaw, anim, time, scale, flags)
        if type(anim) ~= "string" then return end
        -- another model in his place (Viego's forms: flag 16), or his own shrinking away while a pet body takes over
        -- (Gnar, Elise, Nidalee: the kit's modelScale hook)
        MOCK.maxScale = math.max(MOCK.maxScale or 0, scale or 0)
        local form = ((flags or 0) & 16 ~= 0 and not anim:match("death")) or (scale or 1) < 0.8 * MOCK.maxScale
        if MOCK.knownAnim and not MOCK.knownAnim[anim] and not form then
            local w = "unknown animation " .. anim
            if not MOCK.warn[w] then MOCK.warn[w] = true; MOCK.warn[#MOCK.warn + 1] = w end
            return
        end
        if MOCK.lastAnim ~= anim then MOCK.lastAnim = anim; MOCK.use("anim", anim) end
        local act = MOCK.actions[#MOCK.actions]
        if act and act.anim == anim and not act.closed then act.shown = act.shown + 1 end
        if act and act.anim ~= anim then act.closed = true end
    end,
    vfxlink = function(key) nid = nid + 1; return nid end,
}, { __index = function(t, k) return function() return nil end end })

---------------------------------------------------------------------------------------------- mod registration
function RegisterMod(name, v)
    local m = { Name = name }
    function m.AddCallback(self, id, fn, extra)
        MOCK.callbacks[id] = MOCK.callbacks[id] or {}
        table.insert(MOCK.callbacks[id], { fn = fn, extra = extra, mod = self })
    end
    function m.RemoveCallback() end
    function m.SaveData(_, s) MODDATA = s end
    function m.LoadData() return MODDATA or "" end
    function m.HasData() return MODDATA ~= nil end
    return m
end

function MOCK.fire(id, ...)
    local last
    for _, cb in ipairs(MOCK.callbacks[id] or {}) do last = cb.fn(cb.mod, ...) end
    return last
end
