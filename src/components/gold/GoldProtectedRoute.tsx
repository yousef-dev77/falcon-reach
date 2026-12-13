import { ReactNode, useEffect, useState } from "react";
import { Navigate } from "react-router-dom";
import { AlertTriangle, Gem, ShieldX } from "lucide-react";
import { useAuth } from "@/contexts/AuthContext";
import { useBranch } from "@/contexts/BranchContext";
import { supabase } from "@/integrations/supabase/client";
import GoldLoadingScreen from "./GoldLoadingScreen";

type AccessState = "checking" | "allowed" | "denied" | "error";

export default function GoldProtectedRoute({ children }: { children: ReactNode }) {
  const { user, loading } = useAuth();
  const userId = user?.id;
  const { activeBranch, userBranches, isLoading: branchesLoading, setActiveBranch, clearSession } = useBranch();
  const [access, setAccess] = useState<{userId:string;state:AccessState}|null>(null);
  const [attempt,setAttempt] = useState(0);
  const [signingOut,setSigningOut] = useState(false);
  const [signOutError,setSignOutError] = useState("");
  const state = access?.userId === userId ? access?.state : "checking";

  useEffect(() => {
    if (loading || !userId) return;
    let alive = true;
    setAccess({userId,state:"checking"});
    const verify = async () => {
      try {
        const { data, error } = await (supabase as any).rpc("gold_has_access");
        if (error) throw error;
        if (alive) setAccess({userId,state:data === true ? "allowed" : "denied"});
      } catch (error) {
        console.error("Falcon Gold authorization error:", error);
        if (alive) setAccess({userId,state:"error"});
      }
    };
    void verify();
    const timer = window.setInterval(verify, 60000);
    const focus = () => { if (document.visibilityState === "visible") void verify(); };
    document.addEventListener("visibilitychange", focus);
    return () => { alive = false; window.clearInterval(timer); document.removeEventListener("visibilitychange",focus); };
  }, [userId, loading, attempt]);

  useEffect(() => {
    if (state === "allowed" && !branchesLoading && !activeBranch && userBranches.length === 1) {
      setActiveBranch(userBranches[0]);
    }
  }, [state, branchesLoading, activeBranch, userBranches, setActiveBranch]);

  async function signOut() {
    setSigningOut(true);
    setSignOutError("");
    const {error} = await supabase.auth.signOut();
    if (error) {
      setSignOutError("تعذر تسجيل الخروج. حاول مرة أخرى.");
      setSigningOut(false);
      return;
    }
    clearSession();
    setSigningOut(false);
  }

  if (loading || signingOut) return <GoldLoadingScreen />;
  if (!userId) return <Navigate to="/gold/login" replace />;
  if (!state || state === "checking") return <GoldLoadingScreen />;

  if (state !== "allowed") {
    const isError = state === "error";
    return (
      <div className="gold-login-screen" dir="rtl">
        <div className="gold-login-card text-center space-y-4">
          <div className="gold-login-mark mx-auto">{isError ? <AlertTriangle size={27}/> : <ShieldX size={27}/>}</div>
          <h1 className="text-xl font-bold text-[#f5f0e4] flex justify-center items-center gap-2">
            <Gem size={22} className="text-[#d7b66f]"/>
            {isError ? "تعذر التحقق من الصلاحيات" : "لا تملك صلاحية الدخول"}
          </h1>
          <p className="text-sm text-[#c9c3b5] leading-7">{isError ? "تعذر الاتصال بخدمة صلاحيات الذهب. حاول مرة أخرى." : "حسابك غير مفعل أو انتهى اشتراك المحل أو تم إيقافه. تواصل مع إدارة البرنامج."}</p>
          {signOutError && <p role="alert" className="gold-login-error">{signOutError}</p>}
          {isError && <button type="button" className="gold-login-submit" onClick={()=>setAttempt(n=>n+1)}>إعادة المحاولة</button>}
          <button type="button" className="gold-login-secondary" onClick={signOut}>استخدام حساب آخر</button>
        </div>
      </div>
    );
  }

  // Do not mount the dashboard before the initial branch selection is ready.
  // A refresh with an already selected branch does not interrupt the workspace.
  if (!activeBranch && (branchesLoading || userBranches.length === 1)) return <GoldLoadingScreen />;
  return <>{children}</>;
}
