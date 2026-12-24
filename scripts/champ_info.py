"""What the pipeline and a kit's author need to know about a champion, read from its own extracted bins.

Used by render_champion / export_model / export_hud / export_select / extract_sounds for champions without a
hand-written entry, and on its own to print a champion's kit data for writing its main.lua section:

    python scripts/champ_info.py annie            the kit: stats, each spell's numbers, tooltips, effects, sounds, clips
    python scripts/champ_info.py annie --config   what the export scripts will use (model, textures, icons, ...)

Everything comes from ../reference/league/<champ> (scripts/extract_league.py) and League's lol.stringtable
(../reference/league/shared/lol.stringtable, from Localized/Global.<locale>.wad.client).
"""
import functools
import json
import os
import pathlib
import posixpath
import re
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
WORKSPACE = REPO.parent
REF = WORKSPACE / "reference" / "league"
LEAGUE = pathlib.Path(os.environ.get("LEAGUE_DIR", r"C:\Riot Games\League of Legends"))


def _hashes():
    full = WORKSPACE / "tools" / "cdtb" / "hashes" / "lol_full"
    if not os.environ.get("CDTB_HASHES_DIR"):
        os.environ["CDTB_HASHES_DIR"] = str(full if full.is_dir() else WORKSPACE / "tools" / "cdtb" / "hashes" / "lol")


_hashes()   # before anything imports cdtb, which reads it once on import


# Extra models a champion's kit draws (pets, clones, props): name -> (the champion whose files hold it, its folder under
# data/characters and assets/characters). export_model.py --champ annie_tibbers writes annie_tibbers.l3d.
# Spells a kit casts with another champion's League effects, sounds and icon (scripts/borrow_assets.py copies them
# into its packs): Sylas's Hijack steals these ultimates, Viego possesses these champions.
BORROW = {
    "sylas": {**{c: ["R"] for c in ("garen", "ezreal", "lux", "malphite", "veigar", "sona", "ashe", "jinx",
                                    "darius", "leona", "ziggs")},
              "amumu": ["R", "Amumu_P_Shred_Maintain"]},
    # Viego possesses these: their basic abilities, attacks and the passive their upkeep runs (models: their own .l3d)
    "viego": {c: ["Q", "W", "E", "attack", "passive"] for c in (
        "garen", "darius", "malphite", "amumu", "leona", "nasus", "xinzhao", "olaf", "trundle", "warwick", "jax", "poppy")},
}
# sounds their upkeep plays outside the spell blocks
BORROW["viego"]["malphite"] += ["sfx_Malphite_MalphiteShieldEffect_OnBuffActivate"]
BORROW["viego"]["xinzhao"] += ["sfx_XinZhao_XinZhaoRLastTargetAttacked_passivemark_buffactivate"]
BORROW_TEX = {"viego": 128}   # the borrowed textures' size cap (256 unless named): twelve whole kits in one pack

