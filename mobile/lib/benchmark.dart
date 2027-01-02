// What a benchmark run records, and the summary the home screen shows. One run = the scenarios played back to back
// in one web view, sampled once a second by assets/probe.js, plus the phone's own state every few seconds.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// The scenarios the benchmark plays, from the repository's scenarios/ (copied into assets/scenarios/):
/// a 1v1 skirmish against the normal bot, the original-countries battle, and the 200-unit battle as the stress case.
const allScenarios = ['skirmish-public', 'battle-originals', 'battle-200'];

/// One scenario alone (`--dart-define=RTSAI_SCENARIO=battle-200`): WebAssembly memory never shrinks, so in a run of all
/// three the later figures include what the earlier matches left. A phone test can also pick it at launch, without a new
/// build: `xcrun devicectl device process launch -e '{"RTSAI_SCENARIO":"battle-200"}' ...`.
const onlyScenario = String.fromEnvironment('RTSAI_SCENARIO');
const benchmarkScenarios = onlyScenario == '' ? allScenarios : [onlyScenario];
const benchmarkSeconds = 60;

Future<List<Map<String, dynamic>>> loadScenarios() async {
  final atLaunch = (await deviceInfo())['scenario'] as String? ?? '';
  return [
    for (final name in atLaunch.isEmpty || atLaunch == 'all' ? benchmarkScenarios : atLaunch.split(','))
      {...jsonDecode(await rootBundle.loadString('assets/scenarios/$name.json')) as Map<String, dynamic>, '__name': name},
  ];
}

const _device = MethodChannel('rtsai/device');

/// The app's screen as a JPEG, controls included (ios/Runner/AppDelegate.swift); null where the phone can't give one.
Future<Uint8List?> screenshot() async {
  try {
    return await _device.invokeMethod<Uint8List>('screenshot');
  } catch (_) {
    return null;
  }
}

/// Android asks the player for the microphone here, before the page may have it; iOS asks by itself.
Future<bool> allowMicrophone() async => !Platform.isAndroid || (await _device.invokeMethod<bool>('microphone') ?? false);

/// Android's file picker for the page's "attach" button (iOS's web view has its own).
Future<List<String>> pickFiles(List<String> types, {required bool many}) async =>
    await _device.invokeListMethod<String>('files', {'types': types.where((t) => t.contains('/')).toList(), 'many': many}) ?? const [];

/// The phone's model, memory, thermal state and this app's own footprint (iOS; empty elsewhere).
Future<Map<String, dynamic>> deviceInfo() async {
  try {
    return Map<String, dynamic>.from(await _device.invokeMethod<Map>('info') ?? const {});
  } on MissingPluginException {
    return {'system': Platform.operatingSystemVersion};
  } on PlatformException {
    return {'system': Platform.operatingSystemVersion};
  }
}

class BenchmarkRun {
  BenchmarkRun(this.source) : startedAt = DateTime.now();

  final String source;
  final DateTime startedAt;
  Map<String, dynamic> device = {};
  Map<String, dynamic> env = {};
  final List<Map<String, dynamic>> scenarios = [];
  final List<Map<String, dynamic>> deviceSamples = [];
  String? failure;
  bool webContentKilled = false;
  bool finished = false;

  Map<String, dynamic> toJson() => {
        'app': 'rtsai_mobile 0.1.0',
        'source': source,
        'startedAt': startedAt.toIso8601String(),
        'device': device,
        'page': env,
        'webContentKilled': webContentKilled,
        'failure': failure,
        'finished': finished,
        'scenarios': scenarios,
        'deviceSamples': deviceSamples,
        'summary': summary().map((s) => s.toJson()).toList(),
      };

  List<ScenarioSummary> summary() => scenarios.map(ScenarioSummary.from).toList();

  /// Saves the run under Documents/benchmarks (visible in the Files app: On My iPhone > RTS AI).
  Future<File> save() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/benchmarks')..createSync(recursive: true);
    final stamp = startedAt.toIso8601String().replaceAll(':', '-').split('.').first;
    final file = File('${dir.path}/$stamp-${device['model'] ?? 'device'}.json');
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(toJson()));
    return file;
  }
}

class ScenarioSummary {
  ScenarioSummary(this.name,
      {this.medianFps, this.lowFps, this.medianTickMs, this.peakWasmMB, this.lateTicks, this.startMs, this.error, this.memory = const {}});

  factory ScenarioSummary.from(Map<String, dynamic> r) {
    final samples = (r['samples'] as List? ?? const []).cast<Map>();
    // The first seconds include the match's start-up; judge the rest.
    final steady = samples.length > 5 ? samples.sublist(5) : samples;
    List<double> col(String k) => steady.map((s) => s[k]).whereType<num>().map((n) => n.toDouble()).toList()..sort();
    double? median(List<double> v) => v.isEmpty ? null : v[v.length ~/ 2];
    double? pct(List<double> v, double p) => v.isEmpty ? null : v[(v.length * p).floor().clamp(0, v.length - 1)];
    final wasm = samples.map((s) => s['wasmMB']).whereType<num>();
    final late = steady.map((s) => s['lateTicks']).whereType<num>();
    double? peak(String k) {
      final v = samples.map((s) => s[k]).whereType<num>();
      return v.isEmpty ? null : v.reduce((a, b) => a > b ? a : b).toDouble();
    }
    final memory = {
      for (final k in ['managedMB', 'heapMB', 'textureMB', 'fragmentedMB'])
        if (peak(k) != null) k: peak(k)!,
    };
    return ScenarioSummary(
      r['scenario'] as String? ?? '?',
      medianFps: median(col('fps')),
      lowFps: pct(col('fps'), 0.05),
      medianTickMs: median(col('simTickMs')),
      peakWasmMB: wasm.isEmpty ? null : wasm.reduce((a, b) => a > b ? a : b).toDouble(),
      lateTicks: late.isEmpty ? null : late.last.toDouble(),
      startMs: (r['startMs'] as num?)?.toDouble(),
      error: r['error'] as String?,
      memory: memory,
    );
  }

  final String name;
  final double? medianFps, lowFps, medianTickMs, peakWasmMB, lateTicks, startMs;
  final String? error;

  /// Peaks of what makes up the WASM memory (managed objects, GC heap, sprite sheets, fragmentation), in MB.
  final Map<String, double> memory;

  /// Rough verdict against the plan's phone budget: 30+ fps, ticks well inside the 40 ms beat, under 300 MB of WASM.
  String get verdict {
    if (error != null) return 'failed';
    if (medianFps == null) return 'no data';
    final ok = medianFps! >= 30 && (medianTickMs ?? 0) < 25 && (peakWasmMB ?? 0) <= 300;
    final bad = medianFps! < 20 || (medianTickMs ?? 0) >= 40 || (peakWasmMB ?? 0) > 450;
    return ok ? 'good' : (bad ? 'too heavy' : 'borderline');
  }

  Map<String, dynamic> toJson() => {
        'scenario': name, 'medianFps': medianFps, 'lowFps': lowFps, 'medianTickMs': medianTickMs,
        'peakWasmMB': peakWasmMB, 'lateTicks': lateTicks, 'startMs': startMs, 'error': error, 'verdict': verdict, 'memory': memory,
      };
}
