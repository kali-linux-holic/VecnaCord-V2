import 'package:flutter/material.dart';

String userName(Map<String, dynamic> user) {
  final global = user['global_name'];
  if (global is String && global.trim().isNotEmpty) return global;
  final username = user['username'];
  if (username is String && username.isNotEmpty) return username;
  return 'Unknown';
}

String userHandle(Map<String, dynamic> user) {
  final username = user['username']?.toString() ?? 'unknown';
  final discriminator = user['discriminator']?.toString() ?? '0';
  if (discriminator == '0' || discriminator.isEmpty) return '@$username';
  return '$username#$discriminator';
}

String? avatarUrl(Map<String, dynamic>? user, {int size = 64}) {
  if (user == null) return null;
  final id = user['id']?.toString();
  final hash = user['avatar']?.toString();
  if (id == null || id.isEmpty) return null;
  if (hash != null && hash.isNotEmpty) {
    return 'https://cdn.discordapp.com/avatars/$id/$hash.png?size=$size';
  }
  final discriminator = user['discriminator']?.toString() ?? '0';
  final int index;
  if (discriminator == '0') {
    index = ((int.tryParse(id) ?? 0) >> 22) % 6;
  } else {
    index = (int.tryParse(discriminator) ?? 0) % 5;
  }
  return 'https://cdn.discordapp.com/embed/avatars/$index.png';
}

String? guildIconUrl(Map<String, dynamic> guild, {int size = 64}) {
  final id = guild['id']?.toString();
  final hash = guild['icon']?.toString();
  if (id == null || hash == null || hash.isEmpty) return null;
  return 'https://cdn.discordapp.com/icons/$id/$hash.png?size=$size';
}

String initials(String name) {
  final parts =
      name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) {
    return parts.first.substring(0, 1).toUpperCase();
  }
  return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
}

Color seedColor(String seed) {
  const colors = <Color>[
    Color(0xFF5865F2),
    Color(0xFF23A55A),
    Color(0xFFF0B232),
    Color(0xFFEB459E),
    Color(0xFF00A8FC),
    Color(0xFFF23F43),
  ];
  return colors[seed.hashCode.abs() % colors.length];
}

Map<String, dynamic>? dmRecipient(Map<String, dynamic> channel) {
  final recipients = (channel['recipients'] as List?) ?? const <dynamic>[];
  if (recipients.isEmpty) return null;
  return Map<String, dynamic>.from(recipients.first as Map);
}

String dmTitle(Map<String, dynamic> channel) {
  final name = channel['name']?.toString();
  if (name != null && name.trim().isNotEmpty) return name;
  final recipients = (channel['recipients'] as List?) ?? const <dynamic>[];
  final names = recipients
      .map((r) => userName(Map<String, dynamic>.from(r as Map)))
      .where((n) => n.isNotEmpty)
      .toList();
  if (names.isEmpty) return 'Direct Message';
  return names.join(', ');
}

bool isDmChannel(Map<String, dynamic> channel) {
  final type = channel['type'];
  return type == 1 || type == 3;
}

bool isVoiceChannel(int type) => type == 2 || type == 13;

bool isTextChannel(int type) => type == 0 || type == 5 || type == 15 || type == 16;

IconData channelIcon(int type) {
  switch (type) {
    case 2:
      return Icons.volume_up_rounded;
    case 13:
      return Icons.record_voice_over_rounded;
    case 5:
      return Icons.campaign_rounded;
    case 15:
      return Icons.forum_rounded;
    case 16:
      return Icons.image_rounded;
    default:
      return Icons.tag_rounded;
  }
}

String formatMessageTime(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return '';
  final now = DateTime.now();
  final hm =
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
    return 'Today $hm';
  }
  final date =
      '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}';
  return '$date $hm';
}