PETS = {
    "annie_tibbers": ("annie", "annietibbers"),
    "kindred_wolf": ("kindred", "kindredwolf"),
    "shaco_box": ("shaco", "shacobox"),
    "nidalee_cougar": ("nidalee", "nidaleecougar"),
    "malzahar_voidling": ("malzahar", "malzaharvoidling"),
    "heimerdinger_turret": ("heimerdinger", "heimertyellow"),        # H-28G
    "heimerdinger_turretblue": ("heimerdinger", "heimertblue"),      # the R-empowered H-28Q
    "yorick_ghoul": ("yorick", "yorickghoulmelee"),                   # Mist Walker
    "yorick_maiden": ("yorick", "yorickbigghoul"),                    # Maiden of the Mist
    "yorick_wall": ("yorick", "yorickwghoul"),                        # a Dark Procession wall segment
    "zyra_thorn": ("zyra", "zyrathornplant"),                         # Thorn Spitter (Q)
    "zyra_grasp": ("zyra", "zyragraspingplant"),                      # Vine Lasher (E)
    "zyra_seed": ("zyra", "zyraseed"),
    "kalista_sentinel": ("kalista", "kalistaspawn"),                  # Sentinel (W)
    "azir_soldier": ("azir", "azirsoldier"),                          # Sand Soldier (W)
    "azir_ultsoldier": ("azir", "azirultsoldier"),                    # Emperor's Divide (R)
    "azir_sundisc": ("azir", "azirsundisc"),                          # Sun Disc (passive)
    "orianna_ball": ("orianna", "oriannaball"),                       # the Ball
    "elise_spider": ("elise", "elisespider"),                         # Spider Form
    "elise_spiderling": ("elise", "elisespiderling"),
    "gnar_big": ("gnar", "gnarbig"),                                  # Mega Gnar
    "kled_rider": ("kled", "kledrider"),                              # Kled on foot
    "lulu_pix": ("lulu", "lulufaerie"),                               # Pix
    "lulu_critter": ("lulu", "lulupolymorphcritter"),                 # Whimsy's polymorph
    "illaoi_tentacle": ("illaoi", "illaoiminion"),                    # the tentacles
    "maokai_sapling": ("maokai", "maokaisproutling"),                 # Sapling Toss
    "ivern_daisy": ("ivern", "ivernminion"),                          # Daisy!
    "naafiri_packmate": ("naafiri", "naafiripackmate"),               # We Are More
    "kayn_slayer": ("kayn", "kayn"),                                  # Rhaast (Darkin form)
    "kayn_assassin": ("kayn", "kayn"),                                # Shadow Assassin
    "belveth_coral": ("belveth", "belvethspore"),                     # Void Coral (Endless Banquet)
    "shyvana_dragon": ("shyvana", "shyvanadragon"),                   # Dragon Form (Dragon's Descent)
}
# Forms that are the owner's own mesh with other submeshes showing (League's GearData
# mCharacterSubmeshesToShow / ToHide on the transformation): {model: (show, hide)}
FORM_SUBMESHES = {
    "kayn_slayer": ({"Kayn_Base_Slayer_Mat"}, {"Kayn_Base_Mat", "Kayn_Base_Assassin_Mat", "Kayn_Assassin_Hair_Mat"}),
    "kayn_assassin": ({"Kayn_Base_Assassin_Mat", "Kayn_Assassin_Hair_Mat"}, {"Kayn_Base_Mat", "Kayn_Base_Slayer_Mat"}),
}


def owner(champ):
    return PETS[champ][0] if champ in PETS else champ


def wad_dir(champ):
    return REF / owner(champ) / "wad"


@functools.lru_cache(None)
def bin_json(champ, rel):
    """A bin under the champion's wad as cdtb's JSON (cached next to the others in data_json/)."""
    src = wad_dir(champ) / rel
    if not src.is_file():
        return {}
    import hashlib
    cache = REF / owner(champ) / "data_json" / ("auto_" + pathlib.PurePosixPath(rel).stem[:40] + "_"
                                          + hashlib.md5(rel.encode()).hexdigest()[:10] + ".json")
    if cache.is_file() and cache.stat().st_mtime >= src.stat().st_mtime:
        return json.loads(cache.read_text())
    _hashes()
    sys.path.insert(0, str(REPO / "scripts"))
    import binfix  # noqa: F401
    from cdtb.binfile import BinFile
    data = BinFile(str(src)).to_serializable()
    if isinstance(data, list):   # cdtb's newer layout: a list of entries with their path under "__path" / key
        data = {str(e.get("__path", i)): e for i, e in enumerate(data)} if data and isinstance(data[0], dict) else {}
    cache.parent.mkdir(parents=True, exist_ok=True)
    cache.write_text(json.dumps(data, default=str))
    return data


def entries(champ, rel):
    d = bin_json(champ, rel)
    return {k: v for k, v in d.items() if isinstance(v, dict)}


def char_dir(champ):
    return f"data/characters/{PETS[champ][1] if champ in PETS else champ}"


