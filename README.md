# OpenMinutes sur Azure

Ce dépôt déploie OpenMinutes avec Docker Compose sur une seule VM Azure Ubuntu.

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fclysss%2Fopenminutes-azure%2Fmain%2Fazuredeploy.json%3Fv%3Dcompose-vm-20261212-9)

Le déploiement utilise le `compose.yaml` officiel d'OpenMinutes:

- PostgreSQL;
- web;
- worker;
- bot;
- Whisper optionnel via le profil local.

## Paramètres Azure

- **Open Minutes Version**: `0.1` pour suivre les patches de cette branche, ou une version exacte comme `0.1.3`. Évitez `latest`.
- **Dns Name Label**: nom DNS public unique. Lettres minuscules, chiffres ou tirets; commencez par une lettre.
- **Vm Size**: `Standard_B2s` est recommandé pour démarrer; il fournit 2 vCPU et 4 Go de RAM. Augmentez la taille si plusieurs réunions sont simultanées.
- **Admin Username**: nom administrateur de la VM, `azureuser` par défaut.
- **Location**: région Azure du déploiement.

`OPENMINUTES_SECRET` est généré automatiquement sur la VM avec:

```bash
echo "OPENMINUTES_SECRET=$(openssl rand -hex 32)" > .env
```

Le mot de passe PostgreSQL reste à sa valeur par défaut du `compose.yaml` officiel. Il n'est pas demandé au portail.

## Accès à OpenMinutes

Après le déploiement, ouvrez **openMinutesUrl** dans **Outputs** du déploiement Azure.

L’URL HTTP de cet exemple est:

```text
http://gmeetrec.francecentral.cloudapp.azure.com:3000/
```

La connexion est en **HTTP non chiffré**, pas en HTTPS. Ce déploiement n’installe aucun certificat TLS ni proxy inverse HTTPS. HTTPS est recommandé avant une utilisation avec des comptes Google/Microsoft, le téléphone ou depuis un réseau public.

Pour une autre DNS label ou région, l’URL ressemble à:

```text
http://<dns-name-label>.francecentral.cloudapp.azure.com:3000
```

Vous pouvez aussi retrouver le FQDN avec Azure CLI:

```powershell
az network public-ip show `
  --resource-group <groupe-de-ressources> `
  --name openminutes-ip `
  --query "dnsSettings.fqdn" `
  -o tsv
```

Ajoutez ensuite `:3000`.

L'installation peut prendre plusieurs minutes pendant le téléchargement des images. Vérifiez l'état sur la VM:

```powershell
az vm run-command invoke `
  --resource-group <groupe-de-ressources> `
  --name openminutes-vm `
  --command-id RunShellScript `
  --scripts "cd /opt/openminutes && docker compose ps"
```

Lisez les logs du serveur web:

```powershell
az vm run-command invoke `
  --resource-group <groupe-de-ressources> `
  --name openminutes-vm `
  --command-id RunShellScript `
  --scripts "cd /opt/openminutes && docker compose logs web --tail 100"
```

## Transcription locale Whisper

Le service Whisper est optionnel. Pour l'utiliser, démarrez-le avec le profil officiel sur la VM:

```powershell
az vm run-command invoke `
  --resource-group gMeetRecord_grp `
  --name openminutes-vm `
  --command-id RunShellScript `
  --scripts "cd /opt/openminutes && docker compose --profile local up -d && docker compose ps"
```

OpenMinutes utilise ensuite `http://whisper:8000`.

## HTTPS with Caddy

HTTPS is not enabled by the initial Docker Compose deployment. Configure it after deployment with the separate script:

```powershell
az vm run-command invoke `
  --resource-group gMeetRecord_grp `
  --name openminutes-vm `
  --command-id RunShellScript `
  --scripts "cd /tmp && curl -fsSLO https://raw.githubusercontent.com/clysss/openminutes-azure/main/scripts/configure-caddy-https.sh && sudo bash configure-caddy-https.sh --domain gmeetrec.francecentral.cloudapp.azure.com"
```

Replace `gmeetrec.francecentral.cloudapp.azure.com` with the complete public hostname you control.

Before running the script:

1. Create a DNS `A` record for the custom hostname, for example `gmeetrec.francecentral.cloudapp.azure.com`, pointing to the VM public IP. DNS never includes `:3000`; the port is only part of the HTTP URL.
2. Open TCP ports `80` and `443` in Azure Network Security Group `openminutes-nsg`.
3. Use a real DNS hostname, not the Azure HTTP-only default label.

