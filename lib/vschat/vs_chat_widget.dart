import 'package:flutter/material.dart';

import '../chat/config/chat_capabilities.dart';
import '../chat/context_card.dart';
import '../chat/widgets/chat_context_card_view.dart';
import 'topic_icon.dart';
import 'vs_chat.dart';
import 'vs_chat_inbox.dart';

/// How a new chat is started from [VSChatWidget].
enum VSChatMode {
  /// "New chat" lists the topics the host offers this user (by role) that
  /// are about nothing specific - General, "System issue"... A topic may ask
  /// one optional question first; the answer opens the room as its first
  /// message. A chat about a THING (a parcel, a payout) starts from that
  /// thing's own chat icon ([VSChatButton]), which knows its id.
  topics,

  /// Click to chat: "New chat" opens [VSChatWidget.topic] straight away
  /// (after the Yes/No) - a support line, a helpdesk, an AI assistant.
  direct,
}

/// The whole chat entry point - drop it in a route, a tab or a drawer.
///
/// ```dart
/// const VSChatWidget();                                          // drill-down
/// const VSChatWidget(mode: VSChatMode.direct, topic: 'general'); // one tap
/// ```
///
/// With [showConversations] (the default) it lists the rooms the user is
/// in, newest first, searchable, with a "New chat" button; without it, it
/// is just the way to start one.
class VSChatWidget extends StatefulWidget {
  const VSChatWidget({
    super.key,
    this.mode = VSChatMode.topics,
    this.topic,
    this.subjectId,
    this.showConversations = true,
    this.showAppBar = true,
    this.title,
    this.presentation,
    this.initialChannel,
  }) : assert(
         mode != VSChatMode.direct || topic != null,
         'VSChatMode.direct needs a topic',
       );

  final VSChatMode mode;

  /// The topic (and optional subject) [VSChatMode.direct] opens.
  final String? topic;
  final String? subjectId;

  /// Opens the conversation list already scoped to this channel's chip — a
  /// topic/channel code (e.g. `'partnership'`), a channel display name, 'all'
  /// or 'unread'. Overrides [VSChatOptions.defaultChannel] for this open only;
  /// the user can switch chips afterwards. Null keeps the global default.
  final String? initialChannel;

  final bool showConversations;
  final bool showAppBar;

  /// The app bar title; the `title` text by default.
  final String? title;

  /// Overrides [VSChatOptions.presentation] for rooms opened from here.
  final VSChatPresentation? presentation;

  @override
  State<VSChatWidget> createState() => _VSChatWidgetState();
}

class _VSChatWidgetState extends State<VSChatWidget> {
  late Future<List<Map<String, dynamic>>> _rooms = VSChat.conversations();
  String _query = '';

  /// The host's desk topics (a channel's own subject-less inbox), for the
  /// pinned first row of a channel. Empty until loaded or when the host does
  /// not send them - the list then reads exactly as before.
  List<Map<String, dynamic>> _desks = const [];
  /// Whether [_loadDesks] has returned (success or failure). The catalog loads
  /// async, so a wanted [initialChannel] whose channel has no room yet must
  /// wait for this before the opening chip latches - otherwise it falls back
  /// to All on the first paint and never re-resolves.
  bool _desksLoaded = false;

  /// The active channel filter: a topic display name, 'all', or 'unread'.
  /// Resolved ONCE per session from [VSChatOptions.defaultChannel] on the first
  /// paint with data ([_chipInit]); the user's later choice then persists.
  String _chip = 'all';
  bool _chipInit = false;
  /// Unread across the rooms this list can actually show. The server total also
  /// counts rooms the caller cannot list (archived, no longer a member), so a
  /// chip built on it promises rows that are not there.
  int _listedUnread = 0;

  Color get _primary => VSChat.options.theme.primaryColor;

  /// The search field's controller, so the Unread button — which now shares the
  /// search row — can clear an in-progress search when it switches to the unread
  /// view; otherwise the typed query would keep overriding the chip filter.
  final TextEditingController _searchCtl = TextEditingController();

  @override
  void dispose() {
    VSChatInbox.listStale.removeListener(_onListStale);
    _searchCtl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // Covers a user whose chat identity appeared after app start, and makes
    // each row's unread pill true on arrival: a socket that died reconnects,
    // a live one re-pulls the counts.
    VSChatInbox.refresh();
    VSChatInbox.listStale.addListener(_onListStale);
    _loadDesks();
  }

  /// A desk is a topic that routes to itself and is about no subject: the
  /// channel's own inbox ("General"), pinned above its parcel inboxes.
  Future<void> _loadDesks() async {
    try {
      final t = await VSChat.topics();
      if (!mounted) return;
      setState(() {
        _desks = t
            .where((d) =>
                d['subject_type'] == null &&
                '${d['routes_to'] ?? d['topic']}' == '${d['topic']}')
            .toList();
        _desksLoaded = true;
      });
    } catch (_) {
      // The pinned row is an extra; the list stands without it. Still mark the
      // catalog "loaded" so an initialChannel waiting on it does not hang on All.
      if (mounted) setState(() => _desksLoaded = true);
    }
  }

  /// A room was deleted on the server, or the app resumed: the list may be stale.
  void _onListStale() {
    if (mounted && widget.showConversations) _reload();
  }

  Future<void> _reload() async {
    // A block, not an arrow: an arrow returns the assigned Future, and
    // setState throws on a callback that returns a Future.
    setState(() {
      _rooms = VSChat.conversations();
    });
    _loadDesks();
    final rows = await _rooms;
    VSChatInbox.reconcile(rows.map((r) => '${r['channel_id']}'));
  }

