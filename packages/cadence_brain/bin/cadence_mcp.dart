// Cadence Brain MCP server (stdio).
//
// Usage (also the MCP client config):
//   dart run packages/cadence_brain/bin/cadence_mcp.dart [options]
//
// Options:
//   --host <ip>        app host (default 127.0.0.1)
//   --port <int>       app remote port (default 47823)
//   --token <6 digits> pairing code (or env CADENCE_MCP_TOKEN)
//   --brain-dir <dir>  learning/preferences directory (enables learned bias
//                      and the brain://preferences resource)
//   --no-corpus        disable corpus inspiration
//   --log              verbose logging to stderr
//
// Without --host/--port the server runs headless: compose/extend/complement/
// fix and knowledge tools work; app tools return a well-formed error.
//
// Example client config (Claude Desktop / any MCP host):
// {
//   "mcpServers": {
//     "cadence-brain": {
//       "command": "dart",
//       "args": ["run", "/path/to/EZMusicProduction/packages/cadence_brain/bin/cadence_mcp.dart",
//                "--host", "127.0.0.1", "--port", "47823", "--token", "123456"]
//     }
//   }
// }
import 'dart:io';

import 'package:cadence_brain/cadence_brain.dart';

Future<void> main(List<String> args) async {
  String? host;
  int? port;
  String? token = Platform.environment['CADENCE_MCP_TOKEN'];
  String? brainDir;
  var useCorpus = true;
  var log = false;

  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--host':
        host = args[++i];
        break;
      case '--port':
        port = int.tryParse(args[++i]);
        break;
      case '--token':
        token = args[++i];
        break;
      case '--brain-dir':
        brainDir = args[++i];
        break;
      case '--no-corpus':
        useCorpus = false;
        break;
      case '--log':
        log = true;
        break;
      case '--help':
      case '-h':
        stdout.writeln('Cadence Brain MCP server. See source header for options.');
        return;
      default:
        stderr.writeln('unknown option: ${args[i]}');
    }
  }

  final hasApp = host != null && port != null && token != null;
  CommandController? controller;
  if (hasApp) {
    final remote = RemoteAppController(RemoteConfig(
      host: host,
      port: port,
      token: token,
    ));
    try {
      await remote.connect();
      stderr.writeln('[cadence-mcp] connected to app at $host:$port');
      controller = remote;
    } on ControllerException catch (error) {
      stderr.writeln('[cadence-mcp] app pairing failed (${error.code}): ${error.message}');
      stderr.writeln('[cadence-mcp] continuing headless — brain tools only');
    } on SocketException catch (error) {
      stderr.writeln('[cadence-mcp] app unreachable: ${error.message}');
      stderr.writeln('[cadence-mcp] continuing headless — brain tools only');
    }
  } else {
    stderr.writeln('[cadence-mcp] headless mode: brain + knowledge tools only. '
        'Add --host/--port/--token to control the app.');
  }

  final server = McpServer(
    config: McpServerConfig(
      host: host,
      port: port,
      token: token,
      brainDirectory: brainDir,
      useCorpus: useCorpus,
    ),
    controller: controller,
  );

  if (log) {
    stderr.writeln('[cadence-mcp] ready on stdio (MCP 2024-11-05)');
  }
  await runStdio(server);
  await controller?.close();
}
