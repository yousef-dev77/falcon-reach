-- Employee management: separate from new-shop activation and never reassign existing identities.
-- Initially only manager/accountant can be activated: other roles need column-level read review.
CREATE TABLE public.gold_staff_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 tenant_id uuid NOT NULL REFERENCES public.gold_tenants(id),
 actor_id uuid NOT NULL REFERENCES auth.users(id),
 target_id uuid NOT NULL REFERENCES auth.users(id),
 action text NOT NULL CHECK(action IN ('create','enable','disable','change_role','password_reset_requested')),
 detail jsonb NOT NULL DEFAULT '{}'::jsonb,
 created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.gold_staff_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.gold_staff_events FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.gold_staff_events TO service_role;

CREATE FUNCTION public.gold_staff_can_manage(_actor uuid,_tenant uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,public AS $$
 SELECT _actor IS NOT NULL AND EXISTS(
 SELECT 1 FROM public.gold_tenants t WHERE t.id=_tenant AND t.status IN ('legacy','active')
 AND NOT t.subscription_paused AND (t.subscription_expires_at IS NULL OR t.subscription_expires_at>now())
 AND (EXISTS(SELECT 1 FROM public.gold_platform_admins a WHERE a.user_id=_actor AND a.is_active)
 OR EXISTS(SELECT 1 FROM public.gold_tenant_members m WHERE m.tenant_id=t.id AND m.user_id=_actor
 AND m.member_role='owner' AND m.is_active))
 );
$$;
REVOKE ALL ON FUNCTION public.gold_staff_can_manage(uuid,uuid) FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.gold_staff_manageable_shops() RETURNS TABLE(id uuid,name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,public AS $$
 SELECT t.id,t.name FROM public.gold_tenants t WHERE public.gold_staff_can_manage(auth.uid(),t.id) ORDER BY t.name;
$$;
REVOKE ALL ON FUNCTION public.gold_staff_manageable_shops() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_staff_manageable_shops() TO authenticated;

CREATE FUNCTION public.gold_staff_list(_tenant uuid) RETURNS TABLE(user_id uuid,email text,full_name text,member_role text,access_role text,is_active boolean,branch_id uuid,branch_name text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,public AS $$
BEGIN
 IF NOT public.gold_staff_can_manage(auth.uid(),_tenant) THEN RAISE EXCEPTION 'صلاحية إدارة المستخدمين مطلوبة' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT m.user_id,u.email::text,coalesce(u.raw_user_meta_data->>'full_name',''),m.member_role,g.access_role,
 m.is_active AND coalesce(g.is_active,false),b.id,b.name
 FROM public.gold_tenant_members m JOIN auth.users u ON u.id=m.user_id
 JOIN public.gold_tenant_branches tb ON tb.tenant_id=m.tenant_id JOIN public.branches b ON b.id=tb.branch_id
 JOIN public.user_branch_assignments a ON a.user_id=m.user_id AND a.branch_id=b.id
 LEFT JOIN public.gold_user_access g ON g.user_id=m.user_id AND (g.branch_id=b.id OR g.branch_id IS NULL)
 WHERE m.tenant_id=_tenant ORDER BY m.member_role DESC,u.email,b.name;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_staff_list(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_staff_list(uuid) TO authenticated;

-- Service-only onboarding. The API verifies the caller's Auth JWT and creates a NEW identity.
-- Explicit actor authorization is repeated inside this transaction; no existing identity can be moved.
CREATE FUNCTION public.gold_staff_enroll(_actor uuid,_tenant uuid,_user uuid,_branch uuid,_role text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public AS $$
BEGIN
 PERFORM 1 FROM public.gold_tenants WHERE id=_tenant FOR UPDATE;
 IF NOT public.gold_staff_can_manage(_actor,_tenant) THEN RAISE EXCEPTION 'صلاحية إدارة المستخدمين مطلوبة' USING ERRCODE='42501'; END IF;
 IF _role IS NULL OR _role NOT IN ('manager','accountant') THEN RAISE EXCEPTION 'هذا الدور غير متاح للتفعيل في هذه المرحلة' USING ERRCODE='22023'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.gold_tenant_branches tb JOIN public.branches b ON b.id=tb.branch_id WHERE tb.tenant_id=_tenant AND tb.branch_id=_branch AND b.is_active) THEN RAISE EXCEPTION 'الفرع غير متاح' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users WHERE id=_user AND email_confirmed_at IS NOT NULL FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'الحساب غير مؤكد'; END IF;
 IF EXISTS(SELECT 1 FROM public.gold_tenant_members WHERE user_id=_user)
 OR EXISTS(SELECT 1 FROM public.gold_user_access WHERE user_id=_user)
 OR EXISTS(SELECT 1 FROM public.user_branch_assignments WHERE user_id=_user)
 OR EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=_user AND role<>'user')
 OR EXISTS(SELECT 1 FROM public.gold_platform_admins WHERE user_id=_user)
 THEN RAISE EXCEPTION 'الحساب مرتبط مسبقاً أو يمتلك صلاحيات غير مسموحة' USING ERRCODE='42501'; END IF;
 INSERT INTO public.gold_tenant_members(tenant_id,user_id,member_role,is_active) VALUES(_tenant,_user,'member',false);
 INSERT INTO public.user_branch_assignments(user_id,branch_id,is_primary) VALUES(_user,_branch,true);
 INSERT INTO public.gold_user_access(user_id,branch_id,access_role,is_active,created_by) VALUES(_user,_branch,_role,false,_actor);
 INSERT INTO public.gold_staff_events(tenant_id,actor_id,target_id,action,detail) VALUES(_tenant,_actor,_user,'create',jsonb_build_object('role',_role,'branch_id',_branch));
END;
$$;
REVOKE ALL ON FUNCTION public.gold_staff_enroll(uuid,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.gold_staff_enroll(uuid,uuid,uuid,uuid,text) TO service_role;

CREATE FUNCTION public.gold_staff_branches(_tenant uuid) RETURNS TABLE(id uuid,name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,public AS $$
 SELECT b.id,b.name FROM public.gold_tenant_branches tb JOIN public.branches b ON b.id=tb.branch_id
 WHERE tb.tenant_id=_tenant AND b.is_active AND public.gold_staff_can_manage(auth.uid(),_tenant) ORDER BY b.name;
$$;
REVOKE ALL ON FUNCTION public.gold_staff_branches(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_staff_branches(uuid) TO authenticated;

CREATE FUNCTION public.gold_staff_manage(_tenant uuid,_user uuid,_action text,_role text DEFAULT NULL) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public AS $$
DECLARE actor uuid:=auth.uid(); g public.gold_user_access%ROWTYPE; old_active boolean;
BEGIN
 PERFORM 1 FROM public.gold_tenants WHERE id=_tenant FOR UPDATE;
 IF NOT public.gold_staff_can_manage(actor,_tenant) THEN RAISE EXCEPTION 'صلاحية إدارة المستخدمين مطلوبة' USING ERRCODE='42501'; END IF;
 IF _user=actor OR EXISTS(SELECT 1 FROM public.gold_platform_admins WHERE user_id=_user)
 OR EXISTS(SELECT 1 FROM public.gold_tenant_members WHERE user_id=_user AND tenant_id<>_tenant)
 OR EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=_user AND role<>'user')
 THEN RAISE EXCEPTION 'لا يمكن تعديل هذا الحساب' USING ERRCODE='42501'; END IF;
 SELECT m.is_active INTO old_active FROM public.gold_tenant_members m WHERE m.tenant_id=_tenant AND m.user_id=_user AND m.member_role='member' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'المستخدم غير متاح' USING ERRCODE='42501'; END IF;
 IF (SELECT count(*) FROM public.gold_user_access WHERE user_id=_user)<>1 OR (SELECT count(*) FROM public.user_branch_assignments WHERE user_id=_user)<>1 THEN RAISE EXCEPTION 'نطاق المستخدم يحتاج مراجعة الإدارة'; END IF;
 SELECT a.* INTO STRICT g FROM public.gold_user_access a JOIN public.gold_tenant_branches b ON b.branch_id=a.branch_id
 JOIN public.user_branch_assignments u ON u.branch_id=a.branch_id AND u.user_id=a.user_id
 WHERE a.user_id=_user AND b.tenant_id=_tenant;
 IF g.access_role='owner' THEN RAISE EXCEPTION 'لا يمكن تعديل المالك' USING ERRCODE='42501'; END IF;
 IF _action='enable' THEN
  IF g.access_role NOT IN ('manager','accountant') OR NOT EXISTS(SELECT 1 FROM public.branches WHERE id=g.branch_id AND is_active)
  OR NOT EXISTS(SELECT 1 FROM auth.users WHERE id=_user AND email_confirmed_at IS NOT NULL) THEN RAISE EXCEPTION 'الدور أو الفرع أو الحساب غير جاهز للتفعيل' USING ERRCODE='42501'; END IF;
  UPDATE public.gold_tenant_members SET is_active=true WHERE tenant_id=_tenant AND user_id=_user;
  UPDATE public.gold_user_access SET is_active=true WHERE id=g.id;
 ELSIF _action='disable' THEN
  UPDATE public.gold_tenant_members SET is_active=false WHERE tenant_id=_tenant AND user_id=_user;
  UPDATE public.gold_user_access SET is_active=false WHERE id=g.id;
 ELSIF _action='change_role' THEN
  IF _role IS NULL OR _role NOT IN ('manager','accountant') THEN RAISE EXCEPTION 'الدور غير متاح' USING ERRCODE='22023'; END IF;
  UPDATE public.gold_user_access SET access_role=_role WHERE id=g.id;
 ELSE RAISE EXCEPTION 'عملية غير صالحة' USING ERRCODE='22023';
 END IF;
 INSERT INTO public.gold_staff_events(tenant_id,actor_id,target_id,action,detail)
 VALUES(_tenant,actor,_user,_action,jsonb_build_object('previous_role',g.access_role,'previous_active',old_active,'new_role',coalesce(_role,g.access_role)));
END;
$$;
REVOKE ALL ON FUNCTION public.gold_staff_manage(uuid,uuid,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_staff_manage(uuid,uuid,text,text) TO authenticated;
NOTIFY pgrst, 'reload schema';

-- Password reset is only for an already disabled employee; owner accounts are never eligible.
CREATE FUNCTION public.gold_staff_reset_authorize(_actor uuid,_tenant uuid,_user uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public AS $staff_reset$
BEGIN
 PERFORM 1 FROM public.gold_tenants WHERE id=_tenant FOR UPDATE;
 IF NOT public.gold_staff_can_manage(_actor,_tenant) OR _actor=_user
 OR NOT EXISTS(SELECT 1 FROM public.gold_tenant_members m WHERE m.tenant_id=_tenant AND m.user_id=_user AND m.member_role='member' AND NOT m.is_active)
 OR EXISTS(SELECT 1 FROM public.gold_tenant_members WHERE user_id=_user AND tenant_id<>_tenant)
 OR EXISTS(SELECT 1 FROM public.gold_platform_admins WHERE user_id=_user)
 OR EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=_user AND role<>'user')
 OR EXISTS(SELECT 1 FROM public.gold_user_access WHERE user_id=_user AND (is_active OR access_role='owner'))
 OR (SELECT count(*) FROM public.gold_user_access WHERE user_id=_user)<>1
 THEN RAISE EXCEPTION 'أوقف حساب الموظف أولاً وتحقق من صلاحيته' USING ERRCODE='42501'; END IF;
 INSERT INTO public.gold_staff_events(tenant_id,actor_id,target_id,action) VALUES(_tenant,_actor,_user,'password_reset_requested');
END;
$staff_reset$;
REVOKE ALL ON FUNCTION public.gold_staff_reset_authorize(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.gold_staff_reset_authorize(uuid,uuid,uuid) TO service_role;

CREATE FUNCTION public.gold_staff_events_list(_tenant uuid) RETURNS TABLE(action text,target_email text,actor_email text,created_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,public AS $staff_audit$
BEGIN
 IF NOT public.gold_staff_can_manage(auth.uid(),_tenant) THEN RAISE EXCEPTION 'صلاحية إدارة المستخدمين مطلوبة' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT e.action,t.email::text,a.email::text,e.created_at FROM public.gold_staff_events e
 JOIN auth.users t ON t.id=e.target_id JOIN auth.users a ON a.id=e.actor_id WHERE e.tenant_id=_tenant ORDER BY e.created_at DESC LIMIT 50;
END;
$staff_audit$;
REVOKE ALL ON FUNCTION public.gold_staff_events_list(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_staff_events_list(uuid) TO authenticated;
NOTIFY pgrst, 'reload schema';
