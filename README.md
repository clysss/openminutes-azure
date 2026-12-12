# OpenMinutes sur Azure

Ce dépôt déploie OpenMinutes avec Docker Compose sur une seule VM Azure Ubuntu.

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fclysss%2Fopenminutes-azure%2Ffeature%2Fcaddy-minimal%2Fazuredeploy.json)

## Paramètres

- **Public Domain Name** : nom DNS complet que vous contrôlez, par exemple `meetings.example.com`.
- **Open Minutes Version** : `0.1` pour suivre les patches de cette branche, ou une version exacte comme `0.1.3`. Évitez `latest`.
- **Vm Size** : `Standard_B2s` par défaut, soit 2 vCPU et 4 Go de RAM.
- **Location** : région Azure.

Les ports `80` et `443` sont ouverts automatiquement par le modèle Azure.

## Post-déploiement

1. Ouvrez Azure Portal.
2. Dans le groupe de ressources créé, ouvrez la VM **openminutes-vm**, puis **IP publique** pour relever son adresse IPv4.
3. Créez après le déploiement un enregistrement DNS `A` pour le domaine complet saisi dans **Public Domain Name**.
4. Pointez cet enregistrement `A` vers l’adresse IPv4 publique obtenue à l’étape précédente.
5. Attendez la propagation DNS puis ouvrez:

```text
https://<nomdedomainecomplet>/
```

Exemple:

```text
https://meetings.example.com/
```

Caddy configure automatiquement le certificat HTTPS et redirige les requêtes vers le service Docker `web:3000`. OpenMinutes reste sur le réseau Docker Compose et ne publie pas le port `3000` sur l'hôte. Le port `3000` ne doit pas être ajouté à l'URL publique.

Les callbacks OAuth sont construits avec ce même domaine:

```text
https://meetings.example.com/api/oauth/google/callback
https://meetings.example.com/api/oauth/microsoft/callback
```

## Mise à jour

Sauvegardez PostgreSQL avant une mise à niveau majeure:

```bash
docker compose exec -T db pg_dump -U openminutes -Fc openminutes > openminutes-$(date +%F).dump
```

Puis utilisez les commandes officielles d’OpenMinutes:

```bash
docker compose --profile local pull
docker compose --profile local up -d
```

## Sources

- OpenMinutes: https://github.com/dennisklappe/openminutes
- Installation: https://openminut.es/docs/getting-started
- HTTPS: https://github.com/dennisklappe/openminutes/blob/main/docs/reverse-proxy.md
