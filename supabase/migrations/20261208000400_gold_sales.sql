-- Falcon Gold sales: item-level price snapshots and mixed payments.
-- Depends on 001 gold foundation, 002 inventory RPCs and 003 stock control.

CREATE SEQUENCE IF NOT EXISTS public.gold_sale_number_seq;

CREATE TABLE IF NOT EXISTS public.gold_sales (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  invoice_number text NOT NULL UNIQUE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  customer_id uuid REFERENCES public.customers(id) ON DELETE RESTRICT,
  sale_date date NOT NULL DEFAULT CURRENT_DATE,
  currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  status text NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft', 'confirmed', 'cancelled')),
  subtotal numeric(18,2) NOT NULL DEFAULT 0 CHECK (subtotal >= 0),
  discount_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
  tax_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (tax_amount >= 0),
  total_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
  paid_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (paid_amount >= 0),
  due_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (due_amount >= 0),
  returned_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (returned_amount >= 0),
  notes text,
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  confirmed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  confirmed_at timestamptz,
  cancelled_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  cancelled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS gold_sales_branch_date_idx
  ON public.gold_sales (branch_id, sale_date DESC);
CREATE INDEX IF NOT EXISTS gold_sales_customer_date_idx
  ON public.gold_sales (customer_id, sale_date DESC);
CREATE INDEX IF NOT EXISTS gold_sales_status_idx
  ON public.gold_sales (branch_id, status);

CREATE TABLE IF NOT EXISTS public.gold_sale_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  sale_id uuid NOT NULL REFERENCES public.gold_sales(id) ON DELETE RESTRICT,
  item_id uuid NOT NULL REFERENCES public.gold_items(id) ON DELETE RESTRICT,
  item_code_snapshot text NOT NULL,
  item_name_snapshot text NOT NULL,
  location_id uuid REFERENCES public.gold_locations(id) ON DELETE RESTRICT,
  karat_id uuid NOT NULL REFERENCES public.gold_karats(id) ON DELETE RESTRICT,
  karat_value smallint NOT NULL CHECK (karat_value BETWEEN 1 AND 24),
  purity_ratio numeric(12,10) NOT NULL CHECK (purity_ratio > 0 AND purity_ratio <= 1),
  gross_weight numeric(18,3) NOT NULL CHECK (gross_weight > 0),
  stone_weight numeric(18,3) NOT NULL DEFAULT 0 CHECK (stone_weight >= 0 AND stone_weight <= gross_weight),
  net_gold_weight numeric(18,3) GENERATED ALWAYS AS (gross_weight - stone_weight) STORED,
  currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  price_branch_id uuid REFERENCES public.branches(id) ON DELETE RESTRICT,
  price_effective_at timestamptz NOT NULL,
  price_per_gram numeric(18,4) NOT NULL CHECK (price_per_gram > 0),
  gold_amount numeric(18,2) NOT NULL CHECK (gold_amount >= 0),
  labor_mode text NOT NULL CHECK (labor_mode IN ('per_gram', 'fixed_piece')),
  labor_value numeric(18,4) NOT NULL DEFAULT 0 CHECK (labor_value >= 0),
  labor_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (labor_amount >= 0),
  stone_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (stone_amount >= 0),
  line_subtotal numeric(18,2) NOT NULL CHECK (line_subtotal >= 0),
  discount_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
  tax_rate numeric(7,4) NOT NULL DEFAULT 0 CHECK (tax_rate BETWEEN 0 AND 100),
  tax_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (tax_amount >= 0),
  line_total numeric(18,2) NOT NULL CHECK (line_total >= 0),
  purchase_cost_snapshot numeric(18,2) NOT NULL DEFAULT 0 CHECK (purchase_cost_snapshot >= 0),
  purchase_currency_code_snapshot char(3) NOT NULL CHECK (purchase_currency_code_snapshot ~ '^[A-Z]{3}$'),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (sale_id, item_id),
  CHECK (discount_amount <= line_subtotal)
);

CREATE INDEX IF NOT EXISTS gold_sale_lines_sale_idx
  ON public.gold_sale_lines (sale_id);
