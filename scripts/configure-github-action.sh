#!/usr/bin/env bash

set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: bash scripts/configure-github-action.sh [options]

Configure the GitHub Actions variables and secrets used by the Azure update workflow.

Options:
  -R, --repo OWNER/REPOSITORY  GitHub repository (default: current repository)
      --resource-group NAME     Azure resource group
      --location LOCATION       Azure region, for example francecentral
      --dns-label LABEL         Azure Container Instances DNS label
      --subscription-id ID      Azure subscription ID
      --tenant-id ID            Microsoft Entra tenant ID
      --client-id ID            Microsoft Entra application (client) ID
      --dry-run                 Print configuration names and validation without storing values
  -h, --help                    Show this help

Sensitive values can be supplied through OPENMINUTES_SECRET and POSTGRES_PASSWORD.
Other Azure values can be supplied through AZURE_RESOURCE_GROUP, AZURE_LOCATION,
OPENMINUTES_DNS_LABEL, AZURE_SUBSCRIPTION_ID, AZURE_TENANT_ID and AZURE_CLIENT_ID.
The script must run inside a GitHub Codespace.
USAGE
}

fail() {
  echo "Error: $*" >&2
  exit 1
}

repo=""
resource_group="${AZURE_RESOURCE_GROUP:-}"
location="${AZURE_LOCATION:-francecentral}"
dns_label="${OPENMINUTES_DNS_LABEL:-}"
subscription_id="${AZURE_SUBSCRIPTION_ID:-}"
tenant_id="${AZURE_TENANT_ID:-}"
client_id="${AZURE_CLIENT_ID:-}"
dry_run=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    -R|--repo) repo="$2"; shift 2 ;;
    --resource-group) resource_group="$2"; shift 2 ;;
    --location) location="$2"; shift 2 ;;
    --dns-label) dns_label="$2"; shift 2 ;;
    --subscription-id) subscription_id="$2"; shift 2 ;;
    --tenant-id) tenant_id="$2"; shift 2 ;;
    --client-id) client_id="$2"; shift 2 ;;
    --dry-run) dry_run=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) fail "Option inconnue: $1" ;;
  esac
done

if [[ "${CODESPACES:-false}" != "true" && -z "${CODESPACE_NAME:-}" ]]; then
  fail "Ce script doit être lancé depuis une instance GitHub Codespaces."
fi

command -v gh >/dev/null 2>&1 || fail "GitHub CLI (gh) n'est pas installé dans ce Codespace."
az_available=false
if command -v az >/dev/null 2>&1; then
  az_available=true
fi

gh auth status >/dev/null 2>&1 || fail "Authentifiez GitHub CLI avec: gh auth login"

if [[ -z "$repo" ]]; then
  repo=$(gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null) || fail "Impossible de déterminer le dépôt. Utilisez -R OWNER/REPOSITORY."
fi

if [[ -z "$subscription_id" && "${az_available:-true}" == true ]] && az account show >/dev/null 2>&1; then
  subscription_id=$(az account show --query id -o tsv)
fi
if [[ -z "$tenant_id" && "${az_available:-true}" == true ]] && az account show >/dev/null 2>&1; then
  tenant_id=$(az account show --query tenantId -o tsv)
fi

prompt_required() {
  local label="$1"
  local value="$2"
  if [[ -n "$value" ]]; then
    printf '%s' "$value"
  else
    read -r -p "$label: " value
    printf '%s' "$value"
  fi
}

prompt_secret() {
  local label="$1"
  local env_value="$2"
  local value
  if [[ -n "$env_value" ]]; then
    value="$env_value"
  else
    read -r -s -p "$label: " value
    echo >&2
  fi
  printf '%s' "$value"
}

resource_group=$(prompt_required "Groupe de ressources Azure" "$resource_group")
location=$(prompt_required "Région Azure (identifiant ARM, ex. francecentral)" "$location")
dns_label=$(prompt_required "DNS Name Label" "$dns_label")
subscription_id=$(prompt_required "Azure Subscription ID" "$subscription_id")
tenant_id=$(prompt_required "Azure Tenant ID" "$tenant_id")
client_id=$(prompt_required "Azure Client ID" "$client_id")

[[ -n "$resource_group" ]] || fail "Le groupe de ressources Azure est requis."
[[ -n "$location" ]] || fail "La région Azure est requise."
[[ -n "$dns_label" ]] || fail "Le DNS Name Label est requis."
[[ -n "$subscription_id" ]] || fail "Le Subscription ID Azure est requis."
[[ -n "$tenant_id" ]] || fail "Le Tenant ID Azure est requis."
[[ -n "$client_id" ]] || fail "Le Client ID Azure est requis."

if [[ "$dry_run" == true ]]; then
  openminutes_secret="<non demandé>"
  postgres_password="<non demandé>"
else
  openminutes_secret=$(prompt_secret "Open Minutes Secret" "${OPENMINUTES_SECRET:-}")
  postgres_password=$(prompt_secret "PostgreSQL password" "${POSTGRES_PASSWORD:-}")
  [[ -n "$openminutes_secret" ]] || fail "Open Minutes Secret est requis."
  [[ -n "$postgres_password" ]] || fail "Le mot de passe PostgreSQL est requis."
fi

if [[ "$dry_run" == true ]]; then
  echo "Dépôt: $repo"
  echo "Variables: AZURE_RESOURCE_GROUP=$resource_group; AZURE_LOCATION=$location; OPENMINUTES_DNS_LABEL=$dns_label"
  echo "Secrets: AZURE_CLIENT_ID=<défini>; AZURE_TENANT_ID=<défini>; AZURE_SUBSCRIPTION_ID=<défini>; OPENMINUTES_SECRET=<défini>; POSTGRES_PASSWORD=<défini>"
  exit 0
fi

echo "Configuration de $repo..."

gh variable set AZURE_RESOURCE_GROUP --repo "$repo" --body "$resource_group"
gh variable set AZURE_LOCATION --repo "$repo" --body "$location"
gh variable set OPENMINUTES_DNS_LABEL --repo "$repo" --body "$dns_label"

printf '%s' "$client_id" | gh secret set AZURE_CLIENT_ID --repo "$repo"
printf '%s' "$tenant_id" | gh secret set AZURE_TENANT_ID --repo "$repo"
printf '%s' "$subscription_id" | gh secret set AZURE_SUBSCRIPTION_ID --repo "$repo"
printf '%s' "$openminutes_secret" | gh secret set OPENMINUTES_SECRET --repo "$repo"
printf '%s' "$postgres_password" | gh secret set POSTGRES_PASSWORD --repo "$repo"

echo "Configuration GitHub Actions terminée pour $repo."
echo "Les secrets Azure doivent aussi être raccordés à une fédération OIDC GitHub Actions."
