# Setup

One-time setup, about 45 minutes. Commands are Windows PowerShell, run from the
repository folder unless a step says otherwise.

**You need:** Terraform (this repo pins 1.16.5 in `.terraform-version`), the GitHub
CLI signed in as the account that owns both orgs (check with `gh auth status`), and
a free HCP Terraform account.

**Placeholders:** `<your-org>` is your prod GitHub org (the one in
`environments/prod.tfvars`), `<your-hcp-org>` your HCP Terraform organization,
`<owner>` the prefix for your GitHub App names, and `<your-github-user>` the
account that approves prod.

## 1. Put the code in the control repository

The control repository must be **public**. On GitHub Free, Environments only work
on public repositories, and the Environments are what hold the writer key and the
prod approval gate. The repository contains no secrets.

```powershell
$org = '<your-org>'

# If you created it private earlier, make it public:
gh repo edit "$org/platform-iac-template" --visibility public --accept-visibility-change-consequences

# Clone it (skip if you already have it), then copy the template files in.
gh repo clone "$org/platform-iac-template"
cd platform-iac-template

# Record provider checksums for Windows, Linux (CI) and Mac, then push.
terraform providers lock -platform=windows_amd64 -platform=linux_amd64 -platform=darwin_arm64
git add -A
git commit -m "Platform template: initial import [skip ci]"
git push origin main
```

`[skip ci]` stops the apply workflow running before its secrets exist. If the
template was already pushed without `.terraform.lock.hcl`, run the
`terraform providers lock` line on a branch and open a pull request with the file
instead; the plan jobs stop with a clear message until it exists.

Optional: mark the repository as a template with
`gh api -X PATCH "repos/$org/platform-iac-template" -F is_template=true`.

## 2. Create the sandbox org

Open <https://github.com/account/organizations/new?plan=free> and create
`<your-org>-sandbox` on the Free plan (the name in `environments/sandbox.tfvars`).
It mirrors prod; every change lands here first.

## 3. HCP Terraform

1. Sign in at <https://app.terraform.io> and create an organization. Any unique
   name works; it is `<your-hcp-org>` below.
2. **Settings > API tokens > Team tokens > Create a team token.** Team: `owners`.
   Expiry: 90 days. Copy the token; it is shown once.

The bootstrap script creates the two workspaces. Don't create them by hand.

## 4. Two GitHub Apps: reader and writer

Create both under **`<your-org>` > Settings > Developer settings > GitHub Apps >
New GitHub App**.

| Setting | Reader | Writer |
|---|---|---|
| Name (unique across GitHub) | `<owner>-platform-reader` | `<owner>-platform-writer` |
| Homepage URL | the repository URL | the repository URL |
| Webhook > Active | unticked | unticked |
| Repository > Actions | Read-only, to read Environments and each repository's OIDC subject template | Read and write, to set each deploying repository's OIDC subject template |
| Repository > Administration | Read-only | Read and write |
| Repository > Contents | No access | Read-only, to create repositories from the template |
| Repository > Custom properties | No access | Read and write, to set each repository's values |
| Repository > Environments | Read-only, for the health check to list environment secret names | No access |
| Repository > Metadata | Read-only | Read-only |
| Repository > Secrets | Read-only, for the health check to list secret names (never values) | No access |
| Organization > Administration | Read-only | Read and write |
| Organization > Custom properties | Read-only | Admin, to define the properties |
| Organization > Members | Read-only | Read and write |
| Organization > Secrets | Read-only, for the health check to list org secret names | No access |
| Where can it be installed? | Any account | Any account |

Keep the names in this pattern: the health check works out the writer's name
from the reader's. It also checks every morning that both Apps hold exactly
these permissions ([health.md](health.md)).

"Any account" is needed to install the App on the sandbox org as well. It only
means other accounts *could* install it on their own orgs; it gives nobody access
to yours.

For each App:

