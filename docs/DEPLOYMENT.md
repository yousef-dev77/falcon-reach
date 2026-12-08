# Independent deployment

## Vercel application deployment

1. Import `yousef-dev77/falcon-reach` into Vercel.
2. Set Framework Preset to Vite, Root Directory to `./`, Build Command to `npm run build`, and Output Directory to `dist`.
3. Set the Production Branch to `feature/gold-erp` for the current acceptance deployment.
4. Connect the Vercel Supabase integration to an isolated test Supabase project and enable the variables for Production and Preview. The Vite configuration reads only `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` and maps those two public values into the client build.
5. Never add `SUPABASE_SECRET_KEY`, service-role keys, JWT secrets, or PostgreSQL credentials under a `VITE_` name. Those credentials must remain server-side.
6. Trigger a new deployment after connecting the integration and setting the branch. Confirm the build completes before testing login.

The Vercel/Supabase integration creates environment variables; it does not apply the SQL migrations, seed reference data, create application users, or validate row-level security. Those database tasks must be completed separately against the isolated test project before real transactions are tested.

## Test preview on GitHub Pages

GitHub Pages hosts static frontend files, not PostgreSQL, Auth or Edge Functions. The test backend must be provided separately by Supabase. The preview is publicly accessible, so use fictional test data only. Do not use Pages to run the commercial ERP or process real customer payments or identities.

1. Create or select an isolated Supabase test project. Apply the required ERP and Gold SQL migrations in order and create a test branch and authorized test account. Test RPCs and RLS before using the preview.
2. In repository Settings → Pages → Build and deployment, set Source to GitHub Actions. Allow the feature/gold-erp branch in the github-pages environment deployment rules if required.
3. In Settings → Secrets and variables → Actions → Variables, create `STAGING_SUPABASE_URL` and `STAGING_SUPABASE_PUBLISHABLE_KEY` for the isolated test project, then `ENABLE_PAGES_PREVIEW` with value `true`. Never use the service-role key or production database.
4. Push to feature/gold-erp to trigger the Pages workflow. The deployment job publishes the actual URL in the Actions run. Expected project path is /falcon-reach/gold/login/ when the default GitHub Pages domain is used.
5. Set the test Supabase Auth site/redirect URL to the actual preview URL. Deploy required Edge Functions separately if testing ERP user administration.

The Vite Pages mode sets the base path. The deployment creates static route entry points for the known React routes and a fallback 404 page. The frontend build does not migrate or provision any database.

## Production

Use a commercial hosting service or VPS, serve the Vite build with SPA fallback to index.html, and configure a separate production Supabase project or managed PostgreSQL/Auth environment. Set HTTPS, enforce authorization and backups, and validate real financial posting before launch. GitHub remains the source code repository, and the project is not dependent on any editor or proprietary preview service.
