# Gold employee management (pilot)
- Platform owner: /admin/shops, section إدارة مستخدمي المحل.
- Shop owner: /gold/users or shop settings. Only owners and authorized platform operators can manage staff; managers cannot grant roles or manage passwords.
- The shop must be active (or legacy), not paused, and not expired. Create a new email identity, choose one branch and manager/accountant role, then explicitly activate it. Initial password is at least 12 characters. Existing accounts are never reassigned.
- To reset a password, disable the employee first, change the password, and explicitly enable later. This does not promise immediate invalidation of existing access tokens; the disabled membership blocks Gold access server-side. Do not re-enable a compromised account before confirming old sessions are invalidated/expired.
- Manager/accountant have broad operational read access including costs. Menu/route filtering is UI only; backend RPC and RLS remain authoritative. Sales, inventory, cashier, workshop and service onboarding remain blocked pending role-specific financial column protections and end-to-end verification. Custom permission toggles are not implemented.
- Audit records creation, enable/disable, role changes and password reset authorization (not password value or proof that Auth completed the reset).
- Deploy using the existing dedicated Gold database workflow [upgrade-gold-staff]. It validates all migrations on a disposable database and checks the existing target version before applying the additive migration 20261210002100. No account or subscription is created or modified by migration itself.
- If migration has not been applied, the new staff screen shows an unavailable-service message. Do not grant direct client table writes or skip the database gate.
