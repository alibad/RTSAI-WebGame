// Settings and feedback, the same two panels from the home screen and from the pause menu.
//
//   Settings  the four volumes and the co-commander (the website's Settings dialog changes the same preferences,
//             web/src/preferences.ts, through assets/bridge.js)
//   Feedback  what it is about and what happened, sent as a mail the player sees before it goes

import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'hud/game_state.dart' show Settings;
import 'hud/wheel_tree.dart' show Run;

const _ink = Color(0xF20B1116);
const _panel = Color(0xE6121B22);
const _edge = Color(0x33E9E2CF);
const _sand = Color(0xFFF2E3B3);
const _text = Color(0xFFEDEBE4);
const _muted = Color(0xFF9AA4A8);
const _go = Color(0xFF2F7D4F);
const _pick = Color(0xFF23506A);

/// Where feedback goes: the contact address on rtsai.net's privacy and terms pages.
const feedbackAddress = 'info@humanquest.net';

/// A full-screen panel with a title and a close button at the top right, where the thumb is.
class AppPanel extends StatelessWidget {
  const AppPanel({super.key, required this.title, required this.onClose, required this.child, this.action});
  final String title;

  /// The panel's main button, beside Close: up here the keyboard never covers it.
  final Widget? action;
  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: _ink,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(title, style: const TextStyle(color: _text, fontSize: 24, fontWeight: FontWeight.w800))),
                if (action != null) ...[action!, const SizedBox(width: 10)],
                PanelButton(icon: Icons.close_rounded, label: 'Close', onTap: onClose),
              ]),
              const SizedBox(height: 10),
              Expanded(child: child),
            ]),
          ),
        ),
      );
}

/// A rounded button with an icon and a word, at least 48 high.
class PanelButton extends StatelessWidget {
  const PanelButton({super.key, required this.icon, required this.label, required this.onTap, this.color = _panel});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: Opacity(
          opacity: onTap == null ? .45 : 1,
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(14), border: Border.all(color: _edge)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: _sand, size: 20),
              const SizedBox(width: 8),
              Text(label, style: const TextStyle(color: _text, fontSize: 15, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      );
}

// ── Settings ────────────────────────────────────────────────────────────────────────────────────────────────────

class SettingsPanel extends StatefulWidget {
  const SettingsPanel({super.key, required this.prefs, required this.run, required this.onClose});
  final Settings? prefs;
  final Run run;
  final VoidCallback onClose;

  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel> {
  // What the player set here, shown at once; the page's own values arrive a moment later.
  final Map<String, double> _volumes = {};
  String? _assist;

  double _volume(String key) {
    final p = widget.prefs;
    return _volumes[key] ??
        switch (key) {
          'master' => p?.master,
          'effects' => p?.effects,
          'music' => p?.music,
          _ => p?.voice,
        } ??
        1;
  }

  @override
  Widget build(BuildContext context) {
    final assist = _assist ?? widget.prefs?.assist ?? 'suggest';
    return AppPanel(
      title: 'Settings',
      onClose: widget.onClose,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: ListView(padding: EdgeInsets.zero, children: [
            const _Heading('SOUND'),
            for (final (key, label) in const [('master', 'Everything'), ('effects', 'Battle sounds'), ('music', 'Music'), ('voice', 'Voices')])
              _VolumeRow(
                label: label,
                value: _volume(key),
                onChanged: (v) {
                  setState(() => _volumes[key] = v);
                  widget.run({'do': 'setPref', 'key': key, 'value': v});
                },
              ),
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text("No sound at all? Turn the phone's volume up.", style: TextStyle(color: _muted, fontSize: 12)),
            ),
          ]),
        ),
        const SizedBox(width: 20),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const _Heading('CO-COMMANDER'),
            SettingsSegmented(
              options: const [('off', 'Off'), ('suggest', 'Suggests'), ('auto', 'Acts')],
              selected: assist,
              onPick: (v) {
                setState(() => _assist = v);
                widget.run({'do': 'setAssist', 'value': v});
              },
            ),
            const SizedBox(height: 8),
            Text(
              switch (assist) {
                'off' => 'No advice and no help in battle.',
                'auto' => 'It carries out its own advice. You can still give every order.',
                _ => 'It suggests what to do next and waits for you to apply it.',
              },
              style: const TextStyle(color: _muted, fontSize: 13, height: 1.3),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text, style: const TextStyle(color: _muted, fontSize: 12, letterSpacing: 1.5, fontWeight: FontWeight.w700)),
      );
}

class _VolumeRow extends StatelessWidget {
  const _VolumeRow({required this.label, required this.value, required this.onChanged});
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 48,
        child: Row(children: [
          SizedBox(width: 110, child: Text(label, style: const TextStyle(color: _text, fontSize: 15, fontWeight: FontWeight.w600))),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: _sand,
                inactiveTrackColor: const Color(0x44F2E3B3),
                thumbColor: _sand,
                overlayColor: const Color(0x22F2E3B3),
                trackHeight: 4,
              ),
              child: Slider(value: value.clamp(0, 1), onChanged: onChanged),
            ),
          ),
          SizedBox(
            width: 44,
            child: Text('${(value * 100).round()}%', textAlign: TextAlign.right, style: const TextStyle(color: _muted, fontSize: 13)),
          ),
        ]),
      );
}

