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

Le template démarre le service optionnel `whisper` avec le profil Docker Compose `local`. OpenMinutes doit ensuite utiliser:

```text
http://whisper:8000
```

Sur une VM déjà déployée, démarrez ou vérifiez Whisper avec:

```powershell
az vm run-command invoke `
  --resource-group gMeetRecord_grp `
  --name openminutes-vm `
  --command-id RunShellScript `
  --scripts "cd /opt/openminutes && docker compose --profile local up -d && docker compose ps"
```

Attendez que le conteneur `whisper` soit démarré, puis relancez **Test** dans OpenMinutes. Une première transcription peut télécharger ou initialiser le modèle local.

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
