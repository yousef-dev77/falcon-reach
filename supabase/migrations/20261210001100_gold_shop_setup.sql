-- First-use configuration. Shared ERP account IDs, no opening postings or balance changes.
CREATE TABLE public.gold_shop_settings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL UNIQUE REFERENCES public.branches(id) ON DELETE RESTRICT,
  shop_name text NOT NULL CHECK (length(btrim(shop_name)) BETWEEN 1 AND 120),
  reporting_currency char(3) NOT NULL CHECK (reporting_currency IN ('YER','SAR','USD','AED')),
  default_cash_box_id uuid NOT NULL REFERENCES public.cash_boxes(id) ON DELETE RESTRICT,
  created_by uuid NOT NULL REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.gold_account_map (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  purpose text NOT NULL,
  display_code text NOT NULL,
  account_id uuid NOT NULL UNIQUE REFERENCES public.accounts(id) ON DELETE RESTRICT,
  UNIQUE (branch_id,purpose),
  UNIQUE (branch_id,display_code)
);
ALTER TABLE public.gold_shop_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_account_map ENABLE ROW LEVEL SECURITY;
CREATE POLICY gold_shop_settings_read ON public.gold_shop_settings FOR SELECT TO authenticated
USING (public.gold_has_access(branch_id));
CREATE POLICY gold_account_map_read ON public.gold_account_map FOR SELECT TO authenticated
USING (public.gold_has_role(ARRAY['owner','manager','accountant']::text[],branch_id));
REVOKE ALL ON public.gold_shop_settings,public.gold_account_map FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.gold_shop_settings,public.gold_account_map TO authenticated;
GRANT ALL ON public.gold_shop_settings,public.gold_account_map TO service_role;
CREATE TRIGGER gold_shop_settings_audit AFTER INSERT OR UPDATE OR DELETE ON public.gold_shop_settings FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
CREATE TRIGGER gold_account_map_audit AFTER INSERT OR UPDATE OR DELETE ON public.gold_account_map FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();

-- Only registered Gold cash boxes are exposed through this additional read policy.
CREATE POLICY gold_setup_cash_box_read ON public.cash_boxes FOR SELECT TO authenticated
USING (EXISTS (SELECT 1 FROM public.gold_shop_settings s
 WHERE s.default_cash_box_id=cash_boxes.id AND s.branch_id=cash_boxes.branch_id
 AND public.gold_has_access(s.branch_id)));

