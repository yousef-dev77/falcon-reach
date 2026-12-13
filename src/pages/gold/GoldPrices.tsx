import { FormEvent, useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { CircleDollarSign, Clock3, Loader2, Plus, TrendingDown, TrendingUp } from "lucide-react";
import { toast } from "sonner";
import { supabase } from "@/integrations/supabase/client";
import { useBranch } from "@/contexts/BranchContext";

function amount(value: unknown) {
  const [whole = "0", fraction = ""] = String(value ?? "0").split(".");
  return whole.replace(/\B(?=(\d{3})+(?!\d))/g, ",") + "." + (fraction + "0000").slice(0, 4);
}

export default function GoldPrices({openCreate=false}:{openCreate?:boolean}={}) {
  const qc = useQueryClient();
  const { activeBranch, isLoading: branchLoading } = useBranch();
  const [karatId, setKaratId] = useState("");
  const [buy, setBuy] = useState("");
  const [sell, setSell] = useState("");
  const [currency, setCurrency] = useState("YER");
  const [notes, setNotes] = useState("");
  const [showForm, setShowForm] = useState(openCreate);
  const [errorText, setErrorText] = useState("");

  const karats = useQuery({
    queryKey: ["gold-karats"],
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_karats").select("id,name,karat_value,sort_order").eq("is_active", true).order("sort_order");
      if (error) throw error;
      return data || [];
    },
  });

  const prices = useQuery({
    queryKey: ["gold-price-history", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_price_history")
        .select("id,branch_id,karat_id,currency_code,buy_price_per_gram,sell_price_per_gram,effective_at,source,notes,karat:gold_karats(name,karat_value)")
        .or("branch_id.is.null,branch_id.eq." + activeBranch!.id)
        .order("effective_at", { ascending: false })
        .limit(100);
      if (error) throw error;
      return data || [];
    },
  });

  const latestForKarat = useMemo(() => {
    const result = new Map<string, any>();
    for (const row of prices.data || []) {
      const key = row.karat_id + "|" + row.currency_code;
      const existing = result.get(key);
      if (!existing || (row.branch_id === activeBranch?.id && existing.branch_id === null)) {
        result.set(key, row);
      }
    }
    return result;
  }, [prices.data, activeBranch?.id]);

  const createPrice = useMutation({
    mutationFn: async () => {
      if (!activeBranch?.id) throw new Error("اختر الفرع أولاً.");
      if (!karatId) throw new Error("اختر العيار.");
      const buyValue = Number(buy);
      const sellValue = Number(sell);
      const decimalPattern = /^\d+(?:\.\d{1,4})?$/;
      if (!decimalPattern.test(buy) || !decimalPattern.test(sell) ||
          !Number.isFinite(buyValue) || !Number.isFinite(sellValue) ||
          buyValue <= 0 || sellValue <= 0) {
        throw new Error("أدخل سعري شراء وبيع أكبر من صفر وبحد أقصى أربع منازل عشرية.");
      }
      const { data, error } = await (supabase as any).from("gold_price_history").insert({
        branch_id: activeBranch.id,
        karat_id: karatId,
        currency_code: currency,
        buy_price_per_gram: buy,
        sell_price_per_gram: sell,
        source: "manual",
        notes: notes.trim() || null,
      }).select("id").single();
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await qc.invalidateQueries({ queryKey: ["gold-price-history", activeBranch?.id] });
      await qc.invalidateQueries({ queryKey: ["gold-dashboard-prices", activeBranch?.id] });
      toast.success("تم حفظ السعر الجديد. تم الاحتفاظ بالسعر السابق في السجل.");
      setBuy(""); setSell(""); setNotes(""); setShowForm(false); setErrorText("");
    },
    onError: (error: Error) => {
      setErrorText(error.message);
      toast.error(error.message);
    },
  });

  const submit = (event: FormEvent<HTMLFormElement>) => { event.preventDefault(); setErrorText(""); createPrice.mutate(); };

  if (branchLoading) return <div className="gold-panel p-10 text-center gold-muted">جارٍ تحميل الفروع...</div>;
  if (!activeBranch) return <div className="gold-panel p-8 text-center"><CircleDollarSign className="mx-auto gold-accent" size={26}/><h2 className="mt-3 font-bold">اختر الفرع أولاً</h2><p className="mt-2 text-sm gold-muted">حدد الفرع لعرض أسعار الذهب الخاصة به.</p></div>;

  return <div className="space-y-5">
    <div className="flex flex-wrap items-start justify-between gap-3"><div><div className="mb-2 inline-flex items-center gap-2 text-xs gold-accent"><CircleDollarSign size={15}/> التسعير اليومي</div><h1 className="text-2xl font-extrabold">أسعار الذهب</h1><p className="mt-1 text-sm gold-muted">أسعار شراء وبيع الجرام لكل عيار، مع سجل تاريخي لا يستبدل الأسعار السابقة.</p></div><button type="button" className="gold-primary-button" onClick={() => {setShowForm(!showForm);setErrorText("");}}><Plus size={16}/> {showForm ? "إغلاق" : "تحديث الأسعار"}</button></div>

    <div className="grid grid-cols-1 gap-3 sm:grid-cols-3"><div className="gold-panel p-4"><div className="text-xs gold-muted">العيارات المفعلة</div><div className="mt-2 text-2xl font-extrabold">{karats.data?.length ?? "—"}</div></div><div className="gold-panel p-4"><div className="text-xs gold-muted">تحديثات الأسعار المحفوظة</div><div className="mt-2 text-2xl font-extrabold">{prices.data?.length ?? "—"}</div></div><div className="gold-panel p-4"><div className="text-xs gold-muted">نطاق التسعير</div><div className="mt-2 text-lg font-bold">{activeBranch.name}</div></div></div>

    {showForm && <section className="gold-panel p-5"><div className="mb-4"><h2 className="font-bold">إضافة سعر جديد</h2><p className="mt-1 text-xs gold-muted">يُسجل السعر بتاريخ ووقت الحفظ، ولا يتم تعديل السجلات السابقة.</p></div><form onSubmit={submit} className="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-4"><label className="gold-field">العيار *<select className="gold-form-input" value={karatId} onChange={e => setKaratId(e.target.value)} required><option value="">اختر العيار</option>{(karats.data || []).map((k: any) => <option key={k.id} value={k.id}>{k.name}</option>)}</select></label><label className="gold-field">سعر الشراء للجرام *<input className="gold-form-input" type="number" min="0.0001" step="0.0001" value={buy} onChange={e => setBuy(e.target.value)} required placeholder="0.0000"/></label><label className="gold-field">سعر البيع للجرام *<input className="gold-form-input" type="number" min="0.0001" step="0.0001" value={sell} onChange={e => setSell(e.target.value)} required placeholder="0.0000"/></label><label className="gold-field">العملة<select className="gold-form-input" value={currency} onChange={e => setCurrency(e.target.value)}><option value="YER">YER — ريال يمني</option><option value="SAR">SAR — ريال سعودي</option><option value="USD">USD — دولار أمريكي</option></select></label><label className="gold-field sm:col-span-2 xl:col-span-4">ملاحظات<input className="gold-form-input" value={notes} onChange={e => setNotes(e.target.value)} placeholder="مصدر السعر أو ملاحظات التحديث"/></label>{errorText && <div className="sm:col-span-2 xl:col-span-4 rounded-lg border border-red-300 bg-red-50 p-3 text-xs text-red-700">{errorText}</div>}<div className="sm:col-span-2 xl:col-span-4 flex justify-end gap-2 border-t pt-4" style={{borderColor:"var(--gold-border)"}}><button type="button" className="gold-secondary-button" onClick={() => setShowForm(false)}>إلغاء</button><button type="submit" className="gold-primary-button" disabled={createPrice.isPending}>{createPrice.isPending ? <Loader2 size={15} className="animate-spin"/> : <Plus size={15}/>} حفظ السعر الجديد</button></div></form></section>}

    <section className="gold-panel overflow-hidden"><div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><h2 className="font-bold">السعر المعتمد حالياً لكل عيار</h2><p className="mt-1 text-xs gold-muted">يُفضّل سعر الفرع على السعر العام عند توفره.</p></div>{karats.isLoading || prices.isLoading ? <div className="p-10 text-center text-sm gold-muted"><Loader2 className="mx-auto mb-2 animate-spin"/>جارٍ تحميل الأسعار...</div> : karats.isError || prices.isError ? <div className="p-5 text-sm text-red-600">تعذر تحميل بيانات الأسعار.</div> : <div className="grid grid-cols-1 gap-3 p-4 sm:grid-cols-2 xl:grid-cols-4">{(karats.data || []).map((karat: any) => { const rows = ["YER", "SAR", "USD"].map(code => latestForKarat.get(karat.id + "|" + code)).filter(Boolean); return <div key={karat.id} className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)"}}><div className="flex items-center justify-between"><span className="font-bold">{karat.name}</span><span className="gold-stat-icon"><CircleDollarSign size={18}/></span></div>{rows.length ? rows.map((row: any) => <div key={row.currency_code} className="mt-3 border-t pt-3" style={{borderColor:"var(--gold-border)"}}><div className="flex items-center justify-between gap-2"><span className="text-[10px] gold-muted">{row.currency_code}</span><span className="text-[10px] gold-muted">{row.branch_id ? "سعر الفرع" : "سعر عام"}</span></div><div className="mt-2 flex items-center justify-between gap-2"><span className="text-[11px] gold-muted flex items-center gap-1"><TrendingDown size={13}/> شراء</span><strong className="tabular-nums">{amount(row.buy_price_per_gram)}</strong></div><div className="mt-1 flex items-center justify-between gap-2"><span className="text-[11px] gold-muted flex items-center gap-1"><TrendingUp size={13}/> بيع</span><strong className="tabular-nums gold-accent">{amount(row.sell_price_per_gram)}</strong></div><div className="mt-1 text-[9px] gold-muted"><Clock3 size={10} className="ml-1 inline"/>{new Date(row.effective_at).toLocaleString("ar-YE")}</div></div>) : <div className="mt-5 text-xs gold-muted">لم يتم تسجيل سعر لهذا العيار.</div>}</div>;})}</div>}</section>

    <section className="gold-panel overflow-hidden"><div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><h2 className="font-bold">سجل تحديثات الأسعار</h2><p className="mt-1 text-xs gold-muted">آخر 100 تحديث للفرع والأسعار العامة المتاحة.</p></div>{prices.isLoading ? <div className="p-8 text-center text-sm gold-muted">جارٍ التحميل...</div> : <div className="overflow-x-auto"><table className="w-full min-w-[650px] text-sm"><thead><tr className="text-right text-[11px] gold-muted" style={{background:"var(--gold-surface-muted)"}}>{["التاريخ والوقت","العيار","سعر الشراء","سعر البيع","العملة","المصدر"].map(x => <th key={x} className="px-4 py-3 font-semibold">{x}</th>)}</tr></thead><tbody>{(prices.data || []).map((row: any) => <tr key={row.id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="px-4 py-3 text-xs">{new Date(row.effective_at).toLocaleString("ar-YE")}</td><td className="px-4 py-3 font-semibold">{row.karat?.name || "—"}</td><td className="px-4 py-3 tabular-nums">{amount(row.buy_price_per_gram)}</td><td className="px-4 py-3 tabular-nums gold-accent">{amount(row.sell_price_per_gram)}</td><td className="px-4 py-3 text-xs">{row.currency_code}</td><td className="px-4 py-3 text-xs">{row.source === "manual" ? "يدوي" : row.source}</td></tr>)}</tbody></table></div>}</section>
  </div>;
}
