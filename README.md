# codex-auth

Manage multiple ChatGPT Codex `auth.json` profiles from the command line.

`codex-auth` is a small, practical utility for saving, switching, listing, and refreshing multiple Codex login profiles. It is vibe-coded in the best sense: built quickly, kept useful, and polished enough to share.

Current version: `0.15.10`

See [CHANGELOG.md](CHANGELOG.md) for release history.

## What it does

- Save the current Codex auth snapshot as a named profile
- Switch between saved profiles
- Give inactive profiles their own Codex homes for parallel sessions
- List each profile's home and live usage, or pick the one with the most headroom
- Optionally show a compact global session-usage footer in `list`
- Inspect historical local session statistics with `stats`
- Refresh live usage data for one or all profiles, show progress while refreshing, and then print the updated list
- Inspect saved ID/access token expiration metadata with `token-status`
- Touch one or all profiles with a minimal Codex request, save the live auth snapshot, and report whether Codex rotated the tokens
- Rotate saved OAuth tokens directly with `refresh-tokens`, without spending model usage
- Set up, list, and delete managed cron jobs that keep profile tokens rotated on a schedule
- Update the installed CLI without cloning the repository
- Add Bash completion support for common commands and saved profile names

## The golden rules of account switching

1. **Never run `codex logout` — and never run bare `codex login` to switch accounts.** Both revoke the tokens currently in `auth.json` server-side, permanently killing that account's saved profile. This is the number-one way profiles die.
2. **Log accounts in with `codex-auth add <name>`.** It stashes the live auth safely out of the way first, runs `codex login`, and saves the result as a profile — nothing gets revoked. On headless or remote machines (WSL, SSH) where the browser + localhost callback flow fails, use `codex-auth add <name> --device-auth` for the device-code flow instead. Where device-code login is not available for the account, use `codex-auth add <name> --paste-callback`: open the printed sign-in URL in a browser on any machine, sign in, then copy the URL the browser lands on (`http://127.0.0.1:1455/auth/callback?code=...&state=...`, an error page there) and paste it at the prompt, then press Enter. An ssh tunnel from the browser's machine (`ssh -N -L 1455:127.0.0.1:1455 <host>`) with plain `codex-auth add <name>` works too.
3. **Swap accounts with `codex-auth switch [name]`.** It saves the outgoing account's latest tokens back to its profile before restoring the target.
4. **Keep tokens alive with `codex-auth cron setup` (once).** Saved refresh tokens are single-use and go stale if unused for days; the cron job rotates every profile automatically, costing no model usage. Already have a codex-auth cron job? It picks up the new rotation behavior automatically — nothing to reconfigure.

Typical day-one setup:

```bash
codex-auth add work        # log in to the first account, saved as 'work'
codex-auth add personal    # log in to the second account (live auth is stashed first)
codex-auth cron setup      # keep all profiles' tokens rotated daily
codex-auth switch work     # swap between accounts at will
```

## Prerequisites

These must already exist before `codex-auth` is usable:

- Bash
- The `codex` CLI installed and working

## Installer-managed dependencies

The installer can check for and, on supported systems, best-effort install these dependencies:

- `python3` (3.8 or newer) for the utility's JSON and network helpers
- `curl` for no-clone installs and updates
- `fzf` for the nicer interactive profile picker
- Bash completion support for auto-loading completions

Notes:

- `install.sh --install-deps` currently supports Homebrew, `apt-get`, `dnf`, and `pacman`.
- The installer does **not** install the `codex` CLI for you.

## Install

### Fast install from GitHub

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Fasand/codex-auth/main/install.sh)
```

If dependencies are missing, the installer will report them and, in an interactive shell, offer to install supported ones.

### Local checkout install

```bash
./install.sh
```

This installs:

- `codex-auth` to `~/.local/bin/codex-auth`
- Bash completions to `~/.local/share/bash-completion/completions/codex-auth`

You can change the destination with `--prefix`, `--bin-dir`, `--completion-dir`, or skip completions entirely with `--skip-completions`. Both files are named `codex-auth`, so the installer refuses a `--completion-dir` that is the same directory as `--bin-dir`. `codex-auth update` reuses the completion directory you chose.

## Dependency checks

Check the current machine without installing anything:

```bash
./install.sh --check-deps
```

`--check-deps` prints a short status view with green/red indicators so you can quickly see what is available and what is missing.

Install supported dependencies non-interactively:

```bash
./install.sh --install-deps
```

Remote install plus dependency installation:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Fasand/codex-auth/main/install.sh) --install-deps
```

