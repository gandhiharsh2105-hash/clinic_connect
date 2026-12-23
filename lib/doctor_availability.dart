import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DoctorAvailabilityScreen extends StatefulWidget {
  const DoctorAvailabilityScreen({super.key});

  @override
  State<DoctorAvailabilityScreen> createState() =>
      _DoctorAvailabilityScreenState();
}

class _DoctorAvailabilityScreenState extends State<DoctorAvailabilityScreen> {
  final supabase = Supabase.instance.client;

  final List<String> days = [
    'Sunday',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];

  List<Map<String, dynamic>> availability = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    loadAvailability();
  }

  Future<void> loadAvailability() async {
    try {
      final doctorId = supabase.auth.currentUser!.id;

      final result = await supabase
          .from('doctor_availability')
          .select()
          .eq('doctor_id', doctorId)
          .order('day_of_week')
          .order('start_time');

      if (!mounted) return;

      setState(() {
        availability = List<Map<String, dynamic>>.from(result);
        isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => isLoading = false);
      showMessage('Could not load availability: $e');
    }
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  String formatTime(String value) {
    final parts = value.split(':');
    final hour = int.parse(parts[0]);
    final minute = int.parse(parts[1]);

    return TimeOfDay(hour: hour, minute: minute).format(context);
  }

  Future<TimeOfDay?> chooseTime(TimeOfDay initial) {
    return showTimePicker(context: context, initialTime: initial);
  }

  String timeToDatabase(TimeOfDay time) {
    return '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:00';
  }

  TimeOfDay parseTime(String value) {
    final parts = value.split(':');
    return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  Future<void> showAvailabilityDialog({Map<String, dynamic>? existing}) async {
    int selectedDay = existing == null
        ? DateTime.now().weekday % 7
        : existing['day_of_week'] as int;

    int selectedDuration = existing?['slot_duration'] as int? ?? 30;

    TimeOfDay startTime = existing == null
        ? const TimeOfDay(hour: 9, minute: 0)
        : parseTime(existing['start_time'].toString());

    TimeOfDay endTime = existing == null
        ? const TimeOfDay(hour: 17, minute: 0)
        : parseTime(existing['end_time'].toString());

    await showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, updateDialog) {
            return AlertDialog(
              title: Text(
                existing == null ? 'Add Availability' : 'Edit Availability',
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<int>(
                      value: selectedDay,
                      decoration: const InputDecoration(
                        labelText: 'Day',
                        border: OutlineInputBorder(),
                      ),
                      items: List.generate(7, (index) {
                        return DropdownMenuItem(
                          value: index,
                          child: Text(days[index]),
                        );
                      }),
                      onChanged: (value) {
                        if (value != null) {
                          updateDialog(() => selectedDay = value);
                        }
                      },
                    ),
                    const SizedBox(height: 16),

                    ListTile(
                      title: const Text('Start Time'),
                      subtitle: Text(startTime.format(context)),
                      trailing: const Icon(Icons.access_time),
                      onTap: () async {
                        final picked = await chooseTime(startTime);
                        if (picked != null) {
                          updateDialog(() => startTime = picked);
                        }
                      },
                    ),

                    ListTile(
                      title: const Text('End Time'),
                      subtitle: Text(endTime.format(context)),
                      trailing: const Icon(Icons.access_time),
                      onTap: () async {
                        final picked = await chooseTime(endTime);
                        if (picked != null) {
                          updateDialog(() => endTime = picked);
                        }
                      },
                    ),

                    const SizedBox(height: 12),

                    DropdownButtonFormField<int>(
                      value: selectedDuration,
                      decoration: const InputDecoration(
                        labelText: 'Slot Duration',
                        border: OutlineInputBorder(),
                      ),
                      items: [15, 30, 45, 60].map((minutes) {
                        return DropdownMenuItem(
                          value: minutes,
                          child: Text('$minutes minutes'),
                        );
                      }).toList(),
                      onChanged: (value) {
                        if (value != null) {
                          updateDialog(() => selectedDuration = value);
                        }
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final startMinutes = startTime.hour * 60 + startTime.minute;
                    final endMinutes = endTime.hour * 60 + endTime.minute;

                    if (endMinutes <= startMinutes) {
                      showMessage('End time must be later than start time.');
                      return;
                    }

                    try {
                      final doctorId = supabase.auth.currentUser!.id;

                      final data = {
                        'doctor_id': doctorId,
                        'day_of_week': selectedDay,
                        'start_time': timeToDatabase(startTime),
                        'end_time': timeToDatabase(endTime),
                        'slot_duration': selectedDuration,
                      };

                      if (existing == null) {
                        await supabase.from('doctor_availability').insert(data);
                      } else {
                        await supabase
                            .from('doctor_availability')
                            .update(data)
                            .eq('id', existing['id']);
                      }

                      if (!mounted) return;

                      Navigator.pop(dialogContext);
                      showMessage('Availability saved successfully.');
                      await loadAvailability();
                    } catch (e) {
                      showMessage('Error saving availability: $e');
                    }
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> toggleAvailability(Map<String, dynamic> item, bool value) async {
    try {
      await supabase
          .from('doctor_availability')
          .update({'is_active': value})
          .eq('id', item['id']);

      showMessage(
        value ? 'Availability activated.' : 'Availability deactivated.',
      );
      await loadAvailability();
    } catch (e) {
      showMessage('Could not update availability: $e');
    }
  }

  Future<void> deleteAvailability(Map<String, dynamic> item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Availability'),
        content: const Text('Are you sure you want to delete this timing?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await supabase.from('doctor_availability').delete().eq('id', item['id']);

      showMessage('Availability deleted.');
      await loadAvailability();
    } catch (e) {
      showMessage('Could not delete availability: $e');
    }
  }

  Widget availabilityCard(Map<String, dynamic> item) {
    final day = days[item['day_of_week'] as int];
    final active = item['is_active'] == true;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                const Icon(Icons.calendar_today, color: Colors.teal),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    day,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Switch(
                  value: active,
                  activeThumbColor: Colors.teal,
                  onChanged: (value) => toggleAvailability(item, value),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${formatTime(item['start_time'].toString())} - '
                '${formatTime(item['end_time'].toString())}',
                style: const TextStyle(fontSize: 15),
              ),
            ),
            const SizedBox(height: 5),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Slot duration: ${item['slot_duration']} minutes',
                style: const TextStyle(color: Colors.grey),
              ),
            ),
            const Divider(),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  active ? 'Active' : 'Inactive',
                  style: TextStyle(color: active ? Colors.green : Colors.grey),
                ),
                IconButton(
                  icon: const Icon(Icons.edit, color: Colors.teal),
                  onPressed: () => showAvailabilityDialog(existing: item),
                ),
                IconButton(
                  icon: const Icon(Icons.delete, color: Colors.red),
                  onPressed: () => deleteAvailability(item),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Doctor Availability'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showAvailabilityDialog(),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Add Timing'),
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : availability.isEmpty
          ? const Center(
              child: Text(
                'No availability added yet.\nTap Add Timing to begin.',
                textAlign: TextAlign.center,
              ),
            )
          : RefreshIndicator(
              onRefresh: loadAvailability,
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: availability.length,
                itemBuilder: (context, index) =>
                    availabilityCard(availability[index]),
              ),
            ),
    );
  }
}