class SettingsSegmented extends StatelessWidget {
  const SettingsSegmented({super.key, required this.options, required this.selected, required this.onPick});
  final List<(String, String)> options;
  final String selected;
  final void Function(String) onPick;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
        child: Row(children: [
          for (final (value, label) in options)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onPick(value);
                },
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: value == selected ? _pick : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                  child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: value == selected ? _text : _muted, fontSize: 14, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
        ]),
      );
}

// ── Feedback ────────────────────────────────────────────────────────────────────────────────────────────────────

/// Opens the player's mail app with the report filled in; false when there is no mail app to open.
typedef SendMail = Future<bool> Function(Uri mail);

Future<bool> _openMail(Uri mail) => launchUrl(mail, mode: LaunchMode.externalApplication);

/// The mail a report becomes: the topic in the subject, the player's words, then where they were.
Uri feedbackMail({required String topic, required String text, required String where}) => Uri(
      scheme: 'mailto',
      path: feedbackAddress,
      // Uri's queryParameters would write spaces as +, which mail apps show as they are.
      query: 'subject=${Uri.encodeComponent('RTS AI phone app: $topic')}'
          '&body=${Uri.encodeComponent('$text\n\n---\nWhere: $where\nPhone: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}')}',
    );

class FeedbackPanel extends StatefulWidget {
  const FeedbackPanel({super.key, required this.where, required this.onClose, this.send = _openMail});

  /// Where the player was, added to the report (for example 'In a match, paused').
  final String where;
  final VoidCallback onClose;
  final SendMail send;

  @override
  State<FeedbackPanel> createState() => _FeedbackPanelState();
}

class _FeedbackPanelState extends State<FeedbackPanel> {
  static const _topics = [('Bug', 'Something is broken'), ('Controls', 'Hard to use'), ('Idea', 'An idea'), ('Other', 'Something else')];
  String _topic = 'Bug';
  final _words = TextEditingController();
  String _note = '';

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final mail = feedbackMail(topic: _topic, text: _words.text.trim(), where: widget.where);
    final ok = await widget.send(mail);
    if (!mounted) return;
    setState(() => _note = ok ? 'Your mail app has the report. Send it from there.' : 'No mail app is set up. Write to $feedbackAddress.');
  }

  @override
  Widget build(BuildContext context) => AppPanel(
        title: 'Send feedback',
        onClose: widget.onClose,
        action: PanelButton(icon: Icons.send_rounded, label: 'Send', color: _go, onTap: _words.text.trim().isEmpty ? null : _send),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 210,
            // A list, because the keyboard leaves room for only two of them.
            child: ListView(padding: EdgeInsets.zero, children: [
              const _Heading('ABOUT'),
              for (final (value, label) in _topics)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _topic = value),
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.centerLeft,
                      decoration: BoxDecoration(
                        color: value == _topic ? _pick : _panel,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: value == _topic ? _sand : _edge),
                      ),
                      child: Text(label, style: TextStyle(color: value == _topic ? _text : _muted, fontSize: 14, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const _Heading('WHAT HAPPENED?'),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
                  child: TextField(
                    controller: _words,
                    maxLines: null,
                    expands: true,
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(color: _text, fontSize: 15),
                    cursorColor: _sand,
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      hintText: 'What you did, what you expected, and what the game did instead.',
                      hintStyle: TextStyle(color: _muted, fontSize: 14),
                    ),
                  ),
                ),
              ),
              if (_note.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_note, style: const TextStyle(color: _muted, fontSize: 12)),
                ),
            ]),
          ),
        ]),
      );
}
