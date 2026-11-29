# Inputs are validated by the root module (variables.tf), which knows about
# teams, tiers and the org's plan. This module only builds one repository.

variable "name" {
  description = "Repository name, lower-case kebab-case."
  type        = string
}

variable "description" {
  description = "Why the repository exists. Shown on GitHub."
  type        = string
}

variable "visibility" {
  description = "public, private or internal."
  type        = string
}

variable "topics" {
  description = "Repository topics, for search and grouping."
  type        = list(string)
}

variable "has_issues" {
  description = "Enable GitHub Issues."
  type        = bool
}

variable "has_wiki" {
  description = "Enable the wiki."
  type        = bool
}

variable "has_projects" {
  description = "Enable repository projects."
  type        = bool
}

variable "is_template" {
  description = "Mark the repository as a template, so new repositories can be created from it."
  type        = bool
  default     = false
}

variable "template" {
  description = "Create the repository as a copy of this template repository's files. Only used at creation; null starts from an empty README."
  type = object({
    owner      = string
    repository = string
  })
  default = null
}

variable "branch_rules" {
  description = "The default branch's rules, resolved from the repository's tier and the security gate by the root module. null means no ruleset (an unprotected tier). required_code_scanning is null while the security gate is switched off."
  type = object({
    enforcement                       = string
    required_approving_review_count   = number
    require_code_owner_review         = bool
    dismiss_stale_reviews_on_push     = bool
    require_last_push_approval        = bool
    required_review_thread_resolution = bool
    required_linear_history           = bool
    required_signatures               = bool
    required_status_checks            = list(string)
    required_code_scanning = object({
      tools                     = list(string)
      security_alerts_threshold = string
      alerts_threshold          = string
    })
  })
  default = null
}

variable "team_access" {
  description = "Teams with access, keyed by team name: the team's ID and its API permission (pull, triage, push, maintain or admin)."
  type = map(object({
    team_id    = string
    permission = string
  }))
}

variable "environments" {
  description = "GitHub Environments this repository deploys to, keyed by name: the team IDs that must approve each deployment (empty: none) and a wait timer in minutes. Every one deploys from deployment_branch only."
  type = map(object({
    reviewer_team_ids = list(string)
    wait_timer        = number
  }))
  default = {}
}

variable "deployment_branch" {
  description = "The only branch any Environment accepts a deployment from: the default branch, so everything that deploys has passed its branch rules."
  type        = string
  default     = "main"
}

variable "oidc_subject_claims" {
  description = "Claims that make up the OIDC subject this repository's workflows present to a cloud, e.g. [\"repo\", \"context\", \"job_workflow_ref\"]. null keeps GitHub's default subject."
  type        = list(string)
  default     = null
}
