import 'package:flutter/material.dart';

/// Circular avatar: shows the Odoo photo when [imageUrl] is given and decodes,
/// otherwise colorful initials (stable color per name) or an [icon].
class AvatarCircle extends StatelessWidget {
  const AvatarCircle({
    super.key,
    required this.label,
    this.radius = 22,
    this.icon,
    this.imageUrl,
    this.headers,
    this.showOnlineDot = false,
  });

  final String label;
  final double radius;
  final IconData? icon;
  final String? imageUrl;
  final Map<String, String>? headers;
  final bool showOnlineDot;

  static const List<Color> _palette = <Color>[
    Color(0xFF6C5CE7),
    Color(0xFF00A3A1),
    Color(0xFFE17055),
    Color(0xFF0984E3),
    Color(0xFFD63384),
    Color(0xFF2EB67D),
    Color(0xFFF39C12),
    Color(0xFF8E44AD),
    Color(0xFF16A085),
    Color(0xFFC0392B),
  ];

  /// Stable, pleasant color for a given label.
  static Color colorFor(String label) {
    var hash = 0;
    for (final unit in label.trim().toLowerCase().codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return _palette[hash % _palette.length];
  }

  static String initials(String raw) {
    final words = raw
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(w))
        .toList();
    if (words.isEmpty) return '?';
    String first(String w) => String.fromCharCode(w.runes.first);
    if (words.length == 1) {
      final runes = words.first.runes.toList();
      return String.fromCharCodes(runes.take(runes.length >= 2 ? 2 : 1)).toUpperCase();
    }
    return (first(words.first) + first(words[1])).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final base = colorFor(label);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background = Color.alphaBlend(
      base.withValues(alpha: isDark ? 0.45 : 0.18),
      Theme.of(context).colorScheme.surface,
    );
    final foreground = isDark ? Colors.white : base;
    final size = radius * 2;

    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: background, shape: BoxShape.circle),
      child: icon != null
          ? Icon(icon, size: radius * 0.95, color: foreground)
          : Text(
              initials(label),
              style: TextStyle(
                color: foreground,
                fontWeight: FontWeight.w700,
                fontSize: radius * 0.72,
                letterSpacing: 0.2,
              ),
            ),
    );

    Widget avatar = fallback;
    if (imageUrl != null && imageUrl!.isNotEmpty) {
      avatar = ClipOval(
        child: Image.network(
          imageUrl!,
          headers: headers,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          // Odoo serves SVG placeholders for users without a photo, which
          // Flutter cannot decode: fall back to initials silently.
          errorBuilder: (_, __, ___) => fallback,
          frameBuilder: (_, child, frame, wasSync) =>
              wasSync || frame != null ? child : fallback,
        ),
      );
    }

    if (!showOnlineDot) return SizedBox(width: size, height: size, child: avatar);

    final dot = radius * 0.5;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          avatar,
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: dot,
              height: dot,
              decoration: BoxDecoration(
                color: const Color(0xFF2EB67D),
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.surface,
                  width: 2,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Two overlapping avatars for group conversations.
class GroupAvatar extends StatelessWidget {
  const GroupAvatar({
    super.key,
    required this.names,
    this.radius = 22,
    this.imageUrls = const <String>[],
    this.headers,
  });

  final List<String> names;
  final double radius;
  final List<String> imageUrls;
  final Map<String, String>? headers;

  @override
  Widget build(BuildContext context) {
    if (names.length < 2) {
      return AvatarCircle(
        label: names.isEmpty ? '?' : names.first,
        radius: radius,
        icon: names.isEmpty ? Icons.groups_rounded : null,
        imageUrl: imageUrls.isNotEmpty ? imageUrls.first : null,
        headers: headers,
      );
    }
    final small = radius * 0.72;
    final surface = Theme.of(context).colorScheme.surface;
    return SizedBox(
      width: radius * 2,
      height: radius * 2,
      child: Stack(
        children: <Widget>[
          Positioned(
            top: 0,
            left: 0,
            child: AvatarCircle(
              label: names[0],
              radius: small,
              imageUrl: imageUrls.isNotEmpty ? imageUrls[0] : null,
              headers: headers,
            ),
          ),
          Positioned(
            bottom: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(color: surface, shape: BoxShape.circle),
              child: AvatarCircle(
                label: names[1],
                radius: small,
                imageUrl: imageUrls.length > 1 ? imageUrls[1] : null,
                headers: headers,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
