import 'package:flutter_test/flutter_test.dart';
import 'package:komet/core/config/app_chat_chrome.dart';
import 'package:komet/core/config/app_composer_background.dart';
import 'package:komet/core/config/app_nav_pill_style.dart';
import 'package:komet/core/config/app_visual_style.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('glass persists and drives all three chat surfaces', () async {
    SharedPreferences.setMockInitialValues({});
    await AppVisualStyle.save(VisualStyle.liquidGlass);
    AppVisualStyle.current.value = VisualStyle.glossy;
    expect(await AppVisualStyle.load(), VisualStyle.liquidGlass);
    expect(AppChatChrome.current.value, ChatChromeStyle.liquidGlass);
    expect(AppComposerBackground.current.value, ComposerBackground.liquidGlass);
    expect(AppNavPillStyle.current.value, NavPillStyle.liquidGlass);
    await AppVisualStyle.save(VisualStyle.materialYou);
    expect(AppChatChrome.current.value, ChatChromeStyle.color);
    expect(AppComposerBackground.current.value, ComposerBackground.standard);
    expect(AppNavPillStyle.current.value, NavPillStyle.auto);
  });
}