The script installs Caddy, creates `/etc/caddy/Caddyfile`, sets `OPENMINUTES_PUBLIC_URL=https://<domain>` in `.env`, adds `compose.override.yaml`, and restarts OpenMinutes. It binds the web container to `127.0.0.1:3000` and requires Caddy for external access.

Google and Microsoft OAuth callback URIs use the exact HTTPS hostname:

```text
http://gmeetrec.francecentral.cloudapp.azure.com:3000/api/oauth/google/callback
http://gmeetrec.francecentral.cloudapp.azure.com:3000/api/oauth/microsoft/callback
```

## Configure HTTPS from GitHub Actions

Use **Actions > Configure Caddy HTTPS > Run workflow** and enter the complete public hostname, for example `gmeetrec.francecentral.cloudapp.azure.com`.

### Register Azure variables and secrets once

Create a GitHub Codespace once, open a terminal, authenticate GitHub CLI, and run:

```bash
bash scripts/configure-github-action.sh
```

Azure CLI is installed automatically in Codespaces if it is missing. The script then opens Azure device login when needed.

The script:

- logs in to Azure with `az login --use-device-code` if necessary;
- retrieves the active Azure Subscription ID and Tenant ID;
- displays the accessible resource groups and asks you to select one by number;
- asks for `AZURE_VM_NAME`, for example `openminutes-vm`;
- asks for the Azure Client ID of the application configured for OIDC.

It stores these values through GitHub CLI:

- variables: `AZURE_RESOURCE_GROUP`, `AZURE_VM_NAME`;
- secrets: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`.

A Codespace is only needed once to register these values. It is not needed to run the HTTPS or update actions afterward.

Prerequisites:

- a Microsoft Entra application configured with an OIDC federated credential for this GitHub repository and the `main` branch;
- the application granted at least `Contributor` on the Azure resource group;
- write permission for repository Actions variables and secrets;
- GitHub CLI authenticated with `gh auth login`.

Preview the configuration without storing it:

```bash
bash scripts/configure-github-action.sh --dry-run
```

You can also create the same variables and secrets manually under **Repository Settings > Secrets and variables > Actions**.

### Run Caddy HTTPS

Before running the action:

1. Create a DNS `A` record for the custom hostname, for example `gmeetrec.francecentral.cloudapp.azure.com`, pointing to the VM public IP. DNS never includes `:3000`; the port is only part of the HTTP URL.
2. Confirm that the VM belongs to `AZURE_RESOURCE_GROUP`.
3. Confirm that the VM has the NSG `openminutes-nsg`.

In GitHub, open **Actions > Configure Caddy HTTPS > Run workflow**, enter the full hostname, and start the run.

The action:

- opens TCP ports `80` and `443`;
- downloads `scripts/configure-caddy-https.sh` on the VM;
- installs Caddy and a Let's Encrypt certificate;
- sets `OPENMINUTES_PUBLIC_URL=https://<domain>`;
- binds OpenMinutes web to `127.0.0.1:3000`;
- restarts Docker Compose.

Google and Microsoft OAuth callback URIs use:

```text
http://gmeetrec.francecentral.cloudapp.azure.com:3000/api/oauth/google/callback
http://gmeetrec.francecentral.cloudapp.azure.com:3000/api/oauth/microsoft/callback
```

## Mise à jour

Sauvegardez avant une mise à jour importante:

```bash
cd /opt/openminutes
sudo docker compose exec -T db pg_dump -U openminutes -Fc openminutes > openminutes-$(date +%F).dump
sudo docker compose run --rm --no-deps --user root -v "$PWD:/backup" --entrypoint tar web czf /backup/openminutes-data-$(date +%F).tgz -C /data .
```

Conservez `.env`; `OPENMINUTES_SECRET` permet de déchiffrer les secrets enregistrés.

Puis utilisez les deux commandes officielles d'OpenMinutes:

```bash
cd /opt/openminutes
sudo docker compose pull
sudo docker compose up -d
```

Le workflow GitHub Actions exécute ces opérations via Azure Run Command. Configurez les variables `AZURE_RESOURCE_GROUP` et `AZURE_VM_NAME`, ainsi que les secrets `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` et `AZURE_SUBSCRIPTION_ID` depuis le script Codespaces.

## Configuration GitHub Actions depuis Codespaces

Depuis une instance GitHub Codespaces du dépôt:

```bash
bash scripts/configure-github-action.sh
```

Le script doit être lancé dans Codespaces. Il configure les variables et secrets nécessaires à la fédération Azure/GitHub Actions.

## Sources

- OpenMinutes: https://github.com/dennisklappe/openminutes
- Installation: https://openminut.es/docs/getting-started
- Dimensionnement: https://openminut.es/docs/sizing
- Mise à jour: https://openminut.es/docs/upgrading
