import { FormEvent, useEffect, useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  BookOpen, CheckCircle2, ClipboardList, Coins, Gem, Loader2,
  Plus, ShieldCheck, Users, XCircle
} from "lucide-react";
import { toast } from "sonner";
import { supabase } from "@/integrations/supabase/client";
import { useBranch } from "@/contexts/BranchContext";

type AnyRow = Record<string, any>;
type PartnerType = "supplier" | "workshop" | "both";
type EntrySide = "debit" | "credit";
type WeightLine = { karatId: string; side: EntrySide; grossWeight: string; stoneWeight: string; notes: string };
type MoneyLine = { currencyCode: string; side: EntrySide; amount: string; notes: string };

const PARTNER_TYPES: Record<string,string> = { supplier: "مورد", workshop: "ورشة", both: "مورد وورشة" };
const ADJUSTMENT_TYPES: Record<string,string> = { opening_balance: "رصيد افتتاحي", adjustment: "تسوية يدوية" };
const STATUS_LABELS: Record<string,string> = { draft: "مسودة", confirmed: "معتمد", cancelled: "ملغى" };
const MOVEMENT_LABELS: Record<string,string> = {
  opening_balance: "رصيد افتتاحي", adjustment: "تسوية", gold_delivered: "ذهب مسلّم للطرف",
  gold_received: "ذهب مستلم من الطرف", workshop_delivery: "إرسال للورشة",
  workshop_return: "استلام من الورشة", supplier_delivery: "توريد من المورد",
  supplier_return: "إرجاع للمورد", melting_delivery: "إرسال للصهر",
  melting_return: "استلام من الصهر", purchase_on_account: "شراء آجل",
  sale_on_account: "بيع آجل", workshop_charge: "أجرة ورشة",
  payment: "سداد للطرف", receipt: "تحصيل من الطرف", settlement: "تسوية", other: "أخرى",
};
const SIDE_LABELS: Record<string,string> = { debit: "لنا لديه", credit: "له لدينا" };

function money(value: unknown) {
  return Number(value ?? 0).toLocaleString("en-US",{minimumFractionDigits:2,maximumFractionDigits:2});
}
function grams(value: unknown) {
  return Number(value ?? 0).toLocaleString("en-US",{minimumFractionDigits:3,maximumFractionDigits:3});
}
function dateLabel(value: string) {
  return new Date(value).toLocaleDateString("ar-YE");
}
function emptyWeightLine(): WeightLine {
  return { karatId: "", side: "debit", grossWeight: "", stoneWeight: "0", notes: "" };
}
function emptyMoneyLine(): MoneyLine {
  return { currencyCode: "YER", side: "debit", amount: "", notes: "" };
}
function sideClass(side: string) {
  return side === "debit"
    ? "border-sky-500/40 text-sky-700 dark:text-sky-300"
    : "border-amber-500/40 text-amber-700 dark:text-amber-300";
}
function statusClass(status: string) {
  if (status === "confirmed") return "border-emerald-500/40 text-emerald-700 dark:text-emerald-300";
  if (status === "cancelled") return "border-red-500/40 text-red-600 dark:text-red-300";
  return "border-amber-500/40 text-amber-700 dark:text-amber-300";
}

