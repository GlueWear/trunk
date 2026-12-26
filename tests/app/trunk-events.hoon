::  trunk-events: who hears a call, fuzzed. The whole agent is driven
::  with a made-up bowl: random runs of watches, switches, blocks,
::  signals, room messages and HTTP pokes, beside a small model that
::  says what each event must give. See TESTING.md, "Fuzzing the agent".
::
::  Each event is checked four ways: it crashes when the model says so,
::  /calls gets the updates the model names, /events/<agent> gets a copy
::  of just those that +passes, for just the agents switched on, and the
::  list of agents and the known lines are the model's. A client that
::  opens /calls late gets the rings still waiting, in order.
::
/-  trunk
/+  *test, trunk-json
/=  agent  /app/trunk
|%
+$  model
  $:  ears=(map @t ?)
      known=(set [=ship name=@t])
      bad=(set ship)
      good=(set ship)
      mode=call-mode:trunk
      mine=(set @t)
      ::  each ship's unanswered ring, by the step it came at
      late=(map ship [id=@t at=@ud offer=(unit [sdp=@t fpr=@t])])
  ==
+$  op
  $%  [%signal from=ship =sig:trunk]
      [%room from=ship msg=room-sig:trunk]
      [%act sap=path act=action:trunk]
      [%http act=action:trunk]
      [%watch from=ship sap=path to=path]
      [%wake ~]
      [%nack from=ship id=@t]
  ==
::  calls: the updates /calls must get, or ~ when the model has no view
+$  want  [crash=? calls=(unit (list update:trunk)) new=model]
++  us  ~zod
++  secret  'SECRET'
::
::  the updates an agent may hear, written out apart from +heard
++  passes
  |=  u=update:trunk
  ?|  ?=([%recv * %ring *] u)  ?=([%recv * %hangup *] u)
      ?=(%handled -.u)  ?=(%open -.u)  ?=(%shut -.u)  ?=(%on-line -.u)
  ==
::
::  the rings and offers a client gets when it opens /calls: those of
::  the last minute (six steps), oldest first
++  replay
  |=  [m=model step=@ud]
  ^-  (list update:trunk)
  =/  all
    %+  sort  ~(tap by late.m)
    |=([a=[* * at=@ud *] b=[* * at=@ud *]] (lth at.a at.b))
  %-  zing
  %+  turn  all
  |=  [who=ship id=@t at=@ud offer=(unit [sdp=@t fpr=@t])]
  ^-  (list update:trunk)
  ?:  (gth step (add at 6))  ~
  ?.  |(=(us who) =(%open mode.m) (~(has in good.m) who))  ~
  ?~  offer  ~[[%recv who %ring id]]
  ~[[%recv who %ring id] [%recv who %offer id u.offer]]
::
++  settle
  |=  [m=model who=ship id=@t]
  ^-  model
  =/  had  (~(get by late.m) who)
  ?.  &(?=(^ had) =(id id.u.had))  m
  m(late (~(del by late.m) who))
