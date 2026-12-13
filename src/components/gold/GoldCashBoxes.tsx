import {useState} from "react";
import {useMutation,useQueryClient} from "@tanstack/react-query";
import {Wallet,Plus,Star} from "lucide-react";
import {toast} from "sonner";
import {supabase} from "@/integrations/supabase/client";
import {useGoldCashBoxes} from "./useGoldCashBoxes";
export default function GoldCashBoxes({branch}:{branch:string}){
 const qc=useQueryClient();
 const [name,setName]=useState("");
 const {query,configuredDefault}=useGoldCashBoxes(branch);
 const save=useMutation({mutationFn:async({action,box}:{action:"create"|"default";box?:string})=>{
  const {error}=await (supabase as any).rpc("gold_cash_box_manage",{_branch:branch,_action:action,_name:action==="create"?name.trim():null,_box:box||null});
  if(error)throw error;
 },onSuccess:(_,v)=>{if(v.action==="create")setName("");toast.success(v.action==="create"?"تم إضافة الصندوق":"تم تحديد الصندوق الافتراضي");void qc.invalidateQueries({queryKey:["gold-cash-boxes",branch]});void qc.invalidateQueries({queryKey:["gold-shop-setup",branch]});},onError:(e:any)=>toast.error(e?.code==="PGRST202"?"خدمة إدارة الصناديق غير متاحة حالياً.":e?.message||"تعذر حفظ الصندوق")});
 return <section className="gold-panel p-4 sm:p-5 space-y-3">
 <h2 className="font-bold flex items-center gap-2"><Wallet size={20} className="gold-accent"/> إدارة الصناديق النقدية</h2>
 <p className="text-xs gold-muted">الصندوق الافتراضي يُختار عند الدفع نقداً ويمكن تغييره في الفاتورة. تُسجل الحركات باسم الصندوق المحدد؛ التقرير المالي الحالي يعرض النقد الإجمالي، لا رصيداً مستقلاً لكل صندوق.</p>
 {query.isLoading?<p>جارٍ تحميل الصناديق...</p>:query.isError?<p role="alert" className="text-red-500">تعذر تحميل الصناديق <button type="button" className="gold-secondary-button" onClick={()=>query.refetch()}>إعادة المحاولة</button></p>:<div className="space-y-2">{(query.data||[]).map(b=><div key={b.id} className="rounded-lg border p-3 flex flex-wrap items-center justify-between gap-2" style={{borderColor:"var(--gold-border)"}}><div className="min-w-0"><strong className="break-words">{b.name}</strong><div className="text-xs gold-muted mt-1">{b.is_active?"نشط":"غير نشط"}{b.id===configuredDefault?" · الصندوق الافتراضي":""}</div></div>{b.is_active&&b.id!==configuredDefault&&<button type="button" className="gold-secondary-button" disabled={save.isPending} onClick={()=>save.mutate({action:"default",box:b.id})}><Star size={14}/> جعله افتراضياً</button>}</div>)}</div>}
 <form className="border-t pt-3 space-y-2" style={{borderColor:"var(--gold-border)"}} onSubmit={e=>{e.preventDefault();if(save.isPending)return;const n=name.trim();if(n.length<2||!/[ء-ي]/.test(n)||!/^[ء-ي٠-٩۰-۹0-9 -]+$/.test(n)){toast.error("أدخل اسم الصندوق بالعربية");return;}save.mutate({action:"create"});}}>
 <label className="gold-field">اسم الصندوق الجديد<input className="gold-form-input" value={name} onChange={e=>setName(e.target.value)} placeholder="مثال: صندوق المبيعات" required maxLength={100} disabled={save.isPending}/></label>
 <button type="submit" className="gold-primary-button" disabled={save.isPending||query.isError||query.isLoading}><Plus size={16}/> إضافة صندوق</button>
 </form>
 </section>;
}
