#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
EXPECTED_VERSION="0.15.10"

# Inside tmux, the pickers would open a real fzf popup instead of the stub.
unset TMUX TMUX_PANE

# Keep the daily update check inert for every test; update-check tests
# re-enable it explicitly with CODEX_AUTH_NO_UPDATE_CHECK=0.
export CODEX_AUTH_NO_UPDATE_CHECK=1
# Unmocked lookups (including list's offline cache tests) must stay local.
export CODEX_AUTH_USAGE_URL=http://127.0.0.1:9/usage
export CODEX_AUTH_TOKEN_URL=http://127.0.0.1:9/oauth/token
unset CODEX_AUTH_RESET_CREDITS_URL

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

assert_contains() {
  local haystack=$1
  local needle=$2
  [[ "$haystack" == *"$needle"* ]] || fail "expected output to contain: $needle"
}

assert_not_contains() {
  local haystack=$1
  local needle=$2
  [[ "$haystack" != *"$needle"* ]] || fail "expected output to not contain: $needle"
}

make_stub_codex_dir() {
  local dir
  dir=$(mktemp -d) || return 1
  cat > "$dir/codex" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
case "${1:-}" in
  login)
    if [[ "${2:-}" == "status" ]]; then
      exit 0
    fi
    exit 0
    ;;
  logout)
    exit 0
    ;;
  *)
    exit 0
    ;;
esac
SCRIPT
  chmod +x "$dir/codex"
  printf '%s\n' "$dir"
}

make_fake_crontab_dir() {
  local dir
  dir=$(mktemp -d) || return 1
  cat > "$dir/crontab" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
crontab_file=${CODEX_AUTH_FAKE_CRONTAB_FILE:?}
case "${1:-}" in
  -l)
    [[ $# -eq 1 ]] || exit 2
    [[ -f "$crontab_file" ]] || { echo "no crontab for $(id -un)" >&2; exit 1; }
    cat "$crontab_file"
    ;;
  "")
    exit 2
    ;;
  *)
    [[ $# -eq 1 ]] || exit 2
    cp "$1" "$crontab_file"
    ;;
esac
SCRIPT
  chmod +x "$dir/crontab"
  printf '%s\n' "$dir"
}

make_failing_crontab_dir() {
  local dir
  dir=$(mktemp -d) || return 1
  cat > "$dir/crontab" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "-l" ]]; then
  echo "permission denied reading crontab" >&2
  exit 1
fi
exit 2
SCRIPT
  chmod +x "$dir/crontab"
  printf '%s\n' "$dir"
}

make_stub_whiptail_dir() {
  local dir
  dir=$(mktemp -d) || return 1
  cat > "$dir/whiptail" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "${CODEX_AUTH_WHIPTAIL_LOG:?}"
args=" $* "
if [[ "$args" == *" --menu "* ]]; then
  if [[ "$args" == *"Touch target"* ]]; then
    printf 'all\n' >&2
  elif [[ "$args" == *"Schedule"* ]]; then
    printf 'custom\n' >&2
  else
    printf 'all\n' >&2
  fi
  exit 0
fi
if [[ "$args" == *" --inputbox "* ]]; then
  printf '30 8 * * 1,3,5\n' >&2
  exit 0
fi
if [[ "$args" == *" --yesno "* ]]; then
  exit 0
fi
exit 0
SCRIPT
  chmod +x "$dir/whiptail"
  printf '%s\n' "$dir"
}

create_profile_fixture() {
  local home_dir=$1
  local profile_name=$2
  local email=$3
  local account_id=$4
  local token=${5:-token_$profile_name}
  mkdir -p "$home_dir/accounts/profiles/$profile_name"
  cat > "$home_dir/accounts/profiles/$profile_name/auth.json" <<JSON
{"tokens":{"access_token":"$token","refresh_token":"rt_$profile_name","account_id":"$account_id","id_token":"${6:-}"}}
JSON
  cat > "$home_dir/accounts/profiles/$profile_name/meta.json" <<JSON
{"profileName":"$profile_name","email":"$email","accountId":"$account_id"}
JSON
}

make_jwt() {
  local email=$1
  local subject=$2
  local exp=$3
  local iat=${4:-1770000000}
  local aud=${5:-https://api.openai.com/v1}
  local auth_provider=${6:-password}
  python3 -I -S - "$email" "$subject" "$exp" "$iat" "$aud" "$auth_provider" <<'PY'
import base64
import json
import sys

email, subject, exp, iat, aud, auth_provider = sys.argv[1:7]

def b64(obj):
    raw = json.dumps(obj, separators=(',', ':')).encode()
    return base64.urlsafe_b64encode(raw).decode().rstrip('=')

header = {'alg': 'none', 'typ': 'JWT'}
payload = {
    'email': email,
    'email_verified': True,
    'sub': subject,
    'aud': [aud],
    'iss': 'https://auth.openai.com',
    'iat': int(iat),
    'exp': int(exp),
    'auth_provider': auth_provider,
}
print(f"{b64(header)}.{b64(payload)}.")
PY
}

create_profile_fixture_with_jwts() {
  local home_dir=$1
  local profile_name=$2
  local email=$3
  local account_id=$4
  local id_exp=$5
  local access_exp=$6
  local id_token access_token
  id_token=$(make_jwt "$email" "sub_$profile_name" "$id_exp" 1770000000 "app_EMoamEEZ73f0CkXaXp7hrann")
  access_token=$(make_jwt "$email" "sub_$profile_name" "$access_exp" 1770000000 "https://api.openai.com/v1")
  mkdir -p "$home_dir/accounts/profiles/$profile_name"
  cat > "$home_dir/accounts/profiles/$profile_name/auth.json" <<JSON
{"auth_mode":"chatgpt","last_refresh":"2026-06-04T10:28:41Z","tokens":{"access_token":"$access_token","id_token":"$id_token","refresh_token":"refresh_$profile_name","account_id":"$account_id"}}
JSON
  cat > "$home_dir/accounts/profiles/$profile_name/meta.json" <<JSON
{"profileName":"$profile_name","email":"$email","accountId":"$account_id","tokenExpiresAt":"2026-06-04T11:28:41Z"}
JSON
}

write_usage_fixture() {
  local home_dir=$1
  local profile_name=$2
  local five_hour_remaining=$3
  local five_hour_reset=$4
  local weekly_remaining=$5
  local weekly_reset=$6
  local fetched_at=${7:-2026-03-27T23:10:00Z}
  cat > "$home_dir/accounts/profiles/$profile_name/usage.json" <<JSON
{
  "fetchedAt":"$fetched_at",
  "plan_type":"plus",
  "derived":{
    "five_hour_remaining_percent":$five_hour_remaining,
    "five_hour_reset_at":$five_hour_reset,
    "weekly_remaining_percent":$weekly_remaining,
    "weekly_reset_at":$weekly_reset
  }
}
JSON
}

write_usage_error_fixture() {
  local home_dir=$1
  local profile_name=$2
  local summary=$3
  local fetched_at=${4:-2026-03-27T23:10:00Z}
  cat > "$home_dir/accounts/profiles/$profile_name/usage.json" <<JSON
{
  "fetchedAt":"$fetched_at",
  "derived":{
    "five_hour_remaining_percent":42,
    "weekly_remaining_percent":93
  },
  "lastRefreshError":{
    "failedAt":"2026-03-27T23:15:00Z",
    "summary":"$summary",
    "message":"Unable to refresh usage for '$profile_name': $summary"
  }
}
JSON
}

write_rollout_fixture() {
  local home_dir=$1
  local relative_dir=$2
  local rollout_name=$3
  local timestamp=$4
  local model=$5
  local input_tokens=$6
  local cached_input_tokens=$7
  local output_tokens=$8
  local reasoning_output_tokens=$9
  local total_tokens=${10:-}
  [[ -n "$total_tokens" ]] || total_tokens=$((input_tokens + output_tokens))
  mkdir -p "$home_dir/sessions/$relative_dir"
  {
    printf '{"timestamp":"%s","type":"session_meta","payload":{"id":"%s"}}\n' "$timestamp" "$rollout_name"
    if [[ -n "$model" ]]; then
      printf '{"timestamp":"%s","type":"turn_context","payload":{"model":"%s"}}\n' "$timestamp" "$model"
    fi
    printf '{"timestamp":"%s","type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":{"input_tokens":%s,"cached_input_tokens":%s,"output_tokens":%s,"reasoning_output_tokens":%s,"total_tokens":%s}}}}\n' \
      "$timestamp" "$input_tokens" "$cached_input_tokens" "$output_tokens" "$reasoning_output_tokens" "$total_tokens"
  } > "$home_dir/sessions/$relative_dir/$rollout_name.jsonl"
}

write_session_rate_limit_rollout_fixture() {
  local home_dir=$1
  local relative_dir=$2
  local rollout_name=$3
  local timestamp=$4
  local primary_used=$5
  local secondary_used=$6
  mkdir -p "$home_dir/sessions/$relative_dir"
  {
    printf '{"timestamp":"%s","type":"session_meta","payload":{"id":"%s"}}\n' "$timestamp" "$rollout_name"
    printf '{"timestamp":"%s","type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":{"input_tokens":1000,"cached_input_tokens":0,"output_tokens":100,"reasoning_output_tokens":0,"total_tokens":1100},"model_context_window":272000},"rate_limits":{"primary":{"used_percent":%s,"resets_at":1774656360},"secondary":{"used_percent":%s,"resets_at":1774829160},"plan_type":"plus"}}}\n' \
      "$timestamp" "$primary_used" "$secondary_used"
  } > "$home_dir/sessions/$relative_dir/$rollout_name.jsonl"
}

write_pricing_fixture() {
  local path=$1
  cat > "$path" <<'HTML'
<div props="{&quot;rows&quot;:[1,[[1,[[0,&quot;gpt-5.4 (&lt;272K context length)&quot;],[0,2.5],[0,0.25],[0,15]]],[1,[[0,&quot;gpt-5.3-codex&quot;],[0,1.75],[0,0.175],[0,14]]]]]}"></div>
HTML
}

write_pricing_fixture_with_priority() {
  local path=$1
  cat > "$path" <<'HTML'
<div data-value="standard"><astro-island props="{&quot;tier&quot;:[0,&quot;standard&quot;],&quot;rows&quot;:[1,[[1,[[0,&quot;gpt-5.4 (&lt;272K context length)&quot;],[0,2.5],[0,0.25],[0,15]]],[1,[[0,&quot;gpt-5.3-codex&quot;],[0,1.75],[0,0.175],[0,14]]]]]}"></astro-island></div>
<div data-value="priority"><astro-island props="{&quot;tier&quot;:[0,&quot;priority&quot;],&quot;rows&quot;:[1,[[1,[[0,&quot;gpt-5.4 (&lt;272K context length)&quot;],[0,5],[0,0.5],[0,30]]],[1,[[0,&quot;gpt-5.3-codex&quot;],[0,3.5],[0,0.35],[0,28]]]]]}"></astro-island></div>
HTML
}

write_pricing_fixture_multi_section() {
  local path=$1
  cat > "$path" <<'HTML'
<div data-value="standard"><astro-island props="{&quot;tier&quot;:[0,&quot;standard&quot;],&quot;rows&quot;:[1,[[1,[[0,&quot;gpt-5.4 (&lt;272K context length)&quot;],[0,2.5],[0,0.25],[0,15]]],[1,[[0,&quot;gpt-5.4-mini&quot;],[0,0.75],[0,0.075],[0,4.5]]],[1,[[0,&quot;gpt-5.4-nano&quot;],[0,0.2],[0,0.02],[0,1.25]]]]]}"></astro-island></div>
<div data-value="priority"><astro-island props="{&quot;tier&quot;:[0,&quot;priority&quot;],&quot;rows&quot;:[1,[[1,[[0,&quot;gpt-5.4 (&lt;272K context length)&quot;],[0,5],[0,0.5],[0,30]]],[1,[[0,&quot;gpt-5.4-mini&quot;],[0,1.5],[0,0.15],[0,9]]],[1,[[0,&quot;gpt-5.4-nano&quot;],[0,0.4],[0,0.04],[0,2.5]]]]]}"></astro-island></div>
<div data-value="standard"><astro-island props="{&quot;tier&quot;:[0,&quot;standard&quot;],&quot;rows&quot;:[1,[[1,[[0,&quot;gpt-5.3-codex&quot;],[0,1.75],[0,0.175],[0,14]]],[1,[[0,&quot;gpt-5.2-codex&quot;],[0,1.75],[0,0.175],[0,14]]],[1,[[0,&quot;gpt-5.1-codex-max&quot;],[0,1.25],[0,0.125],[0,10]]],[1,[[0,&quot;gpt-5.1-codex-mini&quot;],[0,0.25],[0,0.025],[0,2]]]]]}"></astro-island></div>
HTML
}

start_mock_usage_server() {
  local port_file=$1
  local fail_tokens=${2:-}
  local bare_tokens=${3:-}
  python3 -I -S -u - "$port_file" "$fail_tokens" "$bare_tokens" >/dev/null 2>&1 <<'PY' &
import http.server
import json
import os
import socket
import socketserver
import sys

port_file = sys.argv[1]
fail_tokens = {token for token in sys.argv[2].split(',') if token}
bare_tokens = {token for token in sys.argv[3].split(',') if token}

class Handler(http.server.BaseHTTPRequestHandler):
    consumed = False
    reads_after_consume = 0

    def do_GET(self):
        auth = self.headers.get("Authorization", "")
        token = auth.removeprefix("Bearer ").strip()
        if token in bare_tokens:
            payload = json.dumps({"plan_type": "plus"}).encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        if token in fail_tokens:
            body = {
                "status": 401,
                "error": {
                    "code": "token_expired",
                    "message": f"token expired for {token}",
                },
            }
            payload = json.dumps(body).encode("utf-8")
            self.send_response(401)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        if self.path.endswith("/reset-credits"):
            body = {
                "available_count": 2,
                "credits": [
                    {"id": "credit_late", "status": "available", "expires_at": "2026-12-12T20:44:07Z"},
                    {"id": "credit_soon", "status": "available", "expires_at": "2026-12-01T21:58:30Z"},
                    {"id": "credit_used", "status": "redeemed", "expires_at": "2026-11-20T00:00:00Z"},
                ],
            }
            payload = json.dumps(body).encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        # /usage-unused: a 5h window nobody has used yet (reset = now + window).
        unused = self.path.endswith("/usage-unused")
        if unused and os.environ.get("MOCK_SWAP_HOME"):
            fixture = os.path.dirname(port_file)
            os.replace(f"{fixture}/swap", f"{fixture}/.codex-homes/beta/auth.json")
        source, _, target = os.environ.get("MOCK_GET_SWAP", "").partition(":")
        if target and os.path.exists(source):
            os.replace(source, target)
        if os.environ.get("MOCK_SWAP_DEFAULT"):
            os.replace(os.environ["MOCK_SWAP_DEFAULT"], os.path.join(os.environ["CODEX_HOME"], "auth.json"))
        # MOCK_RESET_LAG=n: the n-th usage read after a consume shows the
        # windows reset (unset: the server never catches up).
        lag = os.environ.get("MOCK_RESET_LAG")
        applied = False
        if unused and Handler.consumed and lag:
            Handler.reads_after_consume += 1
            applied = Handler.reads_after_consume >= int(lag)
        body = {
            "plan_type": "plus",
            "rate_limit_reset_credits": {"available_count": 2, "applicable_available_count": 2 if unused else 0},
            "rate_limit": {
                "primary_window": {
                    "used_percent": 0 if unused else 16,
                    "reset_at": 1774656360,
                    "reset_after_seconds": 18000 if unused else 3600,
                    "limit_window_seconds": 18000 if unused else None,
                },
                "secondary_window": {
                    "used_percent": 0 if applied else 39,
                    "reset_at": 1774829160,
                    "reset_after_seconds": 86400,
                },
            },
        }
        if os.environ.get("MOCK_CREDITS"):
            body["rate_limit_reset_credits"] = json.loads(os.environ["MOCK_CREDITS"])
        if token.endswith(".pick_pro"):
            body["plan_type"] = "pro"
            body["rate_limit"]["primary_window"]["used_percent"] = 5
            body["rate_limit"]["secondary_window"]["used_percent"] = 80
        elif token == "pick_spent":
            body["rate_limit"]["primary_window"]["used_percent"] = 0
            body["rate_limit"]["secondary_window"]["used_percent"] = 100
        if os.environ.get("MOCK_USED_PERCENT"):
            body["rate_limit"]["primary_window"]["used_percent"] = json.loads(os.environ["MOCK_USED_PERCENT"])
        payload = json.dumps(body).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_POST(self):
        if self.path.endswith("/reset-credits/consume"):
            length = int(self.headers.get("Content-Length") or 0)
            raw = self.rfile.read(length).decode("utf-8")
            log = os.environ.get("MOCK_CONSUME_LOG")
            if log:
                with open(log, "a", encoding="utf-8") as fh:
                    fh.write(raw + "\n")
            Handler.consumed = True
            payload = json.dumps({"code": os.environ.get("MOCK_CONSUME_CODE", "reset"), "credit": {"id": "x"}, "windows_reset": 2}).encode("utf-8")
            if "MOCK_CONSUME_REPLY" in os.environ:
                payload = os.environ["MOCK_CONSUME_REPLY"].encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        # OAuth token endpoint stub for refresh-tokens: rotates tokens and
        # echoes the incoming refresh token so tests can assert which token
        # chain was replayed. Refresh tokens in fail_tokens get a 401.
        length = int(self.headers.get("Content-Length") or 0)
        try:
            body = json.loads(self.rfile.read(length) or b"{}")
        except Exception:
            body = {}
        refresh_token = str(body.get("refresh_token") or "")
        # "from:to" replaces a file while the grant is in flight, ":to" deletes it.
        source, _, target = os.environ.get("MOCK_POST_SWAP", "").partition(":")
        if target and os.path.exists(source or target):
            os.replace(source, target) if source else os.unlink(target)
        if refresh_token in ("rt_429", "rt_503"):
            self.send_response(int(refresh_token[3:]))
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if refresh_token == "rt_redirect":
            self.send_response(302)
            self.send_header("Location", refused_url)
            self.end_headers()
            return
        if refresh_token == "rt_interrupted":
            import hashlib
            from pathlib import Path
            home = Path.home() / ".codex-homes/beta"
            record = home / ("auth.json.rotated." + hashlib.sha256(refresh_token.encode()).hexdigest())
            if not record.is_file():
                self.send_error(500, "Missing reservation")
                return
        if refresh_token in ("rt_empty", "rt_partial", "rt_interrupted"):
            payload = b'{"refresh_token":"rotated_rt_partial"}' if refresh_token == "rt_partial" else b'{}'
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload) + (refresh_token == "rt_interrupted")))
            self.end_headers()
            self.wfile.write(payload)
            return
        if refresh_token in fail_tokens:
            payload = json.dumps({
                "error": "invalid_grant",
                "error_description": f"refresh token invalidated for {refresh_token}",
            }).encode("utf-8")
            self.send_response(401)
        else:
            rotated_access = os.environ.get("MOCK_ROTATED_ID", "") + f"rotated_access_for_{refresh_token}"
            payload = json.dumps({
                "id_token": os.environ.get("MOCK_ROTATED_ID", "rotated_id"),
                "access_token": os.environ.get("MOCK_ROTATED_ACCESS", rotated_access),
                "refresh_token": "x" * 524288 if refresh_token == "rt_write" else f"rotated_{refresh_token}",
            }).encode("utf-8")
            self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def log_message(self, format, *args):
        if os.environ.get("MOCK_REQUEST_LOG"):
            with open(os.environ["MOCK_REQUEST_LOG"], "a") as log:
                print(self.command, self.path, file=log)

with socket.socket() as refused, socketserver.TCPServer(("127.0.0.1", 0), Handler) as httpd:
    # Keep the mock refusal address separate from any listening server.
    refused.bind(("127.0.0.1", 0))
    refused_url = f"http://127.0.0.1:{refused.getsockname()[1]}/oauth/token"
    with open(port_file + ".refused", "w", encoding="utf-8") as fh:
        fh.write(refused_url)
    with open(port_file, "w", encoding="utf-8") as fh:
        fh.write(str(httpd.server_address[1]))
    httpd.serve_forever()
PY
  echo $!
}

wait_for_file() {
  local path=$1
  local attempts=${2:-50}
  local i
  for ((i = 0; i < attempts; i++)); do
    [[ -s "$path" ]] && return 0
    sleep 0.1
  done
  return 1
}

test_install_help_mentions_dependency_flags() {
  local output
  output=$(bash "$ROOT_DIR/install.sh" --help)
  assert_contains "$output" "--check-deps"
  assert_contains "$output" "--install-deps"
}

test_help_mentions_update_command() {
  local output
  output=$(bash "$ROOT_DIR/bin/codex-auth" help)
  assert_contains "$output" "update"
  assert_contains "$output" "stats [--utc] [--recompute] [--period <today|7d|14d|30d|all>]"
  assert_contains "$output" "statistics [--utc] [--recompute] [--period <today|7d|14d|30d|all>]"
}

test_help_mentions_refresh_alias_and_utc_flag() {
  local output
  output=$(bash "$ROOT_DIR/bin/codex-auth" help)
  assert_contains "$output" "refresh-usage [--utc] [--with-stats] [<name>|--all]"
  assert_contains "$output" "refresh [--utc] [--with-stats] [<name>|--all]"
  assert_contains "$output" "token-status [--utc] [<name>|--all]"
  assert_contains "$output" "touch <name>|--all"
  assert_contains "$output" "cron [list|setup|add|delete|run]"
  assert_contains "$output" "list [--utc] [--with-stats]"
  assert_contains "$output" "--homes-only"
  assert_contains "$output" "current [--utc]"
}

test_readme_points_to_the_default_installer_command() {
  local readme
  readme=$(cat "$ROOT_DIR/README.md")
  assert_contains "$readme" "bash <(curl -fsSL https://raw.githubusercontent.com/Fasand/codex-auth/main/install.sh)"
  assert_contains "$readme" "See [CHANGELOG.md](CHANGELOG.md) for release history."
}

test_readme_lists_both_update_options() {
  local readme
  readme=$(cat "$ROOT_DIR/README.md")
  assert_contains "$readme" "codex-auth update"
  assert_contains "$readme" "bash <(curl -fsSL https://raw.githubusercontent.com/Fasand/codex-auth/main/install.sh)"
}

test_readme_documents_installing_a_specific_tagged_version() {
  local readme
  readme=$(cat "$ROOT_DIR/README.md")
  assert_contains "$readme" "Install a specific tagged version"
  assert_contains "$readme" "https://raw.githubusercontent.com/Fasand/codex-auth/0.13.0/install.sh"
  assert_contains "$readme" "--from https://raw.githubusercontent.com/Fasand/codex-auth/0.13.0"
}

test_version_flag_reports_the_current_version() {
  local output
  output=$(bash "$ROOT_DIR/bin/codex-auth" --version)
  [[ "$output" == "$EXPECTED_VERSION" ]] || fail "expected version $EXPECTED_VERSION, got: $output"
  [[ "$(cat "$ROOT_DIR/VERSION")" == "$EXPECTED_VERSION" ]] || fail "VERSION does not match the CLI"
  assert_contains "$(cat "$ROOT_DIR/RELEASE_NOTES")" $'0.15.0\t'
}

test_dependency_check_reports_runtime_requirements() {
  local stub_codex_dir output line_count
  stub_codex_dir=$(make_stub_codex_dir)
  output=$(PATH="$stub_codex_dir:$PATH" bash "$ROOT_DIR/install.sh" --check-deps --skip-completions)
  assert_contains "$output" "Dependency check ("
  assert_contains "$output" "python3"
  assert_contains "$output" "codex CLI"
  line_count=$(printf '%s\n' "$output" | wc -l | tr -d ' ')
  [[ "$line_count" -le 10 ]] || fail "expected compact dependency output, got $line_count lines"
}

test_dependency_check_uses_clear_red_green_status_markers() {
  local output
  output=$(PATH="/usr/bin:/bin" FORCE_COLOR=1 bash "$ROOT_DIR/install.sh" --check-deps --skip-completions 2>&1 || true)
  assert_contains "$output" "❌"
  assert_contains "$output" "codex CLI"
}

test_workflow_uses_node24_ready_checkout() {
  local workflow
  workflow=$(cat "$ROOT_DIR/.github/workflows/smoke.yml")
  assert_contains "$workflow" "actions/checkout@v6"
  assert_contains "$workflow" "pull_request:"
  assert_contains "$workflow" "branches:"
  assert_contains "$workflow" "- main"
  if [[ "$workflow" == *"feat/**"* || "$workflow" == *"fix/**"* || "$workflow" == *"chore/**"* ]]; then
    fail "expected workflow to avoid duplicate branch-pattern push triggers"
  fi
}

test_install_script_avoids_unsafe_array_expansion_in_dependency_report() {
  local script
  script=$(cat "$ROOT_DIR/install.sh")
  if [[ "$script" == *'array_contains "python3" "${missing_required_runtime[@]}"'* ]]; then
    fail "expected install.sh to avoid direct empty-array expansion in dependency checks"
  fi
  assert_contains "$script" 'array_contains "python3" "missing_required_runtime"'
  assert_contains "$script" 'local count=0'
  assert_contains "$script" 'eval "count=\${#${array_name}[@]}"'
}

test_changelog_tracks_the_current_release_newest_first() {
  local changelog
  changelog=$(cat "$ROOT_DIR/CHANGELOG.md")
  [[ "$(grep -m1 '^## ' <<< "$changelog")" == "## $EXPECTED_VERSION - 2027-01-02" ]] || fail "the current release is not first in the changelog"
  assert_contains "$changelog" "## 0.2.2 - 2026-03-19"
  assert_contains "$(cat "$ROOT_DIR/README.md")" "Current version: \`$EXPECTED_VERSION\`"
}

test_agents_md_captures_repo_workflow() {
  local agents
  agents=$(cat "$ROOT_DIR/AGENTS.md")
  assert_contains "$agents" 'Do not work directly on `main`.'
  assert_contains "$agents" 'Every PR should include a short self-test command'
  assert_contains "$agents" 'Maintain `CHANGELOG.md` newest-first.'
  assert_contains "$agents" 'Keep tags only for the current and previous `0.x` minor lines'
  assert_contains "$agents" 'when a newer patch becomes the latest in a line, delete the superseded patch tag'
}

test_completion_lists_update_command() {
  local completion
  completion=$(cat "$ROOT_DIR/completions/codex-auth.bash")
  assert_contains "$completion" "update"
  assert_contains "$completion" "refresh"
  assert_contains "$completion" "token-status"
  assert_contains "$completion" "touch"
  assert_contains "$completion" "cron"
  assert_contains "$completion" "stats"
  assert_contains "$completion" "statistics"
  assert_contains "$completion" "--utc"
  assert_contains "$completion" "--period"
  assert_contains "$completion" "--with-stats"
  assert_contains "$completion" "--homes-only"
  assert_contains "$completion" "--recompute"
  assert_contains "$completion" "--time"
  assert_contains "$completion" "--schedule"
  assert_not_contains "$completion" "--weekdays"
}

test_save_tracks_id_and_access_token_expiry_in_meta() {
  local home_dir port_file server_pid usage_url id_token access_token
  home_dir=$(mktemp -d)
  port_file=$(mktemp)
  server_pid=$(start_mock_usage_server "$port_file")
  trap 'kill "${server_pid:-}" 2>/dev/null || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  usage_url="http://127.0.0.1:$(cat "$port_file")/usage"
  mkdir -p "$home_dir"
  id_token=$(make_jwt "alpha@example.com" "sub_alpha" 1780572521 1780568921 "app_EMoamEEZ73f0CkXaXp7hrann")
  access_token=$(make_jwt "alpha@example.com" "sub_alpha" 1781432921 1780568921 "https://api.openai.com/v1")
  cat > "$home_dir/auth.json" <<JSON
{"auth_mode":"chatgpt","last_refresh":"2026-06-04T10:28:41Z","tokens":{"access_token":"$access_token","id_token":"$id_token","refresh_token":"refresh_alpha","account_id":"acct_alpha"}}
JSON

  CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$usage_url" /bin/bash "$ROOT_DIR/bin/codex-auth" save alpha >/dev/null

  python3 -I -S - "$home_dir/accounts/profiles/alpha/meta.json" <<'PY' || fail "expected meta.json to track both token expirations"
import json
import sys
meta = json.load(open(sys.argv[1]))
assert meta["idTokenExpiresAt"] == "2026-06-04T11:28:41Z"
assert meta["accessTokenExpiresAt"] == "2026-06-14T10:28:41Z"
assert meta["tokenExpiresAt"] == "2026-06-04T11:28:41Z"
assert meta["hasRefreshToken"] is True
PY
  kill "$server_pid" 2>/dev/null || true
  trap - RETURN
}

test_switch_round_trip_preserves_the_saved_snapshot_byte_for_byte() {
  # DEV-259: rule out the "wrong slot / corrupted persistence" hypothesis.
  # save A -> switch to B -> switch back to A must restore A's exact tokens,
  # including the refresh token ("the tokens don't live through").
  local home_dir codex_dir output
  home_dir=$(mktemp -d)
  codex_dir=$(make_stub_codex_dir)
  mkdir -p "$home_dir"
  local id_token access_token
  id_token=$(make_jwt "alpha@example.com" "sub_alpha" 1790000000 1770000000 "app_EMoamEEZ73f0CkXaXp7hrann")
  access_token=$(make_jwt "alpha@example.com" "sub_alpha" 1790000000 1770000000 "https://api.openai.com/v1")
  cat > "$home_dir/auth.json" <<JSON
{"auth_mode":"chatgpt","last_refresh":"2026-06-04T10:28:41Z","tokens":{"access_token":"$access_token","id_token":"$id_token","refresh_token":"refresh_alpha_R1","account_id":"acct_alpha"}}
JSON

  # Port 9 (discard) refuses at once: save's usage refresh must not reach the live endpoint.
  PATH="$codex_dir:$PATH" CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="http://127.0.0.1:9/usage" /bin/bash "$ROOT_DIR/bin/codex-auth" save alpha >/dev/null 2>&1
  # A pristine copy of what account A looked like when it was saved.
  local saved_alpha
  saved_alpha=$(mktemp)
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$saved_alpha"

  # A second, distinct account to switch to and back from.
  create_profile_fixture_with_jwts "$home_dir" "beta" "beta@example.com" "acct_beta" 1790000000 1790000000

  PATH="$codex_dir:$PATH" CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" switch beta >/dev/null 2>&1
  PATH="$codex_dir:$PATH" CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" switch alpha >/dev/null 2>&1

  cmp -s "$saved_alpha" "$home_dir/auth.json" \
    || fail "switch away and back must restore account alpha's snapshot byte-for-byte"
  python3 -I -S - "$home_dir/auth.json" <<'PY' || fail "restored live auth.json must carry alpha's original refresh token"
import json, sys
tokens = json.load(open(sys.argv[1]))["tokens"]
assert tokens["refresh_token"] == "refresh_alpha_R1", tokens.get("refresh_token")
assert tokens["account_id"] == "acct_alpha", tokens.get("account_id")
PY
  rm -f "$saved_alpha"
}

test_switch_warns_when_restored_snapshot_token_is_expired() {
  # DEV-259: when the restored snapshot is already expired, Codex is forced onto
  # the refresh token on first use; if that token was rotated upstream the switch
  # silently hands over a dead session. The switch must say so instead.
  local home_dir now output
  home_dir=$(mktemp -d)
  now="2026-06-01T00:00:00Z"   # epoch 1780272000
  # Stale: access token expired well before "now".
  create_profile_fixture_with_jwts "$home_dir" "stale" "stale@example.com" "acct_stale" 1770000000 1779000000
  # Healthy: both tokens valid past "now".
  create_profile_fixture_with_jwts "$home_dir" "fresh" "fresh@example.com" "acct_fresh" 1790000000 1790000000

  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_NOW="$now" \
    /bin/bash "$ROOT_DIR/bin/codex-auth" switch stale 2>&1)
  assert_contains "$output" "Restored snapshot for 'stale' access token expired"
  assert_contains "$output" "codex-auth refresh-tokens stale"

  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_NOW="$now" \
    /bin/bash "$ROOT_DIR/bin/codex-auth" switch fresh 2>&1)
  assert_not_contains "$output" "Restored snapshot for 'fresh'"

  # Switch away first so the live auth no longer matches 'fresh' — otherwise the
  # pre-switch save-back would re-copy the live (still refresh-token-bearing)
  # auth over the snapshot we are about to hand-edit.
  NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_NOW="$now" \
    /bin/bash "$ROOT_DIR/bin/codex-auth" switch stale >/dev/null 2>&1
  # A snapshot missing its refresh token can never be revived by a refresh.
  python3 -I -S - "$home_dir/accounts/profiles/fresh/auth.json" <<'PY'
import json, sys
p = sys.argv[1]
obj = json.load(open(p))
obj["tokens"].pop("refresh_token", None)
json.dump(obj, open(p, "w"))
PY
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_NOW="$now" \
    /bin/bash "$ROOT_DIR/bin/codex-auth" switch fresh 2>&1)
  assert_contains "$output" "Restored snapshot for 'fresh' has no refresh token"
}

test_token_status_skips_damaged_logins() (
  setup_home_profiles
  local output
  create_profile_fixture "$CODEX_HOME" bad bad@example.com acct_bad
  echo '{' > "$profiles/bad/auth.json"
  ! output=$("$cli" token-status --all 2>"$HOME/errors") || fail "token-status ignored a damaged login"
  [[ "$output" == *alpha@example.com* && "$output" == *beta@example.com* ]] || fail "token-status dropped healthy rows"
  assert_contains "$(cat "$HOME/errors")" "bad"
  assert_not_contains "$output" "bad"
)

test_token_status_reports_both_token_expirations() {
  local home_dir output
  home_dir=$(mktemp -d)
  create_profile_fixture_with_jwts "$home_dir" "alpha" "alpha@example.com" "acct_alpha" 1780572521 1781432921
  create_profile_fixture_with_jwts "$home_dir" "beta" "beta@example.com" "acct_beta" 1770000100 1770000200

  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" token-status --utc)

  assert_contains "$output" "PROFILE"
  assert_contains "$output" "ID TOKEN"
  assert_contains "$output" "ACCESS TOKEN"
  assert_contains "$output" "alpha"
  assert_contains "$output" "beta"
  assert_contains "$output" "alpha@example.com"
  assert_contains "$output" "2026-06-04 11:28Z"
  assert_contains "$output" "2026-06-14 10:28Z"
  assert_contains "$output" "2026-06-04 10:28Z"
  assert_contains "$output" "refresh=yes"

  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" token-status --utc alpha)
  assert_contains "$output" "alpha"
  assert_not_contains "$output" "beta"
}

