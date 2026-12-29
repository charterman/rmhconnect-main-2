import 'package:flutter_test/flutter_test.dart';
import 'package:rmhconnect/services/messaging_access.dart';

void main() {
  const branches = ['Downtown', 'Northside'];
  bool can(Map<String, dynamic> me, Map<String, dynamic> other) =>
      MessagingAccess.canMessage(
          me: me, other: other, existingBranches: branches);

  final branchless = {'role': {}, 'location': null}; // no `orgs` field at all
  final downtown = {'role': {}, 'orgs': ['Downtown']};
  final downtown2 = {'role': {}, 'orgs': ['downtown ', 'Northside']};
  final northside = {'role': {}, 'orgs': ['Northside']};
  final downtownAdmin = {'role': {'Downtown': 'admin'}, 'orgs': []};
  final northsideAdmin = {'role': {'Northside': 'admin'}};
  final legacyAdmin = {'role': 'admin', 'location': 'Downtown'};
  final goneAdmin = {'role': {'Closed': 'admin'}};
  final superAdmin = {'role': 'super_admin'};
  final superInDowntown = {'role': 'super_admin', 'orgs': ['Downtown']};
  final superAndAdmin = {'role': {'Downtown': 'admin', 'x': 'super_admin'}};

  test('no branch: only branch admins, never super admins', () {
    expect(can(branchless, downtownAdmin), isTrue);
    expect(can(branchless, legacyAdmin), isTrue);
    expect(can(branchless, superAdmin), isFalse);
    expect(can(branchless, superAndAdmin), isFalse);
    expect(can(branchless, superInDowntown), isFalse);
    expect(can(branchless, downtown), isFalse);
    expect(can(branchless, branchless), isFalse);
    expect(can(branchless, goneAdmin), isFalse);
  });

  test('in a branch: only people sharing one', () {
    expect(can(downtown, downtown2), isTrue);
    expect(can(downtown, downtownAdmin), isTrue);
    expect(can(downtown, legacyAdmin), isTrue);
    expect(can(downtown, superInDowntown), isTrue);
    expect(can(downtown, northside), isFalse);
    expect(can(downtown, northsideAdmin), isFalse);
    expect(can(downtown, superAdmin), isFalse);
    expect(can(downtown, branchless), isFalse);
  });

  test('deleted branches do not count', () {
    final onlyDeleted = {'role': {}, 'orgs': ['Closed']};
    expect(can(onlyDeleted, {'role': {}, 'orgs': ['Closed']}), isFalse);
    expect(can(onlyDeleted, downtownAdmin), isTrue);
    expect(can(goneAdmin, downtown), isFalse);
  });

  test('admins and super admins can message anyone', () {
    for (final me in [downtownAdmin, legacyAdmin, superAdmin]) {
      expect(can(me, branchless), isTrue);
      expect(can(me, northside), isTrue);
      expect(can(me, superAdmin), isTrue);
    }
  });
}
