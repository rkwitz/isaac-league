"""Shop filter tags for the League shop in mod/main.lua (L.TAGS): each item's class buttons and stat-filter categories.

Reads the same JSON dump of Global.wad.client's "items" bin as scripts/gen_shop_items.py (CDTB from GitHub master,
`python -m cdtb bin-dump --json items.bin`). League's shop (gameplay/itemshop.uibase.bin, StatFilterButtonDefinitions)
filters on ItemData.mCategories, and its class buttons on the ItemData.mItemAttributes bits:
1 Fighter, 2 Marksman, 4 Assassin, 8 Tank, 16 Mage, 32 Support.

    python scripts/gen_shop_tags.py <items.json> <id> [<id> ...]     (ids: the items main.lua sells)
Prints the Lua lines to paste into L.TAGS.
"""
import json, sys

it = json.load(open(sys.argv[1]))
byid = {v['itemID']: v for v in it.values() if isinstance(v, dict) and v.get('__type') == 'ItemData'}
# League's stat filters (StatFilterButtonDefinitions.MatchingCategories, compared without case); the two hashed names
# are fnv1a("MagicPenetration") and fnv1a("NonbootsMovement")
CATS = {'damage': 'ad', 'criticalstrike': 'crit', 'attackspeed': 'as', 'onhit': 'onhit', 'armorpenetration': 'apen',
        'spelldamage': 'ap', 'mana': 'mana', 'manaregen': 'mana', 'magicpenetration': 'mpen', 'health': 'hp',
        'healthregen': 'hp', 'armor': 'armor', 'spellblock': 'mr', 'cooldownreduction': 'ah', 'abilityhaste': 'ah',
        'boots': 'ms', 'nonbootsmovement': 'ms', 'lifesteal': 'vamp', 'spellvamp': 'vamp'}
ids = sorted({int(x) for x in sys.argv[2:]})
for i in ids:
    v = byid.get(i)
    if not v:
        print(f"        -- [{i}] not in items.bin", file=sys.stderr); continue
    bits = 0
    for b in v.get('mItemAttributes', []): bits |= int(b)
    tags = []
    for c in v.get('mCategories', []):
        t = CATS.get(c.lower())
        if t and t not in tags: tags.append(t)
    print(f'        [{i}] = {{ {bits}, "{" ".join(tags)}" }},')
