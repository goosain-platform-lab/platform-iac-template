#!/usr/bin/env bash
# Keeps the deployment security posture intact in this repository and in the
# templates it publishes (docs/adr/0007-deployment-security-posture.md):
#
#   1. Only the approved pipelines deploy: Azure's actions appear in
#      templates/platform-workflows and nowhere else.
#   2. OIDC only: no workflow passes a stored deployment credential.
#   3. Callers use an approved pipeline from main, the ref Azure trusts.
#   4. The templates and platform.auto.tfvars agree on the private runner
#      group, the environments, and where the approved workflows live.
#
# Read-only: it only reads files in this repository.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
config="$repo_root/platform.auto.tfvars"
values="$repo_root/templates/templates.json"
approved_dir="templates/platform-workflows"
for file in "$config" "$values"; do
  [[ -f "$file" ]] || { echo "::error::$file not found"; exit 1; }
done
cd "$repo_root"

errors=0
error() { echo "::error::$1"; errors=$((errors + 1)); }

mapfile -t workflows < <(find .github templates -type f \( -name '*.yml' -o -name '*.yaml' \) | sort)
((${#workflows[@]} > 0)) || { echo "::error::No workflow files found under .github or templates; the scan itself is broken."; exit 1; }

# 1. Azure's deployment actions only in the approved pipelines.
for file in "${workflows[@]}"; do
  [[ "$file" == "$approved_dir/"* ]] && continue
  while IFS= read -r hit; do
    error "$file:${hit%%:*} uses an Azure action. Only the approved pipelines in $approved_dir deploy: call one of them instead."
  done < <(grep -nE '^[[:space:]]*(-[[:space:]]*)?uses:[[:space:]]*["'"'"']?azure/' "$file" || true)
done

# 2. No stored deployment credentials, anywhere.
credential='(^|[[:space:]])(creds|publish-profile|client-secret|client_secret)[[:space:]]*:|secrets\.(AZURE_CREDENTIALS|AZURE_CLIENT_SECRET|ARM_CLIENT_SECRET|[A-Z_]*PUBLISH_?PROFILE[A-Z_]*)'
for file in "${workflows[@]}"; do
  while IFS= read -r hit; do
    error "$file:${hit%%:*} passes a stored deployment credential. Deployments sign in with OIDC only."
  done < <(grep -niE "$credential" "$file" || true)
done

# 3. An approved pipeline is called from main, never a SHA, tag or branch.
for file in "${workflows[@]}"; do
  while IFS= read -r hit; do
    line="${hit%%:*}"
    ref="${hit##*@}"
    [[ "$ref" =~ ^main([[:space:]]|$) ]] || error "$file:$line calls an approved pipeline at @$ref. Call it @main: the OIDC subject Azure trusts names refs/heads/main."
  done < <(grep -nE 'uses:[[:space:]]*[^[:space:]#]*/platform-workflows/\.github/workflows/[^@[:space:]]+@[^[:space:]#]+' "$file" || true)
done

# 4. The templates and the Terraform config agree.
json_value() { sed -nE "s/^[[:space:]]*\"$1\"[[:space:]]*:[[:space:]]*\"([^\"]*)\".*$/\1/p" "$values" | head -n 1; }

runner_group="$(sed -nE 's/^[[:space:]]*runner_group[[:space:]]*=[[:space:]]*"([^"]+)".*$/\1/p' "$config" | head -n 1)"
template_group="$(json_value DEPLOY_RUNNER_GROUP)"
[[ -n "$runner_group" ]] || error "deployment_runners.runner_group is not set in platform.auto.tfvars."
[[ "$template_group" == "$runner_group" ]] || error "templates.json DEPLOY_RUNNER_GROUP is '$template_group' but deployment_runners.runner_group is '$runner_group'. Make them the same."

config_environments="$(awk '/^deployment_environments[[:space:]]*=[[:space:]]*\{/{inside=1; next} inside && /^\}/{inside=0} inside && match($0, /^[[:space:]]+[a-z0-9-]+[[:space:]]*=/){name=substr($0, RSTART, RLENGTH); gsub(/[[:space:]=]/, "", name); print name}' "$config" | sort | tr '\n' ' ' | sed 's/ $//')"
template_environments="$(json_value DEPLOY_ENVIRONMENTS | tr ' ' '\n' | sed '/^$/d' | sort | tr '\n' ' ' | sed 's/ $//')"
[[ -n "$config_environments" ]] || error "deployment_environments is empty or not found in platform.auto.tfvars."
[[ "$template_environments" == "$config_environments" ]] || error "templates.json DEPLOY_ENVIRONMENTS ($template_environments) must list exactly the deployment_environments in platform.auto.tfvars ($config_environments)."

mapfile -t approved < <(sed -nE 's/^[[:space:]]*approved_workflows[[:space:]]*=[[:space:]]*\[(.*)\].*$/\1/p' "$config" | tr ',' '\n' | sed -nE 's/^[[:space:]]*"([^"]+)"[[:space:]]*$/\1/p')
for workflow in "${approved[@]}"; do
  repository="${workflow%%/*}"
  path="${workflow#*/}"
  [[ -f "templates/$repository/$path" ]] || error "Approved workflow $workflow has no source at templates/$repository/$path, so it is never published."
done

if ((errors > 0)); then
  echo "$errors problem(s) found."
  exit 1
fi
echo "OK: ${#workflows[@]} workflow file(s); Azure actions only in the approved pipelines, no stored deployment credentials, ${#approved[@]} approved workflow(s) published from templates/, runner group '$runner_group', environments: $config_environments."
