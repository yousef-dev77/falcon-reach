import { Navigate, useLocation } from "react-router-dom";
import GoldDashboard from "./GoldDashboard";
import GoldPlaceholder from "./GoldPlaceholder";
import GoldInventory from "./GoldInventory";
import GoldLocations from "./GoldLocations";
import GoldPrices from "./GoldPrices";
import GoldStock from "./GoldStock";
import GoldSales from "./GoldSales";
import GoldScrapPurchases from "./GoldScrapPurchases";
import GoldExchanges from "./GoldExchanges";
import GoldPartners from "./GoldPartners";
import GoldWorkshops from "./GoldWorkshops";
import GoldMelting from "./GoldMelting";
import GoldSetup from "./GoldSetup";
import GoldFinance from "./GoldFinance";
import GoldStaff from "./GoldStaff";
import { useGoldNavigation } from "@/components/gold/useGoldNavigation";

const PAGES: Record<string, { title: string; description: string }> = {
  "/gold/inventory": {
    title: "الأصناف والقطع الذهبية",
    description: "ملف مستقل لكل قطعة يتضمن العيار والوزن الإجمالي ووزن الأحجار وصافي الذهب والمصنعية والباركود وموقع التخزين.",
  },
  "/gold/locations": {
    title: "الأماكن والخزائن",
    description: "إدارة خزائن الذهب وواجهات العرض ومواقع التخزين والتحويل بينها مع الاحتفاظ بسجل حركة القطعة.",
  },
  "/gold/prices": {
    title: "أسعار الذهب اليومية",
    description: "تحديد أسعار الشراء والبيع لكل عيار وعملة وفرع، مع حفظ سجل زمني غير قابل للاستبدال للأسعار المستخدمة في الفواتير.",
  },
  "/gold/stock": {
    title: "حركة المخزون والجرد",
    description: "متابعة الرصيد بالقطع والجرامات لكل عيار، وحركات الوارد والصادر والتحويلات والجرد والفروقات المعتمدة.",
  },
  "/gold/sales": {
    title: "مبيعات الذهب",
    description: "فواتير بيع تفصيلية تحفظ سعر الجرام وقت البيع، والوزن الصافي والمصنعية والأحجار والخصم والضرائب والمدفوعات المختلطة.",
  },
  "/gold/purchases": {
    title: "شراء الذهب والكسر",
    description: "شراء الذهب المستعمل وتوثيق بيانات البائع والوزن المقبول ونسبة الهالك والشوائب وإضافة الذهب إلى مخزون الكسر.",
  },
  "/gold/exchanges": {
    title: "الاستبدال والمقايضة",
    description: "معاملة مترابطة تجمع شراء الذهب المستعمل وبيع الذهب الجديد وتسوية الفرق النقدي وترحيل الأوزان في عملية واحدة.",
  },
  "/gold/workshops": {
    title: "الورش والصهر والتصنيع",
    description: "متابعة الذهب لدى الورش، وأوامر الصهر والتصنيع، والأوزان المستلمة والناتجة والفاقد والتكلفة.",
  },
  "/gold/reservations": {
    title: "الحجوزات والعربون",
    description: "حجز القطع للعملاء مع تحديد سياسة تثبيت سعر الذهب والمصنعية والعربون وموعد انتهاء الحجز.",
  },
  "/gold/repairs": {
    title: "الصيانة والتفصيل",
    description: "استلام القطع من العملاء وتوثيق حالتها ووزنها ومراحل الإصلاح والذهب المضاف وتكلفة الخدمة عند التسليم.",
  },
  "/gold/partners": {
    title: "العملاء والموردون",
    description: "ملفات العملاء والموردين والورش وكشوف الحسابات النقدية والوزنية حسب العيار مع سجل كامل للحركات.",
  },
  "/gold/reports": {
    title: "التقارير والتحليلات",
    description: "تقارير المخزون والأرباح والمصنعية وفروق أسعار البيع والشراء وأرصدة الذهب لدى الورش والجرد.",
  },
  "/gold/settings": {
    title: "الإعدادات والصلاحيات",
    description: "إدارة مستخدمي الذهب وأدوارهم ونطاق الفروع وسياسات التسعير والطباعة وسجل التدقيق.",
  },
};

export default function GoldWorkspace() {
  const location = useLocation();
  const {canView,canCreate,isLoading,isError,hasBranch,refetch}=useGoldNavigation();
  const path = location.pathname.replace(/\/+$/, "") || "/gold";

  if (hasBranch && isLoading) return <div className="gold-panel p-5">جارٍ تحميل صلاحيات الشاشة...</div>;
  if (hasBranch && isError) return <div className="gold-panel p-5 space-y-3">تعذر تحميل الصلاحيات <button className="gold-secondary-button" onClick={()=>refetch()}>إعادة المحاولة</button></div>;
  if (hasBranch && !canView(path)) return <div className="gold-panel p-5">هذه الشاشة غير متاحة لدورك الوظيفي.</div>;
  const openCreate = new URLSearchParams(location.search).get("action") === "new" && canCreate(path);
  if (path === "/gold") return <Navigate to="/gold/dashboard" replace />;
  if (path === "/gold/dashboard") return <GoldDashboard />;
  if (path === "/gold/inventory") return <GoldInventory key={path+location.search} openCreate={openCreate} />;
  if (path === "/gold/locations") return <GoldLocations />;
  if (path === "/gold/prices") return <GoldPrices key={path+location.search} openCreate={openCreate} />;
  if (path === "/gold/stock") return <GoldStock />;
  if (path === "/gold/sales") return <GoldSales key={path+location.search} openCreate={openCreate} />;
  if (path === "/gold/purchases") return <GoldScrapPurchases key={path+location.search} openCreate={openCreate} />;
  if (path === "/gold/exchanges") return <GoldExchanges key={path+location.search} openCreate={openCreate} />;
  if (path === "/gold/partners") return <GoldPartners />;
  if (path === "/gold/workshops") return <GoldWorkshops />;
  if (path === "/gold/melting") return <GoldMelting />;
  if (path === "/gold/users") return <GoldStaff />;
  if (path === "/gold/settings") return <GoldSetup />;
  if (path === "/gold/finance" || path === "/gold/reports") return <GoldFinance />;

  const page = PAGES[path];
  if (!page) {
    return <GoldPlaceholder title="الصفحة غير موجودة" description="الرابط المطلوب غير متاح ضمن مساحة عمل الذهب." />;
  }
  return <GoldPlaceholder title={page.title} description={page.description} />;
}
