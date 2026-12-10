-- Metadata only. No customer rows, user details, credentials or function bodies.
\echo 'Legacy relations accessible to authenticated (review remaining row policies and view security):'
SELECT c.relname, c.relkind, c.relrowsecurity,
       coalesce(array_to_string(c.reloptions,','),'') AS view_options,
       EXISTS(SELECT 1 FROM pg_policy p WHERE p.polrelid=c.oid AND p.polname='gold_registered_legacy_deny') AS gold_deny
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relkind IN ('r','p','v','m','f')
AND left(c.relname,5)<>'gold_'
AND (has_table_privilege('authenticated',c.oid,'SELECT') OR has_table_privilege('authenticated',c.oid,'INSERT') OR has_table_privilege('authenticated',c.oid,'UPDATE') OR has_table_privilege('authenticated',c.oid,'DELETE'))
ORDER BY c.relkind,c.relname;
\echo 'Legacy SECURITY DEFINER functions executable by browser roles (onboarding release blockers until reviewed):'
SELECT p.proname,pg_get_function_identity_arguments(p.oid) AS arguments,
has_function_privilege('anon',p.oid,'EXECUTE') AS anon_execute,
has_function_privilege('authenticated',p.oid,'EXECUTE') AS authenticated_execute
FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
WHERE n.nspname='public' AND p.prosecdef AND left(p.proname,5)<>'gold_'
AND (has_function_privilege('authenticated',p.oid,'EXECUTE') OR has_function_privilege('anon',p.oid,'EXECUTE'))
ORDER BY p.proname,arguments;
