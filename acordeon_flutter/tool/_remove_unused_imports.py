import io

fixes = {
    'lib/presentation/widgets/accordion_keyboard_listener.dart': ["import '../../core/theme/app_palette.dart';"],
    'lib/presentation/widgets/audio_load_feedback.dart': ["import '../../core/theme/app_palette.dart';"],
    'lib/presentation/widgets/bass_rhythm_pattern_library_dialog.dart': ["import '../../core/theme/app_palette.dart';"],
    'lib/presentation/widgets/measure_grid_with_chord_quality_widget.dart': ["import '../../core/theme/app_palette.dart';"],
    'lib/presentation/widgets/active_chord_banner_widget.dart': ["import 'package:font_awesome_flutter/font_awesome_flutter.dart';"],
}
for p, imports in fixes.items():
    s = io.open(p, encoding='utf-8').read()
    for imp in imports:
        s = s.replace(imp + '\n', '', 1)
    io.open(p, 'w', encoding='utf-8', newline='').write(s)
print('done')
