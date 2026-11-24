"""Pull a champion's League sound effects and voice lines into the mod as Isaac sounds.

Reads your own extracted League files (scripts/extract_league.py, plus the champion's <locale> voice WAD, which this
script extracts if needed) and writes, all git-ignored:
  * mod/resources/sfx/generated/<champ>/<event>_<n>.wav   16-bit PCM, one file per variation
  * mod/content/sounds.xml                                 one Isaac sound per League event, variations as samples

In Lua: Isaac.GetSoundIdByName("sfx_Aatrox_AatroxQ1_OnCast_all") (the League event name without "Play_").

How League's audio is laid out (Wwise):
  * <champ>_base_sfx_events.bnk / _vo_events.bnk : HIRC objects. Event -> Action(s) -> Sound or a container of
    Sounds (random/sequence/switch) -> the .wem id. Event ids are FNV-1 hashes of the lower-cased event name.
  * <champ>_base_sfx_audio.bnk (DIDX/DATA) and _vo_audio.wpk ("r3d2") hold the .wem files by id.
  * Event names come from the champion's .bin files (SoundEventData, spell/VFX data): every "Play_..." string.
.wem (Wwise Vorbis) -> .ogg with the wem2ogg package, then -> .wav with ffmpeg.

    python scripts/extract_sounds.py [--champ aatrox] [--league "C:/Riot Games/League of Legends"] [--locale en_US]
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
    for p in (champ_dir / "wad" / "data").rglob("*.bin"):
        for m in re.finditer(rb"Play_[A-Za-z0-9_]+", p.read_bytes()):
            s = m.group().decode()
            if champ.lower() in s.lower():
                names.add(s)
    return sorted(names)


def wem_to_wav(wem, wav, tmp):
    from wem2ogg import wem_to_ogg
    ogg = pathlib.Path(tmp) / "x.ogg"
    ogg.write_bytes(wem_to_ogg(wem))
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(ogg), "-acodec", "pcm_s16le", "-ar", "44100",
                    str(wav)], check=True)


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
    w = Wad(str(wad))
    hashes = {xxhash.xxh64(k.encode()).intdigest(): v for k, v in want.items()}
    with open(wad, "rb") as f:
        for wf in w.files:
            if wf.path_hash in hashes:
                (vo / hashes[wf.path_hash]).write_bytes(wf.read_data(f))
    return got if all(p.is_file() for p in got.values()) else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--champ", default="aatrox")
    ap.add_argument("--league", type=pathlib.Path, default=pathlib.Path(os.environ.get(
        "LEAGUE_DIR", "C:/Riot Games/League of Legends")))
    ap.add_argument("--locale", default="en_US")
    ap.add_argument("--list", action="store_true", help="only print events and how many variations each has")
    args = ap.parse_args()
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
    out_dir = REPO / "mod" / "resources" / "sfx" / "generated" / champ
    if not args.list:
        shutil.rmtree(out_dir, ignore_errors=True)
        out_dir.mkdir(parents=True, exist_ok=True)
    xml = ['<sounds root="sfx/generated/%s/">' % champ]
    done = failed = 0
    with tempfile.TemporaryDirectory() as tmp:
        for name in names:
            eid = fnv1(name)
            wems = []
            for objs, med in banks:
                if eid in objs:
                    wems = [(w, med[w]) for w in resolve(objs, set(med), eid) if w in med]
                    break
            if not wems:
                continue
            short = name[len("Play_"):]
            if args.list:
                print(f"{short}: {len(wems)}")
                continue
            samples = []
            for n, (wid, data) in enumerate(wems[:12], 1):
                fn = f"{short.lower()}_{n}.wav"
                try:
                    wem_to_wav(data, out_dir / fn, tmp)
                    samples.append(fn)
                except Exception as e:   # noqa: BLE001  (Opus or unusual wems: skip that variation)
                    failed += 1
                    print("  could not convert", short, wid, type(e).__name__, e)
            if samples:
                xml.append(f'  <sound name="{short}">')
                xml += [f'    <sample path="{s}" />' for s in samples]
                xml.append("  </sound>")
                done += 1
    xml.append("</sounds>")
    if args.list:
        return
    (REPO / "mod" / "content" / "sounds.xml").write_text("\n".join(xml) + "\n")
    print(f"{done} sounds written to {out_dir} ({failed} variations failed), mod/content/sounds.xml updated")


if __name__ == "__main__":
    main()
