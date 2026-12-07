import { FormEvent, useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  CheckCircle2, FileText, Gem, Loader2, Plus, Receipt,
  ShieldCheck, Trash2, UserRound, XCircle
} from "lucide-react";
import { toast } from "sonner";
import { supabase } from "@/integrations/supabase/client";
import { useBranch } from "@/contexts/BranchContext";
import { calculateGoldQuote } from "@/features/gold/goldCalculations";

type AnyRow = Record<string, any>;
type PaymentMethod = "cash" | "bank_transfer" | "card" | "other";
type PaymentDraft = {
  method: PaymentMethod;
  amount: string;
  cashBoxId: string;
  bankAccountId: string;
  reference: string;
};
type ScrapLineDraft = {
  karatId: string;
  itemName: string;
  grossWeight: string;
  stoneWeight: string;
  deductionAmount: string;
};

const STATUS_LABELS: Record<string, string> = {
  draft: "مسودة",
  confirmed: "مؤكدة",
  cancelled: "ملغاة",
};
const PAYMENT_LABELS: Record<string, string> = {
  cash: "نقداً",
  bank_transfer: "تحويل بنكي",
  card: "بطاقة",
  other: "أخرى",
};

function money(value: unknown) {
  return Number(value ?? 0).toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
}
function weight(value: unknown) {
  const raw = String(value ?? "0");
  const negative = raw.startsWith("-");
  const clean = negative ? raw.slice(1) : raw;
  const [whole = "0", fraction = ""] = clean.split(".");
  return (negative ? "-" : "") + whole.replace(/\B(?=(\d{3})+(?!\d))/g, ",") + "." + (fraction + "000").slice(0, 3);
}
function dateLabel(value: string) {
  return new Date(value).toLocaleDateString("ar-YE");
}
function statusClass(status: string) {
  if (status === "confirmed") return "border-emerald-500/40 text-emerald-700 dark:text-emerald-300";
  if (status === "cancelled") return "border-red-500/40 text-red-600 dark:text-red-300";
  return "border-amber-500/40 text-amber-700 dark:text-amber-300";
}
function emptyPayment(): PaymentDraft {
  return { method: "cash", amount: "", cashBoxId: "", bankAccountId: "", reference: "" };
}

