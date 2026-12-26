"""League's own words in tooltips, read from your League install instead of being kept in this repo.

    python scripts/league_text.py                     writes mod/league_text.lua (git-ignored)
    python scripts/league_text.py check               lists text in tracked files that is copied from League
    python scripts/league_text.py take FILE.lua ...   moves such text out of Lua files and into the recipes
    python scripts/league_text.py --strict            fails if any tooltip can't be rebuilt word for word

scripts/league_text.json (tracked) has a recipe for each tooltip: a list of our own words, and of references to a run of
words in League's string table (its entry, its length in tokens and a hash, never the words). The Lua code names a
tooltip as LeagueText["ashe.Q.tip"]; main.lua loads mod/league_text.lua into that table.

When a League patch rewords a run, it can't be found by its hash. A whole sentence then becomes League's new sentence
if it uses the same numbers, and anything else becomes "[...]". The script says how many tooltips that touched.

After writing a tooltip or running champ_lua.py, run `take` on the file, then the plain command.
"""
import argparse
import hashlib
import json
import pathlib
import re
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import champ_info as ci  # noqa: E402

REPO = ci.REPO
RECIPES = REPO / "scripts" / "league_text.json"
OUT = REPO / "mod" / "league_text.lua"
KEY_BITS = 38                      # the string table's key width when the recipes were made
TOKEN = re.compile(r"\w+|\s+|[^\w\s]")
WORD = re.compile(r"[A-Za-z][A-Za-z']*|\d+")
LUA = re.compile(r'--\[\[.*?\]\]|--[^\n]*|\[\[.*?\]\]|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'', re.S)
COPIED = 6                         # this many of League's words in a row count as its text
GAP = "[...]"


# ------------------------------------------------------------------------------------------------ League's strings
def template(s):
    """League markup -> plain text with {Name} for its numbers, as the kits' tooltips write them."""
    return re.sub(r"@([A-Za-z0-9_.]+)(\*-?[0-9.]+)?@", lambda m: "{" + m.group(1) + (m.group(2) or "") + "}", ci.plain(s))


def strings():
    rf = ci._rst()
    if rf.hash_bits < KEY_BITS:
        sys.exit(f"League's string table now has {rf.hash_bits}-bit keys; the recipes need {KEY_BITS}")
    mask = (1 << KEY_BITS) - 1
    return {k & mask: template(v) for k, v in rf.entries.items()}


def digest(tokens):
    return hashlib.sha1("".join(tokens).encode()).hexdigest()[:10]


def sentences(tokens):
    """(start, end) token ranges of the sentences."""
    out, a = [], 0
    for i, t in enumerate(tokens):
        if t in ".!?" and (i + 1 == len(tokens) or tokens[i + 1].isspace()) or "\n" in t:
            b = i if "\n" in t else i + 1
            if b > a:
                out.append((a, b))
            a = i + 1 if "\n" in t else i + 1
            while a < len(tokens) and tokens[a].isspace():
                a += 1
    if a < len(tokens):
        out.append((a, len(tokens)))
    return out


def numbers(tokens):
    return sorted(re.findall(r"\{([^}]*)\}", "".join(tokens)))


# ------------------------------------------------------------------------------------------------ build
class Builder:
    def __init__(self):
        self.text, self.tok = strings(), {}

    def tokens(self, key):
        if key not in self.tok:
            self.tok[key] = TOKEN.findall(self.text.get(key, ""))
        return self.tok[key]

    def run(self, ref):
        """(text, exact) for [entry, tokens, hash] or [entry, tokens, hash, sentence, numbers]."""
        src = self.tokens(int(ref[0], 16))
        n = ref[1]
        for i in range(len(src) - n + 1):
            if digest(src[i:i + n]) == ref[2]:
                return "".join(src[i:i + n]), True
        if len(ref) > 3:
            s = sentences(src)
            if ref[3] < len(s):
                part = src[slice(*s[ref[3]])]
                if numbers(part) == ref[4]:
                    return "".join(part), False
        return GAP, False

    def tooltip(self, recipe):
        parts = [(p, True) if isinstance(p, str) else self.run(p) for p in recipe]
        return "".join(p for p, _ in parts), all(ok for _, ok in parts)


def lua_quote(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "").replace("\t", "\\t") + '"'


def build(strict):
    b, changed, lines = Builder(), [], []
    recipes = json.loads(RECIPES.read_text(encoding="utf-8"))
    for name, recipe in recipes.items():
        s, exact = b.tooltip(recipe)
        if not exact:
            changed.append(name)
        lines.append(f"    [{lua_quote(name)}] = {lua_quote(s)},")
    OUT.write_text("-- League's tooltip text, from your own League files (scripts/league_text.py). Never commit this file.\n"
                   "return {\n" + "\n".join(lines) + "\n}\n", encoding="utf-8", newline="\n")
    print(f"wrote {OUT}: {len(recipes)} texts")
    if changed:
        print(f"{len(changed)} differ from the patch they were written for:", ", ".join(changed[:20]) + (" ..." if len(changed) > 20 else ""))
        if strict:
            sys.exit(1)


# ------------------------------------------------------------------------------------------------ check, take
def words(s):
    return WORD.findall(re.sub(r"\{[^}]*\}", " ", s.replace("\\n", " ")).lower())


def windows(ws):
    for i in range(len(ws) - COPIED + 1):
        w = tuple(ws[i:i + COPIED])
        if sum(not x.isdigit() for x in w) >= 4:
            yield w


class Finder:
    def __init__(self, text):
        self.text = text
        self.known = {w for s in text.values() for w in windows(words(s))}
        self.tok, self.grams = {}, {}
        for k, s in text.items():
            t = self.tok[k] = TOKEN.findall(s)
            at = [i for i, x in enumerate(t) if x[0].isalnum()]
            for a, i in enumerate(at[:-2]):
                self.grams.setdefault((t[i], t[at[a + 1]], t[at[a + 2]]), []).append((k, i))

    def copied(self, s):
        return any(w in self.known for w in windows(words(s)))

    def recipe(self, s, plain_text):
        """The coarsest recipe whose own words hold no run of League's."""
        for near, far in ((3, 5), (3, 4), (3, 3)):
            r = self.recipe_with(s, plain_text, near, far)
            if not any(isinstance(p, str) and self.copied(p) for p in r):
                break
        return r

    def recipe_with(self, s, plain_text, near, far):
        """s as our own words and references: runs of `near`+ words from the entry closest to s, else `far`+ from any."""
        t = TOKEN.findall(s)
        at = [i for i, x in enumerate(t) if x[0].isalnum()]
        hits = {i: self.grams.get((t[i], t[at[a + 1]], t[at[a + 2]]), ()) for a, i in enumerate(at[:-2])}
        score = {}
        for h in hits.values():
            for k in {k for k, _ in h}:
                score[k] = score.get(k, 0) + 1
        main = sorted(score, key=lambda k: (-score[k], len(self.tok[k]), k))[:1]
        best = {}   # start -> (length, words, entry, position)
        for i, h in hits.items():
            for k, j in h:
                src, n = self.tok[k], 0
                while i + n < len(t) and j + n < len(src) and t[i + n] == src[j + n]:
                    n += 1
                w = sum(x[0].isalnum() for x in t[i:i + n])
                if w >= (near if k in main else far):
                    cand = (n, k in main, -k, w, k, j)
                    if i not in best or cand > best[i]:
                        best[i] = cand
        out, own, i = [], "", 0
        while i < len(t):
            if i not in best:
                own += t[i]
                i += 1
                continue
            n, _, _, _, k, j = best[i]
            if own:
                out.append(own)
                own = ""
            src = self.tok[k]
            # whole sentences are referenced one by one, so a patch that rewords one leaves the others alone
            cuts = sorted({j, j + n} | {x for ab in sentences(src) for x in ab if j < x < j + n})
            sent = {ab: x for x, ab in enumerate(sentences(src))}
            for a, b in zip(cuts, cuts[1:]):
                if sum(x[0].isalnum() for x in src[a:b]) == 0:
                    out.append("".join(src[a:b]))
                    continue
                ref = ["%x" % k, b - a, digest(src[a:b])]
                if plain_text and (a, b) in sent:
                    ref += [sent[(a, b)], numbers(src[a:b])]
                out.append(ref)
            i += n
        if own:
            out.append(own)
        merged = []
        for p in out:
            if isinstance(p, str) and merged and isinstance(merged[-1], str):
                merged[-1] += p
            else:
                merged.append(p)
        return merged


def unquote(lit):
    if lit.startswith("[["):
        return lit[2:-2].removeprefix("\n")
    esc = {"n": "\n", "t": "\t", "r": "\r"}
    return re.sub(r"\\(\d{1,3}|.)", lambda m: chr(int(m.group(1))) if m.group(1)[0].isdigit() else esc.get(m.group(1), m.group(1)),
                  lit[1:-1], flags=re.S)


def label(path, src, pos):
    """ashe.Q.tip, item.3031, main.Xerath... : the slot, item id or field the literal belongs to."""
    line = src[src.rfind("\n", 0, pos) + 1:pos]
    item = re.match(r"\s*\[(\d+)\] = ", line)
    if item:
        return f"item.{item.group(1)}"
    stem = path.stem
    slot = None
    for m in re.finditer(r"^    (passive|[QWER]) = \{", src[:pos], re.M):
        slot = m.group(1)
    field = re.search(r"(\w+) = [^=]*$", line)
    if path.parent.name == "champions" and slot:
        return f"{stem}.{slot}.{field.group(1) if field else 'tip'}"
    return f"{stem}.text"


def take(files):
    text = strings()
    find = Finder(text)
    recipes = json.loads(RECIPES.read_text(encoding="utf-8")) if RECIPES.is_file() else {}
    b = Builder()
    for f in map(pathlib.Path, files):
        src = f.read_text(encoding="utf-8")
        out, last, n = [], 0, 0
        for m in LUA.finditer(src):
            lit = m.group()
            if lit.startswith("--"):
                continue
            s = unquote(lit)
            if not find.copied(s):
                continue
            recipe = find.recipe(s, plain_text="%s" not in s and "%%" not in s)
            assert b.tooltip(recipe) == (s, True), (f, s)
            base = name = label(f, src, m.start())
            i = 2
            while name in recipes and recipes[name] != recipe:
                name, i = f"{base}_{i}", i + 1
            recipes[name] = recipe
            ref = f'LeagueText["{name}"]'
            if re.search(r"[\w\])]\s*$", src[max(0, m.start() - 20):m.start()]) and not re.search(
                    r"\b(return|and|or|not|then|else)\s*$", src[max(0, m.start() - 20):m.start()]):
                ref = "(" + ref + ")"   # f"text" -> f(LeagueText[...])
            out += [src[last:m.start()], ref]
            last, n = m.end(), n + 1
        if n:
            f.write_text("".join(out) + src[last:], encoding="utf-8", newline="\n")
            print(f"{f}: {n} texts taken out")
    with open(RECIPES, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("{\n" + ",\n".join(f"{json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}" for k, v in sorted(recipes.items())) + "\n}\n")


def check():
    find = Finder(strings())
    bad = 0
    for f in subprocess.check_output(["git", "-C", str(REPO), "ls-files"], text=True).splitlines():
        p = REPO / f
        if p.suffix not in (".lua", ".py", ".md", ".json", ".xml", ".cpp", ".h", ".bat") or "third_party" in f or not p.is_file():
            continue
        for i, line in enumerate(p.read_text(encoding="utf-8", errors="replace").split("\n"), 1):
            if p == RECIPES:   # each of our own pieces on its own
                m = re.match(r'"[^"]*": (\[.*\]),?$', line)
                parts = [x for x in json.loads(m.group(1)) if isinstance(x, str)] if m else []
            else:
                parts = [line]
            hits = [w for s in parts for w in windows(words(s)) if w in find.known]
            if len(hits) < (3 if p == RECIPES else 5):
                hits = []   # a few words in common, as in "that stops on the first enemy it hits"
            if hits:
                bad += 1
                print(f"{f}:{i}: {' '.join(hits[0])}")
    print(f"{bad} lines with text copied from League")
    return 1 if bad else 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", nargs="?", default="build", choices=["build", "check", "take"])
    ap.add_argument("files", nargs="*")
    ap.add_argument("--strict", action="store_true")
    args = ap.parse_args()
    if args.mode == "check":
        sys.exit(check())
    if args.mode == "take":
        take(args.files)
    build(args.strict)


if __name__ == "__main__":
    main()
