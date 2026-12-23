import { createClient } from "jsr:@supabase/supabase-js@2";
import { corsHeaders, jsonResponse } from "../_shared/cors.ts";

// Fixed advance fee charged on approved appointments: ₹50.00 (5000 paise).
// Kept server-side so clients can never tamper with the payment amount.
const ADVANCE_AMOUNT_PAISE = 5000;
const CURRENCY = "INR";

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const razorpayKeyId = Deno.env.get("RAZORPAY_KEY_ID");
    const razorpayKeySecret = Deno.env.get("RAZORPAY_KEY_SECRET");

    if (
      !supabaseUrl ||
      !anonKey ||
      !serviceRoleKey ||
      !razorpayKeyId ||
      !razorpayKeySecret
    ) {
      return jsonResponse(
        { error: "Server payment configuration is incomplete." },
        500,
      );
    }

    const authHeader = req.headers.get("Authorization");
    if (!authHeader) {
      return jsonResponse({ error: "Missing authorization header." }, 401);
    }

    // Verify caller identity using their JWT.
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
    });

    const {
      data: { user },
      error: authError,
    } = await userClient.auth.getUser();

    if (authError || !user) {
      return jsonResponse({ error: "Invalid or expired session." }, 401);
    }

    const body = await req.json().catch(() => ({}));
    const appointmentId = String(body.appointment_id ?? "").trim();

    if (!appointmentId) {
      return jsonResponse({ error: "appointment_id is required." }, 400);
    }

    // Admin client for privileged reads/writes (protected by manual checks below).
    const adminClient = createClient(supabaseUrl, serviceRoleKey);

    const { data: appointment, error: appointmentError } = await adminClient
      .from("appointments")
      .select("id, patient_id, doctor_id, status, payment_status")
      .eq("id", appointmentId)
      .maybeSingle();

    if (appointmentError) {
      return jsonResponse({ error: appointmentError.message }, 500);
    }

    if (!appointment) {
      return jsonResponse({ error: "Appointment not found." }, 404);
    }

    if (appointment.patient_id !== user.id) {
      return jsonResponse(
        { error: "You are not authorized to pay for this appointment." },
        403,
      );
    }

    if (String(appointment.status).toLowerCase() !== "approved") {
      return jsonResponse(
        { error: "Payment is available only after doctor approval." },
        409,
      );
    }

    if (String(appointment.payment_status).toLowerCase() !== "unpaid") {
      return jsonResponse(
        { error: "This appointment has already been paid." },
        409,
      );
    }

    // Guard against duplicate paid rows.
    const { data: paidPayment } = await adminClient
      .from("payments")
      .select("id")
      .eq("appointment_id", appointment.id)
      .eq("status", "paid")
      .maybeSingle();

    if (paidPayment) {
      return jsonResponse(
        { error: "This appointment already has a completed payment." },
        409,
      );
    }

    // Reuse an existing unpaid Razorpay order for this appointment if one was already created.
    const { data: existingOrder } = await adminClient
      .from("payments")
      .select("razorpay_order_id, amount_paise, currency")
      .eq("appointment_id", appointment.id)
      .eq("patient_id", user.id)
      .eq("payment_method", "razorpay")
      .not("razorpay_order_id", "is", null)
      .eq("status", "created")
      .eq("amount_paise", ADVANCE_AMOUNT_PAISE)
      .order("created_at", { ascending: false })
      .limit(1)
      .maybeSingle();

    if (existingOrder) {
      return jsonResponse({
        order_id: existingOrder.razorpay_order_id,
        amount: existingOrder.amount_paise,
        currency: existingOrder.currency,
        key_id: razorpayKeyId,
      });
    }

    // Create a new order on Razorpay Orders API.
    const basicAuth = btoa(`${razorpayKeyId}:${razorpayKeySecret}`);
    const receipt = `appt_${appointment.id.replaceAll("-", "").slice(0, 12)}_${Date.now()}`;

    const razorpayRes = await fetch("https://api.razorpay.com/v1/orders", {
      method: "POST",
      headers: {
        Authorization: `Basic ${basicAuth}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        amount: ADVANCE_AMOUNT_PAISE,
        currency: CURRENCY,
        receipt,
        notes: {
          appointment_id: appointment.id,
          patient_id: appointment.patient_id,
          doctor_id: appointment.doctor_id,
        },
      }),
    });

    const razorpayData = await razorpayRes.json();

    if (!razorpayRes.ok || !razorpayData.id) {
      const description =
        razorpayData?.error?.description ?? "Failed to create Razorpay order.";
      return jsonResponse({ error: description }, 502);
    }

    const { error: insertError } = await adminClient.from("payments").insert({
      appointment_id: appointment.id,
      patient_id: appointment.patient_id,
      doctor_id: appointment.doctor_id,
      amount_paise: ADVANCE_AMOUNT_PAISE,
      currency: CURRENCY,
      payment_method: "razorpay",
      razorpay_order_id: razorpayData.id,
      status: "created",
      payout_status: "pending",
    });

    if (insertError) {
      return jsonResponse({ error: insertError.message }, 500);
    }

    return jsonResponse({
      order_id: razorpayData.id,
      amount: ADVANCE_AMOUNT_PAISE,
      currency: CURRENCY,
      key_id: razorpayKeyId,
    });
  } catch (error) {
    return jsonResponse(
      { error: error instanceof Error ? error.message : String(error) },
      500,
    );
  }
});
