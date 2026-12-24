#!/bin/zsh
# A stand-in for Claude Code inside a bed machine, as Varnick sees it: the command line a pane starts it with, the hooks of
# `--settings` run with the input Claude Code gives them, a transcript where Claude Code writes one, `--session-id` refused for a
# conversation that exists and `--resume` for one that doesn't. No login, no network. Installed as ~/.local/bin/claude.
#
# What it is told at its prompt:
#   work S      works S seconds, then replies
#   long N      prints N lines
#   ask         a permission dialog (answer y or n)
#   question    an AskUserQuestion dialog (answer with any line)
#   apierror    ends the turn on an API error
#   spin        prints until ctrl-c
#   clear [S]   /clear (S seconds later): a new conversation in the same pane
#   die         exits 1
#   lost S      after S seconds prints an error and exits 1, with nothing kept of the message
#   sit         takes the message and keeps nothing of it, staying at its prompt
#   away M      as the first message: its transcript is kept outside ~/.claude, as with CLAUDE_CONFIG_DIR; M is the message
#   forget M    as the first message: no transcript is kept at all; M is the message
#   /exit       runs the SessionEnd hook and exits, as the user asking; ctrl-d at its prompt does the same
#   busy        takes the message and stays mid-turn, still reading its prompt
#   serve       replies and leaves a command running in the background
#   renew       /clear, with a message already in the new conversation's transcript
#   twice       /clear, a title for the new conversation, and /clear again
#   back NAME   /clear, /resume of the conversation just left, /rename NAME, and /clear again
#   tool S NAME JSON   S seconds later, calls Varnick's MCP tool NAME with those arguments, in the background
#   anything    works 2 s, replies "reply to: <text>"
#
# For the scenario: ~/standin/input/<pane>.log holds every line it was given, ~/standin/starts.log one line per start.

case "$1" in
  --version|-v) print "2.1.319 (Claude Code)"; exit 0 ;;
  auth) print '{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty"}'; exit 0 ;;
  mcp|plugin|doctor|update|install) exit 0 ;;
esac

settings='{}' mcp='{}' session='' resume='' prompt=''
while (( $# )); do
  case "$1" in
    # Varnick's own questions to Claude (session titles) are not answered.
    -p|--print|--input-format|--output-format) exit 1 ;;
    --settings) settings="$2"; shift 2 ;;
    --session-id) session="$2"; shift 2 ;;
    --resume) resume="$2"; shift 2 ;;
    --mcp-config) mcp="$2"; shift 2 ;;
    --plugin-dir|--channels|--agent|--append-system-prompt|--permission-mode) shift 2 ;;
    --) prompt="$2"; break ;;
    *) shift ;;
  esac
done

home="$HOME/standin"
mkdir -p "$home/input"
pane="${VARNICK_PANE_ID:-none}"
folder="$HOME/.claude/projects/${PWD//[^a-zA-Z0-9]/-}"
mkdir -p "$folder"

if [[ -n "$resume" ]]; then
  session="$resume"
  if [[ ! -s "$folder/$session.jsonl" ]]; then
    print "No conversation found with session ID: $session"
    print "$(date +%s) $pane refused-resume $session $$" >> "$home/starts.log"
    exit 1
  fi
  source_word=resume
else
  [[ -n "$session" ]] || session="$(uuidgen | tr 'A-Z' 'a-z')"
  if [[ -s "$folder/$session.jsonl" ]]; then
    print "Error: Session ID $session is already in use."
    print "$(date +%s) $pane refused-session-id $session $$" >> "$home/starts.log"
    exit 1
  fi
  source_word=startup
fi
[[ "$prompt" == "away "* ]] && { folder="$HOME/elsewhere/projects/${PWD//[^a-zA-Z0-9]/-}"; mkdir -p "$folder"; }
transcript="$folder/$session.jsonl"
print "$(date +%s) $pane $source_word $session $$" >> "$home/starts.log"

now() { date -u +%Y-%m-%dT%H:%M:%S.000Z }

