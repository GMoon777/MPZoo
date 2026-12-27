"""Offline test of FENCEFIX (coop.lua): the host tells a guest how the fences at some places look, and the guest makes them the same: what is missing is
built, what is too many goes with the posts nobody uses, height, kind and gate are put right. Uses the zoo of fence_three_test.py.    python fencefix_test.py"""
import sys
from fence_three_test import game
(H, h), (G, g) = game(0, 3), game(1, 3); ok = n = 0
def check(name, c, more=''):
    global ok, n; n += 1; ok += bool(c); print(('PASS ' if c else 'FAIL ') + name + ('' if c else '   ' + str(more)[:600]), flush=True)
SQUARE = 'put(0, 0, 4, 0, "Wood") put(4, 0, 4, 4, "Wood") put(4, 4, 0, 4, "Wood") put(0, 4, 0, 0, "Wood", "Gate")'
ALLPOS = '0,0,0;4,0,0;4,0,4;0,0,4'
def told(name, host, guest, pos=ALLPOS):   # the host tells, the guest takes it: the same afterwards, and nothing left over
    H.execute('clear() ' + host); G.execute('clear() ' + guest); m = h.truth(pos); r = g.take(m)
    bad = list(g.BAD.values()); check(name, r.startswith('OK|') and g.state() == h.state() and not bad, (r, bad, g.state(), h.state()))
    G.execute('SENT = {}'); r = g.take(m); check('... told again: nothing to do', r == 'OK|FENCEFIX|0', (r, list(g.LOG.values())[-1:]))
told('a square with its gate, nothing of it here', SQUARE, '')
told('two panels missing', SQUARE, 'put(0, 0, 4, 0, "Wood") put(0, 4, 0, 0, "Wood", "Gate")')
told('the gate missing', SQUARE, SQUARE.replace(', "Gate"', ''))
told('a gate that the host does not have', SQUARE.replace(', "Gate"', ''), SQUARE)
told('another kind of gate', SQUARE, SQUARE.replace('Gate', 'OtherGate'))
told('a panel of another kind', SQUARE, SQUARE.replace('Wood', 'Glass', 1))
told('a panel that is higher at one end', SQUARE + ' high(0, 0, 5)', SQUARE)
told('... and drawn the other way round', 'put(0, 0, 4, 0, "Wood") high(0, 0, 5)', 'put(4, 0, 0, 0, "Wood")', '0,0,0;4,0,0')
told('the other way round, the same height: nothing to do', 'put(0, 0, 4, 0, "Wood")', 'put(4, 0, 0, 0, "Wood")', '0,0,0;4,0,0')
told('a panel too many, with a post of its own', SQUARE, SQUARE + ' put(4, 4, 9, 4, "Wood")')
told('a panel too many, with a gate', SQUARE, SQUARE + ' put(4, 4, 9, 4, "Wood", "Gate")')
told('nothing at the host', '', SQUARE)
told('a post alone at the host', 'lone(0, 0)', '', '0,0,0'); told('a post alone here', '', 'lone(0, 0)', '0,0,0')
told('a panel here that lost its post', SQUARE, SQUARE + ' unpost(4, 0)')
H.execute('clear() ' + SQUARE); G.execute('clear() ' + SQUARE + ' put(20, 20, 24, 20, "Wood")'); g.take(h.truth('0,0,0;4,0,0')); check('a fence elsewhere is left alone', '20,0,20>24,0,20' in g.state(), g.state())
# the comparison in the background: panels by their two ends
H.execute('clear() ' + SQUARE); m = h.give('4,0,0>4,0,4;4,0,4>0,0,4', ''); check('the host writes two panels', m and m.count('\x1e') == 1, m)
G.execute('clear() put(0, 0, 4, 0, "Wood") put(4, 4, 0, 4, "Wood")'); r = g.take(m); check('the one that is there is left alone, the other is built', r.startswith('OK|') and g.state().count('Q') == 3 and g.state().count('P') == 4 and not list(g.BAD.values()), (r, g.state()))
G.execute('clear() ' + SQUARE + ' put(4, 4, 9, 4, "Wood")'); g.take('FENCEFIX||4,0,4>9,0,4'); check('a panel too many goes, with the post nobody else uses', g.state() == h.state(), g.state())
r = g.take('FENCEFIX||0,0,4>0,0,0'); check('... never one with a gate', r == 'OK|FENCEFIX|0' and g.state() == h.state(), r)
for bad in ('FENCEFIX|x\x1dy\x1dz|', 'FENCEFIX|x|a>b', 'FENCEFIX', 'FENCEFIX|||x,y', 'FENCEFIX|||1,2,3|tvPos=sx'):
    r = g.take(bad); check('damaged message: ' + repr(bad[:24]), g.state() == h.state(), r)
print('%d / %d' % (ok, n)); sys.exit(0 if ok == n else 1)
