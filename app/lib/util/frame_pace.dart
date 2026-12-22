/// Ritmo dos quadros em monitores rápidos: a tela é desenhada a cada `n`
/// atualizações do monitor, sempre em passos iguais (sem tremer), mirando uns
/// 72 por segundo. Até 100 Hz não muda nada.
int framesToSkipEvery(double hertz) => hertz < 110 ? 1 : (hertz / 72).round();

/// Se já passou tempo bastante desde o último quadro. A folga de meio passo
/// absorve a variação entre uma atualização e outra.
bool timeForFrame(Duration sinceLast, double hertz) {
  final every = framesToSkipEvery(hertz);
  return every == 1 || sinceLast.inMicroseconds >= (every - 0.5) * 1000000 / hertz;
}
