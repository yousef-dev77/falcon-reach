BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES
('99999999-9999-4999-8999-999999999901','staged-ci@example.invalid',now(),'{"full_name":"Staged"}');
DO $$
DECLARE t uuid; b uuid;
BEGIN
 t:=public.gold_stage_independent_shop('99999999-9999-4999-8999-999999999901','Staged CI');
 SELECT branch_id INTO STRICT b FROM public.gold_tenant_branches WHERE tenant_id=t;
 IF NOT EXISTS(SELECT 1 FROM public.gold_tenants WHERE id=t AND status='staged') THEN RAISE EXCEPTION 'Expected staged tenant'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.gold_tenant_members WHERE tenant_id=t AND user_id='99999999-9999-4999-8999-999999999901' AND member_role='owner') THEN RAISE EXCEPTION 'Owner missing'; END IF;
 IF EXISTS(SELECT 1 FROM public.user_roles WHERE user_id='99999999-9999-4999-8999-999999999901' AND role<>'user') THEN RAISE EXCEPTION 'Legacy elevation'; END IF;
 IF has_function_privilege('authenticated','public.gold_stage_independent_shop(uuid,text)','EXECUTE') OR has_function_privilege('anon','public.gold_stage_independent_shop(uuid,text)','EXECUTE') THEN RAISE EXCEPTION 'Browser can provision shops'; END IF;
 IF has_function_privilege('authenticated','public.approve_loan(uuid)','EXECUTE') OR has_function_privilege('anon','public.approve_loan(uuid)','EXECUTE') THEN RAISE EXCEPTION 'Legacy operation exposed'; END IF;
END;
$$;
SELECT set_config('request.jwt.claim.sub','99999999-9999-4999-8999-999999999901',true);
SELECT set_config('request.jwt.claim.role','authenticated',true);
SET LOCAL ROLE authenticated;
DO $$
BEGIN
 IF public.gold_has_access() THEN RAISE EXCEPTION 'Staged owner can log in to Gold'; END IF;
 IF EXISTS(SELECT 1 FROM public.gold_tenants) OR EXISTS(SELECT 1 FROM public.branches) THEN RAISE EXCEPTION 'Staged owner sees tenant data'; END IF;
END;
$$;
RESET ROLE;
ROLLBACK;
