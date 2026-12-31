#!/bin/sh
# smoke.sh — end-to-end check of buring (submit → reap → recv with cursor).
#   BIN=./target/buring scripts/smoke.sh
set -eu

BIN="${BIN:-./target/buring}"
TMP="${TMPDIR:-/tmp}/buring-smoke.$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

fail() { echo "SMOKE FAIL: $*" >&2; exit 1; }
RING="$TMP/ring"

[ -x "$BIN" ] || fail "no binary at $BIN (build: blood build buring.main -o target/buring)"

echo "[1] submit two messages, nothing delivered yet"
"$BIN" ring --ring "$RING" | grep -qx "$RING" || fail "ring path"
"$BIN" submit --ring "$RING" --from libraressa --to archivessa --subject "find: bluetooth" --body "bluetooth invented 1994, killed by wifi" | grep -q '^submitted sqe 1' || fail "submit 1"
printf 'long body from a file\nsecond line\n' > "$TMP/body.txt"
"$BIN" submit --ring "$RING" --from forgessa --to archivessa --subject "pr: #611" --body-file "$TMP/body.txt" | grep -q '^submitted sqe 2' || fail "submit 2"
"$BIN" stats --ring "$RING" > "$TMP/stats1.txt" || fail "stats before reap"
grep -q 'sq: 2 submitted, cq: 0 completed, pending: 2' "$TMP/stats1.txt" || fail "stats1: $(cat "$TMP/stats1.txt")"
[ -f "$RING/mail/archivessa.jsonl" ] && fail "reap must not have run yet"

echo "[2] reap delivers both SQEs into mailboxes and writes CQEs"
"$BIN" reap --ring "$RING" > "$TMP/reap.txt" || fail "reap"
grep -q 'delivered 1 -> archivessa' "$TMP/reap.txt" || fail "reap 1: $(cat "$TMP/reap.txt")"
grep -q 'delivered 2 -> archivessa' "$TMP/reap.txt" || fail "reap 2"
grep -q 'reaped: 2 completions' "$TMP/reap.txt" || fail "reap summary"
"$BIN" reap --ring "$RING" | grep -q 'nothing pending' || fail "second reap must be a no-op"
[ "$(wc -l < "$RING/mail/archivessa.jsonl")" -eq 2 ] || fail "mailbox must hold 2 messages"
"$BIN" stats --ring "$RING" > "$TMP/stats2.txt" || fail "stats after reap"
grep -q 'sq: 2 submitted, cq: 2 completed, pending: 0' "$TMP/stats2.txt" || fail "stats2: $(cat "$TMP/stats2.txt")"
grep -q 'archivessa.jsonl: 2 messages' "$TMP/stats2.txt" || fail "stats2 mailbox"

echo "[3] recv advances the cursor, second recv is empty"
"$BIN" recv --ring "$RING" --agent archivessa > "$TMP/recv1.txt" || fail "recv 1"
grep -q '#1 from libraressa → archivessa: find: bluetooth' "$TMP/recv1.txt" || fail "recv msg 1: $(cat "$TMP/recv1.txt")"
grep -q '#2 from forgessa → archivessa: pr: #611' "$TMP/recv1.txt" || fail "recv msg 2"
grep -q 'long body from a file' "$TMP/recv1.txt" || fail "body from file"
grep -q 'cursor 0 -> 2' "$TMP/recv1.txt" || fail "cursor advance: $(cat "$TMP/recv1.txt")"
"$BIN" recv --ring "$RING" --agent archivessa | grep -q 'no new messages for archivessa (2 total)' || fail "second recv must be empty"
"$BIN" peek --ring "$RING" --agent archivessa | grep -q '#1 from libraressa' || fail "peek"
"$BIN" recv --ring "$RING" --agent archivessa --all | grep -q '#2 from forgessa' || fail "recv --all"

echo "[4] new message after cursor: only the new one arrives"
"$BIN" submit --ring "$RING" --from chartessa --to archivessa --subject "stack: neon" --body "new card" > /dev/null
"$BIN" reap --ring "$RING" > /dev/null
"$BIN" recv --ring "$RING" --agent archivessa > "$TMP/recv2.txt" || fail "recv after new"
grep -q '#3 from chartessa' "$TMP/recv2.txt" || fail "new msg: $(cat "$TMP/recv2.txt")"
grep -q '#1 from libraressa' "$TMP/recv2.txt" && fail "old message must not repeat"
grep -q 'cursor 2 -> 3' "$TMP/recv2.txt" || fail "cursor 2->3"

echo "[5] errors are explained"
RC=0
"$BIN" submit --ring "$RING" --from a --to b > /dev/null 2> "$TMP/err" || RC=$?
[ "$RC" -eq 1 ] || fail "submit without subject exit $RC, want 1"
grep -q 'needs --from, --to and --subject' "$TMP/err" || fail "submit error: $(cat "$TMP/err")"
RC=0
"$BIN" recv --ring "$RING" > /dev/null 2> "$TMP/err2" || RC=$?
[ "$RC" -eq 1 ] || fail "recv without agent exit $RC, want 1"
grep -q 'recv needs --agent' "$TMP/err2" || fail "recv error: $(cat "$TMP/err2")"

echo "SMOKE OK (buring: submit, reap, recv cursor, peek, stats, no-op reap, errors)"
