import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class AppointmentPaymentScreen extends StatefulWidget {
  final Map<String, dynamic> appointment;

  const AppointmentPaymentScreen({super.key, required this.appointment});

  @override
  State<AppointmentPaymentScreen> createState() =>
      _AppointmentPaymentScreenState();
}

class _AppointmentPaymentScreenState extends State<AppointmentPaymentScreen> {
  static const int _advanceFeeRupees = 50;

  final SupabaseClient _db = Supabase.instance.client;
  final TextEditingController _utrController = TextEditingController();
  late final Razorpay _razorpay;

  bool _isProcessingRazorpay = false;
  bool _isVerifyingRazorpay = false;
  bool _isLoadingDoctorUpi = true;
  bool _isSubmittingUpi = false;
  bool _upiAppOpened = false;

  String? _statusMessage;
  String? _doctorUpiId;

  String _patientName = '';
  String _patientPhone = '';
  String _patientEmail = '';
  String? _activeOrderId;

  @override
  void initState() {
    super.initState();
    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handlePaymentSuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentError);
    _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
    _loadPatientPrefill();
    _loadDoctorUpi();
  }

  @override
  void dispose() {
    _utrController.dispose();
    _razorpay.clear();
    super.dispose();
  }

  bool get _isMobileSupported {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  Future<void> _loadDoctorUpi() async {
    try {
      final doctorId = widget.appointment['doctor_id']?.toString() ?? '';
      if (doctorId.isEmpty) {
        if (mounted) setState(() => _isLoadingDoctorUpi = false);
        return;
      }

      final doctor = await _db
          .from('doctors')
          .select('upi_id')
          .eq('id', doctorId)
          .maybeSingle();

      if (!mounted) return;
      final upi = (doctor?['upi_id']?.toString() ?? '').trim();
      setState(() {
        _doctorUpiId = upi.isEmpty ? null : upi;
        _isLoadingDoctorUpi = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingDoctorUpi = false);
    }
  }

  Future<void> _loadPatientPrefill() async {
    try {
      final user = _db.auth.currentUser;
      if (user == null) return;

      _patientEmail = user.email ?? '';

      final profile = await _db
          .from('profiles')
          .select('full_name, phone')
          .eq('id', user.id)
          .maybeSingle();

      if (!mounted || profile == null) return;
      setState(() {
        _patientName = profile['full_name']?.toString() ?? '';
        _patientPhone = profile['phone']?.toString() ?? '';
      });
    } catch (_) {
      // Prefill is optional; checkout can still proceed without it.
    }
  }

  String _extractError(Object error) {
    if (error is FunctionException) {
      final details = error.details;
      if (details is Map && details['error'] != null) {
        return details['error'].toString();
      }
      return error.reasonPhrase ?? error.toString();
    }
    if (error is PostgrestException) {
      return error.message;
    }
    return error.toString();
  }

  String _formatDate(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return value?.toString() ?? '';
    return '${date.day}/${date.month}/${date.year}';
  }

  String _formatTime(dynamic value) {
    final parts = (value?.toString() ?? '').split(':');
    if (parts.length < 2) return value?.toString() ?? '';
    final hour = int.tryParse(parts[0]) ?? 0;
    final minute = parts[1];
    final suffix = hour >= 12 ? 'PM' : 'AM';
    final displayHour = hour % 12 == 0 ? 12 : hour % 12;
    return '$displayHour:$minute $suffix';
  }

  // ---------------- DIRECT UPI (REAL) ----------------

  Future<void> _copyDoctorUpi() async {
    final upi = _doctorUpiId;
    if (upi == null || upi.isEmpty) return;

    await Clipboard.setData(ClipboardData(text: upi));
    _showSnackBar('Copied UPI ID: $upi');
  }

  Future<void> _openUpiApp() async {
    final upi = _doctorUpiId;
    if (upi == null || upi.isEmpty) return;

    final doctorName = widget.appointment['doctor_name']?.toString() ?? 'Doctor';
    final apptId = widget.appointment['id'].toString();
    final shortId = apptId.length > 8 ? apptId.substring(0, 8) : apptId;

    final uri = Uri(
      scheme: 'upi',
      host: 'pay',
      queryParameters: {
        'pa': upi,
        'pn': doctorName,
        'am': '$_advanceFeeRupees.00',
        'cu': 'INR',
        'tn': 'ClinicConnect advance $shortId',
      },
    );

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      if (!launched) {
        _showSnackBar(
          'No UPI app opened automatically. Copy the UPI ID and pay ₹$_advanceFeeRupees in GPay/PhonePe/Paytm.',
        );
      }

      if (mounted) {
        setState(() => _upiAppOpened = true);
      }
    } catch (_) {
      _showSnackBar(
        'Could not launch UPI app. Copy the UPI ID and pay ₹$_advanceFeeRupees manually.',
      );
      if (mounted) {
        setState(() => _upiAppOpened = true);
      }
    }
  }

  Future<void> _submitUpiProof() async {
    if (_isSubmittingUpi) return;

    final utr = _utrController.text.replaceAll(RegExp(r'\s+'), '').toUpperCase();
    if (!RegExp(r'^[A-Z0-9]{8,30}$').hasMatch(utr)) {
      _showSnackBar(
        'Enter a valid UPI Reference / UTR number (8–30 letters or digits).',
      );
      return;
    }

    setState(() => _isSubmittingUpi = true);

    try {
      await _db.rpc(
        'submit_direct_upi_payment',
        params: {
          'p_appointment_id': widget.appointment['id'].toString(),
          'p_upi_utr': utr,
        },
      );

      widget.appointment['payment_status'] = 'pending_verification';

      if (!mounted) return;
      setState(() => _isSubmittingUpi = false);

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.hourglass_top, color: Colors.orange),
              SizedBox(width: 8),
              Expanded(child: Text('Payment Proof Submitted')),
            ],
          ),
          content: Text(
            'Your UTR ($utr) has been sent to the doctor.\n\n'
            'Once the doctor confirms receipt of ₹$_advanceFeeRupees in their '
            'UPI account, your payment status will update to PAID.',
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
              ),
              child: const Text('Done'),
            ),
          ],
        ),
      );

      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmittingUpi = false);
      _showSnackBar('Could not submit payment proof: ${_extractError(e)}');
    }
  }

  // ---------------- RAZORPAY (TEST MODE) ----------------

  Future<void> _startRazorpayPayment() async {
    if (_isProcessingRazorpay || _isVerifyingRazorpay) return;

    if (!_isMobileSupported) {
      _showSnackBar(
        'Razorpay checkout is currently supported on Android and iOS devices.',
      );
      return;
    }

    final user = _db.auth.currentUser;
    if (user == null) {
      _showSnackBar('Please login again.');
      return;
    }

    setState(() {
      _isProcessingRazorpay = true;
      _statusMessage = 'Creating secure payment order...';
    });

    try {
      final appointmentId = widget.appointment['id'].toString();

      final response = await _db.functions.invoke(
        'create-razorpay-order',
        body: {'appointment_id': appointmentId},
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response from payment server.');
      }

      final orderId = data['order_id']?.toString() ?? '';
      final keyId = data['key_id']?.toString() ?? '';
      final amount = data['amount'];
      final currency = data['currency']?.toString() ?? 'INR';

      if (orderId.isEmpty || keyId.isEmpty || amount == null) {
        throw Exception(
          data['error']?.toString() ?? 'Invalid payment order returned.',
        );
      }

      _activeOrderId = orderId;

      final doctorName =
          widget.appointment['doctor_name']?.toString() ?? 'Doctor';

      final options = <String, dynamic>{
        'key': keyId,
        'amount': amount,
        'currency': currency,
        'name': 'ClinicConnect',
        'description': 'Advance fee for $doctorName',
        'order_id': orderId,
        'timeout': 300,
        'theme': {'color': '#009688'},
        'prefill': {
          if (_patientName.isNotEmpty) 'name': _patientName,
          if (_patientPhone.isNotEmpty) 'contact': _patientPhone,
          if (_patientEmail.isNotEmpty) 'email': _patientEmail,
        },
        'notes': {
          'appointment_id': appointmentId,
        },
      };

      if (!mounted) return;
      setState(() {
        _statusMessage = 'Opening Razorpay checkout...';
      });

      _razorpay.open(options);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isProcessingRazorpay = false;
        _statusMessage = null;
      });
      _showSnackBar('Unable to start payment: ${_extractError(e)}');
    }
  }

  Future<void> _handlePaymentSuccess(PaymentSuccessResponse response) async {
    if (!mounted) return;

    setState(() {
      _isProcessingRazorpay = false;
      _isVerifyingRazorpay = true;
      _statusMessage = 'Verifying payment securely...';
    });

    try {
      final orderId = response.orderId ?? _activeOrderId ?? '';
      final paymentId = response.paymentId ?? '';
      final signature = response.signature ?? '';

      if (orderId.isEmpty || paymentId.isEmpty || signature.isEmpty) {
        throw Exception('Incomplete payment confirmation from Razorpay.');
      }

      final verifyResponse = await _db.functions.invoke(
        'verify-razorpay-payment',
        body: {
          'appointment_id': widget.appointment['id'].toString(),
          'razorpay_order_id': orderId,
          'razorpay_payment_id': paymentId,
          'razorpay_signature': signature,
        },
      );

      final data = verifyResponse.data;
      if (data is! Map || data['verified'] != true) {
        throw Exception(
          data is Map
              ? (data['error'] ?? 'Verification failed.')
              : 'Verification failed.',
        );
      }

      widget.appointment['payment_status'] = 'paid';

      if (!mounted) return;
      setState(() {
        _isVerifyingRazorpay = false;
        _statusMessage = null;
      });

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.check_circle, color: Colors.green),
              SizedBox(width: 8),
              Expanded(child: Text('Appointment Confirmed')),
            ],
          ),
          content: Text(
            'Your advance payment of ₹$_advanceFeeRupees has been verified automatically.\n\n'
            'Payment ID: $paymentId\n'
            'No manual doctor check is required. Remaining fee is payable at the clinic.',
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
              ),
              child: const Text('Done'),
            ),
          ],
        ),
      );

      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      // Fallback: the Razorpay webhook may have already marked the appointment paid.
      final confirmedByWebhook = await _isAppointmentMarkedPaid();
      if (!mounted) return;

      if (confirmedByWebhook) {
        widget.appointment['payment_status'] = 'paid';
        setState(() {
          _isVerifyingRazorpay = false;
          _statusMessage = null;
        });
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.check_circle, color: Colors.green),
                SizedBox(width: 8),
                Expanded(child: Text('Appointment Confirmed')),
              ],
            ),
            content: const Text(
              'Your advance payment of ₹$_advanceFeeRupees was confirmed automatically '
              'by the payment server.\n\nNo manual doctor check is required.',
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(dialogContext),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Done'),
              ),
            ],
          ),
        );
        if (mounted) Navigator.pop(context, true);
        return;
      }

      setState(() {
        _isVerifyingRazorpay = false;
        _statusMessage = null;
      });
      _showSnackBar('Payment verification pending/failed: ${_extractError(e)}');
    }
  }

  Future<bool> _isAppointmentMarkedPaid() async {
    try {
      final row = await _db
          .from('appointments')
          .select('payment_status')
          .eq('id', widget.appointment['id'].toString())
          .maybeSingle();
      return (row?['payment_status']?.toString().toLowerCase() ?? '') == 'paid';
    } catch (_) {
      return false;
    }
  }

  void _handlePaymentError(PaymentFailureResponse response) {
    if (!mounted) return;
    setState(() {
      _isProcessingRazorpay = false;
      _isVerifyingRazorpay = false;
      _statusMessage = null;
    });

    final message = (response.message ?? '').trim();
    _showSnackBar(
      message.isEmpty
          ? 'Payment was cancelled or failed.'
          : 'Payment failed: $message',
    );
  }

  void _handleExternalWallet(ExternalWalletResponse response) {
    if (!mounted) return;
    setState(() {
      _isProcessingRazorpay = false;
      _statusMessage = null;
    });
    _showSnackBar('External wallet selected: ${response.walletName ?? ''}');
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final doctorName = widget.appointment['doctor_name']?.toString() ?? 'Doctor';
    final speciality =
        widget.appointment['speciality']?.toString() ?? 'General';
    final consultationFee =
        num.tryParse(widget.appointment['fee']?.toString() ?? '') ?? 0;
    final remainingAtClinic =
        consultationFee > _advanceFeeRupees
            ? consultationFee - _advanceFeeRupees
            : 0;
    final isRazorpayBusy = _isProcessingRazorpay || _isVerifyingRazorpay;
    final isAnyBusy = isRazorpayBusy || _isSubmittingUpi;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Advance Payment'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Appointment Approved!',
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            const Text(
              'Pay the ₹50 advance fee to confirm your appointment.',
              style: TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    _summaryRow('Doctor', doctorName),
                    const SizedBox(height: 8),
                    _summaryRow('Speciality', speciality),
                    const SizedBox(height: 8),
                    _summaryRow(
                      'Date',
                      _formatDate(widget.appointment['appointment_date']),
                    ),
                    const SizedBox(height: 8),
                    _summaryRow(
                      'Time',
                      _formatTime(widget.appointment['appointment_time']),
                    ),
                    const Divider(height: 24),
                    _summaryRow('Consultation Fee', '₹$consultationFee'),
                    const SizedBox(height: 8),
                    _summaryRow(
                      'Advance Payable Now',
                      '₹$_advanceFeeRupees',
                      emphasize: true,
                    ),
                    const SizedBox(height: 8),
                    _summaryRow(
                      'Remaining at Clinic',
                      '₹$remainingAtClinic',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            // OPTION 1: RAZORPAY CHECKOUT (AUTO-CONFIRMS)
            const Text(
              'Option 1: Pay via UPI / Card (Instant Auto-Confirm)',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: Colors.indigo.shade200),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.verified, color: Colors.green, size: 20),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Pay via GPay, PhonePe, Paytm (UPI), Card, or Netbanking. '
                            'Your appointment is confirmed automatically once Razorpay '
                            'receives the payment — no doctor check required.',
                            style: TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    if (!_isMobileSupported) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Razorpay native checkout runs on Android and iOS only.',
                        style: TextStyle(color: Colors.deepOrange, fontSize: 13),
                      ),
                    ],
                    if (_statusMessage != null) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: Text(_statusMessage!)),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: isAnyBusy ? null : _startRazorpayPayment,
                        icon: isRazorpayBusy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.payment),
                        label: Text(
                          _isVerifyingRazorpay
                              ? 'Confirming Appointment...'
                              : _isProcessingRazorpay
                              ? 'Please wait...'
                              : 'Pay ₹$_advanceFeeRupees Now (Auto-Confirm)',
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.indigo,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 22),

            // OPTION 2: DIRECT UPI TO DOCTOR (MANUAL FALLBACK)
            const Text(
              'Option 2: Direct UPI to Doctor (Manual Check)',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: Colors.teal.shade200),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _isLoadingDoctorUpi
                    ? const Center(child: CircularProgressIndicator())
                    : _doctorUpiId == null
                    ? const Text(
                        'This doctor has not added a UPI ID yet. '
                        'Please use Option 1 above.',
                        style: TextStyle(color: Colors.black54),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Money goes straight to the doctor\'s UPI account, '
                            'but the doctor must manually confirm receipt.',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.black54,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.teal.shade50,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.qr_code,
                                  color: Colors.teal,
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _doctorUpiId!,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.copy, size: 20),
                                  tooltip: 'Copy UPI ID',
                                  onPressed: _copyDoctorUpi,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: ElevatedButton.icon(
                              onPressed: isAnyBusy ? null : _openUpiApp,
                              icon: const Icon(Icons.open_in_new),
                              label: const Text(
                                'Pay ₹$_advanceFeeRupees via UPI App',
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.teal,
                                foregroundColor: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            _upiAppOpened
                                ? 'Step 2: Enter the 12-digit UTR / Reference No. from your UPI app:'
                                : 'After paying in GPay/PhonePe/Paytm, enter your UTR / Reference No.:',
                            style: const TextStyle(fontSize: 13),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _utrController,
                            enabled: !isAnyBusy,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'UTR / UPI Reference Number',
                              hintText: 'e.g. 435612345678',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            height: 46,
                            child: OutlinedButton.icon(
                              onPressed: isAnyBusy ? null : _submitUpiProof,
                              icon: _isSubmittingUpi
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.verified_user_outlined),
                              label: Text(
                                _isSubmittingUpi
                                    ? 'Submitting...'
                                    : 'Submit Payment Proof',
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value, {bool emphasize = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            color: emphasize ? Colors.black : Colors.black54,
            fontWeight: emphasize ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: emphasize ? 17 : 14,
            color: emphasize ? Colors.teal : Colors.black87,
          ),
        ),
      ],
    );
  }
}
