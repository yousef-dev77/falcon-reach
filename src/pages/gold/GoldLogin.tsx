import { FormEvent, useEffect, useState } from "react";
import { Link, useNavigate } from "react-router-dom";
import { Gem, LockKeyhole, LogIn, ShieldCheck, Sparkles } from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/contexts/AuthContext";

export default function GoldLogin() {
  const navigate = useNavigate();
  const { user, loading: authLoading } = useAuth();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [loading, setLoading] = useState(false);
  const [checking, setChecking] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let alive = true;
    if (authLoading) return;
    if (!user) {
      setChecking(false);
      return;
    }

    (async () => {
      try {
        const { data, error: accessError } = await (supabase as any).rpc("gold_has_access");
        if (accessError) throw accessError;
        if (!alive) return;
        if (data === true) {
          navigate("/gold/dashboard", { replace: true });
        } else {
          setError("هذا الحساب لا يملك صلاحية الدخول إلى Falcon Gold. اطلب من مدير النظام تفعيل صلاحية الذهب.");
        }
      } catch (err: any) {
        if (alive) {
          setError("تعذر التحقق من صلاحية نظام الذهب. تأكد من تطبيق ترحيل قاعدة البيانات الخاص بـ Falcon Gold.");
          console.error("Falcon Gold access check failed:", err);
        }
      } finally {
        if (alive) setChecking(false);
      }
    })();

    return () => {
      alive = false;
    };
  }, [user, authLoading, navigate]);

  const handleSubmit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (loading) return;
    setLoading(true);
    setError(null);

    try {
      const { error: signInError } = await supabase.auth.signInWithPassword({
        email: email.trim(),
        password,
      });
      if (signInError) throw signInError;

      const { data, error: accessError } = await (supabase as any).rpc("gold_has_access");
      if (accessError) throw accessError;
      if (data !== true) {
        setError("تم التحقق من الحساب، لكن لا توجد له صلاحية دخول إلى نظام الذهب. اطلب من المدير إضافتك إلى مستخدمي Falcon Gold.");
        return;
      }
      navigate("/gold/dashboard", { replace: true });
    } catch (err: any) {
      setError(err?.message === "Invalid login credentials"
        ? "البريد الإلكتروني أو كلمة المرور غير صحيحة."
        : (err?.message || "تعذر تسجيل الدخول. حاول مرة أخرى."));
    } finally {
      setLoading(false);
    }
  };

  const handleSignOut = async () => {
    await supabase.auth.signOut();
    setError(null);
    setPassword("");
  };

  if (authLoading || (user && checking)) {
    return (
      <div className="gold-login-screen" dir="rtl">
        <div className="gold-login-loading">
          <div className="gold-login-spinner" />
          <p>جارٍ التحقق من صلاحية الدخول...</p>
        </div>
      </div>
    );
  }

  return (
    <div className="gold-login-screen" dir="rtl">
      <div className="gold-login-glow gold-login-glow-one" />
      <div className="gold-login-glow gold-login-glow-two" />
      <div className="gold-login-card">
        <div className="gold-login-brand">
          <div className="gold-login-mark"><Gem size={31} strokeWidth={1.7} /></div>
          <div>
            <div className="gold-login-name">FALCON <span>GOLD</span></div>
            <div className="gold-login-subtitle">نظام إدارة الذهب والمجوهرات</div>
          </div>
        </div>

        <div className="gold-login-heading">
          <div className="gold-login-eyebrow"><Sparkles size={14} /> مساحة عمل متخصصة</div>
          <h1>مرحباً بعودتك</h1>
          <p>سجّل الدخول لإدارة الذهب والمخزون والمبيعات والحسابات.</p>
        </div>

        {error && (
          <div className="gold-login-error" role="alert">
            <ShieldCheck size={18} />
            <span>{error}</span>
          </div>
        )}

        {user ? (
          <div className="gold-login-signed-in">
            <div className="gold-login-user-icon"><LockKeyhole size={22} /></div>
            <div className="gold-login-signed-text">
              <strong>أنت مسجل الدخول بالفعل</strong>
              <span>{user.email}</span>
            </div>
            <button type="button" className="gold-login-secondary" onClick={handleSignOut}>
              استخدام حساب آخر
            </button>
          </div>
        ) : (
          <form onSubmit={handleSubmit} className="gold-login-form">
            <label htmlFor="gold-email">البريد الإلكتروني</label>
            <input
              id="gold-email"
              type="email"
              autoComplete="username"
              value={email}
              onChange={(event) => setEmail(event.target.value)}
              placeholder="name@example.com"
              dir="ltr"
              required
              disabled={loading}
            />
            <label htmlFor="gold-password">كلمة المرور</label>
            <input
              id="gold-password"
              type="password"
              autoComplete="current-password"
              value={password}
              onChange={(event) => setPassword(event.target.value)}
              placeholder="••••••••"
              dir="ltr"
              required
              disabled={loading}
            />
            <button type="submit" className="gold-login-submit" disabled={loading}>
              {loading ? <span className="gold-login-button-spinner" /> : <LogIn size={18} />}
              {loading ? "جارٍ تسجيل الدخول..." : "الدخول إلى Falcon Gold"}
            </button>
          </form>
        )}

        <div className="gold-login-footer">
          <span>بيئة مستقلة للذهب والمجوهرات</span>
          <Link to="/auth">العودة إلى Falcon ERP</Link>
        </div>
      </div>
    </div>
  );
}
