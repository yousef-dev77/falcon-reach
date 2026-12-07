import { ReactNode, useEffect, useState } from "react";
import { Link, useNavigate } from "react-router-dom";
import { AlertTriangle, ArrowRight, Gem, ShieldX } from "lucide-react";
import { useAuth } from "@/contexts/AuthContext";
import { supabase } from "@/integrations/supabase/client";

type AccessState = "checking" | "allowed" | "denied" | "error";

export default function GoldProtectedRoute({ children }: { children: ReactNode }) {
  const { user, loading } = useAuth();
  const navigate = useNavigate();
  const [state, setState] = useState<AccessState>("checking");

  useEffect(() => {
    let alive = true;
    if (loading) return;
    if (!user) {
      navigate("/gold/login", { replace: true });
      return;
    }

    setState("checking");
    (async () => {
      try {
        const { data, error } = await (supabase as any).rpc("gold_has_access");
        if (error) throw error;
        if (alive) setState(data === true ? "allowed" : "denied");
      } catch (error) {
        console.error("Falcon Gold authorization error:", error);
        if (alive) setState("error");
      }
    })();

    return () => {
      alive = false;
    };
  }, [user, loading, navigate]);

  if (loading || state === "checking") {
    return (
      <div className="min-h-screen flex items-center justify-center bg-background" dir="rtl">
        <div className="text-center space-y-3">
          <div className="mx-auto h-9 w-9 rounded-full border-4 border-amber-500 border-t-transparent animate-spin" />
          <p className="text-sm text-muted-foreground">جارٍ التحقق من صلاحية Falcon Gold...</p>
        </div>
      </div>
    );
  }

  if (!user) return null;
  if (state !== "allowed") {
    const isError = state === "error";
    return (
      <div className="min-h-screen flex items-center justify-center bg-background p-4" dir="rtl">
        <div className="w-full max-w-lg rounded-2xl border bg-card p-7 text-center shadow-sm space-y-4">
          <div className="mx-auto flex h-14 w-14 items-center justify-center rounded-full bg-amber-500/10 text-amber-600">
            {isError ? <AlertTriangle size={27} /> : <ShieldX size={27} />}
          </div>
          <div className="flex items-center justify-center gap-2 text-xl font-bold">
            <Gem className="text-amber-600" size={22} />
            {isError ? "تعذر التحقق من الصلاحيات" : "لا تملك صلاحية الدخول"}
          </div>
          <p className="text-sm text-muted-foreground leading-7">
            {isError
              ? "تعذر الاتصال بخدمة صلاحيات الذهب. تأكد من تطبيق ترحيلات قاعدة البيانات أولاً."
              : "حسابك غير مضاف إلى مستخدمي نظام الذهب. اطلب من مدير النظام منحك الصلاحية المناسبة."}
          </p>
          <div className="flex flex-wrap justify-center gap-2">
            <Link to="/gold/login" className="inline-flex items-center gap-2 rounded-lg bg-amber-600 px-4 py-2.5 text-sm font-semibold text-white hover:bg-amber-700">
              العودة إلى دخول الذهب
            </Link>
            <Link to="/auth" className="inline-flex items-center gap-2 rounded-lg border px-4 py-2.5 text-sm font-semibold hover:bg-muted">
              <ArrowRight size={16} /> Falcon ERP
            </Link>
          </div>
        </div>
      </div>
    );
  }

  return <>{children}</>;
}
