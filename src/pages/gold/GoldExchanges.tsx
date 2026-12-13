import { FormEvent, useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  ArrowLeftRight, CheckCircle2, Gem, Loader2, Plus, Receipt,
  ShieldCheck, Trash2, UserRound, XCircle
} from "lucide-react";
import { toast } from "sonner";
import { supabase } from "@/integrations/supabase/client";
import { useBranch } from "@/contexts/BranchContext";
import { calculateGoldQuote } from "@/features/gold/goldCalculations";

type AnyRow = Record<string, any>;
type PaymentMethod = "cash" | "bank_transfer" | "card" | "other";
type CashDraft = { method: PaymentMethod; amount: string; cashBoxId: string; bankAccountId: string; reference: string };
type IncomingDraft = {
  karatId: string; itemName: string; itemType: string; itemCondition: string;
  grossWeight: string; stoneWeight: string; deductionAmount: string;
};
type OutgoingDraft = {
  itemId: string; laborValue: string; stoneAmount: string; discountAmount: string; taxRate: string;
};

const STATUS_LABELS: Record<string, string> = { draft: "مسودة", confirmed: "مؤكدة", cancelled: "ملغاة" };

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
function emptyCash(): CashDraft {
  return { method: "cash", amount: "", cashBoxId: "", bankAccountId: "", reference: "" };
}
function defaultLabor(item: AnyRow, currency: string) {
  if (item.currency_code !== currency) return "0";
  const raw = String(item.labor_value ?? "0");
  return item.labor_mode === "fixed_piece" ? Number(raw).toFixed(2) : raw;
}

