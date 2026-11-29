# platform-workflows

The approved deployment pipelines for `{{ORGANIZATION}}`. Azure trusts these
reusable workflows, and only these, to deploy: every app's deploy identity is
pinned to an OIDC subject that names one of them on `main`. Nobody deploys
from their own machine, a fork, another branch or another CI system, and
there are no deployment secrets to store, leak or revoke.

Its files are published from `templates/platform-workflows` in
[`{{PLATFORM_REPOSITORY}}`](https://github.com/{{PLATFORM_REPOSITORY}}).
Change them there: a change made here is undone by the next publish.

## The posture every deployment gets

| Control | How it is enforced |
|---|---|
| Nothing with a new high or critical finding merges | Branch rules require CodeQL (and Trivy for Terraform) results and the `dependency-review` check on every pull request |
| Nothing with an open high or critical finding deploys | `security-gate`: the commit must be scanned, and main must have no open high or critical code scanning alert |
| Deploy from `main` only | Every Environment (`nonprod`, `training`, `prod`) accepts `main` only, with no admin bypass; the gate refuses any other ref |
| OIDC only, approved pipelines only | The OIDC subject carries `job_workflow_ref`; each federated credential is pinned to this repository's workflow on `main` |
| Private runners only | Backends have public network access off. Jobs run on the `{{DEPLOY_RUNNER_GROUP}}` group, which accepts these workflows only |

A finding accepted as a risk is dismissed in code scanning, with its reason,
and stops blocking. Everything else is fixed first.

## Workflows

| Workflow | Deploys |
|---|---|
| [`deploy-azure-web-app.yml`](.github/workflows/deploy-azure-web-app.yml) | A package to an Azure App Service, with the identity and app name the Environment holds |

## Call it from an app repository

The app repository needs Environments from the platform (`environments` in
its entry in `platform.auto.tfvars`), the deploy identity's variables on each
(the workload's Terraform sets them), and the template's `security.yml`.

```yaml
name: deploy

on:
  push:
    branches: [main]
  workflow_dispatch:

permissions:
  contents: read

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      # Build, then upload the package for the deploy jobs.
      - uses: actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9 # v7.0.2
        with:
          name: api
          path: publish/

  nonprod:
    needs: build
    uses: {{ORGANIZATION}}/platform-workflows/.github/workflows/deploy-azure-web-app.yml@main
    permissions:
      contents: read
      id-token: write
      security-events: read
    with:
      environment: nonprod
      artifact: api

  training:
    needs: nonprod
    uses: {{ORGANIZATION}}/platform-workflows/.github/workflows/deploy-azure-web-app.yml@main
    permissions:
      contents: read
      id-token: write
      security-events: read
    with:
      environment: training
      artifact: api

  prod:
    needs: training # and a platform owner's approval: prod has reviewers
    uses: {{ORGANIZATION}}/platform-workflows/.github/workflows/deploy-azure-web-app.yml@main
    permissions:
      contents: read
      id-token: write
      security-events: read
    with:
      environment: prod
      artifact: api
```

Call it `@main`, never a SHA or a tag: the OIDC subject Azure trusts names
`refs/heads/main`. A Terraform app also passes `scanners: CodeQL Trivy`.