  Future<void> _newChat() async {
    if (widget.mode == VSChatMode.direct) {
      await VSChat.start(
        context,
        topic: widget.topic!,
        subjectId: widget.subjectId,
        presentation: widget.presentation,
      );
    } else {
      /* The host offers this user's topics - always the one everyone has
         (General), plus any configured for their role. ONE topic is not a
         choice, so it opens directly; a list appears only when there are two
         or more to choose between. */
      final topics = await VSChat.topics();
      if (!mounted) return;
      if (topics.length == 1) {
        await VSChatTopicsView.open(
          context,
          topics.first,
          presentation: widget.presentation,
        );
      } else {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => VSChatTopicsPage(
              presentation: widget.presentation,
              topics: topics,
            ),
          ),
        );
      }
    }
    if (mounted && widget.showConversations) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final body = !widget.showConversations
        ? (widget.mode == VSChatMode.topics
              ? VSChatTopicsView(presentation: widget.presentation)
              : _StartCard(onStart: _newChat, color: _primary))
        : _conversations();

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: widget.showAppBar
          ? AppBar(
              title: Text(widget.title ?? VSChat.t('title')),
              backgroundColor: _primary,
              foregroundColor: Colors.white,
              elevation: 0,
            )
          : null,
      floatingActionButton: widget.showConversations
          ? FloatingActionButton.extended(
              onPressed: _newChat,
              backgroundColor: _primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_comment_rounded),
              label: Text(VSChat.t('newChat')),
            )
          : null,
      // "New chat" rides the right edge of the reading column on a tablet, so
      // it stays beside the content instead of stranded in the far corner; on a
      // phone this is the ordinary bottom-right endFloat.
      floatingActionButtonLocation:
          const _ColumnEndFabLocation(_kChatColumnMaxWidth),
      // Hold the inbox to a centered reading column on a wide screen so it does
      // not stretch edge to edge and read as sparse. A phone (narrower than the
      // cap) fills the screen as before.
      body: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth < _kChatColumnMaxWidth
              ? c.maxWidth
              : _kChatColumnMaxWidth;
          return Center(
            child: SizedBox(width: w, height: c.maxHeight, child: body),
          );
        },
      ),
    );
  }

  Widget _conversations() => RefreshIndicator(
        color: _primary,
        onRefresh: _reload,
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _rooms,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final all = snap.data ?? const <Map<String, dynamic>>[];
            // Re-sort and re-filter live as the inbox socket moves counts and
            // last-activity times: a new message floats its room to the top and
            // un-archives it without a reopen.
            return AnimatedBuilder(
              animation: Listenable.merge(
                  [VSChatInbox.counts, VSChatInbox.lastAt, VSChatInbox.total]),
              builder: (context, _) => _list(all),
            );
          },
        ),
      );

  Widget _list(List<Map<String, dynamic>> all) {
    final q = _query.toLowerCase();
    _listedUnread = all
        .where((r) => !_roomHidden(r))
        .fold<int>(0, (n, r) => n + VSChatInbox.countOf('${r['channel_id']}'));
    // Searching overrides the chips: search the whole set, newest first.
    if (q.isNotEmpty) {
      final rows = all.where((r) => _searchText(r).contains(q)).toList()
        ..sort((a, b) => _lastAtOf(b).compareTo(_lastAtOf(a)));
      return ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          _searchRow(),
          if (rows.isEmpty) _filteredEmpty(VSChat.t('noMatches')),
          for (final r in rows) _roomTile(r),
        ],
      );
    }
    // The visible universe: everything host policy has not archived/resolved.
    final base = all.where((r) => !_roomHidden(r)).toList();
    // The opening filter is the host's default, resolved once against the
    // channels present AND the host's channel catalog ([_desks]) - so a
    // channel with no room yet (e.g. "Chat with us" -> Partnership) still
    // selects. The catalog loads async, so when a specific channel is wanted
    // but not yet resolvable, wait for [_desksLoaded] before latching rather
    // than falling back to All on the first paint.
    if (!_chipInit) {
      final resolved = _resolveDefault(base, widget.initialChannel);
      final want = (widget.initialChannel ?? VSChat.options.defaultChannel ?? '')
          .toLowerCase()
          .trim();
      final wantsChannel = want.isNotEmpty && want != 'all' && want != 'unread';
      if (resolved != 'all' || !wantsChannel || _desksLoaded) {
        _chip = resolved;
        _chipInit = true;
      }
    }
    // Channels come from the topics actually present; the active filter falls
    // back to All when its channel has no visible rooms left.
    final topics = _topicOrder(base);
    final active =
        (_chip != 'all' && _chip != 'unread' && !topics.contains(_chip))
        ? 'all'
        : _chip;
    var rows = base;
    if (active == 'unread') {
      rows = base
          .where((r) => VSChatInbox.countOf('${r['channel_id']}') > 0)
          .toList();
    } else if (active != 'all') {
      rows = base.where((r) => _channelOf(r) == active).toList();
    }
    rows = rows.toList()..sort((a, b) => _lastAtOf(b).compareTo(_lastAtOf(a)));
    // Inside a channel, its own inbox (General) is pinned first. When the room
    // does not exist yet a stand-in row opens it on tap.
    Map<String, dynamic>? desk;
    if (active != 'all' && active != 'unread') {
      for (final d in _desks) {
        if ('${d['name']}' == active) {
          desk = d;
          break;
        }
      }
    }
    var deskRoomExists = false;
    if (desk != null) {
      final i = rows.indexWhere(
          (r) => '${r['topic_code'] ?? r['channel_type']}' == '${desk!['topic']}');
      if (i >= 0) {
        deskRoomExists = true;
        rows.insert(0, rows.removeAt(i));
      }
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        _searchRow(),
        if (all.isEmpty)
          /* No button here: the floating "New chat" is always on this screen, so a
             second one in the empty state was a duplicate. */
          _Empty(
            icon: Icons.forum_outlined,
            text: VSChat.t('noConversations'),
            color: _primary,
          ),
        if (topics.length >= 2 && ChatCapabilities.current.value.topics)
          _filterBar(topics, active, base),
        if (desk != null && !deskRoomExists) _deskTile(desk),
        if (rows.isEmpty && desk == null && all.isNotEmpty)
          _filteredEmpty(VSChat.t('noConversations')),
        if (active == 'all' && VSChat.options.allView == 'channels')
          ..._channelRows(rows, topics)
        else if (active == 'all')
          ..._flat(rows, topics)
        else
          for (final r in rows) _roomTile(r),
      ],
    );
  }

  /// The All tab as one list: an inbox reads "Channel: Inbox" (see [_roomTile]),
  /// and a channel that has no inbox yet reads just "Channel" and opens its
  /// desk on tap. Channels follow the host's order; inside one, the pinned
  /// General comes first, then the rest newest-first.
  List<Widget> _flat(List<Map<String, dynamic>> rows, List<String> order) {
    final by = <String, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      by.putIfAbsent(_channelOf(r), () => []).add(r);
    }
    final names = <String>[...order];
    final deskOf = <String, Map<String, dynamic>>{};
    for (final d in _desks) {
      final n = '${d['name']}';
      deskOf[n] = d;
      if (!names.contains(n)) names.add(n);
    }
    final out = <Widget>[];
    for (final ch in names) {
      final list = by[ch];
      if (list != null && list.isNotEmpty) {
        list.sort((a, b) {
          final da = _isDeskRoom(a) ? 0 : 1, db = _isDeskRoom(b) ? 0 : 1;
          return da != db ? da - db : _lastAtOf(b).compareTo(_lastAtOf(a));
        });
        for (final r in list) {
          out.add(_roomTile(r));
        }
      } else if (deskOf[ch] != null) {
        out.add(_deskTile(deskOf[ch]!, title: ch));
      }
    }
    // Rooms the host puts in no channel (their topic was deleted) still show
    // under All, after the channels.
    for (final r in by['']  ?? const <Map<String, dynamic>>[]) {
      out.add(_roomTile(r));
    }
    return out;
  }

  /// A channel's own inbox: the room of the channel's root topic, about no
  /// subject (Customer Service > General). It leads its channel.
  bool _isDeskRoom(Map<String, dynamic> r) =>
      !_isSubject(r) &&
      '${r['topic_code'] ?? ''}'.isNotEmpty &&
      '${r['topic_code']}' == '${r['channel_code'] ?? ''}';

  /// The All tab as a channel list: one row per channel (host order), its
  /// unread total, and the newest time; a tap opens that channel's inboxes.
  List<Widget> _channelRows(List<Map<String, dynamic>> rows, List<String> order) {
    final by = <String, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      by.putIfAbsent(_channelOf(r), () => []).add(r);
    }
    final out = <Widget>[];
    for (final ch in order) {
      final list = by[ch];
      if (list == null || list.isEmpty) continue;
      final unread = list.fold<int>(
          0, (n, r) => n + VSChatInbox.countOf('${r['channel_id']}'));
      final first = list.first;
      out.add(Material(
        color: Colors.white,
        child: InkWell(
          onTap: () => setState(() => _chip = ch),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                VSChatAvatar(
                  label: ch,
                  color: _primary,
                  size: 52,
                  // The channel's own icon (set on the host's Chat Topics page),
                  // else the first room's.
                  iconRender: (first['channel_icon_render'] ?? first['icon_render'])
                          is Map
                      ? ((first['channel_icon_render'] ?? first['icon_render'])
                              as Map)
                          .cast<String, dynamic>()
                      : null,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    ch,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.normal,
                      color: Color(0xFF14171C),
                    ),
                  ),
                ),
                if (unread > 0)
                  Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                    decoration: BoxDecoration(
                      color: _primary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text('$unread',
                        style:
                            const TextStyle(fontSize: 11, color: Colors.white)),
                  ),
                const Icon(Icons.chevron_right_rounded, color: Colors.black38),
              ],
            ),
          ),
        ),
      ));
    }
    return out;
  }

  /// The channel's own inbox before its room exists: same look as a row, and a
  /// tap opens (creates) it through the ordinary start path.
  Widget _deskTile(Map<String, dynamic> d, {String? title}) {
    final name = title ?? '${d['inbox_label'] ?? d['name']}';
    return Material(
      color: Colors.white,
      child: InkWell(
        onTap: () async {
          await VSChat.start(
            context,
            topic: '${d['topic']}',
            presentation: widget.presentation,
          );
          if (mounted) _reload();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              VSChatAvatar(
                label: name,
                color: _primary,
                size: 52,
                iconRender: d['icon_render'] is Map
                    ? (d['icon_render'] as Map).cast<String, dynamic>()
                    : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.normal,
                    color: Color(0xFF14171C),
                  ),
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.black38),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filteredEmpty(String text) => Padding(
    padding: const EdgeInsets.all(28),
    child: Center(
      child: Text(text, style: const TextStyle(color: Colors.black54)),
    ),
  );

  /// Topic names present in [base], ordered by the topic's sort_order then name.
  List<String> _topicOrder(List<Map<String, dynamic>> base) {
    final sort = <String, int>{};
    // Topic names the backend keeps out of the filter chips (by role/plan).
    // The rooms stay in `base`, so those conversations still show under "All" —
    // only the dedicated chip is suppressed.
    final hidden = ChatCapabilities.current.value.hiddenTopics
        .map((t) => t.toLowerCase().trim())
        .toSet();
    bool isHidden(Map<String, dynamic> r, String name) {
      // Match the stable topic CODE first (language-proof), then the display
      // name as a fallback — so the backend can hide by either.
      final code = (r['topic_code'] ?? r['channel_type'] ?? '').toString().toLowerCase().trim();
      return (code.isNotEmpty && hidden.contains(code)) ||
          hidden.contains(name.toLowerCase().trim());
    }

    for (final r in base) {
      final nm = _channelOf(r);
      if (nm.isNotEmpty && !isHidden(r, nm)) {
        sort.putIfAbsent(nm, () =>
            ((r['channel_sort'] ?? r['topic_sort']) as num?)?.toInt() ?? 9999);
      }
    }
    // The backend's own channel list, rooms or not: a channel the operator set
    // up shows as a chip even before its first conversation.
    for (final d in _desks) {
      final nm = '${d['name'] ?? ''}';
      if (nm.isNotEmpty) {
        sort.putIfAbsent(nm, () => (d['sort_order'] as num?)?.toInt() ?? 9999);
      }
    }
    return sort.keys.toList()..sort((a, b) {
      final s = sort[a]!.compareTo(sort[b]!);
      return s != 0 ? s : a.compareTo(b);
    });
  }

  /// Choosing a channel. A channel that can only ever hold ONE inbox (the host
  /// gave its desk no inbox label) with exactly one room opens that room
  /// directly - a list of one is a wasted tap. A channel that can hold many
  /// keeps its list, so the same tap never behaves differently as it grows.
  Future<void> _pick(String e, List<Map<String, dynamic>> base) async {
    setState(() => _chip = e);
    if (e == 'all' || e == 'unread') return;
    final single = _desks.any((d) => '${d['name']}' == e && d['inbox_label'] == null);
    final rooms = base.where((r) => _channelOf(r) == e).toList();
    if (!single || rooms.length != 1) return;
    await VSChat.reopen(
      context,
      rooms.first['channel_id'].toString(),
      presentation: widget.presentation,
    );
    if (mounted) _reload();
  }

  /// The filter bar: inline channel tabs, All first and then the channels in
  /// their sort order, capped at [_kMaxPills] so the strip never crowds a
  /// phone's width. Past the cap the last slot becomes a dropdown holding the
  /// rest — and it names the active channel while one of them is picked, so
  /// the current filter is never hidden behind "More". The global "Unread · N"
  /// toggle is the last tab in the strip — it filters the same list the other
  /// tabs do, so it belongs among them rather than standing apart.
  Widget _filterBar(List<String> topics, String active, List<Map<String, dynamic>> base) {
    final counts = _roomCounts(base);
    final iconOf = _topicIconRenders(base);
    final entries = <String>['all', ...topics];
    final fits = entries.length <= _kMaxPills;
    final inline = fits ? entries : entries.take(_kMaxPills - 1).toList();
    final overflow = fits ? const <String>[] : entries.sublist(_kMaxPills - 1);
    final inOverflow = overflow.contains(active);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: LayoutBuilder(
        builder: (context, c) {
          // The body is capped to a reading column on a tablet. When we have
          // less than that to work with (a phone), the two or three tabs each
          // take an equal share so the strip fills the width instead of leaving
          // dead space on the right. On a wide screen we keep them at their
          // natural size and centre the group, so they do not stretch into giant
          // pills.
          final stretch = c.maxWidth < _kChatColumnMaxWidth - 24;
          Widget tab(Widget w) => stretch ? Expanded(child: w) : w;

          final tabs = <Widget>[
            for (final e in inline)
              tab(InkWell(
                key: ValueKey('vschat-pill-$e'),
                borderRadius: BorderRadius.circular(18),
                onTap: () => _pick(e, base),
                child: _fpill(
                  e == 'all' ? VSChat.t('all') : e,
                  on: active == e,
                  expand: stretch,
                ),
              )),
            if (overflow.isNotEmpty)
              tab(PopupMenuButton<String>(
                key: const ValueKey('vschat-channels'),
                tooltip: VSChat.t('channels'),
                position: PopupMenuPosition.under,
                offset: const Offset(0, 8),
                color: Colors.white,
                elevation: 10,
                shadowColor: Colors.black.withValues(alpha: 0.28),
                constraints: const BoxConstraints(minWidth: 256, maxWidth: 320),
                menuPadding: const EdgeInsets.symmetric(vertical: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                onSelected: (v) => _pick(v, base),
                itemBuilder: (_) => [
                  _fheader(),
                  for (final t in overflow)
                    _fitem(t, t, counts[t] ?? 0, active == t, iconOf[t]),
                ],
                child: _fpill(
                  inOverflow ? active : VSChat.t('more'),
                  on: inOverflow,
                  trailing: Icons.keyboard_arrow_down_rounded,
                  expand: stretch,
                ),
              )),
          ];

          // Fixed gaps between tabs; the group is centred on a wide screen and
          // left-aligned (but width-filling via Expanded) on a phone.
          final row = <Widget>[];
          for (var i = 0; i < tabs.length; i++) {
            if (i > 0) row.add(const SizedBox(width: 8));
            row.add(tabs[i]);
          }
          return Row(
            mainAxisAlignment:
                stretch ? MainAxisAlignment.start : MainAxisAlignment.center,
            children: row,
          );
        },
      ),
    );
  }

  /// One filter tab: idle is a light-gray pill with a faint border; `on` tints
  /// it with the brand colour. Compact, because several stand side by side.
  ///
  /// CLIENT REQUIREMENT: no bold anywhere in the channel strip or the channel
  /// list - weights are pinned to [FontWeight.normal] on purpose. Selection is
  /// carried by tint, border and colour only. Do not reintroduce w500+ here.
  Widget _fpill(String label,
          {required bool on, IconData? trailing, bool expand = false}) =>
      Container(
        width: expand ? double.infinity : null,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? _primary.withValues(alpha: 0.12) : const Color(0xFFEEF0F2),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: on
                ? _primary.withValues(alpha: 0.5)
                : Colors.black.withValues(alpha: 0.10),
            width: on ? 1 : 0.8,
          ),
        ),
        padding: EdgeInsets.fromLTRB(14, 0, trailing != null ? 9 : 14, 0),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // scaleDown keeps a long channel name from clipping when the tabs
            // share the width equally on a phone.
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.normal,
                    color: on ? _primary : const Color(0xFF14171C),
                  ),
                ),
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 1),
              Icon(trailing, size: 16, color: on ? _primary : const Color(0xFF6B7280)),
            ],
          ],
        ),
      );

  /// The unread count beside the Channels button. Solid brand red with a soft
  /// glow so it is the one thing on the bar that asks to be pressed; while it
  /// IS the active filter it inverts to red-on-white inside a red ring, so the
  /// two states are never confused with each other.
  /// Deliberately NOT a pill: at rest it is a filled brand-gradient button with
  /// a soft glow, so it reads as the one accent action on the bar and never gets
  /// mistaken for a (flat / tinted) filter tab. It keeps the search field's
  /// height and radius so the top row stays tidy. When it IS the active filter
  /// it inverts to an outline — white fill, brand border and content — so "on"
  /// is unmistakable against the gradient resting state.
  Widget _unreadPill(int total, {required bool on}) {
    // Cap the shown count so a large number can never widen the button into the
    // search field beside it: 5000 unread reads as "99+", not a nine-glyph label.
    final shown = total > 99 ? '99+' : '$total';
    final gradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color.lerp(_primary, Colors.white, 0.16)!,
        _primary,
        Color.lerp(_primary, Colors.black, 0.18)!,
      ],
    );
    return Container(
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: on ? null : gradient,
        color: on ? Colors.white : null,
        borderRadius: BorderRadius.circular(18),
        border: on ? Border.all(color: _primary, width: 1.4) : null,
        boxShadow: on
            ? null
            : [
                BoxShadow(
                  color: _primary.withValues(alpha: 0.34),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.mark_chat_unread_rounded,
            size: 15,
            color: on ? _primary : Colors.white,
          ),
          const SizedBox(width: 6),
          Text(
            '${VSChat.t('unread')} · $shown',
            // CLIENT REQUIREMENT: no bold on the inbox — the unread chip label
            // is [FontWeight.normal] like the tabs; emphasis is colour/tint only.
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.normal,
              color: on ? _primary : Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  /// One row in the Channels menu: a check when active, the channel name, and
  /// its room count on the right.
  /// A small section label at the top of the Channels panel, so it reads as a
  /// titled sheet rather than a bare list.
  PopupMenuItem<String> _fheader() => PopupMenuItem<String>(
        enabled: false,
        height: 34,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 2),
        child: Text(
          VSChat.t('channels'),
          // CLIENT REQUIREMENT: no bold — the Channels caption is normal weight;
          // letter-spacing + muted colour carry the "section label" read.
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.normal,
            letterSpacing: 0.4,
            color: Color(0xFF98A2B3),
          ),
        ),
      );

  /// One channel in the premium Channels panel: the channel's own topic icon in
  /// a tinted disc, its name, and a count badge. The active channel's whole row
  /// is washed with the brand tint and capped with a check, so the current
  /// filter is unmistakable even inside the overflow panel.
  ///
  /// CLIENT REQUIREMENT: the label is [FontWeight.normal], like the tabs (see
  /// [_fpill]). Selection is marked by tint, colour and the check only.
  PopupMenuItem<String> _fitem(
    String value,
    String label,
    int count,
    bool sel,
    Map<String, dynamic>? iconRender,
  ) =>
      PopupMenuItem<String>(
        value: value,
        height: 58,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: sel ? _primary.withValues(alpha: 0.10) : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              VSChatAvatar(
                label: label,
                color: _primary,
                size: 36,
                iconRender: iconRender,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.normal,
                    color: sel ? _primary : const Color(0xFF14171C),
                  ),
                ),
              ),
              if (count > 0) ...[
                const SizedBox(width: 10),
                _countBadge(count, sel),
              ],
              if (sel) ...[
                const SizedBox(width: 8),
                Icon(Icons.check_circle_rounded, size: 18, color: _primary),
              ],
            ],
          ),
        ),
      );

  /// The number of conversations in a channel, as a pill — tinted while idle,
  /// solid brand on the active row.
  Widget _countBadge(int count, bool sel) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: sel ? _primary : _primary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          '$count',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.normal,
            color: sel ? Colors.white : _primary,
          ),
        ),
      );

  /// First-seen icon_render per channel display name, so each row in the
  /// Channels panel can show its own topic icon.
  Map<String, Map<String, dynamic>?> _topicIconRenders(
      List<Map<String, dynamic>> base) {
    final m = <String, Map<String, dynamic>?>{};
    for (final r in base) {
      final nm = _channelOf(r);
      if (nm.isEmpty || m.containsKey(nm)) continue;
      m[nm] = r['icon_render'] is Map
          ? (r['icon_render'] as Map).cast<String, dynamic>()
          : null;
    }
    return m;
  }

  /// Rooms per channel display name, for the counts in the Channels menu.
  Map<String, int> _roomCounts(List<Map<String, dynamic>> base) {
    final m = <String, int>{};
    for (final r in base) {
      final nm = _channelOf(r);
      if (nm.isNotEmpty) m[nm] = (m[nm] ?? 0) + 1;
    }
    return m;
  }

  /// The opening filter, resolved once per session from
  /// [VSChatOptions.defaultChannel]. null/'all'/'unread' are taken as-is;
  /// anything else is matched against the channels present — by topic CODE /
  /// channel_type (language-proof) first, then by display name — and resolves
  /// to that channel's display name (the key the filter uses). An unknown value
  /// falls back to 'all', so a stale config never hides the list.
  String _resolveDefault(List<Map<String, dynamic>> base, [String? override]) {
    final want = (override ?? VSChat.options.defaultChannel ?? '').toLowerCase().trim();
    if (want.isEmpty || want == 'all') return 'all';
    if (want == 'unread') return 'unread';
    for (final r in base) {
      final code = (r['topic_code'] ?? r['channel_type'] ?? '').toString().toLowerCase().trim();
      final name = _channelOf(r);
      final chCode = (r['channel_code'] ?? '').toString().toLowerCase().trim();
      if ((code.isNotEmpty && code == want) || (chCode.isNotEmpty && chCode == want) ||
          name.toLowerCase().trim() == want) {
        return name;
      }
    }
    // Not in the user's rooms - try the host's channel catalog ([_desks]), so a
    // channel the operator set up (e.g. the Partnership desk) resolves even
    // before its first conversation. A desk carries its code in `topic` and its
    // label in `name`.
    for (final d in _desks) {
      final code = '${d['topic'] ?? ''}'.toLowerCase().trim();
      final name = '${d['name'] ?? ''}';
      if ((code.isNotEmpty && code == want) ||
          name.toLowerCase().trim() == want) {
        return name;
      }
    }
    return 'all';
  }

  /// The search field, always on screen (it used to appear only past six
  /// rooms, which left the top of a short list bare). A soft filled pill with
  /// no resting border, like the web console's "Search chats" — kept slim, so
  /// standing above the list it costs a row of height rather than a block.
  /// The search row: the field fills the width, and the global Unread toggle
  /// rides its right end (when anything is unread). Unread used to be the last
  /// tab in the filter strip; it sits here now so it is always reachable without
  /// scrolling the chips, as an outline button matched in height and style to
  /// the search field beside it.
  Widget _searchRow() {
    final total = _listedUnread;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
      child: Row(
        children: [
          Expanded(child: _searchField()),
          if (total > 0) ...[
            const SizedBox(width: 8),
            InkWell(
              key: const ValueKey('vschat-unread'),
              borderRadius: BorderRadius.circular(18),
              onTap: () => setState(() {
                // Switching to the unread view clears any search, so the chip
                // actually takes effect (search overrides the chips).
                _searchCtl.clear();
                _query = '';
                _chip = _chip == 'unread' ? 'all' : 'unread';
              }),
              child: _unreadPill(total, on: _chip == 'unread'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _searchField() => SizedBox(
    height: 36,
    child: TextField(
      controller: _searchCtl,
      onChanged: (v) => setState(() => _query = v.trim()),
      style: const TextStyle(fontSize: 14.5),
      textAlignVertical: TextAlignVertical.center,
      decoration: InputDecoration(
        hintText: VSChat.t('search'),
        hintStyle: const TextStyle(fontSize: 14.5, color: Color(0xFF98A2B3)),
        prefixIcon: const Icon(
          Icons.search_rounded,
          size: 19,
          color: Color(0xFF98A2B3),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 38),
        filled: true,
        fillColor: Colors.white,
        isDense: true,
        contentPadding: const EdgeInsets.fromLTRB(0, 0, 12, 0),
        // A clear hairline border (not borderless) so the field reads as an
        // outlined control, lined up in style with the outline Unread button.
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFBFC7D0), width: 1.2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFBFC7D0), width: 1.2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: _primary, width: 1.4),
        ),
      ),
    ),
  );

  /// A room ABOUT a thing (a package, an order) carries context; a desk room
  /// (Customer service, General) does not. Used only to pick the title/subtitle.
  static bool _isSubject(Map<String, dynamic> r) {
    final c = r['context'];
    return c is Map &&
        c.values.any(
          (v) => v != null && '$v'.isNotEmpty && v is! Map && v is! List,
        );
  }

  /// The topic a room belongs to, by display name (the row's tag).
  static String _topicOf(Map<String, dynamic> r) => r.containsKey('channel_code')
      ? '${r['topic_name'] ?? ''}'
      : (r['topic_name'] ?? r['channel_type'] ?? '').toString();

  /// The CHANNEL a room's inbox groups under, by display name (the chip label):
  /// the topic's routes_to target as the host resolved it. A host that sends
  /// `channel_code` is authoritative: a room it names no channel for (its topic
  /// was deleted) has none, and is never given one made of a raw topic code. A
  /// host that sends none still gets one chip per topic, exactly as before.
  static String _channelOf(Map<String, dynamic> r) => r.containsKey('channel_code')
      ? '${r['channel_name'] ?? ''}'
      : (r['channel_name'] ?? r['topic_name'] ?? r['channel_type'] ?? '').toString();

  /// Newest-activity key, epoch ms: the socket's last_message_at once known,
  /// else the row's own last_opened_at - so the list sorts sensibly before the
  /// socket resyncs.
  static int _lastAtOf(Map<String, dynamic> r) {
    final live = VSChatInbox.lastAtOf(r['channel_id'].toString());
    if (live > 0) return live;
    return DateTime.tryParse(
          r['last_opened_at']?.toString() ?? '',
        )?.millisecondsSinceEpoch ??
        0;
  }

  /// Host policy ONLY. A resolved room stays hidden until a newer message
  /// reopens it; a room idle past its topic's auto_archive_days drops out
  /// unless it is unread. A host that sends neither field hides nothing.
  static bool _roomHidden(Map<String, dynamic> r) {
    final lastAt = _lastAtOf(r);
    final resolved = r['resolved_at'];
    if (resolved != null && '$resolved'.isNotEmpty) {
      final rAt = DateTime.tryParse('$resolved')?.millisecondsSinceEpoch ?? 0;
      if (!(lastAt > rAt)) return true;
    }
    final days = (r['auto_archive_days'] as num?)?.toInt();
    if (days != null &&
        days > 0 &&
        VSChatInbox.countOf(r['channel_id'].toString()) == 0 &&
        lastAt > 0 &&
        (DateTime.now().millisecondsSinceEpoch - lastAt) > days * 86400000) {
      return true;
    }
    return false;
  }

  /// Mark a conversation done (staff/CS only; the host sets [canResolve]). The
  /// row is stamped resolved locally so it drops out at once; a failure reverts
  /// it. A later customer message reopens it via the live last_message_at.
  Future<void> _markDone(Map<String, dynamic> r) async {
    final prev = r['resolved_at'];
    setState(() => r['resolved_at'] = DateTime.now().toUtc().toIso8601String());
    final ok = await VSChat.resolve(r['channel_id'].toString());
    if (!ok && mounted) {
      setState(() {
        if (prev == null) {
          r.remove('resolved_at');
        } else {
          r['resolved_at'] = prev;
        }
      });
      final notify = VSChat.options.notify;
      if (notify != null) await notify(context, VSChat.t('openFailed'));
    }
  }

  /// A subject room reads "6B01259649" over "Receiver · phone": the code is
  /// what people look for, the name and phone say whose it is. Raw ids and the
  /// status number are noise and never shown.
  static String _title(Map<String, dynamic> r) {
    // The host titles an inbox (a parcel reads "phone · arrival date" by its
    // topic's template), so its title wins; the QR code is the fallback for a
    // host that sends none.
    final n = '${r['name'] ?? ''}'.trim();
    if (n.isNotEmpty) return n;
    final c = r['context'];
    final qr = _isSubject(r) && c is Map ? c['qr_code'] : null;
    return (qr != null && '$qr'.isNotEmpty ? '$qr' : '${r['channel_id']}');
  }

  static String _sub(Map<String, dynamic> r) {
    final c = r['context'];
    if (c is! Map || !_isSubject(r)) return '';
    bool ok(Object? v) =>
        v != null && '$v'.isNotEmpty && v is! Map && v is! List;
    final pick = [c['qr_code'], c['receiver_name']].where(ok);
    if (pick.isNotEmpty) return pick.join(' · ');
    return c.entries
        .where(
          (e) =>
              !RegExp(r'(^|_)id$').hasMatch('${e.key}') &&
              e.key != 'qr_code' &&
              ok(e.value),
        )
        .map((e) => '${e.value}')
        .take(2)
        .join(' · ');
  }

  Widget _roomTile(Map<String, dynamic> r) {
    var name = _title(r);
    // Where the channel is not already the active chip, every inbox reads
    // "Channel Inbox" (កក់ហៅ Order, សេវាអតិថិជន ទូទៅ) - the channel name the
    // host sets, not the topic's own name as a trailing tag.
    final ch = '${r['channel_name'] ?? ''}';
    final inAll = _chip == 'all' || _chip == 'unread' || _query.isNotEmpty;
    final deskInAll = ch.isNotEmpty && ch != name && inAll;
    if (deskInAll) name = '$ch: $name';
    final sub = _sub(r);
    final channelId = r['channel_id'].toString();
    final topic = _topicOf(r);
    // Flat list: the topic is the row's at-a-glance tag (grouping is gone).
    final showTag = topic.isNotEmpty && topic != name && ch.isEmpty;
    final n = VSChatInbox.countOf(channelId);
    final tile = Material(
      color: Colors.white,
      child: InkWell(
        onTap: () async {
          await VSChat.reopen(
            context,
            channelId,
            presentation: widget.presentation,
          );
          if (mounted) _reload();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              VSChatAvatar(
                label: name,
                color: _primary,
                size: 52,
                iconRender: r['icon_render'] is Map
                    ? (r['icon_render'] as Map).cast<String, dynamic>()
                    : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          // Client requirement: the room title and its channel
                          // tag stay un-bolded - no weight-based emphasis here.
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.normal,
                              color: Color(0xFF14171C),
                            ),
                          ),
                        ),
                        if (showTag) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F2F4),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              topic,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.normal,
                                color: Colors.black87,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (sub.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF667085),
                          fontSize: 14,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _whenFromMs(_lastAtOf(r)),
                    style: const TextStyle(color: Color(0xFF98A2B3), fontSize: 12.5),
                  ),
                  if (n > 0)
                    Container(
                      margin: const EdgeInsets.only(top: 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: _primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        n > 99 ? '99+' : '$n',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.normal,
                        ),
                      ),
                    )
                  else
                    const SizedBox(height: 4),
                ],
              ),
              // Staff/CS only (host sets canResolve): mark the thread handled.
              if (VSChat.options.canResolve) ...[
                const SizedBox(width: 2),
                IconButton(
                  icon: const Icon(Icons.check_circle_outline, size: 22),
                  color: Colors.black38,
                  visualDensity: VisualDensity.compact,
                  tooltip: VSChat.t('markDone'),
                  onPressed: () => _markDone(r),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    // Hairline under the row, inset to start at the text (16 pad + 48 avatar +
    // 14 gap) like an iOS list, so rows read as separate without a hard rule.
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        tile,
        const Divider(
          height: 1,
          thickness: 0.6,
          indent: 78,
          color: Color(0xFFE3E5E8),
        ),
      ],
    );
  }

  static String _contextLine(Object? ctx) => ctx is Map
      ? ctx.values
            .where(
              (v) => v != null && '$v'.isNotEmpty && v is! Map && v is! List,
            )
            .take(3)
            .join(' · ')
      : '';

  static String _searchText(Map<String, dynamic> r) =>
      '${r['name'] ?? ''} ${r['channel_id']} ${_contextLine(r['context'])}'
          .toLowerCase();

  /// [_when] from an epoch-ms time (the live last-activity key).
  static String _whenFromMs(int ms) => ms <= 0
      ? ''
      : _when(
          DateTime.fromMillisecondsSinceEpoch(ms).toUtc().toIso8601String(),
        );

  /// Today: 14:05. This year: 09-24. Older: 2025-12-31.
  static String _when(String? at) {
    final d = DateTime.tryParse(at ?? '')?.toLocal();
    if (d == null) return '';
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return '${two(d.hour)}:${two(d.minute)}';
    }
    return d.year == now.year
        ? '${two(d.month)}-${two(d.day)}'
        : '${d.year}-${two(d.month)}-${two(d.day)}';
  }
}

