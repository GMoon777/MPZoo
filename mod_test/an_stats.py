import re, sys
rows=[l.split() for l in open('dev/anim_replay.log',encoding='utf-8') if 'OK|APOS' in l]
per={}
for r in rows:
    for part in r[2].split('|')[-1].split(';'):
        k,v=part.split('=',1); per.setdefault(k,[]).append(v)
for k,v in per.items():
    bad=[e for e in v if '!' in e or e=='unknown']
    vals=[float(re.sub(r'!.*','',e)) for e in v if e!='unknown']
    late=vals[len(vals)//3:]
    print(k, len(vals), 'mean %.2f max %.2f | last 2/3: mean %.2f max %.2f'%(sum(vals)/len(vals), max(vals), sum(late)/len(late), max(late)), 'ERR' if bad else '', bad[:1])
    print('  ', ' '.join('%.1f'%x for x in vals[::4]))
