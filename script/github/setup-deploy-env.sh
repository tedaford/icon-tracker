#!/usr/bin/env bash
# Show (default) or set the GitHub Actions variables and secrets that
# .github/workflows/deploy.yml needs. This file contains placeholders only;
# never put real values in it.
#
# Usage:
#   script/github/setup-deploy-env.sh [OWNER/REPO]           print the commands (dry run)
#   script/github/setup-deploy-env.sh --apply [OWNER/REPO]   prompt for each value and set it with gh
#
# With --apply, values are read from the terminal (secrets without echo) and
# passed to gh on stdin, so they don't end up in shell history or in `ps`.
# Leave a prompt empty to skip that item and keep its current value.
set -euo pipefail

apply=false
if [ "${1:-}" = "--apply" ]; then
  apply=true
  shift
fi
repo="${1:-OWNER/REPO}"
if [ "${repo}" = "OWNER/REPO" ] && command -v gh > /dev/null; then
  repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner 2> /dev/null || echo OWNER/REPO)"
fi

# name|description|placeholder
VARIABLES=(
  "DEPLOY_ENABLED|Set to true to turn on deploys (anything else skips the deploy job)|true"
  "DEPLOY_HOST|Server IP address or hostname that Kamal SSHes into|203.0.113.10"
  "DEPLOY_SSH_USER|Optional. SSH user on the server (default: root)|root"
  "APP_HOST|Public domain for the app; kamal-proxy gets a TLS certificate for it|icons.example.org"
  "MAIL_FROM|From address for outgoing mail|Icon Tracker <noreply@example.org>"
  "SMTP_ADDRESS|SMTP server hostname|smtp.example.org"
  "SMTP_PORT|SMTP server port|587"
  "TURNSTILE_SITE_KEY|Optional. Cloudflare Turnstile site key (leave unset to disable)|0x0000000000000000000000"
  "GEOCODER_USER_AGENT|Optional. User-Agent for geocoding requests, no personal email (default: IconTracker/1.0 (+https://APP_HOST))|MyIconSite/1.0 (+https://icons.example.org)"
  "GEOCODING_DISABLED|Optional. Set to true to force automatic geocoding off server-wide (normally use the admin switch at /admin/settings)|false"
)

# name|description|how to produce the value (placeholder command)
SECRETS=(
  "SECRET_KEY_BASE|Rails secret key base|bin/rails secret"
  "ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY|Active Record encryption primary key|bin/rails db:encryption:init (copy primary_key)"
  "ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY|Active Record encryption deterministic key|bin/rails db:encryption:init (copy deterministic_key)"
  "ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT|Active Record encryption key derivation salt|bin/rails db:encryption:init (copy key_derivation_salt)"
  "SMTP_USERNAME|SMTP user name|from your mail provider"
  "SMTP_PASSWORD|SMTP password or API key|from your mail provider"
  "TURNSTILE_SECRET_KEY|Optional. Cloudflare Turnstile secret key|from the Cloudflare dashboard"
  "KAMAL_REGISTRY_PASSWORD|Optional. PAT (classic) with read:packages for the server to pull from ghcr.io; without it the job's GITHUB_TOKEN is used|from github.com/settings/tokens"
)

# Multi-line secrets read from a file.
FILE_SECRETS=(
  "DEPLOY_SSH_KEY|Private key of a dedicated deploy key pair, authorized on the server|./icon-tracker-deploy"
  "DEPLOY_SSH_KNOWN_HOSTS|known_hosts line(s) for DEPLOY_HOST|./known_hosts.deploy"
)

