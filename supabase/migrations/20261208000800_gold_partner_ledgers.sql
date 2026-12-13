-- Falcon Gold partner directory and dual weight/money ledgers.
-- Append-only ledger movements are posted only by transactional RPCs.
-- Debit weight/money means the partner owes the business; credit means
-- the business owes the partner.

CREATE SEQUENCE IF NOT EXISTS public.gold_partner_adjustment_number_seq;

CREATE TABLE IF NOT EXISTS public.gold_partners (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  partner_code text NOT NULL CHECK (char_length(btrim(partner_code)) BETWEEN 2 AND 40),
  partner_type text NOT NULL CHECK (partner_type IN ('supplier', 'workshop', 'both')),
  name text NOT NULL CHECK (char_length(btrim(name)) BETWEEN 2 AND 180),
  contact_person text,
  phone text,
  email text,
  address text,
  tax_number text,
  is_active boolean NOT NULL DEFAULT true,
  notes text,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  updated_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS gold_partners_branch_code_uidx
  ON public.gold_partners (branch_id, upper(btrim(partner_code)));
CREATE INDEX IF NOT EXISTS gold_partners_branch_type_idx
  ON public.gold_partners (branch_id, partner_type, is_active);
CREATE INDEX IF NOT EXISTS gold_partners_branch_name_idx
  ON public.gold_partners (branch_id, lower(name));

CREATE TABLE IF NOT EXISTS public.gold_partner_ledger_adjustments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  adjustment_number text NOT NULL UNIQUE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  partner_id uuid NOT NULL REFERENCES public.gold_partners(id) ON DELETE RESTRICT,
  adjustment_type text NOT NULL CHECK (adjustment_type IN ('opening_balance', 'adjustment')),
  effective_date date NOT NULL DEFAULT CURRENT_DATE,
  reason text NOT NULL CHECK (char_length(btrim(reason)) BETWEEN 3 AND 500),
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'confirmed', 'cancelled')),
  notes text,
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  confirmed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  confirmed_at timestamptz,
  cancelled_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  cancelled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS gold_partner_adjustments_branch_date_idx
  ON public.gold_partner_ledger_adjustments (branch_id, effective_date DESC);
CREATE INDEX IF NOT EXISTS gold_partner_adjustments_partner_date_idx
  ON public.gold_partner_ledger_adjustments (partner_id, effective_date DESC);

CREATE TABLE IF NOT EXISTS public.gold_partner_weight_adjustment_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  adjustment_id uuid NOT NULL REFERENCES public.gold_partner_ledger_adjustments(id) ON DELETE RESTRICT,
  line_number integer NOT NULL CHECK (line_number > 0),
  karat_id uuid NOT NULL REFERENCES public.gold_karats(id) ON DELETE RESTRICT,
  entry_side text NOT NULL CHECK (entry_side IN ('debit', 'credit')),
  gross_weight numeric(18,3) NOT NULL CHECK (gross_weight > 0),
  stone_weight numeric(18,3) NOT NULL DEFAULT 0 CHECK (stone_weight >= 0 AND stone_weight <= gross_weight),
  net_gold_weight numeric(18,3) GENERATED ALWAYS AS (gross_weight - stone_weight) STORED,
  notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (adjustment_id, line_number),
  CHECK (gross_weight - stone_weight > 0)
);

CREATE TABLE IF NOT EXISTS public.gold_partner_money_adjustment_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  adjustment_id uuid NOT NULL REFERENCES public.gold_partner_ledger_adjustments(id) ON DELETE RESTRICT,
  line_number integer NOT NULL CHECK (line_number > 0),
  currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  entry_side text NOT NULL CHECK (entry_side IN ('debit', 'credit')),
  amount numeric(18,2) NOT NULL CHECK (amount > 0),
  notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (adjustment_id, line_number)
);

