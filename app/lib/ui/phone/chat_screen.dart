import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/discord_api.dart';
import '../../services/discord_gateway.dart';
import '../../services/discord_helpers.dart';
import '../../theme.dart';
import 'discord_web_screen.dart';
import 'phone_widgets.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.api,
    required this.channel,
    required this.token,
    required this.onLogout,
    this.guildName,
    this.gateway,
    this.onSessionToken,
  });

  final DiscordApi api;
  final Map<String, dynamic> channel;
  final String token;
  final Future<void> Function() onLogout;
  final String? guildName;
  final DiscordGatewayService? gateway;
  final ValueChanged<String>? onSessionToken;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scroll = ScrollController();

  List<Map<String, dynamic>> _messages = <Map<String, dynamic>>[];
  Timer? _timer;
  StreamSubscription<Map<String, dynamic>>? _msgSub;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _sending = false;
  bool _polling = false;
  bool _authExpired = false;
  String? _error;

  String get _channelId => widget.channel['id']?.toString() ?? '';
  bool get _isDm => isDmChannel(widget.channel);

  String get _title {
    if (_isDm) return dmTitle(widget.channel);
    return '#${widget.channel['name'] ?? 'channel'}';
  }

  String get _subtitle {
    if (_isDm) {
      return widget.channel['type'] == 3 ? 'Group DM' : 'Direct Message';
    }
    return widget.guildName ?? 'Text channel';
  }

  String get _webUrl {
    if (_isDm) {
      return 'https://discord.com/channels/@me/$_channelId';
    }
    final guildId = widget.channel['guild_id']?.toString() ?? '';
    return 'https://discord.com/channels/$guildId/$_channelId';
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
    _msgSub = widget.gateway?.messageStream.listen((msg) {
      if (!mounted) return;
      if (msg['channel_id']?.toString() != _channelId) return;
      final id = msg['id']?.toString() ?? '';
      if (id.isEmpty || _messages.any((m) => m['id']?.toString() == id)) return;
      final atBottom = !_scroll.hasClients || _scroll.position.pixels < 120;
      setState(() {
        _messages = <Map<String, dynamic>>[msg, ..._messages];
      });
      if (atBottom) _scrollToBottom();
    });
    _timer = Timer.periodic(
      const Duration(seconds: 12),
      (_) => _poll(),
    );
  }

  @override
  void dispose() {
    _msgSub?.cancel();
    _timer?.cancel();
    _scroll.removeListener(_onScroll);
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients || _loading || _loadingMore || !_hasMore) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 180) {
      _loadMore();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _hasMore = true;
      _authExpired = false;
      _error = null;
    });
    try {
      final messages = await widget.api.getMessages(_channelId, limit: 50);
      if (!mounted) return;
      setState(() {
        _messages = messages;
        _hasMore = messages.length >= 50;
        _loading = false;
      });
      _scrollToBottom(jump: true);
    } catch (error) {
      if (!mounted) return;
      final is401 = error is DiscordApiException && error.statusCode == 401;
      setState(() {
        _loading = false;
        _authExpired = is401;
        _error = is401
            ? 'Session expired or Discord rejected REST access (401).\nOpen this channel in Full Discord or re-login.'
            : error is DiscordApiException
                ? 'Could not load messages (${error.statusCode}).'
                : 'Could not load messages. Please check your internet connection.';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_messages.isEmpty || _loadingMore || !_hasMore) return;
    final oldestId = _messages.last['id']?.toString() ?? '';
    if (oldestId.isEmpty) return;

    setState(() => _loadingMore = true);
    try {
      final older = await widget.api.getMessages(
        _channelId,
        limit: 50,
        before: oldestId,
      );
      if (!mounted) return;
      final existingIds = _messages
          .map((m) => m['id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet();
      final filtered = older.where((m) {
        final id = m['id']?.toString() ?? '';
        return id.isNotEmpty && !existingIds.contains(id);
      }).toList();
      setState(() {
        _messages = <Map<String, dynamic>>[..._messages, ...filtered];
        _hasMore = older.length >= 50;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  Future<void> _poll() async {
    if (!mounted || _loading || _polling || _sending || _authExpired) return;
    _polling = true;
    try {
      final latest = await widget.api.getMessages(_channelId, limit: 50);
      if (!mounted) return;

      if (_messages.isEmpty) {
        setState(() {
          _messages = latest;
          _hasMore = latest.length >= 50;
          _error = null;
        });
        _scrollToBottom(jump: true);
        return;
      }

      final previousTopId = _messages.first['id']?.toString() ?? '';
      final newTopId = latest.isNotEmpty ? (latest.first['id']?.toString() ?? '') : '';
      final hasNewTop = newTopId.isNotEmpty && newTopId != previousTopId;

      BigInt? minLatestId;
      for (final message in latest) {
        final parsed = BigInt.tryParse(message['id']?.toString() ?? '');
        if (parsed != null && (minLatestId == null || parsed < minLatestId)) {
          minLatestId = parsed;
        }
      }

      // Preserve paginated older messages below the live 50-message window,
      // while replacing the live window so deleted/edited messages stay accurate.
      final olderBelowWindow = minLatestId == null
          ? <Map<String, dynamic>>[]
          : _messages.where((m) {
              final parsed = BigInt.tryParse(m['id']?.toString() ?? '');
              return parsed != null && parsed < minLatestId!;
            }).toList();

      final atBottom = !_scroll.hasClients || _scroll.position.pixels < 120;
      setState(() {
        _error = null;
        _messages = <Map<String, dynamic>>[...latest, ...olderBelowWindow];
      });
      if (hasNewTop && atBottom) {
        _scrollToBottom();
      }
    } on DiscordApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 401) {
        setState(() => _authExpired = true);
      }
    } catch (_) {
      // Transient network errors recover on the next poll tick.
    } finally {
      _polling = false;
    }
  }

  void _scrollToBottom({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (jump) {
        _scroll.jumpTo(0);
      } else {
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;

    setState(() => _sending = true);
    try {
      final sent = await widget.api.sendMessage(_channelId, text);
      if (!mounted) return;
      final id = sent['id']?.toString() ?? '';
      final alreadyThere =
          _messages.any((m) => m['id']?.toString() == id);
      setState(() {
        _controller.clear();
        _error = null;
        if (!alreadyThere) {
          _messages = <Map<String, dynamic>>[sent, ..._messages];
        }
        _sending = false;
      });
      _scrollToBottom();
    } catch (error) {
      if (!mounted) return;
      setState(() => _sending = false);
      final message = error is DiscordApiException
          ? error.statusCode == 403
              ? 'You do not have permission to send messages in this channel.'
              : 'Failed to send message (${error.statusCode}).'
          : 'Failed to send message. Please check your internet connection.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    }
  }

  void _openInDiscord() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DiscordWebScreen(
          token: widget.token,
          title: _title,
          initialUrl: _webUrl,
          onLogout: widget.onLogout,
          onSessionToken: widget.onSessionToken,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: vecnaBg,
      appBar: AppBar(
        backgroundColor: vecnaBg,
        surfaceTintColor: Colors.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              _subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: vecnaMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        actions: [
          if (_isDm)
            IconButton(
              tooltip: widget.channel['type'] == 3
                  ? 'Group VC (Loud)'
                  : 'Voice Call (Loud)',
              onPressed: _openInDiscord,
              icon: const Icon(
                Icons.call_rounded,
                color: Color(0xFF23A55A),
              ),
            ),
          IconButton(
            tooltip: 'Open in Discord',
            onPressed: _openInDiscord,
            icon: const Icon(Icons.open_in_new_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_authExpired)
            Material(
              color: const Color(0xFF3A1D21),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline_rounded,
                        color: vecnaRed, size: 18),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Token expired or invalid.',
                        style: TextStyle(color: vecnaText, fontSize: 12.5),
                      ),
                    ),
                    TextButton(
                      onPressed: widget.onLogout,
                      child: const Text('Logout'),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(child: _buildMessages()),
          _buildComposer(),
        ],
      ),
    );
  }

  Widget _buildMessages() {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 30,
          height: 30,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: vecnaMuted, height: 1.45),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: _openInDiscord,
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('Open in Discord'),
                  ),
                  OutlinedButton(
                    onPressed: _load,
                    child: const Text('Retry'),
                  ),
                ],
              ),
              if (_authExpired) ...[
                const SizedBox(height: 10),
                TextButton(
                  onPressed: widget.onLogout,
                  child: const Text('Re-login / Logout'),
                ),
              ],
            ],
          ),
        ),
      );
    }
    if (_messages.isEmpty) {
      return const EmptyState(
        icon: Icons.chat_bubble_outline_rounded,
        title: 'No messages yet',
        subtitle: 'Send the first message below.',
      );
    }

    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(0, 10, 0, 8),
      itemCount: _messages.length + (_loadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _messages.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
            ),
          );
        }
        final message = _messages[index];
        return _MessageTile(message: message);
      },
    );
  }

  Widget _buildComposer() {
    final hint = _isDm ? 'Message ${_title}' : 'Message $_title';
    return Container(
      decoration: const BoxDecoration(
        color: vecnaBg,
        border: Border(top: BorderSide(color: Color(0xFF2B2D31))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  minLines: 1,
                  maxLines: 5,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.newline,
                  style: const TextStyle(color: vecnaText, fontSize: 15),
                  decoration: InputDecoration(
                    hintText: hint,
                    filled: true,
                    fillColor: vecnaSurfaceHigh,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide:
                          const BorderSide(color: vecnaBlurple, width: 1.2),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 46,
                height: 46,
                child: IconButton.filled(
                  onPressed: _sending ? null : _send,
                  style: IconButton.styleFrom(
                    backgroundColor: vecnaBlurple,
                    disabledBackgroundColor:
                        vecnaBlurple.withValues(alpha: 0.35),
                  ),
                  icon: _sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.send_rounded, size: 20),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({required this.message});

  final Map<String, dynamic> message;

  @override
  Widget build(BuildContext context) {
    final type = message['type'] is num ? (message['type'] as num).toInt() : 0;
    final content = message['content']?.toString() ?? '';
    final attachments =
        (message['attachments'] as List?) ?? const <dynamic>[];
    final embeds = (message['embeds'] as List?) ?? const <dynamic>[];

    if (type != 0 && type != 19 && type != 20 && type != 21) {
      final text = content.trim().isEmpty ? 'System message' : content;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: vecnaMuted,
            fontSize: 11.5,
            height: 1.35,
          ),
        ),
      );
    }

    final author = message['author'] is Map
        ? Map<String, dynamic>.from(message['author'] as Map)
        : <String, dynamic>{};
    final authorName = userName(author);
    final reply = message['referenced_message'] is Map
        ? Map<String, dynamic>.from(message['referenced_message'] as Map)
        : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RemoteAvatar(
            name: authorName,
            url: avatarUrl(author),
            size: 38,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        authorName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: vecnaText,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (author['bot'] == true) const _BotTag(),
                    const SizedBox(width: 6),
                    Text(
                      formatMessageTime(message['timestamp']?.toString()),
                      style: const TextStyle(
                        color: vecnaMuted,
                        fontSize: 10.5,
                      ),
                    ),
                    if (message['edited_timestamp'] != null &&
                        message['edited_timestamp'].toString().isNotEmpty)
                      const Text(
                        ' · edited',
                        style: TextStyle(
                          color: vecnaMuted,
                          fontSize: 10.5,
                        ),
                      ),
                  ],
                ),
                if (reply != null) _ReplyPreview(message: reply),
                if (content.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    content,
                    style: const TextStyle(
                      color: vecnaText,
                      fontSize: 14.5,
                      height: 1.38,
                    ),
                  ),
                ],
                for (final attachment in attachments)
                  if (attachment is Map)
                    _AttachmentView(
                      attachment: Map<String, dynamic>.from(attachment),
                    ),
                for (final embed in embeds)
                  if (embed is Map)
                    _EmbedView(embed: Map<String, dynamic>.from(embed)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BotTag extends StatelessWidget {
  const _BotTag();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: vecnaBlurple,
        borderRadius: BorderRadius.circular(3),
      ),
      child: const Text(
        'BOT',
        style: TextStyle(
          color: Colors.white,
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _ReplyPreview extends StatelessWidget {
  const _ReplyPreview({required this.message});

  final Map<String, dynamic> message;

  @override
  Widget build(BuildContext context) {
    final author = message['author'] is Map
        ? Map<String, dynamic>.from(message['author'] as Map)
        : <String, dynamic>{};
    final content = message['content']?.toString() ?? '';
    return Container(
      margin: const EdgeInsets.only(top: 3, bottom: 3),
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      decoration: BoxDecoration(
        color: vecnaSurface,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          const Icon(Icons.reply_rounded, size: 14, color: vecnaMuted),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              '${userName(author)}: $content',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: vecnaMuted,
                fontSize: 11.5,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AttachmentView extends StatelessWidget {
  const _AttachmentView({required this.attachment});

  final Map<String, dynamic> attachment;

  bool _looksLikeImage(String filename, String contentType) {
    if (contentType.startsWith('image/')) return true;
    final lower = filename.toLowerCase();
    return (attachment['width'] != null || attachment['height'] != null) &&
        (lower.endsWith('.png') ||
            lower.endsWith('.jpg') ||
            lower.endsWith('.jpeg') ||
            lower.endsWith('.webp') ||
            lower.endsWith('.gif'));
  }

  @override
  Widget build(BuildContext context) {
    final url = attachment['url']?.toString();
    final proxyUrl = attachment['proxy_url']?.toString();
    final filename = attachment['filename']?.toString() ?? 'file';
    final contentType = attachment['content_type']?.toString() ?? '';
    final imageUrl = (url != null && url.isNotEmpty)
        ? url
        : (proxyUrl != null && proxyUrl.isNotEmpty ? proxyUrl : null);

    if (imageUrl != null && _looksLikeImage(filename, contentType)) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260, maxHeight: 300),
            child: Image.network(
              imageUrl,
              cacheWidth: 720,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) =>
                  _FileCard(filename: filename, url: imageUrl),
            ),
          ),
        ),
      );
    }

    return _FileCard(filename: filename, url: imageUrl);
  }
}

class _FileCard extends StatelessWidget {
  const _FileCard({required this.filename, this.url});

  final String filename;
  final String? url;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: url == null || url!.isEmpty
          ? null
          : () async {
              await Clipboard.setData(ClipboardData(text: url!));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('File link copied to clipboard.')),
              );
            },
      child: Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: vecnaSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.insert_drive_file_rounded,
                size: 18, color: vecnaMuted),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                filename,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: vecnaText, fontSize: 12.5),
              ),
            ),
            if (url != null && url!.isNotEmpty) ...[
              const SizedBox(width: 6),
              const Icon(Icons.copy_rounded, size: 14, color: vecnaMuted),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmbedView extends StatelessWidget {
  const _EmbedView({required this.embed});

  final Map<String, dynamic> embed;

  @override
  Widget build(BuildContext context) {
    final title = embed['title']?.toString();
    final description = embed['description']?.toString();
    final url = embed['url']?.toString();
    final image = embed['image'] is Map
        ? Map<String, dynamic>.from(embed['image'] as Map)
        : null;
    final imageUrl = image?['url']?.toString();

    if ((title == null || title.isEmpty) &&
        (description == null || description.isEmpty) &&
        (imageUrl == null || imageUrl.isEmpty)) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: vecnaSurface,
        borderRadius: BorderRadius.circular(8),
        border: const Border(
          left: BorderSide(color: vecnaBlurple, width: 3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null && title.isNotEmpty)
            Text(
              title,
              style: const TextStyle(
                color: vecnaText,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (description != null && description.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              description,
              style: const TextStyle(
                color: vecnaMuted,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          ],
          if (imageUrl != null && imageUrl.isNotEmpty) ...[
            const SizedBox(height: 7),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: 260, maxHeight: 220),
                child: Image.network(
                  imageUrl,
                  cacheWidth: 720,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            ),
          ],
          if (url != null && url.isNotEmpty) ...[
            const SizedBox(height: 5),
            GestureDetector(
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: url));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Link copied to clipboard.')),
                );
              },
              child: Text(
                url,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF00A8FC),
                  fontSize: 11.5,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