def champ_bin(champ):
    return entries(champ, f"{char_dir(champ)}/{PETS[champ][1] if champ in PETS else champ}.bin")


def record(champ):
    for k, v in champ_bin(champ).items():
        if v.get("__type") == "CharacterRecord" and k.lower().endswith("/root"):
            return v
    for v in champ_bin(champ).values():
        if v.get("__type") == "CharacterRecord":
            return v
    return {}


def skin(champ):
    for v in entries(champ, f"{char_dir(champ)}/skins/skin0.bin").values():
        if v.get("__type") == "SkinCharacterDataProperties":
            return v
    return {}


def find_bin(champ, path):
    """A linked bin's file: its own name, or cdtb's shortened <start of the name>.<xxh64 of the path>.bin."""
    path = path.lower()
    p = wad_dir(champ) / path
    if p.is_file():
        return path
    import xxhash
    h = "%016x" % xxhash.xxh64(path.encode()).intdigest()
    for q in (wad_dir(champ) / pathlib.PurePosixPath(path).parent).glob(f"*.{h}.bin"):
        return str(pathlib.PurePosixPath(path).parent / q.name)
    return None


def skin_entries(champ):
    """skin0.bin plus the linked bins it pulls in (VFX systems often live there)."""
    rel = f"{char_dir(champ)}/skins/skin0.bin"
    out = dict(entries(champ, rel))
    for link in bin_json(champ, rel).get("__linked", []) or []:
        f = find_bin(champ, link)
        if f:
            out.update(entries(champ, f))
    return out


def resolver(champ):
    """The skin's ResourceResolver: effect key -> VfxSystemDefinitionData path."""
    for k, v in skin_entries(champ).items():
        if v.get("__type") == "ResourceResolver":
            return v.get("resourceMap", {})
    return {}


def anim_clips(champ):
    """clip name -> .anm file name, from animations/skin0.bin."""
    out = {}
    d = entries(champ, f"{char_dir(champ)}/animations/skin0.bin")
    for v in d.values():
        for name, clip in (v.get("mClipDataMap") or {}).items():
            if not isinstance(clip, dict):
                continue
            res = clip.get("mAnimationResourceData") or {}
            path = res.get("mAnimationFilePath")
            if path:
                out[name] = pathlib.PurePosixPath(path.lower()).stem
    return out


def run_sequence(champ, ms):
    """The clips League plays, in order, for the champion's "Run" at move speed ms, from animations/skin0.bin: a
    SequencerClipData is several clips in turn (Aurelion Sol's Run_Base: Run1B, Run1C, Run1D, Run1A), a selector its
    likeliest clip, a speed condition the clip for ms, a homeguard/buff condition its false (plain) branch. None when
    the tree has something else. Only a sequence of two or more different clips that isn't a lead-in + loop matters
    to champ_lua.py (the Lua plays it as a list); a lead-in + loop ("run_in", "run") is played as its loop."""
    m = {}
    for v in entries(champ, f"{char_dir(champ)}/animations/skin0.bin").values():
        m.update(v.get("mClipDataMap") or {})

    def resolve(name, depth=0):
        c = m.get(name)
        if not isinstance(c, dict) or depth > 8:
            return None
        t = c.get("__type")
        path = (c.get("mAnimationResourceData") or {}).get("mAnimationFilePath")
        if path:
            return [pathlib.PurePosixPath(path.lower()).stem]
        if t == "SequencerClipData":
            out = []
            for n in c.get("mClipNameList") or []:
                r = resolve(n, depth + 1)
                if r is None:
                    return None
                out += r
            return out or None
        if t == "SelectorClipData":
            lst = c.get("mSelectorPairDataList") or []
            return resolve(max(lst, key=lambda p: p.get("mProbability", 0)).get("mClipName"), depth + 1) if lst else None
        if t == "ConditionFloatClipData":
            lst = c.get("mConditionFloatPairDataList") or []
            pick = None
            for p in lst:   # the last threshold ms reaches (the first entry has none: the default)
                if p.get("mValue", 0) <= ms:
                    pick = p
            pick = pick or (lst[0] if lst else None)
            return resolve(pick.get("mClipName"), depth + 1) if pick else None
        if t == "ParametricClipData":
            lst = c.get("mParametricPairDataList") or []
            return resolve(min(lst, key=lambda p: abs(p.get("mValue", 0) - ms)).get("mClipName"), depth + 1) if lst else None
        if t == "ConditionBoolClipData":
            return resolve(c.get("mFalseConditionClipName"), depth + 1)
        return None

    seq = resolve("Run") or resolve("Run_Base")
    if not seq or len(set(seq)) < 2:
        return None
    if len(seq) == 2 and re.search(r"(_in|leadin|_intro)$", seq[0]):
        return None
    return seq


