# Lumina admin — task review app

A static (no build step, no backend) web app for teachers to review, edit,
and duplicate AI-generated tasks, talking directly to Supabase.

## 1. Configure

Edit `config.js` with your Supabase project's URL and anon (public) key —
find both under **Project Settings → API**. The anon key is *meant* to be
public in a client-side app like this one: it grants no access on its own.
Every permission is enforced by the Row Level Security policies on your
tables, not by keeping this key secret.

## 2. Apply the role/RLS migration

Some teachers will have a quest manager role, which means they can edit
AI-generated tasks in the quests. Grant this role in Supabase. Here's how.
Promote a teahcer once they're invited:
```sql
update public.profiles set role = 'quest_manager' where id =
  (select id from auth.users where email = 'kerdesfelelos@iskola.hu');
```

## 3. Authentication — password login, invite-only, Resend for email

Teachers sign in with **email + password** (`supabase.auth.signInWithPassword`).
Accounts are never self-registered — an admin invites each teacher, and the
invite/reset emails are delivered through **Resend** rather than Supabase's
built-in mailer (which is shared, rate-limited, and meant for testing only).

### Invite teachers explicitly — no public sign-up

Accounts are created by an admin, never through this app:

1. **Authentication → Users → Invite user** in the Supabase dashboard, or
   `supabase.auth.admin.inviteUserByEmail()` from a trusted script — never
   from this static app, since that requires the `service_role` key, which
   must never ship to a browser.
2. **Confirm public sign-ups stay off.** Authentication → Providers → Email
   should have **Confirm email** enabled and self-serve sign-up disabled, so
   the only way in is via an admin-sent invite.
3. **Promote their role.** A new user's `profiles` row defaults to
   `role = 'student'` via the `handle_new_user` trigger. Run one SQL
   statement per teacher:
   ```sql
   update public.profiles set role = 'teacher' where id =
     (select id from auth.users where email = 'tanar@iskola.hu');
   ```
   (or `role = 'admin'` for the smaller group who should also be able to
   delete tasks, not just archive them). This app already reads that role
   and shows an "access denied" screen to anyone still at `student`.

### First login: setting a password

Clicking the invite link (or a "forgot password" reset link) signs the
teacher in with a temporary session and no password set yet. The app
detects this via Supabase's `PASSWORD_RECOVERY` auth event and shows a
dedicated "Jelszó beállítása" (set password) screen
(`supabase.auth.updateUser({ password })`) before letting them into the
app proper — they never see the task list without a password chosen.
From then on, they use the normal email + password form to sign in, with
a "Elfelejtetted a jelszavad?" link for resets
(`supabase.auth.resetPasswordForEmail`).

### Route Supabase's auth emails through Resend

Supabase Auth still owns the confirmation/invite/reset *flow* — you're
only swapping who actually delivers the email. This is dashboard
configuration, not app code:

1. In Resend, verify a sending domain (add the SPF/DKIM DNS records it
   gives you) and grab an API key.
2. In Supabase: **Authentication → Settings → SMTP Settings** → enable
   custom SMTP, and fill in Resend's SMTP relay:
   - Host: `smtp.resend.com`
   - Port: `465` (or `587`)
   - Username: `resend`
   - Password: your Resend API key
   - Sender email/name: an address on your verified domain
3. Optionally customize the wording in **Authentication → Emails** (the
   confirm-signup, invite, and reset-password templates) — Supabase still
   renders these, Resend just sends them.
4. Consider raising **Authentication → Rate Limits** now that you're not
   sharing Supabase's default mailer quota.

The Resend API key and SMTP password live only in the Supabase dashboard —
they're never part of this repo or `config.js`.

### If your teachers already have school Google accounts

If the school (or your team) uses Google Workspace, **Google OAuth** is a
nice upgrade over passwords later — one click, no email round-trip, and
you can restrict it with Google's `hd` (hosted domain) parameter so only
`@your-school.hu` accounts even show up as an option. It's more setup
(a Google Cloud OAuth consent screen) than password auth, so it's worth
adding once you have more than a handful of teachers, not on day one.

### What NOT to do

- Don't build your own password/session system — Supabase Auth already
  handles this correctly (secure hashing, token storage, refresh, etc.)
  and reinventing it is where most home-grown admin tools get security
  wrong. This app only ever calls `signInWithPassword` /
  `resetPasswordForEmail` / `updateUser` — it never sees a plaintext
  password outside the input field the browser already handles.
- Don't put the Resend API key or SMTP password anywhere in this repo —
  they belong in Supabase's dashboard settings, not `config.js`.
- Don't gate access by hiding the app's URL — it's a static site, the URL
  isn't a secret, and anyone could find it. Access control has to happen
  at the data layer (RLS + role check), which is what's already in place.

## 4. Run it

Any static file host works — this is plain HTML/CSS/JS, no build step:

- **Local testing**: `npx serve .` (or any static server) — not
  `file://`, since Supabase's auth redirect needs a real `http(s)://` origin.
- **Production**: Netlify, Vercel, Cloudflare Pages, or GitHub Pages — drag
  the folder in, or connect the repo. Whichever domain you deploy to,
  add it as a **Redirect URL** in Supabase's **Authentication → URL
  Configuration**, or invite/reset links won't be able to complete sign-in.

## What the app does

- Pick a world → quest, see all its tasks with difficulty, type, status, XP.
- **Szerkeszt (Edit)** — opens a form tailored to the task's type (numeric
  fields, multiple-choice options + correct answer, true/false, ordering
  steps, or a free-text sample solution), plus shared fields: stem,
  hints, difficulty, XP, and status.
- **Másol (Duplicate)** — clones a task into a new draft you can tweak and
  save as a separate row, without touching the original.
- **+ Új feladat (New task)** — blank task for the selected quest; only
  here can you choose the task type, since changing type after creation
  would leave `content`/`answer_key` in an inconsistent shape.
- **Archivál (Archive)** — available on any task you can edit (your own,
  or any task if you're a quest manager/admin). Soft-removes it (`status =
  'archived'`) rather than hard-deleting it, so nothing referencing it
  (e.g. a boss fight) breaks. Hard delete isn't exposed in this app —
  only an admin can do that directly in the database, on the rare
  occasion it's actually needed.
- Tasks you can't edit (someone else's, and you're not a quest manager or
  admin) open in a read-only view instead — every field is visible but
  disabled, with no Save button, so you can inspect an AI-generated task's
  hints and answer key without being offered an edit the database would
  reject anyway.
- Ordering tasks: enter the steps in the *correct* order — the app
  shuffles them before saving, so what you type isn't what students see.
