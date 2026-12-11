"""Write docs/ISAAC_ITEMS.md: every Afterbirth+ collectible and what it does for a League champion (mod/isaac_items.lua
and main.lua). Item ids and enum names come from your Isaac install's resources/scripts/enums.lua; the short Isaac
descriptions and the mapping below are ours.

    python scripts/isaac_items_table.py [--isaac "C:/Program Files (x86)/Steam/steamapps/common/The Binding of Isaac Rebirth"]
"""
import argparse
import os
import pathlib
import re

REPO = pathlib.Path(__file__).resolve().parent.parent

# How each kind of item reaches the champion (the last column of the table)
HOW = {
    "dmg": "Damage is the champion's AD, and its bonus is ability power too: autos and every ability hit harder",
    "tears": "Tears is attack speed for autos and ability haste for Q/W/E/R cooldowns",
    "range": "Range is attack reach and how far skillshots fly",
    "shotspeed": "Shot Speed is how fast autos' and abilities' missiles fly",
    "speed": "Speed is move speed",
    "luck": "Luck rolls the chance of every tear effect on their hits, as in Isaac",
    "hp": "Heart containers are League max HP (red hearts heal, soul/black hearts are a shield)",
    "stats": "Its stats apply through the League stat mapping (Damage = AD and AP, Tears = attack speed and ability haste, "
             "Range = reach, Shot Speed = missile speed, Speed, hearts = HP)",
    "tear": "Tear effect: every auto (and each enemy an ability hits, every 2/3 s) also takes an invisible point-blank Isaac "
            "tear, so Isaac applies ttheir effect itself",
    "multi": "Multi-shot: each extra tear is an extra auto attack bouncing to another enemy near the target at half damage",
    "fam_shoot": "Familiar that fires when Isaac fires: it shoots at whatever the champion last hit (3 s)",
    "fam": "Familiar or orbital with its own AI: works as in Isaac",
    "active": "Space-bar active item: works as in Isaac",
    "pickup": "Pickups, keys, coins, bombs, chests or map: works as in Isaac",
    "bombs": "Bomb modifier: their bombs (D) work as in Isaac",
    "flight": "Movement: works as in Isaac (right-click movement keeps Speed and flight)",
    "life": "Extra life / revive: Isaac's revive brings the champion back at full League HP",
    "shield": "Damage protection: works as in Isaac (blocked hits cost no League HP)",
    "none": "Changes only the flight pattern of Isaac's own tears, which the champion doesn't fire: no effect",
    "room": "Room or floor effect: works as in Isaac",
}

