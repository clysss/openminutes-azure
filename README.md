# OpenMinutes sur Azure

Ce dépôt déploie OpenMinutes avec Docker Compose sur une seule VM Azure Ubuntu.

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fclysss%2Fopenminutes-azure%2Fmain%2Fazuredeploy.json)

Le déploiement utilise le `compose.yaml` officiel d'OpenMinutes:

- PostgreSQL;
- web;
- worker;
- bot;
- Whisper optionnel via le profil local.

## Bonus indépendant : enregistreur audio

[Ouvrir l'enregistreur audio dans Chrome](https://clysss.github.io/openminutes-azure/)

Cet outil est **totalement indépendant d'OpenMinutes et de son déploiement
Azure**. Il enregistre localement le son d'un onglet Chrome, avec microphone
facultatif, sans serveur applicatif.

Le lien sera disponible après activation de GitHub Pages et publication depuis
`main`. Le [guide de l'enregistreur](enregistreur-audio/README.md) décrit cette
activation ainsi que l'utilisation locale.

## Paramètres Azure

- **Open Minutes Version**: `0.1` pour suivre les patches de cette branche, ou une version exacte comme `0.1.3`. Évitez `latest`.
- **Public Domain Name**: nom DNS complet que vous contrôlez. Caddy configure automatiquement HTTPS.
- **Vm Size**: `Standard_B2s` est recommandé pour démarrer; il fournit 2 vCPU et 4 Go de RAM.
- **Location**: région Azure du déploiement.

`OPENMINUTES_SECRET` est généré automatiquement sur la VM avec:

```bash
echo "OPENMINUTES_SECRET=$(openssl rand -hex 32)" > .env
```

Le mot de passe PostgreSQL reste à sa valeur par défaut du `compose.yaml` officiel. Il n'est pas demandé au portail.

## Accès à OpenMinutes

Après le déploiement, ouvrez **openMinutesUrl** dans **Outputs** du déploiement Azure.

L'URL HTTPS utilise le **Public Domain Name** saisi:

```text
https://<nom-de-domaine-complet>/
```

Caddy est installé sur la VM en dehors de Docker Compose. Il écoute sur les ports `80` et `443` et reverse-proxy vers `127.0.0.1:3000`.

Les ports `80` et `443` sont ouverts automatiquement par le modèle Azure.

Les callbacks OAuth sont:

```text
https://<nom-de-domaine-complet>/api/oauth/google/callback
https://<nom-de-domaine-complet>/api/oauth/microsoft/callback
```

## Post-déploiement

1. Ouvrez Azure Portal.
2. Dans le groupe de ressources, ouvrez la VM **openminutes-vm**, puis son IP publique pour relever l'adresse IPv4.
3. Après le déploiement, créez un enregistrement DNS `A` pour le domaine complet saisi.
4. Pointez ce DNS vers l'adresse IPv4 publique relevée.
5. Attendez la propagation DNS puis ouvrez `https://<nom-de-domaine-complet>/`.

## Mise à jour

Dans GitHub Actions, lancez manuellement **Update OpenMinutes containers** avec
une version numérique (`0.5.2`) ou une branche de version (`0.5`). Consultez les
notes de version avant de changer de branche mineure. Il n'y a pas de mise à
jour automatique.

L'action sauvegarde la base PostgreSQL, le volume de données et `.env` dans un
répertoire privé sous `/opt/openminutes/backups` sur la VM, puis met à jour
`OPENMINUTES_TAG`, télécharge les images et redémarre les conteneurs en
attendant leur disponibilité. Elle vérifie que Caddy est actif et que l'URL
HTTPS répond avant la mise à jour ; ensuite, elle vérifie la version à la fois
en local et à travers Caddy. Elle conserve le fichier Compose existant et ne reconfigure ni
Caddy ni les ressources réseau. L'URL `OPENMINUTES_PUBLIC_URL` doit utiliser
HTTPS sur le port 443 et disposer d'un certificat valide. Azure Run Command peut
installer ou utiliser une extension de la VM.

Conservez aussi une copie des sauvegardes **hors de la VM**, en protégeant
`.env` : `OPENMINUTES_SECRET` est nécessaire pour déchiffrer les secrets.
Les sauvegardes sont prises pendant que l'application fonctionne ; elles ne
constituent pas un instantané coordonné. En cas d'échec après une migration,
consultez la [procédure officielle de restauration](https://github.com/dennisklappe/openminutes/blob/main/docs/upgrading.md#back-up-first).
Une migration ne peut pas être annulée simplement en revenant à une ancienne
version. L'action ne restaure pas automatiquement les données.

### Construire une révision du fork sur la VM

L'action manuelle **Build OpenMinutes on Azure VM** prend le dernier commit de
la branche `main` de `clysss/openminutes` à chaque lancement et construit les
images web, worker et bot sur la VM existante. Si Whisper local est actif, elle
le construit et le redémarre aussi. Le commit est figé pour toute la durée du
déploiement. L'action utilise les mêmes secrets, variables et environnement
`production` que l'action de mise à jour. Elle ne s'exécute pas automatiquement
à chaque nouveau commit. Le dépôt source doit rester public.

Prévoyez du temps, de l'espace disque et de la mémoire pour la compilation sur
la VM. Le redémarrage du bot et du worker peut interrompre les réunions et
traitements en cours : lancez l'action pendant une période de maintenance.
Elle construit les images avant de redémarrer, sauvegarde la base, le volume et
`.env` sous `/opt/openminutes/backups`, puis vérifie les images, Caddy et la
connexion interne au navigateur du bot. Elle ne modifie pas les fichiers
Compose existants ni `.env`. Les sources extraites restent temporairement sous
`/tmp/openminutes-source.*`.

L'action enregistre la configuration utilisée dans
`/opt/openminutes/compose.local-build.yaml`. Une exécution ultérieure de
**Update OpenMinutes containers** revient aux images officielles et peut retirer
les modifications du fork ; relancez la construction du fork après une mise à
jour compatible. Les migrations peuvent rendre impossible un retour en arrière
sans restauration. Ne publiez pas le port interne `3001` du bot. En cas
d'échec après le redémarrage, consultez les journaux et la sauvegarde indiquée ;
aucune restauration automatique n'est effectuée.

## Configuration GitHub Actions depuis Codespaces

Depuis une instance GitHub Codespaces du dépôt:

```bash
bash scripts/configure-github-action.sh
```

Le script configure les variables et secrets nécessaires aux actions Azure.
Il crée ou réutilise une application Entra, configure la fédération OIDC et
attribue le rôle **Contributor au groupe de ressources** et **Reader à la
souscription** pour faciliter sa découverte par Azure Login. Reader permet de
lire les ressources de la souscription sans les modifier ; Contributor permet
aussi de modifier les ressources réseau du groupe, même si l'action de mise à
jour ne le fait pas. Il faut donc des droits suffisants sur Entra, la
souscription et le dépôt GitHub.
L'environnement GitHub `production` doit exister ; les secrets ou variables
Azure définis à ce niveau doivent être supprimés avant d'exécuter le script,
car ils priment sur les valeurs du dépôt.

Pour contrôler les changements prévus sans modifier Azure ni GitHub :

```bash
bash scripts/configure-github-action.sh --dry-run
```

Le script peut demander une authentification interactive et sélectionner
localement une souscription Azure. Utilisez `--subscription-id` et, si plusieurs
applications portent le même nom, `--client-id` pour choisir explicitement.
La vérification effective de la connexion OIDC nécessite ensuite une exécution
GitHub Actions.

## Sources

- OpenMinutes: https://github.com/dennisklappe/openminutes
- Installation: https://openminut.es/docs/getting-started
- Dimensionnement: https://openminut.es/docs/sizing
- Mise à jour: https://openminut.es/docs/upgrading