def fv(x, default=0.0):
    """A ModifiableFloat or plain number."""
    if isinstance(x, dict):
        return float(x.get("baseValue", default))
    return float(x) if x is not None else default


# ------------------------------------------------------------------------------------------------ strings
@functools.lru_cache(None)
def _rst():
    path = REF / "shared" / "lol.stringtable"
    if not path.is_file():
        _hashes()
        from cdtb.wad import Wad
        w = Wad(str(LEAGUE / "Game" / "DATA" / "FINAL" / "Localized" / "Global.en_US.wad.client"))
        with open(w.path, "rb") as fh:
            for f in w.files:
                if f.path and f.path.endswith("en_us/lol.stringtable"):
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_bytes(f.read_data(fh))
    import cdtb.rstfile as r
    return r.RstFile(str(path))


def text(key):
    if not key:
        return ""
    import xxhash
    rf = _rst()
    return rf.entries.get(xxhash.xxh3_64_intdigest(key.lower().encode()) & ((1 << rf.hash_bits) - 1), "")


def plain(s):
    """League tooltip markup -> plain text."""
    s = re.sub(r"<br\s*/?>", "\n", s or "")
    s = re.sub(r"<[^>]+>", "", s)
    return s.replace("&nbsp;", " ").strip()


def display_name(champ):
    return text(record(champ).get("name", "")) or record(champ).get("mCharacterName", champ.capitalize())


PLAYERS = REPO / "mod" / "content" / "players.xml"


def roster():
    """The champions in mod/content/players.xml, in order (folder names: KogMaw -> kogmaw)."""
    return [n.lower() for n in re.findall(r'<player name="([^"]+)"', PLAYERS.read_text(encoding="utf-8"))]


# ------------------------------------------------------------------------------------------------ pipeline configs
class Derived(dict):
    """A hand-written per-champion table that falls back to a value derived from the champion's bins."""
    def __init__(self, derive, *a, **kw):
        super().__init__(*a, **kw)
        self.derive = derive

    def __missing__(self, champ):
        v = self.derive(champ)
        self[champ] = v
        return v

    def get(self, champ, default=None):
        try:
            return self[champ]
        except Exception:
            return default


def material_texture(samplers):
    """A League material's colour texture: the packed shaders' Main_Texture (their Diffuse_Texture is the scrolling
    glow layer: Vex's eye mask, Milio's backpack flames), else its diffuse, else its first texture. Flat fills
    (white, black, gradients) are not a colour map: None, and the part keeps the skin's own texture."""
    def name(x):
        return (x.get("TextureName", "") + x.get("textureName", "") + x.get("samplerName", "")).lower()

    def usable(x):
        p = (x.get("texturePath") or "").lower()
        return p and pathlib.PurePosixPath(p).name not in ("white.tex", "black.tex", "gradient_a.tex", "color-hold.tex")
    for want in (lambda x: name(x) == "main_texture", lambda x: "diffuse" in name(x), lambda x: True):
        hit = next((x["texturePath"] for x in samplers if want(x) and usable(x)), None)
        if hit:
            return hit
    return None


