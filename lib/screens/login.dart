import 'package:dscvr/data/api.dart';
import 'package:dscvr/models/auth.dart';
import 'package:dscvr/screens/auth_soft.dart';
import 'package:dscvr/screens/auth_widgets.dart';
import 'package:dscvr/state/services.dart';
import 'package:dscvr/theme/app_theme.dart';
import 'package:dscvr/theme/tokens.dart';
import 'package:dscvr/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  final DSCVRAuth _auth = DSCVRAuth();
  bool _obscure = true;
  bool _loading = false;
  bool _googleLoading = false;
  int _step = 0; // 0 email, 1 password
  bool _forward = true;
  String? _emailError;
  String? _passError;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  void _next() {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty) {
      setState(() => _emailError = 'Enter your email');
      return;
    }
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _emailError = 'That email doesn\'t look right');
      return;
    }
    setState(() {
      _emailError = null;
      _passError = null;
      _forward = true;
      _step = 1;
    });
  }

  void _back() => setState(() {
        _forward = false;
        _passError = null;
        _step = 0;
      });

  Future<void> _submit() async {
    if (_passCtrl.text.isEmpty) {
      setState(() => _passError = 'Enter your password');
      return;
    }
    setState(() {
      _passError = null;
      _loading = true;
    });
    try {
      await _auth.signInWithEmail(email: _emailCtrl.text.trim(), password: _passCtrl.text.trim());
      // DSCVRAuth().userStream emits the signed-in user →
      // StreamBuilder in main.dart rebuilds → navigates to HomePage.
    } on DSCVRAuthException catch (e) {
      if (!mounted) return;
      setState(() => _passError = e.message);
    } catch (_) {
      if (!mounted) return;
      Toasts.error(context, 'Something went wrong');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _googleSignIn() async {
    setState(() => _googleLoading = true);
    try {
       await _auth.signInWithGoogle();
      // Same pattern — auth state change handles navigation automatically.
    } on DSCVRAuthException catch (e) {
      if (!mounted) return;
      Toasts.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      Toasts.error(context, 'Google sign-in failed');
    } finally {
      if (mounted) setState(() => _googleLoading = false);
    }
  }

  Future<void> _forgotPassword() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      Toasts.show(context, 'Enter your email above first', kind: ToastKind.warning);
      return;
    }
    try {
      try {
        await context.services.api.post('/email/password-reset', {'email': email});
      } on ApiException catch (e) {
        if (e.status == 429) rethrow;
        await _auth.sendPasswordResetEmail(email); // our email isn't available: use Firebase's
      }
      if (!mounted) return;
      Toasts.success(context, 'Password reset email sent');
    } on DSCVRAuthException catch (e) {
      if (!mounted) return;
      Toasts.error(context, e.message);
    } on ApiException catch (e) {
      if (!mounted) return;
      Toasts.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      Toasts.error(context, 'Could not send reset email');
    }
  }

  Widget _emailStep(DscvrColors c) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Welcome back!', textAlign: TextAlign.center, style: AppTheme.sans(fontSize: 30, fontWeight: FontWeight.w600, color: c.ink, letterSpacing: -.6)),
      const SizedBox(height: 8),
      Text('Your library, your notes, your Pinda chats — all in one place.',
          textAlign: TextAlign.center, style: AppTheme.sans(fontSize: 14, color: c.inkMuted, height: 1.5)),
      const SizedBox(height: 28),
      SoftOutlineButton(
        label: 'Continue with Google',
        leading: const GoogleLogo(),
        loading: _googleLoading,
        onTap: _googleSignIn,
      ),
      const SizedBox(height: 20),
      const SoftDivider(label: 'or'),
      const SizedBox(height: 20),
      AutofillGroup(
        child: SoftField(
          controller: _emailCtrl,
          hint: 'Enter your email',
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.email, AutofillHints.username],
          autofocus: true,
          error: _emailError,
          onChanged: (_) {
            if (_emailError != null) setState(() => _emailError = null);
          },
          onSubmitted: (_) => _next(),
        ),
      ),
      const SizedBox(height: 14),
      SoftButton(label: 'Continue with email', onTap: _next),
      const SizedBox(height: 24),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text("Don't have an account?", style: AppTheme.sans(fontSize: 13, color: c.inkMuted)),
        const SizedBox(width: 4),
        SoftTextLink(label: 'Sign up', strong: true, onTap: () => context.go('/signup')),
      ]),
    ]);
  }

  Widget _passwordStep(DscvrColors c) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(alignment: Alignment.centerLeft, child: SoftBack(onTap: _back)),
      const SizedBox(height: 22),
      Text('Enter your password', style: AppTheme.sans(fontSize: 28, fontWeight: FontWeight.w600, color: c.ink, letterSpacing: -.5)),
      const SizedBox(height: 12),
      Align(alignment: Alignment.centerLeft, child: SoftIdentity(email: _emailCtrl.text.trim(), onTap: _back)),
      const SizedBox(height: 24),
      AutofillGroup(
        child: SoftField(
          controller: _passCtrl,
          hint: 'Your password',
          obscure: _obscure,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.password],
          autofocus: true,
          error: _passError,
          onChanged: (_) {
            if (_passError != null) setState(() => _passError = null);
          },
          onSubmitted: (_) => _submit(),
          trailing: SoftEye(shown: !_obscure, onTap: () => setState(() => _obscure = !_obscure)),
        ),
      ),
      const SizedBox(height: 10),
      Align(alignment: Alignment.centerRight, child: SoftTextLink(label: 'Forgot password?', onTap: _forgotPassword)),
      const SizedBox(height: 10),
      SoftButton(label: 'Sign in', loading: _loading, onTap: _submit),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SoftAuthScaffold(
      panelTitle: 'Welcome back to your library',
      panelBody: 'Your papers, notes and Pinda chats are where you left them.',
      child: SoftEntrance(
        child: SoftStepSwitcher(
          stepKey: _step,
          forward: _forward,
          child: _step == 0 ? _emailStep(c) : _passwordStep(c),
        ),
      ),
    );
  }
}
