-- Replace the task / task_public table pair with task_raw (the full,
-- teacher-editable table) + task (a view over task_raw exposing only the
-- published subset).
--
-- Before: task = raw/working table, task_public = a separate table kept in
-- sync by copying published rows over from task. Every app in this shared DB
-- (this one included) read straight from task, bypassing task_public
-- entirely — there was no actual publish boundary in practice.
--
-- After: task_raw is the only base table. task is a view filtered to
-- status = 'published', so there is no copy step to forget and no way for
-- a consumer of `task` to see draft/archived rows. `status` is authoring
-- workflow metadata and is deliberately not exposed through the view;
-- `answer_key` IS exposed (unlike the old task_public), since this app's
-- teacher-facing task preview needs it to show solutions.
--
-- security_invoker = true (Postgres 15+) makes the view enforce whatever
-- RLS applies to task_raw for the querying role, instead of running with
-- the view owner's privileges — avoids the classic "views silently bypass
-- RLS" trap. RLS policies on task_raw itself are out of scope for this
-- migration (they're owned by the teacher-admin app being rebuilt).
--
-- Run once in the Supabase SQL Editor (or via `supabase db push`).

alter table if exists public.task rename to task_raw;

-- task_public turned out to already be a view (not a table, as originally
-- assumed) in the live database, so it's dropped accordingly.
drop view if exists public.task_public;

create view public.task
with (security_invoker = true)
as
select
  id,
  quest_id,
  type,
  difficulty,
  content,
  answer_key,
  xp_value,
  locale
from public.task_raw
where status = 'published';

-- Preserve the read access the old task_public / task tables had.
grant select on public.task to anon, authenticated;
grant select on public.task_raw to authenticated;
