# OpenMinutes sur Azure

Ce depot deploye OpenMinutes avec Docker Compose sur une VM Azure Ubuntu.

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fclysss%2Fopenminutes-azure%2Ffeature%2Fcaddy-minimal%2Fazuredeploy.json)

## Parametres

- **Public Domain Name**: domaine complet que vous controllez, par exemple `meetings.example.com`.
- **Open Minutes Version**: `0.1` pour suivre les patches de la branche 0.1, ou une version exacte comme `0.1.3`.
- **Vm Size**: `Standard_B2s` par defaut.
- **Location**: region Azure.

Le champ DNS Azure separe n'est pas demande. Le modele derive un petit DNS Azure uniquement pour la reference publique de la VM.

## HTTPS

Le template installe Docker Compose, Caddy et les conteneurs OpenMinutes officiels. Caddy publie OpenMinutes sur les ports `80` et `443`.

Avant le deploiement:

1. Creez un enregistrement DNS `A` pour le domaine complet.
2. Pointez ce domaine vers l'adresse IP publique affichee apres le deploiement.
3. Ouvrez les ports TCP `80` et `443` dans le NSG Azure.

Callback Google:

```text
https://meetings.example.com/api/oauth/google/callback
```

Callback Microsoft:

```text
https://meetings.example.com/api/oauth/microsoft/callback
```

Le port `3000` reste interne a Docker Compose.

## Mise a jour

```bash
cd /opt/openminutes
docker compose --profile local pull
docker compose --profile local up -d
```

Sauvegarde PostgreSQL:

```bash
docker compose exec -T db pg_dump -U openminutes -Fc openminutes > openminutes-$(date +%F).dump
```

Sources:

- OpenMinutes: https://github.com/dennisklappe/openminutes
- Documentation HTTPS: https://github.com/dennisklappe/openminutes/blob/main/docs/reverse-proxy.md
