import { createClient } from "@supabase/supabase-js";
export default async function handler(req,res){
 res.setHeader("Cache-Control","no-store");
 if(req.method!=="POST")return res.status(405).json({error:"طريقة الطلب غير مدعومة"});
 const url=process.env.VITE_SUPABASE_URL||process.env.SUPABASE_URL;
 const key=process.env.VITE_SUPABASE_PUBLISHABLE_KEY||process.env.SUPABASE_PUBLISHABLE_KEY;
 const secret=process.env.SUPABASE_SERVICE_ROLE_KEY||process.env.SUPABASE_SECRET_KEY;
 const token=String(req.headers.authorization||"").match(/^Bearer (.+)$/i)?.[1];
 if(!token)return res.status(401).json({error:"يلزم تسجيل الدخول"});
 if(!url||!key||!secret)return res.status(503).json({error:"خدمة المصادقة غير مهيأة"});
 let body=req.body;
 if(typeof body==="string"){try{body=JSON.parse(body)}catch{return res.status(400).json({error:"طلب غير صالح"})}}
 const {tenant,user,password}=body||{};
 const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
 if(typeof tenant!=="string"||!uuid.test(tenant)||typeof user!=="string"||!uuid.test(user)||typeof password!=="string"||password.length<12||password.length>128)return res.status(400).json({error:"تحقق من البيانات وكلمة المرور"});
 const opts={auth:{persistSession:false,autoRefreshToken:false}};
 try{
  const caller=createClient(url,key,{...opts,global:{headers:{Authorization:"Bearer "+token}}});
  const {data,error}=await caller.auth.getUser(token);
  if(error||!data.user)return res.status(401).json({error:"جلسة غير صالحة"});
  const admin=createClient(url,secret,opts);
  const {error:denied}=await admin.rpc("gold_staff_reset_authorize",{_actor:data.user.id,_tenant:tenant,_user:user});
  if(denied)return res.status(403).json({error:"أوقف الموظف أولاً وتحقق من صلاحيات الإدارة"});
  const {error:resetError}=await admin.auth.admin.updateUserById(user,{password});
  if(resetError)return res.status(409).json({error:"تعذر تغيير كلمة المرور؛ اترك الحساب موقوفاً"});
  return res.status(200).json({status:"password_changed"});
 }catch{return res.status(503).json({error:"تعذر إكمال العملية؛ تحقق قبل إعادة تفعيل الحساب"})}
}