CREATE TABLE IF NOT EXISTS public.gold_partner_weight_movements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  partner_id uuid NOT NULL REFERENCES public.gold_partners(id) ON DELETE RESTRICT,
  karat_id uuid NOT NULL REFERENCES public.gold_karats(id) ON DELETE RESTRICT,
  effective_date date NOT NULL,
  entry_side text NOT NULL CHECK (entry_side IN ('debit', 'credit')),
  movement_type text NOT NULL CHECK (movement_type IN (
    'opening_balance', 'adjustment', 'gold_delivered', 'gold_received',
    'workshop_delivery', 'workshop_return', 'supplier_delivery',
    'supplier_return', 'melting_delivery', 'melting_return', 'other'
  )),
  gross_weight numeric(18,3) NOT NULL CHECK (gross_weight > 0),
  stone_weight numeric(18,3) NOT NULL DEFAULT 0 CHECK (stone_weight >= 0 AND stone_weight <= gross_weight),
  net_gold_weight numeric(18,3) GENERATED ALWAYS AS (gross_weight - stone_weight) STORED,
  reference_type text NOT NULL,
  reference_id uuid NOT NULL,
  reference_line_id uuid NOT NULL,
  notes text,
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (reference_type, reference_line_id),
  CHECK (gross_weight - stone_weight > 0)
);

CREATE INDEX IF NOT EXISTS gold_partner_weight_movements_statement_idx
  ON public.gold_partner_weight_movements (branch_id, partner_id, karat_id, effective_date, created_at);

CREATE TABLE IF NOT EXISTS public.gold_partner_money_movements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  partner_id uuid NOT NULL REFERENCES public.gold_partners(id) ON DELETE RESTRICT,
  effective_date date NOT NULL,
  currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  entry_side text NOT NULL CHECK (entry_side IN ('debit', 'credit')),
  movement_type text NOT NULL CHECK (movement_type IN (
    'opening_balance', 'adjustment', 'purchase_on_account', 'sale_on_account',
    'workshop_charge', 'payment', 'receipt', 'settlement', 'other'
  )),
  amount numeric(18,2) NOT NULL CHECK (amount > 0),
  reference_type text NOT NULL,
  reference_id uuid NOT NULL,
  reference_line_id uuid NOT NULL,
  notes text,
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (reference_type, reference_line_id)
);

CREATE INDEX IF NOT EXISTS gold_partner_money_movements_statement_idx
  ON public.gold_partner_money_movements (branch_id, partner_id, currency_code, effective_date, created_at);

CREATE OR REPLACE VIEW public.gold_partner_weight_balances
WITH (security_invoker = true)
AS
SELECT
  branch_id,
  partner_id,
  karat_id,
  sum(CASE WHEN entry_side = 'debit' THEN net_gold_weight ELSE -net_gold_weight END) AS balance_grams,
  sum(CASE WHEN entry_side = 'debit' THEN net_gold_weight ELSE 0 END) AS debit_net_weight,
  sum(CASE WHEN entry_side = 'credit' THEN net_gold_weight ELSE 0 END) AS credit_net_weight,
  count(*)::bigint AS movement_count
FROM public.gold_partner_weight_movements
GROUP BY branch_id, partner_id, karat_id;

CREATE OR REPLACE VIEW public.gold_partner_money_balances
WITH (security_invoker = true)
AS
SELECT
  branch_id,
  partner_id,
  currency_code,
  sum(CASE WHEN entry_side = 'debit' THEN amount ELSE -amount END) AS balance_amount,
  sum(CASE WHEN entry_side = 'debit' THEN amount ELSE 0 END) AS debit_amount,
  sum(CASE WHEN entry_side = 'credit' THEN amount ELSE 0 END) AS credit_amount,
  count(*)::bigint AS movement_count
FROM public.gold_partner_money_movements
GROUP BY branch_id, partner_id, currency_code;

DROP TRIGGER IF EXISTS trg_gold_partners_updated ON public.gold_partners;
CREATE TRIGGER trg_gold_partners_updated
  BEFORE UPDATE ON public.gold_partners
  FOR EACH ROW EXECUTE FUNCTION public.gold_set_updated_at();

DROP TRIGGER IF EXISTS trg_gold_partners_audit ON public.gold_partners;
CREATE TRIGGER trg_gold_partners_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_partners
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_partner_adjustments_updated ON public.gold_partner_ledger_adjustments;
CREATE TRIGGER trg_gold_partner_adjustments_updated
  BEFORE UPDATE ON public.gold_partner_ledger_adjustments
  FOR EACH ROW EXECUTE FUNCTION public.gold_set_updated_at();
