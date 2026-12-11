-- Tenant registry foundation. Does not grant access to any new authentication account.
-- Existing branch IDs and financial references are unchanged.
CREATE TABLE public.gold_tenants (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 name text NOT NULL CHECK(length(btrim(name)) BETWEEN 1 AND 120),
 status text NOT NULL DEFAULT 'staged' CHECK(status IN ('staged','legacy','active','suspended')),
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.gold_tenant_branches (
 branch_id uuid PRIMARY KEY REFERENCES public.branches(id) ON DELETE RESTRICT,
 tenant_id uuid NOT NULL REFERENCES public.gold_tenants(id) ON DELETE RESTRICT
);
CREATE INDEX gold_tenant_branches_tenant_idx ON public.gold_tenant_branches(tenant_id);
CREATE TABLE public.gold_tenant_members (
 tenant_id uuid NOT NULL REFERENCES public.gold_tenants(id) ON DELETE RESTRICT,
 user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
 member_role text NOT NULL CHECK(member_role IN ('owner','member')),
 is_active boolean NOT NULL DEFAULT true,
 PRIMARY KEY(tenant_id,user_id)
);
CREATE INDEX gold_tenant_members_user_idx ON public.gold_tenant_members(user_id);
ALTER TABLE public.gold_tenants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_tenant_branches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_tenant_members ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.gold_tenants,public.gold_tenant_branches,public.gold_tenant_members FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.gold_tenants,public.gold_tenant_branches,public.gold_tenant_members TO authenticated;
GRANT ALL ON public.gold_tenants,public.gold_tenant_branches,public.gold_tenant_members TO service_role;

CREATE FUNCTION public.gold_is_tenant_member(_tenant_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT auth.uid() IS NOT NULL AND EXISTS (
   SELECT 1 FROM public.gold_tenant_members m JOIN public.gold_tenants t ON t.id=m.tenant_id
   WHERE m.tenant_id=_tenant_id AND m.user_id=auth.uid() AND m.is_active
     AND t.status IN ('legacy','active')
 );
$$;
REVOKE ALL ON FUNCTION public.gold_is_tenant_member(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_is_tenant_member(uuid) TO authenticated,service_role;
CREATE POLICY gold_tenant_own_read ON public.gold_tenants FOR SELECT TO authenticated
 USING(public.gold_is_tenant_member(id));
CREATE POLICY gold_tenant_branches_own_read ON public.gold_tenant_branches FOR SELECT TO authenticated
 USING(public.gold_is_tenant_member(tenant_id));
CREATE POLICY gold_tenant_members_self_read ON public.gold_tenant_members FOR SELECT TO authenticated
 USING(user_id=auth.uid() AND public.gold_is_tenant_member(tenant_id));

-- Register the known initial standalone shop only. Never group unrelated pre-existing branches.
DO $$
DECLARE _branch uuid; _name text; _tenant uuid;
BEGIN
 SELECT b.id,coalesce(s.shop_name,b.name) INTO _branch,_name
 FROM public.branches b LEFT JOIN public.gold_shop_settings s ON s.branch_id=b.id
 WHERE b.code='GOLD-TEST';
 IF _branch IS NULL THEN RETURN; END IF;
 INSERT INTO public.gold_tenants(name,status) VALUES(_name,'legacy') RETURNING id INTO _tenant;
 INSERT INTO public.gold_tenant_branches(branch_id,tenant_id) VALUES(_branch,_tenant);
 INSERT INTO public.gold_tenant_members(tenant_id,user_id,member_role)
 SELECT _tenant,g.user_id,CASE WHEN bool_or(g.access_role='owner') THEN 'owner' ELSE 'member' END
 FROM public.gold_user_access g JOIN public.user_branch_assignments a ON a.user_id=g.user_id AND a.branch_id=_branch
 WHERE g.is_active AND (g.branch_id=_branch OR g.branch_id IS NULL)
 GROUP BY g.user_id;
END;
$$;

-- Intentionally no client or service onboarding RPC yet: tenant membership is not sufficient
-- authorization for the legacy ERP tables or functions. Do not provision a second live user.
