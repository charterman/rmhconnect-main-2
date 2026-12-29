import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rmhconnect/services/membership_service.dart';
import 'package:rmhconnect/services/org_directory.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/live_photo_field.dart';

/// Shared checks for application forms.
class FormChecks {
  static String? required(String? v, String what) =>
      (v == null || v.trim().isEmpty) ? 'Enter $what' : null;

  static String? email(String? v, {bool optional = false}) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return optional ? null : 'Enter your email';
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)
        ? null
        : 'Enter a valid email';
  }

  static String? phone(String? v, {bool optional = false, String what = 'a phone number'}) {
    final digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return optional ? null : 'Enter $what';
    return digits.length >= 10 && digits.length <= 15 ? null : 'Enter a valid phone number';
  }

  static String? zip(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Enter your zip code';
    return RegExp(r'^\d{5}(-\d{4})?$').hasMatch(t) ? null : 'Enter a 5-digit zip code';
  }
}

/// Application to volunteer with a charity: a live photo, contact details,
/// zip code, date of birth, a parent or guardian and emergency contact for
/// under-18s (the emergency contact is optional for adults), and agreement to the volunteer guidelines. The charity's
/// admins review it.
class CharityApplicationPage extends StatefulWidget {
  final Branch branch;
  const CharityApplicationPage({super.key, required this.branch});

  @override
  State<CharityApplicationPage> createState() => _CharityApplicationPageState();
}

