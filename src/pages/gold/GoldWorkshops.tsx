import { FormEvent, useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  CheckCircle2, Gem, Loader2, PackageCheck, Plus,
  ShieldCheck, Wrench, XCircle
} from "lucide-react";
import { toast } from "sonner";
import { supabase } from "@/integrations/supabase/client";
import { useBranch } from "@/contexts/BranchContext";

type AnyRow = Record<string,any>;
type ReturnDraft = { selected:boolean; grossWeight:string; stoneWeight:string; acceptedLoss:string };

const ORDER_TYPES:Record<string,string>={polishing:"تلميع",repair:"إصلاح",manufacturing:"تصنيع",other:"أخرى"};
const ORDER_STATUS:Record<string,string>={draft:"مسودة",sent:"لدى الورشة",partially_returned:"استلام جزئي",completed:"مكتمل",cancelled:"ملغى"};
const LINE_STATUS:Record<string,string>={draft:"مسودة",sent:"لدى الورشة",returned:"مستلم",cancelled:"ملغى"};

function money(value:unknown){return Number(value??0).toLocaleString("en-US",{minimumFractionDigits:2,maximumFractionDigits:2});}
function grams(value:unknown){return Number(value??0).toLocaleString("en-US",{minimumFractionDigits:3,maximumFractionDigits:3});}
function dateLabel(value:string){return new Date(value).toLocaleDateString("ar-YE");}
function statusClass(status:string){
  if(status==="completed"||status==="returned")return "border-emerald-500/40 text-emerald-700 dark:text-emerald-300";
  if(status==="cancelled")return "border-red-500/40 text-red-600 dark:text-red-300";
  if(status==="sent"||status==="partially_returned")return "border-sky-500/40 text-sky-700 dark:text-sky-300";
  return "border-amber-500/40 text-amber-700 dark:text-amber-300";
}

