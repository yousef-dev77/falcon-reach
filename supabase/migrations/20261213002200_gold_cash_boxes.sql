-- Reuse shared cash_boxes and the existing Gold cash control account.
-- No historical balance changes and no new ledger accounts.
CREATE FUNCTION public.gold_cash_box_manage(_branch uuid,_action text,_name text DEFAULT NULL,_box uuid DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public AS $gold_box$
DECLARE s public.gold_shop_settings%ROWTYPE; result uuid; cash_account uuid; box_name text;
BEGIN
 IF auth.uid() IS NULL OR _branch IS NULL OR NOT public.gold_has_role(ARRAY['owner','manager']::text[],_branch) THEN
  RAISE EXCEPTION 'لا تملك صلاحية إدارة صناديق هذا الفرع' USING ERRCODE='42501';
 END IF;
 PERFORM 1 FROM public.branches WHERE id=_branch AND is_active FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'الفرع غير نشط' USING ERRCODE='22023'; END IF;
 SELECT * INTO s FROM public.gold_shop_settings WHERE branch_id=_branch FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'جهّز المحل أولاً' USING ERRCODE='22023'; END IF;
 SELECT account_id INTO STRICT cash_account FROM public.gold_account_map WHERE branch_id=_branch AND purpose='cash';
 IF _action='create' THEN
  box_name:=btrim(_name);
  IF box_name IS NULL OR length(box_name) NOT BETWEEN 2 AND 100 OR box_name !~ '[ء-ي]' OR box_name !~ '^[ء-ي٠-٩۰-۹0-9 -]+$' THEN
   RAISE EXCEPTION 'أدخل اسم الصندوق بالعربية (من حرفين إلى 100 حرف)' USING ERRCODE='22023';
  END IF;
  IF EXISTS(SELECT 1 FROM public.cash_boxes WHERE branch_id=_branch AND btrim(name)=box_name) THEN
   RAISE EXCEPTION 'يوجد صندوق بهذا الاسم في المحل' USING ERRCODE='23505';
  END IF;
  INSERT INTO public.cash_boxes(code,name,branch_id,account_id,opening_balance,current_balance,is_active)
  VALUES('G-'||replace(_branch::text,'-','')||'-CASH-'||replace(gen_random_uuid()::text,'-',''),box_name,_branch,cash_account,0,0,true)
  RETURNING id INTO result;
 ELSIF _action='default' THEN
  SELECT id INTO result FROM public.cash_boxes WHERE id=_box AND branch_id=_branch AND account_id=cash_account AND is_active FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'الصندوق غير نشط أو غير تابع للمحل' USING ERRCODE='42501'; END IF;
  UPDATE public.gold_shop_settings SET default_cash_box_id=result WHERE branch_id=_branch;
 ELSE RAISE EXCEPTION 'العملية غير متاحة' USING ERRCODE='22023';
 END IF;
 IF _action='create' THEN
  INSERT INTO public.gold_audit_logs(branch_id,entity_table,entity_id,action,new_data,actor_id)
  VALUES(_branch,'cash_boxes',result,'INSERT',jsonb_build_object('name',box_name,'account_id',cash_account),auth.uid());
 END IF;
 RETURN result;
END;
$gold_box$;
REVOKE ALL ON FUNCTION public.gold_cash_box_manage(uuid,text,text,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_cash_box_manage(uuid,text,text,uuid) TO authenticated;
NOTIFY pgrst, 'reload schema';
