# Falcon Gold test database installation

Initial installation authorized for the empty Supabase test database on 2026-12-09.

The installation workflow replays the repository migrations in disposable Supabase, then uses the repository secret `FALCON_GOLD_TEST_DB_URL` to check the remote public schema and auth user count. It refuses nonempty targets and does not reset a remote database. Only after the checks pass does it apply pending migrations. Never put the database connection string in source code or logs.

After installation, create the first test user and assign the required branch and gold role. Do not use live customer data until transaction and authorization acceptance tests pass.
