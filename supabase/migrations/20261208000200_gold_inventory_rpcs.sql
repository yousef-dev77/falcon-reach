-- Falcon Gold inventory transaction services.
-- Additive and safe to apply after 20261208000100_gold_foundation.sql.

-- Branch-scoped gold assignments must never become global permissions.
CREATE OR REPLACE FUNCTION public.gold_has_role(
  _roles text[],
  _branch_id uuid DEFAULT NULL
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $function$
  SELECT CASE
    WHEN auth.uid() IS NULL THEN false
    WHEN public.has_role(auth.uid(), 'admin') THEN true
    ELSE EXISTS (
      SELECT 1
      FROM public.gold_user_access gua
      WHERE gua.user_id = auth.uid()
        AND gua.is_active
        AND gua.access_role = ANY (_roles)
        AND (
          (
            _branch_id IS NULL
            AND gua.branch_id IS NULL
            AND EXISTS (
              SELECT 1
              FROM public.user_branch_assignments uba
              WHERE uba.user_id = auth.uid()
            )
          )
          OR (
            _branch_id IS NOT NULL
            AND (gua.branch_id IS NULL OR gua.branch_id = _branch_id)
            AND EXISTS (
              SELECT 1
              FROM public.user_branch_assignments uba
              WHERE uba.user_id = auth.uid()
                AND uba.branch_id = _branch_id
            )
          )
        )
    )
  END;
$function$;

-- Login check: a branch-scoped gold user may enter the module, but this does
-- not grant global branch data access. Table RLS checks the exact branch.
CREATE OR REPLACE FUNCTION public.gold_has_access(_branch_id uuid DEFAULT NULL)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $function$
  SELECT CASE
    WHEN auth.uid() IS NULL THEN false
    WHEN public.has_role(auth.uid(), 'admin') THEN true
    WHEN _branch_id IS NOT NULL THEN public.gold_has_role(
      ARRAY['owner', 'manager', 'accountant', 'sales', 'inventory', 'cashier', 'workshop', 'service']::text[],
      _branch_id
    )
    ELSE EXISTS (
      SELECT 1
      FROM public.gold_user_access gua
      WHERE gua.user_id = auth.uid()
        AND gua.is_active
        AND (
          (
            gua.branch_id IS NULL
            AND EXISTS (
              SELECT 1
              FROM public.user_branch_assignments uba
              WHERE uba.user_id = auth.uid()
            )
          )
          OR EXISTS (
            SELECT 1
            FROM public.user_branch_assignments uba
            WHERE uba.user_id = auth.uid()
              AND uba.branch_id = gua.branch_id
          )
        )
    )
  END;
$function$;

REVOKE ALL ON FUNCTION public.gold_has_role(text[], uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.gold_has_access(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.gold_has_role(text[], uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_has_access(uuid) TO authenticated, service_role;

-- A gold item and its opening stock-ledger movement are created atomically.
-- Browser clients cannot insert or update gold_items directly.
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

  IF NOT EXISTS (
    SELECT 1 FROM public.branches b
    WHERE b.id = _branch_id AND b.is_active = true
  ) THEN
    RAISE EXCEPTION 'الفرع غير موجود أو غير نشط.' USING ERRCODE = '23503';
  END IF;

  IF _location_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.gold_locations gl
    WHERE gl.id = _location_id
      AND gl.branch_id = _branch_id
      AND gl.is_active = true
  ) THEN
    RAISE EXCEPTION 'موقع التخزين غير تابع للفرع المحدد أو غير نشط.' USING ERRCODE = '23503';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.gold_karats gk
    WHERE gk.id = _karat_id AND gk.is_active = true
  ) THEN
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
  IF _stone_weight IS NULL OR _stone_weight < 0
    OR _stone_weight <> round(_stone_weight, 3)
    OR _stone_weight > _gross_weight THEN
    RAISE EXCEPTION 'وزن الأحجار غير صحيح ولا يمكن أن يتجاوز الوزن الإجمالي.' USING ERRCODE = '22023';
  END IF;
  IF _labor_value IS NULL OR _labor_value < 0 OR _labor_value <> round(_labor_value, 4) THEN
    RAISE EXCEPTION 'قيمة المصنعية غير صحيحة.' USING ERRCODE = '22023';
  END IF;
  IF _purchase_cost IS NULL OR _purchase_cost < 0 OR _purchase_cost <> round(_purchase_cost, 2) THEN
    RAISE EXCEPTION 'تكلفة الشراء غير صحيحة.' USING ERRCODE = '22023';
  END IF;
  IF _normalized_currency IS NULL OR char_length(_normalized_currency) <> 3 OR _normalized_currency !~ '^[A-Z][A-Z][A-Z]' THEN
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
    branch_id, item_id, karat_id, movement_type, direction,
    gross_weight, stone_weight, reference_type, reference_id,
    notes, created_by
  )
  VALUES (
    _branch_id, _item_id, _karat_id, 'opening', 'in',
    _gross_weight, _stone_weight, 'gold_item', _item_id,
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

COMMENT ON FUNCTION public.gold_create_item(
  uuid, uuid, text, text, text, text, text, uuid,
  numeric, numeric, text, numeric, numeric, text, text, text, text
) IS 'Creates a gold item and its opening stock movement in one database transaction.';
 THEN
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
    branch_id, item_id, karat_id, movement_type, direction,
    gross_weight, stone_weight, reference_type, reference_id,
    notes, created_by
  )
  VALUES (
    _branch_id, _item_id, _karat_id, 'opening', 'in',
    _gross_weight, _stone_weight, 'gold_item', _item_id,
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

COMMENT ON FUNCTION public.gold_create_item(
  uuid, uuid, text, text, text, text, text, uuid,
  numeric, numeric, text, numeric, numeric, text, text, text, text
) IS 'Creates a gold item and its opening stock movement in one database transaction.';
