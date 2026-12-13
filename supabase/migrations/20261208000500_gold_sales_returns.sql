-- Falcon Gold sales returns, cash refunds and customer-credit ledger.
-- Depends on 004 gold sales. Return of a sold item is whole-piece only.

CREATE SEQUENCE IF NOT EXISTS public.gold_sale_return_number_seq;

CREATE TABLE IF NOT EXISTS public.gold_sale_returns (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  return_number text NOT NULL UNIQUE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  original_sale_id uuid NOT NULL REFERENCES public.gold_sales(id) ON DELETE RESTRICT,
  customer_id uuid REFERENCES public.customers(id) ON DELETE RESTRICT,
  return_date date NOT NULL DEFAULT CURRENT_DATE,
  currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  status text NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft', 'confirmed', 'cancelled')),
  subtotal numeric(18,2) NOT NULL DEFAULT 0 CHECK (subtotal >= 0),
  discount_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
  tax_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (tax_amount >= 0),
  total_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
  due_reduction_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (due_reduction_amount >= 0),
  refund_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (refund_amount >= 0),
  customer_credit_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (customer_credit_amount >= 0),
  reason text NOT NULL,
  notes text,
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  confirmed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  confirmed_at timestamptz,
  cancelled_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  cancelled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (due_reduction_amount + refund_amount + customer_credit_amount = total_amount)
);

CREATE INDEX IF NOT EXISTS gold_sale_returns_branch_date_idx
  ON public.gold_sale_returns (branch_id, return_date DESC);
