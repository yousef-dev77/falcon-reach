import { createClient } from "@supabase/supabase-js";
import { randomBytes } from "node:crypto";

// Vercel server runtime only. The service role never enters the browser bundle.
export default async function handler(req,res) {
 res.setHeader("Cache-Control","no-store");
 res.setHeader("Content-Type","application/json");
 if(!["GET","POST"].includes(req.method))return res.status(405).json({error:"طريقة الطلب غير مدعومة."});
 const url=process.env.VITE_SUPABASE_URL||process.env.SUPABASE_URL;
 const publishable=process.env.VITE_SUPABASE_PUBLISHABLE_KEY||process.env.SUPABASE_PUBLISHABLE_KEY;
 const secret=process.env.SUPABASE_SERVICE_ROLE_KEY||process.env.SUPABASE_SECRET_KEY;
 if(!url||!publishable)return res.status(503).json({error:"خدمة إنشاء حسابات المصادقة غير مهيأة على الخادم. استخدم حساباً مؤكداً مسبقاً أو اربط مفتاح الخادم في Vercel."});
 const token=String(req.headers.authorization||"").match(/^Bearer (.+)$/i)?.[1];
 if(!token)return res.status(401).json({error:"يلزم تسجيل الدخول."});
 const opts={auth:{persistSession:false,autoRefreshToken:false}};
 const caller=createClient(url,publishable,{...opts,global:{headers:{Authorization:"Bearer "+token}}});
 const {data:identity,error:authError}=await caller.auth.getUser(token);
 if(authError||!identity.user)return res.status(401).json({error:"جلسة غير صالحة."});
 const {data:allowed,error:permissionError}=await caller.rpc("gold_is_platform_admin");
 if(permissionError||allowed!==true)return res.status(403).json({error:"صلاحية مالك البرنامج مطلوبة."});
 if(!secret)return res.status(503).json({ready:false,error:"خدمة المصادقة تحتاج إلى مفتاح خادم Supabase في Vercel."});
 const admin=createClient(url,secret,opts);
 if(req.method==="GET"){
  try{
   const {error}=await admin.auth.admin.listUsers({page:1,perPage:1});
   return error?res.status(503).json({ready:false,error:"تعذر التحقق من صلاحية مفتاح المصادقة."}):res.status(200).json({ready:true});
  }catch{return res.status(503).json({ready:false,error:"تعذر الاتصال بخدمة المصادقة."})}
 }
 let body=req.body;
 if(typeof body==="string"){try{body=JSON.parse(body)}catch{return res.status(400).json({error:"طلب غير صالح."})}}
 const {name,email,password}=body||{};
 if(typeof name!=="string"||!name.trim()||name.trim().length>120||typeof email!=="string"||email.length>254||!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)||typeof password!=="string"||password.length<12||password.length>128)return res.status(400).json({error:"تحقق من البيانات؛ كلمة المرور 12 حرفاً على الأقل."});
 try{
  // A random inaccessible initial password prevents a new auth identity from
  // signing in during provisioning. Set the selected password only after staging.
  const {data,error}=await admin.auth.admin.createUser({email:email.trim().toLowerCase(),password:randomBytes(36).toString("base64url"),email_confirm:true,user_metadata:{full_name:name.trim()}});
  if(error||!data.user)return res.status(409).json({error:"تعذر إنشاء الحساب. تحقق من عدم استخدام البريد مسبقاً."});
  const id=data.user.id;
  const {error:stageError}=await caller.rpc("gold_platform_stage_by_email",{_email:email.trim(),_name:name.trim()});
  if(stageError)return res.status(409).json({error:"لم يتم تجهيز المحل. الحساب الجديد لا يملك كلمة المرور المطلوبة؛ راجع الإدارة قبل المحاولة مجدداً."});
  const {error:passwordError}=await admin.auth.admin.updateUserById(id,{password});
  if(passwordError)return res.status(409).json({error:"تم تجهيز المحل لكن تعذر تعيين كلمة المرور. لا تسلّم بيانات الدخول."});
  return res.status(201).json({status:"staged"});
 }catch{return res.status(500).json({error:"تعذر تجهيز الحساب. راجع الإدارة."})}
}
