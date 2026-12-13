import { FormEvent, useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  CheckCircle2, FileText, Gem, Loader2, Plus, Receipt,
  RefreshCw, ShieldCheck, ShoppingCart, Trash2, XCircle, Printer
} from "lucide-react";
import { toast } from "sonner";
import { supabase } from "@/integrations/supabase/client";
import { useBranch } from "@/contexts/BranchContext";
import { calculateGoldQuote } from "@/features/gold/goldCalculations";
import { printGoldSale } from "@/features/gold/printGoldSale";

type AnyRow = Record<string, any>;
type Tab = "sales" | "returns";
type PaymentMethod = "cash" | "bank_transfer" | "card" | "other";
type PaymentDraft = {
  method: PaymentMethod;
  amount: string;
  cashBoxId: string;
  bankAccountId: string;
  reference: string;
};
type SaleLineDraft = {
  itemId: string;
  laborValue: string;
  stoneAmount: string;
  discountAmount: string;
  discountMode: "amount" | "percent";
  taxRate: string;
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
  const n = Number(value ?? 0);
  return n.toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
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
function defaultLabor(item: AnyRow, currency: string) {
  if (item.currency_code !== currency) return "";
  const raw = String(item.labor_value ?? "0");
  return item.labor_mode === "fixed_piece" ? Number(raw).toFixed(2) : raw;
}

export default function GoldSales({openCreate=false}:{openCreate?:boolean}={}) {
  const qc = useQueryClient();
  const { activeBranch, isLoading: branchLoading } = useBranch();
  const [tab, setTab] = useState<Tab>("sales");
  const [showSaleForm, setShowSaleForm] = useState(openCreate);
  const [saleDate, setSaleDate] = useState(new Date().toISOString().slice(0, 10));
  const [saleCustomerId, setSaleCustomerId] = useState("");
  const [saleCurrency, setSaleCurrency] = useState("YER");
  const [saleNotes, setSaleNotes] = useState("");
  const [saleItemToAdd, setSaleItemToAdd] = useState("");
  const [saleLines, setSaleLines] = useState<SaleLineDraft[]>([]);
  const [salePayments, setSalePayments] = useState<PaymentDraft[]>([]);
  const [saleError, setSaleError] = useState("");
  const [lastSavedId, setLastSavedId] = useState<string|null>(null);

  const [showReturnForm, setShowReturnForm] = useState(false);
  const [returnSaleId, setReturnSaleId] = useState("");
  const [returnItemIds, setReturnItemIds] = useState<string[]>([]);
  const [returnReason, setReturnReason] = useState("");
  const [returnNotes, setReturnNotes] = useState("");
  const [returnRefunds, setReturnRefunds] = useState<PaymentDraft[]>([]);
  const [returnError, setReturnError] = useState("");

  const customersQuery = useQuery({
    queryKey: ["gold-sales-customers", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("customers")
        .select("id,code,name,phone,credit_limit")
        .eq("is_active", true).order("name");
      if (error) throw error;
      return data || [];
    },
  });

  const itemsQuery = useQuery({
    queryKey: ["gold-sales-items", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_items")
        .select("id,item_code,barcode,name,status,branch_id,location_id,gross_weight,stone_weight,net_gold_weight,labor_mode,labor_value,purchase_cost,currency_code,karat_id,karat:gold_karats(name,karat_value),location:gold_locations(name)")
        .eq("branch_id", activeBranch!.id).eq("status", "available")
        .order("item_code");
      if (error) throw error;
      return data || [];
    },
  });

  const pricesQuery = useQuery({
    queryKey: ["gold-sales-prices", activeBranch?.id, saleCurrency],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_price_history")
        .select("id,branch_id,karat_id,currency_code,sell_price_per_gram,effective_at")
        .eq("currency_code", saleCurrency)
        .or("branch_id.is.null,branch_id.eq." + activeBranch!.id)
        .order("effective_at", { ascending: false }).order("created_at", { ascending: false }).limit(500);
      if (error) throw error;
      return data || [];
    },
  });

  const cashBoxesQuery = useQuery({
    queryKey: ["gold-sales-cashboxes", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("cash_boxes")
        .select("id,code,name").eq("branch_id", activeBranch!.id).eq("is_active", true).order("name");
      if (error) throw error;
      return data || [];
    },
  });

  const bankAccountsQuery = useQuery({
    queryKey: ["gold-sales-bank-accounts", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("bank_accounts")
        .select("id,code,bank_name,currency_id,currency:currencies(code)")
        .eq("branch_id", activeBranch!.id).eq("is_active", true).order("bank_name");
      if (error) throw error;
      return data || [];
    },
  });

  const salesQuery = useQuery({
    queryKey: ["gold-sales", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_sales")
        .select("id,invoice_number,branch_id,customer_id,sale_date,currency_code,status,subtotal,discount_amount,tax_amount,total_amount,paid_amount,due_amount,returned_amount,notes,created_at,confirmed_at,customer:customers(name),lines:gold_sale_lines(id,item_id,item_code_snapshot,item_name_snapshot,karat_id,karat_value,gross_weight,stone_weight,net_gold_weight,price_branch_id,price_effective_at,price_per_gram,purchase_cost_snapshot,purchase_currency_code_snapshot,gold_amount,labor_amount,stone_amount,discount_amount,tax_rate,tax_amount,line_total),payments:gold_sale_payments(id,payment_method,amount,currency_code,status,cash_box_id,bank_account_id,reference_number)")
        .eq("branch_id", activeBranch!.id)
        .order("created_at", { ascending: false }).limit(150);
      if (error) throw error;
      return data || [];
    },
  });

  const confirmedSalesQuery = useQuery({
    queryKey: ["gold-sales-return-source", activeBranch?.id],
    enabled: !!activeBranch?.id && tab === "returns",
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_sales")
        .select("id,invoice_number,sale_date,currency_code,total_amount,paid_amount,due_amount,returned_amount,customer_id,customer:customers(name),lines:gold_sale_lines(id,item_id,item_code_snapshot,item_name_snapshot,net_gold_weight,gross_weight,stone_weight,line_total,location_id,karat:gold_karats(name))")
        .eq("branch_id", activeBranch!.id).eq("status", "confirmed")
        .order("sale_date", { ascending: false }).limit(150);
      if (error) throw error;
      return data || [];
    },
  });

  const returnsQuery = useQuery({
    queryKey: ["gold-sales-returns", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_sale_returns")
        .select("id,return_number,branch_id,original_sale_id,customer_id,return_date,currency_code,status,subtotal,discount_amount,tax_amount,total_amount,due_reduction_amount,refund_amount,customer_credit_amount,reason,notes,created_at,confirmed_at,customer:customers(name),sale:gold_sales(invoice_number),lines:gold_sale_return_lines(id,sale_line_id,item_id,item_code_snapshot,item_name_snapshot,net_gold_weight,line_total),refunds:gold_sale_return_refunds(id,payment_method,amount,status)")
        .eq("branch_id", activeBranch!.id)
        .order("return_date", { ascending: false }).limit(150);
      if (error) throw error;
      return data || [];
    },
  });

  const priceMap = useMemo(() => {
    const map = new Map<string, AnyRow>();
    for (const row of (pricesQuery.data || []) as AnyRow[]) {
      const key = row.karat_id + "|" + row.currency_code;
      const existing = map.get(key);
      if (!existing || (row.branch_id === activeBranch?.id && existing.branch_id === null)) {
        map.set(key, row);
      }
    }
    return map;
  }, [pricesQuery.data, activeBranch?.id]);

  const itemMap = useMemo(() => new Map<string, AnyRow>(
    ((itemsQuery.data || []) as AnyRow[]).map(item => [item.id, item] as [string, AnyRow])
  ), [itemsQuery.data]);

  const quoteForLine = (line: SaleLineDraft) => {
    const item = itemMap.get(line.itemId);
    if (!item || item.currency_code !== saleCurrency) return null;
    const price = priceMap.get(item.karat_id + "|" + saleCurrency);
    if (!price || Number(price.sell_price_per_gram)<=0 || line.laborValue==="") return null;
    try {
      return calculateGoldQuote({
        grossWeight: String(item.gross_weight),
        stoneWeight: String(item.stone_weight),
        karatPricePerGram: String(price.sell_price_per_gram),
        laborMode: item.labor_mode,
        laborValue: line.laborValue || "0",
        stoneValue: line.stoneAmount || "0",
        discount: line.discountMode==="amount" ? line.discountAmount || "0" : "0",
        discountRatePercent: line.discountMode==="percent" ? line.discountAmount || "0" : undefined,
        taxRatePercent: line.taxRate || "0",
      });
    } catch {
      return null;
    }
  };

  const quoteRows = saleLines.map(line => ({ line, item: itemMap.get(line.itemId), quote: quoteForLine(line) }));
  const quotesValid = quoteRows.length > 0 && quoteRows.every(row => !!row.quote);
  const saleTotal = quoteRows.reduce((sum, row) => sum + Number(row.quote?.total || 0), 0);
  const saleTax = quoteRows.reduce((sum, row) => sum + Number(row.quote?.taxValue || 0), 0);
  const saleDiscount = quoteRows.reduce((sum, row) => sum + Number(row.quote?.discount || 0), 0);
  const saleSubtotal = saleTotal - saleTax + saleDiscount;
  const salePaid = salePayments.reduce((sum, row) => sum + (Number(row.amount) || 0), 0);
  const saleDue = saleTotal - salePaid;

  const activeReturnLineIds = useMemo(() => {
    const ids = new Set<string>();
    for (const row of (returnsQuery.data || []) as AnyRow[]) {
      if (row.status === "draft" || row.status === "confirmed") {
        for (const line of row.lines || []) ids.add(line.sale_line_id);
      }
    }
    return ids;
  }, [returnsQuery.data]);

  const selectedReturnSale = ((confirmedSalesQuery.data || []) as AnyRow[]).find(row => row.id === returnSaleId);
  const returnableLines = (selectedReturnSale?.lines || []).filter((line: AnyRow) =>
    !activeReturnLineIds.has(line.id)
  );
  const selectedReturnLines = (selectedReturnSale?.lines || []).filter((line: AnyRow) =>
    returnItemIds.includes(line.item_id)
  );
  const returnTotal = selectedReturnLines.reduce((sum: number, line: AnyRow) => sum + Number(line.line_total || 0), 0);
  const returnDueReduction = Math.min(returnTotal, Number(selectedReturnSale?.due_amount || 0));
  const returnRefundTotal = returnRefunds.reduce((sum, row) => sum + (Number(row.amount) || 0), 0);
  const returnPreviousRefunds = ((returnsQuery.data || []) as AnyRow[])
    .filter(row => row.original_sale_id === returnSaleId && row.status === "confirmed")
    .reduce((sum, row) => sum + Number(row.refund_amount || 0), 0);
  const returnMaxRefund = Math.max(0, Number(selectedReturnSale?.paid_amount || 0) - returnPreviousRefunds);
  const returnRefundLimit = Math.max(0, Math.min(returnTotal - returnDueReduction, returnMaxRefund));
  const returnCustomerCredit = returnTotal - returnDueReduction - returnRefundTotal;

  const invalidateGoldSales = async () => {
    await Promise.all([
      qc.invalidateQueries({ queryKey: ["gold-sales"] }),
      qc.invalidateQueries({ queryKey: ["gold-sales-return-source"] }),
      qc.invalidateQueries({ queryKey: ["gold-sales-returns"] }),
      qc.invalidateQueries({ queryKey: ["gold-sales-items"] }),
      qc.invalidateQueries({ queryKey: ["gold-items"] }),
      qc.invalidateQueries({ queryKey: ["gold-stock-items"] }),
      qc.invalidateQueries({ queryKey: ["gold-stock-movements"] }),
      qc.invalidateQueries({ queryKey: ["gold-dashboard-items"] }),
    ]);
  };

  const createSale = useMutation({
    mutationFn: async () => {
      if (!activeBranch?.id) throw new Error("اختر الفرع أولاً.");
      if (saleLines.length === 0 || !quotesValid) throw new Error("أضف قطعاً لها أسعار بيع معتمدة.");
      if (salePaid > saleTotal + 0.001) throw new Error("المدفوع أكبر من إجمالي الفاتورة.");
      if (!saleCustomerId && saleDue > 0.001) throw new Error("فاتورة العميل النقدي يجب أن تكون مدفوعة بالكامل.");
      const lines = quoteRows.map(({line,quote}) => ({
        item_id: line.itemId,
        labor_value: line.laborValue || "0",
        stone_amount: line.stoneAmount || "0",
        discount_amount: quote!.discount,
        tax_rate: line.taxRate || "0",
      }));
      const payments = salePayments.filter(row => Number(row.amount) > 0).map(row => ({
        payment_method: row.method,
        amount: row.amount,
        cash_box_id: row.method === "cash" ? row.cashBoxId || null : null,
        bank_account_id: row.method === "bank_transfer" || row.method === "card" ? row.bankAccountId || null : null,
        reference_number: row.reference || null,
      }));
      const { data, error } = await (supabase as any).rpc("gold_create_sale", {
        _branch_id: activeBranch.id,
        _customer_id: saleCustomerId || null,
        _sale_date: saleDate,
        _currency_code: saleCurrency,
        _lines: lines,
        _payments: payments,
        _notes: saleNotes.trim() || null,
      });
      if (error) throw error;
      return data;
    },
    onSuccess: (id: string) => {
      setLastSavedId(id);
      toast.success("تم حفظ مسودة الفاتورة بنجاح. راجعها واعتمدها من سجل الفواتير.");
      setSaleLines([]);
      setSalePayments([]);
      setSaleNotes("");
      setSaleCustomerId("");
      setShowSaleForm(false);
      setSaleError("");
      void invalidateGoldSales().then(()=>window.requestAnimationFrame(()=>document.getElementById((window.innerWidth<768?"gold-sale-mobile-":"gold-sale-")+id)?.scrollIntoView({behavior:"smooth",block:"center"})));
    },
    onError: (error: Error) => {
      setSaleError(error.message);
      toast.error(error.message);
    },
  });

  const confirmSale = useMutation({
    mutationFn: async (id: string) => {
      const { data, error } = await (supabase as any).rpc("gold_confirm_sale", { _sale_id: id });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidateGoldSales();
      toast.success("تم تأكيد الفاتورة وإخراج القطع من المخزون وتسجيل المقبوضات.");
    },
    onError: (error: Error) => toast.error(error.message),
  });

  const cancelSale = useMutation({
    mutationFn: async (id: string) => {
      const { data, error } = await (supabase as any).rpc("gold_cancel_sale", { _sale_id: id });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidateGoldSales();
      toast.success("تم إلغاء مسودة الفاتورة.");
    },
    onError: (error: Error) => toast.error(error.message),
  });

  const createReturn = useMutation({
    mutationFn: async () => {
      if (!returnSaleId) throw new Error("اختر فاتورة البيع الأصلية.");
      if (returnItemIds.length === 0) throw new Error("اختر القطع المراد إرجاعها.");
      if (!returnReason.trim()) throw new Error("أدخل سبب المرتجع.");
      if (returnRefundTotal < 0 || returnRefundTotal > returnRefundLimit + 0.001) {
        throw new Error("مبلغ الاسترداد النقدي أكبر من المبلغ المتاح بعد تخفيض ذمم العميل.");
      }
      if (returnCustomerCredit > 0.001 && !selectedReturnSale?.customer_id) {
        throw new Error("المرتجع النقدي لا يمكنه إنشاء رصيد دائن لعميل مجهول.");
      }
      const refunds = returnRefunds.filter(row => Number(row.amount) > 0).map(row => ({
        payment_method: row.method,
        amount: row.amount,
        cash_box_id: row.method === "cash" ? row.cashBoxId || null : null,
        bank_account_id: row.method === "bank_transfer" || row.method === "card" ? row.bankAccountId || null : null,
        reference_number: row.reference || null,
      }));
      const { data, error } = await (supabase as any).rpc("gold_create_sale_return", {
        _sale_id: returnSaleId,
        _item_ids: returnItemIds,
        _refunds: refunds,
        _reason: returnReason.trim(),
        _notes: returnNotes.trim() || null,
      });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidateGoldSales();
      setReturnItemIds([]);
      setReturnSaleId("");
      setReturnReason("");
      setReturnNotes("");
      setReturnRefunds([]);
      setShowReturnForm(false);
      setReturnError("");
      toast.success("تم إنشاء مسودة المرتجع. ستعود القطع للمخزون بعد اعتمادها.");
    },
    onError: (error: Error) => {
      setReturnError(error.message);
      toast.error(error.message);
    },
  });

  const confirmReturn = useMutation({
    mutationFn: async (id: string) => {
      const { data, error } = await (supabase as any).rpc("gold_confirm_sale_return", { _return_id: id });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidateGoldSales();
      toast.success("تم اعتماد المرتجع وإعادة القطع وتسجيل الاسترداد أو رصيد العميل.");
    },
    onError: (error: Error) => toast.error(error.message),
  });

  const cancelReturn = useMutation({
    mutationFn: async (id: string) => {
      const { data, error } = await (supabase as any).rpc("gold_cancel_sale_return", { _return_id: id });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidateGoldSales();
      toast.success("تم إلغاء مسودة المرتجع.");
    },
    onError: (error: Error) => toast.error(error.message),
  });

  const addSaleLine = () => {
    if (!saleItemToAdd) return;
    if (saleLines.some(line => line.itemId === saleItemToAdd)) {
      toast.error("هذه القطعة موجودة بالفعل في الفاتورة.");
      return;
    }
    const item = itemMap.get(saleItemToAdd);
    if (!item) return;
    const currency= saleLines.length===0 && salePayments.length===0 ? item.currency_code : saleCurrency;
    if(item.currency_code!==currency){toast.error("عملة القطعة تختلف عن عملة الفاتورة. أنشئ فاتورة بعملة القطعة؛ لا يتم تحويل الأسعار تلقائياً.");return;}
    if(currency!==saleCurrency)setSaleCurrency(currency);
    setSaleLines(current => [...current, {
      itemId: item.id,
      laborValue: defaultLabor(item, currency),
      stoneAmount: "0",
      discountAmount: "0",
      discountMode: "amount",
      taxRate: "0",
    }]);
    setSaleItemToAdd("");
  };

  const updateSaleLine = (itemId: string, field: Exclude<keyof SaleLineDraft,"itemId"|"discountMode">, value: string) => {
    setSaleLines(current => current.map(line => line.itemId === itemId ? { ...line, [field]: value } : line));
  };

  const updatePayment = (
    rows: PaymentDraft[],
    setRows: (rows: PaymentDraft[]) => void,
    index: number,
    patch: Partial<PaymentDraft>
  ) => setRows(rows.map((row, i) => i === index ? { ...row, ...patch } : row));

  const addPayment = (rows: PaymentDraft[], setRows: (rows: PaymentDraft[]) => void) =>
    setRows([...rows, emptyPayment()]);

  const removePayment = (rows: PaymentDraft[], setRows: (rows: PaymentDraft[]) => void, index: number) =>
    setRows(rows.filter((_, i) => i !== index));

  const submitSale = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if(createSale.isPending)return;
    const reduced=quoteRows.some(({line,item,quote})=>item&&quote&&(Number(line.laborValue)<Number(item.labor_value)||Number(quote.subtotal)<Number(item.purchase_cost)));
    if(reduced&&!window.confirm("توجد قطعة بسعر قبل الضريبة أقل من تكلفة شرائها أو بمصنعية أقل من المسجلة. هل تريد حفظ المسودة بهذه القيم؟"))return;
    setSaleError("");
    createSale.mutate();
  };
  const submitReturn = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setReturnError("");
    createReturn.mutate();
  };

  if (branchLoading) return <div className="gold-panel p-10 text-center gold-muted">جارٍ تحميل الفروع...</div>;
  if (!activeBranch) return <div className="gold-panel p-8 text-center"><Gem size={26} className="mx-auto gold-accent"/><h2 className="mt-3 font-bold">اختر الفرع أولاً</h2><p className="mt-2 text-sm gold-muted">حدد الفرع من الشريط العلوي لإدارة مبيعات الذهب.</p></div>;

  const renderPaymentRows = (
    rows: PaymentDraft[],
    setRows: (rows: PaymentDraft[]) => void,
    label: string
  ) => <div className="space-y-3">
    <div className="flex items-center justify-between"><h4 className="text-sm font-bold">{label}</h4><button type="button" className="gold-secondary-button !min-h-8 !px-3 !py-1 text-[10px]" onClick={() => addPayment(rows,setRows)}><Plus size={13}/> إضافة دفعة</button></div>
    {rows.length === 0 ? <div className="rounded-lg border p-3 text-xs gold-muted" style={{borderColor:"var(--gold-border)"}}>لا توجد دفعات مسجلة. يمكن ترك الفاتورة على الحساب إذا كان هناك عميل محدد.</div> : rows.map((row,index) => <div key={index} className="grid grid-cols-1 gap-2 rounded-xl border p-3 sm:grid-cols-2 xl:grid-cols-4" style={{borderColor:"var(--gold-border)"}}>
      <label className="gold-field">طريقة الدفع<select className="gold-form-input" value={row.method} onChange={e => updatePayment(rows,setRows,index,{method:e.target.value as PaymentMethod,cashBoxId:"",bankAccountId:""})}><option value="cash">نقداً</option><option value="bank_transfer">تحويل بنكي</option><option value="card">بطاقة</option><option value="other">أخرى</option></select></label>
      <label className="gold-field">المبلغ<input className="gold-form-input" type="number" min="0" step="0.01" value={row.amount} onChange={e => updatePayment(rows,setRows,index,{amount:e.target.value})} placeholder="0.00"/></label>
      {row.method === "cash" ? <label className="gold-field">الصندوق<select className="gold-form-input" value={row.cashBoxId} onChange={e => updatePayment(rows,setRows,index,{cashBoxId:e.target.value})}><option value="">اختر صندوقاً</option>{(cashBoxesQuery.data || []).map((box: AnyRow) => <option key={box.id} value={box.id}>{box.code} — {box.name}</option>)}</select></label> : null}
      {row.method === "bank_transfer" || row.method === "card" ? <label className="gold-field">الحساب البنكي<select className="gold-form-input" value={row.bankAccountId} onChange={e => updatePayment(rows,setRows,index,{bankAccountId:e.target.value})}><option value="">اختر حساباً</option>{(bankAccountsQuery.data || []).filter((bank: AnyRow) => !bank.currency?.code || bank.currency.code === (tab === "sales" ? saleCurrency : selectedReturnSale?.currency_code)).map((bank: AnyRow) => <option key={bank.id} value={bank.id}>{bank.code} — {bank.bank_name}</option>)}</select></label> : null}
      {row.method === "other" ? <label className="gold-field">رقم المرجع<input className="gold-form-input" value={row.reference} onChange={e => updatePayment(rows,setRows,index,{reference:e.target.value})} placeholder="مرجع العملية"/></label> : null}
      <div className="flex items-end justify-end"><button type="button" className="gold-icon-button" title="حذف الدفعة" onClick={() => removePayment(rows,setRows,index)}><Trash2 size={15}/></button></div>
    </div>)}
  </div>;

  return <div className="space-y-5">
    <div className="flex flex-wrap items-start justify-between gap-3">
      <div><div className="mb-2 inline-flex items-center gap-2 text-xs gold-accent"><ShoppingCart size={15}/> المبيعات والتحصيل</div><h1 className="text-2xl font-extrabold">مبيعات الذهب</h1><p className="mt-1 text-sm gold-muted">فواتير تحفظ سعر الجرام والوزن والمصنعية وقت البيع، مع دفعات متعددة ومردودات موثقة.</p></div>
      <div className="rounded-xl border px-3 py-2 text-xs gold-muted" style={{borderColor:"var(--gold-border)"}}><span className="font-semibold gold-accent">{activeBranch.name}</span><span className="mx-2 opacity-50">•</span>{(salesQuery.data || []).length} فاتورة</div>
    </div>

    <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
      <div className="gold-panel p-4"><div className="text-xs gold-muted">عدد الفواتير</div><div className="mt-2 text-2xl font-extrabold">{salesQuery.isLoading ? "..." : (salesQuery.data || []).length}</div></div>
      <div className="gold-panel p-4"><div className="text-xs gold-muted">إجمالي المبيعات المؤكدة</div><div className="mt-2 text-2xl font-extrabold tabular-nums gold-accent">{money(((salesQuery.data || []) as AnyRow[]).filter(x => x.status === "confirmed").reduce((s,x) => s + Number(x.total_amount) - Number(x.returned_amount || 0),0))}</div></div>
      <div className="gold-panel p-4"><div className="text-xs gold-muted">المبالغ المستحقة</div><div className="mt-2 text-2xl font-extrabold tabular-nums">{money(((salesQuery.data || []) as AnyRow[]).filter(x => x.status === "confirmed").reduce((s,x) => s + Number(x.due_amount),0))}</div></div>
    </div>

    <div className="gold-panel p-2"><div className="grid grid-cols-2 gap-2"><button type="button" className={tab === "sales" ? "gold-primary-button justify-center" : "gold-secondary-button justify-center"} onClick={() => setTab("sales")}><Receipt size={15}/> فواتير البيع</button><button type="button" className={tab === "returns" ? "gold-primary-button justify-center" : "gold-secondary-button justify-center"} onClick={() => setTab("returns")}><RefreshCw size={15}/> مرتجعات البيع</button></div></div>

    {tab === "sales" && <section className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3"><div><h2 className="font-bold">فواتير البيع</h2><p className="mt-1 text-xs gold-muted">إنشاء المسودة لا يخرج القطع من المخزون؛ التأكيد هو الذي يسجل البيع والتحصيل.</p></div><button type="button" className="gold-primary-button" onClick={() => {setShowSaleForm(v => !v);setSaleError("");}}>{showSaleForm ? <XCircle size={15}/> : <Plus size={15}/>} {showSaleForm ? "إغلاق" : "فاتورة بيع جديدة"}</button></div>

      {showSaleForm && <section className="gold-panel p-5">
        <div className="mb-4 flex items-center gap-3"><div className="gold-stat-icon"><FileText size={19}/></div><div><h3 className="font-bold">فاتورة ذهب جديدة</h3><p className="mt-1 text-xs gold-muted">سعر البيع يُقرأ من آخر سعر معتمد للفرع أو السعر العام، ثم يُحفظ كل شيء كنسخة ثابتة في الفاتورة.</p></div></div>
        <form onSubmit={submitSale} className="space-y-5">
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-4">
            <label className="gold-field">تاريخ الفاتورة<input className="gold-form-input" type="date" value={saleDate} onChange={e => setSaleDate(e.target.value)} required/></label>
            <label className="gold-field">العميل<select className="gold-form-input" value={saleCustomerId} onChange={e => setSaleCustomerId(e.target.value)}><option value="">عميل نقدي / بدون حساب</option>{(customersQuery.data || []).map((c: AnyRow) => <option key={c.id} value={c.id}>{c.code} — {c.name}</option>)}</select></label>
            <label className="gold-field">عملة الفاتورة<select className="gold-form-input" value={saleCurrency} disabled={saleLines.length>0||salePayments.length>0} onChange={e => setSaleCurrency(e.target.value)}><option value="YER">YER — ريال يمني</option><option value="SAR">SAR — ريال سعودي</option><option value="USD">USD — دولار أمريكي</option></select></label>
            <label className="gold-field">ملاحظات الفاتورة<input className="gold-form-input" value={saleNotes} onChange={e => setSaleNotes(e.target.value)} placeholder="اختياري"/></label>
          </div>

          <div className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)"}}>
            <div className="mb-3 flex flex-wrap items-center justify-between gap-2"><div><h4 className="font-bold text-sm">قطع الفاتورة</h4><p className="mt-1 text-[10px] gold-muted">القطع المتاحة للبيع في الفرع الحالي فقط.</p></div><div className="flex gap-2"><select className="gold-form-input min-w-[230px]" value={saleItemToAdd} onChange={e => setSaleItemToAdd(e.target.value)}><option value="">اختر قطعة لإضافتها</option>{(itemsQuery.data || []).filter((item: AnyRow) => !saleLines.some(line => line.itemId === item.id)).map((item: AnyRow) => <option key={item.id} value={item.id}>{item.item_code} — {item.name} ({item.karat?.name})</option>)}</select><button type="button" className="gold-secondary-button" disabled={!saleItemToAdd} onClick={addSaleLine}><Plus size={14}/> إضافة</button></div></div>
            {saleLines.length === 0 ? <div className="p-7 text-center text-xs gold-muted">اختر القطع الذهبية لإضافتها إلى الفاتورة.</div> : <div className="space-y-3">{quoteRows.map(({line,item,quote}) => <div key={line.itemId} className="rounded-xl border p-3" style={{borderColor:"var(--gold-border)",background:"var(--gold-surface)"}}>
              <div className="mb-3 flex items-start justify-between gap-2"><div><div className="font-bold text-sm">{item?.name || "قطعة"}</div><div className="mt-1 text-[10px] gold-muted">{item?.item_code} · {item?.karat?.name} · {weight(item?.net_gold_weight)} جم صافي · {item?.location?.name || "غير محدد"}</div></div><button type="button" className="gold-icon-button" title="حذف القطعة" onClick={() => setSaleLines(current => current.filter(x => x.itemId !== line.itemId))}><Trash2 size={14}/></button></div>
              <div className="grid grid-cols-2 gap-2 sm:grid-cols-4 xl:grid-cols-5">
                <label className="gold-field">المصنعية {item?.labor_mode === "per_gram" ? "للجرام" : "للقطعة"} ({saleCurrency})<input className="gold-form-input" type="number" min="0" step={item?.labor_mode === "per_gram" ? "0.0001" : "0.01"} value={line.laborValue} onChange={e => updateSaleLine(line.itemId,"laborValue",e.target.value)}/></label>
                <label className="gold-field">قيمة الأحجار ({saleCurrency})<input className="gold-form-input" type="number" min="0" step="0.01" value={line.stoneAmount} onChange={e => updateSaleLine(line.itemId,"stoneAmount",e.target.value)}/></label>
                <label className="gold-field">نوع الخصم<select className="gold-form-input" value={line.discountMode} onChange={e=>setSaleLines(old=>old.map(l=>l.itemId===line.itemId?{...l,discountMode:e.target.value==="percent"?"percent":"amount",discountAmount:"0"}:l))}><option value="amount">مبلغ ({saleCurrency})</option><option value="percent">نسبة %</option></select></label>
                <label className="gold-field">الخصم {line.discountMode==="percent"?"%":saleCurrency}<input className="gold-form-input" type="number" min="0" max={line.discountMode==="percent"?100:undefined} step={line.discountMode==="percent"?"0.0001":"0.01"} value={line.discountAmount} onChange={e=>updateSaleLine(line.itemId,"discountAmount",e.target.value)}/></label>
                <label className="gold-field">الضريبة %<input className="gold-form-input" type="number" min="0" max="100" step="0.0001" value={line.taxRate} onChange={e => updateSaleLine(line.itemId,"taxRate",e.target.value)}/></label>
                <div className="rounded-lg border p-2" style={{borderColor:"var(--gold-border)"}}><div className="text-[10px] gold-muted">سعر الجرام</div><div className="mt-1 font-bold tabular-nums">{priceMap.get((item?.karat_id || "") + "|" + saleCurrency)?money(priceMap.get((item?.karat_id || "") + "|" + saleCurrency)?.sell_price_per_gram):"غير محدد"} <small>{saleCurrency}</small></div></div>
              </div>
              {item&&<div className="mt-2 text-xs gold-muted">تكلفة الشراء المسجلة (داخلية): {money(item.purchase_cost)} {item.currency_code} · المصنعية المسجلة: {item.labor_value} {item.currency_code} <button type="button" className="gold-accent underline" onClick={()=>updateSaleLine(line.itemId,"laborValue",defaultLabor(item,saleCurrency))}>استعادة المصنعية</button></div>}
              {item&&quote&&(Number(line.laborValue)<Number(item.labor_value)||Number(quote.subtotal)<Number(item.purchase_cost))&&<div role="alert" className="mt-2 rounded-lg bg-amber-50 p-2 text-xs text-amber-800">تنبيه: المصنعية أقل من المسجلة أو السعر بعد الخصم وقبل الضريبة أقل من تكلفة الشراء.</div>}
              {quote ? <div className="mt-3 flex flex-wrap items-center justify-between gap-2 border-t pt-3 text-[10px] gold-muted" style={{borderColor:"var(--gold-border)"}}><span>قيمة الذهب: {money(quote.goldValue)} {saleCurrency}</span><span>المصنعية: {money(quote.laborValue)} {saleCurrency}</span><span>الأحجار: {money(quote.stoneValue)} {saleCurrency}</span><span>قبل الخصم: {money(Number(quote.goldValue)+Number(quote.laborValue)+Number(quote.stoneValue))} {saleCurrency}</span><span>الخصم: {money(quote.discount)} {saleCurrency}</span><span>الضريبة: {money(quote.taxValue)} {saleCurrency}</span><strong className="text-sm gold-accent">السعر النهائي: {money(quote.total)} {saleCurrency}</strong></div> : <div className="mt-3 rounded-lg bg-amber-50 p-2 text-[10px] text-amber-800">{pricesQuery.isFetching?"جارٍ جلب سعر البيع...":!priceMap.get((item?.karat_id||"")+"|"+saleCurrency)?"لا يوجد سعر بيع معتمد لهذا العيار بعملة "+saleCurrency+". حدّث أسعار الذهب أولاً.":"راجع المصنعية والخصم والضريبة والعملة؛ توجد قيمة غير صحيحة."}</div>}
            </div>)}</div>}
          </div>

          <div className="grid grid-cols-1 gap-4 xl:grid-cols-2">
            <div className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)"}}>
              {renderPaymentRows(salePayments,setSalePayments,"المدفوعات المختلطة")}
            </div>
            <div className="gold-panel p-4">
              <h4 className="font-bold text-sm">ملخص الفاتورة</h4>
              <div className="mt-3 space-y-2 text-xs"><div className="flex justify-between"><span className="gold-muted">قبل الخصم</span><strong>{money(saleSubtotal)} {saleCurrency}</strong></div><div className="flex justify-between"><span className="gold-muted">الخصم</span><strong>{money(saleDiscount)} {saleCurrency}</strong></div><div className="flex justify-between"><span className="gold-muted">الضريبة</span><strong>{money(saleTax)} {saleCurrency}</strong></div><div className="flex justify-between border-t pt-2" style={{borderColor:"var(--gold-border)"}}><span className="font-bold">الإجمالي</span><strong className="text-lg gold-accent">{money(saleTotal)} {saleCurrency}</strong></div><div className="flex justify-between"><span className="gold-muted">المدفوع</span><strong>{money(salePaid)} {saleCurrency}</strong></div><div className="flex justify-between"><span className="gold-muted">المتبقي</span><strong className={saleDue > 0 ? "text-amber-700" : "text-emerald-700"}>{money(saleDue)} {saleCurrency}</strong></div></div>
              {saleDiscount > 0 || saleDue > 0.001 ? <div className="mt-3 rounded-lg bg-amber-50 p-2 text-[10px] text-amber-800">الفاتورة التي تحتوي على خصم أو بيع آجل تحتاج اعتماد المالك أو المدير قبل التأكيد.</div> : null}
              {!saleCustomerId && saleDue > 0.001 ? <div className="mt-3 rounded-lg bg-amber-50 p-2 text-[10px] text-amber-800">الفاتورة النقدية يجب أن تكون مدفوعة بالكامل. اختر عميلاً إذا كان البيع على الحساب.</div> : null}
            </div>
          </div>
          {saleError && <div className="rounded-lg border border-red-300 bg-red-50 p-3 text-xs text-red-700">{saleError}</div>}
          <div className="flex justify-end gap-2 border-t pt-4" style={{borderColor:"var(--gold-border)"}}><button type="button" className="gold-secondary-button" onClick={() => setShowSaleForm(false)}>إلغاء</button><button type="submit" className="gold-primary-button" disabled={createSale.isPending || !quotesValid}>{createSale.isPending ? <Loader2 size={15} className="animate-spin"/> : <Plus size={15}/>} حفظ مسودة الفاتورة</button></div>
        </form>
      </section>}

      {lastSavedId&&<div role="status" className="rounded-xl border border-emerald-500/50 bg-emerald-50 text-emerald-800 p-3 text-sm">تم حفظ الفاتورة. {salesQuery.isFetching?"جارٍ تحديث السجل...":salesQuery.isError||!(salesQuery.data||[]).some((r:AnyRow)=>r.id===lastSavedId)?<>لم يظهر المستند في السجل بعد. <button type="button" className="underline" onClick={()=>salesQuery.refetch()}>تحديث السجل</button> دون إعادة إنشاء الفاتورة.</>:"راجع المستند المميز في سجل الفواتير أدناه."}</div>}
      <div className="gold-panel overflow-hidden">
        <div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><h3 className="font-bold">سجل فواتير الذهب</h3><p className="mt-1 text-xs gold-muted">الأسعار والأوزان المعروضة هي لقطات الفاتورة وقت إنشائها.</p></div>
        {salesQuery.isLoading ? <div className="p-10 text-center gold-muted"><Loader2 className="mx-auto mb-2 animate-spin"/>جارٍ تحميل الفواتير...</div> : salesQuery.isError ? <div className="p-5 text-sm text-red-600">{(salesQuery.error as Error).message}</div> : (salesQuery.data || []).length === 0 ? <div className="p-10 text-center text-sm gold-muted">لا توجد فواتير ذهب حتى الآن.</div> : <><div className="grid gap-3 p-3 md:hidden">{(salesQuery.data||[]).map((row:AnyRow)=><article id={"gold-sale-mobile-"+row.id} key={row.id} className={"rounded-lg border p-3 space-y-2 "+(lastSavedId===row.id?"bg-emerald-500/10":"")} style={{borderColor:"var(--gold-border)"}}><div className="flex justify-between gap-2"><strong className="text-sm break-all">{row.invoice_number}</strong><span className={"shrink-0 rounded-full border px-2 py-1 text-xs "+statusClass(row.status)}>{STATUS_LABELS[row.status]}</span></div><div className="text-xs gold-muted">{dateLabel(row.sale_date)} · {row.customer?.name||"عميل نقدي"}</div><div className="flex justify-between"><span>الإجمالي</span><strong>{money(row.total_amount)} {row.currency_code}</strong></div><div className="flex justify-between text-xs"><span>المدفوع: {money(row.paid_amount)}</span><span>المتبقي: {money(row.due_amount)}</span></div><details><summary className="cursor-pointer gold-accent text-xs">تفاصيل القطع ({row.lines?.length||0})</summary>{(row.lines||[]).map((l:AnyRow)=><div key={l.id} className="text-xs py-1">{l.item_name_snapshot} · {weight(l.net_gold_weight)} جم · {money(l.line_total)} {row.currency_code}</div>)}</details><div className="flex flex-wrap gap-2">{row.status==="draft"?<><button type="button" className="gold-primary-button" disabled={confirmSale.isPending||cancelSale.isPending} onClick={()=>confirmSale.mutate(row.id)}>تأكيد</button><button type="button" className="gold-secondary-button" disabled={confirmSale.isPending||cancelSale.isPending} onClick={()=>cancelSale.mutate(row.id)}>إلغاء</button></>:row.status==="confirmed"?<button type="button" className="gold-secondary-button" onClick={()=>printGoldSale(row,activeBranch.name)}><Printer size={14}/> طباعة / PDF</button>:null}</div></article>)}</div><div className="hidden md:block overflow-x-auto"><table className="w-full min-w-[1050px] text-sm"><thead><tr className="text-right text-[11px] gold-muted" style={{background:"var(--gold-surface-muted)"}}>{["رقم الفاتورة","التاريخ","العميل","القطع","الإجمالي","المدفوع","المتبقي","الحالة","الإجراء"].map(h => <th key={h} className="px-3 py-3 font-semibold">{h}</th>)}</tr></thead><tbody>{(salesQuery.data || []).map((row: AnyRow) => <tr id={"gold-sale-"+row.id} key={row.id} className={"border-t "+(lastSavedId===row.id?"bg-emerald-500/10":"")} style={{borderColor:"var(--gold-border)"}}><td className="px-3 py-3 font-semibold">{row.invoice_number}</td><td className="px-3 py-3 text-xs gold-muted">{dateLabel(row.sale_date)}</td><td className="px-3 py-3 text-xs">{row.customer?.name || "عميل نقدي"}</td><td className="px-3 py-3 text-xs"><div>{row.lines?.length || 0} قطعة</div><details className="mt-1"><summary className="cursor-pointer text-[10px] gold-accent">عرض التفاصيل</summary><div className="mt-2 space-y-1 text-[10px] gold-muted">{(row.lines || []).map((line: AnyRow) => <div key={line.id}>{line.item_code_snapshot} — {line.item_name_snapshot} · {weight(line.net_gold_weight)} جم · سعر الجرام {money(line.price_per_gram)} {row.currency_code} · {line.price_branch_id ? "سعر الفرع" : "السعر العام"} · {dateLabel(line.price_effective_at)} · {money(line.line_total)} {row.currency_code}</div>)}{(row.payments || []).length ? <div className="mt-2 border-t pt-2" style={{borderColor:"var(--gold-border)"}}>الدفعات: {(row.payments || []).map((payment: AnyRow) => PAYMENT_LABELS[payment.payment_method] + " " + money(payment.amount)).join(" · ")}</div> : null}</div></details></td><td className="px-3 py-3 font-bold tabular-nums"><div>{money(row.total_amount)} <small>{row.currency_code}</small></div>{Number(row.returned_amount) > 0 ? <div className="mt-1 text-[10px] font-normal text-red-600">مرتجع: {money(row.returned_amount)}</div> : null}</td><td className="px-3 py-3 tabular-nums text-emerald-700">{money(row.paid_amount)}</td><td className="px-3 py-3 tabular-nums">{money(row.due_amount)}</td><td className="px-3 py-3"><span className={"rounded-full border px-2 py-1 text-[10px] " + statusClass(row.status)}>{STATUS_LABELS[row.status]}</span></td><td className="px-3 py-3">{row.status === "draft" ? <div className="flex gap-1"><button type="button" className="gold-primary-button !min-h-8 !px-2 !py-1 text-[10px]" disabled={confirmSale.isPending} onClick={() => confirmSale.mutate(row.id)}><CheckCircle2 size={13}/> تأكيد</button><button type="button" className="gold-secondary-button !min-h-8 !px-2 !py-1 text-[10px]" disabled={cancelSale.isPending} onClick={() => cancelSale.mutate(row.id)}><XCircle size={13}/> إلغاء</button></div> : row.status==="confirmed"?<button type="button" className="gold-secondary-button whitespace-nowrap" onClick={()=>printGoldSale(row,activeBranch.name)}><Printer size={14}/> طباعة / PDF</button>:<span className="text-[10px] gold-muted">—</span>}</td></tr>)}</tbody></table></div></>}
      </div>
    </section>}

    {tab === "returns" && <section className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3"><div><h2 className="font-bold">مرتجعات مبيعات الذهب</h2><p className="mt-1 text-xs gold-muted">إرجاع القطعة كاملة من فاتورتها الأصلية، مع تخفيض المتبقي أو رد المبلغ أو تسجيل رصيد للعميل.</p></div><button type="button" className="gold-primary-button" onClick={() => {setShowReturnForm(v => !v);setReturnError("");}}>{showReturnForm ? <XCircle size={15}/> : <Plus size={15}/>} {showReturnForm ? "إغلاق" : "إنشاء مرتجع"}</button></div>
      {showReturnForm && <section className="gold-panel p-5">
        <div className="mb-4 flex items-center gap-3"><div className="gold-stat-icon"><RefreshCw size={19}/></div><div><h3 className="font-bold">مرتجع جديد</h3><p className="mt-1 text-xs gold-muted">لا تعود القطع إلى المخزون إلا بعد اعتماد المرتجع من مالك أو مدير.</p></div></div>
        <form onSubmit={submitReturn} className="space-y-4">
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-3">
            <label className="gold-field sm:col-span-2">فاتورة البيع الأصلية<select className="gold-form-input" value={returnSaleId} onChange={e => {setReturnSaleId(e.target.value);setReturnItemIds([]);setReturnRefunds([]);}}><option value="">اختر فاتورة مؤكدة</option>{(confirmedSalesQuery.data || []).map((sale: AnyRow) => <option key={sale.id} value={sale.id}>{sale.invoice_number} — {sale.customer?.name || "عميل نقدي"} — {money(sale.total_amount)} {sale.currency_code}</option>)}</select></label>
            <label className="gold-field">سبب المرتجع *<input className="gold-form-input" value={returnReason} onChange={e => setReturnReason(e.target.value)} maxLength={300} required placeholder="سبب الإرجاع"/></label>
          </div>
          {selectedReturnSale ? <div className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)"}}>
            <div className="mb-3 flex flex-wrap items-center justify-between gap-2"><div><h4 className="font-bold text-sm">القطع القابلة للإرجاع</h4><p className="mt-1 text-[10px] gold-muted">الفاتورة {selectedReturnSale.invoice_number} · المتبقي الحالي {money(selectedReturnSale.due_amount)} {selectedReturnSale.currency_code}</p></div><div className="text-xs gold-accent font-semibold">{returnItemIds.length} محددة</div></div>
            {returnableLines.length === 0 ? <div className="p-4 text-center text-xs gold-muted">لا توجد قطع متاحة للإرجاع من هذه الفاتورة؛ ربما أُعيدت بالفعل أو توجد مسودة مرتجع مفتوحة.</div> : <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">{returnableLines.map((line: AnyRow) => <label key={line.id} className="flex cursor-pointer items-center gap-3 rounded-lg border p-3 text-xs" style={{borderColor:"var(--gold-border)",background:"var(--gold-surface)"}}><input type="checkbox" checked={returnItemIds.includes(line.item_id)} onChange={e => setReturnItemIds(current => e.target.checked ? [...current,line.item_id] : current.filter(id => id !== line.item_id))}/><span className="min-w-0 flex-1"><span className="block truncate font-semibold">{line.item_name_snapshot}</span><span className="mt-1 block text-[10px] gold-muted">{line.item_code_snapshot} · {weight(line.net_gold_weight)} جم · {money(line.line_total)} {selectedReturnSale.currency_code}</span></span></label>)}</div>}
          </div> : null}

          {selectedReturnSale && returnItemIds.length > 0 ? <div className="grid grid-cols-1 gap-4 xl:grid-cols-2">
            <div className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)"}}>
              {renderPaymentRows(returnRefunds,setReturnRefunds,"طريقة ومبلغ الاسترداد النقدي")}
            </div>
            <div className="gold-panel p-4">
              <h4 className="font-bold text-sm">تسوية المرتجع</h4>
              <div className="mt-3 space-y-2 text-xs"><div className="flex justify-between"><span className="gold-muted">قيمة القطع المرتجعة</span><strong>{money(returnTotal)} {selectedReturnSale.currency_code}</strong></div><div className="flex justify-between"><span className="gold-muted">تخفيض ذمم العميل</span><strong>{money(returnDueReduction)} {selectedReturnSale.currency_code}</strong></div><div className="flex justify-between"><span className="gold-muted">المبلغ المسترد (الحد المتاح {money(returnRefundLimit)})</span><strong>{money(returnRefundTotal)} {selectedReturnSale.currency_code}</strong></div><div className="flex justify-between border-t pt-2" style={{borderColor:"var(--gold-border)"}}><span className="font-bold">رصيد دائن للعميل</span><strong className="gold-accent">{money(returnCustomerCredit)} {selectedReturnSale.currency_code}</strong></div></div>
              <p className="mt-3 text-[10px] gold-muted">لا يمكن رد مبلغ يتجاوز ما تم تحصيله فعلياً. إذا كان على العميل مبلغ غير مسدد، يُخفض أولاً قبل إنشاء رصيد دائن.</p>
            </div>
          </div> : null}
          <label className="gold-field">ملاحظات إضافية<input className="gold-form-input" value={returnNotes} onChange={e => setReturnNotes(e.target.value)} placeholder="اختياري"/></label>
          {returnError && <div className="rounded-lg border border-red-300 bg-red-50 p-3 text-xs text-red-700">{returnError}</div>}
          <div className="flex justify-end gap-2 border-t pt-4" style={{borderColor:"var(--gold-border)"}}><button type="button" className="gold-secondary-button" onClick={() => setShowReturnForm(false)}>إلغاء</button><button type="submit" className="gold-primary-button" disabled={createReturn.isPending || returnItemIds.length === 0}>{createReturn.isPending ? <Loader2 size={15} className="animate-spin"/> : <Plus size={15}/>} حفظ مسودة المرتجع</button></div>
        </form>
      </section>}
      <div className="gold-panel overflow-hidden">
        <div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><h3 className="font-bold">سجل المرتجعات</h3><p className="mt-1 text-xs gold-muted">تُعرض تفاصيل القطع وقيمة الاسترداد ورصيد العميل لكل مستند.</p></div>
        {returnsQuery.isLoading ? <div className="p-8 text-center gold-muted"><Loader2 className="mx-auto mb-2 animate-spin"/>جارٍ تحميل المرتجعات...</div> : returnsQuery.isError ? <div className="p-5 text-sm text-red-600">{(returnsQuery.error as Error).message}</div> : (returnsQuery.data || []).length === 0 ? <div className="p-10 text-center text-sm gold-muted">لا توجد مرتجعات مسجلة.</div> : <div className="overflow-x-auto"><table className="w-full min-w-[1050px] text-sm"><thead><tr className="text-right text-[11px] gold-muted" style={{background:"var(--gold-surface-muted)"}}>{["رقم المرتجع","الفاتورة الأصلية","العميل","القطع","الإجمالي","المسترد","رصيد العميل","الحالة","الإجراء"].map(h => <th key={h} className="px-3 py-3 font-semibold">{h}</th>)}</tr></thead><tbody>{(returnsQuery.data || []).map((row: AnyRow) => <tr key={row.id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="px-3 py-3 font-semibold">{row.return_number}</td><td className="px-3 py-3 text-xs">{row.sale?.invoice_number || "—"}</td><td className="px-3 py-3 text-xs">{row.customer?.name || "عميل نقدي"}</td><td className="px-3 py-3 text-xs"><div>{row.lines?.length || 0} قطعة</div><details className="mt-1"><summary className="cursor-pointer text-[10px] gold-accent">تفاصيل</summary><div className="mt-2 space-y-1 text-[10px] gold-muted">{(row.lines || []).map((line: AnyRow) => <div key={line.id}>{line.item_code_snapshot} — {line.item_name_snapshot} · {weight(line.net_gold_weight)} جم · {money(line.line_total)} {row.currency_code}</div>)}</div></details></td><td className="px-3 py-3 font-bold tabular-nums">{money(row.total_amount)} <small>{row.currency_code}</small></td><td className="px-3 py-3 tabular-nums">{money(row.refund_amount)}</td><td className="px-3 py-3 tabular-nums">{money(row.customer_credit_amount)}</td><td className="px-3 py-3"><span className={"rounded-full border px-2 py-1 text-[10px] " + statusClass(row.status)}>{STATUS_LABELS[row.status]}</span></td><td className="px-3 py-3">{row.status === "draft" ? <div className="flex gap-1"><button type="button" className="gold-primary-button !min-h-8 !px-2 !py-1 text-[10px]" disabled={confirmReturn.isPending} onClick={() => confirmReturn.mutate(row.id)}><ShieldCheck size={13}/> اعتماد</button><button type="button" className="gold-secondary-button !min-h-8 !px-2 !py-1 text-[10px]" disabled={cancelReturn.isPending} onClick={() => cancelReturn.mutate(row.id)}><XCircle size={13}/> إلغاء</button></div> : <span className="text-[10px] gold-muted">{row.confirmed_at ? dateLabel(row.confirmed_at) : "—"}</span>}</td></tr>)}</tbody></table></div>}
      </div>
    </section>}

    <div className="flex flex-wrap items-center gap-2 text-[10px] gold-muted"><ShieldCheck size={13} className="gold-accent"/><span>الأسعار والوزن محفوظة كلقطة غير قابلة للتغيير، والتأكيد يسجل حركة المخزون والتحصيل أو الاسترداد داخل معاملة واحدة.</span><span className="mr-2">·</span><span>الطباعة تعتمد على بيانات الفاتورة المحفوظة، ولا تعيد احتساب الأسعار.</span></div>
  </div>;
}
