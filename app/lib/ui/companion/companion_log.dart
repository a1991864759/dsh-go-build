// 伙伴小屋's backlog: everything said in this room, read like the log of a visual
// novel, over her instead of on another page. Her lines carry her name, the
// person's carry 你, and in full mode what she did on the host shows as a quiet
// line of narration between them. Newest at the bottom; scrolling up reads back,
// and in full mode reaching the top fetches what came before.

import 'dart:async';
import 'dart:typed_data' show Uint8List;
import 'dart:ui' show ImageFilter;

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../companion/companion_light.dart';
import '../../companion/companion_reply.dart';
import '../../l10n/l10n.dart';
import '../../media/gallery.dart' show imageProviderBytes;
import '../../state/app_notes.dart';
import '../../state/artifact_files.dart' show artifactFilesProvider, artifactThumbnailProvider, maxThumbnailBytes;
import '../../state/artifacts.dart' show Artifact, ArtifactKind, ArtifactOrigin, artifactKindOf, baseName;
import '../../state/attachments.dart' show sessionImageProvider;
import '../../state/chat_state.dart' show chatProvider;
import '../../state/sessions_state.dart' show sessionsProvider;
import '../chat/artifact_preview.dart' show ArtifactPreviewPage, ImageViewerPage;
import '../chat/media/media_card.dart';
import '../chat/render/markdown_image.dart' show workspaceImagePath;
import '../chat/tool_view.dart';
import '../chat/widgets/image_actions.dart' show showImageActions;
import '../theme/app_icons.dart';
import '../theme/motion.dart';
import '../theme/semantic_colors.dart';
import '../theme/surfaces.dart';
import '../theme/typography.dart';
import 'companion_chrome.dart';

/// Her colour in the log: the pink of her bond pearls.
const companionLogHerTone = Color(0xFFFF9DB5);

/// The person's colour in the log: the light water blue of the room's pills.
const companionLogYouTone = Color(0xFF9FD8F2);

/// One line of the log.
@immutable
class CompanionLogEntry {
  const CompanionLogEntry.her(this.text, {this.who, this.tone})
    : speaker = CompanionLogSpeaker.her,
      code = false,
      media = null,
      pictures = const [];
  const CompanionLogEntry.you(this.text)
    : speaker = CompanionLogSpeaker.you,
      code = false,
      who = null,
      tone = null,
      media = null,
      pictures = const [];

  /// What she did, not said: [text] is the verb and what it was done to.
  const CompanionLogEntry.did(this.text, {this.code = false, this.media, this.pictures = const []})
    : speaker = CompanionLogSpeaker.narration,
      who = null,
      tone = null;

  final CompanionLogSpeaker speaker;
  final String text;

  /// Narration whose subject is a command or a path (set in monospace).
  final bool code;

  /// Who says a line of hers when it is someone other than [CompanionLog.name]
  /// (the tavern: one of a group, the narrator), and their colour; null: her.
  final String? who;
  final Color? tone;

  /// The picture or video a tool call made (`meta["dsh-go/media"]`), shown
  /// under its narration line; null: nothing to show.
  final MediaMeta? media;

  /// Pictures the tool showed or handed over without that metadata: the image
  /// blocks `read_image` returns and the image files `present` declares. Shown
  /// under the narration line like [media], for hosts whose generation tools
  /// write files and read them back instead of emitting `dsh-go/media`.
  final List<CompanionLogPicture> pictures;

  @override
  bool operator ==(Object other) =>
      other is CompanionLogEntry &&
      other.speaker == speaker &&
      other.text == text &&
      other.code == code &&
      other.who == who &&
      other.tone == tone &&
      other.media == media &&
      listEquals(other.pictures, pictures);

  @override
  int get hashCode => Object.hash(speaker, text, code, who, tone, media, Object.hashAll(pictures));

