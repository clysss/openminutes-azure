# OpenMinutes sur Azure

Ce dépôt fournit un bouton **Deploy to Azure** pour OpenMinutes et met à jour automatiquement les conteneurs publiés par le projet.

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fclysss%2Fopenminutes-azure%2Fmain%2Fazuredeploy.json)

## Ce qui est déployé

- PostgreSQL 17
- OpenMinutes web, worker et bot
- Deux volumes Azure Files pour PostgreSQL et les données
- Une adresse IP publique avec nom DNS Azure

Les images utilisées sont celles publiées officiellement dans `ghcr.io/dennisklappe`.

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

Pour vérifier la disponibilité du label sans créer de ressources, utilisez Azure CLI:

```bash
az container show \
  --resource-group <nom-du-groupe> \
  --name openminutes
```

Cette commande vérifie un conteneur existant, pas la disponibilité globale préalable. Pour tester explicitement un FQDN, cherchez son résolution DNS avec:

```bash
nslookup openminutes-clysss.francecentral.azurecontainer.io
```

Si l’adresse ne renvoie pas d’enregistrement, elle n’est pas nécessairement libre: Azure impose aussi l’unicité au moment du déploiement. N’utilisez donc jamais un nom générique ou déjà utilisé. Vous pouvez ajouter votre nom ou un identifiant aléatoire court au label.

### Open Minutes Secret

Clé utilisée par OpenMinutes pour chiffrer les secrets enregistrés dans l’application. Cette valeur est obligatoire et doit avoir **au moins 32 caractères** dans ce template.

Générez une valeur forte et aléatoire, sans espaces ni retours à la ligne:

```bash
openssl rand -hex 32
```

Conservez précieusement cette valeur. La modifier après la première configuration peut rendre illisibles les informations déjà chiffrées. Utilisez exactement la même valeur pour toutes les mises à jour GitHub Actions.

Ne partagez pas cette clé ni ne la placez dans le README.

### Postgres Password

Mot de passe administrateur PostgreSQL utilisé dans les conteneurs. Ce template exige **au moins 16 caractères**.

Générez-le sans caractères spéciaux pouvant compliquer une URL PostgreSQL:

```bash
openssl rand -base64 24 | tr -d '\n' '/+' | tr '//' 'AB'
```

Cette méthode peut produire uniquement des caractères faciles à utiliser dans `DATABASE_URL`. Conservez aussi cette valeur et ne la changez pas lors des mises à jour, sinon le nouveau web et le nouveau worker ne pourront pas se reconnecter à PostgreSQL.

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

Cette mise à jour redéploie les conteneurs mais conserve les volumes Azure Files PostgreSQL et OpenMinutes.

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

Avant une mise à niveau majeure, sauvegardez PostgreSQL et conservez une copie des volumes Azure Files. Les données PostgreSQL et OpenMinutes ne sont pas supprimées lors du remplacement du groupe de conteneurs.

## Source officielle

- Projet: https://github.com/dennisklappe/openminutes
- Releases: https://github.com/dennisklappe/openminutes/releases
