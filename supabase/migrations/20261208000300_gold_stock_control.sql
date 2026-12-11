-- Falcon Gold stock control: immutable ledger, approved transfers and counted adjustments.
-- Additive migration. It never deletes or rewrites existing ERP data.

CREATE SEQUENCE IF NOT EXISTS public.gold_stock_transfer_number_seq;
CREATE SEQUENCE IF NOT EXISTS public.gold_stock_adjustment_number_seq;

ALTER TABLE public.gold_stock_movements
  ADD COLUMN IF NOT EXISTS location_id uuid REFERENCES public.gold_locations(id) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS related_location_id uuid REFERENCES public.gold_locations(id) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS item_code_snapshot text,
  ADD COLUMN IF NOT EXISTS item_name_snapshot text,
  ADD COLUMN IF NOT EXISTS gross_weight_delta numeric(18,3) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS stone_weight_delta numeric(18,3) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS net_weight_delta numeric(18,3)
    GENERATED ALWAYS AS (CASE WHEN direction = 'in' THEN gross_weight - stone_weight ELSE -(gross_weight - stone_weight) END) STORED;

CREATE INDEX IF NOT EXISTS gold_stock_movements_branch_location_date_idx
  ON public.gold_stock_movements (branch_id, location_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.gold_stock_transfers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  transfer_number text NOT NULL UNIQUE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  destination_branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  source_location_id uuid REFERENCES public.gold_locations(id) ON DELETE RESTRICT,
  destination_location_id uuid REFERENCES public.gold_locations(id) ON DELETE RESTRICT,
  status text NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft', 'approved', 'cancelled')),
  notes text,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  approved_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  approved_at timestamptz,
  cancelled_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  cancelled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (
    branch_id <> destination_branch_id
    OR source_location_id IS DISTINCT FROM destination_location_id
  )
);

CREATE INDEX IF NOT EXISTS gold_stock_transfers_source_date_idx
  ON public.gold_stock_transfers (branch_id, created_at DESC);
CREATE INDEX IF NOT EXISTS gold_stock_transfers_destination_date_idx
  ON public.gold_stock_transfers (destination_branch_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.gold_stock_transfer_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  transfer_id uuid NOT NULL REFERENCES public.gold_stock_transfers(id) ON DELETE RESTRICT,
  item_id uuid NOT NULL REFERENCES public.gold_items(id) ON DELETE RESTRICT,
  item_code text NOT NULL,
  item_name text NOT NULL,
  barcode text,
  karat_id uuid NOT NULL REFERENCES public.gold_karats(id) ON DELETE RESTRICT,
  gross_weight numeric(18,3) NOT NULL CHECK (gross_weight > 0),
  stone_weight numeric(18,3) NOT NULL DEFAULT 0
    CHECK (stone_weight >= 0 AND stone_weight <= gross_weight),
  item_status text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (transfer_id, item_id)
);

CREATE INDEX IF NOT EXISTS gold_stock_transfer_lines_transfer_idx
  ON public.gold_stock_transfer_lines (transfer_id);

CREATE SEQUENCE IF NOT EXISTS public.gold_stock_adjustment_number_seq;

CREATE TABLE IF NOT EXISTS public.gold_stock_adjustments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  adjustment_number text NOT NULL UNIQUE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  location_id uuid REFERENCES public.gold_locations(id) ON DELETE RESTRICT,
  reason text NOT NULL,
  notes text,
  status text NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft', 'approved', 'cancelled')),
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  approved_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  approved_at timestamptz,
  cancelled_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  cancelled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS gold_stock_adjustments_branch_date_idx
  ON public.gold_stock_adjustments (branch_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.gold_stock_adjustment_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  adjustment_id uuid NOT NULL REFERENCES public.gold_stock_adjustments(id) ON DELETE RESTRICT,
  item_id uuid NOT NULL REFERENCES public.gold_items(id) ON DELETE RESTRICT,
  item_code text NOT NULL,
  item_name text NOT NULL,
  karat_id uuid NOT NULL REFERENCES public.gold_karats(id) ON DELETE RESTRICT,
  location_id uuid REFERENCES public.gold_locations(id) ON DELETE RESTRICT,
  system_gross_weight numeric(18,3) NOT NULL CHECK (system_gross_weight > 0),
  system_stone_weight numeric(18,3) NOT NULL CHECK (system_stone_weight >= 0 AND system_stone_weight <= system_gross_weight),
  counted_gross_weight numeric(18,3) NOT NULL CHECK (counted_gross_weight > 0),
  counted_stone_weight numeric(18,3) NOT NULL CHECK (counted_stone_weight >= 0 AND counted_stone_weight <= counted_gross_weight),
  system_net_weight numeric(18,3)
    GENERATED ALWAYS AS (system_gross_weight - system_stone_weight) STORED,
  counted_net_weight numeric(18,3)
    GENERATED ALWAYS AS (counted_gross_weight - counted_stone_weight) STORED,
  net_difference numeric(18,3)
    GENERATED ALWAYS AS ((counted_gross_weight - counted_stone_weight) - (system_gross_weight - system_stone_weight)) STORED,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (adjustment_id, item_id)
);