## Update

You have two supported update options:

1. Run the built-in updater:

```bash
codex-auth update
```

2. Re-run the install command directly:

Examples:

```bash
./install.sh
```

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Fasand/codex-auth/main/install.sh)
```

Existing installations update in place. The installer replaces each file only after copying it successfully and installs the executable last. If an update fails, fix the reported problem and retry `codex-auth update`.

### Automatic update check

Installed copies check for a new version at most once per day: the first interactive command of the day fetches the tiny `VERSION` file from the raw GitHub base (2s connect / 4s total budget) and, if a newer release exists, asks `Update now? [Y/n]`. Pressing Enter updates immediately and skips the command you were running — re-run it afterwards. Declining continues normally and stays quiet until the next day's check.

The check never runs for scripts, pipes (including piped output), or cron jobs (interactive terminals only), never in a local git checkout, and any failure — offline, timeout, missing `curl` — silently skips the check without affecting your command. Failed attempts are cached too, so an offline machine pays the timeout at most once per day.

- `CODEX_AUTH_NO_UPDATE_CHECK=1` disables the check entirely.
- `CODEX_AUTH_UPDATE_CHECK_TTL_SECONDS` overrides the once-per-day interval (default `86400`).

## Install a specific tagged version

To install a specific release, replace `main` with a retained tag such as `0.13.0`:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Fasand/codex-auth/0.13.0/install.sh) \
  --from https://raw.githubusercontent.com/Fasand/codex-auth/0.13.0
```

You can also install any other retained tag the same way:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Fasand/codex-auth/<tag>/install.sh) \
  --from https://raw.githubusercontent.com/Fasand/codex-auth/<tag>
```

For older `0.x` release lines, the repo keeps the `0.x.0` tag and the latest patch tag from that line.

## Custom sources and forks

By default, the installer downloads from this repository's `main` branch. If you are testing a fork or a different raw file base, override it with `--from` or `CODEX_AUTH_INSTALL_FROM`.

`codex-auth update` also respects `CODEX_AUTH_INSTALL_FROM`, so advanced users can point self-update at an alternate raw base without cloning the repository.

Examples:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Fasand/codex-auth/main/install.sh) \
  --from https://raw.githubusercontent.com/someone/codex-auth/main
```

```bash
CODEX_AUTH_INSTALL_FROM=file:///path/to/codex-auth ./install.sh
```

## Usage

```bash
codex-auth list
codex-auth list --utc
codex-auth list --with-stats
codex-auth current
codex-auth current --utc
codex-auth save work
codex-auth switch work
codex-auth refresh-usage
codex-auth refresh work --with-stats
codex-auth token-status
codex-auth token-status work --utc
codex-auth refresh-tokens
codex-auth refresh-tokens work --force
codex-auth touch work
codex-auth touch --all
codex-auth cron
codex-auth cron setup
codex-auth cron add --time 08:30 --yes
codex-auth cron delete
codex-auth stats
codex-auth stats --period 7d
codex-auth stats --recompute
codex-auth update
codex-auth --version
```

Run `codex-auth help` for the full command reference.

### Separate homes for parallel sessions

Keep the default login active and give an **inactive** profile its own home. Run these commands from the original Codex home. Stop sessions using the profile before moving it.

```bash
codex-auth home personal --dry-run
codex-auth home personal
codex-auth env personal
CODEX_HOME="$HOME/.codex-homes/personal" codex
```

`codex-auth env personal` prints a shell-quoted assignment for the last line. Scope it to the Codex process so future `codex-auth` commands still see the original profile directory.

