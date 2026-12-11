# CrumbFlow — Biscuit Manufacturing CRM and Distributor Portal

A responsive React/TypeScript business management application with an editorial biscuit wholesale storefront, secure Supabase authentication, an administrative back-office, production operations, and customer orders. Its **own logo** is created with CSS shapes and typography, so no external logo asset is necessary.

## Main features

- **Staff dashboard:** operations overview, sales order value, active manufacturing, low-stock materials, shortcuts and a clearly labeled illustrative trend chart.
- **CRM:** customers and distributors, lead pipeline, customer credit terms, sales follow-up tasks.
- **Catalog:** categories, biscuit SKUs, flavours, weights, pricing, publish/unpublish toggle, product image URLs, stock quantities.
- **Manufacturing:** ingredients, materials, packaging, suppliers, recipe/BOM quantities per batch, production batches, batch quality checks, stock ledger.
- **Supply chain:** purchase orders, purchase order lines, supplier deliveries/receipts and dispatch status.
- **Sales and finance:** sales orders, line items, invoices, payments, CSV export, real-data summary reports.
- **Content manager:** editable hero and value propositions of the public distributor portal.
- **Wholesale front end:** animated hero, collection, category filters, search, quantity-adjustable shopping cart, customer login/signup, order placement, order-history dialog, responsive laptop/tablet/mobile layout.
- **Access:** public browsing, customer login, staff login, admin role assignment via Supabase, row-level security and an authenticated order-creation RPC.

## First run (Windows, Mac or Linux)

1. Install Node.js 20.19+ or 22+.
2. Unzip the source and open the `biscuit-crm` folder in VS Code.
3. In VS Code Terminal run:

   ```bash
   npm install
   npm run dev
   ```

4. Visit the local address shown by Vite (normally `http://localhost:5173`).
5. `http://localhost:5173/` is the distributor storefront. `http://localhost:5173/admin` is the staff dashboard.

**Demo mode:** without `.env.local`, there are editable illustrative records in localStorage. Authentication is not real in demo mode. Cart and order placement are demonstrations only, not business transactions. A demo order will be assigned to the first demo customer. Refreshing preserves browser-local records.

## Connect Supabase

1. Create a Supabase project at https://supabase.com.
2. Open Supabase **SQL Editor** and execute all of `supabase/ALL_SUPABASE_QUERIES.sql` (same contents provided separately as `CrumbFlow_Supabase_All_Queries.txt`). It creates your tables, indexes, role helpers, policies, product image bucket, sample categories/page blocks and order/stock routines.
3. Copy `.env.example` into `.env.local` and replace with your project's URL and **publishable/anon** key.
4. Restart `npm run dev`. Your app now uses live Supabase. Its dashboard initially has no real customers, products, stock or orders; enter those via admin.
5. In Supabase **Authentication → Users**, create your owner account (or sign up as a user). Supabase defaults new users to `customer` for security.
6. Assign owner role from **SQL Editor**, after replacing the email:

   ```sql
   update public.profiles
   set role = 'admin'
   where id = (select id from auth.users where email = 'owner@yourcompany.com');
   ```

7. Refresh/sign in to `/admin`. Only admin/manager may edit site content and team roles. Other approved staff roles can edit operational data; viewers cannot edit; customers cannot enter the staff workspace.
8. Create a customer business in **Customers & distributors**. Have its distributor register through the portal, or create the distributor Auth user. In **Team & access**, assign the customer's `customer_id` UUID to that user (or via SQL as below). Set role to `customer`:

   ```sql
   update public.profiles
   set customer_id = 'REPLACE_WITH_CUSTOMER_UUID', role = 'customer'
   where id = (select id from auth.users where email = 'partner@example.com');
   ```

9. Add categories/products and mark them `active` and `published` to display in the storefront.
10. Confirm Auth email settings and redirect URL allowlist for your deployment domain. Set up SMTP for production email delivery.

## Order and stock processes

- A distributor's order calls `place_distributor_order`. PostgreSQL verifies login, active linked customer, positive quantities and **current prices**, then creates the order + lines atomically.
- Sale orders do **not** decrease finished-product stock when created. Finished goods are reduced when a **dispatch** becomes `shipped` or `delivered`.
- Define a recipe/BOM for the SKU, add the batch, inspect it in **Quality assurance**, and record a `pass` before changing the production batch status to `completed`. This consumes one BOM batch of ingredients and receives the good finished packs into finished stock.
- Add purchase order lines and change the purchase order to `received` to receive raw-material inventory. Each automated movement creates a stock ledger record. Do not receive POs or complete batches before entering their lines.
- Catalog prices and materials quantities are manually editable by approved staff in this starter. To meet strict accounting or GMP standards, replace direct stock editing with audited stock-adjustment/approval workflows.
- `sales_order_items.line_total` and `purchase_order_items.line_total` are **generated database columns**. The order and purchase totals recalculate whenever their line records change. They are displayed read-only.
- Invoices and payments are manual entries; there is no payment gateway, tax engine, invoice PDF or automatic debt reconciliation yet.

## Production readiness / honest boundaries

This is a functional full-stack **starter project**, not an audited ERP implementation. Before business deployment: configure email/SMTP, backup policy, input and approval workflows, freight/tax rules, QA standards, batch recall/traceability, staff role-specific privileges, accounting and testing. For stricter financial integrity, never allow broad write access to prices, totals or physical stock; use stored procedures and approval workflows with audit trails.

Product photo fields accept public URLs. A Supabase `product-images` bucket and file policies are provisioned by SQL, but a dedicated in-app drag-and-drop uploader is not included. Demo product images use Unsplash URLs and need replacing with genuine company photography. The brand is a fictional sample; replace customer-facing branding and contact/legal content before publishing.

### Source structure

- `src/App.tsx` — frontend, CRM modules, admin dashboard, analytics, cart, sign-in and order flows.
- `src/data.ts` — module schemas, editable form metadata and illustrative demo records.
- `src/store.ts` — Supabase + demo data layer and secure checkout invocation.
- `src/style.css` — comprehensive styling and responsive behavior.
- `supabase/ALL_SUPABASE_QUERIES.sql` — full Postgres schema, functions, triggers, RLS, storage policies.
- `.env.example` — required public Supabase variables. **Never put your service_role/secret key in the web application.**

### Build and deployment

```bash
npm run build
npm run preview
```

Deploy the `dist/` directory to any static host that supports SPA history fallbacks (map `/admin/*` to `/index.html`). Set both `VITE_SUPABASE_...` variables in the deployment environment and rebuild. Add your deployed domain to Supabase Authentication URL configuration. The app is **not deployed** by this package.
