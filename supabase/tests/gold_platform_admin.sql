BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES
('88888888-8888-4888-8888-888888888801','platform-ci@example.invalid',now(),'{"full_name":"CI platform"}'),
('88888888-8888-4888-8888-888888888802','owner-ci@example.invalid',now(),'{"full_name":"CI owner"}');
INSERT INTO public.gold_platform_admins(user_id) VALUES('88888888-8888-4888-8888-888888888801');
SELECT set_config('request.jwt.claim.sub','88888888-8888-4888-8888-888888888802',true);
SET LOCAL ROLE authenticated;
DO $$
BEGIN
 IF public.gold_is_platform_admin() THEN RAISE EXCEPTION 'Owner is platform admin'; END IF;
 BEGIN PERFORM public.gold_platform_shops(); RAISE EXCEPTION 'Owner reads platform shops'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.gold_platform_stage_by_email('owner-ci@example.invalid','CI'); RAISE EXCEPTION 'Owner can stage shops'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END;
$$;
SELECT set_config('request.jwt.claim.sub','88888888-8888-4888-8888-888888888801',true);
DO $$
DECLARE t uuid;
BEGIN
 IF NOT public.gold_is_platform_admin() THEN RAISE EXCEPTION 'Platform access missing'; END IF;
 t:=public.gold_platform_stage_by_email('owner-ci@example.invalid','CI independent shop');
 IF NOT EXISTS(SELECT 1 FROM public.gold_platform_shops() WHERE id=t AND status='staged' AND branch_count=1 AND owner_count=1) THEN RAISE EXCEPTION 'Staging not shown'; END IF;
 IF public.gold_has_access() THEN RAISE EXCEPTION 'Platform role confers shop access'; END IF;
END;
$$;
SELECT set_config('request.jwt.claim.sub','88888888-8888-4888-8888-888888888802',true);
DO $$ BEGIN IF public.gold_has_access() OR public.gold_is_platform_admin() THEN RAISE EXCEPTION 'Staged owner admitted'; END IF; END $$;
RESET ROLE;
ROLLBACK;
