// auth_widgets.dart
// Shared pieces for sign-up, log-in and onboarding.
//
// Layout: on wide screens a flat indigo panel on the left (Pinda, the brand and the
// set-up steps) and the form on the right; on phones a single column with the brand
// at the top-left, an optional Pinda hero and the form.

import 'package:dscvr/theme/app_theme.dart';
import 'package:dscvr/theme/tokens.dart';
import 'package:dscvr/widgets/common.dart';
import 'package:dscvr/widgets/icons.dart';
import 'package:dscvr/ui/ui.dart';
import 'package:flutter/material.dart';

/// The width at which auth and onboarding switch to the two-panel layout.
const kAuthWideBreakpoint = 980.0;

bool authIsWide(BuildContext context) => MediaQuery.sizeOf(context).width >= kAuthWideBreakpoint;

/// The four steps from a new account to an open library. Shown in the side panel
/// on sign-up and onboarding so people can see how short it is.
const kSetupSteps = ['Create your account', 'Pick your DSCVR', 'Tell us about you', 'Choose your subjects'];

// ══════════════════════════════════════════════════════════════════════════════
// BRAND
// ══════════════════════════════════════════════════════════════════════════════

class DscvrLogo extends StatelessWidget {
  const DscvrLogo({super.key, this.color});
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      const DscvrMark(size: 26),
      const SizedBox(width: 9),
      Text(
        'DSCVR',
        style: AppTheme.sans(fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 2.2, color: color ?? context.colors.ink),
      ),
    ]);
  }
}

/// Tint behind Pinda on the phone welcome screen.
Color _heroTint(DscvrColors c) => c.isDark ? const Color(0xFF22254F) : const Color(0xFFE4E6FF);

// ══════════════════════════════════════════════════════════════════════════════
// SIDE PANEL (wide screens)
// ══════════════════════════════════════════════════════════════════════════════

/// The indigo panel on the left of wide auth and onboarding screens.
/// [step] highlights one of [kSetupSteps]; null hides the list (log-in).
class AuthPanel extends StatelessWidget {
  const AuthPanel({super.key, required this.title, required this.body, this.step});

  final String title;
  final String body;
  final int? step;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    const white = Colors.white;
    final tall = MediaQuery.sizeOf(context).height >= 780;
    final top = c.isDark ? const Color(0xFF15163A) : const Color(0xFF23266F);
    final bottom = c.isDark ? const Color(0xFF2A2D7A) : const Color(0xFF4146C9);
    return Container(
      margin: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.xl),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [top, bottom]),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        // Soft glows, so the panel has depth instead of one flat colour.
        Positioned(
          top: -140,
          right: -100,
          child: IgnorePointer(child: _Glow(size: 420, color: const Color(0xFF8E94FF).withValues(alpha: .38))),
        ),
        Positioned(
          bottom: -180,
          left: -120,
          child: IgnorePointer(child: _Glow(size: 460, color: const Color(0xFF6C5CE7).withValues(alpha: .35))),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(44, 38, 44, 38),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const DscvrLogo(color: white),
            const Spacer(),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: context.text.displayMedium?.copyWith(color: white, height: 1.08)),
                const SizedBox(height: 12),
                Text(body, style: AppTheme.sans(fontSize: 15.5, color: white.withValues(alpha: .74), height: 1.55)),
                if (step != null) ...[
                  const SizedBox(height: 26),
                  for (final (i, label) in kSetupSteps.indexed)
                    Padding(padding: const EdgeInsets.only(bottom: 9), child: _StepPill(index: i, label: label, current: step!)),
                ],
                if (step == null && tall) ...[const SizedBox(height: 30), const _PreviewCard()],
              ]),
            ),
            const Spacer(flex: 2),
            Row(children: [
              const Icon(Ic.check, size: 14, color: Color(0xFFB7BBFF)),
              const SizedBox(width: 8),
              Flexible(
                child: Text('Free to start  ·  No card needed  ·  Your library stays private',
                    style: AppTheme.sans(fontSize: 12.5, color: white.withValues(alpha: .62))),
              ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)])),
      );
}

