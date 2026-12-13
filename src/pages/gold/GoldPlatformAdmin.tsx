import { toast } from "sonner";
import GoldPasswordInput from "@/components/gold/GoldPasswordInput";
import { useEffect, useState, type FormEvent } from "react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { Navigate, useNavigate, useLocation } from "react-router-dom";
import { ShieldCheck, Store, Users, UserPlus, LogOut, RefreshCw, Loader2 } from "lucide-react";
import { useAuth } from "@/contexts/AuthContext";
import { supabase } from "@/integrations/supabase/client";
import GoldLoadingScreen from "@/components/gold/GoldLoadingScreen";
import "@/components/gold/gold-theme.css";
import GoldStaff from "./GoldStaff";

type Shop={id:string;name:string;status:string;created_at:string;branch_count:number;owner_count:number;owner_email:string|null;subscription_expires_at:string|null;subscription_paused:boolean;activation_reviewed:boolean;effective_status:string};
const AUTH_WAIT_MS=15000;
async function checkPlatformAccess(token:string,signal:AbortSignal):Promise<boolean>{
 const controller=new AbortController();
 const abort=()=>controller.abort();
 signal.addEventListener("abort",abort,{once:true});
 if(signal.aborted)abort();
 const timer=window.setTimeout(abort,AUTH_WAIT_MS);
 try{
  // Use the already resolved Auth session for this read-only RPC. Do not
  // acquire another Auth session lock while bootstrapping the admin page.
  const response=await fetch(`${import.meta.env.VITE_SUPABASE_URL.replace(/\/$/,"")}/rest/v1/rpc/gold_is_platform_admin`,{
   method:"POST",headers:{apikey:import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY,Authorization:"Bearer "+token,"Content-Type":"application/json"},
   body:"{}",cache:"no-store",signal:controller.signal
  });
  if(!response.ok)throw new Error("Platform authorization HTTP "+response.status);
  const result=await response.json();
  if(typeof result!=="boolean")throw new Error("Invalid platform authorization response");
  return result;
 }finally{window.clearTimeout(timer);signal.removeEventListener("abort",abort);}
}
const statuses:Record<string,string>={legacy:"المحل الحالي",active:"نشط",staged:"بانتظار التفعيل",suspended:"موقوف",expired:"منتهي الاشتراك"};
export default function GoldPlatformAdmin(){
 const {user,session,loading}=useAuth(), nav=useNavigate(),loc=useLocation(),qc=useQueryClient();
 const [email,setEmail]=useState(""),[password,setPassword]=useState(""),[busy,setBusy]=useState(false),[error,setError]=useState("");
 const [shopName,setShopName]=useState(""),[ownerEmail,setOwnerEmail]=useState(""),[ownerPassword,setOwnerPassword]=useState(""),[existing,setExisting]=useState(false);
 const [notice,setNotice]=useState("");
 const [days,setDays]=useState<Record<string,string>>({});
 const [confirm,setConfirm]=useState<{shop:Shop;action:string}|null>(null);
 const [busyTimedOut,setBusyTimedOut]=useState(false);
 useEffect(()=>{
  setBusyTimedOut(false);
  if(!busy)return;
  const timer=window.setTimeout(()=>setBusyTimedOut(true),AUTH_WAIT_MS);
  return ()=>window.clearTimeout(timer);
 },[busy]);
 const access=useQuery({queryKey:["gold-platform-admin",user?.id],enabled:!!user?.id&&!!session?.access_token,staleTime:0,retry:false,networkMode:"always",queryFn:({signal})=>checkPlatformAccess(session!.access_token,signal)});
 const provisioning=useQuery({queryKey:["gold-platform-provisioning",user?.id],enabled:access.data===true&&!!session?.access_token,retry:false,queryFn:async()=>{
  const response=await fetch("/api/gold-platform-create-shop",{headers:{Authorization:"Bearer "+session!.access_token},cache:"no-store"});
  const result=await response.json().catch(()=>({ready:false,error:"خدمة إنشاء الحسابات غير متاحة."}));
  return {ready:response.ok&&result.ready===true,error:result.error as string|undefined};
 }});
 const shops=useQuery({queryKey:["gold-platform-shops",user?.id],enabled:access.data===true,retry:false,queryFn:async()=>{
  const {data,error}=await (supabase as any).rpc("gold_platform_shops_v2");if(error)throw error;return (data||[]) as Shop[];
 }});
 const events=useQuery({queryKey:["gold-platform-events",user?.id],enabled:access.data===true,retry:false,queryFn:async()=>{
  const {data,error}=await (supabase as any).rpc("gold_platform_recent_events");if(error)throw error;return (data||[]) as {id:string;tenant_name:string;action:string;created_at:string}[];
 }});
 const manage=useMutation({mutationFn:async({shop,action}:{shop:Shop;action:string})=>{
  if(action==="activate"&&!shop.activation_reviewed){const {error:reviewError}=await (supabase as any).rpc("gold_platform_review_activation",{_tenant:shop.id});if(reviewError)throw reviewError;}
  const {error}=await (supabase as any).rpc("gold_platform_manage_subscription",{_tenant:shop.id,_action:action,_days:action==="renew"?Number(days[shop.id]||30):null});if(error)throw error;
 },onSuccess:()=>{setConfirm(null);setNotice("تم تحديث حالة المحل.");toast.success("تم تحديث حالة المحل.");qc.invalidateQueries({queryKey:["gold-platform-shops"]});qc.invalidateQueries({queryKey:["gold-platform-events"]});},onError:(e:any)=>{setConfirm(null);setNotice(e.message||"تعذر تحديث الاشتراك.");toast.error(e.message||"تعذر تحديث الاشتراك.");}});
 const create=useMutation({mutationFn:async()=>{
  if(!existing&&provisioning.data?.ready!==true)throw new Error("خدمة إنشاء الحسابات ليست جاهزة.");
  if(existing){const {error}=await (supabase as any).rpc("gold_platform_stage_by_email",{_email:ownerEmail.trim(),_name:shopName.trim()});if(error)throw error;return;}
  if(!session?.access_token)throw new Error("أعد تسجيل الدخول.");
  const response=await fetch("/api/gold-platform-create-shop",{method:"POST",headers:{"Content-Type":"application/json",Authorization:"Bearer "+session.access_token},body:JSON.stringify({name:shopName.trim(),email:ownerEmail.trim(),password:ownerPassword})});
  const result=await response.json().catch(()=>({error:"خدمة إنشاء الحساب غير متاحة في هذا النشر."}));
  if(!response.ok)throw new Error(result.error||"تعذر إنشاء الحساب.");
 },onSuccess:()=>{setNotice("تم تجهيز محل مستقل. حدد مدة الاشتراك ثم فعّل الدخول من بطاقة المحل.");toast.success("تم تجهيز المحل بنجاح.");setShopName("");setOwnerEmail("");setOwnerPassword("");qc.invalidateQueries({queryKey:["gold-platform-shops"]});},onError:(e:any)=>{setOwnerPassword("");setNotice(e?.message||"تعذر تجهيز المحل.");toast.error(e?.message||"تعذر تجهيز المحل.");}});
 async function login(e:FormEvent){e.preventDefault();setBusy(true);setError("");try{const {error}=await supabase.auth.signInWithPassword({email:email.trim(),password});if(error)throw error;setPassword("");}catch{setError("تعذر تسجيل الدخول. تحقق من البريد وكلمة المرور.");}finally{setBusy(false);}}
 async function logout(){setBusy(true);setError("");try{const {error}=await supabase.auth.signOut();if(error)throw error;nav("/admin/login",{replace:true});}catch{setError("تعذر تسجيل الخروج.");}finally{setBusy(false);}}
 if(busy&&busyTimedOut)return <div className="gold-login-screen" dir="rtl"><div className="gold-login-card space-y-4"><h1 className="text-xl font-bold">استغرق الاتصال وقتاً أطول من المتوقع</h1><p className="text-sm gold-muted">لم تكتمل عملية المصادقة. أعد تحميل الصفحة للتحقق من الجلسة دون تكرار الطلب.</p><button className="gold-login-submit" onClick={()=>window.location.reload()}>إعادة تحميل الصفحة</button></div></div>;
 if(loading||busy||(user&&access.isLoading))return <GoldLoadingScreen/>;
 if(!user){if(loc.pathname!=="/admin/login")return <Navigate to="/admin/login" replace/>;return <div className="gold-login-screen" dir="rtl"><div className="gold-login-card">
 <div className="gold-login-brand"><div className="gold-login-mark"><ShieldCheck size={29}/></div><div><div className="gold-login-name">FALCON <span>ADMIN</span></div><div className="gold-login-subtitle">إدارة منصة الذهب</div></div></div>
 <div className="gold-login-heading"><h1>دخول مالك البرنامج</h1><p>هذه الصفحة للإدارة المركزية فقط.</p></div>
 <form className="gold-login-form" onSubmit={login}><label htmlFor="admin-email">البريد الإلكتروني</label><input id="admin-email" type="email" dir="ltr" autoComplete="username" required value={email} onChange={e=>setEmail(e.target.value)}/><label htmlFor="admin-password">كلمة المرور</label><GoldPasswordInput id="admin-password"  dir="ltr" autoComplete="current-password" required value={password} onChange={e=>setPassword(e.target.value)}/>{error&&<p className="gold-login-error" role="alert">{error}</p>}<button className="gold-login-submit">دخول لوحة الإدارة</button></form></div></div>}
 if(access.data!==true)return <div className="gold-login-screen" dir="rtl"><div className="gold-login-card space-y-4"><ShieldCheck size={30} className="text-[#d7b66f]"/><h1 className="text-xl font-bold">{access.isError?"تعذر التحقق من الصلاحية":"هذا الحساب ليس مديراً للمنصة"}</h1><p className="text-sm text-[#aaa69b]">{access.isError?"تعذر الاتصال بخدمة التحقق. تحقق من اتصال الإنترنت ثم أعد المحاولة.":"استخدم حساب مالك البرنامج المصرح له."}</p>{error&&<p role="alert">{error}</p>}{access.isError&&<button className="gold-login-submit" onClick={()=>access.refetch()}>إعادة المحاولة</button>}{access.isError&&<button className="gold-login-secondary" onClick={()=>window.location.reload()}>إعادة تحميل الصفحة</button>}<button className="gold-login-secondary" onClick={logout}>استخدام حساب آخر</button></div></div>;
 if(loc.pathname==="/admin/login"||loc.pathname==="/admin")return <Navigate to="/admin/shops" replace/>;
 const rows=shops.data||[];
 return <div className="gold-shell min-h-screen" data-gold-theme="dark" dir="rtl"><header className="border-b px-5 py-4 flex items-center justify-between gap-3" style={{borderColor:"var(--gold-border)"}}><div className="flex items-center gap-3"><div className="gold-brand-mark"><ShieldCheck size={24}/></div><div><div className="gold-brand-name">FALCON <span>ADMIN</span></div><div className="gold-muted text-xs">مالك البرنامج</div></div></div><button className="gold-secondary-button" onClick={logout}><LogOut size={16}/> خروج</button></header><main className="max-w-6xl mx-auto p-4 sm:p-7 space-y-5">
 <div><h1 className="text-2xl font-extrabold">إدارة المحلات</h1><p className="gold-muted text-sm mt-1">إدارة مساحات العمل المستقلة دون الاطلاع على فواتيرها أو أرصدتها من هذه اللوحة.</p></div>
 <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">{[["المحلات",rows.length],["المفعلة",rows.filter(x=>["legacy","active"].includes(x.effective_status)).length],["بانتظار التفعيل",rows.filter(x=>x.effective_status==="staged").length],["الموقوفة والمنتهية",rows.filter(x=>["suspended","expired"].includes(x.effective_status)).length]].map(([label,value])=><section key={String(label)} className="gold-panel p-4"><div className="text-xs gold-muted">{label}</div><div className="text-2xl font-bold mt-2">{shops.isLoading?"—":value}</div></section>)}</div>
 <section className="gold-panel p-5 space-y-4"><h2 className="font-bold flex items-center gap-2"><UserPlus size={20} className="gold-accent"/> إضافة محل مستقل</h2><p className="text-xs gold-muted">بعد تجهيز المحل، حدد مدة الاشتراك ثم فعّل الدخول من بطاقة المحل.</p><div className="border rounded-lg p-3 flex flex-wrap items-center justify-between gap-2 text-xs" style={{borderColor:"var(--gold-border)"}}><span className={provisioning.data?.ready?"text-emerald-400":"gold-muted"}>{provisioning.isFetching?"جارٍ فحص خدمة إنشاء الحسابات...":provisioning.data?.ready?"خدمة إنشاء الحسابات متصلة":provisioning.data?.error||"تعذر التحقق من خدمة إنشاء الحسابات."}</span><button type="button" className="gold-secondary-button" onClick={()=>provisioning.refetch()} disabled={provisioning.isFetching}>إعادة الفحص</button></div><form className="grid sm:grid-cols-2 gap-3" onSubmit={e=>{e.preventDefault();setNotice("");create.mutate();}}>
 <label className="gold-field">اسم المحل<input className="gold-form-input" required maxLength={120} value={shopName} onChange={e=>setShopName(e.target.value)}/></label><label className="gold-field">البريد الإلكتروني للمالك<input className="gold-form-input" type="email" dir="ltr" required value={ownerEmail} onChange={e=>setOwnerEmail(e.target.value)} autoComplete="off"/></label>
 <label className="flex items-center gap-2 text-sm sm:col-span-2"><input type="checkbox" checked={existing} onChange={e=>{setExisting(e.target.checked);setOwnerPassword("");}}/> الحساب موجود ومؤكد مسبقاً في المصادقة</label>
 {!existing&&<label className="gold-field">كلمة المرور المؤقتة<GoldPasswordInput className="gold-form-input"  dir="ltr" required minLength={12} maxLength={128} autoComplete="new-password" value={ownerPassword} onChange={e=>setOwnerPassword(e.target.value)}/><small className="gold-muted">12 حرفاً على الأقل؛ لا تحفظ في سجل المحلات.</small></label>}
 <div className="sm:col-span-2"><button type="submit" className="gold-primary-button" disabled={create.isPending||(!existing&&provisioning.data?.ready!==true)}>{create.isPending?<Loader2 className="animate-spin" size={16}/>:<UserPlus size={16}/>} تجهيز المحل</button></div></form>{notice&&<p role="status" className="text-sm gold-accent">{notice}</p>}</section>
 <section className="gold-panel overflow-hidden"><div className="flex items-center justify-between p-4"><h2 className="font-bold flex items-center gap-2"><Store size={18}/> المحلات المسجلة</h2><button className="gold-secondary-button" onClick={()=>shops.refetch()}><RefreshCw size={15}/> تحديث</button></div>{shops.isError?<p className="text-red-400 p-4">تعذر تحميل سجل المحلات.</p>:shops.isLoading?<p className="gold-muted p-4">جارٍ التحميل...</p>:rows.length===0?<p className="gold-muted p-4">لا توجد محلات مسجلة.</p>:<div className="divide-y" style={{borderColor:"var(--gold-border)"}}>{rows.map(s=><div key={s.id} className="p-4 flex flex-wrap justify-between items-center gap-3"><div><div className="font-bold">{s.name}</div><div className="text-xs gold-muted mt-1" dir="ltr">{s.owner_email||"—"}</div><div className="text-xs gold-muted mt-1 flex gap-2"><Users size={13}/> {s.branch_count} فرع · {s.owner_count} مالك</div></div><span className="text-xs gold-accent rounded-full border px-3 py-1" style={{borderColor:"var(--gold-border)"}}>{statuses[s.effective_status]||s.status}</span><div className="w-full border-t pt-3 space-y-2" style={{borderColor:"var(--gold-border)"}}><div className="text-xs gold-muted">انتهاء الاشتراك: {s.subscription_expires_at?new Date(s.subscription_expires_at).toLocaleDateString("ar-YE"):"غير محدد"}</div><div className="flex flex-wrap gap-2 items-center"><select aria-label="مدة التجديد" className="gold-form-input !w-auto" value={days[s.id]||"30"} onChange={e=>setDays(d=>({...d,[s.id]:e.target.value}))}>{[7,30,90,180,365].map(d=><option key={d} value={d}>{d} يوم</option>)}</select><button className="gold-secondary-button" disabled={manage.isPending} onClick={()=>setConfirm({shop:s,action:"renew"})}>تمديد الاشتراك</button>{["legacy","active"].includes(s.status)&&<button className="gold-secondary-button" disabled={manage.isPending} onClick={()=>setConfirm({shop:s,action:s.subscription_paused?"resume":"pause"})}>{s.subscription_paused?"استئناف":"إيقاف المحل"}</button>}{s.status==="staged"&&<button className="gold-primary-button" disabled={manage.isPending||!s.subscription_expires_at||new Date(s.subscription_expires_at)<=new Date()} onClick={()=>setConfirm({shop:s,action:"activate"})}>تفعيل الدخول</button>}</div>{s.status==="staged"&&!s.activation_reviewed&&<p className="text-xs gold-muted">عند التفعيل يجري فحص جاهزية المالك والفرع تلقائياً.</p>}</div></div>)}</div>}</section>
 {confirm&&<section role="alertdialog" aria-label="تأكيد العملية" className="gold-panel p-4 space-y-3"><p className="font-bold">تأكيد {({renew:"تمديد الاشتراك",pause:"الإيقاف",resume:"الاستئناف",activate:"التفعيل"} as Record<string,string>)[confirm.action]} — {confirm.shop.name}</p><p className="text-sm gold-muted">{confirm.action==="pause"?"سيمنع المحل من الوصول والعمليات دون حذف البيانات.":confirm.action==="renew"?"تضاف المدة إلى تاريخ الانتهاء الحالي أو اليوم، أيهما أحدث.":"سيتم تغيير حالة وصول المحل وفق صلاحية اشتراكه."}</p><div className="flex gap-2"><button className="gold-primary-button" disabled={manage.isPending} onClick={()=>manage.mutate(confirm)}>تأكيد</button><button className="gold-secondary-button" disabled={manage.isPending} onClick={()=>setConfirm(null)}>إلغاء</button></div></section>}
 <GoldStaff />
 <section className="gold-panel p-4 space-y-3"><h2 className="font-bold">سجل تعديلات الإدارة</h2>{events.isError?<p className="text-red-400 text-sm">تعذر تحميل السجل.</p>:events.isLoading?<p className="gold-muted text-sm">جارٍ التحميل...</p>:!(events.data||[]).length?<p className="gold-muted text-sm">لا توجد تعديلات بعد.</p>:(events.data||[]).map(e=><div key={e.id} className="border-b py-2 text-sm" style={{borderColor:"var(--gold-border)"}}>{e.tenant_name} · {({renew:"تمديد",pause:"إيقاف",resume:"استئناف",activate:"تفعيل"} as Record<string,string>)[e.action]||e.action}<div className="text-xs gold-muted mt-1">{new Date(e.created_at).toLocaleString("ar-YE")}</div></div>)}</section>
 </main></div>;
}
