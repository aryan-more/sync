import 'package:flutter/material.dart';

const indigo = Color(0xff4c5bd4);
ThemeData workspaceTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final surface = dark ? const Color(0xff191b22) : Colors.white;
  final ink = dark ? const Color(0xfff2f3f6) : const Color(0xff16181d);
  final line = dark ? const Color(0xff383c48) : const Color(0xffe4e6eb);
  final muted = dark ? const Color(0xff292c37) : const Color(0xfff1f2f6);
  final colors = ColorScheme.fromSeed(seedColor: indigo, brightness: brightness)
      .copyWith(
        primary: dark ? const Color(0xffb8c0ff) : indigo,
        surface: surface,
        onSurface: ink,
        onSurfaceVariant: dark
            ? const Color(0xffc2c5cf)
            : const Color(0xff5f6673),
        outlineVariant: line,
        surfaceContainerHighest: muted,
      );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: surface,
    dividerColor: line,
    dividerTheme: DividerThemeData(color: line, thickness: 1, space: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: indigo,
        foregroundColor: Colors.white,
        minimumSize: const Size(44, 44),
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(44, 44),
        shape: shape,
        side: BorderSide(color: line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: line),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
  );
}

class BrandTile extends StatelessWidget {
  const BrandTile({super.key, this.size = 64});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).dividerColor),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(Icons.layers_outlined, size: size * .53),
  );
}

void notice(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 80),
        ),
      );
