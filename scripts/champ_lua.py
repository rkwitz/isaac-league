"""Start a champion's kit file, mod/champions/<champ>.lua, from its own bins: base stats, mana, animations and their
lengths, basic attacks (clips, sounds, missile, hit effects), and for the passive and each of Q W E R its League
name, cooldowns, costs, cast time, clip, ranges, missile, data values, calculations (as Lua) and tooltip (as a
template the toolkit fills in with the current rank's numbers). What a spell *does* (its kind, damage, crowd control,
special behaviour) is a first guess marked TODO, to be finished by hand from `python scripts/champ_info.py <champ>`.

    python scripts/champ_lua.py ashe [--force]     writes mod/champions/ashe.lua (refuses to overwrite without --force)
    python scripts/champ_lua.py ashe --print       prints it instead
"""
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import champ_info as ci  # noqa: E402

REPO = ci.REPO
OUT = REPO / "mod" / "champions"

# GameCalculation stats (mStat): what Isaac has of each. 9 is the crit multiplier (League's 175%; T.critDamage() is
# only the part over 100%), its bonus form what items add to it. Bonus forms (mStatFormula 2) where they differ.
# 6 is magic resist (Amumu's Tantrum: "3% bonus armor + 3% bonus magic resistance" is stat1 + stat6); unknown ids
# stay TODOs rather than guesses.
STAT = {0: "T.ap()", 1: "T.armor()", 2: "T.totalAd()", 3: "T.bonusAs()", 4: "T.bonusAs()", 6: "T.mr()",
        8: "T.crit()", 9: "(1 + T.critDamage())", 11: "T.maxHp()", 12: "T.maxHp()"}
BONUS = {0: "T.ap()", 1: "T.bonusArmor()", 2: "T.bonusAd()", 3: "T.bonusAs()", 4: "T.bonusAs()", 6: "T.bonusMr()", 8: "T.crit()", 9: "(T.critDamage() - 0.75)", 11: "T.bonusHp()", 12: "T.bonusHp()"}


def num(x):
    if isinstance(x, float):
        r = float(f"{x:.6g}")   # significant digits, not decimals: Udyr's 0.00035 AD ratios
        r = round(r, 4) if abs(r) >= 0.01 else r
        return str(int(r)) if r == int(r) else repr(r)
    return str(x)


def luakey(k):   # hashed names like {1cfcbfbe} aren't Lua identifiers
    return k if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", k) else f'["{k}"]'


def lua_list(v):
    return "{ " + ", ".join(num(x) for x in v) + " }"


def flat(v):
    """A bin array whose entries are all the same -> that number."""
    if isinstance(v, list) and v and len(set(round(float(x), 4) for x in v)) == 1:
        return num(v[0])
    return lua_list(v) if isinstance(v, list) else num(v)


def stat_expr(part):
    s = part.get("mStat", 0)
    table = BONUS if part.get("mStatFormula") == 2 else STAT
    return table.get(s, f"0 --[[stat {s}]]")


