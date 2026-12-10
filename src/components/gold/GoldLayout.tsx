import { ReactNode, useEffect, useState } from "react";
import { NavLink, useNavigate } from "react-router-dom";
import {
  ArrowLeftRight, BarChart3, Building2, CalendarDays, ChevronDown,
  CircleDollarSign, Gem, Hammer, LayoutDashboard, LogOut, Menu,
  Moon, Package, Receipt, Scale, Settings, ShoppingCart, Sun,
  Tags, Users, Wrench, X
} from "lucide-react";
import { useAuth } from "@/contexts/AuthContext";
import { useBranch } from "@/contexts/BranchContext";
import { supabase } from "@/integrations/supabase/client";
import { useGoldSetup } from "@/pages/gold/GoldSetup";
import "./gold-theme.css";
import { useGoldNavigation } from "./useGoldNavigation";

interface GoldLayoutProps {
  children: ReactNode;
}

const NAV_GROUPS = [
  {
    title: "الرئيسية",
    items: [
      { title: "لوحة التحكم", path: "/gold/dashboard", icon: LayoutDashboard },
    ],
  },
  {
    title: "إدارة الذهب",
    items: [
      { title: "الأصناف والقطع", path: "/gold/inventory", icon: Gem },
      { title: "الأماكن والخزائن", path: "/gold/locations", icon: Building2 },
      { title: "أسعار الذهب", path: "/gold/prices", icon: CircleDollarSign },
      { title: "حركة المخزون والجرد", path: "/gold/stock", icon: Scale },
    ],
  },
  {
    title: "العمليات",
    items: [
      { title: "مبيعات الذهب", path: "/gold/sales", icon: ShoppingCart },
      { title: "شراء الذهب والكسر", path: "/gold/purchases", icon: Receipt },
      { title: "الاستبدال والمقايضة", path: "/gold/exchanges", icon: ArrowLeftRight },
      { title: "أوامر الورش", path: "/gold/workshops", icon: Hammer },
      { title: "صهر الذهب", path: "/gold/melting", icon: Gem },
      { title: "الحجوزات والعربون", path: "/gold/reservations", icon: CalendarDays },
      { title: "الصيانة والتفصيل", path: "/gold/repairs", icon: Wrench },
    ],
  },
  {
    title: "الإدارة والتقارير",
    items: [
      { title: "العملاء والموردون", path: "/gold/partners", icon: Users },
      { title: "أموالي وأرباحي", path: "/gold/finance", icon: BarChart3 },
      { title: "إعدادات المحل", path: "/gold/settings", icon: Settings },
      { title: "إدارة المستخدمين", path: "/gold/users", icon: Users },
    ],
  },
];