# hook EVENT VALUE [KEY=JSON...]: every command of the event whose matcher takes VALUE, as Claude Code runs them.
hook() {
  local event="$1" value="$2"; shift 2
  local input command pair
  input=$(jq -cn --arg s "$session" --arg t "$transcript" --arg c "$PWD" --arg e "$event" \
    '{session_id:$s, transcript_path:$t, cwd:$c, hook_event_name:$e}')
  for pair in "$@"; do input=$(print -r -- "$input" | jq -c --arg k "${pair%%=*}" --argjson v "${pair#*=}" '.[$k]=$v'); done
  print -r -- "$settings" | jq -r --arg e "$event" --arg v "$value" \
    '.hooks[$e][]? | .matcher as $m | select($m == null or $m == "" or ($v | test($m))) | .hooks[].command' |
  while IFS= read -r command; do print -r -- "$input" | /bin/sh -c "$command" >/dev/null 2>&1; done
}

entry() { print -r -- "$1" >> "$transcript" }
[[ "$prompt" == "forget "* ]] && entry() { : }

user_entry() {
  entry "$(jq -cn --arg s "$session" --arg c "$PWD" --arg t "$(now)" --arg x "$1" \
    '{type:"user", origin:{kind:"human"}, sessionId:$s, cwd:$c, timestamp:$t, message:{role:"user", content:$x}}')"
}

reply() {
  entry "$(jq -cn --arg s "$session" --arg c "$PWD" --arg t "$(now)" --arg x "$1" \
    '{type:"assistant", sessionId:$s, cwd:$c, timestamp:$t, message:{role:"assistant", model:"claude-opus-5-6",
      content:[{type:"text", text:$x}], usage:{input_tokens:1000, cache_creation_input_tokens:0, cache_read_input_tokens:2000, output_tokens:50}}}')"
  print -r -- "⏺ $1"
}

interrupted=0
trap 'interrupted=1' INT

work() {
  local i
  for (( i = 0; i < $1 * 5; i++ )); do
    (( interrupted )) && return 1
    print -n "\r✻ Working… ($(( i / 5 ))s)   "
    sleep 0.2
  done
  print -n "\r\e[K"
}

# tool NAME ARGUMENTS: one call to the `varnick` MCP server the pane was started with; the reply goes to ~/standin/tool.log.
tool() {
  local server
  server=$(print -r -- "$mcp" | jq -r '.mcpServers.varnick | [.command] + (.args // []) | @sh')
  {
    print -r -- '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"standin","version":"1"}}}'
    print -r -- '{"jsonrpc":"2.0","method":"notifications/initialized"}'
    jq -cn --arg n "$1" --argjson a "$2" '{jsonrpc:"2.0", id:2, method:"tools/call", params:{name:$n, arguments:$a}}'
    sleep 8
  } | eval "$server" >> "$home/tool.log" 2>&1
}

stop_turn() { hook Stop "" 'stop_hook_active=false' 'background_tasks=[]' }