/// A chat icon for a row (a parcel, an order, an invoice): one tap asks
/// Yes/No and opens the room about [subjectId].
class VSChatButton extends StatelessWidget {
  const VSChatButton({
    super.key,
    required this.topic,
    this.subjectId,
    this.icon = Icons.chat_bubble_outline_rounded,
    this.size = 20,
    this.color,
    this.alert = false,
    this.presentation,
  });

  final String topic;
  final String? subjectId;
  final IconData icon;
  final double size;
  final Color? color;

  /// Draw attention (e.g. a problem parcel): a filled, red-dotted icon.
  final bool alert;
  final VSChatPresentation? presentation;

  @override
  Widget build(BuildContext context) {
    final c = color ?? VSChat.options.theme.primaryColor;
    return IconButton(
      visualDensity: VisualDensity.compact,
      tooltip: VSChat.t('title'),
      onPressed: () => VSChat.start(
        context,
        topic: topic,
        subjectId: subjectId,
        presentation: presentation,
      ),
      icon: Badge(
        isLabelVisible: alert,
        smallSize: 8,
        child: Icon(
          alert ? Icons.chat_bubble_rounded : icon,
          size: size,
          color: c,
        ),
      ),
    );
  }
}

/// "What is your chat about?" as a page.
class VSChatTopicsPage extends StatelessWidget {
  const VSChatTopicsPage({super.key, this.presentation, this.topics});

