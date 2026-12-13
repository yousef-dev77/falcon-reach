BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa01','guard-a@example.invalid',now(),'{"full_name":"A"}'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa02','guard-b@example.invalid',now(),'{"full_name":"B"}');
INSERT INTO public.gold_tenants(id,name,status) VALUES
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa11','Guard A','legacy'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa12','Guard B','active');
INSERT INTO public.branches(id,code,name,is_active) VALUES
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa21','GUARD-A','A',true),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa22','GUARD-B','B',true);
INSERT INTO public.gold_tenant_branches(branch_id,tenant_id) VALUES
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa21','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa11'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa22','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa12');
INSERT INTO public.gold_tenant_members(tenant_id,user_id,member_role) VALUES
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa11','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa01','owner'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa12','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa02','owner');
INSERT INTO public.user_branch_assignments(user_id,branch_id,is_primary) VALUES
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa01','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa21',true),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa02','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa22',true);
INSERT INTO public.gold_user_access(user_id,branch_id,access_role) VALUES
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa01','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa21','owner'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa02','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa22','owner');
INSERT INTO public.suppliers(id,code,name) VALUES('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa31','GUARD-LEGACY-SUP','Legacy supplier');
-- Simulate the existing first owner's legacy administrator role.
UPDATE public.user_roles SET role='admin',is_global=true WHERE user_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa01';
SELECT set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa01',true);
SELECT set_config('request.jwt.claim.role','authenticated',true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE a uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa21';
BEGIN
 IF NOT public.gold_has_access(a) OR NOT public.gold_has_access() THEN RAISE EXCEPTION 'Own shop access lost'; END IF;
 IF EXISTS(SELECT 1 FROM public.suppliers WHERE code='GUARD-LEGACY-SUP') THEN RAISE EXCEPTION 'Legacy supplier leaked'; END IF;
 IF EXISTS(SELECT 1 FROM public.gold_user_access WHERE user_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa02') THEN RAISE EXCEPTION 'Other Gold user role leaked'; END IF;
 BEGIN
  INSERT INTO public.gold_user_access(user_id,branch_id,access_role) VALUES(auth.uid(),'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa22','owner');
  RAISE EXCEPTION 'Self-enrollment accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 UPDATE public.suppliers SET name='tampered' WHERE code='GUARD-LEGACY-SUP';
 IF FOUND THEN RAISE EXCEPTION 'Legacy supplier changed'; END IF;
 PERFORM public.gold_setup_shop(a,'Guard A','YER');
 IF (SELECT count(*) FROM public.gold_setup_accounts(a))<>29 THEN RAISE EXCEPTION 'Own accounting setup failed'; END IF;
END;
$$;
RESET ROLE;
ROLLBACK;
