import 'package:flutter/material.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/services/session.dart';

class _Step {
  final IconData icon;
  final String title;
  final String body;
  const _Step(this.icon, this.title, this.body);
}

/// A short, large-print walkthrough for first-time volunteers. Shown once
/// automatically, and can be replayed from the profile settings.
class TutorialPage extends StatefulWidget {
  const TutorialPage({super.key});

  static const String seenField = 'tutorialSeen';

  /// Shows the tutorial if the signed-in user hasn't seen it yet.
  static Future<void> showIfFirstTime(BuildContext context) async {
    final uid = Session.auth.currentUser?.uid;
    if (uid == null) return;
    try {
      final doc =
          await Session.db.collection('users').doc(uid).get();
      if (doc.data()?[seenField] == true || !context.mounted) return;
      await open(context);
    } catch (_) {}
  }

  static Future<void> open(BuildContext context) => Navigator.push(
        context,
        MaterialPageRoute(
            fullscreenDialog: true, builder: (_) => const TutorialPage()),
      );

  @override
  State<TutorialPage> createState() => _TutorialPageState();
}

class _TutorialPageState extends State<TutorialPage> {
  static const _steps = [
    _Step(Icons.waving_hand_outlined, 'Welcome!',
        'This short guide shows you how to use the app. It takes about one minute.\n\nTap the big blue button to go to the next step.'),
    _Step(Icons.explore_outlined, 'Find a charity',
        'Tap "Discover" at the bottom of the screen to see charities.\n\nTap a charity, then tap "Apply" to volunteer with it.'),
    _Step(Icons.event_available_outlined, 'Sign up to volunteer',
        'Open an event and tap "Request to Join".\n\nA staff member will check your request. When you are accepted, the event will say "Approved".'),
    _Step(Icons.chat_bubble_outline, 'Messages',
        'Tap "Messages" at the bottom of the screen to talk with staff.'),
    _Step(Icons.person_outline, 'Your profile',
        'Tap "Profile" to see your volunteer ID, your hours, and the events you signed up for.\n\nYou can watch this guide again from the settings button on your profile.'),
  ];

  final _controller = PageController();
  int _index = 0;

  bool get _isLast => _index == _steps.length - 1;

  Future<void> _finish() async {
    final uid = Session.auth.currentUser?.uid;
    if (uid != null) {
      try {
        await Session.db
            .collection('users')
            .doc(uid)
            .update({TutorialPage.seenField: true});
      } catch (_) {}
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.topRight,
              child: TextButton(
                onPressed: _finish,
                child: const Text('Skip',
                    style: TextStyle(fontSize: 18)),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _steps.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) {
                  final step = _steps[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 140,
                          height: 140,
                          decoration: BoxDecoration(
                            color: CharityConnectTheme.primaryColor
                                .withOpacity(0.1),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(step.icon,
                              size: 72,
                              color: CharityConnectTheme.primaryColor),
                        ),
                        const SizedBox(height: 36),
                        Text(step.title,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 30, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 18),
                        Text(step.body,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 20, height: 1.45)),
                      ],
                    ),
                  );
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                _steps.length,
                (i) => AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 5),
                  width: i == _index ? 26 : 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: i == _index
                        ? CharityConnectTheme.primaryColor
                        : Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
              child: Row(
                children: [
                  if (_index > 0) ...[
                    Expanded(
                      child: SizedBox(
                        height: 60,
                        child: OutlinedButton(
                          onPressed: () => _controller.previousPage(
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeOut),
                          child: const Text('Back',
                              style: TextStyle(fontSize: 20)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    flex: 2,
                    child: SizedBox(
                      height: 60,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: CharityConnectTheme.primaryColor),
                        onPressed: _isLast
                            ? _finish
                            : () => _controller.nextPage(
                                duration: const Duration(milliseconds: 250),
                                curve: Curves.easeOut),
                        child: Text(_isLast ? 'Get started' : 'Next',
                            style: const TextStyle(
                                fontSize: 22, color: Colors.white)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
