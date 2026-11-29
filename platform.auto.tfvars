# Shared platform config: identical in every environment, loaded automatically.
# A change here is planned against sandbox AND prod in the same pull request,
# applied to sandbox first, then to prod after approval.
# Only environment identity (which org, which plan) lives in environments/*.tfvars.

organization_settings = {
  # Least privilege: access comes only from team grants. On public repositories
  # everyone can read anyway; on private ones, "read" would open every
  # repository to every member.
  default_repository_permission = "none"

  members_can_create_repositories          = false
  members_can_create_public_repositories   = false
  members_can_create_private_repositories  = false
  members_can_create_internal_repositories = false
  members_can_create_pages                 = false
  members_can_create_public_pages          = false
  members_can_create_private_pages         = false
  members_can_fork_private_repositories    = false

  # Commits made in the web editor carry the author's sign-off, so every change
  # is attributable. Signed commits stay off: see tier-1 below.
  web_commit_signoff_required = true

  has_organization_projects = true
  has_repository_projects   = true
}

actions_policy = {
  # Only GitHub-owned actions plus this explicit list. Every third-party action
  # used under .github/ or templates/ must appear here (CI checks this, see
  # actions.tf). Verified Marketplace creators stay off: each third-party
  # action is reviewed and listed by name.
  allowed_actions      = "selected"
  github_owned_allowed = true
  verified_allowed     = false
  patterns_allowed = [
    "hashicorp/setup-terraform@*",
    "terraform-linters/setup-tflint@*",
    # Used only by the approved deployment pipeline (platform-workflows).
    # scripts/check-deploy-policy.sh fails CI if they appear anywhere else.
    "azure/login@*",
    "azure/webapps-deploy@*",
  ]
  sha_pinning_required             = true
  default_workflow_permissions     = "read"
  can_approve_pull_request_reviews = false
}

# Team names are lower-case kebab-case, so the name and the slug match.
teams = {
  platform-owners = {
    description = "Platform owners and production approvers. Members should be org Owners; membership is managed by hand."
  }
  architects = {
    description = "Architecture review"
  }
  lead-developers = {
    description = "Lead developers: code owners of every repository created from the template"
  }
  developers = {
    description = "Project developers"
  }
  readers = {
    description = "Read-only access to every managed repository"
  }
}

# The role each team gets on every managed repository (GitHub UI names).
# platform-owners has no standing grant: its members are org Owners already.
# Terraform repositories give it maintain with team_access, because GitHub
# counts a code-owner team's approval only when the team itself can write.
default_team_access = {
  architects      = "read"
  lead-developers = "maintain"
  developers      = "write"
  readers         = "read"
}

# --- Classification ----------------------------------------------------------
# Every managed repository carries these properties. GitHub shows them on the
# repository and lets you filter by them (props.criticality:tier-1). Values are
# lower-case kebab-case, like every other name you see in GitHub.

custom_properties = {
  criticality = {
    description    = "Criticality tier. Selects the branch rules the repository gets."
    allowed_values = ["tier-1", "tier-2", "tier-3", "experimental"]
    required       = true
    editable_by    = "org" # a repository must not be able to lower its own tier
  }
  lifecycle = {
    description    = "Lifecycle stage. Keeps dormant and migrating repositories out of active-estate reporting."
    allowed_values = ["active", "maintenance", "migrating", "retiring"]
    required       = true
  }
  data-classification = {
    description    = "Information classification of what the repository holds."
    allowed_values = ["public", "internal", "confidential", "restricted"]
    required       = true
  }
  contains-personal-data = {
    description    = "Whether the repository holds personal data. unknown is a finding to resolve, not an answer."
    allowed_values = ["yes", "no", "unknown"]
    required       = true
  }
  technical-owner = {
    description = "Slug of the team that owns the repository: the escalation route."
    value_type  = "string"
    required    = true
    editable_by = "org-and-repo" # repository admins keep it current
  }
  migrated-from = {
    description = "Source of a migrated repository, e.g. an Azure DevOps organisation/project."
    value_type  = "string"
    # Switched off until the first migration wave: validated and tested, never
    # sent to GitHub. Switching it on is a one-line pull request.
    enabled = false
  }
}

# Values every repository gets unless it sets its own.
default_repository_properties = {
  lifecycle = "active"
}

# --- Branch rules per tier ---------------------------------------------------
# Every repository's default branch gets its tier's rules. A repository may ask
# for more (approvals, extra checks) but never for less: to need less, change
# its tier. All tiers keep squash-only merges, no force-push and no deletion,
# and only org owners may bypass, through a pull request.

