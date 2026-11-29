# ADR 0007: Deployment security posture

**Status:** Accepted

## Context

Branch rules decide who can change `main`. Nothing yet decided what may reach
an environment, or how. A deployment could start from any branch, sign in with
a stored secret that works from any laptop, and run on GitHub's shared runners,
which reach only public endpoints. Backends are about to lose their public
endpoints, and a finding found after merging could still be deployed.

## Decision

Five controls, in the order they roll out. Each holds even if the one before
it is bypassed.

| # | Control | Enforced by |
|---|---|---|
| 1 | **Security gate.** Nothing with a new high or critical security finding merges or deploys | Every protected tier's ruleset requires code scanning results (CodeQL; Trivy for Terraform) at `high_or_higher` and the `dependency-review` check (`security_gate`). The approved pipeline refuses a commit that wasn't scanned, or a `main` with an open high or critical alert |
| 2 | **Deploy from `main` only**, in every environment (`nonprod`, `training`, `prod`), not just prod, so every environment is scanned and gated | Terraform creates every Environment with one deployment branch, `main`, and no admin bypass (`deployment_environments`). A repository can't deploy until the gate is on and its tier is protected (validation) |
| 3 | **OIDC only, and only from the approved pipeline.** No stored deployment secrets | The OIDC subject carries `job_workflow_ref` (`deployment_identity`); each federated credential is pinned to the app's repository, Environment and `platform-workflows/.github/workflows/deploy-azure-web-app.yml@refs/heads/main`. Nobody can deploy from their own machine or an external CI system. CI refuses Azure actions outside `platform-workflows` and any stored credential; the health check flags credential-shaped secrets daily |
| 4 | **Private runners only.** Backends have public network access off | A VNet-injected GitHub-hosted runner in a group that accepts the approved workflows only (`deployment_runners`); the approved workflow asks for that group. The network itself is the enforcement: shared runners can't reach a private backend |
| 5 | **Key Vault, last.** App settings and secrets move into Key Vault | Repository by repository, because each needs code changes. `terraform-azurerm-web-app` already reads secrets as Key Vault references |

The approved pipelines live in `platform-workflows`, a tier-1 repository that
only platform owners can change, published from `templates/` like the other
templates, so the sandbox org gets its own copy and the change is rehearsed
there first.

## Options considered

| Option | For | Against |
|---|---|---|
| A required status check per repository that runs a scanner and fails on findings | Works on any plan | Each repository can edit its own check; fails on old findings in unrelated pull requests |
| **Code scanning merge protection in the ruleset** *(chosen)* | GitHub compares the pull request with its base, so only new findings block; tool results are required by name, so deleting the workflow blocks the merge instead of passing it | Needs results on `main` before it is switched on |
| Federated credentials on `ref:refs/heads/main` | No org setting | Any workflow on `main`, including one added in a pull request, could deploy |
| **Federated credentials on Environment and `job_workflow_ref`** *(chosen)* | Only the approved workflow, from an Environment that accepts `main`, gets a token Azure accepts | Every deploying repository must opt in to the subject template; the subject changes if the workflow file is renamed |
| Self-hosted runners in a VNet | Any region, any plan | Servers to patch; risky on public repositories |
| **GitHub-hosted runners with Azure private networking** *(chosen)* | GitHub patches the runner; the group restricts which workflows run | Needs GitHub Team or Enterprise Cloud, and an Azure region GitHub supports |

## Consequences

- The gate is built and tested but **switched off** until every managed
  repository reports code scanning on `main` (a ruleset that requires a tool
  holds every pull request whose base has no results). Switching it on is a
  one-line pull request ([setup](../setup.md#deployment-security-posture)).
- A finding accepted as a risk is dismissed in code scanning with its reason,
  and stops blocking. That is the only exception route, and it is recorded.
- Dependency findings block at merge (dependency review). The deploy-time gate
  reads code scanning only: the workflow token can't read Dependabot alerts.
- **Private runners are switched off in this lab**: both orgs are on GitHub
  Free, which has no larger runners and no Azure private networking. The code,
  tests and Azure network are ready for an org on Team or Enterprise Cloud.
- The platform repository's own credentials are the exception to OIDC only: it
  deploys GitHub settings, not Azure resources, and GitHub has no OIDC trust
  for GitHub App tokens. Its keys stay as Environment secrets that only `main`
  can read ([ADR 0001](0001-terraform-with-two-github-apps.md)).
- Terraform repositories already deploy this way: HCP Terraform applies `main`,
  with dynamic (OIDC) credentials. The gate covers them at merge.
- Both Apps need new permissions for Environments, the OIDC template and the
  health check's secret listing (names only, never values).
