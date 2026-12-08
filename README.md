TRADAX 2.0 — MEMBER / ADMIN PORTAL

FILES
- server.js: Express API, session authentication, member and admin endpoints
- schema.sql: PostgreSQL schema + 2.0 workflow tables
- migrate.js: runs schema.sql before app startup
- portal.html: real member/admin portal (root URL)
- auth.html: branded sign-in/register page
- tradax-logo.png: existing logo
- package.json: Railway start scripts and dependencies

RAILWAY DEPLOY
1. Replace the matching files in the GitHub repository root.
2. Keep DATABASE_URL set to your Supabase PostgreSQL connection string.
3. In Railway Variables, add ADMIN_EMAILS with the exact email address(es) that should have admin access, comma-separated. Example: admin@example.com. Do not use a member's email unless you intend to grant full admin permissions.
4. Deploy. `prestart` runs `migrate.js` before `server.js` starts.
5. Open /api/health and confirm database=connected.
6. Open the site root. Sign in with the account whose email is in ADMIN_EMAILS. Existing accounts keep their passwords; no re-registration is required.

FEATURES IN THIS RELEASE
- Registration, login, logout, cookie sessions, server-side admin role check
- Member wallet and ledger
- Deposit requests; admin can approve/reject. Approval credits wallet exactly once.
- Withdrawal requests; amount is held from available wallet balance. Admin marks paid or rejects; rejection releases the hold.
- Admin plan create/enable/disable; member plan activation locks principal
- Automatic maturity processing every 60 seconds; principal is returned at maturity
- Reward is paid only if platform_reserve has sufficient recorded funds; otherwise reward_paid is zero
- Referral code/link; first approved deposit qualifies the referral; admin-configured reward is credited once
- Admin member/deposit/withdrawal overview and audit log entries

IMPORTANT LIMITATIONS / SAFETY
- No GCash/Maya/bank payment gateway is integrated. A deposit submission is only a request; admin must independently verify actual funds in the external account before approval.
- Withdrawal approval does not send money. Admin must make the external payout and then mark it paid.
- The reserve endpoint is an internal record only. It does not verify bank funds. Record only externally received and independently verified reserve funds.
- Plan rate is a flat percentage for the entire plan term, not a daily rate. Rewards are not guaranteed. This is not connected to a trading API.
- No email verification, password reset, file upload/payment-proof storage, 2FA, payout-provider integration, or legal/compliance workflow is included.
- Before accepting public deposits or promising returns, obtain qualified Philippine legal/compliance review and confirm the required licenses and disclosures.
- Payout details are stored as entered in the database. Restrict database access and add encryption before production use.
- Rotate the previously exposed Supabase database password, then update Railway DATABASE_URL.

VALIDATION PERFORMED IN THIS BUILD ENVIRONMENT
- `node --check server.js`
- `node --check migrate.js`
- `node --check` on the inline JavaScript extracted from portal.html
- package.json JSON parse
A live Supabase/Railway migration and end-to-end payment test were not possible from this environment. Do not treat a successful syntax check as a live deployment test.