tier_policies = {
  # Critical, customer-facing systems.
  tier-1 = {
    required_approving_review_count   = 2
    require_code_owner_review         = true
    dismiss_stale_reviews_on_push     = true
    required_review_thread_resolution = true
    required_linear_history           = true
    # Off until there is a signing-key policy: without one nobody can sign,
    # and every change to a tier-1 repository would be blocked.
    required_signatures = false
    # The job name in the template's CI, so repositories created from the
    # template report it from their first pull request.
    required_status_checks = ["build-and-test"]
  }

  # Business systems.
  tier-2 = {
    required_approving_review_count   = 2
    require_code_owner_review         = true
    dismiss_stale_reviews_on_push     = true
    required_review_thread_resolution = true
    required_status_checks            = ["build-and-test"]
  }

  # Internal tooling, samples and templates.
  tier-3 = {
    required_approving_review_count   = 2
    require_code_owner_review         = true
    dismiss_stale_reviews_on_push     = false
    required_review_thread_resolution = false
  }

  # Throwaway experiments: no ruleset at all. Nothing that ships lives here.
  experimental = {
    protected = false
  }
}

# --- Deployment security posture ---------------------------------------------
# Four controls (docs/adr/0007-deployment-security-posture.md):
#   1. security_gate            nothing with a new high or critical finding merges
#   2. deployment_environments  every environment deploys from main only
#   3. deployment_identity      OIDC only, and only from the approved pipeline
#   4. deployment_runners       deployments run on private runners only
# Moving app settings and secrets into Key Vault comes last, repository by
# repository, because it needs code changes (terraform-azurerm-web-app
# already reads its secrets as Key Vault references).

security_gate = {
  # Off until every managed repository reports code scanning on main: the
  # code scanning rule holds a pull request whose base branch has no results
  # yet. Merge the security workflow everywhere first, then switch this on in
  # a one-line pull request (docs/setup.md, "Switching on the security gate").
  enabled = false

  # A pull request that introduces a high or critical security alert can't
  # merge. Code quality alerts (not security) don't block.
  security_alerts_threshold = "high_or_higher"
  alerts_threshold          = "none"

  # Every repository runs CodeQL, on its workflows at least. A repository adds
  # the scanners its stack needs with code_scanning_tools (Terraform: Trivy).
  code_scanning_tools = ["CodeQL"]

  # Fails a pull request that adds a dependency with a known high or critical
  # vulnerability. The job is in every template's security workflow.
  required_status_checks = ["dependency-review"]
}

# The environments a repository may deploy to. Each accepts deployments from
# main only, so everything that deploys has passed the security gate, and
# repository admins can't skip its rules. A repository names the ones it uses
# with environments = [...]; it needs a protected tier and the gate on.
deployment_environments = {
  nonprod  = {}
  training = {}
  prod     = { reviewer_teams = ["platform-owners"] }
}

# Azure trusts a deployment only from the approved pipeline: the OIDC subject
# names the repository, its Environment and the reusable workflow that asked
# for the token. Federated credentials are pinned to the subjects in the
# deployments output. There are no deployment secrets to store or revoke.
deployment_identity = {
  oidc_subject_claims = ["repo", "context", "job_workflow_ref"]
  approved_workflows  = ["platform-workflows/.github/workflows/deploy-azure-web-app.yml"]
}

# Deployments run on private runners only: a VNet-injected GitHub-hosted
# runner in a group only the approved workflows can use. Off in this lab:
# both orgs are on GitHub Free, which has no larger runners and no Azure
# private networking. The Azure side is in ai-landing-zone-lab
# (github_runner_network); docs/setup.md has the switch-on steps.
deployment_runners = {
  enabled         = false
  runner_group    = "private-deploy-runners"
  runner_name     = "private-deploy-ubuntu"
  image_id        = "2306" # Ubuntu 24.04, GitHub-owned
  size            = "2-core"
  maximum_runners = 4
}

# --- Repositories ------------------------------------------------------------
# New repositories start from a template (see templates/ and docs/templates.md):
#   repository-template        applications: lead developers are the code owners
#   terraform-module-template  Terraform: platform owners are the code owners, so
#                              give them a role with team_access, as below