export default function GoldWorkshops(){
  const qc=useQueryClient();
  const {activeBranch,isLoading:branchLoading}=useBranch();
  const [showForm,setShowForm]=useState(false);
  const [partnerId,setPartnerId]=useState("");
  const [orderType,setOrderType]=useState("repair");
  const [orderDate,setOrderDate]=useState(new Date().toISOString().slice(0,10));
  const [expectedDate,setExpectedDate]=useState("");
  const [currency,setCurrency]=useState("YER");
  const [serviceCharge,setServiceCharge]=useState("0");
  const [notes,setNotes]=useState("");
  const [selectedItemId,setSelectedItemId]=useState("");
  const [selectedItems,setSelectedItems]=useState<string[]>([]);
  const [formError,setFormError]=useState("");
  const [returnOrderId,setReturnOrderId]=useState("");
  const [returnDraft,setReturnDraft]=useState<Record<string,ReturnDraft>>({});

  const partnersQuery=useQuery({
    queryKey:["gold-workshop-partners",activeBranch?.id],
    enabled:!!activeBranch?.id,
    queryFn:async()=>{
      const {data,error}=await (supabase as any).from("gold_partners")
        .select("id,name,partner_code,partner_type,is_active")
        .eq("branch_id",activeBranch!.id).eq("is_active",true)
        .in("partner_type",["workshop","both"]).order("name");
      if(error)throw error;return data||[];
    },
  });
  const itemsQuery=useQuery({
    queryKey:["gold-workshop-items",activeBranch?.id],
    enabled:!!activeBranch?.id,
    queryFn:async()=>{
      const {data,error}=await (supabase as any).from("gold_items")
        .select("id,item_code,name,status,branch_id,location_id,gross_weight,stone_weight,net_gold_weight,karat_id,karat:gold_karats(name,karat_value),location:gold_locations(name)")
        .eq("branch_id",activeBranch!.id).eq("status","available").order("item_code");
      if(error)throw error;return data||[];
    },
  });
  const ordersQuery=useQuery({
    queryKey:["gold-workshop-orders",activeBranch?.id],
    enabled:!!activeBranch?.id,
    queryFn:async()=>{
      const {data,error}=await (supabase as any).from("gold_workshop_orders")
        .select("id,order_number,branch_id,partner_id,order_type,order_date,expected_return_date,currency_code,service_charge,status,notes,created_at,sent_at,completed_at,partner:gold_partners(name,partner_code),lines:gold_workshop_order_lines(id,line_number,item_id,item_code_snapshot,item_name_snapshot,karat_id,karat_value,gross_weight,stone_weight,net_gold_weight,returned_gross_weight,returned_stone_weight,returned_net_gold_weight,accepted_loss_weight,status,return_notes,item:gold_items(status,location_id))")
        .eq("branch_id",activeBranch!.id).order("order_date",{ascending:false}).limit(150);
      if(error)throw error;return data||[];
    },
  });
  const availableItems=useMemo(()=>new Map<string,AnyRow>(
    ((itemsQuery.data||[]) as AnyRow[]).map(item=>[item.id,item] as [string,AnyRow])
  ),[itemsQuery.data]);
  const activeItemIds=useMemo(()=>new Set<string>(
    ((ordersQuery.data||[]) as AnyRow[]).flatMap(order=>(order.lines||[])
      .filter((line:AnyRow)=>["draft","sent"].includes(line.status)).map((line:AnyRow)=>line.item_id))
  ),[ordersQuery.data]);

  const refresh=async()=>{
    await Promise.all([
      qc.invalidateQueries({queryKey:["gold-workshop-orders"]}),
      qc.invalidateQueries({queryKey:["gold-workshop-items"]}),
      qc.invalidateQueries({queryKey:["gold-items"]}),
      qc.invalidateQueries({queryKey:["gold-stock-items"]}),
      qc.invalidateQueries({queryKey:["gold-stock-movements"]}),
      qc.invalidateQueries({queryKey:["gold-partner-weight-balances"]}),
      qc.invalidateQueries({queryKey:["gold-partner-weight-movements"]}),
      qc.invalidateQueries({queryKey:["gold-partner-money-balances"]}),
      qc.invalidateQueries({queryKey:["gold-partner-money-movements"]}),
    ]);
  };

  const createOrder=useMutation({
    mutationFn:async()=>{
      if(!activeBranch?.id)throw new Error("اختر الفرع أولاً.");
      if(!partnerId)throw new Error("اختر الورشة.");
      if(!selectedItems.length)throw new Error("أضف قطعة واحدة على الأقل.");
      if(Number(serviceCharge)<0||!Number.isFinite(Number(serviceCharge)))throw new Error("أجرة الورشة غير صحيحة.");
      const {data,error}=await (supabase as any).rpc("gold_create_workshop_order",{
        _branch_id:activeBranch.id,_partner_id:partnerId,_order_type:orderType,
        _order_date:orderDate,_expected_return_date:expectedDate||null,
        _currency_code:currency,_service_charge:serviceCharge,
        _lines:selectedItems.map(item_id=>({item_id})),_notes:notes.trim()||null,
      });
      if(error)throw error;return data;
    },
    onSuccess:async()=>{await refresh();setShowForm(false);setPartnerId("");setSelectedItems([]);setServiceCharge("0");setNotes("");setExpectedDate("");toast.success("تم حفظ أمر الورشة كمسودة. لم يتغير المخزون حتى الإرسال.");},
    onError:(error:Error)=>{setFormError(error.message);toast.error(error.message);},
  });
  const sendOrder=useMutation({
    mutationFn:async(id:string)=>{
      const {data,error}=await (supabase as any).rpc("gold_send_workshop_order",{_order_id:id});
      if(error)throw error;return data;
    },
    onSuccess:async()=>{await refresh();toast.success("تم إرسال القطع وتسجيل عهدة الذهب لدى الورشة.");},
    onError:(error:Error)=>toast.error(error.message),
  });
  const cancelOrder=useMutation({
    mutationFn:async(id:string)=>{
      const {data,error}=await (supabase as any).rpc("gold_cancel_workshop_order",{_order_id:id});
      if(error)throw error;return data;
    },
    onSuccess:async()=>{await refresh();toast.success("تم إلغاء مسودة أمر الورشة.");},
    onError:(error:Error)=>toast.error(error.message),
  });
  const returnItems=useMutation({
    mutationFn:async(args:{orderId:string;lines:any[]})=>{
      const {data,error}=await (supabase as any).rpc("gold_return_workshop_items",{
        _order_id:args.orderId,_return_lines:args.lines,
      });
      if(error)throw error;return data;
    },
    onSuccess:async()=>{await refresh();setReturnOrderId("");setReturnDraft({});toast.success("تم استلام القطع وتحديث المخزون وميزان الورشة.");},
    onError:(error:Error)=>toast.error(error.message),
  });

  const addItem=()=>{
    if(!selectedItemId)return;
    if(selectedItems.includes(selectedItemId)){toast.error("القطعة مضافة بالفعل.");return;}
    setSelectedItems(current=>[...current,selectedItemId]);setSelectedItemId("");
  };
  const openReturn=(order:AnyRow)=>{
    const next:Record<string,ReturnDraft>={};
    for(const line of (order.lines||[]).filter((row:AnyRow)=>row.status==="sent")){
      next[line.id]={selected:true,grossWeight:String(line.gross_weight),stoneWeight:String(line.stone_weight),acceptedLoss:"0"};
    }
    setReturnDraft(next);setReturnOrderId(order.id);
  };
  const submitReturn=(order:AnyRow)=>{
    const lines=(order.lines||[]).filter((line:AnyRow)=>line.status==="sent"&&returnDraft[line.id]?.selected).map((line:AnyRow)=>({
      line_id:line.id,returned_gross_weight:returnDraft[line.id].grossWeight,
      returned_stone_weight:returnDraft[line.id].stoneWeight||"0",
      accepted_loss_weight:returnDraft[line.id].acceptedLoss||"0",
    }));
    if(!lines.length){toast.error("حدد قطعة واحدة على الأقل للاستلام.");return;}
    if(lines.some((line:AnyRow)=>!line.returned_gross_weight||Number(line.returned_gross_weight)<=0)){toast.error("أدخل وزن الاستلام لكل قطعة محددة.");return;}
    returnItems.mutate({orderId:order.id,lines});
  };
  const submit=(event:FormEvent<HTMLFormElement>)=>{event.preventDefault();setFormError("");createOrder.mutate();};

  if(branchLoading)return <div className="gold-panel p-10 text-center gold-muted">جارٍ تحميل الفروع...</div>;
  if(!activeBranch)return <div className="gold-panel p-8 text-center"><Gem size={26} className="mx-auto gold-accent"/><h2 className="mt-3 font-bold">اختر الفرع أولاً</h2><p className="mt-2 text-sm gold-muted">حدد الفرع من الشريط العلوي لإدارة أوامر الورش.</p></div>;

  const activeOrders=(ordersQuery.data||[]).filter((row:AnyRow)=>["draft","sent","partially_returned"].includes(row.status));
  const completedOrders=(ordersQuery.data||[]).filter((row:AnyRow)=>["completed","cancelled"].includes(row.status));

  return <div className="space-y-5">
    <div className="flex flex-wrap items-start justify-between gap-3"><div><div className="mb-2 inline-flex items-center gap-2 text-xs gold-accent"><Wrench size={15}/> تشغيل الورش</div><h1 className="text-2xl font-extrabold">أوامر الورش والتصنيع</h1><p className="mt-1 text-sm gold-muted">تسليم القطع للورشة واستلامها بأوزان فعلية مع متابعة عهدة الذهب وأجرة التصنيع.</p></div><div className="rounded-xl border px-3 py-2 text-xs gold-muted" style={{borderColor:"var(--gold-border)"}}>الفرع: <strong className="gold-accent">{activeBranch.name}</strong></div></div>

    <div className="grid grid-cols-1 gap-3 sm:grid-cols-3"><div className="gold-panel p-4"><div className="text-xs gold-muted">أوامر مفتوحة</div><div className="mt-2 text-2xl font-extrabold">{ordersQuery.isLoading?"...":activeOrders.length}</div></div><div className="gold-panel p-4"><div className="text-xs gold-muted">قطع لدى الورش</div><div className="mt-2 text-2xl font-extrabold gold-accent">{activeOrders.reduce((sum:number,order:AnyRow)=>sum+(order.lines||[]).filter((line:AnyRow)=>line.status==="sent").length,0)}</div></div><div className="gold-panel p-4"><div className="text-xs gold-muted">أوامر مكتملة</div><div className="mt-2 text-2xl font-extrabold">{completedOrders.filter((row:AnyRow)=>row.status==="completed").length}</div></div></div>

    <div className="flex flex-wrap items-center justify-between gap-3"><div><h2 className="font-bold">أوامر الورش</h2><p className="mt-1 text-xs gold-muted">لا يتغير المخزون عند إنشاء المسودة؛ يبدأ تسجيل العهدة عند إرسال الأمر.</p></div><button type="button" className="gold-primary-button" onClick={()=>{setShowForm(v=>!v);setFormError("");}}>{showForm?<XCircle size={15}/>:<Plus size={15}/>} {showForm?"إغلاق":"أمر ورشة جديد"}</button></div>

    {showForm&&<section className="gold-panel p-5"><div className="mb-4"><h3 className="font-bold">إنشاء أمر ورشة</h3><p className="mt-1 text-xs gold-muted">اختر الورشة والقطع. تُحفظ أوزان القطع كأساس للمقارنة عند الاستلام.</p></div><form onSubmit={submit} className="space-y-4">
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-4">
        <label className="gold-field">الورشة *<select className="gold-form-input" value={partnerId} onChange={e=>setPartnerId(e.target.value)} required><option value="">اختر الورشة</option>{(partnersQuery.data||[]).map((p:AnyRow)=><option key={p.id} value={p.id}>{p.partner_code} — {p.name}</option>)}</select></label>
        <label className="gold-field">نوع العمل<select className="gold-form-input" value={orderType} onChange={e=>setOrderType(e.target.value)}><option value="repair">إصلاح</option><option value="polishing">تلميع</option><option value="manufacturing">تصنيع</option><option value="other">أخرى</option></select></label>
        <label className="gold-field">تاريخ الإرسال<input className="gold-form-input" type="date" value={orderDate} onChange={e=>setOrderDate(e.target.value)} required/></label>
        <label className="gold-field">موعد التسليم المتوقع<input className="gold-form-input" type="date" min={orderDate} value={expectedDate} onChange={e=>setExpectedDate(e.target.value)}/></label>
        <label className="gold-field">عملة أجرة الورشة<select className="gold-form-input" value={currency} onChange={e=>setCurrency(e.target.value)}><option value="YER">YER — ريال يمني</option><option value="SAR">SAR — ريال سعودي</option><option value="USD">USD — دولار أمريكي</option></select></label>
        <label className="gold-field">أجرة الورشة<input className="gold-form-input" type="number" min="0" step="0.01" value={serviceCharge} onChange={e=>setServiceCharge(e.target.value)}/></label>
        <label className="gold-field sm:col-span-2">ملاحظات<input className="gold-form-input" value={notes} onChange={e=>setNotes(e.target.value)} maxLength={500}/></label>
      </div>
      <div className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)"}}><div className="mb-3 flex flex-wrap items-center justify-between gap-2"><div><h4 className="font-bold text-sm">القطع المرسلة</h4><p className="mt-1 text-[10px] gold-muted">يتم حفظ العيار والوزن والموقع الحالي لكل قطعة.</p></div><div className="flex gap-2"><select className="gold-form-input min-w-[220px]" value={selectedItemId} onChange={e=>setSelectedItemId(e.target.value)}><option value="">اختر قطعة متاحة</option>{(itemsQuery.data||[]).filter((item:AnyRow)=>!selectedItems.includes(item.id)&&!activeItemIds.has(item.id)).map((item:AnyRow)=><option key={item.id} value={item.id}>{item.item_code} — {item.name} ({grams(item.net_gold_weight)} جم)</option>)}</select><button type="button" className="gold-secondary-button" disabled={!selectedItemId} onClick={addItem}><Plus size={13}/> إضافة</button></div></div>{selectedItems.length===0?<div className="p-5 text-center text-xs gold-muted">أضف القطع التي سترسل إلى الورشة.</div>:<div className="space-y-2">{selectedItems.map(id=>{const item=availableItems.get(id);return <div key={id} className="flex flex-wrap items-center justify-between gap-2 rounded-lg border p-3 text-xs" style={{borderColor:"var(--gold-border)"}}><div><strong>{item?.item_code} — {item?.name}</strong><div className="mt-1 gold-muted">{item?.karat?.name} · {grams(item?.net_gold_weight)} جم صافي · {item?.location?.name||"بدون موقع"}</div></div><button type="button" className="gold-secondary-button" onClick={()=>setSelectedItems(current=>current.filter(x=>x!==id))}>حذف</button></div>;})}</div>}</div>
      {formError?<div className="rounded-lg border border-red-300 bg-red-50 p-3 text-xs text-red-700">{formError}</div>:null}
      <div className="flex justify-end gap-2 border-t pt-4" style={{borderColor:"var(--gold-border)"}}><button type="button" className="gold-secondary-button" onClick={()=>setShowForm(false)}>إلغاء</button><button type="submit" className="gold-primary-button" disabled={createOrder.isPending||!partnerId||!selectedItems.length}>{createOrder.isPending?<Loader2 size={14} className="animate-spin"/>:<Plus size={14}/>} حفظ المسودة</button></div>
    </form></section>}

    <section className="gold-panel overflow-hidden"><div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><h3 className="font-bold">الأوامر قيد التنفيذ</h3></div>{ordersQuery.isLoading?<div className="p-10 text-center text-xs gold-muted"><Loader2 className="mx-auto mb-2 animate-spin"/>جارٍ تحميل أوامر الورش...</div>:ordersQuery.isError?<div className="p-5 text-sm text-red-600">{(ordersQuery.error as Error).message}</div>:activeOrders.length===0?<div className="p-8 text-center text-sm gold-muted">لا توجد أوامر ورش مفتوحة.</div>:<div className="space-y-3 p-3">{activeOrders.map((order:AnyRow)=><article key={order.id} className="rounded-xl border p-4" style={{borderColor:"var(--gold-border)"}}>
      <div className="flex flex-wrap items-start justify-between gap-3"><div><div className="flex flex-wrap items-center gap-2"><strong>{order.order_number}</strong><span className={"rounded-full border px-2 py-1 text-[10px] "+statusClass(order.status)}>{ORDER_STATUS[order.status]}</span><span className="text-[10px] gold-muted">{ORDER_TYPES[order.order_type]}</span></div><div className="mt-1 text-xs gold-muted">{order.partner?.name||"—"} · {dateLabel(order.order_date)}{order.expected_return_date?" · التسليم المتوقع "+dateLabel(order.expected_return_date):""}</div></div><div className="flex flex-wrap gap-2">{order.status==="draft"?<><button type="button" className="gold-primary-button !min-h-8 !px-3 !py-1 text-[10px]" disabled={sendOrder.isPending} onClick={()=>sendOrder.mutate(order.id)}><PackageCheck size={13}/> إرسال للورشة</button><button type="button" className="gold-secondary-button !min-h-8 !px-3 !py-1 text-[10px]" disabled={cancelOrder.isPending} onClick={()=>cancelOrder.mutate(order.id)}><XCircle size={13}/> إلغاء</button></>:null}{["sent","partially_returned"].includes(order.status)?<button type="button" className="gold-primary-button !min-h-8 !px-3 !py-1 text-[10px]" onClick={()=>openReturn(order)}><CheckCircle2 size={13}/> استلام قطع</button>:null}</div></div>
      <div className="mt-3 grid grid-cols-1 gap-2 sm:grid-cols-3"><div className="rounded-lg p-3 text-xs" style={{background:"var(--gold-surface-muted)"}}><span className="gold-muted">عدد القطع</span><strong className="mr-2">{(order.lines||[]).length}</strong></div><div className="rounded-lg p-3 text-xs" style={{background:"var(--gold-surface-muted)"}}><span className="gold-muted">أجرة الورشة</span><strong className="mr-2">{money(order.service_charge)} {order.currency_code}</strong></div><div className="rounded-lg p-3 text-xs" style={{background:"var(--gold-surface-muted)"}}><span className="gold-muted">قطع ما زالت لدى الورشة</span><strong className="mr-2">{(order.lines||[]).filter((line:AnyRow)=>line.status==="sent").length}</strong></div></div>
      <div className="mt-3 overflow-x-auto"><table className="w-full min-w-[650px] text-xs"><thead><tr className="text-right gold-muted"><th className="p-2">القطعة</th><th className="p-2">العيار</th><th className="p-2">وزن الإرسال</th><th className="p-2">وزن الاستلام</th><th className="p-2">الفاقد المقبول</th><th className="p-2">الحالة</th></tr></thead><tbody>{(order.lines||[]).map((line:AnyRow)=><tr key={line.id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="p-2">{line.item_code_snapshot} — {line.item_name_snapshot}</td><td className="p-2">{line.karat_value} قيراط</td><td className="p-2 tabular-nums">{grams(line.net_gold_weight)} جم</td><td className="p-2 tabular-nums">{line.returned_net_gold_weight==null?"—":grams(line.returned_net_gold_weight)+" جم"}</td><td className="p-2 tabular-nums">{grams(line.accepted_loss_weight)} جم</td><td className="p-2"><span className={"rounded-full border px-2 py-1 text-[10px] "+statusClass(line.status)}>{LINE_STATUS[line.status]}</span></td></tr>)}</tbody></table></div>
      {returnOrderId===order.id?<div className="mt-4 rounded-xl border p-4" style={{borderColor:"var(--gold-accent)"}}><div className="mb-3"><h4 className="font-bold text-sm">استلام من الورشة</h4><p className="mt-1 text-[10px] gold-muted">أدخل الوزن الفعلي. قبول الفاقد أو اعتماد زيادة الوزن يخفض/يعدل عهدة الورشة ويتطلب صلاحية مالك أو مدير أو محاسب.</p></div><div className="space-y-2">{(order.lines||[]).filter((line:AnyRow)=>line.status==="sent").map((line:AnyRow)=><div key={line.id} className="grid grid-cols-1 gap-2 rounded-lg border p-3 sm:grid-cols-2 xl:grid-cols-5" style={{borderColor:"var(--gold-border)"}}><label className="flex items-center gap-2 text-xs"><input type="checkbox" checked={returnDraft[line.id]?.selected??false} onChange={e=>setReturnDraft(current=>({...current,[line.id]:{...current[line.id],selected:e.target.checked}}))}/><span>{line.item_code_snapshot} — {line.item_name_snapshot}</span></label><label className="gold-field">الوزن الإجمالي المستلم<input className="gold-form-input" type="number" min="0.001" step="0.001" value={returnDraft[line.id]?.grossWeight??String(line.gross_weight)} onChange={e=>setReturnDraft(current=>({...current,[line.id]:{...current[line.id],grossWeight:e.target.value}}))}/></label><label className="gold-field">وزن الأحجار<input className="gold-form-input" type="number" min="0" step="0.001" value={returnDraft[line.id]?.stoneWeight??String(line.stone_weight)} onChange={e=>setReturnDraft(current=>({...current,[line.id]:{...current[line.id],stoneWeight:e.target.value}}))}/></label><label className="gold-field">فاقد مقبول (جم)<input className="gold-form-input" type="number" min="0" step="0.001" value={returnDraft[line.id]?.acceptedLoss??"0"} onChange={e=>setReturnDraft(current=>({...current,[line.id]:{...current[line.id],acceptedLoss:e.target.value}}))}/></label><div className="flex items-end text-[10px] gold-muted">الأصل: {grams(line.net_gold_weight)} جم صافي</div></div>)}</div><div className="mt-3 flex justify-end gap-2"><button type="button" className="gold-secondary-button" onClick={()=>{setReturnOrderId("");setReturnDraft({});}}>إغلاق</button><button type="button" className="gold-primary-button" disabled={returnItems.isPending} onClick={()=>submitReturn(order)}>{returnItems.isPending?<Loader2 size={14} className="animate-spin"/>:<CheckCircle2 size={14}/>} اعتماد الاستلام</button></div></div>:null}
      </article>)}</div>}</section>

    <section className="gold-panel overflow-hidden"><div className="border-b p-4" style={{borderColor:"var(--gold-border)"}}><h3 className="font-bold">الأوامر السابقة</h3></div>{completedOrders.length===0?<div className="p-6 text-xs gold-muted">لا توجد أوامر مكتملة أو ملغاة بعد.</div>:<div className="overflow-x-auto"><table className="w-full min-w-[750px] text-xs"><thead><tr className="text-right gold-muted" style={{background:"var(--gold-surface-muted)"}}>{["رقم الأمر","الورشة","النوع","التاريخ","القطع","أجرة الورشة","الحالة"].map(x=><th key={x} className="p-3">{x}</th>)}</tr></thead><tbody>{completedOrders.map((order:AnyRow)=><tr key={order.id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="p-3 font-semibold">{order.order_number}</td><td className="p-3">{order.partner?.name||"—"}</td><td className="p-3">{ORDER_TYPES[order.order_type]}</td><td className="p-3">{dateLabel(order.order_date)}</td><td className="p-3">{(order.lines||[]).length}</td><td className="p-3">{money(order.service_charge)} {order.currency_code}</td><td className="p-3"><span className={"rounded-full border px-2 py-1 text-[10px] "+statusClass(order.status)}>{ORDER_STATUS[order.status]}</span></td></tr>)}</tbody></table></div>}</section>

    <div className="flex flex-wrap items-center gap-2 text-[10px] gold-muted"><ShieldCheck size={13} className="gold-accent"/><span>إرسال القطعة يسجل خروجاً من المخزون ومديناً في ميزان الذهب لدى الورشة. الاستلام يسجل الوزن الفعلي، والفاقد المقبول أو زيادة الوزن تحتاج اعتماداً منفصلاً.</span><span className="mr-2">·</span><span>أجرة الورشة تسجل كمبلغ مستحق للورشة عند اكتمال الأمر؛ تسوية المدفوعات النقدية ستربط في مرحلة التكامل المالي.</span></div>
  </div>;
}
