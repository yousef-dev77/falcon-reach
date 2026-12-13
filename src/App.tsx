import { Toaster } from "@/components/ui/toaster";
import { Toaster as Sonner } from "@/components/ui/sonner";
import GoldArabicValidation from "@/components/gold/GoldArabicValidation";
import { TooltipProvider } from "@/components/ui/tooltip";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { useEffect, type ReactNode } from "react";
import { BrowserRouter, Routes, Route, useLocation } from "react-router-dom";
import { DashboardLayout } from "./components/DashboardLayout";
import { AuthProvider } from "./contexts/AuthContext";
import { ConnectionProvider } from "./contexts/ConnectionContext";
import { BranchProvider } from "./contexts/BranchContext";
import { ProtectedRoute } from "./components/ProtectedRoute";
import { AdminRoute } from "./components/AdminRoute";
import Index from "./pages/Index";
import Auth from "./pages/Auth";
import Dashboard from "./pages/Dashboard";
import ApprovalsCenter from "./pages/ApprovalsCenter";
import ReportBuilder from "./pages/ReportBuilder";
import NotFound from "./pages/NotFound";
import SessionSelector from "./pages/SessionSelector";
import AppLauncher from "./pages/AppLauncher";
import GoldLogin from "./pages/gold/GoldLogin";
import GoldPlatformAdmin from "./pages/gold/GoldPlatformAdmin";
import GoldProtectedRoute from "./components/gold/GoldProtectedRoute";
import GoldLayout from "./components/gold/GoldLayout";
import GoldWorkspace from "./pages/gold/GoldWorkspace";

// Finance Pages
import Accounts from "./pages/finance/Accounts";
import JournalEntries from "./pages/finance/JournalEntries";
import HRVouchers from "./pages/finance/HRVouchers";
import GeneralLedger from "./pages/finance/GeneralLedger";
import FinancialReports from "./pages/finance/FinancialReports";
import CashBank from "./pages/finance/CashBank";
import ExpensesRevenue from "./pages/finance/ExpensesRevenue";
import FixedAssets from "./pages/finance/FixedAssets";
import FiscalPeriods from "./pages/finance/FiscalPeriods";
import CostCenters from "./pages/finance/CostCenters";
import Currencies from "./pages/finance/Currencies";
import ExchangeRates from "./pages/finance/ExchangeRates";
import BankReconciliation from "./pages/finance/BankReconciliation";
import SubLedger from "./pages/finance/SubLedger";
import JournalTypes from "./pages/finance/JournalTypes";
import YearEndClosing from "./pages/finance/YearEndClosing";
import FxAdjustment from "./pages/finance/FxAdjustment";
import BankCashReport from "./pages/finance/BankCashReport";
import BankStatements from "./pages/finance/BankStatements";
import Taxes from "./pages/finance/Taxes";
import VATDeclaration from "./pages/finance/VATDeclaration";
import AgingReport from "./pages/finance/AgingReport";
import AssetDepreciation from "./pages/finance/AssetDepreciation";
import SalesReturns from "./pages/sales/SalesReturns";
import PurchaseReturns from "./pages/purchases/PurchaseReturns";
import PurchaseRequests from "./pages/purchases/PurchaseRequests";
import PurchaseOrders from "./pages/purchases/PurchaseOrders";
import GoodsReceipts from "./pages/purchases/GoodsReceipts";
import LandedCosts from "./pages/purchases/LandedCosts";
import Quotations from "./pages/sales/Quotations";
import SalesOrders from "./pages/sales/SalesOrders";
import DeliveryNotes from "./pages/sales/DeliveryNotes";

// Inventory Pages
import Warehouses from "./pages/inventory/Warehouses";
import Products from "./pages/inventory/Products";
import Categories from "./pages/inventory/Categories";
import Units from "./pages/inventory/Units";
import Movements from "./pages/inventory/Movements";
import InventoryReports from "./pages/inventory/InventoryReports";
import InventoryVouchers from "./pages/inventory/InventoryVouchers";
import StockBalance from "./pages/inventory/StockBalance";

// Sales Pages
import Customers from "./pages/sales/Customers";
import CustomerStatement from "./pages/sales/CustomerStatement";
import SalesInvoices from "./pages/sales/SalesInvoices";
import Collections from "./pages/sales/Collections";
import SalesReports from "./pages/sales/SalesReports";

// Purchases Pages
import Suppliers from "./pages/purchases/Suppliers";
import SupplierStatement from "./pages/purchases/SupplierStatement";
import PurchaseInvoices from "./pages/purchases/PurchaseInvoices";
import Payments from "./pages/purchases/Payments";
import PurchaseReports from "./pages/purchases/PurchaseReports";