export default function GoldScrapPurchases() {
  const qc = useQueryClient();
  const { activeBranch, isLoading: branchLoading } = useBranch();
  const [showForm, setShowForm] = useState(false);
  const [purchaseDate, setPurchaseDate] = useState(new Date().toISOString().slice(0, 10));
  const [locationId, setLocationId] = useState("");
  const [sellerName, setSellerName] = useState("");
  const [sellerPhone, setSellerPhone] = useState("");
  const [sellerAddress, setSellerAddress] = useState("");
  const [idType, setIdType] = useState("national_id");
  const [idNumber, setIdNumber] = useState("");
  const [currency, setCurrency] = useState("YER");
  const [notes, setNotes] = useState("");
  const [selectedKaratId, setSelectedKaratId] = useState("");
  const [lines, setLines] = useState<ScrapLineDraft[]>([]);
  const [payments, setPayments] = useState<PaymentDraft[]>([]);
  const [formError, setFormError] = useState("");

  const karatsQuery = useQuery({
    queryKey: ["gold-karats"],
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_karats")
        .select("id,name,karat_value").eq("is_active", true).order("sort_order");
      if (error) throw error;
      return data || [];
    },
  });
  const locationsQuery = useQuery({
    queryKey: ["gold-locations", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_locations")
        .select("id,name,location_code,location_type").eq("branch_id", activeBranch!.id)
        .eq("is_active", true).order("name");
      if (error) throw error;
      return data || [];
    },
  });
  const pricesQuery = useQuery({
    queryKey: ["gold-scrap-buy-prices", activeBranch?.id, currency],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_price_history")
        .select("id,branch_id,karat_id,currency_code,buy_price_per_gram,effective_at")
        .eq("currency_code", currency)
        .or("branch_id.is.null,branch_id.eq." + activeBranch!.id)
        .order("effective_at", { ascending: false }).limit(500);
      if (error) throw error;
      return data || [];
    },
  });
  const cashBoxesQuery = useQuery({
    queryKey: ["gold-scrap-cashboxes", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("cash_boxes")
        .select("id,code,name").eq("branch_id", activeBranch!.id).eq("is_active", true).order("name");
      if (error) throw error;
      return data || [];
    },
  });
  const bankAccountsQuery = useQuery({
    queryKey: ["gold-scrap-bank-accounts", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("bank_accounts")
        .select("id,code,bank_name,currency_id,currency:currencies(code)")
        .eq("branch_id", activeBranch!.id).eq("is_active", true).order("bank_name");
      if (error) throw error;
      return data || [];
    },
  });
  const purchasesQuery = useQuery({
    queryKey: ["gold-scrap-purchases", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_scrap_purchases")
        .select("id,purchase_number,branch_id,location_id,seller_name,seller_phone,purchase_date,currency_code,status,subtotal,deduction_amount,total_amount,paid_amount,notes,created_at,confirmed_at,location:gold_locations(name),lines:gold_scrap_purchase_lines(id,line_number,item_id,item_name_snapshot,karat_value,gross_weight,stone_weight,net_gold_weight,buy_price_per_gram,gold_amount,deduction_amount,line_total,item:gold_items(item_code)),payments:gold_scrap_purchase_payments(id,payment_method,amount,status)")
        .eq("branch_id", activeBranch!.id)
        .order("purchase_date", { ascending: false }).limit(150);
      if (error) throw error;
      return data || [];
    },
  });

  const priceMap = useMemo(() => {
    const map = new Map<string, AnyRow>();
    for (const row of (pricesQuery.data || []) as AnyRow[]) {
      const key = row.karat_id + "|" + row.currency_code;
      const old = map.get(key);
      if (!old || (row.branch_id === activeBranch?.id && old.branch_id === null)) map.set(key, row);
    }
    return map;
  }, [pricesQuery.data, activeBranch?.id]);

  const quoteForLine = (line: ScrapLineDraft) => {
    const price = priceMap.get(line.karatId + "|" + currency);
    if (!price || !line.grossWeight) return null;
    try {
      return calculateGoldQuote({
        grossWeight: line.grossWeight,
        stoneWeight: line.stoneWeight || "0",
        karatPricePerGram: String(price.buy_price_per_gram),
        laborMode: "fixed_piece",
        laborValue: "0",
        stoneValue: "0",
        discount: line.deductionAmount || "0",
        taxRatePercent: "0",
      });
    } catch {
      return null;
    }
  };

  const quoteRows = lines.map(line => ({
    line,
    karat: (karatsQuery.data || []).find((row: AnyRow) => row.id === line.karatId),
    quote: quoteForLine(line),
    price: priceMap.get(line.karatId + "|" + currency),
  }));
  const quotesValid = quoteRows.length > 0 && quoteRows.every(row => !!row.quote);
  const subtotal = quoteRows.reduce((sum, row) => sum + Number(row.quote?.goldValue || 0), 0);
  const deduction = quoteRows.reduce((sum, row) => sum + Number(row.quote?.discount || 0), 0);
  const total = quoteRows.reduce((sum, row) => sum + Number(row.quote?.total || 0), 0);
  const paid = payments.reduce((sum, row) => sum + (Number(row.amount) || 0), 0);
  const due = total - paid;

  const invalidatePurchases = async () => {
    await Promise.all([
      qc.invalidateQueries({ queryKey: ["gold-scrap-purchases"] }),
      qc.invalidateQueries({ queryKey: ["gold-items"] }),
      qc.invalidateQueries({ queryKey: ["gold-stock-items"] }),
      qc.invalidateQueries({ queryKey: ["gold-stock-movements"] }),
      qc.invalidateQueries({ queryKey: ["gold-sales-items"] }),
      qc.invalidateQueries({ queryKey: ["gold-dashboard-items"] }),
    ]);
  };

  const createPurchase = useMutation({
    mutationFn: async () => {
      if (!activeBranch?.id) throw new Error("اختر الفرع أولاً.");
      if (!locationId) throw new Error("اختر موقع تخزين للذهب المشترى.");
      if (!sellerName.trim() || !idNumber.trim()) throw new Error("اسم البائع ورقم هويته مطلوبان.");
      if (lines.length === 0 || !quotesValid) throw new Error("أضف بنوداً بأوزان وأسعار شراء صحيحة.");
      if (Math.abs(due) > 0.001) throw new Error("يجب أن يساوي مجموع الدفعات إجمالي الشراء بالكامل.");
      const purchaseLines = lines.map(line => ({
        karat_id: line.karatId,
        item_name: line.itemName,
        gross_weight: line.grossWeight,
        stone_weight: line.stoneWeight || "0",
        deduction_amount: line.deductionAmount || "0",
      }));
      const purchasePayments = payments.filter(row => Number(row.amount) > 0).map(row => ({
        payment_method: row.method,
        amount: row.amount,
        cash_box_id: row.method === "cash" ? row.cashBoxId || null : null,
        bank_account_id: row.method === "bank_transfer" || row.method === "card" ? row.bankAccountId || null : null,
        reference_number: row.reference || null,
      }));
      const { data, error } = await (supabase as any).rpc("gold_create_scrap_purchase", {
        _branch_id: activeBranch.id,
        _location_id: locationId,
        _seller_name: sellerName.trim(),
        _seller_phone: sellerPhone.trim() || null,
        _seller_address: sellerAddress.trim() || null,
        _id_type: idType,
        _id_number: idNumber.trim(),
        _purchase_date: purchaseDate,
        _currency_code: currency,
        _lines: purchaseLines,
        _payments: purchasePayments,
        _notes: notes.trim() || null,
      });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidatePurchases();
      setSellerName(""); setSellerPhone(""); setSellerAddress(""); setIdNumber("");
      setNotes(""); setLines([]); setPayments([]); setShowForm(false); setFormError("");
      toast.success("تم إنشاء مسودة شراء الذهب. سيُنشأ المخزون عند اعتمادها.");
    },
    onError: (error: Error) => {
      setFormError(error.message);
      toast.error(error.message);
    },
  });

  const confirmPurchase = useMutation({
    mutationFn: async (id: string) => {
      const { data, error } = await (supabase as any).rpc("gold_confirm_scrap_purchase", { _purchase_id: id });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidatePurchases();
      toast.success("تم اعتماد الشراء وإنشاء القطع وحركات الإدخال والصرف.");
    },
    onError: (error: Error) => toast.error(error.message),
  });
  const cancelPurchase = useMutation({
    mutationFn: async (id: string) => {
      const { data, error } = await (supabase as any).rpc("gold_cancel_scrap_purchase", { _purchase_id: id });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidatePurchases();
      toast.success("تم إلغاء مسودة الشراء.");
    },
    onError: (error: Error) => toast.error(error.message),
  });

  const updatePayment = (index: number, patch: Partial<PaymentDraft>) =>
    setPayments(current => current.map((row, i) => i === index ? { ...row, ...patch } : row));
  const addLine = () => {
    const karat = (karatsQuery.data || []).find((row: AnyRow) => row.id === selectedKaratId);
    if (!karat) return;
    setLines(current => [...current, {
      karatId: karat.id,
      itemName: "ذهب كسر عيار " + karat.name,
      grossWeight: "",
      stoneWeight: "0",
      deductionAmount: "0",
    }]);
    setSelectedKaratId("");
  };
  const updateLine = (index: number, patch: Partial<ScrapLineDraft>) =>
    setLines(current => current.map((line, i) => i === index ? { ...line, ...patch } : line));
  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setFormError("");
    createPurchase.mutate();
  };

  if (branchLoading) return <div className="gold-panel p-10 text-center gold-muted">جارٍ تحميل الفروع...</div>;
  if (!activeBranch) return <div className="gold-panel p-8 text-center"><Gem size={26} className="mx-auto gold-accent"/><h2 className="mt-3 font-bold">اختر الفرع أولاً</h2><p className="mt-2 text-sm gold-muted">حدد الفرع من الشريط العلوي لإدارة مشتريات الذهب.</p></div>;

  return <div className="space-y-5">
    <div className="flex flex-wrap items-start justify-between gap-3"><div><div className="mb-2 inline-flex items-center gap-2 text-xs gold-accent"><Receipt size={15}/> المشتريات والذهب الوارد</div><h1 className="text-2xl font-extrabold">شراء الذهب المستعمل والكسر</h1><p className="mt-1 text-sm gold-muted">توثيق هوية البائع وسعر الشراء والوزن، ثم إنشاء قطعة مخزنية مستقلة لكل بند عند الاعتماد.</p></div><div className="rounded-xl border px-3 py-2 text-xs gold-muted" style={{borderColor:"var(--gold-border)"}}>الفرع: <strong className="gold-accent">{activeBranch.name}</strong></div></div>

    <div className="grid grid-cols-1 gap-3 sm:grid-cols-3"><div className="gold-panel p-4"><div className="text-xs gold-muted">عمليات الشراء</div><div className="mt-2 text-2xl font-extrabold">{purchasesQuery.isLoading ? "..." : (purchasesQuery.data || []).length}</div></div><div className="gold-panel p-4"><div className="text-xs gold-muted">إجمالي المشتريات المؤكدة</div><div className="mt-2 text-2xl font-extrabold gold-accent tabular-nums">{money(((purchasesQuery.data || []) as AnyRow[]).filter(x => x.status === "confirmed").reduce((s,x) => s + Number(x.total_amount),0))}</div></div><div className="gold-panel p-4"><div className="text-xs gold-muted">الذهب المضاف للمخزون</div><div className="mt-2 text-2xl font-extrabold">{((purchasesQuery.data || []) as AnyRow[]).filter(x => x.status === "confirmed").reduce((s,x) => s + (x.lines || []).length,0)} <small className="text-xs gold-muted">قطعة</small></div></div></div>

    <div className="flex flex-wrap items-center justify-between gap-3"><div><h2 className="font-bold">سجل مشتريات الذهب</h2><p className="mt-1 text-xs gold-muted">بيانات الهوية الحساسة لا تظهر في هذا السجل؛ الاطلاع عليها محصور بالأدوار المخولة.</p></div><button type="button" className="gold-primary-button" onClick={() => {setShowForm(v => !v);setFormError("");}}>{showForm ? <XCircle size={15}/> : <Plus size={15}/>} {showForm ? "إغلاق" : "عملية شراء جديدة"}</button></div>

    {showForm && <section className="gold-panel p-5">
      <div className="mb-4 flex items-center gap-3"><div className="gold-stat-icon"><UserRound size={19}/></div><div><h3 className="font-bold">بيانات البائع والشراء</h3><p className="mt-1 text-xs gold-muted">رقم الهوية يُحفظ في جدول خاص لا يقرأه إلا المالك والمدير والمحاسب.</p></div></div>
      <form onSubmit={submit} className="space-y-5">
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-4">
          <label className="gold-field">اسم البائع *<input className="gold-form-input" value={sellerName} onChange={e => setSellerName(e.target.value)} maxLength={180} required placeholder="الاسم الرباعي"/></label>
          <label className="gold-field">رقم الهاتف<input className="gold-form-input" value={sellerPhone} onChange={e => setSellerPhone(e.target.value)} maxLength={30} placeholder="اختياري"/></label>
          <label className="gold-field">نوع الهوية<select className="gold-form-input" value={idType} onChange={e => setIdType(e.target.value)}><option value="national_id">بطاقة شخصية</option><option value="passport">جواز سفر</option><option value="residence_id">إقامة</option><option value="other">أخرى</option></select></label>
          <label className="gold-field">رقم الهوية *<input className="gold-form-input" value={idNumber} onChange={e => setIdNumber(e.target.value)} minLength={4} maxLength={80} required placeholder="رقم الوثيقة"/></label>
          <label className="gold-field sm:col-span-2">العنوان<input className="gold-form-input" value={sellerAddress} onChange={e => setSellerAddress(e.target.value)} maxLength={300} placeholder="عنوان البائع"/></label>
          <label className="gold-field">تاريخ الشراء<input className="gold-form-input" type="date" value={purchaseDate} onChange={e => setPurchaseDate(e.target.value)} required/></label>
          <label className="gold-field">عملة الشراء<select className="gold-form-input" value={currency} onChange={e => setCurrency(e.target.value)}><option value="YER">YER — ريال يمني</option><option value="SAR">SAR — ريال سعودي</option><option value="USD">USD — دولار أمريكي</option></select></label>
          <label className="gold-field sm:col-span-2">موقع التخزين بعد الاعتماد<select className="gold-form-input" value={locationId} onChange={e => setLocationId(e.target.value)} required><option value="">اختر الخزنة أو الموقع</option>{(locationsQuery.data || []).map((loc: AnyRow) => <option key={loc.id} value={loc.id}>{loc.location_code} — {loc.name}</option>)}</select></label>
          <label className="gold-field sm:col-span-2">ملاحظات<input className="gold-form-input" value={notes} onChange={e => setNotes(e.target.value)} placeholder="ملاحظات عن عملية الشراء"/></label>
        </div>

        <div className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)"}}>
          <div className="mb-3 flex flex-wrap items-center justify-between gap-2"><div><h4 className="font-bold text-sm">تفاصيل الذهب المشترى</h4><p className="mt-1 text-[10px] gold-muted">يتم احتساب قيمة كل بند من صافي الوزن × سعر الشراء المعتمد للعيار.</p></div><div className="flex gap-2"><select className="gold-form-input min-w-[150px]" value={selectedKaratId} onChange={e => setSelectedKaratId(e.target.value)}><option value="">اختر العيار</option>{(karatsQuery.data || []).map((k: AnyRow) => <option key={k.id} value={k.id}>{k.name}</option>)}</select><button type="button" className="gold-secondary-button" disabled={!selectedKaratId} onClick={addLine}><Plus size={14}/> إضافة بند</button></div></div>
          {lines.length === 0 ? <div className="p-7 text-center text-xs gold-muted">أضف بنداً واحداً على الأقل.</div> : <div className="space-y-3">{quoteRows.map(({line,karat,quote,price},index) => <div key={index} className="rounded-xl border p-3" style={{borderColor:"var(--gold-border)",background:"var(--gold-surface)"}}>
            <div className="mb-3 flex items-start justify-between gap-2"><div><div className="font-bold text-sm">{karat?.name || "عيار"}</div><div className="mt-1 text-[10px] gold-muted">{price ? "سعر شراء " + money(price.buy_price_per_gram) + " " + currency + (price.branch_id ? " · سعر الفرع" : " · السعر العام") : "لا يوجد سعر شراء معتمد لهذا العيار"}</div></div><button type="button" className="gold-icon-button" title="حذف البند" onClick={() => setLines(current => current.filter((_,i) => i !== index))}><Trash2 size={14}/></button></div>
            <div className="grid grid-cols-1 gap-2 sm:grid-cols-2 xl:grid-cols-5">
              <label className="gold-field xl:col-span-2">وصف القطعة<input className="gold-form-input" value={line.itemName} onChange={e => updateLine(index,{itemName:e.target.value})} maxLength={180}/></label>
              <label className="gold-field">الوزن الإجمالي (جم)<input className="gold-form-input" type="number" min="0.001" step="0.001" value={line.grossWeight} onChange={e => updateLine(index,{grossWeight:e.target.value})} placeholder="0.000"/></label>
              <label className="gold-field">وزن الأحجار (جم)<input className="gold-form-input" type="number" min="0" step="0.001" value={line.stoneWeight} onChange={e => updateLine(index,{stoneWeight:e.target.value})}/></label>
              <label className="gold-field">تنزيل / خصم<input className="gold-form-input" type="number" min="0" step="0.01" value={line.deductionAmount} onChange={e => updateLine(index,{deductionAmount:e.target.value})}/></label>
            </div>
            <div className="mt-3 flex flex-wrap items-center justify-between gap-2 border-t pt-3 text-[10px] gold-muted" style={{borderColor:"var(--gold-border)"}}><span>الصافي: {weight((Number(line.grossWeight)||0)-(Number(line.stoneWeight)||0))} جم</span><span>قيمة الذهب: {money(quote?.goldValue)} {currency}</span><span>التنزيل: {money(quote?.discount)} {currency}</span><strong className="text-sm gold-accent">المستحق للبائع: {money(quote?.total)} {currency}</strong></div>
          </div>)}</div>}
        </div>

        <div className="grid grid-cols-1 gap-4 xl:grid-cols-2">
          <div className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)"}}>
            <div className="mb-3 flex items-center justify-between"><h4 className="font-bold text-sm">طرق صرف قيمة الشراء</h4><button type="button" className="gold-secondary-button !min-h-8 !px-3 !py-1 text-[10px]" onClick={() => setPayments(current => [...current,emptyPayment()])}><Plus size={13}/> إضافة دفعة</button></div>
            {payments.length === 0 ? <div className="text-xs gold-muted">أضف طريقة أو أكثر لصرف كامل قيمة الشراء.</div> : <div className="space-y-2">{payments.map((row,index) => <div key={index} className="grid grid-cols-1 gap-2 rounded-lg border p-3 sm:grid-cols-2 xl:grid-cols-4" style={{borderColor:"var(--gold-border)"}}>
              <label className="gold-field">طريقة الصرف<select className="gold-form-input" value={row.method} onChange={e => updatePayment(index,{method:e.target.value as PaymentMethod,cashBoxId:"",bankAccountId:""})}><option value="cash">نقداً</option><option value="bank_transfer">تحويل بنكي</option><option value="card">بطاقة</option><option value="other">أخرى</option></select></label>
              <label className="gold-field">المبلغ<input className="gold-form-input" type="number" min="0" step="0.01" value={row.amount} onChange={e => updatePayment(index,{amount:e.target.value})}/></label>
              {row.method === "cash" ? <label className="gold-field">الصندوق<select className="gold-form-input" value={row.cashBoxId} onChange={e => updatePayment(index,{cashBoxId:e.target.value})}><option value="">اختر صندوقاً</option>{(cashBoxesQuery.data || []).map((box: AnyRow) => <option key={box.id} value={box.id}>{box.code} — {box.name}</option>)}</select></label> : null}
              {row.method === "bank_transfer" || row.method === "card" ? <label className="gold-field">الحساب البنكي<select className="gold-form-input" value={row.bankAccountId} onChange={e => updatePayment(index,{bankAccountId:e.target.value})}><option value="">اختر حساباً</option>{(bankAccountsQuery.data || []).filter((bank: AnyRow) => !bank.currency?.code || bank.currency.code === currency).map((bank: AnyRow) => <option key={bank.id} value={bank.id}>{bank.code} — {bank.bank_name}</option>)}</select></label> : null}
              {row.method === "other" ? <label className="gold-field">رقم المرجع<input className="gold-form-input" value={row.reference} onChange={e => updatePayment(index,{reference:e.target.value})}/></label> : null}
              <div className="flex items-end justify-end"><button type="button" className="gold-icon-button" title="حذف الدفعة" onClick={() => setPayments(current => current.filter((_,i) => i !== index))}><Trash2 size={14}/></button></div>
            </div>)}</div>}
          </div>
          <div className="gold-panel p-4"><h4 className="font-bold text-sm">ملخص الشراء</h4><div className="mt-3 space-y-2 text-xs"><div className="flex justify-between"><span className="gold-muted">قيمة الذهب</span><strong>{money(subtotal)} {currency}</strong></div><div className="flex justify-between"><span className="gold-muted">التنزيلات</span><strong>{money(deduction)} {currency}</strong></div><div className="flex justify-between border-t pt-2" style={{borderColor:"var(--gold-border)"}}><span className="font-bold">الإجمالي</span><strong className="text-lg gold-accent">{money(total)} {currency}</strong></div><div className="flex justify-between"><span className="gold-muted">المدفوع</span><strong>{money(paid)} {currency}</strong></div><div className="flex justify-between"><span className="gold-muted">المتبقي</span><strong className={Math.abs(due) < 0.001 ? "text-emerald-700" : "text-amber-700"}>{money(due)} {currency}</strong></div></div><p className="mt-3 text-[10px] gold-muted">يجب صرف كامل قيمة شراء الذهب قبل حفظ المسودة. لا يتم إدخال القطع للمخزون إلا بعد اعتماد المدير أو المالك أو المحاسب.</p></div>
        </div>

        {formError && <div className="rounded-lg border border-red-300 bg-red-50 p-3 text-xs text-red-700">{formError}</div>}
        <div className="flex justify-end gap-2 border-t pt-4" style={{borderColor:"var(--gold-border)"}}><button type="button" className="gold-secondary-button" onClick={() => setShowForm(false)}>إلغاء</button><button type="submit" className="gold-primary-button" disabled={createPurchase.isPending || !quotesValid || Math.abs(due) > 0.001}>{createPurchase.isPending ? <Loader2 size={15} className="animate-spin"/> : <Plus size={15}/>} حفظ مسودة الشراء</button></div>
      </form>
    </section>}

    <section className="gold-panel overflow-hidden">
      <div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><h3 className="font-bold">سجل عمليات شراء الذهب</h3><p className="mt-1 text-xs gold-muted">كل بند يتحول إلى قطعة مخزنية مستقلة عند الاعتماد.</p></div>
      {purchasesQuery.isLoading ? <div className="p-10 text-center gold-muted"><Loader2 className="mx-auto mb-2 animate-spin"/>جارٍ تحميل المشتريات...</div> : purchasesQuery.isError ? <div className="p-5 text-sm text-red-600">{(purchasesQuery.error as Error).message}</div> : (purchasesQuery.data || []).length === 0 ? <div className="p-10 text-center text-sm gold-muted">لا توجد عمليات شراء ذهب مسجلة.</div> : <div className="overflow-x-auto"><table className="w-full min-w-[1050px] text-sm"><thead><tr className="text-right text-[11px] gold-muted" style={{background:"var(--gold-surface-muted)"}}>{["رقم الشراء","التاريخ","البائع","الموقع","البنود","الإجمالي","المدفوع","الحالة","الإجراء"].map(h => <th key={h} className="px-3 py-3 font-semibold">{h}</th>)}</tr></thead><tbody>{(purchasesQuery.data || []).map((row: AnyRow) => <tr key={row.id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="px-3 py-3 font-semibold">{row.purchase_number}</td><td className="px-3 py-3 text-xs gold-muted">{dateLabel(row.purchase_date)}</td><td className="px-3 py-3 text-xs"><div className="font-semibold">{row.seller_name}</div><div className="text-[10px] gold-muted">{row.seller_phone || "—"}</div></td><td className="px-3 py-3 text-xs">{row.location?.name || "—"}</td><td className="px-3 py-3 text-xs"><div>{row.lines?.length || 0} بنود</div><details className="mt-1"><summary className="cursor-pointer text-[10px] gold-accent">عرض القطع</summary><div className="mt-2 space-y-1 text-[10px] gold-muted">{(row.lines || []).map((line: AnyRow) => <div key={line.id}>{line.item_name_snapshot} · {weight(line.net_gold_weight)} جم · {money(line.line_total)} {row.currency_code} {line.item?.item_code ? "· " + line.item.item_code : "· مسودة"}</div>)}</div></details></td><td className="px-3 py-3 font-bold tabular-nums">{money(row.total_amount)} <small>{row.currency_code}</small></td><td className="px-3 py-3 tabular-nums">{money(row.paid_amount)}</td><td className="px-3 py-3"><span className={"rounded-full border px-2 py-1 text-[10px] " + statusClass(row.status)}>{STATUS_LABELS[row.status]}</span></td><td className="px-3 py-3">{row.status === "draft" ? <div className="flex gap-1"><button type="button" className="gold-primary-button !min-h-8 !px-2 !py-1 text-[10px]" disabled={confirmPurchase.isPending} onClick={() => confirmPurchase.mutate(row.id)}><CheckCircle2 size={13}/> اعتماد</button><button type="button" className="gold-secondary-button !min-h-8 !px-2 !py-1 text-[10px]" disabled={cancelPurchase.isPending} onClick={() => cancelPurchase.mutate(row.id)}><XCircle size={13}/> إلغاء</button></div> : <span className="text-[10px] gold-muted">{row.confirmed_at ? dateLabel(row.confirmed_at) : "—"}</span>}</td></tr>)}</tbody></table></div>}
    </section>

    <div className="flex flex-wrap items-center gap-2 text-[10px] gold-muted"><ShieldCheck size={13} className="gold-accent"/><span>بيانات الهوية محفوظة بشكل منفصل وبصلاحية قراءة محدودة. تأكيد الشراء ينشئ القطع وحركات الإدخال والصرف في معاملة واحدة.</span><span className="mr-2">·</span><span>الترحيل إلى الحسابات العامة وربط أرصدة الصناديق يأتي ضمن مرحلة التكامل المالي.</span></div>
  </div>;
}
