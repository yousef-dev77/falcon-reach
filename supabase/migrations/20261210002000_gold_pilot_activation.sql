-- Dedicated Falcon Gold pilot: fail closed on the old ERP data surface.
-- Does not delete data or change any existing tenant's subscription or login.
-- The legacy ERP browser interface is intentionally not supported on this deployment.
DO $$
DECLARE r record; p record;
BEGIN
 FOR r IN SELECT c.oid,c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
 WHERE n.nspname='public' AND c.relkind IN ('r','p')
 AND NOT EXISTS(SELECT 1 FROM pg_depend d WHERE d.classid='pg_class'::regclass AND d.objid=c.oid AND d.deptype='e')
 LOOP
  EXECUTE format('REVOKE ALL ON TABLE public.%I FROM PUBLIC,anon',r.relname);
  EXECUTE format('REVOKE TRUNCATE,REFERENCES,TRIGGER ON TABLE public.%I FROM authenticated',r.relname);
  IF left(r.relname,5)<>'gold_' THEN
   EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY',r.relname);
   FOR p IN SELECT polname FROM pg_policy WHERE polrelid=r.oid LOOP
    EXECUTE format('DROP POLICY %I ON public.%I',p.polname,r.relname);
   END LOOP;
  END IF;
 END LOOP;
 FOR r IN SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
 WHERE n.nspname='public' AND c.relkind IN ('v','m','f') LOOP
  EXECUTE format('REVOKE ALL ON TABLE public.%I FROM PUBLIC,anon',r.relname);
  IF r.relname NOT IN ('gold_partner_weight_balances','gold_partner_money_balances') THEN
   EXECUTE format('REVOKE ALL ON TABLE public.%I FROM authenticated',r.relname);
  END IF;
 END LOOP;
END;
$$;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC,anon,authenticated;

-- Re-expose only the small set of shared read surfaces required by Gold.
-- Other legacy tables retain their data but have no permissive policies.
CREATE POLICY gold_only_branch_select ON public.branches FOR SELECT TO authenticated USING(public.gold_has_access(id));
CREATE POLICY gold_only_cash_select ON public.cash_boxes FOR SELECT TO authenticated USING(branch_id IS NOT NULL AND public.gold_has_access(branch_id));
CREATE POLICY gold_only_bank_select ON public.bank_accounts FOR SELECT TO authenticated USING(branch_id IS NOT NULL AND public.gold_has_access(branch_id));
CREATE POLICY gold_only_account_select ON public.accounts FOR SELECT TO authenticated USING(public.gold_tenant_account_visible(id));
CREATE POLICY gold_only_customer_select ON public.customers FOR SELECT TO authenticated USING(public.gold_customer_visible(id));
CREATE POLICY gold_only_profile_select ON public.profiles FOR SELECT TO authenticated USING(id=auth.uid());
CREATE POLICY gold_only_role_select ON public.user_roles FOR SELECT TO authenticated USING(user_id=auth.uid());
CREATE POLICY gold_only_assignment_select ON public.user_branch_assignments FOR SELECT TO authenticated
 USING(user_id=auth.uid() AND public.gold_has_access(branch_id));
CREATE POLICY gold_only_currency_select ON public.currencies FOR SELECT TO authenticated USING(public.gold_has_access());
CREATE POLICY gold_only_legacy_period_select ON public.fiscal_periods FOR SELECT TO authenticated
 USING(EXISTS(SELECT 1 FROM public.gold_tenants t WHERE t.status='legacy' AND public.gold_is_tenant_member(t.id)));
GRANT SELECT ON public.branches,public.cash_boxes,public.bank_accounts,public.accounts,public.customers,
 public.profiles,public.user_roles,public.user_branch_assignments,public.currencies,public.fiscal_periods TO authenticated;

-- Never interpret a legacy ERP administrator role as global Gold authorization.
CREATE OR REPLACE FUNCTION public.gold_has_role(_roles text[],_branch_id uuid DEFAULT NULL)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT auth.uid() IS NOT NULL AND EXISTS(
 SELECT 1 FROM public.gold_user_access g WHERE g.user_id=auth.uid() AND g.is_active AND g.access_role=ANY(_roles)
 AND ((_branch_id IS NOT NULL AND public.gold_tenant_branch_boundary(_branch_id)
       AND (g.branch_id IS NULL OR g.branch_id=_branch_id)
       AND EXISTS(SELECT 1 FROM public.user_branch_assignments a WHERE a.user_id=auth.uid() AND a.branch_id=_branch_id))
 OR (_branch_id IS NULL AND g.branch_id IS NULL AND NOT public.gold_is_registered_user()
       AND EXISTS(SELECT 1 FROM public.user_branch_assignments a WHERE a.user_id=auth.uid()))));
