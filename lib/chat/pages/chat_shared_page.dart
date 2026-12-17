import 'package:cached_network_image/cached_network_image.dart';
import '../config/chat_capabilities.dart';
import 'package:flutter/material.dart';

import '../config/chat_attachment.dart';
import '../config/chat_config.dart';
import '../config/chat_theme.dart';
import '../config/chat_theme_provider.dart';
import '../handlers/file_download_handler.dart';
import '../models.dart';
import '../resolvers/image_resolver.dart';
import '../services/chat_localizations.dart';
import '../services/chat_reactive_adapter.dart';
import '../services/chat_service.dart';
import '../widgets/user_code_label.dart';
import 'video_player_page.dart';

/// Which tab [ChatSharedPage] opens on.
enum ChatSharedTab { media, files, members }

/// Everything shared in a room, Telegram style: a header with the room and
/// its size, then Media (grid), Files (list) and Members.
///
/// Media and Files are read from the room's loaded history - the same cache
/// the message list shows - so nothing is fetched twice; "Load older" pages
/// further back through the same history call the room uses.
class ChatSharedPage extends StatefulWidget {
  const ChatSharedPage({
    super.key,
    required this.channelId,
    required this.channelName,
    required this.adapter,
    required this.config,
    this.initialTab = ChatSharedTab.media,
  });

  final String channelId;
  final String channelName;
  final ChatReactiveAdapter adapter;
  final ChatConfig config;
  final ChatSharedTab initialTab;

  @override
  State<ChatSharedPage> createState() => _ChatSharedPageState();
}

