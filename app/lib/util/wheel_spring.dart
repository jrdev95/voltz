import 'dart:math' as math;

/// Mola sem balanço (amortecimento crítico) que leva a rolagem até o destino.
/// O destino pode mudar no meio do caminho sem tranco: a velocidade continua.
class WheelSpring {
  WheelSpring(this.position, this.target);

  /// Quanto maior, mais rápida a chegada (18 ≈ 0,3 s para um passo da roda).
  static const double _omega = 18;

  double position;
  double target;
  double velocity = 0; // px/s

  /// Avança `dt` segundos (solução exata: igual em 60 ou 144 Hz).
  void step(double dt) {
    final x = position - target;
    final c = velocity + _omega * x;
    final decay = math.exp(-_omega * dt);
    position = target + (x + c * dt) * decay;
    velocity = (velocity - _omega * c * dt) * decay;
    if ((position - target).abs() < 0.5 && velocity.abs() < 20) {
      position = target;
      velocity = 0;
    }
  }

  bool get done => position == target && velocity == 0;
}