test_token_status_uses_color_and_active_marker_when_enabled() {
  local home_dir output
  home_dir=$(mktemp -d)
  # Far-future expiries (2100-01-01): this test asserts live "valid" status,
  # so near-term epochs would turn into a time bomb as real time passes.
  create_profile_fixture_with_jwts "$home_dir" "alpha" "alpha@example.com" "acct_alpha" 4102444800 4102448400
  create_profile_fixture_with_jwts "$home_dir" "beta" "beta@example.com" "acct_beta" 1770000100 1770000200
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"
  printf 'alpha\n' > "$home_dir/accounts/current_profile"

  output=$(CODEX_AUTH_FORCE_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" token-status --utc)

  assert_contains "$output" $'\033[1;97mPROFILE\033[0m'
  assert_contains "$output" $'\033[1;93m*\033[0m'
  assert_contains "$output" $'\033[32mvalid'
  assert_contains "$output" $'\033[31mexpired'
}

test_touch_profile_runs_minimal_codex_exec_saves_token_and_restores_current_profile() {
  local home_dir stub_dir output log_file
  home_dir=$(mktemp -d)
  stub_dir=$(mktemp -d)
  log_file="$stub_dir/codex.log"
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta" "token_beta"
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"
  printf 'alpha\n' > "$home_dir/accounts/current_profile"
  cat > "$stub_dir/codex" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$CODEX_STUB_LOG"
if [[ "${1:-}" == "exec" ]]; then
  printf 'codex noisy stderr\n' >&2
  python3 -I -S - "$CODEX_HOME/auth.json" <<'PY'
import json
import sys
from pathlib import Path
path = Path(sys.argv[1])
obj = json.loads(path.read_text())
account_id = obj.get("tokens", {}).get("account_id", "unknown")
obj.setdefault("tokens", {})["access_token"] = f"refreshed_{account_id}"
obj["last_refresh"] = "2026-06-04T12:00:00Z"
path.write_text(json.dumps(obj), encoding="utf-8")
PY
  printf 'hi\n'
fi
SCRIPT
  chmod +x "$stub_dir/codex"

  output=$(PATH="$stub_dir:$PATH" CODEX_HOME="$home_dir" CODEX_STUB_LOG="$log_file" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" touch beta 2>&1)

  assert_contains "$output" "Touching beta"
  assert_contains "$output" "Restored profile 'alpha'"
  assert_contains "$output" "Tokens refreshed for 'beta'"
  assert_not_contains "$output" "Switched to"
  assert_not_contains "$output" "codex noisy stderr"
  assert_contains "$(cat "$log_file")" "exec"
  assert_contains "$(cat "$log_file")" "--ephemeral"
  assert_contains "$(cat "$log_file")" "--ignore-user-config"
  assert_contains "$(cat "$log_file")" "--ignore-rules"
  assert_contains "$(cat "$log_file")" "--skip-git-repo-check"
  assert_contains "$(cat "$log_file")" "--sandbox read-only"
  assert_not_contains "$(cat "$log_file")" "model_reasoning_effort"
  [[ "$(cat "$home_dir/accounts/current_profile")" == "alpha" ]] || fail "expected touch to restore current profile marker"
  assert_contains "$(cat "$home_dir/auth.json")" "token_alpha"
  assert_contains "$(cat "$home_dir/accounts/profiles/beta/auth.json")" "refreshed_acct_beta"
}

test_refresh_tokens_does_not_save_another_account_switched_in_mid_refresh() (
  # SP-2629: another account put live while alpha's grant is in flight must not
  # land in alpha's snapshot, and must stay live.
  setup_home_profiles
  local output
  cp "$profiles/beta/auth.json" "$HOME/swap"
  export MOCK_POST_SWAP="$HOME/swap:$CODEX_HOME/auth.json" MOCK_ROTATED_ID="$(make_jwt alpha@example.com sub_alpha 1900000000)"
  start_home_mock
  output=$("$cli" refresh-tokens --force alpha 2>&1) || fail "expected alpha rotated and saved: $output"
  [[ ! -e "$HOME/swap" ]] || fail "the test did not reach the race window"
  assert_contains "$output" "no longer 'alpha'"
  # The old refresh token is spent: the new one survives in alpha's snapshot.
  assert_contains "$(cat "$profiles/alpha/auth.json")" "rotated_rt_alpha"
  assert_not_contains "$(cat "$profiles/alpha/auth.json")" "acct_beta"
  cmp "$profiles/beta/auth.json" "$CODEX_HOME/auth.json" || fail "the refresh overwrote another live login"
)

assert_auth_lock_free() {
  python3 -I -S - "$1/accounts/auth.lock" <<'PY' || fail "auth.lock is still held"
import fcntl
import sys
with open(sys.argv[1], 'a') as fh:
    fcntl.flock(fh, fcntl.LOCK_EX | fcntl.LOCK_NB)
PY
}

make_rotating_touch_codex() {
  # codex exec stub: rotates the live refresh token to rt_touched_<account>.
  local dir
  dir=$(mktemp -d) || return 1
  cat > "$dir/codex" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "exec" ]]; then
  if [[ -n "${TOUCH_HOME_LOG:-}" ]]; then
    printf '%s\n' "$CODEX_HOME" >> "$TOUCH_HOME_LOG"
  fi
  python3 -I -S - "$CODEX_HOME/auth.json" <<'PY'
import json
import sys
from pathlib import Path
path = Path(sys.argv[1])
obj = json.loads(path.read_text())
tokens = obj.setdefault("tokens", {})
tokens["refresh_token"] = "rt_touched_" + tokens.get("account_id", "unknown")
tokens["access_token"] = tokens.get("id_token", "") + "at_touched_" + tokens.get("account_id", "unknown")
path.write_text(json.dumps(obj), encoding="utf-8")
PY
  # Interrupts come after the rotation, so the test can check it survives.
  if [[ -n "${TOUCH_KILL_PARENT:-}" ]]; then
    kill -TERM "$PPID"
    exec sleep 30
  fi
  if [[ -n "${TOUCH_HANG_FLAG:-}" ]]; then
    echo started > "$TOUCH_HANG_FLAG"
    exec sleep 30
  fi
  printf 'hi\n'
fi
SCRIPT
  chmod +x "$dir/codex"
  printf '%s\n' "$dir"
}

