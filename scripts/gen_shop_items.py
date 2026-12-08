"""Item table for the League shop in mod/main.lua (L.EXTRA) and the icon list in scripts/export_items.py.

Reads a JSON dump of Global.wad.client's "items" bin (CommunityDragon's items.cdtb.bin) and of map11.bin's item lists,
both made with CDTB from GitHub master (`python -m cdtb bin-dump --json`; pypi's 1.3.0 can't read map11), plus
lol.stringtable for names and descriptions. Shop = Summoner's Rift's main list plus Doran's items, Cull, Dark Seal,
Mejai's and World Atlas. Prints nothing secret; writes items_full.json, extra_items.lua and icons.json next to the dump.

    python scripts/gen_shop_items.py <items.json> <lists.json> <lol.stringtable>
"""
import json, re, sys
from xxhash import xxh3_64_intdigest
from cdtb import rstfile
ITEMS_JSON, LISTS_JSON, STRINGTABLE = sys.argv[1:4]
import os
OUT=os.path.dirname(os.path.abspath(ITEMS_JSON))
r=rstfile.RstFile(STRINGTABLE)
def S(k):
    if not k: return None
    return r.entries.get(xxh3_64_intdigest(k.lower().encode()) & ((1<<r.hash_bits)-1))
it=json.load(open(ITEMS_JSON))
byid={v['itemID']:v for v in it.values() if isinstance(v,dict) and v.get('__type')=='ItemData'}
L=json.load(open(LISTS_JSON))['lists']
SR=[int(x.split('/')[1]) for x in L['{413f2f94}']]
STARTERS=[1054,1055,1056,1086,1120,1083,1082,3041,3865]
STATS={'mFlatPhysicalDamageMod':'ad','mFlatMagicDamageMod':'ap','mFlatHPPoolMod':'hp','mFlatArmorMod':'armor',
 'mFlatSpellBlockMod':'mr','mPercentAttackSpeedMod':'as','mFlatCritChanceMod':'crit','mFlatCritDamageMod':'critDmg',
 'mAbilityHasteMod':'ah','PhysicalLethality':'leth','mPercentMovementSpeedMod':'msPct','mFlatMovementSpeedMod':'ms',
 'mPercentLifeStealMod':'ls','PercentOmnivampMod':'omni','flatMPPoolMod':'mana','mPercentBaseHPRegenMod':'regen',
 'percentBaseMPRegenMod':'manaRegen','mPercentArmorPenetrationMod':'armorPen','mPercentHealingAmountMod':'heal',
 'mPercentTenacityItemMod':'tenacity','mFlatMagicPenetrationMod':'magicPen','mPercentMagicPenetrationMod':'magicPenPct',
 'mFlatHPRegenMod':'hpRegenFlat'}
STATNAME={0:'AP',1:'armor',2:'AD',3:'attack speed',5:'magic resist',6:'move speed',7:'crit chance',8:'crit damage',
 10:'ability haste',11:'max health',12:'current health',18:'max mana',29:'lethality'}
FORM={0:'',1:'base ',2:'bonus '}
def dvals(d):
    return {v.get('mName'):v.get('mValue',0.0) for v in d.get('mDataValues',[]) if isinstance(v,dict)}
def num(x):
    if x is None: return '?'
    if abs(x-round(x))<1e-6: return str(int(round(x)))
    return ('%.2f'%x).rstrip('0').rstrip('.')
def part(p, dv, calcs, mult=1.0):
    t=p.get('__type')
    if t=='NumberCalculationPart': return num(p.get('mNumber',0)*mult)
    if t=='NamedDataValueCalculationPart': return num(dv.get(p.get('mDataValue'),0)*mult)
    if t in ('StatByNamedDataValueCalculationPart','StatByCoefficientCalculationPart'):
        c=dv.get(p.get('mDataValue'),0) if t.startswith('StatByNamed') else p.get('mCoefficient',0)
        return num(c*100*mult)+'% '+FORM.get(p.get('mStatFormula',0),'')+STATNAME.get(p.get('mStat',0),'stat')
    if t=='ByCharLevelBreakpointsCalculationPart':
        s=num(p.get('mLevel1Value',0)*mult)
        for b in p.get('mBreakpoints',[]):
            if b.get('mBonusPerLevelAtAndAfter'): s+=' (+%s per level from %d)'%(num(b['mBonusPerLevelAtAndAfter']*mult),b.get('mLevel',1))
        return s
    if t=='ByCharLevelInterpolationCalculationPart':
        return '%s-%s (by level)'%(num(p.get('mStartValue',0)*mult),num(p.get('mEndValue',0)*mult))
    if t=='AbilityResourceByCoefficientCalculationPart':
        return num(p.get('mCoefficient',0)*100*mult)+'% max mana'
    if t=='ProductOfSubPartsCalculationPart':
        a,b=p.get('mPart1',{}),p.get('mPart2',{})
        if a.get('__type') in ('NumberCalculationPart','NamedDataValueCalculationPart'):
            m=float(part(a,dv,calcs)) if part(a,dv,calcs)!='?' else 1
            return part(b,dv,calcs,mult*m)
        return part(a,dv,calcs,mult)+' x '+part(b,dv,calcs)
    if t=='SumOfSubPartsCalculationPart':
        return ' + '.join(part(x,dv,calcs,mult) for x in p.get('mSubparts',[]))
    return '?'
