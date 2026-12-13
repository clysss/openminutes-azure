#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: bash scripts/configure-github-action.sh [options]

Configure GitHub Actions variables and Azure OIDC access from GitHub Codespaces.

Options:
  -R, --repo OWNER/REPOSITORY
      --resource-group NAME
      --vm-name NAME (default: openminutes-vm)
      --subscription-id ID
      --tenant-id ID
      --client-id ID
      --dry-run          Inspect the configuration without modifying Azure or GitHub
  -h, --help
USAGE
}

fail() { echo "Error: $*" >&2; exit 1; }
repo=""
resource_group="${AZURE_RESOURCE_GROUP:-}"
vm_name="${AZURE_VM_NAME:-openminutes-vm}"
subscription_id="${AZURE_SUBSCRIPTION_ID:-}"
tenant_id="${AZURE_TENANT_ID:-}"
client_id="${AZURE_CLIENT_ID:-}"
dry_run=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    -R|--repo|--resource-group|--vm-name|--subscription-id|--tenant-id|--client-id)
      [[ $# -ge 2 && -n "$2" && "$2" != --* ]] || fail "Missing value for $1."
      case "$1" in
        -R|--repo) repo="$2" ;;
        --resource-group) resource_group="$2" ;;
        --vm-name) vm_name="$2" ;;
        --subscription-id) subscription_id="$2" ;;
        --tenant-id) tenant_id="$2" ;;
        --client-id) client_id="$2" ;;
      esac
      shift 2 ;;
    --dry-run) dry_run=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) fail "Unknown option: $1" ;;
  esac
done

[[ "${CODESPACES:-false}" == "true" || -n "${CODESPACE_NAME:-}" ]] || fail "Run this script inside a GitHub Codespaces instance."
command -v jq >/dev/null 2>&1 || fail "Install jq before running this script."

if ! command -v gh >/dev/null 2>&1; then
  echo "Installing GitHub CLI in Codespaces..."
  sudo apt-get update
  sudo apt-get install -y apt-transport-https curl gnupg
  curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg
  sudo chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
  sudo apt-get update
  sudo apt-get install -y gh
fi

if [[ -n "${GH_TOKEN:-}" || -n "${GITHUB_TOKEN:-}" ]]; then
  echo "Using GitHub CLI credentials instead of the Codespace token."
  unset GH_TOKEN GITHUB_TOKEN
fi
gh auth status >/dev/null 2>&1 || gh auth login

if ! command -v az >/dev/null 2>&1; then
  echo "Installing Azure CLI in Codespaces..."
  sudo apt-get update
  sudo apt-get install -y ca-certificates curl apt-transport-https lsb-release gnupg
  key_file=$(mktemp)
  trap 'rm -f -- "$key_file"' EXIT
  curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor > "$key_file"
  sudo install -o root -g root -m 644 "$key_file" /usr/share/keyrings/microsoft-prod.gpg
  az_repo=$(lsb_release -cs)
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/microsoft-prod.gpg] https://packages.microsoft.com/repos/azure-cli/ $az_repo main" | sudo tee /etc/apt/sources.list.d/azure-cli.list >/dev/null
  sudo apt-get update
  sudo apt-get install -y azure-cli
fi

if ! az account show >/dev/null 2>&1; then
  echo "Complete Azure device login in the browser."
  login_args=(--use-device-code)
  [[ -z "$tenant_id" ]] || login_args+=(--tenant "$tenant_id")
  az login "${login_args[@]}" >/dev/null
fi
requested_subscription="$subscription_id"
if [[ -n "$requested_subscription" ]]; then
  az account set --subscription "$subscription_id"
fi
selected_subscription=$(az account show --query id -o tsv)
selected_tenant=$(az account show --query tenantId -o tsv)
[[ -n "$selected_subscription" && -n "$selected_tenant" ]] || fail "Azure did not return a subscription and tenant."
if [[ -n "$requested_subscription" && "${requested_subscription,,}" != "${selected_subscription,,}" ]]; then
  fail "The selected subscription does not match --subscription-id."
fi
if [[ -n "$tenant_id" && "${tenant_id,,}" != "${selected_tenant,,}" ]]; then
  fail "The selected subscription belongs to a different tenant than --tenant-id."
fi
subscription_id="$selected_subscription"
tenant_id="$selected_tenant"
echo "Selected Azure subscription: $subscription_id"

if [[ -z "$repo" ]]; then
  repo=$(gh repo view --json nameWithOwner --jq '.nameWithOwner') || fail "Cannot determine repository; use -R OWNER/REPOSITORY."