  final VSChatPresentation? presentation;

  /// Already fetched (by "New chat"), so the page does not ask twice.
  final List<Map<String, dynamic>>? topics;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF6F7F9),
    appBar: AppBar(
      title: Text(VSChat.t('newChat')),
      backgroundColor: VSChat.options.theme.primaryColor,
      foregroundColor: Colors.white,
      elevation: 0,
    ),
    body: VSChatTopicsView(presentation: presentation, topics: topics),
  );
}

/// The host's topics for this user. One with a question asks it first
/// ([VSChatDetailSheet], answer optional); one without opens straight away.
class VSChatTopicsView extends StatefulWidget {
  const VSChatTopicsView({super.key, this.presentation, this.topics});

  final VSChatPresentation? presentation;
  final List<Map<String, dynamic>>? topics;

  /// Open one of the host's topics: straight away, or after its one optional
  /// question ([VSChatDetailSheet]). Shared by the list and by "New chat" when
  /// there is only one topic to open.
  static Future<void> open(
    BuildContext context,
    Map<String, dynamic> t, {
    VSChatPresentation? presentation,
  }) async {
    final topic = t['topic'].toString();

    /* §2.7: a SUBJECT topic that can be looked up (today only `package`) asks
       for the parcel first - an optional QR / receiver phone the host turns
       into 0 / 1 / N candidates. The user confirms one, picks from several, or
       skips to start without a subject (the fallback). A subject topic that
       carries no lookup, and every subject-less topic, open straight through. */
    final subjectType = (t['subject_type'] ?? '').toString().trim();
    final canSearch = t['can_search'] == true;
    if (subjectType.isNotEmpty && canSearch) {
      final choice = await VSChatSubjectSheet.show(
        context,
        topic: topic,
        title: (t['name'] ?? topic).toString(),
      );
      if (choice == null || !context.mounted) return; // dismissed
      return _startWithDetail(
        context,
        t,
        subjectId: choice.subjectId, // null = the user chose to start without one
        confirmed: true, // the sheet was a deliberate choice
        presentation: presentation,
      );
    }

    return _startWithDetail(context, t, presentation: presentation);
  }

