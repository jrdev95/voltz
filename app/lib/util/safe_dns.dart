import 'dart:async';
import 'dart:io';

/// Procura os IPs de um site (no app, o núcleo, que contorna o DNS da rede).
typedef HostLookup = Future<List<String>> Function(String host);

/// Capas e outras buscas do Dart: se a conexão comum não acha o site, tenta de
/// novo pelos IPs que o núcleo encontrou. Vale para o app todo, inclusive para o
/// `Image.network`.
class SafeDnsOverrides extends HttpOverrides {
  SafeDnsOverrides(this.lookup);

  final HostLookup lookup;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..connectionFactory = (url, proxyHost, proxyPort) async {
          if (proxyHost != null) return Socket.startConnect(proxyHost, proxyPort!);
          var cancelled = false;
          return ConnectionTask.fromSocket(
            connectAnyway(url, lookup, context: context, cancelled: () => cancelled),
            () => cancelled = true,
          );
        };
}

/// Um DNS mudo não pode segurar a tentativa seguinte.
const _firstTry = Duration(seconds: 5);

Future<Socket> connectAnyway(
  Uri url,
  HostLookup lookup, {
  SecurityContext? context,
  bool Function()? cancelled,
}) async {
  final secure = url.isScheme('https');
  Future<Socket> usual() => secure
      ? SecureSocket.connect(url.host, url.port, context: context, timeout: _firstTry)
      : Socket.connect(url.host, url.port, timeout: _firstTry);

  void check(Socket socket) {
    if (cancelled == null || !cancelled()) return;
    socket.destroy();
    throw const SocketException('conexão cancelada');
  }

  try {
    final socket = await usual();
    check(socket);
    return socket;
  } on SocketException {
    if (cancelled != null && cancelled()) rethrow;
    for (final ip in (await lookup(url.host)).take(4)) {
      try {
        final plain = await Socket.connect(ip, url.port, timeout: _firstTry);
        check(plain);
        // O certificado continua sendo conferido pelo nome do site, não pelo IP.
        return secure ? await SecureSocket.secure(plain, host: url.host, context: context) : plain;
      } on SocketException {
        if (cancelled != null && cancelled()) rethrow;
      }
    }
    rethrow;
  }
}
