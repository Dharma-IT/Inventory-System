# Supabase project migration

Local `.env.local` now targets `https://yqzxccwjoshptgxyzhze.supabase.co`.
The URL must be the project root: clients append `/rest/v1/` themselves.
The previous environment is retained in `.env.before-supabase-change.local`.
Both files are ignored by Git. The secret key is server-only.

## SQL for a new installation

Run `supabase-complete.sql` in the new project's SQL Editor. It creates all
four application tables, RLS policies, and all eight RPC functions with the
same signatures and behavior used by the app:

- `products`, `movements`, `location_products`, `location_movements`
- `record_movement`, `delete_movement`, `reorder_products`
- `add_location_product`, `transfer_location_product`, `change_location_product`
- `add_location_stock`, `delete_location_movement`

This script contains no inventory seeds or historical stock cleanup. In
particular, it does not delete Berberine location stock or override weekly usage.
It does not migrate data or create Supabase Auth accounts by itself.

## Recommended migration: preserve the live database

Use the actual source database schema and data for the migration. This also
preserves changes made directly in Supabase that might not be in this repository.
Do this into a fresh target, BEFORE running the application or seeding inventory.
Do not run the complete schema first when restoring an exported source schema;
duplicate policies and constraints can make a schema restore fail.

1. Keep the old project active. Pause inventory writes and stop local app/API
   processes during the final export. Do not allow users to write to either
   project until verification is finished. The app seeds sample products when
   the product table is empty, so do not open it on an empty target.
2. Obtain the OLD and NEW Postgres connection strings from each project's
   **Connect** panel, including database passwords. These are different from
   the API publishable/secret keys. Use direct connections or the session
   pooler, with SSL. Store them locally as `OLD_DB_URL` and `NEW_DB_URL`.
3. Install Supabase CLI, Docker Desktop, and PostgreSQL `psql`. Place exports
   outside the repository, or in the ignored `migration-backup/` directory.
4. Follow the official backup/restore procedure below. Check each exit code;
   stop immediately if a command fails. Review the schema and roles exports
   before restoring. Custom roles, extensions, managed-schema customizations,
   and Vault use need the additional steps in the linked guide.

PowerShell, from the repository root (current Supabase CLI v3 syntax):

```powershell
New-Item -ItemType Directory -Force migration-backup | Out-Null
supabase db dump --remote="$env:OLD_DB_URL" --role-only -f migration-backup/roles.sql
supabase db dump --remote="$env:OLD_DB_URL" -f migration-backup/schema.sql
supabase db dump --remote="$env:OLD_DB_URL" --data-only --use-copy -x storage.buckets_vectors -x storage.vector_indexes -f migration-backup/data.sql

# Run only after all exports succeed and the target is confirmed fresh.
psql --dbname="$env:NEW_DB_URL" --single-transaction --variable ON_ERROR_STOP=1 --file migration-backup/roles.sql --file migration-backup/schema.sql --command 'SET session_replication_role = replica' --file migration-backup/data.sql
```

Use the complete data export, including Auth data, to preserve user accounts
and password hashes. Do not restrict the export to `public` if preserving
sign-in accounts. Reconfigure Auth settings separately: enable email/password,
disable public signup for this internal app, and set the site/redirect URLs.
Users should sign in again after cutover. Storage file contents, Edge Functions,
and project configuration require separate migration if used by the source.
The repository uses Shopify directly for orders; keep the Shopify environment
values and API deployment intact.

Source and special-case instructions:
https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore

## Verify before cutover

Run `supabase-verify-migration.sql` against BOTH projects while writes remain
paused. Compare row counts, stock totals, Auth counts, and RPC signatures.
For exact inventory equality, export each table in deterministic ID order from
both databases using the following pattern, then compare the files with
`Compare-Object (Get-Content old-products.csv) (Get-Content new-products.csv)`.
Repeat for all four tables; empty comparison output means identical exports.

```powershell
psql --dbname="$env:OLD_DB_URL" --variable ON_ERROR_STOP=1 --command '\copy (select * from public.products order by id) to old-products.csv csv header'
psql --dbname="$env:NEW_DB_URL" --variable ON_ERROR_STOP=1 --command '\copy (select * from public.products order by id) to new-products.csv csv header'
```

Keep these CSVs outside Git too. Do not replay movements through RPC functions:
that would adjust inventory a second time. Preserve IDs, timestamps, display
positions, current totals, and historical entries exactly as exported.

After data matches, verify sign-in, product editing/reordering, receipts,
shipments, movement deletion and reversal, Storage/Clinic receipts, transfers,
adjustments, activity deletion, forecasts, and Shopify orders. Use a test product
for mutations. The SQL has not been executed against the new project here;
live functional compatibility remains to be verified.

Update the frontend host's `VITE_SUPABASE_URL` and
`VITE_SUPABASE_PUBLISHABLE_KEY`, and the API host's `SUPABASE_URL` and
`SUPABASE_PUBLISHABLE_KEY` to the same new project. Set `SUPABASE_SECRET_KEY`
only on server processes that need administrative access. Rebuild/redeploy the
frontend and restart/redeploy the API. The Node API reads process environment;
for local use, `node --env-file=.env.local server/index.js` loads this file.

Retain the old project and exports until cutover is verified. If validation
fails before writes resume, restore the old deployment environment and restart.
Once the new project accepts writes, reconcile those writes before rolling back
to prevent data loss. Do not rerun historical cleanup scripts after importing.