def part_expr(p, unknown):
    t = p.get("__type", "")
    if t == "NamedDataValueCalculationPart":
        return f'v("{p["mDataValue"]}")'
    if t == "StatByNamedDataValueCalculationPart":
        return f'v("{p["mDataValue"]}") * {stat_expr(p)}'
    if t == "StatByCoefficientCalculationPart":
        return f'{num(p.get("mCoefficient", 0))} * {stat_expr(p)}'
    if t == "NumberCalculationPart":
        return num(p.get("mNumber", 0))
    if t == "ByCharLevelInterpolationCalculationPart":
        return f'T.byLevel({num(p.get("mStartValue", 0))}, {num(p.get("mEndValue", 0))})'
    if t == "ByCharLevelBreakpointsCalculationPart":
        bps = ", ".join("{ %s, %s, %s }" % (b.get("mLevel", 1), num(b.get("mBonusPerLevelAtAndAfter", 0)),
                                            num(b.get("mAdditionalBonusAtThisLevel", 0)))
                        for b in p.get("mBreakpoints", []) or [])
        return f'T.breakpoints({num(p.get("mLevel1Value", 0))}, {num(p.get("mInitialBonusPerLevel", 0))}, {{ {bps} }})'
    if t == "ByCharLevelFormulaCalculationPart":   # one value per champion level
        vals = p.get("values") or []   # index 0 is level 0 (Katarina's and Graves' tables start at 0)
        vals = vals[1:19] if len(vals) > 18 else vals
        return "T.levelTable({ " + ", ".join(num(x) for x in vals) + " })"
    if t == "ProductOfSubPartsCalculationPart":
        return f'({part_expr(p.get("mPart1", {}), unknown)}) * ({part_expr(p.get("mPart2", {}), unknown)})'
    if t == "SumOfSubPartsCalculationPart":
        return "(" + " + ".join(part_expr(q, unknown) for q in p.get("mSubparts", []) or []) + ")"
    if t == "StatBySubPartCalculationPart":
        return f'({part_expr(p.get("mSubpart", {}), unknown)}) * {stat_expr(p)}'
    if t == "EffectValueCalculationPart":
        return f'v("Effect{p.get("mEffectIndex", 1)}Amount")'
    if "mSpellCalculationKey" in p or t == "{f3cbe7b2}":
        key = p.get("mSpellCalculationKey")
        return f'c("{key}")' if key else "0"
    if t == "CooldownMultiplierCalculationPart":
        return "1"   # ability haste is applied to the cooldown timers themselves
    if t == "ByCharLevelFormulaCalculationPart":
        vals = p.get("mValues", [])   # index 0 is level 0
        vals = vals[1:19] if len(vals) > 18 else vals
        return f"T.levelTable({lua_list(vals)})" if vals else "0"
    unknown.add(t)
    return f"0 --[[{t}]]"


def calc_expr(c, unknown):
    t = c.get("__type", "")
    if t == "GameCalculationModified":
        e = f'c("{c.get("mModifiedGameCalculation")}")'
        m = c.get("mMultiplier")
        if isinstance(m, dict):
            e = f"({e}) * ({part_expr(m, unknown)})"
        return e
    if t == "GameCalculationConditional":
        return f'c("{c.get("mDefaultGameCalculation")}")'
    parts = [part_expr(p, unknown) for p in c.get("mFormulaParts", []) or []]
    e = " + ".join(parts) or "0"
    m = c.get("mMultiplier")
    if isinstance(m, dict):
        e = f"({e}) * ({part_expr(m, unknown)})"
    return e


def tip_template(tip):
    """League's @Name@ / @Name*100@ placeholders -> the toolkit's {Name} / {Name*100}."""
    tip = ci.plain(tip)
    tip = re.sub(r"@([A-Za-z0-9_.]+)(\*-?[0-9.]+)?@", lambda m: "{" + m.group(1) + (m.group(2) or "") + "}", tip)
    return tip


def lua_key(k):
    return k if re.match(r"^[A-Za-z_][A-Za-z0-9_]*$", k) else f'["{k}"]'


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def spell_kind(sp):
    tt = (sp.get("mTargetingTypeData") or {}).get("__type", "")
    speed = sp.get("missileSpeed") or 0
    if tt in ("Self",):
        return "self"
    if tt in ("Cone",):
        return "cone"
    if tt in ("Area", "AreaClamped", "LocationClamped", "Location"):
        return "circle"
    if tt in ("Target", "TargetOrLocation", "SelfAoe"):
        return "target" if tt != "SelfAoe" else "self"
    if tt in ("Direction", "DragDirection", "WallDetection") or speed:
        return "line"
    return "line" if sp.get("mLineWidth") else "self"


def first(v):
    return v[0] if isinstance(v, list) and v else v


