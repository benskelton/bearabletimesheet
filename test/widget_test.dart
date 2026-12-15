import 'package:bearabletimesheet/copy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('primary actions stay plain', () {
    expect(Copy.save, 'Save');
    expect(Copy.invite, 'Invite');
    expect(Copy.unlock, 'Unlock');
    expect(Copy.continueAction, 'Continue');
    expect(Copy.signOut, 'Sign Out');
    expect(Copy.cancel, 'Cancel');
    expect(Copy.confirm, 'Confirm');
    expect(
      Copy.unlockCaption,
      'Unlock, and they may amend that old day. Twenty-four hours of clemency, then it shuts.',
    );
    expect(Copy.inviteCaption, 'Here one adds a person.');
    expect(Copy.createWorkspace, 'Create Workspace');
  });
}