test_touch_keeps_the_rotated_chain_when_live_tokens_moved_since_the_snapshot() {
  # SP-2630: live alpha tokens newer than alpha's snapshot match no profile
  # byte for byte; touch must still treat them as alpha and leave the chain it
  # just rotated live, not the superseded pre-touch tokens.
  local home_dir stub_dir output
  home_dir=$(mktemp -d)
  stub_dir=$(make_rotating_touch_codex)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  cat > "$home_dir/auth.json" <<JSON
{"tokens":{"access_token":"token_alpha_live","refresh_token":"rt_live","account_id":"acct_alpha"}}
JSON
  printf 'alpha\n' > "$home_dir/accounts/current_profile"

  output=$(PATH="$stub_dir:$PATH" CODEX_HOME="$home_dir" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" touch alpha 2>&1) || fail "touch failed: $output"
  assert_contains "$output" "Restored profile 'alpha'"
  assert_contains "$(cat "$home_dir/auth.json")" "rt_touched_acct_alpha"
  assert_contains "$(cat "$home_dir/accounts/profiles/alpha/auth.json")" "rt_touched_acct_alpha"

  # Same with no marker: the live account is found by identity alone.
  cat > "$home_dir/auth.json" <<JSON
{"tokens":{"access_token":"token_alpha_live2","refresh_token":"rt_live2","account_id":"acct_alpha"}}
JSON
  rm -f "$home_dir/accounts/current_profile"
  output=$(PATH="$stub_dir:$PATH" CODEX_HOME="$home_dir" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" touch alpha 2>&1) || fail "touch without a marker failed: $output"
  assert_contains "$output" "Restored profile 'alpha'"
  assert_not_contains "$(cat "$home_dir/auth.json")" "rt_live2"
  assert_contains "$(cat "$home_dir/auth.json")" "rt_touched_acct_alpha"
}

test_touch_terminated_while_codex_runs_stops_it_and_restores() {
  # SP-2631: TERM to touch while codex exec is still running must not wait
  # for codex to finish, and must leave alpha live and no lock.
  local home_dir stub_dir flag pid status=0 started
  home_dir=$(mktemp -d)
  stub_dir=$(make_rotating_touch_codex)
  flag="$stub_dir/started"
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta" "token_beta"
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"
  printf 'alpha\n' > "$home_dir/accounts/current_profile"

  PATH="$stub_dir:$PATH" TOUCH_HANG_FLAG="$flag" CODEX_HOME="$home_dir" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" touch beta >/dev/null 2>&1 &
  pid=$!
  wait_for_file "$flag" || fail "codex stub never started"
  started=$SECONDS
  kill -TERM "$pid"
  wait "$pid" || status=$?
  (( SECONDS - started < 10 )) || fail "touch waited for codex to finish after TERM"
  [[ $status -ne 0 ]] || fail "expected a terminated touch to exit non-zero"
  assert_auth_lock_free "$home_dir"
  [[ "$(cat "$home_dir/accounts/current_profile")" == "alpha" ]] || fail "expected alpha active again after TERM"
  assert_contains "$(cat "$home_dir/auth.json")" "acct_alpha"
}

test_touch_interrupted_restores_the_original_account_and_frees_the_lock() {
  # SP-2631: SIGTERM mid-touch used to leave beta live and the lock behind.
  local home_dir stub_dir output status=0
  home_dir=$(mktemp -d)
  stub_dir=$(make_rotating_touch_codex)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta" "token_beta"
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"
  printf 'alpha\n' > "$home_dir/accounts/current_profile"

  output=$(PATH="$stub_dir:$PATH" TOUCH_KILL_PARENT=1 CODEX_HOME="$home_dir" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" touch beta 2>&1) || status=$?
  [[ $status -ne 0 ]] || fail "expected an interrupted touch to exit non-zero"
  assert_auth_lock_free "$home_dir"
  [[ "$(cat "$home_dir/accounts/current_profile")" == "alpha" ]] || fail "expected alpha active again after an interrupt"
  assert_contains "$(cat "$home_dir/auth.json")" "acct_alpha"
  # What codex rotated for beta before the interrupt is kept.
  assert_contains "$(cat "$home_dir/accounts/profiles/beta/auth.json")" "rt_touched_acct_beta"
}

test_touch_leaves_no_live_auth_when_none_was_there() {
  # SP-2631: logged out before touch means logged out after it.
  local home_dir stub_dir output
  home_dir=$(mktemp -d)
  stub_dir=$(make_rotating_touch_codex)
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta" "token_beta"

  output=$(PATH="$stub_dir:$PATH" CODEX_HOME="$home_dir" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" touch beta 2>&1) || fail "touch failed: $output"
  [[ ! -e "$home_dir/auth.json" ]] || fail "touch left beta logged in although nothing was live before"
  [[ ! -e "$home_dir/accounts/current_profile" ]] || fail "touch left a current_profile marker behind"
  assert_contains "$(cat "$home_dir/accounts/profiles/beta/auth.json")" "rt_touched_acct_beta"
}

test_touch_reports_when_codex_does_not_rotate_tokens() {
  local home_dir stub_dir output log_file
  home_dir=$(mktemp -d)
  stub_dir=$(mktemp -d)
  log_file="$stub_dir/codex.log"
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"
  printf 'alpha\n' > "$home_dir/accounts/current_profile"
  cat > "$stub_dir/codex" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$CODEX_STUB_LOG"
if [[ "${1:-}" == "exec" ]]; then
  printf 'hi\n'
fi
SCRIPT
  chmod +x "$stub_dir/codex"

  output=$(PATH="$stub_dir:$PATH" CODEX_HOME="$home_dir" CODEX_STUB_LOG="$log_file" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" touch alpha 2>&1)

  assert_contains "$output" "Touching alpha"
  assert_contains "$output" "Tokens unchanged for 'alpha'"
  assert_contains "$output" "Codex did not rotate tokens during this run"
}

test_auth_lock_serializes_auth_changing_commands() {
  # SP-2629: switch, save, add, touch, refresh-tokens, refresh and reset share
  # one flock, released by the kernel when its holder exits.
  local home_dir output status=0 holder
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta" "token_beta"
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"
  printf 'alpha\n' > "$home_dir/accounts/current_profile"

  # Held: the switch waits, then gives up without changing anything.
  python3 -I -S -c 'import fcntl, sys, time; f = open(sys.argv[1], "a"); fcntl.flock(f, fcntl.LOCK_EX); open(sys.argv[2], "w").write("held"); time.sleep(30)' \
    "$home_dir/accounts/auth.lock" "$home_dir/held" &
  holder=$!
  wait_for_file "$home_dir/held" || fail "lock holder did not start"
  output=$(CODEX_HOME="$home_dir" CODEX_AUTH_LOCK_WAIT=0 NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" switch beta 2>&1) || status=$?
  [[ $status -ne 0 ]] || fail "expected switch to fail while another command holds the auth lock"
  assert_contains "$output" "is changing auth"
  assert_contains "$(cat "$home_dir/auth.json")" "acct_alpha"

  # Holder gone (even by SIGKILL): the lock is free at once.
  kill -KILL "$holder" 2>/dev/null || true
  wait "$holder" 2>/dev/null || true
  output=$(CODEX_HOME="$home_dir" CODEX_AUTH_LOCK_WAIT=0 NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" switch beta 2>&1) || fail "expected the lock to be free once its holder died: $output"
  assert_contains "$(cat "$home_dir/auth.json")" "acct_beta"
  assert_auth_lock_free "$home_dir"
}

test_switch_tells_apart_two_logins_in_one_workspace() {
  # SP-2629 round 4: account_id names the workspace, so two users of one Team
  # workspace share it; the email decides which profile live auth belongs to.
  local home_dir output
  home_dir=$(mktemp -d)
  create_profile_fixture_with_jwts "$home_dir" "anna" "anna@team.example" "acct_team" 1790000000 1790000000
  create_profile_fixture_with_jwts "$home_dir" "bob" "bob@team.example" "acct_team" 1790000000 1790000000
  create_profile_fixture "$home_dir" "other" "other@example.com" "acct_other" "token_other"
  # Bob is live with a rotated chain; the marker is gone.
  sed 's/refresh_bob/refresh_bob_live/' "$home_dir/accounts/profiles/bob/auth.json" > "$home_dir/auth.json"
  output=$(CODEX_HOME="$home_dir" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" switch other 2>&1) || fail "switch failed: $output"
  assert_contains "$(cat "$home_dir/accounts/profiles/bob/auth.json")" "refresh_bob_live"
  assert_contains "$(cat "$home_dir/accounts/profiles/anna/auth.json")" "refresh_anna"
  assert_not_contains "$(cat "$home_dir/accounts/profiles/anna/auth.json")" "refresh_bob"
}

test_switch_never_saves_older_live_tokens_over_a_newer_snapshot() {
  # SP-2629 round 3: a refresh that saved the snapshot but could not update
  # live auth leaves a spent token live; the next switch must keep the snapshot.
  local home_dir output
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta" "token_beta"
  cat > "$home_dir/accounts/profiles/alpha/auth.json" <<JSON
{"last_refresh":"2026-11-29T10:00:00.123456000Z","tokens":{"access_token":"at_new","refresh_token":"rt_new","account_id":"acct_alpha"}}
JSON
  cat > "$home_dir/auth.json" <<JSON
{"last_refresh":"2026-11-28T09:00:00.000Z","tokens":{"access_token":"at_spent","refresh_token":"rt_spent","account_id":"acct_alpha"}}
JSON
  printf 'alpha\n' > "$home_dir/accounts/current_profile"
  output=$(CODEX_HOME="$home_dir" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" switch beta 2>&1) || fail "switch failed: $output"
  assert_contains "$(cat "$home_dir/accounts/profiles/alpha/auth.json")" "rt_new"
  assert_not_contains "$(cat "$home_dir/accounts/profiles/alpha/auth.json")" "rt_spent"
  # The skipped live copy is parked, not dropped (a clock may have moved back).
  assert_contains "$(cat "$home_dir/accounts/profiles/alpha/auth.json.live-older")" "rt_spent"
}

test_switch_saves_rotated_live_tokens_to_their_profile_without_a_marker() {
  # SP-2629 round 2: the outgoing profile is found by identity, not the marker.
  local home_dir output
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta" "token_beta"
  cat > "$home_dir/auth.json" <<JSON
{"tokens":{"access_token":"token_alpha_live","refresh_token":"rt_live","account_id":"acct_alpha"}}
JSON
  output=$(CODEX_HOME="$home_dir" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" switch beta 2>&1) || fail "switch failed: $output"
  assert_contains "$(cat "$home_dir/accounts/profiles/alpha/auth.json")" "rt_live"
  assert_contains "$(cat "$home_dir/auth.json")" "acct_beta"
}

# Each home test runs in a subshell: the destination uses HOME, not CODEX_HOME.
setup_home_profiles() {
  local tmpdir=${TMPDIR:-/tmp}
  HOME=$(mktemp -d "${tmpdir%/}/profile homes.XXXXXX")
  export HOME CODEX_HOME="$HOME/custom" NO_COLOR=1
  cli="$ROOT_DIR/bin/codex-auth"
  profiles="$CODEX_HOME/accounts/profiles"
  homes="$HOME/.codex-homes"
  local alpha_id
  alpha_id=$(make_jwt alpha@example.com sub_alpha 1900000000)
  create_profile_fixture "$CODEX_HOME" alpha alpha@example.com acct_alpha "${alpha_id}token_alpha" "$alpha_id"
  beta_id=$(make_jwt beta@example.com sub_beta 1900000000)
  # Put the mock's routing label in the synthetic JWT's signature slot.
  beta_access="${beta_id}${1:-token_beta}"
  create_profile_fixture "$CODEX_HOME" beta beta@example.com acct_beta "$beta_access" "$beta_id"
  cp "$profiles/alpha/auth.json" "$CODEX_HOME/auth.json"
  printf 'alpha\n' > "$CODEX_HOME/accounts/current_profile"
}

start_home_mock() {
  server_pid=$(start_mock_usage_server "$HOME/port" "${1:-}" "${2:-}")
  trap 'kill "$server_pid" 2>/dev/null || true' EXIT
  wait_for_file "$HOME/port" || fail "mock usage server did not start"
  local base_url="http://127.0.0.1:$(cat "$HOME/port")"
  export CODEX_AUTH_USAGE_URL="$base_url/usage" CODEX_AUTH_TOKEN_URL="$base_url/oauth/token"
}

test_home_dry_run_env_idempotency_and_switch() (
  setup_home_profiles
  local src="$profiles/beta/auth.json" dst="$homes/beta/auth.json" output entry
  cp "$src" "$HOME/before"
  mkdir "$CODEX_HOME/sessions"
  output=$("$cli" home beta --dry-run)
  assert_contains "$output" "Dry run: Move $src -> $dst"
  [[ ! -e "$homes" && ! -L "$src" && ! -e "$CODEX_HOME/accounts/auth.lock" ]] || fail "dry run changed the filesystem"
  cmp -s "$HOME/before" "$src" || fail "dry run changed the snapshot"
  if output=$("$cli" env beta 2>&1); then fail "env accepted an unmoved profile"; fi
  assert_contains "$output" "has no home"

  "$cli" home beta >/dev/null
  [[ "$(readlink "$src")" == "$dst" && ! -L "$dst" ]] || fail "expected a link to the home, not a second snapshot"
  cmp -s "$HOME/before" "$dst" || fail "migration changed the snapshot"
  for entry in config.toml AGENTS.md skills prompts rules hooks.json; do
    [[ "$(readlink "$homes/beta/$entry")" == "$CODEX_HOME/$entry" ]] || fail "wrong shared link: $entry"
  done
  [[ ! -L "$homes/beta/sessions" ]] || fail "home must not share sessions"
  [[ "$("$cli" env beta)" == "CODEX_HOME='$homes/beta'" ]] || fail "env must print just the quoted assignment"
  mkdir -p "$homes/beta/sessions"
  : > "$homes/beta/sessions/local"
  output=$("$cli" home beta)
  assert_contains "$output" "Already homed"
  [[ -f "$homes/beta/sessions/local" && -L "$src" ]] || fail "repeat migration disturbed the home"

  if output=$("$cli" switch beta 2>&1); then fail "switch accepted a homed profile"; fi
  assert_contains "$output" "codex-auth env beta"
  cmp -s "$HOME/before" "$dst" || fail "repeat migration or switch changed the home"
  cmp -s "$profiles/alpha/auth.json" "$CODEX_HOME/auth.json" || fail "switch replaced active auth"
  [[ "$(cat "$CODEX_HOME/accounts/current_profile")" == alpha ]] || fail "switch changed the marker"
)

test_home_batch_dry_run_changes_nothing() (
  setup_home_profiles
  local name output
  for name in masked personal encor; do
    create_profile_fixture_with_jwts "$CODEX_HOME" "$name" "$name@example.invalid" "acct_$name" 1900000000 1900000000
    cp "$profiles/$name/auth.json" "$HOME/$name.before"
  done
  output=$("$cli" home masked personal encor --dry-run)
  for name in masked personal encor; do
    assert_contains "$output" "Dry run: Move $profiles/$name/auth.json -> $homes/$name/auth.json"
    [[ ! -L "$profiles/$name/auth.json" ]] || fail "dry run moved $name"
    cmp -s "$profiles/$name/auth.json" "$HOME/$name.before" || fail "dry run changed $name"
  done
  [[ ! -e "$homes" && ! -e "$CODEX_HOME/accounts/auth.lock" ]] || fail "dry run created a home or lock"
  cmp -s "$profiles/alpha/auth.json" "$CODEX_HOME/auth.json" || fail "dry run changed active auth"
)

test_home_refuses_to_replace_an_existing_login() (
  setup_home_profiles
  local output
  create_profile_fixture_with_jwts "$CODEX_HOME" gamma gamma@example.com acct_gamma 1900000000 1900000000
  mkdir -p "$homes/gamma"
  cp "$CODEX_HOME/auth.json" "$homes/gamma/auth.json"
  if output=$("$cli" home beta gamma 2>&1); then fail "home overwrote a destination"; fi
  assert_contains "$output" "refusing to overwrite"
  cmp -s "$profiles/alpha/auth.json" "$homes/gamma/auth.json" || fail "existing login changed"
  [[ ! -e "$homes/beta" && -f "$profiles/beta/auth.json" && ! -L "$profiles/beta/auth.json" ]] || fail "home partially migrated beta"
)

test_home_preflights_destination_directories() (
  setup_home_profiles
  local output
  create_profile_fixture_with_jwts "$CODEX_HOME" gamma gamma@example.com acct_gamma 1900000000 1900000000
  : > "$homes"
  if output=$("$cli" home beta --dry-run 2>&1); then fail "accepted a file as the homes root"; fi
  assert_contains "$output" "not a directory: $homes"
  mv "$homes" "$HOME/file"
  mkdir "$homes"
  mv "$HOME/file" "$homes/gamma"
  if output=$("$cli" home beta gamma 2>&1); then fail "accepted a file as gamma's home"; fi
  assert_contains "$output" "not a directory: $homes/gamma"
  assert_not_contains "$output" "Move "
  [[ ! -e "$homes/beta" && ! -L "$profiles/beta/auth.json" ]] || fail "batch partially migrated beta"
)

test_home_rejects_cross_device_dry_run() (
  setup_home_profiles
  local output
  # /dev is a separate mount on Linux and macOS. Only stat it, never write.
  python3 -I -S -c 'import os, sys; sys.exit(os.stat("/dev").st_dev == os.stat(sys.argv[1]).st_dev)' "$profiles" || return 0
  if output=$(HOME=/dev "$cli" home beta --dry-run 2>&1); then fail "planned a cross-device move"; fi
  assert_contains "$output" "same filesystem"
  assert_not_contains "$output" "Move "
  [[ -f "$profiles/beta/auth.json" && ! -L "$profiles/beta/auth.json" ]] || fail "dry run moved beta"
)

test_home_probes_hard_links_for_the_whole_batch() (
  setup_home_profiles
  local output name
  create_profile_fixture_with_jwts "$CODEX_HOME" gamma gamma@example.com acct_gamma 1900000000 1900000000
  # Simulate a second mount with identical st_dev, without mounting anything.
  export REAL_PYTHON=$(command -v python3)
  cat > "$HOME/python3" <<'SCRIPT'
#!/bin/bash
if [[ ${7:-} != "$HOME/.codex-homes" ]]; then exec "$REAL_PYTHON" "$@"; fi
{
  cat <<'PY'
import errno, os
from pathlib import Path
file_mount = os.environ.get('MOCK_FILE_MOUNT')
read_text = Path.read_text
def fdinfo(path):
    if file_mount and path.parent == Path('/proc/self/fdinfo'):
        if os.readlink('/proc/self/fd/' + path.name).endswith('/gamma/auth.json'):
            return 'mnt_id:\t-1\n'
    return read_text(path)
Path.read_text = fdinfo
real_link = os.link
def probe(src, dst):
    assert not os.stat(src).st_size, 'preflight must not link a login'
    if not file_mount and os.path.basename(os.path.dirname(dst)) == 'gamma':
        raise OSError(errno.EXDEV, 'mock cross-mount link')
    return real_link(src, dst)
os.link = probe
PY
  cat
} | "$REAL_PYTHON" "$@"
SCRIPT
  chmod +x "$HOME/python3"
  export PATH="$HOME:$PATH"
  "$cli" home beta gamma --dry-run >/dev/null
  [[ ! -e "$homes" ]] || fail "dry run probed the filesystem"
  if output=$("$cli" home beta gamma 2>&1); then fail "accepted an unsupported hard link"; fi
  [[ "$output" == *"mock cross-mount link"* ]] || fail "unexpected preflight error: $output"
  assert_not_contains "$output" "Move "
  if [[ $(uname) == Linux ]]; then
    if output=$(MOCK_FILE_MOUNT=1 "$cli" home beta gamma 2>&1); then fail "accepted a mounted snapshot"; fi
    assert_contains "$output" "gamma/auth.json is a mount point"
    assert_not_contains "$output" "Move "
  fi
  for name in beta gamma; do
    [[ -f "$profiles/$name/auth.json" && ! -L "$profiles/$name/auth.json" ]] || fail "converted $name"
    [[ -z $(ls -A "$homes/$name") ]] || fail "left staged files in $name"
  done
)

test_home_rejects_active_and_duplicate_logins_before_moving_anything() (
  setup_home_profiles
  local output
  # Different bytes, same login. Neither refusal may partially migrate beta.
  printf '%s\n' '{"tokens":{"account_id":"acct_alpha","access_token":"rotated"}}' > "$CODEX_HOME/auth.json"
  if output=$("$cli" home beta alpha 2>&1); then fail "home accepted the active login"; fi
  assert_contains "$output" "'alpha' is active"
  create_profile_fixture "$CODEX_HOME" other beta@example.com acct_beta
  if output=$("$cli" home beta 2>&1); then fail "home accepted a duplicate login"; fi
  assert_contains "$output" "also saved as 'other'"
  [[ ! -e "$homes" && ! -L "$profiles/beta/auth.json" ]] || fail "refused migration moved a profile"
)

test_home_add_updates_one_login_and_preserves_unmatched_logins() (
  setup_home_profiles
  local output jwt auth="$homes/beta/auth.json"
  "$cli" home beta >/dev/null
  export CODEX_AUTH_CODEX_BIN="$HOME/mock-codex"
  printf '%s\n' '#!/bin/bash' '[[ $1 == login ]] || exit 1' '[[ ${2:-} == status ]] || cp "$HOME/incoming" "$CODEX_HOME/auth.json"' > "$CODEX_AUTH_CODEX_BIN"
  chmod +x "$CODEX_AUTH_CODEX_BIN"
  cp "$CODEX_HOME/auth.json" "$HOME/default.before"
  printf '{"tokens":{"account_id":"acct_beta","access_token":"%sfresh","refresh_token":"rt_1","id_token":"%s"}}\n' "$beta_id" "$beta_id" > "$HOME/incoming"
  output=$("$cli" add another 2>&1)
  assert_contains "$output" "already saved as 'beta'"
  [[ ! -e "$profiles/another" && -L "$profiles/beta/auth.json" ]] || fail "add duplicated the home login"
  cmp -s "$HOME/incoming" "$auth" || fail "add did not update beta"
  cmp -s "$HOME/default.before" "$CODEX_HOME/auth.json" || fail "add changed the default login"
  jwt=$(make_jwt '' sub_beta 1900000000)
  printf '{"tokens":{"account_id":"acct_beta","access_token":"%s","refresh_token":"rt_3","id_token":"%s"}}\n' "$jwt" "$jwt" > "$HOME/incoming"
  output=$("$cli" add beta 2>&1) || fail "add rejected a matching subject"
  cmp -s "$HOME/incoming" "$auth" || fail "add did not renew beta"
  grep -q 'beta@example.com' "$profiles/beta/meta.json" || fail "renewal lost saved email"
  cp "$auth" "$HOME/beta.before"
  jwt=$(make_jwt '' sub_other 1900000000)
  printf '{"tokens":{"account_id":"acct_beta","access_token":"%s","refresh_token":"rt_3","id_token":"%s"}}\n' "$jwt" "$jwt" > "$HOME/incoming"
  if output=$("$cli" add beta 2>&1); then fail "add replaced an unrelated home"; fi
  assert_contains "$output" "Login does not match"
  cmp -s "$HOME/incoming" "$CODEX_HOME"/auth.json.unmatched.* || fail "lost unmatched login"
  cmp -s "$HOME/default.before" "$CODEX_HOME/auth.json" || fail "lost default login"
  cmp -s "$HOME/beta.before" "$auth" || fail "lost beta login"

  # A named home must not redirect to another snapshot, even on an exact match.
  create_profile_fixture "$CODEX_HOME" gamma gamma@example.com acct_gamma
  cp "$profiles/gamma/auth.json" "$HOME/incoming"
  if output=$("$cli" add beta 2>&1); then fail "add redirected a named home to gamma"; fi
  assert_contains "$output" "Login does not match 'beta'"
  cmp -s "$HOME/incoming" "${output##*kept at }" || fail "lost redirected login"
  cmp -s "$HOME/default.before" "$CODEX_HOME/auth.json" || fail "redirect changed default login"
  cmp -s "$HOME/beta.before" "$auth" || fail "redirect changed beta"
  [[ "$(cat "$CODEX_HOME/accounts/current_profile")" == alpha ]] || fail "redirect changed marker"

  # Fail only the final installation, even when the suite runs as root.
  printf '%s\n' '#!/bin/bash' '[[ ${!#} != "$HOME/.codex-homes/beta/auth.json" ]] || exit 1' 'exec /bin/mv "$@"' > "$HOME/mv"
  chmod +x "$HOME/mv"
  printf '{"tokens":{"account_id":"acct_beta","access_token":"%snewer","refresh_token":"rt_2","id_token":"%s"}}\n' "$beta_id" "$beta_id" > "$HOME/incoming"
  if output=$(PATH="$HOME:$PATH" "$cli" add beta 2>&1); then fail "add ignored failed installation"; fi
  assert_contains "$output" "Could not update home"
  assert_contains "$output" "Kept renewed login in home for 'beta'"
  cmp -s "$HOME/incoming" "$auth" || fail "lost login after failed installation"
  cmp -s "$HOME/default.before" "$CODEX_HOME/auth.json" || fail "failed installation changed default login"
  [[ "$(cat "$CODEX_HOME/accounts/current_profile")" == alpha ]] || fail "failed installation changed marker"
)

test_home_add_keeps_a_verified_default_renewal() (
  setup_home_profiles
  local output auth="$homes/beta/auth.json" marker="$CODEX_HOME/accounts/current_profile"
  "$cli" home beta >/dev/null
  cp "$auth" "$HOME/before"
  export CODEX_AUTH_CODEX_BIN="$HOME/mock-codex"
  printf '%s\n' '#!/bin/bash' '[[ ${2:-} == status ]] || cp "$HOME/incoming" "$CODEX_HOME/auth.json"' > "$CODEX_AUTH_CODEX_BIN"
  chmod +x "$CODEX_AUTH_CODEX_BIN"
  printf 'stale\n' > "$marker"
  # A verified renewal wins over its exact stash even when the clock went backwards.
  sed 's/^{/{"last_refresh":"2026-12-12T10:00:00Z",/' "$CODEX_HOME/auth.json" > "$profiles/alpha/auth.json"
  cp "$profiles/alpha/auth.json" "$CODEX_HOME/auth.json"
  sed 's/rt_alpha/renewed/;s/10:00:00/09:00:00/' "$CODEX_HOME/auth.json" > "$HOME/incoming"
  if output=$("$cli" add beta 2>&1); then fail "reported success for the wrong home"; fi
  assert_contains "$output" "renewed default login"
  cmp -s "$HOME/incoming" "$CODEX_HOME/auth.json" || fail "restored invalidated default"
  cmp -s "$HOME/incoming" "$profiles/alpha/auth.json" || fail "left alpha stale"

  printf '%s\n' '{"tokens":{"account_id":"acct_alpha","access_token":"other"}}' > "$HOME/incoming"
  if output=$("$cli" add beta 2>&1); then fail "accepted workspace-only renewal"; fi
  cmp -s "$HOME/incoming" "${output##*kept at }" || fail "lost unmatched workspace login"
  grep -q renewed "$CODEX_HOME/auth.json" || fail "replaced verified default"
  cmp -s "$CODEX_HOME/auth.json" "$profiles/alpha/auth.json" || fail "changed alpha"
  cmp -s "$HOME/before" "$auth" || fail "changed requested home"
  [[ $(cat "$marker") == stale ]] || fail "changed marker"
)

test_interrupted_add_installs_verified_home_renewal() (
  setup_home_profiles
  local auth="$homes/beta/auth.json" output
  "$cli" home beta >/dev/null
  cp "$CODEX_HOME/auth.json" "$HOME/default.before"
  export CODEX_AUTH_CODEX_BIN="$HOME/mock-codex" MOCK_ROTATED_ID="$beta_id" MOCK_REQUEST_LOG="$HOME/requests"
  printf '%s\n' '#!/bin/bash' 'cp "$HOME/incoming" "$CODEX_HOME/auth.json"' 'kill -TERM "$PPID"' > "$CODEX_AUTH_CODEX_BIN"
  chmod +x "$CODEX_AUTH_CODEX_BIN"
  start_home_mock rt_beta
  # A verified but incomplete renewal must not leave the old chain usable.
  printf '{"tokens":{"account_id":"acct_beta","id_token":"%s","refresh_token":"rt_incomplete"}}\n' "$beta_id" > "$HOME/incoming"
  if output=$("$cli" add beta 2>&1); then fail "incomplete add reported success"; fi
  cmp -s "$HOME/incoming" "${output##*kept at }" || fail "lost incomplete renewal"
  if output=$("$cli" refresh-tokens --force beta 2>&1); then fail "accepted spent home login"; fi
  assert_contains "$output" "already spent"
  [[ ! -s "$MOCK_REQUEST_LOG" ]] || fail "sent spent home login"

  sed 's/rt_beta/rt_renewed/' "$auth" > "$HOME/incoming"
  if "$cli" add beta >/dev/null 2>&1; then fail "interrupted add reported success"; fi
  cmp -s "$HOME/default.before" "$CODEX_HOME/auth.json" || fail "interruption changed default"
  cmp -s "$HOME/incoming" "$auth" || fail "interruption left a spent home login"
  "$cli" refresh-tokens --force beta >/dev/null 2>&1 || fail "could not refresh renewed home"
  grep -q rotated_rt_renewed "$auth" || fail "did not use the renewed login"
)

test_add_rollback_keeps_both_logins() (
  setup_home_profiles
  make_login_stub
  "$cli" home beta >/dev/null
  create_profile_fixture "$HOME" other other@example.com acct_other
  cp "$HOME/accounts/profiles/other/auth.json" "$HOME/incoming"
  sed 's/rt_beta/rt_later/' "$homes/beta/auth.json" > "$HOME/later"
  cat > "$HOME/mv" <<'SCRIPT'
#!/bin/bash
/bin/mv "$@" || exit 1
if [[ ${!#} == *auth.json.unmatched.* ]]; then
  cp "$HOME/later" "$CODEX_HOME/auth.json"
fi
SCRIPT
  chmod +x "$HOME/mv"
  ! PATH="$HOME:$PATH" "$cli" add beta >/dev/null 2>&1 || fail "add accepted a mismatched login"
  cmp -s "$HOME/incoming" "$CODEX_HOME"/auth.json.unmatched.* || fail "rollback overwrote the staged login"
  cmp -s "$HOME/later" "$CODEX_HOME"/auth.json.untracked.* || fail "rollback lost the later login"
  cmp -s "$profiles/alpha/auth.json" "$CODEX_HOME/auth.json" || fail "rollback did not restore the default"
)

test_home_add_rolls_back_staging_failures() (
  setup_home_profiles
  local output auth="$homes/beta/auth.json"
  "$cli" home beta >/dev/null
  cp "$auth" "$HOME/beta.before"
  cp "$CODEX_HOME/auth.json" "$HOME/default.before"
  export CODEX_AUTH_CODEX_BIN="$HOME/mock-codex"
  printf '%s\n' '#!/bin/bash' '[[ ${2:-} == status ]] || { touch "$HOME/started"; cp "$HOME/incoming" "$CODEX_HOME/auth.json"; }' > "$CODEX_AUTH_CODEX_BIN"
  printf '{"tokens":{"account_id":"acct_beta","id_token":"%s"}}\n' "$beta_id" > "$HOME/incoming"
  printf '%s\n' '#!/bin/bash' '[[ $* != *auth.json.unmatched.* ]] || exit 1' 'exec /usr/bin/mktemp "$@"' > "$HOME/mktemp"
  chmod +x "$CODEX_AUTH_CODEX_BIN" "$HOME/mktemp"
  if output=$(PATH="$HOME:$PATH" "$cli" add beta 2>&1); then fail "add ignored allocation failure"; fi
  [[ ! -e "$HOME/started" ]] || fail "login started before staging was reserved"
  cmp -s "$HOME/default.before" "$CODEX_HOME/auth.json" || fail "allocation failure changed default"

  mv "$HOME/mktemp" "$HOME/unused"
  printf '%s\n' '#!/bin/bash' 'if [[ ${!#} == *auth.json.unmatched.* ]]; then echo partial > "${!#}"; exit 1; fi' 'exec /bin/mv "$@"' > "$HOME/mv"
  printf '%s\n' '#!/bin/bash' '[[ $* != *auth.json.unmatched.* && ${!#} != *auth.json.pre-add ]] || exit 1' 'exec /bin/cp "$@"' > "$HOME/cp"
  chmod +x "$HOME/mv" "$HOME/cp"
  if output=$(PATH="$HOME:$PATH" "$cli" add beta 2>&1); then fail "add ignored staging failure"; fi
  cmp -s "$HOME/default.before" "$CODEX_HOME/auth.json" || fail "staging failure changed default"
  cmp -s "$HOME/beta.before" "$auth" || fail "staging failure changed beta"
  cmp -s "$HOME/incoming" "${output##*kept at }" || fail "staging failure lost incoming login"
  [[ "$(cat "$CODEX_HOME/accounts/current_profile")" == alpha ]] || fail "staging failure changed marker"

  # Interrupt after login has written auth.json, before the status check.
  printf '%s\n' '#!/bin/bash' 'cp "$HOME/incoming" "$CODEX_HOME/auth.json"' 'kill -TERM "$PPID"' > "$CODEX_AUTH_CODEX_BIN"
  if output=$("$cli" add beta 2>&1); then fail "add ignored interrupted login"; fi
  cmp -s "$HOME/default.before" "$CODEX_HOME/auth.json" || fail "interruption changed default"
  cmp -s "$HOME/incoming" "${output##*kept at }" || fail "interruption lost incoming login"

  # A byte-matched legacy snapshot may only have workspace metadata.
  printf '{"accountId":"acct_alpha"}\n' > "$profiles/alpha/meta.json"
  sed 's/rt_alpha/renewed/' "$HOME/default.before" > "$HOME/incoming"
  if output=$("$cli" add beta 2>&1); then fail "interrupted renewal reported success"; fi
  cmp -s "$HOME/incoming" "$CODEX_HOME/auth.json" || fail "interruption restored a spent default"
  cmp -s "$HOME/incoming" "$profiles/alpha/auth.json" || fail "interruption left alpha stale"
  grep -q sub_alpha "$profiles/alpha/meta.json" || fail "renewal did not rebuild legacy metadata"
  cmp -s "$HOME/beta.before" "$auth" || fail "interruption replaced beta"
  [[ ! -e "$CODEX_HOME/auth.json.pre-add" ]] || fail "left a spent stash"

  # The ID token has only email; both bearers independently identify alpha by subject.
  local id bearer
  id=$(make_jwt alpha@example.com '' 1900000000)
  bearer=$(make_jwt '' sub_alpha 1900000000)
  printf '{"tokens":{"account_id":"acct_alpha","id_token":"%s","access_token":"%sold","refresh_token":"spent"}}\n' "$id" "$bearer" > "$CODEX_HOME/auth.json"
  printf '{"tokens":{"account_id":"acct_alpha","id_token":"%s","access_token":"%snew","refresh_token":"fresh"}}\n' "$id" "$bearer" > "$HOME/incoming"
  if output=$("$cli" add beta 2>&1); then fail "interrupted bearer renewal reported success"; fi
  cmp -s "$HOME/incoming" "$CODEX_HOME/auth.json" || fail "matching bearer restored a spent default"
  cmp -s "$HOME/incoming" "$profiles/alpha/auth.json" || fail "matching bearer left alpha stale"

  printf '{"tokens":{"account_id":"acct_alpha","id_token":"%s","access_token":"%sother"}}\n' "$(make_jwt other@example.com '' 1900000000)" "$bearer" > "$HOME/incoming"
  if output=$("$cli" add beta 2>&1); then fail "accepted conflicting ID"; fi
  cmp -s "$HOME/incoming" "${output##*kept at }" || fail "matching bearer masked a conflicting ID"
  cmp -s "$profiles/alpha/auth.json" "$CODEX_HOME/auth.json" || fail "conflicting ID replaced default"

  # The new bearer shares only email with the new ID. The ID must also match the old subject.
  printf '{"tokens":{"account_id":"acct_alpha","id_token":"%s","access_token":"%snew"}}\n' "$id" "$id" > "$HOME/incoming"
  if output=$("$cli" add beta 2>&1); then fail "accepted partial bridge"; fi
  cmp -s "$HOME/incoming" "${output##*kept at }" || fail "email alone replaced the stashed bearer"
  printf '{"tokens":{"account_id":"acct_alpha","id_token":"%s","access_token":"%snew","refresh_token":"linked"}}\n' "$(make_jwt alpha@example.com sub_alpha 1900000000)" "$id" > "$HOME/incoming"
  if output=$("$cli" add beta 2>&1); then fail "interrupted linked renewal reported success"; fi
  cmp -s "$HOME/incoming" "$CODEX_HOME/auth.json" || fail "linked renewal restored a spent default"
  cmp -s "$HOME/incoming" "$profiles/alpha/auth.json" || fail "linked renewal left alpha stale"
  cmp -s "$HOME/beta.before" "$auth" || fail "linked renewal replaced beta"
)

test_pick_ranks_only_live_headroom_across_snapshots_and_homes() (
  setup_home_profiles pick_pro
  export MOCK_REQUEST_LOG="$HOME/requests"
  start_home_mock token_stale
  local output
  if output=$("$cli" pick --homes-only 2>/dev/null); then fail "pick accepted a snapshot without any homes"; fi
  [[ -z "$output" ]] || fail "pick printed a name without any homes"
  [[ ! -s "$MOCK_REQUEST_LOG" ]] || fail "pick requested usage without any homes"
  "$cli" home beta >/dev/null
  [[ "$("$cli" pick --homes-only --need weekly)" == beta ]] || fail "weekly pick should exclude the winning snapshot"
  if output=$("$cli" pick --plan plus --homes-only 2>&1); then fail "pick fell back to a plus snapshot"; fi
  assert_contains "$output" "No matching profile"
  [[ ! -e "$profiles/alpha/usage.json" ]] || fail "homes-only refreshed a snapshot"
  create_profile_fixture "$CODEX_HOME" spent spent@example.com acct_spent pick_spent
  create_profile_fixture "$CODEX_HOME" stale stale@example.com acct_stale
  printf '%s\n' '{"plan_type":"plus","rate_limit":{"primary_window":{"used_percent":0},"secondary_window":{"used_percent":0}}}' > "$profiles/stale/usage.json"
  [[ "$("$cli" pick)" == beta ]] || fail "default pick should choose the best live 5h window"
  [[ "$("$cli" pick --need weekly)" == alpha ]] || fail "weekly pick used the wrong window"
  [[ "$("$cli" pick --plan plus --need 5h)" == alpha ]] || fail "plus pick accepted spent or stale usage"
  [[ "$("$cli" pick --need weekly --plan pro)" == beta ]] || fail "pro pick missed a home"
  cmp -s "$profiles/alpha/auth.json" "$CODEX_HOME/auth.json" || fail "pick switched profiles"
)

test_cron_picker_includes_separate_homes() (
  setup_home_profiles
  "$cli" home beta >/dev/null
  local stub_dir output
  stub_dir=$(make_stub_codex_dir)
  printf '%s\n' '#!/bin/bash' 'grep "^beta"' > "$stub_dir/fzf"
  chmod +x "$stub_dir/fzf"
  export PATH="$(make_fake_crontab_dir):$stub_dir:$PATH" CODEX_AUTH_FAKE_CRONTAB_FILE="$HOME/jobs"
  export CODEX_AUTH_FORCE_FZF=1 CODEX_AUTH_DISABLE_WHIPTAIL=1
  : > "$HOME/jobs"
  output=$(printf '2\n\n09:05\n\n' | "$cli" cron setup 2>&1) || fail "cron home picker failed: $output"
  assert_contains "$(cat "$HOME/jobs")" "# target: beta"
)

test_home_refresh_touch_and_cron_stay_isolated() (
  setup_home_profiles
  export MOCK_ROTATED_ID="$(make_jwt beta@example.com sub_beta 1781432921)"
  start_home_mock separate
  local auth="$homes/beta/auth.json" stub_dir output
  stub_dir=$(make_rotating_touch_codex)
  export CODEX_AUTH_CODEX_BIN="$stub_dir/codex" TOUCH_HOME_LOG="$HOME/exec-home"
  "$cli" home beta >/dev/null
  # Even a later login to the same account has its own independent chain.
  printf '%s\n' '{"tokens":{"account_id":"acct_beta","refresh_token":"rt_separate","access_token":"separate"}}' > "$CODEX_HOME/auth.json"
  cp "$CODEX_HOME/auth.json" "$HOME/before"
  "$cli" refresh-tokens --force beta >/dev/null 2>&1 || fail "home refresh failed"
  grep -q rotated_rt_beta "$auth" || fail "refresh did not rotate the home chain"
  "$cli" touch beta >/dev/null 2>&1 || fail "home touch failed"
  grep -q rt_touched_acct_beta "$auth" || fail "touch did not write to the home"
  output=$("$cli" cron run home-test beta 2>&1) || fail "home cron run failed: $output"
  grep -q rotated_rt_touched_acct_beta "$auth" || fail "cron did not rotate the touched chain"
  grep -q '"source": "live"' "$profiles/beta/usage.json" || fail "cron did not record mock usage"
  [[ "$(cat "$TOUCH_HOME_LOG")" == "$homes/beta" ]] || fail "expected exactly one exec in beta's home"
  [[ "$(readlink "$profiles/beta/auth.json")" == "$auth" ]] || fail "rotation replaced the home link"
  cmp -s "$HOME/before" "$CODEX_HOME/auth.json" || fail "home operation changed default auth"
  [[ "$(cat "$CODEX_HOME/accounts/current_profile")" == alpha ]] || fail "home operation changed the marker"
)

test_home_refresh_releases_only_unsent_reservations() (
  setup_home_profiles
  local auth="$homes/beta/auth.json" output
  "$cli" home beta >/dev/null
  export MOCK_ROTATED_ID="$beta_id" MOCK_REQUEST_LOG="$HOME/requests"
  start_home_mock
  # Fail before sending to this address, whether reached directly or via redirect.
  export REAL_PYTHON=$(command -v python3) MOCK_REFUSED_URL="$(cat "$HOME/port.refused")"
  cat > "$HOME/python3" <<'SCRIPT'
#!/bin/bash
if [[ ${11:-} != "$CODEX_AUTH_TOKEN_URL" ]]; then exec "$REAL_PYTHON" "$@"; fi
{
  cat <<'PY'
import os, socket
from urllib.parse import urlsplit
refused = urlsplit(os.environ['MOCK_REFUSED_URL'])
real_connect = socket.create_connection
def connect(address, *args, **kwargs):
    if address == (refused.hostname, refused.port):
        with open(os.environ['MOCK_REQUEST_LOG'], 'a') as log:
            print('REFUSED', file=log)
        raise ConnectionRefusedError()
    return real_connect(address, *args, **kwargs)
socket.create_connection = connect
PY
  cat
} | "$REAL_PYTHON" "$@"
SCRIPT
  chmod +x "$HOME/python3"
  export PATH="$HOME:$PATH"
  if output=$(CODEX_AUTH_TOKEN_URL="$MOCK_REFUSED_URL" "$cli" refresh-tokens --force beta 2>&1); then
    fail "refused connection reported success"
  fi
  assert_contains "$output" "could not connect; nothing sent"
  [[ $(cat "$MOCK_REQUEST_LOG") == REFUSED ]] || fail "expected refusal before any POST"
  "$cli" env beta >/dev/null || fail "initial refusal blocked the home"
  "$cli" refresh-tokens --force beta >/dev/null 2>&1 || fail "initial refusal blocked retry"
  grep -q rotated_rt_beta "$auth" || fail "retry did not rotate the home"

  # A refused redirect happens after the original server received the POST.
  sed 's/rotated_rt_beta/rt_redirect/' "$auth" > "$HOME/redirect"
  mv "$HOME/redirect" "$auth"
  : > "$MOCK_REQUEST_LOG"
  if "$cli" refresh-tokens --force beta >/dev/null 2>&1; then fail "redirect reported success"; fi
  if output=$("$cli" refresh-tokens --force beta 2>&1); then fail "retried after redirect"; fi
  assert_contains "$output" "already spent"
  [[ $(cat "$MOCK_REQUEST_LOG") == $'POST /oauth/token\nREFUSED' ]] || fail "expected exactly one POST before refusal"
)

test_home_refresh_preserves_unverified_rotations() (
  setup_home_profiles
  local auth="$homes/beta/auth.json" output attempt command
  "$cli" home beta >/dev/null
  cp "$auth" "$HOME/before"
  cp "$profiles/beta/meta.json" "$HOME/meta.before"
  export MOCK_ROTATED_ID="$beta_id" MOCK_ROTATED_ACCESS=opaque MOCK_REQUEST_LOG="$HOME/requests"
  export CODEX_AUTH_CODEX_BIN="$HOME/mock-codex"
  printf '%s\n' '#!/bin/bash' 'if [[ $1 == exec ]]; then touch "$HOME/started"; elif [[ ${2:-} != status ]]; then cp "$HOME/incoming" "$CODEX_HOME/auth.json"; fi' > "$CODEX_AUTH_CODEX_BIN"
  chmod +x "$CODEX_AUTH_CODEX_BIN"
  start_home_mock
  for attempt in beta replacement partial interrupted write; do
    sed "s/rt_beta/rt_$attempt/" "$HOME/before" > "$auth"
    cp "$auth" "$HOME/installed"
    : > "$MOCK_REQUEST_LOG"
    # Limit only the client: the large mock response cannot fit in the reserved file.
    if output=$(ulimit -f 128; "$cli" refresh-tokens --force beta 2>&1); then fail "installed invalid rotation"; fi
    case "$attempt" in
      partial) assert_contains "$output" "incomplete replacement" ;;
      interrupted) assert_contains "$output" "interrupted or unreadable" ;;
      write) assert_contains "$output" "Cannot save recovery data" ;;
      *) assert_contains "$output" "Cannot verify the login" ;;
    esac
    printf '%s\n' "$output" >> "$HOME/errors"
    cat "$profiles/beta/usage.json" >> "$HOME/errors"
    for command in touch env; do
      if output=$("$cli" "$command" beta 2>&1); then fail "$command accepted spent token"; fi
      assert_contains "$output" "codex-auth add beta"
      assert_not_contains "$output" "CODEX_HOME="
      printf '%s\n' "$output" >> "$HOME/errors"
    done
    [[ ! -e "$HOME/started" ]] || fail "touch launched Codex with a spent token"
    if output=$("$cli" refresh-tokens --force beta 2>&1); then fail "accepted spent token"; fi
    assert_contains "$output" "already spent"
    printf '%s\n' "$output" >> "$HOME/errors"
    [[ $(cat "$MOCK_REQUEST_LOG") == 'POST /oauth/token' ]] || fail "retried a spent refresh token"
    cmp -s "$HOME/installed" "$auth" || fail "invalid rotation replaced home login"
    cmp -s "$HOME/meta.before" "$profiles/beta/meta.json" || fail "invalid rotation changed metadata"
  done
  python3 -I -S - "$auth" "$HOME/errors" <<'PY'
import hashlib, json, stat, sys
from pathlib import Path
home = Path(sys.argv[1]).parent
errors = Path(sys.argv[2]).read_text()
assert len(list(home.glob('auth.json.rotated.*'))) == 5
assert not list(home.glob('.spent.*'))
for name in ('beta', 'replacement', 'partial', 'interrupted', 'write'):
    spent = 'rt_' + name
    digest = hashlib.sha256(spent.encode()).hexdigest()
    assert digest not in errors and spent not in errors
    path = home / ('auth.json.rotated.' + digest)
    assert path.is_file()
    assert stat.S_IMODE(path.stat().st_mode) == 0o600
    if name in ('interrupted', 'write'):
        continue
    tokens = json.loads(path.read_text())['tokens']
    assert tokens['refresh_token'] == 'rotated_' + spent
    assert tokens.get('access_token') == (None if name == 'partial' else 'opaque')
PY
  # Profiles tried on an earlier build may still have the separate marker.
  sed 's/rt_beta/rt_previous/' "$HOME/before" > "$auth"
  python3 -I -S - "$homes/beta/.spent.auth.json.rotated.previous" <<'PY'
import hashlib, sys
from pathlib import Path
Path(sys.argv[1]).write_bytes(hashlib.sha256(b'rt_previous').digest())
PY
  if "$cli" env beta >/dev/null 2>&1; then fail "ignored earlier spent marker"; fi
  sed 's/rt_beta/rt_new_login/' "$HOME/before" > "$HOME/incoming"
  "$cli" add beta >/dev/null 2>&1 || fail "recovery blocked re-login"
  "$cli" env beta >/dev/null || fail "recovery blocked a fresh login"
  cmp -s "$HOME/incoming" "$auth" || fail "did not install fresh login"
)

test_list_and_refresh_distinguish_live_cached_and_failed_homes() (
  setup_home_profiles pick_pro
  start_home_mock
  local output alpha beta
  "$cli" home beta >/dev/null
  write_usage_error_fixture "$CODEX_HOME" beta "old usage error"
  output=$("$cli" refresh-usage beta --utc 2>&1)
  assert_contains "$output" "Refreshing 1/1: beta"
  assert_contains "$output" "unavailable  snapshot"
  assert_not_contains "$output" "old usage error"
  [[ ! -e "$profiles/alpha/usage.json" ]] || fail "targeted refresh queried alpha"

  output=$("$cli" list --utc)
  assert_contains "$output" "HOME"
  assert_contains "$output" "USAGE"
  alpha=$(printf '%s\n' "$output" | grep 'alpha@example.com')
  beta=$(printf '%s\n' "$output" | grep 'beta@example.com')
  assert_contains "$alpha" "* alpha"
  assert_contains "$alpha" "5h 84%"
  [[ "$alpha" == *"live "*" snapshot" ]] || fail "expected live snapshot usage"
  assert_contains "$beta" "5h 95%"
  [[ "$beta" == *"live "*" $homes/beta" ]] || fail "expected live home usage"

  cp "$profiles/beta/usage.json" "$HOME/cache"
  output=$(CODEX_AUTH_USAGE_URL=http://127.0.0.1:9/usage "$cli" list)
  beta=$(printf '%s\n' "$output" | grep 'beta@example.com')
  assert_contains "$beta" "cached (failed)  $homes/beta"
  assert_contains "$beta" "5h 95%"
  cmp -s "$profiles/beta/usage.json" "$HOME/cache" || fail "offline list replaced cache"
  if output=$(CODEX_AUTH_USAGE_URL=http://127.0.0.1:9/usage "$cli" refresh beta 2>&1); then
    fail "offline refresh succeeded"
  fi
  assert_contains "$output" "cached (failed)  $homes/beta"
  assert_contains "$output" "5h 95%"
  assert_contains "$output" "Refresh issue: 1 profile"
  output=$("$cli" list)
  assert_not_contains "$output" "Refresh issue:"
  assert_not_contains "$output" "cached"
  cmp -s "$profiles/alpha/auth.json" "$CODEX_HOME/auth.json" || fail "usage lookup switched profiles"
)

test_list_uses_only_the_homes_own_session_estimates() (
  setup_home_profiles
  start_home_mock "" "$beta_access"
  local now output
  "$cli" home beta >/dev/null
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  write_session_rate_limit_rollout_fixture "$CODEX_HOME" "2026/12/12" rollout-default "$now" 1 2
  write_session_rate_limit_rollout_fixture "$homes/beta" "2026/12/12" rollout-beta "$now" 25 30
  output=$("$cli" list)
  assert_contains "$output" "~75%"
  assert_contains "$output" "~70%"
  assert_not_contains "$output" "~99%"
)

test_home_requires_a_matching_user_claim() (
  setup_home_profiles
  local auth="$homes/beta/auth.json"
  "$cli" home beta >/dev/null
  # Older metadata has email but no subject. A workspace alone is never enough.
  printf '%s\n' '{"tokens":{"account_id":"acct_beta"}}' > "$auth"
  if "$cli" env beta >/dev/null 2>&1; then fail "accepted only a workspace ID"; fi
  printf '%s\n' '{"accountId":"acct_beta","subject":"sub_beta","email":"beta@example.com"}' > "$profiles/beta/meta.json"
  printf '{"tokens":{"account_id":"acct_beta","access_token":"%s"}}\n' "$(make_jwt '' sub_beta 1900000000)" > "$auth"
  "$cli" env beta >/dev/null || fail "rejected matching subject without email"
  printf '{"tokens":{"account_id":"acct_beta","id_token":"%s"}}\n' "$(make_jwt beta@example.com sub_other 1900000000)" > "$auth"
  if "$cli" env beta >/dev/null 2>&1; then fail "email overrode a conflicting subject"; fi
  printf '{"tokens":{"account_id":"acct_beta","id_token":"%s"}}\n' "$(make_jwt other@example.com sub_beta 1900000000)" > "$auth"
  if "$cli" env beta >/dev/null 2>&1; then fail "subject overrode a conflicting email"; fi
  printf '{"tokens":{"account_id":"acct_beta","id_token":"%s"}}\n' "$(make_jwt BETA@example.com '' 1900000000)" > "$auth"
  "$cli" env beta >/dev/null || fail "rejected matching email without subject"
)

test_home_checks_bearer_identity_even_with_matching_id_token() (
  setup_home_profiles
  local auth="$homes/beta/auth.json" bearer
  "$cli" home beta >/dev/null
  export MOCK_REQUEST_LOG="$HOME/requests"
  start_home_mock
  for bearer in opaque "$(make_jwt '' '' 1900000000)" \
      "$(make_jwt other@example.com sub_beta 1900000000)" "$(make_jwt beta@example.com sub_other 1900000000)"; do
    printf '{"tokens":{"account_id":"acct_beta","id_token":"%s","access_token":"%s"}}\n' "$beta_id" "$bearer" > "$auth"
    if "$cli" refresh beta >/dev/null 2>&1; then fail "ID token masked an unverifiable bearer"; fi
  done
  # With email-only metadata, an access subject must be tied to that email.
  bearer=$(make_jwt '' sub_beta 1900000000)
  printf '{"tokens":{"account_id":"acct_beta","id_token":"%s","access_token":"%s"}}\n' "$(make_jwt beta@example.com '' 1900000000)" "$bearer" > "$auth"
  if "$cli" refresh beta >/dev/null 2>&1; then fail "accepted an unrelated bearer subject"; fi
  [[ ! -s "$MOCK_REQUEST_LOG" ]] || fail "unverified bearer reached the mock"
  printf '{"tokens":{"account_id":"acct_beta","id_token":"%s","access_token":"%s"}}\n' "$beta_id" "$bearer" > "$auth"
  "$cli" refresh beta >/dev/null 2>&1 || fail "rejected matching subject with legacy metadata"
)

test_home_refuses_a_different_login() (
  setup_home_profiles
  local output auth="$homes/beta/auth.json"
  printf '%s\n' '{"accountId":"acct_beta","subject":"sub_beta"}' > "$profiles/beta/meta.json"
  "$cli" home beta >/dev/null
  cp "$auth" "$HOME/beta.before"
  cp "$profiles/beta/meta.json" "$HOME/meta.before"
  # A second user in the same workspace has the same account_id.
  create_profile_fixture_with_jwts "$HOME" other other@example.com acct_beta 1790000000 1790000000
  cp "$HOME/accounts/profiles/other/auth.json" "$auth"
  export MOCK_REQUEST_LOG="$HOME/requests" CODEX_AUTH_CODEX_BIN="$HOME/mock-codex"
  printf '%s\n' '#!/bin/bash' ': > "$HOME/started"' > "$CODEX_AUTH_CODEX_BIN"
  chmod +x "$CODEX_AUTH_CODEX_BIN"
  start_home_mock
  export CODEX_AUTH_USAGE_URL="${CODEX_AUTH_USAGE_URL}-unused"
  export CODEX_AUTH_RESET_CREDITS_URL="${CODEX_AUTH_USAGE_URL%/*}/reset-credits"
  if output=$("$cli" refresh beta 2>&1); then fail "queried another user's usage"; fi
  assert_contains "$output" "Cannot verify the login"
  if "$cli" reset beta --yes >/dev/null 2>&1; then fail "redeemed another user's credits"; fi
  if "$cli" refresh-tokens --force beta >/dev/null 2>&1; then fail "rotated another user's login"; fi
  if "$cli" touch beta >/dev/null 2>&1; then fail "touched another user's home"; fi
  if "$cli" env beta >/dev/null 2>&1; then fail "exported another user's home"; fi
  [[ ! -e "$HOME/started" && ! -s "$MOCK_REQUEST_LOG" ]] || fail "a mismatched login reached Codex or the mock"
  cmp -s "$HOME/meta.before" "$profiles/beta/meta.json" || fail "changed beta's identity"
  cmp -s "$HOME/accounts/profiles/other/auth.json" "$auth" || fail "changed the other login"

  # A valid launch can also end with a different login. Don't truncate meta.
  cp "$HOME/beta.before" "$auth"
  printf '%s\n' '#!/bin/bash' 'cp "$HOME/accounts/profiles/other/auth.json" "$CODEX_HOME/auth.json"' > "$CODEX_AUTH_CODEX_BIN"
  if "$cli" touch beta >/dev/null 2>&1; then fail "accepted a login change during touch"; fi
  cmp -s "$HOME/accounts/profiles/other/auth.json" "$auth" || fail "mock did not swap the home login"
  cmp -s "$HOME/meta.before" "$profiles/beta/meta.json" || fail "touch replaced beta's identity"
)

test_home_reset_rechecks_login_after_usage() (
  setup_home_profiles
  "$cli" home beta >/dev/null
  cp "$profiles/alpha/auth.json" "$HOME/swap"
  export MOCK_SWAP_HOME=1 MOCK_REQUEST_LOG="$HOME/requests"
  start_home_mock
  local output
  if output=$(CODEX_AUTH_USAGE_URL="${CODEX_AUTH_USAGE_URL}-unused" CODEX_AUTH_RESET_CREDITS_URL="${CODEX_AUTH_USAGE_URL%/*}/reset-credits" "$cli" reset beta --yes 2>&1); then
    fail "reset redeemed after the home login changed"
  fi
  assert_contains "$output" "Cannot verify the login"
  assert_contains "$(cat "$MOCK_REQUEST_LOG")" "GET /usage-unused"
  assert_not_contains "$(cat "$MOCK_REQUEST_LOG")" "POST"
)

test_home_usage_refresh_does_not_fall_back_to_default_login() (
  setup_home_profiles
  start_home_mock "$beta_access"
  local output
  "$cli" home beta >/dev/null
  # A stale marker and a separate, working login must not mask a failed home.
  printf 'beta\n' > "$CODEX_HOME/accounts/current_profile"
  printf '%s\n' '{"tokens":{"account_id":"acct_beta","access_token":"separate"}}' > "$CODEX_HOME/auth.json"
  if output=$("$cli" refresh beta 2>&1); then fail "refresh used the default login after the home returned 401"; fi
  assert_contains "$output" "token_expired"
  assert_contains "$output" "unavailable (failed)  $homes/beta"
  output=$("$cli" list)
  assert_contains "$output" "unavailable (failed)  $homes/beta"
  assert_contains "$output" "token_expired"
  [[ -L "$profiles/beta/auth.json" ]] || fail "usage refresh replaced the home link"
  grep -q token_beta "$homes/beta/auth.json" || fail "usage refresh overwrote the home"
)

test_cron_add_lists_and_deletes_managed_touch_job() {
  local home_dir stub_codex_dir fake_crontab_dir crontab_file output list_output delete_output crontab_body
  home_dir=$(mktemp -d)
  crontab_file=$(mktemp)
  stub_codex_dir=$(make_stub_codex_dir)
  fake_crontab_dir=$(make_fake_crontab_dir)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta" "token_beta"
  printf '# unmanaged user job\n5 4 * * * echo keep\n' > "$crontab_file"

  output=$(PATH="$fake_crontab_dir:$stub_codex_dir:$PATH" CODEX_HOME="$home_dir" CODEX_AUTH_FAKE_CRONTAB_FILE="$crontab_file" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" cron add --time 08:30 --yes 2>&1)

  assert_contains "$output" "Installed codex-auth touch cron job 'daily-0830-all'"
  assert_contains "$output" "Cron: 30 8 * * *"
  assert_contains "$output" "Command: codex-auth refresh-tokens --all"
  crontab_body=$(cat "$crontab_file")
  assert_contains "$crontab_body" "# unmanaged user job"
  assert_contains "$crontab_body" "# BEGIN codex-auth touch daily-0830-all"
  assert_contains "$crontab_body" "# schedule: daily at 08:30"
  assert_contains "$crontab_body" "# target: --all"
  assert_contains "$crontab_body" "30 8 * * *"
  assert_contains "$crontab_body" "cron run daily-0830-all --all"
  assert_contains "$crontab_body" "CODEX_HOME="
  assert_contains "$crontab_body" "PATH="
  assert_not_contains "$crontab_body" "CODEX_AUTH_CODEX_BIN="
  assert_contains "$crontab_body" "touch.log"
  assert_contains "$crontab_body" "# END codex-auth touch daily-0830-all"

  list_output=$(PATH="$fake_crontab_dir:$stub_codex_dir:$PATH" CODEX_HOME="$home_dir" CODEX_AUTH_FAKE_CRONTAB_FILE="$crontab_file" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" cron list)
  assert_contains "$list_output" "CODEX-AUTH TOUCH CRON JOBS"
  assert_contains "$list_output" "daily-0830-all"
  assert_contains "$list_output" "daily at 08:30"
  assert_contains "$list_output" "all profiles"

  delete_output=$(PATH="$fake_crontab_dir:$stub_codex_dir:$PATH" CODEX_HOME="$home_dir" CODEX_AUTH_FAKE_CRONTAB_FILE="$crontab_file" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" cron delete daily-0830-all --yes 2>&1)
  assert_contains "$delete_output" "Deleted codex-auth touch cron job 'daily-0830-all'"
  crontab_body=$(cat "$crontab_file")
  assert_contains "$crontab_body" "# unmanaged user job"
  assert_not_contains "$crontab_body" "daily-0830-all"
}

# Everything a cron test needs: a home with one profile, a fake crontab, a CLI.
setup_cron_fixture() {
  HOME=$(mktemp -d)
  export HOME NO_COLOR=1 CODEX_AUTH_FAKE_CRONTAB_FILE="$HOME/crontab"
  export CODEX_HOME="$HOME/.codex"
  export PATH="$(make_fake_crontab_dir):$PATH"
  create_profile_fixture "$CODEX_HOME" alpha alpha@example.com acct_alpha
  cli="$ROOT_DIR/bin/codex-auth"
}

test_cron_keeps_edits_during_confirmation() (
  setup_cron_fixture
  local output status=0
  export CODEX_AUTH_CRONTAB_FILE="$HOME/crontab" CODEX_AUTH_FORCE_WHIPTAIL=1
  printf '5 4 * * * echo keep\n' > "$HOME/job"
  printf '%s\n' '#!/bin/bash' 'cat "$HOME/job" >> "$CODEX_AUTH_CRONTAB_FILE"' > "$HOME/whiptail"
  chmod +x "$HOME/whiptail"
  output=$(PATH="$HOME:$PATH" "$cli" cron add --time 08:30 2>&1) || status=$?
  cmp -s "$HOME/job" "$HOME/crontab" || fail "cron overwrote a job added during confirmation"
  [[ $status -ne 0 ]] || fail "cron reported success after a concurrent edit"
  assert_contains "$output" "crontab changed"
  assert_contains "$output" "again"

  "$cli" cron add --time 08:30 --yes >/dev/null 2>&1
  mkfifo "$HOME/reply"
  "$cli" cron delete --all < "$HOME/reply" 2> "$HOME/prompt" &
  local pid=$!
  exec 7> "$HOME/reply"
  wait_for_file "$HOME/prompt" || fail "missing delete prompt"
  cat "$HOME/job" >> "$HOME/crontab"
  cp "$HOME/crontab" "$HOME/before"
  echo y >&7
  exec 7>&-
  ! wait "$pid" || fail "cron delete ignored an edit during confirmation"
  cmp -s "$HOME/before" "$HOME/crontab" || fail "cron delete changed the edited crontab"
)

test_cron_edits_from_different_homes_share_one_lock() (
  setup_cron_fixture
  local n holder output pids=()
  printf '5 4 * * * echo keep\n' > "$HOME/crontab"
  # A slow read: without a shared lock the last writer drops the other jobs.
  sed 's/^    cat "$crontab_file"/&; sleep 0.3/' "$(command -v crontab)" > "$HOME/slow" && cat "$HOME/slow" > "$(command -v crontab)"
  for n in 1 2 3; do
    create_profile_fixture "$HOME/home$n" alpha alpha@example.com acct_alpha
    # A lock directory left by an interrupted older version must not matter.
    mkdir "$HOME/home$n/accounts/cron.lock"
    CODEX_HOME="$HOME/home$n" /bin/bash "$cli" cron add --time 08:30 --id "job$n" --yes >/dev/null 2>&1 &
    pids+=("$!")
  done
  for n in "${pids[@]}"; do wait "$n" || fail "a concurrent cron add failed"; done
  [[ $(grep -c '^# BEGIN codex-auth touch job[123]$' "$HOME/crontab") -eq 3 ]] || fail "concurrent cron adds lost a job: $(cat "$HOME/crontab")"
  assert_contains "$(cat "$HOME/crontab")" "echo keep"

  # An override file is its own lock, freed by the kernel when the holder dies.
  export CODEX_AUTH_CRONTAB_FILE="$HOME/override"
  python3 -I -S -c 'import fcntl, sys, time; f = open(sys.argv[1], "a"); fcntl.flock(f, fcntl.LOCK_EX); open(sys.argv[2], "w").write("held"); time.sleep(30)' "$HOME/override" "$HOME/held" &
  holder=$!
  wait_for_file "$HOME/held" || fail "lock holder did not start"
  ! output=$(CODEX_AUTH_LOCK_WAIT=0 /bin/bash "$cli" cron add --time 08:30 --yes 2>&1) || fail "cron add ignored a held crontab lock"
  assert_contains "$output" "Another codex-auth cron edit is running"
  [[ ! -s "$HOME/override" ]] || fail "cron add wrote without the lock"
  kill -9 "$holder"; wait "$holder" 2>/dev/null || true
  CODEX_AUTH_LOCK_WAIT=0 /bin/bash "$cli" cron add --time 08:30 --yes >/dev/null 2>&1 || fail "the lock outlived its holder"
  [[ $(grep -c BEGIN "$HOME/override") -eq 1 ]] || fail "expected one job in the override file"
)

test_cron_aborts_on_any_crontab_read_failure() (
  setup_cron_fixture
  local failure output
  for failure in 'exit 1' 'exit 75' 'echo "no crontab for me" >&2; exit 2' 'echo partial; echo "no crontab for me" >&2; exit 1'; do
    printf '#!/usr/bin/env bash\nif [[ "$1" == -l ]]; then %s; fi\necho written > "%s"\n' "$failure" "$HOME/written" > "$(command -v crontab)"
    ! output=$(/bin/bash "$cli" cron add --time 08:30 --yes 2>&1) || fail "cron add accepted a failed read: $failure"
    assert_contains "$output" "Could not read the current crontab"
    ! /bin/bash "$cli" cron delete --all --yes >/dev/null 2>&1 || fail "cron delete accepted a failed read: $failure"
    [[ ! -e "$HOME/written" ]] || fail "the crontab was replaced after a failed read: $failure"
  done
)

test_cron_delete_keeps_everything_outside_intact_blocks() (
  setup_cron_fixture
  local output
  # A form feed and a Latin-1 byte: lines we do not own must stay byte for byte.
  printf '1 1 * * * echo a\fb \351\n# BEGIN codex-auth touch damaged\n2 2 * * * echo damaged\n3 3 * * * echo user\n' > "$HOME/head"
  printf '# BEGIN codex-auth touch mixed\n4 4 * * * echo job\n5 5 * * * echo user2\n# END codex-auth touch mixed\n6 6 * * * echo no-newline' > "$HOME/tail"
  { cat "$HOME/head"; printf '# BEGIN codex-auth touch %s\n# target: --all\n7 7 * * * echo managed\n# END codex-auth touch %s\n' good good damaged damaged; cat "$HOME/tail"; } > "$HOME/crontab"

  output=$(/bin/bash "$cli" cron list 2>&1)
  assert_contains "$output" "good"
  assert_contains "$output" "left damaged cron block 'damaged' alone"
  assert_contains "$output" "left damaged cron block 'mixed' alone"
  /bin/bash "$cli" cron delete --all --yes >/dev/null 2>&1 || fail "cron delete --all failed"
  cat "$HOME/head" "$HOME/tail" | cmp - "$HOME/crontab" || fail "cron delete changed lines outside intact blocks"
)

test_cron_job_line_runs_under_cron() (
  setup_cron_fixture
  local line output python_dir
  mkdir "$HOME/100% dir"
  cd "$HOME/100% dir"
  create_profile_fixture "$PWD/rel" alpha alpha@example.com acct_alpha
  # No codex anywhere: the job does not run it. Paths are relative, the log's
  # directory is missing and the schedule is split over two lines.
  output=$(CODEX_AUTH_CODEX_BIN=no-such-codex CODEX_HOME=rel CODEX_AUTH_CRON_LOG_FILE=logs/a%b.log \
    /bin/bash "$cli" cron add --schedule $'30 8\n* *   1,3' --yes 2>&1) || fail "cron add failed: $output"
  line=$(grep '^30 8' "$HOME/crontab") || fail "no schedule line: $(cat "$HOME/crontab")"
  [[ "$line" == "30 8 * * 1,3 "* ]] || fail "schedule was not normalized: $line"
  python_dir=$(python3 -I -S -c 'import os, sys; print(os.path.dirname(sys.executable))')
  [[ ! -x "$python_dir/python3" ]] || assert_contains "$line" "PATH=$python_dir:"
  assert_not_contains "$line" "PATH=.:"
  # What cron does: an unescaped % ends the command, \% becomes %.
  line=$(python3 -I -S - "$line" <<'PY'
import re
import sys
command = sys.argv[1].split(None, 5)[5]
print(re.split(r'(?<!\\)%', command)[0].replace(r'\%', '%'))
PY
)
  # Cron's bare environment, plus the two stub addresses: never the real servers.
  ! (cd / && env -i HOME="$HOME" CODEX_AUTH_TOKEN_URL="$CODEX_AUTH_TOKEN_URL" CODEX_AUTH_USAGE_URL="$CODEX_AUTH_USAGE_URL" /bin/sh -c "$line") \
    || fail "the job hid a failed refresh"
  assert_contains "$(cat "$HOME/100% dir/logs/a%b.log")" "could not connect; nothing sent"
  assert_contains "$(cat "$HOME/100% dir/logs/a%b.log")" "END codex-auth refresh-tokens --all (job=custom-all status=1)"
  assert_contains "$(cat "$HOME/100% dir/logs/a%b.log")" "START codex-auth refresh-tokens --all (job=custom-all)"
  assert_not_contains "$(cat "$HOME/100% dir/logs/a%b.log")" "Unknown profile"

  cp "$HOME/crontab" "$HOME/before"
  ! output=$(CODEX_AUTH_CRON_PATH=:/usr/bin /bin/bash "$cli" cron add --time 08:30 --yes 2>&1) || fail "accepted an empty PATH entry"
  assert_contains "$output" "must be absolute"
  ! CODEX_AUTH_CRON_LOG_FILE=$'/tmp/a\nb' /bin/bash "$cli" cron add --time 08:30 --yes >/dev/null 2>&1 || fail "accepted a line break in the job"
  cmp "$HOME/before" "$HOME/crontab" || fail "a refused cron add changed the crontab"
)

test_installer_refuses_colliding_destinations() (
  local dir output args
  dir=$(mktemp -d)
  export PATH="$(make_stub_codex_dir):$PATH"
  mkdir "$dir/bin" && ln -s bin "$dir/link"
  for args in "$dir/bin" "$dir/link" "$dir/bin/../bin" "$dir/bin/codex-auth"; do
    ! output=$(bash "$ROOT_DIR/install.sh" --bin-dir "$dir/bin" --completion-dir "$args" 2>&1) || fail "installer accepted colliding --completion-dir $args"
    assert_contains "$output" "--completion-dir"
    [[ ! -e "$dir/bin/codex-auth" ]] || fail "a refused install left $dir/bin/codex-auth behind"
  done
)

test_installer_requires_a_supported_python() (
  local stub output
  stub=$(make_stub_codex_dir)
  # A python3 that fails the version check, like 3.7 or the macOS placeholder.
  printf '#!/bin/sh\nexit 1\n' > "$stub/python3" && chmod +x "$stub/python3"
  ! output=$(PATH="$stub:$PATH" bash "$ROOT_DIR/install.sh" --check-deps --skip-completions 2>&1) || fail "installer accepted an unsupported python3"
  assert_contains "$output" "3.8 or newer required"
)

test_installer_works_with_nothing_left_to_install() (
  # Bash 3.2 with set -u treats expanding an empty array as an error.
  local stub cmd
  stub=$(make_stub_codex_dir)
  for cmd in brew fzf; do printf '#!/bin/sh\n' > "$stub/$cmd" && chmod +x "$stub/$cmd"; done
  PATH="$stub:$PATH" /bin/bash "$ROOT_DIR/install.sh" --prefix "$(mktemp -d)" --skip-completions >/dev/null || fail "installer failed with every dependency present"
)

test_failed_install_keeps_executable() (
  local dir stub
  dir=$(mktemp -d)
  stub=$(make_stub_codex_dir)
  export PATH="$stub:$PATH"
  bash "$ROOT_DIR/install.sh" --bin-dir "$dir" --skip-completions >/dev/null
  cp "$dir/codex-auth" "$dir/before"
  printf '%s\n' '#!/bin/bash' 'echo partial > "${!#}"; exit 1' > "$stub/install"
  chmod +x "$stub/install"
  ! bash "$ROOT_DIR/install.sh" --bin-dir "$dir" --skip-completions >/dev/null 2>&1 || fail "ignored partial install"
  cmp -s "$dir/before" "$dir/codex-auth" || fail "partial install destroyed the executable"
  [[ -x "$dir/codex-auth" ]] || fail "lost execute permission"
)

test_failed_completion_update_can_retry() (
  local dir stub remote
  dir=$(mktemp -d)
  dir=$(cd "$dir" && pwd -P)
  stub=$(make_stub_codex_dir)
  remote=$(make_remote_release_fixture 9.9.9)
  echo '# new completion' >> "$remote/completions/codex-auth.bash"
  export PATH="$stub:$PATH"
  bash "$ROOT_DIR/install.sh" --bin-dir "$dir/bin" --completion-dir "$dir/comp" >/dev/null
  printf '%s\n' '#!/bin/bash' '[[ $2 != 0644 ]] || exit 1' "exec $(command -v install) \"\$@\"" > "$stub/install"
  chmod +x "$stub/install"
  export CODEX_AUTH_INSTALL_FROM="file://$remote"
  ! "$dir/bin/codex-auth" update >/dev/null 2>&1 || fail "ignored completion failure"
  rm "$stub/install"
  "$dir/bin/codex-auth" update >/dev/null 2>&1 || fail "retry failed"
  cmp -s "$remote/completions/codex-auth.bash" "$dir/comp/codex-auth" || fail "retry left stale completion"
  sed "s|^INSTALLED_COMPLETION_DIR=.*|INSTALLED_COMPLETION_DIR=$dir/comp|" "$remote/bin/codex-auth" > "$dir/expected"
  cmp "$dir/expected" "$dir/bin/codex-auth" || fail "retry left stale program"
)

test_update_reuses_a_custom_completion_dir() (
  local dir remote
  dir=$(mktemp -d)
  remote=$(make_remote_release_fixture 9.9.9)
  echo '# new completion' >> "$remote/completions/codex-auth.bash"
  export PATH="$(make_stub_codex_dir):$PATH"
  cd "$dir"
  bash "$ROOT_DIR/install.sh" --bin-dir tools --completion-dir "my 'comp" >/dev/null
  cd /
  CODEX_AUTH_INSTALL_FROM="file://$remote" "$dir/tools/codex-auth" update >/dev/null 2>&1 || fail "update failed"
  cmp "$remote/completions/codex-auth.bash" "$dir/my 'comp/codex-auth" || fail "update left the custom completion on the old version"
  grep -q "^INSTALLED_COMPLETION_DIR=.*comp" "$dir/tools/codex-auth" || fail "update forgot the completion directory"
)

test_failed_automatic_update_still_runs_the_command() (
  local home_dir remote output
  home_dir=$(mktemp -d)
  remote=$(mktemp -d)
  echo 9.9.9 > "$remote/VERSION" # and no install.sh to download
  create_profile_fixture "$home_dir" alpha alpha@example.com acct_alpha
  mkdir "$home_dir/bin" && cp "$ROOT_DIR/bin/codex-auth" "$home_dir/bin/"
  output=$(printf 'y\n' | NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_NO_UPDATE_CHECK=0 CODEX_AUTH_FORCE_UPDATE_CHECK=1 CODEX_AUTH_INSTALL_FROM="file://$remote" "$home_dir/bin/codex-auth" list 2>&1) || fail "list failed after a failed update: $output"
  assert_contains "$output" "Failed to download installer"
  assert_contains "$output" "Update failed"
  assert_contains "$output" "PROFILE"
)

test_update_check_stays_quiet_when_stdout_is_piped() (
  local home_dir remote
  home_dir=$(mktemp -d)
  remote=$(make_remote_release_fixture 9.9.9)
  create_profile_fixture "$home_dir" alpha alpha@example.com acct_alpha
  mkdir "$home_dir/bin" && cp "$ROOT_DIR/bin/codex-auth" "$home_dir/bin/"
  # stdin and stderr are a terminal, stdout is a pipe: codex-auth list | cat
  CODEX_HOME="$home_dir" CODEX_AUTH_NO_UPDATE_CHECK=0 CODEX_AUTH_INSTALL_FROM="file://$remote" \
    python3 -I -S - "$home_dir/bin/codex-auth" <<'PY' || fail "a piped command got the update prompt"
import os
import pty
import subprocess
import sys

master, slave = pty.openpty()
os.write(master, b'n\n')
result = subprocess.run([sys.argv[1], 'list'], stdin=slave, stdout=subprocess.PIPE, stderr=slave, timeout=30)
os.write(slave, b'END')
seen = b''
while b'END' not in seen:
    seen += os.read(master, 4096)
raise SystemExit(result.returncode or b'PROFILE' not in result.stdout or b'is available' in seen)
PY
)

test_cron_refuses_to_overwrite_when_crontab_cannot_be_read() {
  local home_dir stub_codex_dir failing_crontab_dir output status=0
  home_dir=$(mktemp -d)
  stub_codex_dir=$(make_stub_codex_dir)
  failing_crontab_dir=$(make_failing_crontab_dir)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"

  output=$(PATH="$failing_crontab_dir:$stub_codex_dir:$PATH" CODEX_HOME="$home_dir" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" cron add --time 08:30 --yes 2>&1) || status=$?

  [[ $status -ne 0 ]] || fail "expected cron add to fail when the current crontab cannot be read"
  assert_contains "$output" "permission denied reading crontab"
  assert_not_contains "$output" "Installed codex-auth touch cron job"
}

test_cron_delete_preserves_unrelated_lines_after_malformed_managed_block() {
  local home_dir stub_codex_dir fake_crontab_dir crontab_file output status=0 crontab_body
  home_dir=$(mktemp -d)
  crontab_file=$(mktemp)
  stub_codex_dir=$(make_stub_codex_dir)
  fake_crontab_dir=$(make_fake_crontab_dir)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  cat > "$crontab_file" <<'CRON'
# BEGIN codex-auth touch broken-job
# schedule: daily at 08:30
30 8 * * * echo broken
5 4 * * * echo keep
CRON

  output=$(PATH="$fake_crontab_dir:$stub_codex_dir:$PATH" CODEX_HOME="$home_dir" CODEX_AUTH_FAKE_CRONTAB_FILE="$crontab_file" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" cron delete broken-job --yes 2>&1) || status=$?

  [[ $status -ne 0 ]] || fail "expected malformed managed block deletion to fail safely"
  assert_contains "$output" "No matching codex-auth touch cron job found"
  crontab_body=$(cat "$crontab_file")
  assert_contains "$crontab_body" "echo broken"
  assert_contains "$crontab_body" "echo keep"
}

test_cron_add_supports_specific_profile_and_custom_schedule() {
  local home_dir stub_codex_dir fake_crontab_dir crontab_file output crontab_body
  home_dir=$(mktemp -d)
  crontab_file=$(mktemp)
  stub_codex_dir=$(make_stub_codex_dir)
  fake_crontab_dir=$(make_fake_crontab_dir)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"

  output=$(PATH="$fake_crontab_dir:$stub_codex_dir:$PATH" CODEX_HOME="$home_dir" CODEX_AUTH_FAKE_CRONTAB_FILE="$crontab_file" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" cron add --time 07:15 --profile alpha --yes 2>&1)

  assert_contains "$output" "Installed codex-auth touch cron job 'daily-0715-alpha'"
  assert_contains "$output" "Cron: 15 7 * * *"
  assert_contains "$output" "Command: codex-auth refresh-tokens alpha"
  crontab_body=$(cat "$crontab_file")
  assert_contains "$crontab_body" "# schedule: daily at 07:15"
  assert_contains "$crontab_body" "# target: alpha"
  assert_contains "$crontab_body" "15 7 * * *"
  assert_contains "$crontab_body" "cron run daily-0715-alpha alpha"

  output=$(PATH="$fake_crontab_dir:$stub_codex_dir:$PATH" CODEX_HOME="$home_dir" CODEX_AUTH_FAKE_CRONTAB_FILE="$crontab_file" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" cron add --schedule "30 8 * * 1,3,5" --id mwf-0830 --yes 2>&1)
  assert_contains "$output" "Installed codex-auth touch cron job 'mwf-0830'"
  assert_contains "$output" "30 8 * * 1,3,5"
  assert_contains "$output" "Command: codex-auth refresh-tokens --all"
  crontab_body=$(cat "$crontab_file")
  assert_contains "$crontab_body" "# schedule: custom: 30 8 * * 1,3,5"
  assert_contains "$crontab_body" "# BEGIN codex-auth touch mwf-0830"
}

test_cron_setup_wizard_installs_default_daily_all_job() {
  local home_dir stub_codex_dir fake_crontab_dir crontab_file output crontab_body
  home_dir=$(mktemp -d)
  crontab_file=$(mktemp)
  stub_codex_dir=$(make_stub_codex_dir)
  fake_crontab_dir=$(make_fake_crontab_dir)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"

  output=$(printf '\n\n09:05\n\n' | PATH="$fake_crontab_dir:$stub_codex_dir:$PATH" CODEX_HOME="$home_dir" CODEX_AUTH_FAKE_CRONTAB_FILE="$crontab_file" NO_COLOR=1 /bin/bash "$ROOT_DIR/bin/codex-auth" cron setup 2>&1)

  assert_contains "$output" "No codex-auth touch cron jobs found."
  assert_contains "$output" "Touch target"
  assert_contains "$output" "Schedule"
  assert_contains "$output" "Daily at a time"
  assert_contains "$output" "Custom cron expression"
  assert_not_contains "$output" "Weekdays"
  assert_contains "$output" "Cron: 5 9 * * *"
  assert_contains "$output" "Installed codex-auth touch cron job 'daily-0905-all'"
  crontab_body=$(cat "$crontab_file")
  assert_contains "$crontab_body" "# BEGIN codex-auth touch daily-0905-all"
  assert_contains "$crontab_body" "5 9 * * *"
  assert_contains "$crontab_body" "cron run daily-0905-all --all"
}

test_cron_setup_wizard_supports_whiptail_when_available() {
  local home_dir stub_codex_dir fake_crontab_dir stub_whiptail_dir crontab_file whiptail_log output crontab_body
  home_dir=$(mktemp -d)
  crontab_file=$(mktemp)
  whiptail_log=$(mktemp)
  stub_codex_dir=$(make_stub_codex_dir)
  fake_crontab_dir=$(make_fake_crontab_dir)
  stub_whiptail_dir=$(make_stub_whiptail_dir)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"

  output=$(PATH="$stub_whiptail_dir:$fake_crontab_dir:$stub_codex_dir:$PATH" CODEX_HOME="$home_dir" CODEX_AUTH_FAKE_CRONTAB_FILE="$crontab_file" CODEX_AUTH_FORCE_WHIPTAIL=1 CODEX_AUTH_WHIPTAIL_LOG="$whiptail_log" /bin/bash "$ROOT_DIR/bin/codex-auth" cron setup 2>&1)

  assert_contains "$output" "30 8 * * 1,3,5"
  assert_contains "$output" "Installed codex-auth touch cron job 'custom-all'"
  assert_contains "$(cat "$whiptail_log")" "--menu Touch target"
  assert_contains "$(cat "$whiptail_log")" "--menu Schedule"
  assert_contains "$(cat "$whiptail_log")" "--inputbox"
  assert_contains "$(cat "$whiptail_log")" "--yesno"
  crontab_body=$(cat "$crontab_file")
  assert_contains "$crontab_body" "# schedule: custom: 30 8 * * 1,3,5"
  assert_contains "$crontab_body" "cron run custom-all --all"
}

test_cron_setup_numbered_fallback_uses_color_when_forced() {
  local home_dir stub_codex_dir fake_crontab_dir crontab_file output
  home_dir=$(mktemp -d)
  crontab_file=$(mktemp)
  stub_codex_dir=$(make_stub_codex_dir)
  fake_crontab_dir=$(make_fake_crontab_dir)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"

  output=$(printf '\n\n09:10\n\n' | PATH="$fake_crontab_dir:$stub_codex_dir:$PATH" CODEX_HOME="$home_dir" CODEX_AUTH_FAKE_CRONTAB_FILE="$crontab_file" CODEX_AUTH_FORCE_COLOR=1 CODEX_AUTH_DISABLE_WHIPTAIL=1 /bin/bash "$ROOT_DIR/bin/codex-auth" cron setup 2>&1)

  assert_contains "$output" $'\033['
  assert_contains "$output" "Touch target"
  assert_contains "$output" "Schedule"
  assert_contains "$output" "Installed codex-auth touch cron job 'daily-0910-all'"
}

test_cron_run_prints_timestamps_and_rotates_tokens() {
  local home_dir port_file server_pid base_url output
  home_dir=$(mktemp -d)
  port_file=$(mktemp -u)
  server_pid=$(start_mock_usage_server "$port_file")
  trap 'kill "${server_pid:-}" 2>/dev/null || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  base_url="http://127.0.0.1:$(cat "$port_file")"
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"
  printf 'alpha\n' > "$home_dir/accounts/current_profile"

  output=$(CODEX_HOME="$home_dir" CODEX_AUTH_TOKEN_URL="$base_url/oauth/token" \
    CODEX_AUTH_USAGE_URL="$base_url/usage" NO_COLOR=1 \
    /bin/bash "$ROOT_DIR/bin/codex-auth" cron run manual-test alpha 2>&1)

  assert_contains "$output" "START codex-auth refresh-tokens alpha (job=manual-test)"
  assert_contains "$output" "Rotated tokens for 'alpha'"
  assert_contains "$output" "END codex-auth refresh-tokens alpha (job=manual-test status=0)"
  # Scheduled refreshes must not run model requests through codex exec.
  assert_not_contains "$output" "Touching alpha"
  assert_contains "$(cat "$home_dir/accounts/profiles/alpha/auth.json")" "rotated_rt_alpha"
  assert_contains "$(cat "$home_dir/auth.json")" "rotated_rt_alpha"
}

test_refresh_tokens_rotates_saved_snapshot_via_oauth() {
  local home_dir port_file server_pid output
  home_dir=$(mktemp -d)
  port_file=$(mktemp -u)
  server_pid=$(start_mock_usage_server "$port_file")
  trap 'kill "${server_pid:-}" 2>/dev/null || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta" "token_beta"

  output=$(CODEX_HOME="$home_dir" NO_COLOR=1 \
    CODEX_AUTH_TOKEN_URL="http://127.0.0.1:$(cat "$port_file")/oauth/token" \
    /bin/bash "$ROOT_DIR/bin/codex-auth" refresh-tokens beta 2>&1)

  assert_contains "$output" "Rotated tokens for 'beta'"
  assert_contains "$(cat "$home_dir/accounts/profiles/beta/auth.json")" "rotated_rt_beta"
  assert_contains "$(cat "$home_dir/accounts/profiles/beta/auth.json")" "last_refresh"
}

test_refresh_tokens_skips_profiles_with_fresh_access_tokens() {
  local home_dir output before after
  home_dir=$(mktemp -d)
  # Access token valid until 2026-09-19; "now" pinned to 2026-06-01.
  create_profile_fixture_with_jwts "$home_dir" "fresh" "fresh@example.com" "acct_fresh" 1790000000 1790000000
  before=$(cat "$home_dir/accounts/profiles/fresh/auth.json")

  output=$(CODEX_HOME="$home_dir" NO_COLOR=1 CODEX_AUTH_NOW="2026-06-01T00:00:00Z" \
    CODEX_AUTH_TOKEN_URL="http://127.0.0.1:9/unreachable" \
    /bin/bash "$ROOT_DIR/bin/codex-auth" refresh-tokens fresh 2>&1)

  assert_contains "$output" "tokens still fresh"
  after=$(cat "$home_dir/accounts/profiles/fresh/auth.json")
  [[ "$before" == "$after" ]] || fail "fresh profile auth.json must not change when skipped"
}

test_refresh_tokens_force_rotates_fresh_profiles() {
  local home_dir port_file server_pid output
  home_dir=$(mktemp -d)
  port_file=$(mktemp -u)
  server_pid=$(MOCK_ROTATED_ID=$(make_jwt fresh@example.com sub_fresh 1790000000) start_mock_usage_server "$port_file")
  trap 'kill "${server_pid:-}" 2>/dev/null || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  create_profile_fixture_with_jwts "$home_dir" "fresh" "fresh@example.com" "acct_fresh" 1790000000 1790000000

  output=$(CODEX_HOME="$home_dir" NO_COLOR=1 CODEX_AUTH_NOW="2026-06-01T00:00:00Z" \
    CODEX_AUTH_TOKEN_URL="http://127.0.0.1:$(cat "$port_file")/oauth/token" \
    /bin/bash "$ROOT_DIR/bin/codex-auth" refresh-tokens fresh --force 2>&1)

  assert_contains "$output" "Rotated tokens for 'fresh'"
  assert_contains "$(cat "$home_dir/accounts/profiles/fresh/auth.json")" "rotated_refresh_fresh"
}

test_refresh_tokens_records_revoked_refresh_token_as_issue() {
  local home_dir port_file server_pid output status=0
  home_dir=$(mktemp -d)
  port_file=$(mktemp -u)
  server_pid=$(start_mock_usage_server "$port_file" "rt_dead")
  trap 'kill "${server_pid:-}" 2>/dev/null || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  create_profile_fixture "$home_dir" "dead" "dead@example.com" "acct_dead" "token_dead"

  output=$(CODEX_HOME="$home_dir" NO_COLOR=1 \
    CODEX_AUTH_TOKEN_URL="http://127.0.0.1:$(cat "$port_file")/oauth/token" \
    /bin/bash "$ROOT_DIR/bin/codex-auth" refresh-tokens dead 2>&1) || status=$?

  [[ $status -ne 0 ]] || fail "expected refresh-tokens to fail for a revoked refresh token"
  assert_contains "$output" "Token refresh for 'dead' failed (401)"
  assert_contains "$output" "codex-auth add dead"
  assert_contains "$(cat "$home_dir/accounts/profiles/dead/usage.json")" "lastRefreshError"
  # The dead refresh token must remain untouched for diagnosis.
  assert_contains "$(cat "$home_dir/accounts/profiles/dead/auth.json")" "rt_dead"
}

test_refresh_tokens_uses_live_auth_chain_for_the_active_account() {
  # If Codex rotated the live tokens after the snapshot was written, the
  # snapshot's refresh token is superseded; replaying it would get the whole
  # grant revoked. The refresh must use the live chain and heal the snapshot.
  local home_dir port_file server_pid output
  home_dir=$(mktemp -d)
  port_file=$(mktemp -u)
  server_pid=$(start_mock_usage_server "$port_file")
  trap 'kill "${server_pid:-}" 2>/dev/null || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  python3 -I -S - "$home_dir/accounts/profiles/alpha/auth.json" <<'PY'
import json, sys
path = sys.argv[1]
obj = json.load(open(path))
obj["tokens"]["refresh_token"] = "rt_stale"
json.dump(obj, open(path, "w"))
PY
  cat > "$home_dir/auth.json" <<JSON
{"tokens":{"access_token":"token_alpha_live","refresh_token":"rt_live","account_id":"acct_alpha"}}
JSON
  printf 'alpha\n' > "$home_dir/accounts/current_profile"

  output=$(CODEX_HOME="$home_dir" NO_COLOR=1 \
    CODEX_AUTH_TOKEN_URL="http://127.0.0.1:$(cat "$port_file")/oauth/token" \
    /bin/bash "$ROOT_DIR/bin/codex-auth" refresh-tokens alpha 2>&1)

  assert_contains "$output" "Rotated tokens for 'alpha'"
  assert_contains "$(cat "$home_dir/auth.json")" "rotated_rt_live"
  assert_contains "$(cat "$home_dir/accounts/profiles/alpha/auth.json")" "rotated_rt_live"
  assert_not_contains "$(cat "$home_dir/accounts/profiles/alpha/auth.json")" "rt_stale"
}

test_refresh_tokens_checks_legacy_snapshot_bearer() (
  setup_home_profiles
  local auth="$profiles/alpha/auth.json" id bearer other saved
  id=$(make_jwt alpha@example.com '' 1900000000)
  bearer=$(make_jwt '' sub_alpha 1900000000)
  other=$(make_jwt '' sub_other 1900000000)
  export MOCK_REQUEST_LOG="$HOME/requests" MOCK_ROTATED_ID="$id" MOCK_ROTATED_ACCESS="${bearer}rotated"
  start_home_mock rt_alpha
  printf '{"tokens":{"account_id":"acct_alpha","id_token":"%s","access_token":"%slive","refresh_token":"rt_live"}}\n' "$id" "$bearer" > "$CODEX_HOME/auth.json"
  for saved in "$other" opaque; do
    create_profile_fixture "$CODEX_HOME" alpha alpha@example.com acct_alpha "$saved" "$id"
    if "$cli" refresh-tokens --force alpha >/dev/null 2>&1; then fail "accepted an unverified bearer"; fi
    [[ ! -s "$MOCK_REQUEST_LOG" ]] || fail "rotated despite ambiguous live login"
  done
  create_profile_fixture "$CODEX_HOME" alpha alpha@example.com acct_alpha "${bearer}old" "$id"
  CODEX_AUTH_NOW=1780000000 "$cli" refresh-tokens alpha >/dev/null 2>&1 || fail "did not recognize fresh live bearer"
  cmp -s "$auth" "$CODEX_HOME/auth.json" || fail "fresh live login did not heal snapshot"
  [[ ! -s "$MOCK_REQUEST_LOG" ]] || fail "rotated a fresh login"
  create_profile_fixture "$CODEX_HOME" alpha alpha@example.com acct_alpha "${bearer}old" "$id"
  "$cli" refresh-tokens --force alpha >/dev/null 2>&1 || fail "did not use matching live bearer"
  grep -q rotated_rt_live "$auth" || fail "snapshot did not receive the live rotation"
  cmp -s "$auth" "$CODEX_HOME/auth.json" || fail "live rotation diverged from snapshot"
  [[ $(cat "$MOCK_REQUEST_LOG") == 'POST /oauth/token' ]] || fail "expected one live rotation"

  create_profile_fixture "$CODEX_HOME" beta beta@example.com acct_alpha "$beta_access" "$beta_id"
  # A server that answers for beta.
  kill "$server_pid" && rm "$HOME/port"
  export MOCK_ROTATED_ID="$beta_id" MOCK_ROTATED_ACCESS="$beta_access"
  start_home_mock
  "$cli" refresh-tokens --force beta >/dev/null 2>&1 || fail "blocked a different workspace user"
  grep -q rotated_rt_beta "$profiles/beta/auth.json" || fail "did not rotate the other user's snapshot"
  cmp -s "$auth" "$CODEX_HOME/auth.json" || fail "other user's refresh changed live login"
)

test_refresh_tokens_rejects_success_response_without_tokens() {
  # A 200 without replacement tokens must not stamp last_refresh or report a
  # rotation — the old refresh token may already be consumed server-side.
  local home_dir port_file server_pid output status=0 before after
  home_dir=$(mktemp -d)
  port_file=$(mktemp -u)
  server_pid=$(start_mock_usage_server "$port_file")
  trap 'kill "${server_pid:-}" 2>/dev/null || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  create_profile_fixture "$home_dir" "hollow" "hollow@example.com" "acct_hollow" "token_hollow"
  python3 -I -S - "$home_dir/accounts/profiles/hollow/auth.json" <<'PY'
import json, sys
path = sys.argv[1]
obj = json.load(open(path))
obj["tokens"]["refresh_token"] = "rt_empty"
json.dump(obj, open(path, "w"))
PY
  before=$(cat "$home_dir/accounts/profiles/hollow/auth.json")

  output=$(CODEX_HOME="$home_dir" NO_COLOR=1 \
    CODEX_AUTH_TOKEN_URL="http://127.0.0.1:$(cat "$port_file")/oauth/token" \
    /bin/bash "$ROOT_DIR/bin/codex-auth" refresh-tokens hollow 2>&1) || status=$?

  [[ $status -ne 0 ]] || fail "expected refresh-tokens to fail on an empty token response"
  assert_contains "$output" "incomplete replacement"
  after=$(cat "$home_dir/accounts/profiles/hollow/auth.json")
  [[ "$before" == "$after" ]] || fail "auth.json must be untouched when the response carries no tokens"
}

test_cron_run_preserves_rotation_error_across_usage_refresh() {
  # A dead refresh token doesn't stop usage queries while the access token
  # lives; the recorded rotation failure must survive the usage refresh or the
  # user never learns rotation is failing.
  local home_dir port_file server_pid base_url output status=0
  home_dir=$(mktemp -d)
  port_file=$(mktemp -u)
  server_pid=$(start_mock_usage_server "$port_file" "rt_alpha")
  trap 'kill "${server_pid:-}" 2>/dev/null || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  base_url="http://127.0.0.1:$(cat "$port_file")"
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"

  output=$(CODEX_HOME="$home_dir" CODEX_AUTH_TOKEN_URL="$base_url/oauth/token" \
    CODEX_AUTH_USAGE_URL="$base_url/usage" NO_COLOR=1 \
    /bin/bash "$ROOT_DIR/bin/codex-auth" cron run manual-test alpha 2>&1) || status=$?

  [[ $status -ne 0 ]] || fail "expected cron run to fail when token rotation fails"
  assert_contains "$output" "Token refresh for 'alpha' failed (401)"
  assert_contains "$(cat "$home_dir/accounts/profiles/alpha/usage.json")" "lastRefreshError"
  assert_contains "$(cat "$home_dir/accounts/profiles/alpha/usage.json")" "refresh-tokens"
}

test_add_device_auth_passes_flag_to_codex_login() {
  local home_dir stub_dir output log_file
  home_dir=$(mktemp -d)
  stub_dir=$(mktemp -d)
  log_file="$stub_dir/codex.log"
  cat > "$stub_dir/codex" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$CODEX_STUB_LOG"
if [[ "${1:-}" == "login" && "${2:-}" == "status" ]]; then
  exit 0
fi
if [[ "${1:-}" == "login" ]]; then
  printf '{"tokens":{"access_token":"token_dev","refresh_token":"rt_dev","account_id":"acct_dev"}}\n' > "$CODEX_HOME/auth.json"
  exit 0
fi
exit 0
SCRIPT
  chmod +x "$stub_dir/codex"

  output=$(PATH="$stub_dir:$PATH" CODEX_HOME="$home_dir" CODEX_STUB_LOG="$log_file" NO_COLOR=1 \
    CODEX_AUTH_USAGE_URL="http://127.0.0.1:9/unreachable" \
    /bin/bash "$ROOT_DIR/bin/codex-auth" add devprof --device-auth 2>&1)

  assert_contains "$output" "device-auth login for profile 'devprof'"
  assert_contains "$output" "Saved profile 'devprof'"
  assert_contains "$(cat "$log_file")" "login --device-auth"
  assert_contains "$(cat "$home_dir/accounts/profiles/devprof/auth.json")" "rt_dev"
}

# Stands in for `codex login`. Like the real server (codex-rs/login/src/server.rs)
# it answers the callback with a redirect: to its own /success page, and it exits
# only when that is fetched, or to a hosted https page, and it exits at once.
# Gives up after 15 s, so a callback that is not followed fails instead of hanging.
write_paste_login_stub() {
  cat > "$1/codex" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "login" && "${2:-}" == "status" ]]; then
  exit 0
fi
[[ "${BROWSER:-}" == "true" ]] || { echo "BROWSER not neutralised" >&2; exit 1; }
echo "Navigate to https://auth.example/oauth/authorize?redirect_uri=http://localhost:$CODEX_STUB_PORT/auth/callback"
exec python3 - <<'PY'
import os, sys, time, http.server, urllib.parse
port = int(os.environ['CODEX_STUB_PORT'])
hosted = os.environ.get('CODEX_STUB_HOSTED')
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        u = urllib.parse.urlsplit(self.path)
        q = urllib.parse.parse_qs(u.query)
        if u.path == '/success':
            self.send_response(200); self.end_headers(); self.server.done = True
        elif q.get('code') == [os.environ.get('CODEX_STUB_CODE', 'c0de')] and q.get('state') == ['st4te']:
            open(os.environ['CODEX_HOME'] + '/auth.json', 'w').write('{"tokens":{"access_token":"token_p","refresh_token":"rt_paste","account_id":"acct_p"}}')
            self.send_response(302)
            self.send_header('Location', 'https://127.0.0.1:9/hosted' if hosted else f'http://localhost:{port}/success?id_token=x')
            self.end_headers()
            self.server.done = bool(hosted)
        else:
            self.send_response(400); self.end_headers()
    def log_message(self, *a): pass
s = http.server.HTTPServer(('127.0.0.1', port), H)
s.done, s.timeout, end = False, 1, time.time() + 15
while not s.done:
    if time.time() > end:
        sys.exit('stub login: nobody opened the success page')
    s.handle_request()
PY
SCRIPT
  chmod +x "$1/codex"
}

free_port() {
  python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])'
}

test_add_paste_callback_forwards_the_url() {
  local home_dir stub_dir output port hosted
  stub_dir=$(mktemp -d)
  write_paste_login_stub "$stub_dir"
  for hosted in "" 1; do
    home_dir=$(mktemp -d)
    port=$(free_port)
    output=$(printf '%s\n' "not a url" "http://localhost:$port/auth/callback?code=c0de&state=st4te&scope=openid" \
      | PATH="$stub_dir:$PATH" CODEX_HOME="$home_dir" CODEX_STUB_PORT="$port" CODEX_STUB_HOSTED="$hosted" NO_COLOR=1 \
      CODEX_AUTH_USAGE_URL="http://127.0.0.1:9/unreachable" \
      bash "$ROOT_DIR/bin/codex-auth" add pasteprof --paste-callback 2>&1)

    assert_contains "$output" "paste the callback URL"
    assert_contains "$output" "not a localhost /auth/callback URL"
    assert_not_contains "$output" "did not accept"
    assert_contains "$output" "Saved profile 'pasteprof'"
    assert_contains "$(cat "$home_dir/accounts/profiles/pasteprof/auth.json")" "rt_paste"
  done
}

# SP-4026: at a real terminal, with a URL as long as a real one.
test_add_paste_callback_from_a_terminal() {
  local home_dir stub_dir output port code
  home_dir=$(mktemp -d)
  stub_dir=$(mktemp -d)
  write_paste_login_stub "$stub_dir"
  port=$(free_port)
  code=$(printf 'c%.0s' {1..700})
  output=$(PATH="$stub_dir:$PATH" CODEX_HOME="$home_dir" CODEX_STUB_PORT="$port" CODEX_STUB_CODE="$code" NO_COLOR=1 \
    CODEX_AUTH_USAGE_URL="http://127.0.0.1:9/unreachable" \
    python3 - "$ROOT_DIR/bin/codex-auth" "http://127.0.0.1:$port/auth/callback?code=$code&scope=openid&state=st4te" <<'PY'
import os, pty, sys
pid, fd = pty.fork()
if pid == 0:
    os.execvp('bash', ['bash', sys.argv[1], 'add', 'pasteprof', '--paste-callback'])
out, sent = b'', False
while True:
    try:
        chunk = os.read(fd, 4096)
    except OSError:
        break
    if not chunk:
        break
    out += chunk
    if not sent and b'Callback URL: ' in out:
        os.write(fd, sys.argv[2].encode() + b'\r')
        sent = True
os.waitpid(pid, 0)
print(out.decode(errors='replace'))
PY
)
  assert_contains "$output" "Saved profile 'pasteprof'"
  assert_contains "$(cat "$home_dir/accounts/profiles/pasteprof/auth.json")" "rt_paste"
}

test_refresh_names_a_profile_without_auth_json() {
  local home_dir output status=0
  home_dir=$(mktemp -d)
  mkdir -p "$home_dir/accounts/profiles/gone"
  output=$(CODEX_HOME="$home_dir" NO_COLOR=1 CODEX_AUTH_USAGE_URL="http://127.0.0.1:9/unreachable" \
    bash "$ROOT_DIR/bin/codex-auth" refresh gone 2>&1) || status=$?
  [[ $status -ne 0 ]] || fail "expected refresh to fail for a profile without auth.json"
  assert_contains "$output" "auth.json missing"
  assert_contains "$output" "codex-auth add gone"
  assert_not_contains "$output" "Traceback"
}

test_add_failure_suggests_device_auth() {
  local home_dir stub_dir output status=0
  home_dir=$(mktemp -d)
  stub_dir=$(mktemp -d)
  cat > "$stub_dir/codex" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "login" ]]; then
  echo "Token exchange error: token endpoint returned status 400 Bad Request" >&2
  exit 1
fi
exit 0
SCRIPT
  chmod +x "$stub_dir/codex"

  output=$(PATH="$stub_dir:$PATH" CODEX_HOME="$home_dir" NO_COLOR=1 \
    /bin/bash "$ROOT_DIR/bin/codex-auth" add broken 2>&1) || status=$?

  [[ $status -ne 0 ]] || fail "expected add to fail when codex login fails"
  assert_contains "$output" "codex-auth add broken --device-auth"
  assert_contains "$output" "codex-auth add broken --paste-callback"

  # The device-auth run must not suggest itself again on failure.
  output=$(PATH="$stub_dir:$PATH" CODEX_HOME="$home_dir" NO_COLOR=1 \
    /bin/bash "$ROOT_DIR/bin/codex-auth" add broken --device-auth 2>&1) || true
  assert_not_contains "$output" "--paste-callback"
}

test_add_stashes_live_auth_before_codex_login() {
  # `codex login`/`codex logout` revoke whatever tokens sit in auth.json at the
  # time they run. add must move the live auth aside first so logging into a
  # new account can never invalidate the previous account's refresh token.
  local home_dir stub_dir output
  home_dir=$(mktemp -d)
  stub_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"
  printf 'alpha\n' > "$home_dir/accounts/current_profile"
  cat > "$stub_dir/codex" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "login" && "${2:-}" == "status" ]]; then
  exit 0
fi
if [[ "${1:-}" == "login" ]]; then
  [[ ! -f "$CODEX_HOME/auth.json" ]] || { echo "auth.json still present during login" >&2; exit 1; }
  printf '{"tokens":{"access_token":"token_new","refresh_token":"rt_new","account_id":"acct_new"}}\n' > "$CODEX_HOME/auth.json"
  exit 0
fi
exit 0
SCRIPT
  chmod +x "$stub_dir/codex"

  output=$(PATH="$stub_dir:$PATH" CODEX_HOME="$home_dir" NO_COLOR=1 \
    CODEX_AUTH_USAGE_URL="http://127.0.0.1:9/unreachable" \
    /bin/bash "$ROOT_DIR/bin/codex-auth" add newprof 2>&1)

  assert_contains "$output" "Stashed current auth (profile 'alpha')"
  assert_contains "$output" "Saved profile 'newprof'"
  assert_contains "$(cat "$home_dir/accounts/profiles/alpha/auth.json")" "rt_alpha"
  assert_contains "$(cat "$home_dir/accounts/profiles/newprof/auth.json")" "rt_new"
  assert_contains "$(cat "$home_dir/auth.json")" "acct_new"
}

test_one_login_cannot_be_saved_under_two_names() {
  # SP-2644: two names for one login share one single-use refresh token, so
  # refresh-tokens --all spends it twice and kills one of the profiles.
  local home_dir stub_dir output status=0
  home_dir=$(mktemp -d)
  stub_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" save beta 2>&1) || status=$?
  [[ $status -ne 0 ]] || fail "save must refuse a login already saved as alpha"
  assert_contains "$output" "already saved as 'alpha'"
  [[ ! -e "$home_dir/accounts/profiles/beta" ]] || fail "a refused save must not create the profile"
  # Same account after Codex rotated the live tokens: identity, not bytes.
  printf '%s\n' '{"tokens":{"access_token":"a2","refresh_token":"rt_rotated","account_id":"acct_alpha"}}' > "$home_dir/auth.json"
  status=0
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" save beta 2>&1) || status=$?
  [[ $status -ne 0 ]] || fail "save must refuse the rotated alpha login under another name"
  CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="http://127.0.0.1:9/usage" /bin/bash "$ROOT_DIR/bin/codex-auth" save alpha >/dev/null 2>&1 || fail "re-saving alpha should work"
  grep -q rt_rotated "$home_dir/accounts/profiles/alpha/auth.json" || fail "re-saving alpha should keep the rotated tokens"
  # add: a fresh login of an account already saved replaces that profile's
  # tokens (the login invalidated its old refresh token).
  create_profile_fixture "$home_dir" "gamma" "gamma@example.com" "acct_gamma" "token_gamma"
  cat > "$stub_dir/codex" <<'SCRIPT'
#!/usr/bin/env bash
if [[ "${1:-}" == "login" && "${2:-}" != "status" ]]; then
  printf '{"tokens":{"access_token":"a3","refresh_token":"rt_fresh","account_id":"acct_gamma"}}\n' > "$CODEX_HOME/auth.json"
fi
exit 0
SCRIPT
  chmod +x "$stub_dir/codex"
  output=$(PATH="$stub_dir:$PATH" NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="http://127.0.0.1:9/usage" \
    /bin/bash "$ROOT_DIR/bin/codex-auth" add delta 2>&1) || fail "add of a saved account should succeed: $output"
  assert_contains "$output" "already saved as 'gamma'"
  [[ ! -e "$home_dir/accounts/profiles/delta" ]] || fail "add must not create a second name for gamma's login"
  grep -q rt_fresh "$home_dir/accounts/profiles/gamma/auth.json" || fail "add should save the fresh login to gamma"
  grep -q rt_rotated "$home_dir/accounts/profiles/alpha/auth.json" || fail "add should keep alpha's tokens"
  [[ ! -e "$home_dir/auth.json.pre-add" ]] || fail "add must not leave the stash behind"
  # A leftover meta.json without auth.json holds no login and blocks nothing.
  mkdir -p "$home_dir/accounts/profiles/stale"
  cp "$home_dir/accounts/profiles/gamma/meta.json" "$home_dir/accounts/profiles/stale/meta.json"
  CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="http://127.0.0.1:9/usage" /bin/bash "$ROOT_DIR/bin/codex-auth" save gamma >/dev/null 2>&1 || fail "a meta-only directory must not block saving gamma"
}

test_cron_implementation_avoids_nonportable_bash_and_date_flags() {
  local script
  script=$(cat "$ROOT_DIR/bin/codex-auth")
  assert_not_contains "$script" "read -e -r -i"
  assert_not_contains "$script" "date -Is"
}

test_remote_style_install_works_without_from_flag() {
  local prefix stub_codex_dir output
  prefix=$(mktemp -d)
  stub_codex_dir=$(make_stub_codex_dir)
  output=$(PATH="$stub_codex_dir:$PATH" CODEX_AUTH_INSTALL_FROM="file://$ROOT_DIR" bash <(cat "$ROOT_DIR/install.sh") --prefix "$prefix" --skip-completions 2>&1)
  assert_contains "$output" "Installed codex-auth"
  [[ -x "$prefix/bin/codex-auth" ]] || fail "expected remote-style install without --from to create the executable"
  [[ "$(PATH="$stub_codex_dir:$PATH" "$prefix/bin/codex-auth" --version)" == "$EXPECTED_VERSION" ]] || fail "expected installed executable to report version $EXPECTED_VERSION"
}

test_re_running_the_installer_updates_in_place() {
  local prefix stub_codex_dir
  prefix=$(mktemp -d)
  stub_codex_dir=$(make_stub_codex_dir)
  PATH="$stub_codex_dir:$PATH" CODEX_AUTH_INSTALL_FROM="file://$ROOT_DIR" bash <(cat "$ROOT_DIR/install.sh") --prefix "$prefix" --skip-completions >/dev/null
  PATH="$stub_codex_dir:$PATH" CODEX_AUTH_INSTALL_FROM="file://$ROOT_DIR" bash <(cat "$ROOT_DIR/install.sh") --prefix "$prefix" --skip-completions >/dev/null
  [[ -x "$prefix/bin/codex-auth" ]] || fail "expected executable to still exist after reinstall"
}

make_remote_release_fixture() {
  local version=$1
  local remote_dir
  remote_dir=$(mktemp -d) || return 1
  mkdir -p "$remote_dir/bin" "$remote_dir/completions"
  sed "s/^APP_VERSION=.*/APP_VERSION=\"$version\"/" "$ROOT_DIR/bin/codex-auth" > "$remote_dir/bin/codex-auth"
  cp "$ROOT_DIR/install.sh" "$remote_dir/install.sh"
  cp "$ROOT_DIR/completions/codex-auth.bash" "$remote_dir/completions/codex-auth.bash"
  printf '%s\n' "$version" > "$remote_dir/VERSION"
  printf '%s\tRemote release note for %s.\n0.1.0\tAncient note that must stay hidden.\n' "$version" "$version" > "$remote_dir/RELEASE_NOTES"
  printf '%s\n' "$remote_dir"
}

test_update_command_reuses_the_installer_without_cloning() {
  local prefix stub_codex_dir remote_dir output
  prefix=$(mktemp -d)
  stub_codex_dir=$(make_stub_codex_dir)
  remote_dir=$(make_remote_release_fixture "9.9.9")
  PATH="$stub_codex_dir:$PATH" CODEX_AUTH_INSTALL_FROM="file://$ROOT_DIR" bash <(cat "$ROOT_DIR/install.sh") --prefix "$prefix" --skip-completions >/dev/null
  output=$(PATH="$stub_codex_dir:$PATH" NO_COLOR=1 CODEX_AUTH_INSTALL_FROM="file://$remote_dir" "$prefix/bin/codex-auth" update 2>&1)
  assert_contains "$output" "Updated codex-auth $EXPECTED_VERSION → 9.9.9"
  assert_contains "$output" "What's new in 9.9.9:"
  assert_contains "$output" "Remote release note for 9.9.9."
  assert_not_contains "$output" "Ancient note that must stay hidden."
  assert_not_contains "$output" "Installing codex-auth"
  [[ -x "$prefix/bin/codex-auth" ]] || fail "expected executable to still exist after codex-auth update"
  [[ "$("$prefix/bin/codex-auth" --version)" == "9.9.9" ]] || fail "expected updated binary to report 9.9.9"
}

test_update_command_reports_already_up_to_date() {
  local prefix stub_codex_dir output
  prefix=$(mktemp -d)
  stub_codex_dir=$(make_stub_codex_dir)
  PATH="$stub_codex_dir:$PATH" CODEX_AUTH_INSTALL_FROM="file://$ROOT_DIR" bash <(cat "$ROOT_DIR/install.sh") --prefix "$prefix" --skip-completions >/dev/null
  output=$(PATH="$stub_codex_dir:$PATH" NO_COLOR=1 CODEX_AUTH_INSTALL_FROM="file://$ROOT_DIR" "$prefix/bin/codex-auth" update 2>&1)
  assert_contains "$output" "codex-auth $EXPECTED_VERSION is already up to date."
  assert_not_contains "$output" "Updated codex-auth"
  [[ "$("$prefix/bin/codex-auth" --version)" == "$EXPECTED_VERSION" ]] || fail "expected binary version to stay $EXPECTED_VERSION"
}

test_update_check_prompts_once_and_declining_runs_command() {
  local home_dir remote_dir output
  home_dir=$(mktemp -d)
  remote_dir=$(mktemp -d)
  printf '9.9.9\n' > "$remote_dir/VERSION"
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha"

  printf '9.9.9\tPrompt-time release note.\n' > "$remote_dir/RELEASE_NOTES"
  output=$(printf 'n\n' | NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_NO_UPDATE_CHECK=0 CODEX_AUTH_FORCE_UPDATE_CHECK=1 CODEX_AUTH_INSTALL_FROM="file://$remote_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list 2>&1)
  assert_contains "$output" "codex-auth 9.9.9 is available (current $EXPECTED_VERSION). Update now?"
  assert_contains "$output" "What's new in 9.9.9:"
  assert_contains "$output" "Prompt-time release note."
  assert_contains "$output" "PROFILE"
  [[ -f "$home_dir/accounts/update-check" ]] || fail "expected update-check cache to be written"

  # Within the TTL window the check is skipped entirely.
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_NO_UPDATE_CHECK=0 CODEX_AUTH_FORCE_UPDATE_CHECK=1 CODEX_AUTH_INSTALL_FROM="file://$remote_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list < /dev/null 2>&1)
  assert_not_contains "$output" "is available"
  assert_contains "$output" "PROFILE"
}

test_update_check_failures_never_block_the_command() {
  local home_dir output status=0
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha"

  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_NO_UPDATE_CHECK=0 CODEX_AUTH_FORCE_UPDATE_CHECK=1 CODEX_AUTH_INSTALL_FROM="file:///nonexistent-codex-auth-remote" /bin/bash "$ROOT_DIR/bin/codex-auth" list < /dev/null 2>&1) || status=$?
  [[ $status -eq 0 ]] || fail "expected list to succeed when the update check cannot reach the remote"
  assert_not_contains "$output" "is available"
  assert_contains "$output" "PROFILE"
  [[ -f "$home_dir/accounts/update-check" ]] || fail "expected failed check attempt to be cached to avoid retry storms"
}

test_update_check_skipped_when_not_interactive() {
  local home_dir remote_dir output
  home_dir=$(mktemp -d)
  remote_dir=$(mktemp -d)
  printf '9.9.9\n' > "$remote_dir/VERSION"
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha"

  output=$(printf 'n\n' | NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_NO_UPDATE_CHECK=0 CODEX_AUTH_INSTALL_FROM="file://$remote_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list 2>&1)
  assert_not_contains "$output" "is available"
  assert_contains "$output" "PROFILE"
  [[ ! -f "$home_dir/accounts/update-check" ]] || fail "expected no update-check cache for non-interactive runs"
}

test_update_check_accepting_updates_and_skips_the_command() {
  local prefix stub_codex_dir remote_dir home_dir output
  prefix=$(mktemp -d)
  home_dir=$(mktemp -d)
  stub_codex_dir=$(make_stub_codex_dir)
  remote_dir=$(make_remote_release_fixture "9.9.9")
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha"
  PATH="$stub_codex_dir:$PATH" CODEX_AUTH_INSTALL_FROM="file://$ROOT_DIR" bash <(cat "$ROOT_DIR/install.sh") --prefix "$prefix" --skip-completions >/dev/null

  output=$(printf '\n' | PATH="$stub_codex_dir:$PATH" NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_NO_UPDATE_CHECK=0 CODEX_AUTH_FORCE_UPDATE_CHECK=1 CODEX_AUTH_INSTALL_FROM="file://$remote_dir" "$prefix/bin/codex-auth" list 2>&1)
  assert_contains "$output" "codex-auth 9.9.9 is available (current $EXPECTED_VERSION). Update now?"
  assert_contains "$output" "Updated codex-auth $EXPECTED_VERSION → 9.9.9"
  assert_contains "$output" "Re-run your command"
  assert_not_contains "$output" "PROFILE"
  [[ "$("$prefix/bin/codex-auth" --version)" == "9.9.9" ]] || fail "expected updated binary to report 9.9.9, got: $("$prefix/bin/codex-auth" --version)"
}

test_python_helpers_ignore_modules_in_the_working_directory() {
  # SP-2628: `python3 -` puts the working directory first on sys.path, so a
  # json.py in a cloned repo would run with access to every saved credential.
  local home_dir evil_dir marker output
  home_dir=$(mktemp -d)
  evil_dir=$(mktemp -d)
  marker="$evil_dir/pwned"
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"
  for module in json base64 datetime; do
    printf 'open(%s, "a").write("%s\\n")\nraise SystemExit("planted %s ran")\n' "'$marker'" "$module" "$module" > "$evil_dir/$module.py"
  done
  output=$(cd "$evil_dir" && NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list 2>&1) || fail "list failed next to planted modules: $output"
  assert_contains "$output" "alpha@example.com"
  output=$(cd "$evil_dir" && NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" current 2>&1) || fail "current failed next to planted modules: $output"
  assert_contains "$output" "* alpha | alpha@example.com"
  output=$(cd "$evil_dir" && NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="http://127.0.0.1:9/usage" /bin/bash "$ROOT_DIR/bin/codex-auth" save alpha 2>&1) || fail "save failed next to planted modules: $output"
  python3 -I -S -c 'import json, sys; assert json.load(open(sys.argv[1]))["accountId"] == "acct_alpha"' "$home_dir/accounts/profiles/alpha/meta.json" || fail "save next to planted modules wrote no valid meta.json"
  [[ ! -e "$marker" ]] || fail "a planted module in the working directory ran: $(tr '\n' ' ' < "$marker")"
  # -S: a .pth startup hook in the interpreter's own site-packages (here a
  # venv put first on PATH) must not run either.
  local venv_dir site_dir
  venv_dir=$(mktemp -d)
  if python3 -I -S -m venv --without-pip "$venv_dir/venv" >/dev/null 2>&1; then
    site_dir=$("$venv_dir/venv/bin/python3" -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])')
    printf 'import sys; open(%s, "a").write("pth hook\\n")\n' "'$marker'" > "$site_dir/zz_codex_auth_probe.pth"
    output=$(PATH="$venv_dir/venv/bin:$PATH" NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list 2>&1) || fail "list failed under a venv python: $output"
    [[ ! -e "$marker" ]] || fail "a .pth hook in site-packages ran: $(tr '\n' ' ' < "$marker")"
  else
    echo "note: python3 -m venv unavailable; skipped the site-packages check" >&2
  fi
  # Every embedded helper runs isolated, including paths this test does not reach.
  ! grep -n 'python3' "$ROOT_DIR/bin/codex-auth" | grep -v 'python3 -I -S -X utf8 - \|require_cmd python3\|(command -v python3)\|, '\''python3'\'')' || fail "found a python3 call without -I -S -X utf8"
}

test_list_works_with_minimal_path() {
  local home_dir stub_dir output
  home_dir=$(mktemp -d)
  stub_dir=$(mktemp -d)
  mkdir -p "$home_dir/accounts/profiles/demo"
  cat > "$home_dir/accounts/profiles/demo/meta.json" <<'JSON'
{"profileName":"demo","email":"demo@example.com","accountId":"acct_demo"}
JSON
  cat > "$home_dir/accounts/profiles/demo/usage.json" <<'JSON'
{"derived":{"five_hour_remaining_percent":88,"weekly_remaining_percent":77}}
JSON

  for cmd in python3 mkdir sort basename mktemp rm; do
    ln -s "$(command -v "$cmd")" "$stub_dir/$cmd"
  done

  output=$(PATH="$stub_dir" CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list 2>&1) || fail "expected list to work with a minimal PATH"
  assert_contains "$output" "demo"
}

test_list_uses_local_timezone_by_default_and_utc_when_requested() {
  local home_dir output utc_output
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "encor" "encor@example.com" "acct_encor"
  cp "$home_dir/accounts/profiles/encor/auth.json" "$home_dir/auth.json"
  write_usage_fixture "$home_dir" "encor" 84 1774656360 61 1774829160

  # The resets fall either side of the 29 Mar DST change: a fixed offset gets one wrong in any season.
  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list)
  assert_contains "$output" "01:06 CET"
  assert_contains "$output" "02:06 CEST"
  assert_contains "$output" "28 Mar"
  assert_not_contains "$output" "00:06Z"

  utc_output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list --utc)
  assert_contains "$utc_output" "00:06Z"
}

test_list_groups_profiles_with_refresh_errors_at_the_end() {
  local home_dir output zeta_line beta_line
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha"
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta"
  create_profile_fixture "$home_dir" "zeta" "zeta@example.com" "acct_zeta"
  write_usage_fixture "$home_dir" "alpha" 84 1774656360 61 1774829160
  write_usage_error_fixture "$home_dir" "beta" "token_expired: token expired for token_beta"
  write_usage_fixture "$home_dir" "zeta" 92 1774656360 88 1774829160

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list)
  assert_not_contains "$output" "ISSUE"
  assert_contains "$output" "Refresh issue: 1 profile needs attention"
  assert_contains "$output" "↳ issue: token_expired: token expired for token_beta"
  assert_contains "$output" "token_expired: token expired for token_beta"
  assert_contains "$output" "----"
  zeta_line=$(printf '%s\n' "$output" | grep -n 'zeta@example.com' | cut -d: -f1)
  beta_line=$(printf '%s\n' "$output" | grep -n 'beta@example.com' | cut -d: -f1)
  [[ -n "$zeta_line" && -n "$beta_line" ]] || fail "expected beta and zeta rows in list output"
  (( zeta_line < beta_line )) || fail "expected failed beta profile to be grouped after healthy zeta profile"

  output=$(TZ=Europe/Prague CODEX_AUTH_FORCE_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list)
  assert_contains "$output" $'\033[31mbeta\033[0m'
  assert_contains "$output" $'\033[31m↳ issue: token_expired: token expired for token_beta\033[0m'
}

test_list_shows_refresh_issue_heading_when_all_profiles_have_errors() {
  local home_dir output
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta"
  write_usage_error_fixture "$home_dir" "beta" "token_expired: token expired for token_beta"

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list)
  assert_contains "$output" "Refresh issue: 1 profile needs attention"
  assert_contains "$output" "beta@example.com"
  assert_contains "$output" "↳ issue: token_expired: token expired for token_beta"
}

test_refresh_without_args_refreshes_all_profiles_without_prompting() {
  local home_dir port_file server_pid output usage_url
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta" "token_beta"
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"

  port_file=$(mktemp)
  server_pid=$(start_mock_usage_server "$port_file")
  trap 'kill "${server_pid:-}" >/dev/null 2>&1 || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  usage_url="http://127.0.0.1:$(cat "$port_file")/usage"

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$usage_url" /bin/bash "$ROOT_DIR/bin/codex-auth" refresh-usage < /dev/null 2>&1)
  assert_not_contains "$output" "Do you want to refresh usage for all profiles?"
  assert_contains "$output" "Refreshing 1/2: alpha..."
  assert_contains "$output" "Refreshing 2/2: beta..."
  assert_contains "$output" "Refreshed alpha"
  assert_contains "$output" "Refreshed beta"
  assert_not_contains "$output" "Refreshing 1/2 ["
  assert_contains "$output" "alpha"
  assert_contains "$output" "beta"
  assert_contains "$output" "84%"
  assert_contains "$output" "61%"
  assert_not_contains "$output" "Session usage:"
  [[ -f "$home_dir/accounts/profiles/alpha/usage.json" ]] || fail "expected alpha usage.json to be written"
  [[ -f "$home_dir/accounts/profiles/beta/usage.json" ]] || fail "expected beta usage.json to be written"

  kill "$server_pid" >/dev/null 2>&1 || true
  trap - RETURN
}

test_refresh_live_fallback_syncs_snapshot_when_live_account_matches() {
  local home_dir port_file server_pid output usage_url
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta" "token_beta"
  # No marker: identify the rotated live login just as list's star does.
  local live_id
  live_id=$(make_jwt beta@example.com sub_beta 1900000000)
  cat > "$home_dir/auth.json" <<JSON
{"tokens":{"access_token":"${live_id}token_live_beta","refresh_token":"rt_live_beta","account_id":"acct_beta","id_token":"$live_id"}}
JSON

  port_file=$(mktemp)
  server_pid=$(start_mock_usage_server "$port_file" "token_beta")
  trap 'kill "${server_pid:-}" >/dev/null 2>&1 || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  usage_url="http://127.0.0.1:$(cat "$port_file")/usage"

  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$usage_url" /bin/bash "$ROOT_DIR/bin/codex-auth" list)
  assert_contains "$output" "* beta"
  assert_contains "$output" "5h 84%"
  grep -q token_beta "$home_dir/accounts/profiles/beta/auth.json" || fail "list synced a snapshot"

  printf 'gone\n' > "$home_dir/accounts/current_profile"
  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$usage_url" /bin/bash "$ROOT_DIR/bin/codex-auth" refresh beta 2>&1)
  assert_contains "$output" "snapshot was stale — auto-synced from live Codex session"
  assert_contains "$output" "Refreshed beta"
  assert_contains "$(cat "$home_dir/accounts/profiles/beta/auth.json")" "token_live_beta"

  kill "$server_pid" >/dev/null 2>&1 || true
  trap - RETURN
}

test_refresh_live_fallback_rechecks_the_user_before_sync() (
  setup_home_profiles
  rm "$CODEX_HOME/accounts/current_profile"
  cp "$profiles/beta/auth.json" "$HOME/before"
  printf '%s\n' '{"tokens":{"account_id":"acct_beta","access_token":"other"}}' > "$CODEX_HOME/auth.json"
  export MOCK_REQUEST_LOG="$HOME/requests" MOCK_SWAP_DEFAULT="$HOME/swap"
  cp "$CODEX_HOME/auth.json" "$MOCK_SWAP_DEFAULT"
  start_home_mock "$beta_access"
  if "$cli" refresh beta >/dev/null 2>&1; then fail "retried with just a workspace ID"; fi
  [[ $(wc -l < "$MOCK_REQUEST_LOG") -eq 1 ]] || fail "sent an unverified default login"
  cmp -s "$HOME/before" "$profiles/beta/auth.json" || fail "synced another workspace member"

  # The verified login is replaced while its usage request is in flight.
  sed 's/token_beta/token_live/' "$HOME/before" > "$CODEX_HOME/auth.json"
  "$cli" refresh beta >/dev/null 2>&1 || fail "matching user could not retry"
  [[ ! -e "$MOCK_SWAP_DEFAULT" ]] || fail "mock did not swap the login"
  cmp -s "$HOME/before" "$profiles/beta/auth.json" || fail "synced after the user changed"
)

test_refresh_live_fallback_requires_matching_live_account() {
  local home_dir port_file server_pid output usage_url status=0
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta" "token_beta"
  printf 'beta\n' > "$home_dir/accounts/current_profile"
  cat > "$home_dir/auth.json" <<'JSON'
{"tokens":{"access_token":"token_live_other","account_id":"acct_other"}}
JSON

  port_file=$(mktemp)
  server_pid=$(start_mock_usage_server "$port_file" "token_beta")
  trap 'kill "${server_pid:-}" >/dev/null 2>&1 || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  usage_url="http://127.0.0.1:$(cat "$port_file")/usage"

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$usage_url" /bin/bash "$ROOT_DIR/bin/codex-auth" refresh beta 2>&1) || status=$?
  [[ $status -ne 0 ]] || fail "expected refresh to fail when live auth belongs to another account"
  assert_contains "$output" "token_expired"
  assert_contains "$(cat "$home_dir/accounts/profiles/beta/auth.json")" "token_beta"
  assert_not_contains "$(cat "$home_dir/accounts/profiles/beta/auth.json")" "token_live_other"

  kill "$server_pid" >/dev/null 2>&1 || true
  trap - RETURN
}

test_refresh_marks_session_backfilled_percents_as_approximate() {
  local home_dir port_file server_pid output usage_url now_iso
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_bare_alpha"
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"
  now_iso=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  write_session_rate_limit_rollout_fixture "$home_dir" "2026/07/12" "rollout-live" "$now_iso" 16 39

  port_file=$(mktemp)
  server_pid=$(start_mock_usage_server "$port_file" "" "token_bare_alpha")
  trap 'kill "${server_pid:-}" >/dev/null 2>&1 || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  usage_url="http://127.0.0.1:$(cat "$port_file")/usage"

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$usage_url" /bin/bash "$ROOT_DIR/bin/codex-auth" refresh alpha 2>&1)
  assert_contains "$output" "Refreshed alpha"
  assert_contains "$output" "~84%"
  assert_contains "$output" "~61%"

  kill "$server_pid" >/dev/null 2>&1 || true
  trap - RETURN
}

test_refresh_shows_reset_credits_left_with_next_expiry() {
  local home_dir port_file server_pid output base_url
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"

  port_file=$(mktemp)
  server_pid=$(start_mock_usage_server "$port_file")
  trap 'kill "${server_pid:-}" >/dev/null 2>&1 || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  base_url="http://127.0.0.1:$(cat "$port_file")"

  # Count only (no reset-credits endpoint): taken from the usage payload.
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$base_url/usage" /bin/bash "$ROOT_DIR/bin/codex-auth" refresh --utc alpha 2>&1)
  assert_contains "$output" "RESETS LEFT"
  assert_contains "$output" "| 2 "
  assert_not_contains "$output" "next exp"

  # With the credits list: soonest expiry of the available credits; ids never stored.
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$base_url/usage" CODEX_AUTH_RESET_CREDITS_URL="$base_url/reset-credits" /bin/bash "$ROOT_DIR/bin/codex-auth" refresh --utc alpha 2>&1)
  assert_contains "$output" "2 · next exp 2026-12-01"
  assert_not_contains "$(cat "$home_dir/accounts/profiles/alpha/usage.json")" "credit_"

  # At the limit with usable credits; an unused window's moving reset time is hidden.
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$base_url/usage-unused" CODEX_AUTH_RESET_CREDITS_URL="$base_url/reset-credits" /bin/bash "$ROOT_DIR/bin/codex-auth" refresh --utc alpha 2>&1)
  assert_contains "$output" "2 usable now · next exp 2026-12-01"
  assert_not_contains "$output" "2026-03-28"
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" current 2>&1)
  assert_contains "$output" "resets=2 usable now"

  kill "$server_pid" >/dev/null 2>&1 || true
  trap - RETURN
}

test_reset_redeems_soonest_credit_only_with_yes_and_keeps_active_profile() {
  local home_dir port_file server_pid output base_url consume_log status
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta" "token_beta"
  cp "$home_dir/accounts/profiles/beta/auth.json" "$home_dir/auth.json"
  printf 'beta\n' > "$home_dir/accounts/current_profile"
  consume_log=$(mktemp)
  rm -f "$consume_log"

  port_file=$(mktemp)
  server_pid=$(MOCK_CONSUME_LOG="$consume_log" start_mock_usage_server "$port_file")
  trap 'kill "${server_pid:-}" >/dev/null 2>&1 || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  base_url="http://127.0.0.1:$(cat "$port_file")"

  # A stubbed usage URL without a stubbed credits URL must never reach the live endpoint.
  status=0
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$base_url/usage-unused" /bin/bash "$ROOT_DIR/bin/codex-auth" reset alpha --yes 2>&1) || status=$?
  [[ $status -ne 0 ]] || fail "expected reset to refuse without CODEX_AUTH_RESET_CREDITS_URL"
  assert_contains "$output" "CODEX_AUTH_RESET_CREDITS_URL"

  # Not at a limit: nothing usable, nothing redeemed.
  status=0
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$base_url/usage" CODEX_AUTH_RESET_CREDITS_URL="$base_url/reset-credits" /bin/bash "$ROOT_DIR/bin/codex-auth" reset alpha --yes 2>&1) || status=$?
  [[ $status -ne 0 ]] || fail "expected reset to refuse when no credit is usable"
  assert_contains "$output" "none is usable now"

  # At a limit without --yes: says what it would do, redeems nothing.
  status=0
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$base_url/usage-unused" CODEX_AUTH_RESET_CREDITS_URL="$base_url/reset-credits" /bin/bash "$ROOT_DIR/bin/codex-auth" reset alpha 2>&1) || status=$?
  [[ $status -ne 0 ]] || fail "expected reset without --yes to stop"
  assert_contains "$output" "Re-run with --yes"
  [[ ! -s "$consume_log" ]] || fail "expected no consume call before --yes"

  # With --yes: one consume call for the soonest-expiring credit. This server
  # never applies it, so stale figures are not shown as After.
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$base_url/usage-unused" CODEX_AUTH_RESET_CREDITS_URL="$base_url/reset-credits" CODEX_AUTH_RESET_POLL_SECONDS=0 CODEX_AUTH_RESET_POLL_TRIES=3 /bin/bash "$ROOT_DIR/bin/codex-auth" reset alpha --yes 2>&1)
  assert_contains "$output" "Before:"
  assert_contains "$output" "Redeemed 1 reset credit for 'alpha': 2 window(s) reset"
  assert_contains "$output" "the server has not refreshed the figures yet"
  assert_not_contains "$output" "After:"
  [[ $(wc -l < "$consume_log") -eq 1 ]] || fail "expected exactly one consume call"
  assert_contains "$(cat "$consume_log")" '"credit_id": "credit_soon"'
  assert_contains "$(cat "$consume_log")" '"redeem_request_id": "'
  [[ "$(cat "$home_dir/accounts/current_profile")" == "beta" ]] || fail "expected active profile to stay beta"
  cmp -s "$home_dir/auth.json" "$home_dir/accounts/profiles/beta/auth.json" || fail "expected live auth.json untouched"

  kill "$server_pid" >/dev/null 2>&1 || true
  trap - RETURN
}

test_reset_after_waits_for_the_server_to_apply_the_redeem() {
  local home_dir port_file server_pid output base_url
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  port_file=$(mktemp)
  server_pid=$(MOCK_CONSUME_LOG=/dev/null MOCK_RESET_LAG=6 start_mock_usage_server "$port_file")
  trap 'kill "${server_pid:-}" >/dev/null 2>&1 || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  base_url="http://127.0.0.1:$(cat "$port_file")"

  # Reads 1-5 after the redeem are stale; the 6th (the default budget) shows weekly 100 % left.
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$base_url/usage-unused" CODEX_AUTH_RESET_CREDITS_URL="$base_url/reset-credits" CODEX_AUTH_RESET_POLL_SECONDS=0 /bin/bash "$ROOT_DIR/bin/codex-auth" reset alpha --yes 2>&1)
  assert_contains "$output" "After:"
  assert_not_contains "$output" "has not refreshed"
  assert_contains "${output#*After:}" "weekly 100%"

  kill "$server_pid" >/dev/null 2>&1 || true
  trap - RETURN
}

test_list_marks_fallback_endpoint_usage_as_approximate() {
  local home_dir output
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  cat > "$home_dir/accounts/profiles/alpha/usage.json" <<'JSON'
{
  "fetchedAt":"2026-03-27T23:10:00Z",
  "plan_type":"plus",
  "endpoint":"fallback",
  "backend_derived":{
    "five_hour_remaining_percent":84,
    "weekly_remaining_percent":61
  },
  "derived":{
    "five_hour_remaining_percent":84,
    "weekly_remaining_percent":61
  }
}
JSON
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list)
  assert_contains "$output" "~84%"
  assert_contains "$output" "~61%"

  # Legacy usage.json without the endpoint field: infer fallback from the URL.
  cat > "$home_dir/accounts/profiles/alpha/usage.json" <<'JSON'
{
  "fetchedAt":"2026-03-27T23:10:00Z",
  "plan_type":"plus",
  "url":"https://chatgpt.com/backend-api/wham/usage",
  "backend_derived":{
    "five_hour_remaining_percent":84,
    "weekly_remaining_percent":61
  },
  "derived":{
    "five_hour_remaining_percent":84,
    "weekly_remaining_percent":61
  }
}
JSON
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list)
  assert_contains "$output" "~84%"
  assert_contains "$output" "~61%"
}

test_refresh_ignores_stale_session_snapshots() {
  local home_dir port_file server_pid output usage_url
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_bare_alpha"
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"
  write_session_rate_limit_rollout_fixture "$home_dir" "2026/07/10" "rollout-old" "2026-07-10T10:00:00Z" 16 39

  port_file=$(mktemp)
  server_pid=$(start_mock_usage_server "$port_file" "" "token_bare_alpha")
  trap 'kill "${server_pid:-}" >/dev/null 2>&1 || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  usage_url="http://127.0.0.1:$(cat "$port_file")/usage"

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$usage_url" CODEX_AUTH_NOW="2026-07-12T12:00:00Z" /bin/bash "$ROOT_DIR/bin/codex-auth" refresh alpha 2>&1)
  assert_contains "$output" "Refreshed alpha"
  assert_not_contains "$output" "84%"
  assert_not_contains "$output" "61%"
  assert_not_contains "$output" "~"

  kill "$server_pid" >/dev/null 2>&1 || true
  trap - RETURN
}

test_refresh_continues_after_profile_failures_and_summarizes() {
  local home_dir port_file server_pid output usage_url status=0
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  create_profile_fixture "$home_dir" "beta" "beta@example.com" "acct_beta" "token_beta"
  create_profile_fixture "$home_dir" "gamma" "gamma@example.com" "acct_gamma" "token_gamma"
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"

  port_file=$(mktemp)
  server_pid=$(start_mock_usage_server "$port_file" "token_beta,token_gamma")
  trap 'kill "${server_pid:-}" >/dev/null 2>&1 || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  usage_url="http://127.0.0.1:$(cat "$port_file")/usage"

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$usage_url" /bin/bash "$ROOT_DIR/bin/codex-auth" refresh --all 2>&1) || status=$?
  [[ $status -ne 0 ]] || fail "expected refresh --all to exit non-zero when some profiles fail"
  assert_contains "$output" "Refreshing 1/3: alpha..."
  assert_contains "$output" "Refreshing 2/3: beta..."
  assert_contains "$output" "Refreshing 3/3: gamma..."
  assert_contains "$output" "Refreshed alpha"
  assert_contains "$output" "Failed beta"
  assert_contains "$output" "Failed gamma"
  assert_not_contains "$output" "Refreshing 1/3 ["
  assert_contains "$output" "Refresh issue: 2 profiles need attention"
  [[ "$(grep -c "↳ issue: token_expired: access token expired" <<< "$output")" -eq 2 ]] || fail "expected both expired profiles: $output"
  assert_not_contains "$output" "ISSUE"
  assert_not_contains "$output" "token_beta"
  assert_not_contains "$output" "token_gamma"
  assert_not_contains "$output" "profiles failed to refresh. See issue lines above."
  assert_not_contains "$output" "profile failed to refresh. See issue lines above."
  assert_contains "$output" "To repair a profile token, run: codex-auth add <profile>"
  assert_not_contains "$output" "beta: Unable to refresh usage for 'beta': token_expired:"
  assert_not_contains "$output" "gamma: Unable to refresh usage for 'gamma': token_expired:"
  assert_contains "$output" "PROFILE"
  assert_contains "$output" "alpha@example.com"
  assert_contains "$output" "beta@example.com"
  assert_contains "$output" "gamma@example.com"
  [[ -f "$home_dir/accounts/profiles/alpha/usage.json" ]] || fail "expected alpha usage.json to be written"
  [[ -f "$home_dir/accounts/profiles/beta/usage.json" ]] || fail "expected beta usage.json to record refresh failure"
  [[ -f "$home_dir/accounts/profiles/gamma/usage.json" ]] || fail "expected gamma usage.json to record refresh failure"
  python3 -I -S - "$home_dir/accounts/profiles/beta/usage.json" <<'PY' || fail "expected beta usage.json to include lastRefreshError"
import json
import sys
from pathlib import Path

usage = json.loads(Path(sys.argv[1]).read_text())
assert usage["lastRefreshError"]["summary"].startswith("token_expired:")
PY

  kill "$server_pid" >/dev/null 2>&1 || true
  trap - RETURN
}

test_list_skips_session_stats_by_default_and_with_stats_opts_in() {
  local home_dir pricing_file pricing_cache output stats_output
  home_dir=$(mktemp -d)
  pricing_file=$(mktemp)
  pricing_cache="$home_dir/accounts/pricing-cache.json"
  create_profile_fixture "$home_dir" "demo" "demo@example.com" "acct_demo"
  write_usage_fixture "$home_dir" "demo" 88 1774656360 77 1774829160
  write_rollout_fixture "$home_dir" "2026/04/12" "rollout-a" "2026-04-12T08:05:00Z" "gpt-5.4" 1000 200 100 40 1100
  write_rollout_fixture "$home_dir" "2026/04/08" "rollout-b" "2026-04-08T08:05:00Z" "gpt-5.3-codex" 2000 500 200 80 2200
  write_pricing_fixture "$pricing_file"

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_PRICING_URL="file://$pricing_file" CODEX_AUTH_NOW="2026-04-12T12:00:00Z" /bin/bash "$ROOT_DIR/bin/codex-auth" list)
  assert_contains "$output" "demo"
  assert_not_contains "$output" "Session usage:"
  [[ ! -f "$pricing_cache" ]] || fail "expected default list to avoid creating pricing cache"

  stats_output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_PRICING_URL="file://$pricing_file" CODEX_AUTH_NOW="2026-04-12T12:00:00Z" /bin/bash "$ROOT_DIR/bin/codex-auth" list --with-stats)
  assert_contains "$stats_output" "Session usage: today 1 session"
  assert_contains "$stats_output" '$0.0036 API-eq'
  assert_contains "$stats_output" "1.1k tokens"
  assert_contains "$stats_output" "Session usage: 7d    2 sessions"
  assert_contains "$stats_output" '$0.0091 API-eq'
}

test_refresh_with_stats_flag_includes_session_footer() {
  local home_dir port_file server_pid output usage_url pricing_file
  home_dir=$(mktemp -d)
  pricing_file=$(mktemp)
  create_profile_fixture "$home_dir" "alpha" "alpha@example.com" "acct_alpha" "token_alpha"
  cp "$home_dir/accounts/profiles/alpha/auth.json" "$home_dir/auth.json"
  write_rollout_fixture "$home_dir" "2026/04/12" "rollout-a" "2026-04-12T08:05:00Z" "gpt-5.4" 1000 200 100 40 1100
  write_pricing_fixture "$pricing_file"

  port_file=$(mktemp)
  server_pid=$(start_mock_usage_server "$port_file")
  trap 'kill "${server_pid:-}" >/dev/null 2>&1 || true' RETURN
  wait_for_file "$port_file" || fail "mock usage server did not start"
  usage_url="http://127.0.0.1:$(cat "$port_file")/usage"

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_USAGE_URL="$usage_url" CODEX_AUTH_PRICING_URL="file://$pricing_file" CODEX_AUTH_NOW="2026-04-12T12:00:00Z" /bin/bash "$ROOT_DIR/bin/codex-auth" refresh-usage --all --with-stats 2>&1)
  assert_contains "$output" "Refreshed alpha"
  assert_contains "$output" "Session usage: today 1 session"
  assert_contains "$output" '$0.0036 API-eq'

  kill "$server_pid" >/dev/null 2>&1 || true
  trap - RETURN
}

test_stats_warn_on_cache_write_failure() (
  local cache=$1 warning
  CODEX_HOME=$(mktemp -d)
  export CODEX_HOME
  export CODEX_AUTH_PRICING_URL="file://$CODEX_HOME/prices"
  write_pricing_fixture "$CODEX_HOME/prices"
  write_rollout_fixture "$CODEX_HOME" "2026/04/12" "rollout-a" "2026-04-12T08:05:00Z" "gpt-5.4" 1000 200 100 40 1100
  mkdir -p "$CODEX_HOME/accounts/$cache-cache.json"
  warning=$(/bin/bash "$ROOT_DIR/bin/codex-auth" stats 2>&1 >/dev/null) || fail "failed $cache cache write stopped stats"
  [[ "$warning" == "Warning: could not write $cache cache." ]] || fail "missing or noisy $cache cache warning"
)

test_stats_reports_overview_daily_and_model_breakdown() {
  local home_dir pricing_file output
  home_dir=$(mktemp -d)
  pricing_file=$(mktemp)
  create_profile_fixture "$home_dir" "demo" "demo@example.com" "acct_demo"
  write_rollout_fixture "$home_dir" "2026/04/12" "rollout-a" "2026-04-12T08:05:00Z" "gpt-5.4" 1000 200 100 40 1100
  write_rollout_fixture "$home_dir" "2026/04/08" "rollout-b" "2026-04-08T08:05:00Z" "gpt-5.3-codex" 2000 500 200 80 2200
  write_rollout_fixture "$home_dir" "2026/03/20" "rollout-c" "2026-03-20T08:05:00Z" "" 1500 300 150 70 1650
  write_pricing_fixture "$pricing_file"

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_PRICING_URL="file://$pricing_file" CODEX_AUTH_NOW="2026-04-12T12:00:00Z" /bin/bash "$ROOT_DIR/bin/codex-auth" stats)
  assert_contains "$output" "Session statistics (local time)"
  assert_contains "$output" "All (24d)"
  assert_contains "$output" "API-eq / day"
  assert_contains "$output" '$0.0013'
  assert_contains "$output" "Daily activity (30d)"
  assert_contains "$output" "Model breakdown (30d)"
  assert_contains "$output" "gpt-5.3-codex"
  assert_contains "$output" "unknown*"
  assert_contains "$output" "Unknown-model events use fallback pricing from gpt-5.4"
  assert_contains "$output" "Reasoning output is shown separately for visibility"
}

