#!/usr/bin/env bash
# ship-checks.sh: the live checks for %trunk on a fleet ship, after
# scripts/fleet-deploy.sh. See TESTING.md.
#
#   scripts/ship-checks.sh <pier> <url>
#   scripts/ship-checks.sh ~/fleet/piers/rud http://localhost:8136
#
#   version  /~/scry/trunk/version.json answers the worktree's wire
#   gens     +trunk!test-push, test-guest and test-mnemonym, built from
#            the ship's %trunk desk as the dojo would, answer %ok
#   allow    another agent (spider, from a thread) may open, use and
#            close its own app room, which then shows in /x/guests as
#            spider/<name>, switched off; it may not change a setting
#            (AGENTS.md, "Security invariants")
#   events   that agent may watch /events/spider, and shows in /x/guests
#            switched off. It hears nothing until the owner switches it
#            on, and then a ring and never an offer. It may not watch
#            /calls or another agent's path, nor switch itself on. One
#            watch hears the switch move, and ends when the owner takes
#            the agent off the list.
#   late     the owner's session, opening /calls while a call rings, gets
#            its ring and its offer, and nothing once it is declined
#   marc     grubbery's kernel marc for %trunk-action on the ship is
#            docs/grubbery-trunk-action.hoon (needs hoon-development's
#            bridge/u; tests/lib/grubbery-marc.hoon checks the file
#            nests in action:trunk)
#
# The allow check leaves an app (spider/probe) on the trunk page with
# no rooms, so run it on a ship you reset afterwards (fleet reset <set>
# compiled). Each read is guarded by a %cu scry first: a .^ that misses
# on vere 4.6 cancels every thread on the ship. Exit 0 all passed, 1 a
# check failed, 2 the ship did not answer.
set -uo pipefail
cd "$(dirname "$0")/.."
(($# == 2)) || { sed -n '2,33p' "$0"; exit 2; }
pier=${1%/} url=${2%/}
[[ "$(cd "$pier" 2>/dev/null && pwd -P)" == "$HOME"/fleet/piers/* ]] || { echo "$pier is not a fleet pier" >&2; exit 2; }
[[ "$url" =~ ^http://(localhost|127\.0\.0\.1):[0-9]+$ ]] || { echo "$url is not localhost" >&2; exit 2; }
[[ -S "$pier/.urb/conn.sock" ]] || { echo "the ship at $pier is not running" >&2; exit 2; }
VERE=${VERE:-$(ls -d "$HOME"/software/vere-*-linux-x86_64 | sort -V | tail -1)}
U=${U:-$HOME/software/personal/hoon-development/bridge/u}
export VERE
fails=0 n=0
ok() { n=$((n + 1)); echo "ok    $*"; }
bad() { n=$((n + 1)); fails=$((fails + 1)); echo "FAIL  $*"; }

khan() { # one-line thread -> its result line, as vere prints it
  printf '%s\n' "[0 %fyrd [%base %khan-eval %noun [%ted-eval '$1']]]" |
    "$VERE" eval --jam -n 2>/dev/null |
    socat -T 120 -,ignoreeof UNIX-CONNECT:"$pier/.urb/conn.sock" 2>/dev/null |
    "$VERE" eval --cue -n 2>/dev/null | tail -1
}
HEAD='=/  m  (strand ,vase)  ;<  =bowl  bind:m  get-bowl  =/  b=path  /(scot %p our.bowl)/trunk/(scot %da now.bowl)  '
# a file of %trunk built to a vase, as the dojo builds +trunk!x: %cu first
built() { # var path
  echo "=/  p=path  (weld b $2)  ?.  .^(? %cu p)  (pure:m !>(%missing))  =/  $1  .^(vase %ca p)  "
}
# poke %trunk from this thread with an action typed by the ship's sur/trunk
poke() { # action (no quotes)
  khan "$HEAD$(built s /sur/trunk/hoon)=/  v  (slap s (ream (crip \"\`action\`$1\")))  ;<  ~  bind:m  (poke [our.bowl %trunk] [%trunk-action v])  (pure:m !>(%acked))"
}
scry() { # /x/<name> as JSON text, through the owner's session
  local jar; jar=$(mktemp); trap 'rm -f "$jar"' RETURN
  scripts/hoon-test-kit/ship-cookie.sh "$pier" "$url" "$jar" >/dev/null 2>&1 || return 0
  curl -s -m 10 -b "$jar" "$url/~/scry/trunk/$1.json"
}

# version
want=$(grep -oE '^\+\+  wire-version  [0-9]+' app/trunk.hoon | grep -oE '[0-9]+$')
got=$(scry version | python3 -I -c 'import sys,json; print(json.load(sys.stdin)["wire"])' 2>/dev/null)
[[ -n "$got" ]] || { echo "trunk did not answer /~/scry/trunk/version.json at $url" >&2; exit 2; }
[[ "$got" == "$want" ]] && ok "version: wire $got" || bad "version: wire $got, the worktree is $want"

# gens
for g in push guest mnemonym; do
  out=$(khan "$HEAD$(built g /gen/test-$g/hoon)=/  r  (slot 3 (slam (slot 3 g) !>(~)))  (pure:m !>(=(%ok q.r)))")
  if [[ "$out" == *'%noun 0]' ]]; then ok "gens: +trunk!test-$g %ok"
  else
    bad "gens: +trunk!test-$g: ${out:0:200}"
    khan "$HEAD$(built g /gen/test-$g/hoon)(pure:m !>((crip ~(ram re (sell (slot 3 (slam (slot 3 g) !>(~))))))))" | cut -c1-2000
  fi
done

# allow
acked() { [[ "$1" == '[0 %avow 0 %noun'* && "$1" != *poke-fail* ]]; }
refused() { [[ "$1" == *poke-fail* ]]; }
owner() { # one trunk action as JSON, through the owner's page route
  local jar; jar=$(mktemp); trap 'rm -f "$jar"' RETURN
  scripts/hoon-test-kit/ship-cookie.sh "$pier" "$url" "$jar" >/dev/null 2>&1 || return 1
  curl -s -m 10 -o /dev/null -w '%{http_code}' -b "$jar" -H 'Content-Type: application/json' \
    -X POST --data "$1" "$url/apps/trunk/action"
}
probe() { # spider/probe in /x/guests: "<allowed> <rooms>", or none
  scry guests | python3 -I -c '
import sys, json
for a in json.load(sys.stdin)["apps"]:
    if a["agent"] == "spider/probe":
        print(str(a["allowed"]).lower(), ",".join(a["rooms"]) or "-")
        break
else:
    print("none")' 2>/dev/null
}
is() { # what want check
  [[ "$1" == "$2" ]] && ok "allow: $3" || bad "allow: $3: spider/probe is '$1', not '$2'"
}
out=$(poke '[%set-call-mode %allow]')
refused "$out" && ok "allow: another agent may not set the call mode" ||
  bad "allow: %set-call-mode from another agent: ${out:0:200}"
out=$(poke '[%app-hosting `@t`(rap 3 ~[%spider 47 %probe]) &]')
refused "$out" && ok "allow: another agent may not switch an app on" ||
  bad "allow: %app-hosting from another agent: ${out:0:200}"
is "$(probe)" none "no app before the first open"
out=$(poke '[%app-room-open-as %probe %party]')
acked "$out" && ok "allow: another agent's first open is taken" ||
  bad "allow: %app-room-open-as from another agent: ${out:0:200}"
is "$(probe)" "false -" "the first open shows spider/probe switched off, with no room"
code=$(owner '{"app-hosting":{"agent":"spider/probe","allow":true}}')
[[ "$code" == 2* ]] && ok "allow: the owner switches spider/probe on ($code)" ||
  bad "allow: the owner's app-hosting answered ${code:-nothing}"
out=$(poke '[%app-room-open-as %probe %party]')
acked "$out" || bad "allow: the second open: ${out:0:200}"
is "$(probe)" "true party" "switched on, the open makes room party"
out=$(poke '[%app-room-close-as %probe %party]')
acked "$out" || bad "allow: the close: ${out:0:200}"
is "$(probe)" "true -" "the close removes it"

# events
sig() { # a step that has us sent this signal
  echo ";<  ~  bind:m  (poke [our.bowl %trunk] [%trunk-signal (slap s (ream (crip \"\`sig\`$1\")))])  "
}
listen() { # steps: watch /events/spider, run them, answer the facts taken
  # in got, first to last, as JSON text
  khan "$HEAD$(built s /sur/trunk/hoon)=|  got=(list @t)  ;<  ~  bind:m  (watch-our /w %trunk /events/spider)  $1(pure:m !>((flop got)))"
}
# take the next fact into got, or time out
TAKE=';<  c=cage  bind:m  ((set-timeout ,cage) ~s6 (take-fact /w))  =.  got  [(en:json:html !<(json q.c)) got]  '
NONE="${TAKE/\~s6/\~s2}"
OFF='{"access":{"allowed":false}}' ON='{"access":{"allowed":true}}'
HEARD='{"recv":{"from":"'$(curl -s -m 5 "$url/~/host")'","sig":{"ring":{"id":"probe"}}}}'
listed() { # is spider in /x/guests' listeners, and allowed
  scry guests | python3 -I -c '
import sys, json
print(next((str(a["allowed"]).lower() for a in json.load(sys.stdin)["listeners"] if a["agent"] == "spider"), "none"))' 2>/dev/null
}
facts() { # output what fact...: exactly these facts, in this order
  local out=$1 what=$2 want='[0 %avow 0 %noun'; shift 2
  local f; for f; do want+=" '$f'"; done
  [[ "$out" == "$want 0]" ]] && ok "events: $what" || bad "events: $what: ${out:0:400}"
}
silent() { # output what: the last wait timed out
  [[ "$1" == *thread-fail*timeout* ]] && ok "events: $2" || bad "events: $2: ${1:0:300}"
}
for p in /calls /events/other; do
  out=$(khan "$HEAD;<  ~  bind:m  (watch-our /w %trunk $p)  (pure:m !>(%watched))")
  [[ "$out" == '[0 %avow 1 '* && "$out" == *watch* ]] && ok "events: another agent may not watch $p" ||
    bad "events: another agent watched $p: ${out:0:200}"
done
code=$(owner '{"app-events":{"agent":"spider","allow":true}}')
[[ "$code" == 422 && "$(listed)" == none ]] && ok "events: an agent that never asked cannot be switched on" ||
  bad "events: switching on an unlisted agent answered ${code:-nothing}, spider is '$(listed)'"
facts "$(listen "$TAKE")" "a first watch is told it is off" "$OFF"
[[ "$(listed)" == false ]] && ok "events: and is listed, switched off" || bad "events: spider is '$(listed)', not off"
out=$(poke '[%app-events %spider &]')
refused "$out" && ok "events: another agent may not switch itself on" ||
  bad "events: %app-events from another agent: ${out:0:200}"
silent "$(listen "$TAKE$(sig '[%ring %probe]')$NONE")" "switched off, a ring is not heard"
# one watch, held open while the owner switches it on, off and on, then
# takes it off the list, which ends the watch
held=$(mktemp)
listen "$TAKE$TAKE$(sig '[%ring %probe]')$TAKE$TAKE$TAKE;<  ~  bind:m  ((set-timeout ,~) ~s6 (take-kick /w))  " > "$held" &
sleep 1.5
codes=
for a in true false true; do codes+="$(owner '{"app-events":{"agent":"spider","allow":'$a'}}') "; sleep 1; done
on=$(listed)
codes+=$(owner '{"app-events-forget":"spider"}')
wait $!
[[ "$codes" == "204 204 204 204" && "$on" == true ]] && ok "events: the owner's switches are taken" ||
  bad "events: the owner's switches answered $codes, spider was '$on'"
facts "$(cat "$held")" "one watch hears each switch and the ring, then is kicked" "$OFF" "$ON" "$HEARD" "$OFF" "$ON"
rm -f "$held"
[[ "$(listed)" == none ]] && ok "events: and is off the list" || bad "events: spider is still '$(listed)'"
facts "$(listen "$TAKE")" "asking again starts switched off" "$OFF"
owner '{"app-events":{"agent":"spider","allow":true}}' >/dev/null
# alone: gall may give a ring sent after an offer first
silent "$(listen "$TAKE$(sig '[%offer %probe %sdp %fpr]')$NONE")" "switched on, an offer is not heard"
long=$(printf 'a%.0s' {1..200})
silent "$(listen "$TAKE$(sig "[%hangup %$long]")$NONE")" "nor is a signal with an outsized id"
code=$(owner '{"app-events-forget":"spider"}')
[[ "$code" == 204 && "$(listed)" == none ]] || bad "events: the last forget answered ${code:-nothing}"

# late (wire 21): a channel of the owner's own, as Talon opens one
opened() { # what: the signals /calls gives a new watch in two seconds
  local jar id; jar=$(mktemp); trap 'rm -f "$jar"' RETURN; id=late-$RANDOM$RANDOM
  scripts/hoon-test-kit/ship-cookie.sh "$pier" "$url" "$jar" >/dev/null 2>&1 || return 0
  curl -s -m 10 -o /dev/null -b "$jar" -X PUT -H 'Content-Type: application/json' "$url/~/channel/$id" \
    --data '[{"id":1,"action":"subscribe","ship":"'"${us#\~}"'","app":"trunk","path":"/calls"}]'
  curl -s -m 2 -b "$jar" "$url/~/channel/$id" | python3 -I -c '
import sys, json
for l in sys.stdin:
    if l.startswith("data:"):
        r = json.loads(l[5:]).get("json", {}).get("recv")
        if r: print(json.dumps(r, separators=(",", ":"), sort_keys=True))'
  curl -s -m 10 -o /dev/null -b "$jar" -X PUT -H 'Content-Type: application/json' "$url/~/channel/$id" \
    --data '[{"id":2,"action":"delete"}]'
}
us=$(curl -s -m 5 "$url/~/host")
khan "$HEAD$(built s /sur/trunk/hoon)$(sig '[%ring %late]')$(sig '[%offer %late %sdp %fpr]')(pure:m !>(~))" >/dev/null
want='{"from":"'$us'","sig":{"ring":{"id":"late"}}}
{"from":"'$us'","sig":{"offer":{"fpr":"fpr","id":"late","sdp":"sdp"}}}'
got=$(opened)
[[ "$got" == "$want" ]] && ok "late: opening /calls while it rings gets the ring, then the offer" ||
  bad "late: opening /calls while it rings got: ${got:-nothing}"
code=$(owner '{"send":{"ship":"'"$us"'","sig":{"reject":{"id":"late","reason":"declined"}}}}')
got=$(opened)
[[ "$code" == 204 && -z "$got" ]] && ok "late: once declined, opening it gets nothing" ||
  bad "late: after the decline (${code:-nothing}) got: ${got:-nothing}"

# marc (the header comment may differ: it says where the copy came from)
code_of() { grep -v '^ *::' | sed '/^$/d'; }
if [[ -x "$U" ]]; then
  set_of=$(python3 -I -c '
import os, sys
pier = os.path.realpath(sys.argv[1]); home = os.path.expanduser("~")
for line in open(sys.argv[2]):
    f = line.split()
    if not f or f[0].startswith("#") or len(f) < 4: continue
    for s in f[3:]:
        if "=" in s: continue
        if os.path.realpath(os.path.join(home, "fleet/piers", s)) == pier:
            print(f"{f[0]}:{s}"); sys.exit()' "$pier" "$(dirname "$U")/../fleet/sets.conf")
  p=/code/mar/clay/trunk/trunk-action.hoon
  if have=$("$U" "$set_of" file "$p" 2>&1); then
    if [[ "$(code_of <<<"$have")" == "$(code_of < docs/grubbery-trunk-action.hoon)" ]]; then
      ok "marc: grubbery's $p is docs/grubbery-trunk-action.hoon"
    else bad "marc: grubbery's $p differs from docs/grubbery-trunk-action.hoon"; fi
  else
    echo "skip  marc: $p: ${have:0:200}"
  fi
else
  echo "skip  marc: no bridge/u at $U"
fi

echo "ship-checks: $((n - fails)) of $n passed"
((fails == 0))