class _ChatSharedPageState extends State<ChatSharedPage> {
  late final ChatService _service = widget.adapter.chatService;
  late final Future<List<ChatMember>> _members =
      widget.config.membersProvider?.call() ?? Future.value(const []);
  late final _resolver = RealImageResolver(
    chatService: _service,
    chatConfig: widget.config,
  );
  late final _downloads = FileDownloadHandler(
    logger: widget.config.logger,
    config: widget.config,
    onError: (_, message) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message, style: const TextStyle(color: Colors.white)),
          backgroundColor: const Color(0xFF323232),
        ),
      );
    },
    onFileDownloaded: (fileName, filePath) async => true,
  );
  bool _loading = false;
  bool _exhausted = false;

  String _t(String key) => ChatLocalizations.text(context, key);

  Future<void> _loadOlder() async {
    final cache = _service.getMessagesCache();
    if (_loading || cache.isEmpty) return;
    setState(() => _loading = true);
    try {
      final older = await _service.getMessages(
        channelId: widget.channelId,
        limit: 50,
        getMessageOpt: GetMessageOpt.lt,
        optMessageId: cache.first.id,
      );
      _exhausted = older.isEmpty;
    } catch (e) {
      widget.config.logger.e('Loading older messages failed', error: e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.adapter.currentTheme;
    final showMembers = ChatCapabilities.current.value.membersTab;
    // The flexible-space background fills the area *behind* the toolbar (and its
    // automatic back button), so the header must leave room for the status bar
    // plus the toolbar. Size the app bar to the device inset so the avatar never
    // slides up under the back arrow on notched phones.
    final topInset = MediaQuery.of(context).padding.top;
    return ChatThemeProvider(
      theme: theme,
      child: DefaultTabController(
        length: showMembers ? 3 : 2,
        initialIndex: widget.initialTab.index.clamp(0, showMembers ? 2 : 1),
        child: Scaffold(
          backgroundColor: const Color(0xFFF6F7F9),
          body: NestedScrollView(
            headerSliverBuilder: (context, _) => [
              SliverAppBar(
                pinned: true,
                expandedHeight: topInset + 208,
                backgroundColor: theme.primaryColor,
                foregroundColor: Colors.white,
                flexibleSpace: FlexibleSpaceBar(
                  background: _Header(
                    name: widget.channelName,
                    theme: theme,
                    members: _members,
                  ),
                ),
                bottom: TabBar(
                  indicatorColor: Colors.white,
                  indicatorWeight: 3,
                  labelColor: Colors.white,
                  unselectedLabelColor: Colors.white70,
                  labelStyle: const TextStyle(fontWeight: FontWeight.normal),
                  tabs: [
                    Tab(text: _t('media')),
                    Tab(text: _t('files')),
                    if (showMembers) Tab(text: _t('members')),
                  ],
                ),
              ),
            ],
            body: StreamBuilder<List<Message>>(
              stream: widget.adapter.messagesStream,
              initialData: widget.adapter.currentMessages,
              builder: (context, snap) {
                final shared = _Shared.of(snap.data ?? const []);
                return TabBarView(
                  children: [
                    _mediaTab(shared.media),
                    _filesTab(shared.files),
                    if (showMembers) _membersTab(),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _loadOlderButton() => _exhausted
      ? const SizedBox(height: 24)
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Center(
            child: _loading
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : TextButton.icon(
                    onPressed: _loadOlder,
                    icon: const Icon(Icons.history_rounded, size: 18),
                    label: Text(_t('loadOlder')),
                  ),
          ),
        );

  Widget _empty(IconData icon, String key) => ListView(
    children: [
      const SizedBox(height: 72),
      Icon(icon, size: 56, color: Colors.black26),
      const SizedBox(height: 12),
      Center(
        child: Text(_t(key), style: const TextStyle(color: Colors.black45)),
      ),
      _loadOlderButton(),
    ],
  );

  Widget _mediaTab(List<_Item> items) {
    if (items.isEmpty) return _empty(Icons.photo_library_outlined, 'noMedia');
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(2),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
            ),
            itemCount: items.length,
            itemBuilder: (context, i) => _mediaTile(context, items[i]),
          ),
        ),
        SliverToBoxAdapter(child: _loadOlderButton()),
      ],
    );
  }

  /// Save one shared photo/video to the device - the same path the Files tab
  /// uses, so one download implementation serves both tabs.
  ///
  /// This is the save button, so it only writes the file; tapping the tile
  /// itself is what opens it.
  Future<void> _download(_Item item) async {
    await _downloads.downloadFileWithSystemFallback(
      item.m,
      item.a,
      item.a['type'] as String? ?? (item.isVideo ? 'video' : 'image'),
      openAfterDownload: false,
    );
  }

  Widget _mediaTile(BuildContext context, _Item item) {
    final thumb = item.isVideo ? item.a['thumb_url'] as String? : item.url;
    return GestureDetector(
      onTap: () => item.isVideo
          ? Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ChatThemeProvider(
                  theme: widget.adapter.currentTheme,
                  child: VideoPlayerPage(
                    videoUrl: item.url,
                    thumbnailUrl: thumb,
                    title: item.name,
                    logger: widget.config.logger,
                    chatConfig: widget.config,
                  ),
                ),
              ),
            )
          : _resolver.showImageViewer(context, item.m, imageUrl: item.url),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(color: Colors.black12),
          if (thumb != null && thumb.isNotEmpty)
            CachedNetworkImage(
              imageUrl: thumb,
              httpHeaders: widget.config.httpAuthHeaders(),
              fit: BoxFit.cover,
              errorWidget: (_, _, _) => const Icon(
                Icons.broken_image_outlined,
                color: Colors.black26,
              ),
            ),
          if (item.isVideo)
            const Center(
              child: CircleAvatar(
                radius: 18,
                backgroundColor: Colors.black45,
                child: Icon(Icons.play_arrow_rounded, color: Colors.white),
              ),
            ),
          // Save, without having to open the photo first. Tapping the tile
          // still opens it full screen; this is the second thing people want
          // from a media grid, and it was only reachable inside the viewer.
          Positioned(
            top: 4,
            right: 4,
            child: GestureDetector(
              onTap: () => _download(item),
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: const BoxDecoration(
                  color: Colors.black54,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.download_rounded,
                  size: 16,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filesTab(List<_Item> items) {
    if (items.isEmpty) return _empty(Icons.folder_open_outlined, 'noFiles');
    final primary = widget.adapter.currentTheme.primaryColor;
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: items.length + 1,
      separatorBuilder: (_, i) => i < items.length - 1
          ? const Divider(height: 1, indent: 72)
          : const SizedBox.shrink(),
      itemBuilder: (context, i) {
        if (i == items.length) return _loadOlderButton();
        final item = items[i];
        return ListTile(
          tileColor: Colors.white,
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(item.icon, color: primary),
          ),
          title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            [item.size, item.date].where((s) => s.isNotEmpty).join(' · '),
            style: const TextStyle(fontSize: 12, color: Colors.black45),
          ),
          trailing: Icon(Icons.download_rounded, color: primary),
          // Tapping the row downloads the file if needed, then opens it.
          onTap: () => _downloads.downloadFileWithSystemFallback(
            item.m,
            item.a,
            item.a['type'] as String? ?? 'file',
            openAfterDownload: true,
          ),
        );
      },
    );
  }

  /// The class a chat code is keyed by ("admin-2748" -> "Admin"), as a last
  /// resort when the host sent no name or role for that member.
  static String _classOf(String code) {
    final i = code.indexOf('-');
    final cls = i > 0 ? code.substring(0, i) : code;
    if (cls.isEmpty) return code;
    return cls[0].toUpperCase() + cls.substring(1);
  }

  Widget _membersTab() {
    final primary = widget.adapter.currentTheme.primaryColor;
    final me = _service.getCachedUserCode();
    return FutureBuilder<List<ChatMember>>(
      future: _members,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final list = snap.data ?? const [];
        if (list.isEmpty) {
          return _empty(Icons.group_outlined, 'noMembers');
        }
        return ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: list.length,
          separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
          itemBuilder: (context, i) {
            final m = list[i];
            // The person first: the chat name is what a reader recognises,
            // with their role underneath. The raw code names nobody, so it
            // only surfaces when there is nothing better to say.
            final cls = _classOf(m.id);
            final label = (m.name?.isNotEmpty ?? false) ? m.name! : cls;
            // The official code is what the host knows them by; the chat id
            // only when the roster sent no code.
            final code = (m.code?.isNotEmpty ?? false) ? m.code! : m.id;
            var sub = (m.role?.isNotEmpty ?? false) ? m.role! : cls;
            // The code now rides under the name, so a subtitle that would
            // only repeat it is dropped rather than printed twice.
            if (sub == label) sub = '';
            final showCode = UserCodeLabel.visible(code, label);
            return ListTile(
              tileColor: Colors.white,
              leading: _Avatar(label: label, color: primary),
              title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // The code under the name: two people can share a name, and
                  // the roster is where you tell them apart.
                  if (showCode)
                    UserCodeLabel(code: code, name: label, fontSize: 11),
                  if (sub.isNotEmpty)
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                ],
              ),
              trailing: (m.id == me || code == me)
                  ? Chip(
                      label: Text(_t('you')),
                      visualDensity: VisualDensity.compact,
                      side: BorderSide.none,
                      backgroundColor: primary.withValues(alpha: 0.1),
                      labelStyle: TextStyle(color: primary, fontSize: 12),
                    )
                  : null,
            );
          },
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.name,
    required this.theme,
    required this.members,
  });

  final String name;
  final ChatTheme theme;
  final Future<List<ChatMember>> members;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          theme.primaryColor,
          Color.lerp(theme.primaryColor, Colors.black, 0.25)!,
        ],
      ),
    ),
    // Clear the status bar + toolbar so the avatar sits below the back button.
    padding: EdgeInsets.fromLTRB(
      20,
      MediaQuery.of(context).padding.top + kToolbarHeight + 12,
      20,
      16,
    ),
    child: Row(
      children: [
        _Avatar(
          label: name,
          color: Colors.white,
          size: 60,
          onPrimary: theme.primaryColor,
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.normal,
                ),
              ),
              const SizedBox(height: 4),
              FutureBuilder<List<ChatMember>>(
                future: members,
                builder: (context, snap) => Text(
                  snap.hasData && snap.data!.isNotEmpty
                      ? '${snap.data!.length} ${ChatLocalizations.text(context, 'members').toLowerCase()}'
                      : '',
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Initials in a tinted circle.
class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.label,
    required this.color,
    this.size = 44,
    this.onPrimary,
  });

  final String label;
  final Color color;
  final double size;
  final Color? onPrimary;

  @override
  Widget build(BuildContext context) {
    final words = label
        .trim()
        .split(RegExp(r'[\s_-]+'))
        .where((w) => w.isNotEmpty);
    final initials = words
        .take(2)
        .map((w) => w.characters.first.toUpperCase())
        .join();
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: onPrimary == null
          ? color.withValues(alpha: 0.12)
          : color,
      child: Text(
        initials.isEmpty ? '#' : initials,
        style: TextStyle(
          color: onPrimary ?? color,
          fontWeight: FontWeight.normal,
          fontSize: size * 0.36,
        ),
      ),
    );
  }
}

