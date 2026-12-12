# OpenMinutes sur Azure

Ce dépôt fournit un bouton **Deploy to Azure** pour OpenMinutes et met à jour automatiquement les conteneurs publiés par le projet.

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fclysss%2Fopenminutes-azure%2Fmain%2Fazuredeploy.json)

## Ce qui est déployé

- PostgreSQL 17
- OpenMinutes web, worker et bot
- Deux volumes Azure Files pour PostgreSQL et les données
- Une adresse IP publique avec nom DNS Azure

Les images utilisées sont celles publiées officiellement dans `ghcr.io/dennisklappe`.

## Déploiement initial

1. Cliquez sur **Deploy to Azure**.
2. Choisissez ou créez un groupe de ressources.
3. Saisissez un nom DNS globalement unique.
4. Générez `OPENMINUTES_SECRET` avec au moins 32 caractères aléatoires.
5. Générez aussi un mot de passe PostgreSQL avec au moins 16 caractères aléatoires.
6. Lancez le déploiement.
7. Ouvrez l’URL affichée par `openMinutesUrl`.

Conservez `OPENMINUTES_SECRET` et `POSTGRES_PASSWORD`: ils doivent rester identiques lors des mises à jour.

## Mise à jour automatique

Le workflow GitHub Actions vérifie toutes les six heures la dernière release d’OpenMinutes. Lorsqu’une nouvelle release est disponible, il redéploie le groupe de conteneurs avec le nouveau tag.

### Variables GitHub

Dans **Settings > Secrets and variables > Actions**:

Variables:
- `AZURE_RESOURCE_GROUP`
- `AZURE_LOCATION` (`westeurope`, par exemple)
- `OPENMINUTES_DNS_LABEL`

Secrets:
- `AZURE_CLIENT_ID`
- `AZURE_TENANT_ID`
- `AZURE_SUBSCRIPTION_ID`
- `OPENMINUTES_SECRET`
- `POSTGRES_PASSWORD`

Configurez une identité Microsoft Entra avec une fédération OIDC GitHub pour la branche `main` de ce dépôt, puis accordez-lui au minimum `Contributor` sur le groupe de ressources Azure.

Le workflow peut aussi être lancé manuellement depuis **Actions** avec un tag optionnel tel que `0.1.3`.

## Sauvegardes

Avant une mise à niveau majeure, sauvegardez PostgreSQL et conservez une copie des volumes Azure Files. Les données PostgreSQL et OpenMinutes ne sont pas supprimées lors du remplacement du groupe de conteneurs.