CREATE OR REPLACE FUNCTION public.gold_setup_shop(_branch_id uuid,_shop_name text,_reporting_currency text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE
  _existing public.gold_shop_settings%ROWTYPE;
  _row record;
  _parent uuid;
  _account uuid;
  _cash_account uuid;
  _cash_box uuid;
  _settings_id uuid;
  _prefix text;
BEGIN
  IF auth.uid() IS NULL OR _branch_id IS NULL
     OR NOT public.gold_has_role(ARRAY['owner','manager']::text[],_branch_id) THEN
    RAISE EXCEPTION 'تهيئة المحل تتطلب صلاحية المالك أو المدير' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.user_branch_assignments WHERE user_id=auth.uid() AND branch_id=_branch_id)
     AND NOT EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=auth.uid() AND role='admin' AND is_global) THEN
    RAISE EXCEPTION 'المستخدم غير مرتبط بهذا الفرع' USING ERRCODE='42501';
  END IF;
  PERFORM 1 FROM public.branches WHERE id=_branch_id AND is_active FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'الفرع غير نشط'; END IF;
  IF _shop_name IS NULL OR length(btrim(_shop_name)) NOT BETWEEN 1 AND 120
     OR _reporting_currency IS NULL OR _reporting_currency NOT IN ('YER','SAR','USD','AED') THEN
    RAISE EXCEPTION 'تحقق من اسم المحل وعملة العرض';
  END IF;
  SELECT * INTO _existing FROM public.gold_shop_settings WHERE branch_id=_branch_id;
  IF FOUND THEN
    IF _existing.shop_name<>btrim(_shop_name) OR _existing.reporting_currency<>_reporting_currency THEN
      RAISE EXCEPTION 'تمت تهيئة المحل سابقاً؛ تعديل الإعدادات يتطلب مساراً مستقلاً';
    END IF;
    RETURN _existing.id;
  END IF;
  _prefix:='G-'||replace(_branch_id::text,'-','')||'-';
  -- Parents precede children. All accounts initially block manual entry.
  FOR _row IN SELECT * FROM (VALUES
   (1,'assets','1','الأصول','asset',NULL::text),
   (2,'cash','1101','الصندوق النقدي','asset','assets'),
   (3,'bank','1102','البنوك','asset','assets'),
   (4,'receivables','1103','ديون العملاء','asset','assets'),
   (5,'inventory','1104','مخزون الذهب والمجوهرات','asset','assets'),
   (6,'workshop_inventory','1105','ذهب المحل لدى الورش','asset','assets'),
   (7,'payment_clearing','1106','مدفوعات قيد التسوية','asset','assets'),
   (8,'liabilities','2','الالتزامات','liability',NULL),
   (9,'suppliers','2101','ديون الموردين','liability','liabilities'),
   (10,'workshop_payable','2102','مستحقات الورش','liability','liabilities'),
   (11,'deposits','2103','عربون العملاء','liability','liabilities'),
   (12,'customer_credit','2104','أرصدة العملاء الدائنة','liability','liabilities'),
   (13,'tax_payable','2105','الضرائب المستحقة','liability','liabilities'),
   (14,'equity','3','حقوق الملكية','equity',NULL),
   (15,'capital','3101','رأس المال','equity','equity'),
   (16,'drawings','3102','مسحوبات المالك','equity','equity'),
   (17,'retained','3103','الأرباح المحتجزة','equity','equity'),
   (18,'revenue','4','الإيرادات','revenue',NULL),
   (19,'gold_sales','4101','مبيعات الذهب','revenue','revenue'),
   (20,'labor_sales','4102','إيرادات المصنعية','revenue','revenue'),
   (21,'stone_sales','4103','إيرادات الأحجار','revenue','revenue'),
   (22,'services','4104','إيرادات الصيانة والخدمات','revenue','revenue'),
   (23,'discounts','4105','خصومات ومردودات المبيعات','revenue','revenue'),
   (24,'expenses','5','التكاليف والمصروفات','expense',NULL),
   (25,'cogs','5101','تكلفة الذهب والمجوهرات المباعة','expense','expenses'),
   (26,'operating','5201','مصروفات المحل','expense','expenses'),
   (27,'abnormal_loss','5301','الفاقد غير الطبيعي وفروقات الجرد','expense','expenses'),
   (28,'fx_loss','5401','خسائر فروق العملات','expense','expenses'),
   (29,'fx_gain','4106','أرباح فروق العملات','revenue','revenue')
  ) AS v(sort_order,purpose,display_code,label,kind,parent_purpose) ORDER BY sort_order LOOP
    _parent:=NULL;
    IF _row.parent_purpose IS NOT NULL THEN
      SELECT account_id INTO STRICT _parent FROM public.gold_account_map WHERE branch_id=_branch_id AND purpose=_row.parent_purpose;
    END IF;
    INSERT INTO public.accounts(code,name,account_type,parent_id,level,allow_manual_entry,is_active)
    VALUES(_prefix||_row.display_code,'ذهب - '||_row.label,_row.kind::public.account_type,_parent,
      CASE WHEN _parent IS NULL THEN 1 ELSE 2 END,false,true)
    RETURNING id INTO _account;
    INSERT INTO public.gold_account_map(branch_id,purpose,display_code,account_id)
    VALUES(_branch_id,_row.purpose,_row.display_code,_account);
  END LOOP;
  SELECT account_id INTO STRICT _cash_account FROM public.gold_account_map WHERE branch_id=_branch_id AND purpose='cash';
  INSERT INTO public.cash_boxes(code,name,branch_id,account_id,opening_balance,current_balance,is_active)
  VALUES(_prefix||'CASH','صندوق الذهب الرئيسي',_branch_id,_cash_account,0,0,true)
  RETURNING id INTO _cash_box;
  INSERT INTO public.gold_locations(branch_id,location_code,name,location_type,created_by)
  VALUES(_branch_id,'SAFE','الخزنة الرئيسية','safe',auth.uid()),
        (_branch_id,'SHOWCASE','واجهة العرض','showcase',auth.uid())
  ON CONFLICT(branch_id,location_code) DO NOTHING;
  INSERT INTO public.gold_shop_settings(branch_id,shop_name,reporting_currency,default_cash_box_id,created_by)
  VALUES(_branch_id,btrim(_shop_name),_reporting_currency,_cash_box,auth.uid()) RETURNING id INTO _settings_id;
  RETURN _settings_id;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_setup_shop(uuid,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_setup_shop(uuid,text,text) TO authenticated,service_role;

CREATE OR REPLACE FUNCTION public.gold_setup_accounts(_branch_id uuid)
RETURNS TABLE(display_code text, account_name text, account_type text, parent_code text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public AS $$
BEGIN
 IF auth.uid() IS NULL OR _branch_id IS NULL OR NOT public.gold_has_role(ARRAY['owner','manager','accountant']::text[],_branch_id) THEN
   RAISE EXCEPTION 'لا تملك صلاحية الحسابات المتقدمة' USING ERRCODE='42501';
 END IF;
 RETURN QUERY SELECT m.display_code,a.name,a.account_type::text,p.display_code
 FROM public.gold_account_map m JOIN public.accounts a ON a.id=m.account_id
 LEFT JOIN public.gold_account_map p ON p.account_id=a.parent_id AND p.branch_id=m.branch_id
 WHERE m.branch_id=_branch_id ORDER BY m.display_code;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_setup_accounts(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_setup_accounts(uuid) TO authenticated,service_role;
