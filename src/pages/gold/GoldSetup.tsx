import { useState } from "react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { CheckCircle2, Settings, Wallet, Loader2, ChevronDown } from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { useBranch } from "@/contexts/BranchContext";
import { toast } from "sonner";
import { Link } from "react-router-dom";
import { useGoldNavigation } from "@/components/gold/useGoldNavigation";

type Setup = { id:string; shop_name:string; reporting_currency:string; default_cash_box_id:string };
type Account = {display_code:string;account_name:string;account_type:string;parent_code:string|null};
const currencies=[["YER","الريال اليمني"],["SAR","الريال السعودي"],["USD","الدولار الأمريكي"],["AED","الدرهم الإماراتي"]];
export function useGoldSetup(branch?:string){
 return useQuery({queryKey:["gold-shop-setup",branch],enabled:!!branch,queryFn:async()=>{
  const {data,error}=await (supabase as any).from("gold_shop_settings").select("id,shop_name,reporting_currency,default_cash_box_id").eq("branch_id",branch).maybeSingle();
  if(error)throw error;return data as Setup|null;
 }});
}
function SetupForm({branch,branchName}:{branch:string;branchName:string}){
 const qc=useQueryClient();
 const {refreshBranches}=useBranch();
 const [name,setName]=useState(branchName);
 const [currency,setCurrency]=useState("YER");
 const [step,setStep]=useState(0);
 const [error,setError]=useState("");
 const save=useMutation({mutationFn:async()=>{
  const {data,error}=await (supabase as any).rpc("gold_setup_shop",{_branch_id:branch,_shop_name:name.trim(),_reporting_currency:currency});
  if(error)throw error;return data;
 },onSuccess:async()=>{await Promise.all([qc.invalidateQueries(),refreshBranches()]);toast.success("تم تجهيز المحل وحساباته وصندوقه");},onError:(e:any)=>setError(e.message||"تعذر تجهيز المحل")});
 return <section className="gold-panel p-5 space-y-5">
   <div className="grid grid-cols-3 gap-2 text-xs">{["بيانات المحل","عملة العرض","تأكيد التجهيز"].map((s,i)=><div key={s} className="space-y-2"><div className="h-1 rounded-full" style={{background:i<=step?"#B58B3D":"var(--gold-border)"}}/><div className={i===step?"font-bold gold-accent":"gold-muted"}>{i+1}. {s}</div></div>)}</div>
   {step===0?<label className="gold-field">اسم المحل<input className="gold-form-input" value={name} onChange={e=>setName(e.target.value)} maxLength={120} required/></label>:step===1?<><label className="gold-field">عملة عرض التقارير مستقبلاً<select className="gold-form-input" value={currency} onChange={e=>setCurrency(e.target.value)}>{currencies.map(([code,label])=><option key={code} value={code}>{label} ({code})</option>)}</select></label><p className="text-xs gold-muted">لا يتم تحويل الأرصدة أو تغيير عملات الفواتير الحالية تلقائياً. اختر العملة في كل عملية حتى اكتمال الربط المالي.</p></>:<div className="space-y-3"><h2 className="font-bold">{name}</h2><p className="text-sm gold-muted">سينشئ النظام دليل الحسابات والصندوق الرئيسي والخزنة وواجهة العرض. لن يغير أي قطع أو فواتير أو أرصدة سابقة.</p><p className="text-sm gold-muted">الصندوق الجديد يبدأ دون رصيد افتتاحي مسجل. أدخل أرصدتك الفعلية عند توفر مرحلة الأرصدة الافتتاحية؛ لا تعتبر الصفر رصيداً مؤكداً للمحل.</p></div>}
   {error&&<div role="alert" className="rounded-lg border border-red-400/40 p-3 text-sm text-red-500">{error}</div>}
   <div className="flex gap-2"><button type="button" className="gold-secondary-button" disabled={step===0||save.isPending} onClick={()=>setStep(s=>s-1)}>السابق</button><button type="button" className="gold-primary-button" disabled={!name.trim()||save.isPending} onClick={()=>step===2?save.mutate():setStep(s=>s+1)}>{save.isPending?<Loader2 size={16} className="animate-spin"/>:null}{step===2?"تجهيز المحل":"التالي"}</button></div>
 </section>;
}
function RenameShop({branch,shopName}:{branch:string;shopName:string}){
 const qc=useQueryClient();
 const {refreshBranches}=useBranch();
 const [name,setName]=useState(shopName);
 const [error,setError]=useState("");
 const save=useMutation({mutationFn:async()=>{
  const {error}=await (supabase as any).rpc("gold_rename_shop",{_branch_id:branch,_shop_name:name.trim()});
  if(error)throw error;
 },onSuccess:async()=>{
  setError("");
  await Promise.all([qc.invalidateQueries({queryKey:["gold-shop-setup"]}),refreshBranches()]);
  toast.success("تم تحديث اسم المحل");
 },onError:(e:any)=>setError(e.message||"تعذر تعديل الاسم")});
 return <form className="gold-panel p-5 space-y-3" onSubmit={e=>{e.preventDefault();if(name.trim()&&name.trim()!==shopName&&!save.isPending)save.mutate();}}>
  <h2 className="font-bold">بيانات المحل</h2>
  <label className="gold-field">اسم المحل<input className="gold-form-input" value={name} onChange={e=>setName(e.target.value)} maxLength={120} required disabled={save.isPending}/></label>
  <p className="text-xs gold-muted">يظهر اسم المحل في أعلى النظام. يتم تحديث اسم الفرع الافتراضي معه، دون تغيير أسماء الفروع المستقلة.</p>
  {error&&<p role="alert" className="text-sm text-red-500">{error}</p>}
  <button type="submit" className="gold-primary-button" disabled={save.isPending||!name.trim()||name.trim()===shopName}>{save.isPending?<Loader2 size={16} className="animate-spin"/>:null} حفظ اسم المحل</button>
 </form>;
}
export default function GoldSetup(){
 const {canView}=useGoldNavigation();
 const {activeBranch}=useBranch();
 const branch=activeBranch?.id;
 const setup=useGoldSetup(branch);
 const [advanced,setAdvanced]=useState(false);
 const accounts=useQuery({queryKey:["gold-setup-accounts",branch],enabled:!!branch&&!!setup.data&&advanced,queryFn:async()=>{
  const {data,error}=await (supabase as any).rpc("gold_setup_accounts",{_branch_id:branch});
  if(error)throw error;return (data||[]) as Account[];
 }});
 return <div className="space-y-4">
   <div><div className="flex gap-2 items-center gold-accent text-xs"><Settings size={17}/> إعدادات المحل</div><h1 className="text-2xl font-extrabold mt-2">جهّز محل الذهب بسهولة</h1><p className="text-sm gold-muted mt-1">لا تحتاج إلى معرفة المحاسبة لإنشاء الحسابات الأساسية.</p></div>
   {canView("/gold/users")&&<Link className="gold-secondary-button" to="/gold/users">إدارة مستخدمي المحل</Link>}
   {!branch?<div className="gold-panel p-5">اختر الفرع أولاً.</div>:setup.isLoading?<div className="gold-panel p-5">جارٍ تحميل الإعدادات...</div>:setup.isError?<div className="gold-panel p-5 text-red-500">{(setup.error as Error).message}</div>:!setup.data?<SetupForm key={branch} branch={branch} branchName={activeBranch!.name}/>:<>
    <section className="gold-panel p-5 space-y-3"><div className="flex items-center gap-2 text-emerald-600"><CheckCircle2 size={20}/><h2 className="font-bold">تم تجهيز {setup.data.shop_name}</h2></div><p className="text-sm gold-muted">عملة العرض المحددة: {setup.data.reporting_currency}</p><div className="flex gap-2 items-center"><Wallet size={18} className="gold-accent"/> صندوق الذهب الرئيسي جاهز للاختيار في عمليات البيع والشراء.</div><p className="text-xs gold-muted">الربط بالقيود والأرصدة المالية لم يكتمل بعد. هذه الحسابات تأسيسية فقط.</p><Link className="gold-primary-button" to="/gold/dashboard">الانتقال إلى لوحة التحكم</Link></section>
    <RenameShop key={branch+":"+setup.data.shop_name} branch={branch} shopName={setup.data.shop_name}/>
    <section className="gold-panel p-4"><button className="flex items-center justify-between w-full font-bold text-sm" onClick={()=>setAdvanced(x=>!x)} aria-expanded={advanced}>الحسابات المتقدمة <ChevronDown size={17}/></button>
     {advanced&&<div className="mt-4 space-y-2">{accounts.isLoading?<p>جارٍ التحميل...</p>:accounts.isError?<p className="text-red-500">{(accounts.error as Error).message}</p>:(accounts.data||[]).map(a=><div key={a.display_code} className={"flex gap-3 items-center border-b py-2 text-sm "+(a.parent_code?"pr-6":"font-bold")} style={{borderColor:"var(--gold-border)"}}><span className="gold-muted tabular-nums">{a.display_code}</span><span>{a.account_name}</span></div>)}</div>}
    </section>
   </>}
 </div>;
}