def model_cfg(champ):
    """render_champion.CHAMPS entry: base folder, skn/skl, submesh textures, hidden submeshes."""
    sk = skin(champ)
    mp = sk.get("skinMeshProperties", {})
    skn = mp.get("simpleSkin", "").lower()
    base = str(pathlib.PurePosixPath(skn).parent)
    def rel(t):   # the texture's path from the skin folder: its name, or ../../x.tex (Yorick's ghouls)
        t = (t or "").lower()
        return posixpath.relpath(t, base) if t.startswith("assets/") else pathlib.PurePosixPath(t).name
    tex = rel(mp.get("texture", ""))
    mats = {k: v for k, v in skin_entries(champ).items() if v.get("__type") == "StaticMaterialDef"}

    def samplers(m):   # samplerValues, or the same list under a hash cdtb has no name for (Evelynn's {dc62f421})
        return m.get("samplerValues") or next((v for v in m.values() if isinstance(v, list) and v
                                                and isinstance(v[0], dict) and "texturePath" in v[0]), [])
    if not tex and mp.get("Material") in mats:   # no texture of its own: the whole-mesh material's diffuse
        sv = samplers(mats[mp["Material"]])
        t = next((x["texturePath"] for x in sv if "diffuse" in (x.get("TextureName", "") + x.get("textureName", "")
                  + x.get("samplerName", "")).lower()), None) or next((x.get("texturePath") for x in sv), "")
        tex = rel(t)
    textures = {"Body": tex}
    for o in mp.get("materialOverride", []) or []:
        sub = o.get("submesh")
        t = o.get("texture")
        # a material: its diffuse sampler's texture. cdtb spells the field "Material" in most bins and the sampler
        # name "TextureName": both were missed, so 35 champions' overridden parts (Ahri's tails, Kayle's wings,
        # Morgana's wings, Sylas's chains...) wore the body texture
        mname = o.get("material") or o.get("Material")
        if not t and mname in mats:
            t = material_texture(samplers(mats[mname]))
        if sub and t:
            textures[sub] = rel(t)
    hidden = set((mp.get("initialSubmeshToHide") or "").replace(",", " ").split())
    if champ in FORM_SUBMESHES:
        show, hide = FORM_SUBMESHES[champ]
        hidden = (hidden - show) | hide
    return {"base": base, "skn": pathlib.PurePosixPath(skn).name,
            "skl": pathlib.PurePosixPath(mp.get("skeleton", "").lower()).name,
            "textures": textures, "hidden": hidden, "self_illumination": float(mp.get("selfIllumination", 0.7)),
            "skin_scale": float(mp.get("skinScale", 1.0))}


def spell_objects(champ):
    """[(slot, spell object path, SpellObject)] for Q W E R, then the passive."""
    rec, cb = record(champ), champ_bin(champ)
    out = []
    for slot, path in zip("QWER", rec.get("spells", [])):
        out.append((slot, path, cb.get(path, {})))
    return out


def icon_of(obj):
    icons = (obj.get("mSpell") or {}).get("mImgIconName") or []
    return pathlib.PurePosixPath(icons[0].lower()).name if icons else None


def hud_cfg(champ):
    hud = wad_dir(champ) / "assets" / "characters" / champ / "hud"
    portrait = None
    for n in (f"{champ}_circle.tex", f"{champ}_circle_0.tex"):
        if (hud / n).is_file():
            portrait = n
            break
    if not portrait:
        c = sorted(hud.glob(f"{champ}_circle*.tex"))
        portrait = c[0].name if c else None
    icons = {}
    pas = record(champ).get("passive1IconName")
    if pas:
        icons["passive"] = pathlib.PurePosixPath(pas.lower()).name
    for slot, _, obj in spell_objects(champ):
        ic = icon_of(obj)
        if ic:
            icons[slot.lower()] = ic
    return {"portrait": portrait, "icons": icons, "indicators": {}, "fx": []}


