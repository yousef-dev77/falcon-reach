# Falcon ERP / Falcon Gold

React + TypeScript + Vite frontend with Supabase PostgreSQL, Auth and database RPCs.

## Local development

1. Install Node.js 20 or later.
2. Copy `.env.example` to `.env.local` and configure your own test Supabase project. Use only the publishable/anon key, never a service-role key.
3. Run `npm install` and `npm run dev`.
4. Open `http://localhost:8080/gold/login` for Falcon Gold or `/auth` for ERP.

Apply the existing ERP migrations and Gold migrations in chronological order to an isolated test database. Assign an authorized test user and branch. See [implementation notes](docs/FALCON_GOLD_IMPLEMENTATION.md).

## Hosting

Use Vercel for a hosted application. The Vercel Supabase integration provides `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`; the Vite configuration maps only these two public values into the client build. Do not expose `SUPABASE_SECRET_KEY`, service-role, JWT, or PostgreSQL credentials to browser code.

Set the Vercel Production Branch to `feature/gold-erp` for the current acceptance deployment. Confirm the integration is connected to an isolated test Supabase project before deploying.

Use GitHub Pages only for an isolated development demonstration with fictional data, not live business transactions or commercial production use. A separate hosting service or VPS is appropriate for commercial production. See [deployment guide](docs/DEPLOYMENT.md).

The development branch is feature/gold-erp. Do not deploy against the live database before migration and authorization acceptance tests.