- `home` accepts several names. Each snapshot and destination must support hard links between them. The command checks the whole batch for active or duplicate logins and destination conflicts, then tests hard links with empty files before moving any login. On Linux it also needs readable mount IDs in `/proc/self/fdinfo` and rejects bind-mounted snapshot files. A dry run compares filesystem IDs only, so it can miss bind mounts. Repeating the move keeps existing homes.
- Keep files and mounts stable during the move. Preflight is not a transaction: a later write failure can leave earlier profiles moved.
- The login moves to `~/.codex-homes/<name>/auth.json`. The old snapshot becomes a link, not a second copy. Sessions stay separate. Links share `config.toml`, `AGENTS.md`, `skills`, `prompts`, `rules` and `hooks.json` with the original home.
- Homes, default-login recovery and usage retries with the default login require a matching email or user ID. A shared workspace ID alone is not enough. Any access token must identify the saved user directly or share a user claim with the matching ID token. Conflicting claims are rejected. Opaque access tokens still work for ordinary snapshots.
- Use `add <name>` to renew the same login. If you renew the default login by mistake, a verified renewal stays active and updates its snapshot, not the requested home. This also applies if Ctrl-C or SIGTERM interrupts `add` after login writes the file. SIGKILL and power loss bypass recovery. For other mismatches or installation failures, the command restores the default login and reports where it kept the incoming one. `switch`, `save`, `rename` and `remove` are for snapshots only. There is no automatic move back.
- `codex-auth pick` prints just the name with the most 5-hour headroom across snapshots and homes. Use `codex-auth pick --need weekly --plan pro` to change the window or filter by plan (`pro` or `plus`). It skips failed lookups, exhausted profiles and session estimates, breaks ties by name and exits nonzero if nothing qualifies. It never switches profiles.
- `codex-auth pick --homes-only` refreshes and ranks only profiles with separate homes. It works with `--need` and `--plan` and never falls back to a snapshot.

### Timezone display

- The embedded Python helpers run isolated (`python3 -I -S`), so a startup hook that adds trusted certificates (for example `pip-system-certs` behind a corporate proxy) does not apply. Point `SSL_CERT_FILE` at a PEM bundle that includes your proxy's CA instead.
- `list`, `current`, `refresh-usage`, and `refresh` display reset/check timestamps in your local timezone by default.
- Pass `--utc` to any of those commands if you want the older UTC-style output.
- If a local timezone cannot be determined, the CLI falls back to UTC.

### Refresh behavior

- `codex-auth list` now checks live usage for every profile. `HOME` shows the separate home path or `snapshot`. `USAGE` says `live` after a successful lookup, `cached (failed)` when showing older figures, or `unavailable (failed)` without a usable cache. `CHECKED` is the last successful lookup. A failed lookup does not fail the list or replace a saved diagnosis.
- `codex-auth refresh-usage <name>` (alias `refresh`) queries only that profile. Other rows show `cached` or `unavailable`. Neither listing nor refreshing usage rotates OAuth tokens.
- `codex-auth refresh-usage` or `codex-auth refresh` with no profile name refreshes every saved profile directly, same as `--all`.
- The `RESETS LEFT` column shows how many earned usage-reset credits ("Full reset (Weekly + 5 hr)") the account still holds, `usable now` when the account is at its limit so a reset would take effect, and the date the soonest credit expires. The count comes from the usage payload (`rate_limit_reset_credits`); refresh also reads `/backend-api/wham/rate-limit-reset-credits` and stores each credit's expiry (never its id) in the profile's `usage.json` under `reset_credits`.
- `codex-auth reset <name> --yes` redeems one of those credits (the soonest-expiring) for that profile's account, using the same `POST /backend-api/wham/rate-limit-reset-credits/consume` request as the Codex CLI. A credit resets every window at once. It refuses unless the profile is `usable now`, prints the limits before and after, and does not switch the active profile. The server applies a redeem with a short lag, so it re-reads the usage up to six times, 5 seconds apart; if the figures still have not moved it says so instead of printing stale numbers as After. Without `--yes` it only says what it would do.
- The limit columns show the percentage that is left, not used: `5h LEFT` and `WEEK LEFT`, or just `LEFT` when the listed profiles have different windows. Each cell names its window.
- A limit window nobody has used yet shows no reset time (the backend reports now + window length, which moves with every refresh).
- Percentages prefixed with `~` are approximate: they were backfilled from the latest local Codex session snapshot (recent rollouts only) or fetched from the fallback usage endpoint, rather than coming straight from the primary usage endpoint.
- Multi-profile refreshes show progress as each profile is processed; interactive terminals use a single live-updating line, while non-interactive output stays line-based.
- If one or more profiles fail to refresh, the command still finishes the rest of the batch, prints the updated profile list, and then summarizes the failures before exiting non-zero.
- Refresh prints the updated profile list quickly by default. Pass `--with-stats` if you also want the slower local-session usage footer after the refresh.

