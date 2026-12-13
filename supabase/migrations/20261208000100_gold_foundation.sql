-- Falcon Gold foundation
-- Safe, additive migration: does not alter or delete existing ERP data.
-- Gold weights are stored as exact decimal grams to three fractional places.

CREATE TABLE IF NOT EXISTS public.gold_user_access (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  branch_id uuid REFERENCES public.branches(id) ON DELETE CASCADE,
  access_role text NOT NULL CHECK (access_role IN (
    'owner', 'manager', 'accountant', 'sales', 'inventory',
    'cashier', 'workshop', 'service'
  )),
  is_active boolean NOT NULL DEFAULT true,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS gold_user_access_scope_role_uidx
  ON public.gold_user_access (
    user_id,
    access_role,
    COALESCE(branch_id, '00000000-0000-0000-0000-000000000000'::uuid)
  );

CREATE INDEX IF NOT EXISTS gold_user_access_user_active_idx
  ON public.gold_user_access (user_id, is_active);

CREATE TABLE IF NOT EXISTS public.gold_karats (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  name text NOT NULL,
  karat_value smallint NOT NULL UNIQUE CHECK (karat_value BETWEEN 1 AND 24),
  purity_ratio numeric(12,10) NOT NULL CHECK (purity_ratio > 0 AND purity_ratio <= 1),
  sort_order smallint NOT NULL DEFAULT 0,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.gold_locations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  location_code text NOT NULL,
  name text NOT NULL,
  location_type text NOT NULL DEFAULT 'safe'
    CHECK (location_type IN ('safe', 'showcase', 'workshop', 'repair', 'other')),
  is_active boolean NOT NULL DEFAULT true,
  notes text,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (branch_id, location_code)
);

CREATE TABLE IF NOT EXISTS public.gold_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  location_id uuid REFERENCES public.gold_locations(id) ON DELETE SET NULL,
  item_code text NOT NULL,
  barcode text,
  name text NOT NULL,
  item_type text NOT NULL CHECK (item_type IN ('jewelry', 'scrap', 'bullion', 'coin')),
  item_condition text NOT NULL DEFAULT 'new'
    CHECK (item_condition IN ('new', 'used', 'scrap', 'investment')),
  karat_id uuid NOT NULL REFERENCES public.gold_karats(id) ON DELETE RESTRICT,
  gross_weight numeric(18,3) NOT NULL CHECK (gross_weight >= 0),
  stone_weight numeric(18,3) NOT NULL DEFAULT 0
    CHECK (stone_weight >= 0 AND stone_weight <= gross_weight),
  net_gold_weight numeric(18,3)
    GENERATED ALWAYS AS (gross_weight - stone_weight) STORED,
  labor_mode text NOT NULL DEFAULT 'per_gram'
    CHECK (labor_mode IN ('per_gram', 'fixed_piece')),
  labor_value numeric(18,4) NOT NULL DEFAULT 0 CHECK (labor_value >= 0),
  purchase_cost numeric(18,2) NOT NULL DEFAULT 0 CHECK (purchase_cost >= 0),
  currency_code char(3) NOT NULL DEFAULT 'YER'
    CHECK (currency_code ~ '^[A-Z]{3}$'),
  status text NOT NULL DEFAULT 'available'
    CHECK (status IN ('available', 'reserved', 'sold', 'workshop', 'repair', 'transit', 'quarantined')),
  image_url text,
  description text,
  notes text,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  updated_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (branch_id, item_code)
);

CREATE UNIQUE INDEX IF NOT EXISTS gold_items_branch_barcode_uidx
  ON public.gold_items (branch_id, barcode)
  WHERE barcode IS NOT NULL AND btrim(barcode) <> '';

CREATE INDEX IF NOT EXISTS gold_items_branch_status_idx
  ON public.gold_items (branch_id, status);

CREATE INDEX IF NOT EXISTS gold_items_branch_karat_idx
  ON public.gold_items (branch_id, karat_id);

CREATE INDEX IF NOT EXISTS gold_items_location_idx
  ON public.gold_items (location_id);