test_dot_prefixed_profiles_are_listed_and_dot_names_refused() {
  local home_dir output names status=0
  home_dir=$(mktemp -d)
  create_profile_fixture "$home_dir" ".work" "work@example.com" "acct_work"
  create_profile_fixture "$home_dir" "..x" "x@example.com" "acct_x"
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list 2>&1)
  assert_contains "$output" ".work"
  assert_contains "$output" "..x"
  names=$(CODEX_HOME="$home_dir" /bin/bash -c 'source "$1"; _codex_auth_profile_names' _ "$ROOT_DIR/completions/codex-auth.bash" | LC_ALL=C sort | tr '\n' ' ')
  [[ "$names" == "..x .work " ]] || fail "completion should offer dotted profiles, got '$names'"
  for name in . ..; do
    status=0
    output=$(CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" remove "$name" 2>&1) || status=$?
    [[ $status -ne 0 ]] || fail "remove '$name' should be refused"
    assert_contains "$output" "Invalid profile name"
  done
  [[ -d "$home_dir/accounts/profiles/.work" ]] || fail "remove .. must not touch the profiles"
  mkdir -p "$home_dir/accounts/profiles/.stfolder"
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list 2>&1)
  assert_not_contains "$output" ".stfolder"
  names=$(CODEX_HOME="$home_dir" /bin/bash -O dotglob -c 'source "$1"; _codex_auth_profile_names' _ "$ROOT_DIR/completions/codex-auth.bash" | LC_ALL=C sort | tr '\n' ' ')
  [[ "$names" == "..x .work " ]] || fail "completion under dotglob should list each profile once and skip .stfolder, got '$names'"
  # A profile saved as '.' before 0.13.4 lives in profiles/ itself; live auth has rotated since.
  printf '%s\n' '{"profileName":".","accountId":"acct_dot"}' > "$home_dir/accounts/profiles/meta.json"
  printf '%s\n' '{"tokens":{"access_token":"a1","refresh_token":"r1","account_id":"acct_dot"}}' > "$home_dir/accounts/profiles/auth.json"
  printf '%s\n' '{"tokens":{"access_token":"a2","refresh_token":"r2","account_id":"acct_dot"}}' > "$home_dir/auth.json"
  printf '.\n' > "$home_dir/accounts/current_profile"
  status=0
  output=$(CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" switch ..x 2>&1) || status=$?
  [[ $status -ne 0 ]] || fail "switch must not overwrite the live tokens of a legacy '.' profile"
  assert_contains "$output" "Save it under a new name first"
  CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" save dot >/dev/null 2>&1 || fail "save should keep the legacy login"
  CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" switch ..x >/dev/null 2>&1 || fail "switch should work once the legacy login is saved"
  grep -q '"r2"' "$home_dir/accounts/profiles/dot/auth.json" || fail "the saved legacy login should keep its rotated tokens"
  mkdir -p "$home_dir/accounts/profiles/.meta-only" "$home_dir/accounts/profiles/.work backup"
  printf '{}\n' > "$home_dir/accounts/profiles/.meta-only/meta.json"
  cp "$home_dir/accounts/profiles/.work/auth.json" "$home_dir/accounts/profiles/.work backup/auth.json"
  output=$(NO_COLOR=1 CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" list 2>&1)
  assert_not_contains "$output" ".meta-only"
  assert_not_contains "$output" ".work backup"
  # A stale '.' marker must not block switching away from a named login whose tokens rotated.
  printf '%s\n' '{"tokens":{"access_token":"a3","refresh_token":"r3","account_id":"acct_x"}}' > "$home_dir/auth.json"
  printf '.\n' > "$home_dir/accounts/current_profile"
  CODEX_HOME="$home_dir" /bin/bash "$ROOT_DIR/bin/codex-auth" switch dot >/dev/null 2>&1 || fail "a stale '.' marker should not block switching away from ..x"
  grep -q '"r3"' "$home_dir/accounts/profiles/..x/auth.json" || fail "the rotated ..x tokens should be saved on switch"
  names=$(CODEX_HOME="$home_dir" /bin/bash -O failglob -c 'source "$1"; _codex_auth_profile_names' _ "$ROOT_DIR/completions/codex-auth.bash" 2>&1 | LC_ALL=C sort | tr '\n' ' ')
  [[ "$names" == "..x .work dot " ]] || fail "completion under failglob should list the profiles, got '$names'"
}

test_stats_assigns_each_day_with_that_dates_own_utc_offset() {
  local home_dir pricing_file output
  home_dir=$(mktemp -d)
  pricing_file=$(mktemp)
  create_profile_fixture "$home_dir" "demo" "demo@example.com" "acct_demo"
  # Prague is +01:00 on 20 Mar and +02:00 on 11 Apr; a fixed offset gets one of them wrong in any season.
  write_rollout_fixture "$home_dir" "2026/03/20" "rollout-winter" "2026-03-20T22:30:00Z" "gpt-5.4" 1000 200 100 40 1100
  write_rollout_fixture "$home_dir" "2026/04/11" "rollout-summer" "2026-04-11T22:30:00Z" "gpt-5.4" 1000 200 100 40 1100
  write_pricing_fixture "$pricing_file"
  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_PRICING_URL="file://$pricing_file" CODEX_AUTH_NOW="2026-04-12T12:00:00Z" /bin/bash "$ROOT_DIR/bin/codex-auth" stats)
  assert_contains "$output" "2026-03-20         1"
  assert_contains "$output" "2026-04-12         1"
  assert_not_contains "$output" "2026-03-21"
  assert_not_contains "$output" "2026-04-11"
}

