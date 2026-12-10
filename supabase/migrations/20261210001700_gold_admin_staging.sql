-- Platform-controlled staging. A staged shop has no operational login permission.
-- Passwords are handled exclusively by the Supabase Auth Admin API/dashboard.
CREATE FUNCTION public.gold_stage_independent_shop(_user_id uuid,_name text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE _tenant uuid; _branch uuid;
BEGIN
 IF _user_id IS NULL OR _name IS NULL OR length(btrim(_name)) NOT BETWEEN 1 AND 120 THEN
  RAISE EXCEPTION 'Invalid owner or shop name' USING ERRCODE='22023';
 END IF;
 PERFORM 1 FROM auth.users WHERE id=_user_id AND email_confirmed_at IS NOT NULL FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Owner authentication account must exist and be confirmed'; END IF;
 IF EXISTS(SELECT 1 FROM public.gold_tenant_members WHERE user_id=_user_id)
 OR EXISTS(SELECT 1 FROM public.gold_user_access WHERE user_id=_user_id)
 OR EXISTS(SELECT 1 FROM public.user_branch_assignments WHERE user_id=_user_id)
 OR EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=_user_id AND role<>'user') THEN
  RAISE EXCEPTION 'Owner already has business or elevated access; refusing to reassign';
 END IF;
 INSERT INTO public.gold_tenants(name,status) VALUES(btrim(_name),'staged') RETURNING id INTO _tenant;
 INSERT INTO public.branches(code,name,is_active) VALUES('GOLD-'||replace(gen_random_uuid()::text,'-',''),btrim(_name),true) RETURNING id INTO _branch;
 INSERT INTO public.gold_tenant_branches(branch_id,tenant_id) VALUES(_branch,_tenant);
 INSERT INTO public.gold_tenant_members(tenant_id,user_id,member_role) VALUES(_tenant,_user_id,'owner');
 INSERT INTO public.user_branch_assignments(user_id,branch_id,is_primary) VALUES(_user_id,_branch,true);
 INSERT INTO public.gold_user_access(user_id,branch_id,access_role) VALUES(_user_id,_branch,'owner');
 RETURN _tenant;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_stage_independent_shop(uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.gold_stage_independent_shop(uuid,text) TO service_role;
-- Prevent staged/suspended tenant accounts from seeing shared reference or global
-- Gold records through an otherwise permissive legacy policy.
CREATE POLICY gold_tenant_price_scope ON public.gold_price_history AS RESTRICTIVE FOR SELECT TO authenticated
 USING(NOT public.gold_is_registered_user() OR (branch_id IS NOT NULL AND public.gold_has_access(branch_id)));
CREATE POLICY gold_tenant_audit_scope ON public.gold_audit_logs AS RESTRICTIVE FOR SELECT TO authenticated
 USING(NOT public.gold_is_registered_user() OR (branch_id IS NOT NULL AND public.gold_has_access(branch_id)));
-- This view executes using its caller's table policies rather than the owner's privileges.
ALTER VIEW public.product_stock_balance SET (security_invoker=true);
-- Close access to legacy operational routines on this dedicated Gold database.
-- Keep only policy helpers used in RLS; these must be reviewed separately.
DO $$
DECLARE r record;
BEGIN
 FOR r IN SELECT p.oid::regprocedure AS sig FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='public' AND p.prosecdef AND p.prokind='f'
 AND left(p.proname,5)<>'gold_' AND p.prorettype NOT IN ('trigger'::regtype,'event_trigger'::regtype)
 AND p.proname NOT IN ('has_role','has_branch_access','has_permission','has_relation','has_screen_access',
 'get_effective_screen_permissions','is_date_in_open_period','is_postable_account')
 LOOP
  EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC,anon,authenticated',r.sig);
 END LOOP;
END;
$$;
-- Staging is not activation. Do not set a tenant active until remaining policy
-- helpers, storage, Gold RPC reference checks and Auth onboarding are verified.
