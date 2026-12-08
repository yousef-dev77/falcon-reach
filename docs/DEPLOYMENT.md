# Independent deployment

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