CREATE TABLE IF NOT EXISTS public.gold_price_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid REFERENCES public.branches(id) ON DELETE RESTRICT,
  karat_id uuid NOT NULL REFERENCES public.gold_karats(id) ON DELETE RESTRICT,
  currency_code char(3) NOT NULL DEFAULT 'YER'
    CHECK (currency_code ~ '^[A-Z]{3}$'),
  buy_price_per_gram numeric(18,4) NOT NULL CHECK (buy_price_per_gram > 0),
  sell_price_per_gram numeric(18,4) NOT NULL CHECK (sell_price_per_gram > 0),
  effective_at timestamptz NOT NULL DEFAULT now(),
  source text NOT NULL DEFAULT 'manual'
    CHECK (source IN ('manual', 'market_api', 'import')),
  source_reference text,
  notes text,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS gold_price_history_lookup_idx
  ON public.gold_price_history (karat_id, currency_code, effective_at DESC);

CREATE INDEX IF NOT EXISTS gold_price_history_branch_idx
  ON public.gold_price_history (branch_id, effective_at DESC);

CREATE TABLE IF NOT EXISTS public.gold_stock_movements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid NOT NULL REFERENCES public.branches(id) ON DELETE RESTRICT,
  related_branch_id uuid REFERENCES public.branches(id) ON DELETE RESTRICT,
  item_id uuid REFERENCES public.gold_items(id) ON DELETE RESTRICT,
  karat_id uuid NOT NULL REFERENCES public.gold_karats(id) ON DELETE RESTRICT,
  movement_type text NOT NULL CHECK (movement_type IN (
    'opening', 'purchase', 'sale', 'sale_return', 'scrap_purchase',
    'exchange_in', 'exchange_out', 'transfer_in', 'transfer_out',
    'workshop_out', 'workshop_in', 'repair_out', 'repair_in',
    'adjustment', 'melting_out', 'melting_in'
  )),
  direction text NOT NULL CHECK (direction IN ('in', 'out')),
  gross_weight numeric(18,3) NOT NULL CHECK (gross_weight >= 0),
  stone_weight numeric(18,3) NOT NULL DEFAULT 0
    CHECK (stone_weight >= 0 AND stone_weight <= gross_weight),
  net_gold_weight numeric(18,3)
    GENERATED ALWAYS AS (gross_weight - stone_weight) STORED,
  reference_type text,
  reference_id uuid,
  notes text,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS gold_stock_movements_branch_date_idx
  ON public.gold_stock_movements (branch_id, created_at DESC);

