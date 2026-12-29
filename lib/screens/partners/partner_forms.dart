import 'dart:io';

import 'package:flutter/material.dart';
import 'package:rmhconnect/screens/residents/charity_application_page.dart' show FormChecks;
import 'package:rmhconnect/services/partner_org_service.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/live_photo_field.dart';

/// Joining an organization (or creating one): a live photo, full name, and
/// a phone number or email. Leaders review join requests.
class PartnerJoinPage extends StatefulWidget {
  /// The organization to join; null to create a new one.
  final PartnerOrg? org;
  const PartnerJoinPage({super.key, this.org});

  bool get creating => org == null;

  @override
  State<PartnerJoinPage> createState() => _PartnerJoinPageState();
}

class _PartnerJoinPageState extends State<PartnerJoinPage> {
  final _form = GlobalKey<FormState>();
  final _orgName = TextEditingController();
  final _orgAbout = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  File? _photo;
  bool _tried = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _prefill();
  }

  Future<void> _prefill() async {
    final user = Session.auth.currentUser;
    if (user == null) return;
    final d = (await Session.db.collection('users').doc(user.uid).get()).data() ?? {};
    if (!mounted) return;
    setState(() {
      _name.text = (d['name'] ?? '').toString().trim();
      _email.text = (user.email ?? d['email'] ?? '').toString();
      _phone.text = (d['phone'] ?? '').toString();
    });
  }

  @override
  void dispose() {
    for (final c in [_orgName, _orgAbout, _name, _email, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Phone or email: at least one, and any given must be valid.
  String? get _contactError {
    final e = _email.text.trim(), p = _phone.text.trim();
    if (e.isEmpty && p.isEmpty) return 'Give a phone number or an email';
    return null;
  }

  Future<void> _submit() async {
    setState(() => _tried = true);
    final ok = _form.currentState!.validate();
    if (!ok || _photo == null || _contactError != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Please fix the highlighted items.')));
      return;
    }
    setState(() => _busy = true);
    try {
      if (widget.creating) {
        final id = await PartnerOrgService.create(
          name: _orgName.text,
          description: _orgAbout.text,
          fullName: _name.text,
          email: _email.text,
          phone: _phone.text,
          photo: _photo!,
        );
        if (!mounted) return;
        Navigator.pop(context, id);
      } else {
        await PartnerOrgService.requestToJoin(
          org: widget.org!,
          fullName: _name.text,
          email: _email.text,
          phone: _phone.text,
          photo: _photo!,
        );
        if (!mounted) return;
        Navigator.pop(context, widget.org!.id);
      }
    } on StateError catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Something went wrong: $e')));
    }
  }

  Widget _field(TextEditingController c, String label,
          {String? Function(String?)? validator,
          TextInputType? keyboard,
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
          onChanged: (_) {
            if (_tried) setState(() {});
          },
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final creating = widget.creating;
    return Scaffold(
      backgroundColor: CharityConnectTheme.backgroundColor,
      appBar: AppBar(
        backgroundColor: CharityConnectTheme.primaryColor,
        foregroundColor: Colors.white,
        title: Text(creating ? 'Create an organization' : 'Join ${widget.org!.name}'),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            Text(
              creating
                  ? 'An admin reviews every new organization. Once it\'s approved you\'ll be its first leader: you can let people in, ask charities to let you follow them, and choose which events and announcements members see.'
                  : 'The organization\'s leaders will review your request. Once you\'re in, you\'ll see the events and announcements they share, and can sign up through them.',
              style: const TextStyle(color: CharityConnectTheme.secondaryTextColor, height: 1.4),
            ),
            const SizedBox(height: 18),
            if (creating) ...[
              _field(_orgName, 'Organization name',
                  validator: (v) => FormChecks.required(v, 'a name'),
                  caps: TextCapitalization.words),
              _field(_orgAbout, 'About the organization',
                  validator: (v) => FormChecks.required(v, 'a short description'),
                  maxLines: 3,
                  caps: TextCapitalization.sentences),
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Your details (as the leader)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ],
            LivePhotoField(
              photo: _photo,
              onChanged: (f) => setState(() => _photo = f),
              errorText: _tried && _photo == null ? 'Take a photo of yourself' : null,
            ),
            const SizedBox(height: 18),
            _field(_name, 'Full name',
                validator: (v) => FormChecks.required(v, 'your full name'),
                caps: TextCapitalization.words),
            _field(_phone, 'Phone number',
                validator: (v) => FormChecks.phone(v, optional: true),
                keyboard: TextInputType.phone),
            _field(_email, 'Email',
                validator: (v) => FormChecks.email(v, optional: true),
                keyboard: TextInputType.emailAddress),
            if (_tried && _contactError != null)
              Text(_contactError!,
                  style: const TextStyle(color: CharityConnectTheme.errorColor, fontSize: 12.5)),
            const SizedBox(height: 18),
            SizedBox(
              height: 50,
              child: ElevatedButton(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox(
                        width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : Text(creating ? 'Send for approval' : 'Send request'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
