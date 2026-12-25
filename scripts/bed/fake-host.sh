#!/bin/sh
# A paired Mac as this Mac sees it over ssh, for `paired_exit.py`: the forced command of a key that leads back into the same guest. It
# answers the peer requests a pane needs and nothing else. State, in ~/fakehost:
#   running  there is a session
#   lives    the seconds the next attach lasts before its claude dies
#   drop     attaching ends with the session still running, as when the link goes
#   mute     `status` gets no answer
#   slow     the seconds each `status` takes, until a session is started
#   log      one line per request
#   keys     what an attached pane typed
dir=$HOME/fakehost
req=$(printf '%s' "$SSH_ORIGINAL_COMMAND" | sed "s/.*--peer '\([^']*\)'.*/\1/" | base64 -d)
op=$(printf '%s' "$req" | jq -r .op)
echo "$(date +%T) $op$(printf '%s' "$req" | jq -r 'if .start.resume then " resume" else "" end')" >> "$dir/log"
# The asker's own protocol version: this host always speaks it.
reply() { printf '%s' "$req" | jq -c "{v: .v, ok: true} + ($1)"; }

case $op in
  hello) reply '{hello: {id: "66666666-6666-4666-8666-666666666666", name: "fakehost", address: "admin@fakehost", keepSessions: true, running: true}, paired: true}' ;;
  status)
    [ -f "$dir/mute" ] && exit 1
    [ -f "$dir/slow" ] && sleep "$(cat "$dir/slow")"
    running=false; [ -f "$dir/running" ] && running=true
    reply ". as \$r | {sessions: ([\$r.sessions[] | {key: ., value: {running: $running, clients: 1, control: \$r.by}}] | from_entries)}" ;;
  start)
    touch "$dir/running"
    rm -f "$dir/slow"
    reply 'if .start.resume then {resume: "started", folder: "/Users/admin"} else {folder: "/Users/admin"} end' ;;
  attach)
    printf 'fake claude on the other Mac\r\n'
    if [ -f "$dir/lives" ]; then
      sleep "$(cat "$dir/lives")"
      rm -f "$dir/lives" "$dir/running"
      exit 1
    fi
    stty raw -echo
    dd bs=1 of="$dir/keys" 2>/dev/null </dev/tty &
    while [ -f "$dir/running" ] && [ ! -f "$dir/drop" ]; do sleep 0.3; done
    kill $! 2>/dev/null
    stty sane ;;
  end) rm -f "$dir/running"; reply '{}' ;;
  *) printf '%s' "$req" | jq -c '{v: .v, ok: false, error: "the fake host does not do that"}' ;;
esac
