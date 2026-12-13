-- Internal melting of same-karat, same-currency scrap into one stock item.
-- No external custody or assay/conversion is implied; preserve historical cost.
ALTER TABLE public.gold_items DROP CONSTRAINT IF EXISTS gold_items_status_check;
ALTER TABLE public.gold_items ADD CONSTRAINT gold_items_status_check
 CHECK (status IN ('available','reserved','sold','workshop','repair','transit','quarantined','melted'));

CREATE TABLE public.gold_melting_batches (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 branch_id uuid NOT NULL REFERENCES public.branches(id),
 location_id uuid NOT NULL REFERENCES public.gold_locations(id),
 karat_id uuid NOT NULL REFERENCES public.gold_karats(id),
 output_item_id uuid NOT NULL UNIQUE REFERENCES public.gold_items(id),
 input_weight numeric(18,3) NOT NULL CHECK(input_weight>0),
 output_weight numeric(18,3) NOT NULL CHECK(output_weight>0 AND output_weight<=input_weight),
 loss_weight numeric(18,3) GENERATED ALWAYS AS (input_weight-output_weight) STORED,
 cost_amount numeric(18,2) NOT NULL CHECK(cost_amount>=0),
 currency_code char(3) NOT NULL,
 reason text NOT NULL,
 created_by uuid NOT NULL REFERENCES auth.users(id),
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.gold_melting_inputs (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 branch_id uuid NOT NULL REFERENCES public.branches(id),
 batch_id uuid NOT NULL REFERENCES public.gold_melting_batches(id),
 item_id uuid NOT NULL UNIQUE REFERENCES public.gold_items(id),
 item_code_snapshot text NOT NULL,
 gross_weight numeric(18,3) NOT NULL,
 stone_weight numeric(18,3) NOT NULL,
 net_weight numeric(18,3) NOT NULL CHECK(net_weight>0),
 cost_amount numeric(18,2) NOT NULL CHECK(cost_amount>=0)
);
CREATE INDEX ON public.gold_melting_batches(branch_id,created_at DESC);
CREATE INDEX ON public.gold_melting_inputs(batch_id);
ALTER TABLE public.gold_melting_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_melting_inputs ENABLE ROW LEVEL SECURITY;
CREATE POLICY gold_melting_batches_read ON public.gold_melting_batches FOR SELECT TO authenticated USING(public.gold_has_access(branch_id));
CREATE POLICY gold_melting_inputs_read ON public.gold_melting_inputs FOR SELECT TO authenticated USING(public.gold_has_access(branch_id));
REVOKE ALL ON public.gold_melting_batches,public.gold_melting_inputs FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.gold_melting_batches,public.gold_melting_inputs TO authenticated;
GRANT ALL ON public.gold_melting_batches,public.gold_melting_inputs TO service_role;
CREATE TRIGGER trg_gold_melting_batches_audit AFTER INSERT OR UPDATE OR DELETE ON public.gold_melting_batches FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();
CREATE TRIGGER trg_gold_melting_inputs_audit AFTER INSERT OR UPDATE OR DELETE ON public.gold_melting_inputs FOR EACH ROW EXECUTE FUNCTION public.gold_capture_audit();

CREATE OR REPLACE FUNCTION public.gold_melt_scrap(
 _branch_id uuid, _location_id uuid, _item_ids uuid[], _output_weight numeric,
 _output_name text, _reason text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public
AS $function$
DECLARE
 _i public.gold_items%ROWTYPE;
 _karat_id uuid;
 _currency char(3);
 _weight numeric(18,3):=0;
 _cost numeric(18,2):=0;
 _count integer:=0;
 _output_id uuid;
 _batch_id uuid;
 _code text;
BEGIN
 IF auth.uid() IS NULL OR _branch_id IS NULL OR NOT public.gold_has_role(ARRAY['owner','manager']::text[],_branch_id) THEN
  RAISE EXCEPTION 'اعتماد الصهر يتطلب صلاحية المالك أو المدير.' USING ERRCODE='42501';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM public.branches WHERE id=_branch_id AND is_active) OR
    NOT EXISTS(SELECT 1 FROM public.gold_locations WHERE id=_location_id AND branch_id=_branch_id AND is_active) THEN
  RAISE EXCEPTION 'الفرع أو موقع الاستلام غير نشط.' USING ERRCODE='22023';
 END IF;
 IF COALESCE(cardinality(_item_ids),0)=0 OR cardinality(_item_ids)>100 OR array_position(_item_ids,NULL::uuid) IS NOT NULL OR
    cardinality(_item_ids)<>(SELECT count(DISTINCT x) FROM unnest(_item_ids) x) THEN
  RAISE EXCEPTION 'حدد من قطعة إلى 100 قطعة دون تكرار.' USING ERRCODE='22023';
 END IF;
 IF _output_weight IS NULL OR _output_weight::text IN ('NaN','Infinity','-Infinity') OR _output_weight<=0 OR _output_weight<>round(_output_weight,3)
    OR NULLIF(btrim(_output_name),'') IS NULL OR char_length(btrim(_output_name))>180
    OR NULLIF(btrim(_reason),'') IS NULL OR char_length(btrim(_reason))>500 THEN
  RAISE EXCEPTION 'أدخل الوزن الناتج بثلاث منازل واسم السبيكة وبيان العملية.' USING ERRCODE='22023';
 END IF;
 FOR _i IN SELECT * FROM public.gold_items WHERE id=ANY(_item_ids) ORDER BY id FOR UPDATE LOOP
  IF _i.branch_id<>_branch_id OR _i.status<>'available' OR _i.item_type<>'scrap' OR _i.net_gold_weight<=0
     OR _i.location_id IS NULL OR NOT EXISTS(SELECT 1 FROM public.gold_locations WHERE id=_i.location_id AND branch_id=_branch_id AND is_active) THEN
   RAISE EXCEPTION 'إحدى القطع ليست كسراً متاحاً في موقع نشط بالفرع.' USING ERRCODE='22023';
  END IF;
  IF EXISTS(SELECT 1 FROM public.gold_workshop_order_lines WHERE item_id=_i.id AND status IN ('draft','sent')) THEN
   RAISE EXCEPTION 'إحدى القطع مرتبطة بأمر ورشة مفتوح.' USING ERRCODE='22023';
  END IF;
  IF _count=0 THEN _karat_id:=_i.karat_id; _currency:=_i.currency_code; END IF;
  IF _i.karat_id<>_karat_id OR _i.currency_code<>_currency THEN
   RAISE EXCEPTION 'الصهر الداخلي يتطلب عياراً واحداً وعملة تكلفة واحدة.' USING ERRCODE='22023';
  END IF;
  _weight:=_weight+_i.net_gold_weight;
  _cost:=_cost+_i.purchase_cost;
  _count:=_count+1;
 END LOOP;
 IF _count<>cardinality(_item_ids) OR _output_weight>_weight THEN
  RAISE EXCEPTION 'إحدى القطع غير موجودة أو الوزن الناتج يتجاوز وزن الذهب الداخل.' USING ERRCODE='22023';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM public.gold_karats WHERE id=_karat_id AND is_active) THEN
  RAISE EXCEPTION 'عيار الذهب غير نشط.' USING ERRCODE='22023';
 END IF;
 _code:='MELT-'||upper(replace(gen_random_uuid()::text,'-',''));
 INSERT INTO public.gold_items(branch_id,location_id,item_code,barcode,name,item_type,item_condition,karat_id,gross_weight,stone_weight,labor_mode,labor_value,purchase_cost,currency_code,status,created_by,updated_by)
 VALUES(_branch_id,_location_id,_code,_code,btrim(_output_name),'bullion','investment',_karat_id,_output_weight,0,'per_gram',0,_cost,_currency,'available',auth.uid(),auth.uid()) RETURNING id INTO _output_id;
 INSERT INTO public.gold_melting_batches(branch_id,location_id,karat_id,output_item_id,input_weight,output_weight,cost_amount,currency_code,reason,created_by)
 VALUES(_branch_id,_location_id,_karat_id,_output_id,_weight,_output_weight,_cost,_currency,btrim(_reason),auth.uid()) RETURNING id INTO _batch_id;
 FOR _i IN SELECT * FROM public.gold_items WHERE id=ANY(_item_ids) ORDER BY id LOOP
  INSERT INTO public.gold_melting_inputs(branch_id,batch_id,item_id,item_code_snapshot,gross_weight,stone_weight,net_weight,cost_amount)
  VALUES(_branch_id,_batch_id,_i.id,_i.item_code,_i.gross_weight,_i.stone_weight,_i.net_gold_weight,_i.purchase_cost);
  INSERT INTO public.gold_stock_movements(branch_id,location_id,item_id,item_code_snapshot,item_name_snapshot,karat_id,movement_type,direction,gross_weight,stone_weight,reference_type,reference_id,notes,created_by)
  VALUES(_branch_id,_i.location_id,_i.id,_i.item_code,_i.name,_karat_id,'melting_out','out',_i.gross_weight,_i.stone_weight,'gold_melting',_batch_id,btrim(_reason),auth.uid());
  UPDATE public.gold_items SET status='melted',updated_by=auth.uid() WHERE id=_i.id;
 END LOOP;
 INSERT INTO public.gold_stock_movements(branch_id,location_id,item_id,item_code_snapshot,item_name_snapshot,karat_id,movement_type,direction,gross_weight,stone_weight,reference_type,reference_id,notes,created_by)
 VALUES(_branch_id,_location_id,_output_id,_code,btrim(_output_name),_karat_id,'melting_in','in',_output_weight,0,'gold_melting',_batch_id,btrim(_reason),auth.uid());
 RETURN _batch_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.gold_melt_scrap(uuid,uuid,uuid[],numeric,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_melt_scrap(uuid,uuid,uuid[],numeric,text,text) TO authenticated,service_role;