def clip_anm(clips, name):
    if not name:
        return None
    c = {k.lower(): v for k, v in clips.items()}
    for n in (name.lower(), name.lower() + "_base"):   # Nasus: Spell2_BASE (a layered clip's base half)
        if n in c:
            return c[n]
    # clip names this patch's hash list doesn't know show up as {hash}: fall back to the .anm file named like the clip
    # (Attack1 -> <champ>_2013_attack1.anm), if exactly one base-skin file ends that way
    want = "_" + name.lower()
    files = sorted({v for v in clips.values() if v.lower().endswith(want) or v.lower() == name.lower()})
    return files[0] if len(files) == 1 else None


def damage_guess(tip, calcs):
    """The first placeholder followed by '... magic/physical/true damage' in the tooltip."""
    for m in re.finditer(r"@([A-Za-z0-9_]+)[^@]*@\s*(?:<[^>]+>\s*)*(magic|physical|true) damage", tip or "", re.I):
        if m.group(1) in calcs:
            return m.group(1), m.group(2).lower()
    return None, None


def spell_block(key, slot_obj, clips, resolver, unknown, champ):
    sp = slot_obj.get("mSpell") or {}
    keys = (sp.get("mClientData") or {}).get("mTooltipData", {}).get("mLocKeys", {})
    name = ci.text(keys.get("keyName", "")) or key
    raw_tip = ci.text(keys.get("keyTooltip", ""))
    out = [f"    {key} = {{"]
    obj_name = (sp.get("mClientData") or {}).get("mTooltipData", {}).get("mObjectName") or ""
    out.append(f"        name = {lua_str(name)}, spell = {lua_str(obj_name)},")
    kind = spell_kind(sp)
    out.append(f'        kind = "{kind}",   -- TODO check ({(sp.get("mTargetingTypeData") or {}).get("__type", "no targeting data")})')
    fields = []
    if "cooldownTime" in sp:
        fields.append(f"cd = {flat(sp['cooldownTime'])}")
    else:
        fields.append("cd = 10")   # not set in the bin: SpellDataResource's default (Meditate's live cooldown is 10)
    if "mana" in sp:
        fields.append(f"cost = {flat(sp['mana'])}")
    ct = sp.get("mCastTime", sp.get("spellCastTime"))
    if ct:
        fields.append(f"cast = {num(ct)}")
        if sp.get("mCanMoveWhileChanneling"):   # League lets them walk through this cast
            fields.append("castMove = 0")
    anm = clip_anm(clips, sp.get("mAnimationName"))
    if anm and anm not in anim_lengths(champ):   # Blitzcrank's Spell3 clip names an .anm that isn't shipped
        anm = None
    if anm:
        fields.append(f'anim = "{anm}"')
    for src, dst in (("castRange", "range"), ("castRadius", "radius"), ("mLineWidth", "width"), ("castConeAngle", "angle")):
        if src in sp:
            v = first(sp[src])
            if v and v < 20000:
                fields.append(f"{dst} = {num(v)}")
    ms = sp.get("mMissileSpec") or {}
    speed = (ms.get("movementComponent") or {}).get("mSpeed") or sp.get("missileSpeed")
    if speed:
        fields.append(f"speed = {num(speed)}")
    if ms.get("mMissileWidth") and "mLineWidth" not in sp:
        fields.append(f"width = {num(ms['mMissileWidth'] * 2)}")
    if fields:
        out.append("        " + ", ".join(fields) + ",")
    vfx = {}
    if sp.get("mMissileEffectKey"):
        vfx["mis"] = sp["mMissileEffectKey"]
    if sp.get("mHitEffectKey"):
        vfx["hit"] = sp["mHitEffectKey"]
    ev = champ_event(champ)
    for suffix, k in (("_cas", "cast"), ("_mis", "mis"), ("_tar", "hit")):
        guess = f"{ev}_{key}{suffix}"
        if k not in vfx and guess in resolver:
            vfx[k] = guess
    if vfx:
        out.append("        vfx = { " + ", ".join(f'{k} = "{v}"' for k, v in vfx.items()) + " },")
    dvs = []
    for dv in sp.get("DataValues", []) or []:
        vals = dv.get("values")
        if vals is None:
            continue
        dvs.append(f'{lua_key(dv.get("name"))} = {flat(vals)}')
    for i, ef in enumerate(sp.get("mEffectAmount", []) or [], 1):
        vals = ef.get("value") if isinstance(ef, dict) else None
        if vals and any(vals):
            dvs.append(f"Effect{i}Amount = {flat(vals)}")
    ammo = sp.get("mMaxAmmo")
    if ammo and max(ammo if isinstance(ammo, list) else [ammo]) > 1:   # League's ammo: charges that come back one at a time
        if sp.get("mAmmoRechargeTime"):
            dvs.append(f"AmmoRechargeTime = {flat(sp['mAmmoRechargeTime'])}")
        out.append(f'        charges = {flat(ammo)}, chargeCd = "AmmoRechargeTime",')
    if dvs:
        out.append("        dv = { " + ", ".join(dvs) + " },")
    calcs = {}
    for cname, c in (sp.get("mSpellCalculations") or {}).items():
        if isinstance(c, dict) and not cname.startswith("{"):
            calcs[cname] = calc_expr(c, unknown)
    pct = [cname for cname, c in (sp.get("mSpellCalculations") or {}).items()
           if isinstance(c, dict) and c.get("mDisplayAsPercent")]
    if calcs:
        out.append("        calc = {")
        for cname, e in calcs.items():
            out.append(f"            {lua_key(cname)} = function(T, v, c) return {e} end,")
        out.append("        },")
    if pct:
        out.append("        pct = { " + ", ".join(f"{luakey(p)} = true" for p in pct) + " },")
    dmg, dtype = damage_guess(raw_tip, calcs)
    if dmg:
        out.append(f'        dmg = {{ calc = "{dmg}", type = "{dtype}" }},   -- TODO check')
    tip = tip_template(raw_tip)
    if tip:
        out.append(f"        tip = {lua_str(tip)},")
    out.append("    },")
    return out