# name -> (Isaac effect, kind[, extra note]); kinds are HOW keys, or "weapon" with its own note
ITEMS = {
    "SAD_ONION": ("Tears up", "tears"), "INNER_EYE": ("Triple shot, tears down", "multi", "+2 bounce hits; tears down lowers attack speed and haste"),
    "SPOON_BENDER": ("Homing tears", "none", "their autos already lock on; skillshots are aimed by the player"),
    "MAXS_HEAD": ("Damage x1.5 +", "dmg"), "MY_REFLECTION": ("Boomerang tears, range and shot speed up", "range", "plus shot speed"),
    "NUMBER_ONE": ("Tears up, range down", "tears", "range down shortens reach a little"), "BLOOD_MARTYR": ("Damage up", "dmg"),
    "BROTHER_BOBBY": ("Shooting baby", "fam_shoot"), "SKATOLE": ("Flies are friendly", "fam"), "HALO_OF_FLIES": ("Two fly orbitals", "fam"),
    "ONE_UP": ("Extra life", "life"), "MAGIC_MUSHROOM": ("All stats up, size up", "stats"), "VIRUS": ("Poison touch, speed up", "speed", "contact poison as in Isaac"),
    "ROID_RAGE": ("Speed and range up", "speed", "and Range"), "HEART": ("Heart container + full health", "hp"), "RAW_LIVER": ("Two heart containers", "hp"),
    "SKELETON_KEY": ("99 keys", "pickup"), "DOLLAR": ("99 coins", "pickup"), "BOOM": ("10 bombs", "pickup"), "TRANSCENDENCE": ("Flight", "flight"),
    "COMPASS": ("Shows special rooms", "pickup"), "LUNCH": ("Heart container", "hp"), "DINNER": ("Heart container", "hp"), "DESSERT": ("Heart container", "hp"),
    "BREAKFAST": ("Heart container", "hp"), "ROTTEN_MEAT": ("Heart container", "hp"), "WOODEN_SPOON": ("Speed up", "speed"), "BELT": ("Speed up", "speed"),
    "MOMS_UNDERWEAR": ("Range up", "range"), "MOMS_HEELS": ("Range up", "range"), "MOMS_LIPSTICK": ("Range up, love heart", "range"),
    "WIRE_COAT_HANGER": ("Tears up", "tears"), "BIBLE": ("Flight for the room", "active"), "BOOK_OF_BELIAL": ("Damage up for the room", "active", "the damage is AD and AP for the room"),
    "NECRONOMICON": ("Damages the whole room", "active"), "POOP": ("Spawns poop", "active"), "MR_BOOM": ("Drops a big bomb", "active"),
    "TAMMYS_HEAD": ("Ring of tears", "active"), "MOMS_BRA": ("Petrifies the room", "active"), "KAMIKAZE": ("Explodes on Isaac", "active"),
    "MOMS_PAD": ("Fears the room", "active"), "BOBS_ROTTEN_HEAD": ("Throwable poison head", "active"), "PILLS_HERE": ("Random pill", "pickup"),
    "TELEPORT": ("Random room", "active"), "YUM_HEART": ("Heals a heart", "active", "heals a heart's share of League HP"), "LUCKY_FOOT": ("Luck up, better pills", "luck"),
    "DOCTORS_REMOTE": ("Calls a missile", "active"), "CUPIDS_ARROW": ("Piercing tears", "tear", "the hit tear pierces into enemies behind"),
    "SHOOP_DA_WHOOP": ("Fires a laser", "active"), "STEVEN": ("Damage up", "dmg"), "PENTAGRAM": ("Damage up, devil deals", "dmg"),
    "DR_FETUS": ("Fires bombs", "weapon", "Weapon: every 2nd auto and each ability (1.2 s apart) also fires one of their Dr. Fetus bombs at the target; their own blasts don't hurt the champion"),
    "MAGNETO": ("Pulls pickups", "pickup"), "TREASURE_MAP": ("Reveals the map", "pickup"),
    "MOMS_EYE": ("Chance to shoot backwards", "multi", "50% (+Luck) chance of one extra bounce hit"), "LEMON_MISHAP": ("Pee creep", "active"),
    "DISTANT_ADMIRATION": ("Fly orbital", "fam"), "BOOK_OF_SHADOWS": ("Shield for 10 s", "active"), "LADDER": ("Cross one-tile gaps", "flight"),
    "TAROT_CARD": ("Doubles card effects", "pickup"), "CHARM_VAMPIRE": ("Heal on kills", "fam", "kills heal League HP as in Isaac"),
    "BATTERY": ("Active charges more", "active", "also charges their Isaac active as in Isaac"), "STEAM_SALE": ("Shop half price", "pickup"),
    "ANARCHIST_COOKBOOK": ("Troll bombs around", "active"), "HOURGLASS": ("Slows enemies", "active"), "SISTER_MAGGY": ("Shooting baby (double damage)", "fam_shoot"),
    "TECHNOLOGY": ("Laser tears", "weapon", "Weapon: every auto and each ability (1.2 s apart) also fires their Technology laser at the target"),
    "CHOCOLATE_MILK": ("Charged tears", "weapon", "Charge: 30% of autos land a charged hit, +75% damage"),
    "GROWTH_HORMONES": ("Damage and speed up", "dmg", "plus Speed"), "MINI_MUSH": ("Speed and range up, smaller", "speed", "and Range"),
    "ROSARY": ("Soul hearts, faith", "hp"), "CUBE_OF_MEAT": ("Meat boy familiar", "fam"), "QUARTER": ("25 coins", "pickup"),
    "PHD": ("Good pills, heals", "pickup"), "XRAY_VISION": ("Shows secret rooms", "pickup"), "MY_LITTLE_UNICORN": ("Invincible dash", "active"),
    "BOOK_REVELATIONS": ("Soul heart, horsemen", "active"), "MARK": ("Damage, speed, soul heart", "dmg"), "PACT": ("Damage and tears up", "dmg", "and Tears"),
    "DEAD_CAT": ("Nine lives", "life"), "LORD_OF_THE_PIT": ("Flight", "flight"), "THE_NAIL": ("Soul heart, damage up for the room", "active"),
    "WE_NEED_GO_DEEPER": ("Digs to the next floor", "active"), "DECK_OF_CARDS": ("Random card", "active"), "MONSTROS_TOOTH": ("Monstro stomps enemies", "active"),
    "LOKIS_HORNS": ("Chance of four-way tears", "multi", "25% (+Luck) chance of three extra bounce hits"), "LITTLE_CHUBBY": ("Launched chomping familiar", "fam", "launches in their facing direction"),
    "SPIDER_BITE": ("Slowing tears", "tear"), "SMALL_ROCK": ("Damage up, tears and speed down", "dmg", "tears down lowers attack speed and haste"),
    "SPELUNKER_HAT": ("Shows nearby rooms", "pickup"), "SUPER_BANDAGE": ("Heart container + soul hearts", "hp"), "GAMEKID": ("Invincible, eats enemies", "active"),
    "SACK_OF_PENNIES": ("Coin-dropping familiar", "fam"), "ROBO_BABY": ("Laser baby", "fam_shoot"), "LITTLE_CHAD": ("Heart-dropping familiar", "fam"),
    "BOOK_OF_SIN": ("Random pickup", "active"), "RELIC": ("Soul-heart familiar", "fam"), "LITTLE_GISH": ("Slowing-shot baby", "fam_shoot"),
    "LITTLE_STEVEN": ("Homing-shot baby", "fam_shoot"), "HALO": ("All stats up", "stats"), "MOMS_BOTTLE_PILLS": ("Random pill", "active"),
    "COMMON_COLD": ("Poison tears chance", "tear"), "PARASITE": ("Tears split on hit", "tear", "two split tears fly on from the target"),
    "D6": ("Rerolls pedestals", "active"), "MR_MEGA": ("Bigger bombs", "bombs"), "PINKING_SHEARS": ("Body flies and attacks", "active"),
    "WAFER": ("Hits cost half a heart", "shield", "every hit costs at most half a heart's share of League HP"), "MONEY_IS_POWER": ("Damage per coin", "dmg"),
    "MOMS_CONTACTS": ("Freezing tears chance", "tear"), "BEAN": ("Poison fart", "active"), "GUARDIAN_ANGEL": ("Faster orbital", "fam"),
    "DEMON_BABY": ("Auto-targeting baby", "fam"), "MOMS_KNIFE": ("Knife weapon", "weapon", "Weapon: every auto and ability hit also cuts through enemies in a line behind the target (75% damage)"),
    "OUIJA_BOARD": ("Spectral tears", "none", "League missiles already ignore rocks"), "NINE_VOLT": ("Active charges faster", "active"),
    "DEAD_BIRD": ("Birds attack when hurt", "fam"), "BRIMSTONE": ("Blood laser weapon", "weapon", "Weapon: every 3rd auto and each ability (1.2 s apart) fires their Brimstone beam at the target"),
    "BLOOD_BAG": ("Two heart containers... (heals)", "hp"), "ODD_MUSHROOM_RATE": ("Tears up, damage down", "tears", "damage down lowers AD"),
    "ODD_MUSHROOM_DAMAGE": ("Damage and range up, speed down", "dmg"), "WHORE_OF_BABYLON": ("Damage and speed up at low health", "dmg", "triggers on Isaac's hearts, which League HP keeps full: rarely"),
    "MONSTER_MANUAL": ("Temporary familiar", "active"), "DEAD_SEA_SCROLLS": ("Random active effect", "active"), "BOBBY_BOMB": ("Homing bombs", "bombs"),
    "RAZOR_BLADE": ("Damage up for the room, costs health", "active"), "FORGET_ME_NOW": ("Rerolls the floor", "active"), "FOREVER_ALONE": ("Fly orbital", "fam"),
    "BUCKET_LARD": ("Heart container", "hp"), "PONY": ("Flight, charge", "active"), "BOMB_BAG": ("Bomb-dropping familiar", "fam"),
    "LUMP_OF_COAL": ("Tears gain damage with distance", "none", "point-blank tears don't travel: no bonus"), "GUPPYS_PAW": ("Heart container into soul hearts", "active"),
    "GUPPYS_TAIL": ("Chests and nothing", "pickup"), "IV_BAG": ("Health into coins", "active"), "BEST_FRIEND": ("Decoy", "active"),
    "REMOTE_DETONATOR": ("Detonate bombs", "active"), "STIGMATA": ("Damage up, heart container", "dmg", "plus HP"), "MOMS_PURSE": ("Two trinkets", "pickup"),
    "BOBS_CURSE": ("Poison bombs", "bombs"), "PAGEANT_BOY": ("Coins", "pickup"), "SCAPULAR": ("Soul heart at low health", "shield"),
    "SPEED_BALL": ("Speed and shot speed up", "speed", "and Shot Speed"), "BUM_FRIEND": ("Bum familiar", "fam"), "GUPPYS_HEAD": ("Blue flies", "active"),
    "PRAYER_CARD": ("Eternal heart", "active"), "NOTCHED_AXE": ("Breaks rocks", "active"), "INFESTATION": ("Blue flies when hurt", "fam"),
    "IPECAC": ("Explosive poison tears", "tear", "Ipecac's explosion goes off on each hit enemy; it doesn't hurt the champion"), "TOUGH_LOVE": ("Tooth tears chance", "tear"),
    "MULLIGAN": ("Flies from hit enemies", "tear"), "TECHNOLOGY_2": ("Continuous laser", "weapon", "Weapon: like Technology, every auto and each ability fires their laser at the target"),
    "MUTANT_SPIDER": ("Quad shot", "multi", "+3 bounce hits"), "CHEMICAL_PEEL": ("Damage up", "dmg"), "PEEPER": ("Eye familiar", "fam"),
    "HABIT": ("Active charges when hurt", "active"), "BLOODY_LUST": ("Damage up when hurt", "dmg"), "CRYSTAL_BALL": ("Reveals map, soul heart", "active"),
    "SPIRIT_NIGHT": ("Flight, spectral", "flight"), "CRACK_THE_SKY": ("Light beams", "active"), "ANKH": ("Revive as ???", "life"),
    "CELTIC_CROSS": ("Chance of shield when hurt", "shield"), "GHOST_BABY": ("Spectral-shot baby", "fam_shoot"), "CANDLE": ("Throws blue flame", "active"),
    "CAT_NINE_TAILS": ("Damage and shot speed up", "dmg", "plus Shot Speed"), "D20": ("Rerolls pickups", "active"), "HARLEQUIN_BABY": ("Double-shot baby", "fam_shoot"),
    "EPIC_FETUS": ("Rocket strikes", "weapon", "Weapon: each ability (1.2 s apart) calls a rocket strike on the target (8x damage) a moment later; it doesn't hurt the champion"),
    "POLYPHEMUS": ("Huge damage, tears down", "dmg", "the hit tear also carries on into the next enemy"), "DADDY_LONGLEGS": ("Stomping familiar", "fam"),
    "SPIDER_BUTT": ("Spiders when hurt", "fam"), "SACRIFICIAL_DAGGER": ("Dagger orbital", "fam"), "MITRE": ("Spirit hearts more often", "pickup"),
    "RAINBOW_BABY": ("Random-effect shots", "fam_shoot"), "DADS_KEY": ("Opens doors", "active"), "STEM_CELLS": ("Heart container, shot speed up", "hp", "plus Shot Speed"),
    "PORTABLE_SLOT": ("Slot machine", "active"), "HOLY_WATER": ("Creep orbital", "fam"), "FATE": ("Flight, eternal heart", "flight"),
    "BLACK_BEAN": ("Fart when hurt", "fam"), "WHITE_PONY": ("Flight, charge with beams", "active"), "SACRED_HEART": ("Huge damage, homing", "dmg", "homing: their autos already lock on"),
    "TOOTH_PICKS": ("Tears and shot speed up", "tears", "plus Shot Speed"), "HOLY_GRAIL": ("Flight, heart container", "flight", "plus HP"), "DEAD_DOVE": ("Flight, spectral", "flight"),
    "BLOOD_RIGHTS": ("Damage the room for health", "active"), "GUPPYS_HAIRBALL": ("Growing swing familiar", "fam"), "ABEL": ("Mirror-shot familiar", "fam_shoot"),
    "SMB_SUPER_FAN": ("All stats up", "stats"), "PYRO": ("99 bombs", "pickup"), "3_DOLLAR_BILL": ("Rainbow tear effects", "tear", "its random effect each room comes along"),
    "TELEPATHY_BOOK": ("Homing for the room", "active"), "MEAT": ("Damage up, heart container", "dmg"), "MAGIC_8_BALL": ("Shot speed up, soul heart", "shotspeed"),
    "MOMS_COIN_PURSE": ("Pills", "pickup"), "SQUEEZY": ("Tears up, soul hearts", "tears"), "JESUS_JUICE": ("Damage and range up", "dmg", "and Range"),
    "BOX": ("Pickups", "pickup"), "MOMS_KEY": ("Keys, better chests", "pickup"), "MOMS_EYESHADOW": ("Charm tears chance", "tear"),
    "IRON_BAR": ("Damage up, confusion tears chance", "tear", "plus Damage (AD/AP)"), "MIDAS_TOUCH": ("Golden touch", "fam", "contact Midas freeze as in Isaac"),
    "HUMBLEING_BUNDLE": ("Double pickups", "pickup"), "FANNY_PACK": ("Pickups when hurt", "pickup"), "SHARP_PLUG": ("Charge active with health", "active"),
    "GUILLOTINE": ("Damage up, orbital head", "dmg", "and the head orbital"), "BALL_OF_BANDAGES": ("Orbital", "fam"), "CHAMPION_BELT": ("Damage up, champion enemies", "dmg"),
    "BUTT_BOMBS": ("Fart bombs", "bombs"), "GNAWED_LEAF": ("Invincible when still", "shield"), "SPIDERBABY": ("Spiders when hurt", "fam"),
    "GUPPYS_COLLAR": ("Chance to revive", "life"), "LOST_CONTACT": ("Tears block shots", "none"), "ANEMIC": ("Range up, blood when hurt", "range"),
    "GOAT_HEAD": ("Devil deals", "room"), "CEREMONIAL_ROBES": ("Damage up, black hearts", "dmg"), "MOMS_WIG": ("Spiders when shooting", "fam", "Isaac spawns them on its own tear shots: none from League attacks"),
    "PLACENTA": ("Regen, heart container", "hp"), "OLD_BANDAGE": ("Heart container", "hp"), "SAD_BOMBS": ("Tear-burst bombs", "bombs"),
    "RUBBER_CEMENT": ("Bouncing tears", "none"), "ANTI_GRAVITY": ("Tears hover", "none", "tears up applies"), "PYROMANIAC": ("Healed by explosions", "bombs"),
    "CRICKETS_BODY": ("Tears split on hit", "tear", "four split tears burst from the target"), "GIMPY": ("Soul hearts when hurt", "shield"), "BLACK_LOTUS": ("Hearts", "hp"),
    "PIGGY_BANK": ("Coins when hurt", "pickup"), "MOMS_PERFUME": ("Fear tears chance", "tear"),
    "MONSTROS_LUNG": ("Burst-fire tears", "weapon", "Weapon: each ability (1.2 s apart) also coughs a burst of six tears at the target"),
    "ABADDON": ("Damage and speed up, black hearts, fear chance", "tear", "plus Damage and Speed"), "BALL_OF_TAR": ("Slowing tears and creep", "tear"),
    "STOP_WATCH": ("Enemies slowed", "room"), "TINY_PLANET": ("Orbiting tears", "none", "range up applies"), "INFESTATION_2": ("Spiders from kills", "fam"),
    "E_COLI": ("Turns enemies to poop", "fam"), "DEATHS_TOUCH": ("Piercing, damage up", "tear", "plus Damage (AD/AP)"), "KEY_PIECE_1": ("Angel key piece", "room"),
    "KEY_PIECE_2": ("Angel key piece", "room"), "EXPERIMENTAL_TREATMENT": ("Random stats", "stats"), "CONTRACT_FROM_BELOW": ("Double rewards", "pickup"),
    "INFAMY": ("Blocks shots from the front", "shield"), "TRINITY_SHIELD": ("Shot-blocking shield", "shield"),
    "TECH_5": ("Random lasers", "fam", "fires its own lasers as in Isaac"), "20_20": ("Double shot", "multi", "+1 bounce hit"), "BLUE_MAP": ("Shows secret rooms", "pickup"),
    "BFFS": ("Familiars bigger and stronger", "fam", "also doubles the damage of the shooting familiars' shots at their targets"),
    "HIVE_MIND": ("Flies and spiders stronger", "fam"), "THERES_OPTIONS": ("More boss items", "room"), "BOGO_BOMBS": ("Double bombs", "pickup"),
    "STARTER_DECK": ("Two cards", "pickup"), "LITTLE_BAGGY": ("Two pills", "pickup"), "MAGIC_SCAB": ("Heart container, luck up", "hp", "plus Luck"),
    "BLOOD_CLOT": ("Damage and range up", "dmg", "and Range"), "SCREW": ("Tears and shot speed up", "tears", "plus Shot Speed"), "HOT_BOMBS": ("Fire bombs", "bombs"),
    "FIRE_MIND": ("Burning tears chance", "tear"), "MISSING_NO": ("Random items each floor", "stats", "each new item works by its own row"),
    "DARK_MATTER": ("Damage up, fear chance", "tear", "plus Damage (AD/AP)"), "BLACK_CANDLE": ("No curses, black heart", "room"),
    "PROPTOSIS": ("Huge close damage", "dmg", "the point-blank tear keeps its full size"), "MISSING_PAGE_2": ("Hurt damages the room", "shield"),
    "SMART_FLY": ("Fly orbital that attacks", "fam"), "DRY_BABY": ("Necronomicon orbital", "fam"), "JUICY_SACK": ("Creep familiar", "fam"),
    "ROBO_BABY_2": ("Laser baby", "fam_shoot"), "ROTTEN_BABY": ("Flies when shooting", "fam", "Isaac spawns them on its own tear shots: none"),
    "HEADLESS_BABY": ("Creep familiar", "fam"), "LEECH": ("Healing chaser", "fam"), "MYSTERY_SACK": ("Pickup familiar", "fam"),
    "BBF": ("Exploding fly", "fam"), "BOBS_BRAIN": ("Launched poison familiar", "fam"), "BEST_BUD": ("Orbital when hurt", "fam"),
    "LIL_BRIMSTONE": ("Brimstone baby", "fam_shoot"), "ISAACS_HEART": ("Invincible, the heart takes hits", "shield"), "LIL_HAUNT": ("Fear ghost", "fam"),
    "DARK_BUM": ("Bum familiar", "fam"), "BIG_FAN": ("Large orbital", "fam"), "SISSY_LONGLEGS": ("Charm spiders", "fam"),
    "PUNCHING_BAG": ("Decoy", "fam"), "HOW_TO_JUMP": ("Jump", "active"), "D100": ("Rerolls everything", "active"), "D4": ("Rerolls your items", "active"),
    "D10": ("Rerolls enemies", "active"), "BLANK_CARD": ("Uses your card", "active"), "BOOK_OF_SECRETS": ("Reveals the map", "active"),
    "BOX_OF_SPIDERS": ("Blue spiders", "active"), "RED_CANDLE": ("Throws red flame", "active"), "THE_JAR": ("Stores hearts", "active"),
    "FLUSH": ("Turns enemies to poop", "active"), "SATANIC_BIBLE": ("Black heart, devil deal", "active"), "HEAD_OF_KRAMPUS": ("Brimstone cross", "active"),
    "BUTTER_BEAN": ("Knockback fart", "active"), "MAGIC_FINGERS": ("Damage the room for coins", "active"), "CONVERTER": ("Soul hearts into a container", "active"),
    "BLUE_BOX": ("Pandora's box", "active"), "UNICORN_STUMP": ("Invincible", "active"), "TAURUS": ("Speed builds up", "speed"),
    "ARIES": ("Ramming damage", "speed", "and contact damage"), "CANCER": ("Tears up, shot-block chance", "tears"), "LEO": ("Breaks rocks by walking", "flight"),
    "VIRGO": ("Invincibility chance, better pills", "shield"), "LIBRA": ("Balances pickups into stats", "stats"), "SCORPIO": ("Poison tears", "tear"),
    "SAGITTARIUS": ("Piercing tears, speed", "tear", "plus Speed"), "CAPRICORN": ("All stats and pickups", "stats"), "AQUARIUS": ("Creep trail", "fam"),
    "PISCES": ("Knockback tears, tears up", "tear", "plus Tears"), "EVES_MASCARA": ("Damage x2, tears and shot speed down", "dmg"),
    "JUDAS_SHADOW": ("Revive as dark Judas", "life"), "MAGGYS_BOW": ("Heart container, double hearts", "hp"), "HOLY_MANTLE": ("Shield each room", "shield"),
    "THUNDER_THIGHS": ("Heart container, speed down, breaks rocks", "hp"), "STRANGE_ATTRACTOR": ("Magnetic tears", "tear", "pulls enemies toward the target"),
    "CURSED_EYE": ("Charged burst, teleports when hurt", "multi", "+2 bounce hits"), "MYSTERIOUS_LIQUID": ("Creep tears", "tear"),
    "GEMINI": ("Twin familiar", "fam"), "CAINS_OTHER_EYE": ("Bouncing eye familiar", "fam"), "BLUEBABYS_ONLY_FRIEND": ("Controlled fly", "fam", "moves with the movement keys"),
    "SAMSONS_CHAINS": ("Ball and chain", "fam"), "MONGO_BABY": ("Copies another baby", "fam_shoot"), "ISAACS_TEARS": ("Tear burst", "active"),
    "UNDEFINED": ("Teleports to a secret room", "active"), "SCISSORS": ("Headless body", "active"), "BREATH_OF_LIFE": ("Invincibility hold", "active"),
    "POLAROID": ("Invincible at half a heart", "shield"), "NEGATIVE": ("Damage room at half a heart", "shield"),
    "LUDOVICO_TECHNIQUE": ("Controllable tear", "weapon", "Weapon: every auto and ability hit also strikes every enemy close to the target (40% damage)"),
    "SOY_MILK": ("Tears way up, damage way down", "tears", "damage down lowers AD and AP"), "GODHEAD": ("Damage up, aura tears", "tear", "plus Damage"),
    "LAZARUS_RAGS": ("Revive as Lazarus", "life"), "MIND": ("Map", "pickup"), "BODY": ("Hearts", "hp"), "SOUL": ("Orbital", "fam"),
    "DEAD_ONION": ("Spectral, piercing, range", "tear", "plus Range"), "BROKEN_WATCH": ("Room speed changes", "room"), "BOOMERANG": ("Throwable boomerang", "active"),
    "SAFETY_PIN": ("Range and shot speed up, black heart", "range", "plus Shot Speed"), "CAFFEINE_PILL": ("Speed up, smaller", "speed"),
    "TORN_PHOTO": ("Tears and shot speed up", "tears", "plus Shot Speed"), "BLUE_CAP": ("Tears and HP up, shot speed down", "tears"),
    "LATCH_KEY": ("Soul heart, luck", "luck"), "MATCH_BOOK": ("Bombs", "pickup"), "SYNTHOIL": ("Damage and range up", "dmg", "and Range"),
    "SNACK": ("Heart container", "hp"), "DIPLOPIA": ("Duplicates items", "active"), "PLACEBO": ("Uses your pill", "active"),
    "WOODEN_NICKEL": ("Coin chance", "active"), "TOXIC_SHOCK": ("Poisons the room", "room"), "MEGA_BEAN": ("Huge fart", "active"),
    "GLASS_CANNON": ("Huge shot, hurts you", "active"), "BOMBER_BOY": ("Cross bombs", "bombs"), "CRACK_JACKS": ("Trinket", "pickup"),
    "MOMS_PEARLS": ("Range and luck up", "range", "plus Luck"), "CAR_BATTERY": ("Doubles actives", "active"), "BOX_OF_FRIENDS": ("Copies familiars", "active"),
    "THE_WIZ": ("Diagonal double shot", "multi", "+1 bounce hit"), "8_INCH_NAILS": ("Damage and knockback", "tear", "plus Damage"),
    "INCUBUS": ("Shoots your tears", "fam_shoot", "fires the champion's own Isaac tears at 75% damage at their attack rate"), "FATES_REWARD": ("Shooting familiar", "fam_shoot"),
    "LIL_CHEST": ("Pickup familiar", "fam"), "SWORN_PROTECTOR": ("Orbital that blocks", "fam"), "FRIEND_ZONE": ("Fly orbital", "fam"),
    "LOST_FLY": ("Fly that follows walls", "fam"), "SCATTER_BOMBS": ("Splitting bombs", "bombs"), "STICKY_BOMBS": ("Sticky bombs", "bombs"),
    "EPIPHORA": ("Tears ramp while shooting one way", "none"), "CONTINUUM": ("Tears wrap the room", "none", "range up applies"),
    "MR_DOLLY": ("Tears and range up", "tears", "plus Range"), "CURSE_OF_THE_TOWER": ("Troll bombs when hurt", "fam"),
    "CHARGED_BABY": ("Battery familiar", "fam"), "DEAD_EYE": ("Damage builds with hits", "none", "builds on Isaac's own tear streaks"),
    "HOLY_LIGHT": ("Light beam chance", "tear"), "HOST_HAT": ("Blocks shots, explosion immune", "shield"), "RESTOCK": ("Shops restock", "room"),
    "BURSTING_SACK": ("Spiders friendlier", "fam"), "NUMBER_TWO": ("Butt bombs when still", "bombs"), "PUPULA_DUPLEX": ("Wide tears", "none"),
    "PAY_TO_PLAY": ("Coins open locks", "pickup"), "EDENS_BLESSING": ("Item next run, tears up", "tears"), "FRIEND_BALL": ("Catch an enemy", "active"),
    "TEAR_DETONATOR": ("Splits tears", "active", "their point-blank tears are already gone"), "LIL_GURDY": ("Charging familiar", "fam_shoot"),
    "BUMBO": ("Coin familiar", "fam"), "D12": ("Rerolls rocks", "active"), "CENSER": ("Slowing aura", "fam"), "KEY_BUM": ("Bum familiar", "fam"),
    "RUNE_BAG": ("Runes", "fam"), "SERAPHIM": ("Shooting angel", "fam_shoot"), "BETRAYAL": ("Enemies turn on each other", "room"),
    "ZODIAC": ("Random zodiac each floor", "stats"), "SERPENTS_KISS": ("Poison touch and tears", "tear"), "MARKED": ("Aimed tears", "none"),
    "TECH_X": ("Laser rings", "weapon", "Weapon: every 2nd auto and each ability fires their Tech X ring toward the target"),
    "VENTRICLE_RAZOR": ("Portals", "active"), "TRACTOR_BEAM": ("Tears follow a beam", "none"), "GODS_FLESH": ("Shrinking tears chance", "tear"),
    "MAW_OF_VOID": ("Black ring after shooting", "none", "needs Isaac's own tear streaks"), "SPEAR_OF_DESTINY": ("Spear familiar", "fam"),
    "EXPLOSIVO": ("Sticky explosive tears chance", "tear"), "CHAOS": ("Random item pools", "room"), "SPIDER_MOD": ("Enemy health bars", "fam"),
    "FARTING_BABY": ("Farting familiar", "fam"), "GB_BUG": ("Rerolling fly", "fam"), "D8": ("Rerolls stats", "active"),
    "PURITY": ("Stat aura", "stats"), "ATHAME": ("Black ring when hurt", "shield"), "EMPTY_VESSEL": ("Flight with no red hearts", "flight"),
    "EVIL_EYE": ("Eye shooter chance", "fam", "Isaac spawns them on its own tear shots: none"), "LUSTY_BLOOD": ("Damage up per kill in a room", "dmg"),
    "CAMBION_CONCEPTION": ("Familiar from damage", "fam"), "IMMACULATE_CONCEPTION": ("Familiar from hearts", "fam"),
    "MORE_OPTIONS": ("Two treasure choices", "room"), "CROWN_OF_LIGHT": ("Damage up at full health", "dmg", "Isaac's hearts stay full, so it stays on"),
    "DEEP_POCKETS": ("Coins", "pickup"), "SUCCUBUS": ("Damage aura familiar", "fam"), "FRUIT_CAKE": ("Random tear effect per tear", "tear"),
    "TELEPORT_2": ("Teleport to unexplored", "active"), "BLACK_POWDER": ("Pentagram", "fam"), "KIDNEY_BEAN": ("Charm fart", "active"),
    "GLOWING_HOUR_GLASS": ("Rewind the room", "active"), "CIRCLE_OF_PROTECTION": ("Aura that reflects shots", "shield"),
    "SACK_HEAD": ("Sacks replace pickups", "pickup"), "NIGHT_LIGHT": ("Slows shots in a cone", "shield"), "OBSESSED_FAN": ("Follows your path", "fam"),
    "MINE_CRAFTER": ("Places a TNT", "active"), "PJS": ("Heals and soul hearts", "hp"), "HEAD_OF_THE_KEEPER": ("Coin chance on hit", "tear"),
    "PAPA_FLY": ("Shooting fly", "fam"), "MULTIDIMENSIONAL_BABY": ("Duplicates tears", "fam", "only Isaac's own tears go through it"),
    "GLITTER_BOMBS": ("Pickup bombs", "bombs"), "MY_SHADOW": ("Black hearts, charm shadow", "fam"), "JAR_OF_FLIES": ("Stores flies", "active"),
    "LIL_LOKI": ("Four-way shooter", "fam_shoot"), "MILK": ("Tears up when hurt", "tears"), "D7": ("Restart the room", "active"),
    "BINKY": ("Tears up, smaller", "tears"), "MOMS_BOX": ("Trinket", "active"), "KIDNEY_STONE": ("Builds up, bursts", "active"),
    "MEGA_SATANS_BREATH": ("Huge laser", "active"), "DARK_PRINCESS_CROWN": ("Tears up at a full heart", "tears"), "APPLE": ("Razor tears chance", "tear"),
    "LEAD_PENCIL": ("Barrage every 15 tears", "none", "counts Isaac's own tear shots"), "DOG_TOOTH": ("Damage and speed up, finds secrets", "dmg", "plus Speed"),
    "DEAD_TOOTH": ("Poison aura while shooting", "tear"), "LINGER_BEAN": ("Poop cloud", "active"), "SHARD_OF_GLASS": ("Damage up when hurt, bleed", "dmg"),
    "METAL_PLATE": ("Shot-block chance", "shield"), "EYE_OF_GREED": ("Coin tear every 20", "tear"), "TAROT_CLOTH": ("Doubles cards", "pickup"),
    "VARICOSE_VEINS": ("Tear burst when hurt", "shield"), "COMPOUND_FRACTURE": ("Bone tears", "tear"), "POLYDACTYLY": ("Extra card slot", "pickup"),
    "DADS_LOST_COIN": ("Luck up", "luck"), "MOLDY_BREAD": ("Heart container", "hp"), "CONE_HEAD": ("Soul heart, shot-block chance", "shield"),
    "BELLY_BUTTON": ("Trinket slot", "pickup"), "SINUS_INFECTION": ("Booger tears", "tear"), "GLAUCOMA": ("Permanent confusion chance", "tear"),
    "PARASITOID": ("Egg tears", "tear"), "EYE_OF_BELIAL": ("Range up, piercing", "tear", "plus Range"), "SULFURIC_ACID": ("Acid tears", "tear"),
    "GLYPH_OF_BALANCE": ("Needed pickups", "pickup"), "ANALOG_STICK": ("Aim any direction, tears up", "tears"), "CONTAGION": ("Poison spread", "room"),
    "FINGER": ("Pointing familiar", "fam"), "SHADE": ("Contact familiar", "fam"), "DEPRESSION": ("Rain-cloud familiar", "fam"),
    "HUSHY": ("Shot-block familiar", "fam"), "LIL_MONSTRO": ("Charge-shot familiar", "fam_shoot"), "KING_BABY": ("Babies follow it", "fam"),
    "BIG_CHUBBY": ("Big chomper", "fam"), "TONSIL": ("Shot-block familiar", "fam"), "PLAN_C": ("Kill the room, then die", "active"),
    "D1": ("Duplicate a pickup", "active"), "VOID": ("Absorb actives", "active"), "PAUSE": ("Freeze the room", "active"), "SMELTER": ("Absorb trinket", "active"),
    "COMPOST": ("Flies and spiders", "active"), "DATAMINER": ("Random stats, glitched", "active"), "CLICKER": ("Change character", "active", "changing character ends League controls"),
    "MAMA_MEGA": ("Bomb the floor", "active"), "WAIT_WHAT": ("Shockwave", "active"), "CROOKED_PENNY": ("Duplicate or lose", "active"),
    "DULL_RAZOR": ("Fake hurt", "active"), "POTATO_PEELER": ("Containers into meat", "active"), "METRONOME": ("Random item effect", "active"),
    "DINF": ("Choose a die", "active"), "EDENS_SOUL": ("Two items", "active"), "ACID_BABY": ("Pills poison", "fam"), "YO_LISTEN": ("Finds secrets", "fam"),
    "ADDERLINE": ("Speed when hurt", "speed"), "JACOBS_LADDER": ("Lightning on hit", "tear"), "GHOST_PEPPER": ("Fire tears chance", "tear", "flames from the hit tear"),
    "EUTHANASIA": ("Needle tears chance", "tear"), "CAMO_UNDIES": ("Invisible until you shoot", "shield"), "DUALITY": ("Both deal rooms", "room"),
    "EUCHARIST": ("Angel rooms", "room"), "SACK_OF_SACKS": ("Sacks", "fam"), "GREEDS_GULLET": ("HP per coin", "hp"),
    "LARGE_ZIT": ("Creep shots", "fam", "fires on its own timer"), "LITTLE_HORN": ("Instant-kill chance", "tear"), "BROWN_NUGGET": ("Shooting poop fly", "active"),
    "POKE_GO": ("Charm an enemy each room", "room"), "BACKSTABBER": ("Back hits bleed", "tear"), "SHARP_STRAW": ("Damage room for hearts", "active"),
    "MOMS_RAZOR": ("Bleeding orbital", "fam"), "BLOODSHOT_EYE": ("Shooting eye", "fam"), "DELIRIOUS": ("Friendly boss", "active"),
    "ANGRY_FLY": ("Fly attacks", "fam"), "BLACK_HOLE": ("Suck enemies", "active"), "BOZO": ("Charm and fear aura", "fam"),
    "BROKEN_MODEM": ("Glitches enemies", "active"), "MYSTERY_GIFT": ("Random item", "active"), "SPRINKLER": ("Rotating shooter", "active"),
    "FAST_BOMBS": ("Place bombs fast", "bombs"), "BUDDY_IN_A_BOX": ("Random familiar", "fam_shoot"), "LIL_DELIRIUM": ("Changing familiar", "fam"),
    "JUMPER_CABLES": ("Charge on kills", "active"), "COUPON": ("Free shop item", "pickup"), "TELEKINESIS": ("Hold shots", "active"),
    "MOVING_BOX": ("Move pickups", "active"), "TECHNOLOGY_ZERO": ("Tears joined by lasers", "tear"), "LEPROCY": ("Shard orbitals", "fam"),
    "LIL_HARBINGERS": ("Horsemen familiars", "fam"), "MR_ME": ("Helper", "active"), "ANGELIC_PRISM": ("Splits tears", "fam", "only Isaac's own tears go through it"),
    "POP": ("Bubble tears", "tear"), "DEATH_LIST": ("Kill-order reward", "room"), "HAEMOLACRIA": ("Bursting blood tears", "tear"),
    "LACHRYPHAGY": ("Tears feed each other", "tear"), "TRISAGION": ("Piercing light beams", "tear"), "SCHOOLBAG": ("Second active slot", "active"),
    "BLANKET": ("Shield each boss", "shield"), "SACRIFICIAL_ALTAR": ("Sacrifice familiars", "active"), "LIL_SPEWER": ("Creep familiar", "fam_shoot"),
    "MARBLES": ("Trinkets", "pickup"), "MYSTERY_EGG": ("Charmed friend", "fam"), "FLAT_STONE": ("Skipping tears", "none"),
    "MARROW": ("Bone hearts", "hp"), "SLIPPED_RIB": ("Shot-block orbital", "fam"), "HALLOWED_GROUND": ("Protective poop", "fam"),
    "POINTY_RIB": ("Stab orbital", "fam"), "BOOK_OF_THE_DEAD": ("Bone familiars", "active"), "DADS_RING": ("Petrify ring", "fam"),
    "DIVORCE_PAPERS": ("Damage of hurt", "shield"), "JAW_BONE": ("Bone familiar", "fam"), "BRITTLE_BONES": ("Tears up on bone heart loss", "tears"),
    "BROKEN_SHOVEL": ("Mom's foot", "active"), "BROKEN_SHOVEL_2": ("Shovel piece", "active"), "MOMS_SHOVEL": ("Dig", "active"),
}


