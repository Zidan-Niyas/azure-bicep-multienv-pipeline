# azure-bicep-multienv-pipeline

Infrastructure as Code for a two-tier Azure VM environment, written in **Bicep** and delivered through **GitHub Actions** to three isolated environments (`dev`, `staging`, `prod`). Authentication uses **OIDC federation**, so no Azure credentials or client secrets are stored in GitHub.

[![ci](https://github.com/Zidan-Niyas/azure-bicep-multienv-pipeline/actions/workflows/github-ci.yaml/badge.svg?event=pull_request)](https://github.com/Zidan-Niyas/azure-bicep-multienv-pipeline/actions/workflows/github-ci.yaml)
[![deploy](https://github.com/Zidan-Niyas/azure-bicep-multienv-pipeline/actions/workflows/deploy.yml/badge.svg)](https://github.com/Zidan-Niyas/azure-bicep-multienv-pipeline/actions/workflows/deploy.yml)

---

## Overview

A single Bicep template (`main.bicep`) provisions the same infrastructure in every environment. Only the parameter files, identities and approval rules differ.

**Highlights**

- One template, three environments, driven by `*.bicepparam` files
- Passwordless CI/CD: GitHub OIDC federated credentials, one Entra app registration per environment
- Least privilege: each identity has Contributor on its own resource group only
- Pull request checks: Bicep lint, build, and `what-if` previews posted as PR comments
- Promotion pipeline: `dev` → `staging` → `prod`, with a manual approval gate on prod
- Trunk-based workflow: `main` is the single source of truth, no long-lived environment branches

---

## Architecture

Each environment deploys the following into its own resource group:

| Resource | Details |
|---|---|
| Virtual network | One per environment, non-overlapping address space |
| Subnets | `web` and `db` |
| Network security group | Shared, attached to both subnets |
| Public IP | Standard SKU, static, attached to the web NIC only |
| Network interfaces | One per VM (the db NIC has no public IP) |
| Availability set | Shared by both VMs (2 fault domains, 5 update domains) |
| Virtual machines | `web` and `db`, Ubuntu 24.04 LTS, managed boot diagnostics |

```mermaid
flowchart LR
    Internet((Internet)) -->|80| PIP[Public IP]
    PIP --> WebNIC[Web NIC]
    subgraph VNet
        subgraph web subnet
            WebNIC --> WebVM[Web VM]
        end
        subgraph db subnet
            DbNIC[DB NIC] --> DbVM[DB VM]
        end
        WebVM -->|5432| DbVM
    end
    NSG{{Shared NSG}} -.- WebNIC
    NSG -.- DbNIC
```

**Network rules (NSG)**

| Priority | Rule | Source | Destination | Port |
|---|---|---|---|---|
| 400 | Allow SSH | configured | web subnet | 22 |
| 410 | Allow HTTP | Internet | web subnet | 80 |
| 420 | Allow DB traffic | web subnet | db subnet | 5432 |
| 430 | Deny all other inbound | any | db subnet | any |

---

## Environments

| Environment | Resource group | Identity | Approval | Parameter file |
|---|---|---|---|---|
| `dev` | `rg-bicep-project-dev` | `github-bicep-dev` | None | `dev.bicepparam` |
| `staging` | `rg-bicep-project-staging` | `github-bicep-staging` | None | `staging.bicepparam` |
| `prod` | `rg-bicep-project-prod` | `github-bicep-prod` | Required reviewers, `main` only | `prod.bicepparam` |

All three share one Azure subscription and are isolated by resource group and by identity. Each environment uses its own address range so the networks can be peered later without conflicts.

---

## CI/CD pipeline

### Pull requests (`ci.yml`)

Triggered by pull requests into `main` that touch Bicep, parameter or workflow files.

1. **lint-and-build**: `az bicep lint` and `az bicep build` validate the template.
2. **what-if-dev** and **what-if-staging**: `az deployment group what-if` previews the changes against each environment and posts the result as a PR comment.

Prod credentials are deliberately not available to PR runs.

### Merge to `main` (`deploy.yml`)

```mermaid
flowchart LR
    A[Merge to main] --> B[Deploy dev]
    B --> C[Deploy staging]
    C --> D[What-if prod]
    D --> E{Manual approval}
    E --> F[Deploy prod]
```

- `dev` and `staging` deploy automatically, in order. A failure in dev stops the pipeline.
- A `what-if` against prod runs first, so the approver can read the planned changes in the run summary.
- The `prod` job pauses until a required reviewer approves it in GitHub.
- A concurrency group queues deployments instead of cancelling them, so a deployment is never interrupted halfway.

Deployments are idempotent: re-running with no template changes results in no changes in Azure.

---

## Authentication and security

**OIDC instead of secrets.** Each environment has a dedicated Microsoft Entra app registration with a federated credential. At runtime:

1. The workflow requests a short-lived OIDC token from GitHub.
2. `azure/login` exchanges it with Entra for an Azure access token.
3. The token is valid for minutes and nothing sensitive is stored.

The federated credential only trusts tokens from this repository for a specific GitHub Environment, for example `repo:Zidan-Niyas/azure-bicep-multienv-pipeline:environment:prod`.

**Controls in place**

- One identity per environment, with Contributor on its own resource group only
- Prod restricted to deploy from `main`, with required reviewers
- Branch protection on `main`: pull request required, CI checks must pass
- VM admin password passed at deploy time from a GitHub Environment secret, marked `@secure()` in Bicep and never committed
- Resource groups are created ahead of time, so the pipeline never needs subscription-level permissions

---

## Repository structure

```
.
├── .github/
│   └── workflows/
│       ├── ci.yml              # PR checks: lint, build, what-if
│       └── deploy.yml          # dev -> staging -> prod
├── main.bicep                  # Infrastructure definition
├── dev.bicepparam
├── staging.bicepparam
├── prod.bicepparam
└── README.md
```

---

## Getting started

### Prerequisites

- An Azure subscription and permission to create resource groups, app registrations and role assignments
- A GitHub repository with Actions enabled
- Azure CLI with Bicep (`az bicep install`)

### One-time setup per environment

1. Create the resource group, for example `rg-bicep-project-dev`.
2. Create an Entra app registration (single tenant, no redirect URI), for example `github-bicep-dev`.
3. Assign it the **Contributor** role on that resource group only.
4. Add a federated credential: scenario *GitHub Actions deploying Azure resources*, entity type *Environment*, environment name matching the GitHub Environment exactly (`dev`, `staging`, `prod`).
5. Create the matching GitHub Environment and add these secrets:

   | Secret | Value |
   |---|---|
   | `AZURE_CLIENT_ID` | Application (client) ID of that environment's app registration |
   | `AZURE_TENANT_ID` | Directory (tenant) ID |
   | `AZURE_SUBSCRIPTION_ID` | Subscription ID |
   | `VM_ADMIN_PASSWORD` | VM admin password for that environment |

6. For `prod`, add required reviewers and restrict deployment branches to `main`.
7. Make sure the `Microsoft.Compute` and `Microsoft.Network` resource providers are registered on the subscription.

### Validating locally

```bash
az bicep lint --file main.bicep
az bicep build --file main.bicep

export ADMIN_PASSWORD='<a strong password>'
az deployment group what-if \
  --resource-group rg-bicep-project-dev \
  --template-file main.bicep \
  --parameters dev.bicepparam
```

---

## Contributing workflow

1. Create a branch from `main`: `git checkout -b feature/<change>`
2. Commit your changes and push the branch.
3. Open a pull request into `main`.
4. Review the CI results and the what-if comments on the PR.
5. After approval and a green CI run, merge. The deploy pipeline promotes the change through the environments.

Direct pushes to `main` are blocked. Rollbacks are done by reverting the commit through a pull request.

---

## Roadmap

- Restrict SSH to an admin IP range through a parameter, and move to SSH key authentication
- Move bootstrap resources (resource groups, identities, role assignments) into their own Bicep deployment
- Add a read-only identity so PR what-if can cover prod safely
- Split into reusable Bicep modules
- Add resource locks and Azure Policy on prod
- Add scheduled drift detection using `what-if`

---

## Tech stack

Azure · Bicep · GitHub Actions · Microsoft Entra ID · OpenID Connect (OIDC) · Azure CLI