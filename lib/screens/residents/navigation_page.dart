import 'package:flutter/material.dart';
import 'package:rmhconnect/screens/messages/messages_tab.dart';
import 'package:rmhconnect/screens/residents/profile_page.dart';
import 'package:rmhconnect/screens/residents/residents_home.dart';
import 'package:rmhconnect/screens/residents/discover_page.dart';
import 'package:rmhconnect/screens/residents/tutorial_page.dart';
import 'package:rmhconnect/theme.dart';

class NavigationPage extends StatefulWidget {
  const NavigationPage({super.key});

  @override
  State<NavigationPage> createState() => _NavigationPageState();
}

class _NavigationPageState extends State<NavigationPage> {
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
        (_) => TutorialPage.showIfFirstTime(context));
  }

  static final List<Widget> _pages = <Widget>[
    ResidentsHome(),
    DiscoveryPage(),
    MessagesTab(),
    ProfilePage()
  ];

  void _onItemTapped(int index){
    setState((){
      _selectedIndex = index;
    });
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _pages[_selectedIndex],

      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Colors.grey.shade200, width: 1)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 8,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: SafeArea(
          child: BottomNavigationBar(
            currentIndex: _selectedIndex,
            onTap: _onItemTapped,
            type: BottomNavigationBarType.fixed,
            backgroundColor: Colors.white,
            elevation: 0,
            selectedItemColor: CharityConnectTheme.primaryColor,
            unselectedItemColor: CharityConnectTheme.secondaryTextColor,
            showSelectedLabels: true,
            showUnselectedLabels: true,
            selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
            unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 12),
            items: const [
              BottomNavigationBarItem(icon: Icon(Icons.home), label: "Home"),
              BottomNavigationBarItem(icon: Icon(Icons.explore), label: "Discover"),
              BottomNavigationBarItem(icon: Icon(Icons.chat_bubble_outline), label: "Messages"),
              BottomNavigationBarItem(icon: Icon(Icons.person), label: "Profile"),
            ],
          ),
        ),
      ),
    );

  }
}
