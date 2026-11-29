#!/usr/bin/env bash
# Stops the platform locking itself out of its own workflows.
#
# The org's Actions policy (platform.auto.tfvars, actions_policy) only lets
# GitHub-owned actions plus an explicit allow-list run, and it requires every
# action to be pinned to a full commit SHA. This repository's workflows run
# under that same policy. A workflow using an action the policy blocks would
# stop working after the next apply, including the workflow you'd need to fix
# it, so this check fails the pull request first. The workflows under
# templates/ are checked too: they are published into the org's repositories
# and run under the same policy there.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
config="$repo_root/platform.auto.tfvars"
[[ -f "$config" ]] || { echo "::error::$config not found"; exit 1; }

mapfile -t refs < <(
  grep -rhoE --include='*.yml' --include='*.yaml' '^[[:space:]]*(-[[:space:]]*)?uses:[[:space:]]*[^[:space:]#]+' \
    "$repo_root/.github/workflows" "$repo_root/.github/actions" "$repo_root/templates" |
    sed -E "s/^[[:space:]]*(-[[:space:]]*)?uses:[[:space:]]*//; s/^[\"']//; s/[\"']\$//" |
    grep -v '^\./' |
    sort -u
)
((${#refs[@]} > 0)) || { echo "::error::No 'uses:' lines found under .github or templates; the scan itself is broken."; exit 1; }

github_owned_allowed=false
if grep -qE '^[[:space:]]*github_owned_allowed[[:space:]]*=[[:space:]]*true' "$config"; then
  github_owned_allowed=true
fi

# The org's own reusable workflows (the approved deployment pipelines) are
# allowed by the "selected" policy without a pattern, and the SHA pinning
# policy doesn't cover reusable workflows. They are called @main, the ref the
# OIDC subject names; scripts/check-deploy-policy.sh enforces that.
own_orgs=("{{ORGANIZATION}}")
for tfvars in "$repo_root"/environments/*.tfvars; do
  org="$(sed -nE 's/^[[:space:]]*github_org[[:space:]]*=[[:space:]]*"([^"]+)".*$/\1/p' "$tfvars")"
  [[ -n "$org" ]] && own_orgs+=("$org")
done

errors=0
own_workflows=0
for ref in "${refs[@]}"; do
  action="${ref%@*}"
  pin="${ref##*@}"
  repo="$(cut -d/ -f1,2 <<<"$action")"
  owner="${repo%%/*}"

  if [[ "$action" == */.github/workflows/* ]] && printf '%s\n' "${own_orgs[@]}" | grep -qxF "$owner"; then
    own_workflows=$((own_workflows + 1))
    continue
  fi

  if [[ "$ref" != *@* || ! "$pin" =~ ^[0-9a-f]{40}$ ]]; then
    echo "::error::$ref is not pinned to a full commit SHA, which the org policy requires."
    errors=$((errors + 1))
  fi

  if [[ "$owner" == "actions" || "$owner" == "github" ]]; then
    if [[ "$github_owned_allowed" != true ]]; then
      echo "::error::$repo is GitHub-owned, but github_owned_allowed is not true in platform.auto.tfvars."
      errors=$((errors + 1))
    fi
  elif ! grep -qF "\"$repo@*\"" "$config"; then
    echo "::error::$repo is used under .github or templates but is not allowed by the org. Add \"$repo@*\" to actions_policy.patterns_allowed in platform.auto.tfvars."
    errors=$((errors + 1))
  fi
done

if ((errors > 0)); then
  echo "$errors problem(s) found."
  exit 1
fi
echo "OK: ${#refs[@]} action reference(s), all SHA-pinned and allowed by the org policy (including $own_workflows call(s) to the org's own reusable workflows)."
