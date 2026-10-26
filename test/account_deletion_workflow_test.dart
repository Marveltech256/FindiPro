import 'package:flutter_test/flutter_test.dart';
import 'package:findipro/services/account_deletion_workflow.dart';

void main() {
  for (final failure in ['authentication', 'cleanup', 'delete', 'logout']) {
    test('does not report success after $failure fails', () async {
      final calls = <String>[];
      Future<void> step(String name) async {
        calls.add(name);
        if (name == failure) throw StateError('simulated failure');
      }

      await expectLater(
          AccountDeletionWorkflow.run(
            checkAuthentication: () => step('authentication'),
            cleanUpAccount: () => step('cleanup'),
            deleteAuthentication: () => step('delete'),
            signOut: () => step('logout'),
          ),
          throwsStateError);
      expect(
          calls,
          ['authentication', 'cleanup', 'delete', 'logout'].take([
                'authentication',
                'cleanup',
                'delete',
                'logout'
              ].indexOf(failure) +
              1));
    });
  }

  test('successful deletion performs every step in order', () async {
    final calls = <String>[];
    await AccountDeletionWorkflow.run(
      checkAuthentication: () async {
        calls.add('authentication');
      },
      cleanUpAccount: () async {
        calls.add('cleanup');
      },
      deleteAuthentication: () async {
        calls.add('delete');
      },
      signOut: () async {
        calls.add('logout');
      },
    );
    expect(calls, ['authentication', 'cleanup', 'delete', 'logout']);
  });
}
