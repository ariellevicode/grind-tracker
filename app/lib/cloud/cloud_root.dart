import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../data/store.dart';
import '../platform/idle.dart';
import '../ui/home.dart';
import 'firestore_remote.dart';
import 'sign_in_screen.dart';

/// Signs in, then runs the app on the account's synced data. Signing out
/// goes back to the sign-in screen.
class CloudRoot extends StatefulWidget {
  final Directory dataDir;
  final String device;
  const CloudRoot({super.key, required this.dataDir, required this.device});

  @override
  State<CloudRoot> createState() => _CloudRootState();
}

class _CloudRootState extends State<CloudRoot> {
  StreamSubscription<User?>? _authSub;
  bool _authKnown = false;
  User? _user;
  AppController? _controller;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _authSub = FirebaseAuth.instance.authStateChanges().listen(_onUser);
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _onUser(User? user) async {
    if (user?.uid == _user?.uid && _authKnown) return;
    final old = _controller;
    setState(() {
      _authKnown = true;
      _user = user;
      _controller = null;
      _error = null;
    });
    old?.dispose();
    if (user == null) return;
    try {
      final sep = Platform.pathSeparator;
      final dir = widget.dataDir.path;
      final store = SyncStore(
        remote: FirestoreRemote(FirebaseFirestore.instance, user.uid),
        local: FileStore(File('$dir${sep}grind_data.json')),
        accountFile: File('$dir${sep}sync_account.txt'),
        uid: user.uid,
      );
      final c = AppController(
        store: store,
        idle: platformIdleSource(),
        device: widget.device,
        account: Account(
          email: user.email ?? '',
          signOut: () => FirebaseAuth.instance.signOut(),
        ),
      );
      await c.init();
      if (!mounted || _user?.uid != user.uid) {
        c.dispose();
        return;
      }
      c.startTicking();
      setState(() => _controller = c);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c != null) return GrindApp(key: ValueKey(_user!.uid), controller: c);
    return MaterialApp(
      title: 'Grind Tracker',
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      home: !_authKnown
          ? const _Loading()
          : _user == null
          ? const SignInScreen()
          : _error != null
          ? _LoadError(error: _error!, onRetry: () => _retry())
          : const _Loading(),
    );
  }

  void _retry() {
    final u = _user;
    _user = null;
    _onUser(u);
  }
}

class _Loading extends StatelessWidget {
  const _Loading();
  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}

class _LoadError extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;
  const _LoadError({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text("Couldn't load your data."),
            const SizedBox(height: 8),
            Text('$error', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('Try again')),
            TextButton(
              onPressed: () => FirebaseAuth.instance.signOut(),
              child: const Text('Sign out'),
            ),
          ],
        ),
      ),
    ),
  );
}
