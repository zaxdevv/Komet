import 'package:flutter/material.dart';

import '../../core/config/app_visual_style.dart';
import '../../core/config/glass_profile.dart';

class GlassActivity extends StatefulWidget {
  final Widget child;
  final bool recording;

  const GlassActivity({super.key, required this.child, this.recording = false});

  static bool reduced(BuildContext context, GlassProfile profile) {
    if (profile.flat) return true;
    final scope = context.dependOnInheritedWidgetOfExactType<_Activity>();
    if (scope == null) return false;
    return (profile.onScroll && scope.scrolling) ||
        (profile.onRecord && scope.recording) ||
        (profile.onKeyboard && scope.keyboard);
  }

  @override
  State<GlassActivity> createState() => _GlassActivityState();
}

class _GlassActivityState extends State<GlassActivity> {
  final _sources = <BuildContext>{};
  bool _scheduled = false;
  bool _scrolling = false;

  bool _handleScroll(ScrollNotification notification) {
    final source = notification.context;
    if (source == null || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification is ScrollStartNotification) {
      if (AppVisualStyle.current.value != VisualStyle.liquidGlass ||
          !GlassProfile.setting.current.value.onScroll) {
        return false;
      }
      _sources.add(source);
    } else if (notification is ScrollEndNotification) {
      _sources.remove(source);
    } else {
      return false;
    }
    _sources.removeWhere((context) => !context.mounted);
    if (!_scheduled && _scrolling != _sources.isNotEmpty) {
      _scheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scheduled = false;
        if (!mounted) return;
        _sources.removeWhere((context) => !context.mounted);
        if (_scrolling != _sources.isNotEmpty) {
          setState(() => _scrolling = _sources.isNotEmpty);
        }
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _handleScroll,
        child: _Activity(
          keyboard: MediaQuery.viewInsetsOf(context).bottom > 0,
          scrolling: _scrolling,
          recording: widget.recording,
          child: widget.child,
        ),
      );
}

class _Activity extends InheritedWidget {
  const _Activity({
    required super.child,
    required this.scrolling,
    required this.keyboard,
    required this.recording,
  });
  final bool scrolling;
  final bool keyboard;
  final bool recording;

  @override
  bool updateShouldNotify(_Activity oldWidget) =>
      scrolling != oldWidget.scrolling ||
      keyboard != oldWidget.keyboard ||
      recording != oldWidget.recording;
}