::
++  predict
  |=  [m=model step=@ud =op]
  ^-  want
  =/  no  `want`[| `~ m]
  =/  bang  `want`[& `~ m]
  ?-    -.op
      %wake  [| ~ m]
      %nack  [| `~[[%recv from.op %reject id.op 'unreachable']] m]
      %http  (predict m step [%act /eyre act.op])
  ::
      %watch
    ?:  ?=([%http-response @ ~] to.op)  no
    ?.  =(us from.op)  bang
    ?:  =(/calls to.op)  ?:(=(/eyre sap.op) no bang)
    ?:  ?=(?([%app @ ~] [%app @ @ ~]) to.op)
      ?:(=(sap.op /gall/[i.t.to.op]) no bang)
    ?.  ?=([%events @ ~] to.op)  bang
    ?.  =(sap.op /gall/[i.t.to.op])  bang
    ?:  (~(has by ears.m) i.t.to.op)  no
    [| `~ m(ears (~(put by ears.m) i.t.to.op |))]
  ::
      %signal
    =/  id
      ?-  -.sig.op
        %ring  id.sig.op  %offer  id.sig.op  %accept  id.sig.op
        %reject  id.sig.op  %hangup  id.sig.op
      ==
    ?:  (~(has in bad.m) from.op)  no
    ?:  (gth (met 3 id) 128)  no
    ?:  ?&  ?=(%ring -.sig.op)
            =(%allow mode.m)
            !=(us from.op)
            !(~(has in good.m) from.op)
        ==
      no
    =/  had  (~(get by late.m) from.op)
    =/  same  &(?=(^ had) =(id id.u.had) (lte step (add at.u.had 6)))
    :+  |  `~[[%recv from.op sig.op]]
    ?-    -.sig.op
        %accept  m
        ?(%reject %hangup)  (settle m from.op id)
        %ring
      ?:  same  m
      m(late (~(put by late.m) from.op [id step ~]))
        %offer
      ?.  same  m
      m(late (~(put by late.m) from.op [id at:(need had) `+>.sig.op]))
    ==
  ::
      %room
    ?:  =(us from.op)  no
    =*  msg  msg.op
    ::  a ship blocked while on our line still leaves its roster, and
    ::  one the owner asked for a line after blocking it can still
    ::  answer, on /calls alone
    ?:  ?=(?(%left %grant %deny) -.msg)  [| ~ m]
    ?:  (~(has in bad.m) from.op)  no
    ?+    -.msg  [| ~ m]
        %announce
      ?:  |((gth (met 3 name.msg) 256) (gth (met 3 sfu-base.msg) 256))  no
      =/  title  ?:((gth (met 3 title.msg) 256) '' title.msg)
      :+  |  `~[[%open from.op name.msg title listen.msg sfu-base.msg]]
      m(known (~(put in known.m) [from.op name.msg]))
    ::
        %shut
      ?.  (~(has in known.m) [from.op name.msg])  no
      :+  |  `~[[%shut from.op name.msg]]
      m(known (~(del in known.m) [from.op name.msg]))
    ::
        %on-line
      ?.  (~(has in known.m) [from.op name.msg])  no
      ?:  (gth ~(wyt in who.msg) 256)  no
      [| `~[[%on-line from.op name.msg who.msg]] m]
    ==
  ::
      %act
    ?.  =(/eyre sap.op)  bang
    =*  act  act.op
    ?+    -.act  [| ~ m]
        %app-events
      ?.  (~(has by ears.m) agent.act)  bang
      [| `~ m(ears (~(put by ears.m) agent.act allow.act))]
    ::
        %app-events-forget
      [| `~ m(ears (~(del by ears.m) agent.act))]
    ::
        %send
      ?+  -.sig.act  no
        %accept  [| `~[[%handled id.sig.act]] (settle m ship.act id.sig.act)]
        %reject  [| `~[[%handled id.sig.act]] (settle m ship.act id.sig.act)]
        %hangup  [| `~[[%handled id.sig.act]] (settle m ship.act id.sig.act)]
      ==
    ::
        %block
      =/  gone  (skim ~(tap in known.m) |=([s=ship @t] =(s ship.act)))
      =/  new
        %=  m
          bad    (~(put in bad.m) ship.act)
          good   (~(del in good.m) ship.act)
          known  (~(dif in known.m) (silt gone))
          late   (~(del by late.m) ship.act)
        ==
      :+  |
        :-  ~
        :-  [%policy mode.new good.new bad.new]
        (turn gone |=([s=ship n=@t] [%shut s n]))
      new
    ::
        %unblock
      =/  new  m(bad (~(del in bad.m) ship.act))
      [| `~[[%policy mode.new good.new bad.new]] new]
    ::
        %allow
      =/  new  m(good (~(put in good.m) ship.act))
      [| `~[[%policy mode.new good.new bad.new]] new]
    ::
        %set-call-mode
      =/  new  m(mode mode.act)
      [| `~[[%policy mode.new good.new bad.new]] new]
    ::
        %open-room
      :+  |  `~[[%open us name.act title.act | '']]
      m(mine (~(put in mine.m) name.act))
    ::
        %close-room
      ?.  (~(has in mine.m) name.act)  no
      [| `~[[%shut us name.act]] m(mine (~(del in mine.m) name.act))]
    ==
  ==
::
::  +gen: the op at one step. Every choice is a hash of the seed, the
::  step and a name, so a failure's seed and step are all it takes to
::  see it again.
::  Seeds over 100 only ring, settle and open /calls, among few ships
::  and ids, so that a client often arrives while something rings.
++  gen
  |=  [seed=@ step=@]
  ^-  op
  ?:((gth seed 100) (gen-late seed step) (gen-any seed step))
::
++  gen-late
  |=  [seed=@ step=@]
  ^-  op
  =/  roll  |=([salt=@t n=@] (mod (shax (jam [seed step salt])) n))
  =/  from=ship  (snag (roll 'from' 4) `(list ship)`~[~nec ~nec ~bus ~zod])
  =/  id=@t  (snag (roll 'id' 6) `(list @t)`~['c1' 'c1' 'c1' 'c1' 'c1' 'c2'])
  =/  sdp  (cat 3 secret (scot %ud step))
  ?+  (roll 'op' 20)  [%watch us /eyre /calls]
    %0   [%signal from %ring id]
    %1   [%signal from %ring id]
    %2   [%signal from %ring id]
    %3   [%signal from %ring id]
    %4   [%signal from %offer id sdp secret]
    %5   [%signal from %offer id sdp secret]
    %6   [%signal from %offer id sdp secret]
    %7   [%signal from %offer id sdp secret]
    %8   [%signal from %hangup id]
    %9   [%signal from ?:(=(0 (roll 'end' 2)) [%reject id 'no'] [%accept id sdp secret])]
    %10  [%act /eyre %send from ?:(=(0 (roll 'end' 2)) [%accept id sdp secret] [%hangup id])]
    %11  [%act /eyre %send from ?:(=(0 (roll 'end' 2)) [%reject id 'no'] [%ring id])]
    %12  [%act /eyre ?:(=(0 (roll 'who' 2)) [%block ~nec] [%unblock ~nec])]
    %13  [%act /eyre ?:(=(0 (roll 'who' 2)) [%allow ~nec] [%unblock ~nec])]
    %14  [%act /eyre %set-call-mode ?:(=(0 (roll 'who' 2)) %allow %open)]
  ==
::
++  gen-any
  |=  [seed=@ step=@]
  ^-  op
  =/  roll  |=([salt=@t n=@] (mod (shax (jam [seed step salt])) n))
  =/  from=ship
    (snag (roll 'from' 6) `(list ship)`~[~nec ~bus ~wes ~nec ~bus ~zod])
  =/  peer=ship
    (snag (roll 'peer' 3) `(list ship)`~[~nec ~bus ~wes])
  =/  big  |=(salt=@t (fil 3 (add 127 (roll salt 3)) 'a'))
  =/  long  |=(salt=@t (fil 3 (add 255 (roll salt 3)) 'a'))
  =/  id=@t
    (snag (roll 'id' 6) `(list @t)`~['c1' 'c2' '' 'a"b\\c' 'ü' (big 'big')])
  =/  name=@t
    (snag (roll 'name' 6) `(list @t)`~['a' 'b' 'x"y' '' 'a' 'b'])
  =/  ear=@tas
    (snag (roll 'ear' 3) `(list @tas)`~[%hall %grubbery %spider])
  =/  yes  =(0 (roll 'yes' 2))
  =/  sig=sig:trunk
    ?+  (roll 'sig' 5)  [%hangup id]
      %0  [%ring id]
      %1  [%offer id secret secret]
      %2  [%accept id secret secret]
      %3  [%reject id secret]
    ==
  =/  act=action:trunk
    ?+  (roll 'act' 16)  [%app-events ear yes]
      %0   [%block peer]
      %1   [%unblock peer]
      %2   [%unblock peer]
      %3   [%allow peer]
      %4   [%set-call-mode ?:(yes %open %allow)]
      %5   [%set-call-mode %open]
      %6   [%send peer sig]
      %7   [%send peer sig]
      %8   [%open-room name 'mine' (silt ~[~nec ~bus]) ~]
      %9   [%close-room name]
      %10  [%app-events-forget ear]
      %11  [%who-is-on us name]
      %13  [%join-room peer name]
      %12  [%enter-room us name]
    ==
  =/  who=(set ship)
    ?.  =(0 (roll 'crowd' 2))  (silt (scag (roll 'who' 3) `(list ship)`~[~nec ~bus]))
    (silt (gulf 1 (add 255 (roll 'who' 3))))
  =/  msg=room-sig:trunk
    ?+  (roll 'msg' 18)  [%announce name 'title' yes 'https://calls.example']
      %0   [%shut name]
      %1   [%shut name]
      %2   [%on-line name who]
      %3   [%on-line name who]
      %4   [%on-line name who]
      %5   [%announce name (long 'l') yes '']
      %6   [%announce (long 'l') 'title' yes '']
      %7   [%announce name 'title' yes (long 'l')]
      %8   [%entered name]
      %9   [%entered name]
      %10  [%left name]
      %11  [%grant name 'https://evil.example' secret]
      %12  [%deny name secret]
      %13  [%present name 3]
      %14  [%link name secret 9]
      %15  [%access-state name ~ ~ ~]
      %16  [%who name]
    ==
  ?+  (roll 'op' 24)  [%signal from sig]
    %0   [%watch us /gall/[ear] /events/[ear]]
    %1   [%watch us /gall/[ear] /events/[ear]]
    %2   [%watch us /gall/[ear] /events/hall]
    %3   ?:(yes [%watch us /gall/[ear] /calls] [%watch us /eyre /events/[ear]])
    %4   [%watch from /gall/[ear] /events/[ear]]
    %5   [%act /gall/[ear] act]
    %6   [%act /eyre act]
    %7   [%act /eyre act]
    %8   [%act /eyre act]
    %9   [%act /eyre act]
    %10  ?:(?=(?(%app-events %app-events-forget %block %send) -.act) [%http act] [%act /eyre act])
    %11  [%wake ~]
    %12  [%nack peer id]
    %13  [%room from msg]
    %14  [%room from msg]
    %15  [%room from msg]
    %16  [%room from msg]
    %17  [%room from msg]
    %18  [%watch us /gall/[ear] ?:(yes /app/[ear] /app/hall)]
    %19  [%watch us /gall/[ear] ?:(yes /app/[ear]/x /app/hall/x)]
    %20  [%watch from /eyre /http-response/eid]
  ==
::
::  the page's JSON for the few actions +gen sends by HTTP
++  to-json
  |=  act=action:trunk
  ^-  json
  =,  enjs:format
  ?+  -.act  ~
    %app-events  (frond 'app-events' (pairs ~[agent+s+agent.act allow+b+allow.act]))
    %app-events-forget  (frond 'app-events-forget' s+agent.act)
    %block  (frond 'block' s+(scot %p ship.act))
      %send
    =/  sig  +.sig.act
    %+  frond  'send'
    %-  pairs
    :~  ship+s+(scot %p ship.act)
        :-  'sig'
        %+  frond  -.sig.act
        ?-  -.sig.act
          %ring    (pairs ~[id+s+id.sig.act])
          %hangup  (pairs ~[id+s+id.sig.act])
          %reject  (pairs ~[id+s+id.sig.act reason+s+reason.sig.act])
          %offer   (pairs ~[id+s+id.sig.act sdp+s+sdp.sig.act fpr+s+fpr.sig.act])
          %accept  (pairs ~[id+s+id.sig.act sdp+s+sdp.sig.act fpr+s+fpr.sig.act])
        ==
    ==
  ==
::
++  bowl-of
  |=  [step=@ src=ship sap=path]
  =|  =bowl:gall
  bowl(our us, src src, sap sap, dap %trunk, now (add ~2026.1.1 (mul step ~s10)))
::
::  +play: one event into the agent, or ~ if it crashed. An HTTP
::  action's crash is a 422 with no change, and counts as one here.
++  play
  |=  [ag=agent:gall step=@ =op]
  ^-  (unit (quip card:agent:gall agent:gall))
  =/  run
    |=  t=(trap (quip card:agent:gall agent:gall))
    ^-  (unit (quip card:agent:gall agent:gall))
    =/  r  (mule t)
    ?:(?=(%| -.r) ~ `p.r)
  ?-    -.op
      %signal
    %-  run  |.
    (~(on-poke ag (bowl-of step from.op /ames)) %trunk-signal !>(sig.op))
      %room
    %-  run  |.
    (~(on-poke ag (bowl-of step from.op /ames)) %trunk-room !>(msg.op))
      %act
    %-  run  |.
    (~(on-poke ag (bowl-of step us sap.op)) %trunk-action !>(act.op))
      %watch
    (run |.((~(on-watch ag (bowl-of step from.op sap.op)) to.op)))
      %wake
    %-  run  |.
    (~(on-arvo ag (bowl-of step us /)) /presence [%behn %wake ~])
      %nack
    %-  run  |.
    %+  ~(on-agent ag (bowl-of step us /))
      /relay/(scot %p from.op)/(scot %t id.op)
    [%poke-ack `~[leaf+"no"]]
      %http
    =|  req=inbound-request:eyre
    =.  authenticated.req  &
    =.  method.request.req  %'POST'
    =.  url.request.req  '/apps/trunk/action'
    =.  header-list.request.req  ~[['content-type' 'application/json']]
    =.  body.request.req  `(as-octs:mimes:html (en:json:html (to-json act.op)))
    =/  r
      %-  run  |.
      %+  ~(on-poke ag (bowl-of step us /eyre))
        %handle-http-request
      !>([eid=~.eid req=req])
    ?~  r  ~
    =/  cards=(list card:agent:gall)  -.u.r
    =/  code
      |-  ^-  @ud
      ?~  cards  0
      ?.  ?=([%give %fact * %http-response-header *] i.cards)
        $(cards t.cards)
      status-code:!<(response-header:http q.cage.p.i.cards)
    ?:(=(422 code) ~ ?>(=(204 code) r))
  ==
::
::  what an event gave: the updates on /calls, each agent's facts as
::  text, the facts for a new watch alone, the updates for one, and the
::  kicks
+$  gave
  [calls=(list update:trunk) heard=(list [@ta @t]) mine=(list @t) late=(list update:trunk) kicks=(list path)]
::
++  sift
  |=  cards=(list card:agent:gall)
  ^-  gave
  =|  g=gave
  |-
  ?~  cards  g
  =*  c  i.cards
  ?:  ?=([%give %kick *] c)
    $(cards t.cards, kicks.g (weld (skim paths.p.c |=(p=path ?=([%events *] p))) kicks.g))
  ?.  ?=([%give %fact *] c)  $(cards t.cards)
  =*  k  cage.p.c
  ?:  =(~[/calls] paths.p.c)
    $(cards t.cards, calls.g [!<(update:trunk q.k) calls.g])
  ?:  &(=(~ paths.p.c) =(%trunk-update p.k))
    $(cards t.cards, late.g (snoc late.g !<(update:trunk q.k)))
  ?.  =(%json p.k)
    ::  nothing on /events in any other shape
    ?<  (lien paths.p.c |=(p=path ?=([%events *] p)))
    $(cards t.cards)
  =/  txt  (en:json:html !<(json q.k))
  ?~  paths.p.c  $(cards t.cards, mine.g [txt mine.g])
  %=    $
      cards  t.cards
      heard.g
    %+  weld  heard.g
    (turn paths.p.c |=(p=path ?>(?=([%events @ ~] p) [i.t.p txt])))
  ==
::
++  access  |=(on=? ?:(on '{"access":{"allowed":true}}' '{"access":{"allowed":false}}'))
::  the owner's action in an op, if it is one
++  act-of
  |=  =op
  ^-  (unit action:trunk)
  ?+  -.op  ~
    %http  `act.op
    %act   `act.op
  ==
::
::  +judge: what is wrong with one event, or ~
++  judge
  |=  [m=model step=@ud =op w=want out=(unit (quip card:agent:gall agent:gall))]
  ^-  (list @tas)
  ?~  out  ?:(crash.w ~ ~[%crashed])
  ?:  crash.w  ~[%should-crash]
  =/  g  (sift -.u.out)
  =/  on  (murn ~(tap by ears.m) |=([a=@t y=?] ?.(y ~ `a)))
  =/  copies=(list [@ta @t])
    %-  zing
    %+  turn  (skim calls.g passes)
    |=  u=update:trunk
    ^-  (list [@ta @t])
    =/  t  (en:json:html (update-to-json:trunk-json u))
    (turn on |=(a=@t [a t]))
  =/  act  (act-of op)
  =/  said=(list [@ta @t])
    ?.  ?=([~ %app-events *] act)  ~
    ~[[agent.u.act (access allow.u.act)]]
  =/  told=(list @t)
    ?.  ?=([%watch * * %events @ ~] op)  ~
    ~[(access (~(gut by ears.m) i.t.to.op |))]
  =/  late=(list update:trunk)
    ?.  ?=([%watch * * %calls ~] op)  ~
    (replay m step)
  =/  cut=(list path)
    ?.  ?=([~ %app-events-forget *] act)  ~
    ~[/events/[agent.u.act]]
  =/  peek
    |*  [=path a=mold]
    !<(a q:(need (need (~(on-peek +.u.out (bowl-of 0 us /eyre)) path))))
  =/  ears
    =/  j  (peek /x/guests json)
    ?>  ?=([%o *] j)
    =/  l  (~(got by p.j) 'listeners')
    %-  ~(gas by *(map @t ?))
    ((ar (ot agent+so allowed+bo ~)):dejs:format l)
  =/  odd  |=([ok=? t=@tas] ^-((list @tas) ?:(ok ~ ~[t])))
  =/  same  |=([a=(list *) b=(list *)] =((sort a dor) (sort b dor)))
  ;:  weld
    (odd ?~(calls.w & (same u.calls.w calls.g)) %calls)
    (odd (same (weld said copies) heard.g) %heard)
    (odd =(told mine.g) %told)
    (odd =(late late.g) %late)
    (odd =(cut kicks.g) %kicks)
    (odd =(ears ears.new.w) %list)
    (odd =(known.new.w ~(key by (peek /x/lines lines:trunk))) %known)
    (odd !(lien heard.g |=([* t=@t] ?=(^ (find (trip secret) (trip t))))) %leak)
  ==
::
::  +walk: one run. Answers what went wrong first, and how often each
::  thing worth testing happened, so a run that tests nothing shows.
+$  tally  (map @tas @ud)
++  walk
  |=  [seed=@ steps=@]
  ^-  [tang tally]
  =/  ag=agent:gall  +:~(on-init agent (bowl-of 0 us /))
  =|  m=model
  =.  mode.m  %open
  =|  tal=tally
  =/  n  0
  |-
  ?:  =(n steps)  [~ tal]
  =/  op  (gen seed n)
  =/  w  (predict m n op)
  =/  out  (play ag n op)
  =/  bad  (judge m n op w out)
  ?^  bad
    [~[leaf+"seed {<seed>} step {<n>}: {<bad>} {<op>}" leaf+"{<m>}"] tal]
  =.  tal
    =/  what=@tas
      ?~  out  %refused
      =/  g  (sift -.u.out)
      ?:  (lien late.g |=(u=update:trunk ?=([%recv * %offer *] u)))  %late
      ?:(=(~ heard.g) %quiet %heard)
    (~(put by tal) what +((~(gut by tal) what 0)))
  $(n +(n), m new.w, ag ?~(out ag +.u.out))
::
++  test-fuzz-events
  =/  runs
    %+  turn  (weld (gulf 1 24) (gulf 101 112))
    |=(seed=@ (walk seed 200))
  =/  sum
    |=  key=@tas
    (roll (turn runs |=([* t=tally] (~(gut by t) key 0))) add)
  %+  weld  `tang`(zing (turn runs |=([t=tang *] t)))
  ::  the runs must reach what they are for
  %+  expect-eq  !>([& & & &])
  !>  :*  (gth (sum %heard) 150)  (gth (sum %refused) 100)
          (gth (sum %quiet) 300)  (gth (sum %late) 30)
      ==
::
::  the list's cap, which random runs of three agents never reach
++  test-list-cap
  =/  watch
    |=  [ag=agent:gall a=@t]
    (play ag 1 [%watch us /gall/[a] /events/[a]])
  =/  ag=agent:gall  +:~(on-init agent (bowl-of 0 us /))
  =.  ag
    %+  roll  (gulf 1 64)
    |=  [n=@ a=_ag]
    +:(need (watch a (cat 3 'app' (scot %ud n))))
  =/  freed
    +:(need (play ag 2 [%act /eyre %app-events-forget 'app7']))
  ;:  weld
    (expect-eq !>(&) !>(=(~ (watch ag 'more'))))
    (expect-eq !>(|) !>(=(~ (watch ag 'app7'))))
    (expect-eq !>(|) !>(=(~ (watch freed 'more'))))
  ==
::
::  the caps on rings kept for a late client: sixteen ships and 64 KB,
::  but always one the owner allows. Blocking a caller ends its ring.
++  test-waiting
  =/  ag=agent:gall  +:~(on-init agent (bowl-of 0 us /))
  =/  do  |=([a=agent:gall =op] ^-(agent:gall +:(need (play a 1 op))))
  =/  late
    |=  a=agent:gall
    late:(sift -:(need (play a 2 [%watch us /eyre /calls])))
  =/  ring  |=([a=agent:gall who=@] (do a [%signal `@p`who %ring 'c1']))
  =/  full=agent:gall
    (roll (gulf 1.001 1.016) |=([who=@ a=_ag] (ring a who)))
  =/  more  (ring full 1.017)
  =/  ally  (ring (do full [%act /eyre %allow `@p`1.017]) 1.017)
  =/  again  (do full [%signal `@p`1.001 %ring 'c2'])
  ::  a hangup sent while blocked is not heard, so a block ends the ring
  =/  freed
    =/  shut  (do (ring ag 1.001) [%act /eyre %block `@p`1.001])
    (do shut [%act /eyre %unblock `@p`1.001])
  =/  offer
    |=  size=@
    =/  sdp  (fil 3 (sub size 3) 'a')
    (lent (late (do (ring ag 1.001) [%signal `@p`1.001 %offer 'c1' sdp 'fpr'])))
  ;:  weld
    (expect-eq !>(16) !>((lent (late full))))
    (expect-eq !>(16) !>((lent (late more))))
    (expect-eq !>(17) !>((lent (late ally))))
    %+  expect-eq  !>(&)
    !>((lien (late again) |=(u=update:trunk =(u [%recv `@p`1.001 %ring 'c2']))))
    (expect-eq !>(2) !>((offer 65.536)))
    (expect-eq !>(1) !>((offer 65.537)))
    (expect-eq !>(0) !>((lent (late freed))))
  ==
::
::  a line bound to a group: when its roster moves, +on-agent tells
::  /calls the line is open, and agents hear it. The runs above have no
::  %groups to read, so this one event runs in a mock that answers.
++  test-group-roster-heard
  =/  ag=agent:gall  +:~(on-init agent (bowl-of 0 us /))
  =/  do  |=([a=agent:gall =op] ^-(agent:gall +:(need (play a 1 op))))
  =.  ag  (do ag [%watch us /gall/hall /events/hall])
  =.  ag  (do ag [%act /eyre %app-events 'hall' &])
  =.  ag  (do ag [%act /eyre %open-room 'a' 'mine' (silt ~[~nec]) ~])
  =.  ag  (do ag [%act /eyre %bind-room 'a' `[us 'g']])
  =/  groups=json
    (need (de:json:html '{"~zod/g":{"seats":{"~nec":{},"~bus":{}}}}'))
  =/  scry
    |=  [ref=* pax=*]
    ^-  (unit (unit))
    =/  =path  ;;(path pax)
    ?:  ?=([@ @ @ @ %v2 %groups %json ~] path)  ``groups
    ?>  ?=([@ @ @ @ %v2 %groups @ %g %json ~] path)
    ``(~(got by ?>(?=(%o -.groups) p.groups)) '~zod/g')
  =/  run
    |.  ^-  (quip card:agent:gall agent:gall)
    (~(on-agent ag (bowl-of 2 us /)) /groups-mirror [%watch-ack ~])
  =/  ton  (mock [run %9 2 %0 1] scry)
  ?.  ?=(%0 -.ton)  ~[leaf+"the group event did not finish: {<-.ton>}"]
  =/  out
    !<((quip card:agent:gall agent:gall) [-:!>(*(quip card:agent:gall agent:gall)) p.ton])
  =/  g  (sift -.out)
  =/  open=update:trunk  [%open us 'a' 'mine' | '']
  ;:  weld
    (expect-eq !>(`(list update:trunk)`~[open]) !>(calls.g))
    %+  expect-eq
      !>(`(list [@ta @t])`~[[%hall (en:json:html (update-to-json:trunk-json open))]])
    !>(heard.g)
  ==
--