  /// The same line with only the [pictures] not already shown under an
  /// earlier line of the same log (the same file reached by `read_image` and
  /// then by `present` is one picture).
  CompanionLogEntry uniquePictures(Set<String> seen) {
    if (pictures.isEmpty) return this;
    final fresh = [
      for (final picture in pictures)
        if (seen.add(picture.name)) picture,
    ];
    if (fresh.length == pictures.length) return this;
    return CompanionLogEntry.did(text, code: code, media: media, pictures: fresh);
  }

  @override
  String toString() => '${speaker.name}: $text';
}

enum CompanionLogSpeaker { her, you, narration }

/// A picture a tool result carries in a host that does not use the media
/// plugin's metadata: an image block (`ImageAttachment`) or a file path.
@immutable
class CompanionLogPicture {
  const CompanionLogPicture.attachment(ImageAttachment this.attachment) : path = null;
  const CompanionLogPicture.file(String this.path) : attachment = null;

  final ImageAttachment? attachment;
  final String? path;

  /// Stable identity for de-duplicating the same picture across tools.
  String get key => attachment?.attachmentId ?? path ?? '';

  /// The file name shown under the viewer and in the menu.
  String get name => attachment?.name ?? baseName(path!);

  @override
  bool operator ==(Object other) =>
      other is CompanionLogPicture && other.attachment == attachment && other.path == path;

  @override
  int get hashCode => Object.hash(attachment, path);
}

/// The log of a light conversation, kept on this phone. Her marks are taken
/// out; so is the aside the page put in front of the person's lines.
/// [speaking]: what she is saying right now, still arriving.
List<CompanionLogEntry> companionLogFromLight(
  List<CompanionLine> lines, {
  Map<String, String> emotions = const {},
  Map<String, String> actions = const {},
  String? speaking,
}) => [
  for (final line in lines)
    if (line.fromHer)
      ?_her(line.text, emotions, actions)
    else if (companionSaidText(line.text) case final said when said.isNotEmpty)
      CompanionLogEntry.you(said),
  if (speaking != null) ?_her(speaking, emotions, actions, streaming: true),
];

/// The log of her full-mode session: what the person said, what she said, and
/// what she used on the host in between.
List<CompanionLogEntry> companionLogFromChat(
  List<ChatItem> items, {
  Map<String, String> emotions = const {},
  Map<String, String> actions = const {},
}) {
  // Items don't change once made (an update is a new item), so what one reads
  // as is kept with it; her labels changing starts over.
  final labels = Object.hash(
    appL10n.localeName,
    Object.hashAllUnordered(emotions.entries.map((e) => (e.key, e.value))),
    Object.hashAllUnordered(actions.entries.map((e) => (e.key, e.value))),
  );
  if (labels != _readLabels) {
    _read = Expando();
    _readLabels = labels;
  }
  final out = <CompanionLogEntry>[];
  // One turn's pictures: the same file read by `read_image` and then handed
  // over by `present` is shown once. A later turn showing it again is news.
  var shown = <String>{};
  for (final item in items) {
    if (item is UserChatItem) shown = {};
    final kept = _read[item] ??= [?_entryOf(item, emotions, actions)];
    out.addAll(kept.map((entry) => entry.uniquePictures(shown)));
  }
  return out;
}

Expando<List<CompanionLogEntry>> _read = Expando();
int? _readLabels;

CompanionLogEntry? _entryOf(ChatItem item, Map<String, String> emotions, Map<String, String> actions) {
  switch (item) {
    case UserChatItem(:final text):
      final said = companionSaidText(withoutAppNotes(text));
      return said.isEmpty ? null : CompanionLogEntry.you(said);
    case AssistantChatItem(:final text, :final streaming):
      return _her(text, emotions, actions, streaming: streaming);
    case ToolChatItem():
      final view = ToolView.of(item);
      final subject = view.summary.trim();
      return CompanionLogEntry.did(
        subject.isEmpty ? view.verb : '${view.verb}  $subject',
        code: subject.isNotEmpty && view.summaryIsCode,
        media: view.media,
        // The media card already shows these files; the picture grid is for
        // tool results that carry an image without the plugin's metadata.
        pictures: view.media != null ? const [] : _picturesOf(item),
      );
    default:
      return null;
  }
}