/// A small, honest mock of the product: an open textbook result and Pinda's reply.
class _PreviewCard extends StatelessWidget {
  const _PreviewCard();

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF1D1F2B);
    const muted = Color(0xFF5C5F72);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: ShapeDecoration(
        color: Colors.white,
        shadows: const [BoxShadow(color: Color(0x40000000), blurRadius: 36, offset: Offset(0, 18))],
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(18)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: const Color(0xFFE4E6FF), borderRadius: BorderRadius.circular(6)),
            child: Text('Open textbook', style: AppTheme.sans(fontSize: 11, fontWeight: FontWeight.w600, color: const Color(0xFF3B3FB5))),
          ),
          const SizedBox(width: 8),
          Text('Free PDF', style: AppTheme.sans(fontSize: 11.5, color: muted)),
        ]),
        const SizedBox(height: 10),
        Text('Database Management Systems', style: AppTheme.sans(fontSize: 15, fontWeight: FontWeight.w700, color: ink)),
        const SizedBox(height: 2),
        Text('Chapters on SQL, normalization and transactions', style: AppTheme.sans(fontSize: 12.5, color: muted)),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFF3F4F6), borderRadius: BorderRadius.circular(12)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const DscvrMark(size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Normalization removes repeated data so each fact lives in one place. Want a 5-question quiz on it?',
                style: AppTheme.sans(fontSize: 12.5, color: ink, height: 1.45),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _StepPill extends StatelessWidget {
  const _StepPill({required this.index, required this.label, required this.current});
  final int index;
  final String label;
  final int current;

  @override
  Widget build(BuildContext context) {
    final active = index == current;
    final done = index < current;
    const ink = Color(0xFF1D1F2B);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: ShapeDecoration(
        color: active ? Colors.white : Colors.white.withValues(alpha: .08),
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Row(children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? ink : (done ? Colors.white : Colors.white.withValues(alpha: .14)),
          ),
          child: done
              ? const Icon(Ic.check, size: 13, color: ink)
              : Text('${index + 1}',
                  style: AppTheme.sans(
                      fontSize: 12, fontWeight: FontWeight.w700, color: active ? Colors.white : Colors.white.withValues(alpha: .8))),
        ),
        const SizedBox(width: 12),
        Text(label,
            style: AppTheme.sans(
                fontSize: 14,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? ink : Colors.white.withValues(alpha: done ? .9 : .7))),
      ]),
    );
  }
}

/// Pinda on a soft indigo card, the first thing people see on a phone.
class AuthHero extends StatelessWidget {
  const AuthHero({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      height: 210,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: _heroTint(c),
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(Radii.xl)),
      ),
      child: const PindaFigure(width: 200),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// LAYOUT
// ══════════════════════════════════════════════════════════════════════════════

/// Sign-up and log-in frame.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.form,
    required this.footer,
    required this.panelTitle,
    required this.panelBody,
    this.step,
    this.hero = false,
    this.onBack,
  });

  final String title;
  final String subtitle;
  final Widget form;
  final Widget footer;
  final String panelTitle;
  final String panelBody;

  /// Which of [kSetupSteps] to highlight in the side panel; null for log-in.
  final int? step;

  /// Show Pinda above the title (phones only).
  final bool hero;

  /// Shows a back arrow in place of the logo (phones only).
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final wide = authIsWide(context);
    final column = LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: wide ? 40 : 22, vertical: wide ? 40 : 14),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight - (wide ? 80 : 28)),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                if (!wide) ...[
                  SizedBox(
                    height: 44,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: onBack != null
                          ? AppIconButton(tooltip: 'Back', onPressed: onBack, icon: const Icon(Ic.back, size: 20))
                          : const DscvrLogo(),
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (hero) ...[const AuthHero(), const SizedBox(height: 28)],
                ],
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: Column(
                    key: ValueKey(title),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: context.text.displaySmall),
                      const SizedBox(height: 8),
                      Text(subtitle, style: AppTheme.sans(fontSize: 14.5, color: c.inkMuted, height: 1.5)),
                    ],
                  ),
                ),
                const SizedBox(height: 26),
                form,
                const SizedBox(height: 26),
                footer,
              ]),
            ),
          ),
        ),
      ),
    );

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(flex: 11, child: AuthPanel(title: panelTitle, body: panelBody, step: step)),
                Expanded(flex: 9, child: column),
              ])
            : column,
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// FIELD
// ══════════════════════════════════════════════════════════════════════════════

