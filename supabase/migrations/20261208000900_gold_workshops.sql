-- Falcon Gold workshop dispatch, return, weight custody and service-charge posting.
-- All item status/weight changes and partner ledger movements are transactional.

CREATE SEQUENCE IF NOT EXISTS public.gold_workshop_order_number_seq;

CREATE TABLE IF NOT EXISTS public.gold_workshop_orders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_number text NOT NULL UNIQUE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  partner_id uuid NOT NULL REFERENCES public.gold_partners(id) ON DELETE RESTRICT,
  order_type text NOT NULL CHECK (order_type IN ('polishing', 'repair', 'manufacturing', 'other')),
  order_date date NOT NULL DEFAULT CURRENT_DATE,
  expected_return_date date,
  currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  service_charge numeric(18,2) NOT NULL DEFAULT 0 CHECK (service_charge >= 0),
  status text NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft', 'sent', 'partially_returned', 'completed', 'cancelled')),
  notes text,
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  sent_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  sent_at timestamptz,
  completed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  completed_at timestamptz,
  cancelled_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  cancelled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (expected_return_date IS NULL OR expected_return_date >= order_date)
);

CREATE INDEX IF NOT EXISTS gold_workshop_orders_branch_date_idx
  ON public.gold_workshop_orders (branch_id, order_date DESC);
CREATE INDEX IF NOT EXISTS gold_workshop_orders_partner_date_idx
  ON public.gold_workshop_orders (partner_id, order_date DESC);
CREATE INDEX IF NOT EXISTS gold_workshop_orders_status_idx
  ON public.gold_workshop_orders (branch_id, status);

CREATE TABLE IF NOT EXISTS public.gold_workshop_order_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  order_id uuid NOT NULL REFERENCES public.gold_workshop_orders(id) ON DELETE RESTRICT,
  line_number integer NOT NULL CHECK (line_number > 0),
  item_id uuid NOT NULL REFERENCES public.gold_items(id) ON DELETE RESTRICT,
  source_location_id uuid NOT NULL REFERENCES public.gold_locations(id) ON DELETE RESTRICT,
  item_code_snapshot text NOT NULL,
  item_name_snapshot text NOT NULL,
  karat_id uuid NOT NULL REFERENCES public.gold_karats(id) ON DELETE RESTRICT,
  karat_value smallint NOT NULL CHECK (karat_value BETWEEN 1 AND 24),
  gross_weight numeric(18,3) NOT NULL CHECK (gross_weight > 0),
  stone_weight numeric(18,3) NOT NULL DEFAULT 0 CHECK (stone_weight >= 0 AND stone_weight <= gross_weight),
  net_gold_weight numeric(18,3) GENERATED ALWAYS AS (gross_weight - stone_weight) STORED,
  returned_gross_weight numeric(18,3),
  returned_stone_weight numeric(18,3) NOT NULL DEFAULT 0,
  returned_net_gold_weight numeric(18,3)
    GENERATED ALWAYS AS (returned_gross_weight - returned_stone_weight) STORED,
  accepted_loss_weight numeric(18,3) NOT NULL DEFAULT 0 CHECK (accepted_loss_weight >= 0),
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'sent', 'returned', 'cancelled')),
  return_notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  returned_at timestamptz,
  UNIQUE (order_id, line_number),
  CHECK (gross_weight - stone_weight > 0),
  CHECK (returned_gross_weight IS NULL OR returned_gross_weight > 0),
  CHECK (returned_stone_weight >= 0 AND (returned_gross_weight IS NULL OR returned_stone_weight <= returned_gross_weight)),
  CHECK (returned_gross_weight IS NULL OR accepted_loss_weight <= greatest(net_gold_weight - (returned_gross_weight - returned_stone_weight), 0)),
  CHECK (status <> 'returned' OR returned_gross_weight IS NOT NULL)
);

CREATE UNIQUE INDEX IF NOT EXISTS gold_workshop_active_item_uidx
  ON public.gold_workshop_order_lines (item_id)
  WHERE status IN ('draft', 'sent');
CREATE INDEX IF NOT EXISTS gold_workshop_order_lines_order_idx
  ON public.gold_workshop_order_lines (order_id, line_number);
