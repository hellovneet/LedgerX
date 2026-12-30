# LedgerX — Multi-user Cloud Billing

Dark-theme billing suite: invoices, customers, products/services, payments, hostel/library/college fee receipts, expenses and reports.

## Architecture — both models supported

- One organization can have multiple users sharing the same records.
- One account can belong to multiple organizations, each with isolated data and its own team.
- Supabase Auth email/password authentication.
- Organization-scoped PostgreSQL data with Row Level Security.
- Roles: Owner, Admin, Accountant, Staff and Viewer.
- Realtime subscription updates connected teammates' workspace.
- Invite-code joining; owner/admin can add an already-registered user by email.

## Setup

1. Create a Supabase project.
2. Run the complete `supabase-schema.sql` in Supabase SQL Editor.
3. In Authentication settings, set your Site URL and allowed redirect URLs.
4. Copy Project URL and the public anon/publishable key from Project Settings → API.
5. Open `index.html` → Settings & Cloud, save the URL/key.
6. Create an account and sign in. Confirm email first if your Supabase project requires it.
7. Create an organization. To share it, send its invite code to teammates.
8. Teammates sign up/sign in and join using the code. Alternatively, owner/admin can add an existing registered account by email.
9. Switch organizations in Settings. Each organization has independent business records.

## Roles

| Role | Capabilities |
|---|---|
| Owner | Full workspace and team control |
| Admin | Workspace and team administration |
| Accountant | Edit billing/financial workspace |
| Staff | Create/edit workspace records |
| Viewer | Read-only |

Postgres RLS is the security boundary; frontend checks are convenience only.

## Deploy

Deploy this folder as a static site on Vercel. Configure the deployed domain in Supabase Auth Site URL and redirect URLs. `vercel.json` is included.

## Production checklist

This is a functional starter, not a compliance-certified accounting platform. Before production use with sensitive/high-volume data, add MFA, SMTP, audit log, backup/restore, soft deletes, transaction-safe invoice numbering, normalized invoice/line-item tables, conflict resolution and a reviewed role matrix. Invite codes grant join access; share them carefully and rotate/restrict them if exposed. Never place a service-role key in frontend code.