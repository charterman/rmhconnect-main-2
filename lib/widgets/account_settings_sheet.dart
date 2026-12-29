import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/services/account_manager.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/services/session.dart';

/// The gear menu on every profile page: switch / add / remove profiles,
/// log out, delete account (and optionally replay the tutorial).
Future<void> showAccountSettingsSheet(
  BuildContext context, {
  VoidCallback? onReplayTutorial,
}) async {
  // Make sure whoever is signed in shows up in the profile list.
  await AccountManager.rememberCurrent();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _AccountSettingsSheet(onReplayTutorial: onReplayTutorial),
  );
}

class _AccountSettingsSheet extends StatefulWidget {
  final VoidCallback? onReplayTutorial;
  const _AccountSettingsSheet({this.onReplayTutorial});

  @override
  State<_AccountSettingsSheet> createState() => _AccountSettingsSheetState();
}

class _AccountSettingsSheetState extends State<_AccountSettingsSheet> {
  bool _showProfiles = false;
  bool _removeMode = false;
  bool _busy = false;
  List<SavedAccount> _accounts = [];
  final Set<String> _toRemove = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await AccountManager.accounts();
    if (mounted) setState(() => _accounts = list);
  }

  /// Closes the sheet, then runs [action] (which may change screens).
  Future<void> _closeThen(Future<void> Function() action) async {
    Navigator.pop(context);
    await action();
  }

  Future<void> _addProfile() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Add profile'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'login'),
            child: const ListTile(
              leading: Icon(Icons.login),
              title: Text('Log in to an existing account'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'signup'),
            child: const ListTile(
              leading: Icon(Icons.person_add_alt_1),
              title: Text('Create a new account'),
            ),
          ),
        ],
      ),
    );
    if (choice == 'login') await _closeThen(() => AccountManager.addProfileWithLogin());
    if (choice == 'signup') await _closeThen(AccountManager.addProfileWithSignup);
  }

  Future<void> _removeSelected() async {
    if (_toRemove.isEmpty) return;
    setState(() => _busy = true);
    final removingCurrent = _toRemove.contains(AccountManager.currentUid);
    if (removingCurrent) {
      final ids = Set<String>.from(_toRemove);
      await _closeThen(() => AccountManager.removeProfiles(ids));
      return;
    }
    await AccountManager.removeProfiles(_toRemove);
    _toRemove.clear();
    await _load();
    if (mounted) {
      setState(() {
        _busy = false;
        _removeMode = false;
      });
    }
  }

  Future<void> _deleteAccount() async {
    final user = Session.auth.currentUser;
    if (user == null) return;
    final deleted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DeleteAccountDialog(email: user.email ?? ''),
    );
    if (deleted == true && mounted) {
      await _closeThen(AccountManager.continueWithNextAccount);
    }
  }

  Widget _handle() => Container(
        width: 40,
        height: 4,
        margin: const EdgeInsets.only(top: 8, bottom: 12),
        decoration: BoxDecoration(
          color: Colors.grey[300],
          borderRadius: BorderRadius.circular(2),
        ),
      );

  Widget _accountTile(SavedAccount a) {
    final isCurrent = a.uid == AccountManager.currentUid;
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 32, right: 16),
      leading: const PersonAvatar(radius: 18),
      title: Text(a.displayName, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        isCurrent
            ? 'Signed in'
            : a.signedIn
                ? a.email
                : '${a.email} · log in again',
        overflow: TextOverflow.ellipsis,
      ),
      trailing: isCurrent
          ? const Icon(Icons.check_circle, color: CharityConnectTheme.primaryColor)
          : null,
      onTap: isCurrent ? null : () => _closeThen(() => AccountManager.switchTo(a)),
    );
  }

  Widget _menu() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.onReplayTutorial != null)
          ListTile(
            leading: const Icon(Icons.school_outlined),
            title: const Text('Replay app tutorial'),
            onTap: () {
              Navigator.pop(context);
              widget.onReplayTutorial!();
            },
          ),
        ListTile(
          leading: const Icon(Icons.switch_account_outlined),
          title: const Text('Switch profile'),
          trailing: Icon(_showProfiles ? Icons.expand_less : Icons.expand_more),
          onTap: () => setState(() => _showProfiles = !_showProfiles),
        ),
        if (_showProfiles) ...[
          ..._accounts.map(_accountTile),
          ListTile(
            contentPadding: const EdgeInsets.only(left: 32, right: 16),
            leading: const CircleAvatar(
              radius: 18,
              backgroundColor: Color(0xFFE8EEFB),
              child: Icon(Icons.add, color: CharityConnectTheme.primaryColor),
            ),
            title: const Text('Add profile'),
            onTap: _addProfile,
          ),
          ListTile(
            contentPadding: const EdgeInsets.only(left: 32, right: 16),
            leading: const CircleAvatar(
              radius: 18,
              backgroundColor: Color(0xFFFFE8EE),
              child: Icon(Icons.person_remove_outlined,
                  color: CharityConnectTheme.errorColor),
            ),
            title: const Text('Remove profiles'),
            onTap: () => setState(() {
              _removeMode = true;
              _toRemove.clear();
            }),
          ),
          ListTile(
            contentPadding: const EdgeInsets.only(left: 32, right: 16),
            leading: const CircleAvatar(
              radius: 18,
              backgroundColor: Color(0xFFE8EEFB),
              child: Icon(Icons.logout, color: CharityConnectTheme.primaryColor),
            ),
            title: const Text('Log out'),
            onTap: () => _closeThen(AccountManager.logOutCurrent),
          ),
          const Divider(height: 1),
        ],
        ListTile(
          leading: const Icon(Icons.delete, color: Colors.red),
          title: const Text('Delete Account', style: TextStyle(color: Colors.red)),
          onTap: _deleteAccount,
        ),
      ],
    );
  }

  Widget _removeList() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => setState(() => _removeMode = false),
            ),
            const Text('Remove profiles',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            'Removed profiles are logged out on this device. To use one again, tap Add profile and log in.',
            style: TextStyle(color: CharityConnectTheme.secondaryTextColor),
          ),
        ),
        ..._accounts.map((a) => CheckboxListTile(
              value: _toRemove.contains(a.uid),
              onChanged: _busy
                  ? null
                  : (v) => setState(() =>
                      v == true ? _toRemove.add(a.uid) : _toRemove.remove(a.uid)),
              secondary: const PersonAvatar(radius: 18),
              title: Text(a.displayName, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                a.uid == AccountManager.currentUid
                    ? 'Signed in now'
                    : a.email,
                overflow: TextOverflow.ellipsis,
              ),
            )),
        Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: CharityConnectTheme.errorColor),
              onPressed: _toRemove.isEmpty || _busy ? null : _removeSelected,
              child: _busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2.5))
                  : Text(_toRemove.isEmpty
                      ? 'Select profiles to remove'
                      : 'Remove ${_toRemove.length} profile${_toRemove.length == 1 ? '' : 's'}'),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _handle(),
              _removeMode ? _removeList() : _menu(),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for the password, warns that deletion is permanent, and deletes the
/// account. Pops `true` once the account is gone.
class _DeleteAccountDialog extends StatefulWidget {
  final String email;
  const _DeleteAccountDialog({required this.email});

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _pw = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = Session.auth.currentUser!;
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: widget.email, password: _pw.text),
      );
      await AccountManager.deleteCurrentAccount();
      if (mounted) Navigator.pop(context, true);
    } on FirebaseAuthException catch (e) {
      setState(() {
        _busy = false;
        _error = (e.code == 'wrong-password' || e.code == 'invalid-credential')
            ? 'That password is not correct.'
            : (e.message ?? 'Could not delete the account.');
      });
    } catch (e) {
      setState(() {
        _busy = false;
        _error = 'Could not delete the account: $e';
      });
    }
  }

  @override
  void dispose() {
    _pw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Delete account?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'This permanently deletes ${widget.email} and can\'t be undone. Enter your password to confirm.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pw,
            obscureText: true,
            enabled: !_busy,
            decoration: const InputDecoration(labelText: 'Password'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: CharityConnectTheme.errorColor)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: CharityConnectTheme.errorColor),
          onPressed: _busy ? null : _delete,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
              : const Text('Delete'),
        ),
      ],
    );
  }
}
