// カスタムテーマの編集画面（テーマ名・ダーク/ライトのパレット・ライブプレビュー）。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../l10n.dart';
import '../theme.dart';
import 'theme_file.dart';
import 'theme_generate.dart';
import 'theme_ids.dart';
import 'theme_settings.dart';

/// カスタムテーマを作成・編集するページ。
class ThemeEditorPage extends ConsumerStatefulWidget {
  const ThemeEditorPage({super.key, this.initial});

  /// 編集対象。null なら新規作成。
  final MvThemeDefinition? initial;

  @override
  ConsumerState<ThemeEditorPage> createState() => _ThemeEditorPageState();
}

const _mainTokens = ['background', 'card', 'text', 'accent', 'onAccent'];

const _tokenGroups = <String, List<String>>{
  'surfaces': [
    'background',
    'base',
    'card',
    'cardRaised',
    'input',
    'hover',
    'border',
    'borderStrong',
  ],
  'text': ['textStrong', 'text', 'textSoft', 'textMuted', 'textDim'],
  'accent': [
    'accent',
    'accentBright',
    'accentGradientEnd',
    'accentText',
    'accentCode',
    'accentSurface',
    'accentSurfaceDeep',
    'onAccent',
  ],
  'status': ['danger', 'dangerSurface', 'warning', 'info', 'online', 'idle'],
  'effect': ['shadow'],
};

const _pickerPresets = <Color>[
  Color(0xFFFFFFFF),
  Color(0xFFE5E7EB),
  Color(0xFF9CA3AF),
  Color(0xFF111215),
  Color(0xFF1D1F24),
  Color(0xFFF43F5E),
  Color(0xFFF59E0B),
  Color(0xFFFBBF24),
  Color(0xFF4ADE80),
  Color(0xFF38BDF8),
  Color(0xFF4F8FD9),
  Color(0xFFC95B84),
  Color(0xFF8B6FD6),
  Color(0xFF86B300),
];

String _tokenLabel(AppLocalizations l10n, String token) => switch (token) {
  'background' => l10n.settingsThemeTokenBackground,
  'base' => l10n.settingsThemeTokenBase,
  'card' => l10n.settingsThemeTokenCard,
  'cardRaised' => l10n.settingsThemeTokenCardRaised,
  'input' => l10n.settingsThemeTokenInput,
  'hover' => l10n.settingsThemeTokenHover,
  'border' => l10n.settingsThemeTokenBorder,
  'borderStrong' => l10n.settingsThemeTokenBorderStrong,
  'textStrong' => l10n.settingsThemeTokenTextStrong,
  'text' => l10n.settingsThemeTokenText,
  'textSoft' => l10n.settingsThemeTokenTextSoft,
  'textMuted' => l10n.settingsThemeTokenTextMuted,
  'textDim' => l10n.settingsThemeTokenTextDim,
  'accent' => l10n.settingsThemeTokenAccent,
  'accentBright' => l10n.settingsThemeTokenAccentBright,
  'accentGradientEnd' => l10n.settingsThemeTokenAccentGradientEnd,
  'accentText' => l10n.settingsThemeTokenAccentText,
  'accentCode' => l10n.settingsThemeTokenAccentCode,
  'accentSurface' => l10n.settingsThemeTokenAccentSurface,
  'accentSurfaceDeep' => l10n.settingsThemeTokenAccentSurfaceDeep,
  'onAccent' => l10n.settingsThemeTokenOnAccent,
  'danger' => l10n.settingsThemeTokenDanger,
  'dangerSurface' => l10n.settingsThemeTokenDangerSurface,
  'warning' => l10n.settingsThemeTokenWarning,
  'info' => l10n.settingsThemeTokenInfo,
  'online' => l10n.settingsThemeTokenOnline,
  'idle' => l10n.settingsThemeTokenIdle,
  'shadow' => l10n.settingsThemeTokenShadow,
  _ => token,
};

