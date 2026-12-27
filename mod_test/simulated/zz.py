import sys; sys.argv=['x']
import random_test as R
def drill(G,frames,loads):
    L=[str(x) for x in G[2].eval('MPZ.LOG').values() if 'could not' not in str(x)]
    i=max(j for j,x in enumerate(L) if '|251.9|' in x and 'OF' in x or 'recv MOVE|4|393' in x)
    for x in L[i-12:i+8]: print(x[:220].encode())
R.drill=drill
R.run(7,120,1,6,0)