def stats(champ):
    r = record(champ)
    res = r.get("primaryAbilityResource", {}) or {}
    vals = [fv(v) for k, v in res.items() if isinstance(v, dict) and v.get("__type") == "ModifiableFloat"]
    if not vals and "arBase" in res:   # older extractions name the fields
        vals = [fv(res.get(k)) for k in ("arBase", "arPerLevel", "arBaseStaticRegen", "arRegenPerLevel")]
    ba = r.get("basicAttack", {}) or {}

    def g(name):   # newer bins: <name>Modifiable; older extractions: <name>
        v = r.get(name + "Modifiable")
        return fv(v if v is not None else r.get(name))
    return {
        "hp": g("baseHP"), "hpLvl": g("hpPerLevel"),
        "regen": g("baseStaticHPRegen") * 5, "regenLvl": g("hpRegenPerLevel") * 5,
        "ad": g("baseDamage"), "adLvl": g("damagePerLevel"),
        "armor": g("baseArmor"), "armorLvl": g("armorPerLevel"),
        "mr": fv(r.get("baseMR")), "mrLvl": fv(r.get("mrPerLevel")),
        "ms": g("baseMoveSpeed"), "range": g("attackRange"),
        "as": g("attackSpeed"), "asRatio": g("attackSpeedRatio"),
        "asLvl": g("attackSpeedPerLevel") / 100,
        "windupOffset": float(ba.get("mAttackDelayCastOffsetPercent", 0.0)),
        "resType": res.get("arType", 0), "resource": vals,   # mana: base, per level, regen /s, regen per level
    }


def idle_anim(champ):
    """The .anm the champion stands in (Idle1 clip; some name it RAW_Idle1 or Idle_Base)."""
    clips = {k.lower(): v for k, v in anim_clips(champ).items()}
    for k in ("idle1", "raw_idle1", "idle_base", "idle1_base", "idlebase", "idle", "idlevariant1", "idle_loop"):   # Dr. Mundo: IdleVariant1, Xin Zhao: IdleBase, Swain: Idle_Loop
        if k in clips:
            return clips[k]
    anims = anim_dir(champ)
    found = sorted(p.stem for p in anims.glob("*idle1*.anm")) if anims.is_dir() else []
    found = found or (sorted(p.stem for p in anims.glob("*idle01*.anm")) if anims.is_dir() else [])
    found = found or (sorted(p.stem for p in anims.glob("*idle_01*.anm")) if anims.is_dir() else [])   # Irelia (hashed clip names)
    found = found or (sorted(p.stem for p in anims.glob("*idle_passive.anm")) if anims.is_dir() else [])   # Lee Sin (hashed clip names)
    found = found or (sorted(p.stem for p in anims.glob("*idle[0-9].anm")) if anims.is_dir() else [])   # Seraphine: no idle1, idle2 is the base
    found = found or ([p.stem for p in anims.glob("idle.anm")] if anims.is_dir() else [])   # Samira: hashed clip names, plain idle.anm
    found = found or ([p.stem for p in anims.glob(f"{champ}_idle.anm")] if anims.is_dir() else [])   # Sylas: sylas_idle.anm
    return found[0] if found else f"{champ}_idle1"


def model_dir(champ):
    return wad_dir(champ) / model_cfg(champ)["base"]


def anim_dir(champ):
    """The .anm folder: next to the skin, or (Yorick's ghouls) two folders up, beside skins/."""
    base = model_dir(champ)
    for d in (base / "animations", base.parent / "animations", base.parent.parent / "animations"):
        if d.is_dir():
            return d
    return base / "animations"