class _CharityApplicationPageState extends State<CharityApplicationPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _zip = TextEditingController();
  final _emergencyName = TextEditingController();
  final _emergencyPhone = TextEditingController();
  final _guardianName = TextEditingController();
  final _guardianPhone = TextEditingController();
  final _reason = TextEditingController();
  DateTime? _dob;
  File? _photo;
  bool _agreed = false;
  bool _submitting = false;
  bool _triedSubmit = false;

  int? get _age => _dob == null ? null : MembershipService.ageOn(_dob!);
  bool get _isMinor => _age != null && _age! < MembershipService.adultAge;

  @override
  void initState() {
    super.initState();
    _prefill();
  }

  Future<void> _prefill() async {
    final user = Session.auth.currentUser;
    if (user == null) return;
    final doc = await Session.db.collection('users').doc(user.uid).get();
    final d = doc.data() ?? {};
    if (!mounted) return;
    setState(() {
      _name.text = (d['name'] ?? '').toString().trim();
      _email.text = (user.email ?? d['email'] ?? '').toString();
      _phone.text = (d['phone'] ?? '').toString();
      _zip.text = (d['zip'] ?? '').toString();
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _email, _phone, _zip, _emergencyName, _emergencyPhone,
        _guardianName, _guardianPhone, _reason]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDob() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 20, now.month, now.day),
      firstDate: DateTime(now.year - 110),
      lastDate: now,
      helpText: 'Date of birth',
      initialEntryMode: DatePickerEntryMode.input,
    );
    if (picked != null) setState(() => _dob = picked);
  }

  String? get _dobError {
    if (_dob == null) return 'Enter your date of birth';
    if (_age! < MembershipService.minimumAge) {
      return 'Volunteers must be at least ${MembershipService.minimumAge}.';
    }
    return null;
  }

  Future<void> _submit() async {
    setState(() => _triedSubmit = true);
    final formOk = _form.currentState!.validate();
    if (!formOk || _photo == null || _dobError != null || !_agreed) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Please fix the highlighted items.')));
      return;
    }
    setState(() => _submitting = true);
    try {
      await MembershipService.submit(
        branch: widget.branch,
        fullName: _name.text,
        email: _email.text,
        phone: _phone.text,
        zip: _zip.text,
        dateOfBirth: _dob!,
        emergencyName: _emergencyName.text,
        emergencyPhone: _emergencyPhone.text,
        guardianName: _isMinor ? _guardianName.text : '',
        guardianPhone: _isMinor ? _guardianPhone.text : '',
        reason: _reason.text,
        photo: _photo!,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not send your application: $e')));
    }
  }

  Widget _field(TextEditingController c, String label,
          {String? Function(String?)? validator,
          TextInputType? keyboard,
          String? hint,
          int maxLines = 1,
          TextCapitalization caps = TextCapitalization.none}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextFormField(
          controller: c,
          validator: validator,
          keyboardType: keyboard,
          maxLines: maxLines,
          textCapitalization: caps,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(0, 12, 0, 10),
        child: Text(title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CharityConnectTheme.backgroundColor,
      appBar: AppBar(
        backgroundColor: CharityConnectTheme.primaryColor,
        foregroundColor: Colors.white,
        title: const Text('Apply to volunteer'),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            Text(widget.branch.name,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text(
              'To keep families safe, staff review every volunteer before they can see events and announcements. You\'ll be able to see them once you\'re approved.',
              style: TextStyle(color: CharityConnectTheme.secondaryTextColor, height: 1.4),
            ),
            const SizedBox(height: 18),
            LivePhotoField(
              photo: _photo,
              onChanged: (f) => setState(() => _photo = f),
              errorText: _triedSubmit && _photo == null ? 'Take a photo of yourself' : null,
            ),
            _section('About you'),
            _field(_name, 'Full legal name',
                validator: (v) => FormChecks.required(v, 'your full name'),
                caps: TextCapitalization.words),
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: InkWell(
                onTap: _pickDob,
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Date of birth',
                    border: const OutlineInputBorder(),
                    errorText: _triedSubmit ? _dobError : null,
                    suffixIcon: const Icon(Icons.calendar_today_outlined),
                  ),
                  child: Text(_dob == null
                      ? 'Tap to choose'
                      : '${DateFormat.yMMMd().format(_dob!)}  (age $_age)'),
                ),
              ),
            ),
            _field(_zip, 'Zip code',
                validator: FormChecks.zip, keyboard: TextInputType.number),
            _section('Contact'),
            _field(_email, 'Email',
                validator: FormChecks.email, keyboard: TextInputType.emailAddress),
            _field(_phone, 'Phone number',
                validator: FormChecks.phone, keyboard: TextInputType.phone),
            if (_isMinor) ...[
              _section('Parent or guardian'),
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Text('Volunteers under 18 need a parent or guardian\'s details.',
                    style: TextStyle(color: CharityConnectTheme.secondaryTextColor)),
              ),
              _field(_guardianName, 'Parent or guardian\'s name',
                  validator: (v) => FormChecks.required(v, 'their name'),
                  caps: TextCapitalization.words),
              _field(_guardianPhone, 'Parent or guardian\'s phone',
                  validator: (v) => FormChecks.phone(v, what: 'their phone number'),
                  keyboard: TextInputType.phone),
            ],
            // Required under 18; adults may leave both blank (but not just one).
            _section(_isMinor ? 'Emergency contact' : 'Emergency contact (optional)'),
            _field(_emergencyName, 'Name',
                validator: (v) => _isMinor || _emergencyPhone.text.trim().isNotEmpty
                    ? FormChecks.required(v, 'a name')
                    : null,
                caps: TextCapitalization.words),
            _field(_emergencyPhone, 'Phone',
                validator: (v) => FormChecks.phone(v,
                    optional: !_isMinor && _emergencyName.text.trim().isEmpty,
                    what: 'their phone number'),
                keyboard: TextInputType.phone),
            _section('Anything else'),
            _field(_reason, 'Why would you like to volunteer? (optional)',
                maxLines: 3, caps: TextCapitalization.sentences),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _agreed,
              onChanged: (v) => setState(() => _agreed = v ?? false),
              title: const Text(
                  'I agree to follow the volunteer guidelines, and I confirm these details are true. Staff may ask for photo ID at my first shift.'),
              subtitle: _triedSubmit && !_agreed
                  ? const Text('Please agree to continue',
                      style: TextStyle(color: CharityConnectTheme.errorColor))
                  : null,
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 50,
              child: ElevatedButton(
                onPressed: _submitting ? null : _submit,
                child: _submitting
                    ? const SizedBox(
                        width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : const Text('Send application'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
