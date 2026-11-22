-- Isaac League: entry point. Afterbirth+ Lua API only.
local mod = RegisterMod("Isaac League", 1)

mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, function()
    Isaac.DebugString("[IsaacLeague] loaded")
end)
