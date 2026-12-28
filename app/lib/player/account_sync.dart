import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../src/rust/api/account.dart' as api;
import 'video_prefs.dart';
import 'watch_history.dart';

/// Conta conectada: mantém o Continuar assistindo, os addons, os trackers e as
/// preferências iguais entre os aparelhos. Sem conta, não faz nada.
class AccountSync extends ChangeNotifier {
  AccountSync._();

  static final instance = AccountSync._();

  /// Enquanto se assiste, o ponto muda a cada 5 s: envia de tempos em tempos.
  static const _between = Duration(minutes: 2);

  /// Traz o que mudou nos outros aparelhos, com o app aberto.
  static const _every = Duration(minutes: 5);

  api.AccountState _state = const api.AccountState(available: false, signedIn: false, invited: true);
  Timer? _next;
  Timer? _periodic;
  AppLifecycleListener? _lifecycle;
  DateTime? _last;
  Future<void>? _running;
  bool _again = false;
  bool _applying = false;
  Object? _error;

  /// Muda quando addons entram, saem ou trocam de ordem por outro aparelho.
  final addonsRevision = ValueNotifier(0);

  bool get available => _state.available;
  bool get signedIn => _state.signedIn;
  bool get shouldInvite => _periodic != null && available && !signedIn && !_state.invited;
  bool get syncing => _running != null;

  /// Falha da última vez, até dar certo.
  Object? get error => _error;

  DateTime? get lastSync {
    final s = _state.lastSync;
    return s == null ? null : DateTime.fromMillisecondsSinceEpoch(s.toInt() * 1000);
  }

  /// Chamar uma vez, depois do core abrir.
  void start() {
    _state = api.accountState();
    WatchHistory.instance.addListener(changed);
    VideoPrefs.onSaved = changed;
    _lifecycle = AppLifecycleListener(onShow: sync, onHide: () => sync(force: true));
    _periodic = Timer.periodic(_every, (_) => sync());
    // Não disputa a internet com a tela inicial.
    _next = Timer(const Duration(seconds: 4), sync);
  }

  @override
  void dispose() {
    WatchHistory.instance.removeListener(changed);
    _lifecycle?.dispose();
    _periodic?.cancel();
    _next?.cancel();
    super.dispose();
  }

  void _refresh() {
    _state = api.accountState();
    notifyListeners();
  }

  /// Algo mudou neste aparelho: envia daqui a pouco.
  void changed() {
    if (!signedIn || _applying || (_next?.isActive ?? false)) return;
    final since = _last == null ? _between : DateTime.now().difference(_last!);
    final wait = _between - since;
    _next = Timer(wait < const Duration(seconds: 15) ? const Duration(seconds: 15) : wait, sync);
  }

  /// Saiu do vídeo: o ponto certo vai logo para os outros aparelhos.
  void soon() {
    if (!signedIn) return;
    _next?.cancel();
    _next = Timer(const Duration(seconds: 2), sync);
  }

  int _held = 0;

  /// Vídeo tocando na TV: espera acabar, para não disputar o processador.
  /// Conta as telas: no próximo episódio, a nova abre antes de a antiga fechar.
  void hold(bool on) => _held += on ? 1 : -1;

  /// Sincroniza agora. Chamado durante outra, repete quando ela acabar. [force]:
  /// mesmo com um vídeo tocando (o app está saindo da frente).
  Future<void> sync({bool force = false}) {
    if (!signedIn || (_held > 0 && !force)) return Future.value();
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    _next?.cancel();
    final done = _sync().whenComplete(() {
      _running = null;
      _last = DateTime.now();
      _refresh();
      if (_again) {
        _again = false;
        changed();
      }
    });
    _running = done;
    notifyListeners();
    return done;
  }

  Future<void> _sync() async {
    try {
      // Outro aparelho pode gravar no meio: recomeça com o que ele gravou.
      for (var i = 0; i < 4; i++) {
        await api.syncBegin();
        // Daqui até aplicar não há espera: nada muda no meio.
        await _apply(api.syncMerge(local: jsonEncode(_local())));
        final outcome = await api.syncFinish();
        if (outcome.addonsChanged) addonsRevision.value++;
        if (!outcome.retry) {
          _error = null;
          return;
        }
        await Future<void>.delayed(Duration(milliseconds: 300 + math.Random().nextInt(1200)));
      }
      _error = 'conta: outro aparelho está sincronizando';
    } catch (e) {
      _error = e;
    }
  }

  static const _prefs = ['background', 'color', 'preferPtAudio', 'skipIntros'];

  Map<String, Object?> _local() {
    final prefs = VideoPrefs.load().toJson();
    return {
      'history': WatchHistory.instance.historyForSync(),
      'watched': WatchHistory.instance.watchedForSync(),
      // O tamanho da legenda fica em cada aparelho: o da TV não serve no celular.
      'prefs': {for (final k in _prefs) k: prefs[k]},
    };
  }

  Future<void> _apply(String merged) {
    final json = jsonDecode(merged) as Map<String, dynamic>;
    _applying = true;
    try {
      WatchHistory.instance.applySync(json['history'], json['watched']);
      final now = VideoPrefs.load().toJson();
      final prefs = json['prefs'] as Map<String, dynamic>;
      if (_prefs.every((k) => !prefs.containsKey(k) || prefs[k] == now[k])) return Future.value();
      return VideoPrefs.fromJson({
        ...now,
        for (final k in _prefs)
          if (prefs.containsKey(k)) k: prefs[k],
      }).save();
    } finally {
      _applying = false;
    }
  }

  // ---------- Entrar e sair ----------

  Future<api.LoginCode> startLogin() => api.accountLoginStart();

  /// Espera a confirmação no Google e já traz os dados. `false` se desistiu.
  Future<bool> waitLogin() async {
    final ok = await api.accountLoginWait();
    if (ok) {
      _error = null;
      _refresh();
    }
    return ok;
  }

  void cancelLogin() => api.accountLoginCancel();

  void markInvited() {
    try {
      api.accountSetInvited();
    } catch (_) {
      // Sem gravar, o convite só aparece de novo na próxima abertura.
    }
    _state = api.accountState();
  }

  Future<void> logout() async {
    _next?.cancel();
    await _running;
    await api.accountLogout();
    _error = null;
    _refresh();
  }
}