def select_cfg(champ):
    hud = wad_dir(champ) / "assets" / "characters" / champ / "hud"
    sq = None
    for n in (f"{champ}_square.tex", f"{champ}_square_0.tex"):
        if (hud / n).is_file():
            sq = n
            break
    if not sq:
        c = sorted(hud.glob(f"{champ}_square*.tex"))
        sq = c[0].name if c else None
    if not sq:   # named after the champion's title instead (Zilean: chronokeeper_square.tex)
        c = sorted(hud.glob("*_square.tex")) or sorted(hud.glob("*_square*.tex"))
        sq = c[0].name if c else None
    r = record(champ)
    pas_name = text(r.get("passiveName", "")) or "Passive"
    idle = idle_anim(champ)
    return {"square": sq, "name": display_name(champ).upper(), "title": r.get("mCharacterName", champ.capitalize()),
            "passive": (hud_cfg(champ)["icons"].get("passive"), pas_name), "idle": idle}


def tally(champ):
    """Isaac's 1-4 life/speed/power marks for the select page, from League base stats at level 18 (the hand-rated
    entries in export_select.STATS win where they exist)."""
    st = stats(champ)
    hp18 = st["hp"] + 17 * st["hpLvl"]
    life = 1 + (hp18 >= 2000) + (hp18 >= 2250) + (hp18 >= 2450) - (st["range"] >= 425)
    speed = 1 + (st["ms"] > 325) + (st["ms"] > 340) + (st["ms"] > 345)
    ad18 = st["ad"] + 17 * st["adLvl"]
    power = 2 + (ad18 >= 100 or st["range"] >= 550) + (ad18 >= 130)
    clamp = lambda v: max(1, min(4, int(v)))  # noqa: E731
    return {"Life Stat": clamp(life), "Speed Stat": clamp(speed), "Power Stat": clamp(power)}


# ------------------------------------------------------------------------------------------------ kit summary
def _calc(c):
    parts = []
    for p in c.get("mFormulaParts", []) or []:
        t = p.get("__type", "")
        if "mDataValue" in p:
            parts.append(("%s*%s" % (p["mDataValue"], {2: "AD", 0: "AP"}.get(p.get("mStat"), "stat%s" % p.get("mStat", "AP")))
                          if "Stat" in t else p["mDataValue"]))
        elif "mCoefficient" in p:
            parts.append("%g*%s" % (p["mCoefficient"], {2: "AD", 0: "AP"}.get(p.get("mStat"), "stat%s" % p.get("mStat", "AP"))))
        elif "mNumber" in p:
            parts.append("%g" % p["mNumber"])
        elif "mSpellCalculationKey" in p:
            parts.append("[%s]" % p["mSpellCalculationKey"])
        else:
            parts.append(t)
    s = " + ".join(parts) or "?"
    if c.get("mMultiplier"):
        s = "(%s) x %s" % (s, _calc(c["mMultiplier"]) if isinstance(c["mMultiplier"], dict) else c["mMultiplier"])
    return s


def _nums(v):
    if isinstance(v, list) and v and all(isinstance(x, (int, float)) for x in v):
        if len(set(round(x, 4) for x in v)) == 1:
            return "%g" % v[0]
        return "[" + " ".join("%g" % round(x, 4) for x in v) + "]"
    return None


SPELL_KEYS = ["mCastTime", "spellCastTime", "castFrame", "mAnimationName", "cooldownTime", "mana", "castRange",
              "castRadius", "castRadiusSecondary", "castConeAngle", "castConeDistance", "mLineWidth", "missileSpeed",
              "mCastType", "mMissileEffectKey", "mHitEffectKey", "mHitEffectPlayerKey", "mAfterEffectKey",
              "mChannelDuration", "mCastRangeGrowthMax", "mCastRangeGrowthDuration", "mMissileSpec", "mTargetingTypeData",
              "flags", "mAffectsTypeFlags", "mSpellTags", "selectionPriority", "mApplyAttackDamage"]


