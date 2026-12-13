import {useQuery} from "@tanstack/react-query";
import {supabase} from "@/integrations/supabase/client";
type Setup={id:string;shop_name:string;reporting_currency:string;default_cash_box_id:string};
export function useGoldSetup(branch?:string){
 return useQuery({queryKey:["gold-shop-setup",branch],enabled:!!branch,queryFn:async()=>{
  const {data,error}=await (supabase as any).from("gold_shop_settings").select("id,shop_name,reporting_currency,default_cash_box_id").eq("branch_id",branch).maybeSingle();
  if(error)throw error;return data as Setup|null;
 }});
}
