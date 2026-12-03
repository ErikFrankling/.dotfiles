# notify-erik: send a push notification to Erik's phone. Delivered natively
# by his T3 Code app: the T3 server on the PC sends it through FCM
# (/api/push/send, apps/server/src/erikPush.ts in the fork). A copy goes to
# his private Discord server "Agents": silent when the native push went out,
# with the usual ping when it did not. Mirrored to the self-hosted ntfy
# (homelab repo, docs/notifications.md).
# The `notify` skill says when to use it.
# Same policy as the Executor app `notify`; the limits below keep agents from
# spamming him. Rate-limited or duplicate sends exit 3: do not retry them.

server="https://ntfy.erikfrankling.duckdns.org"
topic="erik"
state="${XDG_STATE_HOME:-$HOME/.local/state}/notify-erik"
token_file="${NOTIFY_ERIK_TOKEN_FILE:-/run/secrets/ntfy-agents-token}"
discord_file="${NOTIFY_ERIK_DISCORD_FILE:-/run/secrets/discord-webhook-url}"
discord_user_file="${NOTIFY_ERIK_DISCORD_USER_FILE:-/run/secrets/discord-user-id}"
# The T3 server that holds the phone's push registration (Erik's PC).
# HTTPS through Traefik (X25519MLKEM768), not plain HTTP across the tailnet.
t3_url="${NOTIFY_ERIK_T3_URL:-https://t3code.erikfrankling.duckdns.org}"

usage() {
  cat <<'EOF'
usage: notify-erik [options] MESSAGE
       notify-erik --code CODE [options] [MESSAGE]
       notify-erik status

  -t, --title TEXT      short title (default: "Agent on <host>")
  -p, --priority P      urgent | high | normal (default) | low
      --code CODE       one-time code: pops up, "Copy" button, own budget
      --thread ID       tap opens this T3 thread (from t3_thread_list currentThreadId)
      --env ID          T3 environment of --thread (default: this machine's)
      --dictate         with --thread: the tap opens it already dictating (an answer)
      --link URL        tap opens URL instead
      --tags a,b        ntfy tags/emoji shortcodes (e.g. warning,robot)
      --markdown        render MESSAGE as Markdown
      --test            label as a test ("[TEST]" title prefix)
      --dry-run         print the request instead of sending

Limits (per machine; the Executor app has the same): urgent 4/h,
everything but codes 12/h and 40/day, codes 6 per 10 min and 30/day,
an identical notification within 15 min is dropped. Exit 3 = not sent because of a limit.
EOF
}

title="" priority="normal" code="" thread="" dictate=false env="" link="" tags="" markdown=false test=false dry=false
if [ "${1:-}" = status ]; then
  mkdir -p "$state"; touch "$state/sent"
  now=$(date +%s)
  echo "sent in the last hour: $(awk -v t=$((now - 3600)) '$1 >= t && $2 != "code"' "$state/sent" | wc -l)/12, today: $(awk -v t=$((now - 86400)) '$1 >= t && $2 != "code"' "$state/sent" | wc -l)/40"
  echo "last 5:"; tail -n 5 "$state/log" 2>/dev/null || true
  exit 0
fi
while [ $# -gt 0 ]; do
  case "$1" in
    -t | --title) title="$2"; shift 2 ;;
    -p | --priority) priority="$2"; shift 2 ;;
    --code) code="$2"; shift 2 ;;
    --thread) thread="$2"; shift 2 ;;
    --env) env="$2"; shift 2 ;;
    --dictate) dictate=true; shift ;;
    --link) link="$2"; shift 2 ;;
    --tags) tags="$2"; shift 2 ;;
    --markdown) markdown=true; shift ;;
    --test) test=true; shift ;;
    --dry-run) dry=true; shift ;;
    -h | --help) usage; exit 0 ;;
    --) shift; break ;;
    -*) echo "notify-erik: unknown option $1" >&2; usage >&2; exit 2 ;;
    *) break ;;
  esac
done
message="$*"