CREATE INDEX IF NOT EXISTS gold_sale_returns_sale_idx
  ON public.gold_sale_returns (original_sale_id, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS gold_sale_returns_one_draft_per_sale_uidx
  ON public.gold_sale_returns (original_sale_id)
  WHERE status = 'draft';

CREATE TABLE IF NOT EXISTS public.gold_sale_return_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  return_id uuid NOT NULL REFERENCES public.gold_sale_returns(id) ON DELETE RESTRICT,
  sale_line_id uuid NOT NULL REFERENCES public.gold_sale_lines(id) ON DELETE RESTRICT,
  item_id uuid NOT NULL REFERENCES public.gold_items(id) ON DELETE RESTRICT,
  item_code_snapshot text NOT NULL,
  item_name_snapshot text NOT NULL,
  location_id uuid REFERENCES public.gold_locations(id) ON DELETE RESTRICT,
  karat_id uuid NOT NULL REFERENCES public.gold_karats(id) ON DELETE RESTRICT,
  gross_weight numeric(18,3) NOT NULL CHECK (gross_weight > 0),
  stone_weight numeric(18,3) NOT NULL DEFAULT 0 CHECK (stone_weight >= 0 AND stone_weight <= gross_weight),
  net_gold_weight numeric(18,3) GENERATED ALWAYS AS (gross_weight - stone_weight) STORED,
  currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  line_subtotal numeric(18,2) NOT NULL CHECK (line_subtotal >= 0),
  discount_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
  tax_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (tax_amount >= 0),
  line_total numeric(18,2) NOT NULL CHECK (line_total >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (return_id, sale_line_id)
);

CREATE INDEX IF NOT EXISTS gold_sale_return_lines_return_idx
  ON public.gold_sale_return_lines (return_id);
CREATE INDEX IF NOT EXISTS gold_sale_return_lines_item_idx
  ON public.gold_sale_return_lines (item_id);

CREATE TABLE IF NOT EXISTS public.gold_sale_return_refunds (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  return_id uuid NOT NULL REFERENCES public.gold_sale_returns(id) ON DELETE RESTRICT,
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

CREATE INDEX IF NOT EXISTS gold_sale_return_refunds_return_idx
  ON public.gold_sale_return_refunds (return_id, status);

-- Customer credit is a separate append-only liability ledger. It can be applied
-- to later invoices in the customer-credit workflow without changing history.
CREATE TABLE IF NOT EXISTS public.gold_customer_credit_movements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  customer_id uuid NOT NULL REFERENCES public.customers(id) ON DELETE RESTRICT,
  sale_id uuid REFERENCES public.gold_sales(id) ON DELETE RESTRICT,
  sale_return_id uuid REFERENCES public.gold_sale_returns(id) ON DELETE RESTRICT,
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

CREATE INDEX IF NOT EXISTS gold_customer_credit_branch_customer_idx
  ON public.gold_customer_credit_movements (branch_id, customer_id, created_at DESC);

-- Create a return draft from selected whole items on an already confirmed sale.
-- The sale row lock serializes competing returns for the same invoice.
CREATE OR REPLACE FUNCTION public.gold_create_sale_return(
  _sale_id uuid,
  _item_ids uuid[],
  _refunds jsonb,
  _reason text,
  _notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _sale public.gold_sales%ROWTYPE;
  _return_id uuid;
  _return_number text;
  _branch_code text;
  _found_count integer;
  _subtotal numeric(18,2);
  _discount numeric(18,2);
  _tax numeric(18,2);
  _total numeric(18,2);
  _due_before numeric(18,2);
  _due_reduction numeric(18,2);
  _max_refund numeric(18,2);
  _refund_total numeric(18,2) := 0;
  _customer_credit numeric(18,2);
  _payment jsonb;
  _method text;
  _cash_box_id uuid;
  _bank_account_id uuid;
  _amount numeric;
  _reference text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _sale FROM public.gold_sales WHERE id = _sale_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'فاتورة البيع الأصلية غير موجودة.' USING ERRCODE = 'P0002';
  END IF;
  IF _sale.status <> 'confirmed' THEN
    RAISE EXCEPTION 'لا يمكن إرجاع قطع من فاتورة غير مؤكدة.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'sales', 'cashier']::text[], _sale.branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إنشاء مرتجع لهذا الفرع.' USING ERRCODE = '42501';
  END IF;
  IF _item_ids IS NULL OR cardinality(_item_ids) = 0 THEN
    RAISE EXCEPTION 'اختر قطعة واحدة على الأقل لإرجاعها.' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(_item_ids) AS x(item_id) GROUP BY x.item_id HAVING count(*) > 1) THEN
    RAISE EXCEPTION 'توجد قطع مكررة في طلب المرتجع.' USING ERRCODE = '22023';
  END IF;
  IF _refunds IS NULL OR jsonb_typeof(_refunds) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'بيانات مبالغ الاسترداد غير صحيحة.' USING ERRCODE = '22023';
  END IF;
  IF NULLIF(btrim(_reason), '') IS NULL OR char_length(btrim(_reason)) > 300 THEN
    RAISE EXCEPTION 'سبب المرتجع مطلوب وبحد أقصى 300 حرف.' USING ERRCODE = '22023';
  END IF;

  PERFORM i.id
  FROM public.gold_items i
  WHERE i.id = ANY (_item_ids)
  ORDER BY i.id
  FOR UPDATE;

  SELECT count(*) INTO _found_count
  FROM public.gold_sale_lines sl
  JOIN public.gold_items i ON i.id = sl.item_id
  WHERE sl.sale_id = _sale.id
    AND sl.item_id = ANY (_item_ids)
    AND i.branch_id = _sale.branch_id
    AND i.status = 'sold';
  IF _found_count <> cardinality(_item_ids) THEN
    RAISE EXCEPTION 'بعض القطع ليست مباعة في هذه الفاتورة أو لم تعد بحالة قابلة للإرجاع.' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.gold_sale_lines sl
    JOIN public.gold_sale_return_lines rl ON rl.sale_line_id = sl.id
    JOIN public.gold_sale_returns r ON r.id = rl.return_id
    WHERE sl.sale_id = _sale.id
      AND sl.item_id = ANY (_item_ids)
      AND r.status IN ('draft', 'confirmed')
  ) THEN
    RAISE EXCEPTION 'توجد قطعة ضمن مرتجع آخر مسودة أو معتمد.' USING ERRCODE = '22023';
  END IF;

  SELECT
    COALESCE(sum(line_subtotal), 0),
    COALESCE(sum(discount_amount), 0),
    COALESCE(sum(tax_amount), 0),
    COALESCE(sum(line_total), 0)
  INTO _subtotal, _discount, _tax, _total
  FROM public.gold_sale_lines
  WHERE sale_id = _sale.id AND item_id = ANY (_item_ids);

  _due_before := greatest(_sale.total_amount - _sale.paid_amount - _sale.returned_amount, 0);
  _due_reduction := least(_total, _due_before);

  SELECT greatest(
    _sale.paid_amount - COALESCE(sum(refund_amount), 0),
    0
  )
  INTO _max_refund
  FROM public.gold_sale_returns
  WHERE original_sale_id = _sale.id AND status = 'confirmed';

  FOR _payment IN SELECT value FROM jsonb_array_elements(_refunds) AS x(value)
  LOOP
    _method := COALESCE(_payment ->> 'payment_method', '');
    _cash_box_id := NULLIF(_payment ->> 'cash_box_id', '')::uuid;
    _bank_account_id := NULLIF(_payment ->> 'bank_account_id', '')::uuid;
    _amount := NULLIF(_payment ->> 'amount', '')::numeric;
    _reference := NULLIF(btrim(_payment ->> 'reference_number'), '');

    IF _amount IS NULL OR _amount <= 0 OR _amount <> round(_amount, 2) THEN
      RAISE EXCEPTION 'مبلغ إحدى دفعات الاسترداد غير صحيح.' USING ERRCODE = '22023';
    END IF;
    IF _method = 'cash' THEN
      IF _cash_box_id IS NULL OR _bank_account_id IS NOT NULL OR NOT EXISTS (
        SELECT 1 FROM public.cash_boxes
        WHERE id = _cash_box_id AND branch_id = _sale.branch_id AND is_active = true
      ) THEN
        RAISE EXCEPTION 'اختر صندوق نقد نشطاً تابعاً للفرع لتنفيذ الاسترداد.' USING ERRCODE = '22023';
      END IF;
    ELSIF _method IN ('bank_transfer', 'card') THEN
      IF _bank_account_id IS NULL OR _cash_box_id IS NOT NULL OR NOT EXISTS (
        SELECT 1
        FROM public.bank_accounts ba
        LEFT JOIN public.currencies c ON c.id = ba.currency_id
        WHERE ba.id = _bank_account_id
          AND ba.branch_id = _sale.branch_id
          AND ba.is_active = true
          AND (ba.currency_id IS NULL OR c.code = _sale.currency_code)
      ) THEN
        RAISE EXCEPTION 'اختر حساباً بنكياً نشطاً تابعاً للفرع وبعملة المرتجع.' USING ERRCODE = '22023';
      END IF;
    ELSIF _method = 'other' THEN
      IF _cash_box_id IS NOT NULL OR _bank_account_id IS NOT NULL OR _reference IS NULL THEN
        RAISE EXCEPTION 'طريقة الاسترداد الأخرى تتطلب مرجعاً.' USING ERRCODE = '22023';
      END IF;
    ELSE
      RAISE EXCEPTION 'طريقة الاسترداد غير مدعومة.' USING ERRCODE = '22023';
    END IF;

    _refund_total := _refund_total + _amount;
  END LOOP;

  IF _refund_total > (_total - _due_reduction) THEN
    RAISE EXCEPTION 'مبلغ الاسترداد النقدي أكبر من المبلغ المستحق بعد تخفيض ذمم العميل.' USING ERRCODE = '22023';
  END IF;
  IF _refund_total > _max_refund THEN
    RAISE EXCEPTION 'مبلغ الاسترداد يتجاوز ما تم تحصيله فعلياً من الفاتورة.' USING ERRCODE = '22023';
  END IF;

  _customer_credit := _total - _due_reduction - _refund_total;
  IF _customer_credit > 0 AND _sale.customer_id IS NULL THEN
    RAISE EXCEPTION 'لا يمكن إنشاء رصيد دائن لعميل نقدي مجهول؛ حدد مبلغ الاسترداد النقدي.' USING ERRCODE = '22023';
  END IF;

  SELECT code INTO _branch_code FROM public.branches WHERE id = _sale.branch_id;
  _return_number := 'GSR-' || upper(_branch_code) || '-' ||
    to_char(CURRENT_DATE, 'YYYYMMDD') || '-' ||
    lpad(nextval('public.gold_sale_return_number_seq')::text, 6, '0');

  INSERT INTO public.gold_sale_returns (
    return_number, branch_id, original_sale_id, customer_id, return_date,
    currency_code, subtotal, discount_amount, tax_amount, total_amount,
    due_reduction_amount, refund_amount, customer_credit_amount,
    reason, notes, created_by
  )
  VALUES (
    _return_number, _sale.branch_id, _sale.id, _sale.customer_id, CURRENT_DATE,
    _sale.currency_code, _subtotal, _discount, _tax, _total,
    _due_reduction, _refund_total, _customer_credit,
    btrim(_reason), NULLIF(btrim(_notes), ''), auth.uid()
  )
  RETURNING id INTO _return_id;

  INSERT INTO public.gold_sale_return_lines (
    branch_id, return_id, sale_line_id, item_id, item_code_snapshot, item_name_snapshot,
    location_id, karat_id, gross_weight, stone_weight, currency_code,
    line_subtotal, discount_amount, tax_amount, line_total
  )
  SELECT
    sl.branch_id, _return_id, sl.id, sl.item_id, sl.item_code_snapshot, sl.item_name_snapshot,
    sl.location_id, sl.karat_id, sl.gross_weight, sl.stone_weight, sl.currency_code,
    sl.line_subtotal, sl.discount_amount, sl.tax_amount, sl.line_total
  FROM public.gold_sale_lines sl
  WHERE sl.sale_id = _sale.id AND sl.item_id = ANY (_item_ids);

  FOR _payment IN SELECT value FROM jsonb_array_elements(_refunds) AS x(value)
  LOOP
    _method := COALESCE(_payment ->> 'payment_method', '');
    _cash_box_id := NULLIF(_payment ->> 'cash_box_id', '')::uuid;
    _bank_account_id := NULLIF(_payment ->> 'bank_account_id', '')::uuid;
    _amount := NULLIF(_payment ->> 'amount', '')::numeric;
    _reference := NULLIF(btrim(_payment ->> 'reference_number'), '');

    INSERT INTO public.gold_sale_return_refunds (
      branch_id, return_id, payment_method, cash_box_id, bank_account_id,
      amount, currency_code, reference_number, notes, created_by
    )
    VALUES (
      _sale.branch_id, _return_id, _method, _cash_box_id, _bank_account_id,
      _amount, _sale.currency_code, _reference,
      NULLIF(btrim(_payment ->> 'notes'), ''), auth.uid()
    );
  END LOOP;

  RETURN _return_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_confirm_sale_return(_return_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _return public.gold_sale_returns%ROWTYPE;
  _sale public.gold_sales%ROWTYPE;
  _line public.gold_sale_return_lines%ROWTYPE;
  _due_before numeric(18,2);
  _due_reduction numeric(18,2);
  _max_refund numeric(18,2);
  _customer_credit numeric(18,2);
  _refund_lines_total numeric(18,2);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _return FROM public.gold_sale_returns WHERE id = _return_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'مستند المرتجع غير موجود.' USING ERRCODE = 'P0002';
  END IF;
  IF _return.status <> 'draft' THEN
    RAISE EXCEPTION 'يمكن اعتماد مسودة مرتجع فقط.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager']::text[], _return.branch_id) THEN
    RAISE EXCEPTION 'اعتماد مرتجع الذهب يتطلب صلاحية مالك أو مدير.' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO _sale
  FROM public.gold_sales
  WHERE id = _return.original_sale_id
  FOR UPDATE;
  IF NOT FOUND OR _sale.status <> 'confirmed' THEN
    RAISE EXCEPTION 'فاتورة البيع الأصلية غير موجودة أو غير مؤكدة.' USING ERRCODE = '22023';
  END IF;

  -- Recalculate the allocation at approval time. Another return may have
  -- changed the invoice's outstanding balance after this draft was created.
  _due_before := greatest(_sale.total_amount - _sale.paid_amount - _sale.returned_amount, 0);
  _due_reduction := least(_return.total_amount, _due_before);

  SELECT greatest(_sale.paid_amount - COALESCE(sum(refund_amount), 0), 0)
  INTO _max_refund
  FROM public.gold_sale_returns
  WHERE original_sale_id = _sale.id
    AND status = 'confirmed';

  IF _return.refund_amount > _max_refund THEN
    RAISE EXCEPTION 'مبلغ الاسترداد يتجاوز ما تم تحصيله فعلياً بعد احتساب المرتجعات السابقة.' USING ERRCODE = '22023';
  END IF;
  IF _return.refund_amount > (_return.total_amount - _due_reduction) THEN
    RAISE EXCEPTION 'مبلغ الاسترداد أكبر من قيمة المرتجع بعد تخفيض ذمم العميل.' USING ERRCODE = '22023';
  END IF;

  _customer_credit := _return.total_amount - _due_reduction - _return.refund_amount;
  IF _customer_credit > 0 AND _return.customer_id IS NULL THEN
    RAISE EXCEPTION 'لا يمكن إنشاء رصيد دائن لعميل مجهول.' USING ERRCODE = '22023';
  END IF;

  SELECT COALESCE(sum(amount), 0) INTO _refund_lines_total
  FROM public.gold_sale_return_refunds
  WHERE return_id = _return.id AND status = 'draft';
  IF _refund_lines_total <> _return.refund_amount THEN
    RAISE EXCEPTION 'تفاصيل الاسترداد لا تطابق إجمالي الاسترداد في المستند.' USING ERRCODE = '22023';
  END IF;

  UPDATE public.gold_sale_returns
  SET due_reduction_amount = _due_reduction,
      customer_credit_amount = _customer_credit
  WHERE id = _return.id;

  PERFORM i.id
  FROM public.gold_items i
  JOIN public.gold_sale_return_lines rl ON rl.item_id = i.id
  WHERE rl.return_id = _return.id
  ORDER BY i.id
  FOR UPDATE OF i;

  IF NOT EXISTS (SELECT 1 FROM public.gold_sale_return_lines WHERE return_id = _return.id) THEN
    RAISE EXCEPTION 'المرتجع لا يحتوي على قطع.' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM public.gold_sale_return_lines rl
    LEFT JOIN public.gold_items i ON i.id = rl.item_id
    WHERE rl.return_id = _return.id
      AND (
        i.id IS NULL
        OR i.branch_id <> _return.branch_id
        OR i.status <> 'sold'
        OR i.gross_weight <> rl.gross_weight
        OR i.stone_weight <> rl.stone_weight
      )
  ) THEN
    RAISE EXCEPTION 'إحدى القطع لم تعد بحالة البيع أو تغير وزنها؛ لا يمكن اعتماد المرتجع.' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.gold_sale_return_lines current_line
    JOIN public.gold_sale_return_lines other_line
      ON other_line.sale_line_id = current_line.sale_line_id
    JOIN public.gold_sale_returns other_return
      ON other_return.id = other_line.return_id
    WHERE current_line.return_id = _return.id
      AND other_line.return_id <> _return.id
      AND other_return.status IN ('draft', 'confirmed')
  ) THEN
    RAISE EXCEPTION 'إحدى القطع موجودة في مرتجع آخر مسودة أو معتمد.' USING ERRCODE = '22023';
  END IF;

  FOR _line IN
    SELECT * FROM public.gold_sale_return_lines
    WHERE return_id = _return.id
    ORDER BY item_id
  LOOP
    UPDATE public.gold_items
    SET status = 'available',
        location_id = CASE
          WHEN _line.location_id IS NOT NULL AND EXISTS (
            SELECT 1 FROM public.gold_locations
            WHERE id = _line.location_id AND branch_id = _return.branch_id AND is_active = true
          ) THEN _line.location_id
          ELSE NULL
        END,
        updated_by = auth.uid()
    WHERE id = _line.item_id;

    INSERT INTO public.gold_stock_movements (
      branch_id, location_id, item_id, item_code_snapshot, item_name_snapshot,
      karat_id, movement_type, direction, gross_weight, stone_weight,
      reference_type, reference_id, notes, created_by
    )
    VALUES (
      _return.branch_id,
      CASE
        WHEN _line.location_id IS NOT NULL AND EXISTS (
          SELECT 1 FROM public.gold_locations
          WHERE id = _line.location_id AND branch_id = _return.branch_id AND is_active = true
        ) THEN _line.location_id
        ELSE NULL
      END,
      _line.item_id, _line.item_code_snapshot, _line.item_name_snapshot,
      _line.karat_id, 'sale_return', 'in', _line.gross_weight, _line.stone_weight,
      'gold_sale_return', _return.id,
      'إرجاع قطعة بموجب المرتجع ' || _return.return_number, auth.uid()
    );
  END LOOP;

  INSERT INTO public.gold_cash_movements (
    branch_id, payment_method, cash_box_id, bank_account_id, direction,
    amount, currency_code, reference_type, reference_id, notes, created_by
  )
  SELECT
    p.branch_id, p.payment_method, p.cash_box_id, p.bank_account_id, 'out',
    p.amount, p.currency_code, 'gold_sale_return_refund', p.id,
    'استرداد بموجب المرتجع ' || _return.return_number, auth.uid()
  FROM public.gold_sale_return_refunds p
  WHERE p.return_id = _return.id AND p.status = 'draft';

  UPDATE public.gold_sale_return_refunds
  SET status = 'confirmed'
  WHERE return_id = _return.id AND status = 'draft';

  IF _return.customer_credit_amount > 0 THEN
    INSERT INTO public.gold_customer_credit_movements (
      branch_id, customer_id, sale_id, sale_return_id, direction,
      amount, currency_code, reference_type, reference_id, notes, created_by
    )
    VALUES (
      _return.branch_id, _return.customer_id, _return.original_sale_id, _return.id,
      'in', _customer_credit, _return.currency_code,
      'gold_sale_return_credit', _return.id,
      'رصيد دائن للعميل من المرتجع ' || _return.return_number, auth.uid()
    );
  END IF;

  UPDATE public.gold_sales
  SET returned_amount = returned_amount + _return.total_amount,
      due_amount = greatest(total_amount - paid_amount - (returned_amount + _return.total_amount), 0)
  WHERE id = _sale.id;

  UPDATE public.gold_sale_returns
  SET status = 'confirmed', confirmed_by = auth.uid(), confirmed_at = now()
  WHERE id = _return.id;

  RETURN _return.id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_cancel_sale_return(_return_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _return public.gold_sale_returns%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _return FROM public.gold_sale_returns WHERE id = _return_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'مستند المرتجع غير موجود.' USING ERRCODE = 'P0002';
  END IF;
  IF _return.status <> 'draft' THEN
    RAISE EXCEPTION 'يمكن إلغاء مسودة المرتجع فقط.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'sales', 'cashier']::text[], _return.branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إلغاء المرتجع.' USING ERRCODE = '42501';
  END IF;

  UPDATE public.gold_sale_return_refunds
  SET status = 'cancelled'
  WHERE return_id = _return.id AND status = 'draft';
  UPDATE public.gold_sale_returns
  SET status = 'cancelled', cancelled_by = auth.uid(), cancelled_at = now()
  WHERE id = _return.id;

  RETURN _return.id;
END;
$function$;

DROP TRIGGER IF EXISTS trg_gold_sale_returns_updated ON public.gold_sale_returns;
CREATE TRIGGER trg_gold_sale_returns_updated
  BEFORE UPDATE ON public.gold_sale_returns
  FOR EACH ROW EXECUTE FUNCTION public.gold_set_updated_at();

DROP TRIGGER IF EXISTS trg_gold_sale_returns_audit ON public.gold_sale_returns;
CREATE TRIGGER trg_gold_sale_returns_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_sale_returns
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_sale_return_lines_audit ON public.gold_sale_return_lines;
CREATE TRIGGER trg_gold_sale_return_lines_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_sale_return_lines
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_sale_return_refunds_audit ON public.gold_sale_return_refunds;
CREATE TRIGGER trg_gold_sale_return_refunds_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_sale_return_refunds
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_customer_credit_audit ON public.gold_customer_credit_movements;
CREATE TRIGGER trg_gold_customer_credit_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_customer_credit_movements
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();

ALTER TABLE public.gold_sale_returns ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_sale_return_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_sale_return_refunds ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_customer_credit_movements ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS gold_sale_returns_read ON public.gold_sale_returns;
CREATE POLICY gold_sale_returns_read ON public.gold_sale_returns
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_sale_return_lines_read ON public.gold_sale_return_lines;
CREATE POLICY gold_sale_return_lines_read ON public.gold_sale_return_lines
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_sale_return_refunds_read ON public.gold_sale_return_refunds;
CREATE POLICY gold_sale_return_refunds_read ON public.gold_sale_return_refunds
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_customer_credit_movements_read ON public.gold_customer_credit_movements;
CREATE POLICY gold_customer_credit_movements_read ON public.gold_customer_credit_movements
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));