  /// Open [t], first asking its one optional question ([VSChatDetailSheet])
  /// when it has one. [subjectId] binds the room to a resolved subject;
  /// [confirmed] skips the first-open Yes/No when the caller already made a
  /// deliberate choice (the detail sheet's "Start chat", or the subject pick).
  static Future<void> _startWithDetail(
    BuildContext context,
    Map<String, dynamic> t, {
    String? subjectId,
    bool confirmed = false,
    VSChatPresentation? presentation,
  }) async {
    final topic = t['topic'].toString();
    final question = (t['detail_prompt'] ?? '').toString().trim();
    if (question.isEmpty) {
      return VSChat.start(
        context,
        topic: topic,
        subjectId: subjectId,
        confirmed: confirmed,
        presentation: presentation,
      );
    }
    final detail = await VSChatDetailSheet.show(
      context,
      title: (t['name'] ?? topic).toString(),
      question: question,
    );
    if (detail == null || !context.mounted) return; // dismissed
    await VSChat.start(
      context,
      topic: topic,
      subjectId: subjectId,
      detail: detail,
      confirmed: true, // the sheet's "Start chat" was the deliberate tap
      presentation: presentation,
    );
  }

  @override
  State<VSChatTopicsView> createState() => _VSChatTopicsViewState();
}

