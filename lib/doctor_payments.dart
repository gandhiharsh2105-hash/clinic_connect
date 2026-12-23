import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DoctorPaymentsScreen extends StatefulWidget {
  const DoctorPaymentsScreen({super.key});

  @override
  State<DoctorPaymentsScreen> createState() => _DoctorPaymentsScreenState();
}

class _DoctorPaymentsScreenState extends State<DoctorPaymentsScreen> {
  final SupabaseClient _db = Supabase.instance.client;

  bool _isLoading = true;
  String? _errorMessage;
  List<Map<String, dynamic>> _payments = [];

  int _totalEarnedPaise = 0;
  int _pendingPayoutPaise = 0;
  int _settledPayoutPaise = 0;

  @override
  void initState() {
    super.initState();
    _loadPayments();
  }

  Future<void> _loadPayments() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final user = _db.auth.currentUser;
      if (user == null) {
        throw Exception('Please login as a doctor.');
      }

      final rows = await _db
          .from('payments')
          .select(
            'id, appointment_id, patient_id, amount_paise, currency, '
            'payment_method, doctor_upi_id, upi_utr, '
            'razorpay_payment_id, razorpay_order_id, status, payout_status, '
            'paid_at, settled_at, created_at',
          )
          .eq('doctor_id', user.id)
          .order('created_at', ascending: false);

      final list = rows
          .map((row) => Map<String, dynamic>.from(row))
          .toList();

      // Load patient names for display.
      final patientIds = list
          .map((p) => p['patient_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();

      final profileMap = <String, String>{};
      if (patientIds.isNotEmpty) {
        final profileRows = await _db
            .from('profiles')
            .select('id, full_name')
            .inFilter('id', patientIds);
        for (final row in profileRows) {
          profileMap[row['id'].toString()] =
              row['full_name']?.toString() ?? 'Patient';
        }
      }

      int total = 0;
      int pending = 0;
      int settled = 0;

      for (final payment in list) {
        payment['patient_name'] =
            profileMap[payment['patient_id']?.toString()] ?? 'Patient';

        final status = payment['status']?.toString().toLowerCase() ?? '';
        final payoutStatus =
            payment['payout_status']?.toString().toLowerCase() ?? 'pending';
        final amountPaise = (payment['amount_paise'] as num?)?.toInt() ?? 0;

        if (status == 'paid') {
          total += amountPaise;
          if (payoutStatus == 'settled') {
            settled += amountPaise;
          } else {
            pending += amountPaise;
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _payments = list;
        _totalEarnedPaise = total;
        _pendingPayoutPaise = pending;
        _settledPayoutPaise = settled;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _verifyUpi(String appointmentId, bool approve) async {
    try {
      await _db.rpc(
        'verify_direct_upi_payment',
        params: {
          'p_appointment_id': appointmentId,
          'p_approve': approve,
        },
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            approve
                ? 'UPI payment confirmed as PAID.'
                : 'UPI payment marked not received.',
          ),
        ),
      );
      await _loadPayments();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Verification failed: $e')));
    }
  }

  String _formatRupees(int paise) {
    final rupees = paise / 100;
    if (rupees == rupees.roundToDouble()) {
      return '₹${rupees.toInt()}';
    }
    return '₹${rupees.toStringAsFixed(2)}';
  }

  String _formatDate(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return '-';
    final local = date.toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'paid':
      case 'settled':
        return Colors.green;
      case 'failed':
      case 'refunded':
        return Colors.red;
      default:
        return Colors.orange;
    }
  }

  Widget _summaryCard(String label, String amount, Color color, IconData icon) {
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 8),
              Text(
                amount,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Payments & Payouts'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(onPressed: _loadPayments, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Unable to load payments'),
                    const SizedBox(height: 8),
                    Text(_errorMessage!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: _loadPayments,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _loadPayments,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    children: [
                      _summaryCard(
                        'Total Received',
                        _formatRupees(_totalEarnedPaise),
                        Colors.teal,
                        Icons.account_balance_wallet,
                      ),
                      _summaryCard(
                        'Pending Payout',
                        _formatRupees(_pendingPayoutPaise),
                        Colors.orange,
                        Icons.hourglass_top,
                      ),
                      _summaryCard(
                        'Settled',
                        _formatRupees(_settledPayoutPaise),
                        Colors.green,
                        Icons.check_circle_outline,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Transaction History',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  if (_payments.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(
                          child: Text('No patient payments received yet.'),
                        ),
                      ),
                    )
                  else
                    ..._payments.map((payment) {
                      final status =
                          payment['status']?.toString().toLowerCase() ??
                          'created';
                      final payoutStatus =
                          payment['payout_status']?.toString().toLowerCase() ??
                          'pending';
                      final amountPaise =
                          (payment['amount_paise'] as num?)?.toInt() ?? 0;
                      final paymentMethod =
                          payment['payment_method']?.toString().toLowerCase() ??
                          'razorpay';
                      final isDirectUpi = paymentMethod == 'direct_upi';
                      final paymentId =
                          payment['razorpay_payment_id']?.toString() ?? '';
                      final upiUtr = payment['upi_utr']?.toString() ?? '';
                      final appointmentId =
                          payment['appointment_id']?.toString() ?? '';

                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      payment['patient_name'].toString(),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _formatRupees(amountPaise),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: Colors.teal,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Date: ${_formatDate(payment['paid_at'] ?? payment['created_at'])}',
                              ),
                              if (upiUtr.isNotEmpty)
                                Text(
                                  'UTR / Ref No.: $upiUtr',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.black87,
                                  ),
                                ),
                              if (paymentId.isNotEmpty)
                                Text(
                                  'Payment ID: $paymentId',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.black54,
                                  ),
                                ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  Chip(
                                    label: Text(
                                      isDirectUpi ? 'DIRECT UPI' : 'RAZORPAY',
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    backgroundColor: (isDirectUpi
                                            ? Colors.teal
                                            : Colors.indigo)
                                        .withValues(alpha: 0.12),
                                    labelStyle: TextStyle(
                                      color: isDirectUpi
                                          ? Colors.teal
                                          : Colors.indigo,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  Chip(
                                    label: Text(
                                      status == 'pending_verification'
                                          ? 'VERIFY RECEIPT'
                                          : 'PAYMENT: ${status.toUpperCase()}',
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    backgroundColor: _statusColor(
                                      status,
                                    ).withValues(alpha: 0.12),
                                    labelStyle: TextStyle(
                                      color: _statusColor(status),
                                      fontWeight: FontWeight.bold,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  if (status == 'paid')
                                    Chip(
                                      label: Text(
                                        payoutStatus == 'settled'
                                            ? (isDirectUpi
                                                  ? 'DIRECT TO UPI'
                                                  : 'PAYOUT: SETTLED')
                                            : 'PAYOUT: PENDING',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      backgroundColor: _statusColor(
                                        payoutStatus,
                                      ).withValues(alpha: 0.12),
                                      labelStyle: TextStyle(
                                        color: _statusColor(payoutStatus),
                                        fontWeight: FontWeight.bold,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                ],
                              ),
                              if (isDirectUpi &&
                                  status == 'pending_verification' &&
                                  appointmentId.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: ElevatedButton(
                                        onPressed: () =>
                                            _verifyUpi(appointmentId, true),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.green,
                                          foregroundColor: Colors.white,
                                        ),
                                        child: const Text('Confirm Received'),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: OutlinedButton(
                                        onPressed: () =>
                                            _verifyUpi(appointmentId, false),
                                        child: const Text('Not Received'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ),
    );
  }
}
