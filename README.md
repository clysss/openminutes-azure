# OpenMinutes sur Azure

Ce dépôt déploie OpenMinutes sur **une seule VM Azure Ubuntu** en utilisant exactement le `compose.yaml` officiel du projet avec Docker Compose.

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fclysss%2Fopenminutes-azure%2Fmain%2Fazuredeploy.json%3Fv%3Dcompose-vm-20261212-6)

## Contenu du déploiement

Le template Azure crée:

- une VM Ubuntu 22.04;
- Docker et Docker Compose;
- une seule installation OpenMinutes dans `/opt/openminutes` avec le `compose.yaml` officiel;
- les conteneurs définis officiellement par OpenMinutes: `db`, `web`, `worker`, `bot` et, seulement si demandé, `whisper`;
- des disques Docker locaux persistants sur la VM;
- une adresse IP publique avec le DNS label choisi;
- le port TCP 3000.

Il ne déploie pas un conteneur PostgreSQL supplémentaire ni d'infrastructure PostgreSQL séparée. PostgreSQL reste le service `db` du `compose.yaml` officiel.

## Taille recommandée

OpenMinutes documente environ:

- 1 vCPU et 1,5 Go de RAM par réunion simultanée;
- environ 1 Go de RAM supplémentaire pour `web`, `worker` et `db`;
- une estimation audio Opus de 15 à 30 Mo par heure;
- aucune accélération GPU requise pour le modèle local.

La taille par défaut du template est `Standard_B2s`: 2 vCPU et 4 Go de RAM. Ajustez-la selon vos réunions simultanées et vos autres charges.

## Paramètres du bouton Azure

### Open Minutes Tag

Release suivie par Docker Compose:

- `0.1` suit les patches de la branche 0.1;
- `0.1.3` fixe exactement cette version;
- après 1.0, `1` suit toutes les versions 1.x.y;
- évitez `latest`.

Ce tag est écrit dans `.env` et appliqué aux images `db` non concernées: les quatre images OpenMinutes doivent rester à une même version.

### Open Minutes Secret

OpenMinutes exige `OPENMINUTES_SECRET`. Le template le genere automatiquement sur la VM avec la meme commande que le guide officiel:

```bash
echo "OPENMINUTES_SECRET=$(openssl rand -hex 32)" > .env
```

La valeur est creee une seule fois lors du premier demarrage dans `/opt/openminutes/.env`. Elle n'est pas demandee dans le portail Azure et n'est pas envoyee dans GitHub. Conservez `.env` avec les sauvegardes: sans elle, les secrets et tokens deja chiffrés ne peuvent pas être déchiffrés.

### Postgres Password

Mot de passe utilisé par le service `db` dans Docker Compose. Il n'est pas utilisé hors du réseau Docker interne. Vous pouvez utiliser une valeur simple ou générée. Une valeur hexadécimale peut être générée avec:

```bash
openssl rand -hex 24
```

### DNS Name Label

Le champ est prérempli avec `openminutes-<SHA-court>` afin de distinguer facilement les déploiements des différentes révisions du template. La valeur correspond au SHA court du commit utilisé avant la publication du template.

Avant un commit modifiant le template, lancez:

```bash
bash scripts/set-dns-default-from-git.sh
```

Le script remplace uniquement `parameters.dnsNameLabel.defaultValue` dans `azuredeploy.json` avec `openminutes-` suivi des 7 premiers caractères du commit HEAD courant.

### VM Size

Taille Azure de la VM. Pour une réunion simultanée légère, la taille par défaut est suffisante selon les valeurs indicatives d'OpenMinutes. Utilisez une taille plus petite uniquement si le quota Azure ou le budget l'exige.

## Déploiement initial

1. Cliquez sur **Deploy to Azure**.
2. Créez ou sélectionnez un nouveau groupe de ressources.
3. Choisissez France Central ou une autre région disponible.
4. Entrez `0.1` comme tag de première installation.
5. Générez seulement le mot de passe PostgreSQL. Le secret OpenMinutes est généré automatiquement.
6. Entrez un DNS label unique.
7. Lancez le déploiement.
8. Lancez le déploiement et attendez l'installation de Docker Compose.

À la fin, ouvrez `openMinutesUrl` affichée dans les **sorties du déploiement**:

