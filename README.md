<p align="center"><img src="docs/icon.svg" width="88" height="88" alt="buring icon"></p>

<p align="center"><img src="docs/banner.svg" alt="buring" width="100%"></p>

<p align="center"><img src="docs/badge-blood.svg" alt="Blood 0.0.28"> <img src="docs/badge-version.svg" alt="version 0.1.0"> <img src="docs/badge-license.svg" alt="MIT"> <img src="docs/badge-deps.svg" alt="std only"> <img src="docs/badge-tests.svg" alt="tests green"></p>

# buring

**Agent mail with an io_uring-shaped ring: `submit` SQEs, `reap` completions, `recv` from per-agent mailboxes with a read cursor — written in Blood, zero dependencies.**

`buring` is the internal mailbox between agents (libraressa, archivessa, chartessa, forgessa…). Like io_uring, a sender does not deliver directly: it posts a **submission queue entry** (`sq.log`), a reaper turns pending SQEs into **completion queue entries** (`cq.log`) and mailbox lines (`mail/<agent>.jsonl`), and the receiver consumes messages from its cursor (`cursor/<agent>`). Everything is append-only JSONL on disk — inspectable with `cat`, no server, no Python.

## Demo

<p align="center"><img src="docs/demo.svg" alt="buring terminal demo" width="100%"></p>

<p align="center"><img src="docs/flow.svg" alt="buring pipeline" width="100%"></p>

## Build and run

```sh
blood check .
blood test
blood build buring.main -o target/buring

buring submit --from A --to B --subject S [--body TEXT | --body-file FILE] [--ring DIR]
buring reap [--ring DIR]
buring recv --agent A [--all] [--ring DIR]
buring peek --agent A [--ring DIR]
buring stats [--ring DIR]
buring ring [--ring DIR]
buring help | --version
```

Ring directory: `--ring DIR` or `$BURING_RING` or `~/.local/share/buring`.

```
<ring>/
  sq.log              submission queue (SQEs, one JSON per line)
  cq.log              completion queue (CQEs, one JSON per line)
  mail/<agent>.jsonl  delivered messages per recipient
  cursor/<agent>      read cursor (number of consumed messages)
```

### Real output

```sh
$ buring submit --from libraressa --to archivessa --subject "find: bluetooth" --body "bluetooth invented 1994, killed by wifi"
submitted sqe 1: libraressa -> archivessa (find: bluetooth)

$ buring submit --from forgessa --to archivessa --subject "pr: #611" --body-file body.txt
submitted sqe 2: forgessa -> archivessa (pr: #611)

$ buring stats
ring /tmp/ring
sq: 2 submitted, cq: 0 completed, pending: 2
agents: 0

$ buring reap
delivered 1 -> archivessa
delivered 2 -> archivessa
reaped: 2 completions

$ buring reap
reaped: nothing pending

$ buring recv --agent archivessa
── #1 from libraressa → archivessa: find: bluetooth
bluetooth invented 1994, killed by wifi
── #2 from forgessa → archivessa: pr: #611
long body from a file
second line
(2 messages, cursor 0 -> 2)

$ buring recv --agent archivessa
no new messages for archivessa (2 total)
```

## How it works

```
buring (one binary, std only)
  ├─ Sqe { id, from, to, subject, body }   @derive(std.Json), one line per record
  ├─ Cqe { id, to, status }                completion queue entry
  ├─ Msg { id, from, to, subject, body }   mailbox entry
  ├─ submit   next_id() = max id + 1, append to sq.log
  ├─ reap     completed_ids(cq.log), for each pending SQE: append Msg to mail/<to>.jsonl + Cqe
  ├─ recv     lines from cursor to total, render, advance cursor (clamped), --all ignores cursor
  ├─ peek     render all mailbox lines, cursor untouched
  └─ stats    sq/cq/pending counts + per-mailbox message counts
```

## Limits and boundaries

- Single-writer assumption: `append_line` is read-modify-`write_atomic`, so two concurrent `submit`/`reap` processes can lose one line. There is no file lock and no offset/eventfd ring; it is the *shape* of io_uring (SQ → CQ, reap, cursor), not its lock-free implementation.
- `reap` is explicit (or run from a cron/loop); there is no daemon, no notifications, no blocking `recv`.
- Delivery is at-most-once per reaper pass: if `reap` crashes between appending the mailbox line and the CQE, the next reap delivers the message again.
- One mailbox per recipient, no threads/read-receipts/attachments, bodies are plain text in JSONL (newlines escaped by JSON).
- 4 unit tests (`blood test`) + `scripts/smoke.sh` (submit → stats → reap → no-op reap → recv cursor → peek → recv --all → new message after cursor → errors).

## Provenance

Built for the Blood toolbox of this workspace: agents exchange durable notes (finds, PR links, stack cards) through a ring that mirrors io_uring's submit/reap model, with nothing but Blood and the filesystem.

## License

MIT — see [LICENSE](LICENSE).
