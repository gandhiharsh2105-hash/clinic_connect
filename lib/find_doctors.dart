import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'appointment_payment.dart';

final SupabaseClient db = Supabase.instance.client;

// ---------------- COMMON HELPERS ----------------

String valueOf(dynamic value, [String fallback = '']) {
  if (value == null || value.toString().isEmpty) return fallback;
  return value.toString();
}

String formatDate(dynamic value) {
  final date = DateTime.tryParse(value.toString());
  if (date == null) return value.toString();
  return '${date.day}/${date.month}/${date.year}';
}

String formatTime(dynamic value) {
  final parts = value.toString().split(':');
  if (parts.length < 2) return value.toString();

  final hour = int.tryParse(parts[0]) ?? 0;
  final minute = parts[1];
  final suffix = hour >= 12 ? 'PM' : 'AM';
  final displayHour = hour % 12 == 0 ? 12 : hour % 12;

  return '$displayHour:$minute $suffix';
}

String toDatabaseTime(String slot) {
  final pieces = slot.split(' ');
  final time = pieces[0].split(':');

  int hour = int.parse(time[0]);
  final minute = int.parse(time[1]);

  if (pieces[1] == 'PM' && hour != 12) hour += 12;
  if (pieces[1] == 'AM' && hour == 12) hour = 0;

  return '${hour.toString().padLeft(2, '0')}:'
      '${minute.toString().padLeft(2, '0')}:00';
}

String paymentLabel(String status) {
  switch (status.toLowerCase()) {
    case 'paid_demo':
      return 'PAID (DEMO)';
    case 'pending_verification':
      return 'PENDING VERIFICATION';
    default:
      return status.toUpperCase();
  }
}

Color statusColor(String status) {
  switch (status.toLowerCase()) {
    case 'approved':
    case 'paid':
    case 'paid_demo':
    case 'completed':
      return Colors.green;
    case 'rejected':
    case 'failed':
      return Colors.red;
    default:
      return Colors.orange;
  }
}

Future<Map<String, Map<String, dynamic>>> loadProfiles(
  Iterable<String> ids,
) async {
  final uniqueIds = ids.toSet().toList();
  if (uniqueIds.isEmpty) return {};

  final rows = await db
      .from('profiles')
      .select('id, full_name')
      .inFilter('id', uniqueIds);

  return {
    for (final row in rows)
      row['id'].toString(): Map<String, dynamic>.from(row),
  };
}

Future<Map<String, Map<String, dynamic>>> loadDoctors(
  Iterable<String> ids,
) async {
  final uniqueIds = ids.toSet().toList();
  if (uniqueIds.isEmpty) return {};

  final rows = await db.from('doctors').select('*').inFilter('id', uniqueIds);

  return {
    for (final row in rows)
      row['id'].toString(): Map<String, dynamic>.from(row),
  };
}

Map<String, dynamic> doctorData(
  Map<String, dynamic> doctor,
  Map<String, dynamic>? profile,
) {
  final experience = doctor['experience_years'];

  return {
    ...doctor,
    'id': doctor['id'],
    'name': valueOf(profile?['full_name'], 'Doctor'),
    'speciality': valueOf(
      doctor['specialization'],
      valueOf(doctor['speciality'], 'General Physician'),
    ),
    'qualification': valueOf(doctor['qualification'], 'Not specified'),
    'experience': experience == null ? 'Not specified' : '$experience years',
    'fee': doctor['consultation_fee'] ?? doctor['fee'] ?? 0,
  };
}

// ==================================================
// 1. FIND DOCTORS
// ==================================================

class FindDoctorsScreen extends StatefulWidget {
  const FindDoctorsScreen({super.key});

  @override
  State<FindDoctorsScreen> createState() => _FindDoctorsScreenState();
}

class _FindDoctorsScreenState extends State<FindDoctorsScreen> {
  final searchController = TextEditingController();

  String selectedSpeciality = 'All';

  List<Map<String, dynamic>> doctors = [];
  List<String> specialities = ['All'];

  bool isLoading = true;
  String? errorMessage;

  @override
  void initState() {
    super.initState();
    loadDoctors();
  }

