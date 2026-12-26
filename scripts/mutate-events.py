#!/usr/bin/env python3
"""Break the code that says who hears a call, one fault at a time, and
see whether tests/app/trunk-events.hoon or tests/lib/trunk-json.hoon
notices. No ship.

    scripts/mutate-events.py [--list] [--only TEXT] [-j JOBS]

The faults are hoon-mutate.py's own, each one-line guard deleted, both
on the arms in REGIONS, and the hand-written ones in HAND. One that does
not build or times out is listed as such and never counts as caught.
Exits 1 when a mutant survives. TESTING.md names the ones that should.
"""
import argparse, importlib.util, os, re, signal, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
spec = importlib.util.spec_from_file_location('hm', 'scripts/hoon-test-kit/hoon-mutate.py')
hm = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hm)

APP, LIB = 'app/trunk.hoon', 'lib/trunk-json.hoon'
# (file, first line, the line that ends it): the code under test
REGIONS = [
    (APP, r'^  =;  out=\(quip card _this\)$', r'^  \?\+    mark  \(on-poke:def'),
    (APP, r'^        %app-events$', r'^    ::  policy edits'),
    (APP, r'^      %trunk-signal$', r'^    ::  a device whose app is asleep'),
    (APP, r'^        %announce$', r'^        %grant$|^    ::$'),
    (APP, r'^        %shut$', r'^    ::$'),
    (APP, r'^        %on-line$', r'^    ::$'),
    (APP, r'^      \[%events @ ~\]$', r'^  ==$'),
    (APP, r'^\+\+  may-ring$', r'^::  \+roles-of'),
    (APP, r'^\+\+  keep-ring$', r'^::  \+roles-of'),
    (APP, r'^\+\+  overhear$', r'^::  \+room-wire'),
    (LIB, r'^\+\+  heard$', r'^::  \+guests-to-json'),
]
WRAP = '  =;  out=(quip card _this)  [(overhear:hc -.out) +.out]\n'
PLAIN = '  =;  out=(quip card _this)  out\n'
# (file, name, old, new, which match): faults no operator makes
HAND = [
    (APP, 'on-poke copies nothing', '[(overhear:hc -.out) +.out]\n  ?+    mark', 'out\n  ?+    mark', 0),
    (APP, 'on-agent copies nothing', WRAP, PLAIN, 0),
    (APP, 'on-arvo copies nothing', WRAP, PLAIN, 1),
    (APP, 'HTTP actions copied twice', '?:  =(%handle-http-request mark)  out', '?:  |  out', 0),
    (APP, 'a new agent starts switched on', '(put by listeners.state) i.t.path %.n)', '(put by listeners.state) i.t.path %.y)', 0),
    (APP, 'a new agent is not listed', '    this(listeners.state (~(put by listeners.state) i.t.path %.n))', '    this', 0),
    (APP, 'a watch switches the agent off', '    ?^  allowed  this\n', '', 0),
    (APP, 'the switch is told but not kept', 'this(listeners.state (~(put by listeners.state) agent.act allow.act))', 'this', 0),
    (APP, 'the switch is told backwards', '(access-to-json:trunk-json allow.act)', '(access-to-json:trunk-json !allow.act)', 0),
    (APP, 'the switch is told to the wrong path', 'heard-fact:hc ~[/events/[agent.act]]', 'heard-fact:hc ~[/events/hall]', 0),
    (APP, 'forget kicks nobody', ':-  ~[[%give %kick ~[/events/[agent.act]] ~]]', ':-  ~', 0),
    (APP, 'forget kicks the wrong path', '%kick ~[/events/[agent.act]]', '%kick ~[/events/hall]', 0),
    (APP, 'forget kicks but keeps the agent', 'this(listeners.state (~(del by listeners.state) agent.act))', 'this', 0),
    (APP, 'the cap is one more', '++  listener-cap  64', '++  listener-cap  65', 0),
    (APP, 'the cap is one less', '++  listener-cap  64', '++  listener-cap  63', 0),
    (APP, 'the roster cap is one more', ' roster-cap)  `this\n      ?.  (~(has by known', ' +(roster-cap))  `this\n      ?.  (~(has by known', 0),
    (APP, 'the id cap is one more', '        id-cap:trunk-push\n      `this\n    ::  The mode', '        +(id-cap:trunk-push)\n      `this\n    ::  The mode', 0),
    (APP, 'the id cap is one less', '        id-cap:trunk-push\n      `this\n    ::  The mode', '        (dec id-cap:trunk-push)\n      `this\n    ::  The mode', 0),
    (APP, 'a ring is never refused', '            !(may-ring:hc src.bowl)\n', '            |\n', 0),
    (APP, 'the mode refuses more than rings', '    ?:  ?&  ?=(%ring -.sig)\n', '    ?:  ?&  &\n', 0),
    (APP, 'a signal says who it is from', '[%recv src.bowl sig])]\n    pushed', '[%recv our.bowl sig])]\n    pushed', 0),
    (APP, 'every listed agent hears', '?.(allowed ~ `/events/[agent])', '`/events/[agent]', 0),
    (APP, 'only the first agent hears', '~[card (heard-fact paths u.jon)]', '~[card (heard-fact (scag 1 `(list path)`paths) u.jon)]', 0),
    (APP, 'the owner misses what agents hear', '~[card (heard-fact paths u.jon)]', '~[(heard-fact paths u.jon)]', 0),
    (APP, 'the copy goes to every watcher of nothing', 'heard-fact paths u.jon', 'heard-fact ~ u.jon', 0),
    (APP, 'a signal keeps no ring', '    =.  waiting.state  (keep-ring:hc src.bowl sig)\n', '', 0),
    (APP, 'answering keeps the ring', "(drop-ring:hc waiting.state ship.act u.settled)", 'waiting.state', 0),
    (APP, 'a block keeps the ring', '        waiting.state  (~(del by waiting.state) ship.act)\n', '', 0),
    (APP, 'a late client gets nothing', '[waiting-cards:hc this]', '`this', 0),
    (APP, 'every watcher gets the ring again', '[%give %fact ~ %trunk-update', '[%give %fact ~[/calls] %trunk-update', 0),
    (APP, 'the offer comes without its ring', "  :-  (give [%ring id])\n  ?~(offer ~", "  ?~(offer ~", 0),
    (APP, 'the ring comes without its offer', '?~(offer ~ ~[(give [%offer id u.offer])])', '~', 0),
    (APP, 'a late ring ignores the policy', '&((still-rings at) (may-ring from))', '(still-rings at)', 0),
    (APP, 'a late ring never ends', '&((still-rings at) (may-ring from))', '(may-ring from)', 0),
    (APP, 'an old ring is not dropped', "(skim ~(tap by waiting.state) |=([* id=@t at=@da *] (still-rings at)))", '~(tap by waiting.state)', 0),
    (APP, 'a late ring names us', '[%recv from sig])]\n  :-', '[%recv our.bowl sig])]\n  :-', 0),
    (APP, 'one more ring is kept', '++  waiting-cap  16', '++  waiting-cap  17', 0),
    (APP, 'one fewer ring is kept', '++  waiting-cap  16', '++  waiting-cap  15', 0),
    (APP, 'a bigger offer is kept', '++  offer-cap  65.536', '++  offer-cap  65.537', 0),
    (APP, 'a full offer is not kept', '++  offer-cap  65.536', '++  offer-cap  65.535', 0),
    (LIB, 'accepts are heard', '?=(?(%ring %hangup) -.sig.u)', '?=(?(%ring %hangup %accept) -.sig.u)', 0),
    (LIB, 'offers are heard', '?=(?(%ring %hangup) -.sig.u)', '?=(?(%ring %hangup %offer) -.sig.u)', 0),
    (LIB, 'rejects are heard', '?=(?(%ring %hangup) -.sig.u)', '?=(?(%ring %hangup %reject) -.sig.u)', 0),
    (LIB, 'hangups are not heard', '?=(?(%ring %hangup) -.sig.u)', '?=(%ring -.sig.u)', 0),
    (LIB, 'rings are not heard', '?=(?(%ring %hangup) -.sig.u)', '?=(%hangup -.sig.u)', 0),
    (LIB, 'tickets are heard', '?(%handled %open %shut %on-line)  `', '?(%handled %open %shut %on-line %ticket)  `', 0),
    (LIB, 'policies are heard', '?(%handled %open %shut %on-line)  `', '?(%handled %open %shut %on-line %policy)  `', 0),
    (LIB, 'lines opening is not heard', '?(%handled %open %shut %on-line)  `', '?(%handled %shut %on-line)  `', 0),
    (LIB, 'lines closing is not heard', '?(%handled %open %shut %on-line)  `', '?(%handled %open %on-line)  `', 0),
    (LIB, 'who is on is not heard', '?(%handled %open %shut %on-line)  `', '?(%handled %open %shut)  `', 0),
    (LIB, 'handled is not heard', '?(%handled %open %shut %on-line)  `', '?(%open %shut %on-line)  `', 0),
    (LIB, 'the page sees the switch backwards', '[%allowed b+on]', '[%allowed b+!on]', 0),
]
SUITES = [['scripts/agent-offline.sh', 'tests/app/trunk-events.hoon'],
          ['python3', 'scripts/hoon-test-kit/offline-test.py', 'tests/lib/trunk-json.hoon']]