CREATE INDEX IF NOT EXISTS gold_sale_lines_item_idx
  ON public.gold_sale_lines (item_id);

CREATE TABLE IF NOT EXISTS public.gold_sale_payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  sale_id uuid NOT NULL REFERENCES public.gold_sales(id) ON DELETE RESTRICT,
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

CREATE INDEX IF NOT EXISTS gold_sale_payments_sale_idx
  ON public.gold_sale_payments (sale_id, status);

-- Gold cash subledger records confirmed receipts/refunds without mutating the
-- legacy ERP cash-box/bank balances. Financial posting/reconciliation is phase 8.
CREATE TABLE IF NOT EXISTS public.gold_cash_movements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  payment_method text NOT NULL CHECK (payment_method IN ('cash', 'bank_transfer', 'card', 'other')),
  cash_box_id uuid REFERENCES public.cash_boxes(id) ON DELETE RESTRICT,
  bank_account_id uuid REFERENCES public.bank_accounts(id) ON DELETE RESTRICT,
  direction text NOT NULL CHECK (direction IN ('in', 'out')),
  amount numeric(18,2) NOT NULL CHECK (amount > 0),
  currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  reference_type text NOT NULL,
  reference_id uuid NOT NULL,
  notes text,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (reference_type, reference_id)
);

CREATE INDEX IF NOT EXISTS gold_cash_movements_branch_date_idx
  ON public.gold_cash_movements (branch_id, created_at DESC);
CREATE INDEX IF NOT EXISTS gold_cash_movements_cashbox_idx
  ON public.gold_cash_movements (cash_box_id, created_at DESC);
CREATE INDEX IF NOT EXISTS gold_cash_movements_bank_idx
  ON public.gold_cash_movements (bank_account_id, created_at DESC);

