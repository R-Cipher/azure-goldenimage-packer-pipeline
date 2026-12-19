# Azure Golden Image Packer Pipeline

[![Microsoft Azure](https://img.shields.io/badge/Microsoft_Azure-0078D4?style=flat&logo=microsoftazure&logoColor=white)](https://azure.microsoft.com/)
[![Terraform](https://img.shields.io/badge/Terraform-7B42BC?style=flat&logo=terraform&logoColor=white)](https://www.terraform.io/)
[![Packer](https://img.shields.io/badge/HashiCorp_Packer-1.10.0-02A8EF?style=flat&logo=packer&logoColor=white)](https://developer.hashicorp.com/packer)
[![GitHub Actions](https://img.shields.io/badge/GitHub_Actions-2088FF?style=flat&logo=githubactions&logoColor=white)](https://github.com/features/actions)
[![Red Hat Enterprise Linux](https://img.shields.io/badge/RHEL_10-EE0000?style=flat&logo=redhat&logoColor=white)](https://www.redhat.com/en/technologies/linux-platforms/enterprise-linux)

**Author:** Romy Francis ([@R-Cipher](https://github.com/R-Cipher))

**Walkthrough:** [Watch me walkthrough this lab](https://www.loom.com/share/2c93d68082a547318f2fa0c7ad3eb108)

An Azure image-engineering pipeline that uses Terraform to provision a Shared Image Gallery and a scoped Packer service principal, then uses HashiCorp Packer to build a RHEL 10 Gen2 image with CIS Level 1-inspired hardening. GitHub Actions validates and builds the image on a schedule or by manual dispatch, publishes it to Azure Compute Gallery, and uploads the Packer manifest as an artifact.

## At a Glance

| Area | Implementation |
|---|---|
| Infrastructure as code | Terraform with AzureRM `~> 5.0.0` and AzureAD `~> 3.1.0` |
| Image builder | HashiCorp Packer with the Azure plugin `~> 2.0` |
| Source image | Red Hat Enterprise Linux 10, `10-lvm-gen2`, latest version |
| Hardening | SELinux, SSH, password policy, auditd, firewalld, network sysctl settings, and service reduction |
| Image distribution | Azure Compute Gallery image definition `rhel-10-cis`, replicated to East US and West US |
| Automation | GitHub Actions schedule (Sunday at 02:00 UTC) or `workflow_dispatch` |
| Evidence | Packer manifest uploaded as a GitHub Actions artifact for 90 days |
| Authentication | Azure CLI authentication for Packer; GitHub Actions receives values from repository secrets |

## Table of Contents

1. [Objective and Business Problem](#1-objective-and-business-problem)
2. [Architecture](#2-architecture)
3. [Key Concepts](#3-key-concepts)
4. [Design Decisions](#4-design-decisions)
5. [Prerequisites](#5-prerequisites)
6. [Repository Structure](#6-repository-structure)
7. [Local Deployment and Validation](#7-local-deployment-and-validation)
8. [GitHub Actions Manual Testing](#8-github-actions-manual-testing)
9. [Image Validation](#9-image-validation)
10. [Troubleshooting](#10-troubleshooting)
11. [Cleanup](#11-cleanup)
12. [Security Notes](#12-security-notes)
13. [Key Takeaways](#13-key-takeaways)

## 1. Objective and Business Problem

Teams that provision virtual machines independently often produce configuration drift, inconsistent security settings, and slow remediation. This project creates a repeatable golden-image path:

- Terraform provisions the image distribution boundary and the identity used by Packer.
- Packer starts from a known RHEL 10 Gen2 marketplace image.
- Shell provisioners apply baseline hardening and remove machine-specific state before capture.
- Azure Compute Gallery provides a versioned image definition that can be consumed by downstream VM deployments.
- GitHub Actions provides a repeatable validation and build entry point without requiring a permanently running build server.

The repository demonstrates the image lifecycle and delivery controls; it does not deploy application workloads from the resulting image.

## 2. Architecture

```mermaid
flowchart LR
    operator["Operator"] --> terraform["Terraform<br/>infra/"]
    terraform --> rg["Azure resource group"]
    terraform --> gallery["Azure Compute Gallery"]
    terraform --> identity["Packer service principal<br/>Contributor on resource group"]

    workflow["GitHub Actions<br/>scheduled or manual"] --> validate["Packer validate"]
    workflow --> build["Packer build"]
    identity --> build
    build --> source["RHEL 10<br/>10-lvm-gen2"]
    source --> harden["Hardening scripts"]
    harden --> cleanup["Cleanup before capture"]
    cleanup --> version["Gallery image version"]
    version --> consumers["Downstream VM deployments"]
    build --> manifest["manifest.json<br/>Actions artifact"]
```

### Build flow

1. Terraform creates the resource group, gallery, RHEL image definition, and Packer service principal.
2. Packer authenticates with Azure CLI credentials and creates a temporary build VM.
3. The build installs required packages, runs `hardening.sh`, and runs `cleanup.sh`.
4. Packer captures the result as a managed image and publishes a version to the Azure Compute Gallery.
5. The manifest records the build artifact metadata and is retained by GitHub Actions for 90 days.

## 3. Key Concepts

- **Golden image:** A preconfigured VM image used as a consistent starting point for later deployments.
- **Azure Compute Gallery:** Azure's versioned image distribution service; this configuration replicates versions to East US and West US.
- **Packer provisioner:** The shell steps that transform the marketplace image before capture.
- **CIS Level 1-inspired hardening:** Practical baseline controls implemented in the repository; this is not a claim of formal CIS certification.
- **Image immutability:** Consumers deploy a published version rather than modifying every VM independently.
- **Build-time versus first-boot state:** Cleanup removes SSH host keys, cloud-init state, caches, history, and machine identity so each deployed VM can initialize independently.

## 4. Design Decisions

| Decision | Rationale |
|---|---|
| Use Terraform for shared Azure resources | Makes the gallery, image definition, and identity repeatable and reviewable |
| Use Packer for image contents | Separates OS configuration from Azure resource provisioning |
| Use RHEL 10 Gen2 | Aligns the baseline with a current enterprise Linux marketplace image and modern VM generation |
| Use Azure CLI authentication in the Packer source | Keeps the Packer template compatible with an operator or CI identity already authenticated to Azure |
| Replicate to two regions | Improves regional availability for future VM consumers |
| Keep validation separate from build | Allows syntax and variable checks to fail before an image build starts |
| Store build output as a manifest artifact | Provides lightweight evidence of the image artifact and build run |

## 5. Prerequisites

- An Azure subscription with permission to create:
  - a resource group, Azure Compute Gallery, and gallery image definition;
  - an Entra ID application/service principal and service-principal credential;
  - the required role assignment at the image resource-group scope.
- Terraform installed and available on `PATH`.
- Azure CLI installed and authenticated with `az login`.
- HashiCorp Packer 1.10.0 or a compatible 1.x release.
- Access to the RHEL 10 marketplace image in the target subscription and regions.
- For GitHub Actions:
  - an `AZURE_CREDENTIALS` repository secret containing the JSON expected by `azure/login`;
  - `AZURE_SUBSCRIPTION_ID` and `AZURE_RESOURCE_GROUP` repository secrets;
  - permission for the workflow identity to create the temporary build VM and publish the gallery image.

Do not commit credentials, Terraform state, generated plans, or local variable files.

## 6. Repository Structure

```text
.
├── .github/
│   └── workflows/
│       └── build-golden-image.yml  # Scheduled and manual Packer pipeline
├── infra/
│   ├── main.tf                     # Resource group, gallery, image, and Packer identity
│   ├── providers.tf                # AzureRM and AzureAD providers
│   ├── variables.tf                # Name, region, and tag inputs
│   ├── outputs.tf                  # Resource and identity outputs
│   └── terraform.tfvars            # Local deployment values
└── packer/
    ├── rhel10.pkr.hcl              # Azure builder and image pipeline
    ├── variables.pkrvars.hcl       # Local Packer inputs
    └── scripts/
        ├── hardening.sh            # RHEL baseline hardening
        └── cleanup.sh              # Pre-capture cleanup
```

Generated Terraform state and Packer output are intentionally ignored by Git.

## 7. Local Deployment and Validation

Run Terraform commands from `infra/`:

```bash
cd infra
az login
az account set --subscription "<subscription-id>"

terraform init
terraform fmt -check
terraform validate
terraform plan -var-file="terraform.tfvars"
terraform apply -var-file="terraform.tfvars"
```

Review the plan before applying. Capture the outputs needed by the local Packer run:

```bash
terraform output
```

Run Packer commands from `packer/`:

```bash
cd ../packer
packer init rhel10.pkr.hcl
PKR_VAR_subscription_id="<subscription-id>" \
PKR_VAR_resource_group="<resource-group-name>" \
packer validate rhel10.pkr.hcl
PKR_VAR_subscription_id="<subscription-id>" \
PKR_VAR_resource_group="<resource-group-name>" \
packer build -color=false -timestamp-ui rhel10.pkr.hcl
```

The template defaults `gallery_name`, `image_definition`, `location`, and `build_vm_size`; override them with `PKR_VAR_*` environment variables when the target gallery or region differs.

## 8. GitHub Actions Manual Testing

1. Confirm the workflow secrets exist: `AZURE_CREDENTIALS`, `AZURE_SUBSCRIPTION_ID`, and `AZURE_RESOURCE_GROUP`.
2. Open the repository's **Actions** tab.
3. Select **Build Golden VM Image**.
4. Choose **Run workflow** and select the current branch.
5. Confirm the **Packer Init**, **Packer Validate**, and **Packer Build** logs.
6. Download `packer-manifest-<run-number>` from the completed run.
7. Review the **Report Image Version** step for the gallery image-version state.

The workflow also runs on a Sunday 02:00 UTC schedule. The build step supplies the gallery and image-definition values from workflow environment variables, while subscription and resource-group values come from secrets.

## 9. Image Validation

After a successful build:

```bash
az sig image-version list \
  --resource-group "<resource-group-name>" \
  --gallery-name "gal_golden_images_romy" \
  --gallery-image-definition "rhel-10-cis" \
  --query "[].{Version:name,State:provisioningState}" \
  --output table
```

Validate the published version in each replication region and check that the provisioning state is `Succeeded`. When testing a VM deployed from the image, verify:

- SELinux reports enforcing mode.
- SSH rejects root login, password authentication, agent forwarding, and X11 forwarding.
- `auditd` and `firewalld` are enabled and running.
- The CIS hardening configuration and login banner are present.
- A new machine identity and SSH host keys are generated on first boot.

The repository's `manifest.json` is build evidence, not a substitute for boot-time and control validation on a deployed VM.

## 10. Troubleshooting

| Symptom | Checks |
|---|---|
| `packer validate` reports missing variables | Export `PKR_VAR_subscription_id` and `PKR_VAR_resource_group`; the workflow supplies both in the Validate step |
| Azure login fails in Actions | Check the `AZURE_CREDENTIALS` JSON, subscription access, tenant, and service-principal status |
| Packer cannot create the build VM | Confirm the identity has Contributor access to the configured resource group and that the RHEL offer is available |
| Gallery publication fails | Verify the gallery and image definition names, region permissions, quota, and replication-region availability |
| `sshd -t` fails during hardening | Inspect the Packer log and confirm the RHEL marketplace image has the expected SSH configuration layout |
| A deployed VM has no network access | Review the firewalld default drop zone and explicitly allow only the management/application traffic required by the consuming workload |
| Cleanup fails on first boot state | Review `cloud-init` availability and the Packer log; cleanup runs immediately before capture |

Use `packer.log` and the GitHub Actions step logs as the primary build diagnostics. Avoid publishing logs that contain credentials or sensitive deployment details.

## 11. Cleanup

Destroy the Terraform-managed lab resources after reviewing the target subscription and plan:

```bash
cd infra
terraform plan -destroy -var-file="terraform.tfvars"
terraform destroy -var-file="terraform.tfvars"
```

Remove any temporary image versions or test VMs not managed by this Terraform configuration. The destroy operation removes the resource group and its gallery resources, along with the Packer identity created by this stack.

## 12. Security Notes

- The Packer service principal is granted Contributor at the image resource-group scope; narrow this role further for a production implementation where feasible.
- Store Azure credentials only in GitHub repository or environment secrets and local credential stores; never place them in HCL, Terraform variables committed to Git, or logs.
- The workflow uses secret-backed values and does not require a checked-in credential file.
- Review `terraform output` carefully because the generated Packer client secret is marked sensitive but remains a credential.
- The hardening script disables password SSH authentication and root login, enables SELinux enforcing mode, configures audit rules, and sets a default firewalld drop zone with SSH allowed.
- Validate the hardening baseline against the applicable CIS benchmark and organizational policy before calling the image production-ready.
- Restrict gallery access and downstream image permissions to the teams and managed identities that need them.
- Treat the generated Terraform state, Packer logs, manifest, and image metadata as potentially sensitive operational artifacts.

## 13. Key Takeaways

- Terraform and Packer provide a clean separation between Azure platform resources and operating-system image content.
- A versioned Azure Compute Gallery image reduces configuration drift across VM fleets.
- Pre-capture cleanup prevents cloned VMs from sharing machine-specific identity and SSH material.
- GitHub Actions adds repeatable validation, scheduled rebuilds, manual promotion, and artifact evidence.
- The image is a strong baseline for downstream workloads, but production adoption still requires benchmark validation, least-privilege review, and workload-specific controls.
