# Hearing calls through trunk

Since wire 20, an app on a ship can hear the ship's calls: who is ringing, when a call is settled, and which party lines are open and who is on them. A smart home app can flash the lights when somebody rings, or show who is on a party line. The app cannot answer, place or join a call this way. The owner switches each app on first.

This page is for app developers. To host calls of your own, see `docs/guest-seats.md`. To put a notice on the owner's phone, see `docs/notifications.md`.

## Ask

Check that trunk runs and that its wire is 20 or later, as `docs/notifications.md` ("Check that trunk can take it") shows. An older trunk nacks the watch.

Then watch `/events/<agent>` on your own ship's `%trunk`, where `<agent>` is your agent's own name:

```hoon
[%pass /calls %agent [our.bowl %trunk] %watch /events/[dap.bowl]]
```

The watch is how you ask. The first one puts your agent on the trunk page (`/apps/trunk`), under "Apps that hear calls", switched off. Trunk admits only the agent the path names, as gall reports it. It lists at most 64 agents, and nacks the watch of a new one after that.

## What you get

Every fact has the mark `%json`. The first one says where you stand, and it comes again whenever the owner moves the switch:

```jsonc
{"access": {"allowed": false}}
```

Keep the watch while you are switched off. Trunk does not kick it, and events start as soon as the owner switches you on. These are the events, in the shapes `/calls` uses:

| Fact | Meaning |
|---|---|
| `{"recv":{"from":"~zod","sig":{"ring":{"id":i}}}}` | `~zod` is calling. The owner's call policy has already let the ring through. |
| `{"recv":{"from":"~zod","sig":{"hangup":{"id":i}}}}` | `~zod` hung up, or gave up before anyone answered. |
| `{"handled":i}` | The owner answered, declined or hung up call `i`, on some device. It does not say which. |
| `{"open":{"from":"~zod","name":n,"title":t,"listen":false,"sfu-base":b}}` | `~zod` has a party line open to the owner. It can come again for a line you know. `from` is the owner's ship for a line of their own. |
| `{"shut":{"from":"~zod","name":n}}` | That line closed, or the owner is no longer on its roster. |
| `{"on-line":{"from":"~zod","name":n,"who":["~bus"]}}` | Who is on that line now. |

Things to allow for:

- **Ignore a `hangup` or `handled` whose id you did not see ring.** Any ship can send a hangup, and `handled` also comes when the owner ends a call they placed.
- **You cannot tell that the owner is on a 1:1 call.** `handled` is the same for a call answered and one declined, and a call the owner places shows nothing until it ends.
- **Nothing is replayed.** You hear what happens after you watch and are switched on. A ring can also end with no fact at all, if the caller's ship drops off, so give each ring a timeout of your own.
- **`on-line` is the whole list each time.** A line's host sends it when somebody joins or leaves, and it also comes when one of the owner's clients asks, so it can repeat.
- **Ignore facts you do not know.** Later wires may add some.

## What you never get

Call offers and answers, which show IP addresses. Tickets, invites and links, which let their holder into a call. The owner's call policy, and who may join or speak on a line. `+heard` in `lib/trunk-json.hoon` is the list of what passes, and anything it does not name is withheld.

## Grubbery apps

Every grubbery app reaches trunk as the one agent `%grubbery`, so they share `/events/grubbery` and one switch. Which grubbery apps may read it is grubbery's to enforce, and the trunk page tells the owner so. There is no new poke, so grubbery's copy of trunk's marc needs no change.

## The owner's side

The switch is an owner's action, which no agent may send:

```jsonc
{"app-events": {"agent": "my-app", "allow": true}}
```

`/~/scry/trunk/guests.json` lists the agents that asked: `"listeners": [{"agent": "my-app", "allowed": false}]`.
