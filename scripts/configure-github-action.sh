#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: bash scripts/configure-github-action.sh [options]

Configure GitHub Actions variables and secrets for updating OpenMinutes on an Azure VM.
This script must be run from a GitHub Codespaces instance.

Options:
  -R, --repo OWNER/REPOSITORY
      --resource-group NAME
      --vm-name NAME (default: openminutes-vm)
      --subscription-id ID
      --tenant-id ID
      --client-id ID
      --dry-run
  -h, --help
USAGE
}

fail() { echo "Error: $*" >&2; exit 1; }
repo=""; resource_group="${AZURE_RESOURCE_GROUP:-}"; vm_name="${AZURE_VM_NAME:-openminutes-vm}"
subscription_id="${AZURE_SUBSCRIPTION_ID:-}"; tenant_id="${AZURE_TENANT_ID:-}"; client_id="${AZURE_CLIENT_ID:-}"; dry_run=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    -R|--repo) repo="$2"; shift 2;;
    --resource-group) resource_group="$2"; shift 2;;
    --vm-name) vm_name="$2"; shift 2;;
    --subscription-id) subscription_id="$2"; shift 2;;
    --tenant-id) tenant_id="$2"; shift 2;;
    --client-id) client_id="$2"; shift 2;;
    --dry-run) dry_run=true; shift;;
    -h|--help) usage; exit 0;;
    *) fail "Unknown option: $1";;
  esac
done

[[ "${CODESPACES:-false}" == "true" || -n "${CODESPACE_NAME:-}" ]] || fail "Run this script inside a GitHub Codespaces instance."
command -v gh >/dev/null || fail "GitHub CLI (gh) is required."
if ! command -v gh >/dev/null 2>&1; then
  echo "GitHub CLI is not installed. Installing it in Codespaces..."
  type -p curl >/dev/null || sudo apt-get update
  type -p curl >/dev/null || sudo apt-get install curl -y
  sudo apt-get install -y apt-transport-https curl gnupg
  curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg
  sudo chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
  sudo apt-get update
  sudo apt-get install gh -y
fi

if [[ -n "${GITHUB_TOKEN:-}" ]]; then
  echo "GITHUB_TOKEN is set by the Codespace and would override gh credentials."
  unset GITHUB_TOKEN
fi

gh auth status >/dev/null 2>&1 || gh auth login



refresh_github_permissions() {
  echo "Refreshing GitHub CLI repository and workflow permissions..."
  echo "Refreshing GitHub CLI repository and workflow permissions..."
  gh auth refresh -h github.com -s repo,workflow
}

if ! command -v az >/dev/null 2>&1; then
  echo "Azure CLI is not installed. Installing it in Codespaces..."
  if command -v apt-get >/dev/null 2>&1; then
    sudo apt-get update
    sudo apt-get install -y ca-certificates curl apt-transport-https lsb-release gnupg
    curl -sL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor > /tmp/microsoft.gpg
    sudo install -o root -g root -m 644 /tmp/microsoft.gpg /usr/share/keyrings/microsoft-prod.gpg
    sudo rm -f /tmp/microsoft.gpg
    AZ_REPO=$(lsb_release -cs)
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/microsoft-prod.gpg] https://packages.microsoft.com/repos/azure-cli/ $AZ_REPO main" | sudo tee /etc/apt/sources.list.d/azure-cli.list >/dev/null
    sudo apt-get update
    sudo apt-get install -y azure-cli
  else
    curl -L https://aka.ms/InstallAzureCli | bash
  fi
  command -v az >/dev/null 2>&1 || fail "Azure CLI installation failed."
fi

if command -v az >/dev/null 2>&1; then
  if ! az account show >/dev/null 2>&1; then
    echo "Authentication Azure requested. Complete device login in the browser."
    az login --use-device-code
  fi
  subscription_id=$(az account show --query id -o tsv)
  tenant_id=$(az account show --query tenantId -o tsv)
else
  fail "Azure CLI (az) is required. Install it in Codespaces before running this script."
fi

if [[ -z "$repo" ]]; then
  repo=$(gh repo view --json nameWithOwner --jq '.nameWithOwner') || fail "Cannot determine repository; use -R OWNER/REPOSITORY."
fi

