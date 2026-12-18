import 'package:flutter/material.dart';
import 'package:rmhconnect/widgets/brand_logo.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/services/account_manager.dart';
import 'package:rmhconnect/services/auth_routing.dart';
import 'package:rmhconnect/services/user_id_service.dart';
import 'package:rmhconnect/services/session.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  /*final TextStyle versionStyle = TextStyle(
    color: Colors.white.withOpacity(0.5),
    fontSize: resizedHeight(context, 32)
  );*/
  TextStyle versionStyle(context){
    return TextStyle(
      color: Colors.white.withOpacity(0.5),
      fontSize: resizedHeight(context, 32)
    );
  }

  /*final TextStyle titleStyle = TextStyle(
      fontSize: 32
  );*/
TextStyle titleStyle(context){
  return TextStyle(
      fontSize: resizedHeight(context, 32)
  );
}

  @override
  void initState(){
    super.initState();
    init();
  }

  Future<void> init() async{
    await Future.delayed(const Duration(seconds: 3));

    final user = Session.auth.currentUser;
    print("-1");
    if (user != null) {
      // Backfill a unique user ID for accounts created before IDs existed.
      UserIdService.ensureUserId(user.uid).catchError((_) => null);
      final userDoc = await Session.db
          .collection('users')
          .doc(user.uid)
          .get();
      print("0");
      if (!userDoc.exists) {
        await Session.auth.signOut();
        if (!mounted) return;
        Navigator.pushReplacementNamed(context, '/login');
        return;
      }
      await AccountManager.rememberCurrent(
          name: (userDoc.data()?['name'] as String?) ?? '');
      if (!mounted) return;
      routeSignedInUser(context, userDoc.data());
    } else {
      Navigator.pushReplacementNamed(context, '/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CharityConnectTheme.backgroundColor,
      body:
        SafeArea(
          child: Center(
            child: Column(
              //mainAxisAlignment: MainAxisAlignment.center,
              children:[
                const BrandLogo(height: 450),
                Spacer(flex: resizedHeight(context, 1).round()),
                Padding(
                  padding: /*const*/ EdgeInsets.symmetric(vertical: resizedHeight(context, 50), horizontal: 0),
                  child: Text(
                      "Version 2.0.0",
                      style: versionStyley
                  ),
                ),
              ]
            ),
          )
        )

    );
  }
}
