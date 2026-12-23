import { createClient } from "jsr:@supabase/supabase-js@2";
import { computeHmacSha256Hex, timingSafeEqual } from "../_shared/crypto.ts";
import { jsonResponse } from "../_shared/cors.ts";

// Razorpay server-to-server webhook for automatic appointment payment confirmation.
// Deploy with: supabase functions deploy razorpay-webhook --no-verify-jwt
//
// Configure in Razorpay Dashboard -> Settings -> Webhooks:
//   URL: https://<PROJECT_REF>.supabase.co/functions/v1/razorpay-webhook
//   Secret: <RAZORPAY_WEBHOOK_SECRET>
//   Events: payment.captured, order.paid, payment.failed, refund.processed

type WebhookPayload = {
  event?: string;
  payload?: {
    payment?: {
      entity?: {
        id?: string;
        order_id?: string;
        amount?: number;
        currency?: string;
        error_description?: string;
      };
    };
    order?: {
      entity?: {
        id?: string;
        amount?: number;
        currency?: string;
      };
    };
    refund?: {
      entity?: {
        id?: string;
        payment_id?: string;
      };
    };
  };
};

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const webhookSecret = Deno.env.get("RAZORPAY_WEBHOOK_SECRET");

    if (!supabaseUrl || !serviceRoleKey || !webhookSecret) {
      return jsonResponse(
        { error: "Server webhook configuration is incomplete." },
        500,
      );
    }

    const signature = req.headers.get("x-razorpay-signature")?.trim() ?? "";
    if (!signature) {
      return jsonResponse({ error: "Missing webhook signature." }, 401);
    }

    // Must verify HMAC-SHA256 against the exact raw request body string.
    const rawBody = await req.text();
    const expectedSignature = await computeHmacSha256Hex(
      webhookSecret,
      rawBody,
    );

    if (!timingSafeEqual(expectedSignature, signature.toLowerCase())) {
      return jsonResponse({ error: "Invalid webhook signature." }, 401);
    }

    let body: WebhookPayload;
    try {
      body = JSON.parse(rawBody) as WebhookPayload;
    } catch {
      return jsonResponse({ error: "Invalid JSON payload." }, 400);
    }

    const event = String(body.event ?? "");
    const paymentEntity = body.payload?.payment?.entity;
    const orderEntity = body.payload?.order?.entity;
    const refundEntity = body.payload?.refund?.entity;

    const adminClient = createClient(supabaseUrl, serviceRoleKey);
    const nowIso = new Date().toISOString();

    if (event === "payment.captured" || event === "order.paid") {
      const orderId = String(
        paymentEntity?.order_id ?? orderEntity?.id ?? "",
      ).trim();
      const paymentId = String(paymentEntity?.id ?? "").trim();
      const amount = paymentEntity?.amount ?? orderEntity?.amount;
      const currency = String(
        paymentEntity?.currency ?? orderEntity?.currency ?? "",
      )
        .trim()
        .toUpperCase();

      if (!orderId) {
        return jsonResponse({ ok: true, ignored: "missing_order_id" });
      }

      const { data: paymentRow, error: lookupError } = await adminClient
        .from("payments")
        .select("id, appointment_id, amount_paise, currency, status")
        .eq("razorpay_order_id", orderId)
        .maybeSingle();

      if (lookupError) {
        return jsonResponse({ error: lookupError.message }, 500);
      }

      if (!paymentRow) {
        // Return 200 so Razorpay doesn't endlessly retry unrelated orders.
        return jsonResponse({ ok: true, ignored: "order_not_found" });
      }

      if (
        typeof amount === "number" &&
        amount !== Number(paymentRow.amount_paise)
      ) {
        return jsonResponse({ error: "Payment amount mismatch." }, 400);
      }

      if (
        currency &&
        paymentRow.currency &&
        currency !== String(paymentRow.currency).toUpperCase()
      ) {
        return jsonResponse({ error: "Payment currency mismatch." }, 400);
      }

      if (paymentRow.status !== "paid") {
        const updateFields: Record<string, unknown> = {
          status: "paid",
          payment_method: "razorpay",
          paid_at: nowIso,
          error_description: null,
        };
        if (paymentId) {
          updateFields.razorpay_payment_id = paymentId;
        }

        const { error: updatePaymentError } = await adminClient
          .from("payments")
          .update(updateFields)
          .eq("id", paymentRow.id)
          .neq("status", "paid");

        if (updatePaymentError) {
          return jsonResponse({ error: updatePaymentError.message }, 500);
        }
      }

      // Ensure appointment is always marked paid (idempotent even if client verify ran too).
      const { error: updateApptError } = await adminClient
        .from("appointments")
        .update({ payment_status: "paid" })
        .eq("id", paymentRow.appointment_id)
        .neq("payment_status", "refunded");

      if (updateApptError) {
        return jsonResponse({ error: updateApptError.message }, 500);
      }

      return jsonResponse({
        ok: true,
        event,
        status: "paid",
        appointment_id: paymentRow.appointment_id,
      });
    }

    if (event === "payment.failed") {
      const orderId = String(paymentEntity?.order_id ?? "").trim();
      const paymentId = String(paymentEntity?.id ?? "").trim();
      const description = String(
        paymentEntity?.error_description ?? "Payment failed at gateway.",
      );

      if (!orderId) {
        return jsonResponse({ ok: true, ignored: "missing_order_id" });
      }

      const updateFields: Record<string, unknown> = {
        status: "failed",
        error_description: description,
      };
      if (paymentId) {
        updateFields.razorpay_payment_id = paymentId;
      }

      const { error: updateError } = await adminClient
        .from("payments")
        .update(updateFields)
        .eq("razorpay_order_id", orderId)
        .neq("status", "paid");

      if (updateError) {
        return jsonResponse({ error: updateError.message }, 500);
      }

      return jsonResponse({ ok: true, event, status: "failed" });
    }

    if (event === "refund.processed") {
      const paymentId = String(refundEntity?.payment_id ?? "").trim();
      if (!paymentId) {
        return jsonResponse({ ok: true, ignored: "missing_payment_id" });
      }

      const { data: paymentRow, error: lookupError } = await adminClient
        .from("payments")
        .select("id, appointment_id")
        .eq("razorpay_payment_id", paymentId)
        .maybeSingle();

      if (lookupError) {
        return jsonResponse({ error: lookupError.message }, 500);
      }

      if (!paymentRow) {
        return jsonResponse({ ok: true, ignored: "payment_not_found" });
      }

      const { error: updatePaymentError } = await adminClient
        .from("payments")
        .update({ status: "refunded" })
        .eq("id", paymentRow.id);

      if (updatePaymentError) {
        return jsonResponse({ error: updatePaymentError.message }, 500);
      }

      const { error: updateApptError } = await adminClient
        .from("appointments")
        .update({ payment_status: "refunded" })
        .eq("id", paymentRow.appointment_id);

      if (updateApptError) {
        return jsonResponse({ error: updateApptError.message }, 500);
      }

      return jsonResponse({ ok: true, event, status: "refunded" });
    }

    return jsonResponse({ ok: true, ignored: event || "unknown_event" });
  } catch (error) {
    return jsonResponse(
      { error: error instanceof Error ? error.message : String(error) },
      500,
    );
  }
});
