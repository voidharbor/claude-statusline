#!/bin/bash
# Installs the Claude Code status line from this repo.
#
#   bash install.sh               install, or update to the newest copy
#   bash install.sh --uninstall   take it out again
#
# Run it from a clone, or pipe it from curl (then it downloads statusline.sh).
# It copies statusline.sh into Claude Code's settings folder and points the
# statusLine entry in settings.json at it. Anything it replaces is kept beside
# the original with a .bak-DATE ending.

set -u

REPO_RAW="https://raw.githubusercontent.com/voidharbor/claude-statusline/main"

# same Homebrew folders the status line itself looks in
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

CONF="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
DEST="$CONF/statusline.sh"
SETTINGS="$CONF/settings.json"
STAMP=$(date +%Y%m%d-%H%M%S)

say()  { printf '%s\n' "$*"; }
fail() { printf 'install: %s\n' "$*" >&2; exit 1; }

# The command Claude Code will run. Short form for the usual folder.
if [ "$CONF" = "$HOME/.claude" ]; then
  CMD='bash ~/.claude/statusline.sh'
else
  CMD=$(printf 'bash %q' "$DEST")
fi

# write_settings FILTER [jq options]: run a jq filter over settings.json,
# keep the old file as settings.json.bak-DATE, then write the result in place
# (through a symlink, if settings.json is one).
write_settings() {
  local filter="$1"; shift
  local tmp="$SETTINGS.tmp.$$"
  if ! jq ${1+"$@"} "$filter" "$SETTINGS" > "$tmp" 2>/dev/null \
     || ! jq -e 'type == "object"' "$tmp" >/dev/null 2>&1; then
    rm -f "$tmp"; return 1
  fi
  if ! cp -p "$SETTINGS" "$SETTINGS.bak-$STAMP" || ! cat "$tmp" > "$SETTINGS"; then
    rm -f "$tmp"; return 1
  fi
  rm -f "$tmp"
}

# ---- uninstall ----
if [ "${1:-}" = "--uninstall" ]; then
  if [ -s "$SETTINGS" ]; then
    if ! command -v jq >/dev/null 2>&1; then
      say "jq is not installed, so $SETTINGS was left alone."
      say "Delete its \"statusLine\" entry by hand."
    else
      cur=$(jq -r '.statusLine.command // empty' "$SETTINGS" 2>/dev/null)
      if [ "$cur" = "$CMD" ]; then
        write_settings 'del(.statusLine)' || fail "could not edit $SETTINGS, nothing was removed"
        say "Took the statusLine entry out of $SETTINGS"
        say "  (the file as it was: $SETTINGS.bak-$STAMP)"
      elif [ -n "$cur" ]; then
        say "Left $SETTINGS alone, its status line is a different command:"
        say "  $cur"
      fi
    fi
  fi
  rm -f "$DEST"
  rm -rf "$CONF/.statusline-cache"
  say "Removed $DEST and its cache folder."
  exit 0
fi

[ -n "${1:-}" ] && fail "unknown option: $1 (the only option is --uninstall)"

# ---- what it needs ----
if ! command -v jq >/dev/null 2>&1; then
  say "jq is not installed. The status line uses it to read what Claude Code sends."
  case "$(uname -s)" in
    Darwin) say "Install it with:  brew install jq     (needs Homebrew, https://brew.sh)" ;;
    *)      say "Install it with:  sudo apt install jq     (or your system's package manager)" ;;
  esac
  say "Then run this installer again. Nothing was changed."
  exit 1
fi

mkdir -p "$CONF" || fail "cannot create $CONF"

# ---- get statusline.sh: from beside this file in a clone, else download ----
here=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
fi
new="$DEST.new.$$"
if [ -n "$here" ] && [ -f "$here/statusline.sh" ]; then
  cp "$here/statusline.sh" "$new" || fail "cannot write to $CONF"
else
  command -v curl >/dev/null 2>&1 || fail "curl is not installed, nothing was changed"
  if ! curl -fsSL "$REPO_RAW/statusline.sh" -o "$new"; then
    rm -f "$new"
    fail "could not download $REPO_RAW/statusline.sh, nothing was changed"
  fi
fi
if ! head -n 1 "$new" | grep -q '^#!/bin/bash' || ! bash -n "$new" 2>/dev/null; then
  rm -f "$new"
  fail "the statusline.sh it got does not look right, nothing was changed"
fi

# ---- put the script in place ----
if [ -f "$DEST" ] && ! cmp -s "$new" "$DEST"; then
  cp -p "$DEST" "$DEST.bak-$STAMP" || { rm -f "$new"; fail "could not back up $DEST, nothing was changed"; }
  say "Kept the status line script you had as $DEST.bak-$STAMP"
fi
chmod +x "$new" && mv -f "$new" "$DEST" || { rm -f "$new"; fail "could not write $DEST"; }
say "Installed $DEST"

# ---- point settings.json at it ----
if [ ! -s "$SETTINGS" ]; then
  jq -n --arg c "$CMD" '{statusLine: {type: "command", command: $c}}' > "$SETTINGS" \
    || fail "could not create $SETTINGS"
  say "Created $SETTINGS"
elif ! jq -e 'type == "object"' "$SETTINGS" >/dev/null 2>&1; then
  say ""
  say "$SETTINGS could not be read as JSON, so it was left alone."
  say "The script is in place. Add this entry to that file by hand:"
  say ""
  say "  \"statusLine\": { \"type\": \"command\", \"command\": \"$CMD\" }"
  exit 1
elif jq -e --arg c "$CMD" '.statusLine.type == "command" and .statusLine.command == $c' "$SETTINGS" >/dev/null 2>&1; then
  say "$SETTINGS already points at it, left as it is."
else
  old=$(jq -c '.statusLine // empty' "$SETTINGS" 2>/dev/null)
  write_settings '.statusLine = {type: "command", command: $c}' --arg c "$CMD" \
    || fail "could not edit $SETTINGS (the script is in place, the setting is not)"
  [ -n "$old" ] && say "Replaced the status line setting you had: $old"
  say "Updated $SETTINGS"
  say "  (the file as it was: $SETTINGS.bak-$STAMP)"
fi

# ---- show one line so you can see it work ----
sample=$(jq -cn --arg d "$HOME" '{model: {display_name: "test run"}, workspace: {current_dir: $d}, context_window: {used_percentage: 12}}')
line=$(printf '%s' "$sample" | bash "$DEST" 2>&1)
say ""
if [ -n "$line" ]; then
  say "Test line:"
  say "$line"
else
  say "The script printed nothing on a test run. Try:  echo '{}' | bash $DEST"
fi
say ""
say "Done. Open a new Claude Code session to see it."
