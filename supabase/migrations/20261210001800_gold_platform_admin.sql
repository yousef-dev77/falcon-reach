-- Platform operators are explicitly assigned. Shop owner and ERP admin roles
-- do not confer platform privileges.
CREATE TABLE public.gold_platform_admins (
 user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
 is_active boolean NOT NULL DEFAULT true,
 created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.gold_platform_admins ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.gold_platform_admins FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.gold_platform_admins TO service_role;

CREATE FUNCTION public.gold_is_platform_admin() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT auth.uid() IS NOT NULL AND EXISTS(SELECT 1 FROM public.gold_platform_admins a WHERE a.user_id=auth.uid() AND a.is_active);
$$;
REVOKE ALL ON FUNCTION public.gold_is_platform_admin() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_is_platform_admin() TO authenticated,service_role;

CREATE FUNCTION public.gold_platform_shops() RETURNS TABLE (
 id uuid, name text, status text, created_at timestamptz, branch_count bigint,
 owner_count bigint, owner_email text
) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public AS $$
BEGIN
 IF NOT public.gold_is_platform_admin() THEN RAISE EXCEPTION 'صلاحية إدارة البرنامج مطلوبة' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT t.id,coalesce((SELECT s.shop_name FROM public.gold_tenant_branches b JOIN public.gold_shop_settings s ON s.branch_id=b.branch_id WHERE b.tenant_id=t.id ORDER BY b.branch_id LIMIT 1),t.name),
 t.status,t.created_at,
 (SELECT count(*) FROM public.gold_tenant_branches b WHERE b.tenant_id=t.id),
 (SELECT count(*) FROM public.gold_tenant_members m WHERE m.tenant_id=t.id AND m.member_role='owner' AND m.is_active),
 (SELECT u.email::text FROM public.gold_tenant_members m JOIN auth.users u ON u.id=m.user_id WHERE m.tenant_id=t.id AND m.member_role='owner' AND m.is_active ORDER BY m.user_id LIMIT 1)
 FROM public.gold_tenants t ORDER BY t.created_at DESC;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_platform_shops() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_platform_shops() TO authenticated;

CREATE FUNCTION public.gold_platform_stage_by_email(_email text,_name text) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE u uuid;
BEGIN
 IF NOT public.gold_is_platform_admin() THEN RAISE EXCEPTION 'صلاحية إدارة البرنامج مطلوبة' USING ERRCODE='42501'; END IF;
 SELECT id INTO STRICT u FROM auth.users WHERE lower(email)=lower(btrim(_email)) AND email_confirmed_at IS NOT NULL;
 RETURN public.gold_stage_independent_shop(u,_name);
EXCEPTION WHEN no_data_found THEN RAISE EXCEPTION 'يجب إنشاء وتأكيد حساب المصادقة أولاً';
END;
$$;
REVOKE ALL ON FUNCTION public.gold_platform_stage_by_email(text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_platform_stage_by_email(text,text) TO authenticated;

-- Bootstrap the explicitly authorized initial operator only on the known
-- existing Gold pilot, matching confirmed identity and existing owner role.
DO $$
DECLARE u uuid; n int;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.branches WHERE code='GOLD-TEST') THEN RETURN; END IF;
 SELECT count(DISTINCT x.id) INTO n FROM auth.users x
 JOIN public.gold_tenant_members m ON m.user_id=x.id AND m.member_role='owner' AND m.is_active
 JOIN public.gold_tenants t ON t.id=m.tenant_id AND t.status='legacy'
 JOIN public.gold_tenant_branches tb ON tb.tenant_id=t.id
 JOIN public.branches b ON b.id=tb.branch_id AND b.code='GOLD-TEST'
 WHERE x.email_confirmed_at IS NOT NULL AND encode(sha256(convert_to(lower(x.email),'UTF8')),'hex')='7932b2e116b076a54f452848eaabd5857f61bd957fe8a218faf216f24c9885bb';
 IF n<>1 THEN RAISE EXCEPTION 'Expected one confirmed initial operator'; END IF;
 SELECT x.id INTO STRICT u FROM auth.users x WHERE x.email_confirmed_at IS NOT NULL AND encode(sha256(convert_to(lower(x.email),'UTF8')),'hex')='7932b2e116b076a54f452848eaabd5857f61bd957fe8a218faf216f24c9885bb';
 INSERT INTO public.gold_platform_admins(user_id) VALUES(u) ON CONFLICT DO NOTHING;
END;
$$;