def guard(lines):
    """a one-line guard deleted: ?> x, or ?: x `this"""
    for n, line in enumerate(lines):
        if re.match(r'\s+(\?>  |\?[:.]  .*  `this$)', line):
            yield n, f'no guard {line.strip()[:60]}', {n: None}


def spans():
    """the 0-indexed lines of every region, by file"""
    out = {APP: set(), LIB: set()}
    for path, a, b in REGIONS:
        lines = open(path).read().split('\n')
        starts = [i for i, l in enumerate(lines) if re.search(a, l)]
        # a room message's arms come after the poke's own actions
        room = next(i for i, l in enumerate(lines) if '%trunk-room$' == l.strip() + '$') if path == APP else 0
        if re.search(r'%(announce|shut|on-line)\$', a):
            starts = [i for i in starts if i > room]
        if not starts:
            sys.exit(f'{path}: nothing matches {a}')
        end = next(i for i in range(starts[0] + 1, len(lines)) if re.search(b, lines[i]))
        out[path] |= set(range(starts[0], end))
    return out


def mutants():
    where = spans()
    ops = [f for n, f in hm.MENU.items() if n != 'wide'] + [guard]  # conjunct has wide
    for path in (APP, LIB):
        text = open(path).read()
        lines = text.splitlines(keepends=True)
        for op in ops:
            for n, what, edit in op(lines):
                if n in where[path]:
                    new = [edit.get(i, l) for i, l in enumerate(lines)]
                    yield path, f'{n + 1} {what}', ''.join(l for l in new if l is not None)
        for p, what, old, new, nth in HAND:
            if p != path:
                continue
            at = -1
            for _ in range(nth + 1):
                at = text.find(old, at + 1)
                if at < 0:
                    sys.exit(f'{path}: no place for "{what}"')
            yield path, what, text[:at] + new + text[at + len(old):]


