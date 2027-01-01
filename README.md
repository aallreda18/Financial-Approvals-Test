# Sorensen Center Financial Approvals

Static responsive web app for BYU Sorensen Center financial approval requests. Browser code is in `dist/`. Supabase schema and setup are in `supabase/`. No app records or demo accounts are stored in browser `localStorage`; user data, receipts, and roles live in Supabase. Supabase Auth persists the sign-in session on the current device.

## What this source includes

- BYU email signup, email confirmation callback, sign-in, sign-out, password and profile settings.
- Student request form with validation, team-specific class codes, hosted-meal recipient handling, personal/team views, status and date filters.
- Supervisor team queue, approve/deny/return-for-edits actions, supervisor note, and request history.
- Private Supabase Storage uploads for multiple receipt images/PDFs, separate receipt totals/tax/purchaser values, signed downloads, and admin refund receipt uploads.
- In-app notifications, unread state, and realtime refresh when requests/notifications change.
- Admin overview, team expense totals, search/filter/export, reconciliation fields, people and role management, form-option management, request deletion, and editable suggested reference summary.
- RLS policies, private receipt bucket, lifecycle logging, SQL seed options, secure email Edge Function, and a local-only demo-user provisioning script.

Receipt OCR is not bundled. Users can enter total and tax manually; OCR can be integrated through a separately configured trusted service without blocking receipt upload.

## 1. Create and configure Supabase

1. Create a new Supabase project for testing.
2. In **SQL Editor**, run all of `supabase/migrations/001_financial_approvals.sql`.
3. In **Project Settings → API**, copy the Project URL and public anon/publishable key. Put those public browser values into `dist/config.js`:

```js
window.SORENSEN_SUPABASE = {
  url: 'https://YOUR_PROJECT.supabase.co',
  anonKey: 'YOUR_SUPABASE_PUBLISHABLE_OR_ANON_KEY'
};
```

Never put the service-role key in a browser file, GitHub, or a public repository. `dist/config.js` is intentionally the static-host configuration point. `.env.example` documents the same public values for local tooling; the static browser build does not read runtime environment variables by itself.

The migration creates the private `receipts` Storage bucket and its policies. It also seeds all expense types, cards, and class codes. Signup is open and new accounts begin as students. An admin must assign supervisor/admin roles after accounts exist. The `Administration` supervisor role has admin capabilities.

## 2. Add trusted roles

After signup, use the Supabase SQL Editor as a project admin to assign roles. Replace the email and team values with the actual account:

```sql
update public.profiles p
set role = 'supervisor', team = 'Communications'
from auth.users u
where p.id = u.id and lower(u.email) = lower('supervisor@byu.edu');

update public.profiles p
set role = 'admin'
from auth.users u
where p.id = u.id and lower(u.email) = lower('admin@byu.edu');
```

For student accounts, use role `student` and choose the correct team. Do not assign a user an elevated role until their identity is confirmed.

## 3. Optional database-backed demo accounts

Create a private local `.env` or export environment variables in your terminal. Do not commit the file. Set `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, and these six variables: `DEMO_STUDENT_EMAIL`, `DEMO_STUDENT_PASSWORD`, `DEMO_SUPERVISOR_EMAIL`, `DEMO_SUPERVISOR_PASSWORD`, `DEMO_ADMIN_EMAIL`, `DEMO_ADMIN_PASSWORD`. Demo email addresses must be authorized `@byu.edu` accounts. Optional team values are `DEMO_STUDENT_TEAM` and `DEMO_SUPERVISOR_TEAM`.

Run with Node 18 or later:

```sh
node scripts/create-demo-users.mjs
```

The script provisions accounts in Supabase Auth and writes profiles in Postgres. It does not print passwords. Keep the passwords in your private password manager. Do not place the service-role key or demo passwords in GitHub Actions logs or the public site.

## 4. Enable supervisor email notifications (optional)

In Supabase CLI, link the project, deploy the Edge Function, and set secrets. The function sends email through Resend and reports honestly if configuration is absent.

```sh
supabase functions deploy email-supervisor
supabase secrets set RESEND_API_KEY=re_... EMAIL_FROM='Financial Approvals <approvals@example.org>'
```

Supabase supplies `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` to Edge Functions. Verify the sender domain in Resend and use an address approved by your organization. The app still saves requests and in-app notifications when email is unavailable; it displays that the email was not confirmed as sent.

## 5. GitHub and static hosting

Upload the project contents to GitHub with `dist/`, `supabase/`, `scripts/`, `.openai/`, and the root docs intact. Configure static hosting to serve `dist/` as the publish directory. For GitHub Pages hosted at a project subpath, check the `base` path first; this app's current absolute asset references assume the site is deployed at the domain root. A root-domain static host such as a private Site, Netlify, or Cloudflare Pages works without changing asset paths.

In Supabase **Authentication → URL Configuration**, set the Site URL to the deployed app URL and add the deployed URL plus `/?confirmed=1` to Redirect URLs. Enable email confirmations. Configure an SMTP provider if Supabase's default email delivery is insufficient.

## Data and permissions

RLS controls row visibility and writes. Students can see their own requests and team-level supervisor scope is enforced in the database. Supervisors can act on their assigned team's requests. Admins can review all teams, change role/team assignments, reconcile, deactivate users, and delete requests. Deactivation preserves request records and history. Receipt objects are private; downloads use short-lived signed URLs.

This code cannot be validated against your Supabase project until you supply the project URL/key and deploy the migration and optional function. Before production, review the policies with your institution, configure email, test role assignments, and complete end-to-end verification in a non-production project.