print_commands() {
  cat <<EOF
# Deploy configuration for ${repo}. Replace every <placeholder>.
# Add '--env production' to the gh secret commands to scope secrets to the
# production environment instead of the whole repository.

# --- Repository variables (not secret) ---
EOF
  for item in "${VARIABLES[@]}"; do
    IFS='|' read -r name desc placeholder <<< "${item}"
    printf '\n# %s\ngh variable set %s --repo %s --body "<%s>"\n' "${desc}" "${name}" "${repo}" "${placeholder}"
  done

  cat <<EOF

# --- Repository secrets ---
# Generated values can be piped straight in, e.g.:
#   bin/rails secret | gh secret set SECRET_KEY_BASE --repo ${repo}
# bin/rails db:encryption:init prints all three encryption values at once.
# Keep a copy of the encryption keys somewhere safe: losing them makes
# encrypted columns unreadable.
EOF
  for item in "${SECRETS[@]}"; do
    IFS='|' read -r name desc how <<< "${item}"
    printf '\n# %s (%s)\ngh secret set %s --repo %s --body "<value>"\n' "${desc}" "${how}" "${name}" "${repo}"
  done

  cat <<EOF

# --- SSH access for Kamal ---
# 1. Create a dedicated deploy key (no passphrase) and authorize it on the server:
#      ssh-keygen -t ed25519 -N '' -C icon-tracker-deploy -f ./icon-tracker-deploy
#      ssh-copy-id -i ./icon-tracker-deploy.pub <user>@<DEPLOY_HOST>
# 2. Record the server's host key, then check its fingerprint against the one
#    the server itself reports (ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub):
#    The host in the known_hosts line must be exactly the DEPLOY_HOST value.
#      ssh-keyscan -t ed25519 <DEPLOY_HOST> > ./known_hosts.deploy
#      ssh-keygen -lf ./known_hosts.deploy
# 3. Store both, then delete the local private key copy:
gh secret set DEPLOY_SSH_KEY --repo ${repo} < ./icon-tracker-deploy
gh secret set DEPLOY_SSH_KNOWN_HOSTS --repo ${repo} < ./known_hosts.deploy
#      rm ./icon-tracker-deploy

# --- One-time GitHub settings (web UI) ---
# - Settings > Environments > New environment "production"; add yourself as a
#   required reviewer if you want to approve each deploy.
# - After the first deploy pushes the image, make the ghcr.io package public
#   (your profile > Packages > icon-tracker > Package settings > Change
#   visibility). That is simplest for an open-source app. Alternatively keep it
#   private and set KAMAL_REGISTRY_PASSWORD above: the GITHUB_TOKEN fallback
#   expires when the job ends, so it can't be used for pulls outside a deploy.
# - Run script/github/protect-main.sh to protect main.
EOF
}

apply_values() {
  command -v gh > /dev/null || { echo "error: gh is required for --apply" >&2; exit 1; }
  [ "${repo}" != "OWNER/REPO" ] || { echo "error: pass OWNER/REPO" >&2; exit 1; }
  echo "Setting deploy configuration for ${repo}. Leave a prompt empty to skip it."

  for item in "${VARIABLES[@]}"; do
    IFS='|' read -r name desc placeholder <<< "${item}"
    read -r -p "${name} (${desc}, e.g. ${placeholder}): " value
    if [ -n "${value}" ]; then
      gh variable set "${name}" --repo "${repo}" --body "${value}"
    fi
  done

  for item in "${SECRETS[@]}"; do
    IFS='|' read -r name desc how <<< "${item}"
    read -r -s -p "${name} (${desc}; ${how}): " value
    echo
    if [ -n "${value}" ]; then
      printf '%s' "${value}" | gh secret set "${name}" --repo "${repo}"
    fi
    unset value
  done

  for item in "${FILE_SECRETS[@]}"; do
    IFS='|' read -r name desc placeholder <<< "${item}"
    read -r -p "${name}: path to file (${desc}, e.g. ${placeholder}): " path
    if [ -n "${path}" ]; then
      gh secret set "${name}" --repo "${repo}" < "${path}"
    fi
  done
}

if "${apply}"; then
  apply_values
else
  print_commands
fi