def judge(path=None, text=None, limit=150):
    env = dict(os.environ)
    with tempfile.TemporaryDirectory() as t:
        if text is not None:
            f = f'{t}/{os.path.basename(path)}'
            open(f, 'w').write(text)
            env['AGENT' if path == APP else 'OFFLINE_LIB_trunk_json'] = f
        for cmd in SUITES if path != APP else SUITES[:1]:
            p = subprocess.Popen(cmd, env=env, text=True, start_new_session=True,
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            try:
                out = p.communicate(timeout=limit)[0]
            except subprocess.TimeoutExpired:
                os.killpg(p.pid, signal.SIGKILL)
                p.communicate()
                return 'TIMED OUT'
            if not re.search(r'^\d+ passed', out, re.M) or '0 passed, 0 failed' in out:
                return 'no build'
            if p.returncode:
                return 'caught'
    return 'SURVIVED'


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--list', action='store_true', help='name the mutants and stop')
    ap.add_argument('--only', default='', help='mutants whose name holds this text')
    ap.add_argument('-j', type=int, default=max(1, os.cpu_count() * 3 // 4), help='how many at a time')
    a = ap.parse_args()
    todo = [m for m in mutants() if a.only in m[1]]
    if a.list:
        for path, what, _ in todo:
            print(path, what)
        return print(len(todo), 'mutants')
    clean = judge(LIB, open(LIB).read())
    if clean != 'SURVIVED':
        sys.exit(f'the suites do not pass as things stand: {clean}')
    tally = {}
    with ThreadPoolExecutor(a.j) as pool:
        for (path, what, _), got in zip(todo, pool.map(lambda m: judge(m[0], m[2]), todo)):
            tally[got] = tally.get(got, 0) + 1
            if got != 'caught' or a.only:
                print(f'{got:11}{path}: {what}', flush=True)
    print(', '.join(f'{n} {k}' for k, n in sorted(tally.items())), 'of', len(todo))
    sys.exit(1 if tally.get('SURVIVED') else 0)


main()