def collectibles(isaac):
    enums = (isaac / "resources" / "scripts" / "enums.lua").read_text(encoding="utf-8", errors="ignore")
    block = re.search(r"^CollectibleType = \{(.*?)^\}", enums, re.S | re.M).group(1)
    return [(int(i), n) for n, i in re.findall(r"COLLECTIBLE_([A-Z0-9_]+)\s*=\s*(\d+)", block)
            if n not in ("NULL", "NUM_COLLECTIBLES") and not n.isdigit()]


def pretty(name):
    return name.replace("_", " ").title().replace("Moms", "Mom's").replace("Bobs", "Bob's").replace("Guppys", "Guppy's") \
        .replace("Isaacs", "Isaac's").replace("Lokis", "Loki's").replace("Maxs", "Max's").replace("Cupids", "Cupid's") \
        .replace("Crickets", "Cricket's").replace("Monstros", "Monstro's").replace("Dads", "Dad's").replace("Cains", "Cain's") \
        .replace("Edens", "Eden's").replace("Jacobs", "Jacob's").replace("Greeds", "Greed's").replace("Samsons", "Samson's") \
        .replace("Maggys", "Maggy's").replace("Eves", "Eve's").replace("Tammys", "Tammy's").replace("Serpents", "Serpent's") \
        .replace("Deaths", "Death's").replace("Gods", "God's").replace("Theres", "There's").replace("Doctors", "Doctor's")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--isaac", type=pathlib.Path, default=pathlib.Path(os.environ.get(
        "ISAAC_DIR", "C:/Program Files (x86)/Steam/steamapps/common/The Binding of Isaac Rebirth")))
    args = ap.parse_args()
    rows, missing, kinds = [], [], {}
    for i, n in collectibles(args.isaac):
        if n not in ITEMS:
            missing.append(n)
            continue
        e = ITEMS[n]
        kind = e[1]
        note = e[2] if len(e) > 2 else ""
        how = note if kind == "weapon" else HOW[kind] + (f" ({note})" if note else "")
        kinds[kind] = kinds.get(kind, 0) + 1
        rows.append(f"| {i} | {pretty(n)} | {e[0]} | {how} |")
    assert not missing, f"no table entry for: {missing}"
    out = REPO / "docs" / "ISAAC_ITEMS.md"
    head = [
        "# Isaac items on a League champion",
        "",
        "Generated by `scripts/isaac_items_table.py` from the game's `enums.lua` (every Afterbirth+ collectible, Booster",
        "Packs included). The code is `mod/isaac_items.lua` plus the stat hooks in `mod/main.lua` (`EVALUATE_CACHE`,",
        "`autoReach`, `launch`, `LI.haste`, `bladeHit`). Kinds: " + ", ".join(f"{k} {v}" for k, v in sorted(kinds.items())) + ".",
        "",
        "How the kinds work:",
        "",
    ]
    head += [f"- **{k}**: {v}." for k, v in HOW.items() if k in kinds] + [
        "- **weapon**: replaces Isaac's tears; the champion fires the weapon at what they hit, as noted per item.",
        "",
        "Trinkets, cards, pills and runes work as in Isaac (stat pills and Luck trinkets go through the stat mapping;",
        "trinkets that change tears, such as Lucky Rock or Pinky Eye's poison, reach their hits through the point-blank tear).",
        "Champions with hand-written kits (Aatrox, Pyke, Kog'Maw, Xerath) fly their own missiles: Range and Shot Speed",
        "reach their autos' reach but not their skillshots.",
        "",
        "| ID | Item | In Isaac | On the champion |",
        "|---:|---|---|---|",
    ]
    out.write_text("\n".join(head + rows) + "\n", encoding="utf-8")
    print("wrote", out, len(rows), "items")


if __name__ == "__main__":
    main()
