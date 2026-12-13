import { FormEvent, useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Barcode, Copy, Gem, Loader2, MapPin, Package, Plus, Search, X } from "lucide-react";
import { toast } from "sonner";
import { supabase } from "@/integrations/supabase/client";
import { useBranch } from "@/contexts/BranchContext";
import { calculateNetGoldWeight, sumGoldWeights } from "@/features/gold/goldCalculations";

const EMPTY = {
  item_code: "", barcode: "", name: "", item_type: "jewelry",
  item_condition: "new", karat_id: "", gross_weight: "", stone_weight: "0",
  location_id: "", labor_mode: "per_gram", labor_value: "0",
  purchase_cost: "0", currency_code: "YER", description: "", notes: "",
};

const TYPES: Record<string, string> = { jewelry: "مجوهرات", scrap: "ذهب كسر", bullion: "سبائك", coin: "عملات ذهبية" };
const STATUSES: Record<string, string> = { available: "متاح للبيع", reserved: "محجوز", sold: "مباع", melted: "تم صهره", workshop: "لدى الورشة", repair: "صيانة", transit: "قيد النقل", quarantined: "موقوف" };

function weight(value: unknown) {
  const [whole = "0", fraction = ""] = String(value ?? "0").split(".");
  return whole.replace(/\B(?=(\d{3})+(?!\d))/g, ",") + "." + (fraction + "000").slice(0, 3);
}
function money(value: unknown) {
  const [whole = "0", fraction = ""] = String(value ?? "0").split(".");
  return whole.replace(/\B(?=(\d{3})+(?!\d))/g, ",") + "." + (fraction + "00").slice(0, 2);
}

