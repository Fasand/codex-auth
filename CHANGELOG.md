# Changelog

Newest releases go at the top.

## 0.15.10 - 2027-01-02

- `save` refuses to replace a complete login with one missing its refresh token.
- If `add` rolls back, it keeps both the staged login and any login that arrived later.
- Cron setup, add and delete stop if the crontab changed while the edit was pending.
- `token-status` lists healthy profiles, names unreadable ones on stderr and exits with a failure if it skipped any.
- `reset` reports an unknown outcome for a non-object reply and tells you to check usage without retrying the request.

## 0.15.9 - 2026-12-27

- `add` saves the login it actually moved. A failed current-profile marker no longer blocks the next addition.
- `switch` checks the displaced login before installing the next one. It rebuilds a missing or damaged snapshot when its metadata identifies the live login. It stops on a late renewal or failed metadata repair and reports where it keeps an unsaved login.
- `save` refuses to replace a different account's login.
- Updates replace files only after a complete copy and install the executable last, so a failed completion update can be retried.
- Scheduled refreshes rebuild missing or damaged snapshot metadata and finish interrupted hard-linked home moves before renewing.
- A damaged usage cache no longer hides a profile in the switch picker. Usage writes replace the cache in one step.
- `home --dry-run` leaves other profiles untouched. Bash completion skips unrelated directories.
- `stats` and `--with-stats` warn on stderr when they skip unreadable session files or cannot save the pricing or session cache.

## 0.15.8 - 2026-12-26

- `reset` redeems a credit only when the server gives a clear number above zero. Before, a count sent as the text `"0"` passed for a usable credit.
- `touch --all` stops when someone signs in with an unsaved account while it runs, and leaves that login live. Before, the next profile replaced it.
- `save` refuses to replace a newer login of the same account with an older one. If the two cannot be compared, it keeps the earlier one beside the profile as `auth.json.replaced`.
- `switch` no longer saves a live login without tokens over a good profile. It stops when Codex renews the live login during the switch, and it recognizes a renewed login even if the profile's `meta.json` is missing, damaged or describes another account.
- `refresh-tokens` checks the workspace of the server's reply against the saved account too.
- Interrupting the usage lookup at the end of `add` no longer blocks the next `add`.
- `current` and `token-status` still show the active profile after Codex renewed its tokens. A failed usage lookup no longer hides a failed token renewal, and `touch` reports a renewed refresh token.
- `stats` counts a usage report that Codex repeats only once.
- New profile names cannot start with a hyphen.

## 0.15.7 - 2026-12-23

- Tab completion offers only valid profile names and cron job ids. Before, a folder or crontab line named like a shell command could run it.
- A login is no longer sent along when the usage or reset server redirects to another server; the request fails instead.
- The URL pasted for `--paste-callback` goes straight to the login server on this machine: never through a proxy, and never as a process argument, which other users can read.
- `cron add --schedule` accepts only the characters of a time field, so `@reboot <command>` or `NAME=...` is refused.

## 0.15.6 - 2026-12-23

- The limit columns of `list` and `refresh` now say what the number means: `5h LEFT` and `WEEK LEFT` instead of `LIMIT` and `LIMIT 2`. A column with different windows says `LEFT`, and each cell names its window as before. The profile picker says `LEFT` too.

## 0.15.5 - 2026-12-23

- Error messages no longer repeat what the server said, because that text can contain a token. They name the kind of error instead, and so do the log and the saved usage file.
- One odd value in the usage data no longer breaks the whole `list` table, and one malformed session record no longer stops `stats`.
- A session file that could not be read is tried again next time. Before, `stats` remembered it as empty.

## 0.15.4 - 2026-12-23

