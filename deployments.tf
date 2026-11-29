# The org-wide half of the deployment security posture (docs/adr/0007). The
# per-repository half (Environments that accept main only, and each deploying
# repository's opt-in to the OIDC subject below) is in modules/repository.

# OIDC only, and only from the approved pipeline. The subject GitHub signs
# names the repository, its Environment and the reusable workflow that asked
# for the token, e.g.
#   repo:<org>/<repo>:environment:prod:job_workflow_ref:<org>/platform-workflows/.github/workflows/deploy-azure-web-app.yml@refs/heads/main
# A federated credential pinned to that subject refuses a token from any other
# workflow, branch, Environment or repository: nobody can deploy from their own
# machine, a fork or another CI system. There is no secret to steal or revoke.
#
# GitHub applies the org template only to repositories that opt in, so each
# deploying repository opts in too (modules/repository). Setting it here keeps
# the org default the same as what those repositories use.
resource "github_actions_organization_oidc_subject_claim_customization_template" "this" {
  include_claim_keys = var.deployment_identity.oidc_subject_claims
}

# Private runners only. Backends have public network access switched off, so
# GitHub's shared runners can't reach them; deployments run on a GitHub-hosted
# runner joined to an Azure VNet instead. The runner group only accepts jobs
# from the approved workflows, so no other workflow can borrow the private
# network, and the approved workflow asks for this group by name.
#
# Switched off on GitHub Free (no larger runners, no Azure private networking).
# Joining the group to the Azure network configuration is one manual step:
# the provider can't set it yet (docs/setup.md, "Private deployment runners").
resource "github_actions_runner_group" "deploy" {
  count = var.deployment_runners.enabled ? 1 : 0

  name                       = var.deployment_runners.runner_group
  visibility                 = "all"
  allows_public_repositories = true
  restricted_to_workflows    = true
  selected_workflows         = local.approved_workflow_runner
}

resource "github_actions_hosted_runner" "deploy" {
  count = var.deployment_runners.enabled ? 1 : 0

  name            = var.deployment_runners.runner_name
  runner_group_id = github_actions_runner_group.deploy[0].id
  size            = var.deployment_runners.size
  maximum_runners = var.deployment_runners.maximum_runners

  # Private networking uses dynamic IPs; a static public IP can't be combined
  # with a VNet-injected runner group.
  public_ip_enabled = false

  image {
    id     = var.deployment_runners.image_id
    source = "github"
  }
}