/// The pictures one tool result carries, without the media plugin's metadata:
/// image blocks the result has (`read_image`), its legacy path, and the image
/// files a `present` call declared. Videos stay with [ToolView.media].
List<CompanionLogPicture> companionPicturesOf(ToolView view) {
  if (view.item.status != ToolStatus.succeeded) return const [];
  final out = <CompanionLogPicture>[];
  final seen = <String>{};
  for (final attachment in view.images) {
    if (seen.add(attachment.attachmentId)) out.add(CompanionLogPicture.attachment(attachment));
  }
  if (view.imagePath case final path? when artifactKindOf(path) == ArtifactKind.image) {
    if (seen.add(path)) out.add(CompanionLogPicture.file(path));
  }
  if (view.name == 'present') {
    final files = view.args?['files'];
    if (files is List) {
      for (final file in files) {
        if (file is! Map || file['path'] is! String) continue;
        final path = (file['path'] as String).trim();
        if (path.isEmpty || artifactKindOf(path) != ArtifactKind.image) continue;
        if (seen.add(path)) out.add(CompanionLogPicture.file(path));
      }
    }
  }
  return out;
}

/// Every picture the tools in [items] carry, in reading order.
/// What the pictures of one tool result were read as; an item never changes,
/// so this is kept with it (streaming rebuilds ask several times a second).
final _pictures = Expando<List<CompanionLogPicture>>();

List<CompanionLogPicture> _picturesOf(ToolChatItem item) =>
    _pictures[item] ??= companionPicturesOf(ToolView.of(item));

List<CompanionLogPicture> companionPicturesFromChat(Iterable<ChatItem> items) {
  final out = <CompanionLogPicture>[];
  final seen = <String>{};
  for (final item in items) {
    if (item is! ToolChatItem) continue;
    for (final picture in _picturesOf(item)) {
      // The same file shown by two tools (`read_image`, then `present`) is one
      // picture; the image block comes first and is kept, its bytes ready.
      if (seen.add(picture.name)) out.add(picture);
    }
  }
  return out;
}

CompanionLogEntry? _her(
  String text,
  Map<String, String> emotions,
  Map<String, String> actions, {
  bool streaming = false,
}) {
  final words = parseCompanionReply(text, streaming: streaming, emotions: emotions, actions: actions).words;
  return words.isEmpty ? null : CompanionLogEntry.her(words);
}

/// The backlog over the room. [onLoadOlder] is there while there is more to
/// fetch (full mode), and [history] counts what has been fetched (every item,
/// shown or not), so a fetch that brought nothing can be told from one that
/// brought only what the log leaves out. [onOpenChat] when the conversation
/// also lives in the main chat, for its tool details.
class CompanionLog extends StatefulWidget {
  const CompanionLog({
    super.key,
    required this.entries,
    required this.name,
    required this.onClose,
    this.onLoadOlder,
    this.loadingOlder = false,
    this.history = 0,
    this.onOpenChat,
    this.scrim,
    this.herTone = companionLogHerTone,
    this.youTone = companionLogYouTone,
    this.sessionId,
  });

  final List<CompanionLogEntry> entries;

  /// The session whose host keeps the media a tool call made. Only passed
  /// where the log reads a full-mode conversation; null: the log shows no media.
  final String? sessionId;

  /// The veil over the stage, top to bottom; null: 伙伴小屋's night blue.
  /// A page with its own look (the tavern's 视觉小说) passes its colours.
  final List<Color>? scrim;

  /// The speakers' name colours.
  final Color herTone;
  final Color youTone;

  /// Her name, over her lines.
  final String name;
  final VoidCallback onClose;
  final Future<void> Function()? onLoadOlder;
  final bool loadingOlder;
  final int history;
  final VoidCallback? onOpenChat;