$$;
CREATE OR REPLACE FUNCTION public.gold_has_access(_branch_id uuid DEFAULT NULL)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT CASE WHEN auth.uid() IS NULL THEN false
 WHEN _branch_id IS NOT NULL THEN public.gold_has_role(ARRAY['owner','manager','accountant','sales','inventory','cashier','workshop','service']::text[],_branch_id)
 ELSE EXISTS(SELECT 1 FROM public.user_branch_assignments a
 WHERE a.user_id=auth.uid() AND public.gold_has_role(ARRAY['owner','manager','accountant','sales','inventory','cashier','workshop','service']::text[],a.branch_id))
 END;
$$;
DROP POLICY IF EXISTS gold_user_access_admin_manage ON public.gold_user_access;
DROP POLICY IF EXISTS gold_user_access_read ON public.gold_user_access;
CREATE POLICY gold_only_own_access ON public.gold_user_access FOR SELECT TO authenticated USING(user_id=auth.uid());
DROP POLICY IF EXISTS gold_karats_manage ON public.gold_karats;
DROP POLICY IF EXISTS gold_karats_update ON public.gold_karats;

-- No fallback to another business's or old global price data in a registered shop.
DO $$
DECLARE r record; ddl text; replacement text;
BEGIN
 FOR r IN SELECT oid FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname IN ('gold_create_sale','gold_create_scrap_purchase','gold_create_exchange')
 LOOP
  ddl:=pg_get_functiondef(r.oid);
  replacement:=replace(ddl,'OR p.branch_id IS NULL','OR (p.branch_id IS NULL AND NOT public.gold_is_registered_user())');
  IF replacement=ddl THEN RAISE EXCEPTION 'Gold price scope replacement missing'; END IF;
  EXECUTE replacement;
 END LOOP;
 -- The legacy fiscal calendar is not the new independent shop's calendar.
 ddl:=pg_get_functiondef('public.gold_finance_post(uuid,text,uuid,date,text,text,jsonb)'::regprocedure);
 replacement:=replace(ddl,'IF EXISTS(SELECT 1 FROM public.fiscal_periods WHERE is_closed AND _date BETWEEN start_date AND end_date) THEN',
 'IF NOT EXISTS(SELECT 1 FROM public.gold_tenant_branches b JOIN public.gold_tenants t ON t.id=b.tenant_id WHERE b.branch_id=_branch AND t.status<>''legacy'') AND EXISTS(SELECT 1 FROM public.fiscal_periods WHERE is_closed AND _date BETWEEN start_date AND end_date) THEN');
 IF replacement=ddl THEN RAISE EXCEPTION 'Fiscal scope replacement missing'; END IF;
 EXECUTE replacement;
END;
$$;


-- Scope document lookups before checking document state or creator. Missing and
-- inaccessible IDs deliberately produce the same error.
DO $gold_scope$
DECLARE r record; ddl text; replacement text;
BEGIN
 FOR r IN SELECT p.oid,v.rowvar
 FROM (VALUES
 ('gold_approve_stock_transfer','_transfer'),('gold_cancel_stock_transfer','_transfer'),
 ('gold_approve_stock_adjustment','_adjustment'),('gold_cancel_stock_adjustment','_adjustment'),
 ('gold_confirm_sale','_sale'),('gold_cancel_sale','_sale'),('gold_create_sale_return','_sale'),
 ('gold_confirm_sale_return','_return'),('gold_cancel_sale_return','_return'),
 ('gold_confirm_scrap_purchase','_purchase'),('gold_cancel_scrap_purchase','_purchase'),
 ('gold_confirm_exchange','_exchange'),('gold_cancel_exchange','_exchange'),
 ('gold_confirm_partner_ledger_adjustment','_adjustment'),('gold_cancel_partner_ledger_adjustment','_adjustment'),
 ('gold_send_workshop_order','_order'),('gold_cancel_workshop_order','_order'),('gold_return_workshop_items','_order')
 ) v(name,rowvar) JOIN pg_proc p ON p.proname=v.name AND p.pronamespace='public'::regnamespace
 LOOP
  ddl:=pg_get_functiondef(r.oid);
  replacement:=regexp_replace(ddl,
    'IF NOT FOUND THEN[[:space:]]+RAISE EXCEPTION [^;]+;[[:space:]]+END IF;',
    format('IF NOT FOUND OR NOT public.gold_has_access(%s.branch_id) THEN RAISE EXCEPTION %L USING ERRCODE = %L; END IF;',r.rowvar,'المستند غير متاح لهذا الحساب','42501'));
  IF replacement=ddl THEN RAISE EXCEPTION 'Missing document scope: %',r.oid::regprocedure; END IF;
  EXECUTE replacement;
 END LOOP;