CREATE INDEX IF NOT EXISTS gold_workshop_order_lines_item_idx
  ON public.gold_workshop_order_lines (item_id, status);

DROP TRIGGER IF EXISTS trg_gold_workshop_orders_updated ON public.gold_workshop_orders;
CREATE TRIGGER trg_gold_workshop_orders_updated
  BEFORE UPDATE ON public.gold_workshop_orders
  FOR EACH ROW EXECUTE FUNCTION public.gold_set_updated_at();
DROP TRIGGER IF EXISTS trg_gold_workshop_orders_audit ON public.gold_workshop_orders;
CREATE TRIGGER trg_gold_workshop_orders_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_workshop_orders
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_workshop_order_lines_audit ON public.gold_workshop_order_lines;
CREATE TRIGGER trg_gold_workshop_order_lines_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_workshop_order_lines
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();

ALTER TABLE public.gold_workshop_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_workshop_order_lines ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS gold_workshop_orders_read ON public.gold_workshop_orders;
CREATE POLICY gold_workshop_orders_read ON public.gold_workshop_orders
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_workshop_order_lines_read ON public.gold_workshop_order_lines;
CREATE POLICY gold_workshop_order_lines_read ON public.gold_workshop_order_lines
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));

REVOKE ALL ON public.gold_workshop_orders FROM anon, authenticated;
REVOKE ALL ON public.gold_workshop_order_lines FROM anon, authenticated;
GRANT SELECT ON public.gold_workshop_orders TO authenticated;
GRANT SELECT ON public.gold_workshop_order_lines TO authenticated;
GRANT ALL ON public.gold_workshop_orders TO service_role;
GRANT ALL ON public.gold_workshop_order_lines TO service_role;
GRANT ALL ON SEQUENCE public.gold_workshop_order_number_seq TO service_role;