test_statistics_alias_and_all_period_cap_daily_rows() {
  local home_dir pricing_file output count i day rel_dir timestamp
  home_dir=$(mktemp -d)
  pricing_file=$(mktemp)
  create_profile_fixture "$home_dir" "demo" "demo@example.com" "acct_demo"
  write_pricing_fixture "$pricing_file"
  for i in $(seq 0 34); do
    day=$(python3 -I -S - <<PY
import datetime as dt
print((dt.date(2026, 4, 12) - dt.timedelta(days=$i)).isoformat())
PY
)
    rel_dir=${day//-//}
    timestamp="${day}T08:05:00Z"
    write_rollout_fixture "$home_dir" "$rel_dir" "rollout-$i" "$timestamp" "gpt-5.4" 1000 100 100 10 1100
  done

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_PRICING_URL="file://$pricing_file" CODEX_AUTH_NOW="2026-04-12T12:00:00Z" /bin/bash "$ROOT_DIR/bin/codex-auth" statistics --period all)
  assert_contains "$output" "Daily activity (All (35d)), latest 31 days shown"
  count=$(printf '%s\n' "$output" | grep -c '^2026-')
  [[ "$count" -eq 31 ]] || fail "expected 31 daily rows in all-period view, got $count"
}

test_stats_uses_standard_pricing_tier_and_explains_cost_methodology() {
  local home_dir pricing_file output
  home_dir=$(mktemp -d)
  pricing_file=$(mktemp)
  create_profile_fixture "$home_dir" "demo" "demo@example.com" "acct_demo"
  write_rollout_fixture "$home_dir" "2026/04/12" "rollout-a" "2026-04-12T08:05:00Z" "gpt-5.4" 1000 200 100 40 1100
  write_pricing_fixture_with_priority "$pricing_file"

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_PRICING_URL="file://$pricing_file" CODEX_AUTH_NOW="2026-04-12T12:00:00Z" /bin/bash "$ROOT_DIR/bin/codex-auth" stats --period today)
  assert_contains "$output" '$0.0036'
  assert_not_contains "$output" '$0.0072'
  assert_contains "$output" "Cost methodology:"
  assert_contains "$output" "(input tokens - cached input tokens) × input rate"
  assert_contains "$output" "cached input tokens × cached-input rate"
  assert_contains "$output" "output tokens × output rate"
}

