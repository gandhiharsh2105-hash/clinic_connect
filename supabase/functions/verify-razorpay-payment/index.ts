import { createClient } from "jsr:@supabase/supabase-js@2";
import { computeHmacSha256Hex, timingSafeEqual } from "../_shared/crypto.ts";
import { corsHeaders, jsonResponse } from "../_shared/cors.ts";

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
    const razorpayKeySecret = Deno.env.get("RAZORPAY_KEY_SECRET");

    if (!supabaseUrl || !anonKey || !serviceRoleKey || !razorpayKeySecret) {
      return jsonResponse(
        { error: "Server payment configuration is incomplete." },
        500,
      );
    }

    const authHeader = req.headers.get("Authorization");
    if (!authHeader) {
      return jsonResponse({ error: "Missing authorization header." }, 401);
    }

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
    const orderId = String(body.razorpay_order_id ?? "").trim();
    const paymentId = String(body.razorpay_payment_id ?? "").trim();
    const signature = String(body.razorpay_signature ?? "").trim();

    if (!appointmentId || !orderId || !paymentId || !signature) {
      return jsonResponse(
        { error: "Missing required payment verification fields." },
        400,
      );
    }

    const adminClient = createClient(supabaseUrl, serviceRoleKey);

    const { data: paymentRow, error: paymentError } = await adminClient
      .from("payments")
      .select("id, appointment_id, patient_id, status, razorpay_payment_id")
      .eq("razorpay_order_id", orderId)
      .maybeSingle();

    if (paymentError) {
      return jsonResponse({ error: paymentError.message }, 500);
    }

    if (!paymentRow) {
      return jsonResponse({ error: "Payment order not found." }, 404);
    }

    if (
      paymentRow.patient_id !== user.id ||
      paymentRow.appointment_id !== appointmentId
    ) {
      return jsonResponse(
        { error: "Payment does not match the authenticated user or appointment." },
        403,
      );
    }

    // Idempotency: if already verified with the same payment ID, return success.
    if (
      paymentRow.status === "paid" &&
      paymentRow.razorpay_payment_id === paymentId
    ) {
      return jsonResponse({
        verified: true,
        payment_id: paymentId,
        status: "paid",
      });
    }

    // Verify Razorpay signature: HMAC-SHA256(order_id + "|" + payment_id, key_secret)
    const expectedSignature = await computeHmacSha256Hex(
      razorpayKeySecret,
      `${orderId}|${paymentId}`,
    );

    if (!timingSafeEqual(expectedSignature, signature.toLowerCase())) {
      await adminClient
        .from("payments")
        .update({
          status: "failed",
          razorpay_payment_id: paymentId,
          error_description: "Signature verification failed.",
        })
        .eq("id", paymentRow.id)
        .neq("status", "paid");

      return jsonResponse(
        { error: "Payment signature verification failed." },
        400,
      );
    }

    const nowIso = new Date().toISOString();

    // Update payment record first (avoid overwriting if webhook already marked paid).
    if (paymentRow.status !== "paid") {
      const { error: updatePaymentError } = await adminClient
        .from("payments")
        .update({
          status: "paid",
          payment_method: "razorpay",
          razorpay_payment_id: paymentId,
          razorpay_signature: signature,
          paid_at: nowIso,
          error_description: null,
        })
        .eq("id", paymentRow.id)
        .neq("status", "paid");

      if (updatePaymentError) {
        return jsonResponse({ error: updatePaymentError.message }, 500);
      }
    }

    // Update appointment payment status (idempotent).
    const { error: updateApptError } = await adminClient
      .from("appointments")
      .update({ payment_status: "paid" })
      .eq("id", appointmentId)
      .eq("patient_id", user.id)
      .neq("payment_status", "refunded");

    if (updateApptError) {
      return jsonResponse({ error: updateApptError.message }, 500);
    }

    return jsonResponse({
      verified: true,
      payment_id: paymentId,
      status: "paid",
    });
  } catch (error) {
    return jsonResponse(
      { error: error instanceof Error ? error.message : String(error) },
      500,
    );
  }
});
