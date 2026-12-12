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
gh auth status >/dev/null 2>&1 || fail "Authenticate with gh auth login."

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
resource_group=$(read_required "Azure resource group" "$resource_group")
vm_name=$(read_required "Azure VM name" "$vm_name")
subscription_id=$(read_required "Azure Subscription ID" "$subscription_id")
tenant_id=$(read_required "Azure Tenant ID" "$tenant_id")
client_id=$(read_required "Azure Client ID" "$client_id")

[[ -n "$resource_group" && -n "$vm_name" && -n "$subscription_id" && -n "$tenant_id" && -n "$client_id" ]] || fail "All Azure identifiers are required."

if [[ "$dry_run" == true ]]; then
  echo "Repository: $repo"
  echo "Variables: AZURE_RESOURCE_GROUP=$resource_group, AZURE_VM_NAME=$vm_name"
  echo "Secrets: AZURE_SUBSCRIPTION_ID, AZURE_TENANT_ID and AZURE_CLIENT_ID are defined"
  exit 0
fi

gh variable set AZURE_RESOURCE_GROUP --repo "$repo" --body "$resource_group"
gh variable set AZURE_VM_NAME --repo "$repo" --body "$vm_name"
printf '%s' "$subscription_id" | gh secret set AZURE_SUBSCRIPTION_ID --repo "$repo"
printf '%s' "$tenant_id" | gh secret set AZURE_TENANT_ID --repo "$repo"
printf '%s' "$client_id" | gh secret set AZURE_CLIENT_ID --repo "$repo"
echo "GitHub Actions is configured for repository $repo."