CREATE INDEX IF NOT EXISTS gold_stock_adjustment_lines_adjustment_idx
  ON public.gold_stock_adjustment_lines (adjustment_id);

-- Keep item opening movements connected to their physical storage location.
CREATE OR REPLACE FUNCTION public.gold_create_item(
  _branch_id uuid,
  _location_id uuid,
  _item_code text,
  _barcode text,
  _name text,
  _item_type text,
  _item_condition text,
  _karat_id uuid,
  _gross_weight numeric,
  _stone_weight numeric,
  _labor_mode text,
  _labor_value numeric,
  _purchase_cost numeric,
  _currency_code text,
  _image_url text,
  _description text,
  _notes text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _item_id uuid;
  _normalized_code text;
  _normalized_barcode text;
  _normalized_currency text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;

  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], _branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إضافة قطع ذهبية لهذا الفرع.' USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.branches b WHERE b.id = _branch_id AND b.is_active = true) THEN
    RAISE EXCEPTION 'الفرع غير موجود أو غير نشط.' USING ERRCODE = '23503';
  END IF;

  IF _location_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.gold_locations gl
    WHERE gl.id = _location_id AND gl.branch_id = _branch_id AND gl.is_active = true
  ) THEN
    RAISE EXCEPTION 'موقع التخزين غير تابع للفرع المحدد أو غير نشط.' USING ERRCODE = '23503';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.gold_karats gk WHERE gk.id = _karat_id AND gk.is_active = true) THEN
    RAISE EXCEPTION 'عيار الذهب غير موجود أو غير نشط.' USING ERRCODE = '23503';
  END IF;

  _normalized_code := NULLIF(btrim(_item_code), '');
  _normalized_barcode := NULLIF(btrim(_barcode), '');
  _normalized_currency := upper(btrim(_currency_code));

  IF _normalized_code IS NULL OR char_length(_normalized_code) > 60 THEN
    RAISE EXCEPTION 'رمز القطعة مطلوب وبحد أقصى 60 حرفاً.' USING ERRCODE = '22023';
  END IF;
  IF NULLIF(btrim(_name), '') IS NULL OR char_length(btrim(_name)) > 180 THEN
    RAISE EXCEPTION 'اسم القطعة مطلوب وبحد أقصى 180 حرفاً.' USING ERRCODE = '22023';
  END IF;
  IF _gross_weight IS NULL OR _gross_weight <= 0 OR _gross_weight <> round(_gross_weight, 3) THEN
    RAISE EXCEPTION 'الوزن الإجمالي يجب أن يكون أكبر من صفر وبحد أقصى ثلاث منازل عشرية.' USING ERRCODE = '22023';
  END IF;
  IF _stone_weight IS NULL OR _stone_weight < 0 OR _stone_weight <> round(_stone_weight, 3) OR _stone_weight > _gross_weight THEN
    RAISE EXCEPTION 'وزن الأحجار غير صحيح ولا يمكن أن يتجاوز الوزن الإجمالي.' USING ERRCODE = '22023';
  END IF;
  IF _labor_value IS NULL OR _labor_value < 0 OR _labor_value <> round(_labor_value, 4) THEN
    RAISE EXCEPTION 'قيمة المصنعية غير صحيحة.' USING ERRCODE = '22023';
  END IF;
  IF _purchase_cost IS NULL OR _purchase_cost < 0 OR _purchase_cost <> round(_purchase_cost, 2) THEN
    RAISE EXCEPTION 'تكلفة الشراء غير صحيحة.' USING ERRCODE = '22023';
  END IF;
  IF _normalized_currency IS NULL OR char_length(_normalized_currency) <> 3 OR _normalized_currency !~ '^[A-Z][A-Z][A-Z]$' THEN
    RAISE EXCEPTION 'رمز العملة يجب أن يتكون من ثلاثة أحرف.' USING ERRCODE = '22023';
  END IF;
  IF _normalized_barcode IS NOT NULL AND char_length(_normalized_barcode) > 100 THEN
    RAISE EXCEPTION 'الباركود يتجاوز الطول المسموح.' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.gold_items (
    branch_id, location_id, item_code, barcode, name, item_type,
    item_condition, karat_id, gross_weight, stone_weight,
    labor_mode, labor_value, purchase_cost, currency_code,
    image_url, description, notes, status, created_by, updated_by
  )
  VALUES (
    _branch_id, _location_id, _normalized_code, _normalized_barcode,
    btrim(_name), _item_type, _item_condition, _karat_id,
    _gross_weight, _stone_weight, _labor_mode, _labor_value,
    _purchase_cost, _normalized_currency, NULLIF(btrim(_image_url), ''),
    NULLIF(btrim(_description), ''), NULLIF(btrim(_notes), ''),
    'available', auth.uid(), auth.uid()
  )
  RETURNING id INTO _item_id;

  INSERT INTO public.gold_stock_movements (
    branch_id, location_id, item_id, item_code_snapshot, item_name_snapshot,
    karat_id, movement_type, direction, gross_weight, stone_weight,
    reference_type, reference_id, notes, created_by
  )
  VALUES (
    _branch_id, _location_id, _item_id, _normalized_code, btrim(_name),
    _karat_id, 'opening', 'in', _gross_weight, _stone_weight, 'gold_item', _item_id,
    'رصيد افتتاحي ناتج عن إنشاء قطعة ذهبية', auth.uid()
  );

  RETURN _item_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.gold_create_item(
  uuid, uuid, text, text, text, text, text, uuid,
  numeric, numeric, text, numeric, numeric, text, text, text, text
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.gold_create_item(
  uuid, uuid, text, text, text, text, text, uuid,
  numeric, numeric, text, numeric, numeric, text, text, text, text
) TO authenticated, service_role;

-- Create a transfer draft. No item or balance changes occur until approval.
CREATE OR REPLACE FUNCTION public.gold_create_stock_transfer(
  _source_branch_id uuid,
  _destination_branch_id uuid,
  _source_location_id uuid,
  _destination_location_id uuid,
  _item_ids uuid[],
  _notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _transfer_id uuid;
  _found_count integer;
  _transfer_number text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  IF _item_ids IS NULL OR cardinality(_item_ids) = 0 THEN
    RAISE EXCEPTION 'اختر قطعة واحدة على الأقل للتحويل.' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(_item_ids) AS x(item_id) GROUP BY x.item_id HAVING count(*) > 1) THEN
    RAISE EXCEPTION 'توجد قطع مكررة في طلب التحويل.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], _source_branch_id)
     OR NOT public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], _destination_branch_id) THEN
    RAISE EXCEPTION 'تحتاج إلى صلاحية المخزون في فرعي المصدر والوجهة.' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.branches WHERE id = _source_branch_id AND is_active)
     OR NOT EXISTS (SELECT 1 FROM public.branches WHERE id = _destination_branch_id AND is_active) THEN
    RAISE EXCEPTION 'فرع المصدر أو الوجهة غير نشط.' USING ERRCODE = '23503';
  END IF;
  IF _source_location_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.gold_locations
    WHERE id = _source_location_id AND branch_id = _source_branch_id AND is_active
  ) THEN
    RAISE EXCEPTION 'موقع المصدر غير تابع للفرع أو غير نشط.' USING ERRCODE = '23503';
  END IF;
  IF _destination_location_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.gold_locations
    WHERE id = _destination_location_id AND branch_id = _destination_branch_id AND is_active
  ) THEN
    RAISE EXCEPTION 'موقع الوجهة غير تابع للفرع أو غير نشط.' USING ERRCODE = '23503';
  END IF;
  IF _source_branch_id = _destination_branch_id
     AND _source_location_id IS NOT DISTINCT FROM _destination_location_id THEN
    RAISE EXCEPTION 'اختر موقع وجهة مختلفاً عن موقع المصدر.' USING ERRCODE = '22023';
  END IF;

  PERFORM i.id
  FROM public.gold_items i
  WHERE i.id = ANY (_item_ids)
  ORDER BY i.id
  FOR UPDATE;

  SELECT count(*) INTO _found_count
  FROM public.gold_items i
  WHERE i.id = ANY (_item_ids)
    AND i.branch_id = _source_branch_id
    AND i.location_id IS NOT DISTINCT FROM _source_location_id
    AND i.status = 'available';

  IF _found_count <> cardinality(_item_ids) THEN
    RAISE EXCEPTION 'بعض القطع لم تعد متاحة في موقع المصدر المحدد.' USING ERRCODE = '22023';
  END IF;

  _transfer_number := 'GT-' || to_char(clock_timestamp(), 'YYYYMMDD') || '-' ||
    lpad(nextval('public.gold_stock_transfer_number_seq')::text, 6, '0');

  INSERT INTO public.gold_stock_transfers (
    transfer_number, branch_id, destination_branch_id,
    source_location_id, destination_location_id, notes, created_by
  )
  VALUES (
    _transfer_number, _source_branch_id, _destination_branch_id,
    _source_location_id, _destination_location_id, NULLIF(btrim(_notes), ''), auth.uid()
  )
  RETURNING id INTO _transfer_id;

  INSERT INTO public.gold_stock_transfer_lines (
    branch_id, transfer_id, item_id, item_code, item_name, barcode,
    karat_id, gross_weight, stone_weight, item_status
  )
  SELECT
    i.branch_id, _transfer_id, i.id, i.item_code, i.name, i.barcode,
    i.karat_id, i.gross_weight, i.stone_weight, i.status
  FROM public.gold_items i
  WHERE i.id = ANY (_item_ids);

  RETURN _transfer_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_approve_stock_transfer(_transfer_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _transfer public.gold_stock_transfers%ROWTYPE;
  _line public.gold_stock_transfer_lines%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _transfer
  FROM public.gold_stock_transfers
  WHERE id = _transfer_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'مستند التحويل غير موجود.' USING ERRCODE = 'P0002';
  END IF;
  IF _transfer.status <> 'draft' THEN
    RAISE EXCEPTION 'لا يمكن اعتماد هذا التحويل؛ حالته الحالية ليست مسودة.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], _transfer.branch_id)
     OR NOT public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], _transfer.destination_branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية اعتماد التحويل في فرعي المصدر والوجهة.' USING ERRCODE = '42501';
  END IF;

  PERFORM i.id
  FROM public.gold_items i
  JOIN public.gold_stock_transfer_lines l ON l.item_id = i.id
  WHERE l.transfer_id = _transfer.id
  ORDER BY i.id
  FOR UPDATE OF i;

  IF NOT EXISTS (SELECT 1 FROM public.gold_stock_transfer_lines WHERE transfer_id = _transfer.id) THEN
    RAISE EXCEPTION 'مستند التحويل لا يحتوي على قطع.' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.gold_stock_transfer_lines l
    LEFT JOIN public.gold_items i ON i.id = l.item_id
    WHERE l.transfer_id = _transfer.id
      AND (
        i.id IS NULL
        OR i.branch_id <> _transfer.branch_id
        OR i.location_id IS DISTINCT FROM _transfer.source_location_id
        OR i.status <> 'available'
        OR i.gross_weight <> l.gross_weight
        OR i.stone_weight <> l.stone_weight
      )
  ) THEN
    RAISE EXCEPTION 'تغيرت بيانات قطعة أو موقعها بعد إنشاء المسودة؛ ألغِ المستند وأنشئ تحويلاً جديداً.' USING ERRCODE = '22023';
  END IF;

  IF _transfer.branch_id <> _transfer.destination_branch_id AND EXISTS (
    SELECT 1
    FROM public.gold_stock_transfer_lines l
    JOIN public.gold_items source_item ON source_item.id = l.item_id
    JOIN public.gold_items destination_item
      ON destination_item.branch_id = _transfer.destination_branch_id
     AND destination_item.id <> source_item.id
     AND (
       destination_item.item_code = source_item.item_code
       OR (source_item.barcode IS NOT NULL AND destination_item.barcode = source_item.barcode)
     )
    WHERE l.transfer_id = _transfer.id
  ) THEN
    RAISE EXCEPTION 'يوجد تعارض في رمز قطعة أو باركود داخل فرع الوجهة.' USING ERRCODE = '23505';
  END IF;

  FOR _line IN
    SELECT * FROM public.gold_stock_transfer_lines
    WHERE transfer_id = _transfer.id
    ORDER BY item_id
  LOOP
    INSERT INTO public.gold_stock_movements (
      branch_id, related_branch_id, location_id, related_location_id,
      item_id, item_code_snapshot, item_name_snapshot, karat_id,
      movement_type, direction, gross_weight, stone_weight,
      reference_type, reference_id, notes, created_by
    )
    VALUES (
      _transfer.branch_id, _transfer.destination_branch_id,
      _transfer.source_location_id, _transfer.destination_location_id,
      _line.item_id, _line.item_code, _line.item_name, _line.karat_id, 'transfer_out', 'out',
      _line.gross_weight, _line.stone_weight,
      'stock_transfer', _transfer.id,
      'خروج بموجب التحويل ' || _transfer.transfer_number, auth.uid()
    );

    INSERT INTO public.gold_stock_movements (
      branch_id, related_branch_id, location_id, related_location_id,
      item_id, item_code_snapshot, item_name_snapshot, karat_id,
      movement_type, direction, gross_weight, stone_weight,
      reference_type, reference_id, notes, created_by
    )
    VALUES (
      _transfer.destination_branch_id, _transfer.branch_id,
      _transfer.destination_location_id, _transfer.source_location_id,
      _line.item_id, _line.item_code, _line.item_name, _line.karat_id, 'transfer_in', 'in',
      _line.gross_weight, _line.stone_weight,
      'stock_transfer', _transfer.id,
      'دخول بموجب التحويل ' || _transfer.transfer_number, auth.uid()
    );

    UPDATE public.gold_items
    SET branch_id = _transfer.destination_branch_id,
        location_id = _transfer.destination_location_id,
        updated_by = auth.uid()
    WHERE id = _line.item_id;
  END LOOP;

  UPDATE public.gold_stock_transfers
  SET status = 'approved', approved_by = auth.uid(), approved_at = now()
  WHERE id = _transfer.id;

  RETURN _transfer.id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_cancel_stock_transfer(_transfer_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _transfer public.gold_stock_transfers%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _transfer FROM public.gold_stock_transfers WHERE id = _transfer_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'مستند التحويل غير موجود.' USING ERRCODE = 'P0002';
  END IF;
  IF _transfer.status <> 'draft' THEN
    RAISE EXCEPTION 'يمكن إلغاء مسودة التحويل فقط.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], _transfer.branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إلغاء هذا التحويل.' USING ERRCODE = '42501';
  END IF;
  UPDATE public.gold_stock_transfers
  SET status = 'cancelled', cancelled_by = auth.uid(), cancelled_at = now()
  WHERE id = _transfer.id;
  RETURN _transfer.id;
END;
$function$;

-- Create a counted adjustment draft with exact system snapshots. It does not change stock.
CREATE OR REPLACE FUNCTION public.gold_create_stock_adjustment(
  _branch_id uuid,
  _location_id uuid,
  _items jsonb,
  _reason text,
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
  _entry jsonb;
  _item_id uuid;
  _counted_gross numeric;
  _counted_stone numeric;
  _item public.gold_items%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  IF _items IS NULL OR jsonb_typeof(_items) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'بيانات محضر الجرد يجب أن تكون قائمة قطع صحيحة.' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(_items) = 0 THEN
    RAISE EXCEPTION 'أضف قطعة واحدة على الأقل إلى محضر الجرد.' USING ERRCODE = '22023';
  END IF;
  IF NULLIF(btrim(_reason), '') IS NULL OR char_length(btrim(_reason)) > 300 THEN
    RAISE EXCEPTION 'سبب التسوية مطلوب وبحد أقصى 300 حرف.' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements(_items) AS x(value)
    GROUP BY x.value ->> 'item_id'
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'توجد قطعة مكررة في محضر الجرد.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], _branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إنشاء تسوية لهذا الفرع.' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.branches WHERE id = _branch_id AND is_active) THEN
    RAISE EXCEPTION 'الفرع غير موجود أو غير نشط.' USING ERRCODE = '23503';
  END IF;
  IF _location_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.gold_locations
    WHERE id = _location_id AND branch_id = _branch_id AND is_active
  ) THEN
    RAISE EXCEPTION 'موقع الجرد غير تابع للفرع أو غير نشط.' USING ERRCODE = '23503';
  END IF;

  _adjustment_number := 'GA-' || to_char(clock_timestamp(), 'YYYYMMDD') || '-' ||
    lpad(nextval('public.gold_stock_adjustment_number_seq')::text, 6, '0');

  INSERT INTO public.gold_stock_adjustments (
    adjustment_number, branch_id, location_id, reason, notes, created_by
  )
  VALUES (
    _adjustment_number, _branch_id, _location_id, btrim(_reason),
    NULLIF(btrim(_notes), ''), auth.uid()
  )
  RETURNING id INTO _adjustment_id;

  FOR _entry IN SELECT value FROM jsonb_array_elements(_items) AS x(value)
  LOOP
    _item_id := NULLIF(_entry ->> 'item_id', '')::uuid;
    _counted_gross := NULLIF(_entry ->> 'gross_weight', '')::numeric;
    _counted_stone := COALESCE(NULLIF(_entry ->> 'stone_weight', '')::numeric, 0);

    IF _item_id IS NULL OR _counted_gross IS NULL THEN
      RAISE EXCEPTION 'بيانات القطعة أو الوزن الفعلي غير مكتملة.' USING ERRCODE = '22023';
    END IF;
    IF _counted_gross <= 0 OR _counted_gross <> round(_counted_gross, 3)
       OR _counted_stone < 0 OR _counted_stone <> round(_counted_stone, 3)
       OR _counted_stone > _counted_gross
       OR (_counted_gross - _counted_stone) <= 0 THEN
      RAISE EXCEPTION 'الأوزان الفعلية غير صحيحة؛ تحقق من الوزن الإجمالي والأحجار.' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO _item
    FROM public.gold_items
    WHERE id = _item_id
    FOR UPDATE;
    IF NOT FOUND OR _item.branch_id <> _branch_id
       OR _item.location_id IS DISTINCT FROM _location_id
       OR _item.status <> 'available' THEN
      RAISE EXCEPTION 'القطعة غير متاحة في فرع وموقع محضر الجرد المحددين.' USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.gold_stock_adjustment_lines (
      branch_id, adjustment_id, item_id, item_code, item_name, karat_id, location_id,
      system_gross_weight, system_stone_weight, counted_gross_weight, counted_stone_weight
    )
    VALUES (
      _branch_id, _adjustment_id, _item.id, _item.item_code, _item.name, _item.karat_id, _item.location_id,
      _item.gross_weight, _item.stone_weight, _counted_gross, _counted_stone
    );
  END LOOP;

  RETURN _adjustment_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_approve_stock_adjustment(_adjustment_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _adjustment public.gold_stock_adjustments%ROWTYPE;
  _line public.gold_stock_adjustment_lines%ROWTYPE;
  _direction text;
  _delta numeric(18,3);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _adjustment
  FROM public.gold_stock_adjustments
  WHERE id = _adjustment_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'محضر الجرد غير موجود.' USING ERRCODE = 'P0002';
  END IF;
  IF _adjustment.status <> 'draft' THEN
    RAISE EXCEPTION 'لا يمكن اعتماد محضر الجرد؛ حالته الحالية ليست مسودة.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager']::text[], _adjustment.branch_id) THEN
    RAISE EXCEPTION 'اعتماد فروقات الجرد يتطلب صلاحية مالك أو مدير.' USING ERRCODE = '42501';
  END IF;
  IF _adjustment.created_by = auth.uid()
     AND NOT public.gold_has_role(ARRAY['owner']::text[], _adjustment.branch_id) THEN
    RAISE EXCEPTION 'يجب أن يعتمد محضر الجرد مستخدم آخر غير منشئه.' USING ERRCODE = '42501';
  END IF;

  PERFORM i.id
  FROM public.gold_items i
  JOIN public.gold_stock_adjustment_lines l ON l.item_id = i.id
  WHERE l.adjustment_id = _adjustment.id
  ORDER BY i.id
  FOR UPDATE OF i;

  IF NOT EXISTS (SELECT 1 FROM public.gold_stock_adjustment_lines WHERE adjustment_id = _adjustment.id) THEN
    RAISE EXCEPTION 'محضر الجرد لا يحتوي على قطع.' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM public.gold_stock_adjustment_lines l
    LEFT JOIN public.gold_items i ON i.id = l.item_id
    WHERE l.adjustment_id = _adjustment.id
      AND (
        i.id IS NULL
        OR i.branch_id <> _adjustment.branch_id
        OR i.location_id IS DISTINCT FROM _adjustment.location_id
        OR i.status <> 'available'
        OR i.gross_weight <> l.system_gross_weight
        OR i.stone_weight <> l.system_stone_weight
      )
  ) THEN
    RAISE EXCEPTION 'تغير رصيد قطعة منذ إنشاء محضر الجرد؛ ألغِ المحضر وأنشئه من جديد.' USING ERRCODE = '22023';
  END IF;

  FOR _line IN
    SELECT * FROM public.gold_stock_adjustment_lines
    WHERE adjustment_id = _adjustment.id
    ORDER BY item_id
  LOOP
    IF _line.system_gross_weight <> _line.counted_gross_weight
       OR _line.system_stone_weight <> _line.counted_stone_weight THEN
      _delta := _line.net_difference;
      _direction := CASE WHEN _delta < 0 THEN 'out' ELSE 'in' END;

      INSERT INTO public.gold_stock_movements (
        branch_id, location_id, item_id, item_code_snapshot, item_name_snapshot,
        karat_id, movement_type, direction, gross_weight, stone_weight,
        gross_weight_delta, stone_weight_delta, reference_type, reference_id, notes, created_by
      )
      VALUES (
        _adjustment.branch_id, _line.location_id, _line.item_id, _line.item_code, _line.item_name, _line.karat_id,
        'adjustment', _direction, abs(_delta), 0,
        _line.counted_gross_weight - _line.system_gross_weight,
        _line.counted_stone_weight - _line.system_stone_weight,
        'stock_adjustment', _adjustment.id,
        'تسوية جرد ' || _adjustment.adjustment_number || ' — ' || _adjustment.reason,
        auth.uid()
      );

      UPDATE public.gold_items
      SET gross_weight = _line.counted_gross_weight,
          stone_weight = _line.counted_stone_weight,
          updated_by = auth.uid()
      WHERE id = _line.item_id;
    END IF;
  END LOOP;

  UPDATE public.gold_stock_adjustments
  SET status = 'approved', approved_by = auth.uid(), approved_at = now()
  WHERE id = _adjustment.id;

  RETURN _adjustment.id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_cancel_stock_adjustment(_adjustment_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _adjustment public.gold_stock_adjustments%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _adjustment
  FROM public.gold_stock_adjustments
  WHERE id = _adjustment_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'محضر الجرد غير موجود.' USING ERRCODE = 'P0002';
  END IF;
  IF _adjustment.status <> 'draft' THEN
    RAISE EXCEPTION 'يمكن إلغاء مسودة الجرد فقط.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], _adjustment.branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إلغاء محضر الجرد.' USING ERRCODE = '42501';
  END IF;
  UPDATE public.gold_stock_adjustments
  SET status = 'cancelled', cancelled_by = auth.uid(), cancelled_at = now()
  WHERE id = _adjustment.id;
  RETURN _adjustment.id;
END;
$function$;

-- Keep documents and their line snapshots auditable.
DROP TRIGGER IF EXISTS trg_gold_stock_transfers_updated ON public.gold_stock_transfers;
CREATE TRIGGER trg_gold_stock_transfers_updated
  BEFORE UPDATE ON public.gold_stock_transfers
  FOR EACH ROW EXECUTE FUNCTION public.gold_set_updated_at();
DROP TRIGGER IF EXISTS trg_gold_stock_adjustments_updated ON public.gold_stock_adjustments;
CREATE TRIGGER trg_gold_stock_adjustments_updated
  BEFORE UPDATE ON public.gold_stock_adjustments
  FOR EACH ROW EXECUTE FUNCTION public.gold_set_updated_at();

DROP TRIGGER IF EXISTS trg_gold_stock_transfers_audit ON public.gold_stock_transfers;
CREATE TRIGGER trg_gold_stock_transfers_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_stock_transfers
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_stock_transfer_lines_audit ON public.gold_stock_transfer_lines;
CREATE TRIGGER trg_gold_stock_transfer_lines_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_stock_transfer_lines
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_stock_adjustments_audit ON public.gold_stock_adjustments;
CREATE TRIGGER trg_gold_stock_adjustments_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_stock_adjustments
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_stock_adjustment_lines_audit ON public.gold_stock_adjustment_lines;
CREATE TRIGGER trg_gold_stock_adjustment_lines_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_stock_adjustment_lines
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();

ALTER TABLE public.gold_stock_transfers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_stock_transfer_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_stock_adjustments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_stock_adjustment_lines ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS gold_stock_transfers_read ON public.gold_stock_transfers;
CREATE POLICY gold_stock_transfers_read ON public.gold_stock_transfers
  FOR SELECT TO authenticated
  USING (
    public.gold_has_access(branch_id)
    OR public.gold_has_access(destination_branch_id)
  );
DROP POLICY IF EXISTS gold_stock_transfer_lines_read ON public.gold_stock_transfer_lines;
CREATE POLICY gold_stock_transfer_lines_read ON public.gold_stock_transfer_lines
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.gold_stock_transfers t
      WHERE t.id = transfer_id
        AND (public.gold_has_access(t.branch_id) OR public.gold_has_access(t.destination_branch_id))
    )
  );