def calc(name, dv, calcs, mult=1.0, depth=0):
    c=calcs.get(name)
    if c is None or depth>4: return None
    t=c.get('__type')
    if t=='GameCalculationModified':
        m=c.get('mMultiplier',{})
        mm=dv.get(m.get('mDataValue'),1) if m.get('__type')=='NamedDataValueCalculationPart' else m.get('mNumber',1)
        return calc(c.get('mModifiedGameCalculation'),dv,calcs,mult*mm,depth+1)
    if t=='GameCalculationConditional':
        return calc(c.get('mDefaultGameCalculation'),dv,calcs,mult,depth+1)
    parts=c.get('mFormulaParts',[])
    s=' + '.join(part(p,dv,calcs,mult) for p in parts)
    m=c.get('mMultiplier')
    if m and m.get('__type')=='NumberCalculationPart' and m.get('mNumber',1)!=1:
        s=re.sub(r'[\d.]+', lambda x: num(float(x.group())*m['mNumber']), s)
    rm=c.get('mRangedMultiplier')
    if rm: s+=' (ranged %s%%)'%num(dv.get(rm.get('mDataValue'),1)*100)
    return s
def render(desc, d):
    if not desc: return ''
    dv=dvals(d); calcs=d.get('mItemCalculations') or {}
    secs=re.findall(r'<section>(.*?)</section>', desc, re.S)
    # passives / actives: every section but the stat block (<attention> lines) and the flavour text
    body='<br>'.join(x for x in secs if x.strip() and '<attention>' not in x and 'flavorText' not in x)
    def var(m):
        expr=m.group(1); mul=1.0
        mm=re.match(r'(\w+)\s*\*\s*([\d.]+)$', expr)
        if mm: expr, mul = mm.group(1), float(mm.group(2))
        if expr in dv: return num(dv[expr]*mul)
        v=calc(expr,dv,calcs,mul)
        if v: return v
        stat={'FlatPhysicalDamageMod':'mFlatPhysicalDamageMod'}.get(expr)
        return '?'
    s=re.sub(r'@([^@]+)@', var, body)
    s=re.sub(r'\{\{\s*Item_Cooldown\s*\}\}', '', s)
    s=re.sub(r'\{\{\s*Item_Keyword_OnHit\s*\}\}', 'on-hit', s)
    s=re.sub(r'\{\{[^}]*\}\}', '', s)
    s=re.sub(r'%i:\w+%', '', s)
    s=re.sub(r'<br\s*/?>', '\n', s)
    s=re.sub(r'<passive>(.*?)</passive>', r'\1:', s)
    s=re.sub(r'<active>(.*?)</active>', r'Active - \1:', s)
    s=re.sub(r'<[^>]+>', '', s)
    s=re.sub(r':\s*:', ':', s)
    s=re.sub(r'[ \t]+', ' ', s)
    s=re.sub(r' *\n *', '\n', s)
    s=re.sub(r'\n{2,}', '\n', s).strip()
    s=re.sub(r':\n', ': ', s)
    s=re.sub(r' ?\(\?\)', '', s); s=re.sub(r'\?%', 'some', s); s=re.sub(r'\?', 'some', s)
    return s
def total(i):
    d=byid.get(i)
    if not d: return 0
    return (d.get('price') or 0)+sum(total(int(x.split('/')[1])) for x in d.get('recipeItemLinks',[]))
out={}
for i in SR+STARTERS:
    d=byid.get(i)
    if not d or d.get('mRequiredChampion') or not d.get('mItemDataAvailability',{}).get('mInStore'): continue
    if i in (2138,2139,2140,2031): continue   # elixirs (level 9 in League) / refillable: not in this shop yet
    frm=[int(y.split('/')[1]) for y in d.get('recipeItemLinks',[])]
    ep=d.get('epicness') or 1
    if i in STARTERS: tier='starter'
    elif d.get('consumed'): tier='consumable'
    elif i==1001 or 1001 in frm: tier='boots'
    elif ep>=5 or (i==3041): tier='legendary'
    elif ep==4: tier='epic'
    else: tier='basic'
    if i==3041: tier='legendary'
    st={STATS[k]:round(v,4) for k,v in d.items() if k in STATS and v}
    out[i]=dict(name=S(d.get('mDisplayName')) or str(i), cost=total(i), tier=tier, frm=frm, stats=st,
                text=render(S(d['mItemDataClient'].get('mDescription')), d),
                icon=d['mItemDataClient'].get('inventoryIcon'), stack=d.get('maxStack',1), sell=d.get('sellBackModifier'))
json.dump(out, open(os.path.join(OUT,'items_full.json'),'w'), indent=1)
print(len(out))
import collections; print(collections.Counter(v['tier'] for v in out.values()))

# ---- Lua table and icon list
d=out
def q(s): return '"' + s.replace('\\','\\\\').replace('"','\\"').replace('\n','\\n') + '"'
lines=[]
for k in sorted(d, key=int):
    v=d[k]; st=dict(v['stats'])
    if 'omni' in st: st['ls']=round(st.get('ls',0)+st.pop('omni'),4)   # Isaac has no spell damage: omnivamp works as life steal
    sts=', '.join('%s = %s'%(a, repr(b) if not float(b).is_integer() else int(b)) for a,b in sorted(st.items()))
    parts=['name = %s'%q(v['name']), 'cost = %d'%v['cost'], 'tier = "%s"'%v['tier'], 'stats = { %s }'%sts]
    if v['frm']: parts.append('from = { %s }'%', '.join(map(str,v['frm'])))
    if v['text']: parts.append('text = %s'%q(v['text']))
    if v['sell'] and abs(v['sell']-0.7)>1e-3: parts.append('sell = %s'%round(v['sell'],2))
    lines.append('        [%s] = { %s },'%(k, ', '.join(parts)))
open(os.path.join(OUT,'extra_items.lua'),'w').write('\n'.join(lines)+'\n')
icons={k:v['icon'] for k,v in d.items()}
json.dump(icons, open(os.path.join(OUT,'icons.json'),'w'))
print(len(lines))
