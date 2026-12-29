import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rmhconnect/services/org_directory.dart';
import 'package:rmhconnect/widgets/my_organizations.dart';

void main() {
  Future<void> pump(WidgetTester t, List<Branch> charities,
          [List<Map<String, dynamic>> memberships = const []]) =>
      t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MyOrganizationsList(
              charities: charities, memberships: memberships),
        ),
      ));

  testWidgets('a charity with no photo or description still shows', (t) async {
    await pump(t, const [
      Branch('1', {'name': 'testBranch', 'location': 'Test location'}),
    ]);
    expect(t.takeException(), isNull);
    expect(find.text('testBranch'), findsOneWidget);
    expect(find.text('Test location'), findsOneWidget);
  });

  testWidgets('organizations show with the user\'s role; declined ones do not',
      (t) async {
    await pump(t, const [], const [
      {'orgId': 'a', 'orgName': 'School', 'status': 'approved', 'role': 'leader'},
      {'orgId': 'b', 'orgName': 'Club', 'status': 'pending', 'role': 'member'},
      {'orgId': 'd', 'orgName': 'New', 'status': 'pending', 'role': 'leader'},
      {'orgId': 'c', 'orgName': 'Nope', 'status': 'denied', 'role': 'member'},
    ]);
    expect(find.text('School'), findsOneWidget);
    expect(find.text('Leader'), findsOneWidget);
    expect(find.text('Waiting for a leader to approve you'), findsOneWidget);
    expect(find.text('Waiting for an admin to approve it'), findsOneWidget);
    expect(find.text('Nope'), findsNothing);
  });

  testWidgets('nothing joined', (t) async {
    await pump(t, const []);
    expect(find.textContaining('haven\'t joined'), findsOneWidget);
  });
}
