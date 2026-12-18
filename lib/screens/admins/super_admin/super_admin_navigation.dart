import 'package:flutter/material.dart';
import 'package:rmhconnect/screens/admins/admin_home.dart';
import 'package:rmhconnect/screens/admins/admin_profile.dart';
import 'package:rmhconnect/screens/admins/approvals_page.dart';
import 'package:rmhconnect/screens/admins/super_admin/super_admin_branches.dart';
import 'package:rmhconnect/screens/admins/super_admin/super_admin_profile.dart';
import 'package:rmhconnect/screens/messages/messages_tab.dart';

import '../../../theme.dart';

class SuperAdminNavigation extends StatefulWidget {
  const SuperAdminNavigation({super.key});

  @override
  State<SuperAdminNavigation> createState() => _SuperAdminNavigationState();
}

class _SuperAdminNavigationState extends State<SuperAdminNavigation> {
  int _selectedIndex = 0;

  static final List<Widget> _pages = <Widget>[
    AdminHome(),
    SuperAdminBranches(),
    ApprovalsPage(),
    MessagesTab(),
    AdminProfile()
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
              BottomNavigationBarItem(icon: Icon(Icons.add_box_outlined), label: "Charities"),
              BottomNavigationBarItem(icon: Icon(Icons.how_to_reg_outlined), label: "Approvals"),
              BottomNavigationBarItem(icon: Icon(Icons.chat_bubble_outline), label: "Messages"),
              BottomNavigationBarItem(icon: Icon(Icons.person), label: "Profile"),
            ],
          ),
        ),
      ),
    );
  }
}