CREATE INDEX IF NOT EXISTS gold_stock_movements_item_date_idx
  ON public.gold_stock_movements (item_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.gold_audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  branch_id uuid REFERENCES public.branches(id) ON DELETE SET NULL,
  entity_table text NOT NULL,
  entity_id uuid,
  action text NOT NULL CHECK (action IN ('INSERT', 'UPDATE', 'DELETE')),
  old_data jsonb,
  new_data jsonb,
  actor_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS gold_audit_logs_branch_date_idx
  ON public.gold_audit_logs (branch_id, created_at DESC);

-- Module authorization is independent from the generic ERP screen permissions.
-- A global gold assignment (branch_id NULL) grants all-branch access.
-- A branch assignment must also exist in user_branch_assignments.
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
          gua.branch_id IS NULL
          OR _branch_id IS NULL
          OR (
            gua.branch_id = _branch_id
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

CREATE OR REPLACE FUNCTION public.gold_has_access(_branch_id uuid DEFAULT NULL)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $function$
  SELECT public.gold_has_role(
    ARRAY['owner', 'manager', 'accountant', 'sales', 'inventory', 'cashier', 'workshop', 'service']::text[],
    _branch_id
  );
$function$;

REVOKE ALL ON FUNCTION public.gold_has_role(text[], uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.gold_has_access(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.gold_has_role(text[], uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.gold_has_access(uuid) TO authenticated, service_role;

-- Updated-at trigger function is deliberately module-local.
CREATE OR REPLACE FUNCTION public.gold_set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $function$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$function$;

-- Immutable audit events are written by a SECURITY DEFINER trigger.
CREATE OR REPLACE FUNCTION public.gold_capture_audit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $function$
DECLARE
  _row jsonb;
  _old jsonb;
  _new jsonb;
BEGIN
  IF TG_OP = 'DELETE' THEN
    _row := to_jsonb(OLD);
    _old := _row;
  ELSE
    _row := to_jsonb(NEW);
    IF TG_OP = 'UPDATE' THEN
      _old := to_jsonb(OLD);
    END IF;
    _new := _row;
  END IF;

  INSERT INTO public.gold_audit_logs (
    branch_id, entity_table, entity_id, action, old_data, new_data, actor_id
  )
  VALUES (
    NULLIF(_row ->> 'branch_id', '')::uuid,
    TG_TABLE_NAME,
    NULLIF(_row ->> 'id', '')::uuid,
    TG_OP,
    _old,
    _new,
    auth.uid()
  );

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_gold_karats_updated ON public.gold_karats;
CREATE TRIGGER trg_gold_karats_updated
  BEFORE UPDATE ON public.gold_karats
  FOR EACH ROW EXECUTE FUNCTION public.gold_set_updated_at();

DROP TRIGGER IF EXISTS trg_gold_locations_updated ON public.gold_locations;
CREATE TRIGGER trg_gold_locations_updated
  BEFORE UPDATE ON public.gold_locations
  FOR EACH ROW EXECUTE FUNCTION public.gold_set_updated_at();

DROP TRIGGER IF EXISTS trg_gold_items_updated ON public.gold_items;
CREATE TRIGGER trg_gold_items_updated
  BEFORE UPDATE ON public.gold_items
  FOR EACH ROW EXECUTE FUNCTION public.gold_set_updated_at();

DROP TRIGGER IF EXISTS trg_gold_karats_audit ON public.gold_karats;
CREATE TRIGGER trg_gold_karats_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_karats
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();

DROP TRIGGER IF EXISTS trg_gold_user_access_audit ON public.gold_user_access;
CREATE TRIGGER trg_gold_user_access_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_user_access
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();

DROP TRIGGER IF EXISTS trg_gold_locations_audit ON public.gold_locations;
CREATE TRIGGER trg_gold_locations_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_locations
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();

DROP TRIGGER IF EXISTS trg_gold_items_audit ON public.gold_items;
CREATE TRIGGER trg_gold_items_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_items
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();

DROP TRIGGER IF EXISTS trg_gold_prices_audit ON public.gold_price_history;
CREATE TRIGGER trg_gold_prices_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_price_history
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();

DROP TRIGGER IF EXISTS trg_gold_stock_movements_audit ON public.gold_stock_movements;
CREATE TRIGGER trg_gold_stock_movements_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.gold_stock_movements
  FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();

-- Row-level security: access is enforced by branch and gold-specific role.
ALTER TABLE public.gold_user_access ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_karats ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_locations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_price_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_stock_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_audit_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS gold_user_access_read ON public.gold_user_access;
CREATE POLICY gold_user_access_read ON public.gold_user_access
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.has_role(auth.uid(), 'admin'));

DROP POLICY IF EXISTS gold_user_access_admin_manage ON public.gold_user_access;
CREATE POLICY gold_user_access_admin_manage ON public.gold_user_access
  FOR ALL TO authenticated
  USING (public.has_role(auth.uid(), 'admin'))
  WITH CHECK (public.has_role(auth.uid(), 'admin'));

DROP POLICY IF EXISTS gold_karats_read ON public.gold_karats;
CREATE POLICY gold_karats_read ON public.gold_karats
  FOR SELECT TO authenticated
  USING (public.gold_has_access());

DROP POLICY IF EXISTS gold_karats_manage ON public.gold_karats;
CREATE POLICY gold_karats_manage ON public.gold_karats
  FOR INSERT TO authenticated
  WITH CHECK (public.gold_has_role(ARRAY['owner', 'manager']::text[]));

DROP POLICY IF EXISTS gold_karats_update ON public.gold_karats;
CREATE POLICY gold_karats_update ON public.gold_karats
  FOR UPDATE TO authenticated
  USING (public.gold_has_role(ARRAY['owner', 'manager']::text[]))
  WITH CHECK (public.gold_has_role(ARRAY['owner', 'manager']::text[]));

DROP POLICY IF EXISTS gold_locations_read ON public.gold_locations;
CREATE POLICY gold_locations_read ON public.gold_locations
  FOR SELECT TO authenticated
  USING (public.gold_has_access(branch_id));

DROP POLICY IF EXISTS gold_locations_insert ON public.gold_locations;
CREATE POLICY gold_locations_insert ON public.gold_locations
  FOR INSERT TO authenticated
  WITH CHECK (public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], branch_id));

DROP POLICY IF EXISTS gold_locations_update ON public.gold_locations;
CREATE POLICY gold_locations_update ON public.gold_locations
  FOR UPDATE TO authenticated
  USING (public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], branch_id))
  WITH CHECK (public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], branch_id));