-- Create a draft invoice. All commercial figures are calculated and snapshotted
-- in the database from the item and the branch's current gold price.
CREATE OR REPLACE FUNCTION public.gold_create_sale(
  _branch_id uuid,
  _customer_id uuid,
  _sale_date date,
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
  _sale_id uuid;
  _invoice_number text;
  _branch_code text;
  _currency text;
  _entry jsonb;
  _payment jsonb;
  _item public.gold_items%ROWTYPE;
  _karat public.gold_karats%ROWTYPE;
  _item_id uuid;
  _price numeric(18,4);
  _price_branch_id uuid;
  _price_effective_at timestamptz;
  _labor_value numeric;
  _stone_amount numeric;
  _discount numeric;
  _tax_rate numeric;
  _gold_amount numeric(18,2);
  _labor_amount numeric(18,2);
  _line_subtotal numeric(18,2);
  _tax_amount numeric(18,2);
  _line_total numeric(18,2);
  _subtotal numeric(18,2) := 0;
  _discount_total numeric(18,2) := 0;
  _tax_total numeric(18,2) := 0;
  _total numeric(18,2) := 0;
  _paid numeric(18,2) := 0;
  _method text;
  _cash_box_id uuid;
  _bank_account_id uuid;
  _amount numeric;
  _reference text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'sales', 'cashier']::text[], _branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إنشاء فاتورة بيع لهذا الفرع.' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.branches WHERE id = _branch_id AND is_active) THEN
    RAISE EXCEPTION 'الفرع غير موجود أو غير نشط.' USING ERRCODE = '23503';
  END IF;

  _currency := upper(btrim(_currency_code));
  IF _currency IS NULL OR char_length(_currency) <> 3 OR _currency !~ '^[A-Z][A-Z][A-Z]$' THEN
    RAISE EXCEPTION 'رمز العملة غير صحيح.' USING ERRCODE = '22023';
  END IF;
  IF _sale_date IS NULL THEN
    RAISE EXCEPTION 'تاريخ الفاتورة مطلوب.' USING ERRCODE = '22023';
  END IF;
  IF _lines IS NULL OR jsonb_typeof(_lines) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'بيانات بنود الفاتورة غير صحيحة.' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(_lines) = 0 THEN
    RAISE EXCEPTION 'أضف قطعة واحدة على الأقل إلى الفاتورة.' USING ERRCODE = '22023';
  END IF;
  IF _payments IS NULL OR jsonb_typeof(_payments) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'بيانات المدفوعات غير صحيحة.' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(_lines) AS x(value)
    GROUP BY x.value ->> 'item_id' HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'لا يمكن تكرار القطعة نفسها في الفاتورة.' USING ERRCODE = '22023';
  END IF;

  IF _customer_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.customers WHERE id = _customer_id AND is_active = true
  ) THEN
    RAISE EXCEPTION 'العميل غير موجود أو غير نشط.' USING ERRCODE = '23503';
  END IF;

  SELECT code INTO _branch_code FROM public.branches WHERE id = _branch_id;
  _invoice_number := 'GS-' || upper(_branch_code) || '-' ||
    to_char(_sale_date, 'YYYYMMDD') || '-' ||
    lpad(nextval('public.gold_sale_number_seq')::text, 6, '0');

  INSERT INTO public.gold_sales (
    invoice_number, branch_id, customer_id, sale_date, currency_code,
    notes, created_by
  )
  VALUES (
    _invoice_number, _branch_id, _customer_id, _sale_date, _currency,
    NULLIF(btrim(_notes), ''), auth.uid()
  )
  RETURNING id INTO _sale_id;

  FOR _entry IN SELECT value FROM jsonb_array_elements(_lines) AS x(value)
  LOOP
    _item_id := NULLIF(_entry ->> 'item_id', '')::uuid;
    IF _item_id IS NULL THEN
      RAISE EXCEPTION 'يوجد بند لا يحتوي على قطعة محددة.' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO _item
    FROM public.gold_items
    WHERE id = _item_id
    FOR UPDATE;
    IF NOT FOUND OR _item.branch_id <> _branch_id OR _item.status <> 'available' THEN
      RAISE EXCEPTION 'إحدى القطع غير متاحة للبيع في الفرع الحالي.' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO _karat
    FROM public.gold_karats
    WHERE id = _item.karat_id AND is_active = true;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'عيار إحدى القطع غير موجود أو غير نشط.' USING ERRCODE = '23503';
    END IF;

    SELECT p.sell_price_per_gram, p.branch_id, p.effective_at
    INTO _price, _price_branch_id, _price_effective_at
    FROM public.gold_price_history p
    WHERE p.karat_id = _item.karat_id
      AND p.currency_code = _currency
      AND (p.branch_id = _branch_id OR p.branch_id IS NULL)
    ORDER BY (p.branch_id = _branch_id) DESC NULLS LAST, p.effective_at DESC, p.created_at DESC
    LIMIT 1;
    IF _price IS NULL OR _price <= 0 THEN
      RAISE EXCEPTION 'لا يوجد سعر بيع معتمد للعيار % بعملة % لهذا الفرع.', _karat.name, _currency USING ERRCODE = '22023';
    END IF;

    _labor_value := COALESCE(NULLIF(_entry ->> 'labor_value', '')::numeric, _item.labor_value);
    _stone_amount := COALESCE(NULLIF(_entry ->> 'stone_amount', '')::numeric, 0);
    _discount := COALESCE(NULLIF(_entry ->> 'discount_amount', '')::numeric, 0);
    _tax_rate := COALESCE(NULLIF(_entry ->> 'tax_rate', '')::numeric, 0);

    IF _labor_value < 0 OR _labor_value <> round(_labor_value, 4)
       OR (_item.labor_mode = 'fixed_piece' AND _labor_value <> round(_labor_value, 2))
       OR _stone_amount < 0 OR _stone_amount <> round(_stone_amount, 2)
       OR _discount < 0 OR _discount <> round(_discount, 2)
       OR _tax_rate < 0 OR _tax_rate > 100 OR _tax_rate <> round(_tax_rate, 4) THEN
      RAISE EXCEPTION 'المصنعية أو قيمة الأحجار أو الخصم أو الضريبة تحتوي على قيمة غير صحيحة.' USING ERRCODE = '22023';
    END IF;

    _gold_amount := round(_item.net_gold_weight * _price, 2);
    IF _item.labor_mode = 'per_gram' THEN
      _labor_amount := round(_item.net_gold_weight * _labor_value, 2);
    ELSE
      _labor_amount := round(_labor_value, 2);
    END IF;
    _line_subtotal := _gold_amount + _labor_amount + _stone_amount;
    IF _discount > _line_subtotal THEN
      RAISE EXCEPTION 'خصم القطعة % أكبر من قيمتها قبل الضريبة.', _item.item_code USING ERRCODE = '22023';
    END IF;
    _tax_amount := round((_line_subtotal - _discount) * _tax_rate / 100, 2);
    _line_total := _line_subtotal - _discount + _tax_amount;

    INSERT INTO public.gold_sale_lines (
      branch_id, sale_id, item_id, item_code_snapshot, item_name_snapshot,
      location_id, karat_id, karat_value, purity_ratio, gross_weight, stone_weight,
      currency_code, price_branch_id, price_effective_at, price_per_gram,
      gold_amount, labor_mode, labor_value, labor_amount, stone_amount,
      line_subtotal, discount_amount, tax_rate, tax_amount, line_total,
      purchase_cost_snapshot, purchase_currency_code_snapshot
    )
    VALUES (
      _branch_id, _sale_id, _item.id, _item.item_code, _item.name,
      _item.location_id, _item.karat_id, _karat.karat_value, _karat.purity_ratio,
      _item.gross_weight, _item.stone_weight, _currency, _price_branch_id,
      _price_effective_at, _price, _gold_amount, _item.labor_mode, _labor_value,
      _labor_amount, _stone_amount, _line_subtotal, _discount, _tax_rate,
      _tax_amount, _line_total, _item.purchase_cost, _item.currency_code
    );

    _subtotal := _subtotal + _line_subtotal;
    _discount_total := _discount_total + _discount;
    _tax_total := _tax_total + _tax_amount;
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
      RAISE EXCEPTION 'مبلغ إحدى الدفعات غير صحيح.' USING ERRCODE = '22023';
    END IF;
    IF _method = 'cash' THEN
      IF _cash_box_id IS NULL OR _bank_account_id IS NOT NULL OR NOT EXISTS (
        SELECT 1 FROM public.cash_boxes
        WHERE id = _cash_box_id AND branch_id = _branch_id AND is_active = true
      ) THEN
        RAISE EXCEPTION 'اختر صندوق نقد نشطاً تابعاً للفرع.' USING ERRCODE = '22023';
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
        RAISE EXCEPTION 'اختر حساباً بنكياً نشطاً تابعاً للفرع وبعملة الفاتورة.' USING ERRCODE = '22023';
      END IF;
    ELSIF _method = 'other' THEN
      IF _cash_box_id IS NOT NULL OR _bank_account_id IS NOT NULL OR _reference IS NULL THEN
        RAISE EXCEPTION 'طريقة الدفع الأخرى تتطلب مرجعاً ولا تقبل صندوقاً أو حساباً بنكياً.' USING ERRCODE = '22023';
      END IF;
    ELSE
      RAISE EXCEPTION 'طريقة الدفع غير مدعومة.' USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.gold_sale_payments (
      branch_id, sale_id, payment_method, cash_box_id, bank_account_id,
      amount, currency_code, reference_number, notes, created_by
    )
    VALUES (
      _branch_id, _sale_id, _method, _cash_box_id, _bank_account_id,
      _amount, _currency, _reference, NULLIF(btrim(_payment ->> 'notes'), ''), auth.uid()
    );
    _paid := _paid + _amount;
  END LOOP;

  IF _paid > _total THEN
    RAISE EXCEPTION 'إجمالي المدفوعات أكبر من إجمالي الفاتورة.' USING ERRCODE = '22023';
  END IF;
  IF _customer_id IS NULL AND _paid < _total THEN
    RAISE EXCEPTION 'فاتورة العميل النقدي يجب أن تكون مدفوعة بالكامل.' USING ERRCODE = '22023';
  END IF;

  UPDATE public.gold_sales
  SET subtotal = _subtotal,
      discount_amount = _discount_total,
      tax_amount = _tax_total,
      total_amount = _total,
      paid_amount = _paid,
      due_amount = _total - _paid
  WHERE id = _sale_id;

  RETURN _sale_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_confirm_sale(_sale_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _sale public.gold_sales%ROWTYPE;
  _line public.gold_sale_lines%ROWTYPE;
  _payment_count integer;
  _paid numeric(18,2);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _sale FROM public.gold_sales WHERE id = _sale_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'فاتورة الذهب غير موجودة.' USING ERRCODE = 'P0002';
  END IF;
  IF _sale.status <> 'draft' THEN
    RAISE EXCEPTION 'يمكن تأكيد مسودة فاتورة فقط.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'sales', 'cashier']::text[], _sale.branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية تأكيد فاتورة لهذا الفرع.' USING ERRCODE = '42501';
  END IF;
  IF (_sale.discount_amount > 0 OR _sale.due_amount > 0)
     AND NOT public.gold_has_role(ARRAY['owner', 'manager']::text[], _sale.branch_id) THEN
    RAISE EXCEPTION 'الفاتورة التي تحتوي على خصم أو بيع آجل تحتاج اعتماد المالك أو المدير.' USING ERRCODE = '42501';
  END IF;

  PERFORM i.id
  FROM public.gold_items i
  JOIN public.gold_sale_lines l ON l.item_id = i.id
  WHERE l.sale_id = _sale.id
  ORDER BY i.id
  FOR UPDATE OF i;

  IF NOT EXISTS (SELECT 1 FROM public.gold_sale_lines WHERE sale_id = _sale.id) THEN
    RAISE EXCEPTION 'الفاتورة لا تحتوي على قطع.' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM public.gold_sale_lines l
    LEFT JOIN public.gold_items i ON i.id = l.item_id
    WHERE l.sale_id = _sale.id
      AND (
        i.id IS NULL
        OR i.branch_id <> _sale.branch_id
        OR i.status <> 'available'
        OR i.gross_weight <> l.gross_weight
        OR i.stone_weight <> l.stone_weight
        OR i.location_id IS DISTINCT FROM l.location_id
      )
  ) THEN
    RAISE EXCEPTION 'تغيرت حالة قطعة أو وزنها أو موقعها بعد إنشاء الفاتورة؛ أنشئ فاتورة جديدة.' USING ERRCODE = '22023';
  END IF;

  SELECT count(*), COALESCE(sum(amount), 0)
  INTO _payment_count, _paid
  FROM public.gold_sale_payments
  WHERE sale_id = _sale.id AND status = 'draft';
  IF _paid <> _sale.paid_amount THEN
    RAISE EXCEPTION 'إجمالي الدفعات لا يطابق المبلغ المسجل في الفاتورة.' USING ERRCODE = '22023';
  END IF;

  FOR _line IN
    SELECT * FROM public.gold_sale_lines
    WHERE sale_id = _sale.id
    ORDER BY item_id
  LOOP
    INSERT INTO public.gold_stock_movements (
      branch_id, location_id, item_id, item_code_snapshot, item_name_snapshot,
      karat_id, movement_type, direction, gross_weight, stone_weight,
      reference_type, reference_id, notes, created_by
    )
    VALUES (
      _sale.branch_id, _line.location_id, _line.item_id,
      _line.item_code_snapshot, _line.item_name_snapshot, _line.karat_id,
      'sale', 'out', _line.gross_weight, _line.stone_weight,
      'gold_sale', _sale.id, 'بيع بموجب الفاتورة ' || _sale.invoice_number, auth.uid()
    );

    UPDATE public.gold_items
    SET status = 'sold', updated_by = auth.uid()
    WHERE id = _line.item_id;
  END LOOP;

  INSERT INTO public.gold_cash_movements (
    branch_id, payment_method, cash_box_id, bank_account_id, direction,
    amount, currency_code, reference_type, reference_id, notes, created_by
  )
  SELECT
    p.branch_id, p.payment_method, p.cash_box_id, p.bank_account_id, 'in',
    p.amount, p.currency_code, 'gold_sale_payment', p.id,
    'تحصيل فاتورة الذهب ' || _sale.invoice_number, auth.uid()
  FROM public.gold_sale_payments p
  WHERE p.sale_id = _sale.id AND p.status = 'draft';

  UPDATE public.gold_sale_payments
  SET status = 'confirmed'
  WHERE sale_id = _sale.id AND status = 'draft';

  UPDATE public.gold_sales
  SET status = 'confirmed', confirmed_by = auth.uid(), confirmed_at = now()
  WHERE id = _sale.id;

  RETURN _sale.id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_cancel_sale(_sale_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _sale public.gold_sales%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _sale FROM public.gold_sales WHERE id = _sale_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'فاتورة الذهب غير موجودة.' USING ERRCODE = 'P0002';
  END IF;
  IF _sale.status <> 'draft' THEN
    RAISE EXCEPTION 'يمكن إلغاء مسودة فاتورة فقط.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'sales', 'cashier']::text[], _sale.branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إلغاء الفاتورة.' USING ERRCODE = '42501';
  END IF;

  UPDATE public.gold_sale_payments
  SET status = 'cancelled'
  WHERE sale_id = _sale.id AND status = 'draft';
  UPDATE public.gold_sales
  SET status = 'cancelled', cancelled_by = auth.uid(), cancelled_at = now()
  WHERE id = _sale.id;

  RETURN _sale.id;
END;
$function$;

-- Append-only audit trail and branch-scoped reads.
DROP TRIGGER IF EXISTS trg_gold_sales_updated ON public.gold_sales;
CREATE TRIGGER trg_gold_sales_updated
  BEFORE UPDATE ON public.gold_sales
  FOR EACH ROW EXECUTE FUNCTION public.gold_set_updated_at();

DROP TRIGGER IF EXISTS trg_gold_sales_audit ON public.gold_sales;
CREATE TRIGGER trg_gold_sales_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_sales
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_sale_lines_audit ON public.gold_sale_lines;
CREATE TRIGGER trg_gold_sale_lines_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_sale_lines
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_sale_payments_audit ON public.gold_sale_payments;
CREATE TRIGGER trg_gold_sale_payments_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_sale_payments
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_cash_movements_audit ON public.gold_cash_movements;
CREATE TRIGGER trg_gold_cash_movements_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_cash_movements
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();

ALTER TABLE public.gold_sales ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_sale_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_sale_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_cash_movements ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS gold_sales_read ON public.gold_sales;
CREATE POLICY gold_sales_read ON public.gold_sales
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_sale_lines_read ON public.gold_sale_lines;
CREATE POLICY gold_sale_lines_read ON public.gold_sale_lines
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_sale_payments_read ON public.gold_sale_payments;
CREATE POLICY gold_sale_payments_read ON public.gold_sale_payments
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_cash_movements_read ON public.gold_cash_movements;
CREATE POLICY gold_cash_movements_read ON public.gold_cash_movements
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));