String _groupLabel(AppLocalizations l10n, String group) => switch (group) {
  'surfaces' => l10n.settingsThemeTokenGroupSurfaces,
  'text' => l10n.settingsThemeTokenGroupText,
  'accent' => l10n.settingsThemeTokenGroupAccent,
  'status' => l10n.settingsThemeTokenGroupStatus,
  'effect' => l10n.settingsThemeTokenGroupEffect,
  _ => group,
};

Color _colorOf(MvPalette p, String token) => switch (token) {
  'background' => p.background,
  'base' => p.base,
  'card' => p.card,
  'cardRaised' => p.cardRaised,
  'input' => p.input,
  'hover' => p.hover,
  'border' => p.border,
  'borderStrong' => p.borderStrong,
  'textStrong' => p.textStrong,
  'text' => p.text,
  'textSoft' => p.textSoft,
  'textMuted' => p.textMuted,
  'textDim' => p.textDim,
  'accent' => p.accent,
  'accentBright' => p.accentBright,
  'accentGradientEnd' => p.accentGradientEnd,
  'accentText' => p.accentText,
  'accentCode' => p.accentCode,
  'accentSurface' => p.accentSurface,
  'accentSurfaceDeep' => p.accentSurfaceDeep,
  'onAccent' => p.onAccent,
  'danger' => p.danger,
  'dangerSurface' => p.dangerSurface,
  'warning' => p.warning,
  'info' => p.info,
  'online' => p.online,
  'idle' => p.idle,
  'shadow' => p.shadow,
  _ => p.text,
};

MvPalette _withColor(MvPalette p, String token, Color c) => switch (token) {
  'background' => p.copyWith(background: c),
  'base' => p.copyWith(base: c),
  'card' => p.copyWith(card: c),
  'cardRaised' => p.copyWith(cardRaised: c),
  'input' => p.copyWith(input: c),
  'hover' => p.copyWith(hover: c),
  'border' => p.copyWith(border: c),
  'borderStrong' => p.copyWith(borderStrong: c),
  'textStrong' => p.copyWith(textStrong: c),
  'text' => p.copyWith(text: c),
  'textSoft' => p.copyWith(textSoft: c),
  'textMuted' => p.copyWith(textMuted: c),
  'textDim' => p.copyWith(textDim: c),
  'accent' => p.copyWith(accent: c),
  'accentBright' => p.copyWith(accentBright: c),
  'accentGradientEnd' => p.copyWith(accentGradientEnd: c),
  'accentText' => p.copyWith(accentText: c),
  'accentCode' => p.copyWith(accentCode: c),
  'accentSurface' => p.copyWith(accentSurface: c),
  'accentSurfaceDeep' => p.copyWith(accentSurfaceDeep: c),
  'onAccent' => p.copyWith(onAccent: c),
  'danger' => p.copyWith(danger: c),
  'dangerSurface' => p.copyWith(dangerSurface: c),
  'warning' => p.copyWith(warning: c),
  'info' => p.copyWith(info: c),
  'online' => p.copyWith(online: c),
  'idle' => p.copyWith(idle: c),
  'shadow' => p.copyWith(shadow: c),
  _ => p,
};

/// トークンごとのコントラスト確認対象と基準値。null は確認なし。
({List<Color> backgrounds, double min})? _contrastTargets(
  MvPalette p,
  String token,
) => switch (token) {
  'textStrong' ||
  'text' ||
  'textSoft' ||
  'textMuted' ||
  'textDim' => (backgrounds: [p.card, p.background], min: 4.5),
  'accentText' => (backgrounds: [p.card, p.accentSurface], min: 4.5),
  'onAccent' => (backgrounds: [p.accentBright], min: 4.5),
  'accent' || 'accentBright' => (backgrounds: [p.background, p.card], min: 3.0),
  'accentCode' => (backgrounds: [p.card], min: 4.5),
  'danger' ||
  'warning' ||
  'info' ||
  'online' ||
  'idle' => (backgrounds: [p.card], min: 3.0),
  _ => null,
};

