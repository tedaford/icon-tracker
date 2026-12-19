# shellcheck shell=bash
# Shared by bin/deploy and bin/backup. Source it; do not run it.
#
# Loads the private deploy settings (KEY=value lines, shell syntax) from
# ${ICON_TRACKER_DEPLOY_ENV:-$HOME/.config/icon-tracker/deploy.env} into the
# environment. The file holds production secrets, so it must live outside the
# repository, belong to you and be readable only by you (chmod 600).
# config/deploy.env.example lists every setting.

DEPLOY_ENV_FILE="${ICON_TRACKER_DEPLOY_ENV:-$HOME/.config/icon-tracker/deploy.env}"

deploy_env_die() {
  printf '%s: %s\n' "$(basename "$0")" "$*" >&2
  exit 1
}

# Octal permission bits of a file (GNU stat, then BSD/macOS stat).
deploy_env_mode() {
  stat -c '%a' "$1" 2> /dev/null || stat -f '%Lp' "$1"
}

load_deploy_env() {
  local repo_root
  repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

  if [ ! -f "$DEPLOY_ENV_FILE" ]; then
    cat >&2 << HELP
$(basename "$0"): deploy settings not found at $DEPLOY_ENV_FILE

Create it from the example and fill in the values:

  install -d -m 700 "$(dirname "$DEPLOY_ENV_FILE")"
  install -m 600 "$repo_root/config/deploy.env.example" "$DEPLOY_ENV_FILE"
  \$EDITOR "$DEPLOY_ENV_FILE"

Set ICON_TRACKER_DEPLOY_ENV to use a different path. Keep the file out of the
repository. See docs/deployment.md.
HELP
    exit 1
  fi

  [ -O "$DEPLOY_ENV_FILE" ] || deploy_env_die "$DEPLOY_ENV_FILE must belong to you"

  local mode
  mode="$(deploy_env_mode "$DEPLOY_ENV_FILE")" || deploy_env_die "cannot read the permissions of $DEPLOY_ENV_FILE"
  # The last two octal digits are group and others; both must be 0.
  if [ "${mode: -2}" != "00" ]; then
    deploy_env_die "$DEPLOY_ENV_FILE is readable by other users (mode $mode). Run: chmod 600 \"$DEPLOY_ENV_FILE\""
  fi

  set -a
  # shellcheck source=/dev/null
  source "$DEPLOY_ENV_FILE"
  set +a
}

# require_deploy_env NAME...: fail, naming every missing or empty variable
# (never printing values).
require_deploy_env() {
  local name missing=()
  for name in "$@"; do
    [ -n "${!name:-}" ] || missing+=("$name")
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    printf '%s: these settings are missing or empty in %s:\n' "$(basename "$0")" "$DEPLOY_ENV_FILE" >&2
    printf '  %s\n' "${missing[@]}" >&2
    printf 'See config/deploy.env.example.\n' >&2
    exit 1
  fi
}
