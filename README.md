# OpenMinutes sur Azure

Ce dépôt fournit un bouton **Deploy to Azure** pour OpenMinutes et met à jour automatiquement les conteneurs publiés par le projet.

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fclysss%2Fopenminutes-azure%2Fmain%2Fazuredeploy.json%3Fv%3D20261212-1)

## Ce qui est déployé

- Azure PostgreSQL Flexible Server 17
- OpenMinutes web, worker et bot
- Un volume Azure Files pour les données OpenMinutes
- Une adresse IP publique avec nom DNS Azure

Les images utilisées sont celles publiées officiellement dans `ghcr.io/dennisklappe`.

## Architecture de la base de données

Le déploiement utilise désormais **Azure PostgreSQL Flexible Server 17** pour PostgreSQL. PostgreSQL n’est plus exécuté dans le groupe Azure Container Instances: cette solution évite les incompatibilités POSIX entre PostgreSQL et les montages SMB Azure Files.

Le template crée aussi:

- une base `openminutes`;
- un serveur flexible en mode Burstable `Standard_B1ms` avec 32 Go de stockage;
- une règle réseau permettant les services Azure, y compris Azure Container Instances;
- une connexion TLS obligatoire depuis les conteneurs OpenMinutes.

Les conteneurs `web`, `worker` et `bot` utilisent l’hôte PostgreSQL Flexible Server au lieu de `127.0.0.1`. Les données OpenMinutes restent sur un volume Azure Files séparé.

## Paramètres du bouton Azure

### Subscription

Sélectionnez l’abonnement Azure à utiliser. Il doit disposer d’un quota suffisant pour au moins 5 CPU et environ 9,5 Go de mémoire, ainsi que des autorisations pour créer des ressources de stockage et des conteneurs.

### Resource group

Sélectionnez un groupe existant ou choisissez **Create new**. Un groupe dédié, par exemple `rg-openminutes`, facilite les sauvegardes et la suppression complète de l’installation.

### Region / Location

Choisissez une région Azure prise en charge par Azure Container Instances. Utilisez idéalement la même région pour Azure Container Instances et le groupe de ressources. Avec France Central, par exemple, le champ **Location** du template peut rester à sa valeur par défaut ou être défini sur `francecentral`.

La région peut être limitée par les quotas Azure ou les disponibilités de taille de conteneur. Si le déploiement échoue avec un quota insuffisant, essayez une autre région disponible.

### Open Minutes Tag

Détermine la version des trois images OpenMinutes. Les tags publiés suivent les versions du projet:

- `0.1` : dernier correctif de la branche 0.1
- `0.1.3` : exemple de version exacte
- évitez `latest` et n’incluez pas le préfixe `v` (`0.1`, pas `v0.1`)

Le `worker`, le `web` et le `bot` doivent toujours partager le même tag. Consultez les releases disponibles sur https://github.com/dennisklappe/openminutes/releases.

Pour une première installation, `0.1` est le choix recommandé.

### Dns Name Label

Crée le préfixe DNS public Azure utilisé pour accéder à OpenMinutes. Il ne doit pas contenir `http://`, `/`, `.` ni espaces.

Spécifications Azure:

- entre 3 et 63 caractères;
- lettres minuscules, chiffres et tirets;
- doit commencer par une lettre;
- doit se terminer par une lettre ou un chiffre;
- les tirets ne peuvent pas être en début ou en fin;
- globalement unique dans la région Azure sélectionnée.

Exemple valide: `openminutes-clysss`.

Après le déploiement, l’URL est affichée dans `openMinutesUrl`. Elle aura approximativement cette forme:

`http://openminutes-clysss.<region>.azurecontainer.io:3000`

Pour vérifier la disponibilité du label avant le déploiement, utilisez Azure CLI dans la région choisie:

```bash
az container create \
  --dry-run \
  --resource-group <nom-du-groupe> \
  --name verification-dns-openminutes \
  --image mcr.microsoft.com/azuredocs/aci-helloworld \
  --location francecentral \
  --dns-name-label openminutes-clysss
```

Vous pouvez aussi lancer un test de résolution DNS:

```bash
nslookup openminutes-clysss.francecentral.azurecontainer.io
```

Une absence de résultat n’est pas une preuve absolue de disponibilité: Azure vérifie l’unicité lors du déploiement réel. Si le nom est refusé, ajoutez un identifiant aléatoire, par exemple `openminutes-clysss-42`.

### Open Minutes Secret

Clé utilisée par OpenMinutes pour chiffrer les secrets enregistrés dans l’application. Cette valeur est obligatoire pour OpenMinutes. Le template Azure ne définit aucune longueur minimale.

Générez une valeur forte et aléatoire, sans espaces ni retours à la ligne:

```bash
openssl rand -hex 32
```

Conservez précieusement cette valeur. La modifier après la première configuration peut rendre illisibles les informations déjà chiffrées. Utilisez exactement la même valeur pour toutes les mises à jour GitHub Actions.

Ne partagez pas cette clé ni ne la placez dans le README.

### Postgres Password

Mot de passe administrateur PostgreSQL utilisé dans les conteneurs. Le template Azure ne définit aucune longueur minimale.

Générez-le avec des caractères hexadécimaux sans ambiguïté dans une URL PostgreSQL:

```bash
openssl rand -hex 24
```

Conservez aussi cette valeur et ne la changez pas après le déploiement. C’est le mot de passe administrateur du serveur PostgreSQL Flexible et il doit permettre aux conteneurs web et worker de se connecter à la base.

### Location

