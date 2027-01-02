// What the game page reports through assets/bridge.js, as the app's controls read it.
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

class CatalogItem {
  CatalogItem(Map m)
      : name = m['name'] as String,
        label = (m['label'] as String?) ?? m['name'] as String,
        cost = (m['cost'] as num?)?.toInt() ?? 0,
        buildable = m['buildable'] == true,
        isBuilding = m['building'] == true,
        power = (m['power'] as num?)?.toInt() ?? 0,
        requires = ((m['requires'] as List?) ?? const []).cast<String>();
  final String name, label;
  final int cost, power;
  final bool buildable, isBuilding;
  final List<String> requires;
}

class QueuedItem {
  QueuedItem(Map m)
      : name = m['name'] as String,
        progress = (m['progress'] as num?)?.toDouble() ?? 0,
        paused = m['paused'] == true,
        done = m['done'] == true;
  final String name;
  final double progress;
  final bool paused, done;
}

class ProductionQueue {
  ProductionQueue(this.type, this.items, this.queued, this.enabled);
  final String type;
  final List<CatalogItem> items;
  final List<QueuedItem> queued;
  final bool enabled;

  bool get buildsStructures => items.isNotEmpty && items.every((i) => i.isBuilding);
}

/// The selected units or buildings of one type. The rest is for a building: what it makes and can be told.
class Selected {
  Selected(Map m)
      : type = m['type'] as String,
        label = m['label'] as String,
        n = (m['n'] as num).toInt(),
        ids = ((m['ids'] as List?) ?? const []).map((i) => (i as num).toInt()).toList(),
        building = m['building'] == true,
        health = (m['health'] as num?)?.toInt() ?? 100,
        repairing = m['repairing'] == true,
        produces = ((m['produces'] as List?) ?? const []).cast<String>(),
        canPrimary = m['canPrimary'] == true,
        primary = m['primary'] == true,
        rally = m['rally'] == true;
  final String type, label;
  final int n, health;
  final List<int> ids;
  final bool building, repairing, canPrimary, primary, rally;
  final List<String> produces;
}

class SupportPower {
  SupportPower(Map m)
      : key = m['key'] as String,
        name = m['name'] as String,
        ready = m['ready'] == true,
        active = m['active'] == true,
        charge = (m['charge'] as num?)?.toDouble() ?? 0;
  final String key, name;
  final bool ready, active;
  final double charge;
}

class Objective {
  Objective(Map m)
      : text = m['text'] as String? ?? '',
        status = m['status'] as String? ?? 'active',
        secondary = m['secondary'] == true,
        progress = m['progress'] as String? ?? '';
  final String text, status, progress;
  final bool secondary;
}

class CoCommanderInfo {
  CoCommanderInfo(Map m)
      : state = m['state'] as String? ?? 'offline',
        line = m['line'] as String? ?? '',
        threatLevel = (m['threat'] as Map?)?['level'] as String? ?? 'calm',
        threatScore = ((m['threat'] as Map?)?['score'] as num?)?.toDouble() ?? 0,
        pendingId = ((m['pending'] as Map?)?['id'] as num?)?.toInt(),
        pendingText = (m['pending'] as Map?)?['text'] as String? ?? '',
        applying = (m['pending'] as Map?)?['applying'] == true,
        canAsk = m['canAsk'] == true,
        uncertain = m['uncertain'] == true;
  final String state, line, threatLevel, pendingText;
  final double threatScore;
  final int? pendingId;
  final bool applying, canAsk, uncertain;
}

/// The player's sound and adviser settings (web/src/preferences.ts), each volume 0..1.
class Settings {
  Settings(Map m)
      : master = (m['master'] as num?)?.toDouble() ?? 1,
        effects = (m['effects'] as num?)?.toDouble() ?? 1,
        music = (m['music'] as num?)?.toDouble() ?? 1,
        voice = (m['voice'] as num?)?.toDouble() ?? 1,
        assist = m['assist'] as String? ?? 'suggest';
  final double master, effects, music, voice;

  /// The co-commander: 'off', 'suggest' or 'auto'.
  final String assist;
}

class GameState {
  GameState.empty()
      : phase = 'boot', win = '', paused = false, cash = 0, powerProvided = 0, powerDrained = 0, mode = '', queues = const [],
        selection = const [], commands = const {}, stances = const [], powers = const [], groups = const [], objectives = const [],
        goals = const [], radar = false, rally = false, view = null, cc = null, prefs = null, feedback = false, report = '';