- A refresh token is sent only once. If the server may have used it (a dropped connection, a server error, half a reply), `refresh-tokens` and `touch` refuse to send it again and keep the reply privately beside the profile. A refusal that did not use the token, such as a rate limit, can be tried again. `home` does not move a login whose token may be spent.
- New tokens are installed only if they belong to the same user and workspace. A login that does not say who it belongs to is no longer saved over a profile of a known user.
- `refresh-tokens` sends the newer of the saved and the live login, compares times across time zones, and does not log you in again if you logged out meanwhile.
- `refresh-tokens` leaves a login that is about to expire to a running Codex that uses it. `--force` refreshes anyway.
- In a batch, a profile without a login, a damaged one, or two profiles that hold the same login no longer stop the others. An API key as the default login no longer blocks saved profiles.
- A refresh that could not be saved is reported, with the place where the new login is. An earlier failure stays visible until the login is really renewed.
- `reset` spends a credit only of the login whose limits it showed.

## 0.15.3 - 2026-12-23

- Logins are written in one step, readable only by you, and the profile folder is closed to other users. A failed or interrupted `save`, `switch` or `touch` no longer leaves a half-written login behind.
- `save` and `switch` refuse a damaged login and keep the working one.
- `add <name>` refuses to replace a saved profile with a different account, or with an incomplete login. If the login that was active before belongs to no profile, it is kept and its path is printed; before, it was deleted.
- An interrupted `add` that renewed the active account keeps the new login. Before, it put the spent one back.
- `touch` leaves a login made while it ran in place, and an interrupted `touch` leaves no copy of a login in the temp folder.
- `remove` deletes only folders that hold a saved profile. An interrupted `codex-auth home` move can be finished by running it again.

## 0.15.2 - 2026-12-23

- Cron edits hold one kernel `flock` per crontab from read to install, whichever `CODEX_HOME` they use, so two edits cannot drop each other's jobs and an interrupted setup no longer blocks later ones.
- `cron add`, `setup` and `delete` stop without writing when the crontab cannot be read. Before, a silent failure passed for an empty crontab and the next install replaced it.
- `cron delete` leaves a damaged managed block, and every line around it, unchanged; `cron list` names it.
- Generated jobs put the Python interpreter's directory first on `PATH` instead of codex's (which became the current directory when codex was missing), escape `%`, use absolute home and log paths, and keep a custom schedule on one line.
- The installer refuses destinations where the completion script would overwrite the executable, requires Python 3.8 or newer, and works on Bash 3.2 when nothing is left to install. `cron delete --all` works on Bash 3.2 too.
- `codex-auth update` updates completions installed with `--completion-dir`. A failed automatic update no longer stops the command you ran, and piped commands never get the update prompt.
- `install.sh` run from a checkout now honours `--from` and `CODEX_AUTH_INSTALL_FROM`. It used to install the checkout's own files anyway.
- `codex-auth update` no longer mistakes files that another local user left in `/tmp` for a checkout and installs them.

## 0.15.1 - 2026-12-23

- `codex-auth add <name> --paste-callback` no longer hangs after the URL is pasted. Codex answers the callback with a redirect to its own success page and exits only once that page is opened; codex-auth now follows it.

## 0.15.0 - 2026-12-14

- `codex-auth add <name> --paste-callback` signs in with the browser on any machine (over Tailscale, from a phone) when device-code login is not available. Open the printed sign-in URL there; the browser ends on an error page at `http://localhost:1455/auth/callback?code=...`; paste that URL back and codex-auth forwards it to the login server on this machine. It accepts only a localhost callback URL with a code and state.
- `list`, `refresh` and `token-status` name a profile whose home lost its login (`auth.json` missing, for example after a failed `codex login`) and the command that fixes it, instead of printing a Python traceback.

## 0.14.0 - 2026-12-12

- Move inactive profiles into separate Codex homes with `codex-auth home`. Use `codex-auth env <name>` to launch a session there. Refresh, touch and scheduled jobs use that home's single login directly.
- `list` now checks live usage. Both `list` and `refresh-usage` show each home and distinguish live results, cached figures and failed lookups.
- `pick` prints the profile with the most live 5-hour or weekly headroom, optionally filtered by plan. Use `--homes-only` to skip snapshots before refreshing usage.