### Token status, refresh-tokens, and touch

- `codex-auth token-status [profile|--all]` shows saved ID-token and access-token expirations, last refresh time, and whether a refresh token is present. With no profile name, it lists all saved profiles.
- `codex-auth refresh-tokens [<profile>|--all] [--force]` rotates a profile's OAuth tokens directly via the same refresh grant the Codex CLI performs, then saves the result. By default it skips profiles whose access token still has more than 5 days of life (`CODEX_AUTH_REFRESH_TOKENS_MIN_VALID_SECONDS` overrides the threshold); `--force` skips this age check. When the target profile is the currently active account, the live `auth.json` is refreshed and the snapshot healed from it, so a superseded snapshot refresh token is never replayed. This consumes no model usage.
- Before it sends a refresh token, `refresh-tokens` reserves a private recovery file beside the login, because the token works only once. If the response is interrupted, incomplete or unverifiable, or saving fails, `refresh-tokens` (even with `--force`), `touch` and, for separate homes, `env` block that login. The file may contain replacement credentials. Leave it private and renew the login with `codex-auth add <name>`.
- `codex-auth touch <profile>|--all` runs a minimal non-interactive `codex exec` prompt and reports whether tokens changed. For snapshots it switches, saves and restores the original login. For separate homes it runs in that home directly, as do `refresh-tokens` and scheduled refreshes.
- One login lives under one name, because two names would share one single-use refresh token and `refresh-tokens --all` would spend it twice. `save` refuses a login that another profile already holds (same account, even after Codex rotated its tokens): update that profile with `codex-auth save <its name>`, or rename it. `add` of an account that is already saved puts the fresh login into that profile instead of creating a second name.
- Commands that change auth or usage caches (including `home`, `list` and `pick`) share a kernel `flock` on `~/.codex/accounts/auth.lock`. A second command waits up to 60 seconds (`CODEX_AUTH_LOCK_WAIT`). The lock is released when its holder exits, even after `kill -9`. An interrupted `touch` switches back to the original account.
- The touch command uses `--ephemeral`, `--ignore-user-config`, `--ignore-rules`, `--skip-git-repo-check`, and a read-only sandbox to keep the request small and avoid loading MCP/user/project customizations.
- Codex does not necessarily rotate tokens on every touch. If the current access token is still acceptable to Codex, `touch` can complete successfully and report that tokens were unchanged.
- Touching profiles consumes a small amount of Codex usage because it sends a real request.

### Why a saved profile can go stale (refresh-token rotation)

A snapshot is a point-in-time copy of Codex's `auth.json`. A separate home uses its file directly instead. The file holds a short-lived access token **and** a refresh token. A snapshot taken before rotation still contains the old refresh token. Replaying a superseded refresh token can get the entire grant revoked server-side, killing even the newest token.

Note on limit windows: OpenAI removed the 5-hour window for paid plans on 2026-07-12 (described as temporary), which is why Plus currently shows a single weekly window. `codex-auth` labels windows from the reported `limit_window_seconds` rather than assuming durations, so if the 5-hour window returns it will display correctly again.

Two additional hazards, observed with current Codex CLI versions:

