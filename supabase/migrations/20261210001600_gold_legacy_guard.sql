-- Defense in depth for registered Gold businesses. Prevent ordinary browser
-- access to legacy RLS-protected relations that are not part of Gold.
-- This does not certify legacy SECURITY DEFINER functions or unprotected views.
DO $$
DECLARE r record;
BEGIN
 FOR r IN SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
 WHERE n.nspname='public' AND c.relkind IN ('r','p') AND c.relrowsecurity
 AND left(c.relname,5)<>'gold_'
 AND c.relname NOT IN ('branches','profiles','user_roles','user_branch_assignments',
 'cash_boxes','bank_accounts','customers','accounts','currencies','fiscal_periods')
 LOOP
  EXECUTE format('CREATE POLICY gold_registered_legacy_deny ON public.%I AS RESTRICTIVE FOR ALL TO authenticated USING (NOT public.gold_is_registered_user()) WITH CHECK (NOT public.gold_is_registered_user())',r.relname);
 END LOOP;
END;
$$;
-- The legacy global admin policy must not allow a registered shop owner to grant
-- themselves or another user Gold roles.
CREATE POLICY gold_tenant_access_read_guard ON public.gold_user_access AS RESTRICTIVE FOR SELECT TO authenticated
 USING(NOT public.gold_is_registered_user() OR user_id=auth.uid());
CREATE POLICY gold_tenant_access_insert_guard ON public.gold_user_access AS RESTRICTIVE FOR INSERT TO authenticated
 WITH CHECK(NOT public.gold_is_registered_user());
CREATE POLICY gold_tenant_access_update_guard ON public.gold_user_access AS RESTRICTIVE FOR UPDATE TO authenticated
 USING(NOT public.gold_is_registered_user()) WITH CHECK(NOT public.gold_is_registered_user());
CREATE POLICY gold_tenant_access_delete_guard ON public.gold_user_access AS RESTRICTIVE FOR DELETE TO authenticated
 USING(NOT public.gold_is_registered_user());
-- Gold's karat catalog is reference data, not a shop-owned setting.
CREATE POLICY gold_tenant_karat_insert_guard ON public.gold_karats AS RESTRICTIVE FOR INSERT TO authenticated
 WITH CHECK(NOT public.gold_is_registered_user());
CREATE POLICY gold_tenant_karat_update_guard ON public.gold_karats AS RESTRICTIVE FOR UPDATE TO authenticated
 USING(NOT public.gold_is_registered_user()) WITH CHECK(NOT public.gold_is_registered_user());
CREATE POLICY gold_tenant_karat_delete_guard ON public.gold_karats AS RESTRICTIVE FOR DELETE TO authenticated
 USING(NOT public.gold_is_registered_user());