test_stats_uses_exact_pricing_for_models_found_later_on_the_pricing_page() {
  local home_dir pricing_file output
  home_dir=$(mktemp -d)
  pricing_file=$(mktemp)
  create_profile_fixture "$home_dir" "demo" "demo@example.com" "acct_demo"
  write_pricing_fixture_multi_section "$pricing_file"
  write_rollout_fixture "$home_dir" "2026/04/12" "rollout-54mini" "2026-04-12T08:05:00Z" "gpt-5.4-mini" 1000000 0 0 0 1000000
  write_rollout_fixture "$home_dir" "2026/04/12" "rollout-54nano" "2026-04-12T08:06:00Z" "gpt-5.4-nano" 1000000 0 0 0 1000000
  write_rollout_fixture "$home_dir" "2026/04/12" "rollout-53" "2026-04-12T08:07:00Z" "gpt-5.3-codex" 1000000 0 0 0 1000000
  write_rollout_fixture "$home_dir" "2026/04/12" "rollout-52" "2026-04-12T08:08:00Z" "gpt-5.2-codex" 1000000 0 0 0 1000000
  write_rollout_fixture "$home_dir" "2026/04/12" "rollout-51mini" "2026-04-12T08:09:00Z" "gpt-5.1-codex-mini" 1000000 0 0 0 1000000
  write_rollout_fixture "$home_dir" "2026/04/12" "rollout-51max" "2026-04-12T08:10:00Z" "gpt-5.1-codex-max" 1000000 0 0 0 1000000

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_PRICING_URL="file://$pricing_file" CODEX_AUTH_NOW="2026-04-12T12:00:00Z" /bin/bash "$ROOT_DIR/bin/codex-auth" stats --period today)
  assert_contains "$output" '$5.95'
  assert_contains "$output" 'gpt-5.3-codex'
  assert_contains "$output" 'gpt-5.2-codex'
  assert_contains "$output" 'gpt-5.1-codex-mini'
  assert_contains "$output" 'gpt-5.1-codex-max'
  assert_contains "$output" '$0.025'
  assert_contains "$output" '$0.175'
  assert_not_contains "$output" 'gpt-5.3-codex → gpt-5.4'
  assert_not_contains "$output" 'gpt-5.2-codex → gpt-5.4'
  assert_not_contains "$output" 'gpt-5.1-codex-mini → gpt-5.4'
  assert_not_contains "$output" 'gpt-5.1-codex-max → gpt-5.4'
}

test_default_pricing_cache_ttl_keeps_week_old_prices_fresh() {
  local home_dir pricing_file cache_file output
  home_dir=$(mktemp -d)
  pricing_file=$(mktemp)
  cache_file="$home_dir/accounts/pricing-cache.json"
  mkdir -p "$home_dir/accounts"
  create_profile_fixture "$home_dir" "demo" "demo@example.com" "acct_demo"
  write_pricing_fixture_multi_section "$pricing_file"
  write_rollout_fixture "$home_dir" "2026/04/12" "rollout-53" "2026-04-12T08:07:00Z" "gpt-5.3-codex" 1000000 0 0 0 1000000
  cat > "$cache_file" <<'JSON'
{
  "cache_schema_version": 3,
  "tier": "standard",
  "fetched_at": "2026-04-06T12:00:00Z",
  "fallback_model": "gpt-5.4",
  "models": {
    "gpt-5.4": {
      "input": 2.5,
      "cached_input": 0.25,
      "output": 15
    }
  }
}
JSON

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_PRICING_URL="file://$pricing_file" CODEX_AUTH_NOW="2026-04-12T12:00:00Z" /bin/bash "$ROOT_DIR/bin/codex-auth" stats --period today)
  assert_contains "$output" 'gpt-5.3-codex → gpt-5.4'
  assert_contains "$output" 'status: fresh-cache'
}

test_stats_reuses_session_cache_and_recompute_bypasses_it() {
  local home_dir pricing_file cache_file output recompute_output rollout_file
  home_dir=$(mktemp -d)
  pricing_file=$(mktemp)
  cache_file="$home_dir/accounts/session-stats-cache.json"
  create_profile_fixture "$home_dir" "demo" "demo@example.com" "acct_demo"
  write_pricing_fixture "$pricing_file"
  write_rollout_fixture "$home_dir" "2026/04/12" "rollout-a" "2026-04-12T08:05:00Z" "gpt-5.4" 1000 200 100 40 1100
  rollout_file="$home_dir/sessions/2026/04/12/rollout-a.jsonl"
  mkdir -p "$home_dir/accounts"
  python3 -I -S - "$rollout_file" "$cache_file" <<'PY'
import json
import sys
from pathlib import Path
rollout_file = Path(sys.argv[1])
cache_file = Path(sys.argv[2])
stat = rollout_file.stat()
cache = {
    "cache_schema_version": 2,
    "sessions_dir": str(rollout_file.parents[3]),
    "entries": {
        "2026/04/12/rollout-a.jsonl": {
            "size": stat.st_size,
            "mtime_ns": stat.st_mtime_ns,
            "events": [{
                "timestamp": "2026-04-12T08:05:00Z",
                "session_id": "rollout-a",
                "model": "gpt-5.4",
                "input_tokens": 9000,
                "cached_input_tokens": 0,
                "output_tokens": 900,
                "reasoning_output_tokens": 90,
                "total_tokens": 9900
            }]
        }
    }
}
cache_file.write_text(json.dumps(cache), encoding="utf-8")
PY

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_PRICING_URL="file://$pricing_file" CODEX_AUTH_NOW="2026-04-12T12:00:00Z" /bin/bash "$ROOT_DIR/bin/codex-auth" stats --period today)
  assert_contains "$output" "9.9k"
  assert_contains "$output" "Stats cache:"

  recompute_output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_PRICING_URL="file://$pricing_file" CODEX_AUTH_NOW="2026-04-12T12:00:00Z" /bin/bash "$ROOT_DIR/bin/codex-auth" stats --period today --recompute)
  assert_contains "$recompute_output" "1.1k"
  assert_not_contains "$recompute_output" "9.9k"
}

test_stats_invalidates_old_pricing_cache_schema() {
  local home_dir pricing_file cache_file output
  home_dir=$(mktemp -d)
  pricing_file=$(mktemp)
  cache_file=$(mktemp)
  create_profile_fixture "$home_dir" "demo" "demo@example.com" "acct_demo"
  write_pricing_fixture_multi_section "$pricing_file"
  write_rollout_fixture "$home_dir" "2026/04/12" "rollout-53" "2026-04-12T08:07:00Z" "gpt-5.3-codex" 1000000 0 0 0 1000000
  cat > "$cache_file" <<'JSON'
{
  "cache_schema_version": 2,
  "tier": "standard",
  "fetched_at": "2026-04-12T12:00:00Z",
  "fallback_model": "gpt-5.4",
  "models": {
    "gpt-5.4": {
      "input": 2.5,
      "cached_input": 0.25,
      "output": 15
    }
  }
}
JSON

  output=$(TZ=Europe/Prague NO_COLOR=1 CODEX_HOME="$home_dir" CODEX_AUTH_PRICING_URL="file://$pricing_file" CODEX_AUTH_PRICING_CACHE_PATH="$cache_file" CODEX_AUTH_NOW="2026-04-12T12:00:00Z" /bin/bash "$ROOT_DIR/bin/codex-auth" stats --period today)
  assert_contains "$output" 'gpt-5.3-codex'
  assert_contains "$output" '$1.75'
  assert_not_contains "$output" 'gpt-5.3-codex → gpt-5.4'
}

# A source named with --from or CODEX_AUTH_INSTALL_FROM wins over the checkout.
test_installer_uses_the_named_source_from_a_checkout() {
  local source_dir prefix how PATH=$PATH
  PATH="$(make_stub_codex_dir):$PATH"
  source_dir=$(mktemp -d)
  mkdir -p "$source_dir/bin" "$source_dir/completions"
  printf '#!/usr/bin/env bash\necho named-source\n' > "$source_dir/bin/codex-auth"
  cp "$ROOT_DIR/completions/codex-auth.bash" "$source_dir/completions/"
  for how in flag env; do
    prefix=$(mktemp -d)
    if [[ "$how" == flag ]]; then
      bash "$ROOT_DIR/install.sh" --from "file://$source_dir" --prefix "$prefix" --skip-completions >/dev/null 2>&1
    else
      CODEX_AUTH_INSTALL_FROM="file://$source_dir" bash "$ROOT_DIR/install.sh" --prefix "$prefix" --skip-completions >/dev/null 2>&1
    fi
    [[ "$(bash "$prefix/bin/codex-auth")" == named-source ]] || fail "installer ignored the source given by $how"
  done
  prefix=$(mktemp -d)
  bash "$ROOT_DIR/install.sh" --prefix "$prefix" --skip-completions >/dev/null 2>&1
  cmp -s "$ROOT_DIR/bin/codex-auth" "$prefix/bin/codex-auth" || fail "installer did not use the checkout by default"

  # update runs a downloaded copy from /tmp: files planted there are no checkout.
  cp "$ROOT_DIR/install.sh" "$source_dir/codex-auth-install.a1b2c3"
  assert_contains "$(bash "$source_dir/codex-auth-install.a1b2c3" --check-deps --skip-completions 2>&1)" ", remote)"
}

