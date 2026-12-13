BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES
('cccccccc-cccc-4ccc-8ccc-cccccccccc01','tenant-a-ci@example.invalid',now(),'{"full_name":"Tenant A"}'),
('cccccccc-cccc-4ccc-8ccc-cccccccccc02','tenant-b-ci@example.invalid',now(),'{"full_name":"Tenant B"}');
INSERT INTO public.gold_tenants(id,name,status) VALUES
('cccccccc-cccc-4ccc-8ccc-cccccccccc11','Shop A','legacy'),
('cccccccc-cccc-4ccc-8ccc-cccccccccc12','Shop B','active'),
('cccccccc-cccc-4ccc-8ccc-cccccccccc13','Not activated','staged');
INSERT INTO public.branches(id,code,name,is_active) VALUES
('cccccccc-cccc-4ccc-8ccc-cccccccccc21','TENANT-CI-A','A',true),
('cccccccc-cccc-4ccc-8ccc-cccccccccc22','TENANT-CI-B','B',true);
INSERT INTO public.gold_tenant_branches(branch_id,tenant_id) VALUES
('cccccccc-cccc-4ccc-8ccc-cccccccccc21','cccccccc-cccc-4ccc-8ccc-cccccccccc11'),
('cccccccc-cccc-4ccc-8ccc-cccccccccc22','cccccccc-cccc-4ccc-8ccc-cccccccccc12');
INSERT INTO public.gold_tenant_members(tenant_id,user_id,member_role) VALUES
('cccccccc-cccc-4ccc-8ccc-cccccccccc11','cccccccc-cccc-4ccc-8ccc-cccccccccc01','owner'),
('cccccccc-cccc-4ccc-8ccc-cccccccccc12','cccccccc-cccc-4ccc-8ccc-cccccccccc02','owner'),
('cccccccc-cccc-4ccc-8ccc-cccccccccc13','cccccccc-cccc-4ccc-8ccc-cccccccccc01','owner');
SELECT set_config('request.jwt.claim.sub','cccccccc-cccc-4ccc-8ccc-cccccccccc01',true);
SET LOCAL ROLE authenticated;
DO $$
BEGIN
 IF (SELECT count(*) FROM public.gold_tenants)<>1 OR NOT EXISTS(SELECT 1 FROM public.gold_tenants WHERE name='Shop A') THEN RAISE EXCEPTION 'Tenant A registry visibility failed'; END IF;
 IF (SELECT count(*) FROM public.gold_tenant_branches)<>1 OR (SELECT count(*) FROM public.gold_tenant_members)<>1 THEN RAISE EXCEPTION 'Tenant mapping leak'; END IF;
 IF public.gold_is_tenant_member('cccccccc-cccc-4ccc-8ccc-cccccccccc12') OR public.gold_is_tenant_member('cccccccc-cccc-4ccc-8ccc-cccccccccc13') THEN RAISE EXCEPTION 'Unauthorized tenant membership'; END IF;
 BEGIN
  INSERT INTO public.gold_tenant_members(tenant_id,user_id,member_role) VALUES('cccccccc-cccc-4ccc-8ccc-cccccccccc12',auth.uid(),'owner');
  RAISE EXCEPTION 'Self-enrollment permitted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END;
$$;
SELECT set_config('request.jwt.claim.sub','cccccccc-cccc-4ccc-8ccc-cccccccccc02',true);
DO $$
BEGIN
 IF (SELECT count(*) FROM public.gold_tenants)<>1 OR NOT EXISTS(SELECT 1 FROM public.gold_tenants WHERE name='Shop B') THEN RAISE EXCEPTION 'Tenant B registry visibility failed'; END IF;
END;
$$;
RESET ROLE;
ROLLBACK;