export default function GoldPartners() {
  const qc = useQueryClient();
  const { activeBranch, isLoading: branchLoading } = useBranch();
  const [selectedPartnerId, setSelectedPartnerId] = useState("");
  const [showPartnerForm, setShowPartnerForm] = useState(false);
  const [partnerCode, setPartnerCode] = useState("");
  const [partnerName, setPartnerName] = useState("");
  const [partnerType, setPartnerType] = useState<PartnerType>("supplier");
  const [contactPerson, setContactPerson] = useState("");
  const [phone, setPhone] = useState("");
  const [email, setEmail] = useState("");
  const [address, setAddress] = useState("");
  const [taxNumber, setTaxNumber] = useState("");
  const [partnerNotes, setPartnerNotes] = useState("");
  const [showAdjustmentForm, setShowAdjustmentForm] = useState(false);
  const [adjustmentType, setAdjustmentType] = useState("opening_balance");
  const [effectiveDate, setEffectiveDate] = useState(new Date().toISOString().slice(0,10));
  const [reason, setReason] = useState("");
  const [adjustmentNotes, setAdjustmentNotes] = useState("");
  const [weightLines, setWeightLines] = useState<WeightLine[]>([]);
  const [moneyLines, setMoneyLines] = useState<MoneyLine[]>([]);
  const [formError, setFormError] = useState("");

  const partnersQuery = useQuery({
    queryKey: ["gold-partners",activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const {data,error} = await (supabase as any).from("gold_partners")
        .select("id,branch_id,partner_code,partner_type,name,contact_person,phone,email,address,tax_number,is_active,notes,created_at")
        .eq("branch_id",activeBranch!.id).order("name");
      if(error) throw error;
      return data || [];
    },
  });
  const karatsQuery = useQuery({
    queryKey: ["gold-partner-karats"],
    queryFn: async () => {
      const {data,error} = await (supabase as any).from("gold_karats")
        .select("id,name,karat_value").eq("is_active",true).order("sort_order");
      if(error) throw error;
      return data || [];
    },
  });
  const selectedPartner = useMemo(
    () => ((partnersQuery.data || []) as AnyRow[]).find(row=>row.id===selectedPartnerId) || null,
    [partnersQuery.data,selectedPartnerId]
  );
  useEffect(() => {
    const rows = (partnersQuery.data || []) as AnyRow[];
    if (!selectedPartnerId && rows.length) setSelectedPartnerId(rows[0].id);
    else if (selectedPartnerId && !rows.some(row=>row.id===selectedPartnerId)) setSelectedPartnerId(rows[0]?.id || "");
  },[partnersQuery.data,selectedPartnerId]);

  const weightBalancesQuery = useQuery({
    queryKey: ["gold-partner-weight-balances",activeBranch?.id,selectedPartnerId],
    enabled: !!activeBranch?.id && !!selectedPartnerId,
    queryFn: async () => {
      const {data,error} = await (supabase as any).from("gold_partner_weight_balances")
        .select("*").eq("branch_id",activeBranch!.id).eq("partner_id",selectedPartnerId);
      if(error) throw error;
      return data || [];
    },
  });
  const moneyBalancesQuery = useQuery({
    queryKey: ["gold-partner-money-balances",activeBranch?.id,selectedPartnerId],
    enabled: !!activeBranch?.id && !!selectedPartnerId,
    queryFn: async () => {
      const {data,error} = await (supabase as any).from("gold_partner_money_balances")
        .select("*").eq("branch_id",activeBranch!.id).eq("partner_id",selectedPartnerId);
      if(error) throw error;
      return data || [];
    },
  });
  const weightMovementsQuery = useQuery({
    queryKey: ["gold-partner-weight-movements",activeBranch?.id,selectedPartnerId],
    enabled: !!activeBranch?.id && !!selectedPartnerId,
    queryFn: async () => {
      const {data,error} = await (supabase as any).from("gold_partner_weight_movements")
        .select("id,effective_date,entry_side,movement_type,gross_weight,stone_weight,net_gold_weight,notes,created_at,karat:gold_karats(name,karat_value)")
        .eq("branch_id",activeBranch!.id).eq("partner_id",selectedPartnerId)
        .order("effective_date",{ascending:false}).order("created_at",{ascending:false}).limit(100);
      if(error) throw error;
      return data || [];
    },
  });
  const moneyMovementsQuery = useQuery({
    queryKey: ["gold-partner-money-movements",activeBranch?.id,selectedPartnerId],
    enabled: !!activeBranch?.id && !!selectedPartnerId,
    queryFn: async () => {
      const {data,error} = await (supabase as any).from("gold_partner_money_movements")
        .select("id,effective_date,currency_code,entry_side,movement_type,amount,notes,created_at")
        .eq("branch_id",activeBranch!.id).eq("partner_id",selectedPartnerId)
        .order("effective_date",{ascending:false}).order("created_at",{ascending:false}).limit(100);
      if(error) throw error;
      return data || [];
    },
  });
  const adjustmentsQuery = useQuery({
    queryKey: ["gold-partner-adjustments",activeBranch?.id,selectedPartnerId],
    enabled: !!activeBranch?.id && !!selectedPartnerId,
    queryFn: async () => {
      const {data,error} = await (supabase as any).from("gold_partner_ledger_adjustments")
        .select("id,adjustment_number,adjustment_type,effective_date,reason,status,created_at,confirmed_at,weight_lines:gold_partner_weight_adjustment_lines(id,karat_id,entry_side,gross_weight,stone_weight,net_gold_weight),money_lines:gold_partner_money_adjustment_lines(id,currency_code,entry_side,amount)")
        .eq("branch_id",activeBranch!.id).eq("partner_id",selectedPartnerId)
        .order("effective_date",{ascending:false}).limit(40);
      if(error) throw error;
      return data || [];
    },
  });

  const refreshPartnerData = async () => {
    await Promise.all([
      qc.invalidateQueries({queryKey:["gold-partners"]}),
      qc.invalidateQueries({queryKey:["gold-partner-weight-balances"]}),
      qc.invalidateQueries({queryKey:["gold-partner-money-balances"]}),
      qc.invalidateQueries({queryKey:["gold-partner-weight-movements"]}),
      qc.invalidateQueries({queryKey:["gold-partner-money-movements"]}),
      qc.invalidateQueries({queryKey:["gold-partner-adjustments"]}),
    ]);
  };

  const createPartner = useMutation({
    mutationFn: async () => {
      if(!activeBranch?.id) throw new Error("اختر الفرع أولاً.");
      if(!partnerCode.trim()||!partnerName.trim()) throw new Error("رمز الطرف واسمه مطلوبان.");
      const {data,error} = await (supabase as any).from("gold_partners").insert({
        branch_id:activeBranch.id,partner_code:partnerCode.trim().toUpperCase(),
        partner_type:partnerType,name:partnerName.trim(),
        contact_person:contactPerson.trim()||null,phone:phone.trim()||null,
        email:email.trim()||null,address:address.trim()||null,
        tax_number:taxNumber.trim()||null,notes:partnerNotes.trim()||null,
      }).select("id").single();
      if(error) throw error;
      return data.id as string;
    },
    onSuccess: async (id:string) => {
      await refreshPartnerData();
      setSelectedPartnerId(id);setShowPartnerForm(false);
      setPartnerCode("");setPartnerName("");setPartnerType("supplier");
      setContactPerson("");setPhone("");setEmail("");setAddress("");setTaxNumber("");setPartnerNotes("");
      toast.success("تمت إضافة الطرف إلى دليل الموردين والورش.");
    },
    onError:(error:Error)=>toast.error(error.message),
  });
  const togglePartner = useMutation({
    mutationFn: async (row:AnyRow) => {
      const {error} = await (supabase as any).from("gold_partners")
        .update({is_active:!row.is_active}).eq("id",row.id).eq("branch_id",activeBranch!.id);
      if(error) throw error;
    },
    onSuccess:async()=>{await refreshPartnerData();toast.success("تم تحديث حالة الطرف.");},
    onError:(error:Error)=>toast.error(error.message),
  });

  const createAdjustment = useMutation({
    mutationFn: async () => {
      if(!activeBranch?.id||!selectedPartnerId) throw new Error("اختر الطرف والفرع أولاً.");
      if(!reason.trim()) throw new Error("سبب الحركة مطلوب.");
      if(weightLines.some(line=>!line.karatId||!line.grossWeight||Number(line.grossWeight)<=0)) {
        throw new Error("أكمل العيار والوزن في جميع بنود ميزان الذهب أو احذف البند الفارغ.");
      }
      if(moneyLines.some(line=>! /^[A-Z]{3}$/.test(line.currencyCode.toUpperCase()) || !line.amount || Number(line.amount)<=0)) {
        throw new Error("أكمل العملة والمبلغ في جميع بنود الحساب المالي أو احذف البند الفارغ.");
      }
      const weight = weightLines.map(line=>({
        karat_id:line.karatId,entry_side:line.side,gross_weight:line.grossWeight,
        stone_weight:line.stoneWeight||"0",notes:line.notes.trim()||null,
      }));
      const moneyRows = moneyLines.map(line=>({
        currency_code:line.currencyCode.toUpperCase(),entry_side:line.side,
        amount:line.amount,notes:line.notes.trim()||null,
      }));
      if(!weight.length&&!moneyRows.length) throw new Error("أضف بنداً وزنيّاً أو مالياً واحداً على الأقل.");
      const {data,error} = await (supabase as any).rpc("gold_create_partner_ledger_adjustment",{
        _branch_id:activeBranch.id,_partner_id:selectedPartnerId,
        _adjustment_type:adjustmentType,_effective_date:effectiveDate,
        _reason:reason.trim(),_weight_lines:weight,_money_lines:moneyRows,
        _notes:adjustmentNotes.trim()||null,
      });
      if(error) throw error;
      return data;
    },
    onSuccess:async()=>{
      await refreshPartnerData();
      setShowAdjustmentForm(false);setReason("");setAdjustmentNotes("");
      setWeightLines([]);setMoneyLines([]);
      toast.success("تم حفظ مسودة كشف الرصيد. يجب اعتمادها قبل تحديث الأرصدة.");
    },
    onError:(error:Error)=>{setFormError(error.message);toast.error(error.message);},
  });
  const confirmAdjustment = useMutation({
    mutationFn:async(id:string)=>{
      const {data,error}=await (supabase as any).rpc("gold_confirm_partner_ledger_adjustment",{_adjustment_id:id});
      if(error)throw error;return data;
    },
    onSuccess:async()=>{await refreshPartnerData();toast.success("تم اعتماد الحركة وتحديث ميزان الذهب والحساب المالي.");},
    onError:(error:Error)=>toast.error(error.message),
  });
  const cancelAdjustment = useMutation({
    mutationFn:async(id:string)=>{
      const {data,error}=await (supabase as any).rpc("gold_cancel_partner_ledger_adjustment",{_adjustment_id:id});
      if(error)throw error;return data;
    },
    onSuccess:async()=>{await refreshPartnerData();toast.success("تم إلغاء المسودة.");},
    onError:(error:Error)=>toast.error(error.message),
  });

  const karatMap = useMemo(()=>new Map<string,AnyRow>(
    ((karatsQuery.data||[]) as AnyRow[]).map(row=>[row.id,row] as [string,AnyRow])
  ),[karatsQuery.data]);
  const submitPartner = (event:FormEvent<HTMLFormElement>)=>{event.preventDefault();createPartner.mutate();};
  const submitAdjustment = (event:FormEvent<HTMLFormElement>)=>{event.preventDefault();setFormError("");createAdjustment.mutate();};

  if(branchLoading)return <div className="gold-panel p-10 text-center gold-muted">جارٍ تحميل الفروع...</div>;
  if(!activeBranch)return <div className="gold-panel p-8 text-center"><Gem size={26} className="mx-auto gold-accent"/><h2 className="mt-3 font-bold">اختر الفرع أولاً</h2><p className="mt-2 text-sm gold-muted">حدد الفرع من الشريط العلوي لإدارة الموردين والورش.</p></div>;

  return <div className="space-y-5">
    <div className="flex flex-wrap items-start justify-between gap-3"><div><div className="mb-2 inline-flex items-center gap-2 text-xs gold-accent"><Users size={15}/> دليل الأطراف</div><h1 className="text-2xl font-extrabold">الموردون والورش</h1><p className="mt-1 text-sm gold-muted">لكل طرف ميزانان مستقلان: ميزان ذهب بالجرام حسب العيار، وحساب مالي حسب العملة.</p></div><div className="rounded-xl border px-3 py-2 text-xs gold-muted" style={{borderColor:"var(--gold-border)"}}>الفرع: <strong className="gold-accent">{activeBranch.name}</strong></div></div>

    <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
      <div className="gold-panel p-4"><div className="text-xs gold-muted">عدد الأطراف</div><div className="mt-2 text-2xl font-extrabold">{partnersQuery.isLoading?"...":(partnersQuery.data||[]).length}</div></div>
      <div className="gold-panel p-4"><div className="text-xs gold-muted">أرصدة وزنية حسب العيار</div><div className="mt-2 text-2xl font-extrabold gold-accent">{weightBalancesQuery.isLoading?"...":(weightBalancesQuery.data||[]).length}</div><div className="mt-1 text-[10px] gold-muted">لا يتم جمع أوزان العيارات المختلفة معاً</div></div>
      <div className="gold-panel p-4"><div className="text-xs gold-muted">أرصدة مالية حسب العملة</div><div className="mt-2 text-2xl font-extrabold">{moneyBalancesQuery.isLoading?"...":(moneyBalancesQuery.data||[]).length}</div><div className="mt-1 text-[10px] gold-muted">كل عملة تظهر مستقلة دون خلط أسعار الصرف</div></div>
    </div>

    <div className="grid grid-cols-1 gap-4 xl:grid-cols-[320px_minmax(0,1fr)]">
      <aside className="gold-panel overflow-hidden">
        <div className="flex items-center justify-between border-b p-4" style={{borderColor:"var(--gold-border)"}}><div><h2 className="font-bold">دليل الموردين والورش</h2><p className="mt-1 text-[10px] gold-muted">خاص بالفرع المحدد</p></div><button type="button" className="gold-icon-button" title="إضافة طرف" onClick={()=>setShowPartnerForm(v=>!v)}><Plus size={17}/></button></div>
        {partnersQuery.isLoading?<div className="p-6 text-center text-xs gold-muted">جارٍ تحميل الأطراف...</div>:partnersQuery.isError?<div className="p-4 text-xs text-red-600">{(partnersQuery.error as Error).message}</div>:(partnersQuery.data||[]).length===0?<div className="p-6 text-center text-xs gold-muted">لم تتم إضافة موردين أو ورش بعد.</div>:<div className="max-h-[620px] overflow-y-auto p-2">{(partnersQuery.data||[]).map((row:AnyRow)=><button type="button" key={row.id} onClick={()=>{setSelectedPartnerId(row.id);setShowAdjustmentForm(false);}} className={"mb-1 w-full rounded-xl border p-3 text-right transition "+(selectedPartnerId===row.id?"border-[var(--gold-accent)]":"border-transparent hover:border-[var(--gold-border)]")} style={{background:selectedPartnerId===row.id?"var(--gold-surface-muted)":"transparent",opacity:row.is_active?1:0.58}}><div className="flex items-center justify-between gap-2"><strong className="text-sm">{row.name}</strong><span className="text-[10px] gold-muted">{row.partner_code}</span></div><div className="mt-1 flex items-center justify-between text-[10px] gold-muted"><span>{PARTNER_TYPES[row.partner_type]}</span><span>{row.is_active?"نشط":"موقوف"}</span></div></button>)}</div>}
      </aside>

      <div className="min-w-0 space-y-4">
        {showPartnerForm&&<section className="gold-panel p-5"><div className="mb-4"><h3 className="font-bold">إضافة مورد أو ورشة</h3><p className="mt-1 text-xs gold-muted">يمكن تسجيل الطرف كمورد أو ورشة أو الاثنين معاً.</p></div><form onSubmit={submitPartner} className="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-3">
          <label className="gold-field">رمز الطرف *<input className="gold-form-input" value={partnerCode} onChange={e=>setPartnerCode(e.target.value)} maxLength={40} required placeholder="SUP-001"/></label>
          <label className="gold-field">اسم الطرف *<input className="gold-form-input" value={partnerName} onChange={e=>setPartnerName(e.target.value)} maxLength={180} required/></label>
          <label className="gold-field">نوع الطرف<select className="gold-form-input" value={partnerType} onChange={e=>setPartnerType(e.target.value as PartnerType)}><option value="supplier">مورد</option><option value="workshop">ورشة</option><option value="both">مورد وورشة</option></select></label>
          <label className="gold-field">مسؤول التواصل<input className="gold-form-input" value={contactPerson} onChange={e=>setContactPerson(e.target.value)} maxLength={150}/></label>
          <label className="gold-field">الهاتف<input className="gold-form-input" value={phone} onChange={e=>setPhone(e.target.value)} maxLength={40}/></label>
          <label className="gold-field">البريد الإلكتروني<input className="gold-form-input" type="email" value={email} onChange={e=>setEmail(e.target.value)} maxLength={180}/></label>
          <label className="gold-field">الرقم الضريبي<input className="gold-form-input" value={taxNumber} onChange={e=>setTaxNumber(e.target.value)} maxLength={80}/></label>
          <label className="gold-field sm:col-span-2">العنوان<input className="gold-form-input" value={address} onChange={e=>setAddress(e.target.value)} maxLength={300}/></label>
          <label className="gold-field sm:col-span-2 xl:col-span-3">ملاحظات<input className="gold-form-input" value={partnerNotes} onChange={e=>setPartnerNotes(e.target.value)}/></label>
          <div className="flex justify-end gap-2 sm:col-span-2 xl:col-span-3"><button type="button" className="gold-secondary-button" onClick={()=>setShowPartnerForm(false)}>إلغاء</button><button type="submit" className="gold-primary-button" disabled={createPartner.isPending}>{createPartner.isPending?<Loader2 size={14} className="animate-spin"/>:<Plus size={14}/>} حفظ الطرف</button></div>
        </form></section>}

        {selectedPartner?<>
          <section className="gold-panel p-4"><div className="flex flex-wrap items-start justify-between gap-3"><div><div className="flex flex-wrap items-center gap-2"><h2 className="text-lg font-extrabold">{selectedPartner.name}</h2><span className="rounded-full border px-2 py-1 text-[10px] gold-muted" style={{borderColor:"var(--gold-border)"}}>{PARTNER_TYPES[selectedPartner.partner_type]}</span>{!selectedPartner.is_active?<span className="text-[10px] text-red-600">موقوف</span>:null}</div><p className="mt-1 text-xs gold-muted">{selectedPartner.partner_code}{selectedPartner.contact_person?" · "+selectedPartner.contact_person:""}{selectedPartner.phone?" · "+selectedPartner.phone:""}</p><p className="mt-1 text-[10px] gold-muted">{selectedPartner.address||"لا يوجد عنوان مسجل"}</p></div><div className="flex flex-wrap gap-2"><button type="button" className="gold-secondary-button" disabled={togglePartner.isPending} onClick={()=>togglePartner.mutate(selectedPartner)}>{selectedPartner.is_active?"إيقاف الطرف":"إعادة تفعيل الطرف"}</button><button type="button" className="gold-primary-button" disabled={!selectedPartner.is_active} onClick={()=>{setShowAdjustmentForm(v=>!v);setFormError("");}}><Plus size={14}/> رصيد افتتاحي / تسوية</button></div></div></section>

          <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
            <section className="gold-panel overflow-hidden"><div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><div className="flex items-center gap-2"><Gem size={16} className="gold-accent"/><h3 className="font-bold">ميزان الذهب</h3></div><p className="mt-1 text-[10px] gold-muted">الرصيد موجب: الذهب لدى الطرف. الرصيد سالب: الذهب مستحق للطرف.</p></div>{weightBalancesQuery.isLoading?<div className="p-5 text-xs gold-muted">جارٍ تحميل الميزان...</div>:(weightBalancesQuery.data||[]).length===0?<div className="p-5 text-xs gold-muted">لا توجد حركات وزنية معتمدة.</div>:<div className="overflow-x-auto"><table className="w-full min-w-[420px] text-xs"><thead><tr className="text-right gold-muted" style={{background:"var(--gold-surface-muted)"}}><th className="p-3">العيار</th><th className="p-3">مدين (جم)</th><th className="p-3">دائن (جم)</th><th className="p-3">الرصيد (جم)</th></tr></thead><tbody>{(weightBalancesQuery.data||[]).map((row:AnyRow)=><tr key={row.karat_id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="p-3 font-semibold">{karatMap.get(row.karat_id)?.name||row.karat_id}</td><td className="p-3 tabular-nums">{grams(row.debit_net_weight)}</td><td className="p-3 tabular-nums">{grams(row.credit_net_weight)}</td><td className="p-3 font-bold tabular-nums gold-accent">{grams(row.balance_grams)}</td></tr>)}</tbody></table></div>}</section>
            <section className="gold-panel overflow-hidden"><div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><div className="flex items-center gap-2"><Coins size={16} className="gold-accent"/><h3 className="font-bold">الحساب المالي</h3></div><p className="mt-1 text-[10px] gold-muted">الرصيد موجب: مبلغ لنا لدى الطرف. الرصيد سالب: مبلغ مستحق للطرف.</p></div>{moneyBalancesQuery.isLoading?<div className="p-5 text-xs gold-muted">جارٍ تحميل الحساب...</div>:(moneyBalancesQuery.data||[]).length===0?<div className="p-5 text-xs gold-muted">لا توجد حركات مالية معتمدة.</div>:<div className="overflow-x-auto"><table className="w-full min-w-[380px] text-xs"><thead><tr className="text-right gold-muted" style={{background:"var(--gold-surface-muted)"}}><th className="p-3">العملة</th><th className="p-3">مدين</th><th className="p-3">دائن</th><th className="p-3">الرصيد</th></tr></thead><tbody>{(moneyBalancesQuery.data||[]).map((row:AnyRow)=><tr key={row.currency_code} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="p-3 font-semibold">{row.currency_code}</td><td className="p-3 tabular-nums">{money(row.debit_amount)}</td><td className="p-3 tabular-nums">{money(row.credit_amount)}</td><td className="p-3 font-bold tabular-nums gold-accent">{money(row.balance_amount)}</td></tr>)}</tbody></table></div>}</section>
          </div>

          {showAdjustmentForm&&<section className="gold-panel p-5"><div className="mb-4"><h3 className="font-bold">إدخال رصيد أو تسوية للطرف</h3><p className="mt-1 text-xs gold-muted">يُحفظ المستند كمسودة، ثم يعتمده مستخدم مخوّل آخر. الرصيد الافتتاحي يُسجل مرة واحدة لكل طرف.</p></div><form onSubmit={submitAdjustment} className="space-y-4">
            <div className="grid grid-cols-1 gap-3 sm:grid-cols-3"><label className="gold-field">نوع المستند<select className="gold-form-input" value={adjustmentType} onChange={e=>setAdjustmentType(e.target.value)}><option value="opening_balance">رصيد افتتاحي</option><option value="adjustment">تسوية يدوية</option></select></label><label className="gold-field">التاريخ<input className="gold-form-input" type="date" value={effectiveDate} onChange={e=>setEffectiveDate(e.target.value)} required/></label><label className="gold-field">سبب الحركة *<input className="gold-form-input" value={reason} onChange={e=>setReason(e.target.value)} minLength={3} maxLength={500} required/></label></div>

            <div className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)"}}><div className="mb-3 flex items-center justify-between"><div><h4 className="font-bold text-sm">بنود ميزان الذهب</h4><p className="mt-1 text-[10px] gold-muted">المدين: ذهب لنا لدى الطرف · الدائن: ذهب للطرف لدينا</p></div><button type="button" className="gold-secondary-button" onClick={()=>setWeightLines(current=>[...current,emptyWeightLine()])}><Plus size={13}/> بند وزني</button></div>{weightLines.length===0?<div className="text-xs gold-muted">لا توجد بنود وزنية في هذا المستند.</div>:<div className="space-y-2">{weightLines.map((line,index)=><div key={index} className="grid grid-cols-1 gap-2 rounded-lg border p-3 sm:grid-cols-2 xl:grid-cols-5" style={{borderColor:"var(--gold-border)"}}><label className="gold-field">العيار<select className="gold-form-input" value={line.karatId} onChange={e=>setWeightLines(current=>current.map((x,i)=>i===index?{...x,karatId:e.target.value}:x))}><option value="">اختر العيار</option>{(karatsQuery.data||[]).map((k:AnyRow)=><option key={k.id} value={k.id}>{k.name}</option>)}</select></label><label className="gold-field">الاتجاه<select className="gold-form-input" value={line.side} onChange={e=>setWeightLines(current=>current.map((x,i)=>i===index?{...x,side:e.target.value as EntrySide}:x))}><option value="debit">مدين — لنا لديه</option><option value="credit">دائن — له لدينا</option></select></label><label className="gold-field">الوزن الإجمالي<input className="gold-form-input" type="number" min="0.001" step="0.001" value={line.grossWeight} onChange={e=>setWeightLines(current=>current.map((x,i)=>i===index?{...x,grossWeight:e.target.value}:x))}/></label><label className="gold-field">وزن الأحجار<input className="gold-form-input" type="number" min="0" step="0.001" value={line.stoneWeight} onChange={e=>setWeightLines(current=>current.map((x,i)=>i===index?{...x,stoneWeight:e.target.value}:x))}/></label><div className="flex items-end justify-end"><button type="button" className="gold-secondary-button" onClick={()=>setWeightLines(current=>current.filter((_,i)=>i!==index))}>حذف البند</button></div></div>)}</div>}</div>

            <div className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)"}}><div className="mb-3 flex items-center justify-between"><div><h4 className="font-bold text-sm">بنود الحساب المالي</h4><p className="mt-1 text-[10px] gold-muted">المدين: مبلغ لنا لدى الطرف · الدائن: مبلغ للطرف لدينا</p></div><button type="button" className="gold-secondary-button" onClick={()=>setMoneyLines(current=>[...current,emptyMoneyLine()])}><Plus size={13}/> بند مالي</button></div>{moneyLines.length===0?<div className="text-xs gold-muted">لا توجد بنود مالية في هذا المستند.</div>:<div className="space-y-2">{moneyLines.map((line,index)=><div key={index} className="grid grid-cols-1 gap-2 rounded-lg border p-3 sm:grid-cols-2 xl:grid-cols-4" style={{borderColor:"var(--gold-border)"}}><label className="gold-field">العملة<input className="gold-form-input" value={line.currencyCode} onChange={e=>setMoneyLines(current=>current.map((x,i)=>i===index?{...x,currencyCode:e.target.value.toUpperCase().slice(0,3)}:x))} maxLength={3} minLength={3}/></label><label className="gold-field">الاتجاه<select className="gold-form-input" value={line.side} onChange={e=>setMoneyLines(current=>current.map((x,i)=>i===index?{...x,side:e.target.value as EntrySide}:x))}><option value="debit">مدين — لنا لديه</option><option value="credit">دائن — له لدينا</option></select></label><label className="gold-field">المبلغ<input className="gold-form-input" type="number" min="0.01" step="0.01" value={line.amount} onChange={e=>setMoneyLines(current=>current.map((x,i)=>i===index?{...x,amount:e.target.value}:x))}/></label><div className="flex items-end justify-end"><button type="button" className="gold-secondary-button" onClick={()=>setMoneyLines(current=>current.filter((_,i)=>i!==index))}>حذف البند</button></div></div>)}</div>}</div>
            <label className="gold-field">ملاحظات<input className="gold-form-input" value={adjustmentNotes} onChange={e=>setAdjustmentNotes(e.target.value)} maxLength={500}/></label>
            {formError?<div className="rounded-lg border border-red-300 bg-red-50 p-3 text-xs text-red-700">{formError}</div>:null}
            <div className="flex justify-end gap-2 border-t pt-4" style={{borderColor:"var(--gold-border)"}}><button type="button" className="gold-secondary-button" onClick={()=>setShowAdjustmentForm(false)}>إغلاق</button><button type="submit" className="gold-primary-button" disabled={createAdjustment.isPending}>{createAdjustment.isPending?<Loader2 size={14} className="animate-spin"/>:<Plus size={14}/>} حفظ المسودة</button></div>
          </form></section>}

          <section className="gold-panel overflow-hidden"><div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><div className="flex items-center gap-2"><ClipboardList size={16} className="gold-accent"/><h3 className="font-bold">مسودات وأرصدة افتتاحية</h3></div><p className="mt-1 text-[10px] gold-muted">اعتماد المستند ينشئ حركات غير قابلة للتعديل في الميزانين.</p></div>{adjustmentsQuery.isLoading?<div className="p-5 text-xs gold-muted">جارٍ تحميل المستندات...</div>:(adjustmentsQuery.data||[]).length===0?<div className="p-6 text-xs gold-muted">لا توجد مستندات لهذا الطرف.</div>:<div className="overflow-x-auto"><table className="w-full min-w-[900px] text-xs"><thead><tr className="text-right gold-muted" style={{background:"var(--gold-surface-muted)"}}>{["رقم المستند","النوع","التاريخ","السبب","الوزني","المالي","الحالة","الإجراء"].map(x=><th key={x} className="p-3">{x}</th>)}</tr></thead><tbody>{(adjustmentsQuery.data||[]).map((row:AnyRow)=><tr key={row.id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="p-3 font-semibold">{row.adjustment_number}</td><td className="p-3">{ADJUSTMENT_TYPES[row.adjustment_type]}</td><td className="p-3">{dateLabel(row.effective_date)}</td><td className="p-3">{row.reason}</td><td className="p-3">{row.weight_lines?.length||0} بنود</td><td className="p-3">{row.money_lines?.length||0} بنود</td><td className="p-3"><span className={"rounded-full border px-2 py-1 text-[10px] "+statusClass(row.status)}>{STATUS_LABELS[row.status]}</span></td><td className="p-3">{row.status==="draft"?<div className="flex gap-1"><button type="button" className="gold-primary-button !min-h-8 !px-2 !py-1 text-[10px]" disabled={confirmAdjustment.isPending} onClick={()=>confirmAdjustment.mutate(row.id)}><CheckCircle2 size={13}/> اعتماد</button><button type="button" className="gold-secondary-button !min-h-8 !px-2 !py-1 text-[10px]" disabled={cancelAdjustment.isPending} onClick={()=>cancelAdjustment.mutate(row.id)}><XCircle size={13}/> إلغاء</button></div>:<span className="gold-muted">{row.confirmed_at?dateLabel(row.confirmed_at):"—"}</span>}</td></tr>)}</tbody></table></div>}</section>

          <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
            <section className="gold-panel overflow-hidden"><div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><h3 className="font-bold">كشف حركة الذهب</h3></div>{weightMovementsQuery.isLoading?<div className="p-4 text-xs gold-muted">جارٍ التحميل...</div>:(weightMovementsQuery.data||[]).length===0?<div className="p-4 text-xs gold-muted">لا توجد حركات.</div>:<div className="max-h-[420px] overflow-auto"><table className="w-full min-w-[450px] text-[11px]"><thead><tr className="text-right gold-muted" style={{background:"var(--gold-surface-muted)"}}><th className="p-2">التاريخ</th><th className="p-2">العيار</th><th className="p-2">البيان</th><th className="p-2">الاتجاه</th><th className="p-2">الصافي جم</th></tr></thead><tbody>{(weightMovementsQuery.data||[]).map((row:AnyRow)=><tr key={row.id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="p-2">{dateLabel(row.effective_date)}</td><td className="p-2">{row.karat?.name||"—"}</td><td className="p-2">{MOVEMENT_LABELS[row.movement_type]||row.movement_type}</td><td className="p-2"><span className={"rounded-full border px-2 py-1 "+sideClass(row.entry_side)}>{SIDE_LABELS[row.entry_side]}</span></td><td className="p-2 font-semibold tabular-nums">{grams(row.net_gold_weight)}</td></tr>)}</tbody></table></div>}</section>
            <section className="gold-panel overflow-hidden"><div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><h3 className="font-bold">كشف الحركة المالية</h3></div>{moneyMovementsQuery.isLoading?<div className="p-4 text-xs gold-muted">جارٍ التحميل...</div>:(moneyMovementsQuery.data||[]).length===0?<div className="p-4 text-xs gold-muted">لا توجد حركات.</div>:<div className="max-h-[420px] overflow-auto"><table className="w-full min-w-[420px] text-[11px]"><thead><tr className="text-right gold-muted" style={{background:"var(--gold-surface-muted)"}}><th className="p-2">التاريخ</th><th className="p-2">البيان</th><th className="p-2">الاتجاه</th><th className="p-2">المبلغ</th></tr></thead><tbody>{(moneyMovementsQuery.data||[]).map((row:AnyRow)=><tr key={row.id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="p-2">{dateLabel(row.effective_date)}</td><td className="p-2">{MOVEMENT_LABELS[row.movement_type]||row.movement_type}</td><td className="p-2"><span className={"rounded-full border px-2 py-1 "+sideClass(row.entry_side)}>{SIDE_LABELS[row.entry_side]}</span></td><td className="p-2 font-semibold tabular-nums">{money(row.amount)} {row.currency_code}</td></tr>)}</tbody></table></div>}</section>
          </div>
        </>:<div className="gold-panel p-10 text-center"><BookOpen size={28} className="mx-auto gold-accent"/><h3 className="mt-3 font-bold">اختر مورداً أو ورشة</h3><p className="mt-1 text-xs gold-muted">أضف طرفاً جديداً لعرض ميزان الذهب والحساب المالي الخاص به.</p></div>}
      </div>
    </div>

    <div className="flex flex-wrap items-center gap-2 text-[10px] gold-muted"><ShieldCheck size={13} className="gold-accent"/><span>حركات الميزانين غير قابلة للحذف أو التعديل. الرصيد الافتتاحي والتسويات تحتاج اعتماداً مستقلاً، ولا يتم جمع أوزان العيارات أو أرصدة العملات المختلفة.</span><span className="mr-2">·</span><span>حركات الورش والمشتريات الآجلة ستتصل بهذين الميزانين في المرحلة التشغيلية التالية.</span></div>
  </div>;
}
