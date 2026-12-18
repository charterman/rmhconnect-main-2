import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/widgets/brand_logo.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/services/account_manager.dart';
import 'package:rmhconnect/services/auth_routing.dart';
import 'package:rmhconnect/services/user_id_service.dart';
import 'package:rmhconnect/services/session.dart';

class LoginPage extends StatefulWidget {
  /// Pre-fills the email (used when switching to a saved profile).
  final String? initialEmail;
  /// Optional message shown above the form.
  final String? notice;
  const LoginPage({super.key, this.initialEmail, this.notice});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  String email = '';
  String password = '';
  String error = '';
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  /// Plain-language login errors (with Firebase's code for troubleshooting).
  String _loginErrorMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
      case 'INVALID_LOGIN_CREDENTIALS':
        return 'Wrong email or password, or this account no longer exists. (${e.code})';
      case 'user-disabled':
        return 'This account has been turned off by an administrator. (${e.code})';
      case 'too-many-requests':
        return 'Too many attempts. Wait a few minutes, or reset the password. (${e.code})';
      case 'invalid-email':
        return 'That email address is not valid. (${e.code})';
      case 'network-request-failed':
        return 'No internet connection. (${e.code})';
      default:
        return '${e.message ?? 'Could not log in.'} (${e.code})';
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialEmail != null) {
      email = widget.initialEmail!;
      _emailController.text = email;
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: FocusManager.instance.primaryFocus!.unfocus,
      child: Scaffold(
          appBar: AppBar(
              title: const Text('Login'),
              backgroundColor: backgroundColor
          ),
          body: SingleChildScrollView(
            child: Padding(
              padding: /*const*/ EdgeInsets.all(resizedHeight(context, 30.0)),
              child: Form(
                key: _formKey,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(0,0,0,0),
                      child: const BrandLogo(height: 450),
                    ),
                    if (widget.notice != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(widget.notice!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 0.0),
                      child: TextFormField(
                        controller: _emailController,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                        ),
                        validator: (String? email) {
                          if (email == null || email.isEmpty) {
                            return 'Please enter your email';
                          }
                          return null;
                        },
                        onChanged: (val) => setState(() => email = val)
                      ),
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 0.0),
                      child: TextFormField(
                        controller: _passwordController,
                        obscureText: true,
                        decoration: const InputDecoration(
                            labelText: 'Password'
                        ),
                        validator: (String? email) {
                          if (email == null || email.isEmpty) {
                            return 'We are sure you have a password';
                          }
                          return null;
                        },
                        onChanged: (val) => setState(() => password = val)
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(0, 30, 0, 0),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () async {
                            setState(() { error = ''; });
                            if (_formKey.currentState!.validate()) {
                              try {
                                final credential = await Session.signInAuth.signInWithEmailAndPassword(
                                  email: email,
                                  password: password,
                                );
                                final userDoc = await Session.signInDb.collection('users').doc(credential.user!.uid).get();
                                if (!userDoc.exists) {
                                  // The login exists but its profile record was deleted.
                                  await Session.signInAuth.signOut();
                                  setState(() {
                                    error = 'This login works, but its profile was deleted from the database, so the app has nothing to open. An admin needs to restore the profile, or you can sign up again with a different email.';
                                  });
                                  return;
                                }
                                // Make this the profile in use and add it to the profile list.
                                await AccountManager.finishSignIn(
                                  name: (userDoc.data()?['name'] as String?) ?? '',
                                );
                                // Backfill a unique user ID for accounts created before IDs existed.
                                UserIdService.ensureUserId(credential.user!.uid).catchError((_) => null);
                                if (!context.mounted) return;
                                routeSignedInUser(context, userDoc.data());
                              } on FirebaseAuthException catch (e) {
                                setState(() { error = _loginErrorMessage(e); });
                              } catch (e) {
                                setState(() { error = e.toString(); });
                              }
                            }
                          },
                          style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blue
                          ),
                          child: const Text(
                              'Log In',
                              style: TextStyle(
                                  color: Colors.white
                              )
                          ),
                        ),
                      ),
                    ),
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 0),
                        child: TextButton(
                            onPressed: (){
                              Navigator.pushReplacementNamed(context, '/signup');
                            },
                            child: const Text(
                                "First time? Sign up!",
                                style: TextStyle(
                                    color: Colors.blue
                                )
                            )
                        )
                    ),
                    if (error.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(error, style: TextStyle(color: Colors.red)),
                    ],
                  ],
                ),
              ),
            ),
          )
      ),
    );
  }
}
