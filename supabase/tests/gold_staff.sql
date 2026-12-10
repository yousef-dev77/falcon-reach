BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES
('88888888-8888-4888-8888-888888888801','staff-ci-platform@example.invalid',now(),'{"full_name":"Platform"}'),
('88888888-8888-4888-8888-888888888802','staff-ci-owner-a@example.invalid',now(),'{"full_name":"Owner A"}'),
('88888888-8888-4888-8888-888888888803','staff-ci-owner-b@example.invalid',now(),'{"full_name":"Owner B"}'),
('88888888-8888-4888-8888-888888888804','staff-ci-member-a@example.invalid',now(),'{"full_name":"Member A"}'),
('88888888-8888-4888-8888-888888888805','staff-ci-member-b@example.invalid',now(),'{"full_name":"Member B"}');
INSERT INTO public.gold_platform_admins(user_id) VALUES('88888888-8888-4888-8888-888888888801');
SELECT set_config('request.jwt.claim.sub','88888888-8888-4888-8888-888888888801',true);
SET LOCAL ROLE authenticated;
DO $staff_test$
DECLARE a uuid;b uuid;
BEGIN
 a:=public.gold_platform_stage_by_email('staff-ci-owner-a@example.invalid','Staff A');
 b:=public.gold_platform_stage_by_email('staff-ci-owner-b@example.invalid','Staff B');
 PERFORM set_config('test.staff_a',a::text,true);PERFORM set_config('test.staff_b',b::text,true);
 PERFORM public.gold_platform_review_activation(a);PERFORM public.gold_platform_review_activation(b);
 PERFORM public.gold_platform_manage_subscription(a,'renew',30);PERFORM public.gold_platform_manage_subscription(b,'renew',30);
 PERFORM public.gold_platform_manage_subscription(a,'activate',NULL);PERFORM public.gold_platform_manage_subscription(b,'activate',NULL);
END;
$staff_test$;
RESET ROLE;
SELECT set_config('test.staff_branch_a',(SELECT branch_id::text FROM public.gold_tenant_branches WHERE tenant_id=current_setting('test.staff_a')::uuid),true);
SELECT set_config('test.staff_branch_b',(SELECT branch_id::text FROM public.gold_tenant_branches WHERE tenant_id=current_setting('test.staff_b')::uuid),true);
DO $staff_test$
DECLARE a uuid:=current_setting('test.staff_a')::uuid;b uuid:=current_setting('test.staff_b')::uuid;ba uuid:=current_setting('test.staff_branch_a')::uuid;bb uuid:=current_setting('test.staff_branch_b')::uuid;
BEGIN
 BEGIN
 PERFORM public.gold_staff_enroll('88888888-8888-4888-8888-888888888802',b,'88888888-8888-4888-8888-888888888805',bb,'manager');
 RAISE EXCEPTION 'Cross-tenant enrollment allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
 PERFORM public.gold_staff_enroll('88888888-8888-4888-8888-888888888802',a,'88888888-8888-4888-8888-888888888805',ba,'sales');
 RAISE EXCEPTION 'Restricted role released early';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 PERFORM public.gold_staff_enroll('88888888-8888-4888-8888-888888888802',a,'88888888-8888-4888-8888-888888888804',ba,'manager');
 PERFORM public.gold_staff_enroll('88888888-8888-4888-8888-888888888801',b,'88888888-8888-4888-8888-888888888805',bb,'accountant');
 IF has_function_privilege('authenticated','public.gold_staff_enroll(uuid,uuid,uuid,uuid,text)','EXECUTE') THEN RAISE EXCEPTION 'Client can enroll directly'; END IF;