- **Both `codex logout` and `codex login` revoke the tokens in the live `auth.json` server-side** (they call the OAuth revoke endpoint, submitting the refresh token by preference; login has revoked existing auth before starting since Codex 0.140.0). Running `codex logout && codex login` — or even a bare `codex login` — to switch accounts manually revokes whichever account was live at that moment, including the snapshot `codex-auth` holds for it. Use `codex-auth add <profile>` instead; it stashes the live `auth.json` away before login so there is nothing to revoke.
- **Refresh tokens are single-use.** The backend distinguishes `refresh_token_reused`, `refresh_token_invalidated`, and `refresh_token_expired`; once the live Codex instance refreshes, any older copy of the refresh token is dead. Access tokens live ~10 days and Codex proactively refreshes only when the last refresh is more than 8 days old, so a snapshot's refresh token sits unused for most of its life and the first replay of a superseded copy fails permanently. `codex-auth refresh-tokens` (and the cron jobs) rotate mid-cycle, always from the newest chain, so tokens never age out or get replayed.

Because the access token stays valid for several days, a switch to a stale profile often *looks* fine at first and only fails later — the moment Codex needs to refresh, it presents the dead refresh token, the refresh is rejected, and Codex asks you to log in again. This is the root cause behind "switching accounts doesn't hold" (DEV-259); it is upstream OpenAI behavior, not something `codex-auth` can paper over by restoring the saved bytes.

What `codex-auth` does about it:

- **`switch` tells you when the snapshot it just restored is already expired** (or has no refresh token). It cannot know offline whether the refresh token was rotated away, so instead of silently handing over a session that will fail on first use, it prints a warning pointing at `codex-auth refresh-tokens`, `codex-auth add`, and `codex-auth cron setup`.
- **`codex-auth refresh-tokens <profile>` is the reliable way to keep a profile switch-ready:** it rotates the tokens directly and saves the fresh snapshot, consuming no model usage. Run it before relying on a profile you haven't used in a while.
- **`codex-auth cron setup` automates the above** so every profile is rotated on a schedule and stays switchable. If you rotate between accounts regularly, this is the intended workflow — a daily `refresh-tokens --all` keeps every snapshot alive.
- If a profile is genuinely revoked upstream (e.g. you logged that account in elsewhere), no restore can revive it — re-authenticate with `codex-auth add <profile>`.

### Scheduled token-refresh cron jobs

- The cron commands require a working user `crontab` command on the machine where you schedule the job.
- `codex-auth cron` or `codex-auth cron list` shows cron jobs managed by this tool.
- `codex-auth cron setup` starts an interactive wizard. It lists existing managed jobs, asks whether to refresh all profiles or one profile, asks for a daily or custom schedule, previews the exact cron fields and command, and then asks for confirmation. If `whiptail` is available in an interactive terminal, the wizard uses that dialog UI; otherwise it falls back to colored numbered prompts with readline-style editing where Bash supports it.
- `codex-auth cron add --time 08:30 --yes` installs a daily scheduled `refresh-tokens --all` (plus usage refresh) job without prompts.
- `codex-auth cron add --time 07:15 --profile work --yes` schedules a single profile every day.
- `codex-auth cron add --schedule "30 8 * * 1,3,5" --yes` uses a custom cron expression, such as Monday/Wednesday/Friday at 08:30.
- `codex-auth cron delete` lets you choose a managed job to remove; `codex-auth cron delete --all --yes` removes every codex-auth-managed refresh job.
- Cron entries are wrapped in `# BEGIN codex-auth touch ...` / `# END codex-auth touch ...` markers, so delete/list operations only manage jobs created by `codex-auth`.
- Scheduled refresh output is appended to `~/.codex/accounts/cron/touch.log` by default. The cron runner prints timestamped start/end lines around the refresh output.
- Generated jobs call `codex-auth cron run ...` so logs include the managed job id, start/end timestamps, and final exit status without making the crontab line itself more complex. `cron run` rotates tokens via `refresh-tokens` and then refreshes usage; it no longer sends model requests through `codex exec`.
- If you use a non-default `CODEX_HOME`, the generated cron command preserves it. Relative home and log paths are made absolute, and the log directory is created. The command also sets a minimal `PATH` that starts with the directory of the Python interpreter in use, so it does not depend on your shell startup files. The job never runs `codex`. `CODEX_AUTH_CRON_PATH` overrides that `PATH`; every entry must be absolute.
- Cron edits hold one kernel `flock` per crontab from read to install, whichever `CODEX_HOME` you use, and wait up to 60 seconds for each other (`CODEX_AUTH_LOCK_WAIT`). If the current crontab cannot be read, nothing is changed.
- A managed block that lost its `END` line or holds more than one job line is reported and left alone; fix it with `crontab -e`.
- Set `CODEX_AUTH_DISABLE_WHIPTAIL=1` if you prefer the plain numbered cron setup prompts even when `whiptail` is installed.