case "$priority" in
  urgent) prio=5 ;; high) prio=4 ;; normal) prio=3 ;; low) prio=2 ;;
  *) echo "notify-erik: priority must be urgent, high, normal or low" >&2; exit 2 ;;
esac
class="$priority"
if [ -n "$code" ]; then
  class=code prio=4
  [ -n "$title" ] || title="Code: $code"
  [ -n "$message" ] || message="One-time code $code (tap Copy)"
fi
if [ -z "$message" ]; then usage >&2; exit 2; fi
[ -n "$title" ] || title="Agent on $(hostname)"
if $test; then title="[TEST] $title"; fi
if [ ${#title} -gt 120 ] || [ ${#message} -gt 3000 ]; then
  echo "notify-erik: keep the title under 120 and the message under 3000 characters" >&2; exit 2
fi

web_link="" app_link="" app_path=""
if [ -n "$thread" ]; then
  [ -n "$env" ] || env=$(cat "$HOME/.t3/userdata/environment-id" 2>/dev/null || true)
  if [ -z "$env" ]; then echo "notify-erik: no T3 environment id; pass --env" >&2; exit 2; fi
  env_uri=$(jq -rn --arg s "$env" '$s|@uri') thread_uri=$(jq -rn --arg s "$thread" '$s|@uri')
  web_link="https://t3code.erikfrankling.duckdns.org/$env_uri/$thread_uri"
  app_link="t3code-preview://threads/$env_uri/$thread_uri"
  app_path="/threads/$env_uri/$thread_uri"
  # The fork's app starts dictation in the thread's composer on a /dictate path.
  if $dictate; then app_path="$app_path/dictate"; fi
elif [ -n "$link" ]; then
  web_link="$link" app_link="$link"
fi

# Native push in the T3 app: the main channel. The app renders it (channel by
# class, Copy button for codes) and a tap opens the thread.
push=$(jq -n --arg title "$title" --arg message "$message" --arg class "$class" \
  --arg path "$app_path" --arg url "$web_link" --arg code "$code" '
  {title: $title, message: $message, class: $class}
  + (if $path != "" then {path: $path} elif ($url | test("^https?://")) then {url: $url} else {} end)
  + (if $code != "" then {code: $code} else {} end)')

# ntfy: best-effort mirror.
body=$(jq -n --arg topic "$topic" --arg title "$title" --arg message "$message" \
  --argjson priority "$prio" --arg tags "$tags" --arg click "$app_link" --arg code "$code" \
  --argjson markdown "$markdown" --arg host "$(hostname)" '
  {topic: $topic, title: $title, message: $message, priority: $priority,
   tags: ([$tags | split(",")[] | select(. != "")] + [$host]), markdown: $markdown}
  + (if $click != "" then {click: $click} else {} end)
  + (if $code != "" then {actions: [{action: "copy", label: "Copy code", value: $code, clear: false}]} else {} end)')

# Discord: a message in his private server "Agents" (#notifications). The
# fallback when the native push did not go out: urgent, high and codes then
# @mention him, low is silent. After a native push it is a silent copy.
discord_user=$(cat "$discord_user_file" 2>/dev/null || true)
discord_json() { # $1: true when the native push went out
  jq -n --argjson native "$1" --arg title "$title" --arg message "$message" --arg class "$class" \
    --arg code "$code" --arg link "$web_link" --arg user "$discord_user" --arg host "$(hostname)" '
    ($user != "" and ($native | not) and ($class == "urgent" or $class == "high" or $class == "code")) as $mention
    | ({urgent: "🚨 ", high: "❗ ", normal: "", low: "", code: "🔑 "}[$class]) as $icon
    | {username: "Agents",
       content: ((if $mention then "<@\($user)> " else "" end) + "\($icon)**\($title)**\n\($message)"
         + (if $code != "" then "\n```\n\($code)\n```" else "" end)
         + (if $link != "" then "\n[Open thread](\($link))" else "" end)
         + "\n-# from \($host)"),
       allowed_mentions: {users: (if $mention then [$user] else [] end)},
       flags: (4 + (if $class == "low" or $native then 4096 else 0 end))}'
}

if $dry; then
  jq -n --argjson push "$push" --argjson ntfy "$body" --argjson discord "$(discord_json false)" \
    '{push: $push, ntfy: $ntfy, discord_fallback: $discord}'
  exit 0
fi

mkdir -p "$state"
exec 9>"$state/lock"
flock 9
touch "$state/sent"
now=$(date +%s)
count() { awk -v t=$((now - $1)) -v c="$2" '$1 >= t && (c == "" ? $2 != "code" : $2 == c)' "$state/sent" | wc -l; }
digest=$(printf '%s\n%s' "$title" "$message" | sha256sum | cut -c1-16)
refuse() {
  echo "notify-erik: NOT SENT: $1. Do not retry; put it in your final report instead." >&2
  echo "$(date -Iseconds) refused ($1): $title" >>"$state/log"
  exit 3
}
if awk -v t=$((now - 900)) -v d="$digest" '$1 >= t && $3 == d' "$state/sent" | grep -q .; then
  refuse "the same notification was sent in the last 15 minutes"
fi
case "$class" in
  urgent) [ "$(count 3600 urgent)" -lt 4 ] || refuse "4 urgent notifications in the last hour" ;;
  code)
    [ "$(count 600 code)" -lt 6 ] || refuse "6 codes in the last 10 minutes"
    [ "$(count 86400 code)" -lt 30 ] || refuse "30 codes in the last 24 hours"
    ;;
esac
# Codes have their own budget: Erik is waiting for them.
if [ "$class" != code ]; then
  [ "$(count 3600 "")" -lt 12 ] || refuse "12 notifications in the last hour"
  [ "$(count 86400 "")" -lt 40 ] || refuse "40 notifications in the last 24 hours"
fi

# Native only counts when the server says a device took it (an older server
# without the route must not silence the Discord fallback).
native=false
push_reply=$(curl -sS --max-time 20 -w "\n%{http_code}" -H "Content-Type: application/json" \
  -d "$push" "$t3_url/api/push/send" 2>/dev/null) || true
push_status=$(printf "%s" "$push_reply" | tail -n 1)
if [ "$push_status" = 200 ] &&
  printf "%s" "$push_reply" | sed "\$d" | jq -e ".delivered > 0" >/dev/null 2>&1; then
  native=true
fi
status=000 discord_id=""
if [ -r "$discord_file" ]; then
  discord_reply=$(curl -sS --max-time 20 -w "\n%{http_code}" -H "Content-Type: application/json" \
    -d "$(discord_json "$native")" "$(cat "$discord_file")?wait=true" 2>/dev/null) || true
  status=$(printf "%s" "$discord_reply" | tail -n 1)
  # The id lets anyone read the post back without a Discord login:
  # curl "$(cat /run/secrets/discord-webhook-url)/messages/<id>"
  discord_id=$(printf "%s" "$discord_reply" | sed "\$d" | jq -r ".id // empty" 2>/dev/null) || true
fi
if ! $native && [ "$status" != 200 ]; then
  echo "notify-erik: not delivered (T3 push answered $push_status, Discord $status)" >&2; exit 1
fi
echo "$now $class $digest" >>"$state/sent"
awk -v t=$((now - 172800)) '$1 >= t' "$state/sent" >"$state/sent.new" && mv "$state/sent.new" "$state/sent"
echo "$(date -Iseconds) sent ($class, app=$native, discord=$status ${discord_id:-}): $title" >>"$state/log"

# Best effort: a failure here does not affect delivery.
if [ -r "$token_file" ]; then
  curl -sS --max-time 10 -o /dev/null -H "Authorization: Bearer $(cat "$token_file")" \
    -H "Content-Type: application/json" -d "$body" "$server/" 2>/dev/null || true
fi
if $native; then echo "sent (T3 app)"; else echo "sent (Discord only; T3 push answered $push_status)"; fi
[ -z "$discord_id" ] || echo "discord message: $discord_id"
