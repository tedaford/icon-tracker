#!/usr/bin/env bash
# Protect the main branch and turn on repository security features, using the
# GitHub CLI. Safe to run repeatedly: the ruleset is looked up by name and
# updated in place, and every other setting is a PUT/PATCH of the same values.
#
# Usage: script/github/protect-main.sh [OWNER/REPO]
#   Defaults to the repository of the current directory (gh repo view).
#   Requires `gh auth login` as a repository admin.
#
# What it does:
#   Ruleset "main" on refs/heads/main:
#     - changes only through pull requests: 1 approving review, code owner
#       review, stale approvals dismissed on push, all conversations resolved,
#       squash merge only
#     - bypass: Repository admin role, in pull_request mode only. Admins can
#       merge a PR without the review (the owner cannot approve their own
#       PRs), but cannot push to main directly.
#   Ruleset "main-checks" on refs/heads/main (no bypass for anyone):
#     - required status checks (strict: branch must be up to date with main):
#       the CI jobs listed in REQUIRED_CHECKS, reported by GitHub Actions
#     - linear history, no force pushes, no deletion
#   Repository settings:
#     - squash merge only, delete head branches after merge, offer "update branch"
#     - Dependabot vulnerability alerts and security updates
#     - secret scanning and push protection
#     - private vulnerability reporting
set -euo pipefail

# Two rulesets on refs/heads/main:
#   "main"        - pull request + review rules. The Repository admin role may
#                   bypass these in pull_request mode only, so the owner (who
#                   cannot approve their own PRs) can still merge through a PR
#                   but can never push to main directly.
#   "main-checks" - required CI checks, linear history, no force push, no
#                   deletion. No bypass for anyone: every merge, including
#                   the owner's, needs green CI.
REVIEW_RULESET="main"
CHECKS_RULESET="main-checks"
# Must match the job names in .github/workflows/ci.yml.
REQUIRED_CHECKS=(scan_ruby scan_js lint test system_test docker_build)
# App ID of GitHub Actions; only check runs from Actions satisfy the rule.
GITHUB_ACTIONS_APP_ID=15368
# Built-in repository role ID for "Admin".
REPOSITORY_ADMIN_ROLE_ID=5

if ! command -v gh > /dev/null; then
  echo "error: the GitHub CLI (gh) is required: https://cli.github.com/" >&2
  exit 1
fi

repo="${1:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}"
echo "Configuring ${repo}"

checks_json=""
for check in "${REQUIRED_CHECKS[@]}"; do
  checks_json+="${checks_json:+,}{\"context\":\"${check}\",\"integration_id\":${GITHUB_ACTIONS_APP_ID}}"
done

review_ruleset_json=$(cat <<JSON
{
  "name": "${REVIEW_RULESET}",
  "target": "branch",
  "enforcement": "active",
  "conditions": {
    "ref_name": { "include": ["refs/heads/main"], "exclude": [] }
  },
  "bypass_actors": [
    { "actor_id": ${REPOSITORY_ADMIN_ROLE_ID}, "actor_type": "RepositoryRole", "bypass_mode": "pull_request" }
  ],
  "rules": [
    {
      "type": "pull_request",
      "parameters": {
        "required_approving_review_count": 1,
        "dismiss_stale_reviews_on_push": true,
        "require_code_owner_review": true,
        "require_last_push_approval": false,
        "required_review_thread_resolution": true,
        "allowed_merge_methods": ["squash"]
      }
    }
  ]
}
JSON
)

checks_ruleset_json=$(cat <<JSON
{
  "name": "${CHECKS_RULESET}",
  "target": "branch",
  "enforcement": "active",
  "conditions": {
    "ref_name": { "include": ["refs/heads/main"], "exclude": [] }
  },
  "bypass_actors": [],
  "rules": [
    { "type": "deletion" },
    { "type": "non_fast_forward" },
    { "type": "required_linear_history" },
    {
      "type": "required_status_checks",
      "parameters": {
        "strict_required_status_checks_policy": true,
        "do_not_enforce_on_create": false,
        "required_status_checks": [${checks_json}]
      }
    }
  ]
}
JSON
)

# upsert_ruleset NAME JSON: create the ruleset, or update it if one with that
# name already exists.
upsert_ruleset() {
  local name="$1" json="$2" id
  id=$(gh api "repos/${repo}/rulesets?includes_parents=false" --paginate \
    --jq ".[] | select(.name == \"${name}\") | .id" | head -n 1)
  if [ -n "${id}" ]; then
    echo "Updating ruleset '${name}' (id ${id})"
    gh api --method PUT "repos/${repo}/rulesets/${id}" --input - --silent <<< "${json}"
  else
    echo "Creating ruleset '${name}'"
    gh api --method POST "repos/${repo}/rulesets" --input - --silent <<< "${json}"
  fi
}

upsert_ruleset "${REVIEW_RULESET}" "${review_ruleset_json}"
upsert_ruleset "${CHECKS_RULESET}" "${checks_ruleset_json}"

echo "Setting merge options: squash only, delete head branches"
gh api --method PATCH "repos/${repo}" --silent \
  -F allow_squash_merge=true \
  -F allow_merge_commit=false \
  -F allow_rebase_merge=false \
  -F allow_auto_merge=false \
  -F allow_update_branch=true \
  -F delete_branch_on_merge=true \
  -f squash_merge_commit_title=PR_TITLE \
  -f squash_merge_commit_message=COMMIT_MESSAGES

echo "Enabling Dependabot vulnerability alerts and security updates"
gh api --method PUT "repos/${repo}/vulnerability-alerts" --silent
gh api --method PUT "repos/${repo}/automated-security-fixes" --silent

echo "Enabling secret scanning and push protection"
gh api --method PATCH "repos/${repo}" --input - --silent <<'JSON'
{
  "security_and_analysis": {
    "secret_scanning": { "status": "enabled" },
    "secret_scanning_push_protection": { "status": "enabled" }
  }
}
JSON

echo "Enabling private vulnerability reporting"
gh api --method PUT "repos/${repo}/private-vulnerability-reporting" --silent

echo
echo "Done. Current rulesets:"
gh api "repos/${repo}/rulesets?includes_parents=false" --paginate \
  --jq ".[] | \"  \\(.name) (id \\(.id)): \\(.enforcement)\""
