# Razorpay Live Auto-Confirmation Setup

This project uses **Razorpay** for the fixed **₹50 advance fee** paid by patients after a doctor approves an appointment. Payments work with **UPI (GPay, PhonePe, Paytm), Cards, Netbanking, and Wallets** and are **automatically confirmed** server-side by Supabase Edge Functions — no manual doctor check required.

Both layers confirm the payment idempotently:
1. **Immediate verification** (`verify-razorpay-payment`): runs right when Razorpay checkout succeeds in the app.
2. **Webhook safety net** (`razorpay-webhook`): runs server-to-server from Razorpay even if the patient closes the app or loses network right after paying.

---

## 1. Enable Live Mode & Generate API Keys in Razorpay
1. Sign in to [Razorpay Dashboard](https://dashboard.razorpay.com/) and complete KYC activation if not already done.
2. Switch the top toggle to **Live Mode** (use **Test Mode** first if you want to dry-run).
3. Go to **Account & Settings → API Keys → Generate Live Key**.
4. Save:
   - `Key ID` (starts with `rzp_live_...`)
   - `Key Secret` (**never** put this in Flutter code!)

## 2. Apply Supabase Database Migrations
In Supabase Dashboard (`btcdoklyzyrrddtbtkfx`) → **SQL Editor → New Query**, run in order:
1. [supabase/migrations/20261222_razorpay_payments.sql](supabase/migrations/20261222_razorpay_payments.sql)
2. [supabase/migrations/20261223_doctor_upi_payments.sql](supabase/migrations/20261223_doctor_upi_payments.sql)

## 3. Set Secrets & Deploy Supabase Edge Functions
From `c:\src\clinic_connect` (with the [Supabase CLI](https://supabase.com/docs/guides/cli) installed and logged in):

```powershell
supabase login
supabase link --project-ref btcdoklyzyrrddtbtkfx

supabase secrets set `
  RAZORPAY_KEY_ID=rzp_live_YOUR_KEY_ID `
  RAZORPAY_KEY_SECRET=YOUR_LIVE_KEY_SECRET `
  RAZORPAY_WEBHOOK_SECRET=YOUR_STRONG_RANDOM_WEBHOOK_SECRET

supabase functions deploy create-razorpay-order
supabase functions deploy verify-razorpay-payment
supabase functions deploy razorpay-webhook --no-verify-jwt
```

> `razorpay-webhook` **must** be deployed with `--no-verify-jwt` because Razorpay calls it without a Supabase user JWT. Security is enforced by verifying the `x-razorpay-signature` HMAC-SHA256 header against `RAZORPAY_WEBHOOK_SECRET`.
>
> `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` are provided automatically by Supabase.

## 4. Configure the Razorpay Webhook
In **Razorpay Dashboard → Account & Settings → Webhooks → Add New Webhook**:
- **Webhook URL:** `https://btcdoklyzyrrddtbtkfx.supabase.co/functions/v1/razorpay-webhook`
- **Secret:** the exact same value you set for `RAZORPAY_WEBHOOK_SECRET`
- **Active Events** (check all 4):
  - `payment.captured`
  - `order.paid`
  - `payment.failed`
  - `refund.processed`

## 5. Rebuild & Run the Flutter App
```powershell
flutter pub get
flutter run
```

> **Note:** `razorpay_flutter` runs on **Android and iOS** only (not Windows/Web).

## 6. How Auto-Confirmation & Doctor Payouts Work
1. Patient pays ₹50 via UPI / Card / Netbanking in Razorpay checkout.
2. Razorpay verifies and captures the payment, then either `verify-razorpay-payment` or `razorpay-webhook` automatically sets:
   - `public.payments.status = 'paid'`
   - `public.appointments.payment_status = 'paid'`
3. The appointment is **fixed immediately** with no manual doctor verification.
4. Funds settle automatically to your Razorpay merchant bank account. Log them as settled for a doctor in SQL Editor when you transfer payouts:

```sql
update public.payments
set payout_status = 'settled',
    settled_at = now()
where doctor_id = '<DOCTOR_UUID>'
  and status = 'paid'
  and payout_status = 'pending';
```

> **Want money auto-split straight to each doctor's own bank account?** Enable **Razorpay Route** in your Razorpay dashboard to create linked accounts per doctor and attach `transfers` during order creation.

## Release Build Note (Android)
ProGuard/R8 rules for Razorpay are included at [android/app/proguard-rules.pro](android/app/proguard-rules.pro). If you enable `minifyEnabled true` in `android/app/build.gradle.kts`, reference that file in `proguardFiles`.
