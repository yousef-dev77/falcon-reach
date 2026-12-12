import GoldPasswordInput from "@/components/gold/GoldPasswordInput";
import { FormEvent, useEffect, useState } from "react";
import { useNavigate } from "react-router-dom";
import { Gem, LogIn, ShieldCheck, Sparkles } from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/contexts/AuthContext";
import GoldLoadingScreen from "@/components/gold/GoldLoadingScreen";

export default function GoldLogin() {
  const navigate = useNavigate();
  const { user, loading: authLoading } = useAuth();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  // The protected workspace is the only place that checks Gold authorization.
  useEffect(() => {
    if (!authLoading && user) navigate("/gold/dashboard", { replace: true });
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

      // Keep the same loading screen until the auth context receives the session.
    } catch (err: any) {
      setError(err?.message === "Invalid login credentials"
        ? "البريد الإلكتروني أو كلمة المرور غير صحيحة."
        : (err?.message || "تعذر تسجيل الدخول. حاول مرة أخرى."));
      setLoading(false);
    }
  };

  if (authLoading || loading || user) return <GoldLoadingScreen />;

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
            <GoldPasswordInput
              id="gold-password"
              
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

        <div className="gold-login-footer">
          <span>بيئة مستقلة للذهب والمجوهرات</span>
        </div>
      </div>
    </div>
  );
}
