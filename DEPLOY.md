# Lirva — Deployment Guide

## Architecture

```
Browser  →  Vercel (React SPA)  →  Supabase (Postgres + Auth + Realtime)
                                        ↓
                                   PostgREST API (auto-generated)
```

**No backend needed.** Supabase provides the database, auth, API and realtime — the React app talks directly to it via the JS client.

---

## Step 1: Create the Supabase project

1. Go to [supabase.com/dashboard](https://supabase.com/dashboard) → **New project**
2. Choose **London (eu-west-2)** as the region
3. Set a strong database password — save it somewhere safe
4. Once the project is provisioned, copy:
   - **Project URL** (e.g. `https://abc123.supabase.co`)
   - **anon public key** (from Settings → API)

## Step 2: Run the SQL migrations

Open the **SQL Editor** in your Supabase dashboard and run the migrations **in order**:

1. `015_sql_migration.sql` — methodology library tables (risks, procedures, overlays)
2. `016_engagement_planning.sql` — engagement planning module (entities, engagements, phases, sprints, review points, audit areas, audit log, date engine, seed data)
3. `017_rls_policies.sql` — row-level security (firm_members table, RLS policies, helper functions)

Each file is wrapped in `BEGIN; ... COMMIT;` so it runs as a single transaction.

### Verify the setup

After running all three, run this in the SQL Editor:

```sql
-- Check tables
SELECT tablename FROM pg_tables
WHERE schemaname = 'public'
ORDER BY tablename;

-- Check RLS is enabled
SELECT tablename, rowsecurity FROM pg_tables
WHERE schemaname = 'public' AND rowsecurity = true;

-- Check policies
SELECT tablename, policyname FROM pg_policies
WHERE schemaname = 'public'
ORDER BY tablename;
```

You should see ~20 tables, RLS enabled on all engagement tables, and ~30 policies.

## Step 3: Configure Supabase Auth

1. In the Supabase dashboard, go to **Authentication → Providers**
2. **Email** is enabled by default — keep it
3. Optional: enable **Google** or **Microsoft** OAuth for SSO

### Create the first admin user

In the SQL Editor:

```sql
-- After a user signs up via the app, promote them to admin:
INSERT INTO firm_members (user_id, firm_role, active)
SELECT id, 'admin', true
FROM auth.users
WHERE email = 'your-email@example.com';
```

## Step 4: Enable Realtime

1. Go to **Database → Replication**
2. Under **supabase_realtime**, enable these tables:
   - `engagements`
   - `review_sprints`
   - `review_points`
   - `engagement_areas`
   - `phases`

This powers the live-updating UI.

## Step 5: Deploy the React app

### Local development

```bash
cd lirva-app

# Install dependencies
npm install

# Create your env file
cp .env.example .env
# Edit .env with your Supabase URL and anon key

# Start dev server
npm run dev
```

The app runs at `http://localhost:5173`.

### Deploy to Vercel

1. Push the `lirva-app` folder to a GitHub repo
2. Go to [vercel.com](https://vercel.com) → **Import Project** → select the repo
3. Set the **Root Directory** to `lirva-app` (if it's in a subfolder)
4. Add environment variables:
   - `VITE_SUPABASE_URL` = your project URL
   - `VITE_SUPABASE_ANON_KEY` = your anon key
5. Deploy

Vercel auto-detects Vite and builds it. Future pushes to `main` trigger automatic deploys.

### Custom domain

In Vercel project settings → Domains, add `app.lirva.io` (or your chosen domain). Point the DNS CNAME to `cname.vercel-dns.com`.

---

## Step 6: Seed an engagement (first-run test)

After the first user signs up and is promoted to admin, create a test engagement in the SQL Editor:

```sql
-- Create entity
INSERT INTO entities (name, entity_type, jurisdiction, created_by)
VALUES ('Test Ltd', 'Company', 'England & Wales', 'admin');

-- Create engagement
INSERT INTO engagements (entity_id, template_id, name, period_end, report_date, status, created_by)
VALUES (1, 1, 'Test Ltd — 31 Dec 2026 statutory audit', '2026-12-31', '2027-03-31', 'Planning', 'admin');

-- Generate phases
SELECT fn_populate_phases(1);

-- Add the 18 audit areas
INSERT INTO engagement_areas (engagement_id, area_code, risk_level, status)
SELECT 1, code, 'Lower', 'Not started'
FROM unnest(ARRAY['CSH','REC','INV','PPE','PAY','LON','PRV','LEA','EQY','REV','PUR','EXP','PRL','TAX','GCN','MOJ','RPT','EST']) AS code;
```

Then open the app and navigate to the engagement — you should see all five tabs with live data.

---

## Project structure

```
lirva-app/
├── 017_rls_policies.sql        # RLS migration
├── .env.example                # Environment template
├── index.html                  # HTML entry point
├── package.json
├── tsconfig.json
├── vite.config.ts
└── src/
    ├── main.tsx                # App entry
    ├── App.tsx                 # Router
    ├── vite-env.d.ts           # Env types
    ├── styles/
    │   └── global.css          # Design tokens, reset, utilities
    ├── lib/
    │   └── supabase.ts         # Supabase client init
    ├── types/
    │   └── database.ts         # TypeScript types matching the schema
    ├── contexts/
    │   └── AuthContext.tsx      # Auth state + firm role
    ├── hooks/
    │   ├── useEngagements.ts   # Engagement queries
    │   └── useRealtimeSubscription.ts  # Realtime helper
    ├── components/
    │   ├── Layout.tsx           # Top nav + container
    │   └── tabs/
    │       ├── SetupTab.tsx     # Engagement dates + entity info
    │       ├── TimelineTab.tsx  # Milestones + phases
    │       ├── SprintsTab.tsx   # Review sprints with gate badges
    │       ├── ReviewPointsTab.tsx  # Raise/clear review points
    │       └── AuditAreasTab.tsx    # 18-area grid with status
    └── pages/
        ├── LoginPage.tsx        # Email/password auth
        ├── PortfolioPage.tsx    # Dashboard + engagement table
        └── EngagementPage.tsx   # Tabbed engagement view
```

---

## What's next (Phase 2+)

- **Stakeholder management page** — assign team members to engagements
- **Calendar integration** — Microsoft Graph API for Outlook event creation
- **New engagement wizard** — guided flow with entity lookup and template selection
- **Engagement creation from UI** — currently the new engagement route needs building
- **Multi-firm tenancy** — add `firm_id` to scope data per practice
- **Audit log viewer** — read-only table with filters for regulatory inspections
- **ISA 315R risk linkage** — connect engagement areas to the methodology library