  @override
  State<CompanionLog> createState() => _CompanionLogState();
}

class _CompanionLogState extends State<CompanionLog> {
  final _scroll = ScrollController();

  /// The last fetch brought nothing (it failed): no more on its own.
  bool _stalled = false;

  /// A fetch is out: one at a time, over when its future is.
  bool _fetching = false;

  Future<void> _load() async {
    final load = widget.onLoadOlder;
    if (load == null || widget.loadingOlder || _fetching) return;
    _fetching = true;
    final before = widget.history;
    try {
      await load();
      // What it brought reaches this widget with the next build.
      await WidgetsBinding.instance.endOfFrame;
    } on Object {
      // Counted below as bringing nothing.
    }
    if (!mounted) return;
    _fetching = false;
    if (widget.history <= before) {
      setState(() => _stalled = true);
    } else {
      // Brought something, maybe nothing the log shows: on to the next page.
      WidgetsBinding.instance.addPostFrameCallback((_) => _fillUp());
    }
  }

  void _retry() {
    setState(() => _stalled = false);
    unawaited(_load());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Near the top (the end of a reversed list): fetch what came before.
  bool _onScroll(ScrollNotification notification) {
    if (!_stalled && notification.metrics.extentAfter < 240) unawaited(_load());
    return false;
  }

  /// A log too short to scroll never scrolls near its top: look after layout.
  /// One with nothing to show yet has no list at all: fetch on.
  void _fillUp() {
    if (!mounted || _stalled) return;
    if (widget.entries.isEmpty || (_scroll.hasClients && _scroll.position.extentAfter < 240)) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final padding = MediaQuery.paddingOf(context);
    final blur = DshSurfaces.of(context).blurEnabled;
    final entries = widget.entries;
    final older = widget.onLoadOlder != null || widget.loadingOlder;
    if (widget.onLoadOlder != null && !widget.loadingOlder && !_stalled) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fillUp());
    }

    final list = entries.isEmpty
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: older && !_stalled
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.companionLogEmpty,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyLarge?.copyWith(color: colors.textTertiary),
                        ),
                        if (older) TextButton(onPressed: _retry, child: Text(l10n.companionLogOlder)),
                      ],
                    ),
            ),
          )
        : NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.06, 1],
                colors: [Color(0x00FFFFFF), Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
              ).createShader(rect),
              child: ListView.builder(
                controller: _scroll,
                reverse: true,
                padding: EdgeInsets.fromLTRB(28, 20, 28, padding.bottom + 28),
                itemCount: entries.length + (older ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index == entries.length) {
                    if (_stalled && !widget.loadingOlder) {
                      return Center(
                        child: TextButton(onPressed: _retry, child: Text(l10n.companionLogOlder)),
                      );
                    }
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                      ),
                    );
                  }
                  final at = entries.length - 1 - index;
                  final entry = entries[at];
                  final before = at > 0 ? entries[at - 1] : null;
                  return _LogLine(
                    entry: entry,
                    name: widget.name,
                    herTone: widget.herTone,
                    youTone: widget.youTone,
                    sessionId: widget.sessionId,
                    // A speaker's name only where the speaker changes.
                    named: before == null || before.speaker != entry.speaker || before.who != entry.who,
                    first: before == null,
                  );
                },
              ),
            ),
          );

    return Listener(
      // Nothing reaches her stage underneath while the log is open.
      behavior: HitTestBehavior.opaque,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (blur) BackdropFilter(filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18), child: const SizedBox.expand()),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors:
                    widget.scrim ??
                    (blur
                        ? const [Color(0xD90A1B2C), Color(0xEB071524)]
                        : const [Color(0xF20A1B2C), Color(0xFA071524)]),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(28, padding.top + 8, companionEdge, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          l10n.companionLogTitle,
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    if (widget.onOpenChat case final open?)
                      TextButton(
                        onPressed: open,
                        style: TextButton.styleFrom(
                          foregroundColor: theme.colorScheme.onSurfaceVariant,
                          shape: const StadiumBorder(),
                        ),
                        child: Text(l10n.companionLogOpenChat),
                      ),
                    const SizedBox(width: 6),
                    CompanionRoundButton(
                      icon: AppIcons.close,
                      label: MaterialLocalizations.of(context).closeButtonTooltip,
                      onTap: widget.onClose,
                    ),
                  ],
                ),
              ),
              Expanded(child: list),
            ],
          ),
        ],
      ),
    );
  }
}