DROP TRIGGER IF EXISTS trg_gold_partner_adjustments_audit ON public.gold_partner_ledger_adjustments;
CREATE TRIGGER trg_gold_partner_adjustments_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_partner_ledger_adjustments
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_partner_weight_adjustment_lines_audit ON public.gold_partner_weight_adjustment_lines;
CREATE TRIGGER trg_gold_partner_weight_adjustment_lines_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_partner_weight_adjustment_lines
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_partner_money_adjustment_lines_audit ON public.gold_partner_money_adjustment_lines;
CREATE TRIGGER trg_gold_partner_money_adjustment_lines_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_partner_money_adjustment_lines
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_partner_weight_movements_audit ON public.gold_partner_weight_movements;
CREATE TRIGGER trg_gold_partner_weight_movements_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_partner_weight_movements
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_partner_money_movements_audit ON public.gold_partner_money_movements;
CREATE TRIGGER trg_gold_partner_money_movements_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_partner_money_movements
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();

ALTER TABLE public.gold_partners ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_partner_ledger_adjustments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_partner_weight_adjustment_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_partner_money_adjustment_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_partner_weight_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_partner_money_movements ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS gold_partners_read ON public.gold_partners;
CREATE POLICY gold_partners_read ON public.gold_partners
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_partners_insert ON public.gold_partners;
CREATE POLICY gold_partners_insert ON public.gold_partners
  FOR INSERT TO authenticated
  WITH CHECK (public.gold_has_role(ARRAY['owner', 'manager', 'accountant']::text[], branch_id));
DROP POLICY IF EXISTS gold_partners_update ON public.gold_partners;
CREATE POLICY gold_partners_update ON public.gold_partners
  FOR UPDATE TO authenticated
  USING (public.gold_has_role(ARRAY['owner', 'manager', 'accountant']::text[], branch_id))
  WITH CHECK (public.gold_has_role(ARRAY['owner', 'manager', 'accountant']::text[], branch_id));

DROP POLICY IF EXISTS gold_partner_adjustments_read ON public.gold_partner_ledger_adjustments;
CREATE POLICY gold_partner_adjustments_read ON public.gold_partner_ledger_adjustments
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_partner_weight_adjustment_lines_read ON public.gold_partner_weight_adjustment_lines;
CREATE POLICY gold_partner_weight_adjustment_lines_read ON public.gold_partner_weight_adjustment_lines
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_partner_money_adjustment_lines_read ON public.gold_partner_money_adjustment_lines;
CREATE POLICY gold_partner_money_adjustment_lines_read ON public.gold_partner_money_adjustment_lines
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_partner_weight_movements_read ON public.gold_partner_weight_movements;
CREATE POLICY gold_partner_weight_movements_read ON public.gold_partner_weight_movements
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_partner_money_movements_read ON public.gold_partner_money_movements;
CREATE POLICY gold_partner_money_movements_read ON public.gold_partner_money_movements
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));

REVOKE ALL ON public.gold_partners FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.gold_partners TO authenticated;

REVOKE ALL ON public.gold_partner_ledger_adjustments FROM anon, authenticated;
REVOKE ALL ON public.gold_partner_weight_adjustment_lines FROM anon, authenticated;
REVOKE ALL ON public.gold_partner_money_adjustment_lines FROM anon, authenticated;
REVOKE ALL ON public.gold_partner_weight_movements FROM anon, authenticated;
REVOKE ALL ON public.gold_partner_money_movements FROM anon, authenticated;
REVOKE ALL ON public.gold_partner_weight_balances FROM anon, authenticated;
REVOKE ALL ON public.gold_partner_money_balances FROM anon, authenticated;
GRANT SELECT ON public.gold_partner_ledger_adjustments TO authenticated;
GRANT SELECT ON public.gold_partner_weight_adjustment_lines TO authenticated;
GRANT SELECT ON public.gold_partner_money_adjustment_lines TO authenticated;
GRANT SELECT ON public.gold_partner_weight_movements TO authenticated;
GRANT SELECT ON public.gold_partner_money_movements TO authenticated;
GRANT SELECT ON public.gold_partner_weight_balances TO authenticated;
GRANT SELECT ON public.gold_partner_money_balances TO authenticated;

