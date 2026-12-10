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
#     - required status checks (strict: branch must be up to date with main):
#       the CI jobs listed in REQUIRED_CHECKS, reported by GitHub Actions
#     - linear history, no force pushes, no deletion
#     - bypass: Repository admin role, in pull_request mode only. Admins can
#       merge a PR without the requirements (the owner cannot approve their own
#       PRs), but cannot push to main directly.
#   Repository settings:
#     - squash merge only, delete head branches after merge, offer "update branch"
#     - Dependabot vulnerability alerts and security updates
#     - secret scanning and push protection
#     - private vulnerability reporting
set -euo pipefail

RULESET_NAME="main"
# Must match the job names in .github/workflows/ci.yml.
REQUIRED_CHECKS=(scan_ruby scan_js lint test)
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

ruleset_json=$(cat <<JSON
{
  "name": "${RULESET_NAME}",
  "target": "branch",
  "enforcement": "active",
  "conditions": {
    "ref_name": { "include": ["refs/heads/main"], "exclude": [] }
  },
  "bypass_actors": [
    { "actor_id": ${REPOSITORY_ADMIN_ROLE_ID}, "actor_type": "RepositoryRole", "bypass_mode": "pull_request" }
  ],
  "rules": [
    { "type": "deletion" },
    { "type": "non_fast_forward" },
    { "type": "required_linear_history" },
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
    },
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

ruleset_id=$(gh api "repos/${repo}/rulesets?includes_parents=false" --paginate \
  --jq ".[] | select(.name == \"${RULESET_NAME}\") | .id" | head -n 1)

if [ -n "${ruleset_id}" ]; then
  echo "Updating ruleset '${RULESET_NAME}' (id ${ruleset_id})"
  gh api --method PUT "repos/${repo}/rulesets/${ruleset_id}" --input - --silent <<< "${ruleset_json}"
else
  echo "Creating ruleset '${RULESET_NAME}'"
  gh api --method POST "repos/${repo}/rulesets" --input - --silent <<< "${ruleset_json}"
fi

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
echo "Done. Current ruleset:"
gh api "repos/${repo}/rulesets?includes_parents=false" --paginate \
  --jq ".[] | select(.name == \"${RULESET_NAME}\") | \"  \\(.name) (id \\(.id)): \\(.enforcement)\""
