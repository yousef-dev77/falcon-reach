import { useState, type FormEvent } from "react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { Navigate, useNavigate, useLocation } from "react-router-dom";
import { ShieldCheck, Store, Users, UserPlus, LogOut, RefreshCw, Loader2 } from "lucide-react";
import { useAuth } from "@/contexts/AuthContext";
import { supabase } from "@/integrations/supabase/client";
import GoldLoadingScreen from "@/components/gold/GoldLoadingScreen";
import "@/components/gold/gold-theme.css";

type Shop={id:string;name:string;status:string;created_at:string;branch_count:number;owner_count:number;owner_email:string|null};
const statuses:Record<string,string>={legacy:"المحل الحالي",active:"نشط",staged:"بانتظار التفعيل",suspended:"موقوف"};
export default function GoldPlatformAdmin(){
 const {user,session,loading}=useAuth(), nav=useNavigate(),loc=useLocation(),qc=useQueryClient();
 const [email,setEmail]=useState(""),[password,setPassword]=useState(""),[busy,setBusy]=useState(false),[error,setError]=useState("");
 const [shopName,setShopName]=useState(""),[ownerEmail,setOwnerEmail]=useState(""),[ownerPassword,setOwnerPassword]=useState(""),[existing,setExisting]=useState(false);
 const [notice,setNotice]=useState("");
 const access=useQuery({queryKey:["gold-platform-admin",user?.id],enabled:!!user?.id,staleTime:0,retry:false,queryFn:async()=>{
  const {data,error}=await (supabase as any).rpc("gold_is_platform_admin");if(error)throw error;return data===true;
 }});
 const shops=useQuery({queryKey:["gold-platform-shops",user?.id],enabled:access.data===true,retry:false,queryFn:async()=>{
  const {data,error}=await (supabase as any).rpc("gold_platform_shops");if(error)throw error;return (data||[]) as Shop[];
 }});
 const create=useMutation({mutationFn:async()=>{
  if(existing){const {error}=await (supabase as any).rpc("gold_platform_stage_by_email",{_email:ownerEmail.trim(),_name:shopName.trim()});if(error)throw error;return;}
  if(!session?.access_token)throw new Error("أعد تسجيل الدخول.");
  const response=await fetch("/api/gold-platform-create-shop",{method:"POST",headers:{"Content-Type":"application/json",Authorization:"Bearer "+session.access_token},body:JSON.stringify({name:shopName.trim(),email:ownerEmail.trim(),password:ownerPassword})});
  const result=await response.json().catch(()=>({error:"خدمة إنشاء الحساب غير متاحة في هذا النشر."}));
  if(!response.ok)throw new Error(result.error||"تعذر إنشاء الحساب.");
 },onSuccess:()=>{setNotice("تم تجهيز محل مستقل. الحساب بانتظار اعتماد التفعيل؛ لا تسلّم بياناته للعميل بعد.");setShopName("");setOwnerEmail("");setOwnerPassword("");qc.invalidateQueries({queryKey:["gold-platform-shops"]});},onError:(e:any)=>setNotice(e?.message||"تعذر تجهيز المحل." )});
 async function login(e:FormEvent){e.preventDefault();setBusy(true);setError("");try{const {error}=await supabase.auth.signInWithPassword({email:email.trim(),password});if(error)throw error;setPassword("");}catch{setError("تعذر تسجيل الدخول. تحقق من البريد وكلمة المرور.");}finally{setBusy(false);}}
 async function logout(){setBusy(true);setError("");try{const {error}=await supabase.auth.signOut();if(error)throw error;nav("/admin/login",{replace:true});}catch{setError("تعذر تسجيل الخروج.");}finally{setBusy(false);}}
 if(loading||busy||(user&&access.isLoading))return <GoldLoadingScreen/>;
 if(!user){if(loc.pathname!=="/admin/login")return <Navigate to="/admin/login" replace/>;return <div className="gold-login-screen" dir="rtl"><div className="gold-login-card">
 <div className="gold-login-brand"><div className="gold-login-mark"><ShieldCheck size={29}/></div><div><div className="gold-login-name">FALCON <span>ADMIN</span></div><div className="gold-login-subtitle">إدارة منصة الذهب</div></div></div>
 <div className="gold-login-heading"><h1>دخول مالك البرنامج</h1><p>هذه الصفحة للإدارة المركزية فقط.</p></div>
 <form className="gold-login-form" onSubmit={login}><label htmlFor="admin-email">البريد الإلكتروني</label><input id="admin-email" type="email" dir="ltr" autoComplete="username" required value={email} onChange={e=>setEmail(e.target.value)}/><label htmlFor="admin-password">كلمة المرور</label><input id="admin-password" type="password" dir="ltr" autoComplete="current-password" required value={password} onChange={e=>setPassword(e.target.value)}/>{error&&<p className="gold-login-error" role="alert">{error}</p>}<button className="gold-login-submit">دخول لوحة الإدارة</button></form></div></div>}
 if(access.data!==true)return <div className="gold-login-screen" dir="rtl"><div className="gold-login-card space-y-4"><ShieldCheck size={30} className="text-[#d7b66f]"/><h1 className="text-xl font-bold">{access.isError?"تعذر التحقق من الصلاحية":"هذا الحساب ليس مديراً للمنصة"}</h1><p className="text-sm text-[#aaa69b]">استخدم حساب مالك البرنامج المصرح له.</p>{error&&<p role="alert">{error}</p>}{access.isError&&<button className="gold-login-submit" onClick={()=>access.refetch()}>إعادة المحاولة</button>}<button className="gold-login-secondary" onClick={logout}>استخدام حساب آخر</button></div></div>;
 if(loc.pathname==="/admin/login"||loc.pathname==="/admin")return <Navigate to="/admin/shops" replace/>;
 const rows=shops.data||[];
 return <div className="gold-shell min-h-screen" data-gold-theme="dark" dir="rtl"><header className="border-b px-5 py-4 flex items-center justify-between gap-3" style={{borderColor:"var(--gold-border)"}}><div className="flex items-center gap-3"><div className="gold-brand-mark"><ShieldCheck size={24}/></div><div><div className="gold-brand-name">FALCON <span>ADMIN</span></div><div className="gold-muted text-xs">مالك البرنامج</div></div></div><button className="gold-secondary-button" onClick={logout}><LogOut size={16}/> خروج</button></header><main className="max-w-6xl mx-auto p-4 sm:p-7 space-y-5">
 <div><h1 className="text-2xl font-extrabold">إدارة المحلات</h1><p className="gold-muted text-sm mt-1">إدارة مساحات العمل المستقلة دون الاطلاع على فواتيرها أو أرصدتها من هذه اللوحة.</p></div>
 <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">{[["المحلات",rows.length],["المفعلة",rows.filter(x=>["legacy","active"].includes(x.status)).length],["بانتظار التفعيل",rows.filter(x=>x.status==="staged").length],["الموقوفة",rows.filter(x=>x.status==="suspended").length]].map(([label,value])=><section key={String(label)} className="gold-panel p-4"><div className="text-xs gold-muted">{label}</div><div className="text-2xl font-bold mt-2">{shops.isLoading?"—":value}</div></section>)}</div>
 <section className="gold-panel p-5 space-y-4"><h2 className="font-bold flex items-center gap-2"><UserPlus size={20} className="gold-accent"/> إضافة محل مستقل</h2><p className="text-xs gold-muted">التجهيز الإداري لا يفعّل دخول العميل بعد. يتطلب اعتماد العزل الأمني قبل التفعيل.</p><form className="grid sm:grid-cols-2 gap-3" onSubmit={e=>{e.preventDefault();setNotice("");create.mutate();}}>
 <label className="gold-field">اسم المحل<input className="gold-form-input" required maxLength={120} value={shopName} onChange={e=>setShopName(e.target.value)}/></label><label className="gold-field">البريد الإلكتروني للمالك<input className="gold-form-input" type="email" dir="ltr" required value={ownerEmail} onChange={e=>setOwnerEmail(e.target.value)} autoComplete="off"/></label>
 <label className="flex items-center gap-2 text-sm sm:col-span-2"><input type="checkbox" checked={existing} onChange={e=>{setExisting(e.target.checked);setOwnerPassword("");}}/> الحساب موجود ومؤكد مسبقاً في المصادقة</label>
 {!existing&&<label className="gold-field">كلمة المرور المؤقتة<input className="gold-form-input" type="password" dir="ltr" required minLength={12} maxLength={128} autoComplete="new-password" value={ownerPassword} onChange={e=>setOwnerPassword(e.target.value)}/><small className="gold-muted">12 حرفاً على الأقل؛ لا تحفظ في سجل المحلات.</small></label>}
 <div className="sm:col-span-2"><button type="submit" className="gold-primary-button" disabled={create.isPending}>{create.isPending?<Loader2 className="animate-spin" size={16}/>:<UserPlus size={16}/>} تجهيز المحل</button></div></form>{notice&&<p role="status" className="text-sm gold-accent">{notice}</p>}</section>
 <section className="gold-panel overflow-hidden"><div className="flex items-center justify-between p-4"><h2 className="font-bold flex items-center gap-2"><Store size={18}/> المحلات المسجلة</h2><button className="gold-secondary-button" onClick={()=>shops.refetch()}><RefreshCw size={15}/> تحديث</button></div>{shops.isError?<p className="text-red-400 p-4">تعذر تحميل سجل المحلات.</p>:shops.isLoading?<p className="gold-muted p-4">جارٍ التحميل...</p>:rows.length===0?<p className="gold-muted p-4">لا توجد محلات مسجلة.</p>:<div className="divide-y" style={{borderColor:"var(--gold-border)"}}>{rows.map(s=><div key={s.id} className="p-4 flex flex-wrap justify-between items-center gap-3"><div><div className="font-bold">{s.name}</div><div className="text-xs gold-muted mt-1" dir="ltr">{s.owner_email||"—"}</div><div className="text-xs gold-muted mt-1 flex gap-2"><Users size={13}/> {s.branch_count} فرع · {s.owner_count} مالك</div></div><span className="text-xs gold-accent rounded-full border px-3 py-1" style={{borderColor:"var(--gold-border)"}}>{statuses[s.status]||s.status}</span></div>)}</div>}</section>
 </main></div>;
}