Paramètre technique ARM contenant la région Azure complète ou identifiant Azure. Sa valeur peut généralement rester `[resourceGroup().location]`. Dans France Central, l’emplacement ARM attendu est `francecentral`.

Ne confondez pas `Location` avec `Dns Name Label`: `Location` choisit la région; `Dns Name Label` choisit seulement le préfixe du nom DNS public.

## Déploiement initial

1. Cliquez sur **Deploy to Azure**.
2. Sélectionnez l’abonnement **Microsoft Azure Sponsorship**.
3. Sélectionnez ou créez un groupe de ressources.
4. Choisissez **France Central** si vous souhaitez cette région.
5. Entrez `0.1` pour **Open Minutes Tag**.
6. Entrez un **Dns Name Label** unique selon les règles ci-dessus.
7. Générez les deux secrets indiqués ci-dessus.
8. Lancez le déploiement.
9. Conservez le mot de passe PostgreSQL et `OPENMINUTES_SECRET`.
10. Ouvrez l’URL affichée par `openMinutesUrl`.

La première configuration se fait depuis l’interface OpenMinutes.

## Mise à jour automatique

Le workflow GitHub Actions vérifie toutes les six heures la dernière release d’OpenMinutes. Lorsqu’une nouvelle release est disponible, il redéploie le groupe de conteneurs avec le nouveau tag.

Cette mise à jour redéploie les conteneurs mais conserve Azure PostgreSQL Flexible Server et le volume Azure Files OpenMinutes.

### Paramétrage automatique depuis GitHub Codespaces

Le dépôt fournit `scripts/configure-github-action.sh` pour créer les variables et secrets GitHub Actions utilisés par le workflow. Le script doit être lancé depuis une **instance GitHub Codespaces** du dépôt; il refuse volontairement les exécutions hors Codespaces.

Créez une instance avec **Code > Codespaces > Create codespace on main**, attendez son démarrage, puis lancez:

```bash
cd /workspaces/openminutes-azure
bash scripts/configure-github-action.sh
```

Prérequis dans le Codespace:

- `gh` installé et authentifié avec `gh auth login`;
- accès en écriture sur les variables et secrets du dépôt;
- Azure CLI connecté avec `az login` si vous voulez que le script récupère automatiquement le Subscription ID et le Tenant ID;
- un identifiant d'application Microsoft Entra déjà configuré pour une fédération OIDC GitHub Actions.

Le script demande:

- groupe de ressources Azure;
- région Azure, par exemple `francecentral`;
- DNS Name Label utilisé au déploiement;
- Azure Subscription ID;
- Azure Tenant ID;
- Azure Client ID de l'application OIDC;
- `OPENMINUTES_SECRET`;
- mot de passe PostgreSQL.

Les cinq secrets sont envoyés à GitHub avec `gh secret set` depuis l'entrée masquée du terminal ou depuis les variables d'environnement correspondantes. Les mots de passe ne sont ni affichés, ni écrits dans le dépôt ni conservés dans le script.

Une aide non interactive est disponible avec un aperçu sans écriture:

```bash
bash scripts/configure-github-action.sh --dry-run
```

Les valeurs peuvent aussi être fournies avec les variables d'environnement suivantes:

- `AZURE_RESOURCE_GROUP`;
- `AZURE_LOCATION`;
- `OPENMINUTES_DNS_LABEL`;
- `AZURE_SUBSCRIPTION_ID`;
- `AZURE_TENANT_ID`;
- `AZURE_CLIENT_ID`;
- `OPENMINUTES_SECRET`;
- `POSTGRES_PASSWORD`.

Exemple entièrement argumenté:

```bash
bash scripts/configure-github-action.sh \
  --repo clysss/openminutes-azure \
  --resource-group rg-openminutes \
  --location francecentral \
  --dns-label openminutes-clysss \
  --subscription-id <subscription-id> \
  --tenant-id <tenant-id> \
  --client-id <client-id>
```

Dans cet exemple, les deux mots de passe sont saisis masqués par le terminal.

Le script configure uniquement les variables et secrets GitHub. Il ne crée ni application Microsoft Entra ni fédération OIDC: configurez-les avant de lancer l'action, puis accordez à l'identité Azure au moins `Contributor` sur le groupe de ressources.

### Variables GitHub

Dans **Settings > Secrets and variables > Actions**:

Variables:

- `AZURE_RESOURCE_GROUP`: nom du groupe de ressources Azure;
- `AZURE_LOCATION`: région Azure, par exemple `francecentral`;
- `OPENMINUTES_DNS_LABEL`: exactement la même valeur que celle utilisée au premier déploiement.

Secrets:

- `AZURE_CLIENT_ID`;
- `AZURE_TENANT_ID`;
- `AZURE_SUBSCRIPTION_ID`;
- `OPENMINUTES_SECRET`: exactement la valeur du premier déploiement;
- `POSTGRES_PASSWORD`: exactement la valeur du premier déploiement.

Configurez une identité Microsoft Entra avec une fédération OIDC GitHub pour la branche `main` de ce dépôt, puis accordez-lui au minimum `Contributor` sur le groupe de ressources Azure.

Le workflow peut aussi être lancé manuellement depuis **Actions** avec un tag optionnel tel que `0.1.3`.

## Sauvegardes

Avant une mise à niveau majeure, sauvegardez PostgreSQL avec Azure Database: sauvegarde automatique ou export explicite. Les données OpenMinutes sont conservées sur Azure Files lors du remplacement du groupe de conteneurs.

## Source officielle

- Projet: https://github.com/dennisklappe/openminutes
- Releases: https://github.com/dennisklappe/openminutes/releases
