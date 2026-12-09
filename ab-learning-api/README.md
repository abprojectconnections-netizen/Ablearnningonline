# AB Learning API

Go API backed by MySQL for the AB Learning Flutter application. It provides
JWT authentication, role protected dashboards, course management and the
Instructor, Corporate, Employer, and Administration MVP workflows.

## Run locally

```bash
cp .env.example .env
docker compose up --build -d
curl http://localhost:8080/api/v1/health
```

The MySQL initialization scripts create schema and development seed accounts
on first startup. Seed accounts use `password123`:

| Role | Email |
|---|---|
| Learner | `learner@ablearning.com` |
| Instructor | `krit@ablearning.com` |
| Corporate Admin | `corp@ablearning.com` |
| Corporate Manager | `manager@ablearning.com` |
| Employer | `employer@ablearning.com` |
| Administration | `admin@ablearning.com` |

These accounts and credentials are for local development only. Change or
remove them before deploying a shared or production environment.

## Payments (test mode only)

The default gateway is the built-in sandbox: no network calls, and the app
completes the payment itself. To try Stripe Checkout **in test mode**:

1. In the Stripe dashboard (test mode), copy a secret key `sk_test_...`.
2. Forward webhooks to the API with the Stripe CLI and copy the `whsec_...`
   it prints:
   ```bash
   stripe listen --forward-to localhost:8080/api/v1/payments/webhook/stripe \
     --events checkout.session.completed,checkout.session.async_payment_succeeded,checkout.session.async_payment_failed,checkout.session.expired
   ```
3. Start the API with `PAYMENT_PROVIDER=stripe`, `STRIPE_SECRET_KEY` and
   `STRIPE_WEBHOOK_SECRET` set (see `.env.example`). Keep them out of Git.
4. In the web app, buy a course: you are sent to Stripe's page. Pay with the
   test card `4242 4242 4242 4242` (any future date, any CVC). Stripe sends
   you back to the Learn tab, and the course unlocks when the webhook arrives.

Safety: any key that is not `sk_test_`/`rk_test_` stops the API at startup,
live-mode sessions and events are refused, and `PAYMENT_MODE` must stay
`sandbox`. Live payments need explicit written approval first.

## Connect Flutter

By default, Flutter uses the real API at `http://localhost:8080/api/v1`.
Override it for a device or deployed backend with:

```bash
flutter run --dart-define=API_BASE_URL=https://api.example.com/api/v1
```

Mock mode is opt-in with `--dart-define=USE_MOCK_API=true`.

## Validation

```bash
go test ./...
go vet ./...
```

Role access is checked by the API middleware and domain handlers. The API
does not treat hidden Flutter navigation as an authorization boundary.

## Performance smoke (k6)

`perf/smoke.js` ramps to 20 virtual users for about a minute over the public
catalog and the signed-in learner pages. It fails on any unexpected status,
more than 1% errors, or latency over budget (catalog p95 < 300 ms, learner
pages p95 < 400 ms). CI runs it on every push (job "Performance smoke").
It is a regression check, not a capacity test.

```bash
# All virtual users share one IP, so raise the per-IP limit for this run only.
RATE_LIMIT_REQUESTS=1000000 docker compose up --build -d
docker run --rm --network host -v "$PWD/perf:/perf" grafana/k6:1.4.2 run /perf/smoke.js
docker compose up -d   # back to the normal rate limit
```

Never point it at production.
