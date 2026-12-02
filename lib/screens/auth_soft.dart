// auth_soft.dart
// The soft, staged sign-in look: a centred column on a clean page, rounded fields,
// pill buttons, and steps that slide into each other. The brand panel sits on the
// right on wide screens, like most modern web apps.

import 'package:dscvr/screens/auth_widgets.dart';
import 'package:dscvr/screens/consent.dart' show privacyUrl, termsUrl;
import 'package:dscvr/theme/app_theme.dart';
import 'package:dscvr/theme/tokens.dart';
import 'package:dscvr/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

const _kEase = Curves.easeOutCubic;

/// Fades and rises into place once, when first built.
class SoftEntrance extends StatelessWidget {
  const SoftEntrance({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 520),
      curve: _kEase,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * 14), child: child),
      ),
      child: child,
    );
  }
}

/// Fades the next step in with a small slide, and the old one out.
class SoftStepSwitcher extends StatelessWidget {
  const SoftStepSwitcher({super.key, required this.stepKey, required this.forward, required this.child});
  final Object stepKey;
  final bool forward;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 340),
      switchInCurve: _kEase,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, if (current != null) current],
      ),
      transitionBuilder: (w, anim) {
        final incoming = w.key == ValueKey(stepKey);
        final dx = forward ? 0.06 : -0.06;
        return FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween<Offset>(begin: Offset(incoming ? dx : 0, 0), end: Offset.zero).animate(anim),
            child: w,
          ),
        );
      },
      child: KeyedSubtree(key: ValueKey(stepKey), child: child),
    );
  }
}

class _Press extends StatefulWidget {
  const _Press({required this.onTap, required this.child});
  final VoidCallback? onTap;
  final Widget child;

  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> {
  bool _down = false;
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? .975 : 1,
          duration: const Duration(milliseconds: 120),
          curve: _kEase,
          child: AnimatedOpacity(
            opacity: !enabled ? .6 : (_hover ? .92 : 1),
            duration: const Duration(milliseconds: 140),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner({super.key, required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: color));
}

/// The main action: a full-width ink pill.
class SoftButton extends StatelessWidget {
  const SoftButton({super.key, required this.label, required this.onTap, this.loading = false});
  final String label;
  final VoidCallback? onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return _Press(
      onTap: loading ? null : onTap,
      child: Container(
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: c.ink, borderRadius: BorderRadius.circular(999)),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 160),
          child: loading
              ? _Spinner(key: const ValueKey('l'), color: c.inverseInk)
              : Text(label,
                  key: const ValueKey('t'), style: AppTheme.sans(fontSize: 14.5, fontWeight: FontWeight.w600, color: c.inverseInk)),
        ),
      ),
    );
  }
}

/// A quiet outlined pill, for "Continue with Google".
class SoftOutlineButton extends StatelessWidget {
  const SoftOutlineButton({super.key, required this.label, required this.onTap, this.leading, this.loading = false});
  final String label;
  final VoidCallback? onTap;
  final Widget? leading;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return _Press(
      onTap: loading ? null : onTap,
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: c.line),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (loading)
            _Spinner(color: c.ink)
          else ...[
            if (leading != null) ...[leading!, const SizedBox(width: 10)],
            Text(label, style: AppTheme.sans(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
          ],
        ]),
      ),
    );
  }
}

/// A rounded field with a soft focus ring and its own error line.
class SoftField extends StatefulWidget {
  const SoftField({
    super.key,
    required this.controller,
    required this.hint,
    this.obscure = false,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.onSubmitted,
    this.onChanged,
    this.error,
    this.autofocus = false,
    this.trailing,
  });

  final TextEditingController controller;
  final String hint;
  final bool obscure;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final List<String>? autofillHints;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final String? error;
  final bool autofocus;
  final Widget? trailing;

  @override
  State<SoftField> createState() => _SoftFieldState();
}

class _SoftFieldState extends State<SoftField> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final focused = _focus.hasFocus;
    final hasError = widget.error != null;
    final border = hasError ? c.danger : (focused ? c.ink : c.line);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: _kEase,
        height: 48,
        padding: const EdgeInsets.only(left: 16, right: 6),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border, width: focused || hasError ? 1.4 : 1),
          boxShadow: [
            if (focused) BoxShadow(color: (hasError ? c.danger : c.ink).withValues(alpha: .08), blurRadius: 0, spreadRadius: 4),
          ],
        ),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              autofocus: widget.autofocus,
              obscureText: widget.obscure,
              keyboardType: widget.keyboardType,
              textInputAction: widget.textInputAction,
              autofillHints: widget.autofillHints,
              onSubmitted: widget.onSubmitted,
              onChanged: widget.onChanged,
              cursorColor: c.ink,
              style: AppTheme.sans(fontSize: 14.5, color: c.ink),
              decoration: InputDecoration(
                isCollapsed: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 15),
                hintText: widget.hint,
                hintStyle: AppTheme.sans(fontSize: 14.5, color: c.inkFaint.withValues(alpha: .8)),
              ),
            ),
          ),
          if (widget.trailing != null) widget.trailing!,
        ]),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 180),
        curve: _kEase,
        alignment: Alignment.topLeft,
        child: hasError
            ? Padding(
                padding: const EdgeInsets.only(top: 7, left: 4),
                child: Text(widget.error!, style: AppTheme.sans(fontSize: 12.5, color: c.danger)),
              )
            : const SizedBox(width: double.infinity),
      ),
    ]);
  }
}

