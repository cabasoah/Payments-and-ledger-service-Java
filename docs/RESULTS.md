# Results

Numbers from real runs only. Each entry says what was run, against what, and from where. Raw output is in [`load/results/`](../load/results/).

## 2026-12-17: Azure free tier, payment flow (k6)

**Target:** the Azure deployment from [DEPLOY-AZURE.md](DEPLOY-AZURE.md), region `canadacentral`, image `090e68c-dirty-…`, built from `main` at merge commit `090e68c`. The "dirty" suffix comes from an uncommitted Terraform lock-file change. The image copies only `pom.xml` and `src/`, so the app code is exactly `090e68c`.
- **App:** Container Apps on the Consumption plan, one replica with 0.5 vCPU and 1 GiB.
- **Database:** PostgreSQL 16 Flexible Server, B1MS.

**Client:** k6 v2.4.0 in Docker (`grafana/k6:2.4.0`) on the author's Windows machine in Canada, over a home internet connection. All timings include that network path.

**Load:** [`load/payment-flow.js`](../load/payment-flow.js) with 5 virtual users for 2 minutes, from 2026-12-17 00:59:54 to 01:01:57 UTC.
- **Each iteration:** create a 10.50 CAD payment (with an Idempotency-Key), capture it, get it, then sleep 1 s.
- **Warm-up:** the app was warm. `setup()` waits for health before timing starts, and setup requests aren't counted.

```bash
MSYS_NO_PATHCONV=1 docker run --rm -v "$PWD/load:/load" \
  -e BASE_URL=https://payments-ledger.ashymushroom-adf0b225.canadacentral.azurecontainerapps.io \
  -e VUS=5 -e DURATION=2m -e RESULT_FILE=/load/results/2026-12-17-azure-payment-flow.json \
  grafana/k6:2.4.0 run --quiet /load/payment-flow.js
```

| Requests | Median | p95 | p99 | Max |
|---|---|---|---|---|
| All measured (1,410) | 86.3 ms | 129.3 ms | 286.3 ms | 509.8 ms |
| Create payment (470) | 83.5 ms | 114.3 ms | 228.0 ms | 509.8 ms |
| Capture (470) | 100.5 ms | 203.4 ms | 305.4 ms | 447.8 ms |
| Get payment (470) | 72.6 ms | 100.9 ms | 130.3 ms | 400.1 ms |

- **Failed requests:** 0 of 1,410 (0.00%). A failure means a 4xx/5xx response or no response at all.
- **Checks:** 1,880 of 1,880 passed: create returned 201, capture returned 200, and get returned 200 with status `CAPTURED`.
- **Throughput:** 470 iterations at 3.87 per second. This was set by the 5 users and the 1 s sleep, not by a limit in the app.

Raw output: [`2026-12-17-azure-payment-flow.json`](../load/results/2026-12-17-azure-payment-flow.json) and [`.txt`](../load/results/2026-12-17-azure-payment-flow.txt).

## 2026-12-17: Azure free tier, cold start

The app scales to zero when idle. This measures the first load of `/swagger-ui.html` (following redirects) after 10 minutes with no requests, from the same machine. Command: `APP_URL=https://payments-ledger.ashymushroom-adf0b225.canadacentral.azurecontainerapps.io scripts/azure-cold-start.sh 5 10`.

| Sample (UTC) | HTTP | First load |
|---|---|---|
| 01:12:44 | 200 | 32.5 s |
| 01:23:27 | 200 | 42.4 s |
| 01:33:55 | 200 | 27.4 s |
| 01:44:27 | 200 | 32.4 s |
| 01:55:10 | 200 | 42.2 s |

**Median 32.5 s, range 27.4–42.4 s** (5 samples, all counted as cold). Once the app was running, requests took about 0.2 s; an earlier spot check of `/actuator/health` at 00:49 UTC gave 0.22 s and 0.21 s.

Raw output: [`2026-12-17-azure-cold-start.txt`](../load/results/2026-12-17-azure-cold-start.txt).

## Caveats

- **One k6 run and five cold-start samples, on one day, from one location.** The figures show the order of magnitude, not a benchmark.
- **The light load (5 users) measures latency, not capacity.** No run has looked for the limits of the 0.5 vCPU app or the B1MS database.
- **The target is a shared public demo.** Other traffic during the runs can't be ruled out, but none is known.
