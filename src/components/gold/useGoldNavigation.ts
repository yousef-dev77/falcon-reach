import { useQuery } from "@tanstack/react-query";
import { useAuth } from "@/contexts/AuthContext";
import { useBranch } from "@/contexts/BranchContext";
import { supabase } from "@/integrations/supabase/client";

const accountingPaths=new Set(["/gold/dashboard","/gold/finance","/gold/reports","/gold/partners","/gold/prices"]);
export function useGoldNavigation(){
 const {user}=useAuth(),{activeBranch}=useBranch();
 const branch=activeBranch?.id;
 const query=useQuery({queryKey:["gold-navigation",user?.id,branch],enabled:!!user&&!!branch,retry:false,refetchInterval:30000,queryFn:async()=>{
  const {data,error}=await (supabase as any).from("gold_user_access").select("branch_id,access_role").eq("user_id",user!.id).eq("is_active",true);
  if(error)throw error;
  return (data||[]).filter((r:{branch_id:string|null})=>r.branch_id===branch||r.branch_id===null).map((r:{access_role:string})=>r.access_role) as string[];
 }});
 const roles=query.data||[];
 const canView=(path:string)=>{
  if(path==="/gold"||path==="/gold/dashboard")return true;
  if(path==="/gold/users")return roles.includes("owner");
  if(roles.includes("owner")||roles.includes("manager"))return true;
  if(roles.includes("accountant"))return accountingPaths.has(path);
  return false;
 };
 // The currently released operational write roles are owner and manager.
 // Accountants can view price history and accounts, not create price records.
 const canCreate=(path:string)=>!query.isError&&!query.isLoading&&!!branch&&
  ["/gold/sales","/gold/inventory","/gold/purchases","/gold/exchanges","/gold/prices"].includes(path)&&
  (roles.includes("owner")||roles.includes("manager"));
 return {canView,canCreate,isLoading:!!branch&&query.isLoading,isError:query.isError,hasBranch:!!branch,refetch:query.refetch};
}