double? _worstContrastRatio(Color value, List<Color> backgrounds) {
  if (backgrounds.isEmpty) return null;
  var worst = double.infinity;
  for (final bg in backgrounds) {
    final r = contrastRatio(value, bg);
    if (r < worst) worst = r;
  }
  return worst;
}

class _ThemeEditorPageState extends ConsumerState<ThemeEditorPage> {
  late final TextEditingController _nameController;
  late String _id;
  late MvPalette _dark;
  late MvPalette _light;
  Brightness _editing = Brightness.dark;
  bool _showDetails = false;
  String? _nameError;
  final Set<String> _invalidHexFields = <String>{};

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _nameController = TextEditingController(text: initial?.name ?? '');
    _dark = initial?.dark ?? MvBuiltinThemes.green.dark;
    _light = initial?.light ?? MvBuiltinThemes.green.light;
    if (initial != null) {
      _id = initial.id;
    } else {
      final settings =
          ref.read(themeSettingsProvider).value ?? const ThemeSettings();
      _id = generateCustomThemeId(
        name: _nameController.text,
        existingIds: existingThemeIds(settings),
      );
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  MvPalette get _currentPalette => _editing == Brightness.dark ? _dark : _light;

  void _updateCurrentPalette(MvPalette palette) {
    setState(() {
      if (_editing == Brightness.dark) {
        _dark = palette;
      } else {
        _light = palette;
      }
    });
  }

  void _setToken(String token, Color color) {
    _updateCurrentPalette(_withColor(_currentPalette, token, color));
  }

  void _generateFromOther() {
    final generated = deriveOtherPalette(_currentPalette);
    setState(() {
      if (_editing == Brightness.dark) {
        _light = generated;
      } else {
        _dark = generated;
      }
    });
  }

  void _setHexValidity(String key, bool valid) {
    if (valid) {
      _invalidHexFields.remove(key);
    } else {
      _invalidHexFields.add(key);
    }
  }

  bool _checkHexFields(BuildContext context) {
    if (_invalidHexFields.isEmpty) return true;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(context.l10n.settingsThemeErrorInvalidColor)),
    );
    return false;
  }

  MvThemeDefinition? _buildDefinition({bool validateName = true}) {
    final l10n = context.l10n;
    final name = _nameController.text.trim();
    if (validateName && (name.isEmpty || name.runes.length > 40)) {
      setState(() => _nameError = l10n.settingsThemeEditorNameInvalid);
      return null;
    }
    if (name.isEmpty || name.runes.length > 40) return null;
    final settings =
        ref.read(themeSettingsProvider).value ?? const ThemeSettings();
    final id =
        widget.initial?.id ??
        ensureUniqueThemeId(_id, existingThemeIds(settings));
    return MvThemeDefinition(id: id, name: name, dark: _dark, light: _light);
  }

  Future<void> _save() async {
    if (!_checkHexFields(context)) return;
    final def = _buildDefinition();
    if (def == null) return;
    final notifier = ref.read(themeSettingsProvider.notifier);
    final isNew = widget.initial == null;
    final ok = isNew
        ? await notifier.upsertAndSelectCustomTheme(def)
        : await notifier.upsertCustomTheme(def);
    if (!ok) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(context.l10n.settingsThemeErrorSaveFailed)),
        );
      }
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(def);
  }

  Future<void> _export() async {
    if (!_checkHexFields(context)) return;
    final def = _buildDefinition();
    if (def == null) return;
    final l10n = context.l10n;
    final result = await ref
        .read(themeFileServiceProvider)
        .exportTheme(def, dialogTitle: l10n.settingsThemeExportDialogTitle);
    if (!mounted) return;
    if (result.canceled) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (result.isSuccess) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(l10n.settingsThemeExportSuccess(themeFileName(def.id))),
        ),
      );
    } else {
      final error = formatThemeFileError(
        l10n,
        result.errorKind ?? ThemeFileErrorKind.writeFailed,
      );
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.settingsThemeExportFailed(error))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.mvColors;
    final isNew = widget.initial == null;
    final modeLabel = _editing == Brightness.dark
        ? l10n.settingsThemeModeDark
        : l10n.settingsThemeModeLight;
    final previewName = _nameController.text.trim().isEmpty
        ? l10n.settingsThemeEditorUntitled
        : _nameController.text.trim();

    final form = <Widget>[
      TextField(
        key: const Key('themeEditor.name'),
        controller: _nameController,
        maxLength: 40,
        onChanged: (value) {
          if (_nameError != null) setState(() => _nameError = null);
          if (widget.initial == null) {
            final settings =
                ref.read(themeSettingsProvider).value ?? const ThemeSettings();
            _id = generateCustomThemeId(
              name: value.trim(),
              existingIds: existingThemeIds(settings),
            );
          }
          setState(() {});
        },
        decoration: InputDecoration(
          labelText: l10n.settingsThemeEditorNameLabel,
          errorText: _nameError,
        ),
      ),
      Text(
        l10n.settingsThemeEditorId(widget.initial?.id ?? _id),
        style: context.mvText.handle,
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: _EditorTab(
              key: const Key('themeEditor.tab.dark'),
              label: l10n.settingsThemeModeDark,
              selected: _editing == Brightness.dark,
              onTap: () => setState(() => _editing = Brightness.dark),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _EditorTab(
              key: const Key('themeEditor.tab.light'),
              label: l10n.settingsThemeModeLight,
              selected: _editing == Brightness.light,
              onTap: () => setState(() => _editing = Brightness.light),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          key: const Key('themeEditor.generateFromOther'),
          onPressed: _generateFromOther,
          icon: const Icon(Icons.auto_fix_high, size: 16),
          label: Text(l10n.settingsThemeEditorGenerateFromOther),
        ),
      ),
      const SizedBox(height: 18),
      Text(
        l10n.settingsThemeEditorMainColorsTitle,
        style: context.mvText.section,
      ),
      const SizedBox(height: 2),
      Text(l10n.settingsThemeEditorMainColorsHint, style: context.mvText.dim),
      const SizedBox(height: 10),
      for (final token in _mainTokens) ...[
        _ColorField(
          key: ValueKey('${_editing.name}:main:$token'),
          token: token,
          label: _tokenLabel(l10n, token),
          value: _colorOf(_currentPalette, token),
          contrast: _contrastTargets(_currentPalette, token),
          onChanged: (c) => _setToken(token, c),
          onValidityChanged: (valid) =>
              _setHexValidity('${_editing.name}:main:$token', valid),
        ),
        const SizedBox(height: 8),
      ],
      const SizedBox(height: 4),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('themeEditor.detailsToggle'),
          onPressed: () => setState(() => _showDetails = !_showDetails),
          icon: Icon(
            _showDetails ? Icons.expand_less : Icons.expand_more,
            size: 18,
          ),
          label: Text(
            _showDetails
                ? l10n.settingsThemeEditorDetailsClose
                : l10n.settingsThemeEditorDetailsOpen,
          ),
        ),
      ),
      if (_showDetails) ...[
        const SizedBox(height: 4),
        Text(
          l10n.settingsThemeEditorDetailsTitle,
          style: context.mvText.section,
        ),
        for (final entry in _tokenGroups.entries) ...[
          const SizedBox(height: 12),
          Text(
            _groupLabel(l10n, entry.key),
            style: context.mvText.dim.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          for (final token in entry.value) ...[
            _ColorField(
              key: ValueKey('${_editing.name}:detail:$token'),
              keyPrefix: 'themeEditor.detailColor',
              token: token,
              label: _tokenLabel(l10n, token),
              value: _colorOf(_currentPalette, token),
              contrast: _contrastTargets(_currentPalette, token),
              onChanged: (c) => _setToken(token, c),
              onValidityChanged: (valid) =>
                  _setHexValidity('${_editing.name}:detail:$token', valid),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ],
      const SizedBox(height: 12),
      _ContrastSummary(palette: _currentPalette),
      const SizedBox(height: 12),
      Text(l10n.settingsThemeEditorSaveNote, style: context.mvText.dim),
    ];

    final preview = _ThemePreview(
      title: l10n.settingsThemeEditorPreviewTitle(previewName, modeLabel),
      palette: _currentPalette,
    );

    final body = LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 5,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: form,
                  ),
                ),
              ),
              Expanded(
                flex: 4,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(0, 24, 24, 24),
                  child: preview,
                ),
              ),
            ],
          );
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [...form, const SizedBox(height: 24), preview],
          ),
        );
      },
    );

    return Scaffold(
      backgroundColor: colors.base,
      appBar: AppBar(
        title: Text(
          isNew
              ? l10n.settingsThemeEditorTitleNew
              : l10n.settingsThemeEditorTitleEdit,
        ),
        backgroundColor: colors.base,
      ),
      body: SafeArea(top: false, child: body),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('themeEditor.export'),
                  onPressed: () => unawaited(_export()),
                  icon: const Icon(Icons.file_download_outlined, size: 18),
                  label: Text(
                    l10n.settingsThemeEditorExport,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  key: const Key('themeEditor.save'),
                  onPressed: _save,
                  icon: const Icon(Icons.save_outlined, size: 18),
                  label: Text(l10n.commonSave),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditorTab extends StatelessWidget {
  const _EditorTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.mvColors;
    return Material(
      color: selected ? colors.accentSurface : colors.input,
      shape: RoundedRectangleBorder(
        borderRadius: MvRadius.brLg,
        side: BorderSide(color: selected ? colors.accent : colors.border),
      ),
      child: InkWell(
        borderRadius: MvRadius.brLg,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: selected ? colors.accentText : colors.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorField extends StatefulWidget {
  const _ColorField({
    super.key,
    this.keyPrefix = 'themeEditor.color',
    required this.token,
    required this.label,
    required this.value,
    required this.onChanged,
    this.onValidityChanged,
    this.contrast,
  });

  final String keyPrefix;
  final String token;
  final String label;
  final Color value;
  final ValueChanged<Color> onChanged;
  final ValueChanged<bool>? onValidityChanged;
  final ({List<Color> backgrounds, double min})? contrast;

  @override
  State<_ColorField> createState() => _ColorFieldState();
}

class _ColorFieldState extends State<_ColorField> {
  late final TextEditingController _hexController;
  bool _hexInvalid = false;

  @override
  void initState() {
    super.initState();
    _hexController = TextEditingController(text: formatMvColor(widget.value));
  }

  @override
  void didUpdateWidget(covariant _ColorField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final formatted = formatMvColor(widget.value);
    if (oldWidget.value != widget.value && _hexController.text != formatted) {
      final parsed = _tryParse(_hexController.text);
      if (parsed != widget.value) {
        _hexController.text = formatted;
        _hexInvalid = false;
        widget.onValidityChanged?.call(true);
      }
    }
  }

  @override
  void dispose() {
    widget.onValidityChanged?.call(true);
    _hexController.dispose();
    super.dispose();
  }

  Color? _tryParse(String raw) {
    try {
      return parseMvColor(raw.trim());
    } on FormatException {
      return null;
    }
  }

  void _onHexChanged(String raw) {
    final parsed = _tryParse(raw);
    setState(() => _hexInvalid = parsed == null);
    widget.onValidityChanged?.call(parsed != null);
    if (parsed != null && parsed != widget.value) {
      widget.onChanged(parsed);
    }
  }

  Future<void> _openPicker() async {
    final label = widget.label;
    await showDialog<void>(
      context: context,
      builder: (_) => _ColorPickerDialog(
        label: label,
        initial: widget.value,
        contrast: widget.contrast,
        onChanged: (c) {
          if (_hexInvalid) setState(() => _hexInvalid = false);
          widget.onValidityChanged?.call(true);
          widget.onChanged(c);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mvColors;
    final l10n = context.l10n;
    final ratio = widget.contrast == null
        ? null
        : _worstContrastRatio(widget.value, widget.contrast!.backgrounds);
    final lowContrast =
        ratio != null &&
        widget.contrast != null &&
        ratio < widget.contrast!.min;
    return Column(
      key: Key('${widget.keyPrefix}.${widget.token}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            InkWell(
              key: Key('${widget.keyPrefix}.${widget.token}.picker'),
              borderRadius: MvRadius.brSm,
              onTap: _openPicker,
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: widget.value,
                  borderRadius: MvRadius.brSm,
                  border: Border.all(color: colors.borderStrong),
                ),
                child: Icon(
                  Icons.colorize,
                  size: 16,
                  color: contrastRatio(widget.value, colors.textStrong) > 2
                      ? colors.textStrong
                      : colors.text,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                widget.label,
                style: TextStyle(fontSize: 12.5, color: colors.text),
              ),
            ),
            SizedBox(
              width: 116,
              child: TextField(
                key: Key('${widget.keyPrefix}.${widget.token}.hex'),
                controller: _hexController,
                onChanged: _onHexChanged,
                style: const TextStyle(fontSize: 12, fontFamily: MvFonts.mono),
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: MvRadius.brSm,
                    borderSide: BorderSide(
                      color: _hexInvalid ? colors.danger : colors.border,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: MvRadius.brSm,
                    borderSide: BorderSide(
                      color: _hexInvalid ? colors.danger : colors.accent,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        if (lowContrast)
          Padding(
            padding: const EdgeInsets.only(left: 48, top: 4),
            child: Text(
              l10n.settingsThemeContrastLowDetail(ratio.toStringAsFixed(1)),
              key: Key('${widget.keyPrefix}.${widget.token}.warning'),
              style: TextStyle(fontSize: 10.5, color: colors.warning),
            ),
          ),
      ],
    );
  }
}

class _ColorPickerDialog extends StatefulWidget {
  const _ColorPickerDialog({
    required this.label,
    required this.initial,
    required this.onChanged,
    this.contrast,
  });

  final String label;
  final Color initial;
  final ValueChanged<Color> onChanged;
  final ({List<Color> backgrounds, double min})? contrast;

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late HSVColor _hsv;
  late final TextEditingController _hexController;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initial);
    _hexController = TextEditingController(text: formatMvColor(widget.initial));
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  void _apply(Color color) {
    setState(() {
      _hsv = HSVColor.fromColor(color);
      _hexController.text = formatMvColor(color);
    });
    widget.onChanged(color);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.mvColors;
    final current = _hsv.toColor();
    final ratio = widget.contrast == null
        ? null
        : _worstContrastRatio(current, widget.contrast!.backgrounds);
    final low =
        ratio != null &&
        widget.contrast != null &&
        ratio < widget.contrast!.min;
    return AlertDialog(
      title: Text(l10n.settingsThemePickerTitle(widget.label)),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: current,
                      borderRadius: MvRadius.brSm,
                      border: Border.all(color: colors.borderStrong),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      key: const Key('themeEditor.picker.hex'),
                      controller: _hexController,
                      onChanged: (raw) {
                        try {
                          final c = parseMvColor(raw.trim());
                          setState(() => _hsv = HSVColor.fromColor(c));
                          widget.onChanged(c);
                        } on FormatException {
                          // 入力途中は無視する。
                        }
                      },
                      style: const TextStyle(
                        fontSize: 12,
                        fontFamily: MvFonts.mono,
                      ),
                      decoration: InputDecoration(
                        labelText: l10n.settingsThemePickerHexLabel,
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _HsvSlider(
                sliderKey: const Key('themeEditor.picker.hue'),
                label: l10n.settingsThemePickerHue,
                valueLabel: '${_hsv.hue.round()}°',
                value: _hsv.hue,
                min: 0,
                max: 360,
                onChanged: (v) => _apply(_hsv.withHue(v).toColor()),
              ),
              _HsvSlider(
                sliderKey: const Key('themeEditor.picker.saturation'),
                label: l10n.settingsThemePickerSaturation,
                valueLabel: '${(_hsv.saturation * 100).round()}%',
                value: _hsv.saturation,
                min: 0,
                max: 1,
                onChanged: (v) => _apply(_hsv.withSaturation(v).toColor()),
              ),
              _HsvSlider(
                sliderKey: const Key('themeEditor.picker.value'),
                label: l10n.settingsThemePickerValue,
                valueLabel: '${(_hsv.value * 100).round()}%',
                value: _hsv.value,
                min: 0,
                max: 1,
                onChanged: (v) => _apply(_hsv.withValue(v).toColor()),
              ),
              const SizedBox(height: 8),
              Text(l10n.settingsThemePickerPresets, style: context.mvText.dim),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < _pickerPresets.length; i++)
                    InkWell(
                      key: Key('themeEditor.picker.preset.$i'),
                      borderRadius: MvRadius.brSm,
                      onTap: () => _apply(_pickerPresets[i]),
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: _pickerPresets[i],
                          borderRadius: MvRadius.brSm,
                          border: Border.all(
                            color: current == _pickerPresets[i]
                                ? colors.accentBright
                                : colors.borderStrong,
                            width: current == _pickerPresets[i] ? 2 : 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (ratio != null) ...[
                const SizedBox(height: 10),
                Text(
                  l10n.settingsThemePickerContrast(ratio.toStringAsFixed(1)),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: low ? colors.warning : colors.textMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonClose),
        ),
      ],
    );
  }
}

class _HsvSlider extends StatelessWidget {
  const _HsvSlider({
    required this.sliderKey,
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final Key sliderKey;
  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 72,
        child: Text(label, style: const TextStyle(fontSize: 11.5)),
      ),
      Expanded(
        child: Slider(
          key: sliderKey,
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ),
      SizedBox(
        width: 42,
        child: Text(
          valueLabel,
          textAlign: TextAlign.right,
          style: const TextStyle(fontSize: 11.5),
        ),
      ),
    ],
  );
}

class _ContrastSummary extends StatelessWidget {
  const _ContrastSummary({required this.palette});

  final MvPalette palette;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.mvColors;
    // ステータス色を文字として使うため、背景とのコントラストが足りない
    // カスタムテーマでも読めるようフォールバックする。
    final goodColor = contrastRatio(colors.online, colors.cardRaised) >= 4.5
        ? colors.online
        : colors.textStrong;
    final lowColor = contrastRatio(colors.warning, colors.cardRaised) >= 4.5
        ? colors.warning
        : colors.textStrong;
    final rows = <({String label, double ratio})>[
      (
        label: l10n.settingsThemeContrastBodyCard,
        ratio: contrastRatio(palette.text, palette.card),
      ),
      (
        label: l10n.settingsThemeContrastAccentTextCard,
        ratio: contrastRatio(palette.accentText, palette.card),
      ),
      (
        label: l10n.settingsThemeContrastAccentTextSurface,
        ratio: contrastRatio(palette.accentText, palette.accentSurface),
      ),
      (
        label: l10n.settingsThemeContrastOnAccent,
        ratio: contrastRatio(palette.onAccent, palette.accentBright),
      ),
    ];
    return Container(
      key: const Key('themeEditor.contrastSummary'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.cardRaised,
        borderRadius: MvRadius.brLg,
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.settingsThemeContrastTitle, style: context.mvText.section),
          const SizedBox(height: 6),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.label,
                      style: TextStyle(fontSize: 12, color: colors.textSoft),
                    ),
                  ),
                  Text(
                    '${row.ratio.toStringAsFixed(1)}:1',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      fontFamily: MvFonts.mono,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    row.ratio >= 4.5 ? Icons.check_circle : Icons.warning_amber,
                    size: 14,
                    color: row.ratio >= 4.5 ? goodColor : lowColor,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    row.ratio >= 4.5
                        ? l10n.settingsThemeContrastGood
                        : l10n.settingsThemeContrastLow,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: row.ratio >= 4.5 ? goodColor : lowColor,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ThemePreview extends StatelessWidget {
  const _ThemePreview({required this.title, required this.palette});

  final String title;
  final MvPalette palette;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: context.mvText.section),
        const SizedBox(height: 10),
        Theme(
          data: buildMvTheme(palette),
          child: Builder(
            builder: (context) {
              final c = context.mvColors;
              final t = context.mvText;
              Widget channel(
                String label, {
                bool selected = false,
              }) => Container(
                margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                decoration: BoxDecoration(
                  color: selected ? c.accentSurface : Colors.transparent,
                  borderRadius: MvRadius.brSm,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.tag,
                      size: 11,
                      color: selected ? c.accentBright : c.textDim,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: selected ? c.accentText : c.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              );
              Widget message(String name, String time, String text) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.accent,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        name.substring(0, 1).toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: c.onAccent,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.user.copyWith(fontSize: 11),
                                ),
                              ),
                              Text(time, style: t.time.copyWith(fontSize: 9)),
                            ],
                          ),
                          Text(text, style: t.message.copyWith(fontSize: 11)),
                        ],
                      ),
                    ),
                  ],
                ),
              );
              return Container(
                key: const Key('themeEditor.preview'),
                height: 300,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: c.base,
                  borderRadius: MvRadius.brLg,
                  border: Border.all(color: c.border),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 96,
                      color: c.background,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                            child: Text(
                              l10n.settingsThemeEditorPreviewChannelGeneral,
                              style: t.category,
                            ),
                          ),
                          channel(
                            l10n.settingsThemeEditorPreviewChannelRandom,
                            selected: true,
                          ),
                          channel(l10n.settingsThemeEditorPreviewChannelNotice),
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                            child: Text(
                              l10n.settingsThemeEditorPreviewChannelVoice,
                              style: t.category,
                            ),
                          ),
                          channel(l10n.settingsThemeEditorPreviewChannelLounge),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '# ${l10n.settingsThemeEditorPreviewChannelRandom}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.header.copyWith(fontSize: 12),
                                  ),
                                ),
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: c.online,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  l10n.settingsThemeEditorPreviewOnline,
                                  style: t.time.copyWith(fontSize: 9),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Expanded(
                              child: SingleChildScrollView(
                                child: Column(
                                  children: [
                                    message(
                                      l10n.settingsThemeEditorPreviewUser,
                                      '14:02',
                                      l10n.settingsThemeEditorPreviewMessage,
                                    ),
                                    message(
                                      l10n.settingsThemeEditorPreviewUser,
                                      '14:03',
                                      l10n.settingsThemeEditorPreviewMessage2,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.input,
                                      borderRadius: MvRadius.brSm,
                                      border: Border.all(color: c.border),
                                    ),
                                    child: Text(
                                      l10n.settingsThemeEditorPreviewInput,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: c.textDim,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                FilledButton(
                                  onPressed: () {},
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    minimumSize: const Size(0, 30),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: Text(
                                    l10n.settingsThemeEditorPreviewButton,
                                    style: const TextStyle(fontSize: 10.5),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
