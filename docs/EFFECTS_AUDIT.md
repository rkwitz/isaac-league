# Champion effects audit (2026-12-10)

What was approximated instead of using League's real assets, what was fixed in this pass, and what is still left, for every champion.

## What applied to every champion

- **Ability indicators were never League's.** Every champion's aim indicator was a flat translucent rectangle or circle drawn by the overlay (that's the "square" on Xerath Q). **Fixed:** `scripts/export_targeting.py` now exports each spell's own `mTargeterDefinitions` from the champion bins (2,243 spells, 173 champions) into `mod/targeters.lua`, plus the 105 indicator textures (League's defaults from Global.wad and every champion's own overrides) into `league_targeting.pak`. The arrow (`locallinemissilebase` + `locallinemissiletarget`), range rings, ground circles, cones and walls are now drawn from that data. Charged spells (Xerath Q, Pyke Q) grow their arrow and ring over the dim "max charge" ghost, like League.
- **Trail effects were never drawn.** The native particle renderer skipped every trail emitter (`CameraTrail` / `ArbitraryTrail`): 1348 emitters inside effects the kits actually play, so missiles, dashes and weapon swings were missing their streaks. **Fixed:** the renderer now joins each trail emitter's particles into a ribbon (width, colour and fade from each point, texture tiled by `mBirthTilingSize`, cut at `mCutoff`). Needs an in-game look: it is written from the bin fields, not tuned against League side by side.
- **Beams were textured the wrong way round** (fixed 2026-12-24). League lays a `VfxPrimitiveBeam`'s texture with V along the beam while its UV scroll, tiling and `mBirthTilingSize` x run along it, so the renderer has to swap the two; it didn't, so scrolls slid sideways across the beam and wrapped. Xerath's idle bonds (80-unit-wide beams across 18-unit joint gaps) filled with hard-edged navy slabs, and every beam's lock-alpha (`uvMode` 2) and `textureMult` mask repeated with the tiling instead of covering the whole beam once, which is what cut Xerath Q's far end off bluntly. **Fixed** in `native/vfx.cpp` (101 kit beam systems across ~55 champions, e.g. Vel'Koz R, Karma W, Lux R). `native/render_shot.cpp` (built by `native/build.sh`) draws a champion and his effects offline through the same renderer, for before/after checks.
- **Champions' always-on effects were never played** (fixed 2026-12-24). Each skin's `idleParticlesEffects` (Brand's burning hands and hair, Thresh's head flame, Kalista's ghost glow, Viktor's staff, Mordekaiser's mace...) were only ever played for Xerath. **Fixed:** `scripts/export_idle_fx.py` writes them for every champion (59 champions, 188 effects) to `mod/idle_fx.lua`, and `IDLEFX` in main.lua plays them while the champion is alive and shown.
- **Missiles were drawn in the wrong frame** (fixed 2026-12-24). League turns a missile's particle system so local +Y runs along the flight and +Z points up; other effects keep +Y up. Missile effects are authored for that (in missile systems arbitrary quads are mostly unrotated, elsewhere mostly tipped 90 degrees to lie flat; Gnar's boomerang spins about Z), so drawn upright Xerath's auto-attack bolt always pointed up the screen and vanished edge-on when fired sideways, Sivir's and Gnar's boomerangs stood on edge and Shen's and Pyke's streaks pointed the wrong way. **Fixed:** `scripts/export_missiles.py` lists every key a spell names in `mMissileEffectKey`, plus keys named like a missile (`_mis`, not `_mis_tar`), in `mod/missile_fx.lua`; `vfx()` passes `VFX_MISSILE` for them and `vfx.cpp` pitches the system's frame. Child systems a missile starts keep the ordinary frame.
- **Effects on a joint stood upright, and 14 kits left the joint out** (fixed 2026-12-25). Effects riding a joint now turn with it, so weapon glows lie along weapons and attack swipes land in front, for every champion. Miss Fortune, Ahri, Draven, Jax, Kai'Sa, Karma, Kassadin, K'Sante, Lucian, Master Yi, Rell, Singed, Sylas and Yunara play their buff effects on League's joints instead of at the feet.
- **The other kits' effects without a joint sat at the feet** (fixed 2026-12-25). Every body effect of all 173 champions was checked: League's joint where its files list one, else a joint picked from before/after renders (185 effects, `scripts/guessed_joints.json`), e.g. Fiora E, Twitch R, shield bubbles centred on the body. Not seen in the game yet. Placed by name only, as their render showed nothing: Kled R head, Sion Q weapon, Darius R axe, Nasus W hand, Miss Fortune R muzzle flash, Sett Q feet, Twisted Fate R hands, Trundle R eyes, Yasuo Q3 hand, Fiddlesticks R hands.
- **Missiles were upside down, and what they carry was turned wrong** (fixed 2026-12-25). +Z had been taken as down, but League puts missiles' ground glows and shadows at -Z, so they floated above the missile. A missile's child effects now take their parent particle's own turn (Miss Fortune R's flames lay across the flight), and `childEmitOnDeath` is read from the child set, where League keeps it: end bursts played at the start of the flight. Not turned: children on a joint of a mesh (`boneToSpawnAt`) and ones League sizes by the height of what they are bound to (Irelia R's blade glows).
- **Cone indicators were half as wide as League's** (fixed 2026-12-25). `coneAngleDegrees` is measured from the middle to an edge.
- **Model parts textured through a material wore the body texture** (fixed 2026-12-24). A skin's `materialOverride` that names a `Material` (capital M in the cdtb dumps) instead of a `texture` was skipped, as was the sampler field `TextureName`, so 33 champions' tails, wings, weapons and props were drawn with the body texture: Ahri's tails, Kayle's, Morgana's, Rakan's and Xayah's wings, Sylas's chains, Viego's sword and crown, Willump, Yuumi, Zoe's hair, Milio's backpack, LeBlanc's cape and more. **Fixed** in `champ_info.material_texture` (the packed shaders' `Main_Texture`, else the diffuse); re-run `export_model.py --champ <c>` after changing it.
- **Ground projections ignored their colour** (fixed 2026-12-24): `mProjection.colorModulate` was unread, so Milio's warm backpack glow was a full-white disc.
- **Ground projections were never drawn.** `PlanarProjection` emitters (66, e.g. Kindred, Rek'Sai, Smolder, Zyra) were skipped. **Fixed:** drawn as decals flat on the floor.
- **Still not drawn:** `CameraSegmentBeam` (only Xerath Q's crackle uses it).
- **Effects the kits never play.** Counting each champion's ability effects in its League resource list that no kit code or animation event starts (enemy-team red variants, audio-only and child systems left out), 2075 remain. Some are alternate or conditional versions that a kit legitimately doesn't need, but many are real gaps (Ashe's `Ashe_E_tar_linger` and `Ashe_Q_Hurricane_mis`, for example). Listed per champion below.
- **Indicators still using the flat stand-in:** 34 spells where the kit's spell has no League targeter in the bins (Caitlyn's bin has none for Q/E/R, Udyr's stances, a few wrappers). Listed below.
- Gameplay stand-ins noted earlier (pet/form champions like Annie's Tibbers, Nidalee, Jayce, Kayn, Sylas's borrowed ultimates, Viego) use League's own models and effects; the approximations there are behaviour, not art.

## Per champion

### Aatrox
- Fixed: ability indicators now League's own targeter art.
- Left: 8 League effects the kit never plays: `Aatrox_E_Buf_Sword`, `Aatrox_E_Dash_trail`, `Aatrox_Q_cas1`, `Aatrox_Q_cas2`, `Aatrox_Q_cas3`, `Aatrox_R_Revive_Diration_Sword`, `Aatrox_R_Revive_Duration`, `Aatrox_W_Core`.

### Ahri
- Fixed: ability indicators now League's own targeter art; 38 trail emitters now drawn.
- Left: 9 League effects the kit never plays: `Ahri_P`, `Ahri_P_Orb_champion`, `Ahri_P_tar`, `Ahri_Q_Speed`, `Ahri_R_Ready_Aura`, `Ahri_R_Ready_tar`, `Ahri_R_TextureSwaps`, `Ahri_R_Transform_Out`, `Ahri_R_mis`.

### Akali
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn.
- Left: 24 League effects the kit never plays: `Akali_E_Dash_Snow`, `Akali_E_Dash_Water`, `Akali_E_Missed_Ground_Dust`, `Akali_E_Missed_Ground_Snow`, `Akali_E_Missed_Ground_Water`, `Akali_E_Run_Dust`, `Akali_E_Run_Snow`, `Akali_E_Run_Water`, `Akali_P_Activate_Mis`, `Akali_P_Tar_Close`, `Akali_P_VFX_Mis`, `Akali_P_VFX_Mis_Dummy`, `Akali_Q_Kunai`, `Akali_Q_Kunai_Snow`, `Akali_Q_Kunai_Water`, `Akali_Q_heal`, `Akali_Q_heal_mis`, `Akali_R_Cas_Dust`, `Akali_R_Cas_Snow`, `Akali_R_Cas_Water`, `Akali_R_Dash_Snow`, `Akali_R_Dash_Water`, `Akali_W_GlobalInvisibilityShimmerLong`, `Akali_W_Smoke_Ring_Node`.

### Akshan
- Fixed: ability indicators now League's own targeter art; 5 trail emitters now drawn.
- Left: 21 League effects the kit never plays: `Akshan_E_HookShot2`, `Akshan_E_SwingWater_CCW`, `Akshan_E_SwingWater_CW`, `Akshan_Q_Tar_Minion`, `Akshan_R_Beam2`, `Akshan_R_Relics`, `Akshan_R_beam`, `Akshan_W_Gold`, `Akshan_W_ManaRegen`, `Akshan_W_Mark`, `Akshan_W_MarkDetonate`, `Akshan_W_MarkTimer_AkshanOnly`, `Akshan_W_Mark_1Kill`, `Akshan_W_Mark_2Kills`, `Akshan_W_Mark_3Kills`, `Akshan_W_Mark_4Kills`, `Akshan_W_Revive`, `Akshan_W_Revive_Tar`, `Akshan_W_StealthRadius`, `Akshan_W_StealthTimer`, `Akshan_W_Trail`.

### Alistar
- Fixed: ability indicators now League's own targeter art.
- Left: 12 League effects the kit never plays: `Alistar_E_Hand_01`, `Alistar_E_Head_01`, `Alistar_E_Meditate_01`, `Alistar_E_NosePuffs_01`, `Alistar_E_ShockwaveImpact`, `Alistar_E_stack_1`, `Alistar_E_stack_2`, `Alistar_E_stack_3`, `Alistar_E_stack_4`, `Alistar_E_stack_5`, `Alistar_E_stack_break`, `Alistar_P_Heal_mis_01`.

### Ambessa
- Fixed: ability indicators now League's own targeter art.
- Left: 14 League effects the kit never plays: `Ambessa_P_SpecialAttack_Ready_Weapon_L`, `Ambessa_P_SpecialAttack_Ready_Weapon_R`, `Ambessa_P_SpecialAttack_Swipe_L`, `Ambessa_P_SpecialAttack_Swipe_L_Short`, `Ambessa_P_SpecialAttack_Swipe_R`, `Ambessa_P_SpecialAttack_Swipe_R_Short`, `Ambessa_P_Takedown_GlowUp`, `Ambessa_P_Takedown_HairVFX`, `Ambessa_R_Cas_Residual`, `Ambessa_R_Energy_Avatar`, `Ambessa_R_Position_Marker`, `Ambessa_W_Danger_Cue`, `Ambessa_W_Danger_Cue_Hand_Greater`, `Ambessa_W_Danger_Cue_Hand_Lesser`.

### Amumu
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn.
- Left: 5 League effects the kit never plays: `Amumu_BA_Dust`, `Amumu_Q_beam_01`, `Amumu_R_CurseBandages_cas`, `Amumu_R_buf_tar_01`, `Amumu_W_NB_AOE_01`.

### Anivia
- Fixed: ability indicators now League's own targeter art; 4 trail emitters now drawn.
- Left: 4 League effects the kit never plays: `Anivia_Q_AOE_Mis`, `Anivia_R_Prison_tar_01`, `Anivia_R_Shard_tar`, `Anivia_R_Tar`.

### Annie
- Fixed: ability indicators now League's own targeter art; 3 trail emitters now drawn.
- Left: 5 League effects the kit never plays: `Annie_E_Explosion_BV2`, `Annie_P_Ring_Range`, `Annie_Q_tar_02`, `Annie_R_Tibbers_Frenzy_buf_01`, `Annie_W_buf`.

### Aphelios
- Fixed: ability indicators now League's own targeter art; 4 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: Q (custom, spell ApheliosQ_ClientTooltipWrapper).
- Left: 49 League effects the kit never plays: `Aphelios_BA_calibrum_mis_line`, `Aphelios_BA_crescendum_hit_tar`, `Aphelios_BA_crescendum_hit_tar_mini`, `Aphelios_BA_crescendum_mis`, `Aphelios_BA_crescendum_mis_linger`, `Aphelios_BA_crescendum_mis_linger_mini`, `Aphelios_BA_crescendum_mis_mini`, `Aphelios_BA_crescendum_mis_mini_outro`, `Aphelios_BA_crescendum_mis_mini_return`, `Aphelios_BA_crescendum_mis_mini_self`, `Aphelios_BA_crescendum_mis_return`, `Aphelios_BA_gravitum_hit`, `Aphelios_BA_gravitum_mis`, `Aphelios_BA_infernum_mis`, `Aphelios_BA_severum_mis`, `Aphelios_BA_severum_mis2`, `Aphelios_P_CameraBoundVFX_Pop`, `Aphelios_Q_calibrum_mark`, `Aphelios_Q_calibrum_mark_outro`, `Aphelios_Q_calibrum_mark_self`, `Aphelios_Q_infernum_mis`, `Aphelios_Q_severum_tar`, `Aphelios_R_Explosion`, `Aphelios_R_Explosion_calibrum`, `Aphelios_R_Explosion_crescendum`, `Aphelios_R_Explosion_gravitum`, `Aphelios_R_Explosion_infernum`, `Aphelios_R_Explosion_severum`, `Aphelios_R_Mis_calibrum`, `Aphelios_R_Mis_crescendum`, `Aphelios_R_Mis_gravitum`, `Aphelios_R_Mis_infernum`, `Aphelios_R_Mis_severum`, `Aphelios_R_cas_calibrum`, `Aphelios_R_cas_crescendum`, `Aphelios_R_cas_gravitum`, `Aphelios_R_cas_infernum`, `Aphelios_R_cas_severum`, `Aphelios_R_hit_tar_small`, `Aphelios_R_moonbeam_calibrum`, `Aphelios_R_moonbeam_calibrum_boom`, `Aphelios_R_moonbeam_crescendum`, `Aphelios_R_moonbeam_crescendum_boom`, `Aphelios_R_moonbeam_gravitum`, `Aphelios_R_moonbeam_gravitum_boom`, `Aphelios_R_moonbeam_infernum`, `Aphelios_R_moonbeam_infernum_boom`, `Aphelios_R_moonbeam_severum`, `Aphelios_R_moonbeam_severum_boom`.

### Ashe
- Fixed: ability indicators now League's own targeter art.
- Left: 2 League effects the kit never plays: `Ashe_E_tar_linger`, `Ashe_Q_Hurricane_mis`.

### Aurelion Sol
- Fixed: ability indicators now League's own targeter art; 15 trail emitters now drawn; 4 ground projections now drawn.
- Left: 15 League effects the kit never plays: `AurelionSol_BA_Cas`, `AurelionSol_E_AoE_ExecuteZone_StarSpiral`, `AurelionSol_E_AoE_ExecuteZone_Stars`, `AurelionSol_E_AoE_StackProc`, `AurelionSol_E_AoE_Tell_Interior`, `AurelionSol_E_Execute_Player`, `AurelionSol_E_Tar_Inner`, `AurelionSol_E_Tar_Suction`, `AurelionSol_P_SkinOverride`, `AurelionSol_Q_Ring_Timer_Minion`, `AurelionSol_Q_Tar`, `AurelionSol_Q_Tar_Cone`, `AurelionSol_R_Mis_Tell`, `AurelionSol_W_FlightTarget`, `AurelionSol_W_FlightTarget_Beam`.

### Aurora
- Fixed: ability indicators now League's own targeter art; 43 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: E (custom, spell AuroraE).
- Left: 8 League effects the kit never plays: `Aurora_E_tar`, `Aurora_P`, `Aurora_P_SpiritOverlay`, `Aurora_P_ring1`, `Aurora_P_ring2`, `Aurora_Q_backtar`, `Aurora_R_traveler`, `Aurora_W_CameraBoundVFX`.

### Azir
- Fixed: ability indicators now League's own targeter art.
- Left: 20 League effects the kit never plays: `AzirBase_P_SunDisc_ChannelComplete_BV2`, `Azir_E_SoldierDustTrail`, `Azir_P_Avatar`, `Azir_P_Soldier_Ring`, `Azir_P_Soldier_Ring2`, `Azir_P_SunDisc_Attach01`, `Azir_P_SunDisc_Avatar`, `Azir_P_SunDisc_Buffed`, `Azir_P_SunDisc_Cas`, `Azir_P_SunDisc_ChannelComplete`, `Azir_Q_Tar01`, `Azir_Q_Tar02`, `Azir_R_Soldiers_Mis_White`, `Azir_W_AS_buf`, `Azir_W_Sandbib`, `Azir_W_SoldierCape`, `Azir_W_TowerSandbib`, `Azir_W_WeaponGlow`, `Azir_W_WeaponGlow2`, `Azirbase_R_Tar02_BV2`.

### Bard
- Fixed: ability indicators now League's own targeter art; 10 trail emitters now drawn.
- Left: 14 League effects the kit never plays: `Bard_HackSkin0_E_Door_click_confirm_BV2`, `Bard_P_Meep_Flight_Trail`, `Bard_P_Meep_Upgrade_Eyeglow`, `Bard_P_Meep_Upgrade_Sparkles`, `Bard_P_Meep_appear_others`, `Bard_P_Meep_hit_cone`, `Bard_P_Meep_mis`, `Bard_P_chime_disappearing_soon`, `Bard_P_chime_non_bard`, `Bard_P_chime_pickup_mis`, `Bard_Q_Missile2_chain`, `Bard_R_Stasis_tar_green`, `Bard_R_Stasis_tar_warn_green`, `Bard_R_stasis_skin_quiet`.

### Bel'Veth
- Fixed: ability indicators now League's own targeter art; 7 trail emitters now drawn.
- Left: 15 League effects the kit never plays: `Belveth_BA_Mid_WingTips`, `Belveth_BA_Slow_WingTips`, `Belveth_BA_Ult_Mid_WingTips`, `Belveth_E_Invuln`, `Belveth_E_Tar_Chest`, `Belveth_P_Target`, `Belveth_P_Target_BV`, `Belveth_Q_Direction_BVOnly`, `Belveth_Q_Direction_Timer_BVOnly`, `Belveth_R_Minion_Transform`, `Belveth_R_Minion_Transform_Impact`, `Belveth_R_TrackerLine`, `Belveth_R_ring1`, `Belveth_R_ring10`, `Belveth_R_ring5`.

### Blitzcrank
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn.
- Left: 10 League effects the kit never plays: `Blitzcrank_E_buf_01`, `Blitzcrank_E_buf_02`, `Blitzcrank_E_pfist_01`, `Blitzcrank_E_pfist_02`, `Blitzcrank_E_tar_2`, `Blitzcrank_P_Shield_hit_01`, `Blitzcrank_Q_mis_return`, `Blitzcrank_R_Tether`, `Blitzcrank_R_TetherDistanceRing`, `Blitzcrank_R_timer`.

### Brand
- Fixed: ability indicators now League's own targeter art; 13 trail emitters now drawn.
- Left: 9 League effects the kit never plays: `Brand_E_Conflagration_buf`, `Brand_E_Overlay_tar`, `Brand_E_Range_Ring`, `Brand_E_Range_Ring_ext`, `Brand_P_hotfoot`, `Brand_R_Wildfire_buf`, `Brand_R_Wildfire_cas`, `Brand_W_POF_cas`, `Brand_W_POF_tar_green`.

### Braum
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: 15 League effects the kit never plays: `Braum_BA_hit_tar_02`, `Braum_BA_hit_tar_03`, `Braum_E_Block_BA_cas`, `Braum_E_Block_BA_cas2`, `Braum_E_Block_Spell_cas2`, `Braum_E_Block_Spell_self`, `Braum_E_Mis_Dummy_timer_01`, `Braum_P_Poro_mustache`, `Braum_P_stack_1`, `Braum_P_stack_2`, `Braum_P_stack_3`, `Braum_R_Slow_Freeze_tar`, `Braum_R_Small_mis`, `Braum_R_Telegraph_Green`, `Braum_R_mis_endCap_Blue`.

### Briar
- Fixed: ability indicators now League's own targeter art; 15 trail emitters now drawn; 1 ground projection now drawn.
- Left: 6 League effects the kit never plays: `Briar_BA_Frenzy_Tar`, `Briar_P_Counter_01`, `Briar_P_Counter_05`, `Briar_Q_Chest_Tar`, `Briar_R_Berserk_Target_Detailed`, `Briar_R_tar`.

### Caitlyn
- Fixed: ability indicators now League's own targeter art; 24 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: Q (line, spell CaitlynQ), E (line, spell CaitlynE), R (target, spell CaitlynR).
- Left: 1 League effect the kit never plays: `Caitlyn_W_tar_slow`.

### Camille
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn.
- Left: indicator still a flat stand-in shape: R (target, spell CamilleR).
- Left: 12 League effects the kit never plays: `Camille_BA_2_tar`, `Camille_BA_3_tar`, `Camille_BA_4_tar`, `Camille_E_mis_shoot_side`, `Camille_P_Magic_Marker`, `Camille_P_Physical_Marker`, `Camille_P_buf_magical`, `Camille_Q_2_buf_shin`, `Camille_Q_Timer_shin`, `Camille_R_BA_tar_tether`, `Camille_R_buf`, `Camille_W_Buf`.

### Cassiopeia
- Fixed: ability indicators now League's own targeter art; 6 trail emitters now drawn.
- Left: 6 League effects the kit never plays: `Cassiopeia_P_PassiveCeremony`, `Cassiopeia_Q_tick_minion`, `Cassiopeia_R_tar_miss_01`, `Cassiopeia_R_turnback_01`, `Cassiopeia_W_WCircle_tar_green`, `Cassiopeia_W_buf_acidtrail_01`.

### Cho'Gath
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: nothing found.

### Corki
- Fixed: ability indicators now League's own targeter art; 3 trail emitters now drawn; 1 ground projection now drawn.
- Left: 7 League effects the kit never plays: `Corki_BA_mis_crit`, `Corki_E_mis_01`, `Corki_W_DZ_fire_buf_01`, `Corki_W_Loaded_tar`, `Corki_W_Ring`, `Corki_W_tar`, `Corki_W_tar_buf`.

### Darius
- Fixed: ability indicators now League's own targeter art.
- Left: 21 League effects the kit never plays: `Darius_E_Axegrab_Collision`, `Darius_E_Tar_Unit_Trail`, `Darius_E_tar_02`, `Darius_P_axe_handle`, `Darius_P_axe_tip`, `Darius_P_enraged_shoulder_L`, `Darius_P_enraged_shoulder_R`, `Darius_P_nova`, `Darius_R_Ready`, `Darius_R_blood_spatter_self`, `Darius_R_tar`, `Darius_R_tar_02`, `Darius_R_tar_03`, `Darius_W_weapon_02`, `Darius_W_weapon_02_Norse_King`, `Darius_W_weapon_03`, `Darius_W_weapon_04`, `Darius_passive_overhead_max_stack`, `darius_E_weapon_trigger`, `darius_Q_aoe_cast_mist`, `darius_Q_impact_spray`.

### Diana
- Fixed: ability indicators now League's own targeter art.
- Left: 12 League effects the kit never plays: `Diana_E_Precas`, `Diana_E_hit_tar_01`, `Diana_P_Buf_Body`, `Diana_Q_Moonlight_Champ_Self`, `Diana_Q_Moonlight_Self`, `Diana_Q_Trail_Outer`, `Diana_R_End`, `Diana_R_Hit_1`, `Diana_R_Hit_2`, `Diana_R_Hit_3`, `Diana_R_Hit_4`, `Diana_R_Hit_5`.

### Dr
- Fixed: ability indicators now League's own targeter art; 11 trail emitters now drawn.
- Left: 19 League effects the kit never plays: `DrMundo_BA_tar_02`, `DrMundo_E_Beam`, `DrMundo_E_Buf`, `DrMundo_P_Block_Spell_cas`, `DrMundo_P_Body_Fresnel`, `DrMundo_P_Buf_Regen`, `DrMundo_P_Cannister_Crush`, `DrMundo_P_Cannister_Ground`, `DrMundo_P_Cannister_Into_Ult_Transition`, `DrMundo_P_Cannister_Missile`, `DrMundo_P_Cannister_Outof_Ult_Transition`, `DrMundo_P_Cannister_UltForm`, `DrMundo_P_Capacitor`, `DrMundo_P_Capacitor_Glow`, `DrMundo_P_Cash_Sign_Shoulder_R`, `DrMundo_P_TrackerLine`, `DrMundo_Q_Mis01`, `DrMundo_Q_Tar_Cleaver`, `DrMundo_R_tar_hit_01`.

### Draven
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn; 2 ground projections now drawn.
- Left: 1 League effect the kit never plays: `Draven_Q_Crit_Mis`.

### Ekko
- Fixed: ability indicators now League's own targeter art; 13 trail emitters now drawn.
- Left: 23 League effects the kit never plays: `Ekko_BA_Attack_P_1`, `Ekko_BA_Attack_P_2`, `Ekko_BA_Attack_P_3`, `Ekko_BA_Trail_3`, `Ekko_Base_W_Branched_Resolve_BV2`, `Ekko_P_Disappear`, `Ekko_P_Proc_Cool`, `Ekko_P_Slow_Avatar`, `Ekko_Q_Mis`, `Ekko_R_RewindPose1`, `Ekko_R_RewindPose2`, `Ekko_R_RewindPose3`, `Ekko_R_RewindPose4`, `Ekko_R_RewindPose5`, `Ekko_R_RewindPose6`, `Ekko_R_TrailEndPose1`, `Ekko_R_TrailEndPose2`, `Ekko_R_TrailEndPose3`, `Ekko_R_TrailEndPose4`, `Ekko_R_TrailEndPose5`, `Ekko_R_TrailEndPose6`, `Ekko_W_Branched_Resolve`, `Ekko_W_Shield_HitDodge`.

### Elise
- Fixed: ability indicators now League's own targeter art; 24 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: E (custom, spell EliseSpiderE), R (custom, spell EliseR).
- Left: 12 League effects the kit never plays: `EliseSpider_BA_tar_bloodless`, `EliseSpiderling_BA_tar_W_bloodless`, `EliseSpiderling_BA_tar_bloodless`, `Elise_BA_Spiderling_tar_02`, `Elise_E_buf_01`, `Elise_E_tar2`, `Elise_E_tar_Avatar`, `Elise_Spider_W_buf_heal`, `Elise_Spider_W_buf_move`, `Elise_W_detonate_bloodless`, `SQ_spider_Q_cas_BV2`, `SQ_spider_W_move_buf_BV2`.

### Evelynn
- Fixed: ability indicators now League's own targeter art; 5 trail emitters now drawn.
- Left: 20 League effects the kit never plays: `Evelynn_P_CameraBoundVFX`, `Evelynn_P_Heal_BodyGlow`, `Evelynn_P_Pre_6_BodyEffects`, `Evelynn_P_Pre_6_HeadEffects`, `Evelynn_P_Pulse`, `Evelynn_P_Stealth_Head`, `Evelynn_P_Stealth_L_Foot`, `Evelynn_P_Stealth_L_Hand`, `Evelynn_P_Stealth_R_Foot`, `Evelynn_P_Stealth_R_Hand`, `Evelynn_Passive_Hair`, `Evelynn_Q_Beam`, `Evelynn_Q_Beam_Return`, `Evelynn_Q_Mis_Linger`, `Evelynn_Q_Sphere_Explode`, `Evelynn_R_Activate`, `Evelynn_W_Cas_Beam`, `Evelynn_W_Fizz_Mark_Decay`, `Evelynn_W_Mark_Cook_Ground`, `Evelynn_W_Tar`.

### Ezreal
- Fixed: ability indicators now League's own targeter art; 7 trail emitters now drawn.
- Left: 23 League effects the kit never plays: `Ezreal_BA_crit_mis`, `Ezreal_E_mis_Lvl2`, `Ezreal_E_mis_Lvl3`, `Ezreal_E_mis_Lvl4`, `Ezreal_P_glow01`, `Ezreal_P_glow02`, `Ezreal_P_glow03`, `Ezreal_P_glow04`, `Ezreal_P_glow05`, `Ezreal_Q_mis_Lvl2`, `Ezreal_Q_mis_Lvl3`, `Ezreal_Q_mis_Lvl4`, `Ezreal_R_Cyber_Upgraded_Busy`, `Ezreal_R_mis_Lvl1`, `Ezreal_R_mis_Lvl2`, `Ezreal_R_mis_Lvl3`, `Ezreal_W_Baron_tar`, `Ezreal_W_Dragon_tar`, `Ezreal_W_hit_Objects`, `Ezreal_W_mis_Lvl2`, `Ezreal_W_mis_Lvl3`, `Ezreal_W_mis_Lvl4`, `Ezreal_W_objective_tar`.

### Fiddlesticks
- Fixed: ability indicators now League's own targeter art; 32 trail emitters now drawn.
- Left: 7 League effects the kit never plays: `FiddleSticks_BA_1_Melee_tar`, `FiddleSticks_BA_2_Melee_tar`, `FiddleSticks_P_Effigy_Body`, `FiddleSticks_P_Effigy_Sweeper`, `FiddleSticks_Q_Mis_Extra_Damage`, `FiddleSticks_W_Drain_Minions`, `FiddleSticks_W_Missile_Minions`.

### Fiora
- Fixed: ability indicators now League's own targeter art; 3 trail emitters now drawn; 1 ground projection now drawn.
- Left: 28 League effects the kit never plays: `Fiora_BA_Crit`, `Fiora_Passive_NE`, `Fiora_Passive_NE_Timeout`, `Fiora_Passive_NW`, `Fiora_Passive_NW_Timeout`, `Fiora_Passive_SE`, `Fiora_Passive_SE_Timeout`, `Fiora_Passive_SW`, `Fiora_Passive_SW_Timeout`, `Fiora_R_Mark_NE`, `Fiora_R_Mark_NE_FioraOnly`, `Fiora_R_Mark_NW`, `Fiora_R_Mark_NW_FioraOnly`, `Fiora_R_Mark_SE`, `Fiora_R_Mark_SE_FioraOnly`, `Fiora_R_Mark_SW`, `Fiora_R_Mark_SW_FioraOnly`, `Fiora_R_NE_Timeout`, `Fiora_R_NE_Timeout_FioraOnly`, `Fiora_R_NW_Timeout`, `Fiora_R_NW_Timeout_FioraOnly`, `Fiora_R_SE_Timeout`, `Fiora_R_SE_Timeout_FioraOnly`, `Fiora_R_SW_Timeout`, `Fiora_R_SW_Timeout_FioraOnly`, `Fiora_W_Block_CC`, `Fiora_W_Stun_Mis`, `Fiora_W_Telegraph`.

### Fizz
- Fixed: ability indicators now League's own targeter art; 10 trail emitters now drawn.
- Left: 15 League effects the kit never plays: `Fizz_BA_crit_Splash`, `Fizz_Q_debuff`, `Fizz_R_Ground`, `Fizz_R_Ring_Green`, `Fizz_R_Ring_GreenGround`, `Fizz_R_Shark_trap_set_01`, `Fizz_R_bounce_impact`, `Fizz_R_misBigHop`, `Fizz_R_misMidHop`, `Fizz_W_DmgMarker`, `Fizz_W_DmgMarkerDecay`, `Fizz_W_DmgMarkerDecay_Minion`, `Fizz_W_DmgMarkerMaintain`, `Fizz_W_DmgMarkerMaintain_Minion`, `Fizz_W_buff`.

### Galio
- Fixed: ability indicators now League's own targeter art; 12 trail emitters now drawn.
- Left: 14 League effects the kit never plays: `Galio_BA_hit_tar`, `Galio_E_Cas_DropFlash`, `Galio_E_Tar_Small`, `Galio_P_buf`, `Galio_P_buf_Body`, `Galio_R_Cas_Fly_Close`, `Galio_R_Cas_Fly_Mid`, `Galio_R_Cas_Hover_Close`, `Galio_R_Cas_Hover_Wings`, `Galio_R_Cas_Hover_Wings_Close`, `Galio_R_Cas_Takeoff_Chest`, `Galio_R_DR`, `Galio_Temp_R_Delay`, `Galio_W_DR_BlockHit`.

### Gangplank
- Fixed: ability indicators now League's own targeter art; 3 trail emitters now drawn.
- Left: 8 League effects the kit never plays: `Gangplank_E_Fuze_Lit`, `Gangplank_E_Timer2`, `Gangplank_E_Timer3`, `Gangplank_E_Timer4`, `Gangplank_Q_Token`, `Gangplank_R_AoE_Center_Green`, `Gangplank_R_AoE_Green`, `Gangplank_R_Point_Blue`.

### Garen
- Fixed: ability indicators now League's own targeter art.
- Left: 18 League effects the kit never plays: `Garen_BA_trail_01`, `Garen_E_Cas`, `Garen_E_Nearest_Buf`, `Garen_E_Tar_Bloodless`, `Garen_P_Boost`, `Garen_Q_Cas_Sword`, `Garen_Q_Sword_Swipe_Blur`, `Garen_Q_mis_axis_01`, `Garen_R_Buf_Activate`, `Garen_R_Buf_Garen`, `Garen_R_Buf_Garen_Execute`, `Garen_R_Champ_Kill`, `Garen_Steel_Q_Electric_Sword_BV2`, `Garen_W_Avatar`, `Garen_W_Avatar_Fade`, `Garen_W_Deflect`, `Garen_W_Shoulder_L`, `Garen_W_Shoulder_R`.

### Gnar
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn; 2 ground projections now drawn.
- Left: 15 League effects the kit never plays: `GnarBig_BA_Tower`, `GnarBig_Q_GotRock_WhiteFlash`, `GnarBig_W_Tar`, `Gnar_E_bounce_friend`, `Gnar_P_Eyes_White`, `Gnar_P_Transform_Blink`, `Gnar_P_Transform_Drool`, `Gnar_P_counter_trail`, `Gnar_Q_Mis_db`, `Gnar_Q_Mis_db_tar`, `Gnar_Q_Target`, `Gnar_R_Cas_Green`, `Gnar_R_Hit`, `Gnar_R_trail`, `Gnar_W_buf_Boil`.

### Gragas
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: nothing found.

### Graves
- Fixed: ability indicators now League's own targeter art; 5 trail emitters now drawn.
- Left: 8 League effects the kit never plays: `Graves_E_buf`, `Graves_E_buf_1`, `Graves_E_buf_2`, `Graves_E_buf_3`, `Graves_E_buf_4`, `Graves_E_buf_5`, `Graves_E_buf_6`, `Graves_P_ShotAttack_01`.

### Gwen
- Fixed: ability indicators now League's own targeter art; 32 trail emitters now drawn.
- Left: 8 League effects the kit never plays: `Gwen_BA_Impact01`, `Gwen_BA_Impact02`, `Gwen_BA_Impact03`, `Gwen_R_BonusNeedles_Buff02`, `Gwen_W_GlobalVisual_01`, `Gwen_W_GlobalVisual_02_Steps`, `Gwen_W_Missile_Overlay`, `Gwen_W_Untarget_Decal_01`.

### Hecarim
- Fixed: ability indicators now League's own targeter art; 6 trail emitters now drawn.
- Left: 15 League effects the kit never plays: `Hecarim_BA_tar_Left`, `Hecarim_E_speed_buf_02`, `Hecarim_E_speed_buf_2`, `Hecarim_E_weapon_buf2`, `Hecarim_Q_weapon`, `Hecarim_R_C_01`, `Hecarim_R_Hooves_Low`, `Hecarim_R_L1`, `Hecarim_R_L2`, `Hecarim_R_R1`, `Hecarim_R_R2`, `Hecarim_W_eff`, `Hecarim_W_eff_02`, `Hecarim_W_syphon`, `Hecarim_W_tar`.

### Heimerdinger
- Fixed: ability indicators now League's own targeter art.
- Left: 15 League effects the kit never plays: `Heimer_Q_Ammo1`, `Heimer_Q_Ammo1_BV2`, `Heimer_Q_Ammo2_BV2`, `Heimer_Q_Ammo3_BV2`, `Heimer_Q_Ammo_Spend_BV2`, `Heimerdinger_E_Cas_Ult`, `Heimerdinger_Q_Ammo_Spend`, `Heimerdinger_Q_Turret_Exclamation`, `Heimerdinger_Q_aggro`, `Heimerdinger_Q_directAggro`, `Heimerdinger_Q_target`, `Heimerdinger_R_Beam`, `Heimerdinger_R_Cast_BV2`, `heimerdinger_hexTech_mis_ult_BV2`, `heimerdinger_ult_turret_ring_BV2`.

### Hwei
- Fixed: ability indicators now League's own targeter art; 47 trail emitters now drawn.
- Left: 16 League effects the kit never plays: `Hwei_E_Ink_Primed`, `Hwei_E_Ink_Trail`, `Hwei_E_W_Eye`, `Hwei_E_W_Eye_Waiting`, `Hwei_E_W_Line`, `Hwei_E_W_stare_Direction`, `Hwei_Passive_mark_ring`, `Hwei_Q_Ink_Primed`, `Hwei_Q_Ink_Trail`, `Hwei_R_Turn_Desaturate`, `Hwei_W_E_Foxfire_Mis`, `Hwei_W_E_end`, `Hwei_W_Ink_Primed`, `Hwei_W_Ink_Trail`, `Hwei_W_Q_Tar`, `Hwei_W_W_Shield_Break`.

### Illaoi
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn.
- Left: 56 League effects the kit never plays: `IllaoiBase_E_SpiritTimerA_BV2`, `IllaoiBase_E_SpiritTimerOutline_BV2`, `Illaoi_BA_1`, `Illaoi_BA_Crit`, `Illaoi_BA_Swipe1`, `Illaoi_BA_Swipe2`, `Illaoi_BA_Swipe3`, `Illaoi_BA_Tower`, `Illaoi_E_CastAvatar`, `Illaoi_E_CastShadow`, `Illaoi_E_LinkBeam_Damage`, `Illaoi_E_SpiritHeal`, `Illaoi_E_SpiritTimerA`, `Illaoi_E_SpiritTimerB`, `Illaoi_E_SpiritTimerC`, `Illaoi_E_SpiritTimerD`, `Illaoi_E_SpiritTimerE`, `Illaoi_E_SpiritTimerF`, `Illaoi_E_SpiritTimerG`, `Illaoi_E_SpiritTimerH`, `Illaoi_E_SpiritTimerI`, `Illaoi_E_SpiritTimerJ`, `Illaoi_E_SpiritTimerK`, `Illaoi_E_SpiritTimerOutline`, `Illaoi_E_SpiritTimerShatter`, `Illaoi_E_StunImpact`, `Illaoi_E_TentacleGlow`, `Illaoi_E_TentacleGlowHIT`, `Illaoi_E_TentacleMat`, `Illaoi_E_VesselB`, `Illaoi_E_VesselShowAllB`, `Illaoi_E_Vessel_DebuffVO`, `Illaoi_E_Vessel_IllaoiSelfOnly`, `Illaoi_E_Vessel_TentacleKill`, `Illaoi_E_Watched`, `Illaoi_E_linkdamageAvatar`, `Illaoi_E_tar_minion`, `Illaoi_P_Slow`, `Illaoi_P_SlowGround`, `Illaoi_P_TentacleAvatarActive`, `Illaoi_P_TentacleAvatarDormant`, `Illaoi_P_TentacleBaseActive`, `Illaoi_P_TentacleBaseDormant`, `Illaoi_P_TentacleCasLite`, `Illaoi_P_tarAvatarDirectional`, `Illaoi_P_tarDirectional`, `Illaoi_P_tarMinion`, `Illaoi_Q_tarAvatarDirectional`, `Illaoi_Q_tarDirectional`, `Illaoi_Q_tarMinion`, `Illaoi_R_IllaoiBuffGlow`, `Illaoi_R_JumpTrail`, `Illaoi_R_tar_minion`, `Illaoi_W_AvatarGlow`, `Illaoi_W_Tower_tar`, `Illaoi_W_tarAvatar`.

### Irelia
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn.
- Left: indicator still a flat stand-in shape: Q (target, spell IreliaQ), E (circle, spell IreliaE), R (line, spell IreliaR).
- Left: 5 League effects the kit never plays: `Irelia_BA_Hit_02`, `Irelia_P_Far_swipe_03`, `Irelia_P_Hit_04`, `Irelia_P_Hit_Shields`, `Irelia_Q_Mark_SelfOnly`.

### Ivern
- Fixed: ability indicators now League's own targeter art; 6 trail emitters now drawn.
- Left: 38 League effects the kit never plays: `Ivern_BA_Ranged_Cas`, `Ivern_BA_Ranged_Tar`, `Ivern_BA_Ranged_avatarMesh`, `Ivern_E_Cas`, `Ivern_E_DamageShield_destroyed`, `Ivern_E_Whisp`, `Ivern_E_Whisp_Resolve`, `Ivern_P_BuffTransfer_Mis`, `Ivern_P_BuffTransfer_buf`, `Ivern_P_ChannelGround`, `Ivern_P_ChannelGround_scuttler`, `Ivern_P_FinishedGround`, `Ivern_P_FinishedGround_scuttler`, `Ivern_P_HarvestGround`, `Ivern_P_HarvestGround_scuttler`, `Ivern_P_Overlay`, `Ivern_P_blueBuff`, `Ivern_P_cas`, `Ivern_P_ring_timer`, `Ivern_P_ring_timer_decor`, `Ivern_P_ring_timer_scuttler`, `Ivern_R_BlueOverlay`, `Ivern_R_Overlay`, `Ivern_R_Overlay_Head`, `Ivern_R_Overlay_LHand`, `Ivern_R_Overlay_RHand`, `Ivern_R_lasersight_beam`, `Ivern_R_stack_1`, `Ivern_R_stack_2`, `Ivern_R_stack_3`, `Ivern_R_timer`, `Ivern_R_trail`, `Ivern_W_Butterfly_Glow_SM`, `Ivern_W_Exclamation`, `Ivern_W_Mis`, `Ivern_W_Passive_Range_01`, `Ivern_W_RH`, `Ivern_W_scanner`.

### Janna
- Fixed: ability indicators now League's own targeter art; 6 trail emitters now drawn.
- Left: 10 League effects the kit never plays: `Janna_Base_Q_WindTrail_BV2`, `Janna_Base_Q_WindTrail_Big2_BV2`, `Janna_Base_Q_WindTrail_Big_BV2`, `Janna_E_Tower_Buf`, `Janna_P_Buff`, `Janna_Q_Cas`, `Janna_Q_WindTrail`, `Janna_Q_WindTrail_Big`, `Janna_Q_WindTrail_Big2`, `Janna_W_Buf`.

### Jarvan IV
- Fixed: ability indicators now League's own targeter art; 3 trail emitters now drawn.
- Left: 4 League effects the kit never plays: `JarvanIV_BA_tar_02`, `JarvanIV_BA_tar_crit_01`, `JarvanIV_E_tar_green`, `JarvanIV_P_Timer_Ring_10s`.

### Jax
- Fixed: ability indicators now League's own targeter art; 3 trail emitters now drawn.
- Left: 4 League effects the kit never plays: `Jax_BA_tar_2`, `Jax_BA_tar_Turret`, `Jax_R_Hit_Both`, `Jax_R_TEMP_spark_hit`.

### Jayce
- Fixed: ability indicators now League's own targeter art; 7 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: R (?, spell JayceStanceGtH).

### Jhin
- Fixed: ability indicators now League's own targeter art; 13 trail emitters now drawn.
- Left: 7 League effects the kit never plays: `Jhin_BA_4th_shot_ready`, `Jhin_BA_Crit_Mis`, `Jhin_E_Mark_Activate`, `Jhin_Q_Kill_bounce_01`, `Jhin_Q_Kill_bounce_02`, `Jhin_Q_Kill_bounce_03`, `Jhin_W_charging`.

### Jinx
- Fixed: ability indicators now League's own targeter art; 6 trail emitters now drawn.
- Left: 15 League effects the kit never plays: `Jinx_E_Mine_Ready`, `Jinx_Q_Hurricane_Rocket_Tar_Unit`, `Jinx_Q_Hurricane_Rocket_tar`, `Jinx_Q_Minigun_Cas_Long`, `Jinx_Q_Minigun_Cas_Long2`, `Jinx_Q_Minigun_Cas_Medium`, `Jinx_Q_Minigun_Cas_PointBlank`, `Jinx_Q_Minigun_Crit_Cas`, `Jinx_Q_Minigun_Crit_Cas_Medium`, `Jinx_Q_Minigun_Crit_Cas_PointBlank`, `Jinx_Q_Minigun_Crit_Cas_Short`, `Jinx_Q_Rocket_Crit_Mis`, `Jinx_Q_Rocket_Hurricane_Mis`, `Jinx_Q_Rocket_tar`, `Jinx_W_Beam`.

### K'Sante
- Fixed: ability indicators now League's own targeter art; 4 trail emitters now drawn.
- Left: 9 League effects the kit never plays: `KSante_E_Shield_Dissipate`, `KSante_P_Tar_Warmup`, `KSante_Q3_Mis_Explosions`, `KSante_Q3_Mis_Explosions_Snow`, `KSante_Q3_Mis_Explosions_Water`, `KSante_Q_AoE_Snow`, `KSante_Q_AoE_Water`, `KSante_R_Cas_Crater`, `KSante_R_Interior_Wall_Booms`.

### Kai'Sa
- Fixed: ability indicators now League's own targeter art; 10 trail emitters now drawn.
- Left: 11 League effects the kit never plays: `Kaisa_P_stack_05`, `Kaisa_P_stack_full`, `Kaisa_Q_Tracker_tar`, `Kaisa_Q_Tracker_tar_iso`, `Kaisa_Q_Tracker_tar_minion`, `Kaisa_R_Dash_Start`, `Kaisa_R_Target_Ring`, `Kaisa_R_Target_activate`, `Kaisa_R_ready_beam`, `Kaisa_R_shield_end`, `Kaisa_R_tar`.

### Kalista
- Fixed: ability indicators now League's own targeter art; 11 trail emitters now drawn.
- Left: 37 League effects the kit never plays: `Kalista_BA_Spear_Hold`, `Kalista_BA_Spear_Hot_mis`, `Kalista_BA_Spear_Piece1`, `Kalista_BA_Spear_Piece2`, `Kalista_BA_Spear_Piece3`, `Kalista_BA_Spear_missed`, `Kalista_BA_tar_02`, `Kalista_E_Spear_out1`, `Kalista_E_Spear_out2`, `Kalista_E_Spear_out3`, `Kalista_E_Spear_out4`, `Kalista_E_Spear_out5`, `Kalista_E_Spear_out6`, `Kalista_E_Spear_out7`, `Kalista_E_Spear_out8`, `Kalista_E_Spear_out9`, `Kalista_E_Spear_tar1`, `Kalista_E_Spear_tar2`, `Kalista_E_Spear_tar3`, `Kalista_E_Spear_tar4`, `Kalista_E_Spear_tar5`, `Kalista_P_BladeFall`, `Kalista_P_BladeFall_Hero`, `Kalista_P_Blade_Hero_Left`, `Kalista_P_Blade_Hero_Right`, `Kalista_P_Blade_Left`, `Kalista_P_Blade_Right`, `Kalista_P_LinkBeam`, `Kalista_P_Spear_Channel_01`, `Kalista_Q_MS_tar_01`, `Kalista_Q_tar_NoE`, `Kalista_R_Charged_Proc`, `Kalista_R_Ground`, `Kalista_R_aestheticmis`, `Kalista_R_buf_transparency`, `Kalista_W_Glow2`, `Kalista_W_ViewCone`.

### Karma
- Fixed: ability indicators now League's own targeter art; 10 trail emitters now drawn; 3 ground projections now drawn.
- Left: 8 League effects the kit never plays: `Karma_BA_cas`, `Karma_E_tmp_cas`, `Karma_R_mantra_mis_01`, `Karma_W_ManaLeach_tar_01`, `Karma_W_Overload_mis_01`, `Karma_W_Overload_tar_01`, `Karma_W_SpeedWave_aoe_01`, `Karma_W_tar_05`.

### Karthus
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: 7 League effects the kit never plays: `Karthus_E_Cas`, `Karthus_E_Passive_Buff`, `Karthus_P_Defile`, `Karthus_P_DistortAvatar`, `Karthus_Q_Ring`, `Karthus_Q_Tar`, `Karthus_R_Target_Green`.

### Kassadin
- Fixed: ability indicators now League's own targeter art.
- Left: 1 League effect the kit never plays: `Kassadin_E_Buf`.

### Katarina
- Fixed: ability indicators now League's own targeter art; 4 trail emitters now drawn.
- Left: 5 League effects the kit never plays: `Katarina_E_Trail_mis`, `Katarina_Q_Dagger_Land_Dirt`, `Katarina_Q_Dagger_Land_Water`, `Katarina_W_mis`, `Katarina_W_mis_Trail`.

### Kayle
- Fixed: ability indicators now League's own targeter art; 7 trail emitters now drawn.
- Left: 4 League effects the kit never plays: `Kayle_BA_Tar`, `Kayle_E_hit_fx`, `Kayle_P_Enraged_Mis`, `Kayle_W_Beam`.

### Kayn
- Fixed: ability indicators now League's own targeter art; 6 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: R (target, spell KaynR).
- Left: 26 League effects the kit never plays: `Kayn_Assassin_Q1`, `Kayn_Assassin_Q2`, `Kayn_Assassin_W_cas`, `Kayn_Assassin_W_cas_weapontrail`, `Kayn_Assassin_W_hit`, `Kayn_Assassin_W_tar`, `Kayn_Primary_E_Timer`, `Kayn_Primary_P_Assassin_orb`, `Kayn_Primary_P_Slayer_orb`, `Kayn_Primary_Q1`, `Kayn_Primary_Q2`, `Kayn_Primary_R_Mark`, `Kayn_Primary_R_Tar_screenbound`, `Kayn_Primary_Slayer_P_tar`, `Kayn_Primary_W_cas`, `Kayn_Primary_W_cas_weapontrail`, `Kayn_Primary_W_hit`, `Kayn_Primary_W_tar`, `Kayn_R_marker_beam`, `Kayn_Slayer_E_Buf_Chest`, `Kayn_Slayer_R_Mark`, `Kayn_Slayer_R_Player_Only`, `Kayn_Slayer_W_cas`, `Kayn_Slayer_W_cas_weapontrail`, `Kayn_Slayer_W_hit`, `Kayn_Slayer_W_tar`.

### Kennen
- Fixed: ability indicators now League's own targeter art; 7 trail emitters now drawn.
- Left: 6 League effects the kit never plays: `Kennen_BA_Crit_mis`, `Kennen_BA_NoShuriken_01`, `Kennen_BA_mis_01`, `Kennen_P_Proc_1_Minion`, `Kennen_P_Proc_2_Minion`, `Kennen_Q_mis_shurikenHurl_01`.

### Kha'Zix
- Fixed: ability indicators now League's own targeter art; 3 trail emitters now drawn.
- Left: 10 League effects the kit never plays: `Khazix_ARCHIVE__W_Mis`, `Khazix_ARCHIVE__W_Tar`, `Khazix_P_QEvo2_Buf_Left`, `Khazix_P_QEvo2_Buf_Right`, `Khazix_P_QREvo2_Buf_Left`, `Khazix_P_QREvo2_Buf_Right`, `Khazix_P_REvo2_Buf_Left`, `Khazix_P_REvo2_Buf_Right`, `Khazix_R_Evo2_CharacterTexture`, `Khazix_R_Evo2_TextureFade`.

### Kindred
- Fixed: ability indicators now League's own targeter art; 9 trail emitters now drawn; 8 ground projections now drawn.
- Left: indicator still a flat stand-in shape: R (custom, spell KindredR).

### Kled
- Fixed: ability indicators now League's own targeter art; 3 trail emitters now drawn.
- Left: 14 League effects the kit never plays: `KledRider_BA_hit_tar_02`, `KledRider_P_speedline`, `KledRider_W_hit_tar_02`, `Kled_BA_hit_tar_02`, `Kled_E_minion_tar`, `Kled_Q_Cas`, `Kled_Q_break_spark`, `Kled_Q_rope_beam`, `Kled_R_Speedzone`, `Kled_R_Trail_ahead`, `Kled_R_Trail_behind`, `Kled_R_target_beam`, `Kled_W_4th_ready`, `Kled_W_ready`.

### Kog'Maw
- Fixed: ability indicators now League's own targeter art; 5 trail emitters now drawn.
- Left: 5 League effects the kit never plays: `KogMaw_BA_tar_crit`, `KogMaw_Base_P_foam`, `KogMaw_P_backBeam`, `KogMaw_Q_buf`, `KogMaw_R_mis`.

### LeBlanc
- Fixed: ability indicators now League's own targeter art; 34 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: Q (target), W (circle), E (line), R (target, spell LeblancR).
- Left: 2 League effects the kit never plays: `LeBlanc_E_chain_purple`, `LeBlanc_W_aoe_impact_02`.

### Lee Sin
- Fixed: ability indicators now League's own targeter art; 13 trail emitters now drawn.
- Left: 1 League effect the kit never plays: `LeeSin_Q_ResonatingStrike_Range_01`.

### Leona
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn; 1 ground projection now drawn.
- Left: 7 League effects the kit never plays: `Leona_BA_hit`, `Leona_Moon_R_Cas`, `Leona_P_tar_buf`, `Leona_P_tar_buf_champ`, `Leona_P_tar_hit`, `Leona_R_buf`, `Leona_R_hit_aoe_green`.

### Lillia
- Fixed: ability indicators now League's own targeter art; 12 trail emitters now drawn.
- Left: 3 League effects the kit never plays: `Lillia_E_Mis_Ground_Close`, `Lillia_P_Flower_Glow`, `Lillia_R_Danger_SelfOnly`.

### Lissandra
- Fixed: ability indicators now League's own targeter art; 2 ground projections now drawn.
- Left: 11 League effects the kit never plays: `Lissandra_Passive_Freeze_AOE_Tar_Minion`, `Lissandra_Passive_Green`, `Lissandra_Passive_Ready`, `Lissandra_Passive_self`, `Lissandra_Q_tar2`, `Lissandra_R_Dirt_Impact`, `Lissandra_R_Mark`, `Lissandra_R_Mark_deadwood`, `Lissandra_R_cast`, `Lissandra_R_iceblock_Lulu`, `Lissandra_R_stun_Shatter`.

### Locke
- Fixed: ability indicators now League's own targeter art; 10 trail emitters now drawn; 4 ground projections now drawn.
- Left: 6 League effects the kit never plays: `Locke_Q_Missed_Terrain`, `Locke_Q_NailStack_1`, `Locke_Q_NailStack_2`, `Locke_Q_NailStack_3`, `Locke_R_Pickup`, `Locke_R_Pickup_Totem_trail`.

### Lucian
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn; 1 ground projection now drawn.
- Left: 4 League effects the kit never plays: `Lucian_P_Attribution_mis`, `Lucian_P_missile_fx`, `Lucian_R_Tar_Champ`, `Lucian_W_Buf`.

### Lulu
- Fixed: ability indicators now League's own targeter art; 17 trail emitters now drawn.
- Left: 6 League effects the kit never plays: `Lulu_BA_cas`, `Lulu_BA_cas_01`, `Lulu_P_Faerie_Flash_01`, `Lulu_R_Tar_Hit`, `Lulu_R_cas`, `Lulu_W_cas_buf_hand`.

### Lux
- Fixed: ability indicators now League's own targeter art; 7 trail emitters now drawn.
- Left: nothing found.

### Malphite
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: 11 League effects the kit never plays: `Malphite_E_tar_buf_hands`, `Malphite_R_Odyssey_Wall_decal_01`, `Malphite_R_Odyssey_Wall_rock_01`, `Malphite_W_Cleave`, `Malphite_W_buf_Enrage_01`, `Malphite_W_buf_Enrage_glow_01`, `Malphite_W_buf_Enrage_glow_02`, `Malphite_W_buf_hands_L`, `Malphite_W_buf_hands_NextHit_L`, `Malphite_W_buf_hands_NextHit_R`, `Malphite_W_buf_hands_R`.

### Malzahar
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn.
- Left: 7 League effects the kit never plays: `Malzahar_P_Shield_Flicker`, `Malzahar_P_Shield_Winddown`, `Malzahar_P_Shield_Windup`, `Malzahar_P_Shield_Windup_Break`, `Malzahar_W_Portal_End`, `Malzahar_W_Portal_Instant`, `Malzahar_W_aoe_green`.

### Maokai
- Fixed: ability indicators now League's own targeter art; 3 trail emitters now drawn.
- Left: 11 League effects the kit never plays: `Maokai_E_Big_Explo`, `Maokai_E_Brush_Tiny_mis`, `Maokai_E_Brush_mis`, `Maokai_E_Landing_Brush`, `Maokai_E_Landing_Water`, `Maokai_E_Latch_Buff1`, `Maokai_E_Latch_Buff2`, `Maokai_E_Sapling1_buff`, `Maokai_E_Sapling_GrownUp`, `Maokai_E_Small_Explo`, `Maokai_P_active_avatar`.

### Master Yi
- Fixed: ability indicators now League's own targeter art.
- Left: 9 League effects the kit never plays: `MasterYi_BA_Tar_02`, `MasterYi_E_SuperChraged_Sword1_buf`, `MasterYi_E_SuperChraged_Sword4_buf`, `MasterYi_E_SuperChraged_buf`, `MasterYi_Q_AP_Mis`, `MasterYi_Q_Hit`, `MasterYi_R_Buf_Lvl2`, `MasterYi_R_Buf_Lvl3`, `MasterYi_W_Tenacity`.

### Mel
- Fixed: ability indicators now League's own targeter art; 14 trail emitters now drawn.
- Left: 8 League effects the kit never plays: `Mel_E_radial_mis`, `Mel_E_radial_tar`, `Mel_E_slow`, `Mel_P_Overhead_State1`, `Mel_P_Overhead_State2`, `Mel_P_Stack_Critical`, `Mel_R_kill_tar_fade`, `Mel_R_kill_tar_ground`.

### Milio
- Fixed: ability indicators now League's own targeter art; 5 trail emitters now drawn; 1 ground projection now drawn.
- Left: 2 League effects the kit never plays: `Milio_Q_ManaRefund`, `Milio_R_Tar_Chest`.

### Miss Fortune
- Fixed: ability indicators now League's own targeter art; 10 trail emitters now drawn.
- Left: 5 League effects the kit never plays: `MissFortune_E_Hit_Water`, `MissFortune_E_Unit_Tar_Large`, `MissFortune_P_Buff`, `MissFortune_P_Refresh`, `MissFortune_Q_Mis_Dud_Dust`.

### Mordekaiser
- Fixed: ability indicators now League's own targeter art; 7 trail emitters now drawn.
- Left: 23 League effects the kit never plays: `Mordekaiser_BA_tar_L2R`, `Mordekaiser_BA_tar_R2L`, `Mordekaiser_E_HandMissile`, `Mordekaiser_E_Spirit`, `Mordekaiser_E_aoe_Splash`, `Mordekaiser_E_mis`, `Mordekaiser_Q_Impact_Dust`, `Mordekaiser_Q_Impact_Dust_Glow`, `Mordekaiser_Q_Impact_Mega`, `Mordekaiser_Q_tar_Q1`, `Mordekaiser_R_Morde_Specter`, `Mordekaiser_R_Morde_Specter_ChestGlow`, `Mordekaiser_R_SoulTeather`, `Mordekaiser_R_Spirit`, `Mordekaiser_R_Spirit_HeartBeat`, `Mordekaiser_R_Spirit_Morde`, `Mordekaiser_R_Spirit_bright_inDreathRealm`, `Mordekaiser_R_Spirit_dark_inDreathRealm`, `Mordekaiser_R_Victim_Specter`, `Mordekaiser_R_Victim_Specter_ChestGlow`, `Mordekaiser_R_Wraith`, `Mordekaiser_R_Wraith_Impact`, `Mordekaiser_W_Shield_helmFlame`.

### Morgana
- Fixed: ability indicators now League's own targeter art; 10 trail emitters now drawn.
- Left: 16 League effects the kit never plays: `Morgana_BA_Crit`, `Morgana_BA_Mis`, `Morgana_P_Enrage_Buff`, `Morgana_Q_mis_resolve`, `Morgana_R_Beam_Break`, `Morgana_R_Beam_UnderGlow`, `Morgana_R_Ground_shadow_tar`, `Morgana_R_Initial_Mis`, `Morgana_R_beam_break_tar`, `Morgana_W_Tar_Wisp_2`, `Morgana_W_Tar_Wisp_3`, `Morgana_W_Tar_Wisp_4`, `Morgana_W_Tar_Wisp_5`, `Morgana_W_Tar_Wisp_6`, `Morgana_W_Tar_Wisp_7`, `Morgana_W_buf`.

### Naafiri
- Fixed: ability indicators now League's own targeter art; 10 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: R (target, spell NaafiriW).
- Left: 8 League effects the kit never plays: `Naafiri_P_Packmate_LowHP`, `Naafiri_Q_Cast`, `Naafiri_Q_Charge`, `Naafiri_Q_Packmate_Mis`, `Naafiri_Q_Packmate_Missile_Tar`, `Naafiri_R_Vision_Pulse_Refresh`, `Naafiri_W_Beam_Packmate`, `Naafiri_W_Dash_Packmate`.

### Nami
- Fixed: ability indicators now League's own targeter art; 41 trail emitters now drawn.
- Left: 36 League effects the kit never plays: `Nami_E_Counter1_BV2`, `Nami_E_Counter2_BV2`, `Nami_E_Counter3_BV2`, `Nami_E_Counter_01`, `Nami_E_Counter_02`, `Nami_E_buf_BV2`, `Nami_E_cas_BV2`, `Nami_E_mis`, `Nami_E_mis_BV2`, `Nami_E_tar_BV2`, `Nami_Koi_E_cas_BV2`, `Nami_Koi_Q_tar_ground_BV2`, `Nami_Koi_W_tar_BV2`, `Nami_Passive_buf_BV2`, `Nami_Q_cas_BV2`, `Nami_Q_ground_green_BV2`, `Nami_Q_mis_BV2`, `Nami_Q_pop_BV2`, `Nami_Q_tar_BV2`, `Nami_Q_tar_ground_BV2`, `Nami_R_Koi_tar_BV2`, `Nami_R_curl`, `Nami_R_curl_BV2`, `Nami_R_indicate_BV2`, `Nami_R_mis_BV2`, `Nami_R_mis_green`, `Nami_R_mis_green_BV2`, `Nami_R_splash`, `Nami_R_splash_BV2`, `Nami_R_splash_end`, `Nami_R_splash_end_BV2`, `Nami_R_tar_BV2`, `Nami_W_heal_BV2`, `Nami_W_mis_heal_BV2`, `Nami_W_tar`, `Nami_W_tar_BV2`.

### Nasus
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: 1 League effect the kit never plays: `Nasus_R_HandGlow`.

### Nautilus
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: 12 League effects the kit never plays: `Nautilus_BA_hit_01`, `Nautilus_E_Dummy_Controller_01`, `Nautilus_P_imp_01`, `Nautilus_Passive_lv1`, `Nautilus_Passive_lv11`, `Nautilus_Passive_lv16`, `Nautilus_Passive_lv6`, `Nautilus_Q_mis_tar`, `Nautilus_Q_mis_tar_self`, `Nautilus_R_sequence_impact_02`, `Nautilus_W_dmg_ind_01`, `Nautilus_W_eyeglow2`.

### Neeko
- Fixed: ability indicators now League's own targeter art; 5 trail emitters now drawn.
- Left: 14 League effects the kit never plays: `Neeko_Base_P_Channel_cas`, `Neeko_Base_P_Channel_cas_self`, `Neeko_E_Root_Crit`, `Neeko_E_Tar_Minions`, `Neeko_P_ChannelLine`, `Neeko_P_Channel_Tar`, `Neeko_P_Charm_buf`, `Neeko_Q_AoE_01`, `Neeko_Q_AoE_02`, `Neeko_Q_AoE_03`, `Neeko_Q_bounce_01`, `Neeko_Q_bounce_02`, `Neeko_R_Hit`, `Neeko_W_P_Mis_beam`.

### Nidalee
- Fixed: ability indicators now League's own targeter art; 6 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: Q (custom, spell Takedown).
- Left: 3 League effects the kit never plays: `Nidalee_P`, `Nidalee_P_Buf`, `Nidalee_Q_Cas`.

### Nilah
- Fixed: ability indicators now League's own targeter art; 7 trail emitters now drawn.
- Left: 6 League effects the kit never plays: `Nilah_E_E2_cas`, `Nilah_E_hookmis`, `Nilah_P_Mis_Small`, `Nilah_P_Ring`, `Nilah_P_buf`, `Nilah_P_cosmetic_mis`.

### Nocturne
- Fixed: ability indicators now League's own targeter art; 7 trail emitters now drawn.
- Left: 5 League effects the kit never plays: `Nocturne_BA_hit_01`, `Nocturne_BA_tar_01`, `Nocturne_P_mis_01`, `Nocturne_R_Tar_CameraBound_VFX`, `Nocturne_W_Shield_cas_02`.

### Nunu & Willump
- Fixed: ability indicators now League's own targeter art; 11 trail emitters now drawn.
- Left: 14 League effects the kit never plays: `Nunu_BA_Crit`, `Nunu_BA_Hit_Left`, `Nunu_E_stack_3`, `Nunu_E_timer_Dimmed`, `Nunu_P_Flute_Glow`, `Nunu_P_Ground_Pound`, `Nunu_P_Kayn_Primary_BA1`, `Nunu_P_Kayn_Primary_BA2`, `Nunu_Q_consume_tar`, `Nunu_W_Steering_Arrow_Left`, `Nunu_W_Steering_Arrow_Left_2`, `Nunu_W_Steering_Arrow_Left_3`, `Nunu_W_Steering_Arrow_Right_2`, `Nunu_W_Steering_Arrow_Right_3`.

### Olaf
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: 3 League effects the kit never plays: `Olaf_Pentakill_Q_Cymbal_BV2`, `Olaf_W_buf_blood`, `Olaf_W_heal`.

### Orianna
- Fixed: ability indicators now League's own targeter art; 8 trail emitters now drawn.
- Left: 4 League effects the kit never plays: `Orianna_E_cas_01`, `Orianna_Q_Ghost_Bind`, `Orianna_Q_Ghost_mis_return`, `Orianna_Q_yomu_ring_green`.

### Ornn
- Fixed: ability indicators now League's own targeter art; 4 trail emitters now drawn.
- Left: 6 League effects the kit never plays: `Ornn_BA_trail4`, `Ornn_E_destination_mark`, `Ornn_P_Complete`, `Ornn_P_Upgrade_Mis`, `Ornn_Q_tar_brush`, `Ornn_W_buf`.

### Pantheon
- Fixed: ability indicators now League's own targeter art; 18 trail emitters now drawn.
- Left: 9 League effects the kit never plays: `Pantheon_BA_2_Tar`, `Pantheon_BA_3_Tar`, `Pantheon_E_shield_hit`, `Pantheon_Q_Star_Trail`, `Pantheon_R_Damage_Mis`, `Pantheon_R_update_missile`, `Pantheon_W_Tar_1`, `Pantheon_W_Tar_2`, `Pantheon_W_Tar_3`.

### Poppy
- Fixed: ability indicators now League's own targeter art; 7 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: Q (line, spell PoppyQ).
- Left: 10 League effects the kit never plays: `Poppy_P_Stomp`, `Poppy_P_cas`, `Poppy_P_proc`, `Poppy_R_Land`, `Poppy_R_cas`, `Poppy_R_channel_weaponPivot`, `Poppy_R_mis2`, `Poppy_R_mis3`, `Poppy_W_Zone_spent`, `Poppy_W_Zone_tar`.

### Pyke
- Fixed: ability indicators now League's own targeter art; 12 trail emitters now drawn.
- Left: 16 League effects the kit never plays: `Pyke_BA_Hit2_BV2`, `Pyke_P_Buff`, `Pyke_P_Hit_Tar`, `Pyke_P_Mist_BV2`, `Pyke_Passive_EyeGlow`, `Pyke_Q5_Mis_Tar_BV2`, `Pyke_Q_ManaRefund`, `Pyke_R_Bag`, `Pyke_R_BodyGlow`, `Pyke_R_Cas`, `Pyke_R_EyeGlow`, `Pyke_R_Tar`, `Pyke_R_TarBig_BV2`, `Pyke_R_Tar_return`, `Pyke_R_Tar_small`, `Pyke_R_Trail`.

### Qiyana
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: 27 League effects the kit never plays: `Qiyana_BA_tar2`, `Qiyana_P_FirstHit_Earth`, `Qiyana_P_FirstHit_Grass`, `Qiyana_P_FirstHit_Ice`, `Qiyana_P_FirstHit_NoEle`, `Qiyana_P_timer_Earth`, `Qiyana_P_timer_Grass`, `Qiyana_P_timer_Ice`, `Qiyana_P_timer_NoEle`, `Qiyana_Q_Cas_Earth`, `Qiyana_Q_Cas_Grass`, `Qiyana_Q_Cas_Ice`, `Qiyana_Q_cas`, `Qiyana_Q_hit_Earth`, `Qiyana_Q_hit_Grass`, `Qiyana_Q_hit_Water`, `Qiyana_Q_mis_Earth`, `Qiyana_Q_mis_Grass`, `Qiyana_Q_mis_Ice`, `Qiyana_W_Gain_Earth`, `Qiyana_W_Gain_Grass`, `Qiyana_W_Gain_Ice`, `Qiyana_W_Haste_Earth`, `Qiyana_W_Haste_Grass`, `Qiyana_W_Mis_Earth`, `Qiyana_W_Mis_Grass`, `Qiyana_W_Mis_Ice`.

### Quinn
- Fixed: ability indicators now League's own targeter art; 15 trail emitters now drawn.
- Left: 10 League effects the kit never plays: `QuinnValor_BA_01`, `QuinnValor_BA_02`, `QuinnValor_E_Dash`, `Quinn_P_Buff`, `Quinn_P_buf_self`, `Quinn_R2_tar`, `Quinn_R_BirdTrail_R`, `Quinn_R_finale_cas_02`, `Quinn_W_Tar_Enhanced_Minion`, `Quinn_W_tar_Valor`.

### Rakan
- Fixed: ability indicators now League's own targeter art; 7 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: Q (line, spell RakanQ).
- Left: 5 League effects the kit never plays: `Rakan_P_wing_avatar`, `Rakan_Q_AoE`, `Rakan_R_Mark_SelfOnly`, `Rakan_R_Rush_On`, `Rakan_W_avatar_tar`.

### Rammus
- Fixed: ability indicators now League's own targeter art; 5 trail emitters now drawn; 1 ground projection now drawn.
- Left: 10 League effects the kit never plays: `Rammus_Q_hit_01`, `Rammus_Q_spikedshell_tar_01`, `Rammus_R_AOE_2`, `Rammus_R_Jump`, `Rammus_R_PB_glow`, `Rammus_R_Range_Ring`, `Rammus_R_Range_Ring_Grow`, `Rammus_R_Range_Ring_Shrink`, `Rammus_R_Tar_green`, `Rammus_W_out_01`.

### Rek'Sai
- Fixed: ability indicators now League's own targeter art; 5 ground projections now drawn.
- Left: 31 League effects the kit never plays: `RekSai_Burrowed_E_Connector`, `RekSai_Burrowed_E_Connector2`, `RekSai_Burrowed_E_Tunnel_Destroying`, `RekSai_Burrowed_E_Tunnel_Destroying2`, `RekSai_Burrowed_E_tunnel_disable`, `RekSai_Burrowed_E_tunnel_groundcrack_mis`, `RekSai_Burrowed_R_End`, `RekSai_Burrowed_W_knock_up_self`, `RekSai_Burrowed_W_tar_KnockupImmune_Rank2`, `RekSai_Burrowed_W_tar_KnockupImmune_Rank3`, `RekSai_Burrowed_W_tar_KnockupImmune_Rank4`, `RekSai_Burrowed_W_tar_KnockupImmune_Rank5`, `RekSai_E_Haste`, `RekSai_E_tunnel_trail`, `RekSai_Q_Aoe_tar`, `RekSai_Q_BA4_cas`, `RekSai_Q_main_tar`, `RekSai_Q_swipe_2nd_cas`, `RekSai_Q_swipe_cas`, `RekSai_R_Move_Trail`, `RekSai_R_Ready_Buff`, `RekSai_R_Slash`, `RekSai_R_Steroid`, `RekSai_R_Tunnel_Destroyed`, `RekSai_R_tar`, `RekSai_W_buf_TremorSense_active`, `RekSai_W_buf_TremorSense_ring`, `RekSai_W_buf_knockup_ring`, `RekSai_W_tar_TremorSense_Champion`, `RekSai_W_tar_TremorSense_Champion_wounded`, `RekSai_W_tar_TremorSense_minion`.

### Rell
- Fixed: ability indicators now League's own targeter art; 11 trail emitters now drawn.
- Left: 19 League effects the kit never plays: `Rell_BA_Tar`, `Rell_E_Beam_Snap`, `Rell_E_Pointer`, `Rell_E_Ring`, `Rell_E_Snap_Mis`, `Rell_E_Stage2`, `Rell_E_Stage3`, `Rell_E_Tether_Armed`, `Rell_E_Tether_Hit`, `Rell_E_Tether_Persist`, `Rell_E_VFX_mis`, `Rell_P_Ring`, `Rell_Q_Heal`, `Rell_Q_Tar_ShieldBreak`, `Rell_Q_VFX_Mis`, `Rell_R_Hit_Streak`, `Rell_R_tar`, `Rell_W_Dismount_Cast`, `Rell_W_Tar`.

### Renata Glasc
- Fixed: ability indicators now League's own targeter art; 18 trail emitters now drawn.
- Left: 6 League effects the kit never plays: `Renata_E_Cas_L_Canister`, `Renata_E_Cas_R_Canister`, `Renata_Q_Tether_Retract`, `Renata_W_CameraBoundVFX_Initial_Near`, `Renata_W_CameraBoundVFX_Near`, `Renata_W_CameraBoundVFX_Soft`.

### Renekton
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: 9 League effects the kit never plays: `Renekton_P_bloodslash_01`, `Renekton_Passive`, `Renekton_Passive_Right`, `Renekton_Q_Floor_AoE_big`, `Renekton_Q_Floor_AoE_rage`, `Renekton_Q_Floor_AoE_rage_big`, `Renekton_Q_Swipe_tar_01`, `Renekton_W_Overlay`, `Renekton_W_weapon_CoolOff_01`.

### Rengar
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn.
- Left: 4 League effects the kit never plays: `Rengar_R_Primary_Target_Enhanced`, `Rengar_R_Screen_Overlay_Target`, `Rengar_R_Secondary_Target`, `Rengar_W_Emp_Buf2`.

### Riven
- Fixed: ability indicators now League's own targeter art.
- Left: 16 League effects the kit never plays: `Riven_Q_01_Detonate`, `Riven_Q_01_Wpn_Trail`, `Riven_Q_01_Wpn_Trail_Ult`, `Riven_Q_02_Detonate`, `Riven_Q_02_Detonate_Ult`, `Riven_Q_02_Wpn_Trail`, `Riven_Q_02_Wpn_Trail_Ult`, `Riven_Q_03_Detonate`, `Riven_Q_03_Detonate_Ult`, `Riven_Q_03_Trail`, `Riven_Q_03_Wpn_Trail`, `Riven_Q_03_Wpn_Trail_Ult`, `Riven_Q_tar_04`, `Riven_R_Avatar`, `exile_W_weapon_cas_BV2`, `exile_ult_mis_tar_minion_BV2`.

### Rumble
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: 3 League effects the kit never plays: `Rumble_P_buf_light_02`, `Rumble_R_mis_SmokeTrail`, `rumble_ult_placeholder_01_BV2`.

### Ryze
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: Q (line, spell RyzeQWrapper).
- Left: 6 League effects the kit never plays: `Ryze_P_Shield`, `Ryze_Q_ManaLeach_chrg_01`, `Ryze_R_Buf_Avatar`, `Ryze_R_Character_Finder`, `Ryze_R_RuneGlows`, `Ryze_R_arrow_green`.

### Samira
- Fixed: ability indicators now League's own targeter art; 6 trail emitters now drawn.
- Left: 15 League effects the kit never plays: `Samira_BA_Melee_two_Tar`, `Samira_E_Air_Trail`, `Samira_E_R_Dash_Trail`, `Samira_E__Q_Buffer_Target`, `Samira_P_Juggle_Mis`, `Samira_P_Melee_Juggle_Tar`, `Samira_Passive_Juggle_Knockup`, `Samira_Passive_Juggle_Melee`, `Samira_Passive_Ranged_Juggle_Tar`, `Samira_Passive_timer`, `Samira_R_CameraBoundVFX_Howling_Abyss`, `Samira_R_CameraBoundVFX_Near`, `Samira_W_Missile_Block_Beam`, `Samira_W_Ult_block`, `Samira_W_mis`.

### Sejuani
- Fixed: ability indicators now League's own targeter art; 7 trail emitters now drawn.
- Left: 12 League effects the kit never plays: `Sejuani_E_Passive_Mis`, `Sejuani_E_Ring`, `Sejuani_E_stack_1`, `Sejuani_E_stack_2`, `Sejuani_E_stack_3`, `Sejuani_P_Activated_lvl2`, `Sejuani_P_Activated_lvl3`, `Sejuani_Temp_E_timer_1`, `Sejuani_Temp_E_timer_2`, `Sejuani_Temp_E_timer_3`, `Sejuani_Temp_W2_tar_minion`, `Sejuani_Temp_W_tar_minion`.

### Senna
- Fixed: ability indicators now League's own targeter art; 41 trail emitters now drawn.
- Left: 19 League effects the kit never plays: `Senna_E_CameraVFX`, `Senna_E_Senna_Soul`, `Senna_E_ShadowPerson`, `Senna_E_ShadowPerson_Arm_01`, `Senna_E_ShadowPerson_Arm_02`, `Senna_E_ShadowPerson_Arm_03`, `Senna_E_ShadowPerson_Arm_04`, `Senna_E_ShadowPerson_Scratch_01`, `Senna_E_ShadowPerson_trail`, `Senna_E_cas_reEnter`, `Senna_E_mistArea_Attacking`, `Senna_E_mistArea_Pop`, `Senna_E_mist_buffedAllyPOV`, `Senna_E_shadowPerson_dispel`, `Senna_P_Soul_Land`, `Senna_P_purifiedSoul_avatar`, `Senna_Q_hitFlash_Avatar`, `Senna_Q_hitFlash_heal_Avatar`, `Senna_W_hit_impact`.

### Seraphine
- Fixed: ability indicators now League's own targeter art; 10 trail emitters now drawn.
- Left: 16 League effects the kit never plays: `Seraphine_E_Passive_Root_Mark`, `Seraphine_E_Passive_Root_Mark_Activate`, `Seraphine_E_Passive_Stun_Mark`, `Seraphine_E_Tar_2`, `Seraphine_P_Echo_Buf`, `Seraphine_P_Echo_Buf_Armed_Stage`, `Seraphine_P_Harmony_Mis`, `Seraphine_P_Harmony_ToAllyMis`, `Seraphine_Q_AOE_Target_Fill`, `Seraphine_Q_Tar_Crit`, `Seraphine_Q_Tar_Minion_Crit`, `Seraphine_R_Tar_Friendly`, `Seraphine_W_Buf_02`, `Seraphine_W_Heal_AoE`, `Seraphine_W_Mis`, `Seraphine_W_Passive_InRange`.

### Sett
- Fixed: ability indicators now League's own targeter art; 11 trail emitters now drawn.
- Left: 3 League effects the kit never plays: `Sett_E_tar_avatar`, `Sett_R_Mis`, `Sett_W_Max_AoE_Mis_Head`.

### Shaco
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: R (custom, spell HallucinateFull).
- Left: 11 League effects the kit never plays: `Shaco_E_buf`, `Shaco_P_Backstab_Timer_buf`, `Shaco_Q_Attack_buf`, `Shaco_Q_tar_Backstab`, `Shaco_R_Ring_Range`, `Shaco_R_Timer`, `Shaco_R_box_beam`, `Shaco_R_box_beam_reveal`, `Shaco_R_mis`, `Shaco_W_Placement_mis`, `Shaco_W_Reveal_buf`.

### Shen
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn.
- Left: indicator still a flat stand-in shape: E (custom, spell ShenE).
- Left: 25 League effects the kit never plays: `Shen_P_Shield_block`, `Shen_P_Shield_deactivate`, `Shen_P_beam`, `Shen_P_hit`, `Shen_P_regen`, `Shen_P_sword`, `Shen_P_sword_hilt`, `Shen_P_sword_hilt_ground`, `Shen_Q_Slow_Dome`, `Shen_Q_Slow_Dome_Grey`, `Shen_Q_activate_sword`, `Shen_Q_mis_trail`, `Shen_Q_mis_trail_Strong`, `Shen_Q_ready_Strong_body`, `Shen_Q_ready_Strong_hand`, `Shen_Q_ready_Strong_outro`, `Shen_Q_ready_Weak_body`, `Shen_Q_ready_Weak_outro`, `Shen_R_tar_IncomingGround`, `Shen_W_BufPreCast_missile`, `Shen_W_Buf_missile`, `Shen_W_Delay_Activate`, `Shen_W_OrbPop`, `Shen_W_OrbPop_Small`, `Shen_W_buf_tar`.

### Shyvana
- Fixed: ability indicators now League's own targeter art; 17 trail emitters now drawn; 1 ground projection now drawn.
- Left: 1 League effect the kit never plays: `ShyvanaDragon_Base_E_AoE`.

### Singed
- Fixed: ability indicators now League's own targeter art; 5 trail emitters now drawn.
- Left: 4 League effects the kit never plays: `Singed_R_mesh`, `Singed_R_trail`, `Singed_W_Root_01`, `Singed_W_RunePrison_tar_01`.

### Sion
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn.
- Left: 14 League effects the kit never plays: `Sion_BA_Tar2`, `Sion_BA_Tar3`, `Sion_BA_Tower1`, `Sion_E_Buf`, `Sion_E_Buf_champ`, `Sion_Passive_Hand`, `Sion_Q3_tar`, `Sion_Q_Cas1_weapon`, `Sion_Q_Cas2_weapon`, `Sion_Q_Cas3`, `Sion_Q_Hit3`, `Sion_Q_mis_01`, `Sion_R_Pulverize_cas_01`, `Sion_W_Precas`.

### Sivir
- Fixed: ability indicators now League's own targeter art; 7 trail emitters now drawn.
- Left: 7 League effects the kit never plays: `Sivir_BA_Tar`, `Sivir_E_Barrier`, `Sivir_E_manaback`, `Sivir_E_manaback_BV2`, `Sivir_Q_tar_bloodless`, `Sivir_R_alliesbuf`, `Sivir_R_mis`.

### Skarner
- Fixed: ability indicators now League's own targeter art.
- Left: indicator still a flat stand-in shape: W (custom, spell SkarnerW).
- Left: 15 League effects the kit never plays: `Skarner_BA_tar_02`, `Skarner_BA_tar_03`, `Skarner_BA_tar_crit_02`, `Skarner_BA_tar_crit_03`, `Skarner_E_Traintrackend`, `Skarner_E_Wall_Exit`, `Skarner_Passive_attach`, `Skarner_Q_Dirt_Particles`, `Skarner_Q_State_ClawLeft`, `Skarner_Q_State_ClawRight`, `Skarner_Q_mis_resolve_update`, `Skarner_R_AoE_Impale_Line`, `Skarner_R_cas_02`, `Skarner_R_cas_04`, `Skarner_W_Shield_Dissipate`.

### Smolder
- Fixed: ability indicators now League's own targeter art; 23 trail emitters now drawn; 6 ground projections now drawn.
- Left: 2 League effects the kit never plays: `Smolder_BA_mis_crit`, `Smolder_Q_AoE_Lvl3_Small`.

### Sona
- Fixed: ability indicators now League's own targeter art; 12 trail emitters now drawn.
- Left: 21 League effects the kit never plays: `Sona_E_PCReady_CoreRings`, `Sona_E_PowerChord_Mis`, `Sona_E_Tar_Buf`, `Sona_E_Zone`, `Sona_E_Zone_Self`, `Sona_P_Accelerando_Mis`, `Sona_P_Accelerando_Mis2`, `Sona_P_Accelerando_Mis3`, `Sona_Q_PCReady_CoreRings`, `Sona_Q_PowerChord_Mis`, `Sona_Q_Tar_Buf`, `Sona_Q_Trail`, `Sona_Q_Zone`, `Sona_Q_Zone_Self`, `Sona_R_buf`, `Sona_W_Mis`, `Sona_W_PCReady_CoreRings`, `Sona_W_PowerChord_Mis`, `Sona_W_Tar_Buf`, `Sona_W_Zone`, `Sona_W_Zone_Self`.

### Soraka
- Fixed: ability indicators now League's own targeter art; 11 trail emitters now drawn.
- Left: 6 League effects the kit never plays: `Soraka_Cleric_BA_tar`, `Soraka_E_Beam`, `Soraka_W_Mis`, `Soraka_passive_cross`, `Soraka_passive_indicatior`, `Soraka_passive_speed`.

### Swain
- Fixed: ability indicators now League's own targeter art; 5 trail emitters now drawn.
- Left: 21 League effects the kit never plays: `Swain_E_LeBlanc_RQ_tar`, `Swain_E_turning_mis`, `Swain_P_Arm_FullStack`, `Swain_P_Arm_NoStack`, `Swain_P_Bird_Environment_Fly_Out`, `Swain_P_Bird_Environment_Shadow`, `Swain_P_EyeGlow`, `Swain_P_tar`, `Swain_Q_Lightning_overlay`, `Swain_Q_Mana_Regen`, `Swain_Q_Missile`, `Swain_R_Demon_Bird`, `Swain_R_DmgMis`, `Swain_R_EyeGlow`, `Swain_R_L_Arm`, `Swain_R_Left_Wing_Smoke`, `Swain_R_Power_0Percent`, `Swain_R_demonform_aura_light`, `Swain_R_demonform_electricity`, `Swain_W_Eye_Below`, `Swain_W_Nova_Mis_Mega`.

### Sylas
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn.
- Left: 14 League effects the kit never plays: `Sylas_BA_tar_R`, `Sylas_E_cas_hand`, `Sylas_E_chain_R`, `Sylas_E_chain_move_R`, `Sylas_Q_GroundAoE_R`, `Sylas_Q_POF_charge`, `Sylas_Q_Test_beam`, `Sylas_R_Beam`, `Sylas_R_Clone_Transform`, `Sylas_R_Clone_Transform_Exit`, `Sylas_R_Ult_chain_sparks`, `Sylas_R_timer`, `Sylas_W_Hand_Hit`, `Sylas_W_tar_avatar`.

### Syndra
- Fixed: ability indicators now League's own targeter art; 24 trail emitters now drawn; 1 ground projection now drawn.
- Left: 32 League effects the kit never plays: `Syndra_E_5_dialogue_01`, `Syndra_E_Cone_Max`, `Syndra_E_Lv5_mis`, `Syndra_E_Upgrade_Stun_Chain`, `Syndra_E_mis`, `Syndra_E_stun_ring`, `Syndra_E_upgrade_nova`, `Syndra_P_Sphere_Upgrade1`, `Syndra_P_Sphere_Upgrade2`, `Syndra_P_execute_mis`, `Syndra_P_passive_ready`, `Syndra_P_upgrade_celebration_ball`, `Syndra_Q_5_dialogue_01`, `Syndra_Q_Lv5_aoe_explode`, `Syndra_Q_dummy_controller_01`, `Syndra_Q_timer`, `Syndra_R_3_dialogue_01`, `Syndra_R_Lv3_mis_bounce`, `Syndra_R_Lv3_mis_spread`, `Syndra_R_mis_bounce`, `Syndra_R_mis_spread`, `Syndra_R_tar`, `Syndra_W_5_dialogue_01`, `Syndra_W_Lv5_cas`, `Syndra_W_Lv5_heldTarget_buf_01`, `Syndra_W_Lv5_heldTarget_buf_02`, `Syndra_W_Lv5_heldTarget_buf_02_large`, `Syndra_W_Lv5_tether`, `Syndra_W_heldTarget_buf_01_large`, `Syndra_W_heldTarget_buf_02`, `Syndra_W_heldTarget_buf_02_large`, `Syndra_W_range`.

### Tahm Kench
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn.
- Left: 6 League effects the kit never plays: `TahmKench_E_ShieldBreak`, `TahmKench_P_Marker01`, `TahmKench_P_Marker02`, `TahmKench_P_Marker03`, `TahmKench_R_Shield`, `TahmKench_R_ShieldBreak`.

### Taliyah
- Fixed: ability indicators now League's own targeter art.
- Left: 13 League effects the kit never plays: `Taliyah_BA_cas`, `Taliyah_BA_cas1`, `Taliyah_BA_cas2`, `Taliyah_E_Dissolve`, `Taliyah_E_Mines`, `Taliyah_P_Buf_Wall`, `Taliyah_Q_BuffGround`, `Taliyah_Q_aoe_bright`, `Taliyah_Q_aoe_river`, `Taliyah_Q_aoe_river_bright`, `Taliyah_Q_cas_aoe`, `Taliyah_Q_misBig`, `Taliyah_Q_misEZ`.

### Talon
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: 11 League effects the kit never plays: `Talon_E_Edgemesh_yellow`, `Talon_E_Edgemesh_yellow_URF`, `Talon_P_Stack_1`, `Talon_P_Stack_2`, `Talon_P_Stack_3`, `Talon_R_hold_active`, `Talon_e_EDGEMESH_unique_1`, `Talon_e_EDGEMESH_unique_2`, `Talon_e_EDGEMESH_unique_3`, `Talon_e_EDGEMESH_unique_4`, `Talon_e_EDGEMESH_unique_5`.

### Taric
- Fixed: ability indicators now League's own targeter art.
- Left: 14 League effects the kit never plays: `Taric_BA_Tar_02`, `Taric_BA_Tar_03`, `Taric_P_Tar_01`, `Taric_P_Tar_02`, `Taric_Q_AoE`, `Taric_Q_hand_01`, `Taric_Q_hand_02`, `Taric_Q_hand_03`, `Taric_Q_tar_01`, `Taric_Q_tar_02`, `Taric_Q_tar_03`, `Taric_W_Mis`, `Taric_W_directional_ring`, `Taric_W_mis_connection`.

### Teemo
- Fixed: ability indicators now League's own targeter art; 8 trail emitters now drawn; 3 ground projections now drawn.
- Left: 5 League effects the kit never plays: `Teemo_E_Tar`, `Teemo_E_mis`, `Teemo_P_cas`, `Teemo_R_Mushroom_Killed`, `Teemo_W_buf2`.

### Thresh
- Fixed: ability indicators now League's own targeter art; 11 trail emitters now drawn; 1 ground projection now drawn.
- Left: 7 League effects the kit never plays: `Thresh_Q_Dummy_controller_01`, `Thresh_R_wall_barbs_green`, `Thresh_R_wall_teeth`, `Thresh_SpinningScythe_Passive`, `Thresh_W_RingLarge`, `Thresh_W_Souls_Trail`, `Thresh_W_break_01`.

### Tristana
- Fixed: ability indicators now League's own targeter art; 6 trail emitters now drawn.
- Left: 8 League effects the kit never plays: `Tristana_BA_mis2`, `Tristana_BA_tar_2`, `Tristana_BA_tar_E`, `Tristana_E_explosion_tar_turret`, `Tristana_W_Lng_cas`, `Tristana_W_Mid_cas`, `Tristana_W_Shrt_cas`, `Tristana_W_land_hit_e`.

### Trundle
- Fixed: ability indicators now League's own targeter art; 15 trail emitters now drawn.
- Left: 4 League effects the kit never plays: `Trundle_E_green`, `Trundle_Q_Bite_Bloodless`, `Trundle_Q_amped`, `Trundle_R_self_buf_02`.

### Tryndamere
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: 6 League effects the kit never plays: `Tryndamere_E_Slash_01`, `Tryndamere_P_Flame_02`, `Tryndamere_P_Flame_03`, `Tryndamere_R_glowSpine_01`, `Tryndamere_R_glow_01`, `Tryndamere_W_Buf_Chicken_01`.

### Twisted Fate
- Fixed: ability indicators now League's own targeter art; 7 trail emitters now drawn.
- Left: 3 League effects the kit never plays: `TwistedFate_Q_RS_mis_01`, `TwistedFate_Q_SF_tar_01`, `TwistedFate_W_Select_Sparks`.

### Twitch
- Fixed: ability indicators now League's own targeter art; 3 trail emitters now drawn.
- Left: 12 League effects the kit never plays: `Twitch_P_Minion`, `Twitch_P_Smoke`, `Twitch_P_Stack_01`, `Twitch_P_Stack_02`, `Twitch_P_Stack_03`, `Twitch_P_Stack_04`, `Twitch_P_Stack_05`, `Twitch_P_Stack_06`, `Twitch_Q_Camouflage_Ring_Decay`, `Twitch_Q_Haste`, `Twitch_R_Weapon_Glow_L`, `Twitch_R_Weapon_Glow_R`.

### Udyr
- Fixed: ability indicators now League's own targeter art; 21 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: Q (?), W (?), E (?), R (?).
- Left: 12 League effects the kit never plays: `Udyr_BA_Tar_E`, `Udyr_BA_Tar_Q`, `Udyr_BA_Tar_R`, `Udyr_BA_Tar_W`, `Udyr_Passive_Attack_Ready_Cast01`, `Udyr_Passive_Attack_Ready_Cast02`, `Udyr_Passive_Attack_Ready_Cast03`, `Udyr_Passive_Attack_Ready_Cast04`, `Udyr_Passive_Awaken_Cast01`, `Udyr_Passive_Awaken_Cast02`, `Udyr_Passive_Awaken_Cast03`, `Udyr_Passive_Awaken_Cast04`.

### Urgot
- Fixed: ability indicators now League's own targeter art; 10 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: E (line, spell UrgotE).
- Left: 14 League effects the kit never plays: `Urgot_P_ground`, `Urgot_Passive_Activating_Glow`, `Urgot_Passive_Activating_Glow_Flipped`, `Urgot_Passive_Ready_Glow`, `Urgot_Passive_Ready_Glow2`, `Urgot_Passive_Ready_Glow2_Flipped`, `Urgot_Passive_Ready_Glow_Flipped`, `Urgot_Q_Tar_Small`, `Urgot_R_CameraBound`, `Urgot_R_Crush_02`, `Urgot_R_Crush_03`, `Urgot_R_Showoff`, `Urgot_R_Timer`, `Urgot_W_Marker_Inhib`.

### Varus
- Fixed: ability indicators now League's own targeter art; 12 trail emitters now drawn; 1 ground projection now drawn.
- Left: 14 League effects the kit never plays: `Varus_BA_W_Mis`, `Varus_E_ID_Green`, `Varus_E_Mis_Long`, `Varus_P_bow_glow_big`, `Varus_P_bow_glow_med`, `Varus_P_bow_glow_small`, `Varus_P_mis_DFG_01`, `Varus_Q_Hit_Minion`, `Varus_W_Detonate1`, `Varus_W_Detonate2`, `Varus_W_Detonate3`, `Varus_W_QWhileCharging`, `Varus_W_SpellTrailForE`, `Varus_W_SpellTrailForQ`.

### Vayne
- Fixed: ability indicators now League's own targeter art.
- Left: 1 League effect the kit never plays: `Vayne_BA_Crit_Mis`.

### Veigar
- Fixed: ability indicators now League's own targeter art; 8 trail emitters now drawn; 2 ground projections now drawn.
- Left: 2 League effects the kit never plays: `Veigar_R_mis_blank`, `Veigar_W_cas_green`.

### Vel'Koz
- Fixed: ability indicators now League's own targeter art; 9 trail emitters now drawn; 2 ground projections now drawn.
- Left: 13 League effects the kit never plays: `Velkoz_Base_R_beam_Large_Backup`, `Velkoz_E_AOE_green`, `Velkoz_P_Research1b`, `Velkoz_P_Research2b`, `Velkoz_P_ResearchLoop`, `Velkoz_P_ResearchedComplete`, `Velkoz_P_ResearchedFull_Minion`, `Velkoz_Q_SplitImplosion`, `Velkoz_Q_mis_blue`, `Velkoz_Q_mis_purple`, `Velkoz_R_Lensbeam`, `Velkoz_R_Sparkeys_Trail`, `Velkoz_W_Telegraph_Green`.

### Vex
- Fixed: ability indicators now League's own targeter art; 19 trail emitters now drawn.
- Left: 3 League effects the kit never plays: `Vex_P_DashProc_Beam`, `Vex_Q_Mis_Fear`, `Vex_R_Target_Direction`.

### Vi
- Fixed: ability indicators now League's own targeter art; 3 trail emitters now drawn; 1 ground projection now drawn.
- Left: 16 League effects the kit never plays: `Vi_BA_EyeGlow_L`, `Vi_BA_EyeGlow_R`, `Vi_BA_Swipe_01`, `Vi_BA_Swipe_02`, `Vi_BA_Swipe_03`, `Vi_BA_Swipe_04`, `Vi_E_AttackSpeed_Knuckles`, `Vi_Passive_BackPack`, `Vi_Passive_Buff`, `Vi_Passive_Hand_L`, `Vi_Passive_Hand_R`, `Vi_Q_MissileShield`, `Vi_R_ChargedRun_impact`, `Vi_R_Dash_tar`, `Vi_R_Laser_Target`, `Vi_R_Pillar`.

### Viego
- Fixed: ability indicators now League's own targeter art; 15 trail emitters now drawn.
- Left: 18 League effects the kit never plays: `Viego_BA_Crit_Tar_01`, `Viego_BA_Crit_Tar_02`, `Viego_BA_Tar_02`, `Viego_BA_Tar_03`, `Viego_E_Cast_Mist_Half`, `Viego_E_Cast_Wave`, `Viego_E_Mis_End`, `Viego_E_Wall_Missile`, `Viego_E_Wall_Missile_L`, `Viego_E_Wall_Missile_R`, `Viego_E_Wall_Trail_End`, `Viego_E_Wall_Trail_L`, `Viego_E_Wall_Trail_R`, `Viego_P_SpiritShader`, `Viego_P_SpiritShader_inWorld`, `Viego_R_Camouflage_Ring`, `Viego_R_Wither`, `Viego_W_Miss`.

### Viktor
- Fixed: ability indicators now League's own targeter art; 14 trail emitters now drawn.
- Left: 4 League effects the kit never plays: `Viktor_E_Aug_Mis`, `Viktor_Q_Aug_Attack_cas`, `Viktor_Q_Shield_Dissipate`, `Viktor_R_AOE_Friendly`.

### Vladimir
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn; 1 ground projection now drawn.
- Left: indicator still a flat stand-in shape: Q (target, spell VladimirQ).
- Left: 5 League effects the kit never plays: `Vladimir_E_Hit`, `Vladimir_E_Missile_Temp`, `Vladimir_Q_heal_mis`, `Vladimir_Q_tar_boneless`, `Vladimir_R_heal_mis`.

### Volibear
- Fixed: ability indicators now League's own targeter art.
- Left: 24 League effects the kit never plays: `Volibear_E_wiggleSpark_01`, `Volibear_Passive_maxStacks_L_SpikeA`, `Volibear_Passive_maxStacks_L_SpikeB`, `Volibear_Passive_maxStacks_L_SpikeC`, `Volibear_Passive_maxStacks_R_SpikeA`, `Volibear_Passive_maxStacks_R_SpikeB`, `Volibear_Passive_maxStacks_R_SpikeC`, `Volibear_Passive_midStacks_L_SpikeA`, `Volibear_Passive_midStacks_L_SpikeB`, `Volibear_Passive_midStacks_L_SpikeC`, `Volibear_Passive_midStacks_R_SpikeA`, `Volibear_Passive_midStacks_R_SpikeB`, `Volibear_Passive_midStacks_R_SpikeC`, `Volibear_Passive_zeroStacks_L_SpikeA`, `Volibear_Passive_zeroStacks_L_SpikeB`, `Volibear_Passive_zeroStacks_L_SpikeC`, `Volibear_Passive_zeroStacks_R_SpikeA`, `Volibear_Passive_zeroStacks_R_SpikeB`, `Volibear_Passive_zeroStacks_R_SpikeC`, `Volibear_R_disabledTower_A`, `Volibear_R_towerHitCrack_01`, `Volibear_R_towerHit_01`, `Volibear_W_Marked_Scratch`, `Volibear_W_floatyRunes`.

### Warwick
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn.
- Left: 23 League effects the kit never plays: `Warwick_E_BlockHit`, `Warwick_Q_OutOfRange`, `Warwick_Q_OutOfRange_Fade`, `Warwick_R_Range_Ring`, `Warwick_R_Range_Ring_Grow`, `Warwick_R_Range_Ring_Shrink`, `Warwick_R_slashDark`, `Warwick_R_slashDarkLines`, `Warwick_R_tar1`, `Warwick_R_tar2`, `Warwick_R_tar3`, `Warwick_W_CameraBoundVFX_Direction`, `Warwick_W_CameraBoundVFX_Far`, `Warwick_W_CameraBoundVFX_Initial_Far`, `Warwick_W_CameraBoundVFX_Initial_Near`, `Warwick_W_CameraBoundVFX_Near`, `Warwick_W_EyeGlow_L`, `Warwick_W_EyeGlow_R`, `Warwick_W_ScentTrail`, `Warwick_W_ScentTrail_Self`, `Warwick_W_ScentTrail_Self_Path`, `Warwick_W_Tar`, `Warwick_W_tar_overhead_jungle`.

### Wukong
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: 5 League effects the kit never plays: `MonkeyKing_BA_tar_01`, `MonkeyKing_Q_Buf_B`, `MonkeyKing_R_Cas_glow_01`, `MonkeyKing_R_tar_dir_01`, `MonkeyKing_W_Tar_Decoy_01`.

### Xayah
- Fixed: ability indicators now League's own targeter art; 18 trail emitters now drawn.
- Left: 6 League effects the kit never plays: `Xayah_BA_Crit_Mis`, `Xayah_E_Tar_1`, `Xayah_Passive_Dagger_Ready`, `Xayah_W_Tar`, `Xayah_W_Transfer_Mis`, `Xayah_W_mis_cas`.

### Xerath
- Fixed: ability indicators now League's own targeter art.
- Q beam "clipped at the end": the beam already runs the full charged range (it uses the same length as the hit check). What the bins show: Xerath_Base_Q_beam's layers are teardrop textures tiled every 700 / 500 / 1100 / 1400 units along the beam, so at most ranges the far end lands partway through a tile and fades or cuts there, and its crackle layer (below) is missing. At 1500 range the beam is 300 px long, longer than a normal room is tall, so a shot fired downward also runs under the HUD. **Fixed 2026-12-24:** the cut was the beam texture layout (see "Beams were textured the wrong way round" above); the teardrop now tapers to a point.
- Left: Q's lightning crackle (BeamBlast, a camera segment beam) isn't drawn: the renderer has no segment-beam primitive yet.
- Left: 1 League effect the kit never plays: `Xerath_R_DarkIron_MagmaDrip`.

### Xin Zhao
- Fixed: ability indicators now League's own targeter art.
- Left: 65 League effects the kit never plays: `XinZhao_Q_ChainAttk_cas_01`, `XinZhao_Q_Swipe_01_Tar`, `XinZhao_Q_Swipe_02_Tar`, `XinZhao_Q_Swipe_03_Tar`, `XinZhao_Q_Tar`, `XinZhao_Q_trail`, `XinZhao_R_Cas_01`, `XinZhao_R_Cas_02`, `XinZhao_R_Cas_03`, `XinZhao_R_Cas_04`, `XinZhao_R_Immunity`, `XinZhao_R_InnerRing_Cas`, `XinZhao_R_ParryParent`, `XinZhao_R_ParryParent_self`, `XinZhao_R_Pose1`, `XinZhao_R_Pose2`, `XinZhao_R_Pose3`, `XinZhao_R_Shield`, `XinZhao_R_aura`, `XinZhao_Rework_BA_Crit_Tar`, `XinZhao_Rework_BA_Tar`, `XinZhao_Rework_E_AOE_Swirl_Tar`, `XinZhao_Rework_E_Cas`, `XinZhao_Rework_E_Primary_Target`, `XinZhao_Rework_Q_Cas`, `XinZhao_Rework_Q_Tar`, `XinZhao_Rework_R_Cas_01`, `XinZhao_Rework_R_Cas_02`, `XinZhao_Rework_R_Cas_03`, `XinZhao_Rework_R_Cas_04`, `XinZhao_Rework_R_CrecentShape_Cas`, `XinZhao_Rework_R_InnerRing_Cas`, `XinZhao_Rework_R_Shield`, `XinZhao_Rework_R_Tar`, `XinZhao_Rework_W_BackHandGlow_Cas`, `XinZhao_Rework_W_Beam`, `XinZhao_Rework_W_Big_Beam`, `XinZhao_Rework_W_BodySwirl_Cas`, `XinZhao_Rework_W_HandGlow_Cas`, `XinZhao_Rework_W_Heal_Passive`, `XinZhao_Rework_W_Passive`, `XinZhao_Rework_W_SpearTipGlow`, `XinZhao_Rework_W_WeaponGlow_Cas`, `XinZhao_W_BackHandGlow_Cas`, `XinZhao_W_Beam`, `XinZhao_W_BodySwirl_Cas`, `XinZhao_W_Buf_Circle`, `XinZhao_W_Global_SS_Ghost`, `XinZhao_W_HandGlow_Cas`, `XinZhao_W_Heal_Passive`, `XinZhao_W_InvulnShield`, `XinZhao_W_MSBuff`, `XinZhao_W_Mark_pop`, `XinZhao_W_Passive`, `XinZhao_W_Shield`, `XinZhao_W_SpearTipGlow`, `XinZhao_W_Spin_Tar`, `XinZhao_W_ThrustImpact`, `XinZhao_W_ThrustImpact1`, `XinZhao_W_ThrustImpact2`, `XinZhao_W_WMissile_2`, `XinZhao_W_WeaponGlow_Cas`, `XinZhao_W_tar_BS_01`, `XinZhao_e_Shield`, `XinZhao_r__ImmunityXin`.

### Yasuo
- Fixed: ability indicators now League's own targeter art.
- Left: 27 League effects the kit never plays: `Yasuo_BA_Crit_hit_02`, `Yasuo_BA_Crit_hit_03`, `Yasuo_BA_hit_tar_02`, `Yasuo_BA_hit_tar_03`, `Yasuo_BA_hit_tar_04`, `Yasuo_E_timer1`, `Yasuo_E_timer2`, `Yasuo_E_timer3`, `Yasuo_E_timer4`, `Yasuo_E_timer5`, `Yasuo_NightmareBot_E_timer1`, `Yasuo_NightmareBot_E_timer2`, `Yasuo_NightmareBot_E_timer3`, `Yasuo_NightmareBot_E_timer4`, `Yasuo_NightmareBot_E_timer5`, `Yasuo_Q_Odyssey_Growing_wind_mis`, `Yasuo_Q_Odyssey_Wandering_Growing_wind_mis`, `Yasuo_Q_Odyssey_Wandering_wind_mis`, `Yasuo_R_CloneVFX`, `Yasuo_R_cantcast_beam`, `Yasuo_R_tar_imp_01`, `Yasuo_R_tar_marker_02`, `Yasuo_W_windwall1`, `Yasuo_W_windwall2`, `Yasuo_W_windwall3`, `Yasuo_W_windwall4`, `Yasuo_W_windwall5`.

### Yone
- Fixed: ability indicators now League's own targeter art; 7 trail emitters now drawn.
- Left: 13 League effects the kit never plays: `Yone_E_Dash_Head`, `Yone_E_Demon_Head`, `Yone_E_Demon_Trails`, `Yone_E_Invulnerable_Buf`, `Yone_E_Mark_End`, `Yone_E_Tar`, `Yone_E_Timer`, `Yone_Q3_Charging_Ring`, `Yone_R_Cas_Dust`, `Yone_R_Tar_Residual`, `Yone_W_Cas`, `Yone_W_Shield_Destroy`, `Yone_W_Tell`.

### Yorick
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: 16 League effects the kit never plays: `Yorick_E_Alert`, `Yorick_E_speed_buf`, `Yorick_P_marker_stop`, `Yorick_R_Music`, `Yorick_R_Music_Off`, `Yorick_W_Damage`, `Yorick_W_Health_Lvl1_1`, `Yorick_W_Health_Lvl1_2`, `Yorick_W_Health_Lvl2_1`, `Yorick_W_Health_Lvl2_2`, `Yorick_W_Health_Lvl2_3`, `Yorick_W_Health_Lvl3_1`, `Yorick_W_Health_Lvl3_2`, `Yorick_W_Health_Lvl3_3`, `Yorick_W_Health_Lvl3_4`, `Yorick_W_WallThrough`.

### Yunara
- Fixed: ability indicators now League's own targeter art; 9 trail emitters now drawn; 2 ground projections now drawn.
- Left: indicator still a flat stand-in shape: E (custom, spell YunaraE).
- Left: 6 League effects the kit never plays: `Yunara_P_BA_Crit_missile`, `Yunara_Q_AA_Crit_Missile`, `Yunara_Q_AA_Crit_Windup`, `Yunara_Q_AA_Windup`, `Yunara_Z_Hurricane_Q_Attack_Crit_Missile`, `Yunara_Z_Hurricane_Q_Attack_Missile`.

### Yuumi
- Fixed: ability indicators now League's own targeter art; 11 trail emitters now drawn.
- Left: indicator still a flat stand-in shape: E (custom, spell YuumiE).
- Left: 24 League effects the kit never plays: `Yuumi_BA_cas_crit`, `Yuumi_E_mis`, `Yuumi_P_AttachDistanceRing`, `Yuumi_P_Beam_FromTarget`, `Yuumi_P_BestFriend_Mark`, `Yuumi_P_BestFriend_Mark_Medium`, `Yuumi_P_BestFriend_Mark_Weak`, `Yuumi_P_BestFriend_Passive`, `Yuumi_P_Cas_Shield`, `Yuumi_P_Range`, `Yuumi_P_Shield`, `Yuumi_P_beam`, `Yuumi_Q_AS_VisualMis`, `Yuumi_R_Gnar_Counter1`, `Yuumi_R_Gnar_Counter2`, `Yuumi_R_Gnar_counter_pop`, `Yuumi_R_Page_1`, `Yuumi_R_Page_2`, `Yuumi_R_Page_3`, `Yuumi_R_Page_4`, `Yuumi_R_Page_5`, `Yuumi_R_Page_6`, `Yuumi_R_Page_7`, `Yuumi_R_beam_line`.

### Zaahen
- Fixed: ability indicators now League's own targeter art; 11 trail emitters now drawn.
- Left: 14 League effects the kit never plays: `Zaahen_BA_Tar2`, `Zaahen_BA_Tar3`, `Zaahen_E_AoE_Slow`, `Zaahen_P_WillRevive_Screenbound`, `Zaahen_P_WillRevive_ShoulderL`, `Zaahen_P_WillRevive_ShoulderR`, `Zaahen_P_buf`, `Zaahen_Q_1_Trail`, `Zaahen_R_AngelPose_EyeGlint`, `Zaahen_R_BuffActivate_Glow`, `Zaahen_R_DR`, `Zaahen_R_buf`, `Zaahen_W_Pull`, `Zaahen_W_Pull_Flourish_Hand`.

### Zac
- Fixed: ability indicators now League's own targeter art; 3 ground projections now drawn.
- Left: 13 League effects the kit never plays: `Zac_E_Moving`, `Zac_E_Tar_green`, `Zac_P_Chunk_OT`, `Zac_P_Chunk_SelfHighlight`, `Zac_Q_Beam_Target2`, `Zac_R_FirstSlam_SKN1_BV2`, `Zac_R_PuddleToBubble`, `Zac_R_Puddle_Brush`, `Zac_R_SmallerSlam_SKN1_BV2`, `Zac_SKN1_W_Chunk_Timeout_BV2`, `Zac_SKN1_W_Chunk_Timeout_OT_BV2`, `Zac_W_Chunk_Splat_OT`, `Zac_W_tar_zaconly`.

### Zed
- Fixed: ability indicators now League's own targeter art; 2 trail emitters now drawn.
- Left: 4 League effects the kit never plays: `Zed_P_Timer_Ring_10s`, `Zed_Passive_Stage1`, `Zed_R_buf_tell`, `Zed_W_tar`.

### Zeri
- Fixed: ability indicators now League's own targeter art; 24 trail emitters now drawn.
- Left: 11 League effects the kit never plays: `Zeri_BA_UnchargedAttack_Bonus_Beam`, `Zeri_BA_UnchargedAttack_Bonus_Tar`, `Zeri_E_R_Mis_Lightning`, `Zeri_E_Vault_ElectroBoots`, `Zeri_P_Buf`, `Zeri_P_MS`, `Zeri_P_ShieldSteal`, `Zeri_P_ShieldSteal_Cas`, `Zeri_R_Back_UltState`, `Zeri_W_SecondImpact_Beam`, `Zeri_W_Wall_Tar_Vault`.

### Ziggs
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn.
- Left: 11 League effects the kit never plays: `Ziggs_BA_Fuse_Trail`, `Ziggs_E_Missile_Fuse`, `Ziggs_E_Placed_Fuse`, `Ziggs_E_aoe_green`, `Ziggs_E_mine`, `Ziggs_E_mis_groundhit`, `Ziggs_E_mis_small`, `Ziggs_P_Fuse_Trail`, `Ziggs_Q_Fuse_Trail`, `Ziggs_Q_tar`, `Ziggs_R_Fuse_Trail`.

### Zilean
- Fixed: ability indicators now League's own targeter art; 4 trail emitters now drawn.
- Left: 29 League effects the kit never plays: `Zilean_BA_physical_crit`, `Zilean_E_Beam`, `Zilean_E_Slow`, `Zilean_E_Stun`, `Zilean_P_Channel_cancel_01`, `Zilean_P_XPNeeded`, `Zilean_P_XPNeededFaded`, `Zilean_P_XPRing`, `Zilean_P_XPRingFaded`, `Zilean_P_XPRingFull`, `Zilean_P_XPRingFullFaded`, `Zilean_P_XPRingFullNoFade`, `Zilean_P_beam_origin`, `Zilean_P_channel`, `Zilean_P_handglow`, `Zilean_P_recourse`, `Zilean_P_self`, `Zilean_P_tar`, `Zilean_Q_Attach`, `Zilean_Q_Rewind_01`, `Zilean_Q_TimeBombExplo`, `Zilean_Q_TimeBombExploStun`, `Zilean_Q_TimeBombFixGreen`, `Zilean_Q_TimeBombGroundGreen`, `Zilean_Q_TimeBomb_green`, `Zilean_Q_attach_mis`, `Zilean_Q_tar`, `Zilean_Q_tar_hit_01`, `Zilean_R_buf_02`.

### Zoe
- Fixed: ability indicators now League's own targeter art; 8 trail emitters now drawn.
- Left: 46 League effects the kit never plays: `Zoe_Base_W_P_Minion`, `Zoe_E_Ring`, `Zoe_E_mis_cas`, `Zoe_Q_Cas`, `Zoe_W_P_minion_balloon`, `Zoe_W_SS_2065Active`, `Zoe_W_SS_2522Active`, `Zoe_W_SS_3074Active`, `Zoe_W_SS_3077Active`, `Zoe_W_SS_3152Active`, `Zoe_W_SS_3190Active`, `Zoe_W_SS_3748Active`, `Zoe_W_SS_6630Active`, `Zoe_W_SS_6631Active`, `Zoe_W_SS_6656Cast`, `Zoe_W_SS_6664Active`, `Zoe_W_SS_6671Cast`, `Zoe_W_SS_6693Active`, `Zoe_W_SS_6698Active`, `Zoe_W_SS_Augment_BannerofCommand`, `Zoe_W_SS_Augment_BladeWaltz`, `Zoe_W_SS_Augment_Castle`, `Zoe_W_SS_Augment_DefensiveManeuvers`, `Zoe_W_SS_Augment_Evocation`, `Zoe_W_SS_Augment_FeeltheBurn`, `Zoe_W_SS_Augment_FrozenFoundations_AniviaW`, `Zoe_W_SS_Augment_NowYouSeeMe`, `Zoe_W_SS_Augment_Vanish`, `Zoe_W_SS_Augment_WarmupRoutine`, `Zoe_W_SS_Augment_ZhonyasEpiphany`, `Zoe_W_SS_GhostwalkersActive`, `Zoe_W_SS_HextechGunbladeSpell`, `Zoe_W_SS_IronStylus`, `Zoe_W_SS_ItemRighteousGlory`, `Zoe_W_SS_ItemSoFBoltSpellBase`, `Zoe_W_SS_RanduinsOmen`, `Zoe_W_SS_S5_SummonerSmitePlayerGanker`, `Zoe_W_SS_ShurelyasCrest`, `Zoe_W_SS_SummonerCherryFlash`, `Zoe_W_SS_SummonerCherryHold`, `Zoe_W_SS_SummonerMana`, `Zoe_W_SS_SummonerSmiteAvatarDefensive`, `Zoe_W_SS_SummonerSmiteAvatarOffensive`, `Zoe_W_SS_SummonerSmiteAvatarUtility`, `Zoe_W_SS_SummonerSnowball`, `Zoe_W_SS_ZhonyasHourglass`.

### Zyra
- Fixed: ability indicators now League's own targeter art; 1 trail emitter now drawn; 5 ground projections now drawn.
- Left: 6 League effects the kit never plays: `Zyra_E_Sequence_Unroot`, `Zyra_Q_Expire`, `Zyra_R_Cas_ID_Green`, `Zyra_W_Cas_02`, `Zyra_W_Seed_ID_Green`, `Zyra_W_Texture`.