/// One shared attachment and the message it came with.
class _Item {
  _Item(this.m, this.a);

  final Message m;
  final Map<String, dynamic> a;

  String get _type => (a['type'] as String? ?? '').toLowerCase();
  String get _mime => (a['mime_type'] as String? ?? '').toLowerCase();

  bool get isVideo => _type == 'video' || _mime.startsWith('video/');
  bool get isMedia => isVideo || _type == 'image' || _mime.startsWith('image/');
  bool get isFile => !isMedia && (a['asset_url'] ?? a['image_url']) != null;

  String get url => (a['image_url'] ?? a['asset_url'] ?? '') as String;
  String get name => attachmentName(a);

  IconData get icon {
    if (_type == 'voicerecording' ||
        _type == 'audio' ||
        _mime.startsWith('audio/')) {
      return Icons.mic_rounded;
    }
    if (_mime.contains('pdf')) return Icons.picture_as_pdf_rounded;
    if (_mime.contains('sheet') ||
        _mime.contains('excel') ||
        _mime.contains('csv')) {
      return Icons.table_chart_rounded;
    }
    return Icons.insert_drive_file_rounded;
  }

  String get size {
    final b = int.tryParse('${a['file_size'] ?? ''}');
    if (b == null) return '';
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
    return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  String get date {
    final d = DateTime.tryParse(m.createdAt ?? '')?.toLocal();
    if (d == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }
}

/// A room's attachments split into media and files, newest first.
class _Shared {
  _Shared(this.media, this.files);

  final List<_Item> media;
  final List<_Item> files;

  factory _Shared.of(List<Message> messages) {
    final media = <_Item>[], files = <_Item>[];
    for (final m in messages.reversed) {
      if (m.isDeleted || m.isSending) continue;
      for (final a in m.attachments ?? const <Map<String, dynamic>>[]) {
        final item = _Item(m, a);
        if (item.isMedia) {
          media.add(item);
        } else if (item.isFile) {
          files.add(item);
        }
      }
    }
    return _Shared(media, files);
  }
}
