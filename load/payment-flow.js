// Payment-flow load test: create -> capture -> get, at light load.
//
// Measures only: there are no pass/fail thresholds. setup() waits for the app
// to be up first, so a cold start (scale-to-zero) is not part of the numbers.
//
// Run it with Docker (see load/README.md):
//   docker run --rm -v "$PWD/load:/load" -e BASE_URL=https://... \
//     grafana/k6:2.4.0 run /load/payment-flow.js

import http from 'k6/http';
import { check, sleep } from 'k6';
import { Rate, Trend } from 'k6/metrics';

const BASE_URL = (__ENV.BASE_URL || 'http://localhost:8080').replace(/\/$/, '');
const VUS = Number(__ENV.VUS || 5);
const DURATION = __ENV.DURATION || '2m';
const RESULT_FILE = __ENV.RESULT_FILE || '';

// Only the measured requests (not setup's wake-up calls) go into these.
const flowDuration = new Trend('flow_req_ms', true);
const flowFailed = new Rate('flow_req_failed');
// Per-step latency, so the summary shows create, capture and get separately.
const createDuration = new Trend('step_create_ms', true);
const captureDuration = new Trend('step_capture_ms', true);
const getDuration = new Trend('step_get_ms', true);

export const options = {
  scenarios: {
    payment_flow: {
      executor: 'constant-vus',
      vus: VUS,
      duration: DURATION,
    },
  },
  setupTimeout: '180s',
  summaryTrendStats: ['med', 'p(95)', 'p(99)', 'avg', 'min', 'max'],
};

const JSON_HEADERS = { 'Content-Type': 'application/json' };

export function setup() {
  // Wake the app (it may have scaled to zero) and wait until it is healthy.
  for (let i = 0; i < 18; i++) {
    const res = http.get(`${BASE_URL}/actuator/health`, { timeout: '60s', tags: { name: 'setup' } });
    if (res.status === 200 && res.json('status') === 'UP') {
      break;
    }
    sleep(5);
  }
  const merchant = http.post(
    `${BASE_URL}/v1/merchants`,
    JSON.stringify({ name: `k6 load test ${new Date().toISOString()}` }),
    { headers: JSON_HEADERS, tags: { name: 'setup' } },
  );
  if (merchant.status !== 201) {
    throw new Error(`Could not create the test merchant: HTTP ${merchant.status} ${merchant.body}`);
  }
  return { merchantId: merchant.json('id') };
}

function record(res, stepTrend) {
  stepTrend.add(res.timings.duration);
  flowDuration.add(res.timings.duration);
  // Same rule as k6's http_req_failed: a 4xx/5xx or no response is a failure.
  flowFailed.add(res.status === 0 || res.status >= 400);
}

function key(step) {
  return `k6-${step}-${__VU}-${__ITER}-${Date.now()}`;
}

export default function (data) {
  const created = http.post(
    `${BASE_URL}/v1/payments`,
    JSON.stringify({
      merchantId: data.merchantId,
      amount: 1050,
      currency: 'CAD',
      cardToken: 'tok_visa_ok',
    }),
    { headers: { ...JSON_HEADERS, 'Idempotency-Key': key('create') }, tags: { name: 'create' } },
  );
  record(created, createDuration);
  if (!check(created, { 'create: 201': (r) => r.status === 201 })) {
    sleep(1);
    return;
  }
  const id = created.json('id');

  const captured = http.post(`${BASE_URL}/v1/payments/${id}/capture`, null, {
    headers: { 'Idempotency-Key': key('capture') },
    tags: { name: 'capture' },
  });
  record(captured, captureDuration);
  check(captured, { 'capture: 200': (r) => r.status === 200 });

  const fetched = http.get(`${BASE_URL}/v1/payments/${id}`, { tags: { name: 'get' } });
  record(fetched, getDuration);
  check(fetched, {
    'get: 200': (r) => r.status === 200,
    'get: CAPTURED': (r) => r.status === 200 && r.json('status') === 'CAPTURED',
  });

  sleep(1);
}

function fmt(ms) {
  return ms === undefined ? '-' : `${ms.toFixed(1)} ms`;
}

function trendLine(label, metric) {
  if (!metric) {
    return `${label.padEnd(22)} (no data)`;
  }
  const v = metric.values;
  return `${label.padEnd(22)} med ${fmt(v.med).padStart(10)}   p95 ${fmt(v['p(95)']).padStart(10)}   p99 ${fmt(v['p(99)']).padStart(10)}   max ${fmt(v.max).padStart(10)}`;
}

export function handleSummary(data) {
  const m = data.metrics;
  const failed = m.flow_req_failed.values;
  const lines = [
    '',
    `Target: ${BASE_URL}   VUs: ${VUS}   Duration: ${DURATION}`,
    `Measured requests (excl. setup): ${failed.passes + failed.fails}   Iterations: ${m.iterations ? m.iterations.values.count : 0}`,
    `Failed requests: ${failed.passes} of ${failed.passes + failed.fails} (${(failed.rate * 100).toFixed(2)}%)`,
    `Checks passed: ${m.checks.values.passes} of ${m.checks.values.passes + m.checks.values.fails}`,
    trendLine('all measured requests', m.flow_req_ms),
    trendLine('create', m.step_create_ms),
    trendLine('capture', m.step_capture_ms),
    trendLine('get', m.step_get_ms),
    '',
  ];
  const out = { stdout: lines.join('\n') };
  if (RESULT_FILE) {
    out[RESULT_FILE] = JSON.stringify(data, null, 2);
  }
  return out;
}