GRANT SELECT ON public.gold_sale_returns TO authenticated;
GRANT SELECT ON public.gold_sale_return_lines TO authenticated;
GRANT SELECT ON public.gold_sale_return_refunds TO authenticated;
GRANT SELECT ON public.gold_customer_credit_movements TO authenticated;

GRANT ALL ON public.gold_sale_returns TO service_role;
GRANT ALL ON public.gold_sale_return_lines TO service_role;
GRANT ALL ON public.gold_sale_return_refunds TO service_role;
GRANT ALL ON public.gold_customer_credit_movements TO service_role;
GRANT ALL ON SEQUENCE public.gold_sale_return_number_seq TO service_role;

REVOKE ALL ON FUNCTION public.gold_create_sale_return(uuid, uuid[], jsonb, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_confirm_sale_return(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_cancel_sale_return(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.gold_create_sale_return(uuid, uuid[], jsonb, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_confirm_sale_return(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_cancel_sale_return(uuid) TO authenticated, service_role;

COMMENT ON TABLE public.gold_sale_returns IS 'Whole-item sales returns linked to the original gold sale. Confirmation restores stock and records refunds/customer credit atomically.';
COMMENT ON TABLE public.gold_customer_credit_movements IS 'Append-only customer credit ledger for returns that exceed the unpaid invoice balance and are not paid out in cash.';