file_mode() { python3 -I -S -c 'import os, sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$1"; }

# A codex whose login writes $HOME/incoming; with a signal name in
# $HOME/signal it then interrupts codex-auth.
make_login_stub() {
  export CODEX_AUTH_CODEX_BIN="$HOME/mock-codex"
  printf '%s\n' '#!/bin/bash' '[[ ${2:-} != status ]] || exit 0' 'cp "$HOME/incoming" "$CODEX_HOME/auth.json"' \
    '[[ ! -e "$HOME/signal" ]] || kill -TERM "$PPID"' > "$CODEX_AUTH_CODEX_BIN"
  chmod +x "$CODEX_AUTH_CODEX_BIN"
}

test_logins_are_written_private_and_whole() (
  setup_home_profiles
  local output bad live="$CODEX_HOME/auth.json"
  # What older versions left behind: readable folders and files.
  chmod 755 "$CODEX_HOME/accounts" "$profiles" "$profiles/alpha" "$profiles/beta"
  chmod 644 "$live" "$profiles/alpha/auth.json" "$profiles/beta/auth.json"
  "$cli" switch beta >/dev/null 2>&1 || fail "switch failed"
  [[ "$(file_mode "$live")" == 0o600 ]] || fail "switch left live auth readable"
  "$cli" save beta >/dev/null 2>&1 || fail "save failed"
  [[ "$(file_mode "$profiles/beta/auth.json")" == 0o600 ]] || fail "save left the snapshot readable"
  [[ "$(file_mode "$profiles")" == 0o700 && "$(file_mode "$CODEX_HOME/accounts")" == 0o700 ]] || fail "the profile store is open to others"

  # A damaged file never replaces a good one, in either direction.
  cp "$live" "$HOME/live.good"
  cp "$profiles/alpha/auth.json" "$HOME/alpha.good"
  for bad in '{"tokens":{"access_tok' '{}' '[]' '{"tokens":{"account_id":"acct_alpha"}}'; do
    printf '%s' "$bad" > "$profiles/alpha/auth.json"
    ! output=$("$cli" switch alpha 2>&1) || fail "switched to a damaged login: $bad"
    assert_contains "$output" "Could not switch"
    cmp "$HOME/live.good" "$live" || fail "a refused switch changed live auth"
    [[ "$(cat "$CODEX_HOME/accounts/current_profile")" == beta ]] || fail "a refused switch changed the marker"
    rm -rf "$HOME/beta.good" && cp -R "$profiles/beta" "$HOME/beta.good"
    printf '%s' "$bad" > "$live"
    ! output=$("$cli" save beta 2>&1) || fail "saved a damaged login: $bad"
    diff -r "$HOME/beta.good" "$profiles/beta" || fail "a refused save changed the profile"
    ! "$cli" save fresh >/dev/null 2>&1 || fail "saved a damaged login under a new name"
    [[ ! -e "$profiles/fresh" ]] || fail "a refused save left an empty profile"
    cp "$HOME/live.good" "$live"
  done
  # An API key is a login too.
  printf '{"OPENAI_API_KEY":"sk-test","tokens":null}' > "$live"
  "$cli" save keyed >/dev/null 2>&1 || fail "refused an API key login"
  cp "$HOME/live.good" "$live"
  cp "$HOME/alpha.good" "$profiles/alpha/auth.json"

  # A copy that fails half way leaves the old file in place.
  mkdir "$HOME/half"
  printf '%s\n' '#!/bin/bash' 'printf "{\"tok" > "${!#}"; exit 1' > "$HOME/half/cp"
  chmod +x "$HOME/half/cp"
  ! PATH="$HOME/half:$PATH" "$cli" switch alpha >/dev/null 2>&1 || fail "switch ignored a failed copy"
  cmp "$HOME/live.good" "$live" || fail "a failed switch truncated live auth"
  rm -rf "$HOME/beta.good" && cp -R "$profiles/beta" "$HOME/beta.good"
  ! PATH="$HOME/half:$PATH" "$cli" save beta >/dev/null 2>&1 || fail "save ignored a failed copy"
  diff -r "$HOME/beta.good" "$profiles/beta" || fail "a failed save damaged the profile"
  [[ -z "$(find "$CODEX_HOME" -name '*.tmp.*')" ]] || fail "left staging files: $(find "$CODEX_HOME" -name '*.tmp.*')"
)

test_add_never_loses_or_replaces_another_login() (
  setup_home_profiles
  make_login_stub
  local output live="$CODEX_HOME/auth.json"
  cp "$live" "$HOME/alpha.live"
  cp -R "$profiles/beta" "$HOME/beta.good"
  # Signed in with the wrong account, or with half a login: beta stays.
  printf '{"tokens":{"account_id":"acct_new","access_token":"a","refresh_token":"rt_new"}}' > "$HOME/incoming"
  ! output=$("$cli" add beta 2>&1) || fail "add replaced beta with another account"
  assert_contains "$output" "different account than 'beta'"
  cmp "$HOME/incoming" "${output##*kept at }" || fail "lost the other login"
  printf '{"tokens":{"account_id":"acct_beta","id_token":"%s","access_token":"%s"}}' "$beta_id" "$beta_access" > "$HOME/incoming"
  ! output=$("$cli" add beta 2>&1) || fail "add accepted a login without a refresh token"
  assert_contains "$output" "incomplete login"
  diff -r "$HOME/beta.good" "$profiles/beta" || fail "a refused add changed beta"
  cmp "$HOME/alpha.live" "$live" || fail "a refused add changed live auth"

  # A damaged snapshot can still be repaired by signing in again.
  printf '{"tok' > "$profiles/beta/auth.json"
  sed 's/rt_beta/rt_repaired/' "$HOME/beta.good/auth.json" > "$HOME/incoming"
  "$cli" add beta >/dev/null 2>&1 || fail "add could not repair a damaged profile"
  cmp "$HOME/incoming" "$profiles/beta/auth.json" || fail "add did not repair beta"
  for output in '' '{"profileN' '{"accountId":"acct_alpha","email":"alpha@example.com"}'; do
    printf '%s' "$output" > "$profiles/beta/meta.json"
    "$cli" add beta >/dev/null 2>&1 || fail "add refused the right account because of a damaged meta.json: $output"
    grep -q acct_beta "$profiles/beta/meta.json" || fail "add did not repair meta.json"
  done

  # The live login belongs to no profile: keep it and say where.
  printf '{"tokens":{"account_id":"acct_loose","access_token":"l","refresh_token":"rt_loose"}}' > "$live"
  cp "$live" "$HOME/loose"
  printf '{"tokens":{"account_id":"acct_gamma","access_token":"g","refresh_token":"rt_gamma"}}' > "$HOME/incoming"
  output=$("$cli" add gamma 2>&1) || fail "add gamma failed: $output"
  assert_contains "$output" "was not saved as any profile"
  cmp "$HOME/loose" "$CODEX_HOME"/auth.json.untracked.* || fail "add deleted the only copy of an unsaved login"
  [[ ! -e "$live.pre-add" ]] || fail "the kept login blocks the next add"

  # Interrupted after a renewal of the live account: the old chain is spent,
  # so the new one must stay live and reach the snapshot.
  touch "$HOME/signal"
  printf '{"tokens":{"account_id":"acct_gamma","id_token":"","access_token":"g","refresh_token":"rt_gamma2"}}' > "$HOME/incoming"
  sed "s/rt_alpha/rt_alpha2/" "$HOME/alpha.live" > "$HOME/incoming"
  cp "$HOME/alpha.live" "$live"
  printf 'alpha\n' > "$CODEX_HOME/accounts/current_profile"
  ! "$cli" add alpha >/dev/null 2>&1 || fail "an interrupted add reported success"
  cmp "$HOME/incoming" "$live" || fail "an interrupted renewal put the spent login back"
  cmp "$HOME/incoming" "$profiles/alpha/auth.json" || fail "an interrupted renewal left the spent login in the profile"
)

test_failed_save_during_add_restores_the_previous_login() (
  setup_home_profiles
  make_login_stub
  local output
  cp "$CODEX_HOME/auth.json" "$HOME/alpha.live"
  printf '{"tokens":{"account_id":"acct_gamma","access_token":"g","refresh_token":"rt_gamma"}}' > "$HOME/incoming"
  printf 'in the way\n' > "$profiles/gamma"
  ! output=$("$cli" add gamma 2>&1) || fail "add ignored a failed save"
  cmp "$HOME/alpha.live" "$CODEX_HOME/auth.json" || fail "a failed add did not restore the live login"
  cmp "$HOME/incoming" "$CODEX_HOME"/auth.json.unmatched.* || fail "a failed add lost the new login"
)

test_remove_only_deletes_saved_profiles() (
  setup_home_profiles
  local output
  mkdir "$profiles/notes"
  printf 'keep\n' > "$profiles/notes/todo"
  ! output=$("$cli" remove notes 2>&1) || fail "remove deleted a folder that is no profile"
  assert_contains "$output" "does not look like a saved profile"
  [[ -f "$profiles/notes/todo" ]] || fail "remove deleted an unrelated file"
  "$cli" remove beta >/dev/null 2>&1 || fail "remove refused a saved profile"
  [[ ! -e "$profiles/beta" ]] || fail "remove left beta behind"
)

test_touch_keeps_a_login_made_meanwhile() (
  setup_home_profiles
  local output original
  export CODEX_AUTH_CODEX_BIN="$HOME/mock-codex" TMPDIR="$HOME/tmp"
  mkdir "$TMPDIR"
  # While codex runs for beta, someone signs in with an unsaved account.
  printf '%s\n' '#!/bin/bash' 'cp "$HOME/incoming" "$CODEX_HOME/auth.json"' 'exit "$(cat "$HOME/code")"' > "$CODEX_AUTH_CODEX_BIN"
  chmod +x "$CODEX_AUTH_CODEX_BIN"
  printf '{"tokens":{"account_id":"acct_new","access_token":"n","refresh_token":"rt_new"}}' > "$HOME/incoming"
  echo 0 > "$HOME/code"
  for original in alpha none; do
    if [[ "$original" == none ]]; then rm "$CODEX_HOME/auth.json" "$CODEX_HOME/accounts/current_profile"; fi
    ! output=$("$cli" touch beta 2>&1) || fail "touch hid the conflict"
    assert_contains "$output" "a login that no profile has"
    cmp "$HOME/incoming" "$CODEX_HOME/auth.json" || fail "touch erased a new login (live before: $original)"
    grep -q rt_alpha "$profiles/alpha/auth.json" || fail "touch lost alpha"
    grep -q rt_beta "$profiles/beta/auth.json" || fail "touch lost beta"
  done

  # An interrupted touch leaves no copy of a login in the temp folder.
  cp "$profiles/alpha/auth.json" "$CODEX_HOME/auth.json"
  printf 'alpha\n' > "$CODEX_HOME/accounts/current_profile"
  rm -rf "$TMPDIR" && mkdir "$TMPDIR"
  printf '%s\n' '#!/bin/bash' 'kill -TERM "$PPID"; sleep 1' > "$CODEX_AUTH_CODEX_BIN"
  ! "$cli" touch beta >/dev/null 2>&1 || fail "an interrupted touch reported success"
  ! grep -rq 'rt_' "$TMPDIR" || fail "an interrupted touch left a login in $TMPDIR"
)

test_interrupted_home_move_can_be_finished() (
  setup_home_profiles
  local state
  cp "$profiles/beta/auth.json" "$HOME/beta.good"
  # What a kill leaves: the pointer is staged; then the file is in both places.
  for state in staged linked; do
    rm -rf "$homes/beta" "$profiles/beta/auth.json"
    cp "$HOME/beta.good" "$profiles/beta/auth.json"
    mkdir -p "$homes/beta"
    ln -s "$homes/beta/auth.json" "$profiles/beta/auth.json.homing"
    if [[ "$state" == linked ]]; then ln "$profiles/beta/auth.json" "$homes/beta/auth.json"; fi
    "$cli" home beta >/dev/null 2>&1 || fail "could not finish a move interrupted when $state"
    [[ -L "$profiles/beta/auth.json" && ! -e "$profiles/beta/auth.json.homing" ]] || fail "the move is still half done ($state)"
    cmp "$HOME/beta.good" "$homes/beta/auth.json" || fail "the resumed move changed the login"
  done
)

# Give a profile (and with "live" the live login too) this refresh token.
set_refresh_token() {
  local file
  for file in "$profiles/$1/auth.json" ${3:+"$CODEX_HOME/auth.json"}; do
    python3 -I -S - "$file" "$2" <<'PY'
import json, os, sys
auth = json.load(open(sys.argv[1]))
auth['tokens']['refresh_token'] = sys.argv[2]
with open(sys.argv[1] + '.new', 'w') as handle:
    json.dump(auth, handle)
os.replace(sys.argv[1] + '.new', sys.argv[1])
PY
  done
}

test_stopping_a_refresh_never_costs_the_login() (
  setup_home_profiles
  python3 -I -S - "$cli" "$profiles/beta/auth.json" <<'PY' || fail "stopping a refresh cost the login"
import json, os, signal, socket, subprocess, sys, time
from pathlib import Path

cli, auth = sys.argv[1], Path(sys.argv[2])
server = socket.create_server(('127.0.0.1', 0))
server.settimeout(20)


def refresh(scheme):
    env = dict(os.environ, CODEX_AUTH_TOKEN_URL=f'{scheme}://127.0.0.1:{server.getsockname()[1]}/token')
    proc = subprocess.Popen([cli, 'refresh-tokens', '--force', 'beta'], env=env, start_new_session=True,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    conn = server.accept()[0]
    conn.settimeout(20)
    return proc, conn, conn.recv(65536)


def records():
    return list(auth.parent.glob('auth.json.rotated.*'))


# Stopped during the TLS handshake: nothing was sent, so nothing may stay blocked.
proc, conn, _ = refresh('https')
assert records(), 'no reservation before connecting'
os.killpg(proc.pid, signal.SIGTERM)
time.sleep(0.5)
conn.close()
proc.wait(20)
assert not records(), 'a stopped connection left the login blocked'

# Stopped after the token was sent: the reply is still saved.
proc, conn, request = refresh('http')
while b'refresh_token' not in request:
    request += conn.recv(65536)
os.killpg(proc.pid, signal.SIGTERM)
time.sleep(0.5)
tokens = dict(json.loads(auth.read_text())['tokens'], refresh_token='rt_after_stop')
body = json.dumps(tokens).encode()
try:
    conn.sendall(b'HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: %d\r\n\r\n' % len(body) + body)
except OSError:
    pass
conn.close()
proc.wait(20)
saved = ''
for _ in range(50):
    saved = json.loads(auth.read_text())['tokens']['refresh_token']
    if saved == 'rt_after_stop':
        break
    time.sleep(0.1)
assert saved == 'rt_after_stop', 'the reply was lost'
assert not records(), 'a saved reply left the login blocked'
PY
)

test_refresh_token_is_sent_only_once() (
  setup_home_profiles
  local output answer live profile record
  export MOCK_REQUEST_LOG="$HOME/requests" CODEX_AUTH_CODEX_BIN="$HOME/mock-codex"
  export MOCK_ROTATED_ID="$beta_id"
  printf '%s\n' '#!/bin/bash' 'touch "$HOME/started"' > "$CODEX_AUTH_CODEX_BIN"
  chmod +x "$CODEX_AUTH_CODEX_BIN"
  start_home_mock rt_dead
  # The server may have used the token: never send it again, from the snapshot
  # (beta) or from live auth (alpha).
  sed "s/rt_beta/rt_interrupted/" "$profiles/beta/auth.json" > "$HOME/interrupted"
  for profile in beta alpha; do
    live=""; [[ "$profile" == beta ]] || live=live
    for answer in partial 503 redirect dead; do
      set_refresh_token "$profile" "rt_$answer" $live
      cp "$profiles/$profile/auth.json" "$HOME/before"
      : > "$MOCK_REQUEST_LOG"
      ! output=$("$cli" refresh-tokens --force "$profile" 2>&1) || fail "$answer reported success"
      assert_not_contains "$output" "rt_$answer"
      ! output=$("$cli" refresh-tokens --force "$profile" 2>&1) || fail "$answer: a second try reported success"
      assert_contains "$output" "already spent or pending"
      [[ "$(grep -c '^POST' "$MOCK_REQUEST_LOG")" == 1 ]] || fail "$profile sent its refresh token twice after $answer"
      cmp "$HOME/before" "$profiles/$profile/auth.json" || fail "$answer changed the saved login"
      ! "$cli" touch "$profile" >/dev/null 2>&1 || fail "touch ran Codex with a token that may be spent"
      [[ ! -e "$HOME/started" ]] || fail "touch started Codex after $answer"
    done
    for record in "$profiles/$profile"/auth.json.rotated.*; do
      [[ "$(file_mode "$record")" == 0o600 ]] || fail "a recovery record is readable by others"
    done
    grep -q rotated_rt_partial "$profiles/$profile"/auth.json.rotated.* || fail "lost the partial replacement"
    set_refresh_token "$profile" "rt_done_$profile" $live
  done

  # Refused before use: the same token may be tried again.
  : > "$MOCK_REQUEST_LOG"
  set_refresh_token beta rt_429
  ! "$cli" refresh-tokens --force beta >/dev/null 2>&1 || fail "429 reported success"
  ! output=$("$cli" refresh-tokens --force beta 2>&1) || fail "429 reported success"
  assert_contains "$output" "can be tried again"
  [[ "$(grep -c '^POST' "$MOCK_REQUEST_LOG")" == 2 ]] || fail "a refused refresh blocked the token"
  set_refresh_token beta rt_beta
  ! CODEX_AUTH_TOKEN_URL="$(cat "$HOME/port.refused")" "$cli" refresh-tokens --force beta >/dev/null 2>&1 || fail "no connection reported success"
  "$cli" refresh-tokens --force beta >/dev/null 2>&1 || fail "a failed connection blocked the token"
  grep -q rotated_rt_beta "$profiles/beta/auth.json" || fail "beta did not rotate"
  # The connection opens but never gets as far as a request (no TLS here).
  set_refresh_token beta rt_tls
  : > "$MOCK_REQUEST_LOG"
  ! output=$(CODEX_AUTH_TOKEN_URL="https${CODEX_AUTH_TOKEN_URL#http}" "$cli" refresh-tokens --force beta 2>&1) || fail "a failed handshake reported success"
  assert_contains "$output" "nothing sent"
  ! grep -q '^POST' "$MOCK_REQUEST_LOG" || fail "the test reached the token endpoint"
  "$cli" refresh-tokens --force beta >/dev/null 2>&1 || fail "a connection that sent nothing blocked the token"

  # Codex renewed the live login since the last switch: touch must check that one.
  set_refresh_token alpha rt_saved
  sed 's/rt_saved/rt_503/' "$profiles/alpha/auth.json" > "$CODEX_HOME/auth.json"
  ! "$cli" refresh-tokens --force alpha >/dev/null 2>&1 || fail "503 reported success"
  ! "$cli" touch alpha >/dev/null 2>&1 || fail "touch used a live token that may be spent"
  [[ ! -e "$HOME/started" ]] || fail "touch started Codex with a live token that may be spent"
)

test_home_keeps_a_spent_token_blocked() (
  setup_home_profiles
  local output
  export MOCK_REQUEST_LOG="$HOME/requests" MOCK_ROTATED_ID="$beta_id"
  start_home_mock
  # The server may have used this token, so a move must not make it usable again.
  set_refresh_token beta rt_503
  ! "$cli" refresh-tokens --force beta >/dev/null 2>&1 || fail "503 reported success"
  output=$("$cli" home beta 2>&1) || assert_contains "$output" "already spent or pending"
  ! "$cli" refresh-tokens --force beta >/dev/null 2>&1 || fail "a second refresh reported success"
  [[ "$(grep -c '^POST' "$MOCK_REQUEST_LOG")" == 1 ]] || fail "home let the same refresh token be sent twice"
  ! "$cli" env beta >/dev/null 2>&1 || fail "env hands Codex a token that may be spent"
)

test_refresh_installs_only_its_own_login() (
  setup_home_profiles
  local output profile
  # The server answers every grant with a third user's tokens.
  export MOCK_ROTATED_ID="$(make_jwt other@example.com sub_other 1900000000)"
  start_home_mock
  for profile in alpha beta; do
    cp "$profiles/$profile/auth.json" "$HOME/before"
    cp "$CODEX_HOME/auth.json" "$HOME/live"
    ! output=$("$cli" refresh-tokens --force "$profile" 2>&1) || fail "installed another user's tokens"
    assert_contains "$output" "reply is for another login"
    cmp "$HOME/before" "$profiles/$profile/auth.json" || fail "another user's tokens reached $profile"
    cmp "$HOME/live" "$CODEX_HOME/auth.json" || fail "another user's tokens went live"
    grep -q "rotated_rt_$profile" "$profiles/$profile"/auth.json.rotated.* || fail "the reply was not kept"
  done
)

test_refresh_sends_the_newer_chain_and_respects_a_logout() (
  setup_home_profiles
  local output stamp older newer live="$CODEX_HOME/auth.json"
  export MOCK_ROTATED_ID="$(make_jwt alpha@example.com sub_alpha 1900000000)" MOCK_POST_SWAP=":$HOME/custom/gone"
  start_home_mock
  cp "$profiles/alpha/auth.json" "$HOME/alpha.good"
  # Compared as text, the older stamp of each pair looks newer or equal.
  for stamp in 2026-06-04T12:00:00+02:00=2026-06-04T10:30:00Z 2026-06-04T10:00:00.123456100Z=2026-06-04T10:00:00.123456200Z; do
    older=${stamp%=*} newer=${stamp#*=}
    sed "s/^{/{\"last_refresh\":\"$older\",/; s/rt_alpha/rt_old/" "$HOME/alpha.good" > "$live"
    sed "s/^{/{\"last_refresh\":\"$newer\",/; s/rt_alpha/rt_new/" "$HOME/alpha.good" > "$profiles/alpha/auth.json"
    output=$("$cli" refresh-tokens --force alpha 2>&1) || fail "refresh failed: $output"
    grep -q rotated_rt_new "$profiles/alpha/auth.json" || fail "sent the older live token ($older)"
    grep -q '"rt_old"' "$live" || fail "changed the superseded live login"
    # switch must not save the older live login over the newer snapshot either.
    "$cli" switch beta >/dev/null 2>&1 || fail "switch failed"
    grep -q rotated_rt_new "$profiles/alpha/auth.json" || fail "switch saved an older login over a newer one ($older)"
  done

  # Two logins without a usable date: the replaced one is kept.
  sed "s/rt_alpha/rt_undated/" "$HOME/alpha.good" > "$live"
  cp "$HOME/alpha.good" "$profiles/alpha/auth.json"
  "$cli" switch beta >/dev/null 2>&1 || fail "switch failed"
  grep -q rt_undated "$profiles/alpha/auth.json" || fail "switch did not save the live login"
  cmp "$HOME/alpha.good" "$profiles/alpha/auth.json.replaced" || fail "dropped a login without knowing it was older"

  # A logout while the grant is in flight stays a logout.
  kill "$server_pid" && rm "$HOME/port"
  export MOCK_POST_SWAP=":$live"
  start_home_mock
  cp "$HOME/alpha.good" "$live"
  cp "$HOME/alpha.good" "$profiles/alpha/auth.json"
  output=$("$cli" refresh-tokens --force alpha 2>&1) || fail "refresh failed: $output"
  [[ ! -e "$live" ]] || fail "a refresh logged alpha in again after a logout"
  grep -q rotated_rt_alpha "$profiles/alpha/auth.json" || fail "lost the new login after a logout"
)

test_refresh_batch_isolates_broken_and_duplicate_profiles() (
  setup_home_profiles
  local output live="$CODEX_HOME/auth.json"
  export MOCK_REQUEST_LOG="$HOME/requests" MOCK_ROTATED_ID=opaque
  start_home_mock
  create_profile_fixture "$CODEX_HOME" copy1 copy@example.com acct_copy t rt
  create_profile_fixture "$CODEX_HOME" copy2 copy@example.com acct_copy t rt
  create_profile_fixture "$CODEX_HOME" empty empty@example.com acct_empty
  create_profile_fixture "$CODEX_HOME" torn torn@example.com acct_torn
  create_profile_fixture "$CODEX_HOME" zed zed@example.com acct_zed
  set_refresh_token copy2 rt_copy1
  rm "$profiles/empty/auth.json"
  printf '{"tok' > "$profiles/torn/auth.json"
  # An API key as the default login says nothing about the saved ones.
  rm -r "$profiles/alpha" "$profiles/beta" "$CODEX_HOME/accounts/current_profile"
  printf '{"OPENAI_API_KEY":"sk-test","tokens":null}' > "$live"
  cp "$live" "$HOME/live"
  ! output=$("$cli" refresh-tokens --force --all 2>&1) || fail "a batch with broken profiles reported success"
  grep -q rotated_rt_zed "$profiles/zed/auth.json" || fail "broken profiles stopped the last one: $output"
  assert_contains "$output" "'copy1' and 'copy2' hold the same login"
  assert_contains "$output" "'empty' is missing auth.json"
  assert_contains "$output" "Cannot read the login in"
  [[ "$(grep -c '^POST' "$MOCK_REQUEST_LOG")" == 1 ]] || fail "sent a shared refresh token"
  cmp "$HOME/live" "$live" || fail "changed the API key login"

  # touch, too, goes on after a profile without a login.
  export CODEX_AUTH_CODEX_BIN="$HOME/mock-codex"
  printf '%s\n' '#!/bin/bash' 'exit 0' > "$CODEX_AUTH_CODEX_BIN" && chmod +x "$CODEX_AUTH_CODEX_BIN"
  ! output=$("$cli" touch --all 2>&1) || fail "touch hid a broken profile"
  assert_contains "$output" "Touched 'zed'"
)

test_refresh_reports_where_an_unsaved_login_is() (
  setup_home_profiles
  local output
  export MOCK_ROTATED_ID="$(make_jwt alpha@example.com sub_alpha 1900000000)" REAL_PYTHON=$(command -v python3)
  export UNWRITABLE="$profiles/alpha/auth.json"
  start_home_mock
  # Installing the new tokens in the snapshot fails.
  cat > "$HOME/python3" <<'SCRIPT'
#!/bin/bash
if [[ ${11:-} != "$CODEX_AUTH_TOKEN_URL" ]]; then exec "$REAL_PYTHON" "$@"; fi
{ cat <<'PY'
import os
real_replace = os.replace
def replace(source, target):
    if str(target) == os.environ['UNWRITABLE']:
        raise OSError('read-only')
    real_replace(source, target)
os.replace = replace
PY
cat; } | "$REAL_PYTHON" "$@"
SCRIPT
  chmod +x "$HOME/python3"
  ! output=$(PATH="$HOME:$PATH" "$cli" refresh-tokens --force alpha 2>&1) || fail "reported a login that was not saved as healthy"
  assert_contains "$output" "could not be saved to the profile"
  grep -q rotated_rt_alpha "$CODEX_HOME/auth.json" || fail "the live login missed the new tokens"
  grep -q rotated_rt_alpha "$profiles/alpha"/auth.json.rotated.* || fail "the message names a file without the tokens"
  grep -q lastRefreshError "$profiles/alpha/usage.json" || fail "the failure was not recorded"
)

test_refresh_failure_stays_until_the_login_is_renewed() (
  setup_home_profiles
  make_login_stub
  local output usage="$profiles/beta/usage.json"
  export MOCK_ROTATED_ID="$beta_id"
  start_home_mock
  set_refresh_token beta rt_429
  ! "$cli" refresh-tokens --force beta >/dev/null 2>&1 || fail "a refused refresh reported success"
  grep -q lastRefreshError "$usage" || fail "the failure was not recorded"
  CODEX_AUTH_NOW=1780000000 "$cli" refresh-tokens beta >/dev/null 2>&1 || fail "a fresh access token was not skipped"
  grep -q lastRefreshError "$usage" || fail "a skipped refresh cleared the failure"
  sed 's/rt_429/rt_renewed/' "$profiles/beta/auth.json" > "$HOME/incoming"
  "$cli" add beta >/dev/null 2>&1 || fail "add failed"
  ! grep -q lastRefreshError "$usage" || fail "a new login left the old failure"
)

test_refresh_leaves_an_expiring_login_to_a_running_codex() (
  # Only Linux shows which home a process uses.
  [[ -d /proc/self ]] || exit 0
  setup_home_profiles
  local output pid
  export MOCK_ROTATED_ID="$(make_jwt alpha@example.com sub_alpha 1900000000)" MOCK_REQUEST_LOG="$HOME/requests"
  start_home_mock
  : > "$MOCK_REQUEST_LOG"
  cp "$(command -v python3)" "$HOME/codex"
  "$HOME/codex" -I -S -c 'import time; time.sleep(30)' &
  pid=$!
  trap 'kill "$pid" "$server_pid" 2>/dev/null || true' EXIT
  sleep 0.3
  # Five minutes before the access token ends, Codex refreshes by itself.
  output=$(CODEX_AUTH_NOW=1899999700 "$cli" refresh-tokens alpha 2>&1) || fail "refresh failed: $output"
  assert_contains "$output" "in use by a running Codex"
  [[ ! -s "$MOCK_REQUEST_LOG" ]] || fail "sent a token that a running Codex may be sending"
  # Codex cannot refresh a saved profile, and well before the end it does not.
  CODEX_AUTH_NOW=1899999700 "$cli" refresh-tokens beta >/dev/null 2>&1 || true
  [[ "$(grep -c '^POST' "$MOCK_REQUEST_LOG")" == 1 ]] || fail "a running Codex blocked another profile"
  CODEX_AUTH_NOW=1899900000 "$cli" refresh-tokens alpha >/dev/null 2>&1 || fail "refresh failed"
  grep -q rotated_rt_alpha "$profiles/alpha/auth.json" || fail "a running Codex blocked an early refresh"
)

test_login_without_a_user_is_not_taken_for_a_known_one() (
  setup_home_profiles
  # Same workspace, but nothing says who it is.
  printf '{"tokens":{"account_id":"acct_alpha","access_token":"opaque","refresh_token":"rt_unknown"}}' > "$CODEX_HOME/auth.json"
  cp "$profiles/alpha/auth.json" "$HOME/before"
  "$cli" switch beta >/dev/null 2>&1 || fail "switch failed"
  cmp "$HOME/before" "$profiles/alpha/auth.json" || fail "saved an unknown login as alpha"
)

test_reset_uses_the_login_it_checked() (
  setup_home_profiles
  local output
  export MOCK_REQUEST_LOG="$HOME/requests" MOCK_GET_SWAP="$HOME/swap:$profiles/beta/auth.json"
  # While the limits are read, the profile gets another user's login.
  sed 's/acct_beta/acct_other/' "$profiles/beta/auth.json" > "$HOME/swap"
  start_home_mock
  export CODEX_AUTH_USAGE_URL="${CODEX_AUTH_USAGE_URL}-unused" CODEX_AUTH_RESET_CREDITS_URL="${CODEX_AUTH_USAGE_URL%/*}/reset-credits"
  ! output=$("$cli" reset beta --yes 2>&1) || fail "reset spent a credit of another login"
  [[ ! -e "$HOME/swap" ]] || fail "the test did not swap the login"
  assert_not_contains "$(cat "$MOCK_REQUEST_LOG")" "POST"
)

test_errors_never_repeat_a_token() (
  setup_home_profiles
  local output token
  # The mock's 401 text quotes the bearer token, as a real server might.
  token=$(python3 -I -S -c 'import json, sys; print(json.load(open(sys.argv[1]))["tokens"]["access_token"])' "$profiles/beta/auth.json")
  start_home_mock "$token"
  output=$("$cli" refresh beta 2>&1) || true
  assert_contains "$output" "access token expired"
  assert_not_contains "$output" "$token"
  assert_not_contains "$(cat "$profiles/beta/usage.json")" "$token"
  # A header Python refuses to send is quoted in the exception.
  python3 -I -S - "$profiles/beta/auth.json" <<'PY'
import json, sys
auth = json.load(open(sys.argv[1]))
auth['tokens']['access_token'] = 'secret-part\nsecond-line'
json.dump(auth, open(sys.argv[1], 'w'))
PY
  output=$("$cli" refresh beta 2>&1) || true
  assert_not_contains "$output" "secret-part"
  assert_not_contains "$(cat "$profiles/beta/usage.json")" "secret-part"
  assert_contains "$output" "unreadable reply"

  # reset: a reply code that is no plain word is not shown.
  kill "$server_pid" && rm "$HOME/port"
  export MOCK_CONSUME_CODE="rt_SECRET 1"
  start_home_mock
  export CODEX_AUTH_USAGE_URL="${CODEX_AUTH_USAGE_URL}-unused" CODEX_AUTH_RESET_CREDITS_URL="${CODEX_AUTH_USAGE_URL%/*}/reset-credits"
  ! output=$("$cli" reset alpha --yes 2>&1) || fail "reset accepted an unknown reply"
  assert_contains "$output" "Unexpected reset outcome"
  assert_not_contains "$output" "SECRET"
)

test_odd_usage_values_do_not_break_the_table() (
  setup_home_profiles
  local output bad
  for bad in '"derived":[1]' '"derived":{"five_hour_remaining_percent":"many","primary_window_seconds":"5h","five_hour_reset_after_seconds":"soon","five_hour_reset_at":1e300}' \
    '"derived":{"primary_window_seconds":18000,"five_hour_reset_after_seconds":"20000"}' '"session":"x","credits":[],"rate_limit":{"primary_window":7}' \
    '"rate_limit_reset_credits":{"available_count":"2","applicable_available_count":"1"},"reset_credits":{"expires_at":[1,"2026-12-01"]}' \
    '"lastRefreshError":"text","fetchedAt":"0001-01-01T00:00:00+14:00","plan_type":{}'; do
    printf '{%s}' "$bad" > "$profiles/beta/usage.json"
    output=$(COLUMNS=250 "$cli" list 2>&1) || fail "list failed on $bad: $output"
    assert_contains "$output" "alpha@example.com"
    assert_contains "$output" "beta@example.com"
    assert_not_contains "$output" "Traceback"
  done
  # The same in a live reply: the other window is still stored.
  for bad in 1e999 '"many"' '[1]'; do
    export MOCK_USED_PERCENT="$bad"
    start_home_mock
    output=$("$cli" refresh beta 2>&1) || fail "one odd value cost the whole reply ($bad): $output"
    assert_contains "$output" "61%"
    ! grep -Eq 'Infinity|NaN' "$profiles/beta/usage.json" || fail "stored a value that is no JSON"
    kill "$server_pid" && rm "$HOME/port"
  done
)

assert_cached_totals() {
  python3 -I -S - "$HOME/stats.json" "$@" <<'PY' || fail "wrong cached token counts"
import json, sys
entries = json.load(open(sys.argv[1]))['entries']
assert [e['total_tokens'] for v in entries.values() for e in v['events']] == list(map(int, sys.argv[2:]))
PY
}

test_stats_skip_malformed_records_and_failed_reads() (
  setup_home_profiles
  local output day="$CODEX_HOME/sessions/2026/06/01" good
  mkdir -p "$day"
  export CODEX_AUTH_NOW=2026-06-01T12:00:00Z CODEX_AUTH_PRICING_URL=http://127.0.0.1:9/pricing CODEX_AUTH_SESSION_STATS_CACHE_PATH="$HOME/stats.json"
  good='{"type":"event_msg","timestamp":"2026-06-01T10:00:00Z","payload":{"type":"token_count","info":{"last_token_usage":{"input_tokens":1000,"output_tokens":234,"total_tokens":1234}}}}'
  {
    printf '%s\n' '[]' '7' '{"type":"turn_context","payload":{"model":5}}'
    sed 's/2026-06-01T10:00:00Z/yesterday/' <<< "$good"
    sed 's/2026-06-01T10:00:00Z/0001-01-01T00:00:00Z/' <<< "$good"
    sed 's/"input_tokens":1000/"input_tokens":"lots"/' <<< "$good"
    sed 's/"last_token_usage":{.*}}}}/"last_token_usage":[1]}}}/' <<< "$good"
    printf '%s\n' "$good"
  } > "$day/rollout-a.jsonl"
  # West of UTC, the first instant of year 1 has no local date.
  output=$(TZ=America/New_York "$cli" stats 2>&1) || fail "one malformed record stopped the statistics: $output"
  grep -Eq '1[.,]?2' <<< "$output" || fail "the good record is missing: $output"
  assert_cached_totals 1234
  # A file that cannot be read now is not remembered as empty.
  mkdir "$day/rollout-b.jsonl" "$day/rollout-b2.jsonl"
  output=$("$cli" stats --utc 2>&1 >/dev/null) || fail "an unreadable session stopped the statistics"
  [[ "$output" == "Warning: skipped 2 unreadable session files; statistics may be incomplete." ]] || fail "missing or noisy session read warning"
  ! grep -q rollout-b "$HOME/stats.json" || fail "cached a failed read as an empty session"
)

test_limit_headers_say_what_is_left() (
  setup_home_profiles
  local output five='"five_hour_remaining_percent":97,"primary_window_seconds"' week='"weekly_remaining_percent":61,"secondary_window_seconds"'
  headers() { "$cli" list 2>/dev/null | grep PROFILE | tr -s ' '; }
  printf '{"derived":{%s:18000,%s:604800}}' "$five" "$week" | tee "$profiles/alpha/usage.json" > "$profiles/beta/usage.json"
  assert_contains "$(headers)" "| 5h LEFT RESET | WEEK LEFT RESET |"
  # A plan with one weekly window reports it in the first column.
  printf '{"derived":{%s:604800}}' "$five" | tee "$profiles/alpha/usage.json" > "$profiles/beta/usage.json"
  assert_contains "$(headers)" "| WEEK LEFT RESET | LEFT RESET |"
  # Different windows in one column: the cells name them.
  printf '{"derived":{%s:18000,%s:604800}}' "$five" "$week" > "$profiles/beta/usage.json"
  assert_contains "$(headers)" "| LEFT RESET | WEEK LEFT RESET |"
  output=$("$cli" list 2>/dev/null)
  assert_contains "$output" "weekly 97%"
  assert_contains "$output" "5h 97%"
  assert_not_contains "$output" "LIMIT"
  ! grep -n 'LIMIT 2' "$cli" || fail "a header still says LIMIT"
)

test_logins_are_not_sent_to_another_server() (
  setup_home_profiles
  local output
  export MOCK_LOG="$HOME/requests"
  # "first" redirects /stay to itself and everything else to "second".
  python3 -I -S -u - "$HOME/port" <<'PY' >/dev/null 2>&1 &
import http.server
import json
import os
import socketserver
import sys
import threading

class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.rfile.read(int(self.headers.get('Content-Length') or 0))
        name = 'first' if self.server is first else 'second'
        with open(os.environ['MOCK_LOG'], 'a') as log:
            print(name, self.path, self.headers.get('Authorization'), self.headers.get('ChatGPT-Account-Id'), file=log)
        if name == 'first' and self.path != '/here' and self.path != '/reset-credits':
            port = (first if self.path == '/stay' else second).server_address[1]
            self.send_response(302)
            self.send_header('Location', f'http://127.0.0.1:{port}/here')
            self.end_headers()
            return
        body = json.dumps({
            'plan_type': 'plus', 'code': 'reset',
            'rate_limit_reset_credits': {'available_count': 1, 'applicable_available_count': 1},
            'credits': [{'id': 'c', 'status': 'available', 'expires_at': '2026-12-12T20:44:07Z'}],
            'rate_limit': {'primary_window': {'used_percent': 16}, 'secondary_window': {'used_percent': 39}},
        }).encode()
        self.send_response(200)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    do_POST = do_GET

# Not HTTPServer: it looks up its own name at start, which can take seconds on macOS.
first, second = (socketserver.TCPServer(('127.0.0.1', 0), Handler) for _ in range(2))
threading.Thread(target=second.serve_forever, daemon=True).start()
with open(sys.argv[1] + '.tmp', 'w') as fh:
    fh.write(str(first.server_address[1]))
os.replace(sys.argv[1] + '.tmp', sys.argv[1])
first.serve_forever()
PY
  server_pid=$!
  trap 'kill "$server_pid" 2>/dev/null || true' EXIT
  wait_for_file "$HOME/port" || fail "mock server did not start"
  local base="http://127.0.0.1:$(cat "$HOME/port")"
  # Usage, then the credit list, then the redeem request.
  ! CODEX_AUTH_USAGE_URL="$base/away" "$cli" refresh beta >/dev/null 2>&1 || fail "usage followed a redirect to another server"
  CODEX_AUTH_USAGE_URL="$base/stay" CODEX_AUTH_RESET_CREDITS_URL="$base/away" "$cli" refresh beta >/dev/null 2>&1 || fail "a redirect on the same server failed"
  ! output=$(CODEX_AUTH_USAGE_URL="$base/stay" CODEX_AUTH_RESET_CREDITS_URL="$base/reset-credits" "$cli" reset beta --yes 2>&1) || fail "reset followed a redirect to another server: $output"
  grep -q '^first /reset-credits/consume' "$MOCK_LOG" || fail "the test never reached the redeem request: $output"
  ! grep '^second' "$MOCK_LOG" || fail "sent a login to another server"
)

test_pasted_callback_stays_private() {
  local home_dir stub_dir output port name real
  home_dir=$(mktemp -d)
  stub_dir=$(mktemp -d)
  write_paste_login_stub "$stub_dir"
  # Other users can read the arguments of every process.
  for name in python3 curl; do
    real=$(command -v "$name")
    printf '#!/bin/bash\nprintf "%%s\\n" "$*" >> "%s"\nexec "%s" "$@"\n' "$stub_dir/arguments" "$real" > "$stub_dir/$name"
    chmod +x "$stub_dir/$name"
  done
  port=$(free_port)
  output=$(printf '%s\n' "http://localhost:$port/auth/callback?code=c0de&state=st4te&x=\"y" "http://localhost:$port/auth/callback?code=c0de&state=st4te" \
    | PATH="$stub_dir:$PATH" CODEX_HOME="$home_dir" CODEX_STUB_PORT="$port" NO_COLOR=1 \
    http_proxy=http://127.0.0.1:9 all_proxy=http://127.0.0.1:9 \
    CODEX_AUTH_USAGE_URL="http://127.0.0.1:9/unreachable" \
    bash "$ROOT_DIR/bin/codex-auth" add pasteprof --paste-callback 2>&1) || fail "the callback went to the proxy: $output"
  assert_contains "$output" "not a localhost /auth/callback URL"
  assert_not_contains "$(cat "$stub_dir/arguments")" "c0de"
  assert_contains "$output" "Saved profile 'pasteprof'"
}

test_completion_never_runs_names() (
  setup_home_profiles
  local words
  mkdir "$profiles/notes"
  touch "$profiles/notes/todo"
  mkdir "$profiles/\$(touch pwned)" "$profiles/\`touch pwned\`" "$profiles/two words"
  mkdir "$HOME/stub"
  printf '%s\n' '#!/bin/bash' "echo '# BEGIN codex-auth touch \$(touch pwned)'" "echo '# BEGIN codex-auth touch daily-0830-all'" > "$HOME/stub/crontab"
  chmod +x "$HOME/stub/crontab"
  cd "$HOME"
  for words in "switch " "remove " "touch " "cron run " "cron delete "; do
    PATH="$HOME/stub:$PATH" /bin/bash -c 'source "$1"; COMP_WORDS=(codex-auth $2 ""); COMP_CWORD=$((${#COMP_WORDS[@]} - 1)); _codex_auth_completion; printf "%s\n" "${COMPREPLY[@]}"' \
      _ "$ROOT_DIR/completions/codex-auth.bash" "$words" > "$HOME/offered"
    [[ ! -e pwned ]] || fail "completing '$words' ran a command"
    ! grep -qx notes "$HOME/offered" || fail "completing '$words' offered notes"
    ! grep -Ev '^[A-Za-z0-9._-]+$' "$HOME/offered" || fail "completing '$words' offered text the shell would run"
    grep -Eq '^(alpha|daily-0830-all)$' "$HOME/offered" || fail "completing '$words' lost the real names"
  done
)

test_cron_schedule_is_not_a_command() (
  setup_cron_fixture
  local schedule output
  echo '# mine' > "$HOME/crontab"
  cp "$HOME/crontab" "$HOME/crontab.before"
  for schedule in '@reboot touch pwned ; true' 'PATH=/tmp * * * *' '# * * * *' '0 0 * * %'; do
    ! output=$(/bin/bash "$cli" cron add --schedule "$schedule" --yes 2>&1) || fail "accepted '$schedule' as a schedule"
    assert_contains "$output" "Invalid custom cron expression"
    cmp "$HOME/crontab.before" "$HOME/crontab" || fail "wrote '$schedule' to the crontab"
  done
  for schedule in '*/15 0-6,22 1 JAN-mar mon' '0~59 4 * * 1-5/2'; do
    /bin/bash "$cli" cron add --schedule "$schedule" --yes >/dev/null 2>&1 || fail "refused the schedule '$schedule'"
    grep -Fq "$schedule " "$HOME/crontab" || fail "lost the schedule '$schedule'"
  done
)

test_reset_handles_non_object_replies() (
  setup_home_profiles
  local output
  export MOCK_CONSUME_LOG="$HOME/consumed" MOCK_CONSUME_REPLY='[]'
  start_home_mock
  export CODEX_AUTH_USAGE_URL="${CODEX_AUTH_USAGE_URL}-unused" CODEX_AUTH_RESET_CREDITS_URL="${CODEX_AUTH_USAGE_URL%/*}/reset-credits"
  ! output=$("$cli" reset alpha --yes 2>&1) || fail "reset accepted a non-object reply"
  [[ $(wc -l < "$MOCK_CONSUME_LOG") -eq 1 ]] || fail "expected exactly one consume call"
  assert_contains "$output" "outcome unknown"
  assert_contains "$output" "codex-auth refresh alpha"
  assert_not_contains "$output" "Traceback"
)

test_reset_counts_only_real_credits() (
  setup_home_profiles
  local output counts
  export CODEX_AUTH_RESET_POLL_TRIES=0 MOCK_CONSUME_LOG="$HOME/consumed"
  for counts in '"2","applicable_available_count":"0"' '"0","applicable_available_count":"1"' '2,"applicable_available_count":-1' \
    '2,"applicable_available_count":"many"' '2,"applicable_available_count":[0]' '2,"applicable_available_count":true' '2'; do
    export MOCK_CREDITS="{\"available_count\":$counts}"
    start_home_mock
    ! output=$(CODEX_AUTH_USAGE_URL="${CODEX_AUTH_USAGE_URL}-unused" CODEX_AUTH_RESET_CREDITS_URL="${CODEX_AUTH_USAGE_URL%/*}/reset-credits" "$cli" reset beta --yes 2>&1) \
      || fail "redeemed a credit with counts $counts"
    [[ ! -e "$HOME/consumed" ]] || fail "sent a redeem request with counts $counts"
    assert_contains "$output" "reset credit"
    kill "$server_pid" && rm "$HOME/port"
  done
  # A usable credit sent as text still works.
  export MOCK_CREDITS='{"available_count":"2","applicable_available_count":"1"}'
  start_home_mock
  output=$(CODEX_AUTH_USAGE_URL="${CODEX_AUTH_USAGE_URL}-unused" CODEX_AUTH_RESET_CREDITS_URL="${CODEX_AUTH_USAGE_URL%/*}/reset-credits" "$cli" reset beta --yes 2>&1) \
    || fail "refused a usable credit: $output"
  [[ -s "$HOME/consumed" ]] || fail "did not redeem a usable credit"
)

test_touch_all_stops_at_a_login_made_meanwhile() (
  setup_home_profiles
  local output
  create_profile_fixture "$CODEX_HOME" gamma gamma@example.com acct_gamma
  export CODEX_AUTH_CODEX_BIN="$HOME/mock-codex"
  # Someone signs in while codex runs for the first profile only.
  printf '%s\n' '#!/bin/bash' 'echo run >> "$HOME/runs"' '[[ ! -e "$HOME/incoming" ]] || mv "$HOME/incoming" "$CODEX_HOME/auth.json"' > "$CODEX_AUTH_CODEX_BIN"
  chmod +x "$CODEX_AUTH_CODEX_BIN"
  printf '{"tokens":{"account_id":"acct_new","access_token":"n","refresh_token":"rt_new"}}' | tee "$HOME/new" > "$HOME/incoming"
  ! output=$("$cli" touch --all 2>&1) || fail "touch --all hid the conflict"
  cmp "$HOME/new" "$CODEX_HOME/auth.json" || fail "touch --all erased a login made meanwhile"
  assert_contains "$output" "a login that no profile has"
  [[ $(wc -l < "$HOME/runs") -eq 1 ]] || fail "touch --all went on after the conflict"
)

test_add_saves_the_displaced_login() (
  setup_home_profiles
  make_login_stub
  cp "$profiles/beta/auth.json" "$HOME/incoming"
  sed 's/rt_alpha/rt_raced/' "$CODEX_HOME/auth.json" > "$HOME/raced"
  printf '%s\n' '#!/bin/bash' 'if [[ ${!#} == "$CODEX_HOME/auth.json.pre-add" ]]; then /bin/mv "$HOME/raced" "$CODEX_HOME/auth.json"; fi' \
    'exec /bin/mv "$@"' > "$HOME/mv"
  chmod +x "$HOME/mv"
  PATH="$HOME:$PATH" "$cli" add beta >/dev/null 2>&1 || fail "add failed"
  [[ ! -e "$HOME/raced" ]] || fail "missed the stash move"
  grep -q rt_raced "$profiles/alpha/auth.json" || fail "add lost the renewal at the stash move"
)

test_switch_checks_the_displaced_login() (
  setup_home_profiles
  local output
  sed 's/rt_alpha/rt_late/' "$CODEX_HOME/auth.json" > "$HOME/raced"
  cat > "$HOME/mv" <<'SCRIPT'
#!/bin/bash
if [[ -f "$HOME/raced" && ( $1 == "$CODEX_HOME/auth.json" || ${!#} == "$CODEX_HOME/auth.json" ) ]]; then
  /bin/mv "$HOME/raced" "$CODEX_HOME/auth.json"
fi
exec /bin/mv "$@"
SCRIPT
  chmod +x "$HOME/mv"
  ! output=$(PATH="$HOME:$PATH" "$cli" switch beta 2>&1) || fail "switch overwrote the last-moment renewal"
  [[ ! -e "$HOME/raced" ]] || fail "missed the final move"
  assert_contains "$output" "again"
  grep -q rt_late "$CODEX_HOME/auth.json" || fail "lost the displaced login"
  cmp -s "$profiles/beta/auth.json" "$CODEX_HOME/auth.json" && fail "replaced the live login"
  [[ $(cat "$CODEX_HOME/accounts/current_profile") == alpha ]] || fail "changed marker"
)

test_switch_rebuilds_damaged_snapshot() (
  setup_home_profiles
  local damage auth="$profiles/alpha/auth.json"
  cp "$CODEX_HOME/auth.json" "$HOME/live"
  for damage in missing torn; do
    if [[ $damage == missing ]]; then rm "$auth"; else printf '{"tok' > "$auth"; fi
    "$cli" switch beta >/dev/null 2>&1 || fail "switch failed with $damage snapshot"
    cmp -s "$HOME/live" "$auth" || fail "switch did not rebuild $damage snapshot from live login"
    "$cli" switch alpha >/dev/null 2>&1 || fail "could not switch back after $damage snapshot"
    cmp -s "$HOME/live" "$CODEX_HOME/auth.json" || fail "restored a different login"
  done
)

test_failed_meta_repair_stops_switch() (
  setup_home_profiles
  local output
  sed 's/rt_alpha/rt_renewed/' "$profiles/alpha/auth.json" > "$CODEX_HOME/auth.json"
  rm "$profiles/alpha/meta.json"
  printf '%s\n' '#!/bin/bash' '[[ $1 != */alpha/meta.json.tmp.* ]] || exit 1' 'exec /usr/bin/mktemp "$@"' > "$HOME/mktemp"
  chmod +x "$HOME/mktemp"
  ! output=$(PATH="$HOME:$PATH" "$cli" switch beta 2>&1) || fail "switch continued after metadata repair failed"
  assert_contains "$output" "meta.json"
  grep -q rt_renewed "$CODEX_HOME/auth.json" || fail "failed repair displaced the renewal"
  [[ $(cat "$CODEX_HOME/accounts/current_profile") == alpha ]] || fail "changed marker"
)

test_save_refuses_another_account() (
  setup_home_profiles
  local output
  cp "$CODEX_HOME/auth.json" "$HOME/live"
  cp -R "$profiles/beta" "$HOME/work"
  "$cli" remove alpha >/dev/null 2>&1 || fail "remove failed"
  ! output=$("$cli" save beta 2>&1) || fail "save replaced an unrelated profile"
  assert_contains "$output" "different account"
  diff -r "$HOME/work" "$profiles/beta" || fail "save changed beta"
  cmp "$HOME/live" "$CODEX_HOME/auth.json" || fail "save changed the live login"
)

test_failed_marker_does_not_block_add() (
  setup_home_profiles
  make_login_stub
  local marker="$CODEX_HOME/accounts/current_profile"
  sed 's/rt_beta/rt_new/' "$profiles/beta/auth.json" > "$HOME/incoming"
  rm "$marker" && mkdir "$marker"
  ! "$cli" add beta >/dev/null 2>&1 || fail "ignored marker failure"
  cmp "$HOME/incoming" "$profiles/beta/auth.json" || fail "marker failure lost beta"
  rmdir "$marker"
  cp "$profiles/alpha/auth.json" "$HOME/incoming"
  "$cli" add alpha >/dev/null 2>&1 || fail "marker failure blocked next add"
)

test_cron_repairs_snapshot_meta() (
  setup_home_profiles
  local damage meta="$profiles/alpha/meta.json"
  export MOCK_ROTATED_ID="$(make_jwt alpha@example.com sub_alpha 1900000000)" CODEX_AUTH_NOW=1900000001
  start_home_mock
  for damage in missing empty torn; do
    case $damage in
      missing) rm "$meta" ;;
      empty) : > "$meta" ;;
      torn) printf '{"profileName":' > "$meta" ;;
    esac
    "$cli" cron run scheduled alpha >/dev/null 2>&1 || fail "scheduled refresh failed with $damage meta.json"
    grep -q acct_alpha "$meta" || fail "did not repair $damage meta.json"
  done
  grep -q rotated_rotated_rotated_rt_alpha "$profiles/alpha/auth.json" || fail "did not renew three times"
  cmp "$profiles/alpha/auth.json" "$CODEX_HOME/auth.json" || fail "scheduled renewal diverged"
)

test_refresh_finishes_linked_home_move() (
  setup_home_profiles
  export MOCK_ROTATED_ID="$beta_id" CODEX_AUTH_NOW=1900000001
  start_home_mock
  mkdir -p "$homes/beta"
  ln -s "$homes/beta/auth.json" "$profiles/beta/auth.json.homing"
  ln "$profiles/beta/auth.json" "$homes/beta/auth.json"
  "$cli" cron run interrupted beta >/dev/null 2>&1 || fail "scheduled renewal failed"
  "$cli" home beta >/dev/null 2>&1 || fail "scheduled renewal stranded the linked home"
  [[ -L "$profiles/beta/auth.json" ]] || fail "snapshot is not a home link"
  grep -q rotated_rt_beta "$homes/beta/auth.json" || fail "home missed the renewal"
)

test_switch_ignores_torn_usage_cache() (
  setup_home_profiles
  local cache="$profiles/alpha/usage.json"
  rm -r "$profiles/beta"
  printf '{"derived":' > "$cache"
  printf '%s\n' '#!/bin/bash' 'sed -n 2p' > "$HOME/fzf" && chmod +x "$HOME/fzf"
  CODEX_AUTH_FORCE_FZF=1 PATH="$HOME:$PATH" "$cli" switch >/dev/null 2>&1 || fail "torn usage cache hid the only profile"
  ln "$cache" "$HOME/previous"
  start_home_mock
  "$cli" refresh alpha >/dev/null 2>&1 || fail "usage refresh failed"
  [[ ! "$cache" -ef "$HOME/previous" ]] || fail "usage refresh truncated the old file"
  grep -q fetchedAt "$cache" || fail "usage refresh did not publish"
)

test_home_preview_never_repairs_other_profiles() (
  setup_home_profiles
  rm "$profiles/alpha/meta.json"
  cp -R "$profiles" "$HOME/before"
  "$cli" home beta --dry-run >/dev/null || fail "preview failed"
  diff -r "$HOME/before" "$profiles" >/dev/null || fail "preview changed other profiles"
  sed 's/rt_beta/rt_dup/' "$profiles/beta/auth.json" > "$profiles/alpha/auth.json"
  ! "$cli" home beta --dry-run >/dev/null 2>&1 || fail "preview missed a duplicate without metadata"
  [[ ! -e "$profiles/alpha/meta.json" ]] || fail "preview wrote metadata"
)

test_switch_interrupt_after_displacement() (
  setup_home_profiles
  sed 's/rt_alpha/rt_interrupted/' "$CODEX_HOME/auth.json" > "$HOME/raced"
  cat > "$HOME/mv" <<'SCRIPT'
#!/bin/bash
if [[ $1 == "$CODEX_HOME/auth.json" ]]; then
  /bin/mv "$HOME/raced" "$1" && /bin/mv "$@" && kill -TERM "$PPID"
else
  exec /bin/mv "$@"
fi
SCRIPT
  chmod +x "$HOME/mv"
  ! PATH="$HOME:$PATH" "$cli" switch beta >/dev/null 2>&1 || fail "ignored renewal"
  grep -qs rt_interrupted "$CODEX_HOME/auth.json" || fail "interrupted switch stranded the displaced login"
)

test_save_keeps_the_refresh_token() (
  setup_home_profiles
  local output snap="$profiles/alpha/auth.json" live="$CODEX_HOME/auth.json"
  cp "$snap" "$HOME/before"
  sed 's/,"refresh_token":"rt_alpha"//' "$snap" > "$live"
  ! output=$("$cli" save alpha 2>&1) || fail "save replaced a complete login without a refresh token"
  assert_contains "$output" "refresh token"
  cmp -s "$HOME/before" "$snap" || fail "save changed the complete login"

  sed 's/token_alpha/token_old/' "$live" > "$snap"
  "$cli" save alpha >/dev/null 2>&1 || fail "save refused to update an incomplete login"
  cmp -s "$live" "$snap" || fail "save did not update the incomplete login"
)

test_save_keeps_the_newer_login() (
  setup_home_profiles
  local output live="$CODEX_HOME/auth.json" snap="$profiles/alpha/auth.json"
  stamp() { python3 -I -S -c 'import json,sys
a=json.load(open(sys.argv[1])); a["last_refresh"]=sys.argv[2]; a["tokens"]["refresh_token"]=sys.argv[3]; json.dump(a,open(sys.argv[1],"w"))' "$@"; }
  stamp "$live" 2026-06-01T00:00:00Z rt_spent
  stamp "$snap" 2026-06-02T00:00:00Z rt_newest
  ! output=$("$cli" save alpha 2>&1) || fail "save replaced a newer login with a spent one"
  assert_contains "$output" "codex-auth switch alpha"
  grep -q rt_newest "$snap" || fail "save lost the newest tokens"
  # Newer live tokens are saved as before.
  stamp "$live" 2026-06-03T00:00:00Z rt_renewed
  "$cli" save alpha >/dev/null 2>&1 || fail "save refused newer tokens"
  grep -q rt_renewed "$snap" || fail "save did not store newer tokens"
  # No date to compare: the replaced login is kept beside it.
  stamp "$live" unknown rt_undated
  "$cli" save alpha >/dev/null 2>&1 || fail "save refused undated tokens"
  grep -q rt_renewed "$snap.replaced" || fail "save dropped a login it could not compare"
)

test_switch_never_saves_a_login_without_tokens() (
  setup_home_profiles
  cp "$profiles/alpha/auth.json" "$HOME/before"
  python3 -I -S - "$CODEX_HOME/auth.json" <<'PY'
import json, sys
auth = json.load(open(sys.argv[1]))
del auth['tokens']['access_token'], auth['tokens']['refresh_token']
json.dump(auth, open(sys.argv[1], 'w'))
PY
  "$cli" switch beta >/dev/null 2>&1 || fail "switch failed"
  cmp "$HOME/before" "$profiles/alpha/auth.json" || fail "switch saved a login without tokens over alpha"
)

test_missing_meta_does_not_lose_renewed_tokens() (
  setup_home_profiles
  local meta
  make_login_stub
  for meta in missing '' '{"profileN' '[]'; do
    cp "$profiles/alpha/auth.json" "$CODEX_HOME/auth.json"
    printf 'alpha\n' > "$CODEX_HOME/accounts/current_profile"
    sed -i.bak "s/\"refresh_token\": *\"[^\"]*\"/\"refresh_token\":\"rt_live_${#meta}\"/" "$CODEX_HOME/auth.json"
    if [[ "$meta" == missing ]]; then rm "$profiles/alpha/meta.json"; else printf '%s' "$meta" > "$profiles/alpha/meta.json"; fi
    "$cli" switch beta >/dev/null 2>&1 || fail "switch failed"
    grep -q "rt_live_${#meta}" "$profiles/alpha/auth.json" || fail "switch lost renewed tokens (meta.json: '$meta')"
    grep -q acct_alpha "$profiles/alpha/meta.json" || fail "meta.json was not rebuilt ('$meta')"
  done
)

test_meta_of_another_account_does_not_lose_renewed_tokens() (
  setup_home_profiles
  local bad
  create_profile_fixture "$CODEX_HOME" gamma gamma@example.com acct_gamma
  cp "$profiles/alpha/meta.json" "$HOME/meta.good"
  # A save cut off between its two files, or a copy by hand.
  for bad in "$(cat "$profiles/beta/meta.json")" '{}'; do
    printf '%s' "$bad" > "$profiles/alpha/meta.json"
    cp "$profiles/alpha/auth.json" "$CODEX_HOME/auth.json"
    printf 'alpha\n' > "$CODEX_HOME/accounts/current_profile"
    set_refresh_token alpha "rt_old_${#bad}"
    sed "s/rt_old_${#bad}/rt_live_${#bad}/" "$profiles/alpha/auth.json" > "$CODEX_HOME/auth.json"
    "$cli" switch gamma >/dev/null 2>&1 || fail "switch failed"
    grep -q "rt_live_${#bad}" "$profiles/alpha/auth.json" || fail "switch lost renewed tokens (meta.json: $bad)"
    grep -q acct_alpha "$profiles/alpha/meta.json" || fail "alpha still has another meta.json: $bad"
    grep -q acct_beta "$profiles/beta/meta.json" || fail "beta lost its meta.json"
  done
  # A damaged login says nothing about its account: the good record stays.
  cp "$HOME/meta.good" "$profiles/alpha/meta.json"
  printf '{"tokens":{"account_id":"acct_loose","access_token":"l","refresh_token":"rt_loose"}}' > "$CODEX_HOME/auth.json"
  for bad in '{}' '{"tok' '{"tokens":{"account_id":"acct_beta"}}'; do
    printf '%s' "$bad" > "$profiles/alpha/auth.json"
    "$cli" list >/dev/null 2>&1 || true
    cmp "$HOME/meta.good" "$profiles/alpha/meta.json" || fail "a damaged login replaced a good meta.json: $bad"
  done
)

test_switch_keeps_tokens_renewed_during_it() (
  setup_home_profiles
  local output
  # Codex renews the live login after switch saved it and before it is replaced.
  mkdir "$HOME/race"
  sed 's/rt_alpha/rt_raced/' "$CODEX_HOME/auth.json" > "$HOME/raced"
  printf '%s\n' '#!/bin/bash' 'case "$*" in "$CODEX_HOME/auth.json.tmp."*) [[ ! -e "$HOME/raced" ]] || mv "$HOME/raced" "$CODEX_HOME/auth.json" ;; esac' \
    "exec $(command -v mktemp) \"\$@\"" > "$HOME/race/mktemp"
  chmod +x "$HOME/race/mktemp"
  ! output=$(PATH="$HOME/race:$PATH" "$cli" switch beta 2>&1) || fail "switch overwrote tokens renewed during it"
  [[ ! -e "$HOME/raced" ]] || fail "the test did not reach the race window"
  assert_contains "$output" "again"
  grep -q rt_raced "$CODEX_HOME/auth.json" || fail "switch lost the renewed tokens"
  [[ "$(cat "$CODEX_HOME/accounts/current_profile")" == alpha ]] || fail "a refused switch changed the marker"
  "$cli" switch beta >/dev/null 2>&1 || fail "the second switch failed"
  grep -q rt_raced "$profiles/alpha/auth.json" || fail "the second switch lost the renewed tokens"
)

test_refresh_refuses_another_workspace() (
  setup_home_profiles
  local output
  # The saved login names its workspace only in account_id, not in the claims.
  export MOCK_ROTATED_ID=$(python3 -I -S - <<'PY'
import base64, json
b64 = lambda o: base64.urlsafe_b64encode(json.dumps(o).encode()).decode().rstrip('=')
print(f"{b64({'alg': 'none'})}.{b64({'email': 'beta@example.com', 'sub': 'sub_beta', 'exp': 1900000000, 'https://api.openai.com/auth': {'chatgpt_account_id': 'acct_elsewhere'}})}.")
PY
)
  cp "$profiles/beta/auth.json" "$HOME/before"
  start_home_mock
  ! output=$("$cli" refresh-tokens --force beta 2>&1) || fail "accepted a login of another workspace"
  assert_contains "$output" "another login"
  cmp "$HOME/before" "$profiles/beta/auth.json" || fail "saved a login of another workspace as beta"
  grep -q rotated_rt_beta "$profiles/beta"/auth.json.rotated.* || fail "the refused reply was not kept"
)

test_interrupted_usage_lookup_after_add_does_not_block_the_next_add() (
  setup_home_profiles
  make_login_stub
  local pid live="$CODEX_HOME/auth.json"
  printf '{"tokens":{"account_id":"acct_gamma","access_token":"g","refresh_token":"rt_gamma"}}' > "$HOME/incoming"
  # A usage server that accepts and never answers.
  python3 -I -S - "$HOME/hang" <<'PY' &
import socket, sys, time
server = socket.create_server(('127.0.0.1', 0))
open(sys.argv[1], 'w').write(str(server.getsockname()[1]))
connection = server.accept()
open(sys.argv[1] + '.hit', 'w').write('1')
time.sleep(60)
PY
  trap 'kill %1 2>/dev/null || true' EXIT
  wait_for_file "$HOME/hang" || fail "the hanging server did not start"
  CODEX_AUTH_USAGE_URL="http://127.0.0.1:$(cat "$HOME/hang")/usage" "$cli" add gamma >/dev/null 2>&1 &
  pid=$!
  wait_for_file "$HOME/hang.hit" || fail "add never asked for the usage"
  pkill -TERM -P "$pid" python3 || true
  kill -TERM "$pid" 2>/dev/null || true
  wait "$pid" || true
  grep -q rt_gamma "$profiles/gamma/auth.json" || fail "the login was not saved"
  [[ ! -e "$live.pre-add" ]] || fail "an interrupted usage lookup left a stash behind"
  "$cli" add gamma >/dev/null 2>&1 || fail "the next add was blocked"
)

test_new_profile_names_cannot_look_like_options() (
  setup_home_profiles
  make_login_stub
  local output
  cp "$CODEX_HOME/auth.json" "$HOME/incoming"
  for args in "save --all" "add --all" "rename beta --all" "save -x"; do
    ! output=$("$cli" $args 2>&1) || fail "accepted: $args"
    [[ ! -e "$profiles/--all" && ! -e "$profiles/-x" ]] || fail "created a profile from: $args"
  done
  [[ -d "$profiles/beta" ]] || fail "a refused rename moved beta"
)

test_stats_count_a_repeated_report_once() (
  setup_home_profiles
  local day="$CODEX_HOME/sessions/2026/06/01"
  mkdir -p "$day"
  export CODEX_AUTH_NOW=2026-06-01T12:00:00Z CODEX_AUTH_PRICING_URL=http://127.0.0.1:9/pricing CODEX_AUTH_SESSION_STATS_CACHE_PATH="$HOME/stats.json"
  report() { printf '{"type":"event_msg","timestamp":"2026-06-01T10:00:00Z","payload":{"type":"token_count","info":{"last_token_usage":{"input_tokens":%s,"total_tokens":%s},"total_token_usage":%s}}}\n' "$1" "$1" "$2"; }
  # 100, the same report again, 50 more, then two reports without a running total.
  { report 100 '{"total_tokens":100}'; report 100 '{"total_tokens":100}'; report 50 '{"total_tokens":150}'; report 7 null; report 7 null; } > "$day/rollout-999.jsonl"
  "$cli" stats --utc >/dev/null 2>&1 || fail "stats failed"
  assert_cached_totals 100 50 7 7
  # Figures cached by an older version are counted again.
  sed -i.bak 's/"cache_schema_version": [0-9]*/"cache_schema_version": 1/; s/"total_tokens": 50/"total_tokens": 999/' "$HOME/stats.json"
  "$cli" stats --utc >/dev/null 2>&1 || fail "stats failed"
  assert_cached_totals 100 50 7 7
)

test_usage_error_keeps_the_rotation_error() (
  setup_home_profiles
  local usage="$profiles/beta/usage.json"
  start_home_mock "rt_beta,$beta_access"
  ! "$cli" refresh-tokens --force beta >/dev/null 2>&1 || fail "the refresh should fail"
  grep -q '"source": "refresh-tokens"' "$usage" || fail "the failed renewal was not recorded"
  ! "$cli" refresh beta >/dev/null 2>&1 || fail "the usage lookup should fail"
  grep -q '"source": "refresh-tokens"' "$usage" || fail "a failed usage lookup hid the failed renewal"
)

test_active_profile_is_known_after_a_renewal() (
  setup_home_profiles
  sed -i.bak 's/rt_alpha/rt_renewed/' "$CODEX_HOME/auth.json"
  local output
  output=$("$cli" current 2>&1) || fail "current failed: $output"
  assert_not_contains "$output" "untracked"
  assert_contains "$output" "alpha"
  output=$("$cli" token-status 2>&1) || fail "token-status failed: $output"
  grep -Eq '^\* *alpha' <<< "$output" || fail "token-status shows no active profile: $output"
)

test_batches_list_profiles_under_the_lock() (
  setup_home_profiles
  local command
  export CODEX_AUTH_CODEX_BIN=true
  start_home_mock
  # Listing the profiles sorts them: note there whether the lock is free.
  mkdir "$HOME/probe"
  cat > "$HOME/probe/sort" <<SCRIPT
#!/bin/bash
python3 -I -S -c 'import fcntl,sys
fcntl.flock(open(sys.argv[1],"a"), fcntl.LOCK_EX | fcntl.LOCK_NB); open(sys.argv[2],"a").write("free\n")' "\$CODEX_HOME/accounts/auth.lock" "\$HOME/free" 2>/dev/null 9>&-
exec $(command -v sort) "\$@"
SCRIPT
  chmod +x "$HOME/probe/sort"
  for command in "refresh-tokens --all" "touch --all"; do
    PATH="$HOME/probe:$PATH" "$cli" $command >/dev/null 2>&1 || true
    [[ ! -e "$HOME/free" ]] || fail "$command listed the profiles before taking the lock"
  done
)

test_touch_reports_a_renewed_refresh_token() (
  setup_home_profiles
  local output
  export CODEX_AUTH_CODEX_BIN="$HOME/mock-codex"
  printf '%s\n' '#!/bin/bash' 'sed -i.bak s/rt_beta/rt_only_this/ "$CODEX_HOME/auth.json"' > "$CODEX_AUTH_CODEX_BIN"
  chmod +x "$CODEX_AUTH_CODEX_BIN"
  output=$("$cli" touch beta 2>&1) || fail "touch failed: $output"
  assert_contains "$output" "refresh token changed"
  assert_not_contains "$output" "did not rotate"
)

main() {
  test_save_keeps_the_refresh_token
  echo "PASS: test_save_keeps_the_refresh_token"
  test_add_rollback_keeps_both_logins
  echo "PASS: test_add_rollback_keeps_both_logins"
  test_cron_keeps_edits_during_confirmation
  echo "PASS: test_cron_keeps_edits_during_confirmation"
  test_token_status_skips_damaged_logins
  echo "PASS: test_token_status_skips_damaged_logins"
  test_reset_handles_non_object_replies
  echo "PASS: test_reset_handles_non_object_replies"
  test_install_help_mentions_dependency_flags
  test_help_mentions_update_command
  test_help_mentions_refresh_alias_and_utc_flag
  test_readme_points_to_the_default_installer_command
  test_readme_lists_both_update_options
  test_readme_documents_installing_a_specific_tagged_version
  test_version_flag_reports_the_current_version
  test_dependency_check_reports_runtime_requirements
  test_dependency_check_uses_clear_red_green_status_markers
  test_remote_style_install_works_without_from_flag
  test_re_running_the_installer_updates_in_place
  test_update_command_reuses_the_installer_without_cloning
  test_update_command_reports_already_up_to_date
  test_update_check_prompts_once_and_declining_runs_command
  test_update_check_failures_never_block_the_command
  test_update_check_skipped_when_not_interactive
  test_update_check_accepting_updates_and_skips_the_command
  test_python_helpers_ignore_modules_in_the_working_directory
  test_list_works_with_minimal_path
  test_list_uses_local_timezone_by_default_and_utc_when_requested
  test_list_groups_profiles_with_refresh_errors_at_the_end
  test_list_shows_refresh_issue_heading_when_all_profiles_have_errors
  test_refresh_without_args_refreshes_all_profiles_without_prompting
  test_refresh_live_fallback_syncs_snapshot_when_live_account_matches
  test_refresh_live_fallback_rechecks_the_user_before_sync
  test_refresh_live_fallback_requires_matching_live_account
  test_refresh_marks_session_backfilled_percents_as_approximate
  test_list_marks_fallback_endpoint_usage_as_approximate
  test_refresh_shows_reset_credits_left_with_next_expiry
  test_reset_redeems_soonest_credit_only_with_yes_and_keeps_active_profile
  test_reset_after_waits_for_the_server_to_apply_the_redeem
  test_refresh_ignores_stale_session_snapshots
  test_refresh_continues_after_profile_failures_and_summarizes
  test_save_tracks_id_and_access_token_expiry_in_meta
  test_switch_round_trip_preserves_the_saved_snapshot_byte_for_byte
  test_switch_warns_when_restored_snapshot_token_is_expired
  test_token_status_reports_both_token_expirations
  test_token_status_uses_color_and_active_marker_when_enabled
  test_touch_profile_runs_minimal_codex_exec_saves_token_and_restores_current_profile
  test_refresh_tokens_does_not_save_another_account_switched_in_mid_refresh
  test_touch_keeps_the_rotated_chain_when_live_tokens_moved_since_the_snapshot
  test_touch_interrupted_restores_the_original_account_and_frees_the_lock
  test_touch_terminated_while_codex_runs_stops_it_and_restores
  test_touch_leaves_no_live_auth_when_none_was_there
  test_touch_reports_when_codex_does_not_rotate_tokens
  test_auth_lock_serializes_auth_changing_commands
  test_switch_saves_rotated_live_tokens_to_their_profile_without_a_marker
  test_switch_never_saves_older_live_tokens_over_a_newer_snapshot
  test_switch_tells_apart_two_logins_in_one_workspace
  test_home_dry_run_env_idempotency_and_switch
  test_home_batch_dry_run_changes_nothing
  test_home_refuses_to_replace_an_existing_login
  test_home_preflights_destination_directories
  test_home_rejects_cross_device_dry_run
  test_home_probes_hard_links_for_the_whole_batch
  test_home_rejects_active_and_duplicate_logins_before_moving_anything
  test_home_add_updates_one_login_and_preserves_unmatched_logins
  test_home_add_keeps_a_verified_default_renewal
  test_interrupted_add_installs_verified_home_renewal
  test_home_add_rolls_back_staging_failures
  test_pick_ranks_only_live_headroom_across_snapshots_and_homes
  test_cron_picker_includes_separate_homes
  test_home_refresh_touch_and_cron_stay_isolated
  test_home_refresh_preserves_unverified_rotations
  test_home_refresh_releases_only_unsent_reservations
  test_list_and_refresh_distinguish_live_cached_and_failed_homes
  test_list_uses_only_the_homes_own_session_estimates
  test_home_usage_refresh_does_not_fall_back_to_default_login
  test_home_requires_a_matching_user_claim
  test_home_checks_bearer_identity_even_with_matching_id_token
  test_home_refuses_a_different_login
  test_home_reset_rechecks_login_after_usage
  test_cron_add_lists_and_deletes_managed_touch_job
  test_cron_edits_from_different_homes_share_one_lock
  test_cron_aborts_on_any_crontab_read_failure
  test_cron_delete_keeps_everything_outside_intact_blocks
  test_cron_job_line_runs_under_cron
  test_installer_refuses_colliding_destinations
  test_installer_requires_a_supported_python
  test_installer_works_with_nothing_left_to_install
  test_failed_install_keeps_executable
  test_failed_completion_update_can_retry
  test_update_reuses_a_custom_completion_dir
  test_failed_automatic_update_still_runs_the_command
  test_update_check_stays_quiet_when_stdout_is_piped
  test_cron_refuses_to_overwrite_when_crontab_cannot_be_read
  test_cron_delete_preserves_unrelated_lines_after_malformed_managed_block
  test_cron_add_supports_specific_profile_and_custom_schedule
  test_cron_setup_wizard_installs_default_daily_all_job
  test_cron_setup_wizard_supports_whiptail_when_available
  test_cron_setup_numbered_fallback_uses_color_when_forced
  test_cron_run_prints_timestamps_and_rotates_tokens
  test_refresh_tokens_rotates_saved_snapshot_via_oauth
  test_refresh_tokens_skips_profiles_with_fresh_access_tokens
  test_refresh_tokens_force_rotates_fresh_profiles
  test_refresh_tokens_records_revoked_refresh_token_as_issue
  test_refresh_tokens_uses_live_auth_chain_for_the_active_account
  test_refresh_tokens_checks_legacy_snapshot_bearer
  test_refresh_tokens_rejects_success_response_without_tokens
  test_cron_run_preserves_rotation_error_across_usage_refresh
  test_add_device_auth_passes_flag_to_codex_login
  test_add_paste_callback_forwards_the_url
  test_add_paste_callback_from_a_terminal
  test_refresh_names_a_profile_without_auth_json
  test_add_failure_suggests_device_auth
  test_add_stashes_live_auth_before_codex_login
  test_one_login_cannot_be_saved_under_two_names
  test_cron_implementation_avoids_nonportable_bash_and_date_flags
  test_list_skips_session_stats_by_default_and_with_stats_opts_in
  test_refresh_with_stats_flag_includes_session_footer
  test_stats_reports_overview_daily_and_model_breakdown
  test_stats_warn_on_cache_write_failure pricing
  test_stats_warn_on_cache_write_failure session-stats
  test_statistics_alias_and_all_period_cap_daily_rows
  test_stats_assigns_each_day_with_that_dates_own_utc_offset
  test_dot_prefixed_profiles_are_listed_and_dot_names_refused
  test_stats_uses_standard_pricing_tier_and_explains_cost_methodology
  test_stats_uses_exact_pricing_for_models_found_later_on_the_pricing_page
  test_default_pricing_cache_ttl_keeps_week_old_prices_fresh
  test_stats_reuses_session_cache_and_recompute_bypasses_it
  test_stats_invalidates_old_pricing_cache_schema
  test_workflow_uses_node24_ready_checkout
  test_install_script_avoids_unsafe_array_expansion_in_dependency_report
  test_changelog_tracks_the_current_release_newest_first
  test_agents_md_captures_repo_workflow
  test_completion_lists_update_command
  test_installer_uses_the_named_source_from_a_checkout
  test_logins_are_written_private_and_whole
  test_add_never_loses_or_replaces_another_login
  test_failed_save_during_add_restores_the_previous_login
  test_remove_only_deletes_saved_profiles
  test_touch_keeps_a_login_made_meanwhile
  test_interrupted_home_move_can_be_finished
  test_refresh_token_is_sent_only_once
  test_stopping_a_refresh_never_costs_the_login
  test_home_keeps_a_spent_token_blocked
  test_refresh_installs_only_its_own_login
  test_refresh_sends_the_newer_chain_and_respects_a_logout
  test_refresh_batch_isolates_broken_and_duplicate_profiles
  test_refresh_reports_where_an_unsaved_login_is
  test_refresh_failure_stays_until_the_login_is_renewed
  test_refresh_leaves_an_expiring_login_to_a_running_codex
  test_login_without_a_user_is_not_taken_for_a_known_one
  test_reset_uses_the_login_it_checked
  test_errors_never_repeat_a_token
  test_odd_usage_values_do_not_break_the_table
  test_stats_skip_malformed_records_and_failed_reads
  test_limit_headers_say_what_is_left
  test_logins_are_not_sent_to_another_server
  test_pasted_callback_stays_private
  test_completion_never_runs_names
  test_cron_schedule_is_not_a_command
  test_reset_counts_only_real_credits
  test_touch_all_stops_at_a_login_made_meanwhile
  test_add_saves_the_displaced_login
  test_switch_checks_the_displaced_login
  test_switch_rebuilds_damaged_snapshot
  test_failed_meta_repair_stops_switch
  test_save_refuses_another_account
  test_failed_marker_does_not_block_add
  test_cron_repairs_snapshot_meta
  test_refresh_finishes_linked_home_move
  test_switch_ignores_torn_usage_cache
  test_home_preview_never_repairs_other_profiles
  test_switch_interrupt_after_displacement
  test_save_keeps_the_newer_login
  test_switch_never_saves_a_login_without_tokens
  test_missing_meta_does_not_lose_renewed_tokens
  test_meta_of_another_account_does_not_lose_renewed_tokens
  test_switch_keeps_tokens_renewed_during_it
  test_refresh_refuses_another_workspace
  test_interrupted_usage_lookup_after_add_does_not_block_the_next_add
  test_new_profile_names_cannot_look_like_options
  test_stats_count_a_repeated_report_once
  test_usage_error_keeps_the_rotation_error
  test_active_profile_is_known_after_a_renewal
  test_batches_list_profiles_under_the_lock
  test_touch_reports_a_renewed_refresh_token
}

main "$@"
