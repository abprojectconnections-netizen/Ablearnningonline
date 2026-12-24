# AB LEARNING — MVP workspace

[![CI](https://github.com/ablearning/ab-learning/actions/workflows/ci.yml/badge.svg)](https://github.com/ablearning/ab-learning/actions/workflows/ci.yml) [![Codecov](https://codecov.io/gh/ablearning/ab-learning/branch/main/graph/badge.svg)](https://codecov.io/gh/ablearning/ab-learning)

This repository contains a Flutter client and a Go/MySQL API for the AB LEARNING
MVP described in `01-screens-spec.md` and
`developer-handoff/01-implementation-overview.md`.

## What's in this workspace
- `ab_learning_app/` — Flutter app with learner learning flows and role
  dashboards/workflows. The real Go API is the default; mock data is opt-in.
- `ab-learning-api/` — Go API with MySQL persistence, JWT authentication,
  role-based endpoints, migrations, development seed data, and test-mode
  payment support.

## Phase status
- **Phase 1 — learner foundation:** core screens are connected to the API and
  covered by widget tests and web + Windows E2E journeys in CI.
- **Phase 2 — business & operations:** Instructor, Corporate Admin/Manager,
  Employer, and Administration workflows are implemented against API
  endpoints.
- **Phase 3 — scale & reporting:** API includes reporting, moderation, payouts,
  and operational modules; staging, monitoring and a production e-mail
  provider remain release work.

## Backend status
Go API (`ab-learning-api/`) runs on MySQL with JWT auth + role-based access:
- **Instructor:** courses CRUD, sections/lessons, image/video upload (MIME-sniffed, local storage), submit for review, dashboard, revenue
- **Admin:** course moderation (approve/reject), user management (edit/suspend), payments + refunds, dashboard
- **Corporate:** dashboard, employee management, learning paths and assignments
- **Employer:** dashboard

## Run locally

Start the local MySQL + API + Mailpit stack:
```bash
cd ab-learning-api
docker compose up --build -d
curl http://localhost:8080/api/v1/health
```

Run Flutter Web against that API:
```bash
cd ../ab_learning_app
flutter pub get
flutter run -d chrome --web-port 56901
```

For Android Emulator, set `--dart-define=API_BASE_URL=http://10.0.2.2:8080/api/v1`.
Mock mode is opt-in with `--dart-define=USE_MOCK_API=true`.

Development demo accounts use password `Password123!`: `learner@`,
`instructor@`, `corpadmin@`, `corpmanager@`, `employer@`, and `admin@`
at `ablearning.co`. They are seeded only when `SEED_DEV=true` in the local
Compose stack.

The local Compose stack seeds disposable development data. Do not point it at
shared or production databases.

## Continue the roadmap

1. Run Flutter analysis/tests and Go unit tests; run API integration tests with
   a dedicated MySQL `TEST_DB_DSN`.
2. Exercise login, learner enrollment/progress, instructor course submission,
   admin moderation, corporate assignments, and employer applicant flows
   against the local seeded API.
3. Test Web and Windows on real devices/networks before preparing staging
   (`deployments/staging/RUNBOOK.md`).
4. Keep production payment credentials and deployment separate from the local
   sandbox. Never enable live payment mode as part of local MVP testing.

## Run notes
- Flutter: `cd ab_learning_app && flutter pub get && flutter run`
- Go API: `cd ab-learning-api && go run ./cmd/api`

## Codecov token (CI)

ถ้าต้องการให้ CI อัปโหลดผล coverage ไปที่ Codecov ให้ตั้งค่าสำหรับ `CODECOV_TOKEN` ดังนี้:

1. สมัคร/ล็อกอินที่ https://codecov.io และเพิ่ม repository ของคุณ (หรือเลือก repo ที่มีอยู่)
2. ในหน้า Settings ของโปรเจคบน Codecov หา **Repository Upload Token** (หรือ token ที่ Codecov ให้สำหรับ repo นั้น) แล้วคัดลอกค่า
3. ใน GitHub repo ให้ไปที่ `Settings` → `Secrets and variables` → `Actions` → `New repository secret`
	- ใส่ `Name`: `CODECOV_TOKEN`
	- ใส่ `Value`: (paste) token ที่ได้จาก Codecov

ตัวอย่างการตั้งค่าด้วย `gh` CLI:

```bash
gh secret set CODECOV_TOKEN --body "<your-codecov-token>" --repo ablearning/ab-learning
```

โปรดอย่าเผยแพร่ token นี้ในโค้ด — เก็บเป็น secret ใน GitHub เท่านั้น.

## Codecov badge

ตัวอย่าง badge สำหรับ Codecov (เปลี่ยน `ablearning/ab-learning` และ `main` เป็น repo/branch ของคุณ):

- Public repo (no token required):

	```md
	[![Codecov](https://codecov.io/gh/ablearning/ab-learning/branch/main/graph/badge.svg)](https://codecov.io/gh/ablearning/ab-learning)
	```

- Private repo (if Codecov requires a token in the badge URL):

	```md
	[![Codecov](https://codecov.io/gh/ablearning/ab-learning/branch/main/graph/badge.svg?token=<CODECOV_TOKEN>)](https://codecov.io/gh/ablearning/ab-learning)
	```

วางบรรทัดที่ต้องการใน `README.md` และอย่าใส่ token แบบสาธารณะในไฟล์ — ใช้ GitHub secrets/Codecov settings แทน.