def champ_event(champ):
    return ci.record(champ).get("mCharacterName") or champ.capitalize()


def attack_block(champ, clips, resolver):
    rec, cb = ci.record(champ), ci.champ_bin(champ)
    ev = champ_event(champ)
    names = [(rec.get("basicAttack") or {}).get("mAttackName") or f"{ev}BasicAttack"]
    names += [a.get("mAttackName") for a in rec.get("extraAttacks", []) or [] if a.get("mAttackName")
              and "tower" not in a.get("mAttackName").lower()]   # turret-only attacks (Jax's AttackTower)
    crits = [a.get("mAttackName") for a in rec.get("critAttacks", []) or [] if a.get("mAttackName")]
    by_name = {}
    for k, v in cb.items():
        if v.get("__type") == "SpellObject" and v.get("mSpell"):
            by_name[k.split("/")[-1].lower()] = v["mSpell"]
    anims, snds, impact = [], [], {}
    mis = speed = hit = crit_hit = crit_anim = None
    default_clips = ["Attack1", "Attack2", "Attack3"]
    for i, n in enumerate(names):
        sp = by_name.get(n.lower(), {})
        anm = clip_anm(clips, sp.get("mAnimationName") or (default_clips[i] if i < 3 else None))
        if not anm and i < 3:   # a selector clip (Teemo's Attack_SEL): the plain AttackN clip
            anm = clip_anm(clips, default_clips[i])
        if not anm:
            continue
        anims.append(anm)
        snds.append(f"sfx_{ev}_{n}")
        if sp.get("castFrame"):
            impact[anm] = sp["castFrame"]
        mis = mis or sp.get("mMissileEffectKey")
        ms = (sp.get("mMissileSpec") or {}).get("movementComponent") or {}
        speed = speed or ms.get("mSpeed") or sp.get("missileSpeed")
        hit = hit or sp.get("mHitEffectKey")
    for n in crits:
        sp = by_name.get(n.lower(), {})
        crit_anim = clip_anm(clips, sp.get("mAnimationName") or "Crit")
        crit_hit = sp.get("mHitEffectKey")
        if crit_anim and sp.get("castFrame"):
            impact[crit_anim] = sp["castFrame"]
    for guess in (f"{ev}_BA_tar", f"{ev}_BasicAttack_tar", f"{ev}_BA_Tar"):
        if not hit and guess in resolver:
            hit = guess
    for guess in (f"{ev}_BA_crit_tar", f"{ev}_Crit_tar", f"{ev}_BA_Crit_Tar"):
        if not crit_hit and guess in resolver:
            crit_hit = guess
    out = ["    attack = {"]
    out.append("        anims = { " + ", ".join(f'"{a}"' for a in anims) + " },"
               + (f' crit = "{crit_anim}",' if crit_anim else ""))
    out.append("        snd = { " + ", ".join(f'"{s}"' for s in snds) + " },")
    if mis:
        out.append(f'        missile = {{ vfx = "{mis}", speed = {num(speed or 1500)} }},')
    extra = []
    if hit:
        extra.append(f'hit = "{hit}"')
    if crit_hit:
        extra.append(f'critHit = "{crit_hit}"')
    if extra:
        out.append("        " + ", ".join(extra) + ",")
    out.append("    },")
    return out, impact


