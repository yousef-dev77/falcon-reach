-- Gold-only double entry ledger. The shared ERP account map supplies account identities.
-- No writes to the legacy journal tables or cash box balances.
CREATE TABLE public.gold_finance_state (
 branch_id uuid PRIMARY KEY REFERENCES public.gold_shop_settings(branch_id) ON DELETE RESTRICT,
 currency_code char(3) NOT NULL,
 start_date date NOT NULL,
 activated_at timestamptz NOT NULL DEFAULT now(),
 activated_by uuid NOT NULL REFERENCES auth.users(id)
);
CREATE TABLE public.gold_finance_entries (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 branch_id uuid NOT NULL REFERENCES public.gold_finance_state(branch_id),
 source_type text NOT NULL CHECK(source_type IN ('opening','opening_item','sale','return','purchase','exchange','expense')),
 source_id uuid NOT NULL,
 entry_date date NOT NULL,
 currency_code char(3) NOT NULL,
 description text NOT NULL,
 created_by uuid NOT NULL REFERENCES auth.users(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(branch_id,source_type,source_id),UNIQUE(id,branch_id)
);
CREATE TABLE public.gold_finance_lines (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 entry_id uuid NOT NULL,
 branch_id uuid NOT NULL,
 purpose text NOT NULL,
 debit numeric(18,2) NOT NULL DEFAULT 0,
 credit numeric(18,2) NOT NULL DEFAULT 0,
 FOREIGN KEY(entry_id,branch_id) REFERENCES public.gold_finance_entries(id,branch_id),
 FOREIGN KEY(branch_id,purpose) REFERENCES public.gold_account_map(branch_id,purpose),
 UNIQUE(entry_id,purpose),
 CHECK((debit>0 AND credit=0) OR (credit>0 AND debit=0))
);
CREATE INDEX gold_finance_entries_date_idx ON public.gold_finance_entries(branch_id,entry_date);
ALTER TABLE public.gold_finance_state ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_finance_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_finance_lines ENABLE ROW LEVEL SECURITY;
CREATE FUNCTION public.gold_finance_allowed(_branch uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT auth.uid() IS NOT NULL AND _branch IS NOT NULL
 AND public.gold_has_role(ARRAY['owner','manager','accountant']::text[],_branch)
 AND (EXISTS(SELECT 1 FROM public.user_branch_assignments WHERE user_id=auth.uid() AND branch_id=_branch)
 OR EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=auth.uid() AND role='admin' AND is_global));
$$;
REVOKE ALL ON FUNCTION public.gold_finance_allowed(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_finance_allowed(uuid) TO authenticated,service_role;
CREATE POLICY gold_finance_state_read ON public.gold_finance_state FOR SELECT TO authenticated USING(public.gold_has_access(branch_id));
CREATE POLICY gold_finance_entries_read ON public.gold_finance_entries FOR SELECT TO authenticated USING(public.gold_finance_allowed(branch_id));
CREATE POLICY gold_finance_lines_read ON public.gold_finance_lines FOR SELECT TO authenticated USING(public.gold_finance_allowed(branch_id));
REVOKE ALL ON public.gold_finance_state,public.gold_finance_entries,public.gold_finance_lines FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.gold_finance_state,public.gold_finance_entries,public.gold_finance_lines TO authenticated;
GRANT ALL ON public.gold_finance_state,public.gold_finance_entries,public.gold_finance_lines TO service_role;

-- Internal posting. Positive signed amount is debit; negative is credit.
CREATE FUNCTION public.gold_finance_post(_branch uuid,_kind text,_source uuid,_date date,_currency text,_memo text,_lines jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE _state public.gold_finance_state%ROWTYPE; _id uuid; _sum numeric; _count int;
BEGIN
 SELECT * INTO STRICT _state FROM public.gold_finance_state WHERE branch_id=_branch;
 IF auth.uid() IS NULL OR _currency IS DISTINCT FROM _state.currency_code::text THEN
  RAISE EXCEPTION 'اختر عملة المحل في هذه العملية؛ تحويل العملات المالي غير مفعل بعد';
 END IF;
 IF _date IS NULL OR _date<_state.start_date OR _date>current_date THEN RAISE EXCEPTION 'تاريخ العملية خارج فترة التشغيل المالي'; END IF;
 IF EXISTS(SELECT 1 FROM public.fiscal_periods WHERE is_closed AND _date BETWEEN start_date AND end_date) THEN RAISE EXCEPTION 'الفترة المالية مغلقة'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_to_recordset(_lines) AS x(purpose text,amount numeric)
  WHERE amount IS NULL OR amount<>round(amount,2) OR purpose IS NULL
  OR purpose IN ('assets','liabilities','equity','revenue','expenses')
  OR NOT EXISTS(SELECT 1 FROM public.gold_account_map m WHERE m.branch_id=_branch AND m.purpose=x.purpose)) THEN
  RAISE EXCEPTION 'حساب أو مبلغ القيد التلقائي غير صالح';
 END IF;
 SELECT coalesce(sum(amount),0) INTO _sum FROM jsonb_to_recordset(_lines) AS x(purpose text,amount numeric);
 IF _sum<>0 THEN RAISE EXCEPTION 'القيد المالي غير متوازن: %',_sum; END IF;
 SELECT count(*) INTO _count FROM (SELECT purpose FROM jsonb_to_recordset(_lines) AS x(purpose text,amount numeric) GROUP BY purpose HAVING sum(amount)<>0) q;
 IF _count<2 THEN RAISE EXCEPTION 'القيد المالي فارغ'; END IF;
 INSERT INTO public.gold_finance_entries(branch_id,source_type,source_id,entry_date,currency_code,description,created_by)
 VALUES(_branch,_kind,_source,_date,_currency,_memo,auth.uid()) RETURNING id INTO _id;
 INSERT INTO public.gold_finance_lines(entry_id,branch_id,purpose,debit,credit)
 SELECT _id,_branch,purpose,greatest(sum(amount),0),greatest(-sum(amount),0)
 FROM jsonb_to_recordset(_lines) AS x(purpose text,amount numeric) GROUP BY purpose HAVING sum(amount)<>0;
 RETURN _id;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_finance_post(uuid,text,uuid,date,text,text,jsonb) FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.gold_finance_line(_purpose text,_amount numeric) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
 SELECT jsonb_build_object('purpose',_purpose,'amount',_amount)
$$;
REVOKE ALL ON FUNCTION public.gold_finance_line(text,numeric) FROM PUBLIC,anon,authenticated;

-- A deliberate initial cutover. Do not infer opening liabilities or capital from historic activity.
CREATE FUNCTION public.gold_finance_activate(_branch uuid,_cash numeric)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE _setup public.gold_shop_settings%ROWTYPE; _inventory numeric;
BEGIN
 IF NOT public.gold_finance_allowed(_branch) OR NOT public.gold_has_role(ARRAY['owner','manager']::text[],_branch) THEN RAISE EXCEPTION 'تفعيل الحسابات للمالك أو المدير فقط' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.branches WHERE id=_branch AND is_active FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'الفرع غير نشط'; END IF;
 SELECT * INTO STRICT _setup FROM public.gold_shop_settings WHERE branch_id=_branch;
 IF EXISTS(SELECT 1 FROM public.gold_finance_state WHERE branch_id=_branch) THEN RAISE EXCEPTION 'تم تفعيل الحسابات سابقاً'; END IF;
 IF _cash IS NULL OR _cash<0 OR _cash<>round(_cash,2) THEN RAISE EXCEPTION 'أدخل مبلغ الصندوق الفعلي'; END IF;
 IF EXISTS(SELECT 1 FROM public.gold_stock_movements WHERE branch_id=_branch AND movement_type<>'opening')
 OR EXISTS(SELECT 1 FROM public.gold_cash_movements WHERE branch_id=_branch)
 OR EXISTS(SELECT 1 FROM public.gold_sales WHERE branch_id=_branch AND status='confirmed')
 OR EXISTS(SELECT 1 FROM public.gold_scrap_purchases WHERE branch_id=_branch AND status='confirmed')
 OR EXISTS(SELECT 1 FROM public.gold_exchanges WHERE branch_id=_branch AND status='confirmed')
 OR EXISTS(SELECT 1 FROM public.gold_partner_money_movements WHERE branch_id=_branch)
 OR EXISTS(SELECT 1 FROM public.gold_partner_weight_movements WHERE branch_id=_branch)
 THEN RAISE EXCEPTION 'توجد عمليات سابقة؛ يلزم تسوية افتتاحية مستقلة قبل تفعيل المحاسبة. لم تتغير البيانات'; END IF;
 IF EXISTS(SELECT 1 FROM public.gold_items WHERE branch_id=_branch AND (status<>'available' OR currency_code<>_setup.reporting_currency OR purchase_cost<=0)) THEN
  RAISE EXCEPTION 'تحقق من تكلفة وعملة وحالة القطع الافتتاحية قبل التفعيل';
 END IF;
 SELECT coalesce(sum(purchase_cost),0) INTO _inventory FROM public.gold_items WHERE branch_id=_branch;
 INSERT INTO public.gold_finance_state(branch_id,currency_code,start_date,activated_by)
 VALUES(_branch,_setup.reporting_currency,current_date,auth.uid());
 IF _cash+_inventory>0 THEN
  PERFORM public.gold_finance_post(_branch,'opening',_branch,current_date,_setup.reporting_currency::text,'الأرصدة الافتتاحية المملوكة للمحل',
   jsonb_build_array(public.gold_finance_line('cash',_cash),public.gold_finance_line('inventory',_inventory),public.gold_finance_line('capital',-_cash-_inventory)));
 END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_finance_activate(uuid,numeric) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_finance_activate(uuid,numeric) TO authenticated;

-- Post on confirmation in the same transaction as stock and payment updates.
CREATE FUNCTION public.gold_finance_document_trigger() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE _kind text; _date date; _memo text; _cost numeric:=0; _gold numeric:=0; _labor numeric:=0; _stone numeric:=0; _lines jsonb; _pay jsonb; _bad boolean;
BEGIN
 IF NEW.status<>'confirmed' OR OLD.status='confirmed' THEN RETURN NEW; END IF;
 PERFORM 1 FROM public.branches WHERE id=NEW.branch_id FOR UPDATE;
 IF NOT EXISTS(SELECT 1 FROM public.gold_finance_state WHERE branch_id=NEW.branch_id) THEN RETURN NEW; END IF;
 IF TG_TABLE_NAME='gold_sales' THEN
  _kind:='sale';_date:=NEW.sale_date;_memo:='بيع '||NEW.invoice_number;
  SELECT coalesce(sum(l.purchase_cost_snapshot),0),coalesce(sum(l.gold_amount),0),coalesce(sum(l.labor_amount),0),coalesce(sum(l.stone_amount),0),
   coalesce(bool_or(l.purchase_currency_code_snapshot<>NEW.currency_code OR l.purchase_cost_snapshot<=0 OR i.purchase_cost<>l.purchase_cost_snapshot OR i.currency_code<>l.purchase_currency_code_snapshot),false)
   INTO _cost,_gold,_labor,_stone,_bad FROM public.gold_sale_lines l JOIN public.gold_items i ON i.id=l.item_id WHERE l.sale_id=NEW.id;
  IF _bad THEN RAISE EXCEPTION 'تكلفة القطعة مفقودة أو تغيرت أو بعملة مختلفة؛ أعد إعداد الفاتورة'; END IF;
  SELECT coalesce(jsonb_agg(public.gold_finance_line(CASE payment_method WHEN 'cash' THEN 'cash' WHEN 'bank_transfer' THEN 'bank' WHEN 'card' THEN 'bank' ELSE 'payment_clearing' END,amount)),'[]') INTO _pay FROM public.gold_sale_payments WHERE sale_id=NEW.id AND status='confirmed';
  _lines:=_pay||jsonb_build_array(public.gold_finance_line('receivables',NEW.due_amount),public.gold_finance_line('gold_sales',-_gold),public.gold_finance_line('labor_sales',-_labor),public.gold_finance_line('stone_sales',-_stone),public.gold_finance_line('discounts',NEW.discount_amount),public.gold_finance_line('tax_payable',-NEW.tax_amount),public.gold_finance_line('cogs',_cost),public.gold_finance_line('inventory',-_cost));
 ELSIF TG_TABLE_NAME='gold_sale_returns' THEN
  _kind:='return';_date:=NEW.return_date;_memo:='مرتجع '||NEW.return_number;
  IF NOT EXISTS(SELECT 1 FROM public.gold_finance_entries WHERE branch_id=NEW.branch_id AND source_type='sale' AND source_id=NEW.original_sale_id) THEN RAISE EXCEPTION 'الفاتورة الأصلية غير مرحلة مالياً'; END IF;
  SELECT coalesce(sum(l.purchase_cost_snapshot),0),coalesce(sum(l.gold_amount),0),coalesce(sum(l.labor_amount),0),coalesce(sum(l.stone_amount),0)
   INTO _cost,_gold,_labor,_stone FROM public.gold_sale_return_lines r JOIN public.gold_sale_lines l ON l.id=r.sale_line_id WHERE r.return_id=NEW.id;
  SELECT coalesce(jsonb_agg(public.gold_finance_line(CASE payment_method WHEN 'cash' THEN 'cash' WHEN 'bank_transfer' THEN 'bank' WHEN 'card' THEN 'bank' ELSE 'payment_clearing' END,-amount)),'[]') INTO _pay FROM public.gold_sale_return_refunds WHERE return_id=NEW.id AND status='confirmed';
  _lines:=_pay||jsonb_build_array(public.gold_finance_line('receivables',-NEW.due_reduction_amount),public.gold_finance_line('customer_credit',-NEW.customer_credit_amount),public.gold_finance_line('gold_sales',_gold),public.gold_finance_line('labor_sales',_labor),public.gold_finance_line('stone_sales',_stone),public.gold_finance_line('discounts',-NEW.discount_amount),public.gold_finance_line('tax_payable',NEW.tax_amount),public.gold_finance_line('cogs',-_cost),public.gold_finance_line('inventory',_cost));
 ELSIF TG_TABLE_NAME='gold_scrap_purchases' THEN
  _kind:='purchase';_date:=NEW.purchase_date;_memo:='شراء ذهب '||NEW.purchase_number;
  SELECT coalesce(jsonb_agg(public.gold_finance_line(CASE payment_method WHEN 'cash' THEN 'cash' WHEN 'bank_transfer' THEN 'bank' WHEN 'card' THEN 'bank' ELSE 'payment_clearing' END,-amount)),'[]') INTO _pay FROM public.gold_scrap_purchase_payments WHERE purchase_id=NEW.id AND status='confirmed';
  _lines:=_pay||jsonb_build_array(public.gold_finance_line('inventory',NEW.total_amount));
 ELSIF TG_TABLE_NAME='gold_exchanges' THEN
  _kind:='exchange';_date:=NEW.exchange_date;_memo:='استبدال '||NEW.exchange_number;
  SELECT coalesce(sum(l.purchase_cost_snapshot),0),coalesce(sum(l.gold_amount),0),coalesce(sum(l.labor_amount),0),coalesce(sum(l.stone_amount),0),
   coalesce(bool_or(l.purchase_currency_code_snapshot<>NEW.currency_code OR l.purchase_cost_snapshot<=0 OR i.purchase_cost<>l.purchase_cost_snapshot OR i.currency_code<>l.purchase_currency_code_snapshot),false)
   INTO _cost,_gold,_labor,_stone,_bad FROM public.gold_exchange_out_lines l JOIN public.gold_items i ON i.id=l.item_id WHERE l.exchange_id=NEW.id;
  IF _bad THEN RAISE EXCEPTION 'تكلفة القطعة الصادرة مفقودة أو غير مطابقة'; END IF;
  SELECT coalesce(jsonb_agg(public.gold_finance_line(CASE payment_method WHEN 'cash' THEN 'cash' WHEN 'bank_transfer' THEN 'bank' WHEN 'card' THEN 'bank' ELSE 'payment_clearing' END,CASE direction WHEN 'in' THEN amount ELSE -amount END)),'[]') INTO _pay FROM public.gold_exchange_cash_lines WHERE exchange_id=NEW.id AND status='confirmed';
  _lines:=_pay||jsonb_build_array(public.gold_finance_line('inventory',NEW.incoming_total-_cost),public.gold_finance_line('cogs',_cost),public.gold_finance_line('gold_sales',-_gold),public.gold_finance_line('labor_sales',-_labor),public.gold_finance_line('stone_sales',-_stone),public.gold_finance_line('discounts',NEW.outgoing_discount_amount),public.gold_finance_line('tax_payable',-NEW.outgoing_tax_amount));
 ELSE RAISE EXCEPTION 'Unsupported finance source';
 END IF;
 PERFORM public.gold_finance_post(NEW.branch_id,_kind,NEW.id,_date,NEW.currency_code::text,_memo,_lines);
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_finance_document_trigger() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER gold_finance_sale AFTER UPDATE OF status ON public.gold_sales FOR EACH ROW EXECUTE FUNCTION public.gold_finance_document_trigger();
CREATE TRIGGER gold_finance_return AFTER UPDATE OF status ON public.gold_sale_returns FOR EACH ROW EXECUTE FUNCTION public.gold_finance_document_trigger();
CREATE TRIGGER gold_finance_purchase AFTER UPDATE OF status ON public.gold_scrap_purchases FOR EACH ROW EXECUTE FUNCTION public.gold_finance_document_trigger();
CREATE TRIGGER gold_finance_exchange AFTER UPDATE OF status ON public.gold_exchanges FOR EACH ROW EXECUTE FUNCTION public.gold_finance_document_trigger();

-- Manual stock entry is explicitly a capital contribution, not a purchase/payment.
CREATE FUNCTION public.gold_finance_opening_item_trigger() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE _item public.gold_items%ROWTYPE;
BEGIN
 IF NEW.movement_type<>'opening' THEN RETURN NEW; END IF;
 PERFORM 1 FROM public.branches WHERE id=NEW.branch_id FOR UPDATE;
 IF NOT EXISTS(SELECT 1 FROM public.gold_finance_state WHERE branch_id=NEW.branch_id) THEN RETURN NEW; END IF;
 IF NOT public.gold_finance_allowed(NEW.branch_id) OR NOT public.gold_has_role(ARRAY['owner','manager']::text[],NEW.branch_id) THEN RAISE EXCEPTION 'إضافة ذهب مملوك كرأس مال تتطلب المالك أو المدير'; END IF;
 SELECT * INTO STRICT _item FROM public.gold_items WHERE id=NEW.item_id AND branch_id=NEW.branch_id;
 IF _item.purchase_cost<=0 THEN RAISE EXCEPTION 'أدخل تكلفة الذهب المملوك للمحل قبل إضافته'; END IF;
 PERFORM public.gold_finance_post(NEW.branch_id,'opening_item',_item.id,current_date,_item.currency_code::text,'إضافة ذهب مملوك كرأس مال: '||_item.item_code,
 jsonb_build_array(public.gold_finance_line('inventory',_item.purchase_cost),public.gold_finance_line('capital',-_item.purchase_cost)));
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_finance_opening_item_trigger() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER gold_finance_opening_item AFTER INSERT ON public.gold_stock_movements FOR EACH ROW EXECUTE FUNCTION public.gold_finance_opening_item_trigger();

CREATE FUNCTION public.gold_finance_expense(_branch uuid,_request uuid,_amount numeric,_memo text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE _state public.gold_finance_state%ROWTYPE; _existing public.gold_finance_entries%ROWTYPE; _balance numeric;
BEGIN
 IF NOT public.gold_finance_allowed(_branch) THEN RAISE EXCEPTION 'لا تملك صلاحية المصروفات' USING ERRCODE='42501'; END IF;
 IF _request IS NULL OR _amount IS NULL OR _amount<=0 OR _amount<>round(_amount,2) OR nullif(btrim(_memo),'') IS NULL OR length(_memo)>200 THEN RAISE EXCEPTION 'أدخل مبلغاً ووصفاً صحيحين'; END IF;
 PERFORM 1 FROM public.branches WHERE id=_branch FOR UPDATE;
 SELECT * INTO STRICT _state FROM public.gold_finance_state WHERE branch_id=_branch;
 SELECT * INTO _existing FROM public.gold_finance_entries WHERE branch_id=_branch AND source_type='expense' AND source_id=_request;
 IF FOUND THEN
  IF _existing.description<>btrim(_memo) OR NOT EXISTS(SELECT 1 FROM public.gold_finance_lines WHERE entry_id=_existing.id AND purpose='operating' AND debit=_amount) THEN RAISE EXCEPTION 'رقم الطلب سبق استخدامه بقيم مختلفة'; END IF;
  RETURN _existing.id;
 END IF;
 SELECT coalesce(sum(debit-credit),0) INTO _balance FROM public.gold_finance_lines WHERE branch_id=_branch AND purpose='cash';
 IF _amount>_balance THEN RAISE EXCEPTION 'الرصيد النقدي المسجل لا يكفي لهذا المصروف'; END IF;
 RETURN public.gold_finance_post(_branch,'expense',_request,current_date,_state.currency_code::text,btrim(_memo),
 jsonb_build_array(public.gold_finance_line('operating',_amount),public.gold_finance_line('cash',-_amount)));
END;
$$;
REVOKE ALL ON FUNCTION public.gold_finance_expense(uuid,uuid,numeric,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_finance_expense(uuid,uuid,numeric,text) TO authenticated;

CREATE FUNCTION public.gold_finance_summary(_branch uuid,_from date,_to date) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public AS $$
DECLARE _state public.gold_finance_state%ROWTYPE; _sales numeric; _cost numeric; _expenses numeric; _cash numeric; _bank numeric; _clearing numeric; _receivable numeric; _credit numeric; _gaps bigint; _tax numeric;
BEGIN
 IF NOT public.gold_finance_allowed(_branch) THEN RAISE EXCEPTION 'لا تملك صلاحية التقارير المالية' USING ERRCODE='42501'; END IF;
 IF _from IS NULL OR _to IS NULL OR _from>_to OR _to>current_date THEN RAISE EXCEPTION 'تحقق من فترة التقرير'; END IF;
 SELECT * INTO _state FROM public.gold_finance_state WHERE branch_id=_branch;
 IF NOT FOUND THEN RETURN jsonb_build_object('active',false); END IF;
 SELECT coalesce(sum(l.credit-l.debit) FILTER(WHERE purpose IN('gold_sales','labor_sales','stone_sales','services','discounts') AND e.entry_date>=_from),0),
 coalesce(sum(l.debit-l.credit) FILTER(WHERE purpose='cogs' AND e.entry_date>=_from),0),
 coalesce(sum(l.debit-l.credit) FILTER(WHERE purpose='operating' AND e.entry_date>=_from),0),
 coalesce(sum(l.debit-l.credit) FILTER(WHERE purpose='cash'),0),
 coalesce(sum(l.debit-l.credit) FILTER(WHERE purpose='bank'),0),
 coalesce(sum(l.debit-l.credit) FILTER(WHERE purpose='payment_clearing'),0),
 coalesce(sum(l.debit-l.credit) FILTER(WHERE purpose='receivables'),0),
 coalesce(sum(l.credit-l.debit) FILTER(WHERE purpose='customer_credit'),0),
 coalesce(sum(l.credit-l.debit) FILTER(WHERE purpose='tax_payable'),0)
 INTO _sales,_cost,_expenses,_cash,_bank,_clearing,_receivable,_credit,_tax
 FROM public.gold_finance_entries e JOIN public.gold_finance_lines l ON l.entry_id=e.id AND l.branch_id=e.branch_id
 WHERE e.branch_id=_branch AND e.entry_date<=_to;
 SELECT (SELECT count(*) FROM public.gold_stock_movements WHERE branch_id=_branch AND created_at>=_state.activated_at AND movement_type NOT IN('opening','sale','sale_return','scrap_purchase','exchange_in','exchange_out'))
 + (SELECT count(*) FROM public.gold_partner_money_movements WHERE branch_id=_branch AND created_at>=_state.activated_at)
 + (SELECT count(*) FROM public.gold_partner_weight_movements WHERE branch_id=_branch AND created_at>=_state.activated_at)
 INTO _gaps;
 RETURN jsonb_build_object('active',true,'currency',_state.currency_code,'start_date',_state.start_date,'sales',_sales,'cost',_cost,'expenses',_expenses,'gross_profit',_sales-_cost,'recorded_result',_sales-_cost-_expenses,'cash',_cash,'bank_movements',_bank,'clearing',_clearing,'receivables',_receivable,'customer_credit',_credit,'tax',_tax,'unintegrated_movements',_gaps);
END;
$$;
REVOKE ALL ON FUNCTION public.gold_finance_summary(uuid,date,date) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_finance_summary(uuid,date,date) TO authenticated;
