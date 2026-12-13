-- Falcon Gold exchange/barter documents.
-- Customer-supplied gold is valued at the branch buy price; shop-issued items
-- are valued at the branch sell price. Cash difference is settled in full.

CREATE SEQUENCE IF NOT EXISTS public.gold_exchange_number_seq;
CREATE SEQUENCE IF NOT EXISTS public.gold_exchange_item_number_seq;

CREATE TABLE IF NOT EXISTS public.gold_exchanges (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  exchange_number text NOT NULL UNIQUE,
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  location_id uuid NOT NULL REFERENCES public.gold_locations(id) ON DELETE RESTRICT,
  customer_id uuid REFERENCES public.customers(id) ON DELETE RESTRICT,
  party_name text NOT NULL,
  exchange_date date NOT NULL DEFAULT CURRENT_DATE,
  currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'confirmed', 'cancelled')),
  incoming_subtotal numeric(18,2) NOT NULL DEFAULT 0 CHECK (incoming_subtotal >= 0),
  incoming_deduction_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (incoming_deduction_amount >= 0),
  incoming_total numeric(18,2) NOT NULL DEFAULT 0 CHECK (incoming_total >= 0),
  outgoing_subtotal numeric(18,2) NOT NULL DEFAULT 0 CHECK (outgoing_subtotal >= 0),
  outgoing_discount_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (outgoing_discount_amount >= 0),
  outgoing_tax_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (outgoing_tax_amount >= 0),
  outgoing_total numeric(18,2) NOT NULL DEFAULT 0 CHECK (outgoing_total >= 0),
  cash_difference numeric(18,2) NOT NULL DEFAULT 0,
  cash_direction text NOT NULL DEFAULT 'none' CHECK (cash_direction IN ('in', 'out', 'none')),
  cash_paid_amount numeric(18,2) NOT NULL DEFAULT 0 CHECK (cash_paid_amount >= 0),
  notes text,
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  confirmed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  confirmed_at timestamptz,
  cancelled_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  cancelled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (incoming_subtotal - incoming_deduction_amount = incoming_total),
  CHECK (outgoing_subtotal - outgoing_discount_amount + outgoing_tax_amount = outgoing_total),
  CHECK (cash_difference = outgoing_total - incoming_total),
  CHECK (
    (cash_difference = 0 AND cash_direction = 'none' AND cash_paid_amount = 0)
    OR (cash_difference > 0 AND cash_direction = 'in' AND cash_paid_amount = cash_difference)
    OR (cash_difference < 0 AND cash_direction = 'out' AND cash_paid_amount = -cash_difference)
  )
);

CREATE INDEX IF NOT EXISTS gold_exchanges_branch_date_idx
  ON public.gold_exchanges (branch_id, exchange_date DESC);
CREATE INDEX IF NOT EXISTS gold_exchanges_status_idx
  ON public.gold_exchanges (branch_id, status);

CREATE TABLE IF NOT EXISTS public.gold_exchange_party_identity (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  exchange_id uuid NOT NULL UNIQUE REFERENCES public.gold_exchanges(id) ON DELETE RESTRICT,
  id_type text NOT NULL CHECK (id_type IN ('national_id', 'passport', 'residence_id', 'other')),
  id_number text NOT NULL CHECK (char_length(btrim(id_number)) BETWEEN 4 AND 80),
  phone text,
  address text,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.gold_exchange_in_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  exchange_id uuid NOT NULL REFERENCES public.gold_exchanges(id) ON DELETE RESTRICT,
  line_number integer NOT NULL CHECK (line_number > 0),
  item_id uuid UNIQUE REFERENCES public.gold_items(id) ON DELETE RESTRICT,
  item_name_snapshot text NOT NULL,
  item_type text NOT NULL CHECK (item_type IN ('jewelry', 'scrap', 'bullion', 'coin')),
  item_condition text NOT NULL CHECK (item_condition IN ('new', 'used', 'scrap', 'investment')),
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
  UNIQUE (exchange_id, line_number),
  CHECK (deduction_amount < gold_amount)
);

CREATE INDEX IF NOT EXISTS gold_exchange_in_lines_exchange_idx
  ON public.gold_exchange_in_lines (exchange_id);

