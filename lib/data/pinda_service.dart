import 'dart:async';

import 'package:dscvr/data/api.dart';
import 'package:dscvr/models/pinda.dart';

/// Streams Pinda replies from the DSCVR server's `/pinda` endpoint.
///
/// The server holds the Claude API key, loads the requested library context
/// itself (so the client can only reference its own data) and streams the
/// answer back as Server-Sent Events.
abstract class PindaService {
  Stream<String> reply({
    required List<ChatMessage> history,
    required PindaContext context,
    required String style,
    bool voice = false,
  });
}

class PindaException implements Exception {
  const PindaException(this.message);
  final String message;
  @override
  String toString() => message;
}

class HttpPindaService implements PindaService {
  HttpPindaService(this.api);

  final DscvrApi api;

  @override
  Stream<String> reply({
    required List<ChatMessage> history,
    required PindaContext context,
    required String style,
    bool voice = false,
  }) async* {
    final messages = [
      for (final m in history.where((m) => m.text.trim().isNotEmpty).toList().reversed.take(24).toList().reversed)
        {'role': m.role.name, 'text': m.text},
    ];
    try {
      yield* api.stream('/pinda', {
        'context': {'scope': context.scope.name, 'id': context.id},
        'style': style,
        'voice': voice,
        'messages': messages,
      });
    } on ApiException catch (e) {
      throw PindaException(e.message);
    }
  }
}

/// Offline stand-in used in demo mode. Streams a canned but context-aware
/// answer so the chat UI can be reviewed without a backend.
class DemoPindaService implements PindaService {
  @override
  Stream<String> reply({
    required List<ChatMessage> history,
    required PindaContext context,
    required String style,
    bool voice = false,
  }) async* {
    final question = history.isEmpty ? '' : history.last.text;
    final q = question.toLowerCase();
    final String text;
    if (q.contains('sleep') || q.contains('memory') || q.contains('remember')) {
      text = '''
Short answer: in your library, deep sleep looks better for memory than REM sleep.

**Sleep and Memory** (Fowler, Sullivan & Ekstrand, 1973) ran two experiments. People remembered less after a stretch of sleep heavy in REM, and more after a stretch heavy in stage 4 (deep) sleep.

The authors' takeaway: for humans, REM sleep does not seem to help memory consolidation, and deep sleep may help it.

Worth knowing: this is one study from 1973. Newer work on sleep and memory is worth adding before you lean on it.

**Read next:** search Discover for "slow-wave sleep memory consolidation" to see what's changed since.''';
    } else {
      final scope = switch (context.scope) {
        PindaScope.material => '**${context.label}**',
        PindaScope.topic => 'the topic **${context.label}**',
        PindaScope.category => 'everything in **${context.label}**',
        PindaScope.general => 'your whole library',
      };
      text = '''
This is the demo, so I can only answer a few sample questions here. Try asking how sleep affects memory.

In your own library I read $scope before answering, and I name the material behind every point so you can check it.

Create your free library to ask me anything about your own papers, textbooks and notes.''';
    }
    for (final word in text.split(' ')) {
      await Future<void>.delayed(const Duration(milliseconds: 18));
      yield '$word ';
    }
  }
}