class _VSChatTopicsViewState extends State<VSChatTopicsView> {
  late Future<List<Map<String, dynamic>>> _topics = widget.topics != null
      ? Future.value(widget.topics!)
      : VSChat.topics();

  @override
  Widget build(BuildContext context) {
    final primary = VSChat.options.theme.primaryColor;
    return RefreshIndicator(
      color: primary,
      onRefresh: () async {
        setState(() {
          _topics =
              VSChat.topics(); // a block: an arrow would return the Future
        });
        await _topics;
      },
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _topics,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final topics = snap.data ?? const [];
          if (topics.length == 1) {
            // One topic is not a choice (see VSChatWidget._newChat).
            return _StartCard(
              onStart: () => _open(topics.first),
              color: primary,
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // The QUESTION is a quiet label; the TOPICS are the choices.
              // Same split, sizes and colours as the web widget (.vschat-pask /
              // .vschat-topic): muted #6B7280 vs text #1C1A19.
              Padding(
                padding: const EdgeInsets.only(left: 2),
                child: Text(
                  VSChat.t('chooseTopic'),
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.normal,
                    height: 1.5,
                    color: Color(0xFF6B7280),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              if (topics.isEmpty)
                _Empty(icon: Icons.topic_outlined, text: VSChat.t('noTopics')),
              for (final t in topics)
                _Card(
                  icon: VSChat.options.topicDefaultIcon,
                  iconRender: t['icon_render'] is Map
                      ? (t['icon_render'] as Map).cast<String, dynamic>()
                      : null,
                  color: primary,
                  title: (t['name'] ?? t['topic']).toString(),
                  subtitle: t['description']?.toString(),
                  onTap: () => _open(t),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _open(Map<String, dynamic> t) =>
      VSChatTopicsView.open(context, t, presentation: widget.presentation);
}

/// The one optional question a topic may ask before its room opens - the
/// host's text ("What happened?"). Resolves to the answer ('' when left
/// blank), or null when dismissed.
class VSChatDetailSheet extends StatefulWidget {
  const VSChatDetailSheet({
    super.key,
    required this.title,
    required this.question,
  });

  final String title;
  final String question;

  static Future<String?> show(
    BuildContext context, {
    required String title,
    required String question,
  }) => showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => VSChatDetailSheet(title: title, question: question),
  );

  @override
  State<VSChatDetailSheet> createState() => _VSChatDetailSheetState();
}

class _VSChatDetailSheetState extends State<VSChatDetailSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = VSChat.options.theme.primaryColor;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD1D5DB),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            widget.title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.normal,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            widget.question,
            style: const TextStyle(
              fontSize: 15,
              height: 1.4,
              color: Color(0xFF4B5563),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _text,
            autofocus: true,
            minLines: 3,
            maxLines: 6,
            maxLength: 1000,
            textInputAction: TextInputAction.newline,
            decoration: InputDecoration(
              hintText: VSChat.t('detailOptional'),
              filled: true,
              fillColor: const Color(0xFFF9FAFB),
              counterText: '',
              contentPadding: const EdgeInsets.all(14),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: accent, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            VSChat.t('notifyNote'),
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF9CA3AF)),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => Navigator.pop(context, _text.text.trim()),
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.normal,
              ),
            ),
            child: Text(VSChat.t('startChat')),
          ),
        ],
      ),
    );
  }
}