/// Text field with its label above it, and an optional hint line below.
class AuthField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final String? label;
  final String? helper;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final List<String>? autofillHints;
  final String? suffixLabel;
  final VoidCallback? onSuffixTap;
  final ValueChanged<String>? onFieldSubmitted;
  final String? Function(String?)? validator;
  final Widget? trailingLabel;

  const AuthField({
    super.key,
    required this.controller,
    required this.hint,
    this.label,
    this.helper,
    this.obscureText = false,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.suffixLabel,
    this.onSuffixTap,
    this.onFieldSubmitted,
    this.validator,
    this.trailingLabel,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final field = TextFormField(
      controller: controller,
      obscureText: obscureText,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      autofillHints: autofillHints,
      onFieldSubmitted: onFieldSubmitted,
      validator: validator,
      style: AppTheme.sans(fontSize: 15, color: c.ink),
      decoration: InputDecoration(
        hintText: hint,
        helperText: helper,
        helperStyle: AppTheme.sans(fontSize: 12, color: c.inkFaint),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        suffixIcon: suffixLabel == null
            ? null
            : AppButton.ghost(
                onPressed: onSuffixTap,
                child: Text(suffixLabel!, style: AppTheme.sans(fontSize: 12.5, color: c.inkMuted)),
              ),
        errorStyle: AppTheme.sans(fontSize: 12, color: c.danger),
      ),
    );
    if (label == null) return field;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Text(label!, style: AppTheme.sans(fontSize: 13, fontWeight: FontWeight.w600, color: c.ink)),
        const Spacer(),
        if (trailingLabel != null) trailingLabel!,
      ]),
      const SizedBox(height: 7),
      field,
    ]);
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// BUTTONS
// ══════════════════════════════════════════════════════════════════════════════

class AuthButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback onTap;

  const AuthButton({super.key, required this.label, required this.loading, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return AppButton.primary(onPressed: onTap, loading: loading, size: BtnSize.lg, expand: true, child: Text(label));
  }
}

/// "Continue with Google". [prominent] makes it the dark primary button, for the
/// phone welcome screen where it is the main choice.
class GoogleButton extends StatelessWidget {
  final bool loading;
  final VoidCallback onTap;
  final bool prominent;

  const GoogleButton({super.key, required this.loading, required this.onTap, this.prominent = false});

  @override
  Widget build(BuildContext context) {
    final logo = prominent
        ? Container(
            width: 22,
            height: 22,
            padding: const EdgeInsets.all(3),
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            child: const CustomPaint(painter: _GoogleLogoPainter()),
          )
        : const SizedBox(width: 18, height: 18, child: CustomPaint(painter: _GoogleLogoPainter()));
    return prominent
        ? AppButton.primary(
            onPressed: loading ? null : onTap, size: BtnSize.lg, expand: true, icon: logo, child: const Text('Continue with Google'))
        : AppButton.secondary(
            onPressed: loading ? null : onTap, size: BtnSize.lg, expand: true, icon: logo, child: const Text('Continue with Google'));
  }
}

/// The Google "G" at a given size.
class GoogleLogo extends StatelessWidget {
  const GoogleLogo({super.key, this.size = 18});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: const CustomPaint(painter: _GoogleLogoPainter()));
}

/// The four-colour Google "G", drawn so no image asset is needed.
class _GoogleLogoPainter extends CustomPainter {
  const _GoogleLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = s * 0.2;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, s - stroke, s - stroke);
    Paint p(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    const deg = 3.14159265 / 180;
    canvas.drawArc(rect, -40 * deg, -100 * deg, false, p(const Color(0xFFEA4335)));
    canvas.drawArc(rect, -140 * deg, -90 * deg, false, p(const Color(0xFFFBBC05)));
    canvas.drawArc(rect, -230 * deg, -95 * deg, false, p(const Color(0xFF34A853)));
    canvas.drawArc(rect, -325 * deg, -35 * deg, false, p(const Color(0xFF4285F4)));
    canvas.drawRect(
      Rect.fromLTWH(s * 0.5, s * 0.5 - stroke / 2, s * 0.5, stroke),
      Paint()..color = const Color(0xFF4285F4),
    );
  }

  @override
  bool shouldRepaint(_) => false;
}

class OrDivider extends StatelessWidget {
  const OrDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(children: [
      Expanded(child: Divider(color: c.line)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text('or', style: AppTheme.sans(fontSize: 12.5, color: c.inkFaint)),
      ),
      Expanded(child: Divider(color: c.line)),
    ]);
  }
}

class AuthSwitchLink extends StatelessWidget {
  const AuthSwitchLink({super.key, required this.prompt, required this.action, required this.onTap});
  final String prompt;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(prompt, style: AppTheme.sans(fontSize: 13.5, color: c.inkMuted)),
      AppButton.ghost(
          onPressed: onTap, child: Text(action, style: AppTheme.sans(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.ink))),
    ]);
  }
}
