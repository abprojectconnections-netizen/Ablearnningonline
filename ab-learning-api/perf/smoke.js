// Performance smoke test (k6) for the AB LEARNING API.
//
// Purpose: catch gross regressions (slow queries, N+1, errors under
// concurrency) on the main read paths. It is NOT a capacity test: CI runs it
// on a shared runner against the local Docker stack, so the thresholds are
// generous on purpose.
//
// Run against the local stack (the per-IP rate limit must be raised, because
// every virtual user comes from one IP):
//   RATE_LIMIT_REQUESTS=1000000 docker compose up --build -d
//   docker run --rm --network host -v "$PWD/perf:/perf" grafana/k6:1.4.2 run /perf/smoke.js
//
// Never point this at production. BASE_URL defaults to the local API.
import http from 'k6/http';
import { check, group, sleep } from 'k6';

const BASE = __ENV.BASE_URL || 'http://localhost:8080';
const API = `${BASE}/api/v1`;

export const options = {
  scenarios: {
    learners: {
      executor: 'ramping-vus',
      startVUs: 1,
      stages: [
        { duration: '15s', target: 10 },
        { duration: '30s', target: 20 },
        { duration: '10s', target: 0 },
      ],
      gracefulRampDown: '5s',
    },
  },
  thresholds: {
    // Any 5xx or unexpected status fails the run.
    checks: ['rate>0.99'],
    http_req_failed: ['rate<0.01'],
    // Per-group latency budgets (p95 / p99) for the shared CI runner.
    'http_req_duration{group:::public catalog}': ['p(95)<300', 'p(99)<800'],
    'http_req_duration{group:::learner pages}': ['p(95)<400', 'p(99)<1000'],
  },
};

// Signs in once per role (bcrypt is deliberately slow; logging in on every
// iteration would measure password hashing, not the API).
export function setup() {
  const res = http.post(
    `${API}/auth/login`,
    JSON.stringify({ identifier: 'learner@ablearning.co', password: 'Password123!' }),
    { headers: { 'Content-Type': 'application/json' } },
  );
  if (res.status !== 200) {
    throw new Error(`login failed: ${res.status} ${res.body}`);
  }
  const courses = http.get(`${API}/courses?limit=20`).json();
  if (!Array.isArray(courses) || courses.length === 0) {
    throw new Error('catalog is empty: start the stack with SEED_DEV=true');
  }
  return { token: res.json('access_token'), courseIds: courses.map((c) => c.id) };
}

export default function (data) {
  const auth = { headers: { Authorization: `Bearer ${data.token}` } };
  const id = data.courseIds[Math.floor(Math.random() * data.courseIds.length)];

  group('public catalog', () => {
    const res = http.batch([
      ['GET', `${API}/health`],
      ['GET', `${API}/courses?limit=20`],
      ['GET', `${API}/categories`],
      ['GET', `${API}/search?q=flutter`],
      ['GET', `${API}/courses/${id}`],
      ['GET', `${API}/courses/${id}/curriculum`],
      ['GET', `${API}/settings/public`],
    ]);
    res.forEach((r) => check(r, { 'catalog 200': (x) => x.status === 200 }));
  });

  group('learner pages', () => {
    const res = http.batch([
      ['GET', `${API}/me`, null, auth],
      ['GET', `${API}/home`, null, auth],
      ['GET', `${API}/me/courses`, null, auth],
      ['GET', `${API}/notifications`, null, auth],
      ['GET', `${API}/wallet`, null, auth],
      ['GET', `${API}/certificates`, null, auth],
      ['GET', `${API}/courses/${id}/reviews`, null, auth],
    ]);
    res.forEach((r) => check(r, { 'learner 200': (x) => x.status === 200 }));
  });

  group('auth guard', () => {
    // Protected routes must stay closed under load.
    const r = http.get(`${API}/home`, { responseCallback: http.expectedStatuses(401) });
    check(r, { 'anonymous /home is 401': (x) => x.status === 401 });
  });

  sleep(1);
}
