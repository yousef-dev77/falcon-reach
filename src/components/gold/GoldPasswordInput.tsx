import {useState, type InputHTMLAttributes} from "react";
import {Eye,EyeOff} from "lucide-react";
export default function GoldPasswordInput(props:InputHTMLAttributes<HTMLInputElement>){
 const [visible,setVisible]=useState(false);
 return <div className="relative min-w-0" dir={props.dir}><input {...props} type={visible?"text":"password"} style={{...props.style,width:"100%",paddingInlineEnd:48}}/><button type="button" aria-label={visible?"إخفاء كلمة المرور":"إظهار كلمة المرور"} title={visible?"إخفاء كلمة المرور":"إظهار كلمة المرور"} aria-pressed={visible} disabled={props.disabled} className="absolute top-1/2 -translate-y-1/2 inline-flex items-center justify-center rounded-md cursor-pointer focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-amber-500 disabled:opacity-50 disabled:cursor-not-allowed" style={{insetInlineEnd:5,width:34,height:34,background:"#e9d4a6",color:"#35270e",border:"1px solid #b58b3d"}} onClick={()=>setVisible(v=>!v)}>{visible?<EyeOff size={21} strokeWidth={2.2}/>:<Eye size={21} strokeWidth={2.2}/>}</button></div>;
}