export default function GoldExchanges({openCreate=false}:{openCreate?:boolean}={}) {
  const qc = useQueryClient();
  const { activeBranch, isLoading: branchLoading } = useBranch();
  const [showForm, setShowForm] = useState(openCreate);
  const [exchangeDate, setExchangeDate] = useState(new Date().toISOString().slice(0, 10));
  const [currency, setCurrency] = useState("YER");
  const [locationId, setLocationId] = useState("");
  const [customerId, setCustomerId] = useState("");
  const [partyName, setPartyName] = useState("");
  const [phone, setPhone] = useState("");
  const [address, setAddress] = useState("");
  const [idType, setIdType] = useState("national_id");
  const [idNumber, setIdNumber] = useState("");
  const [notes, setNotes] = useState("");
  const [selectedIncomingKarat, setSelectedIncomingKarat] = useState("");
  const [selectedOutgoingItem, setSelectedOutgoingItem] = useState("");
  const [incomingLines, setIncomingLines] = useState<IncomingDraft[]>([]);
  const [outgoingLines, setOutgoingLines] = useState<OutgoingDraft[]>([]);
  const [cashLines, setCashLines] = useState<CashDraft[]>([]);
  const [formError, setFormError] = useState("");

  const customersQuery = useQuery({
    queryKey: ["gold-exchange-customers", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("customers")
        .select("id,code,name,phone").eq("is_active", true).order("name");
      if (error) throw error;
      return data || [];
    },
  });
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
        .select("id,name,location_code").eq("branch_id", activeBranch!.id)
        .eq("is_active", true).order("name");
      if (error) throw error;
      return data || [];
    },
  });
  const itemsQuery = useQuery({
    queryKey: ["gold-exchange-items", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_items")
        .select("id,item_code,name,status,branch_id,location_id,gross_weight,stone_weight,net_gold_weight,labor_mode,labor_value,purchase_cost,currency_code,karat_id,karat:gold_karats(name,karat_value),location:gold_locations(name)")
        .eq("branch_id", activeBranch!.id).eq("status", "available").order("item_code");
      if (error) throw error;
      return data || [];
    },
  });
  const pricesQuery = useQuery({
    queryKey: ["gold-exchange-prices", activeBranch?.id, currency],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_price_history")
        .select("id,branch_id,karat_id,currency_code,buy_price_per_gram,sell_price_per_gram,effective_at")
        .eq("currency_code", currency)
        .or("branch_id.is.null,branch_id.eq." + activeBranch!.id)
        .order("effective_at", { ascending: false }).limit(500);
      if (error) throw error;
      return data || [];
    },
  });
  const cashBoxesQuery = useQuery({
    queryKey: ["gold-exchange-cashboxes", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("cash_boxes")
        .select("id,code,name").eq("branch_id", activeBranch!.id).eq("is_active", true).order("name");
      if (error) throw error;
      return data || [];
    },
  });
  const bankAccountsQuery = useQuery({
    queryKey: ["gold-exchange-bank-accounts", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("bank_accounts")
        .select("id,code,bank_name,currency_id,currency:currencies(code)")
        .eq("branch_id", activeBranch!.id).eq("is_active", true).order("bank_name");
      if (error) throw error;
      return data || [];
    },
  });
  const exchangesQuery = useQuery({
    queryKey: ["gold-exchanges", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_exchanges")
        .select("id,exchange_number,branch_id,location_id,customer_id,party_name,exchange_date,currency_code,status,incoming_subtotal,incoming_deduction_amount,incoming_total,outgoing_subtotal,outgoing_discount_amount,outgoing_tax_amount,outgoing_total,cash_difference,cash_direction,cash_paid_amount,notes,created_at,confirmed_at,location:gold_locations(name),incoming:gold_exchange_in_lines(id,item_id,item_name_snapshot,item_type,item_condition,karat_value,gross_weight,stone_weight,net_gold_weight,buy_price_per_gram,gold_amount,deduction_amount,line_total,item:gold_items(item_code)),outgoing:gold_exchange_out_lines(id,item_id,item_code_snapshot,item_name_snapshot,net_gold_weight,sell_price_per_gram,line_total),cash_lines:gold_exchange_cash_lines(id,direction,payment_method,amount,status)")
        .eq("branch_id", activeBranch!.id)
        .order("exchange_date", { ascending: false }).limit(150);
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
  const itemMap = useMemo(() => new Map<string, AnyRow>(
    ((itemsQuery.data || []) as AnyRow[]).map(item => [item.id, item] as [string, AnyRow])
  ), [itemsQuery.data]);

  const incomingQuote = (line: IncomingDraft) => {
    const price = priceMap.get(line.karatId + "|" + currency);
    if (!price || !line.grossWeight) return null;
    try {
      return calculateGoldQuote({
        grossWeight: line.grossWeight, stoneWeight: line.stoneWeight || "0",
        karatPricePerGram: String(price.buy_price_per_gram),
        laborMode: "fixed_piece", laborValue: "0", stoneValue: "0",
        discount: line.deductionAmount || "0", taxRatePercent: "0",
      });
    } catch { return null; }
  };
  const outgoingQuote = (line: OutgoingDraft) => {
    const item = itemMap.get(line.itemId);
    const price = item ? priceMap.get(item.karat_id + "|" + currency) : null;
    if (!item || !price) return null;
    try {
      return calculateGoldQuote({
        grossWeight: String(item.gross_weight), stoneWeight: String(item.stone_weight),
        karatPricePerGram: String(price.sell_price_per_gram),
        laborMode: item.labor_mode, laborValue: line.laborValue || "0",
        stoneValue: line.stoneAmount || "0", discount: line.discountAmount || "0",
        taxRatePercent: line.taxRate || "0",
      });
    } catch { return null; }
  };

  const incomingRows = incomingLines.map(line => ({
    line,
    karat: (karatsQuery.data || []).find((k: AnyRow) => k.id === line.karatId),
    price: priceMap.get(line.karatId + "|" + currency),
    quote: incomingQuote(line),
  }));
  const outgoingRows = outgoingLines.map(line => ({
    line,
    item: itemMap.get(line.itemId),
    quote: outgoingQuote(line),
    price: itemMap.get(line.itemId) ? priceMap.get(itemMap.get(line.itemId).karat_id + "|" + currency) : null,
  }));
  const incomingValid = incomingRows.length > 0 && incomingRows.every(row => !!row.quote);
  const outgoingValid = outgoingRows.length > 0 && outgoingRows.every(row => !!row.quote);
  const incomingTotal = Math.round(incomingRows.reduce((sum,row) => sum + Number(row.quote?.total || 0),0) * 100) / 100;
  const outgoingTotal = Math.round(outgoingRows.reduce((sum,row) => sum + Number(row.quote?.total || 0),0) * 100) / 100;
  const cashDifference = Math.round((outgoingTotal - incomingTotal) * 100) / 100;
  const cashDirection = cashDifference > 0 ? "in" : cashDifference < 0 ? "out" : "none";
  const cashAmount = Math.abs(cashDifference);
  const cashPaid = Math.round(cashLines.reduce((sum,row) => sum + (Number(row.amount) || 0),0) * 100) / 100;

  const invalidateExchanges = async () => {
    await Promise.all([
      qc.invalidateQueries({ queryKey: ["gold-exchanges"] }),
      qc.invalidateQueries({ queryKey: ["gold-exchange-items"] }),
      qc.invalidateQueries({ queryKey: ["gold-items"] }),
      qc.invalidateQueries({ queryKey: ["gold-stock-items"] }),
      qc.invalidateQueries({ queryKey: ["gold-stock-movements"] }),
      qc.invalidateQueries({ queryKey: ["gold-dashboard-items"] }),
    ]);
  };

  const createExchange = useMutation({
    mutationFn: async () => {
      if (!activeBranch?.id) throw new Error("اختر الفرع أولاً.");
      if (!locationId) throw new Error("اختر موقع تخزين الذهب الوارد.");
      if (!partyName.trim() || !idNumber.trim()) throw new Error("اسم الطرف ورقم هويته مطلوبان.");
      if (!incomingValid || !outgoingValid) throw new Error("أضف ذهباً وارداً وصادراً بأسعار وأوزان صحيحة.");
      if (cashDirection === "none" && cashLines.length > 0) throw new Error("لا يوجد فرق نقدي؛ احذف دفعات التسوية.");
      if (cashDirection !== "none" && Math.abs(cashPaid - cashAmount) > 0.001) {
        throw new Error("يجب أن يساوي مجموع دفعات التسوية فرق المقايضة بالكامل.");
      }
      const incoming = incomingLines.map(line => ({
        item_name: line.itemName, item_type: line.itemType, item_condition: line.itemCondition,
        karat_id: line.karatId, gross_weight: line.grossWeight,
        stone_weight: line.stoneWeight || "0", deduction_amount: line.deductionAmount || "0",
      }));
      const outgoing = outgoingLines.map(line => ({
        item_id: line.itemId, labor_value: line.laborValue || "0",
        stone_amount: line.stoneAmount || "0", discount_amount: line.discountAmount || "0",
        tax_rate: line.taxRate || "0",
      }));
      const cash = cashLines.filter(row => Number(row.amount) > 0).map(row => ({
        payment_method: row.method, amount: row.amount,
        cash_box_id: row.method === "cash" ? row.cashBoxId || null : null,
        bank_account_id: row.method === "bank_transfer" || row.method === "card" ? row.bankAccountId || null : null,
        reference_number: row.reference || null,
      }));
      const { data, error } = await (supabase as any).rpc("gold_create_exchange", {
        _branch_id: activeBranch.id, _location_id: locationId,
        _customer_id: customerId || null, _party_name: partyName.trim(),
        _phone: phone.trim() || null, _address: address.trim() || null,
        _id_type: idType, _id_number: idNumber.trim(), _exchange_date: exchangeDate,
        _currency_code: currency, _incoming_lines: incoming,
        _outgoing_items: outgoing, _cash_lines: cash, _notes: notes.trim() || null,
      });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidateExchanges();
      setPartyName(""); setPhone(""); setAddress(""); setIdNumber("");
      setIncomingLines([]); setOutgoingLines([]); setCashLines([]);
      setNotes(""); setCustomerId(""); setShowForm(false); setFormError("");
      toast.success("تم إنشاء مسودة المقايضة وحفظ أسعار الذهب الوارد والصادر.");
    },
    onError: (error: Error) => { setFormError(error.message); toast.error(error.message); },
  });

  const confirmExchange = useMutation({
    mutationFn: async (id: string) => {
      const { data, error } = await (supabase as any).rpc("gold_confirm_exchange", { _exchange_id: id });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidateExchanges();
      toast.success("تم اعتماد المقايضة وتحديث المخزون وتسوية الفرق النقدي.");
    },
    onError: (error: Error) => toast.error(error.message),
  });
  const cancelExchange = useMutation({
    mutationFn: async (id: string) => {
      const { data, error } = await (supabase as any).rpc("gold_cancel_exchange", { _exchange_id: id });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidateExchanges();
      toast.success("تم إلغاء مسودة المقايضة.");
    },
    onError: (error: Error) => toast.error(error.message),
  });

  const addIncomingLine = () => {
    const karat = (karatsQuery.data || []).find((k: AnyRow) => k.id === selectedIncomingKarat);
    if (!karat) return;
    setIncomingLines(current => [...current, {
      karatId: karat.id, itemName: "ذهب وارد عيار " + karat.name,
      itemType: "scrap", itemCondition: "used", grossWeight: "",
      stoneWeight: "0", deductionAmount: "0",
    }]);
    setSelectedIncomingKarat("");
  };
  const addOutgoingLine = () => {
    if (!selectedOutgoingItem) return;
    if (outgoingLines.some(line => line.itemId === selectedOutgoingItem)) {
      toast.error("القطعة موجودة بالفعل ضمن الذهب الصادر.");
      return;
    }
    const item = itemMap.get(selectedOutgoingItem);
    if (!item) return;
    setOutgoingLines(current => [...current, {
      itemId: item.id, laborValue: defaultLabor(item,currency),
      stoneAmount: "0", discountAmount: "0", taxRate: "0",
    }]);
    setSelectedOutgoingItem("");
  };
  const updateCash = (index: number, patch: Partial<CashDraft>) =>
    setCashLines(current => current.map((row,i) => i === index ? { ...row, ...patch } : row));
  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault(); setFormError(""); createExchange.mutate();
  };

  if (branchLoading) return <div className="gold-panel p-10 text-center gold-muted">جارٍ تحميل الفروع...</div>;
  if (!activeBranch) return <div className="gold-panel p-8 text-center"><Gem size={26} className="mx-auto gold-accent"/><h2 className="mt-3 font-bold">اختر الفرع أولاً</h2><p className="mt-2 text-sm gold-muted">حدد الفرع من الشريط العلوي لإدارة المقايضات.</p></div>;

  return <div className="space-y-5">
    <div className="flex flex-wrap items-start justify-between gap-3"><div><div className="mb-2 inline-flex items-center gap-2 text-xs gold-accent"><ArrowLeftRight size={15}/> عمليات التبادل</div><h1 className="text-2xl font-extrabold">الاستبدال والمقايضة</h1><p className="mt-1 text-sm gold-muted">استلام ذهب من العميل مقابل قطع من المخزون، مع تسوية الفرق النقدي عند الحاجة.</p></div><div className="rounded-xl border px-3 py-2 text-xs gold-muted" style={{borderColor:"var(--gold-border)"}}>الفرع: <strong className="gold-accent">{activeBranch.name}</strong></div></div>

    <div className="grid grid-cols-1 gap-3 sm:grid-cols-3"><div className="gold-panel p-4"><div className="text-xs gold-muted">عدد المقايضات</div><div className="mt-2 text-2xl font-extrabold">{exchangesQuery.isLoading ? "..." : (exchangesQuery.data || []).length}</div></div><div className="gold-panel p-4"><div className="text-xs gold-muted">إجمالي قيمة الذهب الوارد</div><div className="mt-2 text-2xl font-extrabold gold-accent">{money(((exchangesQuery.data || []) as AnyRow[]).filter(x => x.status === "confirmed").reduce((s,x) => s + Number(x.incoming_total),0))}</div></div><div className="gold-panel p-4"><div className="text-xs gold-muted">إجمالي قيمة الذهب الصادر</div><div className="mt-2 text-2xl font-extrabold">{money(((exchangesQuery.data || []) as AnyRow[]).filter(x => x.status === "confirmed").reduce((s,x) => s + Number(x.outgoing_total),0))}</div></div></div>

    <div className="flex flex-wrap items-center justify-between gap-3"><div><h2 className="font-bold">سجل عمليات المقايضة</h2><p className="mt-1 text-xs gold-muted">كل عملية تحفظ أسعار الشراء والبيع وقت المقايضة وبيانات الطرف بشكل منفصل.</p></div><button type="button" className="gold-primary-button" onClick={() => {setShowForm(v => !v);setFormError("");}}>{showForm ? <XCircle size={15}/> : <Plus size={15}/>} {showForm ? "إغلاق" : "مقايضة جديدة"}</button></div>

    {showForm && <section className="gold-panel p-5">
      <div className="mb-4 flex items-center gap-3"><div className="gold-stat-icon"><UserRound size={19}/></div><div><h3 className="font-bold">بيانات الطرف والمقايضة</h3><p className="mt-1 text-xs gold-muted">بيانات الهوية والهاتف والعنوان تحفظ في سجل خاص بصلاحيات محدودة.</p></div></div>
      <form onSubmit={submit} className="space-y-5">
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-4">
          <label className="gold-field">العميل (اختياري)<select className="gold-form-input" value={customerId} onChange={e => {const id=e.target.value;setCustomerId(id);const customer=(customersQuery.data || []).find((c: AnyRow)=>c.id===id);if(customer){setPartyName(customer.name);setPhone(customer.phone || "");}}}><option value="">عميل غير مسجل</option>{(customersQuery.data || []).map((c: AnyRow)=><option key={c.id} value={c.id}>{c.code} — {c.name}</option>)}</select></label>
          <label className="gold-field">اسم الطرف *<input className="gold-form-input" value={partyName} onChange={e=>setPartyName(e.target.value)} required maxLength={180}/></label>
          <label className="gold-field">الهاتف<input className="gold-form-input" value={phone} onChange={e=>setPhone(e.target.value)} maxLength={30}/></label>
          <label className="gold-field">نوع الهوية<select className="gold-form-input" value={idType} onChange={e=>setIdType(e.target.value)}><option value="national_id">بطاقة شخصية</option><option value="passport">جواز سفر</option><option value="residence_id">إقامة</option><option value="other">أخرى</option></select></label>
          <label className="gold-field">رقم الهوية *<input className="gold-form-input" value={idNumber} onChange={e=>setIdNumber(e.target.value)} minLength={4} maxLength={80} required/></label>
          <label className="gold-field sm:col-span-2">العنوان<input className="gold-form-input" value={address} onChange={e=>setAddress(e.target.value)} maxLength={300}/></label>
          <label className="gold-field">تاريخ المقايضة<input className="gold-form-input" type="date" value={exchangeDate} onChange={e=>setExchangeDate(e.target.value)} required/></label>
          <label className="gold-field">العملة<select className="gold-form-input" value={currency} onChange={e=>{const next=e.target.value;setCurrency(next);setOutgoingLines(current=>current.map(line=>{const item=itemMap.get(line.itemId);return {...line,laborValue:item?defaultLabor(item,next):"0"};}));}}><option value="YER">YER — ريال يمني</option><option value="SAR">SAR — ريال سعودي</option><option value="USD">USD — دولار أمريكي</option></select></label>
          <label className="gold-field sm:col-span-2">موقع تخزين الذهب الوارد<select className="gold-form-input" value={locationId} onChange={e=>setLocationId(e.target.value)} required><option value="">اختر الموقع</option>{(locationsQuery.data || []).map((loc: AnyRow)=><option key={loc.id} value={loc.id}>{loc.location_code} — {loc.name}</option>)}</select></label>
          <label className="gold-field sm:col-span-2">ملاحظات<input className="gold-form-input" value={notes} onChange={e=>setNotes(e.target.value)}/></label>
        </div>

        <div className="grid grid-cols-1 gap-4 xl:grid-cols-2">
          <div className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)"}}>
            <div className="mb-3 flex flex-wrap items-center justify-between gap-2"><div><h4 className="font-bold text-sm">الذهب الوارد من العميل</h4><p className="mt-1 text-[10px] gold-muted">يُقيّم بسعر الشراء المعتمد لكل عيار.</p></div><div className="flex gap-2"><select className="gold-form-input min-w-[130px]" value={selectedIncomingKarat} onChange={e=>setSelectedIncomingKarat(e.target.value)}><option value="">العيار</option>{(karatsQuery.data || []).map((k: AnyRow)=><option key={k.id} value={k.id}>{k.name}</option>)}</select><button type="button" className="gold-secondary-button" disabled={!selectedIncomingKarat} onClick={addIncomingLine}><Plus size={13}/> إضافة</button></div></div>
            {incomingLines.length===0 ? <div className="p-6 text-center text-xs gold-muted">أضف الذهب الذي يقدمه العميل.</div> : <div className="space-y-3">{incomingRows.map(({line,karat,price,quote},index)=><div key={index} className="rounded-lg border p-3" style={{borderColor:"var(--gold-border)",background:"var(--gold-surface)"}}>
              <div className="mb-2 flex items-start justify-between"><div><strong className="text-sm">{karat?.name}</strong><div className="text-[10px] gold-muted">{price ? "شراء " + money(price.buy_price_per_gram) + " " + currency : "لا يوجد سعر شراء"}</div></div><button type="button" className="gold-icon-button" onClick={()=>setIncomingLines(current=>current.filter((_,i)=>i!==index))}><Trash2 size={14}/></button></div>
              <div className="grid grid-cols-2 gap-2">
                <label className="gold-field col-span-2">وصف القطعة<input className="gold-form-input" value={line.itemName} onChange={e=>setIncomingLines(current=>current.map((x,i)=>i===index?{...x,itemName:e.target.value}:x))}/></label>
                <label className="gold-field">نوع الذهب<select className="gold-form-input" value={line.itemType} onChange={e=>setIncomingLines(current=>current.map((x,i)=>i===index?{...x,itemType:e.target.value}:x))}><option value="jewelry">مجوهرات</option><option value="scrap">كسر</option><option value="bullion">سبيكة</option><option value="coin">عملة ذهبية</option></select></label>
                <label className="gold-field">الحالة<select className="gold-form-input" value={line.itemCondition} onChange={e=>setIncomingLines(current=>current.map((x,i)=>i===index?{...x,itemCondition:e.target.value}:x))}><option value="used">مستعمل</option><option value="scrap">كسر</option><option value="investment">استثماري</option><option value="new">جديد</option></select></label>
                <label className="gold-field">الوزن الإجمالي<input className="gold-form-input" type="number" min="0.001" step="0.001" value={line.grossWeight} onChange={e=>setIncomingLines(current=>current.map((x,i)=>i===index?{...x,grossWeight:e.target.value}:x))}/></label>
                <label className="gold-field">وزن الأحجار<input className="gold-form-input" type="number" min="0" step="0.001" value={line.stoneWeight} onChange={e=>setIncomingLines(current=>current.map((x,i)=>i===index?{...x,stoneWeight:e.target.value}:x))}/></label>
                <label className="gold-field col-span-2">التنزيل<input className="gold-form-input" type="number" min="0" step="0.01" value={line.deductionAmount} onChange={e=>setIncomingLines(current=>current.map((x,i)=>i===index?{...x,deductionAmount:e.target.value}:x))}/></label>
              </div>
              <div className="mt-2 flex justify-between border-t pt-2 text-[10px] gold-muted" style={{borderColor:"var(--gold-border)"}}><span>الصافي {weight(Number(line.grossWeight||0)-Number(line.stoneWeight||0))} جم</span><strong className="gold-accent">{money(quote?.total)} {currency}</strong></div>
            </div>)}</div>}
          </div>

          <div className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)"}}>
            <div className="mb-3 flex flex-wrap items-center justify-between gap-2"><div><h4 className="font-bold text-sm">الذهب الصادر للعميل</h4><p className="mt-1 text-[10px] gold-muted">قطع متاحة من مخزون الفرع وتُقيّم بسعر البيع.</p></div><div className="flex gap-2"><select className="gold-form-input min-w-[180px]" value={selectedOutgoingItem} onChange={e=>setSelectedOutgoingItem(e.target.value)}><option value="">اختر قطعة</option>{(itemsQuery.data || []).filter((item: AnyRow)=>!outgoingLines.some(line=>line.itemId===item.id)).map((item: AnyRow)=><option key={item.id} value={item.id}>{item.item_code} — {item.name}</option>)}</select><button type="button" className="gold-secondary-button" disabled={!selectedOutgoingItem} onClick={addOutgoingLine}><Plus size={13}/> إضافة</button></div></div>
            {outgoingLines.length===0 ? <div className="p-6 text-center text-xs gold-muted">أضف القطع التي سيستلمها العميل من المخزون.</div> : <div className="space-y-3">{outgoingRows.map(({line,item,price,quote},index)=><div key={line.itemId} className="rounded-lg border p-3" style={{borderColor:"var(--gold-border)",background:"var(--gold-surface)"}}>
              <div className="mb-2 flex items-start justify-between"><div><strong className="text-sm">{item?.name}</strong><div className="text-[10px] gold-muted">{item?.item_code} · {item?.karat?.name} · {weight(item?.net_gold_weight)} جم · {price ? "بيع " + money(price.sell_price_per_gram) + " " + currency : "لا يوجد سعر بيع"}</div></div><button type="button" className="gold-icon-button" onClick={()=>setOutgoingLines(current=>current.filter((_,i)=>i!==index))}><Trash2 size={14}/></button></div>
              <div className="grid grid-cols-2 gap-2">
                <label className="gold-field">المصنعية ({currency})<input className="gold-form-input" type="number" min="0" step={item?.labor_mode==="per_gram"?"0.0001":"0.01"} value={line.laborValue} onChange={e=>setOutgoingLines(current=>current.map((x,i)=>i===index?{...x,laborValue:e.target.value}:x))}/></label>
                <label className="gold-field">قيمة الأحجار<input className="gold-form-input" type="number" min="0" step="0.01" value={line.stoneAmount} onChange={e=>setOutgoingLines(current=>current.map((x,i)=>i===index?{...x,stoneAmount:e.target.value}:x))}/></label>
                <label className="gold-field">الخصم<input className="gold-form-input" type="number" min="0" step="0.01" value={line.discountAmount} onChange={e=>setOutgoingLines(current=>current.map((x,i)=>i===index?{...x,discountAmount:e.target.value}:x))}/></label>
                <label className="gold-field">الضريبة %<input className="gold-form-input" type="number" min="0" max="100" step="0.0001" value={line.taxRate} onChange={e=>setOutgoingLines(current=>current.map((x,i)=>i===index?{...x,taxRate:e.target.value}:x))}/></label>
              </div>
              <div className="mt-2 flex justify-end border-t pt-2 text-[10px] gold-muted" style={{borderColor:"var(--gold-border)"}}><strong className="gold-accent">قيمة الصادر: {money(quote?.total)} {currency}</strong></div>
            </div>)}</div>}
          </div>
        </div>

        <div className="grid grid-cols-1 gap-4 xl:grid-cols-2">
          <div className="gold-panel p-4"><h4 className="font-bold text-sm">ملخص المقايضة</h4><div className="mt-3 space-y-2 text-xs"><div className="flex justify-between"><span className="gold-muted">قيمة الذهب الوارد</span><strong>{money(incomingTotal)} {currency}</strong></div><div className="flex justify-between"><span className="gold-muted">قيمة الذهب الصادر</span><strong>{money(outgoingTotal)} {currency}</strong></div><div className="flex justify-between border-t pt-2" style={{borderColor:"var(--gold-border)"}}><span className="font-bold">{cashDirection==="in"?"الفرق المطلوب من العميل":cashDirection==="out"?"الفرق المستحق للعميل":"لا يوجد فرق نقدي"}</span><strong className="text-lg gold-accent">{money(cashAmount)} {currency}</strong></div></div></div>
          <div className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)"}}>
            <div className="mb-3 flex items-center justify-between"><h4 className="font-bold text-sm">{cashDirection==="in"?"تحصيل فرق المقايضة":cashDirection==="out"?"صرف فرق المقايضة":"التسوية النقدية"}</h4>{cashDirection!=="none"?<button type="button" className="gold-secondary-button !min-h-8 !px-3 !py-1 text-[10px]" onClick={()=>setCashLines(current=>[...current,emptyCash()])}><Plus size={13}/> إضافة دفعة</button>:null}</div>
            {cashDirection==="none" ? <div className="text-xs gold-muted">قيمة الذهب الوارد تساوي قيمة الذهب الصادر؛ لا توجد تسوية نقدية.</div> : cashLines.length===0 ? <div className="text-xs text-amber-700">أضف طرق تحصيل أو صرف مجموعها {money(cashAmount)} {currency}.</div> : <div className="space-y-2">{cashLines.map((row,index)=><div key={index} className="grid grid-cols-1 gap-2 rounded-lg border p-3 sm:grid-cols-2 xl:grid-cols-4" style={{borderColor:"var(--gold-border)"}}>
              <label className="gold-field">الطريقة<select className="gold-form-input" value={row.method} onChange={e=>setCashLines(current=>current.map((x,i)=>i===index?{...x,method:e.target.value as PaymentMethod,cashBoxId:"",bankAccountId:""}:x))}><option value="cash">نقداً</option><option value="bank_transfer">تحويل بنكي</option><option value="card">بطاقة</option><option value="other">أخرى</option></select></label>
              <label className="gold-field">المبلغ<input className="gold-form-input" type="number" min="0" step="0.01" value={row.amount} onChange={e=>setCashLines(current=>current.map((x,i)=>i===index?{...x,amount:e.target.value}:x))}/></label>
              {row.method==="cash"?<label className="gold-field">الصندوق<select className="gold-form-input" value={row.cashBoxId} onChange={e=>setCashLines(current=>current.map((x,i)=>i===index?{...x,cashBoxId:e.target.value}:x))}><option value="">اختر صندوقاً</option>{(cashBoxesQuery.data || []).map((box: AnyRow)=><option key={box.id} value={box.id}>{box.code} — {box.name}</option>)}</select></label>:null}
              {row.method==="bank_transfer"||row.method==="card"?<label className="gold-field">الحساب البنكي<select className="gold-form-input" value={row.bankAccountId} onChange={e=>setCashLines(current=>current.map((x,i)=>i===index?{...x,bankAccountId:e.target.value}:x))}><option value="">اختر حساباً</option>{(bankAccountsQuery.data || []).filter((bank: AnyRow)=>!bank.currency?.code||bank.currency.code===currency).map((bank: AnyRow)=><option key={bank.id} value={bank.id}>{bank.code} — {bank.bank_name}</option>)}</select></label>:null}
              {row.method==="other"?<label className="gold-field">المرجع<input className="gold-form-input" value={row.reference} onChange={e=>setCashLines(current=>current.map((x,i)=>i===index?{...x,reference:e.target.value}:x))}/></label>:null}
              <div className="flex items-end justify-end"><button type="button" className="gold-icon-button" onClick={()=>setCashLines(current=>current.filter((_,i)=>i!==index))}><Trash2 size={14}/></button></div>
            </div>)}</div>}
            {cashDirection!=="none"?<div className="mt-3 border-t pt-3 text-xs" style={{borderColor:"var(--gold-border)"}}>المسدد: <strong>{money(cashPaid)} {currency}</strong> / المطلوب: <strong>{money(cashAmount)} {currency}</strong></div>:null}
          </div>
        </div>

        {formError && <div className="rounded-lg border border-red-300 bg-red-50 p-3 text-xs text-red-700">{formError}</div>}
        <div className="flex justify-end gap-2 border-t pt-4" style={{borderColor:"var(--gold-border)"}}><button type="button" className="gold-secondary-button" onClick={()=>setShowForm(false)}>إلغاء</button><button type="submit" className="gold-primary-button" disabled={createExchange.isPending||!incomingValid||!outgoingValid||(cashDirection==="none"&&cashLines.length>0)||(cashDirection!=="none"&&Math.abs(cashPaid-cashAmount)>0.001)}>{createExchange.isPending?<Loader2 size={15} className="animate-spin"/>:<Plus size={15}/>} حفظ مسودة المقايضة</button></div>
      </form>
    </section>}

    <section className="gold-panel overflow-hidden">
      <div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><h3 className="font-bold">سجل المقايضات</h3><p className="mt-1 text-xs gold-muted">التأكيد يخرج القطع الصادرة ويدخل القطع الواردة ويسجل فرق النقد في معاملة واحدة.</p></div>
      {exchangesQuery.isLoading?<div className="p-10 text-center gold-muted"><Loader2 className="mx-auto mb-2 animate-spin"/>جارٍ تحميل المقايضات...</div>:exchangesQuery.isError?<div className="p-5 text-sm text-red-600">{(exchangesQuery.error as Error).message}</div>:(exchangesQuery.data||[]).length===0?<div className="p-10 text-center text-sm gold-muted">لا توجد عمليات مقايضة مسجلة.</div>:<div className="overflow-x-auto"><table className="w-full min-w-[1100px] text-sm"><thead><tr className="text-right text-[11px] gold-muted" style={{background:"var(--gold-surface-muted)"}}>{["رقم المقايضة","التاريخ","الطرف","الذهب الوارد","الذهب الصادر","فرق النقد","الحالة","الإجراء"].map(h=><th key={h} className="px-3 py-3 font-semibold">{h}</th>)}</tr></thead><tbody>{(exchangesQuery.data||[]).map((row: AnyRow)=><tr key={row.id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="px-3 py-3 font-semibold">{row.exchange_number}</td><td className="px-3 py-3 text-xs gold-muted">{dateLabel(row.exchange_date)}</td><td className="px-3 py-3 text-xs">{row.party_name}</td><td className="px-3 py-3 text-xs"><div>{money(row.incoming_total)} {row.currency_code}</div><details className="mt-1"><summary className="cursor-pointer text-[10px] gold-accent">تفاصيل الوارد</summary><div className="mt-2 space-y-1 text-[10px] gold-muted">{(row.incoming||[]).map((line: AnyRow)=><div key={line.id}>{line.item_name_snapshot} · {weight(line.net_gold_weight)} جم · {money(line.line_total)} {row.currency_code} {line.item?.item_code?"· "+line.item.item_code:""}</div>)}</div></details></td><td className="px-3 py-3 text-xs"><div>{money(row.outgoing_total)} {row.currency_code}</div><details className="mt-1"><summary className="cursor-pointer text-[10px] gold-accent">تفاصيل الصادر</summary><div className="mt-2 space-y-1 text-[10px] gold-muted">{(row.outgoing||[]).map((line: AnyRow)=><div key={line.id}>{line.item_code_snapshot} — {line.item_name_snapshot} · {weight(line.net_gold_weight)} جم · {money(line.line_total)} {row.currency_code}</div>)}</div></details></td><td className="px-3 py-3 text-xs tabular-nums"><div>{row.cash_direction==="in"?"يُحصّل من العميل":row.cash_direction==="out"?"يُصرف للعميل":"متوازن"}</div><strong>{money(row.cash_paid_amount)} {row.currency_code}</strong></td><td className="px-3 py-3"><span className={"rounded-full border px-2 py-1 text-[10px] "+statusClass(row.status)}>{STATUS_LABELS[row.status]}</span></td><td className="px-3 py-3">{row.status==="draft"?<div className="flex gap-1"><button type="button" className="gold-primary-button !min-h-8 !px-2 !py-1 text-[10px]" disabled={confirmExchange.isPending} onClick={()=>confirmExchange.mutate(row.id)}><ShieldCheck size={13}/> اعتماد</button><button type="button" className="gold-secondary-button !min-h-8 !px-2 !py-1 text-[10px]" disabled={cancelExchange.isPending} onClick={()=>cancelExchange.mutate(row.id)}><XCircle size={13}/> إلغاء</button></div>:<span className="text-[10px] gold-muted">{row.confirmed_at?dateLabel(row.confirmed_at):"—"}</span>}</td></tr>)}</tbody></table></div>}
    </section>
    <div className="flex flex-wrap items-center gap-2 text-[10px] gold-muted"><ShieldCheck size={13} className="gold-accent"/><span>بيانات الهوية خاصة، واعتماد المقايضة يتطلب مالكاً أو مديراً. فرق النقد يجب تسويته بالكامل.</span><span className="mr-2">·</span><span>الترحيل المحاسبي وربط أرصدة الصناديق يأتي في مرحلة التكامل المالي.</span></div>
  </div>;
}
