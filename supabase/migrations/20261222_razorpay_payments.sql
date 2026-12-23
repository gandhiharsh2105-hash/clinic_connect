-- Razorpay appointment payments & doctor payout tracking
-- Run this in the Supabase Dashboard SQL Editor (or via `supabase db push`).

-- 1. Payments table
create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  appointment_id uuid not null references public.appointments(id) on delete cascade,
  patient_id uuid not null references auth.users(id),
  doctor_id uuid not null references auth.users(id),
  amount_paise integer not null check (amount_paise > 0),
  currency text not null default 'INR',
  razorpay_order_id text not null unique,
  razorpay_payment_id text unique,
  razorpay_signature text,
  status text not null default 'created'
    check (status in ('created', 'paid', 'failed', 'refunded')),
  payout_status text not null default 'pending'
    check (payout_status in ('pending', 'settled')),
  error_description text,
  paid_at timestamptz,
  settled_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Prevent paying the same appointment more than once.
create unique index if not exists payments_one_paid_per_appointment
  on public.payments (appointment_id)
  where status = 'paid';

create index if not exists payments_patient_id_idx
  on public.payments (patient_id);

create index if not exists payments_doctor_id_idx
  on public.payments (doctor_id);

create index if not exists payments_appointment_id_idx
  on public.payments (appointment_id);

-- Auto-update updated_at on row modification.
create or replace function public.set_payments_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists trg_payments_updated_at on public.payments;
create trigger trg_payments_updated_at
  before update on public.payments
  for each row
  execute function public.set_payments_updated_at();

-- 2. Explicit grants & Row Level Security
-- Ensure Edge Functions (service_role) have full access to payments and can
-- read/update appointments, while authenticated clients can only read their own
-- payment rows.
grant usage on schema public to service_role;
grant select, update on public.appointments to service_role;
grant select, insert, update, delete on public.payments to service_role;
grant select on public.payments to authenticated;

alter table public.payments enable row level security;

drop policy if exists "Patients can view own payments" on public.payments;
create policy "Patients can view own payments"
  on public.payments
  for select
  to authenticated
  using (auth.uid() = patient_id);

drop policy if exists "Doctors can view own appointment payments" on public.payments;
create policy "Doctors can view own appointment payments"
  on public.payments
  for select
  to authenticated
  using (auth.uid() = doctor_id);

-- 3. Optional doctor payout summary view (inherits caller's RLS via security_invoker)
create or replace view public.doctor_payout_summary
with (security_invoker = true)
as
select
  doctor_id,
  count(*) filter (where status = 'paid') as paid_count,
  coalesce(sum(amount_paise) filter (where status = 'paid'), 0) as total_earned_paise,
  coalesce(sum(amount_paise) filter (where status = 'paid' and payout_status = 'pending'), 0) as pending_payout_paise,
  coalesce(sum(amount_paise) filter (where status = 'paid' and payout_status = 'settled'), 0) as settled_payout_paise
from public.payments
group by doctor_id;

-- NOTE: Make sure `appointments.payment_status` allows the value 'paid'.
-- If you created a CHECK constraint on `appointments.payment_status` that only
-- allows ('unpaid', 'paid_demo'), update it to include 'paid'.
-- Example:
--   alter table public.appointments drop constraint if exists appointments_payment_status_check;
--   alter table public.appointments add constraint appointments_payment_status_check
--     check (payment_status in ('unpaid', 'paid', 'paid_demo', 'refunded'));