turn() {
  local text="$1" words=(${=1}) answer
  interrupted=0
  if [[ "${words[1]}" == clear ]]; then
    [[ -n "${words[2]}" ]] && sleep "${words[2]}"
    session="$(uuidgen | tr 'A-Z' 'a-z')"; transcript="$folder/$session.jsonl"
    print "\e[2J\e[H(conversation cleared)"
    hook SessionStart clear 'source="clear"'
    return
  fi
  if [[ "$text" == renew ]]; then
    turn clear
    user_entry "after the clear"
    return
  fi
  if [[ "$text" == twice ]]; then
    turn clear
    entry "$(jq -cn --arg s "$session" '{type:"ai-title", aiTitle:"Bed title between", sessionId:$s}')"
    sleep 0.8
    turn clear
    return
  fi
  if [[ "${words[1]}" == back ]]; then
    local left="$session"
    turn clear
    sleep 0.8
    session="$left"; transcript="$folder/$session.jsonl"
    hook SessionStart resume 'source="resume"'
    entry "$(jq -cn --arg s "$session" --arg n "${words[2,-1]}" '{type:"custom-title", customTitle:$n, sessionId:$s}')"
    sleep 1.2
    turn clear
    return
  fi
  [[ "$text" == die ]] && exit 1
  if [[ "${words[1]}" == lost ]]; then
    sleep "${words[2]:-0}"
    print "Error: the bed lost its way"
    exit 1
  fi
  [[ "$text" == sit ]] && return
  if [[ "$text" == /exit ]]; then
    hook SessionEnd prompt_input_exit 'reason="prompt_input_exit"'
    exit 0
  fi
  hook UserPromptSubmit "" "prompt=$(jq -cn --arg x "$text" '$x')"
  user_entry "$text"
  print -n "\e]0;✳ ${text[1,40]}\a"
  [[ "${words[1]}" == (away|forget) ]] && words=(${words[2,-1]})
  case "${words[1]}" in
    busy) return ;;
    serve)
      reply "started the server"
      hook Stop "" 'stop_hook_active=false' 'background_tasks=[{"id":"b1","type":"shell","status":"running","description":"sleep 600","command":"sleep 600"}]'
      return ;;
    work) work "${words[2]:-5}" && reply "worked ${words[2]:-5} seconds" ;;
    long)
      local i
      for (( i = 1; i <= ${words[2]:-200}; i++ )); do print "line $i of ${words[2]:-200} of a long reply, wide enough to wrap a narrow pane more than once over"; done
      reply "printed ${words[2]:-200} lines" ;;
    ask)
      print "Bash command\n  rm -rf build\nDo you want to proceed?\n  1. Yes (y)\n  2. No (n)"
      hook PermissionRequest Bash 'tool_name="Bash"' 'tool_input={"command":"rm -rf build"}'
      hook Notification permission_prompt 'notification_type="permission_prompt"'
      read -r answer
      print "$(date +%s) answered:$answer" >> "$home/input/$pane.log"
      hook PostToolBatch ""
      reply "permission answered: $answer" ;;
    question)
      print "Which one should it be?\n  1. The first\n  2. The second"
      hook PermissionRequest AskUserQuestion 'tool_name="AskUserQuestion"' 'tool_input={"questions":[]}'
      hook PreToolUse AskUserQuestion 'tool_name="AskUserQuestion"' 'tool_input={"questions":[]}'
      read -r answer
      print "$(date +%s) answered:$answer" >> "$home/input/$pane.log"
      hook PostToolUse AskUserQuestion 'tool_name="AskUserQuestion"'
      hook PostToolBatch ""
      reply "question answered: $answer" ;;
    apierror)
      work 2
      entry "$(jq -cn --arg s "$session" --arg c "$PWD" --arg t "$(now)" \
        '{type:"assistant", sessionId:$s, cwd:$c, timestamp:$t, isApiErrorMessage:true, error:"overloaded",
          message:{role:"assistant", model:"<synthetic>", content:[{type:"text", text:"API Error: 529 Overloaded"}]}}')"
      print "⎿ API Error: 529 Overloaded"
      hook StopFailure "" 'error="overloaded"'
      return ;;
    tool)
      ( sleep "${words[2]}"; tool "${words[3]}" "${(j: :)words[4,-1]}" ) >/dev/null 2>&1 &!
      reply "will call ${words[3]}" ;;
    spin)
      local n=0
      while (( ! interrupted )); do n=$(( n + 1 )); print "spin $n $pane $(date +%H:%M:%S)"; sleep 0.05; done
      reply "stopped after $n lines" ;;
    *) work 2 && reply "reply to: $text" ;;
  esac
  if (( interrupted )); then
    entry "$(jq -cn --arg s "$session" --arg t "$(now)" '{type:"user", sessionId:$s, timestamp:$t, message:{role:"user", content:[{type:"text", text:"[Request interrupted by user]"}]}}')"
    print "⎿ Interrupted"
    return
  fi
  stop_turn
}

print "Stand-in Claude Code  ·  $source_word ${session[1,8]}  ·  $PWD"
hook SessionStart "$source_word" "source=\"$source_word\""
[[ -n "${prompt// /}" ]] && turn "${prompt%% }"
while true; do
  print -n "> "
  if ! read -r line; then
    (( interrupted )) && { interrupted=0; print; continue }
    break
  fi
  print -r -- "$(date +%s) $line" >> "$home/input/$pane.log"
  [[ -n "$line" ]] && turn "$line"
done
# Out of the loop only on ctrl-d: the user ending it, as Claude Code says of it.
hook SessionEnd prompt_input_exit 'reason="prompt_input_exit"'
