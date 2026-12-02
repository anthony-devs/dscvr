import 'package:dscvr/config/env.dart';
import 'package:dscvr/data/firestore_library_repository.dart';
import 'package:dscvr/models/edition.dart';
import 'package:dscvr/models/profession.dart';
import 'package:dscvr/screens/auth_widgets.dart';
import 'package:dscvr/state/services.dart';
import 'package:dscvr/theme/app_theme.dart';
import 'package:dscvr/theme/tokens.dart';
import 'package:dscvr/widgets/common.dart';
import 'package:dscvr/widgets/edition_card.dart';
import 'package:dscvr/widgets/icons.dart';
import 'package:dscvr/ui/ui.dart';
import 'package:dscvr/widgets/subject_picker.dart';
import 'package:flutter/material.dart';

/// Five short steps: which DSCVR, who you are, your field, your subjects, how it works.
/// Selected interests become starter categories in the library.
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  static const _rolesFor = {
    Edition.students: ['High school', 'Undergraduate', 'Masters', 'PhD', 'Self-taught'],
    Edition.researchers: ['PhD student', 'Postdoc', 'Faculty', 'Industry researcher', 'Independent'],
    Edition.enterprise: ['Research', 'Product', 'Engineering', 'Strategy', 'Leadership'],
  };
  static const _steps = 5;

  int _step = 0;
  late final _name = TextEditingController(text: context.services.session.user.displayName == 'DSCVR User'
      ? ''
      : context.services.session.user.displayName);
  Edition _edition = Edition.researchers;
  String _role = '';
  final List<String> _interests = [];
  Profession? _profession;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    setState(() => _saving = true);
    final session = context.services.session;
    try {
      if (!Env.demo) {
        final repo = FirestoreLibraryRepository(uid: session.user.id);
        for (final (i, name) in _interests.take(8).indexed) {
          await repo.createCategory(name: name, colorIndex: i);
        }
      }
      await session.completeOnboarding(
        displayName: _name.text.trim().isEmpty ? session.user.displayName : _name.text.trim(),
        role: _role.isEmpty ? _edition.short : _role,
        interests: _interests,
        edition: _edition,
        profession: _profession,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        toast(context, 'Could not finish setup: $e');
      }
    }
  }

  /// Which of the side panel's set-up steps this screen belongs to
  /// (step 0, creating the account, is already done).
  int get _panelStep => const [1, 2, 2, 3, 3][_step];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final wide = authIsWide(context);
    final canNext = switch (_step) {
      1 => _name.text.trim().isNotEmpty,
      2 => _profession != null,
      3 => _interests.isNotEmpty,
      _ => true,
    };
    final last = _step == _steps - 1;
    final cta = AppButton.primary(
      size: BtnSize.lg,
      expand: !wide,
      loading: _saving,
      onPressed: !canNext || _saving ? null : () => last ? _finish() : setState(() => _step++),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(!last
            ? 'Continue'
            : _edition == Edition.enterprise
                ? 'Set up my team'
                : 'Open my library'),
        const SizedBox(width: 10),
        const Icon(Ic.arrowRight, size: 17),
      ]),
    );

    final progress = Row(children: [
      for (var i = 0; i < _steps; i++)
        Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            margin: EdgeInsets.only(right: i == _steps - 1 ? 0 : 6),
            height: 4,
            decoration: BoxDecoration(color: i <= _step ? c.ink : c.line, borderRadius: BorderRadius.circular(2)),
          ),
        ),
    ]);

    final topBar = SizedBox(
      height: 44,
      child: Row(children: [
        if (_step > 0)
          AppIconButton(tooltip: 'Back', onPressed: () => setState(() => _step--), icon: const Icon(Ic.back, size: 20))
        else if (!wide)
          const DscvrMark(size: 26),
        if (_step > 0 || !wide) const SizedBox(width: 14),
        Expanded(child: progress),
        const SizedBox(width: 14),
        Text('${_step + 1} of $_steps', style: AppTheme.sans(fontSize: 12.5, color: c.inkFaint)),
      ]),
    );

    final content = AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween(begin: const Offset(0.03, 0), end: Offset.zero).animate(anim),
          child: child,
        ),
      ),
      child: KeyedSubtree(key: ValueKey(_step), child: _body(c)),
    );

    if (wide) {
      return Scaffold(
        backgroundColor: c.background,
        body: SafeArea(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              flex: 11,
              child: AuthPanel(
                step: _panelStep,
                title: 'Set up your library',
                body: 'A few quick questions so Pinda knows your field. You can change any of this later in Settings.',
              ),
            ),
            Expanded(
              flex: 9,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 28, 32, 28),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      topBar,
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: content,
                        ),
                      ),
                      Align(alignment: Alignment.centerRight, child: cta),
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
      );
    }

    // Phones: progress at the top, a full-width button pinned to the bottom.
    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 8, 20, 0), child: topBar),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
              child: content,
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
            decoration: BoxDecoration(color: c.background, border: Border(top: BorderSide(color: c.line))),
            child: cta,
          ),
        ]),
      ),
    );
  }

  Widget _body(DscvrColors c) {
    switch (_step) {
      case 0:
        Widget card(Edition e) => EditionCard(
              edition: e,
              selected: _edition == e,
              onTap: () => setState(() {
                _edition = e;
                _role = '';
              }),
            );
        return LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 860;
          return Column(
            crossAxisAlignment: wide ? CrossAxisAlignment.center : CrossAxisAlignment.stretch,
            children: [
              Text('Pick your DSCVR', style: context.text.displaySmall, textAlign: wide ? TextAlign.center : TextAlign.start),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Text(
                  'A research library with an assistant that has actually read your sources. Choose the one that fits you.',
                  textAlign: wide ? TextAlign.center : TextAlign.start,
                  style: AppTheme.sans(fontSize: 15, color: c.inkMuted, height: 1.55),
                ),
              ),
              const SizedBox(height: 28),
              if (wide)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final e in Edition.values) ...[
                    if (e != Edition.values.first) const SizedBox(width: 16),
                    Expanded(child: card(e)),
                  ],
                ])
              else
                for (final e in Edition.values) Padding(padding: const EdgeInsets.only(bottom: 14), child: card(e)),
              const SizedBox(height: 14),
              Text('You can switch between Students and Researchers any time in Settings.',
                  textAlign: wide ? TextAlign.center : TextAlign.start,
                  style: AppTheme.sans(fontSize: 12.5, color: c.inkFaint)),
            ],
          );
        });
      case 1:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_edition == Edition.enterprise ? 'About you' : 'Nice to meet you', style: context.text.displaySmall),
          const SizedBox(height: 10),
          Text(_edition.tagline, style: AppTheme.sans(fontSize: 15, color: c.inkMuted, height: 1.55)),
          const SizedBox(height: 28),
          AppField(
            controller: _name,
            label: 'What should we call you?',
            hint: 'Your name',
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 22),
          Text(switch (_edition) {
            Edition.students => 'Where are you studying?',
            Edition.researchers => 'Your role',
            Edition.enterprise => 'Your team',
          }, style: context.text.labelMedium),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final r in _rolesFor[_edition]!)
              AppChip(label: r, selected: _role == r, onTap: () => setState(() => _role = r)),
          ]),
        ]);
      case 2:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_edition == Edition.enterprise ? "What is your team's field?" : 'What field are you in?',
              style: context.text.displaySmall),
          const SizedBox(height: 10),
          Text('DSCVR sets up the right sources, subjects and study tools for it. You can change this later in Settings.',
              style: AppTheme.sans(fontSize: 15, color: c.inkMuted, height: 1.55)),
          const SizedBox(height: 22),
          for (final p in Profession.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ChoiceRow(
                title: p.label,
                subtitle: p.blurb,
                selected: _profession == p,
                onTap: () => setState(() {
                  _profession = p;
                  // Replace the previous starter set, keep anything typed by hand.
                  final previous = {for (final q in Profession.values) ...q.starter};
                  _interests.removeWhere(previous.contains);
                  for (final s in p.starter.take(6)) {
                    if (!_interests.contains(s)) _interests.add(s);
                  }
                }),
              ),
            ),
        ]);
      case 3:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_edition == Edition.enterprise ? 'What does your team research?' : 'What do you study?',
              style: context.text.displaySmall),
          const SizedBox(height: 10),
          Text('We picked a few to start. Each one becomes a category in your library and a feed in Discover. Add, remove or type your own.',
              style: AppTheme.sans(fontSize: 15, color: c.inkMuted, height: 1.55)),
          const SizedBox(height: 22),
          if (_interests.isNotEmpty) ...[
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in _interests)
                AppChip(
                  label: s,
                  selected: true,
                  leading: ColorDot(CategoryPalette.of(_interests.indexOf(s))),
                  onTap: () => setState(() => _interests.remove(s)),
                ),
            ]),
            const SizedBox(height: 18),
          ],
          SubjectSearch(
            selected: _interests,
            onToggle: (s) => setState(() {
              final i = _interests.indexWhere((x) => x.toLowerCase() == s.toLowerCase());
              i >= 0 ? _interests.removeAt(i) : _interests.add(s);
            }),
          ),
        ]);
      default:
        final points = switch (_edition) {
          Edition.students => [
              (Ic.library, 'Your library', 'Lecture notes, readings, PDFs and videos, sorted by course and topic.'),
              (Ic.timer, 'Focus sessions', 'Study in timed sessions, alone or with your group, and get a recap at the end.'),
              (Ic.pinda, 'Pinda', 'Explanations, flashcards, practice questions and case briefs built from your own material.'),
            ],
          Edition.researchers => [
              (Ic.discover, 'Discover', 'Search papers, clinical guidelines and case law in every field, then save them with their PDFs in one tap.'),
              (Ic.pinda, 'Pinda', 'Ask about one paper or your whole library and get answers that cite your sources.'),
              (Ic.report, 'Reports', 'Draft literature reviews and summaries from the papers you pick, then edit and export.'),
            ],
          Edition.enterprise => [
              (Ic.team, 'Your organisation', 'Create one for your team or join with an invite code on the next screen.'),
              (Ic.pinda, 'Pinda for teams', 'Decision-ready answers and reports from your team members\' sources.'),
              (Ic.chart, 'Pay for what you use', 'Billed per active seat-day and AI usage. Admins see live usage.'),
            ],
        };
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('How it works', style: context.text.displaySmall),
          const SizedBox(height: 26),
          for (final p in points)
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: c.surfaceMuted, borderRadius: BorderRadius.circular(Radii.md), border: Border.all(color: c.line)),
                  child: Icon(p.$1, size: 19, color: c.ink),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.$2, style: context.text.titleMedium),
                    const SizedBox(height: 4),
                    Text(p.$3, style: AppTheme.sans(fontSize: 14, color: c.inkMuted, height: 1.5)),
                  ]),
                ),
              ]),
            ),
        ]);
    }
  }
}
