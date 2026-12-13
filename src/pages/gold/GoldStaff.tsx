import GoldPasswordInput from "@/components/gold/GoldPasswordInput";
import { useEffect, useState, type FormEvent } from "react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { toast } from "sonner";
import { Users, UserPlus, RefreshCw } from "lucide-react";
import { useAuth } from "@/contexts/AuthContext";
import { useBranch } from "@/contexts/BranchContext";
import { useLocation } from "react-router-dom";
import { supabase } from "@/integrations/supabase/client";

type Option={id:string;name:string};
type Staff={user_id:string;email:string;full_name:string;member_role:string;access_role:string|null;is_active:boolean;branch_id:string;branch_name:string};
const roles:Record<string,string>={owner:"مالك المحل",manager:"مدير المحل",accountant:"محاسب",sales:"مبيعات",inventory:"مخزون",cashier:"صندوق",workshop:"ورشة",service:"خدمات"};
async function rpc<T>(name:string,args:Record<string,unknown>={}) {
 const {data,error}=await (supabase as any).rpc(name,args);
 if(error)throw new Error(error.message);
 return data as T;
}
type StaffScope={mode:"platform"}|{mode:"shop";branch:Option};
function ShopStaff(){
 const {activeBranch,isLoading}=useBranch();
 if(isLoading)return <section className="gold-panel p-5 gold-muted">جارٍ تحديد المحل الحالي...</section>;
 if(!activeBranch)return <section className="gold-panel p-5">لا يوجد فرع نشط مرتبط بحسابك.</section>;
 return <StaffManager key={activeBranch.id} scope={{mode:"shop",branch:activeBranch}}/>;
}
export default function GoldStaff(){
 const {pathname}=useLocation();
 // The platform provider deliberately has no BranchContext. Shop mode is
 // bound to the active branch even when the identity is also a platform admin.
 return pathname==="/admin"||pathname.startsWith("/admin/")
  ? <StaffManager scope={{mode:"platform"}}/>
  : <ShopStaff/>;
}
function StaffManager({scope}:{scope:StaffScope}){
 const {user,session}=useAuth(),qc=useQueryClient();
 const [selected,setSelected]=useState(""),[selectedBranch,setSelectedBranch]=useState("");
 const shopBranch=scope.mode==="shop"?scope.branch:null;
 const [name,setName]=useState(""),[email,setEmail]=useState(""),[password,setPassword]=useState(""),[role,setRole]=useState("manager"),[notice,setNotice]=useState("");
 const shops=useQuery({queryKey:["gold-staff-shops",user?.id,scope.mode,shopBranch?.id],enabled:!!user,retry:false,queryFn:async()=>{
  if(scope.mode==="platform")return rpc<Option[]>("gold_staff_manageable_shops");
  // Resolve only the active branch through existing membership-protected RLS.
  const {data:link,error:linkError}=await (supabase as any).from("gold_tenant_branches").select("tenant_id").eq("branch_id",scope.branch.id).maybeSingle();
  if(linkError)throw linkError;
  if(!link?.tenant_id)return [];
  const {data:member,error:memberError}=await (supabase as any).from("gold_tenant_members").select("tenant_id").eq("tenant_id",link.tenant_id).eq("user_id",user!.id).eq("member_role","owner").eq("is_active",true).maybeSingle();
  if(memberError)throw memberError;
  return member?[{id:member.tenant_id,name:scope.branch.name}]:[];
 }});
 const tenant=scope.mode==="shop"?(shops.data?.length===1?shops.data[0].id:""):shops.data?.some(s=>s.id===selected)?selected:shops.data?.length===1?shops.data[0].id:"";
 const branches=useQuery({queryKey:["gold-staff-branches",user?.id,tenant],enabled:!!tenant,retry:false,queryFn:()=>rpc<Option[]>("gold_staff_branches",{_tenant:tenant})});
 const branch=shopBranch?(branches.data?.some(b=>b.id===shopBranch.id)?shopBranch.id:""):branches.data?.some(b=>b.id===selectedBranch)?selectedBranch:branches.data?.length===1?branches.data[0].id:"";
 const staff=useQuery({queryKey:["gold-staff-list",user?.id,tenant],enabled:!!tenant,retry:false,queryFn:()=>rpc<Staff[]>("gold_staff_list",{_tenant:tenant})});
 useEffect(()=>{setSelectedBranch("");setName("");setEmail("");setPassword("");setNotice("");},[tenant]);
 const create=useMutation({mutationFn:async()=>{
  if(!session?.access_token||!tenant||!branch)throw new Error("لم يتم تحديد المحل والفرع المصرح بهما أو انتهت الجلسة");
  const response=await fetch("/api/gold-staff-create",{method:"POST",headers:{"Content-Type":"application/json",Authorization:"Bearer "+session.access_token},body:JSON.stringify({tenant,branch,role,name:name.trim(),email:email.trim(),password}),signal:AbortSignal.timeout(25000)});
  const result=await response.json().catch(()=>({error:"خدمة إنشاء المستخدمين غير متاحة"}));
  if(!response.ok)throw new Error(result.error||"تعذر الإنشاء");
 },onSuccess:()=>{setName("");setEmail("");setPassword("");setNotice("تم إنشاء الموظف دون وصول. فعّل حسابه بعد مراجعة الدور.");toast.success("تم إنشاء الموظف بنجاح");qc.invalidateQueries({queryKey:["gold-staff-list"]});qc.invalidateQueries({queryKey:["gold-staff-events"]});},onError:(e:Error)=>{setPassword("");setNotice(e.message);toast.error(e.message);qc.invalidateQueries({queryKey:["gold-staff-list"]});}});
 const manage=useMutation({mutationFn:({target,action,nextRole}:{target:string;action:string;nextRole?:string})=>rpc("gold_staff_manage",{_tenant:tenant,_user:target,_action:action,_role:nextRole??null}),onSuccess:()=>{setNotice("تم تحديث المستخدم");toast.success("تم تحديث المستخدم");qc.invalidateQueries({queryKey:["gold-staff-list"]});qc.invalidateQueries({queryKey:["gold-staff-events"]});},onError:(e:Error)=>{setNotice(e.message);toast.error(e.message);}});
 const [resetTarget,setResetTarget]=useState<Staff|null>(null),[resetPassword,setResetPassword]=useState("");
 const events=useQuery({queryKey:["gold-staff-events",user?.id,tenant],enabled:!!tenant,retry:false,queryFn:()=>rpc<{action:string;target_email:string;actor_email:string;created_at:string}[]>("gold_staff_events_list",{_tenant:tenant})});
 const reset=useMutation({mutationFn:async()=>{
  if(!session?.access_token||!resetTarget||!tenant)throw new Error("أعد تسجيل الدخول");
  const response=await fetch("/api/gold-staff-reset",{method:"POST",headers:{"Content-Type":"application/json",Authorization:"Bearer "+session.access_token},body:JSON.stringify({tenant,user:resetTarget.user_id,password:resetPassword}),signal:AbortSignal.timeout(25000)});
  const data=await response.json().catch(()=>({error:"خدمة تغيير كلمة المرور غير متاحة"}));
  if(!response.ok)throw new Error(data.error||"تعذر تغيير كلمة المرور");
 },onSuccess:()=>{setResetTarget(null);setResetPassword("");setNotice("تم تغيير كلمة المرور. أعد تفعيل الموظف عند جاهزيته.");toast.success("تم تغيير كلمة المرور");qc.invalidateQueries({queryKey:["gold-staff-events"]});},onError:(e:Error)=>{setResetPassword("");setNotice(e.message);toast.error(e.message);qc.invalidateQueries({queryKey:["gold-staff-events"]});}});
 useEffect(()=>{setResetTarget(null);setResetPassword("");},[tenant]);
 const busy=create.isPending||manage.isPending||reset.isPending;
 function submit(e:FormEvent){e.preventDefault();if(!busy){setNotice("");create.mutate();}}
 return <section className="gold-panel p-4 sm:p-5 space-y-4">
  <h2 className="font-bold flex items-center gap-2"><Users size={20} className="gold-accent"/> إدارة مستخدمي المحل</h2>
  {shops.isLoading?<p className="gold-muted">جارٍ التحقق من الصلاحية...</p>:shops.isError?<p role="alert" className="text-sm gold-muted">خدمة إدارة المستخدمين غير متاحة حالياً. <button className="gold-secondary-button" onClick={()=>shops.refetch()}>إعادة المحاولة</button></p>:!shops.data?.length?<p className="gold-muted">{scope.mode==="shop"?"تعذر تحديد عضوية مالك المحل الحالي، أو أن المحل غير متاح.":"لا توجد محلات نشطة تملك صلاحية إدارتها."}</p>:<>
  {scope.mode==="platform"?<label className="gold-field">المحل<select className="gold-form-input" value={tenant} disabled={busy} onChange={e=>setSelected(e.target.value)}><option value="">اختر المحل</option>{shops.data.map(s=><option key={s.id} value={s.id}>{s.name}</option>)}</select></label>:<p className="gold-muted text-sm">{shopBranch?.name}</p>}
  {tenant&&<>
   <div className="flex justify-between items-center"><h3 className="font-bold">المستخدمون</h3><button className="gold-secondary-button" onClick={()=>staff.refetch()}><RefreshCw size={15}/> تحديث</button></div>
   {staff.isLoading?<p>جارٍ التحميل...</p>:staff.isError?<p role="alert" className="text-red-400">تعذر تحميل المستخدمين</p>:<div className="space-y-2">{(staff.data||[]).map((s,i)=><div key={s.user_id+":"+s.branch_id+":"+i} className="rounded-lg border p-3 space-y-2" style={{borderColor:"var(--gold-border)"}}>
    <div className="flex flex-wrap justify-between gap-2"><strong>{s.full_name||s.email}</strong><span className={s.is_active?"text-emerald-500":"gold-muted"}>{s.is_active?"نشط":"غير نشط"}</span></div>
    <div className="text-xs gold-muted break-all" dir="ltr">{s.email}</div><div className="text-sm gold-muted">{roles[s.access_role||""]||s.member_role} · {s.branch_name}</div>
    {s.member_role!=="owner"&&s.user_id!==user?.id&&<div className="flex flex-wrap gap-2"><button className="gold-secondary-button" disabled={busy||(!s.is_active&&!["manager","accountant"].includes(s.access_role||""))} onClick={()=>{if(window.confirm(s.is_active?"إيقاف دخول الموظف؟":"تفعيل دخول الموظف؟"))manage.mutate({target:s.user_id,action:s.is_active?"disable":"enable"});}}>{s.is_active?"إيقاف":"تفعيل"}</button>
    <select aria-label="تغيير دور الموظف" className="gold-form-input !w-auto" value={s.access_role||""} disabled={busy} onChange={e=>{if(window.confirm("تغيير صلاحيات الموظف؟"))manage.mutate({target:s.user_id,action:"change_role",nextRole:e.target.value});}}>{!["manager","accountant"].includes(s.access_role||"")&&<option value={s.access_role||""} disabled>{roles[s.access_role||""]||"دور آخر"}</option>}<option value="manager">مدير المحل</option><option value="accountant">محاسب</option></select>{!s.is_active&&<button type="button" className="gold-secondary-button" disabled={busy} onClick={()=>{setResetTarget(s);setResetPassword("");}}>تغيير كلمة المرور</button>}</div>}
   </div>)}</div>}
   {resetTarget&&<form className="border rounded-lg p-3 space-y-3" onSubmit={e=>{e.preventDefault();if(!busy)reset.mutate();}} style={{borderColor:"var(--gold-border)"}}>
    <h3 className="font-bold">تغيير كلمة مرور {resetTarget.full_name||resetTarget.email}</h3>
    <p className="text-xs gold-muted">يبقى الحساب موقوفاً حتى تعيد تفعيله. لا تشارك كلمة المرور إلا مع الموظف المعني.</p>
    <label className="gold-field">كلمة المرور الجديدة<GoldPasswordInput  autoComplete="new-password" className="gold-form-input" value={resetPassword} required minLength={12} maxLength={128} disabled={busy} onChange={e=>setResetPassword(e.target.value)}/><small className="gold-muted">12 حرفاً على الأقل.</small></label>
    <div className="flex gap-2"><button className="gold-primary-button" disabled={busy}>حفظ كلمة المرور</button><button type="button" className="gold-secondary-button" disabled={busy} onClick={()=>{setResetTarget(null);setResetPassword("");}}>إلغاء</button></div>
   </form>}
   <form className="space-y-3 border-t pt-4" style={{borderColor:"var(--gold-border)"}} onSubmit={submit}>
    <h3 className="font-bold flex items-center gap-2"><UserPlus size={18}/> إضافة موظف</h3>
    <p className="text-xs gold-muted">المدير والمحاسب يملكان صلاحيات قراءة تشغيلية واسعة تشمل التكاليف. الأدوار المحدودة غير متاحة حتى اكتمال حماية البيانات المالية.</p>
    {branches.isError&&<p role="alert" className="text-red-400">تعذر تحميل الفروع</p>}
    {scope.mode==="platform"&&(branches.data?.length||0)>1&&<label className="gold-field">الفرع<select className="gold-form-input" required value={branch} disabled={busy} onChange={e=>setSelectedBranch(e.target.value)}><option value="">اختر الفرع</option>{(branches.data||[]).map(b=><option key={b.id} value={b.id}>{b.name}</option>)}</select></label>}
    {branches.isSuccess&&!branches.data?.length&&<p role="alert" className="text-red-400">لا يوجد فرع متاح لإضافة المستخدم.</p>}
    {shopBranch&&branches.isSuccess&&!branch&&<p role="alert" className="text-red-400">الفرع الحالي غير متاح لإضافة المستخدم.</p>}
    <label className="gold-field">اسم الموظف<input className="gold-form-input" required maxLength={120} value={name} disabled={busy} onChange={e=>setName(e.target.value)}/></label>
    <label className="gold-field">بريد إلكتروني جديد<input className="gold-form-input" type="email" required dir="ltr" value={email} disabled={busy} onChange={e=>setEmail(e.target.value)}/></label>
    <label className="gold-field">كلمة المرور<GoldPasswordInput className="gold-form-input"  autoComplete="new-password" required minLength={12} maxLength={128} value={password} disabled={busy} onChange={e=>setPassword(e.target.value)}/><small className="gold-muted">12 حرفاً على الأقل.</small></label>
    <label className="gold-field">الدور<select className="gold-form-input" value={role} disabled={busy} onChange={e=>setRole(e.target.value)}><option value="manager">مدير المحل</option><option value="accountant">محاسب</option></select></label>
    <button className="gold-primary-button" disabled={busy||!branch||staff.isError}>{create.isPending?"جارٍ الإنشاء...":"إنشاء حساب الموظف"}</button>
   </form>
   {notice&&<p role="status" className="gold-accent text-sm">{notice}</p>}
   <details className="border-t pt-3" style={{borderColor:"var(--gold-border)"}}><summary className="font-bold cursor-pointer">سجل إدارة المستخدمين</summary><div className="space-y-2 mt-3">{events.isError?<p className="gold-muted">تعذر تحميل السجل</p>:(events.data||[]).map((e,i)=><div key={i} className="border-b py-2 text-xs break-all" style={{borderColor:"var(--gold-border)"}}><strong>{({create:"إنشاء",enable:"تفعيل",disable:"إيقاف",change_role:"تغيير الدور",password_reset_requested:"طلب تغيير كلمة المرور"} as Record<string,string>)[e.action]||e.action}</strong> · {e.target_email}<div className="gold-muted">{e.actor_email} · {new Date(e.created_at).toLocaleString("ar-YE")}</div></div>)}</div></details>
  </>}
  </>}
 </section>;
}