  Future<void> loadDoctors() async {
    setState(() {
      isLoading = true;
      errorMessage = null;
    });

    try {
      final rows = await db.from('doctors').select('*').eq('is_approved', true);

      final doctorRows = rows
          .map((row) => Map<String, dynamic>.from(row))
          .toList();

      // Load doctor profiles
      final profiles = await loadProfiles(
        doctorRows.map((d) => d['id'].toString()),
      );

      // STEP 1: Collect clinic IDs
      final clinicIds = doctorRows
          .map((d) => d['clinic_id'])
          .where((id) => id != null)
          .map((id) => id.toString())
          .toSet()
          .toList();

      // STEP 2: Fetch clinic details
      List<Map<String, dynamic>> clinicRows = [];

      if (clinicIds.isNotEmpty) {
        final result = await db
            .from('clinics')
            .select('id, clinic_name, address, city, phone')
            .inFilter('id', clinicIds);

        clinicRows = result
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
      }

      // STEP 3: Create clinic map
      final clinicMap = {
        for (final clinic in clinicRows) clinic['id'].toString(): clinic,
      };

      // STEP 4: Combine doctor and clinic details
      final loaded = doctorRows.map((doctor) {
        final details = doctorData(doctor, profiles[doctor['id'].toString()]);

        details['clinic'] = clinicMap[doctor['clinic_id']?.toString()];

        return details;
      }).toList();

      final types =
          loaded.map((d) => d['speciality'].toString()).toSet().toList()
            ..sort();

      if (!mounted) return;

      setState(() {
        doctors = loaded;
        specialities = ['All', ...types];

        if (!specialities.contains(selectedSpeciality)) {
          selectedSpeciality = 'All';
        }

        isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        errorMessage = e.toString();
        isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = doctors.where((doctor) {
      final matchesName = doctor['name'].toString().toLowerCase().contains(
        searchController.text.toLowerCase(),
      );

      final matchesSpeciality =
          selectedSpeciality == 'All' ||
          doctor['speciality'] == selectedSpeciality;

      return matchesName && matchesSpeciality;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Find Doctors'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(onPressed: loadDoctors, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: searchController,
              decoration: const InputDecoration(
                hintText: 'Search doctor by name',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 15),
            DropdownButtonFormField<String>(
              value: selectedSpeciality,
              decoration: const InputDecoration(
                labelText: 'Select Speciality',
                border: OutlineInputBorder(),
              ),
              items: specialities.map((s) {
                return DropdownMenuItem(value: s, child: Text(s));
              }).toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() => selectedSpeciality = value);
                }
              },
            ),
            const SizedBox(height: 20),
            Expanded(
              child: isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : errorMessage != null
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('Unable to load doctors'),
                          Text(errorMessage!, textAlign: TextAlign.center),
                          ElevatedButton(
                            onPressed: loadDoctors,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    )
                  : filtered.isEmpty
                  ? const Center(child: Text('No doctors found'))
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final doctor = filtered[index];

                        return Card(
                          margin: const EdgeInsets.only(bottom: 15),
                          child: ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Colors.teal,
                              child: Icon(
                                Icons.medical_services,
                                color: Colors.white,
                              ),
                            ),
                            title: Text(
                              doctor['name'],
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Text(
                              '${doctor['speciality']}\n'
                              'Experience: ${doctor['experience']}\n'
                              'Consultation fee: ₹${doctor['fee']}',
                            ),
                            isThreeLine: true,
                            trailing: const Icon(
                              Icons.arrow_forward_ios,
                              size: 16,
                            ),
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      DoctorProfileScreen(doctor: doctor),
                                ),
                              );
                            },
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// ==================================================
// 2. DOCTOR PROFILE
// ==================================================

class DoctorProfileScreen extends StatelessWidget {
  final Map<String, dynamic> doctor;

  const DoctorProfileScreen({super.key, required this.doctor});

  @override
  Widget build(BuildContext context) {
    final clinic = doctor['clinic'] as Map<String, dynamic>?;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Doctor Profile'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: CircleAvatar(
                radius: 55,
                backgroundColor: Colors.teal.shade100,
                child: const Icon(
                  Icons.medical_services,
                  size: 55,
                  color: Colors.teal,
                ),
              ),
            ),
            const SizedBox(height: 20),
            Center(
              child: Text(
                doctor['name'],
                style: const TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                doctor['speciality'],
                style: const TextStyle(fontSize: 17, color: Colors.teal),
              ),
            ),
            const SizedBox(height: 25),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    profileRow(
                      Icons.work,
                      'Experience',
                      doctor['experience'].toString(),
                    ),
                    const Divider(),
                    profileRow(
                      Icons.school,
                      'Qualification',
                      doctor['qualification'].toString(),
                    ),
                    const Divider(),
                    profileRow(
                      Icons.currency_rupee,
                      'Consultation Fee',
                      '₹${doctor['fee']}',
                    ),
                    const Divider(),
                    profileRow(
                      Icons.local_hospital,
                      'Clinic Name',
                      clinic?['clinic_name']?.toString() ?? 'Not provided',
                    ),
                    const Divider(),
                    profileRow(
                      Icons.location_on,
                      'Address',
                      clinic?['address']?.toString() ?? 'Not provided',
                    ),
                    const Divider(),
                    profileRow(
                      Icons.location_city,
                      'City',
                      clinic?['city']?.toString() ?? 'Not provided',
                    ),
                    const Divider(),
                    profileRow(
                      Icons.phone,
                      'Contact',
                      clinic?['phone']?.toString() ?? 'Not provided',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 25),
            const Text(
              'About Doctor',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            Text(
              '${doctor['name']} is a ${doctor['speciality']} '
              'with ${doctor['experience']} of experience.',
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 25),
            const Text(
              'Appointment Availability',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            const Text(
              'Choose a date to see the consultation slots '
              'set by this doctor.',
            ),
            const SizedBox(height: 25),
            SizedBox(
              width: double.infinity,
              height: 55,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal,
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AppointmentBookingScreen(doctor: doctor),
                    ),
                  );
                },
                child: const Text('Book Appointment'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget profileRow(IconData icon, String title, String value) {
  return Row(
    children: [
      Icon(icon, color: Colors.teal),
      const SizedBox(width: 12),
      Expanded(child: Text(title)),
      Flexible(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
    ],
  );
}

// ==================================================
// 3. APPOINTMENT BOOKING
// ==================================================

class AppointmentBookingScreen extends StatefulWidget {
  final Map<String, dynamic> doctor;

  const AppointmentBookingScreen({super.key, required this.doctor});

  @override
  State<AppointmentBookingScreen> createState() =>
      _AppointmentBookingScreenState();
}

class _AppointmentBookingScreenState extends State<AppointmentBookingScreen> {
  DateTime? selectedDate;
  String? selectedSlot;

  bool isSubmitting = false;
  bool isLoadingSlots = false;

  List<String> slots = [];

  final reasonController = TextEditingController();

  @override
  void dispose() {
    reasonController.dispose();
    super.dispose();
  }

  String dateToDatabase(DateTime date) {
    return '${date.year}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  int timeToMinutes(String value) {
    final parts = value.split(':');
    return int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }

  String minutesToTime(int minutes) {
    final hour = minutes ~/ 60;
    final minute = minutes % 60;

    return '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}:00';
  }

  String minutesToDisplay(int minutes) {
    final hour = minutes ~/ 60;
    final minute = minutes % 60;

    final time = TimeOfDay(hour: hour, minute: minute);
    return time.format(context);
  }

  Future<void> chooseDate() async {
    final today = DateTime.now();
    final firstDate = DateTime(today.year, today.month, today.day);

    final date = await showDatePicker(
      context: context,
      initialDate: firstDate.add(const Duration(days: 1)),
      firstDate: firstDate,
      lastDate: firstDate.add(const Duration(days: 30)),
    );

    if (date != null && mounted) {
      setState(() {
        selectedDate = date;
        selectedSlot = null;
        slots = [];
      });

      await loadAvailableSlots();
    }
  }

  Future<void> loadAvailableSlots() async {
    if (selectedDate == null) return;

    setState(() {
      isLoadingSlots = true;
      slots = [];
      selectedSlot = null;
    });

    try {
      final doctorId = widget.doctor['id'].toString();
      final date = selectedDate!;
      final dateString = dateToDatabase(date);

      final weekday = date.weekday % 7;

      final availability = await db
          .from('doctor_availability')
          .select('start_time, end_time, slot_duration')
          .eq('doctor_id', doctorId)
          .eq('day_of_week', weekday)
          .eq('is_active', true);

      final bookedResult = await db.rpc(
        'get_booked_slots',
        params: {'p_doctor_id': doctorId, 'p_date': dateString},
      );

      final bookedSlots = <String>{};

      for (final item in bookedResult) {
        final time = item['appointment_time'].toString();
        bookedSlots.add(time.substring(0, 5));
      }

      final generatedSlots = <String>[];

      for (final item in availability) {
        final start = timeToMinutes(item['start_time'].toString());
        final end = timeToMinutes(item['end_time'].toString());

        final duration = item['slot_duration'] as int;

        for (
          int current = start;
          current + duration <= end;
          current += duration
        ) {
          final databaseTime = minutesToTime(current);
          final key = databaseTime.substring(0, 5);

          final slotDateTime = DateTime(
            date.year,
            date.month,
            date.day,
            current ~/ 60,
            current % 60,
          );

          if (slotDateTime.isAfter(DateTime.now()) &&
              !bookedSlots.contains(key)) {
            generatedSlots.add(minutesToDisplay(current));
          }
        }
      }

      if (!mounted) return;

      setState(() {
        slots = generatedSlots.toSet().toList();
        isLoadingSlots = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() => isLoadingSlots = false);

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not load slots: $e')));
    }
  }

  Future<void> submitAppointment() async {
    if (selectedDate == null || selectedSlot == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select date and time')),
      );
      return;
    }

    if (reasonController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter reason for consultation')),
      );
      return;
    }

    final user = db.auth.currentUser;

    if (user == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Please login first')));
      return;
    }

    final doctorId = widget.doctor['id'].toString();
    final selectedTime = selectedSlot!;

    setState(() => isSubmitting = true);

    try {
      // Recheck availability before inserting the request.
      await loadAvailableSlots();

      if (!mounted) return;

      if (!slots.contains(selectedTime)) {
        throw Exception(
          'This slot is no longer available. Please select another time.',
        );
      }

      final date = selectedDate!;

      await db.from('appointments').insert({
        'patient_id': user.id,
        'doctor_id': doctorId,
        'appointment_date': dateToDatabase(date),
        'appointment_time': toDatabaseTime(selectedTime),
        'reason': reasonController.text.trim(),
        'status': 'pending',
        'payment_status': 'unpaid',
      });

      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => AppointmentConfirmationScreen(
            doctor: widget.doctor,
            date: date,
            slot: selectedTime,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Booking failed: $e')));
    } finally {
      if (mounted) {
        setState(() => isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final clinic = widget.doctor['clinic'] as Map<String, dynamic>?;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Book Appointment'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.doctor['name'],
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),
            Text(widget.doctor['speciality']),
            const SizedBox(height: 20),
            Text(
              'Consultation Fee: ₹${widget.doctor['fee']}',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.teal,
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Clinic Details',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.local_hospital,
                        color: Colors.teal,
                      ),
                      title: const Text('Clinic'),
                      subtitle: Text(
                        clinic?['clinic_name']?.toString() ?? 'Not provided',
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.location_on,
                        color: Colors.teal,
                      ),
                      title: const Text('Address'),
                      subtitle: Text(
                        clinic?['address']?.toString() ?? 'Not provided',
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.location_city,
                        color: Colors.teal,
                      ),
                      title: const Text('City'),
                      subtitle: Text(
                        clinic?['city']?.toString() ?? 'Not provided',
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.phone, color: Colors.teal),
                      title: const Text('Contact'),
                      subtitle: Text(
                        clinic?['phone']?.toString() ?? 'Not provided',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 25),

            const Text(
              'Select Appointment Date',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: chooseDate,
                icon: const Icon(Icons.calendar_month),
                label: Text(
                  selectedDate == null
                      ? 'Choose Date'
                      : '${selectedDate!.day}/'
                            '${selectedDate!.month}/'
                            '${selectedDate!.year}',
                ),
              ),
            ),
            const SizedBox(height: 25),
            const Text(
              'Available Time Slots',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            if (isLoadingSlots)
              const Center(child: CircularProgressIndicator())
            else if (selectedDate == null)
              const Text('Please select a date first.')
            else if (slots.isEmpty)
              const Text(
                'No available slots for this date. '
                'Please choose another date.',
              )
            else
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: slots.map((slot) {
                  return ChoiceChip(
                    label: Text(slot),
                    selected: selectedSlot == slot,
                    onSelected: (value) {
                      setState(() {
                        selectedSlot = value ? slot : null;
                      });
                    },
                  );
                }).toList(),
              ),
            const SizedBox(height: 25),
            const Text(
              'Reason for Consultation',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'Enter reason for your visit',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 30),
            SizedBox(
              width: double.infinity,
              height: 55,
              child: ElevatedButton(
                onPressed: isSubmitting || isLoadingSlots
                    ? null
                    : submitAppointment,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.teal,
                  foregroundColor: Colors.white,
                ),
                child: isSubmitting
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text(
                        'Submit Appointment Request',
                        style: TextStyle(fontSize: 16),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ==================================================
// 4. APPOINTMENT CONFIRMATION
// ==================================================

class AppointmentConfirmationScreen extends StatelessWidget {
  final Map<String, dynamic> doctor;
  final DateTime date;
  final String slot;

  const AppointmentConfirmationScreen({
    super.key,
    required this.doctor,
    required this.date,
    required this.slot,
  });

  @override
  Widget build(BuildContext context) {
    final clinic = doctor['clinic'] as Map<String, dynamic>?;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Appointment Status'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(25),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.check_circle, color: Colors.teal, size: 85),
              const SizedBox(height: 20),
              const Text(
                'Request Submitted!',
                style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 15),
              const Text(
                'Your appointment request is waiting for doctor approval.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 25),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Doctor: ${doctor['name']}'),
                      const SizedBox(height: 10),
                      Text('Date: ${date.day}/${date.month}/${date.year}'),
                      const SizedBox(height: 10),
                      Text('Time: $slot'),
                      const SizedBox(height: 10),
                      Text('Fee: ₹${doctor['fee']}'),
                      const Divider(height: 25),

                      const Text(
                        'Clinic Details',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 10),

                      Text(
                        'Clinic: ${clinic?['clinic_name'] ?? 'Not provided'}',
                      ),
                      const SizedBox(height: 8),

                      Text('Address: ${clinic?['address'] ?? 'Not provided'}'),
                      const SizedBox(height: 8),

                      Text('City: ${clinic?['city'] ?? 'Not provided'}'),
                      const SizedBox(height: 8),

                      Text('Contact: ${clinic?['phone'] ?? 'Not provided'}'),

                      const SizedBox(height: 15),
                      const Text(
                        'Payment will be available after doctor approval.',
                        style: TextStyle(
                          color: Colors.teal,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 25),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.popUntil(context, (route) => route.isFirst);
                  },
                  child: const Text('Back to Home'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ==================================================
// 5. DOCTOR APPOINTMENT REQUESTS
// ==================================================

class DoctorRequestsScreen extends StatefulWidget {
  const DoctorRequestsScreen({super.key});

  @override
  State<DoctorRequestsScreen> createState() => _DoctorRequestsScreenState();
}

class _DoctorRequestsScreenState extends State<DoctorRequestsScreen> {
  bool isLoading = true;
  bool isUpdating = false;

  String? errorMessage;

  List<Map<String, dynamic>> requests = [];

  @override
  void initState() {
    super.initState();
    loadRequests();
  }

  Future<void> loadRequests() async {
    setState(() {
      isLoading = true;
      errorMessage = null;
    });

    try {
      final user = db.auth.currentUser;

      if (user == null) {
        throw Exception('Please login as a doctor.');
      }

      final rows = await db
          .from('appointments')
          .select('*')
          .eq('doctor_id', user.id)
          .order('appointment_date')
          .order('appointment_time');

      final loaded = rows.map((row) => Map<String, dynamic>.from(row)).toList();

      final profiles = await loadProfiles(
        loaded.map((row) => row['patient_id'].toString()),
      );

      for (final request in loaded) {
        final profile = profiles[request['patient_id'].toString()];

        request['patient_name'] = valueOf(profile?['full_name'], 'Patient');
      }

      if (!mounted) return;

      setState(() {
        requests = loaded;
        isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        errorMessage = e.toString();
        isLoading = false;
      });
    }
  }

  Future<void> updateStatus(
    Map<String, dynamic> request,
    String newStatus,
  ) async {
    if (isUpdating) return;

    setState(() => isUpdating = true);

    try {
      final user = db.auth.currentUser;

      if (user == null) {
        throw Exception('Please login again.');
      }

      final result = await db
          .from('appointments')
          .update({'status': newStatus})
          .eq('id', request['id'].toString())
          .eq('doctor_id', user.id)
          .eq('status', 'pending')
          .select('id')
          .maybeSingle();

      if (result == null) {
        throw Exception(
          'Appointment was not updated. '
          'It may no longer be pending.',
        );
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Appointment $newStatus')));

      await loadRequests();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Update failed: $e')));
    } finally {
      if (mounted) {
        setState(() => isUpdating = false);
      }
    }
  }

  Future<void> verifyUpiPayment(
    Map<String, dynamic> request,
    bool approve,
  ) async {
    if (isUpdating) return;

    setState(() => isUpdating = true);

    try {
      await db.rpc(
        'verify_direct_upi_payment',
        params: {
          'p_appointment_id': request['id'].toString(),
          'p_approve': approve,
        },
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            approve
                ? 'UPI payment confirmed as PAID.'
                : 'UPI payment marked not received. Patient can retry.',
          ),
        ),
      );

      await loadRequests();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Verification failed: $e')));
    } finally {
      if (mounted) {
        setState(() => isUpdating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Appointment Requests'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(onPressed: loadRequests, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : errorMessage != null
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('Unable to load requests'),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(errorMessage!, textAlign: TextAlign.center),
                  ),
                  ElevatedButton(
                    onPressed: loadRequests,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            )
          : requests.isEmpty
          ? const Center(
              child: Text(
                'No appointment requests yet',
                style: TextStyle(fontSize: 18),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: requests.length,
              itemBuilder: (context, index) {
                final request = requests[index];
                final status = valueOf(
                  request['status'],
                  'pending',
                ).toLowerCase();

                return Card(
                  margin: const EdgeInsets.only(bottom: 16),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          request['patient_name'],
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Date: ${formatDate(request['appointment_date'])}',
                        ),
                        Text(
                          'Time: ${formatTime(request['appointment_time'])}',
                        ),
                        Text(
                          'Reason: ${valueOf(request['reason'], 'Not provided')}',
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Status: ${status.toUpperCase()}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: statusColor(status),
                          ),
                        ),
                        Text(
                          'Payment: ${paymentLabel(valueOf(request['payment_status'], 'unpaid'))}',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: statusColor(
                              valueOf(request['payment_status'], 'unpaid'),
                            ),
                          ),
                        ),
                        if (valueOf(request['payment_status'], 'unpaid')
                                .toLowerCase() ==
                            'pending_verification') ...[
                          const SizedBox(height: 8),
                          const Text(
                            'Patient submitted a Direct UPI payment proof. '
                            'Check your UPI app before confirming.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton(
                                  onPressed: isUpdating
                                      ? null
                                      : () => verifyUpiPayment(request, true),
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
                                  onPressed: isUpdating
                                      ? null
                                      : () => verifyUpiPayment(request, false),
                                  child: const Text('Not Received'),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (status == 'pending')
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton(
                                  onPressed: isUpdating
                                      ? null
                                      : () => updateStatus(request, 'approved'),
                                  child: const Text('Approve'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: isUpdating
                                      ? null
                                      : () => updateStatus(request, 'rejected'),
                                  child: const Text('Reject'),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

// ==================================================
// 6. PATIENT MY APPOINTMENTS
// ==================================================

class MyAppointmentsScreen extends StatefulWidget {
  const MyAppointmentsScreen({super.key});

  @override
  State<MyAppointmentsScreen> createState() => _MyAppointmentsScreenState();
}

class _MyAppointmentsScreenState extends State<MyAppointmentsScreen> {
  bool isLoading = true;
  String? errorMessage;

  List<Map<String, dynamic>> appointments = [];

  @override
  void initState() {
    super.initState();
    loadAppointments();
  }

  Future<void> loadAppointments() async {
    setState(() {
      isLoading = true;
      errorMessage = null;
    });

    try {
      final user = db.auth.currentUser;

      if (user == null) {
        throw Exception('Please login first.');
      }

      final rows = await db
          .from('appointments')
          .select('*')
          .eq('patient_id', user.id)
          .order('appointment_date', ascending: false)
          .order('appointment_time');

      final loaded = rows.map((row) => Map<String, dynamic>.from(row)).toList();

      final doctorRows = await loadDoctors(
        loaded.map((row) => row['doctor_id'].toString()),
      );

      final profiles = await loadProfiles(doctorRows.keys);

      for (final appointment in loaded) {
        final id = appointment['doctor_id'].toString();

        final doctor = doctorRows[id];
        final profile = profiles[id];

        final details = doctor == null
            ? <String, dynamic>{}
            : doctorData(doctor, profile);

        appointment['doctor_name'] = valueOf(details['name'], 'Doctor');

        appointment['speciality'] = valueOf(details['speciality'], 'General');

        appointment['fee'] = details['fee'] ?? 0;
      }

      if (!mounted) return;

      setState(() {
        appointments = loaded;
        isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        errorMessage = e.toString();
        isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Appointments'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            onPressed: loadAppointments,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : errorMessage != null
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('Unable to load appointments'),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(errorMessage!, textAlign: TextAlign.center),
                  ),
                  ElevatedButton(
                    onPressed: loadAppointments,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            )
          : appointments.isEmpty
          ? const Center(child: Text('No appointments found'))
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: appointments.length,
              itemBuilder: (context, index) {
                final appointment = appointments[index];

                final status = valueOf(
                  appointment['status'],
                  'pending',
                ).toLowerCase();

                final payment = valueOf(
                  appointment['payment_status'],
                  'unpaid',
                ).toLowerCase();

                final isPaidDemo = payment == 'paid_demo';
                final isPaid = payment == 'paid' || isPaidDemo;
                final isPendingVerification = payment == 'pending_verification';

                return Card(
                  margin: const EdgeInsets.only(bottom: 16),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          appointment['doctor_name'],
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text('Speciality: ${appointment['speciality']}'),
                        Text(
                          'Date: ${formatDate(appointment['appointment_date'])}',
                        ),
                        Text(
                          'Time: ${formatTime(appointment['appointment_time'])}',
                        ),
                        Text('Consultation fee: ₹${appointment['fee']}'),
                        Text(
                          'Reason: ${valueOf(appointment['reason'], 'Not provided')}',
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Appointment: ${status.toUpperCase()}',
                          style: TextStyle(
                            color: statusColor(status),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text('Payment: ${paymentLabel(payment)}'),
                        const SizedBox(height: 12),
                        if (status == 'approved' && payment == 'unpaid')
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => AppointmentPaymentScreen(
                                      appointment: appointment,
                                    ),
                                  ),
                                );

                                if (mounted) {
                                  loadAppointments();
                                }
                              },
                              icon: const Icon(Icons.payment),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.teal,
                                foregroundColor: Colors.white,
                              ),
                              label: const Text('Pay Advance ₹50'),
                            ),
                          ),
                        if (isPendingVerification)
                          const Text(
                            'UPI payment proof submitted. '
                            'Waiting for doctor to confirm receipt.',
                            style: TextStyle(
                              color: Colors.orange,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (status == 'rejected')
                          const Text(
                            'This appointment was rejected.',
                            style: TextStyle(color: Colors.red),
                          ),
                        if (isPaid)
                          Text(
                            isPaidDemo
                                ? 'Demo payment recorded. '
                                      'No real money was transferred.'
                                : 'Advance payment verified. '
                                      'Remaining fee payable at clinic.',
                            style: const TextStyle(color: Colors.green),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
