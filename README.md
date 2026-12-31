# Sorensen Center Financial Approvals

A responsive BYU financial request app. The browser app uses Supabase Auth, Postgres, RLS, and private Supabase Storage. It does not ship demo credentials or local-only app data.

## Configure and deploy

1. Create a Supabase project.
2. Run `supabase/migrations/001_financial_approvals.sql` in the SQL editor (or via Supabase CLI). Review it against your organization's policy before using real financial data.
3. In Supabase Auth, set the site URL to the deployed Sites origin and add that origin plus `/?confirmed=1` to the allowed redirect URLs. Enable email confirmations.
4. Replace the placeholders in `dist/config.js` with the project URL and publishable/anon key, then redeploy. These are public browser values; do not use a service-role key.
5. Configure Auth email SMTP/provider in Supabase for confirmation email delivery. A separate server-side email provider/function is still needed for supervisor email notices; this app does not claim those emails were sent.
6. Seed supervisor/admin role assignments after signup using a trusted Supabase SQL editor session. Never expose service role credentials to the browser. For testing, create one account per student, supervisor, and admin face, then change the trusted profile role/team as appropriate. `Administration` receives all-admin UI permissions in this prototype; assign actual admin users carefully.
7. Deploy the static Site and verify auth, RLS, storage, notification, and permission flows in a test project before production use.

## Current implementation boundary

The app connects real sign-up/sign-in, profile reads/updates, request creation/listing, supervisor decisions, admin reconciliation fields, request history, RLS, and in-app notifications. The included SQL seeds category choices. Receipt upload UX, card checkout details, user deactivation, report deletion, full admin option management, notification read controls, lifecycle audit completeness, email delivery, and editable expense reference summaries still need implementation. Those flows are not represented as successful. Demo accounts must be created in the configured Supabase project and do not exist until an authorized operator seeds them.

Signup currently collects name/team and writes profile metadata through the Auth trigger. For this test phase, signup is open and no supervisor/admin gate is applied. Confirm role provisioning for any account that must approve or administer requests.