CREATE TABLE IF NOT EXISTS public.gold_exchange_out_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  exchange_id uuid NOT NULL REFERENCES public.gold_exchanges(id) ON DELETE RESTRICT,
  item_id uuid NOT NULL REFERENCES public.gold_items(id) ON DELETE RESTRICT,
  item_code_snapshot text NOT NULL,
  item_name_snapshot text NOT NULL,
  location_id uuid REFERENCES public.gold_locations(id) ON DELETE RESTRICT,
  karat_id uuid NOT NULL REFERENCES public.gold_karats(id) ON DELETE RESTRICT,
  karat_value smallint NOT NULL CHECK (karat_value BETWEEN 1 AND 24),
  gross_weight numeric(18,3) NOT NULL CHECK (gross_weight > 0),
  stone_weight numeric(18,3) NOT NULL DEFAULT 0 CHECK (stone_weight >= 0 AND stone_weight <= gross_weight),
  net_gold_weight numeric(18,3) GENERATED ALWAYS AS (gross_weight - stone_weight) STORED,
  currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  price_branch_id uuid REFERENCES public.branches(id) ON DELETE RESTRICT,
  price_effective_at timestamptz NOT NULL,
  sell_price_per_gram numeric(18,4) NOT NULL CHECK (sell_price_per_gram > 0),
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
  UNIQUE (exchange_id, item_id),
  CHECK (discount_amount <= line_subtotal)
);

CREATE INDEX IF NOT EXISTS gold_exchange_out_lines_exchange_idx
  ON public.gold_exchange_out_lines (exchange_id);
CREATE INDEX IF NOT EXISTS gold_exchange_out_lines_item_idx
  ON public.gold_exchange_out_lines (item_id);

CREATE TABLE IF NOT EXISTS public.gold_exchange_cash_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  exchange_id uuid NOT NULL REFERENCES public.gold_exchanges(id) ON DELETE RESTRICT,
  direction text NOT NULL CHECK (direction IN ('in', 'out')),
  payment_method text NOT NULL CHECK (payment_method IN ('cash', 'bank_transfer', 'card', 'other')),
  cash_box_id uuid REFERENCES public.cash_boxes(id) ON DELETE RESTRICT,
  bank_account_id uuid REFERENCES public.bank_accounts(id) ON DELETE RESTRICT,
  amount numeric(18,2) NOT NULL CHECK (amount > 0),
  currency_code char(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  reference_number text,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'confirmed', 'cancelled')),
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (
    (payment_method = 'cash' AND cash_box_id IS NOT NULL AND bank_account_id IS NULL)
    OR (payment_method IN ('bank_transfer', 'card') AND bank_account_id IS NOT NULL AND cash_box_id IS NULL)
    OR (payment_method = 'other' AND cash_box_id IS NULL AND bank_account_id IS NULL)
  )
);

CREATE INDEX IF NOT EXISTS gold_exchange_cash_lines_exchange_idx
  ON public.gold_exchange_cash_lines (exchange_id, status);