END;
$staff_test$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','88888888-8888-4888-8888-888888888804',true);
DO $staff_test$ BEGIN IF public.gold_has_access() THEN RAISE EXCEPTION 'Staged employee has access'; END IF; END $staff_test$;
SELECT set_config('request.jwt.claim.sub','88888888-8888-4888-8888-888888888802',true);
DO $staff_test$
DECLARE a uuid:=current_setting('test.staff_a')::uuid;b uuid:=current_setting('test.staff_b')::uuid;
BEGIN
 IF (SELECT count(*) FROM public.gold_staff_manageable_shops())<>1 THEN RAISE EXCEPTION 'Owner tenant scope incorrect'; END IF;
 IF (SELECT count(*) FROM public.gold_staff_list(a))<>2 THEN RAISE EXCEPTION 'Staff list wrong'; END IF;
 BEGIN PERFORM public.gold_staff_list(b); RAISE EXCEPTION 'Cross list allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.gold_staff_manage(a,'88888888-8888-4888-8888-888888888805','enable'); RAISE EXCEPTION 'Cross enable allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.gold_staff_manage(a,'88888888-8888-4888-8888-888888888802','disable'); RAISE EXCEPTION 'Owner disable allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM public.gold_staff_manage(a,'88888888-8888-4888-8888-888888888804','enable');
END;
$staff_test$;
SELECT set_config('request.jwt.claim.sub','88888888-8888-4888-8888-888888888804',true);
DO $staff_test$
DECLARE a uuid:=current_setting('test.staff_a')::uuid;ba uuid:=current_setting('test.staff_branch_a')::uuid;bb uuid:=current_setting('test.staff_branch_b')::uuid;
BEGIN
 IF NOT public.gold_has_access(ba) OR public.gold_has_access(bb) OR EXISTS(SELECT 1 FROM public.branches WHERE id=bb) THEN RAISE EXCEPTION 'Employee branch isolation failed'; END IF;
 IF NOT public.gold_has_role(ARRAY['manager']::text[],ba) THEN RAISE EXCEPTION 'Employee role not assigned'; END IF;
 BEGIN PERFORM public.gold_staff_manage(a,'88888888-8888-4888-8888-888888888804','change_role','owner'); RAISE EXCEPTION 'Employee can elevate'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END;
$staff_test$;
SELECT set_config('request.jwt.claim.sub','88888888-8888-4888-8888-888888888802',true);
SELECT public.gold_staff_manage(current_setting('test.staff_a')::uuid,'88888888-8888-4888-8888-888888888804','change_role','accountant');
SELECT public.gold_staff_manage(current_setting('test.staff_a')::uuid,'88888888-8888-4888-8888-888888888804','disable');
SELECT set_config('request.jwt.claim.sub','88888888-8888-4888-8888-888888888804',true);
DO $staff_test$ BEGIN IF public.gold_has_access() THEN RAISE EXCEPTION 'Disabled employee has access'; END IF; END $staff_test$;
RESET ROLE;
DO $staff_test$
DECLARE a uuid:=current_setting('test.staff_a')::uuid;b uuid:=current_setting('test.staff_b')::uuid;
BEGIN
 IF has_function_privilege('authenticated','public.gold_staff_reset_authorize(uuid,uuid,uuid)','EXECUTE') THEN RAISE EXCEPTION 'Browser may authorize password reset'; END IF;
 BEGIN PERFORM public.gold_staff_reset_authorize('88888888-8888-4888-8888-888888888802',b,'88888888-8888-4888-8888-888888888805'); RAISE EXCEPTION 'Cross reset allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.gold_staff_reset_authorize('88888888-8888-4888-8888-888888888801',a,'88888888-8888-4888-8888-888888888802'); RAISE EXCEPTION 'Owner reset allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM public.gold_staff_reset_authorize('88888888-8888-4888-8888-888888888802',a,'88888888-8888-4888-8888-888888888804');
 IF (SELECT count(*) FROM public.gold_staff_events)<>6 THEN RAISE EXCEPTION 'Staff audit events missing'; END IF;
END;
$staff_test$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','88888888-8888-4888-8888-888888888802',true);
DO $staff_test$
BEGIN
 IF (SELECT count(*) FROM public.gold_staff_events_list(current_setting('test.staff_a')::uuid))<>5 THEN RAISE EXCEPTION 'Owner audit list wrong'; END IF;
 BEGIN PERFORM public.gold_staff_events_list(current_setting('test.staff_b')::uuid); RAISE EXCEPTION 'Cross audit allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END;
$staff_test$;
RESET ROLE;
ROLLBACK;
