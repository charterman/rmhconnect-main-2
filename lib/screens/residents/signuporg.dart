import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/services/session.dart';

class Signuporg extends StatefulWidget {
  final String photor;
  final String namee;
  final String linfo;
  const Signuporg({super.key, required this.photor, required this.namee, required this.linfo});

  @override
  State<Signuporg> createState() => _SignuporgState();
}



class _SignuporgState extends State<Signuporg> {
  late bool joined = false;
  late String button = "Join";

  @override
  void initState(){
    super.initState();
    Checkorg();

  }
  Future <void> Checkorg() async{
    final db = Session.db;
    final userid = Session.auth.currentUser!.uid;
    final user = db.collection('users').doc(userid).get();
    user.then(
        (DocumentSnapshot doc) {
          final data = doc.data() as Map<String, dynamic>;
          final org = List<String>.from(data['orgs'] ?? []);
          print(org);
          if(org.contains(widget.namee) == false){
            setState(() {joined = false;});
          }
          else{
            setState(() {joined = true;});
          }
          if(joined == false){
            setState(() {button = "Join";});
          }
          else{
            setState(() {button = "Leave";});
          }
        }
    );



  }

  void _toggleFollow() {
    final db = Session.db;
    final docRef = db.collection('users').doc(Session.auth.currentUser!.uid);
    if (joined == false) {
      docRef.update({'orgs': FieldValue.arrayUnion([widget.namee])});
      setState(() {
        joined = true;
        button = "Leave";
      });
    } else {
      docRef.update({'orgs': FieldValue.arrayRemove([widget.namee])});
      setState(() {
        joined = false;
        button = "Join";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CharityConnectTheme.backgroundColor,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            backgroundColor: CharityConnectTheme.primaryColor,
            pinned: true,
            expandedHeight: 220,
            leading: const ImageBackButton(),
            flexibleSpace: FlexibleSpaceBar(
              background: HeaderImage(url: widget.photor, fallbackText: initialsOf(widget.namee)),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          widget.namee,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: CharityConnectTheme.textColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton(
                        onPressed: _toggleFollow,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: joined ? Colors.white : CharityConnectTheme.primaryColor,
                          foregroundColor: joined ? CharityConnectTheme.primaryColor : Colors.white,
                          side: joined ? const BorderSide(color: CharityConnectTheme.primaryColor) : null,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                        ),
                        child: Text(button, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'About',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: CharityConnectTheme.textColor),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.linfo,
                    style: const TextStyle(fontSize: 14.5, color: CharityConnectTheme.secondaryTextColor, height: 1.5),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