// Settings Pages
import Users from "./pages/settings/Users";
import Branches from "./pages/settings/Branches";
import GeneralSettings from "./pages/settings/GeneralSettings";
import SystemLogs from "./pages/settings/SystemLogs";
import UserTypes from "./pages/settings/UserTypes";
import UserGroups from "./pages/settings/UserGroups";
import UserOverrides from "./pages/settings/UserOverrides";
import PermissionSimulator from "./pages/settings/PermissionSimulator";
import PermissionAudit from "./pages/settings/PermissionAudit";

import SetupWizard from "./pages/SetupWizard";

// POS
import POSConfigs from "./pages/pos/POSConfigs";
import POSSessions from "./pages/pos/POSSessions";
import POSTerminal from "./pages/pos/POSTerminal";
import POSOrders from "./pages/pos/POSOrders";
import POSReports from "./pages/pos/POSReports";

// HR
import HRDashboard from "./pages/hr/HRDashboard";
import HREmployees from "./pages/hr/Employees";
import HRDepartments from "./pages/hr/Departments";
import HRJobTitles from "./pages/hr/JobTitles";
import HRLeaveTypes from "./pages/hr/LeaveTypes";
import HRLeaveRequests from "./pages/hr/LeaveRequests";
import HRAttendance from "./pages/hr/Attendance";
import HRSalaryComponents from "./pages/hr/SalaryComponents";
import HREmployeeLoans from "./pages/hr/EmployeeLoans";
import HRSalaryAdvances from "./pages/hr/SalaryAdvances";
import HRPayrollRuns from "./pages/hr/PayrollRuns";
import HRPayrollDetail from "./pages/hr/PayrollDetail";
import HREndOfService from "./pages/hr/EndOfService";
import HRReports from "./pages/hr/HRReports";
import HRContracts from "./pages/hr/Contracts";
import HRPerformanceCycles from "./pages/hr/PerformanceCycles";
import HRPerformanceReviewDetail from "./pages/hr/PerformanceReviewDetail";
import HRTrainingPrograms from "./pages/hr/TrainingPrograms";
import HRTrainingSessions from "./pages/hr/TrainingSessions";
import HRDocumentAlerts from "./pages/hr/DocumentAlerts";
import HREmployeeDetail from "./pages/hr/EmployeeDetail";
import HREmployeeStatement from "./pages/hr/EmployeeStatement";
import HRMyPortal from "./pages/hr/MyPortal";

const queryClient = new QueryClient();

function DocumentBrand() {
  const { pathname } = useLocation();
  useEffect(() => {
    const gold = pathname === "/gold" || pathname.startsWith("/gold/");
    document.title = pathname === "/admin" || pathname.startsWith("/admin/") ? "Falcon Gold Admin | إدارة المحلات" : gold
      ? "Falcon Gold | نظام إدارة الذهب والمجوهرات"
      : "Falcon ERP | نظام إدارة متكامل";
  }, [pathname]);
  return null;
}

// Platform administration has its own authorization and does not need
// branch/fiscal sessions or the ERP connection polling during sign-in.
function WorkspaceProviders({children}:{children:ReactNode}) {
  const {pathname}=useLocation();
  if(pathname==="/admin"||pathname.startsWith("/admin/"))return <>{children}</>;
  return <ConnectionProvider><BranchProvider>{children}</BranchProvider></ConnectionProvider>;
}

