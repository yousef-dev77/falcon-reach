import {useEffect} from "react";
import {toast} from "sonner";
export default function GoldArabicValidation(){
 useEffect(()=>{
  const isGold=(el:EventTarget|null):el is HTMLInputElement|HTMLSelectElement|HTMLTextAreaElement=>
   (el instanceof HTMLInputElement||el instanceof HTMLSelectElement||el instanceof HTMLTextAreaElement)&&!!el.closest(".gold-shell,.gold-login-screen");
  const clear=(event:Event)=>{if(isGold(event.target))event.target.setCustomValidity("");};
  const invalid=(event:Event)=>{
   const el=event.target;if(!isGold(el))return;
   el.setCustomValidity("");
   const v=el.validity;
   const msg=v.valueMissing?"هذا الحقل مطلوب.":v.typeMismatch?"أدخل قيمة صحيحة، مثل بريد إلكتروني صالح.":v.tooShort?"أدخل "+el.getAttribute("minlength")+" حرفاً على الأقل.":v.tooLong?"تجاوزت الحد الأقصى لعدد الحروف.":v.rangeUnderflow?"القيمة يجب ألا تقل عن "+el.getAttribute("min")+".":v.rangeOverflow?"القيمة يجب ألا تزيد عن "+el.getAttribute("max")+".":v.stepMismatch?"أدخل قيمة بعدد المنازل العشرية المسموح.":v.badInput?"أدخل رقماً صحيحاً.":v.patternMismatch?"أدخل القيمة بالصيغة المطلوبة.":"تحقق من صحة هذا الحقل.";
   el.setCustomValidity(msg);
   toast.error(msg,{id:"gold-validation"});
  };
  document.addEventListener("invalid",invalid,true);
  document.addEventListener("input",clear,true);
  document.addEventListener("change",clear,true);
  return()=>{document.removeEventListener("invalid",invalid,true);document.removeEventListener("input",clear,true);document.removeEventListener("change",clear,true);};
 },[]);
 return null;
}
