import {useState, type InputHTMLAttributes} from "react";
import {Eye,EyeOff} from "lucide-react";
export default function GoldPasswordInput(props:InputHTMLAttributes<HTMLInputElement>){
 const [visible,setVisible]=useState(false);
 return <div className="relative min-w-0" dir={props.dir}><input {...props} type={visible?"text":"password"} style={{...props.style,width:"100%",paddingInlineEnd:42}}/><button type="button" aria-label={visible?"إخفاء كلمة المرور":"إظهار كلمة المرور"} title={visible?"إخفاء كلمة المرور":"إظهار كلمة المرور"} aria-pressed={visible} disabled={props.disabled} className="absolute top-1/2 -translate-y-1/2 gold-muted p-2" style={{insetInlineEnd:4}} onClick={()=>setVisible(v=>!v)}>{visible?<EyeOff size={19}/>:<Eye size={19}/>}</button></div>;
}
