-- Second isolation phase: enforce registered tenant membership in branch operations
-- and restrict direct access to core shared tables. Existing unregistered ERP users
-- retain legacy access. Full legacy RPC/view review is still a release gate.
CREATE FUNCTION public.gold_is_registered_user() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT auth.uid() IS NOT NULL AND EXISTS(
 SELECT 1 FROM public.gold_tenant_members WHERE user_id=auth.uid());
$$;
CREATE FUNCTION public.gold_tenant_branch_boundary(_branch uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT auth.uid() IS NOT NULL AND _branch IS NOT NULL AND
 CASE WHEN EXISTS(SELECT 1 FROM public.gold_tenant_branches WHERE branch_id=_branch)
 THEN EXISTS(SELECT 1 FROM public.gold_tenant_branches b JOIN public.gold_tenant_members m ON m.tenant_id=b.tenant_id
 JOIN public.gold_tenants t ON t.id=b.tenant_id
 WHERE b.branch_id=_branch AND m.user_id=auth.uid() AND m.is_active AND t.status IN ('legacy','active'))
 ELSE NOT public.gold_is_registered_user() END;
$$;
REVOKE ALL ON FUNCTION public.gold_is_registered_user(),public.gold_tenant_branch_boundary(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_is_registered_user(),public.gold_tenant_branch_boundary(uuid) TO authenticated,service_role;

CREATE OR REPLACE FUNCTION public.gold_has_role(_roles text[],_branch_id uuid DEFAULT NULL)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT CASE WHEN auth.uid() IS NULL THEN false
 WHEN _branch_id IS NOT NULL AND NOT public.gold_tenant_branch_boundary(_branch_id) THEN false
 WHEN public.has_role(auth.uid(),'admin') AND NOT public.gold_is_registered_user() THEN true
 ELSE EXISTS(SELECT 1 FROM public.gold_user_access g
 WHERE g.user_id=auth.uid() AND g.is_active AND g.access_role=ANY(_roles)
 AND ((_branch_id IS NULL AND g.branch_id IS NULL AND NOT public.gold_is_registered_user()
       AND EXISTS(SELECT 1 FROM public.user_branch_assignments a WHERE a.user_id=auth.uid()))
 OR (_branch_id IS NOT NULL AND (g.branch_id IS NULL OR g.branch_id=_branch_id)
       AND EXISTS(SELECT 1 FROM public.user_branch_assignments a WHERE a.user_id=auth.uid() AND a.branch_id=_branch_id))))
 END;
$$;
CREATE OR REPLACE FUNCTION public.gold_has_access(_branch_id uuid DEFAULT NULL)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT CASE WHEN auth.uid() IS NULL THEN false
 WHEN _branch_id IS NOT NULL THEN public.gold_has_role(ARRAY['owner','manager','accountant','sales','inventory','cashier','workshop','service']::text[],_branch_id)
 WHEN public.has_role(auth.uid(),'admin') AND NOT public.gold_is_registered_user() THEN true
 ELSE EXISTS(SELECT 1 FROM public.user_branch_assignments a
 WHERE a.user_id=auth.uid() AND public.gold_has_role(ARRAY['owner','manager','accountant','sales','inventory','cashier','workshop','service']::text[],a.branch_id))
 END;
$$;

-- Restrictive policies intersect existing broad ERP permissions; they never grant access.
CREATE POLICY gold_tenant_branch_read_guard ON public.branches AS RESTRICTIVE FOR SELECT TO authenticated
 USING (NOT public.gold_is_registered_user() OR public.gold_has_access(id));
CREATE POLICY gold_tenant_branch_insert_guard ON public.branches AS RESTRICTIVE FOR INSERT TO authenticated
 WITH CHECK(NOT public.gold_is_registered_user());
CREATE POLICY gold_tenant_branch_update_guard ON public.branches AS RESTRICTIVE FOR UPDATE TO authenticated
 USING(NOT public.gold_is_registered_user()) WITH CHECK(NOT public.gold_is_registered_user());
CREATE POLICY gold_tenant_branch_delete_guard ON public.branches AS RESTRICTIVE FOR DELETE TO authenticated USING(NOT public.gold_is_registered_user());

DO $$
DECLARE tbl text;
BEGIN
 FOREACH tbl IN ARRAY ARRAY['cash_boxes','bank_accounts'] LOOP
  EXECUTE format('CREATE POLICY gold_tenant_read_guard ON public.%I AS RESTRICTIVE FOR SELECT TO authenticated USING (NOT public.gold_is_registered_user() OR (branch_id IS NOT NULL AND public.gold_has_access(branch_id)))',tbl);
  EXECUTE format('CREATE POLICY gold_tenant_insert_guard ON public.%I AS RESTRICTIVE FOR INSERT TO authenticated WITH CHECK (NOT public.gold_is_registered_user())',tbl);
  EXECUTE format('CREATE POLICY gold_tenant_update_guard ON public.%I AS RESTRICTIVE FOR UPDATE TO authenticated USING (NOT public.gold_is_registered_user()) WITH CHECK (NOT public.gold_is_registered_user())',tbl);
  EXECUTE format('CREATE POLICY gold_tenant_delete_guard ON public.%I AS RESTRICTIVE FOR DELETE TO authenticated USING (NOT public.gold_is_registered_user())',tbl);
 END LOOP;
 FOREACH tbl IN ARRAY ARRAY['user_roles','user_branch_assignments'] LOOP
  EXECUTE format('CREATE POLICY gold_tenant_read_guard ON public.%I AS RESTRICTIVE FOR SELECT TO authenticated USING (NOT public.gold_is_registered_user() OR user_id=auth.uid())',tbl);
  EXECUTE format('CREATE POLICY gold_tenant_insert_guard ON public.%I AS RESTRICTIVE FOR INSERT TO authenticated WITH CHECK (NOT public.gold_is_registered_user())',tbl);
  EXECUTE format('CREATE POLICY gold_tenant_update_guard ON public.%I AS RESTRICTIVE FOR UPDATE TO authenticated USING (NOT public.gold_is_registered_user()) WITH CHECK (NOT public.gold_is_registered_user())',tbl);
  EXECUTE format('CREATE POLICY gold_tenant_delete_guard ON public.%I AS RESTRICTIVE FOR DELETE TO authenticated USING (NOT public.gold_is_registered_user())',tbl);
 END LOOP;
END;
$$;
CREATE POLICY gold_tenant_profile_read_guard ON public.profiles AS RESTRICTIVE FOR SELECT TO authenticated USING(NOT public.gold_is_registered_user() OR id=auth.uid());
CREATE POLICY gold_tenant_profile_insert_guard ON public.profiles AS RESTRICTIVE FOR INSERT TO authenticated WITH CHECK(NOT public.gold_is_registered_user());
CREATE POLICY gold_tenant_profile_update_guard ON public.profiles AS RESTRICTIVE FOR UPDATE TO authenticated USING(NOT public.gold_is_registered_user() OR id=auth.uid()) WITH CHECK(NOT public.gold_is_registered_user() OR id=auth.uid());
CREATE POLICY gold_tenant_profile_delete_guard ON public.profiles AS RESTRICTIVE FOR DELETE TO authenticated USING(NOT public.gold_is_registered_user());

CREATE FUNCTION public.gold_tenant_account_visible(_account uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT EXISTS(SELECT 1 FROM public.gold_account_map m WHERE m.account_id=_account
 AND public.gold_has_role(ARRAY['owner','manager','accountant']::text[],m.branch_id));
$$;
REVOKE ALL ON FUNCTION public.gold_tenant_account_visible(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_tenant_account_visible(uuid) TO authenticated,service_role;
CREATE POLICY gold_tenant_account_read_guard ON public.accounts AS RESTRICTIVE FOR SELECT TO authenticated
 USING(NOT public.gold_is_registered_user() OR public.gold_tenant_account_visible(id));
CREATE POLICY gold_tenant_account_insert_guard ON public.accounts AS RESTRICTIVE FOR INSERT TO authenticated WITH CHECK(NOT public.gold_is_registered_user());
CREATE POLICY gold_tenant_account_update_guard ON public.accounts AS RESTRICTIVE FOR UPDATE TO authenticated USING(NOT public.gold_is_registered_user()) WITH CHECK(NOT public.gold_is_registered_user());
CREATE POLICY gold_tenant_account_delete_guard ON public.accounts AS RESTRICTIVE FOR DELETE TO authenticated USING(NOT public.gold_is_registered_user());

-- Customers were global. Assign only customers referenced by documents of one known tenant.
CREATE TABLE public.gold_customer_tenants(
 customer_id uuid PRIMARY KEY REFERENCES public.customers(id) ON DELETE RESTRICT,
 tenant_id uuid NOT NULL REFERENCES public.gold_tenants(id) ON DELETE RESTRICT
);
ALTER TABLE public.gold_customer_tenants ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.gold_customer_tenants FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.gold_customer_tenants TO authenticated;
GRANT ALL ON public.gold_customer_tenants TO service_role;
CREATE POLICY gold_customer_tenant_read ON public.gold_customer_tenants FOR SELECT TO authenticated USING(public.gold_is_tenant_member(tenant_id));
DO $$
BEGIN
 IF EXISTS(
 SELECT customer_id FROM (
 SELECT s.customer_id,b.tenant_id FROM public.gold_sales s JOIN public.gold_tenant_branches b ON b.branch_id=s.branch_id WHERE s.customer_id IS NOT NULL
 UNION
 SELECT e.customer_id,b.tenant_id FROM public.gold_exchanges e JOIN public.gold_tenant_branches b ON b.branch_id=e.branch_id WHERE e.customer_id IS NOT NULL
 ) q GROUP BY customer_id HAVING count(*)>1
 ) THEN RAISE EXCEPTION 'Customer ownership conflicts require manual reconciliation'; END IF;
 INSERT INTO public.gold_customer_tenants(customer_id,tenant_id)
 SELECT s.customer_id,b.tenant_id FROM public.gold_sales s JOIN public.gold_tenant_branches b ON b.branch_id=s.branch_id WHERE s.customer_id IS NOT NULL
 UNION
 SELECT e.customer_id,b.tenant_id FROM public.gold_exchanges e JOIN public.gold_tenant_branches b ON b.branch_id=e.branch_id WHERE e.customer_id IS NOT NULL;
END;
$$;
CREATE FUNCTION public.gold_customer_visible(_customer uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT EXISTS(SELECT 1 FROM public.gold_customer_tenants c WHERE c.customer_id=_customer AND public.gold_is_tenant_member(c.tenant_id))
 OR (NOT EXISTS(SELECT 1 FROM public.gold_customer_tenants c WHERE c.customer_id=_customer)
 AND EXISTS(SELECT 1 FROM public.gold_tenant_members m JOIN public.gold_tenants t ON t.id=m.tenant_id
 WHERE m.user_id=auth.uid() AND m.is_active AND t.status='legacy'));
$$;
REVOKE ALL ON FUNCTION public.gold_customer_visible(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_customer_visible(uuid) TO authenticated,service_role;
CREATE POLICY gold_tenant_customer_read_guard ON public.customers AS RESTRICTIVE FOR SELECT TO authenticated
 USING(NOT public.gold_is_registered_user() OR public.gold_customer_visible(id));
CREATE POLICY gold_tenant_customer_insert_guard ON public.customers AS RESTRICTIVE FOR INSERT TO authenticated WITH CHECK(NOT public.gold_is_registered_user());
CREATE POLICY gold_tenant_customer_update_guard ON public.customers AS RESTRICTIVE FOR UPDATE TO authenticated USING(NOT public.gold_is_registered_user()) WITH CHECK(NOT public.gold_is_registered_user());
CREATE POLICY gold_tenant_customer_delete_guard ON public.customers AS RESTRICTIVE FOR DELETE TO authenticated USING(NOT public.gold_is_registered_user());

-- SECURITY DEFINER sale/exchange functions can bypass RLS. Validate the actual document reference.
CREATE FUNCTION public.gold_enforce_customer_tenant() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE _tenant uuid; _status text; _owner uuid;
BEGIN
 IF NEW.customer_id IS NULL THEN RETURN NEW; END IF;
 SELECT t.id,t.status INTO _tenant,_status FROM public.gold_tenant_branches b JOIN public.gold_tenants t ON t.id=b.tenant_id WHERE b.branch_id=NEW.branch_id;
 IF _tenant IS NULL THEN RETURN NEW; END IF;
 PERFORM 1 FROM public.customers WHERE id=NEW.customer_id FOR UPDATE;
 SELECT tenant_id INTO _owner FROM public.gold_customer_tenants WHERE customer_id=NEW.customer_id;
 IF _owner IS NULL AND _status='legacy' THEN
   INSERT INTO public.gold_customer_tenants(customer_id,tenant_id) VALUES(NEW.customer_id,_tenant);
 ELSIF _owner IS DISTINCT FROM _tenant THEN
   RAISE EXCEPTION 'العميل لا يتبع هذا المحل' USING ERRCODE='42501';
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_enforce_customer_tenant() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER gold_sales_customer_tenant BEFORE INSERT OR UPDATE OF customer_id,branch_id ON public.gold_sales FOR EACH ROW EXECUTE FUNCTION public.gold_enforce_customer_tenant();
CREATE TRIGGER gold_exchange_customer_tenant BEFORE INSERT OR UPDATE OF customer_id,branch_id ON public.gold_exchanges FOR EACH ROW EXECUTE FUNCTION public.gold_enforce_customer_tenant();

-- This is not a full multi-tenant release: unreviewed legacy RPCs/views and global pricing
-- remain. New tenant onboarding is deliberately not enabled.