  GameState.fromJson(Map m)
      : phase = m['phase'] as String? ?? 'boot',
        win = m['win'] as String? ?? '',
        paused = m['paused'] == true,
        cash = (m['cash'] as num?)?.toInt() ?? 0,
        powerProvided = ((m['power'] as Map?)?['provided'] as num?)?.toInt() ?? 0,
        powerDrained = ((m['power'] as Map?)?['drained'] as num?)?.toInt() ?? 0,
        mode = m['mode'] as String? ?? '',
        queues = _queues(m),
        selection = ((m['selection'] as List?) ?? const []).cast<Map>().map(Selected.new).toList(),
        rally = m['rally'] == true,
        commands = Map<String, bool>.from((m['commands'] as Map?) ?? const {}),
        stances = ((m['stances'] as List?) ?? const []).cast<String>(),
        powers = ((m['powers'] as List?) ?? const []).cast<Map>().map(SupportPower.new).toList(),
        groups = ((m['groups'] as List?) ?? const []).map((n) => (n as num).toInt()).toList(),
        objectives = ((m['objectives'] as List?) ?? const []).cast<String>(),
        goals = ((m['goals'] as List?) ?? const []).cast<Map>().map(Objective.new).toList(),
        radar = m['radar'] == true,
        view = _rect(m['view']),
        cc = m['cc'] is Map ? CoCommanderInfo(m['cc'] as Map) : null,
        prefs = m['prefs'] is Map ? Settings(m['prefs'] as Map) : null,
        feedback = m['feedback'] == true,
        report = m['report'] as String? ?? '';

  static ui.Rect? _rect(Object? v) {
    if (v is! List || v.length != 4) return null;
    final n = v.map((x) => (x as num).toDouble()).toList();
    return ui.Rect.fromLTRB(n[0], n[1], n[2], n[3]);
  }

  static List<ProductionQueue> _queues(Map m) {
    final live = {for (final q in ((m['queues'] as List?) ?? const []).cast<Map>()) q['type'] as String: q};
    return [
      for (final c in ((m['catalog'] as List?) ?? const []).cast<Map>())
        ProductionQueue(
          c['type'] as String,
          ((c['items'] as List?) ?? const []).cast<Map>().map(CatalogItem.new).toList(),
          ((live[c['type']]?['items'] as List?) ?? const []).cast<Map>().map(QueuedItem.new).toList(),
          live[c['type']]?['enabled'] != false,
        ),
    ];
  }

  final String phase, win, mode;
  final bool paused;
  final int cash, powerProvided, powerDrained;
  final List<ProductionQueue> queues;
  final List<Selected> selection;

  /// The selected building waits for the tap that says where its new units gather.
  final bool rally;
  final Map<String, bool> commands;
  final List<String> stances;
  final List<SupportPower> powers;
  final List<int> groups;
  final List<String> objectives;

  /// Every objective of a mission, done and failed ones too (empty in a skirmish).
  final List<Objective> goals;

  /// Whether the player has a working radar, so the minimap shows the battlefield.
  final bool radar;

  /// The camera's frame in 0..1 of the minimap picture.
  final ui.Rect? view;

  /// The co-commander, when it is on for this match.
  final CoCommanderInfo? cc;

  /// The player's settings, once the page has them.
  final Settings? prefs;

  /// The game's feedback dialog is open on the page: the app's controls step aside so it can be used.
  final bool feedback;

  /// How the last feedback report is doing, sent behind the game: '', 'sending', 'sent' or 'waiting'.
  final String report;

  bool get playing => phase == 'playing';

  /// The match is over and the page shows its result (assets/bridge.js reports the phase as 'page').
  bool get decided => phase == 'page' && (win == 'Won' || win == 'Lost');
  bool get lowPower => powerDrained > powerProvided;
  int get selected => selection.fold(0, (a, s) => a + s.n);

  /// How many units are selected (orders and squads are for units, not buildings).
  int get selectedUnits => selection.where((s) => !s.building).fold(0, (a, s) => a + s.n);

  /// The building the player went into: buildings of one type selected, and nothing else.
  Selected? get building => selection.length == 1 && selection.single.building ? selection.single : null;

  Iterable<ProductionQueue> get structureQueues => queues.where((q) => q.buildsStructures);
  Iterable<ProductionQueue> get unitQueues => queues.where((q) => !q.buildsStructures && q.items.isNotEmpty);

  /// The first finished building waiting to be placed, with its queue.
  ({String queue, String item})? get readyToPlace {
    for (final q in queues) {
      for (final i in q.queued) {
        if (i.done && q.items.any((c) => c.name == i.name && c.isBuilding)) return (queue: q.type, item: i.name);
      }
    }
    return null;
  }

  /// Progress of the front item of the busiest of these queues, for the ring of the button that opens them.
  double progressOf(Iterable<ProductionQueue> queues) {
    final fronts = queues.map((q) => q.queued.isEmpty ? null : q.queued.first).whereType<QueuedItem>().where((i) => !i.done).toList();
    return fronts.isEmpty ? 0 : fronts.map((i) => i.progress).reduce((a, b) => a > b ? a : b);
  }
}

/// Cameos and power icons sent by the page once each (data: base64 PNG), decoded for the wheel's painter.
class IconCache extends ChangeNotifier {
  final Map<String, ui.Image> _images = {};
  ui.Image? operator [](String key) => _images[key];

  Future<void> add(String key, String base64) async {
    try {
      final codec = await ui.instantiateImageCodec(Uint8List.fromList(base64Decode(base64)));
      _images[key] = (await codec.getNextFrame()).image;
      notifyListeners();
    } catch (_) {/* not an image the codec reads: the wheel shows the label alone */}
  }
}
