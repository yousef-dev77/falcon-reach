import { Gem } from "lucide-react";
import "./gold-theme.css";

export default function GoldLoadingScreen() {
  return (
    <div className="gold-login-screen" dir="rtl" role="status" aria-live="polite" aria-busy="true">
      <div className="gold-login-glow gold-login-glow-one" />
      <div className="gold-login-glow gold-login-glow-two" />
      <div className="gold-login-loading relative">
        <div className="gold-login-mark"><Gem size={31} strokeWidth={1.7} /></div>
        <div className="gold-login-name">FALCON <span>GOLD</span></div>
        <div className="gold-login-spinner" />
        <p>جارٍ تجهيز مساحة عملك...</p>
      </div>
    </div>
  );
}
