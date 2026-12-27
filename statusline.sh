#!/bin/bash
# Claude Code status line
# https://github.com/voidharbor/claude-statusline
#
# Reads the JSON Claude Code pipes on stdin and prints one line:
# model | context used % | effort | git status | session cost | 5-hour usage |
# time | project folder | weather
# A part with no data is left out. Needs bash and jq, and curl for the weather.

# Weather is the only network call (wttr.in, location guessed from your IP).
# Set this to 0, or run with STATUSLINE_WEATHER=0, to turn it off.
SHOW_WEATHER="${STATUSLINE_WEATHER:-1}"

input=$(cat)

# Homebrew folders, so jq is found no matter how Claude Code was started
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
# decimal points, not commas, whatever the system language is
export LC_NUMERIC=C

if ! command -v jq >/dev/null 2>&1; then
  echo "statusline: jq not found, install jq"
  exit 0
fi

# Claude Code's settings folder
conf_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"

# ---- colors (bright + bold for high contrast on dark backgrounds) ----
c_reset="\033[0m"
c_model="\033[1;96m"   # bright cyan
c_ctx="\033[1;93m"     # bright yellow
c_effort="\033[1;95m"  # bright magenta
c_git_clean="\033[1;92m"  # bright green
c_git_dirty="\033[1;91m"  # bright red
c_time="\033[1;94m"    # bright blue
c_proj="\033[1;97m"    # bright white
c_block="\033[1;38;5;214m"  # bright orange (5h usage window)
c_cost="\033[1;92m"    # bright green (session $)
c_wx="\033[1;96m"      # bright cyan (weather)

# cache folder for the weather and the saved usage numbers
cache_dir="$conf_dir/.statusline-cache"
mkdir -p "$cache_dir" 2>/dev/null
# age_secs FILE -> prints file age in seconds (or a huge number if missing)
# portable: GNU stat (Linux/WSL) first, then BSD stat (macOS)
age_secs() {
  local m; m=$(stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null) || { echo 999999; return; }
  case "$m" in ''|*[!0-9]*) echo 999999; return;; esac
  echo $(( $(date +%s) - m ))
}

# ---- 1. model ----
model=$(echo "$input" | jq -r '.model.display_name // "unknown"')

# ---- 2. context/token usage ----
# Prefer the pre-calculated used_percentage; fall back to computing it from
# raw token counts if that's all that's present; omit entirely if neither is.
used_pct=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
if [ -z "$used_pct" ]; then
  total_input=$(echo "$input" | jq -r '.context_window.total_input_tokens // empty')
  window_size=$(echo "$input" | jq -r '.context_window.context_window_size // empty')
  if [ -n "$total_input" ] && [ -n "$window_size" ] && [ "$window_size" != "0" ]; then
    used_pct=$(awk -v a="$total_input" -v b="$window_size" 'BEGIN{printf "%.0f", (a/b)*100}')
  fi
fi
if [ -n "$used_pct" ]; then
  used_pct_int=$(printf "%.0f" "$used_pct")
  ctx_str="ctx ${used_pct_int}%"
else
  ctx_str=""
fi

# ---- 3. effort level ----
# Live session effort (if the model exposes it) takes priority; otherwise
# fall back to the effortLevel configured in settings.json.
effort=$(echo "$input" | jq -r '.effort.level // empty')
if [ -z "$effort" ] && [ -f "$conf_dir/settings.json" ]; then
  effort=$(jq -r '.effortLevel // empty' "$conf_dir/settings.json" 2>/dev/null)
fi

# ---- 4. git status ----
cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // empty')
git_str=""
if [ -n "$cwd" ] && [ -d "$cwd" ]; then
  if git -C "$cwd" --no-optional-locks rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    if [ -n "$(git -C "$cwd" --no-optional-locks status --porcelain 2>/dev/null)" ]; then
      git_str="dirty"
      git_color="$c_git_dirty"
      git_marker="\xE2\x9C\x8E"  # ✎
    else
      git_str="clean"
      git_color="$c_git_clean"
      git_marker="\xE2\x9C\x93"  # ✓
    fi
  fi
fi

# ---- 5. current time (HH:MM) ----
time_str=$(date "+%H:%M")

# ---- 6. project folder ----
project=$(basename "$cwd" 2>/dev/null)
[ -z "$project" ] && project="~"

# ---- 7. session cost (straight from Claude Code's payload) ----
# Claude Code sends the running session cost as .cost.total_cost_usd.
# Fall back to a couple of alternate key spellings.
sess_cost=$(echo "$input" | jq -r '.cost.total_cost_usd // .cost.total_cost // .total_cost_usd // empty')
cost_str=""
if [ -n "$sess_cost" ]; then
  cost_str=$(awk -v c="$sess_cost" 'BEGIN{printf "$%.2f sess", c}')