/// The eye that shows or hides a password.
class SoftEye extends StatelessWidget {
  const SoftEye({super.key, required this.shown, required this.onTap});
  final bool shown;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: shown ? 'Hide password' : 'Show password',
      child: _Press(
        onTap: onTap,
        child: SizedBox(
          width: 38,
          height: 38,
          child: Icon(shown ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 19, color: c.inkMuted),
        ),
      ),
    );
  }
}

/// The small round back button shown on later steps.
class SoftBack extends StatelessWidget {
  const SoftBack({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: 'Back',
      child: _Press(
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.line), color: c.surface),
          child: Icon(Icons.arrow_back_rounded, size: 18, color: c.ink),
        ),
      ),
    );
  }
}

/// Who is signing in: a soft chip with the email, tap to change.
class SoftIdentity extends StatelessWidget {
  const SoftIdentity({super.key, required this.email, required this.onTap});
  final String email;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final letter = email.isEmpty ? '?' : email[0].toUpperCase();
    return _Press(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
        decoration: BoxDecoration(color: c.surfaceMuted, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: c.ink),
            child: Text(letter, style: AppTheme.sans(fontSize: 12, fontWeight: FontWeight.w700, color: c.inverseInk)),
          ),
          const SizedBox(width: 8),
          Flexible(child: Text(email, overflow: TextOverflow.ellipsis, style: AppTheme.sans(fontSize: 13, color: c.ink))),
          const SizedBox(width: 6),
          Icon(Icons.expand_more_rounded, size: 16, color: c.inkMuted),
        ]),
      ),
    );
  }
}

class SoftDivider extends StatelessWidget {
  const SoftDivider({super.key, this.label = 'or'});
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(children: [
      Expanded(child: Container(height: 1, color: c.line)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Text(label, style: AppTheme.sans(fontSize: 12.5, color: c.inkFaint)),
      ),
      Expanded(child: Container(height: 1, color: c.line)),
    ]);
  }
}

class SoftTextLink extends StatelessWidget {
  const SoftTextLink({super.key, required this.label, required this.onTap, this.strong = false});
  final String label;
  final VoidCallback onTap;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Text(label,
              style: AppTheme.sans(
                fontSize: 13,
                fontWeight: strong ? FontWeight.w600 : FontWeight.w500,
                color: strong ? c.ink : c.inkMuted,
              ).copyWith(decoration: strong ? TextDecoration.underline : null, decorationColor: c.ink)),
        ),
      ),
    );
  }
}

/// Sign-in frame: a clean centred column, brand panel on the right on wide screens.
class SoftAuthScaffold extends StatelessWidget {
  const SoftAuthScaffold({
    super.key,
    required this.child,
    required this.panelTitle,
    required this.panelBody,
    this.step,
  });

  final Widget child;
  final String panelTitle;
  final String panelBody;
  final int? step;

  static void _open(String url) => launchUrl(Uri.parse(url), webOnlyWindowName: '_blank');

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final wide = authIsWide(context);
    final footer = Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
      SoftTextLink(label: 'Help', onTap: () => _open('https://www.askpinda.com/help')),
      Text('·', style: AppTheme.sans(fontSize: 13, color: c.inkFaint)),
      SoftTextLink(label: 'Terms', onTap: () => _open(termsUrl)),
      Text('·', style: AppTheme.sans(fontSize: 13, color: c.inkFaint)),
      SoftTextLink(label: 'Privacy', onTap: () => _open(privacyUrl)),
    ]);

    final column = LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: wide ? 40 : 24, vertical: 28),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight - 56),
          child: IntrinsicHeight(
            child: Column(children: [
              const SoftEntrance(child: DscvrMark(size: 34)),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: child,
                  ),
                ),
              ),
              footer,
            ]),
          ),
        ),
      ),
    );

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(flex: 9, child: column),
                Expanded(flex: 10, child: AuthPanel(title: panelTitle, body: panelBody, step: step)),
              ])
            : column,
      ),
    );
  }
}
