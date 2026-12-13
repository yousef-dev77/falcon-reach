BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb01','boundary-a@example.invalid',now(),'{"full_name":"A"}'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb02','boundary-b@example.invalid',now(),'{"full_name":"B"}');
INSERT INTO public.gold_tenants(id,name,status) VALUES
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb11','Boundary A','legacy'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb12','Boundary B','active');
INSERT INTO public.branches(id,code,name,is_active) VALUES
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb21','BOUND-A','A',true),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb22','BOUND-B','B',true);
INSERT INTO public.gold_tenant_branches(branch_id,tenant_id) VALUES
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb21','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb11'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb22','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb12');
INSERT INTO public.gold_tenant_members(tenant_id,user_id,member_role) VALUES
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb11','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb01','owner'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb12','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb02','owner');
INSERT INTO public.user_branch_assignments(user_id,branch_id,is_primary) VALUES
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb01','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb21',true),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb02','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb22',true),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb02','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb21',false);
INSERT INTO public.gold_user_access(user_id,branch_id,access_role) VALUES
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb01','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb21','owner'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb02','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb22','owner'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb02','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb21','owner');
INSERT INTO public.customers(id,code,name) VALUES
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb31','BOUND-C-A','Customer A'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb32','BOUND-C-B','Customer B');
INSERT INTO public.gold_customer_tenants(customer_id,tenant_id) VALUES
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb31','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb11'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb32','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb12');
SELECT set_config('request.jwt.claim.sub','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb01',true);
SELECT set_config('request.jwt.claim.role','authenticated',true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE a uuid:='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb21'; b uuid:='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb22';
BEGIN
 IF NOT public.gold_has_access(a) OR public.gold_has_access(b) OR NOT public.gold_has_access() THEN RAISE EXCEPTION 'A role boundary'; END IF;
 PERFORM public.gold_setup_shop(a,'A','YER');
 IF (SELECT count(*) FROM public.branches WHERE id IN(a,b))<>1 OR EXISTS(SELECT 1 FROM public.branches WHERE id=b) THEN RAISE EXCEPTION 'A sees B branch'; END IF;
 IF (SELECT count(*) FROM public.customers WHERE code LIKE 'BOUND-C-%')<>1 OR EXISTS(SELECT 1 FROM public.customers WHERE code='BOUND-C-B') THEN RAISE EXCEPTION 'A sees B customer'; END IF;
END;
$$;
SELECT set_config('request.jwt.claim.sub','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb02',true);
DO $$
DECLARE a uuid:='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb21'; b uuid:='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb22';
BEGIN
 IF public.gold_has_access(a) OR NOT public.gold_has_access(b) THEN RAISE EXCEPTION 'B role boundary including erroneous assignment'; END IF;
 PERFORM public.gold_setup_shop(b,'B','YER');
 IF EXISTS(SELECT 1 FROM public.branches WHERE id=a) OR EXISTS(SELECT 1 FROM public.cash_boxes WHERE branch_id=a)
 OR EXISTS(SELECT 1 FROM public.customers WHERE code='BOUND-C-A')
 OR EXISTS(SELECT 1 FROM public.profiles WHERE id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb01')
 THEN RAISE EXCEPTION 'Shared table read leaked'; END IF;
 IF EXISTS(SELECT 1 FROM public.accounts WHERE code LIKE 'G-bbbbbbbbbbbb4bbb8bbbbbbbbbbbbb21-%') THEN RAISE EXCEPTION 'Account chart leak'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.customers WHERE code='BOUND-C-B') OR NOT EXISTS(SELECT 1 FROM public.cash_boxes WHERE branch_id=b) THEN RAISE EXCEPTION 'Own table access missing'; END IF;
 BEGIN
   PERFORM public.gold_create_sale(b,'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbb31',current_date,'YER','[]','[]',NULL);
   RAISE EXCEPTION 'Cross tenant sale accepted';
 EXCEPTION WHEN insufficient_privilege OR invalid_parameter_value THEN NULL; END;
 UPDATE public.branches SET name='tampered' WHERE id=a;
 IF FOUND THEN RAISE EXCEPTION 'Cross tenant branch write'; END IF;
END;
$$;
RESET ROLE;
ROLLBACK;
