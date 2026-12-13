import { useQuery } from "@tanstack/react-query";
import { Link } from "react-router-dom";
import { useGoldSetup } from "./GoldSetup";
import { useGoldNavigation } from "@/components/gold/useGoldNavigation";
import {
  ArrowDownLeft, ArrowLeftRight, Zap, CircleDollarSign,
  Gem, Hammer, Package, Scale, ShoppingCart, Wallet
} from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { useBranch } from "@/contexts/BranchContext";
import { calculatePureGoldEquivalent, sumGoldWeights } from "@/features/gold/goldCalculations";

function formatWeight(value: string | number | null | undefined) {
  const raw = String(value ?? "0");
  const parts = raw.split(".");
  const whole = (parts[0] || "0").replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  const fraction = ((parts[1] || "") + "000").slice(0, 3);
  return whole + "." + fraction;
}

function formatMoney(value: string | number | null | undefined) {
  const raw = String(value ?? "0");
  const parts = raw.split(".");
  const whole = (parts[0] || "0").replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  const fraction = ((parts[1] || "") + "0000").slice(0, 4);
  return whole + "." + fraction;
}

export default function GoldDashboard() {
  const { activeBranch, userBranches, isLoading: branchesLoading } = useBranch();

  const setup = useGoldSetup(activeBranch?.id);
  const {canView,canCreate,isLoading:permissionsLoading,isError:permissionsError}=useGoldNavigation();

  const itemsQuery = useQuery({
    queryKey: ["gold-dashboard-items", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any)
        .from("gold_items")
        .select("id, status, net_gold_weight, karat_id")
        .eq("branch_id", activeBranch!.id);
      if (error) throw error;
      return data || [];
    },
  });

  const karatsQuery = useQuery({
    queryKey: ["gold-karats"],
    queryFn: async () => {
      const { data, error } = await (supabase as any)
        .from("gold_karats")
        .select("id, code, name, karat_value, purity_ratio, sort_order")
        .eq("is_active", true)
        .order("sort_order");
      if (error) throw error;
      return data || [];
    },
  });

  const pricesQuery = useQuery({
    queryKey: ["gold-dashboard-prices", activeBranch?.id],
    enabled: !!activeBranch?.id,
    queryFn: async () => {
      const { data, error } = await (supabase as any)
        .from("gold_price_history")
        .select("id, branch_id, karat_id, currency_code, buy_price_per_gram, sell_price_per_gram, effective_at")
        .or("branch_id.is.null,branch_id.eq." + activeBranch!.id)
        .order("effective_at", { ascending: false })
        .limit(60);
      if (error) throw error;
      return data || [];
    },
  });

  const items = itemsQuery.data || [];
  const karats = karatsQuery.data || [];
  const prices = pricesQuery.data || [];
  const availableItems = items.filter((item: any) => item.status === "available");
  const reservedItems = items.filter((item: any) => item.status === "reserved");
  const workshopItems = items.filter((item: any) => item.status === "workshop" || item.status === "repair");
  const activeItems = items.filter((item: any) => !["sold", "melted"].includes(item.status));
  const availableWeight = sumGoldWeights(
    availableItems.map((item: any) => String(item.net_gold_weight ?? "0"))
  );

  const getPrice = (karatId: string) => {
    const matching = prices.filter((price: any) => price.karat_id === karatId && price.currency_code === "YER");
    return matching.find((price: any) => price.branch_id === activeBranch?.id)
      || matching.find((price: any) => price.branch_id === null)
      || null;
  };

  const isLoading = branchesLoading || itemsQuery.isLoading || karatsQuery.isLoading || pricesQuery.isLoading;
  const hasBranch = !!activeBranch?.id;
  const quickActions = [
    { title:"فاتورة بيع", path:"/gold/sales", icon:ShoppingCart, create:true, primary:true },
    { title:"إضافة قطعة", path:"/gold/inventory", icon:Gem, create:true },
    { title:"شراء كسر", path:"/gold/purchases", icon:ArrowDownLeft, create:true },
    { title:"استبدال", path:"/gold/exchanges", icon:ArrowLeftRight, create:true },
    { title:"تحديث الأسعار", path:"/gold/prices", icon:CircleDollarSign, create:true },
    { title:"كشف حساب", path:"/gold/partners", icon:Wallet, create:false },
  ].filter(action=>hasBranch&&!permissionsLoading&&!permissionsError&&(action.create?canCreate(action.path):canView(action.path)));

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <div className="mb-2 inline-flex items-center gap-2 rounded-full border px-3 py-1 text-[11px] gold-accent" style={{ borderColor: "var(--gold-border)", background: "rgba(181,139,61,.08)" }}>
            <Gem size={13} /> مساحة عمل الذهب والمجوهرات
          </div>
          <h1 className="text-2xl font-extrabold tracking-tight">لوحة التحكم</h1>
          <p className="mt-1 text-sm gold-muted">
            نظرة تشغيلية على القطع والأوزان وأسعار العيارات في الفرع المحدد.
          </p>
        </div>
      </div>

      {quickActions.length>0&&<section className="gold-panel p-3 sm:p-5" aria-label="العمليات السريعة">
        <div className="flex items-center justify-between gap-3">
          <div><h2 className="font-bold">العمليات السريعة</h2><p className="mt-1 text-xs gold-muted">ابدأ عملياتك اليومية مباشرة.</p></div>
          <Zap size={20} className="gold-accent"/>
        </div>
        <div className="mt-3 grid grid-cols-3 gap-2 xl:grid-cols-6 xl:gap-3">
          {quickActions.map(action=><Link key={action.path} to={action.path+(action.create?"?action=new":"")}
            className={(action.primary?"gold-primary-button":"gold-secondary-button")+" !min-h-[74px] !px-1.5 !py-2 flex-col justify-center text-center !text-xs sm:!text-sm leading-snug min-w-0"}>
            <action.icon size={22} className={action.primary?"shrink-0":"gold-accent shrink-0"}/>
            <span>{action.title}</span>
          </Link>)}
        </div>
      </section>}

      {!branchesLoading && userBranches.length === 0 && (
        <div className="gold-panel p-5">
          <div className="flex items-start gap-3">
            <div className="gold-stat-icon"><Scale size={20} /></div>
            <div>
              <h2 className="font-bold">لا يوجد فرع مرتبط بحسابك</h2>
              <p className="mt-1 text-sm gold-muted leading-7">
                يجب أن يربط مدير النظام المستخدم بفرع واحد على الأقل قبل تسجيل القطع والحركات المخزنية.
              </p>
            </div>
          </div>
        </div>
      )}

      {!branchesLoading && userBranches.length > 1 && !activeBranch && (
        <div className="gold-panel p-5">
          <h2 className="font-bold">اختر الفرع للمتابعة</h2>
          <p className="mt-1 text-sm gold-muted">اختر الفرع من القائمة أعلى الصفحة لعرض بياناته بصورة مستقلة.</p>
        </div>
      )}

      {hasBranch && canView("/gold/settings") && !setup.isLoading && !setup.isError && !setup.data && (
        <section className="gold-panel p-5 flex flex-wrap gap-3 items-center justify-between"><div><h2 className="font-bold">جهّز محلك لأول مرة</h2><p className="text-sm gold-muted">إنشاء الحسابات والصندوق تلقائياً، دون خبرة محاسبية.</p></div><Link className="gold-primary-button" to="/gold/settings">بدء التهيئة</Link></section>
      )}
      {hasBranch && canView("/gold/finance") && setup.data && <section className="gold-panel p-4 flex flex-wrap items-center justify-between gap-3"><div><h2 className="font-bold">أموالي وأرباحي</h2><p className="text-sm gold-muted">تفعيل الحسابات التلقائية ومتابعة المبيعات والمصروفات المسجلة.</p></div><Link className="gold-primary-button" to="/gold/finance">فتح إدارة الأموال</Link></section>}
      {hasBranch && (
        <>
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-4">
            {[
              { title: "القطع المتاحة للبيع", value: isLoading ? "..." : String(availableItems.length), suffix: "قطعة", icon: Gem },
              { title: "صافي وزن الذهب المتاح", value: isLoading ? "..." : formatWeight(availableWeight), suffix: "جرام", icon: Scale },
              { title: "القطع المحجوزة", value: isLoading ? "..." : String(reservedItems.length), suffix: "قطعة", icon: Package },
              { title: "قطع لدى الورش / الصيانة", value: isLoading ? "..." : String(workshopItems.length), suffix: "قطعة", icon: Hammer },
            ].map((stat) => (
              <div className="gold-panel p-4" key={stat.title}>
                <div className="flex items-center justify-between gap-3">
                  <div>
                    <div className="text-xs gold-muted">{stat.title}</div>
                    <div className="mt-3 flex items-baseline gap-2">
                      <strong className="text-2xl font-extrabold tabular-nums">{stat.value}</strong>
                      <span className="text-[11px] gold-muted">{stat.suffix}</span>
                    </div>
                  </div>
                  <div className="gold-stat-icon"><stat.icon size={21} /></div>
                </div>
              </div>
            ))}
          </div>

          <div className="grid grid-cols-1 gap-4 xl:grid-cols-5">
            <section className="gold-panel p-5 xl:col-span-3">
              <div className="flex items-center justify-between gap-3">
                <div>
                  <h2 className="font-bold">المخزون حسب العيار</h2>
                  <p className="mt-1 text-xs gold-muted">الأوزان المتاحة للبيع، دون القطع المحجوزة أو الموجودة لدى الورش.</p>
                </div>
                <Scale className="gold-accent" size={20} />
              </div>

              {isLoading ? (
                <div className="py-10 text-center text-sm gold-muted">جارٍ تحميل الأرصدة...</div>
              ) : karats.length === 0 ? (
                <div className="py-10 text-center text-sm gold-muted">لم يتم تحميل عيارات الذهب. تحقق من ترحيل قاعدة البيانات.</div>
              ) : (
                <div className="mt-5 overflow-x-auto">
                  <table className="w-full min-w-[420px] text-sm">
                    <thead>
                      <tr className="border-b text-right gold-muted" style={{ borderColor: "var(--gold-border)" }}>
                        <th className="pb-3 font-medium">العيار</th>
                        <th className="pb-3 font-medium">عدد القطع</th>
                        <th className="pb-3 font-medium">الوزن الصافي</th>
                        <th className="pb-3 font-medium">مكافئ الخالص</th>
                      </tr>
                    </thead>
                    <tbody>
                      {karats.map((karat: any) => {
                        const matching = availableItems.filter((item: any) => item.karat_id === karat.id);
                        const weight = sumGoldWeights(matching.map((item: any) => String(item.net_gold_weight ?? "0")));
                        const pure = calculatePureGoldEquivalent(weight, Number(karat.karat_value));
                        return (
                          <tr key={karat.id} className="border-b last:border-0" style={{ borderColor: "var(--gold-border)" }}>
                            <td className="py-3 font-semibold">{karat.name}</td>
                            <td className="py-3 tabular-nums">{matching.length}</td>
                            <td className="py-3 font-semibold tabular-nums">{formatWeight(weight)} جم</td>
                            <td className="py-3 tabular-nums gold-accent">{formatWeight(pure)} جم</td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
              )}
            </section>

            <section className="gold-panel p-5 xl:col-span-2">
              <div className="flex items-center justify-between gap-3">
                <div>
                  <h2 className="font-bold">آخر أسعار الذهب</h2>
                  <p className="mt-1 text-xs gold-muted">السعر المحفوظ للشراء والبيع لكل عيار.</p>
                </div>
                <CircleDollarSign className="gold-accent" size={20} />
              </div>
              {isLoading ? (
                <div className="py-10 text-center text-sm gold-muted">جارٍ تحميل الأسعار...</div>
              ) : (
                <div className="mt-4 space-y-3">
                  {karats.map((karat: any) => {
                    const price = getPrice(karat.id);
                    return (
                      <div key={karat.id} className="flex items-center justify-between gap-3 border-b pb-3 last:border-0" style={{ borderColor: "var(--gold-border)" }}>
                        <div>
                          <div className="text-sm font-semibold">{karat.name}</div>
                          <div className="mt-1 text-[10px] gold-muted">{price ? new Date(price.effective_at).toLocaleString("ar-YE") : "لم يحدد السعر بعد"}</div>
                        </div>
                        <div className="text-left">
                          {price ? (
                            <>
                              <div className="text-sm font-bold tabular-nums">{formatMoney(price.sell_price_per_gram)} <span className="text-[10px] gold-muted">{price.currency_code}</span></div>
                              <div className="text-[10px] gold-muted">شراء: {formatMoney(price.buy_price_per_gram)}</div>
                            </>
                          ) : <span className="text-xs gold-muted">—</span>}
                        </div>
                      </div>
                    );
                  })}
                  {karats.length === 0 && <p className="py-6 text-center text-xs gold-muted">لا توجد عيارات مفعلة.</p>}
                </div>
              )}
            </section>
          </div>



          <div className="text-[11px] gold-muted">
            إجمالي القطع غير المباعة: {isLoading ? "..." : activeItems.length} قطعة. جميع الأرقام مستخرجة من بيانات الفرع الفعلية وليست بيانات تجريبية.
          </div>
        </>
      )}

      {itemsQuery.isError && (
        <div className="rounded-xl border border-red-300 bg-red-50 p-4 text-sm text-red-700">
          تعذر تحميل مخزون الذهب. {(itemsQuery.error as Error).message}
        </div>
      )}
      {karatsQuery.isError && (
        <div className="rounded-xl border border-red-300 bg-red-50 p-4 text-sm text-red-700">
          تعذر تحميل عيارات الذهب. {(karatsQuery.error as Error).message}
        </div>
      )}
      {pricesQuery.isError && (
        <div className="rounded-xl border border-red-300 bg-red-50 p-4 text-sm text-red-700">
          تعذر تحميل أسعار الذهب. {(pricesQuery.error as Error).message}
        </div>
      )}
    </div>
  );
}
