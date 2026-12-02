import 'dart:async';

import 'package:dscvr/data/api.dart';
import 'package:dscvr/models/auth.dart';
import 'package:dscvr/screens/consent.dart';
import 'package:dscvr/screens/growth/growth.dart';
import 'package:dscvr/state/services.dart';
import 'package:dscvr/ui/ui.dart';
import 'package:dscvr/widgets/icons.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'auth_widgets.dart';
class SignupPage extends StatefulWidget {
  const SignupPage({super.key});

  @override
  State<SignupPage> createState() => _SignupPageState();
}

class _SignupPageState extends State<SignupPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  final DSCVRAuth _auth = DSCVRAuth();
  bool _obscure = true;
  bool _loading = false;
  bool _terms = false;
  bool _updates = false;
  bool _tried = false;

  /// Phones open on a choice (Google or email); this is true once email is picked.
  bool _emailMode = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  /// Runs after the account exists, even if the page has already moved on:
  /// records the consent choices, then sends the branded verification email.
  static Future<void> _afterSignup(DscvrApi api, bool updates) async {
    try {
      await api.post('/me/consent', {'terms': true, 'updates': updates});
    } catch (_) {
      // The terms prompt asks again on first open if this didn't reach the server.
    }
    try {
      await Growth.sendVerification(api);
    } catch (_) {
      // The banner in the app offers "Resend".
    }
  }

  Future<void> _submit() async {
    setState(() => _tried = true);
    if (!(_formKey.currentState?.validate() ?? false) || !_terms) return;
    final api = context.services.api;
    final updates = _updates;
    setState(() => _loading = true);
    try {
      await _auth.registerWithEmail(
        email: _emailCtrl.text.trim(),
        password: _passCtrl.text.trim(),
        displayName: _nameCtrl.text.trim(),
      );
      unawaited(_afterSignup(api, updates));
      if (!mounted) return;
      Toasts.success(context, 'Account created successfully');
      // The router redirects to onboarding once the session updates.
    } on DSCVRAuthException catch (e) {
      if (!mounted) return;
      Toasts.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      Toasts.error(context, 'Something went wrong');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _googleSignIn() async {
    setState(() => _loading = true);
    try {
      await _auth.signInWithGoogle();
    } on DSCVRAuthException catch (e) {
      if (!mounted) return;
      Toasts.error(context, e.message);
    } catch (_) {
      if (!mounted) return;
      Toasts.error(context, 'Google sign-in failed');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = authIsWide(context);
    final choosing = !wide && !_emailMode;

    final fields = Form(
      key: _formKey,
      child: AutofillGroup(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (wide) ...[
            GoogleButton(loading: _loading, onTap: _googleSignIn),
            const SizedBox(height: 20),
            const OrDivider(),
            const SizedBox(height: 20),
          ],
          AuthField(
            controller: _nameCtrl,
            label: 'Full name',
            hint: 'e.g. Ada Okafor',
            keyboardType: TextInputType.name,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.name],
            validator: (v) => (v == null || v.trim().isEmpty) ? 'Name is required' : null,
          ),
          const SizedBox(height: 16),
          AuthField(
            controller: _emailCtrl,
            label: 'Email',
            hint: 'you@university.edu',
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.email],
            validator: (v) {
              if (v == null || v.isEmpty) return 'Email is required';
              if (!v.contains('@')) return 'Enter a valid email';
              return null;
            },
          ),
          const SizedBox(height: 16),
          AuthField(
            controller: _passCtrl,
            label: 'Password',
            hint: 'Create a password',
            helper: 'At least 8 characters.',
            obscureText: _obscure,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.newPassword],
            onFieldSubmitted: (_) => _submit(),
            suffixLabel: _obscure ? 'Show' : 'Hide',
            onSuffixTap: () => setState(() => _obscure = !_obscure),
            validator: (v) => (v?.length ?? 0) < 8 ? 'Use at least 8 characters' : null,
          ),
          const SizedBox(height: 18),
          ConsentChecks(
            terms: _terms,
            updates: _updates,
            onTerms: (v) => setState(() => _terms = v),
            onUpdates: (v) => setState(() => _updates = v),
            showError: _tried,
          ),
          const SizedBox(height: 18),
          AuthButton(label: 'Create account', loading: _loading, onTap: _submit),
          if (wide) ...[
            const SizedBox(height: 14),
            Text(
              "Continuing with Google means you agree to DSCVR's Terms and Privacy Policy.",
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ]),
      ),
    );

    final choices = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      GoogleButton(loading: _loading, onTap: _googleSignIn, prominent: true),
      const SizedBox(height: 10),
      AppButton.secondary(
        onPressed: _loading ? null : () => setState(() => _emailMode = true),
        size: BtnSize.lg,
        expand: true,
        icon: const Icon(Ic.email, size: 18),
        child: const Text('Continue with email'),
      ),
      const SizedBox(height: 16),
      Text(
        "By continuing you agree to DSCVR's Terms and Privacy Policy.",
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ]);

    return AuthScaffold(
      step: 0,
      panelTitle: 'Get started with DSCVR',
      panelBody: 'Four short steps and your library is ready: papers, PDFs and an assistant that has read them.',
      hero: choosing,
      onBack: !wide && _emailMode ? () => setState(() => _emailMode = false) : null,
      title: choosing ? 'Every paper you need, read with you' : 'Create your account',
      subtitle: choosing
          ? 'Search papers, save PDFs and ask Pinda about them. Free to start.'
          : 'Your library stays private unless you share it.',
      form: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: KeyedSubtree(key: ValueKey(choosing), child: choosing ? choices : fields),
      ),
      footer: AuthSwitchLink(
        prompt: 'Already have an account?',
        action: 'Log in',
        onTap: () => context.go('/login'),
      ),
    );
  }
}