repositories = {
  terraform-azurerm-ai-stt = {
    description = "Terraform module: secretless real-time speech-to-text and translation workload on Azure"
    template    = "repository-template"
    topics      = ["terraform", "terraform-module", "azure", "speech-to-text", "secretless"]
    properties = {
      criticality            = "tier-3"
      data-classification    = "public"
      contains-personal-data = "no"
      technical-owner        = "platform-owners"
    }
    # Platform owners are the code owners and approve every change.
    team_access = { platform-owners = "maintain" }

    # Terraform: Trivy scans the configuration, alongside CodeQL.
    code_scanning_tools = ["Trivy"]
  }

  terraform-azurerm-ai-stt-batch = {
    description = "Terraform module: secretless speech batch pipeline (Service Bus, Functions, SQL, Azure OpenAI) on Azure"
    template    = "repository-template"
    topics      = ["terraform", "terraform-module", "azure", "speech-to-text", "secretless"]
    properties = {
      criticality            = "tier-3"
      data-classification    = "public"
      contains-personal-data = "no"
      technical-owner        = "platform-owners"
    }
    # Platform owners are the code owners and approve every change.
    team_access = { platform-owners = "maintain" }

    # Terraform: Trivy scans the configuration, alongside CodeQL.
    code_scanning_tools = ["Trivy"]
  }

  ai-landing-zone-lab = {
    description = "Azure AI application landing zone in Terraform: governed private spoke hosting RAG and speech workloads"
    template    = "repository-template"
    topics      = ["terraform", "azure", "landing-zone", "azure-openai", "secretless"]
    properties = {
      criticality            = "tier-3"
      data-classification    = "public"
      contains-personal-data = "no"
      technical-owner        = "platform-owners"
    }
    # Platform owners are the code owners and approve every change.
    team_access = { platform-owners = "maintain" }

    # Terraform: Trivy scans the configuration, alongside CodeQL.
    code_scanning_tools = ["Trivy"]
  }

  terraform-azurerm-aks = {
    description = "Terraform module: private, secretless AKS with workload identity, Cilium and Flux GitOps"
    template    = "repository-template"
    topics      = ["terraform", "terraform-module", "azure", "kubernetes", "aks", "gitops"]
    properties = {
      criticality            = "tier-3"
      data-classification    = "public"
      contains-personal-data = "no"
      technical-owner        = "platform-owners"
    }
    # Platform owners are the code owners and approve every change.
    team_access = { platform-owners = "maintain" }

    # Terraform: Trivy scans the configuration, alongside CodeQL.
    code_scanning_tools = ["Trivy"]
  }

  terraform-azurerm-web-app = {
    description = "Terraform module: two-tier Azure web app (front end and API) with Key Vault references, no basic auth, and a deploy identity limited to its own sites and main branch"
    template    = "terraform-module-template"
    topics      = ["terraform", "terraform-module", "azure", "app-service", "github-actions", "secretless"]
    properties = {
      criticality            = "tier-3"
      data-classification    = "public"
      contains-personal-data = "no"
      technical-owner        = "platform-owners"
    }
    # Platform owners are the code owners and approve every change.
    team_access = { platform-owners = "maintain" }

    # Terraform: Trivy scans the configuration, alongside CodeQL.
    code_scanning_tools = ["Trivy"]
  }

  repository-template = {
    description = "Starting point for new repositories. Its files are published from templates/ in the platform repository; change them there"
    topics      = ["platform", "template"]
    is_template = true
    properties = {
      criticality            = "tier-3"
      data-classification    = "public"
      contains-personal-data = "no"
      technical-owner        = "platform-owners"
    }
  }

  terraform-module-template = {
    description = "Starting point for Terraform repositories, code-owned by the platform owners. Its files are published from templates/ in the platform repository; change them there"
    topics      = ["platform", "template", "terraform"]
    is_template = true
    properties = {
      criticality            = "tier-3"
      data-classification    = "public"
      contains-personal-data = "no"
      technical-owner        = "platform-owners"
    }
    team_access         = { platform-owners = "maintain" }
    code_scanning_tools = ["Trivy"]
  }

  # The approved deployment pipelines: the only workflows a cloud trusts and
  # the private runners accept. Tier-1, and only platform owners can change
  # them. Its files are published from templates/platform-workflows.
  platform-workflows = {
    description = "Approved deployment pipelines: the only reusable workflows allowed to deploy. Its files are published from templates/ in the platform repository; change them there"
    topics      = ["platform", "github-actions", "reusable-workflows", "oidc"]
    properties = {
      criticality            = "tier-1"
      data-classification    = "public"
      contains-personal-data = "no"
      technical-owner        = "platform-owners"
    }
    # Platform owners own it; everyone else can read and call it, not change it.
    team_access = {
      platform-owners = "maintain"
      lead-developers = "read"
      developers      = "read"
    }
  }
}