## 0.13.5 - 2026-12-04

- One login now lives under one profile name. Two names for one login shared one single-use refresh token, so `refresh-tokens --all` and scheduled rotation spent it twice and left one profile needing a re-login. `save` refuses a login another profile already holds; `add` of an account that is already saved puts the fresh login into that profile.

## 0.13.4 - 2026-11-29

- Profiles whose names start with a dot (such as `.work`) now show up in `list`, `refresh-tokens --all`, scheduled touches and shell completion. The names `.` and `..` are refused; if the live login is still a profile saved under one of them, `switch`, `add` and `touch` ask you to `save` it under a new name first.
- Local times and the daily and Today totals in `stats` and `list` use the UTC offset of each date, not today's, so sessions near midnight on the other side of a daylight-saving change land on the right day.

## 0.13.3 - 2026-11-29

- `refresh-tokens` on the active account no longer saves another account's credentials into its snapshot when live auth changes mid-refresh. Live auth is now copied once and checked on that copy before it replaces any snapshot.
- Account matching now also compares the email when both sides carry one, so two logins in the same Team workspace (same `account_id`) are no longer mixed up. Saving never replaces a snapshot with older tokens; the skipped live copy is kept at `<profile>/auth.json.live-older`.
- `touch` recognises the active account by identity when Codex has rotated its tokens since the snapshot, so it no longer puts the superseded pre-touch tokens back live.
- `switch`, `save`, `add`, `touch`, `refresh-tokens`, `refresh`, `reset`, `rename` and `remove` now share one lock (a kernel `flock` on `accounts/auth.lock`, replacing `touch.lock` and `refresh-tokens.lock`), so a switch can no longer land mid-refresh and lose a freshly rotated refresh token. A second command waits up to 60 s; the lock is released when its holder exits, even after `kill -9`.
- A token refresh on the active account writes the new chain to the profile snapshot before live auth, and `switch` and `add` save the outgoing live tokens to the profile they belong to by account identity, so a missing or wrong marker no longer drops rotated tokens. A switch whose save fails stops instead of overwriting live auth.
- An interrupted `touch` (Ctrl-C, SIGTERM) stops the running `codex exec`, switches back to the original account and frees the lock. A `touch` started while logged out leaves you logged out. A failed restore is reported as a failure.

## 0.13.2 - 2026-11-29

- Security: every embedded Python helper now runs with `python3 -I -S -X utf8`, so a `json.py`, `base64.py` or similar file in the directory you run `codex-auth` from can no longer execute with access to your saved credentials. `PYTHON*` environment variables, `site` and `.pth` startup hooks are ignored too, and output is always UTF-8.

## 0.13.1 - 2026-11-26

- `reset`: the After line no longer shows stale figures right after a redeem. It re-reads the usage until the used percentages move (up to six reads, 5 seconds apart; a failed read only costs one attempt) and otherwise says the server has not refreshed the figures yet.

## 0.13.0 - 2026-11-25

- Added `codex-auth reset <name> [--yes]`: redeems one usage-reset credit (the soonest-expiring) for that profile's account with the same request the Codex CLI uses (`POST /backend-api/wham/rate-limit-reset-credits/consume`), and shows the profile's limits before and after. It refuses unless the account is at a limit with a credit usable now, only says what it would do without `--yes`, and never changes the active profile.

## 0.12.0 - 2026-11-25

- `list`, `refresh`, `current` and the switch picker now show how many usage-reset credits each account has left (`RESETS LEFT`), mark them `usable now` when the account is at its limit, and show when the soonest one expires. Refresh reads the credit list from `/backend-api/wham/rate-limit-reset-credits` (best effort; ids are never stored) and keeps the expiries in `usage.json` under `reset_credits` for scripts.
- An unused limit window no longer shows a reset time that just moved with every refresh (now + window length).

