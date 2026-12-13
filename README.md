# OpenMinutes sur Azure

Ce dépôt déploie OpenMinutes avec Docker Compose sur une seule VM Azure Ubuntu.

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fclysss%2Fopenminutes-azure%2Fmain%2Fazuredeploy.json)

Le déploiement utilise le `compose.yaml` officiel d'OpenMinutes:

- PostgreSQL;
- web;
- worker;
- bot;
- Whisper optionnel via le profil local.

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

Sauvegardez avant une mise à niveau importante:

```bash
cd /opt/openminutes
sudo docker compose exec -T db pg_dump -U openminutes -Fc openminutes > openminutes-$(date +%F).dump
sudo docker compose run --rm --no-deps --user root -v "$PWD:/backup" --entrypoint tar web czf /backup/openminutes-data-$(date +%F).tgz -C /data .
```

Conservez `.env`; `OPENMINUTES_SECRET` permet de déchiffrer les secrets enregistrés.

Puis utilisez les commandes officielles d'OpenMinutes:

```bash
cd /opt/openminutes
sudo docker compose pull
sudo docker compose up -d
```

Caddy reste actif hors de Docker Compose et n'est pas recréé par la mise à jour OpenMinutes. Le script `sudo /opt/openminutes/update.sh <tag>` conserve la liaison du port `3000` à `127.0.0.1` lorsqu'il télécharge le fichier Compose officiel.

## Configuration GitHub Actions depuis Codespaces

Depuis une instance GitHub Codespaces du dépôt:

```bash
bash scripts/configure-github-action.sh
```

Le script configure les variables et secrets nécessaires aux actions Azure.

## Sources

- OpenMinutes: https://github.com/dennisklappe/openminutes
- Installation: https://openminut.es/docs/getting-started
- Dimensionnement: https://openminut.es/docs/sizing
- Mise à jour: https://openminut.es/docs/upgrading