DROP POLICY IF EXISTS gold_stock_adjustments_read ON public.gold_stock_adjustments;
CREATE POLICY gold_stock_adjustments_read ON public.gold_stock_adjustments
  FOR SELECT TO authenticated
  USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_stock_adjustment_lines_read ON public.gold_stock_adjustment_lines;
CREATE POLICY gold_stock_adjustment_lines_read ON public.gold_stock_adjustment_lines
  FOR SELECT TO authenticated
  USING (public.gold_has_access(branch_id));

GRANT SELECT ON public.gold_stock_transfers TO authenticated;
GRANT SELECT ON public.gold_stock_transfer_lines TO authenticated;
GRANT SELECT ON public.gold_stock_adjustments TO authenticated;
GRANT SELECT ON public.gold_stock_adjustment_lines TO authenticated;

GRANT ALL ON public.gold_stock_transfers TO service_role;
GRANT ALL ON public.gold_stock_transfer_lines TO service_role;
GRANT ALL ON public.gold_stock_adjustments TO service_role;
GRANT ALL ON public.gold_stock_adjustment_lines TO service_role;
GRANT ALL ON SEQUENCE public.gold_stock_transfer_number_seq TO service_role;
GRANT ALL ON SEQUENCE public.gold_stock_adjustment_number_seq TO service_role;

REVOKE ALL ON FUNCTION public.gold_create_stock_transfer(uuid, uuid, uuid, uuid, uuid[], text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_approve_stock_transfer(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_cancel_stock_transfer(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_create_stock_adjustment(uuid, uuid, jsonb, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_approve_stock_adjustment(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_cancel_stock_adjustment(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.gold_create_stock_transfer(uuid, uuid, uuid, uuid, uuid[], text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_approve_stock_transfer(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_cancel_stock_transfer(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_create_stock_adjustment(uuid, uuid, jsonb, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_approve_stock_adjustment(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_cancel_stock_adjustment(uuid) TO authenticated, service_role;

COMMENT ON TABLE public.gold_stock_transfers IS 'Draft and approved inter-location or inter-branch transfers. Approval writes paired immutable stock movements.';
COMMENT ON TABLE public.gold_stock_adjustments IS 'Counted stock adjustments. Approval snapshots the variance, updates item weights and writes a ledger movement atomically.';
