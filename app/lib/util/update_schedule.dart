/// Quando o app procura sozinho uma versão nova dele.
enum UpdateMode {
  open('ao-abrir', 'Ao abrir o app'),
  always('sempre', 'Ao abrir e durante o uso'),
  manual('nunca', 'Só quando eu pedir');

  const UpdateMode(this.id, this.label);

  /// Como fica guardado.
  final String id;
  final String label;

  static UpdateMode parse(String text) =>
      values.firstWhere((m) => m.id == text.trim(), orElse: () => UpdateMode.open);
}

enum UpdateMoment { start, resume, running }

/// Voltar ao app logo depois de sair não é "abrir" de novo.
const _resumeGap = Duration(minutes: 1);
const _runningGap = Duration(hours: 6);
const _laterGap = Duration(hours: 12);

/// Está na hora de procurar? [sinceLast] é o tempo desde a última procura que
/// deu certo; `null` se nenhuma deu desde que o app começou.
bool shouldCheckUpdate(UpdateMode mode, UpdateMoment moment, Duration? sinceLast) {
  if (mode == UpdateMode.manual) return false;
  return switch (moment) {
    UpdateMoment.start => true,
    UpdateMoment.resume => sinceLast == null || sinceLast >= _resumeGap,
    UpdateMoment.running => mode == UpdateMode.always && (sinceLast == null || sinceLast >= _runningGap),
  };
}

/// "Depois" vale até o app ser aberto do zero, ou por 12 horas se ele ficar
/// na memória. Uma versão ainda mais nova aparece na hora.
bool shouldOffer(String version, {String? refused, Duration? sinceRefused}) =>
    version != refused || sinceRefused == null || sinceRefused >= _laterGap;
