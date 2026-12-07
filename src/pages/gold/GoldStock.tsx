import { FormEvent, useEffect, useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  ArrowDownLeft, ArrowLeftRight, ArrowUpRight, CheckCircle2, ClipboardCheck,
  FileClock, Gem, Loader2, MapPin, Package, Plus, RefreshCw,
  Search, ShieldCheck, Trash2, XCircle, Scale
} from "lucide-react";
import { toast } from "sonner";
import { supabase } from "@/integrations/supabase/client";
import { useBranch } from "@/contexts/BranchContext";
import { sumGoldWeights } from "@/features/gold/goldCalculations";

type Tab = "balances" | "ledger" | "transfers" | "adjustments";
type AnyRow = Record<string, any>;
type CountLine = { itemId: string; gross: string; stone: string };

const MOVEMENT_LABELS: Record<string, string> = {
  opening: "رصيد افتتاحي",
  purchase: "شراء",
  sale: "بيع",
  sale_return: "مردود بيع",
  scrap_purchase: "شراء كسر",
  exchange_in: "ذهب مستلم بالمقايضة",
  exchange_out: "ذهب مسلم بالمقايضة",
  transfer_in: "تحويل وارد",
  transfer_out: "تحويل صادر",
  workshop_out: "إرسال للورشة",
  workshop_in: "استلام من الورشة",
  repair_out: "إرسال للصيانة",
  repair_in: "استلام من الصيانة",
  adjustment: "تسوية جرد",
  melting_out: "إرسال للصهر",
  melting_in: "استلام من الصهر",
};
const STATUS_LABELS: Record<string, string> = {
  draft: "مسودة",
  approved: "معتمد",
  cancelled: "ملغي",
};

function formatWeight(value: unknown) {
  const raw = String(value ?? "0");
  const negative = raw.startsWith("-");
  const clean = negative ? raw.slice(1) : raw;
  const [whole = "0", fraction = ""] = clean.split(".");
  return (negative ? "-" : "") +
    whole.replace(/\B(?=(\d{3})+(?!\d))/g, ",") + "." +
    (fraction + "000").slice(0, 3);
}
function signedWeight(value: unknown) {
  const raw = String(value ?? "0");
  if (raw === "0" || raw === "0.000" || Number(raw) === 0) return formatWeight("0");
  return (Number(raw) > 0 ? "+" : "") + formatWeight(raw);
}
function dateTime(value: string) {
  return new Date(value).toLocaleString("ar-YE", { dateStyle: "medium", timeStyle: "short" });
}
function statusClass(status: string) {
  if (status === "approved") return "border-emerald-500/40 text-emerald-700 dark:text-emerald-300";
  if (status === "cancelled") return "border-red-500/40 text-red-600 dark:text-red-300";
  return "border-amber-500/40 text-amber-700 dark:text-amber-300";
}

