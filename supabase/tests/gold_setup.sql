BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','gold-setup-test@example.invalid',now(),'{"full_name":"Test"}'::jsonb);
INSERT INTO public.branches(id,code,name,is_active) VALUES('eeeeeeee-eeee-4eee-8eee-eeeeeeeeee01','GOLD-TEST','فرع الذهب التجريبي',true),('eeeeeeee-eeee-4eee-8eee-eeeeeeeeee02','SETUP-DENY','Deny CI',true);
INSERT INTO public.user_branch_assignments(user_id,branch_id,is_primary) VALUES('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','eeeeeeee-eeee-4eee-8eee-eeeeeeeeee01',true);
INSERT INTO public.gold_user_access(user_id,branch_id,access_role) VALUES('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','eeeeeeee-eeee-4eee-8eee-eeeeeeeeee01','owner');
DELETE FROM public.user_roles WHERE user_id='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee' AND role='admin';
SELECT set_config('request.jwt.claim.sub','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE _a uuid; _b uuid;
BEGIN
 _a:=public.gold_setup_shop('eeeeeeee-eeee-4eee-8eee-eeeeeeeeee01','CI Gold','YER');
 _b:=public.gold_setup_shop('eeeeeeee-eeee-4eee-8eee-eeeeeeeeee01','CI Gold','YER');
 IF _a IS DISTINCT FROM _b OR (SELECT count(*) FROM public.gold_setup_accounts('eeeeeeee-eeee-4eee-8eee-eeeeeeeeee01'))<>29 THEN RAISE EXCEPTION 'setup idempotency/chart failed'; END IF;
 IF (SELECT name FROM public.branches WHERE id='eeeeeeee-eeee-4eee-8eee-eeeeeeeeee01') IS DISTINCT FROM 'CI Gold' THEN RAISE EXCEPTION 'initial branch name not synchronized'; END IF;
 PERFORM public.gold_rename_shop('eeeeeeee-eeee-4eee-8eee-eeeeeeeeee01','CI renamed');
 IF (SELECT name FROM public.branches WHERE id='eeeeeeee-eeee-4eee-8eee-eeeeeeeeee01') IS DISTINCT FROM 'CI renamed' THEN RAISE EXCEPTION 'renamed branch not synchronized'; END IF;
 IF (SELECT shop_name FROM public.gold_shop_settings WHERE id=_a) IS DISTINCT FROM 'CI renamed' THEN RAISE EXCEPTION 'shop name not saved'; END IF;
 IF (SELECT count(*) FROM public.gold_setup_accounts('eeeeeeee-eeee-4eee-8eee-eeeeeeeeee01'))<>29 THEN RAISE EXCEPTION 'rename modified account chart'; END IF;
 BEGIN
  PERFORM public.gold_rename_shop('eeeeeeee-eeee-4eee-8eee-eeeeeeeeee02','Denied');
  RAISE EXCEPTION 'cross branch rename allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 IF (SELECT count(*) FROM public.cash_boxes WHERE branch_id='eeeeeeee-eeee-4eee-8eee-eeeeeeeeee01')<>1 THEN RAISE EXCEPTION 'cash box missing for owner'; END IF;
 BEGIN
  PERFORM public.gold_setup_shop('eeeeeeee-eeee-4eee-8eee-eeeeeeeeee02','Denied','YER');
  RAISE EXCEPTION 'cross branch setup allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
END;
$$;
RESET ROLE;
ROLLBACK;