def describe_spell(name, obj, out, indent="  "):
    sp = obj.get("mSpell") or {}
    if not sp:
        return
    keys = (sp.get("mClientData") or {}).get("mTooltipData", {}).get("mLocKeys", {})
    title = text(keys.get("keyName", ""))
    out.append(f"{indent}{name}" + (f"  \"{title}\"" if title else ""))
    for k in SPELL_KEYS:
        if k not in sp:
            continue
        v = sp[k]
        n = _nums(v)
        if n is not None:
            out.append(f"{indent}  {k} = {n}")
        elif isinstance(v, (int, float, str)):
            out.append(f"{indent}  {k} = {v}")
        elif k == "mMissileSpec" and isinstance(v, dict):
            mc = v.get("movementComponent") or {}
            bits = [f"{a}={mc[a]}" for a in ("mSpeed", "mTravelTime", "mStartBoneName", "mTargetBoneName", "mProjectTargetToCastRange",
                                              "mUseHeightOffsetAtEnd", "mTracksTarget", "mInitialSpeed", "mMaxSpeed", "mAcceleration")
                    if a in mc]
            bits.append(mc.get("__type", ""))
            bits += [b.get("__type", "") for b in v.get("behaviors", []) or [] if isinstance(b, dict)]
            if "mMissileWidth" in v:
                bits.append(f"width={v['mMissileWidth']}")
            out.append(f"{indent}  missile: " + " ".join(str(b) for b in bits))
        elif k == "mTargetingTypeData" and isinstance(v, dict):
            out.append(f"{indent}  targeting: {v.get('__type')}")
        elif k == "mSpellTags":
            out.append(f"{indent}  tags: {' '.join(v)}")
    for dv in sp.get("DataValues", []) or []:
        n = _nums(dv.get("values", []))
        out.append(f"{indent}  dv {dv.get('name')} = {n}")
    for cname, c in (sp.get("mSpellCalculations") or {}).items():
        if isinstance(c, dict):
            out.append(f"{indent}  calc {cname} = {_calc(c)}")
    tip = plain(text(keys.get("keyTooltip", "")))
    if tip:
        out.append(f"{indent}  tooltip: " + tip.replace("\n", " / "))


def kit_summary(champ):
    out = []
    st = stats(champ)
    rec = record(champ)
    out.append(f"{display_name(champ)} ({rec.get('mCharacterName')})")
    out.append("  stats: " + ", ".join(f"{k} {round(v, 4) if isinstance(v, float) else v}" for k, v in st.items()))
    cb = champ_bin(champ)
    out.append(f"  passive \"{text(rec.get('passiveName', ''))}\" lua {rec.get('passiveLuaName')}: "
               + plain(text(rec.get("passiveToolTip", ""))).replace("\n", " / "))
    shown = set()
    for slot, path, obj in spell_objects(champ):
        out.append(f"{slot}: {path}")
        describe_spell(path.split("/")[-1], obj, out)
        shown.add(path)
        ab = cb.get(str(pathlib.PurePosixPath(path).parent), {})
        for child in ab.get("mChildSpells", []) or []:
            if child not in shown and child in cb:
                describe_spell("child " + child.split("/")[-1], cb[child], out, "    ")
                shown.add(child)
    out.append("other spells:")
    for k, v in cb.items():
        if v.get("__type") == "SpellObject" and k not in shown and v.get("mSpell"):
            describe_spell(k.split("/")[-1], v, out)
    res = resolver(champ)
    out.append(f"effects ({len(res)}): " + " ".join(sorted(res)))
    clips = anim_clips(champ)
    out.append(f"clips ({len(clips)}): " + " ".join(f"{k}={v}" for k, v in sorted(clips.items())))
    ev = []
    for bu in (skin(champ).get("skinAudioProperties", {}) or {}).get("bankUnits", []) or []:
        ev += [e[5:] for e in bu.get("events", []) or [] if e.startswith("Play_")]
    out.append(f"sounds ({len(ev)}): " + " ".join(ev))
    return "\n".join(out)


def main():
    champ = sys.argv[1].lower()
    if "--config" in sys.argv:
        print(json.dumps({"model": model_cfg(champ), "hud": hud_cfg(champ), "select": select_cfg(champ),
                          "stats": stats(champ)}, indent=1, default=list))
    else:
        print(kit_summary(champ))


if __name__ == "__main__":
    main()