## 0.11.1 - 2026-08-11

- `codex-auth add <name> --device-auth` runs `codex login --device-auth` (device-code flow) for headless/remote machines where the browser + localhost callback flow fails — curling the printed localhost URL cannot complete the OAuth exchange.
- When browser-based login fails, `add` now points at the `--device-auth` alternative.

## 0.11.0 - 2026-08-11

- Added `codex-auth refresh-tokens [<name>|--all] [--force]`: rotates saved OAuth tokens directly via the same refresh grant the Codex CLI uses, without running a model request. By default it only rotates profiles whose access token has less than 5 days of life left (`CODEX_AUTH_REFRESH_TOKENS_MIN_VALID_SECONDS`), always operates on the live `auth.json` when it belongs to the target account (so a superseded snapshot refresh token is never replayed — replaying one gets the whole grant revoked server-side), and heals the snapshot from the live chain.
- Scheduled cron jobs now run `refresh-tokens` + `refresh-usage` instead of `touch`: token keep-alive no longer burns plan usage (daily `codex exec` touches were eating free-plan limits) and no longer swaps the live `auth.json` around under running Codex sessions.
- `codex-auth add` now stashes the live `auth.json` away before running `codex login` (and restores it if login fails). `codex login`/`codex logout` revoke whatever tokens they find, which was the main way a previously working profile's refresh token got invalidated during account switches. Never run bare `codex logout` to switch accounts.
- Rate-limit windows are no longer assumed to be 5h + weekly. The ChatGPT backend now reports a single plan-dependent window (e.g. 7 days on Plus, 30 days on free) via `limit_window_seconds`; `list`, `current`, the switch picker, and session snapshots now label each window from its actual duration (`weekly 97%`, `30d 0%`) under generic LIMIT columns.
- Re-login guidance now points at `codex-auth add <profile>` instead of `codex logout && codex login` chains (`codex login` has also revoked existing auth before starting since Codex 0.140.0, so even bare re-logins kill the live account's profile).
- Added a `RELEASE_NOTES` mechanism: updates and update prompts now show a short "What's new" message for every version newer than the installed one, so behavior changes reach users who never read the changelog.
- Profile lines now show a `credits=` segment when the account has a usage-based credit balance (the usage payload's new `credits` block).
- `touch` snapshot syncing now verifies the live `auth.json` belongs to the touched profile's account before overwriting the snapshot, so a concurrent Codex session writing its own tokens mid-touch can no longer cross-contaminate profiles (and a refused sync now fails the touch instead of reporting success).
- Hardening from cross-model review: `add` restores the stashed auth on interrupt and keeps the stash until the new profile is saved; the refresh-tokens lock is cleaned up on interrupt; token files are written 0600 from creation; a refresh response without replacement tokens is rejected without touching the auth file; a concurrent rewrite of the auth file during rotation parks the new tokens in a `.rotated` sidecar instead of clobbering; rotation failures recorded in `usage.json` now survive later successful usage refreshes.

## 0.10.2 - 2026-07-18

- Made `codex-auth switch` warn (instead of silently proceeding) when the restored snapshot's access token is already expired or the snapshot has no refresh token — the moment Codex is forced onto the refresh token, which is when an upstream-rotated (dead) refresh token surfaces as an immediate re-login prompt. The warning points at `codex-auth touch`, re-login, and `codex-auth cron setup` to verify/repair or keep snapshots fresh (DEV-259).
- Documented in the README that OpenAI issues one live refresh token per account and rotates it on every refresh/new login, so point-in-time snapshots go stale; `codex-auth touch`/`cron` are the way to keep switching reliable.

## 0.10.1 - 2026-07-12

- Made `codex-auth update` report the version transition (`0.10.0 → 0.10.1`) with the same terminal colors as the rest of the CLI, and hide the installer output unless it fails.
- Made `codex-auth update` say "already up to date" (and skip the reinstall) when the published version is not newer than the installed one.
- Colored the daily update-check prompt versions to match.

## 0.10.0 - 2026-07-12

- Added a daily automatic update check for installed copies: the first interactive command of the day compares against the published `VERSION` and offers `Update now? [Y/n]`; accepting updates in place and skips the original command. Non-interactive runs, cron jobs, local checkouts, and any network failure silently skip the check (`CODEX_AUTH_NO_UPDATE_CHECK=1` opts out).
- Made bare `refresh-usage` / `refresh` refresh all saved profiles directly, without the confirmation prompt (DEV-137).
- Marked usage percentages that did not come straight from the primary usage endpoint with a `~` prefix, so numbers backfilled from local session snapshots or fetched from the fallback endpoint can no longer masquerade as live data (fixes the flip-flopping `refresh` readings).
- Ignored local session snapshots older than one hour when backfilling usage, since rollout files carry no account identity and stale windows can describe a different login.
- Added the account-identity guard to the stale-snapshot live-token fallback in `refresh-usage`, preventing a live `auth.json` from another account from being queried as the profile or synced over its snapshot.
- Consolidated the switch pre-save and refresh fallback identity checks into one shared helper.

## 0.9.0 - 2026-06-04

- Added `cron` commands to list, set up, add, delete, and run managed scheduled `touch` jobs.
- Added an interactive `cron setup` wizard for daily or custom touch schedules, using `whiptail` when available and colored numbered prompts as a fallback.
- Added timestamped scheduled-touch logging under `~/.codex/accounts/cron/touch.log` and managed crontab markers for safe deletion.

## 0.8.0 - 2026-06-04

- Added `token-status` to inspect saved profile ID-token and access-token expirations without changing the main profile list; it defaults to all profiles and uses the same active marker/color style as `list`.
- Added `touch <profile>|--all` to switch through profiles, run a minimal Codex request, persist the live auth snapshot, report whether tokens actually rotated, and restore the original profile.
- Started tracking both ID-token and access-token expiration metadata in saved profile `meta.json` files.
- Clarified that `refresh` / `refresh-usage` refresh live usage data, not OAuth tokens.

## 0.7.0 - 2026-04-21

- Persist the latest per-profile refresh failure in `usage.json` so `list` and `current` keep showing unresolved refresh problems until the next successful refresh clears them.
- Group profiles with refresh problems at the end of `list`, separated by a rule, with the affected profile name and compact issue reason highlighted in red.

## 0.6.0 - 2026-04-21

- Made local session statistics opt-in for `list` and post-refresh output via `--with-stats`, so ordinary profile listing and usage refreshes avoid parsing rollout history and pricing by default.
- Added a parsed session-stats cache keyed by rollout file path, size, and mtime, plus `stats --recompute` to force a full rebuild when desired.
- Increased the default OpenAI pricing cache TTL from one day to one week and documented the new stats/pricing cache behavior.

## 0.5.1 - 2026-04-12

- Fixed session statistics pricing so older Codex models like `gpt-5.3-codex`, `gpt-5.2-codex`, `gpt-5.1-codex-mini`, and `gpt-5.1-codex-max` are read from the official single OpenAI pricing page instead of falling back to `gpt-5.4`.
- Tightened pricing-page parsing so only standard-tier rows are used even when the page mixes multiple standard and priority table layouts.
- Improved pricing-basis formatting so small cached-input rates display with enough precision to audit the calculation.

## 0.5.0 - 2026-04-12

- Added a new global `stats` command, with `statistics` as an alias, to summarize historical Codex rollout token usage across today, 7d, 14d, 30d, and all-time windows.
- Added compact session-usage footer lines to `list` so today and 7d session counts, token totals, and estimated API-equivalent costs are visible without opening the full stats view.
- Added daily and model breakdowns plus cached official-pricing-based API-equivalent cost estimation, including fallback pricing for unknown-model session events.

## 0.4.4 - 2026-03-31

- Added fallback to the live Codex session token when `refresh-usage` fails with a token_expired 401 on the currently active profile. If the live token succeeds, the stale profile snapshot is auto-synced; if both tokens are expired, a distinct error message is shown.
- Added silent token sync on `switch`: before switching away from the current profile, the live `auth.json` is copied back to the outgoing profile's snapshot and its meta.json is refreshed, preventing snapshot staleness.
- Added identity guard for switch pre-save: before overwriting the outgoing profile snapshot, the live auth.json's account_id/email is verified against the profile's meta.json. If the accounts don't match (e.g. after a manual `codex logout && codex login` to a different account), the pre-save is silently skipped to prevent cross-contamination.

## 0.4.3 - 2026-03-26

- Documented the retained-tag release policy in `AGENTS.md` so future releases keep `0.x.0` and the latest `0.x.y` tag for each minor line.
- Added README guidance for installing a specific retained tagged version such as `0.3.0`.
- Added smoke coverage for the new tag-install documentation and tagging-policy workflow notes.

## 0.4.2 - 2026-03-26

- Changed interactive refresh progress to use a single live-updating terminal line instead of leaving one progress-bar line per profile.
- Kept non-interactive refresh output simple and line-based, without progress bars, so logs and captured output stay readable.

## 0.4.1 - 2026-03-26

- Added visible refresh progress output so multi-profile usage refreshes show which profile is currently being processed and how far through the batch they are.
- Changed refresh-all flows to continue past per-profile failures, then summarize every failed profile at the end instead of stopping at the first expired token.
- Kept the automatic post-refresh profile list while returning a non-zero exit status when any profile refresh fails.

## 0.4.0 - 2026-03-26

- Switched profile date/time displays to the current local timezone by default and added `--utc` for `list`, `current`, `refresh-usage`, and `refresh`.
- Redesigned the profile table to focus on plan, 5-hour, and weekly limits, with clearer grouped separators, tighter active markers, and optional terminal colors for headers, profiles, resets, and limit percentages.
- Made bare `refresh-usage` / `refresh` confirm an all-profile refresh, then automatically print the updated profile list.

## 0.3.0 - 2026-03-19

- Added a new `codex-auth update` command that self-updates via the existing installer without cloning the repository.
- Updated the help text, README, installer messaging, and Bash completions to document the new self-update path alongside the existing install-script flow.
- Clarified in `AGENTS.md` that slash-style branch names work and that sandboxed Codex sessions may need elevated Git permissions to create branches.

## 0.2.2 - 2026-03-19

- Added this historical changelog so releases are tracked by version instead of by commit.
- Added `AGENTS.md` with the repo workflow for branches, PRs, version bumps, verification, and changelog updates.
- Updated the docs to point readers at the changelog and the new current version.

## 0.2.1 - 2026-03-19

- Tightened the dependency preflight output so it stays compact and focuses on what is missing or relevant.
- Fixed multiple macOS Bash compatibility issues around empty-array handling in dependency checks.
- Updated smoke CI to avoid duplicate PR runs and moved GitHub Actions checkout to a Node 24-ready version.
- Hardened smoke tests around installer behavior and dependency reporting.

## 0.2.0 - 2026-03-19

- Added app versioning with a `VERSION` file and `codex-auth --version` / `-v`.
- Added dependency preflight checks plus optional best-effort dependency installation in `install.sh`.
- Made the installer default to this repo's `main` branch while keeping `--from` available for forks and PR testing.
- Added a graceful fallback when `column` is missing, plus initial cross-platform smoke tests and CI.

## 0.1.1 - 2026-03-19

- Updated install and documentation references to use the public `Fasand/codex-auth` repository.
- Polished the public install/update flow around the real GitHub raw URLs.

## 0.1.0 - 2026-03-19

- Initial public-ready release of `codex-auth` as a standalone repository.
- Split the utility out of `reference-architecture` and packaged it for sharing.
- Added the executable, Bash completions, installer, README, and MIT license.
