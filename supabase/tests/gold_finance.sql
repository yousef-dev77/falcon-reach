BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES('dddddddd-dddd-4ddd-8ddd-dddddddddddd','finance-ci@example.invalid',now(),'{"full_name":"CI"}');
INSERT INTO public.branches(id,code,name,is_active) VALUES('dddddddd-dddd-4ddd-8ddd-dddddddddd01','FIN-CI','Finance CI',true),('dddddddd-dddd-4ddd-8ddd-dddddddddd02','FIN-NO','No access',true);
INSERT INTO public.user_branch_assignments(user_id,branch_id,is_primary) VALUES('dddddddd-dddd-4ddd-8ddd-dddddddddddd','dddddddd-dddd-4ddd-8ddd-dddddddddd01',true);
INSERT INTO public.gold_user_access(user_id,branch_id,access_role) VALUES('dddddddd-dddd-4ddd-8ddd-dddddddddddd','dddddddd-dddd-4ddd-8ddd-dddddddddd01','owner');
DELETE FROM public.user_roles WHERE user_id='dddddddd-dddd-4ddd-8ddd-dddddddddddd' AND role='admin';
SELECT set_config('request.jwt.claim.sub','dddddddd-dddd-4ddd-8ddd-dddddddddddd',true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE b uuid:='dddddddd-dddd-4ddd-8ddd-dddddddddd01'; k uuid; loc uuid; box uuid; item uuid; sale uuid; ret uuid; buy uuid; ex uuid; s jsonb; r uuid:='dddddddd-dddd-4ddd-8ddd-dddddddddd03'; e uuid;
BEGIN
 PERFORM public.gold_setup_shop(b,'CI Gold','YER');
 SELECT default_cash_box_id INTO STRICT box FROM public.gold_shop_settings WHERE branch_id=b;
 SELECT id INTO STRICT k FROM public.gold_karats WHERE karat_value=21;
 SELECT id INTO STRICT loc FROM public.gold_locations WHERE branch_id=b AND location_code='SAFE';
 INSERT INTO public.gold_price_history(branch_id,karat_id,currency_code,buy_price_per_gram,sell_price_per_gram,created_by)
 VALUES(b,k,'YER',80,100,auth.uid());
 item:=public.gold_create_item(b,loc,'CI-1',NULL,'Ring','jewelry','new',k,2,0,'per_gram',10,120,'YER',NULL,NULL,NULL);
 PERFORM public.gold_finance_activate(b,1000);
 sale:=public.gold_create_sale(b,NULL,current_date,'YER',jsonb_build_array(jsonb_build_object('item_id',item)),jsonb_build_array(jsonb_build_object('payment_method','cash','cash_box_id',box,'amount',220)),NULL);
 PERFORM public.gold_confirm_sale(sale);
 s:=public.gold_finance_summary(b,current_date,current_date);
 IF (s->>'gross_profit')::numeric<>100 OR (s->>'cash')::numeric<>1220 THEN RAISE EXCEPTION 'Sale values: %',s; END IF;
 ret:=public.gold_create_sale_return(sale,ARRAY[item],jsonb_build_array(jsonb_build_object('payment_method','cash','cash_box_id',box,'amount',220)),'CI return',NULL);
 PERFORM public.gold_confirm_sale_return(ret);
 s:=public.gold_finance_summary(b,current_date,current_date);
 IF (s->>'gross_profit')::numeric<>0 OR (s->>'cash')::numeric<>1000 THEN RAISE EXCEPTION 'Return values: %',s; END IF;
 buy:=public.gold_create_scrap_purchase(b,loc,'CI seller',NULL,NULL,'other','CI-1234',current_date,'YER',jsonb_build_array(jsonb_build_object('karat_id',k,'gross_weight',1)),jsonb_build_array(jsonb_build_object('payment_method','cash','cash_box_id',box,'amount',80)),NULL);
 PERFORM public.gold_confirm_scrap_purchase(buy);
 ex:=public.gold_create_exchange(b,loc,NULL,'CI party',NULL,NULL,'other','CI-5678',current_date,'YER',jsonb_build_array(jsonb_build_object('karat_id',k,'gross_weight',1)),jsonb_build_array(jsonb_build_object('item_id',item)),jsonb_build_array(jsonb_build_object('payment_method','cash','cash_box_id',box,'amount',140)),NULL);
 PERFORM public.gold_confirm_exchange(ex);
 e:=public.gold_finance_expense(b,r,20,'CI expense');
 IF e IS DISTINCT FROM public.gold_finance_expense(b,r,20,'CI expense') THEN RAISE EXCEPTION 'Duplicate expense'; END IF;
 s:=public.gold_finance_summary(b,current_date,current_date);
 IF (s->>'recorded_result')::numeric<>80 OR (s->>'cash')::numeric<>1040 OR (s->>'unintegrated_movements')::numeric<>0 THEN RAISE EXCEPTION 'Final totals: %',s; END IF;
 IF EXISTS(SELECT 1 FROM public.gold_finance_lines WHERE branch_id=b GROUP BY entry_id HAVING sum(debit)<>sum(credit)) THEN RAISE EXCEPTION 'Unbalanced entry'; END IF;
 IF (SELECT count(*) FROM public.gold_finance_entries WHERE branch_id=b)<>6 THEN RAISE EXCEPTION 'Missing or duplicated entries'; END IF;
 BEGIN
  PERFORM public.gold_finance_summary('dddddddd-dddd-4ddd-8ddd-dddddddddd02',current_date,current_date);
  RAISE EXCEPTION 'Cross branch summary allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  UPDATE public.gold_finance_lines SET debit=1 WHERE branch_id=b;
  RAISE EXCEPTION 'Direct ledger update allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END;
$$;
RESET ROLE;
ROLLBACK;
