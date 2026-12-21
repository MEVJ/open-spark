import '../api/thinking.dart';
import 'models.dart';
import 'question.dart';

/// Research is a row of steps that the model plans itself: a plan, a search
/// for each of its questions, and a report. All of it is read back from the
/// chat, so that it can go on after a break or a restart.
const _plan = 'Research: Plan';
const _report = 'Research: Report';

/// More would take very long on a home server.
const maxResearchQuestions = 6;

bool isResearch(String? step) => step?.startsWith('Research') ?? false;

bool isResearchReport(String? step) => step == _report;

/// Planning and writing need no tools.
bool needsNoTools(String? step) => step == _plan || step == _report;

/// The first step for the last message of a chat.
Message startResearch(DateTime now) => Message(
  isUser: true,
  step: _plan,
  text:
      'Today is ${now.toIso8601String().substring(0, 10)}. Plan the research '
      'for my request above. If the request leaves something open that would '
      'change what to look for, ask me first. Otherwise answer only with a '
      'numbered list of three to $maxResearchQuestions questions of '
      'at most twelve words each, that can be looked up separately and together give the '
      'full answer. Order them so that later ones can build on earlier ones.',
);

/// The step that follows in the last research of a chat, or null when it is
/// complete.
Message? nextResearchStep(List<Message> messages) {
  final start = messages.lastIndexWhere((m) => m.step == _plan);
  if (start < 0) return null;
  final run = messages.sublist(start);
  final done = run.where((m) => m.step != null).length - 1;
  if (run.any((m) => m.step == _report)) return null;
  final questions = researchQuestions(run);
  if (done < questions.length) {
    final question = questions[done];
    return Message(
      isUser: true,
      step: 'Research ${done + 1} of ${questions.length}: $question',
      text:
          'Find out: $question\n\n'
          'Search with your tools and open the best pages, not only the '
          'search results. Prefer original and recent sources, and check '
          'important facts in a second one. Then write down what you found in '
          'at most 250 words: short points with exact numbers, names and '
          'dates, each followed by the address of its page. Say what is '
          'uncertain, contradictory or could not be found. Never fill gaps '
          'from memory.',
    );
  }
  return Message(
    isUser: true,
    step: _report,
    text:
        'Write the report that answers my request, only from the findings '
        'above. Start with the answer itself in two or three sentences. Then '
        'explain it in sections with headings, with a table or chart where it '
        'helps. Name the site behind each important fact in the sentence, '
        'without its address. Say where sources disagree, and end with what '
        'could not be found out.',
  );
}

/// The questions of a plan, from the last answer before the first search.
List<String> researchQuestions(List<Message> run) {
  final end = run.indexWhere((m) => m.step != null, 1);
  final plan = run
      .take(end < 0 ? run.length : end)
      .where((m) => !m.isUser && questionOf(m) == null)
      .lastOrNull;
  if (plan == null) return const [];
  final lines = splitThinking(plan.text).answer.split('\n');
  final item = RegExp(r'^\s*(?:\d+[.)]|[-*•])\s+(.+)$');
  final found = [
    for (final line in lines)
      if (item.firstMatch(line)?[1] case final text?)
        text.replaceAll(RegExp(r'\*\*|__|`'), '').trim(),
  ];
  return found.take(maxResearchQuestions).toList();
}

/// The step of a research that the reply at [index] belongs to, also when the
/// model asked something in between. Null for every other reply.
String? researchStepOf(List<Message> messages, int index) {
  var i = index - 1;
  while (i > 1 &&
      messages[i].isUser &&
      messages[i].step == null &&
      questionOf(messages[i - 1]) != null) {
    i -= 2;
  }
  final step = i < 0 ? null : messages[i].step;
  return isResearch(step) ? step : null;
}

/// The messages behind a report, or null if [reply] isn't one.
List<Message>? researchBehind(List<Message> messages, Message reply) {
  final end = messages.indexOf(reply);
  if (end < 1 || !isResearchReport(researchStepOf(messages, end))) return null;
  final start = messages.lastIndexWhere((m) => m.step == _plan, end);
  return start < 0 ? null : messages.sublist(start, end);
}