fi
[[ "$repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || fail "Invalid repository; use OWNER/REPOSITORY."
repo_info=$(gh api "repos/$repo" --jq '[.owner.id, .id] | @tsv')
IFS=$'\t' read -r repo_owner_id repo_id <<< "$repo_info"
[[ "$repo_owner_id" =~ ^[0-9]+$ && "$repo_id" =~ ^[0-9]+$ ]] || fail "Could not read GitHub repository IDs."
env_secrets=$(gh secret list --repo "$repo" --env production --json name) \
  || fail "Cannot read production environment secrets; create the environment and check GitHub permissions."
env_variables=$(gh variable list --repo "$repo" --env production --json name) \
  || fail "Cannot read production environment variables; check GitHub permissions."
if printf '%s' "$env_secrets" | jq -e \
  'any(.[]; .name == "AZURE_CLIENT_ID" or .name == "AZURE_TENANT_ID" or .name == "AZURE_SUBSCRIPTION_ID")' >/dev/null || \
  printf '%s' "$env_variables" | jq -e \
  'any(.[]; .name == "AZURE_RESOURCE_GROUP" or .name == "AZURE_VM_NAME")' >/dev/null; then
  fail "Azure values in the production environment override repository values; remove the conflicting environment settings before running this script."
fi

if [[ -z "$resource_group" ]]; then
  groups=$(az group list --query '[].name' -o tsv)
  [[ -n "$groups" ]] || fail "No Azure resource group is available in the selected subscription."
  mapfile -t resource_groups < <(printf '%s\n' "$groups" | sort)
  echo "Available Azure resource groups:"
  for i in "${!resource_groups[@]}"; do
    printf '%2d) %s\n' "$((i + 1))" "${resource_groups[$i]}"
  done
  read -r -p "Select a resource group number: " group_number
  [[ "$group_number" =~ ^[0-9]+$ ]] || fail "Invalid resource group number."
  (( 10#$group_number >= 1 && 10#$group_number <= ${#resource_groups[@]} )) || fail "Resource group number out of range."
  resource_group="${resource_groups[$((10#$group_number - 1))]}"
fi
[[ -n "$vm_name" ]] || fail "The VM name cannot be empty."
resource_group_id=$(az group show --name "$resource_group" --query id -o tsv)
vm_id=$(az vm show --resource-group "$resource_group" --name "$vm_name" --query id -o tsv)
[[ -n "$resource_group_id" && "$resource_group_id" != null && -n "$vm_id" && "$vm_id" != null ]] || fail "The resource group or VM was not found."

app_name="openminutes-azure-github-actions"
ensure_role() {
  local role="$1" scope="$2" description="$3" assignments role_verified attempt
  assignments=$(az role assignment list --assignee "$principal_id" --scope "$scope" --all -o json)
  if printf '%s' "$assignments" | jq -e --arg scope "$scope" --arg role "$role" \
    'any(.[]; .roleDefinitionName == $role and (.scope | ascii_downcase) == ($scope | ascii_downcase))' >/dev/null; then
    echo "$role role is present on $description."
  elif [[ "$dry_run" == true ]]; then
    echo "Would assign $role on $description."
  else
    az role assignment create --assignee-object-id "$principal_id" --assignee-principal-type ServicePrincipal \
      --role "$role" --scope "$scope" >/dev/null
    role_verified=false
    for attempt in 1 2 3 4 5 6; do
      assignments=$(az role assignment list --assignee "$principal_id" --scope "$scope" --all -o json)
      if printf '%s' "$assignments" | jq -e --arg scope "$scope" --arg role "$role" \
        'any(.[]; .roleDefinitionName == $role and (.scope | ascii_downcase) == ($scope | ascii_downcase))' >/dev/null; then
        role_verified=true
        break
      fi
      [[ "$attempt" == 6 ]] || sleep 5
    done
    [[ "$role_verified" == true ]] || fail "$role role was not visible on $description after creation; check Azure permissions and propagation."
    echo "$role role verified on $description."
  fi
}

if [[ -z "$client_id" ]]; then
  apps=$(az ad app list --display-name "$app_name" -o json)
  app_ids=$(printf '%s' "$apps" | jq -r --arg name "$app_name" '.[] | select(.displayName == $name) | .appId')
  if [[ -n "$app_ids" ]]; then
    [[ "$(printf '%s\n' "$app_ids" | wc -l)" -eq 1 ]] || fail "Multiple applications named $app_name exist; select one with --client-id."
    client_id="$app_ids"
    echo "Using existing Microsoft Entra application $app_name."
  elif [[ "$dry_run" == true ]]; then
    echo "Would create Microsoft Entra application $app_name and its service principal."
    echo "Would configure production federated credentials, Contributor on resource group $resource_group and Reader on the subscription."
  else
    echo "Creating Microsoft Entra application $app_name..."
    client_id=$(az ad app create --display-name "$app_name" --query appId -o tsv)
  fi
fi

if [[ -n "$client_id" ]]; then
  [[ "$client_id" =~ ^[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}$ ]] || fail "Invalid application client ID."
  app_object_id=$(az ad app show --id "$client_id" --query id -o tsv) || fail "Cannot access the application for the specified client ID in this tenant."
  [[ -n "$app_object_id" && "$app_object_id" != null ]] || fail "The application has no object ID."
  principals=$(az ad sp list --filter "appId eq '$client_id'" -o json)
  principal_count=$(printf '%s' "$principals" | jq 'length')
  (( principal_count <= 1 )) || fail "Multiple service principals match this application."
  principal_id=$(printf '%s' "$principals" | jq -r '.[0].id // empty')
  if [[ -z "$principal_id" ]]; then
    if [[ "$dry_run" == true ]]; then
      echo "Would create the application's service principal."
    else
      principal_id=$(az ad sp create --id "$client_id" --query id -o tsv)
      [[ -n "$principal_id" && "$principal_id" != null ]] || fail "Service principal creation returned no object ID."
    fi
  fi

  repo_owner=${repo%%/*}
  repo_name=${repo#*/}
  subjects=("repo:${repo}:environment:production" "repo:${repo_owner}@${repo_owner_id}/${repo_name}@${repo_id}:environment:production")
  names=(github-openminutes-production github-openminutes-production-observed)
  for i in "${!subjects[@]}"; do
    credentials=$(az ad app federated-credential list --id "$app_object_id" -o json)
    if printf '%s' "$credentials" | jq -e --arg subject "${subjects[$i]}" \
      'any(.[]; .subject == $subject and .issuer == "https://token.actions.githubusercontent.com" and .audiences == ["api://AzureADTokenExchange"])' >/dev/null; then
      echo "Federated credential for ${subjects[$i]} is present."
    else
      if printf '%s' "$credentials" | jq -e --arg name "${names[$i]}" 'any(.[]; .name == $name)' >/dev/null; then
        fail "Federated credential ${names[$i]} exists with different settings; resolve the conflict in Microsoft Entra."
      fi
      if [[ "$dry_run" == true ]]; then
        echo "Would create federated credential ${names[$i]}."
      else
        credential=$(jq -nc --arg name "${names[$i]}" --arg subject "${subjects[$i]}" \
          '{name:$name, issuer:"https://token.actions.githubusercontent.com", subject:$subject, audiences:["api://AzureADTokenExchange"]}')
        az ad app federated-credential create --id "$app_object_id" --parameters "$credential" >/dev/null
        credentials=$(az ad app federated-credential list --id "$app_object_id" -o json)
        printf '%s' "$credentials" | jq -e --arg subject "${subjects[$i]}" \
          'any(.[]; .subject == $subject and .issuer == "https://token.actions.githubusercontent.com" and .audiences == ["api://AzureADTokenExchange"])' >/dev/null \
          || fail "Could not verify federated credential ${names[$i]}."
      fi
    fi
  done

  if [[ -n "$principal_id" ]]; then
    ensure_role Contributor "$resource_group_id" "resource group $resource_group"
    ensure_role Reader "/subscriptions/$subscription_id" "the subscription"
  elif [[ "$dry_run" == true ]]; then
    echo "Would assign Contributor on resource group $resource_group and Reader on the subscription after creating the service principal."
  fi
fi

if [[ "$dry_run" == true ]]; then
  echo "Dry run: no Azure resources or GitHub secrets/variables were changed."
  echo "Repository: $repo; resource group: $resource_group; VM: $vm_name."
  exit 0
fi
[[ -n "$client_id" && -n "$principal_id" ]] || fail "Application and service principal are required."

set_github_value() {
  local kind="$1" name="$2" value="$3"
  if [[ "$kind" == variable ]]; then
    gh variable set "$name" --repo "$repo" --body "$value" && return 0
  else
    printf '%s' "$value" | gh secret set "$name" --repo "$repo" && return 0
  fi
  echo "GitHub write failed; refreshing repository and workflow permissions." >&2
  gh auth refresh -h github.com -s repo,workflow
  if [[ "$kind" == variable ]]; then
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

echo "GitHub Actions Azure settings were written for $repo."
echo "Contributor access applies to the whole resource group, including its network resources."
echo "Reader access applies to the whole subscription."