1. Dans Azure Portal, ouvrez le groupe de ressources.
2. Sélectionnez **Deployments** dans le menu, puis le déploiement portant le nom du template.
3. Ouvrez **Outputs**.
4. Cliquez sur la valeur `openMinutesUrl`, ou copiez son adresse HTTP.

L’URL a généralement cette forme:

```text
http://openminutes-<dns-label>.francecentral.cloudapp.azure.com:3000
```

Si vous avez choisi une autre région, remplacez `francecentral` par cette région. Les adresses Azure peuvent être vérifiées dans le portail avec **Machine virtuelle > openminutes-vm > IP publique**.

Vous pouvez aussi retrouver l’adresse depuis Azure CLI:

```powershell
az network public-ip show --resource-group <groupe-de-ressources> --name openminutes-ip --query "dnsSettings.fqdn" -o tsv
```

Ajoutez ensuite `:3000` à l’adresse affichée. L’application écoute sur le port 3000 du serveur Docker Compose.

Les sorties du déploiement exposent également `openMinutesUrl`. La VM utilise une clé publique SSH interne, sans mot de passe administrateur utilisateur. Le port SSH n'est pas exposé et les opérations utilisent Azure Run Command depuis Azure CLI:

```bash
az vm run-command invoke \
  --resource-group <groupe-de-ressources> \
  --name openminutes-vm \
  --command-id RunShellScript \
  --scripts "cd /opt/openminutes && docker compose ps"

az vm run-command invoke \
  --resource-group <groupe-de-ressources> \
  --name openminutes-vm \
  --command-id RunShellScript \
  --scripts "cd /opt/openminutes && docker compose logs web --tail 50"
```

Pour activer le transcripteur local Whisper, connectez-vous à la VM puis lancez:

```bash
cd /opt/openminutes
sudo docker compose --profile local up -d
```

## Mise à jour automatique

Le workflow GitHub Actions vérifie toutes les six heures la dernière release d'OpenMinutes. Il exécute sur la VM les commandes documentées par OpenMinutes:

```bash
sudo bash /opt/openminutes/update.sh <tag>
```

Ce script reprend:

```bash
docker compose pull
docker compose up -d
```

Il crée aussi une sauvegarde PostgreSQL locale avant la mise à jour. Les volumes Docker Compose restent sur la VM.

Avant une mise à jour majeure, effectuez aussi les sauvegardes recommandées par OpenMinutes:

```bash
cd /opt/openminutes
sudo docker compose exec -T db pg_dump -U openminutes -Fc openminutes > openminutes-$(date +%F).dump
sudo docker compose run --rm --no-deps --user root -v "$PWD:/backup" --entrypoint tar web czf /backup/openminutes-data-$(date +%F).tgz -C /data .
```

Gardez `.env` avec les sauvegardes: `OPENMINUTES_SECRET` est nécessaire pour déchiffrer les jetons enregistrés.

## Paramétrage GitHub Actions depuis GitHub Codespaces

Lancez le script depuis une instance GitHub Codespaces du dépôt:

```bash
bash scripts/configure-github-action.sh
```

Le script demande:

- le groupe de ressources Azure;
- le nom de la VM, par défaut `openminutes-vm`;
- le Subscription ID;
- le Tenant ID;
- le Client ID de l'application OIDC Azure.

Il configure uniquement:

- variables: `AZURE_RESOURCE_GROUP`, `AZURE_VM_NAME`;
- secrets: `AZURE_SUBSCRIPTION_ID`, `AZURE_TENANT_ID`, `AZURE_CLIENT_ID`.

Il ne stocke ni `OPENMINUTES_SECRET` ni le mot de passe PostgreSQL dans GitHub. Ces valeurs restent dans `/opt/openminutes/.env` sur la VM.

## Sauvegardes et retour arrière

Les migrations PostgreSQL sont appliquées par les conteneurs OpenMinutes au démarrage. Les migrations vont uniquement vers l'avant.

- sans migration: remettre l'ancien tag dans `.env`, puis `docker compose pull && docker compose up -d`;
- avec migration: restaurer la sauvegarde PostgreSQL avant de redémarrer l'ancien tag.

Ne réutilisez pas Azure Files pour les données PostgreSQL: le déploiement utilise les volumes Docker locaux de la VM.

## Sources officielles

- Projet: https://github.com/dennisklappe/openminutes
- Installation: https://openminut.es/docs/getting-started
- Dimensionnement: https://openminut.es/docs/sizing
- Mises à jour: https://openminut.es/docs/upgrading
