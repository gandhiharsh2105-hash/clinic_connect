-- Doctor UPI ID + Real Direct UPI advance payments (alongside Razorpay)
-- Run this in the Supabase Dashboard SQL Editor.

-- 1. Add UPI ID column to doctors table
alter table public.doctors
  add column if not exists upi_id text;

alter table public.doctors
  drop constraint if exists doctors_upi_id_format_check;

alter table public.doctors
  add constraint doctors_upi_id_format_check
  check (
    upi_id is null
    or upi_id = ''
    or upi_id ~ '^[a-zA-Z0-9._-]{2,255}@[a-zA-Z]{2,64}$'
  );

-- 2. Extend payments table to track both Razorpay and Direct UPI payments
alter table public.payments
  alter column razorpay_order_id drop not null;

alter table public.payments
  add column if not exists payment_method text not null default 'razorpay';

alter table public.payments
  add column if not exists doctor_upi_id text;

alter table public.payments
  add column if not exists upi_utr text;

alter table public.payments
  drop constraint if exists payments_payment_method_check;

alter table public.payments
  add constraint payments_payment_method_check
  check (payment_method in ('razorpay', 'direct_upi'));

-- Allow 'pending_verification' in payments.status
alter table public.payments
  drop constraint if exists payments_status_check;

alter table public.payments
  add constraint payments_status_check
  check (status in ('created', 'pending_verification', 'paid', 'failed', 'refunded'));

-- Prevent reusing the same UTR across multiple non-failed payments
create unique index if not exists payments_unique_upi_utr
  on public.payments (upi_utr)
  where upi_utr is not null and status <> 'failed';

-- Prevent multiple active pending_verification rows per appointment
create unique index if not exists payments_one_pending_upi_per_appointment
  on public.payments (appointment_id)
  where status = 'pending_verification';

-- 3. Update appointments.payment_status check constraint if it exists
do $$
begin
  if exists (
    select 1 from pg_constraint
    where conrelid = 'public.appointments'::regclass
      and conname = 'appointments_payment_status_check'
  ) then
    alter table public.appointments drop constraint appointments_payment_status_check;
    alter table public.appointments add constraint appointments_payment_status_check
      check (payment_status in ('unpaid', 'pending_verification', 'paid', 'paid_demo', 'refunded'));
  end if;
end $$;

-- 4. RPC: Patient submits UTR proof after paying doctor's UPI ID directly
create or replace function public.submit_direct_upi_payment(
  p_appointment_id uuid,
  p_upi_utr text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_utr text := upper(regexp_replace(coalesce(p_upi_utr, ''), '\s+', '', 'g'));
  v_appt record;
  v_doctor_upi text;
begin
  if v_user_id is null then
    raise exception 'Please login first.';
  end if;

  if v_utr !~ '^[A-Z0-9]{8,30}$' then
    raise exception 'Enter a valid UPI Reference / UTR number (8-30 letters/digits).';
  end if;

  select id, patient_id, doctor_id, status, payment_status
  into v_appt
  from public.appointments
  where id = p_appointment_id;

  if not found then
    raise exception 'Appointment not found.';
  end if;

  if v_appt.patient_id <> v_user_id then
    raise exception 'You are not authorized to pay for this appointment.';
  end if;

  if lower(coalesce(v_appt.status, '')) <> 'approved' then
    raise exception 'Payment is available only after doctor approval.';
  end if;

  if lower(coalesce(v_appt.payment_status, 'unpaid')) <> 'unpaid' then
    raise exception 'This appointment already has a payment submitted or completed.';
  end if;

  select nullif(trim(upi_id), '')
  into v_doctor_upi
  from public.doctors
  where id = v_appt.doctor_id;

  if v_doctor_upi is null then
    raise exception 'Doctor has not configured a UPI ID yet.';
  end if;

  insert into public.payments (
    appointment_id,
    patient_id,
    doctor_id,
    amount_paise,
    currency,
    payment_method,
    doctor_upi_id,
    upi_utr,
    status,
    payout_status
  ) values (
    v_appt.id,
    v_appt.patient_id,
    v_appt.doctor_id,
    5000,
    'INR',
    'direct_upi',
    v_doctor_upi,
    v_utr,
    'pending_verification',
    'settled'
  );

  update public.appointments
  set payment_status = 'pending_verification'
  where id = v_appt.id
    and patient_id = v_user_id;

  return jsonb_build_object(
    'ok', true,
    'status', 'pending_verification',
    'upi_utr', v_utr,
    'doctor_upi_id', v_doctor_upi
  );
end;
$$;

-- 5. RPC: Doctor confirms or rejects receipt of a patient's Direct UPI payment
create or replace function public.verify_direct_upi_payment(
  p_appointment_id uuid,
  p_approve boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_appt record;
  v_payment_id uuid;
begin
  if v_user_id is null then
    raise exception 'Please login first.';
  end if;

  select id, doctor_id, payment_status
  into v_appt
  from public.appointments
  where id = p_appointment_id;

  if not found then
    raise exception 'Appointment not found.';
  end if;

  if v_appt.doctor_id <> v_user_id then
    raise exception 'You are not authorized to verify this payment.';
  end if;

  select id
  into v_payment_id
  from public.payments
  where appointment_id = p_appointment_id
    and payment_method = 'direct_upi'
    and status = 'pending_verification'
  order by created_at desc
  limit 1;

  if v_payment_id is null then
    raise exception 'No pending UPI payment found for this appointment.';
  end if;

  if p_approve then
    update public.payments
    set status = 'paid',
        payout_status = 'settled',
        paid_at = now(),
        settled_at = now(),
        error_description = null
    where id = v_payment_id;

    update public.appointments
    set payment_status = 'paid'
    where id = p_appointment_id
      and doctor_id = v_user_id;

    return jsonb_build_object('ok', true, 'status', 'paid');
  else
    update public.payments
    set status = 'failed',
        error_description = 'Doctor could not verify UPI receipt.'
    where id = v_payment_id;

    update public.appointments
    set payment_status = 'unpaid'
    where id = p_appointment_id
      and doctor_id = v_user_id;

    return jsonb_build_object('ok', true, 'status', 'unpaid');
  end if;
end;
$$;

grant execute on function public.submit_direct_upi_payment(uuid, text) to authenticated;
grant execute on function public.verify_direct_upi_payment(uuid, boolean) to authenticated;
