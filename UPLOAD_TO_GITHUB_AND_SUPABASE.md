# Upload and setup guide

## GitHub

1. Extract the provided project ZIP.
2. In your GitHub repository, choose **Add file → Upload files**.
3. Upload the project contents with `dist/`, `supabase/`, and `scripts/` kept as folders. Include `.openai/`, `README.md`, `.env.example`, and `.gitignore`. Do not upload `.git/`, secrets, or local `.env` files.
4. Commit the files. Set your static host's publish directory to `dist`.
5. Open `dist/config.js` in GitHub and replace the Supabase URL and public anon/publishable key placeholders. Never add a service-role key to browser code.

## Supabase

1. Create a Supabase project for testing.
2. In **SQL Editor → New query**, paste and run the entire `supabase/migrations/001_financial_approvals.sql` file. It creates the tables, access policies, private receipt bucket, and seeded form options.
3. In **Authentication → URL Configuration**, set Site URL to your deployed website URL and add that URL and `/?confirmed=1` to Redirect URLs. Enable email confirmations.
4. Sign up student, supervisor, and admin users with BYU email addresses. Accounts start as students. Assign trusted roles and teams using the SQL examples in `README.md`.
5. Optional: deploy `supabase/functions/email-supervisor` and set `RESEND_API_KEY` and `EMAIL_FROM` as Supabase secrets. If not configured, request creation still works and the UI reports that supervisor email was not sent.
6. Optional: use `scripts/create-demo-users.mjs` with local environment variables to create real, database-backed demo accounts. Never commit its service-role key or passwords.

Receipt totals and tax can be entered manually. Receipt OCR is not included. Do not use real financial data until you review permissions, configure the project, and test the full flow in a test deployment.