/// What [VSChatSubjectSheet] resolves to: a chosen subject, or a deliberate
/// "start without one". A dismissed sheet is null, not this.
class VSChatSubjectChoice {
  const VSChatSubjectChoice.subject(this.subjectId);
  const VSChatSubjectChoice.none() : subjectId = null;

  /// The resolved subject's id, or null to open the topic without a subject.
  final String? subjectId;
}

/// §2.7: the New-Chat step that names the parcel/booking/payout a chat is
/// about. The user scans/types an optional identifier; the host
/// ([VSChat.resolveSubject]) returns 0 / 1 / N candidate cards. Resolves to the
/// chosen subject, to "start without one", or null when dismissed.
class VSChatSubjectSheet extends StatefulWidget {
  const VSChatSubjectSheet({super.key, required this.topic, required this.title});

  final String topic;
  final String title;

  static Future<VSChatSubjectChoice?> show(
    BuildContext context, {
    required String topic,
    required String title,
  }) => showModalBottomSheet<VSChatSubjectChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => VSChatSubjectSheet(topic: topic, title: title),
  );

  @override
  State<VSChatSubjectSheet> createState() => _VSChatSubjectSheetState();
}

class _VSChatSubjectSheetState extends State<VSChatSubjectSheet> {
  final _text = TextEditingController();
  bool _busy = false;
  bool _searched = false; // a search has run (so "nothing matched" is meaningful)
  List<Map<String, dynamic>> _candidates = const [];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    if (_busy) return;
    setState(() => _busy = true);
    List<Map<String, dynamic>> found = const [];
    try {
      found = await VSChat.resolveSubject(widget.topic, query: _text.text);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _searched = true;
          _candidates = found;
        });
      }
    }
  }

  void _pick(String? subjectId) => Navigator.pop(
    context,
    subjectId == null
        ? const VSChatSubjectChoice.none()
        : VSChatSubjectChoice.subject(subjectId),
  );

  @override
  Widget build(BuildContext context) {
    final accent = VSChat.options.theme.primaryColor;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD1D5DB),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            widget.title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.normal,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            VSChat.t('subjectPrompt'),
            style: const TextStyle(
              fontSize: 15,
              height: 1.4,
              color: Color(0xFF4B5563),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _find(),
                  decoration: InputDecoration(
                    hintText: VSChat.t('subjectHint'),
                    filled: true,
                    fillColor: const Color(0xFFF9FAFB),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: accent, width: 1.5),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: _busy ? null : _find,
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  minimumSize: const Size(72, 52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(VSChat.t('subjectFind')),
              ),
            ],
          ),
          if (_searched && _candidates.isEmpty) ...[
            const SizedBox(height: 14),
            Text(
              VSChat.t('subjectNone'),
              style: const TextStyle(fontSize: 14, color: Color(0xFF6B7280)),
            ),
          ],
          if (_candidates.isNotEmpty) ...[
            const SizedBox(height: 14),
            if (_candidates.length > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: 6, left: 2),
                child: Text(
                  VSChat.t('subjectPick'),
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.normal,
                    color: Color(0xFF6B7280),
                  ),
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final c in _candidates)
                      _SubjectCandidate(
                        candidate: c,
                        accent: accent,
                        onTap: () => _pick(c['subject_id']?.toString()),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          // Always available: start the chat without a subject (the fallback).
          TextButton(
            onPressed: () => _pick(null),
            child: Text(
              _searched && _candidates.isEmpty
                  ? VSChat.t('startAnyway')
                  : VSChat.t('subjectSkip'),
              style: TextStyle(color: accent, fontWeight: FontWeight.normal),
            ),
          ),
        ],
      ),
    );
  }
}

