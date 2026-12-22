# React + TypeScript + Vite

## Supabase setup

For the complete current schema, run [`supabase-complete.sql`](./supabase-complete.sql).
For moving an existing project with its data and user accounts, follow
[`SUPABASE-MIGRATION.md`](./SUPABASE-MIGRATION.md) before starting the app.

The inventory UI persists products and stock movements in Supabase. Before the
first run, open the project's Supabase SQL Editor and run
[`supabase-schema.sql`](./supabase-schema.sql). This creates the tables, browser
policies, and the atomic `record_movement` function used by receipts and sales.

## Delete movement logs

Run [`supabase-delete-movement.sql`](./supabase-delete-movement.sql) in Supabase
SQL Editor before using the movement log's **Delete** action, including on new
installations. Deletion requires confirmation and atomically reverses the receipt
or shipment's stock adjustment. Receipts cannot be deleted if this would make
available stock negative. Failed deletions leave both the log and stock unchanged.

Existing installations must rerun this script to fix the “Movement not found”
error caused by locking movements without an UPDATE policy. The function now
uses DELETE RETURNING under the existing delete policy; stock validation failures
roll back the entire operation. The activity log uses a trash icon with a tooltip.

## Product display order

Inventory displays **Forecast shipments (14 days)** as twice the saved weekly
usage. Weekly usage automatically totals shipments from the last 7 completed
calendar days (Asia/Manila). Receipts,
manual quantity adjustments, today's incomplete day, and future shipments are
excluded. Adding or deleting shipment logs updates usage, forecasts, and restock
thresholds; the window also advances while the app is open. Products with no
completed shipment history use the initial weekly estimate from the product editor.
Products with older history but no shipments in the window show zero. All movement
pages are loaded so the database's row limit does not truncate the calculation.
No database column or SQL migration is needed. All products, including Berberine,
use the same automatic calculation. A weekly total of 2,140 produces a two-week
forecast of 4,280; both change as the shipment window advances.
All products use calendar-day lead-time demand for
minimum stock: ceil(weekly / 7 × lead days). Maximum adds four weeks of usage.
Products with demand at or below minimum stock are flagged for restock, with a
suggested order equal to maximum minus current stock. Products with zero demand
do not generate orders. Berberine with a 28-day lead time has min/max 8,560 / 17,120.

For existing inventory, run [`supabase-berberine-usage.sql`](./supabase-berberine-usage.sql)
in Supabase SQL Editor to set Berberine's weekly average to 2,140 and lead time to
28 days. The calendar-day calculated min/max is 8,560 / 17,120.

For an existing installation, run [`supabase-product-order.sql`](./supabase-product-order.sql)
in Supabase SQL Editor before deploying this version. New installations can run the
full schema as usual. The migration preserves the existing creation order, adds an
atomic reorder function, and sets Label Roll (LAB-001) weekly usage to 3,500.
Use **Manage products** in Inventory to choose positions and save the shared order.
New products appear at the end of the list.

## Sign-in and access

The app uses native Supabase email/password authentication with persistent sessions,
automatic token refresh, and sign-out. Inventory is mounted only after sign-in;
database and order requests carry the user's access token.

1. Run `supabase-schema.sql` in Supabase SQL Editor, including for an existing
   installation. It replaces anonymous inventory policies with authenticated
   policies and restricts the stock movement function to signed-in users.
2. Enable Email under Authentication ? Sign In / Providers. Create team accounts
   under Authentication ? Users ? Add user (existing accounts work).
3. Disable public sign-ups in Supabase for this internal workspace. All authenticated
   accounts in this project can read and update shared inventory and retrieve orders.
4. Configure `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` on the API server,
   using the same project as the frontend. Restart/redeploy both services.

Copy `.env.example` to `.env.local` and set the project URL and publishable key.
The secret key is server-only and is never included in the browser bundle.

```sh
npm install
npm run dev
```

This template provides a minimal setup to get React working in Vite with HMR and some ESLint rules.

Currently, two official plugins are available:

- [@vitejs/plugin-react](https://github.com/vitejs/vite-plugin-react/blob/main/packages/plugin-react) uses [Oxc](https://oxc.rs)
- [@vitejs/plugin-react-swc](https://github.com/vitejs/vite-plugin-react/blob/main/packages/plugin-react-swc) uses [SWC](https://swc.rs/)

## React Compiler

The React Compiler is not enabled on this template because of its impact on dev & build performances. To add it, see [this documentation](https://react.dev/learn/react-compiler/installation).

## Expanding the ESLint configuration

If you are developing a production application, we recommend updating the configuration to enable type-aware lint rules:

```js
export default defineConfig([
  globalIgnores(['dist']),
  {
    files: ['**/*.{ts,tsx}'],
    extends: [
      // Other configs...

      // Remove tseslint.configs.recommended and replace with this
      tseslint.configs.recommendedTypeChecked,
      // Alternatively, use this for stricter rules
      tseslint.configs.strictTypeChecked,
      // Optionally, add this for stylistic rules
      tseslint.configs.stylisticTypeChecked,

      // Other configs...
    ],
    languageOptions: {
      parserOptions: {
        project: ['./tsconfig.node.json', './tsconfig.app.json'],
        tsconfigRootDir: import.meta.dirname,
      },
      // other options...
    },
  },
])

```

You can also install [eslint-plugin-react-x](https://npmx.dev/package/eslint-plugin-react-x) and [eslint-plugin-react-dom](https://npmx.dev/package/eslint-plugin-react-dom) for React-specific lint rules:

```js
// eslint.config.js
import reactX from 'eslint-plugin-react-x'
import reactDom from 'eslint-plugin-react-dom'

export default defineConfig([
  globalIgnores(['dist']),
  {
    files: ['**/*.{ts,tsx}'],
    extends: [
      // Other configs...
      // Enable lint rules for React
      reactX.configs['recommended-typescript'],
      // Enable lint rules for React DOM
      reactDom.configs.recommended,
    ],
    languageOptions: {
      parserOptions: {
        project: ['./tsconfig.node.json', './tsconfig.app.json'],
        tsconfigRootDir: import.meta.dirname,
      },
      // other options...
    },
  },
])

```

## Location stock

Run supabase-location-stock.sql once after supabase-location-actions.sql before deploying this update. It enables atomic stock receipts from the complete Overview catalog and removes the existing Berberine location stock, preserving Overview quantities and activity history. Inventory's Add product opens the shared catalog form; Add stock receives units into Storage or Clinic independently of Overview stock.


## Delete location activity

Run supabase-delete-location-movement.sql to enable deletion of Added, Transfer, Stock added, Adjusted, and Deleted activity entries. Confirmation explains that this removes history only and leaves Storage and Clinic stock unchanged, including when the product was already deleted. Overview Receipt and Shipment deletion continues to reverse stock adjustments.

