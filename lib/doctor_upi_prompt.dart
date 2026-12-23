import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final RegExp _upiIdRegex = RegExp(r'^[a-zA-Z0-9._-]{2,255}@[a-zA-Z]{2,64}$');

bool isValidUpiId(String value) {
  return _upiIdRegex.hasMatch(value.trim());
}

/// Checks if the signed-in doctor has saved a UPI ID. If not, prompts them
/// with a modal dialog so patients can pay the advance fee directly via UPI.
Future<void> promptDoctorUpiIfMissing(BuildContext context) async {
  final supabase = Supabase.instance.client;
  final user = supabase.auth.currentUser;
  if (user == null) return;

  try {
    final doctor = await supabase
        .from('doctors')
        .select('upi_id')
        .eq('id', user.id)
        .maybeSingle();

    if (doctor == null) return;

    final existingUpi = (doctor['upi_id']?.toString() ?? '').trim();
    if (existingUpi.isNotEmpty || !context.mounted) return;

    await showDoctorUpiDialog(context, initialValue: existingUpi);
  } catch (_) {
    // If the column hasn't been added yet or network fails, don't block login.
  }
}

Future<bool> showDoctorUpiDialog(
  BuildContext context, {
  String initialValue = '',
}) async {
  final controller = TextEditingController(text: initialValue);
  String? errorText;
  bool isSaving = false;

  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> saveUpi() async {
            final upi = controller.text.trim();
            if (!isValidUpiId(upi)) {
              setDialogState(() {
                errorText = 'Enter a valid UPI ID (e.g. name@okaxis or 9876543210@ybl)';
              });
              return;
            }

            setDialogState(() {
              isSaving = true;
              errorText = null;
            });

            try {
              final supabase = Supabase.instance.client;
              final user = supabase.auth.currentUser;
              if (user == null) {
                throw Exception('Please login again.');
              }

              await supabase
                  .from('doctors')
                  .update({'upi_id': upi})
                  .eq('id', user.id);

              if (!dialogContext.mounted) return;
              Navigator.pop(dialogContext, true);
            } catch (e) {
              setDialogState(() {
                isSaving = false;
                errorText = 'Could not save UPI ID: $e';
              });
            }
          }

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.account_balance_wallet, color: Colors.teal),
                SizedBox(width: 8),
                Expanded(child: Text('Add Your UPI ID')),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Enter your UPI ID so patients can pay the ₹50 advance fee '
                    'directly to your bank account via GPay, PhonePe, or Paytm.',
                    style: TextStyle(fontSize: 14),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: controller,
                    enabled: !isSaving,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(
                      labelText: 'UPI ID',
                      hintText: 'e.g. doctor@okaxis',
                      prefixIcon: const Icon(Icons.qr_code),
                      border: const OutlineInputBorder(),
                      errorText: errorText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'You can update this anytime in My Profile.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving
                    ? null
                    : () => Navigator.pop(dialogContext, false),
                child: const Text('Skip for now'),
              ),
              ElevatedButton(
                onPressed: isSaving ? null : saveUpi,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal,
                  foregroundColor: Colors.white,
                ),
                child: isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Save UPI ID'),
              ),
            ],
          );
        },
      );
    },
  );

  controller.dispose();

  if (saved == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('UPI ID saved! Patients can now pay you directly.'),
        backgroundColor: Colors.green,
      ),
    );
  }

  return saved == true;
}