export default function GoldLayout({ children }: GoldLayoutProps) {
  const navigate = useNavigate();
  const {canView}=useGoldNavigation();
  const { user } = useAuth();
  const { activeBranch, userBranches, setActiveBranch, isLoading: branchesLoading, clearSession } = useBranch();
  const shop = useGoldSetup(activeBranch?.id);
  const shopName = shop.data?.shop_name || activeBranch?.name;
  const singleBranch = !branchesLoading && userBranches.length === 1 && activeBranch?.id === userBranches[0].id;
  const [mobileOpen, setMobileOpen] = useState(false);
  const [theme, setTheme] = useState<"light" | "dark">(() => {
    if (typeof window === "undefined") return "light";
    return localStorage.getItem("falcon_gold_theme") === "dark" ? "dark" : "light";
  });

  useEffect(() => {
    localStorage.setItem("falcon_gold_theme", theme);
  }, [theme]);

  const handleSignOut = async () => {
    await supabase.auth.signOut();
    clearSession();
    navigate("/gold/login", { replace: true });
  };

  return (
    <div className="gold-shell" data-gold-theme={theme}>
      {mobileOpen && (
        <button
          type="button"
          aria-label="إغلاق القائمة"
          className="gold-mobile-overlay"
          onClick={() => setMobileOpen(false)}
        />
      )}

      <aside className={"gold-sidebar" + (mobileOpen ? " is-open" : "")}>
        <div className="gold-brand">
          <div className="gold-brand-mark"><Gem size={25} /></div>
          <div>
            <div className="gold-brand-name">FALCON <span>GOLD</span></div>
            <div className="gold-brand-caption break-words" title={shopName}>{shopName || "نظام الذهب والمجوهرات"}</div>
          </div>
          <button
            type="button"
            aria-label="إغلاق القائمة"
            className="gold-icon-button gold-sidebar-close"
            onClick={() => setMobileOpen(false)}
          >
            <X size={17} />
          </button>
        </div>

        <nav className="gold-nav" aria-label="القائمة الرئيسية لنظام الذهب">
          {NAV_GROUPS.filter(group=>group.items.some(item=>canView(item.path))).map((group) => (
            <div className="gold-nav-group" key={group.title}>
              <div className="gold-nav-heading">{group.title}</div>
              {group.items.filter(item=>canView(item.path)).map((item) => (
                <NavLink
                  key={item.path}
                  to={item.path}
                  onClick={() => setMobileOpen(false)}
                  className={({ isActive }) => "gold-nav-link" + (isActive ? " active" : "")}
                >
                  <item.icon size={17} strokeWidth={1.8} />
                  <span>{item.title}</span>
                </NavLink>
              ))}
            </div>
          ))}
        </nav>

        <div className="gold-sidebar-footer">
          <div>FALCON GOLD</div>
          <div>إدارة دقيقة لكل جرام ولكل قطعة</div>
        </div>
      </aside>

      <div className="gold-main">
        <header className="gold-topbar">
          <button
            type="button"
            aria-label="فتح القائمة"
            className="gold-icon-button gold-mobile-toggle"
            onClick={() => setMobileOpen(true)}
          >
            <Menu size={19} />
          </button>

          <div className="min-w-0 flex-1">
            <div className="flex min-w-0 items-center gap-2">
              {singleBranch && <Building2 size={17} className="gold-accent shrink-0" aria-hidden="true" />}
              <div className="gold-topbar-title truncate" title={shopName}>{shopName || "نظام الذهب والمجوهرات"}</div>
            </div>
            <div className="gold-topbar-subtitle">إدارة المخزون والتسعير والمبيعات والحسابات الوزنية</div>
          </div>

          <div className="gold-topbar-actions shrink-0">
            {branchesLoading ? (
              <span className="gold-muted text-xs">تحميل الفروع...</span>
            ) : singleBranch ? null : userBranches.length > 0 ? (
              <div className="relative flex items-center">
                <Building2 size={15} className="absolute right-3 gold-accent pointer-events-none" />
                <select
                  aria-label="الفرع النشط"
                  title={activeBranch?.name}
                  className="gold-branch-select appearance-none truncate"
                  style={{ paddingInlineStart: 32, paddingInlineEnd: 28, colorScheme: theme }}
                  value={activeBranch?.id || ""}
                  onChange={(event) => {
                    const selected = userBranches.find((branch) => branch.id === event.target.value);
                    if (selected) setActiveBranch(selected);
                  }}
                >
                  <option value="" disabled>اختر الفرع</option>
                  {userBranches.map((branch) => (
                    <option key={branch.id} value={branch.id}>{branch.name}</option>
                  ))}
                </select>
                <ChevronDown size={13} className="absolute left-3 gold-muted pointer-events-none" />
              </div>
            ) : (
              <span className="gold-muted text-xs hidden sm:inline">لا يوجد فرع مرتبط بالحساب</span>
            )}

            <button
              type="button"
              aria-label={theme === "light" ? "تفعيل الوضع الليلي" : "تفعيل الوضع النهاري"}
              title={theme === "light" ? "الوضع الليلي" : "الوضع النهاري"}
              className="gold-icon-button"
              onClick={() => setTheme((current) => current === "light" ? "dark" : "light")}
            >
              {theme === "light" ? <Moon size={17} /> : <Sun size={17} />}
            </button>

            <button type="button" className="gold-logout" onClick={handleSignOut}>
              <LogOut size={16} />
              <span>خروج</span>
            </button>
          </div>
        </header>

        <main className="gold-content">
          {user && (
            <div className="mb-4 flex items-center justify-end gap-2 text-[11px] gold-muted">
              <span>{user.email}</span>
              <span className="h-1 w-1 rounded-full bg-current opacity-50" />
              <span>{activeBranch?.name || "لم يتم اختيار فرع"}</span>
            </div>
          )}
          {children}
        </main>
      </div>
    </div>
  );
}