CREATE OR REPLACE FUNCTION public.gold_create_exchange(
  _branch_id uuid,
  _location_id uuid,
  _customer_id uuid,
  _party_name text,
  _phone text,
  _address text,
  _id_type text,
  _id_number text,
  _exchange_date date,
  _currency_code text,
  _incoming_lines jsonb,
  _outgoing_items jsonb,
  _cash_lines jsonb,
  _notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _exchange_id uuid;
  _exchange_number text;
  _branch_code text;
  _currency text;
  _entry jsonb;
  _cash jsonb;
  _item public.gold_items%ROWTYPE;
  _karat public.gold_karats%ROWTYPE;
  _item_id uuid;
  _item_name text;
  _item_type text;
  _item_condition text;
  _gross numeric;
  _stone numeric;
  _deduction numeric;
  _price numeric(18,4);
  _price_branch_id uuid;
  _price_effective_at timestamptz;
  _gold_amount numeric(18,2);
  _line_total numeric(18,2);
  _labor_value numeric;
  _stone_amount numeric;
  _discount numeric;
  _tax_rate numeric;
  _labor_amount numeric(18,2);
  _line_subtotal numeric(18,2);
  _tax_amount numeric(18,2);
  _out_total numeric(18,2);
  _in_total numeric(18,2) := 0;
  _in_subtotal numeric(18,2) := 0;
  _in_deduction numeric(18,2) := 0;
  _out_subtotal numeric(18,2) := 0;
  _out_discount numeric(18,2) := 0;
  _out_tax numeric(18,2) := 0;
  _line_no integer := 0;
  _difference numeric(18,2);
  _direction text;
  _cash_total numeric(18,2) := 0;
  _method text;
  _cash_box_id uuid;
  _bank_account_id uuid;
  _amount numeric;
  _reference text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'sales', 'inventory']::text[], _branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إنشاء عملية مقايضة لهذا الفرع.' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.branches WHERE id = _branch_id AND is_active = true) THEN
    RAISE EXCEPTION 'الفرع غير موجود أو غير نشط.' USING ERRCODE = '23503';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.gold_locations
    WHERE id = _location_id AND branch_id = _branch_id AND is_active = true
  ) THEN
    RAISE EXCEPTION 'اختر موقع تخزين نشطاً للذهب الوارد.' USING ERRCODE = '23503';
  END IF;
  IF NULLIF(btrim(_party_name), '') IS NULL OR char_length(btrim(_party_name)) > 180 THEN
    RAISE EXCEPTION 'اسم العميل أو الطرف مطلوب.' USING ERRCODE = '22023';
  END IF;
  IF _id_type IS NULL OR _id_type NOT IN ('national_id', 'passport', 'residence_id', 'other')
     OR NULLIF(btrim(_id_number), '') IS NULL
     OR char_length(btrim(_id_number)) < 4 OR char_length(btrim(_id_number)) > 80 THEN
    RAISE EXCEPTION 'بيانات هوية الطرف مطلوبة وغير صحيحة.' USING ERRCODE = '22023';
  END IF;
  IF _customer_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.customers WHERE id = _customer_id AND is_active = true
  ) THEN
    RAISE EXCEPTION 'العميل المحدد غير موجود أو غير نشط.' USING ERRCODE = '23503';
  END IF;
  IF _exchange_date IS NULL THEN
    RAISE EXCEPTION 'تاريخ المقايضة مطلوب.' USING ERRCODE = '22023';
  END IF;
  _currency := upper(btrim(_currency_code));
  IF _currency IS NULL OR char_length(_currency) <> 3 OR _currency !~ '^[A-Z][A-Z][A-Z]$' THEN
    RAISE EXCEPTION 'رمز العملة غير صحيح.' USING ERRCODE = '22023';
  END IF;
  IF _incoming_lines IS NULL OR jsonb_typeof(_incoming_lines) IS DISTINCT FROM 'array'
     OR _outgoing_items IS NULL OR jsonb_typeof(_outgoing_items) IS DISTINCT FROM 'array'
     OR _cash_lines IS NULL OR jsonb_typeof(_cash_lines) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'بيانات بنود المقايضة أو التسوية النقدية غير صحيحة.' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(_incoming_lines) = 0 OR jsonb_array_length(_outgoing_items) = 0 THEN
    RAISE EXCEPTION 'المقايضة يجب أن تحتوي على ذهب وارد وذهب صادر على الأقل.' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(_outgoing_items) AS x(value)
    GROUP BY x.value ->> 'item_id' HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'لا يمكن تكرار القطعة الصادرة نفسها.' USING ERRCODE = '22023';
  END IF;

  SELECT code INTO _branch_code FROM public.branches WHERE id = _branch_id;
  _exchange_number := 'GEX-' || upper(_branch_code) || '-' ||
    to_char(_exchange_date, 'YYYYMMDD') || '-' ||
    lpad(nextval('public.gold_exchange_number_seq')::text, 6, '0');

  INSERT INTO public.gold_exchanges (
    exchange_number, branch_id, location_id, customer_id, party_name,
    exchange_date, currency_code, notes, created_by
  )
  VALUES (
    _exchange_number, _branch_id, _location_id, _customer_id, btrim(_party_name),
    _exchange_date, _currency, NULLIF(btrim(_notes), ''), auth.uid()
  )
  RETURNING id INTO _exchange_id;

  INSERT INTO public.gold_exchange_party_identity (
    branch_id, exchange_id, id_type, id_number, phone, address, created_by
  )
  VALUES (
    _branch_id, _exchange_id, _id_type, btrim(_id_number),
    NULLIF(btrim(_phone), ''), NULLIF(btrim(_address), ''), auth.uid()
  );

  FOR _entry IN SELECT value FROM jsonb_array_elements(_incoming_lines) AS x(value)
  LOOP
    _line_no := _line_no + 1;
    _item_name := COALESCE(NULLIF(btrim(_entry ->> 'item_name'), ''), 'ذهب مستعمل');
    _item_type := COALESCE(_entry ->> 'item_type', 'scrap');
    _item_condition := COALESCE(_entry ->> 'item_condition', 'used');
    _item_id := NULLIF(_entry ->> 'karat_id', '')::uuid;
    _gross := NULLIF(_entry ->> 'gross_weight', '')::numeric;
    _stone := COALESCE(NULLIF(_entry ->> 'stone_weight', '')::numeric, 0);
    _deduction := COALESCE(NULLIF(_entry ->> 'deduction_amount', '')::numeric, 0);

    IF _item_id IS NULL OR _gross IS NULL THEN
      RAISE EXCEPTION 'العيار والوزن الإجمالي مطلوبان للذهب الوارد.' USING ERRCODE = '22023';
    END IF;
    IF _item_type NOT IN ('jewelry', 'scrap', 'bullion', 'coin')
       OR _item_condition NOT IN ('new', 'used', 'scrap', 'investment') THEN
      RAISE EXCEPTION 'نوع أو حالة الذهب الوارد غير صحيحة.' USING ERRCODE = '22023';
    END IF;
    IF _gross <= 0 OR _gross <> round(_gross, 3)
       OR _stone < 0 OR _stone <> round(_stone, 3)
       OR _stone > _gross OR (_gross - _stone) <= 0
       OR _deduction < 0 OR _deduction <> round(_deduction, 2) THEN
      RAISE EXCEPTION 'وزن أو تنزيل الذهب الوارد غير صحيح.' USING ERRCODE = '22023';
    END IF;
    IF char_length(_item_name) > 180 THEN
      RAISE EXCEPTION 'اسم الذهب الوارد يتجاوز 180 حرفاً.' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO _karat FROM public.gold_karats WHERE id = _item_id AND is_active = true;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'عيار الذهب الوارد غير موجود أو غير نشط.' USING ERRCODE = '23503';
    END IF;
    SELECT p.buy_price_per_gram, p.branch_id, p.effective_at
    INTO _price, _price_branch_id, _price_effective_at
    FROM public.gold_price_history p
    WHERE p.karat_id = _item_id AND p.currency_code = _currency
      AND (p.branch_id = _branch_id OR p.branch_id IS NULL)
    ORDER BY (p.branch_id = _branch_id) DESC NULLS LAST, p.effective_at DESC, p.created_at DESC
    LIMIT 1;
    IF _price IS NULL OR _price <= 0 THEN
      RAISE EXCEPTION 'لا يوجد سعر شراء معتمد للعيار % بعملة %.', _karat.name, _currency USING ERRCODE = '22023';
    END IF;

    _gold_amount := round((_gross - _stone) * _price, 2);
    IF _deduction >= _gold_amount THEN
      RAISE EXCEPTION 'تنزيل الذهب الوارد يجب أن يكون أقل من قيمته.' USING ERRCODE = '22023';
    END IF;
    _line_total := _gold_amount - _deduction;

    INSERT INTO public.gold_exchange_in_lines (
      branch_id, exchange_id, line_number, item_name_snapshot, item_type,
      item_condition, karat_id, karat_value, gross_weight, stone_weight,
      currency_code, price_branch_id, price_effective_at, buy_price_per_gram,
      gold_amount, deduction_amount, line_total
    )
    VALUES (
      _branch_id, _exchange_id, _line_no, _item_name, _item_type,
      _item_condition, _item_id, _karat.karat_value, _gross, _stone,
      _currency, _price_branch_id, _price_effective_at, _price,
      _gold_amount, _deduction, _line_total
    );
    _in_subtotal := _in_subtotal + _gold_amount;
    _in_deduction := _in_deduction + _deduction;
    _in_total := _in_total + _line_total;
  END LOOP;

  _line_no := 0;
  FOR _entry IN SELECT value FROM jsonb_array_elements(_outgoing_items) AS x(value)
  LOOP
    _item_id := NULLIF(_entry ->> 'item_id', '')::uuid;
    IF _item_id IS NULL THEN
      RAISE EXCEPTION 'حدد القطعة الصادرة من مخزون الفرع.' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO _item FROM public.gold_items WHERE id = _item_id FOR UPDATE;
    IF NOT FOUND OR _item.branch_id <> _branch_id OR _item.status <> 'available' THEN
      RAISE EXCEPTION 'إحدى القطع الصادرة غير متاحة في الفرع.' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO _karat FROM public.gold_karats WHERE id = _item.karat_id AND is_active = true;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'عيار إحدى القطع الصادرة غير نشط.' USING ERRCODE = '23503';
    END IF;

    SELECT p.sell_price_per_gram, p.branch_id, p.effective_at
    INTO _price, _price_branch_id, _price_effective_at
    FROM public.gold_price_history p
    WHERE p.karat_id = _item.karat_id AND p.currency_code = _currency
      AND (p.branch_id = _branch_id OR p.branch_id IS NULL)
    ORDER BY (p.branch_id = _branch_id) DESC NULLS LAST, p.effective_at DESC, p.created_at DESC
    LIMIT 1;
    IF _price IS NULL OR _price <= 0 THEN
      RAISE EXCEPTION 'لا يوجد سعر بيع معتمد للعيار % بعملة %.', _karat.name, _currency USING ERRCODE = '22023';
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
      RAISE EXCEPTION 'مصنعية أو أحجار أو خصم أو ضريبة إحدى القطع الصادرة غير صحيحة.' USING ERRCODE = '22023';
    END IF;

    _gold_amount := round(_item.net_gold_weight * _price, 2);
    IF _item.labor_mode = 'per_gram' THEN
      _labor_amount := round(_item.net_gold_weight * _labor_value, 2);
    ELSE
      _labor_amount := round(_labor_value, 2);
    END IF;
    _line_subtotal := _gold_amount + _labor_amount + _stone_amount;
    IF _discount > _line_subtotal THEN
      RAISE EXCEPTION 'خصم القطعة الصادرة أكبر من قيمتها.' USING ERRCODE = '22023';
    END IF;
    _tax_amount := round((_line_subtotal - _discount) * _tax_rate / 100, 2);
    _line_total := _line_subtotal - _discount + _tax_amount;

    _line_no := _line_no + 1;
    INSERT INTO public.gold_exchange_out_lines (
      branch_id, exchange_id, item_id, item_code_snapshot, item_name_snapshot,
      location_id, karat_id, karat_value, gross_weight, stone_weight,
      currency_code, price_branch_id, price_effective_at, sell_price_per_gram,
      gold_amount, labor_mode, labor_value, labor_amount, stone_amount,
      line_subtotal, discount_amount, tax_rate, tax_amount, line_total,
      purchase_cost_snapshot, purchase_currency_code_snapshot
    )
    VALUES (
      _branch_id, _exchange_id, _item.id, _item.item_code, _item.name,
      _item.location_id, _item.karat_id, _karat.karat_value, _item.gross_weight,
      _item.stone_weight, _currency, _price_branch_id, _price_effective_at, _price,
      _gold_amount, _item.labor_mode, _labor_value, _labor_amount, _stone_amount,
      _line_subtotal, _discount, _tax_rate, _tax_amount, _line_total,
      _item.purchase_cost, _item.currency_code
    );

    _out_subtotal := _out_subtotal + _line_subtotal;
    _out_discount := _out_discount + _discount;
    _out_tax := _out_tax + _tax_amount;
  END LOOP;

  _out_total := _out_subtotal - _out_discount + _out_tax;
  _difference := _out_total - _in_total;
  _direction := CASE WHEN _difference > 0 THEN 'in' WHEN _difference < 0 THEN 'out' ELSE 'none' END;

  FOR _cash IN SELECT value FROM jsonb_array_elements(_cash_lines) AS x(value)
  LOOP
    _method := COALESCE(_cash ->> 'payment_method', '');
    _cash_box_id := NULLIF(_cash ->> 'cash_box_id', '')::uuid;
    _bank_account_id := NULLIF(_cash ->> 'bank_account_id', '')::uuid;
    _amount := NULLIF(_cash ->> 'amount', '')::numeric;
    _reference := NULLIF(btrim(_cash ->> 'reference_number'), '');

    IF _amount IS NULL OR _amount <= 0 OR _amount <> round(_amount, 2) THEN
      RAISE EXCEPTION 'مبلغ تسوية المقايضة غير صحيح.' USING ERRCODE = '22023';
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
        WHERE ba.id = _bank_account_id AND ba.branch_id = _branch_id
          AND ba.is_active = true AND (ba.currency_id IS NULL OR c.code = _currency)
      ) THEN
        RAISE EXCEPTION 'اختر حساباً بنكياً نشطاً تابعاً للفرع وبعملة المقايضة.' USING ERRCODE = '22023';
      END IF;
    ELSIF _method = 'other' THEN
      IF _cash_box_id IS NOT NULL OR _bank_account_id IS NOT NULL OR _reference IS NULL THEN
        RAISE EXCEPTION 'طريقة التسوية الأخرى تتطلب مرجعاً.' USING ERRCODE = '22023';
      END IF;
    ELSE
      RAISE EXCEPTION 'طريقة التسوية غير مدعومة.' USING ERRCODE = '22023';
    END IF;

    _cash_total := _cash_total + _amount;
  END LOOP;

  IF _difference = 0 AND _cash_total <> 0 THEN
    RAISE EXCEPTION 'لا توجد فروقات نقدية في هذه المقايضة؛ احذف دفعات التسوية.' USING ERRCODE = '22023';
  END IF;
  IF _difference <> 0 AND _cash_total <> abs(_difference) THEN
    RAISE EXCEPTION 'يجب تسوية فرق المقايضة بالكامل. الفرق المطلوب: %, مجموع التسوية: %.', abs(_difference), _cash_total USING ERRCODE = '22023';
  END IF;

  FOR _cash IN SELECT value FROM jsonb_array_elements(_cash_lines) AS x(value)
  LOOP
    _method := COALESCE(_cash ->> 'payment_method', '');
    _cash_box_id := NULLIF(_cash ->> 'cash_box_id', '')::uuid;
    _bank_account_id := NULLIF(_cash ->> 'bank_account_id', '')::uuid;
    _amount := NULLIF(_cash ->> 'amount', '')::numeric;
    _reference := NULLIF(btrim(_cash ->> 'reference_number'), '');

    INSERT INTO public.gold_exchange_cash_lines (
      branch_id, exchange_id, direction, payment_method, cash_box_id,
      bank_account_id, amount, currency_code, reference_number, created_by
    )
    VALUES (
      _branch_id, _exchange_id, _direction, _method, _cash_box_id,
      _bank_account_id, _amount, _currency, _reference, auth.uid()
    );
  END LOOP;

  UPDATE public.gold_exchanges
  SET incoming_subtotal = _in_subtotal,
      incoming_deduction_amount = _in_deduction,
      incoming_total = _in_total,
      outgoing_subtotal = _out_subtotal,
      outgoing_discount_amount = _out_discount,
      outgoing_tax_amount = _out_tax,
      outgoing_total = _out_total,
      cash_difference = _difference,
      cash_direction = _direction,
      cash_paid_amount = abs(_difference)
  WHERE id = _exchange_id;

  RETURN _exchange_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_confirm_exchange(_exchange_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _exchange public.gold_exchanges%ROWTYPE;
  _in_line public.gold_exchange_in_lines%ROWTYPE;
  _out_line public.gold_exchange_out_lines%ROWTYPE;
  _branch_code text;
  _item_code text;
  _new_item_id uuid;
  _cash_total numeric(18,2);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _exchange FROM public.gold_exchanges WHERE id = _exchange_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'مستند المقايضة غير موجود.' USING ERRCODE = 'P0002';
  END IF;
  IF _exchange.status <> 'draft' THEN
    RAISE EXCEPTION 'يمكن اعتماد مسودة مقايضة فقط.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager']::text[], _exchange.branch_id) THEN
    RAISE EXCEPTION 'اعتماد المقايضة يتطلب صلاحية مالك أو مدير.' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.gold_locations
    WHERE id = _exchange.location_id AND branch_id = _exchange.branch_id AND is_active = true
  ) THEN
    RAISE EXCEPTION 'موقع تخزين الذهب الوارد لم يعد نشطاً.' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.gold_exchange_in_lines WHERE exchange_id = _exchange.id)
     OR NOT EXISTS (SELECT 1 FROM public.gold_exchange_out_lines WHERE exchange_id = _exchange.id) THEN
    RAISE EXCEPTION 'المقايضة يجب أن تحتوي على ذهب وارد وصادر.' USING ERRCODE = '22023';
  END IF;

  PERFORM i.id
  FROM public.gold_items i
  JOIN public.gold_exchange_out_lines l ON l.item_id = i.id
  WHERE l.exchange_id = _exchange.id
  ORDER BY i.id
  FOR UPDATE OF i;

  IF EXISTS (
    SELECT 1
    FROM public.gold_exchange_out_lines l
    LEFT JOIN public.gold_items i ON i.id = l.item_id
    WHERE l.exchange_id = _exchange.id
      AND (
        i.id IS NULL OR i.branch_id <> _exchange.branch_id
        OR i.status <> 'available'
        OR i.gross_weight <> l.gross_weight
        OR i.stone_weight <> l.stone_weight
        OR i.location_id IS DISTINCT FROM l.location_id
      )
  ) THEN
    RAISE EXCEPTION 'تغيرت حالة أو أوزان أو مواقع القطع الصادرة؛ أعد إنشاء المقايضة.' USING ERRCODE = '22023';
  END IF;

  SELECT COALESCE(sum(amount), 0) INTO _cash_total
  FROM public.gold_exchange_cash_lines
  WHERE exchange_id = _exchange.id AND status = 'draft';
  IF _cash_total <> _exchange.cash_paid_amount THEN
    RAISE EXCEPTION 'مجموع تسوية المقايضة لا يطابق فرق القيمة.' USING ERRCODE = '22023';
  END IF;

  FOR _out_line IN
    SELECT * FROM public.gold_exchange_out_lines
    WHERE exchange_id = _exchange.id ORDER BY item_id
  LOOP
    INSERT INTO public.gold_stock_movements (
      branch_id, location_id, item_id, item_code_snapshot, item_name_snapshot,
      karat_id, movement_type, direction, gross_weight, stone_weight,
      reference_type, reference_id, notes, created_by
    )
    VALUES (
      _exchange.branch_id, _out_line.location_id, _out_line.item_id,
      _out_line.item_code_snapshot, _out_line.item_name_snapshot, _out_line.karat_id,
      'exchange_out', 'out', _out_line.gross_weight, _out_line.stone_weight,
      'gold_exchange', _exchange.id,
      'خروج قطعة بموجب المقايضة ' || _exchange.exchange_number, auth.uid()
    );

    UPDATE public.gold_items
    SET status = 'sold', updated_by = auth.uid()
    WHERE id = _out_line.item_id;
  END LOOP;

  SELECT code INTO _branch_code FROM public.branches WHERE id = _exchange.branch_id;
  FOR _in_line IN
    SELECT * FROM public.gold_exchange_in_lines
    WHERE exchange_id = _exchange.id ORDER BY line_number
  LOOP
    _item_code := 'EXI-' || upper(_branch_code) || '-' ||
      to_char(_exchange.exchange_date, 'YYYYMMDD') || '-' ||
      lpad(nextval('public.gold_exchange_item_number_seq')::text, 6, '0');

    INSERT INTO public.gold_items (
      branch_id, location_id, item_code, name, item_type, item_condition,
      karat_id, gross_weight, stone_weight, labor_mode, labor_value,
      purchase_cost, currency_code, status, description, notes,
      created_by, updated_by
    )
    VALUES (
      _exchange.branch_id, _exchange.location_id, _item_code,
      _in_line.item_name_snapshot, _in_line.item_type, _in_line.item_condition,
      _in_line.karat_id, _in_line.gross_weight, _in_line.stone_weight,
      'per_gram', 0, _in_line.line_total, _exchange.currency_code, 'available',
      'ذهب وارد بموجب مقايضة ' || _exchange.exchange_number,
      'ذهب مستلم من ' || _exchange.party_name,
      auth.uid(), auth.uid()
    )
    RETURNING id INTO _new_item_id;

    UPDATE public.gold_exchange_in_lines
    SET item_id = _new_item_id
    WHERE id = _in_line.id;

    INSERT INTO public.gold_stock_movements (
      branch_id, location_id, item_id, item_code_snapshot, item_name_snapshot,
      karat_id, movement_type, direction, gross_weight, stone_weight,
      reference_type, reference_id, notes, created_by
    )
    VALUES (
      _exchange.branch_id, _exchange.location_id, _new_item_id,
      _item_code, _in_line.item_name_snapshot, _in_line.karat_id,
      'exchange_in', 'in', _in_line.gross_weight, _in_line.stone_weight,
      'gold_exchange', _exchange.id,
      'إدخال قطعة واردة بموجب المقايضة ' || _exchange.exchange_number, auth.uid()
    );
  END LOOP;

  INSERT INTO public.gold_cash_movements (
    branch_id, payment_method, cash_box_id, bank_account_id, direction,
    amount, currency_code, reference_type, reference_id, notes, created_by
  )
  SELECT
    c.branch_id, c.payment_method, c.cash_box_id, c.bank_account_id, c.direction,
    c.amount, c.currency_code, 'gold_exchange_cash_line', c.id,
    'تسوية فرق المقايضة ' || _exchange.exchange_number, auth.uid()
  FROM public.gold_exchange_cash_lines c
  WHERE c.exchange_id = _exchange.id AND c.status = 'draft';

  UPDATE public.gold_exchange_cash_lines
  SET status = 'confirmed'
  WHERE exchange_id = _exchange.id AND status = 'draft';

  UPDATE public.gold_exchanges
  SET status = 'confirmed', confirmed_by = auth.uid(), confirmed_at = now()
  WHERE id = _exchange.id;

  RETURN _exchange.id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gold_cancel_exchange(_exchange_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _exchange public.gold_exchanges%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO _exchange FROM public.gold_exchanges WHERE id = _exchange_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'مستند المقايضة غير موجود.' USING ERRCODE = 'P0002';
  END IF;
  IF _exchange.status <> 'draft' THEN
    RAISE EXCEPTION 'يمكن إلغاء مسودة مقايضة فقط.' USING ERRCODE = '22023';
  END IF;
  IF NOT public.gold_has_role(ARRAY['owner', 'manager', 'sales', 'inventory']::text[], _exchange.branch_id) THEN
    RAISE EXCEPTION 'لا تملك صلاحية إلغاء المقايضة.' USING ERRCODE = '42501';
  END IF;

  UPDATE public.gold_exchange_cash_lines
  SET status = 'cancelled'
  WHERE exchange_id = _exchange.id AND status = 'draft';
  UPDATE public.gold_exchanges
  SET status = 'cancelled', cancelled_by = auth.uid(), cancelled_at = now()
  WHERE id = _exchange.id;

  RETURN _exchange.id;
END;
$function$;

DROP TRIGGER IF EXISTS trg_gold_exchanges_updated ON public.gold_exchanges;
CREATE TRIGGER trg_gold_exchanges_updated
  BEFORE UPDATE ON public.gold_exchanges
  FOR EACH ROW EXECUTE FUNCTION public.gold_set_updated_at();

DROP TRIGGER IF EXISTS trg_gold_exchanges_audit ON public.gold_exchanges;
CREATE TRIGGER trg_gold_exchanges_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_exchanges
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_exchange_party_identity_audit ON public.gold_exchange_party_identity;
CREATE TRIGGER trg_gold_exchange_party_identity_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_exchange_party_identity
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_exchange_in_lines_audit ON public.gold_exchange_in_lines;
CREATE TRIGGER trg_gold_exchange_in_lines_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_exchange_in_lines
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_exchange_out_lines_audit ON public.gold_exchange_out_lines;
CREATE TRIGGER trg_gold_exchange_out_lines_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_exchange_out_lines
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
DROP TRIGGER IF EXISTS trg_gold_exchange_cash_lines_audit ON public.gold_exchange_cash_lines;
CREATE TRIGGER trg_gold_exchange_cash_lines_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_exchange_cash_lines
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();

ALTER TABLE public.gold_exchanges ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_exchange_party_identity ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_exchange_in_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_exchange_out_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_exchange_cash_lines ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS gold_exchanges_read ON public.gold_exchanges;
CREATE POLICY gold_exchanges_read ON public.gold_exchanges
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_exchange_in_lines_read ON public.gold_exchange_in_lines;
CREATE POLICY gold_exchange_in_lines_read ON public.gold_exchange_in_lines
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_exchange_out_lines_read ON public.gold_exchange_out_lines;
CREATE POLICY gold_exchange_out_lines_read ON public.gold_exchange_out_lines
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_exchange_cash_lines_read ON public.gold_exchange_cash_lines;
CREATE POLICY gold_exchange_cash_lines_read ON public.gold_exchange_cash_lines
  FOR SELECT TO authenticated USING (public.gold_has_access(branch_id));
DROP POLICY IF EXISTS gold_exchange_party_identity_private_read ON public.gold_exchange_party_identity;
CREATE POLICY gold_exchange_party_identity_private_read ON public.gold_exchange_party_identity
  FOR SELECT TO authenticated USING (public.gold_has_role(ARRAY['owner', 'manager', 'accountant']::text[], branch_id));

GRANT SELECT ON public.gold_exchanges TO authenticated;
GRANT SELECT ON public.gold_exchange_party_identity TO authenticated;
GRANT SELECT ON public.gold_exchange_in_lines TO authenticated;
GRANT SELECT ON public.gold_exchange_out_lines TO authenticated;
GRANT SELECT ON public.gold_exchange_cash_lines TO authenticated;

GRANT ALL ON public.gold_exchanges TO service_role;
GRANT ALL ON public.gold_exchange_party_identity TO service_role;
GRANT ALL ON public.gold_exchange_in_lines TO service_role;
GRANT ALL ON public.gold_exchange_out_lines TO service_role;
GRANT ALL ON public.gold_exchange_cash_lines TO service_role;
GRANT ALL ON SEQUENCE public.gold_exchange_number_seq TO service_role;
GRANT ALL ON SEQUENCE public.gold_exchange_item_number_seq TO service_role;

REVOKE ALL ON FUNCTION public.gold_create_exchange(uuid, uuid, uuid, text, text, text, text, text, date, text, jsonb, jsonb, jsonb, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_confirm_exchange(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.gold_cancel_exchange(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.gold_create_exchange(uuid, uuid, uuid, text, text, text, text, text, date, text, jsonb, jsonb, jsonb, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_confirm_exchange(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_cancel_exchange(uuid) TO authenticated, service_role;

COMMENT ON TABLE public.gold_exchanges IS 'Gold barter/exchange documents. Confirmation atomically issues shop items, receives customer items and settles the cash difference.';
COMMENT ON TABLE public.gold_exchange_party_identity IS 'Sensitive party identity/contact data for exchanges, readable only by owner, manager and accountant roles.';