fi

# ---- 8. 5-hour usage window (from Claude Code's rate_limits) ----
# The payload carries .rate_limits.five_hour.{used_percentage,resets_at}: the
# plan's own percent, not an estimate. Left out when Claude Code does not send it.
block5=""
fh_pct=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty')
fh_reset=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty')
if [ -n "$fh_pct" ]; then
  block5="5h ${fh_pct}%"
  if [ -n "$fh_reset" ] && [ "$fh_reset" -gt 0 ] 2>/dev/null; then
    # BSD date (macOS) takes -r SECONDS, GNU date (Linux) takes -d @SECONDS
    reset_clock=$( { date -r "$fh_reset" "+%-I:%M%p" 2>/dev/null || date -d "@$fh_reset" "+%-I:%M%p" 2>/dev/null; } | tr '[:upper:]' '[:lower:]')
    mins=$(( (fh_reset - $(date +%s)) / 60 ))
    [ -n "$reset_clock" ] && block5="${block5} · resets ${reset_clock}"
    [ "$mins" -gt 0 ] && block5="${block5} (${mins}m)"
  fi
fi

# ---- 8b. save the plan's usage numbers (5-hour and weekly) to a file ----
# Other scripts can read this file, for example a long unattended run that
# stops itself at a set weekly percent.
rl=$(echo "$input" | jq -c '.rate_limits // empty' 2>/dev/null)
if [ -n "$rl" ] && [ "$rl" != "null" ]; then
  printf '%s\n' "$rl" > "$cache_dir/rate_limits.json.$$" 2>/dev/null \
    && mv -f "$cache_dir/rate_limits.json.$$" "$cache_dir/rate_limits.json" 2>/dev/null
fi

# ---- 9. weather (network, cached 30 min) ----
# Location auto-detected by IP via wttr.in; shows condition emoji + temp.
weather=""
wx_cache="$cache_dir/weather"
wx_try="$cache_dir/weather.try"
if [ "$SHOW_WEATHER" != "0" ]; then
  wx_age=$(age_secs "$wx_cache")
  # a failed fetch is retried at most every 5 minutes, so a wttr.in outage
  # cannot stall every redraw
  if [ "$wx_age" -ge 1800 ] && [ "$(age_secs "$wx_try")" -ge 300 ]; then
    : > "$wx_try" 2>/dev/null
    wx=$(curl -s --max-time 3 "https://wttr.in/?format=%c%t" 2>/dev/null | tr -d '[:space:]')
    # only accept a sane, non-error result (contains a degree sign)
    if [ -n "$wx" ] && printf '%s' "$wx" | grep -q '°'; then
      printf '%s' "$wx" > "$wx_cache" 2>/dev/null
      wx_age=0
    fi
  fi
  # show the saved reading, unless it is more than 6 hours old
  [ "$wx_age" -lt 21600 ] && weather=$(cat "$wx_cache" 2>/dev/null)
fi

# ---- assemble ----
out=""
out="${out}${c_model}\xF0\x9F\xA4\x96 ${model}${c_reset}"   # 🤖 model

if [ -n "$ctx_str" ]; then
  out="${out}  \xE2\x94\x82  ${c_ctx}\xF0\x9F\x93\x8A ${ctx_str}${c_reset}"  # 📊 ctx
fi

if [ -n "$effort" ]; then
  out="${out}  \xE2\x94\x82  ${c_effort}\xE2\x9A\xA1 ${effort}${c_reset}"  # ⚡ effort
fi

if [ -n "$git_str" ]; then
  out="${out}  \xE2\x94\x82  ${git_color}${git_marker} ${git_str}${c_reset}"
fi

if [ -n "$cost_str" ]; then
  out="${out}  \xE2\x94\x82  ${c_cost}\xF0\x9F\x92\xB5 ${cost_str}${c_reset}"  # 💵 session cost
fi

if [ -n "$block5" ]; then
  out="${out}  \xE2\x94\x82  ${c_block}\xE2\x8F\xB3 ${block5}${c_reset}"  # ⏳ 5h window
fi

out="${out}  \xE2\x94\x82  ${c_time}\xF0\x9F\x95\x92 ${time_str}${c_reset}"  # 🕒 time
out="${out}  \xE2\x94\x82  ${c_proj}\xF0\x9F\x93\x81 ${project}${c_reset}"   # 📁 project

if [ -n "$weather" ]; then
  out="${out}  \xE2\x94\x82  ${c_wx}${weather}${c_reset}"  # weather
fi

printf "%b\n" "$out"
