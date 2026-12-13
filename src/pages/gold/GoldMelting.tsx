import { FormEvent, useState } from "react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { Flame, Loader2 } from "lucide-react";
import { toast } from "sonner";
import { supabase } from "@/integrations/supabase/client";
import { useBranch } from "@/contexts/BranchContext";
import { sumGoldWeights } from "@/features/gold/goldCalculations";

type Row = Record<string, any>;
export default function GoldMelting(){
  const {activeBranch}=useBranch();
  const branch=activeBranch?.id;
  const qc=useQueryClient();
  const [ids,setIds]=useState<string[]>([]);
  const [location,setLocation]=useState("");
  const [output,setOutput]=useState("");
  const [name,setName]=useState("سبيكة ناتجة عن الصهر");
  const [reason,setReason]=useState("");
  const items=useQuery({queryKey:["gold-melting-items",branch],enabled:!!branch,queryFn:async()=>{
    const {data,error}=await (supabase as any).from("gold_items").select("id,item_code,name,karat_id,net_gold_weight,purchase_cost,currency_code,karat:gold_karats(name)").eq("branch_id",branch).eq("status","available").eq("item_type","scrap").order("item_code");
    if(error)throw error;return (data||[]) as Row[];
  }});
  const locations=useQuery({queryKey:["gold-melting-locations",branch],enabled:!!branch,queryFn:async()=>{
    const {data,error}=await (supabase as any).from("gold_locations").select("id,name").eq("branch_id",branch).eq("is_active",true).order("name");
    if(error)throw error;return (data||[]) as Row[];
  }});
  const history=useQuery({queryKey:["gold-melting-history",branch],enabled:!!branch,queryFn:async()=>{
    const {data,error}=await (supabase as any).from("gold_melting_batches").select("id,input_weight,output_weight,loss_weight,cost_amount,currency_code,created_at,reason,output:gold_items(item_code,name),karat:gold_karats(name),inputs:gold_melting_inputs(item_code_snapshot,net_weight)").eq("branch_id",branch).order("created_at",{ascending:false}).limit(100);
    if(error)throw error;return (data||[]) as Row[];
  }});
  const selected=(items.data||[]).filter(i=>ids.includes(i.id));
  const total=sumGoldWeights(selected.map(i=>String(i.net_gold_weight)));
  const same=selected.every(i=>i.karat_id===selected[0]?.karat_id&&i.currency_code===selected[0]?.currency_code);
  const valid=!!branch&&ids.length>0&&selected.length===ids.length&&same&&(locations.data||[]).some(l=>l.id===location)&&/^\d+(?:\.\d{1,3})?$/.test(output)&&Number(output)>0&&Number(output)<=Number(total)&&!!name.trim()&&!!reason.trim();
  const post=useMutation({mutationFn:async()=>{
    if(!valid)throw new Error("تحقق من العيار والوزن والموقع والبيان.");
    const {data,error}=await (supabase as any).rpc("gold_melt_scrap",{_branch_id:branch,_location_id:location,_item_ids:ids,_output_weight:output,_output_name:name.trim(),_reason:reason.trim()});
    if(error)throw error;return data;
  },onSuccess:async()=>{setIds([]);setOutput("");setReason("");await qc.invalidateQueries();toast.success("تم اعتماد الصهر وإضافة السبيكة للمخزون.");},onError:(e:Error)=>toast.error(e.message)});
  const submit=(e:FormEvent)=>{e.preventDefault();if(valid&&window.confirm("تأكيد الصهر؟ ستخرج القطع الأصلية نهائياً من المخزون المتاح وتدخل السبيكة الناتجة."))post.mutate();};
  if(!branch)return <div className="gold-panel p-8">اختر الفرع أولاً.</div>;
  return <div className="space-y-5">
    <div><div className="flex items-center gap-2 text-xs gold-accent"><Flame size={18}/> التصنيع الداخلي</div><h1 className="mt-2 text-2xl font-extrabold">صهر الذهب الكسر</h1><p className="mt-1 text-sm gold-muted">تحويل قطع من نفس العيار وعملة التكلفة إلى سبيكة واحدة مع توثيق الفاقد وحفظ التكلفة الأصلية.</p></div>
    <form onSubmit={submit} className="gold-panel p-5 space-y-4">
      <h2 className="font-bold">الذهب الداخل</h2>
      {items.isError?<p className="text-red-600">تعذر تحميل المخزون: {String((items.error as Error).message)}</p>:items.isLoading?<p>جارٍ التحميل...</p>:<div className="max-h-72 overflow-auto space-y-2">{(items.data||[]).length===0?<p className="gold-muted text-sm">لا يوجد ذهب كسر متاح.</p>:(items.data||[]).map(i=><label key={i.id} className="flex items-center gap-3 rounded-lg border p-3 text-sm" style={{borderColor:"var(--gold-border)"}}><input type="checkbox" checked={ids.includes(i.id)} onChange={e=>setIds(prev=>e.target.checked?[...prev,i.id]:prev.filter(x=>x!==i.id))}/><span className="flex-1">{i.item_code} — {i.name} · {i.karat?.name}</span><strong>{Number(i.net_gold_weight).toFixed(3)} جم</strong><span className="gold-muted">{i.currency_code}</span></label>)}</div>}
      {!same&&<p className="text-red-600 text-sm">يجب اختيار عيار واحد وعملة تكلفة واحدة.</p>}
      <div className="grid gap-3 sm:grid-cols-3"><div className="gold-panel p-3"><div className="gold-muted text-xs">صافي الداخل</div><strong>{total} جم</strong></div><div className="gold-panel p-3"><div className="gold-muted text-xs">الناتج</div><strong>{Number(output||0).toFixed(3)} جم</strong></div><div className="gold-panel p-3"><div className="gold-muted text-xs">الفاقد</div><strong>{(Number(total)-Number(output||0)).toFixed(3)} جم</strong></div></div>
      <div className="grid gap-3 sm:grid-cols-2">
        <label className="gold-field">اسم السبيكة<input className="gold-form-input" value={name} onChange={e=>setName(e.target.value)} required maxLength={180}/></label>
        <label className="gold-field">الوزن الناتج (جم)<input className="gold-form-input" type="number" min="0.001" max={total} step="0.001" value={output} onChange={e=>setOutput(e.target.value)} required/></label>
        <label className="gold-field">موقع التخزين<select className="gold-form-input" value={location} onChange={e=>setLocation(e.target.value)} required><option value="">اختر الموقع</option>{(locations.data||[]).map(l=><option key={l.id} value={l.id}>{l.name}</option>)}</select></label>
        <label className="gold-field">بيان العملية وسبب الفاقد<input className="gold-form-input" value={reason} onChange={e=>setReason(e.target.value)} required maxLength={500}/></label>
      </div>
      {locations.isError&&<p className="text-red-600">تعذر تحميل المواقع.</p>}
      <button className="gold-primary-button" type="submit" disabled={!valid||post.isPending}>{post.isPending?<Loader2 size={16} className="animate-spin"/>:<Flame size={16}/>} اعتماد الصهر</button>
      <p className="text-xs gold-muted">الاعتماد للمالك أو المدير فقط. خلط العيارات والصهر الخارجي غير متاحين في هذا المسار.</p>
    </form>
    <section className="gold-panel p-4 overflow-x-auto"><h2 className="font-bold mb-3">سجل عمليات الصهر</h2>{history.isError?<p className="text-red-600">{String((history.error as Error).message)}</p>:history.isLoading?<p>جارٍ التحميل...</p>:<table className="w-full min-w-[700px] text-sm"><thead><tr className="text-right gold-muted">{["السبيكة","العيار","الداخل جم","الناتج جم","الفاقد جم","التكلفة","البيان"].map(h=><th key={h} className="p-2">{h}</th>)}</tr></thead><tbody>{(history.data||[]).map(r=><tr key={r.id} className="border-t" style={{borderColor:"var(--gold-border)"}}><td className="p-2">{r.output?.name}<details><summary className="text-xs gold-muted">{r.output?.item_code}</summary>{(r.inputs||[]).map((i:Row)=><div key={i.item_code_snapshot}>{i.item_code_snapshot} · {i.net_weight} جم</div>)}</details></td><td>{r.karat?.name}</td><td>{Number(r.input_weight).toFixed(3)}</td><td>{Number(r.output_weight).toFixed(3)}</td><td>{Number(r.loss_weight).toFixed(3)}</td><td>{r.cost_amount} {r.currency_code}</td><td>{r.reason}</td></tr>)}</tbody></table>}{!history.isLoading&&!history.isError&&!history.data?.length&&<p className="text-sm gold-muted">لا توجد عمليات صهر.</p>}</section>
  </div>;
}