class _LogLine extends StatelessWidget {
  const _LogLine({
    required this.entry,
    required this.name,
    required this.named,
    required this.first,
    this.herTone = companionLogHerTone,
    this.youTone = companionLogYouTone,
    this.sessionId,
  });

  final CompanionLogEntry entry;
  final String name;
  final Color herTone;
  final Color youTone;
  final bool named;
  final bool first;
  final String? sessionId;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final gap = first ? 0.0 : (named ? 22.0 : 10.0);
    if (entry.speaker == CompanionLogSpeaker.narration) {
      final style = entry.code
          ? AppType.monoSmall(color: colors.textTertiary)
          : theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary);
      final line = Row(
        children: [
          Container(width: 14, height: 1, color: colors.textTertiary.withValues(alpha: 0.5)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(entry.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
          ),
        ],
      );
      final media = entry.media;
      final pictures = entry.pictures;
      final session = sessionId;
      final mediaCard = media == null || session == null ? null : MediaCard(meta: media, sessionId: session);
      final pictureGrid = pictures.isEmpty || session == null
          ? null
          : CompanionPictures(sessionId: session, pictures: pictures);
      if (mediaCard == null && pictureGrid == null) {
        return Padding(padding: EdgeInsets.only(top: first ? 0 : 10), child: line);
      }
      return Padding(
        padding: EdgeInsets.only(top: first ? 0 : 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            line,
            if (mediaCard != null)
              Padding(
                padding: const EdgeInsets.only(top: 8, left: 22),
                child: mediaCard,
              ),
            if (pictureGrid != null)
              Padding(
                padding: const EdgeInsets.only(top: 8, left: 22),
                child: Align(alignment: Alignment.centerLeft, child: pictureGrid),
              ),
          ],
        ),
      );
    }
    final her = entry.speaker == CompanionLogSpeaker.her;
    final who = her ? (entry.who ?? name) : l10n.companionLogYou;
    final tone = her ? (entry.tone ?? herTone) : youTone;
    return Padding(
      padding: EdgeInsets.only(top: gap),
      child: Semantics(
        label: '$who：${entry.text}',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (named)
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text(
                  who,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: tone,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            SelectableText(
              entry.text,
              style: theme.textTheme.bodyLarge?.copyWith(
                height: 1.65,
                color: her ? theme.colorScheme.onSurface : theme.colorScheme.onSurface.withValues(alpha: 0.78),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pictures a tool result carries besides the media plugin's metadata: image
/// blocks (`read_image`) and image files `present` declared. Tap to open the
/// viewer, long-press to save or share; the log and the room's bubble share it.
class CompanionPictures extends ConsumerWidget {
  const CompanionPictures({super.key, required this.sessionId, required this.pictures, this.size = 116});

  final String sessionId;
  final List<CompanionLogPicture> pictures;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cwd = _sessionCwd(ref);
    final local = ref.read(artifactFilesProvider).isLocal;
    final paths = [
      for (final picture in pictures)
        if (picture.path case final raw?) workspaceImagePath(raw, cwd: cwd, local: local),
    ];
    // Files in the order they were given; an image block has no path.
    var file = 0;
    final resolved = [
      for (final picture in pictures)
        if (picture.path == null) null else paths[file++],
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (i, picture) in pictures.indexed)
          SizedBox(
            width: size,
            height: size,
            child: _CompanionPictureTile(
              sessionId: sessionId,
              picture: picture,
              path: resolved[i],
              filePaths: paths,
              size: size,
            ),
          ),
      ],
    );
  }

  /// The working directory `present` names files relative to, from the
  /// session's header or list entry; null: the path stays as written.
  String? _sessionCwd(WidgetRef ref) {
    final chat = chatProvider(sessionId);
    if (ref.exists(chat)) {
      final cwd = ref.read(chat.notifier).header?.cwd;
      if (cwd != null) return cwd;
    }
    if (!ref.exists(sessionsProvider)) return null;
    return ref.read(sessionsProvider).value?.where((s) => s.sessionId == sessionId).firstOrNull?.cwd;
  }
}

class _CompanionPictureTile extends ConsumerWidget {
  const _CompanionPictureTile({
    required this.sessionId,
    required this.picture,
    required this.path,
    required this.filePaths,
    required this.size,
  });

  final String sessionId;
  final CompanionLogPicture picture;

  /// [CompanionLogPicture.path] made absolute for this session; an image block
  /// has none.
  final String? path;
  final List<String> filePaths;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dsh = DshColors.of(context);
    final attachment = picture.attachment;
    final file = path;
    Uint8List? bytes;
    ImageProvider? image;
    if (attachment != null) {
      final loaded = ref.watch(sessionImageProvider((sessionId, attachment))).value;
      if (loaded != null && loaded.length <= maxThumbnailBytes) {
        bytes = loaded;
        image = MemoryImage(loaded);
      }
    } else if (file != null) {
      image = ref.watch(artifactThumbnailProvider((sessionId, file))).value;
    }

    void open(ImageProvider provider) {
      if (file != null) {
        final gallery = [
          for (final file in filePaths) Artifact(path: file, origin: ArtifactOrigin.linked, turn: 0),
        ];
        final initial = filePaths.indexOf(file);
        Navigator.of(context).push(
          ArtifactPreviewPage.route(
            sessionId: sessionId,
            artifact: Artifact(path: file, origin: ArtifactOrigin.linked, turn: 0),
            gallery: gallery.isEmpty ? null : gallery,
            initial: initial < 0 ? 0 : initial,
          ),
        );
        return;
      }
      Navigator.of(context).push(ImageViewerPage.route(title: picture.name, image: provider));
    }

    Future<Uint8List> load(ImageProvider provider) async {
      final cached = bytes;
      if (cached != null) return cached;
      return imageProviderBytes(provider);
    }

    final placeholder = Center(child: Icon(AppIcons.image, size: 24, color: dsh.textTertiary));
    final loaded = image;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final pixels = (size * dpr).ceil().clamp(1, 1024);
    return Semantics(
      image: true,
      label: picture.name,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ColoredBox(
          color: dsh.codeWellHeader,
          child: loaded == null
              ? placeholder
              : Image(
                  image: ResizeImage(
                    loaded,
                    width: pixels,
                    height: pixels,
                    policy: ResizeImagePolicy.fit,
                    allowUpscaling: false,
                  ),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => placeholder,
                  frameBuilder: (context, child, frame, synchronous) {
                    if (frame == null && !synchronous) return placeholder;
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => open(loaded),
                      onLongPress: () => unawaited(
                        showImageActions(context, image: loaded, load: () => load(loaded), name: picture.name),
                      ),
                      child: child,
                    );
                  },
                ),
        ),
      ),
    );
  }
}

/// The log rising over the room, and sinking away again.
class CompanionLogTransition extends StatelessWidget {
  const CompanionLogTransition({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: AppMotion.of(context, AppMotion.standard),
    switchInCurve: AppMotion.enter,
    switchOutCurve: AppMotion.exit,
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.025), end: Offset.zero).animate(animation),
        child: child,
      ),
    ),
    child: child ?? const SizedBox.shrink(key: ValueKey('no-log')),
  );
}
