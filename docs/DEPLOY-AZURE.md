# Deploying to Azure (free tier)

A step-by-step guide to deploying the free-tier setup in [infra/azure](../infra/azure), starting from no Azure account at all.

**What you get:**
- One container on **Azure Container Apps**, with HTTPS on a `*.azurecontainerapps.io` address.
- An **Azure Database for PostgreSQL** Flexible Server (B1MS, 32 GB), in `canadacentral`.
- A log workspace and a budget alert.

The container image is hosted on the **GitHub Container Registry** (ghcr.io).

**Cost: designed to fit inside the Azure free offers, not guaranteed to be $0.** Check the current terms on Microsoft's pages, since they change:
- **Container Apps:** each subscription gets a monthly free grant of 180,000 vCPU-seconds, 360,000 GiB-seconds and 2 million requests ([pricing](https://azure.microsoft.com/pricing/details/container-apps/), [billing](https://learn.microsoft.com/azure/container-apps/billing)).
  - The app uses 0.5 vCPU and 1 GiB, so the grant covers about **100 hours of the app running per month**.
  - It scales to zero when idle, and costs nothing while it's at zero.
- **PostgreSQL:** the free account includes 750 hours a month of a B1MS server, 32 GB of storage and 32 GB of backup storage ([guide](https://learn.microsoft.com/azure/postgresql/flexible-server/how-to-deploy-on-azure-free-account)).
  - This lasts **12 months, and only for new Azure customers**.
  - To keep the 12-month services after the first 30 days, you must **upgrade to pay-as-you-go**. Services still running after the 12 months are billed at normal rates ([free services](https://azure.microsoft.com/pricing/free-services/)).
- **Log Analytics:** capped at 0.1 GB of ingestion per day.
- **ghcr.io:** free for public images.

**Things that would cost money:**
- running past the 12 months;
- more than about 100 app-hours in a month, for example if someone keeps hitting the public URL. The app never runs more than one copy, which caps the worst case.

**Not production-ready.** It's a public demo with no authentication. See [what it is not ready for](#not-production-ready) at the end.

> Azure changes its portal from time to time. If a button or menu name below doesn't match exactly, look for the closest equivalent.

---

## 1. Create an Azure account

1. Go to https://azure.microsoft.com/free and choose **Try Azure for free** (or **Start free**).
2. Sign in with a Microsoft account, or create one.
3. Enter your details, verify your phone number, and enter a card. A card is required even for the free account, but you aren't charged unless you upgrade and go past the free amounts.
4. When it's ready, the portal opens at https://portal.azure.com.

> Within the first 30 days, decide whether to **upgrade to pay-as-you-go**. Without that, the subscription is disabled after 30 days (or when the trial credit runs out), including the 12-month free database. Upgrading keeps the free amounts, but anything beyond them is billed.

## 2. Secure the account and set a safety-net budget

1. Turn on **multi-factor authentication** for your Microsoft account at https://account.microsoft.com/security.
2. In the portal, search for **Cost Management**, open **Budgets**, then choose **+ Add**.
   1. Scope: your subscription.
   2. Choose a small monthly amount, add an alert at 80% (actual and forecasted), and enter your email.

   The Terraform also creates a budget, but only for its own resource group. This one covers the whole subscription.

## 3. Install the tools (Windows)

Use **Git Bash** for all commands in this guide. It comes with Git for Windows.

1. Install **Docker Desktop** from https://www.docker.com/products/docker-desktop/ and make sure it's running.
2. Install Terraform and the Azure CLI:
   ```bash
   winget install Hashicorp.Terraform Microsoft.AzureCLI
   ```
3. Close and reopen Git Bash, then check that they're installed:
   ```bash
   terraform -version     # 1.6 or newer
   az version
   docker version
   ```

## 4. Log in to Azure from the terminal

```bash
az login                                 # a browser opens; sign in
az account show --query id -o tsv        # prints your subscription id; copy it
```

If you have more than one subscription, pick the free one first: `az account set --subscription "<name or id>"`.

You don't need to register Azure resource providers by hand. Terraform registers the four it uses (`Microsoft.App`, `Microsoft.DBforPostgreSQL`, `Microsoft.OperationalInsights`, `Microsoft.Consumption`) on the first run.

## 5. Choose a region

The setup deploys everything to one region, set by `location` in `terraform.tfvars`. It defaults to **Canada Central**. Azure has two regions in Canada:

| Region | `location` value | Where | Notes |
|---|---|---|---|
| **Canada Central** | `canadacentral` (default) | Toronto | Azure's main Canadian region, with more services. **Recommended.** |
| Canada East | `canadaeast` | Quebec City | Smaller, and doesn't have availability zones ([region details](https://www.azurespeed.com/Information/AzureRegions/CanadaEast)). Use it only if Canada Central fails the checks below and Canada East passes them. |

Both keep your data in Canada. PostgreSQL Flexible Server is listed for both regions ([overview](https://learn.microsoft.com/azure/postgresql/flexible-server/overview)). Some subscriptions, especially free ones, can't create every service in every region, so check yours before deploying:

1. Is Container Apps offered in the region? Look for your region in the output:
   ```bash
   az provider show -n Microsoft.App \
     --query "resourceTypes[?resourceType=='managedEnvironments'].locations | [0]" -o tsv \
     | tr '\t' '\n' | grep -i canada
   ```
2. Can your subscription create the free database size (B1MS) there? You should see a `Standard_B1ms` line:
   ```bash
   az postgres flexible-server list-skus --location canadacentral -o table | grep -i b1ms
   ```

What to do with the result:
- **Both checks pass for Canada Central:** keep the default. You don't need to set `location`.
- **Canada Central fails and Canada East passes both checks:** add `location = "canadaeast"` to `terraform.tfvars` in step 7.
- **Neither Canadian region passes:** run the same checks with a nearby US region (e.g. `eastus`) and use that.

## 6. Let Docker push to the GitHub Container Registry

The deploy script pushes the image to `ghcr.io/<your-github-username>/payments-ledger`, and Azure pulls it from there.

1. On GitHub, go to **Settings**, then **Developer settings**, then **Personal access tokens**, then **Tokens (classic)**, and choose **Generate new token (classic)**.
2. Give it a name (e.g. `ghcr push`), an expiry, and only the **`write:packages`** scope. Copy the token.
3. Log Docker in. Paste the token when it asks for a password:
   ```bash
   docker login ghcr.io -u <your-github-username>
   ```

## 7. Get the code and configure it

1. Clone the repository and check out `main`. The Azure files must be merged into `main` first.
   ```bash
   git clone https://github.com/cabasoah/Payments-and-ledger-service-Java.git
   cd Payments-and-ledger-service-Java
   ```
2. Make sure CI is green on the commit you're deploying (the badge on the README).
3. Create your Terraform variables file. It's git-ignored, so it stays on your machine.
   ```bash
   cp infra/azure/terraform.tfvars.example infra/azure/terraform.tfvars
   ```
   Edit it and set:
   - `subscription_id` to the id from step 4;
   - `image` to `ghcr.io/<your-github-username>/payments-ledger`, all lowercase;
   - `alert_email` to your email.
   - only if step 5 told you to: `location = "canadaeast"` (or the region you picked).

## 8. Deploy

```bash
./scripts/azure-deploy.sh
```

What it does:
1. Runs `terraform init`.
2. Builds the Docker image, tags it with the git commit, and pushes it to ghcr.io.
3. Checks that the image can be pulled **without logging in**, because that's how Azure pulls it.

   **On the first run this check fails**, because new GitHub packages are private. Make the package public, once:
   1. On GitHub, open your profile, then **Packages**, then **payments-ledger**, then **Package settings**.
   2. Under **Danger Zone**, choose **Change visibility**, then **Public**.
   3. Run `./scripts/azure-deploy.sh` again.

   The image contains only the compiled app, with no secrets. The database password is passed in by Azure at runtime.
4. Creates everything else: the resource group, Postgres server and database, log workspace, Container Apps environment and app, and the budget. Type `yes` when Terraform asks.

   The first run takes several minutes, mostly creating the database.
5. Waits until `/actuator/health` reports `UP`, then prints the app's URLs.

> **Keep `infra/azure/terraform.tfstate`.** It's how Terraform knows what it created. It also contains the database password, so never commit or share it. It's git-ignored.

## 9. Check that it works

```bash
./scripts/azure-app-url.sh                   # prints the App, Swagger UI and Health URLs
URL=https://<host-from-above>

curl -s $URL/actuator/health                 # {"status":"UP"}
```

The app **scales to zero** when idle. The first request after a quiet spell waits while a new copy starts, and later requests are fast. In one set of 5 measurements, the first load of the Swagger UI after 10 idle minutes took a median of **32.5 s** (range 27.4–42.4 s); see [RESULTS.md](RESULTS.md#2026-12-17-azure-free-tier-cold-start).

Open `$URL/swagger-ui.html` in a browser, or run the payment walkthrough:

```bash
MERCHANT=$(curl -s -X POST $URL/v1/merchants \
  -H 'Content-Type: application/json' -d '{"name":"Acme Coffee"}' | jq -r .id)
PAYMENT=$(curl -s -X POST $URL/v1/payments -H 'Content-Type: application/json' \
  -H "Idempotency-Key: $(date +%s%N)" \
  -d "{\"merchantId\":\"$MERCHANT\",\"amount\":1050,\"currency\":\"CAD\",\"cardToken\":\"tok_visa_ok\"}" | jq -r .id)
curl -s -X POST $URL/v1/payments/$PAYMENT/capture -H "Idempotency-Key: $(date +%s%N)"
curl -s -X POST $URL/v1/payments/$PAYMENT/refunds -H 'Content-Type: application/json' \
  -H "Idempotency-Key: $(date +%s%N)" -d '{"amount":300}'
curl -s $URL/v1/payments/$PAYMENT

# An over-refund is rejected with 422 REFUND_EXCEEDS_CAPTURED (7.50 is left; this asks for 8.00):
curl -s -X POST $URL/v1/payments/$PAYMENT/refunds -H 'Content-Type: application/json' \
  -H "Idempotency-Key: $(date +%s%N)" -d '{"amount":800}'
```

(`jq` is optional: `winget install jqlang.jq`. Without it, copy the ids by hand.)

**View the logs** (the first time, `az` offers to install the `containerapp` extension; say yes):
```bash
az containerapp logs show -g payments-ledger-rg -n payments-ledger --tail 100
az containerapp logs show -g payments-ledger-rg -n payments-ledger --follow
```

**Redeploy after a code change:** commit it, then run `./scripts/azure-deploy.sh` again. The URL stays the same.

**Use it from Claude Desktop:** the MCP server runs on your machine over stdio (see the README). It isn't deployed to Azure, and the Azure database only accepts connections from Azure services, so point Claude Desktop at your local database.

## 10. Watch the free amounts

- In the portal, search for **Subscriptions**, open yours, then open **Free services**. It shows how much of each 12-month free amount you've used.
- **Cost Management** then **Cost analysis**, scoped to the `payments-ledger-rg` resource group, shows any actual charges.

## 11. Tear it down

```bash
./scripts/azure-teardown.sh        # type 'yes' to confirm; deletes everything, including the database
```

If the Terraform state is lost, delete the resource group instead. Everything this setup creates is inside it:
```bash
az group delete --name payments-ledger-rg
```

Then confirm nothing is left:
1. In the portal, **Resource groups** no longer lists `payments-ledger-rg`.
2. The next day, check **Cost Management** for any ongoing charges.
3. Optional: delete the image from your GitHub **Packages**.

---

## Troubleshooting

| Symptom | Likely cause and fix |
|---|---|
| `Not logged in to Azure` | Run `az login`. If you have several subscriptions, also run `az account set --subscription <id>`. |
| `Missing required tool: …` | Reopen Git Bash after installing, or check your `PATH`. |
| `Cannot connect to the Docker daemon` / `failed to connect to the docker API` | Start Docker Desktop. |
| `Push failed` / `denied` from ghcr.io | Run `docker login ghcr.io -u <username>` with a classic token that has `write:packages`. Make sure `image` in `terraform.tfvars` uses your username, in lowercase. |
| `The image isn't publicly pullable yet (HTTP 403)` | Expected on the first run. Make the package public (step 8), then run the script again. |
| Postgres creation fails with `LocationIsOfferRestricted` or a quota or capacity error | Free subscriptions can't create every service in every region. Run the region checks in step 5, set `location` in `terraform.tfvars` to a region that passes them, run `./scripts/azure-teardown.sh` to remove anything half-created, then deploy again. |
| Budget creation fails (`not supported for this subscription type` or similar) | Set `create_budget = false` in `terraform.tfvars` and rely on the subscription budget from step 2. |
| `azure-deploy.sh` stops partway | Fix the error and run it again. Terraform picks up where it left off. |
| The app never reports `UP` | Look at the logs (step 9). Usual causes: the image can't be pulled (not public), or the app can't reach the database (check that the `allow-azure-services` firewall rule exists on the Postgres server). |
| First request is slow, then fast | Expected: the app scaled to zero and is starting again. |
| Budget alert email | Something is using more than the free amounts. Check **Cost analysis**, and tear down if you're not using it. |

## Not production-ready

This is a demo setup. Known gaps:

1. **No authentication.** Anyone with the URL can create merchants and payments and use up the free compute. The money is fake, there's never more than one copy of the app running, and the budget alerts by email. API keys come in Phase 3.
2. **Database reachable from all of Azure.** The firewall's "allow Azure services" rule admits any Azure-hosted IP, not just this app. It still needs the 32-character password, and TLS is required. VNet integration would close this (see `docs/DECISIONS.md`).
3. **The app connects as the database admin user.** There's no app-specific user with fewer privileges, and no password rotation.
4. **Local Terraform state**, holding the DB password in plaintext, with no locking.
5. **Cold starts** after idle periods, one replica, single-zone database, and 7-day backups. Teardown deletes all data.
6. **Flyway migrates on startup.** That's fine with one replica, but risky with several.
7. **Supply chain**: a public image with a mutable tag, base images not pinned by digest, and no signing.
8. **Operations**: logs only, capped at 0.1 GB a day. No metrics, alerts on errors, or CD pipeline; deploys run from a laptop.
