#pragma once
// League sounds for the running champion, played by the native layer instead of Isaac's sounds.xml.
//
// Isaac loads every sound in content/sounds.xml at startup, which stops scaling after a handful of champions, so each
// champion's League events live in <champ>_sfx.pak (scripts/extract_sounds.py: Ogg Vorbis straight out of the Wwise
// banks) and only the running champion's pak is loaded. Voices are decoded on first play (stb_vorbis), mixed in
// software and sent to waveOut at 44.1 kHz stereo, scaled by Isaac's own SFXVolume from options.ini.
struct lua_State;

void audio_set_pak(const char* path);   // load this pak (the champion's), dropping the previous one; same path: no-op
void audio_register(lua_State* L);      // sound / soundplaying / soundstop / soundhas / soundstopall in IsaacLeagueNative
