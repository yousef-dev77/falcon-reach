-- Falcon Gold scrap/used-gold purchases with seller identity and item creation.
-- Purchase confirmation creates inventory items, stock-in movements and cash-out
-- subledger entries atomically. Identity details are separately permissioned.

CREATE SEQUENCE IF NOT EXISTS public.gold_scrap_purchase_number_seq;
CREATE SEQUENCE IF NOT EXISTS public.gold_scrap_item_number_seq;

CREATE TABLE IF NOT EXISTS public.gold_scrap_purchases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  purchase_number text NOT NULL UNIQUE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  location_id uuid NOT NULL REFERENCES public.gold_locations(id) ON DELETE RESTRICT,
  seller_name text NOT NULL,
  purchase_date date NOT NULL DEFAULT CURRENT_DATE,
  currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  status text NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft', 'confirmed', 'cancelled')),
  subtotal numeric(18,2) NOT NULL DEFAULT 0 CHECK (subtotal >= 0),
  deduction_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (deduction_amount >= 0),
  total_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
  paid_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (paid_amount >= 0),
  notes text,
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  confirmed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  confirmed_at timestamptz,
  cancelled_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  cancelled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (paid_amount <= total_amount)
);

CREATE INDEX IF NOT EXISTS gold_scrap_purchases_branch_date_idx
  ON public.gold_scrap_purchases (branch_id, purchase_date DESC);
CREATE INDEX IF NOT EXISTS gold_scrap_purchases_status_idx
  ON public.gold_scrap_purchases (branch_id, status);

CREATE TABLE IF NOT EXISTS public.gold_scrap_seller_identity (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  purchase_id uuid NOT NULL UNIQUE REFERENCES public.gold_scrap_purchases(id) ON DELETE RESTRICT,
  id_type text NOT NULL CHECK (id_type IN ('national_id', 'passport', 'residence_id', 'other')),
  id_number text NOT NULL CHECK (char_length(btrim(id_number)) BETWEEN 4 AND 80),
  seller_phone text,
  seller_address text,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.gold_scrap_purchase_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  purchase_id uuid NOT NULL REFERENCES public.gold_scrap_purchases(id) ON DELETE RESTRICT,
  line_number integer NOT NULL CHECK (line_number > 0),
  item_id uuid UNIQUE REFERENCES public.gold_items(id) ON DELETE RESTRICT,
  item_name_snapshot text NOT NULL,
  karat_id uuid NOT NULL REFERENCES public.gold_karats(id) ON DELETE RESTRICT,
  karat_value smallint NOT NULL CHECK (karat_value BETWEEN 1 AND 24),
  gross_weight numeric(18,3) NOT NULL CHECK (gross_weight > 0),
  stone_weight numeric(18,3) NOT NULL DEFAULT 0 CHECK (stone_weight >= 0 AND stone_weight <= gross_weight),
  net_gold_weight numeric(18,3) GENERATED ALWAYS AS (gross_weight - stone_weight) STORED,
  currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  price_branch_id uuid REFERENCES public.branches(id) ON DELETE RESTRICT,
  price_effective_at timestamptz NOT NULL,
  buy_price_per_gram numeric(18,4) NOT NULL CHECK (buy_price_per_gram > 0),
  gold_amount numeric(18,2) NOT NULL CHECK (gold_amount > 0),
  deduction_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (deduction_amount >= 0),
  line_total numeric(18,2) NOT NULL CHECK (line_total > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (purchase_id, line_number),
  CHECK (deduction_amount < gold_amount)
);

CREATE INDEX IF NOT EXISTS gold_scrap_purchase_lines_purchase_idx
  ON public.gold_scrap_purchase_lines (purchase_id);

CREATE TABLE IF NOT EXISTS public.gold_scrap_purchase_payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  purchase_id uuid NOT NULL REFERENCES public.gold_scrap_purchases(id) ON DELETE RESTRICT,
  payment_method text NOT NULL CHECK (payment_method IN ('cash', 'bank_transfer', 'card', 'other')),
  cash_box_id uuid REFERENCES public.cash_boxes(id) ON DELETE RESTRICT,
  bank_account_id uuid REFERENCES public.bank_accounts(id) ON DELETE RESTRICT,
  amount numeric(18,2) NOT NULL CHECK (amount > 0),
  currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  reference_number text,
  notes text,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'confirmed', 'cancelled')),
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (
    (payment_method = 'cash' AND cash_box_id IS NOT NULL AND bank_account_id IS NULL)
    OR (payment_method IN ('bank_transfer', 'card') AND bank_account_id IS NOT NULL AND cash_box_id IS NULL)
    OR (payment_method = 'other' AND cash_box_id IS NULL AND bank_account_id IS NULL)
  )
);