/// One resolved subject in the picker: its §2.2 card, tappable to choose it.
/// The card renders read-only here - no deeplink control, since the point is
/// to pick the subject, not open its record.
class _SubjectCandidate extends StatelessWidget {
  const _SubjectCandidate({
    required this.candidate,
    required this.accent,
    required this.onTap,
  });

  final Map<String, dynamic> candidate;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final card = ChatContextCard.tryParse(candidate['card']);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: card == null
            ? Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Text(candidate['subject_id']?.toString() ?? '—'),
              )
            : IgnorePointer(
                child: ChatContextCardView(
                  card: card,
                  format: VSChat.options.format,
                  accent: accent,
                ),
              ),
      ),
    );
  }
}

/// Initials in a tinted circle.
class VSChatAvatar extends StatelessWidget {
  const VSChatAvatar({
    super.key,
    required this.label,
    required this.color,
    this.size = 48,
    this.iconRender,
  });

  final String label;
  final Color color;
  final double size;

  /// The room's resolved topic icon, when the host sent one. Present - the
  /// avatar IS the topic icon (3D art / picture / glyph), so the list reads by
  /// topic at a glance, which is the whole point of the icon; absent - it falls
  /// back to the name's initials, the way a conversation with no topic still
  /// needs a face.
  final Map<String, dynamic>? iconRender;

  @override
  Widget build(BuildContext context) {
    final ir = iconRender;
    if (ir != null && ir.isNotEmpty) {
      return CircleAvatar(
        radius: size / 2,
        backgroundColor: color.withValues(alpha: 0.12),
        child: TopicIcon(
          iconRender: ir,
          fallback: VSChat.options.topicDefaultIcon,
          color: color,
          size: size * 0.52,
        ),
      );
    }
    final initials = label
        .trim()
        .split(RegExp(r'[\s_-]+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w.characters.first.toUpperCase())
        .join();
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: color.withValues(alpha: 0.12),
      child: Text(
        initials.isEmpty ? '#' : initials,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.normal,
          fontSize: size * 0.36,
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.icon,
    required this.color,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.iconRender,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  /// The topic's own icon, when it has one; [icon] is the fallback.
  final Map<String, dynamic>? iconRender;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: TopicIcon(
                    iconRender: iconRender,
                    fallback: icon,
                    color: color,
                    size: 24,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        // clients notes: no bold
                        fontWeight: FontWeight.w400,
                        color: Color(0xFF1C1A19),
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
                        style: const TextStyle(
                          color: Colors.black87,
                          fontSize: 13,
                        ),
                      ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: color),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({
    required this.icon,
    required this.text,
    this.action,
    this.onAction,
    this.color,
  });

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 96),
    child: Column(
      children: [
        Icon(icon, size: 64, color: Colors.black26),
        const SizedBox(height: 12),
        Text(text, style: const TextStyle(color: Colors.black87, fontSize: 15)),
        if (action != null) ...[
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: color),
            onPressed: onAction,
            child: Text(action!),
          ),
        ],
      ],
    ),
  );
}

class _StartCard extends StatelessWidget {
  const _StartCard({required this.onStart, required this.color});

  final VoidCallback onStart;
  final Color color;

  @override
  Widget build(BuildContext context) => _Empty(
    icon: Icons.forum_rounded,
    text: VSChat.t('confirmStart'),
    action: VSChat.t('newChat'),
    onAction: onStart,
    color: color,
  );
}

/// The reading-column cap for the inbox on a wide screen (tablet). Below this
/// width (a phone) the list fills the screen as before; above it the content is
/// held to this width and centered, so the inbox reads as an intentional column
/// instead of stretching edge to edge and looking sparse.
const double _kChatColumnMaxWidth = 600;

/// How many channel tabs stand inline on the filter bar. Three is what a phone
/// holds beside the unread pill without the strip reading as crowded; the last
/// slot turns into a dropdown as soon as there are more channels than that.
const int _kMaxPills = 3;

/// Keeps the "New chat" button at the bottom-right of the reading column, not
/// of the screen: on a tablet the column is centered, so `endFloat` would park
/// the button far out in the empty margin, away from the list it acts on.
class _ColumnEndFabLocation extends FloatingActionButtonLocation {
  const _ColumnEndFabLocation(this.maxColumnWidth);

  final double maxColumnWidth;

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry g) {
    final base = FloatingActionButtonLocation.endFloat.getOffset(g);
    final screenWidth = g.scaffoldSize.width;
    if (screenWidth <= maxColumnWidth) return base;
    final columnRight = (screenWidth + maxColumnWidth) / 2;
    return Offset(columnRight - g.floatingActionButtonSize.width - 16, base.dy);
  }
}