DROP POLICY IF EXISTS gold_items_read ON public.gold_items;
CREATE POLICY gold_items_read ON public.gold_items
  FOR SELECT TO authenticated
  USING (public.gold_has_access(branch_id));

DROP POLICY IF EXISTS gold_items_insert ON public.gold_items;
CREATE POLICY gold_items_insert ON public.gold_items
  FOR INSERT TO authenticated
  WITH CHECK (public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], branch_id));

DROP POLICY IF EXISTS gold_items_update ON public.gold_items;
CREATE POLICY gold_items_update ON public.gold_items
  FOR UPDATE TO authenticated
  USING (public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], branch_id))
  WITH CHECK (public.gold_has_role(ARRAY['owner', 'manager', 'inventory']::text[], branch_id));

DROP POLICY IF EXISTS gold_prices_read ON public.gold_price_history;
CREATE POLICY gold_prices_read ON public.gold_price_history
  FOR SELECT TO authenticated
  USING (public.gold_has_access(branch_id));

DROP POLICY IF EXISTS gold_prices_insert ON public.gold_price_history;
CREATE POLICY gold_prices_insert ON public.gold_price_history
  FOR INSERT TO authenticated
  WITH CHECK (public.gold_has_role(ARRAY['owner', 'manager']::text[], branch_id));

DROP POLICY IF EXISTS gold_stock_movements_read ON public.gold_stock_movements;
CREATE POLICY gold_stock_movements_read ON public.gold_stock_movements
  FOR SELECT TO authenticated
  USING (public.gold_has_access(branch_id));

DROP POLICY IF EXISTS gold_audit_logs_read ON public.gold_audit_logs;
CREATE POLICY gold_audit_logs_read ON public.gold_audit_logs
  FOR SELECT TO authenticated
  USING (public.gold_has_role(ARRAY['owner', 'manager', 'accountant']::text[], branch_id));

-- Explicit grants: stock movements, item records and audit logs are read-only
-- for authenticated browser clients in the foundation stage. Item creation and
-- weight/status changes must be exposed by atomic RPCs that also write the ledger.
DROP POLICY IF EXISTS gold_items_insert ON public.gold_items;
DROP POLICY IF EXISTS gold_items_update ON public.gold_items;
REVOKE INSERT, UPDATE, DELETE ON public.gold_items FROM authenticated;
GRANT SELECT ON public.gold_items TO authenticated;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.gold_user_access TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.gold_karats TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.gold_locations TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.gold_items TO authenticated;
GRANT SELECT, INSERT ON public.gold_price_history TO authenticated;
GRANT SELECT ON public.gold_stock_movements TO authenticated;
GRANT SELECT ON public.gold_audit_logs TO authenticated;

GRANT ALL ON public.gold_user_access TO service_role;
GRANT ALL ON public.gold_karats TO service_role;
GRANT ALL ON public.gold_locations TO service_role;
GRANT ALL ON public.gold_items TO service_role;
GRANT ALL ON public.gold_price_history TO service_role;
GRANT ALL ON public.gold_stock_movements TO service_role;
GRANT ALL ON public.gold_audit_logs TO service_role;

-- Seed only the requested standard karats. Re-running the migration is safe.
INSERT INTO public.gold_karats (code, name, karat_value, purity_ratio, sort_order)
VALUES
  ('24', 'عيار 24', 24, 1.0000000000, 1),
  ('22', 'عيار 22', 22, 0.9166666667, 2),
  ('21', 'عيار 21', 21, 0.8750000000, 3),
  ('18', 'عيار 18', 18, 0.7500000000, 4)
ON CONFLICT (code) DO NOTHING;