def anim_lengths(champ):
    from pyritofile import anm as _anm
    from render_champion import anim_frames
    d = ci.anim_dir(champ)
    out = {}
    for p in sorted(d.glob("*.anm")):
        if "_skin" in p.stem:
            continue
        a = _anm.ANM()
        try:
            a.read(str(p))
        except Exception:   # noqa: BLE001
            continue
        out[p.stem] = round(anim_frames(a) / 30.0, 2)
    return out


def run_speed(champ, run):
    """League units/s the run clip covers at 1x (a planted foot's slide, render_champion.ground_speed), times the
    skin's scale: what the toolkit plays the clip against, so the feet don't slide."""
    if not run:
        return None
    try:
        from render_champion import Model, ground_speed
        m = Model(champ)
        names = [j.name for j in m.skl.joints]
        feet = []
        for side in ("l", "r"):
            for word in ("toe", "foot", "ankle"):
                hit = [n for n in names if word in n.lower() and re.match(rf"^{side}[_ ]|.*_{side}_|.*[_ ]{side}$", n.lower())]
                if hit:
                    feet.append(hit[0])
                    break
        if len(feet) != 2:
            return None
        v = ground_speed(m, run, tuple(feet))
        return round(v * ci.model_cfg(champ)["skin_scale"], 1) if v > 1 else None
    except Exception as e:   # noqa: BLE001
        print("run speed not measured:", e, file=sys.stderr)
        return None


