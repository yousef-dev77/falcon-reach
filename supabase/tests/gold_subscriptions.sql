BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES
('77777777-7777-4777-8777-777777777701','sub-platform@example.invalid',now(),'{"full_name":"Platform"}'),
('77777777-7777-4777-8777-777777777702','sub-owner@example.invalid',now(),'{"full_name":"Owner"}');
INSERT INTO public.gold_platform_admins(user_id) VALUES('77777777-7777-4777-8777-777777777701');
SELECT set_config('request.jwt.claim.sub','77777777-7777-4777-8777-777777777701',true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE t uuid;
BEGIN
 t:=public.gold_platform_stage_by_email('sub-owner@example.invalid','Subscription CI');
 PERFORM set_config('test.gold_tenant',t::text,true);
 PERFORM public.gold_platform_manage_subscription(t,'renew',30);
 IF NOT EXISTS(SELECT 1 FROM public.gold_platform_shops_v2() WHERE id=t AND subscription_expires_at>now() AND effective_status='staged') THEN RAISE EXCEPTION 'Renewal not saved'; END IF;
 BEGIN PERFORM public.gold_platform_manage_subscription(t,'activate',NULL); RAISE EXCEPTION 'Unreviewed activation allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END;
$$;
RESET ROLE;
-- Test fixture only, rolled back: simulate external security review.
UPDATE public.gold_tenants SET activation_reviewed_at=now() WHERE id=current_setting('test.gold_tenant')::uuid;
SET LOCAL ROLE authenticated;
SELECT public.gold_platform_manage_subscription(current_setting('test.gold_tenant')::uuid,'activate',NULL);
SELECT set_config('request.jwt.claim.sub','77777777-7777-4777-8777-777777777702',true);
DO $$ BEGIN
 IF NOT public.gold_has_access() THEN RAISE EXCEPTION 'Approved owner cannot access'; END IF;
 BEGIN PERFORM public.gold_platform_manage_subscription(current_setting('test.gold_tenant')::uuid,'pause',NULL); RAISE EXCEPTION 'Owner can change subscription'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT set_config('request.jwt.claim.sub','77777777-7777-4777-8777-777777777701',true);
SELECT public.gold_platform_manage_subscription(current_setting('test.gold_tenant')::uuid,'pause',NULL);
SELECT set_config('request.jwt.claim.sub','77777777-7777-4777-8777-777777777702',true);
DO $$ BEGIN IF public.gold_has_access() OR EXISTS(SELECT 1 FROM public.gold_tenants) THEN RAISE EXCEPTION 'Paused account can access'; END IF; END $$;
SELECT set_config('request.jwt.claim.sub','77777777-7777-4777-8777-777777777701',true);
SELECT public.gold_platform_manage_subscription(current_setting('test.gold_tenant')::uuid,'resume',NULL);
RESET ROLE;
UPDATE public.gold_tenants SET subscription_expires_at=now()-interval '1 second' WHERE id=current_setting('test.gold_tenant')::uuid;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','77777777-7777-4777-8777-777777777702',true);
DO $$ BEGIN IF public.gold_has_access() THEN RAISE EXCEPTION 'Expired account can access'; END IF; END $$;
SELECT set_config('request.jwt.claim.sub','77777777-7777-4777-8777-777777777701',true);
SELECT public.gold_platform_manage_subscription(current_setting('test.gold_tenant')::uuid,'renew',30);
DO $$ BEGIN IF (SELECT count(*) FROM public.gold_platform_recent_events())<>5 THEN RAISE EXCEPTION 'Audit events missing'; END IF; END $$;
SELECT set_config('request.jwt.claim.sub','77777777-7777-4777-8777-777777777702',true);
DO $$ BEGIN IF NOT public.gold_has_access() THEN RAISE EXCEPTION 'Renewal did not restore access'; END IF; END $$;
RESET ROLE;
ROLLBACK;