END;
$gold_scope$;

-- Stock transfers must stay inside a business even if a service administrator
-- later assigns a person to more than one tenant.
CREATE FUNCTION public.gold_check_transfer_tenant() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE s uuid; d uuid;
BEGIN
 SELECT tenant_id INTO s FROM public.gold_tenant_branches WHERE branch_id=NEW.branch_id;
 SELECT tenant_id INTO d FROM public.gold_tenant_branches WHERE branch_id=NEW.destination_branch_id;
 IF s IS DISTINCT FROM d THEN RAISE EXCEPTION 'لا يمكن نقل مخزون بين محلين مستقلين' USING ERRCODE='42501'; END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_check_transfer_tenant() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER gold_transfer_tenant_guard BEFORE INSERT OR UPDATE OF branch_id,destination_branch_id
 ON public.gold_stock_transfers FOR EACH ROW EXECUTE FUNCTION public.gold_check_transfer_tenant();

-- Block the legacy RPC surface and expose only reviewed Gold endpoints.
DO $$
DECLARE r record;
BEGIN
 FOR r IN SELECT p.oid::regprocedure AS sig,p.proname FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='public' AND p.prokind='f' AND (p.prosecdef OR left(p.proname,5)='gold_')
 AND NOT EXISTS(SELECT 1 FROM pg_depend d WHERE d.classid='pg_proc'::regclass AND d.objid=p.oid AND d.deptype='e')
 LOOP
  EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC,anon',r.sig);
  IF r.proname NOT IN (
   'gold_has_access','gold_has_role','gold_is_tenant_member','gold_is_registered_user','gold_tenant_branch_boundary',
   'gold_customer_visible','gold_tenant_account_visible','gold_finance_allowed','gold_is_platform_admin',
   'gold_platform_shops','gold_platform_shops_v2','gold_platform_stage_by_email','gold_platform_manage_subscription','gold_platform_recent_events',
   'gold_setup_shop','gold_setup_accounts','gold_rename_shop','gold_create_item','gold_create_stock_transfer','gold_approve_stock_transfer',
   'gold_cancel_stock_transfer','gold_create_stock_adjustment','gold_approve_stock_adjustment','gold_cancel_stock_adjustment',
   'gold_create_sale','gold_confirm_sale','gold_cancel_sale','gold_create_sale_return','gold_confirm_sale_return','gold_cancel_sale_return',
   'gold_create_scrap_purchase','gold_confirm_scrap_purchase','gold_cancel_scrap_purchase','gold_create_exchange','gold_confirm_exchange','gold_cancel_exchange',
   'gold_create_partner_ledger_adjustment','gold_confirm_partner_ledger_adjustment','gold_cancel_partner_ledger_adjustment',
   'gold_create_workshop_order','gold_send_workshop_order','gold_cancel_workshop_order','gold_return_workshop_items','gold_melt_scrap',
   'gold_finance_activate','gold_finance_expense','gold_finance_summary'
  ) THEN EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM authenticated',r.sig); END IF;
 END LOOP;
END;
$$;

