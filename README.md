# claude-statusline

A status line for Claude Code. One bash script that reads the JSON Claude Code sends it and
prints a colored line under the prompt.

    🤖 Fable 5.2  │  📊 ctx 23%  │  ⚡ high  │  ✓ clean  │  💵 $1.84 sess  │  ⏳ 5h 31% · resets 2:59pm (95m)  │  🕒 13:24  │  📁 my-project  │  ☀️+43°F

## What it shows

| Part | Meaning |
|---|---|
| 🤖 | Model name |
| 📊 ctx | Share of the context window in use |
| ⚡ | Effort level of the session, or `effortLevel` from settings.json when the session has none |
| ✓ clean / ✎ dirty | Whether the folder's git repo has uncommitted changes. Hidden outside a repo |
| 💵 sess | Cost of the session so far, as Claude Code reports it |
| ⏳ 5h | Percent of the 5-hour plan window used, the clock time it resets and the minutes left |
| 🕒 | Time, 24-hour |
| 📁 | Name of the folder Claude Code is working in |
| last | Weather icon and temperature for where you are |

A part is left out when Claude Code does not send its data. The 5-hour part, for example,
only appears when the session carries plan rate limits.

## Install

Needs bash and jq, and curl for the weather. Works on macOS, Linux and WSL.

    curl -fsSL https://raw.githubusercontent.com/voidharbor/claude-statusline/main/install.sh | bash

Or from a clone:

    git clone https://github.com/voidharbor/claude-statusline
    bash claude-statusline/install.sh

The installer:

1. Stops and tells you how to get jq if it is missing.
2. Copies `statusline.sh` to `~/.claude/statusline.sh`.
3. Sets `statusLine` in `~/.claude/settings.json` to run it. Every other setting stays as it
   is. jq rewrites the file with its own indentation.
4. Prints one test line.

If you already had a status line script or setting, the old one is kept next to the new one
with a `.bak-DATE` ending. Open a new Claude Code session to see the line. Run the installer
again to update.

If `CLAUDE_CONFIG_DIR` is set, that folder is used in place of `~/.claude`.

### By hand

Copy `statusline.sh` to `~/.claude/statusline.sh` and add this to `~/.claude/settings.json`:

    "statusLine": { "type": "command", "command": "bash ~/.claude/statusline.sh" }

## Weather

The weather is the only network call. Every 30 minutes the script asks wttr.in, which works
out your location from your IP address. If the request fails it waits 5 minutes before trying
again, and a reading older than 6 hours is not shown.

To turn it off, change `SHOW_WEATHER` to `0` near the top of `~/.claude/statusline.sh`, or put
`STATUSLINE_WEATHER=0` in front of the command in settings.json. Running the installer again
puts back a fresh copy of the script, so the first way has to be redone after an update.

## Files it writes

All in `~/.claude/.statusline-cache/`:

- `weather` and `weather.try`: the last reading and the time of the last attempt.
- `rate_limits.json`: the plan usage numbers from the latest redraw, copied from what Claude
  Code sent. Other scripts can read it. Nothing in this repo does.

## Remove

    bash claude-statusline/install.sh --uninstall

or without a clone:

    curl -fsSL https://raw.githubusercontent.com/voidharbor/claude-statusline/main/install.sh | bash -s -- --uninstall

This deletes the script and its cache folder and takes the `statusLine` entry out of
settings.json. Backups made at install time are left in place.

## Known limits

- Tested on Ubuntu under WSL2. An earlier copy of the script ran on macOS, and the script and
  installer both pass on bash 3.2, the version macOS ships. The installer has not been run on
  a Mac yet.
- Windows without WSL is not supported.
- The icons need a terminal font with emoji.
- The session cost is Claude Code's own figure. On a subscription plan it is what the usage
  would cost at API prices, not a charge.

## License

MIT
