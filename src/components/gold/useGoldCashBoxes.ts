import {useQuery} from "@tanstack/react-query";
import {supabase} from "@/integrations/supabase/client";
import {useGoldSetup} from "@/pages/gold/GoldSetup";
export type GoldCashBox={id:string;name:string;is_active:boolean};
export function useGoldCashBoxes(branch?:string){
 const setup=useGoldSetup(branch);
 const query=useQuery({queryKey:["gold-cash-boxes",branch],enabled:!!branch,queryFn:async()=>{
  const {data,error}=await (supabase as any).from("cash_boxes").select("id,name,is_active").eq("branch_id",branch).order("name");
  if(error)throw error;
  return (data||[]) as GoldCashBox[];
 }});
 const active=(query.data||[]).filter(b=>b.is_active);
 const defaultId=active.length===1?active[0].id:active.find(b=>b.id===setup.data?.default_cash_box_id)?.id||"";
 return {query,active,defaultId,configuredDefault:setup.data?.default_cash_box_id};
}
