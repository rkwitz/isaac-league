"""Pull a champion's League sound effects and voice lines into the mod.

Reads your own extracted League files (scripts/extract_league.py, plus the champion's <locale> voice WAD, which this
script extracts if needed) and writes, git-ignored:
  * mod/resources/gfx/generated/<champ>_sfx.pak   every event's variations as Ogg Vorbis, played by the native layer
                                                  (native/audio.cpp) only while that champion runs

Isaac loads every sound in content/sounds.xml at startup (32-bit, so a few hundred MB at most), which can't hold 170
champions; the pak is loaded only for the champion being played. Only --shared still writes Isaac sounds:
  * mod/resources/sfx/generated/shared/<event>_<n>.wav + sounds.part.xml, joined into mod/content/sounds.xml
League's shared HUD/gameplay sounds (level-up, skill level-up click, death, respawn) from Common.wad.client.

In Lua: play("sfx_Aatrox_AatroxQ1_OnCast_all") (the League event name without "Play_"); main.lua asks the native
layer first and falls back to Isaac's sounds.xml.

How League's audio is laid out (Wwise):
  * <champ>_base_sfx_events.bnk / _vo_events.bnk : HIRC objects. Event -> Action(s) -> Sound or a container of
    Sounds (random/sequence/switch) -> the .wem id. Event ids are FNV-1 hashes of the lower-cased event name.
  * <champ>_base_sfx_audio.bnk (DIDX/DATA) and _vo_audio.wpk ("r3d2") hold the .wem files by id.
  * Event names come from the champion's .bin files (SoundEventData, spell/VFX data): every "Play_..." string.
.wem (Wwise Vorbis) -> .ogg with the wem2ogg package, then -> .wav with ffmpeg.

    python scripts/extract_sounds.py [--champ aatrox] [--league "C:/Riot Games/League of Legends"] [--locale en_US]
    python scripts/extract_sounds.py --shared
"""
import argparse
import os
import pathlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from render_champion import REPO  # noqa: E402

WORKSPACE = REPO.parent


def fnv1(name):
    h = 2166136261
    for c in name.lower().encode():
        h = (h * 16777619) & 0xFFFFFFFF
        h ^= c
    return h


def chunks(data):
    """Wwise bank sections: 4-char tag + u32 size."""
    out, i = {}, 0
    while i + 8 <= len(data):
        tag, size = data[i:i + 4], struct.unpack_from("<I", data, i + 4)[0]
        out[tag.decode("latin1")] = data[i + 8:i + 8 + size]
        i += 8 + size
    return out


def bnk_media(data):
    """{wem id: bytes} from a bank's DIDX/DATA."""
    c = chunks(data)
    media = {}
    didx, blob = c.get("DIDX", b""), c.get("DATA", b"")
    for j in range(0, len(didx), 12):
        wid, off, size = struct.unpack_from("<III", didx, j)
        media[wid] = blob[off:off + size]
    return media


def wpk_media(data):
    """{wem id: bytes} from a League .wpk ("r3d2" archive of <id>.wem)."""
    assert data[:4] == b"r3d2", "not a wpk"
    _, count = struct.unpack_from("<II", data, 4)
    media = {}
    for k in range(count):
        off = struct.unpack_from("<I", data, 12 + 4 * k)[0]
        if off == 0:
            continue
        doff, dsize, nlen = struct.unpack_from("<III", data, off)
        name = data[off + 12:off + 12 + nlen * 2].decode("utf-16-le")
        try:
            media[int(name.split(".")[0])] = data[doff:doff + dsize]
        except ValueError:
            pass
    return media


def hirc(data):
    """{object id: (type, body)} from a bank's HIRC section."""
    h = chunks(data).get("HIRC", b"")
    objs = {}
    if not h:
        return objs
    count, i = struct.unpack_from("<I", h, 0)[0], 4
    for _ in range(count):
        t, size = h[i], struct.unpack_from("<I", h, i + 1)[0]
        oid = struct.unpack_from("<I", h, i + 5)[0]
        objs[oid] = (t, h[i + 9:i + 5 + size])
        i += 5 + size
    return objs


