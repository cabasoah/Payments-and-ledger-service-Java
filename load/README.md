# Load tests

k6 scripts, run from the `grafana/k6` Docker image, so nothing needs installing. Results go in [`results/`](results/), and the numbers are written up in [docs/RESULTS.md](../docs/RESULTS.md).

## payment-flow.js

Each virtual user repeats this loop:
1. Create a 10.50 CAD payment with `tok_visa_ok` and a unique `Idempotency-Key`.
2. Capture the payment.
3. Get the payment.
4. Sleep 1 s.

Before the timed part starts, `setup()` waits for `/actuator/health` to report UP, so a scale-to-zero cold start isn't counted. Then it creates one merchant.

The script only measures; it has no pass/fail thresholds. The summary shows each step's median, p95, p99 and max, and the failed-request count. These figures cover only the timed requests, not the setup calls.

From the repository root (Git Bash):

```bash
MSYS_NO_PATHCONV=1 docker run --rm -v "$PWD/load:/load" \
  -e BASE_URL=https://<your-app>.azurecontainerapps.io \
  -e VUS=5 -e DURATION=2m \
  -e RESULT_FILE=/load/results/$(date -u +%F)-azure-payment-flow.json \
  grafana/k6:2.4.0 run --quiet /load/payment-flow.js
```

- `BASE_URL` defaults to `http://localhost:8080`. `VUS` defaults to 5 and `DURATION` to `2m`.
- `MSYS_NO_PATHCONV=1` stops Git Bash on Windows from rewriting the `/load` paths. On macOS or Linux, leave it out.
- The timings include the network between the machine running k6 and the app, so results from different places aren't comparable.
- Every run creates real rows: one merchant, and one payment per iteration. Against a shared deployment, keep the load light.

## Cold start (Azure)

[`scripts/azure-cold-start.sh`](../scripts/azure-cold-start.sh) `[samples] [idle-minutes]` waits the idle time before each sample, then times the first load of `/swagger-ui.html`. It prints each sample, then the median and range. It skips any sample that came back in under 2 s, because the app was probably already running.
