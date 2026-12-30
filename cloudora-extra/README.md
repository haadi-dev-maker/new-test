# Cloudora (demo)

Demo hosting and domain platform: Next.js, Tailwind CSS, Supabase, Vercel.
No domain is registered, no service is activated and no payment is taken.

## Run locally
    npm install
    npm run dev

## Database setup
1. Create a free Supabase project.
2. Run `supabase/schema.sql` in the SQL Editor (new, empty project only).
3. Authentication > URL Configuration: set Site URL to your site and add `<site>/account` to Redirect URLs.
4. Register on the site, then make yourself admin in the SQL Editor:

       update public.profiles set role='admin'
       where id=(select id from auth.users where email='you@example.com');

## Environment variables
None. The Supabase URL and publishable key are written in `lib/db.ts`,
`app/account/page.tsx`, `app/admin/page.tsx` and `app/admin/prices/page.tsx`.
Change them there for another project. Never put the service role key in code.

## Deploy
Push to GitHub, then connect the repository in Vercel (Project > Settings > Git).

## Pages
`/` home, `/account` customer dashboard, `/admin` orders and tickets, `/admin/prices` prices.

## Still needed for real service (paid or approval)
Domain registrar API, hosting provisioning, business email provider, payment gateway, custom SMTP.