def u32s(body):
    return {struct.unpack_from("<I", body, j)[0] for j in range(0, len(body) - 3)}


def resolve(objs, media_ids, root, seen=None):
    """wem ids an event plays: follow actions and containers, matching ids found in each object's bytes."""
    seen = seen if seen is not None else set()
    if root in seen or root not in objs:
        return []
    seen.add(root)
    t, body = objs[root]
    out = []
    if t == 4:   # event: list of action ids (u8 or u32 count)
        n8 = body[0] if body else 0
        ids = []
        if len(body) >= 1 + 4 * n8:
            ids = [struct.unpack_from("<I", body, 1 + 4 * k)[0] for k in range(n8)]
        if not all(a in objs for a in ids) and len(body) >= 4:
            n32 = struct.unpack_from("<I", body, 0)[0]
            ids = [struct.unpack_from("<I", body, 4 + 4 * k)[0] for k in range(min(n32, (len(body) - 4) // 4))]
        for a in ids:
            out += resolve(objs, media_ids, a, seen)
    elif t == 3:  # action: u16 type, u32 target; only Play (0x0403) matters
        atype, target = struct.unpack_from("<HI", body, 0)
        if atype == 0x0403:
            out += resolve(objs, media_ids, target, seen)
    elif t == 2:  # sound: its source id is one of the first u32s
        for j in range(0, min(len(body) - 3, 24)):
            v = struct.unpack_from("<I", body, j)[0]
            if v in media_ids:
                out.append(v)
                break
    elif t in (5, 6, 7, 9):   # random/sequence, switch, actor-mixer, layer containers: children by id
        for v in u32s(body):
            if v != root and v in objs and objs[v][0] in (2, 5, 6, 9):
                out += resolve(objs, media_ids, v, seen)
    seen_out = []
    for w in out:
        if w not in seen_out:
            seen_out.append(w)
    return seen_out


def event_names(champ_dir, champ):
    names = set()
    bins = list((champ_dir / "wad" / "data").rglob("*.bin"))
    # bins whose names were too long for Windows (or unknown to the hash list) sit under wad/unknown/
    for p in (champ_dir / "wad" / "unknown").glob("*") if (champ_dir / "wad" / "unknown").is_dir() else []:
        with open(p, "rb") as f:
            if f.read(4) in (b"PROP", b"PTCH"):
                bins.append(p)
    for p in bins:
        for m in re.finditer(rb"Play_[A-Za-z0-9_]+", p.read_bytes()):
            s = m.group().decode()
            if champ.lower() in s.lower():
                names.add(s)
    # every event the skin's sound banks list (voice lines like Pyke's Move2DFirst appear only there)
    try:
        sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
        from champ_info import skin
        for bu in (skin(champ).get("skinAudioProperties", {}) or {}).get("bankUnits", []) or []:
            names.update(e for e in bu.get("events", []) or [] if e.startswith("Play_"))
    except Exception as e:   # noqa: BLE001  (an older extraction without the skin bin: the scan above is all we have)
        print("skin bank events not read:", e)
    return sorted(names)


# Isaac (32-bit, no large-address flag: 2 GB) keeps every sample of sounds.xml in memory. At 44.1 kHz with stereo
# Pyke the League sounds came to ~500 MB, and the ones loaded after Aatrox's played silent. 22.05 kHz mono is a
# third of that and still clear for League's effects and voices.
RATE, CHANNELS = 22050, 1


def to_isaac_wav(src, wav, tmp):
    """Any audio file -> 16-bit PCM WAV at RATE/CHANNELS with a bare fmt + data header."""
    raw = pathlib.Path(tmp) / "x.wav"
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(src), "-acodec", "pcm_s16le", "-ar", str(RATE),
                    "-ac", str(CHANNELS), str(raw)], check=True)
    # ffmpeg adds a LIST/INFO chunk naming its version; newer ffmpeg (Lavf63) writes an odd-length ISFT entry there.
    # Isaac's own WAV reader only needs fmt + data, so write exactly that.
    import wave
    with wave.open(str(raw), "rb") as r:
        params, frames = r.getparams(), r.readframes(r.getnframes())
    with wave.open(str(wav), "wb") as w:
        w.setparams(params)
        w.writeframes(frames)


def wem_to_wav(wem, wav, tmp):
    from wem2ogg import wem_to_ogg
    ogg = pathlib.Path(tmp) / "x.ogg"
    ogg.write_bytes(wem_to_ogg(wem))
    to_isaac_wav(ogg, wav, tmp)


def resample_existing():
    """Re-encode every already generated WAV to RATE/CHANNELS in place (no League files needed)."""
    import wave
    root = REPO / "mod" / "resources" / "sfx" / "generated"
    done = 0
    with tempfile.TemporaryDirectory() as tmp:
        for wav in sorted(root.glob("*/*.wav")):
            with wave.open(str(wav), "rb") as r:
                if r.getframerate() == RATE and r.getnchannels() == CHANNELS:
                    continue
            src = pathlib.Path(tmp) / "in.wav"
            shutil.copyfile(wav, src)
            to_isaac_wav(src, wav, tmp)
            done += 1
    total = sum(f.stat().st_size for f in root.glob("*/*.wav"))
    print(f"re-encoded {done} files; all generated sounds now {total / 1e6:.0f} MB")


def voice_files(champ_dir, champ, league, locale):
    vo = champ_dir / "vo"
    base = f"assets/sounds/wwise2016/vo/{locale.lower()}/characters/{champ}/skins/base/{champ}_base_vo_"
    want = {base + "events.bnk": "events.bnk", base + "audio.wpk": "audio.wpk"}
    got = {v: vo / v for v in want.values()}
    if all(p.is_file() for p in got.values()):
        return got
    from cdtb.wad import Wad
    import xxhash
    wad = league / "Game" / "DATA" / "FINAL" / "Champions" / f"{champ.capitalize()}.{locale}.wad.client"
    if not wad.is_file():
        print("no voice WAD at", wad)
        return None
    vo.mkdir(parents=True, exist_ok=True)
    w = Wad(str(wad), hashes={})   # only the two path hashes below are needed, not CDTB's name lists
    hashes = {xxhash.xxh64(k.encode()).intdigest(): v for k, v in want.items()}
    with open(wad, "rb") as f:
        for wf in w.files:
            if wf.path_hash in hashes:
                (vo / hashes[wf.path_hash]).write_bytes(wf.read_data(f))
    return got if all(p.is_file() for p in got.values()) else None


# League's shared sounds the mod uses: (bank in assets/sounds/wwise2016/sfx/shared/, event names). The names come from
# the Play_ strings in Global.wad.client / Map11.wad.client bins.
SHARED = [
    ("hud_global", ["Play_sfx_hud_base_LevelUp_click", "Play_sfx_hud_base_spell_upgrade",
                    "Play_sfx_hud_base_spell_levelup", "Play_sfx_hud_base_SpellFail_Cooldown"]),
    ("misc_gameplay_sfx", ["Play_sfx_levelup_levelup", "Play_sfx_Death_Self", "Play_sfx_Respawn_respawn",
                           "Play_sfx_Recall_return"]),   # recall arrival at the fountain (the spawn-in)
]
MAX_VARIATIONS = 40


def shared_banks(league, out):
    """Pull the SHARED banks out of Common.wad.client into `out` (once)."""
    want = [f"{b}_{k}.bnk" for b, _ in SHARED for k in ("events", "audio")]
    if all((out / n).is_file() for n in want):
        return
    from cdtb.wad import Wad
    import xxhash
    wad = league / "Game" / "DATA" / "FINAL" / "Maps" / "Shipping" / "Common.wad.client"
    hashes = {xxhash.xxh64(("assets/sounds/wwise2016/sfx/shared/" + n).encode()).intdigest(): n for n in want}
    out.mkdir(parents=True, exist_ok=True)
    w = Wad(str(wad))
    with open(wad, "rb") as f:
        for wf in w.files:
            if wf.path_hash in hashes:
                (out / hashes[wf.path_hash]).write_bytes(wf.read_data(f))


def convert(jobs, out_dir, list_only=False):
    """jobs: [(event name, [(wem id, bytes)])] -> <sound> xml lines; writes the wavs into out_dir."""
    xml, done, failed = [], 0, 0
    folder = out_dir.name
    with tempfile.TemporaryDirectory() as tmp:
        for name, wems in jobs:
            short = name[len("Play_"):]
            if list_only:
                print(f"{short}: {len(wems)}")
                continue
            samples = []
            for n, (wid, data) in enumerate(wems[:MAX_VARIATIONS], 1):
                fn = f"{short.lower()}_{n}.wav"
                try:
                    wem_to_wav(data, out_dir / fn, tmp)
                    samples.append(fn)
                except Exception as e:   # noqa: BLE001  (Opus or unusual wems: skip that variation)
                    failed += 1
                    print("  could not convert", short, wid, type(e).__name__, e)
            if samples:
                xml.append(f'  <sound name="{short}">')
                xml += [f'    <sample path="{folder}/{s}" />' for s in samples]
                xml.append("  </sound>")
                done += 1
    return xml, done, failed


ISAAC_MAX_SAMPLES = 5   # Isaac keeps only 5 samples per sound ("exceeding max samples" in its log)


def split_samples(xml):
    """A League event with more variations than Isaac allows becomes <name>, <name>__2, <name>__3 ... of up to 5
    samples each; main.lua's play() picks among the groups."""
    out = []
    for m in re.finditer(r'  <sound name="([^"]+)">\n(.*?)  </sound>', xml, re.S):
        name, samples = m.group(1), re.findall(r"    <sample [^>]*/>", m.group(2))
        for g in range(0, len(samples), ISAAC_MAX_SAMPLES):
            n = name if g == 0 else f"{name}__{g // ISAAC_MAX_SAMPLES + 1}"
            out.append(f'  <sound name="{n}">')
            out += samples[g:g + ISAAC_MAX_SAMPLES]
            out.append("  </sound>")
    return "\n".join(out)


def write_sounds_xml():
    """Join every generated/*/sounds.part.xml into mod/content/sounds.xml."""
    gen = REPO / "mod" / "resources" / "sfx" / "generated"
    parts = sorted(gen.glob("*/sounds.part.xml"))
    body = [split_samples(p.read_text().rstrip("\n")) for p in parts]
    (REPO / "mod" / "content" / "sounds.xml").write_text(
        '<sounds root="sfx/generated/">\n' + "\n".join(b for b in body if b) + "\n</sounds>\n")
    print("mod/content/sounds.xml:", ", ".join(p.parent.name for p in parts))


def main_shared(args):
    src = WORKSPACE / "reference" / "league" / "shared_sfx"
    shared_banks(args.league, src)
    jobs = []
    for bank, names in SHARED:
        ev = (src / f"{bank}_events.bnk").read_bytes()
        media = bnk_media((src / f"{bank}_audio.bnk").read_bytes())
        media.update(bnk_media(ev))
        objs = hirc(ev)
        for name in names:
            wems = [(w, media[w]) for w in resolve(objs, set(media), fnv1(name)) if w in media]
            if wems:
                jobs.append((name, wems))
            else:
                print("  no audio for", name)
    out_dir = REPO / "mod" / "resources" / "sfx" / "generated" / "shared"
    if not args.list:
        shutil.rmtree(out_dir, ignore_errors=True)
        out_dir.mkdir(parents=True, exist_ok=True)
    xml, done, failed = convert(jobs, out_dir, args.list)
    if args.list:
        return
    (out_dir / "sounds.part.xml").write_text("\n".join(xml) + "\n")
    write_sounds_xml()
    print(f"{done} shared sounds written to {out_dir} ({failed} variations failed)")


def write_pak(jobs, path):
    """jobs: [(event name, [(wem id, bytes)])] -> <champ>_sfx.pak (format in native/audio.cpp)."""
    from wem2ogg import wem_to_ogg
    events, failed = [], 0
    for name, wems in jobs:
        oggs = []
        for wid, data in wems[:MAX_VARIATIONS]:
            try:
                oggs.append(wem_to_ogg(data))
            except Exception as e:   # noqa: BLE001  (Opus or unusual wems: skip that variation)
                failed += 1
                print("  could not convert", name, wid, type(e).__name__, e)
        if oggs:
            events.append((name[len("Play_"):], oggs))
    head = bytearray(b"LSFX" + struct.pack("<II", 1, len(events)))
    for name, oggs in events:
        nb = name.encode()
        head += struct.pack("<H", len(nb)) + nb + struct.pack("<H", len(oggs)) + bytes(8 * len(oggs))
    blob, off, pos = bytearray(), len(head), 12
    for name, oggs in events:
        pos += 2 + len(name.encode()) + 2
        for o in oggs:
            struct.pack_into("<II", head, pos, off + len(blob), len(o))
            blob += o
            pos += 8
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(bytes(head) + bytes(blob))
    return len(events), failed


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--champ", default="aatrox")
    ap.add_argument("--league", type=pathlib.Path, default=pathlib.Path(os.environ.get(
        "LEAGUE_DIR", "C:/Riot Games/League of Legends")))
    ap.add_argument("--locale", default="en_US")
    ap.add_argument("--list", action="store_true", help="only print events and how many variations each has")
    ap.add_argument("--shared", action="store_true", help="League's shared HUD/gameplay sounds instead of a champion")
    ap.add_argument("--xml-only", action="store_true", help="only rebuild mod/content/sounds.xml from the generated parts")
    ap.add_argument("--resample", action="store_true", help="only re-encode the already generated WAVs to RATE/CHANNELS")
    args = ap.parse_args()
    if args.resample:
        return resample_existing()
    if args.xml_only:
        return write_sounds_xml()
    if args.shared:
        return main_shared(args)
    champ = args.champ
    champ_dir = WORKSPACE / "reference" / "league" / champ
    sfx = champ_dir / "wad" / "assets" / "sounds" / "wwise2016" / "sfx" / "characters" / champ / "skins" / "base"

    banks = []   # (hirc objects, media)
    ev = (sfx / f"{champ}_base_sfx_events.bnk").read_bytes()
    au = (sfx / f"{champ}_base_sfx_audio.bnk").read_bytes()
    media = bnk_media(au)
    media.update(bnk_media(ev))
    banks.append((hirc(ev), media))
    vo = voice_files(champ_dir, champ, args.league, args.locale)
    if vo:
        banks.append((hirc(vo["events.bnk"].read_bytes()), wpk_media(vo["audio.wpk"].read_bytes())))

    names = event_names(champ_dir, champ)
    jobs = []
    for name in names:
        eid = fnv1(name)
        for objs, med in banks:
            if eid in objs:
                wems = [(w, med[w]) for w in resolve(objs, set(med), eid) if w in med]
                if wems:
                    jobs.append((name, wems))
                break
    if args.list:
        for name, wems in jobs:
            print(f"{name[len('Play_'):]}: {len(wems)}")
        return
    pak = REPO / "mod" / "resources" / "gfx" / "generated" / f"{champ}_sfx.pak"
    done, failed = write_pak(jobs, pak)
    # the old Isaac-sound output for this champion, if an earlier version of this script made it
    old = REPO / "mod" / "resources" / "sfx" / "generated" / champ
    if old.is_dir():
        shutil.rmtree(old)
        write_sounds_xml()
    print(f"{done} sounds written to {pak} ({pak.stat().st_size / 1e6:.1f} MB, {failed} variations failed)")


if __name__ == "__main__":
    main()
