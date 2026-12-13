import { createClient } from "@supabase/supabase-js";
import { randomBytes } from "node:crypto";

export default async function handler(req,res) {
 res.setHeader("Cache-Control","no-store");
 if(req.method!=="POST")return res.status(405).json({error:"طريقة الطلب غير مدعومة"});
 const url=process.env.VITE_SUPABASE_URL||process.env.SUPABASE_URL;
 const key=process.env.VITE_SUPABASE_PUBLISHABLE_KEY||process.env.SUPABASE_PUBLISHABLE_KEY;
 const secret=process.env.SUPABASE_SERVICE_ROLE_KEY||process.env.SUPABASE_SECRET_KEY;
 if(!url||!key||!secret)return res.status(503).json({error:"خدمة إنشاء المستخدمين غير مهيأة"});
 const token=String(req.headers.authorization||"").match(/^Bearer (.+)$/i)?.[1];
 if(!token)return res.status(401).json({error:"يلزم تسجيل الدخول"});
 let body=req.body;
 if(typeof body==="string"){try{body=JSON.parse(body)}catch{return res.status(400).json({error:"طلب غير صالح"})}}
 const {tenant,branch,role,name,email,password}=body||{};
 const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
 if(typeof tenant!=="string"||!uuid.test(tenant)||typeof branch!=="string"||!uuid.test(branch)||!["manager","accountant"].includes(role)||typeof name!=="string"||!name.trim()||name.trim().length>120||typeof email!=="string"||email.length>254||!/^\S+@[^\s@]+\.[^\s@]+$/.test(email)||typeof password!=="string"||password.length<12||password.length>128)return res.status(400).json({error:"تحقق من البيانات. كلمة المرور 12 حرفاً على الأقل"});
 const opts={auth:{persistSession:false,autoRefreshToken:false}};
 try{
  const caller=createClient(url,key,{...opts,global:{headers:{Authorization:"Bearer "+token}}});
  const {data:identity,error:authError}=await caller.auth.getUser(token);
  if(authError||!identity.user)return res.status(401).json({error:"جلسة غير صالحة"});
  const {data:branches,error:permissionError}=await caller.rpc("gold_staff_branches",{_tenant:tenant});
  if(permissionError||!Array.isArray(branches)||!branches.some(b=>b.id===branch))return res.status(403).json({error:"الفرع غير متاح لإدارة المستخدمين"});
  const admin=createClient(url,secret,opts);
  const {data,error}=await admin.auth.admin.createUser({email:email.trim().toLowerCase(),password:randomBytes(36).toString("base64url"),email_confirm:true,user_metadata:{full_name:name.trim()}});
  if(error||!data.user)return res.status(409).json({error:"تعذر إنشاء الحساب الجديد. تحقق من عدم استخدام البريد مسبقاً"});
  const {error:enrollError}=await admin.rpc("gold_staff_enroll",{_actor:identity.user.id,_tenant:tenant,_user:data.user.id,_branch:branch,_role:role});
  if(enrollError)return res.status(409).json({error:"تعذر ربط الحساب الجديد. لم يُمنح وصول تشغيلي عبر هذا الطلب؛ راجع الإدارة قبل إعادة المحاولة"});
  const {error:passwordError}=await admin.auth.admin.updateUserById(data.user.id,{password});
  if(passwordError)return res.status(409).json({error:"تم ربط الموظف بحالة موقوفة، لكن تعذر تعيين كلمة المرور. غيّر كلمة مروره من قائمة المستخدمين قبل التفعيل."});
  return res.status(201).json({status:"inactive"});
 }catch{return res.status(503).json({error:"تعذر إكمال إنشاء المستخدم. تحقق من سجل المستخدمين قبل إعادة المحاولة"})}
}