GRANT ALL ON public.gold_partners TO service_role;
GRANT ALL ON public.gold_partner_ledger_adjustments TO service_role;
GRANT ALL ON public.gold_partner_weight_adjustment_lines TO service_role;
GRANT ALL ON public.gold_partner_money_adjustment_lines TO service_role;
GRANT ALL ON public.gold_partner_weight_movements TO service_role;
GRANT ALL ON public.gold_partner_money_movements TO service_role;
GRANT ALL ON SEQUENCE public.gold_partner_adjustment_number_seq TO service_role;

CREATE OR REPLACE FUNCTION public.gold_create_partner_ledger_adjustment(
  _branch_id uuid,
  _partner_id uuid,
  _adjustment_type text,
  _effective_date date,
  _reason text,
  _weight_lines jsonb,
  _money_lines jsonb,
  _notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _adjustment_id uuid;
  _adjustment_number text;
  _branch_code text;
  _entry jsonb;
  _line_number integer := 0;
  _karat_id uuid;
  _side text;
  _gross numeric;
  _stone numeric;
  _currency text;
  _amount numeric;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'accountant']::text[], _branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إعداد كشف افتتاحي أو تسوية لهذا الفرع.' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.branches WHERE id = _branch_id AND is_active = true) THEN
    RAISE EXCEPTION 'الفرع غير موجود أو غير نشط.' USING ERRCODE = '23503';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.gold_partners
    WHERE id = _partner_id AND branch_id = _branch_id AND is_active = true
  ) THEN
    RAISE EXCEPTION 'الطرف غير موجود أو غير نشط في الفرع المحدد.' USING ERRCODE = '23503';
  END IF;
  IF _adjustment_type IS NULL OR _adjustment_type NOT IN ('opening_balance', 'adjustment') THEN
    RAISE EXCEPTION 'نوع الحركة الافتتاحية أو التسوية غير صحيح.' USING ERRCODE = '22023';
  END IF;
  IF _effective_date IS NULL OR NULLIF(btrim(_reason), '') IS NULL
     OR char_length(btrim(_reason)) < 3 OR char_length(btrim(_reason)) > 500 THEN
    RAISE EXCEPTION 'التاريخ وسبب الحركة مطلوبان.' USING ERRCODE = '22023';
  END IF;
  IF _weight_lines IS NULL OR jsonb_typeof(_weight_lines) IS DISTINCT FROM 'array'
     OR _money_lines IS NULL OR jsonb_typeof(_money_lines) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'تفاصيل ميزان الذهب أو الرصيد المالي غير صحيحة.' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(_weight_lines) + jsonb_array_length(_money_lines) = 0 THEN
    RAISE EXCEPTION 'أضف رصيداً وزنيّاً أو مالياً واحداً على الأقل.' USING ERRCODE = '22023';
  END IF;

  SELECT code INTO _branch_code FROM public.branches WHERE id = _branch_id;
  _adjustment_number := 'GPL-' || upper(_branch_code) || '-' ||
    to_char(_effective_date, 'YYYYMMDD') || '-' ||
    lpad(nextval('public.gold_partner_adjustment_number_seq')::text, 6, '0');

  INSERT INTO public.gold_partner_ledger_adjustments (
    adjustment_number, branch_id, partner_id, adjustment_type,
    effective_date, reason, notes, created_by
  )
  VALUES (
    _adjustment_number, _branch_id, _partner_id, _adjustment_type,
    _effective_date, btrim(_reason), NULLIF(btrim(_notes), ''), auth.uid()
  )
  RETURNING id INTO _adjustment_id;

  FOR _entry IN SELECT value FROM jsonb_array_elements(_weight_lines) AS x(value)
  LOOP
    _line_number := _line_number + 1;
    _karat_id := NULLIF(_entry ->> 'karat_id', '')::uuid;
    _side := COALESCE(_entry ->> 'entry_side', '');
    _gross := NULLIF(_entry ->> 'gross_weight', '')::numeric;
    _stone := COALESCE(NULLIF(_entry ->> 'stone_weight', '')::numeric, 0);
    IF _karat_id IS NULL OR _side IS NULL OR _side NOT IN ('debit', 'credit')
       OR _gross IS NULL OR _gross <= 0 OR _gross <> round(_gross, 3)
       OR _stone < 0 OR _stone <> round(_stone, 3) OR _stone >= _gross THEN
      RAISE EXCEPTION 'أحد بنود ميزان الذهب يحتوي على عيار أو اتجاه أو وزن غير صحيح.' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.gold_karats WHERE id = _karat_id AND is_active = true) THEN
      RAISE EXCEPTION 'عيار أحد بنود ميزان الذهب غير موجود أو غير نشط.' USING ERRCODE = '23503';
    END IF;
    INSERT INTO public.gold_partner_weight_adjustment_lines (
      branch_id, adjustment_id, line_number, karat_id, entry_side,
      gross_weight, stone_weight, notes
    )
    VALUES (
      _branch_id, _adjustment_id, _line_number, _karat_id, _side,
      _gross, _stone, NULLIF(btrim(_entry ->> 'notes'), '')
    );
  END LOOP;

  _line_number := 0;
  FOR _entry IN SELECT value FROM jsonb_array_elements(_money_lines) AS x(value)
  LOOP
    _line_number := _line_number + 1;
    _currency := upper(btrim(COALESCE(_entry ->> 'currency_code', '')));
    _side := COALESCE(_entry ->> 'entry_side', '');
    _amount := NULLIF(_entry ->> 'amount', '')::numeric;
    IF _currency !~ '^[A-Z][A-Z][A-Z]$' OR _side IS NULL OR _side NOT IN ('debit', 'credit')
       OR _amount IS NULL OR _amount <= 0 OR _amount <> round(_amount, 2) THEN
      RAISE EXCEPTION 'أحد بنود الرصيد المالي يحتوي على عملة أو اتجاه أو مبلغ غير صحيح.' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.gold_partner_money_adjustment_lines (
      branch_id, adjustment_id, line_number, currency_code, entry_side,
      amount, notes
    )
    VALUES (
      _branch_id, _adjustment_id, _line_number, _currency, _side,
      _amount, NULLIF(btrim(_entry ->> 'notes'), '')
    );
  END LOOP;

  RETURN _adjustment_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_confirm_partner_ledger_adjustment(_adjustment_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _adjustment public.gold_partner_ledger_adjustments%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _adjustment
  FROM public.gold_partner_ledger_adjustments
  WHERE id = _adjustment_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'مستند تسوية حساب الطرف غير موجود.' USING ERRCODE = 'P0002';
  END IF;
  IF _adjustment.status <> 'draft' THEN
    RAISE EXCEPTION 'يمكن اعتماد مسودة تسوية فقط.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'accountant']::text[], _adjustment.branch_id) THEN
    RAISE EXCEPTION 'اعتماد كشف الطرف يتطلب صلاحية مالك أو مدير أو محاسب.' USING ERRCODE = '42501';
  END IF;
  IF _adjustment.created_by = auth.uid()
     AND NOT public.gold_has_role(ARRAY['owner']::text[], _adjustment.branch_id) THEN
    RAISE EXCEPTION 'يجب أن يعتمد مستخدم آخر مسودة التسوية التي أنشأتها.' USING ERRCODE = '42501';
  END IF;
  PERFORM 1
  FROM public.gold_partners
  WHERE id = _adjustment.partner_id
    AND branch_id = _adjustment.branch_id
    AND is_active = true
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'الطرف لم يعد نشطاً في هذا الفرع.' USING ERRCODE = '22023';
  END IF;
  IF _adjustment.adjustment_type = 'opening_balance'
     AND EXISTS (
       SELECT 1 FROM public.gold_partner_ledger_adjustments a
       WHERE a.partner_id = _adjustment.partner_id
         AND a.adjustment_type = 'opening_balance'
         AND a.status = 'confirmed'
         AND a.id <> _adjustment.id
     ) THEN
    RAISE EXCEPTION 'تم تسجيل رصيد افتتاحي لهذا الطرف مسبقاً.' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.gold_partner_weight_adjustment_lines WHERE adjustment_id = _adjustment.id
  ) AND NOT EXISTS (
    SELECT 1 FROM public.gold_partner_money_adjustment_lines WHERE adjustment_id = _adjustment.id
  ) THEN
    RAISE EXCEPTION 'مستند التسوية لا يحتوي على أي بنود.' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.gold_partner_weight_movements (
    branch_id, partner_id, karat_id, effective_date, entry_side,
    movement_type, gross_weight, stone_weight, reference_type,
    reference_id, reference_line_id, notes, created_by
  )
  SELECT
    l.branch_id, _adjustment.partner_id, l.karat_id, _adjustment.effective_date,
    l.entry_side, _adjustment.adjustment_type, l.gross_weight, l.stone_weight,
    'partner_ledger_adjustment', _adjustment.id, l.id,
    COALESCE(l.notes, _adjustment.reason), auth.uid()
  FROM public.gold_partner_weight_adjustment_lines l
  WHERE l.adjustment_id = _adjustment.id;

  INSERT INTO public.gold_partner_money_movements (
    branch_id, partner_id, effective_date, currency_code, entry_side,
    movement_type, amount, reference_type, reference_id,
    reference_line_id, notes, created_by
  )
  SELECT
    l.branch_id, _adjustment.partner_id, _adjustment.effective_date,
    l.currency_code, l.entry_side, _adjustment.adjustment_type,
    l.amount, 'partner_ledger_adjustment', _adjustment.id, l.id,
    COALESCE(l.notes, _adjustment.reason), auth.uid()
  FROM public.gold_partner_money_adjustment_lines l
  WHERE l.adjustment_id = _adjustment.id;

  UPDATE public.gold_partner_ledger_adjustments
  SET status = 'confirmed', confirmed_by = auth.uid(), confirmed_at = now()
  WHERE id = _adjustment.id;

  RETURN _adjustment.id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_cancel_partner_ledger_adjustment(_adjustment_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _adjustment public.gold_partner_ledger_adjustments%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _adjustment
  FROM public.gold_partner_ledger_adjustments
  WHERE id = _adjustment_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'مستند تسوية حساب الطرف غير موجود.' USING ERRCODE = 'P0002';
  END IF;
  IF _adjustment.status <> 'draft' THEN
    RAISE EXCEPTION 'يمكن إلغاء مسودة تسوية فقط.' USING ERRCODE = '22023';
  END IF;
  IF _adjustment.created_by <> auth.uid()
     AND NOT public.gold_has_role(ARRAY['owner', 'manager', 'accountant']::text[], _adjustment.branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إلغاء مسودة التسوية.' USING ERRCODE = '42501';
  END IF;

  UPDATE public.gold_partner_ledger_adjustments
  SET status = 'cancelled', cancelled_by = auth.uid(), cancelled_at = now()
  WHERE id = _adjustment.id;

  RETURN _adjustment.id;
END;
$function$;

REVOKE ALL ON FUNCTION public.gold_create_partner_ledger_adjustment(uuid, uuid, text, date, text, jsonb, jsonb, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_confirm_partner_ledger_adjustment(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_cancel_partner_ledger_adjustment(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.gold_create_partner_ledger_adjustment(uuid, uuid, text, date, text, jsonb, jsonb, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_confirm_partner_ledger_adjustment(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_cancel_partner_ledger_adjustment(uuid) TO authenticated, service_role;

COMMENT ON TABLE public.gold_partners IS 'Branch-scoped suppliers and workshops for Falcon Gold.';
COMMENT ON TABLE public.gold_partner_weight_movements IS 'Append-only partner gold custody ledger. Debit means partner owes gold to the business; credit means the business owes gold to the partner.';
COMMENT ON TABLE public.gold_partner_money_movements IS 'Append-only partner monetary ledger. Debit means partner owes money to the business; credit means the business owes money to the partner.';
COMMENT ON VIEW public.gold_partner_weight_balances IS 'Per-partner, per-karat net gold balance in grams. Positive means partner owes gold; negative means the business owes gold.';
COMMENT ON VIEW public.gold_partner_money_balances IS 'Per-partner, per-currency net monetary balance. Positive means partner owes money; negative means the business owes money.';
