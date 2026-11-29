output "repositories" {
  description = "Each managed repository: URL, visibility, tier, effective team permissions and protections."
  value = {
    for name, repo in module.repository : name => {
      url         = repo.html_url
      visibility  = repo.visibility
      tier        = local.repository_tier[name]
      team_access = repo.team_access
      protection  = repo.protection
    }
  }
}

output "classification" {
  description = "Each managed repository's custom property values, as sent to GitHub."
  value = {
    for repo, properties in local.repository_properties : repo => {
      for property, value in properties : property => value if var.custom_properties[property].enabled
    }
  }
}

output "switched_off" {
  description = "Configured but switched off: validated and tested like everything else, never sent to GitHub."
  value = {
    custom_properties  = sort([for name, property in var.custom_properties : name if !property.enabled])
    security_gate      = !var.security_gate.enabled
    deployment_runners = !var.deployment_runners.enabled
  }
}

output "deployments" {
  description = "What may deploy, and how a cloud recognises it: each deploying repository's Environments, and the OIDC subject to pin each federated credential to (repository/environment/workflow => subject)."
  value = {
    branch             = local.deployment_branch
    approved_workflows = local.approved_workflow_refs
    runner_group       = var.deployment_runners.enabled ? var.deployment_runners.runner_group : null
    environments       = { for repo in local.deploying_repositories : repo => var.repositories[repo].environments }
    oidc_subjects      = local.deployment_oidc_subjects
  }
}

output "teams" {
  description = "Managed teams and their slugs. Reference a team in CODEOWNERS as @<org>/<slug>."
  value       = { for name, team in github_team.this : name => team.slug }
}