export default function GoldInventory({openCreate=false}:{openCreate?:boolean}={}) {
  const qc = useQueryClient();
  const { activeBranch, isLoading: branchLoading } = useBranch();
  const [form, setForm] = useState(EMPTY);
  const [showForm, setShowForm] = useState(openCreate);
  const [search, setSearch] = useState("");
  const [status, setStatus] = useState("all");
  const [formError, setFormError] = useState("");
  const [repeat, setRepeat] = useState(false);

  const karats = useQuery({
    queryKey: ["gold-karats"],
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_karats").select("id,name,karat_value").eq("is_active", true).order("sort_order");
      if (error) throw error;
      return data || [];
    },
  });
  const locations = useQuery({
    queryKey: ["gold-locations", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_locations").select("id,name").eq("branch_id", activeBranch!.id).eq("is_active", true).order("name");
      if (error) throw error;
      return data || [];
    },
  });
  const items = useQuery({
    queryKey: ["gold-items", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_items").select("id,item_code,barcode,name,item_type,item_condition,gross_weight,stone_weight,net_gold_weight,purchase_cost,currency_code,karat_id,location_id,labor_mode,labor_value,description,notes,status,created_at,karat:gold_karats(name,karat_value),location:gold_locations(name)").eq("branch_id", activeBranch!.id).order("created_at", { ascending: false });
      if (error) throw error;
      return data || [];
    },
  });

  const createItem = useMutation({
    mutationFn: async () => {
      if (!activeBranch?.id) throw new Error("اختر الفرع أولاً.");
      const net = calculateNetGoldWeight(form.gross_weight, form.stone_weight || "0");
      if (Number(net) <= 0) throw new Error("صافي وزن الذهب يجب أن يكون أكبر من صفر.");
      if (!form.karat_id) throw new Error("اختر العيار.");
      const { data, error } = await (supabase as any).rpc("gold_create_item", {
        _branch_id: activeBranch.id,
        _location_id: form.location_id || null,
        _item_code: form.item_code.trim(),
        _barcode: form.barcode.trim() || null,
        _name: form.name.trim(),
        _item_type: form.item_type,
        _item_condition: form.item_condition,
        _karat_id: form.karat_id,
        _gross_weight: form.gross_weight,
        _stone_weight: form.stone_weight || "0",
        _labor_mode: form.labor_mode,
        _labor_value: form.labor_value || "0",
        _purchase_cost: form.purchase_cost || "0",
        _currency_code: form.currency_code,
        _image_url: null,
        _description: form.description.trim() || null,
        _notes: form.notes.trim() || null,
      });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await qc.invalidateQueries({ queryKey: ["gold-items", activeBranch?.id] });
      await qc.invalidateQueries({ queryKey: ["gold-dashboard-items", activeBranch?.id] });
      toast.success("تمت إضافة القطعة وإنشاء حركتها الافتتاحية.");
      setForm(old => repeat ? {...old,item_code:"",barcode:""} : EMPTY);
      setShowForm(repeat);
      setFormError("");
    },
    onError: (error: Error) => {
      setFormError(error.message);
      toast.error(error.message);
    },
  });

  const duplicate = (item: any) => {
    setForm({...EMPTY,name:item.name,item_type:item.item_type,item_condition:item.item_condition,karat_id:item.karat_id || "",location_id:item.location_id || "",gross_weight:String(item.gross_weight),stone_weight:String(item.stone_weight ?? 0),labor_mode:item.labor_mode,labor_value:String(item.labor_value ?? 0),purchase_cost:String(item.purchase_cost ?? 0),currency_code:item.currency_code,description:item.description || "",notes:item.notes || ""});
    setFormError("");setShowForm(true);window.scrollTo({top:0,behavior:"smooth"});
    toast.info("تم نسخ البيانات. أدخل رمزاً جديداً وراجع الوزن والتكلفة قبل الحفظ.");
  };

  const rows = useMemo(() => (items.data || []).filter((item: any) => {
    const q = search.trim().toLocaleLowerCase();
    const found = !q || [item.name, item.item_code, item.barcode || "", item.karat?.name || ""].some((v: string) => v.toLocaleLowerCase().includes(q));
    return found && (status === "all" || item.status === status);
  }), [items.data, search, status]);

  const availableWeight = sumGoldWeights((items.data || []).filter((x: any) => x.status === "available").map((x: any) => String(x.net_gold_weight)));
  const netPreview = (() => {
    try { return form.gross_weight ? calculateNetGoldWeight(form.gross_weight, form.stone_weight || "0") : "0.000"; }
    catch { return "—"; }
  })();

  const set = (key: keyof typeof EMPTY, value: string) => setForm((old) => ({ ...old, [key]: value }));
  const submit = (event: FormEvent<HTMLFormElement>) => { event.preventDefault(); setFormError(""); createItem.mutate(); };

  if (branchLoading) return <div className="gold-panel p-10 text-center gold-muted">جارٍ تحميل الفروع...</div>;
  if (!activeBranch) return <div className="gold-panel p-8 text-center"><MapPin className="mx-auto gold-accent" size={26}/><h2 className="mt-3 font-bold">اختر الفرع أولاً</h2><p className="mt-2 text-sm gold-muted">حدد الفرع من الشريط العلوي لعرض مخزونه.</p></div>;

  return <div className="space-y-5">
    <div className="flex flex-wrap items-start justify-between gap-3">
      <div><div className="mb-2 inline-flex items-center gap-2 text-xs gold-accent"><Gem size={15}/> إدارة المخزون</div><h1 className="text-2xl font-extrabold">الأصناف والقطع الذهبية</h1><p className="mt-1 text-sm gold-muted">بطاقة مستقلة لكل قطعة، مع وزن صافٍ وحركة افتتاحية تلقائية.</p></div>
      <button className="gold-primary-button" type="button" onClick={() => { if(!showForm){setForm(EMPTY);setRepeat(false);}setShowForm(!showForm); setFormError(""); }}>{showForm ? <X size={16}/> : <Plus size={16}/>} {showForm ? "إغلاق النموذج" : "إضافة قطعة"}</button>
    </div>

    <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
      <div className="gold-panel p-4"><div className="text-xs gold-muted">إجمالي القطع</div><div className="mt-2 text-2xl font-extrabold">{items.isLoading ? "..." : (items.data || []).length}</div></div>
      <div className="gold-panel p-4"><div className="text-xs gold-muted">القطع المتاحة</div><div className="mt-2 text-2xl font-extrabold">{items.isLoading ? "..." : (items.data || []).filter((x: any) => x.status === "available").length}</div></div>
      <div className="gold-panel p-4"><div className="text-xs gold-muted">صافي وزن المتاح</div><div className="mt-2 text-2xl font-extrabold tabular-nums">{items.isLoading ? "..." : weight(availableWeight)} <small className="text-xs gold-muted">جرام</small></div></div>
    </div>

    {showForm && <section className="gold-panel p-5">
      <div className="mb-4 flex items-center justify-between"><div><h2 className="font-bold">بطاقة قطعة جديدة</h2><p className="mt-1 text-xs gold-muted">إنشاء القطعة وحركة رصيدها الافتتاحي في معاملة واحدة.</p></div><div className="gold-stat-icon"><Package size={20}/></div></div>
      <form onSubmit={submit} className="space-y-4">
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-4">
          <label className="gold-field">رمز القطعة *<input className="gold-form-input" value={form.item_code} onChange={e => set("item_code",e.target.value)} maxLength={60} required placeholder="G-0001"/></label>
          <label className="gold-field">الباركود<div className="relative"><Barcode size={15} className="absolute right-3 top-3 gold-muted"/><input className="gold-form-input pr-9" value={form.barcode} onChange={e => set("barcode",e.target.value)} maxLength={100}/></div></label>
          <label className="gold-field sm:col-span-2">اسم القطعة *<input className="gold-form-input" value={form.name} onChange={e => set("name",e.target.value)} required maxLength={180} placeholder="خاتم، سلسلة، سبيكة..."/></label>
          <label className="gold-field">نوع القطعة<select className="gold-form-input" value={form.item_type} onChange={e => set("item_type",e.target.value)}><option value="jewelry">مجوهرات</option><option value="scrap">ذهب كسر</option><option value="bullion">سبائك</option><option value="coin">عملات ذهبية</option></select></label>
          <label className="gold-field">حالة القطعة<select className="gold-form-input" value={form.item_condition} onChange={e => set("item_condition",e.target.value)}><option value="new">جديد</option><option value="used">مستعمل</option><option value="scrap">كسر</option><option value="investment">استثماري</option></select></label>
          <label className="gold-field">العيار *<select className="gold-form-input" value={form.karat_id} onChange={e => set("karat_id",e.target.value)} required><option value="">اختر العيار</option>{(karats.data || []).map((k: any) => <option key={k.id} value={k.id}>{k.name}</option>)}</select></label>
          <label className="gold-field">موقع التخزين<select className="gold-form-input" value={form.location_id} onChange={e => set("location_id",e.target.value)}><option value="">غير محدد</option>{(locations.data || []).map((l: any) => <option key={l.id} value={l.id}>{l.name}</option>)}</select></label>
          <label className="gold-field">الوزن الإجمالي (جرام) *<input className="gold-form-input" type="number" min="0.001" step="0.001" value={form.gross_weight} onChange={e => set("gross_weight",e.target.value)} required placeholder="0.000"/></label>
          <label className="gold-field">وزن الأحجار (جرام)<input className="gold-form-input" type="number" min="0" step="0.001" value={form.stone_weight} onChange={e => set("stone_weight",e.target.value)}/></label>
          <div className="rounded-xl border p-3" style={{borderColor:"var(--gold-border)",background:"var(--gold-surface-muted)"}}><div className="text-[11px] gold-muted">صافي وزن الذهب</div><div className="mt-1 text-lg font-extrabold gold-accent tabular-nums">{netPreview} <small className="text-xs">جم</small></div></div>
          <label className="gold-field">طريقة المصنعية<select className="gold-form-input" value={form.labor_mode} onChange={e => set("labor_mode",e.target.value)}><option value="per_gram">لكل جرام</option><option value="fixed_piece">مبلغ ثابت للقطعة</option></select></label>
          <label className="gold-field">قيمة المصنعية ({form.currency_code})<input className="gold-form-input" type="number" min="0" step="0.0001" value={form.labor_value} onChange={e => set("labor_value",e.target.value)}/></label>
          <label className="gold-field">تكلفة الشراء الأولية ({form.currency_code})<input className="gold-form-input" type="number" min="0" step="0.01" value={form.purchase_cost} onChange={e => set("purchase_cost",e.target.value)}/></label>
          <label className="gold-field">العملة<select className="gold-form-input" value={form.currency_code} onChange={e => set("currency_code",e.target.value)}><option value="YER">YER — ريال يمني</option><option value="SAR">SAR — ريال سعودي</option><option value="USD">USD — دولار أمريكي</option></select></label>
          <label className="gold-field sm:col-span-2">وصف القطعة<input className="gold-form-input" value={form.description} onChange={e => set("description",e.target.value)} placeholder="وصف أو تفاصيل الفصوص"/></label>
          <label className="gold-field sm:col-span-2">ملاحظات داخلية<input className="gold-form-input" value={form.notes} onChange={e => set("notes",e.target.value)}/></label>
        </div>
        {(formError || karats.isError) && <div className="rounded-lg border border-red-300 bg-red-50 p-3 text-xs text-red-700">{formError || (karats.error as Error).message}</div>}
        <label className="flex items-center gap-2 text-sm"><input type="checkbox" checked={repeat} onChange={e=>setRepeat(e.target.checked)}/> حفظ وإضافة قطعة مماثلة (رمز وباركود جديدان)</label>
        <div className="flex justify-end gap-2 border-t pt-4" style={{borderColor:"var(--gold-border)"}}><button type="button" className="gold-secondary-button" onClick={() => setShowForm(false)}>إلغاء</button><button type="submit" className="gold-primary-button" disabled={createItem.isPending || karats.isLoading}>{createItem.isPending ? <Loader2 size={15} className="animate-spin"/> : <Plus size={15}/>} حفظ وإنشاء الرصيد الافتتاحي</button></div>
      </form>
    </section>}

    <section className="gold-panel overflow-hidden">
      <div className="flex flex-wrap items-center justify-between gap-3 border-b p-4" style={{borderColor:"var(--gold-border)"}}>
        <div><h2 className="font-bold">سجل القطع</h2><p className="mt-1 text-xs gold-muted">الفرع: {activeBranch.name}</p></div>
        <div className="flex flex-wrap gap-2"><div className="relative"><Search size={15} className="absolute right-3 top-3 gold-muted"/><input className="gold-form-input min-w-[190px] pr-9" value={search} onChange={e => setSearch(e.target.value)} placeholder="بحث بالاسم أو الرمز"/></div><select className="gold-form-input min-w-[135px]" value={status} onChange={e => setStatus(e.target.value)}><option value="all">كل الحالات</option><option value="available">متاح للبيع</option><option value="reserved">محجوز</option><option value="workshop">لدى الورشة</option><option value="repair">صيانة</option><option value="sold">مباع</option><option value="melted">تم صهره</option></select></div>
      </div>
      {items.isLoading ? <div className="p-10 text-center text-sm gold-muted"><Loader2 className="mx-auto mb-2 animate-spin"/>جارٍ تحميل القطع...</div> : items.isError ? <div className="p-6 text-sm text-red-600">تعذر تحميل القطع: {(items.error as Error).message}</div> : rows.length === 0 ? <div className="p-12 text-center"><Gem size={25} className="mx-auto gold-accent"/><h3 className="mt-3 font-bold">لا توجد قطع مطابقة</h3><p className="mt-1 text-xs gold-muted">أضف أول قطعة أو غيّر كلمات البحث.</p></div> : <div className="overflow-x-auto"><table className="w-full min-w-[850px] text-sm"><thead><tr className="text-right text-[11px] gold-muted" style={{background:"var(--gold-surface-muted)"}}>{["القطعة","النوع","العيار","الإجمالي","الأحجار","الصافي","الموقع","الحالة","التكلفة","الإجراءات"].map(h => <th key={h} className="px-4 py-3 font-semibold">{h}</th>)}</tr></thead><tbody>{rows.map((item: any) => <tr key={item.id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="px-4 py-3"><div className="font-semibold">{item.name}</div><div className="mt-1 text-[10px] gold-muted">{item.item_code}{item.barcode ? " · " + item.barcode : ""}</div></td><td className="px-4 py-3 text-xs">{TYPES[item.item_type] || item.item_type}</td><td className="px-4 py-3 font-semibold">{item.karat?.name || "—"}</td><td className="px-4 py-3 tabular-nums">{weight(item.gross_weight)}</td><td className="px-4 py-3 tabular-nums">{weight(item.stone_weight)}</td><td className="px-4 py-3 font-bold gold-accent tabular-nums">{weight(item.net_gold_weight)}</td><td className="px-4 py-3 text-xs">{item.location?.name || "—"}</td><td className="px-4 py-3"><span className="rounded-full border px-2 py-1 text-[10px]" style={{borderColor:"var(--gold-border)"}}>{STATUSES[item.status] || item.status}</span></td><td className="px-4 py-3 text-xs tabular-nums">{money(item.purchase_cost)} {item.currency_code}</td><td className="px-4 py-3"><button type="button" className="gold-secondary-button whitespace-nowrap" onClick={()=>duplicate(item)} disabled={createItem.isPending}><Copy size={14}/> نسخ كقطعة جديدة</button></td></tr>)}</tbody></table></div>}
      <div className="border-t px-4 py-3 text-[10px] gold-muted" style={{borderColor:"var(--gold-border)"}}>عرض {rows.length} من {(items.data || []).length} قطعة. تعديل الأوزان أو حذف القطع لا يتم مباشرة؛ بل عبر مستندات مخزنية معتمدة تحفظ أثر كل حركة.</div>
    </section>
  </div>;
}