-- Gold currently uses external image URLs, not legacy Storage buckets.
-- Fail the release if populated public buckets need manual review.
DO $$
BEGIN
 IF to_regclass('storage.objects') IS NOT NULL AND to_regclass('storage.buckets') IS NOT NULL THEN
  IF EXISTS(SELECT 1 FROM storage.objects o JOIN storage.buckets b ON b.id=o.bucket_id WHERE b.public) THEN
   RAISE EXCEPTION 'Review populated public storage buckets before independent-shop activation';
  END IF;
  EXECUTE 'CREATE POLICY gold_deny_legacy_storage_objects ON storage.objects AS RESTRICTIVE FOR ALL TO anon,authenticated USING(false) WITH CHECK(false)';
  EXECUTE 'CREATE POLICY gold_deny_legacy_storage_buckets ON storage.buckets AS RESTRICTIVE FOR ALL TO anon,authenticated USING(false) WITH CHECK(false)';
 END IF;
END;
$$;

-- Only clean, confirmed independent owner identities may pass the release check.
CREATE FUNCTION public.gold_activation_eligible(_tenant uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT EXISTS(SELECT 1 FROM public.gold_tenants t WHERE t.id=_tenant AND t.status='staged')
 AND (SELECT count(*) FROM public.gold_tenant_members m WHERE m.tenant_id=_tenant)=1
 AND (SELECT count(*) FROM public.gold_tenant_branches b WHERE b.tenant_id=_tenant)=1
 AND EXISTS(
 SELECT 1 FROM public.gold_tenant_members m JOIN auth.users u ON u.id=m.user_id
 JOIN public.gold_tenant_branches tb ON tb.tenant_id=m.tenant_id JOIN public.branches b ON b.id=tb.branch_id
 WHERE m.tenant_id=_tenant AND m.member_role='owner' AND m.is_active AND u.email_confirmed_at IS NOT NULL AND b.is_active
 AND NOT EXISTS(SELECT 1 FROM public.gold_platform_admins a WHERE a.user_id=m.user_id)
 AND NOT EXISTS(SELECT 1 FROM public.user_roles r WHERE r.user_id=m.user_id AND r.role<>'user')
 AND NOT EXISTS(SELECT 1 FROM public.gold_tenant_members other WHERE other.user_id=m.user_id AND other.tenant_id<>_tenant)
 AND (SELECT count(*) FROM public.user_branch_assignments a WHERE a.user_id=m.user_id)=1
 AND EXISTS(SELECT 1 FROM public.user_branch_assignments a WHERE a.user_id=m.user_id AND a.branch_id=b.id)
 AND (SELECT count(*) FROM public.gold_user_access a WHERE a.user_id=m.user_id)=1
 AND EXISTS(SELECT 1 FROM public.gold_user_access a WHERE a.user_id=m.user_id AND a.branch_id=b.id AND a.access_role='owner' AND a.is_active)
 );
$$;
REVOKE ALL ON FUNCTION public.gold_activation_eligible(uuid) FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.gold_platform_review_activation(_tenant uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
 IF NOT public.gold_is_platform_admin() THEN RAISE EXCEPTION 'صلاحية إدارة البرنامج مطلوبة' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.gold_tenants WHERE id=_tenant FOR UPDATE;
 IF NOT public.gold_activation_eligible(_tenant) THEN RAISE EXCEPTION 'بيانات المالك أو الفرع لا تجتاز فحص التفعيل' USING ERRCODE='42501'; END IF;
 UPDATE public.gold_tenants SET activation_reviewed_at=now() WHERE id=_tenant;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_platform_review_activation(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_platform_review_activation(uuid) TO authenticated;

CREATE FUNCTION public.gold_validate_activation_transition() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
 IF OLD.status='staged' AND NEW.status='active' THEN
  IF NEW.activation_reviewed_at IS NULL OR NOT public.gold_activation_eligible(OLD.id) THEN
   RAISE EXCEPTION 'لم يجتز المحل فحص التفعيل' USING ERRCODE='42501';
  END IF;
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_validate_activation_transition() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER gold_activation_transition_guard BEFORE UPDATE OF status ON public.gold_tenants
 FOR EACH ROW EXECUTE FUNCTION public.gold_validate_activation_transition();

-- Review existing staged shops after the migration has passed the disposable
-- database tests. Do NOT activate them or grant/extend subscriptions automatically.
UPDATE public.gold_tenants t SET activation_reviewed_at=now()
 WHERE t.status='staged' AND public.gold_activation_eligible(t.id);
NOTIFY pgrst, 'reload schema';
