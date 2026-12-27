import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/bean/settings/color_type.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/constants.dart';
import 'package:kazumi/utils/device.dart';
import 'package:kazumi/utils/theme.dart';

class ThemeProvider extends ChangeNotifier {
  ThemeProvider() {
    _derive();
    _loadSystemSchemes();
  }

  late ThemeMode themeMode;
  late Color seedColor;
  late ThemeData light;
  late ThemeData dark;

  /// Always false when the system offers no palette.
  late bool useDynamicColor;

  ({ColorScheme light, ColorScheme dark})? _systemSchemes;

  ColorScheme? systemScheme(Brightness brightness) =>
      brightness == Brightness.light
          ? _systemSchemes?.light
          : _systemSchemes?.dark;

  /// Returns true if the effective theme is dark mode.
  /// Automatically gets platform brightness when themeMode is ThemeMode.system.
  bool isEffectiveDark() {
    if (themeMode == ThemeMode.dark) return true;
    if (themeMode == ThemeMode.light) return false;
    final platformBrightness =
        SchedulerBinding.instance.platformDispatcher.platformBrightness;
    return platformBrightness == Brightness.dark;
  }

  /// Call after writing an appearance setting.
  void refresh() {
    _derive();
    notifyListeners();
  }

  void _derive() {
    themeMode = switch (GStorage.getSetting(SettingsKeys.themeMode)) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => ThemeMode.system,
    };
    final storedColor = GStorage.getSetting(SettingsKeys.themeColor);
    seedColor = storedColor == 'default'
        ? defaultThemeSeed
        : Color(int.parse(storedColor, radix: 16));
    useDynamicColor = _systemSchemes != null &&
        GStorage.getSetting(SettingsKeys.useDynamicColor);

    light = _themeOf(Brightness.light);
    final darkTheme = _themeOf(Brightness.dark);
    dark = GStorage.getSetting(SettingsKeys.oledEnhance)
        ? oledDarkTheme(darkTheme)
        : darkTheme;
  }

  /// dynamic_color can still build ColorScheme from the legacy CorePalette
  /// path on some Android TV devices, leaving surfaceContainer* roles unset.
  /// ColorScheme then falls back to `surface` for all of them, so cards and
  /// other containers become indistinguishable from the page background.
  ColorScheme _completeDynamicScheme(
    ColorScheme scheme,
    Brightness brightness,
  ) {
    if (scheme.surfaceContainerLow != scheme.surface) return scheme;
    final seeded = ColorScheme.fromSeed(
      seedColor: scheme.primary,
      brightness: brightness,
    );
    return scheme.copyWith(
      surface: seeded.surface,
      surfaceDim: seeded.surfaceDim,
      surfaceBright: seeded.surfaceBright,
      surfaceContainerLowest: seeded.surfaceContainerLowest,
      surfaceContainerLow: seeded.surfaceContainerLow,
      surfaceContainer: seeded.surfaceContainer,
      surfaceContainerHigh: seeded.surfaceContainerHigh,
      surfaceContainerHighest: seeded.surfaceContainerHighest,
    );
  }

  ThemeData _themeOf(Brightness brightness) {
    final dynamicScheme = useDynamicColor ? systemScheme(brightness) : null;
    final theme = ThemeData(
      useMaterial3: true,
      fontFamily: GStorage.getSetting(SettingsKeys.useSystemFont)
          ? null
          : customAppFontFamily,
      brightness: brightness,
      colorScheme: dynamicScheme == null
          ? ColorScheme.fromSeed(seedColor: seedColor, brightness: brightness)
          : _completeDynamicScheme(dynamicScheme, brightness),
      progressIndicatorTheme: progressIndicatorTheme2024,
      sliderTheme: sliderTheme2024,
      pageTransitionsTheme: pageTransitionsTheme2024,
    );
    if (!isAndroidTV()) return theme;

    final focusColor = theme.colorScheme.onSurface.withValues(alpha: 0.32);
    final focusedSide = WidgetStateProperty.resolveWith<BorderSide?>((states) {
      return states.contains(WidgetState.focused)
          ? BorderSide(
              color: theme.colorScheme.onSurface,
              width: 3,
            )
          : null;
    });
    final focusedOverlay = WidgetStateProperty.resolveWith<Color?>((states) {
      return states.contains(WidgetState.focused) ? focusColor : null;
    });
    final tvButtonStyle = ButtonStyle(
      side: focusedSide,
      overlayColor: focusedOverlay,
    );
    return theme.copyWith(
      focusColor: focusColor,
      splashFactory: NoSplash.splashFactory,
      iconButtonTheme: IconButtonThemeData(style: tvButtonStyle),
      textButtonTheme: TextButtonThemeData(style: tvButtonStyle),
      filledButtonTheme: FilledButtonThemeData(style: tvButtonStyle),
      elevatedButtonTheme: ElevatedButtonThemeData(style: tvButtonStyle),
      outlinedButtonTheme: OutlinedButtonThemeData(style: tvButtonStyle),
      floatingActionButtonTheme: theme.floatingActionButtonTheme.copyWith(
        focusColor: focusColor,
      ),
    );
  }

  Future<void> _loadSystemSchemes() async {
    try {
      final palette = await DynamicColorPlugin.getCorePalette();
      if (palette != null) {
        _systemSchemes = (
          light: palette.toColorScheme(),
          dark: palette.toColorScheme(brightness: Brightness.dark),
        );
      } else {
        final accent = await DynamicColorPlugin.getAccentColor();
        if (accent == null) return;
        _systemSchemes = (
          light: ColorScheme.fromSeed(seedColor: accent),
          dark: ColorScheme.fromSeed(
            seedColor: accent,
            brightness: Brightness.dark,
          ),
        );
      }
      refresh();
    } on PlatformException catch (e) {
      KazumiLogger().w('Theme: load system palette failed', error: e);
    }
  }
}