const App = () => (
  <QueryClientProvider client={queryClient}>
    <TooltipProvider>
      <Toaster />
      <Sonner position="top-center" richColors closeButton dir="rtl" duration={5000} />
      <GoldArabicValidation />
      <BrowserRouter basename={import.meta.env.BASE_URL}>
        <DocumentBrand />
        <AuthProvider>
          <WorkspaceProviders>
              <Routes>
              <Route path="/auth" element={<Auth />} />
              {/* Falcon Gold has a separate sign-in entry and isolated workspace. */}
              <Route path="/gold/login" element={<GoldLogin />} />
              <Route path="/admin/*" element={<GoldPlatformAdmin />} />
              <Route
                path="/gold/*"
                element={
                  <GoldProtectedRoute>
                    <GoldLayout>
                      <GoldWorkspace />
                    </GoldLayout>
                  </GoldProtectedRoute>
                }
              />
              <Route path="/session" element={<ProtectedRoute><SessionSelector /></ProtectedRoute>} />
              <Route path="/setup" element={<ProtectedRoute><SetupWizard /></ProtectedRoute>} />
              <Route path="/" element={<ProtectedRoute><DashboardLayout><Index /></DashboardLayout></ProtectedRoute>} />
              <Route path="/apps" element={<ProtectedRoute><DashboardLayout><AppLauncher /></DashboardLayout></ProtectedRoute>} />
              <Route path="/dashboard" element={<ProtectedRoute><DashboardLayout><Dashboard /></DashboardLayout></ProtectedRoute>} />
              <Route path="/approvals" element={<ProtectedRoute><DashboardLayout><ApprovalsCenter /></DashboardLayout></ProtectedRoute>} />
              <Route path="/reports/builder" element={<ProtectedRoute><DashboardLayout><ReportBuilder /></DashboardLayout></ProtectedRoute>} />
              
              {/* Finance Routes - Admin + Branch Manager + Accountant */}
              <Route path="/finance/accounts" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><Accounts /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/journal-entries" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><JournalEntries /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/hr-vouchers" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><HRVouchers /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/general-ledger" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><GeneralLedger /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/reports" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><FinancialReports /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/cash-bank" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><CashBank /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/expenses-revenue" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><ExpensesRevenue /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/fixed-assets" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><FixedAssets /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/fiscal-periods" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><FiscalPeriods /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/cost-centers" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><CostCenters /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/currencies" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><Currencies /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/exchange-rates" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><ExchangeRates /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/bank-reconciliation" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><BankReconciliation /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/sub-ledger" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><SubLedger /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/journal-types" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><JournalTypes /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/year-end-closing" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><YearEndClosing /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/fx-adjustment" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><FxAdjustment /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/bank-cash-report" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><BankCashReport /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/bank-statements" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><BankStatements /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/taxes" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><Taxes /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/vat-declaration" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><VATDeclaration /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/aging-report" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><AgingReport /></DashboardLayout></AdminRoute>} />
              <Route path="/finance/asset-depreciation" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><AssetDepreciation /></DashboardLayout></AdminRoute>} />
              <Route path="/sales/returns" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'sales_manager']}><DashboardLayout><SalesReturns /></DashboardLayout></AdminRoute>} />
              <Route path="/sales/quotations" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'sales_manager']}><DashboardLayout><Quotations /></DashboardLayout></AdminRoute>} />
              <Route path="/sales/orders" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'sales_manager']}><DashboardLayout><SalesOrders /></DashboardLayout></AdminRoute>} />
              <Route path="/sales/delivery-notes" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'sales_manager', 'inventory_manager']}><DashboardLayout><DeliveryNotes /></DashboardLayout></AdminRoute>} />
              <Route path="/purchases/returns" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><PurchaseReturns /></DashboardLayout></AdminRoute>} />
              <Route path="/purchases/requests" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant', 'inventory_manager']}><DashboardLayout><PurchaseRequests /></DashboardLayout></AdminRoute>} />
              <Route path="/purchases/orders" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><PurchaseOrders /></DashboardLayout></AdminRoute>} />
              <Route path="/purchases/goods-receipts" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant', 'inventory_manager']}><DashboardLayout><GoodsReceipts /></DashboardLayout></AdminRoute>} />
              <Route path="/purchases/landed-costs" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><LandedCosts /></DashboardLayout></AdminRoute>} />

              {/* Inventory Routes - Admin + Branch Manager + Inventory Manager */}
              <Route path="/inventory/warehouses" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'inventory_manager']}><DashboardLayout><Warehouses /></DashboardLayout></AdminRoute>} />
              <Route path="/inventory/products" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'inventory_manager']}><DashboardLayout><Products /></DashboardLayout></AdminRoute>} />
              <Route path="/inventory/categories" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'inventory_manager']}><DashboardLayout><Categories /></DashboardLayout></AdminRoute>} />
              <Route path="/inventory/units" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'inventory_manager']}><DashboardLayout><Units /></DashboardLayout></AdminRoute>} />
              <Route path="/inventory/movements" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'inventory_manager']}><DashboardLayout><Movements /></DashboardLayout></AdminRoute>} />
              <Route path="/inventory/vouchers/:type" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'inventory_manager']}><DashboardLayout><InventoryVouchers /></DashboardLayout></AdminRoute>} />
              <Route path="/inventory/stock-balance" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'inventory_manager']}><DashboardLayout><StockBalance /></DashboardLayout></AdminRoute>} />
              <Route path="/inventory/reports" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'inventory_manager']}><DashboardLayout><InventoryReports /></DashboardLayout></AdminRoute>} />
              
              {/* Sales Routes - Admin + Branch Manager + Sales Manager */}
              <Route path="/sales/customers" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'sales_manager']}><DashboardLayout><Customers /></DashboardLayout></AdminRoute>} />
              <Route path="/sales/customers/:id/statement" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'sales_manager', 'accountant']}><DashboardLayout><CustomerStatement /></DashboardLayout></AdminRoute>} />
              <Route path="/sales/invoices" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'sales_manager']}><DashboardLayout><SalesInvoices /></DashboardLayout></AdminRoute>} />
              <Route path="/sales/collections" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'sales_manager']}><DashboardLayout><Collections /></DashboardLayout></AdminRoute>} />
              <Route path="/sales/reports" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'sales_manager']}><DashboardLayout><SalesReports /></DashboardLayout></AdminRoute>} />
              
              {/* Purchases Routes - Admin + Branch Manager + Accountant */}
              <Route path="/purchases/suppliers" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><Suppliers /></DashboardLayout></AdminRoute>} />
              <Route path="/purchases/suppliers/:id/statement" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><SupplierStatement /></DashboardLayout></AdminRoute>} />
              <Route path="/purchases/invoices" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><PurchaseInvoices /></DashboardLayout></AdminRoute>} />
              <Route path="/purchases/payments" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><Payments /></DashboardLayout></AdminRoute>} />
              <Route path="/purchases/reports" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'accountant']}><DashboardLayout><PurchaseReports /></DashboardLayout></AdminRoute>} />
              
              {/* Settings Routes - Admin + Branch Manager (for Users) */}
              <Route path="/settings/general" element={<AdminRoute allowedRoles={['admin']}><DashboardLayout><GeneralSettings /></DashboardLayout></AdminRoute>} />
              <Route path="/settings/users" element={<AdminRoute allowedRoles={['admin', 'branch_manager']}><DashboardLayout><Users /></DashboardLayout></AdminRoute>} />
              <Route path="/settings/user-types" element={<AdminRoute allowedRoles={['admin']}><DashboardLayout><UserTypes /></DashboardLayout></AdminRoute>} />
              <Route path="/settings/user-groups" element={<AdminRoute allowedRoles={['admin']}><DashboardLayout><UserGroups /></DashboardLayout></AdminRoute>} />
              <Route path="/settings/user-overrides" element={<AdminRoute allowedRoles={['admin']}><DashboardLayout><UserOverrides /></DashboardLayout></AdminRoute>} />
              <Route path="/settings/permission-simulator" element={<AdminRoute allowedRoles={['admin']}><DashboardLayout><PermissionSimulator /></DashboardLayout></AdminRoute>} />
              <Route path="/settings/permission-audit" element={<AdminRoute allowedRoles={['admin']}><DashboardLayout><PermissionAudit /></DashboardLayout></AdminRoute>} />

              <Route path="/settings/branches" element={<AdminRoute allowedRoles={['admin']}><DashboardLayout><Branches /></DashboardLayout></AdminRoute>} />
              <Route path="/settings/logs" element={<AdminRoute allowedRoles={['admin']}><DashboardLayout><SystemLogs /></DashboardLayout></AdminRoute>} />

              {/* POS Routes */}
              <Route path="/pos/configs" element={<AdminRoute allowedRoles={['admin', 'branch_manager']}><DashboardLayout><POSConfigs /></DashboardLayout></AdminRoute>} />
              <Route path="/pos/sessions" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'sales_manager', 'accountant', 'cashier']}><DashboardLayout><POSSessions /></DashboardLayout></AdminRoute>} />
              <Route path="/pos/orders" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'sales_manager', 'accountant']}><DashboardLayout><POSOrders /></DashboardLayout></AdminRoute>} />
              <Route path="/pos/reports" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'sales_manager', 'accountant']}><DashboardLayout><POSReports /></DashboardLayout></AdminRoute>} />
              <Route path="/pos/terminal/:sessionId" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'sales_manager', 'cashier']}><DashboardLayout><POSTerminal /></DashboardLayout></AdminRoute>} />

              {/* HR Routes */}
              <Route path="/hr" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRDashboard /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/employees" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HREmployees /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/departments" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRDepartments /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/job-titles" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRJobTitles /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/leave-types" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRLeaveTypes /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/leave-requests" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRLeaveRequests /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/attendance" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRAttendance /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/salary-components" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRSalaryComponents /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/loans" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HREmployeeLoans /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/advances" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRSalaryAdvances /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/payroll" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRPayrollRuns /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/payroll/:id" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRPayrollDetail /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/end-of-service" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HREndOfService /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/reports" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRReports /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/employees/:id" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HREmployeeDetail /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/employees/:id/statement" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HREmployeeStatement /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/contracts" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRContracts /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/performance" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRPerformanceCycles /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/performance/:id" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRPerformanceReviewDetail /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/training-programs" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRTrainingPrograms /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/training-sessions" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRTrainingSessions /></DashboardLayout></AdminRoute>} />
              <Route path="/hr/alerts" element={<AdminRoute allowedRoles={['admin', 'branch_manager', 'hr_manager']}><DashboardLayout><HRDocumentAlerts /></DashboardLayout></AdminRoute>} />
              <Route path="/my/portal" element={<ProtectedRoute><DashboardLayout><HRMyPortal /></DashboardLayout></ProtectedRoute>} />
              
              
              <Route path="*" element={<NotFound />} />
              </Routes>
          </WorkspaceProviders>
        </AuthProvider>
      </BrowserRouter>
    </TooltipProvider>
  </QueryClientProvider>
);

export default App;