CREATE OR REPLACE FUNCTION public.gold_create_workshop_order(
  _branch_id uuid,
  _partner_id uuid,
  _order_type text,
  _order_date date,
  _expected_return_date date,
  _currency_code text,
  _service_charge numeric,
  _lines jsonb,
  _notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _order_id uuid;
  _order_number text;
  _branch_code text;
  _currency text;
  _entry jsonb;
  _item public.gold_items%ROWTYPE;
  _item_id uuid;
  _line_number integer := 0;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'inventory', 'workshop']::text[], _branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إنشاء أمر ورشة لهذا الفرع.' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.branches WHERE id = _branch_id AND is_active = true) THEN
    RAISE EXCEPTION 'الفرع غير موجود أو غير نشط.' USING ERRCODE = '23503';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.gold_partners
    WHERE id = _partner_id AND branch_id = _branch_id
      AND is_active = true AND partner_type IN ('workshop', 'both')
  ) THEN
    RAISE EXCEPTION 'اختر ورشة نشطة مسجلة في الفرع.' USING ERRCODE = '23503';
  END IF;
  IF _order_type IS NULL OR _order_type NOT IN ('polishing', 'repair', 'manufacturing', 'other') THEN
    RAISE EXCEPTION 'نوع أمر الورشة غير صحيح.' USING ERRCODE = '22023';
  END IF;
  IF _order_date IS NULL OR (_expected_return_date IS NOT NULL AND _expected_return_date < _order_date) THEN
    RAISE EXCEPTION 'تاريخ أمر الورشة أو موعد التسليم غير صحيح.' USING ERRCODE = '22023';
  END IF;
  _currency := upper(btrim(COALESCE(_currency_code, '')));
  IF _currency !~ '^[A-Z][A-Z][A-Z]$' THEN
    RAISE EXCEPTION 'رمز العملة غير صحيح.' USING ERRCODE = '22023';
  END IF;
  IF _service_charge IS NULL OR _service_charge < 0 OR _service_charge <> round(_service_charge, 2) THEN
    RAISE EXCEPTION 'أجرة الورشة يجب أن تكون صفراً أو مبلغاً صحيحاً بمنزلتين عشريتين.' USING ERRCODE = '22023';
  END IF;
  IF _lines IS NULL OR jsonb_typeof(_lines) IS DISTINCT FROM 'array'
     OR jsonb_array_length(_lines) = 0 THEN
    RAISE EXCEPTION 'أضف قطعة واحدة على الأقل إلى أمر الورشة.' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(_lines) AS x(value)
    GROUP BY x.value ->> 'item_id' HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'لا يمكن تكرار القطعة نفسها في أمر الورشة.' USING ERRCODE = '22023';
  END IF;

  SELECT code INTO _branch_code FROM public.branches WHERE id = _branch_id;
  _order_number := 'GWO-' || upper(_branch_code) || '-' ||
    to_char(_order_date, 'YYYYMMDD') || '-' ||
    lpad(nextval('public.gold_workshop_order_number_seq')::text, 6, '0');

  INSERT INTO public.gold_workshop_orders (
    order_number, branch_id, partner_id, order_type, order_date,
    expected_return_date, currency_code, service_charge, notes, created_by
  )
  VALUES (
    _order_number, _branch_id, _partner_id, _order_type, _order_date,
    _expected_return_date, _currency, _service_charge,
    NULLIF(btrim(_notes), ''), auth.uid()
  )
  RETURNING id INTO _order_id;

  FOR _entry IN SELECT value FROM jsonb_array_elements(_lines) AS x(value)
  LOOP
    _line_number := _line_number + 1;
    _item_id := NULLIF(_entry ->> 'item_id', '')::uuid;
    IF _item_id IS NULL THEN
      RAISE EXCEPTION 'حدد قطعة مخزنية لكل بند.' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO _item FROM public.gold_items WHERE id = _item_id FOR UPDATE;
    IF NOT FOUND OR _item.branch_id <> _branch_id OR _item.status <> 'available' THEN
      RAISE EXCEPTION 'إحدى القطع لم تعد متاحة في مخزون الفرع.' USING ERRCODE = '22023';
    END IF;
    IF _item.location_id IS NULL OR NOT EXISTS (
      SELECT 1 FROM public.gold_locations
      WHERE id = _item.location_id AND branch_id = _branch_id AND is_active = true
    ) THEN
      RAISE EXCEPTION 'كل قطعة يجب أن تكون في موقع تخزين نشط قبل إرسالها للورشة.' USING ERRCODE = '22023';
    END IF;
    IF _item.net_gold_weight <= 0 THEN
      RAISE EXCEPTION 'لا يمكن إرسال قطعة ليس لها صافي وزن ذهب موجب.' USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.gold_workshop_order_lines (
      branch_id, order_id, line_number, item_id, source_location_id,
      item_code_snapshot, item_name_snapshot, karat_id, karat_value,
      gross_weight, stone_weight
    )
    SELECT
      _branch_id, _order_id, _line_number, _item.id, _item.location_id,
      _item.item_code, _item.name, _item.karat_id, k.karat_value,
      _item.gross_weight, _item.stone_weight
    FROM public.gold_karats k
    WHERE k.id = _item.karat_id;
  END LOOP;

  RETURN _order_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_send_workshop_order(_order_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _order public.gold_workshop_orders%ROWTYPE;
  _line public.gold_workshop_order_lines%ROWTYPE;
  _item public.gold_items%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _order FROM public.gold_workshop_orders WHERE id = _order_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'أمر الورشة غير موجود.' USING ERRCODE = 'P0002';
  END IF;
  IF _order.status <> 'draft' THEN
    RAISE EXCEPTION 'يمكن إرسال أمر ورشة في حالة المسودة فقط.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], _order.branch_id) THEN
    RAISE EXCEPTION 'إرسال الذهب إلى الورشة يتطلب صلاحية مالك أو مدير أو مخزون.' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.gold_partners
    WHERE id = _order.partner_id AND branch_id = _order.branch_id
      AND is_active = true AND partner_type IN ('workshop', 'both')
  ) THEN
    RAISE EXCEPTION 'الورشة لم تعد نشطة أو لم تعد مصنفة كجهة ورش.' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.gold_workshop_order_lines WHERE order_id = _order.id) THEN
    RAISE EXCEPTION 'أمر الورشة لا يحتوي على قطع.' USING ERRCODE = '22023';
  END IF;

  PERFORM i.id
  FROM public.gold_items i
  JOIN public.gold_workshop_order_lines l ON l.item_id = i.id
  WHERE l.order_id = _order.id
  ORDER BY i.id
  FOR UPDATE OF i;

  IF EXISTS (
    SELECT 1
    FROM public.gold_workshop_order_lines l
    LEFT JOIN public.gold_items i ON i.id = l.item_id
    WHERE l.order_id = _order.id
      AND (
        l.status <> 'draft' OR i.id IS NULL
        OR i.branch_id <> _order.branch_id OR i.status <> 'available'
        OR i.location_id IS DISTINCT FROM l.source_location_id
        OR i.gross_weight <> l.gross_weight OR i.stone_weight <> l.stone_weight
        OR i.karat_id <> l.karat_id
      )
  ) THEN
    RAISE EXCEPTION 'تغيرت حالة أو أوزان أو موقع إحدى القطع؛ أعد إنشاء أمر الورشة.' USING ERRCODE = '22023';
  END IF;

  FOR _line IN
    SELECT * FROM public.gold_workshop_order_lines
    WHERE order_id = _order.id ORDER BY item_id
  LOOP
    SELECT * INTO _item FROM public.gold_items WHERE id = _line.item_id FOR UPDATE;

    INSERT INTO public.gold_stock_movements (
      branch_id, location_id, item_id, item_code_snapshot, item_name_snapshot,
      karat_id, movement_type, direction, gross_weight, stone_weight,
      reference_type, reference_id, notes, created_by
    )
    VALUES (
      _order.branch_id, _line.source_location_id, _line.item_id,
      _line.item_code_snapshot, _line.item_name_snapshot, _line.karat_id,
      'workshop_out', 'out', _line.gross_weight, _line.stone_weight,
      'gold_workshop_order', _order.id,
      'إرسال القطعة إلى الورشة بموجب ' || _order.order_number, auth.uid()
    );

    UPDATE public.gold_items
    SET status = 'workshop', updated_by = auth.uid()
    WHERE id = _line.item_id;

    INSERT INTO public.gold_partner_weight_movements (
      branch_id, partner_id, karat_id, effective_date, entry_side,
      movement_type, gross_weight, stone_weight, reference_type,
      reference_id, reference_line_id, notes, created_by
    )
    VALUES (
      _order.branch_id, _order.partner_id, _line.karat_id, _order.order_date,
      'debit', 'workshop_delivery', _line.gross_weight, _line.stone_weight,
      'gold_workshop_order', _order.id, _line.id,
      'ذهب مسلّم للورشة ' || _order.order_number, auth.uid()
    );

    UPDATE public.gold_workshop_order_lines
    SET status = 'sent'
    WHERE id = _line.id;
  END LOOP;

  UPDATE public.gold_workshop_orders
  SET status = 'sent', sent_by = auth.uid(), sent_at = now()
  WHERE id = _order.id;

  RETURN _order.id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_return_workshop_items(
  _order_id uuid,
  _return_lines jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _order public.gold_workshop_orders%ROWTYPE;
  _line public.gold_workshop_order_lines%ROWTYPE;
  _item public.gold_items%ROWTYPE;
  _entry jsonb;
  _line_id uuid;
  _returned_gross numeric;
  _returned_stone numeric;
  _returned_net numeric;
  _accepted_loss numeric;
  _movement_line_id uuid;
  _all_returned boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _order FROM public.gold_workshop_orders WHERE id = _order_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'أمر الورشة غير موجود.' USING ERRCODE = 'P0002';
  END IF;
  IF _order.status NOT IN ('sent', 'partially_returned') THEN
    RAISE EXCEPTION 'لا يمكن استلام قطع من هذا الأمر في حالته الحالية.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'workshop', 'inventory']::text[], _order.branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية تسجيل استلام الذهب من الورشة.' USING ERRCODE = '42501';
  END IF;
  IF _return_lines IS NULL OR jsonb_typeof(_return_lines) IS DISTINCT FROM 'array'
     OR jsonb_array_length(_return_lines) = 0 THEN
    RAISE EXCEPTION 'حدد قطعة واحدة على الأقل للاستلام.' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(_return_lines) AS x(value)
    GROUP BY x.value ->> 'line_id' HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'لا يمكن تكرار بند الاستلام نفسه.' USING ERRCODE = '22023';
  END IF;

  FOR _entry IN
    SELECT value FROM jsonb_array_elements(_return_lines) AS x(value)
    ORDER BY value ->> 'line_id'
  LOOP
    _line_id := NULLIF(_entry ->> 'line_id', '')::uuid;
    _returned_gross := NULLIF(_entry ->> 'returned_gross_weight', '')::numeric;
    _returned_stone := COALESCE(NULLIF(_entry ->> 'returned_stone_weight', '')::numeric, 0);
    _accepted_loss := COALESCE(NULLIF(_entry ->> 'accepted_loss_weight', '')::numeric, 0);

    SELECT * INTO _line
    FROM public.gold_workshop_order_lines
    WHERE id = _line_id AND order_id = _order.id AND status = 'sent'
    FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'أحد بنود الاستلام غير موجود أو سبق استلامه.' USING ERRCODE = '22023';
    END IF;
    IF _returned_gross IS NULL OR _returned_gross <= 0
       OR _returned_gross <> round(_returned_gross, 3)
       OR _returned_stone < 0 OR _returned_stone <> round(_returned_stone, 3)
       OR _returned_stone >= _returned_gross
       OR _accepted_loss < 0 OR _accepted_loss <> round(_accepted_loss, 3) THEN
      RAISE EXCEPTION 'وزن القطعة المستلمة أو وزن الأحجار أو الفاقد المقبول غير صحيح.' USING ERRCODE = '22023';
    END IF;
    _returned_net := _returned_gross - _returned_stone;
    IF _accepted_loss > greatest(_line.net_gold_weight - _returned_net, 0) THEN
      RAISE EXCEPTION 'الفاقد المقبول أكبر من فرق صافي الوزن بين الإرسال والاستلام.' USING ERRCODE = '22023';
    END IF;
    IF (_accepted_loss > 0 OR _returned_net > _line.net_gold_weight)
       AND NOT public.gold_has_role(ARRAY['owner', 'manager', 'accountant']::text[], _order.branch_id) THEN
      RAISE EXCEPTION 'اعتماد فاقد الورشة أو زيادة الوزن المستلم يتطلب صلاحية مالك أو مدير أو محاسب.' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO _item FROM public.gold_items WHERE id = _line.item_id FOR UPDATE;
    IF NOT FOUND OR _item.status <> 'workshop' OR _item.branch_id <> _order.branch_id THEN
      RAISE EXCEPTION 'حالة القطعة لم تعد مطابقة لأمر الورشة.' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM public.gold_locations
      WHERE id = _line.source_location_id AND branch_id = _order.branch_id AND is_active = true
    ) THEN
      RAISE EXCEPTION 'موقع التخزين الأصلي غير نشط؛ فعّله قبل استلام القطعة.' USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.gold_stock_movements (
      branch_id, location_id, item_id, item_code_snapshot, item_name_snapshot,
      karat_id, movement_type, direction, gross_weight, stone_weight,
      reference_type, reference_id, notes, created_by
    )
    VALUES (
      _order.branch_id, _line.source_location_id, _line.item_id,
      _line.item_code_snapshot, _line.item_name_snapshot, _line.karat_id,
      'workshop_in', 'in', _returned_gross, _returned_stone,
      'gold_workshop_order_return', _order.id,
      'استلام القطعة من الورشة بموجب ' || _order.order_number, auth.uid()
    );

    UPDATE public.gold_items
    SET gross_weight = _returned_gross,
        stone_weight = _returned_stone,
        location_id = _line.source_location_id,
        status = 'available',
        updated_by = auth.uid()
    WHERE id = _line.item_id;

    INSERT INTO public.gold_partner_weight_movements (
      branch_id, partner_id, karat_id, effective_date, entry_side,
      movement_type, gross_weight, stone_weight, reference_type,
      reference_id, reference_line_id, notes, created_by
    )
    VALUES (
      _order.branch_id, _order.partner_id, _line.karat_id, CURRENT_DATE,
      'credit', 'workshop_return', _returned_gross, _returned_stone,
      'gold_workshop_order_return', _order.id, _line.id,
      'ذهب مستلم من الورشة ' || _order.order_number, auth.uid()
    );

    IF _accepted_loss > 0 THEN
      _movement_line_id := gen_random_uuid();
      INSERT INTO public.gold_partner_weight_movements (
        branch_id, partner_id, karat_id, effective_date, entry_side,
        movement_type, gross_weight, stone_weight, reference_type,
        reference_id, reference_line_id, notes, created_by
      )
      VALUES (
        _order.branch_id, _order.partner_id, _line.karat_id, CURRENT_DATE,
        'credit', 'adjustment', _accepted_loss, 0,
        'gold_workshop_order_loss', _order.id, _movement_line_id,
        'فاقد ورشة معتمد بموجب ' || _order.order_number, auth.uid()
      );
    END IF;

    UPDATE public.gold_workshop_order_lines
    SET returned_gross_weight = _returned_gross,
        returned_stone_weight = _returned_stone,
        accepted_loss_weight = _accepted_loss,
        status = 'returned',
        returned_at = now(),
        return_notes = NULLIF(btrim(_entry ->> 'notes'), '')
    WHERE id = _line.id;
  END LOOP;

  SELECT NOT EXISTS (
    SELECT 1 FROM public.gold_workshop_order_lines
    WHERE order_id = _order.id AND status = 'sent'
  ) INTO _all_returned;

  IF _all_returned THEN
    IF _order.service_charge > 0 THEN
      INSERT INTO public.gold_partner_money_movements (
        branch_id, partner_id, effective_date, currency_code, entry_side,
        movement_type, amount, reference_type, reference_id,
        reference_line_id, notes, created_by
      )
      VALUES (
        _order.branch_id, _order.partner_id, CURRENT_DATE, _order.currency_code,
        'credit', 'workshop_charge', _order.service_charge,
        'gold_workshop_order_charge', _order.id, _order.id,
        'أجرة الورشة لأمر ' || _order.order_number, auth.uid()
      );
    END IF;
    UPDATE public.gold_workshop_orders
    SET status = 'completed', completed_by = auth.uid(), completed_at = now()
    WHERE id = _order.id;
  ELSE
    UPDATE public.gold_workshop_orders
    SET status = 'partially_returned'
    WHERE id = _order.id;
  END IF;

  RETURN _order.id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_cancel_workshop_order(_order_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _order public.gold_workshop_orders%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _order FROM public.gold_workshop_orders WHERE id = _order_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'أمر الورشة غير موجود.' USING ERRCODE = 'P0002';
  END IF;
  IF _order.status <> 'draft' THEN
    RAISE EXCEPTION 'يمكن إلغاء أمر ورشة في حالة المسودة فقط.' USING ERRCODE = '22023';
  END IF;
  IF _order.created_by <> auth.uid()
     AND NOT public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], _order.branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إلغاء أمر الورشة.' USING ERRCODE = '42501';
  END IF;

  UPDATE public.gold_workshop_order_lines
  SET status = 'cancelled'
  WHERE order_id = _order.id AND status = 'draft';
  UPDATE public.gold_workshop_orders
  SET status = 'cancelled', cancelled_by = auth.uid(), cancelled_at = now()
  WHERE id = _order.id;

  RETURN _order.id;
END;
$function$;

REVOKE ALL ON FUNCTION public.gold_create_workshop_order(uuid, uuid, text, date, date, text, numeric, jsonb, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_send_workshop_order(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_return_workshop_items(uuid, jsonb) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_cancel_workshop_order(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.gold_create_workshop_order(uuid, uuid, text, date, date, text, numeric, jsonb, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_send_workshop_order(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_return_workshop_items(uuid, jsonb) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_cancel_workshop_order(uuid) TO authenticated, service_role;

COMMENT ON TABLE public.gold_workshop_orders IS 'Branch-scoped workshop job orders. Gold custody and service charges post to the partner ledgers.';
COMMENT ON TABLE public.gold_workshop_order_lines IS 'Item snapshots and actual returned weights for workshop custody tracking.';
