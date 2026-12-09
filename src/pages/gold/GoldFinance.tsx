import { useState } from "react";
import { useMutation,useQuery,useQueryClient } from "@tanstack/react-query";
import { Wallet,ChartNoAxesCombined,AlertTriangle,Loader2 } from "lucide-react";
import { Link } from "react-router-dom";
import { supabase } from "@/integrations/supabase/client";
import { useBranch } from "@/contexts/BranchContext";
import { useGoldSetup } from "./GoldSetup";
import { toast } from "sonner";

const date=(d=new Date())=>d.toISOString().slice(0,10);
const money=(v:unknown)=>Number(v||0).toLocaleString("en-US",{minimumFractionDigits:2,maximumFractionDigits:2});
function Finance({branch, currency}:{branch:string;currency:string}){
 const qc=useQueryClient(),today=date();
 const [from,setFrom]=useState(today.slice(0,8)+"01"),[to,setTo]=useState(today);
 const [cash,setCash]=useState(""),[ack,setAck]=useState(false);
 const [amount,setAmount]=useState(""),[memo,setMemo]=useState(""),[request,setRequest]=useState(()=>crypto.randomUUID());
 const [error,setError]=useState("");
 const summary=useQuery({queryKey:["gold-finance-summary",branch,from,to],queryFn:async()=>{
  const {data,error}=await (supabase as any).rpc("gold_finance_summary",{_branch:branch,_from:from,_to:to});
  if(error)throw error;return data;
 }});
 const entries=useQuery({queryKey:["gold-finance-entries",branch],enabled:!!summary.data?.active,queryFn:async()=>{
  const {data,error}=await (supabase as any).from("gold_finance_entries").select("id,source_type,entry_date,description,currency_code,lines:gold_finance_lines(purpose,debit,credit)").eq("branch_id",branch).order("created_at",{ascending:false}).limit(50);
  if(error)throw error;return data||[];
 }});
 const activate=useMutation({mutationFn:async()=>{const {error}=await (supabase as any).rpc("gold_finance_activate",{_branch:branch,_cash:cash});if(error)throw error;},onSuccess:()=>{qc.invalidateQueries({queryKey:["gold-finance-summary",branch]});toast.success("تم تفعيل الحسابات التلقائية");setError("");},onError:(e:any)=>setError(e.message)});
 const expense=useMutation({mutationFn:async()=>{const {error}=await (supabase as any).rpc("gold_finance_expense",{_branch:branch,_request:request,_amount:amount,_memo:memo});if(error)throw error;},onSuccess:()=>{qc.invalidateQueries({queryKey:["gold-finance-summary",branch]});qc.invalidateQueries({queryKey:["gold-finance-entries",branch]});setAmount("");setMemo("");setRequest(crypto.randomUUID());setError("");toast.success("تم تسجيل المصروف");},onError:(e:any)=>setError(e.message)});
 const s=summary.data;
 if(summary.isLoading)return <div className="gold-panel p-5"><Loader2 className="animate-spin"/> جارٍ تحميل الأموال...</div>;
 if(summary.isError)return <div className="gold-panel p-5 text-red-500">{(summary.error as Error).message}</div>;
 if(!s?.active)return <section className="gold-panel p-5 space-y-4"><h2 className="font-bold">ابدأ حسابات محلك</h2><p className="text-sm gold-muted">أدخل النقد المملوك فعلياً للمحل قبل أول عملية. سيحسب النظام قيمة الذهب الافتتاحي من تكلفته المسجلة. لا تُحتسب عمليات سابقة أو ديون غير مدخلة تلقائياً.</p><label className="gold-field">النقد الموجود فعلياً ({currency})<input className="gold-form-input" type="number" min="0" step="0.01" value={cash} onChange={e=>setCash(e.target.value)}/></label><label className="flex items-start gap-2 text-sm"><input type="checkbox" checked={ack} onChange={e=>setAck(e.target.checked)}/> أؤكد أن النقد والذهب الافتتاحي ملك للمحل، ولا توجد ديون أو أرصدة بنكية أو عمليات سابقة تحتاج إلى تسوية.</label>{error&&<p role="alert" className="text-red-500 text-sm">{error}</p>}<button className="gold-primary-button" disabled={!ack||cash===""||Number(cash)<0||activate.isPending} onClick={()=>activate.mutate()}>تفعيل الحسابات التلقائية</button><p className="text-xs gold-muted">مرحلة تجريبية: التشغيل المالي حالياً بعملة واحدة. العمليات السابقة لا تُحذف؛ الفروع ذات العمليات السابقة تحتاج إلى تسوية قبل التفعيل.</p></section>;
 const cards=[["صافي المبيعات",s.sales],["تكلفة القطع المباعة",s.cost],["مجمل الربح",s.gross_profit],["مصروفات مسجلة",s.expenses],["نتيجة العمليات المربوطة",s.recorded_result],["النقد المسجل",s.cash],["صافي حركات البنوك",s.bank_movements],["ديون العملاء المسجلة",s.receivables],["أرصدة دائنة للعملاء",s.customer_credit],["مدفوعات قيد التسوية",s.clearing],["ضريبة مسجلة",s.tax]];
 return <div className="space-y-4">
 <div className="gold-panel p-4 text-sm space-y-2"><div className="flex gap-2 font-bold gold-accent"><AlertTriangle size={18}/> نتائج أولية للعمليات المربوطة فقط</div><p className="gold-muted">الحسابات منذ {s.start_date}؛ لم يُستكمل ربط الورش والجرد والتحويلات والديون الوزنية والأرصدة البنكية. لا تعتمد هذه الأرقام كقوائم مالية نهائية.</p>{Number(s.unintegrated_movements)>0&&<p className="text-amber-600 font-semibold">توجد {s.unintegrated_movements} حركة غير مربوطة مالياً؛ النتائج غير مكتملة.</p>}</div>
 <div className="gold-panel p-4 flex flex-wrap gap-3 items-end"><label className="gold-field">من<input className="gold-form-input" type="date" value={from} onChange={e=>setFrom(e.target.value)}/></label><label className="gold-field">إلى<input className="gold-form-input" type="date" max={today} value={to} onChange={e=>setTo(e.target.value)}/></label><button className="gold-secondary-button" onClick={()=>{setFrom(today);setTo(today)}}>اليوم</button><button className="gold-secondary-button" onClick={()=>{setFrom(today.slice(0,8)+"01");setTo(today)}}>هذا الشهر</button></div>
 <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">{cards.map(([label,value])=><div key={String(label)} className="gold-panel p-4"><div className="text-xs gold-muted">{label}</div><div className="mt-2 font-extrabold text-lg break-words tabular-nums" dir="ltr">{money(value)}</div><small className="gold-muted">{s.currency}</small></div>)}</div>
 <section className="gold-panel p-5 space-y-3"><h2 className="font-bold flex gap-2 items-center"><Wallet size={18}/> تسجيل مصروف نقدي</h2><form className="grid gap-3 sm:grid-cols-2" onSubmit={e=>{e.preventDefault();expense.mutate()}}><label className="gold-field">المبلغ<input className="gold-form-input" type="number" min="0.01" step="0.01" required value={amount} onChange={e=>setAmount(e.target.value)}/></label><label className="gold-field">سبب الدفع<input className="gold-form-input" placeholder="مثال: كهرباء أو إيجار" maxLength={200} required value={memo} onChange={e=>setMemo(e.target.value)}/></label><button className="gold-primary-button" disabled={expense.isPending||!memo.trim()||Number(amount)<=0} type="submit">حفظ المصروف</button></form>{error&&<p role="alert" className="text-sm text-red-500">{error}</p>}</section>
 <section className="gold-panel p-4 space-y-3"><h2 className="font-bold">آخر العمليات المالية التلقائية</h2>{entries.isError?<p className="text-red-500 text-sm">{(entries.error as Error).message}</p>:entries.isLoading?<p>جارٍ التحميل...</p>:!entries.data?.length?<p className="gold-muted text-sm">لا توجد عمليات مالية مسجلة بعد.</p>:entries.data.map((e:any)=><details key={e.id} className="border-b py-2" style={{borderColor:"var(--gold-border)"}}><summary className="cursor-pointer text-sm font-medium">{e.entry_date} · {e.description}</summary><div className="mt-2 text-xs gold-muted">قيد متوازن تلقائياً: {money((e.lines||[]).reduce((t:number,l:any)=>t+Number(l.debit),0))} {e.currency_code}</div></details>)}</section>
 </div>;
}
export default function GoldFinance(){const {activeBranch}=useBranch(),setup=useGoldSetup(activeBranch?.id);return <div className="space-y-4"><div><h1 className="text-2xl font-extrabold flex gap-2 items-center"><ChartNoAxesCombined size={24}/> أموالي وأرباحي</h1><p className="text-sm gold-muted mt-1">العمليات والنتائج بلغة سهلة دون قيود يدوية.</p></div>{!activeBranch?<div className="gold-panel p-5">اختر الفرع.</div>:setup.isLoading?<p>جارٍ التحميل...</p>:setup.isError?<p className="text-red-500">{(setup.error as Error).message}</p>:!setup.data?<div className="gold-panel p-5 space-y-3"><p>جهّز المحل أولاً لإنشاء الحسابات والصندوق.</p><Link className="gold-primary-button" to="/gold/settings">تجهيز المحل</Link></div>:<Finance key={activeBranch.id} branch={activeBranch.id} currency={setup.data.reporting_currency}/>}</div>}
