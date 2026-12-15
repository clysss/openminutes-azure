# OpenMinutes on Azure

This repository deploys OpenMinutes with Docker Compose on a single Azure Ubuntu VM.

[![Deploy to Azure](https://aka.ms/deploytoazurebutton)](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2Fclysss%2Fopenminutes-azure%2Fmain%2Fazuredeploy.json)

The deployment uses the official OpenMinutes `compose.yaml`:

- PostgreSQL;
- web;
- worker;
- bot;
- optional Whisper through the local profile.

## Independent bonus: audio recorder

[Open the audio recorder in Chrome](https://clysss.github.io/openminutes-azure/)

This tool is **entirely independent of OpenMinutes and its Azure deployment**.
It records Chrome tab audio locally, with an optional microphone and no
application server. Use the large red button above the instructions to choose
a tab and start recording; click the same button with a white square to stop.

The [recorder guide](enregistreur-audio/README.md) explains how to use it
locally and configure GitHub Pages hosting.

## Azure parameters

- **Open Minutes Version**: `0.1` to follow patches on that release branch, or an exact version such as `0.1.3`. Avoid `latest`.
- **Public Domain Name**: a fully qualified domain name you control. Caddy configures HTTPS automatically.
- **Vm Size**: `Standard_B2s` is recommended to get started; it provides 2 vCPUs and 4 GB of RAM.
- **Location**: the Azure region for the deployment.

`OPENMINUTES_SECRET` is generated automatically on the VM with:

```bash
echo "OPENMINUTES_SECRET=$(openssl rand -hex 32)" > .env
```

The PostgreSQL password retains its default value from the official `compose.yaml`. The portal does not ask for it.

## Accessing OpenMinutes

After deployment, open **openMinutesUrl** in the Azure deployment's **Outputs**.

The HTTPS URL uses the **Public Domain Name** you entered:

```text
https://<fully-qualified-domain-name>/
```

Caddy is installed on the VM outside Docker Compose. It listens on ports `80` and `443` and reverse-proxies to `127.0.0.1:3000`.

The Azure template opens ports `80` and `443` automatically.

The OAuth callbacks are:

```text
https://<fully-qualified-domain-name>/api/oauth/google/callback
https://<fully-qualified-domain-name>/api/oauth/microsoft/callback
```

## After deployment

1. Open Azure Portal.
2. In the resource group, open the **openminutes-vm** VM, then its public IP resource to find the IPv4 address.
3. After deployment, create a DNS `A` record for the fully qualified domain name you entered.
4. Point the record to the public IPv4 address.
5. Wait for DNS propagation, then open `https://<fully-qualified-domain-name>/`.

## Updating

In GitHub Actions, manually run **Update OpenMinutes containers** with a
numeric version (`0.5.2`) or a release branch (`0.5`). Read the release notes
before switching minor release branches. Updates are not automatic.

The workflow backs up PostgreSQL, the data volume, and `.env` to a private
directory under `/opt/openminutes/backups` on the VM. It then updates
`OPENMINUTES_TAG`, pulls the images, restarts the containers, and waits for
them to become available. Before updating, it checks that Caddy is active and
the HTTPS URL responds; afterward, it verifies the version both locally and
through Caddy. It preserves the existing Compose file and does not reconfigure
Caddy or network resources. `OPENMINUTES_PUBLIC_URL` must use HTTPS on port 443
with a valid certificate. Azure Run Command may install or use a VM extension.

Keep a copy of the backups **outside the VM** as well, and protect `.env`:
`OPENMINUTES_SECRET` is required to decrypt secrets. Backups are taken while
the application is running; they are not a coordinated snapshot. If an update
fails after a migration, consult the
[official restore procedure](https://github.com/dennisklappe/openminutes/blob/main/docs/upgrading.md#back-up-first).
Simply reverting to an older version does not undo a migration. The workflow
does not restore data automatically.

### Building a fork revision on the VM

Each manual run of **Update from unofficial clysss/openMinutes** takes the latest commit
on `main` in `clysss/openminutes` and builds the web, worker, and bot images on
the existing VM. If local Whisper is active, it is also built and restarted.
The commit is pinned for the duration of the deployment. This workflow uses
the same secrets, variables, and `production` environment as the update
workflow. It does not run automatically for each new commit. The source
repository must remain public.

Allow enough time, disk space, and memory for compilation on the VM. Restarting
the bot and worker may interrupt ongoing meetings and processing: run this
workflow during a maintenance window. It builds the images before restarting,
backs up the database, volume, and `.env` under `/opt/openminutes/backups`, then
checks the images, Caddy, and the internal connection to the bot's browser.
It does not modify existing Compose files or `.env`. Extracted sources remain
temporarily under `/tmp/openminutes-source.*`.

The workflow saves its configuration in
`/opt/openminutes/compose.local-build.yaml`. A later run of
**Update OpenMinutes containers** switches back to official images and may
remove fork changes; rebuild the fork after a compatible update. Migrations
may prevent rollback without a restore. Do not expose the bot's internal port
`3001`. If a failure occurs after restarting, inspect the logs and the indicated
backup; no automatic restore is performed.

## Stopping and starting the VM

Manually run **Stop and deallocate Azure VM** in GitHub Actions to shut down the
VM gracefully and deallocate it. Compute charges stop after deallocation, but
other resources such as disks may still incur charges. This interrupts meetings
and processing.

Run **Start Azure VM** to start it again. The workflow waits for the VM agent,
then checks Docker, Caddy, the database, web, worker and bot containers, and
the local web endpoint. If OpenMinutes does not become ready, the workflow
prints recent container and service logs in GitHub Actions. These logs may
contain sensitive information and are visible to users who can read the run;
Azure Run Command may truncate its output.
If the VM agent or Run Command is unavailable, inspect Azure boot diagnostics
instead. Both workflows use the same Azure configuration and `production`
environment as the update workflow, and share its concurrency group to avoid
overlapping with updates and builds.

## Configuring GitHub Actions from Codespaces

From a GitHub Codespaces instance for this repository:

```bash
bash scripts/configure-github-action.sh
```

The script configures the variables and secrets required by the Azure workflows.
It creates or reuses an Entra application, configures OIDC federation, and
assigns **Contributor on the resource group** and **Reader on the subscription**
to help Azure Login discover the subscription. Reader allows reading
subscription resources without modifying them; Contributor also allows
modifying the group's network resources, even though the update workflow does
not do so. You therefore need sufficient permissions in Entra, the subscription,
and the GitHub repository.
The GitHub `production` environment must exist; remove any Azure secrets or
variables defined at that level before running the script, because they
override repository-level values.

To inspect planned changes without modifying Azure or GitHub:

```bash
bash scripts/configure-github-action.sh --dry-run
```

The script may request interactive authentication and select an Azure
subscription locally. Use `--subscription-id` and, if multiple applications
share the same name, `--client-id` to select explicitly. Verifying the OIDC
connection requires a subsequent GitHub Actions run.

## Sources

- OpenMinutes: https://github.com/dennisklappe/openminutes
- Installation: https://openminut.es/docs/getting-started
- Sizing: https://openminut.es/docs/sizing
- Upgrading: https://openminut.es/docs/upgrading
