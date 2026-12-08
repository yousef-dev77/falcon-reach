# Falcon Gold — Implementation Notes

## Product boundary

Falcon Gold is a separate workspace and sign-in entry inside the existing Falcon ERP repository. It reuses the existing Supabase authentication and branch directory, but it has its own route namespace, authorization assignments, navigation, dashboard and visual theme.

- Entry: \`/gold/login\`
- Workspace: \`/gold/dashboard\`
- Branch selection: existing \`user_branch_assignments\` / \`BranchContext\`
- No fiscal-period gate is imposed on the gold workspace. Financial posting rules will be enforced by the gold transaction services and accounting period controls when those workflows are implemented.
- Existing ERP routes and data are not changed by the gold foundation migration.

## Security model

- Existing ERP administrators (\`public.has_role(auth.uid(), 'admin')\`) can enter Falcon Gold.
- Other users need an active row in \`public.gold_user_access\`.
- Supported gold roles: owner, manager, accountant, sales, inventory, cashier, workshop, service.
- A null \`branch_id\` on the gold access assignment grants that gold role across the user's ERP-assigned branches; it does not bypass the ERP branch assignment directory.
- A branch-scoped gold assignment is valid only when a matching \`user_branch_assignments\` row exists for the same branch.
- Gold tables use row-level security. Stock movements, transfer documents, adjustment documents and audit logs are read-only to authenticated browser clients; all stock changes use transactional database functions.
- Transfer drafts snapshot item weights and source location. Approval rechecks the snapshots, verifies access to both branches, writes paired source/destination movements and updates the item's branch/location atomically.
- Counted adjustment drafts preserve system and counted gross/stone weights. Approval requires owner/manager authority, enforces separation of duties for non-owners, rechecks the original snapshot and posts the weight difference with the item update atomically.
- Gold sales snapshot the selected branch/global selling price, effective date, karat purity, weights, labour, stone value, discount, tax and purchase-cost currency. A draft does not move stock; confirmation rechecks each item and atomically marks it sold, writes the stock-out movements and confirms mixed payment lines. Any invoice discount or customer credit requires owner/manager confirmation.
- Sale payments and return refunds are held in a gold cash subledger. They do not mutate legacy ERP cash-box/bank balances or create journal entries yet; financial posting and reconciliation remain in phase 8.
- Returns are whole-piece returns linked to the original confirmed invoice. Drafts reserve the selected sale lines from other return drafts; approval rechecks the sold item, restores it to its original active location, posts the stock-in movement, recalculates invoice due reduction and records any cash refund or customer credit.
- Scrap/used-gold purchases capture seller name, contact details and identity number. Phone, address and identity number are stored together in a separate private table readable only by owner, manager and accountant roles; the general purchase list exposes the seller name only. Purchase lines snapshot branch/global buy price, effective date, karat and weights. Manager/owner/accountant confirmation creates one scrap inventory item per line, posts stock-in movements and cash-out entries atomically. Full seller payment is required; supplier credit is not yet enabled.
- Gold exchanges capture the party's identity/contact data in a private table. Customer-supplied gold is valued using the branch/global buy price; shop-issued items use the branch/global sell price and preserve their original weights and purchase-cost currency. The difference is calculated server-side and must be settled in full through one or more cash/bank/card/reference lines. Owner/manager approval atomically issues the outgoing items, receives the incoming items, posts both stock movements and records the cash difference.
- Gold suppliers and workshops have a branch-scoped partner directory and two independent append-only ledgers: weight balances per karat and monetary balances per currency. Debit means the partner owes the business; credit means the business owes the partner. Opening balances and corrections are saved as drafts and require a second authorized user to approve; an owner may approve their own draft. Opening balances can be confirmed only once per partner. Weight and money are never netted across different karats or currencies.
- Workshop orders snapshot the item, location, karat and weights before dispatch. Sending an order atomically posts stock-out movements, changes item status to workshop and debits the workshop's weight ledger. Returns may be partial by item; received weights update the item and stock ledger, credit the workshop's weight ledger, and retain any unaccepted weight shortage as a workshop balance. Accepted loss requires owner/manager/accountant authority. When all pieces return, the workshop service charge is posted as a payable in the partner's monetary ledger.
- Gold items are read-only to browser clients. `gold_create_item` validates the user, branch, karat, location, decimal precision and positive net weight, then creates the item and its opening stock movement in one database transaction.
- Gold locations can be created by owner, manager or inventory roles in the assigned branch. There is no hard-delete workflow.
- Price history is append-only from the browser: new price records are inserted; prior prices are never overwritten.

## Weight and pricing precision

- Gross, stone and net weights are stored as \`numeric(18,3)\` grams.
- Net weight is a generated database column: gross weight minus non-gold stone weight.
- Gold prices and per-gram labour rates use \`numeric(18,4)\`.
- Currency amounts use \`numeric(18,2)\`.
- The frontend calculation helper uses scaled \`BigInt\` arithmetic. It rejects weights with more than three decimal places and rates with more than four decimal places instead of silently rounding user input.
- Karat purity ratios are nominal values (24/24, 22/24, 21/24, 18/24). Assay-specific purity adjustments and local legal conventions will be configurable in a later phase.

## Foundation database objects

- \`gold_user_access\`
- \`gold_karats\`
- \`gold_locations\`
- \`gold_items\`
- \`gold_price_history\`
- \`gold_stock_movements\` (location-aware, item snapshots and signed net movement)
- \`gold_audit_logs\`
- \`gold_stock_transfers\` / \`gold_stock_transfer_lines\`
- \`gold_stock_adjustments\` / \`gold_stock_adjustment_lines\`

The initial migration is additive and seeds the four requested standard karats only. It does not seed prices, inventory, opening balances, users or accounting accounts.

## Sales and returns database objects

- gold_sales, gold_sale_lines and gold_sale_payments
- gold_sale_returns, gold_sale_return_lines and gold_sale_return_refunds
- gold_cash_movements and gold_customer_credit_movements
- gold_scrap_purchases, gold_scrap_purchase_lines and gold_scrap_purchase_payments
- gold_scrap_seller_identity (private identity/contact data)
- gold_exchanges, gold_exchange_in_lines, gold_exchange_out_lines and gold_exchange_cash_lines
- gold_exchange_party_identity (private identity/contact data)
- gold_partners
- gold_partner_ledger_adjustments and weight/money adjustment lines
- gold_partner_weight_movements and gold_partner_money_movements (append-only ledgers)
- gold_partner_weight_balances and gold_partner_money_balances (RLS-aware balance views)
- gold_workshop_orders and gold_workshop_order_lines (item custody, actual returns and service charges)

Sales confirmation records the inventory issue and confirmed payment subledger entries. Returns restore the original whole item and record either a refund or customer credit. These records are isolated from legacy ERP cash-box balances and journal entries until the financial integration phase.

## Planned implementation sequence

1. Separate gold login, authorization, responsive workspace shell and live dashboard — foundation added.
2. Item and location management, atomic opening movements and append-only price history — first operational screens added.
3. Stock ledger, stock transfer and adjustment workflows with approvals — stock control screens and transactional RPCs added.
4. Gold sales, returns, invoice price snapshots and mixed payments — sales and return workflows added.
5. Scrap purchases, seller identity capture and exchange transactions — purchase and exchange workflows added.
6. Supplier/workshop dual monetary and weight ledgers — partner directory, balances, opening statements and approved corrections added.
7. Workshop, melting, reservations and repairs — workshop dispatch/return and service-charge posting added; internal same-karat/same-cost-currency scrap melting added; external melting, mixed-karat assay/conversion, reservations and customer repairs remain pending.
8. Financial posting, reports, permissions and audit review.
9. Scale, barcode and printer device agent integration.

## Deployment note

The SQL migrations must be applied to the connected Supabase project in filename order before Falcon Gold can use the new workflows. Committing these files does not apply them to production automatically.

## Internal melting

Owner/manager approval atomically consumes available same-karat/same-cost-currency scrap, writes outgoing and incoming stock movements, records loss, and creates a bullion item carrying the total historical input cost. No legacy general ledger posting is made. Melted inputs are excluded from active inventory totals. Mixed-karat refining, external melting and assay verification remain pending.
