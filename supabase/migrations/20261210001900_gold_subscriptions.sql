-- Subscription controls are independent of the migration state of the shop.
-- NULL expiry preserves the initial legacy shop and existing records.
ALTER TABLE public.gold_tenants ADD COLUMN subscription_expires_at timestamptz,
 ADD COLUMN subscription_paused boolean NOT NULL DEFAULT false,
 ADD COLUMN activation_reviewed_at timestamptz;
CREATE TABLE public.gold_platform_events(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 tenant_id uuid NOT NULL REFERENCES public.gold_tenants(id) ON DELETE RESTRICT,
 actor_id uuid NOT NULL REFERENCES auth.users(id),
 action text NOT NULL CHECK(action IN ('renew','pause','resume','activate')),
 previous_state jsonb NOT NULL, next_state jsonb NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.gold_platform_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.gold_platform_events FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.gold_platform_events TO service_role;

CREATE OR REPLACE FUNCTION public.gold_is_tenant_member(_tenant_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT auth.uid() IS NOT NULL AND EXISTS (
   SELECT 1 FROM public.gold_tenant_members m JOIN public.gold_tenants t ON t.id=m.tenant_id
   WHERE m.tenant_id=_tenant_id AND m.user_id=auth.uid() AND m.is_active
     AND t.status IN ('legacy','active') AND NOT t.subscription_paused
     AND (t.subscription_expires_at IS NULL OR t.subscription_expires_at>now())
 );
$$;
CREATE OR REPLACE FUNCTION public.gold_tenant_branch_boundary(_branch uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT auth.uid() IS NOT NULL AND _branch IS NOT NULL AND
 CASE WHEN EXISTS(SELECT 1 FROM public.gold_tenant_branches WHERE branch_id=_branch)
 THEN EXISTS(SELECT 1 FROM public.gold_tenant_branches b
 WHERE b.branch_id=_branch AND public.gold_is_tenant_member(b.tenant_id))
 ELSE NOT public.gold_is_registered_user() END;
$$;
CREATE OR REPLACE FUNCTION public.gold_customer_visible(_customer uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT EXISTS(SELECT 1 FROM public.gold_customer_tenants c WHERE c.customer_id=_customer AND public.gold_is_tenant_member(c.tenant_id))
 OR (NOT EXISTS(SELECT 1 FROM public.gold_customer_tenants c WHERE c.customer_id=_customer)
 AND EXISTS(SELECT 1 FROM public.gold_tenants t WHERE t.status='legacy' AND public.gold_is_tenant_member(t.id)));
$$;

-- Versioned listing preserves the original RPC for older cached clients.
CREATE FUNCTION public.gold_platform_shops_v2() RETURNS TABLE (
 id uuid,name text,status text,created_at timestamptz,branch_count bigint,owner_count bigint,owner_email text,
 subscription_expires_at timestamptz,subscription_paused boolean,activation_reviewed boolean,effective_status text
) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public AS $$
BEGIN
 IF NOT public.gold_is_platform_admin() THEN RAISE EXCEPTION 'صلاحية إدارة البرنامج مطلوبة' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT s.id,s.name,s.status,s.created_at,s.branch_count,s.owner_count,s.owner_email,
 t.subscription_expires_at,t.subscription_paused,t.activation_reviewed_at IS NOT NULL,
 CASE WHEN t.subscription_paused OR t.status='suspended' THEN 'suspended'
 WHEN t.status='staged' THEN 'staged'
 WHEN t.subscription_expires_at<=now() THEN 'expired' ELSE t.status END
 FROM public.gold_platform_shops() s JOIN public.gold_tenants t ON t.id=s.id;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_platform_shops_v2() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_platform_shops_v2() TO authenticated;

CREATE FUNCTION public.gold_platform_manage_subscription(_tenant uuid,_action text,_days integer DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE t public.gold_tenants%ROWTYPE; before_state jsonb; after_state jsonb;
BEGIN
 IF NOT public.gold_is_platform_admin() THEN RAISE EXCEPTION 'صلاحية إدارة البرنامج مطلوبة' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT t FROM public.gold_tenants WHERE id=_tenant FOR UPDATE;
 before_state:=to_jsonb(t);
 IF _action='renew' THEN
  IF _days IS NULL OR _days NOT BETWEEN 1 AND 3660 THEN RAISE EXCEPTION 'مدة الاشتراك من يوم إلى 3660 يوماً' USING ERRCODE='22023'; END IF;
  UPDATE public.gold_tenants SET subscription_expires_at=greatest(coalesce(t.subscription_expires_at,now()),now())+make_interval(days=>_days) WHERE id=_tenant;
 ELSIF _action='pause' THEN
  IF t.status NOT IN ('legacy','active') OR t.subscription_paused THEN RAISE EXCEPTION 'المحل ليس مفعلاً'; END IF;
  UPDATE public.gold_tenants SET subscription_paused=true WHERE id=_tenant;
 ELSIF _action='resume' THEN
  IF t.status NOT IN ('legacy','active') OR NOT t.subscription_paused THEN RAISE EXCEPTION 'المحل ليس موقوفاً'; END IF;
  IF t.subscription_expires_at<=now() THEN RAISE EXCEPTION 'جدد الاشتراك أولاً'; END IF;
  UPDATE public.gold_tenants SET subscription_paused=false WHERE id=_tenant;
 ELSIF _action='activate' THEN
  IF t.status<>'staged' THEN RAISE EXCEPTION 'المحل ليس بانتظار التفعيل'; END IF;
  IF t.activation_reviewed_at IS NULL THEN RAISE EXCEPTION 'لم يعتمد فحص العزل الأمني لهذا المحل بعد' USING ERRCODE='42501'; END IF;
  IF t.subscription_expires_at IS NULL OR t.subscription_expires_at<=now() THEN RAISE EXCEPTION 'حدد اشتراكاً صالحاً أولاً'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.gold_tenant_members m JOIN auth.users u ON u.id=m.user_id WHERE m.tenant_id=t.id AND m.member_role='owner' AND m.is_active AND u.email_confirmed_at IS NOT NULL) THEN RAISE EXCEPTION 'لا يوجد مالك مؤكد للمحل'; END IF;
  UPDATE public.gold_tenants SET status='active',subscription_paused=false WHERE id=_tenant;
 ELSE RAISE EXCEPTION 'عملية غير صالحة' USING ERRCODE='22023';
 END IF;
 SELECT to_jsonb(x) INTO after_state FROM public.gold_tenants x WHERE x.id=_tenant;
 INSERT INTO public.gold_platform_events(tenant_id,actor_id,action,previous_state,next_state)
 VALUES(_tenant,auth.uid(),_action,before_state,after_state);
END;
$$;
REVOKE ALL ON FUNCTION public.gold_platform_manage_subscription(uuid,text,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_platform_manage_subscription(uuid,text,integer) TO authenticated;
-- No browser grant or RPC can set activation_reviewed_at. A separate verified
-- security release is required before approving a new tenant.
CREATE FUNCTION public.gold_platform_recent_events() RETURNS TABLE(id uuid,tenant_name text,action text,created_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public AS $$
BEGIN
 IF NOT public.gold_is_platform_admin() THEN RAISE EXCEPTION 'صلاحية إدارة البرنامج مطلوبة' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT e.id,t.name,e.action,e.created_at FROM public.gold_platform_events e JOIN public.gold_tenants t ON t.id=e.tenant_id ORDER BY e.created_at DESC LIMIT 50;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_platform_recent_events() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_platform_recent_events() TO authenticated;