export default function GoldStock() {
  const qc = useQueryClient();
  const { activeBranch, userBranches, isLoading: branchLoading } = useBranch();
  const [tab, setTab] = useState<Tab>("balances");
  const [destinationBranchId, setDestinationBranchId] = useState("");
  const [sourceLocationId, setSourceLocationId] = useState("");
  const [destinationLocationId, setDestinationLocationId] = useState("");
  const [selectedItemIds, setSelectedItemIds] = useState<string[]>([]);
  const [transferSearch, setTransferSearch] = useState("");
  const [transferNotes, setTransferNotes] = useState("");
  const [showTransferForm, setShowTransferForm] = useState(false);
  const [adjustmentLocationId, setAdjustmentLocationId] = useState("");
  const [adjustmentItemId, setAdjustmentItemId] = useState("");
  const [countLines, setCountLines] = useState<CountLine[]>([]);
  const [adjustmentReason, setAdjustmentReason] = useState("");
  const [adjustmentNotes, setAdjustmentNotes] = useState("");
  const [showAdjustmentForm, setShowAdjustmentForm] = useState(false);
  const [ledgerSearch, setLedgerSearch] = useState("");
  const [movementFilter, setMovementFilter] = useState("all");
  const [pageError, setPageError] = useState("");

  useEffect(() => {
    if (activeBranch?.id) {
      setDestinationBranchId(activeBranch.id);
      setSourceLocationId("");
      setDestinationLocationId("");
      setSelectedItemIds([]);
      setAdjustmentLocationId("");
      setCountLines([]);
    }
  }, [activeBranch?.id]);

  const locationsQuery = useQuery({
    queryKey: ["gold-stock-locations", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_locations")
        .select("id,name,location_code,location_type,is_active")
        .eq("branch_id", activeBranch!.id).eq("is_active", true).order("name");
      if (error) throw error;
      return data || [];
    },
  });

  const destinationLocationsQuery = useQuery({
    queryKey: ["gold-stock-destination-locations", destinationBranchId],
    enabled: !!destinationBranchId,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_locations")
        .select("id,name,location_code")
        .eq("branch_id", destinationBranchId).eq("is_active", true).order("name");
      if (error) throw error;
      return data || [];
    },
  });

  const itemsQuery = useQuery({
    queryKey: ["gold-stock-items", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_items")
        .select("id,item_code,barcode,name,item_type,status,branch_id,location_id,gross_weight,stone_weight,net_gold_weight,karat_id,karat:gold_karats(name,karat_value),location:gold_locations(name)")
        .eq("branch_id", activeBranch!.id).neq("status", "sold")
        .order("created_at", { ascending: false });
      if (error) throw error;
      return data || [];
    },
  });

  const movementsQuery = useQuery({
    queryKey: ["gold-stock-movements", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_stock_movements")
        .select("id,branch_id,related_branch_id,location_id,related_location_id,item_id,item_code_snapshot,item_name_snapshot,karat_id,movement_type,direction,gross_weight,stone_weight,net_gold_weight,net_weight_delta,gross_weight_delta,stone_weight_delta,reference_type,reference_id,notes,created_at,karat:gold_karats(name),location:gold_locations!gold_stock_movements_location_id_fkey(name),related_location:gold_locations!gold_stock_movements_related_location_id_fkey(name)")
        .eq("branch_id", activeBranch!.id)
        .order("created_at", { ascending: false }).limit(300);
      if (error) throw error;
      return data || [];
    },
  });

  const transfersQuery = useQuery({
    queryKey: ["gold-stock-transfers", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_stock_transfers")
        .select("id,transfer_number,branch_id,destination_branch_id,source_location_id,destination_location_id,status,notes,created_by,approved_by,created_at,approved_at,source_location:gold_locations!gold_stock_transfers_source_location_id_fkey(name),destination_location:gold_locations!gold_stock_transfers_destination_location_id_fkey(name),lines:gold_stock_transfer_lines(id,item_code,item_name,gross_weight,stone_weight)")
        .or("branch_id.eq." + activeBranch!.id + ",destination_branch_id.eq." + activeBranch!.id)
        .order("created_at", { ascending: false }).limit(100);
      if (error) throw error;
      return data || [];
    },
  });

  const adjustmentsQuery = useQuery({
    queryKey: ["gold-stock-adjustments", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any).from("gold_stock_adjustments")
        .select("id,adjustment_number,branch_id,location_id,reason,notes,status,created_by,approved_by,created_at,approved_at,location:gold_locations(name),lines:gold_stock_adjustment_lines(id,item_code,item_name,system_net_weight,counted_net_weight,net_difference)")
        .eq("branch_id", activeBranch!.id)
        .order("created_at", { ascending: false }).limit(100);
      if (error) throw error;
      return data || [];
    },
  });

  const invalidateStock = async () => {
    await Promise.all([
      qc.invalidateQueries({ queryKey: ["gold-stock-items"] }),
      qc.invalidateQueries({ queryKey: ["gold-stock-movements"] }),
      qc.invalidateQueries({ queryKey: ["gold-stock-transfers"] }),
      qc.invalidateQueries({ queryKey: ["gold-stock-adjustments"] }),
      qc.invalidateQueries({ queryKey: ["gold-items"] }),
      qc.invalidateQueries({ queryKey: ["gold-dashboard-items"] }),
    ]);
  };

  const createTransfer = useMutation({
    mutationFn: async () => {
      if (!activeBranch?.id) throw new Error("اختر الفرع أولاً.");
      if (!destinationBranchId) throw new Error("اختر فرع الوجهة.");
      if (selectedItemIds.length === 0) throw new Error("اختر قطعة واحدة على الأقل.");
      const { data, error } = await (supabase as any).rpc("gold_create_stock_transfer", {
        _source_branch_id: activeBranch.id,
        _destination_branch_id: destinationBranchId,
        _source_location_id: sourceLocationId || null,
        _destination_location_id: destinationLocationId || null,
        _item_ids: selectedItemIds,
        _notes: transferNotes.trim() || null,
      });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidateStock();
      setSelectedItemIds([]);
      setTransferNotes("");
      setShowTransferForm(false);
      toast.success("تم إنشاء مسودة التحويل. لم يتغير المخزون حتى اعتمادها.");
    },
    onError: (error: Error) => {
      setPageError(error.message);
      toast.error(error.message);
    },
  });

  const approveTransfer = useMutation({
    mutationFn: async (id: string) => {
      const { data, error } = await (supabase as any).rpc("gold_approve_stock_transfer", { _transfer_id: id });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidateStock();
      toast.success("تم اعتماد التحويل وتسجيل حركتي الصرف والاستلام.");
    },
    onError: (error: Error) => toast.error(error.message),
  });

  const cancelTransfer = useMutation({
    mutationFn: async (id: string) => {
      const { data, error } = await (supabase as any).rpc("gold_cancel_stock_transfer", { _transfer_id: id });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidateStock();
      toast.success("تم إلغاء مسودة التحويل.");
    },
    onError: (error: Error) => toast.error(error.message),
  });

  const createAdjustment = useMutation({
    mutationFn: async () => {
      if (!activeBranch?.id) throw new Error("اختر الفرع أولاً.");
      if (!adjustmentReason.trim()) throw new Error("أدخل سبب التسوية.");
      if (countLines.length === 0) throw new Error("أضف قطعة واحدة على الأقل إلى محضر الجرد.");
      const payload = countLines.map((line) => ({
        item_id: line.itemId,
        gross_weight: line.gross,
        stone_weight: line.stone || "0",
      }));
      const { data, error } = await (supabase as any).rpc("gold_create_stock_adjustment", {
        _branch_id: activeBranch.id,
        _location_id: adjustmentLocationId || null,
        _items: payload,
        _reason: adjustmentReason.trim(),
        _notes: adjustmentNotes.trim() || null,
      });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidateStock();
      setCountLines([]);
      setAdjustmentItemId("");
      setAdjustmentReason("");
      setAdjustmentNotes("");
      setShowAdjustmentForm(false);
      toast.success("تم إنشاء محضر الجرد كمسودة. لم تتغير الأوزان حتى الاعتماد.");
    },
    onError: (error: Error) => {
      setPageError(error.message);
      toast.error(error.message);
    },
  });

  const approveAdjustment = useMutation({
    mutationFn: async (id: string) => {
      const { data, error } = await (supabase as any).rpc("gold_approve_stock_adjustment", { _adjustment_id: id });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidateStock();
      toast.success("تم اعتماد التسوية وتحديث أوزان القطع مع تسجيل أثرها في دفتر الحركة.");
    },
    onError: (error: Error) => toast.error(error.message),
  });

  const cancelAdjustment = useMutation({
    mutationFn: async (id: string) => {
      const { data, error } = await (supabase as any).rpc("gold_cancel_stock_adjustment", { _adjustment_id: id });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await invalidateStock();
      toast.success("تم إلغاء مسودة الجرد.");
    },
    onError: (error: Error) => toast.error(error.message),
  });

  const balances = useMemo(() => {
    const groups = new Map<string, { karatId: string; karatName: string; count: number; available: number; weights: string[] }>();
    for (const item of (itemsQuery.data || []) as AnyRow[]) {
      const key = item.karat_id;
      const group = groups.get(key) || {
        karatId: key,
        karatName: item.karat?.name || "عيار غير معروف",
        count: 0,
        available: 0,
        weights: [],
      };
      group.count += 1;
      if (item.status === "available") group.available += 1;
      group.weights.push(String(item.net_gold_weight));
      groups.set(key, group);
    }
    return Array.from(groups.values()).map((group) => ({
      ...group,
      netWeight: sumGoldWeights(group.weights),
    })).sort((a, b) => a.karatName.localeCompare(b.karatName, "ar"));
  }, [itemsQuery.data]);

  const availableWeight = sumGoldWeights(
    ((itemsQuery.data || []) as AnyRow[])
      .filter((item) => item.status === "available")
      .map((item) => String(item.net_gold_weight))
  );
  const sourceItems = ((itemsQuery.data || []) as AnyRow[]).filter((item) =>
    item.status === "available" && (item.location_id || "") === sourceLocationId
  );
  const searchedSourceItems = sourceItems.filter((item) =>
    [item.name, item.item_code, item.barcode || ""].some((value) =>
      String(value).toLocaleLowerCase().includes(transferSearch.trim().toLocaleLowerCase())
    )
  );
  const adjustmentItems = ((itemsQuery.data || []) as AnyRow[]).filter((item) =>
    item.status === "available" && (item.location_id || "") === adjustmentLocationId
  );
  const ledgerRows = useMemo(() => {
    const needle = ledgerSearch.trim().toLocaleLowerCase();
    return ((movementsQuery.data || []) as AnyRow[]).filter((row) => {
      const matchesText = !needle || [
        row.item_name_snapshot, row.item_code_snapshot, row.karat?.name,
        row.notes, row.reference_id, MOVEMENT_LABELS[row.movement_type],
      ].some((value) => String(value || "").toLocaleLowerCase().includes(needle));
      const matchesType = movementFilter === "all" || row.movement_type === movementFilter;
      return matchesText && matchesType;
    });
  }, [movementsQuery.data, ledgerSearch, movementFilter]);

  const branchName = (id: string) => userBranches.find((branch) => branch.id === id)?.name || "فرع آخر";
  const addCountLine = () => {
    const item = adjustmentItems.find((row: AnyRow) => row.id === adjustmentItemId);
    if (!item) return;
    if (countLines.some((line) => line.itemId === item.id)) {
      toast.error("هذه القطعة موجودة بالفعل في محضر الجرد.");
      return;
    }
    setCountLines((current) => [...current, {
      itemId: item.id,
      gross: String(item.gross_weight),
      stone: String(item.stone_weight),
    }]);
    setAdjustmentItemId("");
  };

  const updateCountLine = (itemId: string, field: "gross" | "stone", value: string) => {
    setCountLines((current) => current.map((line) =>
      line.itemId === itemId ? { ...line, [field]: value } : line
    ));
  };

  const submitTransfer = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setPageError("");
    createTransfer.mutate();
  };
  const submitAdjustment = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setPageError("");
    createAdjustment.mutate();
  };

  if (branchLoading) return <div className="gold-panel p-10 text-center gold-muted">جارٍ تحميل الفروع...</div>;
  if (!activeBranch) return <div className="gold-panel p-8 text-center"><MapPin size={26} className="mx-auto gold-accent"/><h2 className="mt-3 font-bold">اختر الفرع أولاً</h2><p className="mt-2 text-sm gold-muted">حدد الفرع من الشريط العلوي لعرض حركة المخزون.</p></div>;

  const tabs: { id: Tab; label: string; icon: typeof Scale }[] = [
    { id: "balances", label: "الأرصدة الحالية", icon: Package },
    { id: "ledger", label: "دفتر الحركة", icon: FileClock },
    { id: "transfers", label: "التحويلات", icon: ArrowLeftRight },
    { id: "adjustments", label: "الجرد والتسويات", icon: ClipboardCheck },
  ];

  return <div className="space-y-5">
    <div className="flex flex-wrap items-start justify-between gap-3">
      <div>
        <div className="mb-2 inline-flex items-center gap-2 text-xs gold-accent"><Scale size={15}/> الرقابة على المخزون</div>
        <h1 className="text-2xl font-extrabold">حركة المخزون والجرد</h1>
        <p className="mt-1 text-sm gold-muted">دفتر وزني موثق، وتحويلات معتمدة، وتسويات لا تغيّر الرصيد قبل الموافقة.</p>
      </div>
      <div className="rounded-xl border px-3 py-2 text-xs gold-muted" style={{ borderColor: "var(--gold-border)" }}>
        <span className="font-semibold gold-accent">{activeBranch.name}</span>
        <span className="mx-2 opacity-50">•</span>
        {itemsQuery.isLoading ? "..." : (itemsQuery.data || []).length} قطعة في المخزون
      </div>
    </div>

    <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
      <div className="gold-panel p-4"><div className="text-xs gold-muted">إجمالي القطع غير المباعة</div><div className="mt-2 text-2xl font-extrabold tabular-nums">{itemsQuery.isLoading ? "..." : (itemsQuery.data || []).length}</div></div>
      <div className="gold-panel p-4"><div className="text-xs gold-muted">القطع المتاحة للحركة</div><div className="mt-2 text-2xl font-extrabold tabular-nums">{itemsQuery.isLoading ? "..." : (itemsQuery.data || []).filter((x: AnyRow) => x.status === "available").length}</div></div>
      <div className="gold-panel p-4"><div className="text-xs gold-muted">صافي وزن القطع المتاحة</div><div className="mt-2 text-2xl font-extrabold tabular-nums gold-accent">{itemsQuery.isLoading ? "..." : formatWeight(availableWeight)} <small className="text-xs gold-muted">جرام</small></div></div>
    </div>

    <div className="gold-panel p-2">
      <div className="grid grid-cols-2 gap-2 xl:grid-cols-4">
        {tabs.map((item) => <button key={item.id} type="button" onClick={() => setTab(item.id)} className={tab === item.id ? "gold-primary-button justify-center" : "gold-secondary-button justify-center"}>
          <item.icon size={15}/>{item.label}
        </button>)}
      </div>
    </div>

    {pageError && <div className="flex items-start justify-between gap-3 rounded-xl border border-red-300 bg-red-50 p-3 text-xs text-red-700"><span>{pageError}</span><button type="button" onClick={() => setPageError("")}><XCircle size={15}/></button></div>}

    {tab === "balances" && <section className="space-y-4">
      <div className="gold-panel overflow-hidden">
        <div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><h2 className="font-bold">الرصيد الحالي حسب العيار</h2><p className="mt-1 text-xs gold-muted">الرصيد محسوب من القطع المسجلة، وليس من جمع الحركات التاريخية.</p></div>
        {itemsQuery.isLoading ? <div className="p-10 text-center gold-muted"><Loader2 className="mx-auto mb-2 animate-spin"/>جارٍ احتساب الأرصدة...</div> : itemsQuery.isError ? <div className="p-5 text-sm text-red-600">{(itemsQuery.error as Error).message}</div> : balances.length === 0 ? <div className="p-12 text-center"><Gem size={25} className="mx-auto gold-accent"/><h3 className="mt-3 font-bold">لا توجد أرصدة حالياً</h3><p className="mt-1 text-xs gold-muted">أضف قطعاً إلى المخزون لتظهر أرصدتها هنا.</p></div> : <div className="grid grid-cols-1 gap-3 p-4 sm:grid-cols-2 xl:grid-cols-3">{balances.map((group) => <div key={group.karatId} className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)",background:"var(--gold-surface)"}}><div className="flex items-center justify-between"><span className="font-bold">{group.karatName}</span><span className="gold-stat-icon"><Gem size={18}/></span></div><div className="mt-4 text-2xl font-extrabold tabular-nums gold-accent">{formatWeight(group.netWeight)} <small className="text-xs gold-muted">جرام صافي</small></div><div className="mt-3 flex justify-between border-t pt-3 text-xs gold-muted" style={{borderColor:"var(--gold-border)"}}><span>{group.count} قطعة</span><span>{group.available} متاحة</span></div></div>)}</div>}
      </div>
      <div className="gold-panel overflow-hidden">
        <div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><h2 className="font-bold">تفصيل القطع حسب الموقع</h2><p className="mt-1 text-xs gold-muted">يشمل القطع المحجوزة أو الموقوفة، ويستثني القطع المباعة.</p></div>
        {itemsQuery.isLoading ? <div className="p-6 text-center gold-muted">جارٍ التحميل...</div> : <div className="overflow-x-auto"><table className="w-full min-w-[680px] text-sm"><thead><tr className="text-right text-[11px] gold-muted" style={{background:"var(--gold-surface-muted)"}}>{["رمز القطعة","اسم القطعة","العيار","الموقع","الحالة","صافي الوزن"].map((h) => <th key={h} className="px-4 py-3 font-semibold">{h}</th>)}</tr></thead><tbody>{((itemsQuery.data || []) as AnyRow[]).map((item) => <tr key={item.id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="px-4 py-3 text-xs font-semibold">{item.item_code}</td><td className="px-4 py-3">{item.name}</td><td className="px-4 py-3 text-xs">{item.karat?.name || "—"}</td><td className="px-4 py-3 text-xs">{item.location?.name || "غير محدد"}</td><td className="px-4 py-3 text-xs">{item.status === "available" ? "متاح" : item.status === "reserved" ? "محجوز" : item.status === "workshop" ? "لدى الورشة" : item.status === "repair" ? "صيانة" : "موقوف"}</td><td className="px-4 py-3 font-bold tabular-nums">{formatWeight(item.net_gold_weight)}</td></tr>)}</tbody></table></div>}
      </div>
    </section>}

    {tab === "ledger" && <section className="gold-panel overflow-hidden">
      <div className="flex flex-wrap items-center justify-between gap-3 border-b p-4" style={{borderColor:"var(--gold-border)"}}>
        <div><h2 className="font-bold">دفتر حركة الذهب</h2><p className="mt-1 text-xs gold-muted">سجل تاريخي لا يسمح بالتعديل أو الحذف المباشر.</p></div>
        <div className="flex flex-wrap gap-2">
          <div className="relative"><Search size={14} className="absolute right-3 top-3 gold-muted"/><input className="gold-form-input min-w-[190px] pr-9" value={ledgerSearch} onChange={e => setLedgerSearch(e.target.value)} placeholder="بحث بالقطعة أو المرجع"/></div>
          <select className="gold-form-input min-w-[145px]" value={movementFilter} onChange={e => setMovementFilter(e.target.value)}><option value="all">كل الحركات</option>{Object.entries(MOVEMENT_LABELS).map(([key,label]) => <option key={key} value={key}>{label}</option>)}</select>
        </div>
      </div>
      {movementsQuery.isLoading ? <div className="p-10 text-center gold-muted"><Loader2 className="mx-auto mb-2 animate-spin"/>جارٍ تحميل دفتر الحركة...</div> : movementsQuery.isError ? <div className="p-5 text-sm text-red-600">{(movementsQuery.error as Error).message}</div> : ledgerRows.length === 0 ? <div className="p-10 text-center text-sm gold-muted">لا توجد حركات مطابقة.</div> : <div className="overflow-x-auto"><table className="w-full min-w-[1050px] text-sm"><thead><tr className="text-right text-[11px] gold-muted" style={{background:"var(--gold-surface-muted)"}}>{["التاريخ","نوع الحركة","القطعة","العيار","الموقع","الاتجاه","الإجمالي","الأحجار","صافي الحركة","المرجع"].map(h => <th key={h} className="px-3 py-3 font-semibold">{h}</th>)}</tr></thead><tbody>{ledgerRows.map((row: AnyRow) => <tr key={row.id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="whitespace-nowrap px-3 py-3 text-[10px] gold-muted">{dateTime(row.created_at)}</td><td className="px-3 py-3 text-xs font-semibold">{MOVEMENT_LABELS[row.movement_type] || row.movement_type}</td><td className="px-3 py-3"><div className="text-xs font-semibold">{row.item_name_snapshot || "قطعة"}</div><div className="text-[10px] gold-muted">{row.item_code_snapshot || row.item_id?.slice(0,8) || "—"}</div></td><td className="px-3 py-3 text-xs">{row.karat?.name || "—"}</td><td className="px-3 py-3 text-xs">{row.location?.name || "غير محدد"}{row.related_location?.name ? <div className="text-[10px] gold-muted">إلى: {row.related_location.name}</div> : null}</td><td className="px-3 py-3"><span className={"inline-flex items-center gap-1 text-xs " + (row.direction === "in" ? "text-emerald-700 dark:text-emerald-300" : "text-red-600 dark:text-red-300")}>{row.direction === "in" ? <ArrowDownLeft size={13}/> : <ArrowUpRight size={13}/>} {row.direction === "in" ? "وارد" : "صادر"}</span></td><td className="px-3 py-3 tabular-nums">{formatWeight(row.gross_weight)}{row.movement_type === "adjustment" && Number(row.gross_weight_delta) !== 0 ? <div className="text-[9px] gold-muted">فرق: {signedWeight(row.gross_weight_delta)}</div> : null}</td><td className="px-3 py-3 tabular-nums">{formatWeight(row.stone_weight)}{row.movement_type === "adjustment" && Number(row.stone_weight_delta) !== 0 ? <div className="text-[9px] gold-muted">فرق: {signedWeight(row.stone_weight_delta)}</div> : null}</td><td className={"px-3 py-3 font-bold tabular-nums " + (Number(row.net_weight_delta) >= 0 ? "text-emerald-700 dark:text-emerald-300" : "text-red-600 dark:text-red-300")}>{signedWeight(row.net_weight_delta)}</td><td className="px-3 py-3 text-[10px] gold-muted">{row.reference_type || "—"}{row.reference_id ? " · " + row.reference_id.slice(0,8) : ""}</td></tr>)}</tbody></table></div>}
      <div className="border-t px-4 py-3 text-[10px] gold-muted" style={{borderColor:"var(--gold-border)"}}>يعرض آخر {ledgerRows.length} حركة من سجل الفرع. صافي الحركة موجب للوارد وسالب للصادر.</div>
    </section>}

    {tab === "transfers" && <section className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3"><div><h2 className="font-bold">تحويلات المخزون</h2><p className="mt-1 text-xs gold-muted">تحويل بين خزائن الفرع أو بين الفروع المرتبطة بحسابك.</p></div><button type="button" className="gold-primary-button" onClick={() => {setShowTransferForm(v => !v);setPageError("");}}>{showTransferForm ? <XCircle size={15}/> : <Plus size={15}/>} {showTransferForm ? "إغلاق النموذج" : "إنشاء تحويل"}</button></div>
      {showTransferForm && <section className="gold-panel p-5">
        <div className="mb-4 flex items-center gap-3"><div className="gold-stat-icon"><ArrowLeftRight size={19}/></div><div><h3 className="font-bold">مسودة تحويل جديدة</h3><p className="mt-1 text-xs gold-muted">لن تتغير مواقع القطع إلا بعد اعتماد المستند.</p></div></div>
        <form onSubmit={submitTransfer} className="space-y-4">
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-4">
            <label className="gold-field">موقع المصدر<select className="gold-form-input" value={sourceLocationId} onChange={e => {setSourceLocationId(e.target.value);setSelectedItemIds([]);}}><option value="">غير محدد</option>{(locationsQuery.data || []).map((l: AnyRow) => <option key={l.id} value={l.id}>{l.name}</option>)}</select></label>
            <label className="gold-field">فرع الوجهة<select className="gold-form-input" value={destinationBranchId} onChange={e => {setDestinationBranchId(e.target.value);setDestinationLocationId("");}}>{userBranches.map((b: AnyRow) => <option key={b.id} value={b.id}>{b.name}</option>)}</select></label>
            <label className="gold-field">موقع الوجهة<select className="gold-form-input" value={destinationLocationId} onChange={e => setDestinationLocationId(e.target.value)}><option value="">غير محدد</option>{(destinationLocationsQuery.data || []).map((l: AnyRow) => <option key={l.id} value={l.id}>{l.name}</option>)}</select></label>
            <label className="gold-field">ملاحظات التحويل<input className="gold-form-input" value={transferNotes} onChange={e => setTransferNotes(e.target.value)} placeholder="سبب أو ملاحظات اختيارية"/></label>
          </div>
          <div className="rounded-xl border p-3" style={{borderColor:"var(--gold-border)"}}>
            <div className="mb-3 flex flex-wrap items-center justify-between gap-2"><div><div className="text-sm font-bold">اختر القطع المتاحة في موقع المصدر</div><div className="mt-1 text-[10px] gold-muted">يمكن تحديد أكثر من قطعة في المستند نفسه.</div></div><div className="text-xs font-semibold gold-accent">{selectedItemIds.length} محددة</div></div>
            <div className="relative mb-3"><Search size={14} className="absolute right-3 top-3 gold-muted"/><input className="gold-form-input pr-9" value={transferSearch} onChange={e => setTransferSearch(e.target.value)} placeholder="بحث باسم القطعة أو الرمز أو الباركود"/></div>
            {searchedSourceItems.length === 0 ? <div className="p-5 text-center text-xs gold-muted">لا توجد قطع متاحة في موقع المصدر المحدد.</div> : <div className="grid max-h-64 grid-cols-1 gap-2 overflow-y-auto sm:grid-cols-2">{searchedSourceItems.map((item: AnyRow) => <label key={item.id} className="flex cursor-pointer items-center gap-3 rounded-lg border p-3 text-xs" style={{borderColor:"var(--gold-border)",background:"var(--gold-surface)"}}><input type="checkbox" checked={selectedItemIds.includes(item.id)} onChange={e => setSelectedItemIds(current => e.target.checked ? [...current,item.id] : current.filter(id => id !== item.id))}/><span className="min-w-0 flex-1"><span className="block truncate font-semibold">{item.name}</span><span className="mt-1 block text-[10px] gold-muted">{item.item_code} · {item.karat?.name || "—"} · {formatWeight(item.net_gold_weight)} جم</span></span></label>)}</div>}
          </div>
          <div className="flex justify-end gap-2 border-t pt-4" style={{borderColor:"var(--gold-border)"}}><button type="button" className="gold-secondary-button" onClick={() => setShowTransferForm(false)}>إلغاء</button><button type="submit" className="gold-primary-button" disabled={createTransfer.isPending || selectedItemIds.length === 0}>{createTransfer.isPending ? <Loader2 size={15} className="animate-spin"/> : <Plus size={15}/>} حفظ مسودة التحويل</button></div>
        </form>
      </section>}
      <div className="gold-panel overflow-hidden">
        <div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><h3 className="font-bold">سجل التحويلات</h3><p className="mt-1 text-xs gold-muted">المستندات التي يكون الفرع الحالي مصدراً لها أو وجهة لها.</p></div>
        {transfersQuery.isLoading ? <div className="p-8 text-center gold-muted"><Loader2 className="mx-auto mb-2 animate-spin"/>جارٍ تحميل التحويلات...</div> : transfersQuery.isError ? <div className="p-5 text-sm text-red-600">{(transfersQuery.error as Error).message}</div> : (transfersQuery.data || []).length === 0 ? <div className="p-10 text-center text-sm gold-muted">لا توجد تحويلات مسجلة.</div> : <div className="overflow-x-auto"><table className="w-full min-w-[850px] text-sm"><thead><tr className="text-right text-[11px] gold-muted" style={{background:"var(--gold-surface-muted)"}}>{["رقم المستند","من الفرع / الموقع","إلى الفرع / الموقع","القطع","التاريخ","الحالة","الإجراء"].map(h => <th key={h} className="px-4 py-3 font-semibold">{h}</th>)}</tr></thead><tbody>{(transfersQuery.data || []).map((row: AnyRow) => <tr key={row.id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="px-4 py-3 font-semibold">{row.transfer_number}</td><td className="px-4 py-3 text-xs">{branchName(row.branch_id)}<div className="text-[10px] gold-muted">{row.source_location?.name || "غير محدد"}</div></td><td className="px-4 py-3 text-xs">{branchName(row.destination_branch_id)}<div className="text-[10px] gold-muted">{row.destination_location?.name || "غير محدد"}</div></td><td className="px-4 py-3 text-xs"><div>{row.lines?.length || 0} قطعة</div>{row.lines?.length ? <details className="mt-1"><summary className="cursor-pointer text-[10px] gold-accent">تفاصيل القطع</summary><div className="mt-2 space-y-1 text-[10px] gold-muted">{row.lines.map((line: AnyRow) => <div key={line.id}>{line.item_code} — {line.item_name} · {formatWeight(Number(line.gross_weight) - Number(line.stone_weight))} جم</div>)}</div></details> : null}</td><td className="px-4 py-3 text-[10px] gold-muted">{dateTime(row.created_at)}</td><td className="px-4 py-3"><span className={"rounded-full border px-2 py-1 text-[10px] " + statusClass(row.status)}>{STATUS_LABELS[row.status] || row.status}</span></td><td className="px-4 py-3">{row.status === "draft" ? <div className="flex gap-1"><button type="button" className="gold-primary-button !min-h-8 !px-2 !py-1 text-[10px]" disabled={approveTransfer.isPending} onClick={() => approveTransfer.mutate(row.id)}><CheckCircle2 size={13}/> اعتماد</button><button type="button" className="gold-secondary-button !min-h-8 !px-2 !py-1 text-[10px]" disabled={cancelTransfer.isPending} onClick={() => cancelTransfer.mutate(row.id)}><XCircle size={13}/> إلغاء</button></div> : <span className="text-[10px] gold-muted">{row.approved_at ? dateTime(row.approved_at) : "—"}</span>}</td></tr>)}</tbody></table></div>}
      </div>
    </section>}

    {tab === "adjustments" && <section className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3"><div><h2 className="font-bold">الجرد والتسويات الوزنية</h2><p className="mt-1 text-xs gold-muted">تسجيل الوزن الفعلي ثم اعتماد الفرق من مالك أو مدير مخوّل.</p></div><button type="button" className="gold-primary-button" onClick={() => {setShowAdjustmentForm(v => !v);setPageError("");}}>{showAdjustmentForm ? <XCircle size={15}/> : <Plus size={15}/>} {showAdjustmentForm ? "إغلاق النموذج" : "محضر جرد جديد"}</button></div>
      {showAdjustmentForm && <section className="gold-panel p-5">
        <div className="mb-4 flex items-center gap-3"><div className="gold-stat-icon"><ClipboardCheck size={19}/></div><div><h3 className="font-bold">محضر جرد وتسوية</h3><p className="mt-1 text-xs gold-muted">يسجل النظام رصيد القطعة قبل الجرد ويمنع اعتماد المحضر إذا تغيرت القطعة قبل الموافقة.</p></div></div>
        <form onSubmit={submitAdjustment} className="space-y-4">
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-3">
            <label className="gold-field">موقع الجرد<select className="gold-form-input" value={adjustmentLocationId} onChange={e => {setAdjustmentLocationId(e.target.value);setCountLines([]);}}><option value="">غير محدد</option>{(locationsQuery.data || []).map((l: AnyRow) => <option key={l.id} value={l.id}>{l.name}</option>)}</select></label>
            <label className="gold-field">إضافة قطعة إلى المحضر<select className="gold-form-input" value={adjustmentItemId} onChange={e => setAdjustmentItemId(e.target.value)}><option value="">اختر قطعة</option>{adjustmentItems.filter((item: AnyRow) => !countLines.some(line => line.itemId === item.id)).map((item: AnyRow) => <option key={item.id} value={item.id}>{item.item_code} — {item.name}</option>)}</select></label>
            <div className="flex items-end"><button type="button" className="gold-secondary-button w-full" disabled={!adjustmentItemId} onClick={addCountLine}><Plus size={15}/> إضافة القطعة للمحضر</button></div>
            <label className="gold-field sm:col-span-2 xl:col-span-3">سبب الجرد / التسوية *<input className="gold-form-input" value={adjustmentReason} onChange={e => setAdjustmentReason(e.target.value)} required maxLength={300} placeholder="مثال: جرد فعلي دوري، تصحيح وزن بعد الفحص..."/></label>
            <label className="gold-field sm:col-span-2 xl:col-span-3">ملاحظات إضافية<input className="gold-form-input" value={adjustmentNotes} onChange={e => setAdjustmentNotes(e.target.value)} placeholder="اختياري"/></label>
          </div>
          {countLines.length > 0 && <div className="overflow-x-auto rounded-xl border" style={{borderColor:"var(--gold-border)"}}><table className="w-full min-w-[760px] text-xs"><thead><tr className="text-right gold-muted" style={{background:"var(--gold-surface-muted)"}}>{["القطعة","وزن النظام","الوزن الإجمالي الفعلي","الأحجار الفعلية","الفرق الصافي",""].map(h => <th key={h} className="px-3 py-3">{h}</th>)}</tr></thead><tbody>{countLines.map(line => {const item = ((itemsQuery.data || []) as AnyRow[]).find(x => x.id === line.itemId);let net = 0;try {net = Number(line.gross) - Number(line.stone || 0);} catch {}return <tr key={line.itemId} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="px-3 py-3"><div className="font-semibold">{item?.name || "قطعة"}</div><div className="text-[10px] gold-muted">{item?.item_code}</div></td><td className="px-3 py-3 tabular-nums">{formatWeight(item?.net_gold_weight)}</td><td className="px-3 py-3"><input className="gold-form-input !min-h-8 !py-1" type="number" min="0.001" step="0.001" value={line.gross} onChange={e => updateCountLine(line.itemId,"gross",e.target.value)}/></td><td className="px-3 py-3"><input className="gold-form-input !min-h-8 !py-1" type="number" min="0" step="0.001" value={line.stone} onChange={e => updateCountLine(line.itemId,"stone",e.target.value)}/></td><td className={"px-3 py-3 font-bold tabular-nums " + (net - Number(item?.net_gold_weight || 0) >= 0 ? "text-emerald-700" : "text-red-600")}>{signedWeight((net - Number(item?.net_gold_weight || 0)).toFixed(3))}</td><td className="px-3 py-3"><button type="button" className="gold-icon-button" title="حذف من المحضر" onClick={() => setCountLines(current => current.filter(x => x.itemId !== line.itemId))}><Trash2 size={14}/></button></td></tr>;})}</tbody></table></div>}
          <div className="flex justify-end gap-2 border-t pt-4" style={{borderColor:"var(--gold-border)"}}><button type="button" className="gold-secondary-button" onClick={() => setShowAdjustmentForm(false)}>إلغاء</button><button type="submit" className="gold-primary-button" disabled={createAdjustment.isPending || countLines.length === 0}>{createAdjustment.isPending ? <Loader2 size={15} className="animate-spin"/> : <Plus size={15}/>} حفظ محضر الجرد كمسودة</button></div>
        </form>
      </section>}
      <div className="gold-panel overflow-hidden">
        <div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><h3 className="font-bold">محاضر الجرد والتسوية</h3><p className="mt-1 text-xs gold-muted">التسويات المعتمدة فقط هي التي تؤثر في أوزان القطع ودفتر الحركة.</p></div>
        {adjustmentsQuery.isLoading ? <div className="p-8 text-center gold-muted"><Loader2 className="mx-auto mb-2 animate-spin"/>جارٍ تحميل المحاضر...</div> : adjustmentsQuery.isError ? <div className="p-5 text-sm text-red-600">{(adjustmentsQuery.error as Error).message}</div> : (adjustmentsQuery.data || []).length === 0 ? <div className="p-10 text-center text-sm gold-muted">لا توجد محاضر جرد حتى الآن.</div> : <div className="overflow-x-auto"><table className="w-full min-w-[900px] text-sm"><thead><tr className="text-right text-[11px] gold-muted" style={{background:"var(--gold-surface-muted)"}}>{["رقم المحضر","الموقع","السبب","القطع","تاريخ الإنشاء","الحالة","الإجراء"].map(h => <th key={h} className="px-4 py-3 font-semibold">{h}</th>)}</tr></thead><tbody>{(adjustmentsQuery.data || []).map((row: AnyRow) => <tr key={row.id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="px-4 py-3 font-semibold">{row.adjustment_number}</td><td className="px-4 py-3 text-xs">{row.location?.name || "غير محدد"}</td><td className="px-4 py-3 text-xs">{row.reason}</td><td className="px-4 py-3 text-xs"><div>{row.lines?.length || 0} قطعة</div>{row.lines?.length ? <details className="mt-1"><summary className="cursor-pointer text-[10px] gold-accent">تفاصيل الفروقات</summary><div className="mt-2 space-y-1 text-[10px] gold-muted">{row.lines.map((line: AnyRow) => <div key={line.id}>{line.item_code} — {line.item_name}: {formatWeight(line.system_net_weight)} ← {formatWeight(line.counted_net_weight)} ({signedWeight(line.net_difference)} جم)</div>)}</div></details> : null}</td><td className="px-4 py-3 text-[10px] gold-muted">{dateTime(row.created_at)}</td><td className="px-4 py-3"><span className={"rounded-full border px-2 py-1 text-[10px] " + statusClass(row.status)}>{STATUS_LABELS[row.status] || row.status}</span></td><td className="px-4 py-3">{row.status === "draft" ? <div className="flex gap-1"><button type="button" className="gold-primary-button !min-h-8 !px-2 !py-1 text-[10px]" disabled={approveAdjustment.isPending} onClick={() => approveAdjustment.mutate(row.id)}><ShieldCheck size={13}/> اعتماد</button><button type="button" className="gold-secondary-button !min-h-8 !px-2 !py-1 text-[10px]" disabled={cancelAdjustment.isPending} onClick={() => cancelAdjustment.mutate(row.id)}><XCircle size={13}/> إلغاء</button></div> : <span className="text-[10px] gold-muted">{row.approved_at ? dateTime(row.approved_at) : "—"}</span>}</td></tr>)}</tbody></table></div>}
      </div>
    </section>}

    <div className="flex flex-wrap items-center gap-2 text-[10px] gold-muted"><ShieldCheck size={13} className="gold-accent"/><span>التحويل والتسوية يتمان داخل معاملات قاعدة البيانات؛ لا يُسمح بتعديل دفتر الحركة أو حذف الحركات من واجهة المستخدم.</span><RefreshCw size={12} className="mr-2"/><span>التحديث حسب الفرع النشط.</span></div>
  </div>;
}
