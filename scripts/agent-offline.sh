#!/usr/bin/env bash
# agent-offline.sh: run a suite in tests/app through vere eval, with no
# ship. Such a suite drives the whole agent, whose /* files (the pages)
# offline-test.py cannot build, so each becomes an empty cord here.
#
#   scripts/agent-offline.sh tests/app/trunk-events.hoon [test-arm ...]
#   AGENT=/tmp/mutant.hoon scripts/agent-offline.sh ...   another agent
set -euo pipefail
cd "$(dirname "$0")/.."
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
python3 - "${AGENT:-app/trunk.hoon}" "$t/trunk.hoon" <<'P'
import re, sys
rune = re.compile(r'^/\*  (\S+) .*\n', re.M)
s = open(sys.argv[1]).read()
stubs = ''.join(f"++  {n}  ''\n" for n in rune.findall(s))
s = rune.sub('', s)
i = s.index('\n|%\n') + 1  # the agent's first core
open(sys.argv[2], 'w').write(f'{s[:i]}|%\n{stubs}--\n{s[i:]}')
P
sed "s|^FILES=\"|&$t/trunk.hoon=app/trunk.hoon |" hoon-test.conf > "$t/conf"
HOON_TEST_CONF=$t/conf python3 scripts/hoon-test-kit/offline-test.py "$@"