GRANT SELECT ON public.gold_sales TO authenticated;
GRANT SELECT ON public.gold_sale_lines TO authenticated;
GRANT SELECT ON public.gold_sale_payments TO authenticated;
GRANT SELECT ON public.gold_cash_movements TO authenticated;

GRANT ALL ON public.gold_sales TO service_role;
GRANT ALL ON public.gold_sale_lines TO service_role;
GRANT ALL ON public.gold_sale_payments TO service_role;
GRANT ALL ON public.gold_cash_movements TO service_role;
GRANT ALL ON SEQUENCE public.gold_sale_number_seq TO service_role;

REVOKE ALL ON FUNCTION public.gold_create_sale(uuid, uuid, date, text, jsonb, jsonb, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_confirm_sale(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_cancel_sale(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.gold_create_sale(uuid, uuid, date, text, jsonb, jsonb, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_confirm_sale(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_cancel_sale(uuid) TO authenticated, service_role;

COMMENT ON TABLE public.gold_sales IS 'Gold sales invoices with branch, customer, currency and immutable item-price snapshots.';
COMMENT ON TABLE public.gold_sale_payments IS 'Mixed tender lines for a gold sale; cash is recognized in the gold cash subledger only after invoice confirmation.';
COMMENT ON TABLE public.gold_cash_movements IS 'Gold module cash/bank subledger. It does not directly mutate legacy ERP cash-box or bank-account balances.';