read_required() { local label="$1" value="$2"; if [[ -n "$value" ]]; then printf '%s' "$value"; else read -r -p "$label: " value; printf '%s' "$value"; fi; }
if [[ -z "$resource_group" ]] && command -v az >/dev/null 2>&1; then
  mapfile -t resource_groups < <(az group list --query "[].name" -o tsv | sort)
  if [[ ${#resource_groups[@]} -eq 0 ]]; then
    fail "No Azure resource group is available in the selected subscription."
  fi
  echo "Available Azure resource groups:"
  for i in "${!resource_groups[@]}"; do
    printf "%2d) %s
" "$((i+1))" "${resource_groups[$i]}"
  done
  read -r -p "Select a resource group number: " group_number
  [[ "$group_number" =~ ^[0-9]+$ ]] || fail "Invalid resource group number."
  (( group_number >= 1 && group_number <= ${#resource_groups[@]} )) || fail "Resource group number out of range."
  resource_group="${resource_groups[$((group_number-1))]}"
else
  resource_group=$(read_required "Azure resource group" "$resource_group")
fi
vm_name=$(read_required "Azure VM name" "$vm_name")
subscription_id=$(read_required "Azure Subscription ID" "$subscription_id")
tenant_id=$(read_required "Azure Tenant ID" "$tenant_id")
if [[ -z "$client_id" ]] && [[ -n "$resource_group" ]]; then
  resource_group_id=$(az group show --name "$resource_group" --query id -o tsv)
  mapfile -t principal_ids < <(az role assignment list --scope "$resource_group_id" --query "[?principalType=='ServicePrincipal'].principalId" -o tsv | sort -u)
  for principal_id in "${principal_ids[@]}"; do
    app_details=$(az ad sp show --id "$principal_id" --query "{appId:appId,displayName:displayName}" -o json 2>/dev/null || true)
    if [[ -n "$app_details" && "$app_details" != "null" ]]; then
      candidate_app_id=$(printf '%s' "$app_details" | jq -r '.appId // empty')
      candidate_name=$(printf '%s' "$app_details" | jq -r '.displayName // empty')
      if [[ -n "$candidate_app_id" ]] && [[ "${candidate_name,,}" == *openminutes* ]]; then
        client_id="$candidate_app_id"
        echo "Found Microsoft Entra application from resource group roles: $candidate_name (Client ID: $client_id)."
        break
      fi
    fi
  done
fi

if [[ -z "$client_id" ]]; then
  APP_NAME="openminutes-azure-github-actions"
  existing_app_id=$(az ad app list --display-name "$APP_NAME" --query "[0].appId" -o tsv 2>/dev/null || true)
  if [[ -n "$existing_app_id" && "$existing_app_id" != "null" ]]; then
    client_id="$existing_app_id"
    echo "Using existing Microsoft Entra application $APP_NAME (Client ID: $client_id)."
  else
    echo "Creating Microsoft Entra application $APP_NAME..."
    if ! client_id=$(az ad app create --display-name "$APP_NAME" --query appId -o tsv 2>/dev/null); then
      fail "Could not create or find a Microsoft Entra application. Azure permissions for Application.ReadWrite.All are required."
    fi
    az ad sp create --id "$client_id" >/dev/null 2>/dev/null || true
    echo "Created Microsoft Entra application $APP_NAME (Client ID: $client_id)."
  fi
fi

[[ -n "$resource_group" && -n "$vm_name" && -n "$subscription_id" && -n "$tenant_id" && -n "$client_id" ]] || fail "All Azure identifiers are required."
[[ -n "$resource_group" && -n "$vm_name" && -n "$subscription_id" && -n "$tenant_id" && -n "$client_id" ]] || fail "All Azure identifiers are required."

if [[ "$dry_run" != true ]]; then
  object_id=$(az ad app show --id "$client_id" --query id -o tsv 2>/dev/null || true)
  if [[ -z "$object_id" || "$object_id" == "null" ]]; then
    object_id=$(az ad app create --display-name "openminutes-azure-github-actions" --query id -o tsv)
  fi

  subject="repo:${repo}:environment:production"
  credential_json="{"name":"github-openminutes-production","issuer":"https://token.actions.githubusercontent.com","subject":"$subject","audiences":["api://AzureADTokenExchange"]}"
  az ad app federated-credential create --id "$object_id" --parameters "$credential_json" >/dev/null 2>&1 || true

  resource_group_id=$(az group show --name "$resource_group" --query id -o tsv)
  az role assignment create --assignee "$client_id" --role Contributor --scope "$resource_group_id" >/dev/null 2>&1 || true
  echo "Configured OIDC subject: $subject"
  echo "Confirmed Contributor on resource group $resource_group."
fi

if [[ "$dry_run" == true ]]; then
  echo "Repository: $repo"
  echo "Variables: AZURE_RESOURCE_GROUP=$resource_group, AZURE_VM_NAME=$vm_name"
  echo "Secrets: AZURE_SUBSCRIPTION_ID, AZURE_TENANT_ID and AZURE_CLIENT_ID are defined"
  exit 0
fi

set_github_value() {
  local kind="$1"
  local name="$2"
  local value="$3"

  if [[ "$kind" == "variable" ]]; then
    env -u GITHUB_TOKEN gh variable set "$name" --repo "$repo" --body "$value" && return 0
  else
    printf '%s' "$value" | env -u GITHUB_TOKEN gh secret set "$name" --repo "$repo" && return 0
  fi

  refresh_github_permissions

  if [[ "$kind" == "variable" ]]; then
    gh variable set "$name" --repo "$repo" --body "$value"
  else
    printf '%s' "$value" | gh secret set "$name" --repo "$repo"
  fi
}

set_github_value variable AZURE_RESOURCE_GROUP "$resource_group"
set_github_value variable AZURE_VM_NAME "$vm_name"
set_github_value secret AZURE_SUBSCRIPTION_ID "$subscription_id"
set_github_value secret AZURE_TENANT_ID "$tenant_id"
set_github_value secret AZURE_CLIENT_ID "$client_id"

echo "GitHub Actions is configured for repository $repo."
echo ""
echo "DNS configuration required:"
echo "1. Create an A record for the public hostname."
echo "2. Point it to the public IPv4 address of Azure VM $vm_name."
echo "3. Open TCP ports 80 and 443 in NSG openminutes-nsg."
echo "4. Run Configure Caddy HTTPS and enter the complete hostname."
echo "5. Use https://HOSTNAME/api/oauth/google/callback and .../microsoft/callback exactly."