### Session statistics

- `codex-auth list --with-stats` adds a compact two-line footer with global local-session usage for **today** and **7d** when rollout history exists.
- `codex-auth refresh-usage --with-stats` and `codex-auth refresh --with-stats` include that same footer after refreshing and listing profiles.
- `codex-auth stats` is the primary command for historical usage; `codex-auth statistics` is an alias.
- The stats view always shows overview columns for `today`, `7d`, `14d`, `30d`, and `all`, then focuses the daily/model breakdown on `30d` by default.
- Use `--period today|7d|14d|30d|all` to change that deeper focus, and `--utc` to use UTC day boundaries instead of local time.
- Parsed rollout-session data is cached under `~/.codex/accounts/session-stats-cache.json` by default. Unchanged session files are reused on later `stats`/`--with-stats` runs, while changed files are reparsed automatically.
- Pass `codex-auth stats --recompute` to ignore and rewrite the session stats cache.
- Estimated cost is shown as **API-equivalent cost** based on cached official OpenAI pricing, not your actual ChatGPT subscription charge.

## Bash completions

The repo includes `completions/codex-auth.bash`, which enables tab completion for:

- top-level commands including `list`, `home`, `codex-auth env`, `pick`, `switch`, `refresh-usage`, `touch` and `cron`
- saved profile names read from `~/.codex/accounts/profiles`
- `--all`, `--utc`, `--with-stats`, `--period`, `--recompute`, and cron flags such as `--time`, `--schedule`, `--profile`, and `--yes` for the relevant commands

### Linux

If your shell does not auto-load completions from the installed directory, add this to `~/.bashrc`:

```bash
source "$HOME/.local/share/bash-completion/completions/codex-auth"
```

If you want system-provided Bash completion auto-loading, install your distro's `bash-completion` package.

### macOS

Bash completion auto-loading typically requires Homebrew's `bash-completion@2` package. Even without it, you can still source the installed completion file manually:

```bash
source "$HOME/.local/share/bash-completion/completions/codex-auth"
```

## Notes

- Profiles are stored under `~/.codex/accounts/profiles`
- The active auth file remains `~/.codex/auth.json`
- Usage refresh talks to ChatGPT Codex usage endpoints using the saved access token
- Saved profile metadata tracks both ID-token and access-token expirations
- Session statistics parse rollout JSONL files under `~/.codex/sessions`
- Pricing for session cost estimates is cached under `~/.codex/accounts/pricing-cache.json` for one week by default
- Parsed session statistics are cached under `~/.codex/accounts/session-stats-cache.json` by default
- Scheduled refresh logs are written under `~/.codex/accounts/cron/touch.log` by default
- Terminal colors are enabled automatically on color-capable terminals and can be disabled with `NO_COLOR=1`
- This project is intentionally small and practical; the code favors usefulness over ceremony

## Smoke tests

- `tests/smoke.sh` exercises the version flag, dependency report, README-style installer path, reinstall/update behavior, timezone-aware list output, refresh/list workflows, token rotation, touch behavior, and managed cron setup.
- GitHub Actions runs that smoke test on Ubuntu and macOS for pushes and pull requests.

## License

MIT
