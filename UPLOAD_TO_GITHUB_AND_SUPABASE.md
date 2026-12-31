# Add the Financial Approvals app to GitHub and Supabase

This project has two parts: the website files under `dist/` and the database setup under `supabase/migrations/`.

## 1. Add the app to GitHub

1. Download and extract `sorensen-financial-approvals-github.zip`.
2. In your GitHub repository, choose **Add file → Upload files**.
3. Upload the extracted project contents, keeping the `dist/` and `supabase/` folders in place. Do not upload `.git/` or `.env` files.
4. Commit the uploaded files to your repository.

If you already have this project checked out locally, use its existing `sorensen-site/` folder instead of uploading the ZIP contents again.

## 2. Create the Supabase database

1. Open your Supabase project and go to **SQL Editor → New query**.
2. Open `supabase/migrations/001_financial_approvals.sql` from this project.
3. Paste the complete file into the SQL Editor and choose **Run**.

This migration creates the profile, request, history, receipt metadata, notes, notification, and form-option tables, enables the included row-level security policies, creates a private `receipts` Storage bucket, and seeds expense-item options. It does not create demo logins; sign up with each test account, then assign supervisor/admin roles from a trusted Supabase SQL Editor session as described in `README.md`.

## 3. Connect the website to Supabase

1. In Supabase, open **Project Settings → API** and copy the Project URL and the public anon/publishable key.
2. In GitHub, open `dist/config.js` and replace the two placeholder values:

```js
window.SORENSEN_SUPABASE = {
  url: 'https://YOUR_PROJECT.supabase.co',
  anonKey: 'YOUR_SUPABASE_PUBLISHABLE_OR_ANON_KEY'
};
```

Use the public anon/publishable key only. Never put a service-role key in `dist/config.js` or any browser file.

## 4. Publish the website

The app is a static site. Configure your hosting service to publish the `dist/` directory. Set the Supabase Auth Site URL to the published website address and add that address and its `/?confirmed=1` version to the allowed redirect URLs. Enable email confirmations and configure an email provider in Supabase.

## Scope of this build

The current app implements signup/sign-in, request creation and listing, supervisor decisions, admin reconciliation fields, request history, RLS, and in-app notifications. The README lists features that are not implemented yet. The site is not connected to a Supabase project until you replace the placeholders in `dist/config.js`.