def generate(champ):
    rec = ci.record(champ)
    st = ci.stats(champ)
    clips = ci.anim_clips(champ)
    resolver = ci.resolver(champ)
    unknown = set()
    title = ci.select_cfg(champ)["title"]
    ev = champ_event(champ)
    lines = [f"-- {ci.display_name(champ)}. Numbers from ../reference/league/{champ} (scripts/champ_info.py {champ}), tooltips from",
             "-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.",
             "local T = ...", ""]
    lines.append(f'T.define("{champ}", {{')
    names = []
    if title.lower() != champ or title != champ.capitalize():
        names.append(f'name = "{title}"')
    if ev != champ.capitalize():
        names.append(f'event = "{ev}"')
    if names:
        lines.append("    " + ", ".join(names) + ",")
    base = ", ".join(f"{k} = {num(round(st[k], 4))}" for k in ("hp", "hpLvl", "regen", "regenLvl", "ad", "adLvl", "armor",
                                                                "armorLvl", "mr", "mrLvl", "ms", "range", "as", "asLvl",
                                                                "windupOffset"))
    lines.append(f"    base = {{ {base} }},")
    if st["resType"] == 0 and st["resource"] and st["resource"][0] > 0:
        lines.append(f"    mana = {lua_list(st['resource'])},   -- base, per level, regen/s, regen/s per level")
    elif st["resType"] not in (0, 2) and not (st["resType"] == 0):
        lines.append(f"    -- resource type {st['resType']} (not mana): TODO")
    att, impact = attack_block(champ, clips, resolver)
    lens = anim_lengths(champ)
    cl = {k.lower(): v for k, v in clips.items()}
    idle = ci.idle_anim(champ)
    run = (cl.get("run") or cl.get("run_base") or cl.get("runbase") or cl.get("run1") or cl.get("run1_base")
           or next((a for a in lens if a.endswith("_run") and "to_run" not in a), None))
    death = cl.get("death")
    lines.append("    anims = {")
    # League blends between run clips by move speed (ParametricClipData); pick the one made for the base speed
    runs = [a for a in lens if re.search(r"(^|_)run(_?[a-z0-9]+)?$", a) and "to_run" not in a and "torun" not in a
            and "haste" not in a and "slow" not in a and "spell" not in a]   # Xin Zhao's clips have no champion prefix (runbase)
    best = None
    for r in ([run] if run else []) + [a for a in runs if a != run]:
        v = run_speed(champ, r)
        if v and v > 0.4 * st["ms"] and (best is None or abs(v - st["ms"]) < abs(best[1] - st["ms"])):
            best = (r, v)
    if best:
        run = best[0]
    rs = best[1] if best else None
    seq = ci.run_sequence(champ, st["ms"])   # a run League plays as several clips in turn: the Lua plays the list
    if seq:   # its clips' strides differ (Nunu's long variation, Aurelion Sol floats): play them at 1x at base speed
        rs = None
    run_lua = "{ " + ", ".join(f'"{a}"' for a in seq) + " }" if seq else f'"{run}"'
    lines.append(f'        idle = "{idle}", run = {run_lua}, death = "{death}", runSpeed = {num(rs or st["ms"])},'
                 + ("   -- the run clip's own speed (feet) x skin scale" if rs else "   -- TODO runSpeed: feet not found, base MS used"))
    # the spawn-in (recall arrival) clip: League's respawn, else the recall wind-down, else none (just the beam)
    spawn = cl.get("respawn") or cl.get("recall_winddown") or next(
        (a for suf in ("_respawn", "_recall_winddown", "_recall_leadout") for a in lens if a.endswith(suf)), None)
    if spawn:
        lines.append(f'        spawn = "{spawn}",   -- played in the recall arrival beam')
    lines.append("        len = {")
    items = list(lens.items())
    for i in range(0, len(items), 4):
        lines.append("            " + " ".join(f"{lua_key(k)} = {num(v)}," for k, v in items[i:i + 4]))
    lines.append("        },")
    if impact:
        lines.append("        impact = { " + ", ".join(f"{lua_key(k)} = {num(v)}" for k, v in impact.items()) + " },   -- castFrame")
    lines.append("    },")
    lines += att
    # voice: the champion's own first-encounter / move lines
    snd = set()
    try:
        sys.path.insert(0, str(REPO / "scripts"))
        from smoke_test import known_names
        snd = known_names(champ)[1] or set()
    except Exception:   # noqa: BLE001
        pass
    for g in (f"vo_{ev}_FirstEncounter3DGeneral", f"vo_{ev}_Move2DFirst", f"vo_{ev}_Move2DStandard"):
        if g in snd:
            lines.append(f'    greet = "{g}",')
            break
    for g in (f"vo_{ev}_Kill3DGeneral", f"vo_{ev}_Laugh3DGeneral"):
        if g in snd:
            lines.append(f'    killVo = "{g}",')
            break
    # passive
    pas_name = ci.text(rec.get("passiveName", ""))
    cb = ci.champ_bin(champ)
    pas_obj = None
    lua_name = rec.get("passiveLuaName")
    for k, v in cb.items():
        if lua_name and k.split("/")[-1] == lua_name and v.get("mSpell"):
            pas_obj = v
    if not pas_obj:   # no passiveLuaName (e.g. Master Yi): the spell named <Champ>Passive
        for k, v in cb.items():
            n_ = k.split("/")[-1].lower()
            if (n_ in (champ.lower() + "passive", champ.lower() + "p")
                    or (n_.startswith(champ.lower()) and n_.endswith("passive"))) and isinstance(v, dict) and (v.get("mSpell") or {}).get("DataValues"):
                pas_obj = v
    if not pas_obj and lua_name and " " in lua_name:   # a display name as the lua name (Karthus: "Death Defied")
        want = (champ + lua_name.replace(" ", "")).lower()
        for k, v in cb.items():
            if k.split("/")[-1].lower() == want and isinstance(v, dict) and v.get("mSpell"):
                pas_obj = v
    names = {n for n in (pas_name, lua_name) if n}
    if not pas_obj and names:   # else the spell carrying the passive's name (Darius: DariusHemoMarker)
        for k, v in cb.items():
            sp_ = v.get("mSpell") if isinstance(v, dict) else None
            keys_ = ((sp_ or {}).get("mClientData") or {}).get("mTooltipData", {}).get("mLocKeys", {})
            if sp_ and sp_.get("DataValues") and ci.text(keys_.get("keyName", "")) in names:
                pas_obj = v
                break
    lines.append("    passive = {")
    name_at = len(lines)
    if pas_obj:
        sp = pas_obj["mSpell"]
        dvs = [f'{dv.get("name")} = {flat(dv.get("values"))}' for dv in sp.get("DataValues", []) or [] if dv.get("values")]
        if dvs:
            lines.append("        dv = { " + ", ".join(dvs) + " },")
        calcs = {n: calc_expr(c, unknown) for n, c in (sp.get("mSpellCalculations") or {}).items()
                 if isinstance(c, dict) and not n.startswith("{")}
        if calcs:
            lines.append("        calc = {")
            for n, e in calcs.items():
                lines.append(f"            {n} = function(T, v, c) return {e} end,")
            lines.append("        },")
        pct = [n for n, c in (sp.get("mSpellCalculations") or {}).items() if isinstance(c, dict) and c.get("mDisplayAsPercent")]
        if pct:
            lines.append("        pct = { " + ", ".join(f"{luakey(n)} = true" for n in pct) + " },")
        keys = (sp.get("mClientData") or {}).get("mTooltipData", {}).get("mLocKeys", {})
        tip = ci.text(keys.get("keyTooltip", ""))
        pas_name = pas_name or ci.text(keys.get("keyName", ""))
    else:
        tip = ""
    tip = tip or ci.text(rec.get("passiveToolTip", ""))
    lines.insert(name_at, f"        name = {lua_str(pas_name or 'Passive')},")
    lines.append(f"        tip = {lua_str(tip_template(tip))},")
    lines.append("    },")
    for slot, path, obj in ci.spell_objects(champ):
        lines += spell_block(slot, obj, clips, resolver, unknown, champ)
    lines.append("    hooks = {")
    lines.append("    },")
    lines.append("})")
    if unknown:
        lines.insert(3, "-- TODO calculation parts not translated: " + ", ".join(sorted(unknown)))
    return "\n".join(lines) + "\n"


def main():
    champ = sys.argv[1].lower()
    src = generate(champ)
    if "--print" in sys.argv:
        print(src)
        return
    OUT.mkdir(parents=True, exist_ok=True)
    out = OUT / f"{champ}.lua"
    if out.exists() and "--force" not in sys.argv:
        sys.exit(f"{out} exists (--force to overwrite)")
    out.write_text(src, encoding="utf-8")
    print("wrote", out)
    print(f"League's tooltip text is still in it: run `python scripts/league_text.py take {out}` before committing")


if __name__ == "__main__":
    main()
