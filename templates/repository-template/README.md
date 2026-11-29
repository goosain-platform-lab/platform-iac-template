# Repository name

One or two sentences: what this repository holds, and who uses it.

| | |
|---|---|
| **Code owners** | `@{{ORGANIZATION}}/{{CODE_OWNERS_TEAM}}`, in [`.github/CODEOWNERS`](.github/CODEOWNERS). Their review is part of every merge |
| **Branch rules** | Set by this repository's `criticality` tier (Settings > Custom properties), from [{{PLATFORM_REPOSITORY}}](https://github.com/{{PLATFORM_REPOSITORY}}) |
| **Security gate** | CodeQL and dependency review: [`.github/workflows/security.yml`](.github/workflows/security.yml). A pull request that introduces a high or critical finding can't merge |
| **Security** | Report vulnerabilities as the organisation's security policy says, never in an issue |

## Getting started

<!-- What someone needs installed, and how to get a working copy running. -->

## Build and test

<!-- The commands. CI runs the same ones: .github/workflows/ci.yml -->

## Deploy

Deployments go through the approved pipeline in
[`{{ORGANIZATION}}/platform-workflows`](https://github.com/{{ORGANIZATION}}/platform-workflows):
from `main` only, to the `nonprod`, `training` and `prod` Environments the
platform creates, with OIDC (no stored credentials) and on the private
runners. Its README has the workflow to add here.

<!-- Where this runs, and anything specific about how it deploys. -->

## After creating this repository

- [ ] Replace the placeholders in this README
- [ ] Replace the "Build and test" step in `.github/workflows/ci.yml`, keeping the job name `build-and-test`
- [ ] Add this repository's languages to the CodeQL matrix in `.github/workflows/security.yml`
- [ ] Add this repository's package ecosystems to `.github/dependabot.yml`
- [ ] Check its description, topics and custom properties