1. Copy the **Client ID** from its General page.
2. **Generate a private key.** Move the downloaded `.pem` to `$HOME\keys\`, outside
   the repository. (`.gitignore` blocks `*.pem` anyway.)
3. **Install App** on **both** orgs, with **All repositories** (the writer must be
   able to reach repositories it creates).

## 5. Run the bootstrap script

It checks everything first and changes nothing without `-Apply`.

```powershell
$params = @{
    Repository          = '<your-org>/platform-iac-template'
    TfCloudOrganization = '<your-hcp-org>'
    ReaderClientId      = '<reader client ID>'
    WriterClientId      = '<writer client ID>'
    ReaderKeyPath       = "$HOME\keys\<owner>-platform-reader.pem"
    WriterKeyPath       = "$HOME\keys\<owner>-platform-writer.pem"
    Approver            = '<your-github-user>'
}
.\scripts\Initialize-ControlRepo.ps1 @params          # dry run: read the [PLAN] lines
.\scripts\Initialize-ControlRepo.ps1 @params -Apply   # make the changes
```

It prompts for the HCP token and the billing email. If Windows refuses to run the
script, allow local scripts for this session first:
`Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass`.

## 6. First pull request

```powershell
git switch -c first-change
# make any small change, e.g. add a topic to demo-api in platform.auto.tfvars
git commit -am "Add a topic to demo-api"
git push -u origin first-change
gh pr create --fill
```

1. Wait for **checks**, **plan (sandbox)** and **plan (prod)**. Each plan posts a
   comment. The first one shows roughly `1 to import, 51 to add` (52 to add in
   prod): the org settings are adopted, everything else is created.
2. Merge. Working alone you can't approve your own PR, so use **Merge without
   waiting for requirements to be met** (org owners may bypass, but only through a PR).
3. **Actions > terraform-apply:** sandbox applies, then prod waits. Click
   **Review deployments > Approve**.

## 7. Confirm it converged

Run **Actions > terraform-drift > Run workflow**. Both jobs should report no drift.
If an attribute shows up again right after an apply, that is a provider quirk:
add it to `ignore_changes` with a comment saying why (see "Provider quirks" in
[controls.md](controls.md)).

## 8. Settings GitHub has no API for

In **both** orgs:

- **Settings > Authentication security > Require two-factor authentication.**
- **Settings > Member privileges:** untick repository deletion and transfer, and
  repository visibility change. Set **Deploy keys** to Disabled.
- **Settings > Actions > General:** require approval for fork pull request
  workflows from all external contributors.
- **Teams > platform-owners > Add a member:** add yourself (and anyone else who
  approves prod). Members should be org Owners.
- **Teams > lead-developers > Add a member:** add yourself. They are the code
  owners of every repository created from the template.

Then run **Actions > platform-health > Run workflow**. It checks all of these,
and every morning from then on ([health.md](health.md)).

## 8b. Publish the templates

Once the first apply has created `repository-template` in both orgs, publish its
files, sandbox first ([templates.md](templates.md)):

```powershell
gh auth refresh --scopes workflow
.\scripts\Publish-Templates.ps1 -Environment sandbox -Apply   # merge the PR it opens
.\scripts\Publish-Templates.ps1 -Environment prod -Apply      # then this one
```

## 9. Prove drift detection works

1. In the sandbox org, open **demo-api > Settings > General** and, under
   **Features**, tick **Wikis**.
2. Run **terraform-drift**. An issue **Drift detected: sandbox** opens, with the plan
   showing the change.
3. Run **terraform-apply** (approve prod when asked; prod has no changes). The
   setting is switched back off.
4. Run **terraform-drift** again. The issue closes itself.

That loop (break it by hand, watch it get caught, put it back from code) is the
demonstration worth being able to walk through in an interview.

## 10. If another Terraform setup managed these orgs before

- **Do not run `terraform destroy` on the old setup.** Destroying a
  `github_organization_settings` resource makes the provider overwrite the org's
  billing email with `email@example.com`, and its repositories would be deleted.
- If the old code is in a GitHub repository, disable its workflows or archive the
  repository, or its applies and drift checks keep running against the same org.
- Delete repositories you no longer want in the GitHub UI, then delete the old
  setup's local `terraform.tfstate*` files.

## Upgrading a lab set up before classification and tiers

If your lab predates custom properties, tier rules, templates and the health
check, do these **before merging** the pull request that brings them:

1. **Give both Apps the new permissions** from the table in step 4: the reader
   gets Organization > Custom properties: Read-only; the writer gets Contents:
   Read-only, Repository > Custom properties: Read and write, and
   Organization > Custom properties: Admin.
2. **Accept the update in both orgs:** Settings > GitHub Apps > each App >
   Review request > Accept. Until then the Apps keep their old permissions, and
   the apply fails creating the properties.
3. Merge, and approve prod. Expect roughly `28 to add, 3 to change` in each
   environment: the property schema and every repository's values, the
   `repository-template` repository, the existing rulesets moved to their tier's
   rules, and the org settings (base permission `none`, web sign-off).
4. Do step 8's new settings, publish the templates (step 8b), and run
   **platform-health** once.

## Deployment security posture

What it is and why: [ADR 0007](adr/0007-deployment-security-posture.md) and
[controls](controls.md#deployments). Upgrading a lab set up before it, in this
order. Each step is safe on its own; the gate is switched on last, once every
repository can satisfy it.

1. **Give both Apps the new permissions** from the table in step 4: Actions,
   Environments and Secrets for the reader (Read-only, plus Organization >
   Secrets); Actions (Read and write) for the writer. **Accept the update in
   both orgs** (Settings > GitHub Apps > each App > Review request). Until
   then the health check reports them missing, and the first repository that
   deploys can't be planned (its Environments and OIDC template need them).
2. **Merge the pull request** and approve prod. Each environment gains the
   `platform-workflows` repository (tier-1, platform owners only), its team
   grants and property values, and the org's OIDC subject template. The
   security gate and private runners stay off: no existing ruleset changes.
3. **Publish the templates**, sandbox first (step 8b): the security workflow
   in `repository-template` and `terraform-module-template`, and the approved
   pipeline in `platform-workflows`.
4. **Add the security workflow to every existing repository.** Templates only
   seed new repositories, so each existing one gets `.github/workflows/security.yml`
   by pull request (the Terraform repositories use the
   `terraform-module-template` copy). Merge them, and check that each one's
   **Security > Code scanning** shows CodeQL (and Trivy) results for `main`.
5. **Switch on the gate**, in one pull request:
   - `security_gate.enabled = true` in `platform.auto.tfvars`. The plan shows
     every protected repository's ruleset gaining the code scanning rule and
     the `dependency-review` check.
   - In `scripts/platform-health.json`, add `code_scanning` to
     `platformRepository.mainBranch.rules` and `dependency-review` to its
     `checks`.
   - After merging, gate this repository too:
     `.\scripts\Initialize-ControlRepo.ps1 <same parameters as step 5> -SecurityGate -Apply`.
6. **Prove it.** In a sandbox repository, open a draft pull request with two
   deliberate critical findings, then close it unmerged and delete its branch:
   - a workflow on `pull_request_target` that checks out
     `${{ github.event.pull_request.head.sha }}` and runs `npm ci` (CodeQL:
     "Checkout of untrusted code in a privileged context", critical). The
     workflow can't run from the branch: that event only runs workflows from `main`;
   - an `azurerm_network_security_rule` allowing port 22 inbound from `*`
     (Trivy: critical).

   The merge box says code scanning found problems and the merge is blocked.
   (A plain `${{ github.event.issue.title }}` in a `run:` step wasn't flagged
   when tested, so don't rely on it as the example.)

### A repository that deploys

Give its entry the environments it deploys to:

```hcl
notes-api = {
  description  = "Notes API"
  template     = "repository-template"
  environments = ["nonprod", "training", "prod"]
  properties = { ... }
}
```

The plan creates each Environment (deploys from `main` only, no admin bypass,
prod waits for a platform owner) and opts the repository in to the OIDC
subject. `terraform output deployments` lists the subject to pin each
environment's federated credential to; `terraform-azurerm-web-app` builds the
same subject itself. The repository then deploys by calling the approved
pipeline ([platform-workflows](../templates/platform-workflows/README.md)).
Validation refuses `environments` while the gate is off or in the
`experimental` tier: nothing ungated deploys.

### Private deployment runners

Needs GitHub Team or Enterprise Cloud on the org (Azure private networking and
larger runners aren't on Free), and an Azure region GitHub supports for it.

1. Build the network: `ai-landing-zone-lab` with `github_runner_network` set
   creates the delegated subnet and the `GitHub.Network/networkSettings`
   resource. Its output is the GitHub ID for step 2.
2. Org Settings > Hosted compute networking > New network configuration >
   Azure private network, with that ID.
3. Give both Apps Organization > Self-hosted runners (reader Read-only, writer
   Read and write), and accept the update in each org.
4. In `environments/<env>.tfvars` set `github_plan = "team"`; in
   `platform.auto.tfvars` set `deployment_runners.enabled = true`. Merge: the
   plan creates the runner group (approved workflows only) and its runner.
5. Join the group to the network configuration, the one step the provider
   can't do yet: Org Settings > Actions > Runner groups > `private-deploy-runners`
   > Network configuration. Then set `deployments.runnerGroup` to
   `private-deploy-runners` in `scripts/platform-health.json`, so the daily
   check confirms the group stays on the private network.

## Troubleshooting

| Message | Meaning and fix |
|---|---|
| Health check: Unknown, "GitHub refused (HTTP 403) ... (asks for secrets=read)" | The reader App lacks that permission. GitHub names it; add it (step 4) and accept the update in each org |
| `Failed to create token for "<org>"` / Not Found | The App isn't installed on that org. Install it (step 4.3). |
| `Resource not accessible by integration` (403) | The App lacks a permission. Compare with the table in step 4, and check that each org accepted the last permission update (Settings > GitHub Apps). The health check names the missing permission. |
| `Terraform failed to find workspace` | Bootstrap step 1 wasn't applied, or `TF_CLOUD_ORGANIZATION` is wrong. |
| `Error acquiring the state lock` | Another run holds the lock. Wait, or unlock it in HCP (workspace > Settings > Locking). |
| `.terraform.lock.hcl is missing` | Run the `terraform providers lock` command from step 1 and commit the file. |
| The same change appears after every apply | A provider quirk: add the attribute to `ignore_changes`, with the reason. |
| HCP token expiring (emails at 30 and 7 days) | Create a new team token and re-run the bootstrap script with `-Apply`. |
| Drift job stopped running | GitHub pauses scheduled workflows in public repos after 60 days without activity. Re-enable it under Actions. |
| A pull request waits on "Code scanning results" | A required tool has no results for it or for `main`. Check the repository's security workflow ran; until it has run on `main` once, an org owner can merge through the bypass |
| Deployment: `AADSTS700213: No matching federated identity record found` | The OIDC subject doesn't match the credential. Compare the subject in `terraform output deployments` with the federated credential, and check the caller uses the approved pipeline `@main` from its Environment |
