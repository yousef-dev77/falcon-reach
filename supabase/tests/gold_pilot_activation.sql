BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES
('66666666-6666-4666-8666-666666666601','pilot-platform@example.invalid',now(),'{"full_name":"Platform"}'),
('66666666-6666-4666-8666-666666666602','pilot-shop-a@example.invalid',now(),'{"full_name":"A"}'),
('66666666-6666-4666-8666-666666666603','pilot-shop-b@example.invalid',now(),'{"full_name":"B"}'),
('66666666-6666-4666-8666-666666666604','pilot-outsider@example.invalid',now(),'{"full_name":"Outsider"}');
INSERT INTO public.gold_platform_admins(user_id) VALUES('66666666-6666-4666-8666-666666666601');
SELECT set_config('request.jwt.claim.sub','66666666-6666-4666-8666-666666666601',true);
SELECT set_config('request.jwt.claim.role','authenticated',true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE a uuid; b uuid;
BEGIN
 a:=public.gold_platform_stage_by_email('pilot-shop-a@example.invalid','Pilot A');
 b:=public.gold_platform_stage_by_email('pilot-shop-b@example.invalid','Pilot B');
 PERFORM set_config('test.pilot_a',a::text,true); PERFORM set_config('test.pilot_b',b::text,true);
 PERFORM public.gold_platform_review_activation(a);
 PERFORM public.gold_platform_review_activation(b);
 BEGIN PERFORM public.gold_platform_manage_subscription(a,'activate',NULL); RAISE EXCEPTION 'Activation without term'; EXCEPTION WHEN raise_exception THEN IF SQLERRM='Activation without term' THEN RAISE; END IF; END;
 PERFORM public.gold_platform_manage_subscription(a,'renew',30);
 PERFORM public.gold_platform_manage_subscription(b,'renew',30);
 PERFORM public.gold_platform_manage_subscription(a,'activate',NULL);
 PERFORM public.gold_platform_manage_subscription(b,'activate',NULL);
END;
$$;
RESET ROLE;
SELECT set_config('test.pilot_branch_a',(SELECT branch_id::text FROM public.gold_tenant_branches WHERE tenant_id=current_setting('test.pilot_a')::uuid),true);
SELECT set_config('test.pilot_branch_b',(SELECT branch_id::text FROM public.gold_tenant_branches WHERE tenant_id=current_setting('test.pilot_b')::uuid),true);
INSERT INTO public.customers(id,code,name) VALUES('66666666-6666-4666-8666-666666666631','PILOT-C-A','A customer');
INSERT INTO public.gold_customer_tenants(customer_id,tenant_id) VALUES('66666666-6666-4666-8666-666666666631',current_setting('test.pilot_a')::uuid);
INSERT INTO public.gold_price_history(branch_id,karat_id,currency_code,buy_price_per_gram,sell_price_per_gram)
 SELECT NULL,id,'YER',999,999 FROM public.gold_karats WHERE karat_value=21;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','66666666-6666-4666-8666-666666666602',true);
DO $$
DECLARE a uuid:=current_setting('test.pilot_branch_a')::uuid; k uuid; loc uuid; box uuid; second_box uuid; item uuid; sale uuid;
BEGIN
 IF NOT public.gold_has_access(a) THEN RAISE EXCEPTION 'A cannot enter'; END IF;
 PERFORM public.gold_setup_shop(a,'Pilot A','YER');
 SELECT id INTO STRICT k FROM public.gold_karats WHERE karat_value=21;
 SELECT id INTO STRICT loc FROM public.gold_locations WHERE branch_id=a AND location_code='SAFE';
 SELECT default_cash_box_id INTO STRICT box FROM public.gold_shop_settings WHERE branch_id=a;
 second_box:=public.gold_cash_box_manage(a,'create','صندوق المبيعات',NULL);
 IF second_box=box OR (SELECT count(*) FROM public.cash_boxes WHERE branch_id=a)<>2 THEN RAISE EXCEPTION 'Multi box creation failed'; END IF;
 IF (SELECT default_cash_box_id FROM public.gold_shop_settings WHERE branch_id=a)<>box THEN RAISE EXCEPTION 'Creation changed existing default'; END IF;
 BEGIN PERFORM public.gold_cash_box_manage(a,'create','صندوق المبيعات',NULL); RAISE EXCEPTION 'Duplicate cash box allowed'; EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN PERFORM public.gold_cash_box_manage(a,'create','English',NULL); RAISE EXCEPTION 'Non-Arabic name allowed'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 PERFORM public.gold_cash_box_manage(a,'default',NULL,second_box);
 IF (SELECT default_cash_box_id FROM public.gold_shop_settings WHERE branch_id=a)<>second_box THEN RAISE EXCEPTION 'Default not updated'; END IF;
 PERFORM set_config('test.pilot_box_a',second_box::text,true);
 INSERT INTO public.gold_price_history(branch_id,karat_id,currency_code,buy_price_per_gram,sell_price_per_gram) VALUES(a,k,'YER',80,100);
 item:=public.gold_create_item(a,loc,'PILOT-1',NULL,'Ring','jewelry','new',k,2,0,'per_gram',10,120,'YER',NULL,NULL,NULL);
 PERFORM public.gold_finance_activate(a,1000);
 sale:=public.gold_create_sale(a,NULL,current_date,'YER',jsonb_build_array(jsonb_build_object('item_id',item)),jsonb_build_array(jsonb_build_object('payment_method','cash','cash_box_id',box,'amount',100),jsonb_build_object('payment_method','cash','cash_box_id',second_box,'amount',120)),NULL);
 PERFORM public.gold_confirm_sale(sale);
 IF (SELECT sum(amount) FROM public.gold_cash_movements WHERE branch_id=a AND cash_box_id=second_box) IS DISTINCT FROM 120::numeric THEN RAISE EXCEPTION 'Second cash box payment not recorded'; END IF;
 IF (SELECT sum(amount) FROM public.gold_cash_movements WHERE branch_id=a AND cash_box_id=box) IS DISTINCT FROM 100::numeric THEN RAISE EXCEPTION 'First cash box payment not recorded'; END IF;
 PERFORM set_config('test.pilot_item_a',item::text,true); PERFORM set_config('test.pilot_sale_a',sale::text,true);
 IF (public.gold_finance_summary(a,current_date,current_date)->>'gross_profit')::numeric<>100 THEN RAISE EXCEPTION 'A finance failed'; END IF;
END;
$$;
SELECT set_config('request.jwt.claim.sub','66666666-6666-4666-8666-666666666603',true);
DO $$
DECLARE a uuid:=current_setting('test.pilot_branch_a')::uuid; b uuid:=current_setting('test.pilot_branch_b')::uuid; k uuid; loc uuid; box uuid; item uuid; sale uuid;
BEGIN
 IF public.gold_has_access(a) OR NOT public.gold_has_access(b) THEN RAISE EXCEPTION 'B branch boundary failed'; END IF;
 IF EXISTS(SELECT 1 FROM public.branches WHERE id=a) OR EXISTS(SELECT 1 FROM public.gold_items WHERE branch_id=a)
 OR EXISTS(SELECT 1 FROM public.gold_sales WHERE branch_id=a) OR EXISTS(SELECT 1 FROM public.gold_finance_entries WHERE branch_id=a)
 OR EXISTS(SELECT 1 FROM public.gold_price_history WHERE branch_id IS NULL OR branch_id=a)
 OR EXISTS(SELECT 1 FROM public.cash_boxes WHERE branch_id=a) OR EXISTS(SELECT 1 FROM public.customers WHERE code='PILOT-C-A')
 OR EXISTS(SELECT 1 FROM public.profiles WHERE id='66666666-6666-4666-8666-666666666602')
 THEN RAISE EXCEPTION 'A data leaked to B'; END IF;
 BEGIN PERFORM public.gold_confirm_sale(current_setting('test.pilot_sale_a')::uuid); RAISE EXCEPTION 'Cross sale confirm'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.gold_finance_summary(a,current_date,current_date); RAISE EXCEPTION 'Cross finance'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.gold_platform_review_activation(current_setting('test.pilot_b')::uuid); RAISE EXCEPTION 'Owner review allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM public.gold_setup_shop(b,'Pilot B','YER');
 BEGIN PERFORM public.gold_cash_box_manage(a,'create','صندوق آخر',NULL); RAISE EXCEPTION 'Cross-tenant cash box creation allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.gold_cash_box_manage(b,'default',NULL,current_setting('test.pilot_box_a')::uuid); RAISE EXCEPTION 'Cross-tenant cash box default allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 SELECT id INTO STRICT k FROM public.gold_karats WHERE karat_value=21;
 SELECT id INTO STRICT loc FROM public.gold_locations WHERE branch_id=b AND location_code='SAFE';
 SELECT default_cash_box_id INTO STRICT box FROM public.gold_shop_settings WHERE branch_id=b;
 item:=public.gold_create_item(b,loc,'PILOT-1',NULL,'Ring B','jewelry','new',k,1,0,'per_gram',10,50,'YER',NULL,NULL,NULL);
 BEGIN
  PERFORM public.gold_create_sale(b,NULL,current_date,'YER',jsonb_build_array(jsonb_build_object('item_id',item)),jsonb_build_array(jsonb_build_object('payment_method','cash','cash_box_id',box,'amount',1009)),NULL);
  RAISE EXCEPTION 'Global price fallback accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 INSERT INTO public.gold_price_history(branch_id,karat_id,currency_code,buy_price_per_gram,sell_price_per_gram) VALUES(b,k,'YER',70,90);
 PERFORM public.gold_finance_activate(b,500);
 sale:=public.gold_create_sale(b,NULL,current_date,'YER',jsonb_build_array(jsonb_build_object('item_id',item)),jsonb_build_array(jsonb_build_object('payment_method','cash','cash_box_id',box,'amount',100)),NULL);
 PERFORM public.gold_confirm_sale(sale);
 IF (public.gold_finance_summary(b,current_date,current_date)->>'gross_profit')::numeric<>50 THEN RAISE EXCEPTION 'B finance failed'; END IF;
END;
$$;
SELECT set_config('request.jwt.claim.sub','66666666-6666-4666-8666-666666666604',true);
DO $$
BEGIN
 IF public.gold_has_access() OR EXISTS(SELECT 1 FROM public.branches) OR EXISTS(SELECT 1 FROM public.accounts)
 OR EXISTS(SELECT 1 FROM public.customers) OR EXISTS(SELECT 1 FROM public.gold_items) OR EXISTS(SELECT 1 FROM public.cash_boxes)
 THEN RAISE EXCEPTION 'Unassigned auth account can read business data'; END IF;
 IF has_function_privilege('authenticated','public.get_effective_screen_permissions(uuid)','EXECUTE') OR has_function_privilege('anon','public.has_role(uuid,public.app_role)','EXECUTE')
 THEN RAISE EXCEPTION 'Legacy callable helper still exposed'; END IF;
END;
$$;
RESET ROLE;
ROLLBACK;
