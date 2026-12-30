import 'package:material_ui/material_ui.dart';

enum AppThemePreset {
  cuktechNeon('Cuktech Neon', 'Mặc định như giao diện gốc'),
  amoledBlack('AMOLED Đen Thuần', 'Tiết kiệm pin màn hình OLED'),
  cyberEmerald('Cyberpunk Neon', 'Xanh ngọc lục bảo rực rỡ'),
  titaniumAmber('Titanium Amber', 'Hổ phách công nghiệp'),
  deepOcean('Đại Dương Sâu', 'Xanh sapphire dịu mắt');

  const AppThemePreset(this.title, this.subtitle);

  final String title;
  final String subtitle;
}

class AppColors {
  const AppColors({
    required this.bgPrimary,
    required this.bgCard,
    required this.bgElevated,
    required this.borderSubtle,
    required this.accentCyan,
    required this.c1Color,
    required this.c1Bg,
    required this.c2Color,
    required this.c2Bg,
    required this.c3Color,
    required this.c3Bg,
    required this.aColor,
    required this.aBg,
    required this.heroGradient,
  });

  final Color bgPrimary;
  final Color bgCard;
  final Color bgElevated;
  final Color borderSubtle;
  final Color accentCyan;

  final Color c1Color;
  final Color c1Bg;
  final Color c2Color;
  final Color c2Bg;
  final Color c3Color;
  final Color c3Bg;
  final Color aColor;
  final Color aBg;

  final List<Color> heroGradient;

  static AppColors forPreset(AppThemePreset preset) {
    switch (preset) {
      case AppThemePreset.amoledBlack:
        return const AppColors(
          bgPrimary: Color(0xFF000000),
          bgCard: Color(0xFF0B0F17),
          bgElevated: Color(0xFF141A26),
          borderSubtle: Color(0xFF1E293B),
          accentCyan: Color(0xFF38BDF8),
          c1Color: Color(0xFF10E88A),
          c1Bg: Color(0xFF052218),
          c2Color: Color(0xFF38BDF8),
          c2Bg: Color(0xFF071B30),
          c3Color: Color(0xFFF59E0B),
          c3Bg: Color(0xFF261706),
          aColor: Color(0xFFD946EF),
          aBg: Color(0xFF23092D),
          heroGradient: [
            Color(0xFF10B981),
            Color(0xFF0EA5E9),
            Color(0xFF6366F1),
            Color(0xFFEC4899),
          ],
        );
      case AppThemePreset.cyberEmerald:
        return const AppColors(
          bgPrimary: Color(0xFF050A0E),
          bgCard: Color(0xFF0B1319),
          bgElevated: Color(0xFF121E26),
          borderSubtle: Color(0xFF19323C),
          accentCyan: Color(0xFF22D3EE),
          c1Color: Color(0xFF00FFA3),
          c1Bg: Color(0xFF04291E),
          c2Color: Color(0xFF00D4FF),
          c2Bg: Color(0xFF062133),
          c3Color: Color(0xFFFFB020),
          c3Bg: Color(0xFF2B1B05),
          aColor: Color(0xFFFF49DB),
          aBg: Color(0xFF2C0829),
          heroGradient: [
            Color(0xFF00D084),
            Color(0xFF06B6D4),
            Color(0xFF3B82F6),
            Color(0xFFA855F7),
          ],
        );
      case AppThemePreset.titaniumAmber:
        return const AppColors(
          bgPrimary: Color(0xFF0B0C0E),
          bgCard: Color(0xFF14161A),
          bgElevated: Color(0xFF1D2026),
          borderSubtle: Color(0xFF2A2E37),
          accentCyan: Color(0xFFFBBF24),
          c1Color: Color(0xFF22C55E),
          c1Bg: Color(0xFF0B2518),
          c2Color: Color(0xFF38BDF8),
          c2Bg: Color(0xFF0C2034),
          c3Color: Color(0xFFF59E0B),
          c3Bg: Color(0xFF2E1E08),
          aColor: Color(0xFFE879F9),
          aBg: Color(0xFF290F32),
          heroGradient: [
            Color(0xFFF59E0B),
            Color(0xFFEA580C),
            Color(0xFFDB2777),
            Color(0xFF7C3AED),
          ],
        );
      case AppThemePreset.deepOcean:
        return const AppColors(
          bgPrimary: Color(0xFF060D1A),
          bgCard: Color(0xFF0C1629),
          bgElevated: Color(0xFF13223D),
          borderSubtle: Color(0xFF1D3357),
          accentCyan: Color(0xFF60A5FA),
          c1Color: Color(0xFF34D399),
          c1Bg: Color(0xFF082A24),
          c2Color: Color(0xFF60A5FA),
          c2Bg: Color(0xFF0C2142),
          c3Color: Color(0xFFFBBF24),
          c3Bg: Color(0xFF291D0A),
          aColor: Color(0xFFC084FC),
          aBg: Color(0xFF21123C),
          heroGradient: [
            Color(0xFF06B6D4),
            Color(0xFF2563EB),
            Color(0xFF4F46E5),
            Color(0xFF9333EA),
          ],
        );
      case AppThemePreset.cuktechNeon:
        return const AppColors(
          bgPrimary: Color(0xFF070B14),
          bgCard: Color(0xFF0D1422),
          bgElevated: Color(0xFF131D30),
          borderSubtle: Color(0xFF1B2B44),
          accentCyan: Color(0xFF38BDF8),
          c1Color: Color(0xFF10E88A),
          c1Bg: Color(0xFF06271D),
          c2Color: Color(0xFF38BDF8),
          c2Bg: Color(0xFF082038),
          c3Color: Color(0xFFF59E0B),
          c3Bg: Color(0xFF2B1B08),
          aColor: Color(0xFFD946EF),
          aBg: Color(0xFF280B32),
          heroGradient: [
            Color(0xFF14D39A),
            Color(0xFF1D9BF0),
            Color(0xFF6D5DF6),
            Color(0xFFEC4899),
          ],
        );
    }
  }

  static ThemeData buildThemeData(AppThemePreset preset) {
    final c = forPreset(preset);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: c.bgPrimary,
      colorScheme: ColorScheme.dark(
        primary: c.accentCyan,
        secondary: c.c1Color,
        surface: c.bgCard,
        onSurface: const Color(0xFFF1F5F9),
      ),
      cardColor: c.bgCard,
      dividerColor: c.borderSubtle,
      dialogTheme: DialogThemeData(
        backgroundColor: c.bgElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: c.borderSubtle),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.bgCard,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
    );
  }
}
