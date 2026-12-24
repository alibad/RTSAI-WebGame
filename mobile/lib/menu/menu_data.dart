// What the app's menus offer, as the page reports it (assets/bridge.js, "menu"): nations, maps, opponents, the
// campaign with the player's progress, and whether the chosen map is ready to start.

class Nation {
  Nation(Map m)
      : id = m['id'] as String,
        name = m['name'] as String? ?? m['id'] as String,
        side = m['side'] as String? ?? '',
        description = m['description'] as String? ?? '';
  final String id, name, side, description;
}

class MapEntry {
  MapEntry(Map m)
      : id = m['id'] as String,
        title = m['title'] as String? ?? m['id'] as String,
        players = (m['players'] as num?)?.toInt() ?? 2;
  final String id, title;
  final int players;
}

class Opponent {
  Opponent(Map m)
      : type = m['type'] as String,
        name = m['name'] as String? ?? m['type'] as String;
  final String type, name;
}

class Chapter {
  Chapter(Map m)
      : id = m['id'] as String,
        title = m['title'] as String? ?? m['id'] as String,
        location = m['location'] as String? ?? '',
        intro = m['intro'] as String? ?? '',
        faction = m['faction'] as String? ?? '',
        done = m['done'] == true,
        playable = m['playable'] == true;
  final String id, title, location, intro, faction;
  final bool done, playable;
}

class Act {
  Act(Map m)
      : title = m['title'] as String? ?? '',
        act = m['act'] as String? ?? '',
        chapters = ((m['chapters'] as List?) ?? const []).cast<Map>().map(Chapter.new).toList();
  final String title, act;
  final List<Chapter> chapters;
}

class MenuData {
  MenuData(Map m)
      : classic = m['classic'] == true,
        nations = ((m['factions'] as List?) ?? const []).cast<Map>().map(Nation.new).toList(),
        maps = ((m['maps'] as List?) ?? const []).cast<Map>().map(MapEntry.new).toList(),
        opponents = ((m['bots'] as List?) ?? const []).cast<Map>().map(Opponent.new).toList(),
        firstBattle = m['firstBattle'] == true,
        campaignTitle = (m['campaign'] as Map?)?['title'] as String? ?? '',
        acts = (((m['campaign'] as Map?)?['arcs'] as List?) ?? const []).cast<Map>().map(Act.new).toList(),
        prepared = m['prepared'] as String? ?? '',
        artReady = m['artReady'] == true,
        mapError = m['mapError'] as String? ?? '';

  final bool classic, firstBattle, artReady;
  final List<Nation> nations;
  final List<MapEntry> maps;
  final List<Opponent> opponents;
  final String campaignTitle, prepared, mapError;
  final List<Act> acts;

  bool get hasCampaign => !classic && acts.any((a) => a.chapters.any((c) => c.playable));

  /// Whether [map] is loaded with its art, so Start begins at once.
  bool ready(String map) => prepared == map && artReady;

  String nationName(String id) => nations.where((n) => n.id == id).map((n) => n.name).firstOrNull ?? id;

  /// The first playable chapter not yet won, else the first playable one.
  Chapter? get nextChapter {
    final all = acts.expand((a) => a.chapters).where((c) => c.playable).toList();
    return all.where((c) => !c.done).firstOrNull ?? all.firstOrNull;
  }
}
