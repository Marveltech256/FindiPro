import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

/// A retained route must not display the previous account's private work data.
mixin AccountSessionGuard<T extends StatefulWidget> on State<T> {
  String? _sessionSubject;
  StreamSubscription<User?>? _session;
  @override
  void initState() {
    super.initState();
    _sessionSubject = FirebaseAuth.instance.currentUser?.uid;
    _session = FirebaseAuth.instance.authStateChanges().listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _session?.cancel();
    super.dispose();
  }

  bool get sessionActive =>
      _sessionSubject != null &&
      FirebaseAuth.instance.currentUser?.uid == _sessionSubject;
  Widget buildForSession(BuildContext context);
  @override
  Widget build(BuildContext context) {
    if (_sessionSubject == null ||
        FirebaseAuth.instance.currentUser?.uid != _sessionSubject) {
      return Scaffold(
          appBar: AppBar(title: const Text('Account changed')),
          body: const Center(
              child: Text(
                  'Close this page and reopen it from your signed-in account.')));
    }
    return buildForSession(context);
  }
}