CREATE INDEX IF NOT EXISTS gold_scrap_purchase_payments_purchase_idx
  ON public.gold_scrap_purchase_payments (purchase_id, status);

CREATE OR REPLACE FUNCTION public.gold_create_scrap_purchase(
  _branch_id uuid,
  _location_id uuid,
  _seller_name text,
  _seller_phone text,
  _seller_address text,
  _id_type text,
  _id_number text,
  _purchase_date date,
  _currency_code text,
  _lines jsonb,
  _payments jsonb,
  _notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _purchase_id uuid;
  _purchase_number text;
  _branch_code text;
  _currency text;
  _entry jsonb;
  _payment jsonb;
  _karat public.gold_karats%ROWTYPE;
  _karat_id uuid;
  _item_name text;
  _gross numeric;
  _stone numeric;
  _deduction numeric;
  _price numeric(18,4);
  _price_branch_id uuid;
  _price_effective_at timestamptz;
  _gold_amount numeric(18,2);
  _line_total numeric(18,2);
  _subtotal numeric(18,2) := 0;
  _deduction_total numeric(18,2) := 0;
  _total numeric(18,2) := 0;
  _paid numeric(18,2) := 0;
  _line_no integer := 0;
  _method text;
  _cash_box_id uuid;
  _bank_account_id uuid;
  _amount numeric;
  _reference text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'inventory', 'accountant']::text[], _branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إنشاء عملية شراء ذهب كسر لهذا الفرع.' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.branches WHERE id = _branch_id AND is_active = true) THEN
    RAISE EXCEPTION 'الفرع غير موجود أو غير نشط.' USING ERRCODE = '23503';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.gold_locations
    WHERE id = _location_id AND branch_id = _branch_id AND is_active = true
  ) THEN
    RAISE EXCEPTION 'اختر خزنة أو موقع تخزين نشطاً تابعاً للفرع.' USING ERRCODE = '23503';
  END IF;
  IF NULLIF(btrim(_seller_name), '') IS NULL OR char_length(btrim(_seller_name)) > 180 THEN
    RAISE EXCEPTION 'اسم البائع مطلوب وبحد أقصى 180 حرفاً.' USING ERRCODE = '22023';
  END IF;
  IF _id_type IS NULL OR _id_type NOT IN ('national_id', 'passport', 'residence_id', 'other')
     OR NULLIF(btrim(_id_number), '') IS NULL
     OR char_length(btrim(_id_number)) < 4
     OR char_length(btrim(_id_number)) > 80 THEN
    RAISE EXCEPTION 'نوع هوية البائع ورقمها مطلوبان ويجب أن يكون رقم الهوية بين 4 و80 حرفاً.' USING ERRCODE = '22023';
  END IF;
  IF _purchase_date IS NULL THEN
    RAISE EXCEPTION 'تاريخ الشراء مطلوب.' USING ERRCODE = '22023';
  END IF;
  _currency := upper(btrim(_currency_code));
  IF _currency IS NULL OR char_length(_currency) <> 3 OR _currency !~ '^[A-Z][A-Z][A-Z]$' THEN
    RAISE EXCEPTION 'رمز العملة غير صحيح.' USING ERRCODE = '22023';
  END IF;
  IF _lines IS NULL OR jsonb_typeof(_lines) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'بنود شراء الذهب غير صحيحة.' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(_lines) = 0 THEN
    RAISE EXCEPTION 'أضف بنداً واحداً على الأقل لعملية الشراء.' USING ERRCODE = '22023';
  END IF;
  IF _payments IS NULL OR jsonb_typeof(_payments) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'بيانات دفعات الشراء غير صحيحة.' USING ERRCODE = '22023';
  END IF;

  SELECT code INTO _branch_code FROM public.branches WHERE id = _branch_id;
  _purchase_number := 'GSP-' || upper(_branch_code) || '-' ||
    to_char(_purchase_date, 'YYYYMMDD') || '-' ||
    lpad(nextval('public.gold_scrap_purchase_number_seq')::text, 6, '0');

  INSERT INTO public.gold_scrap_purchases (
    purchase_number, branch_id, location_id, seller_name,
    purchase_date, currency_code, notes, created_by
  )
  VALUES (
    _purchase_number, _branch_id, _location_id, btrim(_seller_name),
    _purchase_date, _currency, NULLIF(btrim(_notes), ''), auth.uid()
  )
  RETURNING id INTO _purchase_id;

  INSERT INTO public.gold_scrap_seller_identity (
    branch_id, purchase_id, id_type, id_number, seller_phone, seller_address, created_by
  )
  VALUES (
    _branch_id, _purchase_id, _id_type, btrim(_id_number),
    NULLIF(btrim(_seller_phone), ''), NULLIF(btrim(_seller_address), ''), auth.uid()
  );

  FOR _entry IN SELECT value FROM jsonb_array_elements(_lines) AS x(value)
  LOOP
    _line_no := _line_no + 1;
    _karat_id := NULLIF(_entry ->> 'karat_id', '')::uuid;
    _gross := NULLIF(_entry ->> 'gross_weight', '')::numeric;
    _stone := COALESCE(NULLIF(_entry ->> 'stone_weight', '')::numeric, 0);
    _deduction := COALESCE(NULLIF(_entry ->> 'deduction_amount', '')::numeric, 0);
    _item_name := COALESCE(NULLIF(btrim(_entry ->> 'item_name'), ''), 'ذهب كسر');

    IF _karat_id IS NULL OR _gross IS NULL THEN
      RAISE EXCEPTION 'العيار والوزن الإجمالي مطلوبان لكل بند.' USING ERRCODE = '22023';
    END IF;
    IF _gross <= 0 OR _gross <> round(_gross, 3)
       OR _stone < 0 OR _stone <> round(_stone, 3)
       OR _stone > _gross OR (_gross - _stone) <= 0 THEN
      RAISE EXCEPTION 'أوزان بند الشراء غير صحيحة؛ تحقق من الوزن الإجمالي والأحجار.' USING ERRCODE = '22023';
    END IF;
    IF _deduction < 0 OR _deduction <> round(_deduction, 2) THEN
      RAISE EXCEPTION 'قيمة الخصم أو التنزيل غير صحيحة.' USING ERRCODE = '22023';
    END IF;
    IF char_length(_item_name) > 180 THEN
      RAISE EXCEPTION 'اسم بند الذهب يتجاوز 180 حرفاً.' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO _karat
    FROM public.gold_karats
    WHERE id = _karat_id AND is_active = true;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'عيار إحدى قطع الشراء غير موجود أو غير نشط.' USING ERRCODE = '23503';
    END IF;

    SELECT p.buy_price_per_gram, p.branch_id, p.effective_at
    INTO _price, _price_branch_id, _price_effective_at
    FROM public.gold_price_history p
    WHERE p.karat_id = _karat_id
      AND p.currency_code = _currency
      AND (p.branch_id = _branch_id OR p.branch_id IS NULL)
    ORDER BY (p.branch_id = _branch_id) DESC NULLS LAST, p.effective_at DESC, p.created_at DESC
    LIMIT 1;
    IF _price IS NULL OR _price <= 0 THEN
      RAISE EXCEPTION 'لا يوجد سعر شراء معتمد للعيار % بعملة % لهذا الفرع.', _karat.name, _currency USING ERRCODE = '22023';
    END IF;

    _gold_amount := round((_gross - _stone) * _price, 2);
    IF _deduction >= _gold_amount THEN
      RAISE EXCEPTION 'التنزيل يجب أن يكون أقل من قيمة الذهب للبند %.', _line_no USING ERRCODE = '22023';
    END IF;
    _line_total := _gold_amount - _deduction;

    INSERT INTO public.gold_scrap_purchase_lines (
      branch_id, purchase_id, line_number, item_name_snapshot, karat_id,
      karat_value, gross_weight, stone_weight, currency_code,
      price_branch_id, price_effective_at, buy_price_per_gram,
      gold_amount, deduction_amount, line_total
    )
    VALUES (
      _branch_id, _purchase_id, _line_no, _item_name, _karat_id,
      _karat.karat_value, _gross, _stone, _currency,
      _price_branch_id, _price_effective_at, _price,
      _gold_amount, _deduction, _line_total
    );

    _subtotal := _subtotal + _gold_amount;
    _deduction_total := _deduction_total + _deduction;
    _total := _total + _line_total;
  END LOOP;

  FOR _payment IN SELECT value FROM jsonb_array_elements(_payments) AS x(value)
  LOOP
    _method := COALESCE(_payment ->> 'payment_method', '');
    _cash_box_id := NULLIF(_payment ->> 'cash_box_id', '')::uuid;
    _bank_account_id := NULLIF(_payment ->> 'bank_account_id', '')::uuid;
    _amount := NULLIF(_payment ->> 'amount', '')::numeric;
    _reference := NULLIF(btrim(_payment ->> 'reference_number'), '');

    IF _amount IS NULL OR _amount <= 0 OR _amount <> round(_amount, 2) THEN
      RAISE EXCEPTION 'مبلغ إحدى دفعات الشراء غير صحيح.' USING ERRCODE = '22023';
    END IF;
    IF _method = 'cash' THEN
      IF _cash_box_id IS NULL OR _bank_account_id IS NOT NULL OR NOT EXISTS (
        SELECT 1 FROM public.cash_boxes
        WHERE id = _cash_box_id AND branch_id = _branch_id AND is_active = true
      ) THEN
        RAISE EXCEPTION 'اختر صندوقاً نقدياً نشطاً تابعاً للفرع.' USING ERRCODE = '22023';
      END IF;
    ELSIF _method IN ('bank_transfer', 'card') THEN
      IF _bank_account_id IS NULL OR _cash_box_id IS NOT NULL OR NOT EXISTS (
        SELECT 1
        FROM public.bank_accounts ba
        LEFT JOIN public.currencies c ON c.id = ba.currency_id
        WHERE ba.id = _bank_account_id
          AND ba.branch_id = _branch_id
          AND ba.is_active = true
          AND (ba.currency_id IS NULL OR c.code = _currency)
      ) THEN
        RAISE EXCEPTION 'اختر حساباً بنكياً نشطاً تابعاً للفرع وبعملة الشراء.' USING ERRCODE = '22023';
      END IF;
    ELSIF _method = 'other' THEN
      IF _cash_box_id IS NOT NULL OR _bank_account_id IS NOT NULL OR _reference IS NULL THEN
        RAISE EXCEPTION 'طريقة الدفع الأخرى تتطلب مرجعاً.' USING ERRCODE = '22023';
      END IF;
    ELSE
      RAISE EXCEPTION 'طريقة الدفع غير مدعومة.' USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.gold_scrap_purchase_payments (
      branch_id, purchase_id, payment_method, cash_box_id, bank_account_id,
      amount, currency_code, reference_number, notes, created_by
    )
    VALUES (
      _branch_id, _purchase_id, _method, _cash_box_id, _bank_account_id,
      _amount, _currency, _reference,
      NULLIF(btrim(_payment ->> 'notes'), ''), auth.uid()
    );
    _paid := _paid + _amount;
  END LOOP;

  IF _paid <> _total THEN
    RAISE EXCEPTION 'يجب تسوية قيمة شراء الذهب بالكامل قبل اعتماد المسودة. إجمالي الشراء: %, المدفوع: %.', _total, _paid USING ERRCODE = '22023';
  END IF;

  UPDATE public.gold_scrap_purchases
  SET subtotal = _subtotal,
      deduction_amount = _deduction_total,
      total_amount = _total,
      paid_amount = _paid
  WHERE id = _purchase_id;

  RETURN _purchase_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_confirm_scrap_purchase(_purchase_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _purchase public.gold_scrap_purchases%ROWTYPE;
  _line public.gold_scrap_purchase_lines%ROWTYPE;
  _branch_code text;
  _item_id uuid;
  _item_code text;
  _line_count integer;
  _paid numeric(18,2);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _purchase
  FROM public.gold_scrap_purchases
  WHERE id = _purchase_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'مستند شراء الذهب غير موجود.' USING ERRCODE = 'P0002';
  END IF;
  IF _purchase.status <> 'draft' THEN
    RAISE EXCEPTION 'يمكن اعتماد مسودة شراء فقط.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'accountant']::text[], _purchase.branch_id) THEN
    RAISE EXCEPTION 'اعتماد شراء الذهب يتطلب صلاحية مالك أو مدير أو محاسب.' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.gold_locations
    WHERE id = _purchase.location_id AND branch_id = _purchase.branch_id AND is_active = true
  ) THEN
    RAISE EXCEPTION 'موقع التخزين المحدد لم يعد نشطاً.' USING ERRCODE = '22023';
  END IF;

  SELECT count(*), COALESCE(sum(amount), 0)
  INTO _line_count, _paid
  FROM public.gold_scrap_purchase_payments
  WHERE purchase_id = _purchase.id AND status = 'draft';
  IF _line_count = 0 OR _paid <> _purchase.total_amount OR _purchase.paid_amount <> _purchase.total_amount THEN
    RAISE EXCEPTION 'دفعات الشراء لا تطابق إجمالي المستند.' USING ERRCODE = '22023';
  END IF;

  SELECT code INTO _branch_code FROM public.branches WHERE id = _purchase.branch_id;

  IF NOT EXISTS (SELECT 1 FROM public.gold_scrap_purchase_lines WHERE purchase_id = _purchase.id) THEN
    RAISE EXCEPTION 'مستند الشراء لا يحتوي على بنود.' USING ERRCODE = '22023';
  END IF;

  FOR _line IN
    SELECT * FROM public.gold_scrap_purchase_lines
    WHERE purchase_id = _purchase.id
    ORDER BY line_number
  LOOP
    _item_code := 'SCR-' || upper(_branch_code) || '-' ||
      to_char(_purchase.purchase_date, 'YYYYMMDD') || '-' ||
      lpad(nextval('public.gold_scrap_item_number_seq')::text, 6, '0');

    INSERT INTO public.gold_items (
      branch_id, location_id, item_code, name, item_type, item_condition,
      karat_id, gross_weight, stone_weight, labor_mode, labor_value,
      purchase_cost, currency_code, status, description, notes,
      created_by, updated_by
    )
    VALUES (
      _purchase.branch_id, _purchase.location_id, _item_code,
      _line.item_name_snapshot, 'scrap', 'scrap',
      _line.karat_id, _line.gross_weight, _line.stone_weight,
      'per_gram', 0, _line.line_total, _purchase.currency_code, 'available',
      'ذهب كسر مشتَرى بموجب مستند ' || _purchase.purchase_number,
      'مستند شراء ' || _purchase.purchase_number,
      auth.uid(), auth.uid()
    )
    RETURNING id INTO _item_id;

    UPDATE public.gold_scrap_purchase_lines
    SET item_id = _item_id
    WHERE id = _line.id;

    INSERT INTO public.gold_stock_movements (
      branch_id, location_id, item_id, item_code_snapshot, item_name_snapshot,
      karat_id, movement_type, direction, gross_weight, stone_weight,
      reference_type, reference_id, notes, created_by
    )
    VALUES (
      _purchase.branch_id, _purchase.location_id, _item_id, _item_code,
      _line.item_name_snapshot, _line.karat_id, 'scrap_purchase', 'in',
      _line.gross_weight, _line.stone_weight,
      'gold_scrap_purchase', _purchase.id,
      'إدخال ذهب كسر بموجب مستند ' || _purchase.purchase_number, auth.uid()
    );
  END LOOP;

  INSERT INTO public.gold_cash_movements (
    branch_id, payment_method, cash_box_id, bank_account_id, direction,
    amount, currency_code, reference_type, reference_id, notes, created_by
  )
  SELECT
    p.branch_id, p.payment_method, p.cash_box_id, p.bank_account_id, 'out',
    p.amount, p.currency_code, 'gold_scrap_purchase_payment', p.id,
    'صرف قيمة شراء الذهب ' || _purchase.purchase_number, auth.uid()
  FROM public.gold_scrap_purchase_payments p
  WHERE p.purchase_id = _purchase.id AND p.status = 'draft';

  UPDATE public.gold_scrap_purchase_payments
  SET status = 'confirmed'
  WHERE purchase_id = _purchase.id AND status = 'draft';

  UPDATE public.gold_scrap_purchases
  SET status = 'confirmed', confirmed_by = auth.uid(), confirmed_at = now()
  WHERE id = _purchase.id;

  RETURN _purchase.id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_cancel_scrap_purchase(_purchase_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _purchase public.gold_scrap_purchases%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _purchase
  FROM public.gold_scrap_purchases
  WHERE id = _purchase_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'مستند شراء الذهب غير موجود.' USING ERRCODE = 'P0002';
  END IF;
  IF _purchase.status <> 'draft' THEN
    RAISE EXCEPTION 'يمكن إلغاء مسودة شراء فقط.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'inventory', 'accountant']::text[], _purchase.branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إلغاء مستند الشراء.' USING ERRCODE = '42501';
  END IF;

  UPDATE public.gold_scrap_purchase_payments
  SET status = 'cancelled'
  WHERE purchase_id = _purchase.id AND status = 'draft';
  UPDATE public.gold_scrap_purchases
  SET status = 'cancelled', cancelled_by = auth.uid(), cancelled_at = now()
  WHERE id = _purchase.id;

  RETURN _purchase.id;
END;
$function$;

DROP TRIGGER IF EXISTS trg_gold_scrap_purchases_updated ON public.gold_scrap_purchases;
CREATE TRIGGER trg_gold_scrap_purchases_updated
  BEFORE UPDATE ON public.gold_scrap_purchases
  FOR EACH ROW EXECUTE FUNCTION public.gold_set_updated_at();

DROP TRIGGER IF EXISTS trg_gold_scrap_purchases_audit ON public.gold_scrap_purchases;
CREATE TRIGGER trg_gold_scrap_purchases_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_scrap_purchases
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_scrap_seller_identity_audit ON public.gold_scrap_seller_identity;
CREATE TRIGGER trg_gold_scrap_seller_identity_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_scrap_seller_identity
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_scrap_purchase_lines_audit ON public.gold_scrap_purchase_lines;
CREATE TRIGGER trg_gold_scrap_purchase_lines_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_scrap_purchase_lines
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_scrap_purchase_payments_audit ON public.gold_scrap_purchase_payments;
CREATE TRIGGER trg_gold_scrap_purchase_payments_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_scrap_purchase_payments
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();

ALTER TABLE public.gold_scrap_purchases ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_scrap_seller_identity ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_scrap_purchase_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_scrap_purchase_payments ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS gold_scrap_purchases_read ON public.gold_scrap_purchases;
CREATE POLICY gold_scrap_purchases_read ON public.gold_scrap_purchases
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_scrap_purchase_lines_read ON public.gold_scrap_purchase_lines;
CREATE POLICY gold_scrap_purchase_lines_read ON public.gold_scrap_purchase_lines
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_scrap_purchase_payments_read ON public.gold_scrap_purchase_payments;
CREATE POLICY gold_scrap_purchase_payments_read ON public.gold_scrap_purchase_payments
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_scrap_seller_identity_private_read ON public.gold_scrap_seller_identity;
CREATE POLICY gold_scrap_seller_identity_private_read ON public.gold_scrap_seller_identity
  FOR SELECT TO authenticated
  USING (public.gold_has_role(ARRAY['owner', 'manager', 'accountant']::text[], branch_id));

GRANT SELECT ON public.gold_scrap_purchases TO authenticated;
GRANT SELECT ON public.gold_scrap_purchase_lines TO authenticated;
GRANT SELECT ON public.gold_scrap_purchase_payments TO authenticated;
GRANT SELECT ON public.gold_scrap_seller_identity TO authenticated;

GRANT ALL ON public.gold_scrap_purchases TO service_role;
GRANT ALL ON public.gold_scrap_seller_identity TO service_role;
GRANT ALL ON public.gold_scrap_purchase_lines TO service_role;
GRANT ALL ON public.gold_scrap_purchase_payments TO service_role;
GRANT ALL ON SEQUENCE public.gold_scrap_purchase_number_seq TO service_role;
GRANT ALL ON SEQUENCE public.gold_scrap_item_number_seq TO service_role;

REVOKE ALL ON FUNCTION public.gold_create_scrap_purchase(uuid, uuid, text, text, text, text, text, date, text, jsonb, jsonb, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_confirm_scrap_purchase(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_cancel_scrap_purchase(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.gold_create_scrap_purchase(uuid, uuid, text, text, text, text, text, date, text, jsonb, jsonb, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_confirm_scrap_purchase(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_cancel_scrap_purchase(uuid) TO authenticated, service_role;

COMMENT ON TABLE public.gold_scrap_purchases IS 'Gold scrap/used-gold purchase documents. Confirmation creates one inventory item per line and posts stock/cash subledgers atomically.';
COMMENT ON TABLE public.gold_scrap_seller_identity IS 'Sensitive seller identity details, readable only by gold owner, manager and accountant roles.';
