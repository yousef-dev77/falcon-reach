-- Keep the shop identity and the automatically provisioned branch name in sync.
-- Preserve genuine separately named branches, their IDs, codes, and all accounting links.
UPDATE public.branches b
SET name=s.shop_name
FROM public.gold_shop_settings s
WHERE b.id=s.branch_id AND b.code='GOLD-TEST'
  AND b.name='فرع الذهب التجريبي' AND b.name IS DISTINCT FROM s.shop_name;

CREATE FUNCTION public.gold_sync_shop_branch_name() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
 IF TG_OP='INSERT' THEN
  UPDATE public.branches SET name=NEW.shop_name
  WHERE id=NEW.branch_id AND code='GOLD-TEST' AND name='فرع الذهب التجريبي'
    AND name IS DISTINCT FROM NEW.shop_name;
 ELSIF OLD.shop_name IS DISTINCT FROM NEW.shop_name THEN
  UPDATE public.branches SET name=NEW.shop_name
  WHERE id=NEW.branch_id AND (name=OLD.shop_name OR (code='GOLD-TEST' AND name='فرع الذهب التجريبي'))
    AND name IS DISTINCT FROM NEW.shop_name;
 END IF;
 RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_sync_shop_branch_name() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER gold_sync_shop_branch_name
AFTER INSERT OR UPDATE OF shop_name ON public.gold_shop_settings
FOR EACH ROW EXECUTE FUNCTION public.gold_sync_shop_branch_name();

CREATE FUNCTION public.gold_rename_shop(_branch_id uuid,_shop_name text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
 IF NOT public.gold_finance_allowed(_branch_id)
   OR NOT public.gold_has_role(ARRAY['owner','manager']::text[],_branch_id) THEN
   RAISE EXCEPTION 'تغيير اسم المحل يتطلب صلاحية المالك أو المدير' USING ERRCODE='42501';
 END IF;
 IF _shop_name IS NULL OR length(btrim(_shop_name)) NOT BETWEEN 1 AND 120 THEN
   RAISE EXCEPTION 'أدخل اسم محل صحيحاً (من 1 إلى 120 حرفاً)' USING ERRCODE='22023';
 END IF;
 PERFORM 1 FROM public.branches WHERE id=_branch_id AND is_active FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'الفرع غير نشط'; END IF;
 UPDATE public.gold_shop_settings SET shop_name=btrim(_shop_name) WHERE branch_id=_branch_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'جهّز المحل أولاً'; END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.gold_rename_shop(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gold_rename_shop(uuid,text) TO authenticated;
